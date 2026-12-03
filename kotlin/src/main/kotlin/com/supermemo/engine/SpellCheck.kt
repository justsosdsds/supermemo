package com.supermemo.engine

import com.supermemo.core.CollectionReader
import java.io.File
import kotlin.math.abs
import kotlin.math.min

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  拼写检查（uSpellDlg 12h）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 原版情况（诚实说明）───────────────────────────────────────────────────
 * `uSpellDlg.pas` 头部写得很清楚：本复刻**没有 Hunspell / 词典文件**
 * （集合里连 `registry\Style` / Spelling 族都不存在），所以对话框只做
 * 「显示待查词 / 填替换词 / 忽略」，**查词与建议由调用方提供**，并明确
 * 「不伪造建议」。也就是说，Pascal 侧没有拼写检查引擎。
 *
 * ── 这里的实现（任务书要求的两种词源，不是伪造）──────────────────────────
 * 任务书要求「不引入词典依赖」，用两个**真实可查**的来源：
 *   1. **集合里已有的英文词**：扫所有元素的标题 + 正文，按英文词边界建索引；
 *      （[Dictionary.fromCollection]）
 *   2. **内置常用词表**：[BUILTIN_WORDS]，约 500 个高频英文词，硬编码。
 * 在这两个来源里都查不到的词 = 疑似错词。建议（suggestions）是在**这两个
 * 来源的并集**里做编辑距离 ≤ 2 的检索，所以建议词一定来自真实数据，
 * 不是脑补。
 *
 * 已知边界（写进报告）：
 *   · 专有名词 / 专业词会被误报，除非它出现在集合正文或用户词典里；
 *   · 全大写缩写（≤6 个字母）一律跳过，避免把 SMP、HTML 之类标红；
 *   · HTML 标签、实体、URL 不参与检查（[tokenizeVisible]）。
 *
 * 用户词典写 `%APPDATA%\SuperMemoKotlin\spell-user.txt`（一行一个词），
 * 由 UI 的「加入词典」按钮维护。
 */
object SpellCheck {

    /** 一个可见英文词在**原文（HTML）**里的区间。 */
    data class Token(val word: String, val start: Int, val end: Int)

    /** 一个疑似错词 + 建议。 */
    data class Suspect(
        val word: String,
        val start: Int,
        val end: Int,
        val suggestions: List<String>
    )

    data class Report(
        /** 扫过的可见词数 */
        val scanned: Int,
        val suspects: List<Suspect>,
        val dictionarySize: Int
    ) {
        val counts: Int get() = suspects.size
        val unknownWords: List<String>
            get() = suspects.map { it.word.lowercase() }.distinct()
    }

    // ══════════════════════════════════════════════════════════════════════
    //  内置常用词表（硬编码；按主题分组，方便以后补词）
    // ══════════════════════════════════════════════════════════════════════

    val BUILTIN_WORDS: Set<String> = buildSet {
        // 功能词 / 代词 / 介词
        addAll(
            """
            a an the and or but if then than that this these those there here
            i you he she it we they me him her us them my your his its our their
            mine yours hers ours theirs myself yourself himself herself itself
            ourselves yourselves themselves who whom whose which what when where
            why how whether because while although though unless until since
            before after during through across against between among within
            without about above below under over into onto from off out up down
            in on at by for with of to as per via near
            """.trimIndent().split(Regex("\\s+"))
        )
        // 常用动词
        addAll(
            """
            be am is are was were been being have has had having do does did
            done doing will would shall should can could may might must ought
            make makes made making get gets got getting go goes went gone going
            come comes came coming see sees saw seen seeing look looks looked
            looking say says said saying tell tells told telling know knows knew
            known knowing think thinks thought thinking take takes took taken
            taking give gives gave given giving find finds found finding use
            uses used using work works worked working call calls called calling
            try tries tried trying ask asks asked asking need needs needed
            needing feel feels felt feeling become becomes became becoming
            leave leaves left leaving put puts putting mean means meant meaning
            keep keeps kept keeping let lets letting begin begins began begun
            beginning seem seems seemed seeming help helps helped helping talk
            talks talked talking turn turns turned turning start starts started
            starting show shows showed shown showing hear hears heard hearing
            play plays played playing run runs ran running move moves moved
            moving like likes liked liking live lives lived living believe
            believes believed believing hold holds held holding bring brings
            brought bringing happen happens happened happening write writes
            wrote written writing provide provides provided providing sit sits
            sat sitting stand stands stood standing lose loses lost losing pay
            pays paid paying meet meets met meeting include includes included
            including continue continues continued continuing set sets setting
            learn learns learned learnt learning change changes changed changing
            lead leads led leading understand understands understood
            understanding watch watches watched watching follow follows followed
            following stop stops stopped stopping create creates created
            creating speak speaks spoke spoken speaking read reads reading
            allow allows allowed allowing add adds added adding spend spends
            spent spending grow grows grew grown growing open opens opened
            opening walk walks walked walking win wins won winning offer offers
            offered offering remember remembers remembered remembering love
            loves loved loving consider considers considered considering appear
            appears appeared appearing buy buys bought buying wait waits waited
            waiting serve serves served serving die dies died dying send sends
            sent sending expect expects expected expecting build builds built
            building stay stays stayed staying fall falls fell fallen falling
            cut cuts cutting reach reaches reached reaching kill kills killed
            killing remain remains remained remaining answer answers answered
            answering agree agrees agreed agreeing study studies studied
            studying review reviews reviewed reviewing repeat repeats repeated
            repeating forget forgets forgot forgotten forgetting memorize
            memorizes memorized memorizing schedule schedules scheduled
            scheduling collect collects collected collecting postpone
            postpones postponed postponing
            """.trimIndent().split(Regex("\\s+"))
        )
        // 常用名词
        addAll(
            """
            time year people way day man thing woman life child world school
            state family student group country problem hand part place case week
            company system program question work government number night point
            home water room mother area money story fact month lot right study
            book eye job word business issue side kind head house service friend
            father power hour game line end member law car city community name
            president team minute idea kid body information back parent face
            others level office door health person art war history party result
            change morning reason research girl guy moment air teacher force
            education foot boy age policy process music market sense nation plan
            college interest death experience effect use class control care field
            development role effort rate heart drug show leader light voice wife
            police mind price report decision son view relationship town road arm
            difference value building action model season society tax director
            position player record paper space ground form event official matter
            center couple site project activity star table need court oil
            situation cost industry figure street image phone data picture
            practice piece land product doctor wall patient worker news test
            movie north love support technology step baby computer type attention
            film tree source organization hair century evidence window culture
            chance brother energy period course summer plant opportunity term
            letter condition choice rule daughter administration south husband
            congress floor campaign material population economy hospital church
            close thousand risk current fire future wrong involve defense
            anyone increase security bank myself certainly west sport board
            subject officer private rest behavior deal performance fight throw
            top quickly past goal second bed order author fill represent focus
            foreign drop blood upon agency push nature color recently store
            reduce sound note fine near movement page enter share common poor
            natural race concern series significant similar hot language usually
            response dead rise animal factor decade article shoot east save seven
            artist away scene stock career despite central eight thus treatment
            beyond happy exactly protect approach lie size dog fund serious
            occur media ready sign thought list individual simple quality
            pressure accept answer hard resource identify left meeting determine
            prepare disease whatever success argue cup particularly amount ability
            staff recognize indicate character growth loss degree wonder attack
            herself region television box training pretty trade election
            everybody physical lay general feeling standard bill message fail
            outside arrive analysis benefit sex forward lawyer present section
            environmental glass skill sister professor operation financial crime
            stage ok compare authority miss design sort act ten knowledge gun
            station blue strategy clearly discuss indeed truth song example
            democratic check environment leg dark public various rather laugh
            guess executive set rock forget claim remove manager enjoy network
            legal religious cold final main science green memory card above seat
            cell establish nice trial expert spring firm radio visit management
            avoid imagine tonight huge ball finish yourself theory impact respond
            statement maintain charge popular traditional onto reveal direction
            weapon employee cultural contain peace pain apply measure wide shake
            fly interview manage chair fish particular camera structure politics
            perform bit weight suddenly discover candidate production treat trip
            evening affect inside conference unit best style adult worry range
            mention deep edge specific writer trouble necessary throughout
            challenge fear shoulder institution middle sea dream bar beautiful
            property instead improve stuff detail method sign somebody magazine
            hotel soldier reflect heavy sexual bag heat marriage tough sing
            purpose surface exist pattern whom skin agent owner machine gas ahead
            generation commercial address cancer item reality coach yard beat
            violence total tend investment discussion finger garden notice
            collection modern task partner positive civil kitchen consumer shot
            budget wish painting scientist safe agreement capital mouth victim
            newspaper responsibility smile attorney score account interesting
            audience rich dinner vote western relate travel debate prevent citizen
            majority none front born admit senior assume wind key professional
            mission fast alone customer suffer speech successful option participant
            southern fresh eventually forest video global reform access restaurant
            judge publish relation release bird opinion credit critical corner
            concerned recall version stare safety effective neighborhood indeed
            inch expense prove hang entire content chest individual
            """.trimIndent().split(Regex("\\s+"))
        )
        // 形容词 / 副词 / 数字 / 时间
        addAll(
            """
            good new first last long great little own other old right big high
            different small large next early young important few public bad same
            able best better big black white red blue green yellow brown grey
            gray orange purple pink gold golden silver clear dark bright light
            heavy easy hard fast slow hot cold warm cool wet dry full empty open
            closed free busy ready simple complex hard soft strong weak rich poor
            happy sad angry afraid tired hungry thirsty beautiful ugly clean
            dirty quiet loud safe dangerous healthy sick dead alive true false
            real sure certain possible impossible necessary special general
            common usual unusual normal strange interesting boring important
            difficult quick quickly slowly really very too also just only even
            still already yet again ever never always often sometimes rarely
            usually almost nearly quite rather enough more most less least many
            much some any no none all both each every either neither another
            such same whole half one two three four five six seven eight nine
            ten eleven twelve twenty thirty forty fifty hundred thousand million
            billion zero once twice today tomorrow yesterday now then soon late
            early morning afternoon evening night week month year hour minute
            second monday tuesday wednesday thursday friday saturday sunday
            january february march april may june july august september october
            november december spring summer autumn winter
            """.trimIndent().split(Regex("\\s+"))
        )
        // 学习 / 计算机 / 本工程常用词
        addAll(
            """
            card cards item items topic topics element elements collection
            supermemo learning learn memory remember repetition repetitions
            interval intervals priority priorities schedule scheduling review
            reviews review grade grades grading answer answers question questions
            spelling spell dictionary word words text texts html css style styles
            stylesheet font color colour background image images picture pictures
            file files data database system systems program programs software
            computer computers internet web website page pages link links click
            clicking button buttons window windows dialog dialogs menu menus
            keyboard mouse screen display view edit editor editing save saving
            load loading open opening close closing delete deleting remove
            removing insert inserting copy paste search find replace change
            changing setting settings option options default defaults custom
            user users name names title titles body content contents number
            numbers value values time times date dates day days week weeks month
            months year years load loads workload burden outstanding pending
            due overdue postpone postponed postponement mercy reschedule
            rescheduling simulate simulation chart charts graph graphs table
            tables list lists tree trees node nodes root child children parent
            ancestors ancestor breadcrumb back forward history navigate
            navigation toolbar panel view form field fields label labels
            checkbox radio slider bar chart preview apply cancel ok yes no
            correct wrong error errors warning warnings info information
            version versions update updated upgrade download upload import
            imported export exported backup restore recovery registry concept
            concepts reference references template templates component components
            script scripts tool tools analysis statistics stats average total
            count counts maximum minimum percent percentage ratio factor
            stability difficulty knowledge source sources reader reading read
            point points line lines paragraph paragraphs heading headings bold
            italic underline strike highlight extract extractor cloze clozed
            drag drop match hit area region coordinate coordinates polygon
            rectangle ellipse circle square shape shapes image audio video
            sound player media mail email folder directory path pathname
            """.trimIndent().split(Regex("\\s+"))
        )
        // 常见专有名词（避免预览文本误报；也是英文常见词）
        addAll(
            """
            paris france london england america american europe european asia
            asian china chinese japan japanese german germany english spanish
            italian russian africa australia canada india
            """.trimIndent().split(Regex("\\s+"))
        )
        // 常用词补集（演示文本 / 常见拼写错误的目标词）
        addAll(
            """
            receive receives received receiving sentence sentences mistake mistakes
            misspelled misspelling spelling spellings jump jumps jumped jumping
            lazy lazy fox foxes over under around across along behind beside
            everybody everybody everything something anything nothing someone
            anyone everyone nobody nowhere somewhere anywhere somewhere
            because although however therefore moreover besides instead
            already always never often sometimes usually rarely seldom
            quickly slowly carefully easily hardly nearly almost quite rather
            beautiful wonderful terrible horrible amazing exciting interesting
            boring difficult important necessary possible impossible
            accept except expect inspect respect suspect
            affect effect effort afford offer
            advice advise device devise
            loose lose loss lost
            quiet quite quit
            their there they're
            your you're
            its it's
            weather whether
            board bored
            break brake
            write right
            hear here
            piece peace
            choose chose chosen
            speak spoke spoken
            take took taken
            give gave given
            know knew known
            grow grew grown
            throw threw thrown
            begin began begun
            draw drew drawn
            fly flew flown
            forget forgot forgotten
            get got gotten
            hide hid hidden
            lead led led
            pay paid paid
            say said said
            see saw seen
            sell sold sold
            send sent sent
            sing sang sung
            sit sat sat
            sleep slept slept
            spend spent spent
            stand stood stood
            teach taught taught
            tell told told
            think thought thought
            understand understood understood
            wear wore worn
            win won won
            """.trimIndent().split(Regex("\\s+"))
        )
    }.filter { it.isNotBlank() }.map { it.lowercase() }.toSet()

    // ══════════════════════════════════════════════════════════════════════
    //  词典
    // ══════════════════════════════════════════════════════════════════════

    /** 可增删的英文词典（内置词 + 集合词 + 用户词）。 */
    class Dictionary(words: Collection<String> = BUILTIN_WORDS) {

        private val set = HashSet<String>(BUILTIN_WORDS)
        /** 用户显式加入的词（保存时不写内置/集合词） */
        private val userWords = LinkedHashSet<String>()

        init {
            words.forEach { addInternal(it) }
        }

        val size: Int get() = set.size

        fun contains(word: String): Boolean {
            val w = normalize(word)
            if (w.isEmpty()) return false
            if (set.contains(w)) return true
            // 所有格 / 复数 / 缩写残留
            if (w.endsWith("'s") && set.contains(w.dropLast(2))) return true
            if (w.endsWith("s") && w.length > 3 && set.contains(w.dropLast(1))) return true
            return false
        }

        /** 加词；返回 true = 新词。 */
        fun add(word: String): Boolean {
            val w = normalize(word)
            if (w.isEmpty() || w.length < 1 || !w.all { it.isLetter() || it == '\'' || it == '-' }) {
                return false
            }
            val added = set.add(w)
            if (added && !BUILTIN_WORDS.contains(w)) userWords.add(w)
            return added
        }

        fun addAll(words: Collection<String>) {
            words.forEach { add(it) }
        }

        private fun addInternal(word: String) {
            val w = normalize(word)
            if (w.isNotEmpty()) set.add(w)
        }

        /** 用户词（保存用户词典时只写这些）。 */
        fun userDictionary(): List<String> = userWords.sorted()

        /** 词典里与 [word] 编辑距离最近的若干词（只在该词典内检索）。 */
        fun suggestions(word: String, max: Int = 5): List<String> {
            val w = normalize(word)
            if (w.isEmpty()) return emptyList()
            val scored = ArrayList<Pair<String, Int>>()
            for (c in set) {
                if (abs(c.length - w.length) > 2) continue
                if (c.first() != w.first() && abs(c.length - w.length) > 1) continue
                val d = distance(w, c, 2)
                if (d in 1..2) scored += c to d
            }
            return scored.sortedWith(compareBy<Pair<String, Int>> { it.second }.thenBy { it.first })
                .take(max)
                .map { it.first }
        }

        /** 扫描一段 HTML / 纯文本，返回疑似错词。 */
        fun analyze(html: String, minLength: Int = 3): Report {
            val tokens = tokenizeVisible(html)
            val suspects = ArrayList<Suspect>()
            var scanned = 0
            for (t in tokens) {
                if (t.word.length < minLength) continue
                if (t.word.any { it.isDigit() }) continue
                val raw = t.word
                // 全大写缩写（SMP / HTML / URL）不查
                if (raw.length <= 6 && raw.all { !it.isLetter() || it.isUpperCase() }) continue
                scanned++
                if (contains(raw)) continue
                suspects += Suspect(raw, t.start, t.end, suggestions(raw))
            }
            return Report(scanned, suspects, set.size)
        }

        /** 保存用户词典（一行一个词；UTF-8）。 */
        fun saveUserDictionary(file: File) {
            file.parentFile?.mkdirs()
            file.writeText(userWords.sorted().joinToString("\n") + if (userWords.isEmpty()) "" else "\n",
                Charsets.UTF_8)
        }

        companion object {
            /** 从用户词典文件建实例（不存在的文件忽略）。 */
            fun loadUserDictionary(file: File, base: Collection<String> = BUILTIN_WORDS): Dictionary {
                val d = Dictionary(base)
                if (file.isFile) {
                    runCatching {
                        file.readLines(Charsets.UTF_8).forEach { line ->
                            val w = line.trim()
                            if (w.isNotEmpty() && !w.startsWith("#")) d.add(w)
                        }
                    }
                }
                return d
            }

            /** 内置词 + 某个集合的全部英文词。 */
            fun fromCollection(reader: CollectionReader?, extra: Collection<String> = emptyList()): Dictionary {
                val words = LinkedHashSet<String>(BUILTIN_WORDS)
                words.addAll(extra)
                if (reader != null) {
                    for (slot in runCatching { reader.allSlots() }.getOrDefault(emptyList())) {
                        words.addAll(collectionWords(reader.title(slot)))
                        words.addAll(collectionWords(reader.body(slot)))
                    }
                }
                return Dictionary(words)
            }
        }
    }

    // ══════════════════════════════════════════════════════════════════════
    //  纯函数：分词 / 替换 / 距离
    // ══════════════════════════════════════════════════════════════════════

    /**
     * 把 HTML 里的**可见英文词**切出来，返回它们在原字符串里的区间。
     *
     * 跳过：`<...>` 标签、`&...;` 实体、URL（`http://` 起头的连续非空白）。
     * 允许词内 `'` 与 `-`（`don't` / `well-known`），但要求紧邻字母。
     */
    fun tokenizeVisible(html: String): List<Token> {
        val out = ArrayList<Token>()
        var i = 0
        val n = html.length
        while (i < n) {
            val c = html[i]
            when {
                c == '<' -> {
                    val end = html.indexOf('>', i + 1)
                    i = if (end < 0) n else end + 1
                }
                c == '&' -> {
                    val semi = html.indexOf(';', i + 1)
                    i = if (semi in (i + 2)..(i + 12)) semi + 1 else i + 1
                }
                urlPrefixLength(html, i) > 0 -> {
                    var j = i
                    while (j < n && !html[j].isWhitespace() && html[j] != '<' && html[j] != '>') j++
                    i = j
                }
                isLetter(c) -> {
                    val start = i
                    var j = i
                    while (j < n) {
                        val ch = html[j]
                        if (isLetter(ch)) {
                            j++
                        } else if ((ch == '\'' || ch == '-' || ch == '\u2019') &&
                            j + 1 < n && isLetter(html[j + 1])
                        ) {
                            j += 2
                        } else {
                            break
                        }
                    }
                    val word = html.substring(start, j)
                    // 去掉尾部的撇号/连字符（"dog's" 保留，'s 由 contains 处理）
                    if (word.isNotEmpty()) out += Token(word, start, j)
                    i = j
                }
                else -> i++
            }
        }
        return out
    }

    /** 从一段文本里提取所有英文词（小写），给集合建索引用。 */
    fun collectionWords(text: String): List<String> =
        tokenizeVisible(text)
            .map { normalize(it.word) }
            .filter { it.length >= 3 && it.all { c -> c.isLetter() || c == '\'' || c == '-' } }

    /**
     * 按区间替换（从后往前替换，偏移互不影响）。
     *
     * @param replacements (start, end, 新词)；区间必须来自 [tokenizeVisible]
     * @return 新文本
     */
    fun applyReplacements(
        html: String,
        replacements: List<Triple<Int, Int, String>>
    ): String {
        if (replacements.isEmpty()) return html
        val sb = StringBuilder(html)
        for ((start, end, word) in replacements.sortedByDescending { it.first }) {
            if (start < 0 || end > sb.length || start >= end) continue
            sb.replace(start, end, word)
        }
        return sb.toString()
    }

    /** 规范化：小写、去首尾空白、统一弯引号。 */
    fun normalize(word: String): String =
        word.trim().lowercase().replace('\u2019', '\'')

    /** 给 UI 预览用：去掉 HTML 标签/实体、压空白、截断。 */
    fun replaceHtmlPreview(html: String, maxChars: Int = 400): String {
        val stripped = html
            .replace(Regex("<[^>]*>"), " ")
            .replace(Regex("&[a-zA-Z#0-9]+;"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
        return if (stripped.length <= maxChars) stripped else stripped.take(maxChars) + "…"
    }

    /**
     * 带早停的 Damerau-Levenshtein 距离（最优字符串对齐：允许相邻字符交换）。
     *
     * 加交换是有意的：`teh`→`the`、`recieve`→`receive` 这类调换是最常见的
     * 手误，普通 Levenshtein 会给 2 分，把它们排到别的词后面。
     * 超过 [cap] 直接返回 cap + 1。
     */
    fun distance(a: String, b: String, cap: Int = 2): Int {
        if (a == b) return 0
        if (abs(a.length - b.length) > cap) return cap + 1
        var prev2 = IntArray(b.length + 1)
        var prev = IntArray(b.length + 1) { it }
        var cur = IntArray(b.length + 1)
        for (i in 1..a.length) {
            cur[0] = i
            var rowMin = cur[0]
            for (j in 1..b.length) {
                val cost = if (a[i - 1] == b[j - 1]) 0 else 1
                var v = min(
                    min(cur[j - 1] + 1, prev[j] + 1),
                    prev[j - 1] + cost
                )
                if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
                    v = min(v, prev2[j - 2] + 1)
                }
                cur[j] = v
                if (v < rowMin) rowMin = v
            }
            if (rowMin > cap) return cap + 1
            val tmp = prev2
            prev2 = prev
            prev = cur
            cur = tmp
        }
        return prev[b.length].coerceAtMost(cap + 1)
    }

    /** 只认 ASCII 拉丁字母：中文/日文等非英文文本不参与拼写检查。 */
    private fun isLetter(c: Char): Boolean = c in 'a'..'z' || c in 'A'..'Z'

    /** 该位置是不是 URL 开头（返回前缀长度，0 = 不是）。 */
    private fun urlPrefixLength(s: String, i: Int): Int {
        for (p in listOf("http://", "https://", "ftp://", "www.")) {
            if (s.startsWith(p, i, ignoreCase = true)) return p.length
        }
        return 0
    }
}
