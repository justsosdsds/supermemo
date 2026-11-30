# uElWind 正文显示 + 导航按钮接线报告

时间：2026-11-30 23:17
工程：`F:\Projects\逆向\sm19src`
目标：`TElWind` 显示元素正文（`TIpHtmlPanel`，运行时创建），五个导航按钮可切换元素。

---

## 1. 改了哪些文件、哪些地方

只动了 3 个已有文件（`units/` 下的其他单元、所有 `.lfm` 均未触碰）：

| 文件 | 位置 | 改动 |
| --- | --- | --- |
| `units/uElWind.pas` | 第 7 行 `uses` | 追加 `IpHtml, smcollection, smnav` |
| `units/uElWind.pas` | 类声明尾部（原 1051 行后，`end;` 之前） | 新增 `private` / `public` 段：字段 `FCollection, FContents, FElems, FOrder, FHtml, FCurrentSlot, FRoot, FCollName` + 辅助方法 + `ShowElement/LoadCollection/NavigateTo/CurrentSlot` |
| `units/uElWind.pas` | `FormCreate`（原 1233） | 运行时创建 `TIpHtmlPanel`，`Parent := ScrollBox1`，`Align := alClient`；并置 `ScrollBox1.Visible := True` |
| `units/uElWind.pas` | `FormDestroy`（原 1241） | 释放 `FCollection`、`FHtml` |
| `units/uElWind.pas` | `NavigationButtonClick`（原 2893） | 按 `Sender` 分派 home/parent/prev/next/last 后 **仍调用原 `DispatchAction`** |
| `units/uElWind.pas` | `FirstElement1Click` / `Gotoroot1Click` / `LastElement1Click` / `Nexthierarchyelement1Click` / `Previoushierarchyelement1Click` | 各加一行 `NavigateTo(...)`，同样保留 `DispatchAction` |
| `units/uElWind.pas` | 文件尾部（`initialization` 之前） | 新增 301 行实现：`IsUtf8 / ToUtf8 / BodyToHtml / SlotCount / RootSlot / SlotTypeName / UpdateCaption / LogNav / ShowElement / LoadCollection / NavigateTo` |
| `sm19.lpi` | `RequiredPackages` | `Count="2"` → `"3"`，新增 `<Item3><PackageName Value="TurboPowerIPro"/></Item3>`（FCL/LCL 编号未动） |
| `sm19.lpr` | uses + 启动块 | 加 `SysUtils`；加 `ClickNavButton`、`CmdOpt`、`--open= / --slot= / --click=` 启动钩子 |

新增（不影响工程编译）：
- `tools/shot.ps1` — 启动 → 等窗口 → `PrintWindow` 截图 → 关闭（只关自己起的 PID）
- `tools/dumptree.pas` / `dumptree.exe` — 打印元素树、扁平化顺序、每个槽位四个方向的导航结果
- `shots/*.png` — 六张验证截图
- `sm19nav.log` — 运行时导航轨迹（每行带时间戳，可当证据）

`git status` 确认：`M sm19.lpi`、`M sm19.lpr`、`M units/uElWind.pas`，无 `.lfm` 变更，无 commit。

### 关键实现

`FormCreate`：

```pascal
ScrollBox1.Visible := True;      // .lfm 里是 Visible=False，不改 lfm，运行时打开
PaintBox1.Visible := False;
FHtml := TIpHtmlPanel.Create(Self);
FHtml.Name := 'BodyHtml';
FHtml.Parent := ScrollBox1;      // 挂在现有滚动容器上
FHtml.Align := alClient;
FHtml.BorderStyle := bsNone;
FHtml.DefaultTypeFace := 'Segoe UI';
FHtml.MarginWidth := 8; FHtml.MarginHeight := 6; FHtml.ScrollDist := 32;
```

`ShowElement`：

```pascal
body := FCollection.ElementBodyBySlot(ASlot);   // 槽位版，不碰重复的 TitleId
if Trim(body) = '' then body := '(element at slot N has no text body)';
FHtml.SetHtmlFromStr(BodyToHtml(body));
UpdateCaption;                                   // 'Element Window - EXTEST - slot 2/13 - Topic'
LogNav(...);
```

`BodyToHtml`：文本池里多数正文是纯文本、换行符 `#13#10`，直接丢给 `TIpHtmlPanel` 会被折叠成一行。
所以先判定是否含 `<`（无则当纯文本），纯文本走 `& < >` 转义 + `#10 -> <br>`；含标签则原样，缺 `<html>` 时补壳。
编码方面 `ToUtf8` 先用 `IsUtf8` 判定，非 UTF-8 时 `UTF8Encode` 按系统 ANSI（CP936）转码。

`NavigateTo` 用缓存的 `FContents`（`LoadCollection` 时读一次）+ `FlattenTree` 得到的 `FOrder`：

| kind | 实现 |
| --- | --- |
| `home` | `NavigateToRoot`，失败时退回 `RootSlot`（Contents 里 Parent=0 的槽位） |
| `parent` | `NavigateParent` |
| `prev` | `NavigatePrevInOrder` |
| `next` | `NavigateNextInOrder` |
| `last` | `FOrder[High(FOrder)]`（FlattenTree 末尾） |
| `first` | `FOrder[0]` |

---

## 2. 编译结果

```
> C:\lazarus\lazbuild.exe sm19.lpi
(9015) Linking F:\Projects\逆向\sm19src\sm19.exe
(1008) 3611 lines compiled, 2.9 sec, 2825552 bytes code, 455972 bytes data
(1022) 70 hint(s) issued
```

- **0 error / 0 warning**，只有 5024（参数未用）/5023（uses 里有历史遗留单元未用）两类 Hint。
- `TurboPowerIPro` 只要写进 `<RequiredPackages>` 就能找到（包自身 `UnitOutputDirectory = units/$(TargetCPU)-$(TargetOS)/$(LCLWidgetType)`，即 `C:\lazarus\components\turbopower_ipro\units\x86_64-win64\win32\`），**不需要再手加 `-Fu`**。
- 增量编译可重复：`lazbuild` 第二次起只重编改动单元。

---

## 3. 截图与窗口实际显示内容

截图目录 `shots/`（窗口用 `PrintWindow` 抓，避免被用户正在运行的 SuperMemo 实例遮挡）。

| 截图 | 启动参数 | 标题栏（真实标题） | 正文区实际内容 |
| --- | --- | --- | --- |
| `shots/00-startup-noargs.png` | 无参数（回归：原来的空启动画面） | `Element Window` | `SuperMemo 19 rebuild - no collection loaded.`（无异常弹窗） |
| `shots/01-slot2.png` | `--open=C:\supermemo\systems\EXTEST --slot=2` | `Element Window - EXTEST - slot 2/13 - Topic` | `AAA first paragraph` / `BBB second paragraph` / `CCC third paragraph` 三行 |
| `shots/02-slot2-next.png` | `... --slot=2 --click=next` | `Element Window - EXTEST - slot 3/13 - Topic` | `BBB second paragraph` |
| `shots/03-slot3-prev.png` | `... --slot=3 --click=prev` | `Element Window - EXTEST - slot 2/13 - Topic` | `AAA first paragraph` / `BBB second paragraph` / `CCC third paragraph` |
| `shots/04-slot3-parent.png` | `... --slot=3 --click=parent` | `Element Window - EXTEST - slot 2/13 - Topic` | 同上三行 |
| `shots/05-slot10-home.png` | `... --slot=10 --click=home` | `Element Window - EXTEST - slot 1/13 - Concept` | `(element at slot 1 has no text body)`（根元素本身无正文，`ElementBodyBySlot(1)` 返回 0 字节） |
| `shots/06-slot2-last.png` | `... --slot=2 --click=last` | `Element Window - EXTEST - slot 13/13 - Topic (empty slot)` | `(element at slot 13 has no text body)`（Contents/ElementInfo 里 12、13 是空槽，TitleId = -1） |

`shots/01-slot2.png` 里三个段落分行显示，说明 `#10 -> <br>` 生效（若不处理会挤成一行）。

---

## 4. 导航按钮测试结果

按钮是真实点击：`--click=xxx` 在 `sm19.lpr` 里执行 `ElWind.HomeB.Click` / `ParentB.Click` / `PElementB.Click` / `NElementB.Click` / `EndB.Click`，
走的是 `.lfm` 绑定的 `NavigationButtonClick`，不是直接调导航单元 —— 所以这个测试同时验证了 lfm 事件接线。

从 `sm19nav.log`（原始行，含中文 Reason）：

```
nav next   2 -> 3   kind=first_child  reason=进入第一个子元素
nav prev   3 -> 2   kind=parent       reason=无上一个兄弟，顺序前一个即父元素
nav parent 3 -> 2   kind=parent       reason=
nav home  10 -> 1   kind=root         reason=上溯 2 步到达根（路径 10->7->1）
nav last   2 -> 13  kind=last         reason=
```

| 按钮 | 起点槽位 | 终点槽位 | 正文是否变化 |
| --- | --- | --- | --- |
| `NElementB`（下一个） | 2 | **3** | 是：三行 → `BBB second paragraph` |
| `PElementB`（上一个） | 3 | **2** | 是：`BBB...` → 三行 |
| `ParentB`（父） | 3 | **2** | 是：`BBB...` → 三行 |
| `HomeB`（首/根） | 10 | **1** | 是：`supermemo` → 根（无正文占位提示） |
| `EndB`（末） | 2 | **13** | 是：三行 → 空槽占位提示 |

`EXTEST` 的树（`tools/dumptree_out.txt`）：13 槽，根 = 槽 1（Concept），槽 1 的子为 2、7；槽 2 的子为 3,4,5,6；槽 7 的子为 8..13；`FlattenTree` 顺序恰好 1..13，末尾是空槽 13。

补充：`FirstElement1Click / Gotoroot1Click / LastElement1Click / Nexthierarchyelement1Click / Previoushierarchyelement1Click`（右键菜单项）也接上了对应的 `NavigateTo`，五个按钮的 `DispatchAction` 全部保留原样。

---

## 5. 遇到的问题和怎么解决的

1. **`.lfm` 里 `ScrollBox1.Visible = False`、`PaintBox1.Visible = False`**
   直接 `FHtml.Parent := ScrollBox1` 面板继承不可见，什么都看不到。解决：`FormCreate` 里把 `ScrollBox1.Visible := True`、`PaintBox1.Visible := False`（运行时改，不动 lfm）。第一次截图空白就是这个原因。

2. **五个导航按钮没有各自的 `HomeBClick`**
   `uElWind.lfm` 里 `HomeB/PElementB/ParentB/NElementB/EndB` 的 `OnClick` 全部是 `NavigationButtonClick`。所以不能按任务书里“给 HomeBClick 加 `NavigateTo('home')`”的字面做法，改为在 `NavigationButtonClick` 里按 `Sender` 分派，再保留 `DispatchAction(Sender, 'NavigationButtonClick')`。

3. **正文换行被吃掉**
   文本池正文是 `AAA first paragraph \r\nBBB ...` 纯文本，`TIpHtmlPanel` 当 HTML 解析会把换行折叠成空格，三行变一行。解决：`BodyToHtml` 判定无 `<` 时转义并 `#10 -> <br>`。同时做 UTF-8 校验（非 UTF-8 走 CP936→UTF8），避免中文正文乱码。

4. **GUI 程序里 `WriteLn` 触发 “File not open.” 模态框**
   启动钩子最初带 `WriteLn('demo: ...')`，无控制台的 GUI 程序调用 `WriteLn` 抛 `EInOutError`，被 LCL `TApplication.ShowException` 变成 “File not open. Press OK to ignore and risk data corruption.” 弹窗，挡住界面。解决：删掉 `WriteLn`，轨迹改写到 `sm19nav.log`。

5. **截图抓到了别人的窗口**
   `CopyFromScreen` 抓到的是**用户正在运行的 SuperMemo 19（PID 38796，ABC 集合）**的那一块屏幕，第一版 02 号截图里出现了 `collection: ABC / elements: 9` 的 Element data 面板。解决：改用 `PrintWindow(hwnd, hdc, PW_RENDERFULLCONTENT=2)` 直接取窗口自己的 DC，与被遮挡无关；窗口定位也不再依赖 `Process.MainWindowHandle`（该值恒为 0），改为 `EnumWindows` + PID 过滤 + `class='Window'` + 标题前缀 `Element Window`。

6. **`fpc` 的 `-o` 必须紧贴文件名**：`-o tools\x.exe` 报 `Illegal parameter: -o`，写 `-otools\x.exe` 才对。

7. **PowerShell 5.1 按 ANSI 读 `.ps1`**：脚本里写死 `F:\Projects\逆向\...` 中文路径会被读成乱码（`Start-Process: WorkingDirectory 无效`）。解决：脚本内不用任何中文/绝对路径，靠 `$PSScriptRoot` 推路径。

8. **`EndB` 落到空槽（槽 13）**
   按任务书定义 `EndB = FlattenTree 末尾`，EXTEST 末尾两槽（12、13，TitleId = -1）本身没有正文，所以显示占位提示、标题标注 `(empty slot)`。这是数据事实，不是导航 bug；若要“末个有正文的元素”，把 `last` 改成从 `FOrder` 尾部倒序找第一个 `ElementBodyBySlot <> ''` 的槽即可（一行循环）。

---

## 6. 复现方式

```bat
C:\lazarus\lazbuild.exe F:\Projects\逆向\sm19src\sm19.lpi

rem 正文显示
sm19.exe --open=C:\supermemo\systems\EXTEST --slot=2

rem 导航（真实按钮点击）
sm19.exe --open=C:\supermemo\systems\EXTEST --slot=2 --click=next
sm19.exe --open=C:\supermemo\systems\EXTEST --slot=3 --click=prev
sm19.exe --open=C:\supermemo\systems\EXTEST --slot=3 --click=parent
sm19.exe --open=C:\supermemo\systems\EXTEST --slot=10 --click=home
sm19.exe --open=C:\supermemo\systems\EXTEST --slot=2 --click=last

rem 截图（自带启动/截图/关闭，只动自己起的 PID）
powershell -File F:\Projects\逆向\sm19src\tools\shot.ps1 -ExeArgs "--open=C:\supermemo\systems\EXTEST --slot=2 --click=next" -Out F:\Projects\逆向\sm19src\shots\test.png
```

代码内可直接用的入口：`ElWind.LoadCollection(path)`、`ElWind.ShowElement(slot)`、`ElWind.NavigateTo('next'|'prev'|'parent'|'home'|'last'|'first')`、只读属性 `ElWind.CurrentSlot`。
