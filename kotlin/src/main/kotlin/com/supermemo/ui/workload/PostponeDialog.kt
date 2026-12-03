package com.supermemo.ui.workload

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.RadioButton
import androidx.compose.material.RadioButtonDefaults
import androidx.compose.material.Slider
import androidx.compose.material.SliderDefaults
import androidx.compose.material.Surface
import androidx.compose.material.Switch
import androidx.compose.material.SwitchDefaults
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.PostponeMode
import com.supermemo.core.PostponeParams
import com.supermemo.core.PostponeStats
import com.supermemo.core.StatsAndWorkload
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.IconAction
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip
import kotlin.math.roundToInt

/**
 * ═══════════════════════════════════════════════════════════════
 *  Auto-postpone 对话框（ORIGINAL 原版公式 / FSRS 负载调平）
 * ═══════════════════════════════════════════════════════════════
 *
 * 流程（**先模拟、后写盘**）：
 *   1. 调参数 → 点「模拟预览」：内部用 `simulate = true` 跑一遍
 *      [StatsAndWorkload.autoPostpone]，**一个字节都不写**；
 *   2. 预览把「推平前（折线）/ 推平后（柱）」画在同一个坐标系里，
 *      并给出 可推 / 会改 / 最大推迟 / burden 前后；
 *   3. 用户确认后点「确认推迟」，才用 `simulate = false` 真写盘
 *      （+16 / +34 / repetitions.dat / workload.dat，一次两阶段提交）。
 *
 * ── 给用户的公式提示（与原版一致） ─────────────────────────────────
 * ```
 *   ORIGINAL: elapsed = max(今天 − 上次重复日, +16 interval)
 *             d0      = Round(elapsed × (1 + delay%)) − elapsed
 *             delta   = clamp(Round(2 × d0 × √(优先级% / 100)), min, max)
 *             new     = elapsed + delta（夹的是 delta，不是结果）
 *   FSRS:     每卡 R(d) ≥ RMin；d ≤ d0×(1+delay%)；d ≥ d0
 *             目标 min Σ(每天负载 − 均值)² + γΣ(偏移/d0)²
 * ```
 * delay% 越大推得越远；min/max 是 **delta 的下/上界**（不是最终间隔）。
 */
@Composable
fun PostponeDialog(
    store: StatsAndWorkload?,
    onApply: (PostponeParams) -> Unit = {},
    onDismiss: () -> Unit = {},
    initial: PostponeParams = PostponeParams(),
    runPreviewOnStart: Boolean = false
) {
    val colors = AppTheme.colors
    var delay by remember { mutableStateOf(initial.delayPercent.coerceIn(0, 200)) }
    var minDelta by remember { mutableStateOf(initial.minInterval.coerceIn(1, 30)) }
    var maxUnlimited by remember { mutableStateOf(initial.maxInterval >= 36500) }
    var maxSlider by remember {
        mutableStateOf(if (initial.maxInterval >= 36500) 120 else initial.maxInterval.coerceIn(1, 365))
    }
    var mode by remember { mutableStateOf(initial.mode) }
    var priorityLimit by remember { mutableStateOf(initial.priorityLimit.coerceIn(0, 30)) }
    var dilute by remember { mutableStateOf(initial.dilute) }
    var preview by remember { mutableStateOf<PostponeStats?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var wrote by remember { mutableStateOf(false) }

    fun params(simulate: Boolean) = PostponeParams(
        delayPercent = delay,
        minInterval = minDelta,
        maxInterval = if (maxUnlimited) 36500 else maxSlider,
        priorityLimit = priorityLimit,
        dilute = dilute,
        mode = mode,
        simulate = simulate
    )

    fun runPreview() {
        if (store == null) {
            message = "没有打开集合：无法模拟"
            return
        }
        val p = store.autoPostpone(params(true))
        preview = p
        wrote = false
        message = "预览：将推迟 ${p.changed} / ${p.total} 张（simulate=true，未写盘）"
    }

    fun runApply() {
        if (store == null) {
            message = "没有打开集合：无法写盘"
            return
        }
        val p = store.autoPostpone(params(false))
        preview = p
        wrote = true
        message = "已写入：${p.changed} 张卡（+16 interval / +34 ratio / " +
            "repetitions.dat / workload.dat，一次提交）"
        onApply(params(false))
    }

    LaunchedEffect(runPreviewOnStart) {
        if (runPreviewOnStart) runPreview()
    }

    Box(
        Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.30f)),
        contentAlignment = Alignment.Center
    ) {
        Surface(
            modifier = Modifier.width(860.dp).heightIn(max = 920.dp),
            color = colors.surface,
            shape = RoundedCornerShape(Rad.l),
            border = BorderStroke(1.dp, colors.border),
            elevation = 14.dp
        ) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .padding(Sp.l)
            ) {
                // ── 标题 ──
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text(
                        "Auto-postpone · 推迟到期材料",
                        fontSize = 16.sp,
                        fontWeight = FontWeight.Bold,
                        color = colors.textPrimary
                    )
                    Spacer(Modifier.width(Sp.s))
                    SmallPill("先模拟，再写盘", colors.warning)
                    Spacer(Modifier.weight(1f))
                    IconAction(Icons.Default.Close, "关闭") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.s))
                Text(
                    "ORIGINAL：elapsed = max(今天−上次重复日, interval)；" +
                        "d0 = Round(elapsed×(1+delay%))−elapsed；" +
                        "delta = clamp(Round(2·d0·√(优先级%/100)), min, max)；new = elapsed+delta。" +
                        "  FSRS：每卡 R(d) ≥ 0.9、d ≤ d0×(1+delay%)、d ≥ d0，目标是把每天负载摊平。",
                    fontSize = 11.sp,
                    color = colors.textSecondary,
                    lineHeight = 16.sp
                )
                Spacer(Modifier.height(Sp.m))
                HLine()
                Spacer(Modifier.height(Sp.m))

                // ── 模式 ──
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("模式", fontSize = 12.sp, color = colors.textSecondary, modifier = Modifier.width(120.dp))
                    ModeChoice("ORIGINAL（原版公式）", mode == PostponeMode.ORIGINAL) {
                        mode = PostponeMode.ORIGINAL
                    }
                    Spacer(Modifier.width(Sp.l))
                    ModeChoice("FSRS（负载调平）", mode == PostponeMode.FSRS) {
                        mode = PostponeMode.FSRS
                    }
                    Spacer(Modifier.weight(1f))
                    SmallPill(
                        if (mode == PostponeMode.ORIGINAL) "确定性公式 + 抖动（仅真推迟时）"
                        else "R ≥ 0.9 · γ = 1.0",
                        colors.textSecondary
                    )
                }
                Spacer(Modifier.height(Sp.s))

                // ── 参数 ──
                SliderRow("Delay", delay, 0..200, " %") { delay = it }
                SliderRow("Min delta", minDelta, 1..30, " 天") { minDelta = it }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Max delta", fontSize = 12.sp, color = colors.textSecondary, modifier = Modifier.width(120.dp))
                    if (maxUnlimited) {
                        Text(
                            "不设上限（36500 天）",
                            fontSize = 12.sp,
                            color = colors.textPrimary,
                            modifier = Modifier.weight(1f).padding(horizontal = Sp.s)
                        )
                    } else {
                        Slider(
                            value = maxSlider.toFloat(),
                            onValueChange = { maxSlider = it.roundToInt() },
                            valueRange = 1f..365f,
                            modifier = Modifier.weight(1f).padding(horizontal = Sp.s),
                            colors = SliderDefaults.colors(
                                thumbColor = colors.primary,
                                activeTrackColor = colors.primary
                            )
                        )
                        Text(
                            "$maxSlider 天",
                            fontSize = 12.sp,
                            color = colors.textPrimary,
                            fontFamily = FontFamily.Monospace,
                            modifier = Modifier.width(64.dp)
                        )
                    }
                    Switch(
                        checked = maxUnlimited,
                        onCheckedChange = { maxUnlimited = it },
                        colors = SwitchDefaults.colors(checkedThumbColor = colors.primary)
                    )
                }
                SliderRow("Priority limit", priorityLimit, 0..30, " 个") { priorityLimit = it }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Dilute", fontSize = 12.sp, color = colors.textSecondary, modifier = Modifier.width(120.dp))
                    Text(
                        "连未到期的元素一起推（原版 dilute 行为）",
                        fontSize = 12.sp,
                        color = colors.textPrimary
                    )
                    Spacer(Modifier.weight(1f))
                    Switch(
                        checked = dilute,
                        onCheckedChange = { dilute = it },
                        colors = SwitchDefaults.colors(checkedThumbColor = colors.primary)
                    )
                }

                Spacer(Modifier.height(Sp.m))
                HLine()
                Spacer(Modifier.height(Sp.m))

                // ── 按钮 ──
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text(
                        message ?: "提示：先点「模拟预览」看推平效果，确认后才会写盘",
                        fontSize = 11.5.sp,
                        color = if (wrote) colors.success else colors.textSecondary,
                        modifier = Modifier.weight(1f)
                    )
                    SecondaryButton(text = "模拟预览", onClick = { runPreview() })
                    Spacer(Modifier.width(Sp.s))
                    PrimaryButton(
                        text = if (wrote) "已写入" else "确认推迟（写盘）",
                        enabled = preview != null && !wrote,
                        onClick = { runApply() }
                    )
                    Spacer(Modifier.width(Sp.s))
                    SecondaryButton(text = "取消", onClick = onDismiss)
                }

                // ── 预览 / 结果 ──
                preview?.let { p ->
                    Spacer(Modifier.height(Sp.m))
                    Surface(
                        color = if (wrote) colors.successBg else colors.primaryBg,
                        shape = RoundedCornerShape(Rad.m),
                        border = BorderStroke(
                            1.dp,
                            if (wrote) colors.success.copy(alpha = 0.4f)
                            else colors.primary.copy(alpha = 0.3f)
                        )
                    ) {
                        Column(Modifier.fillMaxWidth().padding(Sp.m)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    if (wrote) "已写入结果"
                                    else "模拟预览（simulate = true，一个字节都没写）",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    color = if (wrote) colors.success else colors.primary
                                )
                                Spacer(Modifier.weight(1f))
                                StatChip("可推", "${p.changed} / ${p.total}", colors.primary)
                                Spacer(Modifier.width(Sp.s))
                                StatChip("最大推迟", "+${p.maxChange} 天", colors.warning)
                                Spacer(Modifier.width(Sp.s))
                                StatChip("burden", "${p.burdenBefore} → ${p.burdenAfter}", colors.success)
                            }
                            Spacer(Modifier.height(Sp.s))
                            WorkloadChart(
                                days = p.loadAfter,
                                title = "未来 30 天：推平前（折线） vs 推平后（柱）",
                                subtitle = "第 0 天 ${p.loadBefore.firstOrNull()?.total ?: 0} 张 → " +
                                    "${p.loadAfter.firstOrNull()?.total ?: 0} 张",
                                overlay = p.loadBefore,
                                overlayLabel = "推平前",
                                barLabel = "推平后",
                                height = 150.dp
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ModeChoice(text: String, selected: Boolean, onSelect: () -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        RadioButton(
            selected = selected,
            onClick = onSelect,
            colors = RadioButtonDefaults.colors(selectedColor = AppTheme.colors.primary)
        )
        Text(text, fontSize = 12.sp, color = AppTheme.colors.textPrimary)
    }
}

@Composable
private fun SliderRow(
    label: String,
    value: Int,
    range: IntRange,
    suffix: String,
    onValue: (Int) -> Unit
) {
    val colors = AppTheme.colors
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 12.sp, color = colors.textSecondary, modifier = Modifier.width(120.dp))
        Slider(
            value = value.toFloat(),
            onValueChange = { onValue(it.roundToInt().coerceIn(range.first, range.last)) },
            valueRange = range.first.toFloat()..range.last.toFloat(),
            modifier = Modifier.weight(1f).padding(horizontal = Sp.s),
            colors = SliderDefaults.colors(
                thumbColor = colors.primary,
                activeTrackColor = colors.primary
            )
        )
        Text(
            "$value$suffix",
            fontSize = 12.sp,
            color = colors.textPrimary,
            fontFamily = FontFamily.Monospace,
            modifier = Modifier.width(64.dp)
        )
    }
}
