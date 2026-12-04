# SuperMemo Kotlin 迁移 —— 数据安全与回归测试报告

- 仓库：`F:\Projects\逆向`，分支 `feature/kotlin-desktop`
- 起点稳定点：`1c70f61`；测试期间 HEAD 先后推进到 `91c633a`、`25421da`（队友的阅读器/导入器提交）
- 最终验证版本：HEAD `25421da` + 工作区（含本次测试与已提交的导入器修复）
- Kotlin 工程：`F:\Projects\逆向\kotlin`
- 报告日期：2026-12-04
- 测试运行器：`kotlin/run-tests.ps1`（JUnitCore 驱动）
- 母本：`C:\supermemo\systems\EXTEST`（**只读**）

---

## 0. 结论摘要

1. **本次新增 19 项数据安全测试，全部通过。**
   - 基线 498 项 + 新增 19 项 = **517 项全绿**（见 §1）。
   - 同一时刻 `run-tests.ps1` 里还被其他 agent 追加了 `corpus.*` 3 个类 19 项，因此当前完整 runner 实跑为 **536 通过 / 0 失败**；本报告的负责范围是基线 498 + safety 19 = 517。
2. **母本最终校验通过**：
   `info/ElementInfo.dat` 的 SHA-256 =
   `ECEC7FAC6849A9FFB621E7ED5152EC590FA5E0394EB4FE5A6A566CF4160C413E`
   （前缀 `ECEC7FAC6849A9FF` 与验收值一致；所有新增测试只读母本）。
3. **E2E-1 + E2E-2 同副本连跑会污染数据，已复现**：
   E2E-2 在干净副本上 47 通过，在跑过 E2E-1 的副本上只有 46 通过——少的正是
   `Topic 没有独立答案面 [slot=2]`（E2E-1 把 slot 2 的 Topic 推进到今天之后，不再到期）。
   要求已按要求写成「每次独立全新副本 + 独立 workDir」的调用方式（§3）。
4. **发现 5 个真实的、可复现的数据/完整性/工程风险**（§4），其中 1 个已在本轮修复并锁定：
   - **[已修复]** 最小 HTML 导入路径对 GB18030 页面解码错误（`original.*` 始终安全；修复前 `pages/` 中文变 `U+FFFD`，`25421da` 已修，新增回归测试）；
   - **[仍存在]** `manifest.json` 不存每个资源的 SHA-256，`verify()` 只比大小，**同长度改字节检测不到**；
   - **[仍存在]** `writeManifest` 用「先删目标再 rename」，进程中断时可能留下无 manifest 的原文目录；
   - **[仍存在]** E2E 同副本污染（流程风险）；
   - **[仍存在-工程]** `.gitignore` 把 `ui/registry/` 源码忽略；另有并发 Gradle 构建互相清空 `build/classes` 的测试基础设施风险。

---

## 1. 测试清单与结果

### 1.1 新增测试类（`kotlin/src/test/kotlin/com/supermemo/safety/`）

| # | 测试类 | 项数 | 覆盖的验收点 |
|---|---|---:|---|
| 1 | `MasterReadOnlyTest` | 2 | 母本指纹不变；`freshCopy()` 唯一、在 `%TEMP%`、复制/写副本都不碰母本 |
| 2 | `DocumentImmutabilityTest` | 2 | HTML / EPUB 导入后 `sources/<id>/original.*` 与源文件 SHA-256 逐字节相同 |
| 3 | `PersistenceTest` | 3 | 阅读点（槽位 + 码点）重开一致；高亮写入/删除重开一致（emoji 码点口径）；Extract 子元素标题/正文/父引用/队列持久化 |
| 4 | `SourceIntegrityTest` | 2 | assets 文件数/大小/哈希与 manifest 对账；`verify()` 能发现大小变化 |
| 5 | `BackupRestoreTest` | 2 | 备份→改数据→恢复后集合哈希完全回到备份时；原文库 `original.*`/assets 也一并恢复 |
| 6 | `CrashRecoveryTest` | 2 | 事务中途抛异常后所有文件字节不变、无新 `.tmp/.bak`；孤儿 `.tmp/.bak` 不会被当正式数据 |
| 7 | `EncodingTest` | 4 | UTF-8 / UTF-16LE BOM / GB18030 文本导入后标题、正文、`elements/*.HTM` 均为正确 UTF-8；GB18030 无 meta 的 HTML 最小导入 `original.*` 不变、页面中文完整 |
| 8 | `StressTest` | 1 | 连续 100 次章节页/元素正文切换：不崩、不写盘、GC 后堆增长 < 256 MB |
| 9 | `PathRobustnessTest` | 1 | 集合目录、源文件、备份目录都含中文 + 空格 + `（）` 时读写/导入/备份正常 |
|  | **合计** | **19** | |

公共支撑：`SafetyTestSupport.kt`
- `freshCopy()`：`Files.createTempDirectory("sm-safety-")` + 随机后缀复制母本；每次复制前后校验母本指纹；
- `masterHash()` / `hashes(dir)` / `collectionHashes(root)` / `leftovers(root)`；
- `@AfterTest` 调 `cleanupAll()` 删除本次 JVM 建的所有临时目录。

### 1.2 运行结果

完整 runner（仓库内，HEAD `25421da`，当前 536 项版本）：

```
PASS data.Real48Test 10            ...（基线 498 项全部 PASS）
PASS safety.MasterReadOnlyTest                         2
PASS safety.DocumentImmutabilityTest                   2
PASS safety.PersistenceTest                            3
PASS safety.SourceIntegrityTest                        2
PASS safety.BackupRestoreTest                          2
PASS safety.CrashRecoveryTest                          2
PASS safety.EncodingTest                               4
PASS safety.StressTest                                 1
PASS safety.PathRobustnessTest                         1
PASS corpus.CorpusFidelityTest                        15   ← 另一位 agent 的测试
PASS corpus.HtmlCorpusFidelityTest                     2   ← 另一位 agent 的测试
PASS corpus.ImporterGapRegressionTest                  2   ← 另一位 agent 的测试

===== TOTAL: 536 passed / 0 failed =====
```

基线 + 本次新增的 517 项结果：**517 passed / 0 failed**（当前源码、独立 517 项 runner 实跑）。

最终母本校验：

```powershell
(Get-FileHash 'C:\supermemo\systems\EXTEST\info\ElementInfo.dat' -Algorithm SHA256).Hash
# ECEC7FAC6849A9FFB621E7ED5152EC590FA5E0394EB4FE5A6A566CF4160C413E
```

### 1.3 构建/测试命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

> 构建期间遇到并发构建互删 `build/classes` 的问题（见 §4.6）。最终在 HEAD `25421da`
> 的独立快照上完成 `compileKotlin compileTestKotlin`（BUILD SUCCESSFUL）并跑出 517/0；
> 仓库内 `run-tests.ps1` 随后用同一份编译产物实跑 **536/0**（含 corpus 19 项），
> 其中 safety 19 项全部通过。

---

## 2. 数据安全结论

### 2.1 已被测试证明（有断言、可复现）

| 保证 | 证据 |
|---|---|
| 母本 `ElementInfo.dat` 未被任何测试写入 | 每个 `freshCopy()` 前后校验；`MasterReadOnlyTest` 断言前缀；全套跑完 `Get-FileHash` 仍为 `ECEC7FAC...` |
| 原文 `original.*` 是逐字节副本，导入/重开不改写 | `DocumentImmutabilityTest` 对 HTML/EPUB 源文件与落盘副本做 SHA-256 相等断言；`SourceLibraryImpl.verify()` 为空 |
| 阅读点持久化 | `putReadPoint` → 关闭 → 重开 → `ReadPointCodec.readFromDisk` 的 start/length/component/scrollTop 全部一致；`compon.dat` 长度不变 |
| 高亮持久化/删除 | `putHighlight` 按 Unicode 码点包住 emoji；重开 `body` 与 `elements/<slot>.HTM` 一致；`FormatCommand.REMOVE_SPAN` + `putBody` 后重开无残留 |
| 摘录持久化 | 子元素标题/正文/类型/父链（contents）/priority.sub/父正文 extract 标记，重开两次一致 |
| 资源清单一致 | assets 文件条数、每文件大小、整体哈希与 `manifest.json` 对账；重开 + `verify()` 后哈希不变 |
| 备份与恢复 | 备份目录与备份时集合数据哈希一致；导入改动后 `restore` 回到备份时哈希；`sources/` 原文与资源一并恢复；恢复后 11 个活元素、`verify()` 为空 |
| 事务异常回滚 | 同一事务里写正文/阅读点/队列/Outstanding/新元素后抛异常：全集合逐文件哈希不变、无新 `.tmp/.bak`、重开仍 11 个活元素、旧阅读点仍在 |
| 孤儿临时文件 | 手工放入 `ElementInfo.dat.tmp` / `compon.dat.bak` 后：正式文件哈希不变、正常加载、`verify()` 无误报 |
| 100 次章节切换 | 100 次页面/正文/树读取无异常；读取前后集合哈希不变；无 `.tmp/.bak`；GC 后堆增长远小于 256 MB |
| 中文/空格/全角括号路径 | 集合目录 `中文 集合（数据安全）-<uuid>`、源文件名、备份目录全部正常读写/导入/备份 |
| UTF-8 / UTF-16 BOM / GB18030 | 文本导入：`ImportText.decode` 与重开标题/正文正确，`elements/*.HTM` 合法 UTF-8；HTML 最小导入：GB18030 源文件 `original.*` 逐字节不变，页面按原编码写回后按正确编码解码中文完整、无 `U+FFFD` |

### 2.2 只是设计保证 / 未做真实崩溃注入

- **两阶段提交的 rename 阶段**：`TwoPhaseCommitTest` 已有写入/rename 失败注入的单测；本次只覆盖「事务块内抛异常」，**没有真正 kill 进程**去验证 rename 瞬间中断。设计上阶段 1 全部 `.tmp`、阶段 2 `.bak` 回滚，但严格的断电/kill -9 行为未做端到端验证。
- **备份的目录级原子替换**：`backup()` 先复制到 `.<dest>.tmp` 再整体改名、`restore()` 先做 `<coll>_before-restore` 快照，设计上安全；本次验证了正常路径，未注入目录改名中途失败。
- **高亮的字节级原版一致性**：原版把高亮存在组件 format 结构里；Kotlin 版是 `<SPAN class=highlight>` HTML 降级实现（已知偏差）。本次证明的是「功能持久化」，不是「与原版字节相同」。
- **manifest 写入的原子性**：见 §4.3，是真实缺口，不是保证。

### 2.3 总结

- **可以下的结论**：在「进程正常退出、异常只发生在事务块内」的前提下，集合核心数据（ElementInfo / contents / compon / registry / priority / elements）和原文库 `original.*` 的写入/回滚/备份恢复是可信的；母本没有被任何测试污染；GB18030 页面导入的乱码问题已修复并回归锁定。
- **不能下的结论**：进程在 rename/删文件之间被强杀时不会留下半成品（manifest 有明确窗口）；assets 被同长度篡改时 `verify()` 发现不了。

---

## 3. E2E 隔离：为什么连跑会污染 + 建议调用方式

### 3.1 复现证据（本次实测）

用两份**独立**的母本副本：

```
E2E-1 跑 copy A：                    30 通过 / 0 失败
E2E-2 跑同一个 copy A（已污染）：    46 通过 / 0 失败
E2E-2 跑全新 copy B：                47 通过 / 0 失败
```

差异只有一项：

```
polluted:  PASS 有到期元素 [due=9]    ... PASS Topic 没有独立答案面 × 6
fresh   :  PASS 有到期元素 [due=10]   ... PASS Topic 没有独立答案面 × 7（多 slot=2）
```

原因：E2E-1 对「第一个有正文的元素」（EXTEST slot 2）执行了 `nextRepetition`，把该 Topic 的
`lastRep` 推进到今天、间隔变为 nominal interval，于是 E2E-2 开始时 slot 2 **不再到期**；
E2E-1 的 Extract 还新建了一个子元素，改变活元素数/历史行。E2E-2 的断言数依赖「到期 Topic 数」
（每个 Topic 卡一条 `Topic 没有独立答案面` 检查），所以不是报错，而是**少执行一项覆盖**（47→46）。
这正是任务书描述的问题。

### 3.2 建议调用方式（每次全新副本 + 独立 workDir）

```powershell
$master = 'C:\supermemo\systems\EXTEST'
$runRoot = Join-Path $env:TEMP ("sm-e2e-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $runRoot | Out-Null

function New-FreshCopy([string]$name) {
    $dst = Join-Path $runRoot $name
    & robocopy $master $dst /E /NFL /NDL /NJH /NJS | Out-Null
    if (Test-Path "$master.Kno") { Copy-Item "$master.Kno" (Join-Path $runRoot "$name.Kno") }
    return $dst
}

$c1 = New-FreshCopy 'e2e1'
$c2 = New-FreshCopy 'e2e2'

# 类路径：build\classes\kotlin\main + kotlin-stdlib（可复用 run-tests.ps1 的拼法）
$cp = @('build\classes\kotlin\main', '<kotlin-stdlib-2.0.0.jar>') -join ';'

& "$env:JAVA_HOME\bin\java.exe" -cp $cp com.supermemo.tools.E2eVerify  $c1
& "$env:JAVA_HOME\bin\java.exe" -cp $cp com.supermemo.tools.E2eVerify2 $c2 (Join-Path $runRoot 'work2')

Remove-Item -Recurse -Force $runRoot   # 清理；失败时也建议保留一周用于复盘
```

要点：
1. **E2E-1 和 E2E-2 必须各用一份新副本**，不能把 `$c1` 传给 E2E-2；
2. E2E-2 的 `workDir` 也必须独立（不要复用 E2E-1 的工作目录，也不要放进集合目录）；
3. 不要对 `C:\supermemo\systems\EXTEST` 本体执行任何 E2E；
4. 如果要做「回归对比」，每次运行都重新 `robocopy`，不要复用上一轮目录；
5. 同一台机器上多个 agent 并行时，副本名加 GUID，避免互撞。

---

## 4. 发现的真实问题

### 4.1 [已修复] 最小 HTML 导入路径曾把 GB18030 页面解码坏（original 始终安全）

- 发现时现象（`1c70f61` 基线源码，实测）：GB18030 编码、无 `<meta charset>` 的 HTML 用
  `SourceLibraryImpl.importSource(file, SourceKind.HTML)` 导入：
  - `sources/src1/original.html` 与源文件**逐字节相同**（安全）；
  - `sources/src1/pages/ch1.html` 的中文全部变成 `U+FFFD`（`?????`），阅读器看到的是乱码。
- 发现时证据：`original-bytes-equal=true`，`page-has-replacement=true`。
- 原因：`SourceLibraryImpl` 内部的 `TextCodec.detectCharset()` 只处理 BOM / XML 声明，
  否则直接按 UTF-8 解；没有 `TextDecode` 的「严格 UTF-8 失败 → GB18030」兜底。
  高保真路径 `HtmlImporter` 用的是 `TextDecode`，所以不受影响；
  受影响的是 `importSource` 的「最小 HTML 落地」路径。
- **修复状态**：`25421da`（「导入器两项高危缺陷修复 + 回归锁定」）已在
  `TextCodec.detectCharset` 末尾加「严格 UTF-8 → GB18030」兜底。
  复测（同一探针）：`original-bytes-equal=true`；
  页面按原编码（GB18030）写回，`page-gb-has-chinese=true`（标题与正文中文完整），
  按 UTF-8 强行读当然会出现替换符——这是「按原编码写回」的预期，不是数据损坏。
- 回归测试：本次在 `EncodingTest` 增加
  `gb18030HtmlImportKeepsOriginalAndReadablePage`（断言 `original.*` 不变、
  按正确编码页面中文完整、`verify()` 为空），已随 `25421da` 提交。

### 4.2 [完整性] manifest 没有每资源 SHA-256，`verify()` 检测不到同长度篡改

- 现象（实测）：导入带 `pic.png` 的 HTML 后，把 `assets/pic.png` 最后一个字节改掉（长度不变），
  `SourceLibraryImpl.verify()` 返回 **0 个问题**。
- 原因：`SourceManifest.assets` 只存 `path/bytes/mediaType/category`；
  `verify()` 只比较 `f.length() != a.bytes` 和文件条数。同长度改字节无法发现。
- 影响：资源被外部程序/同步工具等长覆盖时，完整性检查会给出「没问题」的错误结论。
- 建议：`SourceAsset` 增加 `sha256` 字段（导入时算，manifest 落盘），`verify()` 逐文件比对；
  旧 manifest 无该字段时降级为大小检查。

### 4.3 [崩溃窗口] `writeManifest` 先删目标再 rename，中断会留下无 manifest 的原文目录

- 代码：`SourceLibraryImpl.writeManifest()`（`source/SourceLibrary.kt` 约 722–732 行）：
  ```kotlin
  tmp.writeText(...)
  if (target.exists()) target.delete()
  if (!tmp.renameTo(target)) { tmp.copyTo(target, overwrite = true); tmp.delete() }
  ```
- 窗口：`target.delete()` 成功、`renameTo` 之前进程被强杀 → `manifest.json` 消失，目录仍在。
  下次 `sources()` 会跳过它；`verify()` 报「缺少或无法解析 manifest.json」；整份原文不可用。
- 本次无法注入真实 kill，结论来自代码审查；正常路径已由 `SourceIntegrityTest` 验证。
- 建议：用 `java.nio.file.Files.move(tmp, target, ATOMIC_MOVE, REPLACE_EXISTING)`（同卷），
  或在 rename 前保留旧 manifest 为 `.bak`、启动时恢复。

### 4.4 [流程] E2E-1 + E2E-2 同副本连跑少执行 1 项（已复现）

见 §3，实测 47 → 46；不是断言失败，而是覆盖丢失，容易误判为「全部通过」。

### 4.5 [工程/源码安全] `.gitignore` 把 `ui/registry/` 源码目录整体忽略

- `.gitignore` 第 40 行 `registry/`（无路径锚定）会忽略任意层级的 `registry` 目录；
  `git ls-files kotlin/src/main/kotlin/com/supermemo/ui` 里**没有任何 registry 文件**。
- 实测：用 `git archive 1c70f61` 导出干净源码后编译，报
  `Unresolved reference 'registry'`（`MainScreen.kt` / `OverlayHost.kt` 的
  `com.supermemo.ui.registry.RegistryBrowser`）。也就是说**干净 clone/archive 无法编译**，
  这 4 个文件目前只存在于本机工作区，没有进版本库。
- 建议：仿照 `.gitignore` 里 `ui/stats/` 的处理，加一行
  `!kotlin/src/main/kotlin/com/supermemo/ui/registry/`（或把 `registry/` 锚定到集合数据目录）。
  这属于仓库配置，未在本任务所有权内，故只报告不修改。

### 4.6 [工程/测试基础设施] 并发 Gradle 构建互相清空 `build/classes`

- 现象：多个 agent 同时在本项目跑 `compileKotlin` 时，`build/classes/kotlin/main` 被反复清空/重写；
  期间 `run-tests.ps1` 出现大量 `initializationError(org.junit.runner.JUnitCommandLineParseResult)`，
  总结果一度为 152 通过 / 31 失败；等待构建窗口后同一命令重跑为 **536 通过 / 0 失败**（本任务范围 517/0）。
- 影响：回归结果不可信、容易误报；不是应用数据风险。
- 建议：团队约定构建串行化（共享一个 Gradle 锁/队列），或在独立 `buildDir` 中构建后再汇总。

---

## 5. 复现步骤

### 5.1 跑本次新增 19 项

```powershell
# 前提：compileKotlin compileTestKotlin 成功，build/classes 完整
cd F:\Projects\逆向\kotlin
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
# 关注输出中的 safety.* 9 行，合计 19
```

### 5.2 E2E 污染复现

按 §3.2 建 `c1`、`c2` 两份独立副本：

```powershell
java -cp $cp com.supermemo.tools.E2eVerify  $c1        # 30/0
java -cp $cp com.supermemo.tools.E2eVerify2 $c1 "$runRoot\work_same"   # 46/0（due=9）
java -cp $cp com.supermemo.tools.E2eVerify2 $c2 "$runRoot\work_fresh"  # 47/0（due=10）
```

### 5.3 GB18030 最小导入（修复前后对照）

```powershell
# 生成 GB18030、无 meta 的 HTML，调用 SourceLibraryImpl.importSource(file, SourceKind.HTML)
# 修复前：pages/ch1.html 按 UTF-8 写出且含 U+FFFD（中文丢失）
# 修复后（25421da）：pages/ch1.html 按原编码 GB18030 写回；按 GB18030 解码中文完整、无 U+FFFD
# 两种情况下 sources/<id>/original.html 都必须与源文件逐字节相同
```

### 5.4 同长度资源篡改

```powershell
# importSource 一份带 assets 的 HTML 后：
# 1) 读取 assets/<file>，只改最后一个字节，写回（长度不变）
# 2) SourceLibraryImpl(root).verify()  -> 本次实测 0 个问题
```

### 5.5 母本最终校验

```powershell
(Get-FileHash 'C:\supermemo\systems\EXTEST\info\ElementInfo.dat' -Algorithm SHA256).Hash
```

---

## 6. 交付文件与约束遵守

新增/修改（仅本任务所有权内）：

```
kotlin/src/test/kotlin/com/supermemo/safety/SafetyTestSupport.kt
kotlin/src/test/kotlin/com/supermemo/safety/MasterReadOnlyTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/DocumentImmutabilityTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/PersistenceTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/SourceIntegrityTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/BackupRestoreTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/CrashRecoveryTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/EncodingTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/StressTest.kt
kotlin/src/test/kotlin/com/supermemo/safety/PathRobustnessTest.kt
kotlin/run-tests.ps1          ← 只在 $tests 末尾追加 9 行 safety 类
KOTLIN_DATA_SAFETY.md         ← 本报告
```

未修改：任何 `src/main/**`、`core/**`、`data/**`、`engine/**`、`ui/**`、`reader/**`、
`build.gradle.kts`、`tools/E2eVerify*.kt`。本 agent 未执行 `git commit`；仓库中
`safety/**` 与 `EncodingTest` 的回归用例由 lead 在 `91c633a`/`25421da` 一并提交。

测试安全约束：所有写盘测试只写 `%TEMP%\sm-safety-*` 下的唯一副本；`@AfterTest` 清理；
每次复制前后校验母本；最终母本 SHA-256 = `ECEC7FAC6849A9FF...` 未变。
