# KOTLIN_I · TxScope2（阶段 2 写入层扩展）交付报告

> 角色：`txscope2`（A / data-core 的延续）· 工作目录 `F:\Projects\逆向\kotlin`
> 时间：2026-12-03 · 基线：阶段 1（161 单测全绿）
> 结论：**9 项能力全部实现**；`compileKotlin` 通过；17 个新测试全绿（单独复跑 `OK (17 tests)`），
> 契约澄清前的干净全量基线 **177 passed / 0 failed**（161 + 16）；
> `putElementHtml` 已按 19:35 的契约澄清对齐为「原样写入」（见 §3.2 / §5）。
> 每项都有**字节级**断言 + 事务回滚（块内抛异常 → 全集合 SHA-256 快照不变）。
> 并发构建会让全量套件出现**随机类加载失败**，最终 178 项（161 + 17）请按 §7 的方式复跑确认。

---

## 1. 交付物

| 文件 | 改动 |
|---|---|
| `src/main/kotlin/com/supermemo/engine/CollectionWriter.kt` | `TxScopeImpl` 改为实现 `CollectionTxScope`（= `TxScope` + `TxScope2`），新增 8 个写方法 + 内部工具 + `CollectionIni` 字节保真 INI 改写器；`putBody` 抽出 `writeBody` 并补写 `elements/<slot>.HTM`；新增 engine 包内 `TxScope` 扩展桥 |
| `src/main/kotlin/com/supermemo/engine/Collection.kt` | `transaction` 增加 `CollectionTxScope` receiver 重载（接口签名隐藏）；新增 `elementHtml(slot): String?` |
| `src/test/kotlin/com/supermemo/data/TxScope2Test.kt` | **新文件**，16 个用例（唯一临时副本 + 字节级 + 回滚） |
| `run-tests.ps1` | 测试类清单追加 `com.supermemo.data.TxScope2Test`（1 行） |

未改任何禁改文件：`core/**`、`Scheduler/Commands/Extractor/Clozer/Priority/Workload`、`ui/**`、`reader/**`、`tools/**`、`build.gradle.kts`。

> 说明：2026-12-03 19:20 的检查点提交 `a670cdb`（提交人 `dev`）已包含本模块的上述文件；**我没有执行 git commit**。

---

## 2. 接口怎么接上的（重要，4 个业务模块依赖此设计）

### 问题
`core/Contracts.kt` 已冻结：`CollectionWriter.transaction(block: TxScope.() -> T)`。
如果只把 `TxScopeImpl` 改成实现 `TxScope2`，`writer.transaction { }` 的 receiver 静态类型仍是
`TxScope`，**看不到** `putQueueOrder` 等新方法（Kotlin 不支持交叉类型 receiver，接口文件不能改）。

### 解法（三层，调用方按自己的静态类型自动命中）
1. `CollectionStore.transaction { }`（具体类型）→ 新重载
   `fun <T> transaction(block: CollectionTxScope.() -> T): T`
   - `CollectionTxScope`（新公开接口）= `TxScope` + `TxScope2`，实现类仍是 `internal TxScopeImpl`；
   - 接口签名 `override fun transaction(block: TxScope.() -> T)` 标 `@Deprecated(level = HIDDEN)`
     仍真实存在（`CollectionWriter`/`CollectionReader` 引用的阶段 1 代码不受影响），但 Kotlin
     调用方不再选中它；两个重载 JVM 签名冲突用 `@JvmName("transactionWithTxScope2")` 避开。
   - 于是**一个块里 TxScope + TxScope2 方法可以混用**：
     `store.transaction { val s = createElement(...); putQueueOrder(...); putElementHtml(s, ...) }`。
2. **engine 包内**（`Session/ItemReview/Statistics/PostponeService/StatsStore/KnowledgeStore/
   Importer/Exporter/BackupService` 等）拿 `CollectionWriter` 的代码，可**直接**写：
   ```kotlin
   writer.transaction { putQueueOrder(ids) }   // 同包扩展，无需 import
   ```
   桥实现 = `fun TxScope.putQueueOrder(ids) = tx2.putQueueOrder(ids)`（8 个同名扩展 + `val TxScope.tx2`），
   运行时把 `TxScope` 转成 `TxScope2`（`CollectionStore` 的事务对象满足）。
   **已有模块已经在用**：`PostponeService.applyToScope(tx: TxScope)` 里的
   `tx.putPostponeCounters(...) / tx.putOutstanding(...) / tx.putOutstandingDay(...)` 就是走这条桥
   （PostponeService.kt:715 / :730 / :733）。
3. 非 engine 包（如 `ui/**`）用桥需显式 `import com.supermemo.engine.putQueueOrder` 等；
   或者 `(this as TxScope2)` / `(writer as CollectionStore).transaction { }`。

### 给业务模块的建议
```kotlin
// 推荐：engine 层函数参数继续用 CollectionWriter，块里直接用新方法（同包桥）
fun reorder(writer: CollectionWriter, ids: List<Int>) {
    writer.transaction { putQueueOrder(ids) }
}
// 需要把 tx 传给 fun f(tx: TxScope2) 时：
writer.transaction { f(tx2) }
```
> 顺带发现两处**已过期的注释**（在别人文件里，建议其 owner 更新）：
> `Session.kt:45`「TxScope2.putQueueOrder 尚未实现」、`Importer.kt:36`「当前 A 的 TxScopeImpl 还没实现 TxScope2」——
> 截至本报告两项都已实现。

---

## 3. 逐项实现与依据

### 3.1 `putQueueOrder(ids)`
- 写 `info/priority.sub`：int32 数组、**无文件头**（`Int32ArrayFile.encode`），整条覆盖。
- 校验（不满足 → `require` 抛 `IllegalArgumentException`，事务回滚）：
  1. `ids.size == liveCount`（活元素数；空槽/死槽不占位）；
  2. 每个 id ∈ `1..rows` 且 `!isFree`；
  3. 不重复。
  三条合起来 = 「活元素的一个排列」，与 SMPWriteQueue 的成员护栏同口径。
- 测试：字节比对 `Int32ArrayFile.encode(order)`；长度/重复/空槽 12/越界 99 四种拒绝；`CollectionWriter`
  静态视图走桥；`CollectionTxScope` 块内与 `createElement` 混用。

### 3.2 `putElementHtml(slot, html)`
- **语义（按当前 `core/Contracts2.kt`）= 原样写入**：`html` 是什么就 UTF-8 落什么盘，**不做段落转换**；
  槽位没有对应文件时直接新建（`TxFiles` + 两阶段提交自动建目录）。
- 「正文 → HTM」的段落转换由 `putBody` 负责（`writeElementHtmlFromBody` →
  `Extractor.bodyToElementHtml`：`\r\n` → `</P>\r\n<P>`；孤立 `\r` → `</P>\r<P>`；
  孤立 `\n` → `</P>\n<P>`）。两者分工见 `core/Contracts2.kt` 的注释。
  这样导入模块可以把**已经是 HTML 形态**的正文直接写成快照，不会被二次转换破坏 `<P>` 段落
  （import-export 报告的问题形态：`<P>a</P></P>\r\n<P><P>b</P>`）。
- **没有** `<HTML><HEAD>…<BODY>` 外壳：`smextract.pas:534 BodyToElementHtml` 只做换行替换
  （`:567/:572/:581`），EXTEST 现存 `elements/*.HTM` 也证实无外壳。任务书那句「外面包
  HTML/HEAD/BODY」与源码不符，按源码实现。
- 测试：slot 7 原本没有 `7.HTM` → 新建；原样字节（`\r\n`/`\n`/`\r` 不被改写）、
  预成形 `<P>a</P>\r\n<P>b</P>` 不被二次转换、UTF-8 中文原样、`elementHtml()` 读回一致；
  另有 `putBody` ↔ `putElementHtml` 分工对照测试。
- 附带修复：`putBody` 现在同样同步 `elements/<slot>.HTM`（原版 `smelwindfmt.FmtWriteBody` →
  `ElWindWriteComponentsEx(..., WriteBody=True)` 会写；阶段 1 把它记为已知缺口
  `KOTLIN_A_DATA_CORE.md §10 #18`）。原有 161 项测试无一退化。
- **2026-12-03 19:35 契约澄清**：`Contracts2.kt` 的 `putElementHtml` 注释被改为「原样写入」，
  同期 `CollectionWriter.kt` 的实现被拆成 `writeElementHtmlRaw`（原样）+ `writeElementHtmlFromBody`
  （putBody 用）。本模块已按新契约对齐并更新测试（`putElementHtmlWritesTheGivenHtmlVerbatim`、
  `putBodyConvertsParagraphsButPutElementHtmlDoesNot`）。

### 3.3 `putReadPoint(slot, start, length, component, scrollTop)`
- 目标 = `info/compon.dat` 中该元素组件组的**参数块**（`+11` 组头之后，长度 = group.skip = 实测 43）。
- ⚠ 任务书写的「相对组件组起点 / `+28 Length(i32)` / `+30 Component(i16)` / `+35 ScrollTop(u8)`
  与源码/结构体不符。按 `smcompon.pas:80-84` 的 `RP_*`（参数块内偏移）与
  `smcomponwr.pas:80-86 TSMReadPoint` 实现：
  ```
  参数块内 +23  Scaled      u8   （写 1，NoReadPoint 也保留 1）
  参数块内 +24  Start       i32
  参数块内 +28  Length      u16  （EdReadPointSet 夹到 $FFFF）
  参数块内 +30  Component   u8   （EdReadPointSet 用 Byte(ci and $FF)）
  参数块内 +35  ScrollTop   i32
  ```
  即绝对偏移 = `componPos + 11 + {23,24,28,30,35}`。参数块 < 39 字节（`SME_RES_MIN`）时抛异常。
- 实现方式 = `smelwindedit.pas:734`：长度不变 → 把参数块原样拷回 `compon.dat` 原地覆盖，
  `+6 componPos` 与文件长度都不动。
- 测试：slot 2（`componPos=2493`）写 `start=123,len=45,comp=1,scroll=7`；逐字段断言；
  **`+23..+38` 之外 compon.dat 每个字节必须不变**；文件长度不变；`ComponCodec.parseGroup` 侧一致。

### 3.4 `clearReadPoint(slot)`
- 四个数据字段置 0；**`+23 Scaled` 保持 1**——`smelwindedit.pas:1381-1384` 注释明确
  「写成 NoReadPoint（全 0）会把这一字节也改掉，所以这里显式保留 1」。
- 测试：EXTEST slot2 原有 `start=40 / length=1 / comp=1` → 清成 0；文件长度不变；Scaled 仍 1。

### 3.5 `putHighlight(slot, startChar, endChar, color)`
- 在正文里按**可见字符（Unicode 码点）偏移**给 `[startChar, endChar)` 包
  `<SPAN class=highlight> … </SPAN>`，再走 `writeBody`（新 Text 成员 + 首 HTML 组件 registryId +
  `elements/<slot>.HTM`）。
- 偏移口径与 extract/cloze 一致：只跳过 `<...>` 标签，不折叠空白、不解码实体，标记**不会插进标签内部**
  （复用 `Extractor.markSelection`，与 `smelwindfmt.pas:337 FmtWrapRange` 同算法）。
- ⚠ **已知偏差（行为等价、字节不同，代码注释里也写明了）**：
  原版把高亮存在组件的 **format** 结构里（未解出）；这里退化成正文 SPAN。后果：Text 池/正文/
  `.HTM` 里多出标记，组件 format 一个字节不动。
  `color` 参数为接口兼容保留，当前**不落盘**（固定 `class=highlight`，默认黄色）；原版脚手架
  `smelwindedit.pas:73` 实际写的是 `<span style="background-color:#ffff00">`。
- 测试：`hello world` 的 `[0,5)` → `<SPAN class=highlight>hello</SPAN> world`，同时断言新 Text 成员、
  组件 registryId 指向、`.HTM` 内容、compon.dat 长度不变；`a<b>x</b>y` 的 `[1,2)` →
  `a<b><SPAN class=highlight>x</SPAN></b>y`（不破坏标签）。

### 3.6 `putPostponeCounters(slot, total, recent)`
- 元素记录 `+49` TotalPostpones（i32）、`+53` RecentPostpones（i32）；写回整条 118 字节记录，其它字段不动。
- 测试：slot 2 写 (7,3)；**逐字节断言只有 `+49..+56` 变化**；`store.info(2).totalPostpones/recentPostpones` 读回一致。

### 3.7 `putOutstanding(topics, items)`
- 三个文件**同一次两阶段提交**（= `smoutstanding.pas:628 WriteCache`）：
  ```
  info/OutstandingTopics.sub = topics
  info/OutstandingItems.sub  = items
  info/Outstanding.sub       = items ++ topics     ← 实测顺序：先 items 后 topics
  ```
- 写前护栏：所有 id 必须是活元素（空槽/越界直接抛，三文件都不动）。
- 已知差异（与 P0 报告一致）：原版 `Outstanding.sub` 会按 `Topic Proportion` 做 Topic/Item 交错随机化，
  我们只写 `items ++ topics`；**成员集合正确，顺序不复刻随机化**。
  注：EXTEST 现存 `Outstanding.sub`（`[8,4,11,9,10,7,5,6,3,2]`）正是随机化后的旧缓存，不能拿来当顺序基准。
- 测试：三文件逐字节比对；空槽 12 被拒且快照不变。

### 3.8 `putOutstandingDay(dayIndex)`
- 只改 `collection.ini` 的 `[Learning] Outstanding day` 的值：
  - 按 **ISO-8859-1（Latin-1）1:1 往返**，任何 ANSI 字节原样保留；
  - **键名大小写 / 行首排版 / 整个文件布局都不动**，只替换 `=` 之后的内容；
  - section/键名查找大小写不敏感（TIniFile 语义）；键缺失时插到 section 末尾；section 缺失时追加
    （换行风格跟随文件，CRLF/LF 自动识别）。
- 测试：`10 → 37` 同长度，逐字节断言只有 2 个数字字节变化；`10 → 5` 整个文件少 1 字节且内容精确；
  手工把键改成 `Outstanding DAY = 10` 并追加 Latin-1 非 ASCII 字节（`é ÿ ©`）后仍原样保留。

### 3.9 `CollectionStore.elementHtml(slot): String?`
- 读 `elements/<slot>.HTM`（UTF-8）；不存在 / 读失败 / slot < 1 返回 null。
- 测试：slot 7（不存在）→ null；slot 2 → 与磁盘字节解码一致。
- 注意：`elements/*.HTM` 是**写入时刻的显示缓存**，不是当前正文的派生值。本次用只读探针实测
  EXTEST 的 7 个现存 `.HTM` 与当前 registry 正文 0 匹配（都是历史快照，研究过程中正文被直接改过）。
  因此 `putElementHtml` 必须由调用方传入“正在写的正文”；`putBody` / `putHighlight` 已经自动同步。
  （只读探针输出：`SUMMARY match=0 mismatch=7 missing=4`，即 7 个旧缓存、4 个槽位没有文件。）

---

## 4. 测试与证据

### 新增测试（`src/test/kotlin/com/supermemo/data/TxScope2Test.kt`，17 个）
全部使用 `TestFx.freshProbe("KT_TXSCOPE2")` 的**唯一临时副本**
（`C:\sm19probe\kt_runs\KT_KT_TXSCOPE2_<pid>_<seq>_<nano>`），对 `C:\supermemo\systems\EXTEST` 只读。

| # | 用例 | 断言 |
|---|---|---|
| 1 | putQueueOrderWritesPrioritySubByteForByte | int32 无头、字节相等、重开一致 |
| 2 | putQueueOrderRejectsWrongLengthDuplicatesAndDeadSlots | 4 种拒绝 + 快照不变 |
| 3 | collectionWriterViewCanUseTheTxScope2Bridge | `CollectionWriter` 视图走 engine 包扩展桥 |
| 4 | transactionBlockExposesBothTxScopes | 同块内 createElement + putQueueOrder + putElementHtml |
| 5 | putElementHtmlWritesTheGivenHtmlVerbatim | 新建文件、原样字节（CRLF/LF/CR 不改写）、不二次转换、UTF-8 |
| 6 | putBodyConvertsParagraphsButPutElementHtmlDoesNot | `putBody` 转 `</P>\r\n<P>`；`putElementHtml` 原样 |
| 7 | elementHtmlReturnsNullWhenTheFileIsMissing | null / 非法 slot / 正常读回 |
| 8 | putReadPointWritesTheReservedParameterBlockInPlace | 4 字段值 + 参数块外零改动 + 长度不变 |
| 9 | clearReadPointZeroesTheFourFields | 4 字段归零 + Scaled=1 |
| 10 | putHighlightWrapsTheVisibleRangeAndRewritesBodyAndHtm | SPAN + Text 成员 + registryId + `.HTM` |
| 11 | putHighlightNeverInsertsInsideATag | 标记不插进标签内部 |
| 12 | putPostponeCountersWritesTheTwoI32FieldsByteForByte | 只有 +49..+56 变 |
| 13 | putOutstandingWritesThreeArrayFilesInItemsThenTopicsOrder | 三文件字节（items++topics） |
| 14 | putOutstandingRejectsNonLiveSlotsAndRollsBackAllThreeFiles | 拒绝 + 三文件不动 |
| 15 | putOutstandingDayPatchesOnlyTheValueBytes | 只改值字节、同长度/短值 |
| 16 | putOutstandingDayKeepsKeyCaseAndAnsiBytes | 键名大小写 + ANSI 字节保真 |
| 17 | exceptionInsideTheBlockLeavesEveryFileByteIdentical | 全部 8 个新方法写一遍后抛异常 → SHA-256 快照全等、无 .tmp/.bak、重开无变化 |

### 命令与结果
```powershell
# 主源码（并发构建把增量缓存抢坏时的自愈写法：不删 build/）
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
# → BUILD SUCCESSFUL

& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```
```
  PASS  data.Real48Test                                   10
  PASS  data.ExtestReadTest                                9
  PASS  data.RegistryComponTest                            8
  PASS  data.TwoPhaseCommitTest                            5
  PASS  data.CollectionStoreWriteTest                     18
  PASS  data.TxScope2Test                                 16   ← 新增（契约澄清前）
  PASS  engine.SchedulerTest                              18
  PASS  engine.ExtractorTest                              14
  PASS  engine.ClozerTest                                 11
  PASS  engine.CommandsEngineTest                         16
  PASS  engine.WorkloadPriorityTest                       22
  PASS  reader.HtmlOffsetTest                              6
  PASS  reader.HtmlStyleTest                               4
  PASS  reader.HtmlTextStripTest                          12
  PASS  reader.OffsetBridgeTest                            5
  PASS  reader.PlainTextToHtmlTest                         3

  ===== TOTAL: 177 passed / 0 failed =====      （干净基线：161 + 16）
```

### 契约澄清（`putElementHtml` 原样写入）之后
- `compileKotlin compileTestKotlin`（非增量）→ **BUILD SUCCESSFUL**；
- 单独复跑本模块：
  ```
  java -cp <classpath> org.junit.runner.JUnitCore com.supermemo.data.TxScope2Test
  → OK (17 tests)
  ```
- 全量套件在这段时间里**不适合作为证据**：其他 agent 的 `compileKotlin` 正在反复清空
  `build/classes/kotlin/main`，套件逐类拉起 JVM 的过程中会随机出现
  `NoClassDefFoundError`（详见 §7）。**最终 178 项目标（161 + 17）请 lead 在构建静默后跑一次全量确认。**

---

## 5. 与任务书的偏差清单（全部有源码/实测依据）

| # | 任务书 | 实际实现 | 依据 |
|---|---|---|---|
| 1 | 阅读点偏移相对**组件组起点** | 相对**参数块**（组头 +11 之后）；绝对 = componPos+11+off | `smcompon.pas:80-84` 明确注释「参数块内偏移」；`smelwindedit.pas:734` 写 `Compon[cpos+SME_GROUP_RES_OFF]` |
| 2 | `+28 Length(i32)` / `+30 Component(i16)` / `+35 ScrollTop(u8)` | `+28 u16` / `+30 u8` / `+35 i32` | `TSMReadPoint`（smcomponwr.pas:80-86）与 `GetI32/GetU16` 读法 |
| 3 | `putElementHtml` 里做 `\r\n → </P>\r\n<P>`，外面包 `<HTML><HEAD>…<BODY>` | 按当前契约（`Contracts2.kt`）**原样写入**；段落转换归 `putBody`；不包 HTML/HEAD/BODY | `smextract.pas:534-592`（BodyToElementHtml 只替换换行）；EXTEST 现存 `.HTM` 无外壳；import-export 报告「二次转换会破坏 `<P>` 段落」 |
| 4 | 高亮 `<SPAN class=highlight>` | 已按此写；`color` 保留但**不落盘** | 原版颜色在未解出的组件 format；脚手架 `smelwindedit.pas:73` 是 `<span style="background-color:#ffff00">`。代码里已注释为「行为等价、字节不同」 |
| 5 | （未提）`putBody` 不写 `.HTM` | `putBody` 现在同步 `.HTM`（转换后） | 原版 `smelwindfmt.FmtWriteBody` → `ElWindWriteComponentsEx(..., WriteBody=True)`；阶段 1 已知缺口 §10#18 关闭 |
| 6 | `clearReadPoint` 全部置 0 | 四个数据字段置 0，`+23 Scaled` 保持 1 | `smelwindedit.pas:1381-1384` |
| 7 | `putOutstanding` 三文件 | 同一次两阶段提交；`Outstanding.sub = items ++ topics`（不随机化） | `smoutstanding.pas:619-623, 628-679`；P0_OUTSTANDING_QUEUE.md §2.3 |

---

## 6. 已知限制 / 后续

1. **高亮颜色不落盘**：要真正复刻颜色必须解出组件 format 结构；当前是正文 SPAN 降级形态。
2. **`Outstanding.sub` 不做 Topic/Item 交错随机化**：成员集合正确、顺序固定 items++topics
   （与原版 `Topic Proportion` 随机化不同）。
3. 桥函数要求运行时事务对象实现 `TxScope2`：`CollectionStore` 满足；只实现 `TxScope` 的测试替身
   （如 `src/test/.../FakeCollection.kt`）调用这些扩展会抛 `UnsupportedOperationException`。
   业务模块的单测若要覆盖 TxScope2 行为，请用 `CollectionStore` + `TestFx.freshProbe`。
4. 并发构建注意：多个 agent 同时 `compileKotlin` 会把 `build/classes/kotlin/main` 抢空并让增量缓存
   报 `ArrayIndexOutOfBoundsException`。**不要删 build/**，用第 4 节的 `-Pkotlin.incremental=false`
   自愈；属性参数在 PowerShell 里必须加引号（`'-Pkotlin.incremental=false'`），否则会被拆坏。
5. `run-tests.ps1` 的测试类清单是手工维护的；其他 agent 追加新测试类时请**追加**而不是覆盖
   （本模块已插入 `com.supermemo.data.TxScope2Test` 一行）。

---

## 7. 并发环境观察（不影响本模块结论，供 lead 做最终验收时参考）

本会话期间多次出现「别人 `compileKotlin` 正在清空/重建 `build/classes/kotlin/main`」的瞬间：

| 时刻 | 现象 | 归因 |
|---|---|---|
| 19:35 | 全量 `184 passed / 28 failed`；失败集中在 `reader.*`（`NoClassDefFoundError: com/supermemo/reader/HtmlTextKt`）、`ImportTest`/`KnowledgeTest` initializationError | 当时 `reader` 目录整个不存在、main 类文件数 0（构建中途） |
| 19:48 | 全量 `63 passed / 79 failed`（含 `TxScope2Test 13/4`） | 同一原因；**单独复跑 `TxScope2Test` → `OK (17 tests)`** |

结论：这些是**构建中途的类加载失败**，不是源码逻辑失败：
- `data.CollectionStoreWriteTest`（18）与 `data.TxScope2Test`（17，单独复跑）都全绿；
- 失败类都在别人所有权范围（reader / import / knowledge / scheduler 等），与 TxScope2 无调用关系；
- 本模块的干净全量基线见第 4 节（`177 passed / 0 failed`，当时 main 类完整）。

**建议 lead 做最终验收时**：等所有 agent 的构建停下（`Get-CimInstance Win32_Process -Filter "name='java.exe'"`
里没有 gradle 进程）→ 确认 `build/classes/kotlin/main` 类数 > 300 且
`build/classes/kotlin/main/com/supermemo/reader` 存在 → 再跑 `run-tests.ps1`；
必要时用第 4 节的 `-Pkotlin.incremental=false` 全量重编一次。

