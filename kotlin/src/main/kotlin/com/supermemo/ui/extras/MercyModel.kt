package com.supermemo.ui.extras

import com.supermemo.data.FileWrite
import com.supermemo.data.TwoPhaseCommit
import com.supermemo.engine.CollectionIniFormat
import com.supermemo.engine.MercyService
import java.io.File

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  Mercy 的两个窗体的**纯逻辑**（不依赖 Compose，可单测）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * · [MercyWeights]      —— uMercyOptions：五个排序权重 + 四种排序模式。
 *   百分比口径逐字照 Pascal：`weight / Σweight × 100`（`UpdatePercents`），
 *   Σweight ≤ 0 时显示 0%（`Pct` 里 `total <= 0` 的分支）。
 *   四个模式标签取自 `sm19src/lib/uMercyOptions.lfm` 的 `ModeCheckBox.Items.Strings`
 *   （不是猜的）。
 *
 * · [MercyWeightsCodec] —— 落盘位置照 uMercyOptions.pas：
 *   有集合 → `<root>\collection.ini` 的 `[Mercy]`
 *   （Priority/Lateness/Investment/Easiness/Recency/Mode 六个整数键）；
 *   没有集合 → 本应用设置文件（`extras.properties` 的 `mercy.*` 键）。
 *
 * · [MercyFormPrefs]    —— uMercyForm 的三个输入框 + 复选框默认值，存本应用设置。
 *
 * · [MercyChart]        —— 预览柱状图的纯几何（把每条的 before/after 值
 *   换算成 0..height 的像素高度）；Composable 只负责画。
 */
data class MercyWeights(
    val priority: Int = 5,
    val lateness: Int = 5,
    val investment: Int = 5,
    val easiness: Int = 5,
    val recency: Int = 5,
    /** 0..3，见 [MODES] */
    val mode: Int = 0
) {
    fun normalized(): MercyWeights = copy(
        priority = priority.coerceIn(0, 10),
        lateness = lateness.coerceIn(0, 10),
        investment = investment.coerceIn(0, 10),
        easiness = easiness.coerceIn(0, 10),
        recency = recency.coerceIn(0, 10),
        mode = mode.coerceIn(0, MODES.lastIndex)
    )

    val weights: List<Int> get() = listOf(priority, lateness, investment, easiness, recency)

    val total: Int get() = weights.sum()

    /** 五个百分比；总权重 ≤ 0 时全 0（与 Pascal 的 `Pct` 一致）。 */
    fun percents(): List<Double> {
        val t = total
        return if (t <= 0) List(5) { 0.0 } else weights.map { it * 100.0 / t }
    }

    fun percentText(index: Int): String {
        val p = percents()
        if (index !in p.indices) return "0%"
        val v = p[index]
        // Pascal 用 FormatFloat('0.0') —— 一位小数
        return String.format(java.util.Locale.ROOT, "%.1f%%", v)
    }

    fun reset(): MercyWeights = MercyWeights(mode = 0)

    fun modeLabel(): String = MODES.getOrElse(mode) { MODES[0] }

    companion object {
        val CRITERIA = listOf("Priority", "Lateness", "Investment", "Easiness", "Recency")

        /** `uMercyOptions.lfm` 的 ModeCheckBox.Items.Strings（原文） */
        val MODES = listOf(
            "Use sorting criteria specified above",
            "Reverse sorting order",
            "Retain current repetition sequence",
            "Randomize"
        )

        fun defaults(): MercyWeights = MercyWeights()
    }
}

object MercyWeightsCodec {

    const val SECTION = "Mercy"
    const val INI_FILE = CollectionIniFormat.FILE

    /** 读 [Mercy] 段；文件/段/键缺失一律用默认值（与原版 `ReadInteger(..., 5)` 一致）。 */
    fun load(collectionRoot: File?, prefs: ExtrasPrefs): MercyWeights {
        val defaults = MercyWeights.defaults()
        val ini = collectionRoot?.let { File(it, INI_FILE) }
        if (ini != null && ini.isFile) {
            val data = runCatching { ini.readBytes() }.getOrNull()
            if (data != null && data.isNotEmpty()) {
                return MercyWeights(
                    priority = CollectionIniFormat.readInt(data, SECTION, "Priority", defaults.priority),
                    lateness = CollectionIniFormat.readInt(data, SECTION, "Lateness", defaults.lateness),
                    investment = CollectionIniFormat.readInt(data, SECTION, "Investment", defaults.investment),
                    easiness = CollectionIniFormat.readInt(data, SECTION, "Easiness", defaults.easiness),
                    recency = CollectionIniFormat.readInt(data, SECTION, "Recency", defaults.recency),
                    mode = CollectionIniFormat.readInt(data, SECTION, "Mode", defaults.mode)
                ).normalized()
            }
        }
        // 没有集合：读本应用设置
        return MercyWeights(
            priority = prefs.getInt("mercy.priority", defaults.priority),
            lateness = prefs.getInt("mercy.lateness", defaults.lateness),
            investment = prefs.getInt("mercy.investment", defaults.investment),
            easiness = prefs.getInt("mercy.easiness", defaults.easiness),
            recency = prefs.getInt("mercy.recency", defaults.recency),
            mode = prefs.getInt("mercy.mode", defaults.mode)
        ).normalized()
    }

    /**
     * 写回：有集合写 `collection.ini [Mercy]`（两阶段提交，只改这 6 个键/追加段），
     * 同时把副本记到本应用设置（集合关了也能读回上次的值）。
     *
     * @return false = 集合 ini 写失败（此时本应用设置仍会尽力保存）
     */
    fun save(collectionRoot: File?, prefs: ExtrasPrefs, weights0: MercyWeights): Boolean {
        val w = weights0.normalized()
        rememberInPrefs(prefs, w)
        if (collectionRoot == null || !collectionRoot.isDirectory) return true
        val ini = File(collectionRoot, INI_FILE)
        var data = runCatching { if (ini.isFile) ini.readBytes() else ByteArray(0) }
            .getOrDefault(ByteArray(0))
        data = CollectionIniFormat.writeInt(data, SECTION, "Priority", w.priority)
        data = CollectionIniFormat.writeInt(data, SECTION, "Lateness", w.lateness)
        data = CollectionIniFormat.writeInt(data, SECTION, "Investment", w.investment)
        data = CollectionIniFormat.writeInt(data, SECTION, "Easiness", w.easiness)
        data = CollectionIniFormat.writeInt(data, SECTION, "Recency", w.recency)
        data = CollectionIniFormat.writeInt(data, SECTION, "Mode", w.mode)
        return runCatching {
            val result = TwoPhaseCommit.commit(listOf(FileWrite(ini, data)))
            result.ok
        }.getOrDefault(false)
    }

    private fun rememberInPrefs(prefs: ExtrasPrefs, w: MercyWeights) {
        runCatching {
            prefs.put("mercy.priority", w.priority)
            prefs.put("mercy.lateness", w.lateness)
            prefs.put("mercy.investment", w.investment)
            prefs.put("mercy.easiness", w.easiness)
            prefs.put("mercy.recency", w.recency)
            prefs.put("mercy.mode", w.mode)
            prefs.save()
        }
    }
}

/** uMercyForm 的输入默认值（原版存 sm19settings.ini 的 [Mercy] 段）。 */
object MercyFormPrefs {
    fun load(prefs: ExtrasPrefs): MercyService.Params = MercyService.Params(
        itemsPerDay = prefs.getInt("mercyForm.items", 20),
        reschedDays = prefs.getInt("mercyForm.resched", 7),
        gatherDays = prefs.getInt("mercyForm.gather", 14),
        considerFuture = prefs.getBool("mercyForm.future", false)
    ).normalized()

    fun save(prefs: ExtrasPrefs, p0: MercyService.Params) {
        val p = p0.normalized()
        runCatching {
            prefs.put("mercyForm.items", p.itemsPerDay)
            prefs.put("mercyForm.resched", p.reschedDays)
            prefs.put("mercyForm.gather", p.gatherDays)
            prefs.put("mercyForm.future", p.considerFuture)
            prefs.save()
        }
    }
}

/**
 * 预览柱状图的纯几何。
 *
 * 每一天画两根柱：改前（before）与改后（after），共用同一个纵轴上界。
 */
object MercyChart {

    data class Bar(val dayOffset: Int, val before: Float, val after: Float)

    /**
     * @param height 可用像素高度
     * @param maxValue 纵轴上界（<= 0 时用 1，避免除零）
     */
    fun bars(load: List<MercyService.DayLoad>, maxValue: Int, height: Float): List<Bar> {
        val max = if (maxValue <= 0) 1 else maxValue
        val h = height.coerceAtLeast(1f)
        return load.map { d ->
            Bar(
                dayOffset = d.dayOffset,
                before = (d.before.toFloat() / max).coerceIn(0f, 1f) * h,
                after = (d.after.toFloat() / max).coerceIn(0f, 1f) * h
            )
        }
    }

    /** 纵轴上界：before/after 的最大值（至少 1）。 */
    fun maxValue(load: List<MercyService.DayLoad>): Int =
        (load.maxOfOrNull { maxOf(it.before, it.after) } ?: 0).coerceAtLeast(1)
}
