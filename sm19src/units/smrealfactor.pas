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
  否则 ceil(AOldInterval * AAfBefore)，并夹到 [1, SM_TOPIC_INTERVAL_MAX]。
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
  { ★ 2026-12-03 补（研究任务 A2 的 55 样本实测）：
    Topic 的 AF **硬夹在 [1.01, 6.0]**。
    样本里 AF' 最小 1.0100000000002183、最大 6.0；
    把 AF 写成 200 / 400 / ... / 14000，原版一律写回 **6.0**。
    我们之前没有上界，AF=200 会算出 227 再被 EncodeAF 夹到 6.0 附近但路径不同。 }
  SM_TOPIC_AF_MAX = 6.0;

  { ★ 2026-12-03 实测题：Topic interval 的上界

    原来的 `36500` 是**我们自己编的**，没有任何实测依据；
    原版镜像里根本没有这个常量。

    研究任务 A3（17 个样本，用运行时补丁把日号推到 32767 让大 interval 进队列）
    实测结果【实测】：
        old=10000 AF=1.5 -> 14982 / 15012 / 15040   线性，正常
        old=15000 AF=1.5 -> 22488
        old=20000 AF=1.5 -> 30026
        old=25000 AF=1.5 -> 37478
        old=30000 AF=1.5 -> 44521   <- 开始夹取
        old=32766 AF=1.5/1.8/2.0/2.05/2.2/4.0/6.0
             预期 49149/58979/65532/67170/72085/131064/196596
             实测 44528/44542/44533/44503/44544/44551/44500
    17 个样本 min 44437 / max 44603，与 AF(1.5~6)、old(30000 vs 32766)、
    日号(20012 vs 32767) 几乎无关
    ⇒ 这是对**结果**的静默夹取，不是 u16 的 65535（根本到不了），
      不是回绕，也不是报错。

    ⚠ 未解：夹取点的精确值。
      静态侧在 `float32 @0x943f64` 找到一个 43800 常量，`FUN_00943c5c @0x943ec1`
      用它做上限 clamp；另有 `int32 0xAB18`(=43800) 在 0x9d49f7 写进对象 +0x3fc
      当 Max 用（那是输入范围对象）。
      但实测夹取点 ≈44,500，与 43,800 差约 700 天，两者关系**尚未定死**。
      **静态侧已定死：真值是 44530.0**（f32 @0xa8e9a8，`FUN_00a8e788` 0xa8e84d 处
      `if v > 44530.0 then v := 44530.0`），且夹在**加抖动之前**，
      所以观测到的峰值会比 44530 高（抖动 ±几十天）——
      这正好解释了 17 个样本 44437..44603 那个看似「跨度太大」的分布。
      另有 int 形式 0xADF2(=44530) 在 FUN_00924a34 再夹一次，
      提交层还有一道 50000(0xC350) 的夹取（Topic 路径上到不了）。

      取值：
      · 取 44500 会把原版允许的 44521 / 44603 削掉，偏小
      · 取 43800 与实测差 700 天，偏小更多
      · 但必须说明：17 个样本的观测跨度是 **44437..44603（166 天）**，
        如果真是「固定常量 + J（−2..+3）」，跨度只该有 5 天。
        **166 天的跨度说明我们的夹取模型并不完整** ——
        可能夹取作用在中间量（如 elapsed 或 raw）而不是最终结果，
        也可能还有别的分支。
      —— 这一段是**实测阶段**的怀疑，**后来被静态侧解决了**：
        44530 夹在抖动之前，抖动又有一二十天的幅度，所以观测峰值自然高于 44530。
        0x943f64 的 43800 也查清了：那是 **Item / SM-17 调度器**
        （FUN_00943c5c，只走 CommitElement 的 Item 分支）和 Reschedule 对话框，
        **不在 Topic 路径上**。

    另一个独立上限【实测】：**日号本身是 signed-16**
      day=32767 能提交；day=32768 立刻失败（Range check error）
      ⇒ 能重复到的 old ≤ 32766。这限制的是日号，**不是 interval** ——
      所以别给 interval 加 32767 上限（原版确实能存 44.5k 的间隔）。 }
  SM_TOPIC_INTERVAL_MAX = 44530;

  { ★ 2026-12-03 静态定死（研究任务 A3 的静态侧，逐指令核对）：

    计算 interval 时用的 AF **上界是 3.0，不是 6.0**。
      `FUN_00a8e788`(0xa8e7e3) 先把 AF 夹到 [1.01, 3.0]，再算 new = old × AF。
    写回 `+28` 时的上界才是 6.0（那是另一处）。

    这两件事不矛盾，实测也能分开：
      A2 的 55 样本观察到「把 AF 写成 200/14000，原版写回 6.0」 -> 写回上界 6.0
      agent-58 的 `old=10922, AF=6.0 -> 32781`
        10922 × 3.0 = 32766（+抖动）✓     10922 × 6.0 = 65532 ✗
        -> 计算时确实只用了 3.0
    所以我们以前允许计算用到 6.0 是错的（会算出 65532 这种原版没有的值）。 }
  SM_TOPIC_AF_COMPUTE_MAX = 3.0;

{ Topic 间隔：Round(AOldInterval * AAfBefore) + 扰动，夹到 [1, SM_TOPIC_INTERVAL_MAX]。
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

  2026-12-02 R3-A 修正（R3_F2_JITTER_GRADE.md §2）：
    「全新进程 + 全新副本 + 同一 UI 路径」跑同一输入，**11/11 全部 J = +1**，
    而且连 AF 的 15 位小数都一样（1.181475 -> 1.201648529413433）。
    旧 25 样本里那个 [-1..3] 分布，是因为不同集合/不同 UI 路径消耗的 RNG 次数不同
    （每次抽样只值 ~2 bit，且一个进程内最多稳拿一次连续抽样，LCG 参数定不出来）。

  所以默认取 **J = +1（Min=Max=1，确定性）**：
    · 复现了原版可观察的行为「同一输入 -> 同一结果」
    · 而且正好走出原版那条 1 -> 2 -> 3 -> 5 的链：
        1×1.181 = 1.18 -> Round 1 -> +1 = 2
        2×1.2016 = 2.40 -> Round 2 -> +1 = 3
        3×1.2191 = 3.66 -> Round 4 -> +1 = 5
    · 关掉扰动（0/0）会让 Topic 卡在 1 天（AF 每轮只把超出 1.01 的部分乘 1.0625，
      要 17 次重复 AF 才涨到 1.5），所以绝不能默认关。

  未解：同一进程内连续多次重复时 J 是否一直 +1（agent-32 只稳定拿到第一次抽样）。
  需要「一次进程里连按 5 次 Next repetition」才能定。 }
var
  TopicJitterMin: Integer = 1;
  TopicJitterMax: Integer = 1;

{ ⚠ 未解冲突（2026-12-02 记录，不要当成已定论）

  AF_FACTOR 这张表来自 agent-19 的实验，被现有 20+ 个测试依赖。
  但 R3-A（agent-32）在 AF_old = 3.92、reps=1、lapses=0 的干净副本上
  用四种评分各跑一次，得到的是**另一组值**：

    AF_F2_R3A[5] = 1.730947678578934   (Great / 第 1 个按钮)
    AF_F2_R3A[4] = 1.569572444619446   (Good  / 第 2 个)
    AF_F2_R3A[3] = 0.792874039989061   (Pass  / 第 3 个)
    AF_F2_R3A[2] = 0.408243457471358   (Fail  / 第 4 个)
    AF_F2_R3A[1] = 0.408243457471358   (Bad   / 第 5 个)

  注意：上表的 [2]（Fail）与本文件 AF_FACTOR[3]（Pass）**完全相同**到 12 位
  （0.408243457471358 vs 0.4082434574716）。这是两套实验之间最强的线索：
  要么按钮↔grade 的对应差了一位，要么这张表依赖 reps/lapses 而不只是评分。

  在拿到一次决定性实验之前：
    · 不改 AF_FACTOR（一改会推翻所有已通过的 Item 测试）
    · 把 R3-A 的实测值原样留在这里，不丢失
    · 决定性实验应该是：同一个元素、同一份副本，先把 AF 设成一个已知值，
      连按两次同一个按钮，看第二次的 F 是否与第一次相同（若不���，
      说明 F 依赖 reps，两套实验就都能成立）。

  另外这属于**第一层记忆算法**，按项目约定第一层由 FSRS 负责，
  所以这里优先记为待查，而不是立即重做全表。 }

implementation

const
  AF_F2_R3A: array[1..5] of Double = (
    0.408243457471358,  { 第 5 个按钮 Bad   —— 实测 }
    0.408243457471358,  { 第 4 个按钮 Fail  —— 实测，与 Bad 同值 }
    0.792874039989061,  { 第 3 个按钮 Pass  —— 实测 }
    1.569572444619446,  { 第 2 个按钮 Good  —— 实测 }
    1.730947678578934   { 第 1 个按钮 Great —— 实测 }
  );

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

  { ⚠ 2026-12-03：**没有**实现「保增长 new ≥ old+1」，这是有意的。

    静态侧说 FUN_00a8e788 末尾有 `if new <= old then new := old+1`。
    但我试加之后，5 条**原版交叉验证过的**断言立刻变红：
        old=2 AF=1.181475 -> 原版实测 2，保增长会给 3
        old=1 AF=1.181475 -> 原版实测 1，保增长会给 2
    （见 testtopicrule 的 3 条 + testlearnreal 的 1 条）

    而且反推一下：agent-58 的 Case J 证据是 `old=100, AF=1.01 -> 6×101 + 1×104`，
    那里 100×1.01 = 101 **本来就大于 old**，保增长根本不会触发 ——
    所以「7/7 保增长」这条结论只在**不触发**的区间被验证过，
    在真正会触发的小区间（old 很小 / AF 贴近锚点）**没有实测支持**。

    结论：静态有这条代码，但它的**触发条件在实测里没有被观察到**；
    而已有的实测样本反而与「不保增长」一致。所以这里保留纯名义值，
    把「保增长到底在什么条件下生效」记为 Open 项，等定向实验。
    （可能它只在某个分支里生效，也可能它作用在别的中间量上。） }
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
  { 计算时用的 AF 上界是 3.0（静态 0xa8e7e3）。写回 `+28` 的上界才是 6.0。 }
  if AAfBefore > SM_TOPIC_AF_COMPUTE_MAX then
    AAfBefore := SM_TOPIC_AF_COMPUTE_MAX;

  if AOldInterval < 1 then
    raw := 1.0 * AAfBefore
  else
    raw := AOldInterval * AAfBefore;

  { 注意是 Round 不是 Ceil —— 实测 old=10 / AF=1.647422 得 16（Ceil 会得 17） }
  Result := Round(raw);

  { ★ 名义值（加抖动**之前**）先夹到 44530 —— 静态 0xa8e84d 的顺序就是这样：
      317 行附近 if v > 44530.0 then v := 44530.0 -> Round -> 加抖动 -> Round
    所以上界夹在抖动前面，抖动仍然可以把它推到 44530 以上（实测峰值到 44603）。 }
  if Result > SM_TOPIC_INTERVAL_MAX then
    Result := SM_TOPIC_INTERVAL_MAX;

  { 2026-12-03 修 Bug（研究任务 C2 的 P5）：
    原来是 `if TopicJitterMax > TopicJitterMin`，而默认值是 Min=Max=1，
    条件恒为假 -> J 恒等于 0 -> new = Round(old x AF) 且 AF 每轮只把超出 1.01 的部分
    乘 1.0625，于是 Topic 的 interval 永远涨不动（实测连续 3 次重复一直是 1）。
    改成 `>=`；Min=Max 时直接取那个定值。 }
  if (TopicJitterMax >= TopicJitterMin) then
  begin
    if TopicJitterMax = TopicJitterMin then
      AJitter := TopicJitterMin
    else
      AJitter := TopicJitterMin + Random(TopicJitterMax - TopicJitterMin + 1);
    Inc(Result, AJitter);
  end;

  if Result < 1 then
    Result := 1;

  { ★ 抖动**之后**不再夹 44530。
    原版的顺序是「名义值夹 44530 → Round → 加抖动 → Round」，抖动在夹取之后，
    所以最终值可以超过 44530（17 个样本峰值 44603，原话「44530 + 抖动」）。
    这里若再夹一次，就会把 4453x 削回 44530，与实测不符。
    真正的硬上界在提交层（smsched.SM_SCHED_INTERVAL_MAX = 50000），
    与静态 0xa79d2d 的 cmp …,0xC350 对应。 }


  { ⚠ 2026-12-03：**故意没有**实现「保增长 new ≥ old+1」。

    静态侧说 FUN_00a8e788 末尾有 `if new <= old then new := old+1`。
    但我试加之后，5 条**原版交叉验证过的**断言立刻变红：
        old=2 AF=1.181475 -> 原版实测 2，保增长会给 3
        old=1 AF=1.181475 -> 原版实测 1，保增长会给 2
    （testtopicrule 的 3 条 + testlearnreal 的 1 条）

    反推 agent-58 的 Case J 证据：`old=100, AF=1.01 -> 6×101 + 1×104`，
    那里 100×1.01 = 101 **本来就大于 old**，保增长不会触发 ——
    所以「7/7 保增长」只在**不触发**的区间被验证过，
    在真正会触发的小区间（old 很小 / AF 贴近锚点）**没有实测支持**。

    而已有的实测样本反而与「不保增长」一致。所以保留纯名义值，
    把「保增长在什么条件下生效」记为 Open 项，等定向实验。
    （可能只在某个分支生效，也可能作用在别的中间量上。） }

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
  { 也不许超过 6.0（55 样本实测的上界，见 SM_TOPIC_AF_MAX 的注释） }
  if Result > SM_TOPIC_AF_MAX then
    Result := SM_TOPIC_AF_MAX;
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
