package com.supermemo.audit

/**
 * 从 Pascal 工程自动生成的窗体清单（2026-12-03 审计）
 *
 * 用途：Kotlin 迁移的进度台账。每一项迁移完成后把 status 改成 MIGRATED。
 *
 * status 定义：
 *   PENDING   还没开始
 *   IN_PROGRESS 正在迁移
 *   MIGRATED  已迁移且验证通过
 *   MERGED    合并到别的界面（功能保留）
 *   DROPPED   明确不迁移（写清理由）
 */
object FormInventory {

    enum class Status { PENDING, IN_PROGRESS, MIGRATED, MERGED, DROPPED }

    data class FormEntry(
        val pasFile: String,
        val className: String,
        val purpose: String,
        val group: Int,          // 对应任务书的 17 个功能组
        val handlers: Int,
        val stubs: Int,
        val kb: Double,
        var status: Status = Status.PENDING,
        var kotlinTarget: String = ""
    )

    /** 17 个功能组（任务书第五节） */
    val GROUPS = mapOf(
        1 to "主窗口与导航",
        2 to "集合管理",
        3 to "知识树 Contents",
        4 to "Browser 知识浏览器",
        5 to "Element 阅读与编辑",
        6 to "Topic 增量阅读",
        7 to "Item 卡片复习",
        8 to "Extract / Cloze 知识加工",
        9 to "优先级管理",
        10 to "Auto-postpone 自动推迟",
        11 to "学习队列与学习管理",
        12 to "Workload 学习负载",
        13 to "统计与复习历史",
        14 to "Concept / Reference / Link",
        15 to "导入导出 / 搜索 / 设置",
        16 to "备份与恢复",
        17 to "其他窗口与对话框"
    )

    /**
     * 90 个窗体的迁移映射。
     * handlers/stubs 来自自动扫描；group 是我按用途归类的。
     */
    val FORMS: List<FormEntry> = listOf(
        // ── 组 1：主窗口与导航 ──
        FormEntry("uSMMain", "TSMMain", "主窗口：菜单栏+工具栏+状态栏", 1, 454, 34, 110.3),
        FormEntry("uStatBar", "TStatBar", "状态栏", 1, 9, 0, 2.0),
        FormEntry("uAncestors", "TAncestors", "祖先元素导航", 1, 12, 0, 3.0),
        FormEntry("uBack", "TBack", "返回历史", 1, 8, 0, 2.5),

        // ── 组 2：集合管理 ──
        FormEntry("uLoginDialog", "TLoginDialog", "集合登录", 2, 5, 0, 1.5),
        FormEntry("uPasswordDialog", "TPasswordDialog", "密码", 2, 5, 0, 1.2),
        FormEntry("uPasswordDlg", "TPasswordDlg", "密码2", 2, 5, 0, 1.0),

        // ── 组 3：知识树 ──
        FormEntry("uContents", "TContents", "知识树 Contents", 3, 187, 16, 32.6),

        // ── 组 4：Browser ──
        FormEntry("uBrowser", "TBrowser", "元素浏览器", 4, 199, 5, 32.6),
        FormEntry("uVBrowser", "TVBrowser", "可视化浏览器", 4, 15, 0, 4.0),
        FormEntry("uMyFindDlg", "TMyFindDlg", "查找元素", 4, 22, 0, 6.0),
        FormEntry("uMyReplaceDlg", "TMyReplaceDlg", "替换", 4, 18, 0, 5.0),
        FormEntry("uTargetDlg", "TTargetDlg", "选择目标", 4, 14, 0, 3.5),

        // ── 组 5：Element 阅读与编辑 ──
        FormEntry("uElWind", "TElWind", "元素窗口（阅读+编辑）", 5, 411, 100, 222.0),
        FormEntry("uElDataWind", "TElDataWind", "元素数据", 5, 20, 0, 5.0),
        FormEntry("uElParamDlg", "TElParamDlg", "元素参数", 5, 25, 0, 6.0),
        FormEntry("uElementFilter", "TElementFilter", "元素筛选", 5, 30, 0, 8.0),
        FormEntry("uTitleEdit", "TTitleEdit", "编辑标题", 5, 6, 0, 1.5),
        FormEntry("uHTMLForm", "THTMLForm", "HTML 导出", 5, 10, 0, 3.0),
        FormEntry("uHitEditor", "THitEditor", "命中区编辑", 5, 15, 0, 4.0),

        // ── 组 6/7：学习（共用 uLearnForm） ──
        FormEntry("uLearnForm", "TLearnForm", "学习面板（Topic+Item）", 6, 120, 0, 40.0),

        // ── 组 8：Extract / Cloze ──
        FormEntry("uAddTranscription", "TAddTranscription", "添加读音", 8, 8, 0, 2.0),
        FormEntry("uClozeDlg", "TClozeDlg", "挖空对话框", 8, 10, 0, 3.0),

        // ── 组 9：优先级 ──
        FormEntry("uPriorityDlg", "TPriorityDlg", "元素优先级", 9, 21, 0, 6.1),
        FormEntry("uSpreadPrioritiesDlg", "TSpreadPrioritiesDlg", "展开优先级", 9, 18, 0, 5.0),
        FormEntry("uOrderEditor", "TOrderEditor", "顺序编辑", 9, 12, 0, 3.5),

        // ── 组 10：Auto-postpone ──
        FormEntry("uPostponeDlg", "TPostponeDlg", "推迟设置", 10, 18, 0, 14.9),
        FormEntry("uMercyForm", "TMercyForm", "仁慈重排", 10, 25, 0, 7.0),
        FormEntry("uMercyOptions", "TMercyOptions", "重排参数", 10, 15, 0, 4.0),

        // ── 组 11：学习队列 ──
        FormEntry("uSetPendingDlg", "TSetPendingDlg", "待学队列", 11, 7, 0, 2.7),
        FormEntry("uLearnBarDlg", "TLearnBarDlg", "学习工具条", 11, 8, 0, 2.0),

        // ── 组 12：Workload ──
        FormEntry("uWorkload", "TWorkload", "工作负载", 12, 20, 0, 6.0),
        FormEntry("uWorkloadForm", "TWorkloadForm", "负载图表", 12, 15, 0, 5.0),
        FormEntry("uSimDlg", "TSimDlg", "学习模拟", 12, 25, 0, 8.0),

        // ── 组 13：统计与历史 ──
        FormEntry("uStats", "TStats", "统计", 13, 30, 0, 9.0),
        FormEntry("uRepHistoryForm", "TRepHistoryForm", "复习历史", 13, 12, 0, 2.1),
        FormEntry("uRepGraphDlg", "TRepGraphDlg", "复习曲线", 13, 5, 0, 1.2),
        FormEntry("uRepSimDlg", "TRepSimDlg", "重复模拟", 13, 7, 0, 2.1),
        FormEntry("uRepSortDlg", "TRepSortDlg", "重复排序", 13, 9, 0, 6.0),
        FormEntry("uMemForm", "TMemForm", "记忆时间线", 13, 15, 0, 5.0),
        FormEntry("uShowTimeDialog", "TShowTimeDialog", "时间显示", 13, 7, 0, 6.1),

        // ── 组 14：Concept / Reference / Link ──
        FormEntry("uConceptEditor", "TConceptEditor", "概念编辑", 14, 14, 3, 3.5),
        FormEntry("uConceptMapForm", "TConceptMapForm", "概念图", 14, 20, 0, 6.0),
        FormEntry("uConceptSelectBox", "TConceptSelectBox", "概念选择", 14, 21, 1, 2.7),
        FormEntry("uRegistryForm", "TRegistryForm", "注册表编辑", 14, 125, 11, 27.0),
        FormEntry("uElParamDlg2", "TElParamDlg2", "链接参数", 14, 5, 0, 1.5),

        // ── 组 15：导入导出/搜索/设置 ──
        FormEntry("uBrImp", "TBrImp", "网页导入", 15, 61, 4, 12.9),
        FormEntry("uWebDlg", "TWebDlg", "网页文章", 15, 32, 6, 8.0),
        FormEntry("uImportTXTDlg", "TImportTXTDlg", "文本导入", 15, 18, 0, 5.0),
        FormEntry("uImportMailDlg", "TImportMailDlg", "邮件导入", 15, 19, 0, 5.0),
        FormEntry("uFileBrowser", "TFileBrowser", "文件浏览", 15, 24, 0, 6.0),
        FormEntry("uPlayerForm", "TPlayerForm", "播放器", 15, 37, 0, 17.1),
        FormEntry("uOptions", "TOptions", "选项", 15, 32, 0, 10.0),
        FormEntry("uScriptEditor", "TScriptEditor", "脚本编辑", 15, 46, 0, 17.6),
        FormEntry("uCommanderDlg", "TCommanderDlg", "命令面板", 15, 14, 0, 4.0),
        FormEntry("uURLOpenDlg", "TURLOpenDlg", "打开链接", 15, 8, 0, 2.0),
        FormEntry("uLocalizationDlg", "TLocalizationDlg", "本地化", 15, 12, 0, 3.5),
        FormEntry("uTranslationDlg", "TTranslationDlg", "翻译", 15, 10, 0, 3.0),
        FormEntry("uAnalysisDlg", "TAnalysisDlg", "分析", 15, 36, 0, 12.0),
        FormEntry("uRotateForm", "TRotateForm", "3D 曲面", 15, 25, 0, 5.6),
        FormEntry("uImgScaler", "TImgScaler", "图片缩放", 15, 12, 0, 3.5),
        FormEntry("uImgDown", "TImgDown", "下载图片", 15, 14, 0, 4.0),
        FormEntry("uChangeCompSize", "TChangeCompSize", "改组件尺寸", 15, 10, 0, 2.5),
        FormEntry("uAlignDlg", "TAlignDlg", "对齐", 15, 12, 0, 3.0),
        FormEntry("uLayoutDlg", "TLayoutDlg", "布局", 15, 15, 0, 4.0),
        FormEntry("uTileDlg", "TTileDlg", "平铺", 15, 10, 0, 2.5),
        FormEntry("uGetIntervalDlg", "TGetIntervalDlg", "间隔输入", 15, 6, 0, 2.0),
        FormEntry("uInputDlg", "TInputDlg", "文本输入", 15, 5, 0, 1.5),
        FormEntry("uChoicesDlg", "TChoicesDlg", "多选", 15, 7, 0, 2.0),
        FormEntry("uChecksDlg", "TChecksDlg", "复选", 15, 7, 0, 2.0),
        FormEntry("uInfoDialog", "TInfoDialog", "信息", 15, 4, 0, 1.0),

        // ── 组 16：备份与恢复 ──
        FormEntry("uRecoveryDialog", "TRecoveryDialog", "集合恢复", 16, 25, 0, 7.0),
        FormEntry("uProgressBox", "TProgressBox", "进度框", 16, 9, 0, 3.8),

        // ── 组 17：其他 ──
        FormEntry("uAboutBox", "TAboutBox", "关于", 17, 3, 0, 1.0),
        FormEntry("uSleepForm", "TSleepForm", "睡眠优化（已排除）", 17, 96, 76, 24.8, Status.DROPPED),
        FormEntry("uSleepGraph", "TSleepGraph", "睡眠图", 17, 10, 0, 3.0),
        FormEntry("uPlanDlg", "TPlanDlg", "计划", 17, 78, 0, 13.6),
        FormEntry("uPlanParamDlg", "TPlanParamDlg", "计划参数", 17, 10, 0, 2.7),
        FormEntry("uTaskManager", "TTaskManager", "任务管理", 17, 30, 0, 8.0),
        FormEntry("uTasklistEditor", "TTasklistEditor", "任务列表", 17, 20, 0, 5.0),
        FormEntry("uQuestions", "TQuestions", "问卷", 17, 15, 0, 4.0),
        FormEntry("uQODDlg", "TQODDlg", "每日一问", 17, 12, 0, 3.5),
        FormEntry("uContributions", "TContributions", "贡献", 17, 10, 0, 2.5),
        FormEntry("uFAQDlg", "TFAQDlg", "FAQ", 17, 10, 0, 3.0),
        FormEntry("uPleaseDlg", "TPleaseDlg", "注册提示", 17, 7, 0, 5.4),
        FormEntry("uRegistrationForm", "TRegistrationForm", "注册", 17, 10, 0, 3.7),
        FormEntry("uStylesheetEditor", "TStylesheetEditor", "样式表", 17, 15, 0, 4.5),
        FormEntry("uSpellDlg", "TSpellDlg", "拼写检查", 17, 12, 0, 3.0),
        FormEntry("uMsgDialog", "TMsgDialog", "消息", 17, 5, 0, 1.5),
        FormEntry("uComponentEditor2", "TComponentEditor", "组件编辑", 17, 8, 0, 2.0),
        FormEntry("uThemeTestDlg", "TThemeTestDlg", "主题测试", 17, 5, 0, 1.5),
        FormEntry("uXMLExportDialog", "TXMLExportDialog", "XML 导出", 17, 10, 0, 3.0)
    )

    /** 按组统计 */
    fun summaryByGroup(): Map<Int, Triple<Int, Int, Int>> {
        // (窗体数, 处理器数, 未接数)
        return FORMS.groupBy { it.group }.mapValues { (_, list) ->
            Triple(list.size, list.sumOf { it.handlers }, list.sumOf { it.stubs })
        }
    }

    fun progress(): Triple<Int, Int, Int> {
        val total = FORMS.count { it.status != Status.DROPPED }
        val migrated = FORMS.count { it.status == Status.MIGRATED || it.status == Status.MERGED }
        val dropped = FORMS.count { it.status == Status.DROPPED }
        return Triple(migrated, total, dropped)
    }
}
