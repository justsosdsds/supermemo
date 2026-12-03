program testlearnpanel;
{ smelwindlearn（元素窗口学习面板）数据层测试：不建窗口，AForm 一律传 nil。

  编译/运行：
    tools\build_testlearnpanel.cmd
    tools\testlearnpanel.exe [集合路径]        默认 work\learnpanel\EXTEST

  覆盖：
    1. 面板快照（reps/interval/AF/last/next/S/R + priority.sub 位置与百分比）
    2. 评分：Great/Bad 的字段变化、只动 +16/+17 与 +28..+39、RepetitionHistory 追加
    3. 下次复习日期 = interval 改写（只动 +34..+39）
    4. Forgetting index 写入（只动 +48）
    5. Forget / Remember（调度清空 / 重新排队）
    6. Undo repetition（记录与历史都回滚）
    7. 优先级上移（priority.sub 真写盘，成员集合不变）
    8. 会话：建队列 / 评分前进 / 停止 / Drill 只过不写
}
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Interfaces, Classes, SysUtils, StrUtils, DateUtils, Forms,
  smcollection, smsched, smfsrs, smelwindlearn;

const
  SLOT_ITEM_A = 4;    { EXTEST: Item, reps=3 }
  SLOT_ITEM_B = 8;    { EXTEST: Item, reps=1 }
  SLOT_ITEM_C = 11;   { EXTEST: Item, reps=3 }
  SM_ELEM = 118;

var
  fails: Integer;
  checks: Integer;
  Report: TStringList;

procedure Check(const AName, ADetail: string; ACond: Boolean);
begin
  Inc(checks);
  if ACond then
    Report.Add(Format('[PASS] %-52s %s', [AName, ADetail]))
  else
  begin
    Inc(fails);
    Report.Add(Format('[FAIL] %-52s %s', [AName, ADetail]));
  end;
end;

function ReadAll(const AName: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(AName) then
    Exit;
  fs := TFileStream.Create(AName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

function InfoPath(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim;
end;

function RecOf(const AData: TBytes; ASlot: Integer): TBytes;
begin
  SetLength(Result, SM_ELEM);
  FillChar(Result[0], SM_ELEM, 0);
  if (ASlot >= 1) and (ASlot * SM_ELEM <= Length(AData)) then
    Move(AData[(ASlot - 1) * SM_ELEM], Result[0], SM_ELEM);
end;

{ 两条 118 字节记录里不同的偏移（记录内 0-based，逗号分隔） }
function DiffOffsets(const A, B: TBytes; out ACount: Integer): string;
var
  i: Integer;
begin
  Result := '';
  ACount := 0;
  for i := 0 to SM_ELEM - 1 do
    if A[i] <> B[i] then
    begin
      Inc(ACount);
      if Result <> '' then
        Result := Result + ',';
      Result := Result + IntToStr(i);
    end;
end;

{ 逗号分隔的偏移表必须全部落在 allowed 里 }
function OnlyInSet(const AList, AAllowed: string): Boolean;
var
  items: TStringArray;
  i: Integer;
begin
  Result := True;
  if AList = '' then
    Exit;
  items := SplitString(AList, ',');
  for i := 0 to High(items) do
    if items[i] <> '' then
      if Pos(',' + items[i] + ',', ',' + AAllowed + ',') = 0 then
        Exit(False);
end;

function HistCount(const ARoot: string): Integer;
var
  b: TBytes;
begin
  b := ReadAll(InfoPath(ARoot) + 'RepetitionHistory.dat');
  Result := Length(b) div SM_HISTORY_SIZE;
end;

{ priority.sub：int32 小端数组，index 0 = 队首 }
function QueueOf(const ARoot: string): string;
var
  b: TBytes;
  i, n, v: Integer;
begin
  Result := '';
  b := ReadAll(InfoPath(ARoot) + 'priority.sub');
  n := Length(b) div 4;
  for i := 0 to n - 1 do
  begin
    Move(b[i * 4], v, 4);
    if Result <> '' then
      Result := Result + ',';
    Result := Result + IntToStr(v);
  end;
  if Result = '' then
    Result := '(empty)';
end;

var
  root, msg, diff: string;
  C: TSMCollection;
  data, before, after, r1, r2: TBytes;
  st: TLearnPanelState;
  res: TLearnGradeResult;
  npos, first, nslot, nDiff: Integer;
  histBefore, histAfter: Integer;
  onlySlot, onlyGrade: Integer;

begin
  Report := TStringList.Create;
  fails := 0;
  checks := 0;
  root := ParamStr(1);
  if root = '' then
    root := 'work\learnpanel\EXTEST';
  root := ExcludeTrailingPathDelimiter(ExpandFileName(root));

  { 单次评分模式（验收用）： testlearnpanel.exe <集合> <槽位> <SM 评分 1..5>
    只做一次 LearnGrade，然后把结果打出来 —— 用来给「原版启动时看到的那个元素」
    写一条记录，好让原版显示我们写进去的值。 }
  onlySlot := StrToIntDef(ParamStr(2), 0);
  onlyGrade := StrToIntDef(ParamStr(3), 0);
  if (onlySlot >= 1) and (onlyGrade >= 1) then
  begin
    C := TSMCollection.Create(root);
    try
      data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
      before := RecOf(data, onlySlot);
      FillChar(res, SizeOf(res), 0);
      if LearnGrade(nil, C, onlySlot, onlyGrade, res) then
        Report.Add(Format('grade slot=%d SM=%d: reps %d->%d interval %.4g->%.4g ' +
          'AF %.6g->%.6g next=%d', [onlySlot, onlyGrade, res.OldInfo.Reps,
          res.NewInfo.Reps, res.OldInfo.Interval, res.NewInfo.Interval,
          res.OldInfo.AF, res.NewInfo.AF, res.NextSlot]))
      else
        Report.Add('grade FAILED: ' + res.Error);
      data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
      after := RecOf(data, onlySlot);
      Report.Add('  ' + res.Description);
      Report.Add('  changed offsets: ' + DiffOffsets(before, after, nDiff));
      LearnStateOf(C, onlySlot, st);
      Report.Add(Format('  panel would show: pos=%d/%d pct=%.1f%% int=%.4g next=%s ' +
        'S=%.4g R=%.1f%%', [st.PriorityPosition, st.PriorityTotal, st.PriorityPercent,
        st.Interval, FormatDateTime('yyyy-mm-dd', st.NextReview), st.Stability,
        st.Retrievability * 100.0]));
    finally
      C.Free;
    end;
    WriteLn(Report.Text);
    Report.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testlearnpanel_out.txt');
    Halt(0);
  end;

  Report.Add('=== collection ===');
  Report.Add('root = ' + root);
  C := TSMCollection.Create(root);
  try
    if not C.Load then
      Report.Add('note: C.Load returned False (alg17 matrices missing?)');

    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    Report.Add(Format('ElementInfo.dat = %d bytes = %d records', [Length(data),
      Length(data) div SM_ELEM]));
    Check('collection has 13 records', IntToStr(Length(data) div SM_ELEM),
      Length(data) div SM_ELEM = 13);

    { ---------------- 1. 面板快照 ---------------- }
    Report.Add('');
    Report.Add('=== 1. panel snapshot ===');
    FillChar(st, SizeOf(st), 0);
    Check('LearnStateOf(item A)', 'slot ' + IntToStr(SLOT_ITEM_A),
      LearnStateOf(C, SLOT_ITEM_A, st));
    Report.Add(Format('  slot=%d reps=%d interval=%.4g AF=%.4g', [SLOT_ITEM_A, st.Reps,
      st.Interval, st.AF]));
    Report.Add('  last review = ' + FormatDateTime('yyyy-mm-dd', st.LastReview));
    Report.Add('  next review = ' + FormatDateTime('yyyy-mm-dd', st.NextReview));
    Report.Add(Format('  priority position=%d / %d  percent=%.2f%%', [st.PriorityPosition,
      st.PriorityTotal, st.PriorityPercent]));
    Report.Add(Format('  stability S=%.4g  retrievability R=%.1f%%', [st.Stability,
      st.Retrievability * 100.0]));
    Check('priority position of slot 4 = 9', IntToStr(st.PriorityPosition),
      st.PriorityPosition = 9);
    Check('priority total = 11', IntToStr(st.PriorityTotal), st.PriorityTotal = 11);
    Check('priority percent at pos 9/11 = 80', FormatFloat('0.0', st.PriorityPercent),
      Abs(st.PriorityPercent - 80.0) < 0.001);
    Check('S > 0 for a scheduled item', FormatFloat('0.000', st.Stability),
      st.Stability > 0);
    Check('R in 0..1', FormatFloat('0.000', st.Retrievability),
      (st.Retrievability >= 0) and (st.Retrievability <= 1.0));

    { ---------------- 2. 评分 Great ---------------- }
    Report.Add('');
    Report.Add('=== 2. grade Great(5) on slot ' + IntToStr(SLOT_ITEM_A) + ' ===');
    before := RecOf(data, SLOT_ITEM_A);
    histBefore := HistCount(root);
    FillChar(res, SizeOf(res), 0);
    Check('LearnGrade(Great) returned True', '',
      LearnGrade(nil, C, SLOT_ITEM_A, LRN_BRIGHT, res));
    Check('grade wrote to disk', BoolToStr(res.Wrote, 'yes', 'no'), res.Wrote);
    Report.Add('  ' + res.Description);
    Report.Add(Format('  reps %d->%d  interval %.4g->%.4g  AF %.6g->%.6g',
      [res.OldInfo.Reps, res.NewInfo.Reps, res.OldInfo.Interval, res.NewInfo.Interval,
       res.OldInfo.AF, res.NewInfo.AF]));
    Check('reps increased by 1', Format('%d->%d', [res.OldInfo.Reps, res.NewInfo.Reps]),
      res.NewInfo.Reps = res.OldInfo.Reps + 1);
    Check('interval is at least 1 day', FormatFloat('0.####', res.NewInfo.Interval),
      res.NewInfo.Interval >= 1.0);

    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    after := RecOf(data, SLOT_ITEM_A);
    diff := DiffOffsets(before, after, nDiff);
    Report.Add('  changed offsets inside the record: ' + diff);
    { reps 在 +12（第七轮更正）；评分同时改 +12/+13、+16/+17、+28..+39
      2026-12-03：白名单补 +40..+43。
      +40 是「最后一条 RepetitionHistory 记录的 1-based 行号」，
      评分落盘时会正确更新它（2026-12-02 的修复）；
      旧白名单没列它，这条断言从那时起就一直红着。 }
    Check('only +12,+13,+16,+17,+28..+43 changed', diff,
      OnlyInSet(diff, '12,13,16,17,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43'));
    Check('record +12 (reps) holds the new value',
      IntToStr(ReadSchedInfo(after).Reps),
      ReadSchedInfo(after).Reps = res.NewInfo.Reps);
    histAfter := HistCount(root);
    Check('RepetitionHistory.dat grew by one record',
      Format('%d->%d', [histBefore, histAfter]), histAfter = histBefore + 1);

    { ---------------- 3. 评分 Bad ---------------- }
    Report.Add('');
    Report.Add('=== 3. grade Bad(1) on slot ' + IntToStr(SLOT_ITEM_B) + ' ===');
    FillChar(res, SizeOf(res), 0);
    Check('LearnGrade(Bad) returned True', '',
      LearnGrade(nil, C, SLOT_ITEM_B, LRN_BAD, res));
    Report.Add(Format('  reps %d->%d  interval %.4g->%.4g  AF %.6g->%.6g',
      [res.OldInfo.Reps, res.NewInfo.Reps, res.OldInfo.Interval, res.NewInfo.Interval,
       res.OldInfo.AF, res.NewInfo.AF]));
    Check('Bad schedules at least 1 day', FormatFloat('0.####', res.NewInfo.Interval),
      res.NewInfo.Interval >= 1.0);

    { ---------------- 4. 下次复习日期 = interval ---------------- }
    Report.Add('');
    Report.Add('=== 4. next repetition date (interval) ===');
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    before := RecOf(data, SLOT_ITEM_A);
    Check('LearnSetInterval(7)', '', LearnSetInterval(C, SLOT_ITEM_A, 7, msg));
    Report.Add('  ' + msg);
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    after := RecOf(data, SLOT_ITEM_A);
    diff := DiffOffsets(before, after, nDiff);
    { 改 interval 当然要写 +16/+17，顺带写 +34..+39 的倍率 }
    Check('only +16,+17 and +34..+39 changed', diff,
      OnlyInSet(diff, '16,17,34,35,36,37,38,39'));
    Check('interval is now 7 days',
      FormatFloat('0.####', ReadSchedInfo(after).Interval),
      Abs(ReadSchedInfo(after).Interval - 7.0) < 0.001);
    LearnStateOf(C, SLOT_ITEM_A, st);
    Report.Add('  next review now = ' + FormatDateTime('yyyy-mm-dd', st.NextReview));
    Check('next review moved 7 days after the last review',
      FormatDateTime('yyyy-mm-dd', st.NextReview),
      Abs((st.NextReview - st.LastReview) - 7.0) < 0.01);

    { ---------------- 5. Forgetting index ---------------- }
    Report.Add('');
    Report.Add('=== 5. forgetting index (+48) ===');
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    before := RecOf(data, SLOT_ITEM_A);
    Check('LearnSetForgettingIndex(15)', '',
      LearnSetForgettingIndex(C, SLOT_ITEM_A, 15, msg));
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    after := RecOf(data, SLOT_ITEM_A);
    diff := DiffOffsets(before, after, nDiff);
    Check('only +48 changed', diff, OnlyInSet(diff, '48'));
    Check('FI reads back as 15', IntToStr(ReadSchedInfo(after).ForgettingIndex),
      ReadSchedInfo(after).ForgettingIndex = 15);

    { ---------------- 6. Forget / Remember ---------------- }
    Report.Add('');
    Report.Add('=== 6. Forget / Remember ===');
    nslot := 0;
    Check('LearnAction(forget)', '',
      LearnAction(nil, C, SLOT_ITEM_A, LRN_ACT_FORGET, nslot));
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    after := RecOf(data, SLOT_ITEM_A);
    Check('reps = 0 after Forget', IntToStr(ReadSchedInfo(after).Reps),
      ReadSchedInfo(after).Reps = 0);
    Check('interval = 0 after Forget',
      FormatFloat('0.####', ReadSchedInfo(after).Interval),
      ReadSchedInfo(after).Interval = 0);
    Check('LearnAction(remember)', '',
      LearnAction(nil, C, SLOT_ITEM_A, LRN_ACT_REMEMBER, nslot));
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    after := RecOf(data, SLOT_ITEM_A);
    Check('reps = 1 after Remember', IntToStr(ReadSchedInfo(after).Reps),
      ReadSchedInfo(after).Reps = 1);
    Check('interval = 1 day after Remember',
      FormatFloat('0.####', ReadSchedInfo(after).Interval),
      Abs(ReadSchedInfo(after).Interval - 1.0) < 0.001);

    { ---------------- 7. Undo repetition ---------------- }
    Report.Add('');
    Report.Add('=== 7. undo repetition ===');
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    before := RecOf(data, SLOT_ITEM_C);
    histBefore := HistCount(root);
    FillChar(res, SizeOf(res), 0);
    LearnGrade(nil, C, SLOT_ITEM_C, LRN_BRIGHT, res);
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    r1 := RecOf(data, SLOT_ITEM_C);
    Check('grade changed the record', '', not CompareMem(@before[0], @r1[0], SM_ELEM));
    Check('LearnAction(undo-rep)', '',
      LearnAction(nil, C, SLOT_ITEM_C, LRN_ACT_UNDO_REP, nslot));
    data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
    r2 := RecOf(data, SLOT_ITEM_C);
    Check('record restored byte for byte', '', CompareMem(@before[0], @r2[0], SM_ELEM));
    histAfter := HistCount(root);
    Check('history length restored', Format('%d->%d', [histBefore, histAfter]),
      histAfter = histBefore);

    { ---------------- 8. 优先级 ---------------- }
    Report.Add('');
    Report.Add('=== 8. priority queue ===');
    Report.Add('  priority.sub before: ' + QueueOf(root));
    Check('LearnPriorityStep(-1)', '', LearnPriorityStep(C, SLOT_ITEM_A, -1, npos, msg));
    Report.Add('  ' + msg);
    Report.Add('  priority.sub after : ' + QueueOf(root));
    Check('new position = 8', IntToStr(npos), npos = 8);
    Check('queue still has 11 members', QueueOf(root),
      Length(SplitString(QueueOf(root), ',')) = 11);
    { QueueMove 是「取出再插入」：4 从位置 9 插到 8，于是 3 被往后挤一位 }
    Check('element 4 sits at position 8 now (remove + insert)', QueueOf(root),
      QueueOf(root) = '8,9,10,11,7,6,5,4,3,2,1');

    { ---------------- 9. 会话 ---------------- }
    Report.Add('');
    Report.Add('=== 9. learning session ===');
    Check('session not active at start', '', not LearnSessionActive);
    first := 0;
    Check('LearnSessionStart', '', LearnSessionStart(nil, C, SLOT_ITEM_A, False, first));
    Report.Add('  ' + LearnSessionSummary);
    Report.Add('  first slot = ' + IntToStr(first));
    Check('session active', '', LearnSessionActive);
    Check('queue is not empty', IntToStr(LearnSessionQueueLen), LearnSessionQueueLen > 0);
    Check('first slot is a live slot', IntToStr(first), first >= 1);
    FillChar(res, SizeOf(res), 0);
    Check('grade inside session', '', LearnGrade(nil, C, first, LRN_GOOD, res));
    Report.Add(Format('  next slot after grade = %d', [res.NextSlot]));
    Check('grade advanced the queue', IntToStr(res.NextSlot),
      (res.NextSlot = 0) or (res.NextSlot <> first));
    Check('reviewed counter = 1', IntToStr(LearnSessionReviewed),
      LearnSessionReviewed = 1);
    Check('LearnSessionStop', '', LearnSessionStop(nil));
    Check('session inactive after stop', '', not LearnSessionActive);

    { ---------------- 10. Drill ---------------- }
    Report.Add('');
    Report.Add('=== 10. drill session (no write) ===');
    { 先让 slot 8 重新到期：Forget 把 reps/interval 清 0，于是它今天就算到期 }
    nslot := 0;
    Check('prepare: Forget(slot 8) makes it due', '',
      LearnAction(nil, C, SLOT_ITEM_B, LRN_ACT_FORGET, nslot));
    first := 0;
    Check('LearnSessionStart(drill)', '',
      LearnSessionStart(nil, C, SLOT_ITEM_B, True, first));
    Check('drill mode on', '', LearnSessionDrill);
    if first >= 1 then
    begin
      data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
      before := RecOf(data, first);
      FillChar(res, SizeOf(res), 0);
      Check('grade in drill', '', LearnGrade(nil, C, first, LRN_BRIGHT, res));
      Check('drill did not write', BoolToStr(res.Wrote, 'yes', 'no'), not res.Wrote);
      data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
      after := RecOf(data, first);
      Check('record unchanged in drill', '', CompareMem(@before[0], @after[0], SM_ELEM));
    end;
    LearnSessionStop(nil);

    Report.Add('');
    Report.Add(Format('%d checks, %d failed', [checks, fails]));
    if fails = 0 then
      Report.Add('RESULT: all checks passed')
    else
      Report.Add('RESULT: FAILED');
  finally
    C.Free;
  end;

  WriteLn(Report.Text);
  Report.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testlearnpanel_out.txt');
  Report.Free;
  if fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
