package com.supermemo.core

/**
 * ═══════════════════════════════════════════════════════════════
 *  契约扩展 5 —— 高保真阅读架构（JCEF + EPUB）
 * ═══════════════════════════════════════════════════════════════
 *
 * 背景（用户 2026-12-04 的架构要求）：
 *   「这次应该升级的是整个文档处理架构，而不仅仅是阅读界面。」
 *
 *   原方案：HtmlBlocks.kt 自解析 HTML + Compose 文本组件渲染
 *   新方案：JCEF（Chromium）渲染 + EPUB 独立解析模块 + 原文/学习内容分离
 *
 * 三个原则：
 *   1. **原文不转换**：导入 EPUB/HTML 时完整保存原文件与资源，不压成一堆简化 HTML
 *   2. **双后端可切换**：JCEF 高保真 / 纯文本降级；为 Android WebView 预留同一接口
 *   3. **偏移口径必须验证**：浏览器 UTF-16 ↔ Kotlin Unicode 码点，不允许摘录错位
 *
 * 模块分工：
 *   lead      → 本契约 + JCEF 核心（线程模型/桥/IME）+ 集成验证
 *   J-html    → HTML 高保真导入（资源本地化）
 *   J-epub    → EPUB 容器解析 + 章节化
 *   J-bridge  → DOM Range ↔ 码点偏移 + 高亮持久化 + 原文定位
 */

// ══════════════════════════════════════════════════════════════
// 1. 阅读后端抽象（为 Android WebView 预留）
// ══════════════════════════════════════════════════════════════

enum class ReaderBackendKind {
    /** JCEF / Chromium（桌面） */
    CHROMIUM,
    /** Android WebView（未来） */
    ANDROID_WEBVIEW,
    /** 纯 Compose 文本（降级：无 WebView 环境） */
    PLAIN_TEXT
}

/** 阅读区里可用的能力，UI 按这个决定按钮是否可点 */
data class ReaderCapabilities(
    val richRendering: Boolean,      // 能渲染 CSS/表格/公式
    val editing: Boolean,            // 支持所见即所得编辑
    val selection: Boolean,          // 支持精确选区
    val highlight: Boolean,          // 支持高亮持久化
    val images: Boolean,
    val math: Boolean,               // MathML / MathJax
    val footnotes: Boolean,          // 脚注跳转
    val epub: Boolean
)

/** 从浏览器回传的选区（DOM Range 侧的原始信息） */
data class DomSelection(
    /** 选中的纯文本 */
    val text: String,
    /** 以「码点」计的起始偏移（已由 JS 转换，与 Kotlin Extractor 同口径） */
    val startCodepoint: Int,
    /** 结束偏移（不含） */
    val endCodepoint: Int,
    /** 选区的 HTML 片段（保留格式：图片/公式/链接） */
    val html: String,
    /** 起点节点的 DOM 路径，如 "0/2/1"（body 起的子节点索引链） */
    val startNodePath: String,
    /** 起点在节点内的字符偏移（DOM 侧，UTF-16） */
    val startOffsetInNode: Int,
    /** EPUB 的 CFI（非 EPUB 时为空） */
    val cfi: String = ""
)

/** 要写回页面的高亮 */
data class HighlightMark(
    val startCodepoint: Int,
    val endCodepoint: Int,
    /** 颜色，如 "yellow" / "#ffd54f" */
    val color: String,
    /** 归属的元素槽位（哪条摘录/挖空产生的高亮） */
    val ownerSlot: Int = 0
)

/**
 * 阅读后端。桌面用 JCEF 实现，未来 Android 用 WebView 实现，同一套接口。
 */
interface ReaderBackend {
    val kind: ReaderBackendKind
    val capabilities: ReaderCapabilities

    /**
     * 加载一份文档。
     *
     * @param docId 文档标识（用于关联原文、阅读点、高亮）
     * @param source 本地文件 URI（`file:///...`）或内联 HTML
     * @param baseDir 资源根（CSS/图片/字体的相对路径基准）
     */
    fun load(docId: String, source: String, baseDir: String?)

    /** 当前文档 id（没加载时为空） */
    val currentDocId: String?

    /** 执行一段 JS 并拿回结果（必须内部保证线程正确） */
    fun evaluate(script: String, onResult: (String?) -> Unit)

    /** 把选区换算成 SuperMemo 的码点偏移（含验证） */
    fun selectionToOffsets(sel: DomSelection): SelectionOffsets

    /** 高亮：写入页面 */
    fun applyHighlights(marks: List<HighlightMark>)

    /** 高亮：从页面清除（切元素/重载前调用） */
    fun clearHighlights()

    /** 滚动到某个码点偏移（返回原文位置用） */
    fun scrollToCodepoint(offset: Int)

    /** 释放资源 */
    fun dispose()
}

/** 验证过的偏移换算结果 */
data class SelectionOffsets(
    /** SuperMemo 口径的起始码点 */
    val startChar: Int,
    /** 结束码点（不含） */
    val endChar: Int,
    /** 选中的纯文本 */
    val text: String,
    /** 是否通过一致性校验（JS 侧切片 == Kotlin 侧切片） */
    val verified: Boolean,
    /** 校验失败时的说明 */
    val warning: String = ""
)

// ══════════════════════════════════════════════════════════════
// 2. 原文文档管理（EPUB / HTML 原文件完整保存）
// ══════════════════════════════════════════════════════════════

enum class SourceKind {
    HTML,
    EPUB,
    MARKDOWN,
    PLAIN,
    /** PDF：原文件整份保留，阅读时由 PDF.js **按需渲染**页面，不预转图片 */
    PDF,
    /** 单张图片（JPG / PNG / WebP）：原文件整份保留 */
    IMAGE
}

/**
 * 一份「原文」—— 用户导入的原始文档，**不做有损转换**。
 *
 * 存放布局（集合目录下）：
 * ```
 * sources/<sourceId>/
 *     original.<ext>        原始文件（EPUB 原封不动，HTML 原样）
 *     manifest.json         资源清单 + 章节结构 + 与元素的关联
 *     pages/                渲染用的解包页面（EPUB 解出的 XHTML）
 *     assets/               CSS / 图片 / SVG / 字体
 * ```
 */
data class SourceDocument(
    val sourceId: String,
    val kind: SourceKind,
    /** 原始文件名 */
    val originalName: String,
    /** 原始文件绝对路径（保留不动的那个） */
    val originalPath: String,
    /** 标题 */
    val title: String,
    /** 章节（HTML 只有一章；EPUB 按 spine 拆） */
    val chapters: List<SourceChapter>,
    /** 资源统计 */
    val assetCount: Int,
    val assetBytes: Long,
    /** 导入时的告警（缺失资源、DRM、不支持的格式） */
    val warnings: List<String>
)

data class SourceChapter(
    /** 章节在 source 内的标识（EPUB 用 manifest item id 或文件名） */
    val id: String,
    /** 章节标题（来自 NCX/nav 或 h1） */
    val title: String,
    /** 渲染用的本地文件路径（pages/ 下） */
    val renderPath: String,
    /** 层级深度（0 = 顶层章） */
    val depth: Int,
    /** EPUB CFI 起点（非 EPUB 为空） */
    val cfi: String = "",
    /** 对应到学习元素（导入成 Topic 后回填） */
    val topicSlot: Int = 0
)

/** 原文 <-> 学习元素的关联 */
data class SourceAnchor(
    val sourceId: String,
    val chapterId: String,
    /** 在章节内的起始码点 */
    val startCodepoint: Int,
    val endCodepoint: Int,
    /** 归属元素槽位 */
    val slot: Int,
    /** EPUB CFI（非 EPUB 为空） */
    val cfi: String = ""
)

/** 原文库的持久化与管理 */
interface SourceLibrary {
    /** 导入一份原文（复制原文件 + 解包资源 + 写 manifest），返回描述 */
    fun importSource(file: java.io.File, kind: SourceKind? = null): SourceDocument?

    /** 列出已导入的原文 */
    fun sources(): List<SourceDocument>

    fun source(sourceId: String): SourceDocument?

    /** 把某个章节建成 Topic 元素，返回新槽位 */
    fun importChapterAsTopic(sourceId: String, chapterId: String, parentSlot: Int): Int?

    /** 记录「这个元素摘录自原文的哪个位置」 */
    fun bindAnchor(anchor: SourceAnchor)

    /** 查某个元素的原文来源 */
    fun anchorOf(slot: Int): SourceAnchor?

    /** 查某份原文里都有哪些元素 */
    fun slotsOfSource(sourceId: String): List<Int>

    /** 删除原文（**不影响** 已摘录的元素） */
    fun removeSource(sourceId: String, deleteFiles: Boolean = false): Boolean

    /** 完整性检查：原文件在不在、资源缺不缺 */
    fun verify(): List<String>
}

// ══════════════════════════════════════════════════════════════
// 3. HTML / EPUB 导入的公共结果
// ══════════════════════════════════════════════════════════════

/** 资源本地化的结果 */
data class AssetLocalizeReport(
    val ok: Boolean,
    /** 成功下载/复制的资源数 */
    val localized: Int,
    /** 已内联的（data: URI、style 里的 background-image） */
    val inlined: Int,
    /** 失败的资源（URL → 原因） */
    val failed: Map<String, String>,
    /** 缺失的引用（页面引用了但拿不到） */
    val missing: List<String>,
    /** 输出目录 */
    val outputDir: String,
    val messages: List<String>
)

/** HTML 高保真导入 */
interface HtmlSourceImporter {
    /**
     * 把一个网页（URL 或本地文件）完整落地：
     *   下载 HTML → 解析所有资源引用 → 本地化 CSS/图片/SVG/字体 → 重写引用 → 写 pages/
     *
     * @param sanitize false = 原版排版模式（一字不改）；true = 正文净化模式（另存副本）
     */
    fun importHtml(
        urlOrPath: String,
        parentSlot: Int,
        sanitize: Boolean = false,
        downloadImages: Boolean = true
    ): SourceDocument?

    /** 只做资源本地化，不建元素（给预览用） */
    fun previewAssets(urlOrPath: String): AssetLocalizeReport
}

/** EPUB 解析 */
interface EpubImporter {
    /** 解析 EPUB 容器，返回章节结构（不建元素） */
    fun inspect(epubFile: java.io.File): SourceDocument?

    /**
     * 导入 EPUB：原文件完整保存 + 解包资源 + 按章节建 Topic
     *
     * @param splitDepth 拆到第几层（0 = 只拆顶层章；-1 = 全部叶子节点）
     */
    fun importEpub(
        epubFile: java.io.File,
        parentSlot: Int,
        splitDepth: Int = 0
    ): SourceDocument?

    /** 校验 EPUB 结构（EPUB 2 与 3 都要支持） */
    fun validate(epubFile: java.io.File): List<String>
}
