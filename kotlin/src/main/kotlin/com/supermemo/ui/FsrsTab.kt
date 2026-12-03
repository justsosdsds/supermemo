package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.FsrsCard
import com.supermemo.core.FsrsEngine
import com.supermemo.core.FsrsParams
import com.supermemo.data.TDateTime
import com.supermemo.engine.FsrsFitter
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.max

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  右栏「FSRS」只读 tab —— 当前元素的 S / D / R
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 数据全部来自真实的 [FsrsCard]（`info/fsrs.dat`，fsrs-core 的 FsrsStore）：
 *   · 稳定性 S（天）、难度 D（1..10）、当前可提取性 R（0..1）
 *   · 下次复习日期（元素已有的 nextRep，由调用方传入）
 *   · reps / lapses
 *
 * R 优先用传入的 [engine] 算（它带拟合后的参数）；没有 engine 时退回默认参数
 * 的 FSRS-6 公式（`FsrsFitter.defaultRetrievability`），并明确提示「默认参数」。
 *
 * 这个文件只读，不写盘、不改调度状态。接线由 lead 在 MainScreen 的 RightTab 里做。
 *
 * 参数说明（给接线方）：
 *   @param todayDay 集合 0-based 日号（AppController.dayIndex）；用于算 elapsed
 *   @param desiredRetention 目标保留率；默认从 engine 取，engine 为 null 时 0.9
 */
@Composable
fun FsrsTab(
    card: FsrsCard?,
    nextRepTdt: Double,
    todayTdt: Double,
    engine: FsrsEngine?,
    modifier: Modifier = Modifier,
    todayDay: Int = Int.MIN_VALUE,
    desiredRetention: Double = Double.NaN
) {
    val retention = when {
        !desiredRetention.isNaN() -> desiredRetention
        engine != null -> engine.desiredRetention
        else -> 0.9
    }

    Column(modifier.fillMaxHeight()) {
        SectionTitle("FSRS 记忆状态")
        HLine()

        if (card == null || card.isNew) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                EmptyHint(
                    "该元素尚未使用 FSRS 调度",
                    modifier = Modifier.padding(horizontal = Sp.l, vertical = 40.dp)
                )
            }
            return@Column
        }

        // elapsed：优先用真实日号；没传时退回 0（R 会显示 100%，并给提示）
        val elapsedDays = if (todayDay == Int.MIN_VALUE) {
            null
        } else {
            max(0, todayDay - card.lastReviewDay)
        }
        val r: Double = when {
            elapsedDays != null && engine != null ->
                engine.currentRetrievability(card, todayDay)
            elapsedDays != null ->
                FsrsFitter.defaultRetrievability(card.stability, elapsedDays.toDouble())
            engine != null ->
                engine.retrievability(card.stability, 0.0)
            else -> 1.0
        }
        val rColor = when {
            r >= 0.9 -> AppTheme.colors.success
            r >= 0.8 -> AppTheme.colors.warning
            else -> AppTheme.colors.danger
        }

        val nextDate = fmtDate(nextRepTdt)
        val daysUntil = if (nextRepTdt > 0.0 && todayTdt > 0.0) {
            (floor(nextRepTdt) - floor(todayTdt)).toInt()
        } else 0

        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = Sp.m, vertical = Sp.s)
        ) {
            // ── 稳定性 S ──
            BigStat(
                label = "稳定性 S",
                value = fmt1(card.stability),
                unit = "天",
                caption = "记忆强度的时间尺度；S 越大，同样保留率下的间隔越长",
                fraction = stabilityFraction(card.stability),
                color = AppTheme.colors.primary
            )
            Spacer(Modifier.height(Sp.l))

            // ── 难度 D ──
            BigStat(
                label = "难度 D",
                value = fmt1(card.difficulty),
                unit = "/ 10",
                caption = "1 = 很容易，10 = 很难；难度越高，同等复习的稳定性增长越慢",
                fraction = ((card.difficulty - 1.0) / 9.0).coerceIn(0.0, 1.0).toFloat(),
                color = difficultyColor(card.difficulty)
            )
            Spacer(Modifier.height(Sp.l))

            // ── 当前可提取性 R ──
            BigStat(
                label = "当前可提取性 R",
                value = fmtPct(r),
                unit = "",
                caption = if (elapsedDays != null) {
                    if (engine != null) "按当前参数计算（距上次复习 $elapsedDays 天）"
                    else "按默认参数计算（距上次复习 $elapsedDays 天）"
                } else {
                    "缺少今天日号（todayDay），显示为理论值 100%"
                },
                fraction = r.coerceIn(0.0, 1.0).toFloat(),
                color = rColor,
                valueColor = rColor
            )
            Spacer(Modifier.height(Sp.l))

            // ── 下次复习 ──
            InfoLine("下次复习", if (nextDate.isNullOrBlank()) "—" else nextDate)
            InfoLine(
                "距今天",
                when {
                    daysUntil < 0 -> "已逾期 ${-daysUntil} 天"
                    daysUntil == 0 -> "今天"
                    else -> "$daysUntil 天后"
                }
            )
            InfoLine("目标保留率", fmtPct(retention))
            Spacer(Modifier.height(Sp.s))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                StatChip("复习次数", card.reps.toString(), AppTheme.colors.primary)
                StatChip("遗忘次数", card.lapses.toString(), AppTheme.colors.danger)
                StatChip("上次评分", gradeName(card.lastGrade), AppTheme.colors.textSecondary)
            }
            Spacer(Modifier.height(Sp.m))
            Text(
                if (engine != null) "参数来源：当前 FSRS 引擎（可能已应用拟合参数）"
                else "参数来源：默认参数（未注入 FsrsEngine）",
                fontSize = 10.sp,
                color = AppTheme.colors.textDisabled,
                lineHeight = 15.sp
            )
        }

        HLine()
        Text(
            "只读：S/D/R 由 FSRS 维护，评分时更新",
            fontSize = 10.sp,
            color = AppTheme.colors.textDisabled,
            modifier = Modifier.padding(horizontal = Sp.m, vertical = Sp.s)
        )
    }
}

@Composable
private fun BigStat(
    label: String,
    value: String,
    unit: String,
    caption: String,
    fraction: Float,
    color: Color,
    valueColor: Color = AppTheme.colors.textPrimary
) {
    Text(label, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = AppTheme.colors.textSecondary)
    Spacer(Modifier.height(2.dp))
    Row(verticalAlignment = Alignment.Bottom) {
        Text(
            value,
            fontSize = 28.sp,
            fontWeight = FontWeight.Bold,
            color = valueColor
        )
        if (unit.isNotEmpty()) {
            Spacer(Modifier.width(4.dp))
            Text(unit, fontSize = 12.sp, color = AppTheme.colors.textSecondary)
        }
    }
    Spacer(Modifier.height(6.dp))
    ProgressBar(fraction = fraction, color = color)
    Spacer(Modifier.height(4.dp))
    Text(caption, fontSize = 10.sp, color = AppTheme.colors.textDisabled, lineHeight = 14.sp)
}

@Composable
private fun ProgressBar(fraction: Float, color: Color) {
    Box(
        Modifier
            .fillMaxWidth()
            .height(6.dp)
            .background(AppTheme.colors.surfaceAlt, RoundedCornerShape(999.dp))
    ) {
        val f = fraction.coerceIn(0.02f, 1f)
        Box(
            Modifier
                .fillMaxWidth(f)
                .fillMaxHeight()
                .background(color, RoundedCornerShape(999.dp))
        )
    }
}

@Composable
private fun InfoLine(label: String, value: String) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, fontSize = 11.5.sp, color = AppTheme.colors.textSecondary, modifier = Modifier.width(88.dp))
        Text(value, fontSize = 12.sp, color = AppTheme.colors.textPrimary)
    }
}

private fun stabilityFraction(s: Double): Float {
    if (s <= 0.0 || !s.isFinite()) return 0f
    // 对数刻度：1 天 = 0.15 左右，365 天接近满格
    return (log10(1.0 + s) / log10(1.0 + 365.0)).coerceIn(0.0, 1.0).toFloat()
}

@Composable
private fun difficultyColor(d: Double): Color = when {
    d <= 3.5 -> AppTheme.colors.success
    d <= 7.0 -> AppTheme.colors.warning
    else -> AppTheme.colors.danger
}

private fun fmtDate(tdt: Double): String? = runCatching {
    if (tdt <= 0.0) "" else TDateTime.toJavaDate(tdt).toLocalDate().toString()
}.getOrDefault("")

private fun fmt1(v: Double): String = when {
    !v.isFinite() -> "—"
    v >= 1000.0 -> String.format(java.util.Locale.ROOT, "%.0f", v)
    v >= 100.0 -> String.format(java.util.Locale.ROOT, "%.1f", v)
    else -> String.format(java.util.Locale.ROOT, "%.1f", v)
}

private fun fmtPct(v: Double): String = String.format(
    java.util.Locale.ROOT, "%.1f%%", (v.coerceIn(0.0, 1.0) * 100.0)
)

private fun gradeName(g: Int): String = when (g) {
    1 -> "Again"
    2 -> "Hard"
    3 -> "Good"
    4 -> "Easy"
    else -> "—"
}

/** 给接线方：默认参数下的 R（无 engine 时的预览用）。 */
fun fsrsDefaultRetrievability(stability: Double, elapsedDays: Int): Double =
    FsrsFitter.defaultRetrievability(stability, elapsedDays.toDouble())

/** 给接线方：默认参数常量（避免多一处硬编码）。 */
val fsrsDefaultParams: FsrsParams get() = FsrsParams.DEFAULT
