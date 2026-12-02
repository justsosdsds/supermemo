# R8B：references（来源导航）组实现报告

日期：2026-12-02 · 工程：`F:\Projects\逆向\sm19src` · 基线 `d669b1e`
范围：`uElWind.pas` 的 references 组（14 个 handler）中**真实现 4 个核心**，
业务逻辑全部放新单元 `units/smrefs.pas`。图片组（`smimage.pas`）按指令本轮不做。

---

## 1. 结论（一页）

| 指标 | 数值 |
|---|---|
| `uElWind.pas` 的 `DispatchAction(` 调用点 | **158 → 154**（其中 1 处是 `WiredAction` 自身） |
| 真实现的 handler | **4 个**：`MIShowReferencesClick` / `MIAddReferenceClick` / `MIEditReferenceClick` / `MIDeleteReferenceClick` |
| 新单元 | `units/smrefs.pas`（约 1500 行 / 50 KB），**已被 uElWind 的 implementation uses 引用并编译通过** |
| `uElWind.pas` 的 diff | **+40 / −4**（4 个 handler 转发 + 1 行 uses，没有一行业务逻辑） |
| `lazbuild sm19.lpi` | exit 0，`(9015) Linking ...\sm19.exe`，`(1008) 412 lines compiled` |
| `--menuselftest` | `RESULT: ALL PASS`，`139 个 tag=0 菜单项全部 Click 过，异常 0 个`（≥139 ✓） |
| 功能验证 | **40 / 40 项断言通过**（建 11 + 改 7 + 删 12 + 4 组文件级变化集合 + 6 其他） |
| 原版交叉验证 | 原版打开我们写了引用的副本：**元素标题读出了我们写的 Text 成员**，且原版**没有修复/改写**我们写的 10 个文件中的任何一个 |

> 没有进入 `MarkWired`（新接的 4 个 handler 仍是 tag=0），所以 `--menuselftest`
> 的 `unwired-sweep` 会把它们也点一遍（`SuppressActions > 0` 守卫让它们静默通过）。

---

## 2. 实现的 4 个 handler

| handler | 语义 | 真实效果 |
|---|---|---|
| `MIShowReferencesClick` | 只读显示元素引用 | 读 `+44` → `reference.dat` 32B 记录 → 7 个 Text 成员号 → 从 `Text.rtx` 取文本；弹只读窗口列七项（同时给出 `+0..+0x1C` 原始字段表）。没引用时明确提示「元素 N 没有引用（+44 = 0）」 |
| `MIAddReferenceClick` | 新建引用 | 建 Text 成员（**注册两次**）+ Reference 族四件套 + `reference.dat` 32B + 元素 `+44`/`+2`，**10 个文件两阶段落盘** |
| `MIEditReferenceClick` | 改引用 | 照抄原版两个怪癖：**替换元素标题**；二次 Edit **只动 Text 族 + `reference.dat` + `ElementInfo+2`**，`Reference.rtx/.mem/.lst/.ptr` 一个字节不动 |
| `MIDeleteReferenceClick` | 删引用 | 先弹 `Do you want to delete element's references?`，然后按 **5 文件写入集合**落盘（见 §4.4） |

每个 handler 的形状（和前面几轮定下的规矩一致）：

```pascal
procedure TElWind.MIAddReferenceClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIAddReferenceClick');
    Exit;
  end;
  if RefAddReference(Self, FCollection, FCurrentSlot, 'MIAddReferenceClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MIAddReferenceClick');
end;
```

---

## 3. `units/smrefs.pas` 的结构

```
路径与选项        RefPaths / RefOpt / RefSilent / RefLog（--auto-reflog=，不与 smelwindedit 抢文件）
字节工具          RefGetI32 / RefPutI32 / RefConcat / RefInsertBytes / RefSingleLine
读                RefLoad（10 个文件）/ RefDeepCopy / RefReadInfo
元素记录          RefElementTitleId(+2) / RefElementRefNo(+44) / RefSet*
注册表写入        RefAddMemberN（参数化 UseCount 与 linkType，Text/Reference 两族共用）
墓碑              RefTombstone（use/linkType/off/lst 清零，rtxLength 保留，rtx 该段填 0x02）
引用计数          RefDropTextUse（use-1；到 0 就墓碑；链头是本槽位时只挪 mem 的 lstRelated）
提交              RefCommit + RefAddWrite（**只写字节真的变了的文件**，两阶段 smextract.CommitFiles）
七项字段          RefBuildText / RefParseText / RefFieldsToMemo
界面              RefShowMemo（只读）/ RefAskMemo（编辑）/ RefConfirmDelete
对外              RefShowReferences / RefAddReference / RefEditReference / RefDeleteReference / RefCitationText / RefSelfTest
```

所有写操作都是「先在内存里算完 → 校验 → `CommitFiles` 两阶段（`.tmp` → rename）」，
校验失败时 `var` 参数一个字节都不动。

---

## 4. 逐字节证据（建 → 读 → 改 → 删）

复现：`python -X utf8 work\r8b_refs.py`
副本：`C:\sm19probe\R8B_REF`（`EXTEST` 的唯一名副本 + `R8B_REF.Kno`）
完整日志：`work\r8b\r8b_report.txt`、每步 exe 日志 `work\r8b\logs\*.refs.log`

### 4.1 基线（建之前）

```
info\ElementInfo.dat    1534  (13 条记录；slot7: type=0 title=15 +44=0)
registry\Reference.*       0  四个 0 字节文件
registry\reference.dat    不存在
registry\Text.mem        480  (16 条)
registry\Text.lst        384  (48 节点)
registry\Text.ptr         64  (16 个成员号)
```

### 4.2 建（`--elclick=MIAddReference --auto-reftext="Title: TITLE-ONE Author: ..."`）

文件级 diff（10 个文件全变）：

```
info\ElementInfo.dat      1534 -> 1534   CHANGED   (+44 0->1, +2 15->17)
registry\Reference.mem       0 ->   30   CHANGED
registry\Reference.rtx       0 ->  129   CHANGED
registry\Reference.lst       0 ->    8   CHANGED
registry\Reference.ptr       0 ->    4   CHANGED
registry\reference.dat     MISS ->   32  CHANGED
registry\Text.mem          480 ->  510   CHANGED
registry\Text.rtx         3263 -> 3392   CHANGED
registry\Text.lst          384 ->  400   CHANGED
registry\Text.ptr           64 ->   68   CHANGED
```

逐字段（全部断言 PASS）：

```
Reference.mem  rec1: use=1 linkType=0 off=1 len=129 lst=1 slot=0 unk=0
Reference.rtx  129B: "Title: TITLE-ONE Author: AUTHOR-ONE Date: DATE-ONE
                      Source: SOURCE-ONE E-mail: EMAIL-ONE Link: LINK-ONE
                      Comment: COMMENT-ONE" \x00 \x01\x00\x00\x00 \x01
Reference.lst  node1 = (7, 0)          ← 元素槽位 7
Reference.ptr  [1]
reference.dat  rec1 = [0, 17, 0, 0, 0, 0, 0, 0]   ← +0=0，+4=Text 17
Text.mem       T17: use=2 linkType=3 off=3264 len=129 lst=50
               旧标题 T15: use=0 linkType=0 off=0 len=71 lst=0（墓碑，len 保留）
Text.lst       node49=(7,0) node50=(7,49)  ⇒ 从 50 出发链 = [7, 7]
Text.ptr       [..., 17, 8, 14]（按排序键插入）
元素记录       slot7: +2=17、+44=1
```

**关键修正点 1 证实**：`reference.dat+4 = Text 17 -> use=2 chain=[7, 7]`
（引用文本作为元素标题在 Text 注册表里**注册两次**，与 R3 证据里 T18 的
`use=2 lst=52 / node52=(7,51) -> node51=(7,0)` 完全同构）。

### 4.3 读（`--elclick=MIShowReferences`）

```
[MIShowReferencesClick] slot=7 result=True
  msg=引用 #1：titleTextId=17 Title="Title: TITLE-ONE Author: AUTHOR-ONE ..."
```

弹窗内容（静默模式只写日志）把七项拆开显示：`Title: TITLE-ONE / Author: AUTHOR-ONE /
Date: DATE-ONE / Source: SOURCE-ONE / E-mail: EMAIL-ONE / Link: LINK-ONE /
Comment: COMMENT-ONE`——与写入的七个值逐项一致。

### 4.4 改（二次 Edit：只动 Text + reference.dat）

```
info\ElementInfo.dat      1534 -> 1534   CHANGED   (+2 17->18，+44 仍 1)
registry\Reference.mem      30 ->   30   SAME
registry\Reference.rtx     129 ->  129   SAME
registry\Reference.lst       8 ->    8   SAME
registry\Reference.ptr       4 ->    4   SAME
registry\reference.dat      32 ->   32   CHANGED   (+4: 17 -> 18)
registry\Text.mem          510 ->  540   CHANGED   (T18 新增 use=2；T17 use 2->1 lst 50->49)
registry\Text.rtx         3392 -> 3479   CHANGED   (+87 = 81 字节文本 + 6)
registry\Text.lst          400 ->  416   CHANGED   (+2 节点)
registry\Text.ptr           68 ->   72   CHANGED   (+成员 18)
```

「Reference 族一个字节没动」是**哈希级**相同（diff 显示 SAME，且 `RefAddWrite`
根本不会把没变的文件写下去，连 mtime 都不动）。

### 4.5 删（`--elclick=MIDeleteReference --auto-refyes=1`）

```
info\ElementInfo.dat      1534 -> 1534   CHANGED   (+44 1->0；+2 仍 18)
registry\Reference.mem      30 ->   30   CHANGED   rec1: use=0 off=0 len=129 lst=0
registry\Reference.rtx     129 ->  129   CHANGED   整段 129 字节 = 0x02 × 129
registry\Reference.lst       8 ->    8   SAME
registry\Reference.ptr       4 ->    0   CHANGED   (移除成员号)
registry\reference.dat      32 ->   32   SAME
registry\Text.mem          540 ->  540   CHANGED   (T18 use 2->1，lst 52->51)
registry\Text.rtx         3479 -> 3479   SAME
registry\Text.lst          416 ->  416   SAME
registry\Text.ptr           72 ->   72   SAME
```

**关键修正点 2 证实**：`Reference.rtx` 该段是**连续 `0x02`**（129 字节全 0x02），
`Reference.mem` 的 **`rtxLen` 保留 129**（没清零）。
**关键修正点 3 证实**：`Text.mem` 的标题 `useCount 2 -> 1`，`lstRelated 52 -> 51`
（链从 `[7,7]` 缩短到 `[7]`），而 `Text.lst/.rtx/.ptr` 与 `reference.dat` 不变。

### 4.6 与 R3 逆向证据的对照

| 项 | 原版（work\r3c\evidence） | 本次复刻 |
|---|---|---|
| `Reference.mem` 第 1 条 | `use=1 lt=0 off=1 len=129 lst=1` | **完全一致** |
| `Reference.rtx` 第 1 成员 | 文本 + `00 01 00 00 00 01`，129B | **完全一致** |
| `Reference.lst` | `(7,0)` | 一致 |
| `Reference.ptr` | `[1]` | 一致 |
| `reference.dat` | `[0, 17, 0…]` | 一致 |
| 建后 `ElementInfo` | slot7 `+44=1`、`title=17` | 一致 |
| 删后 `Reference.mem` | `use=0 off=0 len=45 lst=0`（len 保留） | 我们 `len=129` 保留（同一规则） |
| 删后 `Reference.rtx` | 该段 45×`0x02` | 我们 129×`0x02`（同一规则） |
| 删后 `Text.mem` | T15 `use 2->1`、lst 换短链 | 我们 T18 `2->1`、lst 52->51 |

> 唯一有意的差异：原版会**复用**被 tombstone 的会员（证据里 T15 先 `use=0` 后被
> 新元素重新启用），复刻版一律追加新成员。语义等价，只是成员号涨得更快。

---

## 5. 原版交叉验证

做法：把写了引用的副本交给**原版** `C:\supermemo\sm19.exe` 打开
（`tools\gui_lock.ps1` + `tools\shot_orig.ps1`；副本在 `C:\sm19probe\R8B_ORIG*`，
并且把副本 `collection.ini` 里所有 `C:\supermemo\systems\...` 路径改到副本自身，
避免原版往系统集合写 `postponed.sub`）。

| 证据 | 内容 |
|---|---|
| `shots\r8b_orig4_element.png` | 原版元素窗口标题 = **`Concept: Title: ORIG-READ-CHECK Author: R8B Date: 2026-12-02 Source: smrefs.pas Comment: created by R8`** ——原版把**我们写的 Text 成员**读成了元素标题（还按 Concept 类型加了 `Concept: ` 前缀） |
| `shots\r8b_orig_contents.png` / `r8b_orig2_contents.png` | Contents 窗口标题同样是我们写的引用文本 |
| 原版打开前后 10 个文件的 SHA-256 | **全部相同**：原版没有报错、没有修复、没有改写我们的 `Reference.*` / `reference.dat` / `Text.*` / `ElementInfo.dat` |
| `shot_orig.ps1` 自检 | `verified: C:\supermemo\systems untouched` |

**没能拍到粉色引用块**：原版打开后落到的元素是根/学习队列挑的元素（两次分别是
element 1（无正文组件）和 element 11），引用块是接在正文后面的粉色 `<span>`，
根元素没有正文所以看不到；要稳定复现需要在原版里导航到带正文的元素再截图。
把引用写到"原版恰好会打开的那个元素"上不可控（同一份副本两次打开落了不同元素）。
**这条留作后续**：用原版 `Search → References` 注册表浏览器或元素菜单
`Reference → Show` 截图，是更直接的 reference.dat 解析证据。

---

## 6. 图片组 / links 组

- **图片组：本轮不做**（按 lead 指令专注 references）。已核实可复用接口：
  `smelwindmedia.ElMediaImagePath` / `smmedia.MediaFilePath(mkImage)` 按
  `Image.mem +22 fileSlot` 找 `elements\<slot>.<ext>`；`ElWindReadComponents`
  拿组件 `RegistryId/Geo`；`ElWindWriteComponentsEx` 写 `compon.dat`。
  `uImgScaler` / `uRotateForm` / `uImgDown` 目前都是 `DispatchAction` 空壳，没有可复用实现。
- **links 组：本轮不做**，21 个 handler 全部保留 `DispatchAction`（原因：链接注册表的
  落盘格式未实测，不臆造）。

---

## 7. 仍保留 `DispatchAction` 的 references handler（10 个）+ 原因

| handler | 原因 |
|---|---|
| `MILinkReferenceClick` / `MISelectReferenceClick` | 需要从 Reference 注册表里挑成员挂到元素上；`Reference.ptr` 的可选成员列表与"挂链"的落盘细节（是否改 lst 链、是否改 useCount）**未实测**，不臆造 |
| `MIShowCitationClick` / `MIInsertCitationClick` | citation 的原版文本格式未实测；`RefCitationText`（"Author (Date). Title. Source…"）已经写好但**没有接菜单**，避免"看着像但不是原版" |
| `MICopyReferencesClick` | 复制到剪贴板的格式（原版是多行文本/TSM 结构）未实测 |
| `MIDeprecateClick` | 语义未实测（任务书也标了这个） |
| `MIAuthorClick` / `MIDateRefClick` / `MITitleRefClick` | 原版是「把选中文字标成某个引用标签」（Alt+Q 那条路），要写正文里的 `<span class=Reference>`；与注册表式引用是两套机制，本轮不动正文 |
| `ReferenceBtnClick` | 打开 Reference 面板（注册表浏览器 `TRegistryForm`）需要另建窗口；不在必须的 4 个里 |

---

## 8. 复现步骤

```powershell
# 1. 编译
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi

# 2. 拍一份 exe 快照（别的 agent 会随时重建 sm19.exe）
Copy-Item sm19.exe work\r8bin\sm19.exe -Force

# 3. 建 -> 读 -> 改 -> 删 全流程 + 40 项断言（约 40 秒）
python -X utf8 work\r8b_refs.py
#   日志：work\r8b\r8b_report.txt

# 4. 菜单自检
.\sm19.exe --open=C:\sm19probe\R8_SELFTEST --menuselftest=work\r8_menuselftest.txt

# 5. 原版交叉验证（需要 gui_lock + 副本 ini 路径改到副本自身）
python -X utf8 work\r8b_orig_prep.py
& tools\gui_lock.ps1 -Action acquire -Owner agent-37 -Purpose "r8b refs"
powershell -NoProfile -File tools\shot_orig.ps1 -Collection C:\sm19probe\R8B_ORIG `
  -OutPrefix F:\Projects\逆向\sm19src\shots\r8b_orig -WaitMs 4000
& tools\gui_lock.ps1 -Action release -Owner agent-37
```

---

## 9. 证据文件

| 路径 | 内容 |
|---|---|
| `units\smrefs.pas` | 全部业务逻辑（新建单元） |
| `units\uElWind.pas` | +40/−4：4 个 handler 转发 + 1 行 uses |
| `work\r8b_refs.py` | 建→读→改→删 驱动 + 40 项断言 |
| `work\r8b\r8b_report.txt` | 完整逐字节 dump 与断言结果 |
| `work\r8b\logs\*.refs.log` | 每一步 exe 的 handler 日志 |
| `work\r8b_orig_prep.py` | 原版交叉验证副本准备（改 ini 路径 + 建引用） |
| `work\r8_menuselftest.txt` | 菜单自检输出（`RESULT: ALL PASS`） |
| `shots\r8b_orig*_element.png` / `_contents.png` | 原版读我们数据的截图 |
| `C:\sm19probe\R8B_REF` | 建→读→改→删 全流程后的集合副本 |
| `C:\sm19probe\R8B_ORIG*` | 原版交叉验证用的副本 |

---

## 10. 意外发现（新增/修正 R3 报告）

1. **`registry\*.rtx` 的空洞/墓碑统一用 `0x02` 填充**：不只是 `Text.rtx`（EXTEST 里就有
   5 段长游程，最长 1918B），`Reference.rtx` 删除成员时也是把该段整段填 `0x02`；
   `smmedia.DeleteMedia` 的注释写着"rtx 里对应名字字节填 0x02"，三者同一约定。
   **删引用时 `rtxLength` 不清零**（证据 rec2 `len=45`，我们实测 `len=129` 保留）。
2. **引用标题文本在 `Text.mem` 里是 `useCount=2` + 两个同槽位节点**（链 `[slot, slot]`）：
   一次是"元素标题"，一次是"reference.dat 字段注册"。删引用时只减到 1，
   链自动缩短（`lstRelated` 指向下一个节点，`Text.lst` 字节不动）。
3. **原版会复用被 tombstone 的 Text 成员**（R3 证据里 T15 先被释放、后被新元素重新启用）。
   复刻版不复用，只追加 —— 语义等价，成员号增长更快。
4. **原版打开集合时不改写我们写的引用文件**（10 个文件 SHA-256 前后相同）：
   说明 `Reference.mem/.rtx/.lst/.ptr` + `reference.dat` 的字节布局是原版认可的。
5. `uElWind.pas` 里 references 组的菜单项组件名不带 `Click` 后缀
   （`MIAddReference` / `MIEditReference` / `MIDeleteReference` / `MIShowReferences`，
   另外组件菜单的 `MIEditReferences`、元素菜单的 `MIEditReference2` 也指向同一个 OnClick）——
   写自动化脚本时要用组件名，不是 handler 名。
