unit smfsrs;
{ FSRS-6 调度核心（Free Spaced Repetition Scheduler，第 6 代公式）。

  ── 公式来源 ───────────────────────────────────────────────────────────
  py-fsrs 6.3.4（pip install fsrs，https://github.com/open-spaced-repetition/py-fsrs）
  site-packages/fsrs/scheduler.py 的 Scheduler 类。实测安装版本 6.3.4：

      DEFAULT_PARAMETERS = (0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334,
                            3.0194, 0.001, 1.8722, 0.1666, 0.796, 1.4835,
                            0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425,
                            0.0912, 0.0658, 0.1542)

  这是 FSRS-6 的 21 个权重。FSRS-5 只有 19 个（w0..w18）并把遗忘曲线的
  衰减写死成 0.5；FSRS-6 把衰减变成可训练参数 w[20]=0.1542，同时补上
  w[17]/w[18]/w[19] 三个短时记忆参数。

  ── 逐条对应 py-fsrs ──────────────────────────────────────────────────
    DECAY  = -w[20]                              (self._DECAY)
    FACTOR = 0.9^(1/DECAY) - 1                   (self._FACTOR)

    初始稳定性   S0(G) = clamp(w[G-1], 0.001, inf)        G = 1..4
    初始难度     D0(G) = clamp(w[4] - e^(w[5]*(G-1)) + 1, 1, 10)

    可提取性     R(t,S) = (1 + FACTOR * t / S) ^ DECAY     t、S 单位=天

    难度更新     dD   = -w[6] * (G-3)
                 D'   = D + (10 - D)/9 * dD
                 D''  = w[7] * D0(4)[未截断] + (1-w[7]) * D'
                 Dnew = clamp(D'', 1, 10)

    记得的稳定性 S' = S * (1 + e^w[8] * (11-D) * S^(-w[9])
                              * (e^((1-R)*w[10]) - 1)
                              * (G=Hard ? w[15] : 1)
                              * (G=Easy ? w[16] : 1))

    遗忘的稳定性 S_long  = w[11] * D^(-w[12]) * ((S+1)^w[13] - 1) * e^((1-R)*w[14])
                 S_short = S / e^(w[17]*w[18])
                 S'      = min(S_long, S_short)            （G = Again）

    短时（同一天再复习，elapsed < 1 天）
                 S' = S * e^(w[17]*(G-3+w[18])) * S^(-w[19])
                      G>=2 时该倍率下限 1.0

    下次间隔     I = S / FACTOR * (R_target^(1/DECAY) - 1)
                 取整到整天，clamp 到 [1, 36500]

  ── 与 SM-19 的关系 ───────────────────────────────────────────────────
  本单元纯计算，不碰文件。SM-19 的字段桥接在 smsched.pas：
  AF ↔ difficulty，interval ↔ 隐含的 stability。

  ── 数值说明 ───────────────────────────────────────────────────────────
  FSRS 的参数是拟合出来的小数，本身不要求位级精确，所以这里正常用
  Exp / Ln / Power。与 py-fsrs 的交叉验证见 SelfTest。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, DateUtils;

type
  { 一张卡的 FSRS 记忆状态。Valid=False 表示还没初始化过（新元素）。 }
  TFSRSState = record
    Stability: Double;      { 记忆稳定性 S，单位天 }
    Difficulty: Double;     { 难度 D，1.0 ~ 10.0 }
    LastReview: TDateTime;  { 上次复习时间；0 = 未知 }
    Reps: Integer;          { 累计复习次数 }
    Lapses: Integer;        { 遗忘次数（Again 的次数） }
    Valid: Boolean;         { False = 还没初始化过 }
  end;

  { 四档评分，顺序固定：Again < Hard < Good < Easy（≈ SM 的 Bad/Fail/Pass/Good） }
  TFSRSGrade = (gAgain, gHard, gGood, gEasy);

  TFSRSWeights = array of Double;

const
  FSRS_PARAM_COUNT = 21;

  { py-fsrs 的同名常量 }
  STABILITY_MIN = 0.001;
  MIN_DIFFICULTY = 1.0;
  MAX_DIFFICULTY = 10.0;
  MAX_INTERVAL_DAYS = 36500.0;
  DESIRED_RETENTION = 0.9;

  { FSRS-6 官方默认参数（21 个），来源见单元头。
    FPC 的浮点常量默认是 Single，所以 SelfTest 会把 21 个值按 %.17g 打出来，
    由 python 侧逐位比对，确认没有被降精度。 }
  FSRS6_DEFAULT_W: array[0..20] of Double = (
    0.212,    { w0  S0(Again) }
    1.2931,   { w1  S0(Hard)  }
    2.3065,   { w2  S0(Good)  }
    8.2956,   { w3  S0(Easy)  }
    6.4133,   { w4  初始难度基值 }
    0.8334,   { w5  初始难度指数 }
    3.0194,   { w6  难度更新步长 }
    0.001,    { w7  难度均值回归权重 }
    1.8722,   { w8  稳定性增长基数 }
    0.1666,   { w9  稳定性衰减指数 }
    0.796,    { w10 可提取性灵敏度 }
    1.4835,   { w11 遗忘稳定性基数 }
    0.0614,   { w12 遗忘稳定性难度指数 }
    0.2629,   { w13 遗忘稳定性 S 指数 }
    1.6483,   { w14 遗忘稳定性 R 指数 }
    0.6014,   { w15 Hard 惩罚 }
    1.8729,   { w16 Easy 奖励 }
    0.5425,   { w17 短时稳定性基数 }
    0.0912,   { w18 短时偏移 }
    0.0658,   { w19 短时稳定性衰减 }
    0.1542    { w20 遗忘曲线衰减指数（DECAY = -w20） }
  );

{ 21 个默认权重，动态数组形态，方便直接喂给 `const W: array of Double` }
function DefaultWeights: TFSRSWeights;

{ 评分序号 1..4（w[0..3] 的下标 = rating-1） }
function FsrsRating(Grade: TFSRSGrade): Integer;
function GradeName(Grade: TFSRSGrade): string;

{ DECAY / FACTOR（由 w[20] 导出） }
function FsrsDecay(const W: array of Double): Double;
function FsrsFactor(const W: array of Double): Double;

function FsrsClampStability(S: Double): Double;
function FsrsClampDifficulty(D: Double): Double;

{ 初始（第一次复习）。When=0 表示时间未知，由调用方补。 }
function FsrsInitial(Grade: TFSRSGrade; const W: array of Double;
  When: TDateTime = 0): TFSRSState;

{ 一次复习。ElapsedDays = 距上次复习的天数（可带小数，<1 = 当天再复习）。
  State.Valid=False 时退化成 FsrsInitial。 }
function FsrsReview(const State: TFSRSState; ElapsedDays: Double;
  Grade: TFSRSGrade; const W: array of Double): TFSRSState;

{ 当前可提取性（0~1）。t<=0 返回 1；State 无效返回 0。
  这一版用 FSRS6_DEFAULT_W（正常情况就是它）；要自定义权重用下面那个。 }
function FsrsRetrievability(const State: TFSRSState; ElapsedDays: Double): Double;

{ 同上，显式给权重 }
function FsrsRetrievabilityW(const State: TFSRSState; ElapsedDays: Double;
  const W: array of Double): Double;

{ 下次间隔（天，未取整） }
function FsrsNextIntervalEx(const State: TFSRSState; const W: array of Double;
  DesiredRetention: Double = DESIRED_RETENTION): Double;

{ 下次间隔（天，取整到整天并 clamp 到 [1,36500]）—— 真正写进字段的值 }
function FsrsNextInterval(const State: TFSRSState; const W: array of Double;
  DesiredRetention: Double = DESIRED_RETENTION): Double;

{ 反函数：已知间隔（天）反推 stability，用来从 SM 的 interval 字段恢复 S。
  I = S/FACTOR*(R^(1/DECAY)-1)  =>  S = I*FACTOR/(R^(1/DECAY)-1) }
function FsrsIntervalToStability(IntervalDays: Double;
  const W: array of Double; DesiredRetention: Double = DESIRED_RETENTION): Double;

{ 数值是否可写回 }
function FsrsStateOk(const State: TFSRSState): Boolean;

{ 用 stability/difficulty 拼一个已初始化的状态（自测与桥接层都用得上） }
function FsrsStateOfStability(S, D: Double): TFSRSState;

{ 自测：默认参数精度、对照 py-fsrs 6.3.4 的实测向量、单调性、遗忘曲线、
  间隔往返、边界。全部通过返回 True，Report 全是 ASCII。 }
function SelfTest(out Report: TStringList): Boolean;

implementation

function DefaultWeights: TFSRSWeights;
var
  i: Integer;
begin
  Result := nil;
  SetLength(Result, FSRS_PARAM_COUNT);
  for i := 0 to FSRS_PARAM_COUNT - 1 do
    Result[i] := FSRS6_DEFAULT_W[i];
end;

function FsrsRating(Grade: TFSRSGrade): Integer;
begin
  Result := Ord(Grade) + 1;
end;

function GradeName(Grade: TFSRSGrade): string;
begin
  case Grade of
    gAgain: Result := 'Again';
    gHard:  Result := 'Hard';
    gGood:  Result := 'Good';
    gEasy:  Result := 'Easy';
  else
    Result := '?';
  end;
end;

function FsrsDecay(const W: array of Double): Double;
begin
  Result := -W[20];
end;

function FsrsFactor(const W: array of Double): Double;
var
  d: Double;
begin
  d := FsrsDecay(W);
  { 0.9^(1/d)，d 为负 }
  Result := Exp((1.0 / d) * Ln(DESIRED_RETENTION)) - 1.0;
end;

function FsrsClampStability(S: Double): Double;
begin
  if S <> S then
    Exit(STABILITY_MIN);
  if S < STABILITY_MIN then
    Result := STABILITY_MIN
  else
    Result := S;
end;

function FsrsClampDifficulty(D: Double): Double;
begin
  if D <> D then
    Exit(MIN_DIFFICULTY);
  if D < MIN_DIFFICULTY then
    Result := MIN_DIFFICULTY
  else if D > MAX_DIFFICULTY then
    Result := MAX_DIFFICULTY
  else
    Result := D;
end;

{ D0(G) = w4 - e^(w5*(G-1)) + 1；raw 版不截断（难度均值回归的 arg1 用它） }
function FsrsInitialDifficultyRaw(Grade: TFSRSGrade;
  const W: array of Double): Double;
begin
  Result := W[4] - Exp(W[5] * (FsrsRating(Grade) - 1)) + 1.0;
end;

function FsrsInitialDifficulty(Grade: TFSRSGrade;
  const W: array of Double): Double;
begin
  Result := FsrsClampDifficulty(FsrsInitialDifficultyRaw(Grade, W));
end;

function FsrsInitial(Grade: TFSRSGrade; const W: array of Double;
  When: TDateTime): TFSRSState;
begin
  Result.Stability := FsrsClampStability(W[FsrsRating(Grade) - 1]);
  Result.Difficulty := FsrsInitialDifficulty(Grade, W);
  Result.LastReview := When;
  Result.Reps := 1;
  if Grade = gAgain then
    Result.Lapses := 1
  else
    Result.Lapses := 0;
  Result.Valid := True;
end;

function FsrsRetrievabilityW(const State: TFSRSState; ElapsedDays: Double;
  const W: array of Double): Double;
var
  t, f, d: Double;
begin
  if (not State.Valid) or (State.Stability <= 0.0) then
    Exit(0.0);
  t := ElapsedDays;
  if t < 0.0 then
    t := 0.0;
  f := FsrsFactor(W);
  d := FsrsDecay(W);
  Result := Power(1.0 + f * t / State.Stability, d);
end;

function FsrsRetrievability(const State: TFSRSState;
  ElapsedDays: Double): Double;
begin
  Result := FsrsRetrievabilityW(State, ElapsedDays, FSRS6_DEFAULT_W);
end;

function FsrsNextDifficulty(D: Double; Grade: TFSRSGrade;
  const W: array of Double): Double;
var
  d0easy, delta, dprime, reverted: Double;
begin
  d0easy := FsrsInitialDifficultyRaw(gEasy, W);       { 未截断的 D0(4) }
  delta := -(W[6] * (FsrsRating(Grade) - 3));
  dprime := D + (10.0 - D) * delta / 9.0;
  reverted := W[7] * d0easy + (1.0 - W[7]) * dprime;
  Result := FsrsClampDifficulty(reverted);
end;

{ 记住时的稳定性增长 }
function FsrsNextRecallStability(D, S, R: Double; Grade: TFSRSGrade;
  const W: array of Double): Double;
var
  hardPenalty, easyBonus, growth: Double;
begin
  if Grade = gHard then
    hardPenalty := W[15]
  else
    hardPenalty := 1.0;
  if Grade = gEasy then
    easyBonus := W[16]
  else
    easyBonus := 1.0;
  growth := Exp(W[8]) * (11.0 - D) * Power(S, -W[9]) *
    (Exp((1.0 - R) * W[10]) - 1.0) * hardPenalty * easyBonus;
  Result := S * (1.0 + growth);
end;

{ 遗忘时的稳定性（Again）：长期曲线与短时上限取小 }
function FsrsNextForgetStability(D, S, R: Double;
  const W: array of Double): Double;
var
  longTerm, shortTerm: Double;
begin
  longTerm := W[11] * Power(D, -W[12]) * (Power(S + 1.0, W[13]) - 1.0) *
    Exp((1.0 - R) * W[14]);
  shortTerm := S / Exp(W[17] * W[18]);
  if longTerm < shortTerm then
    Result := longTerm
  else
    Result := shortTerm;
end;

{ 同一天内的短时稳定性 }
function FsrsShortTermStability(S: Double; Grade: TFSRSGrade;
  const W: array of Double): Double;
var
  increase: Double;
begin
  increase := Exp(W[17] * (FsrsRating(Grade) - 3 + W[18])) * Power(S, -W[19]);
  if (Grade <> gAgain) and (increase < 1.0) then
    increase := 1.0;
  Result := S * increase;
end;

function FsrsReview(const State: TFSRSState; ElapsedDays: Double;
  Grade: TFSRSGrade; const W: array of Double): TFSRSState;
var
  s, d, r: Double;
begin
  if not State.Valid then
    Exit(FsrsInitial(Grade, W, State.LastReview));

  s := State.Stability;
  d := State.Difficulty;
  r := FsrsRetrievabilityW(State, ElapsedDays, W);

  if ElapsedDays < 1.0 then
    s := FsrsShortTermStability(s, Grade, W)
  else if Grade = gAgain then
    s := FsrsNextForgetStability(d, s, r, W)
  else
    s := FsrsNextRecallStability(d, s, r, Grade, W);

  Result.Stability := FsrsClampStability(s);
  Result.Difficulty := FsrsNextDifficulty(d, Grade, W);
  Result.LastReview := State.LastReview;
  Result.Reps := State.Reps + 1;
  if Grade = gAgain then
    Result.Lapses := State.Lapses + 1
  else
    Result.Lapses := State.Lapses;
  Result.Valid := True;
end;

function FsrsNextIntervalEx(const State: TFSRSState; const W: array of Double;
  DesiredRetention: Double): Double;
var
  f, d: Double;
begin
  if (not State.Valid) or (State.Stability <= 0.0) then
    Exit(1.0);
  f := FsrsFactor(W);
  d := FsrsDecay(W);
  Result := (State.Stability / f) * (Power(DesiredRetention, 1.0 / d) - 1.0);
end;

function FsrsNextInterval(const State: TFSRSState; const W: array of Double;
  DesiredRetention: Double): Double;
var
  iv: Double;
begin
  iv := FsrsNextIntervalEx(State, W, DesiredRetention);
  if iv <> iv then
    Exit(1.0);
  iv := Round(iv);
  if iv < 1.0 then
    iv := 1.0;
  if iv > MAX_INTERVAL_DAYS then
    iv := MAX_INTERVAL_DAYS;
  Result := iv;
end;

function FsrsIntervalToStability(IntervalDays: Double;
  const W: array of Double; DesiredRetention: Double): Double;
var
  f, d, k: Double;
begin
  if IntervalDays <= 0.0 then
    Exit(0.0);
  f := FsrsFactor(W);
  d := FsrsDecay(W);
  k := Power(DesiredRetention, 1.0 / d) - 1.0;
  if k <= 0.0 then
    Exit(0.0);
  Result := FsrsClampStability(IntervalDays * f / k);
end;

function FsrsStateOk(const State: TFSRSState): Boolean;
begin
  Result := State.Valid and (State.Stability = State.Stability) and
    (State.Difficulty = State.Difficulty) and
    (State.Stability >= STABILITY_MIN) and
    (State.Difficulty >= MIN_DIFFICULTY) and
    (State.Difficulty <= MAX_DIFFICULTY) and
    (State.Reps >= 0) and (State.Lapses >= 0);
end;

function FsrsStateOfStability(S, D: Double): TFSRSState;
begin
  Result.Stability := FsrsClampStability(S);
  Result.Difficulty := FsrsClampDifficulty(D);
  Result.LastReview := 0.0;
  Result.Reps := 1;
  Result.Lapses := 0;
  Result.Valid := True;
end;

{ ================================================================ 自测 }

type
  { 一条对照向量：py-fsrs 6.3.4 实测（learning_steps 为空，无 fuzz） }
  TRefCase = record
    Seq: Integer;       { 第几个序列 }
    Days: Double;       { 距上次复习的天数 }
    Grade: TFSRSGrade;
    WantS: Double;
    WantD: Double;
    WantI: Double;
  end;

const
  { 下面三组数字是 py-fsrs 6.3.4 跑出来的，见 testfsrs 的交叉验证。
    WantI = 取整后的间隔（FSRS 自己就是这么排的）。 }
  REF_CASES: array[0..13] of TRefCase = (
    { seq 1: Good, +3 Good, +10 Good, +30 Good }
    (Seq: 1; Days: 0;  Grade: gGood;  WantS: 2.3065;           WantD: 2.1181039705; WantI: 2),
    (Seq: 1; Days: 3;  Grade: gGood;  WantS: 13.8269036944;    WantD: 2.1112142358; WantI: 14),
    (Seq: 1; Days: 10; Grade: gGood;  WantS: 47.4520337285;    WantD: 2.1043313908; WantI: 47),
    (Seq: 1; Days: 30; Grade: gGood;  WantS: 132.1682132003;   WantD: 2.0974554288; WantI: 132),
    { seq 2: Again, +1 Good, +4 Easy }
    (Seq: 2; Days: 0;  Grade: gAgain; WantS: 0.212;            WantD: 6.4133;       WantI: 1),
    (Seq: 2; Days: 1;  Grade: gGood;  WantS: 1.8867876195;     WantD: 6.4021150693; WantI: 2),
    (Seq: 2; Days: 4;  Grade: gEasy;  WantS: 14.7266601438;    WantD: 5.1850979562; WantI: 15),
    { seq 3: Easy, +10 Hard, +12 Hard }
    (Seq: 3; Days: 0;  Grade: gEasy;  WantS: 8.2956;           WantD: 1.0;          WantI: 8),
    (Seq: 3; Days: 10; Grade: gHard;  WantS: 29.8265273449;    WantD: 4.0106089693; WantI: 30),
    (Seq: 3; Days: 12; Grade: gHard;  WantS: 48.6181807481;    WantD: 6.0091914975; WantI: 49),
    { seq 4: Good, +2 Again, +2 Good }
    (Seq: 4; Days: 0;  Grade: gGood;  WantS: 2.3065;           WantD: 2.1181039705; WantI: 2),
    (Seq: 4; Days: 2;  Grade: gAgain; WantS: 0.6075801063;     WantD: 7.3945027413; WantI: 1),
    (Seq: 4; Days: 2;  Grade: gGood;  WantS: 3.2686240058;     WantD: 7.3823366078; WantI: 3),
    { 初始值：四档各自第一天（见下，seq5 抽了 Hard 一档做向量） }
    (Seq: 5; Days: 0;  Grade: gHard;  WantS: 1.2931;           WantD: 5.1121707056; WantI: 1)
  );

function SelfTest(out Report: TStringList): Boolean;
var
  fails: Integer;
  W: TFSRSWeights;
  i: Integer;
  st: TFSRSState;
  r: Double;

  procedure Fail(const Msg: string);
  begin
    Inc(fails);
    Report.Add('FAIL ' + Msg);
  end;

  procedure Ok(const Msg: string);
  begin
    Report.Add('ok   ' + Msg);
  end;

  { 相对容差比较 }
  procedure CheckClose(const What: string; Got, Want, Tol: Double);
  var
    err, den: Double;
  begin
    den := Abs(Want);
    if den < 1.0 then
      den := 1.0;
    err := Abs(Got - Want) / den;
    if err > Tol then
      Fail(Format('%s got %.12g want %.12g (rel %.3g > %.3g)',
        [What, Got, Want, err, Tol]))
    else
      Ok(Format('%s %.12g', [What, Got]));
  end;

  function RunSeq(Seq: Integer; out FinalS, FinalD: Double): Boolean;
  var
    j, k, step: Integer;
    s2: TFSRSState;
    days: Double;
    grade: TFSRSGrade;
    iv: Double;
  begin
    Result := True;
    FinalS := 0.0;
    FinalD := 0.0;
    s2.Valid := False;
    s2.Reps := 0;
    s2.Lapses := 0;
    s2.Stability := 0.0;
    s2.Difficulty := 0.0;
    s2.LastReview := 0.0;
    j := 0;
    while j <= High(REF_CASES) do
    begin
      if REF_CASES[j].Seq <> Seq then
      begin
        Inc(j);
        Continue;
      end;
      { 该序列是一段连续区间 [j .. k-1] }
      k := j;
      step := 0;
      while (k <= High(REF_CASES)) and (REF_CASES[k].Seq = Seq) do
      begin
        Inc(step);
        days := REF_CASES[k].Days;
        grade := REF_CASES[k].Grade;
        if step = 1 then
          s2 := FsrsInitial(grade, W, 0.0)      { 序列第一次复习 }
        else
          s2 := FsrsReview(s2, days, grade, W);
        iv := FsrsNextInterval(s2, W);
        if Abs(s2.Stability - REF_CASES[k].WantS) / REF_CASES[k].WantS > 1e-6 then
        begin
          Fail(Format('seq%d step%d S got %.10f want %.10f',
            [Seq, step, s2.Stability, REF_CASES[k].WantS]));
          Result := False;
        end;
        if Abs(s2.Difficulty - REF_CASES[k].WantD) > 1e-6 then
        begin
          Fail(Format('seq%d step%d D got %.10f want %.10f',
            [Seq, step, s2.Difficulty, REF_CASES[k].WantD]));
          Result := False;
        end;
        if Abs(iv - REF_CASES[k].WantI) > 0.5 then
        begin
          Fail(Format('seq%d step%d I got %.0f want %.0f',
            [Seq, step, iv, REF_CASES[k].WantI]));
          Result := False;
        end
        else
          Ok(Format('seq%d step%d  S=%.10f D=%.10f I=%.0f (matches py-fsrs)',
            [Seq, step, s2.Stability, s2.Difficulty, iv]));
        Inc(k);
      end;
      j := k;
    end;
    FinalS := s2.Stability;
    FinalD := s2.Difficulty;
  end;

var
  fs, fd: Double;
  a, b, c, d4: TFSRSState;
  prev, cur: Double;
  bad: Boolean;
  ivs: array[0..3] of Double;
begin
  Report.Clear;
  fails := 0;
  SetLength(W, FSRS_PARAM_COUNT);
  for i := 0 to FSRS_PARAM_COUNT - 1 do
    W[i] := FSRS6_DEFAULT_W[i];

  Report.Add('smfsrs: FSRS-6 core self test');
  Report.Add('  reference = py-fsrs 6.3.4 (fsrs/scheduler.py, DEFAULT_PARAMETERS)');
  Report.Add('');

  { 1. 参数精度：%.17g 打出来，python 侧逐位比对，防止被 FPC 降成 Single }
  Report.Add('-- weights (%.17g, for bit-exact cross check)');
  for i := 0 to FSRS_PARAM_COUNT - 1 do
    Report.Add(Format('  w[%2d] = %.17g', [i, W[i]]));
  Report.Add(Format('  DECAY  = %.17g', [FsrsDecay(W)]));
  Report.Add(Format('  FACTOR = %.17g   (py-fsrs: 0.98034649441347965)', [FsrsFactor(W)]));
  if Abs(FsrsFactor(W) - 0.98034649441347965) > 1e-12 then
    Fail(Format('FACTOR %.17g != py-fsrs 0.98034649441347965', [FsrsFactor(W)]))
  else
    Ok('FACTOR matches py-fsrs');
  Report.Add('');

  { 2. 对照 py-fsrs 的四条序列 }
  Report.Add('-- reference sequences (py-fsrs 6.3.4 vectors)');
  RunSeq(1, fs, fd);
  RunSeq(2, fs, fd);
  RunSeq(3, fs, fd);
  RunSeq(4, fs, fd);
  Report.Add('');

  { 3. 初始值单调：S0 递增、D0 递减 }
  Report.Add('-- initial ordering');
  a := FsrsInitial(gAgain, W);
  b := FsrsInitial(gHard, W);
  c := FsrsInitial(gGood, W);
  d4 := FsrsInitial(gEasy, W);
  if (a.Stability < b.Stability) and (b.Stability < c.Stability) and
     (c.Stability < d4.Stability) then
    Ok(Format('S0 Again<Hard<Good<Easy = %.4f < %.4f < %.4f < %.4f',
      [a.Stability, b.Stability, c.Stability, d4.Stability]))
  else
    Fail('S0 not monotone');
  if (a.Difficulty > b.Difficulty) and (b.Difficulty > c.Difficulty) and
     (c.Difficulty >= d4.Difficulty) then
    Ok(Format('D0 Again>Hard>Good>=Easy = %.4f > %.4f > %.4f >= %.4f',
      [a.Difficulty, b.Difficulty, c.Difficulty, d4.Difficulty]))
  else
    Fail('D0 not monotone');
  Report.Add('');

  { 4. 间隔单调：同一状态、同一天评分，Again < Hard < Good < Easy }
  Report.Add('-- interval monotonicity (same state, same day)');
  prev := -1.0;
  bad := False;
  for i := 0 to 3 do
  begin
    ivs[i] := FsrsNextInterval(
      FsrsReview(c, c.Stability, TFSRSGrade(i), W), W);
    if i > 0 then
      if ivs[i] <= prev then
        bad := True;
    prev := ivs[i];
  end;
  if bad then
    Fail(Format('intervals not increasing: %g %g %g %g',
      [ivs[0], ivs[1], ivs[2], ivs[3]]))
  else
    Ok(Format('Again=%g < Hard=%g < Good=%g < Easy=%g',
      [ivs[0], ivs[1], ivs[2], ivs[3]]));
  Report.Add('');

  { 5. 遗忘曲线：R(0)=1，R(t) 单调递减，R(S)=0.9 }
  Report.Add('-- forgetting curve');
  r := FsrsRetrievability(c, 0.0);
  CheckClose('R(t=0) = 1', r, 1.0, 1e-12);
  r := FsrsRetrievability(c, c.Stability);
  CheckClose('R(t=S) = 0.9', r, 0.9, 1e-9);
  prev := 1.0;
  bad := False;
  for i := 1 to 40 do
  begin
    cur := FsrsRetrievability(c, c.Stability * i / 10.0);
    if cur >= prev then
      bad := True;
    prev := cur;
  end;
  if bad then
    Fail('R(t) not strictly decreasing')
  else
    Ok(Format('R(t) strictly decreasing: R(0.5S)=%.6f R(1S)=%.6f R(5S)=%.6f R(10S)=%.6f',
      [FsrsRetrievability(c, 0.5 * c.Stability),
       FsrsRetrievability(c, c.Stability),
       FsrsRetrievability(c, 5.0 * c.Stability),
       FsrsRetrievability(c, 10.0 * c.Stability)]));
  Report.Add('');

  { 6. interval <-> stability 往返（这一条是 smsched 恢复状态的基础） }
  Report.Add('-- interval <-> stability round trip');
  bad := False;
  for i := 1 to 400 do
  begin
    r := i;                       { 间隔 1..400 天 }
    cur := FsrsIntervalToStability(r, W);
    prev := FsrsNextIntervalEx(FsrsStateOfStability(cur, c.Difficulty), W);
    if Abs(prev - r) > 0.51 then
    begin
      bad := True;
      if i <= 5 then
        Fail(Format('round trip I=%g -> S=%.6f -> I=%.3f', [r, cur, prev]));
    end;
  end;
  if bad then
    Fail('interval round trip failed')
  else
    Ok('I -> S -> I exact for I = 1..400 days');
  Report.Add('');

  { 7. 边界 }
  Report.Add('-- edge cases');
  a.Valid := False;
  b := FsrsReview(a, 5.0, gGood, W);
  if b.Valid and (Abs(b.Stability - W[2]) < 1e-12) and (b.Reps = 1) then
    Ok('invalid state degrades to initial (S=w2, reps=1)')
  else
    Fail('invalid state did not degrade to initial');
  b := FsrsReview(c, 0.0, gAgain, W);
  if b.Lapses = c.Lapses + 1 then
    Ok(Format('Again increments lapses (%d -> %d)', [c.Lapses, b.Lapses]))
  else
    Fail('lapses not incremented');
  if (Length(DefaultWeights) = 21) and
     (DefaultWeights[20] = FSRS6_DEFAULT_W[20]) and
     (Length(W) = FSRS_PARAM_COUNT) then
    Ok('DefaultWeights returns the 21 FSRS-6 values')
  else
    Fail('DefaultWeights wrong');
  if FsrsNextInterval(c, W, 0.99) < FsrsNextInterval(c, W, 0.80) then
    Ok('higher desired retention -> shorter interval')
  else
    Fail('desired retention has no effect');
  Report.Add('');

  if fails = 0 then
    Report.Add('RESULT: OK')
  else
    Report.Add(Format('RESULT: %d FAILURE(S)', [fails]));
  Result := fails = 0;
end;

end.
