# -*- coding: utf-8 -*-
"""Emit MENU_WIRING_REPORT.md (full menu table + wiring notes) from the runtime
dump produced by the app itself (--menutable / --menuselftest)."""
import io
import json

BASE = r'F:\Projects\逆向\sm19src'
rows = json.load(io.open(BASE + r'\work\menu_table.json', encoding='utf-8'))
dump = [l.rstrip('\n') for l in io.open(BASE + r'\work\menu_wiring.txt', encoding='utf-8')
        if l.strip() and not l.startswith('#')]
runtime = {}
for l in dump:
    p, name, tag, en = l.split('|')
    runtime[name] = (p, int(tag), en)
table_md = io.open(BASE + r'\work\menu_table.md', encoding='utf-8').read()
selftest = io.open(BASE + r'\work\menu_selftest.txt', encoding='utf-8').read()

# per top-level menu counts
TAG = {0: 'DispatchAction 占位', 1: '已接线', 2: '运行时补的项', 3: '容器项', 4: '原有真实实现'}
groups = {}
for r in rows:
    top = r['path'].split(' > ')[1]
    g = groups.setdefault(top, {'all': 0, 0: 0, 1: 0, 2: 0, 3: 0, 4: 0})
    g['all'] += 1
    tag = runtime.get(r['name'], (None, 0, None))[1]
    g[tag] = g.get(tag, 0) + 1

out = []
w = out.append

w("""# 主窗口菜单接线报告（uSMMain 五个菜单 / 约 40 个入口）

任务：SuperMemo 19 复刻（Lazarus + Free Pascal）里 `units/uSMMain.pas` 的 393 个
`DispatchAction` 占位事件里，把**主窗口菜单的核心入口**接到真实实现上，其余保持占位；
菜单项要按「有没有打开集合」联动启用/禁用。

改动**只有两个文件**：
* `units/uSMMain.pas`
* `sm19.lpr`（只加钩子：`--mainmenu` / `--menutable` / `--menuselftest` / `--menuclick`，
  以及 `--open` 之后调一次 `SMMain.CollectionOpened`）

`.lfm` 一个字节没动，其他 `units/` 一个字节没动，`C:\\supermemo\\systems\\` 没碰，
用户的 `sm19` PID 38796（`C:\\SuperMemo\\sm19.exe`）一直活着，没有 git commit。

---

## 1. 结论

| 项 | 结果 |
|---|---|
| 编译 | `C:\\lazarus\\lazbuild.exe sm19.lpi` 通过（`Linking sm19.exe`） |
| .lfm 里的菜单项 | **441** 个（`TMainMenu` ×1、10 个顶级项） |
| 接线的菜单项 | **30** 个（.lfm 里原有的）+ **5** 个运行时补的入口（+1 个分隔符） |
| 仍然走 `DispatchAction` | **401** 个（含分隔符、隐藏项） |
| 容器项 | **8** 个（File/Edit/Search/Learn/View/Toolkit/Window/Help，OnClick 清空） |
| 自检 | `--menuselftest` **ALL PASS**（39 条断言 + 306 个占位项全量点击 0 异常） |
| 截图 | `shots/menu_00..13_*.png`（14 张，见第 5.4 节） |

---

## 2. .lfm 实测结构和任务书的差异（**这是第一步的产出**）

任务书的表是按「原版 SuperMemo 19 应该长什么样」写的，实际 `.lfm` 里不是那样。
先解析 `uSMMain.lfm` 拿到「菜单路径 → 变量名」，再按它接线：

| 任务书说的 | .lfm 里的实际位置 | 变量名 | 处理 |
|---|---|---|---|
| File > Open collection | File > &Open collection | `MIOpen` | 接线 |
| File > Close | **不存在**（原版也没有） | — | **运行时补** `FMICloseCollection` |
| Edit > Cut / Copy / Paste | **主菜单里没有**（元素窗口自己的右键菜单里有 `MICut/MICopy`） | — | **运行时补** `FMICutText/FMICopyText/FMIPasteText` |
| Search > Find | Search > &Find elements / Find texts / Find in article / Find selection | `MIFindElements` 等 4 个 | 接线（都开 `TMyFindDlg`） |
| Search > Replace | Search > Search and replace | `MIFindAndReplace` | 接线（开 `TMyReplaceDlg`） |
| Learn > Learn | Learn > Learn | `MILearnAll`（OnClick 是 `MILearnOutstandingClick`） | 接线（开 `TLearnForm`） |
| Learn > Statistics | **Learn 下没有**；Statistics 在 Toolkit > Statistics 和 Window > Statistics | `MIStatistics` / `MIStatistics1` | 接线（两个都开 `TStats`） |
| View > Contents | **View 下没有**；Contents 在 Window > Contents | `MIOpenContents` | 接线（开 `uContents` 的树窗口） |
| View > Browser | View > All / Memorized / Dismissed / Topics / Items | `MIBrowseAll` 等 5 个 | 接线（都开 `TBrowser`） |
| View > Element window | **没有** | — | **运行时补** `FMIElementWindow`（放在 Window 菜单 Contents 后面） |
| Toolkit > Options / Plan / Workload | Toolkit > &Options / &Plan / &Calendar（Calendar 才是 workload） | `MIOptions` / `MIPlan` / `MIWorkload` | 接线 |
| Help > About | Help > &About | `MIAbout` | 接线 |

其它实测到的层级（完整表见第 3 节）：

```text
TopN: File  Edit  Search  Learn  View  Toolkit  Window  Help
      （另有 ElementShortcuts / GlobalShortcuts 两个 Visible=False 的快捷键表）
""")

w('\n### 每个顶级菜单的项数 / 接线数\n\n')
w('| 顶级菜单 | 项数 | 已接线 | 运行时补 | 容器 | 原有真实实现 | 仍占位 |\n')
w('|---|---:|---:|---:|---:|---:|---:|\n')
for top in ['&File', '&Edit', '&Search', '&Learn', '&View', 'Tool&kit', '&Window', '&Help',
            'ElementShortcuts', 'GlobalShortcuts']:
    g = groups.get(top)
    if not g:
        continue
    w('| `%s` | %d | %d | %d | %d | %d | %d |\n' % (
        top, g['all'], g.get(1, 0), g.get(2, 0), g.get(3, 0), g.get(4, 0), g.get(0, 0)))

w("""

---

## 3. 完整菜单表（441 个 .lfm 项 + 6 个运行时补的项）

表是**程序自己生成的**：`sm19.exe --menutable=work/menu_wiring.txt` 遍历
`TheMainMenu` 输出 `路径|变量名|tag|enabled`，再和 `.lfm` 解析出的
`路径|变量名|OnClick` 合并成 Markdown（`tools/merge_menu_table.py`）。
tag 的含义：`1` = 已接线、`2` = 运行时补的项、`3` = 容器项（OnClick 清空）、
`4` = 接线前就有真实实现、`0` = 仍然 `DispatchAction` 占位。

""")

w(table_md)

w("""
---

## 4. 接线是怎么做的

### 4.1 状态只有一个来源：`FMenuRoot`

`TSMMain` 新增私有字段 `FMenuRoot: string`（当前集合根目录，`''` = 没打开集合）、
`FLearnForm`、以及 5 个运行时菜单项引用。所有联动都从它算：

```pascal
procedure TSMMain.SyncMenuState;      // 没集合 -> 依赖集合的项 Enabled := False
procedure TSMMain.CollectionOpened(const ARoot: string);   // 打开后：SetDefaultCollection + SyncMenuState
procedure TSMMain.CloseCollectionRoot;                     // 关闭后：ElWind.Hide + SetDefaultCollection('') + SyncMenuState
```

打开集合顺手做 `SetDefaultCollection(FMenuRoot)`：`smactions.OpenRebuiltForm` 放出来的
89 个重建对话框都按 `CollectionRootFor()` 取数据，这样从菜单开出来的 Contents /
Browser / Statistics 看到的是**当前集合**，不是写死的默认目录。

### 4.2 逐条实现

| 菜单项 | 处理函数 | 实现 |
|---|---|---|
| File > Open collection | `MIOpenClick` | `OpenDialog1`（`ofPathMustExist`，集合就是目录）→ 目录/文件都接受（文件则折成所在目录）→ `LoadCollectionRoot`：`ElWind.LoadCollection(root)` + `Show` + `CollectionOpened(root)` |
| File > Close collection（补） | `MICloseCollectionClick` | `CloseCollectionRoot`：`ElWind` 里的 `TSMCollection` 是私有字段、外部没有 CloseCollection，所以把元素窗口收起 + 标题改成 `Element Window - no collection`，同时清掉默认集合、把依赖集合的菜单项灰掉 |
| File > Exit | `MIExitClick` | `Application.Terminate` |
| Edit > Cut / Copy / Paste（补） | `MICutTextClick` / `MICopyTextClick` / `MIPasteTextClick` | 先看 `Screen.ActiveControl`：是 `TCustomEdit`（TEdit/TMaskEdit/TMemo）就 `CutToClipboard/CopyToClipboard/PasteFromClipboard`；否则 Copy 取 `ElWind.CurrentSelection` 的选中文本写剪贴板（真能用），Cut 给出「正文删除未重建，已复制到剪贴板」，Paste 给出「正文插入未重建」 |
| Search > Find elements / Find texts / Find in article / Find selection | `MIFind*Click` | `OpenRebuiltForm('TMyFindDlg')` |
| Search > Search and replace | `MIFindAndReplaceClick` | `OpenRebuiltForm('TMyReplaceDlg')` |
| Learn > Learn / Stages 1-2-3 | `MILearnOutstandingClick`（Learn 与 Stages>1 共用）/ `MILearnNewClick` / `MILearnDrillClick` | `DoLearn`：复用同一个 `TLearnForm`（Owner=SMMain），`OpenCollection(FMenuRoot)` + `Show` |
| View > All / Memorized / Dismissed / Topics / Items | `MIBrowse*Click` | `OpenRebuiltForm('TBrowser')` |
| Window > Contents | `MIOpenContentsClick` | `uContents.ShowContentsWindow(FMenuRoot)`（**非模态**，拿的是 `sm19.lpr` 里那个全局 `Contents`，落盘后自动刷新） |
| Window/Statistics 与 Toolkit>Statistics>Statistics | `MIStatisticsClick`（两个项共用一个 handler） | `OpenRebuiltForm('TStats')` |
| Window > Element data 与 Toolkit>Statistics>Element data | `MIElementStatisticsClick` | `OpenRebuiltForm('TElDataWind')` |
| Window > Ancestors | `MIAncestorsClick` | `OpenRebuiltForm('TAncestors')` |
| Window > Element window（补） | `MIElementWindowClick` | `ElWind.Show` + `BringToFront` |
| Toolkit > Options | `MIOptionsClick` | `OpenRebuiltForm('TOptions')` |
| Toolkit > Plan | `MIPlanClick` | `OpenRebuiltForm('TPlanDlg')` |
| Toolkit > Calendar（Workload） | `MIWorkloadClick` | `OpenRebuiltForm('TWorkloadForm')` |
| Toolkit > Sleep Chart / Commander / Tasklist / Mercy | `MISleepChartClick` / `MICommanderClick` / `MITasklistClick` / `MIMercyClick` | `OpenRebuiltForm('TSleepForm' / 'TCommanderDlg' / 'TTaskManager' / 'TMercyOptions')` |
| Help > About | `MIAboutClick` | `OpenRebuiltForm('TAboutBox')` |

合计 **30 个 .lfm 项** + **5 个运行时补的入口**。

### 4.3 运行时补的 5 个入口（不改 .lfm）

`BuildMenuExtras`（`FormCreate` 里调用）只 `TMenuItem.Create(Self)` + `Insert`：

| 加在哪 | 变量名 | Caption | 为什么 |
|---|---|---|---|
| File，紧跟 Open collection | `FMICloseCollection` | `C&lose collection` | .lfm 里没有 Close（原版也没有），任务书要求 |
| Edit 最前面 | `FMICutText` / `FMICopyText` / `FMIPasteText` (+`FMIClipboardSep`) | `Cu&t` / `&Copy` / `&Paste` | 主菜单里没有任何文本剪贴板项 |
| Window，紧跟 Contents | `FMIElementWindow` | `&Element window` | .lfm 里没有「把元素窗口叫回来」的入口 |

### 4.4 状态联动（第三步）

| 没有集合时灰掉 | 一直可用 |
|---|---|
| `FMICloseCollection`、`MILearnAll`、`MILearnOutstanding`、`MILearnNew`、`MILearnDrill`、`MIOpenContents`、`MIBrowseAll/Memorized/Topics/Items/Dismissed`、`MIFindElements/Substring/InText/Selection/AndReplace`、`MIStatistics`、`MIStatistics1`、`MIElementStatistics`、`MIElementData1`、`MIAncestors`、`MIPlan`、`MIWorkload`、`MISleepChart`、`MITasklist`、`MIMercy`、`MICommander` | `MIOpen`、`MIOptions`、`MIAbout`、`MIExit`、`FMICutText`/`FMICopyText`/`FMIPasteText` |

`FMIElementWindow.Enabled := ElWind <> nil`（元素窗口建好之前点不到）。
触发点：`FormCreate`、`CollectionOpened`、`CloseCollectionRoot`；另外 `sm19.lpr` 里
`--open=...` 之后会调一次 `SMMain.CollectionOpened(...)`，所以带参数启动时菜单状态也是对的。

### 4.5 顺手修掉的一个真问题：顶级菜单项点不开下拉

`.lfm` 给 8 个顶级菜单项都绑了 `DispatchAction` 占位的 `OnClick`
（`MIFileClick / MIEditClick / MISearchClick / MILearnClick / MIViewClick / MIToolsClick /
MIWindowClick / MIHelpClick`）。实测：**点 File 只弹「Not implemented yet」，下拉菜单根本展不开**
（`shots/_probe_click_F.png` 就是修之前的证据）。

修法（不动 .lfm）：`BuildMenuExtras` 把 8 个容器项的 `OnClick` 清成 `nil`、`Tag` 标成 3，
下拉就正常了。这 8 个 handler 本体没改，仍然是 `DispatchAction` 占位。

---

## 5. 验证

### 5.1 编译

```text
C:\\lazarus\\lazbuild.exe sm19.lpi
(9015) Linking F:\\Projects\\逆向\\sm19src\\sm19.exe
```

### 5.2 自检（`--menuselftest`，退出码 0 = 全过）

```text
""")
w(selftest)
w("""```

（集合用的是 `work/coll/EXTEST_MENU` —— `C:\\supermemo\\systems\\EXTEST` 的副本，
原始集合一个字节没动。）

### 5.3 功能验证（真鼠标 / 真菜单，不是直接调函数）

| 要求 | 怎么验的 | 证据 |
|---|---|---|
| File > Open 能打开集合 | 鼠标点 File → 按 `O` → 真实 `TOpenDialog` 里填 `\\collection.ini` → 点「打开」 | `shots/menu_08/09/10/11_*.png`；日志 `menu: File > Open collection -> …EXTEST_MENU (slot=1)`，元素窗口标题变成 `Element Window - EXTEST_MENU - slot 1/13 - Concept` |
| Learn > Learn 能弹出复习界面 | 鼠标点 File → 右方向键 3 次到 Learn → 按 `L` → Enter | `shots/menu_12_learn_form.png`（`Learn - EXTEST_MENU - card 1/3`，五档评分按钮） |
| View > Contents 能弹出树窗口（实际在 Window 菜单） | 鼠标点 File → 右 6 次到 Window → 按 `C` → Enter | `shots/menu_13_contents_window.png`（`Contents - EXTEST_MENU - 13 slots`，11 live / 13 slots） |
| 其余核心入口都真的开得出窗口 | `--menuclick=MIOptions/MIStatistics/MIFindElements/MIPlan/MIWorkload/MIAbout` + 日志 | 每条都出现 `open <类名>` + `populated <类名>`（见第 4.2 表） |
| 没接线的 350 个点了不能崩 | 自检里把**全部 306 个 tag=0 项**按顺序 `Click` 一遍（`SuppressActions>0` 让 `DispatchAction` 静默返回） | `PASS unwired-sweep 306 个 tag=0 菜单项全部 Click 过，异常 0 个` |
| 没接线的项点了之后的行为 | 抽一个真点（不静音）：`shots/_probe_click_F.png` 里的「Not implemented yet」框就是 `DispatchAction` 的原有行为，没变 |

### 5.4 截图

| 文件 | 内容 |
|---|---|
| `shots/menu_00_main_window.png` | 主窗口（五个菜单 + 工具栏 + 元素窗口），集合已打开 |
| `shots/menu_01_file_open.png` | File 展开：**Open collection / Close collection（新）** / Favorites / … / Exit |
| `shots/menu_02_learn_open.png` | Learn 展开：Learn (Ctrl+L) / Go neural / Stages / Sorting / Postpone / Random / Cut drills |
| `shots/menu_03_view_open.png` | View 展开：Outstanding / Link list / … / Topics / Items / Tasks / … |
| `shots/menu_04_toolkit_open.png` | Toolkit 展开：Commander / Calendar / Sleep Chart / Plan / Mercy / Tasklist / Statistics / … / Options |
| `shots/menu_05_nocollection_file_greyed.png` | 没集合：**Close collection 灰**、Open collection 亮 |
| `shots/menu_06_nocollection_learn_greyed.png` | 没集合：**Learn / Stages 灰** |
| `shots/menu_07_nocollection_window_greyed.png` | 没集合：Window 菜单（Contents / Statistics / Element data / Ancestors 全灰） |
| `shots/menu_08_open_collection_dialog.png` | File > Open collection 弹出的真实文件对话框 |
| `shots/menu_09_open_dialog_typed_path.png` | 对话框里填好集合目录 |
| `shots/menu_10_after_open_collection.png` | 打开之后的元素窗口 |
| `shots/menu_11_file_after_open.png` | 打开之后 File 菜单：**Close collection 变亮** |
| `shots/menu_12_learn_form.png` | Learn > Learn 出来的复习界面 |
| `shots/menu_13_contents_window.png` | Window > Contents 出来的树窗口 |

---

## 6. 遇到的问题（按踩到的顺序）

1. **任务书说的「`OpenRebuiltForm` 按类名打开窗口，已有映射表（options/contents/…）」和代码不符。**
   `smactions.OpenRebuiltForm` 里只有 `GetClass(AClassName)`；`FormMap` 那张表只被
   `DispatchAction → LookupFormName(Caption)` 用来**反查类名**。所以传 `'options'` 一定
   拿不到类、静默 `Exit`（`OpenRebuiltForm` 返回 False，什么都不发生）。
   解决：`TSMMain.RebuiltClassName` 把短键换成类名（`options → TOptions`、
   `statistic → TStats`、`find → TMyFindDlg` …），直接传类名也照收。
2. **8 个顶级菜单项的 `OnClick` 挡住下拉**（见 4.5）。`.lfm` 不能改，所以在
   `BuildMenuExtras` 里清 `OnClick`。
3. **`ElWind` 没有 `CloseCollection`**：`FCollection` 是私有字段，外部拿不到。
   Close collection 只能做到「收起窗口 + 标明没有集合 + 清掉默认集合 + 灰掉菜单」；
   要把集合对象真正释放掉，得在 `uElWind` 里加一个 public `CloseCollection`（不在本次
   改动范围内，见第 7 节）。
4. **`TLearnForm` 挂在 `Application` 名下会在退出时二次 Free**：`Application` 收尾时先
   销毁它，`TSMMain.FormDestroy` 再 `Free` 一次 → LCL finalization 卡死（进程不退出、
   没有窗口、单线程）。解决：改为 `TLearnForm.Create(Self)`（Owner = 主窗口），
   `FormDestroy` 只断引用。
5. **自检把 306 个项全点一遍时卡在 `File > Tools > View report`**：`MIReportClick`
   调的是 `smmain` 里的 `RunExportDemo(Self)`（`smdemo` 的真实实现，会开导出对话框），
   并不是 `DispatchAction` 占位。全工程这样的项只有 2 个
   （`MIReport`、`MIImportText`），标成 `Tag=4` 后自检跳过，报告里也单独列出来。
6. **并行 agent 把工程编坏过一次**：`units/uSpreadPrioritiesDlg.pas` 用了
   `SuppressActions` 但 uses 里缺 `smsettings`，`lazbuild` 在它那里就停，`uSMMain`
   根本没轮到编译。由父 agent 那边补上 `smsettings` 后恢复（`SuppressActions` 是
   `smsettings.pas:24` 的全局变量）。

---

## 7. 还没做 / 建议下一步

* **`ElWind.CloseCollection`**：给 `uElWind` 加一个 public 方法真正释放 `FCollection`、
  清 `FHtml`、把标题复位，`File > Close collection` 就完整了（现在只是「收起」）。
  需要改 `units/uElWind.pas`，超出本次「只改 uSMMain.pas + sm19.lpr」的边界。
* **Edit > Cut 的正文删除**、**Paste 的正文插入**：需要 `uElWind` 暴露「把选中区间替换成
  文本」的入口（`smextract`/`smwrite` 已经有落盘能力，缺的是从 IPRO 面板回到正文的写路径）。
* 其余 401 个占位项（含 Import/Export 二级菜单、ElementShortcuts/GlobalShortcuts 里的
  快捷键表）继续走 `DispatchAction`，点了弹「Not implemented yet」，行为和本次改动前一致。

---

## 8. 复现命令

```powershell
cd F:\\Projects\\逆向\\sm19src
C:\\lazarus\\lazbuild.exe sm19.lpi

# 菜单表 + 自检（退出码 0 = 全过）
.\\sm19.exe --open=work\\coll\\EXTEST_MENU `
    --menutable=work\\menu_wiring.txt `
    --menuselftest=work\\menu_selftest.txt

# 主窗口 + 五个菜单（截图用）
.\\sm19.exe --mainmenu=1 --open=work\\coll\\EXTEST_MENU
#   然后用鼠标点菜单栏；脚本化：python tools\\menu_shots.py all

# 用真实的 TMenuItem.Click 打开某个窗口（模态的会阻塞，方便截图）
.\\sm19.exe --mainmenu=1 --open=work\\coll\\EXTEST_MENU --menuclick=MIOptions --menuclick-delay=1800
```

工具脚本（都在 `tools/`，不属于产品代码）：
`lfm_menus.py`（解析 .lfm 出菜单树）、`merge_menu_table.py`（合成完整表）、
`menu_shots.py`（真鼠标点菜单 + PrintWindow 截图）、`probe_*.py`（定位「点不开下拉」的证据）。
""")

io.open(BASE + r'\MENU_WIRING_REPORT.md', 'w', encoding='utf-8').write(''.join(out))
print('wrote MENU_WIRING_REPORT.md', sum(len(x) for x in out), 'chars')
