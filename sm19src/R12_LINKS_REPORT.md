# R12-L：元素链接格式逆向 + 15 个 links handler 接线

日期：2026-12-02 · 工程：`F:\Projects\逆向\sm19src`
起点基线：`9d1f504`（`R11-B：uRegistryForm ...`）；本轮结束时 HEAD 已前进到
`3bf80a5`（别的 agent 的提交），本报告只描述 `units/uElWind.pas` + 新单元
`units/smlinks.pas` 的改动（**未 commit**，按要求）。

---

## 0. 一页结论

| 问题 | 答案 |
|---|---|
| 元素↔元素链接存在哪 | **`registry\Link.*` 四件套 + `info\ElementInfo.dat` 每条 118B 记录的 `+73`（LinkNo）** |
| 是不是正文里的 `<A>` | **不是**。元素链接是注册表机制；HTML 源文本里另有一个独立的 “Insert HTML link” 子菜单（见 §5），那是第二套机制 |
| 格式解出来了吗 | **完全解出**，字段级见 §1；`Create link` 的落盘字节与**原版自己的输出逐字节相同** |
| 原版能读我们写的链接吗 | **能**。原版打开我们写的集合，`元素菜单 → Concepts → List links` 把链接组里的两个元素都列了出来（截图 `work\r12l\shots\ORIG_listlinks_our_link.png`），并且干净关闭后我们写的 5 个文件 SHA-256 一个都没变 |
| 真实现 handler | **5 个**：`MICreateLinkClick` / `MILinkElementClick` / `MILinkBranchClick` / `MIUnlinkElementClick` / `MIUnlinkElement1Click` |
| 保留 DispatchAction | **10 个**（见 §4，逐条给原因） |
| `uElWind` 空事件数 | `DispatchAction(` 调用点 **128 → 123**（−5） |
| `--menuselftest` | `RESULT: ALL PASS`，**139 个 tag=0 菜单项全部 Click 过，异常 0 个**（≥139 ✓） |
| `lazbuild sm19.lpi` | 真实树 `exit 0`，`(9015) Linking ...\sm19.exe`；隔离树（HEAD + 我的两个文件）同样 `exit 0` |

---

## 1. 元素链接的落盘格式（字段级，全部实测）

> 证据来源：用**原版**在唯一名副本 `C:\sm19probe\LINK1` 上做
> `元素菜单 → Concepts → Create link`，干净关闭后逐字节 dump。
> 原始字节留档：`work\r12l\evidence\createlink_{Link.mem,Link.rtx,Link.lst,Link.ptr,ElementInfo.dat}`。
> 静态交叉验证：Ghidra 反编译 `TElement.GetLinkNo/SetLinkNo/GetCreateLinkNo/CreateLink`
> 与 `TLinkRegistry.AddLink/GetLinkList`（`work\links_ghidra*.txt`）。

### 1.1 `info\ElementInfo.dat`：118 字节记录 **`+73` i32 = LinkNo**

```
+0   u8  EType          +1 u8 EStatus     +2  i32 TitlePtr(=titleTextId)
+6   i32 ComponentPtr  ...                +44 i32 ReferenceNo
+48  u8  FI            ...                +65 i32 ConceptGroup
+69  i32 ConceptNo                        +73 i32 LinkNo     ← 本轮新解
```

* 0 = 没有链接；N = `registry\Link.mem` 第 N 号成员。
* 实测：`Create link` 只改这一处（slot 7 的 `+73`: `0 → 1`，其余 117 字节不动）。
* Ghidra：`GetLinkNo` 把 118B 记录读到栈上后取 `buf+0x49`（=73）；
  `SetLinkNo` 写回整条记录，并用注册表虚方法（vtable+0x10/+0x14）维护 `Link.lst` 链。

### 1.2 `registry\Link.mem`：30 字节/条（与 Text/Reference 同一套通用注册表记录）

```
+0   i32 useCount    链接组里的元素个数
+4   u8  linkType    0（注意：Link/Reference 族 linkType=0 是**活记录**；
                        墓碑标志是 rtxOffset=0，不是 linkType=0）
+5   5B  reserved
+10  i32 rtxOffset   成员文本在 Link.rtx 里的 1 基偏移
+14  i32 rtxLength   blob 总长（text + NUL + i32 成员号 + 0x01）；删除时保留
+18  i32 lstRelated  Link.lst 链头（1 基节点号）
+22  i32 fileSlot    0
+26  i32 elementNo   创建该成员的元素的 1 基槽位（“owner”）
```

实测（原版 Create link，slot 7）：

```
01 00 00 00 | 00 | 00 00 00 00 00 | 01 00 00 00 | 47 00 00 00 |
01 00 00 00 | 00 00 00 00 | 07 00 00 00
use=1 lt=0 off=1 len=0x47=71 lst=1 slot=0 owner=7
```

### 1.3 `registry\Link.rtx`：成员文本 blob = `<text> 00 <i32 成员号> 01`

原版实测 71 字节（文本 65 字节 + 6 字节尾）：

```
"AAA first paragraph  BBB second paragraph CCC third paragraph (6)"
00 01 00 00 00 01
```

**成员文本 = 该元素在 Text 注册表里的标题文本**（`+2` titleTextId 指向的成员），
原版就是 `TElement.GetTitle(slot)` 的结果。

### 1.4 `registry\Link.lst`：8 字节/节点 `(元素槽位, 下一节点)`，1 基

实测 `Create link` 后：`07 00 00 00 00 00 00 00` → `(7, 0)`。
新节点**前插**（新节点的 next 指旧链头，mem+18 指向新节点），与 `Text.lst` 同一约定。

### 1.5 `registry\Link.ptr`：4 字节/成员号，按成员文本排序

实测 1 个成员：`[1]`。

### 1.6 语义（Ghidra + 实测）

* `Create link`（`MICreateLinkClick`）= `TElement.CreateLink`：
  `GetTitle(slot)` → 注册表 AddMember → `mem[+26]=slot` → `SetLinkNo(slot, member)`（顺带把 slot 加进链）。
* `Link element`（`MILinkElementClick`）= `TElement.LinkElements`：
  对两边都 `GetCreateLinkNo`，再把两边并进同一个 link group（成员合并、被并掉的成员墓碑化）。
* `Link contents`（`MILinkBranchClick`）走同一个并组核心，只是入口来自 Contents 窗口。
* `Unlink element` = 把元素从链上摘掉、`+73 := 0`；组空了就把成员墓碑化。

---

## 2. 原版交叉验证（最关键的一条）

副本：`C:\sm19probe\LINK4`（EXTEST 唯一名副本，ini 里 `[Path]`/`Subset` 已改到副本自身）。

1. 用**我们的** `sm19.exe` 在 slot 7 上 `MICreateLink`，再 `MILinkElement` 到 slot 8：
   磁盘状态 = `Link.mem 60B`（成员1 use=2 链 `[8,7]`；成员2 已墓碑化）、
   `Link.lst 24B`、`Link.ptr [1]`、`ElementInfo +73`: slot7=1、slot8=1。
2. 用**原版**（`tools\gui_lock.ps1` + `tools\shot_orig.ps1`，以及同一套护栏的驱动）打开：
   `元素菜单 → Concepts → List links` 打开浏览器 **“Subset elements (2 elements)”**，
   两行正是我们链上的两个元素：
   `AAA first paragraph  BBB second paragraph CCC third paragrap…`（元素 7）
   `AAA first paragraph  BBB [.] paragraph CCC third paragrap…`（元素 8）。
   截图：`work\r12l\shots\ORIG_listlinks_our_link.png`。
3. 原版**干净关闭**后重新哈希我们写的 5 个文件：
   `Link.mem 82aa5a2a… / Link.rtx e9c7d1cf… / Link.lst 26a99063… / Link.ptr 67abdd72… /
    ElementInfo 7a1e785e…` 与打开前**完全相同**（原版没有报错、没有修复、没有改写）。
   `shot_orig.ps1` 自检：`verified: C:\supermemo\systems untouched`。

> 结论：不只“格式看起来对”，原版确实**解析并使用了**我们写的 Link 注册表。
> 说明：验证到“原版列出/显示了链上的两个元素”这一层；从 List links 里双击跳转
> 到元素这一步没有单独截图（列表里的元素号/标题已经是链内容的直接证据）。

---

## 3. 实现的 handler（5 个，全部有字节级验证）

| handler | 实现 | 真实落盘效果 |
|---|---|---|
| `MICreateLinkClick` | `smlinks.LnkCreateLink` | 建 `Link.mem/.rtx/.lst/.ptr` 各一条 + 元素 `+73`；4 个文件与**原版 Create link 的输出逐字节相同** |
| `MILinkElementClick` | `smlinks.LnkLinkElement`（`--auto-linkno=` / 输入框） | 两个元素并成一个 link group：双方 `+73` 指向同一成员、链上 2 个元素、双指向成员墓碑化 |
| `MILinkBranchClick` | 同上（caption `Link contents`） | 同一条并组路径；原版入口是先在 Contents 窗口点目标，复刻版用编号输入框 |
| `MIUnlinkElementClick` | `smlinks.LnkUnlinkElement` | 从链上摘掉、`+73 := 0`；组空了墓碑化（use=0/off=0/lst=0，rtx 段填 0x02、len 保留，ptr 移除） |
| `MIUnlinkElement1Click` | 同上（Concepts 弹出菜单入口） | 同上 |

形状（其余 15 个 handler 同款）：

```pascal
procedure TElWind.MICreateLinkClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICreateLinkClick');
    Exit;
  end;
  if LnkCreateLink(Self, FCollection, FCurrentSlot, 'MICreateLinkClick') then
    RefreshAfterEdit;
  WiredAction(Sender, 'MICreateLinkClick');
end;
```

新单元 `units/smlinks.pas`（约 820 行）：
路径/选项/日志（`--auto-silent` / `--auto-linkno` / `--auto-linklog`）、
5 文件读取、元素 `+73` 读写、成员读写、链增删、并组、墓碑化、
**只在字节真的变了才提交**（`smextract.CommitFiles` 两阶段 `.tmp → rename`）。
所有写入先在内存算完，失败时一个字节不动。

验证驱动：`python -X utf8 work\r12l\links_verify.py` →
`work\r12l\links_report.txt`，**24 项断言 0 失败**，含：

```
PASS create: Link.mem byte-identical to ORIGINAL 30 vs 30 B
PASS create: Link.rtx byte-identical to ORIGINAL 71 vs 71 B
PASS create: Link.lst byte-identical to ORIGINAL  8 vs  8 B
PASS create: Link.ptr byte-identical to ORIGINAL  4 vs  4 B
PASS link: slot7 LinkNo == slot8 LinkNo and nonzero 1/1
PASS link: chain contains both 7 and 8 [8, 7]
PASS link: member useCount == 2
PASS unlink8: chain == [7]
PASS unlink7: member tombstoned (use0/lt0/off0/lst0)
PASS unlink7: rtxLength preserved 71
PASS unlink7: rtx segment scrubbed with 0x02 135 x 0x02
SUMMARY: 0 failures
```

---

## 4. 保留 `DispatchAction` 的 10 个 + 原因

> 共同背景：这些 handler 在原版里都只是弹一个**选择对话框**（Ghidra：
> `FUN_00a0f808` / `FUN_009f67f0`，kind=0x14/0x15/8/0x0c…），真正的落盘在
> 对话框的 accept 回调里；本轮没能从原版把每一种的最终字节都跑出来，
> 所以**不猜格式、不假写**。

| handler | 原版语义（DFM hint） | 为什么保留 |
|---|---|---|
| `MIInsertElementLinkClick` | Insert a link to another element into HTML source text | 写的是**正文 HTML 源码**里的内部链接，具体 markup（scheme/属性）本轮未实测 |
| `MILinkToElementNoClick`（组件名 `MILinkToElementNo`） | Link to an element with a given number | 同上：HTML 源码内部链接 markup 未实测 |
| `MILinkToTextRegistryClick` | Insert a link to another registry text into HTML source text | 同上（Text 注册表成员的 HTML 引用格式未实测） |
| `MILinkImageClick` | Insert an image from image registry | 同上（注册表图片的 HTML 引用格式未实测） |
| `MIInsertRegistryScriptLinkClick` | Insert a link to a SuperMemo script | 同上（脚本引用格式未实测） |
| `MILinkComponentToElementClick` | Hyperlink number：*View or input the number of element to link from the component* | 这是**组件级 hyperlink 号**，存在组件记录里；组件记录布局里 hyperlink 字段偏移未实测（`smcompon.pas` 只解到 registryId +20） |
| `MILinkMemberClick` | Connect an object from the relevant registry | 组件↔注册表成员（每类组件对应不同注册表），关联字段/引用计数规则未实测 |
| `MIDeleteLinkClick` | Delete registry link | 组件级 registry link 的删除语义与 hyperlink 字段同源，未实测 |
| `MILinkConceptClick` | Attach an existing concept to the current element | 概念关联 = `+65/+69` + Concept 族 use/lst 联动，与 `concept.dat` 的关系未实测（另一套子系统） |
| `MILinkBackgroundClick` | Link a registry image to display in the background | 元素背景图的存储位置（`collection.ini` 的 Background / 元素参数）未实测 |

**没有做的事**：`MIListLinksClick` 本轮没动（它属于 R8C 已实现的 6 个之一，
现在列的是正文 `<A href>`；按本轮逆向，原版语义应是列 Link 注册表里的链接组）。
建议下一轮把 `MIListLinksClick` 改成调用 `smlinks.LnkListLinks`（只读诊断函数已写好，
`LnkListLinks` 会打印 `LinkNo / 成员文本 / use / 链接组元素`）。

---

## 5. 意外发现

1. **元素链接根本不是正文 `<A>`**。`uElWind` 的组件菜单里另有一个
   `Insert HTML &link` 子菜单（Web address / Element / Element number / Text registry /
   HTML file / Registry image / Registry script），它才是“往 HTML 源码里插链接”，
   与元素级 `Concepts → Create link / Link element` 的注册表机制是两套东西。
2. **`Link.mem` 的 `linkType` 不能当“活/死”标志**：Reference/Link 族活记录也是 0，
   墓碑区分靠 `rtxOffset=0`。照抄 `smregistryops.RegIsLive`（按 linkType<>0 判断）
   会把刚建的 Link 成员当死记录，链就写不进去——我第一版就踩了这个坑
   （mem 写出来了但 `use=0 / lst=0`，`Link.lst` 还是 0 字节），改成按 `rtxOffset` 判断后
   才和原版逐字节一致。`RegTombstone` 本身是对的（它把 off/lst/use 清零、len 保留）。
3. **`ElementInfo +73` 是 LinkNo，不是 `+69`**：`+69` 是 ConceptNo（EXTEST 根概念元素
   slot1 的 `+69=1`），`+65` 是 ConceptGroup。Ghidra 的 `GetLinkNo` 读的是 `buf+0x49`。
4. **原版 `Link element` 的入口其实是一个“Link Registry”浏览器**
   （`TRegistryForm "Link Registry (N members)"`，按钮 Browse/List/Go to/Neural/Insert/
   Add/Accept），不是“选元素”对话框：它从**已经在链接注册表里的元素**中挑一个来并组。
   所以原版工作流是「两个元素各自先 Create link，再互相 Link element」。
5. **原版对墓碑化的 Text 成员会复用**（R8B 已记录）；Link 成员本轮一律追加新号，
   语义等价、成员号增长更快。
6. 我自己的探针脚本里 `sha_tree` 的“原版未碰 systems”自检第一版有 bug：
   JSON 往返把 tuple 变成 list，比较永远不等 → 误报 SAFETY VIOLATION。
   用独立脚本复核后为 **changed 0 / added 0**；`shot_orig.ps1` 自己的自检也是
   `verified: C:\supermemo\systems untouched`。

---

## 6. 验证命令

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi                     # exit 0, (9015) Linking ...\sm19.exe
Copy-Item sm19.exe work\r12l\bin\sm19.exe -Force     # 拍快照（别的 agent 随时重建）
python -X utf8 work\r12l\links_verify.py             # 24 项断言, 0 失败 → work\r12l\links_report.txt
.\sm19.exe --open=C:\sm19probe\LINK7 --menuselftest=work\r12l\menuselftest_final.txt
                                                     # RESULT: ALL PASS / 139 tag=0 / 异常 0
```

原版验证（已执行）：

```powershell
& tools\gui_lock.ps1 -Action acquire -Owner agent-42-links -Purpose "verify written Link registry"
& tools\shot_orig.ps1 -Collection C:\sm19probe\LINK4V1 `
    -OutPrefix F:\Projects\逆向\work\r12l\shots\r12l_orig4 -WaitMs 4000
& tools\gui_lock.ps1 -Action release -Owner agent-42-links
```

---

## 7. 证据文件

| 路径 | 内容 |
|---|---|
| `units\smlinks.pas` | 元素链接全部业务逻辑（新建单元，未 commit） |
| `units\uElWind.pas` | +54/−5：5 个 handler 转发 + `uses smlinks` |
| `work\r12l\links_verify.py` / `links_report.txt` | 24 项断言驱动 + `SUMMARY: 0 failures` |
| `work\r12l\evidence\createlink_*` | **原版自己** Create link 的 5 个文件原始字节 |
| `work\r12l\evidence\orig_open_before.txt` | 原版打开前 5 个文件的 SHA-256 |
| `work\r12l\shots\ORIG_listlinks_our_link.png` | 原版 List links 列出我们链上的 2 个元素 |
| `work\r12l\shots\r12l_orig4_*.png` | shot_orig.ps1 打开我们集合的截图 |
| `work\r12l\menuselftest_final.txt` | `RESULT: ALL PASS` / 139 tag=0（最终 HEAD `3bf80a5` 上的构建） |
| `work\r12l\logs\*.log` | 每一步 handler 的 `smlinks` 日志 |
| `work\links_ghidra*.txt` | Ghidra 反编译：GetLinkNo/SetLinkNo/CreateLink/AddLink/GetLinkList |
| `C:\sm19probe\LINK1` / `LINK3` / `LINK4` / `LINKV_*` | 探针副本（原版建的、我们建/改/删的） |
