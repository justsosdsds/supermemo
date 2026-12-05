package com.supermemo.ui

import java.util.prefs.Preferences

/**
 * 阅读界面的本地小偏好（落 HKCU Registry，不写 collection.ini）。
 *
 * 为什么不放 `settings.properties`：那里是「应用设置」（主题、字体、备份策略…），
 * 需要用户显式保存；而页面缩放这种「顺手调一下」的值应该**即时生效即时落盘**，
 * 下次打开还是你上次看的样子。
 */
internal object UiPrefs {

    private fun prefs(): Preferences =
        runCatching { Preferences.userRoot().node("com/supermemo/kotlin/ui") }
            .getOrElse { Preferences.userRoot() }

    // ── 阅读页面缩放 ──────────────────────────────────────────

    private const val KEY_PAGE_ZOOM = "reader.pageZoom"

    fun loadPageZoom(): Double {
        val raw = runCatching { prefs().getDouble(KEY_PAGE_ZOOM, 1.0) }.getOrDefault(1.0)
        // 夹到合法区间，防止注册表被手改成 0 或 100 导致页面看不见
        return if (raw.isFinite()) raw.coerceIn(0.25, 5.0) else 1.0
    }

    fun savePageZoom(f: Double) {
        runCatching { prefs().putDouble(KEY_PAGE_ZOOM, f.coerceIn(0.25, 5.0)) }
        runCatching { prefs().flush() }
    }
}
