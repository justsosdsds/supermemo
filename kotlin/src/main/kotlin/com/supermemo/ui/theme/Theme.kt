package com.supermemo.ui.theme

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material.MaterialTheme
import androidx.compose.material.Shapes
import androidx.compose.material.Typography
import androidx.compose.material.darkColors
import androidx.compose.material.lightColors
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.platform.Font as PlatformFont
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.supermemo.core.ThemeMode
import java.io.File
import java.util.concurrent.TimeUnit

// ═══════════════════════════════════════════════════════════════
//  设计系统 —— 现代 SuperMemo 桌面界面
//
//  颜色：主色蓝 #1976D2 / 成功绿 / 警告黄 / 危险红
//  字体：思源黑体 · 微软雅黑（界面），Consolas（等宽）
//  间距：4 / 8 / 12 / 16 / 24
//  圆角：4 / 8 / 12
//
//  所有数值都是 dp / sp，不写死像素 —— 高 DPI 下由 Compose 统一缩放。
// ═══════════════════════════════════════════════════════════════

/** 间距刻度（4 的倍数） */
object Sp {
    val xs = 4.dp
    val s = 8.dp
    val m = 12.dp
    val l = 16.dp
    val xl = 24.dp
    val xxl = 32.dp

    val cardPadding = PaddingValues(horizontal = m, vertical = s)
    val pagePadding = PaddingValues(l)
}

/** 圆角刻度 */
object Rad {
    val s = 4.dp
    val m = 8.dp
    val l = 12.dp
    val pill = 999.dp
}

/** 品牌色（不随主题变化的部分） */
object Brand {
    val Blue = Color(0xFF1976D2)
    val BlueDark = Color(0xFF0D47A1)
    val BlueLight = Color(0xFF64B5F6)
    val Green = Color(0xFF2E7D32)
    val Yellow = Color(0xFFF9A825)
    val Red = Color(0xFFC62828)
    val Teal = Color(0xFF00897B)
    val Purple = Color(0xFF6A1B9A)
    val Orange = Color(0xFFEF6C00)
}

/**
 * 语义色板。UI 一律通过 [AppTheme.colors] 取色，
 * 这样深浅两套都能完整覆盖 Material 没有的语义（卡片底色/边框/类型色/悬停）。
 */
data class AppColors(
    val primary: Color,
    val primaryVariant: Color,
    val background: Color,
    val surface: Color,
    val surfaceAlt: Color,
    val border: Color,
    val textPrimary: Color,
    val textSecondary: Color,
    val textDisabled: Color,
    val success: Color,
    val warning: Color,
    val danger: Color,
    val successBg: Color,
    val warningBg: Color,
    val dangerBg: Color,
    val primaryBg: Color,
    val hover: Color,
    val selected: Color,
    val topic: Color,
    val item: Color,
    val task: Color,
    val concept: Color,
    val statusBarBg: Color,
    val statusBarText: Color,
    val isDark: Boolean
)

val LightColors = AppColors(
    primary = Brand.Blue,
    primaryVariant = Brand.BlueDark,
    background = Color(0xFFF4F6F9),
    surface = Color(0xFFFFFFFF),
    surfaceAlt = Color(0xFFEDF1F6),
    border = Color(0xFFDCE2EA),
    textPrimary = Color(0xFF1D2733),
    textSecondary = Color(0xFF5B6975),
    textDisabled = Color(0xFF9AA6B2),
    success = Brand.Green,
    warning = Color(0xFFB26A00),
    danger = Brand.Red,
    successBg = Color(0xFFE8F5E9),
    warningBg = Color(0xFFFFF8E1),
    dangerBg = Color(0xFFFFEBEE),
    primaryBg = Color(0xFFE3F2FD),
    hover = Color(0xFFEAF2FB),
    selected = Color(0xFFCFE4FA),
    topic = Color(0xFF1565C0),
    item = Brand.Purple,
    task = Brand.Orange,
    concept = Color(0xFF00838F),
    statusBarBg = Color(0xFF24303C),
    statusBarText = Color(0xFFD7E2EC),
    isDark = false
)

val DarkColors = AppColors(
    primary = Brand.BlueLight,
    primaryVariant = Brand.Blue,
    background = Color(0xFF10151B),
    surface = Color(0xFF181E26),
    surfaceAlt = Color(0xFF212A34),
    border = Color(0xFF2C3743),
    textPrimary = Color(0xFFE7EEF5),
    textSecondary = Color(0xFF9EAEBD),
    textDisabled = Color(0xFF61707E),
    success = Color(0xFF66BB6A),
    warning = Color(0xFFFFCA28),
    danger = Color(0xFFEF5350),
    successBg = Color(0xFF1B3122),
    warningBg = Color(0xFF382F14),
    dangerBg = Color(0xFF3A1E20),
    primaryBg = Color(0xFF14304A),
    hover = Color(0xFF223040),
    selected = Color(0xFF1D4B75),
    topic = Color(0xFF64B5F6),
    item = Color(0xFFCE93D8),
    task = Color(0xFFFFB74D),
    concept = Color(0xFF4DD0E1),
    statusBarBg = Color(0xFF0B0F13),
    statusBarText = Color(0xFFB9C7D4),
    isDark = true
)

val LocalAppColors = staticCompositionLocalOf { LightColors }

/** 主题访问入口：AppTheme.colors / AppTheme.isDark */
object AppTheme {
    val colors: AppColors
        @Composable get() = LocalAppColors.current

    val isDark: Boolean
        @Composable get() = LocalAppColors.current.isDark
}

// ══════════════════════════════════════════════════════════════
//  字体
// ══════════════════════════════════════════════════════════════

/**
 * 字体加载。只用系统里真实存在的字体文件，加载失败一律回退 SansSerif ——
 * 绝不让「字体缺失」变成崩溃或空白块。
 *
 * 校验用 JDK 的 Font.createFont（能解析才交给 Compose），
 * TTC 集合、损坏字体都会被安全跳过。
 */
object UiFonts {
    const val SYSTEM = "系统默认"
    const val SOURCE_HAN = "思源黑体"
    const val YAHEI = "微软雅黑"
    const val HEI = "黑体"
    const val SONG = "宋体"

    val choices = listOf(SYSTEM, SOURCE_HAN, YAHEI, HEI, SONG)

    private val windowsFonts = File("C:\\Windows\\Fonts")
    private val cache = mutableMapOf<String, FontFamily>()

    private fun candidates(name: String): List<File> = when (name) {
        SOURCE_HAN -> listOf(
            File(windowsFonts, "SourceHanSansSC-Regular.otf"),
            File(windowsFonts, "SourceHanSansCN-Regular.otf"),
            File(windowsFonts, "NotoSansSC-VF.ttf"),
            File(windowsFonts, "NotoSansSC-Regular.otf"),
            File(windowsFonts, "msyh.ttc")
        )

        YAHEI -> listOf(
            File(windowsFonts, "msyh.ttc"),
            File(windowsFonts, "msyh.ttf"),
            File(windowsFonts, "simhei.ttf")
        )

        HEI -> listOf(
            File(windowsFonts, "simhei.ttf"),
            File(windowsFonts, "msyh.ttc"),
            File(windowsFonts, "Deng.ttf")
        )

        SONG -> listOf(
            File(windowsFonts, "simsun.ttc"),
            File(windowsFonts, "simsunb.ttf"),
            File(windowsFonts, "msyh.ttc")
        )

        else -> emptyList()
    }

    /** 界面字体 */
    fun uiFamily(name: String): FontFamily {
        if (name == SYSTEM) return FontFamily.SansSerif
        return cache.getOrPut(name) { load(name, candidates(name)) }
    }

    /** 等宽字体：Consolas，缺失则用平台等宽 */
    fun monoFamily(): FontFamily = cache.getOrPut(MONO_KEY) {
        load(MONO_KEY, listOf(File(windowsFonts, "consola.ttf"), File(windowsFonts, "Consolas.ttf")))
    }

    private const val MONO_KEY = "__mono__"

    private fun load(name: String, files: List<File>): FontFamily {
        for (f in files) {
            if (!f.isFile) continue
            try {
                val bytes = f.readBytes()
                // AWT 预校验：不支持的格式（如损坏的 TTC）直接跳过
                java.awt.Font.createFont(java.awt.Font.TRUETYPE_FONT, f)
                return FontFamily(PlatformFont("sm-$name-${f.name}", bytes))
            } catch (t: Throwable) {
                // 换下一个候选
            }
        }
        return FontFamily.SansSerif
    }

    /** 该字体选项在本机是否可用（设置对话框灰显用） */
    fun available(name: String): Boolean {
        if (name == SYSTEM) return true
        return candidates(name).any { f ->
            f.isFile && runCatching { java.awt.Font.createFont(java.awt.Font.TRUETYPE_FONT, f) }.isSuccess
        }
    }
}

@Composable
fun uiFontFamily(name: String): FontFamily =
    androidx.compose.runtime.remember(name) { UiFonts.uiFamily(name) }

// ══════════════════════════════════════════════════════════════
//  字号 / 排版
// ══════════════════════════════════════════════════════════════

@Composable
fun appTypography(scale: Float, family: FontFamily, mono: FontFamily): Typography {
    fun t(size: Float, weight: FontWeight = FontWeight.Normal, height: Float = 1.45f, monoFont: Boolean = false) =
        TextStyle(
            fontFamily = if (monoFont) mono else family,
            fontSize = (size * scale).sp,
            lineHeight = (size * height * scale).sp,
            fontWeight = weight
        )

    return Typography(
        defaultFontFamily = family,
        h1 = t(26f, FontWeight.Bold, 1.3f),
        h2 = t(21f, FontWeight.Bold, 1.3f),
        h3 = t(18f, FontWeight.SemiBold, 1.35f),
        h4 = t(16f, FontWeight.SemiBold, 1.35f),
        h5 = t(14f, FontWeight.SemiBold, 1.4f),
        h6 = t(13f, FontWeight.SemiBold, 1.4f),
        subtitle1 = t(14f, FontWeight.Medium),
        subtitle2 = t(13f, FontWeight.Medium),
        body1 = t(14f),
        body2 = t(13f),
        button = t(13f, FontWeight.Medium, 1.2f),
        caption = t(11.5f, FontWeight.Normal, 1.35f),
        overline = t(10.5f, FontWeight.Medium, 1.3f)
    )
}

@Composable
fun appShapes(): Shapes = Shapes(
    small = androidx.compose.foundation.shape.RoundedCornerShape(Rad.s),
    medium = androidx.compose.foundation.shape.RoundedCornerShape(Rad.m),
    large = androidx.compose.foundation.shape.RoundedCornerShape(Rad.l)
)

/** 阅读区正文样式（字号独立一档，设置里可调） */
@Composable
fun readingTextStyle(scale: Float, family: FontFamily): TextStyle {
    val size = (15.5f * scale).sp
    return TextStyle(
        fontFamily = family,
        fontSize = size,
        lineHeight = (size.value * 1.75f).sp,
        color = AppTheme.colors.textPrimary
    )
}

// ══════════════════════════════════════════════════════════════
//  主题根
// ══════════════════════════════════════════════════════════════

@Composable
fun AppTheme(
    mode: ThemeMode,
    uiFont: String,
    fontScale: Float,
    content: @Composable () -> Unit
) {
    val dark = when (mode) {
        ThemeMode.DARK -> true
        ThemeMode.LIGHT -> false
        ThemeMode.SYSTEM -> SystemTheme.isDark()
    }
    val colors = if (dark) DarkColors else LightColors
    val family = uiFontFamily(uiFont)
    val mono = androidx.compose.runtime.remember { UiFonts.monoFamily() }

    CompositionLocalProvider(LocalAppColors provides colors) {
        MaterialTheme(
            colors = if (dark) {
                darkColors(
                    primary = colors.primary,
                    primaryVariant = colors.primaryVariant,
                    secondary = Brand.Teal,
                    background = colors.background,
                    surface = colors.surface,
                    error = colors.danger,
                    onPrimary = Color(0xFF06121F),
                    onSecondary = Color.White,
                    onBackground = colors.textPrimary,
                    onSurface = colors.textPrimary,
                    onError = Color.White
                )
            } else {
                lightColors(
                    primary = colors.primary,
                    primaryVariant = colors.primaryVariant,
                    secondary = Brand.Teal,
                    background = colors.background,
                    surface = colors.surface,
                    error = colors.danger,
                    onPrimary = Color.White,
                    onSecondary = Color.White,
                    onBackground = colors.textPrimary,
                    onSurface = colors.textPrimary,
                    onError = Color.White
                )
            },
            typography = appTypography(fontScale, family, mono),
            shapes = appShapes(),
            content = content
        )
    }
}

// ══════════════════════════════════════════════════════════════
//  系统深浅色探测（Windows 注册表）
// ══════════════════════════════════════════════════════════════

object SystemTheme {
    @Volatile
    private var cached: Boolean? = null
    @Volatile
    private var cachedAt: Long = 0L

    /** true = 系统当前是深色 */
    fun isDark(): Boolean {
        val now = System.nanoTime()
        val c = cached
        if (c != null && TimeUnit.NANOSECONDS.toSeconds(now - cachedAt) < 5) return c
        val v = detect()
        cached = v
        cachedAt = now
        return v
    }

    private fun detect(): Boolean = runCatching {
        if (!System.getProperty("os.name", "").lowercase().contains("windows")) return false
        val p = ProcessBuilder(
            "reg", "query",
            "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
            "/v", "AppsUseLightTheme"
        ).redirectErrorStream(true).start()
        val out = p.inputStream.bufferedReader().use { it.readText() }
        p.waitFor(2, TimeUnit.SECONDS)
        // AppsUseLightTheme = 0x0 → 深色；0x1 → 浅色
        val m = Regex("AppsUseLightTheme\\s+REG_DWORD\\s+0x([0-9a-fA-F]+)").find(out)
        m != null && m.groupValues[1].toInt(16) == 0
    }.getOrDefault(false)
}
