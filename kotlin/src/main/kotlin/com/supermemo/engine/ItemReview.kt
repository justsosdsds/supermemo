package com.supermemo.engine

import com.supermemo.core.ElementType
import com.supermemo.core.ElementView
import com.supermemo.core.Grade
import com.supermemo.core.LearnResult
import com.supermemo.core.LearningEngine
import com.supermemo.core.SessionCard

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  ItemReview —— 一张学习卡的 Q/A 翻面状态机
 *  从 uLearnForm.pas 的 ReadFacesOf / ShowAnswer / GradeSM 转译
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * ── 原版语义（uLearnForm.pas） ──────────────────────────────────────────
 *  · `ReaderCurrent` 渲问题面，`SetAnswerVisible(False)`；点 Show Answer（Enter）
 *    才把答案面显示出来（`ShowAnswer`）。
 *  · 答案面显示前，评分按钮在 `uLearnForm` 里是隐藏的（`SetGradeEnabled`），
 *    所以「没翻面不能评分」是 UI + 命令两层都成立的；本类把它做成状态机强制。
 *  · Topic 在 Learn 里只有 `Next repetition`，没有五档评分 —— `smcommands` 也
 *    拒绝给 Topic 评分（`slot N is not an Item (type=0); use nextRepetition`）。
 *
 * ── 问题面 / 答案面从哪来（本移植的口径） ───────────────────────────────
 *  原版 Item 的 Q/A 是两个 HTML 组件（displayAt = 255 / 223）。本移植的正文只有
 *  **一条**（`Clozer` 单元头说明过：契约没有第二个正文入口），所以：
 *    · Cloze Item（正文里有 `<SPAN class=clozed>词</SPAN>`）：
 *        问题面 = [Clozer.questionViewOf]（删掉 `.clozed`，只留 `[...]`）
 *        答案面 = [Clozer.answerViewOf]（删掉 `.cloze` 占位，露出真实词）
 *      而 [SessionCard.answer] 按原版 P11 只给**那个词**（完整正文进答案区 = 泄题；
 *      EXTEST 的 slot4/slot8 答案组件指向的就是成员 8 = "second"）。
 *      整段上下文答案仍在 [answerHtml]，UI 需要时可以显示。
 *    · 普通 Item：没有独立答案组件 → `hasSeparateAnswer = false`，答案面就是同一段
 *      正文（与原版「答案组件为空 → answer = question」的兜底一致）。
 *    · Topic：没有「翻面」概念，`reveal()` 返回 false，`grade()` 直接拒绝。
 *
 * @param questionHtml 问题面 HTML（Cloze 已隐藏答案词）
 * @param answerHtml   答案面 HTML（Cloze 是露词后的整段正文；普通 Item 与问题面相同）
 * @param clozeWord    Cloze 被挖掉的那个词；非 Cloze 为 null
 */
class ItemReview private constructor(
    val slot: Int,
    val type: Int,
    val title: String,
    val kind: Kind,
    val questionHtml: String,
    val answerHtml: String,
    val clozeWord: String?
) {

    /** 卡的种类。Topic 也走同一张卡模型，只是没有翻面/评分。 */
    enum class Kind { TOPIC, PLAIN_ITEM, CLOZE_ITEM }

    /** 翻面状态。与界面「问题 → 答案 → 已评分」三态一一对应。 */
    enum class Phase { QUESTION, ANSWER, GRADED }

    var phase: Phase = Phase.QUESTION
        private set

    /** 最近一次成功评分的引擎结果（UI 显示「间隔 1 → 4 天」用） */
    var lastResult: LearnResult? = null
        private set

    val isTopic: Boolean get() = kind == Kind.TOPIC
    val isCloze: Boolean get() = kind == Kind.CLOZE_ITEM

    /** 只有 Cloze 有独立答案区；普通 Item 翻面显示同一段正文 */
    val hasSeparateAnswer: Boolean get() = kind == Kind.CLOZE_ITEM

    val revealed: Boolean get() = phase != Phase.QUESTION
    val graded: Boolean get() = phase == Phase.GRADED

    /**
     * 翻面。Topic 没有答案面（返回 false）；重复翻面 / 已评分也返回 false。
     */
    fun reveal(): Boolean {
        if (isTopic) return false
        if (phase != Phase.QUESTION) return false
        phase = Phase.ANSWER
        return true
    }

    /**
     * 评分。强制「先翻面」；Topic 直接拒绝（原版给 Topic 打分会报错）。
     * 评分失败时状态不变，可以重试（例如引擎报集合未加载）。
     */
    fun grade(engine: LearningEngine, grade: Int): LearnResult {
        if (isTopic) {
            return LearnResult(
                false, slot,
                "Topic 没有五档评分入口；请用 nextRepetition / doneTopic"
            )
        }
        if (grade < Grade.BAD || grade > Grade.BRIGHT) {
            return LearnResult(false, slot, "评分 $grade 越界：只有 1..5 五档")
        }
        if (!revealed) {
            return LearnResult(false, slot, "请先显示答案（revealAnswer）再评分")
        }
        if (graded) {
            return LearnResult(false, slot, "这张卡已经评过分")
        }
        val result = engine.gradeItem(slot, grade)
        if (result.ok) {
            phase = Phase.GRADED
            lastResult = result
        }
        return result
    }

    /** 回到问题面（会话重新开始 / 测试用） */
    fun reset() {
        phase = Phase.QUESTION
        lastResult = null
    }

    /**
     * [SessionCard.answer] 的内容：
     *  · Topic：空串（没有答案面）
     *  · Cloze：只有那个词（P11）
     *  · 普通 Item：与问题面同一段正文
     */
    fun answerFace(): String = when (kind) {
        Kind.TOPIC -> ""
        Kind.CLOZE_ITEM -> clozeWord ?: ""
        Kind.PLAIN_ITEM -> answerHtml
    }

    /** 转成契约里的只读卡 */
    fun card(): SessionCard = SessionCard(
        slot = slot,
        type = type,
        title = title,
        question = questionHtml,
        answer = answerFace(),
        hasSeparateAnswer = hasSeparateAnswer
    )

    override fun toString(): String =
        "ItemReview(slot=$slot, kind=$kind, phase=$phase, title=$title)"

    companion object {
        /**
         * 从元素快照 + 正文构造一张卡。纯函数，不碰磁盘、不写任何状态。
         *
         * Cloze 判定用 `Clozer.clozeWordOf(body)`（只认 `class=clozed` 标记）；
         * 只有 `class=cloze` 而没有 `clozed` 的老正文按普通 Item 处理 —— 这样
         * `questionViewOf` 不会把内容删掉，也不会凭空造出答案。
         */
        fun of(view: ElementView, body: String): ItemReview {
            if (view.type == ElementType.TOPIC) {
                return ItemReview(
                    slot = view.slot,
                    type = view.type,
                    title = view.title,
                    kind = Kind.TOPIC,
                    questionHtml = body,
                    answerHtml = "",
                    clozeWord = null
                )
            }
            val word = Clozer.clozeWordOf(body)
            return if (word != null) {
                ItemReview(
                    slot = view.slot,
                    type = view.type,
                    title = view.title,
                    kind = Kind.CLOZE_ITEM,
                    questionHtml = Clozer.questionViewOf(body),
                    answerHtml = Clozer.answerViewOf(body),
                    clozeWord = word
                )
            } else {
                ItemReview(
                    slot = view.slot,
                    type = view.type,
                    title = view.title,
                    kind = Kind.PLAIN_ITEM,
                    questionHtml = body,
                    answerHtml = body,
                    clozeWord = null
                )
            }
        }
    }
}
