package com.supermemo.ui.extras

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.AlertDialog
import androidx.compose.material.OutlinedTextField
import androidx.compose.material.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.DialogProperties
import com.supermemo.ui.theme.AppTheme
import com.supermemo.ui.theme.GhostButton
import com.supermemo.ui.theme.HLine
import com.supermemo.ui.theme.PrimaryButton
import com.supermemo.ui.theme.SecondaryButton
import com.supermemo.ui.theme.Sp
import java.io.File
import javax.imageio.ImageIO

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  命中区编辑器（uHitEditor 15h）— Compose 界面
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 原版流程：图片上逐点点击围出多边形 → Copy 坐标 → 关窗 → 粘到 ScriptEditor；
 * Clone 生成 `HitTest(x1,y1,...)` / `DragMatch(...)`。
 *
 * ⚠ 降级项（报告里单列）：**不写组件参数**。原版也不写 —— 它只产出脚本文本，
 * 组件格式里没有热区字段的证据。这里编辑、缩放/点击映射、命中测试、
 * 命令文本、剪贴板复制全部真做。
 */
@Composable
fun HitEditorDialog(
    collectionRoot: File?,
    slot: Int,
    prefs: ExtrasPrefs = remember { ExtrasPrefs() },
    /** 演示/测试用初始点（原版没有这个参数，仅 UI 便利） */
    initialPoints: List<HitPoint> = emptyList(),
    onDismiss: () -> Unit = {}
) {
    val colors = AppTheme.colors
    val clip = LocalClipboardManager.current
    val saved = remember { HitEditorPrefs.load(prefs) }
    var points by remember { mutableStateOf(initialPoints) }
    var mode by remember { mutableStateOf(saved.first) }
    var hitColor by remember { mutableStateOf(saved.second) }
    var message by remember { mutableStateOf<String?>(null) }
    var armedClear by remember { mutableStateOf(false) }

    val imageFile = remember(collectionRoot, slot) { findImage(collectionRoot, slot) }
    val bitmap: ImageBitmap? = remember(imageFile) {
        imageFile?.let { f -> runCatching { ImageIO.read(f)?.toComposeImageBitmap() }.getOrNull() }
    }
    val imgW = bitmap?.width ?: 800
    val imgH = bitmap?.height ?: 600

    fun copyCoords() {
        if (points.isEmpty()) {
            message = "先在图片上点几个点（至少 ${HitAreaModel.MIN_POINTS} 个）"
            return
        }
        clip.setText(AnnotatedString(HitAreaModel.coordinateText(points)))
        message = "已复制 ${points.size} 个点：${HitAreaModel.coordinateText(points)}"
    }

    fun cloneCommand() {
        if (points.size < 2) {
            message = "至少 2 个点才能生成命令"
            return
        }
        val cmd = HitAreaModel.commandText(points, mode)
        clip.setText(AnnotatedString(cmd))
        message = "已复制命令：$cmd"
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Hit-Area Editor  命中区编辑", fontWeight = FontWeight.SemiBold, fontSize = 15.sp) },
        text = {
            Column(Modifier.width(880.dp).heightIn(max = 620.dp).verticalScroll(rememberScrollState())) {
                Text(
                    "(1) 选模式 HitTest / DragMatch；(2) 在图片上逐点点击围出区域；" +
                        "(3) Copy 复制坐标，Clone 生成脚本命令；(4) 粘贴到 ScriptEditor。",
                    fontSize = 11.sp, color = colors.textSecondary
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
                    for (m in HitMode.entries) {
                        SecondaryButton(
                            m.command + if (mode == m) " ✓" else "",
                            tint = if (mode == m) colors.primary else colors.textSecondary
                        ) {
                            mode = m
                            HitEditorPrefs.save(prefs, m, hitColor)
                        }
                    }
                    Spacer(Modifier.width(Sp.s))
                    Text("颜色：", fontSize = 11.sp, color = colors.textSecondary)
                    for (c in listOf(TColorUtil.RED, TColorUtil.GREEN, TColorUtil.BLUE, 0x00A5FF)) {
                        Box(
                            Modifier.width(20.dp).height(20.dp)
                                .background(Color(TColorUtil.toArgb(c)), RoundedCornerShape(4.dp))
                                .pointerInput(c) {
                                    detectTapGestures {
                                        hitColor = c
                                        HitEditorPrefs.save(prefs, mode, c)
                                    }
                                }
                        )
                        Spacer(Modifier.width(4.dp))
                    }
                }
                Spacer(Modifier.height(Sp.s))
                // 图片 + 点集
                Box(
                    Modifier.fillMaxWidth().height(330.dp)
                        .background(colors.surfaceAlt, RoundedCornerShape(6.dp))
                        .pointerInput(imgW, imgH, points.size) {
                            detectTapGestures { off ->
                                if (points.size >= HitAreaModel.MAX_POINTS) return@detectTapGestures
                                val t = HitGeometryFit.fit(imgW, imgH, size.width.toFloat(), size.height.toFloat())
                                val p = t.toImage(off.x, off.y, imgW, imgH)
                                points = points + p
                                message = "第 ${points.size} 点：(${p.x}, ${p.y})"
                            }
                        }
                ) {
                    Canvas(Modifier.fillMaxSize()) {
                        val t = HitGeometryFit.fit(imgW, imgH, size.width, size.height)
                        if (bitmap != null) {
                            drawImage(
                                image = bitmap,
                                dstOffset = IntOffset(t.offsetX.toInt(), t.offsetY.toInt()),
                                dstSize = IntSize(t.drawnWidth.toInt(), t.drawnHeight.toInt())
                            )
                        } else {
                            // 没有图片：画 20px 网格（原版 ResetCanvas 同样画格线）
                            for (x in 0..(size.width.toInt() / 20)) {
                                drawLine(
                                    colors.border.copy(alpha = 0.5f),
                                    Offset(x * 20f, 0f), Offset(x * 20f, size.height), 1f
                                )
                            }
                            for (y in 0..(size.height.toInt() / 20)) {
                                drawLine(
                                    colors.border.copy(alpha = 0.5f),
                                    Offset(0f, y * 20f), Offset(size.width, y * 20f), 1f
                                )
                            }
                        }
                        if (points.size >= 2) {
                            val path = Path()
                            points.forEachIndexed { i, p ->
                                val vx = t.toViewX(p.x)
                                val vy = t.toViewY(p.y)
                                if (i == 0) path.moveTo(vx, vy) else path.lineTo(vx, vy)
                            }
                            if (points.size >= HitAreaModel.MIN_POINTS) path.close()
                            drawPath(path, Color(TColorUtil.toArgb(hitColor)), style = Stroke(2.2f))
                        }
                        for (p in points) {
                            drawCircle(
                                Color(TColorUtil.toArgb(hitColor)),
                                radius = 4.5f,
                                center = Offset(t.toViewX(p.x), t.toViewY(p.y))
                            )
                        }
                    }
                }
                Spacer(Modifier.height(Sp.xs))
                Text(
                    if (bitmap == null)
                        "没有找到图片：画布为 ${imgW}×${imgH} 网格（对应 elements/$slot.jpg/png/bmp/gif）"
                    else "图片：${imageFile?.name}  ${imgW}×${imgH}px",
                    fontSize = 10.sp, color = colors.textDisabled, fontFamily = FontFamily.Monospace
                )
                Spacer(Modifier.height(Sp.s))
                Row(horizontalArrangement = Arrangement.spacedBy(Sp.s), verticalAlignment = Alignment.CenterVertically) {
                    PrimaryButton("Copy 坐标") { copyCoords() }
                    SecondaryButton("Clone 命令") { cloneCommand() }
                    SecondaryButton("Undo") {
                        if (points.isEmpty()) {
                            message = "没有点可撤销"
                        } else {
                            val last = points.last()
                            points = points.dropLast(1)
                            message = "撤销 (${last.x}, ${last.y})"
                        }
                    }
                    SecondaryButton(if (armedClear) "确认清空" else "Clear") {
                        if (points.isEmpty()) {
                            message = "已经是空的"
                        } else if (!armedClear) {
                            armedClear = true
                            message = "再点一次确认清空 ${points.size} 个点"
                        } else {
                            points = emptyList()
                            armedClear = false
                            message = "已清空"
                        }
                    }
                    SecondaryButton("Paste") {
                        val text = clip.getText()?.text ?: ""
                        val pts = HitAreaModel.parseCoordinates(text)
                        if (pts == null) {
                            message = "剪贴板里没有坐标（示例：10,20 30,40 50,60）"
                        } else {
                            points = pts
                            HitAreaModel.parseMode(text)?.let { mode = it }
                            message = "已粘贴 ${pts.size} 个点"
                        }
                    }
                    GhostButton("Close") { onDismiss() }
                }
                Spacer(Modifier.height(Sp.s))
                HLine()
                Spacer(Modifier.height(Sp.s))
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Sp.s)) {
                    Text("命令：", fontSize = 11.sp, color = colors.textSecondary)
                    OutlinedTextField(
                        value = HitAreaModel.commandText(points, mode),
                        onValueChange = {},
                        readOnly = true,
                        singleLine = true,
                        modifier = Modifier.width(560.dp)
                    )
                }
                Spacer(Modifier.height(Sp.xs))
                val box = HitAreaModel.boundingBox(points)
                Text(
                    "点数 ${points.size}（至少 ${HitAreaModel.MIN_POINTS} 点成区）" +
                        (if (box != null) "；包围盒 ${box.left},${box.top} → ${box.right},${box.bottom}" else "") +
                        "；模式 ${mode.command}" +
                        (if (points.size >= 3 && box != null) {
                            val inside = HitGeometry.pointInPolygon(
                                points, (box.left + box.right) / 2, (box.top + box.bottom) / 2
                            )
                            "；中心点命中测试 $inside"
                        } else ""),
                    fontSize = 10.5.sp, color = colors.textSecondary
                )
                if (message != null) {
                    Spacer(Modifier.height(Sp.xs))
                    Text(message!!, fontSize = 11.sp, color = colors.primary)
                }
                Spacer(Modifier.height(Sp.xs))
                Text(
                    "降级：热区不写入组件参数 —— 组件格式里没有字段证据；原版也只产出脚本文本。",
                    fontSize = 9.5.sp, color = colors.warning
                )
            }
        },
        confirmButton = {},
        dismissButton = {},
        shape = RoundedCornerShape(12.dp),
        backgroundColor = colors.surface,
        contentColor = colors.textPrimary,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    )
}

/** 当前元素的图片文件（原版 FindImageFile 的口径：elements\<slot>.<ext>）。 */
fun findImage(collectionRoot: File?, slot: Int): File? {
    if (collectionRoot == null || slot < 1) return null
    val dir = File(collectionRoot, "elements")
    if (!dir.isDirectory) return null
    for (ext in listOf("JPG", "JPEG", "PNG", "BMP", "GIF", "jpg", "jpeg", "png", "bmp", "gif")) {
        val f = File(dir, "$slot.$ext")
        if (f.isFile) return f
    }
    return null
}
