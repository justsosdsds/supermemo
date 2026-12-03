import io

# ---- ScriptEngine.kt: 32 commands + ';' ----
p = r'F:\Projects\逆向\kotlin\src\main\kotlin\com\supermemo\engine\ScriptEngine.kt'
d = open(p, 'rb').read().decode('utf-8')
d = d.replace("原版 33 个命令（顺序 = 右键菜单顺序），外加 `;` 注释项。",
              "原版 32 个命令（顺序 = 右键菜单顺序），外加 `;` 注释项（共 33 项）。")
d = d.replace("· 33 个原版命令的**解析**", "· 32 个原版命令的**解析**")
d = d.replace("原版 uScriptEditor 只有 33 个命令 + ';' 注释", "原版 uScriptEditor 只有 32 个命令 + ';' 注释")
d = d.replace("原版 33 个命令里所有**运行时动作**", "原版 32 个命令里所有**运行时动作**")
d = d.replace("原版 33 命令", "原版 32 命令")
d = d.replace("Element 12 / Message 文本 / TextOut 1 文本 ...   ← 原版 33 命令",
              "Element 12 / Message 文本 / TextOut 1 文本 ...   ← 原版 32 命令 + ';'")
open(p, 'wb').write(d.encode('utf-8'))

# ---- ToolsTest.kt ----
p = r'F:\Projects\逆向\kotlin\src\test\kotlin\com\supermemo\engine\ToolsTest.kt'
d = open(p, 'rb').read().decode('utf-8')

d = d.replace('''            Set ${'$'}who = World
            Message Hello ${'$'}who''',
              '''            Set ${'$'}who = "World"
            Message Hello ${'$'}who''')

d = d.replace('''        // 原版 uScriptEditor 右键菜单 33 条命令 + ';' 注释
        assertEquals(34, ScriptEngine.commands.size, ScriptEngine.commands.joinToString { it.name })''',
              '''        // 原版 uScriptEditor 右键菜单 32 条命令 + ';' 注释 = 33 项
        assertEquals(33, ScriptEngine.commands.size, ScriptEngine.commands.joinToString { it.name })''')

d = d.replace('''                1 to view(1, type = ElementType.CONCEPT),
                2 to view(2, lastRep = 45900.0, interval = 30, reps = 2),
                3 to view(3, lastRep = 45800.0, interval = 30, reps = 2)   // 100 天前''',
              '''                1 to view(1, type = ElementType.CONCEPT),
                2 to view(2, lastRep = 46000.0, interval = 30, reps = 2),   // 10 天前
                3 to view(3, lastRep = 45800.0, interval = 30, reps = 2)    // 210 天前''')

d = d.replace('''        val refs = ImageDownModel.refsFromHtml(html)
        assertEquals(2, refs.size)
        assertEquals("a.jpg", refs[0].name)
        assertFalse(refs[0].isLocal)''',
              '''        val refs = ImageDownModel.refsFromHtml(html)
        // 按 URL 去重：http://example.com/a.jpg / b.png / a.jpg 是三个不同 URL
        assertEquals(3, refs.size, refs.toString())
        assertEquals("a.jpg", refs[0].name)
        assertEquals("b.png", refs[1].name)
        assertFalse(refs[0].isLocal)
        assertTrue(refs[1].isLocal, "相对路径算本地")''')

open(p, 'wb').write(d.encode('utf-8'))
print('done')
