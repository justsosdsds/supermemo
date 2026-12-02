# 增量阅读完整工作流端到端验证（研究任务 C2）

- **目标**：把「导入 → 摘录 → 挖空 → Topic 调度 → Topic Done → Item 评分 → 队列/workload → 跨天」串起来跑一遍，
  找出**只有串联时才暴露**的问题。
- **被测对象**：只测我们自己的构建 —— `sm19src\units\*.pas`（与 `sm19src\sm19.exe` 同一套单元）。
  **全程没有启动原版 GUI**，也没有做任何「和原版逐项对照」的 GUI 操作。
  原版语义的证据全部来自**只读的数据文件**（`C:\supermemo\systems\EXTEST` 的 `info\*.dat` / `registry\*.rtx`）。
- **驱动方式**：不驱动 GUI。写 `sm19src\tools\testworkflow2.pas`（控制台程序）直接调用底层单元
  （`smbatchimp.ImportDocuments` / `smextract.ExtractElement` / `smcloze.ClozeElement` /
  `smelwindlearn.LearnRepeatTopic|LearnGrade|LearnDone` / `smcommands` / `smpriority` / `smworkload` / `uLearnForm`）。
- **实验副本**：`C:\sm19probe\IR2_RUN4`（+ `IR2_RUN4.Kno`），由 `C:\supermemo\systems\EXTEST`（+ `.Kno`）整棵复制。
  `C:\supermemo\systems\` 只读，未改动。
- **一次运行**：`testworkflow2.exe C:\sm19probe\IR2_RUN4` → **324 项检查，56 项 FAIL**。
  原始输出：`work\ir2\run4_out.txt`（38 KB）；调用轨迹：`work\ir2\run4_trace.log`。
- 结论标注：**【实测】** = 本次运行/数据文件里直接读到的；**【推断】** = 由实测推出的原因或原版语义。
- 阅读约定：下文的「实测」列**全部**是本轮运行从磁盘读回的字节值（【实测】）；
  「预期」列若引用 EXTEST 原始集合的元素记录/历史/正文，也都是**从原始集合文件直接解析**的（【实测】基准），
  只有明确写【推断】的才是推测。

---

## 0. 方法与环境

### 0.1 为什么用测试程序而不是 GUI

GUI 程序没有 stdout，`--click=extract|cloze` 只能点按钮、看不到中间量；而且 `TGetIntervalDlg`
这类模态框会把自动化拖死（前一个 agent 的教训）。测试程序直接调用**和 exe 同一批 .pas**，
每一步都能读回 `ElementInfo.dat / contents.dat / compon.dat / registry\Text.* / RepetitionHistory.dat`，
所以「预期 vs 实测」可以逐字段核对。GUI 里唯一被跳过的是「点按钮 → handler」这一层接线，
而那层在 Extract/Cloze 的单点测试里已经验过。

### 0.2 原版「新建元素长什么样」的基准（来自原始集合数据，不是 GUI）

`C:\supermemo\systems\EXTEST` 里 11 个活元素（由原版创建）：

| slot | 类型 | status(+1) | reps(+12) | interval(+16) | AF(+28) | ratio(+34) | 历史(+40) | 创建(+20) |
|---|---|---|---|---|---|---|---|---|
| 2 | Topic | 1 | 1 | 1 | 1.1905 | 1.0 | 4（**自己的**第 4 行） | 46348.078319 |
| 3 | Topic | 1 | 1 | 6 | 1.68358 | 6.0 | 5 | 46348.084333 |
| 4 | Item | 1 | 1 | 3 | **3.92** | 3.0 | 6 | 46348.537392 |
| 5..11 | Topic/Item | 1 | 1 | 1..4 | 1.2 / 3.92 | … | 7..13 | … |
| 12,13 | 空槽 | 3 | 0 | 0 | — | — | — | — |

**【实测】**（对 `IR_ORIG` 的 118 字节记录与 39 字节历史的解析）

由此得到本轮判定「新元素正确性」的三条硬基准（**不是** reps=0/interval=0）：

1. 新元素 `status(+1) = 1`、`reps(+12) = 1`、`interval(+16) ≥ 1`、`ratio(+34) = new/old`；
2. `+40` 指向**它自己**最后一条 RepetitionHistory 行（新元素 = 它自己的创建/首次重复行，绝不是别人的行）；
3. `+20` 是**它自己**的创建时刻；`RepetitionHistory.dat` 的 `+0` 是**槽位号**（不是 titleTextId）；
   `repetitions.dat[slot-1] = interval + 1`（11 个活元素逐个吻合：1→2、6→7、3→4…）。

### 0.3 原版「摘录子元素的正文」基准

EXTEST 的 contents 树：root(1) → slot2（文章）；slot2 的子元素是 3、4、5、6。

- **slot 3**（文章的子元素，Topic）：正文 = `"BBB second paragraph"`（**20 字，只有选中那段**）；
  **slot 9**：正文也是 `"BBB second paragraph"`；两者的正文/标题共用同一条文本记录（useCount=4）。
- slot 2（父文章）正文 = `"AAA first paragraph \r\nBBB second paragraph\r\nCCC third paragraph"`，
  挖空后 = `"…\r\nBBB [...] paragraph\r\n…"`。

**【实测】** → 摘录子元素的正文**必须只是选中的那一段**，父元素保留全文并打标记。

---

## 1. 第 1 步：导入（`smbatchimp.ImportDocuments`）

**执行**：4 个素材文件（1 HTML + 3 TXT），`CreateNode=True`、`NodeTitle='IR workflow import'`。

**【实测】结果**：
```
IMPORT|nodeSlot=12|slots=[13,14,15,16]|docSlots=[13,14,15,16]   created=4 failed=0
```
导入后 16 个活元素（原 11 + 导入节点 12 + 文档 13..16）。

| 检查项 | 预期（原版语义） | 实测 | 一致? |
|---|---|---|---|
| 建出元素数 | 4 | 4（+1 个导入节点） | ✅ |
| 类型 | Topic(0) | 0 | ✅ |
| 标题（HTML 用 `<title>`） | 间隔重复：从遗忘曲线到增量阅读 | 同 | ✅ |
| 标题（TXT 用首行） | 增量阅读的四个动作 | 同 | ✅ |
| 正文挂对（HTML 段落/纯文本） | 首段与末段都在 | 都在（746 字 / 277 字 / 223 字 / 493 字） | ✅ |
| `contents.dat` 父子 | parent=12，节点 children=4，树自洽 | 同，`VerifyContents(...,True)` 过 | ✅ |
| `status(+1)` | 1（原版新元素） | 1 | ✅ |
| `reps(+12)` | 1 | 1 | ✅ |
| `interval(+16)` | ≥1（原版首个 Topic=1） | 1 | ✅ |
| `AF(+28)` | Topic 1.2 | 1.2000000000007 | ✅ |
| `+20` 创建时刻 | **= 现在** | **46348.078319（2026-11-22 01:52:47）** | ❌ |
| `+40` 历史行号 | **0 或自己的行** | **4（= slot2 上次复习行）** | ❌ |
| `priority.sub` 有它们 | 有（否则不进阅读队列） | **没有**（队列仍 11 条，活元素 16） | ❌ |
| `repetitions.dat` | `interval+1 = 2` | slot13=0，slot14..16 **文件没扩展（缺失）** | ❌ |
| 历史行 | 不新增 | 15 行不变 | ✅ |

**根因【实测+推断】**：`smwrite.NewElementRecord` 以「模板整条记录」为底稿，只覆盖
`+0/+1/+2/+6/+28/+103`，**`+12/+16/+20/+34/+40` 全部从模板继承**；
`smbatchimp.TemplateRecordOf` 选的是集合里**第一个活 Topic**（这里是 slot2，`+40=4`、`+20=46348.078319`）。
所以导入的文章一出生就声称「我上次复习是 slot2 那一行、我创建于 2026-11-22」。

**队列为什么为空**：`smbatchimp` 全文没有写 `info\priority.sub`（grep 无 `priority` 写入点）。
反面参照：UI 的「Add new」（`uContents.pas:3835`）会显式把新元素追加进 `priority.sub`。

---

## 2. 第 2 步：摘录（`smextract.ExtractElement`）

**执行**：在文章（slot13）中选中 `SM-17 和 SM-18 改为直接建模记忆的稳定性 S 与可提取性 R。`

**【实测】结果**：
```
EXTRACT|parent=13|child=17|titleId=27|childBodyId=29|oldParentBody=20|newParentBody=28
EXTRACT|childBodyChars=746|selectionChars=37
```

| 检查项 | 预期（原版语义） | 实测 | 一致? |
|---|---|---|---|
| 子元素建出 | 新 slot 17，type=Topic | 17 / 0 | ✅ |
| 子元素标题 | 去标签、折成单行的选中段 | 37 字，正确 | ✅ |
| **子元素正文** | **只有选中的 37 字**（EXTEST slot3） | **746 字 = 整篇带标记的父文** | ❌ |
| 源元素正文被标记 | 出现 `<SPAN class=extract>` | 出现；父正文 20→28 记录 | ✅ |
| contents 父子 | parent=13，article children +1 | 同 | ✅ |
| 树自洽 | `VerifyContents(...,True)` | 过 | ✅ |
| 子元素 `status/reps/iv/AF` | 1 / 1 / 1 / 1.2 | 1 / 1 / 1 / 1.2 | ✅（但 reps/iv 是「继承来的巧合」） |
| 子元素 `+40` | 0 或自己的行 | **4**（继承父的） | ❌ |
| `priority.sub` | 有 | **没有** | ❌ |
| `repetitions.dat` | 2 | **缺失** | ❌ |
| 历史行 | 不新增 | 15 行不变 | ✅ |

**根因【实测】**：`smextract.pas:1017-1018` —— 子正文写入的是 `MarkedBody`（整篇带标记的父文），
不是 `SelText`。文件头注释还把这当成「实测」：*"子元素正文 = 同一条内容（子元素保留上下文）"*，
但原版数据（slot3/slot9 正文 20 字）明确否定这个说法。**这是实现与理解都错了**：
它把「增量阅读」变成「每摘录一次就复制一份全文」，注册表膨胀，阅读队列里每层都是一整篇文章。

---

## 3. 第 3 步：挖空（`smcloze.ClozeElement`）

**执行**：在摘录（slot17，正文 37 字）里依次挖 5 个词。

**【实测】结果**（5/5 成功，item = slot 18..22）：
```
CLOZE|word=稳定性|slot=18|titleId=30|Qbody=31|Abody=32|parentBody=33|title=SM-17 和 SM-18 改为直接建模记忆的[.] S 与可提取性 R。
CLOZE_MSG|cloze ok: parent 17 -> new item slot 18 ...
```

| 检查项 | 预期 | 实测 | 一致? |
|---|---|---|---|
| Item 建出 | type=Item(1) | 1 | ✅ |
| **初始 AF** | **3.92** | **3.9199999999983** | ✅ |
| 答案存在哪 | Q 正文 `[...]`，A 正文带原词 | Q 含 `[...]`，A 含词，标题含 `[.]` | ✅ |
| contents 父子 | parent=17 | 同 | ✅ |
| 树自洽 | 过 | 过 | ✅ |
| 初始 reps | 1（原版新元素） | 1（**继承自父摘录**，父也恰好是 1） | ⚠️ 巧合 |
| 初始 interval | 1 | 1 | ✅（同样是继承） |
| `+40` | 0 或自己的行 | **4** | ❌ |
| `priority.sub` | 有 | **没有** | ❌ |
| `repetitions.dat` | 2 | **缺失** | ❌ |
| 历史行 | 不新增 | 不新增 | ✅ |

**答案区语义【实测】**：默认 `MarkWithSpan=True, AnswerBodyFromKeyword=False` →
答案区 = 「完整正文 + `<SPAN class=clozed>词</SPAN>`」；原版 EXTEST 的 Item（slot4/8）答案区只有
`"second"` 一个词（`AnswerBodyFromKeyword=True`）。这是**已记录在单元头**的取舍，不是隐藏 bug，
但工作流层面要知道：默认配置下 Item 卡片背面会显示整段正文。

### 3b. 关键补充：**在已排过版的 Topic 上挖空**（暴露模板继承的真正危害）

先让文章做 3 次 Topic 重复（reps=4、interval=1、+40=18），再挖空：

```
CLOZE_LATE|parentReps=4|parentIv=1|parentHist=18|itemSlot=23|itemReps=4|itemIv=1|itemAF=3.92|itemHist=18
```

| 检查项 | 预期（原版新元素） | 实测 | 一致? |
|---|---|---|---|
| 新 Item reps | 1 | **4** | ❌ |
| 新 Item interval | 1 | 1 | ✅（父 interval 正好是 1） |
| 新 Item `+40` | 0 / 自己的行 | **18（父文章的行）** | ❌ |

**【实测】** 新 Item 直接继承了父 Topic 的 reps 与历史行号 → **这个 Item 一出生就"已复习 4 次"**，
并且它的"上次复习"指向父文章的历史行；跨天模拟里它甚至因为父文章被改成到期而立刻到期
（见 §8：Learn 队列出现 slot23 reps=4 iv=1）。这是串联才暴露、单点测试（父元素恰好 fresh）看不到的问题。

---

## 4. 第 4 步：Topic 调度（`LearnRepeatTopic` → `smrealfactor.TopicRepeat`）

**执行**：文章 3 次；摘录 2 次（每次都 `MakeDue` 模拟间隔过去）。

**【实测】**：
```
文章  reps 1->2  interval 1->1  AF 1.2        -> 1.211875     ratio 1  history #16
      reps 2->3  interval 1->1  AF 1.211875   -> 1.22449219   ratio 1  history #17
      reps 3->4  interval 1->1  AF 1.22449219 -> 1.23789795   ratio 1  history #18
摘录  reps 1->2  interval 1->1  AF 1.2        -> 1.211875     ratio 1  history #19
      reps 2->3  interval 1->1  AF 1.211875   -> 1.22449219   ratio 1  history #20
```

| 检查项 | 预期（TOPIC_INTERVAL_RULE） | 实测 | 一致? |
|---|---|---|---|
| `new = Round(old×AF) + J` | **+1**（任务书规则）→ 2 | **1**（J=0 从未生效） | ❌ |
| `AF' = AF + (AF−1.01)·r/(r+15)` | 逐步 | 1e-9 内吻合（r=1 时每步 +0.011875） | ✅ |
| ratio 写回 +34 | new/old | 1.0 | ✅ |
| reps +1 | 是 | 是 | ✅ |
| 历史 +24 | 10（Topic 动作码） | 10 | ✅ |
| 历史 +0 | 槽位 | 13 / 17 | ✅ |
| `+40` 指向新行 | 是 | 16/17/18 | ✅ |
| 子元素重复不影响父 | 父 AF/+40 不变 | 不变 | ✅ |
| AF 超过 1.01 锚点 | >1.01 | 1.2379 | ✅ |

**根因【实测】**：`smrealfactor.pas:265`
```pascal
if (TopicJitterMax > TopicJitterMin) then
begin
  AJitter := TopicJitterMin + Random(...);
  Inc(Result, AJitter);
end;
```
`TopicJitterMin = TopicJitterMax = 1`（文件里就是「确定性 J=+1」的意图），但条件是**严格大于**，
于是永不进入分支，`AJitter` 恒为 0。**后果**：interval=1、AF≈1.2 时 `Round(1×1.2)=1`，
**Topic 会永远停在 1 天**（要 17 次重复 AF 才爬到 1.5，见文件里自己的注释），文章每天都会重新到期。
这是全局性缺陷，不只影响本流程。

---

## 5. 第 5 步：Topic Done（`LearnDone` → `LrnTopicDone`）

**执行**：在文章上写阅读点（start=10,len=5），挪到队首，然后 Done。

**【实测】**：
```
Done clears reps/interval/ratio；AF 1.2378979492205 逐字节不变
history 追加一行 grade=5，+40 -> 21（新行）
阅读点 start/len/component 全清零
priority：文章移到队尾（23/23）
子元素：slot17 仍是 Topic、reps=3、仍在队列里
status(+1) 仍 = 1
```

| 检查项 | 预期 | 实测 | 一致? |
|---|---|---|---|
| `+12/+16` 清零 | 0 / 0 | 0 / 0 | ✅ |
| `+34` 清零 | 0 | 0 | ✅ |
| AF 不变（逐字节） | 不变 | 不变 | ✅ |
| 历史 +1 行、+24=5 | 是 | 是（21 行，+24=5） | ✅ |
| `+40` 指新行 | 21 | 21 | ✅ |
| 阅读点清空 | 是 | 是 | ✅ |
| priority 挪队尾 | 是 | 是（**前提是队列已自洽**） | ✅/⚠️ |
| 子元素还在队列/仍调度 | 是（Done 只退役自己） | 是（slot17 reps=3，在队列） | ✅ |
| 不再进当日队列 | 是 | **重建队列后 slot13 仍出现在 today topics 里** | ❌ |

**⚠️ 队列前提【实测】**：Done 的「挪队尾」只在「文章本来就在 `priority.sub` 里」时生效；
如果文章不在队列里（导入后没重建队列的状态），这一步会**静默跳过**（`pos=0` → 只写 `reps … priority 未改`）。
本次运行是在 §1/§2/§3 之后用原版维护命令的算法重建过队列，才看到「挪到队尾」通过。

**❌ 退役语义【实测】**：Done 之后 `status` 仍是 1、reps=0、interval=0。把 `Outstanding*.sub`
藏起来走重建路径时，`BuildTodayQueue` 仍把 slot13 列进 today topics
（`DUE_REBUILD|topics=[…,17,13]`）。原版 Done 的 Topic 不应该再出现在 outstanding 里，
**我们的 Done 没有写下任何让队列重建能识别的退役标记**（推断原版写 +1 或别的状态字节；需要下一轮确认）。

---

## 6. 第 6 步：Item 复习（`LearnGrade` 五档 + 第二次复习）

**执行**：5 个 cloze Item（slot18..22）分别打 Bad(1)/Fail(2)/Pass(3)/Good(4)/Great(5)；
然后 item1 在「过了 3 天」后再评 Good(4)。

**【实测】**：

| 档 | reps | interval | AF | ratio | 历史 +24 | +40 |
|---|---|---|---|---|---|---|
| 1 Bad | 1→2 | 1→1 | 3.92→1.608 | 1 | 1 | 22 |
| 2 Fail | 1→2 | 1→4 | 3.92→1.9592111 | 4 | 2 | 23 |
| 3 Pass | 1→2 | 1→4 | 3.92→2.3104222 | 4 | 3 | 24 |
| 4 Good | 1→2 | 1→4 | 3.92→2.5873253 | 4 | 4 | 25 |
| 5 Great | 1→2 | 1→4 | 3.92→3.9247560 | 4 | 5 | 26 |
| 第二次（item1 Good） | 2→3 | 1→2 | 1.608→1.4080988 | 2 | 4 | 27 |

| 检查项 | 预期 | 实测 | 一致? |
|---|---|---|---|
| reps +1 | 是 | 是 | ✅ |
| interval = ceil(old×AF) | 是 | 是（1→1、1→4、1→2） | ✅ |
| AF = smitem/smrealfactor 公式 | 1e-9 | 1e-9 内吻合 | ✅ |
| ratio = new/old | 是 | 1/4/2 | ✅ |
| 历史 +24 = 评分 | 1..5 | 1..5 | ✅ |
| 历史 +0 = 槽位 | 是 | 是 | ✅ |
| **+40 指最后一行** | 是 | 22..27 全对 | ✅ |
| `repetitions.dat = interval+1` | 是 | **完全没更新（缺失/-1）** | ❌ |
| `workload.dat` 今天 +1 | 是 | **没有今天这一行（文件只有 9 天，今天是第 11 天）** | ❌ |

**【实测】根因**：`LearnGrade` 只写 `ElementInfo.dat` + `RepetitionHistory.dat` + 当天 `history\…sub`，
**没有调用任何 repetitions/workload/outstanding 的更新**（grep `smelwindlearn.pas` 无
`repetitions`/`workload` 写入）。这些派生缓存只有 `smcommands.Remember/Reschedule/QueueElement`
才会维护，而学习路径走的是 `LearnGrade`。

---

## 7. 第 7 步：队列与 workload

**【实测】**：
```
priority.sub（final，23 条 = 23 个活元素）：
[8,9,10,11,7,6,5,3,4,2,1,12,14,15,16,17,18,19,20,21,22,23,13]
```

| 检查项 | 预期 | 实测 | 一致? |
|---|---|---|---|
| `priority.sub` 条数 = 活元素数 | 是 | 23 = 23（**但这是我们手工重建后才成立**） | ⚠️ |
| Done 的文章在队尾 | 是 | 13 在最后 | ✅ |
| 做完的元素挪队尾 | 是 | Done→尾；评分不挪（原版评分是否挪需要再确认） | ⚠️ |
| `repetitions.dat` | interval+1 | 保持 13 条旧值（slot13=0，其余旧值） | ❌ |
| `workload.dat` | 8 字节/天、含今天 | 9 天（72 B），最后一 天 2026-11-30，**没有今天** | ❌ |
| `Outstanding*.sub` | 由我们重建 | **只读不写**；现有文件 mtime = 2026-12-01 20:55:46（副本自带） | ❌ |

**队列不一致的连锁反应【实测】**：
```
QUEUE_MOVE_AFTER_IMPORT|ok=False|msg=queue refused: queue has 12 entries, collection has 16 live elements
QUEUE_MOVE_AFTER_CLOZE|ok=False|msg=queue refused: queue has 18 entries, collection has 22 live elements
QUEUE_MOVE_AFTER_EXTRACT|ok=True |msg=#17 appended at the tail (16 -> 17 entries)
```
`smpriority.SMPWriteQueue` 有成员一致性护栏：**队列必须是全部活元素的一个排列**。
于是导入/挖空这种「一次少好几个」的缺口会让所有队列写入（MoveToQueueTail、Done 挪队尾、
优先级调整、Remember/Reschedule 的队尾动作）**全部被拒绝**，集合无法自愈；
只有 §1 那种「只缺 1 个」的缺口能靠 `MoveToQueueTail` 补上。
原版的修复入口是维护命令「Reset FI vs priority record」（`uSMMain.pas:6786`：保留仍是活元素的 id，
丢弃失效 id，缺的按槽位顺序补到队尾）——**内容创建路径本身应当顺手维护队列，而不是指望用户去跑维护**。

---

## 8. 第 8 步：跨天模拟

**执行**：把 item1/item2 的上次复习改到 3 天前（同时改 `+20`），item3 改为今天；然后
`BuildTodayQueue`；再把 `Outstanding*.sub` 临时改名，走重建路径；最后 `uLearnForm.SelectDueElements`。

**【实测】**：
```
OUTSTANDING_CACHE|topics=[9,10,7,6,5,3,2]|items=[8,11,4]|mtime=2026-12-01 20:55:46
DUE        (缓存路径)|topics=[9,10,7,6,5,3,2]|items=[8,11,4]
DUE_REBUILD(去掉缓存)|topics=[9,10,7,6,5,3,2,12,14,15,16,17,13]|items=[8,11,4,18,21,22,23]
LEARN_QUEUE|n=5|slots=4(reps1,iv3) 8(reps1,iv1) 11(reps1,iv3) 18(reps3,iv2) 23(reps4,iv1)
```

| 检查项 | 预期 | 实测 | 一致? |
|---|---|---|---|
| 到期元素进 due 队列 | 新的 18/21/22/23 都应该在 | **缓存路径完全没有它们** | ❌ |
| 去掉缓存后重建 | 新元素出现 | 出现（18/21/22/23） | ✅ |
| Done 的文章不再 outstanding | 不出现 | **slot13 仍在 topics 里** | ❌ |
| Learn 队列含到期 Item | 是 | 4、8、11、18、23 | ✅ |
| Learn 队列含 Topic | 是（原版 Learn 同时过 Topic 和 Item） | **不含任何 Topic** | ❌ |

**根因【实测】**：
- `smworkload.BuildTodayQueue` 有「快速路径」：只要 `info\OutstandingTopics.sub` 和
  `OutstandingItems.sub` 同时存在，就直接返回这两个文件的内容，**完全忽略元素记录**。
  而我们的代码**没有任何一处写这两个文件**（只有读），所以「今天该复习什么」永远停在旧的缓存上。
- `uLearnForm.SelectDueElements` 第 771 行：`if els[i].ElementType <> SM_TYPE_ITEM then Continue;`
  → **Learn 窗口的队列只收 Item**。Topic 永远进不了 Learn 队列 ⇒ 增量阅读的「读文章」环节在
  Learn 窗口里没法进行（只能靠元素窗口手动导航）。

---

## 9. 串联暴露的问题清单（最有价值的部分）

> 分类：**数据** = 写进集合的字节错了；**实现** = 单元代码逻辑缺了/错了；**理解** = 我们对原版语义的判断错了。
> 修复建议都**没有**直接改单元（按纪律只提案）。

| # | 问题 | 分类 | 证据 | 修复建议 |
|---|---|---|---|---|
| **P1** | 导入/摘录/挖空建出的元素**从不进 `priority.sub`** | 实现 | 导入后 16 活元素 / 队列 11；extract、5×cloze 后 22 活元素 / 队列 18 | `smbatchimp.ImportDocuments`、`smextract.ExtractElement`、`smcloze.ClozeElement` 在提交事务里把新槽位追加到 `priority.sub` 队尾（照 `uContents.pas:3835` 的做法，同一两阶段提交） |
| **P2** | `NewElementRecord` 继承模板的 `+12/+16/+20/+34/+40` → 新元素**假装自己复习过** | 数据 | 导入元素 `+40=4`、`+20=46348.078319`；§3b 新 Item `reps=4, +40=18` | 在 `TSMNewElementSpec` 增加 `Reps/Interval/Created/Ratio/HistIndex`，`NewElementRecord` 对**新元素**统一写 `Reps=1, Interval=1（Item 用首间隔）, Created=Now, Ratio=1.0, +40=0`，并把「创建/首次重复」历史行一起写（原版 slot2 创建时写了两行：rep=0/+24=11 与 rep=1/+24=9） |
| **P3** | 摘录子元素正文 = **整篇带标记的父文**（原版 = 选中的那一段） | 实现 + 理解 | `EXTRACT|childBodyChars=746 / selectionChars=37`；EXTEST slot3/slot9 正文 = 20 字 | `smextract.pas:1017` 改成 `ChildBodyId := AddTextLinked(..., SelText/TitleText, NewSlot)`；父元素仍写 `MarkedBody`。单元头「保留上下文」的说法要撤回 |
| **P4** | 摘录/挖空同样不维护 `repetitions.dat`，导入也不维护 | 实现 | 导入 slot13=0、14..16 缺失；5 个 Item 全部缺失 | 三处提交里同步写 `repetitions.dat[slot-1] = interval+1`（原版不变量）；文件长度随槽位数扩展 |
| **P5** | Topic 的 `J=+1` 永不生效 → **Topic 间隔永远停在 1 天** | 实现 | 3 次重复 interval 1→1→1；规则应为 2 | `smrealfactor.pas:263` 改成 `if TopicJitterMax >= TopicJitterMin then`，或 `AJitter := TopicJitterMin` 且 Min=Max 时直接加；同时补一条 Min=Max=1 → +1 的测试 |
| **P6** | `SMPWriteQueue` 的成员护栏让**部分修复被拒**，队列缺口越滚越大 | 实现（设计） | 导入后 "queue has 12 entries, collection has 16 live elements"；挖空后 "18 vs 22" | 队尾追加/挪位时允许「队列 ⊆ 活元素」的临时不一致（只做本元素增删）；或在这些路径里直接走「重建队列」而不是严格写 |
| **P7** | 学习路径**不更新任何派生缓存**（repetitions / workload / outstanding / stats） | 实现 | 5 次评分后 `repetitions.dat` 未变、`workload.dat` 没有今天 | `LearnGrade`/`LearnDone` 落盘时同事务更新 `repetitions.dat`、`workload.dat` 当天计数，并标记 outstanding 需要重建 |
| **P8** | `BuildTodayQueue` 只信**陈旧的 `Outstanding*.sub`**，而没有任何代码写它们 | 实现 | 缓存 items=[8,11,4]；新到期的 18/21/22/23 全被忽略；文件 mtime=2026-12-01 | 要么实现 `Outstanding*.sub` 的写入（评分/Done/导入后重建），要么去掉快速路径改用元素记录 + `priority.sub`（当前 fallback 逻辑本身是对的） |
| **P9** | Topic Done **没有被任何下游识别为退役** | 数据/理解 | 重建 today 队列仍含 slot13；`status` 仍=1 | 确认原版 Done 写的状态（+1？+49/+53？），Done 时写对应标记；`BuildTodayQueue` 与 `SelectDueElements` 跳过已 Done 的 Topic |
| **P10** | `uLearnForm.SelectDueElements` **只收 Item**，Topic 进不了 Learn | 实现 | `uLearnForm.pas:771`；LEARN_QUEUE 5 条全是 Item | Topic 也应进队列（原版 Learn 的 Topic 分支只有 Next repetition/Cancel/Done）；或在 uElWind 侧提供 Topic 阅读队列并说明分工 |
| **P11** | 挖空默认「答案区 = 完整正文 + 高亮词」，原版是**只有词** | 理解/配置 | 单元头自述；EXTEST Item slot4/8 答案区 = `"second"` | 把 `AnswerBodyFromKeyword` 默认改 True（或按原版配置读取），否则 Item 背面泄题 |
| **P12** | Done/评分不写 `stats\*.dat` | 实现（低） | `stats\*.dat` 的 mtime 仍是 2026-12-01 20:55:43，整轮跑完一个字节没动 | 低优先级；先保证 P7/P8 |

**按影响排序的建议修复顺序**：P1 → P3 → P2 → P6 → P7/P8 → P5 → P9/P10 → P4 → P11。
（P1+P2+P6 组合起来就是本次最致命的「新元素既不在队列里、又带着别人的复习历史、而且队列还改不动」。）

---

## 10. 测试程序自身踩的坑（方法学，供下一个 agent）

1. **选区偏移必须按「去标签后的纯文本」算**。`smextract`/`smcloze` 的
   `StartOffset/EndOffset` 是 `StripTags(body)` 的**字符**偏移。我第一版 `FindSel` 直接在
   带 `<SPAN …>` 的原始 HTML 上 `Pos` + 数字符，结果标签的 20 个字符被算进偏移：
   第一次挖空后正文里出现 `<SPAN class=cloze>`，后续偏移整体漂移，cloze 2/5 报
   `EndOffset … past the end of the body` / `got "可提取性 "`。改成 `StripTags` 后 5/5 全过。
2. **绝对不要用 slot=0 调 PutSlotRec/SetCreated/MakeDue**。上一轮 §8 在 cloze 全失败
   （itemIds 全 0）时 `PutSlotRec(Root, 0, …)` 写 `all[-118]`，把堆写坏，
   最后 `EInvalidPointer`，并把 `ElementInfo.dat` 截成 1 字节。加 slot 守卫后正常。
3. **`MoveToQueueTail` 失败是静默的**（返回 False + message），不检查就会误以为队列动了。
   每个队列操作都要打印 `ok` 与 `msg`。
4. **队列要先自洽**才能测「Done 挪队尾」这类行为；否则测到的是护栏拒绝，不是 Done 逻辑。
   本次在 §1/§2/§3 之后各做一次「原版维护命令式重建」（保留活 id、丢失效 id、缺的按槽位补尾）。
5. **不要指望 `SmokeTest`/单测覆盖模板继承**：EXTEST 的模板（slot2）恰好是 fresh Topic，
   `reps=1/iv=1` 与新元素期望一致，只有 `+40/+20` 会露馅；必须加「在已复习 N 次的父元素上
   extract/cloze」这种用例（§3b 就是这么设计的）。
6. **环境**：`fpc` 直编（`build_testworkflow2.cmd`），链接 LCL + turbopower_ipro；
   控制台程序里 `AForm=nil` 调 `LearnGrade/LearnDone` 是安全的（`LrnMsg` 对 nil 有判断）。

---

## 11. 结论

- **零件确实都在**：导入 4/4、摘要、5 次挖空、5 次 Topic 重复、1 次 Done、5 档评分 + 第二次复习，
  所有**单点算法**（Topic AF/ratio 公式、Item 的 ceil(old×AF)、AF 公式、历史 +24/+0/+40、
  Done 的清零与 AF 保持、阅读点清空）都与单点测试一致，误差 ≤1e-9。
- **串联确实断在「新元素 → 队列」这条缝上**：导入/摘录/挖空建出的元素不在 `priority.sub`、
  不在 `repetitions.dat`、带着模板的 `+40/+20`；而队列一致性护栏又让后续修复被拒。
  这条缝会直接表现为：**新导入的文章永远不会出现在阅读/学习队列里**——正是素材
  `notes_four_actions.txt` 里写的那句「导入时应当同时分配优先级，否则新文章不会出现在阅读队列里」。
- 其次严重：**摘录子元素正文是整篇父文**（P3）让「增量阅读」退化成「每层复制全文」；
  **Topic J=+1 不生效**（P5）让文章永远每天到期；
  **Outstanding 缓存只读不写**（P8）让「今天该复习什么」永远停留在旧快照；
  **Learn 队列只收 Item**（P10）让 Topic 阅读进不了学习窗口。
- 单点测试全过、串起来断——本次共定位 **12 个串联问题**，其中 P1/P2/P3/P5/P6/P7/P8 都有字节级或
  可复现的实测证据。

---

## 附录 A：复现步骤

```powershell
# 1) 编译（fpc 直编，控制台 + LCL）
cd F:\Projects\逆向\sm19src\tools
cmd /c build_testworkflow2.cmd          # -> tools\workflowobj2\testworkflow2.exe

# 2) 新副本（绝不碰 C:\supermemo\systems）
$dst='C:\sm19probe\IR2_RUN5'
Copy-Item 'C:\supermemo\systems\EXTEST' $dst -Recurse
Copy-Item 'C:\supermemo\systems\EXTEST.Kno' "$dst.Kno" -Force

# 3) 跑
cd F:\Projects\逆向\sm19src\tools\workflowobj2
.\testworkflow2.exe C:\sm19probe\IR2_RUN5
# 结果：testworkflow_out.txt（UTF-8，含 CHECK|/DUMP|/QUEUE_*/DUE*/CLOZE_LATE 行）
```

## 附录 B：证据文件

| 文件 | 内容 |
|---|---|
| `sm19src\tools\testworkflow2.pas` | 集成驱动（324 项检查，含每步 DUMP） |
| `sm19src\tools\build_testworkflow2.cmd` | 编译脚本 |
| `work\ir2\run4_out.txt` | 最终运行输出（56 FAIL 的完整清单） |
| `work\ir2\run4_trace.log` | 每一步调用的时间戳轨迹 |
| `work\ir2\probe_reg.py` | 直接解析 compon/Mem/Rtx 的探针（用于核对正文指向哪条记录） |
| `C:\sm19probe\IR2_RUN4` | 最终实验副本（可直接用原版打开做后续对照；本轮未开） |
| `TOPIC_INTERVAL_RULE.md` / `REMEMBER_SCHEDULE_QUEUE.md` / `PRIORITY_POSTPONE_REPORT.md` | 公式与队列语义的既有报告 |
| `units\smbatchimp.pas` / `smextract.pas` / `smcloze.pas` / `smwrite.pas` / `smpriority.pas` / `smelwindlearn.pas` / `smrealfactor.pas` / `smworkload.pas` / `uLearnForm.pas` | 被验证的实现 |
