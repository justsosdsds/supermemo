# 元素删除 / 恢复 / 移动 / 重命名：实现与验收报告

新增 `units/smelementops.pas`（1777 行）+ `tools/testelementops.pas`（948 行），
`units/smwrite.pas` 补了上层要复用的 contents 工具，`sm19.lpi` 登记了新单元。
测试 **148 项全过**；`testwrite`（66）、`testextract`（144）、`testcloze`（146）
三个既有回归也全过；`lazbuild --build-all sm19.lpi` 通过（35553 行）。

---

## 1. 接口

```pascal
unit smelementops;
uses Classes, SysUtils, smcollection, smwrite, smtextreg, smcomponwr, smnumcodec;

const
  SM_UNDO_FILE = 'smops.undo.dat';   { <collection>\info\ 下的撤销日志 }
  SM_DELETE_KEEP_PARENT = False;      { 死行是否保留 parent（默认清 0，见 §2.4） }

type
  TSMDeleteResult = record
    Ok: Boolean;
    Slot, ParentSlot, PrevSlot, NextSlot: Integer;  { 约定字段 }
    Message: string;
    { 扩展字段：恢复时用，不影响上面五个 }
    TitleId: Integer;                                { 删除前的 titleTextId }
    ComponPos: Integer;                              { 本单元不动它 }
    ContentsRowBefore: array[0..36] of Byte;         { 删除前的 contents 行 }
    DeletedCount: Integer;                           { DeleteSubtree 才 > 1 }
  end;

  TSMRestoreResult = record
    Ok: Boolean;
    Slot: Integer;
    Message: string;
    RestoredTitleId: Integer;
    RestoredCount: Integer;
  end;

function DeleteElement(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMDeleteResult): Boolean;                       { 有子元素 -> 拒绝 }
function DeleteSubtree(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMDeleteResult): Boolean;                       { 连子树一起删，一次落盘 }
function RestoreElement(ACollection: TSMCollection; Slot, ParentSlot, PrevSlot: Integer;
  out Res: TSMRestoreResult): Boolean;                      { 挂回原父的原位置 }
function RestoreSubtree(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMRestoreResult): Boolean;
function MoveElement(ACollection: TSMCollection; Slot, NewParent: Integer;
  AfterSlot: Integer; out Message: string): Boolean;         { AfterSlot=0 -> 首子；也用于重排 }
function RenameElement(ACollection: TSMCollection; Slot: Integer;
  const NewTitle: string; out Message: string): Boolean;
function InspectEmptySlots(ACollection: TSMCollection; out Detail: TStringList): Boolean;
function UndoDepth(ACollection: TSMCollection): Integer;
function LoadUndoLog(ACollection: TSMCollection; out Log: TSMUndoLog;
  out Err: string): Boolean;
```

**"有子元素"我选的是拒绝**（`Res.Message` 里写明有几个子元素），另外给了
`DeleteSubtree` 做整棵删除——一次落盘、一次验证，比让调用方循环调用
`DeleteElement` 少掉"删到一半父子已经不一致"的窗口。

`smwrite.pas` 新增（都是纯加法，唯一的行为改动是 `VerifyContents` 多了一个默认关闭的开关）：

```pascal
function ContentsRows(const Conts: TBytes): Integer;
procedure EnsureContentsRows(var Conts: TBytes; Needed: Integer);
function ContentsWord(const Conts: TBytes; Row, Field: Integer): Word;
procedure SetContentsWord(var Conts: TBytes; Row, Field: Integer; Value: Word);
function IsDeadRow(const Conts: TBytes; Row: Integer): Boolean;
procedure InsertAfterSibling(var Conts: TBytes; ParentSlot, AfterSlot, NewSlot: Integer);
procedure MarkRowDead(var Conts: TBytes; Row: Integer; KeepParent: Boolean);
procedure DetachRow(var Conts: TBytes; Row, Rows: Integer);        { 原来只是实现段内部函数 }
procedure BumpAncestors(var Conts: TBytes; StartRow, Delta, Rows: Integer);
function VerifyContents(const Conts: TBytes; out Detail: TStringList;
  SkipDeadRows: Boolean = False): Boolean;                        { 多了一个默认参数 }
```

`SkipDeadRows = True` 时把 `flags <> 0` 的死行只统计、不做"parent 必须在父链里"的检查
（仍然要求它们没有子元素、计数为 0）。默认 `False`，所以 `tools/testwrite.pas`
第 4 步"未改动的树必须校验失败"照旧成立（实测 `testwrite: 66 项 0 失败`）。
`smelementops` 落盘前跑的是"先严格、必要时才降级"的 `VerifyAfterChange`：
严格模式的错误里如果只有"死行不在父链里"这一类，才用宽松模式复核一次。

---

## 2. `emptyslots.dat` 的语义：**空 filespace 槽位集合**

### 2.1 结论

`info/emptyslots.dat` = **int32 数组，元素是"空 filespace 槽位号"，降序排列**；
它跟元素树没有关系，跟**存储槽位**（`elements\<n>.*` 这类按槽位编号的文件、
以及各 registry 的槽位）有关。槽位号 1..SlotCount 中，凡是在 `\elements\` 下没有任何
文件的槽位，就会出现在这个列表里。原版读它、写它、并在它对不上时**只警告不拒绝**。

### 2.2 证据 A：原版自己的字符串（静态证据，最硬）

`C:\supermemo\sm19.exe`（PE32, Delphi, 无 ASLR, ImageBase 0x400000）里，这条文件
名与一整组同单元的字面量挨在一起（UTF-16LE，文件偏移 → VA）：

| VA | 字面量 |
|---|---|
| 0x00A483DC | `\info\emptyslots.dat` |
| 0x00A45668 | `Error saving emptyslots.dat` |
| 0x00A44CC0 | `Error reading empty slots file` |
| 0x00A45F58 | `Error adding to empty filespace slots file` |
| 0x00A47B88 | `Original empty slots file reports %d slots` |
| — | `Creating the set of empty filespace slots` |
| — | `Checking for empty filespace slots` |
| — | `Inspecting %d filespace slots` / `Unused filespace slot count: %d` |
| — | `Vacant slot #%d reported as used` / `Slot #%d reported as unused` |
| — | `Warning! Files found at the unused Slot #%d` |
| — | `Error verifying slot allocation at Slot=%d` |

反汇编能对上函数结构（`0x00A44D00` = "建空槽集合"）：

```
cmp  dword [eax+0x18], 0x3e8      ; SlotCount > 1000 时显示进度
call 0x42974c                     ; 建目录
mov  eax,[0xa860cc] / call 0xa87e78   ; new 一个"槽位集合"对象（偏移 +5 = 计数）
loop i = 1 .. [Self+0x18]:
    call 0xa45d7c(Self, i)        ; 该槽位空 -> Add(i, True) 并打 "Vacant slot #%d ..."
call 0xa45590                     ; 最后 SaveToFile("\info\emptyslots.dat")
```

`0x00A45590` 是保存函数：`[Self+8]` 是集合对象，`[Self+0x14]` 是文件路径，
失败时 `mov eax, 0xA45668` → `Error saving emptyslots.dat`。
`0x00A44C1C` 是读取函数：文件不存在/读坏 → `0x00A44D00` 重建集合
（这就是 `Error reading empty slots file` → `Creating the set of empty filespace slots`）。

> 顺带说清一个容易踩的点：文件名里的 "slot" 是**存储槽位**，不是元素树的空槽。
> 元素树的空槽由 `ElementInfo.dat` 的 `titleTextId = -1` 表示，两者不是一回事。

### 2.3 证据 B：数据相关性（实测）

用 `InspectEmptySlots` 逐集合算"1..SlotCount 里没有 `\elements\` 文件的槽位，降序"
去比对文件内容（`tools/testelementops.pas` 第 13 步的输出）：

| 集合 | 槽位 | `\elements\` 有文件的槽位 | 空槽位（降序） | `emptyslots.dat` | 判定 |
|---|---|---|---|---|---|
| EXTEST_base | 3 | 2 | 4,3,1（SlotCount 取 4）| `[4,3,1]` | **MATCH**（逐位） |
| EXTEST | 13 | 1,2,3,4,5,6,8 | 13,12,11,10,9,7 | `[9,7]` | 陈旧 |
| 副本 A（本轮测试）| 5 | 2,3,4,5 | 1 | `[4,3,1]`（原样继承）| 陈旧 |

- `EXTEST_base` 是**逐位精确命中**：3 行元素记录，只有 `2.HTM` 一个文件，
  空的是 `{4,3,1}`，文件里正好是 `[4, 3, 1]`。注意 **4 > 元素行数 3**，
  这直接排除了"它是元素空槽列表"的猜测——元素的空槽集合不可能含 4。
- `EXTEST`（原版自己跑过 extract/cloze 的产物）`[9,7]` 恰好等于
  **"槽位数 = 9 时"** 的空槽集合：`{1..9} \ {1,2,3,4,5,6,8} = {9,7}`。
  此后原版又建了 10..13 四个槽位，但没有重写这个文件 → 所以是陈旧快照。
- 其余 20 多个集合（都是同一份母集合的副本）全都原样带着 `[4,3,1]`，
  不管它们自己的空槽集合是什么 → 说明这个文件**只在特定时刻**（保存/回收槽位/
  校验任务）被重写，不是每次元素变动都写。

### 2.4 所以我们维护不维护它？—— **不维护**，理由三条

1. `DeleteElement` 是**逻辑删除**：元素记录、`elements\<n>.HTM`、文本池、组件块全部留着，
   好让 `RestoreElement` 能把元素原样挂回去。既然槽位的文件还在，
   它就**没有**变成"空 filespace 槽位"，把它写进 `emptyslots.dat` 反而是错的。
2. 恢复要做到 `contents.dat` / `ElementInfo.dat` **逐字节回到删除前**（§3.2 实测通过）。
   要是删除时顺手改了 `emptyslots.dat`，恢复就得同时把它还原，可我们手里没有它的原字节
   （只能反推），逐字节就对不上了。
3. 原版自己就能容忍这个文件不对：读坏了会重建（`Error reading empty slots file` →
   `Creating the set of empty filespace slots`），对不上只警告
   （`Slot #%d reported as unused` / `Warning! Files found at the unused Slot #%d`），
   不是致命错误。实测也印证了：把删除后的副本交给原版（§4），原版载入它、
   建树、显示元素，全程没有一句警告，`emptyslots.dat` 一个字节都没被改。

原版真删元素时它会不会把槽位加进去？从 `Error adding to empty filespace slots file`
这条字面量看，会。但那属于"原版的删除会回收槽位"（所以原版删完不可恢复），
本工程走的是可恢复路线，两者不能混。要照抄原版语义时，
`InspectEmptySlots` 已经把"该怎么算"写成可直接复用的判定逻辑。

---

## 3. 测试结果（`tools/testelementops.pas`，148 项全过）

前置：把 `C:\supermemo\systems\EXTEST_base` 整棵复制到 `%TEMP%\smelementops_<时间戳>`
（原始集合一个字节没动，事后用 mtime 核对过），再用 `smextract.ExtractElement`
在 slot2 下造 3 个子元素（slot3/4/5），此时
`slot2: ccount=3 desc=3`、`root: ccount=1 desc=4`。

### 3.1 删除（中间子 / 首子 / 末子 / 唯一子）

删中间子 slot4：

```
dead row 4: flags=1 parent=0 first=0 last=0 prev=0 next=0 desc=0 ccount=0
slot2 的子元素 [3,5]；slot3.next=5；slot5.prev=3
slot2: first=3 last=5 ccount=2 desc=2；root: desc=3 ccount=1
slot4.titleTextId = -1；slot4.componPos 原值保留（2663）
VerifyContents: 5 rows, 1 root(s), 1 dead row(s), 5 check(s), 0 error(s)
```

删首子 slot3 → `first` 由 3 变 4，`[4,5]`；删末子 slot5 → `last` 由 5 变 4，`[3,4]`；
唯一子（另开副本 B，只造 1 个子元素）删掉后 → 父元素 `first=last=0`、
`ccount=0`、`desc=0`、`root.desc=1`。三种情形 `VerifyContents` 全过。

### 3.2 恢复：**逐字节相同**（任务要求的核心）

每次"删除 → 恢复"之后都做文件级 MD5 之外的逐字节比较：

```
[PASS] ElementInfo.dat 与删除前逐字节相同
[PASS] contents.dat    与删除前逐字节相同
[PASS] 撤销日志被清空（UndoDepth = 0）；恢复完 info\smops.undo.dat 整个文件被删掉
```

首子、末子、唯一子、移动、整棵子树五条路径上分别复验，全部 `[PASS]`。
恢复为什么能逐字节：撤销日志存的就是**删除前那一行的 37 字节原文** +
`titleTextId`，恢复时整行写回、按记录里的 parent/prev/next 反向接回，
祖先计数反向 +1，`titleTextId` 写回原值。

### 3.3 移动 / 重排 / 成环防护

```
MoveElement(5 -> 3, 首子)      : slot2 [3,4] / slot3 [5] / slot2 desc=3 / root desc=4
MoveElement(5 -> 2, after 4)   : 回到 [3,4,5] → contents.dat 逐字节回到原样
MoveElement(3 -> 2, after 5)   : 顺序 [4,5,3]
MoveElement(2 -> 3) / (2 -> 5) : 拒绝（会成环 / 移进自己的子树）
MoveElement(3 -> 2, 首子)      : 回到 [3,4,5] → 逐字节回到原样
```

### 3.4 重命名

- **等长**（`BBB second paragraph` → `XXX second paragraph`）：原地改 rtx 那几个字节，
  `mem` 不动，`titleTextId` 不变，`ptr` 里这条成员按排序键重新定位；读回正确。
- **变长/变短**（→ `a much longer renamed title`，20 → 27 字节）：新建一条文本记录
  （`smtextreg.AddTextLinked`，同时挂新 lst 节点、按排序键插进 `ptr`），
  元素记录 `+2` 指向新成员（实测 `6 → 15`）；读回正确，`VerifyChains` 空，
  `Text.ptr` 仍按排序键升序；`VerifyContents` 通过。
- 空标题被拒绝。

> 为什么变长时不原地改写：`Text.rtx` 不是密集布局，里面有大量被弃用的 `0x02` 填充块
> （`EXTEST_base` 2167 字节里，5 个 mem 记录只覆盖 168 字节）。顺序扫描重建会踩到填充块、
> 把别的成员的 `rtxOffset` 改坏（我试过，`TextPool` 读出来变成一串 `0x02`）；
> 而在末尾追加一条**同成员号**的记录也不行——`smcollection.TextPool` 按成员号线性认亲，
> 先出现的那条赢，标题读回来还是旧文本（也实测过）。原版自己换正文时同样是**新开成员**
> （旧记录字节被 `0x02` 覆盖、不再被成员号指向），这里沿用同一条路。

### 3.5 删除不碰文本池 / 组件块

删除前后比对 `registry\Text.rtx/.mem/.lst/.ptr` 与 `info\compon.dat`：**5 个文件全部逐字节相同**。

### 3.6 失败路径

删根元素、删越界槽位、删有子元素的元素、删已删的槽位、无撤销记录时恢复、
给已删元素改名、移动已删元素、移进越界父元素、移进自己、`after` 不是目标父的子元素
——10 条全部按预期被拒，且 `contents.dat` / `ElementInfo.dat` 没有留下
`.smops.tmp` / `.smops.bak` 残留文件。

### 3.7 回归

| 测试 | 结果 |
|---|---|
| `tools/testwrite.exe`（smwrite，含"未改动的树必须校验失败"）| 66 项 0 失败 |
| `tools/testextract.exe` | 144 项 0 失败 |
| `tools/testcloze.exe` | 146 项 0 失败 |
| `tools/testelementops.exe` | **148 项 0 失败** |
| `lazbuild --build-all sm19.lpi` | 35553 行编译通过（`units/smelementops.pas` 已登记为 Unit98）|

---

## 4. 原版验收（`C:\supermemo\sm19.exe <副本>`）

副本放在 **ASCII 路径**下（原版打不开非 ASCII 路径），脚本
`tools/shot_tree3.ps1`：启动 → 答掉启动的 `Question` 对话框 →
`TContents` 树发 `VK_MULTIPLY` 全展开 → 截图 → 只关掉自己启动的进程。

**删除后的副本 `C:\sm19work\SMDEL`**（5 行，slot4 已删）：

```
EXTEST
└ AAA first paragraph BBB second paragraph CCC third paragraph (2)   <-- 原本 3 个子元素
  ├ BBB second paragraph
  └ BBB second paragraph
```

截图 `shots/elementops_deleted_tree.png`。要点：
- 集合**正常载入**，没有数据损坏对话框（脚本专门检测 `TMsgDialog`：
  `no Error/Warning dialog after load`）；
- 父元素的子数直接显示 **(2)**，被删的 slot4 **不在树里**；
- 载入过程**没有修改任何一个字节**：把整个副本目录与运行前的备份逐文件比 MD5，
  `CHANGED/ONLY-NEW/ONLY-OLD` 三条全空（包括 `info\smops.undo.dat` 它在，也没报错）。

**恢复后的副本 `C:\sm19work\SMREST`**（同一份删除再 `RestoreElement`）：

```
EXTEST
└ AAA first paragraph BBB second paragraph CCC third paragraph (3)
  ├ BBB second paragraph
  ├ BBB second paragraph
  └ BBB second paragraph
```

截图 `shots/elementops_restored_tree.png`。子数回到 **(3)**，三个子元素都在，
原版同样无警告。元素窗口标题也正确（`TElWind` title =
`AAA first paragraph BBB second paragraph CCC third paragraph`）。

---

## 5. 遇到的问题

1. **`emptyslots.dat` 一开始完全反了**。`[4,3,1]`、`[9,7]` 看着像"空槽栈"，但
   `EXTEST_base` 的元素空槽只有 slot3，而 `4` 比元素行数还大。翻原版字面量才定位到
   "empty **filespace** slot"——它跟元素树无关。教训：**先看二进制里这条文件名周围
   还有哪些同单元的字面量**，比对着数据猜快得多（`dumpcoll.py`/`exestr*.py` 是这轮写的工具）。
2. **`smcollection.TextPool` 是线性扫描 rtx 的**，不是按 `mem` 的 `rtxOffset`。
   这让"在 rtx 末尾追加同成员号记录"的改名方案读回来还是旧文本——
   最后改成"等长原地改 / 变长新开成员"才自洽。
3. **`VerifyContents` 的严格性是既有契约**。我第一版把它改成"死行一律放过"，
   立刻把 `testwrite` 第 4 步（拿"未改动的树必须报 orphan"来证明校验有效）弄红了。
   改成默认严格 + `SkipDeadRows` 可选开关，两边都满足。
4. **死行的 `parent` 清 0 而不是照抄原版**。原版删完留着 `parent=旧父`
   （`EXTEST` 的 slot12/13 都写着 7），但那会让"有 parent 却不在父链里"这条检查
   在删除后的集合上一直报错——而 `smextract`/`smcloze` 落盘前都要跑它。
   清 0 后死行就是个"没有子元素的根"，`VerifyContents` 当 root 统计但不报错，
   原版也照样正常（§4 实测）。想照抄原版时把 `SM_DELETE_KEEP_PARENT` 打开。
5. **恢复必须靠撤销日志**。`titleTextId` 一改成 -1，元素身份就丢了；`TSMDeleteResult`
   的约定字段里没有它，所以删除时往 `info\smops.undo.dat` 追加
   （8 字节 magic + 版本 + 条数，每条 45 字节：slot / titleTextId / 原 contents 行）。
   原版不认识这个文件（§4 实测），恢复完日志空了就把它删掉，集合里不留痕迹。
   风险点写在文件头：**如果删完之后又用原版改过这个集合、且槽位被复用**，
   `RestoreElement` 会先校验 `titleTextId = -1` 与 `flags = 1`，不满足就拒绝，不会覆盖。
6. **`Pascal` 两个小坑**：`p` 和 `P` 是同一个标识符（我把 `Paths: TSMCollectionPaths`
   和整数 `par` 撞在一起，FPC 直接报 Duplicate identifier）；
   函数参数 `PrevSlot` 与局部变量 `prevSlot` 同理。
7. **原版 GUI 自动化**：`TContents` 里是 `TVirtualStringTree`，点坐标很容易点歪
   （我一开始连点两下把右键菜单点出来了）。改用"给树句柄 PostMessage `VK_MULTIPLY`
   全展开"就稳了；`C:\sm19work\shots` 目录不存在时 `Bitmap.Save` 会报
   GDI+ generic error，看着像截图代码坏了，其实是目录没建。
8. **没做成的实验**（如实记录）：本想用原版自己的 Delete 命令删一个元素、
   正常退出后看它怎么写 `emptyslots.dat`（是不是把槽位追进去）。脚本
   `tools/sm_delete_probe.ps1` 能开图、能定位删除按钮，但点下去弹了一个
   `Error!` 对话框（其正文不在子窗口文本里，抓不到），集合状态没变。
   结论没拿到，所以 §2.4 的"原版删除会把槽位加进 emptyslots"只按字面量
   `Error adding to empty filespace slots file` 推定，标为**推定、未实测**。

---

## 6. 复现

```powershell
# 编译单元 + 测试
cd F:\Projects\逆向\sm19src\tools
C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe -Mobjfpc -Fu"..\units" testelementops.pas
.\testelementops.exe                       # -> tools\testelementops_out.txt（UTF-8 BOM）

# 整工程（含 sm19.lpi 里新登记的 smelementops）
C:\lazarus\lazbuild.exe --build-all F:\Projects\逆向\sm19src\sm19.lpi

# 原版验收（副本必须在 ASCII 路径下）
Remove-Item -Recurse -Force C:\sm19work\SMDEL -ea SilentlyContinue
powershell -File tools\shot_tree3.ps1 -Collection 'C:\sm19work\SMDEL' -OutPrefix 'C:\sm19work\shots\del'
```

产物：`C:\sm19work\SMDEL`（删除态）、`C:\sm19work\SMREST`（恢复态）、
`C:\sm19work\shots\{del4_tree,rest_tree}.png`。
