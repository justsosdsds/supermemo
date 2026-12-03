package com.supermemo.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.Slider
import androidx.compose.material.SliderDefaults
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.FsrsEngine
import com.supermemo.core.FsrsFitReport
import com.supermemo.core.FsrsOptimizer
import com.supermemo.core.FsrsParams
import com.supermemo.core.SchedulerMode
import com.supermemo.engine.FsrsOptimizerImpl
import com.supermemo.engine.StoredFsrsParams
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import java.awt.Cursor
import java.util.prefs.Preferences
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  设置 → FSRS 面板
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 四块：
 *   1. 调度器选择（SM_ORIGINAL / FSRS）
 *   2. 目标保留率滑块（0.70 .. 0.98，默认 0.90）
 *   3. 参数来源（默认参数 / 拟合参数 + 拟合日期 + 样本数）
 *   4. 「优化参数」+「恢复默认参数」
 *
 * 所有按钮都调真的 [FsrsOptimizer]（默认是 [FsrsOptimizerImpl]，
 * 它直接读集合的 RepetitionHistory.dat、写 fsrs-core 的 info/fsrs_params.dat）；
 * 没有假数据、没有假按钮。拟合在后台线程跑，不阻塞 UI。
 *
 * 接线（lead）：
 * ```
 *   FsrsPanel(
 *       rootPath = controller.collectionPath,
 *       optimizer = FsrsFitter.forRoot(controller.collectionPath),
 *       engine = controller.fsrsEngine,              // 或 FsrsScheduler
 *       modifier = Modifier.fillMaxWidth(),
 *       onModeChanged = { controller.setSchedulerMode(it) },
 *       onRetentionChanged = { controller.setDesiredRetention(it) },
 *       onParamsApplied = { params -> controller.applyFsrsParams(params) }
 *   )
 * ```
 * 注意：本面板**不持有** AppController，也不改任何别的文件。
 */
@Composable
fun FsrsPanel(
    rootPath: String?,
    optimizer: FsrsOptimizer?,
    engine: FsrsEngine?,
    modifier: Modifier = Modifier,
    onModeChanged: (SchedulerMode) -> Unit = {},
    onRetentionChanged: (Double) -> Unit = {},
    onParamsApplied: (FsrsParams) -> Unit = {}
) {
    val impl = optimizer as? FsrsOptimizerImpl
    var refresh by remember { mutableStateOf(0) }
    var mode by remember { mutableStateOf(FsrsUiPrefs.loadMode()) }
    var retention by remember { mutableStateOf(FsrsUiPrefs.loadRetention()) }
    var confirming by remember { mutableStateOf(false) }
    var fitting by remember { mutableStateOf(false) }
    var lastReport by remember { mutableStateOf<FsrsFitReport?>(null) }
    var actionMessage by remember { mutableStateOf<String?>(null) }

    val reviewCount = remember(rootPath, refresh) { impl?.countReviews() ?: 0 }
    val stored: StoredFsrsParams? = remember(rootPath, refresh) { impl?.stored() }
    val effective: FsrsParams = stored?.params ?: engine?.params ?: FsrsParams.DEFAULT
    val scope = rememberCoroutineScope()

    Column(modifier.verticalScroll(rememberScrollState())) {

        // ── 1. 调度器 ────────────────────────────────────────────────
        PanelGroup("记忆算法")
        Text(
            "Item 的复习间隔由哪套公式决定。Topic 的阅读调度不受这里影响。",
            fontSize = 10.5.sp,
            color = AppTheme.colors.textDisabled,
            lineHeight = 15.sp
        )
        Spacer(Modifier.height(Sp.s))
        Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
            ModeChip(
                label = "原版 SM",
                selected = mode == SchedulerMode.SM_ORIGINAL,
                onClick = {
                    mode = SchedulerMode.SM_ORIGINAL
                    FsrsUiPrefs.saveMode(mode)
                    onModeChanged(mode)
                }
            )
            ModeChip(
                label = "FSRS-6",
                selected = mode == SchedulerMode.FSRS,
                onClick = {
                    mode = SchedulerMode.FSRS
                    FsrsUiPrefs.saveMode(mode)
                    onModeChanged(mode)
                }
            )
        }
        Spacer(Modifier.height(Sp.xs))
        Text(
            if (mode == SchedulerMode.FSRS) {
                "FSRS-6：S/D/R 三状态；目标保留率越高，自动反推的间隔越短。"
            } else {
                "原版 SuperMemo：AF 递推 + ceil(old interval × AF)，保留阶段 1-5 的对照行为。"
            },
            fontSize = 10.5.sp,
            color = AppTheme.colors.textSecondary,
            lineHeight = 15.sp
        )

        Spacer(Modifier.height(Sp.m))
        HLine()
        Spacer(Modifier.height(Sp.m))

        // ── 2. 目标保留率 ─────────────────────────────────────────────
        PanelGroup("目标保留率")
        Row(verticalAlignment = Alignment.CenterVertically) {
            Slider(
                value = retention.toFloat(),
                onValueChange = {
                    retention = it.toDouble().coerceIn(0.70, 0.98)
                    FsrsUiPrefs.saveRetention(retention)
                    onRetentionChanged(retention)
                },
                valueRange = 0.70f..0.98f,
                steps = 27,
                modifier = Modifier.weight(1f),
                colors = SliderDefaults.colors(thumbColor = AppTheme.colors.primary)
            )
            Spacer(Modifier.width(Sp.s))
            Text(
                "${(retention * 100).roundToInt()}%",
                fontSize = 14.sp,
                fontWeight = FontWeight.Bold,
                color = AppTheme.colors.primary,
                modifier = Modifier.width(48.dp)
            )
        }
        Text(
            when {
                retention >= 0.93 -> "保留率很高 → 间隔会明显变短、复习更频繁（更稳，但负担更大）。"
                retention <= 0.85 -> "保留率偏低 → 间隔会变长、复习更少（负担小，但遗忘更多）。"
                else -> "0.90 是 FSRS 官方默认；调高间隔变短，调低间隔变长。"
            },
            fontSize = 10.5.sp,
            color = AppTheme.colors.textSecondary,
            lineHeight = 15.sp
        )

        Spacer(Modifier.height(Sp.m))
        HLine()
        Spacer(Modifier.height(Sp.m))

        // ── 3. 参数来源 ──────────────────────────────────────────────
        PanelGroup("个性化参数")
        val sourceText = when {
            stored != null -> "拟合参数（拟合于 ${stored.fittedAt.ifBlank { "未知日期" }}，" +
                "${stored.reviewCount} 条复习）"
            else -> "默认参数（FSRS-6 官方 w[0..20]）"
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier
                    .background(
                        if (stored != null) AppTheme.colors.successBg else AppTheme.colors.surfaceAlt,
                        RoundedCornerShape(6.dp)
                    )
                    .padding(horizontal = 8.dp, vertical = 4.dp)
            ) {
                Text(
                    if (stored != null) "已拟合" else "默认",
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (stored != null) AppTheme.colors.success else AppTheme.colors.textSecondary
                )
            }
            Spacer(Modifier.width(Sp.s))
            Text(
                "参数来源：$sourceText",
                fontSize = 11.5.sp,
                color = AppTheme.colors.textPrimary
            )
        }
        Spacer(Modifier.height(4.dp))
        Text(
            "w[2] 初始稳定性 = ${fmt4(effective.w[2])} · " +
                "w[20] 遗忘曲线衰减 = ${fmt4(effective.w[20])}",
            fontSize = 10.sp,
            color = AppTheme.colors.textDisabled
        )
        Spacer(Modifier.height(Sp.s))

        Text(
            if (rootPath.isNullOrBlank()) {
                "未打开集合，无法拟合（需要 info/RepetitionHistory.dat）"
            } else {
                "当前集合有 $reviewCount 条可用于拟合的 Item 复习记录" +
                    if (reviewCount < 200) "（至少需要 200 条）" else ""
            },
            fontSize = 10.5.sp,
            color = if (reviewCount in 1..199) AppTheme.colors.warning else AppTheme.colors.textSecondary
        )
        Spacer(Modifier.height(Sp.s))

        Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
            PrimaryButton(
                text = if (fitting) "拟合中…" else "优化参数",
                enabled = impl != null && !fitting && reviewCount >= 200,
                onClick = { confirming = true }
            )
            SecondaryButton(
                text = "恢复默认参数",
                enabled = impl != null && stored != null && !fitting,
                onClick = {
                    actionMessage = null
                    val ok = impl?.resetToDefault() ?: false
                    refresh++
                    if (ok) {
                        onParamsApplied(FsrsParams.DEFAULT)
                        actionMessage = "已删除拟合参数，回到 FSRS-6 默认参数。"
                    } else {
                        actionMessage = "恢复默认失败：参数文件删除被拒绝。"
                    }
                }
            )
        }
        if (fitting) {
            Spacer(Modifier.height(Sp.xs))
            Text(
                "后台线程拟合中：抽样最多 2000 条、最多 100 轮坐标下降，通常几秒。",
                fontSize = 10.5.sp,
                color = AppTheme.colors.primary
            )
        }

        // 拟合结果
        lastReport?.let { report ->
            Spacer(Modifier.height(Sp.s))
            val ok = report.ok
            Box(
                Modifier
                    .fillMaxWidth()
                    .background(
                        if (ok) AppTheme.colors.successBg else AppTheme.colors.warningBg,
                        RoundedCornerShape(6.dp)
                    )
                    .padding(Sp.s)
            ) {
                Column {
                    Text(
                        if (ok) "拟合完成" else "未采用拟合参数",
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (ok) AppTheme.colors.success else AppTheme.colors.warning
                    )
                    Spacer(Modifier.height(2.dp))
                    report.messages.forEach { line ->
                        Text(
                            line,
                            fontSize = 10.5.sp,
                            color = AppTheme.colors.textSecondary,
                            lineHeight = 15.sp
                        )
                    }
                }
            }
        }
        actionMessage?.let { msg ->
            Spacer(Modifier.height(Sp.s))
            Text(msg, fontSize = 10.5.sp, color = AppTheme.colors.textSecondary, lineHeight = 15.sp)
        }

        Spacer(Modifier.height(Sp.m))
        HLine()
        Spacer(Modifier.height(Sp.s))
        Text(
            "拟合目标：二元交叉熵；y = 1 当原版评分 >= Pass(3)。" +
                "参数写入 fsrs-core 的 info/fsrs_params.dat，调度器下一次 review 立即生效。",
            fontSize = 10.sp,
            color = AppTheme.colors.textDisabled,
            lineHeight = 14.sp
        )
    }

    // ── 拟合确认框 ───────────────────────────────────────────────────
    if (confirming) {
        AlertDialog(
            onDismissRequest = { confirming = false },
            title = {
                Text("优化 FSRS 参数", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
            },
            text = {
                Column {
                    Text(
                        "将用 $reviewCount 条复习记录拟合（抽样上限 2000 条）。",
                        fontSize = 12.sp,
                        color = AppTheme.colors.textPrimary
                    )
                    Spacer(Modifier.height(Sp.xs))
                    Text(
                        "拟合会在后台跑几秒。结果只有满足以下条件才采用：\n" +
                            "  · 样本 >= 200 条\n" +
                            "  · loss 至少下降 1%\n" +
                            "  · 每个参数都在安全范围内",
                        fontSize = 10.5.sp,
                        color = AppTheme.colors.textSecondary,
                        lineHeight = 16.sp
                    )
                    Spacer(Modifier.height(Sp.xs))
                    Text(
                        "如果不满足，会显示原因并保留当前参数。",
                        fontSize = 10.5.sp,
                        color = AppTheme.colors.textDisabled
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        confirming = false
                        if (impl == null) return@TextButton
                        fitting = true
                        actionMessage = null
                        scope.launch {
                            val report = withContext(Dispatchers.Default) {
                                runCatching { impl.fit(0, false) }.getOrElse { e ->
                                    FsrsFitReport(
                                        ok = false,
                                        reviews = reviewCount,
                                        cards = 0,
                                        beforeLoss = 0.0,
                                        afterLoss = 0.0,
                                        params = FsrsParams.DEFAULT,
                                        messages = listOf("拟合异常：${e.message ?: e.javaClass.simpleName}")
                                    )
                                }
                            }
                            lastReport = report
                            fitting = false
                            refresh++
                            if (report.ok) onParamsApplied(report.params)
                        }
                    }
                ) { Text("开始拟合", color = AppTheme.colors.primary, fontWeight = FontWeight.Medium) }
            },
            dismissButton = {
                TextButton(onClick = { confirming = false }) {
                    Text("取消", color = AppTheme.colors.textSecondary)
                }
            },
            shape = RoundedCornerShape(12.dp),
            backgroundColor = AppTheme.colors.surface,
            contentColor = AppTheme.colors.textPrimary
        )
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  小部件
// ══════════════════════════════════════════════════════════════════════════

@Composable
private fun PanelGroup(text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            text,
            fontSize = 11.sp,
            fontWeight = FontWeight.Bold,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.padding(vertical = 4.dp)
        )
        Spacer(Modifier.width(6.dp))
        Box(Modifier.weight(1f).height(1.dp).background(AppTheme.colors.border))
    }
    Spacer(Modifier.height(4.dp))
}

@Composable
private fun ModeChip(label: String, selected: Boolean, onClick: () -> Unit) {
    Box(
        Modifier
            .height(30.dp)
            .background(
                if (selected) AppTheme.colors.primaryBg else AppTheme.colors.surfaceAlt,
                RoundedCornerShape(6.dp)
            )
            .border(
                1.dp,
                if (selected) AppTheme.colors.primary.copy(alpha = 0.65f) else AppTheme.colors.border,
                RoundedCornerShape(6.dp)
            )
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onClick() }
            .padding(horizontal = 12.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            label,
            fontSize = 12.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = if (selected) AppTheme.colors.primary else AppTheme.colors.textSecondary
        )
    }
}

private fun fmt4(v: Double): String =
    String.format(java.util.Locale.ROOT, "%.4f", v).trimEnd('0').trimEnd('.')

/**
 * FSRS 面板的本地设置（落在 HKCU Preferences，不写 collection.ini）。
 * 键名与 fsrs-core 约定一致：`fsrs.mode` / `fsrs.retention`。
 */
internal object FsrsUiPrefs {
    private fun prefs(): Preferences =
        Preferences.userRoot().node("com/supermemo/kotlin/fsrs")

    fun loadMode(): SchedulerMode {
        val raw = runCatching { prefs().get("fsrs.mode", SchedulerMode.SM_ORIGINAL.name) }
            .getOrDefault(SchedulerMode.SM_ORIGINAL.name)
        return runCatching { SchedulerMode.valueOf(raw) }.getOrDefault(SchedulerMode.SM_ORIGINAL)
    }

    fun saveMode(mode: SchedulerMode) {
        runCatching {
            val p = prefs()
            p.put("fsrs.mode", mode.name)
            p.flush()
        }
    }

    fun loadRetention(): Double {
        val v = runCatching { prefs().getFloat("fsrs.retention", 0.90f) }.getOrDefault(0.90f)
        return v.toDouble().coerceIn(0.70, 0.98)
    }

    fun saveRetention(v: Double) {
        runCatching {
            val p = prefs()
            p.putFloat("fsrs.retention", v.coerceIn(0.70, 0.98).toFloat())
            p.flush()
        }
    }
}
