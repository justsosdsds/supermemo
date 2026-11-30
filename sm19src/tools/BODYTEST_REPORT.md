# SM19 元素正文显示方案验证报告

工作目录：`F:\Projects\逆向\sm19src`　验证日期：2026-11-30
产物：`tools/uBodyTest.pas`、`tools/bodytest.lpr`、`tools/build_bodytest.cmd`、
`tools/bodytest.exe`、`tools/bin2/bodytest_report.txt`、`tools/bin2/bodytest_shot_*.png`

---

## 1. 结论速览

| 方案 | 组件 | 可用 | 说明 |
|---|---|---|---|
| A | `TMemo` | **可用** | 零依赖，纯文本，HTML 标签原样显示 |
| B-1 | `TEdgeBrowser` (WebView2) | **不可用** | 运行时在（158.0.4370.45），但 **Lazarus 3.0 没有该单元/类** |
| B-2 | `TWebBrowser` (IE/MSHTML) | **不可用** | LCL 3.0 win32 不提供（无 `webbrowser` / `wsbrowser` 单元） |
| B-3 | `ActiveXContainer` + CLSID | 未采用 | `LazActiveX` 只有源码、未编译；且 WebView2 没有官方 ActiveX 控件 |
| C | `TIpHtmlPanel` (Turbopower_ipro) | **可用（选用）** | 纯 Pascal HTML 渲染器，预编译单元已在 `lcl` 同目录，无系统依赖 |

**选用方案 C**：`TIpHtmlPanel`。理由见 §4。

---

## 2. 环境事实（实测，不是推测）

```
Lazarus 3.0            C:\lazarus\lazbuild.exe --version -> 3.0
FPC 3.2.2              C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe
WebView2 运行时         HKLM\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\
                        {F3017226-FE2A-4295-8BDF-00C3A9A7E4C5} pv = 158.0.4370.45
                        C:\Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.4370.45
turbopower_ipro 源码    C:\lazarus\components\turbopower_ipro\
turbopower_ipro 单元    C:\lazarus\components\turbopower_ipro\units\x86_64-win64\win32\
                        （iphtml.ppu / iphtmlparser.ppu / ipcss.ppu / ... 共 19 个 ppu，已编译）
LCL 单元                C:\lazarus\lcl\units\x86_64-win64\  (+\win32)
LazActiveX              C:\lazarus\components\activex\  只有 .pas/.lpk，无 lib\*.ppu（未编译）
```

关键否定证据：

```
Get-ChildItem C:\lazarus\lcl -Recurse -Filter '*edge*'                 -> 空
Get-ChildItem C:\lazarus\lcl -Recurse -Filter '*webview*'              -> 只有 qt5/qt6 的 cbindings
C:\lazarus\lcl\units\x86_64-win64\*.ppu | where Name -match 'web'      -> 只有 lazhelphtml.ppu
C:\lazarus\lcl\units\x86_64-win64\*.ppu | where Name -match 'html|edge' -> 只有 lazhelphtml.ppu
```

即：**这台机器的 Lazarus 3.0 里既没有 `TEdgeBrowser`，也没有 `TWebBrowser`**。
WebView2 运行时装了但没有 Pascal 封装层；要走路子可用第三方封装（WebView4Delphi 之类，支持 FPC/Lazarus）
或升级到自带 Edge 封装的 Lazarus 版本 —— 两者都要引入外部依赖，和"复刻原版、少依赖"的目标相反。

---

## 3. 验证程序的界面与数据流

```
+-----------------------------------------------------------------------+
| 元素: [元素 7 (62 字节) v]   [ ] 左侧剥掉 HTML 标签   [保存截图]        |
+-------------------------------------+---------------------------------+
| 方案 A: TMemo 纯文本                | 方案 C: TIpHtmlPanel (IPRO)     |
| AAA first paragraph                 | 元素 7 正文          <- <h2>    |
| BBB [...] paragraph                 | ------------------------------  |
| CCC third paragraph                 | AAA first paragraph  <- <p>     |
|                                     | BBB [..] paragraph   <- 红色挖空 |
|                                     | CCC third paragraph             |
|                                     | ------------------------------  |
|                                     | 渲染证明: bold italic underline |
|                                     |           colored 中文渲染测试  |
|                                     | 表格 / 项目符号列表             |
+-------------------------------------+---------------------------------+
| 元素 id=7 正文 62 字节 HtmlEngineOk=True HtmlError=""                  |
+-----------------------------------------------------------------------+
```

数据流：`TSMCollection.ElementBody(id)` → 原始正文（`\n` 分行、`[...]` 挖空标记）
→ `TBodyTestForm.ShowIndex` → 左 `TMemo.Text`（原样/可选剥标签）
→ `BodyToHtmlDocEx`（HTML 转义 + `[...]` 包成 `<font color=#B00020><b><u>`）
→ `TIpHtmlPanel.SetHtmlFromStr`。

`AddRawHtmlElement` 用于对照样本（元素 9999）：正文本身就是 HTML，右侧不再转义，
左边照原样显示 `<b>` `<font>` 标签、右边真渲染 —— 这一对截图就是"两种方案差别"的直接证据。

---

## 4. 为什么选 ipro（TIpHtmlPanel）

1. **零安装**：`units\x86_64-win64\win32\*.ppu` 已经在磁盘上，`-Fu` 指过去就能链接，无需 lazbuild 安装包。
2. **零系统依赖**：不依赖 WebView2/IE/Edge 版本，也不依赖运行时目录；拷到没装 Edge 的 Win7/10 一样跑。
3. **组件形态正好对上原版**：`TIpHtmlCustomPanel = class(TCustomPanel)`，**自带垂直滚动条**（`TIpHtmlScrollBar`），
   可以直接替换 `uElWind.pas` 里的 `TScrollBox + TPaintBox` 自绘块，`SetHtmlFromStr` 一行就能吐内容。
   已经实测中文、`<b>/<i>/<u>`、`<font color>`、`<h2>`、`<hr>`、`<table border cellpadding bgcolor>`、`<ul><li>`、
   `<br>`、`<p>` 全部正常。
4. **可交互**：`OnHotURL` / `OnHotClick` / `AllowTextSelect` / `WantTabs` / `DataProvider` 都在，
   后面做超链接跳转、图片组件（`OnImageRequest` 走 `DataProvider`）有现成钩子。

已知短板（做正文显示要留意）：

- 只支持 HTML 4 子集 + 极简 CSS（`ipcss.pas`），`<style>`/flex/grid/现代 CSS 基本无效 → 原版样式表要简化。
- 没有 JavaScript。
- 图片要走 `DataProvider`（`OnImageRequest` 事件）或 `TIpHtmlPanel.Options` 打开显示；集合里的 `<img src>` 需要自己接 `img.dat`。
- 长文档首次布局有一次性开销（块/表格 layouter 是纯 Pascal 计算），超大元素建议分段。
- 字符串按 UTF-8 传（LCL 内部编码），别用 GBK 字节，否则中文乱码。

---

## 5. 编译命令（可复现）

一键脚本：`tools\build_bodytest.cmd`（纯 ASCII，避免 cmd 吃 UTF-8 中文注释）

等价手工命令：

```
cd F:\Projects\逆向\sm19src\tools
C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe -Mobjfpc -Sh -O1 -vw -vn ^
  -Fu"F:\Projects\逆向\sm19src\units" ^
  -Fu"C:\lazarus\components\turbopower_ipro\units\x86_64-win64\win32" ^
  -Fu"C:\lazarus\lcl\units\x86_64-win64" ^
  -Fu"C:\lazarus\lcl\units\x86_64-win64\win32" ^
  -Fu"C:\lazarus\components\lazutils\lib\x86_64-win64" ^
  -FU"F:\Projects\逆向\sm19src\tools\bin2" ^
  bodytest.lpr
```

- 只用 fpc，不需要 `.lpi`/lazbuild；输出 `tools\bodytest.exe`（约 3.7 MB）。
- 编译告警 47 条，全是 `AnsiString`/`UnicodeString` 隐式转换（LCL 属性是 `TTranslateString`），无错误。
- 若要把 ipro 挂进主工程 `sm19.lpi`：在 `RequiredPackages` 里加
  `<PackageName Value="TurboPowerIPro"/>`（或在 IDE 里 Project → Add Package 勾 TurboPowerIPro），
  源 `uses` 加 `IpHtml`。

---

## 6. 运行方式与产物

```
bodytest.exe                                交互窗口（ShowModal，实测进程常驻、响应正常）
bodytest.exe --auto                         自动跑元素 4 / 元素 7 / HTML 样本，出报告后退出
bodytest.exe --collection=PATH --shots=DIR  指定集合与输出目录
```

`--auto` 实测输出（`tools\bin2\bodytest_report.txt`，UTF-8）：

```
[运行期] TIpHtmlPanel 创建: 成功  HtmlError=""
[截图] bodytest_shot_elem4.png  1280x780
[像素] 元素4 右侧面板非白像素: 12747
[截图] bodytest_shot_elem7.png  1280x780
[像素] 元素7 右侧面板非白像素: 12650
  结论: 面板确实渲染出内容（非空白）
[截图] bodytest_shot_htmlsample.png  1280x780
[HTML] 已导出 bodytest_body.html

[结论] 方案 A TMemo ................ 可用
[结论] 方案 B EdgeBrowser/TWebBrowser 不可用（LCL 3.0 无该类；WebView2 运行时版本: 158.0.4370.45）
[结论] 方案 C TIpHtmlPanel .......... 可用
```

"像素"一列是 `TBodyTestForm.PanelInkPixels`：把面板 `PaintTo` 到白底位图后统计非白像素，
1.2 万+ 说明确实是画出来的文字，不是一块空面板。

截图（`tools\bin2\`）：

- `bodytest_shot_elem4.png` —— 元素 4：左 `AAA/BBB second/CCC third`，右同样三段但带标题/分隔线/表格/列表
- `bodytest_shot_elem7.png` —— 元素 7：`BBB [...]` 的挖空在右侧是**红色加粗下划线**，左侧是字面量 `[...]`
- `bodytest_shot_htmlsample.png` —— 对照样本：左侧 `<b>first</b>` 原样可见，右侧是粗体/斜体/彩色

---

## 7. 数据层顺带发现（重要，会影响"看得见正文"的验收）

任务说明里写"`ElementBody(4)`，4 是文章的元素 id"，并期望看到 `BBB [...] paragraph`。
实测 EXTEST 集合里：

```
ElementBody(4) = 63 字节 -> "AAA first paragraph\nBBB second paragraph\nCCC third paragraph"   （无挖空）
ElementBody(7) = 62 字节 -> "AAA first paragraph\nBBB [...] paragraph\nCCC third paragraph"    （有挖空）
元素表里 TitleId=7 出现了两次（slot4 type=1 与 slot8 type=1），TitleId=4 出现在 slot2 type=0
```

即 **带 `[...]` 的是元素 7，不是 4**。所以验证程序把两个 id 都渲染并各存一张图，
报告结论不受这个 id 差异影响。

---

## 8. 如果以后确实想上 WebView2

三条路，按代价排序：

1. **换 ipro**（本报告选择）：零安装、零依赖，样式能力够显示正文+挖空。
2. **LazActiveX + MSHTML**：先 `lazbuild --build-all C:\lazarus\components\activex\LazActiveX.lpk`
   （装到 `C:\lazarus\components\activex\lib\x86_64-win64\`），再用 `TActiveXContainer` 挂 `Shell.Explorer.2`
   （IE11 内核）。能用，但仍是 IE 引擎，且 LaTeX/现代 CSS 一样不行。
3. **WebView2 真内核**：需要第三方封装（WebView4Delphi，支持 FPC/Lazarus）或自带 Edge 封装的 Lazarus 版本；
   代价是引入几十 MB 的封装 + 必需 WebView2 运行时（本机已有 158.0.4370.45）。

---

## 9. 边界确认

- 只新建：`tools/uBodyTest.pas`、`tools/bodytest.lpr`、`tools/build_bodytest.cmd`、本报告、
  `tools/bodytest.exe` 与 `tools/bin2/*` 产物。
- `units/` 下所有文件未改动（`smcollection.pas`、`smcompon.pas`、`uElWind.pas` 等零改动）。
- `C:\supermemo\systems\EXTEST` 只读打开（`TSMCollection.Load` 读 elem.dat/compon.dat），未写入。
- 未启动 SuperMemo，未执行任何 git commit。
