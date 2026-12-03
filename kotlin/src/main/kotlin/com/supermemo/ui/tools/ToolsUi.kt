package com.supermemo.ui.tools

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
import com.supermemo.ui.theme.AppTheme
import java.io.File
import javax.swing.JFileChooser
import javax.swing.filechooser.FileNameExtensionFilter

/**
 * ═══════════════════════════════════════════════════════════════
 *  Q 模块（`ui/tools/`）共享控件与小工具
 * ═══════════════════════════════════════════════════════════════
 *
 * 和 `ui/import/ImportUi.kt` 一样刻意只依赖 `androidx.compose.material` +
 * `ui.theme` 的 AppColors：既能独立编译，集成进主界面时配色自动跟随主题。
 *
 * 这里**没有**占位按钮：所有文件选择都真的弹 Swing 选择器，取消就返回空。
 */

internal val DlgRadius = 8.dp

internal object DlgColors {
    @Composable
    fun border(): Color = AppTheme.colors.border

    @Composable
    fun secondary(): Color = AppTheme.colors.textSecondary

    @Composable
    fun disabled(): Color = AppTheme.colors.textDisabled

    @Composable
    fun warn(): Color = AppTheme.colors.warning

    @Composable
    fun danger(): Color = AppTheme.colors.danger

    @Composable
    fun ok(): Color = AppTheme.colors.success

    @Composable
    fun warnBg(): Color = AppTheme.colors.warningBg

    @Composable
    fun okBg(): Color = AppTheme.colors.successBg

    @Composable
    fun dangerBg(): Color = AppTheme.colors.dangerBg

    @Composable
    fun alt(): Color = AppTheme.colors.surfaceAlt

    @Composable
    fun primaryBg(): Color = AppTheme.colors.primaryBg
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
            .background(background, RoundedCornerShape(DlgRadius))
            .border(1.dp, borderColor, RoundedCornerShape(DlgRadius))
            .padding(10.dp),
        content = content
    )
}

@Composable
internal fun DialogSection(text: String) {
    Row(
        Modifier.fillMaxWidth().padding(top = 10.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(text, fontSize = 10.5.sp, fontWeight = FontWeight.Bold, color = DlgColors.secondary())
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
    val bg = if (selected) MaterialTheme.colors.primary.copy(alpha = 0.16f)
    else MaterialTheme.colors.onSurface.copy(alpha = 0.05f)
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
        ) { Text(text, fontSize = 12.sp, fontWeight = FontWeight.Medium) }
    } else {
        OutlinedButton(
            onClick = onClick,
            enabled = enabled,
            shape = shape,
            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colors.onSurface),
            contentPadding = PaddingValues(horizontal = 14.dp),
            modifier = Modifier.height(32.dp)
        ) { Text(text, fontSize = 12.sp) }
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
            if (hint.isNotEmpty()) Text(hint, fontSize = 10.5.sp, color = DlgColors.secondary())
        }
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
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

/** Swing 文件/目录选择器（Compose Desktop 没有内置；取消/异常一律返回空）。 */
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
        } else emptyList()
    }.getOrDefault(emptyList())

    fun file(title: String, extensions: List<String> = emptyList()): String? =
        files(title, extensions).firstOrNull()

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
        } else null
    }.getOrNull()

    fun saveFile(title: String, defaultName: String, extensions: List<String> = emptyList()): String? =
        runCatching {
            val chooser = JFileChooser().apply {
                dialogTitle = title
                selectedFile = File(defaultName)
                if (extensions.isNotEmpty()) {
                    fileFilter = FileNameExtensionFilter(
                        extensions.joinToString(", ") { "*.$it" },
                        *extensions.toTypedArray()
                    )
                }
            }
            if (chooser.showSaveDialog(null) == JFileChooser.APPROVE_OPTION) {
                chooser.selectedFile?.absolutePath
            } else null
        }.getOrNull()
}

/**
 * 极简 INI 读写：只碰调用方指定的节/键，其它行原样保留。
 *
 * 用在：
 *   · `uLayoutDlg` → `collection.ini [Layouts]`
 *   · `uCommanderDlg` → `sm19settings.ini [Commander]`
 *
 * 写盘走 `.tmp → rename`（先写临时文件再原子替换），失败返回错误文本，
 * 不会把原 ini 写坏。
 */
internal class MiniIni(private val lines: MutableList<String>) {

    companion object {
        fun load(file: File): MiniIni {
            if (!file.isFile) return MiniIni(mutableListOf())
            val text = runCatching { file.readText(Charsets.UTF_8) }.getOrDefault("")
            return MiniIni(text.replace("\r\n", "\n").split('\n').toMutableList())
        }

        fun empty(): MiniIni = MiniIni(mutableListOf())
    }

    private fun sectionRange(section: String): Pair<Int, Int>? {
        var start = -1
        for (i in lines.indices) {
            val t = lines[i].trim()
            if (t.startsWith("[") && t.endsWith("]")) {
                val name = t.substring(1, t.length - 1).trim()
                if (start >= 0) return start to i
                if (name.equals(section, ignoreCase = true)) start = i
            }
        }
        if (start < 0) return null
        return start to lines.size
    }

    fun get(section: String, key: String, def: String = ""): String {
        val r = sectionRange(section) ?: return def
        for (i in r.first + 1 until r.second) {
            val t = lines[i]
            if (t.trimStart().startsWith(";")) continue
            val eq = t.indexOf('=')
            if (eq <= 0) continue
            if (t.substring(0, eq).trim().equals(key, ignoreCase = true)) {
                return t.substring(eq + 1).trim()
            }
        }
        return def
    }

    /** 一节里所有键（保持文件顺序） */
    fun entries(section: String): List<Pair<String, String>> {
        val r = sectionRange(section) ?: return emptyList()
        val out = ArrayList<Pair<String, String>>()
        for (i in r.first + 1 until r.second) {
            val t = lines[i]
            if (t.trimStart().startsWith(";")) continue
            val eq = t.indexOf('=')
            if (eq <= 0) continue
            out.add(t.substring(0, eq).trim() to t.substring(eq + 1).trim())
        }
        return out
    }

    fun set(section: String, key: String, value: String) {
        val r = sectionRange(section)
        if (r == null) {
            if (lines.isNotEmpty() && lines.last().isNotBlank()) lines.add("")
            lines.add("[$section]")
            lines.add("$key=$value")
            return
        }
        for (i in r.first + 1 until r.second) {
            val t = lines[i]
            val eq = t.indexOf('=')
            if (eq > 0 && t.substring(0, eq).trim().equals(key, ignoreCase = true)) {
                lines[i] = "$key=$value"
                return
            }
        }
        lines.add(r.first + 1, "$key=$value")
    }

    fun remove(section: String, key: String) {
        val r = sectionRange(section) ?: return
        var i = r.first + 1
        while (i < r.second && i < lines.size) {
            val t = lines[i]
            val eq = t.indexOf('=')
            if (eq > 0 && t.substring(0, eq).trim().equals(key, ignoreCase = true)) {
                lines.removeAt(i)
                return
            }
            i++
        }
    }

    /** 存盘（原子替换）。成功 null，失败错误文本。 */
    fun save(file: File): String? = runCatching {
        file.parentFile?.mkdirs()
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(lines.joinToString("\n"), Charsets.UTF_8)
        if (file.exists()) {
            val bak = File(file.parentFile, file.name + ".bak")
            file.copyTo(bak, overwrite = true)
        }
        if (!tmp.renameTo(file)) {
            java.nio.file.Files.move(
                tmp.toPath(), file.toPath(),
                java.nio.file.StandardCopyOption.REPLACE_EXISTING
            )
        }
        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }

    fun text(): String = lines.joinToString("\n")
}
