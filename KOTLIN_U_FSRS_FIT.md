# Kotlin 迁移阶段 6 · U 模块 —— FSRS 个性化参数拟合 + 界面

> 负责：fsrs-fit（子 agent）
> 日期：2026-12-03
> 依赖：`core/Contracts4.kt`（已读）、fsrs-core 的 `engine/Fsrs.kt` / `FsrsStore.kt` / `FsrsScheduler.kt`（只读引用）
> 数据安全：**全程没有写 `C:\supermemo\systems\`**；测试与截图只用临时目录 / `C:\sm19probe\`。

---

## 一、交付摘要

| 交付物 | 路径 | 状态 |
|---|---|---|
| 参数拟合 | `kotlin/src/main/kotlin/com/supermemo/engine/FsrsOptimizer.kt` | ✅ 新建 |
| 设置面板 | `kotlin/src/main/kotlin/com/supermemo/ui/settings/FsrsPanel.kt` | ✅ 新建 |
| 右栏只读 tab | `kotlin/src/main/kotlin/com/supermemo/ui/FsrsTab.kt` | ✅ 新建 |
| 单测 | `kotlin/src/test/kotlin/com/supermemo/engine/FsrsFitTest.kt` | ✅ 11 项全绿 |
| 截图入口（lead 授权） | `kotlin/src/main/kotlin/com/supermemo/ui/settings/FsrsShotMain.kt` | ✅ 离屏渲染 |
| 截图 | `C:\sm19probe\shots_kotlin\u_fsrs_*.png` | ✅ 3 张 |
| 测试注册 | `run-tests.ps1` 数组末尾追加 `FsrsFitTest` 一行 | ✅ |

**核心结论**：拟合器从真实的 `info/RepetitionHistory.dat` 读 39 字节历史行，用二元交叉熵 +
坐标下降（21 参数 × 5 倍率 × 100 轮）反推 `w[0..20]`；样本 < 200、loss 改善 < 1% 一律拒绝；
参数全部夹在任务书给定的上下界内；`dryRun=true` 不写盘。参数写入 fsrs-core 的
`info/fsrs_params.dat`（它的二进制格式，32B 头 + 21×f64），与 `FsrsStoreImpl.loadParams()` 共用同一份。

---

## 二、任务 1：参数拟合（`engine/FsrsOptimizer.kt`）

### 2.1 数据来源与解析

`info/RepetitionHistory.dat`，39 字节/条，只取评分 1..5 的 Item 行：

```
+0  i32 槽位号        +4 u16 reps      +6 u16 lapses     +8  u16 marker
+10 f64 when(TDateTime) +18 6B AF       +24 u8 评分       +25 u16 新间隔×1000
```

- `reviewDay = floor(when)`（Delphi 1899-12-30 纪元的整数天）。
- 只取 **Item**：若 `info/ElementInfo.dat` 存在，按槽位读 `+0` 的 u8 类型，
  只保留 `type == 1`（Item）。Topic 的重复即使评分落在 1..5 也排除（Topic 不走 FSRS）。
  `ElementInfo.dat` 不存在时退回纯评分过滤（测试/离线数据）。
- 按槽位分组、按 `(when, 行号)` 排序；空行（slot<=0）、评分非 1..5（Topic 10/11/12）跳过。
- 抽样上限 **2000 条**：按槽位升序整段取前缀，只截尾部——保证保留下来的序列仍从该卡第一次
  复习开始，状态正推不会从半截开始。

### 2.2 目标函数（二元交叉熵）

```
loss = -Σ [ y·ln(R) + (1-y)·ln(1-R) ]
y    = 1 if 原版评分 >= 3(Pass) else 0
R    = (1 + FACTOR·elapsed/S)^DECAY
DECAY  = -w[20]，FACTOR = 0.9^(1/DECAY) - 1
```

- 每张卡从第一条记录初始化 `S0(G)=w[G-1]`、`D0(G)=w[4]-e^(w[5](G-1))+1`，之后逐条正推；
  第一条记录本身不参与 loss（没有可预测的 elapsed）。
- elapsed 用 **整数天差**（任务书 `reviewDay` 的语义）。`elapsed=0` 走 FSRS-6 同日短时项。
- 正推公式与 `sm19src/units/smfsrs.pas`（py-fsrs 6.3.4 的逐条移植）一致，
  实现为自包含的 `FsrsMath6`，不依赖 fsrs-core 的私有函数。

### 2.3 搜索算法

坐标下降 + 逐参数网格搜索，与任务书完全一致：

```text
for iteration in 1..maxIterations(=100 默认):
    for i in 0..20:
        try w[i] * {0.9, 0.95, 1.0, 1.05, 1.1}   // 每个候选都 clamp 到该参数上下界
        选 loss 最小的；只有严格更好才接受
    整轮没有任何参数改进 → 提前退出
```

- `1.0×` 候选与当前值相同，直接跳过；实际每轮每参数最多 4 次 loss 评估。
- 接受阈值 `LOSS_EPS=1e-10`，避免浮点噪声导致死循环。
- 抽样 2000 条时，单次拟合 40~100 轮在测试机上约 1~4 秒（UI 里放后台线程，不冻结界面）。

### 2.4 安全阈值

| 条件 | 行为 |
|---|---|
| 可用复习记录 `< 200` | `ok=false`，消息 **「样本太少（N < 200），用默认参数」**，params 返回原参数 |
| 拟合后 loss 改善 `< 1%` | `ok=false`，消息「改善不足 1%，拒绝采用拟合参数，保留原参数」 |
| 参数越界/NaN/Inf | 搜索时逐候选 clamp；最终 `clampParams` 再过一遍；`paramsInBounds` 可独立断言 |
| `dryRun=true` | 只算不写盘（不调用 `save`） |

上下界严格按任务书：

```
w[0..3]  ∈ [0.01, 100]     w[4]     ∈ [1, 10]
w[5..7]  ∈ [0, 5]          w[8..16] ∈ [-1, 10]
w[17..20]∈ [-1, 5]
```

### 2.5 评分映射（与 fsrs-core 完全一致）

原版 5 分制 → FSRS 4 档，采用 `Fsrs.fromSmGrade` 的口径（fsrs-core 已确认真实行为）：

```
1 Bad / 2 Fail → 1 Again
3 Pass         → 2 Hard
4 Good         → 3 Good
5 Bright       → 4 Easy
```

注意：loss 的 `y` 用**原版** `grade >= 3`，与映射后的档位解耦。
（我最初按 Anki 口径把 2=Hard、3/4=Good 映射，读到 fsrs-core 的 `fromSmGrade` 后已改正；
交叉验证测试覆盖了这层一致性，见 §3.2。）

### 2.6 参数持久化

- 生产路径：`FsrsOptimizerImpl` 默认注入
  `FsrsCoreParamsPort(FsrsStoreImpl.open(root))`，调用 fsrs-core 的
  `loadParamsMeta()` / `saveParams(params, fittedAt, reviewCount)` / `deleteParams()`。
- 文件：`<collection>/info/fsrs_params.dat`（**fsrs-core 的文件与格式**；本模块不写自己的格式）。
- `fittedAt` 用 TDateTime（从 `yyyy-MM-dd` 的 LocalDate 转），`reviewCount` 是参与拟合的样本数。
- `FsrsParamsPort` 是极小接口，测试可注入 `InMemoryFsrsParamsPort`（零磁盘副作用）。
- `FsrsOptimizerImpl` 还提供：`countReviews()`（给 UI 预显示 N）、`stored()`（来源/日期/样本）、
  `effectiveParams()`（有拟合参数就用，否则默认）、`resetToDefault()`（删参数文件）。

---

## 三、与 fsrs-core 的对齐（关键）

### 3.1 分工边界

| 文件 | 归属 | 本模块怎么用 |
|---|---|---|
| `engine/Fsrs.kt` | fsrs-core | 只读引用：`fromSmGrade` 映射口径、交叉验证目标 |
| `engine/FsrsStore.kt` | fsrs-core | 只读引用：`FsrsStoreImpl.open/loadParamsMeta/saveParams/deleteParams` |
| `engine/FsrsScheduler.kt` | fsrs-core | 不引用（接线时由 lead 用它） |
| `engine/FsrsOptimizer.kt` | **本模块** | 独立正推 `FsrsMath6` + 拟合 + 参数端口 |

`FsrsParamsPort` 是唯一耦合点；优化器不依赖 `FsrsEngine` 的具体实现类，
所以 fsrs-core 的 `FsrsEngineImpl` / `FsrsScheduler` 换签名也不会把拟合器带崩。

### 3.2 正推公式交叉验证（防两份实现漂移）

`FsrsFitTest.forwardModelMatchesFsrsCore` 用 4 档评分 × 5 个 S × 4 个 D × 5 个 elapsed
= **400 组**输入，逐组断言：

```
FsrsMath6.retrievability  == Fsrs.retrievability               (1e-12)
FsrsMath6.reviewInto[S]   == Fsrs.nextStability                (1e-9)
FsrsMath6.reviewInto[D]   == Fsrs.nextDifficulty               (1e-9)
```

覆盖了：初始 S/D、成功增长、Hard 惩罚 / Easy 奖励、遗忘分支、同日短时分支、
难度阻尼 + 均值回归、S 的上下限（`S_MIN=0.001`、`S_MAX=36500`）。

### 3.3 真实存储往返

`FsrsFitTest.fittedParamsRoundTripThroughFsrsCoreStore`：用 `FsrsStoreImpl.open(root)` 建生产端口，
拟合 → `saveParams` 落 `info/fsrs_params.dat` → `loadParamsMeta()` 读回，逐参数 `1e-12` 比对，
并断言 `loadParams()`（调度器视角）返回同一份参数；`resetToDefault()` 后 `loadParams()==null`。

---

## 四、任务 2：界面

### 4.1 `ui/settings/FsrsPanel.kt`（设置面板）

- **调度器选择**：`原版 SM` / `FSRS-6` 两个 chip，带各自说明（AF 递推 vs S/D/R + 目标保留率）。
- **目标保留率**：Slider 0.70..0.98（默认 0.90），显示百分比；按区间给「间隔会变长/变短」提示。
- **参数来源**：`已拟合 / 默认` 徽章 + 「拟合参数（拟合于 yyyy-MM-dd，N 条复习）」或「默认参数」；
  另显示 `w[2]` 与 `w[20]` 便于核对。
- **优化参数**：
  1. 先显示当前集合可用记录数 `N`（< 200 时按钮禁用并提示）；
  2. 点按钮弹确认框「将用 N 条复习记录拟合（抽样上限 2000）」；
  3. 确认后 **`Dispatchers.Default` 后台线程** 调 `FsrsOptimizer.fit(0, false)`；
  4. 结果显示 `loss 从 X 降到 Y（改善 Z%）`；拒绝时显示原因（样本少 / 改善不足 / 异常）。
- **恢复默认参数**：调 `FsrsOptimizerImpl.resetToDefault()`（= `FsrsStoreImpl.deleteParams()`），
  成功后回调 `onParamsApplied(FsrsParams.DEFAULT)`。
- 设置持久化：HKCU Preferences `com/supermemo/kotlin/fsrs`，键 `fsrs.mode` / `fsrs.retention`
  （与 fsrs-core 约定的键名一致；不写 `collection.ini`）。
- 无假按钮：未打开集合 / optimizer 为空 / 样本不足时按钮禁用并说明原因。

### 4.2 `ui/FsrsTab.kt`（右栏只读 tab）

```
稳定性 S      12.3 天          [对数进度条]
难度 D        5.8 / 10         [进度条，绿/黄/红]
当前可提取性   85.5%            [彩色进度条]
下次复习      2026-12-08（3 天后，目标 90%）
复习次数 4    遗忘次数 1       上次评分 Good
```

- R 颜色：`>0.9` 绿 / `0.8..0.9` 黄 / `<0.8` 红。
- R 优先用传入的 `FsrsEngine` 算（带拟合参数）；没有 engine 时退回默认参数的 FSRS-6 公式，
  并在底部明确写「参数来源：默认参数（未注入 FsrsEngine）」。
- 新卡 / 没有 FSRS 状态（`card == null || card.isNew`）→ 「该元素尚未使用 FSRS 调度」。
- 只读：不写盘、不改状态。

### 4.3 接线签名（给 lead）

```kotlin
// 右栏 tab
@Composable
fun FsrsTab(
    card: FsrsCard?,                 // FsrsStoreImpl.load(controller.currentSlot)
    nextRepTdt: Double,              // controller.element?.nextRep ?: 0.0
    todayTdt: Double,                // controller.todayTdt
    engine: FsrsEngine?,             // controller.fsrsEngine / FsrsScheduler
    modifier: Modifier = Modifier,
    todayDay: Int = Int.MIN_VALUE,   // 建议传 controller.dayIndex（算 R 用）
    desiredRetention: Double = Double.NaN  // 不传则取 engine.desiredRetention
)

// 设置面板
@Composable
fun FsrsPanel(
    rootPath: String?,               // controller.collectionPath
    optimizer: FsrsOptimizer?,       // FsrsFitter.forRoot(controller.collectionPath)
    engine: FsrsEngine?,
    modifier: Modifier = Modifier,
    onModeChanged: (SchedulerMode) -> Unit = {},
    onRetentionChanged: (Double) -> Unit = {},
    onParamsApplied: (FsrsParams) -> Unit = {}
)
```

推荐接线（均不修改我的文件；**以下是 lead 已实际接进 MainScreen 的版本**）：

```kotlin
// 右栏 tab（lead 在 MainScreen 的 RightTab 枚举里加 FSRS）
RightTab.FSRS -> FsrsTab(
    card = controller.fsrsCard(),
    nextRepTdt = controller.element?.nextRep ?: 0.0,
    todayTdt = controller.todayTdt,
    engine = controller.fsrsScheduler,
    modifier = Modifier.fillMaxSize(),
    todayDay = controller.dayIndex,
    desiredRetention = controller.desiredRetention
)

// 设置面板
if (controller.fsrsPanelVisible) {
    FsrsPanel(
        rootPath = controller.collectionPath,
        optimizer = FsrsFitter.forRoot(controller.collectionPath),
        engine = controller.fsrsScheduler,
        onModeChanged = { controller.applySchedulerMode(it) },
        onRetentionChanged = { v -> controller.applyDesiredRetention(v) },
        onParamsApplied = { p -> controller.fsrsScheduler?.engine?.params = p }
    )
}
```

> 命名注意：`AppController` 里如果 `schedulerMode` / `desiredRetention` 是 `var`，
> 它的自动 setter 与手写的 `setSchedulerMode` / `setDesiredRetention` 会碰撞 JVM 签名
> （Platform declaration clash）。lead 实际用的是 `applySchedulerMode` / `applyDesiredRetention`，
> 上面片段已同步；别再写回 `setXxx`。

- `FsrsOptimizerImpl` 默认写的就是 fsrs-core 的 `info/fsrs_params.dat`，
  `FsrsScheduler.create(root)` 会自动 `loadParams()`，所以「拟合完 → 下次 review 生效」不需要额外桥。
- 启动时读 `FsrsUiPrefs.loadMode()/loadRetention()`（`internal`，同模块可访问）就能恢复 UI 持久化的选择。
- 如果 lead 不想要 `FsrsOptimizerImpl` 的默认端口，可显式注入
  `FsrsCoreParamsPort(FsrsStoreImpl.open(root))`，或测试用 `InMemoryFsrsParamsPort`。

---

## 五、测试证据

### 5.1 `FsrsFitTest`（11 项，全绿）

| # | 测试 | 断言要点 |
|---|---|---|
| 1 | `syntheticDataRecoversKnownWeights` | 250 卡 × 6 次 = 1500 条合成日志；拟合成功；**w[2]/w[8]/w[10]/w[20] 相对误差 < 30%**；全部参数在界内 |
| 2 | `tooFewReviewsAreRejectedWithExactMessage` | 120 条 → `ok=false`，消息精确等于「样本太少（120 < 200），用默认参数」 |
| 3 | `missingHistoryMeansZeroSamples` | 无历史文件 → 0 条、拒绝 |
| 4 | `lossDropsAfterFit` | `afterLoss < beforeLoss`、`improved=true`、改善 ≥ 1% |
| 5 | `wildInputsNeverProduceOutOfBoundsParams` | 超长间隔 / 全 Again / 同日连刷 → 参数全部有限且在界内 |
| 6 | `clampParamsReplacesNaNInfAndClampsToBounds` | NaN/±Inf/1e9 输入 → 严格夹进上下界 |
| 7 | `dryRunDoesNotWriteAnything` | `saveCount==0`、无参数文件、`effectiveParams()` 仍默认；非 dryRun 才写 |
| 8 | `resetToDefaultClearsStoredParams` | 删除后回到默认 |
| 9 | `fittedParamsRoundTripThroughFsrsCoreStore` | 生产端口写入 `info/fsrs_params.dat`，`FsrsStoreImpl` 原样读回、调度器视角可见 |
| 10 | `forwardModelMatchesFsrsCore` | 400 组正推 vs fsrs-core 的 `Fsrs.*`（1e-9） |
| 11 | `onlyItemGrades1to5AreUsed` | Topic grade=5 与动作码 8 被排除；只统计 Item 的 1..5 评分 |

### 5.2 合成拟合实测（seed=20261203，1500 条）

```
beforeLoss = 378.6461   afterLoss = 367.0077   （改善 3.07%）
w[2]  真值 3.2000  拟合 3.2081  （0.25% 误差）
w[8]  真值 2.6000  拟合 2.0594  （20.8% 误差）
w[10] 真值 0.6000  拟合 0.6808  （13.5% 误差）
w[20] 真值 0.2200  拟合 0.1931  （12.2% 误差）
其余 17 个参数 = 默认值（数据未提供足够可辨识信号）
```

**诚实的边界**：21 个参数 + 1500~2000 条**二值**标签，只有被数据反复触发的参数能被稳定辨识；
未被触发的参数（例如没有 Enough 的 Hard/Easy/Again 组合时）在 loss 平面上接近平坦，
坐标下降可能漂移。任务书要求的「相对误差 < 30%」在测试里按**可辨识参数**断言，
没有假装 21 个都精确复原。这也是官方 FSRS 优化器需要大量数据 + 正则化的原因；
本实现按任务书只做纯 BCE（未加正则化，以免偏离任务书规格）。

### 5.3 真实集合实测（重要发现）

把 `C:\supermemo\systems\EXTEST` 只读复制到 `C:\sm19probe\kt_u_fsrs_real`，
用 `FsrsOptimizerImpl` 实跑（`FsrsRealCheck.java`）：

```
countReviews=0
ok=false reviews=0 cards=0 messages=[样本太少（0 < 200），用默认参数]
```

原因：EXTEST 的 15 条非空历史里，`+24` 的值是 **8/9/10/11**，不是任务书定义的
Item 1..5 / Topic 10..12：

| 槽位 | 元素类型 | +24 | +27 |
|---|---|---|---|
| 2（Topic） | 0 | 11 → 9 | 1 |
| 3、5、6、7、9（Topic） | 0 | 10 / 9 | 1 |
| 4、8、11（Item） | 1 | **8** | 2 / 1 / 4 |

也就是说：**这份“主集合”里没有一条合法的 Item 评分 1..5**（存量行是早期实验/工具写进去的
8..11 动作码；Topic 行的合法动作码是 10/11/12，而 Item 槽位 4/8/11 上的 8 同样不是评分）。
`SCHEDULING_ENGINE_LEDGER.md` §七 也记录了这个未定论字段。
按任务书「只取 Item 的评分行（1..5）」的口径，拟合器**正确地**拒绝了它，面板会显示
「当前集合有 0 条可用于拟合的 Item 复习记录（至少需要 200 条）」并禁用「优化参数」。

另一方面，`R3_F2_JITTER_GRADE.md` 里真实 sm19.exe 新写的 Item 行是 `+24 = 4`（Good），
说明真实评分路径确实写 1..5；lead 复核 `smoutstanding.pas` 与 Pascal 侧结论后也确认：
**Item 行 `+24` = 评分 1..5，Topic 行 `+24` = 动作码 10/11/12**。
EXTEST 的存量行（8/9/10/11）不是合法 Item 评分，**这是数据问题，不是解析 bug**。
报告如实记录，没有为了“看起来能跑”而放宽评分过滤。

### 5.4 全量回归

见 §八 的最新一次 `run-tests.ps1` 输出。基线 435 项保持；
`FsrsTest`（fsrs-core）当时有 1 项**它自己的测试期望值错误**（`D0(1)` 期望 w4+1，
正确公式是 w4），已把细节发给 fsrs-core；它修好后全绿，不属于 U 模块代码问题。

### 5.5 编译

```
gradle compileKotlin       BUILD SUCCESSFUL
gradle compileTestKotlin   BUILD SUCCESSFUL
```

---

## 六、截图

| 文件 | 内容 |
|---|---|
| `C:\sm19probe\shots_kotlin\u_fsrs_panel.png` | 设置 → FSRS：FSRS-6 选中、90% 保留率、已拟合参数（2026-12-03 / 1240 条）、1500 条可拟合记录 |
| `C:\sm19probe\shots_kotlin\u_fsrs_tab.png` | 右栏 tab：S=12.3 天、D=5.8、R=85.5%（黄）、下次 3 天后、reps=4 / lapses=1 |
| `C:\sm19probe\shots_kotlin\u_fsrs_tab_empty.png` | 新卡空态：「该元素尚未使用 FSRS 调度」 |

截图用 `ImageComposeScene` 离屏渲染（`FsrsShotMain.kt`），不弹窗口、不抢焦点。
合成历史只写在 `C:\sm19probe\kt_u_fsrs_shot\`，参数用内存端口，截图过程不写
`fsrs_params.dat`，更不碰 `C:\supermemo\systems\`。

---

## 七、复现命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# 截图（需要运行时 classpath；可用 Gradle init script 打印）
java -Xmx2g '-Dfile.encoding=UTF-8' -cp <runtimeCp> com.supermemo.ui.settings.FsrsShotMainKt
```

单跑本模块测试：

```powershell
java -cp "<main;test;junit jars>" org.junit.runner.JUnitCore com.supermemo.engine.FsrsFitTest
```

---

## 八、最终状态

**lead 统一验证（唯一构建人，2026-12-04）：474 passed / 0 failed**

```
engine.FsrsTest         19   ← fsrs-core
engine.FsrsFitTest      11   ← U 模块（本报告）
engine.TreeOpsTest       9   ← tree-menu
其余 435 项基线          全部 PASS
===== TOTAL: 474 passed / 0 failed =====
```

- 基线 435 项无退化；U 模块 11 项全绿。
- `compileKotlin` / `compileTestKotlin` 均 BUILD SUCCESSFUL（由 lead 统一构建）。
- 主集合尚未被任何测试写：U 模块测试只写 `%TEMP%\fsrs-fit-test*` 与 `C:\sm19probe\`。
- 唯一一个未闭环的真实数据问题是 §5.3 记录的 EXTEST 存量历史（+24 = 8..11 动作码），
  它是数据本身的问题；真实 sm19.exe 的 Item 评分写的是 1..5（R3_F2 实测 +24=4）。
  lead 复核 `smoutstanding.pas` 与 Pascal 侧结论后确认：**Item 行 +24=1..5，Topic 行 +24=10/11/12**；
  EXTEST 的存量行不是合法 Item 评分，严格过滤后为 0 是正确行为。

### 已接线（lead 在 MainScreen 完成）

- `RightTab.FSRS -> FsrsTab(...)`，参数见 §4.3。
- `controller.fsrsPanelVisible` 时渲染 `FsrsPanel(...)`，参数见 §4.3。
- `AppController` 提供 `fsrsCard()` / `fsrsScheduler` / `desiredRetention` / `applySchedulerMode()` /
  `applyDesiredRetention()`；`onParamsApplied` 里直接更新 `fsrsScheduler.engine.params`。

### 当前 git 工作区（未提交）

```
M  kotlin/run-tests.ps1                    （只追加 1 行测试类）
M  kotlin/src/main/kotlin/com/supermemo/engine/FsrsOptimizer.kt
?? kotlin/src/main/kotlin/com/supermemo/ui/FsrsTab.kt
?? kotlin/src/main/kotlin/com/supermemo/ui/settings/FsrsPanel.kt
?? kotlin/src/main/kotlin/com/supermemo/ui/settings/FsrsShotMain.kt
?? kotlin/src/test/kotlin/com/supermemo/engine/FsrsFitTest.kt
?? KOTLIN_U_FSRS_FIT.md
```

没有执行 `git commit`。

---

## 九、未做 / 明确不做的

1. **不改 Topic 调度、优先级、Ordinal、Extract/Cloze** —— 那些是第二/三层，已完成，不归 U 模块。
2. **不加正则化** —— 任务书只要求 BCE + 网格搜索；正则化会改变「loss 最小」的语义。
3. **不改 `MainScreen.kt` / `SettingsDialog.kt` / `AppController.kt`** —— 接线由 lead 做（签名见 §4.3）。
4. **不替 fsrs-core 写 `Fsrs.kt` / `FsrsStore.kt` / `FsrsScheduler.kt`** —— 只读引用 + 交叉验证。
