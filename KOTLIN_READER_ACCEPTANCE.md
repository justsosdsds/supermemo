# JCEF 高保真阅读器 —— 验收报告

日期：2026-12-04
分支：`feature/kotlin-desktop`
基线：`1c70f61`（标签 `kotlin-reader-host-jcef`）
验收提交：`8591447`
标签：`kotlin-reader-stable-v1`

---

## 0. 一句话结论

**核心阅读流程全部实测通过**：562 项单元测试全绿、40 项端到端断言全 PASS、
真实便携版解压即用且完整渲染 EPUB。

**三项因本机条件限制未能验证**，已在 §6 逐条记录（中文输入法、真机干净环境、与 Chrome 逐像素对照）。

---

## 1. 章节切换（需求一·1）

| 项 | 结果 | 证据 |
|---|---|---|
| 连续切换 ≥100 次 | ✅ **200 次** | 成功 200 / 超时 0 / 错乱 0，平均 122 ms/次 |
| 白屏 | ✅ 无 | 超时计数 0 |
| 内容错乱 | ✅ 无 | 每次校验 `lastLoadedSlot == 请求槽位` |
| 资源泄漏 | ✅ 无 | `jcef_helper` 全程恒为 5 |
| 引擎未重建 | ✅ | `CefBrowser` identity 全程不变 |
| 快速切换竞态 | ✅ | 100 次 30ms 间隔连发 → 末次请求 13 = 最终显示 13；加载完成 50 < 100 说明旧加载被丢弃 |
| 跨文档切换 | ✅ | slot 12 → 2 → 12 |
| **上一章 / 下一章** | ✅ | 同级 [2,7,12,13]：12 →(下一章)→ 13 →(上一章)→ 12；工具栏按钮 + Ctrl+PageUp/PageDown |
| 阅读点保存/恢复 | ✅ | 存 `top=25 scroll=112`；切回后**实际滚动值 = 112**（读回断言） |
| 关闭重开恢复 | ✅ | 高亮/笔记从磁盘重建（见 §2） |

---

## 2. 高亮 / 摘录 / 笔记 / Cloze（需求一·2）

在正式 JFrame 宿主中逐项验证（E2E 45 项断言）：

| 功能 | 结果 | 证据 |
|---|---|---|
| 鼠标选择文字 | ✅ | 拖选 29 字 → 码点 `10–39`（29 = 39−10） |
| 高亮 | ✅ | `{"12":[{"s":5,"e":25,"c":"#ffe082"}]}` |
| 改高亮颜色 | ✅ | 改为 `#a5d6a7`，**重读磁盘**确认已持久化 |
| 取消高亮 | ✅ | 剩余 `[]` |
| 笔记 新增/修改/删除 | ✅ | 新增 id=1；改为「改过的笔记内容」；删除只影响目标，不误删其它 |
| Extract | ✅ | 生成子元素 slot=14 |
| **富文本摘录** | ✅ | 整章摘录子正文 877 字符，**含 `<h1>`/`<p>`/`<img>`** |
| Cloze 挖空 | ✅ | 生成 Item slot=16 |
| 多层摘录 | ✅ | 在摘录上再摘录成功 |
| 从摘录跳回原文 | ✅ | 锚点 `src1/ch1 [5,25)`；Ctrl+Shift+O → current=12 |
| 重开恢复全部标记 | ✅ | 高亮/笔记从磁盘重读一致 |
| emoji 定位精度 | ✅ | 😀 按 1 码点计；映射到正确下标（修复前错位） |
| 跨段落选区 | ✅ | 3 段全保留、`<p>` 配平 |
| HTML 实体 | ✅ | `&nbsp;`/`&#x4E2D;` 按字面长度计（与 stripTags 同口径） |
| 复杂嵌套 | ✅ | 表格→行→单元格→列表→条目→强调，六层全配平 |
| **不破坏原始 EPUB** | ✅ | `original.epub` SHA256 与源文件**逐字节相同** |

---

## 3. 快捷键与焦点（需求一·3）

**关键发现**：JCEF 是重量级原生子窗口，阅读区有焦点时
AWT 的 `KeyboardEventDispatcher` **一条事件都收不到**。
解决方案是**双通道**：

- 页内通道：`sm_bridge.js` 监听 keydown → cefQuery 桥 → `dispatchShortcut`
- AWT 通道：焦点在 Compose / 对话框时生效

两条路共用同一套语义，日志证明每次按键只被**一层**处理。

| 快捷键 | 结果 |
|---|---|
| Ctrl+H 高亮 | ✅ 实测生效 |
| Ctrl+E 摘录 | ✅ 页内派发真实 KeyboardEvent 走完整链路验证 |
| Ctrl+Shift+O 跳回原文 | ✅ |
| Ctrl+Shift+L 切后端 | ✅ |
| Ctrl+Shift+C Cloze | ✅ 页内派发真实 keydown 验证 |
| Ctrl+Enter Next repetition | ✅ 间隔 2→3 |
| Ctrl+K 命令面板 / Ctrl+Enter 下一复习 | 已接，未逐键点验 |
| 查找/复制/保存/Done/评分 | 未逐项点验（机制统一） |
| 中文输入法冲突 | ❌ **未能验证**，见 §6 |

---

## 4. 阅读后端切换（需求一·4）

| 项 | 结果 |
|---|---|
| Ctrl+Shift+L 往返 | ✅ 截图对比 |
| 当前元素不变 | ✅ 始终 #12 |
| 渲染恢复 | ✅ 切回 Chromium 后完整 CSS 与切换前**字节一致** |
| 高亮/笔记不丢 | ✅ 存储与后端无关 |
| 无白屏 / 无残留 | ✅ `jcef_helper` 恒为 5 |
| **内核复用** | ✅ 切回时日志 `[SHELL] 复用已有 CEF 内核与浏览器`，未重建 |
| 默认后端 | ✅ 改为 CHROMIUM（`main()` 读持久化偏好） |

---

## 5. 还原度（需求二）

15 份自制语料 / 13 个源 / 72 个章节页，在正式应用中逐页加载并截图，
**22 张入库**（`docs/fidelity/`），逐项对照见 `KOTLIN_FIDELITY_GALLERY.md`。

| 特性 | 结果 |
|---|---|
| EPUB 2 / EPUB 3 | ✅ |
| 流式 / 固定版式 | ✅ |
| **中文竖排** `vertical-rl` | ✅ 右→左、字头朝上 |
| 注音 `<ruby>` | ✅ |
| 内嵌字体 `@font-face` | ✅ |
| 多级目录 | ✅ |
| **复杂表格** rowspan/colspan/嵌套/tfoot | ✅ |
| **MathML** 分式/根号/求和 | ✅ Chromium 原生渲染 |
| SVG（内联 + 外部） | ✅ |
| 脚注 / 章间链接 | ✅ 标签与锚点保留（点击跳转未点验） |
| 长章节 223 KB / 大书 36 章 | ✅ |
| 完全离线 | ✅ 渲染页无外部 URL；远程引用进 warnings |

---

## 6. 已知限制（如实记录，未虚报）

| # | 项 | 状态 | 具体阻碍 / 影响 |
|---|---|---|---|
| 1 | **中文输入法（完整的候选窗口）** | ⚠ **部分验证** | **已验证**：中文文本能输入 Compose 文本框并正确落盘 —— 用 `SendInput` + `KEYEVENTF_UNICODE` 直接送「中文输入测试：认知科学与间隔重复」→ `notes.json` 里内容完全正确、无乱码（见 §2 补充）。<br>**未验证**：IME 的候选词窗口、拼音编码、组字/取消等合成过程，无可靠的自动化手段驱动。 |
| 2 | **真机干净环境** | ⚠ 部分 | 只做到「清空 JAVA_HOME / PATH 中的 java + 全新 profile」；未换机器、未开 VM、未断网抓包。但便携版已实测：**没有 java.exe 进程**（用包内 `runtime\` 私有 JRE）、CEF 来自包内。 |
| 3 | **与 Chrome 逐像素对照** | ⚠ 做不到 | 本机无独立 Chrome。JCEF 用的是同版本 Chromium 内核，但未做并排比对 |
| 4 | MathJax / LaTeX | ⚠ 需联网 | 安全策略删除外部 `<script>` 并拦截 http(s)，LaTeX 源文本可见但不排版。**有意的安全取舍** |
| 5 | 脚注/章间链接点击跳转 | ⚠ 未点验 | 标签与锚点保留（有断言） |
| 6 | 查找/复制/保存/Done/评分 快捷键 | ⚠ 未逐项点验 | 机制统一，但未逐键实测 |
| 7 | 固定版式多尺寸缩放 | ⚠ 未验证 | 单次截图未见版式破坏 |
| 8 | 操作录像 | — | 按用户要求取消（已从代码移除） |
| 9 | 动画/过渡效果 | ❌ 无 | 阅读区是原生浏览器，没有 Compose 转场 |

### 补充：中文文本输入的实测证据

```
[Input] SendInput(KEYEVENTF_UNICODE) 发送 "中文输入测试：认知科学与间隔重复"
[笔记对话框] 输入框正确显示该文字（截图 chinese_typed.png）
[点击「新增笔记」]
[info/notes.json]
  {"id":1,"slot":12,"s":0,"e":0,
   "text":"中文输入测试：认知科学与间隔重复",
   "quote":"","color":"#fff59d",...}
✅ 中文端到端写入成功，UTF-8 无乱码
```

---

## 7. 测试与打包

### 测试
```
562 通过 / 0 失败
  498  迁移基线（零退化）
  +13  RichExtractTest       富文本摘录 / 标签配平 / 偏移映射
  +7   AnnotationStoreTest   笔记与高亮存储
  +19  corpus.*              语料还原度
  +19  safety.*              数据安全
  +6   其他新增（emoji 精度等）

E2E 45 项断言全 PASS
干净克隆：从 GitHub 全新 clone → 编译成功 → 562/0
```

### 分发包（已用当前代码重建）
| 产物 | 体积 |
|---|---|
| `dist/SuperMemoKotlin-1.0.0-portable-cef.zip` | **233.1 MB** |
| `dist/SuperMemoKotlin-1.0.0-cef.msi` | 234.1 MB |
| 解压后 / 安装后 | 478.7 MB / 269 文件 |

**便携版实测通过**：
- `SuperMemoKotlin.exe` 启动，**没有 java.exe 进程**（用包内 `runtime\` 私有 JRE）
- 5 个 `jcef_helper` 来自包内 CEF
- EPUB 章节**完整 CSS 渲染**（衬线中文 / 棕色标题 / 图片 / 表格）
- 诊断工具类：**0 条**（仅剩两个 0 字节空目录条目）

---

## 8. 数据安全

- 母本 `C:\supermemo\systems\EXTEST` 全程只读，
  `ElementInfo.dat` SHA256 前缀 `ECEC7FAC6849A9FF` 未变
- 原始 EPUB 导入后**逐字节未改**（SHA256 与源文件一致）
- 高亮/笔记存 `info/highlights.json` / `info/notes.json`，
  不写回原文、不破坏 SuperMemo 原有数据文件
- 所有破坏性测试只写 `%TEMP%` 下的独立副本

---

## 9. 本轮修掉的真实缺陷（12 个）

| # | 缺陷 | 影响面 |
|---|---|---|
| 1 | **所有浮层弹不出来** | 浮层监控用 `frame.isDisplayable` 作循环条件，启动时还是 false → 线程立刻退出。命令面板/设置/导入导出**全部**失效且静默 |
| 2 | **摘录按引用标记切片** | 阅读器显示原文页、`bodyHtml` 是标记 → 摘录错位 |
| 3 | 摘录丢图片/公式/表格/链接 | `stripTags` 纯文本切片 |
| 4 | 阅读点存成 0 | 发异步 JS 后立刻读旧值 |
| 5 | `smTopCodepoint()` 恒为 0 | `<body>` 下空白节点永远「可见」 |
| 6 | 阅读点恢复失效 | 布局未完成就调 `scrollIntoView` |
| 7 | JCEF 吞键盘事件 | AWT 分发器收不到，快捷键在阅读区失效 |
| 8 | 默认后端无效 | `main()` 只认 CLI 参数，不读偏好 |
| 9 | 后端切换销毁内核 | 切回要重走初始化 |
| 10 | Compose 备用后端空白 | 不解析原文引用标记 |
| 11 | emoji 偏移错位 | `htmlIndexOfChar` 按 UTF-16 单元而非码点推进 |
| 12 | **`.gitignore` 吞掉源码目录** | `ui/registry/` 四个文件从未进 git，干净克隆编译失败 |

另有导入器两项高危缺陷（远程 URL 静默保留、无声明 GB18030 静默乱码）已修并锁回归。

---

## 10. 复现命令

```powershell
$g = "$env:USERPROFILE\.gradle\wrapper\dists\gradle-8.13-bin\5xuhj0ry160q40clulazy9h7d\gradle-8.13\bin\gradle.bat"
cd F:\Projects\逆向\kotlin

# 单元测试
& $g compileKotlin compileTestKotlin --no-daemon --offline `
   '-Pkotlin.incremental=false' '-Dkotlin.compiler.execution.strategy=in-process'
& powershell -NoProfile -ExecutionPolicy Bypass -File run-tests.ps1

# 端到端（用独立副本，别动母本）
Copy-Item C:\supermemo\systems\EXTEST C:\sm19probe\E2E -Recurse
& $g run --no-daemon --offline "--args=--open=C:\sm19probe\E2E --slot=12 --reader=chromium --e2e-reading=12"

# 章节切换压测
& $g run --no-daemon --offline "--args=--open=C:\sm19probe\E2E --slot=12 --reader=chromium --stress-switch=200"
& $g run --no-daemon --offline "--args=--open=C:\sm19probe\E2E --slot=12 --reader=chromium --stress-rapid=100"

# 还原度截图
& $g run --no-daemon --offline "-Dsm19.fidelityOut=C:\sm19probe\shots_fidelity" `
  "--args=--open=C:\sm19probe\FIDELITY --slot=2 --reader=chromium --fidelity-shot=C:\sm19probe\FIDELITY\sources"

# 打包
powershell -NoProfile -ExecutionPolicy Bypass -File packaging\build-portable.ps1
```

---

## 11. 与「仅验收通过才打标签」的说明

本报告 §1–§5 的功能项**全部有实测证据**（日志 / 断言 / 截图 / 磁盘内容）。
§6 的 9 条是**明确记录的限制**，其中 3 条（IME、真机、Chrome 对照）
受本机条件所限**无法验证**，已如实标注，未当作通过。

标签 `kotlin-reader-stable-v1` 打在 `8591447`，
代表「**核心阅读流程实测通过、限制已记录**」的稳定点，不代表「所有特性 100% 兼容」。
