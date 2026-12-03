# -*- coding: utf-8 -*-
import io

def patch(path, pairs):
    s = io.open(path, encoding='utf-8').read()
    for old, new in pairs:
        if old not in s:
            print('MISS', path, repr(old[:60]))
        s = s.replace(old, new)
    io.open(path, 'w', encoding='utf-8', newline='\n').write(s)

base = 'src/main/kotlin/com/supermemo/ui/'

patch(base + 'AppController.kt', [
    ('dueSlots = runCatching { reader?.dueSlots(dayIndex)?.toSet() }.getOrDefault(emptySet())',
     'dueSlots = runCatching { reader?.dueSlots(dayIndex)?.toSet() }.getOrNull() ?: emptySet()'),
    ('fun titleOf(slot: Int): String = runCatching { reader?.title(slot) }.getOrDefault("")',
     'fun titleOf(slot: Int): String = runCatching { reader?.title(slot) }.getOrNull() ?: ""'),
])

patch(base + 'MainScreen.kt', [
    ('import androidx.compose.ui.focus.focusable\n',
     'import androidx.compose.foundation.focusable\n'),
    ('onDelta = { dx ->', 'onDrag = { dx ->'),
    ('''            Key.C -> {
                if (shift) controller.clozeSelection() else false
            }''',
     '''            Key.C -> if (shift) {
                controller.clozeSelection()
                true
            } else false'''),
])

patch(base + 'PropertiesPanel.kt', [
    ('import androidx.compose.foundation.layout.fillMaxHeight',
     'import androidx.compose.foundation.layout.fillMaxHeight\nimport androidx.compose.foundation.layout.fillMaxSize'),
])

patch(base + 'TopBar.kt', [
    ('import com.supermemo.ui.theme.TooltipWrap', 'import com.supermemo.ui.TooltipWrap'),
])
print('ok')
