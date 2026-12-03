# Kotlin 迁移阶段 2 · E 模块报告：Item 复习会话与学习流程

> 日期：2026-12-03
> 模块：E（learning-flow）
> 文件所有权：`engine/Session.kt`、`engine/ItemReview.kt`、`ui/learn/**`、
> `src/test/kotlin/com/supermemo/engine/SessionTest.kt`
> （另按 lead 指示在 `run-tests.ps1` 的 `$tests` 数组**追加**了 SessionTest 一行）
> 未改：`core/**`、`data/**`、阶段 1 的其余 `engine/*.kt`、`ui/` 下 `learn/` 以外的文件、
> `reader/**`、`tools/**`、`build.gradle.kts`。未写 `C:\supermemo\systems\`，未 git commit。

---

## 一、一句话结论

**学习会话已经能真的跑**：按 `priority.sub` 顺序混排到期 Topic/Item；Topic 只有
`Next repetition / Done / 跳过`，Item 必须先翻面再五档评分；每个动作都真的进
`LearningEngine` → 两阶段提交，全部做完显示「做了几张 / 各档几个 / 用时」。
`SessionTest` **15 项全绿**；全量 `run-tests.ps1` **230 passed / 0 failed**（含本模块 15 项）。

---

## 二、交付物

| 文件 | 行数 | 内容 |
|---|---|---|
| `src/main/kotlin/com/supermemo/engine/ItemReview.kt` | ~230 | 单卡 Q/A 翻面状态机（Topic / 普通 Item / Cloze Item 三态） |
| `src/main/kotlin/com/supermemo/engine/Session.kt` | ~470 | `DefaultLearningSession`（`LearningSession` 实现）+ `SessionStats` + 到期/排序纯函数 |
| `src/main/kotlin/com/supermemo/ui/learn/SessionScreen.kt` | ~400 | 会话主界面（进度 / 卡片 / 工具栏 / 结束统计 / 键盘） |
| `src/main/kotlin/com/supermemo/ui/learn/SessionCardView.kt` | ~270 | 问题面 / 答案面（不同底色）+ 轻量 HTML→AnnotatedString（Cloze 红/绿） |
| `src/main/kotlin/com/supermemo/ui/learn/SessionToolbar.kt` | ~180 | 底部操作条（Topic / Item 两套按钮） |
| `src/main/kotlin/com/supermemo/ui/learn/SessionWindow.kt` | ~55 | 独立窗口入口（MainScreen 集成用，见 §八） |
| `src/main/kotlin/com/supermemo/ui/learn/SessionPreview.kt` | ~65 | 预览入口（开发/截图用，不是主程序） |
| `src/main/kotlin/com/supermemo/ui/learn/SessionSmoke.kt` | ~95 | 截图辅助：在集合**副本**上造一张本移植单正文 Cloze，并用 `putQueueOrder` 放队首 |
| `src/test/kotlin/com/supermemo/engine/SessionTest.kt` | ~430 | 15 项单元测试 |

`LearningSession` / `SessionCard` / `SessionProgress` 全部来自 `core/Contracts2.kt`，未改契约。

---

## 三、原版语义 → Kotlin 的逐条对照

### 3.1 队列构建（`uLearnForm.pas` `SelectDueElements` / `SortCandidates`，P10 定稿）

| 原版 | 本实现（`Session.kt`） |
|---|---|
| 只收 `SM_TYPE_ITEM` / `SM_TYPE_TOPIC` | 只收 `ElementType.ITEM/TOPIC` |
| 跳过空槽、`+1 = 2`（Done 退役）、旧式 Done（`reps=0 && interval=0 && +1<>0`） | `isDue()` 同口径（`ElementView.isRetired` / `state` / `reps+interval`） |
| 新卡（`reps=0`、`AIncludeNew=True`）收 | 收（pending 且 `dayIndex(lastRep)+0 <= today`） |
| 到期 = `Trunc(+20 + interval) <= Trunc(today)` | `floor(lastRep) - floor(dayZero) + interval <= todayDayIndex`；`lastRep=0` 视为现在到期 |
| 排序主键 = `priority.sub` 位置（不在队列排最后） | 同 |
| 次键 = Contents 深度优先序 → reps 多的先 → 槽位小的先 | 同（`treeOrder()` 迭代 DFS，fallback 按槽位升序） |
| Topic/Item **混排** | 同（同一个 sorted 列表，不按类型分组） |

`start(slots)`：`slots` 为空 = 扫全集合今天的到期元素；非空 = **只保留其中到期的**
（未到期的剔除，见测试 1）。队列在 `start` 时固定为快照，之后不再读 `priority.sub`。

### 3.2 卡片与翻面（`uLearnForm.ReadFacesOf` / `ShowAnswer` / `GradeSM`）

| 原版 | 本实现（`ItemReview.kt`） |
|---|---|
| Topic 显示正文，只有 Next repetition | `Kind.TOPIC`：`reveal()` 返回 false，`grade()` 直接拒绝 |
| Item 显示问题面，`ShowAnswer` 后出现评分 | `Phase.QUESTION → ANSWER → GRADED`；`grade()` 强制先 `reveal()` |
| Item 双组件：Q=displayAt 255 / A=displayAt 223 | 契约只有一条正文：Cloze 用 `Clozer.questionViewOf/answerViewOf`；普通 Item 答案为同一段正文（= 原版「答案组件为空 → answer=question」兜底） |
| Cloze 答案区只有那个词（P11） | `SessionCard.answer = Clozer.clozeWordOf(body)`；整段上下文留在 `ItemReview.answerHtml` |
| Enter/Space：未翻面=ShowAnswer，已翻面=Good(4) | 同（UI 键盘） |
| 1..5 = Bad..Bright，Esc=结束 | 同 |

`Topic` 给五档评分会被引擎与 `ItemReview` **双层拒绝**（阶段 1 实测：
`slot N is not an Item (type=0); use nextRepetition for Topics`），测试 3 断言了这一点。

### 3.3 动作与写盘

| 动作 | 调用 | 成功后 |
|---|---|---|
| `显示答案` | `revealAnswer()`（纯内存，不写盘） | 显示答案面 + 出现五档 |
| `1..5` | `gradeCurrent(g)` → `LearningEngine.gradeItem(slot,g)` | 自动 advance |
| `Next repetition` | `nextRepetition()` → `LearningEngine.nextRepetition(slot)` | 自动 advance |
| `Done`（Topic） | `doneTopic()` → `LearningEngine.doneTopic(slot)` | 自动 advance |
| `跳过`（Topic） | `skipCurrent()`（不碰引擎/不写盘） | advance，元素仍到期 |
| `结束 / Esc` | 退出界面（已写盘的保留） | — |

统计：`reviewed / skipped / answersShown / topicNext / topicDone / gradeCounts[1..5] /
elapsedMs / finished`，由 `stats()` 返回；界面结束时全部展示。

---

## 四、测试

### 4.1 SessionTest（15 项，全绿）

覆盖任务书 7 条要求 + 额外边界：

1. `sessionOnlyIncludesDueElements` —— 未到期不进；显式传入也会被剔除
2. `newPendingElementIsDueNowAndIncluded` —— 新卡（原版 AIncludeNew）今天到期
3. `sessionIgnoresRetiredAndNonLearningTypes` —— 退役 Topic / Concept / 非学习类型不进
4. `emptyDueSetDoesNotStartASession` —— 0 到期 → start=false、isFinished、提示语
5. `sessionOrderFollowsPrioritySubNotDueDate` —— 顺序 = priority.sub（不是到期时间），混排
6. `topicHasNoFlipAndNoFiveGradeEntry` —— Topic 无翻面、无五档；引擎也拒绝
7. `itemMustBeRevealedBeforeGrading` —— 未翻面拒绝；不写 reps / 历史 / 事务
8. `gradingAutoAdvancesAndProgressIncrements` —— 评分自动前进、进度递增、队列是快照
9. `everyCardGradedFinishesTheSession` —— 全部做完 isFinished、current=null、统计正确
10. `topicDoneRetiresAndAdvances` —— Done 退役 + 前进
11. `clozeCardAnswerIsOnlyTheWord` —— 答案面 = `second`，问题面不含该词、含 `[...]`
12. `plainItemFlipsToTheSameBody` —— 普通 Item 无独立答案区、翻面同一段正文
13. `skipAdvancesWithoutWritingAnything` —— 跳过不提交事务、不写历史
14. `statsTrackAnswersGradesAndElapsed` —— 看答案/各档/用时（时钟注入）
15. `restartingResetsTheSessionState` —— 重新 start 归零

运行方式（编译完立即跑，避免共享 `build/` 被并发构建清空）：

```powershell
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

### 4.2 全量回归（230 项，0 失败）

```
PASS  data.Real48Test                  10   PASS  engine.SchedulerTest        18
PASS  data.ExtestReadTest               9   PASS  engine.ExtractorTest        14
PASS  data.RegistryComponTest           8   PASS  engine.ClozerTest           11
PASS  data.TwoPhaseCommitTest           5   PASS  engine.CommandsEngineTest    16
PASS  data.CollectionStoreWriteTest    18   PASS  engine.WorkloadPriorityTest  22
PASS  data.TxScope2Test                17   PASS  engine.StatsTest             17
PASS  engine.SessionTest               15   PASS  engine.KnowledgeTest          6
PASS  engine.ImportTest                14   PASS  reader.HtmlOffsetTest         6
PASS  reader.HtmlStyleTest              4   PASS  reader.HtmlTextStripTest    12
PASS  reader.OffsetBridgeTest           5   PASS  reader.PlainTextToHtmlTest   3
                    ===== TOTAL: 230 passed / 0 failed =====
```

（本模块新增 15；其余是阶段 1 基线 + 其他 stage-2 agent 的测试类。）

---

## 五、实测截图（真实 EXTEST 副本，鼠标点击真按钮）

集合：`C:\supermemo\systems\EXTEST` 的副本 → `C:\sm19probe\kt_e_coll\EXTEST`
（只读源集合；所有写盘都发生在副本上）。

| 截图 | 内容 | 证据 |
|---|---|---|
| `C:\sm19probe\shots_kotlin\e_01_cloze_question.png` | Cloze Item（槽位 #12）问题面 | `1 / 11`、`Cloze` 徽章、`BBB [...] paragraph`（`[...]` 红色），底部只有「显示答案 / Space / 结束」 |
| `C:\sm19probe\shots_kotlin\e_02_cloze_answer.png` | 翻面后的答案面 | 答案区**只有 `second`**（大号绿字），问题区仍在；底部变成五档评分；状态行「答案已显示：1 Bad … 5 Bright」 |
| `C:\sm19probe\shots_kotlin\e_03_after_grade.png` | 点 `4 Good` 之后 | 进度 `2 / 11`，自动跳到 #8；状态行 `Item grade(#12, 4): reps 1 -> 2, interval 1 -> 4 d, AF 3.9199… -> 2.587…, ratio=4.0, history row 16` |
| `C:\sm19probe\shots_kotlin\e_04_topic_card.png` | Topic（槽位 #9） | `3 / 11`、`Topic` 徽章、底部 `Next repetition / Done / 跳过 / 结束`，**没有五档**；状态行是上一张 Item 的真实写盘结果 |
| `C:\sm19probe\shots_kotlin\e_05_topic_next.png` | 点 `Next repetition` 之后 | `4 / 11`、跳到 #10；状态行 `Topic next(#9): interval 4 -> 8 d, AF 1.6441 -> 1.7187, ratio=2.0, history row 18` |
| `C:\sm19probe\shots_kotlin\e_06_finished.png` | 全部做完 | `11 / 11`、`已完成`；统计：复习卡片 11/11、看答案 4 次、跳过 0、Topic Next repetition 7 · Done 0、Good 4 张、用时 3 分 21 秒 |
| `C:\sm19probe\shots_kotlin\e_01_question.png` / `e_02_answer.png` | **普通 Item**（EXTEST 自带 #8） | 问题面/答案面显示同一段正文 —— 这是普通 Item 的正确兜底（原版数据的 Q/A 是两个组件，见 §七-2） |

### 5.1 写盘核对（会话结束后读副本）

```
RepetitionHistory.dat: 585 → 1014 字节（15 → 26 行，+11 行 = 4 次 Item 评分 + 7 次 Topic next）
slot 12 Item : reps 1→2, interval 1→4,  lastRep=now, historyRow 16
slot  8 Item : reps 1→2, interval 1→4,  lastRep=now, historyRow 17
slot 11 Item : reps 1→2, interval 3→12, lastRep=now, historyRow 20
slot  4 Item : reps 1→2, interval 3→12, lastRep=now, historyRow 25
slot  9 Topic: reps 1→2, interval 4→8,  lastRep=now, historyRow 18
slot 10 Topic: reps 1→2, interval 4→8,  lastRep=now, historyRow 19
slot 7/6/5/3/2 Topic: interval → 2/2/2/11/2, reps 1→2
priority.sub: [12,8,9,10,11,7,6,5,3,4,2,1]（会话前后不变）
```

> 复现截图：`C:\sm19probe\e_preview_private.gradle`（私有 buildDir，避免并发清 `build/`）、
> `C:\sm19probe\e_shot.ps1`（置顶 + 点击 + 截图）、
> `SessionPreview` / `SessionSmoke`（见 §九）。

---

## 六、与任务书的差异（有依据的纠正）

| 任务书口径 | 实测/原版 | 处理 |
|---|---|---|
| 「做完的元素由 LearningEngine 内部挪到队尾」 | **不成立**。阶段 1 的 `Commands.gradeItem` / `topicNextRepetition` / `doneTopic` 都没有调 `moveToQueueTail`；Pascal 侧 `MoveToQueueTail` 只在 `smcommands.pas` 的 Remember/Reschedule/Queue（行 874/954/1015）里调用，评分流程不重排。任务书这句可能是把「三命令」的写盘语义泛化了 | 会话**不**做重排（快照 + 忠实原版）；测试 8 只断言进度、不断言队尾。`TxScope2.putQueueOrder` 现已实现，但没有用它来偏离原版 |
| 「Cloze 的 Q/A 用 questionViewOf / answerViewOf」 | 函数名与签名和任务书一致；`answerViewOf` 是**整段上下文**（露词后的正文），而原版 P11 的答案面**只有那个词** | `ItemReview.answerHtml = answerViewOf(body)`（保留上下文），`SessionCard.answer = clozeWordOf(body)`（只有词，测试 11 断言） |
| `putQueueOrder` 未实现 → 降级「不重排」 | 现已实现（A 模块），但原版评分不重排 | 仅 `SessionSmoke`（截图辅助）用它把示例卡放队首；生产会话不用 |

---

## 七、已知限制 / 待补（诚实记录）

1. **普通 Item 的独立答案面读不出来**（阻塞项，属 A/B 层）：原版 Item 的 Q/A 是两个 HTML
   组件（`displayAt = 255 / 223`）。`CollectionReader.body(slot)` 只返回第一个 HTML 组件，
   所以 EXTEST 自带的 slot 4/8/11 翻面后显示的还是问题面同一段正文（截图 `e_02_answer.png`）。
   本移植自己 Cloze 出来的 Item 是单正文形态（Q+A 同一段），Q/A 分离正常。
   **待补**：在 `CollectionReader` 暴露「按 displayAt 取组件面」的读接口（等价
   `uLearnForm.ReadFacesOf`），E 侧 `ItemReview.of` 就能直接分流。
2. **Drill 模式未做**：原版 `LearnSessionStart(drill=True)` 评分不落盘（`uLearnForm` 的
   `LrnSessionDrillMode`）。任务书未要求，`DefaultLearningSession` 没有 drill 开关。
3. **Item 的 Done**：原版 Done 对所有元素可用；任务书只要求 Topic。当前 Item 调用
   `doneTopic()` 会被拒绝（提示用评分/Queue）。队列侧 Item 的退役/重排属 B/A 模块。
4. **会话结束不重排队列**：`putQueueOrder` 已经可用，但原版评分不重排（见 §六）；
   如果 lead 希望「把没做的卡放回队尾」这是一个产品决策，可在 `SessionScreen` 退出时加一次
   `putQueueOrder`（不属于原版行为）。
5. **正文渲染是轻量 HTML→Text**：`SessionCardView` 用一个 ~80 行的解析器去标签、保留换行、
   给 `.cloze`（红）`.clozed`（绿）上色；不含图片/表格/链接。富文本阅读器 `reader/ReaderView`
   没有复用（它会带选区交互，且不认 cloze 的 class 配色）。需要时可替换为 ReaderView。
6. **键盘依赖窗口焦点**：真实交互下 Space/1..5/Esc 正常；无人值守截图时 `SendKeys`
   偶尔会因前台窗口被抢而丢键，所以截图驱动改用「置顶 + 鼠标点击按钮」。
7. **MainScreen 未接线**：`ui/` 下除 `learn/` 之外的文件不归本模块改。集成入口已备好：
   ```kotlin
   if (sessionOpen) {
       LearningSessionWindow(controller) {
           sessionOpen = false
           controller.refreshCollection()   // 会话写过盘 → 刷新树/统计
       }
   }
   ```
8. **并发构建会清共享 `build/`**：本模块截图/验收用私有 buildDir（`C:\sm19probe\kt_e_privbuild`）。
   共享构建请用 quote 过的 `'-Pkotlin.incremental=false'` +
   `'-Dkotlin.compiler.execution.strategy=in-process'`；否则增量缓存损坏时会出现
   `source file not found: F:\Projects\u9006u5411\...` 这种路径转义错误（禁用增量即可自愈）。
9. **A 层新元素默认「明天到期」**：真实 `ElementInfo.newElementRecord` 写
   `state=1 / reps=1 / interval=1 / lastRep=now`，所以刚 Cloze 出来的 Item 今天不进会话
   （FakeCollection 是 `PENDING/0/0`，两边不一致）。截图用的副本由 `SessionSmoke` 把示例卡
   `lastRep` 回拨到集合首日，仅为演示；不是会话逻辑问题。

---

## 八、集成方式（给 lead / MainScreen）

```kotlin
// 1) 状态：var sessionOpen by remember { mutableStateOf(false) }
// 2) 菜单/按钮：sessionOpen = true
// 3) 浮层：
if (sessionOpen) {
    LearningSessionWindow(controller) {
        sessionOpen = false
        controller.refreshCollection()
    }
}
```

`SessionScreen` 也可以直接嵌进任意布局（不需要独立窗口）：

```kotlin
SessionScreen(
    controller = controller,          // reader + engine 为 null 时显示「不可用」而不是假数据
    initialSlots = emptyList(),       // 空 = 今天全部到期
    onExit = { /* 关闭 */ }
)
```

---

## 九、复现命令

```powershell
# 1) 编译（私有 buildDir，不抢共享 build/）
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g --init-script C:\sm19probe\e_preview_private.gradle compileKotlin `
    --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'

# 2) 在副本上造单正文 Cloze 示例（只对副本，会写盘）
& $g --init-script C:\sm19probe\e_preview_private.gradle makeClozeSample `
    '-Pcoll=C:\sm19probe\kt_e_coll\EXTEST' --no-daemon --offline '-Pkotlin.incremental=false'

# 3) 打开会话预览窗口
& $g --init-script C:\sm19probe\e_preview_private.gradle runSessionPreview `
    '-Pcoll=C:\sm19probe\kt_e_coll\EXTEST' --no-daemon --offline '-Pkotlin.incremental=false'

# 4) 截图（置顶 + 可选点击）
powershell -NoProfile -ExecutionPolicy Bypass -File C:\sm19probe\e_shot.ps1 `
    -Title "*学习会话*" -Out "C:\sm19probe\shots_kotlin\e_06_finished.png"

# 5) 全量测试（共享构建；编译完立刻跑）
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

---

## 十、结论

- 功能组 6/7/11 的「执行路径」闭环：**界面按钮 → DefaultLearningSession → LearningEngine → 两阶段写盘**，没有空实现。
- 原版关键语义（按 priority.sub 混排、Topic 无评分、Item 先翻面、Cloze 答案只给词）在代码与 15 项单测中都有断言。
- 唯一影响观感的是「原版自带 Item 的独立答案组件读不到」——属数据层读接口能力，
  已在 §七-1 给出明确待补项与接入点。
