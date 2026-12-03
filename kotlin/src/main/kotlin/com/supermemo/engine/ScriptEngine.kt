package com.supermemo.engine

import com.supermemo.core.ElementView
import java.util.Locale

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  ScriptEngine —— 脚本编辑器（`uScriptEditor`）的脚本模型
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 逆向依据（sm19src/units/uScriptEditor.pas + .lfm）───────────────────────
 * 原版这个窗口编辑的是注册表族 `registry\Script.*` 里的一个文本成员，右键菜单
 * 往编辑器里插入 33 个「脚本命令」模板（`InsertCommand` / `CommandNoArg` 的
 * 实参就是命令名与参数提示，逐条抄在下面的 [commands] 里，没有一条是编的）。
 *
 * 同一份源码的地基事实（报告里也要写清楚）：
 *   1. 原版**不执行**脚本。`uScriptEditor.pas` 头注释与 F1 帮助都写明
 *      "scripts are edited and stored, but NOT executed (no script interpreter)"。
 *      所以没有「原版执行语义」可以照抄 —— 本引擎的执行模型是**本工程自造**的。
 *   2. 原版命令集里**没有**变量、循环、条件语法。它只有一行一个命令 + `;` 注释，
 *      控制流只有 `Label` / `Goto`。下面这些是本工程**扩展**（EXT，非原版语法）：
 *        `Set $v = <表达式>`、`If <条件>` / `Else` / `EndIf`、
 *        `While <条件>` / `EndWhile`、`For $v = a To b` / `Next`。
 *   3. 占位符 `%Title%` / `%Source%` 也是本工程扩展（原版脚本没有占位符语法；
 *      模板填充在原版是 `smtemplate.pas` 的组件组合，不是脚本层）。
 *
 * ── 支持 / 不支持（诚实清单）────────────────────────────────────────────────
 * 支持：
 *   · 32 个原版命令的**解析**（名称/参数按原版模板）、`;` 注释、`Label`/`Goto` 跳转；
 *   · 纯数据命令的**模拟执行**，产出可读结果：`Message`、`TextOut`；
 *   · 扩展语法：变量、四则/比较/逻辑表达式、If/Else/EndIf、While、For；
 *   · 占位符展开：`%Title%` `%Body%` `%BodyText%` `%Question%` `%Answer%` `%Source%`
 *     `%Date%` `%Slot%` `%Type%` `%Reps%` `%Interval%` `%AF%` `%Forgetting%`
 *     `%Priority%` `%Today%`，以及调用方自定义键。
 * 不支持（明确报错/明确标未执行，不假装）：
 *   · 原版 32 个命令里所有**运行时动作**（`Play`/`Wait`/`Move`/`Display`/`Learn` …）
 *     都只记录进 trace 并标 `executed=false` —— 本工程没有原版的组件/媒体运行时；
 *   · 原版没有的语法（例如 Pascal 片段 `begin/end`、函数定义、数组）→ 解析期报错；
 *   · 表达式里没有函数调用（`Sin`/`Len` 之类不存在，会报未知记号）。
 *
 * ── 线程 ────────────────────────────────────────────────────────────────
 * 纯函数、无 IO、可重入。
 */
object ScriptEngine {

    // ══════════════════════════════════════════════════════════════════════
    //  1. 原版命令表（逐条来自 uScriptEditor.pas 的 InsertCommand / CommandNoArg）
    // ══════════════════════════════════════════════════════════════════════

    /**
     * @param name       命令名（与原版一致，大小写不敏感）
     * @param hint       原版 .lfm 的 Hint（意译）
     * @param argExample 参数模板；`null` = 原版无参命令
     */
    data class ScriptCommand(
        val name: String,
        val hint: String,
        val argExample: String? = null
    ) {
        val takesArg: Boolean get() = argExample != null

        /** 插进编辑器的模板文本 */
        fun template(): String = if (argExample == null) name else "$name $argExample"
    }

    /** 原版 32 个命令（顺序 = 右键菜单顺序），外加 `;` 注释项（共 33 项）。 */
    val commands: List<ScriptCommand> = listOf(
        ScriptCommand("Element", "跳到系统里的某个元素（1-based 槽位）", "1"),
        ScriptCommand("Goto", "跳到脚本里的某个标签", "label1"),
        ScriptCommand("Label", "定义一个 Goto 目标标签", "label1"),
        ScriptCommand("Message", "显示一条消息", "hello"),
        ScriptCommand("Mailto", "发邮件", "user@example.com"),
        ScriptCommand("URL", "打开网页", "https://"),
        ScriptCommand("Dismiss", "Dismiss 当前元素"),
        ScriptCommand("Learn", "开始学习"),
        ScriptCommand("Frame", "在图片组件/背景里显示动画帧", "1"),
        ScriptCommand("Play", "播放组件关联的声音/视频（等它播完）", "1"),
        ScriptCommand("Start", "开始播放并继续执行脚本", "1"),
        ScriptCommand("Stop", "停止播放声音/视频"),
        ScriptCommand("UPlay", "播放用户录制的声音", "1"),
        ScriptCommand("Wait", "等待给定毫秒数", "1000"),
        ScriptCommand("WaitFrame", "等到视频帧/音频样本到达", "1"),
        ScriptCommand("Display", "换图片组件显示的图片", "1 pic.jpg"),
        ScriptCommand("Font", "给文字组件指定注册表字体", "1"),
        ScriptCommand("Hide", "隐藏组件", "1"),
        ScriptCommand("Move", "移动组件（组件 左 上 宽 高）", "1 0 0 100 100"),
        ScriptCommand("Show", "显示组件（若被隐藏）", "1"),
        ScriptCommand("TextOut", "给文字/声音组件设置文本（组件 文本）", "1 text"),
        ScriptCommand("Toggle", "隐藏可见组件 / 显示隐藏组件", "1"),
        ScriptCommand("Translate", "用译文替换文字组件的原文", "1"),
        ScriptCommand("Level", "设置程序级别（beginner/basic/middle/…）", "middle"),
        ScriptCommand("Mode", "设置访问模式（read-only/learn/full access）", "full access"),
        ScriptCommand("Status", "显示/隐藏状态栏（0/1）", "1"),
        ScriptCommand("Tips", "运行 Question of the Day"),
        ScriptCommand("DragMatchM", "多标签多图片拖拽匹配练习"),
        ScriptCommand("DragMatchS", "多标签单图片拖拽匹配练习"),
        ScriptCommand("DragTextMode", "允许透明文字拖到图片组件上"),
        ScriptCommand("HitTest", "进入 hit-test 模式，等点击命中区域后评分"),
        ScriptCommand("WaitGrade", "等到评分完成"),
        ScriptCommand(";", "放一条以分号开头的注释", "comment")
    )

    private val commandIndex: Map<String, ScriptCommand> =
        commands.associateBy { it.name.lowercase(Locale.ROOT) }

    /** 运行时由引擎自己产出文本的命令（其余命令只记 trace）。 */
    private val textCommands = setOf("message", "textout")

    // ══════════════════════════════════════════════════════════════════════
    //  2. 表达式模型
    // ══════════════════════════════════════════════════════════════════════

    sealed class Expr {
        data class Num(val value: Double) : Expr()
        data class Str(val value: String) : Expr()
        data class Var(val name: String) : Expr()
        data class Unary(val op: String, val operand: Expr) : Expr()
        data class Binary(val op: String, val left: Expr, val right: Expr) : Expr()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  3. 语句模型（parse 的结果）
    // ══════════════════════════════════════════════════════════════════════

    sealed class Stmt {
        abstract val line: Int

        data class Cmd(override val line: Int, val name: String, val arg: String) : Stmt()
        data class SetVar(override val line: Int, val name: String, val expr: Expr) : Stmt()
        data class LabelDef(override val line: Int, val name: String) : Stmt()
        data class GotoInstr(override val line: Int, val label: String) : Stmt()
        data class If(
            override val line: Int,
            val cond: Expr,
            val thenBody: List<Stmt>,
            val elseBody: List<Stmt>
        ) : Stmt()

        data class While(override val line: Int, val cond: Expr, val body: List<Stmt>) : Stmt()
        data class For(
            override val line: Int,
            val varName: String,
            val from: Expr,
            val to: Expr,
            val body: List<Stmt>
        ) : Stmt()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  4. 结果模型
    // ══════════════════════════════════════════════════════════════════════

    data class ScriptError(val line: Int, val message: String) {
        override fun toString(): String = if (line > 0) "第 $line 行：$message" else message
    }

    data class Diagnostic(val line: Int, val message: String) {
        override fun toString(): String = if (line > 0) "第 $line 行：$message" else message
    }

    data class ParsedScript(
        val statements: List<Stmt>,
        val errors: List<ScriptError>,
        val warnings: List<Diagnostic>,
        val lineCount: Int
    ) {
        val ok: Boolean get() = errors.isEmpty()
    }

    /** 一条产出文本（预览用） */
    data class Output(
        val line: Int,
        val kind: String,   // "MESSAGE" / "TEXTOUT"
        val text: String
    )

    /** 一条命令执行记录 */
    data class TraceEntry(
        val line: Int,
        val command: String,
        val arg: String,
        val executed: Boolean,
        val note: String = ""
    )

    data class ScriptResult(
        val ok: Boolean,
        val outputs: List<Output>,
        val trace: List<TraceEntry>,
        val variables: Map<String, String>,
        val errors: List<ScriptError>,
        val warnings: List<Diagnostic>,
        val steps: Int,
        val stoppedReason: String = ""
    ) {
        /** 预览面板直接显示的多行文本 */
        fun previewText(): String = outputs.joinToString("\n") { it.text }

        /** 一行摘要 */
        fun summary(): String =
            if (!ok) {
                val first = errors.firstOrNull()?.toString() ?: "未知错误"
                "脚本失败：$first"
            } else {
                "执行完成：${outputs.size} 条输出，${trace.count { !it.executed }} 条动作（未执行），" +
                    "${steps} 步"
            }
    }

    /**
     * 脚本运行上下文。
     *
     * @param fields 占位符表（键不含 `%`）。元素数据用 [forElement] 生成。
     * @param initialVars 初始变量（名字可带或不带 `$`）
     */
    data class ScriptContext(
        val fields: Map<String, String> = emptyMap(),
        val initialVars: Map<String, String> = emptyMap(),
        val maxSteps: Int = 200_000,
        val maxOutputs: Int = 2_000
    ) {
        fun withField(key: String, value: String): ScriptContext =
            copy(fields = fields + (key to value))
    }

    /** 已支持的元素占位符（UI 里列出来给用户看；不支持的不会被偷偷补上）。 */
    val elementPlaceholders: List<Pair<String, String>> = listOf(
        "Title" to "元素标题",
        "Body" to "正文 HTML（原样）",
        "BodyText" to "正文纯文本（去标签）",
        "Question" to "问题面（Item 的 Q / Topic 的正文）",
        "Answer" to "答案面（Item 的 A）",
        "Source" to "来源/引用标题（没有则空）",
        "Date" to "今天日期 yyyy-MM-dd",
        "Slot" to "元素槽位",
        "Type" to "元素类型名（Topic/Item/Task/Concept）",
        "Reps" to "重复次数",
        "Interval" to "间隔（天）",
        "AF" to "A-Factor",
        "Forgetting" to "遗忘指数",
        "Priority" to "ordinal（原版优先值）",
        "Today" to "集合第几天（0-based）"
    )

    /** 用元素快照 + 可选补充信息造上下文。 */
    fun forElement(
        e: ElementView,
        todayDayIndex: Int = 0,
        source: String = "",
        question: String = "",
        answer: String = "",
        priority: Double = -1.0
    ): ScriptContext {
        val typeName = when (e.type) {
            com.supermemo.core.ElementType.TOPIC -> "Topic"
            com.supermemo.core.ElementType.ITEM -> "Item"
            com.supermemo.core.ElementType.TASK -> "Task"
            com.supermemo.core.ElementType.CONCEPT -> "Concept"
            else -> "Unknown(${e.type})"
        }
        val bodyText = stripHtml(e.body)
        val q = question.ifBlank {
            if (e.type == com.supermemo.core.ElementType.ITEM) e.body else e.body
        }
        return ScriptContext(
            fields = mapOf(
                "Title" to e.title,
                "Body" to e.body,
                "BodyText" to bodyText,
                "Question" to q,
                "Answer" to answer.ifBlank { bodyText },
                "Source" to source,
                "Date" to com.supermemo.data.TDateTime.toJavaDate(
                    com.supermemo.data.TDateTime.now()
                ).toLocalDate().toString(),
                "Slot" to e.slot.toString(),
                "Type" to typeName,
                "Reps" to e.reps.toString(),
                "Interval" to e.interval.toString(),
                "AF" to formatNum(e.af),
                "Forgetting" to e.forgettingIndex.toString(),
                "Priority" to if (priority >= 0.0) formatNum(priority) else formatNum(e.ordinal),
                "Today" to todayDayIndex.toString()
            )
        )
    }

    // ══════════════════════════════════════════════════════════════════════
    //  5. 解析
    // ══════════════════════════════════════════════════════════════════════

    /** 解析脚本（不执行）。错误全部收进 [ParsedScript.errors]，不抛异常。 */
    fun parse(text: String): ParsedScript {
        val p = Parser(text)
        return p.run()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  6. 执行
    // ══════════════════════════════════════════════════════════════════════

    /** 解析 + 执行。语法错误时不执行，直接返回错误。 */
    fun execute(text: String, context: ScriptContext = ScriptContext()): ScriptResult {
        val parsed = parse(text)
        if (!parsed.ok) {
            return ScriptResult(
                ok = false,
                outputs = emptyList(),
                trace = emptyList(),
                variables = emptyMap(),
                errors = parsed.errors,
                warnings = parsed.warnings,
                steps = 0,
                stoppedReason = "语法错误，未执行"
            )
        }
        return Interpreter(context, parsed.warnings).run(parsed.statements)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  7. 工具
    // ══════════════════════════════════════════════════════════════════════

    private fun formatNum(v: Double): String =
        if (v == Math.floor(v) && !v.isInfinite() && Math.abs(v) < 1e15) {
            v.toLong().toString()
        } else {
            String.format(Locale.ROOT, "%.4f", v).trimEnd('0').trimEnd('.')
        }

    /** 去 HTML 标签 + 解几个常见实体 + 压缩空白（分析/占位符共用）。 */
    fun stripHtml(html: String): String {
        if (html.isEmpty()) return ""
        val sb = StringBuilder(html.length)
        var inTag = false
        var i = 0
        while (i < html.length) {
            val c = html[i]
            when {
                c == '<' -> { inTag = true; sb.append(' ') }
                c == '>' && inTag -> { inTag = false; sb.append(' ') }
                !inTag -> sb.append(c)
            }
            i++
        }
        var s = sb.toString()
        s = s.replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&quot;", "\"")
            .replace("&#39;", "'")
        // 压缩空白但保留段落边界为单个空格
        s = s.replace(Regex("[\\t\\r\\n ]+"), " ").trim()
        return s
    }

    // ══════════════════════════════════════════════════════════════════════
    //  8. 递归下降解析器
    // ══════════════════════════════════════════════════════════════════════

    private class Parser(private val src: String) {

        private val lines: List<String> = src.replace("\r\n", "\n").replace('\r', '\n').split('\n')
        private val errors = ArrayList<ScriptError>()
        private val warnings = ArrayList<Diagnostic>()
        private var lineNo = 1

        fun run(): ParsedScript {
            val body = parseBlock(emptySet())
            return ParsedScript(body, errors, warnings, lines.size)
        }

        // ── 语句块 ─────────────────────────────────────────────────────
        // 返回语句列表；遇到属于外层的结束关键字时把控制权交回调用方。
        private fun parseBlock(stopKinds: Set<String>): List<Stmt> {
            val out = ArrayList<Stmt>()
            while (lineNo <= lines.size) {
                val raw = lines[lineNo - 1]
                val line = raw.trim()
                if (line.isEmpty() || line.startsWith(";")) {
                    lineNo++
                    continue
                }
                val kw = keywordOf(line)
                if (kw in stopKinds) return out

                val at = lineNo
                when {
                    kw == "label" -> {
                        val name = line.substring(5).trim()
                        if (name.isEmpty() || !isIdent(name)) {
                            err(at, "Label 后面要跟一个标签名（字母/数字/下划线）")
                        } else {
                            out.add(Stmt.LabelDef(at, name))
                        }
                        lineNo++
                    }
                    kw == "goto" -> {
                        val name = line.substring(4).trim()
                        if (name.isEmpty() || !isIdent(name)) {
                            err(at, "Goto 后面要跟一个标签名")
                        } else {
                            out.add(Stmt.GotoInstr(at, name))
                        }
                        lineNo++
                    }
                    kw == "set" -> {
                        out.add(parseSet(at, line))
                        lineNo++
                    }
                    kw == "if" -> {
                        out.add(parseIf(at, line))
                    }
                    kw == "while" -> {
                        out.add(parseWhile(at, line))
                    }
                    kw == "for" -> {
                        out.add(parseFor(at, line))
                    }
                    kw in setOf("else", "endif", "endwhile", "next", "endfor") -> {
                        // 不该到这里（stopKinds 会先接住），防御一下
                        err(at, "多余的 ${kw}")
                        lineNo++
                    }
                    else -> {
                        out.add(parseCommand(at, line))
                        lineNo++
                    }
                }
            }
            return out
        }

        // ── Set ────────────────────────────────────────────────────────
        private fun parseSet(at: Int, line: String): Stmt {
            val rest = line.substring(3).trim()
            val eq = rest.indexOf('=')
            if (eq <= 0) {
                err(at, "Set 语法：Set \$变量 = 表达式")
                return Stmt.Cmd(at, "Set", rest)
            }
            val name = rest.substring(0, eq).trim().removePrefix("$")
            if (name.isEmpty() || !isIdent(name)) {
                err(at, "Set 的变量名不合法：'${rest.substring(0, eq).trim()}'")
            }
            val exprText = rest.substring(eq + 1).trim()
            val expr = ExprParser(exprText, at, errors).parse()
            return Stmt.SetVar(at, name, expr ?: Expr.Str(""))
        }

        // ── If ─────────────────────────────────────────────────────────
        private fun parseIf(at: Int, line: String): Stmt {
            var condText = line.substring(2).trim()
            if (condText.endsWith("Then", ignoreCase = true)) {
                condText = condText.dropLast(4).trim()
            }
            if (condText.isEmpty()) err(at, "If 后面要跟条件表达式")
            val cond = ExprParser(condText, at, errors).parse() ?: Expr.Num(0.0)
            lineNo++
            val thenBody = parseBlock(setOf("else", "endif"))
            var elseBody: List<Stmt> = emptyList()
            if (lineNo <= lines.size) {
                val kw = keywordOf(lines[lineNo - 1].trim())
                if (kw == "else") {
                    lineNo++
                    elseBody = parseBlock(setOf("endif"))
                }
                if (lineNo <= lines.size && keywordOf(lines[lineNo - 1].trim()) == "endif") {
                    lineNo++
                } else {
                    err(at, "If 缺少 EndIf")
                }
            } else {
                err(at, "If 缺少 EndIf")
            }
            return Stmt.If(at, cond, thenBody, elseBody)
        }

        // ── While ──────────────────────────────────────────────────────
        private fun parseWhile(at: Int, line: String): Stmt {
            val condText = line.substring(5).trim()
            if (condText.isEmpty()) err(at, "While 后面要跟条件表达式")
            val cond = ExprParser(condText, at, errors).parse() ?: Expr.Num(0.0)
            lineNo++
            val body = parseBlock(setOf("endwhile"))
            if (lineNo <= lines.size && keywordOf(lines[lineNo - 1].trim()) == "endwhile") {
                lineNo++
            } else {
                err(at, "While 缺少 EndWhile")
            }
            return Stmt.While(at, cond, body)
        }

        // ── For ────────────────────────────────────────────────────────
        private fun parseFor(at: Int, line: String): Stmt {
            val rest = line.substring(3).trim()
            val eq = rest.indexOf('=')
            if (eq <= 0) {
                err(at, "For 语法：For \$变量 = 起始 To 结束")
                return Stmt.Cmd(at, "For", rest)
            }
            val name = rest.substring(0, eq).trim().removePrefix("$")
            if (name.isEmpty() || !isIdent(name)) {
                err(at, "For 的变量名不合法")
            }
            val after = rest.substring(eq + 1)
            // 找独立的 To（大小写不敏感）
            val toIdx = Regex("(?i)\\bto\\b").find(after)
            if (toIdx == null) {
                err(at, "For 缺少 To")
                lineNo++
                return Stmt.Cmd(at, "For", rest)
            }
            val fromText = after.substring(0, toIdx.range.first).trim()
            val toText = after.substring(toIdx.range.last + 1).trim()
            val from = ExprParser(fromText, at, errors).parse() ?: Expr.Num(0.0)
            val to = ExprParser(toText, at, errors).parse() ?: Expr.Num(0.0)
            lineNo++
            val body = parseBlock(setOf("next", "endfor"))
            if (lineNo <= lines.size) {
                val kw = keywordOf(lines[lineNo - 1].trim())
                if (kw == "next" || kw == "endfor") lineNo++ else err(at, "For 缺少 Next")
            } else {
                err(at, "For 缺少 Next")
            }
            return Stmt.For(at, name, from, to, body)
        }

        // ── 原版命令 ───────────────────────────────────────────────────
        private fun parseCommand(at: Int, line: String): Stmt {
            val m = Regex("^(\\S+)(?:\\s+(.*))?$").find(line)
            val name = m?.groupValues?.get(1) ?: line
            val arg = (m?.groupValues?.getOrNull(2) ?: "").trim()
            val cmd = commandIndex[name.lowercase(Locale.ROOT)]
            if (cmd == null) {
                err(at, "不支持的命令 '$name'（原版 uScriptEditor 只有 32 个命令 + ';' 注释，见命令表）")
                return Stmt.Cmd(at, name, arg)
            }
            if (cmd.name == ";") {
                // 走到这里说明行首不是 ';'，但命令名恰好是 ';' 不可能；保守返回注释
                return Stmt.Cmd(at, ";", arg)
            }
            if (cmd.takesArg && arg.isEmpty()) {
                warnings.add(Diagnostic(at, "命令 ${cmd.name} 通常需要一个参数（示例：${cmd.template()}）"))
            }
            if (!cmd.takesArg && arg.isNotEmpty()) {
                err(at, "命令 ${cmd.name} 不接受参数（原版无参命令），却收到 '${arg}'")
            }
            return Stmt.Cmd(at, cmd.name, arg)
        }

        private fun err(line: Int, msg: String) {
            errors.add(ScriptError(line, msg))
        }

        private fun keywordOf(line: String): String {
            val m = Regex("^([A-Za-z]+)\\b").find(line) ?: return ""
            return m.groupValues[1].lowercase(Locale.ROOT)
        }

        private fun isIdent(s: String): Boolean = Regex("^[A-Za-z_][A-Za-z0-9_]*$").matches(s)
    }

    // ══════════════════════════════════════════════════════════════════════
    //  9. 表达式解析
    // ══════════════════════════════════════════════════════════════════════

    private class ExprParser(
        private val text: String,
        private val line: Int,
        private val errors: MutableList<ScriptError>
    ) {
        private var pos = 0

        fun parse(): Expr? {
            val e = runCatching { parseOr() }.getOrElse { t ->
                errors.add(ScriptError(line, "表达式解析失败：${t.message ?: "语法错误"}"))
                return null
            }
            skipWs()
            if (pos < text.length) {
                errors.add(
                    ScriptError(line, "表达式里有多余内容：'${text.substring(pos).trim()}'")
                )
                return null
            }
            return e
        }

        private fun parseOr(): Expr {
            var left = parseAnd()
            while (true) {
                skipWs()
                if (matchWord("or")) left = Expr.Binary("or", left, parseAnd()) else break
            }
            return left
        }

        private fun parseAnd(): Expr {
            var left = parseNot()
            while (true) {
                skipWs()
                if (matchWord("and")) left = Expr.Binary("and", left, parseNot()) else break
            }
            return left
        }

        private fun parseNot(): Expr {
            skipWs()
            if (matchWord("not")) return Expr.Unary("not", parseNot())
            return parseCmp()
        }

        private fun parseCmp(): Expr {
            var left = parseAdd()
            skipWs()
            val op = when {
                peek("<>") || peek("!=") -> "!=".also { pos += 2 }
                peek("<=") -> "<=".also { pos += 2 }
                peek(">=") -> ">=".also { pos += 2 }
                peek("==") -> "=".also { pos += 2 }
                peek("<") -> "<".also { pos += 1 }
                peek(">") -> ">".also { pos += 1 }
                peek("=") -> "=".also { pos += 1 }
                else -> null
            } ?: return left
            left = Expr.Binary(op, left, parseAdd())
            return left
        }

        private fun parseAdd(): Expr {
            var left = parseMul()
            while (true) {
                skipWs()
                val op = when {
                    peek("+") -> "+".also { pos += 1 }
                    peek("-") -> "-".also { pos += 1 }
                    else -> null
                } ?: break
                left = Expr.Binary(op, left, parseMul())
            }
            return left
        }

        private fun parseMul(): Expr {
            var left = parseUnary()
            while (true) {
                skipWs()
                val op = when {
                    peek("*") -> "*".also { pos += 1 }
                    peek("/") -> "/".also { pos += 1 }
                    else -> null
                } ?: break
                left = Expr.Binary(op, left, parseUnary())
            }
            return left
        }

        private fun parseUnary(): Expr {
            skipWs()
            if (peek("-")) {
                pos++
                return Expr.Unary("-", parseUnary())
            }
            if (peek("+")) {
                pos++
                return parseUnary()
            }
            return parsePrimary()
        }

        private fun parsePrimary(): Expr {
            skipWs()
            if (pos >= text.length) throw IllegalStateException("表达式意外结束")
            val c = text[pos]
            if (c == '(') {
                pos++
                val e = parseOr()
                skipWs()
                if (!peek(")")) throw IllegalStateException("缺少右括号")
                pos++
                return e
            }
            if (c == '"' || c == '\'') {
                val quote = c
                pos++
                val sb = StringBuilder()
                while (pos < text.length && text[pos] != quote) {
                    if (text[pos] == '\\' && pos + 1 < text.length) {
                        pos++
                    }
                    sb.append(text[pos])
                    pos++
                }
                if (pos >= text.length) throw IllegalStateException("字符串没有结束引号")
                pos++
                return Expr.Str(sb.toString())
            }
            if (c == '$') {
                pos++
                val name = readIdent()
                if (name.isEmpty()) throw IllegalStateException("'$' 后面缺变量名")
                return Expr.Var(name)
            }
            if (c.isDigit() || (c == '.' && pos + 1 < text.length && text[pos + 1].isDigit())) {
                return Expr.Num(readNumber())
            }
            if (c.isLetter() || c == '_') {
                val word = readIdent()
                return when (word.lowercase(Locale.ROOT)) {
                    "true" -> Expr.Num(1.0)
                    "false" -> Expr.Num(0.0)
                    "and", "or", "not", "to" ->
                        throw IllegalStateException("意外关键字 '$word'")
                    else -> throw IllegalStateException(
                        "未知标识符 '$word'（变量要写 \$名字；表达式不支持函数调用）"
                    )
                }
            }
            throw IllegalStateException("无法识别的字符 '$c'")
        }

        private fun readNumber(): Double {
            val start = pos
            while (pos < text.length && (text[pos].isDigit() || text[pos] == '.')) pos++
            // 指数
            if (pos < text.length && (text[pos] == 'e' || text[pos] == 'E')) {
                val save = pos
                pos++
                if (pos < text.length && (text[pos] == '+' || text[pos] == '-')) pos++
                var digits = 0
                while (pos < text.length && text[pos].isDigit()) { pos++; digits++ }
                if (digits == 0) pos = save
            }
            return text.substring(start, pos).toDoubleOrNull()
                ?: throw IllegalStateException("数字格式错误 '${text.substring(start, pos)}'")
        }

        private fun readIdent(): String {
            val start = pos
            while (pos < text.length && (text[pos].isLetterOrDigit() || text[pos] == '_')) pos++
            return text.substring(start, pos)
        }

        private fun skipWs() {
            while (pos < text.length && text[pos].isWhitespace()) pos++
        }

        private fun peek(s: String): Boolean =
            text.regionMatches(pos, s, 0, s.length)

        private fun matchWord(w: String): Boolean {
            if (!text.regionMatches(pos, w, 0, w.length, ignoreCase = true)) return false
            val after = pos + w.length
            if (after < text.length && (text[after].isLetterOrDigit() || text[after] == '_')) {
                return false
            }
            pos = after
            return true
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  10. 编译器（AST → 平坦指令，If/While/For 编译成跳转）
    // ══════════════════════════════════════════════════════════════════════

    private sealed class Instr {
        abstract val line: Int

        data class Cmd(override val line: Int, val name: String, val arg: String) : Instr()
        data class SetVar(override val line: Int, val name: String, val expr: Expr) : Instr()
        data class LabelDef(override val line: Int, val name: String) : Instr()
        data class GotoInstr(override val line: Int, val label: String) : Instr()
        data class JumpIf(override val line: Int, val cond: Expr, var target: Int) : Instr()
        data class Jump(override val line: Int, var target: Int) : Instr()
    }

    private class Compiler {
        val out = ArrayList<Instr>()

        fun compile(stmts: List<Stmt>) {
            for (s in stmts) compileOne(s)
        }

        private fun emit(i: Instr): Int {
            out.add(i)
            return out.size - 1
        }

        private fun compileOne(s: Stmt) {
            when (s) {
                is Stmt.Cmd -> emit(Instr.Cmd(s.line, s.name, s.arg))
                is Stmt.SetVar -> emit(Instr.SetVar(s.line, s.name, s.expr))
                is Stmt.LabelDef -> emit(Instr.LabelDef(s.line, s.name))
                is Stmt.GotoInstr -> emit(Instr.GotoInstr(s.line, s.label))
                is Stmt.If -> {
                    val jf = emit(Instr.JumpIf(s.line, s.cond, -1))
                    compile(s.thenBody)
                    if (s.elseBody.isEmpty()) {
                        (out[jf] as Instr.JumpIf).target = out.size
                    } else {
                        val jEnd = emit(Instr.Jump(s.line, -1))
                        (out[jf] as Instr.JumpIf).target = out.size
                        compile(s.elseBody)
                        (out[jEnd] as Instr.Jump).target = out.size
                    }
                }
                is Stmt.While -> {
                    val start = out.size
                    val jf = emit(Instr.JumpIf(s.line, s.cond, -1))
                    compile(s.body)
                    emit(Instr.Jump(s.line, start))
                    (out[jf] as Instr.JumpIf).target = out.size
                }
                is Stmt.For -> {
                    emit(Instr.SetVar(s.line, s.varName, s.from))
                    val start = out.size
                    val cond = Expr.Binary(
                        "<=",
                        Expr.Var(s.varName),
                        s.to
                    )
                    val jf = emit(Instr.JumpIf(s.line, cond, -1))
                    compile(s.body)
                    emit(
                        Instr.SetVar(
                            s.line, s.varName,
                            Expr.Binary("+", Expr.Var(s.varName), Expr.Num(1.0))
                        )
                    )
                    emit(Instr.Jump(s.line, start))
                    (out[jf] as Instr.JumpIf).target = out.size
                }
            }
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  11. 解释器
    // ══════════════════════════════════════════════════════════════════════

    private sealed class Value {
        data class Num(val v: Double) : Value()
        data class Str(val v: String) : Value()

        fun asString(): String = when (this) {
            is Num -> formatNum(v)
            is Str -> v
        }

        fun asNumber(): Double = when (this) {
            is Num -> v
            is Str -> v.trim().toDoubleOrNull() ?: 0.0
        }

        fun truthy(): Boolean = when (this) {
            is Num -> v != 0.0
            is Str -> v.isNotEmpty() && v != "0" && !v.equals("false", true)
        }
    }

    private class Interpreter(
        private val ctx: ScriptContext,
        private val warnings: List<Diagnostic>
    ) {
        private val vars = LinkedHashMap<String, Value>()
        private val outputs = ArrayList<Output>()
        private val trace = ArrayList<TraceEntry>()
        private val errors = ArrayList<ScriptError>()
        private val localWarnings = ArrayList(warnings)
        private var steps = 0
        private var stopped = ""

        private val fieldsLower: Map<String, String> =
            ctx.fields.entries.associate { it.key.lowercase(Locale.ROOT) to it.value }

        init {
            for ((k, v) in ctx.initialVars) {
                vars[k.removePrefix("$")] = Value.Str(v)
            }
        }

        fun run(statements: List<Stmt>): ScriptResult {
            val compiler = Compiler()
            compiler.compile(statements)
            val program = compiler.out
            val labels = HashMap<String, Int>()
            for ((i, ins) in program.withIndex()) {
                if (ins is Instr.LabelDef) {
                    val key = ins.name.lowercase(Locale.ROOT)
                    if (labels.containsKey(key)) {
                        errors.add(ScriptError(ins.line, "标签 '${ins.name}' 重复定义"))
                    } else {
                        labels[key] = i
                    }
                }
            }

            var pc = 0
            while (pc < program.size) {
                if (steps++ > ctx.maxSteps) {
                    stopped = "超出最大步数 ${ctx.maxSteps}（疑似死循环）"
                    errors.add(ScriptError(0, stopped))
                    break
                }
                val ins = program[pc]
                var next = pc + 1
                try {
                    when (ins) {
                        is Instr.Cmd -> execCommand(ins)
                        is Instr.SetVar -> {
                            val v = eval(ins.expr)
                            if (v != null) vars[ins.name] = v
                        }
                        is Instr.LabelDef -> Unit
                        is Instr.GotoInstr -> {
                            val target = labels[ins.label.lowercase(Locale.ROOT)]
                            if (target == null) {
                                errors.add(ScriptError(ins.line, "Goto 目标标签不存在：'${ins.label}'"))
                                stopped = "Goto 目标不存在"
                                return build(false)
                            }
                            next = target
                        }
                        is Instr.JumpIf -> {
                            val v = eval(ins.cond)
                            if (v == null) {
                                stopped = "条件求值失败"
                                return build(false)
                            }
                            if (!v.truthy()) next = ins.target
                        }
                        is Instr.Jump -> next = ins.target
                    }
                } catch (t: Throwable) {
                    errors.add(ScriptError(ins.line, "执行失败：${t.message ?: t.javaClass.simpleName}"))
                    stopped = "执行异常"
                    return build(false)
                }
                pc = next
            }

            if (warnings.isEmpty() && localWarnings.isNotEmpty()) {
                // localWarnings 里可能追加了运行时警告
            }
            return build(errors.isEmpty())
        }

        private fun build(ok0: Boolean): ScriptResult = ScriptResult(
            ok = ok0 && errors.isEmpty(),
            outputs = outputs.toList(),
            trace = trace.toList(),
            variables = vars.mapValues { it.value.asString() },
            errors = errors.toList(),
            warnings = localWarnings.toList(),
            steps = steps,
            stoppedReason = stopped
        )

        // ── 命令执行 ───────────────────────────────────────────────────
        private fun execCommand(ins: Instr.Cmd) {
            val name = ins.name.lowercase(Locale.ROOT)
            val arg = expand(ins.arg, ins.line)
            if (name in textCommands) {
                val text = if (name == "textout") {
                    // TextOut 的两个参数：组件号 + 文本
                    val stripped = arg.trimStart()
                    val sp = stripped.indexOfFirst { it.isWhitespace() }
                    if (sp > 0 && stripped.substring(0, sp).toIntOrNull() != null) {
                        val comp = stripped.substring(0, sp)
                        val body = stripped.substring(sp + 1).trim()
                        "组件 $comp：$body"
                    } else {
                        arg
                    }
                } else {
                    arg
                }
                outputs.add(Output(ins.line, if (name == "textout") "TEXTOUT" else "MESSAGE", text))
                if (outputs.size > ctx.maxOutputs) {
                    throw IllegalStateException("输出超过 ${ctx.maxOutputs} 条上限")
                }
                trace.add(TraceEntry(ins.line, ins.name, arg, true))
                return
            }
            // 其余原版命令：没有运行时，只记录、不假装执行
            trace.add(
                TraceEntry(
                    ins.line, ins.name, arg, false,
                    note = "本工程没有原版组件/媒体运行时，未执行"
                )
            )
        }

        // ── 表达式求值 ─────────────────────────────────────────────────
        private fun eval(e: Expr): Value? {
            return when (e) {
            is Expr.Num -> Value.Num(e.value)
            is Expr.Str -> Value.Str(e.value)
            is Expr.Var -> {
                val v = vars[e.name]
                if (v == null) {
                    localWarnings.add(Diagnostic(0, "变量 '\$${e.name}' 未赋值（按 0 处理）"))
                    Value.Num(0.0)
                } else v
            }
            is Expr.Unary -> {
                val v = eval(e.operand) ?: return null
                when (e.op) {
                    "-" -> Value.Num(-v.asNumber())
                    "not" -> Value.Num(if (v.truthy()) 0.0 else 1.0)
                    else -> v
                }
            }
            is Expr.Binary -> {
                // and/or 短路
                if (e.op == "and") {
                    val l = eval(e.left) ?: return null
                    if (!l.truthy()) return Value.Num(0.0)
                    val r = eval(e.right) ?: return null
                    return Value.Num(if (r.truthy()) 1.0 else 0.0)
                }
                if (e.op == "or") {
                    val l = eval(e.left) ?: return null
                    if (l.truthy()) return Value.Num(1.0)
                    val r = eval(e.right) ?: return null
                    return Value.Num(if (r.truthy()) 1.0 else 0.0)
                }
                val l = eval(e.left) ?: return null
                val r = eval(e.right) ?: return null
                when (e.op) {
                    "+" -> if (l is Value.Str || r is Value.Str) {
                        Value.Str(l.asString() + r.asString())
                    } else Value.Num(l.asNumber() + r.asNumber())
                    "-" -> Value.Num(l.asNumber() - r.asNumber())
                    "*" -> Value.Num(l.asNumber() * r.asNumber())
                    "/" -> {
                        val d = r.asNumber()
                        if (d == 0.0) throw ArithmeticException("除以 0")
                        Value.Num(l.asNumber() / d)
                    }
                    "<" -> Value.Num(if (numCmp(l, r) < 0) 1.0 else 0.0)
                    ">" -> Value.Num(if (numCmp(l, r) > 0) 1.0 else 0.0)
                    "<=" -> Value.Num(if (numCmp(l, r) <= 0) 1.0 else 0.0)
                    ">=" -> Value.Num(if (numCmp(l, r) >= 0) 1.0 else 0.0)
                    "=" -> Value.Num(if (equal(l, r)) 1.0 else 0.0)
                    "!=" -> Value.Num(if (!equal(l, r)) 1.0 else 0.0)
                    else -> throw IllegalStateException("未知运算符 '${e.op}'")
                }
            }
            }
        }

        /** 两边都能当数字就数字比，否则按字符串比。 */
        private fun numCmp(l: Value, r: Value): Int {
            val ln = l.asNumber()
            val rn = r.asNumber()
            if ((l is Value.Num || l.asString().toDoubleOrNull() != null) &&
                (r is Value.Num || r.asString().toDoubleOrNull() != null)
            ) {
                return ln.compareTo(rn)
            }
            return l.asString().compareTo(r.asString())
        }

        private fun equal(l: Value, r: Value): Boolean {
            if (l is Value.Num || r is Value.Num) {
                val ld = l.asString().toDoubleOrNull()
                val rd = r.asString().toDoubleOrNull()
                if (ld != null && rd != null) return ld == rd
            }
            return l.asString() == r.asString()
        }

        // ── 占位符 / 变量展开 ──────────────────────────────────────────
        private val placeholderRe = Regex("%([A-Za-z_][A-Za-z0-9_]*)%")
        private val varRe = Regex("\\$([A-Za-z_][A-Za-z0-9_]*)")

        fun expand(arg: String, line: Int): String {
            if (arg.isEmpty()) return arg
            var s = arg
            if (s.contains('%')) {
                s = placeholderRe.replace(s) { m ->
                    val key = m.groupValues[1]
                    val v = ctx.fields[key] ?: fieldsLower[key.lowercase(Locale.ROOT)]
                    if (v == null) {
                        localWarnings.add(Diagnostic(line, "未知占位符 %$key%（原样保留）"))
                        m.value
                    } else v
                }
            }
            if (s.contains('$')) {
                s = varRe.replace(s) { m ->
                    val v = vars[m.groupValues[1]]
                    if (v == null) {
                        localWarnings.add(Diagnostic(line, "变量 \$${m.groupValues[1]} 未赋值（原样保留）"))
                        m.value
                    } else v.asString()
                }
            }
            return s
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  12. 语法速查（给编辑器 UI 的「帮助」）
    // ══════════════════════════════════════════════════════════════════════

    val syntaxHelp: String = """
脚本语法（本工程扩展部分标 EXT；原版只有命令 + ; 注释 + Label/Goto）
────────────────────────────────────────────────────────────
; 注释行
Label 名字                ← 原版
Goto 名字                 ← 原版
Element 12 / Message 文本 / TextOut 1 文本 ...   ← 原版 32 命令
Set ${'$'}x = 1 + 2          ← EXT 变量/表达式
If ${'$'}x > 2 Then         ← EXT 条件
  Message 大
Else
  Message 小
EndIf
While ${'$'}x < 10         ← EXT 循环
  Set ${'$'}x = ${'$'}x + 1
EndWhile
For ${'$'}i = 1 To 3        ← EXT 计数循环
  TextOut 1 第 ${'$'}i 行
Next
占位符：%Title% %Body% %BodyText% %Question% %Answer% %Source%
        %Date% %Slot% %Type% %Reps% %Interval% %AF% %Forgetting% %Priority% %Today%
比较：=  <>  <  <=  >  >=    逻辑：And Or Not    算术：+ - * /
不支持：Pascal 片段（begin/end）、函数调用、数组、原版运行时动作的执行。
""".trimIndent()
}
