unit smworkload;

{ SuperMemo 19 - learning workload (info/workload.dat) and outstanding queues.

  Everything below was verified against real collections produced by sm19.exe
  and against the disassembly of sm19.exe (Ghidra 12.2).  See
  WORKLOAD_QUEUE_REPORT.md in the repository root for the evidence.

  info/workload.dat
  -----------------
  The file is a plain array of 8-byte day records, one record per collection
  day, with NO header:

      +0  Word   number of ITEMs  scheduled for repetition on that day
      +2  Word   number of TOPICs scheduled for repetition on that day
      +4  LongWord  unused/legacy (always 0 in every collection we inspected;
                    the original zero-fills it when it appends a new record)

  Record #0 belongs to the collection's FIRST DAY, i.e. the day stored in
  record #0 of info/ElementInfo.dat (its +20 TDateTime).  Record #d therefore
  belongs to FirstDay + d days.  Example: EXTEST first day = 2026-11-22 and its
  file holds 9 records; the non-zero ones are
      #1 (1 item, 4 topics)  #3 (2 items)  #4 (2 topics)  #6 (1 topic)
  which is exactly the schedule derived from the elements' +20/+34 fields
  (intervals 1, 3, 4, 6 days).

  A freshly created collection carries 72 bytes = 9 records; the file grows in
  whole 8-byte records when a later day is scheduled (ABC.bak_verify: 160 bytes
  = 20 records, last used day #19).

  Elements
  --------
  +0   Byte     ElementType: 0 = Topic, 1 = Item, 4 = Concept
  +2   LongInt  TitleId: -1 means deleted/free slot
  +20  Double   last repetition moment (Delphi TDateTime)
  +16  Word     interval in days  (2026-12-01 corrected; +34 is the new/old ratio)

  Outstanding queues
  ------------------
  info/OutstandingItems.sub   int32 array of element slots, items only
  info/OutstandingTopics.sub  int32 array of element slots, topics only
  info/Outstanding.sub        int32 array, the learning queue: the rebuilt
                              form is Items ++ Topics
  info/priority.sub           int32 array, master priority order

  These three .sub files are a DERIVED CACHE.  The original rebuilds them when
  the collection day number changes (see FUN_00a5fd60 / WORKLOAD_QUEUE_REPORT.md
  §4.3) and rewrites them from memory on a same-day open.  Our reconstruction
  has no writer for them, so BuildTodayQueue used to return the stale copy that
  came with the collection - newly due material never reached the Learn queue.

  The writer now lives in smoutstanding.pas.  BuildTodayQueue validates the
  cache against the element records on every call and rebuilds it lazily
  (smoutstanding.EnsureOutstanding).  A cache is stale when a file is missing,
  [Learning] Outstanding day differs from the current day number, or the
  persisted membership/order differs from the computed queue.
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, IniFiles,
  smcollection, smnumcodec, smoutstanding;

const
  SM_WORKLOAD_DAY_SIZE = 8;
  SM_WORKLOAD_MIN_DAYS = 9;      { the 72-byte default file }

  SM_EL_TYPE_OFFSET      = 0;
  SM_EL_STATUS_OFFSET    = 1;    { 0=pending, 1=已排程, 2=Done/退役, 3=空槽 }
  SM_EL_TITLEID_OFFSET   = 2;
  SM_EL_REPS_OFFSET      = 12;   { u16 repetitions }
  SM_EL_LASTREP_OFFSET   = 20;
  SM_EL_INTERVAL_OFFSET  = 16;   { u16 整数天；2026-12-01 字段更正（旧值 34 是倍率） }
  SM_EL_RATIO_OFFSET     = 34;   { 6B Real48：上一重复的 new/old 倍率 }
  SM_ELEMENT_REC_SIZE    = 118;

  SM_TYPE_TOPIC   = 0;
  SM_TYPE_ITEM    = 1;
  SM_TYPE_CONCEPT = 4;

type
  TSMWorkloadDay = record
    Date: TDateTime;      { calendar day the record belongs to }
    Count: Integer;       { items + topics scheduled that day }
    Minutes: Double;      { estimated learning time (see LoadWorkload) }
    Items: Integer;       { items scheduled that day }
    Topics: Integer;      { topics scheduled that day }
  end;
  TSMWorkload = array of TSMWorkloadDay;

{ Day #0 of the collection: the date stored in ElementInfo record #0 (+20). }
function CollectionFirstDay(ACollection: TSMCollection): TDateTime;

{ 1-based collection day number of ADate (0 = "now"), i.e. the value the original
  keeps in collection.ini [Stats] Day and in [Learning] Outstanding day. }
function CollectionDayNumber(ACollection: TSMCollection; ADate: TDateTime = 0): Integer;

{ Read info/workload.dat.  Returns False when the file is missing or truncated. }
function LoadWorkload(ACollection: TSMCollection; out W: TSMWorkload): Boolean;

{ Predict the workload of the next Days days from the elements themselves:
  next repetition = last repetition + interval, bucketed exactly like workload.dat. }
function PredictWorkload(ACollection: TSMCollection; Days: Integer;
  out W: TSMWorkload): Boolean;

{ The persisted learning queue split by element type (OutstandingTopics.sub /
  OutstandingItems.sub).  When those files are missing the queue is derived from
  priority.sub, keeping the elements that are due today or earlier. }
function BuildTodayQueue(ACollection: TSMCollection;
  out Topics, Items: TIntArray): Boolean;

{ info/priority.sub as an int32 array (element slots, index 0 = highest priority). }
function LoadPriorityQueue(ACollection: TSMCollection; out Queue: TIntArray): Boolean;

{ collection.ini [Learning] Outstanding day; 0 when absent. }
function OutstandingDay(ACollection: TSMCollection): Integer;

{ Estimated minutes per repetition, used for TSMWorkloadDay.Minutes.
  This is our own estimate: total minutes from stats/time.dat divided by the
  total number of repetitions from stats/itemreps.dat + stats/topicreps.dat. }
function AverageMinutesPerRepetition(ACollection: TSMCollection): Double;

implementation

{ ------------------------------------------------------------------ helpers }

function CollFile(ACollection: TSMCollection; const ASub: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + ASub;
end;

function ReadIntArray(const AFile: string; out AData: TIntArray): Boolean;
var
  St: TFileStream;
  N: Integer;
begin
  SetLength(AData, 0);
  Result := False;
  if not FileExists(AFile) then
    Exit;
  N := 0;
  try
    St := TFileStream.Create(AFile, fmOpenRead or fmShareDenyNone);
    try
      N := St.Size div SizeOf(LongInt);
      if N < 0 then
        N := 0;
      SetLength(AData, N);
      if N > 0 then
        St.ReadBuffer(AData[0], N * SizeOf(LongInt));
    finally
      St.Free;
    end;
    Result := True;
  except
    SetLength(AData, 0);
    Result := False;
  end;
end;

function ReadElementCount(ACollection: TSMCollection): Integer;
var
  St: TFileStream;
  Sz: Int64;
begin
  Result := 0;
  try
    St := TFileStream.Create(CollFile(ACollection, 'info/ElementInfo.dat'),
      fmOpenRead or fmShareDenyNone);
    try
      Sz := St.Size;
    finally
      St.Free;
    end;
    Result := Sz div SM_ELEMENT_REC_SIZE;
  except
    Result := 0;
  end;
end;

{ Read one 118-byte element record (0-based index). }
function ReadElementRecord(ACollection: TSMCollection; AIndex, ACount: Integer;
  out ARec: TBytes): Boolean;
var
  St: TFileStream;
begin
  Result := False;
  SetLength(ARec, 0);
  if (AIndex < 0) or (AIndex >= ACount) then
    Exit;
  try
    St := TFileStream.Create(CollFile(ACollection, 'info/ElementInfo.dat'),
      fmOpenRead or fmShareDenyNone);
    try
      St.Position := Int64(AIndex) * SM_ELEMENT_REC_SIZE;
      SetLength(ARec, SM_ELEMENT_REC_SIZE);
      St.ReadBuffer(ARec[0], SM_ELEMENT_REC_SIZE);
      Result := True;
    finally
      St.Free;
    end;
  except
    SetLength(ARec, 0);
    Result := False;
  end;
end;

function RecByte(const ARec: TBytes; AOff: Integer): Byte;
begin
  Result := ARec[AOff];
end;

function RecInt(const ARec: TBytes; AOff: Integer): Integer;
begin
  Move(ARec[AOff], Result, SizeOf(Integer));
end;

function RecDouble(const ARec: TBytes; AOff: Integer): Double;
begin
  Move(ARec[AOff], Result, SizeOf(Double));
end;

function RecInterval(const ARec: TBytes): Double;
begin
  { +16 是 u16 整数天。旧代码读 +34 的 6 字节 Real48，那是 new/old 倍率。 }
  Result := Word(ARec[SM_EL_INTERVAL_OFFSET]) or
            (Word(ARec[SM_EL_INTERVAL_OFFSET + 1]) shl 8);
end;

function DayOnly(const AValue: TDateTime): TDateTime;
begin
  Result := Int(AValue);
end;

function IsLiveElement(const ARec: TBytes): Boolean;
begin
  Result := (Length(ARec) >= SM_ELEMENT_REC_SIZE) and
            (RecInt(ARec, SM_EL_TITLEID_OFFSET) <> -1);
end;

{ --------------------------------------------------------------- first day }

function CollectionFirstDay(ACollection: TSMCollection): TDateTime;
var
  Count: Integer;
  Rec: TBytes;
begin
  Result := 0;
  Count := ReadElementCount(ACollection);
  if not ReadElementRecord(ACollection, 0, Count, Rec) then
    Exit;
  Result := RecDouble(Rec, SM_EL_LASTREP_OFFSET);
  if Result < 1 then
    Result := 0
  else
    Result := DayOnly(Result);
end;

function CollectionDayNumber(ACollection: TSMCollection; ADate: TDateTime): Integer;
var
  First, Today: TDateTime;
  Shift: Double;
  Ini: TIniFile;
begin
  Result := 0;
  First := CollectionFirstDay(ACollection);
  if First <= 0 then
    Exit;
  if ADate = 0 then
    Today := Now
  else
    Today := ADate;
  { [Learning] Midnight shift = hours after midnight that still count as the
    previous day; default 0. }
  Shift := 0;
  try
    Ini := TIniFile.Create(CollFile(ACollection, 'collection.ini'));
    try
      Shift := Ini.ReadInteger('Learning', 'Midnight shift', 0) / 24.0;
    finally
      Ini.Free;
    end;
  except
    Shift := 0;
  end;
  Result := Trunc(DayOnly(Today - Shift) - First) + 1;
  if Result < 1 then
    Result := 1;
end;

function OutstandingDay(ACollection: TSMCollection): Integer;
var
  Ini: TIniFile;
begin
  Result := 0;
  try
    Ini := TIniFile.Create(CollFile(ACollection, 'collection.ini'));
    try
      Result := Ini.ReadInteger('Learning', 'Outstanding day', 0);
    finally
      Ini.Free;
    end;
  except
    Result := 0;
  end;
end;

{ ---------------------------------------------------------------- workload }

function DayRec(const ARaw: Pointer): TSMWorkloadDay;
var
  Items, Topics: Word;
begin
  Move(ARaw^, Items, SizeOf(Word));
  Move(PByte(ARaw)[2], Topics, SizeOf(Word));
  Result.Items := Items;
  Result.Topics := Topics;
  Result.Count := Items + Topics;
  Result.Minutes := 0;
  Result.Date := 0;
end;

function LoadWorkload(ACollection: TSMCollection; out W: TSMWorkload): Boolean;
var
  St: TFileStream;
  First: TDateTime;
  N, I: Integer;
  Buf: array[0..SM_WORKLOAD_DAY_SIZE - 1] of Byte;
  Avg: Double;
begin
  SetLength(W, 0);
  Result := False;
  if not FileExists(CollFile(ACollection, 'info/workload.dat')) then
    Exit;
  First := CollectionFirstDay(ACollection);
  Avg := AverageMinutesPerRepetition(ACollection);
  try
    St := TFileStream.Create(CollFile(ACollection, 'info/workload.dat'),
      fmOpenRead or fmShareDenyNone);
    try
      N := St.Size div SM_WORKLOAD_DAY_SIZE;
      SetLength(W, N);
      for I := 0 to N - 1 do
      begin
        St.Position := Int64(I) * SM_WORKLOAD_DAY_SIZE;
        if St.Read(Buf, SM_WORKLOAD_DAY_SIZE) <> SM_WORKLOAD_DAY_SIZE then
          Break;
        W[I] := DayRec(@Buf[0]);
        W[I].Date := First + I;
        W[I].Minutes := W[I].Count * Avg;
      end;
    finally
      St.Free;
    end;
    Result := True;
  except
    SetLength(W, 0);
    Result := False;
  end;
end;

function PredictWorkload(ACollection: TSMCollection; Days: Integer;
  out W: TSMWorkload): Boolean;
var
  Els: TSMElements;
  E: TSMElement;
  First, Today, NextDate: TDateTime;
  I, Off: Integer;
  Iv: Double;
  Rec: TBytes;
begin
  SetLength(W, 0);
  Result := False;
  if Days <= 0 then
    Exit;
  First := CollectionFirstDay(ACollection);
  if First <= 0 then
    First := DayOnly(Now);
  Today := DayOnly(Now);

  SetLength(W, Days);
  for I := 0 to Days - 1 do
  begin
    W[I].Date := Today + I;
    W[I].Items := 0;
    W[I].Topics := 0;
    W[I].Count := 0;
    W[I].Minutes := 0;
  end;

  Els := ACollection.Elements;
  for I := 0 to High(Els) do
  begin
    E := Els[I];
    Rec := E.Raw;
    if not IsLiveElement(Rec) then
      Continue;
    if (E.ElementType <> SM_TYPE_TOPIC) and (E.ElementType <> SM_TYPE_ITEM) then
      Continue;
    Iv := RecInterval(Rec);
    if Iv < 1 then
      Continue;
    NextDate := RecDouble(Rec, SM_EL_LASTREP_OFFSET);
    if NextDate <= 0 then
      Continue;
    NextDate := DayOnly(NextDate) + Round(Iv);
    Off := Trunc(NextDate - Today);
    if (Off < 0) or (Off >= Days) then
      Continue;
    if E.ElementType = SM_TYPE_ITEM then
      Inc(W[Off].Items)
    else
      Inc(W[Off].Topics);
    Inc(W[Off].Count);
  end;

  Result := True;
end;

function AverageMinutesPerRepetition(ACollection: TSMCollection): Double;
var
  Minutes, Reps: TIntArray;
  TotalMin, TotalRep: Int64;
  I: Integer;
begin
  Result := 0;
  TotalMin := 0;
  TotalRep := 0;
  if ReadIntArray(CollFile(ACollection, 'stats/time.dat'), Minutes) then
    for I := 0 to High(Minutes) do
      if Minutes[I] > 0 then
        Inc(TotalMin, Minutes[I]);
  if ReadIntArray(CollFile(ACollection, 'stats/itemreps.dat'), Reps) then
    for I := 0 to High(Reps) do
      if Reps[I] > 0 then
        Inc(TotalRep, Reps[I]);
  if ReadIntArray(CollFile(ACollection, 'stats/topicreps.dat'), Reps) then
    for I := 0 to High(Reps) do
      if Reps[I] > 0 then
        Inc(TotalRep, Reps[I]);
  if TotalRep > 0 then
    Result := TotalMin / TotalRep;
end;

{ ----------------------------------------------------------------- queues }

function LoadPriorityQueue(ACollection: TSMCollection; out Queue: TIntArray): Boolean;
begin
  Result := ReadIntArray(CollFile(ACollection, 'info/priority.sub'), Queue);
end;

function BuildTodayQueue(ACollection: TSMCollection;
  out Topics, Items: TIntArray): Boolean;
var
  Prio: TIntArray;
  Els: TSMElements;
  Today, First, NextDate: TDateTime;
  NI, NT, Slot, Off, DayIdx, Reps, IvInt: Integer;
  Iv: Double;
  Rebuilt: Boolean;
  Msg: string;
begin
  SetLength(Topics, 0);
  SetLength(Items, 0);
  Result := False;

  { The original persists the three queues and we now maintain them:
    smoutstanding validates the cache against the element records and rebuilds
    it when the collection day changed or the cached membership is stale. }
  DayIdx := CollectionDayNumber(ACollection);
  if smoutstanding.EnsureOutstanding(ACollection, DayIdx, Topics, Items,
    Rebuilt, Msg) then
  begin
    Result := True;
    Exit;
  end;

  { Last-resort fallback (no ElementInfo.dat / no first day): rebuild from
    priority order, keeping the elements due today.  This is the pre-P8 code
    path; it stays only so that a damaged collection still shows something. }
  if not LoadPriorityQueue(ACollection, Prio) then
    Exit;
  Els := ACollection.Elements;
  First := CollectionFirstDay(ACollection);
  if First <= 0 then
    First := DayOnly(Now);
  Today := DayOnly(Now);
  NI := 0;
  NT := 0;
  for Slot := 0 to High(Prio) do
  begin
    if (Prio[Slot] < 1) or (Prio[Slot] > Length(Els)) then
      Continue;
    if not IsLiveElement(Els[Prio[Slot] - 1].Raw) then
      Continue;
    if (Els[Prio[Slot] - 1].ElementType <> SM_TYPE_TOPIC) and
       (Els[Prio[Slot] - 1].ElementType <> SM_TYPE_ITEM) then
      Continue;
    Reps := Word(Els[Prio[Slot] - 1].Raw[SM_EL_REPS_OFFSET]) or
            (Word(Els[Prio[Slot] - 1].Raw[SM_EL_REPS_OFFSET + 1]) shl 8);
    IvInt := Word(Els[Prio[Slot] - 1].Raw[SM_EL_INTERVAL_OFFSET]) or
             (Word(Els[Prio[Slot] - 1].Raw[SM_EL_INTERVAL_OFFSET + 1]) shl 8);
    { Done/Forget clear reps and interval; those never come back into the queue.
      status +1 = 2 is the original's Done marker (see smelwindlearn P9). }
    if Els[Prio[Slot] - 1].Raw[SM_EL_STATUS_OFFSET] = 2 then
      Continue;
    if (Reps = 0) and (IvInt = 0) then
      Continue;
    Iv := RecInterval(Els[Prio[Slot] - 1].Raw);
    NextDate := RecDouble(Els[Prio[Slot] - 1].Raw, SM_EL_LASTREP_OFFSET);
    if NextDate <= 0 then
      NextDate := First;
    if Iv >= 1 then
      NextDate := DayOnly(NextDate) + Round(Iv)
    else
      NextDate := DayOnly(NextDate);
    Off := Trunc(DayOnly(NextDate) - Today); { 0 = today, negative = overdue }
    if Off > 0 then
      Continue;
    if Els[Prio[Slot] - 1].ElementType = SM_TYPE_ITEM then
    begin
      SetLength(Items, NI + 1);
      Items[NI] := Prio[Slot];
      Inc(NI);
    end
    else
    begin
      SetLength(Topics, NT + 1);
      Topics[NT] := Prio[Slot];
      Inc(NT);
    end;
  end;
  Result := True;
end;

end.
