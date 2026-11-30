# uBrowser：元素浏览器窗口（TStringGrid 填数 / 筛选 / 排序 / 双击跳转）

改动文件（只有这两个）
- `units/uBrowser.pas` — 全部实现
- `sm19.lpr` — 加 `--browser=` 钩子 + `uses smsettings`（供 `--browser-menu=1` 复刻菜单路径）
- 新增（只读验证工具）：`tools/browserexpect.py`、`tools/browserdiff.py`

`.lfm` 一个字节都没动；`uContents.pas`、`uElWind.pas`、`smwrite.pas`、`sm19.lpi` 没碰；没 git commit。

---

## 1. 表格列设计

`BROWSER_COLS = 9`，表头在固定行 0（`FixedRows = 1`，`FixedCols = 0` 让序号列也参与横向滚动）。

| 列号 | 表头 | 宽度 | 内容 | 来源 |
|---|---|---|---|---|
| 0 | 序号 | 54 | FlattenTree 里的位置（1-based） | `smnav.FlattenTree` 的下标 |
| 1 | 类型 | 78 | Topic / Item / Concept | `TSMElement.ElementType`（0/1/4） |
| 2 | 标题 | 620 | 前 60 字，单行化 | `TSMCollection.ElementText(TitleId)` |
| 3 | Reps | 60 | 复习次数 | `ReadSchedInfo(+16 Word)` |
| 4 | Interval | 82 | 间隔天数 | `ReadSchedInfo(+34)`，整数就直接印整数 |
| 5 | AF | 78 | 3 位小数 | `ReadSchedInfo(+28)`，`FormatFloat('0.000')` |
| 6 | Ordinal | 78 | 排序号 | `DecodeOrdinal(Raw[103..108])` |
| 7 | 子元素 | 70 | 直接子元素数 | `smnav.DirectChildren` 链走法（= contents +25） |
| 8 | 子孙 | 60 | 子孙总数 | `smnav.DescendantCountOf`（= contents +21） |

- 空槽（`TitleId < 0`）整行不显示：EXTEST 13 个槽位 → 11 行。
- 数值列右对齐、按元素类型着色（Topic 浅蓝 / Item 浅绿 / Concept 浅紫 / Reps=0 灰字），
  排序所在列加粗。表头行自己画（灰底 + 粗体）。
- 槽位存在 `StringGrid1.Objects[0, Row]`（spec 要求），`FView` 同时留一份兜底。
- 字体在 `FormCreate` 里换成 `Microsoft YaHei UI`：lfm 里的 `System` 是位图字体，中文表头会变方块。

## 2. 截图

- `shots/browser_grid_all.png` — 全部 11 行，树序
- `shots/browser_grid_topics.png` — 点 TopicsBtn 后只剩 7 个 Topic
- `shots/browser_grid_items_reps_desc.png` — Items + Reps 降序（表头 `Reps ▼`）
- `shots/browser_grid_after_selftest.png` — 自测跑完回到全表
- `shots/browser_grid_dblclick_element.png` — 双击后元素窗口跳到 slot 4/13

## 3. 筛选与排序

```pascal
TFilterMode = (fmAll, fmTopics, fmItems, fmMemorized, fmUnmemorized);
```

按钮映射（`FormCreate` 里改接 `OnClick`，.lfm 不动，同时改写 Hint 自解释）：

| 按钮 | 档位 |
|---|---|
| `ToolButton1`（Hint 原本就是 "Leave only items"） | fmItems |
| `TopicsBtn`（"Leave only topics"） | fmTopics |
| `MemorizedButton`（"Leave only memorized"） | fmMemorized |
| `ChildUnselected` | fmUnmemorized |
| `Sources` | fmAll（复位） |

数据流：`FRows`（全部活元素，树序）→ `BuildView`（按档位过滤成 `FView`）→
`SortView`（`TList.Sort` + 比较回调，同值一律按树序 → 两个方向都稳定）→ `FillGrid`。

排序入口（三条都通）：
- 点表头：真正入口是 `StringGrid1MouseDown` 记行号 + `StringGrid1HeaderClick` 判「刚才按的是不是
  表头行」再 `ToggleSort(列)`；再点同一列翻转升/降。
- 菜单：`MIByElementNoClick / MIByRepetitionsClick / MIByTitleClick / MISortByTypeClick /
  MISortByIntervalClick / MISortByAFactorClick / MIByOrdinalClick / MISortByTreeClick` 都接成真排序。
- `SortBtn`：按列循环，转一圈回树序。

## 4. 双击跳转

```pascal
slot := Integer(PtrUInt(StringGrid1.Objects[COL_NO, Row]));   // 兜底 FView[Row-1].Slot
if slot > 0 then ElWind.ShowElement(slot);
```
`EnsureElWindCollection` 在元素窗口还没装集合时（`ElWind.CurrentSlot = 0`）用同一个 root
`ElWind.LoadCollection` 装一次；已有集合就不打断它。
Enter / 空格 与双击同义（`StringGrid1KeyDown`），`GoToElWindElement` 按钮也走同一条 `JumpToSlot`。

## 5. 遇到的问题（都有实测证据）

1. **LCL 的 `OnHeaderClick` 不能当列头排序用**。实测（`sm19runtime.log`）：
   任何一次鼠标**释放**都会触发 `HeaderClick(IsColumn=True, 列号)`，包括点在数据行上。
   于是 `MouseDown` 里排一次 + `OnHeaderClick` 再排一次，一次点击翻两次。
   解法：`MouseDown` 只记 `FMouseCol/FMouseRow`，`OnHeaderClick` 里先判
   `FMouseRow < FixedRows` 才排，其它一律忽略。
2. **`StringGrid1.Row` 不会跟着合成消息走**。`Perform(LM_LBUTTONDOWN)` 之后 `Row` 还是旧行，
   双击取到错元素（实测取到 slot 1 而不是 2）。解法：`MouseDown` 里把 `Row` 对齐到实际按下的
   行，双击优先用 `FMouseRow`。
3. **`Contents[i].ChildCount`（+21）是子孙总数，不是直接子数**。EXTEST 逐槽核对：
   slot 1 的 +21 = 10（子孙 10）、直接子元素只有 2；+25 才是直接子数（= 2）。
   所以「子元素」列用 `smnav.DirectChildren` 的链走法（与 +25 完全一致），
   「子孙」列用 `DescendantCountOf`（与 +21 完全一致），dump 里把 +21 原值一起打出来交叉核对。
4. **`SortByColumnName` 里写了 `name`**：`name` 解析到 `TForm.Name` 属性而不是局部变量
   （我把局部变量改名成 `nm` 时漏了两行），于是 `reps:desc` 被当成 'Browser' → 列名找不到 → 静默不排序。
   已修。
5. **共享工程被另一个 agent 打断**：`uContents.pas` 编译期报 `FCreateSlot` not found，
   `lazbuild` 整个失败（不是我的文件）。等它改完重编即可，我的两次构建都通过了。
6. `{$mode objfpc}` 下类里没写可见性就是 published，所以新字段一律加在 `private` 段末尾、
   `public` 方法放在最后；`TBrowser` 的 132 个原事件一个没删。

## 验证结果

- `C:\lazarus\lazbuild.exe sm19.lpi` → 通过（5007 lines，Linking sm19.exe）
- 自测（`--browser-selftest`，真实鼠标消息驱动按钮/表头/双击）：**24 PASS / 0 FAIL**
  日志：`work/browser_selftest.txt`
- 数据核对：`python tools/browserdiff.py C:\supermemo\systems\EXTEST work\browser_selftest.txt`
  → **11 行全部 OK，mismatches: 0**（类型/Reps/Interval/AF/Ordinal/子元素/子孙/TitleId/标题/序号逐字段比对，
  对照的是独立解码的原始 .dat，不是 Pascal 代码自己算的）
- 菜单路径回归：`--browser-menu=1` 复刻 `OpenRebuiltForm` 的
  `LoadFormFromIni → WireOkButtons → PopulateForm` 三步，跑完表还是 11 行正确数据（不崩）
- 无钩子启动：进程存活、Element Window 正常显示（`shots/…` 另存 `work/app_start_no_hooks.png`）

## 钩子（sm19.lpr）

```
--browser=<集合路径>
--browser-filter=all|topics|items|memorized|unmemorized
--browser-sort=reps[:desc]|interval|af|ordinal|kids|desc|no|type|title|tree
--browser-log=<文件>        # 表格 dump（TAB 分隔，含 slot/titleId/contents+21）
--browser-selftest=<文件>   # 全链路自测
--browser-menu=1            # 走菜单对话框那条路径的前置步骤
--browser-exit=1            # 跑完直接退出（脚本用）
```
