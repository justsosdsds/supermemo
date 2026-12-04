# KOTLIN_EPUB.md — EPUB 模块报告

> 模块负责人：J-epub（epub-module）
> 契约：`core/Contracts5.kt` 的 `SourceKind` / `SourceDocument` / `SourceChapter` /
> `SourceAnchor` / `SourceLibrary` / `EpubImporter`（**未改动契约**）
> 工作目录：`F:\Projects\逆向\kotlin`

---

## 1. 做了什么

### 新增文件（只碰自己名下的文件）

| 文件 | 内容 |
| --- | --- |
| `src/main/kotlin/com/supermemo/source/EpubImporter.kt` | `EpubImporterImpl`：EPUB 2/3 容器解析、DRM 检测、目录（nav/NCX）、spine 章节化、资源分类、页面引用重写、解包 |
| `src/main/kotlin/com/supermemo/source/SourceLibrary.kt` | `SourceLibraryImpl`：原文库（原文件逐字节保存、pages/assets、manifest.json、Topic 关联、verify、最小 JSON、编码工具、引用重写工具） |
| `src/test/kotlin/com/supermemo/source/EpubTest.kt` | 12 个测试（样本用 `ZipOutputStream` 现造，无外部依赖） |

未使用任何第三方依赖：ZIP 用 `java.util.zip.ZipFile`，XML 用 JDK 自带
`javax.xml.parsers.DocumentBuilderFactory`（DOM，禁外部实体/DTD），
manifest 用自写的 `MiniJson`（`java.util.Properties` 之外的 key/value JSON 均可读，
但选了 JSON 以便嵌套结构）。

### 磁盘布局（集合根下）

```
sources/<sourceId>/
    original.epub          原始 EPUB —— 逐字节复制，一个字节不改（SHA-256 记在 manifest）
    manifest.json          章节结构 + 资源清单 + 锚点 + 导入告警 + 元信息
    pages/<chapter>.xhtml  EPUB 解出的页面（扁平化），资源引用重写为 ../assets/...
    assets/                 CSS / 图片 / SVG / 字体 / 其它资源，保留 EPUB 内部目录结构
```

### 原文与学习内容分离（用户最重要的设计）

**决定：Topic 正文只写一个引用标记，不复制原文。** 例如：

```html
<div data-sm-source="src1/ch2" data-sm-page="pages/ch2.xhtml"></div>
```

理由：

1. SuperMemo 的正文走 Text 注册表 / `elements/<slot>.HTM`，是它自己的富文本格式。
   把整章 XHTML 塞进去等于做一次**有损再序列化**（CSS、脚注、字体、表格宽度全丢），
   正是用户明令禁止的「把整本书压成简化 HTML」。
2. 原文页已经是 `sources/<id>/pages/*.xhtml`，阅读器按 `data-sm-source` 直接加载它，
   同一个文件既给 JCEF 渲染、又给摘录定位，不存在第二份真相。
3. 关联用 `SourceAnchor`（chapterId + 码点区间 + CFI + slot）落在 manifest.json，
   原文库可以整体搬走/重导入，Topic 仍能找回位置。

`importChapterAsTopic` 同时写一条 `start=0,end=0` 的锚点，所以**建完 Topic 立刻
`anchorOf(slot)` 就能查回**；后续精确摘录用 `bindAnchor` 覆盖同一个 slot。

### 章节 / 小节都能成为独立 Topic

- **章节**（spine 文件）：`importChapterAsTopic(sourceId, chapterId, parentSlot)`，
  或 `importEpub(splitDepth=...)` 批量建。
- **小节**（目录里同一 XHTML 内的 `#fragment`，如 `ch3.xhtml#s1`）：
  - EPUB3 nav / EPUB2 NCX 的每个条目都保存在 manifest 的 `toc` 里
    （`title / chapterId / fragment / depth / cfi`）；
  - `SourceLibraryImpl.tocOf(sourceId)` 读出来；
  - `importTocNodeAsTopic(sourceId, tocIndex, parentSlot)` 建独立 Topic，
    正文标记为 `<div data-sm-source="src1/ch3#s1" ...>`，锚点仍归到所属章节。
  - 注意：章节列表 `SourceDocument.chapters` 仍严格按 spine（不会把小节塞成假章节），
    小节是 manifest `toc` 里的额外层级，二者不冲突。

### Manifest 格式（最小 JSON）

```json
{
  "format": 1,
  "sourceId": "src1",
  "kind": "EPUB",
  "originalName": "book.epub",
  "title": "书名",
  "assetCount": 2,
  "assetBytes": 1234,
  "removed": false,
  "warnings": ["..."],
  "chapters": [
    {"id":"ch1","title":"第一章","renderPath":"pages/ch1.xhtml","depth":0,
     "cfi":"epubcfi(/6/2!)","topicSlot":12}
  ],
  "anchors": [
    {"chapterId":"ch1","start":10,"end":20,"slot":12,"cfi":"epubcfi(/6/2!/4/2)"}
  ],
  "assets": [
    {"path":"Images/a.png","bytes":16,"mediaType":"image/png","category":"image"}
  ],
  "pages": [ {"page":"pages/ch1.xhtml","src":"OEBPS/ch1.xhtml"} ],
  "toc": [
    {"title":"第一章","chapterId":"ch1","fragment":"","depth":0,
     "cfi":"epubcfi(/6/2!)","topicSlot":0},
    {"title":"3.1 小节","chapterId":"ch3","fragment":"s1","depth":1,
     "cfi":"epubcfi(/6/6!)","topicSlot":14}
  ],
  "extra": {"importer":"EpubImporterImpl","epubVersion":"3.0","tocSource":"nav",
            "fixedLayout":"false","originalFile":"original.epub","sha256":"..."}
}
```

写 manifest 时先写 `manifest.json.tmp` 再改名（Windows 下改名冲突时回退到
`copyTo(overwrite)`），避免半写状态。

---

## 2. EPUB 2 与 EPUB 3 的差异处理

| 点 | EPUB 3 | EPUB 2 | 实现 |
| --- | --- | --- | --- |
| 包版本 | `package version="3.0"` | `version="2.0"` | `EpubParser` 读 `version`，返回给 manifest 的 `extra.epubVersion` |
| 目录 | manifest `properties="nav"` 的 XHTML，`<nav epub:type="toc">` | `<spine toc="ncxId">` → `.ncx` 的 `<navMap><navPoint>` | 版本 3 优先 nav；否则能拿到 NCX 就用 NCX；都没有再试 nav |
| 目录层级 | 嵌套 `<ol><li>` 递归，depth 从 0 | 嵌套 `<navPoint>` 递归，depth 从 0 | 同一套 `SourceChapter.depth`；章节标题按「第一个命中该文件的目录项」取 |
| 章节顺序 | `<spine><itemref idref>` | 同左 | 只用 spine 顺序；非 XHTML 的 spine 项保留资源并 warning，不硬塞成章节 |
| 固定版式 | `<meta property="rendition:layout">pre-paginated</meta>` | `<meta name="fixed-layout" content="true">` / `book-type=comic` | 统一识别成 `warnings` 里的「固定版式（pre-paginated）」 |
| 封皮/脚本 | `properties="cover-image"` | `<meta name="cover">` | 都按普通资源原样保存，不丢 |
| 导航 CFI | 有 | 无（NCX 无 CFI） | 章节 CFI 用 spine 近似值 `epubcfi(/6/<2n>!)`，精确到段的 CFI 留给 J-bridge |

编码：`TextCodec` 处理 UTF-8 / UTF-16LE / UTF-16BE BOM；无 BOM 时看 XML 声明的
`encoding`，再退 UTF-8。页面按**原编码**写回并保留 BOM（UTF-16 样本有测试）。

---

## 3. 明确提示 / 降级 / 已知限制（不静默）

| 情况 | 行为 |
| --- | --- |
| `META-INF/encryption.xml` 是 DRM（非字体混淆） | **导入失败**，`lastError`/`validate()` 明确写「此书有 DRM，无法导入（原因）」；不留下半成品目录 |
| `META-INF/rights.xml` / `sinf.xml`（Adobe DRM） | 同上，直接拒绝 |
| encryption.xml 仅字体混淆（IDPF/Adobe 字体算法） | 不当 DRM，继续导入；`warnings` 说明字体可能不生效 |
| 缺失资源（页面引用了但 ZIP 里没有） | `warnings` 记「页面引用了缺失资源：X」；页面保留原引用（浏览器显式 404，不伪造） |
| 固定版式 | `warnings` 标注；按原样渲染，不重排 |
| 远程资源（`http(s)://` 的 manifest item） | 不下载，`warnings` 说明；不静默丢弃（清单里仍有记录） |
| 未知二进制 / 音视频 | 原样保留到 assets/，`warnings` 说明当前不保证渲染/播放 |
| spine 里的非 XHTML 资源 | 原样保留 + `warnings`，不作为章节 |
| 不支持的原文格式（Markdown/纯文本） | `importSource` 返回 null，`lastError` 明确「不支持的原文格式」 |
| CSS 内的 `url(...)` | 因 assets 保留原目录结构，**不需要重写**；CSS 文件一字不改 |
| 页面内 `<script>` 里的 URL 文本 | `url(...)` 重写会顺手处理，可能误碰到脚本字符串（罕见；EPUB 正文一般无脚本） |
| 精确 CFI | 只给章节起点近似 CFI；段落/字符级 CFI 需浏览器侧生成（J-bridge） |
| 固定版式的两页展开/流式阅读 | 只识别 + 原样渲染，未做分页适配 |
| 字体混淆解混淆 | 未做（需要算法+密钥）；原样保留并提示 |

---

## 4. `SourceLibrary` 给 HTML 模块的接口

**实现类**：`com.supermemo.source.SourceLibraryImpl`

**构造签名**：

```kotlin
class SourceLibraryImpl(
    val collectionRoot: File,
    var writer: CollectionWriter? = null
) : SourceLibrary, SourceRegistrar
```

- `collectionRoot`：集合根目录（与 `CollectionStore.root` 相同）。
- `writer`：建 Topic 用的事务入口；为空时 `importChapterAsTopic` 返回 null + `lastError`。
- 额外实现 `com.supermemo.source.SourceRegistrar`（**不是契约**，供 HTML 高保真导入登记）：

```kotlin
interface SourceRegistrar {
    fun allocateSourceId(): String
    fun sourceDir(sourceId: String): File
    fun registerSource(
        kind: SourceKind,
        originalFile: File,
        sourceId: String? = null,
        title: String = originalFile.nameWithoutExtension,
        chapters: List<SourceChapter>,
        assets: List<SourceAsset>? = null,      // null → 扫描 assets/ 得到真实清单
        pages: List<SourcePage> = emptyList(),  // 仅溯源记录
        warnings: List<String> = emptyList(),
        extra: Map<String, String> = emptyMap()
    ): SourceDocument?
}
```

`SourceLibraryImpl` 还提供：

- `lastError: String?`（最近一次失败原因）
- `tocOf(sourceId): List<SourceTocNode>`（目录节点，含小节）
- `importTocNodeAsTopic(sourceId, tocIndex, parentSlot): Int?`（小节 → 独立 Topic）
- `detectKind(file): SourceKind`（companion）
- `sha256(file): String`（companion）
- `importSource(file, kind=null)` 的 HTML 分支做「最小可用」落地：复制原文件、
  页面放 `pages/ch1.html`、同目录相对资源复制到 `assets/` 并改写引用；外链只 warning。
  **高保真 HTML 导入应走 `registerSource`**：自己写 `pages/` + `assets/`，再登记。

### HTML 模块注意（重要）

`sources()` / `source(id)` / `anchorOf` / `verify()` 全部以 `sources/<id>/manifest.json`
为准。`importSource` 之后再自行改 pages/assets、只把 `copy(chapters=...)` 返回给调用方，
**不会持久化**（后续 `source(id)` 读回旧 manifest，`verify()` 还会报数量不符）。
正确顺序：`allocateSourceId()` → 自己写 `sourceDir(id)/pages|assets` → `registerSource(...)`。

---

## 5. 测试

`EpubTest`（12 个测试，全绿）覆盖：

1. EPUB3 inspect：3 章、spine 顺序、nav 嵌套 depth `[0,1,0]`、css+png 统计
2. EPUB3 导入：页面/资源落地、CSS 原样、引用重写、页面间链接扁平化
3. 原文件逐字节（`original.epub` 的 SHA-256 == 源文件）
4. 相对路径 `../Images/a.png` → `assets/Images/a.png`（含子目录页面 `../../Images`）
5. DRM：`validate`/`lastError` 明确报错、`inspect`/`importSource` 失败、无半成品目录
6. 缺失图片：`warnings` 记录、导入不崩、原引用保留、`verify()` 不误报
7. `importChapterAsTopic`：Topic 正文是引用标记（不含原文）、`anchorOf` 可查回、
   `bindAnchor` 覆盖、`slotsOfSource`、错误章节明确失败
7b. `tocOf` + `importTocNodeAsTopic`：小节（`ch3.xhtml#s1`）建成独立 Topic、
   正文带 `#fragment`、锚点归到所属章节、章节列表仍是 3 章
8. `verify()`：正常为空；删资源报错；恢复后为空；删原文件报错
9. UTF-16LE BOM 页面：解析正确、BOM 保留、引用仍重写
10. 固定版式：`warnings` + `validate` 标注
11. `splitDepth`：0 只建顶层章；-1 全建且子章挂在父章 Topic 下
12. EPUB2：NCX 目录 + 层级 + 导入
13. `importSource` 类型识别：HTML 单章、资源本地化；Markdown 明确拒绝

测试工程路径（同目录 `run-tests.ps1` 末尾追加一行）：

```
'com.supermemo.source.EpubTest'
```

### 运行结果

- `gradle compileKotlin`：BUILD SUCCESSFUL
- `gradle compileTestKotlin`：BUILD SUCCESSFUL
- 单独跑 `EpubTest`：`OK (12 tests)`
- 全量 `run-tests.ps1`：`===== TOTAL: 497 passed / 0 failed =====`
  - 迁移基线 474 项**未退化**；
  - 另 23 项来自本阶段新模块：`source.HtmlImportTest` 11 + `source.EpubTest` 12。

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin
& $g compileKotlin --no-daemon --offline '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1
```

---

## 6. 接线建议（给 lead）

```kotlin
val lib = SourceLibraryImpl(collectionRoot = File(collectionRoot), writer = collectionStore)
val importer = EpubImporterImpl(lib)          // 或 EpubImporterImpl(collectionRoot, writer)

val doc = importer.inspect(File("book.epub")) // 只解析，不落盘
if (doc == null) show(importer.lastError)     // DRM/结构错误在这里有明确原因

val imported = importer.importEpub(File("book.epub"), parentSlot = 0, splitDepth = 0)
// splitDepth = 0 只建顶层章；-1 全部
```

注意：
- 建 Topic 必须在 UI 线程的同一个 `CollectionWriter` 事务里（`SourceLibraryImpl.writer`）。
- `importEpub` 成功但未绑定 writer 时，原文/页面仍完整落地，只是不建 Topic：
  原因在 `EpubImporterImpl.lastDiagnostics`。
- 阅读器打开原文页：`sources/<sourceId>/<chapter.renderPath>`（相对集合根）。
- 高亮/摘录定位：`anchorOf(slot)` 拿 `chapterId + startCodepoint/endCodepoint`，
  页面在 `pages/<...>`；浏览器侧 DOM Range ↔ 码点换算由 J-bridge 负责。
- 小节级增量阅读：`lib.tocOf(sourceId)` 枚举目录（含 `#fragment`），
  `lib.importTocNodeAsTopic(sourceId, index, parentSlot)` 把小节建成独立 Topic。
- DRM/结构失败：`SourceLibraryImpl.lastError`、`EpubImporterImpl.lastError` /
  `lastDiagnostics` 有明确中文原因，UI 直接展示即可。
