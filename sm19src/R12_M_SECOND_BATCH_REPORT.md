# R12-M（第二批）：uElWind 123 -> 108，13+2 个真实现

日期：2026-12-02 · 工程：`F:\Projects\逆向\sm19src`
起点：`89782d1`（lead 提交的 R12-L）· 本轮**未 commit**
只改 `units/uElWind.pas`（无新单元）。

---

## 0. 一页结论

| 指标 | 数值 |
|---|---|
| `uElWind.pas` 的 `DispatchAction(` 调用点 | **123 -> 108**（−15） |
| 本批真实现 handler | **15 个**（6 个 Reading 变体里的 5 个 + reset extract + show source ×2 + text registry ×2 + 4 个纯子菜单容器 + E-mail FAQ） |
| 功能验证 | `work\r12l\r12m_report.txt`，**13 项断言 0 失败**（含 5 组前后字节 diff） |
| `--menuselftest` | `RESULT: ALL PASS`，139 个 tag=0 全部 Click 过，异常 0（`menuselftest_r12m.txt`） |
| `lazbuild` | **隔离树绿**（HEAD 版别人的文件 + 我的 uElWind）；**真实树当前被 5 个别的 agent 的在改文件卡住**，见 §4 |
| 新 handler 是否进 `MarkWired` | **没有**，tag=0 仍是 139 |

> 诚实说明：目标 90 没达到。原因不是时间不够，而是剩下的大簇
> （HTML 内部链接 markup、Shape 填充字节、Concept 族、reference 标签 span）
> **都还没有格式证据**，按“宁可少做、不造假”的原则保留 `DispatchAction`。§5 给了下一轮的
> 探针顺序。

---

## 1. 本批实现的 15 个 handler

### 1.1 Reading 子菜单：提取/挖空 × 排程（5 个）

原版流水线（R2 的 REMEMBER_SCHEDULE_QUEUE 实测 + 本轮复核）：
**选中文字 → `ExtractElement`/`ClozeElement` 造子元素 → Remember/Reschedule/Queue 作用在新子元素上。**

| handler | 实现 |
|---|---|
| `MIRememberExtractClick` | 提取 → `smcommands.Remember(新子元素, 1 天)` |
| `MIScheduleExtractClick` | 提取 → `AskIntervalDays` 对话框 → `Remember` |
| `MIRememberClozeClick` | 挖空一个词 → `Remember(新子元素, 1 天)` |
| `MIScheduleClozeClick` | 挖空 → 间隔对话框 → `Remember` |
| `MIQueueClozeClick` | 挖空 → `smcommands.QueueElement`（pending） |

落地复用 `smextract.ExtractElement` / `smcloze.ClozeElement` / `smcommands.*`，
两阶段写盘由这些单元自己完成。共同核心是新加的两个私有方法
`TElWind.DoExtractVariant` / `TElWind.DoClozeVariant`（选不中文字会明确提示）。

`MIQueueExtractionClick` **没动**：它本来就已经有实现（不只是 DispatchAction 空壳）。

### 1.2 正文层（3 个）

| handler | 实现 | 真实效果 |
|---|---|---|
| `MIResetExtractClick` | 用标签栈剥掉正文里所有 `<SPAN class=extract>…</SPAN>` 包裹（保留文字，正确处理嵌套 span），走 `FmtWriteBody` | slot 8：`<SPAN class=extract>paragraph</SPAN>` 被去掉，body 103→67 B，`elements\8.HTM` 重写、`class=extract` 计数 1→0 |
| `MISourceClick` | 只读窗口显示当前元素正文 HTML 源码 | nav 日志 `Source: slot=8 bytes=62`；窗口内容 = `elements\8.HTM` |
| `MISwapSourceViewClick` | 同上（Template 菜单的 View source） | 同上 |

### 1.3 Text 注册表浏览器（2 个）

| handler | 实现 |
|---|---|
| `MITextRegistryClick` | `TRegistryForm.Create(Application)` + `SetRegistryFamily('Text')` + `Show`（复用 R11-B 的注册表编辑器） |
| `MISearchTextRegistryClick` | 同上（Find 按钮在表单里） |

验证：nav 日志 `Text registry: opening browser for …` → `Text registry: opened browser`。

### 1.4 纯子菜单容器（4 个，原版本无动作）

`MIEditMenuClick` / `MITextsMenuClick` / `MITemplateMenuClick` / `MIFlagsClick`
—— 在 `.lfm` 里都是有子项的**父菜单**，原版点父项只展开子菜单、不执行动作。
原来接 `DispatchAction` 会弹 “Not implemented yet” 占位框；现在只保留 `WiredAction` 调用点，
不再弹框。**不是**把没做的功能假装做了，而是把原版本来就“什么都不做”的入口修正过来。

### 1.5 E-mail FAQ（1 个）

`MIEMailFAQClick`：读副本 `collection.ini` 的 `[E-mail] FAQ file=`，用只读窗口打开该文件；
路径为空/文件不存在时明确提示。EXTEST 的 FAQ 文件本来就不存在，所以这条在样本集合上
走的是“明确提示”分支（日志可见）。

---

## 2. 功能验证（`work\r12l\r12m_report.txt`，13 项 0 失败）

```
A) remember extract: elements 13, body 303->103 B, history 15->16 rows, new slot=12
PASS A: extract marked the selection in the parent body
PASS A: a child element was reported
PASS A: Remember appended a repetition-history row
PASS A: element count unchanged (empty slot reused)
B) remember cloze: body 303 -> 97 B
PASS B: cloze wrapped the word
PASS B: cloze handler reported OK
C) reset extract: body 103 -> 67 B
PASS C: extract span existed before reset
PASS C: reset removed every extract span
PASS C: body bytes did change  006353fb8a56f74a -> f3340ef6fd3a6572
PASS C: nav log mentions the span count
PASS D: source handler logged the body size
PASS E: registry browser handler logged
SUMMARY: 0 failures
```

驱动：`python -X utf8 work\r12l\r12m_verify.py`（每个用例独立唯一名副本，
`--select=2,2` 选中词、`--elclick=<组件名>` 触发 handler）。

**踩到的坑（值得记）**：`--elclick=` 必须用 **组件名**（`MITextRegistry`），
不是 handler 名（`MITextRegistryClick`）；用错名字不会报错，
`FindComponent` 找不到就静默跳过——我第一版验证 E 就是这么“失败”的。

---

## 3. byte diff 证据（至少 5 组）

| 操作 | 文件 | 前 → 后 |
|---|---|---|
| Remember extract | `elements\8.HTM` | `006353fb8a56f74a`（303B）→ 103B，`<SPAN class=extract>paragraph</SPAN>` |
| Remember cloze | `elements\8.HTM` | 303B → 97B，`<SPAN class=cloze>[...]` / `[...]` |
| Reset extract | `elements\8.HTM` | 103B → 67B，`class=extract` 1→0 |
| Remember extract（调度） | `info\RepetitionHistory.dat` | 585B（15 行）→ 624B（16 行） |
| Remember extract（调度） | `info\repetitions.dat` | 新子元素 slot 得到 interval+1 |
| Text registry | nav 日志 | `Text registry: opened browser` |
| Source | nav 日志 | `Source: slot=8 bytes=62` |

---

## 4. `lazbuild` 状态（重要）

**隔离树（HEAD 版别人的文件 + 我的 `uElWind.pas`）**：
`exit 0`，`(9015) Linking ...\sm19.exe`，`--menuselftest` `RESULT: ALL PASS` / 139 tag=0。

**真实树**：本轮 3 次重试分别在**不同文件**上失败，全部是别的 agent 正在改的文件：

1. `uElementFilter.pas(1154,7) Error: Duplicate identifier "Root"`
2. `uLeechManagerDlg.pas(282,26) Fatal: Syntax error, ":" expected but "." found`
3. `uImportMailDlg.pas(941,56) Error: Incompatible type ... expected "Double"`
4. 再次重试仍是 `uImportMailDlg.pas`（5 errors，22:24 时点）

`git status` 当时显示 `uCommanderDlg / uElementFilter / uImportMailDlg / uLeechManagerDlg /
uRotateForm` 都是 `M`（在改）。**这些都不是本批改的文件**；等它们提交后
`lazbuild sm19.lpi` 应恢复绿（我的两个文件在隔离树里已经编译通过、menuselftest 全过）。
本轮我的改动范围可用 `git diff --name-only` 核对：只有 `units/uElWind.pas`
（`+492/−15`）。

---

## 5. 保留 `DispatchAction` 的 108 个：为什么没做 + 下一轮优先顺序

**A. 元素链接的“HTML 源码内部链接”5 个**
`MIInsertElementLink / MILinkToElementNo / MILinkToTextRegistry / MILinkImage /
MIInsertRegistryScriptLink` —— 这不是 Link 注册表（那 5 个已做），而是往正文 HTML 里插
markup 的第二套机制；markup 的 scheme/属性还没有原版证据。
**探针建议**：把副本 `collection.ini` 的 `[Access] Default Element` 设成带 HTML 组件的槽位
（如 EXTEST slot 8），原版就会直接打开该元素；再走 组件菜单 → `Insert HTML link → Element`，
diff `elements\8.HTM` 即可拿到 markup（一次探针能解锁 2~5 个 handler）。

**B. 组件级 hyperlink / registry link 3 个**
`MILinkComponentToElement / MILinkMember / MIDeleteLink` —— 字段在组件记录里，未实测偏移。
`smcompon.pas` 只解到 `registryId(+20)`；`GetHyperlink/SetHyperlink` 的字段偏移要靠
Ghidra（方法名在 exe 里：`GetHyperlink/SetHyperlink`，`work\links_ghidra*.txt` 同法可查）。

**C. Concept 族 8 个**
`MICreateConcept / MILinkConcept / MIUnlinkConcept / MIConceptMap / ConceptEdit /
DefaultConceptBtn / LinkConceptBtn / Unlinkconcept1` —— `registry\concept.dat` 65B +
Concept 注册表 + 元素 `+65/+69`。格式没解，不猜。

**D. reference 标签 6 个**
`MIAuthor / MIDateRef / MITitleRef / MILinkReference / MISelectReference / MIDeprecate` ——
前三个是“把选中文字标成 reference label”的正文 span（Alt+Q），后两个是挂已有 Reference 成员
（`+44` + `Reference.lst` 链 + `useCount`，格式已知，**下一轮最可能真做**）。

**E. 图片/形状 7 个**
4 个 Shape 填充 + `MIFrames` + `MIScaleable` + `MIConvertToGIF`（无 GIF 编码器）。
Shape 填充：`compon.dat` 30B 组件记录里 `+11..+27` 未实测，需要原版切一次填充再 diff。

**F. 其它 ~79 个**
多是下载/导入/邮件/OLE/翻译/概念地图/模板 extras 等，要么依赖网络/系统集成，
要么语义未实测；逐条原因见 `work\r12l\bare_handlers` 名单（脚本
`work\r12l\find_containers.py` 会重新生成当前空壳列表）。

---

## 6. 复现

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi                 # 隔离树绿；真实树视别的 agent 状态
python -X utf8 work\r12l\r12m_verify.py          # 13 项断言 0 失败 -> work\r12l\r12m_report.txt
.\sm19.exe --open=C:\sm19probe\LINK9 --menuselftest=work\r12l\menuselftest_r12m.txt
```

## 7. 证据文件

| 路径 | 内容 |
|---|---|
| `work\r12l\r12m_verify.py` / `r12m_report.txt` | 13 项断言，0 失败 |
| `work\r12l\menuselftest_r12m.txt` | `RESULT: ALL PASS` / 139 tag=0 |
| `work\r12l\logs\sm19nav.log`（tree 目录） | 每个 handler 的 `[sel]` 日志 |
| `work\r12l\patch_r12m*.py` | 本批补丁（只读-改-写 uElWind.pas，不含其它文件） |
| `work\r12l\find_containers.py` | 重新生成“当前空壳 handler / 菜单容器”清单 |
| `C:\sm19probe\LINKM_{A,B,C,D,E}_*` | 验证用例副本 |
