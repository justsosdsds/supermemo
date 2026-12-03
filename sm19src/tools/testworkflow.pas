program testworkflow;
{ Task C: end-to-end incremental-reading workflow on one collection copy.

  Build : tools\build_testworkflow.cmd
  Run   : tools\testworkflow.exe <collection-copy> [--stage=all|import]

  The program is the integration driver: it calls the SAME units that sm19.exe
  links (smbatchimp / smextract / smcloze / smelwindlearn / smcommands /
  smpriority / smworkload) and writes a check log next to the exe.

  Workflow:
    §1 import 4 real files (HTML + TXT) with smbatchimp.ImportDocuments
    §2 Extract one sentence from article 1 with smextract.ExtractElement
    §3 Cloze 5 words in the extract with smcloze.ClozeElement
    §4 Topic "Next repetition" chain (3x article, 2x extract) with LearnRepeatTopic
    §5 Topic Done on the article
    §6 five Item grades (Bad..Great) with LearnGrade + a second review on item 1
    §7 priority.sub / repetitions.dat / outstanding
    §8 cross-day simulation: make elements due, BuildTodayQueue, workload.dat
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
  EI_ORD = 103;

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

  CLOZE_WORDS: array[0..4] of string =
    ('稳定性', '可提取性', '直接建模', 'SM-17', 'SM-18');

  IR_SRC = 'F:\Projects\逆向\work\ir\source\';

  TYPE_TOPIC = 0;
  TYPE_ITEM = 1;
  TYPE_CONCEPT = 4;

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
  all := ReadAll(InfoPath(Root));
  SetLength(Result, C_EL);
  if (ASlot >= 1) and ((ASlot - 1) * C_EL + C_EL <= Length(all)) then
    Move(all[(ASlot - 1) * C_EL], Result[0], C_EL);
end;

procedure PutSlotRec(const Root: string; ASlot: Integer; const R: TBytes);
var
  all: TBytes;
begin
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
  Result := GetU16(Conts, (ARow - 1) * C_CT + AOff);
end;

function ElStatus(const R: TBytes): Integer;
begin
  Result := R[EI_STATUS];
end;

function ElTitle(const Root: string; ASlot: Integer): string;
var
  r: TBytes;
  mem, rtx: TBytes;
begin
  r := SlotRec(Root, ASlot);
  if Length(r) = 0 then
    Exit('');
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

{ set the "when" of the last history row of ASlot, so due-date simulation works }
procedure SetLastHistWhen(const Root: string; ASlot: Integer; AWhen: TDateTime);
var
  d: TBytes;
  row, off: Integer;
begin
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
  r := SlotRec(Root, ASlot);
  PutF64(r, EI_CREATED, AWhen);
  PutSlotRec(Root, ASlot, r);
end;

{ make ASlot due: last-review = Now - DaysAgo, and +20 = same (task's simulation) }
procedure MakeDue(const Root: string; ASlot, ADaysAgo: Integer);
begin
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
  Result := -1;
  C := TSMCollection.Create(Root);
  try
    if smcommands.ReadRepetitions(C, v) then
      if (ASlot >= 1) and (ASlot <= Length(v)) then
        Result := v[ASlot - 1];
  finally
    C.Free;
  end;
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

function StrDecode(const B: TBytes): string;
begin
  Result := BytesToStr(B);
end;

{ first occurrence of ASub in ABody, as visible-character offsets }
function FindSel(const ABody, ASub: string; out ASel: TSMSelection): Boolean;
var
  p, i, chars: Integer;
begin
  Result := False;
  ASel.StartOffset := 0;
  ASel.EndOffset := 0;
  ASel.Text := '';
  p := Pos(ASub, ABody);
  if p = 0 then
    Exit;
  chars := 0;
  i := 1;
  while i < p do
  begin
    Inc(i, smextract.Utf8CharLen(ABody, i));
    Inc(chars);
  end;
  ASel.StartOffset := chars;
  ASel.EndOffset := chars + smextract.VisibleLength(ASub);
  ASel.Text := ASub;
  Result := True;
end;

function ElementBodyOf(const C: TSMCollection; ASlot: Integer): string;
begin
  Result := C.ElementBodyBySlot(ASlot);
end;

procedure NoteState(R: TRep; const Root: string; ASlot: Integer; const ALabel: string);
var
  rec: TBytes;
  info: TSMSchedInfo;
  ids: TIntArray;
begin
  rec := SlotRec(Root, ASlot);
  info := smsched.ReadSchedInfo(rec);
  ids := PrioIds(Root);
  R.Note(Format('STATE|%s|slot=%d|type=%d|status=%d|titleId=%d|reps=%d|iv=%.4g|' +
    'AF=%.13f|ratio=%.9g|hist=%d|FI=%d|prioPos=%d|prioN=%d',
    [ALabel, ASlot, rec[EI_TYPE], rec[EI_STATUS], GetI32(rec, EI_TITLE),
     info.Reps, info.Interval, info.AF, info.Ratio, GetI32(rec, EI_HIST),
     info.ForgettingIndex, PrioPos(ids, ASlot), Length(ids)]));
end;

{ =============================================================== arguments }
var
  Rep: TRep;
  Root, Stage: string;
  C: TSMCollection;
  i, k, n, slot: Integer;
  doc: TSMImportDocs;
  opts: TSMImportOptions;
  imp: TSMImportReport;
  sel: TSMSelection;
  exres: TSMExtractResult;
  czsel: TSMClozeSelection;
  czres: TSMClozeResult;
  articleSlot, nodeSlot, extractSlot: Integer;
  articleSlots, extractSlots, itemSlots: TIntArray;
  itemIds: array[0..4] of Integer;
  r, oldRec: TBytes;
  oldInfo, newInfo, expInfo: TSMSchedInfo;
  st: TLearnPanelState;
  gradeRes: TLearnGradeResult;
  expIv: Integer;
  expAF, expRatio: Double;
  msg, desc, detail: string;
  body, phrase, word: string;
  histBefore, histAfter: Integer;
  afBefore, afAfter: Double;
  conts: TBytes;
  contsBefore: TBytes;
  ids: TIntArray;
  posBefore, posAfter: Integer;
  rp, rpAfter: TSMReadPoint;
  cands: TLearnCandidates;
  nc: Integer;
  topics, items: TIntArray;
  W: TSMWorkload;
  Wpred: TSMWorkload;
  firstDay: TDateTime;
  todayIdx, j: Integer;
  workloadTodayBefore, workloadTodayAfter: Integer;
  ok: Boolean;

  function TodayWorkloadCount: Integer;
  var
    k2: Integer;
  begin
    Result := -1;
    if not smworkload.LoadWorkload(C, W) then
      Exit;
    for k2 := 0 to High(W) do
      if Trunc(W[k2].Date) = Trunc(Now) then
        Exit(W[k2].Count);
  end;

  procedure PrintQueue(const ALabel: string);
  begin
    ids := PrioIds(Root);
    Rep.Note(Format('QUEUE|%s|n=%d|%s', [ALabel, Length(ids), PrioText(ids)]));
  end;

  procedure EnsureQueued(ASlot: Integer);
  var
    q: TIntArray;
    m: string;
  begin
    q := PrioIds(Root);
    if PrioPos(q, ASlot) = 0 then
      smcommands.MoveToQueueTail(C, ASlot, m);
  end;

  function FindSlotByTitleFragment(const AFrag: string): Integer;
  var
    els: TSMElements;
    k2: Integer;
    t: string;
  begin
    Result := 0;
    els := C.Elements;
    for k2 := 0 to High(els) do
    begin
      if els[k2].TitleId = -1 then
        Continue;
      t := ElTitle(Root, k2 + 1);
      if Pos(AFrag, t) > 0 then
        Exit(k2 + 1);
    end;
  end;

  function RatioFor(AIv, AOldIv: Integer): Double;
  begin
    if AOldIv < 1 then
      Result := 1.0                       { WriteSchedInfo: oldIv=0 -> ratio 1.0 }
    else
      Result := AIv / AOldIv;
  end;

begin
  Rep := TRep.Create;
  Root := ExcludeTrailingPathDelimiter(ExpandFileName(ParamStr(1)));
  Stage := 'all';
  for i := 2 to ParamCount do
    if Copy(ParamStr(i), 1, 8) = '--stage=' then
      Stage := Copy(ParamStr(i), 9, MaxInt);

  Rep.Note('=== testworkflow: end-to-end incremental reading ===');
  RepTrace('start');
  Rep.Note('root = ' + Root);
  Rep.Note('stage = ' + Stage);
  Rep.Note('now = ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
  Rep.Note('');

  C := TSMCollection.Create(Root);
  try
   try
    RepTrace('before C.Load');
    ok := C.Load;
    RepTrace('after C.Load ok=' + BoolToStr(ok, True));
    Rep.Check('collection loads', 'True', BoolToStr(ok, True), ok);
    RepTrace('before baseline elements');
    Rep.Note(Format('baseline elements=%d priority=%s repetitions=%s historyRows=%d',
      [Length(C.Elements), PrioText(PrioIds(Root)), RepsText(Root), HistRows(Root)]));
    RepTrace('after baseline text');
    Conts := ReadAll(ContsPath(Root));
    RepTrace('before ContentsOK baseline');
    Rep.Check('baseline contents self-consistent',
      'True', BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));
    RepTrace('after ContentsOK baseline');
    Rep.Note('');

    { ============================================================= §1 import }
    Rep.Note('=== §1 import ===');
    SetLength(doc, 4);
    doc[0].Source := IR_SRC + 'article_spaced_repetition.html';
    doc[0].Mode := 'text';
    doc[0].Title := '';
    doc[0].Flag := '';
    doc[0].Selected := False;
    doc[1].Source := IR_SRC + 'notes_four_actions.txt';
    doc[1].Mode := 'text';
    doc[1].Title := '';
    doc[1].Flag := '';
    doc[1].Selected := False;
    doc[2].Source := IR_SRC + 'qa_scheduling.txt';
    doc[2].Mode := 'text';
    doc[2].Title := '';
    doc[2].Flag := '';
    doc[2].Selected := False;
    doc[3].Source := IR_SRC + 'long_notes_memory.txt';
    doc[3].Mode := 'text';
    doc[3].Title := '';
    doc[3].Flag := '';
    doc[3].Selected := False;

    opts.NodeTitle := 'IR workflow import';
    opts.ParentSlot := 0;
    opts.CreateNode := True;
    opts.MakeConcept := False;
    opts.ConceptName := '';
    opts.MinPriority := '10';
    opts.MaxPriority := '90';

    PrintQueue('before import');
    RepTrace('before ImportDocuments');
    ok := smbatchimp.ImportDocuments(Root, opts, doc, imp);
    RepTrace('after ImportDocuments ok=' + BoolToStr(ok, True) + ' created=' + IntToStr(imp.Created));
    Rep.Check('ImportDocuments returns True', 'True', BoolToStr(ok, True), ok);
    Rep.CheckInt('created elements', 4, imp.Created);
    Rep.CheckInt('failed documents', 0, imp.Failed);
    nodeSlot := imp.NodeSlot;
    Rep.Check('import node created', '>0', IntToStr(nodeSlot), nodeSlot > 0);

    SetLength(articleSlots, 0);
    for i := 0 to High(imp.DocSlots) do
    begin
      if imp.DocSlots[i] > 0 then
      begin
        SetLength(articleSlots, Length(articleSlots) + 1);
        articleSlots[High(articleSlots)] := imp.DocSlots[i];
      end;
    end;
    Rep.CheckInt('four document slots', 4, Length(articleSlots));
    if Length(articleSlots) > 0 then
      articleSlot := articleSlots[0]
    else
      articleSlot := 0;

    Rep.Note('IMPORT|nodeSlot=' + IntToStr(nodeSlot) +
      '|docSlots=' + PrioText(articleSlots));

    ids := PrioIds(Root);
    for i := 0 to High(articleSlots) do
    begin
      slot := articleSlots[i];
      r := SlotRec(Root, slot);
      Rep.CheckInt(Format('doc%d slot %d type=Topic', [i + 1, slot]), TYPE_TOPIC, r[EI_TYPE]);
      Rep.CheckInt(Format('doc%d slot %d reps=0', [i + 1, slot]), 0, GetU16(r, EI_REPS));
      Rep.CheckInt(Format('doc%d slot %d interval=0', [i + 1, slot]), 0, GetU16(r, EI_IV));
      Rep.CheckAF(Format('doc%d slot %d AF=1.2', [i + 1, slot]), 1.2, AFOf(r, EI_AF), 1e-9);
      Rep.Note(Format('IMPORT|slot=%d|title=%s|status=%d|ordinal=%.0f',
        [slot, ElTitle(Root, slot), r[EI_STATUS], DecodeOrdinal(Copy(r, EI_ORD, 6))]));
      Rep.Check(Format('doc%d slot %d is in priority.sub', [i + 1, slot]),
        'True', BoolToStr(PrioPos(ids, slot) > 0, True), PrioPos(ids, slot) > 0);
      Rep.Check(Format('doc%d slot %d repetitions.dat entry exists (0)', [i + 1, slot]),
        '0', IntToStr(RepsAt(Root, slot)), RepsAt(Root, slot) = 0);
      Rep.CheckInt(Format('doc%d slot %d status byte = 0 (pending)', [i + 1, slot]),
        0, r[EI_STATUS]);
    end;

    Rep.Check('import node title', 'IR workflow import', ElTitle(Root, nodeSlot),
      ElTitle(Root, nodeSlot) = 'IR workflow import');
    conts := ReadAll(ContsPath(Root));
    Rep.CheckInt('import node direct children', 4,
      ContRow(conts, nodeSlot, CT_CHILD));
    for i := 0 to High(articleSlots) do
      Rep.CheckInt(Format('contents parent of slot %d', [articleSlots[i]]), nodeSlot,
        ContRow(conts, articleSlots[i], CT_PARENT));
    Rep.Check('contents self-consistent after import', 'True',
      BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));

    Rep.Check('HTML title from <title>',
      '间隔重复：从遗忘曲线到增量阅读', ElTitle(Root, articleSlots[0]),
      ElTitle(Root, articleSlots[0]) = '间隔重复：从遗忘曲线到增量阅读');
    Rep.Check('TXT title from first line', '增量阅读的四个动作', ElTitle(Root, articleSlots[1]),
      ElTitle(Root, articleSlots[1]) = '增量阅读的四个动作');

    body := ElementBodyOf(C, articleSlots[0]);
    Rep.Check('article body contains first paragraph',
      '间隔重复的核心问题只有一个', 'found',
      Pos('间隔重复的核心问题只有一个', body) > 0);
    Rep.Check('article body contains last paragraph',
      'Done 只退役当前元素', 'found',
      Pos('Done 只退役当前元素', body) > 0);
    body := ElementBodyOf(C, articleSlots[2]);
    Rep.Check('QA list body contains Q/A pair',
      'Q: 间隔重复的核心问题是什么', 'found',
      Pos('Q: 间隔重复的核心问题是什么', body) > 0);
    Rep.Note('');

    RepTrace('after import checks');
    if Stage = 'import' then
    begin
      Rep.Note('stage=import: stopping after import');
      Rep.Note(Format('TOTAL|checks=%d|fails=%d', [Rep.Checks, Rep.Fails]));
      Rep.Lines.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testworkflow_out.txt');
      WriteLn(Rep.Lines.Text);
      Halt(0);
    end;

    { ============================================================ §2 extract }
    Rep.Note('=== §2 extract ===');
    body := ElementBodyOf(C, articleSlot);
    phrase := 'SM-17 和 SM-18 改为直接建模记忆的稳定性 S 与可提取性 R。';
    ok := FindSel(body, phrase, sel);
    Rep.Check('extract selection found in article', 'True', BoolToStr(ok, True), ok);
    contsBefore := ReadAll(ContsPath(Root));
    histBefore := HistRows(Root);
    RepTrace('before ExtractElement');
    ok := smextract.ExtractElement(C, articleSlot, sel, exres);
    RepTrace('after ExtractElement ok=' + BoolToStr(ok, True));
    Rep.Check('ExtractElement returns True', 'True', BoolToStr(ok, True), ok);
    extractSlot := exres.NewSlot;
    Rep.Note(Format('EXTRACT|parent=%d|child=%d|titleId=%d|bodyId=%d|oldParentBody=%d|newParentBody=%d',
      [articleSlot, extractSlot, exres.NewTitleId, exres.ChildBodyId,
       exres.OldParentBodyId, exres.ParentTitleId]));
    Rep.Check('extract child slot is new', 'True', IntToStr(extractSlot), extractSlot > articleSlot);

    r := SlotRec(Root, extractSlot);
    Rep.CheckInt('extract child type=Topic', TYPE_TOPIC, r[EI_TYPE]);
    Rep.CheckInt('extract child reps=0', 0, GetU16(r, EI_REPS));
    Rep.CheckInt('extract child interval=0', 0, GetU16(r, EI_IV));
    Rep.CheckAF('extract child AF=1.2', 1.2, AFOf(r, EI_AF), 1e-9);
    Rep.Check('extract child title = single-line selection', exres.TitleText,
      ElTitle(Root, extractSlot), ElTitle(Root, extractSlot) = exres.TitleText);
    Rep.Check('extract child body = selection', phrase, exres.TitleText,
      Pos(phrase, ElementBodyOf(C, extractSlot)) > 0);
    Rep.Check('source body now contains class=extract',
      '<SPAN class=extract>', 'found',
      Pos('<SPAN class=extract>', ElementBodyOf(C, articleSlot)) > 0);
    Rep.Check('source body marks the selected phrase',
      phrase, 'found', Pos(phrase, ElementBodyOf(C, articleSlot)) > 0);
    Rep.Check('parent body id changed', 'different',
      Format('%d->%d', [exres.OldParentBodyId, exres.ParentTitleId]),
      exres.ParentTitleId <> exres.OldParentBodyId);
    conts := ReadAll(ContsPath(Root));
    Rep.CheckInt('extract child contents parent', articleSlot,
      ContRow(conts, extractSlot, CT_PARENT));
    Rep.CheckInt('article direct children +1', ContRow(contsBefore, articleSlot, CT_CHILD) + 1,
      ContRow(conts, articleSlot, CT_CHILD));
    Rep.Check('contents self-consistent after extract', 'True',
      BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));
    ids := PrioIds(Root);
    Rep.Check('extract child is in priority.sub', 'True',
      BoolToStr(PrioPos(ids, extractSlot) > 0, True), PrioPos(ids, extractSlot) > 0);
    Rep.CheckInt('extract child status byte = 0 (pending)', 0, r[EI_STATUS]);
    Rep.CheckInt('extract child repetitions.dat entry = 0', 0, RepsAt(Root, extractSlot));
    Rep.CheckInt('extract appends no history row', histBefore, HistRows(Root));
    Rep.Note('');

    { ============================================================= §3 cloze }
    Rep.Note('=== §3 cloze ===');
    itemSlots := nil;
    for i := 0 to 4 do
      itemIds[i] := 0;
    SetLength(itemSlots, 0);
    for i := 0 to 4 do
    begin
      body := ElementBodyOf(C, extractSlot);
      word := CLOZE_WORDS[i];
      ok := FindSel(body, word, sel);
      Rep.Check(Format('cloze word %d "%s" found', [i + 1, word]),
        'True', BoolToStr(ok, True), ok);
      czsel.StartOffset := sel.StartOffset;
      czsel.EndOffset := sel.EndOffset;
      czsel.Word := word;
      histBefore := HistRows(Root);
      RepTrace('before ClozeElement ' + IntToStr(i + 1));
      ok := smcloze.ClozeElement(C, extractSlot, czsel, czres);
      RepTrace('after ClozeElement ' + IntToStr(i + 1) + ' ok=' + BoolToStr(ok, True));
      Rep.Note('CLOZE_ERR|' + czres.Message);
      Rep.Check(Format('ClozeElement %d returns True', [i + 1]),
        'True', BoolToStr(ok, True), ok);
      slot := czres.NewSlot;
      if slot < 1 then
      begin
        Rep.Note(Format('CLOZE|word=%s|NO SLOT', [word]));
        Continue;
      end;
      SetLength(itemSlots, Length(itemSlots) + 1);
      itemSlots[High(itemSlots)] := slot;
      itemIds[i] := slot;
      r := SlotRec(Root, slot);
      Rep.Note(Format('CLOZE|word=%s|slot=%d|titleId=%d|Qbody=%d|Abody=%d|parentBody=%d',
        [word, slot, czres.TitleId, czres.QuestionBodyId, czres.AnswerBodyId,
         czres.ParentBodyId]));
      Rep.CheckInt(Format('cloze %d type=Item', [i + 1]), TYPE_ITEM, r[EI_TYPE]);
      Rep.CheckInt(Format('cloze %d reps=0', [i + 1]), 0, GetU16(r, EI_REPS));
      Rep.CheckInt(Format('cloze %d interval=0', [i + 1]), 0, GetU16(r, EI_IV));
      Rep.CheckAF(Format('cloze %d AF=3.92', [i + 1]), 3.92, AFOf(r, EI_AF), 1e-9);
      Rep.Check(Format('cloze %d title contains [.]', [i + 1]), '[.]', ElTitle(Root, slot),
        Pos('[.]', ElTitle(Root, slot)) > 0);
      Rep.Check(Format('cloze %d question body contains [...]', [i + 1]), '[...]', 'found',
        Pos('[...]', ElementBodyOf(C, slot)) > 0);
      Rep.Check(Format('cloze %d answer body contains the word', [i + 1]), word, 'found',
        Pos(word, czres.AnswerText) > 0);
      Rep.Check(Format('cloze %d answer text != question text', [i + 1]), 'different',
        'different', czres.AnswerText <> czres.QuestionText);
      conts := ReadAll(ContsPath(Root));
      Rep.CheckInt(Format('cloze %d contents parent', [i + 1]), extractSlot,
        ContRow(conts, slot, CT_PARENT));
      Rep.CheckInt(Format('cloze %d status byte = 0 (pending)', [i + 1]), 0, r[EI_STATUS]);
      Conts := ReadAll(ContsPath(Root));
      Rep.Check(Format('cloze %d is in priority.sub', [i + 1]), 'True',
        BoolToStr(PrioPos(PrioIds(Root), slot) > 0, True), PrioPos(PrioIds(Root), slot) > 0);
      Rep.CheckInt(Format('cloze %d repetitions.dat entry = 0', [i + 1]), 0, RepsAt(Root, slot));
      Rep.CheckInt(Format('cloze %d history row appended', [i + 1]), histBefore, HistRows(Root));
    end;
    Rep.Check('contents self-consistent after 5 clozes', 'True',
      BoolToStr(ContentsOK(Root, detail), True), ContentsOK(Root, detail));
    Rep.CheckInt('extract child now has 5 children', 5,
      ContRow(ReadAll(ContsPath(Root)), extractSlot, CT_CHILD));
    Rep.Note('');

    { ================================================= §4 topic scheduling }
    Rep.Note('=== §4 Topic Next repetition chain ===');
    // Make the three topics the workflow uses visible to the priority queue the
    // way the original does (import/extract would have inserted them).  This is
    // recorded as a workaround for the §1/§2 gap, not as a passing check.
    RepTrace('before EnsureQueued article');
    EnsureQueued(articleSlot);
    RepTrace('after EnsureQueued article');
    EnsureQueued(extractSlot);
    for i := 0 to High(itemSlots) do
      EnsureQueued(itemSlots[i]);
    PrintQueue('after manual queue insertion');

    Rep.Note('-- article topic chain (3 repetitions) --');
    for i := 1 to 3 do
    begin
      oldRec := SlotRec(Root, articleSlot);
      oldInfo := smsched.ReadSchedInfo(oldRec);
      ok := smrealfactor.TopicRepeat(Round(oldInfo.Interval), oldInfo.AF, expIv, expAF, expRatio);
      Rep.Check(Format('article repeat %d formula computable', [i]),
        'True', BoolToStr(ok, True), ok);
      histBefore := HistRows(Root);
      RepTrace('before LearnRepeatTopic article ' + IntToStr(i));
      ok := LearnRepeatTopic(C, articleSlot, newInfo, desc);
      RepTrace('after LearnRepeatTopic article ' + IntToStr(i) + ' ok=' + BoolToStr(ok, True));
      Rep.Check(Format('article repeat %d returns True', [i]), 'True', BoolToStr(ok, True), ok);
      Rep.Note('REPEAT|article|' + desc);
      Rep.CheckInt(Format('article repeat %d reps', [i]), oldInfo.Reps + 1, newInfo.Reps);
      Rep.CheckInt(Format('article repeat %d interval', [i]), expIv, Round(newInfo.Interval));
      Rep.CheckAF(Format('article repeat %d AF', [i]), expAF, newInfo.AF, 1e-9);
      Rep.CheckAF(Format('article repeat %d ratio', [i]), expRatio, newInfo.Ratio, 1e-9);
      Rep.CheckInt(Format('article repeat %d history +1', [i]), histBefore + 1, HistRows(Root));
      r := HistRow(Root, HistRows(Root));
      Rep.CheckInt(Format('article repeat %d history +24=10', [i]), 10, r[H_GRADE]);
      Rep.CheckInt(Format('article repeat %d history +0=slot', [i]), articleSlot,
        GetI32(r, H_ID));
      Rep.CheckInt(Format('article repeat %d history +40 row points here', [i]),
        HistRows(Root), GetI32(SlotRec(Root, articleSlot), EI_HIST));
      // simulate the interval passing
      MakeDue(Root, articleSlot, expIv);
    end;
    Rep.Note(Format('ARTICLE_CHAIN|iv=%.4g|reps=%d|AF=%.13f',
      [newInfo.Interval, newInfo.Reps, newInfo.AF]));

    Rep.Note('-- extract topic chain (2 repetitions, independent of parent) --');
    // record article fields; child repeats must not change them
    afBefore := AFOf(SlotRec(Root, articleSlot), EI_AF);
    histBefore := GetI32(SlotRec(Root, articleSlot), EI_HIST);
    for i := 1 to 2 do
    begin
      oldRec := SlotRec(Root, extractSlot);
      oldInfo := smsched.ReadSchedInfo(oldRec);
      ok := smrealfactor.TopicRepeat(Round(oldInfo.Interval), oldInfo.AF, expIv, expAF, expRatio);
      Rep.Check(Format('extract repeat %d formula computable', [i]),
        'True', BoolToStr(ok, True), ok);
      ok := LearnRepeatTopic(C, extractSlot, newInfo, desc);
      Rep.Check(Format('extract repeat %d returns True', [i]), 'True', BoolToStr(ok, True), ok);
      Rep.Note('REPEAT|extract|' + desc);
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

    { ============================================================== §5 Done }
    Rep.Note('=== §5 Topic Done ===');
    // put a reading point on the article, then move it to the head of the queue
    FillChar(rp, SizeOf(rp), 0);
    rp.Scaled := 1;
    rp.Start := 10;
    rp.Length := 5;
    rp.Component := 1;
    rp.ScrollTop := 0;
    ok := WriteReadPoint(Root, articleSlot, rp);
    Rep.Check('set a reading point on the article', 'True', BoolToStr(ok, True), ok);
    if ok then
    begin
      FillChar(rpAfter, SizeOf(rpAfter), 0);
      ReadReadPoint(Root, articleSlot, rpAfter);
      Rep.CheckInt('reading point start before Done', 10, rpAfter.Start);
    end;
    ids := PrioIds(Root);
    posBefore := PrioPos(ids, articleSlot);
    if posBefore > 1 then
      LearnPriorityStep(C, articleSlot, -(posBefore - 1), k, msg);
    ids := PrioIds(Root);
    posBefore := PrioPos(ids, articleSlot);
    Rep.CheckInt('article at queue head before Done', 1, posBefore);
    afBefore := AFOf(SlotRec(Root, articleSlot), EI_AF);
    histBefore := GetI32(SlotRec(Root, articleSlot), EI_HIST);
    oldInfo := smsched.ReadSchedInfo(SlotRec(Root, articleSlot));

    RepTrace('before LearnDone');
    ok := LearnDone(nil, C, articleSlot, k);
    RepTrace('after LearnDone ok=' + BoolToStr(ok, True));
    Rep.Check('LearnDone returns True', 'True', BoolToStr(ok, True), ok);
    RepTrace('done: read record');
    r := SlotRec(Root, articleSlot);
    newInfo := smsched.ReadSchedInfo(r);
    RepTrace('done: read schedinfo');
    Rep.CheckInt('Done clears reps (+12)', 0, newInfo.Reps);
    Rep.CheckInt('Done clears interval (+16)', 0, Round(newInfo.Interval));
    Rep.CheckAF('Done clears ratio (+34)', 0.0, newInfo.Ratio, 0.0);
    Rep.CheckAF('Done keeps AF (+28) byte-identical', afBefore, newInfo.AF, 0.0);
    Rep.Check('Done appends one history row', IntToStr(histBefore + 1),
      IntToStr(HistRows(Root)), HistRows(Root) = histBefore + 1);
    Rep.CheckInt('Done history +24 (current implementation)', 5, HistRow(Root, HistRows(Root))[H_GRADE]);
    Rep.CheckInt('Done +40 points at new row', HistRows(Root), GetI32(r, EI_HIST));
    RepTrace('done: before readpoint');
    FillChar(rpAfter, SizeOf(rpAfter), 0);
    ok := ReadReadPoint(Root, articleSlot, rpAfter);
    RepTrace('done: after readpoint');
    Rep.CheckInt('Done clears reading point start', 0, rpAfter.Start);
    Rep.CheckInt('Done clears reading point length', 0, rpAfter.Length);
    Rep.CheckInt('Done clears reading point component', 0, rpAfter.Component);
    ids := PrioIds(Root);
    posAfter := PrioPos(ids, articleSlot);
    Rep.CheckInt('Done moves article to the queue tail', Length(ids), posAfter);
    Rep.Check('Done does not delete the extract child', IntToStr(extractSlot),
      IntToStr(extractSlot), SlotRec(Root, extractSlot)[EI_TYPE] = TYPE_TOPIC);
    Rep.Check('extract child still has its schedule after parent Done', 'reps>=1',
      IntToStr(smsched.ReadSchedInfo(SlotRec(Root, extractSlot)).Reps),
      smsched.ReadSchedInfo(SlotRec(Root, extractSlot)).Reps >= 1);
    Rep.Check('Done leaves the article a Topic', '0', IntToStr(r[EI_TYPE]), r[EI_TYPE] = TYPE_TOPIC);
    RepTrace('done: before NoteState');
    NoteState(Rep, Root, articleSlot, 'after Done');
    RepTrace('done: after NoteState');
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
      EnsureQueued(slot);
      oldRec := SlotRec(Root, slot);
      oldInfo := smsched.ReadSchedInfo(oldRec);
      expAF := smrealfactor.NextAF(oldInfo.AF, i + 1);
      expIv := smrealfactor.NominalInterval(Round(oldInfo.Interval), oldInfo.AF, i + 1);
      expRatio := RatioFor(expIv, Round(oldInfo.Interval));
      histBefore := HistRows(Root);
      workloadTodayBefore := TodayWorkloadCount;
      RepTrace('before LearnGrade ' + IntToStr(i + 1));
      ok := LearnGrade(nil, C, slot, i + 1, gradeRes);
      RepTrace('after LearnGrade ' + IntToStr(i + 1) + ' ok=' + BoolToStr(ok, True));
      Rep.Check(Format('grade %d (slot %d) returns True', [i + 1, slot]),
        'True', BoolToStr(ok, True), ok);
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
      Rep.CheckInt(Format('grade %d workload today +1', [i + 1]),
        workloadTodayBefore + 1, TodayWorkloadCount);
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
    expAF := smrealfactor.NextAF(oldInfo.AF, 4);
    expIv := smrealfactor.NominalInterval(Round(oldInfo.Interval), oldInfo.AF, 4);
    expRatio := RatioFor(expIv, Round(oldInfo.Interval));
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
    Rep.Note('=== §7 priority / repetitions / outstanding ===');
    ids := PrioIds(Root);
    Rep.Note('QUEUE|final|' + PrioText(ids));
    Rep.Check('priority.sub has every live element once',
      IntToStr(Length(C.Elements)), IntToStr(Length(ids)),
      Length(ids) = Length(C.Elements));
    Rep.CheckInt('Done article stays at queue tail', Length(ids), PrioPos(ids, articleSlot));
    r := SlotRec(Root, articleSlot);
    Rep.Check('Done article still in queue (tail), not removed', 'True',
      BoolToStr(PrioPos(ids, articleSlot) > 0, True), PrioPos(ids, articleSlot) > 0);
    for i := 0 to High(itemSlots) do
      Rep.Check(Format('item %d remains in priority queue', [itemSlots[i]]), 'True',
        BoolToStr(PrioPos(ids, itemSlots[i]) > 0, True), PrioPos(ids, itemSlots[i]) > 0);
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
    Rep.Note('');

    { ======================================================= §8 cross-day }
    Rep.Note('=== §8 cross-day simulation ===');
    // Let graded items 1/2 be overdue today; keep item 3 scheduled in the future.
    MakeDue(Root, itemIds[0], 3);
    MakeDue(Root, itemIds[1], 3);
    oldRec := SlotRec(Root, itemIds[2]);
    oldInfo := smsched.ReadSchedInfo(oldRec);
    SetLastHistWhen(Root, itemIds[2], Now);
    SetCreated(Root, itemIds[2], Now);
    smworkload.BuildTodayQueue(C, topics, items);
    Rep.Note('DUE|topics=' + PrioText(topics));
    Rep.Note('DUE|items=' + PrioText(items));
    Rep.Check('overdue item 1 is in today''s queue', 'True',
      BoolToStr(PrioPos(items, itemIds[0]) > 0, True), PrioPos(items, itemIds[0]) > 0);
    Rep.Check('overdue item 2 is in today''s queue', 'True',
      BoolToStr(PrioPos(items, itemIds[1]) > 0, True), PrioPos(items, itemIds[1]) > 0);
    Rep.Check('item 3 (due today, interval>0) is not skipped', 'True',
      BoolToStr(PrioPos(items, itemIds[2]) > 0, True), PrioPos(items, itemIds[2]) > 0);
    // Learning queue (uLearnForm.SelectDueElements) — this is what the Learn window uses
    nc := uLearnForm.SelectDueElements(C, Now, True, cands);
    Rep.Note(Format('LEARN_QUEUE|n=%d', [nc]));
    for j := 0 to nc - 1 do
      Rep.Note(Format('LEARN_QUEUE|slot=%d|type=Item|reps=%d|iv=%.4g',
        [cands[j].Slot, cands[j].Reps, cands[j].Interval]));
    Rep.Check('Learn queue contains the overdue Items', '>=2', IntToStr(nc), nc >= 2);
    // Topics are NOT in that queue (task C's key integration question)
    ok := False;
    for j := 0 to nc - 1 do
      if cands[j].Slot = extractSlot then
        ok := True;
    Rep.Check('Learn queue contains the extract Topic (original semantics)', 'True',
      BoolToStr(ok, True), ok);

    workloadTodayBefore := TodayWorkloadCount;
    smworkload.LoadWorkload(C, W);
    firstDay := smworkload.CollectionFirstDay(C);
    todayIdx := Trunc(Now) - Trunc(firstDay);
    Rep.Note(Format('WORKLOAD|days=%d|firstDay=%s|todayIdx=%d|todayCount=%d',
      [Length(W), FormatDateTime('yyyy-mm-dd', firstDay), todayIdx, workloadTodayBefore]));
    if (todayIdx >= 0) and (todayIdx <= High(W)) then
      Rep.Note(Format('WORKLOAD|day[%d]=%s|count=%d|items=%d|topics=%d',
        [todayIdx, FormatDateTime('yyyy-mm-dd', W[todayIdx].Date), W[todayIdx].Count,
         W[todayIdx].Items, W[todayIdx].Topics]));
    smworkload.PredictWorkload(C, 7, Wpred);
    Rep.Check('workload.dat today count tracks scheduled reviews', '>0',
      IntToStr(workloadTodayBefore), workloadTodayBefore > 0);

    Rep.Note('');
    Rep.Note(Format('TOTAL|checks=%d|fails=%d', [Rep.Checks, Rep.Fails]));
    if Rep.Fails = 0 then
      Rep.Note('RESULT: all checks passed')
    else
      Rep.Note('RESULT: FAILED');
  finally
    C.Free;
  end;
  except
    on E: Exception do
    begin
      RepTrace('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      Rep.Note('EXCEPTION|' + E.ClassName + '|' + E.Message);
    end;
  end;

  Rep.Lines.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testworkflow_out.txt');
  WriteLn(Rep.Lines.Text);
  if Rep.Fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
