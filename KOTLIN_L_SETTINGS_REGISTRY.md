# Kotlin 迁移 · 阶段 3 · L 模块（应用设置 + 通用注册表管理器）交付报告

> 日期：2026-12-03 · agent `settings-registry`
> 工作目录：`F:\Projects\逆向\kotlin` · 契约：`core/Contracts3.kt` 的 `SettingsStore` / `RegistryAdmin`
> 数据基线：`C:\supermemo\systems\EXTEST`（**只读**；所有写操作都在唯一临时副本上）

---

## 一、交付状态

| 项 | 结果 |
|---|---|
| 新增源码 | 9 个文件 / 3274 行（engine 2 + ui/settings 2 + ui/registry 4 + 测试 1） |
| `gradle compileKotlin`（主工程） | **SUCCESS**（`--no-daemon --offline -Pkotlin.incremental=false -Dkotlin.compiler.execution.strategy=in-process`） |
| L 模块独立 side-build | `work/lcheck` compileKotlin + compileTestKotlin **SUCCESS** |
| L 模块单测 | **10 / 10 PASS**（`com.supermemo.engine.SettingsRegistryTest`） |
| `run-tests.ps1`（全量） | **280 passed / 0 failed**（含本模块 10 项；其余为并行模块新增） |
| 界面截图 | 5 张，`C:\sm19probe\shots_kotlin\{30,31,32,33,34}_*.png` |
| 写 `C:\supermemo\systems\` | **0 字节**（EXTEST 只读；测试/截图全部唯一名副本） |
| `gradle clean` / 删 `build/` | 未执行 |
| git commit | 未执行 |

### 文件清单（全部在任务书授权范围内）

```
src/main/kotlin/com/supermemo/engine/SettingsStore.kt        313 行  SettingsStore 实现 + ini 只读解析
src/main/kotlin/com/supermemo/engine/RegistryAdmin.kt        516 行  8 族通用注册表管理 + 事务 + verify
src/main/kotlin/com/supermemo/ui/settings/OptionsGroups.kt   330 行  19 个 AppSettings 字段 → 控件目录
src/main/kotlin/com/supermemo/ui/settings/OptionsDialog.kt   479 行  五组选项对话框（含 ini 读写按钮）
src/main/kotlin/com/supermemo/ui/registry/RegistryBrowser.kt 647 行  族切换 + 成员表格 + 新建/删除入口
src/main/kotlin/com/supermemo/ui/registry/MemberEditor.kt    194 行  成员文本编辑（rtx 变长重建）
src/main/kotlin/com/supermemo/ui/registry/RegistryVerify.kt  217 行  一致性检查结果（问题清单 + 行号）
src/main/kotlin/com/supermemo/ui/registry/RegistryDemoMain.kt 135 行 独立演示/截图入口（不参与主程序）
src/test/kotlin/com/supermemo/engine/SettingsRegistryTest.kt 443 行  10 个测试（9 个任务点 + owners）
```

授权范围外的唯一改动：`kotlin/run-tests.ps1` 数组末尾追加一行
`'com.supermemo.engine.SettingsRegistryTest'`（任务书明确允许）。
另外创建了私有 side-build `kotlin/work/lcheck/**`（`work/` 是临时目录；用于隔离并发编译和截图）。

---

## 二、`SettingsStore`：两层存储，职责分开

### 2.1 应用设置（`load()` / `save()`）

* 位置：`%APPDATA%\SuperMemoKotlin\settings.properties`（UTF-8 properties）。
  与 C 模块 `ui/AppController.kt` 的 `UiSettings` 同属「用户级、本机、与集合无关」的设置；
  只是字段更多，且必须落成可检查的文本文件（任务书指定 properties/json）。
* 写入：`settings.properties.tmp` → `Files.move(ATOMIC_MOVE/REPLACE_EXISTING)`；
  失败抛 `IllegalStateException`，UI 层 `runCatching` 后显示错误，**不假装保存成功**。
* 读取：文件缺失 / 损坏 / 单键非法 → 用 `AppSettings()` 默认值；数值做了安全夹取
  （FI 0..100、AF 1..20、字号 8..48、缩放 0.5..3.0……）。
* 测试：19 个字段完整往返相等（含中文 `uiFont=微软雅黑`、Double/Float 精确往返）。

### 2.2 `collection.ini` 桥（`writeToCollection` / `readFromCollection`）

**只碰 3 个语义已实测的键**，复用阶段 2 的 `CollectionIni`（Latin-1 字节保真：

只替换 `=` 后面的值，键名大小写 / 行序 / 注释 / 换行全部不动）：

| `AppSettings` 字段 | `collection.ini` 键 | 证据 |
|---|---|---|
| `defaultForgettingIndex` | `[Learning] Forgetting index` | `uOptions.pas` `OPT_MAP`: `Ctrl FI → okInt` |
| `autoPostponeEnabled` | `[Learning] Auto-postpone` | `smpriority.pas`: `ReadInteger(...,'Auto-postpone',0) <> 0` 当开关 |
| `autoSortQueue` | `[Learning] Auto-sort` | `smpriority.pas` 注释：`Auto-sort=1` 是平行开关 |

**故意不写**的键（语义没把握 / 参数不在 `collection.ini`）：

* `newItemAF` / `topicAFAnchor` —— 学习算法常量，原版 ini 无对应键；
* Auto-postpone 的 `delay% / min / max` —— 原版参数在 **`postpone.ini`**
  （`smautopostpone.AutoPostponeParamsFromIni`），不在 `collection.ini`；
* `theme / uiFont / language / 阅读器参数 / 备份参数 / verifyOnOpen` —— 本应用自己的设置，
  原版 ini 里没有一一对应的稳定键（`[Defaults] Theme` 的取值体系也不同，不硬套）。

**缺键策略（重要）**：`writeToCollection` **只更新已经存在的键**；缺键不 append。

* 理由 1：任务书要求「只改值，不要重排文件」+ 单测要求「其它字节完全不变」；
* 理由 2：EXTEST 实际没有 `Forgetting index`，若 append 会改变文件长度/布局；
* 理由 3：数值仍保存在应用设置里，不会丢；原版 `TIniFile` 会补键，但那是它的行为，
  本实现选择更保守的「宁可少写」。

`readFromCollection` 对 3 个键逐个读，读不到用默认值；文件不存在返回 `null`。
`DefaultSettingsStore.readSection(root, "Learning")` 提供只读键值快照（诊断/测试用）。

### 2.3 EXTEST 实测

```
[Learning] Outstanding day=10
[Learning] Auto-sort=1
[Learning] Auto-postpone=0
（没有 Forgetting index）
```

因此 `readFromCollection(EXTEST)` = `autoSortQueue=true`、`autoPostponeEnabled=false`、
`defaultForgettingIndex=10`（默认值）。写入后逐字节比对只变化
`Auto-sort=1→0` 和 `Auto-postpone=0→1` 两个字符（`changed.size == 2`）。

---

## 三、`RegistryAdmin`：8 族通用注册表管理

### 3.1 读

* `members(family)`：按 `.ptr` 顺序返回（= 按成员文本排序键），`.ptr` 里没有的墓碑成员排在最后；
  每条都带 `useCount / linkType / rtxOffset / rtxLength / fileSlot / ownerElement / text / isLive`。
* `member(family, id)`：按 `.mem` 一基行号直接定位。
* 文本来自 `.rtx` 真实记录（`<text> 00 <i32 memberId> 01`），**不是成员号**；
  显示时过滤原版富文本控制字符 `0x02`（与 `RegistryBuffers.memberText` 一致）。

### 3.2 判活（两套规则，按族选）

| 族 | 判活 | 依据 |
|---|---|---|
| Text / Image / Sound / Video / Template | `linkType != 0` | `RegIsLive`（旧口径） |
| **Link / Reference / Concept** | **`rtxOffset != 0`** | `RegIsLiveMember(useRtxOffset=true)`；这三族活记录 `linkType` 恒为 0 |

EXTEST 实测：Text 16/16 活、Template 17/17 活、Concept 1/1 活（`linkType=0, off=1`）；
Link / Reference 文件为 0 字节。测试里还新建了 Link / Reference 成员，确认
`linkType=0` 但 `isLive=true`（若误用 `linkType<>0` 会当成死记录）。

### 3.3 写（全部走 `TxFiles` + `TwoPhaseCommit`）

* `addMember(family, text, ownerElement)`：
  * 追加 30B `.mem` 记录、追加 `.rtx` 记录（`text + 00 + i32 id + 01`）、
    按排序键插入 `.ptr`、`ownerElement>0` 时追加一个 `.lst` 节点（useCount=1，
    否则 useCount=0 / lstRelated=0，与 `RegAddTextMember` 一致）；
  * 新 linkType 按族固定：Text/Template=3、媒体=2、Link/Reference/Concept=0；
  * +22 fileSlot：Template=-1（无组件组），其余族=0；+26=ownerElement。
* `updateMemberText`：rtx 变长/变短后，**所有排在后面的成员 `+10 rtxOffset` 平移 delta**；
  `.ptr` 摘掉旧条目后按新文本重新插入。墓碑（offset=0）拒绝修改，返回 false。
* `deleteMember`：墓碑化，**不物理删除**——rtx 段整段填 `0x02`、`+14 rtxLength` 故意保留、
  mem 的 useCount/linkType/rtxOffset/lstRelated/fileSlot/unknown 清零、`.ptr` 摘除成员号。
  Template 走 `scrubNameOnly`（保留记录尾部 6 字节，顺序解析才走得下去）。
* 每个公开写方法 = 一个独立事务；失败返回 `0/false` 不抛给 UI。
* `transaction { }` 公开给测试/集成方：块内可连续 `add/updateText/remove`，抛异常整体丢弃。

### 3.4 `owners(family, id)`

三条来源取并集（只返回仍在使用的元素槽位）：

1. `ElementInfo` 直接字段：Text `+2`、Template `+61`、Reference `+44`、Concept `+69`、Link `+73`；
2. `compon.dat` 组件的 `registryId`：Text 族正文组件（HTML/Text/RTF/Spell）、
   Image/Sound/Video 族对应类型的组件；
3. 注册表自己的 `.lst` 链（`useCount` 对应的槽位）。

测试对 EXTEST 验证：`owners(Text,1)` 含 slot1（根标题）、`owners(Text,4)` 含 slot2、
`owners(Concept,1)` 含 slot1；新建 Link 成员（owner=2）后 `owners(Link,id)` 含 slot2。

### 3.5 `verify()`

8 个族全查，返回带定位的问题清单：

* `.mem / .lst / .ptr` 长度是否按 30/8/4 字节对齐；
* `rtxOffset` / `rtxLength` 是否越界；rtx 记录尾部 `<NUL><i32 memberId><0x01>` 是否正确；
* `.ptr` 成员号是否有效、有无重复、是否指向活成员、相邻排序键是否非降；
* `.lst` 链是否越界 / 成环 / 链长等于 useCount。

**孤儿 `.lst` 节点不报错**：原版改文本会追加新记录、旧节点留在文件里
（EXTEST `Text.lst` 48 个节点里只有 24 个可达），这是原版行为，不是损坏。
EXTEST 全部 8 族 `verify()` 返回空列表；测试反证：把 `.ptr` 前两项交换后能报出
`Text.ptr: order violation ...`。

---

## 四、界面

### 4.1 `ui/settings/OptionsDialog.kt` + `OptionsGroups.kt`

* 五组：学习 / 队列 / 阅读 / 界面 / 数据；左侧分组导航，右侧滚动字段列表；
* `OptionsCatalog` 覆盖 `AppSettings` 全部 **19** 个字段（任务书写 14，实际 19；一个不漏）；
* 状态分三档：
  * **已接线（LIVE，6 项）**：FI / Auto-postpone / Auto-sort（写 collection.ini）+
    theme / uiFont / uiFontScale（宿主映射到 `UiSettings` 后立即生效）；
  * **未接线（NOT_WIRED，灰显）**：阅读器 3 项、语言、备份 2 项、verifyOnOpen、
    Auto-postpone 3 个参数（原版在 postpone.ini，本应用还没有读取方）；
  * **未确定（UNSURE，灰显）**：newItemAF / topicAFAnchor / learnTopicAndItemMixed。
* 灰显项 hover 有 tooltip 说明「缺哪一段接线 / 哪个映射没确定」，**没有点了没效果的假开关**；
  灰显项的摘要文字截断到 54 字，完整原因在 tooltip。
* 底部按钮：恢复默认 / 从集合读取 / 写入 collection.ini / 保存 / 取消；
  顶栏显示设置文件路径 + 可写回的键数（3 个，只改已存在的）。
* 宿主回调 `onApplied(AppSettings)`：集成到主程序时在这里把
  `theme → ThemeMode`、`uiFont/uiFontScale → UiSettings` 立刻应用（本次不越权改 C 模块）。

### 4.2 `ui/registry/RegistryBrowser.kt` + `MemberEditor.kt` + `RegistryVerify.kt`

* 8 族切换（有数据的族带绿点）；表格列：`id / use / 活 / owner / 文本(.rtx) / 操作`；
* **文本列显示 rtx 真实文本**（换行显示为 `↵`，hover 看全文），不是只显示 id；
* 顺序 = `.ptr` 顺序，和文件一致；墓碑可以「显示墓碑」开关控制；
* 行内「编辑」→ `MemberEditor`（显示 7 个字段元数据 + 多行文本编辑，
  保存走 `updateMemberText`，提示会重建后续偏移并重排 ptr）；
* 行内「删除」→ 确认后墓碑化（明确写清「不物理删除、不可原地恢复」）；
* 「新建成员」：Text / Link / Reference / Concept 可用；Image/Sound/Video/Template
  灰显并 tooltip 说明「新成员需要内容文件/组件组，本面板没有内容参数，不能登记指向空文件的活成员」；
* 「一致性检查」→ `RegistryVerify`：每族 `活/总` 统计 + 问题清单（`#1 ...`，
  点击复制到剪贴板），无问题显示绿色「8 个族一致」。

### 4.3 截图

| 文件 | 内容 |
|---|---|
| `C:\sm19probe\shots_kotlin\30_options_learning.png` | 选项 · 学习组（FI/Auto-postpone 已接线、灰显项 tooltip 状态） |
| `C:\sm19probe\shots_kotlin\31_options_interface.png` | 选项 · 界面组（主题/字体/缩放已接线，语言未接线） |
| `C:\sm19probe\shots_kotlin\32_registry_text.png` | 注册表 · Text 族 16 条，`.ptr` 顺序 + 真实文本 |
| `C:\sm19probe\shots_kotlin\33_registry_verify.png` | 一致性检查 · EXTEST 8 族全部一致 |
| `C:\sm19probe\shots_kotlin\34_registry_member_editor.png` | 成员编辑器 · Text #4（元数据 + 多行文本 + 重建偏移提示） |

截图入口：`com.supermemo.ui.registry.RegistryDemoMain`（独立窗口，不参与主程序），
脚本 `work/lcheck/shot.ps1`；全部在 `C:\sm19probe\kt_runs\KT_L_DEMO_*` 副本上运行。

---

## 五、测试（`SettingsRegistryTest.kt`，10 项）

| # | 测试 | 断言要点 |
|---|---|---|
| 1 | `settingsRoundTripThroughApplicationProperties` | 默认路径在 `%APPDATA%\SuperMemoKotlin`；19 个字段 save→load 全等；无 `.tmp` 残留 |
| 2 | `writeToCollectionChangesOnlyTheMappedValues` | 只改 `Auto-sort` / `Auto-postpone` 两个字符；缺键不 append；`changed.size==2`；严格字符串替换后逐字节相等；已有 FI 键时才改 FI |
| 3 | `readFromCollectionReadsKnownExtestKeys` | `[Learning]` 的 `Outstanding day=10` / `Auto-sort=1` / `Auto-postpone=0`；读出的 `AppSettings` 三个字段正确；无 ini → null |
| 4 | `textRegistryMembersFollowPtrOrder` | Text 16 条，`members` 顺序 == `.ptr`；全部活；`EXTEST/second/supermemo` 文本正确 |
| 5 | `linkReferenceConceptLivenessUsesRtxOffset` | Concept `linkType=0/off>0` 判活；新建 Link/Reference 成员 `linkType=0` 但活；用错误规则会判死 |
| 6 | `addTextMemberAppendsRtxAndReSortsPtr` | 新 id=17；mem/rtx 尺寸；ptr +1 且有序；重读一致；改已有成员文本后其他文本不变、verify 干净 |
| 7 | `deleteMemberWritesTombstoneWithoutTouchingOthers` | rtx 段全 `0x02`；mem 其他 30B 块不变；rtx 其他字节不变；ptr 摘除；其他成员不变；再次删除返回 false |
| 8 | `verifyIsCleanOnExtestAndDetectsBrokenPtrOrder` | EXTEST verify 空；反证三种损坏：交换 ptr 前两项→排序违约、rtxOffset=999999→越界、lst 节点自环→cycle |
| 9 | `transactionRollbackLeavesCollectionBytesUntouched` | 块内 add/update/remove 后抛异常 → 集合全部文件 SHA-256 不变；无 `.tmp/.bak` |
| 10 | `ownersScanElementFieldsAndComponentRegistryIds` | Text #1→slot1、Text #4→slot2、Concept #1→slot1 |

side-build 运行结果：

```
JUnit version 4.13.2
..........
Time: 8.015
OK (10 tests)
```

---

## 六、EXTEST 实测数据（只读）

```
registry 文件               大小        记录数 / 说明
Text.mem                    480 B       16 × 30B
Text.rtx                   3263 B       16 条记录
Text.lst                    384 B       48 节点（链上可达 24，24 个孤儿）
Text.ptr                     64 B       16 个成员号
Template.mem                510 B       17 × 30B（全部 linkType=3 活）
Template.rtx                246 B       17 条
Concept.mem                  30 B       1 条（linkType=0, off=1, +26=1）
Link/Reference/Image/...      0 B       空族
ElementInfo.dat            1534 B       13 行（11 活 + 2 空槽）
```

Text `.ptr` 实测顺序：
`[9, 16, 13, 2, 6, 10, 15, 12, 7, 11, 4, 3, 1, 5, 8, 14]`（测试逐项比对）。

---

## 七、已知差异 / 限制 / Open 清单

1. **`writeToCollection` 不创建缺失键**（原版 `TIniFile` 会补键）。
   选择更保守的「只改已存在的值」；数值仍在应用设置里。若集成方需要补键，
   应另开一个明确批准的方法，不要静默改变 ini 布局。
2. **媒体/模板族的 `addMember` 只是登记成员文本**：没有文件复制 / 组件组复制。
   UI 已禁用在媒体/模板族「新建成员」，避免产生指向空文件的活成员；
   API 仍按原版 `RegAddTextMember` 的字节语义允许调用，文档写清了这一点。
3. **`owners()` 的 Text 族正文识别依赖 compon.dat 的 `registryId`**；
   元素 `+2` 标题、`.lst` 链都覆盖，但组件格式若未来有未知类型，
   可能有漏判（不会误删/误写）。
4. **`verify()` 不检查「活成员是否都在 .ptr 里」**：原版允许 ptr 不完整的历史数据，
   报这个会产生误报；只检查 ptr 中已有的条目。
5. **`updateMemberText` 不是原子写 rtx 的「原地缩短」**：实现是整体重建 rtx 缓冲区再提交，
   语义等价、字节结果正确；对超大注册表会有一次全量拷贝（可接受）。
6. **界面尚未接入主窗口**：`MainScreen.kt` / `ui/SettingsDialog.kt` 属于 C 模块，
   本模块不越权修改；`OptionsDialog` / `RegistryBrowser` 通过独立 demo 入口截图验收，
   宿主可按 `OptionsCatalog` + `onApplied` 回调接线。

---

## 八、构建与验证命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin

# 主工程
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& $g compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# L 模块私有 side-build（隔离并发编译）
& $g -p work/lcheck compileKotlin compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
powershell -NoProfile -ExecutionPolicy Bypass -File work/lcheck/run.ps1
& $g -p work/lcheck writeRuntimeCp --no-daemon --offline

# 截图
powershell -NoProfile -ExecutionPolicy Bypass -File work/lcheck/shot.ps1 -Mode options -Arg LEARNING  -Out C:\sm19probe\shots_kotlin\30_options_learning.png
powershell -NoProfile -ExecutionPolicy Bypass -File work/lcheck/shot.ps1 -Mode options -Arg INTERFACE -Out C:\sm19probe\shots_kotlin\31_options_interface.png
powershell -NoProfile -ExecutionPolicy Bypass -File work/lcheck/shot.ps1 -Mode registry -Arg TEXT     -Out C:\sm19probe\shots_kotlin\32_registry_text.png
powershell -NoProfile -ExecutionPolicy Bypass -File work/lcheck/shot.ps1 -Mode verify                     -Out C:\sm19probe\shots_kotlin\33_registry_verify.png
```

---

## 九、最终落地状态

### 9.1 主工程（2026-12-03 收尾，等并行 agent 的编译波次结束后执行）

```
gradle compileKotlin      BUILD SUCCESSFUL in 2m 43s
gradle compileTestKotlin  BUILD SUCCESSFUL（同一命令）
run-tests.ps1             ===== TOTAL: 280 passed / 0 failed =====
```

全量明细（`PASS` 类名 + 用例数）：

```
data.Real48Test                       10
data.ExtestReadTest                    9
data.RegistryComponTest                8
data.TwoPhaseCommitTest                5
data.CollectionStoreWriteTest         18
data.TxScope2Test                     17
engine.SchedulerTest                  18
engine.ExtractorTest                  14
engine.ClozerTest                     11
engine.CommandsEngineTest             16
engine.WorkloadPriorityTest           22
engine.StatsTest                      17
engine.SessionTest                    15
engine.KnowledgeTest                   6
engine.ImportTest                     14
reader.HtmlOffsetTest                  6
reader.HtmlStyleTest                   4
reader.HtmlTextStripTest              12
reader.OffsetBridgeTest                5
reader.PlainTextToHtmlTest             3
engine.PriorityQueueTest              11   ← 并行模块 K
engine.SettingsRegistryTest           10   ← 本模块 L
engine.WebPlanTest                    11   ← 并行模块 M
engine.EditorTest                     18   ← 并行模块 J
                    ===== TOTAL: 280 / 0 =====
```

* 基线 230 项全部保留；新增 50 项 = K 11 + L 10 + M 11 + J 18。
* 本模块 10/10 在**主工程 classpath** 下也通过（`engine.SettingsRegistryTest`）。
* `gradle clean` / 删 `build/` 未执行；`C:\supermemo\systems\` 未写入（测试/截图全是副本）。
* 截图 5 张（见 §4.3），全部来自 `C:\sm19probe\kt_runs\KT_L_DEMO_*` 唯一副本。

### 9.2 并发构建事故与处理（记录给集成方）

第一次跑全量时（20:02 左右）另一个 agent 正在 `compileKotlin`，Gradle 清空/重写
`build/classes` 导致所有 engine/reader 测试报 `NoClassDefFoundError`（连旧模块一起失败）。
这不是代码问题：等并行编译结束后按同样命令重跑即 **280/0**。
为避免再次互相踩踏，L 模块的迭代和截图全部使用私有 side-build `work/lcheck`，
只在收尾时使用一次主工程 `build/`。

