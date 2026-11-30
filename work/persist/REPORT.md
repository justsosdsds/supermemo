# EX_PERSIST 端到端验证报告：生成 → 原版打开 → 修改 → 关闭 → 重开

日期：2026-11-30 21:20–21:41
集合：`C:\supermemo\systems\EX_PERSIST`（新建副本，源 = `EXTEST_base`）
原版：`C:\supermemo\sm19.exe`（未被修改、未被反编译，正常 GUI 使用）
工作目录：`F:\Projects\逆向\work\persist\`（脚本、日志、截图、哈希表都在这里）

---

## 0. 一句话结论

**数据层没有丢失、没有损坏。** 原版打开我们生成的集合、在正文里插入字符、关闭、再打开后：
元素数仍是 4、正文包含新插入的 `ZZ`、Cloze 挖空标记仍在、四条 `contents.dat` 记录的
父子/首末子/兄弟/后代计数全部逐字节不变。

原版确实改写了 8 个数据文件（正文换名 + 注册表重写 + 组件 registryId + 空槽表），
但改写是自洽的：重开后原版渲染出的正是改写后的内容。

---

## 1. 生成 → 打开 → 修改 → 关闭 → 重开 的完整序列

```powershell
$py = 'C:\Users\25335\AppData\Local\Programs\Python\Python312\python.exe'

# 1) 新建副本（不碰 EXTEST / EXTEST_base / EX_VERIFY / ABC of SuperMemo 19）
Copy-Item 'C:\supermemo\systems\EXTEST_base' 'C:\supermemo\systems\EX_PERSIST' -Recurse

# 2) Extract + Cloze
cd 'F:\Projects\逆向\tools'
& $py sm_extract.py 'C:\supermemo\systems\EX_PERSIST' 4 "BBB second paragraph"
#   -> slot 3, title_id 6, comp_pos 2578, reused True, markup True
& $py sm_cloze.py   'C:\supermemo\systems\EX_PERSIST' 4 "second"
#   -> slot 4, title_id 8, item_text_id 7, kw_text_id 9, comp_pos 2663

# 3) 清掉 commit_files 留下的写锁（已知问题，原版启动会因此报错）
Remove-Item 'C:\supermemo\systems\EX_PERSIST\.sm-write.lock' -Force

# 4) 生成态快照（开工前必须留一份，后面所有对比都基于它）
Copy-Item 'C:\supermemo\systems\EX_PERSIST' 'F:\Projects\逆向\work\persist\gen' -Recurse

# 5) 原版打开：python work\persist\phase_b.py（内含启动 + 关弹窗 + 输入 + 截图）
# 6) 修改：在元素窗口的 HTML 组件里点击 → 输入 "ZZ"
# 7) 关闭：对 TElWind 窗口 PostMessage WM_CLOSE（等价 Alt+F4），进程 2 秒内 rc=0 退出
# 8) 重开：python work\persist\phase_e.py → 截图 + 再关闭
```

GUI 驱动脚本（全部在 `work\persist\`，`tools\` 一个字节都没动）：

| 脚本 | 作用 |
|---|---|
| `smgui.py` | window 枚举 / SendInput / 截图 / 启动 sm19 的公共库 |
| `phase_a.py` | 第一次尝试（无有效编辑，见 §7.3） |
| `phase_b.py` | 打开 + 关弹窗 + 点击正文 + 输入 ZZ + Ctrl+S + 报告磁盘状态 |
| `phase_c.py` | 关掉误开的 Find 对话框、用 BM_CLICK 关掉 retention 报表窗、聚焦元素窗口、注入字符 |
| `phase_d.py` / `close2.py` | 快照哈希 + 干净关闭（WM_CLOSE，遇框回车） |
| `phase_e.py` | 重开 + 截图 + 快照 |
| `verify_visual.py` / `verify_visual2.py` | 重开后逐个显示 element 2/3/4 并截图（后者可传集合路径） |
| `make_naming_test.py` / `naming_test.py` / `naming2.py` / `naming3.py` | 正文文件命名实验（§7.1） |
| `analyze.py` / `_comp_parse.py` | 离线字段级 diff |

截图证据：`work\persist\a01_opened.png`（首次打开）、`c03_typed.png`/`c03_zoom.png`（输入 ZZ 后）、
`e01_reopened.png`/`e01_zoom.png`（重开后）、`v_e2.png`/`v_e3.png`/`v_e4.png`、
`v_EX_GEN2_e2/e3/e4.png`（未编辑基线对照）。
哈希表：`hash_gen.csv`、`hash_after_edit.csv`、`hash_after_close.csv`、`hash_reopened.csv`、
`hash_final.csv`、`hash_after_visual.csv`。

---

## 2. 生成后 vs 重开后：四项一致性

| 检查项 | 生成后 | 重开后 | 结论 |
|---|---|---|---|
| 元素数量 | 4（`ElementInfo.dat` 472 B = 4 × 118） | 4，**逐字节相同**（`9BF1D440…` → `9BF1D440…`） | ✅ 一致 |
| 父子关系 | `contents.dat` 148 B，4 行：(0,0,2,0,2,0) / (1,0,3,0,4,0) / (2,0,0,0,0,1) / (2,0,0,0,0,0) | **逐字节相同**（`2FD5BD4A…`） | ✅ 一致 |
| 正文内容 | `AAA first paragraph / BBB [█] paragraph / CCC third paragraph` | `AAA first paragraph / ZZBBB [█] paragraph / CCC third paragraph` | ✅ 保留了原版插入的 `ZZ` |
| Cloze 标记 | `<SPAN class=cloze>[...]</SPAN>`（父），`[...]` 渲染为黄色块 | 黄色 `[...]` 块仍在（`e01_zoom.png`） | ✅ 一致 |
| Cloze 子 Item | slot4，title 8，组件 rid `[7, 9]`（双组件） | 未变，`4.HTM` 135 B 逐字节相同 | ✅ 一致 |
| Extract 子 Topic | slot3，title 6，组件 rid `[6]` | 未变，`3.HTM` 109 B 逐字节相同 | ✅ 一致 |
| 树结构（sm_nav tree） | Concept#1 → Topic#4 → {Topic#6, Item#8} | 完全相同 | ✅ 一致 |
| `compare_collections.py gen EX_PERSIST` | — | 57/65 通过；8 项 FAIL 全部是「正文换名 + 注册表记录移位」的**预期**差异 | ✅ 见 §4 |

原版窗口标题（重启后）仍是 `AAA first paragraph BBB second paragraph CCC third paragraph`——
这是元素 **titleTextId=4** 的文本，原版**没有**跟着正文更新标题（原版自己的行为，不是我们的问题）。

---

## 3. 原版改写了哪些文件（大小变化）

`生成态 → 一次「打开+编辑+关闭」`（`hash_after_close.csv`），以及到全部验证结束的最终态：

| 文件 | 生成 | 编辑+关闭后 | 最终 | 说明 |
|---|---|---|---|---|
| `elements\1.HTM` | — | **121（新建）** | 121 | 编辑后的父正文（含 `ZZBBB` 和 cloze span） |
| `elements\2.HTM` | 119 | **删除** | — | 原父正文被原版用新文件名重写后删掉 |
| `info\compon.dat` | 2779 | 2779（内容变） | 2779 | 只有 slot2 组件块的 `+74` 处 `int32 registryId` 由 **2 → 3** |
| `registry\Text.rtx` | 2450 | **2520** | 2520 | 删掉旧记录 id 2（140 B）、末尾新增记录 id 3（编辑后的纯文本，含 `[...]`），其余记录文本未变但**在文件中的顺序被重排** |
| `registry\Text.lst` | 120 | **128** | 128 | 15 → 16 个 8 字节成员（新增一条） |
| `registry\Text.ptr` | 32 | 32（顺序变） | 32 | `[2,0,0,0,7,…]` → `[7,0,0,0,3,…]`，原版重新排序 |
| `registry\Text.mem` | 270 | 270（内容变） | 270 | 第 1/2 条 30 字节使用记录内容互换式更新（useCount/offset/length） |
| `info\emptyslots.dat` | `04 00 00 00 03 00 00 00 01 00 00 00` | `… 02 00 00 00` | 同左 | 第三个 uint32 `1 → 2`（内部槽位提示，非元素数据） |
| `collection.ini` | 3411 | 3411 | 3410 | 仅 `Time=` 计时值变化（后续再开一次少了 1 字节尾随空白） |
| `info\priority.sub` | 8 | 8 | **16** | 原版把优先级表补成 4 个 int32（"Element missing from the priority queue" 问题框选 Yes 之后） |
| `info\history.sub` | 12 | 12 | **16** | 同上；另外**集合打开期间**此文件被截成 8 B，关闭时恢复（见 §7.4） |
| `stats\*`（burden/topicburden/time/tim/memorized…） | — | 改写 | 改写 | 旧统计升级 + 重新统计 |
| `reports\Collecting retention data.txt` | 418 | 2215 | 5890 | 每次打开追加一轮 `Cannot copy …RepetitionHistory.dat` 错误 |
| `reports\Generating repetition history subsets.txt` | 404 | 删除 | — | 旧统计升级时清掉 |
| `history\2026\11 (Nov)\Nov 21/22, 2026.sub` | 4 / 8 | 删除 | — | 旧统计升级时清掉 |
| `recover\RepetitionHistory.dat` | 0 | 删除 | — | 旧统计升级时清掉 |
| `temp\Element#2-Component#1.htm` | — | 119（新建） | 删除 | 原版保存前的临时备份（内容是**旧**正文），下次关闭时自动清理 |
| `info\ElementInfo.dat` | 472 | **未变** | **未变** | 元素记录完全没动 |
| `info\contents.dat` | 148 | **未变** | **未变** | 树结构完全没动 |
| `elements\3.HTM` / `4.HTM` | 109 / 135 | **未变** | **未变** | 子元素正文没被碰 |

要点：**被改写的全是「正文缓存 + 注册表 + 统计」**；`ElementInfo.dat` 与 `contents.dat`
在接受一次真实编辑后依然逐字节不变 —— 这是我们写入格式正确的强证据。

---

## 4. 有没有数据丢失/损坏

**没有。**

- 4 个元素全在；3 个子元素/父元素关系全在；`kids`（后代数）一致。
- 父正文中原版插入的 `ZZ` 被完整持久化，Cloze 标记与 Extract 结构未被破坏。
- 子元素 `3.HTM`/`4.HTM` 未被原版触碰（字节相同），注册表中 item 的 HTML 文本（id 7）与
  关键词（id 9）未变。
- 旧记录 id 2 被删是**正确的垃圾回收**（编辑后该文本不再被任何组件引用），不是丢数据：
  它的内容已被新记录 id 3 取代（`AAA first paragraph \r\nZZBBB [...] paragraph\r\nCCC third paragraph`）。
- `compare_collections.py` 的 8 项 FAIL 全部可解释：
  1 项 `elements/ file set`（2.HTM→1.HTM）、6 项 `Text.rtx` 记录位置错位（工具按下标比，
  原版重排了顺序）、1 项 `priority.sub`（原版补齐到 4 项）。

仍未解决（**不影响正文/结构，属配套统计**）：`Cannot copy …\info\RepetitionHistory.dat`
每次打开报 8~12 次；见 §7.2。

---

## 5. 二进制字段级差异（精确）

```
info/ElementInfo.dat   SAME 472
info/contents.dat      SAME 148
info/compon.dat        DIFF 2779 -> 2779   仅 slot2 组件块 +74 (registryId) 02 -> 03
info/emptyslots.dat    DIFF 12   -> 12     [4,3,1] -> [4,3,2]
registry/Text.rtx      DIFF 2450 -> 2520   记录 id 序列 [1,5,2,4,6,7,8,9] -> [1,5,4,6,7,8,9,3]
registry/Text.lst      DIFF 120  -> 128
registry/Text.ptr      DIFF 32   -> 32     首项 2 -> 7（重排序）
registry/Text.mem      DIFF 270  -> 270    使用记录 1/2 内容更新
collection.ini         DIFF 3411 -> 3410   仅 Time=
```

组件块布局（`31 D4 | len | slot | count | skip | 43B reserved | N × 31B`，registryId 在组内
`+2+18` 处）经本次验证仍成立；`build_block` 写入的 `slot` 字段未被原版改动。

---

## 6. 复现命令（可直接抄）

```powershell
$py='C:\Users\25335\AppData\Local\Programs\Python\Python312\python.exe'
cd 'F:\Projects\逆向\work\persist'

# A. 重建实验集合
Remove-Item 'C:\supermemo\systems\EX_PERSIST' -Recurse -Force -ErrorAction SilentlyContinue
Copy-Item 'F:\Projects\逆向\work\persist\gen' 'C:\supermemo\systems\EX_PERSIST' -Recurse

# B. 打开 + 编辑 + 关闭（脚本自己启动、自己关闭自己启动的那个 sm19 进程）
& $py phase_b.py          # 打开、关弹窗、点正文、输入 ZZ、Ctrl+S，进程留活
& $py phase_d.py <上一步打印的 pid>   # 快照 + WM_CLOSE，rc=0 退出

# C. 重开验证
& $py phase_e.py                       # 打开 + 截图（标题、正文）+ snapshot；随后关闭
& $py verify_visual.py                 # 依次显示 element 2/3/4 并截图

# D. 离线比对
& $py analyze.py                       # 字段级 diff（对 gen vs C:\supermemo\systems\EX_PERSIST）
cd 'F:\Projects\逆向\tools'
& $py sm_nav.py 'C:\supermemo\systems\EX_PERSIST' tree
& $py compare_collections.py 'F:\Projects\逆向\work\persist\gen' 'C:\supermemo\systems\EX_PERSIST'
```

---

## 7. 过程中发现的问题（按重要性）

### 7.1 正文文件名不是稳定标识：`2.HTM → 1.HTM → 2.HTM`

原版读写 `elements\<n>.HTM` 的编号会变，实测三连跳：

| 状态 | 磁盘上的父正文 | 原版读的是哪个 |
|---|---|---|
| 生成态（我们写 slot 号） | `2.HTM` | 2.HTM —— 首开后能渲染 `<SPAN class=cloze>` 黄色块，而当时注册表文本是**无标记纯文本**，所以标记只能来自 `2.HTM` |
| 原版编辑关闭后 | `1.HTM`（`2.HTM` 被删） | 1.HTM —— 把 `1.HTM` 改成 `AAA1`、`2.HTM` 改成 `AAA2` 后重开，屏幕显示 `AAA1` |
| 再编辑一次（一次性副本） | `2.HTM`（`1.HTM` 被删） | — |

结论与建议：
- **生成端继续写 `<slot>.HTM` 是对的**（首开证明原版会读它）。
- 但**不能把 `<n>.HTM` 当作持久身份**：原版保存后会换号、删旧文件。任何离线工具在
  原版编辑过之后都必须重新列举 `elements\` 而不是假设文件名。
- 编号规则尚未确定。已排除：slot 号（会变）、组件组头里的 slot 字段（没变）、
  `ElementInfo` 各字段（逐字节没变）、`Text.rtx` 记录 id。与 `info/emptyslots.dat`
  第三个 uint32（1↔2 摆动）有相关性但未证实。**下一步**：在改写前后对比
  `collection.ini` 的 Layout/Contents 相关键，或用 Procmon 抓 `elements\*.HTM` 的
  打开路径，可一次定位。

### 7.2 `Collecting retention data` 报错窗不是模态框，Esc 关不掉

它是 `TProgressBox`（含一个 `TBitBtn` "Cancel"），Esc 无效，需要给 Cancel 按钮发
`BM_CLICK`（或对整个框 `WM_CLOSE`）；而且它会反复出现。它会**抢前台焦点**，
导致后续 `SendInput` 全部打到它身上。自动化顺序必须是：先关它 → 再 `SetForegroundWindow`
元素窗口 → 再点击/输入。

### 7.3 Ctrl+S 不是保存，而是 "Find elements"

第一次尝试时按 `Ctrl+S` 弹出 `TMyFindDlg`/`Find elements`。原版的提交时机是
**切换元素或关闭集合**，没有可用的 Ctrl+S 保存快捷键。因此在元素里输入字符后，
必须切换元素或关闭窗口才会落盘（本次是关闭时落盘）。

### 7.4 打开期间 `info\history.sub` 被截断（12 → 8 → 12）

集合**在打开状态**时该文件只有 8 字节，正常关闭后恢复成 12。若在打开期间采样哈希
（或原版崩溃），会看到"少 4 字节"的假故障 —— 上一份里程碑文档里记的
`history.sub 12 → 8` 就是这个现象，不是我们写错。

### 7.5 旧统计升级框 / 优先队列框

- `Question`："This collection contains old statistics / Those statistics will now be deleted /
  Do you want to delete? [Yes][No][Copy][Cancel]" —— 回车 = 默认 Yes，正常升级。
- 另一类 `Question`（"Element missing from the priority queue…"）回车 = Yes 后
  `priority.sub` 从 2 项补成 4 项。
- 两者都会在**同一次会话里重复出现**，自动化要循环处理而不是只处理一次。

### 7.6 多实例共存

原版允许同时跑多个实例（本次同时存在用户自己的 `extest`、其它 worker 的 3 个实例）。
副作用：SM19 的窗口布局是**全局**记住的，别的实例改了布局，我们下次启动的窗口位置/形态
会跟着变（这直接影响窗口坐标脚本）。本次所有注入都改成"运行时枚举 `Internet Explorer_Server`
子窗口矩形"再点击，没有写死坐标。

### 7.7 Extract 子元素的显示

`elements\3.HTM` 里我们写的是"整篇正文 + `<SPAN class=extract>` 包裹"，但原版显示
Extract 子元素时渲染的是它**注册表文本**（`BBB second paragraph`），不是 3.HTM。
对未编辑的生成态集合（另建的 `EX_GEN2` 副本）同样如此 → 这是**生成端既有行为**，
不是原版保存造成的回归。若要让 Extract 子元素显示整篇文章，需要把 HTML 写进它的
注册表文本记录（像 cloze item 的 rid 7 那样），而不是只写 body 文件。

---

## 8. 收尾

- 本次启动的所有 sm19 进程（pid 20640 / 23648 / 30052 / 41968 / 23444 / 24580 / 24416 / 17056）
  均已退出；未触碰用户与其它 worker 的实例（38796 等仍在运行）。
- 一次性副本 `EX_PERSIST2/3/4`、`EX_GEN2` 已删除；**保留** `C:\supermemo\systems\EX_PERSIST`
  （最终验证态，供后续比对）和 `F:\Projects\逆向\work\persist\gen`（生成态快照）。
- `tools\` 未做任何修改；未执行 git commit。
