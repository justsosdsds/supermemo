unit smlinks;
{ R12-L: element->element links ("links registry").

Verified on-disk format (produced by the ORIGINAL SuperMemo 19, byte-dumped in
work/r12l/evidence/createlink_*):

  registry\Link.mem   30-byte records, same generic registry layout as Text.mem
        +0  i32 useCount      = number of elements in the link group
        +4  u8  linkType      = 0 (0 == tombstone, like Reference)
        +5  5B  reserved
        +10 i32 rtxOffset     = 1-based offset of the member text in Link.rtx
        +14 i32 rtxLength     = blob length (text + NUL + i32 id + 0x01); kept
                                on tombstone
        +18 i32 lstRelated    = 1-based head node in Link.lst
        +22 i32 fileSlot      = 0
        +26 i32 elementNo     = 1-based slot of the element that created the
                                member ("owner"; observed: Create link on slot 7
                                -> +26 = 7)

  registry\Link.rtx   member text blob: <title> #0 <i32 memberId> #1
                      (observed 71 bytes for a 65-char title, id=1)
                      Member text == the title text of the owner element.

  registry\Link.lst   8-byte nodes (element slot, next node); 1-based.  New
                      nodes are prepended (head = newest) exactly like Text.lst.
                      Observed: Create link on slot 7 -> single node (7, 0).

  registry\Link.ptr   4-byte member ids, sorted by member text (Text.ptr rule).

  info\ElementInfo.dat   118-byte record, +73 i32 = LinkNo (1-based Link.mem
                      member no; 0 = no link).  Confirmed two ways:
                        * Ghidra: TElement.GetLinkNo reads record +0x49 = 73
                          (and SetLinkNo writes that field, maintaining the
                          registry chain via virtual AddLink/RemoveLink calls);
                        * original run: "Create link" on element 7 changed
                          exactly byte +73 (0 -> 1) and wrote the 4 Link files.

  The *element link is NOT an <A> tag in the body HTML*.  uElWind also has an
  HTML-source submenu ("Insert HTML link": Element / Element number / Text
  registry / HTML file / Registry image / Registry script) but that writes
  markup into the HTML component text and is a DIFFERENT mechanism; its exact
  markup could not be observed in this round (see report), so those handlers
  stay on DispatchAction.

Semantics implemented here (matches the original workflow):
  Create link   - put the current element into the Link registry: new member
                  whose text is the element title, +26 = element, chain=[elem],
                  element +73 = member.
  Link element  - union of the two elements' link groups (the original's
                  TElement.LinkElements = GetCreateLinkNo for both sides, then
                  registry AddLink calls that merge the groups; when the two
                  elements were unlinked this merges the two fresh members).
  Link contents - same union, entry point from the contents window.
  Unlink element- remove the element from its group's chain, +73 := 0, and
                  tombstone the member if the group became empty.

Handlers stay honest: nothing is written unless every step succeeded, then all
changed files are committed two-phase (smextract.CommitFiles). }

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Dialogs,
  smcollection, smtextreg, smregistryops, smextract;

const
  SM_LNK_MEMREC      = 30;     { Link.mem record size }
  SM_LNK_LSTREC      = 8;      { Link.lst node size }
  SM_LNK_PTRREC      = 4;      { Link.ptr entry size }
  SM_LNK_ELEM_RECSIZE= 118;    { info\ElementInfo.dat record size }
  SM_LNK_ELEM_LINKNO = 73;     { element record +73 = LinkNo }
  SM_LNK_TRAIL       = 6;      { rtx blob tail: NUL + i32 id + 0x01 }
  SM_LNK_FILL        = $02;    { tombstone fill byte (generic registry rule) }
  SM_LNK_LINKTYPE    = 0;      { Link.mem linkType; 0 also means "dead" }
  SM_LNK_FAMILY      = 'Link';
  SM_LNK_LOG_NAME    = 'sm19links.log';

type
  TSMLinkPaths = record
    ElementInfo: string;
    Mem, Rtx, Lst, Ptr: string;
    TxtMem, TxtRtx: string;      { registry\Text.* (element titles live here) }
  end;

  TSMLinkData = record
    P: TSMLinkPaths;
    Info: TBytes;            { info\ElementInfo.dat }
    Mem, Rtx, Lst, Ptr: TBytes;
    TMem, TRtx: TBytes;      { registry\Text.mem / Text.rtx, read-only here }
  end;

var
  LnkAutoSilent: Boolean = False;   { --auto-silent=1 }
  LnkAutoNumbers: string = '';      { --auto-linkno= / --auto-linktargets= }
  LnkLog: TStringList = nil;        { in-memory action log }
  LnkLogPath: string = '';          { --auto-linklog=PATH (append per line) }

{ ---- command line / log ------------------------------------------------ }
function LnkOpt(const AName, ADefault: string): string;
function LnkSilent: Boolean;
procedure LnkLogLine(const S: string);
function LnkLogText: string;
function LnkNextNumber(ADefault: Integer): Integer;

{ ---- paths / load / commit -------------------------------------------- }
function LnkPaths(AColl: TSMCollection): TSMLinkPaths;
function LnkLoad(const P: TSMLinkPaths; out D: TSMLinkData; out Err: string): Boolean;
function LnkDeepCopy(const A: TSMLinkData): TSMLinkData;
function LnkCommit(const D, O: TSMLinkData; out Err: string): Boolean;

{ ---- element record +73 ----------------------------------------------- }
function LnkLinkNo(const D: TSMLinkData; Slot: Integer): Integer;
procedure LnkSetLinkNo(var D: TSMLinkData; Slot, LinkNo: Integer);
function LnkSlotCount(const D: TSMLinkData): Integer;

{ ---- link registry ----------------------------------------------------- }
function LnkMemberLive(const D: TSMLinkData; Member: Integer): Boolean;
function LnkMemberUse(const D: TSMLinkData; Member: Integer): Integer;
function LnkMemberOwner(const D: TSMLinkData; Member: Integer): Integer;
function LnkMemberName(const D: TSMLinkData; Member: Integer): string;
function LnkChain(const D: TSMLinkData; Member: Integer): TSMIntArray;

{ ---- concept links (registry\Concept.* + ElementInfo +69) ---------------- }
{ Ghidra: TElement.GetConceptNo reads record +0x45 (=69); SetConceptNo also
  rewrites the element TYPE byte (+0): new concept <> 0 -> type 4 (Concept),
  new concept = 0 -> type 0 (Topic), and maintains the Concept registry chain
  via the same virtual AddLink/RemoveLink pair as the Link registry. }
function LnkConceptPaths(AColl: TSMCollection): TSMLinkPaths;
function LnkConceptNo(const D: TSMLinkData; Slot: Integer): Integer;
function LnkConceptLiveCount(const D: TSMLinkData): Integer;
function LnkConceptLink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
function LnkConceptUnlink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;

{ ---- public handlers --------------------------------------------------- }
{ MICreateLinkClick }
function LnkCreateLink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
{ MILinkElementClick / MILinkBranchClick: union current element with another }
function LnkLinkElement(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd, ACaption: string): Boolean;
{ MIUnlinkElementClick / MIUnlinkElement1Click }
function LnkUnlinkElement(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
{ MIListLinksClick-like readout of the registry group (diagnostics) }
function LnkListLinks(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;

implementation

{ ---------------------------------------------------------------- helpers }

function LnkGetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Result := RegGetI32(D, Off);
end;

procedure LnkPutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
begin
  RegPutI32(D, Off, Value);
end;

function LnkOpt(const AName, ADefault: string): string;
begin
  Result := RegOpt(AName, ADefault);
end;

function LnkSilent: Boolean;
begin
  Result := LnkAutoSilent or (LnkOpt('auto-silent', '0') = '1');
end;

procedure LnkAppendToFile(const APath, S: string);
var
  fs: TFileStream;
  line: RawByteString;
begin
  line := S + LineEnding;
  try
    if FileExists(APath) then
      fs := TFileStream.Create(APath, fmOpenWrite or fmShareDenyNone)
    else
      fs := TFileStream.Create(APath, fmCreate);
    try
      fs.Seek(0, soEnd);
      if Length(line) > 0 then
        fs.WriteBuffer(line[1], Length(line));
    finally
      fs.Free;
    end;
  except
    { logging must never break a handler }
  end;
end;

procedure LnkEnsureLog;
begin
  if LnkLog = nil then
    LnkLog := TStringList.Create;
  if LnkLogPath = '' then
    LnkLogPath := LnkOpt('auto-linklog', '');
  LnkAutoSilent := LnkAutoSilent or (LnkOpt('auto-silent', '0') = '1');
  if LnkAutoNumbers = '' then
    LnkAutoNumbers := LnkOpt('auto-linkno', '');
end;

procedure LnkLogLine(const S: string);
var
  line: string;
begin
  line := FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S;
  if LnkLog <> nil then
    LnkLog.Add(line);
  if LnkLogPath <> '' then
    LnkAppendToFile(LnkLogPath, line);
  if RegLog <> nil then
    RegLog.Add(S);
end;

function LnkLogText: string;
begin
  if LnkLog = nil then
    Result := ''
  else
    Result := LnkLog.Text;
end;

function LnkNextNumber(ADefault: Integer): Integer;
var
  p: Integer;
  f: string;
begin
  Result := ADefault;
  if Trim(LnkAutoNumbers) = '' then
    Exit;
  p := Pos(',', LnkAutoNumbers);
  if p = 0 then
  begin
    f := Trim(LnkAutoNumbers);
    LnkAutoNumbers := '';
  end
  else
  begin
    f := Trim(Copy(LnkAutoNumbers, 1, p - 1));
    LnkAutoNumbers := Copy(LnkAutoNumbers, p + 1, MaxInt);
  end;
  if f <> '' then
    Result := StrToIntDef(f, ADefault);
end;

function LnkPaths(AColl: TSMCollection): TSMLinkPaths;
var
  root: string;
begin
  root := AColl.Root;
  Result.ElementInfo := IncludeTrailingPathDelimiter(root) + 'info' + PathDelim +
    'ElementInfo.dat';
  Result.TxtMem := RegFamilyPath(root, 'Text', 'mem');
  Result.TxtRtx := RegFamilyPath(root, 'Text', 'rtx');
  Result.Mem := RegFamilyPath(root, SM_LNK_FAMILY, 'mem');
  Result.Rtx := RegFamilyPath(root, SM_LNK_FAMILY, 'rtx');
  Result.Lst := RegFamilyPath(root, SM_LNK_FAMILY, 'lst');
  Result.Ptr := RegFamilyPath(root, SM_LNK_FAMILY, 'ptr');
end;

function LnkReadFile(const APath: string; out AData: TBytes): Boolean;
begin
  Result := RegReadFile(APath, AData);
end;

function LnkBytesEqual(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
    ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

function LnkStrBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function LnkCopyBytes(const B: TBytes): TBytes;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[0], Length(B));
end;

function LnkDeepCopy(const A: TSMLinkData): TSMLinkData;
begin
  Result.P := A.P;
  Result.Info := LnkCopyBytes(A.Info);
  Result.Mem := LnkCopyBytes(A.Mem);
  Result.Rtx := LnkCopyBytes(A.Rtx);
  Result.Lst := LnkCopyBytes(A.Lst);
  Result.Ptr := LnkCopyBytes(A.Ptr);
  Result.TMem := LnkCopyBytes(A.TMem);
  Result.TRtx := LnkCopyBytes(A.TRtx);
end;

{ Load the 5 files.  Link.* may be missing/empty (a collection that never used
  links has 0-byte files, sometimes four files are absent entirely) -- that is
  a valid empty registry, not an error.  ElementInfo.dat must exist and be a
  whole number of 118-byte records. }
function LnkLoad(const P: TSMLinkPaths; out D: TSMLinkData; out Err: string): Boolean;
var
  e: string;
begin
  Result := False;
  Err := '';
  FillChar(D, SizeOf(D), 0);
  D.P := P;
  if not LnkReadFile(P.ElementInfo, D.Info) then
  begin
    Err := 'cannot read info\ElementInfo.dat: ' + P.ElementInfo;
    Exit;
  end;
  if Length(D.Info) = 0 then
  begin
    Err := 'info\ElementInfo.dat is empty';
    Exit;
  end;
  if Length(D.Info) mod SM_LNK_ELEM_RECSIZE <> 0 then
  begin
    Err := Format('info\ElementInfo.dat length %d is not a multiple of %d',
      [Length(D.Info), SM_LNK_ELEM_RECSIZE]);
    Exit;
  end;
  if not LnkReadFile(P.Mem, D.Mem) then
  begin
    Err := 'cannot read registry\Link.mem';
    Exit;
  end;
  if not LnkReadFile(P.Rtx, D.Rtx) then
  begin
    Err := 'cannot read registry\Link.rtx';
    Exit;
  end;
  if not LnkReadFile(P.Lst, D.Lst) then
  begin
    Err := 'cannot read registry\Link.lst';
    Exit;
  end;
  if not LnkReadFile(P.Ptr, D.Ptr) then
  begin
    Err := 'cannot read registry\Link.ptr';
    Exit;
  end;
  if not LnkReadFile(P.TxtMem, D.TMem) then
  begin
    Err := 'cannot read registry\Text.mem (element titles)';
    Exit;
  end;
  if not LnkReadFile(P.TxtRtx, D.TRtx) then
  begin
    Err := 'cannot read registry\Text.rtx (element titles)';
    Exit;
  end;
  if Length(D.Mem) mod SM_LNK_MEMREC <> 0 then
  begin
    Err := Format('Link.mem length %d is not a multiple of %d',
      [Length(D.Mem), SM_LNK_MEMREC]);
    Exit;
  end;
  if Length(D.Lst) mod SM_LNK_LSTREC <> 0 then
  begin
    Err := 'Link.lst length is not a multiple of 8';
    Exit;
  end;
  if Length(D.Ptr) mod SM_LNK_PTRREC <> 0 then
  begin
    Err := 'Link.ptr length is not a multiple of 4';
    Exit;
  end;
  e := '';
  Result := True;
end;

procedure LnkAddWrite(var Files: TSMFileWrites; const APath: string;
  const NewData, OldData: TBytes);
begin
  if LnkBytesEqual(NewData, OldData) then
    Exit;
  SetLength(Files, Length(Files) + 1);
  Files[High(Files)].Path := APath;
  Files[High(Files)].Data := NewData;
end;

{ Two-phase commit of only the files whose bytes really changed. }
function LnkCommit(const D, O: TSMLinkData; out Err: string): Boolean;
var
  Files: TSMFileWrites;
begin
  Files := nil;
  LnkAddWrite(Files, D.P.ElementInfo, D.Info, O.Info);
  LnkAddWrite(Files, D.P.Mem, D.Mem, O.Mem);
  LnkAddWrite(Files, D.P.Rtx, D.Rtx, O.Rtx);
  LnkAddWrite(Files, D.P.Lst, D.Lst, O.Lst);
  LnkAddWrite(Files, D.P.Ptr, D.Ptr, O.Ptr);
  if Length(Files) = 0 then
  begin
    Err := 'no byte changed, nothing to commit';
    Exit(False);
  end;
  Result := CommitFiles(Files, Err);
  if not Result then
    LnkLogLine('ERR commit: ' + Err);
end;

{ ------------------------------------------------------- element record +73 }

function LnkSlotCount(const D: TSMLinkData): Integer;
begin
  Result := Length(D.Info) div SM_LNK_ELEM_RECSIZE;
end;

function LnkElemBase(Slot: Integer): Integer; inline;
begin
  Result := (Slot - 1) * SM_LNK_ELEM_RECSIZE;
end;

function LnkLinkNo(const D: TSMLinkData; Slot: Integer): Integer;
begin
  if (Slot < 1) or (LnkElemBase(Slot) + SM_LNK_ELEM_RECSIZE > Length(D.Info)) then
    Exit(0);
  Result := LnkGetI32(D.Info, LnkElemBase(Slot) + SM_LNK_ELEM_LINKNO);
end;

procedure LnkSetLinkNo(var D: TSMLinkData; Slot, LinkNo: Integer);
begin
  if (Slot < 1) or (LnkElemBase(Slot) + SM_LNK_ELEM_RECSIZE > Length(D.Info)) then
    Exit;
  LnkPutI32(D.Info, LnkElemBase(Slot) + SM_LNK_ELEM_LINKNO, LinkNo);
end;

{ -------------------------------------------------------- link registry ops }

function LnkMemberBase(Member: Integer): Integer; inline;
begin
  Result := (Member - 1) * SM_LNK_MEMREC;
end;

function LnkMemberLive(const D: TSMLinkData; Member: Integer): Boolean;
var
  base, off: Integer;
begin
  base := LnkMemberBase(Member);
  Result := (Member >= 1) and (base + SM_LNK_MEMREC <= Length(D.Mem));
  if not Result then
    Exit;
  { Link.mem (like Reference.mem) uses linkType = 0 for LIVE members; the
    tombstone marker is rtxOffset = 0 (RegTombstone zeroes it).  A freshly
    added member has rtxOffset >= 1 even while useCount is still 0. }
  off := LnkGetI32(D.Mem, base + 10);
  Result := (off >= 1) and (off - 1 <= Length(D.Rtx));
end;

function LnkMemberUse(const D: TSMLinkData; Member: Integer): Integer;
var
  base: Integer;
begin
  base := LnkMemberBase(Member);
  if (Member < 1) or (base + SM_LNK_MEMREC > Length(D.Mem)) then
    Exit(0);
  Result := LnkGetI32(D.Mem, base + 0);
end;

function LnkMemberOwner(const D: TSMLinkData; Member: Integer): Integer;
var
  base: Integer;
begin
  base := LnkMemberBase(Member);
  if (Member < 1) or (base + SM_LNK_MEMREC > Length(D.Mem)) then
    Exit(0);
  Result := LnkGetI32(D.Mem, base + 26);
end;

function LnkMemberName(const D: TSMLinkData; Member: Integer): string;
var
  b: TBytes;
begin
  Result := '';
  if not LnkMemberLive(D, Member) then
    Exit;
  b := RegMemberText(D.Mem, D.Rtx, Member);
  SetLength(Result, Length(b));
  if Length(b) > 0 then
    Move(b[0], Result[1], Length(b));
end;

{ Walk the member's .lst chain and return the element slots (1-based).  Nodes
  are (slot, next) with 1-based node numbers; 0 = end. }
function LnkChain(const D: TSMLinkData; Member: Integer): TSMIntArray;
var
  base, node, slot, nxt, guard: Integer;
begin
  Result := nil;
  if not LnkMemberLive(D, Member) then
    Exit;
  base := LnkMemberBase(Member);
  node := LnkGetI32(D.Mem, base + 18);
  guard := 0;
  while (node >= 1) and (guard < 100000) do
  begin
    if (node - 1) * SM_LNK_LSTREC + SM_LNK_LSTREC > Length(D.Lst) then
      Break;
    slot := LnkGetI32(D.Lst, (node - 1) * SM_LNK_LSTREC);
    nxt := LnkGetI32(D.Lst, (node - 1) * SM_LNK_LSTREC + 4);
    if slot >= 1 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := slot;
    end;
    node := nxt;
    Inc(guard);
  end;
end;

function LnkChainHas(const Slots: TSMIntArray; Slot: Integer): Boolean;
var
  i: Integer;
begin
  for i := 0 to High(Slots) do
    if Slots[i] = Slot then
      Exit(True);
  Result := False;
end;

{ Append a node for Slot to the member chain (prepend semantic: new head points
  at the old head; useCount += 1).  No-op if the slot is already in the chain. }
procedure LnkAddChain(var D: TSMLinkData; Member, Slot: Integer);
var
  base, node, oldHead: Integer;
begin
  if not LnkMemberLive(D, Member) then
    Exit;
  if LnkChainHas(LnkChain(D, Member), Slot) then
    Exit;
  base := LnkMemberBase(Member);
  oldHead := LnkGetI32(D.Mem, base + 18);
  node := Length(D.Lst) div SM_LNK_LSTREC + 1;
  SetLength(D.Lst, Length(D.Lst) + SM_LNK_LSTREC);
  LnkPutI32(D.Lst, (node - 1) * SM_LNK_LSTREC, Slot);
  LnkPutI32(D.Lst, (node - 1) * SM_LNK_LSTREC + 4, oldHead);
  LnkPutI32(D.Mem, base + 18, node);
  LnkPutI32(D.Mem, base + 0, LnkGetI32(D.Mem, base + 0) + 1);
  LnkLogLine(Format('  chain member=%d +slot=%d node=%d use=%d',
    [Member, Slot, node, LnkGetI32(D.Mem, base + 0)]));
end;

{ Remove the node whose slot is Slot from the member chain.  Returns True when
  a node was unlinked.  Node bytes are left in place (the original appends new
  nodes instead of reusing old ones). }
function LnkRemoveChain(var D: TSMLinkData; Member, Slot: Integer): Boolean;
var
  base, node, prev, cur, nxt: Integer;
  found: Boolean;
begin
  Result := False;
  if not LnkMemberLive(D, Member) then
    Exit;
  base := LnkMemberBase(Member);
  node := LnkGetI32(D.Mem, base + 18);
  prev := 0;
  found := False;
  while (node >= 1) and
        ((node - 1) * SM_LNK_LSTREC + SM_LNK_LSTREC <= Length(D.Lst)) do
  begin
    cur := LnkGetI32(D.Lst, (node - 1) * SM_LNK_LSTREC);
    nxt := LnkGetI32(D.Lst, (node - 1) * SM_LNK_LSTREC + 4);
    if cur = Slot then
    begin
      if prev = 0 then
        LnkPutI32(D.Mem, base + 18, nxt)
      else
        LnkPutI32(D.Lst, (prev - 1) * SM_LNK_LSTREC + 4, nxt);
      found := True;
      Break;
    end;
    prev := node;
    node := nxt;
  end;
  if found then
  begin
    if LnkGetI32(D.Mem, base + 0) > 0 then
      LnkPutI32(D.Mem, base + 0, LnkGetI32(D.Mem, base + 0) - 1);
    LnkLogLine(Format('  unchain member=%d -slot=%d use=%d',
      [Member, Slot, LnkGetI32(D.Mem, base + 0)]));
  end;
  Result := found;
end;

procedure LnkTombstone(var D: TSMLinkData; Member: Integer);
begin
  if not LnkMemberLive(D, Member) then
    Exit;
  RegTombstone(D.Mem, D.Rtx, D.Ptr, Member, 0, False);
  LnkLogLine(Format('  tombstone member=%d (use=0, rtx segment 0x02, ptr removed)',
    [Member]));
end;

{ Member text = title of the element.  The original's TElement.GetTitle reads
  the element's titleTextId (+2) from the Text registry, which is what we do
  here so the bytes match exactly (uElWind's ElementText helper picks the first
  Text member linked to the slot, which is not always the title). }
function LnkElementTitle(const D: TSMLinkData; Slot: Integer): string;
var
  titleId: Integer;
  b: TBytes;
begin
  Result := '';
  titleId := 0;
  if (Slot >= 1) and (LnkElemBase(Slot) + SM_LNK_ELEM_RECSIZE <= Length(D.Info)) then
    titleId := LnkGetI32(D.Info, LnkElemBase(Slot) + 2);
  if (titleId >= 1) and RegIsLive(D.TMem, titleId) then
  begin
    b := RegMemberText(D.TMem, D.TRtx, titleId);
    SetLength(Result, Length(b));
    if Length(b) > 0 then
      Move(b[0], Result[1], Length(b));
  end;
  if Result = '' then
    Result := 'Element ' + IntToStr(Slot);
end;

function LnkEnsureMember(AColl: TSMCollection; var D: TSMLinkData;
  Slot: Integer): Integer;
var
  member: Integer;
  err: string;
  title: string;
begin
  Result := LnkLinkNo(D, Slot);
  if (Result >= 1) and LnkMemberLive(D, Result) then
  begin
    { ensure the element is present in its own group chain }
    LnkAddChain(D, Result, Slot);
    Exit;
  end;
  title := LnkElementTitle(D, Slot);
  if not RegAddTextMember(D.Mem, D.Rtx, D.Lst, D.Ptr, LnkStrBytes(title),
    SM_LNK_LINKTYPE, member, err) then
  begin
    LnkLogLine('ERR add Link member: ' + err);
    Exit(0);
  end;
  { +26 = owner element number (observed in the original's Link.mem record) }
  LnkPutI32(D.Mem, LnkMemberBase(member) + 26, Slot);
  LnkLogLine(Format('  new Link member=%d owner=%d title=[%s]',
    [member, Slot, title]));
  LnkAddChain(D, member, Slot);
  LnkSetLinkNo(D, Slot, member);
  Result := member;
end;

function LnkAskTarget(AForm: TForm; const ACaption: string; MaxSlot,
  Default: Integer): Integer;
var
  s: string;
  auto: string;
  n: Integer;
begin
  Result := 0;
  auto := LnkOpt('auto-linkno', '');
  if auto = '' then
  begin
    n := LnkNextNumber(0);
    if n > 0 then
      auto := IntToStr(n);
  end;
  if auto <> '' then
  begin
    Result := StrToIntDef(Trim(auto), 0);
    LnkLogLine(Format('%s: auto target=%d', [ACaption, Result]));
  end
  else
  begin
    s := IntToStr(Default);
    if not InputQuery(ACaption, Format('Element number to link to (1..%d):', [MaxSlot]), s) then
    begin
      LnkLogLine(ACaption + ': cancelled');
      Exit(0);
    end;
    Result := StrToIntDef(Trim(s), 0);
  end;
  if (Result < 1) or (Result > MaxSlot) then
  begin
    LnkLogLine(Format('%s: target %d out of range 1..%d', [ACaption, Result, MaxSlot]));
    if not LnkSilent then
      MessageDlg(ACaption, Format('Element number %d is out of range (1..%d).',
        [Result, MaxSlot]), mtWarning, [mbOK], 0);
    Result := 0;
  end;
end;

{ ----------------------------------------------------------- public handlers }

const
  SM_LNK_ELEM_CONCEPTNO = 69;   { element record +69 = ConceptNo }
  SM_LNK_ELEM_TYPE      = 0;    { element record +0  = EType }

function LnkConceptPaths(AColl: TSMCollection): TSMLinkPaths;
var
  root: string;
begin
  Result := LnkPaths(AColl);
  root := AColl.Root;
  Result.Mem := RegFamilyPath(root, 'Concept', 'mem');
  Result.Rtx := RegFamilyPath(root, 'Concept', 'rtx');
  Result.Lst := RegFamilyPath(root, 'Concept', 'lst');
  Result.Ptr := RegFamilyPath(root, 'Concept', 'ptr');
end;

function LnkConceptNo(const D: TSMLinkData; Slot: Integer): Integer;
begin
  if (Slot < 1) or (LnkElemBase(Slot) + SM_LNK_ELEM_RECSIZE > Length(D.Info)) then
    Exit(0);
  Result := LnkGetI32(D.Info, LnkElemBase(Slot) + SM_LNK_ELEM_CONCEPTNO);
end;

function LnkConceptLiveCount(const D: TSMLinkData): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to Length(D.Mem) div SM_LNK_MEMREC do
    if LnkMemberLive(D, i) then
      Inc(Result);
end;

procedure LnkSetConceptNo(var D: TSMLinkData; Slot, ConceptNo: Integer);
begin
  if (Slot < 1) or (LnkElemBase(Slot) + SM_LNK_ELEM_RECSIZE > Length(D.Info)) then
    Exit;
  LnkPutI32(D.Info, LnkElemBase(Slot) + SM_LNK_ELEM_CONCEPTNO, ConceptNo);
  { 原版 SetConceptNo 同步改元素类型：链概念 -> 4 (Concept)，解除 -> 0 }
  if ConceptNo <> 0 then
    D.Info[LnkElemBase(Slot) + SM_LNK_ELEM_TYPE] := 4
  else
    D.Info[LnkElemBase(Slot) + SM_LNK_ELEM_TYPE] := 0;
end;

function LnkConceptAskMember(AForm: TForm; const ACmd: string; D: TSMLinkData;
  Current: Integer): Integer;
var
  auto, s: string;
  nmax: Integer;
begin
  Result := 0;
  nmax := Length(D.Mem) div SM_LNK_MEMREC;
  auto := LnkOpt('auto-concept', '');
  if auto <> '' then
    Result := StrToIntDef(Trim(auto), 0)
  else
  begin
    s := IntToStr(Current);
    if Current < 1 then
      s := '1';
    if not InputQuery(ACmd, Format('Concept member number (1..%d):', [nmax]), s) then
    begin
      LnkLogLine(ACmd + ': cancelled');
      Exit;
    end;
    Result := StrToIntDef(Trim(s), 0);
  end;
  if (Result < 1) or (Result > nmax) or not LnkMemberLive(D, Result) then
  begin
    LnkLogLine(Format('%s: concept member %d is not a live member (1..%d)',
      [ACmd, Result, nmax]));
    if not LnkSilent then
      MessageDlg(ACmd, Format('Concept member %d is not a live registry member.',
        [Result]), mtWarning, [mbOK], 0);
    Result := 0;
  end;
end;

function LnkConceptLink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  D, O: TSMLinkData;
  err: string;
  P: TSMLinkPaths;
  member, oldMember: Integer;
begin
  Result := False;
  LnkEnsureLog;
  LnkLogLine(Format('%s slot=%d', [ACmd, Slot]));
  if AColl = nil then
    Exit;
  P := LnkConceptPaths(AColl);
  if not LnkLoad(P, D, err) then
  begin
    LnkLogLine('ERR load: ' + err);
    Exit;
  end;
  O := LnkDeepCopy(D);
  oldMember := LnkConceptNo(D, Slot);
  member := LnkConceptAskMember(AForm, ACmd, D, oldMember);
  if member = 0 then
    Exit;
  if oldMember = member then
  begin
    LnkLogLine(Format('OK slot=%d already linked to concept #%d', [Slot, member]));
    Exit;
  end;
  if oldMember > 0 then
  begin
    LnkRemoveChain(D, oldMember, Slot);
    LnkLogLine(Format('  unchain old concept #%d -slot=%d', [oldMember, Slot]));
  end;
  LnkAddChain(D, member, Slot);
  LnkSetConceptNo(D, Slot, member);
  LnkLogLine(Format('OK slot=%d -> concept #%d [%s] (type:=4, chain added)',
    [Slot, member, LnkMemberName(D, member)]));
  if not LnkCommit(D, O, err) then
  begin
    LnkLogLine('ERR commit: ' + err);
    Exit;
  end;
  Result := True;
end;

function LnkConceptUnlink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  D, O: TSMLinkData;
  err: string;
  P: TSMLinkPaths;
  member: Integer;
begin
  Result := False;
  LnkEnsureLog;
  LnkLogLine(Format('%s slot=%d', [ACmd, Slot]));
  if AColl = nil then
    Exit;
  P := LnkConceptPaths(AColl);
  if not LnkLoad(P, D, err) then
  begin
    LnkLogLine('ERR load: ' + err);
    Exit;
  end;
  O := LnkDeepCopy(D);
  member := LnkConceptNo(D, Slot);
  if member <= 0 then
  begin
    LnkLogLine(Format('OK slot=%d has no concept (ConceptNo=0)', [Slot]));
    Exit;
  end;
  LnkRemoveChain(D, member, Slot);
  LnkSetConceptNo(D, Slot, 0);
  LnkLogLine(Format('OK slot=%d unlinked from concept #%d (type:=0)', [Slot, member]));
  if not LnkCommit(D, O, err) then
  begin
    LnkLogLine('ERR commit: ' + err);
    Exit;
  end;
  Result := True;
end;

{ MICreateLinkClick: add the current element to the links registry.  This is
  exactly TElement.CreateLink from the original (verified byte-for-byte). }
function LnkCreateLink(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  D, O: TSMLinkData;
  err: string;
  member: Integer;
  P: TSMLinkPaths;
begin
  Result := False;
  LnkEnsureLog;
  LnkLogLine(Format('%s slot=%d', [ACmd, Slot]));
  P := LnkPaths(AColl);
  if not LnkLoad(P, D, err) then
  begin
    LnkLogLine('ERR load: ' + err);
    MessageDlg(ACmd, err, mtError, [mbOK], 0);
    Exit;
  end;
  O := LnkDeepCopy(D);
  member := LnkEnsureMember(AColl, D, Slot);
  if member = 0 then
  begin
    LnkLogLine('ERR could not create Link registry member');
    Exit;
  end;
  LnkLogLine(Format('OK slot=%d linkNo=%d member=[%s]',
    [Slot, member, LnkMemberName(D, member)]));
  if not LnkCommit(D, O, err) then
  begin
    LnkLogLine('ERR commit: ' + err);
    Exit;
  end;
  Result := True;
  if not LnkSilent then
    MessageDlg('Create link', Format('Element %d was added to the links registry ' +
      '(link #%d, text: %s).', [Slot, member, LnkMemberName(D, member)]),
      mtInformation, [mbOK], 0);
end;

{ MILinkElementClick / MILinkBranchClick: union the current element's link
  group with the target element's group.  Mirrors TElement.LinkElements:
    linkNoA := GetCreateLinkNo(A); linkNoB := GetCreateLinkNo(B)
    registry.AddLink(linkNoB, A); registry.AddLink(linkNoA, B)
  which, when the two groups differ, merges them into one member. }
function LnkLinkElement(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd, ACaption: string): Boolean;
var
  D, O: TSMLinkData;
  err: string;
  P: TSMLinkPaths;
  target, la, lb, i: Integer;
  src, both: TSMIntArray;
begin
  Result := False;
  LnkEnsureLog;
  LnkLogLine(Format('%s slot=%d', [ACmd, Slot]));
  P := LnkPaths(AColl);
  if not LnkLoad(P, D, err) then
  begin
    LnkLogLine('ERR load: ' + err);
    MessageDlg(ACmd, err, mtError, [mbOK], 0);
    Exit;
  end;
  O := LnkDeepCopy(D);
  target := LnkAskTarget(AForm, ACaption, LnkSlotCount(D), Slot + 1);
  if target = 0 then
    Exit;
  if target = Slot then
  begin
    LnkLogLine('ERR cannot link an element to itself');
    Exit;
  end;
  la := LnkEnsureMember(AColl, D, Slot);
  lb := LnkEnsureMember(AColl, D, target);
  if (la = 0) or (lb = 0) then
  begin
    LnkLogLine('ERR could not create link members');
    Exit;
  end;
  if la <> lb then
  begin
    { merge group lb into group la: move every element of lb to la }
    src := LnkChain(D, lb);
    LnkLogLine(Format('  merging group #%d (%d elements) into #%d', [lb, Length(src), la]));
    for i := 0 to High(src) do
    begin
      LnkRemoveChain(D, lb, src[i]);
      LnkAddChain(D, la, src[i]);
      if src[i] <> Slot then
        LnkSetLinkNo(D, src[i], la);
    end;
    LnkAddChain(D, la, Slot);
    LnkAddChain(D, la, target);
    LnkSetLinkNo(D, Slot, la);
    LnkSetLinkNo(D, target, la);
    LnkTombstone(D, lb);
  end
  else
  begin
    LnkAddChain(D, la, Slot);
    LnkAddChain(D, la, target);
  end;
  both := LnkChain(D, la);
  LnkLogLine(Format('OK slot=%d target=%d group=%d elements=[%s]',
    [Slot, target, la, ChainToString(both)]));
  if not LnkCommit(D, O, err) then
  begin
    LnkLogLine('ERR commit: ' + err);
    Exit;
  end;
  Result := True;
  if not LnkSilent then
    MessageDlg(ACaption, Format('Element %d is now linked with element %d ' +
      '(link group #%d, %d elements).', [Slot, target, la, Length(both)]),
      mtInformation, [mbOK], 0);
end;

{ MIUnlinkElementClick / MIUnlinkElement1Click: sever the element's link. }
function LnkUnlinkElement(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  D, O: TSMLinkData;
  P: TSMLinkPaths;
  err: string;
  ln: Integer;
begin
  Result := False;
  LnkEnsureLog;
  LnkLogLine(Format('%s slot=%d', [ACmd, Slot]));
  P := LnkPaths(AColl);
  if not LnkLoad(P, D, err) then
  begin
    LnkLogLine('ERR load: ' + err);
    MessageDlg(ACmd, err, mtError, [mbOK], 0);
    Exit;
  end;
  O := LnkDeepCopy(D);
  ln := LnkLinkNo(D, Slot);
  if (ln < 1) or not LnkMemberLive(D, ln) then
  begin
    LnkLogLine(Format('OK slot=%d has no element link (LinkNo=0)', [Slot]));
    if not LnkSilent then
      MessageDlg('Unlink element', Format('Element %d has no link to sever.', [Slot]),
        mtInformation, [mbOK], 0);
    Exit;
  end;
  LnkRemoveChain(D, ln, Slot);
  LnkSetLinkNo(D, Slot, 0);
  if LnkGetI32(D.Mem, LnkMemberBase(ln) + 0) = 0 then
    LnkTombstone(D, ln);
  LnkLogLine(Format('OK slot=%d unlinked from group #%d', [Slot, ln]));
  if not LnkCommit(D, O, err) then
  begin
    LnkLogLine('ERR commit: ' + err);
    Exit;
  end;
  Result := True;
end;

{ Read-only diagnostics: list the registry group of an element. }
function LnkListLinks(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACmd: string): Boolean;
var
  D: TSMLinkData;
  P: TSMLinkPaths;
  err: string;
  ln, i: Integer;
  chain: TSMIntArray;
  s: string;
begin
  Result := False;
  LnkEnsureLog;
  LnkLogLine(Format('%s slot=%d', [ACmd, Slot]));
  P := LnkPaths(AColl);
  if not LnkLoad(P, D, err) then
  begin
    LnkLogLine('ERR load: ' + err);
    Exit;
  end;
  ln := LnkLinkNo(D, Slot);
  if ln < 1 then
  begin
    LnkLogLine(Format('OK slot=%d: no link (LinkNo=0)', [Slot]));
    Exit;
  end;
  chain := LnkChain(D, ln);
  s := Format('LinkNo=%d  member=[%s]  use=%d  elements=[%s]',
    [ln, LnkMemberName(D, ln), LnkMemberUse(D, ln), ChainToString(chain)]);
  LnkLogLine('OK ' + s);
  if not LnkSilent then
  begin
    for i := 0 to High(chain) do
      s := s + LineEnding + Format('  element %d: %s', [chain[i], LnkElementTitle(D, chain[i])]);
    ShowMessage(s);
  end;
  Result := True;
end;

end.
