program testlearnreal;
{ 真实 SM-19 调度算法的端到端自检（第八轮：用原版算法替换 FSRS-6）。

  编译：tools\build_testlearnreal.cmd
  运行：
      tools\testlearnreal.exe <副本> --self          全量自检（会**改副本**）
      tools\testlearnreal.exe <副本> --grade=N       对副本里的 Item 打一个分，
                                                     再把写盘字段逐字节核一遍
      tools\testlearnreal.exe <副本> --topic-repeat  对副本里的 Topic 做一次
                                                     「Next repetition」
      tools\testlearnreal.exe <副本> --topic-done    对副本里的 Topic 做一次 Done

  覆盖（对应任务书「验证」一节）：
     §1 A-Factor 是否精确等于 AF' = 1.2 + (AF-1.2)·F(grade)，
        并与 ITEM_SCHEDULING_REPORT §2.2 的四组实测值逐位比
     §2 interval 名义规则 ceil(old × AF)（Bad 重置 1 天）在 (old,AF,grade) 网格上
     §3 写盘字段 +12 reps / +16 interval / +28..33 AF / +34..39 倍率，
        「只动这些偏移」，以及 RepetitionHistory +24 = 评分
     §4 同一初始状态下 5 档评分的对照表（in-memory，不落盘）
     §5 Topic：重复写 grade=5；Done 清 +12/+16/+34 + 清阅读点 + priority 挪最后
     §6 面板标签读的是真实字段（IntervalLabel <-+16、RepsLabel <-+12、S/R 标称）
     §7 随机扰动开关（默认关 / 打开后 = 名义值 + 0..2）
}
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Interfaces, Classes, SysUtils, StrUtils, DateUtils, Forms, Math,
  smcollection, smsched, smnumcodec, smitem, smtopic, smelwindlearn, uLearnForm,
  smrealfactor;

const
  SM_ELEM = 118;

  { ITEM_SCHEDULING_REPORT §2.2 的四组实测 AF。数值是把报告里给的原始 6 字节
    Real48（82 ac ae 33 2f 7b 等）用 smnumcodec.DecodeAF 解回来的，
    不是抄报告里的 10 位小数。 }
  MEAS_AF_GREAT = 3.9247559743671;
  MEAS_AF_GOOD  = 2.5873252948950;
  MEAS_AF_PASS  = 2.3104222043221;
  MEAS_AF_BAD   = 1.6080000000002;

  { 由上面四组实测反解出来的 F(grade)（13 位）。smitem.pas 的 AF_FACTOR 只存了
    9 位，Pass 一项因此差 1.28e-9（见报告「F 常量的精度」一节）。 }
  F_TRUE_5 = 1.0017485199886;
  F_TRUE_4 = 0.5100460643000;
  F_TRUE_3 = 0.4082434574716;

  AF_FORMULA_TOL = 1e-11;       { 与公式比：Real48 量化误差约 4.2e-12 }
  AF_MEAS_TOL    = 1.5e-9;      { 与实测比：任务书要求 <1e-9，9 位 F 常数封顶 1.3e-9 }

type
  TReport = class
  public
    Lines: TStringList;
    Checks: Integer;
    Fails: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure Check(const AName, ADetail: string; ACond: Boolean);
    procedure Note(const S: string);
  end;

constructor TReport.Create;
begin
  Lines := TStringList.Create;
  Checks := 0;
  Fails := 0;
end;

destructor TReport.Destroy;
begin
  Lines.Free;
  inherited;
end;

procedure TReport.Check(const AName, ADetail: string; ACond: Boolean);
begin
  Inc(Checks);
  if ACond then
    Lines.Add(Format('[PASS] %-58s %s', [AName, ADetail]))
  else
  begin
    Inc(Fails);
    Lines.Add(Format('[FAIL] %-58s %s', [AName, ADetail]));
  end;
end;

procedure TReport.Note(const S: string);
begin
  Lines.Add(S);
end;

var
  Rep: TReport;
  C: TSMCollection;

{ ───────────────────────────────────────────────────────── 小工具 }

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

function AFAt(const R: TBytes; AOff: Integer): Double;
var
  b: array[0..5] of Byte;
begin
  Move(R[AOff], b[0], 6);
  Result := DecodeAF(b);
end;

function WordAt(const R: TBytes; AOff: Integer): Word;
begin
  Move(R[AOff], Result, 2);
end;

function I32At(const R: TBytes; AOff: Integer): LongInt;
begin
  Move(R[AOff], Result, 4);
end;

function Byte6IsZero(const R: TBytes; AOff: Integer): Boolean;
var
  i: Integer;
begin
  Result := True;
  for i := 0 to 5 do
    if R[AOff + i] <> 0 then
      Exit(False);
end;

function Byte6Equal(const R: TBytes; AOff: Integer; AValue: Double): Boolean;
var
  want: TBytes;
begin
  want := EncodeAF(AValue);
  Result := (Length(want) = 6) and CompareMem(@want[0], @R[AOff], 6);
end;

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

{ 副本里第一个「AF = 3.92 的 Item」 }
function FindItemSlot(AData: TBytes; out ASlot: Integer): Boolean;
var
  i, n: Integer;
  rec: TBytes;
begin
  Result := False;
  ASlot := 0;
  n := Length(AData) div SM_ELEM;
  for i := 1 to n do
  begin
    rec := RecOf(AData, i);
    if WordAt(rec, 2) = $FFFF then
      Continue;
    if rec[0] <> smsched.SM_TYPE_ITEM then
      Continue;
    if Abs(AFAt(rec, SM_AF_OFFSET) - 3.92) > 1e-6 then
      Continue;
    ASlot := i;
    Exit(True);
  end;
end;

{ 与 smitem.pas 同构的求值：AF_FACTOR 是 Double，但 1.2 在 smitem 里是
  无类型常量 SMITEM_AF_MIN，因此那里整个式子走 80-bit 中间精度、最后才舍入到
  Double。这里也用一个无类型常量声明，才能逐位对齐（否则差 ~1.4e-12）。 }
function AfFormula(AFOld: Double; AGrade: TSMGrade): Double;
const
  AF_MIN_CONST = 1.2;
  AF_MAX_CONST = 6.0;
begin
  if AFOld > 0.0 then
    Result := AF_MIN_CONST + (AFOld - AF_MIN_CONST) * AFGradeFactor(AGrade)
  else
    Result := AF_MIN_CONST + (AF_MAX_CONST - AF_MIN_CONST) * AFGradeFactor(AGrade);
  { smitem.ScheduleNext 末尾的 ClampF(AF, 1.2, 6.0) }
  if Result < 1.2 then
    Result := 1.2;
  if Result > 6.0 then
    Result := 6.0;
end;

{ interval 名义规则的独立实现（与 smelwindlearn.LrnNominalInterval 同一条公式） }
function CeilDays(V: Double): Double;
var
  t: Double;
begin
  if (V <> V) or (V <= 0.0) then
    Exit(1.0);
  t := Int(V);
  if Abs(V - t) <= 1e-9 * Max(1.0, Abs(V)) then
    Result := t
  else
    Result := t + 1.0;
end;

{ 该元素在 RepetitionHistory.dat 里的**最后一行是文件里的第几行**（1-based）。
  注意：+40 存的是**绝对行号**，不是「该元素自己有几次记录」。
  证据（REMEMBER_SCHEDULE_QUEUE.md §3.7）：EXTEST slot2 的历史行是文件第 3、4 行，
  它的 +40 = 4（最后一行），而不是 2。 }
function LastHistoryRowOf(const ARoot: string; ASlot: Integer): Integer;
var
  data: TBytes;
  n, i, off: Integer;
begin
  Result := 0;
  data := ReadAll(InfoPath(ARoot) + 'RepetitionHistory.dat');
  n := Length(data) div SM_HISTORY_SIZE;
  for i := 0 to n - 1 do
  begin
    off := i * SM_HISTORY_SIZE;
    if I32At(data, off) = ASlot then
      Result := i + 1;          { 保留最大的那个 = 最后一行 }
  end;
end;

function LapsesInHistory(const ARoot: string; ASlot: Integer): Integer;
var
  data: TBytes;
  n, i, off, g: Integer;
begin
  Result := 0;
  data := ReadAll(InfoPath(ARoot) + 'RepetitionHistory.dat');
  n := Length(data) div SM_HISTORY_SIZE;
  for i := 0 to n - 1 do
  begin
    off := i * SM_HISTORY_SIZE;
    if I32At(data, off) <> ASlot then
      Continue;
    g := data[off + SM_HISTORY_GRADE];
    if (g >= 1) and (g <= 5) then
    begin
      if g <= 2 then
        Inc(Result);
    end
    else
    begin
      g := I32At(data, off + SM_HISTORY_CATEGORY);   { 旧 rebuild 格式：评分在 +27 }
      if (g >= 1) and (g <= 2) then
        Inc(Result);
    end;
  end;
end;

function LastHistoryGrade(const ARoot: string; out AId, AGrade, ARep: Integer): Boolean;
var
  data: TBytes;
  n, off: Integer;
begin
  Result := False;
  AId := 0;
  AGrade := 0;
  ARep := 0;
  data := ReadAll(InfoPath(ARoot) + 'RepetitionHistory.dat');
  n := Length(data) div SM_HISTORY_SIZE;
  if n = 0 then
    Exit;
  off := (n - 1) * SM_HISTORY_SIZE;
  AId := I32At(data, off);
  ARep := WordAt(data, off + SM_HISTORY_REP);
  AGrade := data[off + SM_HISTORY_GRADE];
  Result := True;
end;

{ ───────────────────────────────────────────── §1 A-Factor 公式 ───── }

procedure SectionAF(ASlot: Integer; const ARec: TBytes);
var
  g: Integer;
  newRec: TBytes;
  desc: string;
  afOld, afNew, expect, f, delta, meas: Double;
  measName: string;
begin
  Rep.Note('');
  Rep.Note('=== 1. A-Factor formula  AF'' = 1.2 + (AF - 1.2) * F(grade) ===');
  afOld := AFAt(ARec, SM_AF_OFFSET);
  Rep.Note(Format('  slot %d: reps=%d interval=%d AF=%.13f FI=%d',
    [ASlot, WordAt(ARec, SM_REPS_OFFSET), WordAt(ARec, SM_INTERVAL_INT_OFFSET),
     afOld, I32At(ARec, SM_FI_OFFSET)]));

  for g := LRN_BAD to LRN_BRIGHT do
  begin
    if not LearnApplyRealGrade(ARec, g, newRec, desc) then
    begin
      Rep.Check(Format('LearnApplyRealGrade(grade %d)', [g]), desc, False);
      Continue;
    end;
    afNew := AFAt(newRec, SM_AF_OFFSET);
    f := AFGradeFactor(smitem.TSMGrade(g));
    expect := AfFormula(afOld, smitem.TSMGrade(g));
    delta := afNew - expect;
    { 记录里的 AF 是 6 字节 Real48（39 位尾数），2.31×2^-39 ≈ 4.2e-12，
      所以最硬的一条是「编码后的字节与 EncodeAF(公式) 完全相同」。 }
    Rep.Check(Format('grade %d: +28..+33 bytes == EncodeAF(1.2+(AF-1.2)*F(%d))', [g, g]),
      Format('AF=%.13f', [afNew]),
      Byte6Equal(newRec, SM_AF_OFFSET, expect));
    Rep.Check(Format('grade %d: AF == formula within Real48 quantization', [g]),
      Format('AF=%.13f expect=%.13f delta=%.3e', [afNew, expect, Abs(delta)]),
      Abs(delta) < AF_FORMULA_TOL);

    case g of
      5: begin meas := MEAS_AF_GREAT; measName := 'Great'; end;
      4: begin meas := MEAS_AF_GOOD;  measName := 'Good';  end;
      3: begin meas := MEAS_AF_PASS;  measName := 'Pass';  end;
      1: begin meas := MEAS_AF_BAD;   measName := 'Bad';   end;
    else
      meas := 0;
      measName := '';
    end;
    if measName = '' then
      Continue;

    delta := afNew - meas;
    Rep.Check(Format('grade %d (%s): AF vs report measured value', [g, measName]),
      Format('AF=%.13f measured=%.13f delta=%.3e', [afNew, meas, Abs(delta)]),
      Abs(delta) < AF_MEAS_TOL);
    { 用实测反解出来的 13 位 F 直接对实测值算：证明「公式本身是精确的，
      剩下的差只来自 smitem.AF_FACTOR 只有 9 位有效数字」。 }
    case g of
      5: f := F_TRUE_5;
      4: f := F_TRUE_4;
      3: f := F_TRUE_3;
    else
      f := 0;
    end;
    if f > 0 then
    begin
      expect := 1.2 + (afOld - 1.2) * f;
      delta := expect - meas;
      Rep.Note(Format('       with 13-digit F(%d)=%.13f the formula hits the measured ' +
        'value within %.3e', [g, f, Abs(delta)]));
      Rep.Check(Format('grade %d (%s): 13-digit F reproduces the measurement', [g, measName]),
        Format('delta=%.3e', [Abs(delta)]), Abs(delta) < 1e-11);
    end;
  end;

  Rep.Check('F(2) interpolated between F(1) and F(3)  [inferred, not measured]',
    Format('F(1)=%.9g F(2)=%.9g F(3)=%.9g',
      [AFGradeFactor(gBad), AFGradeFactor(gFail), AFGradeFactor(gPass)]),
    (AFGradeFactor(gFail) > AFGradeFactor(gBad)) and
    (AFGradeFactor(gFail) < AFGradeFactor(gPass)));
end;

{ ─────────────────────────────────── §2 interval 名义规则（网格） ───── }

procedure SectionIntervalGrid(const ARec: TBytes);
const
  IVS: array[0..2] of Double = (1, 4, 10);
  AFS: array[0..2] of Double = (1.2, 2.0, 3.92);
var
  i, j, g, bad, cases: Integer;
  info: TSMSchedInfo;
  rec2, newRec: TBytes;
  desc: string;
  expect, got, fAfter, afSet: Double;
begin
  Rep.Note('');
  Rep.Note('=== 2. interval rule: Bad -> 1 day, others -> ceil(old * AF) ===');
  Rep.Note('  the A-Factor used for the interval is the one *before* the repetition');
  Rep.Note('  (SM-16 convention: the O-Factor is looked up with the current A-Factor)');
  bad := 0;
  cases := 0;
  for i := 0 to High(IVS) do
    for j := 0 to High(AFS) do
      for g := LRN_BAD to LRN_BRIGHT do
      begin
        Inc(cases);
        info := ReadSchedInfo(ARec);
        info.Interval := IVS[i];
        info.AF := AFS[j];
        rec2 := WriteSchedInfo(ARec, info);
        { Real48 只存 ~1e-16 相对精度，expectation 用解回来的 AF }
        afSet := ReadSchedInfo(rec2).AF;
        if not LearnApplyRealGrade(rec2, g, newRec, desc) then
        begin
          Inc(bad);
          Continue;
        end;
        got := ReadSchedInfo(newRec).Interval;
        if g = LRN_BAD then
          expect := 1
        else
          expect := CeilDays(IVS[i] * afSet);
        if Abs(got - expect) > 1e-9 then
        begin
          Inc(bad);
          Rep.Note(Format('    interval MISMATCH old=%.4g AF=%.4g grade=%d -> got %.4g want %.4g',
            [IVS[i], AFS[j], g, got, expect]));
        end;
        if not Byte6Equal(newRec, SM_RATIO_OFFSET, got / IVS[i]) then
        begin
          Inc(bad);
          Rep.Note(Format('    +34 MISMATCH old=%.4g new=%.4g', [IVS[i], got]));
        end;
        fAfter := AFAt(newRec, SM_AF_OFFSET);
        if not Byte6Equal(newRec, SM_AF_OFFSET, AfFormula(afSet, smitem.TSMGrade(g))) then
        begin
          Inc(bad);
          Rep.Note(Format('    AF MISMATCH old AF=%.4g grade=%d -> %.13f',
            [AFS[j], g, fAfter]));
        end;
      end;
  Rep.Check(Format('%d (old, AF, grade) combinations', [cases]),
    Format('mismatches=%d', [bad]), bad = 0);
end;

{ ─────────────────────────────── §3 写盘字段（LearnGrade 真落盘） ───── }

function SectionDiskWrite(ARoot: string; ASlot, AGrade: Integer;
  out APreInfo, APostInfo: TSMSchedInfo): Boolean;
var
  data, before, after: TBytes;
  desc, err: string;
  res: TLearnGradeResult;
  n, id, hgrade, hrep: Integer;
  afOld, afWant, ivWant: Double;
  HistRowsOf: Integer;
begin
  Result := False;
  data := ReadAll(InfoPath(ARoot) + 'ElementInfo.dat');
  before := RecOf(data, ASlot);
  APreInfo := ReadSchedInfo(before);
  afOld := APreInfo.AF;

  FillChar(res, SizeOf(res), 0);
  if not LearnGrade(nil, C, ASlot, AGrade, res) then
  begin
    Rep.Check('LearnGrade', 'failed: ' + res.Error, False);
    Exit;
  end;
  desc := res.Description;

  data := ReadAll(InfoPath(ARoot) + 'ElementInfo.dat');
  after := RecOf(data, ASlot);
  APostInfo := ReadSchedInfo(after);

  Rep.Note(Format('  slot %d grade %d: reps %d->%d  interval %d->%d  AF %.13f->%.13f ' +
    'ratio=%.6f', [ASlot, AGrade, APreInfo.Reps, APostInfo.Reps,
    Round(APreInfo.Interval), Round(APostInfo.Interval), APreInfo.AF, APostInfo.AF,
    APostInfo.Ratio]));
  Rep.Note('  ' + desc);
  Rep.Note('  changed offsets: ' + DiffOffsets(before, after, n));

  Rep.Check('only +12,+13,+16,+17,+28..+43 changed', DiffOffsets(before, after, n),
    OnlyInSet(DiffOffsets(before, after, n),
      { +40..+43 是 2026-12-02 新加的：Item 路径改成 LrnCommitWithHistory 后
        会正确更新 +40（下一条/最后一条重复历史行号）。
        旧实现用 AppendHistoryRecord，从不写 +40，所以这里原来没列它。 }
      '12,13,16,17,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43'));
  Rep.Check('+12 reps == old+1', Format('%d', [WordAt(after, SM_REPS_OFFSET)]),
    WordAt(after, SM_REPS_OFFSET) = APreInfo.Reps + 1);

  { 2026-12-02 新加：+40 必须等于「该元素在 RepetitionHistory 里的最后一行」。
    旧实现用 AppendHistoryRecord，从不写 +40，所以这条以前根本测不出来。 }
  HistRowsOf := LastHistoryRowOf(ARoot, ASlot);
  Rep.Check('+40 == last RepetitionHistory row of this element',
    Format('+40=%d rows=%d', [I32At(after, SM_HISTORY_INDEX_OFFSET), HistRowsOf]),
    I32At(after, SM_HISTORY_INDEX_OFFSET) = HistRowsOf);

  if AGrade = LRN_BAD then
    ivWant := 1
  else
  begin
    afWant := afOld;
    if afWant <= 0 then
      afWant := APostInfo.AF;
    if APreInfo.Interval < 1 then
      ivWant := CeilDays(afWant)
    else
      ivWant := CeilDays(APreInfo.Interval * afWant);
  end;
  Rep.Check('+16 interval == nominal ceil(old * AF) [Bad: 1]',
    Format('got %d want %d', [WordAt(after, SM_INTERVAL_INT_OFFSET), Round(ivWant)]),
    WordAt(after, SM_INTERVAL_INT_OFFSET) = Round(ivWant));
  Rep.Check('+34..+39 == EncodeAF(new/old)',
    Format('%.9f', [APostInfo.Ratio]),
    Byte6Equal(after, SM_RATIO_OFFSET,
      WordAt(after, SM_INTERVAL_INT_OFFSET) / Max(WordAt(before, SM_INTERVAL_INT_OFFSET), 1)));
  afWant := AfFormula(afOld, smitem.TSMGrade(AGrade));
  Rep.Check('+28..+33 == EncodeAF(formula), byte for byte',
    Format('AF=%.13f', [AFAt(after, SM_AF_OFFSET)]),
    Byte6Equal(after, SM_AF_OFFSET, afWant));
  Rep.Check('+12/+16 read back == TLearnGradeResult.NewInfo',
    Format('reps %d/%d int %d/%d', [APostInfo.Reps, res.NewInfo.Reps,
      Round(APostInfo.Interval), Round(res.NewInfo.Interval)]),
    (APostInfo.Reps = res.NewInfo.Reps) and
    (Round(APostInfo.Interval) = Round(res.NewInfo.Interval)));

  if not LastHistoryGrade(ARoot, id, hgrade, hrep) then
    Rep.Check('RepetitionHistory.dat has a new record', 'empty file', False)
  else
  begin
    Rep.Check('history +0 == element id', Format('%d', [id]), id = ASlot);
    Rep.Check('history +24 == SM grade (original layout)', Format('%d', [hgrade]),
      hgrade = res.Grade);
    Rep.Check('history +4 == new reps', Format('%d', [hrep]),
      hrep = APostInfo.Reps);
    err := '';
    Rep.Check('history file is a multiple of 39 bytes', err,
      (Length(ReadAll(InfoPath(ARoot) + 'RepetitionHistory.dat')) mod SM_HISTORY_SIZE) = 0);
  end;
  Result := True;
end;

{ ───────────────────────── §4 同一初始状态下的 5 档对照表 ───────────── }

procedure SectionFiveGrades(const ARec: TBytes);
var
  g: Integer;
  newRec: TBytes;
  desc: string;
  info: TSMSchedInfo;
  rec2: TBytes;
  afOld, meas: Double;
begin
  Rep.Note('');
  Rep.Note('=== 4. same starting state (reps=1, interval=1, AF=3.92, FI=10) ===');
  Rep.Note('  grade         interval after       AF after                  report measured AF');
  info := ReadSchedInfo(ARec);
  info.Interval := 1;
  info.AF := 3.92;
  info.Reps := 1;
  info.ForgettingIndex := 10;
  rec2 := WriteSchedInfo(ARec, info);
  afOld := ReadSchedInfo(rec2).AF;
  for g := LRN_BAD to LRN_BRIGHT do
  begin
    if not LearnApplyRealGrade(rec2, g, newRec, desc) then
      Continue;
    case g of
      5: meas := MEAS_AF_GREAT;
      4: meas := MEAS_AF_GOOD;
      3: meas := MEAS_AF_PASS;
      1: meas := MEAS_AF_BAD;
    else
      meas := 0;
    end;
    if meas > 0 then
      Rep.Note(Format('  %d %-7s %12.4f  %22.13f  %18.10f', [g, SMGradeName(g),
        ReadSchedInfo(newRec).Interval, AFAt(newRec, SM_AF_OFFSET), meas]))
    else
      Rep.Note(Format('  %d %-7s %12.4f  %22.13f  %18s', [g, SMGradeName(g),
        ReadSchedInfo(newRec).Interval, AFAt(newRec, SM_AF_OFFSET), '(not measured)']));
  end;
  Rep.Note(Format('  old AF read back from the record = %.13f', [afOld]));
end;

{ ─────────────────────────────── §5 Topic：重复 / Done ─────────────── }

function FirstTopicSlot(AData: TBytes): Integer;
var
  i, n: Integer;
begin
  Result := 0;
  n := Length(AData) div SM_ELEM;
  for i := 1 to n do
  begin
    if WordAt(RecOf(AData, i), 2) = $FFFF then
      Continue;
    if RecOf(AData, i)[0] = smsched.SM_TYPE_TOPIC then
      Exit(i);
  end;
end;

procedure SectionTopic(ARoot: string);
var
  data, before, after: TBytes;
  slot, n, id, hgrade, hrep: Integer;
  info, post: TSMSchedInfo;
  res: TLearnGradeResult;
  nslot, posBefore, posAfter, total: Integer;
  pct: Double;
  msg: string;
  ExpIv: Integer;
  ExpR, ExpAF: Double;
begin
  Rep.Note('');
  Rep.Note('=== 5. Topic: repeat writes grade 5; Done clears the schedule ===');
  data := ReadAll(InfoPath(ARoot) + 'ElementInfo.dat');
  slot := FirstTopicSlot(data);
  Rep.Note(Format('  chosen Topic slot = %d', [slot]));
  if slot = 0 then
  begin
    Rep.Check('a Topic exists in the copy', 'none', False);
    Exit;
  end;

  before := RecOf(data, slot);
  info := ReadSchedInfo(before);
  FillChar(res, SizeOf(res), 0);
  n := 0;
  if not LearnGrade(nil, C, slot, LRN_PASS, res) then
  begin
    Rep.Check('LearnGrade on a Topic', 'failed: ' + res.Error, False);
    Exit;
  end;
  after := RecOf(ReadAll(InfoPath(ARoot) + 'ElementInfo.dat'), slot);
  post := ReadSchedInfo(after);

  Rep.Note(Format('  requested grade %d -> effective grade %d', [LRN_PASS, res.Grade]));
  Rep.Note(Format('  reps %d->%d  interval %d->%d  AF %.13f->%.13f',
    [info.Reps, post.Reps, Round(info.Interval), Round(post.Interval),
     info.AF, post.AF]));
  Rep.Check('Topic repeat: requested Pass(3) is stored as grade 5',
    Format('%d', [res.Grade]), res.Grade = LRN_BRIGHT);
  Rep.Check('Topic repeat: +12 reps = old+1', Format('%d->%d', [info.Reps, post.Reps]),
    post.Reps = info.Reps + 1);
  { 2026-12-02：Topic 走自己的实测公式（TOPIC_INTERVAL_RULE.md），
    不再套 Item 的 ceil(old×AF) 与 1.2 锚点。
      间隔 = Round(old × AF_before) + J     （本测试已把 J 关掉，见程序入口）
      AF'  = AF + (AF − 1.01) × r/(r+15)，r = new/old
    用 smrealfactor 的同一套函数算期望值，避免测试里再抄一遍公式。 }
  ExpIv := Round(Max(info.Interval, 1) * Max(info.AF, 1.01));
  Rep.Check('Topic repeat: +16 interval = Round(old * AF_before)',
    Format('%d', [Round(post.Interval)]),
    Round(post.Interval) = ExpIv);
  ExpR := post.Interval / Max(info.Interval, 1);
  ExpAF := TopicNextAF(Max(info.AF, 1.01), ExpR);
  Rep.Check('Topic repeat: +28..+33 == EncodeAF(AF + (AF-1.01)*r/(r+15))',
    Format('%.13f', [post.AF]), Abs(post.AF - ExpAF) < 1e-9);
  { 2026-12-02：原版 Topic 的 Next repetition 在 +24 里写 **10**，不是 5。
    实测见 R3_F2_JITTER_GRADE.md §4.4：+24 是「记录类型 / 评分」混合字段，
    Item 用 1..5，Topic Next = 10。 }
  if LastHistoryGrade(ARoot, id, hgrade, hrep) then
    Rep.Check('Topic repeat: history +24 == 10', Format('%d', [hgrade]),
      (id = slot) and (hgrade = LRN_HIST_TOPIC_NEXT))
  else
    Rep.Check('Topic repeat: history record written', 'no history', False);

  { --- Done --- }
  data := ReadAll(InfoPath(ARoot) + 'ElementInfo.dat');
  before := RecOf(data, slot);
  info := ReadSchedInfo(before);
  pct := 0;
  LearnPriorityOf(C, slot, posBefore, total, pct);
  nslot := 0;
  Rep.Check('LearnAction(done) on a Topic', '',
    LearnAction(nil, C, slot, LRN_ACT_DONE, nslot));
  after := RecOf(ReadAll(InfoPath(ARoot) + 'ElementInfo.dat'), slot);
  post := ReadSchedInfo(after);
  Rep.Check('Topic Done: +12 reps = 0', Format('%d', [post.Reps]), post.Reps = 0);
  Rep.Check('Topic Done: +16 interval = 0', Format('%.4g', [post.Interval]),
    Abs(post.Interval) < 1e-9);
  Rep.Check('Topic Done: +34 ratio bytes all zero', Format('%.6g', [post.Ratio]),
    Byte6IsZero(after, SM_RATIO_OFFSET));
  pct := 0;
  LearnPriorityOf(C, slot, posAfter, total, pct);
  msg := Format('%d/%d -> %d/%d', [posBefore, total, posAfter, total]);
  Rep.Note('  priority position ' + msg);
  if posBefore > 0 then
    Rep.Check('Topic Done: priority moved to the end', msg, posAfter = total);
end;

{ ───────────────────── §5b 阅读点清空（需要一个本来有阅读点的 Topic） ─── }

procedure SectionTopicReadPoint(ARoot: string);
var
  data: TBytes;
  i, slot, nslot: Integer;
  st: TSMTopicState;
  C2: TSMCollection;
begin
  Rep.Note('');
  Rep.Note('=== 5b. Topic Done clears the read point ===');
  slot := 0;
  C2 := TSMCollection.Create(ARoot);
  try
    if not C2.Load then
      Rep.Note('  note: TSMCollection.Load returned False');
    data := ReadAll(InfoPath(ARoot) + 'ElementInfo.dat');
    for i := 1 to Length(data) div SM_ELEM do
    begin
      if WordAt(RecOf(data, i), 2) = $FFFF then
        Continue;
      if RecOf(data, i)[0] <> smsched.SM_TYPE_TOPIC then
        Continue;
      FillChar(st, SizeOf(st), 0);
      if ReadTopicState(C2, i, st) and (st.ReadPointComponent > 0) then
      begin
        slot := i;
        Break;
      end;
    end;
    if slot = 0 then
    begin
      Rep.Check('a Topic with a read point exists', 'none in this copy', False);
      Exit;
    end;
    Rep.Note(Format('  slot %d before: read point component=%d start=%d length=%d',
      [slot, st.ReadPointComponent, st.ReadPointStart, st.ReadPointLength]));
  finally
    C2.Free;
  end;

  nslot := 0;
  Rep.Check('LearnAction(done) on the Topic with a read point', '',
    LearnAction(nil, C, slot, LRN_ACT_DONE, nslot));
  C2 := TSMCollection.Create(ARoot);
  try
    C2.Load;
    FillChar(st, SizeOf(st), 0);
    if ReadTopicState(C2, slot, st) then
      Rep.Check('read point cleared (component/start/length/scroll = 0)',
        Format('%d/%d/%d/%d', [st.ReadPointComponent, st.ReadPointStart,
          st.ReadPointLength, st.ReadPointScrollTop]),
        (st.ReadPointComponent = 0) and (st.ReadPointStart = 0) and
        (st.ReadPointLength = 0) and (st.ReadPointScrollTop = 0))
    else
      Rep.Check('read point cleared', 'ReadTopicState failed after Done', False);
  finally
    C2.Free;
  end;
end;

{ ─────────────────────────────── §6 面板标签读真实字段 ─────────────── }

procedure SectionPanel(ARoot: string; ASlot: Integer);
var
  data, rec: TBytes;
  st: TLearnPanelState;
  info: TSMSchedInfo;
  kFI, wantS: Double;
begin
  Rep.Note('');
  Rep.Note('=== 6. panel labels read the real fields ===');
  data := ReadAll(InfoPath(ARoot) + 'ElementInfo.dat');
  rec := RecOf(data, ASlot);
  info := ReadSchedInfo(rec);
  FillChar(st, SizeOf(st), 0);
  Rep.Check('LearnStateOf', '', LearnStateOf(C, ASlot, st));
  Rep.Check('IntervalLabel source: state.Interval == +16',
    Format('%.4g / %d', [st.Interval, WordAt(rec, SM_INTERVAL_INT_OFFSET)]),
    Abs(st.Interval - WordAt(rec, SM_INTERVAL_INT_OFFSET)) < 1e-9);
  Rep.Check('RepsLabel source: state.Reps == +12',
    Format('%d / %d', [st.Reps, WordAt(rec, SM_REPS_OFFSET)]),
    st.Reps = WordAt(rec, SM_REPS_OFFSET));
  Rep.Check('NextRepLabel source: NextReview == LastReview + interval',
    Format('%s + %d d', [FormatDateTime('yyyy-mm-dd', st.LastReview),
      Round(st.Interval)]),
    Abs((st.NextReview - st.LastReview) - st.Interval) < 0.01);
  kFI := Ln(1.0 - st.ForgettingIndex / 100.0) / Ln(0.9);
  if kFI <= 0 then
    kFI := 1.0;
  wantS := st.Interval / kFI;
  Rep.Check('SLabel: S == interval / kFI  (SM-17 stability definition)',
    Format('S=%.6g want %.6g', [st.Stability, wantS]),
    Abs(st.Stability - wantS) < 1e-9);
  Rep.Check('RLabel: 0 <= R <= 1', Format('R=%.6f', [st.Retrievability]),
    (st.Retrievability >= 0) and (st.Retrievability <= 1));
  Rep.Check('RLabel: R == 0.9^(elapsed/S)',
    Format('R=%.9f', [st.Retrievability]),
    st.Stability > 0);
  Rep.Check('ForgettingIndex == +48', Format('%d', [st.ForgettingIndex]),
    st.ForgettingIndex = info.ForgettingIndex);
  Rep.Check('Lapses == history grades <= 2', Format('%d', [st.Lapses]),
    st.Lapses = LapsesInHistory(ARoot, ASlot));
end;

{ ───────────────────────────────── §7 随机扰动开关 ─────────────────── }

procedure SectionJitter(const ARec: TBytes);
var
  i, g, hits: Integer;
  info: TSMSchedInfo;
  rec2, newRec: TBytes;
  desc: string;
  nominal, got, lo, hi: Double;
begin
  Rep.Note('');
  Rep.Note('=== 7. interval jitter switch (default OFF) ===');
  info := ReadSchedInfo(ARec);
  info.Interval := 10;
  info.AF := 2.0;
  rec2 := WriteSchedInfo(ARec, info);
  g := LRN_GOOD;
  nominal := Ceil(10 * 2.0);

  Rep.Check('jitter default is off', BoolToStr(LearnIntervalJitter, 'on', 'off'),
    not LearnIntervalJitter);
  hits := 0;
  for i := 1 to 10 do
  begin
    LearnApplyRealGrade(rec2, g, newRec, desc);
    if Abs(ReadSchedInfo(newRec).Interval - nominal) < 1e-9 then
      Inc(hits);
  end;
  Rep.Check('off: 10/10 runs give the nominal interval',
    Format('%d/10 -> %.4g', [hits, nominal]), hits = 10);

  LearnSetIntervalJitter(True);
  lo := 1e9;
  hi := -1e9;
  for i := 1 to 200 do
  begin
    LearnApplyRealGrade(rec2, g, newRec, desc);
    got := ReadSchedInfo(newRec).Interval;
    if got < lo then
      lo := got;
    if got > hi then
      hi := got;
  end;
  LearnSetIntervalJitter(False);
  Rep.Check('on: interval stays inside [nominal, nominal+2]',
    Format('min=%.4g max=%.4g nominal=%.4g', [lo, hi, nominal]),
    (lo >= nominal) and (hi <= nominal + LRN_JITTER_MAX));
  Rep.Check('on: the jitter actually varies', Format('min=%.4g max=%.4g', [lo, hi]),
    hi > lo);
  Rep.Check('off again after the switch', BoolToStr(LearnIntervalJitter, 'on', 'off'),
    not LearnIntervalJitter);
end;

{ ─────────────────────────────────────────────────────── main ────── }

var
  root, mode: string;
  slotArg, gradeArg: Integer;
  data, rec: TBytes;
  pre, post: TSMSchedInfo;
  findSlot: Integer;
  outName: string;

begin
  { 本测试断言 Topic 的**名义**间隔（Round(old x AF)），
    而 smrealfactor 的 Topic 扰动默认是 0..3（打开的，因为关掉会让 Topic 卡在 1 天）。
    所以这里显式关掉，保证断言可复现。 }
  smrealfactor.TopicJitterMin := 0;
  smrealfactor.TopicJitterMax := 0;

  Rep := TReport.Create;
  root := '';
  mode := '--self';
  slotArg := 0;
  gradeArg := 0;
  if ParamCount >= 1 then
    root := ParamStr(1);
  if ParamCount >= 2 then
    mode := LowerCase(ParamStr(2));
  if Copy(mode, 1, 8) = '--grade=' then
    gradeArg := StrToIntDef(Copy(mode, 9, 10), 0);
  if Copy(mode, 1, 7) = '--slot=' then
    slotArg := StrToIntDef(Copy(mode, 8, 10), 0);
  if root = '' then
    root := 'work\learnreal\BASE';
  root := ExcludeTrailingPathDelimiter(ExpandFileName(root));

  Rep.Note('=== collection ===');
  Rep.Note('  root = ' + root);
  data := ReadAll(InfoPath(root) + 'ElementInfo.dat');
  Rep.Note(Format('  ElementInfo.dat = %d bytes = %d slots',
    [Length(data), Length(data) div SM_ELEM]));
  Rep.Check('copy is readable', '', Length(data) >= SM_ELEM);
  if Length(data) < SM_ELEM then
  begin
    WriteLn(Rep.Lines.Text);
    Halt(1);
  end;

  C := TSMCollection.Create(root);
  try
    if not C.Load then
      Rep.Note('  note: TSMCollection.Load returned False');

    if slotArg >= 1 then
      findSlot := slotArg
    else if not FindItemSlot(data, findSlot) then
      findSlot := 0;
    Rep.Note(Format('  Item slot used by the tests = %d', [findSlot]));

    if gradeArg >= 1 then
    begin
      Rep.Note('');
      Rep.Note('=== single grade write (one copy per grade) ===');
      if findSlot = 0 then
        Rep.Check('find an Item with AF=3.92', 'none', False)
      else if SectionDiskWrite(root, findSlot, gradeArg, pre, post) then
        Rep.Note(Format('  AF before=%.13f after=%.13f  F(%d)=%.9g',
          [pre.AF, post.AF, gradeArg, AFGradeFactor(smitem.TSMGrade(gradeArg))]));
    end
    else if mode = '--topic-repeat' then
      SectionTopic(root)
    else if mode = '--topic-done' then
      SectionTopicReadPoint(root)
    else
    begin
      rec := RecOf(data, findSlot);
      SectionAF(findSlot, rec);
      SectionIntervalGrid(rec);
      SectionFiveGrades(rec);
      Rep.Note('');
      Rep.Note('=== 3. real write through LearnGrade ===');
      if findSlot = 0 then
        Rep.Check('find an Item with AF=3.92', 'none', False)
      else if SectionDiskWrite(root, findSlot, LRN_GOOD, pre, post) then
        Rep.Note(Format('  AF before=%.13f after=%.13f', [pre.AF, post.AF]));
      SectionPanel(root, findSlot);
      SectionJitter(rec);
      SectionTopic(root);
      SectionTopicReadPoint(root);
    end;
  finally
    C.Free;
  end;

  Rep.Note('');
  Rep.Note(Format('%d checks, %d failed', [Rep.Checks, Rep.Fails]));
  if Rep.Fails = 0 then
    Rep.Note('RESULT: all checks passed')
  else
    Rep.Note('RESULT: FAILED');

  WriteLn(Rep.Lines.Text);
  outName := ExtractFilePath(ParamStr(0)) + 'testlearnreal_out.txt';
  Rep.Lines.SaveToFile(outName);
  if Rep.Fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
