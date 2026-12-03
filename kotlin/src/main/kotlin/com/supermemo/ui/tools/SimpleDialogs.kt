package com.supermemo.ui.tools

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Text
import androidx.compose.material.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.ui.theme.AppTheme
import java.io.File
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  通用小对话框（组 17 的零散项，一次做完）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 每个都对应原版一个真窗体，行为逐条对照：
 *   · [ChoicesDialog]  `uChoicesDlg`：单选，OK 校验至少选一项，Copy 复制提示+选项。
 *   · [ChecksDialog]   `uChecksDlg`：多选，全选/反选，OK 收勾选项。
 *   · [InputDialog]    `uInputDlg`：输入文本；原版持久化到 sm19settings.ini
 *                      `[TInputDlg] Text`，这里支持传 iniFile 时同样持久化；空文本拒绝。
 *   · [InfoDialog]     `uMsgDialog`（原版自绘消息框；任务书里的 uInfoDialog
 *                      在 sm19src 里不存在，最接近的就是它）：图标类型 +
 *                      可换按钮 + Copy + 打开消息里的 URL。
 *   · [UrlOpenDialog]  `uURLOpenDlg`：列正文 `<a href>` + 集合根 urls.txt，
 *                      Open 只对合法 http/https/ftp/mailto 调 Desktop.browse。
 *   · [CommanderDialog] `uCommanderDlg`：键盘命令启动器；历史列表 + 命名命令，
 *                      都持久化在 INI `[Commander]`；执行交给调用方回调。
 *
 * 不做的（原版有、我们没有运行时）：媒体播放、IE 实例关闭、调用外部程序。
 * 界面上不放这些假按钮。
 */
object ChoicesModel {
    data class State(
        val message: String,
        val choices: List<String>,
        val selectedIndex: Int = 0
    ) {
        fun selectedText(): String = choices.getOrElse(selectedIndex) { "" }
        fun validate(): String? =
            if (choices.isEmpty()) "没有选项" else if (selectedIndex !in choices.indices) "先选一项" else null
    }

    fun copyText(state: State): String =
        state.message + "\n" + state.choices.mapIndexed { i, c ->
            (if (i == state.selectedIndex) "(*) " else "( ) ") + c
        }.joinToString("\n")
}

@Composable
fun ChoicesDialog(
    message: String,
    choices: List<String>,
    initialIndex: Int = 0,
    onPick: (int: Int, text: String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var state by remember(message, choices) {
        mutableStateOf(ChoicesModel.State(message, choices, initialIndex.coerceIn(0, (choices.size - 1).coerceAtLeast(0))))
    }
    var error by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("选择 · Choices", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 520.dp).heightIn(max = 480.dp)
                .verticalScroll(rememberScrollState())) {
                Text(message, fontSize = 12.sp, lineHeight = 17.sp)
                DialogSection("选项（数字键 1..9 可快选）")
                choices.forEachIndexed { i, c ->
                    Row(
                        Modifier.fillMaxWidth()
                            .androidClick { state = state.copy(selectedIndex = i) }
                            .padding(vertical = 3.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            if (i == state.selectedIndex) "●" else "○",
                            fontSize = 12.sp, modifier = Modifier.width(18.dp),
                            color = if (i == state.selectedIndex) colors.primary else colors.textDisabled
                        )
                        Text(c, fontSize = 12.sp)
                    }
                }
                error.takeIf { it.isNotEmpty() }?.let {
                    Text(it, fontSize = 10.5.sp, color = colors.danger)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("Copy") {
                        copyToClipboard(ChoicesModel.copyText(state))
                    }
                    choices.indices.take(9).forEach { i ->
                        DialogChip("${i + 1}", selected = false) {
                            state = state.copy(selectedIndex = i)
                        }
                    }
                }
            }
        },
        confirmButton = {
            Row {
                TextButton(onClick = {
                    val err = state.validate()
                    if (err != null) error = err
                    else onPick(state.selectedIndex, state.selectedText())
                }) { Text("OK", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium) }
                TextButton(onClick = onDismiss) { Text("Cancel") }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

object ChecksModel {
    data class State(
        val message: String,
        val choices: List<String>,
        val checked: Set<Int> = emptySet()
    ) {
        fun toggle(i: Int): State =
            copy(checked = if (i in checked) checked - i else checked + i)

        fun all(): State = copy(checked = choices.indices.toSet())
        fun none(): State = copy(checked = emptySet())
        fun invert(): State = copy(checked = choices.indices.filter { it !in checked }.toSet())
        fun selectedTexts(): List<String> = checked.sorted().mapNotNull { choices.getOrNull(it) }
    }
}

@Composable
fun ChecksDialog(
    message: String,
    choices: List<String>,
    initiallyChecked: Set<Int> = emptySet(),
    onConfirm: (List<String>) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var state by remember(message, choices) {
        mutableStateOf(ChecksModel.State(message, choices, initiallyChecked))
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("多选 · Checks", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 560.dp).heightIn(max = 520.dp)) {
                Text(message, fontSize = 12.sp, lineHeight = 17.sp)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("Select All") { state = state.all() }
                    DialogButton("Invert") { state = state.invert() }
                    DialogButton("Clear") { state = state.none() }
                    Spacer(Modifier.weight(1f))
                    Text("已选 ${state.checked.size} / ${choices.size}",
                        fontSize = 10.5.sp, color = colors.textSecondary)
                }
                Column(Modifier.fillMaxWidth().weight(1f).heightIn(min = 200.dp)
                    .verticalScroll(rememberScrollState())) {
                    choices.forEachIndexed { i, c ->
                        Row(
                            Modifier.fillMaxWidth()
                                .androidClick { state = state.toggle(i) }
                                .padding(vertical = 3.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                if (i in state.checked) "☑" else "☐",
                                fontSize = 13.sp, modifier = Modifier.width(20.dp),
                                color = if (i in state.checked) colors.primary else colors.textDisabled
                            )
                            Text(c, fontSize = 12.sp)
                        }
                    }
                }
            }
        },
        confirmButton = {
            Row {
                TextButton(onClick = { onConfirm(state.selectedTexts()) }) {
                    Text("OK", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
                }
                TextButton(onClick = onDismiss) { Text("Cancel") }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/** 输入文本的持久化（原版 `[TInputDlg] Text`） */
object InputHistory {
    const val SECTION = "TInputDlg"
    const val KEY = "Text"

    fun load(iniFile: File?): String =
        if (iniFile == null) "" else MiniIni.load(iniFile).get(SECTION, KEY, "")

    fun save(iniFile: File?, text: String): String? {
        if (iniFile == null) return null
        val ini = MiniIni.load(iniFile)
        ini.set(SECTION, KEY, text.replace("\n", "\\n"))
        return ini.save(iniFile)
    }
}

@Composable
fun InputDialog(
    prompt: String,
    initialText: String = "",
    iniFile: File? = null,
    onConfirm: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var value by remember(prompt) {
        mutableStateOf(initialText.ifBlank { InputHistory.load(iniFile) })
    }
    var error by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("输入 · Input", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 520.dp)) {
                Text(prompt, fontSize = 12.sp, lineHeight = 17.sp)
                Spacer(Modifier.height(6.dp))
                Box(
                    Modifier.fillMaxWidth().heightIn(min = 90.dp)
                        .background(colors.surfaceAlt, RoundedCornerShape(4.dp))
                        .padding(6.dp)
                ) {
                    BasicTextField(
                        value = value,
                        onValueChange = { value = it; error = "" },
                        textStyle = TextStyle(fontSize = 12.sp, lineHeight = 17.sp,
                            color = colors.textPrimary)
                    )
                }
                if (iniFile != null) {
                    DialogCaption("会持久化到 ${iniFile.name} [TInputDlg] Text（原版行为）")
                }
                if (error.isNotBlank()) Text(error, fontSize = 10.5.sp, color = colors.danger)
            }
        },
        confirmButton = {
            Row {
                TextButton(onClick = {
                    if (value.isBlank()) {
                        error = "内容不能为空（原版 OK 会拒绝空文本）"
                    } else {
                        val err = InputHistory.save(iniFile, value)
                        if (err != null) error = "持久化失败：$err" else onConfirm(value)
                    }
                }) { Text("OK", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium) }
                TextButton(onClick = onDismiss) { Text("Cancel") }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

enum class MsgKind(val label: String) {
    INFO("信息"), WARNING("警告"), ERROR("错误"), QUESTION("询问")
}

/** 消息框（对应 uMsgDialog 的自绘图标 + 可换按钮 + Copy + Search URL） */
@Composable
fun InfoDialog(
    message: String,
    kind: MsgKind = MsgKind.INFO,
    title: String = "SuperMemo",
    buttons: List<String> = listOf("OK"),
    onButton: (String) -> Unit = {},
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var copyMsg by remember { mutableStateOf("") }
    val accent = when (kind) {
        MsgKind.INFO -> colors.primary
        MsgKind.WARNING -> colors.warning
        MsgKind.ERROR -> colors.danger
        MsgKind.QUESTION -> colors.item
    }
    val glyph = when (kind) {
        MsgKind.INFO -> "i"
        MsgKind.WARNING -> "!"
        MsgKind.ERROR -> "X"
        MsgKind.QUESTION -> "?"
    }
    val urlInMessage = Regex("""https?://[^\s"'<>]+""").find(message)?.value

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title, fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 460.dp, max = 640.dp)) {
                Row(verticalAlignment = Alignment.Top) {
                    Box(
                        Modifier.width(26.dp).height(26.dp)
                            .background(accent.copy(alpha = 0.15f), RoundedCornerShape(13.dp)),
                        contentAlignment = Alignment.Center
                    ) { Text(glyph, fontSize = 14.sp, fontWeight = FontWeight.Bold, color = accent) }
                    Spacer(Modifier.width(8.dp))
                    Column {
                        Text(kind.label, fontSize = 10.5.sp, color = colors.textSecondary)
                        Text(message, fontSize = 12.sp, lineHeight = 17.sp)
                    }
                }
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("Copy") {
                        copyToClipboard("$title\n$message")
                        copyMsg = "已复制"
                    }
                    if (urlInMessage != null) {
                        DialogButton("Open URL") {
                            val err = openUrl(urlInMessage)
                            copyMsg = if (err == null) "已交给系统浏览器" else err
                        }
                    }
                    if (copyMsg.isNotBlank()) {
                        Text(copyMsg, fontSize = 10.5.sp, color = colors.textSecondary)
                    }
                }
            }
        },
        confirmButton = {
            Row {
                buttons.forEach { b ->
                    TextButton(onClick = {
                        if (b.equals("Copy", true)) copyToClipboard("$title\n$message")
                        onButton(b)
                    }) {
                        Text(b, color = MaterialTheme.colors.primary,
                            fontWeight = FontWeight.Medium)
                    }
                }
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/** 用系统默认浏览器打开 URL（Desktop 不可用时如实报错）。 */
fun openUrl(url: String): String? {
    return runCatching {
    val u = java.net.URI(url)
    val scheme = u.scheme?.lowercase(Locale.ROOT) ?: return "没有协议：$url"
    if (scheme !in setOf("http", "https", "ftp", "mailto")) return "不支持的协议：$scheme"
    if (!java.awt.Desktop.isDesktopSupported()) return "当前环境不支持 Desktop.browse"
    val desktop = java.awt.Desktop.getDesktop()
    if (!desktop.isSupported(java.awt.Desktop.Action.BROWSE)) {
        return "当前环境不支持 BROWSE"
    }
        desktop.browse(u)
        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }
}

object UrlLinkModel {

    private val anchor = Regex(
        """<a\b[^>]*\bhref\s*=\s*["']([^"']+)["']""",
        RegexOption.IGNORE_CASE
    )
    private val bare = Regex("""https?://[^\s"'<>]+""")

    fun linksFromHtml(html: String): List<String> {
        val out = LinkedHashSet<String>()
        for (m in anchor.findAll(html)) out.add(m.groupValues[1].trim())
        for (m in bare.findAll(html)) out.add(m.value.trim())
        return out.filter { it.isNotBlank() }
    }

    /** 集合根目录的 urls.txt（一行一个；原版重建层的真实来源之二） */
    fun linksFromFile(root: String?): List<String> {
        val f = root?.takeIf { it.isNotBlank() }?.let { File(it, "urls.txt") } ?: return emptyList()
        if (!f.isFile) return emptyList()
        return runCatching {
            f.readLines(Charsets.UTF_8).map { it.trim() }.filter { it.isNotEmpty() }
        }.getOrDefault(emptyList())
    }

    fun isValid(url: String): Boolean = runCatching {
        val u = java.net.URI(url)
        u.scheme?.lowercase(Locale.ROOT) in setOf("http", "https", "ftp", "mailto")
    }.getOrDefault(false)
}

@Composable
fun UrlOpenDialog(
    bodyHtml: String = "",
    collectionRoot: String? = null,
    onDismiss: () -> Unit
) {
    val colors = AppTheme.colors
    var links by remember(bodyHtml, collectionRoot) {
        mutableStateOf(
            (UrlLinkModel.linksFromHtml(bodyHtml) + UrlLinkModel.linksFromFile(collectionRoot)).distinct()
        )
    }
    var checked by remember { mutableStateOf(links.indices.toSet()) }
    var message by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("网页链接 · Web Links", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.widthIn(min = 620.dp).heightIn(max = 520.dp)) {
                DialogCaption(
                    "来源：当前元素正文里的 <a href> + 集合根 urls.txt。打开只对合法的 " +
                        "http/https/ftp/mailto 生效（系统默认浏览器）；原版的 IE 导入/关闭实例没有重建。"
                )
                if (links.isEmpty()) {
                    Text("没有链接。", fontSize = 11.sp, color = colors.textSecondary)
                } else {
                    Column(Modifier.fillMaxWidth().weight(1f).heightIn(min = 220.dp)
                        .verticalScroll(rememberScrollState())) {
                        links.forEachIndexed { i, url ->
                            val on = i in checked
                            Row(
                                Modifier.fillMaxWidth()
                                    .androidClick {
                                        checked = if (on) checked - i else checked + i
                                    }
                                    .padding(vertical = 2.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    if (on) "☑" else "☐", fontSize = 13.sp,
                                    modifier = Modifier.width(20.dp),
                                    color = if (on) colors.primary else colors.textDisabled
                                )
                                Text(
                                    url, fontSize = 10.5.sp, fontFamily = FontFamily.Monospace,
                                    maxLines = 1, overflow = TextOverflow.Ellipsis,
                                    color = if (UrlLinkModel.isValid(url)) colors.textPrimary
                                    else colors.danger,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("Select All") { checked = links.indices.toSet() }
                    DialogButton("Clear") { checked = emptySet() }
                    DialogButton("Open selected", primary = true, enabled = checked.isNotEmpty()) {
                        var ok = 0
                        var fail = 0
                        val msgs = ArrayList<String>()
                        for (i in checked.sorted()) {
                            val url = links.getOrNull(i) ?: continue
                            if (!UrlLinkModel.isValid(url)) { fail++; continue }
                            val err = openUrl(url)
                            if (err == null) ok++ else { fail++; msgs.add("$url → $err") }
                        }
                        message = "打开 $ok 个，失败 $fail 个" +
                            if (msgs.isNotEmpty()) "；" + msgs.first() else ""
                    }
                }
                if (message.isNotBlank()) {
                    Text(message, fontSize = 10.5.sp, color = colors.textSecondary, lineHeight = 15.sp)
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

// ══════════════════════════════════════════════════════════════════════════
//  Commander
// ══════════════════════════════════════════════════════════════════════════

/**
 * 命令历史 + 命名命令（持久化在 INI `[Commander]`）。
 *
 * 原版：左边历史、右边命名命令；Up/Down 重排、InvLeft/InvRight 在两边移动、
 * InvTab 切焦点。这里保留**数据层**语义（重排/移动/去重/持久化），
 * UI 用列表 + 按钮表达。
 */
object CommanderModel {

    const val SECTION = "Commander"
    const val HISTORY_KEY = "History"
    const val CUSTOM_KEY = "Custom"
    const val MAX_HISTORY = 40

    data class State(val history: List<String>, val custom: List<String>)

    fun load(iniFile: File?): State {
        if (iniFile == null) return State(emptyList(), emptyList())
        val ini = MiniIni.load(iniFile)
        return State(
            split(ini.get(SECTION, HISTORY_KEY, "")),
            split(ini.get(SECTION, CUSTOM_KEY, ""))
        )
    }

    fun save(iniFile: File?, state: State): String? {
        if (iniFile == null) return null
        val ini = MiniIni.load(iniFile)
        ini.set(SECTION, HISTORY_KEY, join(state.history))
        ini.set(SECTION, CUSTOM_KEY, join(state.custom))
        return ini.save(iniFile)
    }

    private fun split(s: String): List<String> =
        s.split('|').map { it.trim() }.filter { it.isNotEmpty() }

    private fun join(list: List<String>): String =
        list.joinToString("|") { it.replace('|', '/').replace('\n', ' ') }

    /** 执行过的命令进历史（去重后放到最前，限长） */
    fun pushed(state: State, command: String): State {
        val c = command.trim()
        if (c.isEmpty()) return state
        val h = (listOf(c) + state.history.filter { !it.equals(c, true) }).take(MAX_HISTORY)
        return state.copy(history = h)
    }

    fun addCustom(state: State, command: String): State {
        val c = command.trim()
        if (c.isEmpty() || state.custom.any { it.equals(c, true) }) return state
        return state.copy(custom = state.custom + c)
    }

    fun renameCustom(state: State, index: Int, name: String): State {
        if (index !in state.custom.indices || name.isBlank()) return state
        val list = state.custom.toMutableList()
        list[index] = name.trim()
        return state.copy(custom = list)
    }

    fun removeCustom(state: State, index: Int): State {
        if (index !in state.custom.indices) return state
        return state.copy(custom = state.custom.filterIndexed { i, _ -> i != index })
    }

    /** 上移/下移（原版 Up/Down），返回新的 (state, 新下标) */
    fun move(state: State, from: Int, delta: Int): Pair<State, Int> {
        if (from !in state.custom.indices) return state to from
        val to = (from + delta).coerceIn(0, state.custom.size - 1)
        if (to == from) return state to from
        val list = state.custom.toMutableList()
        val item = list.removeAt(from)
        list.add(to, item)
        return state.copy(custom = list) to to
    }
}

@Composable
fun CommanderDialog(
    iniFile: File?,
    onExecute: (String) -> String,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var state by remember(iniFile) { mutableStateOf(CommanderModel.load(iniFile)) }
    var command by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("") }
    var selectedCustom by remember { mutableStateOf(-1) }
    var renameText by remember { mutableStateOf("") }

    fun persist() {
        val err = CommanderModel.save(iniFile, state)
        if (err != null) message = "持久化失败：$err"
    }

    fun run(cmd: String) {
        val c = cmd.trim()
        if (c.isEmpty()) { message = "先输入命令"; return }
        state = CommanderModel.pushed(state, c)
        val status = runCatching { onExecute(c) }.getOrElse {
            "执行失败：${it.message ?: it.javaClass.simpleName}"
        }
        message = status.ifBlank { "已执行：$c" }
        persist()
        onStatus(message)
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("命令启动器 · Commander", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                Spacer(Modifier.width(10.dp))
                Text("历史/命名命令存 INI [Commander]", fontSize = 10.5.sp,
                    color = colors.textSecondary)
            }
        },
        text = {
            Column(Modifier.widthIn(min = 780.dp).heightIn(max = 560.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    DialogDraft("输入命令，例如 learn / done / options", command,
                        Modifier.weight(1f)) { command = it }
                    Spacer(Modifier.width(6.dp))
                    DialogButton("Execute", primary = true) { run(command) }
                }
                Row(Modifier.fillMaxWidth().weight(1f).heightIn(min = 300.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text("历史（${state.history.size}）", fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold, color = colors.textSecondary)
                        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())) {
                            state.history.forEach { h ->
                                Text(
                                    h, fontSize = 11.sp, maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.fillMaxWidth()
                                        .androidClick { command = h }
                                        .padding(vertical = 2.dp)
                                )
                            }
                        }
                    }
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f)) {
                        Text("命名命令（${state.custom.size}）", fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold, color = colors.textSecondary)
                        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())) {
                            state.custom.forEachIndexed { i, c ->
                                Text(
                                    c, fontSize = 11.sp, maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    color = if (i == selectedCustom) colors.primary
                                    else colors.textPrimary,
                                    modifier = Modifier.fillMaxWidth()
                                        .androidClick {
                                            selectedCustom = i
                                            command = c
                                            renameText = c
                                        }
                                        .padding(vertical = 2.dp)
                                )
                            }
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    DialogButton("加入命名命令") {
                        state = CommanderModel.addCustom(state, command)
                        persist()
                    }
                    DialogButton("上移", enabled = selectedCustom > 0) {
                        val (s, i) = CommanderModel.move(state, selectedCustom, -1)
                        state = s; selectedCustom = i; persist()
                    }
                    DialogButton("下移", enabled = selectedCustom >= 0 &&
                        selectedCustom < state.custom.size - 1
                    ) {
                        val (s, i) = CommanderModel.move(state, selectedCustom, 1)
                        state = s; selectedCustom = i; persist()
                    }
                    DialogDraft("新名字", renameText, Modifier.width(140.dp)) { renameText = it }
                    DialogButton("重命名", enabled = selectedCustom >= 0) {
                        state = CommanderModel.renameCustom(state, selectedCustom, renameText)
                        persist()
                    }
                    DialogButton("删除", enabled = selectedCustom >= 0) {
                        state = CommanderModel.removeCustom(state, selectedCustom)
                        selectedCustom = -1
                        persist()
                    }
                    DialogButton("清空历史") {
                        state = state.copy(history = emptyList())
                        persist()
                    }
                }
                if (message.isNotBlank()) {
                    Text(message, fontSize = 10.5.sp, color = colors.textSecondary, lineHeight = 15.sp)
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("关闭", color = MaterialTheme.colors.primary, fontWeight = FontWeight.Medium)
            }
        },
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}
