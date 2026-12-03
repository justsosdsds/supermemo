program testoutstanding;
{ P8 验收：info/Outstanding*.sub 的重建（smoutstanding.pas）与
  smworkload.BuildTodayQueue 的缓存一致性。

  覆盖：
    §1 IsOutstandingToday 的判 due 规则（到期 / 未到期 / Done 退役 / pending /
       死槽 / Concept / 越界）
    §2 RebuildOutstanding 写出的三个 .sub 内容 = 手算结果（含 priority 序、
       priority 里缺失的活元素补到队尾）
    §3 BuildTodayQueue：到期元素一个不漏，Done/未到期/pending 不进队列
    §4 陈旧缓存（内容错 / 缺文件 / Outstanding day 是昨天）自动重建
    §5 同一天里元素记录变了（模拟评分后新到期）→ 缓存内容校验能发现并重建
    §6 RebuildOutstandingSlots 只重建点名的槽位
    §7 10k 元素性能

  编译：tools\build_testoutstanding.cmd
  运行：tools\outstandingobj\testoutstanding.exe [集合目录]
        不传目录时用 exe 同目录下的 outstanding_test_coll。 }
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Classes, SysUtils, DateUtils, IniFiles,
  smcollection, smpriority, smoutstanding, smworkload;

const
  REC = 118;
  TYPE_TOPIC = 0;
  TYPE_ITEM = 1;
  TYPE_CONCEPT = 4;
  INFO = 'info';

var
  Checks: Integer = 0;
  Fails: Integer = 0;
  Log: TStringList;
  Root: string;

procedure Note(const S: string);
begin
  Log.Add('NOTE|' + S);
end;

procedure Check(const AName, AExpected, AActual: string; ACond: Boolean);
begin
  Inc(Checks);
  if not ACond then
    Inc(Fails);
  if ACond then
    Log.Add(Format('CHECK|%s|PASS|expected=%s|actual=%s',
      [AName, AExpected, AActual]))
  else
    Log.Add(Format('CHECK|%s|FAIL|expected=%s|actual=%s',
      [AName, AExpected, AActual]));
end;

procedure CheckInt(const AName: string; AExpected, AActual: Integer);
begin
  Check(AName, IntToStr(AExpected), IntToStr(AActual), AExpected = AActual);
end;

procedure CheckStr(const AName, AExpected, AActual: string);
begin
  Check(AName, AExpected, AActual, AExpected = AActual);
end;

{ --------------------------------------------------------------- collection }

type
  TRec = array[0..REC - 1] of Byte;

function DayOnly(const V: TDateTime): TDateTime; inline;
begin
  Result := Int(V);
end;

function DayIndex(AFirst, ADate: TDateTime): Integer; inline;
begin
  Result := Trunc(DayOnly(ADate) - DayOnly(AFirst)) + 1;
end;

procedure PutU16(var R: TRec; AOff: Integer; AValue: Word);
begin
  R[AOff] := Byte(AValue and $FF);
  R[AOff + 1] := Byte((AValue shr 8) and $FF);
end;

procedure PutI32(var R: TRec; AOff: Integer; AValue: Integer);
begin
  Move(AValue, R[AOff], SizeOf(Integer));
end;

procedure PutF64(var R: TRec; AOff: Integer; AValue: Double);
begin
  Move(AValue, R[AOff], SizeOf(Double));
end;

function MakeRec(AType: Byte; ATitle: Integer; AStatus: Byte;
  AReps, AInterval: Word; ALastRep: TDateTime): TRec;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result[0] := AType;
  Result[1] := AStatus;
  PutI32(Result, 2, ATitle);
  PutU16(Result, 12, AReps);
  PutU16(Result, 16, AInterval);
  PutF64(Result, 20, ALastRep);
  { AF = 1.2 (Real48: exponent 129, mantissa 0x1999_9999_99) }
  Result[28] := 129;
  Result[29] := $99;
  Result[30] := $99;
  Result[31] := $99;
  Result[32] := $99;
  Result[33] := $19;
end;

function ArrText(const A: TIntArray): string;
var
  I: Integer;
begin
  Result := '[';
  for I := 0 to High(A) do
  begin
    if I > 0 then
      Result := Result + ',';
    Result := Result + IntToStr(A[I]);
  end;
  Result := Result + ']';
end;

function P(const S: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + S;
end;

procedure EnsureDir(const ADir: string);
begin
  if not ForceDirectories(ADir) then
    raise Exception.Create('cannot create ' + ADir);
end;

procedure WriteRecs(const AFile: string; const ARecs: array of TRec);
var
  fs: TFileStream;
  I: Integer;
begin
  fs := TFileStream.Create(AFile, fmCreate);
  try
    for I := 0 to High(ARecs) do
      fs.WriteBuffer(ARecs[I], REC);
  finally
    fs.Free;
  end;
end;

procedure WriteInts(const AFile: string; const A: array of Integer);
var
  fs: TFileStream;
  I, V: Integer;
begin
  fs := TFileStream.Create(AFile, fmCreate);
  try
    for I := 0 to High(A) do
    begin
      V := A[I];
      fs.WriteBuffer(V, SizeOf(Integer));
    end;
  finally
    fs.Free;
  end;
end;

function ReadInts(const AFile: string): TIntArray;
var
  fs: TFileStream;
  N, I: Integer;
begin
  SetLength(Result, 0);
  if not FileExists(AFile) then
    Exit;
  fs := TFileStream.Create(AFile, fmOpenRead or fmShareDenyNone);
  try
    N := fs.Size div SizeOf(Integer);
    SetLength(Result, N);
    for I := 0 to N - 1 do
      fs.ReadBuffer(Result[I], SizeOf(Integer));
  finally
    fs.Free;
  end;
end;

function IniDay(ACollection: TSMCollection): Integer;
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(IncludeTrailingPathDelimiter(ACollection.Root) +
    'collection.ini');
  try
    Result := Ini.ReadInteger('Learning', 'Outstanding day', -1);
  finally
    Ini.Free;
  end;
end;

procedure IniSetDay(ACollection: TSMCollection; ADay: Integer);
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(IncludeTrailingPathDelimiter(ACollection.Root) +
    'collection.ini');
  try
    Ini.WriteInteger('Learning', 'Outstanding day', ADay);
  finally
    Ini.Free;
  end;
end;

function HasSlot(const A: TIntArray; ASlot: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(A) do
    if A[I] = ASlot then
      Exit(True);
end;

function IndexOfSlot(const A: TIntArray; ASlot: Integer): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(A) do
    if A[I] = ASlot then
      Exit(I);
end;

procedure SetLastRep(ASlot: Integer; AValue: TDateTime);
var
  fs: TFileStream;
  V: Double;
begin
  fs := TFileStream.Create(P(INFO + PathDelim + 'ElementInfo.dat'),
    fmOpenReadWrite or fmShareDenyNone);
  try
    V := AValue;
    fs.Position := (ASlot - 1) * REC + 20;
    fs.WriteBuffer(V, SizeOf(Double));
  finally
    fs.Free;
  end;
end;

procedure SetStatus(ASlot: Integer; AValue: Byte);
var
  fs: TFileStream;
  B: Byte;
begin
  fs := TFileStream.Create(P(INFO + PathDelim + 'ElementInfo.dat'),
    fmOpenReadWrite or fmShareDenyNone);
  try
    B := AValue;
    fs.Position := (ASlot - 1) * REC + 1;
    fs.WriteBuffer(B, SizeOf(Byte));
  finally
    fs.Free;
  end;
end;

{ -------------------------------------------------------------- build fixture }

var
  FirstDay, Today: TDateTime;
  TodayIdx: Integer;
  C: TSMCollection;

procedure CleanupRoot; forward;

procedure BuildFixture;
var
  Recs: array[0..13] of TRec;
  Ini: TIniFile;
begin
  CleanupRoot;
  FirstDay := DayOnly(Now) - 20;
  Today := DayOnly(Now);
  TodayIdx := DayIndex(FirstDay, Today);

  { slot / type / title / status / reps / interval / lastRep }
  Recs[0] := MakeRec(TYPE_CONCEPT, 1, 2, 0, 0, FirstDay);   { 1 concept (first day) }
  Recs[1] := MakeRec(TYPE_TOPIC, 4, 1, 1, 2, Today - 6);    { 2 overdue 4 days }
  Recs[2] := MakeRec(TYPE_ITEM, 7, 1, 1, 1, Today - 3);     { 3 overdue 2 days }
  Recs[3] := MakeRec(TYPE_TOPIC, 3, 1, 1, 1, Today - 1);    { 4 due today }
  Recs[4] := MakeRec(TYPE_TOPIC, 10, 1, 1, 5, Today - 1);   { 5 future }
  Recs[5] := MakeRec(TYPE_ITEM, 11, 1, 1, 2, Today);        { 6 future }
  Recs[6] := MakeRec(TYPE_TOPIC, 15, 1, 0, 0, Today - 5);   { 7 Done topic }
  Recs[7] := MakeRec(TYPE_ITEM, 12, 1, 0, 0, Today - 5);    { 8 Done item }
  Recs[8] := MakeRec(TYPE_TOPIC, 14, 0, 0, 0, Today - 5);   { 9 pending topic }
  Recs[9] := MakeRec(TYPE_TOPIC, -1, 0, 0, 0, Today - 5);   { 10 dead slot }
  Recs[10] := MakeRec(TYPE_ITEM, 8, 1, 1, 2, Today - 2);    { 11 due today }
  Recs[11] := MakeRec(TYPE_TOPIC, 9, 1, 1, 3, Today - 15);  { 12 very overdue }
  Recs[12] := MakeRec(TYPE_ITEM, 6, 0, 0, 0, Today - 5);    { 13 pending item }
  Recs[13] := MakeRec(TYPE_TOPIC, 5, 1, 1, 1, 0);           { 14 no date -> due }

  EnsureDir(P(INFO));
  WriteRecs(P(INFO + PathDelim + 'ElementInfo.dat'), Recs);

  { priority: scrambled, misses slot 14 (must be appended), keeps dead 10 and
    concept 1 (both must be ignored). }
  WriteInts(P(INFO + PathDelim + 'priority.sub'),
    [12, 2, 3, 11, 4, 5, 6, 7, 8, 9, 10, 13, 1]);

  Ini := TIniFile.Create(P('collection.ini'));
  try
    Ini.WriteInteger('Learning', 'Outstanding day', 0);
    Ini.WriteInteger('Learning', 'Midnight shift', 0);
  finally
    Ini.Free;
  end;
end;

procedure CleanupRoot;
var
  InfoDir: string;
begin
  if not DirectoryExists(Root) then
    Exit;
  InfoDir := IncludeTrailingPathDelimiter(Root) + INFO;
  if DirectoryExists(InfoDir) then
  begin
    DeleteFile(InfoDir + PathDelim + 'ElementInfo.dat');
    DeleteFile(InfoDir + PathDelim + 'priority.sub');
    DeleteFile(InfoDir + PathDelim + 'Outstanding.sub');
    DeleteFile(InfoDir + PathDelim + 'OutstandingItems.sub');
    DeleteFile(InfoDir + PathDelim + 'OutstandingTopics.sub');
    RemoveDir(InfoDir);
  end;
  DeleteFile(IncludeTrailingPathDelimiter(Root) + 'collection.ini');
  RemoveDir(Root);
end;

{ ------------------------------------------------------------------- §1 rules }

procedure TestRules;
var
  Why: string;
  Ok: Boolean;
begin
  Note('=== §1 IsOutstandingToday rules ===');

  Ok := smoutstanding.IsOutstandingToday(C, 2, TodayIdx, Why);
  Check('slot2 overdue topic is due', 'True', BoolToStr(Ok, True), Ok);
  Note('WHY|slot2|' + Why);

  Ok := smoutstanding.IsOutstandingToday(C, 5, TodayIdx, Why);
  Check('slot5 future topic is not due', 'False', BoolToStr(Ok, True), not Ok);
  Note('WHY|slot5|' + Why);

  Ok := smoutstanding.IsOutstandingToday(C, 7, TodayIdx, Why);
  Check('slot7 Done topic is not due', 'False', BoolToStr(Ok, True), not Ok);
  Check('slot7 reason names retirement', 'retired', Copy(Why, 1, 7),
    Copy(Why, 1, 7) = 'retired');

  Ok := smoutstanding.IsOutstandingToday(C, 9, TodayIdx, Why);
  Check('slot9 pending topic is not due', 'False', BoolToStr(Ok, True), not Ok);
  Check('slot9 reason names pending', 'pending', Copy(Why, 1, 7),
    Copy(Why, 1, 7) = 'pending');

  Ok := smoutstanding.IsOutstandingToday(C, 1, TodayIdx, Why);
  Check('slot1 Concept is not due', 'False', BoolToStr(Ok, True), not Ok);
  Check('slot1 reason names dropslot', 'dropslot', Copy(Why, 1, 8),
    Copy(Why, 1, 8) = 'dropslot');

  Ok := smoutstanding.IsOutstandingToday(C, 10, TodayIdx, Why);
  Check('slot10 dead slot is not due', 'False', BoolToStr(Ok, True), not Ok);

  Ok := smoutstanding.IsOutstandingToday(C, 99, TodayIdx, Why);
  Check('slot99 out of range', 'False', BoolToStr(Ok, True), not Ok);
  Check('slot99 reason', 'out of range', Why, Why = 'out of range');
end;

{ ------------------------------------------------------------------- §2 files }

{ --------------------------------------------- §1b Done marker (+1 = 2) }

procedure TestRetiredMarker;
var
  Why: string;
  Ok: Boolean;
begin
  Note('=== §1b Done marker status(+1)=2 (P9 finding) ===');
  { slot5 is a future topic with reps=1/interval=5.  Mark it Done (status=2)
    while keeping reps/interval: the marker alone must keep it out of the queue. }
  SetStatus(5, 2);
  Ok := smoutstanding.IsOutstandingToday(C, 5, TodayIdx, Why);
  Check('status=2 element is not due even with reps/interval set', 'False',
    BoolToStr(Ok, True), not Ok);
  Check('status=2 reason names retirement', 'retired (status=2',
    Copy(Why, 1, 17), Copy(Why, 1, 17) = 'retired (status=2');
  Note('WHY|status2|' + Why);
  SetStatus(5, 1);
  Ok := smoutstanding.IsOutstandingToday(C, 5, TodayIdx, Why);
  Check('restored status=1 slot5 is future again', 'False',
    BoolToStr(Ok, True), not Ok);
  Check('restored reason is future', 'future', Copy(Why, 1, 6),
    Copy(Why, 1, 6) = 'future');
end;

procedure TestRebuild;
var
  T, I2: Integer;
  Msg: string;
  Tp, It, All: TIntArray;
  Ok: Boolean;
begin
  Note('=== §2 RebuildOutstanding contents ===');
  Ok := smoutstanding.RebuildOutstanding(C, T, I2, Msg);
  Check('RebuildOutstanding returns True', 'True', BoolToStr(Ok, True), Ok);
  Note('REBUILD|' + Msg);
  CheckInt('rebuilt topic count', 4, T);
  CheckInt('rebuilt item count', 2, I2);

  Tp := ReadInts(P(INFO + PathDelim + 'OutstandingTopics.sub'));
  It := ReadInts(P(INFO + PathDelim + 'OutstandingItems.sub'));
  All := ReadInts(P(INFO + PathDelim + 'Outstanding.sub'));
  CheckStr('OutstandingTopics.sub = priority order of due topics', '[12,2,4,14]',
    ArrText(Tp));
  CheckStr('OutstandingItems.sub = priority order of due items', '[3,11]',
    ArrText(It));
  CheckStr('Outstanding.sub = items ++ topics', '[3,11,12,2,4,14]', ArrText(All));
  CheckInt('Outstanding day updated to today', TodayIdx, IniDay(C));
  CheckInt('priority order preserved for slot12 (first)', 0, IndexOfSlot(Tp, 12));
  CheckInt('priority order preserved for slot2 (second)', 1, IndexOfSlot(Tp, 2));
  CheckInt('missing-from-priority slot14 appended last', 3, IndexOfSlot(Tp, 14));
  Check('Done topic 7 not in topics file', 'False',
    BoolToStr(HasSlot(Tp, 7), True), not HasSlot(Tp, 7));
  Check('pending item 13 not in items file', 'False',
    BoolToStr(HasSlot(It, 13), True), not HasSlot(It, 13));
  Check('dead slot 10 not in file', 'False', BoolToStr(HasSlot(All, 10), True),
    not HasSlot(All, 10));
end;

{ ------------------------------------------------------------- §3 BuildToday }

procedure TestBuildToday;
const
  DUE: array[0..5] of Integer = (2, 3, 4, 11, 12, 14);
  NOTDUE: array[0..6] of Integer = (1, 5, 6, 7, 8, 9, 10);
var
  Tp, It: TIntArray;
  I: Integer;
  Ok: Boolean;
  Name: string;
begin
  Note('=== §3 BuildTodayQueue completeness ===');
  Ok := smworkload.BuildTodayQueue(C, Tp, It);
  Check('BuildTodayQueue returns True', 'True', BoolToStr(Ok, True), Ok);
  Note('BUILD|topics=' + ArrText(Tp) + '|items=' + ArrText(It));

  for I := 0 to High(DUE) do
  begin
    Name := Format('due slot %d appears in the today queue', [DUE[I]]);
    Check(Name, 'True', BoolToStr(HasSlot(Tp, DUE[I]) or HasSlot(It, DUE[I]),
      True), HasSlot(Tp, DUE[I]) or HasSlot(It, DUE[I]));
  end;
  for I := 0 to High(NOTDUE) do
  begin
    Name := Format('non-due slot %d is absent from the today queue', [NOTDUE[I]]);
    Check(Name, 'False', BoolToStr(HasSlot(Tp, NOTDUE[I]) or
      HasSlot(It, NOTDUE[I]), True),
      not (HasSlot(Tp, NOTDUE[I]) or HasSlot(It, NOTDUE[I])));
  end;
  CheckStr('BuildTodayQueue topics = rebuilt topics', '[12,2,4,14]', ArrText(Tp));
  CheckStr('BuildTodayQueue items = rebuilt items', '[3,11]', ArrText(It));
end;

{ --------------------------------------------------------------- §4 stale cache }

procedure TestStaleCache;
var
  Tp, It: TIntArray;
  Rebuilt: Boolean;
  Msg: string;
  Ok: Boolean;
begin
  Note('=== §4 stale cache is rebuilt ===');

  { 4a: wrong content, same Outstanding day }
  WriteInts(P(INFO + PathDelim + 'OutstandingItems.sub'), [999]);
  WriteInts(P(INFO + PathDelim + 'OutstandingTopics.sub'), [999]);
  WriteInts(P(INFO + PathDelim + 'Outstanding.sub'), [999]);
  IniSetDay(C, TodayIdx);
  Ok := smoutstanding.EnsureOutstanding(C, TodayIdx, Tp, It, Rebuilt, Msg);
  Check('EnsureOutstanding accepts stale content', 'True', BoolToStr(Ok, True), Ok);
  Check('wrong cache content triggers a rebuild', 'True',
    BoolToStr(Rebuilt, True), Rebuilt);
  Note('STALE_CONTENT|' + Msg);
  CheckStr('rebuild replaced topics', '[12,2,4,14]', ArrText(Tp));
  CheckStr('rebuild replaced items', '[3,11]', ArrText(It));

  { 4b: Done element injected into the cache - must disappear }
  WriteInts(P(INFO + PathDelim + 'OutstandingTopics.sub'), [7, 12, 2, 4, 14]);
  WriteInts(P(INFO + PathDelim + 'OutstandingItems.sub'), [3, 11]);
  IniSetDay(C, TodayIdx);
  Ok := smworkload.BuildTodayQueue(C, Tp, It);
  Check('BuildTodayQueue returns True with a Done element in the cache', 'True',
    BoolToStr(Ok, True), Ok);
  Check('Done topic 7 removed by the lazy rebuild', 'False',
    BoolToStr(HasSlot(Tp, 7), True), not HasSlot(Tp, 7));
  CheckStr('topics after removing Done', '[12,2,4,14]', ArrText(Tp));

  { 4c: cache files missing entirely }
  DeleteFile(P(INFO + PathDelim + 'OutstandingTopics.sub'));
  DeleteFile(P(INFO + PathDelim + 'OutstandingItems.sub'));
  DeleteFile(P(INFO + PathDelim + 'Outstanding.sub'));
  IniSetDay(C, TodayIdx);
  Ok := smworkload.BuildTodayQueue(C, Tp, It);
  Check('BuildTodayQueue rebuilds after the files were deleted', 'True',
    BoolToStr(Ok, True), Ok);
  CheckStr('topics rebuilt after deletion', '[12,2,4,14]', ArrText(Tp));
  CheckStr('items rebuilt after deletion', '[3,11]', ArrText(It));

  { 4d: Outstanding day is yesterday but the content is already correct }
  IniSetDay(C, TodayIdx - 1);
  Ok := smoutstanding.EnsureOutstanding(C, TodayIdx, Tp, It, Rebuilt, Msg);
  Check('EnsureOutstanding accepts an old Outstanding day', 'True',
    BoolToStr(Ok, True), Ok);
  Check('yesterday''s Outstanding day forces a rebuild', 'True',
    BoolToStr(Rebuilt, True), Rebuilt);
  Note('STALE_DAY|' + Msg);
  CheckInt('Outstanding day repaired', TodayIdx, IniDay(C));

  { 4e: Items/Topics are correct but the mixed Outstanding.sub is stale }
  WriteInts(P(INFO + PathDelim + 'OutstandingItems.sub'), [3, 11]);
  WriteInts(P(INFO + PathDelim + 'OutstandingTopics.sub'), [12, 2, 4, 14]);
  WriteInts(P(INFO + PathDelim + 'Outstanding.sub'), [999]);
  IniSetDay(C, TodayIdx);
  Ok := smworkload.BuildTodayQueue(C, Tp, It);
  Check('BuildTodayQueue returns True with a stale Outstanding.sub', 'True',
    BoolToStr(Ok, True), Ok);
  CheckStr('stale Outstanding.sub rebuilt as items ++ topics', '[3,11,12,2,4,14]',
    ArrText(ReadInts(P(INFO + PathDelim + 'Outstanding.sub'))));
end;

{ --------------------------------------------------- §5 same-day record change }

procedure TestSameDayChange;
var
  Tp, It: TIntArray;
  Ok: Boolean;
  Rebuilt: Boolean;
  Msg: string;
  T, I2: Integer;
begin
  Note('=== §5 same-day element change (newly due) is noticed ===');
  { original fixture: slot5 last = Today-1, interval 5 -> future.
    move it to Today-6 so next = day(last)+5 = today -> due, cache untouched. }
  SetLastRep(5, Today - 6);
  Ok := smoutstanding.IsOutstandingToday(C, 5, TodayIdx, Msg);
  Check('patched slot5 is due', 'True', BoolToStr(Ok, True), Ok);

  Ok := smoutstanding.EnsureOutstanding(C, TodayIdx, Tp, It, Rebuilt, Msg);
  Check('EnsureOutstanding returns True', 'True', BoolToStr(Ok, True), Ok);
  Check('same-day element change triggers a rebuild', 'True',
    BoolToStr(Rebuilt, True), Rebuilt);
  Check('newly due slot5 appears in topics', 'True',
    BoolToStr(HasSlot(Tp, 5), True), HasSlot(Tp, 5));
  Note('SAME_DAY|' + Msg);

  Ok := smworkload.BuildTodayQueue(C, Tp, It);
  Check('BuildTodayQueue includes the newly due slot5', 'True',
    BoolToStr(HasSlot(Tp, 5), True), HasSlot(Tp, 5));

  { restore slot5 to future for the remaining tests }
  SetLastRep(5, Today - 1);
  Ok := smoutstanding.IsOutstandingToday(C, 5, TodayIdx, Msg);
  Check('restored slot5 is future again', 'False', BoolToStr(Ok, True), not Ok);
  Ok := smoutstanding.RebuildOutstanding(C, T, I2, Msg);
  Check('full rebuild after restoring the fixture', 'True',
    BoolToStr(Ok, True), Ok);
end;

{ ------------------------------------------------------------- §6 slot subset }

procedure TestSlotSubset;
var
  T, I2: Integer;
  Msg: string;
  Tp, It: TIntArray;
  Ok: Boolean;
begin
  Note('=== §6 RebuildOutstandingSlots ===');
  Ok := smoutstanding.RebuildOutstandingSlots(C, [12, 2], TodayIdx, T, I2, Msg);
  Check('RebuildOutstandingSlots returns True', 'True', BoolToStr(Ok, True), Ok);
  Tp := ReadInts(P(INFO + PathDelim + 'OutstandingTopics.sub'));
  It := ReadInts(P(INFO + PathDelim + 'OutstandingItems.sub'));
  CheckStr('subset rebuild topics [12,2]', '[12,2]', ArrText(Tp));
  CheckStr('subset rebuild items []', '[]', ArrText(It));
  CheckInt('subset rebuild topic count', 2, T);
  CheckInt('subset rebuild item count', 0, I2);
  Note('SUBSET|' + Msg);
  { restore the full cache }
  smoutstanding.RebuildOutstanding(C, T, I2, Msg);
end;

{ ------------------------------------------------------------------ §7 perf }

procedure TestPerf;
var
  PerfRoot: string;
  Ini: TIniFile;
  Recs: array of TRec;
  I, T, It, Idx: Integer;
  Msg: string;
  T0, Ms: Int64;
  C2: TSMCollection;
  Tp2, It2: TIntArray;
  fs: TFileStream;
begin
  Note('=== §7 10k element performance ===');
  PerfRoot := IncludeTrailingPathDelimiter(ExtractFileDir(ParamStr(0))) +
    'perf10k_coll';
  if DirectoryExists(PerfRoot) then
  begin
    DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + INFO + PathDelim +
      'ElementInfo.dat');
    DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + INFO + PathDelim +
      'priority.sub');
    DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + 'collection.ini');
    RemoveDir(IncludeTrailingPathDelimiter(PerfRoot) + INFO);
    RemoveDir(PerfRoot);
  end;
  EnsureDir(IncludeTrailingPathDelimiter(PerfRoot) + INFO);
  SetLength(Recs, 10000);
  for I := 0 to High(Recs) do
  begin
    if I mod 2 = 0 then
      Recs[I] := MakeRec(TYPE_TOPIC, 100 + I, 1, 1, 1, DayOnly(Now) - 5)
    else
      Recs[I] := MakeRec(TYPE_ITEM, 100 + I, 1, 1, 1, DayOnly(Now) - 5);
  end;
  Recs[0] := MakeRec(TYPE_TOPIC, 100, 1, 1, 1, DayOnly(Now) - 20);
  fs := TFileStream.Create(IncludeTrailingPathDelimiter(PerfRoot) + INFO +
    PathDelim + 'ElementInfo.dat', fmCreate);
  try
    for I := 0 to High(Recs) do
      fs.WriteBuffer(Recs[I], REC);
  finally
    fs.Free;
  end;
  fs := TFileStream.Create(IncludeTrailingPathDelimiter(PerfRoot) + INFO +
    PathDelim + 'priority.sub', fmCreate);
  try
    for I := 1 to 10000 do
      fs.WriteBuffer(I, SizeOf(Integer));
  finally
    fs.Free;
  end;
  Ini := TIniFile.Create(IncludeTrailingPathDelimiter(PerfRoot) + 'collection.ini');
  try
    Ini.WriteInteger('Learning', 'Outstanding day', 0);
  finally
    Ini.Free;
  end;
  C2 := TSMCollection.Create(PerfRoot);
  try
    Idx := smoutstanding.OutstandingDayIndex(C2);
    C2.Free;
    C2 := TSMCollection.Create(PerfRoot);
    T0 := GetTickCount64;
    if smoutstanding.RebuildOutstanding(C2, Idx, T, It, Msg) then
    begin
      Ms := GetTickCount64 - T0;
      Note(Format('PERF|elements=10000|rebuild_ms=%d|topics=%d|items=%d',
        [Ms, T, It]));
      CheckInt('10k rebuild topic count', 5000, T);
      CheckInt('10k rebuild item count', 5000, It);
      Check('10k rebuild completes under 3000 ms', '<=3000', IntToStr(Ms),
        Ms <= 3000);
      T0 := GetTickCount64;
      if smworkload.BuildTodayQueue(C2, Tp2, It2) then
      begin
        Ms := GetTickCount64 - T0;
        Note(Format('PERF|fresh_cache_build_ms=%d|topics=%d|items=%d',
          [Ms, Length(Tp2), Length(It2)]));
        CheckInt('fresh-cache BuildTodayQueue total count', 10000,
          Length(Tp2) + Length(It2));
        Check('fresh-cache BuildTodayQueue under 3000 ms', '<=3000',
          IntToStr(Ms), Ms <= 3000);
      end
      else
        Check('fresh-cache BuildTodayQueue works', 'True', 'False', False);
    end
    else
      Check('10k rebuild returns True', 'True', 'False', False);
  finally
    C2.Free;
  end;
  { clean up }
  DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + INFO + PathDelim +
    'ElementInfo.dat');
  DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + INFO + PathDelim +
    'priority.sub');
  DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + INFO + PathDelim +
    'Outstanding.sub');
  DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + INFO + PathDelim +
    'OutstandingItems.sub');
  DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + INFO + PathDelim +
    'OutstandingTopics.sub');
  DeleteFile(IncludeTrailingPathDelimiter(PerfRoot) + 'collection.ini');
  RemoveDir(IncludeTrailingPathDelimiter(PerfRoot) + INFO);
  RemoveDir(PerfRoot);
end;

{ --------------------------------------------------------------------- main }

begin
  Log := TStringList.Create;
  try
    if ParamStr(1) <> '' then
      Root := ExcludeTrailingPathDelimiter(ExpandFileName(ParamStr(1)))
    else
      Root := IncludeTrailingPathDelimiter(ExtractFileDir(ParamStr(0))) +
        'outstanding_test_coll';
    Note('ROOT|' + Root);
    BuildFixture;
    C := TSMCollection.Create(Root);
    try
      TestRules;
      TestRetiredMarker;
      TestRebuild;
      TestBuildToday;
      TestStaleCache;
      TestSameDayChange;
      TestSlotSubset;
      TestPerf;
    finally
      C.Free;
    end;
    Log.Add(Format('TOTAL|checks=%d|fails=%d', [Checks, Fails]));
    if Fails = 0 then
      Log.Add('RESULT: ALL PASS')
    else
      Log.Add('RESULT: FAILED');
  except
    on E: Exception do
    begin
      Log.Add('EXCEPTION|' + E.ClassName + '|' + E.Message);
      Log.Add(Format('TOTAL|checks=%d|fails=%d', [Checks, Fails + 1]));
      Log.Add('RESULT: FAILED');
    end;
  end;
  Log.SaveToFile(IncludeTrailingPathDelimiter(ExtractFileDir(ParamStr(0))) +
    'testoutstanding_out.txt');
  WriteLn(Log.Text);
  Log.Free;
  if Fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
