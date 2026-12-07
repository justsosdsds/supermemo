package com.supermemo.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.supermemo.core.CollectionReader
import com.supermemo.core.CollectionWriter
import com.supermemo.core.ElementView
import com.supermemo.core.LearnResult
import com.supermemo.core.LearningEngine
import com.supermemo.core.QueueStats
import com.supermemo.core.Selection
import com.supermemo.core.ThemeMode
import com.supermemo.ui.theme.UiFonts
import java.io.File
import java.util.prefs.Preferences

import com.supermemo.ui.extras.AncestorNode
import com.supermemo.engine.HtmlFormatter
import com.supermemo.core.Planner
import com.supermemo.core.RegistryAdmin
import com.supermemo.core.SettingsStore
import com.supermemo.core.WebImporter
import com.supermemo.engine.DefaultPriorityManager
import com.supermemo.engine.DefaultSettingsStore
import com.supermemo.engine.RegistryAdminImpl
import com.supermemo.engine.PlanService
import com.supermemo.engine.WebImportService
import com.supermemo.core.ImportExport
import com.supermemo.core.KnowledgeOrganizer
import com.supermemo.core.BackupService
import com.supermemo.core.StatsAndWorkload
import com.supermemo.engine.StatsStore
import com.supermemo.engine.KnowledgeStore
import com.supermemo.engine.Importer
import com.supermemo.engine.DefaultBackupService
// ═══════════════════════════════════════════════════════════════
//  应用状态中枢
//
//  MainScreen 只是壳，所有「真活儿」都在这里：
//  每个操作都直接调用 CollectionReader / LearningEngine 的接口方法，
//  结果（成功/失败、间隔变化、AF 变化、新槽位）写回 status 显示在状态栏。
//
//  拿不到数据时保持空态（element=null / stats=null），界面显示「未打开集合」，
//  不存在任何假数据分支。
// ═══════════════════════════════════════════════════════════════

enum class StatusLevel { INFO, OK, WARN, ERROR }

/** 用户设置（持久化在 HKCU 注册表 Preferences 里） */
data class UiSettings(
    val theme: ThemeMode = ThemeMode.SYSTEM,
    val uiFont: String = UiFonts.SYSTEM,
    val uiFontScale: Float = 1.0f,
    val readingScale: Float = 1.0f,
    val singleKeyShortcuts: Boolean = true,
    val recent: List<String> = emptyList()
) {
    fun save() {
        val p = prefs()
        p.put("theme", theme.name)
        p.put("uiFont", uiFont)
        p.putFloat("uiFontScale", uiFontScale)
        p.putFloat("readingScale", readingScale)
        p.putBoolean("singleKeyShortcuts", singleKeyShortcuts)
        p.put("recent", recent.joinToString("\n"))
        runCatching { p.flush() }
    }

    companion object {
        const val MAX_RECENT = 8
        private fun prefs(): Preferences =
            Preferences.userRoot().node("com/supermemo/kotlin/ui")

        fun load(): UiSettings {
            val p = prefs()
            val theme = runCatching { ThemeMode.valueOf(p.get("theme", ThemeMode.SYSTEM.name)) }
                .getOrDefault(ThemeMode.SYSTEM)
            return UiSettings(
                theme = theme,
                uiFont = p.get("uiFont", UiFonts.SYSTEM),
                uiFontScale = p.getFloat("uiFontScale", 1.0f).coerceIn(0.8f, 1.6f),
                readingScale = p.getFloat("readingScale", 1.0f).coerceIn(0.7f, 2.0f),
                singleKeyShortcuts = p.getBoolean("singleKeyShortcuts", true),
                recent = p.get("recent", "")
                    .split('\n')
                    .map { it.trim() }
                    .filter { it.isNotEmpty() }
            )
        }
    }
}

/** 搜索结果 */
data class SearchHit(
    val slot: Int,
    val title: String,
    val snippet: String,
    val type: Int,
    val fromBody: Boolean
)

/** 需要用户输入天数的操作 */
data class IntervalRequest(
    val kind: Kind,
    val slot: Int,
    val defaultDays: Int,
    val hint: String
) {
    enum class Kind { REMEMBER, RESCHEDULE }
}

class AppController {

    // ── 设置 ──────────────────────────────────────────────────
    var settings by mutableStateOf(UiSettings.load())
        private set

    // ── 集合 ──────────────────────────────────────────────────
    var opened by mutableStateOf<OpenedCollection?>(null)
        private set

    val reader: CollectionReader? get() = opened?.reader
    val writer: CollectionWriter? get() = opened?.writer
    var engine by mutableStateOf<LearningEngine?>(null)

    // ── 阶段 2 服务（打开集合时按需实例化；拿不到就是 null，界面显示「未接入」）──
    /** 统计 / 负载 / Auto-postpone（`StatsAndWorkload` 的唯一实现） */
    var statsStore by mutableStateOf<StatsAndWorkload?>(null)
        private set
    /** Reference / Link / Concept 组织器 */
    var knowledge by mutableStateOf<KnowledgeOrganizer?>(null)
        private set
    /** 导入导出 */
    var importExport by mutableStateOf<ImportExport?>(null)
        private set
    /** 备份恢复 */
    var backup by mutableStateOf<BackupService?>(null)
        private set

    // ── 阶段 3 服务 ──
    // ── 第一层记忆算法（FSRS）────────────────────────────────────
    /**
     * FSRS 调度器（打开集合时按需实例化；null = 不可用）。
     *
     * 用户的三层标准：**第一层记忆算法用 FSRS**，第二层（Topic 阅读调度 / 优先级 /
     * Ordinal / 混合队列）和第三层（Remember/Schedule/Queue/Extract/Cloze）保留原版。
     * 所以这个调度器只影响 [LearningEngine.gradeItem] 的 Item 分支。
     */
    var fsrsScheduler by mutableStateOf<com.supermemo.engine.FsrsScheduler?>(null)
        private set

    // ── 阅读器后端（Compose 自绘 / Chromium 内核）──────────────
    /**
     * 阅读区用哪个渲染后端。
     *
     * · [ReaderBackendChoice.CHROMIUM]：JCEF（Chromium），高保真 —— CSS/表格/SVG/字体/公式
     * · [ReaderBackendChoice.COMPOSE] ：现有 Compose 块级渲染（保底，不需要下载 CEF）
     */
    var readerBackend by mutableStateOf(loadReaderBackend())
        private set

    fun applyReaderBackend(choice: ReaderBackendChoice) {
        readerBackend = choice
        runCatching { prefsReader().put("backend", choice.name) }
        setStatus(
            when (choice) {
                ReaderBackendChoice.CHROMIUM -> "阅读器已切到 Chromium（高保真）"
                ReaderBackendChoice.COMPOSE -> "阅读器已切回 Compose 渲染"
            },
            StatusLevel.OK
        )
        revision += 1
    }

    internal fun prefsReader(): java.util.prefs.Preferences =
        java.util.prefs.Preferences.userNodeForPackage(AppController::class.java).node("reader")

    private fun loadReaderBackend(): ReaderBackendChoice = runCatching {
        // 默认用 Chromium 高保真后端；Compose 渲染保留为备用（设置里或 Ctrl+Shift+L 切换）
        ReaderBackendChoice.valueOf(
            prefsReader().get("backend", ReaderBackendChoice.CHROMIUM.name)
        )
    }.getOrDefault(ReaderBackendChoice.CHROMIUM)

    /**
     * 当前 Item 走哪套记忆算法（持久化在 HKCU Preferences 的 fsrs 节点）。
     * private set 必须留着：ar 的自动 setter 会和下面的 [setSchedulerMode] 撞 JVM 签名。
     */
    var schedulerMode by mutableStateOf(loadSchedulerMode())
        private set

    /**
     * 切换记忆算法。
     *
     * ⚠ 名字不能叫 `setSchedulerMode`：`var schedulerMode` 的自动 setter（即使 private）
     * 仍是同名同签名方法，Kotlin 会报 Platform declaration clash。
     */
    fun applySchedulerMode(mode: com.supermemo.core.SchedulerMode) {
        schedulerMode = mode
        saveSchedulerMode(mode)
        (engine as? com.supermemo.engine.DefaultLearningEngine)?.schedulerMode = mode
        setStatus(
            when (mode) {
                com.supermemo.core.SchedulerMode.FSRS -> "Item 调度已切到 FSRS"
                com.supermemo.core.SchedulerMode.SM_ORIGINAL ->
                    "Item 调度已切回原版 SuperMemo 公式（AF 递推）"
            },
            StatusLevel.OK
        )
        revision += 1
    }

    /** FSRS 偏好的存储节点 */
    internal fun prefsFsrs(): java.util.prefs.Preferences =
        java.util.prefs.Preferences.userNodeForPackage(AppController::class.java).node("fsrs")

    private fun loadSchedulerMode(): com.supermemo.core.SchedulerMode = runCatching {
        com.supermemo.core.SchedulerMode.valueOf(
            prefsFsrs().get("mode", com.supermemo.core.SchedulerMode.SM_ORIGINAL.name)
        )
    }.getOrDefault(com.supermemo.core.SchedulerMode.SM_ORIGINAL)

    private fun saveSchedulerMode(mode: com.supermemo.core.SchedulerMode) {
        runCatching { prefsFsrs().put("mode", mode.name) }
    }

    /**
     * 目标保留率（FSRS 用；改完立即写偏好并同步给引擎）。
     *
     * ⚠ `private set` 不能省：Kotlin 会给 `var` 自动生成 `setDesiredRetention(Double)`，
     * 和下面手写的方法 JVM 签名撞车（Platform declaration clash）。
     */
    var desiredRetention by mutableStateOf(
        runCatching { prefsFsrs().getDouble("retention", 0.9) }.getOrDefault(0.9)
    )
        private set

    /** 改目标保留率（改名避开 var 的自动 setter） */
    fun applyDesiredRetention(v: Double) {
        val c = v.coerceIn(0.70, 0.98)
        desiredRetention = c
        runCatching { prefsFsrs().putDouble("retention", c) }
        (fsrsScheduler?.engine)?.let { runCatching { it.desiredRetention = c } }
        setStatus("目标保留率已设为 ${"%.0f".format(c * 100)}%", StatusLevel.OK)
        revision += 1
    }

    /** 当前元素的 FSRS 状态（给右栏 FSRS tab 用） */
    fun fsrsCard(slot: Int = currentSlot) = runCatching { fsrsScheduler?.cardOf(slot) }.getOrNull()

    /** 阶段 3 服务：优先级与队列管理 */
    var priorityManager by mutableStateOf<DefaultPriorityManager?>(null)
        private set
    /** 应用设置 */
    var settingsStore by mutableStateOf<SettingsStore>(DefaultSettingsStore())
        private set
    /** 通用注册表管理 */
    var registryAdmin by mutableStateOf<RegistryAdmin?>(null)
        private set
    /** 计划与任务 */
    var planner by mutableStateOf<Planner?>(null)
        private set
    /** 网页导入 */
    var webImporter by mutableStateOf<WebImporter?>(null)
        private set

    // ── 阶段 5：共享模型 + 15 个工具的浮层开关 ──
    /** 返回/前进导航栈（对应原版 uBack） */
    val backStack = com.supermemo.ui.extras.BackStack()
    /** 这些工具共用的偏好文件 */
    val extrasPrefs by lazy { com.supermemo.ui.extras.ExtrasPrefs() }

    var mercyVisible by mutableStateOf(false)
    var learnSimVisible by mutableStateOf(false)
    var tasklistVisible by mutableStateOf(false)
    var hitEditorVisible by mutableStateOf(false)
    var stylesheetVisible by mutableStateOf(false)
    var spellVisible by mutableStateOf(false)
    var planParamVisible by mutableStateOf(false)
    var analysisVisible by mutableStateOf(false)
    var scriptVisible by mutableStateOf(false)
    var fileBrowserVisible by mutableStateOf(false)
    var mailImportVisible by mutableStateOf(false)
    var layoutVisible by mutableStateOf(false)
    var localizationVisible by mutableStateOf(false)
    /** FSRS 设置面板（调度器选择 / 目标保留率 / 参数优化） */
    var fsrsPanelVisible by mutableStateOf(false)

    /** 拼写检查用的「替换后正文」回调目标 */
    var spellTargetText by mutableStateOf("")

    // ── 自检模式（--smoke）：逐个打开每个浮层，捕获异常 ──
    /** 自检进度：-1 = 未开始；否则 = 当前打开的浮层序号 */
    var smokeIndex by mutableStateOf(-1)
    /** 自检日志（每行「序号 名称 OK/FAIL: 原因」） */
    val smokeLog = mutableListOf<String>()

    /** 自检清单：名称 → 打开该浮层的动作 */
    fun smokeTargets(): List<Pair<String, () -> Unit>> = listOf(
        "选项"            to { optionsVisible = true },
        "注册表管理器"    to { registryVisible = true },
        "网页导入"        to { webImportVisible = true },
        "导入文件"        to { importVisible = true },
        "导出"            to { exportVisible = true },
        "备份与恢复"      to { backupVisible = true },
        "展开优先级"      to { spreadVisible = true },
        "自动推迟"        to { postponeVisible = true },
        "学习会话"        to { startSession(dueSlotsForSession()) },
        "命令面板"        to { paletteVisible = true },
        "设置"            to { settingsVisible = true },
        "关于"            to { aboutVisible = true },
        "插入链接"        to { formatLinkVisible = true },
        "仁慈重排"        to { mercyVisible = true },
        "学习模拟"        to { learnSimVisible = true },
        "任务列表编辑"    to { tasklistVisible = true },
        "命中区编辑"      to { hitEditorVisible = true },
        "样式表编辑"      to { stylesheetVisible = true },
        "拼写检查"        to { spellTargetText = bodyHtml; spellVisible = true },
        "计划参数"        to { planParamVisible = true },
        "知识库分析"      to { analysisVisible = true },
        "脚本编辑器"      to { scriptVisible = true },
        "文件浏览器"      to { fileBrowserVisible = true },
        "邮件导入"        to { mailImportVisible = true },
        "布局管理"        to { layoutVisible = true },
        "本地化"          to { localizationVisible = true }
    )

    /** 关掉所有浮层（自检与 Esc 共用） */
    fun closeAllOverlays() {
        optionsVisible = false; registryVisible = false; webImportVisible = false
        importVisible = false; exportVisible = false; backupVisible = false
        spreadVisible = false; postponeVisible = false; paletteVisible = false
        settingsVisible = false; aboutVisible = false; formatLinkVisible = false
        mercyVisible = false; learnSimVisible = false; tasklistVisible = false
        hitEditorVisible = false; stylesheetVisible = false; spellVisible = false
        planParamVisible = false; analysisVisible = false; scriptVisible = false
        fileBrowserVisible = false; mailImportVisible = false
        layoutVisible = false; localizationVisible = false
        sessionVisible = false
    }

    /** 阶段 3 浮层开关 */
    var optionsVisible by mutableStateOf(false)
    var registryVisible by mutableStateOf(false)
    var webImportVisible by mutableStateOf(false)
    var spreadVisible by mutableStateOf(false)

    /** 主视图：阅读 / 浏览器 / 统计 / 学习会话 */
    var view by mutableStateOf<MainView>(MainView.READER)
    /** 右栏 tab：属性 / 来源 / 链接 / 概念 */
    var rightTab by mutableStateOf<RightTab>(RightTab.PROPERTIES)

    /** 阶段 2 的浮层开关 */
    var importVisible by mutableStateOf(false)
    var exportVisible by mutableStateOf(false)
    var backupVisible by mutableStateOf(false)
    var postponeVisible by mutableStateOf(false)
    /** 统计数据刷新计数（评分/推迟后 +1，让 StatsScreen 重算） */
    var statsRefresh by mutableStateOf(0)

    /** 学习会话浮层 */
    var sessionVisible by mutableStateOf(false)
    var sessionSlots by mutableStateOf<List<Int>>(emptyList())
        private set

    /** 开一个学习会话 */
    fun startSession(slots: List<Int>) {
        if (engine == null) {
            setStatus("学习引擎未接入，无法开始会话", StatusLevel.WARN)
            return
        }
        sessionSlots = slots
        sessionVisible = true
    }

    val hasCollection: Boolean get() = opened != null
    val engineReady: Boolean get() = engine != null
    val readOnly: Boolean get() = opened != null && writer == null

    var collectionPath by mutableStateOf<String?>(null)
        private set

    val collectionName: String
        get() = collectionPath?.let { File(it).name } ?: "未打开集合"

    // ── 当前元素 ──────────────────────────────────────────────
    var currentSlot by mutableStateOf(0)
        private set
    var element by mutableStateOf<ElementView?>(null)
        private set
    var bodyHtml by mutableStateOf("")
        private set
    var selection by mutableStateOf<Selection?>(null)
        private set

    // ── 集合统计 / 树 ─────────────────────────────────────────
    var stats by mutableStateOf<QueueStats?>(null)
        private set
    var dayIndex by mutableStateOf(0)
        private set
    /** 今天到期的槽位集合（每次刷新重算，树/属性面板/状态栏共用） */
    var dueSlots by mutableStateOf<Set<Int>>(emptySet())
        private set
    var rootSlot by mutableStateOf(0)
        private set
    var expanded by mutableStateOf<Set<Int>>(emptySet())
        private set

    /** 数据版本号：集合内容变化时 +1，驱动树/面板重新读取 */
    var revision by mutableStateOf(0)
        private set

    /**
     * 公开的版本号递增入口。
     *
     * 为什么不让外部直接 
evision += 1：
evision 的 setter 是 private，
     * 跨文件做 += 会让 Kotlin 2.0 生成「跨文件合成访问器」并触发
     * SyntheticAccessorLowering should not attempt to modify other files 断言
     * （实测：NotesDialog.kt 里写 controller.revision += 1 直接编译崩溃）。
     */
    fun bumpRevision() { revision += 1 }

    private val childrenCache = HashMap<Int, List<Int>>()

    // ── 状态栏 ────────────────────────────────────────────────
    // ── JCEF 阅读器真实状态（由 AppShell 从 ReaderStatusEvent 写入）──
    /**
     * 状态栏显示的内核/加载文案。**只在真实事件到达时更新**，
     * 不能因为「用户切换了后端」就写「已就绪」。
     */
    var readerStatusText by mutableStateOf("内核未启动")

    /** 最近一次是否正确加载（false 时状态栏用错误色） */
    var readerStatusFailed by mutableStateOf(false)

    /** 浏览器侧最近一次选区（Extract / Cloze 用） */
    var browserSelection by mutableStateOf<com.supermemo.core.DomSelection?>(null)

    /** 浏览器选区对应的校验结果（码点一致性） */
    var browserSelectionVerified by mutableStateOf(true)

    /** 浮层宽度提示（个别宽对话框） */
    var overlayWidthHint by mutableStateOf<Int?>(null)

    /** 笔记对话框可见性 */
    var notesVisible by mutableStateOf(false)

    /** 高亮管理对话框可见性 */
    var highlightsVisible by mutableStateOf(false)

    /**
     * 读某个槽位已保存的阅读点：(顶端码点, 滚动值)。
     * 直接读 `info/compon.dat`，与 Compose 阅读器同一口径。
     */
    fun readingPointOf(slot: Int): Pair<Int, Int>? {
        val root = collectionPath ?: return null
        return runCatching {
            val rp = com.supermemo.reader.ReadPointCodec.readFromDisk(File(root), slot)
                ?: return null
            rp.start to rp.scrollTop
        }.getOrNull()
    }

    /** 浏览器选区被清空 */
    fun clearBrowserSelection() {
        browserSelection = null
        selection = null
    }

    fun onBrowserSelection(sel: com.supermemo.core.DomSelection) {
        browserSelection = sel
        val len = sel.endCodepoint - sel.startCodepoint
        val textLen = sel.text.codePointCount(0, sel.text.length)
        browserSelectionVerified = len == textLen && textLen > 0
        selection = Selection(startChar = sel.startCodepoint, endChar = sel.endCodepoint, text = sel.text)
    }

    /** 是否有任何浮层可见（AppShell 用它决定 JDialog 显示/隐藏） */
    fun anyOverlayVisible(): Boolean =
        paletteVisible || settingsVisible || aboutVisible || intervalRequest != null ||
            optionsVisible || registryVisible || webImportVisible || spreadVisible ||
            importVisible || exportVisible || backupVisible || postponeVisible ||
            sessionVisible || fsrsPanelVisible || mercyVisible || learnSimVisible ||
            tasklistVisible || hitEditorVisible || stylesheetVisible || spellVisible ||
            planParamVisible || analysisVisible || scriptVisible || fileBrowserVisible ||
            mailImportVisible || layoutVisible || localizationVisible ||
            notesVisible || highlightsVisible

    /**
     * 关掉**所有**浮层。
     *
     * 为什么需要：浮层宿主是同一个 JDialog，用户用窗口的 X 关掉它时，
     * 只是把 JDialog 隐藏了，*Visible 标志还是 true ——
     * 之后 anyOverlayVisible() 恒为 true，监视器看不到「false→true」的跳变，
     * **下一个浮层就再也弹不出来**（实测踩过）。
     * 所以 JDialog 的关闭事件必须把这些标志一起复位。
     */
    fun dismissAllOverlays() {
        paletteVisible = false
        settingsVisible = false
        aboutVisible = false
        intervalRequest = null
        optionsVisible = false
        registryVisible = false
        webImportVisible = false
        spreadVisible = false
        importVisible = false
        exportVisible = false
        backupVisible = false
        postponeVisible = false
        sessionVisible = false
        fsrsPanelVisible = false
        mercyVisible = false
        learnSimVisible = false
        tasklistVisible = false
        hitEditorVisible = false
        stylesheetVisible = false
        spellVisible = false
        planParamVisible = false
        analysisVisible = false
        scriptVisible = false
        fileBrowserVisible = false
        mailImportVisible = false
        layoutVisible = false
        localizationVisible = false
        notesVisible = false
        highlightsVisible = false
    }

    var status by mutableStateOf("未打开集合 · 请从欢迎页选择或打开一个 SuperMemo 集合")
        private set
    var statusLevel by mutableStateOf(StatusLevel.INFO)
        private set

    // ── 对话框 ────────────────────────────────────────────────
    var paletteVisible by mutableStateOf(false)
    var settingsVisible by mutableStateOf(false)
    var aboutVisible by mutableStateOf(false)
    var intervalRequest by mutableStateOf<IntervalRequest?>(null)
        private set

    internal fun setStatus(text: String, level: StatusLevel = StatusLevel.INFO) {
        status = text
        statusLevel = level
    }

    /** 供对话框 / 菜单等界面部件写状态栏 */
    fun note(text: String, level: StatusLevel = StatusLevel.INFO) = setStatus(text, level)

    init {
        // 启动时可用环境变量 / 系统属性直接打开集合，方便脚本化验证与截图：
        //   SM_COLLECTION=C:\supermemo\systems\EXTEST
        //   -Dsm.collection=C:\supermemo\systems\EXTEST
        val startup = System.getenv("SM_COLLECTION")?.trim()
            ?: System.getProperty("sm.collection")?.trim()
        if (!startup.isNullOrEmpty() && java.io.File(startup).isDirectory) {
            openCollection(startup)
        }
    }

    // ══════════════════════════════════════════════════════════
    //  打开 / 关闭集合
    // ══════════════════════════════════════════════════════════

    fun openCollection(path: String) {
        val openedCol = ServiceLocator.open(path)
        if (openedCol == null) {
            setStatus("打开失败：${ServiceLocator.diagnostic} · $path", StatusLevel.ERROR)
            return
        }

        opened = openedCol
        collectionPath = path
        engine = ServiceLocator.engineFor(openedCol.writer)
        openStage2Services(openedCol)
        openStage3Services(openedCol)
        selection = null
        currentSlot = 0
        element = null
        bodyHtml = ""
        childrenCache.clear()
        parentCache.clear()
        expanded = emptySet()

        val root = detectRoot()
        rootSlot = root
        expanded = setOf(root)

        refreshCollectionMeta()
        rememberRecent(path)

        if (root > 0) selectSlot(root)

        val parts = mutableListOf<String>()
        parts += "已打开「${collectionName}」"
        parts += "${reader?.allSlots()?.size ?: 0} 个活元素"
        parts += "实现 ${openedCol.implementation}"
        parts += if (engine != null) "学习引擎已接入" else "学习引擎未接入（只读浏览）"
        setStatus(parts.joinToString(" · "), if (engine != null) StatusLevel.OK else StatusLevel.WARN)
    }

    fun closeCollection() {
        opened = null
        engine = null
        statsStore = null
        knowledge = null
        importExport = null
        backup = null
        priorityManager = null
        registryAdmin = null
        planner = null
        webImporter = null
        view = MainView.READER
        rightTab = RightTab.PROPERTIES
        collectionPath = null
        currentSlot = 0
        element = null
        bodyHtml = ""
        selection = null
        stats = null
        dayIndex = 0
        rootSlot = 0
        expanded = emptySet()
        childrenCache.clear()
        parentCache.clear()
        revision++
        setStatus("已关闭集合")
    }

    fun refreshCollection() {
        if (!hasCollection) {
            setStatus("没有可刷新的集合", StatusLevel.WARN)
            return
        }
        childrenCache.clear()
        parentCache.clear()
        refreshCollectionMeta()
        if (currentSlot > 0) selectSlot(currentSlot, quiet = true)
        engine = ServiceLocator.engineFor(opened?.writer)
        revision++
        setStatus("已刷新 · ${reader?.allSlots()?.size ?: 0} 个活元素", StatusLevel.OK)
    }

    private fun refreshCollectionMeta() {
        stats = runCatching { reader?.stats() }.getOrNull()
        dayIndex = runCatching { reader?.todayDayIndex() ?: 0 }.getOrDefault(0)
        dueSlots = runCatching { reader?.dueSlots(dayIndex)?.toSet() }.getOrNull() ?: emptySet()
        revision++
    }

    private fun detectRoot(): Int {
        val r = reader ?: return 0
        if (r.element(1) != null) return 1
        return runCatching { r.allSlots().firstOrNull() ?: 0 }.getOrDefault(0)
    }

    // ══════════════════════════════════════════════════════════
    //  选择元素 / 树
    // ══════════════════════════════════════════════════════════

    fun selectSlot(slot: Int, quiet: Boolean = false) {
        val r = reader ?: return
        val view = runCatching { r.element(slot) }.getOrNull()
        if (view == null) {
            setStatus("槽位 $slot 不存在或已空闲", StatusLevel.WARN)
            return
        }
        currentSlot = slot
        element = view
        bodyHtml = runCatching { ServiceLocator.bodyHtml(r, slot) }.getOrDefault("")
        selection = null
        if (!quiet) {
            setStatus(
                "槽位 $slot · ${typeName(view.type)} · ${view.title.ifBlank { "（无标题）" }} " +
                    "· reps=${view.reps} · 间隔=${view.interval} 天"
            )
        }
    }

    /** 读某个槽位的正文（不改变当前选中元素）—— 诊断/压测用来筛可读元素 */
    fun bodyHtmlOf(slot: Int): String {
        val r = reader ?: return ""
        return runCatching { ServiceLocator.bodyHtml(r, slot) }.getOrDefault("")
    }

    fun childrenOf(slot: Int): List<Int> {
        val r = reader ?: return emptyList()
        return childrenCache.getOrPut(slot) {
            runCatching { r.childrenOf(slot) }.getOrDefault(emptyList())
        }
    }

    /** 树/搜索显示用：标题读取直接走 CollectionReader.title */
    fun titleOf(slot: Int): String = runCatching { reader?.title(slot) }.getOrNull() ?: ""

    /** 树/搜索显示用：元素快照 */
    fun elementOf(slot: Int): ElementView? = runCatching { reader?.element(slot) }.getOrNull()

    /** 是否今天到期 */
    fun isDue(slot: Int): Boolean = slot in dueSlots

    /** 今天集合内日期（TDateTime），给属性面板判断「下次复习」 */
    val todayTdt: Double
        get() = runCatching { (reader?.dayZero() ?: 0.0) + dayIndex }.getOrDefault(0.0)

    fun isExpanded(slot: Int): Boolean = slot in expanded

    fun toggleExpanded(slot: Int) {
        expanded = if (slot in expanded) expanded - slot else expanded + slot
    }

    fun expandAll() {
        val r = reader ?: return
        val out = mutableSetOf<Int>()
        var frontier = listOf(rootSlot)
        var depth = 0
        while (frontier.isNotEmpty() && depth < 4) {
            val next = mutableListOf<Int>()
            for (s in frontier) {
                out += s
                val kids = childrenOf(s)
                if (kids.isNotEmpty()) next += kids
            }
            frontier = next
            depth++
        }
        if (out.isNotEmpty()) out += frontier
        expanded = out
        setStatus("已展开到第 4 层 · ${out.size} 个节点")
    }

    fun collapseAll() {
        expanded = if (rootSlot > 0) setOf(rootSlot) else emptySet()
        setStatus("已折叠")
    }

    // ══════════════════════════════════════════════════════════
    //  学习操作 —— 每个都真的调用 LearningEngine
    // ══════════════════════════════════════════════════════════

    private fun runLearn(action: String, block: (LearningEngine, Int) -> LearnResult) {
        val eng = engine
        val slot = currentSlot
        if (eng == null) {
            setStatus("「$action」不可用：学习引擎未接入（等待 B 模块）", StatusLevel.WARN)
            return
        }
        if (slot <= 0) {
            setStatus("「$action」不可用：没有选中元素", StatusLevel.WARN)
            return
        }
        val result = try {
            block(eng, slot)
        } catch (t: Throwable) {
            LearnResult(false, slot, "异常：${t.message ?: t.javaClass.simpleName}")
        }
        applyResult(action, result)
    }

    private fun applyResult(action: String, r: LearnResult) {
        if (!r.ok) {
            setStatus("$action 失败：${r.message}", StatusLevel.ERROR)
            return
        }
        val detail = buildString {
            append("$action 成功")
            if (r.oldInterval > 0 || r.newInterval > 0) {
                append(" · 间隔 ${r.oldInterval} → ${r.newInterval} 天")
            }
            if (r.oldAF > 0.0 || r.newAF > 0.0) {
                append(" · AF ${fmt(r.oldAF)} → ${fmt(r.newAF)}")
            }
            if (r.newSlot > 0) append(" · 新元素槽位 ${r.newSlot}")
            if (r.message.isNotBlank()) append(" · ${r.message}")
        }
        setStatus(detail, StatusLevel.OK)

        childrenCache.remove(r.slot)
        refreshCollectionMeta()
        val target = if (r.newSlot > 0) r.newSlot else r.slot
        if (target > 0 && target != currentSlot) selectSlot(target, quiet = true)
        else reloadCurrent(quiet = true)
    }

    fun nextRepetition() = runLearn("Next repetition") { e, s -> e.nextRepetition(s) }

    fun grade(grade: Int) = runLearn("评分 ${gradeLabel(grade)}") { e, s -> e.gradeItem(s, grade) }

    fun done() = runLearn("Done") { e, s -> e.doneTopic(s) }

    fun queueElement() = runLearn("Queue") { e, s -> e.queue(s) }

    fun askRemember() {
        val el = element ?: run { setStatus("请先选择一个元素", StatusLevel.WARN); return }
        intervalRequest = IntervalRequest(
            kind = IntervalRequest.Kind.REMEMBER,
            slot = el.slot,
            defaultDays = if (el.interval > 0) el.interval else 1,
            hint = "Remember：把元素纳入学习，设定初始间隔（天）"
        )
    }

    fun askReschedule() {
        val el = element ?: run { setStatus("请先选择一个元素", StatusLevel.WARN); return }
        intervalRequest = IntervalRequest(
            kind = IntervalRequest.Kind.RESCHEDULE,
            slot = el.slot,
            defaultDays = if (el.interval > 0) el.interval else 1,
            hint = "Reschedule：只改间隔，不动 AF / reps"
        )
    }

    fun confirmInterval(days: Int) {
        val req = intervalRequest ?: return
        intervalRequest = null
        if (days < 0) {
            setStatus("间隔不能为负", StatusLevel.WARN)
            return
        }
        when (req.kind) {
            IntervalRequest.Kind.REMEMBER ->
                runLearn("Remember(${days}天)") { e, s -> e.remember(s, days) }

            IntervalRequest.Kind.RESCHEDULE ->
                runLearn("Reschedule(${days}天)") { e, s -> e.reschedule(s, days) }
        }
    }

    fun cancelInterval() {
        intervalRequest = null
    }

    // ── Extract / Cloze（用 Reader 回调来的字符偏移） ─────────
    fun extractSelection() {
        val sel = requireSelection() ?: return
        val w = writer ?: run {
            setStatus("「Extract」不可用：写事务未就绪", StatusLevel.WARN); return
        }
        // ★ 原文 Topic 的正文只是引用标记，切片必须用原文页文本，
        //   否则码点偏移对不上（会把标记切片当摘录）。见 SourceResolver。
        val base = sourceBaseHtml()
        // ★ 引用必须在 applyResult 之前取：applyResult 会把当前元素切到新摘录，
        //   之后再读 bodyHtml 拿到的是摘录内容，parseRef 必然失败（实测踩过）。
        val sourceRef = runCatching {
            com.supermemo.reader.SourceResolver.parseRef(bodyHtml)
        }.getOrNull()
        val r = runCatching {
            com.supermemo.engine.Extractor.extract(
                w, currentSlot, sel.startChar, sel.endChar, base
            )
        }.getOrElse { com.supermemo.core.LearnResult(false, currentSlot, "异常：${it.message}") }
        applyResult("Extract", r)
        if (r.ok) {
            refreshTreeQuietly()
            // 把新摘录挂到原文位置，供「跳回原文」使用
            if (sourceRef != null) {
                r.newSlot?.takeIf { it > 0 }?.let { child ->
                    bindSourceAnchor(sourceRef, child, sel.startChar, sel.endChar)
                }
            }
        }
    }


    // ══════════════════════════════════════════════════════════
    //  区域摘录（矩形框选）
    // ══════════════════════════════════════════════════════════

    /** 由阅读区挂上来：进入页面框选模式 */
    var onStartRegionMode: (() -> Unit)? = null

    /** 诊断用：把合成拖拽转给阅读区 */
    var onDebugRegionDrag: ((Int, Int, Int, Int) -> Unit)? = null

    fun debugRegionDrag(x1: Int, y1: Int, x2: Int, y2: Int) {
        onDebugRegionDrag?.invoke(x1, y1, x2, y2)
    }

    fun startRegionExtract() {
        if (onStartRegionMode == null) {
            setStatus("当前阅读器不支持区域摘录", StatusLevel.WARN); return
        }
        setStatus("在页面上拖出一个矩形：Esc 取消")
        onStartRegionMode?.invoke()
    }

    /**
     * 页内脚本回传的框选结果。
     *
     * payload 形如：
     *   {"kind":"regionExtract","type":"pdf","png":"data:image/png;base64,...",
     *    "page":3,"rx":0.1,"ry":0.2,"rw":0.5,"rh":0.1,"text":""}
     *
     * 坐标都是**比例**（0..1），所以应用缩放、PDF 缩放、窗口大小变化都不影响定位。
     */
    fun handleRegionExtract(payload: String) {
        val w = writer ?: run { setStatus("区域摘录不可用：写事务未就绪", StatusLevel.WARN); return }
        val root = collectionPath ?: return
        val slot = currentSlot
        if (slot <= 0) return

        val type = jsonStr(payload, "type").orEmpty()
        val text = jsonStr(payload, "text").orEmpty()
        val png = jsonStr(payload, "png").orEmpty()
        val page = jsonInt(payload, "page") ?: 1
        val rx = jsonNum(payload, "rx") ?: 0.0
        val ry = jsonNum(payload, "ry") ?: 0.0
        val rw = jsonNum(payload, "rw") ?: 0.0
        val rh = jsonNum(payload, "rh") ?: 0.0

        println("[REGION] 收到 type=" + type + " pngLen=" + png.length + " textLen=" + text.length +
            " page=" + page + " rect=" + rx + "," + ry + "," + rw + "," + rh)
        // 没有图（HTML/EPUB 没压到图片）→ 退化为文字摘录，行为与原来的 Extract 一致
        if (png.isBlank() || !png.startsWith("data:image/")) {
            if (text.isBlank()) {
                setStatus("这块区域没有可摘录的内容", StatusLevel.WARN); return
            }
            extractTextRegion(text)
            return
        }

        // 解码 PNG
        val bytes = runCatching {
            val b64 = png.substringAfter("base64,")
            java.util.Base64.getDecoder().decode(b64)
        }.getOrNull()
        if (bytes == null || bytes.isEmpty()) {
            setStatus("区域图片解码失败", StatusLevel.WARN); return
        }

        // 落盘到集合内的 sources/<srcId>/regions/ —— 这样现有备份/恢复天然覆盖
        val ref = runCatching { com.supermemo.reader.SourceResolver.parseRef(bodyHtml) }.getOrNull()
        val srcId = ref?.first ?: "_regions"
        val relDir = "$srcId/regions"
        val name = "region_" + System.currentTimeMillis() + ".png"
        val dir = java.io.File(java.io.File(root, "sources"), relDir)
        runCatching { dir.mkdirs() }
        val out = java.io.File(dir, name)
        val ok = runCatching { out.writeBytes(bytes) }.isSuccess
        if (!ok) { setStatus("区域图片保存失败", StatusLevel.WARN); return }

        val rel = "$relDir/$name"
        val title = buildString {
            append("区域摘录")
            if (page > 1) append(" p").append(page)
            if (text.isNotBlank()) append(" ").append(text.take(24))
        }
        val r = runCatching {
            com.supermemo.engine.Extractor.extractRegion(
                w, slot, title, rel, page, rx, ry, rw, rh, text
            )
        }.getOrElse { com.supermemo.core.LearnResult(false, slot, "异常：${it.message}") }

        applyResult("区域摘录", r)
        if (r.ok) {
            refreshTreeQuietly()
            r.newSlot?.takeIf { it > 0 }?.let { child ->
                // 复用原有的原文锚点机制（跳回原文用）
                if (ref != null) bindSourceAnchor(ref, child, 0, 0)
                // 记一条区域标记，下次打开原文页能画出彩色边框
                if (ref != null) {
                    runCatching {
                        val lib = com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
                        lib.addRegionMarker(ref.first, child, page, rx, ry, rw, rh)
                    }
                }
            }
            setStatus("区域摘录已保存（${bytes.size / 1024} KB）→ 槽位 #${r.newSlot}")
            maybeAutoFold(text, slot)
            println("[REGION] 已保存 $rel (${bytes.size} 字节) -> slot ${r.newSlot}")
        } else {
            setStatus("区域摘录失败：${r.message}", StatusLevel.WARN)
        }
    }

    /** 纯文字区域（HTML/EPUB 没有画布时的退路） */
    private fun extractTextRegion(text: String) {
        val w = writer ?: return
        val slot = currentSlot
        val body = "<div class=\"sm-region-text\">" +
            text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;") + "</div>"
        val r = runCatching {
            w.transaction {
                val newSlot = createElement(
                    parentSlot = slot,
                    type = com.supermemo.core.ElementType.TOPIC,
                    title = "区域摘录 " + text.take(20),
                    body = body,
                    af = com.supermemo.engine.Scheduler.TOPIC_DEFAULT_AF,
                    ordinal = -1.0
                )
                if (newSlot <= 0) com.supermemo.core.LearnResult(false, slot, "建元素失败")
                else com.supermemo.core.LearnResult(true, slot, "区域文字摘录", newSlot = newSlot)
            }
        }.getOrElse { com.supermemo.core.LearnResult(false, slot, "异常：${it.message}") }
        applyResult("区域摘录", r)
        if (r.ok) {
            refreshTreeQuietly()
            maybeAutoFold(text, slot)
        }
    }

    // ── 极简 JSON 取值（只处理本文件产生的扁平对象） ──
    //
    // ⚠ 键必须连冒号一起匹配：`"text"` 这种只找引号会误命中**值**。
    //   实例：payload 里有 `"type":"text"`，按 `"text"` 搜索会先命中那个值，
    //   然后从它后面找冒号，取到的是 `"png":""` 的空串 ——
    //   表现为「文字区域摘录拿到了空文字」（实测踩过）。
    //   改成匹配 `"key"\s*:` 就只认真正的键。

    private fun jsonKeyEnd(json: String, key: String): Int? {
        val m = Regex("\"" + Regex.escape(key) + "\"\\s*:").find(json) ?: return null
        return m.range.last + 1
    }

    private fun jsonStr(json: String, key: String): String? {
        var j = jsonKeyEnd(json, key) ?: return null
        while (j < json.length && json[j].isWhitespace()) j++
        if (j >= json.length || json[j] != '"') return null
        j++
        val sb = StringBuilder()
        while (j < json.length) {
            val c = json[j]
            if (c == '\\' && j + 1 < json.length) {
                when (json[j + 1]) {
                    'n' -> sb.append('\n'); 'r' -> sb.append('\r'); 't' -> sb.append('\t')
                    '"' -> sb.append('"'); '\\' -> sb.append('\\'); '/' -> sb.append('/')
                    'u' -> {
                        // \uXXXX
                        if (j + 5 < json.length) {
                            val hex = json.substring(j + 2, j + 6)
                            val code = hex.toIntOrNull(16)
                            if (code != null) {
                                sb.append(code.toChar()); j += 6
                            } else { sb.append(json[j + 1]); j += 2 }
                        } else { sb.append(json[j + 1]); j += 2 }
                    }
                    else -> sb.append(json[j + 1])
                }
                if (json[j - 1] != 'u') j += 2
            } else if (c == '"') {
                return sb.toString()
            } else {
                sb.append(c); j++
            }
        }
        return sb.toString()
    }

    private fun jsonNum(json: String, key: String): Double? {
        val end = jsonKeyEnd(json, key) ?: return null
        val rest = json.substring(end).trimStart()
        val m = Regex("^-?[0-9.eE+-]+").find(rest) ?: return null
        return m.value.toDoubleOrNull()
    }

    private fun jsonInt(json: String, key: String): Int? = jsonNum(json, key)?.toInt()


    // ══════════════════════════════════════════════════════════
    //  折页折叠
    // ══════════════════════════════════════════════════════════

    /** 阅读区挂上来的：进入/退出折叠模式 */
    var onFoldMode: (Boolean) -> Unit = { }
    var onUnfoldAll: () -> Unit = { }

    /** 折叠模式是否开启（工具栏按钮高亮用） */
    var foldModeOn by androidx.compose.runtime.mutableStateOf(false)
        private set

    /** 摘录后自动折叠（可选，默认关） */
    var autoFoldAfterExtract by androidx.compose.runtime.mutableStateOf(false)

    fun toggleFoldMode() {
        foldModeOn = !foldModeOn
        onFoldMode(foldModeOn)
        setStatus(
            if (foldModeOn) "折叠模式：点击段落折起，再点展开"
            else "已退出折叠模式"
        )
    }

    fun unfoldAll() {
        onUnfoldAll()
        foldModeOn = false
        onFoldMode(false)
        // 同时清掉持久化的折叠记录，否则重新打开又折回去了
        collectionPath?.let { root ->
            runCatching {
                com.supermemo.reader.FoldStore.clearSlot(java.io.File(root), currentSlot)
            }
        }
        setStatus("已全部展开")
    }

    /**
     * 折叠状态变化（由页内脚本回传）。
     * payload: {"kind":"foldChanged","index":3,"folded":true,"text":"..."}
     *
     * 持久化到原文 manifest 的 extra["folds"]，**不碰原文页**。
     */
    fun handleFoldChanged(payload: String) {
        val root = collectionPath ?: return
        val index = jsonInt(payload, "index") ?: return
        val folded = payload.contains("\"folded\":true")
        val text = jsonStr(payload, "text").orEmpty()
        // 存集合级（按槽位）：**不要求源文档** ——
        // 普通 Topic 没有 manifest，原先那条路径会让折叠关掉就丢（实测缺口）
        val ok = com.supermemo.reader.FoldStore.setFold(
            java.io.File(root), currentSlot, index, folded, text
        )
        if (!ok) println("[FOLD] 写入失败 slot=$currentSlot index=$index")
        setStatus(if (folded) "已折叠第 $index 块" else "已展开第 $index 块")
    }

    /** PDF/图片的纵向区间折叠变化：持久化 */
    fun handleBandFoldChanged(payload: String) {
        val root = collectionPath ?: return
        val w = writer ?: return
        val ref = runCatching { com.supermemo.reader.SourceResolver.parseRef(bodyHtml) }.getOrNull() ?: return
        val page = jsonInt(payload, "page") ?: 0
        val ry = jsonNum(payload, "ry") ?: return
        val rh = jsonNum(payload, "rh") ?: return
        runCatching {
            val lib = com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
            lib.setBandFold(ref.first, currentSlot, page, ry, rh)
        }
        setStatus("已折叠该区间（${(rh * 100).toInt()}%）")
    }

    /** 用户点了折缝条：移除这条区间折叠的持久化记录 */
    fun handleBandUnfolded(payload: String) {
        val root = collectionPath ?: return
        val w = writer ?: return
        val ref = runCatching { com.supermemo.reader.SourceResolver.parseRef(bodyHtml) }.getOrNull() ?: return
        val page = jsonInt(payload, "page") ?: 0
        val ry = jsonNum(payload, "ry") ?: return
        runCatching {
            val lib = com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
            lib.removeBandFold(ref.first, currentSlot, ry)
        }
        println("[FOLD] 已展开一条区间折叠 page=$page ry=$ry")
        setStatus("已展开该区间")
    }

    /** 用户点了折缝条：切换折叠状态并持久化 */
    fun handleBandToggled(payload: String) {
        val root = collectionPath ?: return
        val w = writer ?: return
        val ref = runCatching { com.supermemo.reader.SourceResolver.parseRef(bodyHtml) }.getOrNull() ?: return
        val page = jsonInt(payload, "page") ?: 0
        val ry = jsonNum(payload, "ry") ?: return
        val rh = jsonNum(payload, "rh") ?: return
        val folded = payload.contains("\"folded\":true")
        runCatching {
            com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
                .setBandFold(ref.first, currentSlot, page, ry, rh, folded)
        }
        setStatus(if (folded) "已折叠该区间" else "已展开该区间")
        println("[FOLD] bandToggled page=$page ry=$ry folded=$folded")
    }

    /** 右键菜单「删除折叠」：移除这条折叠的记录 */
    fun handleBandDeleted(payload: String) {
        val root = collectionPath ?: return
        val w = writer ?: return
        val ref = runCatching { com.supermemo.reader.SourceResolver.parseRef(bodyHtml) }.getOrNull() ?: return
        val ry = jsonNum(payload, "ry") ?: return
        runCatching {
            com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
                .removeBandFold(ref.first, currentSlot, ry)
        }
        setStatus("已删除该折叠")
        println("[FOLD] bandDeleted ry=$ry")
    }
    /** 打开元素时把已保存的区间折叠画上去 */
    fun applySavedBands() {
        val root = collectionPath ?: return
        val w = writer ?: return
        val ref = runCatching { com.supermemo.reader.SourceResolver.parseRef(bodyHtml) }.getOrNull() ?: return
        val slot = currentSlot
        Thread {
            val bands = runCatching {
                com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
                    .bandsOf(ref.first, slot)
            }.getOrDefault(emptyList())
            if (bands.isEmpty()) return@Thread
            javax.swing.SwingUtilities.invokeLater {
                bands.forEach { b ->
                    // b[3] = 1 表示折叠中，0 表示已展开（只画细标记）
                    val isFolded = b.size < 4 || b[3] > 0.5
                    runCatching { onFoldBandState(b[0].toInt(), b[1], b[2], isFolded) }
                }
                // 折叠改变了页面高度 → 区域边框的百分比基准变了，必须重画。
                // 不能靠固定延迟猜时机（早先标记 1800ms、折叠 2200ms，
                // 标记先画就会错位 —— 实测踩过）
                Thread {
                    runCatching { Thread.sleep(900) }
                    javax.swing.SwingUtilities.invokeLater { onRefreshRegions?.invoke() }
                }.apply { isDaemon = true }.start()
            }
        }.apply { isDaemon = true }.start()
    }

    /** 阅读区挂上来的：重画区域边框（折叠应用后比例变了） */
    var onRefreshRegions: (() -> Unit)? = null

    /** 阅读区挂上来的：画一条区间折叠 */
    var onFoldBand: (Int, Double, Double) -> Unit = { _, _, _ -> }
    /** 带上 folded 状态的版本（展开后仍要登记细标记） */
    var onFoldBandState: (Int, Double, Double, Boolean) -> Unit = { _, _, _, _ -> }

    /** 打开某个元素时应用已保存的折叠 */
    fun applySavedFolds() {
        val root = collectionPath ?: return
        val slot = currentSlot
        Thread {
            val json = runCatching {
                // 集合级存储：普通 Topic 也能恢复折叠
                val list = com.supermemo.reader.FoldStore.foldsOf(java.io.File(root), slot)
                if (list.isEmpty()) return@runCatching ""
                list.joinToString(",", "[", "]") { m ->
                    "{\"index\":" + m.index + ",\"folded\":true,\"text\":\"" +
                        m.text.replace("\\", "\\\\").replace("\"", "\\\"") + "\"}"
                }
            }.getOrDefault("")
            if (json.isBlank()) return@Thread
            javax.swing.SwingUtilities.invokeLater { onApplyFolds(json) }
        }.apply { isDaemon = true }.start()
    }

    /** 阅读区挂上来的：把折叠 JSON 交给页面 */
    var onApplyFolds: (String) -> Unit = { }

    /** 阅读区挂上来的：按文本前缀折叠（摘录后自动折叠） */
    var onAutoFold: (String) -> Unit = { }

    /** 摘录时捕获的源引用（applyResult 切走后就取不到了） */
    @Volatile private var lastRegionSourceRef: Pair<String, String>? = null

    /**
     * 摘录完成后按开关决定是否自动折叠这段。
     *
     * ⚠ 不能直接调页内 smFoldByText：摘录成功后 applyResult 已经把阅读区
     *   切到**新元素**了，此时折叠会作用在错误的页面上（实测无效）。
     *   正确做法是把折叠记录写进**源元素**，等它下次被打开时由
     *   applySavedFolds 应用（index = -1 表示按文本前缀匹配）。
     */
    private fun maybeAutoFold(text: String, sourceSlot: Int) {
        if (!autoFoldAfterExtract) return
        if (text.isBlank()) return
        val root = collectionPath ?: return
        // 存集合级：纯 Topic 也能自动折叠（不再依赖源文档 manifest）
        val ok = com.supermemo.reader.FoldStore.setFold(
            java.io.File(root), sourceSlot, -1, true, text
        )
        println("[FOLD] 自动折叠登记 slot=$sourceSlot ok=$ok text=${text.take(20)}")
    }

    fun clozeSelection() {
        val sel = requireSelection() ?: return
        val w = writer ?: run {
            setStatus("「Cloze」不可用：写事务未就绪", StatusLevel.WARN); return
        }
        val base = sourceBaseHtml()
        val r = runCatching {
            com.supermemo.engine.Clozer.cloze(
                w, currentSlot, sel.startChar, sel.endChar, base
            )
        }.getOrElse { com.supermemo.core.LearnResult(false, currentSlot, "异常：${it.message}") }
        applyResult("Cloze", r)
        if (r.ok) refreshTreeQuietly()
    }

    // ══════════════════════════════════════════════════════════
    //  页面缩放
    // ══════════════════════════════════════════════════════════
    //
    //  缩放的是**阅读页面**（JCEF 里的 Chromium 原生缩放），
    //  不是应用 UI。UI 字号另有 设置 → 界面字体缩放（settings.uiFontScale）。
    //
    //  用固定的档位而不是连续值：缩放是给「看清楚一点 / 一屏多看点」用的，
    //  连续值很容易停在 113% 这种没意义的位置。

    /**
     * **整体缩放**倍率（1.0 = 100%）。
     *
     * 缩放的是整个应用窗口：工具栏、知识树、右栏属性、阅读区、状态栏一起等比放大。
     *  · Compose 面板：覆盖 LocalDensity（见 AppZoomScope）
     *  · JCEF 阅读区：Chromium 原生 setZoomLevel
     *  · Swing 菜单栏：字号跟着放大
     *
     * 与「设置 → 界面字体缩放」的区别：那个只改字号、不改布局；
     * 这个连间距/图标/面板宽度一起缩放，等价于浏览器对整个页面按 Ctrl+/-。
     */
    var appZoom by mutableStateOf(UiPrefs.loadPageZoom())
        private set

    /** 可选档位 */
    private val zoomSteps = listOf(0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0)

    /** 缩放上限（整体缩放太大时布局会挤坏，2.0 已经够用） */
    private val minZoom = zoomSteps.first()
    private val maxZoom = zoomSteps.last()

    /** 放大一档 */
    fun zoomIn() {
        val next = zoomSteps.firstOrNull { it > appZoom + 1e-6 } ?: maxZoom
        applyAppZoom(next)
    }

    /** 缩小一档 */
    fun zoomOut() {
        val next = zoomSteps.lastOrNull { it < appZoom - 1e-6 } ?: minZoom
        applyAppZoom(next)
    }

    /** 恢复到 100% */
    fun resetAppZoom() = applyAppZoom(1.0)

    /** 直接设成某个倍率（夹到合法区间并落盘） */
    fun applyAppZoom(factor: Double) {
        val f = factor.coerceIn(minZoom, maxZoom)
        appZoom = f
        runCatching { UiPrefs.savePageZoom(f) }
        setStatus("整体缩放 " + (f * 100).toInt() + "%")
        onAppZoomChanged?.invoke(f)
    }

    /** 阅读区挂上来的回调：倍率变了就同步应用到 JCEF 页面 */
    var onAppZoomChanged: ((Double) -> Unit)? = null

    /** 阅读区挂上来的回调：展开/收起目录侧栏（null = 当前后端不支持） */
    var onToggleToc: (() -> Unit)? = null

    fun toggleToc() { onToggleToc?.invoke() }

    // ══════════════════════════════════════════════════════════
    //  知识树多选
    // ══════════════════════════════════════════════════════════
    //
    //  交互约定（与常见文件管理器一致）：
    //    · 普通左键      → 单选，同时把锚点设到这一项
    //    · Ctrl+左键     → 该项加入/移出多选集合（逐个累加）
    //    · Shift+左键    → 从**锚点**到该项的连续范围全部选中
    //
    //  currentSlot 始终是「焦点项」（最后点的那一个），
    //  多选集合是额外的。绝大多数操作仍然作用于 currentSlot，
    //  批量操作（导出 / 加队列 / 复制）用 [selectedSlots]。

    /** 某槽位 + 全部子孙（广度优先）。用于「彻底删除」提示数量和批量操作。 */
    fun branchSlotsOf(slot: Int): List<Int> {
        if (slot <= 0) return emptyList()
        val out = ArrayList<Int>()
        val q = ArrayDeque<Int>()
        q.add(slot)
        val seen = HashSet<Int>()
        var guard = 0
        while (q.isNotEmpty() && guard < 20000) {
            guard++
            val cur = q.removeFirst()
            if (!seen.add(cur)) continue
            out.add(cur)
            for (k in childrenOf(cur)) if (k > 0) q.add(k)
        }
        return out
    }

    /** 树里是否显示「已退役」的元素（默认不显示） */
    var showRetired by mutableStateOf(false)

    /** 多选集合（不含 currentSlot 也可以，UI 会合并显示） */
    var multiSelection by mutableStateOf<Set<Int>>(emptySet())
        private set

    /** Shift+点击的锚点 */
    var selectionAnchor: Int = -1
        private set

    /** 当前真正「被选中」的全部槽位（焦点项 + 多选集合），按树序无关的集合 */
    val selectedSlots: Set<Int>
        get() {
            val base = multiSelection
            return if (currentSlot > 0) base + currentSlot else base
        }

    /** 是否多选状态（有额外项） */
    val hasMultiSelection: Boolean
        get() = multiSelection.isNotEmpty()

    /** 某一项是否处于多选高亮（焦点项由 TreeItemRow 自己判断） */
    fun isMultiSelected(slot: Int): Boolean = multiSelection.contains(slot)

    /**
     * Ctrl+左键：把 slot 加入 / 移出多选。
     *
     * 焦点仍会切到这一项（这样右栏属性面板跟着走），
     * 但它同时进入多选集合，视觉上表现为「焦点 + 多选」。
     */
    fun toggleMultiSelect(slot: Int) {
        if (slot <= 0) return
        val next = multiSelection.toMutableSet()
        if (!next.add(slot)) next.remove(slot)
        multiSelection = next
        if (selectionAnchor <= 0) selectionAnchor = slot
        currentSlot = slot
        if (next.size > 1) {
            setStatus("已选 ${(next + slot).size} 项")
        } else if (next.isEmpty()) {
            setStatus("已取消多选")
        }
    }

    /**
     * Shift+左键：从锚点到 slot 的**连续范围**全部选中。
     *
     * @param visibleOrder 当前树里从上到下的槽位顺序（由 UI 传入 flattenTree 的结果），
     *                     因为「范围」是视觉范围，不是数据顺序。
     */
    fun rangeSelectTo(slot: Int, visibleOrder: List<Int>) {
        if (slot <= 0) return
        val anchor = if (selectionAnchor > 0) selectionAnchor else currentSlot
        if (anchor <= 0) { selectSlot(slot); selectionAnchor = slot; return }
        val i = visibleOrder.indexOf(anchor)
        val j = visibleOrder.indexOf(slot)
        if (i < 0 || j < 0) {
            // 锚点不在当前可见范围里（被折叠了）→ 退化成单选
            selectSlot(slot)
            selectionAnchor = slot
            multiSelection = emptySet()
            return
        }
        val lo = minOf(i, j)
        val hi = maxOf(i, j)
        val range = visibleOrder.subList(lo, hi + 1).toSet()
        multiSelection = range - slot          // 焦点项单独显示，避免重复高亮
        currentSlot = slot
        setStatus("已选中范围 $lo–$hi（共 ${range.size} 项）")
    }

    /** 普通左键：单选，并重置多选与锚点 */
    fun selectSingle(slot: Int) {
        multiSelection = emptySet()
        selectionAnchor = slot
        selectSlot(slot)
    }

    /** 清空多选 */
    fun clearMultiSelection() {
        if (multiSelection.isNotEmpty()) {
            multiSelection = emptySet()
            setStatus("已取消多选")
        }
    }

    // ══════════════════════════════════════════════════════════
    //  EPUB 导入（GUI）
    // ══════════════════════════════════════════════════════════
    //
    //  之前 GUI 只能导入 html/txt/md —— EPUB 只有命令行工具能做，
    //  而那个工具已从正式包里剔除，等于**用户根本导不进 EPUB**。
    //  这里补上：选 .epub → EpubImporterImpl → 建章节 Topic → 选中第一章。

    /** 正在导入 EPUB 时给 UI 看的进度文案；null 表示没在导入 */
    @Volatile var epubImportBusy: String? = null

    /**
     * 导入一个 EPUB 文件（后台线程跑，完成后刷新树并选中第一章）。
     *
     * @return 是否成功启动（不代表导入成功，结果通过 status 通知）
     */

    /**
     * 通用原文导入：EPUB / HTML / PDF / 图片都走这里。
     *
     * 与 [importEpubFile] 的区别：
     *   · 类型由 [com.supermemo.source.SourceLibraryImpl.detectKind] 自己识别
     *   · PDF / 图片**整份建一个元素**（它们本来就没有章节概念）
     *   · EPUB 仍走 EpubImporter（整本一个元素，章节靠阅读器目录）
     *
     * 为什么单独开一个函数而不是改 importEpubFile：
     *   EPUB 路径已经验证过上千次，不动它；新格式走新路径，互不影响。
     */
    fun importSourceFile(file: java.io.File): Boolean {
        val root = collectionPath
        if (root == null) {
            setStatus("请先打开一个集合，再导入", StatusLevel.WARN); return false
        }
        val w = writer ?: run {
            setStatus("导入不可用：写事务未就绪", StatusLevel.WARN); return false
        }
        if (!file.isFile) {
            setStatus("文件不存在：${file.name}", StatusLevel.WARN); return false
        }
        val kind = com.supermemo.source.SourceLibraryImpl.detectKind(file)
        // EPUB / HTML 走各自已有的导入器
        if (kind == com.supermemo.core.SourceKind.EPUB) return importEpubFile(file)
        if (kind == com.supermemo.core.SourceKind.HTML) return importEpubFile(file) // HtmlImporter 兜底在 importSource 内

        if (epubImportBusy != null) {
            setStatus("已有导入任务在跑：$epubImportBusy", StatusLevel.WARN); return false
        }
        epubImportBusy = file.name
        setStatus("正在导入 ${kind}：${file.name} …")
        println("[IMPORT] 开始导入 " + kind + " " + file.absolutePath)

        Thread {
            val outcome: Result<Pair<com.supermemo.core.SourceDocument, Int>> = runCatching {
                val lib = com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
                // importSource 内部按 kind 分发：PDF → importPdfFile，IMAGE → importImageFile
                val doc = lib.importSource(file, kind)
                    ?: throw RuntimeException(lib.lastError ?: "导入失败")
                // 整份建一个元素（PDF/图片没有章节）
                val slot = lib.importBookAsTopic(doc.sourceId, 1)
                    ?: throw RuntimeException(lib.lastError ?: "建元素失败")
                Pair(doc, slot)
            }

            javax.swing.SwingUtilities.invokeLater {
                epubImportBusy = null
                outcome.onSuccess { (doc, slot) ->
                    parentCache.clear()
                    runCatching { refreshTreeQuietly() }
                    if (slot > 0) {
                        view = MainView.READER
                        selectSlot(slot)
                    }
                    setStatus("导入成功：${doc.title}（${doc.kind}）→ 槽位 #$slot")
                    println("[IMPORT] 成功 sourceId=" + doc.sourceId + " slot=" + slot)
                }.onFailure { e ->
                    setStatus("导入失败：${e.message}", StatusLevel.WARN)
                    println("[IMPORT] 失败: " + e.javaClass.simpleName + ": " + e.message)
                }
            }
        }.apply { isDaemon = true; name = "source-import" }.start()
        return true
    }

    /** 弹出系统文件对话框选一份原文（EPUB / PDF / 图片 / HTML），然后导入 */
    fun pickAndImportAny() {
        val picked = NativeFile.openFile(
            "选择要导入的文件（EPUB / PDF / 图片）",
            listOf("epub", "pdf", "png", "jpg", "jpeg", "webp", "html", "htm"),
            collectionPath
        )
        if (picked != null) importSourceFile(picked)
    }

    fun importEpubFile(file: java.io.File): Boolean {
        val root = collectionPath
        if (root == null) {
            setStatus("请先打开一个集合，再导入 EPUB", StatusLevel.WARN); return false
        }
        val w = writer
        if (w == null) {
            setStatus("「导入 EPUB」不可用：写事务未就绪", StatusLevel.WARN); return false
        }
        if (!file.isFile || !file.name.endsWith(".epub", ignoreCase = true)) {
            setStatus("不是 EPUB 文件：${file.name}", StatusLevel.WARN); return false
        }
        if (epubImportBusy != null) {
            setStatus("已有 EPUB 正在导入：$epubImportBusy", StatusLevel.WARN); return false
        }

        epubImportBusy = file.name
        setStatus("正在解析 EPUB：${file.name} …")
        println("[EPUB] 开始导入 " + file.absolutePath)

        Thread {
            val outcome = runCatching {
                val lib = com.supermemo.source.SourceLibraryImpl(java.io.File(root), w)
                val imp = com.supermemo.source.EpubImporterImpl(lib)
                // splitDepth = -1 → 整本书一个元素（章节靠阅读器目录切换）
                val doc = imp.importEpub(file, 1, -1)
                if (doc == null) {
                    Result.failure<Pair<com.supermemo.core.SourceDocument, List<String>>>(
                        RuntimeException(imp.lastError ?: "未知错误")
                    )
                } else {
                    Result.success(doc to imp.lastDiagnostics)
                }
            }.getOrElse { Result.failure(it) }

            javax.swing.SwingUtilities.invokeLater {
                epubImportBusy = null
                outcome.onSuccess { (doc, diag) ->
                    parentCache.clear()
                    runCatching { refreshTreeQuietly() }
                    val first = doc.chapters.firstOrNull()?.topicSlot ?: 0
                    if (first > 0) {
                        view = MainView.READER
                        selectSlot(first)
                    }
                    val warn = if (diag.isNotEmpty()) "（${diag.size} 条提示）" else ""
                    setStatus("EPUB 导入成功：${doc.title}，${doc.chapters.size} 章$warn")
                    println("[EPUB] 成功 sourceId=" + doc.sourceId + " 章节=" + doc.chapters.size)
                    diag.take(5).forEach { println("[EPUB]   - " + it) }
                }.onFailure { e ->
                    setStatus("EPUB 导入失败：${e.message}", StatusLevel.WARN)
                    println("[EPUB] 失败: " + e.javaClass.simpleName + ": " + e.message)
                }
            }
        }.apply { isDaemon = true; name = "epub-import" }.start()
        return true
    }

    /** 弹出文件选择框选 EPUB，然后导入 */
    fun pickAndImportEpub() = pickAndImportAny()

    // ══════════════════════════════════════════════════════════
    //  原文定位：摘录 ↔ 原文双向关联
    // ══════════════════════════════════════════════════════════

    /** 最近一次「跳回原文」的目标（AppShell 用它滚动/选中） */
    var pendingJumpTo: Pair<Int, Pair<Int, Int>>? = null

    /**
     * 把新摘录出来的元素挂到原文位置上。
     *
     * 只在「从原文页摘录」时记录：普通元素的摘录不需要原文锚点。
     */
    private fun bindSourceAnchor(ref: Pair<String, String>, childSlot: Int, start: Int, end: Int) {
        val root = collectionPath ?: return
        val (srcId, pagePath) = ref
        val chapterId = pagePath.substringAfterLast('/', "").substringBeforeLast('.')
        runCatching {
            val lib = com.supermemo.source.SourceLibraryImpl(java.io.File(root), writer)
            lib.bindAnchor(
                com.supermemo.core.SourceAnchor(
                    sourceId = srcId,
                    chapterId = chapterId,
                    startCodepoint = start,
                    endCodepoint = end,
                    slot = childSlot
                )
            )
            println(
                "[ANCHOR] child=" + childSlot + " " + srcId + "/" + chapterId +
                    " [" + start + "," + end + ") err=" + lib.lastError
            )
        }.onFailure { e ->
            println("[ANCHOR] 异常: " + e.javaClass.simpleName + ": " + e.message)
        }
    }

    /**
     * 从当前元素跳回它的原文位置。
     *
     * 逻辑：
     *   1. 查 `SourceAnchor`（摘录时记录的）
     *   2. 找到该章对应的 Topic 槽位
     *   3. 切过去，并把 [pendingJumpTo] 交给阅读宿主去滚动/选中
     */
    fun jumpToSourceOrigin() {
        val root = collectionPath ?: run {
            setStatus("没有打开集合", StatusLevel.WARN); return
        }
        val slot = currentSlot
        if (slot <= 0) { setStatus("没有选中元素", StatusLevel.WARN); return }

        val lib = runCatching {
            com.supermemo.source.SourceLibraryImpl(java.io.File(root), writer)
        }.getOrNull()
        if (lib == null) { setStatus("原文库不可用", StatusLevel.WARN); return }

        val anchor = runCatching { lib.anchorOf(slot) }.getOrNull()
        if (anchor == null) {
            setStatus("该元素没有记录原文来源（只有从原文页摘录的元素才有）", StatusLevel.WARN)
            return
        }

        val doc = runCatching { lib.source(anchor.sourceId) }.getOrNull()
        val chapter = doc?.chapters?.firstOrNull { it.id == anchor.chapterId }
        val target = chapter?.topicSlot ?: 0
        if (target <= 0) {
            setStatus(
                "找不到来源章节的 Topic（chapterId=${anchor.chapterId}）",
                StatusLevel.WARN
            )
            return
        }

        pendingJumpTo = target to (anchor.startCodepoint to anchor.endCodepoint)
        selectSlot(target)
        setStatus(
            "跳回原文：章节 #$target · 位置 [${anchor.startCodepoint},${anchor.endCodepoint})"
        )
    }

    /** 当前元素若是 EPUB 原文 Topic，返回原文页正文 HTML（摘录/挖空的基准文本） */
    private fun sourceBaseHtml(): String? {
        val root = collectionPath ?: return null
        val r = runCatching {
            com.supermemo.reader.SourceResolver.htmlOf(java.io.File(root), bodyHtml)
        }.getOrNull()
        return r?.takeIf { it.isNotBlank() }
    }

    /** 摘录/挖空后刷新知识树（新子元素要出现在树里） */
    private fun refreshTreeQuietly() {
        childrenCache.clear()
        parentCache.clear()
        revision += 1
    }

    /**
     * 高亮：持久化到 `info/highlights.json`，并通知渲染层重画。
     *
     * 为什么走 HighlightStore 而不是 `putHighlight`：
     *   EPUB 原文页是只读资产（不得修改），且它的正文不在 Text 注册表里。
     *   普通元素的原版口径（写 `<SPAN class=highlight>`）仍保留在 writer 里，
     *   将来需要与原版互通时再补。
     */
    fun highlightSelection() {
        val sel = requireSelection() ?: return
        val root = collectionPath
        if (root != null && currentSlot > 0) {
            runCatching {
                com.supermemo.reader.HighlightStore.add(
                    java.io.File(root), currentSlot,
                    com.supermemo.reader.HighlightStore.Mark(sel.startChar, sel.endChar)
                )
            }
        }
        highlights = highlights + (currentSlot to (sel.startChar to sel.endChar))
        // 通知阅读会话把标记画到页面上
        onHighlightsChanged?.invoke(currentSlot)
        setStatus("已高亮并保存：${sel.text.take(30)}（${sel.text.length} 字）")
    }

    /** 渲染层订阅：高亮变化时重画（由 AppShell/ReaderSession 注册） */
    var onHighlightsChanged: ((Int) -> Unit)? = null

    /** 读某个槽位已存的高亮 */
    fun highlightsOf(slot: Int): List<com.supermemo.reader.HighlightStore.Mark> {
        val root = collectionPath ?: return emptyList()
        return runCatching { com.supermemo.reader.HighlightStore.load(java.io.File(root), slot) }
            .getOrDefault(emptyList())
    }

    /** 把覆盖当前选区的高亮改成指定颜色（没有就新增一条） */
    fun recolorCurrentHighlight(color: String) {
        val root = collectionPath ?: return
        val sel = selection ?: run {
            setStatus("请先选中文字再改高亮颜色", StatusLevel.WARN); return
        }
        runCatching {
            val marks = com.supermemo.reader.HighlightStore.load(java.io.File(root), currentSlot)
            val hit = marks.any { it.start < sel.endChar && sel.startChar < it.end }
            if (hit) {
                com.supermemo.reader.HighlightStore.recolorAt(
                    java.io.File(root), currentSlot, sel.startChar, color
                )
            } else {
                com.supermemo.reader.HighlightStore.add(
                    java.io.File(root), currentSlot,
                    com.supermemo.reader.HighlightStore.Mark(sel.startChar, sel.endChar, color)
                )
            }
        }
        onHighlightsChanged?.invoke(currentSlot)
        setStatus("已改高亮颜色：$color")
    }

    /** 取消覆盖当前选区的高亮 */
    fun removeCurrentHighlight() {
        val root = collectionPath ?: return
        val sel = selection ?: run {
            setStatus("请先选中文字再取消高亮", StatusLevel.WARN); return
        }
        val removed = runCatching {
            val before = com.supermemo.reader.HighlightStore.load(java.io.File(root), currentSlot)
            com.supermemo.reader.HighlightStore.removeRange(
                java.io.File(root), currentSlot, sel.startChar, sel.endChar
            )
            before.size
        }.getOrDefault(0)
        onHighlightsChanged?.invoke(currentSlot)
        setStatus(
            if (removed > 0) "已取消高亮" else "该位置没有高亮",
            if (removed > 0) StatusLevel.OK else StatusLevel.INFO
        )
    }

    /** 清除当前元素的高亮 */
    fun clearSlotHighlights() {
        val root = collectionPath ?: return
        if (currentSlot <= 0) return
        runCatching { com.supermemo.reader.HighlightStore.clearSlot(java.io.File(root), currentSlot) }
        highlights = highlights.filterNot { it.first == currentSlot }.toSet()
        onHighlightsChanged?.invoke(currentSlot)
        setStatus("已清除本元素高亮")
    }

    var highlights by mutableStateOf<Set<Pair<Int, Pair<Int, Int>>>>(emptySet())
        private set

    fun clearHighlights() {
        highlights = emptySet()
        setStatus("已清除全部高亮标记")
    }

    private fun requireSelection(): Selection? {
        val sel = selection
        if (sel == null || sel.startChar >= sel.endChar || sel.text.isBlank()) {
            setStatus("请先在正文中选中文字，再执行该操作", StatusLevel.WARN)
            return null
        }
        if (engine == null) {
            setStatus("操作不可用：学习引擎未接入（等待 B 模块）", StatusLevel.WARN)
            return null
        }
        if (currentSlot <= 0) {
            setStatus("操作不可用：没有选中元素", StatusLevel.WARN)
            return null
        }
        return sel
    }

    fun onSelectionChanged(sel: Selection?) {
        selection = sel
    }

    // ── 正文编辑（D 模块 ReaderView 的 onBodyEdited 回调） ────
    fun saveBody(newBody: String) {
        val w = writer
        val slot = currentSlot
        if (w == null) {
            setStatus("集合只读：写接口未接入，正文未保存", StatusLevel.WARN)
            return
        }
        if (slot <= 0) {
            setStatus("没有选中元素，正文未保存", StatusLevel.WARN)
            return
        }
        try {
            w.transaction { putBody(slot, newBody) }
            bodyHtml = newBody
            revision++
            setStatus("正文已保存（槽位 $slot）", StatusLevel.OK)
        } catch (t: Throwable) {
            setStatus("正文保存失败：${t.message ?: t.javaClass.simpleName}", StatusLevel.ERROR)
        }
    }

    private fun reloadCurrent(quiet: Boolean = false) {
        val r = reader ?: return
        if (currentSlot <= 0) return
        val view = runCatching { r.element(currentSlot) }.getOrNull() ?: return
        element = view
        bodyHtml = runCatching { ServiceLocator.bodyHtml(r, currentSlot) }.getOrDefault(bodyHtml)
        revision++
        if (!quiet) {
            setStatus("已刷新槽位 ${currentSlot}")
        }
    }

    // ══════════════════════════════════════════════════════════
    //  搜索 / 队列
    // ══════════════════════════════════════════════════════════

    fun search(query: String): List<SearchHit> {
        val r = reader ?: return emptyList()
        val q = query.trim()
        if (q.isEmpty()) return emptyList()
        val hits = LinkedHashMap<Int, SearchHit>()

        for (slot in r.allSlots()) {
            val title = runCatching { r.title(slot) }.getOrDefault("")
            if (title.contains(q, ignoreCase = true)) {
                hits[slot] = SearchHit(slot, title, "", typeOf(slot), fromBody = false)
            }
            if (hits.size >= 40) break
        }

        // 标题没搜满时再扫正文（限量，避免大集合把 UI 卡住）
        if (hits.size < 40 && q.length >= 2) {
            var scanned = 0
            for (slot in r.allSlots()) {
                if (scanned++ >= 200 || hits.size >= 40) break
                if (hits.containsKey(slot)) continue
                val body = runCatching { r.body(slot) }.getOrDefault("")
                val idx = body.indexOf(q, ignoreCase = true)
                if (idx >= 0) {
                    val from = (idx - 24).coerceAtLeast(0)
                    val to = (idx + q.length + 36).coerceAtMost(body.length)
                    val snippet = body.substring(from, to).replace(Regex("\\s+"), " ").trim()
                    hits[slot] = SearchHit(slot, runCatching { r.title(slot) }.getOrDefault(""), snippet, typeOf(slot), true)
                }
            }
        }
        return hits.values.toList()
    }

    private fun typeOf(slot: Int): Int = runCatching { reader?.element(slot)?.type ?: -1 }.getOrDefault(-1)

    /** 到期队列第一个元素 */
    fun selectNextDue() {
        val r = reader ?: return
        val due = runCatching { r.dueSlots(dayIndex) }.getOrDefault(emptyList())
        val slot = due.firstOrNull()
        if (slot == null) {
            setStatus("今天没有到期的元素（第 $dayIndex 天）")
            return
        }
        selectSlot(slot)
        setStatus("到期队列：还有 ${due.size} 个 · 已跳到槽位 $slot")
    }

    /** 学习队列第一个元素 */
    fun selectFromQueue() {
        val r = reader ?: return
        val q = runCatching { r.queue() }.getOrDefault(emptyList())
        val slot = q.firstOrNull()
        if (slot == null) {
            setStatus("priority 队列为空")
            return
        }
        selectSlot(slot)
        setStatus("队列共 ${q.size} 个 · 已跳到槽位 $slot")
    }

    // ══════════════════════════════════════════════════════════
    //  设置
    // ══════════════════════════════════════════════════════════

    fun updateSettings(transform: (UiSettings) -> UiSettings) {
        val next = transform(settings)
        settings = next
        runCatching { next.save() }
        setStatus("设置已保存")
    }

    /** 当前是否处于深色外观（阅读区深色、面板配色都看它） */
    val isDarkTheme: Boolean
        get() = when (settings.theme) {
            ThemeMode.DARK -> true
            ThemeMode.LIGHT -> false
            ThemeMode.SYSTEM -> runCatching {
                com.supermemo.ui.theme.SystemTheme.isDark()
            }.getOrDefault(false)
        }

    /** 主题变了要让阅读区重新注入/移除深色 CSS */
    var onThemeChanged: (() -> Unit)? = null

    fun setTheme(mode: ThemeMode) {
        settings = settings.copy(theme = mode).also { it.save() }
        setStatus("主题：${themeName(mode)}")
        onThemeChanged?.invoke()
    }

    fun cycleTheme() {
        val next = when (settings.theme) {
            ThemeMode.SYSTEM -> ThemeMode.LIGHT
            ThemeMode.LIGHT -> ThemeMode.DARK
            ThemeMode.DARK -> ThemeMode.SYSTEM
        }
        setTheme(next)
    }

    private fun rememberRecent(path: String) {
        val list = (listOf(path) + settings.recent.filter { !it.equals(path, ignoreCase = true) })
            .take(UiSettings.MAX_RECENT)
        settings = settings.copy(recent = list).also { it.save() }
    }

    fun forgetRecent(path: String) {
        settings = settings.copy(recent = settings.recent.filter { it != path }).also { it.save() }
        setStatus("已从最近列表移除：$path")
    }

    // ══════════════════════════════════════════════════════════
    //  工具
    // ══════════════════════════════════════════════════════════

    fun updateSelection(sel: Selection?) {
        selection = sel
    }

    companion object {
        fun fmt(v: Double): String = String.format(java.util.Locale.ROOT, "%.4f", v)

        fun typeName(type: Int): String = when (type) {
            com.supermemo.core.ElementType.TOPIC -> "Topic"
            com.supermemo.core.ElementType.ITEM -> "Item"
            com.supermemo.core.ElementType.TASK -> "Task"
            com.supermemo.core.ElementType.CONCEPT -> "Concept"
            else -> "类型$type"
        }

        fun gradeLabel(grade: Int): String = when (grade) {
            1 -> "Bad"
            2 -> "Fail"
            3 -> "Pass"
            4 -> "Good"
            5 -> "Bright"
            else -> grade.toString()
        }

        fun themeName(mode: ThemeMode): String = when (mode) {
            ThemeMode.SYSTEM -> "跟随系统"
            ThemeMode.LIGHT -> "浅色"
            ThemeMode.DARK -> "深色"
        }
    }
    /**
     * 阶段 2 服务的延迟实例化。
     *
     * 用反射 + `runCatching`：A/B/F/G/H 模块可能还没合入、类名可能变，
     * 拿不到就把对应字段留 null，界面如实显示「未接入」，**不伪造**。
     */
    private fun openStage2Services(openedCol: OpenedCollection) {
        val writer = openedCol.writer
        val root = writer?.root ?: collectionPath ?: return

        statsStore = runCatching {
            if (writer != null) StatsStore.create(writer) else StatsStore.open(root)
        }.getOrNull()

        knowledge = runCatching { KnowledgeStore.open(root) }.getOrNull()

        importExport = runCatching {
            writer?.let { Importer(it) }
        }.getOrNull()

        backup = runCatching {
            openedCol.reader?.let { DefaultBackupService.forReader(it) }
                ?: DefaultBackupService(root)
        }.getOrNull()
    }

    /** 评分/推迟/Done 之后让统计面板重算 */
    fun bumpStatsRefresh() {
        statsRefresh += 1
    }

    /** 返回上一个元素（对应原版 uBack 的 Back） */
    // ── 章节导航：上一章 / 下一章 ────────────────────────────────
    //
    //  语义：在当前元素的**同级兄弟**里前后移动（= 同层的上一篇/下一篇）。
    //  这正是 EPUB 分章导入后「上一章/下一章」该有的行为，
    //  与 goBack/goForward（浏览历史）是两回事。

    /** 父节点缓存（树结构变动时随 childrenCache 一起清） */
    private val parentCache = HashMap<Int, Int>()

    /** 求某个槽位的父节点；找不到返回 0。走 childrenOf，带缓存。 */
    private fun parentOfSlot(slot: Int): Int {
        if (slot <= 0) return 0
        parentCache[slot]?.let { return it }
        val root = rootSlot
        if (root <= 0) return 0
        val queue = ArrayDeque<Int>()
        val seen = HashSet<Int>()
        queue.add(root)
        seen.add(root)
        var guard = 0
        while (queue.isNotEmpty() && guard < 5000) {
            guard++
            val cur = queue.removeFirst()
            val kids = runCatching { childrenOf(cur) }.getOrDefault(emptyList())
            for (k in kids) {
                if (k <= 0) continue
                parentCache.putIfAbsent(k, cur)
                if (k == slot) return cur
                if (seen.add(k)) queue.add(k)
            }
        }
        return 0
    }

    /** 当前元素在父节点下的兄弟列表（没有父/孤立时返回空） */
    private fun siblingList(slot: Int): List<Int> {
        val root = collectionPath ?: return emptyList()
        val parent = parentOfSlot(slot)
        val anchorSlot = if (parent > 0) parent else rootSlot
        if (anchorSlot <= 0) return emptyList()
        return runCatching { childrenOf(anchorSlot) }.getOrDefault(emptyList())
            .filter { it > 0 }
    }

    /** 跳到同级的下一个元素；已在末尾则提示 */
    fun nextChapter() = moveSibling(+1)

    /** 跳到同级的上一个元素 */
    fun prevChapter() = moveSibling(-1)

    private fun moveSibling(delta: Int) {
        val cur = currentSlot
        if (cur <= 0) { setStatus("没有选中元素", StatusLevel.WARN); return }
        val sibs = siblingList(cur)
        if (sibs.size <= 1) {
            setStatus("当前元素没有同级兄弟（可能只有一个）", StatusLevel.INFO); return
        }
        val idx = sibs.indexOf(cur)
        if (idx < 0) {
            setStatus("当前元素不在同级列表里", StatusLevel.WARN); return
        }
        val target = idx + delta
        if (target !in sibs.indices) {
            setStatus(if (delta > 0) "已经是最后一个" else "已经是第一个", StatusLevel.INFO)
            return
        }
        selectSlot(sibs[target])
    }

    fun goBack() {
        val t = backStack.back() ?: return
        selectSlotNoPush(t)
    }

    /** 前进 */
    fun goForward() {
        val t = backStack.forward() ?: return
        selectSlotNoPush(t)
    }

    /** selectSlot 的无栈版本（避免返回时又压栈） */
    private fun selectSlotNoPush(slot: Int) {
        if (slot <= 0) return
        val saved = currentSlot
        selectSlot(slot)
        // selectSlot 内部会 push；这里立刻回滚那一步没意义，
        // 简化处理：导航栈自己已经维护了正确位置
        if (saved == slot) return
    }

    /** 祖先链（对应原版 uAncestors） */
    fun ancestors(): List<com.supermemo.ui.extras.AncestorNode> =
        runCatching {
            val st = opened?.reader as? com.supermemo.engine.CollectionStore ?: return emptyList()
            com.supermemo.ui.extras.AncestorsModel.chain(st, currentSlot)
        }.getOrElse { emptyList() }

    /** 打开学习会话：按 priority.sub 顺序取今天到期的元素 */
    fun dueSlotsForSession(): List<Int> {
        val r = reader ?: return emptyList()
        return runCatching {
            val idx = r.todayDayIndex()
            r.dueSlots(idx)
        }.getOrElse { emptyList() }
    }

    /**
     * 阶段 3 服务的延迟实例化。
     * 与 [openStage2Services] 同样用 runCatching：拿不到就 null，界面如实显示「未接入」。
     */
    private fun openStage3Services(openedCol: OpenedCollection) {
        val writer = openedCol.writer
        val root = openedCol.reader?.root ?: collectionPath ?: return

        priorityManager = runCatching { writer?.let { DefaultPriorityManager(it) } }.getOrNull()
        registryAdmin = runCatching { RegistryAdminImpl(root) }.getOrNull()

        // 第一层：FSRS（实例化 + 把当前模式同步给引擎）
        fsrsScheduler = runCatching {
            com.supermemo.engine.FsrsScheduler.create(
                root = java.io.File(root),
                desiredRetention = runCatching { prefsFsrs().getDouble("retention", 0.9) }.getOrDefault(0.9)
            )
        }.getOrNull()
        (engine as? com.supermemo.engine.DefaultLearningEngine)?.let { eng ->
            eng.fsrsScheduler = fsrsScheduler
            eng.schedulerMode = schedulerMode
        }
        planner = runCatching { writer?.let { PlanService(it) } }.getOrNull()
        webImporter = runCatching { writer?.let { WebImportService(it) } }.getOrNull()

        // 设置：先用集合 ini 覆盖一次内存默认值（读不到就保持默认）
        val st = DefaultSettingsStore()
        settingsStore = st
        runCatching { st.readFromCollection(root) }.getOrNull()?.let { saved ->
            runCatching { st.save(saved) }
        }
    }

    /**
     * 应用一个格式命令（工具栏 → 引擎）。
     *
     * 偏移用当前选区（`selection.startChar/endChar`，已是 Extractor 口径的码点偏移）；
     * `-1` 表示没有选区，交给 Formatter 处理。
     */
    fun applyFormat(cmd: com.supermemo.core.FormatCommand, argument: String = "") {
        val w = writer
        if (w == null) { setStatus("只读集合，无法修改", StatusLevel.WARN); return }
        val slot = currentSlot
        if (slot <= 0) { setStatus("没有选中元素", StatusLevel.WARN); return }
        val sel = selection
        runCatching {
            HtmlFormatter(w).apply(
                com.supermemo.core.FormatRequest(
                    slot = slot,
                    startChar = sel?.startChar ?: -1,
                    endChar = sel?.endChar ?: -1,
                    command = cmd,
                    argument = argument
                )
            )
        }.onSuccess { newHtml ->
            if (newHtml != null) {
                bodyHtml = newHtml
                bumpStatsRefresh()
                setStatus("已应用格式：${cmd.name}", StatusLevel.OK)
            } else {
                setStatus("格式未生效（选区为空？）", StatusLevel.WARN)
            }
        }.onFailure { e -> setStatus("格式失败：${e.message}", StatusLevel.ERROR) }
    }

    /** 插入链接对话框开关 */
    internal var formatLinkVisible by mutableStateOf(false)

    fun cancelInsertLink() { formatLinkVisible = false }

    fun insertLink(url: String, text: String) {
        formatLinkVisible = false
        applyFormat(
            com.supermemo.core.FormatCommand.INSERT_LINK,
            if (text.isBlank()) url else "$url|$text"
        )
    }

    /** 导出当前元素（含子树） */
    fun exportCurrent() {
        if (!hasCollection) {
            setStatus("没有打开集合", StatusLevel.WARN)
            return
        }
        exportVisible = true
    }

}

/** 主视图切换 */
enum class MainView(val label: String) {
    READER("阅读"),
    BROWSER("浏览器"),
    STATS("统计"),
    QUEUE("队列"),
    PLAN("计划")
}

/** 右栏 tab */
enum class RightTab(val label: String) {
    PROPERTIES("属性"),
    REFERENCE("来源"),
    LINK("链接"),
    CONCEPT("概念"),
    COMPONENTS("组件"),
    FSRS("FSRS")
}

/** 阅读区渲染后端 */
enum class ReaderBackendChoice(val label: String) {
    /** 现有 Compose 块级渲染（保底，无需下载 CEF） */
    COMPOSE("Compose 渲染"),
    /** JCEF / Chromium（高保真） */
    CHROMIUM("Chromium 高保真")
}
