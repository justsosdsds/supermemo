# HTML / EPUB 高保真还原度测试集（KOTLIN_FIDELITY_CORPUS.md）

- 日期：2026-12-04
- 分支：`feature/kotlin-desktop`
- 范围：`EpubImporterImpl`（EPUB 2/3 → 原文库落地）、`HtmlImporter`（HTML 本地/远程 → 原文库落地）、`SourceLibraryImpl`（`pages/`、`assets/`、`manifest.json`、`verify()`）
- 结论口径：本报告里的“完全 / 部分 / 不支持”**只评价导入层保真**（章节、资源、编码、引用、warnings）。
  **不等于“完全兼容”**：竖排、注音、表格、MathML、SVG、内嵌字体、固定版式的实际视觉渲染，必须再用 Chrome/JCEF 人工目视对照（见 §5）。
- 所有测试文档均由脚本生成，内容为**公有领域古诗文 / 自制测试文本**，不含受版权保护的正文。

---

## 0. 一句话结论

15 类文档全部可以被导入器**读入并落地**（`verify()` 全部为空、原文件 SHA-256 不变、无残留外链、缺失/不支持项都有 warning），
但导入层仍存在 **4 个真实缺陷**（§6），其中“页面内远程资源静默保留外链”和“无声明 GB18030 页面正文乱码且无提示”会直接影响离线可读性，建议优先处理。

---

## 1. 交付物

| 交付物 | 路径 | 说明 |
|---|---|---|
| 语料生成器 | `tools/corpus/gen_corpus.py` | 纯 Python 标准库；幂等；输出 `testdata/corpus/`；打印文件名/大小/章数/SHA-256 |
| 语料结构自检 | `tools/corpus/verify_corpus.py` | 离线校验清单 SHA、EPUB 结构、spine 章数、TTF 表校验和、三种编码、超长行/嵌套；本次 **334 项检查全过** |
| 缺陷探针（一次性） | `tools/corpus/importer_gap_probe.kt` | 不属于构建/测试；复现 §6 的 4 个缺陷（需用项目 Kotlin 2.0.0 编译后运行） |
| 测试文档集 | `testdata/corpus/`（19 个文件 / 15 个文档） | 见 §2；含 `README.md` 与 `corpus_manifest.json`（每个文件的 size + SHA-256） |
| 新增测试 | `kotlin/src/test/kotlin/com/supermemo/corpus/` | `CorpusFidelityTest`（15 项）+ `HtmlCorpusFidelityTest`（2 项）+ `CorpusTestSupport.kt` |
| 测试注册 | `kotlin/run-tests.ps1` | 仅在数组末尾追加了两个类名 |
| 本报告 | `KOTLIN_FIDELITY_CORPUS.md` | 还原度矩阵 + 证据分级 + 缺陷清单 |

生成与自检（幂等：连续跑两次，`corpus_manifest.json` 的 SHA-256 完全一致 = `7982C4AA…454D8`）：

```powershell
python tools/corpus/gen_corpus.py
python tools/corpus/verify_corpus.py
# [verify] OK: 19 个文件、15 个文档，334 项结构检查全部通过
```

---

## 2. 测试文档清单

大小是 EPUB/目录在磁盘上的大小（EPUB 为 deflate 压缩后）；“正文体积”指标另注明。

| # | 文件 | 类型 | 章数 | 大小 | 覆盖点 |
|---|---|---|---|---|---|
| 1 | `01_epub3_flow.epub` | EPUB3 | 3 | 15,172 B | nav 多级目录（0/1/2 级 + 同页小节 `ch3#s1`）、CSS、PNG、外部 SVG、脚注 `aside epub:type=footnote` |
| 2 | `02_epub2_flow.epub` | EPUB2 | 3 | 9,268 B | NCX 嵌套 `navPoint`（0/1/2 级 + 同页小节）、`toc.ncx` 保留为资源；**正文/样式/图片/脚注与 01 相同**（仅目录格式不同） |
| 3 | `03_fixed_layout.epub` | EPUB3 固定版式 | 2 | 28,184 B | `rendition:layout=pre-paginated`、1200×800 绝对定位页、整页背景图 |
| 4 | `04_vertical_cn.epub` | EPUB3 | 2 | 3,375 B | `writing-mode: vertical-rl`、`-epub-writing-mode`、`text-orientation: upright` |
| 5 | `05_ruby.epub` | EPUB3 | 2 | 2,619 B | `<ruby>漢<rt>かん</rt></ruby>`、`<rb>/<rt>/<rp>` 完整结构 |
| 6 | `06_embedded_font.epub` | EPUB3 | 2 | 6,626 B | `@font-face` + 真实合成 TTF（10 张 OpenType 表、校验和正确、U+4E00 → 实心方块） |
| 7 | `07_complex_table.epub` | EPUB3 | 1 | 2,460 B | rowspan/colspan、嵌套表、caption/thead/tbody/tfoot |
| 8 | `08_mathml.epub` | EPUB3 | 1 | 2,295 B | `mfrac` 分式、`msqrt` 根号、`msup/msubsup` 上下标、`munderover` 求和 |
| 9 | `09_mathjax_latex.html` | HTML | 1 | 1,259 B | MathJax CDN script（导入时删除且不下载）+ 明确“需要网络”标注 + LaTeX 源文本保留 |
| 10 | `10_svg.epub` | EPUB3 | 1 | 3,545 B | 内联 SVG（`linearGradient`/`circle`/`text`）+ 外部 `diagram.svg` + PNG |
| 11 | `11_footnotes_links.epub` | EPUB3 | 2 | 2,951 B | 章内 `#fn1/#fn2` 脚注 + 章间 `part2/ch2.xhtml#sec`（应扁平化为 `ch2.xhtml#sec`） |
| 12 | `12_html_bundle/` | HTML 目录 | 1 | 16,372 B | 同目录 HTML + CSS + PNG + SVG + TTF，全部相对路径；`@font-face` 在 CSS 里 |
| 13 | `13_long_chapter.epub` | EPUB3 | 1 | 3,750 B | 单章正文 **≥ 200 KB**（正文实际 223,643 字节，约 224 KB UTF-8），260 段 + 结尾标记，防截断 |
| 14 | `14_large_book.epub` | EPUB3 | 36 | 22,292 B | 36 章 + 章间“下一章”链接；加载/切换性能计时 |
| 15 | `15_hostile.epub` | EPUB3 | 4 | 5,594 B | GB18030 / UTF-16LE BOM / UTF-8 BOM 混编、缺 CSS、坏图片、约 120 KB 超长单行、300 层嵌套、中文+空格文件名、不可播放音频 |

> 合成资产说明（诚实标注）：PNG 是程序生成的色块；TTF 是手工拼表的最小单字形字体（只映射 U+4E00，未做字体引擎渲染验证）；
> `Media/sample.mp3` 是 ID3 头占位字节（不可播放）。它们只用于验证“资源逐字节落地 / 样式与引用保留”，不作为真实媒体样本。

---

## 3. 新增测试（17 项，全部通过）

### 3.1 `com.supermemo.corpus.CorpusFidelityTest`（15 项）

| 测试方法 | 验证内容 |
|---|---|
| `corpusManifestMatchesDiskAndAllDocumentsExist` | 15 个文档存在；清单 19 个文件的 size/SHA-256 与磁盘一致（语料未被手改） |
| `epub3NavHierarchyTocNodesAndAssets` | 3 章、标题、depth `[0,1,2]`、章节 id、CFI；`tocOf` 4 个节点（含 `ch3#s1`，depth=3）；`validate` 显示“目录来源=nav”；资源数 3 |
| `epub3ImportKeepsOriginalAssetsAndFootnoteMarkup` | `original.epub` 与源文件 SHA 一致且源文件未被改；PNG/SVG/CSS 与 EPUB 内条目**逐字节**一致；脚注/页面链接保留；无外链；本地引用全可解析；`verify()` 为空 |
| `epub2NcxDrivesNestedHierarchy` | NCX 目录 depth `[0,1,2]`；`validate` 显示“EPUB 2 / 目录来源=ncx”；`toc.ncx` 保留；资源数 4 |
| `fixedLayoutIsDetectedWarnedAndRecordedInManifest` | `warnings`/`validate` 均标注固定版式；`manifest.json` 的 `fixedLayout=true` |
| `verticalWritingModeCssIsPreserved` | 提取后的 CSS 仍含 `writing-mode: vertical-rl`、`-epub-writing-mode`、`text-orientation: upright`；页面 CSS 引用指向 `assets/` |
| `rubyMarkupIsPreservedVerbatim` | `<ruby>漢<rt>かん</rt></ruby>` 与 `<rb>東京</rb><rp>(</rp><rt>…</rt><rp>)</rp>` 原样保留 |
| `embeddedFontLandsByteForByteAndFontFaceCssKept` | `smc.ttf` 逐字节落地、sfnt 头正确；CSS `@font-face` 与 `url("../Fonts/smc.ttf")` 保留；manifest 分类 `font` / media-type `font/ttf` |
| `complexTableMarkupIsPreserved` | caption、rowspan/colspan（2/3）、嵌套表（2 个 `<table`）、thead/tfoot/th 全在 |
| `mathmlTagsArePreservedNotStripped` | `<math>`、`mfrac`、`msqrt`、`msup`、`msubsup`、`munderover`、`</math>` 全部保留 |
| `inlineAndExternalSvgArePreserved` | 内联 `linearGradient`/`circle`/`text` 保留；外部 SVG/PNG 逐字节；manifest media-type 正确 |
| `footnotesAndCrossChapterLinksAreRewritten` | 跨章链接变 `ch2.xhtml#sec`（旧目录 `part2/` 不再出现）；`#fn1`/`#fn2`/`fnref1`/`fnref2` 与目标 `id=sec` 都在；子目录页面 CSS 重写正确 |
| `longChapterIsCompleteAndAtLeast200KB` | 页面 ≥ 200 KB；第 001 段、第 260 段、结尾标记都在（无截断） |
| `largeBookLoadsAll36ChaptersAndReportsTiming` | 36 章标题/顺序/页面文件全对；`verify()` 空；输出并断言导入/读回耗时上限 |
| `hostileInputKeepsEncodingsAndReportsEveryProblem` | GB18030 正文正确、UTF-16LE/UTF-8 BOM 保留；缺 CSS/坏图片/音频均有 warning；超长行、300 层嵌套、结尾标记完整；中文+空格文件名资源落地；坏图片不伪造文件；缺失引用保留原样 |

### 3.2 `com.supermemo.corpus.HtmlCorpusFidelityTest`（2 项）

| 测试方法 | 验证内容 |
|---|---|
| `mathjaxPageMarksNetworkDependencyAndNeverFetchesScript` | CDN `<script>` 被删除且不下载；`requires-network` 标注与“需要网络”提示保留；LaTeX 源文本保留；`warnings` 含 `removed <script src=` 与 `mathjax`；`original.html` SHA 不变；无外链 |
| `htmlBundleLocalizesEveryRelativeAssetOffline` | CSS/PNG/SVG/TTF 4 个资源全部落地且逐字节一致；页面引用改写成 `../assets/…`；CSS 的 `@font-face` 与 `../fonts/smc.ttf` 保留；无外链；本地引用全可解析 |

### 3.3 运行方式与结果

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin compileTestKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

- 本项目新增测试：**17/17 通过**（本地直接 JUnitCore 跑 `CorpusFidelityTest` = `OK (15 tests)`，`HtmlCorpusFidelityTest` = `OK (2 tests)`）。
- 官方构建：`compileKotlin compileTestKotlin` **EXIT=0**。
- 官方 `run-tests.ps1`（等并行构建空闲后连续跑 compile+test，48 个测试类）：**TOTAL 533 passed / 0 failed**。
  - 基线 **498** + 本任务新增 **17** + 并行“安全测试”任务新增 **18** = **533**（不是退化）。
  - `PASS corpus.CorpusFidelityTest 15`、`PASS corpus.HtmlCorpusFidelityTest 2`。
- 备注：多个任务共享 `build/` 时，曾出现 `TxScope2Test` / `SourceIntegrityTest` 的“class not found or crashed”——当时另一个 Gradle 正在重编、`build/classes` 被清空；等构建空闲后连续跑 compile+test 已恢复 533/0，与测试代码无关。
- 测试文档定位：默认从 `kotlin/` 向上找 `testdata/corpus/`；也可用 `-Dcorpus.dir=<dir>` 指定。

`14_large_book` 本机实测（JDK 21 / Windows，单次、非基准）：

```
[corpus] 14_large_book: import=185ms, manifest reload=3ms, read 36 pages (41300 bytes)=4ms
```

> 并行构建占用 CPU 时同一测试曾测到 `import=637ms`；测试只做宽松上限断言（<120s/<30s），
> 这些数字用于发现灾难性退化，不是性能基准。

---

## 4. 还原度矩阵

> “证据”列给出测试方法（均在上述两个类中）。**断言验证**=由 Kotlin 测试断言；
> **人工 Chrome**=必须用 Chrome/JCEF 打开 `pages/` 或原始文件目视对照，本报告未替用户下结论。

| # | 文档 | 支持程度 | 具体差异 / 行为 | 证据 | 验证方式 |
|---|---|---|---|---|---|
| 1 | EPUB3 流式 | **完全（导入层）** | 章节/层级/小节/脚注结构、CSS/PNG/SVG 全部原样；无已知差异 | `epub3NavHierarchyTocNodesAndAssets`、`epub3ImportKeepsOriginalAssetsAndFootnoteMarkup` | 断言验证；脚注视觉呈现需人工 |
| 2 | EPUB2 流式 | **完全（导入层）** | NCX 三级目录正确；`toc.ncx` 作为资源保留（分类 `other`，不算缺陷） | `epub2NcxDrivesNestedHierarchy` | 断言验证 |
| 3 | 固定版式 | **部分** | 只做到**识别 + warning + manifest 记录**；阅读器不按 `pre-paginated` 分页/缩放，1200×800 页面如何适配视口未验证 | `fixedLayoutIsDetectedWarnedAndRecordedInManifest` | 断言验证（识别）+ 人工 Chrome（版式） |
| 4 | 中文竖排 | **部分**（导入层完全） | `writing-mode` 等 CSS 被保留；竖排方向、标点挤压、分栏的实际效果未验证 | `verticalWritingModeCssIsPreserved` | 断言验证（CSS 文本）+ 人工 Chrome |
| 5 | 注音 | **部分**（导入层完全） | ruby/rt/rb/rp 标签原样保留；ruby 位置、字号、换行未验证 | `rubyMarkupIsPreservedVerbatim` | 断言验证（标签）+ 人工 Chrome |
| 6 | 内嵌字体 | **部分** | TTF 逐字节落地、`@font-face` 保留；但测试字体是**合成单字形**，不能证明真实中文字体可用；字体加载/回退需目视 | `embeddedFontLandsByteForByteAndFontFaceCssKept` | 断言验证（落地/引用）+ 人工 Chrome |
| 7 | 复杂表格 | **部分**（导入层完全） | rowspan/colspan/嵌套表/表头表尾标签全保留；浏览器实际表格布局（尤其嵌套表宽度）未验证 | `complexTableMarkupIsPreserved` | 断言验证（标签）+ 人工 Chrome |
| 8 | MathML | **部分**（导入层完全） | MathML 标签**未被 strip**；Chromium 的 MathML Core 对 `munderover` 等支持有限，实际渲染可能退化为线性 | `mathmlTagsArePreservedNotStripped` | 断言验证（标签）+ 人工 Chrome |
| 9 | LaTeX / MathJax | **不支持（离线排版）** | CDN `<script>` 被删除且**从不下载**；页面保留 LaTeX 源文本与“需要网络”标注 → 离线不排版。这是有意的安全/离线取舍，不是静默失败 | `mathjaxPageMarksNetworkDependencyAndNeverFetchesScript` | 断言验证（脚本删除/标注/LaTeX）+ 人工 Chrome（联网对照原文件） |
| 10 | SVG | **完全（导入层）** | 内联 SVG 内容与外部 SVG/PNG 均保留；渐变/文字的实际绘制未验证 | `inlineAndExternalSvgArePreserved` | 断言验证（内容/字节）+ 人工 Chrome |
| 11 | 脚注与跨章链接 | **完全（导入层）** | 章内 `#fn*` 不改写；章间链接扁平化为 `pages/ch2.xhtml#sec`；目标 `id=sec` 存在。点击跳转/滚动由阅读器实现，未在 JCEF 中点击验证 | `footnotesAndCrossChapterLinksAreRewritten` | 断言验证（href/锚点）+ 人工 Chrome（点击） |
| 12 | HTML 本地关联资源 | **完全（导入层）** | 4 类资源全部本地化、引用改写、原文件 SHA 不变、无外链；视觉与字体效果未验证 | `htmlBundleLocalizesEveryRelativeAssetOffline` | 断言验证 + 人工 Chrome |
| 13 | 长章节 | **完全（导入层）** | 单页 ≥ 200 KB 完整无截断；渲染卡顿/滚动性能未验证 | `longChapterIsCompleteAndAtLeast200KB` | 断言验证；性能人工 |
| 14 | 大型电子书 | **完全（导入层）** | 36 章顺序、页面齐全；本机 import 185 ms / manifest 3 ms / 读 36 页 4 ms；UI 章节切换手感未验证 | `largeBookLoadsAll36ChaptersAndReportsTiming` | 断言验证 + 计时打印；UI 人工 |
| 15 | 恶劣输入 | **部分** | 三种编码正确解码并保留 BOM；缺 CSS/坏图/音频都有 warning 且缺失引用保留原样；120 KB 单行、300 层嵌套完整；中文/空格文件名落地。**注意**：语料里的 GB18030 页面写了 XML 声明；无声明 GB18030 会触发缺陷 2 | `hostileInputKeepsEncodingsAndReportsEveryProblem` | 断言验证；未覆盖项见 §6 缺陷 2 |

---

## 5. 证据分级：断言验证 vs 人工 Chrome

| 已由测试断言验证 | 仍需人工目视（Chrome/JCEF） |
|---|---|
| 章节数、标题、depth 层级、章节 id、CFI 前缀 | 竖排文本的实际方向/标点位置（#4） |
| 资源存在且与 EPUB 内条目**逐字节**一致（CSS/PNG/SVG/TTF） | ruby 注音的位置与换行（#5） |
| `original.epub` / `original.html` SHA-256 与 corpus 源文件一致，且导入后源文件未被改 | 内嵌字体是否真的生效、回退字体（#6） |
| 渲染页/资源 CSS 无 `http(s)://` 资源引用 | 复杂表格的视觉布局（#7） |
| 页面/CSS 的所有本地引用都能解析到磁盘文件 | MathML 实际排版，尤其 `munderover`（#8） |
| 缺失 CSS/图片、音频、固定版式、脚本删除等均出现在 `warnings`（不静默） | 固定版式在视口中的缩放/裁切（#3） |
| GB18030 / UTF-16LE BOM / UTF-8 BOM 解码正确且 BOM 保留 | 脚注点击跳转与回跳（#11） |
| 竖排 CSS 文本、MathML/SVG 标签、表格标签保留 | SVG 渐变/文字的绘制结果（#10） |
| 长章节 ≥ 200 KB 且首/中/尾标记完整 | 长章节滚动性能、36 章切换手感（#13/#14） |
| 36 章导入/读回/读取耗时（仅宽松上限 + 打印） | MathJax 联网时的公式排版（#9） |

> 本报告**没有**生成 Chrome 截图：当前会话没有可用的 GUI 截图通道，且 JCEF 宿主由其它任务在并行开发。
> 需要截图时，可用应用打开 `testdata/corpus/` 中对应文档，逐页截图后补到本节（不伪造目视结论）。

---

## 6. 发现的导入器真实缺陷（最重要）

探针源码：`tools/corpus/importer_gap_probe.kt`（一次性诊断，不属于构建/测试）。以下输出为实际运行结果。

### 缺陷 1（高）：章节页/资源 CSS 里的远程 URL 被静默保留，没有 warning

探针输出：

```
[A] page keeps remote img  = true
[A] page keeps remote css  = true
[A] asset css keeps remote = true
[A] warnings mention cdn   = false
[A] warnings               = []
```

- 现象：EPUB 页面里的 `<img src="https://cdn.example.com/x.png">`、`style="background:url(https://…)"`，
  以及 `assets/` 里 CSS 的远程 `@font-face` / `background:url(https://…)`，全部**原样保留**。
- 代码位置：
  - `EpubImporter.kt` 的“缺失资源扫描”遇到带 scheme 的引用直接 `continue`（不记 warning）；
  - `SourceLibrary.kt` 的 `RefRewriter.mapRef` 对 `SCHEME` 引用返回 `null`（不改写、不加入 missing）；
  - `EpubExtractor` 只对 manifest 里的远程 item 发 warning（`远程资源不下载`），不扫描页面/CSS。
- 影响：违反本次验收要求的“渲染页里没有残留外部 URL（离线可读）”；阅读器离线时会去请求外网（404/卡顿），
  而 **warnings 为空**，用户/测试都无法发现，属于“静默丢失离线保证”。
- 建议（源码不在本任务所有权内，未改）：导入时收集页面+CSS 的远程引用，至少记
  `页面引用了远程资源：…（未下载，离线不可用）`；更强做法是替换为占位符或按选项下载。

### 缺陷 2（高）：EPUB 页面没有 XML/编码声明时按 UTF-8 硬解，GB18030 正文乱码且无提示

探针输出（GB18030 页面、无 XML 声明）：

```
[B] chapter title          = [中文标题]
[B] body decoded OK        = false
[B] body has U+FFFD        = true
[B] warnings mention 编码  = false
[B] warnings               = []
```

- 现象：目录（UTF-8 的 nav）标题正确，所以章节列表看起来正常；但正文被当成 UTF-8 解码，中文变成 U+FFFD。
- 代码位置：`SourceLibrary.kt` 的 `TextCodec.detectCharset` 在无 BOM、无 `encoding=` 声明时**默认 UTF-8**，
  且 `TextCodec.decode` 不做严格校验、不回退 GB18030、不产生 warning。
- 影响：真实书店/自制书里偶尔有“HTML 页面 + GBK 内容但没写声明”的书；导入成功、目录正常、正文不可读，且无任何提示。
- 建议：像 `TextDecode.decodeHtml` 那样做严格 UTF-8 → 严格 GB18030 → 兜底，并在回退/出现替换符时发 warning。

### 缺陷 3（中）：spine 的 `linear="no"` 被忽略，封面/目录页被当成正文章节导入

探针输出：

```
[C] chapters               = [封面, 正文, 目录页]
[C] linear=no warned       = false
```

- 现象：三个 spine 项中 `cover` 与 `toc` 标了 `linear="no"`，仍全部成为章节；`doc.chapters` 顺序为封面、正文、目录页。
- 代码位置：`EpubImporter.kt` 的 spine 循环只读 `idref`，从未检查 `linear` 属性；也不发 warning。
- 影响：章节列表被辅助页污染；`importEpub(splitDepth=…)` 会为封面/目录页建 Topic；
  大纲层级/阅读顺序与真实 EPUB 阅读系统不一致。
- 建议：识别 `linear="no"`，跳过或标记为 auxiliary 并给出 warning（至少不能静默当正文）。

### 缺陷 4（中低）：nav/NCX 里的 HTML 命名实体导致目录 XML 解析失败，整本 TOC 降级为页面标题

探针输出（nav 标题含 `&sect;`）：

```
[D] chapters               = [页面标题]
[D] warnings               = [导航文档解析失败（OEBPS/nav.xhtml）：XML 解析失败（OEBPS/nav.xhtml）：引用了实体 "sect", 但未声明它。]
stderr: [Fatal Error] :4:35: 引用了实体 "sect", 但未声明它。
```

- 现象：目录解析失败后整本 TOC 丢失，章节标题回退到页面 `<title>`；有 warning（不静默），但降级幅度大。
- 代码位置：`EpubImporter.kt` 的 `parseXmlBytes` 只替换了固定的 11 个命名实体（`&nbsp;` 等），
  未知命名实体（`&sect;`/`&alpha;`/`&middot;`…）直接导致 XML 解析失败；且未设置 `ErrorHandler`，SAX 还会把
  `[Fatal Error]` 打到 stderr。
- 影响：部分“HTML 风格”的 nav 文档（或含 `&sect;` 等实体的真实书）目录全丢；虽然不静默，但用户体验接近“没有目录”。
- 建议：目录解析对未知命名实体做容错（转数字实体/剥离），或换 HTML 容忍解析；解析失败时仍可用 NCX 兜底；
  设置 ErrorHandler 避免 stderr 噪音。

### 非缺陷 / 已按预期处理（记录以免误解）

- **manifest 里的远程资源**：`warnings` 明确写“远程资源不下载…已跳过”（`EpubParser`），与缺陷 1（页面内远程引用）不同。
- **音频/视频**：原样保留并 warning“不保证播放”（语料 15 用 MP3 占位验证了 warning 路径）。
- **字体混淆（IDPF/Adobe）**：识别为“非 DRM，已原样保留，直接渲染可能字体不生效”并 warning（本语料未构造混淆样本）。
- **固定版式**：只识别+标注，不做重排适配——这是已知设计边界（见 §4 #3），不是本次发现的 bug。

---

## 7. 覆盖矩阵（验收要求 → 落点）

| 验收要求 | 覆盖方式 | 结果 |
|---|---|---|
| 章节数、标题、层级正确 | 文档 1/2/14/15 的 `chapters` 断言 + `tocOf`/`tocSource` | 通过 |
| 资源全部落地（CSS/图片/字体/SVG） | 文档 1/2/6/10/12 的资源存在 + **逐字节**比对 EPUB 条目 | 通过 |
| 原始文件 SHA-256 一致、不改源文件 | 每个导入测试都比对 `original.*` 与 corpus 源文件，并在导入后再算一次 corpus SHA | 通过 |
| 渲染页无残留外部 URL | 所有导入测试调用 `assertNoExternalResourceRefs`（pages + assets CSS） | 通过（本语料无页面级远程引用；缺陷 1 是探针额外发现） |
| 不支持特性进 warnings、不静默 | 固定版式、缺 CSS、坏图片、音频、脚本删除、TOC 解析失败均有断言 | 通过 |
| 编码正确（UTF-8/GB18030/UTF-16 BOM） | 文档 15：GB18030 解码 + UTF-16LE/UTF-8 BOM 字节检查 | 通过（无声明时的缺陷见 §6-2） |
| 竖排 CSS 被保留 | 文档 4 的 `assets/Styles/vertical.css` 文本断言 | 通过 |
| MathML 标签被保留 | 文档 8 的 `mfrac/msqrt/msubsup/munderover` 断言 | 通过 |
| SVG 内联内容保留 | 文档 10 的 `linearGradient/circle/text` + 外部 SVG 字节断言 | 通过 |

---

## 8. 已知局限（不夸大）

1. **渲染层未做目视对照**：所有视觉项（竖排、ruby、表格、MathML、SVG、字体、固定版式、脚注点击、36 章切换手感）只标注为“需人工 Chrome”，
   本报告不声称这些特性“完全兼容”。
2. **合成资产**：PNG/TTF/MP3 都是程序生成/占位；TTF 只有 1 个字形，不能证明真实中文嵌入字体的可用性。
3. **样本量**：15 个文档覆盖的是“结构类别”，不是真实 EPUB 市场的统计样本；真实书的损坏方式更多（DRM、字体混淆、`xml:base`、CSS 变量等）。
4. **性能数字**：`import=185ms` 等是本机单次测量，受 JCEF/其它并行任务影响，只用于发现灾难性退化，不作为基准。
5. **跨平台**：语料生成器是纯 Python 标准库，但本轮只在 Windows + Python 3.12 上验证幂等；TTF 依赖固定的表结构，跨工具链不改字节。
6. **缺陷未修复**：§6 的 4 个缺陷因 `source/**` 不在本任务所有权内，只报告、未改源码；修复后应把探针用例升级为正式回归测试。

---

## 9. 建议的下一步

1. 按优先级修 §6 缺陷 1/2（离线可读性与编码），再修 3/4（章节结构与目录降级）。
2. 为 4 个缺陷各加一条回归测试（可直接复用 `tools/corpus/importer_gap_probe.kt` 的四个 EPUB 构造）。
3. 用 JCEF 宿主打开文档 3/4/5/7/8/10/12，截取关键页补到 §5 的人工对照列（不伪造结论）。
4. 若要扩大覆盖面：加“字体混淆 EPUB”“`xml:base` 页面”“CSS 变量/媒体查询”“DRM（应明确失败）”“真实字体 TTF/OTF”等样本。
