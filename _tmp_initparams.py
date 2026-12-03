import io

# ---- TextImportDialog: initialFiles ----
p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\ImportTools.kt'
d = open(p, 'rb').read().decode('utf-8')
old = """fun TextImportDialog(
    writer: CollectionWriter?,
    initialParentSlot: Int = 1,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var filesText by remember { mutableStateOf("") }"""
new = """fun TextImportDialog(
    writer: CollectionWriter?,
    initialParentSlot: Int = 1,
    initialFiles: List<String> = emptyList(),
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var filesText by remember { mutableStateOf(initialFiles.joinToString("\\n")) }"""
assert old in d
d = d.replace(old, new)
open(p, 'wb').write(d.encode('utf-8'))

# ---- MailImportDialog: initialFolder ----
p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\ui\tools\MailImport.kt'
d = open(p, 'rb').read().decode('utf-8')
old = """fun MailImportDialog(
    writer: CollectionWriter?,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var folder by remember { mutableStateOf("") }
    var archive by remember { mutableStateOf("") }
    var items by remember { mutableStateOf<List<MailImport.Item>>(emptyList()) }"""
new = """fun MailImportDialog(
    writer: CollectionWriter?,
    initialFolder: String? = null,
    onDismiss: () -> Unit,
    onStatus: (String) -> Unit = {}
) {
    val colors = AppTheme.colors
    var folder by remember { mutableStateOf(initialFolder ?: "") }
    var archive by remember { mutableStateOf("") }
    var items by remember {
        mutableStateOf(
            (initialFolder ?: "").takeIf { it.isNotBlank() }
                ?.let { MailImport.scanFolder(File(it)) } ?: emptyList()
        )
    }"""
assert old in d
d = d.replace(old, new)
old2 = """    var parentText by remember { mutableStateOf("1") }"""
new2 = """    var parentText by remember { mutableStateOf("1") }
    var selectedIndex by remember { mutableStateOf(
        if (items.isEmpty()) -1 else items.indexOfFirst { it.error == null }.let { if (it < 0) 0 else it }
    ) }"""
assert old2 in d
d = d.replace(old2, new2)
d = d.replace("""    var selected by remember { mutableStateOf(-1) }
""", "")
d = d.replace("selected", "selectedIndex")
# fix the accidental rename inside strings/other identifiers
d = d.replace("selectedOnly", "selectedOnly")
d = d.replace("selectedIndexIndex", "selectedIndex")
open(p, 'wb').write(d.encode('utf-8'))
print('done')
