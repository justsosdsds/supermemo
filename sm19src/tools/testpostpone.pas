program testpostpone;
{$mode objfpc}{$H+}

{ 推迟（uPostponeDlg）与优先级分散（uSpreadPrioritiesDlg）的端到端自测。
  任务书 §验证 2 的落地：公式、夹取、只改 +16/+34、Spread 只改 priority.sub。

  ── 用法（从 sm19src 目录跑；自己准备副本，绝不碰 C:\supermemo\systems）─
    testpostpone.exe --src=<原始副本> --dst=<工作副本>
                     [--ini=<postpone.ini>] [--log=<文件>]

    --src  只读的原始副本（例如 robocopy 自 C:\supermemo\systems\EXTEST）
    --dst  工作副本；每次运行前清空并从 --src 重新拷一份（保证可重复）
    --ini  可选：原版那份 569 字节的 postpone.ini，复制成 <dst>\postpone.ini

  ── 验证项 ─────────────────────────────────────────────────────────────
    1. ParseDelayFactor：倍率写法（1.2）与百分数写法（20% / 20）
    2. PostponeDecision：interval×(1+delay%)、min/max 夹取、skip 条件
    3. 真实副本上跑 TPostponeDlg.ApplyPostpone：
       * slot 2 interval 1 -> 6、slot 3 interval 6 -> 10
         —— 就是原版在副本上逐字节实测的那两条（报告 §4.5）
       * 整棵目录树逐文件哈希对比：只有 info\ElementInfo.dat 变了
       * ElementInfo.dat 逐字节 diff：只有被推迟记录的 +16..+17 和 +34..+39
       * priority.sub / RepetitionHistory.dat 逐字节不变
    4. SpreadToInterval + TSpreadPrioritiesDlg.ApplySpread：
       * priority.sub 真的重排，且仍是活元素集合的一个排列
       * ElementInfo.dat 逐字节不变（原版 Priority 轴不碰元素记录）
       * 成员落在 Round(pct/100*(n-1))+1 这些位置上

  退出码：0 = 全部通过，1 = 有失败，2 = 用法错误。
}

uses
  Interfaces, Forms, Classes, SysUtils,
  smsettings, smcollection, smsched, smnumcodec, smpriority,
  uElParamDlg, uPostponeDlg, uSpreadPrioritiesDlg;

const
  RECSIZE = SM_ELEMENT_SIZE;   { 118 }

var
  LogFile: TStringList;
  Failures: Integer = 0;

procedure L(const S: string);
begin
  LogFile.Add(S);
end;

procedure Head(const S: string);
begin
  LogFile.Add('');
  LogFile.Add('=== ' + S + ' ===');
end;

procedure Check(const Name: string; Ok: Boolean; const Detail: string);
begin
  if Ok then
    LogFile.Add(Format('  [PASS] %-58s %s', [Name, Detail]))
  else
  begin
    Inc(Failures);
    LogFile.Add(Format('  [FAIL] %-58s %s', [Name, Detail]));
  end;
end;

function Opt(const AName, ADefault: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

{ ────────────────────────────── 字节小工具 ────────────────────────────── }

function FnvHash(const B: TBytes): LongWord;
var
  i: Integer;
begin
  Result := 2166136261;
  for i := 0 to High(B) do
  begin
    Result := Result xor B[i];
    Result := Result * 16777619;
  end;
end;

function SameBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
    ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

function SameIds(const A, B: TIntArray): Boolean;
var
  i: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then
    Exit;
  for i := 0 to High(A) do
    if A[i] <> B[i] then
      Exit(False);
end;

function BytesText(const B: TBytes; From, ATo: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := From to ATo do
  begin
    if i > From then
      Result := Result + ' ';
    Result := Result + IntToHex(B[i], 2);
  end;
end;

function WordAt(const D: TBytes; Off: Integer): Integer;
begin
  Result := Integer(Word(D[Off]) or (Word(D[Off + 1]) shl 8));
end;

procedure SetWordAt(var D: TBytes; Off, Value: Integer);
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

function IntervalOf(const Data: TBytes; Slot: Integer): Integer;
begin
  Result := WordAt(Data, (Slot - 1) * RECSIZE + 16);
end;

function RatioOf(const Data: TBytes; Slot: Integer): Double;
begin
  Result := DecodeAF(BytesOf(Data, (Slot - 1) * RECSIZE + 34, SM_NUM_SIZE));
end;

function QueueStr(const Ids: TIntArray): string;
var
  i: Integer;
begin
  Result := '[';
  for i := 0 to High(Ids) do
  begin
    if i > 0 then
      Result := Result + ', ';
    Result := Result + IntToStr(Ids[i]);
  end;
  Result := Result + ']';
end;

function ReadData(const ARoot, ARelName: string): TBytes;
begin
  if not ReadWholeFile(IncludeTrailingPathDelimiter(ARoot) + ARelName, Result) then
    SetLength(Result, 0);
end;

function ReadIds(const ARoot: string): TIntArray;
begin
  if not ReadQueue(ARoot, Result) then
    SetLength(Result, 0);
end;

{ FPC 的 SysUtils 里没有 CopyFile（那是 LazUtils/FileUtil 的），这里自己写一份 }
function CopyOneFile(const ASrc, ADst: string): Boolean;
var
  fsIn, fsOut: TFileStream;
begin
  Result := False;
  try
    fsIn := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
    try
      fsOut := TFileStream.Create(ADst, fmCreate);
      try
        fsOut.CopyFrom(fsIn, 0);
      finally
        fsOut.Free;
      end;
    finally
      fsIn.Free;
    end;
    Result := True;
  except
    Result := False;
  end;
end;

function PermutationOf(const A, B: TIntArray): Boolean;
var
  i: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then
    Exit;
  for i := 0 to High(A) do
    if QueuePositionOf(B, A[i]) = 0 then
      Exit(False);
  for i := 0 to High(B) do
    if QueuePositionOf(A, B[i]) = 0 then
      Exit(False);
end;

{ ─────────────────────────── 目录树快照（哈希） ──────────────────────── }

function FileHashOf(const APath: string): string;
var
  b: TBytes;
begin
  if ReadWholeFile(APath, b) then
    Result := Format('%8.8x/%d', [FnvHash(b), Length(b)])
  else
    Result := 'unreadable';
end;

procedure AddTree(const ARoot, ARel: string; A: TStringList);
var
  sr: TSearchRec;
  dir, rel, full: string;
begin
  dir := IncludeTrailingPathDelimiter(ARoot);
  if ARel <> '' then
    dir := dir + ARel;
  dir := IncludeTrailingPathDelimiter(dir);
  if FindFirst(dir + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      rel := sr.Name;
      if ARel <> '' then
        rel := ARel + PathDelim + sr.Name;
      full := dir + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        AddTree(ARoot, rel, A)
      else
        A.Add(rel + #9 + FileHashOf(full));
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function SnapshotTree(const ARoot: string): TStringList;
begin
  Result := TStringList.Create;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;
  AddTree(ARoot, '', Result);
end;

function LineName(const Line: string): string;
var
  p: Integer;
begin
  p := Pos(#9, Line);
  if p > 0 then
    Result := Copy(Line, 1, p - 1)
  else
    Result := Line;
end;

function FindByName(const List: TStringList; const AName: string): Integer;
var
  i: Integer;
begin
  for i := 0 to List.Count - 1 do
    if LineName(List[i]) = AName then
      Exit(i);
  Result := -1;
end;

function SnapshotDiff(const A, B: TStringList): string;
var
  i, j: Integer;
  changed, added, removed: TStringList;

  function Joined(const AL: TStringList): string;
  begin
    Result := StringReplace(Trim(AL.Text), LineEnding, ', ', [rfReplaceAll]);
  end;

begin
  changed := TStringList.Create;
  added := TStringList.Create;
  removed := TStringList.Create;
  try
    for i := 0 to A.Count - 1 do
    begin
      j := FindByName(B, LineName(A[i]));
      if j < 0 then
        removed.Add(LineName(A[i]))
      else if A[i] <> B[j] then
        changed.Add(LineName(A[i]));
    end;
    for j := 0 to B.Count - 1 do
      if FindByName(A, LineName(B[j])) < 0 then
        added.Add(LineName(B[j]));
    Result := '';
    if changed.Count > 0 then
      Result := Result + 'changed [' + Joined(changed) + '] ';
    if removed.Count > 0 then
      Result := Result + 'removed [' + Joined(removed) + '] ';
    if added.Count > 0 then
      Result := Result + 'added [' + Joined(added) + '] ';
    Result := Trim(Result);
    if Result = '' then
      Result := '(no file changed)';
  finally
    changed.Free;
    added.Free;
    removed.Free;
  end;
end;

{ ─────────────────────────── 1. 延迟百分比解析 ────────────────────────── }

procedure TestParseDelayFactor;
var
  pct: Double;

  procedure Expect(const S: string; AWant: Double; AOk: Boolean);
  var
    got: Boolean;
  begin
    got := ParseDelayFactor(S, pct);
    if AOk then
      Check(Format('ParseDelayFactor("%s") -> %s%%',
        [S, FormatFloat('0.####', AWant)]),
        got and (Abs(pct - AWant) < 1e-9),
        Format('got %s (ok=%s)', [FormatFloat('0.####', pct),
        BoolToStr(got, True)]))
    else
      Check(Format('ParseDelayFactor("%s") rejected', [S]), not got,
        Format('got %s', [FormatFloat('0.####', pct)]));
  end;

begin
  Head('1. delay factor input (percent, not days)');
  L('  postpone.ini stores 20/50 (percent); the original edit box shows the ' +
    'multiplier 1.2/1.5 and the label next to it shows 20%/50%');
  Expect('1.2', 20, True);
  Expect('1.5', 50, True);
  Expect('1.01', 1, True);
  Expect('1', 0, True);
  Expect('20%', 20, True);
  Expect('50%', 50, True);
  Expect('20', 20, True);
  Expect('50', 50, True);
  Expect('0.5', 0.5, True);
  Expect('abc', 0, False);
  Expect('', 0, False);
  Check('DelayFactorToText(20) = 1.2', DelayFactorToText(20) = '1.2',
    DelayFactorToText(20));
  Check('DelayFactorToText(50) = 1.5', DelayFactorToText(50) = '1.5',
    DelayFactorToText(50));
  Check('DelayFactorToText(1) = 1.01', DelayFactorToText(1) = '1.01',
    DelayFactorToText(1));
end;

{ ──────────────────────── 2. 单个元素的判定规则 ──────────────────────── }

function MakeRec(AType: Byte; AInterval: Integer; AAF: Double; AFI: Integer): TBytes;
var
  six: TBytes;
begin
  SetLength(Result, RECSIZE);
  FillChar(Result[0], RECSIZE, 0);
  Result[0] := AType;
  Result[1] := 1;
  { +2 titleid：给个非 -1 的值，表示活元素 }
  Result[2] := 7;
  SetWordAt(Result, 12, 1);          { reps }
  SetWordAt(Result, 16, AInterval);  { interval }
  six := EncodeAF(AAF);
  Move(six[0], Result[28], SM_NUM_SIZE);
  SetWordAt(Result, 48, AFI and $FFFF);
  SetWordAt(Result, 50, (AFI shr 16) and $FFFF);
end;

procedure ExpectDecision(const AName: string; const ARec: TBytes;
  const ASettings: TSMPostponeSettings; AWantOk: Boolean; AWantNew: Double);
var
  ok: Boolean;
  oldIv, newIv: Double;
  why: string;
begin
  ok := PostponeDecision(ARec, ASettings, oldIv, newIv, why);
  if AWantOk then
    Check(AName, ok and (Abs(newIv - AWantNew) < 1e-6),
      Format('old %s -> new %s (want %s) %s',
      [FormatDays(oldIv), FormatDays(newIv), FormatDays(AWantNew), why]))
  else
    Check(AName, not ok, Format('skipped: %s', [why]));
end;

procedure TestDecision;
var
  S: TSMPostponeSettings;
begin
  Head('2. PostponeDecision: interval x (1+delay%), min/max clamp, skip rules');
  S := DefaultPostponeSettings;   { item 20%, topic 50%, item 1..50, topic 6..100 }
  L(Format('  settings: item delay %s%%, topic delay %s%%, ' +
    'item interval %s..%s d, topic interval %s..%s d',
    [FormatFloat('0.##', S.ItemDelay), FormatFloat('0.##', S.TopicDelay),
     FormatDays(S.ItemMinInterval), FormatDays(S.ItemMaxInterval),
     FormatDays(S.TopicMinInterval), FormatDays(S.TopicMaxInterval)]));

  { 原版实测的两条：1 -> 6（撞 topic 下限 6）、6 -> 10（6x1.7015=10.21 取整 10） }
  ExpectDecision('topic 1 d, AF 1.1905 -> 6 (min clamp; original 1 -> 6)',
    MakeRec(SM_TYPE_TOPIC, 1, 1.1905, 10), S, True, 6);
  ExpectDecision('topic 6 d, AF 1.6836 -> 10.2089 (original 6 -> 10)',
    MakeRec(SM_TYPE_TOPIC, 6, 1.6836, 10), S, True,
    6 * (1 + 50 * 1.6836 / 1.2 / 100));
  ExpectDecision('topic 4 d, AF 1.6442 -> 6.7403',
    MakeRec(SM_TYPE_TOPIC, 4, 1.6442, 10), S, True,
    4 * (1 + 50 * 1.6442 / 1.2 / 100));

  { item：delay 20%，FI 10 归一 => 20% }
  ExpectDecision('item 3 d, FI 10 -> 3.6 (x1.2)',
    MakeRec(SM_TYPE_ITEM, 3, 3.92, 10), S, True, 3.6);
  ExpectDecision('item 3 d, FI 8 -> 3.48 (delay scaled by FI/10)',
    MakeRec(SM_TYPE_ITEM, 3, 3.92, 8), S, True, 3.48);
  ExpectDecision('item 45 d -> 50 (max interval clamp)',
    MakeRec(SM_TYPE_ITEM, 45, 3.92, 10), S, True, 50);
  ExpectDecision('item 100 d, max interval 50 -> no delay (skipped)',
    MakeRec(SM_TYPE_ITEM, 100, 3.92, 10), S, False, 0);
  ExpectDecision('item 0 d -> 1 (min interval clamp)',
    MakeRec(SM_TYPE_ITEM, 0, 3.92, 10), S, True, 1);

  { skip 条件 }
  ExpectDecision('item interval 600 d > item skip interval 500 -> skipped',
    MakeRec(SM_TYPE_ITEM, 600, 3.92, 10), S, False, 0);
  ExpectDecision('topic interval 900 d > topic skip interval 800 -> skipped',
    MakeRec(SM_TYPE_TOPIC, 900, 1.5, 10), S, False, 0);
  ExpectDecision('item FI 3 < item skip FI 6 -> skipped',
    MakeRec(SM_TYPE_ITEM, 3, 3.92, 3), S, False, 0);
  ExpectDecision('topic AF 1.00 < topic skip AF 1.01 -> skipped',
    MakeRec(SM_TYPE_TOPIC, 4, 1.0, 10), S, False, 0);
  ExpectDecision('concept is not postponed',
    MakeRec(SM_TYPE_CONCEPT, 4, 1.2, 10), S, False, 0);

  S.SkipItems := True;
  ExpectDecision('Skip items=1 -> item skipped',
    MakeRec(SM_TYPE_ITEM, 3, 3.92, 10), S, False, 0);
  S := DefaultPostponeSettings;
  S.SkipTopics := True;
  ExpectDecision('Skip topics=1 -> topic skipped',
    MakeRec(SM_TYPE_TOPIC, 4, 1.5, 10), S, False, 0);
  S := DefaultPostponeSettings;
  S.TopicDelay := 0;
  ExpectDecision('topic delay 0% -> no delay (skipped)',
    MakeRec(SM_TYPE_TOPIC, 7, 1.5, 10), S, False, 0);
end;

{ ───────────────── 3. 真实副本：TPostponeDlg 只改 +16 / +34 ──────────── }

procedure DiffRecords(const A, B: TBytes; out ChangedSlots: string;
  out DiffCount: Integer; out OnlyAllowed: Boolean);
var
  i, slot, localOff: Integer;
  seen: array of Boolean;
  badList: string;
begin
  ChangedSlots := '';
  DiffCount := 0;
  OnlyAllowed := True;
  badList := '';
  if Length(A) <> Length(B) then
  begin
    OnlyAllowed := False;
    ChangedSlots := Format('length differs %d vs %d', [Length(A), Length(B)]);
    Exit;
  end;
  if Length(A) = 0 then
    Exit;
  SetLength(seen, Length(A) div RECSIZE + 2);
  for i := 0 to High(A) do
    if A[i] <> B[i] then
    begin
      Inc(DiffCount);
      slot := i div RECSIZE + 1;
      localOff := i mod RECSIZE;
      { 允许的只有 +16..+17（u16 interval）和 +34..+39（6 字节倍率） }
      if not ((localOff = 16) or (localOff = 17) or
              ((localOff >= 34) and (localOff <= 39))) then
      begin
        OnlyAllowed := False;
        badList := badList + Format(' slot%d+%d(%s->%s)',
          [slot, localOff, IntToHex(A[i], 2), IntToHex(B[i], 2)]);
      end;
      if (slot >= 0) and (slot < Length(seen)) then
        seen[slot] := True;
    end;
  for slot := 1 to High(seen) do
    if seen[slot] then
    begin
      if ChangedSlots <> '' then
        ChangedSlots := ChangedSlots + ', ';
      ChangedSlots := ChangedSlots + IntToStr(slot);
    end;
  if badList <> '' then
    ChangedSlots := ChangedSlots + '  OUTSIDE ALLOWED OFFSETS:' + badList;
end;

procedure TestPostponeDialog(const ARoot: string);
var
  treeBefore, treeAfter: TStringList;
  elemBefore, elemAfter, pqBefore, pqAfter, histBefore, histAfter: TBytes;
  ids: TIntArray;
  dlg: TPostponeDlg;
  log, changedSlots, snapDiff: string;
  diffCount: Integer;
  onlyAllowed: Boolean;
  ok: Boolean;
begin
  Head('3. TPostponeDlg on a real copy: formula, exact bytes, untouched files');
  treeBefore := SnapshotTree(ARoot);
  try
    elemBefore := ReadData(ARoot, 'info\ElementInfo.dat');
    pqBefore := ReadData(ARoot, 'info\priority.sub');
    histBefore := ReadData(ARoot, 'info\RepetitionHistory.dat');
    ids := ReadIds(ARoot);
    L('  priority.sub: ' + QueueStr(ids));
    L(Format('  ElementInfo.dat: %d bytes = %d records',
      [Length(elemBefore), Length(elemBefore) div RECSIZE]));
    L(Format('  interval before: slot2=%d slot3=%d slot4=%d slot8=%d',
      [IntervalOf(elemBefore, 2), IntervalOf(elemBefore, 3),
       IntervalOf(elemBefore, 4), IntervalOf(elemBefore, 8)]));

    { ── Simulate 必须一个字节都不写 ── }
    SetParamTarget(ARoot, 2);
    dlg := TPostponeDlg.Create(Application);
    try
      dlg.FormShow(dlg);   { 走真实的 OnShow：读元素 + 读 postpone.ini }
      Check('dialog shows the delay as the original multiplier (1.2)',
        dlg.ItemDelayEdit.Text = '1.2', dlg.ItemDelayEdit.Text);
      Check('topic delay multiplier is 1.5', dlg.TopicDelayEdit.Text = '1.5',
        dlg.TopicDelayEdit.Text);
      Check('the % label next to it shows 20%',
        dlg.ItemDelayPercent.Caption = '20%', dlg.ItemDelayPercent.Caption);
      Check('parameters came from postpone.ini (item max interval 50)',
        Abs(dlg.Settings.ItemMaxInterval - 50) < 1e-9,
        FormatDays(dlg.Settings.ItemMaxInterval));
      Check('Dilute=1 from postpone.ini -> include non-outstanding',
        dlg.DelayAllBox.Checked, BoolToStr(dlg.DelayAllBox.Checked, True));
      ok := dlg.SimulatePostpone(log);
      Check('SimulatePostpone returns True', ok, '');
      L('  simulate: ' + StringReplace(log, LineEnding, ' | ', [rfReplaceAll]));
      Check('simulate wrote nothing to ElementInfo.dat',
        SameBytes(elemBefore, ReadData(ARoot, 'info\ElementInfo.dat')), '');
      Check('simulate left priority.sub untouched',
        SameBytes(pqBefore, ReadData(ARoot, 'info\priority.sub')), '');

      { ── 真推迟（Scope 默认 All outstanding；Dilute=1 = 整条队列） ── }
      ok := dlg.ApplyPostpone(log);
      Check('ApplyPostpone returns True', ok, '');
      L('  apply: ' + StringReplace(log, LineEnding, ' | ', [rfReplaceAll]));
    finally
      dlg.Free;
    end;

    elemAfter := ReadData(ARoot, 'info\ElementInfo.dat');
    pqAfter := ReadData(ARoot, 'info\priority.sub');
    histAfter := ReadData(ARoot, 'info\RepetitionHistory.dat');

    { 原版逐字节实测的两条 }
    Check('slot 2 (topic): interval 1 -> 6   [original measured 1 -> 6]',
      IntervalOf(elemAfter, 2) = 6, IntToStr(IntervalOf(elemAfter, 2)));
    Check('slot 3 (topic): interval 6 -> 10  [original measured 6 -> 10]',
      IntervalOf(elemAfter, 3) = 10, IntToStr(IntervalOf(elemAfter, 3)));
    Check('slot 3 ratio = new/old = 10/6',
      Abs(RatioOf(elemAfter, 3) - 10 / 6) < 1e-6,
      FormatFloat('0.############', RatioOf(elemAfter, 3)));
    Check('slot 2 ratio = 6.0 (1 -> 6)',
      Abs(RatioOf(elemAfter, 2) - 6.0) < 1e-6,
      FormatFloat('0.############', RatioOf(elemAfter, 2)));
    Check('slot 2 raw +16..+17 = 06 00',
      BytesText(elemAfter, (2 - 1) * RECSIZE + 16,
        (2 - 1) * RECSIZE + 17) = '06 00',
      BytesText(elemAfter, (2 - 1) * RECSIZE + 16, (2 - 1) * RECSIZE + 17));
    Check('slot 2 raw +34..+39 = 83 00 00 00 00 40 (Real48 6.0)',
      BytesText(elemAfter, (2 - 1) * RECSIZE + 34,
        (2 - 1) * RECSIZE + 39) = '83 00 00 00 00 40',
      BytesText(elemAfter, (2 - 1) * RECSIZE + 34, (2 - 1) * RECSIZE + 39));
    Check('slot 4 (item 3 d, FI 10) -> 4 (3 x 1.2 rounded)',
      IntervalOf(elemAfter, 4) = 4, IntToStr(IntervalOf(elemAfter, 4)));
    Check('slot 5 (topic 1 d, AF 1.2) -> 6 (min clamp)',
      IntervalOf(elemAfter, 5) = 6, IntToStr(IntervalOf(elemAfter, 5)));
    Check('slot 8 (item 1 d) unchanged: rounding leaves 1 d',
      IntervalOf(elemAfter, 8) = 1, IntToStr(IntervalOf(elemAfter, 8)));
    Check('slot 1 (concept) not postponed', IntervalOf(elemAfter, 1) = 0,
      IntToStr(IntervalOf(elemAfter, 1)));

    { 逐字节 diff：只允许 +16..+17 与 +34..+39 }
    DiffRecords(elemBefore, elemAfter, changedSlots, diffCount, onlyAllowed);
    L(Format('  byte diff: %d byte(s) in record(s) %s',
      [diffCount, changedSlots]));
    Check('only +16..+17 and +34..+39 changed',
      onlyAllowed and (diffCount > 0), Format('%d byte(s) differ', [diffCount]));

    Check('priority.sub is byte-identical after postpone',
      SameBytes(pqBefore, pqAfter), Format('%d -> %d bytes',
      [Length(pqBefore), Length(pqAfter)]));
    Check('RepetitionHistory.dat is byte-identical after postpone',
      SameBytes(histBefore, histAfter), Format('%d bytes', [Length(histAfter)]));

    { 整个目录树：只有 ElementInfo.dat 变了 }
    treeAfter := SnapshotTree(ARoot);
    try
      snapDiff := SnapshotDiff(treeBefore, treeAfter);
      L('  files changed: ' + snapDiff);
      Check('only info\ElementInfo.dat changed in the whole tree',
        snapDiff = 'changed [info\ElementInfo.dat]', snapDiff);
    finally
      treeAfter.Free;
    end;
  finally
    treeBefore.Free;
  end;
end;

{ ────────────── 4. Spread：只重排 priority.sub，元素记录不动 ──────────── }

procedure TestSpread(const ARoot: string);
var
  C: TSMCollection;
  treeBefore, treeAfter: TStringList;
  ids, idsAfter, before, slots: TIntArray;
  elemBefore, elemAfter: TBytes;
  dlg: TSpreadPrioritiesDlg;
  msg, log, snapDiff: string;
  ok: Boolean;
  i, n, wantPos: Integer;
  wantPct, gotPct, tol: Double;
begin
  Head('4. Spread: only info\priority.sub is rewritten');
  C := TSMCollection.Create(ARoot);
  treeBefore := nil;
  try
    if not ReadQueue(ARoot, ids) then
    begin
      Check('priority.sub readable', False, '');
      Exit;
    end;
    n := Length(ids);
    L('  queue before: ' + QueueStr(ids));

    { ── 4a. 核心函数：把最后 3 个成员摊到 10%..60% ── }
    treeBefore := SnapshotTree(ARoot);
    elemBefore := ReadData(ARoot, 'info\ElementInfo.dat');
    SetLength(slots, 3);
    for i := 0 to 2 do
      slots[i] := ids[n - 3 + i];
    ok := SpreadToInterval(C, slots, 10, 60, msg);
    Check('SpreadToInterval(10..60) returns True', ok,
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    L('  ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));

    idsAfter := ReadIds(ARoot);
    elemAfter := ReadData(ARoot, 'info\ElementInfo.dat');
    L('  queue after : ' + QueueStr(idsAfter));
    Check('queue is still a permutation of the live elements',
      PermutationOf(ids, idsAfter), Format('%d entries', [Length(idsAfter)]));
    Check('ElementInfo.dat is byte-identical after spread',
      SameBytes(elemBefore, elemAfter), Format('%d bytes', [Length(elemAfter)]));

    { 成员落在 Round(pct/100*(n-1))+1 上：pct = 10 / 35 / 60 }
    tol := 100.0 / (2 * (n - 1)) + 1e-9;
    for i := 0 to 2 do
    begin
      wantPct := 10 + (60 - 10) * i / 2;
      wantPos := QueuePositionOfPercent(wantPct, n);
      gotPct := QueuePercentOfPosition(QueuePositionOf(idsAfter, slots[i]), n);
      Check(Format('slot %d at target position %d (pct %.1f%%)',
        [slots[i], wantPos, wantPct]),
        QueuePositionOf(idsAfter, slots[i]) = wantPos,
        Format('position %d, pct %.3f', [QueuePositionOf(idsAfter, slots[i]), gotPct]));
      Check(Format('slot %d percent %.3f close to %.1f%%',
        [slots[i], gotPct, wantPct]), Abs(gotPct - wantPct) <= tol,
        Format('delta %.3f (tol %.3f)', [Abs(gotPct - wantPct), tol]));
    end;

    { ── 4b. 区间太窄：整条队列塞不进 10%..60% ── }
    before := idsAfter;
    ok := SpreadToInterval(C, before, 10, 60, msg);
    Check('a too narrow range for the whole queue is refused', not ok,
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    Check('the refused spread did not rewrite priority.sub',
      SameIds(before, ReadIds(ARoot)), '');

    { ── 4c. 对话框：SelectionSlots 子集 + Spread 模式 ── }
    ReadQueue(ARoot, before);
    elemBefore := ReadData(ARoot, 'info\ElementInfo.dat');
    treeBefore.Free;
    treeBefore := SnapshotTree(ARoot);
    dlg := TSpreadPrioritiesDlg.Create(Application);
    try
      dlg.FormShow(dlg);
      Check('dialog defaults to the original Spread mode with 3 items',
        (dlg.RadioGroup1.ItemIndex = 2) and (dlg.RadioGroup1.Items.Count = 3),
        Format('%d items, index %d',
        [dlg.RadioGroup1.Items.Count, dlg.RadioGroup1.ItemIndex]));
      SetLength(slots, 3);
      for i := 0 to 2 do
        slots[i] := before[i];          { 取原队列最前 3 个 }
      dlg.SelectionSlots := slots;
      dlg.MinPercentEdit.Text := '20';
      dlg.MaxPercentEdit.Text := '80';
      ok := dlg.ApplySpread(log);
      Check('dialog ApplySpread returns True', ok,
        StringReplace(log, LineEnding, ' | ', [rfReplaceAll]));
      L('  dialog: ' + StringReplace(log, LineEnding, ' | ', [rfReplaceAll]));
      idsAfter := ReadIds(ARoot);
      L('  queue after dialog: ' + QueueStr(idsAfter));
      Check('dialog really reordered priority.sub', not SameIds(before, idsAfter),
        QueueStr(idsAfter));
      Check('dialog kept the queue a permutation',
        PermutationOf(before, idsAfter), '');
      Check('dialog did not touch ElementInfo.dat',
        SameBytes(elemBefore, ReadData(ARoot, 'info\ElementInfo.dat')), '');
    finally
      dlg.Free;
    end;
    treeAfter := SnapshotTree(ARoot);
    try
      snapDiff := SnapshotDiff(treeBefore, treeAfter);
      L('  files changed: ' + snapDiff);
      Check('only info\priority.sub changed in the whole tree (dialog step)',
        snapDiff = 'changed [info\priority.sub]', snapDiff);
    finally
      treeAfter.Free;
    end;
  finally
    treeBefore.Free;
    C.Free;
  end;
end;

{ ─────────────────────────────── 驱动 ────────────────────────────────── }

function CopyTree(const ASrc, ADst: string): Boolean;
var
  sr: TSearchRec;
  target: string;
begin
  Result := False;
  if not DirectoryExists(ASrc) then
    Exit;
  if not DirectoryExists(ADst) then
    if not ForceDirectories(ADst) then
      Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ASrc) + '*', faAnyFile, sr) <> 0 then
    Exit(True);
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      target := IncludeTrailingPathDelimiter(ADst) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
      begin
        if not CopyTree(IncludeTrailingPathDelimiter(ASrc) + sr.Name, target) then
          Exit;
      end
      else if not CopyOneFile(IncludeTrailingPathDelimiter(ASrc) + sr.Name, target) then
        Exit;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  Result := True;
end;

procedure WipeDir(const ADir: string);
var
  sr: TSearchRec;
  target: string;
begin
  if not DirectoryExists(ADir) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      target := IncludeTrailingPathDelimiter(ADir) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        WipeDir(target)
      else
        DeleteFile(target);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(ADir);
end;

var
  src, dst, ini, logPath: string;
  ok: Boolean;
begin
  LogFile := TStringList.Create;
  try
    src := Opt('src', '');
    dst := Opt('dst', '');
    ini := Opt('ini', '');
    logPath := Opt('log', '');
    if (src = '') or (dst = '') then
    begin
      LogFile.Add('usage: testpostpone --src=<pristine collection> ' +
        '--dst=<working copy> [--ini=<postpone.ini>] [--log=<file>]');
      if logPath <> '' then
        LogFile.SaveToFile(logPath);
      Halt(2);
    end;
    Application.Initialize;
    SMDlgSilent := True;   { 无人值守：提示框只进 sm19runtime.log }

    src := ExcludeTrailingPathDelimiter(src);
    dst := ExcludeTrailingPathDelimiter(dst);
    if SameFileName(src, dst) then
    begin
      L('refusing to run: --src and --dst are the same directory');
      Halt(2);
    end;
    { 每次都从原始副本重建工作副本，保证可重复 }
    WipeDir(dst);
    ok := CopyTree(src, dst);
    Check('working copy rebuilt from the pristine collection', ok, dst);
    if (ini <> '') and FileExists(ini) then
      Check('postpone.ini copied into the working copy',
        CopyOneFile(ini, IncludeTrailingPathDelimiter(dst) + 'postpone.ini'), ini);
    L('source  : ' + src);
    L('working : ' + dst);

    TestParseDelayFactor;
    TestDecision;
    TestPostponeDialog(dst);
    TestSpread(dst);

    LogFile.Add('');
    if Failures = 0 then
      LogFile.Add('RESULT: all checks passed')
    else
      LogFile.Add(Format('RESULT: %d check(s) FAILED', [Failures]));
    if logPath <> '' then
      LogFile.SaveToFile(logPath);
    try
      WriteLn(LogFile.Text);
    except
    end;
    if Failures = 0 then
      Halt(0)
    else
      Halt(1);
  finally
    LogFile.Free;
  end;
end.
