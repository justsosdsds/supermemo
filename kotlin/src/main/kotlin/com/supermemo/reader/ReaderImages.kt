package com.supermemo.reader

import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.toComposeImageBitmap
import java.io.File
import javax.imageio.ImageIO

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  图片组件 → Compose ImageBitmap（N 模块 · 阅读器）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 解析（注册表 / 文件槽位）在纯 Kotlin 的 [ImageStore] 里；本文件只做**解码**，
 * 是 reader/ 下唯一碰到 Compose 图形类型的地方（这样 [ImageStore] 的单测不需要 Compose 运行时）。
 *
 * 解码失败绝不抛：返回 `bitmap = null` + 明确的 [ReaderImage.note]，UI 显示占位。
 * （比如 `elements/<slot>.IMG` 这种未解格式、或注册表指向的文件被删了。）
 */
data class ReaderImage(
    /** 组件号（1 基） */
    val componentNo: Int,
    /** 组件在组内的下标（0 基） */
    val componentIndex: Int,
    val registryId: Int,
    val bitmap: ImageBitmap?,
    val widthHint: Int,
    val heightHint: Int,
    val displayAt: Int,
    val fileName: String?,
    val filePath: String?,
    /** 一句话说明：OK / 解不出的原因 */
    val note: String
) {
    val ok: Boolean get() = bitmap != null
    /** 宽高比：有位图就用位图真实比例（避免按组件几何拉伸/缩小），否则退回组件几何 */
    val aspect: Float
        get() {
            val b = bitmap
            if (b != null && b.height > 0) return (b.width.toFloat() / b.height.toFloat()).coerceIn(0.05f, 20f)
            if (widthHint > 0 && heightHint > 0) {
                return (widthHint.toFloat() / heightHint.toFloat()).coerceIn(0.05f, 20f)
            }
            return 1.5f
        }
}

object ReaderImages {

    /** 读某元素的全部图片组件并解码。 */
    fun load(collectionRoot: File?, slot: Int): List<ReaderImage> {
        if (collectionRoot == null || slot <= 0) return emptyList()
        val refs = runCatching { ImageStore.images(collectionRoot, slot) }.getOrDefault(emptyList())
        return refs.map { ref ->
            val file = ref.file
            var bitmap: ImageBitmap? = null
            var note = ref.note
            if (file != null) {
                bitmap = decode(file)
                if (bitmap == null) {
                    note = "文件 ${file.name} 已找到但解码失败（格式未解）"
                } else {
                    note = "OK · ${file.name}（${bitmap.width}×${bitmap.height}）"
                }
            }
            ReaderImage(
                componentNo = ref.componentNo,
                componentIndex = ref.componentIndex,
                registryId = ref.registryId,
                bitmap = bitmap,
                widthHint = ref.width,
                heightHint = ref.height,
                displayAt = ref.displayAt,
                fileName = file?.name,
                filePath = file?.path,
                note = note
            )
        }
    }

    /** 解码单张图片（JPEG/PNG/BMP/GIF… 由 ImageIO 支持）；失败返回 null。 */
    fun decode(file: File): ImageBitmap? =
        try {
            if (!file.isFile || file.length() == 0L) null
            else ImageIO.read(file)?.toComposeImageBitmap()
        } catch (_: Throwable) {
            null
        }
}
