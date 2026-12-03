# KOTLIN_T_FSRS_CORE —— FSRS 记忆算法核心（阶段 6 · T 模块）

> 交付日期：2026-12-03
> 工作目录：`F:\Projects\逆向\kotlin`
> 所有者为子代理 `fsrs-core`。只改/新建了任务书授权范围内的文件。
> 与本模块并行的 `fsrs-fit`（FsrsOptimizer / FsrsPanel / FsrsTab）只读引用本模块的类，不互相改文件。

---

## 0. 一句话结论

第一层「记忆算法」现在有了独立的 **FSRS-6** 实现（S / D / R / 间隔反推 / 参数集持久化），
原版 SuperMemo 的 `AF' = 1.2 + (AF−1.2)×F(grade)` 公式**一个字节都没动**，作为第二/三层对照基准保留。
FSRS 状态存在独立文件 `info/fsrs.dat`，已实测原版程序打开带该文件的集合不报错、不改写它。

验证：`compileKotlin` / `compileTestKotlin` 成功；全量 **474 passed / 0 failed**
（435 项基线 + 19 `FsrsTest` + 11 `FsrsFitTest` + 9 `TreeOpsTest`，lead 作为唯一构建人统一跑）。

---

## 1. 交付清单

| 文件 | 类型 | 内容 |
|---|---|---|
| `src/main/kotlin/com/supermemo/engine/Fsrs.kt` | 新建 | 纯函数核心：R(t,S)、初始 S/D、难度更新、成功/遗忘/同日稳定性、间隔反推、SM→FSRS 档位映射；`FsrsEngineImpl` |
| `src/main/kotlin/com/supermemo/engine/FsrsStore.kt` | 新建 | `FsrsStoreImpl`：`info/fsrs.dat` 卡片状态 + `info/fsrs_params.dat` 参数集，整文件重写 + 两阶段提交 |
| `src/main/kotlin/com/supermemo/engine/FsrsScheduler.kt` | 新建 | `FsrsScheduler`：接 `TxScope`，写 +12/+16/+20/+40、历史行、repetitions.dat、workload.dat；`gradeItem()` 供 lead 在 `Commands.gradeItem` 接线 |
| `src/test/kotlin/com/supermemo/engine/FsrsTest.kt` | 新建 | 19 条测试，覆盖任务书 1..10 组 + `Priority.kt` 交叉验证 + `FsrsScheduler.gradeItem` 端到端写回 |
| `run-tests.ps1` | 改 1 行 | 数组末尾追加 `'com.supermemo.engine.FsrsTest'` |

**没有改**：`core/**`、`data/**`、`engine/Scheduler.kt`、`engine/Priority.kt`、`engine/Commands.kt`、
`ui/**`、`reader/**`、`tools/**`、`build.gradle.kts`、`audit/**`。

---

## 2. 三层标准与本模块的位置

```
第一层 记忆算法（Item 间隔 / S / D / R / 参数优化）  → FSRS（本模块）
第二层 阅读调度（Topic 间隔 / 优先级 / Ordinal / 混合队列） → 原版 SuperMemo 规则（不动）
第三层 学习管理（Remember / Schedule / Queue / Extract / Cloze）→ 原版业务语义（不动）
```

阶段 1-5 把第一层也照 Pascal 复刻成了原版 SM 公式（`engine/Scheduler.kt` 的 `itemNextAF` /
`itemNominalInterval`）。本模块是在它**之上**增加一个可切换实现：

* `SchedulerMode.SM_ORIGINAL`：行为完全不变（默认）。
* `SchedulerMode.FSRS`：Item 评分走 `FsrsScheduler.gradeItem`（lead 在 `Commands.kt` 接线）。
* Topic 在任何模式下都仍走原版 `Scheduler.topicRepeat`（第二层不在本模块范围）。

### 2.1 边界：FSRS 只接管 Item 的 `gradeItem`，Topic 完全不受影响

这是用户三层标准最关键的边界，单独写清楚（可直接引用）：

| 学习操作 | 走哪套算法 | 代码路径 |
|---|---|---|
| **Item 评分 `gradeItem`** | `SM_ORIGINAL` → 原版 AF 公式；`FSRS` → FSRS | `DefaultLearningEngine.gradeItem` 是**唯一**分叉点 |
| **Topic `nextRepetition`** | **永远原版** | `Commands.topicNextRepetition` → `Scheduler.topicRepeat`：`Round(old×AF)+J`、`AF' = AF + (AF−1.01)·r/(r+15)` |
| **Topic `doneTopic`** | **永远原版** | `Commands.doneTopic`：+12/+16/+34 清零、AF 不变、历史动作码 11、state=2 |
| `remember` / `reschedule` / `queue` | **永远原版** | 不改 S/D/R：Remember 直接给 interval；Reschedule 只改 interval；Queue 清零 |
| `extract` / `cloze` | **永远原版业务语义** | 原版新建子元素流程，本模块不介入 |
| 优先级 / Ordinal / 混合队列 / Auto-postpone | **永远原版（第二层）** | `priority.sub` / `Workload` / `Priority`，本模块不改 |

四条不变量：

1. **`FsrsScheduler` 只认 Item**（`ElementBytes.OFF_TYPE == ElementType.ITEM`）；
   Topic / Concept / Task 调它一律返回失败、不写任何字节。
2. **FSRS 路径不改 `+28` AF / `+34` ratio**（原值回写）。所以从 FSRS 切回
   `SM_ORIGINAL` 时，原版公式的对照基准没有被污染；Topic 的 AF 更不会被动到。
3. **FSRS 状态在 `info/fsrs.dat` 独立文件**；原版 118 字节元素记录的布局一个字节没改。
4. 模式开关在 `DefaultLearningEngine.schedulerMode`，默认 `SM_ORIGINAL`；
   `AppController` 只负责按用户偏好同步它，并实例化 `FsrsScheduler`。

一句话版本（可直接引用）：

> **FSRS 替换的只是第一层的 Item 记忆曲线（S/D/R 与间隔反推）。
> Topic 的 `nextRepetition` / `doneTopic` 以及优先级、Ordinal、混合队列仍然由原版
> SuperMemo 规则驱动；FSRS 开关不会改变 Topic 的任何写回字节。
> 第三层 Remember/Schedule/Queue/Extract/Cloze 的业务语义也不变——
> FSRS 只是把 Item 的“间隔从哪来”换成了 S/D/R 反推，写回的历史行、
> `repetitions.dat`、`workload.dat` 与 state 仍与原版同构。**

---

## 3. FSRS-6 公式与来源（逐条）

**版本**：FSRS-6（21 个参数 `w[0..20]`）。
**核对来源（2026-12-03）**：

* fsrs-rs `src/model_v6.rs`（逐函数对照的权威实现）
  <https://github.com/open-spaced-repetition/fsrs-rs/blob/main/src/model_v6.rs>
* fsrs4anki wiki《The Algorithm》FSRS-6 一节
  <https://github.com/open-spaced-repetition/fsrs4anki/wiki/The-Algorithm>
* ts-fsrs `docs/.../fsrs-6.mdx`
  <https://github.com/open-spaced-repetition/ts-fsrs/blob/main/docs/src/en-US/guide/model/fsrs-6.mdx>
* 本工程已有对照：`FSRS_AUTOPOSTPONE.md` §1.3（`smfsrs.pas` 的 FSRS-6 形式）

### 3.1 遗忘曲线（可训练衰减）

```
R(t,S) = (1 + F·t/S)^DECAY,   DECAY = −w[20],   F = 0.9^(1/DECAY) − 1
```

* 默认 `w[20] = 0.1542` → `DECAY = −0.1542`、`F = 0.980346…`。
* 该定义保证 **R(S,S) = 0.9**（FSRS 的定义性质），不依赖 w[20] 的取值。
* 本类 `Fsrs.retrievability` 保持连续 t（不取整）；官方参考实现会 `Round(t)`，
  但调度路径传入的 elapsed 本来就是整数天，两者结果一致。
* `S` 先 clamp 到 `[0.001, 36500]`（官方 `S_MIN/S_MAX`）。

### 3.2 初始状态

```
S0(G) = clamp(w[G−1], 0.001, 36500)                 G ∈ 1..4
D0(G) = w[4] − e^(w[5]·(G−1)) + 1,  clamp [1,10]
```

* 默认参数：`S0 = [0.212, 1.2931, 2.3065, 8.2956]`（严格递增）。
* 默认参数：`D0 = [7.4133, 5.112, 2.118, −4.77→1]`（严格递减，D0(4) 被 clamp 到 1）。
* **均值回归的目标用未 clamp 的 D0(4)**（官方参考实现如此，默认约 −4.77）。

### 3.3 难度更新（FSRS-6 线性阻尼 + 均值回归）

```
ΔD = −w[6]·(G−3)
D* = D + ΔD·(10−D)/9                    ← FSRS-6 的线性阻尼
D' = clamp(w[7]·D0(4) + (1−w[7])·D*, 1, 10)
```

### 3.4 成功复习（G ≥ 2）

```
H = w[15]  (G=2) 否则 1
E = w[16]  (G=4) 否则 1
S' = clamp( S·(1 + e^w[8]·(11−D)·S^(−w[9])·(e^(w[10]·(1−R))−1)·H·E), S_MIN, S_MAX )
```

### 3.5 遗忘（G = 1）

```
S_f = w[11]·D^(−w[12])·((S+1)^w[13] − 1)·e^(w[14]·(1−R))
C   = S / e^(w[17]·w[18])               ← FSRS-6 的遗忘上限（天然 < S）
S'  = clamp(min(S_f, C), S_MIN, S_MAX)
```

### 3.6 同日复习（elapsed = 0，FSRS-6 短时项）

```
s_inc = S^(−w[19])·e^(w[17]·(G−3+w[18]))
m     = s_inc (G=1) / max(s_inc, 1) (G≥2)
S'    = clamp(S·m, S_MIN, S_MAX)
```

`FsrsEngineImpl.enableShortTerm = false` 时关闭该分支：t=0 且 R=1 → 成功公式退化，S 不变。

### 3.7 间隔反推

```
I(S, r) = S/F · (r^(1/DECAY) − 1)
间隔 = Round(I)，clamp 到 [1, 36500]
```

* `r = 0.9` 时 `I = S`（与遗忘曲线严格互逆）。
* 反推保留一个连续版 `intervalExactForRetention`（测试用 1e-9 精度互验），
  整数版 `intervalForRetention` 负责 Round + clamp。

### 3.8 参数表（w 索引）

```
w[0..3]    初始稳定性 S0(G)
w[4],w[5]  初始难度
w[6]       难度增量
w[7]       难度均值回归权重
w[8..10]   成功复习的稳定性增长
w[11..14]  遗忘后的稳定性
w[15]      Hard 惩罚
w[16]      Easy 奖励
w[17..19]  同日复习短时项 + 遗忘上限
w[20]      遗忘曲线衰减幅度（DECAY = −w[20]）
```

---

## 4. 任务书原稿的四处口径纠偏（lead 已确认）

| # | 任务书原稿 | 实际 FSRS-6 官方 | 本实现 |
|---|---|---|---|
| 1 | `DECAY = -0.5`（说 -0.1542 是旧口径） | 衰减可训练：`DECAY = −w[20]`，默认 **−0.1542**；−0.5 是 **FSRS-4.5/5** 的固定衰减 | 按官方 FSRS-6；保留 `LEGACY_FIXED_DECAY = -0.5` / `LEGACY_FIXED_FACTOR = 19/81` 常量作对照 |
| 2 | `D' = D − w[6]·(G−3)` | FSRS-6 增加线性阻尼 `D* = D + ΔD·(10−D)/9` | 按官方阻尼版 |
| 3 | 遗忘时 `S' = min(S', S)` 或直接用 | FSRS-6 上限是 `S / e^(w[17]·w[18])` | 按官方上限（默认 ≈ 0.9517·S，天然 < S） |
| 4 | 未提同日复习 | FSRS-6 新增 w[17..19] 短时项 | 实现；`enableShortTerm=false` 可退回旧行为 |

**为什么能确定**：契约 `FsrsParams` 正好 21 个参数、`DEFAULT` 末尾是 `0.1542`（w[20]）；
fsrs-rs `power_forgetting_curve_scalar` 明确 `decay = -w[20]`；
ts-fsrs 常量 `FSRS6_DEFAULT_DECAY = 0.1542`。
两者都满足 `R(S,S)=0.9`，所以单看这一条判据会把两套口径判反——这是任务书原稿出错的根因（lead 已复算确认）。

**碰撞验证**：`Fsrs.decay(DEFAULT) == -0.1542` 与现有 `Priority.kt:57-58` 完全一致；
`Fsrs.retrievability` 与 `Priority.fsrsRetrievability` 在整张测试网格上逐点一致（≤1e-12），
说明 Auto-postpone 的 FSRS 曲线与本模块**不会漂移**。

---

## 5. `FsrsStore` 文件格式

### 5.1 `info/fsrs.dat`（卡片状态）

```
文件头 16 字节：
  +0  char[4] magic = "FSRS"
  +4  u16     version = 1
  +6  u16     recordSize = 32
  +8  u32     count
  +12 u32     reserved = 0
每条 32 字节（按 slot 升序写，确定性字节）：
  +0  i32 slot
  +4  f64 stability
  +12 f64 difficulty
  +20 u16 reps
  +22 u16 lapses
  +24 i32 lastReviewDay     （0-based 集合日号，与 workload.dat 一致）
  +28 u16 lastGrade         （FSRS 1..4）
  +30 u16 reserved
```

* 读：文件不存在 / 头不合法 / 记录截断 → 空 Map，不抛异常；坏记录逐条跳过。
* 写：读现有文件 → upsert → 整文件重写（两阶段提交：`.tmp` → rename，失败回滚）。
* `save` 失败抛 `IOException`，原文件字节不变；`saveAll` 是 upsert（不隐式删除未列出的卡）。
* 不做内存缓存：每次调用重读磁盘，避免调度器 / 优化器 / UI 多实例看到陈旧状态。

### 5.2 `info/fsrs_params.dat`（拟合参数，契约外的扩展）

给 `fsrs-fit` 的 `FsrsOptimizer` 用，避免它另起一套格式：

```
文件头 32 字节：
  +0  char[4] magic = "FSRP"
  +4  u16     version = 1
  +6  u16     recordSize = 8
  +8  u32     count = 21
  +12 u32     reserved = 0
  +16 f64     fittedAt      （TDateTime；0 = 未知）
  +24 u32     reviewCount
  +28 u32     reserved = 0
之后 21 × f64（w[0..20]，小端）
```

API：

```kotlin
fun loadParams(): FsrsParams?
fun loadParamsMeta(): FsrsParamsMeta?
fun saveParams(params: FsrsParams, fittedAt: Double = 0.0, reviewCount: Int = 0): Boolean
fun deleteParams(): Boolean
```

`FsrsScheduler.create(root)` 会先读这个文件；有拟合参数就优先用，否则用 `FsrsParams.DEFAULT`。

### 5.3 为什么放 `info/`（静态证据 + 实测）

**静态证据（原版 sm19src 源码）**：原版对 `info/` 目录的枚举只有三处——

1. `uRecoveryDialog.pas` → `MakeBackup`：`FindFirst(info\*.dat)` 后**原样复制**到
   `recover\backup_<时间戳>\`，不解析内容（约 519–532 行）；
2. `uRecoveryDialog.pas` → `CheckFilespace` / 集合属性 `DirStats`：只递归**统计文件数与字节数**
   （约 417 行；`uSMMain.pas` 约 1353 行）；
3. `DeleteGarbage`：只删 `*.smops.tmp`（约 555 行）。

没有任何路径会解析未知 `.dat`，也没有“只允许固定文件清单”的校验。

**实测（2026-12-03）**：把 EXTEST 复制到 `C:\sm19probe\KT_FSRS_SAFE`，
写入 200 字节乱填的 `info/fsrs.dat`（SHA-256 前值
`5E48D64839A8BFF5E2471507AF6A49F9990817DF437857F4A2007DF41266E1B5`），然后：

```powershell
# 路径 A：浏览器加载（读集合 + 立即退出）
sm19.exe --browser=C:\sm19probe\KT_FSRS_SAFE --browser-log=C:\sm19probe\fsrs_safe_browser.txt --browser-exit=1
#   → exit 0；日志 # collection=KT_FSRS_SAFE rows=11 live=11
#   → fsrs.dat SHA-256 不变、长度 200

# 路径 B：主窗口打开（元素窗口 LoadCollection）后正常关闭
sm19.exe --open=C:\sm19probe\KT_FSRS_SAFE --slot=2
#   → 8 秒后 CloseMainWindow → exit 0
#   → fsrs.dat SHA-256 不变、长度 200
```

结论：`info/fsrs.dat` 安全。若以后发现风险，可构造
`FsrsStoreImpl(root, cardsRelativePath = "info/fsrs/state.dat")` 改到子目录
（原版的 `info\*.dat` 枚举扫不到子目录）。实测全程只写 `C:\sm19probe\`，未碰
`C:\supermemo\systems\`。

---

## 6. `FsrsScheduler` 接线契约（给 lead）

```kotlin
class FsrsScheduler(
    store: FsrsStore,
    val engine: FsrsEngineImpl = FsrsEngineImpl()
) : FsrsEngine by engine {

    constructor(store: FsrsStore, params: FsrsParams,
                desiredRetention: Double = 0.9, enableShortTerm: Boolean = true)

    // 在 lead 已有的 TxScope 事务里调用（Commands.gradeItem 的 FSRS 分支）：
    fun gradeItem(tx: TxScope, slot: Int, smGrade: Int, clock: Commands.Clock): LearnResult

    fun applyToElement(tx: TxScope, slot: Int, smGrade: Int, clock: Commands.Clock): FsrsReview?

    // 自带事务的便利版（测试/后台；不要在已有事务里调）
    fun applyToElement(writer: CollectionWriter, slot: Int, smGrade: Int, todayDay: Int): FsrsReview?

    fun cardOf(slot: Int): FsrsCard?
    fun reset(slot: Int)

    companion object {
        fun create(root: File, params: FsrsParams = FsrsParams.DEFAULT,
                   desiredRetention: Double = 0.9, enableShortTerm: Boolean = true): FsrsScheduler
    }
}
```

**写回字段**（与 `Commands.gradeItem` 逐字段对齐）：

| 字段 | 值 |
|---|---|
| `+1` state | `SCHEDULED (1)` |
| `+12` reps | `f.reps + 1` |
| `+16` interval | FSRS 反推的 `intervalDays` |
| `+20` lastRep | `clock.now` |
| `+40` lastHistoryRow | 新追加的历史行号 |
| `+28` AF / `+34` ratio | **原值回写**（FSRS 不用，切回 SM 模式时基准不被污染） |
| RepetitionHistory | 追加一行：`grade` 写**原版 5 分制**、`lapses = (Bad/Fail)`、`newIntervalMs` |
| `repetitions.dat` | `dayNumber(now) + intervalDays` |
| `workload.dat` | 旧到期日 −1、新到期日 +1 |

**档位映射**（`Fsrs.fromSmGrade`）：

```
SM 1 Bad    → FSRS 1 Again
SM 2 Fail   → FSRS 1 Again     （原版这两档都走 lapse 分支，R3_F2_JITTER_GRADE §2）
SM 3 Pass   → FSRS 2 Hard
SM 4 Good   → FSRS 3 Good
SM 5 Bright → FSRS 4 Easy
```

`FsrsEngine` 接口的 `review` / `initialCard` 收 FSRS 1..4；
`FsrsCard.lastGrade` 存 FSRS 1..4；历史行仍写原版 1..5。

**写盘顺序与失败语义**：按任务书先写 `info/fsrs.dat`，再写集合事务里的元素字段。
若元素事务之后回滚，最坏情况是 FSRS 状态比元素“超前一次复习”；
下次复习按 `lastReviewDay` 重算 elapsed，不会破坏元素数据。

**`SchedulerMode` 默认值**：`SM_ORIGINAL`（基线不退化）。运行期真值由 lead 在
`DefaultLearningEngine` 里持有；UI 持久化由 `fsrs-fit` 的 Preferences 负责。

**已落地的接线（lead，2026-12-04 00:33 统一验证通过）**：

```kotlin
// DefaultLearningEngine.gradeItem —— 唯一分叉点
if (schedulerMode == SchedulerMode.FSRS) {
    val fsrs = fsrsScheduler ?: return guard("gradeItem(FSRS 未就绪)", slot) { _ ->
        Commands.fail(slot, "FSRS 模式已开启但调度器未接入…")
    }
    return guard("gradeItem(FSRS)", slot) { clock ->
        writer.transaction { fsrs.gradeItem(this, slot, grade, clock) }
    }
}
return guard("gradeItem", slot) { clock ->
    writer.transaction { Commands.gradeItem(this, slot, grade, clock) }
}
// nextRepetition / doneTopic 没有 SchedulerMode 分支 —— 永远原版
```

`AppController` 侧：`openStage3Services` 里用
`FsrsScheduler.create(root, desiredRetention = prefs 里的值)` 实例化；
`applySchedulerMode(mode)` / `applyDesiredRetention(v)`（为避开 `var` 自动 setter 的
JVM 签名冲突而改名）把值同步给 `DefaultLearningEngine` / `FsrsEngineImpl`。
FSRS 未接入时明确报错，不静默回退到原版——与「第一层用 FSRS」的标准一致。

参数拟合后的热更新也已接通：`MainScreen` 的 `onParamsApplied = { p ->
controller.fsrsScheduler?.engine?.params = p }`，所以「优化参数」成功或
「恢复默认参数」之后，**下一次 review 立即用新参数**（无需重开集合）；
`FsrsEngineImpl.params` / `desiredRetention` 是 `var` 正是为此准备的。

核对结论：lead 的接线与 §2.1 的边界一致；`FsrsScheduler.gradeItem` 只接受
`ElementType.ITEM`，失败返回 `LearnResult(ok=false)` 不抛异常，Topic 路径零改动。

---

## 7. 与现有 `Priority.kt` 旧 R 曲线的关系

| 项 | `Priority.kt`（K 模块，Auto-postpone） | `Fsrs.kt`（本模块） |
|---|---|---|
| 曲线 | `(1 + F·t/S)^DECAY`，`DECAY=-0.1542` 常量 | 同一条曲线，但 `DECAY = −w[20]` 随参数可调 |
| 默认值 | 0.1542 硬编码 | `FsrsParams.DEFAULT.w[20] = 0.1542` |
| 反推 | `fsrsDaysForRetrievability` 用 **ceil**，返回 0 表示不可达 | `intervalForRetention` 用 **round**，clamp [1,36500]（任务书口径） |
| t 取整 | 不取整 | 纯函数不取整；review 路径按官方 `Round(elapsed)` |
| 完整状态机 | 只做负载调平，不更新 S/D | 完整 S/D/R 状态机 + 参数持久化 |

**交叉验证结论（测试 `retrievabilityMatchesPriorityFsrsCurve`）**：
两者在 S ∈ {0.1, 0.5, 1, 3, 10, 100, 36500} × t ∈ {0, 0.25, 1, 2, 10, 365}
上逐点一致（≤1e-12）；整数 S + targetR=0.9 时反推结果也一致。
唯一刻意的差异是：`Priority.fsrsRetrievability` 对 `S ≤ 0` 返回 0/1 的防御分支，
本实现按官方把 S clamp 到 `S_MIN=0.001` 再算（退化输入，不影响正常集合）。

---

## 8. 测试

`FsrsTest`（19 条）覆盖任务书要求的 1..10 组：

| # | 任务书要求 | 测试方法 |
|---|---|---|
| 1 | `R(t,S)` 单调递减；R(0)=1；R(S,S)=0.9（1e-6） | `retrievabilityIsMonotoneAndMatchesFsrsDefinition` |
| 2 | 初始 S0 严格递增；D0(4) 最小、D0(1) 最大；值域 [1,10] | `initialStabilityIsIncreasingAndInitialDifficultyIsDecreasing` |
| 3 | 连续 1 分 D 上升不超 10；连续 4 分回落 | `difficultyRisesAfterAgainButNeverExceedsTen` / `difficultyFallsAfterEasy` |
| 4 | 成功复习 S：G=4 > G=3 > G=2 > 原 S | `successfulReviewGrowsStabilityInGradeOrder` |
| 5 | 遗忘后 S 下降 | `forgettingShrinksStability` |
| 6 | targetR=0.9 时 R(I,S)≈0.9；反推/正算互逆（1e-6） | `intervalAndRetrievabilityAreInverses` |
| 7 | review 出的 interval 代回 R = targetR | `reviewIntervalRoundTripsThroughRetrievability` |
| 8 | S 很小/很大、t=0、grade 越界、空 store | `boundaryStabilitiesAndInvalidGrades` / `newCardInitializationAndSameDayShortTerm` / `storeRoundTripsCardsAndWritesDocumentedHeader` |
| 9 | store 往返；文件不存在不报错 | `storeRoundTripsCardsAndWritesDocumentedHeader` / `storeIgnoresCorruptOrTruncatedFiles` |
| 10 | 写盘抛异常 → 文件字节不变 | `storeCommitFailureLeavesOriginalBytesUntouched` |

外加：
* `retrievabilityMatchesPriorityFsrsCurve`（lead 要求的 `Priority.kt` 交叉验证）
* `smGradesMapToFsrsFourPointScale`（5 分制 → 4 档语义）
* `currentRetrievabilityHandlesNewAndElapsedCards`
* `storeParamsRoundTripAndMissingFile` / `storeRejectsNonFiniteCardState`
* `schedulerWritesFsrsResultIntoOriginalFields`（端到端：FakeTx + 真实 FsrsStore；
  验证 +12/+16/+20/+40、+28/+34 原值、历史行写原版 5 分制、repetitions.dat、
  workload 旧到期日 −1 / 新到期日 +1、store 里的 S/D/reps/lastReviewDay）

> 测试结果：`FsrsTest` **19/19**；全量 **474 passed / 0 failed**（lead 统一验证，见 §11）。

---

## 9. 已知限制 / 待核实

1. **同日复习的默认开关**：`enableShortTerm = true`（与 FSRS-6 官方一致）。但本工程的学习队列
   通常一天只评一次，实际很少触发；若 lead 认为要与 Anki 的“学习步骤”完全对齐，可再讨论。
2. **从原版集合迁移**：现有 Item 没有 FSRS 状态，第一次 FSRS 评分会按 `S0(G)` 重新初始化，
   不使用历史区间。这是“原版 AF 不可逆地映射到 S”的固有限制；若需要平滑迁移，
   可用 `Fsrs.memoryStateFromSm2` 之类的反推（本模块未实现，属于参数优化/迁移工具的范畴）。
3. **`Priority.kt` 的 ceil 与本模块的 round**：Auto-postpone（第二层负载调平）继续用 ceil，
   Item 评分用 round。两条路径在整数 S + 0.9 时一致；非整数 S 会差 0~1 天，
   这是任务书明确的不同口径，已在 §7 记录。
4. **`FsrsStore` 不做并发控制**：单进程 UI 使用没问题；若优化器在后台线程写参数文件，
   与调度器写卡片文件是两个文件，互不覆盖（`fsrs.dat` / `fsrs_params.dat`）。
5. **`FsrsParams` 不可变长度**：契约要求 21 个；参数拟合器不能返回 17/19 个的旧格式，
   需要先升到 21（fsrs-fit 负责）。
6. **新卡首次 FSRS 评分的间隔**直接用 `S0(G)` 反推（例如 G=4 → round(8.2956)=8 天），
   不套用 Anki 的 learning steps（本工程第三层的 Remember 已经承担“初始间隔”语义）。
   如果产品上希望“新 Item 首评一律 1 天”，需要 lead 在 `Commands.gradeItem` 的 FSRS 分支
   加一条覆盖规则；当前实现严格遵守 FSRS 官方初值。
7. **`+12 reps` 与 `FsrsCard.reps` 是两个计数**：前者是原版元素记录的累计复习次数
   （`f.reps + 1`，历史/统计用），后者是 FSRS 状态里“进入 FSRS 后”的复习次数。
   两者在 FSRS 接管后都每次 +1，但如果元素已有原版历史，初值会不同——这是有意分开的。

---

## 10. 构建与测试命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

---

## 11. 构建/测试结果

### 11.1 编译

```text
> Task :compileKotlin        BUILD SUCCESSFUL
> Task :compileTestKotlin    BUILD SUCCESSFUL
```

只有既有的 Compose 图标弃用警告（`ContentsPanel.kt` / `TargetPicker.kt` / `ReaderPane.kt`），
与本次改动无关。命令严格按任务书（属性带引号、不删 `build/`）：

```powershell
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

### 11.2 全量测试（权威结果：lead 统一验证）

lead 是唯一构建人。2026-12-04 00:33 在**一致工作树**上统一跑出的最终结果：

```text
compileKotlin        BUILD SUCCESSFUL
compileTestKotlin    BUILD SUCCESSFUL
run-tests.ps1        ===== TOTAL: 474 passed / 0 failed =====
```

明细：

| 类别 | 数量 |
|---|---|
| 435 项基线（data/engine/reader 全部既有测试类） | 435，全部 PASS，无退化 |
| `engine.FsrsTest`（本模块） | **19 / 19** |
| `engine.FsrsFitTest`（fsrs-fit 并行模块） | 11 / 11 |
| `engine.TreeOpsTest`（tree-menu 模块） | 9 / 9 |
| **合计** | **474 / 0** |

本模块在 lead 统一验证前的独立运行（00:15，尚未加入 TreeOpsTest）为 **465 / 0**：
435 基线 + `FsrsTest` 19 + `FsrsFitTest` 11。两次的 `FsrsTest` 都是 19/19，
且都包含与 `Priority.kt` 的逐点交叉验证。

### 11.3 过程备注

1. 首次全量运行时 `FsrsTest` 有 1 条失败，是**测试断言写错**：
   `D0(1) = w[4] − e^0 + 1 = w[4] = 6.4133`，我在断言里写成了 `w[4] + 1 = 7.4133`。
   引擎实现是对的（`py-fsrs 6.3.4` 与 `fsrs-fit` 的独立实现都给出 6.4133）；
   改正测试期望值后全绿。
2. 期间出现过 `NoClassDefFoundError` / 半成品编译错误：多个 agent 同时跑 Gradle，
   重建 `build/classes/kotlin/main` 时互相清目录；另有两处是 lead 的
   `AppController` 里 `var desiredRetention` / `var schedulerMode` 的自动 setter
   与手写 `setDesiredRetention` / `setSchedulerMode` JVM 签名冲突。lead 已改名为
   `applyDesiredRetention` / `applySchedulerMode`，并由 lead 作为唯一构建人统一验证，
   最终结果以上面 **474 / 0** 为准。

