p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\MailImport.kt'
d = open(p, 'rb').read().decode('utf-8')
old = '''        runCatching { Charset.forName("GB18030") }.getOrNull()?.let { cs ->
            val t = runCatching { String(bytes, cs) }.getOrNull()
            if (t != null && t != s) return t
        }
        return s'''
new = '''        runCatching { Charset.forName("GB18030") }.getOrNull()?.let { cs ->
            val t = runCatching {
                cs.newDecoder()
                    .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
                    .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
                    .decode(java.nio.ByteBuffer.wrap(bytes)).toString()
            }.getOrNull()
            if (t != null && t != s) return t
        }
        return s'''
assert old in d
d = d.replace(old, new)
open(p, 'wb').write(d.encode('utf-8'))
print('ok')
