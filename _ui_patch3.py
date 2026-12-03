# -*- coding: utf-8 -*-
import io

p = 'src/main/kotlin/com/supermemo/ui/TopBar.kt'
s = io.open(p, encoding='utf-8').read()
old = '''            TooltipWrap("设置（Ctrl+,）") {
                IconAction(
                    icon = Icons.Default.Settings,
                    tooltip = "设置",
                    onClick = onOpenSettings
                )
            }'''
new = '''            IconAction(
                icon = Icons.Default.Settings,
                tooltip = "设置（Ctrl+,）",
                onClick = onOpenSettings
            )'''
if old not in s:
    raise SystemExit('pattern not found')
s = s.replace(old, new)
io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('patched TopBar: 去掉 IconAction 外层重复 TooltipArea')

# 同时把 TooltipWrap 改成「不拦截点击」的实现：
# 用 Box + hoverable 自己画气泡不可行（需要 Popup），这里改成
# 只对「不需要点击」的场景使用；点击组件一律不要包 TooltipArea。
p2 = 'src/main/kotlin/com/supermemo/ui/LearnBar.kt'
s2 = io.open(p2, encoding='utf-8').read()
for text in ['Topic 的 Next repetition（快捷键 N）',
             'Done：退役这个 Topic（快捷键 Del）',
             'Remember：纳入学习并设定初始间隔',
             'Reschedule：只改间隔，不动 AF / reps',
             'Queue：标记为待学习，排到队列尾部']:
    marker = 'TooltipWrap("%s") {' % text
    if marker not in s2:
        print('MISS tooltip', text)
print('LearnBar 结构检查完成')
