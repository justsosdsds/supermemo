package com.supermemo.ui.extras

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  计划参数（uPlanParamDlg 10h）的纯逻辑
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版事实（`uPlanParamDlg.pas` 头部 + `uPlanDlg.pas`）：
 *   · Plan 参数在 `<SuperMemo>\bin\supermemo.ini` 的 `[Plan]` 段
 *     （实测键：Start/Length/ActLen/ActShift/Total/OptLen/OptStart/OptShift/
 *      Marg/Delay/%）；
 *   · 本复刻**不改写原版全局 ini**，参数落自己的 `sm19settings.ini` 的
 *     `[PlanParams]` 段（Length / Margin / Method 三项）；
 *   · 网格里的活动清单来自 `plans\<schedule>.txt` 的 `[Schedule]` 段
 *     （只展示，不写回）；Choice method 只有两项：`&Random` / `By &day`
 *     （`uPlanParamDlg.lfm` 的 RadioGroup1.Items.Strings）。
 *
 * 本工程把它们存到 `%APPDATA%\SuperMemoKotlin\extras.properties`
 * （`plan.length` / `plan.margin` / `plan.method`），并在报告里写明：
 * 这是本应用设置，不是 `supermemo.ini`。活动清单由调用方传
 * [com.supermemo.engine.PlanSchedule] 进来展示。
 */
enum class PlanChoiceMethod(val label: String) {
    RANDOM("Random"),
    BY_DAY("By day");

    companion object {
        fun of(text: String): PlanChoiceMethod =
            entries.firstOrNull { it.name.equals(text.trim(), ignoreCase = true) } ?: BY_DAY

        /** `uPlanParamDlg.lfm` 的 RadioGroup1 顺序：Random, By day。 */
        val ORDER = listOf(RANDOM, BY_DAY)
    }
}

data class PlanParams(
    /** 活动默认长度（分钟），原版 [Plan] Length，默认 60 */
    val lengthMin: Int = 60,
    /** 余量（百分比），原版 Marg，默认 5 */
    val marginPercent: Int = 5,
    val method: PlanChoiceMethod = PlanChoiceMethod.BY_DAY
) {
    fun normalized(): PlanParams = copy(
        lengthMin = lengthMin.coerceIn(1, 1440),
        marginPercent = marginPercent.coerceIn(0, 100)
    )

    /** 含余量的活动长度（向上取整到分钟）。 */
    fun effectiveLengthMin(): Int =
        Math.ceil(normalized().lengthMin * (1.0 + normalized().marginPercent / 100.0)).toInt()

    companion object {
        fun defaults(): PlanParams = PlanParams()
    }
}

class PlanParamsStore(val prefs: ExtrasPrefs) {

    fun load(): PlanParams = PlanParams(
        lengthMin = prefs.getInt("plan.length", 60),
        marginPercent = prefs.getInt("plan.margin", 5),
        method = PlanChoiceMethod.of(prefs.getString("plan.method", PlanChoiceMethod.BY_DAY.name))
    ).normalized()

    fun save(params0: PlanParams): Boolean {
        val p = params0.normalized()
        return runCatching {
            prefs.put("plan.length", p.lengthMin)
            prefs.put("plan.margin", p.marginPercent)
            prefs.put("plan.method", p.method.name)
            prefs.save()
            true
        }.getOrDefault(false)
    }

    /** 活动清单的一行（`ActivityN=<flags> <HH:MM> <文本>` 的展示形态）。 */
    data class ActivityRow(val index: Int, val start: String, val text: String)

    companion object {
        fun activityRows(scheduleName: String, activities: List<Pair<String, String>>): List<ActivityRow> =
            activities.mapIndexed { i, (start, text) -> ActivityRow(i + 1, start, text) }

        fun header(name: String): String = "Activity Options - $name"
    }
}
