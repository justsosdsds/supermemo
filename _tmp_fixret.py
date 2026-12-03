import sys
base = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\\'

# ---- ImageTools.kt ----
p = base + 'ImageTools.kt'
d = open(p, 'rb').read().decode('utf-8')

d = d.replace(
    "import androidx.compose.foundation.layout.heightIn\nimport androidx.compose.foundation.layout.width",
    "import androidx.compose.foundation.layout.heightIn\nimport androidx.compose.foundation.layout.padding\nimport androidx.compose.foundation.layout.width")

d = d.replace(
    """    fun save(image: BufferedImage, file: File, qualityPercent: Int): String? = runCatching {""",
    """    fun save(image: BufferedImage, file: File, qualityPercent: Int): String? {
        return runCatching {""")

# close the save() block: find the getOrElse end of save
old_tail = """        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }

    /** 一步到位：读 → 裁剪/缩放 → 写。 */"""
new_tail = """            null
        }.getOrElse { it.message ?: it.javaClass.simpleName }
    }

    /** 一步到位：读 → 裁剪/缩放 → 写。 */"""
assert old_tail in d
d = d.replace(old_tail, new_tail)

d = d.replace(
    """    fun download(url: String, dest: File, timeoutMs: Int = 15_000): String? = runCatching {""",
    """    fun download(url: String, dest: File, timeoutMs: Int = 15_000): String? {
        return runCatching {""")

old_dl = """        if (!dest.isFile || dest.length() == 0L) return "下载到 0 字节：$url"
        null
    }.getOrElse { "下载失败（${it.javaClass.simpleName}）：${it.message}" }"""
new_dl = """            if (!dest.isFile || dest.length() == 0L) return "下载到 0 字节：$url"
            null
        }.getOrElse { "下载失败（${it.javaClass.simpleName}）：${it.message}" }
    }"""
assert old_dl in d
d = d.replace(old_dl, new_dl)

open(p, 'wb').write(d.encode('utf-8'))

# ---- MailImport.kt ----
p2 = base + 'MailImport.kt'
m = open(p2, 'rb').read().decode('utf-8')
m = m.replace(
    """    fun moveToArchive(file: File, archiveDir: File): String? = runCatching {""",
    """    fun moveToArchive(file: File, archiveDir: File): String? {
        return runCatching {""")
old_m = """        null
    }.getOrElse { it.message ?: it.javaClass.simpleName }
}

// ══════════════════════════════════════════════════════════════════════════
//  对话框"""
new_m = """            null
        }.getOrElse { it.message ?: it.javaClass.simpleName }
    }
}

// ══════════════════════════════════════════════════════════════════════════
//  对话框"""
assert old_m in m
m = m.replace(old_m, new_m)
open(p2, 'wb').write(m.encode('utf-8'))
print('done')
