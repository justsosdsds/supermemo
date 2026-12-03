p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\MailImport.kt'
d = open(p, 'rb').read().decode('utf-8')

old = '''        sb.append(value.substring(last))
        return sb.toString().trim()
    }
}'''
new = '''        sb.append(value.substring(last))
        return repairRawUtf8(sb.toString().trim())
    }

    /**
     * 修复「头部直接放了 UTF-8 字节、却没有 RFC2047 编码」的常见脏数据：
     * 解析器按 ISO-8859-1 读头部（1:1 字节），这里把 latin1 字符串还原成字节，
     * 若是合法 UTF-8 就用 UTF-8 重新解。合法 RFC2047 解出来的 CJK 字符
     * （码点 > 0xFF）原样返回，不会被这条启发式影响。
     */
    private fun repairRawUtf8(s: String): String {
        if (s.all { it.code < 0x80 }) return s
        if (s.any { it.code > 0xFF }) return s
        val bytes = s.toByteArray(Charsets.ISO_8859_1)
        if (TextImport.isValidUtf8(bytes)) return String(bytes, Charsets.UTF_8)
        runCatching { Charset.forName("GB18030") }.getOrNull()?.let { cs ->
            val t = runCatching { String(bytes, cs) }.getOrNull()
            if (t != null && t != s) return t
        }
        return s
    }
}'''
assert old in d
d = d.replace(old, new)
open(p, 'wb').write(d.encode('utf-8'))
print('ok')
