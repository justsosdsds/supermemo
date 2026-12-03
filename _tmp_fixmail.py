import sys
p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\MailImport.kt'
d = open(p, 'rb').read().decode('utf-8')


def rep(a, b, count=1):
    global d
    assert a in d, a[:80]
    d = d.replace(a, b, count)


rep("""        val ctype = headers["content-type"]?.firstOrNull().orEmpty()
        val subjectRaw = headers["subject"]?.firstOrNull().orEmpty()
        val subject = decodeHeaderWords(subjectRaw).ifBlank { fallbackSubject }

        val body = extractBody(bodyBytes, ctype, warnings)""",
    """        val ctype = headers["content-type"]?.firstOrNull().orEmpty()
        val cte = headers["content-transfer-encoding"]?.firstOrNull().orEmpty()
        val subjectRaw = headers["subject"]?.firstOrNull().orEmpty()
        val subject = decodeHeaderWords(subjectRaw).ifBlank { fallbackSubject }

        val body = extractBody(bodyBytes, ctype, cte, warnings)""")

rep("""    fun extractBody(bodyBytes: ByteArray, contentType: String, warnings: MutableList<String>): String {""",
    """    fun extractBody(
        bodyBytes: ByteArray,
        contentType: String,
        transferEncoding: String,
        warnings: MutableList<String>
    ): String {""")

rep("""                        val nested = extractBody(
                            sp.second, ph["content-type"]?.firstOrNull().orEmpty(), warnings
                        )""",
    """                        val nested = extractBody(
                            sp.second, ph["content-type"]?.firstOrNull().orEmpty(),
                            ph["content-transfer-encoding"]?.firstOrNull().orEmpty(), warnings
                        )""")

rep("""        val cte = "" // 单段：外层 Content-Transfer-Encoding 由调用方传，这里看 charset
        return decodePart(bodyBytes, cte, contentType).let {""",
    """        return decodePart(bodyBytes, transferEncoding, contentType).let {""")

rep("""                else -> decodeQuotedPrintable(payload.toByteArray(Charsets.ISO_8859_1))""",
    """                else -> decodeQuotedPrintable(
                    payload.replace('_', ' ').toByteArray(Charsets.ISO_8859_1)
                )""")

rep("""import androidx.compose.foundation.layout.Arrangement""",
    """import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement""")

rep("""                                Modifier.fillMaxWidth()
                                    .androidxClickable { selected = idx }
                                    .height(20.dp),""",
    """                                Modifier.fillMaxWidth()
                                    .clickable { selected = idx }
                                    .height(20.dp),""")

rep("""
/** 行点击（避免为一个小功能 import 整个 clickable 扩展时名称冲突） */
private fun Modifier.androidxClickable(onClick: () -> Unit): Modifier =
    this.then(androidx.compose.foundation.clickable(onClick = onClick))
""", "")

open(p, 'wb').write(d.encode('utf-8'))
print('done')
