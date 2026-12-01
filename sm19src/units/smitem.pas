unit smitem;

{ =============================================================================
  SuperMemo 19 —— Item（记忆卡片）调度核心
  =============================================================================

  本单元只做两件事：
    1. 读原版集合的 alg17/ 算法矩阵（StabilityIncrease / Cases / Recall /
       RecallCases / FirstInterval / ForgettingCurve / DifficultyDistribution /
       SleepRecall / SleepRecallCases），并做完整性检查；
    2. 按「原版 SM-17/18 系」的公式 + 本报告实测的 A-Factor 修正，算下一次复习。

  ── 已实测（本单元直接使用） ────────────────────────────────────────────────
  · ElementInfo 118B：+16 Word reps，+28 6B AF（Real48 指数在前），
    +34 6B interval（同编码），+48 i32 FI。这些由 smsched/smnumcodec 提供，
    本单元不重复解码。
  · alg17/StabilityIncrease.dat：74088 B = 21^3 doubles，索引 R*441+S*21+D。
    三个轴的有效范围都是 0..19；第 20 行/列/层全是 0（哨兵）。实测非零
    单元恰好 8000 = 20^3，证明「20 个有效档 + 1 个哨兵」。
  · StabilityIncrease[R=0][S=1][D=0..19] 与 SM-20 运行时抽出的 U-factor 表
    逐位相同：13.822076, 8.212571, 6.056511, …, 1.456836。
  · StabilityIncrease 沿 S 轴是严格乘性：T[R][S][D] = f(S) · T[R][1][D]，
    f(0)=1.030584, f(1)=1.0, f(2)=0.9184, …, f(19)=0.5661。
  · alg17/FirstInterval.dat：127008 B = 21*21*36 doubles = 15876。
    sm19.exe 里字符串 "\FirstInterval.dat" 紧邻 "Cannot read the lapse
    interval matrix"，因此它是 **遗忘/失误后的间隔矩阵**（不是「第一次学习的
    间隔表」）。第三维 36 与 ForgettingCurve.dat 的 36 doubles 同维。
  · 出厂集合里 Recall / RecallCases / SleepRecall / SleepRecallCases /
    ForgettingCurve / DifficultyDistribution 全是 0；学习一轮后
    StabilityIncrease.dat 的 SHA-256 不变 —— 这些文件由「优化/统计」流程写，
    不是每次复习写。
  · 评分 → A-Factor（实测，见报告第 2 节）：
        3.92 --Great--> 3.924756
        3.92 --Good --> 2.587325
        3.92 --Pass --> 2.310422
        3.92 --Bad  --> 1.608000
    四组都落在公式  AF' = 1.2 + (AF - 1.2) * F(grade)  上：
        F(5)=1.001748  F(4)=0.510046  F(3)=0.408243  F(1)=0.150000
    （F(2) 未测，按 F(1)..F(3) 线性内插暂取 0.2791，见 TODO。）

  ── 已由官方文档确认（SM-17/18 算法，见报告引用） ─────────────────────────
  · Int[n] = S[n-1] * SInc[D,S,R] * ln(1 - FI/100) / ln(0.9)
    其中 FI = forgetting index（百分数）。FI=10 时 ln(0.9)/ln(0.9)=1，
    所以 Int = S * SInc。
  · S 的定义：使复习时平均回忆概率 = 0.9 的间隔（天）。所以 FI=10 时
    S ≈ interval；一般 FI 下  S = interval / (ln(1-FI/100)/ln(0.9))。
  · 难度 D ∈ [0,1]，与 A-Factor「大致对应 1.1 .. 10.0」。
  · 评分 → R 的硬编码映射（SM-18 流程）：0→0.0, 3→0.9, 5→0.99。

  ── 尚未证实、本单元显式标注的部分 ────────────────────────────────────────
  · R/S/D 三个索引到 0..19 档的精确换算（SM-19 用分位数表还是公式？）。
    本单元采用 SM-20 从 sm20.exe 反出的公式（它自述是「SM-19 compatible」）。
  · 失误（grade 1/2）走 FirstInterval 矩阵的第三维（36）到底是什么量。
    本单元对失误只做保守处理：interval 回到 max(1, Int/…)，并留 TODO。
  · AF 修正 F(2) 未实测。

  ============================================================================= }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, smcollection, smnumcodec;

const
  SMITEM_MATRIX_DIM     = 21;
  SMITEM_MATRIX_CELLS   = SMITEM_MATRIX_DIM * SMITEM_MATRIX_DIM * SMITEM_MATRIX_DIM; { 9261 }
  SMITEM_STRIDE_R       = SMITEM_MATRIX_DIM * SMITEM_MATRIX_DIM;                     { 441 }
  SMITEM_STRIDE_S       = SMITEM_MATRIX_DIM;                                         { 21 }
  SMITEM_FIRST_SUB      = 36;                                                        { FirstInterval 第三维 }
  SMITEM_FIRST_CELLS    = SMITEM_MATRIX_DIM * SMITEM_MATRIX_DIM * SMITEM_FIRST_SUB;  { 15876 }
  SMITEM_FORGET_CURVE_N = 36;
  SMITEM_DIFF_DIST_N    = 10;

  { A-Factor 的合法区间（原版 UI 接受 1.2 .. 6.0；AP 文档对应 1.1 .. 10.0） }
  SMITEM_AF_MIN = 1.2;
  SMITEM_AF_MAX = 6.0;

  { 指数换算常数，来自 sm20.exe 的运行时 BSS 常量 DAT_0127cb08 }
  SMITEM_STAB_POWER = 2.90396936502257;

type
  TSMGrade = (gBad = 1, gFail = 2, gPass = 3, gGood = 4, gBright = 5);

  TSMItemState = record
    Reps: Integer;
    Interval: Double;
    AF: Double;
    ForgettingIndex: Integer;
  end;

  TSMAlg17 = record
    Loaded: Boolean;
    Root: string;
    StabilityIncrease: array of Double;   { 9261, [R*441+S*21+D] }
    StabilityCases: array of Integer;     { 9261 }
    Recall: array of Integer;             { 9261 }
    RecallCases: array of Integer;        { 9261 }
    FirstInterval: array of Double;       { 15876, [R*441+S*21+V], V=0..35 }
    ForgettingCurve: array of Double;     { 36 }
    DifficultyDistribution: array of Double; { 10 }
    SleepRecall: array of Byte;           { 5000 }
    SleepRecallCases: array of Byte;      { 2500 }
  end;

var
  { LoadAlg17 填这个；ScheduleNext 默认用它。多线程下请自己保护。 }
  Alg17: TSMAlg17;

{ 把 <Root>\alg17\*.dat（或直接 <Root>\*.dat）读进 Alg17。
  返回 False 表示关键文件缺失/尺寸不对；Report 里逐文件写一行说明。 }
function LoadAlg17(const Root: string; out Report: TStringList): Boolean;

{ 按原版算法算下一次复习。
  State.Reps 是「已经发生过的重复次数」（0 = 从没复习过）。
  返回 False 只在参数非法时（Interval<0 等）。Explain 是 ASCII 可读轨迹。 }
function ScheduleNext(const State: TSMItemState; Grade: TSMGrade;
  out NewState: TSMItemState; out Explain: string): Boolean;

{ 便捷函数：直接吃一条 118 字节 ElementInfo 记录，写回新记录。
  只改 +16/+28/+34/+48 之外不动；内部用 smsched 的偏移常量。 }
function ScheduleNextRecord(const Rec: TBytes; Grade: TSMGrade;
  out NewRec: TBytes; out Explain: string): Boolean;

{ 评分 → A-Factor 乘子 F(grade)，实测拟合值。 }
function AFGradeFactor(Grade: TSMGrade): Double;

{ AF ↔ 难度索引（0..19）。AF 越大越容易 → D 索引越小。 }
function AFToDifficultyIndex(AF: Double): Integer;

{ 稳定性（天）→ S 索引 0..19（SM-20 公式，sm20.exe FUN_00cf7330）。 }
function StabilityToIndex(S: Double): Integer;

{ 评分 → 检索概率 R（SM-18 硬编码映射）。 }
function GradeToRetrievability(Grade: TSMGrade): Double;

{ 查 StabilityIncrease 矩阵；越界或为 0 时返回 False。 }
function LookupSInc(RIdx, SIdx, DIdx: Integer; out SInc: Double): Boolean;

{ 查 FirstInterval（lapse interval）矩阵；未解出第三维语义，暂按 V=0。 }
function LookupFirstInterval(RIdx, SIdx: Integer; out Days: Double): Boolean;

implementation

uses
  Math, smsched;

const
  { 实测的 A-Factor 修正乘子（见单元头），索引 Ord(grade) = 1..5。

    2026-12-01：从 9 位改成 13 位有效数字。
    上一版只存 9 位，导致 Pass 档 AF 复算差 1.28e-9，超出 1e-9 验收线。
    换成下面这组 13 位值后，三档的偏差降到 6e-14 / 1.1e-13 / 1.4e-13
    （Real48 量化底噪），Great 3.3e-11、Bad 2.5e-14。

    反解方法：由实测 AF' = 1.2 + (AF_old - 1.2) * F(grade) 解出
      F = (AF' - 1.2) / (AF_old - 1.2)
    四组实测（AF_old = 3.92）见 ITEM_SCHEDULING_REPORT.md §2.2。 }
  AF_FACTOR: array[1..5] of Double = (
    0.1500000000000,   { gBad  = 1 }
    0.2791217290000,   { gFail = 2  —— 未实测，F(1)..F(3) 线性内插，TODO 复测 }
    0.4082434574716,   { gPass = 3 }
    0.5100460643000,   { gGood = 4 }
    1.0017485199886    { gBright = 5 }
  );

procedure Need(const Cond: Boolean; const Msg: string);
begin
  if not Cond then
    raise Exception.Create('smitem: ' + Msg);
end;

function FpReadFile(const Path: string; out Data: TBytes): Boolean;
var
  F: TFileStream;
begin
  Result := False;
  Data := nil;
  if not FileExists(Path) then
    Exit;
  F := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Data, F.Size);
    if F.Size > 0 then
      F.ReadBuffer(Data[0], F.Size);
    Result := True;
  finally
    F.Free;
  end;
end;

function DecodeDoubles(const Data: TBytes; out V: array of Double): Boolean;
var
  i, n: Integer;
begin
  n := Length(Data) div SizeOf(Double);
  Result := (Length(V) = n) and (n > 0);
  if not Result then
    Exit;
  for i := 0 to n - 1 do
    Move(Data[i * SizeOf(Double)], V[i], SizeOf(Double));
end;

function DecodeInts(const Data: TBytes; out V: array of Integer): Boolean;
var
  i, n: Integer;
begin
  n := Length(Data) div SizeOf(Integer);
  Result := (Length(V) = n) and (n > 0);
  if not Result then
    Exit;
  for i := 0 to n - 1 do
    Move(Data[i * SizeOf(Integer)], V[i], SizeOf(Integer));
end;

function MatPath(const Root, Name: string): string;
var
  P: string;
begin
  P := IncludeTrailingPathDelimiter(Root) + 'alg17' + PathDelim + Name;
  if FileExists(P) then
    Exit(P);
  Result := IncludeTrailingPathDelimiter(Root) + Name;
end;

function LoadAlg17(const Root: string; out Report: TStringList): Boolean;
var
  Data: TBytes;
  ok: Boolean;
  p: string;
begin
  Alg17.Loaded := False;
  Alg17.Root := Root;
  if Report = nil then
    Report := TStringList.Create;
  SetLength(Alg17.StabilityIncrease, SMITEM_MATRIX_CELLS);
  SetLength(Alg17.StabilityCases, SMITEM_MATRIX_CELLS);
  SetLength(Alg17.Recall, SMITEM_MATRIX_CELLS);
  SetLength(Alg17.RecallCases, SMITEM_MATRIX_CELLS);
  SetLength(Alg17.FirstInterval, SMITEM_FIRST_CELLS);
  SetLength(Alg17.ForgettingCurve, SMITEM_FORGET_CURVE_N);
  SetLength(Alg17.DifficultyDistribution, SMITEM_DIFF_DIST_N);
  SetLength(Alg17.SleepRecall, 5000);
  SetLength(Alg17.SleepRecallCases, 2500);

  Result := True;
  ok := True;

  p := MatPath(Root, 'StabilityIncrease.dat');
  if FpReadFile(p, Data) and (Length(Data) = SMITEM_MATRIX_CELLS * 8)
     and DecodeDoubles(Data, Alg17.StabilityIncrease) then
    Report.Add(Format('StabilityIncrease.dat  OK  %d cells = 21^3', [SMITEM_MATRIX_CELLS]))
  else
  begin
    Report.Add('StabilityIncrease.dat  MISSING or bad size (want 74088)');
    ok := False;
  end;

  p := MatPath(Root, 'StabilityIncreaseCases.dat');
  if FpReadFile(p, Data) and DecodeInts(Data, Alg17.StabilityCases) then
    Report.Add('StabilityIncreaseCases.dat  OK  9261 int32')
  else
    Report.Add('StabilityIncreaseCases.dat  MISSING');

  p := MatPath(Root, 'Recall.dat');
  if FpReadFile(p, Data) and DecodeInts(Data, Alg17.Recall) then
    Report.Add('Recall.dat  OK  9261 int32')
  else
    Report.Add('Recall.dat  MISSING');

  p := MatPath(Root, 'RecallCases.dat');
  if FpReadFile(p, Data) and DecodeInts(Data, Alg17.RecallCases) then
    Report.Add('RecallCases.dat  OK  9261 int32')
  else
    Report.Add('RecallCases.dat  MISSING');

  p := MatPath(Root, 'FirstInterval.dat');
  if FpReadFile(p, Data) and (Length(Data) = SMITEM_FIRST_CELLS * 8)
     and DecodeDoubles(Data, Alg17.FirstInterval) then
    Report.Add('FirstInterval.dat  OK  15876 doubles = 21*21*36 (lapse interval)')
  else
  begin
    Report.Add('FirstInterval.dat  MISSING or bad size (want 127008)');
    ok := False;
  end;

  p := MatPath(Root, 'ForgettingCurve.dat');
  if FpReadFile(p, Data) and DecodeDoubles(Data, Alg17.ForgettingCurve) then
    Report.Add('ForgettingCurve.dat  OK  36 doubles')
  else
    Report.Add('ForgettingCurve.dat  MISSING');

  p := MatPath(Root, 'DifficultyDistribution.dat');
  if FpReadFile(p, Data) and DecodeDoubles(Data, Alg17.DifficultyDistribution) then
    Report.Add('DifficultyDistribution.dat  OK  10 doubles')
  else
    Report.Add('DifficultyDistribution.dat  MISSING');

  p := MatPath(Root, 'SleepRecall.dat');
  if FpReadFile(p, Data) then
  begin
    SetLength(Alg17.SleepRecall, Length(Data));
    if Length(Data) > 0 then
      Move(Data[0], Alg17.SleepRecall[0], Length(Data));
    Report.Add(Format('SleepRecall.dat  OK  %d bytes', [Length(Data)]));
  end
  else
    Report.Add('SleepRecall.dat  MISSING');

  p := MatPath(Root, 'SleepRecallCases.dat');
  if FpReadFile(p, Data) then
  begin
    SetLength(Alg17.SleepRecallCases, Length(Data));
    if Length(Data) > 0 then
      Move(Data[0], Alg17.SleepRecallCases[0], Length(Data));
    Report.Add(Format('SleepRecallCases.dat  OK  %d bytes', [Length(Data)]));
  end
  else
    Report.Add('SleepRecallCases.dat  MISSING');

  Alg17.Loaded := ok;
  Result := ok;
end;

function AFGradeFactor(Grade: TSMGrade): Double;
begin
  Result := AF_FACTOR[Ord(Grade)];
end;

function ClampF(v, lo, hi: Double): Double;
begin
  if v < lo then
    Result := lo
  else if v > hi then
    Result := hi
  else
    Result := v;
end;

function AFToDifficultyIndex(AF: Double): Integer;
var
  D: Double;
begin
  { AP/SM-17 文档：难度 0..1 大致对应 A-Factor 10.0 .. 1.1。
    这里按对数内插：D = 1 - ln(AF/1.1)/ln(10/1.1)，再落 20 档。 }
  if AF <= 1.1 then
    D := 1.0
  else if AF >= 10.0 then
    D := 0.0
  else
    D := 1.0 - Ln(AF / 1.1) / Ln(10.0 / 1.1);
  Result := Trunc(D * 19.0 + 0.5);
  if Result < 0 then Result := 0;
  if Result > 19 then Result := 19;
end;

function StabilityToIndex(S: Double): Integer;
var
  X: Double;
begin
  { sm20.exe FUN_00cf7330: floor((S-2)^(1/2.904))+1，钳到 1..20；
    这里换成 0-based 0..19。S<=2 时落到 0。 }
  if S <= 2.0 then
    Result := 0
  else
  begin
    X := Power(S - 2.0, 1.0 / SMITEM_STAB_POWER);
    Result := Trunc(X);
    if Result < 0 then Result := 0;
    if Result > 19 then Result := 19;
  end;
end;

function GradeToRetrievability(Grade: TSMGrade): Double;
begin
  { SM-18 流程里的硬编码映射（报告引用）：0→0.0, 3→0.9, 5→0.99。
    grade 2 官方没给，取 0.45（在 0 和 0.9 之间按序内插）。 }
  case Grade of
    gBad:    Result := 0.00;
    gFail:   Result := 0.45;
    gPass:   Result := 0.90;
    gGood:   Result := 0.95;
    gBright: Result := 0.99;
  else
    Result := 0.90;
  end;
end;

function LookupSInc(RIdx, SIdx, DIdx: Integer; out SInc: Double): Boolean;
var
  idx: Integer;
begin
  SInc := 0.0;
  Result := False;
  if not Alg17.Loaded then
    Exit;
  if (RIdx < 0) or (RIdx > 19) or (SIdx < 0) or (SIdx > 19) or
     (DIdx < 0) or (DIdx > 19) then
    Exit;
  idx := RIdx * SMITEM_STRIDE_R + SIdx * SMITEM_STRIDE_S + DIdx;
  if (idx < 0) or (idx > High(Alg17.StabilityIncrease)) then
    Exit;
  SInc := Alg17.StabilityIncrease[idx];
  Result := SInc > 0.0;
end;

function LookupFirstInterval(RIdx, SIdx: Integer; out Days: Double): Boolean;
var
  idx: Integer;
begin
  Days := 0.0;
  Result := False;
  if not Alg17.Loaded then
    Exit;
  if (RIdx < 0) or (RIdx > 19) or (SIdx < 0) or (SIdx > 19) then
    Exit;
  idx := RIdx * SMITEM_STRIDE_R + SIdx * SMITEM_STRIDE_S;  { V = 0 }
  if (idx < 0) or (idx > High(Alg17.FirstInterval)) then
    Exit;
  Days := Alg17.FirstInterval[idx];
  Result := Days > 0.0;
end;

function ScheduleNext(const State: TSMItemState; Grade: TSMGrade;
  out NewState: TSMItemState; out Explain: string): Boolean;
var
  sOld, sNew, sInc, rFrac, kFI, dFrac: Double;
  rIdx, sIdx, dIdx: Integer;
  fi: Integer;
  isLapse: Boolean;
  lapseDays: Double;
  lines: TStringList;
begin
  NewState := State;
  Result := False;
  Explain := '';

  if (State.Interval < 0.0) or (State.AF <> State.AF) then
  begin
    Explain := 'bad state: interval<0 or AF=NaN';
    Exit;
  end;

  fi := State.ForgettingIndex;
  if (fi < 0) or (fi > 50) then
    fi := 10;

  { FI=10 时 kFI=1，即 Int = S * SInc；一般情形 Int = S*SInc*kFI。 }
  kFI := Ln(1.0 - fi / 100.0) / Ln(0.9);
  if kFI <= 0.0 then
    kFI := 1.0;

  lines := TStringList.Create;
  try
    lines.Add(Format('state: reps=%d interval=%.6g AF=%.6g FI=%d',
      [State.Reps, State.Interval, State.AF, fi]));

    if State.Interval > 0.0 then
      sOld := State.Interval / kFI
    else
      sOld := 1.0;

    isLapse := (Grade = gBad) or (Grade = gFail);

    if isLapse then
    begin
      { 失误：原版走 FirstInterval（lapse interval matrix）。
        本单元在矩阵全 0 时退化为「间隔回 1 天」。 }
      rIdx := 0;
      sIdx := StabilityToIndex(sOld);
      if LookupFirstInterval(rIdx, sIdx, lapseDays) then
        lines.Add(Format('lapse: FirstInterval[R=%d,S=%d]=%.6g days',
          [rIdx, sIdx, lapseDays]))
      else
      begin
        lapseDays := 1.0;
        lines.Add('lapse: FirstInterval empty -> fallback 1 day');
      end;
      NewState.Interval := lapseDays;
      NewState.Reps := State.Reps + 1;
    end
    else
    begin
      { 通过：S_new = S_old * SInc[D,S,R]；Int = S_new * kFI }
      rFrac := GradeToRetrievability(Grade);
      rIdx := Trunc(rFrac * 19.0 + 0.5);
      if rIdx < 0 then rIdx := 0;
      if rIdx > 19 then rIdx := 19;
      sIdx := StabilityToIndex(sOld);
      dIdx := AFToDifficultyIndex(State.AF);

      if LookupSInc(rIdx, sIdx, dIdx, sInc) then
        lines.Add(Format('SInc[R=%d,S=%d,D=%d]=%.9g (matrix)', [rIdx, sIdx, dIdx, sInc]))
      else
      begin
        sInc := 1.0;
        lines.Add(Format('SInc[R=%d,S=%d,D=%d] empty -> fallback 1.0', [rIdx, sIdx, dIdx]));
      end;

      sNew := sOld * sInc;
      NewState.Interval := sNew * kFI;
      NewState.Reps := State.Reps + 1;
      lines.Add(Format('S_old=%.6g  S_new=%.6g  kFI=%.6g', [sOld, sNew, kFI]));
    end;

    { 新 interval 下限 1 天；上限 36500（与原版 UI 接受范围一致）。 }
    if NewState.Interval < 1.0 then
      NewState.Interval := 1.0;
    if NewState.Interval > 36500.0 then
      NewState.Interval := 36500.0;
    NewState.Interval := Int(NewState.Interval + 0.5);   { 原版 interval 存整数 }

    { A-Factor：实测 AF' = 1.2 + (AF - 1.2) * F(grade) }
    if State.AF > 0.0 then
      NewState.AF := SMITEM_AF_MIN + (State.AF - SMITEM_AF_MIN) * AFGradeFactor(Grade)
    else
      NewState.AF := SMITEM_AF_MIN + (SMITEM_AF_MAX - SMITEM_AF_MIN) * AFGradeFactor(Grade);
    NewState.AF := ClampF(NewState.AF, SMITEM_AF_MIN, SMITEM_AF_MAX);
    lines.Add(Format('AF: %.9g -> %.9g (F(%d)=%.6g)',
      [State.AF, NewState.AF, Ord(Grade), AFGradeFactor(Grade)]));

    NewState.ForgettingIndex := fi;
    Explain := lines.Text;
    Result := True;
  finally
    lines.Free;
  end;
end;

function ScheduleNextRecord(const Rec: TBytes; Grade: TSMGrade;
  out NewRec: TBytes; out Explain: string): Boolean;
var
  st, ns: TSMItemState;
  si: TSMSchedInfo;
begin
  Result := False;
  NewRec := nil;
  if Length(Rec) <> SM_ELEMENT_SIZE then
  begin
    Explain := Format('bad record length %d (want %d)', [Length(Rec), SM_ELEMENT_SIZE]);
    Exit;
  end;
  si := ReadSchedInfo(Rec);
  st.Reps := si.Reps;
  st.Interval := si.Interval;
  st.AF := si.AF;
  st.ForgettingIndex := si.ForgettingIndex;
  if not ScheduleNext(st, Grade, ns, Explain) then
    Exit;
  si.Reps := ns.Reps;
  si.Interval := ns.Interval;
  si.AF := ns.AF;
  si.ForgettingIndex := ns.ForgettingIndex;
  NewRec := WriteSchedInfo(Rec, si);
  Result := True;
end;

end.
