# Kotlin 迁移阶段 2 · F 模块交付报告（知识组织 + Browser）

> 执行 agent：`knowledge-org`　工作目录：`F:\Projects\逆向\kotlin`
> 完成时间：2026-12-03 19:3x　基线：阶段 2 契约 `core/Contracts2.kt`（未改动）
> 状态：**完成**（compileKotlin 通过；`run-tests.ps1` **229 passed / 0 failed**，其中本模块 6 项）

---

## 0. 一页结论

| 项 | 结果 |
|---|---|
| `compileKotlin` | ✅ BUILD SUCCESSFUL（JDK 17 工具链；命令见 §9） |
| `run-tests.ps1` | ✅ **229 passed / 0 failed**（阶段 1 基线 161 → 阶段 2 其他 agent 追加后 229，含本模块 `KnowledgeTest` 6 项） |
| Reference（`registry/reference.dat` 32B + `Reference.*` + 元素 `+44`） | ✅ 读/增/改/删全部真写盘；删除只清内容不删行 |
| Link（`registry/Link.*` + 元素 `+73`） | ✅ 建组/并组/解除；`Link.mem/.rtx/.lst/.ptr` 字节级断言通过 |
| Concept（`Concept.*` + `+65/+69/+0` + `collection.ini`） | ✅ 挂概念/解除/默认概念；`concept.dat` 只读 |
| Browser（功能组 4） | ✅ 表格 + 6 种筛选 + 6 种排序 + 点击打开 |
| 右栏 tab（功能组 14） | ✅ 引用 / 链接 / 概念三个 `Panel` + `KnowledgeTabs` 容器 |
| 截图 | ✅ `C:\sm19probe\shots_kotlin\f_browser_reference.png` / `f_link_tab.png` / `f_concept_tab.png` |
| 原始集合安全 | ✅ 只读 `C:\supermemo\systems\EXTEST`；所有写测试都在唯一名副本上 |

**核心判断**：Reference / Link / Concept 三套格式都已按原版实测字节实现，**没有私有格式**；
`KnowledgeOrganizer` 每个方法都有真实落盘路径（不是空实现）。

---

## 1. 交付物

| 文件 | 内容 | 转译/依据 |
|---|---|---|
| `src/main/kotlin/com/supermemo/engine/References.kt`（新） | `RefFormat`：32B 记录解析/编码、7 字段偏移、canonical text、`reference.dat` 行保留语义 | `R3_REFERENCES_FORMAT.md`、`R8B_REFERENCES_REPORT.md` |
| `src/main/kotlin/com/supermemo/engine/Links.kt`（新） | `LinkFormat`：30B mem 字段、rtx blob、lst 节点、ptr 成员、按 `rtxOffset` 判活 | `R12_LINKS_REPORT.md` |
| `src/main/kotlin/com/supermemo/engine/Concepts.kt`（新） | `ConceptFormat`：Concept 注册表、65B `concept.dat` 统计块（只读）、`CollectionIniFormat`（只改一个键、其余字节原样） | `R12_N_THIRD_BATCH_REPORT.md`、`READING_POSITION_RE.md` |
| `src/main/kotlin/com/supermemo/engine/KnowledgeStore.kt`（新） | `KnowledgeOrganizer` 完整实现 + 统一两阶段事务（元素 / 注册表 / dat / ini） | 本报告 §3 |
| `src/main/kotlin/com/supermemo/ui/browser/BrowserFilter.kt`（新） | 全部 / Topic / Item / 已记 / 未记 / 到期 | 原版 Browser 筛选项 |
| `src/main/kotlin/com/supermemo/ui/browser/BrowserSort.kt`（新） | 槽位 / 标题 / reps / 间隔 / 下次复习 / 优先级（+升降序） | 原版 Browser 排序 |
| `src/main/kotlin/com/supermemo/ui/browser/BrowserScreen.kt`（新） | 元素浏览器（LazyColumn + 表头 + 筛选条 + 排序菜单 + 搜索 + 点击行打开） | 功能组 4 |
| `src/main/kotlin/com/supermemo/ui/browser/KnowledgeDemo.kt`（新） | 独立演示窗口（Browser + 右栏三 tab），用于截图/手工验收，不改 `MainScreen` | — |
| `src/main/kotlin/com/supermemo/ui/browser/KnowledgeSeed.kt`（新） | 截图种子：复制 EXTEST 并真写三类数据 | — |
| `src/main/kotlin/com/supermemo/ui/concept/ReferencePanel.kt`（新） | 当前元素引用编辑器（7 字段 / 新建 / 保存 / 删除） | 功能组 14 |
| `src/main/kotlin/com/supermemo/ui/concept/LinkPanel.kt`（新） | 当前元素链接组（查看/跳转/解除/建立） | 功能组 14 |
| `src/main/kotlin/com/supermemo/ui/concept/ConceptPanel.kt`（新） | 概念列表 + 当前概念 + 设为元素概念 / 解除 / 设为默认，以及 `KnowledgeTabs` | 功能组 14 |
| `src/test/kotlin/com/supermemo/engine/KnowledgeTest.kt`（新） | 6 个用例：读 / 建引用 / 建链接 / 设概念 / 事务回滚 / 读原版探针 | 任务书 5 项 |
| `run-tests.ps1`（追加一行） | `com.supermemo.engine.KnowledgeTest` | lead 授权追加 |

阶段 1 A 报告 Open #3（「Reference/Link 注册表只有通用字节层，没有高层增删接口」）**由本模块关闭**。

---

## 2. 逆向格式（照抄原版，全部有实测出处）

### 2.1 Reference

`registry/reference.dat`：**32 字节/条**，记录号 = `Reference.mem` 成员号 = 元素 `+44`（1 基）。

```
+0   i32  flag        所有实测都是 0
+4   i32  Title       Text 注册表成员号
+8   i32  Author      Text 注册表成员号
+0xC i32  Date        Text 注册表成员号
+0x10 i32 Source      Text 注册表成员号
+0x14 i32 E-mail      Text 注册表成员号
+0x18 i32 Link        Text 注册表成员号
+0x1C i32 Comment     Text 注册表成员号
```

- `Reference.mem` 30B/条：活记录 `linkType = 0`，**判活看 `rtxOffset > 0`**。
- `Reference.rtx`：`<整条引用文本> 00 <i32 成员号> 01`；文本是 `Title: … Author: … …` 形式。
- `Reference.lst` 8B/节点 `(元素槽位, next)`；`Reference.ptr` 4B 成员号，按文本排序键排列。
- 元素侧 `ElementInfo +44 = ReferenceNo`。
- **原版两个怪癖（已复刻）**：
  1. Title 非空时，引用标题文本同时写成元素标题（`+2` 指同一个 Text 成员），Text 成员
     `useCount = 2`、链是 `[slot, slot]`（R8B §1 对 `T18 use=2 / node52=(7,51)` 的实测）。
  2. 改引用**只**改 `reference.dat` 的 8 个 int32，不更新 `Reference.rtx/mem`；删除时
     `reference.dat` 该行**清零但保留行号**，`Reference.mem` 墓碑化（rtx 段填 0x02、`rtxLength` 保留、ptr 摘除），
     元素标题不动（R3C_REF1 删引用后的 rec2 全 0 实测）。

### 2.2 Link（元素↔元素，不是正文 `<A>`）

`registry/Link.mem`：**30 字节/条**。

```
+0   i32 useCount     组内元素数（= 链长）
+4   u8  linkType     活记录就是 0
+10  i32 rtxOffset    Link.rtx 1 基偏移；0 = 墓碑（判活看这个）
+14  i32 rtxLength    text + 6；删除时保留
+18  i32 lstRelated   Link.lst 链头
+22  i32 fileSlot     0
+26  i32 ownerElement 创建成员的槽位
```

- `Link.rtx`：`<创建者元素标题> 00 <i32 成员号> 01`。
- `Link.lst` 8B/节点 `(元素槽位, next)`，**新节点前插**（新节点 next = 旧链头，mem+18 指新节点）。
- `Link.ptr` 4B 成员号，按成员文本排序键。
- 元素侧 `+73 = LinkNo`；同组元素 `+73` 相同。
- 实测交叉验证：R12 用本格式写出的 5 个文件与**原版 Create link 输出逐字节相同**，
  且原版打开后 `Concepts → List links` 能列出组内元素。

### 2.3 Concept

```
registry/Concept.mem  30B/条：活记录 linkType=0，rtxOffset 判活；
                      +26 owner = 所属元素槽位；成员文本 = 概念名（EXTEST: "Root: EXTEST"）
registry/Concept.lst  8B/节点：挂在概念成员链上的元素
registry/concept.dat  65B/条 = 16 × i32 + 1 字节（统计块，语义未定，只读）
collection.ini        [Concepts] Current Concept = <Concept 注册表记录号>（默认概念）
元素 +0               类型：链概念 → 4，解除 → 0
元素 +65 (i32)        conceptId = 概念组（元素所属概念元素槽位；ABC 集合普通元素全 1）
元素 +69 (i32)        ConceptNo = 概念注册表成员号
```

Ghidra `SetConceptNo`：`+69 = N`、`+0 = (N != 0) ? 4 : 0`，维护 Concept.lst 链；
**不动 `+65`**。本实现在设置概念时额外写 `+65`（见 §7 偏差）。

---

## 3. 写入实现：一个事务、一个两阶段提交

### 3.1 为什么没有直接用 `CollectionWriter.transaction { }`

阶段 1 `TxScope` 的 12 个方法与阶段 2 `TxScope2` 的 9 个方法**都没有**：

- 写 `registry/{Reference,Link,Concept}.{mem,rtx,lst,ptr}`
- 写 `registry/reference.dat`
- 写 `collection.ini`

而一次 Reference/Link/Concept 操作**天生**是「元素记录 + 注册表四件套 + dat + ini」的跨文件原子写。
拆成「元素事务 + 自己写注册表」两个提交，会留下半套数据（例如 `+44` 指了新成员但
`reference.dat` 还没写）——与原版 `smextract.CommitFiles` 的语义不符。

### 3.2 实际做法（不是绕过事务，是同一套事务层）

`KnowledgeStore.transaction { }`：

1. 新建 `TxFiles(rootDir)`（`engine/Registry.kt`，**就是 `CollectionWriter.TxScopeImpl` 内部用的同一个类**）；
2. 块内所有写（元素 118B、四个注册表族、`reference.dat`、`collection.ini`）先落在 `TxFiles` 内存层；
3. 块正常结束 → `TxFiles.commit()` = `TwoPhaseCommit.commit`（`data/Commit.kt` 的两阶段 `.tmp → rename`，
   失败按 `.bak` 回滚，内容没变的文件跳过）；
4. 块抛异常 → `files.discard()` 并原样抛出，磁盘一个字节不动；
5. 提交成功后 `CollectionStore.reloadFromDisk()` 让读缓存与磁盘一致。

`KnowledgeTest.transactionRollsBackEverythingWhenBlockThrows` 在块内同时改
元素 + Reference + Link + Concept + `reference.dat` + `collection.ini`，然后抛异常，
断言**全集合 SHA-256 映射与事务前完全相同、没有残留 `.tmp/.bak`** —— 已通过。

> 这是阶段 2 写层的一个真实缺口：`TxScope` 需要再扩一个「注册表事务」入口
> （见 §8 Open-1）。本模块没有修改 `CollectionWriter.kt`，因为它属于 txscope2 agent。

### 3.3 事务覆盖的文件

```
info/ElementInfo.dat
registry/Text.{mem,rtx,lst,ptr}          # 引用 7 字段 / 链接成员文本
registry/Reference.{mem,rtx,lst,ptr}
registry/Link.{mem,rtx,lst,ptr}
registry/Concept.{mem,rtx,lst,ptr}
registry/reference.dat
collection.ini                            # [Concepts] Current Concept
```

`concept.dat` **不在写入集合里**（语义未定，只读）。

---

## 4. `KnowledgeOrganizer` 逐方法语义

| 方法 | 实际行为 |
|---|---|
| `references(ofSlot)` | 元素 `+44` → Reference 成员判活 → 读 `reference.dat` 第 N 行 7 个 Text id（`memberText`）；无/墓碑返回空列表。EXTEST 本身无引用，返回空。 |
| `addReference(slot, ref)` | 元素已有活引用 → **按原版 Edit 语义原地更新并返回原号**；否则建 Reference 成员（canonical 文本 + 链 `[slot]`）+ 7 个 Text 成员 + `reference.dat` 第 N 行 + 元素 `+44`。Title 非空时同时改元素 `+2`（use=2、链 `[slot, slot]`）。返回 1 基引用号；参数非法返回 0。 |
| `updateReference(slot,index,ref)` | 校验 `+44 == index`；字段变化时追加新 Text 成员并改 `reference.dat` 的 int32；Title 变化时同步元素 `+2`，旧 Text 成员按引用次数减 use / 归零墓碑。不新增 Reference 成员、不新增 dat 行。 |
| `removeReference(slot,index)` | `+44 = 0`；`reference.dat` 该行清零（行保留）；Reference 成员墓碑化；Title Text 成员只掉 1 次引用（元素标题继续用）；其余字段掉到 0。 |
| `linksOf(slot)` | 元素 `+73` → Link 成员判活 → 链上除自己外的槽位；`label` = 成员文本。 |
| `addLink(from,to,label)` | 两边都无组 → 新建成员（文本 = from 标题，`+26 = from`），链 `[from]` 再前插 `to`；一边有组 → 另一边并入；两边不同组 → 并组到 from、被并成员墓碑化。`+73` 同步。 |
| `removeLink(from,to)` | 从成员链上摘掉 to 的一个节点、`to +73 = 0`；组空则成员墓碑化并清 `from +73`；删的是 owner 时 owner 挪到链上剩余第一个元素。 |
| `allConcepts()` | Concept 注册表活成员 → `ConceptItem(slot=+26, name=成员文本, memberCount=元素数)`，按槽位排序。 |
| `elementsOfConcept(conceptSlot)` | 并集：`+65 == conceptSlot` 的活元素 ∪ 该概念成员链上的元素；升序去重（兼容原版只写 `+69` 的旧数据）。 |
| `setConcept(slot,conceptSlot)` | `conceptSlot = 0` → 解除（`+0=0,+65=0,+69=0`、摘链、成员 use 归零则墓碑化）；否则找/建该概念元素对应的 Concept 成员，元素 `+0=4,+65=conceptSlot,+69=成员号`，维护新旧成员的链。概念元素自己还没有成员时自动建一个（名字 = 元素标题、owner = 概念元素槽位）。 |
| `defaultConcept()` | 读 `collection.ini [Concepts] Current Concept`（**注册表记录号**）→ 转成该成员 `+26` 的元素槽位返回；0 = 未设置/无效。 |
| `setDefaultConcept(conceptSlot)` | 找该槽位对应的活 Concept 成员，把**成员号**写回 `[Concepts] Current Concept`（只改这一个键，其余 ini 字节/换行/大小写原样保留）。 |
| 额外：`conceptOf(slot)` | `+65`，回退 `+69` 成员的 owner；给 ConceptPanel 显示当前概念。 |
| 额外：`conceptStats()` | `concept.dat` 65B 统计块只读解析（诊断/截图用）。 |

---

## 5. 界面

### 5.1 Browser（`ui/browser/`）

- 列：**槽位 / 类型 / 标题 / reps / 间隔 / 下次复习 / 优先级**；优先级 = `priority.sub` 里的位置（1 = 队首），队列外显示 `—`。
- 筛选（`BrowserFilter`）：全部 / Topic / Item / 已记 / 未记 / 到期；到期集合与状态栏/树共用 `controller.dueSlots`。
- 排序（`BrowserSort`）：槽位 / 标题 / reps / 间隔 / 下次复习 / 优先级，点同一项切换升降序。
- 顶栏搜索（标题或槽位号）；点击行 → `onOpenElement(slot)`（演示窗口里就是 `controller.selectSlot`）。
- 只用 `CollectionReader` 的数据（真实 `CollectionStore`），没有假数据分支；集合未打开时显示空态。

### 5.2 右栏 tab（`ui/concept/`）

`KnowledgeTabs(controller)` = `TabRow{ 引用 / 链接 / 概念 }` + 三个 `Panel`，**不是独立弹窗**：

- `ReferencePanel`：7 个字段 + 新建/保存/删除；显示 `ReferenceNo`；保存后 `controller.refreshCollection()` + 状态栏提示。
- `LinkPanel`：链接组列表（目标标题 + `#槽位` + 解除）、目标槽位/标签输入 + 建立链接；点行跳目标元素。
- `ConceptPanel`：当前概念 / ConceptNo / 默认概念 / `concept.dat` 条数；概念列表（当前/默认徽章 + 成员数）；设为元素概念 / 解除 / 设为默认概念。

> UI 没有改 `MainScreen` / `PropertiesPanel`（C 模块的文件所有权）。集成点已给出：
> 把 `KnowledgeTabs(controller, Modifier.width(320.dp))` 放进右栏（例如属性面板下方），
> `BrowserScreen(...)` 作为覆盖层/独立窗口。演示窗口见 `KnowledgeDemo.kt`。

### 5.3 截图（`C:\sm19probe\shots_kotlin\`）

- `f_browser_reference.png`：左 Browser（11/11）+ 右「引用」tab（7 字段真实读回；元素 #1 标题已变成引用标题）
- `f_link_tab.png`：右「链接」tab（`LinkNo(+73)=1`、链接组 2 个元素、链上 #2）
- `f_concept_tab.png`：右「概念」tab（当前概念 #1、ConceptNo 1、默认概念 #1、concept.dat 1 条只读、`Root: EXTEST` 当前/默认、Browser 里 #4 已变 Concept）

---

## 6. 测试

`KnowledgeTest.kt`（6 个 @Test，全部通过）：

| 用例 | 断言要点 |
|---|---|
| `readsReferencesFromExtestAndFromKnownOriginalProbes` | EXTEST 全部元素无引用；只读打开原版探针 `R3C_REF1` → slot7 恰好 1 条（标题含 `Title:`）、slot14 已删为空；`R10_REFADD` → slot2 标题 `Title:R10Ref` |
| `readsExistingElementLinksFromOriginalProbe` | 只读打开 `LINK4`：slot7 链到 slot8，两端 `+73` 相同 |
| `createsUpdatesAndDeletesAReference` | `+44`；7 字段重读；`reference.dat` 32B、+0=0、7 个 Text id 全非 0；Reference 成员 `use=1/lt=0/off=1`、ptr、链 `[slot]`；标题 Text `use=2`、链 `[slot,slot]`；改引用不新增成员/dat 行；删除后 `+44=0`、dat 行清零但行数不变、成员墓碑、元素标题保留 |
| `createsAnElementLinkAndWritesLinkRegistryAndPlus73` | 元素 `+73` 变化且其余 117 字节不动；`Link.mem` 30B use=2 lt=0 owner=from lstRelated=2；`Link.rtx` = 标题 + `00 + id + 01`；`Link.lst` 16B 链 `[to, from]`；`Link.ptr=[id]`；解除后 to `+73=0`、链回 `[from]` |
| `setsAndClearsElementConcept` | `+0=4`、`+65=1`、`+69=1`；Concept 成员 use=2 链 `[4,1]`、owner=1；`concept.dat` 字节不变；`defaultConcept=1`；解除后 `+0=0/+65=0/+69=0`、链回 `[1]` |
| `transactionRollsBackEverythingWhenBlockThrows` | 块内同时改 6 类文件后抛异常 → 全集合 SHA-256 映射与事务前**完全相同**、无 `.tmp/.bak`、内存 store 看不到被丢弃的写 |

全量输出（2026-12-03 19:4x，最终一次）：

```
  PASS  data.Real48Test                                   10
  PASS  data.ExtestReadTest                                9
  PASS  data.RegistryComponTest                            8
  PASS  data.TwoPhaseCommitTest                            5
  PASS  data.CollectionStoreWriteTest                     18
  PASS  data.TxScope2Test                                 16
  PASS  engine.SchedulerTest                              18
  PASS  engine.ExtractorTest                              14
  PASS  engine.ClozerTest                                 11
  PASS  engine.CommandsEngineTest                         16
  PASS  engine.WorkloadPriorityTest                       22
  PASS  engine.StatsTest                                  17
  PASS  engine.SessionTest                                15
  PASS  engine.KnowledgeTest                               6   ← 本模块
  PASS  engine.ImportTest                                 14
  PASS  reader.HtmlOffsetTest                              6
  PASS  reader.HtmlStyleTest                               4
  PASS  reader.HtmlTextStripTest                          12
  PASS  reader.OffsetBridgeTest                            5
  PASS  reader.PlainTextToHtmlTest                         3
  ===== TOTAL: 229 passed / 0 failed =====
```

`run-tests.ps1` 的 `$tests` 已**追加**一行 `com.supermemo.engine.KnowledgeTest`（未覆盖其他行）。

---

## 7. 与原版的差异 / Known Deviations

| # | 偏差 | 原因 / 风险 |
|---|---|---|
| 1 | `setConcept` 额外写 `+65 = conceptSlot`（原版 SetConceptNo 只写 `+69/+0`） | 任务书明确要求「元素 +65 conceptId」并且测试要求 `+65/+69 变`；ABC 集合实测普通元素 `+65=1`（= 概念元素槽位），语义自洽。原版字段本身合法，只是原版函数不碰。 |
| 2 | `setConcept` 在概念元素还没有 Concept 成员时自动创建 | 原版 UI 从已有成员里选；本 API 以「概念元素槽位」为参数，必须能反查/创建成员才能工作。 |
| 3 | `addReference` 对已有引用的元素按 Edit 语义更新 | 元素 `+44` 单值，原版就是「Edit 覆盖」；这样 UI 的“保存”不会产生可望不可及的孤儿引用。 |
| 4 | 引用的 canonical 文本由 7 个结构化字段拼成（`Title: … Author: …`） | 原版 memo 是自由文本；结构化 API 需要确定性的拼接。文本仍写进 `Reference.rtx`，原版可读。 |
| 5 | Title 为空时不改元素标题、`reference.dat +4=0` | 避免“新建引用把元素标题清空”；非空时完全复刻原版（标题 = 引用标题）。 |
| 6 | `removeLink` 删到 owner 时把 `+26` 挪到剩余链首 | 原版 Unlink 对 owner 的处理没有逐步字节证据；这是为了链/成员自洽的保守选择。 |
| 7 | `defaultConcept()` 返回**元素槽位**而不是 ini 里的成员号 | 面板需要槽位；写回时再换成员号。ini 语义（记录号）在报告与代码注释里写明。 |
| 8 | `elementsOfConcept` 用 `+65` ∪ 成员链 | 兼容原版只写 `+69` 的历史数据；比单纯链更符合「概念组」直觉。 |
| 9 | Browser 的“优先级”用 `priority.sub` 下标 | 原版 Browser 列头另有 Priority 字段（ordinal/优先级数值），本模块没有单独实现 Priority 列；表头已写“优先级”，语义在代码注释里。 |
| 10 | UI 未接进 `MainScreen` | `MainScreen/PropertiesPanel` 属于 C 模块；本模块提供 composable + 演示窗口，集成点见 §5.2。 |
| 11 | 建/改/删引用后元素标题变化（复刻原版怪癖） | 原版实测行为，已写进面板提示；不是 bug。 |

---

## 8. Open 清单（给 lead / 后续 agent）

1. **TxScope 注册表写入口（最重要）**：`TxScope/TxScope2` 没有 `registry/*`、`reference.dat`、`collection.ini`
   的写方法。本模块用 `TxFiles + TwoPhaseCommit` 做了同语义统一事务，但它是 `KnowledgeStore` 内的私有实现。
   建议在 `TxScope2`（或 `TxScope3`）补：
   ```kotlin
   fun registryMember(family: String, text: String, linkSlots: List<Int>,
                      linkType: Int, fileSlot: Int = 0, owner: Int = 0): Int
   fun tombstoneRegistryMember(family: String, member: Int)
   fun addRegistryChainNode(family: String, member: Int, slot: Int)
   fun removeRegistryChainNode(family: String, member: Int, slot: Int): Boolean
   fun putRawFile(relPath: String, bytes: ByteArray)   // reference.dat / collection.ini 这类
   ```
   之后 `KnowledgeStore` 可以直接接收 `CollectionWriter`，不再自带事务层。
2. **MainScreen 集成**：把 `KnowledgeTabs` 放进右栏（tab/折叠区），给 Browser 一个入口
   （菜单/快捷键，如 Ctrl+B）。`MainScreen.kt` 属于 C 模块，未改。
3. **Reference 的 span 标签（Alt+Q）**：`Select / Title / Author / …` 把正文选中片段标成
   `<SPAN class=Reference>` 是另一套机制（R3 §3.1），本轮只做注册表式引用，未实现。
4. **Concept 编辑器的其余配置**：`[Concept.<ConceptNo>] TopicTemplate/ItemTemplate/TaskTemplate/DefaultPriority`
   与概念图、Hook/Root 语义未实测，未实现；`concept.dat` 只读。
5. **Link contents（分支链接）**：并组核心已写好，但“把 Contents 分支链成一个组”的 UI 入口未做。
6. **`reference.dat +0` 标志位**：所有实测为 0；不猜其他值，写入恒 0。
7. **原版 Reference 的 Deprecate / Copy / Show / Citation**：未实现（无字节级证据）。
8. **构建并发坑**：多个 agent 同时构建时 `build/classes/kotlin/main` 会被对手构建清空
   （实测一次 compile 成功后几秒目录消失）。本模块用「core/data/engine 私有编译 + 私有 classpath」
   完成了独立验证；最终全量测试是在 build 稳定后跑的。建议后续串行 `run-tests.ps1`。
9. **截图未自动化**：`KnowledgeDemo` + `KnowledgeSeed` 是手工/脚本驱动；没做成 CI 截图。

---

## 9. 复现命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin

# 构建（中文路径下要 in-process；属性必须加引号）
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'

# 全量测试（不要同时开别的 gradle）
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# 截图数据：复制 EXTEST 并真写 reference/link/concept
java -cp "<core/data/engine classes>;<kernel>" com.supermemo.ui.browser.KnowledgeSeed

# 演示窗口（左 Browser，右三 tab）；SM_DEMO_TAB=0/1/2 选择初始 tab
$env:SM_COLLECTION="C:\sm19probe\KT_KNOWLEDGE_DEMO"
$env:SM_DEMO_TAB="0"
java -cp "<runtime classpath>" com.supermemo.ui.browser.KnowledgeDemo
```

（私有验证用的 `core/data/engine` 独立编译、`KnowledgeTest` 独立编译命令见本次会话日志；
Gradle 正常构建通过后即可直接用 `run-tests.ps1`。）

---

## 10. 证据 / 位置

| 文件 | 内容 |
|---|---|
| `C:\sm19probe\KT_KNOWLEDGE_DEMO` | 种子副本：slot1 有引用、slot1↔slot2 链接、slot4 挂概念 1、默认概念 1 |
| `C:\sm19probe\kt_runs\f_private\` | 私有 classpath / 种子/演示运行输出 / `runtime_cp.txt` |
| `C:\sm19probe\shots_kotlin\f_browser_reference.png` | Browser + 引用 tab |
| `C:\sm19probe\shots_kotlin\f_link_tab.png` | Browser + 链接 tab |
| `C:\sm19probe\shots_kotlin\f_concept_tab.png` | Browser + 概念 tab |
| `src/test/kotlin/com/supermemo/engine/KnowledgeTest.kt` | 6 个用例；每次用唯一临时副本 `C:\sm19probe\kt_runs\KT_KNOWLEDGE_<pid>_<seq>_<nano>` |

原版探针读取（只读，未写）：`C:\sm19probe\R3C_REF1`、`R10_REFADD`、`LINK4`。
`C:\supermemo\systems\` 全程未写。
