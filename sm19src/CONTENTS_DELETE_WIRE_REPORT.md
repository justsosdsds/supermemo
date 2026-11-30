# Contents 树「删除 / 撤销删除 / 移动」接线报告

对象：`units/uContents.pas`（唯一被修改的文件）
二进制：`sm19.exe`（`C:\lazarus\lazbuild.exe sm19.lpi` 重新链接，md5 `20D914DC…`，02:04:54）
源码 md5：`52A7A22CA3FF6256491E285888F872F5`（87567 字节，UTF-8 无 BOM）
diff：`427 insertions(+), 22 deletions(-)`

---

## 1. 改了哪些地方

全部改动集中在 `units/uContents.pas` 一个文件里，`smelementops.pas` / `.lfm` / `sm19.lpr` /
其余单元一个字节都没动。项目 `sm19.lpi` 里 `smelementops` 早已登记为 `Unit98`，不需要再加。

| # | 位置 | 改动 |
|---|---|---|
| 1 | `implementation uses` | 加 `smelementops`（只加在 implementation，接口段不引入新依赖） |
| 2 | 类私有段（字段，加在原有字段末尾） | `FAutoDelete` / `FAutoDeleteDlg` / `FAutoUndo` / `FAutoMove`（自动化钩子） |
| 3 | 类私有段（方法声明） | `DeleteSlotGUI` / `SlotAlive` / `ChildCountOfSlot` / `UndoDeleteDialog` / `UndoDeleteClick` / `MoveDialog` / `MoveSlotTo` / `MenuDeleteClick` / `MenuMoveClick` |
| 4 | `EnsureTreeMenu` | 运行时补三项到 `PopupMenu1` 的 `T&ree` 子菜单：`&Delete selected element...`、`&Undo last delete`、`&Move to parent slot...`（`.lfm` 里 156 个原菜单项一个不动） |
| 5 | `DeleteDialog`（整块重写） | 旧实现是「确认 → 弹尚未实现 → 写日志」。新实现 = `DeleteSlotGUI(SelectedSlot, False)` |
| 6 | 新增 `DeleteSlotGUI` | 真正的删除入口：叶子 → `DeleteElement`；有子元素 → 先提示再 `DeleteSubtree`；失败弹 `res.Message`；成功后 `Refresh` + 选回父元素 + 让 Element 窗口跳到父元素 + 状态行写 undo 深度 |
| 7 | 新增 `SlotAlive` / `ChildCountOfSlot` | 判死槽（`titleTextId = -1` 或 contents 行 `flags <> 0`）；子元素个数按**子链**（`FirstChild → NextSibling`）数，链断了才退回 `ChildCount` 字段 |
| 8 | 新增 `UndoDeleteDialog` + `UndoDeleteClick` + `UndoRowParentOf` / `UndoRowPrevOf` | 「撤销最近一次删除」。见 §2.3（`smelementops` 没有「恢复最近一条」的单函数，这里用 `LoadUndoLog` + `RestoreElement`/`RestoreSubtree` 拼出来） |
| 9 | 新增 `MoveDialog` / `MoveSlotTo`，`MIMoveElementClick` 改写 | `MIMoveElement`（右键 `&Move`）原来只 `DispatchAction`（弹「尚未实现」），现在接 `MoveElement` |
| 10 | `FormCreate` + `RunAutoOp` | 新增四个自动化参数：`--contents-delete=SLOT`、`--contents-delete-dlg=SLOT`、`--contents-undo`、`--contents-move=SLOT,PARENT[,AFTER]`。注意 `--contents-undo` 是**开关式**参数（无值），`CmdValue` 只认 `--name=value`，所以用 `HasCmdFlag` 判断 |
| 11 | `DeleteClick` 注释 | 去掉「smelementops 还没写出来」的说法（函数体没变，仍是 `DeleteDialog`；工具栏 `Delete` 按钮和 `MIDelete` 在 `.lfm` 里都指向它） |

**重命名没有统一到 `smelementops.RenameElement`**（任务里标为可选）：本单元原有的私有
`RenameElement` 已经由 Agent S 验证过（写文本池 + 改 `titleTextId`），改成调 `smelementops`
的版本收益不大、风险不小，保持原样；`RenameElement` 这个名字在方法体里按 Pascal 作用域规则
解析成方法本身，和 `smelementops` 的同名函数不冲突（编译已验证）。

---

## 2. 三种情况的实际行为

测试副本（ASCII 路径，原版才能打开）：`C:\sm19work\CNT_F1`、`CNT_F2`、`CNT_F3`，
都从 `C:\supermemo\systems\EXTEST` 复制（81 个文件，13 行 contents / 13 条 ElementInfo）。
基线：`ElementInfo.dat = B021D56F…`、`contents.dat = FE0D57B0…`。

### 2.1 删除叶子元素（`Topic #11`，slot 6）

* 路径：`--contents-delete-dlg=6` → 选中 slot 6 → **真实** `DeleteDialog` → 上面那张
  「Delete element」确认框 → 点 Yes。
* 日志（`contents_tree.log`）：

```
01:57:00.161 auto-delete-dlg: slot=6 (dialog path)
01:57:03.629 DeleteSlotGUI: slot=6 kids=0 auto=False -> [deleted slot 6 (titleTextId 11), was child 5/0 of slot 2]
01:57:03.652 DeleteSlotGUI: parent=2 prev=5 next=0 deleted=1 undoDepth=1
01:57:03.666 reload CNT_LEAF slots=13 order=13
```

* 树里消失：`Topic #11  AAA first paragraph  CCC third paragraph` 从 `Topic #4` 下面没了，
  状态行 `11 live → 10 live / 13 slots`，选中自动落到父元素 `Topic #4`（Element 窗口也跳过去）。
* 落盘：**只动了三个文件**（与删除前逐文件 MD5 比对）：
  `info/ElementInfo.dat 9C6639E5…`、`info/contents.dat 8BBFE589…`、
  **新增 `info/smops.undo.dat` 61 字节**（16 字节头 + 1×45）。
  文本池 / 组件块 / 其它文件一个字节没变。

### 2.2 拒绝删有子元素的元素（提示「有子元素」）

`DeleteElement` 本身会拒绝（`slot N still has M child element(s); delete them first or use
DeleteSubtree`），所以 UI 先问一句再走 `DeleteSubtree`：

* 提示原文（截图 `cnt_del_branch_dialog.png`）：
  `Delete the branch under this element?` / `This element has 4 child element(s).
  DeleteElement would refuse it; DeleteSubtree removes the element together with all its
  descendants.` / `Every removed element is written to info\smops.undo.dat …`
* 点 Yes 后：`DeleteSlotGUI: slot=2 kids=4 auto=False -> [deleted slot 2 and 4 descendant(s)
  (5 elements), was child of slot 1]`，`undoDepth=5`，`smops.undo.dat` 241 字节
  （16 + 5×45）。树里整枝消失，只剩另一个分支。
* 另一条拒绝路径（根元素）：`--contents-delete-dlg=1` → 提示后点 Yes →
  `Delete failed / slot 1 is the root element (parent = 0); the tree must keep a root`，
  集合一个字节没变（`ElementInfo.dat` 仍是基线值）。

### 2.3 撤销删除

`smelementops` 只暴露 `UndoDepth` / `LoadUndoLog` / `RestoreElement` / `RestoreSubtree`，
没有「恢复最近一条」的单函数。这里按日志语义拼出来：

1. 日志是**追加**写的 → 最近一次删除在数组尾部；
2. 从尾部往前找第一条「现在还是死的」记录（已经恢复过的跳过）；
3. 该条若有同样死着的子记录 → 同属一次 `DeleteSubtree`，用 `RestoreSubtree` 整块挂回去；
   否则用 `RestoreElement(Slot, ParentSlot, PrevSlot)`，两个参数从日志里那条 45 字节记录的
   原始 contents 行读（`CT_PARENT` / `CT_PREV`）；
4. 恢复失败（父/兄弟已被删）`RestoreCore` 会**先校验后落盘**，不会写坏数据，于是继续往前找。

**叶子撤销**（`CNT_F1`）：

```
02:05:54.774 UndoDelete: undoDepth=1 logEntries=1
02:05:54.792 UndoDelete: slot=6 subtree=False count=1 msg=[restored slot 6 (1 element(s)) as child 5/0 of slot 2]
```

撤销后 `ElementInfo.dat = B021D56F…`、`contents.dat = FE0D57B0…` ——**与删除前逐字节相同**，
`info\smops.undo.dat` 消失（`UndoDepth = 0` 时 `RestoreCore` 会删掉这个文件）。

**子树撤销**（`CNT_BRANCH`，一次删 5 个）：程序先试 slot 6、5、4、3，各自返回
`the former parent (slot 2) is deleted as well; restore it first`（明确拒绝，未写盘），
最后试 slot 2 成功：

```
02:00:23.545 UndoDelete: slot 6 not restorable: the former parent (slot 2) is deleted as well; restore it first
02:00:23.603 UndoDelete: slot=2 subtree=True count=5 msg=[restored slot 2 (5 element(s)) as child 0/7 of slot 1]
```

整枝回来，`ElementInfo.dat` / `contents.dat` 同样回到基线字节，undo 文件被删。

### 2.4 移动（附加，任务里是可选）

`Tree > Move to parent slot...` 问「父槽位」或「父槽位,兄弟槽位」，走 `MoveElement`。
回归：`--contents-move=6,7`（挂到 slot 7 下）再 `--contents-move=6,2,5`（挂回 slot 2 的
slot 5 之后），两次都成功，往返后 `contents.dat` 与原始 EXTEST **逐字节相同**（diff = 0 字节）。

---

## 3. 截图（`shots/`）

| 文件 | 内容 |
|---|---|
| `cnt_del_leaf_before.png` | 删除前：11 live / 13 slots，选中 slot 6（`Topic #11`） |
| `cnt_del_leaf_dialog.png` | 确认框「Delete element」：标题 + 节点文本 + Yes/No |
| `cnt_del_leaf_after.png` | 删除后：`Topic #11` 消失、10 live / 13 slots、选中落到父元素 slot 2 |
| `cnt_del_branch_dialog.png` | 「Delete branch」：**This element has 4 child element(s) …** |
| `cnt_del_branch_before.png` / `cnt_del_branch_after.png` | 整枝删前 / 删后 |
| `cnt_del_root_refused2_dialog2.png` | 删根被拒：「Delete failed — slot 1 is the root element …」 |
| `cnt_undo_leaf_before.png` / `cnt_undo_leaf_after.png` | 撤销前（少一个子元素）/ 撤销后（`Topic #11` 回来，11 live） |
| `cnt_undo_branch_after.png` | 子树撤销后：整枝 5 个元素全部回来 |
| `cnt_move_6_to_7_after.png` | 移动后：`Topic #11` 出现在 `Topic #15` 分支下 |
| `orig_cnt_del_tree.png` | **原版**打开「叶子已删」副本的 Contents 树 |
| `orig_cnt_branch_tree.png` | **原版**打开「整枝已删」副本的 Contents 树 |

---

## 4. 原版验收（`C:\supermemo\sm19.exe <副本>`，副本放在 ASCII 路径）

`tools/shot_tree3.ps1`（发 `VK_MULTIPLY` 全展开）+ `tools/shot_tree2.ps1`（检查有无错误框）。

* **叶子删除态**（`CNT_F1`，slot 5 已删）：原版正常载入，`no Error/Warning dialog after load`；
  树里 `AAA first paragraph BBB second paragraph CCC third paragraph (3)`，被删的
  `Topic #10` 不在，子数从 4 掉到 3。截图 `orig_cnt_del_tree.png`。
* **整枝删除态**（`CNT_F2`，slot 2 + 4 个后代共 5 个已删）：原版正常载入，
  `no Error/Warning dialog after load`；树里只剩另一个分支（`(6) (4)`）。截图
  `orig_cnt_branch_tree.png`。
* 原版载入**不改元素数据**：跑完 `info/ElementInfo.dat`、`info/contents.dat` 的 MD5
  与跑之前完全一样（`47BAD28E…` / `4B5AECE9…`）。原版照常重写自己的 `stats/*`、
  `collection.ini`、`info/*.sub` ——这是它的固有行为，与本次改动无关。
* 原版不认识 `info\smops.undo.dat`，带着这个文件打开也不报错（与 Agent T 的结论一致）。

---

## 5. 遇到的问题

1. **`lazbuild sm19.lpi` 第一次链接失败（error code 5）**：不是代码问题，是兄弟 agent 的 UI
   测试进程正好在跑 `F:\Projects\逆向\sm19src\sm19.exe`，文件被占。等它退出后重跑即通过。
   期间用一个临时 `sm19_cntdel.lpi`（只把 `Target Filename` 改成 `work/sm19_cntdel`）出了个
   测试二进制，**用完已删除**，项目文件没留下任何改动。
2. **PS 5.1 的编码坑（本次最大的坑）**：改一个局部变量名时用了
   `Get-Content -Raw` + `Set-Content -Encoding UTF8`，PS 5.1 用系统代码页 936 读无 BOM 的
   UTF-8 文件，把**整个文件的中文注释**重编码成了「鍘熺増…」这种双重编码。
   已从改动前备份 `work/uContents.pas.before_delete_wire` 重放全部补丁修好
   （用 .NET 的 `ReadAllText/WriteAllText(UTF8)`，脚本 `work/reapply_ucontents.ps1` 可复现），
   最终文件 md5 `52A7A22C…`、首字节是 `u`（无 BOM）、乱码残留 0 处、编译通过、功能回归全过。
   教训：改 Pascal 源码不要走 PS 的文本 cmdlet，用 `edit` 工具或 .NET API。
3. **`Parent` 是 `TForm` 的属性**：`MoveDialog` 里局部变量不能叫 `parent`
   （`Duplicate identifier "Parent"`），改名 `newPar`。同理函数返回值声明要写
   `function`，我一开始把 `MoveSlotTo` 写成了 `procedure … : Boolean`。
4. **`--contents-undo` 一开始不生效**：`CmdValue` 只匹配 `--name=value`，裸开关匹配不上，
   换了 `HasCmdFlag` + `CmdValue(...,'1')` 才有效（`--contents-add=` 这类带值的照旧）。
5. **LCL 对话框的子按钮取不到文本**：`MessageDlg` 生成的 `TButton` 窗口 `GetWindowText`
   返回空串，没法按标题找「Yes」。脚本改成找不到就 `PostMessage` 回车（默认按钮就是 Yes），
   实测能点中；要验证提示文本本身，靠 `PrintWindow` 截图 + 人眼看。
6. **`PopupMenu1` 的截图没拿到**：`T&ree` 子菜单是运行时追加在原版 156 项菜单的**末尾**，
   右键后弹窗很长、需要 End+Right 才能展开子菜单。LCL 的弹窗不是独立的顶层窗口
   （`EnumWindows` 抓不到），坐标/键盘模拟两轮都没成，**这条截图没做成**（如实记录）。
   菜单项本身的证据是代码 + `EnsureTreeMenu` 的调用链，功能入口另外用 `--contents-*`
   参数走的是同一段处理函数（`DeleteSlotGUI` / `UndoDeleteDialog` / `MoveSlotTo`）。
7. **`MIMoveElement` 原来接的是 `DispatchAction`**，会弹 `Not implemented yet`。
   已改成 `MoveDialog`；`MIRename`（Agent S 做的 `RenameDialog`）不动。
8. **删除后 Element 窗口的落点**：逻辑删除后 `titleTextId = -1`，如果 Element 窗口还停在
   被删槽位上会显示 `(empty slot)`。所以删除成功后显式 `SelectSlotInTree(父元素)` +
   `ElWind.ShowElement(父元素)`；撤销后同样跳回恢复出来的槽位。

---

## 6. 复现

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi                      # 编译（已通过）

# 副本（ASCII 路径）
robocopy C:\supermemo\systems\EXTEST C:\sm19work\CNT_F1 /MIR

# 删除（真实对话框；脚本会自动点 Yes 并截图）
.\work\cnt_del_run.ps1 -AppArgs '--open=C:\sm19work\CNT_F1','--contents','--contents-delete-dlg=6' `
  -ShotPrefix 'F:\Projects\逆向\sm19src\shots\cnt_del_leaf' -ClickYes -Exe 'F:\Projects\逆向\sm19src\sm19.exe'

# 撤销
.\work\cnt_del_run.ps1 -AppArgs '--open=C:\sm19work\CNT_F1','--contents','--contents-undo' `
  -ShotPrefix 'F:\Projects\逆向\sm19src\shots\cnt_undo_leaf' -Exe 'F:\Projects\逆向\sm19src\sm19.exe'

# 原版验收
.\tools\shot_tree3.ps1 -Collection 'C:\sm19work\CNT_F1' -OutPrefix 'F:\Projects\逆向\sm19src\shots\orig_cnt_del'
```

辅助脚本（都在 `work\`，不进项目编译）：`cnt_del_run.ps1`（起进程 / 抓窗 / 抓对话框 / 点 Yes /
截图）、`cnt_menu_shot.ps1`（右键菜单截图尝试）、`reapply_ucontents.ps1`（从备份重放补丁）。

## 7. 边界确认

* 只改了 `units/uContents.pas`；`git status` 里其余 `M` 的单元（`uElParamDlg` / `uMyFindDlg` /
  `uMyReplaceDlg` / `uPostponeDlg` / `uPriorityDlg` / `uSpreadPrioritiesDlg` / `uStats`）是别的
  agent 的改动，我没碰。
* `smelementops.pas`、`sm19.lpr`、任何 `.lfm`、`sm19.lpi` 都没有改。
* `C:\supermemo\systems\EXTEST` 只用 `robocopy` 读过（只做副本）。
* 用户的 `sm19` PID **38796**（`C:\SuperMemo\sm19.exe`）全程没动。
* 没有 `git commit` / `git push`。
