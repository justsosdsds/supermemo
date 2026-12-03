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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementView
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyValue
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.SectionTitle
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.StatChip
import com.supermemo.ui.theme.StateBadge
import com.supermemo.ui.theme.TypeBadge

// ═══════════════════════════════════════════════════════════════
//  右栏：学习属性面板
//
//  显示类型 / reps / interval / AF / lastRep / nextRep / FI / ordinal，
//  并把 Remember / Reschedule / Queue 三个学习命令放在手边
//  —— 按钮全部调用 LearningEngine 的真实方法。
// ═══════════════════════════════════════════════════════════════

@Composable
fun PropertiesPanel(controller: AppController, modifier: Modifier = Modifier) {
    val el = controller.element
    val scroll = rememberScrollState()

    Column(modifier.fillMaxHeight()) {
        SectionTitle("学习属性")
        HLine()

        if (el == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                EmptyHint(
                    if (controller.hasCollection) "从左边知识树选一个元素" else "未打开集合",
                    modifier = Modifier.padding(top = 40.dp)
                )
            }
            return@Column
        }

        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(scroll)
                .padding(horizontal = Sp.m, vertical = Sp.s)
        ) {
            // ── 标题区 ──
            Text(
                el.title.ifBlank { "（无标题）" },
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold,
                color = AppTheme.colors.textPrimary,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(6.dp))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                TypeBadge(el.type)
                StateBadge(el.state, el.isRetired)
                if (controller.isDue(el.slot)) {
                    Box(
                        Modifier
                            .background(AppTheme.colors.warningBg, RoundedCornerShape(999.dp))
                            .padding(horizontal = 7.dp, vertical = 2.dp)
                    ) {
                        Text("今天到期", fontSize = 10.sp, color = AppTheme.colors.warning, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
            Spacer(Modifier.height(Sp.m))

            // ── 调度字段 ──
            PropertyGroupTitle("调度")
            KeyValue("槽位", "#${el.slot}")
            KeyValue("类型", AppController.typeName(el.type))
            KeyValue("状态", stateName(el.state, el.isRetired))
            KeyValue("reps", el.reps.toString())
            KeyValue("间隔", Fmt.days(el.interval))
            KeyValue("AF", Fmt.af(el.af), mono = true)
            KeyValue("遗忘指数", Fmt.percent(el.forgettingIndex))
            KeyValue("上次复习", Fmt.dateTime(el.lastRep))
            KeyValue("下次复习", Fmt.dateTime(el.nextRep))
            KeyValue("相对日期", Fmt.relative(el.nextRep, controller.todayTdt))
            KeyValue("ordinal", Fmt.af(el.ordinal), mono = true)
            Spacer(Modifier.height(Sp.s))

            // ── 集合概览 ──
            PropertyGroupTitle("集合概览")
            val stats = controller.stats
            if (stats == null) {
                Text("—", fontSize = 12.sp, color = AppTheme.colors.textDisabled)
            } else {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    StatChip("活元素", stats.liveElements.toString(), AppTheme.colors.textPrimary)
                    StatChip("队列", stats.queueLength.toString(), AppTheme.colors.primary)
                }
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    StatChip("到期主题", stats.dueTopics.toString(), AppTheme.colors.topic)
                    StatChip("到期条目", stats.dueItems.toString(), AppTheme.colors.item)
                }
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    StatChip("今天负载", stats.todayBurden.toString(), AppTheme.colors.warning)
                    StatChip("第几天", stats.dayNumber.toString(), AppTheme.colors.textSecondary)
                }
            }
            Spacer(Modifier.height(Sp.s))
        }

        HLine()
        // ── 操作按钮 ──
        Column(Modifier.padding(Sp.s)) {
            Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                SecondaryButton(
                    text = "Remember",
                    modifier = Modifier.weight(1f),
                    enabled = controller.engineReady,
                    onClick = { controller.askRemember() }
                )
                SecondaryButton(
                    text = "Reschedule",
                    modifier = Modifier.weight(1f),
                    enabled = controller.engineReady,
                    onClick = { controller.askReschedule() }
                )
            }
            Spacer(Modifier.height(6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                SecondaryButton(
                    text = "加入队列",
                    modifier = Modifier.weight(1f),
                    enabled = controller.engineReady,
                    onClick = { controller.queueElement() }
                )
                SecondaryButton(
                    text = "到队列",
                    modifier = Modifier.weight(1f),
                    enabled = controller.hasCollection,
                    onClick = { controller.selectFromQueue() }
                )
            }
            if (!controller.engineReady && controller.hasCollection) {
                Spacer(Modifier.height(6.dp))
                Text(
                    "学习引擎未接入，命令按钮已禁用",
                    fontSize = 10.5.sp,
                    color = AppTheme.colors.warning
                )
            }
        }
    }
}

@Composable
private fun PropertyGroupTitle(text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            text,
            fontSize = 10.5.sp,
            fontWeight = FontWeight.Bold,
            color = AppTheme.colors.textSecondary,
            modifier = Modifier.padding(vertical = 4.dp)
        )
        Spacer(Modifier.width(6.dp))
        Box(Modifier.weight(1f).height(1.dp).background(AppTheme.colors.border))
    }
    Spacer(Modifier.height(2.dp))
}

private fun stateName(state: Int, retired: Boolean): String = when {
    retired -> "已退役（Done）"
    state == com.supermemo.core.ElementState.PENDING -> "待学习"
    state == com.supermemo.core.ElementState.SCHEDULED -> "已排期"
    state == com.supermemo.core.ElementState.FREE -> "空闲"
    else -> "状态 $state"
}

/** 供其他面板复用的属性行 */
@Composable
fun ElementSummaryLine(el: ElementView, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        TypeBadge(el.type)
        Spacer(Modifier.width(6.dp))
        Text(
            el.title.ifBlank { "（无标题）" },
            fontSize = 12.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            color = AppTheme.colors.textPrimary,
            modifier = Modifier.weight(1f)
        )
    }
}
