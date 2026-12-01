unit smrealfactor;

{ SuperMemo 19 评分 → 调度参数的共享公式
  ─────────────────────────────────────────────────────────────────────
  为什么单独成一个单元：
    smsched.pas 是底层（字段读写），smitem.pas 依赖 smsched。
    但 smsched.ApplyReview 也要用「评分 → 新 AF / 新 interval」这套公式，
    如果 smsched 反过来 uses smitem 就成环了。
    所以把公式抽到这里，两边都 uses 它，且它不依赖任何业务单元。

  公式来源（有逐位实测证据，见 ITEM_SCHEDULING_REPORT.md §2.2）
  ─────────────────────────────────────────────────────────────────────
  AF 更新：
      AF' = AF_BASE + (AF - AF_BASE) * F(grade)          AF_BASE = 1.2

  实测（初始 reps=1, interval=1, AF=3.92）：
      Great(5)  AF 3.92 -> 3.9247559743671
      Good (4)  AF 3.92 -> 2.5873252948950
      Pass (3)  AF 3.92 -> 2.3104222043221
      Bad  (1)  AF 3.92 -> 1.6080000000002

  F 值是从上面四组实测反解出来的（9 位不够，要 13 位）：
      F = (AF' - AF_BASE) / (AF_old - AF_BASE)
  换成 13 位后，四档复算差降到 ~1e-12（Real48 量化底噪）。

  interval 规则：
      Bad  -> 1 天（重置）
      其它 -> ceil(old * AF_before)
    原版还会叠加 0~2 天随机扰动，但分布未解，
    定值优先（见 IntervalJitter）。

  ============================================================================
  Topic（阅读材料）用的是**另一套公式**，不要拿上面 Item 的公式套
  ----------------------------------------------------------------------------
  2026-12-02 实测（TOPIC_INTERVAL_RULE.md，24/25 步吻合、16 个 AF 点 1e-12）：

    间隔：new = Round(old × AF_before) + J     J ∈ [-1..3]（观测频次 -1:1 0:10 1:9 2:4 3:1）
          · AF 用**本次重复前**的 +28
          · 是 Round 不是 Ceil：old=10, AF=1.647422 -> 10×AF=16.4742
            Round=16（实测 16），Ceil=17（错）
          · 也不是 old + 常数（10->16、7->10、1->2 并存）

    AF：  AF' = AF + (AF − 1.01) × r/(r+15)      r = new/old（就是写回 +34 的值）
          · **锚点是 1.01**，不是 Item 公式的 1.2
          · Item 的 AF' = 1.2 + (AF−1.2)×F(grade) 对 Topic **不适用**
          · 16 个数据点逐位吻合到 1e-12

    +34 = new/old（与 Item 语义相同），且**不参与**下一次计算（每轮重置）

  边界：
    · 下限：首次重复（reps=0, interval=0）实测得到 2；正常重复最小 new = 2
    · 上限：**未解**（字段 u16；对话框分别限 1825 / 43800 天）

  Done / Forget（都是实测）：
    · Done    -> +12/+16/+34 清零、**AF 不变**、追加历史、元素仍是 Topic、
                 重新打开集合后不进 Learn 队列（被 ignore）
    · Forget  -> 只清 +12/+16/+34（AF 保留）+ 追加历史，
                 与 Done 的区别是不清阅读点 / 不删后代 / 不挪 priority
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math;

const
  { A-Factor 的下界，也是 AF 更新的不动点 }
  SM_AF_BASE = 1.2;

  { 评分档位（与原版五档一致） }
  SM_GRADE_BAD    = 1;
  SM_GRADE_FAIL   = 2;
  SM_GRADE_PASS   = 3;
  SM_GRADE_GOOD   = 4;
  SM_GRADE_BRIGHT = 5;

{ 评分 -> AF 修正乘子 F(grade)。索引 1..5。
  13 位有效数字，由四组实测反解；F(2) 未实测，用 F(1)..F(3) 线性内插。 }
function GradeFactor(AGrade: Integer): Double;

{ AF' = 1.2 + (AF - 1.2) * F(grade)。
  AF <= 0 视为未初始化，返回原值。 }
function NextAF(AAF: Double; AGrade: Integer): Double;

{ 名次间间隔（整数天）。
  AGrade = Bad 时恒为 1；
  否则 ceil(AOldInterval * AAfBefore)，并夹到 [1, 36500]。
  AAfBefore 是这次复习之前的 AF（不是更新后的）。 }
function NominalInterval(AOldInterval: Integer; AAfBefore: Double;
  AGrade: Integer): Integer;

{ 可选随机扰动：原版会在名义值上加 0~2 天，但分布未解。
  默认 0 = 关闭（确定性优先）。设为 1 或 2 时按 [0..N] 均匀取一天。
  注意：开启后同一输入可能得到不同结果，这是原版行为，但我们不保证分布一致。 }
var
  IntervalJitter: Integer = 0;

{ ======================= Topic（阅读材料）专用 ======================= }

const
  { Topic 的 A-Factor 更新锚点。Item 是 1.2，Topic 是 1.01 —— 实测，别混。 }
  SM_TOPIC_AF_ANCHOR = 1.01;

{ Topic 间隔：Round(AOldInterval * AAfBefore) + 扰动，夹到 [1, 36500]。
  AAfBefore 是本次重复**之前**的 AF。AJitter 带回实际加的扰动天数。 }
function TopicNominalInterval(AOldInterval: Integer; AAfBefore: Double;
  out AJitter: Integer): Integer;

{ Topic 的 AF 更新：AF' = AF + (AF - 1.01) * r/(r+15)，r = new/old。
  ARatio <= 0 时视为未缩放的首次重复（r 取 1）。 }
function TopicNextAF(AAF: Double; ARatio: Double): Double;

{ 完整的一次 Topic 重复：一次算出 new interval / new AF / ratio。
  返回 False 表示输入无效（间隔为负或 AF 是 NaN）。 }
function TopicRepeat(AOldInterval: Integer; AAfBefore: Double;
  out ANewInterval: Integer; out ANewAF: Double; out ARatio: Double): Boolean;

{ Topic 的扰动范围。原版实测 J ∈ [-1..3]。

  **默认打开 0..3**（2026-12-02 由 W1 的实测发现推着改的）：
    关掉扰动时 Topic 会卡在 1 天 —— new = Round(1 × 1.181) = 1，
    而 AF 每轮只把「超出 1.01 的部分」乘 1.0625，
    要 17 次重复 AF 才涨到 1.5、interval 才变 2。
    原版正是靠 J 才走出 1 -> 2 -> 3 -> 5 这条链。
    所以「确定性优先」在这里是错的：那会让 Topic 永远不前进。

  原版的 J 是按进程推进的小整数伪随机序列（同一轮内同输入同结果）。
  我们只复现**范围与分布形态**（-1 少见、0 和 1 最多、2 次之、3 最少），
  不假装复现原版的具体序列 —— 何况那个序列本身也没解出来。
  需要完全确定性的调用方（比如单元测试）请显式设 Min=Max=0。 }
var
  TopicJitterMin: Integer = 0;
  TopicJitterMax: Integer = 3;

implementation

const
  AF_FACTOR: array[1..5] of Double = (
    0.1500000000000,   { gBad    = 1 }
    0.2791217290000,   { gFail   = 2  —— 未实测，线性内插，TODO }
    0.4082434574716,   { gPass   = 3 }
    0.5100460643000,   { gGood   = 4 }
    1.0017485199886    { gBright = 5 }
  );

function GradeFactor(AGrade: Integer): Double;
begin
  if (AGrade < 1) or (AGrade > 5) then
    Result := 1.0        { 未知评分：不改 AF }
  else
    Result := AF_FACTOR[AGrade];
end;

function NextAF(AAF: Double; AGrade: Integer): Double;
begin
  if AAF <= 0.0 then
  begin
    Result := AAF;       { 未初始化，保持 }
    Exit;
  end;
  Result := SM_AF_BASE + (AAF - SM_AF_BASE) * GradeFactor(AGrade);
  if Result < SM_AF_BASE then
    Result := SM_AF_BASE;
end;

function NominalInterval(AOldInterval: Integer; AAfBefore: Double;
  AGrade: Integer): Integer;
var
  iv: Double;
begin
  if AGrade = SM_GRADE_BAD then
  begin
    Result := 1;
    Exit;
  end;

  if AOldInterval < 1 then
    iv := 1.0
  else
    iv := AOldInterval * AAfBefore;

  if iv <> iv then                    { NaN }
    iv := 1.0;
  if iv < 1.0 then
    iv := 1.0;

  { Real48 解回的 AF 会有 1e-13 级噪声，Ceil(10 * 1.2000000000000002) = 13 而不是 12。
    加一个相对容差把这种底噪抹掉。 }
  iv := iv * (1.0 + 1e-9);
  Result := Ceil(iv);

  if IntervalJitter > 0 then
    Inc(Result, Random(IntervalJitter + 1));

  if Result < 1 then
    Result := 1;
  if Result > 36500 then
    Result := 36500;
end;

{ ======================= Topic 实现 ======================= }

function TopicNominalInterval(AOldInterval: Integer; AAfBefore: Double;
  out AJitter: Integer): Integer;
var
  raw: Double;
begin
  AJitter := 0;

  if AAfBefore <> AAfBefore then          { NaN }
    AAfBefore := SM_TOPIC_AF_ANCHOR;
  if AAfBefore < SM_TOPIC_AF_ANCHOR then
    AAfBefore := SM_TOPIC_AF_ANCHOR;

  if AOldInterval < 1 then
    raw := 1.0 * AAfBefore
  else
    raw := AOldInterval * AAfBefore;

  { 注意是 Round 不是 Ceil —— 实测 old=10 / AF=1.647422 得 16（Ceil 会得 17） }
  Result := Round(raw);

  if (TopicJitterMax > TopicJitterMin) then
  begin
    AJitter := TopicJitterMin + Random(TopicJitterMax - TopicJitterMin + 1);
    Inc(Result, AJitter);
  end;

  if Result < 1 then
    Result := 1;
  if Result > 36500 then
    Result := 36500;
end;

function TopicNextAF(AAF: Double; ARatio: Double): Double;
var
  r: Double;
begin
  if AAF <> AAF then
  begin
    Result := SM_TOPIC_AF_ANCHOR;
    Exit;
  end;

  r := ARatio;
  if (r <> r) or (r <= 0.0) then
    r := 1.0;

  Result := AAF + (AAF - SM_TOPIC_AF_ANCHOR) * r / (r + 15.0);

  { 不许掉到锚点以下 }
  if Result < SM_TOPIC_AF_ANCHOR then
    Result := SM_TOPIC_AF_ANCHOR;
end;

function TopicRepeat(AOldInterval: Integer; AAfBefore: Double;
  out ANewInterval: Integer; out ANewAF: Double; out ARatio: Double): Boolean;
var
  oldIv: Integer;
  jitter: Integer;
begin
  ANewInterval := 0;
  ANewAF := AAfBefore;
  ARatio := 0.0;
  Result := False;

  if AOldInterval < 0 then
    Exit;
  if AAfBefore <> AAfBefore then
    Exit;

  oldIv := AOldInterval;
  if oldIv < 1 then
    oldIv := 1;                            { 首次重复按 1 天参与 }

  ANewInterval := TopicNominalInterval(oldIv, AAfBefore, jitter);
  ARatio := ANewInterval / oldIv;
  ANewAF := TopicNextAF(AAfBefore, ARatio);
  Result := True;
end;

end.
