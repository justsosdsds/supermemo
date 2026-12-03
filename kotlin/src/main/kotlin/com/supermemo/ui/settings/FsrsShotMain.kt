package com.supermemo.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.supermemo.core.FsrsCard
import com.supermemo.core.FsrsParams
import com.supermemo.core.SchedulerMode
import com.supermemo.core.ThemeMode
import com.supermemo.data.ByteIO
import com.supermemo.engine.FsrsMath6
import com.supermemo.engine.FsrsOptimizerImpl
import com.supermemo.engine.InMemoryFsrsParamsPort
import com.supermemo.engine.StoredFsrsParams
import com.supermemo.ui.FsrsTab
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.CardPanel
import com.supermemo.ui.theme.UiFonts
import org.jetbrains.skia.EncodedImageFormat
import java.io.File
import kotlin.math.pow
import kotlin.random.Random

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  U 模块截图入口（离屏渲染，不弹窗口）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 用法：
 * ```
 * java -cp <runtimeCp> com.supermemo.ui.settings.FsrsShotMainKt
 * ```
 * 产出：
 *   C:\sm19probe\shots_kotlin\u_fsrs_panel.png   设置 → FSRS 面板
 *   C:\sm19probe\shots_kotlin\u_fsrs_tab.png     右栏 FSRS tab（有状态）
 *   C:\sm19probe\shots_kotlin\u_fsrs_tab_empty.png  右栏 FSRS tab（新卡空态）
 *
 * 数据：在 `C:\sm19probe\kt_u_fsrs_shot\` 里生成一份**合成**的
 * `info/RepetitionHistory.dat`（39 字节/条，真实格式），只在这里读/写，
 * 绝不碰 `C:\supermemo\systems\`。参数用内存端口，截图过程不写 fsrs_params.dat。
 */
fun main() {
    System.setProperty("skiko.renderApi", "SOFTWARE")
    val outDir = File("C:\\sm19probe\\shots_kotlin")
    outDir.mkdirs()

    val root = prepareSyntheticRoot()
    println("U shot root = ${root.path}")
    val params = FsrsParams.DEFAULT.w.copyOf()
    params[2] = 3.2
    params[8] = 2.6
    params[20] = 0.22
    val port = InMemoryFsrsParamsPort(
        StoredFsrsParams(FsrsParams(params), "2026-12-03", 1240)
    )
    val optimizer = FsrsOptimizerImpl(root, port = port)
    println("U shot reviews = ${optimizer.countReviews()} stored=${optimizer.stored() != null}")

    // ── 1. 设置面板 ─────────────────────────────────────────────────
    // 截图时临时把模式切成 FSRS-6（只动 HKCU Preferences，截完恢复）
    val prevMode = FsrsUiPrefs.loadMode()
    val prevRetention = FsrsUiPrefs.loadRetention()
    FsrsUiPrefs.saveMode(SchedulerMode.FSRS)
    FsrsUiPrefs.saveRetention(0.90)
    val panel = try {
        renderOffscreen("u_fsrs_panel", 760, 680, outDir) {
            AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(AppTheme.colors.background)
                        .padding(16.dp)
                ) {
                    CardPanel(Modifier.fillMaxWidth()) {
                        FsrsPanel(
                            rootPath = root.path,
                            optimizer = optimizer,
                            engine = null,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                }
            }
        }
    } finally {
        FsrsUiPrefs.saveMode(prevMode)
        FsrsUiPrefs.saveRetention(prevRetention)
    }
    println("U shot panel -> ${panel.path}")

    // ── 2. 右栏 tab（有状态：S=12.3 D=5.8 reps=4 lapses=1）───────────
    // lastReviewDay=100，todayDay=122 → elapsed 22 天 → R≈0.84（黄条）
    val card = FsrsCard(
        slot = 42,
        stability = 12.3,
        difficulty = 5.8,
        reps = 4,
        lapses = 1,
        lastReviewDay = 100,
        lastGrade = 3
    )
    val todayTdt = 46000.0
    val nextTdt = todayTdt + 3.0
    val tab = renderOffscreen("u_fsrs_tab", 460, 760, outDir) {
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                FsrsTab(
                    card = card,
                    nextRepTdt = nextTdt,
                    todayTdt = todayTdt,
                    engine = null,
                    modifier = Modifier.width(460.dp),
                    todayDay = 122,
                    desiredRetention = 0.90
                )
            }
        }
    }
    println("U shot tab -> ${tab.path}")

    // ── 3. 右栏 tab（新卡空态）────────────────────────────────────────
    val empty = renderOffscreen("u_fsrs_tab_empty", 460, 420, outDir) {
        AppTheme(mode = ThemeMode.LIGHT, uiFont = UiFonts.SYSTEM, fontScale = 1.0f) {
            Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                FsrsTab(
                    card = FsrsCard(42, 0.0, 0.0, 0, 0, 0, 0),
                    nextRepTdt = 0.0,
                    todayTdt = todayTdt,
                    engine = null,
                    modifier = Modifier.width(460.dp),
                    todayDay = 122
                )
            }
        }
    }
    println("U shot empty -> ${empty.path}")
    println("U shot done")
}

// ══════════════════════════════════════════════════════════════════════════
//  离屏渲染
// ══════════════════════════════════════════════════════════════════════════

@OptIn(ExperimentalComposeUiApi::class)
private fun renderOffscreen(
    name: String,
    width: Int,
    height: Int,
    outDir: File,
    content: @androidx.compose.runtime.Composable () -> Unit
): File {
    val scene = ImageComposeScene(width, height, Density(1f)) { content() }
    try {
        var img = scene.render(0L)
        var t = 0L
        repeat(6) {
            t += 16_000_000L
            img = scene.render(t)
        }
        val data = img.encodeToData(EncodedImageFormat.PNG)
            ?: error("skia PNG 编码失败: $name")
        val file = File(outDir, "$name.png")
        file.writeBytes(data.bytes)
        return file
    } finally {
        scene.close()
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  合成数据（真实 39 字节格式，只写在 C:\sm19probe）
// ══════════════════════════════════════════════════════════════════════════

private fun prepareSyntheticRoot(): File {
    val root = File("C:\\sm19probe\\kt_u_fsrs_shot")
    val info = File(root, "info")
    info.mkdirs()
    val history = File(info, "RepetitionHistory.dat")
    if (!history.isFile || history.length() < 200L * 39) generateHistory(history)
    return root
}

private fun generateHistory(file: File) {
    val w = FsrsParams.DEFAULT.w
    val rng = Random(20261203)
    val rows = ArrayList<Triple<Int, Int, Int>>() // slot, day, grade
    for (c in 0 until 250) {
        val slot = 1000 + c
        var day = 0
        var rating = 3
        var s = FsrsMath6.initialStability(w, rating)
        var d = FsrsMath6.initialDifficulty(w, rating)
        rows.add(Triple(slot, day, 4))
        for (k in 1 until 6) {
            val f = FsrsMath6.factor(w)
            val decay = FsrsMath6.decay(w)
            val target = 0.85 + rng.nextDouble() * 0.10
            var iv = (s / f * (target.pow(1.0 / decay) - 1.0)).toInt()
            if (iv < 1) iv = 1
            if (iv > 365) iv = 365
            day += iv
            val r = FsrsMath6.retrievability(w, s, iv.toDouble())
            val success = rng.nextDouble() < r
            rating = if (!success) 1 else {
                val u = rng.nextDouble()
                when {
                    u < 0.70 -> 3
                    u < 0.85 -> 2
                    else -> 4
                }
            }
            val grade = when (rating) {
                1 -> 1
                2 -> 3
                3 -> 4
                else -> 5
            }
            rows.add(Triple(slot, day, grade))
            val out = DoubleArray(2)
            FsrsMath6.reviewInto(w, s, d, iv.toDouble(), rating, out)
            s = out[0]
            d = out[1]
        }
    }
    val bytes = ByteArray(rows.size * 39)
    val reps = HashMap<Int, Int>()
    val lapses = HashMap<Int, Int>()
    rows.forEachIndexed { i, row ->
        val off = i * 39
        val (slot, day, grade) = row
        val r = (reps[slot] ?: 0) + 1
        reps[slot] = r
        val l = (lapses[slot] ?: 0) + if (grade < 3) 1 else 0
        lapses[slot] = l
        ByteIO.putI32(bytes, off, slot)
        ByteIO.putU16(bytes, off + 4, r)
        ByteIO.putU16(bytes, off + 6, l)
        ByteIO.putU16(bytes, off + 8, 1)
        ByteIO.putF64(bytes, off + 10, 46000.0 + day + 0.5)
        ByteIO.putU8(bytes, off + 24, grade)
        ByteIO.putU16(bytes, off + 25, 0xFFFF)
    }
    file.writeBytes(bytes)
    println("U shot synthetic history: ${rows.size} rows -> ${file.path}")
}
