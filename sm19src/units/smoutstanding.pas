unit smoutstanding;

{ SuperMemo 19 - info/Outstanding*.sub : the persisted "today" queue.

  WHAT THE ORIGINAL DOES (disassembly FUN_00a5fd60 / FUN_00a82ae8, see
  WORKLOAD_QUEUE_REPORT.md §4.3 and F:\Projects\逆向\P0_OUTSTANDING_QUEUE.md):
  
    cached := collection.ini [Learning] Outstanding day
    if info\Outstanding.sub is missing then cached := 0
    if cached = current collection day number then
        rewrite the three .sub files from the in-memory lists (same content)
    else
        BuildOutstanding();  [Learning] Outstanding day := current day number

  BuildOutstanding walks the master list (priority.sub order) and keeps the
  live Topic/Item elements whose next repetition day is due (<= today), writing
  OutstandingItems.sub, OutstandingTopics.sub and Outstanding.sub
  (= items ++ topics).

  THE CACHE IS DERIVED DATA.  Our reconstruction had no writer at all, so
  BuildTodayQueue returned a stale snapshot forever and newly due material never
  reached the Learn queue (P8).  This unit is that missing writer.

  DUE RULE IMPLEMENTED HERE (see IsOutstandingToday):
    * live element      : titleTextId (+2) <> -1
    * Topic or Item     : type (+0) in [0, 1]; concepts/other types are skipped
    * not Done          : status (+1) = 2 is the original's Done/retired marker
                          (P9: ElementInfo 118-byte diff of two original Done
                           runs: +1 = 1 -> 2, +18 = 1 -> 10)
    * scheduled         : reps (+12) >= 1 or interval (+16) >= 1
    * fallback retirement: reps = 0 AND interval = 0  =>  Done/Forget in
                          collections written before the status byte was known
                          (pending elements have status 0)
    * due               : next repetition day <= ADayIndex
                          next day = trunc(lastRep(+20)) - firstDay + 1 + interval
                          lastRep <= 1 (no date)  =>  due today

  The original's lower bound ("elements scheduled no earlier than Last Day")
  is intentionally NOT reproduced: for P0 the requirement is that no due
  material is ever omitted, so every element whose next repetition day is
  <= today is included.  For a collection that is opened every day this is the
  same set the original produces (its Last Day advances one day at a time).

  ORDER: priority.sub order (the original's master list); live elements missing
  from priority.sub (e.g. after an import that did not maintain it) are appended
  at the tail in slot order, exactly like the original's "Reset FI vs priority
  record" maintenance command.  This keeps a broken priority.sub from silently
  dropping newly created material.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, IniFiles,
  smcollection, smpriority;

const
  SMO_INFO_DIR    = 'info';
  SMO_OUT_ALL     = 'Outstanding.sub';
  SMO_OUT_ITEMS   = 'OutstandingItems.sub';
  SMO_OUT_TOPICS  = 'OutstandingTopics.sub';
  SMO_PRIORITY    = 'priority.sub';

  SMO_REC_SIZE       = 118;
  SMO_EP_TYPE        = 0;
  SMO_EP_STATUS      = 1;   { +1 状态字节：0=pending、1=已排程、2=Done/退役、3=空槽 }
  SMO_EP_TITLEID     = 2;
  SMO_EP_REPS        = 12;
  SMO_EP_INTERVAL    = 16;
  SMO_EP_LASTREP     = 20;

  { 原版 Done 的退役标记（P9 任务 2026-12-03 用原版两轮 Done 的 118 字节 diff
    定死：+1 = 1 -> 2，+18 = 1 -> 10）。见 smelwindlearn.LRN_STATUS_RETIRED。 }
  SMO_STATUS_PENDING = 0;
  SMO_STATUS_SCHEDULED = 1;
  SMO_STATUS_RETIRED = 2;
  SMO_STATUS_EMPTY   = 3;

  SMO_TYPE_TOPIC   = 0;
  SMO_TYPE_ITEM    = 1;
  SMO_TYPE_CONCEPT = 4;

type
  TSMOutstandingArrays = record
    Topics: TIntArray;
    Items: TIntArray;
    All: TIntArray;
    DayIndex: Integer;
  end;

  { 1-based collection day number of ADate (0 = today), same formula the
    original keeps in collection.ini.  Returns 0 when the collection has no
    valid first day. }
  function OutstandingDayIndex(ACollection: TSMCollection;
    ADate: TDateTime = 0): Integer;

  { Read collection.ini [Learning] Outstanding day (0 when absent). }
  function OutstandingCacheDay(ACollection: TSMCollection): Integer;

  { Is element ASlot (1-based) due on collection day ADayIndex?
    Why receives a short machine readable reason, e.g.
      'due nextDay=3 today=12'
      'future nextDay=15 today=12'
      'retired (reps=0 interval=0)'
      'pending (reps=0 interval=0 status=0)'
      'dead slot (titleTextId=-1)'
      'dropslot (element not a topic/item)'
      'out of range' }
  function IsOutstandingToday(ACollection: TSMCollection; Slot: Integer;
    ADayIndex: Integer; out Why: string): Boolean;

  { Compute today's queue from the element records + priority.sub, without
    writing anything.  Same membership/order RebuildOutstanding writes. }
  function ComputeOutstanding(ACollection: TSMCollection; ADayIndex: Integer;
    out Q: TSMOutstandingArrays; out AMsg: string): Boolean;

  { Full rebuild of info/OutstandingTopics.sub, OutstandingItems.sub and
    Outstanding.sub for collection day ADayIndex (<= 0 means "today").
    Two-phase commit: all three files are written as .smtmp first and only
    renamed into place when every write succeeded; [Learning] Outstanding day is
    updated only after the rename phase.  Any failure leaves the old files and
    the ini untouched. }
  function RebuildOutstanding(ACollection: TSMCollection;
    out Topics, Items: Integer; out AMsg: string): Boolean; overload;
  function RebuildOutstanding(ACollection: TSMCollection; ADayIndex: Integer;
    out Topics, Items: Integer; out AMsg: string): Boolean; overload;

  { Same, but only the slots listed in ASlots (1-based) are considered; an empty
    array means "the whole collection".  The three files always contain exactly
    the outstanding elements of the considered set. }
  function RebuildOutstandingSlots(ACollection: TSMCollection;
    const ASlots: TIntArray; ADayIndex: Integer;
    out Topics, Items: Integer; out AMsg: string): Boolean;

  { ★ What smworkload.BuildTodayQueue calls.

    Computes today's queue, then compares it with the persisted cache.
    The cache is considered stale when
      * any of the three .sub files is missing/unreadable, or
      * collection.ini [Learning] Outstanding day <> ADayIndex, or
      * the cached membership/order differs from the computed queue
        (this also catches a stale cache after a grade/Done/edit in the same
         collection day, which the original would NOT catch - see the report).
    A stale cache is rebuilt on the spot, so callers never see a stale queue.
    Topics/Items always receive the correct queue, even when the rebuild had to
    fall back to the computed arrays because the files could not be written. }
  function EnsureOutstanding(ACollection: TSMCollection; ADayIndex: Integer;
    out Topics, Items: TIntArray; out Rebuilt: Boolean; out AMsg: string): Boolean;

  { Delete the three queue files (used when the collection's statistics are
    reset, mirroring the original's behaviour).  Returns False when a file could
    not be removed. }
  function DeleteOutstandingCache(ACollection: TSMCollection;
    out AMsg: string): Boolean;

implementation

{ ------------------------------------------------------------------ helpers }

function CollInfoPath(ACollection: TSMCollection; const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + SMO_INFO_DIR +
    PathDelim + AName;
end;

function CollIniPath(ACollection: TSMCollection): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + 'collection.ini';
end;

function RecU16(const R: TBytes; AOff: Integer): Word; inline;
begin
  Result := Word(R[AOff]) or (Word(R[AOff + 1]) shl 8);
end;

function RecI32(const R: TBytes; AOff: Integer): Integer; inline;
begin
  Move(R[AOff], Result, SizeOf(Integer));
end;

function RecF64(const R: TBytes; AOff: Integer): Double; inline;
begin
  Move(R[AOff], Result, SizeOf(Double));
end;

function DayOnly(const AValue: TDateTime): TDateTime; inline;
begin
  Result := Int(AValue);
end;

function ReadWholeFile(const APath: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  Data := nil;
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Data, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(Data[0], fs.Size);
    finally
      fs.Free;
    end;
    Result := True;
  except
    SetLength(Data, 0);
    Result := False;
  end;
end;

function ReadInt32Array(const APath: string; out Ids: TIntArray): Boolean;
var
  Data: TBytes;
  I, N: Integer;
begin
  SetLength(Ids, 0);
  Result := False;
  if not ReadWholeFile(APath, Data) then
    Exit;
  N := Length(Data) div SizeOf(Integer);
  SetLength(Ids, N);
  for I := 0 to N - 1 do
    Move(Data[I * 4], Ids[I], SizeOf(Integer));
  Result := True;
end;

function WriteArrayFile(const APath: string; const Ids: TIntArray;
  out Err: string): Boolean;
var
  fs: TFileStream;
  I: Integer;
  buf: array[0..3] of Byte;
begin
  Result := False;
  Err := '';
  try
    fs := TFileStream.Create(APath, fmCreate);
    try
      for I := 0 to High(Ids) do
      begin
        Move(Ids[I], buf[0], SizeOf(Integer));
        fs.WriteBuffer(buf[0], SizeOf(Integer));
      end;
    finally
      fs.Free;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      Err := E.Message;
      Result := False;
    end;
  end;
end;

function ReplaceFile(const ATmp, APath: string; out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FileExists(APath) then
    if not SysUtils.DeleteFile(APath) then
    begin
      Err := 'cannot delete ' + APath;
      Exit;
    end;
  if not RenameFile(ATmp, APath) then
  begin
    Err := 'cannot rename ' + ATmp + ' -> ' + APath;
    Exit;
  end;
  Result := True;
end;

function ReadElementRecords(ACollection: TSMCollection; out Recs: TBytes): Boolean;
begin
  Result := ReadWholeFile(CollInfoPath(ACollection, 'ElementInfo.dat'), Recs);
end;

function FirstDayOfRecords(const Recs: TBytes): TDateTime;
var
  D: Double;
begin
  Result := 0;
  if Length(Recs) < SMO_REC_SIZE then
    Exit;
  D := RecF64(Recs, SMO_EP_LASTREP);
  if D >= 1 then
    Result := DayOnly(D)
  else
    Result := 0;
end;

function iniReadInt(const APath, ASection, AKey: string;
  ADefault: Integer): Integer;
var
  Ini: TIniFile;
begin
  Result := ADefault;
  try
    Ini := TIniFile.Create(APath);
    try
      Result := Ini.ReadInteger(ASection, AKey, ADefault);
    finally
      Ini.Free;
    end;
  except
    Result := ADefault;
  end;
end;

function OutstandingDayIndex(ACollection: TSMCollection;
  ADate: TDateTime): Integer;
var
  Recs: TBytes;
  First, Today: TDateTime;
  Shift: Double;
begin
  Result := 0;
  if not ReadElementRecords(ACollection, Recs) then
    Exit;
  First := FirstDayOfRecords(Recs);
  if First <= 0 then
    Exit;
  if ADate = 0 then
    Today := Now
  else
    Today := ADate;
  Shift := iniReadInt(CollIniPath(ACollection), 'Learning', 'Midnight shift', 0) /
    24.0;
  Result := Trunc(DayOnly(Today - Shift) - First) + 1;
  if Result < 1 then
    Result := 1;
end;

function OutstandingCacheDay(ACollection: TSMCollection): Integer;
begin
  Result := iniReadInt(CollIniPath(ACollection), 'Learning', 'Outstanding day', 0);
end;

{ --------------------------------------------------------------- due check }

function EvaluateSlot(const Recs: TBytes; ASlot, ADayIndex: Integer;
  AFirstDay: TDateTime; out Why: string): Boolean;
var
  Base, Typ, Status, Reps, Iv, NextDay: Integer;
  LastRep: Double;
begin
  Result := False;
  Why := '';
  Base := (ASlot - 1) * SMO_REC_SIZE;
  if (ASlot < 1) or (Base + SMO_REC_SIZE > Length(Recs)) then
  begin
    Why := 'out of range';
    Exit;
  end;
  if RecI32(Recs, Base + SMO_EP_TITLEID) = -1 then
  begin
    Why := 'dead slot (titleTextId=-1)';
    Exit;
  end;
  Typ := Recs[Base + SMO_EP_TYPE];
  if (Typ <> SMO_TYPE_TOPIC) and (Typ <> SMO_TYPE_ITEM) then
  begin
    Why := 'dropslot (element not a topic/item)';
    Exit;
  end;
  Status := Recs[Base + SMO_EP_STATUS];
  { 原版 Done 会把 +1 写成 2（退役）。这是最可靠的判据；它也覆盖"Forget 之后
    status=0 但历史还在"之类的情况。 }
  if Status = SMO_STATUS_RETIRED then
  begin
    Why := 'retired (status=2 Done)';
    Exit;
  end;
  Reps := RecU16(Recs, Base + SMO_EP_REPS);
  Iv := RecU16(Recs, Base + SMO_EP_INTERVAL);
  if (Reps = 0) and (Iv = 0) then
  begin
    { Done/Forget clear +12/+16/+34.  Pending elements (Remember on a fresh
      element) also have reps=0/iv=0 but status +1 = 0.  This is the fallback
      rule for collections written before we knew the +1 = 2 marker. }
    if Status = SMO_STATUS_PENDING then
      Why := 'pending (reps=0 interval=0 status=0)'
    else
      Why := 'retired (reps=0 interval=0)';
    Exit;
  end;
  LastRep := RecF64(Recs, Base + SMO_EP_LASTREP);
  if LastRep < 1 then
    NextDay := 1
  else
    NextDay := Trunc(DayOnly(LastRep) - AFirstDay) + 1 + Iv;
  if NextDay <= ADayIndex then
  begin
    Why := Format('due nextDay=%d today=%d', [NextDay, ADayIndex]);
    Result := True;
  end
  else
    Why := Format('future nextDay=%d today=%d', [NextDay, ADayIndex]);
end;

function IsOutstandingToday(ACollection: TSMCollection; Slot: Integer;
  ADayIndex: Integer; out Why: string): Boolean;
var
  Recs: TBytes;
  First: TDateTime;
begin
  Why := '';
  if not ReadElementRecords(ACollection, Recs) then
  begin
    Why := 'cannot read info\ElementInfo.dat';
    Result := False;
    Exit;
  end;
  First := FirstDayOfRecords(Recs);
  if ADayIndex <= 0 then
    ADayIndex := OutstandingDayIndex(ACollection);
  Result := EvaluateSlot(Recs, Slot, ADayIndex, First, Why);
end;

{ ---------------------------------------------------------------- compute }

{ Master list order: priority.sub entries first (dedup, only live slots), then
  every live element missing from priority.sub in slot order. }
function BuildCandidateOrder(ACollection: TSMCollection; const Recs: TBytes;
  out Order: TIntArray; out AMsg: string): Boolean;
var
  Prio: TIntArray;
  N, I, K, Added: Integer;
  Seen: array of Boolean;
  Total: Integer;
begin
  Result := False;
  AMsg := '';
  SetLength(Order, 0);
  N := Length(Recs) div SMO_REC_SIZE;
  if N = 0 then
  begin
    AMsg := 'empty collection';
    Exit;
  end;
  SetLength(Seen, N + 1);
  SetLength(Prio, 0);
  if SMPReadQueue(ACollection, Prio) then
  begin
    for I := 0 to High(Prio) do
    begin
      K := Prio[I];
      if (K >= 1) and (K <= N) and (not Seen[K]) then
      begin
        Seen[K] := True;
        SetLength(Order, Length(Order) + 1);
        Order[High(Order)] := K;
      end;
    end;
  end;
  Added := 0;
  for I := 1 to N do
    if (not Seen[I]) and
       (RecI32(Recs, (I - 1) * SMO_REC_SIZE + SMO_EP_TITLEID) <> -1) then
    begin
      Seen[I] := True;
      SetLength(Order, Length(Order) + 1);
      Order[High(Order)] := I;
      Inc(Added);
    end;
  Total := 0;
  for I := 1 to N do
    if RecI32(Recs, (I - 1) * SMO_REC_SIZE + SMO_EP_TITLEID) <> -1 then
      Inc(Total);
  if Total = 0 then
  begin
    AMsg := 'no live elements';
    Exit;
  end;
  if Added > 0 then
    AMsg := Format('%d live element(s) were missing from priority.sub; ' +
      'appended in slot order', [Added]);
  Result := True;
end;

function ComputeOutstanding(ACollection: TSMCollection; ADayIndex: Integer;
  out Q: TSMOutstandingArrays; out AMsg: string): Boolean;
var
  Recs: TBytes;
  Order: TIntArray;
  First: TDateTime;
  I, K, NI, NT: Integer;
  Why: string;
begin
  Result := False;
  Q.Topics := nil;
  Q.Items := nil;
  Q.All := nil;
  Q.DayIndex := ADayIndex;
  AMsg := '';
  if ACollection = nil then
  begin
    AMsg := 'no collection';
    Exit;
  end;
  if not ReadElementRecords(ACollection, Recs) then
  begin
    AMsg := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  if Length(Recs) = 0 then
  begin
    AMsg := 'empty ElementInfo.dat';
    Exit;
  end;
  First := FirstDayOfRecords(Recs);
  if First <= 0 then
  begin
    AMsg := 'no collection first day (ElementInfo record #0 has no date)';
    Exit;
  end;
  if ADayIndex <= 0 then
    ADayIndex := OutstandingDayIndex(ACollection);
  Q.DayIndex := ADayIndex;
  Order := nil;
  if not BuildCandidateOrder(ACollection, Recs, Order, Why) then
  begin
    AMsg := Why;
    Exit;
  end;
  AMsg := Why;
  SetLength(Q.Items, 0);
  SetLength(Q.Topics, 0);
  NI := 0;
  NT := 0;
  for I := 0 to High(Order) do
  begin
    K := Order[I];
    if EvaluateSlot(Recs, K, ADayIndex, First, Why) then
    begin
      if Recs[(K - 1) * SMO_REC_SIZE + SMO_EP_TYPE] = SMO_TYPE_ITEM then
      begin
        SetLength(Q.Items, NI + 1);
        Q.Items[NI] := K;
        Inc(NI);
      end
      else
      begin
        SetLength(Q.Topics, NT + 1);
        Q.Topics[NT] := K;
        Inc(NT);
      end;
    end;
  end;
  SetLength(Q.All, NI + NT);
  for I := 0 to NI - 1 do
    Q.All[I] := Q.Items[I];
  for I := 0 to NT - 1 do
    Q.All[NI + I] := Q.Topics[I];
  Result := True;
end;

{ ----------------------------------------------------------------- rebuild }

function SameArray(const A, B: TIntArray): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(A) <> Length(B) then
    Exit;
  for I := 0 to High(A) do
    if A[I] <> B[I] then
      Exit;
  Result := True;
end;

{ Restrict Q to the slots listed in ASlots. }
procedure FilterBySlots(var Q: TSMOutstandingArrays; const ASlots: TIntArray);
var
  Want: array of Boolean;
  MaxSlot, I, NI, NT: Integer;

  function Wanted(ASlot: Integer): Boolean;
  begin
    Result := (ASlot >= 1) and (ASlot <= MaxSlot) and Want[ASlot];
  end;

begin
  if Length(ASlots) = 0 then
    Exit;
  MaxSlot := 0;
  for I := 0 to High(ASlots) do
    if ASlots[I] > MaxSlot then
      MaxSlot := ASlots[I];
  SetLength(Want, MaxSlot + 1);
  for I := 0 to High(ASlots) do
    if (ASlots[I] >= 1) and (ASlots[I] <= MaxSlot) then
      Want[ASlots[I]] := True;
  NI := 0;
  for I := 0 to High(Q.Items) do
    if Wanted(Q.Items[I]) then
    begin
      Q.Items[NI] := Q.Items[I];
      Inc(NI);
    end;
  SetLength(Q.Items, NI);
  NT := 0;
  for I := 0 to High(Q.Topics) do
    if Wanted(Q.Topics[I]) then
    begin
      Q.Topics[NT] := Q.Topics[I];
      Inc(NT);
    end;
  SetLength(Q.Topics, NT);
  SetLength(Q.All, NI + NT);
  for I := 0 to NI - 1 do
    Q.All[I] := Q.Items[I];
  for I := 0 to NT - 1 do
    Q.All[NI + I] := Q.Topics[I];
end;

{ Two-phase commit of the three queue files.  Returns False with the originals
  untouched when the write phase fails. }
function WriteCache(ACollection: TSMCollection; const Q: TSMOutstandingArrays;
  out AMsg: string): Boolean;
var
  PAll, PItems, PTopics: string;
  TAll, TItems, TTopics: string;
  Err: string;
begin
  Result := False;
  AMsg := '';
  PAll := CollInfoPath(ACollection, SMO_OUT_ALL);
  PItems := CollInfoPath(ACollection, SMO_OUT_ITEMS);
  PTopics := CollInfoPath(ACollection, SMO_OUT_TOPICS);
  TAll := PAll + '.smtmp';
  TItems := PItems + '.smtmp';
  TTopics := PTopics + '.smtmp';
  { ---- phase 1: every file into its .smtmp }
  if not WriteArrayFile(TItems, Q.Items, Err) then
  begin
    AMsg := 'phase 1 ' + SMO_OUT_ITEMS + ': ' + Err;
    Exit;
  end;
  if not WriteArrayFile(TTopics, Q.Topics, Err) then
  begin
    AMsg := 'phase 1 ' + SMO_OUT_TOPICS + ': ' + Err;
    SysUtils.DeleteFile(TItems);
    Exit;
  end;
  if not WriteArrayFile(TAll, Q.All, Err) then
  begin
    AMsg := 'phase 1 ' + SMO_OUT_ALL + ': ' + Err;
    SysUtils.DeleteFile(TItems);
    SysUtils.DeleteFile(TTopics);
    Exit;
  end;
  { ---- phase 2: rename into place }
  if not ReplaceFile(TItems, PItems, Err) then
  begin
    AMsg := 'phase 2 ' + SMO_OUT_ITEMS + ': ' + Err;
    Exit;
  end;
  if not ReplaceFile(TTopics, PTopics, Err) then
  begin
    AMsg := 'phase 2 ' + SMO_OUT_TOPICS + ': ' + Err;
    Exit;
  end;
  if not ReplaceFile(TAll, PAll, Err) then
  begin
    AMsg := 'phase 2 ' + SMO_OUT_ALL + ': ' + Err;
    Exit;
  end;
  Result := True;
end;

function SetCacheDay(ACollection: TSMCollection; ADayIndex: Integer): Boolean;
var
  Ini: TIniFile;
begin
  Result := False;
  try
    Ini := TIniFile.Create(CollIniPath(ACollection));
    try
      Ini.WriteInteger('Learning', 'Outstanding day', ADayIndex);
      Result := True;
    finally
      Ini.Free;
    end;
  except
    Result := False;
  end;
end;

function RebuildOutstandingEx(ACollection: TSMCollection;
  const ASlots: TIntArray; ADayIndex: Integer;
  out Topics, Items: Integer; out AMsg: string): Boolean;
var
  Q: TSMOutstandingArrays;
  Msg: string;
begin
  Result := False;
  Topics := 0;
  Items := 0;
  AMsg := '';
  if ADayIndex <= 0 then
    ADayIndex := OutstandingDayIndex(ACollection);
  if ADayIndex <= 0 then
  begin
    AMsg := 'cannot determine the current collection day';
    Exit;
  end;
  if not ComputeOutstanding(ACollection, ADayIndex, Q, Msg) then
  begin
    AMsg := Msg;
    Exit;
  end;
  FilterBySlots(Q, ASlots);
  if not WriteCache(ACollection, Q, Msg) then
  begin
    AMsg := Msg;
    Exit;
  end;
  SetCacheDay(ACollection, ADayIndex);
  Topics := Length(Q.Topics);
  Items := Length(Q.Items);
  if Msg <> '' then
    AMsg := Format('%d topics + %d items for day %d (%s)',
      [Topics, Items, ADayIndex, Msg])
  else
    AMsg := Format('%d topics + %d items for day %d',
      [Topics, Items, ADayIndex]);
  Result := True;
end;

function RebuildOutstanding(ACollection: TSMCollection;
  out Topics, Items: Integer; out AMsg: string): Boolean;
begin
  Result := RebuildOutstandingEx(ACollection, nil, 0, Topics, Items, AMsg);
end;

function RebuildOutstanding(ACollection: TSMCollection; ADayIndex: Integer;
  out Topics, Items: Integer; out AMsg: string): Boolean;
begin
  Result := RebuildOutstandingEx(ACollection, nil, ADayIndex, Topics, Items, AMsg);
end;

function RebuildOutstandingSlots(ACollection: TSMCollection;
  const ASlots: TIntArray; ADayIndex: Integer;
  out Topics, Items: Integer; out AMsg: string): Boolean;
begin
  Result := RebuildOutstandingEx(ACollection, ASlots, ADayIndex, Topics, Items,
    AMsg);
end;

{ Outstanding.sub is the mixed queue.  The original may interleave/randomise it
  (Topic Proportion), so its ORDER is not compared; its MEMBERSHIP must be exactly
  items + topics, otherwise a stale inherited file could feed other consumers. }
function AllMembersMatch(ACollection: TSMCollection;
  const Q: TSMOutstandingArrays; out Why: string): Boolean;
var
  All: TIntArray;
  Seen: array of Boolean;
  I, MaxSlot: Integer;
begin
  Result := False;
  Why := '';
  if not ReadInt32Array(CollInfoPath(ACollection, SMO_OUT_ALL), All) then
  begin
    Why := SMO_OUT_ALL + ' is unreadable';
    Exit;
  end;
  if Length(All) <> Length(Q.Items) + Length(Q.Topics) then
  begin
    Why := Format('%s content mismatch (cache has %d, expected %d)',
      [SMO_OUT_ALL, Length(All), Length(Q.Items) + Length(Q.Topics)]);
    Exit;
  end;
  MaxSlot := 0;
  for I := 0 to High(Q.Items) do
    if Q.Items[I] > MaxSlot then
      MaxSlot := Q.Items[I];
  for I := 0 to High(Q.Topics) do
    if Q.Topics[I] > MaxSlot then
      MaxSlot := Q.Topics[I];
  SetLength(Seen, MaxSlot + 1);
  for I := 0 to High(Q.Items) do
    Seen[Q.Items[I]] := True;
  for I := 0 to High(Q.Topics) do
    Seen[Q.Topics[I]] := True;
  for I := 0 to High(All) do
  begin
    if (All[I] < 1) or (All[I] > MaxSlot) or (not Seen[All[I]]) then
    begin
      Why := Format('%s contains slot %d which is not outstanding',
        [SMO_OUT_ALL, All[I]]);
      Exit;
    end;
    Seen[All[I]] := False; { also flags duplicates }
  end;
  Result := True;
end;

function CacheMatches(ACollection: TSMCollection; const Q: TSMOutstandingArrays;
  out Why: string): Boolean;
var
  Items, Topics: TIntArray;
begin
  Result := False;
  Why := '';
  if not FileExists(CollInfoPath(ACollection, SMO_OUT_ITEMS)) then
  begin
    Why := SMO_OUT_ITEMS + ' is missing';
    Exit;
  end;
  if not FileExists(CollInfoPath(ACollection, SMO_OUT_TOPICS)) then
  begin
    Why := SMO_OUT_TOPICS + ' is missing';
    Exit;
  end;
  if not FileExists(CollInfoPath(ACollection, SMO_OUT_ALL)) then
  begin
    Why := SMO_OUT_ALL + ' is missing';
    Exit;
  end;
  if not ReadInt32Array(CollInfoPath(ACollection, SMO_OUT_ITEMS), Items) then
  begin
    Why := SMO_OUT_ITEMS + ' is unreadable';
    Exit;
  end;
  if not ReadInt32Array(CollInfoPath(ACollection, SMO_OUT_TOPICS), Topics) then
  begin
    Why := SMO_OUT_TOPICS + ' is unreadable';
    Exit;
  end;
  if not SameArray(Items, Q.Items) then
  begin
    Why := Format('%s content mismatch (cache has %d, expected %d)',
      [SMO_OUT_ITEMS, Length(Items), Length(Q.Items)]);
    Exit;
  end;
  if not SameArray(Topics, Q.Topics) then
  begin
    Why := Format('%s content mismatch (cache has %d, expected %d)',
      [SMO_OUT_TOPICS, Length(Topics), Length(Q.Topics)]);
    Exit;
  end;
  if not AllMembersMatch(ACollection, Q, Why) then
    Exit;
  Result := True;
end;

function EnsureOutstanding(ACollection: TSMCollection; ADayIndex: Integer;
  out Topics, Items: TIntArray; out Rebuilt: Boolean; out AMsg: string): Boolean;
var
  Q: TSMOutstandingArrays;
  CacheDay, T, I: Integer;
  Msg, Why: string;
begin
  Result := False;
  Rebuilt := False;
  SetLength(Topics, 0);
  SetLength(Items, 0);
  AMsg := '';
  if ADayIndex <= 0 then
    ADayIndex := OutstandingDayIndex(ACollection);
  if ADayIndex <= 0 then
  begin
    AMsg := 'cannot determine the current collection day';
    Exit;
  end;
  if not ComputeOutstanding(ACollection, ADayIndex, Q, Msg) then
  begin
    AMsg := Msg;
    Exit;
  end;
  if Msg <> '' then
    AMsg := Msg;
  CacheDay := OutstandingCacheDay(ACollection);
  Why := '';
  if (CacheDay = ADayIndex) and CacheMatches(ACollection, Q, Why) then
  begin
    { fresh cache: the computed queue equals the persisted one }
    Topics := Q.Topics;
    Items := Q.Items;
    Result := True;
    Exit;
  end;
  if (CacheDay <> ADayIndex) and (Why = '') then
    Why := Format('Outstanding day=%d but the current day is %d',
      [CacheDay, ADayIndex]);
  if not WriteCache(ACollection, Q, Msg) then
  begin
    { read-only collection: still return the correct queue }
    Topics := Q.Topics;
    Items := Q.Items;
    AMsg := 'cache could not be rebuilt (' + Msg + '): ' + Why;
    Result := True;
    Exit;
  end;
  SetCacheDay(ACollection, ADayIndex);
  Rebuilt := True;
  T := Length(Q.Topics);
  I := Length(Q.Items);
  AMsg := Format('rebuilt day %d: %d topics + %d items (was: %s)',
    [ADayIndex, T, I, Why]);
  Topics := Q.Topics;
  Items := Q.Items;
  Result := True;
end;

function DeleteOutstandingCache(ACollection: TSMCollection;
  out AMsg: string): Boolean;
const
  NAMES: array[0..2] of string = (SMO_OUT_ALL, SMO_OUT_ITEMS, SMO_OUT_TOPICS);
var
  I: Integer;
  P: string;
begin
  Result := True;
  AMsg := '';
  for I := 0 to High(NAMES) do
  begin
    P := CollInfoPath(ACollection, NAMES[I]);
    if FileExists(P) then
      if not SysUtils.DeleteFile(P) then
      begin
        Result := False;
        AMsg := AMsg + 'cannot delete ' + P + '; ';
      end;
  end;
end;

end.
