# HTML 高保真导入（资源本地化）——交付报告

- 模块负责人：`html-import`
- 日期：2026-12-04
- 工作目录：`F:\Projects\逆向\kotlin`
- 契约：`core/Contracts5.kt` 的 `HtmlSourceImporter` / `AssetLocalizeReport` / `SourceKind` / `SourceDocument` / `SourceChapter` / `SourceLibrary`（**未改动**）

---

## 1. 交付物

| 文件 | 说明 |
|---|---|
| `src/main/kotlin/com/supermemo/source/AssetLocalizer.kt` | 资源本地化核心：抓取/复制、CSS 递归、路径重写、防穿越、编码、离线占位 |
| `src/main/kotlin/com/supermemo/source/HtmlImporter.kt` | `HtmlSourceImporter` 实现：原文件保存 + `pages/index.html` + `pages/index.clean.html` + `assets/` + manifest 登记 |
| `src/test/kotlin/com/supermemo/source/HtmlImportTest.kt` | 12 个回归测试（JDK `HttpServer`，只绑 `127.0.0.1`） |
| `run-tests.ps1` | 仅在数组末尾追加一行 `'com.supermemo.source.HtmlImportTest'` |

**未改动**：`core/**`、`data/**`、`engine/**`（`engine/WebImporter.kt` 只读参考）、`ui/**`、`reader/**`、`tools/**`、`build.gradle.kts`、`audit/**`；未碰 `source/SourceLibrary.kt`（epub-module 所有）。

### 落盘布局（与契约一致）

```
sources/<id>/
    original.html           原始文件逐字节副本（SHA-256 与源一致，永不改写）
    pages/index.html        渲染页：资源引用已改写为 ../assets/…
    pages/index.clean.html  sanitize=true 时**额外**生成（不覆盖上面两个）
    assets/…                CSS / 图片 / SVG / 字体 / 音视频，保留 URL 目录结构
    manifest.json           由 SourceLibrary.registerSource 写（assetCount/assetBytes/SHA 真实）
```

### 与 `SourceLibrary` 的接线（epub-module 的 `SourceRegistrar`）

```kotlin
val reg = library as? SourceRegistrar ?: /* 退化路径 */
val id  = reg.allocateSourceId()
val dir = reg.sourceDir(id)
// 写 dir/pages/index.html、dir/assets/…
reg.registerSource(
    kind = SourceKind.HTML, originalFile = original,
    sourceId = id, title = title,
    chapters = listOf(SourceChapter("ch1", title, "pages/index.html", 0)),
    pages = listOf(SourcePage("pages/index.html", srcName)),
    warnings = report.messages,
    extra = mapOf("importer" to "HtmlImporter", "sourceUrl" to url)
)
```

这样 `sources()` / `source(id)` / `verify()` 看到的是**真实章节与真实资源统计**（测试 11 验证）。
`parentSlot > 0` 时再调用 `importChapterAsTopic` 建 Topic；失败只记 warning，不假装成功。

---

## 2. 资源类型覆盖表

| 来源 | 处理 | 备注 |
|---|---|---|
| `<link rel=stylesheet href>` | 下载 CSS，**递归**处理其 `url(...)` 与 `@import` | 下载失败则删 `<link>` |
| `<link rel=icon / preload / apple-touch-icon>` | 下载 | 按 `as=style/font/image` 归类 |
| `<img src>` | 下载；失败删 `src`（离线优先） | `downloadImages=false` 时删除引用并记 message |
| `<img/srcset>`、`<source srcset>` | 多分辨率逐条下载、逐条重写 | `data:` 的 srcset 原样保留 |
| `<video src>`、`<audio src>`、`<track src>`、`<source src>` | 下载 | 单资源 > 20MB 跳过并记 warning（HTTP Content-Length 预检 + 流式硬上限） |
| `<video poster>` | 按图片下载 | |
| `<input type=image src>`、`<body/table/td/tr background>` | 下载 | 兼容老式 HTML |
| `style="…url(...)"` | 重写为本地相对路径 | 任意标签（含内联 SVG） |
| `<style>` 内联块 | `url()`/`@import` 重写 | 不生成额外文件 |
| CSS `@font-face src: url(...)` | 下载字体（woff/woff2/ttf/otf/eot） | |
| CSS `@import` | 递归下载并重写 | **深度上限 5**，`urlToFile` 先登记再递归 → 环安全 |
| CSS `url(...)` | 相对**CSS 文件自身 URL** 解析 | 输出路径相对该 CSS 文件计算（`Path.relativize`） |
| 内联 `<svg>` | 原样保留 | 不破坏公式/示意图 |
| SVG 内 `<image href>` / `<use href|xlink:href>` | 下载外部资源，保留 `#fragment` | 内联 `#anchor` 不动 |
| `<script src>` / 内联 `<script>` | **删除，且从不下载** | report/messages 记录一条 |
| `<iframe>` / `<object>` / `<embed>` | 整段删除 + warning | 安全隔离，不加载外部文档/插件 |
| `data:` URI | 原样保留 | 计入 `inlined` |
| `#anchor` / `javascript:` / `mailto:` / `tel:` / `about:` | 原样保留 | 非资源 |
| `<a href="http(s)…">` | **原样保留** | 导航语义，离线阅读不会自动加载（见降级项 4.1） |
| `<base href>` | 作为解析基准，随后删除标签 | 防止残留远端基准 |
| 字符编码 | BOM → `Content-Type charset` → `<meta charset>`/XML 声明 → 严格 UTF-8 → GB18030 兜底 | 页面统一转写 UTF-8 并改掉过期 charset 声明 |
| 输出路径 | 保留 URL 目录结构；非法字符替换 `_`；Windows 保留名加前缀；超长名截断；query 参与 hash；同路径冲突追加 `-2`… | 同 URL 只下/只写一次 |
| 路径穿越 | 三层拒绝（见第 3 节） | `../../etc/passwd`、`%2e%2e/` 均拒绝 |

### 报告字段

- `AssetLocalizeReport.localized`：成功下载/复制的资源数
- `inlined`：遇到的 `data:` URI 数（不落盘）
- `failed`：URL → 原因（HTTP 状态、超大、路径穿越、写盘失败…）
- `missing`：拿不到的引用（与 `failed` 同源或无效引用）
- `outputDir`：`assets/` 绝对路径
- `messages`：逐条可审计记录（删脚本、跳 iframe、404、重定向基准、缓存摘要…）

---

## 3. 安全措施

1. **脚本隔离**：`<script src>` 与内联脚本都删除，**HTTP 请求日志验证从未请求 `/js/app.js`**（测试 3）。
2. **外部文档/插件隔离**：`<iframe>` / `<object>` / `<embed>` 整段删除，不下载、不建网络请求（测试与实现）。
3. **路径穿越三层防护**（测试 5）：
   - 引用层：相对引用中 `..` 爬升层数 > 文档所在目录深度 → 拒绝（RFC 3986 会静默夹回根，所以必须按原始引用判断；合法 `../img/a.png` 不受影响）；
   - 文件名层：URL 段 percent-decode 后出现 `..`/`.` → 拒绝；
   - 写盘层：`canonicalFile` 必须仍在 `assets/` 下，否则拒绝。
4. **原始文件只读**：`original.*` 由 `registerSource` 逐字节复制；`sanitize=true` 只写 `pages/index.clean.html`。测试 7 断言 `original.html` 的 SHA-256 与 HTTP 源字节一致，且原版 `index.html` 仍保留导航/广告（未被净化覆盖）。
5. **离线保证**：下载失败的 `src`/`href` 被移除；CSS `url()` 失败替换成 1×1 透明 `data:` 占位；`<script>`/`iframe`/`object`/`embed` 删除。测试 1/4/9 断言页面与 CSS 中**没有** `http(s)` 资源引用。
6. **资源上限**：单资源 20MB、单页 32MB、单页引用数 2000，防病态页面写爆磁盘/内存。
7. **测试全程不联网**：`com.sun.net.httpserver.HttpServer` 只绑 `127.0.0.1:0`；不写 `C:\supermemo\systems\`；不改 `build/`；无 git commit。
8. **零新增依赖**：只用 JDK 自带 `HttpURLConnection`、`java.nio`、`HttpServer`。

---

## 4. 降级项（如实记录）

### 4.1 外部 `<a href>` 保留
`<a>` 是**导航**不是资源，离线阅读不会自动请求它；为保原版排版/脚注跳转，外部链接原样保留。资源引用（`src`/`srcset`/`poster`/`background`/`link href`/`url()`）已全部本地化。若后续要求“整页文本零 `http`”，可在净化模式里另外抹掉外链。

### 4.2 不是完整 HTML/CSS 解析器
用自研标签扫描器（容忍坏 HTML，正确跳过引号内 `>`、注释、CDATA、raw-text 元素）。极端畸形输入（标签内未闭合引号、CSS 注释里的 `@import`）可能被保守处理；不引入 jsoup 等依赖是刻意取舍。

### 4.3 `previewAssets` 是下界
预览只扫描当前页面引用，不下载外部 CSS，因此 `@import` 链深层资源不计入统计；准确值以 `importHtml` 的 report 为准。

### 4.4 `downloadImages=false`
只影响 `<img>`/`<source>`/icon 引用（删除以保证离线）；CSS 背景图仍会本地化——避免“关图后正文背景全丢”。

### 4.5 编码与 CSS 声明
页面统一写 UTF-8 并替换原 charset 声明；CSS 文件统一写 UTF-8 并在开头写 `@charset "UTF-8";`（非 UTF-8 源不会乱码）。原始文件不受影响。

### 4.6 单章
HTML 导入固定一章（`ch1`，`renderPath=pages/index.html`）；HTML 本身的目录/分页不拆。

### 4.7 没有 `SourceRegistrar` 时
只拿到 `SourceLibrary` 接口时退化为 `importSource(file, HTML)`，文件仍完整写入，但 manifest 不刷新（`source(id)` 可能仍是最小导入描述）。返回的文档会带明确 warning，不假装持久化成功。

### 4.8 本地文件导入
本地 HTML 的相对资源会被复制进 `assets/`；`file:` 绝对路径按文件系统读取（只读、不外传）。`..` 越界规则同样生效。

---

## 5. 验证结果

```text
& gradle.bat compileKotlin --no-daemon --offline -Pkotlin.incremental=false
  -> BUILD SUCCESSFUL

powershell -File run-tests.ps1
  PASS  source.HtmlImportTest   12
  PASS  source.EpubTest         12
  ...（474 项基线全部通过）
  ===== TOTAL: 498 passed / 0 failed =====
```

> 说明：三个 agent 并发编译时 `build/classes` 会被短暂清空，偶发 `NoClassDefFoundError` 是环境竞争而非代码问题。
> 上表同时用「编译产物快照 + 同一批测试类」复跑验证过一次，结论一致（498/0）。

`HtmlImportTest` 的 12 个用例对应任务书验收点：

| # | 用例 | 覆盖 |
|---|---|---|
| 1 | `downloadsAllAssetKindsAndLeavesNoExternalUrls` | CSS/图片/字体/表格/MathML/SVG/代码块/中文；无残留外链；original SHA；`verify()` 自洽 |
| 2 | `cssImportsAndUrlReferencesAreDownloadedRecursively` | `@import` + `url()` 递归；相对 CSS 文件解析 |
| 3 | `scriptTagsAreRemovedAndNeverDownloaded` | 脚本删除、HTTP 日志证明未请求 |
| 4 | `parentRelativePathsResolveAgainstDocumentUrl` | `../`、`./` 正确解析 |
| 5 | `pathTraversalIsRejected` | `../../etc/passwd`、`%2e%2e/` 拒绝且未请求、未越界写盘 |
| 6 | `gbkPagesAreDecodedAndReencodedAsUtf8` | HTTP charset 与 `<meta charset>` 两条路径 |
| 7 | `sanitizeWritesCleanCopyAndNeverOverwritesOriginal` | 三份文件独立、原文件 SHA 不变、净化去导航/广告/页脚 |
| 8 | `missing404IsRecordedAndOtherAssetsStillLocalize` | 404 记录、不崩、其余资源照常、manifest 自洽 |
| 9 | `offlineRenderingResolvesEveryReferenceFromDisk` | 停服务器后页面与 CSS 的每个引用都能从磁盘读到 |
| 10 | `previewAssetsCountsWithoutWritingAnything` | 预览不下载、不写盘 |
| 11 | `registrationPersistsManifestSoSourceLookupSeesRenderedPage` | 与 `SourceLibraryImpl` 的 manifest 集成 |
| 12 | `localFileImportLocalizesSiblingAssets` | 本地 HTML 文件导入：同目录 CSS/图片复制、`file:` 相对结构、原文件 SHA |
