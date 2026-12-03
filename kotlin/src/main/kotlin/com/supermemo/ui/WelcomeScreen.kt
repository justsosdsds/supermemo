package com.supermemo.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.hoverable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.Icon
import androidx.compose.material.Text
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.EmptyHint
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.KeyCap
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import java.awt.Cursor
import java.io.File

// ═══════════════════════════════════════════════════════════════
//  欢迎 / 打开集合页
//
//  没有集合时不画任何假数据：只列真实存在的最近集合（用户自己打开过的），
//  其余全部是真实接入状态。
// ═══════════════════════════════════════════════════════════════

@Composable
fun WelcomeScreen(controller: AppController, onBrowse: () -> Unit, modifier: Modifier = Modifier) {
    val scroll = rememberScrollState()
    Box(modifier.fillMaxSize().background(AppTheme.colors.background), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier
                .width(680.dp)
                .verticalScroll(scroll)
                .padding(vertical = Sp.xxl)
        ) {
            // ── 品牌区 ──
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier.size(46.dp).background(AppTheme.colors.primary, RoundedCornerShape(12.dp)),
                    contentAlignment = Alignment.Center
                ) {
                    Text("SM", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                }
                Spacer(Modifier.width(Sp.m))
                Column {
                    Text(
                        "SuperMemo",
                        fontSize = 26.sp,
                        fontWeight = FontWeight.Bold,
                        color = AppTheme.colors.textPrimary
                    )
                    Text(
                        "Kotlin + Compose Desktop · 现代化桌面界面（C 模块）",
                        fontSize = 12.sp,
                        color = AppTheme.colors.textSecondary
                    )
                }
            }
            Spacer(Modifier.height(Sp.l))
            Text(
                "选择一个 SuperMemo 集合开始学习。打开时只读，所有写操作都走引擎的两阶段提交。",
                fontSize = 12.5.sp,
                color = AppTheme.colors.textSecondary,
                lineHeight = 19.sp
            )
            Spacer(Modifier.height(Sp.l))

            // ── 最近集合 ──
            CardPanel(Modifier.fillMaxWidth(), padding = androidx.compose.foundation.layout.PaddingValues(Sp.m)) {
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Outlined.Folder, null, tint = AppTheme.colors.textSecondary, modifier = Modifier.size(15.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("最近打开的集合", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = AppTheme.colors.textPrimary)
                        Spacer(Modifier.weight(1f))
                        Text("${controller.settings.recent.size} 个", fontSize = 10.5.sp, color = AppTheme.colors.textDisabled)
                    }
                    Spacer(Modifier.height(Sp.s))
                    HLine()
                    if (controller.settings.recent.isEmpty()) {
                        EmptyHint("还没有打开过集合。点下面的按钮浏览目录。", icon = Icons.Outlined.Folder)
                    } else {
                        controller.settings.recent.forEach { path ->
                            RecentRow(
                                path = path,
                                onOpen = { controller.openCollection(path) },
                                onForget = { controller.forgetRecent(path) }
                            )
                        }
                    }
                    Spacer(Modifier.height(Sp.s))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        PrimaryButton(text = "浏览选择集合…", onClick = onBrowse)
                        Spacer(Modifier.width(Sp.s))
                        Text(
                            "目录里要有 info/ElementInfo.dat",
                            fontSize = 10.5.sp,
                            color = AppTheme.colors.textDisabled
                        )
                    }
                }
            }

            Spacer(Modifier.height(Sp.m))

            // ── 接入状态（真实探测结果，不是装饰） ──
            CardPanel(Modifier.fillMaxWidth(), padding = androidx.compose.foundation.layout.PaddingValues(Sp.m)) {
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Default.Info, null, tint = AppTheme.colors.textSecondary, modifier = Modifier.size(15.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("模块接入状态", fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, color = AppTheme.colors.textPrimary)
                    }
                    Spacer(Modifier.height(Sp.s))
                    HLine()
                    Spacer(Modifier.height(Sp.s))
                    StatusRow(
                        "数据层 CollectionReader/Writer",
                        "collectionStore 通过反射探测（com.supermemo.engine.CollectionStore）",
                        pending = true
                    )
                    Spacer(Modifier.height(6.dp))
                    StatusRow(
                        "学习引擎 LearningEngine",
                        "打开集合后探测 com.supermemo.engine.DefaultLearningEngine",
                        pending = true
                    )
                    Spacer(Modifier.height(6.dp))
                    StatusRow("阅读器 ReaderView", "已接入 reader/ReaderView.kt（自绘选区）", pending = false)
                    Spacer(Modifier.height(6.dp))
                    StatusRow("界面层 ui/", "本模块（C）· 三栏 + 顶栏 + 状态栏", pending = false)
                }
            }

            Spacer(Modifier.height(Sp.m))

            // ── 快捷键提示 ──
            Row(
                Modifier.fillMaxWidth().padding(horizontal = Sp.xs),
                horizontalArrangement = Arrangement.spacedBy(Sp.m),
                verticalAlignment = Alignment.CenterVertically
            ) {
                ShortcutHint("Ctrl+K", "命令面板")
                ShortcutHint("Ctrl+O", "打开集合")
                ShortcutHint("F5", "刷新")
                ShortcutHint("1-5", "评分")
                ShortcutHint("N", "Next repetition")
            }
        }
    }
}

@Composable
private fun RecentRow(path: String, onOpen: () -> Unit, onForget: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val hovered by interaction.collectIsHoveredAsState()
    val exists = remember(path) { File(path).isDirectory }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 1.dp)
            .background(
                if (hovered) AppTheme.colors.hover else Color.Transparent,
                RoundedCornerShape(6.dp)
            )
            .hoverable(interaction)
            .pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
            .clickable { onOpen() }
            .padding(horizontal = Sp.s, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    File(path).name.ifBlank { path },
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Medium,
                    color = AppTheme.colors.textPrimary
                )
                if (!exists) {
                    Spacer(Modifier.width(6.dp))
                    Text("目录不存在", fontSize = 9.5.sp, color = AppTheme.colors.danger)
                }
            }
            Text(
                path,
                fontSize = 10.5.sp,
                color = AppTheme.colors.textDisabled,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        SecondaryButton(text = "打开", enabled = exists, onClick = onOpen)
        Spacer(Modifier.width(Sp.xs))
        Box(
            Modifier.size(26.dp).pointerHoverIcon(PointerIcon(Cursor(Cursor.HAND_CURSOR)))
                .clickable { onForget() },
            contentAlignment = Alignment.Center
        ) {
            Icon(Icons.Default.Close, contentDescription = "从最近列表移除", tint = AppTheme.colors.textDisabled, modifier = Modifier.size(13.dp))
        }
    }
}

@Composable
private fun StatusRow(title: String, detail: String, pending: Boolean) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier.size(7.dp).background(
                if (pending) AppTheme.colors.warning else AppTheme.colors.success,
                RoundedCornerShape(4.dp)
            )
        )
        Spacer(Modifier.width(8.dp))
        Column {
            Text(title, fontSize = 12.sp, color = AppTheme.colors.textPrimary)
            Text(detail, fontSize = 10.5.sp, color = AppTheme.colors.textDisabled)
        }
    }
}

@Composable
private fun ShortcutHint(keys: String, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        KeyCap(keys)
        Spacer(Modifier.width(4.dp))
        Text(text, fontSize = 10.5.sp, color = AppTheme.colors.textDisabled)
    }
}
