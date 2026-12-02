# R3-C：`references`（来源导航）格式逆向报告

> 目标：SuperMemo 19 复刻中的「来源导航」子系统。
> 结论：**已解开**。references 不是元素记录里的未知字段，而是
> `registry/Reference.*` 四件套 + 新增的 `registry/reference.dat` + 元素记录 `+44`（ReferenceNo）+ 元素标题（Text 注册表成员）三处联动。
> 所有结论都来自「原版实测 + 落盘逐字节 diff」，并与 Ghidra 静态分析互相印证。

- 实验集合：`C:\sm19probe\R3C_REF1`（`C:\supermemo\systems\EXTEST` 的唯一名副本）
- 原版：`C:\supermemo\sm19.exe`
- 证据文件：`F:\Projects\逆向\work\r3c\evidence\`（当前为「删除引用后」状态）
- 复现脚本：`F:\Projects\逆向\work\r3c\`（见第 9 节）

---

## 0. 一页速查

| 问题 | 答案 |
|---|---|
| 引用存在哪 | `registry/Reference.mem/.rtx/.lst/.ptr`（通用注册表四件套）+ `registry/reference.dat`（每个引用 32B）+ 元素记录 `+44`（i32，引用号）+ 元素标题（Text 注册表成员） |
| 元素怎么指向引用 | `ElementInfo.dat` 每条 118B 记录的 **`+44` i32 = ReferenceNo**（0=无引用，N=Reference 注册表第 N 号成员） |
| 引用文本存哪 | ① `Reference.rtx`（成员文本，建引用时写入，之后「编辑」不再更新）② Text 注册表里作为**元素标题**的那份（活文本） |
| 7 个字段 | Title / Author / Date / Source / E-mail / Link / Comment，各自一个 Text 成员 id，存在 `reference.dat` 的 32B 记录里 |
| `+114..117` | **与 references 无关**。ReferenceNo 在 `+44`；建/改/删引用过程中 `+114` 从不变化 |
| 怎么建 | 组件右键 → `Reference` → `Edit`（弹 `TInputDlg "Editing references"`，一个 `TMemo`）→ OK |
| 怎么删 | 元素菜单（右键 Learn 工具条空白）→ `Reference` → `Delete` → 确认框 Yes |

---

## 1. references 存在哪里【实测】

在 `EXTEST` 副本上做了一次「建引用」操作，全树 SHA-256 快照前后 diff，**只有**这些文件变化
（`collection.ini`、`info/Ret.dat`、`stats/*`、`history/*` 也会变，但那是 EXTEST 日期状态不自洽
导致原版每次打开都重建统计——已知环境坑，与引用无关）：

```
changed:
  info/ElementInfo.dat            1534 -> 1534      # 元素记录 +44 变 1、标题号变 17
  registry/Reference.mem             0 -> 30        # 1 条 30B 记录
  registry/Reference.rtx             0 -> 129       # 1 条文本 blob
  registry/Reference.lst             0 -> 8         # 1 个引用链节点
  registry/Reference.ptr             0 -> 4         # 1 个成员号
  registry/Text.mem                480 -> 510       # 引用文本同时进 Text 注册表
  registry/Text.rtx               3263 -> 3392
  registry/Text.lst                384 -> 400
added:
  registry/reference.dat            (新文件, 32B)
```

即 **references 完全落在 `registry/` 下**，元素记录里只存一个引用号。
`EXTEST` 里本来就有 `Reference.mem/.rtx/.lst/.ptr` 四个 0 字节文件，
这是原版打开过「References 注册表浏览器」时建的空骨架（ABC 集合没有这四件套，
说明它们是首次用到才建）。

---

## 2. 格式（字段级）【实测】

### 2.1 `registry/Reference.mem` — 30 字节/条，与 Text.mem 同一套 `RegMemElem17`

成员号 = 行号（1 起）。实测第 1 条：

```
+0   i32  useCount   = 1
+4   u8   linkType   = 0x00      ← 注意：Text.mem 这里是 3（inline text），引用是 0
+5   5B   reserved   = 0
+10  i32  rtxOffset  = 1         ← 在 Reference.rtx 里的 1 基偏移
+14  i32  rtxLength  = 129       ← blob 总长（含尾部 6 字节）
+18  i32  lstRelated = 1         ← Reference.lst 里的 1 基节点号（引用链起点）
+22  i32  fileSlot   = 0         ← 无关联文件
+26  i32  unknown    = 0
```

原始 30 字节：`01 00 00 00 | 00 | 00 00 00 00 00 | 01 00 00 00 | 81 00 00 00 | 01 00 00 00 | 00 00 00 00 | 00 00 00 00`

### 2.2 `registry/Reference.rtx` — 成员文本 blob

与 Text.rtx 完全同构：

```
[text bytes] 00 [int32 memberId] 01
```

第 1 个成员（129B）：

```
"Title: TITLE-ONE Author: AUTHOR-ONE Date: DATE-ONE Source: SOURCE-ONE
 E-mail: EMAIL-ONE Link: LINK-ONE Comment: COMMENT-ONE"
 00  01 00 00 00  01
```

> 细节【实测】：在编辑框里输入的多行文本，落盘时 **CR/LF 全部换成单个空格**，
> 末尾换行丢弃（123 字节正文 = 7 行内容 117B + 6 个内部空格）。
> 恢复显示时原版会重新加 `#Title:`、`#Parent:` 前缀（见 2.6）。

多成员时 blob 依次追加（第 2 个成员 45B，id=2）。

### 2.3 `registry/Reference.lst` — 8 字节/节点，`(元素槽位, 下一节点)`

```
在建第 1 个引用后:  07 00 00 00  00 00 00 00        -> (slot 7, next 0)
建第 2 个引用后:    07 00 00 00  00 00 00 00
                    0e 00 00 00  00 00 00 00        -> (slot 14, next 0)
```

语义与 Text.lst 相同：某个引用成员被哪些元素使用（成员 `+18` 指向链首节点）。
注意节点里的槽位号是 **1 基元素槽位**。

### 2.4 `registry/Reference.ptr` — 成员号按文本排序

```
1 个成员:  [1]
2 个成员:  [2, 1]      # "Title: THIRD-…" < "Title: TITLE-ONE…"（H=0x48 < I=0x49）
删除第 2 个: [1]        # 删除成员从 ptr 移除
```

排序规则与 `Text.ptr` 同一套（按成员文本字节序；`tools/sm_textreg.py:ptr_sort_key`
的挖空替换规则对引用文本同样适用，本轮未遇到挖空标记）。

### 2.5 `registry/reference.dat`（**新增文件，原报告没有**）— 32 字节/引用

每个 Reference 注册表成员对应一条 32 字节记录，**按成员号顺序**排列：

```
1 个引用:  32B
  +0  i32 = 0
  +4  i32 = 17          ← Text 注册表成员号（该引用的「活文本」= 元素标题）
  +8..+31 = 0
2 个引用:  64B
  rec1: +0=0  +4=18     ← 元素 7 现在的标题是 Text#18
  rec2: +0=0  +4=15     ← 元素 14 的标题是 Text#15
```

字段语义【推断，有静态代码支持】：

- `+4..+0x1C` 共 **7 个 i32 = 7 个字段的 Text 成员号**，顺序与组件菜单一致：
  `Title(+4) / Author(+8) / Date(+0xC) / Source(+0x10) / E-mail(+0x14) / Link(+0x18) / Comment(+0x1C)`
- `+0` 观测恒 0（可能是标志/类型位）
- 第 8 个 i32（`+0x1C`）之后到 32B 结束没有新字段

静态证据：`TReferenceRegistry.RegisterReferences` 反编译体对记录
**+4 / +8 / +0xC / +0x10 / +0x14 / +0x18 / +0x1C** 这 7 个位置逐个调用虚方法注册文本
（Ghidra `FUN_00ab97c4`），与这里 32B 记录完全对得上。
本轮只触发了 Title 字段（+4），其余 6 个槽位实测为 0。

### 2.6 显示形态【实测】

引用在元素正文下方以粉色块显示（CSS 类来自 exe 字符串：
`.Reference {BACKGROUND-COLOR: #FFA6FF;COLOR: #C40000;FONT-FAMILY: Arial;FONT-STYLE: italic;...}`）：

```
#Title: Title: SECOND-TITLE Author: SECOND-AUTHOR Date: SECOND-DATE …
#Parent: 1 EXTEST
```

### 2.7 与「元素标题」的关系（重要）

**引用文本同时是元素标题**：

| 元素槽 | 操作前 titleTextId | 操作后 titleTextId | 引用号 `+44` | `reference.dat` +4 |
|---|---|---|---|---|
| 7 | 15 | **17**（第 1 次 Edit）→ **18**（同一元素再 Edit） | 0 → **1** | 17 → 18 |
| 14（新建元素） | — | **15** | 0 → **2** | 15 |

也就是说 `ElementInfo +2`（titleTextId）、`reference.dat[+4]`、元素窗口标题三者是**同一个 Text 成员**。

【实测】对同一元素做第二次 `Edit` 时：
- `Reference.rtx` **不变**（仍是第一次那份文本）
- `Reference.mem` 第 1 条**不变**（use/rtxOff/rtxLen/lst 全不变）
- 只有：Text 注册表删旧成员(#17 use→0)、加新成员(#18, use=2)、`reference.dat[+4]` 17→18、`ElementInfo +2` 17→18

所以可以这样理解：`Reference.rtx` 是成员创建时的**规范文本（canonical，用于去重/Deprecate/注册表浏览）**，
`reference.dat[+4]` 指向的 Text 成员才是**活文本（元素标题/显示）**。

---

## 3. 怎么建立 / 修改 / 删除引用（原版操作路径）【实测】

快捷键（DFM 证据）：`MIShowReference = Ctrl+Shift+R`（Show reference）；
`Reference1 = Alt+Q`（把选中文字标成引用标签）。

### 3.1 元素级菜单（Link / Edit / Add / Delete / Deprecate / Copy / Show / Citation）

入口：**右键元素窗口底部工具条（Learn/Add new 那一行）的空白处** →
弹出 `ElementMenu`（元素级菜单，不是组件菜单）。菜单里第 4 项是 `Reference ▸`：

```
Learning ▸ / Concepts ▸ / Priority ▸ / Reference ▸ / E-mail ▸ / Template ▸ / Copy / Paste /
Edit ▸ / Color / Scaled / AutoPlay / Type ▸ / Components ▸ / Delete components / Delete element / Go to ▸
```

`Reference ▸` 子菜单（逐项对应 DFM 的 `MIReferenceMenu`）：

| 项 | DFM 名 | Hint | 本轮实测 |
|---|---|---|---|
| Link | MILinkReference | Insert a reference taken from the reference registry | 未触发（需要注册表里已有成员可选） |
| **Edit** | MIEditReference | Modify element's references | **已实测**：弹 `Editing references` |
| Add | MIAddReference | Add new reference | 弹出 `Choices`（`Select the reference label`: Title/Date/Author/Source/E-mail/Link/Comment/Cancel）→ 这是「把当前选中文字标成某个引用标签」 |
| **Delete** | MIDeleteReference | Delete the reference association | **已实测**：先弹 `Question`：`Do you want to delete element's references?`（Yes/No/Copy/Cancel） |
| Deprecate | MIDeprecate | 让 web 导入不再把该引用当重复 | 未触发 |
| Copy | MICopyReferences | Copy reference data to clipboard | 未触发 |
| Show | MIShowReferences | Display element's reference data | 未触发 |
| Citation ▸ | MICitation | Show / Insert formatted citation | 未触发 |

### 3.2 组件级菜单（建引用最快路径）

在**正文 HTML 组件里右键** → 组件菜单（Reading / Text / Copy/Cut/Paste / Links / … /
`Reference ▸` / …）→ `Reference ▸` 子菜单：

```
Select  Alt+Q
Title / Author / Date / Source / E-mail / Link / Comment
──
Edit      ← 建/改整个元素的引用（本轮的主路径）
Download
```

点 `Edit` 弹出 **`TInputDlg`，标题 `Editing references`，内含一个 `TMemo`**（"Reference labels:"）。
写入文本 → OK 即落盘。第一次就新建 Reference 注册表成员并把 `+44` 置为该成员号；
对已有引用的元素再 Edit 则按 2.7 的方式更新。

### 3.3 注册表浏览器

主菜单 `Search → References` 打开 `TRegistryForm`，标题 `Reference Registry (N members)`；
按钮：Browse / List / Go to / Neural / Rename / Insert / Add / Accept。
状态栏显示 `Use=`（被几个元素用）/ `Pos=` / `No file` / `Original reference`。

### 3.4 删除的落盘效果【实测】

在 `+44 = 2` 的元素 14 上执行 `Reference → Delete → Yes` 后：

```
ElementInfo +44                : 2 -> 0                     # 关联清除
Reference.mem 第 2 条          : use 1->0, rtxOff->0, rtxLen->0, lst->0   # 墓碑，行不删
Reference.ptr                  : [2,1] -> [1]               # 成员号从排序表移除
Reference.rtx                  : 不变（174B，文本还在）
Reference.lst                  : 不变（(7,0),(14,0) 节点留着）
registry/reference.dat         : 不变（64B，rec2 仍写 15）
Text.* / 元素标题               : 不变（元素仍保留引用文本作为标题）
```

---

## 4. `+114..117` 的语义（结论：与 references 无关）

- `ElementInfo +44` = ReferenceNo，已由 `GetReferenceNo/SetReferenceNo` 反编译 + 三次落盘实测确认。
- `+114..117` 在**全部**引用操作（建 3 次、改 1 次、删 1 次）中**从未变化**。
- 分布仍只与「元素状态」相关：根元素/删除槽 = 0，普通活元素 = 1；
  `ABC of SuperMemo 19.bak_verify` 里 conceptId=1 的 9 个元素是 13/15/18。
- 因此 **+114..117 不是引用计数、也不是引用号**。它的语义本轮仍未定，
  但可以从 references 的嫌疑名单里划掉。

> 顺手纠正一个既有资料：SMA 的 `InfElementsElem17` 把 `+42`/`+46` 当成两个 i32
> (`unknown10/unknown11`)。实测这两个边界都不成立（`+46` 会读成 655360 这种垃圾值），
> 真实边界是 **`+40` 一个 i32**（EXTEST 里 4,5,6…13 递增）和 **`+44` 一个 i32 = ReferenceNo**。

---

## 5. 静态分析交叉验证（Ghidra）

工程 `F:\Projects\逆向\ghidra_proj\sm19`（程序名 `sm19.exe`，Ghidra 12.2 headless）。

破译 Delphi published-method RTTI 的规律：**方法名 ShortString（长度字节+字符）前面 4 字节 = 方法体地址**。
用它抽出并反编译了这些方法（脚本 `ghidra_scripts/GrefMethods.java`）：

| 方法 | 地址 | 关键结论 |
|---|---|---|
| `GetReferenceNo(Self, ElementNo)` | 0x00a6a028 | 先 `GetElementRecord(ElementNo, @buf)`，再取 `buf+0x2C`（=记录 `+44`） |
| `SetReferenceNo(Self, ElementNo, RefNo)` | 0x00a68b7c | 同上取 `+0x2C`，不同则写回整条 118B 记录（`FUN_00a53050` 会 118 字节整体回写） |
| `TElWind.GetElementRecord(ElementNo, var Buf)` | 0x00a6f6e4 | `Seek((ElementNo-1)*118)` + `ReadBuffer(buf,118)`；调用方 buffer 基址 `EBP-0x86`，`CMP byte[buf],4` 证明 `buf+0` 是 elementType |
| `RegisterReferences(Self, AReference, ElementNo)` | 0x00ab97c4 | 对记录 `+4,+8,+0xC,+0x10,+0x14,+0x18,+0x1C` 逐字段注册文本（7 个字段的静态依据） |
| `GetReferences(Self, Posit, out AReference)` | 0x00ab95d0 | 从 Reference 注册表读记录，7 个 id 逐个取文本拼显示串 |
| `TReferenceRegistry.GetReferenceRecord(Posit, out rec)` | 0x00aae204 | 在 `Self+0x991` 的流上 `Seek(Posit-1)` 后 `ReadBuffer` |
| `AddReference` | 0x00ab9368 | 新建成员 + `SetReferenceNo` + 更新引用链 |

脚本化的 `#ResetReferenceNoFieldInItemInfoFile`、`GetReferenceNo`、`SetReferenceNo`、`MergeReferenceNo`
等名字也都在 exe 里，直接说明「ReferenceNo 是 ItemInfoFile 里的字段」。

---

## 6. 排除了什么

| 候选 | 结论 |
|---|---|
| 独立的 `info/references.*` | 排除：`info/` 下没有新增引用文件，diff 里没有 |
| `elements/` 下按槽位存引用 | 排除：没有新文件 |
| `collection.ini` | 排除：只变了统计/路径类键，不含引用内容 |
| 元素记录 `+109..+117` | 排除：实测不随引用变化；ReferenceNo 是 `+44` |
| `Reference.mem` 用 81 字节高记录 | 排除：文件就是 30B/条，81B 是内存里 `AReference` 结构（带 8 个字符串指针）的拷贝长度，不是磁盘格式 |
| 纯文本内联 `<span class=Reference>` | 那是**另一套**机制（正文里标引用标签，Alt+Q / `#Title:` 标签），与注册表式引用并存；两者共用显示样式 |

---

## 7. 给复刻实现的建议（已经不是降级方案，而是照抄原版）

最小实现需要同时维护 5 处，任一处不一致原版都会显示异常：

1. `registry/Reference.mem` — 30B/条，字段见 2.1；被引用的文本写进 `Reference.rtx`，
   并维护 `useCount`/`lstRelated` 与 `Reference.lst` 链（可直接复用 `tools/sm_textreg.py`
   的 `encode_mem/add_text_linked/add_reference` 逻辑，只把 `linkType` 从 3 改成 0）。
2. `registry/Reference.rtx` — `text + 00 + int32(id) + 01`，1 基偏移。
3. `registry/Reference.lst` / `Reference.ptr` — 8B 节点 / 4B 成员号；ptr 按文本排序。
4. `registry/reference.dat` — **每个引用 32B**：`+0=0`，`+4=Title 文本成员号`，
   `+8=Author`，`+0xC=Date`，`+0x10=Source`，`+0x14=E-mail`，`+0x18=Link`，`+0x1C=Comment`。
5. 元素侧：`ElementInfo +44 = 引用号`；把引用文本写进 **Text 注册表**并把
   `ElementInfo +2 (titleTextId)` 指过去（原版行为：引用文本就是元素标题）。

如果只做「弱关联」而不写原版格式，才需要私有文件；但本轮已证明**不需要私有格式**。

### 复刻时需要留意的两个原版怪癖

- 「Edit」会**替换元素标题**（原版就是如此，不是我们写坏）。
- 同一元素二次 Edit 只更新 Text 成员 + `reference.dat`，**不更新 `Reference.rtx`/`Reference.mem`**。

---

## 8. 证据清单

| 证据 | 位置 |
|---|---|
| 建引用前后全树 diff | 本文 §1（脚本 `vsnap.py`，快照 `r3c_before.json` … `r3c_after4.json`） |
| Reference 注册表落盘字节 | `work\r3c\evidence\registry_Re*`、`registry_reference.dat` |
| 元素记录 `+44` 变化 | `work\r3c\evidence\info_ElementInfo.dat`（14 条；slot7=1, slot14 删除后=0） |
| 界面截图 | `work\r3c\shots\`：`menu_refsub.png`（组件 Reference 子菜单）、`em_03_crop.png`（元素 Reference 子菜单）、`ref_editor.png`（Editing references 对话框）、`ref_registry.png`（Reference Registry 浏览器）、`del2_dlg_crop.png`（删除确认框） |
| Ghidra 反编译输出 | `work\r3c\ghidra_*.txt`、脚本 `ghidra_scripts/Gref*.java` |

---

## 9. 复现脚本

全部在 `F:\Projects\逆向\work\r3c\`（只用原版 + 唯一名副本，遵守 `gui_lock`）：

```powershell
# 1) 唯一名副本（不要预先复制 .Kno；让原版自己注册，才能验证确实打开的是副本）
Copy-Item 'C:\supermemo\systems\EXTEST' 'C:\sm19probe\R3C_REF1' -Recurse

# 2) 拿锁
& 'F:\Projects\逆向\sm19src\tools\gui_lock.ps1' -Action acquire -Owner agent-r3c -Purpose "references format"

# 3) 哈希快照
python 'F:\Projects\逆向\work\r3c\vsnap.py' snap 'C:\sm19probe\R3C_REF1' r3c_before

# 4) 打开（脚本复刻了 shot_orig.ps1 的全部安全护栏：唯一名、拒绝 systems、验证 <dir>.Kno 出现）
python 'F:\Projects\逆向\work\r3c\r3c_drive.py' open 'C:\sm19probe\R3C_REF1'

# 5) 建引用：右键正文 → Reference → Edit → 填 TMemo → OK
python 'F:\Projects\逆向\work\r3c\make_ref.py' "Title: T1 Author: A1 Date: D1 Source: S1"

# 6) 元素级菜单（右键 Learn 工具条空白处）→ Reference → Delete → Yes
python 'F:\Projects\逆向\work\r3c\elem_ref_delete.py'

# 7) 干净关闭（ElementInfo.dat 只在干净退出时落盘）
python 'F:\Projects\逆向\work\r3c\r3c_drive.py' close

# 8) diff + 逐字节分析
python 'F:\Projects\逆向\work\r3c\vsnap.py' snap 'C:\sm19probe\R3C_REF1' r3c_after
python 'F:\Projects\逆向\work\r3c\vsnap.py' diff r3c_before r3c_after
python 'F:\Projects\逆向\work\r3c\analyze_ref.py'
python 'F:\Projects\逆向\work\r3c\dump_after_delete.py'

# 9) 释放锁
& 'F:\Projects\逆向\sm19src\tools\gui_lock.ps1' -Action release -Owner agent-r3c
```

脚本清单：

- `r3c_drive.py` — 原版驱动（open/windows/shot/rc/lc/keys/hover/close），含安全护栏
- `make_ref.py` — 组件 `Reference → Edit` 全流程（右键→11×Down→Right→9×Down→Up→Enter→填 Memo→OK）
- `elem_ref_menu.py` / `elem_ref_delete.py` — 元素级 `ElementMenu → Reference` 导航与删除
- `vsnap.py` — SHA-256 全树快照/差分
- `analyze_ref.py` / `dump2.py` / `dump_after_delete.py` — 引用四件套 + reference.dat + Text.mem 逐字节 dump
- `scan_refstrings.py` / `scan_words.py` / `strings_range.py` — exe 字符串/菜单线索
- `F:\Projects\逆向\ghidra_scripts\Gref*.java` — Delphi RTTI 方法表提取与反编译

---

## 10. 还没做的（可选后续）

1. `Reference → Link`：从已有注册表成员里挑一个挂到元素上（本轮注册表只有 1 个成员且已挂上，没跑出差异）。
2. `Deprecate` / `Copy` / `Show` / `Citation` 的落盘效果。
3. `reference.dat` `+0` 字段与 7 个 label 槽位的完整触发方式
   （需要先用 `Select` 把正文选中片段标成 Author/Date/… 再 Edit，才能看到 +8..+0x1C）。
4. `+114..117` 的语义（已排除 references 嫌疑）。

---

# R8 调研的三处修正（2026-12-02，agent-37 复核字节级证据）

原报告在下面三点上表述不准，实现时应按这一版：

## 1. 建引用时标题文本要注册**两次**

原报告只写了「Text 注册表里作为元素标题的那份活文本」，实际是**两个同槽位节点**：

```
证据 work/r3c/evidence/registry_Text.mem 的 T18：use=2 lst=52
     Text.lst node52 = (7, 51) -> node51 = (7, 0)   链 = [7, 7]
```

所以写实现时 `useCount` 要置 **2**、`lstRelated` 链上要挂 **2 个同槽位节点**。
只注册一次的话原版读到的链长不对。

## 2. 删引用时 `Reference.rtx` 会被墓碑化（不是「不变」）

原报告说「`.rtx` / `.lst` / `reference.dat` / Text / 标题都不变」，**只对了尺寸**：

```
registry_Reference.rtx   174 B，第 2 成员那 45 字节 = 45 个 0x02
registry_Reference.mem   rec2 = use=0, off=0, **len=45 保留**, lst=0
```

即：**`rtxLength` 不清零**（保留 45），物理字节被 `0x02` 覆盖。
这与 `smmedia.DeleteMedia` 的注释「rtx 里对应名字字节填 0x02」是同一套约定。

**通用规则**（agent-37 顺带发现）：`registry/*.rtx` 用 **`0x02` 当空洞填充**。
EXTEST 的 `Text.rtx` 里就有 5 段 `0x02` 长游程（最长 1918 B）；
`Text.mem` 中 `off=0` 且 `len>0` 的记录就是墓碑 —— 物理字节被覆盖但长度保留。
**写实现时必须沿用这个约定，否则原版校验会看到脏区。**

## 3. 删引用会改 `Text.mem`

```
r3c_after3 vs r3c_after4：只有 Text.mem 的哈希变了（尺寸都没变）
```

含义是标题文本 `useCount 2 -> 1`，`lstRelated` 从 55（链长 2）挪到 54（链长 1）使其自洽。
`Text.rtx` / `Text.lst` / `Text.ptr` 与元素标题本身不变。

所以「删引用」的完整写入集合是：

```
info/ElementInfo.dat        +44 -> 0（+2 title 不变）
registry/Reference.mem      rec 墓碑化：use=0, rtxOff=0, rtxLen**保留**, lst=0
registry/Reference.rtx      该成员那段字节填 0x02
registry/Reference.ptr      移除成员号
registry/Text.mem           标题成员 useCount -1、lstRelated 挪到短链
```

## 4. 附带发现：原版会复用被释放的 Text 成员

证据里 T15 在第一次 Edit 时被释放（`use=1->0, off=0, len=40`），
随后「新建元素 14」时又被重新启用（`off=3583, len=45`，内容换成 THIRD 文本）。
我们的实现如果一律追加新成员，**语义仍然正确但不逐字节相同**。
这一条写进报告备查，不算 bug。

## 5. 图片组的现实：没有可复用的实现

- 可复用的是**路径查找**：`smelwindmedia.ElMediaImagePath(AColl, RegistryId, Path)`、
  `smmedia.MediaFilePath(mkImage, ...)`（按 `Image.mem +22 fileSlot` 找 `elements\<slot>.<ext>`）
- `ElWindReadComponents` / `ElWindWriteComponentsEx` 可以读写 `compon.dat`
- **`uImgScaler` / `uRotateForm` / `uImgDown` 目前全是 `DispatchAction` 空壳** ——
  不要把「有这个名字的单元」误当成「有实现」
- 缩放/裁剪/转码要用 `TBitmap` + `StretchDraw` + `TJPEGImage`/`TPortableNetworkGraphic` 自己写
