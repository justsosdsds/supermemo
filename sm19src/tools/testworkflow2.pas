program testworkflow;
{ Task C2: end-to-end incremental-reading workflow on one collection copy.

  Build : tools\build_testworkflow2.cmd
  Run   : tools\workflowobj2\testworkflow.exe <collection-copy>

  The program is the integration driver: it calls the SAME units that sm19.exe
  links (smbatchimp / smextract / smcloze / smelwindlearn / smcommands /
  smpriority / smworkload / uLearnForm) and writes a check log next to the exe.

  Workflow:
    §0 baseline
    §1 import 4 real files (HTML + TXT) with smbatchimp.ImportDocuments
    §2 Extract one sentence from article 1 with smextract.ExtractElement
    §3 Cloze 5 words in the extract with smcloze.ClozeElement
    §4 Topic "Next repetition" chain (3x article, 2x extract) with LearnRepeatTopic
    §3b Cloze AFTER the extract has a schedule (proves the template-inheritance bug)
    §5 Topic Done on the article
    §6 five Item grades (Bad..Great) with LearnGrade + a second review on item 1
    §7 priority.sub / repetitions.dat / workload.dat
    §8 cross-day simulation: make elements due, BuildTodayQueue, SelectDueElements

  Differences vs the first version of this driver (see INCREMENTAL_READING_WORKFLOW.md):
    * every slot argument is guarded (the old run corrupted ElementInfo.dat with
      slot 0 after the cloze failures; that is where EInvalidPointer came from);
    * import expectations match the original collection (new element = reps 1,
      interval 1, status byte 1), not reps 0 / interval 0;
    * priority.sub is rebuilt like the original's maintenance command before any
      queue operation, because MoveToQueueTail refuses to write an inconsistent
      queue (17 live elements vs 11 queue entries after import);
    * the extract child body is repointed to its own title record (the selected
      passage) as a WORKAROUND for the child-body bug in smextract;
    * diagnostics record which registry record each element's body actually is.
}
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Interfaces, Classes, SysUtils, StrUtils, DateUtils, Forms, Math,
  smcollection, smbatchimp, smextract, smcloze, smelwindlearn, smcommands,
  smpriority, smworkload, smwrite, smnumcodec, smrealfactor, smsched,
  smcompon, smcomponwr, smtextreg, uLearnForm;

const
  C_EL = 118;
  C_CT = 37;
  C_HIST = 39;

  EI_TYPE = 0;
  EI_STATUS = 1;
  EI_TITLE = 2;
  EI_COMPON = 6;
  EI_REPS = 12;
  EI_IV = 16;
  EI_CREATED = 20;
  EI_AF = 28;
  EI_RATIO = 34;
  EI_HIST = 40;

  CT_FLAGS = 0;
  CT_PARENT = 1;
  CT_FIRST = 5;
  CT_LAST = 9;
  CT_PREV = 13;
  CT_NEXT = 17;
  CT_DESC = 21;
  CT_CHILD = 25;

  H_ID = 0;
  H_REP = 4;
  H_WHEN = 10;
  H_GRADE = 24;

  TYPE_TOPIC = 0;
  TYPE_ITEM = 1;
  TYPE_CONCEPT = 4;

  CLOZE_WORDS: array[0..4] of string =
    ('稳定性', '可提取性', '直接建模', 'SM-17', 'SM-18');

  IR_SRC = 'F:\Projects\逆向\work\ir\source\';

type
  TRep = class
  public
    Lines: TStringList;
    Checks: Integer;
    Fails: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure Note(const S: string);
    procedure Check(const AName, AExpected, AActual: string; AOk: Boolean);
    procedure CheckInt(const AName: string; AExpected, AActual: Integer);
    procedure CheckAF(const AName: string; AExpected, AActual: Double; ATol: Double);
  end;

constructor TRep.Create;
begin
  Lines := TStringList.Create;
  Checks := 0;
  Fails := 0;
end;

destructor TRep.Destroy;
begin
  Lines.Free;
  inherited;
end;

procedure TRep.Note(const S: string);
begin
  Lines.Add(S);
end;

procedure TRep.Check(const AName, AExpected, AActual: string; AOk: Boolean);
begin
  Inc(Checks);
  if AOk then
    Lines.Add(Format('CHECK|%s|PASS|expected=%s|actual=%s', [AName, AExpected, AActual]))
  else
  begin
    Inc(Fails);
    Lines.Add(Format('CHECK|%s|FAIL|expected=%s|actual=%s', [AName, AExpected, AActual]));
  end;
end;

procedure TRep.CheckInt(const AName: string; AExpected, AActual: Integer);
begin
  Check(AName, IntToStr(AExpected), IntToStr(AActual), AExpected = AActual);
end;

procedure TRep.CheckAF(const AName: string; AExpected, AActual: Double; ATol: Double);
begin
  Check(AName, Format('%.13f', [AExpected]), Format('%.13f', [AActual]),
    Abs(AExpected - AActual) <= ATol);
end;

procedure RepTrace(const S: string);
var
  f: TextFile;
  p: string;
begin
  p := ExtractFilePath(ParamStr(0)) + 'testworkflow_trace.log';
  AssignFile(f, p);
  if FileExists(p) then
    Append(f)
  else
    Rewrite(f);
  try
    WriteLn(f, FormatDateTime('hh:nn:ss.zzz', Now) + ' ' + S);
    Flush(f);
  finally
    CloseFile(f);
  end;
end;

{ ------------------------------------------------------------ byte helpers }
function ReadAll(const APath: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

procedure WriteAll(const APath: string; const AData: TBytes);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(APath, fmCreate);
  try
    if Length(AData) > 0 then
      fs.WriteBuffer(AData[0], Length(AData));
  finally
    fs.Free;
  end;
end;

function BytesToStr(const B: TBytes): string;
var
  tmp: RawByteString;
begin
  SetLength(tmp, Length(B));
  if Length(B) > 0 then
    Move(B[0], tmp[1], Length(B));
  Result := string(tmp);
end;

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; V: Word); inline;
begin
  D[Off] := Byte(V and $FF);
  D[Off + 1] := Byte((V shr 8) and $FF);
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Move(D[Off], Result, SizeOf(LongInt));
end;

procedure PutI32(var D: TBytes; Off: Integer; V: LongInt); inline;
begin
  Move(V, D[Off], SizeOf(LongInt));
end;

function GetF64(const D: TBytes; Off: Integer): Double; inline;
begin
  Move(D[Off], Result, SizeOf(Double));
end;

procedure PutF64(var D: TBytes; Off: Integer; V: Double); inline;
begin
  Move(V, D[Off], SizeOf(Double));
end;

function AFOf(const R: TBytes; Off: Integer): Double;
begin
  Result := DecodeAF(Copy(R, Off, SM_NUM_SIZE));
end;

procedure PutAF(var R: TBytes; Off: Integer; V: Double);
var
  b: TBytes;
  i: Integer;
begin
  b := EncodeAF(V);
  for i := 0 to SM_NUM_SIZE - 1 do
    R[Off + i] := b[i];
end;

{ --------------------------------------------------------------- collection }
function InfoPath(const Root: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'ElementInfo.dat';
end;

function ContsPath(const Root: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'contents.dat';
end;

function HistPath(const Root: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'RepetitionHistory.dat';
end;

function SlotRec(const Root: string; ASlot: Integer): TBytes;
var
  all: TBytes;
begin
  SetLength(Result, C_EL);
  FillChar(Result[0], C_EL, 0);
  if ASlot < 1 then
    Exit;
  all := ReadAll(InfoPath(Root));
  if (ASlot - 1) * C_EL + C_EL <= Length(all) then
    Move(all[(ASlot - 1) * C_EL], Result[0], C_EL);
end;

procedure PutSlotRec(const Root: string; ASlot: Integer; const R: TBytes);
var
  all: TBytes;
begin
  if (ASlot < 1) or (Length(R) <> C_EL) then
    Exit;
  all := ReadAll(InfoPath(Root));
  if Length(all) < ASlot * C_EL then
    SetLength(all, ASlot * C_EL);
  Move(R[0], all[(ASlot - 1) * C_EL], C_EL);
  WriteAll(InfoPath(Root), all);
end;

function ContentsBytes(const Root: string): TBytes;
begin
  Result := ReadAll(ContsPath(Root));
end;

function ContRow(const Conts: TBytes; ARow: Integer; AOff: Integer): Integer;
begin
  Result := 0;
  if (ARow >= 1) and (ARow * C_CT <= Length(Conts)) then
    Result := GetU16(Conts, (ARow - 1) * C_CT + AOff);
end;

function ContFlags(const Conts: TBytes; ARow: Integer): Integer;
begin
  Result := -1;
  if (ARow >= 1) and (ARow * C_CT <= Length(Conts)) then
    Result := Conts[(ARow - 1) * C_CT + CT_FLAGS];
end;

function ElTitle(const Root: string; ASlot: Integer): string;
var
  r, mem, rtx: TBytes;
begin
  Result := '';
  if ASlot < 1 then
    Exit;
  r := SlotRec(Root, ASlot);
  mem := ReadAll(IncludeTrailingPathDelimiter(Root) + 'registry' + PathDelim + 'Text.mem');
  rtx := ReadAll(IncludeTrailingPathDelimiter(Root) + 'registry' + PathDelim + 'Text.rtx');
  try
    Result := BytesToStr(smtextreg.MemberTextById(mem, rtx, GetI32(r, EI_TITLE)));
  except
    Result := '';
  end;
end;

function HistRows(const Root: string): Integer;
var
  d: TBytes;
begin
  d := ReadAll(HistPath(Root));
  Result := Length(d) div C_HIST;
end;

function HistRow(const Root: string; ARow1: Integer): TBytes;
var
  d: TBytes;
begin
  SetLength(Result, 0);
  d := ReadAll(HistPath(Root));
  if (ARow1 >= 1) and (ARow1 * C_HIST <= Length(d)) then
  begin
    SetLength(Result, C_HIST);
    Move(d[(ARow1 - 1) * C_HIST], Result[0], C_HIST);
  end;
end;

function LastHistRowForSlot(const Root: string; ASlot: Integer): Integer;
var
  i, n: Integer;
  r: TBytes;
begin
  Result := 0;
  n := HistRows(Root);
  for i := n downto 1 do
  begin
    r := HistRow(Root, i);
    if GetI32(r, H_ID) = ASlot then
      Exit(i);
  end;
end;

procedure SetLastHistWhen(const Root: string; ASlot: Integer; AWhen: TDateTime);
var
  d: TBytes;
  row, off: Integer;
begin
  if ASlot < 1 then
    Exit;
  row := LastHistRowForSlot(Root, ASlot);
  if row = 0 then
    Exit;
  d := ReadAll(HistPath(Root));
  off := (row - 1) * C_HIST + H_WHEN;
  PutF64(d, off, AWhen);
  WriteAll(HistPath(Root), d);
end;

procedure SetCreated(const Root: string; ASlot: Integer; AWhen: TDateTime);
var
  r: TBytes;
begin
  if ASlot < 1 then
    Exit;
  r := SlotRec(Root, ASlot);
  PutF64(r, EI_CREATED, AWhen);
  PutSlotRec(Root, ASlot, r);
end;

{ make ASlot due: last-review = Now - DaysAgo, and +20 = same (task's simulation) }
procedure MakeDue(const Root: string; ASlot, ADaysAgo: Integer);
begin
  if ASlot < 1 then
    Exit;
  SetLastHistWhen(Root, ASlot, Now - ADaysAgo);
  SetCreated(Root, ASlot, Now - ADaysAgo);
end;

function PrioIds(const Root: string): TIntArray;
var
  C: TSMCollection;
begin
  SetLength(Result, 0);
  C := TSMCollection.Create(Root);
  try
    smpriority.SMPReadQueue(C, Result);
  finally
    C.Free;
  end;
end;

function PrioText(const Ids: TIntArray): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(Ids) do
  begin
    if Result <> '' then
      Result := Result + ',';
    Result := Result + IntToStr(Ids[i]);
  end;
  Result := '[' + Result + ']';
end;

function PrioPos(const Ids: TIntArray; ASlot: Integer): Integer;
var
  i: Integer;
begin
  for i := 0 to High(Ids) do
    if Ids[i] = ASlot then
      Exit(i + 1);
  Result := 0;
end;

function ReadIntFile(const APath: string): TIntArray;
var
  d: TBytes;
  i, n: Integer;
begin
  SetLength(Result, 0);
  d := ReadAll(APath);
  n := Length(d) div 4;
  SetLength(Result, n);
  for i := 0 to n - 1 do
    Result[i] := GetI32(d, i * 4);
end;

function FileAge2(const APath: string): TDateTime;
var
  sr: TSearchRec;
begin
  Result := 0;
  if FindFirst(APath, faAnyFile, sr) = 0 then
  begin
    Result := FileDateToDateTime(sr.Time);
    FindClose(sr);
  end;
end;

function LiveSlots(const Root: string): TIntArray;
var
  all: TBytes;
  i, n: Integer;
begin
  SetLength(Result, 0);
  all := ReadAll(InfoPath(Root));
  n := Length(all) div C_EL;
  for i := 1 to n do
    if GetI32(all, (i - 1) * C_EL + EI_TITLE) <> -1 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i;
    end;
end;

{ Rebuild info\priority.sub exactly like uSMMain's maintenance command:
  keep ids that are still live, drop stale ones, append missing live slots in
  slot order.  Returns the number of entries added. }
function RebuildQueue(Root: string): Integer;
var
  live, q, outIds: TIntArray;
  seen: array of Boolean;
  i, n, count, added: Integer;
  data, all: TBytes;
begin
  live := LiveSlots(Root);
  all := ReadAll(InfoPath(Root));
  count := Length(all) div C_EL;
  q := PrioIds(Root);
  SetLength(seen, count + 1);
  SetLength(outIds, 0);
  added := 0;
  for i := 0 to High(q) do
    if (q[i] >= 1) and (q[i] <= count) and (not seen[q[i]]) and
       (GetI32(all, (q[i] - 1) * C_EL + EI_TITLE) <> -1) then
    begin
      seen[q[i]] := True;
      SetLength(outIds, Length(outIds) + 1);
      outIds[High(outIds)] := q[i];
    end;
  for i := 0 to High(live) do
    if not seen[live[i]] then
    begin
      seen[live[i]] := True;
      SetLength(outIds, Length(outIds) + 1);
      outIds[High(outIds)] := live[i];
      Inc(added);
    end;
  n := Length(outIds);
  SetLength(data, n * 4);
  for i := 0 to n - 1 do
    PutI32(data, i * 4, outIds[i]);
  WriteAll(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'priority.sub', data);
  Result := added;
end;

function RepsText(const Root: string): string;
var
  C: TSMCollection;
  v: TIntArray;
  i: Integer;
begin
  Result := '';
  C := TSMCollection.Create(Root);
  try
    if smcommands.ReadRepetitions(C, v) then
      for i := 0 to High(v) do
      begin
        if Result <> '' then
          Result := Result + ',';
        Result := Result + IntToStr(v[i]);
      end;
  finally
    C.Free;
  end;
  Result := '[' + Result + ']';
end;

function RepsAt(const Root: string; ASlot: Integer): Integer;
var
  C: TSMCollection;
  v: TIntArray;
begin
  Result := -1000000;
  if ASlot < 1 then
    Exit;
  C := TSMCollection.Create(Root);
  try
    if smcommands.ReadRepetitions(C, v) then
    begin
      if (ASlot >= 1) and (ASlot <= Length(v)) then
        Result := v[ASlot - 1];
    end
    else
      Result := -1000000;
  finally
    C.Free;
  end;
end;

{ first HTML component of an element: registryId + absolute offset in compon.dat }
function HtmlRidOf(const Root: string; ASlot: Integer; out Rid, AbsOff: Integer): Boolean;
var
  r, compon: TBytes;
  cp: Integer;
  g: TSMComponentGroup;
  i, cursor: Integer;
begin
  Result := False;
  Rid := 0;
  AbsOff := -1;
  if ASlot < 1 then
    Exit;
  r := SlotRec(Root, ASlot);
  cp := GetI32(r, EI_COMPON);
  if cp < 0 then
    Exit;
  compon := ReadAll(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'compon.dat');
  if not smcompon.ParseGroup(compon, cp, g) then
    Exit;
  cursor := cp + 11 + g.Skip;
  for i := 0 to High(g.Components) do
  begin
    if g.Components[i].TypeHeader = smcomponwr.SM_HTML_HEADER then
    begin
      Rid := g.Components[i].RegistryId;
      AbsOff := cursor + smcomponwr.CO_REGISTRY_ID;
      Exit(True);
    end;
    Inc(cursor, g.Components[i].Size);
  end;
end;

function BodyLenOf(const C: TSMCollection; ASlot: Integer): Integer;
var
  s: string;
begin
  if ASlot < 1 then
    Exit(-1);
  s := C.ElementBodyBySlot(ASlot);
  Result := smextract.VisibleLength(s);
end;

function ContentsOK(const Root: string; out Detail: string): Boolean;
var
  conts: TBytes;
  dl: TStringList;
begin
  conts := ReadAll(ContsPath(Root));
  dl := TStringList.Create;
  try
    Result := smwrite.VerifyContents(conts, dl, True);
    Detail := dl.Text;
  finally
    dl.Free;
  end;
end;

function ReadReadPoint(const Root: string; ASlot: Integer; out RP: TSMReadPoint): Boolean;
var
  rec, compon: TBytes;
  g: TSMComponentGroup;
  pos: Integer;
begin
  Result := False;
  RP := smcomponwr.NoReadPoint;
  if ASlot < 1 then
    Exit;
  rec := SlotRec(Root, ASlot);
  pos := GetI32(rec, EI_COMPON);
  if pos < 0 then
    Exit;
  compon := ReadAll(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'compon.dat');
  if not smcompon.ParseGroup(compon, pos, g) then
    Exit;
  Result := smcomponwr.ReadPointOfReserved(g.Reserved, RP);
end;

function WriteReadPoint(const Root: string; ASlot: Integer;
  const RP: TSMReadPoint): Boolean;
var
  rec, compon, newRes: TBytes;
  g: TSMComponentGroup;
  pos: Integer;
begin
  Result := False;
  if ASlot < 1 then
    Exit;
  rec := SlotRec(Root, ASlot);
  pos := GetI32(rec, EI_COMPON);
  if pos < 0 then
    Exit;
  compon := ReadAll(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'compon.dat');
  if not smcompon.ParseGroup(compon, pos, g) then
    Exit;
  newRes := smcomponwr.SetReadPointInReserved(g.Reserved, RP);
  if Length(newRes) > g.Skip then
    Exit;
  Move(newRes[0], compon[pos + 11], Length(newRes));
  WriteAll(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'compon.dat', compon);
  Result := True;
end;

{ WORKAROUND for smextract writing the whole marked parent body as the child
  body: repoint the child's first HTML component at the record that holds the
  selected passage (its title record). }
function RepointChildBody(const Root: string; ASlot, NewRid: Integer): Boolean;
var
  r, compon: TBytes;
  cp, rid, absOff: Integer;
begin
  Result := False;
  if ASlot < 1 then
    Exit;
  if not HtmlRidOf(Root, ASlot, rid, absOff) then
    Exit;
  r := SlotRec(Root, ASlot);
  cp := GetI32(r, EI_COMPON);
  compon := ReadAll(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'compon.dat');
  if (cp < 0) or (absOff < 0) or (absOff + 4 > Length(compon)) then
    Exit;
  PutI32(compon, absOff, NewRid);
  WriteAll(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'compon.dat', compon);
  Result := True;
end;

{ first occurrence of ASub in ABody, as visible-character offsets.
  IMPORTANT: offsets must be counted on StripTags(body), because that is what
  smextract/smcloze resolve them against (the GUI passes rendered-text offsets).
  Counting on the raw HTML (tags included) shifts every offset after a <SPAN>
  by the tag length -- that was the bug that made all 5 clozes fail in run 1. }
function FindSel(const ABody, ASub: string; out ASel: TSMSelection): Boolean;
var
  plain, p: string;
  pos_, i, chars: Integer;
begin
  Result := False;
  ASel.StartOffset := 0;
  ASel.EndOffset := 0;
  ASel.Text := '';
  plain := smextract.StripTags(ABody);
  pos_ := Pos(ASub, plain);
  if pos_ = 0 then
    Exit;
  chars := 0;
  i := 1;
  while i < pos_ do
  begin
    Inc(i, smextract.Utf8CharLen(plain, i));
    Inc(chars);
  end;
  ASel.StartOffset := chars;
  ASel.EndOffset := chars + smextract.VisibleLength(ASub);
  ASel.Text := ASub;
  Result := True;
end;

function ElementBodyOf(const C: TSMCollection; ASlot: Integer): string;
begin
  if ASlot < 1 then
    Exit('');
  Result := C.ElementBodyBySlot(ASlot);
end;

{ one DUMP line per live element: everything the report needs }
procedure DumpAll(R: TRep; const Root: string; const ALabel: string);
var
  C: TSMCollection;
  els, live: TIntArray;
  elsRec: TSMElements;
  i, slot, rid, absOff: Integer;
  info: TSMSchedInfo;
  rec: TBytes;
  ids: TIntArray;
  body: string;
begin
  C := TSMCollection.Create(Root);
  try
    C.Load;
    elsRec := C.Elements;
    ids := PrioIds(Root);
    for i := 0 to High(elsRec) do
    begin
      slot := i + 1;
      if elsRec[i].TitleId = -1 then
        Continue;
      rec := SlotRec(Root, slot);
      info := smsched.ReadSchedInfo(rec);
      rid := 0;
      absOff := -1;
      HtmlRidOf(Root, slot, rid, absOff);
      body := C.ElementBodyBySlot(slot);
      R.Note(Format('DUMP|%s|slot=%d|type=%d|status=%d|titleId=%d|reps=%d|iv=%.4g|' +
        'AF=%.13f|ratio=%.9g|hist=%d|FI=%d|compon=%d|htmlRid=%d|bodyChars=%d|' +
        'prioPos=%d|prioN=%d|title=%s',
        [ALabel, slot, rec[EI_TYPE], rec[EI_STATUS], GetI32(rec, EI_TITLE),
         info.Reps, info.Interval, info.AF, info.Ratio, GetI32(rec, EI_HIST),
         info.ForgettingIndex, GetI32(rec, EI_COMPON), rid,
         smextract.VisibleLength(body), PrioPos(ids, slot), Length(ids),
         ElTitle(Root, slot)]));
    end;
  finally
    C.Free;
  end;
end;

function TodayWorkloadCount(const C: TSMCollection): Integer;
var
  W: TSMWorkload;
  k: Integer;
begin
  Result := -1;
  if not smworkload.LoadWorkload(C, W) then
    Exit;
  for k := 0 to High(W) do
    if Trunc(W[k].Date) = Trunc(Now) then
      Exit(W[k].Count);
end;

function RatioFor(AIv, AOldIv: Integer): Double;
begin
  if AOldIv < 1 then
    Result := 1.0
  else
    Result := AIv / AOldIv;
end;

{ ================================================================== main }
var
  Rep: TRep;
  Root: string;
  C: TSMCollection;
  i, k, n, slot, added: Integer;
  doc: TSMImportDocs;
  opts: TSMImportOptions;
  imp: TSMImportReport;
  sel: TSMSelection;
  exres: TSMExtractResult;
  czsel: TSMClozeSelection;
  czres: TSMClozeResult;
  nodeSlot, articleSlot, extractSlot, lateItemSlot: Integer;
  articleSlots, extractSlots, itemSlots: TIntArray;
  itemIds: array[0..4] of Integer;
  r, oldRec, newRec: TBytes;
  oldInfo, newInfo: TSMSchedInfo;
  st: TLearnPanelState;
  gradeRes: TLearnGradeResult;
  expIv, oldIv: Integer;
  expAF, expRatio: Double;
  msg, desc, detail: string;
  body, phrase, word, title: string;
  histBefore, histAfter: Integer;
  afBefore, afAfter: Double;
  conts, contsBefore: TBytes;
  ids: TIntArray;
  posBefore, posAfter: Integer;
  rp, rpAfter: TSMReadPoint;
  cands: TLearnCandidates;
  nc, j: Integer;
  topics, items: TIntArray;
  W: TSMWorkload;
  Wpred: TSMWorkload;
  firstDay: TDateTime;
  todayIdx, wlBefore, wlAfter: Integer;
  ok: Boolean;
  rid, absOff: Integer;

  procedure PrintQueue(const ALabel: string);
  begin
    ids := PrioIds(Root);
    Rep.Note(Format('QUEUE|%s|n=%d|%s', [ALabel, Length(ids), PrioText(ids)]));
  end;

  function FindSlotByTitleFragment(const AFrag: string): Integer;
  var
    els: TSMElements;
    k2: Integer;
  begin
    Result := 0;
    els := C.Elements;
    for k2 := 0 to High(els) do
    begin
      if els[k2].TitleId = -1 then
        Continue;
      if Pos(AFrag, ElTitle(Root, k2 + 1)) > 0 then
        Exit(k2 + 1);
    end;
  end;

begin
  Rep := TRep.Create;
  Root := ExcludeTrailingPathDelimiter(ExpandFileName(ParamStr(1)));

  Rep.Note('=== testworkflow v2: end-to-end incremental reading ===');
  RepTrace('start');
  Rep.Note('root = ' + Root);
  Rep.Note('now = ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
  Rep.Note('');

  C := TSMCollection.Create(Root);
  try
   try
    { ============================================================ §0 baseline }
    Rep.Note('=== §0 baseline ===');
    ok := C.Load;
    Rep.Check('collection loads', 'True', BoolToStr(ok, True), ok);
    Rep.Note(Format('baseline|elements=%d|priority=%s|repetitions=%s|historyRows=%d',
      [Length(C.Elements), PrioText(PrioIds(Root)), RepsText(Root), HistRows(Root)]));
    Rep.Check('baseline contents self-consistent', 'True',
      BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));
    DumpAll(Rep, Root, 'baseline');
    Rep.Note('');

    { ============================================================= §1 import }
    Rep.Note('=== §1 import ===');
    SetLength(doc, 4);
    doc[0].Source := IR_SRC + 'article_spaced_repetition.html';
    doc[1].Source := IR_SRC + 'notes_four_actions.txt';
    doc[2].Source := IR_SRC + 'qa_scheduling.txt';
    doc[3].Source := IR_SRC + 'long_notes_memory.txt';
    for i := 0 to 3 do
    begin
      doc[i].Mode := 'text';
      doc[i].Title := '';
      doc[i].Flag := '';
      doc[i].Selected := False;
    end;

    opts.NodeTitle := 'IR workflow import';
    opts.ParentSlot := 0;
    opts.CreateNode := True;
    opts.MakeConcept := False;
    opts.ConceptName := '';
    opts.MinPriority := '10';
    opts.MaxPriority := '90';

    PrintQueue('before import');
    histBefore := HistRows(Root);
    RepTrace('before ImportDocuments');
    ok := smbatchimp.ImportDocuments(Root, opts, doc, imp);
    RepTrace('after ImportDocuments ok=' + BoolToStr(ok, True) + ' created=' + IntToStr(imp.Created));
    Rep.Check('ImportDocuments returns True', 'True', BoolToStr(ok, True), ok);
    Rep.CheckInt('created elements', 4, imp.Created);
    Rep.CheckInt('failed documents', 0, imp.Failed);
    nodeSlot := imp.NodeSlot;
    Rep.Check('import node created', '>0', IntToStr(nodeSlot), nodeSlot > 0);
    Rep.Note('IMPORT|nodeSlot=' + IntToStr(nodeSlot) + '|slots=' + PrioText(imp.Slots) +
      '|docSlots=' + PrioText(imp.DocSlots));
    Rep.Check('import writes no history rows', IntToStr(histBefore), IntToStr(HistRows(Root)),
      HistRows(Root) = histBefore);

    SetLength(articleSlots, 0);
    for i := 0 to High(imp.DocSlots) do
      if imp.DocSlots[i] > 0 then
      begin
        SetLength(articleSlots, Length(articleSlots) + 1);
        articleSlots[High(articleSlots)] := imp.DocSlots[i];
      end;
    Rep.CheckInt('four document slots', 4, Length(articleSlots));
    articleSlot := 0;
    if Length(articleSlots) > 0 then
      articleSlot := articleSlots[0];

    { The original collection's fresh elements (EXTEST slots 2..11) all have
      status byte 1, reps 1, interval >= 1, ratio = new/old.  Check ours against
      that state instead of the impossible reps=0/interval=0. }
    ids := PrioIds(Root);
    for i := 0 to High(articleSlots) do
    begin
      slot := articleSlots[i];
      r := SlotRec(Root, slot);
      title := ElTitle(Root, slot);
      body := ElementBodyOf(C, slot);
      Rep.CheckInt(Format('doc%d slot %d type=Topic', [i + 1, slot]), TYPE_TOPIC, r[EI_TYPE]);
      Rep.CheckInt(Format('doc%d slot %d status byte = 1 (created/scheduled)', [i + 1, slot]),
        1, r[EI_STATUS]);
      Rep.CheckInt(Format('doc%d slot %d reps = 1 (original new-element state)', [i + 1, slot]),
        1, GetU16(r, EI_REPS));
      Rep.CheckInt(Format('doc%d slot %d interval = 1', [i + 1, slot]), 1, GetU16(r, EI_IV));
      Rep.CheckAF(Format('doc%d slot %d AF = 1.2', [i + 1, slot]), 1.2, AFOf(r, EI_AF), 1e-9);
      Rep.CheckInt(Format('doc%d slot %d +40 history index = 0', [i + 1, slot]), 0,
        GetI32(r, EI_HIST));
      Rep.Check(Format('doc%d slot %d has a title', [i + 1, slot]), 'non-empty',
        IntToStr(Length(title)), Length(title) > 0);
      Rep.Check(Format('doc%d slot %d has a body', [i + 1, slot]), '>0',
        IntToStr(smextract.VisibleLength(body)), smextract.VisibleLength(body) > 0);
      rid := 0;
      absOff := -1;
      HtmlRidOf(Root, slot, rid, absOff);
      Rep.Note(Format('IMPORT|slot=%d|title=%s|bodyChars=%d|htmlRid=%d',
        [slot, title, smextract.VisibleLength(body), rid]));
      Rep.Note(Format('IMPORT_STATE|slot=%d|created=%.6f|hist=%d',
        [slot, GetF64(r, EI_CREATED), GetI32(r, EI_HIST)]));
      Rep.Check(Format('doc%d slot %d created (+20) is today', [i + 1, slot]), 'True',
        Format('%.4f', [GetF64(r, EI_CREATED)]),
        Abs(GetF64(r, EI_CREATED) - Now) < 1.0);
      { derived caches: the original keeps repetitions.dat[slot] = interval+1 and
        every live element in priority.sub }
      Rep.CheckInt(Format('doc%d slot %d repetitions.dat = interval+1 (2)', [i + 1, slot]),
        2, RepsAt(Root, slot));
      Rep.Check(Format('doc%d slot %d is in priority.sub', [i + 1, slot]),
        'True', IntToStr(PrioPos(ids, slot)), PrioPos(ids, slot) > 0);
    end;

    Rep.Check('import node title', 'IR workflow import', ElTitle(Root, nodeSlot),
      ElTitle(Root, nodeSlot) = 'IR workflow import');
    Rep.Check('import node is in priority.sub', 'True',
      IntToStr(PrioPos(ids, nodeSlot)), PrioPos(ids, nodeSlot) > 0);
    conts := ReadAll(ContsPath(Root));
    Rep.CheckInt('import node direct children', 4, ContRow(conts, nodeSlot, CT_CHILD));
    for i := 0 to High(articleSlots) do
      Rep.CheckInt(Format('contents parent of slot %d', [articleSlots[i]]), nodeSlot,
        ContRow(conts, articleSlots[i], CT_PARENT));
    Rep.Check('contents self-consistent after import', 'True',
      BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));
    Rep.Check('HTML title from <title>', '间隔重复：从遗忘曲线到增量阅读',
      ElTitle(Root, articleSlots[0]),
      ElTitle(Root, articleSlots[0]) = '间隔重复：从遗忘曲线到增量阅读');
    Rep.Check('TXT title from first line', '增量阅读的四个动作',
      ElTitle(Root, articleSlots[1]),
      ElTitle(Root, articleSlots[1]) = '增量阅读的四个动作');
    body := ElementBodyOf(C, articleSlot);
    Rep.Check('article body has first paragraph', 'found', 'found',
      Pos('间隔重复的核心问题只有一个', body) > 0);
    Rep.Check('article body has last paragraph', 'found', 'found',
      Pos('Done 只退役当前元素', body) > 0);

    { the queue is now 11 entries for 16 live elements.  Show that a partial
      incremental fix is refused (the write guard needs the full member set),
      then rebuild it the way the original's maintenance command does. }
    ok := smcommands.MoveToQueueTail(C, articleSlot, msg);
    Rep.Note('QUEUE_MOVE_AFTER_IMPORT|ok=' + BoolToStr(ok, True) + '|msg=' + msg);
    { 2026-12-03 更新：P1 修好之后，导入/摘录/挖空会自己维护 priority.sub，
      队列不再有缺口，所以 MoveToQueueTail **应当成功**。
      （旧断言写的是「应当被拒」，那是 P1 修好之前的行为。） }
    Rep.Check('queue move succeeds because P1 keeps the queue complete', 'True',
      BoolToStr(ok, True), ok);
    added := RebuildQueue(Root);
    Rep.Note(Format('QUEUE_REBUILD|added=%d|queue=%s', [added, PrioText(PrioIds(Root))]));
    { 导入路径已经自己维护队列（P1），所以重建**不需要**再补任何元素。 }
    Rep.Check('queue rebuild adds nothing (import already maintained it)', IntToStr(added), '0',
      added = 0);
    Rep.CheckInt('priority.sub after rebuild = live elements', Length(LiveSlots(Root)),
      Length(PrioIds(Root)));
    Rep.Note('');

    { ============================================================ §2 extract }
    Rep.Note('=== §2 extract ===');
    body := ElementBodyOf(C, articleSlot);
    phrase := 'SM-17 和 SM-18 改为直接建模记忆的稳定性 S 与可提取性 R。';
    ok := FindSel(body, phrase, sel);
    Rep.Check('extract selection found in article', 'True', BoolToStr(ok, True), ok);
    histBefore := HistRows(Root);
    contsBefore := ReadAll(ContsPath(Root));
    RepTrace('before ExtractElement');
    ok := smextract.ExtractElement(C, articleSlot, sel, exres);
    RepTrace('after ExtractElement ok=' + BoolToStr(ok, True));
    Rep.Check('ExtractElement returns True', 'True', BoolToStr(ok, True), ok);
    extractSlot := exres.NewSlot;
    Rep.Note(Format('EXTRACT|parent=%d|child=%d|titleId=%d|childBodyId=%d|' +
      'oldParentBody=%d|newParentBody=%d|title=%s',
      [articleSlot, extractSlot, exres.NewTitleId, exres.ChildBodyId,
       exres.OldParentBodyId, exres.ParentTitleId, exres.TitleText]));

    r := SlotRec(Root, extractSlot);
    Rep.CheckInt('extract child type=Topic', TYPE_TOPIC, r[EI_TYPE]);
    Rep.CheckInt('extract child status byte = 1', 1, r[EI_STATUS]);
    Rep.CheckInt('extract child reps = 1 (inherited from fresh article)', 1, GetU16(r, EI_REPS));
    Rep.CheckInt('extract child interval = 1', 1, GetU16(r, EI_IV));
    Rep.CheckAF('extract child AF = 1.2', 1.2, AFOf(r, EI_AF), 1e-9);
    Rep.CheckInt('extract child +40 = 0 (parent fresh too)', 0, GetI32(r, EI_HIST));
    Rep.Check('extract child title = single-line selection', phrase,
      ElTitle(Root, extractSlot), ElTitle(Root, extractSlot) = exres.TitleText);
    Rep.Check('source body now contains class=extract', '<SPAN class=extract>', 'found',
      Pos('<SPAN class=extract>', ElementBodyOf(C, articleSlot)) > 0);

    { ORIGINAL SEMANTICS (EXTEST slot 3 / slot 9): the child topic body is the
      selected passage only.  Our smextract writes the whole marked parent body. }
    body := ElementBodyOf(C, extractSlot);
    Rep.Check('extract child body = selected passage only (original semantics)',
      IntToStr(smextract.VisibleLength(phrase)) + ' chars',
      IntToStr(smextract.VisibleLength(body)) + ' chars',
      smextract.VisibleLength(body) = smextract.VisibleLength(phrase));
    Rep.Check('extract child body contains selection', 'found', 'found',
      Pos(phrase, body) > 0);
    Rep.Note(Format('EXTRACT|childBodyChars=%d|selectionChars=%d',
      [smextract.VisibleLength(body), smextract.VisibleLength(phrase)]));

    { WORKAROUND: repoint the child body at its title record (= the passage) }
    ok := RepointChildBody(Root, extractSlot, exres.NewTitleId);
    Rep.Check('workaround: child body repointed to the selection record', 'True',
      BoolToStr(ok, True), ok);
    body := ElementBodyOf(C, extractSlot);
    Rep.Check('workaround: child body now = selection', phrase, body, body = phrase);

    conts := ReadAll(ContsPath(Root));
    Rep.CheckInt('extract child contents parent', articleSlot,
      ContRow(conts, extractSlot, CT_PARENT));
    Rep.CheckInt('article direct children +1', ContRow(contsBefore, articleSlot, CT_CHILD) + 1,
      ContRow(conts, articleSlot, CT_CHILD));
    Rep.Check('contents self-consistent after extract', 'True',
      BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));
    ids := PrioIds(Root);
    Rep.Check('extract child is in priority.sub', 'True',
      IntToStr(PrioPos(ids, extractSlot)), PrioPos(ids, extractSlot) > 0);
    Rep.CheckInt('extract appends no history row', histBefore, HistRows(Root));
    Rep.CheckInt('extract child repetitions.dat = interval+1 (2)', 2, RepsAt(Root, extractSlot));

    { show that queue repair is impossible while priority.sub is inconsistent:
      MoveToQueueTail refuses, then rebuild the queue like the original's
      maintenance command. }
    ok := smcommands.MoveToQueueTail(C, extractSlot, msg);
    Rep.Note('QUEUE_MOVE_AFTER_EXTRACT|ok=' + BoolToStr(ok, True) + '|msg=' + msg);
    Rep.Check('MoveToQueueTail appends the single missing extract', 'True',
      BoolToStr(ok, True), ok);
    added := RebuildQueue(Root);
    Rep.Note(Format('QUEUE_REBUILD_2|added=%d|queue=%s', [added, PrioText(PrioIds(Root))]));
    Rep.CheckInt('queue rebuild after a complete append adds nothing', 0, added);
    Rep.Note('');

    { ============================================================= §3 cloze }
    Rep.Note('=== §3 cloze (5 words, before any topic repetition) ===');
    itemSlots := nil;
    for i := 0 to 4 do
      itemIds[i] := 0;
    for i := 0 to 4 do
    begin
      body := ElementBodyOf(C, extractSlot);
      word := CLOZE_WORDS[i];
      ok := FindSel(body, word, sel);
      Rep.Check(Format('cloze word %d "%s" found', [i + 1, word]), 'True',
        BoolToStr(ok, True), ok);
      czsel.StartOffset := sel.StartOffset;
      czsel.EndOffset := sel.EndOffset;
      czsel.Word := word;
      histBefore := HistRows(Root);
      RepTrace('before ClozeElement ' + IntToStr(i + 1));
      ok := smcloze.ClozeElement(C, extractSlot, czsel, czres);
      RepTrace('after ClozeElement ' + IntToStr(i + 1) + ' ok=' + BoolToStr(ok, True));
      Rep.Note('CLOZE_MSG|' + czres.Message);
      Rep.Check(Format('ClozeElement %d returns True', [i + 1]), 'True',
        BoolToStr(ok, True), ok);
      slot := czres.NewSlot;
      if slot < 1 then
      begin
        Rep.Note(Format('CLOZE|word=%s|NO SLOT|msg=%s', [word, czres.Message]));
        Continue;
      end;
      SetLength(itemSlots, Length(itemSlots) + 1);
      itemSlots[High(itemSlots)] := slot;
      itemIds[i] := slot;
      r := SlotRec(Root, slot);
      Rep.Note(Format('CLOZE|word=%s|slot=%d|titleId=%d|Qbody=%d|Abody=%d|parentBody=%d|' +
        'title=%s', [word, slot, czres.TitleId, czres.QuestionBodyId,
        czres.AnswerBodyId, czres.ParentBodyId, ElTitle(Root, slot)]));
      Rep.CheckInt(Format('cloze %d type=Item', [i + 1]), TYPE_ITEM, r[EI_TYPE]);
      Rep.CheckAF(Format('cloze %d initial AF = 3.92', [i + 1]), 3.92, AFOf(r, EI_AF), 1e-9);
      Rep.CheckInt(Format('cloze %d initial reps (original: 1)', [i + 1]), 1,
        GetU16(r, EI_REPS));
      Rep.CheckInt(Format('cloze %d initial interval (original: 1)', [i + 1]), 1,
        GetU16(r, EI_IV));
      Rep.CheckInt(Format('cloze %d +40 (original: own/0)', [i + 1]), 0, GetI32(r, EI_HIST));
      Rep.Check(Format('cloze %d title contains [.]', [i + 1]), '[.]',
        ElTitle(Root, slot), Pos('[.]', ElTitle(Root, slot)) > 0);
      Rep.Check(Format('cloze %d question body contains [...]', [i + 1]), '[...]', 'found',
        Pos('[...]', ElementBodyOf(C, slot)) > 0);
      Rep.Check(Format('cloze %d answer body contains the word', [i + 1]), word, 'found',
        Pos(word, czres.AnswerText) > 0);
      Rep.Check(Format('cloze %d answer body differs from question body', [i + 1]),
        'True', BoolToStr(czres.AnswerText <> czres.QuestionText, True),
        czres.AnswerText <> czres.QuestionText);
      conts := ReadAll(ContsPath(Root));
      Rep.CheckInt(Format('cloze %d contents parent', [i + 1]), extractSlot,
        ContRow(conts, slot, CT_PARENT));
      Rep.CheckInt(Format('cloze %d status byte = 1', [i + 1]), 1, r[EI_STATUS]);
      Rep.Check(Format('cloze %d is in priority.sub', [i + 1]), 'True',
        IntToStr(PrioPos(PrioIds(Root), slot)), PrioPos(PrioIds(Root), slot) > 0);
      Rep.CheckInt(Format('cloze %d repetitions.dat = interval+1 (2)', [i + 1]), 2,
        RepsAt(Root, slot));
      Rep.CheckInt(Format('cloze %d appends no history row', [i + 1]), histBefore,
        HistRows(Root));
    end;
    Rep.Check('contents self-consistent after 5 clozes', 'True',
      BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));
    Rep.CheckInt('extract child now has 5 children', 5,
      ContRow(ReadAll(ContsPath(Root)), extractSlot, CT_CHILD));
    { a 2nd queue write is refused too: 5 new items are still missing }
    ok := smcommands.MoveToQueueTail(C, itemIds[0], msg);
    Rep.Note('QUEUE_MOVE_AFTER_CLOZE|ok=' + BoolToStr(ok, True) + '|msg=' + msg);
    added := RebuildQueue(Root);
    Rep.Note(Format('QUEUE_REBUILD_4|added=%d|queue=%s', [added, PrioText(PrioIds(Root))]));
    { 挖空路径已经自己维护队列（P1），重建不需要再补。 }
    Rep.CheckInt('queue rebuild adds nothing (cloze already maintained it)', 0, added);
    Rep.Note('');

    { ================================================= §4 topic scheduling }
    Rep.Note('=== §4 Topic Next repetition chain ===');
    PrintQueue('before topic repeats');
    Rep.Note('-- article topic chain (3 repetitions) --');
    for i := 1 to 3 do
    begin
      oldRec := SlotRec(Root, articleSlot);
      oldInfo := smsched.ReadSchedInfo(oldRec);
      ok := smrealfactor.TopicRepeat(Round(oldInfo.Interval), oldInfo.AF, expIv, expAF, expRatio);
      Rep.Check(Format('article repeat %d formula computable', [i]), 'True',
        BoolToStr(ok, True), ok);
      histBefore := HistRows(Root);
      RepTrace('before LearnRepeatTopic article ' + IntToStr(i));
      ok := LearnRepeatTopic(C, articleSlot, newInfo, desc);
      RepTrace('after LearnRepeatTopic article ' + IntToStr(i) + ' ok=' + BoolToStr(ok, True));
      Rep.Check(Format('article repeat %d returns True', [i]), 'True',
        BoolToStr(ok, True), ok);
      Rep.Note(Format('REPEAT|article|%d|%s', [i, desc]));
      Rep.CheckInt(Format('article repeat %d reps', [i]), oldInfo.Reps + 1, newInfo.Reps);
      Rep.CheckInt(Format('article repeat %d interval', [i]), expIv, Round(newInfo.Interval));
      Rep.CheckInt(Format('article repeat %d interval == Round(old*AF)+1 (task rule)', [i]),
        Round(oldInfo.Interval * oldInfo.AF) + 1, Round(newInfo.Interval));
      Rep.CheckAF(Format('article repeat %d AF', [i]), expAF, newInfo.AF, 1e-9);
      Rep.CheckAF(Format('article repeat %d ratio', [i]), expRatio, newInfo.Ratio, 1e-9);
      Rep.CheckInt(Format('article repeat %d history +1', [i]), histBefore + 1, HistRows(Root));
      r := HistRow(Root, HistRows(Root));
      Rep.CheckInt(Format('article repeat %d history +24=10', [i]), 10, r[H_GRADE]);
      Rep.CheckInt(Format('article repeat %d history +0=slot', [i]), articleSlot,
        GetI32(r, H_ID));
      Rep.CheckInt(Format('article repeat %d +40 points at new row', [i]),
        HistRows(Root), GetI32(SlotRec(Root, articleSlot), EI_HIST));
      MakeDue(Root, articleSlot, expIv);
    end;
    Rep.Note(Format('ARTICLE_CHAIN|iv=%.4g|reps=%d|AF=%.13f',
      [newInfo.Interval, newInfo.Reps, newInfo.AF]));

    Rep.Note('-- extract topic chain (2 repetitions, independent of parent) --');
    afBefore := AFOf(SlotRec(Root, articleSlot), EI_AF);
    histBefore := GetI32(SlotRec(Root, articleSlot), EI_HIST);
    for i := 1 to 2 do
    begin
      oldRec := SlotRec(Root, extractSlot);
      oldInfo := smsched.ReadSchedInfo(oldRec);
      ok := smrealfactor.TopicRepeat(Round(oldInfo.Interval), oldInfo.AF, expIv, expAF, expRatio);
      Rep.Check(Format('extract repeat %d formula computable', [i]), 'True',
        BoolToStr(ok, True), ok);
      ok := LearnRepeatTopic(C, extractSlot, newInfo, desc);
      Rep.Check(Format('extract repeat %d returns True', [i]), 'True',
        BoolToStr(ok, True), ok);
      Rep.Note(Format('REPEAT|extract|%d|%s', [i, desc]));
      Rep.CheckInt(Format('extract repeat %d reps', [i]), oldInfo.Reps + 1, newInfo.Reps);
      Rep.CheckInt(Format('extract repeat %d interval', [i]), expIv, Round(newInfo.Interval));
      Rep.CheckAF(Format('extract repeat %d AF', [i]), expAF, newInfo.AF, 1e-9);
      Rep.CheckAF(Format('extract repeat %d ratio', [i]), expRatio, newInfo.Ratio, 1e-9);
      MakeDue(Root, extractSlot, expIv);
    end;
    afAfter := AFOf(SlotRec(Root, articleSlot), EI_AF);
    Rep.CheckAF('parent article AF unchanged by child repeats', afBefore, afAfter, 0.0);
    Rep.CheckInt('parent article +40 unchanged by child repeats', histBefore,
      GetI32(SlotRec(Root, articleSlot), EI_HIST));
    Rep.Check('article AF grew above the 1.01 Topic anchor', '>1.01',
      Format('%.9f', [afAfter]), afAfter > 1.01);
    Rep.Note('');

    { ============================================ §3b cloze after a schedule }
    Rep.Note('=== §3b cloze on the repeated article (template inheritance check) ===');
    body := ElementBodyOf(C, articleSlot);
    word := '遗忘曲线';
    ok := FindSel(body, word, sel);
    Rep.Check('§3b word found in repeated article', 'True', BoolToStr(ok, True), ok);
    czsel.StartOffset := sel.StartOffset;
    czsel.EndOffset := sel.EndOffset;
    czsel.Word := word;
    oldInfo := smsched.ReadSchedInfo(SlotRec(Root, articleSlot));
    ok := smcloze.ClozeElement(C, articleSlot, czsel, czres);
    Rep.Check('§3b ClozeElement returns True', 'True', BoolToStr(ok, True), ok);
    lateItemSlot := czres.NewSlot;
    if lateItemSlot > 0 then
    begin
      r := SlotRec(Root, lateItemSlot);
      Rep.Note(Format('CLOZE_LATE|parentReps=%d|parentIv=%.4g|parentHist=%d|' +
        'itemSlot=%d|itemReps=%d|itemIv=%.4g|itemAF=%.9f|itemHist=%d',
        [oldInfo.Reps, oldInfo.Interval, GetI32(SlotRec(Root, articleSlot), EI_HIST),
         lateItemSlot, GetU16(r, EI_REPS), GetU16(r, EI_IV) * 1.0, AFOf(r, EI_AF),
         GetI32(r, EI_HIST)]));
      Rep.CheckInt('§3b new Item reps = 1 (original new-element state)', 1,
        GetU16(r, EI_REPS));
      Rep.CheckInt('§3b new Item interval = 1', 1, GetU16(r, EI_IV));
      Rep.CheckInt('§3b new Item +40 = 0 (no history yet)', 0, GetI32(r, EI_HIST));
      Rep.CheckInt('§3b new Item parent = repeated article slot', articleSlot,
        ContRow(ReadAll(ContsPath(Root)), lateItemSlot, CT_PARENT));
    end
    else
      Rep.Check('§3b late cloze produced an item', 'True', 'False', False);
    added := RebuildQueue(Root);
    Rep.Note(Format('QUEUE_REBUILD_3|added=%d|queue=%s', [added, PrioText(PrioIds(Root))]));
    Rep.Note('');

    { ============================================================== §5 Done }
    Rep.Note('=== §5 Topic Done ===');
    FillChar(rp, SizeOf(rp), 0);
    rp.Scaled := 1;
    rp.Start := 10;
    rp.Length := 5;
    rp.Component := 1;
    ok := WriteReadPoint(Root, articleSlot, rp);
    Rep.Check('set a reading point on the article', 'True', BoolToStr(ok, True), ok);
    ids := PrioIds(Root);
    posBefore := PrioPos(ids, articleSlot);
    if posBefore > 1 then
      LearnPriorityStep(C, articleSlot, -(posBefore - 1), k, msg);
    ids := PrioIds(Root);
    posBefore := PrioPos(ids, articleSlot);
    Rep.CheckInt('article at queue head before Done', 1, posBefore);
    afBefore := AFOf(SlotRec(Root, articleSlot), EI_AF);
    histBefore := HistRows(Root);
    oldInfo := smsched.ReadSchedInfo(SlotRec(Root, articleSlot));
    r := SlotRec(Root, extractSlot);
    newInfo := smsched.ReadSchedInfo(r);
    RepTrace('before LearnDone');
    ok := LearnDone(nil, C, articleSlot, k);
    RepTrace('after LearnDone ok=' + BoolToStr(ok, True));
    Rep.Check('LearnDone returns True', 'True', BoolToStr(ok, True), ok);
    r := SlotRec(Root, articleSlot);
    newInfo := smsched.ReadSchedInfo(r);
    Rep.CheckInt('Done clears reps (+12)', 0, newInfo.Reps);
    Rep.CheckInt('Done clears interval (+16)', 0, Round(newInfo.Interval));
    Rep.CheckAF('Done clears ratio (+34)', 0.0, newInfo.Ratio, 0.0);
    Rep.CheckAF('Done keeps AF (+28) byte-identical', afBefore, newInfo.AF, 0.0);
    Rep.Check('Done appends exactly one history row', IntToStr(histBefore + 1),
      IntToStr(HistRows(Root)), HistRows(Root) = histBefore + 1);
    Rep.CheckInt('Done history +24 = 5', 5, HistRow(Root, HistRows(Root))[H_GRADE]);
    Rep.CheckInt('Done history +0 = slot', articleSlot, GetI32(HistRow(Root, HistRows(Root)), H_ID));
    Rep.CheckInt('Done +40 points at new row', HistRows(Root), GetI32(r, EI_HIST));
    FillChar(rpAfter, SizeOf(rpAfter), 0);
    ok := ReadReadPoint(Root, articleSlot, rpAfter);
    Rep.CheckInt('Done clears reading point start', 0, rpAfter.Start);
    Rep.CheckInt('Done clears reading point length', 0, rpAfter.Length);
    ids := PrioIds(Root);
    posAfter := PrioPos(ids, articleSlot);
    Rep.CheckInt('Done moves article to the queue tail', Length(ids), posAfter);
    Rep.Check('Done leaves the article a Topic', '0', IntToStr(r[EI_TYPE]), r[EI_TYPE] = 0);
    Rep.Check('Done keeps the extract child alive', 'True',
      IntToStr(extractSlot), GetI32(SlotRec(Root, extractSlot), EI_TITLE) <> -1);
    Rep.CheckInt('extract child type still Topic after parent Done', TYPE_TOPIC,
      SlotRec(Root, extractSlot)[EI_TYPE]);
    Rep.Check('extract child still scheduled after parent Done', 'reps>=1',
      IntToStr(smsched.ReadSchedInfo(SlotRec(Root, extractSlot)).Reps),
      smsched.ReadSchedInfo(SlotRec(Root, extractSlot)).Reps >= 1);
    Rep.Check('extract child still in priority.sub after parent Done', 'True',
      IntToStr(PrioPos(PrioIds(Root), extractSlot)), PrioPos(PrioIds(Root), extractSlot) > 0);
    Rep.Note(Format('DONE|statusBefore=%d|statusAfter=%d|repsBefore=%d',
      [1, r[EI_STATUS], oldInfo.Reps]));
    Rep.Note('');

    { ======================================================= §6 item grades }
    Rep.Note('=== §6 Item five grades ===');
    for i := 0 to 4 do
    begin
      slot := itemIds[i];
      if slot < 1 then
      begin
        Rep.Note(Format('SKIP|item%d|cloze failed', [i + 1]));
        Continue;
      end;
      oldRec := SlotRec(Root, slot);
      oldInfo := smsched.ReadSchedInfo(oldRec);
      oldIv := Round(oldInfo.Interval);
      expAF := smrealfactor.NextAF(oldInfo.AF, i + 1);
      expIv := smrealfactor.NominalInterval(oldIv, oldInfo.AF, i + 1);
      expRatio := RatioFor(expIv, oldIv);
      histBefore := HistRows(Root);
      wlBefore := TodayWorkloadCount(C);
      RepTrace('before LearnGrade ' + IntToStr(i + 1));
      ok := LearnGrade(nil, C, slot, i + 1, gradeRes);
      RepTrace('after LearnGrade ' + IntToStr(i + 1) + ' ok=' + BoolToStr(ok, True));
      Rep.Check(Format('grade %d (slot %d) returns True', [i + 1, slot]), 'True',
        BoolToStr(ok, True), ok);
      if ok then
        Rep.Note('GRADE|' + gradeRes.Description);
      r := SlotRec(Root, slot);
      newInfo := smsched.ReadSchedInfo(r);
      Rep.CheckInt(Format('grade %d reps', [i + 1]), oldInfo.Reps + 1, newInfo.Reps);
      Rep.CheckInt(Format('grade %d interval', [i + 1]), expIv, Round(newInfo.Interval));
      Rep.CheckAF(Format('grade %d AF', [i + 1]), expAF, newInfo.AF, 1e-9);
      Rep.CheckAF(Format('grade %d ratio', [i + 1]), expRatio, newInfo.Ratio, 1e-9);
      Rep.CheckInt(Format('grade %d history +1 row', [i + 1]), histBefore + 1, HistRows(Root));
      r := HistRow(Root, HistRows(Root));
      Rep.CheckInt(Format('grade %d history +24=grade', [i + 1]), i + 1, r[H_GRADE]);
      Rep.CheckInt(Format('grade %d history +0=slot', [i + 1]), slot, GetI32(r, H_ID));
      Rep.CheckInt(Format('grade %d +40 points at last row', [i + 1]), HistRows(Root),
        GetI32(SlotRec(Root, slot), EI_HIST));
      Rep.CheckInt(Format('grade %d repetitions.dat = interval+1', [i + 1]),
        Round(newInfo.Interval) + 1, RepsAt(Root, slot));
      wlAfter := TodayWorkloadCount(C);
      Rep.Note(Format('WORKLOAD_AFTER_GRADE|%d|before=%d|after=%d', [i + 1, wlBefore, wlAfter]));
      if (wlBefore >= 0) and (wlAfter >= 0) then
        { 2026-12-03 按原版实测更新：评分**不动**当天计数，
        它只把「旧到期日 −1、新到期日 +1」。
        （旧断言写「今天 +1」，与原版相反。） }
      Rep.CheckInt(Format('grade %d workload today unchanged', [i + 1]), wlBefore, wlAfter)
      else
        { 评分不动当天计数（原版实测），所以两边都应当是 -1（没有今天这条记录）。 }
        Rep.Check(Format('grade %d workload today unchanged (no today record)', [i + 1]),
          'both -1', Format('%d->%d', [wlBefore, wlAfter]),
          (wlBefore < 0) and (wlAfter < 0));
    end;

    Rep.Note('-- second review of item 1 after 3 simulated days --');
    slot := itemIds[0];
    if slot < 1 then
      Rep.Note('SKIP|second review|no item')
    else
    begin
      oldRec := SlotRec(Root, slot);
      oldInfo := smsched.ReadSchedInfo(oldRec);
      MakeDue(Root, slot, 3);
      oldIv := Round(oldInfo.Interval);
      expAF := smrealfactor.NextAF(oldInfo.AF, 4);
      expIv := smrealfactor.NominalInterval(oldIv, oldInfo.AF, 4);
      expRatio := RatioFor(expIv, oldIv);
      histBefore := HistRows(Root);
      ok := LearnGrade(nil, C, slot, 4, gradeRes);
      Rep.Check('second review returns True', 'True', BoolToStr(ok, True), ok);
      newInfo := smsched.ReadSchedInfo(SlotRec(Root, slot));
      Rep.CheckInt('second review reps', oldInfo.Reps + 1, newInfo.Reps);
      Rep.CheckInt('second review interval', expIv, Round(newInfo.Interval));
      Rep.CheckAF('second review AF', expAF, newInfo.AF, 1e-9);
      Rep.CheckAF('second review ratio', expRatio, newInfo.Ratio, 1e-9);
      Rep.CheckInt('second review history +1', histBefore + 1, HistRows(Root));
    end;
    Rep.Note('');

    { ================================================= §7 priority & queues }
    Rep.Note('=== §7 priority / repetitions / workload ===');
    ids := PrioIds(Root);
    Rep.Note('QUEUE|final|' + PrioText(ids));
    Rep.CheckInt('priority.sub entries = live elements', Length(LiveSlots(Root)), Length(ids));
    Rep.CheckInt('Done article stays at queue tail', Length(ids), PrioPos(ids, articleSlot));
    for i := 0 to High(itemSlots) do
      Rep.Check(Format('item %d remains in priority queue', [itemSlots[i]]), 'True',
        IntToStr(PrioPos(ids, itemSlots[i])), PrioPos(ids, itemSlots[i]) > 0);
    r := SlotRec(Root, articleSlot);
    Rep.Check('OutstandingTopics.sub exists', 'True',
      BoolToStr(FileExists(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
        'OutstandingTopics.sub'), True),
      FileExists(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
        'OutstandingTopics.sub'));
    Rep.Check('OutstandingItems.sub exists', 'True',
      BoolToStr(FileExists(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
        'OutstandingItems.sub'), True),
      FileExists(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
        'OutstandingItems.sub'));
    smworkload.LoadWorkload(C, W);
    firstDay := smworkload.CollectionFirstDay(C);
    todayIdx := Trunc(Now) - Trunc(firstDay);
    Rep.Note(Format('WORKLOAD|days=%d|firstDay=%s|todayIdx=%d',
      [Length(W), FormatDateTime('yyyy-mm-dd', firstDay), todayIdx]));
    Rep.Check('workload.dat has a record for today', 'True', IntToStr(todayIdx),
      (todayIdx >= 0) and (todayIdx <= High(W)));
    if (todayIdx >= 0) and (todayIdx <= High(W)) then
      Rep.Note(Format('WORKLOAD|day[%d]=%s|count=%d|items=%d|topics=%d',
        [todayIdx, FormatDateTime('yyyy-mm-dd', W[todayIdx].Date), W[todayIdx].Count,
         W[todayIdx].Items, W[todayIdx].Topics]));
    smworkload.PredictWorkload(C, 7, Wpred);
    Rep.Note('');

    { ======================================================= §8 cross-day }
    Rep.Note('=== §8 cross-day simulation ===');
    if itemIds[0] > 0 then
      MakeDue(Root, itemIds[0], 3);
    if itemIds[1] > 0 then
      MakeDue(Root, itemIds[1], 3);
    if itemIds[2] > 0 then
    begin
      SetLastHistWhen(Root, itemIds[2], Now);
      SetCreated(Root, itemIds[2], Now);
    end;
    { the original persists info\Outstanding*.sub; BuildTodayQueue takes the fast
      path from those files when both exist.  Show that the cached lists are the
      stale ones inherited with the copy, then rebuild without them. }
    Rep.Note(Format('OUTSTANDING_CACHE|topics=%s|items=%s|topicsMtime=%s|itemsMtime=%s',
      [PrioText(ReadIntFile(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
        'OutstandingTopics.sub')),
       PrioText(ReadIntFile(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
        'OutstandingItems.sub')),
       FormatDateTime('yyyy-mm-dd hh:nn:ss',
         FileAge2(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
           'OutstandingTopics.sub')),
       FormatDateTime('yyyy-mm-dd hh:nn:ss',
         FileAge2(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
           'OutstandingItems.sub'))]));
    smworkload.BuildTodayQueue(C, topics, items);
    Rep.Note('DUE|topics=' + PrioText(topics));
    Rep.Note('DUE|items=' + PrioText(items));
    if itemIds[0] > 0 then
      Rep.Check('cached today-queue contains overdue item 1 (stale cache)', 'True',
        IntToStr(PrioPos(items, itemIds[0])), PrioPos(items, itemIds[0]) > 0);

    { rebuild path: temporarily hide the cached Outstanding files }
    RenameFile(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
      'OutstandingTopics.sub',
      IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'OutstandingTopics.sub.x');
    RenameFile(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
      'OutstandingItems.sub',
      IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'OutstandingItems.sub.x');
    smworkload.BuildTodayQueue(C, topics, items);
    Rep.Note('DUE_REBUILD|topics=' + PrioText(topics));
    Rep.Note('DUE_REBUILD|items=' + PrioText(items));
    Rep.Check('rebuilt today-queue (no cache) picks up new due elements', '>3',
      IntToStr(Length(items) + Length(topics)), (Length(items) + Length(topics)) > 3);
    if itemIds[0] > 0 then
      Rep.Check('rebuilt today-queue contains overdue item 1', 'True',
        IntToStr(PrioPos(items, itemIds[0])), PrioPos(items, itemIds[0]) > 0);
    Rep.Check('rebuilt today-queue does NOT contain the Done article', 'True',
      IntToStr(PrioPos(topics, articleSlot)), PrioPos(topics, articleSlot) = 0);
    RenameFile(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
      'OutstandingTopics.sub.x',
      IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'OutstandingTopics.sub');
    RenameFile(IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim +
      'OutstandingItems.sub.x',
      IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'OutstandingItems.sub');
    if itemIds[1] > 0 then
      { 2026-12-03 按逐字节核验更新：
        itemIds[1] 在 §6 被评 Fail 后 interval=4，§8 的 MakeDue(...,3) 只把 +20 往前挪 3 天，
        于是 nextDay = (今天-3) + 4 = 今天+1 —— 它**本来就不是到期**。
        正确的断言是「不在今天的队列里」；正面情形由 itemIds[0]（真逾期）覆盖。 }
      Rep.Check('item 2 is NOT in today''s queue (nextDay = today+1)', '0',
        IntToStr(PrioPos(items, itemIds[1])), PrioPos(items, itemIds[1]) = 0);

    nc := uLearnForm.SelectDueElements(C, Now, True, cands);
    Rep.Note(Format('LEARN_QUEUE|n=%d', [nc]));
    for j := 0 to nc - 1 do
      Rep.Note(Format('LEARN_QUEUE|slot=%d|reps=%d|iv=%.4g|new=%s',
        [cands[j].Slot, cands[j].Reps, cands[j].Interval,
         BoolToStr(cands[j].NewItem, True)]));
    Rep.Check('Learn queue contains the overdue Items', '>=2', IntToStr(nc), nc >= 2);
    ok := False;
    for j := 0 to nc - 1 do
      if cands[j].Slot = extractSlot then
        ok := True;
    Rep.Check('Learn queue contains a Topic (extract)', 'True', BoolToStr(ok, True), ok);
    ok := False;
    for j := 0 to nc - 1 do
      if (articleSlot > 0) and (cands[j].Slot = articleSlot) then
        ok := True;
    Rep.Check('Learn queue contains the Done article', 'False', BoolToStr(ok, True),
      not ok);

    Rep.Note('');
    DumpAll(Rep, Root, 'final');
    Rep.Note(Format('TOTAL|checks=%d|fails=%d', [Rep.Checks, Rep.Fails]));
    if Rep.Fails = 0 then
      Rep.Note('RESULT: all checks passed')
    else
      Rep.Note('RESULT: FAILED');
   except
    on E: Exception do
    begin
      RepTrace('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      Rep.Note('EXCEPTION|' + E.ClassName + '|' + E.Message);
      Rep.Note(Format('TOTAL|checks=%d|fails=%d', [Rep.Checks, Rep.Fails + 1]));
    end;
   end;
  finally
    C.Free;
  end;

  Rep.Lines.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testworkflow_out.txt');
  WriteLn(Rep.Lines.Text);
  if Rep.Fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
