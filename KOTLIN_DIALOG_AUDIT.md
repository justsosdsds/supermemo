# 弹窗 / 浮层 / 菜单 宿主兼容性审计报告

日期：2026-12-05
架构：JFrame 外壳 + 4 个 ComposePanel（顶栏 96px / 左树 180–560px / 右栏 260–…px / 底栏 30px）+ JCEF 中区
提交：本轮全部改动

---

## 0. 一句话结论

**根因只有一个**：Compose 的 `Dialog` / `AlertDialog` / `Popup` 在 **ComposePanel** 内部
会被渲染成**该面板内的图层并被面板边界裁剪**，而不是独立窗口。
凡是宿主面板比对话框窄的地方，弹窗就会挤在角落、文字被切断 —— 用户表现为「点了没反应」。

本轮建立了统一宿主 `AppDialogWindow`（JDialog + ComposePanel），
并把知识树里 6 个对话框全部迁过去；同时修掉了一个**快捷键被吞**的冲突。

---

## 1. 全量清点（113 处）

| 类型 | 数量 | 判定 |
|---|---|---|
| `AlertDialog` | 45 | 39 个在对话框组件文件里（由 `AppOverlays` 的 JDialog 承载）→ **安全**；6 个在知识树面板内 → **裁剪，已修**；2 个是死代码 → 删除 |
| `JFileChooser` | 31 | 原生 Swing 窗口，不经过 Compose → **安全** |
| `JOptionPane` | 13 | 原生 Swing 窗口 → **安全** |
| `DropdownMenu` | 4 | 3 个在浏览器视图（中区，全宽）→ **安全**；1 个在 `ConceptSelectBox`（360dp），主壳未引用 → **不可达** |
| `Popup` | 1 | 知识树右键菜单，在左树面板内 → **已修**（宽度按面板收敛 + 单列下钻） |
| `JDialog` | 2 | overlay 宿主 + 单实例提示 → **安全** |
| `Window(` | 17 | 独立的 demo/shot 入口（`*ShotMain.kt` 等），不在产品路径 → **不涉及** |

### 宿主宽度约束（关键数据）

| 面板 | 首选宽 | 最小宽 |
|---|---|---|
| 左树 | `LEFT_W`（276） | **180** |
| 右栏 | `RIGHT_W`（340） | **260** |
| 顶栏 | 100（高 96） | — |
| 底栏 | 100（高 30） | — |

任何宽度 > 面板宽度的浮层在这个面板里必然被裁。

---

## 2. 逐项判定表（知识树 8 个 AlertDialog）

| # | 对话框 | 驱动状态 | 判定 | 处理 |
|---|---|---|---|---|
| 1 | Rename / Insert sibling / Name node / Move / Font（共用文本输入） | `prompt` | ❌ 裁剪 + 输入框被切 | 迁到 `AppDialogWindow` 640×340 |
| 2 | Delete 二次确认 | `deleteTarget` | ❌ 裁剪 | **已由 Swing `JOptionPane` 取代**，此块删除 |
| 3 | 彻底删除二次确认 | `purgeTarget` | ❌ 裁剪 | 同上，删除 |
| 4 | Learn / Dismiss 分支确认 | `branchPrompt` | ❌ 裁剪 | 迁到 `AppDialogWindow` 640×330 |
| 5 | Add child 类型选择 | `addChild` | ❌ 裁剪 | 迁到 `AppDialogWindow` 600×460 |
| 6 | Repetition history | `historyTarget` | ❌ 裁剪 | 迁到 `AppDialogWindow` 760×580 |
| 7 | View → Branch/Descendants/Children | `browse` | ❌ 裁剪 | 迁到 `AppDialogWindow` 760×620 |
| 8 | 只读说明（Set hook / Transfer / Link member） | `info` | ❌ 裁剪 | 迁到 `AppDialogWindow` 680×380 |

而 `ui/tools`、`ui/extras`、`ui/import`、`ui/settings`、`ui/editor`、`ui/webimport` 里的
39 个 AlertDialog 全部由 `AppOverlays`（JDialog，980×720，居中）承载 → **本来就安全**，
不需要改写。

---

## 3. 新增：`ui/dialogs/AppDialogWindow.kt`

统一宿主原语，任何面板都能用：

```kotlin
AppDialogWindow(
    visible = state != null,
    title   = "...",
    width   = 640, height = 340,
    themeMode = controller.settings.theme,
    uiFont    = controller.settings.uiFont,
    fontScale = controller.settings.uiFontScale,
    onCloseRequest = { state = null }
) {
    DialogCard(onDismissRequest = {...}, title = {...}, text = {...}, confirmButton = {...})
}
```

### 关键实现决策（都有实测依据）

| 决策 | 原因 |
|---|---|
| **内容用 `mutableState<@Composable () -> Unit>` 间接持有** | 直接每次 `setContent` 会重建 composition，正在输入的文本框丢焦点/丢内容 |
| **不用模态** | `JDialog.isModal=true` 阻塞 EDT，而 Compose 绘制也在 EDT → 主窗口整片冻结 |
| **`isAlwaysOnTop = true`** | JCEF 是重量级原生子窗口，会盖住普通窗口；置顶才能保证看得见 |
| **父窗口取 `KeyboardFocusManager.activeWindow`** | 没有显式传 frame 的地方也能正确归属并居中 |
| **内容包一层 `AppTheme`** | 深/浅主题、字体、缩放与主界面同源 |
| **`DialogCard` 签名与 `AlertDialog` 同构** | 迁移时只换外壳，内部内容一字不动，降低回归风险 |

`DialogBody` 提供「超高内容滚动」容器，避免为了塞下内容而裁切。

---

## 4. 顺带修掉的两个真实缺陷

### 4.1 快捷键被纯 Ctrl 绑定吞掉

`AppShell.installShortcuts` 的全局分发器里：

```kotlin
ctrl && e.keyCode == KeyEvent.VK_K -> { controller.paletteVisible = true; true }
```

**没有排除 shift**，于是 `Ctrl+Shift+K` 命中「命令面板」分支并被标记为已处理，
知识树面板层的 `Ctrl+Shift+K`（Link member）**永远收不到**。
同理 `Ctrl+Shift+H`（历史记录）被「高亮」吞掉。

修复：7 个纯 Ctrl 绑定全部加上 `!shift` 条件，未命中的组合继续 `return false` 放行。

**实测证据**：修复前 `Ctrl+Shift+K` 弹出的是 overlay 宿主（`SuperMemo 对话框` 980×720）；
修复后弹出的是 `[Link member] 680×380` —— 面板层拿到了按键。

### 4.2 历史记录只有被输入法吞掉的组合键

`Repetition history` 原本**只能**用 `Ctrl+Shift+H` 打开。
而 `Ctrl+Shift` 在中文 Windows 上是**输入法切换的系统热键**，
实测连 AWT 分发器都收不到这个按键（日志里完全没有 code=72）。

修复：在右键菜单加 `Repetition history…` 入口，不依赖该组合键。

---

## 5. Popup 收敛

右键菜单原来固定 `238.dp`，面板最窄可拖到 **180px** → 必然被裁。

修复：
- `ContentsPanel` 用 `onGloballyPositioned` 记录面板实际宽度
- `TreeContextMenu(maxWidthDp = panelWidthDp - 8)` 收敛到 `[120, 238]` 区间
- 子菜单改成**单列下钻**（点父项整列切换，首项「← 返回」），不再横向溢出

---

## 6. 正式 JCEF 宿主下的实测

环境：真实应用窗口（JFrame + 4 ComposePanel + JCEF 中区），GUI 自动化点击，
以「是否出现 `SunAwtDialog` 独立窗口 + 尺寸 + 截图」为判定依据。

| 对话框 | 触发方式 | 结果 |
|---|---|---|
| **开场时弹窗数** | 启动后立刻枚举 | **0 个**（修复前会同时冒出 6 个空窗口） |
| Rename | 右键 → Rename | ✅ `[Rename] 640×340`，文本框有当前标题 |
| Go to | `Ctrl+G` | ✅ `[Go to] 640×340` |
| Link member | `Ctrl+Shift+K` | ✅ `[Link member] 680×380` |
| Repetition history | 右键 → Repetition history… | ✅ `[Repetition history · 槽位 28] 760×580` |
| 退役 / 彻底删除 | 右键 → 对应项 | ✅ Swing 确认框 416×167（上一轮已验，日志 `已退役 1 个元素`） |
| 知识树右键菜单 | 右键 | ✅ 完整显示 + 子菜单下钻正常 |

### 第二轮补充实测（本轮新增）

| 对话框 / 能力 | 触发方式 | 结果 |
|---|---|---|
| **Learn 分支确认** | Ctrl+L（根节点） | ✅ [Learn · 分支级] 640×330，显示「共 187 个元素」 |
| **焦点恢复** | 开对话框中→关闭→再按同一快捷键 | ✅ 关闭后第二次 Ctrl+G 仍能打开 [Go to] |
| **深色主题** | 顶栏「浅色」按钮切到深色 → 开对话框 | ✅ 对话框卡片变深色，与主窗口一致（截图 docs/fidelity/dialog_dark.png） |
| **高 DPI（200%）** | JAVA_TOOL_OPTIONS=-Dsun.java2d.uiScale=2 | ✅ 对话框 640×330 → **1280×660**（等比缩放），文字放大、无裁切（截图 docs/fidelity/dialog_hidpi_2x.png） |

### 本轮修掉的第三个真实缺陷：对话框不跟随主题切换

第一版 AppDialogWindow 把主题当成**值**传进来：

`kotlin
AppDialogWindow(themeMode = controller.settings.theme, ...)
// 内部：remember { ComposePanel().apply { setContent { AppTheme(mode = themeMode) } } }
`

setContent 只执行一次，	hemeMode 在**创建对话框那一刻**就被捕获了。
实测：主窗口切到深色后，对话框仍然是浅色。

修复：三个主题相关参数改成 **lambda**，在对话框**自己的 composition** 里求值：

`kotlin
themeMode: () -> ThemeMode = { ThemeMode.SYSTEM },
// 内部：setContent { val mode = themeMode(); AppTheme(mode = mode, ...) }
`

因为 controller.settings 是 mutableStateOf，在对话框 composition 里读它就会订阅变化，
主题一变对话框立即重组。

### 第三轮补充实测

| 能力 | 验证方式 | 结果 |
|---|---|---|
| **高 DPI 1.5×** | -Dsun.java2d.uiScale=1.5 | ✅ 对话框 640×330 → **960×495**（精确 1.5 倍） |
| **浮层宿主居中** | 打开命令面板 / 笔记浮层，量中心偏移 | ❌→✅ 修复前偏移 **(530,250)**；修复后 **(0,0)** / (0,15) |
| **浮层关闭复位** | 用 X 关掉笔记浮层→再按 Ctrl+K | ✅ 命令面板仍能弹出（修复前会永久失效） |
| **浮层内容渲染** | 笔记浮层截图 | ✅ 980×720，内容完整（docs/fidelity/overlay_notes_host.png） |

缩放矩阵（实测）：

| 缩放 | 640×330 的对话框实际尺寸 |
|---|---|
| 100% | 640×330 |
| 150% | 960×495 |
| 200% | 1280×660 |

### 第三轮修掉的两个真实缺陷

**① 浮层宿主从不重新居中**
overlayDialog 是在主窗口**完成布局之前**做 setLocationRelativeTo(f) 的，
之后主窗口被移动/改尺寸，弹层就停在旧位置 —— 实测中心偏移 **(530,250) px**。
修复：每次由隐藏变可见时重新 setLocationRelativeTo(shellFrame)。

**② 用 X 关掉浮层后，所有浮层永久失效**
浮层宿主是同一个 JDialog；用户点 X 只是把窗口隐藏，
controller.*Visible 标志仍是 	rue → nyOverlayVisible() 恒为 true →
监视器看不到 alse→true 的跳变 → **之后任何浮层都弹不出来**。
修复：给 JDialog 加 windowClosing → controller.dismissAllOverlays() 复位全部标志。

### 仍未实测的项

| 项 | 原因 |
|---|---|
| **150% 缩放** | 只测了 200%（2x）与 100% |
| **DropDownMenu（ConceptSelectBox）** | 主壳没有引用 ConceptEditor，运行期不可达 |
| **AppOverlays 里那 39 个对话框逐项截图** | 抽查了 notes / settings / import，未逐项 |

## 7. 回归

```
567 通过 / 0 失败
```

---

## 8. 后续建议（未实施，避免无关重构）

1. `AppOverlays` 那个 980×720 的固定尺寸宿主可以考虑改成「按内容自适应尺寸」，
   目前小对话框（如 About）四周会留大片空白。
2. `ConceptSelectBox` 的 360dp `DropdownMenu` 建议做同样的宽度收敛，以备将来接入右栏。
3. 高 DPI 与深色主题的逐项截图矩阵。
