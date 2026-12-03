package com.supermemo.ui.import

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.Button
import androidx.compose.material.ButtonDefaults
import androidx.compose.material.MaterialTheme
import androidx.compose.material.OutlinedButton
import androidx.compose.material.Switch
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.io.File
import javax.swing.JFileChooser
import javax.swing.filechooser.FileNameExtensionFilter

/**
 * 三个 H 对话框共用的轻量控件。
 *
 * 刻意只依赖 `androidx.compose.material`（不 import `ui.theme`）：
 *   · H 模块的 UI 能独立编译 / 跑 demo，不会被其它模块的界面改动牵连；
 *   · 集成进主界面时，`MaterialTheme` 已经由 `AppTheme` 提供，所以配色自动跟随。
 */

internal val DLG_RADIUS = 8.dp

/** 语义色（MaterialTheme 没有 border/secondary 这类 token，用 onSurface 的透明度代替） */
internal object DlgColors {
    @Composable
    fun border(): Color = MaterialTheme.colors.onSurface.copy(alpha = 0.14f)

    @Composable
    fun secondary(): Color = MaterialTheme.colors.onSurface.copy(alpha = 0.62f)

    @Composable
    fun disabled(): Color = MaterialTheme.colors.onSurface.copy(alpha = 0.38f)

    @Composable
    fun warn(): Color = MaterialTheme.colors.error

    @Composable
    fun warnBg(): Color = MaterialTheme.colors.error.copy(alpha = 0.08f)

    @Composable
    fun okBg(): Color = MaterialTheme.colors.primary.copy(alpha = 0.07f)
}

@Composable
internal fun DialogCard(
    modifier: Modifier = Modifier,
    borderColor: Color = DlgColors.border(),
    background: Color = MaterialTheme.colors.surface,
    content: @Composable ColumnScope.() -> Unit
) {
    Column(
        modifier
            .fillMaxWidth()
            .background(background, RoundedCornerShape(DLG_RADIUS))
            .border(1.dp, borderColor, RoundedCornerShape(DLG_RADIUS))
            .padding(12.dp),
        content = content
    )
}

@Composable
internal fun DialogSection(text: String) {
    Row(
        Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 5.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text,
            fontSize = 10.5.sp,
            fontWeight = FontWeight.Bold,
            color = DlgColors.secondary()
        )
        Spacer(Modifier.width(8.dp))
        Box(Modifier.weight(1f).height(1.dp).background(DlgColors.border()))
    }
}

@Composable
internal fun DialogChip(
    label: String,
    selected: Boolean,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    val bg = when {
        selected -> MaterialTheme.colors.primary.copy(alpha = 0.16f)
        else -> MaterialTheme.colors.onSurface.copy(alpha = 0.05f)
    }
    Box(
        Modifier
            .height(27.dp)
            .background(bg, RoundedCornerShape(6.dp))
            .border(
                1.dp,
                if (selected) MaterialTheme.colors.primary.copy(alpha = 0.55f) else DlgColors.border(),
                RoundedCornerShape(6.dp)
            )
            .clickable(enabled = enabled) { onClick() }
            .padding(horizontal = 10.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            label,
            fontSize = 11.5.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
            color = when {
                !enabled -> DlgColors.disabled()
                selected -> MaterialTheme.colors.primary
                else -> MaterialTheme.colors.onSurface.copy(alpha = 0.82f)
            }
        )
    }
}

@Composable
internal fun DialogButton(
    text: String,
    primary: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit
) {
    val shape = RoundedCornerShape(6.dp)
    if (primary) {
        Button(
            onClick = onClick,
            enabled = enabled,
            shape = shape,
            colors = ButtonDefaults.buttonColors(
                backgroundColor = MaterialTheme.colors.primary,
                contentColor = MaterialTheme.colors.onPrimary
            ),
            contentPadding = PaddingValues(horizontal = 14.dp),
            modifier = Modifier.height(32.dp)
        ) {
            Text(text, fontSize = 12.sp, fontWeight = FontWeight.Medium)
        }
    } else {
        OutlinedButton(
            onClick = onClick,
            enabled = enabled,
            shape = shape,
            colors = ButtonDefaults.outlinedButtonColors(
                contentColor = MaterialTheme.colors.onSurface
            ),
            contentPadding = PaddingValues(horizontal = 14.dp),
            modifier = Modifier.height(32.dp)
        ) {
            Text(text, fontSize = 12.sp)
        }
    }
}

@Composable
internal fun DialogSwitchRow(
    label: String,
    hint: String,
    checked: Boolean,
    enabled: Boolean = true,
    onChange: (Boolean) -> Unit
) {
    Row(
        Modifier.fillMaxWidth().padding(vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Text(
                label,
                fontSize = 12.sp,
                color = if (enabled) MaterialTheme.colors.onSurface else DlgColors.disabled()
            )
            if (hint.isNotEmpty()) {
                Text(hint, fontSize = 10.5.sp, color = DlgColors.secondary())
            }
        }
        Switch(
            checked = checked,
            onCheckedChange = onChange,
            enabled = enabled
        )
    }
}

@Composable
internal fun DialogCaption(text: String, warn: Boolean = false) {
    Text(
        text,
        fontSize = 10.5.sp,
        color = if (warn) DlgColors.warn() else DlgColors.secondary(),
        lineHeight = 15.sp
    )
}

/**
 * Swing 文件/目录选择器。
 *
 * Compose Desktop 没有内置选择器；JFileChooser 最稳，失败一律返回 null/空表（不弹假路径）。
 */
internal object DialogPickers {

    fun files(title: String, extensions: List<String>): List<String> = runCatching {
        val chooser = JFileChooser().apply {
            dialogTitle = title
            isMultiSelectionEnabled = true
            fileSelectionMode = JFileChooser.FILES_ONLY
            if (extensions.isNotEmpty()) {
                fileFilter = FileNameExtensionFilter(
                    extensions.joinToString(", ") { "*.$it" },
                    *extensions.toTypedArray()
                )
            }
        }
        if (chooser.showOpenDialog(null) == JFileChooser.APPROVE_OPTION) {
            chooser.selectedFiles.map { it.absolutePath }
        } else {
            emptyList()
        }
    }.getOrDefault(emptyList())

    fun directory(title: String, start: String? = null): String? = runCatching {
        val chooser = JFileChooser().apply {
            dialogTitle = title
            fileSelectionMode = JFileChooser.DIRECTORIES_ONLY
            isAcceptAllFileFilterUsed = false
            val s = start?.let { File(it) }
            if (s != null && s.isDirectory) currentDirectory = s
        }
        if (chooser.showOpenDialog(null) == JFileChooser.APPROVE_OPTION) {
            chooser.selectedFile?.absolutePath
        } else {
            null
        }
    }.getOrNull()
}
