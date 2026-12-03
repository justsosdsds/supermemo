package com.supermemo.ui.learn

import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ElementType
import com.supermemo.core.Grade
import com.supermemo.core.SessionCard
import com.supermemo.core.SessionProgress
import com.supermemo.engine.DefaultLearningSession
import com.supermemo.engine.SessionStats
import com.supermemo.ui.AppController
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyCap
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.Rad
import com.supermemo.ui.theme.SmallPill
import com.supermemo.ui.theme.Sp
import com.supermemo.ui.theme.TypeBadge
import kotlinx.coroutines.delay
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════
 *  学习会话主界面（功能组 6/7/11 的界面部分）
 *
 *  ┌────────────────────────────────────────────────────────┐
 *  │ 学习会话   3 / 12   [Item]  槽位 #4   用时 0:42  结束   │
 *  ├────────────────────────────────────────────────────────┤
 *  │  问题面（正文 / Cloze 问题）                            │
 *  │  答案面（翻面后追加，绿色底）                            │
 *  ├────────────────────────────────────────────────────────┤
 *  │ Topic：Next repetition / Done / 跳过 / 结束             │
 *  │ Item ：显示答案 → 五档评分 / 结束                       │
 *  └────────────────────────────────────────────────────────┘
 *
 *  快捷键：Space = 显示答案（Topic = Next repetition），1..5 = 评分，
 *          Esc = 结束会话。
 *
 *  数据来源：真实的 [AppController.reader] + [AppController.engine]，
 *  会话本身是 [DefaultLearningSession]（内部真的调 LearningEngine）。
 *  结束时显示统计（做了几张 / 各档几个 / 用时）。
 * ═══════════════════════════════════════════════════════════════
 */
@Composable
fun SessionScreen(
    controller: AppController,
    modifier: Modifier = Modifier,
    initialSlots: List<Int> = emptyList(),
    onExit: () -> Unit = {}
) {
    val colors = AppTheme.colors
    val reader = controller.reader
    val engine = controller.engine

    if (reader == null || engine == null) {
        Column(
            modifier = modifier.fillMaxSize().background(colors.background).padding(Sp.xl),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text("学习会话不可用", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary)
            Spacer(Modifier.height(Sp.s))
            Text(
                if (reader == null) "没有打开的集合。请先打开一个 SuperMemo 集合。"
                else "学习引擎未接入（DefaultLearningEngine 未加载）。",
                fontSize = 13.sp,
                color = colors.textSecondary
            )
            Spacer(Modifier.height(Sp.l))
            PrimaryButton(text = "关闭", onClick = onExit)
        }
        return
    }

    val session = remember(reader, engine) { DefaultLearningSession(reader, engine) }
    var tick by remember { mutableStateOf(0) }
    var started by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }

    LaunchedEffect(session, initialSlots) {
        session.start(initialSlots)
        started = true
        tick++
        runCatching { focus.requestFocus() }
    }

    // 用时每秒刷新（会话结束后 stats() 会自己冻结在结束时刻）
    LaunchedEffect(session) {
        while (true) {
            delay(1_000)
            tick++
        }
    }

    val snapshot = remember(tick, session) {
        SessionSnapshot(
            card = session.current(),
            progress = session.progress(),
            revealed = session.isRevealed(),
            finished = session.isFinished(),
            stats = session.stats(),
            message = session.message(),
            slot = session.currentSlot()
        )
    }

    fun refresh() {
        tick++
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .focusRequester(focus)
            .focusable()
            .onPreviewKeyEvent { e ->
                if (!started) return@onPreviewKeyEvent false
                handleKey(e, session, { refresh() }, onExit)
            }
    ) {
        Column(Modifier.fillMaxSize()) {
            SessionHeader(snapshot = snapshot, onStop = onExit)
            HLine()

            when {
                !started -> Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Text("正在准备会话…", fontSize = 13.sp, color = colors.textSecondary)
                }

                snapshot.progress.total == 0 -> EmptySession(
                    message = snapshot.message,
                    onExit = onExit,
                    modifier = Modifier.weight(1f)
                )

                snapshot.finished -> FinishedPanel(
                    stats = snapshot.stats,
                    onExit = onExit,
                    modifier = Modifier.weight(1f)
                )

                else -> {
                    Box(Modifier.weight(1f).fillMaxWidth()) {
                        snapshot.card?.let { card ->
                            SessionCardView(
                                card = card,
                                revealed = snapshot.revealed,
                                modifier = Modifier.fillMaxSize()
                            )
                        }
                    }
                    SessionToolbar(
                        card = snapshot.card,
                        revealed = snapshot.revealed,
                        message = snapshot.message,
                        onReveal = { session.revealAnswer(); refresh() },
                        onGrade = { grade -> session.gradeCurrent(grade); refresh() },
                        onNextRepetition = { session.nextRepetition(); refresh() },
                        onDone = { session.doneTopic(); refresh() },
                        onSkip = { session.skipCurrent(); refresh() },
                        onStop = onExit
                    )
                }
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════
//  头部 / 空态 / 结束统计
// ═══════════════════════════════════════════════════════════════

@Composable
private fun SessionHeader(snapshot: SessionSnapshot, onStop: () -> Unit) {
    val colors = AppTheme.colors
    val total = snapshot.progress.total
    val position = when {
        total == 0 -> 0
        snapshot.finished -> total
        else -> (snapshot.progress.done + 1).coerceAtMost(total)
    }

    Row(
        modifier = Modifier.fillMaxWidth().background(colors.surface)
            .padding(horizontal = Sp.l, vertical = Sp.s),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("学习会话", fontSize = 16.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary)
                Spacer(Modifier.width(Sp.s))
                Text(
                    "$position / $total",
                    fontSize = 13.sp,
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.Bold,
                    color = colors.primary
                )
                if (snapshot.card != null) {
                    Spacer(Modifier.width(Sp.s))
                    TypeBadge(snapshot.card.type)
                    Spacer(Modifier.width(Sp.xs))
                    SmallPill("槽位 #${snapshot.card.slot}", colors.textSecondary)
                } else if (snapshot.finished) {
                    Spacer(Modifier.width(Sp.s))
                    SmallPill("已完成", colors.success)
                }
            }
            Text(
                snapshot.card?.title?.ifBlank { "（无标题）" }
                    ?: if (total == 0) "今天没有到期的元素" else "会话已结束",
                fontSize = 11.5.sp,
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        Text(
            "用时 ${formatDuration(snapshot.stats.elapsedMs)}",
            fontSize = 11.5.sp,
            color = colors.textSecondary
        )
        Spacer(Modifier.width(Sp.m))
        GhostButton(text = "结束 (Esc)", onClick = onStop)
    }
}

@Composable
private fun EmptySession(message: String, onExit: () -> Unit, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    Column(
        modifier = modifier.fillMaxSize().padding(Sp.xl),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Text("今天没有到期的元素", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary)
        Spacer(Modifier.height(Sp.s))
        Text(
            message.ifBlank { "当前集合没有需要复习的 Topic / Item。" },
            fontSize = 12.5.sp,
            color = colors.textSecondary
        )
        Spacer(Modifier.height(Sp.l))
        PrimaryButton(text = "关闭", onClick = onExit)
    }
}

@Composable
private fun FinishedPanel(stats: SessionStats, onExit: () -> Unit, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    Column(
        modifier = modifier.fillMaxSize().verticalScroll(rememberScrollState())
            .padding(Sp.xl),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        CardPanel(modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.fillMaxWidth()) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("本次学习已结束", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary)
                    Spacer(Modifier.weight(1f))
                    SmallPill("复习 ${stats.reviewed} / ${stats.total}", colors.primary)
                }
                Spacer(Modifier.height(Sp.m))
                HLine()
                Spacer(Modifier.height(Sp.s))

                StatLine("复习卡片", "${stats.reviewed} / ${stats.total}")
                StatLine("看答案", "${stats.answersShown} 次")
                StatLine("跳过", "${stats.skipped} 张")
                if (stats.topicNext > 0 || stats.topicDone > 0) {
                    StatLine("Topic", "Next repetition ${stats.topicNext} · Done ${stats.topicDone}")
                }

                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Text("五档统计", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = colors.textSecondary)

                GradeLine("1  Bad", stats.count(Grade.BAD), Color(0xFFC62828))
                GradeLine("2  Fail", stats.count(Grade.FAIL), Color(0xFFE65100))
                GradeLine("3  Pass", stats.count(Grade.PASS), Color(0xFF546E7A))
                GradeLine("4  Good", stats.count(Grade.GOOD), Color(0xFF2E7D32))
                GradeLine("5  Bright", stats.count(Grade.BRIGHT), Color(0xFF1565C0))

                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                StatLine("用时", formatDuration(stats.elapsedMs))

                Spacer(Modifier.height(Sp.l))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.xs)) {
                    PrimaryButton(text = "关闭", onClick = onExit)
                    KeyCap("Esc")
                }
            }
        }
    }
}

@Composable
private fun StatLine(label: String, value: String) {
    val colors = AppTheme.colors
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, fontSize = 12.sp, color = colors.textSecondary, modifier = Modifier.width(110.dp))
        Text(value, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = colors.textPrimary)
    }
}

@Composable
private fun GradeLine(label: String, count: Int, color: Color) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, fontSize = 12.sp, color = color, modifier = Modifier.width(110.dp))
        Text(
            "$count 张",
            fontSize = 13.sp,
            fontWeight = FontWeight.Bold,
            color = if (count > 0) color else AppTheme.colors.textDisabled
        )
    }
}

// ═══════════════════════════════════════════════════════════════
//  键盘
// ═══════════════════════════════════════════════════════════════

private fun handleKey(
    e: KeyEvent,
    session: DefaultLearningSession,
    onChanged: () -> Unit,
    onExit: () -> Unit
): Boolean {
    if (e.type != KeyEventType.KeyDown) return false

    if (e.key == Key.Escape) {
        onExit()
        return true
    }
    if (session.isFinished()) return false

    val card = session.current() ?: return false
    when (e.key) {
        Key.Spacebar, Key.Enter -> {
            when {
                card.type == ElementType.TOPIC -> session.nextRepetition()
                !session.isRevealed() -> session.revealAnswer()
                // 原版 uLearnForm.FormKeyDown：答案已显示时 Enter/Space = Good(4)
                else -> session.gradeCurrent(Grade.GOOD)
            }
            onChanged()
            return true
        }

        Key.One, Key.Two, Key.Three, Key.Four, Key.Five -> {
            if (card.type == ElementType.TOPIC) return false
            if (!session.isRevealed()) return false
            val grade = when (e.key) {
                Key.One -> Grade.BAD
                Key.Two -> Grade.FAIL
                Key.Three -> Grade.PASS
                Key.Four -> Grade.GOOD
                else -> Grade.BRIGHT
            }
            session.gradeCurrent(grade)
            onChanged()
            return true
        }

        else -> return false
    }
}

// ═══════════════════════════════════════════════════════════════
//  工具
// ═══════════════════════════════════════════════════════════════

private fun formatDuration(ms: Long): String {
    val totalSeconds = (ms / 1_000L).coerceAtLeast(0L)
    val minutes = totalSeconds / 60L
    val seconds = totalSeconds % 60L
    return if (minutes > 0) {
        String.format(Locale.ROOT, "%d 分 %02d 秒", minutes, seconds)
    } else {
        String.format(Locale.ROOT, "%d 秒", seconds)
    }
}

/** 一次性快照：会话不是 Compose State，用 tick 驱动重建 */
private data class SessionSnapshot(
    val card: SessionCard?,
    val progress: SessionProgress,
    val revealed: Boolean,
    val finished: Boolean,
    val stats: SessionStats,
    val message: String,
    val slot: Int
)
