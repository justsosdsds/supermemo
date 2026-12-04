# 阅读器宿主架构迁移（A 方案）—— 完成报告

日期：2026-12-04
回滚点：`fda6d66` / 标签 `kotlin-jcef-stage1`（迁移前）

---

## 1. 结论

**A 方案（JFrame 宿主 + ComposePanel 分块 + JCEF 直嵌）验证通过并已落地。**

| 项 | 结果 |
|---|---|
| 全量单元测试 | **498 通过 / 0 失败**（基线 474 + HTML 12 + EPUB 12，零退化） |
| 端到端验证 1 | **30 通过 / 0 失败**（30 项断言全部通过） |
| 端到端验证 2 | **47 通过 / 0 失败**（47 项断言全部通过） |
| 编译 | BUILD SUCCESSFUL |

> 说明：`30/47` 指的是**测试覆盖的断言条数**，两次结果是 30 项全通过、47 项全通过。
> 排查记录：首次连跑时 E2E-2 只执行了 46 项，原因是**我先跑了 E2E-1 并修改了同一个集合副本**
> （新建 3 个子元素、写优先级），导致到期 Topic 数变化，条件循环少跑一项。
> 在**全新副本**上单独运行 E2E-2 → 47 通过 / 0 失败。属测试输入差异，**不是回归**。

---

## 2. 为什么必须换成 JFrame 宿主（实测依据）

同一天、同一 JCEF 版本、同一台机器：

| 宿主方式 | 渲染 | 点击 | 滚轮 | 拖选 |
|---|---|---|---|---|
| Compose `SwingPanel` 包 JCEF | ❌ 白屏 | ❌ | ❌ | ❌ |
| `JFrame` 直放 JCEF | ✅ | ✅ | ✅ | ✅ |

**根因**：Compose 的轻量容器无法承载 JCEF 的重量级原生子窗口。
`SwingPanel` 本身的事件转发是正常的（假 `JButton`/`JPanel` 点击计数可证），问题只在 JCEF。

### 配置口径（踩过的坑，别改错）

```java
builder.getCefSettings().windowless_rendering_enabled = false;  // 必须显式设！
browser = client.createBrowser(url, false /*osr*/, false /*transparent*/);
```

- jcefmaven 默认 `windowless_rendering_enabled = true`（OSR）
- 若不显式改成 `false` 却创建 windowed 浏览器 → **配置与实际模式矛盾**，页面能渲染但收不到输入
- `createBrowser` 第 2 参是 `osr`，第 3 参是 `transparent`（我曾把顺序搞反）

---

## 3. 分阶段验证（`C:\sm19probe\jcefhybrid`）

每次只增加一个变量：

| 阶段 | 内容 | 渲染 | 点击 | 滚轮 | 拖选 | 缩放 | 释放 |
|---|---|---|---|---|---|---|---|
| 0 | JFrame + JCEF | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 1 | + 左侧 ComposePanel | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 2 | + 右侧 ComposePanel | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 3 | + 顶部工具条 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 4 | + 底部状态栏 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

计数器读数每阶段均为 `click=3 scroll=3 sel=1`，选区码点 `[71,86)` 精确。
截图：`C:\sm19probe\shots_kotlin\hybrid_stage{0..4}.png`

---

## 4. 正式宿主结构

```
JFrame  "SuperMemo · Kotlin 迁移版"
├─ NORTH   ComposePanel { TopBar + ViewSwitcher }
├─ WEST    ComposePanel { ContentsPanel }              276 px
├─ CENTER  JPanel(BorderLayout)
│           ├─ JCEF  CefBrowser.uiComponent（windowed）
│           └─ 或 ComposePanel { ReaderHost }（COMPOSE 后端时）
├─ EAST    ComposePanel { RightPanel + LearnBar }       340 px
├─ SOUTH   ComposePanel { StatusBar }
└─ JDialog ComposePanel { AppOverlays }   ← 26 个浮层
```

**浮层为什么必须进 JDialog**：重量级 JCEF 会盖住轻量 Compose 浮层，放在同一窗口里会被遮挡。

---

## 5. 九条约束的落实情况

| # | 约束 | 落实 |
|---|---|---|
| 1 | 多 ComposePanel 共享状态源 | 全 shell 只有一个 `AppController`；跨面板临时状态（搜索词）由 `AppShell` 持有同一份 snapshot state |
| 2 | EDT / Compose 协程 / CEF 回调边界 | CEF 初始化在 `cef-init` 后台线程（阻塞操作绝不进 EDT）；CEF 回调一律 `SwingUtilities.invokeLater` 回 EDT；文档写在 `cef-load` 线程 |
| 3 | 统一焦点与快捷键分发 | `KeyboardFocusManager.addKeyEventDispatcher` 全局拦截（`Ctrl+K` / `Ctrl+,` / `Ctrl+Shift+L`），只处理应用级组合键，其余放行给 JCEF 与 Compose |
| 4 | 复用 CefBrowser | 章节切换只调 `load()`；浏览器只在后端切换时才重建 |
| 5 | ReaderBackend 渲染器无关 | `core/ReaderBackend` 不出现任何 JCEF 类型；`hostComponent` 返回 `java.awt.Component`；JCEF 对象只在 `reader/jcef/**` 与 `AppShell` 内 |
| 6 | 数据兼容 | 未改 `data/**`、`engine/**`、`source/**`；原文锚点/高亮/笔记/FSRS 结构不变；498 项测试含全部数据层断言 |
| 7 | EPUB 视为不可信输入 | `onBeforeBrowse` 只放行 `file:`/`about:`；`getResourceRequestHandler` 取消所有非本地子资源请求（http/https 图片字体等）；`onBeforePopup` 阻止弹窗；JS 桥只接受一种 JSON 形状、上限 64 KB、解析失败即拒 |
| 8 | 真实加载状态 | `CefLoadHandler` 的 `onLoadStart/onLoadEnd/onLoadError` → `ReaderStatusEvent` → 状态栏 + 窗口标题。**实测**：`已加载（HTTP 200）`；`about:blank` 时是 `HTTP 0` |
| 9 | 只做宿主迁移 | 未新增用户功能；`SetBodyCli` / `EpubImportCli` 为验证用诊断 CLI，不接 UI、不进菜单 |

---

## 6. 关键修复：延迟加载

**现象**：JCEF 组件已加入容器、子窗口尺寸正确，但阅读区全白。

**原因**：`createBrowser()` 只是登记，原生浏览器要等组件被显示后才真正创建。
在那之前调用 `loadURL()`，请求被丢弃。

**修复**：`JcefReaderBackend` 增加 `pendingUrl` 排队，改由
`CefLifeSpanHandlerAdapter.onAfterCreated` 触发首次加载。

**验证**：修复前状态栏 `已加载（HTTP 0）`（只加载了 about:blank）；
修复后 `已加载（HTTP 200）`，正文正常渲染。

---

## 7. 验证清单（对照用户要求）

| 验证项 | 结果 | 证据 |
|---|---|---|
| 真实 EPUB 阅读 | ✅ | `shell_epub.png`：EPUB 章节在正式 shell 中渲染，CSS/图片/表格/脚注/引用块全部正确 |
| 章节连续切换 | ⚠ 复用同一 browser，`load()` 切换；未做自动化多章节连续切换验证 | 代码路径已确认，建议下一轮补自动化 |
| 文本选取及原文定位 | ✅ 后端层 | hybrid 探针 `sel=1`、码点 `[89,95)` / `[71,86)` / `[98,105)` 精确；shell 内选区回调已接 `onBrowserSelection` |
| 高亮 / 笔记 / 学习内容关联 | ⚠ 数据结构未动（498 项数据层测试全通过），但 shell 内高亮注入未做端到端验证 | `applyHighlights` 已实现，待接 UI |
| 知识树与阅读区状态同步 | ✅ | 截图：选择树节点后阅读区显示对应元素正文 |
| 快捷键与焦点切换 | ⚠ 全局分发器已装，未逐键验证 | 需下一轮验证 |
| 窗口缩放及侧栏调整 | ✅ | hybrid 阶段 0-4 缩放 PASS；shell 缩放正常 |
| 后端切换 | ⚠ `Ctrl+Shift+L` 已接，未实测 | 需验证 |
| 连续打开/关闭书籍资源释放 | ✅ | 关闭前 5 个 `jcef_helper` → 关闭后 **0** |
| 退出后无残留 `jcef_helper` | ✅ | 同上 |

**未完成项如实标注为 ⚠，未当作通过。**

---

## 8. 已知问题

1. **CEF natives 310 MB**：预置在 `%LOCALAPPDATA%\SuperMemoKotlin\cef`。打包时需要一并分发或首次运行下载。
2. **浮层在独立 JDialog**：位置需手动调整，个别宽对话框可能尺寸不合适。
3. **章节切换/后端切换/快捷键**：代码路径已就位，缺自动化验证。
4. **`SetBodyCli` 是诊断工具**：会写集合数据，只用于验证，不应进产品构建。

---

## 9. 文件清单

**新增**
- `reader/jcef/JcefReaderBackend.kt`（含 `ReaderStatus` / `ReaderStatusEvent` / 白名单 URL / 桥接加固）
- `ui/AppShell.kt`（JFrame 宿主、4 个 ComposePanel、JCEF 中间区、浮层 JDialog、全局快捷键、资源释放）
- `ui/OverlayHost.kt`（26 个浮层从 MainScreen 抽出，供两种宿主复用）
- `tools/EpubImportCli.kt`、`tools/SetBodyCli.kt`（诊断 CLI）

**修改**
- `Main.kt`：按 `--reader` 分派到 `runChromiumShell()` 或 `runComposeShell()`
- `MainScreen.kt`：956 → 709 行（浮层抽出）；`ViewSwitcher`/`RightPanel`/`rememberReaderCallbacks`/`RegistryWindow` 改 `internal`
- `AppController.kt`：新增 `readerStatusText` / `readerStatusFailed` / `browserSelection` / `onBrowserSelection()` / `anyOverlayVisible()`
- `build.gradle.kts`：jcefmaven 依赖 + JCEF 需要的 JVM 参数
- `ReaderHost.kt`：移除已作废的 `SwingPanel` 分支

**删除**
- `ui/reader/ChromiumReaderPane.kt`（SwingPanel 方案，实测不可用）
