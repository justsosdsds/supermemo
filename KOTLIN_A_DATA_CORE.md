# A 模块：数据核心层（Kotlin 迁移）

> 执行 agent：`data-core`　工作目录：`F:\Projects\逆向\kotlin`
> 起始时间：2026-12-03 18:0x　转译来源：`sm19src/units/{smcollection,smwrite,smtextreg,smregistryops,smcompon,smcomponwr,smextract,smextract.CommitFiles,smsched,smworkload}.pas`
> **本文档增量写**：每完成一个子模块就追加一节，不攒到最后。

---

## 0. 状态速览

| 子模块 | 文件 | 状态 | 证据 |
|---|---|---|---|
| Real48 编解码 | `data/Real48.kt` | ✅ 完成 | 4 个锚点逐字节相等（§2） |
| 字节工具 | `data/ByteIO.kt` | ✅ 完成 | 被其余模块复用 |
| 118 字节元素记录 + 整表 | `data/ElementInfo.kt`（扩展） | ✅ 完成 | EXTEST 13 条/11 活读对（§5.2） |
| 37 字节树记录 + 树操作 | `data/Contents.kt` | ✅ 完成 | 插入/摘除/校验单测（§5.3） |
| 两阶段提交 | `data/Commit.kt` | ✅ 完成 | 阶段 1/2 中途失败回滚单测（§3） |
| 注册表 4 文件族 | `data/Registry.kt` | ✅ 完成 | ptr 顺序 16/16 复现原版（§5.4） |
| 组件 | `data/Compon.kt` | ✅ 完成 | 35 个组铺满 3861 字节（§5.5） |
| 事务文件层 + 注册表存储 | `engine/Registry.kt` | ✅ 完成 | 只写内容变了的文件 |
| 集合读取（CollectionReader） | `engine/Collection.kt` | ✅ 完成 | EXTEST 全量读测（§5） |
| 集合写入（CollectionWriter/TxScope） | `engine/CollectionWriter.kt` | ✅ 完成 | 11 个写单测 + 回滚单测（§6） |
| 单元测试 | `src/test/kotlin/com/supermemo/data/*.kt` | ✅ **50 tests / 0 failures** | §7（真实工程 `gradle test` 里跑的） |
| `compileKotlin`（真实工程） | — | ✅ BUILD SUCCESSFUL | §8 |

**一句话结论**：`CollectionReader` / `CollectionWriter` 两个契约接口全部实现，`transaction {}` 内 12 个写方法全可用；
两阶段提交的失败回滚有单测钉住（原文件字节不变）；Real48 的 4 个实测锚点逐字节相等；
EXTEST 读出的元素数 **11 活元素 / 13 条记录**，到期判定与 `priority.sub` 顺序一致。

---

## 1. 交付文件清单（严格在所有权范围内）

| 文件 | 来源（逐字段对照） | 说明 |
|---|---|---|
| `src/main/kotlin/com/supermemo/data/Real48.kt` | `smnumcodec.pas` | 6 字节 Real48：AF/ratio 有符号、ordinal 无符号 |
| `src/main/kotlin/com/supermemo/data/ByteIO.kt` | `smwrite.pas` / `smtextreg.pas` / `smcomponwr.pas` 里重复的 Get/Put 小工具 | 小端读写、拼接、插入、无符号字节比较、0x02 过滤 |
| `src/main/kotlin/com/supermemo/data/ElementInfo.kt`（改） | `smcollection.pas` + `smwrite.pas` + `smsched.pas` | 118 字节记录全部已知字段 + `ElementTable` + `NewElementSpec` + `TDateTime` + `QueueOrder` + `WorkloadFile` + `Int32ArrayFile` |
| `src/main/kotlin/com/supermemo/data/Contents.kt`（新） | `smwrite.pas`（CT_* + 树操作） | 37 字节记录 + `ContentsBuffer`（Detach/BumpAncestors/InsertAsLastChild/InsertAfterSibling/MarkRowDead/Verify） |
| `src/main/kotlin/com/supermemo/data/Commit.kt`（新） | `smextract.CommitFiles` | 两阶段提交（.tmp → rename，失败按 .bak 回滚） |
| `src/main/kotlin/com/supermemo/data/Registry.kt`（新） | `smtextreg.pas` + `smregistryops.pas` | `Reg`（常量）、`RegCodec`（纯函数）、`RegistryBuffers`（4 缓冲 + AddTextLinked/Tombstone/VerifyChains） |
| `src/main/kotlin/com/supermemo/data/Compon.kt`（新） | `smcompon.pas` + `smcomponwr.pas` | 组解析/扫描/首 HTML registryId、BuildBlock/AppendBlock/原地改 registryId、VerifyTiling |
| `src/main/kotlin/com/supermemo/engine/Registry.kt`（新） | `smregistryops.RegWriteFamily` 思路 | `TxFiles`（事务内存文件层）+ `TxRegistry`（族读写）+ `RegistrySnapshot`（只读） |
| `src/main/kotlin/com/supermemo/engine/Collection.kt`（重写） | `smcollection.pas`（读侧）+ `smworkload.pas`（日号/负载） | `CollectionStore`（= `CollectionWriter`，即也是 `CollectionReader`） |
| `src/main/kotlin/com/supermemo/engine/CollectionWriter.kt`（新） | `smwrite.pas` + `smbatchimp.CreateElement` + `smextract.CommitFiles` + `smsched` + `smderived` + `smcommands.MoveToQueueTail` | `TxScopeImpl`（12 个写方法） |
| `src/test/kotlin/com/supermemo/data/*.kt`（新 5 个 + 夹具） | — | 50 个断言测试 |

**没有碰**：`core/Contracts.kt`、`engine/Scheduler.kt`、`engine/Commands.kt`、`engine/Extractor.kt`、`ui/**`、`reader/**`、`build.gradle.kts`。
**没有写** `C:\supermemo\systems\`（只读；并有单测断言读完之后该目录 SHA-256 全部不变）。

---

## 2. Real48 编解码（最基础，先做）

公式（与原版实测一致，`value = (-1)^sign * (1 + f/2^39) * 2^(E-129)`）：

```
+0      E       指数字节，偏置 129
+1..+5  尾数    39 位，小端（+1 最低字节）；AF 的 bit39 = 符号位（落在 +5 的 bit7）
                ordinal 没有符号位，整 40 位都是尾数
全 0 六字节 = 0.0（字段从未初始化）
```

实现要点（都是为了让结果与 Pascal/Python 侧**逐位一致**）：

* 解码用「整数 × 2 的整数次幂」，只用 `*2` / `*0.5`（精确的 2 的幂），**不经过 `pow/exp/ln`**，避免 `exp(y*ln2)` 的 1 LSB 舍入差。
* 编码按「39 位尾数、四舍五入（.5 向上）」；进位到下一个 2 的幂时 `mant := 0; exp++`。
* `encodeAF(0/NaN)` → 全 0；`encodeOrdinal(负数)` → 抛 `IllegalArgumentException`（原版也拒绝负序号）。

**4 个锚点（任务书给定，sm19.exe 实际写出的字节）全部逐字节相等**：

| 值 | 期望字节 | 编码结果 | 解码回读 |
|---|---|---|---|
| 1.2（AF） | `81 9A 99 99 99 19` | ✅ 相同 | 1.2000000000000 |
| 3.92（AF） | `82 14 AE 47 E1 7A` | ✅ 相同 | 3.9199999999982538（1 LSB 内） |
| 4.5（ordinal） | `83 00 00 00 00 10` | ✅ 相同 | 4.5 精确 |
| 12345.6789（ordinal） | `8E 90 31 B7 E6 40` | ✅ 相同 | 12345.678900（相对误差 < 1e-12） |

外加：解码→重编码必须还原同样字节（8 个样本，含 EXTEST 里真实出现的 `81 F2 D2 4D 62 18 = 1.1905`）、
AF 负数的符号位、0 值、1..6 与 0..200000 两段往返精度（相对误差 < 1e-11）。

---

## 3. 两阶段提交（数据安全核心）

`data/Commit.kt`，逐行对照 `smextract.CommitFiles`：

```
阶段 1：所有文件先写成 <path>.tmp；任何一步失败就删已写的 tmp，原文件一个字节不动
阶段 2：全部成功后逐个 rename 覆盖（旧的先改名 <path>.bak），失败按 .bak 回滚
收尾：删掉所有 .bak
```

与 Pascal 的**有意差异**（都不改变落盘语义，只为更安全 / 可验证）：

1. **内容没变的文件跳过**（`FileWrite.isChanged` 先比字节）。Pascal 的 `RegWriteFamily` 也这么做；
   好处是「打开再关闭」不产生任何写盘，方便与原版做 SHA-256 对比。空提交（一个文件都没改）视为**成功**。
2. **阶段 2 失败时把当前这个孤儿 `.tmp` 也删掉**。Pascal 只删 `i+1..n-1`，会留一个 `.tmp`
   （原版靠用户手动 "Recovery → Delete garbage"）；删掉它只会更干净，不影响数据安全。
3. **写 / rename 可注入钩子**（`writeHook` / `renameHook`），供单测模拟「中途失败」。
   生产路径不传钩子时行为与 Pascal 相同。

单测钉住的三条性质（`TwoPhaseCommitTest`，5 个用例）：

| 场景 | 断言 |
|---|---|
| 阶段 1 第 2 个文件写失败（注入 IOException） | a.dat / b.dat **字节完全不变**，不留 `.tmp`，错误信息含 `stage 1` |
| 阶段 2 第 2 个文件 rename 失败 | 已替换的 a.dat **按 .bak 恢复成原字节**，b.dat 不变，不留 `.tmp/.bak` |
| 成功路径 | 内容真的变了，`written = [a.dat, b.dat]`，无残留 |
| 内容不变 | 一个文件都不写（mtime 也不变） |
| 新文件（父目录不存在） | 自动建目录并写入 |

---

## 4. 数据层（逐字段对照，不猜）

### 4.1 `data/ElementInfo.kt`（118 字节）

字段表与任务书/实测一致，全部有 named 访问器（`EI.*` 偏移常量 + `ElementInfo` 属性）：
`+0 type / +1 state / +2 titleId / +6 componPos / +12 reps / +16 interval / +18 action /
+20 lastRep(f64) / +28 AF / +34 ratio / +40 historyRow / +44 referenceNo / +48 FI(u8) /
+49 totalPostpones / +53 recentPostpones / +61 templateId / +65 conceptId / +69 conceptNo /
+73 linkNo / +103 ordinal`。

`ElementTable` = 整表 + 纯字节运算：`findFreeSlot / countFree / liveCount / maxOrdinal /
firstLiveOfType / put / record / info / ensureRows / newElementRecord`。

**新建元素记录**（`ElementTable.newElementRecord`，= `smwrite.NewElementRecord`）：

```
底稿 = 整条模板记录（未解字段一个都不动），只覆盖：
  +0 type、+1 = 1、+2 titleId、+6 componPos
  +12 reps = 1、+16 interval = 1、+20 = 创建时刻、+34 ratio = 1.0、+40 = 0
  +18 = 1（新建元素的动作码）
  +28 AF：0 = 按类型默认（Topic/Concept 1.2，Item 3.92）
  +103 ordinal：< 0 = 10000 + 活元素数（原版规则，不是 MaxOrdinal+1）
```

⚠ P0_SCHED_WRITEBACK.md / 研究任务 C2 的 P2：底稿是整条模板记录，**必须显式清复习状态**，
否则在已复习 4 次的文章上挖空得到的新 Item 会「假装已经复习过」（reps=4、+40=18、due 日期全是别人的）。

`TDateTime`：Delphi 纪元 1899-12-30；`dayOnly` 用 floor（负数日期也对）；
**两套日号**明确分开：`dayIndex()` 返回 **0-based**（workload.dat 用）、`dayNumber() = dayIndex()+1`
（元素 +18 / repetitions.dat 用）。

### 4.2 `data/Contents.kt`（37 字节）

`CT.*` 常量 + `ContentItem` + `ContentsBuffer`：
`detachRow / bumpAncestors / insertAsLastChild / insertAfterSibling / markRowDead / clearFlags /
childrenOf / rootRow / verify(skipDeadRows)`。

同时维护 `+21 DescendantCount`（子孙总数）**和** `+25 ChildCount`（直接子数）——
少了 +25，原版 Contents 树不给主题画展开框，新元素在界面上完全看不到。

`verify(skipDeadRows = true)` 是默认口径：原版删过元素的集合里，`contents.dat` 会留
`flags=1` 的死行（EXTEST 的 row12/13：`parent=7` 但不在子链上），**我们的校验器不该比原版严**。

### 4.3 `data/Registry.kt`（4 文件族）

`Reg` 常量：`.mem` 30B（+0 useCount / +4 linkType / +10 rtxOffset / +14 rtxLength /
+18 lstRelated / +22 fileSlot / +26 unknown）、`.lst` 8B/节点、`.ptr` 4B/成员、`RTX_TRAIL=6`、
`FILL=0x02`、`PTR_KEY_MARK=0xFF`（**注意两者不是一回事**）。

`RegistryBuffers`：`addTextLinked`（新成员 = mem 行数+1，useCount=1、新 lst 节点、rtx 记录
`<text> 00 <i32 id> 01`、ptr 按排序键插入）、`tombstone`（use=0 / linkType=0 / rtxOffset=0 /
lstRelated=0，**rtxLength 保留**，rtx 段填 0x02，ptr 摘成员）、`verifyChains`、`isLive(member, useRtxOffset)`。

按族判活：`useRtxOffset=true` 看 `+10`（**Link/Reference 族的活记录 linkType 就是 0**），
否则看 `linkType != 0`（Text/媒体/Template）。

ptr 排序键：`[...]`、`[.]` 各替换成 `0xFF` 再按无符号字节序比较（挖空文本排在原文之后）。
实现上踩过一次坑并已修：一开始误用了墓碑填充字节 `0x02`，测试立刻抓到（§7 的 `ptrSortKey...`）。

### 4.4 `data/Compon.kt`

组头 `0xD431 / length / dummy(低字节=槽位) / n / skip(43)`，组件尺寸 `(typeHeader shr 8) + 3`，
registryId 在组件内 `+20`。读：`parseGroup / scanGroups / firstHtmlRegistryId / firstHtmlOffset`。
写：`standardReserved()`（`05 00 00 FF 01` + 18×0 + `01`@+23 + 19×0）、
`buildBlock(slot, geos, rids, reserved)`（`length = 11 + skip + Σsize - 4`）、
`appendBlock`（首尾相接、不 4 字节对齐）、`setFirstHtmlRegistryId`（原地改 4 字节）。

---

## 5. 集合读取（`engine/Collection.kt`）

`class CollectionStore(override val root: String) : CollectionWriter`（因此也是 `CollectionReader`）。
构造 `CollectionStore(root)`；推荐伴生工厂 `CollectionStore.open(root): CollectionStore?`（构造 + load，失败 null）。
另有 `reloadFromDisk()`（事务提交后自动调用）。

| 契约方法 | 实现口径 |
|---|---|
| `load()` | 读 `info/ElementInfo.dat`（缺失 = false）+ `info/contents.dat` |
| `element(slot)` | 空槽 → null；`nextRep = dayOnly(+20) + interval` |
| `allSlots()` | 活元素槽位升序（`titleId != -1`） |
| `childrenOf(slot)` | contents first/next 链 |
| `title(slot)` | `+2` → Text 池成员 → 去开头控制字符 + Trim（= `smcollection.ElementText`） |
| `body(slot)` / `bodyHtml(slot)` | **槽位 → componPos → 第一个 HTML 组件的 registryId → Text 池**（不能按 titleId 找：EXTEST 里 titleId=3 被 slot3/slot9 共用） |
| `buildTree(root=1)` | 递归 + 环保护（visited / 深度 512） |
| `dueSlots(dayNumber)` | 见下 |
| `queue()` | `info/priority.sub` 原样 |
| `dayZero()` | `ElementInfo.dat` 第 0 条 `+20` 的日期部分（= `smworkload.CollectionFirstDay`） |
| `todayDayIndex()` | `dayIndex(now, dayZero)`，**0-based** |
| `stats()` | liveElements / queueLength / dueTopics / dueItems / todayBurden(workload 今天那格) / dayNumber(**1-based**) |

### 5.1 到期判定

```
到期 = dayIndex(+20) + interval <= dayNumber        // dayNumber 是 0-based（与 workload.dat 一致）
过滤：空槽 / 非 Topic·Item / 退役(+1=2) / 从未排程(reps=0 且 interval=0)
顺序：priority.sub 原顺序；priority.sub 里缺的到期元素按槽位升序补在后面（缺口自愈）
```

### 5.2 EXTEST 实测（只读，单测断言）

```
ElementInfo.dat = 1534 字节 = 13 条记录，其中 11 条活元素（slot 1..11），2 条空槽（slot 12/13）
slot 1（root）= Concept、+1=2、componPos=-1、ordinal=0、AF=1.2
slot 2..11 interval = 1,6,3,1,1,1,1,4,4,3；reps 全 1；FI 全 10；+18 全 1
AF 实测：slot2=1.1905、slot3≈1.683575、slot4=3.92（Item 默认）
contents：root(1) children=[2,7]；2→[3,4,5,6]；7→[8,9,10,11]（+12/13 是 flags=1 死行）
priority.sub = [8,9,10,11,7,6,5,3,4,2,1]
dayZero = 46348.0（2026-11-22）
dueSlots(0) = []；dueSlots(1) = [8,7,6,5,2]；dueSlots(11) = [8,9,10,11,7,6,5,3,4,2]
stats：liveElements=11、queueLength=11、dueTopics=7、dueItems=3（今天 2026-12-03 = 第 11 天）
```

> 「元素数=11」按**活元素**口径（`titleTextId != -1`）成立；文件里实际是 13 条记录，多出的 2 条是空槽。

### 5.3 Text 注册表实测

`Text.mem = 480B = 16 成员`、`Text.ptr` 顺序 **16/16 复现原版**：
`[9,16,13,2,6,10,15,12,7,11,4,3,1,5,8,14]`；member 1 = "EXTEST"、member 4 = slot2 的标题、
member 9 = 带 CRLF 的正文。

### 5.4 组件实测

`compon.dat = 3861B = 35 个组件组`，首尾相接铺满（`sum(span) = 3861`，0 残留）；
每组的 `length` 与实际组件尺寸一致（无 `inconsistent` / `truncated`）。
首 HTML registryId：slot2→9、slot3→3、slot4→2、slot5→9、slot6→6、slot7→16、slot8→2、slot9→3、slot10→14、slot11→13。

---

## 6. 集合写入（`engine/CollectionWriter.kt`，`TxScopeImpl`）

`CollectionStore.transaction { ... }`：块内所有改动先落内存（`TxFiles`），**块正常结束才一次性两阶段提交**；
块抛异常 → 丢弃内存改动并原样抛出，磁盘一个字节不动。

| TxScope 方法 | 对应 Pascal | 实际写的字段 |
|---|---|---|
| `elementBytes / putElementBytes` | 原始 118 字节读写 | 整条 |
| `createElement` | `smbatchimp.CreateElement` | 新记录（§4.1）+ contents 挂链（+21/+25）+ priority.sub 补队尾 |
| `putTitle` | `uContents.RenameElement` | 追加新 Text 成员 + `+2` 改指向（旧成员一个字节不动，可能被别的元素共用） |
| `putBody` | `smelwindfmt.FmtWriteBody` | 追加新 Text 成员 + 第一个 HTML 组件 `+20 registryId` 原地改（组长度不变）；无组件时补一组并改 `+6` |
| `appendHistory` | `smsched.BuildHistoryRecord` + `LrnCommitWithHistory` | 39 字节：`+0 slot / +4 reps / +6 lapses / +8 marker=1 / +10 when / +18 AF / +24 grade / +25 新间隔×1000`，`+27` **继承该元素自己的模板**；同一次里把 `+40` 指到新行号 |
| `putSchedule` | `smsched.WriteSchedInfo` | `+12 / +16 / +28 / +34 / +40`；`lastRep > 0` 时另写 `+20` |
| `putState` | `smelwindlearn` | `+1` |
| `putRepetitions` | `smderived.DerivedApplyRepetition` | `repetitions.dat[slot-1]`（按需补零扩展） |
| `bumpWorkload` | `smderived.DerivedApplyWorkloadDelta` | 8 字节/天：Item→`+0`、Topic→`+2`，夹 `[0,65535]`，按需补记录；Concept/Task 不计入 |
| `moveToQueueTail` | `smcommands.MoveToQueueTail` | priority.sub（先 `QueueAfterAddingSlot` 修缺口，再挪队尾） |
| `ensureQueueConsistent` | `smwrite.QueueAfterAddingSlot` | priority.sub（去死 id、保原序、按槽位升序补缺） |
| `retireElement` | `smelwindlearn.LrnTopicDone` | `+1=2 / +12=0 / +16=0 / +34=6×0 / +18=dayIndex(+20)+1` |

单测（`CollectionStoreWriteTest`，18 个用例，全部在 `C:\sm19probe\KT_DATA_CORE` 的 EXTEST 副本上）：

* 新建元素：槽位 = 12（复用空槽）、reps=1/interval=1/+18=1/+40=0/ratio=1.0/AF=3.92/ordinal=10011、
  `+20` = 创建时刻、标题正文读回一致、`childrenOf(7)` 末尾出现 12、`+25` 4→5、`+21` 4→5、root `+21` 10→11、
  `flags` 清 0、`contents.verify()` OK、priority.sub 尾部出现 12、Text 成员 16→18、组件组可解析且正文一致。
* 非法父槽位 → 返回 0 且**一个文件都不写**。
* 显式 AF / ordinal 生效。
* `putTitle`：新成员号 > 16、旧成员保留（slot3 的标题不变）。
* `putBody`：`compon.dat` 大小不变（原地改 registryId）；无组件元素补组并改 `+6`。
* `putTitle` 打空槽 → `IllegalArgumentException`，集合不变。
* `appendHistory`：行号 16、39 字节逐字段断言（含 `+27` 从该元素上一条历史继承 = 2）、`+40` = 16；
  没有历史的元素 `+27` 写 0（**绝不抄别的元素**）。
* `putSchedule`：5 个字段写对，其它字段（type/titleId/componPos/FI/ordinal）不动。
* `retireElement`：`+1=2 / +12=0 / +16=0 / +34=0 / +18=1`，AF 不动。
* `putState / putRepetitions / bumpWorkload`（含负 delta 夹 0）。
* `moveToQueueTail(5)`、`ensureQueueConsistent()`（手工砍队列后补回）。
* **异常回滚**：块里连做 3 个写 + `error()` → 整个集合 SHA-256 快照完全不变，无 `.tmp/.bak` 残留。
* 空事务：不写任何文件。
* 一个事务里多写落地。

---

## 7. 单元测试结果

**真实工程的 `gradle test` 里 A 的 50 个测试全绿**（161 个测试里只有 4 个红，且都在 B 的
`engine/*Test`，与 A 无关）：

```
$ cd F:\Projects\逆向\kotlin
$ gradle test --no-daemon --offline -Dorg.gradle.jvmargs="-Dfile.encoding=GBK -Xmx768m"
BUILD FAILED（4 个失败，全是 B 的）

com.supermemo.data.CollectionStoreWriteTest  tests 18  skipped 0  failures 0   ← A
com.supermemo.data.ExtestReadTest            tests  9  skipped 0  failures 0   ← A
com.supermemo.data.Real48Test                tests 10  skipped 0  failures 0   ← A
com.supermemo.data.RegistryComponTest        tests  8  skipped 0  failures 0   ← A
com.supermemo.data.TwoPhaseCommitTest        tests  5  skipped 0  failures 0   ← A
com.supermemo.engine.ClozerTest              tests 11  failures 1              ← B
com.supermemo.engine.CommandsEngineTest      tests 16  failures 1              ← B
com.supermemo.engine.ExtractorTest           tests 14  failures 1              ← B
com.supermemo.engine.SchedulerTest           tests 18  failures 0              ← B
com.supermemo.engine.WorkloadPriorityTest    tests 22  failures 1              ← B
com.supermemo.reader.*                       tests 30  failures 0              ← D
TOTAL 161 tests / 4 failures（A: 50/50 绿）
```

> B 的 4 个失败与本模块无关（不 import 任何 `com.supermemo.data.*` / `CollectionStore`，
> 已用 grep 核对）：`ClozerTest` 的正文标记、`CommandsEngineTest` 的 Topic 链、
> `ExtractorTest` 的字符计数、`WorkloadPriorityTest` 的 workload 记录。

### ⚠ 本机环境坑（`gradle test` 直接跑会全红，不是代码问题）

工作目录路径含中文（`F:\Projects\逆向\kotlin`）。Gradle 把 test worker 的 classpath 写进
`@argfile` 时用 **UTF-8**，而 worker（JDK 17 toolchain）按 **平台编码 GBK** 读 →
测试类名被解码乱掉，表现为：

```
CollectionStoreWriteTest > initializationError FAILED
    java.lang.ClassNotFoundException: com.supermemo.data.CollectionStoreWriteTest
（15 个测试类全部 initializationError，一个都没真正跑）
```

两种已验证的规避（都不需要改 `build.gradle.kts`）：

1. **给 daemon 换编码（推荐，命令还是一行）**：
   ```
   gradle test --no-daemon --offline -Dorg.gradle.jvmargs="-Dfile.encoding=GBK -Xmx768m"
   ```
   （PowerShell 里要用 `cmd /c "... -Dorg.gradle.jvmargs=`"-Dfile.encoding=GBK`" ..."` 包一层，
   否则 `-D...` 会被当成 task 名。实测这样 161 个测试全部真正执行。）
2. **走 ASCII 路径的 junction**：
   ```
   cmd /c mklink /J C:\sm19probe\kt_a F:\Projects\逆向\kotlin
   cd C:\sm19probe\kt_a ; gradle test --no-daemon --offline
   ```
   （同一份文件、同一个 build 目录，只是路径不含中文。）

给 lead 的建议：如果希望 `gradle test` **不加参数**就能跑，需要在
`F:\Projects\逆向\kotlin\gradle.properties` 里加 `org.gradle.jvmargs=-Dfile.encoding=GBK -Xmx768m`
（该文件不属于 A 的所有权，我没有创建）。

另注：并发跑构建也会互相踩（我实测到另一个 agent 同时构建时
`build/test-results/test/binary/output.bin` 被锁、以及 `copyRecursively` 撞车）。
测试夹具已改成**每次用唯一副本目录** `C:\sm19probe\kt_runs\KT_<name>_<pid>_<seq>_<nano>`，
避免多进程同时复制同一个 `KT_DATA_CORE`。

### 测试文件（`src/test/kotlin/com/supermemo/data/`）

| 文件 | 覆盖 |
|---|---|
| `TestFx.kt` | 夹具：只读 EXTEST、每次唯一副本、SHA-256 快照、.tmp/.bak 残留检测 |
| `Real48Test.kt` | 4 个锚点 + 重编码稳定 + 负 AF 符号位 + 负 ordinal 拒绝 + 往返精度 |
| `TwoPhaseCommitTest.kt` | 阶段 1/2 中途失败回滚 + 成功路径 + 跳过未变文件 + 新文件 |
| `ExtestReadTest.kt` | 13 记录/11 活元素、树形、标题正文、队列、dueSlots、dayZero/stats、字段实测值、**读完 EXTEST 哈希不变** |
| `RegistryComponTest.kt` | Text 16 成员 + ptr 顺序、0x02 过滤、AddTextLinked 四文件、排序键、墓碑、Link 族判活、BuildBlock 往返 |
| `CollectionStoreWriteTest.kt` | 写事务 18 个用例（§6 列表）+ 回滚/空事务 |

另外 `work/acheck/` 是一个**只编译/测试 A 子集**的侧工程（`kotlin("jvm") 2.0.0`，
srcDirs 指到 `../../src/main/kotlin/com/supermemo/{core,data,engine}`），
在 `ui/**` 还没编译通过、或想快速只跑 A 的测试时用：
`gradle -p work/acheck test --no-daemon --offline`。它不修改真实 `build.gradle.kts`。

---

## 9. 与 Pascal 的差异（全部有意，逐条说明）

| # | 位置 | Pascal | Kotlin | 为什么 |
|---|---|---|---|---|
| 1 | `CommitFiles` | 只写所有列出的文件 | **内容没变的文件跳过**；空提交 = 成功 | 便于「打开→关闭」字节不变；与 `RegWriteFamily` 同思路 |
| 2 | `CommitFiles` 阶段 2 失败 | 只删 `i+1..n-1` 的 tmp（留孤儿） | 连当前 tmp 一起删 | 更干净；不触碰已恢复的原文件 |
| 3 | `NewElementRecord` | 不写 `+18`（继承模板） | 显式写 `+18 = 1` | EXTEST 全部新建元素都是 1；避免从 Done 模板继承 10 |
| 4 | `NewElementRecord` | 模板由调用方给 | 模板 = 同类型第一个活元素 → 父元素 → 第 1 条 | 与 `uContents.AddChild` 完全一致 |
| 5 | `createElement` 空正文 | `smbatchimp` 仍建 HTML 组件（指向空文本成员） | **空正文不建组件**（`+6 = -1`） | 少一个无意义组件；正文非空时行为一致 |
| 6 | `putTitle/putBody` | 追加新成员、旧成员不动 | 同 | 一致（**没有**原地改共享成员） |
| 7 | `putBody` 无组件时 | `FmtWriteBody` 直接报错「没有 HTML 组件，正文无处可放」 | 补一个 HTML 组件组并改 `+6` | 数据核心层更通用；调用方少一个失败分支 |
| 8 | `putSchedule` | `WriteSchedInfo` 把 AF 夹到 `[1.2,6.0]`、interval 夹到 50000 | **不做业务夹取**，只按字段宽度（interval 0..65535，AF 交给 Real48 范围检查） | AF 1.2 是 Item 下界，Topic 实测有 1.1905；学习模块自己管公式上界 |
| 9 | `putSchedule` 的 `+20` | 不写（`smsched` 明确不改 +20） | `lastRep > 0` 时写（0 = 不动） | 契约把 `lastRep` 传进来了；原版重复时确实会改 +20（P0 §7.1），默认行为仍是「不动」 |
| 10 | `appendHistory` 的 `+27` | 从模板继承 | **只从该元素自己**的上一条历史继承，没有历史写 0 | `+27` 是按元素固定的常量，抄别的元素会写错 |
| 11 | `retireElement` | Done 还会挪队尾、写 `repetitions=0` | 只写 `+1/+12/+16/+18/+34` | 契约要求单一职责；队列与 repetitions 由学习模块在同一次事务里做（P0 §1.2） |
| 12 | `MoveToQueueTail` | 走 `SMPWriteQueue` 的成员护栏（队列必须是全部活元素的排列，否则拒绝） | 先 `QueueAfterAddingSlot` 修缺口再挪尾 | 缺口的队列会让所有队列写入被拒绝，集合无法自愈（研究任务 C2 的 P1+P6） |
| 13 | `bumpWorkload` | 只写 Item/Topic | 相同；Concept/Task 视为不计入 | workload.dat 只有 item/topic 两列 |
| 14 | `dueSlots` | 原版用 `Outstanding*.sub` 派生缓存 | 直接从元素记录算，另给 `queue()` 读 priority.sub | 缓存是派生数据，A 模块不维护它（B/后续模块负责） |
| 15 | `stats().dayNumber` | `CollectionDayNumber` 返回 1-based | 1-based（同时提供 `todayDayIndex()` 0-based） | 与原版 `collection.ini [Stats] Day` 同口径 |
| 16 | `ElementInfo.isRetired` | `+1 == 2` | `+1 == 2 && type != Concept` | root 是 Concept 且 `+1 = 2`，它不是「退役的学习元素」 |
| 17 | `Text` 成员文本 | `TextPool` 顺序扫描 + 过滤 0x02 | 按 mem 的偏移随机访问 + 过滤 0x02 | 两种都对；随机访问不会因为 0x02 游程错位 |
| 18 | `elements/<slot>.HTM` | 写入时同步 | **不写** | 不在任务清单里；需要时由 UI/阅读器层补 |
| 19 | `verifyChains` 在 EXTEST 上 | 原版数据 `useCount=4` 但链长 1 | 同（不修改原数据） | EXTEST 的 Text 链本来就不自洽，只能当「只读样本」 |

**没有差异的部分**（逐字节对照过）：`Real48` 编解码、`.mem/.rtx/.lst/.ptr` 四件套布局、
ptr 排序键、组件组布局与 `length` 公式、contents 双向链与 `+21/+25`、两阶段提交的步骤顺序、
`priority.sub` 修缺口算法、`workload.dat` 8 字节/天、`newElementRecord` 的干净状态。

---

## 10. 给其他模块的接口说明

```kotlin
// 打开集合（失败返回 null = 只有只读 UI）
val store = CollectionStore.open(path) ?: return

// 读
store.loaded / store.root
store.element(slot)        // ElementView?（空槽 null）
store.allSlots()           // 活元素槽位升序
store.buildTree(1)         // core.TreeNode
store.childrenOf(slot)
store.title(slot) / store.body(slot) / store.bodyHtml(slot)
store.dueSlots(dayNumber)  // dayNumber 是 0-based！今天 = store.todayDayIndex()
store.queue()              // priority.sub 原样
store.dayZero() / store.todayDayIndex() / store.todayDayNumber() / store.stats()

// 写（必须走 transaction；块正常结束才落盘）
store.transaction {
    val slot = createElement(parentSlot = 7, type = 1, title = "Q", body = "A")
    putSchedule(slot, reps = 1, interval = 1, af = 3.92, ratio = 1.0,
                lastRep = TDateTime.now(), lastHistoryRow = 0)
    appendHistory(slot, reps = 1, lapses = 0, whenTdt = TDateTime.now(),
                  af = 3.92, grade = 5, newIntervalMs = 1000)
    bumpWorkload(dayIndex = store.todayDayIndex(), delta = 1, type = 1)
}
```

⚠ 给学习模块（B）的三个约定：
1. `putSchedule` 的 `interval` 直接写 `+16`（不做 clamp 到 50000，那是提交层的事）；
   AF 不做夹取——公式的上界由 `Scheduler` 决定。
2. `appendHistory` 已经负责写元素 `+40 = 新行号`；同一事务里再调 `putSchedule(..., lastHistoryRow=-1)` 不会覆盖它。
3. 退役（Done）请自己再调 `moveToQueueTail(slot)` + `putRepetitions(slot, 0)`（原版 Done 会做，`retireElement` 故意不做）。

⚠ 给 UI（C）：
* `CollectionStore` 非线程安全，全部在 UI 线程调用。
* `transaction` 里抛异常 = 回滚并原样抛出（不需要自己 try/catch 来"撤销"）。
* `element(slot).isRetired` 对 Concept root 返回 false（root 的 `+1` 也是 2）。

---

## 11. 已知限制 / 待办（不在 A 的范围）

1. `OutstandingItems.sub / OutstandingTopics.sub / Outstanding.sub` 三个派生缓存**没有维护**（A 只做元素与队列）。
2. `elements/<slot>.HTM` 镜像文件没有写（原版写入时会同步）。
3. `reference/link/concept` 的注册表族（`Reference.*` / `Link.*`）只有通用字节层 + 按族判活，没有高层增删接口（属于后续 Concept/Link 模块）。
4. `sm8opt.dat` / `collection.ini`（Midnight shift、Outstanding day）没有读写；`todayDayIndex()` 直接用系统时间，不接受 midnight shift。
5. 写盘后不更新 `stats/*.dat`（原版统计另算）。

---

## 12. 安全与纪律

* 所有实验都在 `C:\sm19probe\KT_DATA_CORE` / `C:\sm19probe\kt_a` 的副本上做；
  `C:\supermemo\systems\` **一次都没写**（有单测用 SHA-256 快照断言读完 EXTEST 后字节不变）。
* 没有 `git commit`。
* 未修改：`core/Contracts.kt`、`engine/Scheduler.kt`、`engine/Commands.kt`、`engine/Extractor.kt`、
  `ui/**`、`reader/**`、`build.gradle.kts`。
* 测试产生的临时集合副本可以随时删除（`C:\sm19probe\kt_runs\*`、`C:\sm19probe\kt_a_out`、
  `C:\sm19probe\kt_a` 是 junction；测试跑完会自己清理 30 分钟前的旧副本）。

---

## 13. 测试隔离方案（lead 反馈后补，2026-12-03 19:0x）

### 13.1 现象与根因

lead 用 JUnitCore 在 18:30 / 18:36 两次跑同一个测试类，失败数 1 → 5，且失败方法不固定。
**这不是代码的随机性，是共享临时目录被并发改写**。三处证据都指向同一类错误：

```
java.io.IOException: Source file wasn't copied completely, length of destination file differs.
    at kotlin.io.FilesKt__UtilsKt.copyRecursively(...)  ← TestFx.freshProbe
kotlin.io.FileAlreadyExistsException: C:\supermemo\systems\EXTEST\registry\Program.lst
    -> C:\sm19probe\KT_DATA_CORE\registry\Program.lst: The destination file already exists.
java.lang.IllegalStateException: collection not loaded: C:\sm19probe\KT_DATA_CORE
java.lang.ClassNotFoundException: com.supermemo.data.CollectionStoreWriteTest   ← build/classes 被并发构建清掉
```

原因有两个，都在测试侧（实现没问题）：

1. **旧夹具把所有用例复制到同一个固定目录** `C:\sm19probe\KT_DATA_CORE`（先 `deleteRecursively` 再复制）。
   两个进程/两次运行同时复制同一个目录，就会在 `copyRecursively` 中途撞车；
   撞车后留下的半成品目录让后续用例 `CollectionStore.open` 失败（`collection not loaded`）。
2. **这个工作目录当前有多个 agent 在并发构建**：`build/classes/kotlin/{main,test}`、
   `build/test-results/.../output.bin` 会被别的 `gradle` 构建删掉/占用 →
   JUnitCore 直接从 `build/classes` 取类时就会 `ClassNotFoundException`。

### 13.2 修法（已落地）

`TestFx.freshProbe(name)` 改成**每次调用一个唯一副本，绝不共用**：

```kotlin
// 路径唯一：name + 进程号 + 原子序号 + 纳秒
val dest = File(probeRoot, "kt_runs/KT_${name}_${pid}_${seq.incrementAndGet()}_${System.nanoTime()}")
extest.copyRecursively(dest, overwrite = true)   // 目标目录一定不存在，不可能撞车
```

* 每个 `@Test` 自己调 `probe()` 拿一份**全新副本**（等价于 `@Before` 里建、用例间零共享）；
  没有共享字段，所以不需要 `@After` 清理也能保证隔离。
* `kt_runs` 下超过 30 分钟的旧副本会被尽力删除（`cleanStaleProbes`），跑完不留垃圾。
* 顺带一个副作用：副本目录唯一之后，`TestFx.snapshot()`/`leftovers()` 的哈希对比也不会被别的用例干扰。

### 13.3 验证（都是隔离后重跑的）

驱动脚本 `work/a_tests.ps1`：**自己编译到 `C:\sm19probe\kt_a_out`**（不碰 `build/classes`，
所以别的 agent 的 `gradle clean` 影响不到），再用 `work/junit/MethodRunner.java`
（JUnit4 `Request.method`）逐个方法跑。

```
# 1) 5 个测试类整体（隔离编译 + 私有输出目录）
PASS  Real48Test                 (10 run, 0 failed)
PASS  TwoPhaseCommitTest         ( 5 run, 0 failed)
PASS  ExtestReadTest             ( 9 run, 0 failed)
PASS  RegistryComponTest         ( 8 run, 0 failed)
PASS  CollectionStoreWriteTest   (18 run, 0 failed)
RESULT: ALL PASS        ← 50/50

# 2) lead 报的 5 个方法，一个一个单独跑
PASS  createElementGivesACleanUnreviewedRecord          (1 run, 0 failed)
PASS  putBodyPatchesTheFirstHtmlComponentInPlace        (1 run, 0 failed)
PASS  appendHistoryWrites39BytesAndUpdatesHistoryRow    (1 run, 0 failed)
PASS  createElementHonoursExplicitAfAndOrdinal          (1 run, 0 failed)
PASS  putScheduleWritesTheFiveScheduleFields            (1 run, 0 failed)

# 3) 同一个类连跑 3 次（专门验证「用例互相污染」）
PASS  CollectionStoreWriteTest (whole class)  (18 run, 0 failed)   × 3
```

结论：**没有独立失败，也没有互相污染**；之前的红全是「共用 `KT_DATA_CORE` + 并发构建」造成的。

### 13.4 给 lead 的复跑方式（推荐）

```powershell
cd F:\Projects\逆向\kotlin
.\work\a_tests.ps1              # 5 个类全跑
.\work\a_tests.ps1 -Methods     # lead 报的那 5 个方法单独跑
.\work\a_tests.ps1 -Repeat      # CollectionStoreWriteTest 连跑 3 次
```

或走 Gradle（需要绕开中文路径的 test-worker classpath bug，见 §7）：

```powershell
cmd /c "gradle.bat test --no-daemon --offline -Dorg.gradle.jvmargs=``"-Dfile.encoding=GBK -Xmx768m``" "
```

### 13.5 顺带核对 lead 的第 3 点（新建元素状态）

实现与测试**都是** `reps=1 / interval=1 / +20=Now / +34=1.0 / +40=0`（+18=1），
与 `P0_SCHED_WRITEBACK.md` 的原版实测一致；测试里有逐字段断言
（`createElementGivesACleanUnreviewedRecord` 的 `e.reps == 1`、`e.interval == 1`、
`e.lastHistoryRow == 0`、`e.ratio == 1.0`）。我的代码里**没有**出现过 `reps=0/interval=0` 的旧值。

