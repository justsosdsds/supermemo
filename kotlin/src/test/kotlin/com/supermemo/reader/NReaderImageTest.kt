package com.supermemo.reader

import com.supermemo.data.ByteIO
import com.supermemo.data.Compon
import com.supermemo.data.ComponCodec
import com.supermemo.data.Reg
import com.supermemo.data.RegCodec
import com.supermemo.data.TestFx
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import javax.imageio.ImageIO
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * ═══════════════════════════════════════════════════════════════════════════
 *  N 模块单测 ④：图片组件 → 文件（`registry/Image.mem` + `elements/<slot>.<ext>`）
 * ═══════════════════════════════════════════════════════════════════════════
 *
 * 样本集合：`C:\sm19media\GT1_afterpaste`（原版粘贴一张图片后留下的集合，
 * 元素 1 只有 1 个 Image 组件）。可用环境变量 `SM19_IMGSAMPLE` 覆盖。
 *
 * 实测（本文件断言的事实）：
 *   元素 1 组件组（+6 = 3861）→ 1 个 Image 组件（type header 0x1902, registryId=1）
 *   → registry/Image.mem 成员 1：linkType=2、fileSlot=7
 *   → elements/7.jpg（9105 字节，JPEG 魔数 FFD8）
 *
 * 解码本身（ImageIO → Compose Bitmap）在 `ReaderImages`，这里只验证**文件找对了**
 * 且确实是 JPEG（本测试不加载 Compose 运行时，见 run-tests.ps1 的 classpath）。
 */
class NReaderImageTest {

    private val sample: File = File(System.getenv("SM19_IMGSAMPLE") ?: "C:\\sm19media\\GT1_afterpaste")

    private fun requireSample(): File {
        assumeTrue(
            "image sample collection not found: ${sample.path}",
            File(sample, "info${File.separator}compon.dat").isFile &&
                File(sample, "registry${File.separator}Image.mem").isFile
        )
        return sample
    }

    @Test
    fun imageRegistryRecordPointsAtElementsFile() {
        val root = requireSample()
        val mem = ImageStore.rawMem(root)
        assertEquals(30, mem.size, "样本里正好 1 个图片注册表成员（30 字节/条）")
        // 直接按 smmedia.pas 的布局断言原始字节
        assertEquals(1, ByteIO.i32(mem, Reg.MEM_USE_COUNT))
        assertEquals(2, ByteIO.u8(mem, Reg.MEM_LINK_TYPE), "linkType=2 = elements/ 里的文件")
        assertEquals(7, ByteIO.i32(mem, Reg.MEM_FILE_SLOT), "fileSlot=7 -> elements/7.jpg")
        val rec = RegCodec.memRecord(mem, 1)
        assertNotNull(rec)
        val name = ByteIO.utf8(
            RegCodec.memberText(
                File(root, "registry${File.separator}Image.rtx").readBytes(),
                rec
            ).filter { it != 0x02.toByte() }.toByteArray()
        )
        assertTrue(name.isNotBlank(), "Image.rtx 里应有成员名（实测是文件名）")

        val member = ImageStore.member(root, 1)
        assertNotNull(member)
        assertEquals(ImageMemberRef.LINK_FILE, member.linkType)
        assertEquals(7, member.fileSlot)

        val file = ImageStore.resolveFile(root, member)
        assertNotNull(file, "按 fileSlot 应能解析到 elements/7.jpg")
        assertEquals("7.jpg", file.name)
        assertEquals(9105L, file.length())
        val head = file.readBytes().take(2).map { it.toInt() and 0xFF }
        assertEquals(listOf(0xFF, 0xD8), head, "JPEG 魔数 FFD8")
    }

    @Test
    fun elementImageComponentsAreResolved() {
        val root = requireSample()
        val images = ImageStore.images(root, 1)
        assertEquals(1, images.size, "元素 1 有 1 个 Image 组件")
        val img = images[0]
        assertEquals(0, img.componentIndex)
        assertEquals(1, img.componentNo)
        assertEquals(1, img.registryId)
        assertEquals(Compon.IMAGE, 0x1902)
        assertTrue(img.ok, "应该解析到文件: ${img.note}")
        assertEquals("OK", img.note)
        assertNotNull(img.file)
        // 组件的几何是 0..10000 虚拟画布
        assertTrue(img.width in 1..10000, "width=${img.width}")
        assertTrue(img.height in 1..10000, "height=${img.height}")
    }

    @Test
    fun imageDecodesWithImageIO() {
        val root = requireSample()
        val img = ImageStore.images(root, 1).firstOrNull()
        assertNotNull(img)
        val file = img.file
        assertNotNull(file)
        val buffered = ImageIO.read(file)
        assertNotNull(buffered, "elements/${file.name} 应能被 ImageIO 解码")
        assertTrue(buffered.width > 0 && buffered.height > 0)
    }

    @Test
    fun collectionsWithoutImageRegistryHaveNoImages() {
        assumeTrue("EXTEST not found", TestFx.available())
        val ex = TestFx.extest
        assertTrue(ImageStore.rawMem(ex).isEmpty(), "EXTEST 没有图片注册表成员")
        assertTrue(ImageStore.registry(ex).isEmpty())
        assertTrue(ImageStore.images(ex, 2).isEmpty(), "元素 2 没有 Image 组件")
        assertNull(ImageStore.findFileBySlot(ex, 7), "EXTEST 的 elements/ 没有槽位 7 的图片")
    }

    @Test
    fun missingFileIsReportedHonestly() {
        val src = requireSample()
        // 复制到私有副本再删文件，绝不碰样本集合
        val dest = File(TestFx.probeRoot, "kt_runs/N_READER_IMG_${ProcessHandle.current().pid()}_${System.nanoTime()}")
        src.copyRecursively(dest, overwrite = true)
        val file = File(dest, "elements${File.separator}7.jpg")
        assertTrue(file.isFile)
        assertTrue(file.delete())

        val images = ImageStore.images(dest, 1)
        assertEquals(1, images.size)
        assertEquals(false, images[0].ok)
        assertNull(images[0].file)
        assertTrue(
            images[0].note.contains("找不到") || images[0].note.contains("缺失"),
            "缺失文件必须给出明确原因，实际: ${images[0].note}"
        )
    }

    @Test
    fun nonExistentCollectionIsEmptyNotCrash() {
        val missing = File("C:\\definitely_missing_collection_for_n_reader")
        assertTrue(ImageStore.rawMem(missing).isEmpty())
        assertTrue(ImageStore.registry(missing).isEmpty())
        assertTrue(ImageStore.images(missing, 1).isEmpty())
        assertNull(ImageStore.findFileBySlot(missing, 1))
    }

    @Test
    fun componentGroupWithoutImageComponentYieldsNothing() {
        assumeTrue("EXTEST not found", TestFx.available())
        // EXTEST 元素 2 只有一个 HTML 组件
        val compon = File(TestFx.extest, "info${File.separator}compon.dat").readBytes()
        val pos = ReadPointCodec.componPosOf(TestFx.extest, 2)
        val group = ComponCodec.parseGroup(compon, pos)
        assertNotNull(group)
        assertTrue(group.components.none { it.typeHeader == Compon.IMAGE })
    }
}
