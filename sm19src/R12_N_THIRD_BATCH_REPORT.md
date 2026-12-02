# R12-N（第三批）：uElWind 108 -> 101，概念挂链 4 个 + 引用挂链 1 个 + Commander + 导入器

日期：2026-12-02 · 工程：`F:\Projects\逆向\sm19src`
起点：`e2d7f07` · 本轮**未 commit** · 改动文件：`units/uElWind.pas`、`units/smrefs.pas`（两者都是我的）

---

## 0. 一页结论

| 指标 | 数值 |
|---|---|
| `uElWind.pas` 的 `DispatchAction(` 调用点 | **108 -> 101**（−7） |
| 真实现 | **7 个**：概念挂链 4（`MILinkConcept` / `MIUnlinkConcept` / `Unlinkconcept1` / `LinkConceptBtn`）+ 引用挂已有成员 1（`MILinkReference`）+ `CommanderBtn` + `MIImportArticle` |
| 新格式结论 | **概念关联 = 元素 `+69`（ConceptNo）+ `registry\Concept.*` 链 + 元素类型 `+0`（4=Concept / 0=Topic）**，Ghidra `SetConceptNo` 反编译 + 字节实测双重确认 |
| 功能验证 | `work\r12l\r12n_report.txt`：**15 项断言 0 失败** |
| `lazbuild sm19.lpi` | **exit 0**（`(9015) Linking ...\sm19.exe`） |
| `--menuselftest` | **`RESULT: ALL PASS`**，139 个 tag=0 全部 Click 过，异常 0 |
| 没做到目标 65 | 见 §4：剩余大簇全部缺格式证据，按“不造假”保留 |

---

## 1. 新解出的格式：概念（concept）挂链

Ghidra 反编译 `TElement.GetConceptNo` / `SetConceptNo`（`work\r12n_ghidra1*.txt`）：

```
GetConceptNo(element): 记录读到栈上，返回 buf+0x45 = +69
SetConceptNo(element, N):
  if 记录+69 != N and 记录类型 != 3(空槽):
      记录+69 = N
      记录+0  = (N<>0) ? 4 : 0        ← 链概念 = Concept，解除 = Topic
      写回 118B 记录
      Concept 注册表 vtable+0x10(旧成员, 元素)   ← 从旧链摘掉
      Concept 注册表 vtable+0x14(新成员, 元素)   ← 加到新链
```

`registry\Concept.*` 与 Text/Link 同一套通用注册表格式（30B 记录 + 8B 链节点 +
4B ptr + `text 00 i32 id 01`），实测根概念成员：

```
Concept.mem rec1: use=1 lt=0 off=1 len=18 lst=1 owner(+26)=1
Concept.rtx: "Root: EXTEST" 00 01 00 00 00 01
Concept.lst: (1, 0)            ← 元素 1
```

`concept.dat`（65B）**没有**参与 Link/Unlink 的落盘（实测这两个动作只改
`ElementInfo.dat` + `Concept.mem/.lst`），所以本轮不动它。

实现：`units/smlinks.pas` 新增 `LnkConceptPaths/No/SetConceptNo/ConceptLink/ConceptUnlink`
（复用已有的通用注册表链操作；提交仍走 `smextract.CommitFiles` 两阶段、只写字节真变了的文件）。

## 2. 引用：挂“已有”成员（`MILinkReference`）

`units/smrefs.pas` 新增 `RefLinkExisting`（+ 两个内部助手 `RefCountLive` / `RefAddTextNodes`）：

```
+44 := 选中成员号
+2  := reference.dat[成员].+4（Title 文本号）
Reference.lst += (slot, oldHead)，useCount+1
Text.lst      += 两次 (slot, …)（原版规则：标题 + 引用数据各一次），该 Text 成员 useCount+2
```

不做“替换已有引用”（元素已有 `+44` 时给出提示并退出），因为替换语义没有实测证据。

## 3. 验证（`work\r12l\r12n_report.txt`，15 项 0 失败）

```
A) before: slot4 type=1 concept=0 | Concept.mem use=1 lst=1 chain=[1]
A) after : slot4 type=4 concept=1 | Concept.mem use=2 lst=2 chain=[4, 1]
PASS A: element +69 -> 1
PASS A: element type -> 4 (Concept)
PASS A: Concept.mem useCount 1 -> 2
PASS A: Concept.lst gained a (4, oldHead) node
PASS A: old chain preserved after the new head
B) unlink: slot4 type=0 concept=0 | use=1 chain=[1]
PASS B: element +69 -> 0
PASS B: element type -> 0 (Topic)
PASS B: Concept.mem useCount 2 -> 1
PASS B: chain back to original
C) reference created: members=1 dat=32B titleText=17
C) before attach: slot4 refno=0 title=7 | Ref.mem use=1 chain=[7]
C) after  attach: slot4 refno=1 title=17 | Ref.mem use=2 chain=[4, 7]
PASS C: slot4 +44 -> 1
PASS C: slot4 +2 -> reference Title text id
PASS C: Reference.mem useCount 1 -> 2
PASS C: Reference chain gained slot 4
PASS C: Text.mem title member useCount +2 (2 -> 4)
PASS C: Text chain starts with two slot-4 nodes [4, 4, 7]
PASS C: element 7 untouched by the attach
SUMMARY: 0 failures
```

`--menuselftest`：`RESULT: ALL PASS` / `139 个 tag=0 / 异常 0`（`menuselftest_r12n.txt`）。

**原版交叉验证的尝试与限制**：把带“挂上引用”的副本交给原版（`shot_orig.ps1`）打开，
并试图用 `collection.ini [Access] Default Element=4` 让原版直接落在元素 4 上；
但原版并没有按这个键落元素（截图落在元素 8，见 `shots\r12n_orig_element.png`），
所以**截图级验证不成立**。本轮 `MILinkReference` 的验证是**字节级**（上表 C），
格式依据是 R3C/R8B 已实测过的 `+44`/`reference.dat`/`Reference.lst`/`Text.mem` 规则。
下一轮若要在原版里看到粉色引用块，需要先用原版 GUI 导航到元素 4（Contents 点击或 Go to）。

## 4. 为什么没到 65：剩余 101 个的阻塞点（逐簇）

| 簇 | 数量 | 状态 / 下一轮怎么解 |
|---|---|---|
| HTML 内部链接（`MIInsertElementLink` 等） | 5 | 本轮原版探针**失败**：用 `Default Element=8` 能打开带 HTML 组件的元素 8，但 `Insert HTML link → Element` 在选中文字后执行仍不改正文；随后误触 Learn 进入复现模式，探针被迫中止。下一轮换一条更稳的探针：原版打开后先 `Insert → Element number`（那条会弹输入框），或直接看 `TElWind` 的 `FUN_00a0f808` kind=0x14 对话框的 accept 回调 |
| 组件 hyperlink / registry link 3 | 3 | **Ghidra 已定位到一半**：`GetHyperlink(self, compIdx)` 读的是 TElWind 内存表 `self+0x33 + 13*(compIdx-1)` → 指针 +9；`SetHyperlink` 同表写入并调用 `FUN_00a231e4(self,1)` 置“已修改”。磁盘落点还没找到（不在组件 28/31 字节记录的已知字段里），需继续追该表从哪个文件加载 |
| Concept 其余 4 | 4 | `MICreateConcept`（成员文本命名、concept.dat 联动未知）、`ConceptEdit`/`DefaultConceptBtn`/`MIConceptMap`（表单/默认概念语义未实测）。**Link/Unlink 已做** |
| reference 标签（Alt+Q） | 7 | `MISelectReference/MITitleRef/MIAuthor/MIDateRef/MISource/Email1/Link1/MIComment`：需要原版 Alt+Q 一次拿到正文 span 模板；本轮 GUI 探针没排上 |
| Shape 填充 4 | 4 | `compon.dat` 组件记录 `+11..+27` 未实测；需要原版切一次填充再 diff |
| `MIConvertToGIF` | 1 | FPC/LCL 无 GIF 编码器 |
| `MIFrames` / `MIScaleable` | 2 | 帧控制/元素级缩放标志的存储未实测 |
| 下载/邮件/OLE/翻译/模板 extras/其它 UI | ~71 | 依赖网络、MAPI、OLE 或语义未实测；详见 `work\r12l\find_containers.py` 生成的当前空壳表 |

## 5. 本批两侧的“少做”说明

* `MICloneClick` 一度实现成“调 `ElWindAddImageComponent` + 设置 `ElWindAutoFile`”：
  实测该函数只会追加一个 `registryId=0` 的空 Image 组件，**不会**导入图片文件
  （日志 `comp#3 image rid=0: file not found`）。这属于“看着像实现、实际造坏数据”，
  已**回退**为 `DispatchAction`，并在报告里记下真正的 clone 需要：分配新 fileSlot →
  复制文件 → 新增 Image 注册表成员（use=1/lt=2/fileSlot）→ 追加组件。
* `MICommanderBtnClick`/`MIImportArticleClick` 是“打开已有对话框”的真接线
  （`TCommanderDlg`、`TBrImp` 都是 R7/R14 已实现的单元），日志可证：`Import articles: opened for …`。

## 6. 复现

```powershell
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi                # exit 0
python -X utf8 work\r12l\r12n_verify.py         # 15 项断言 0 失败 -> work\r12l\r12n_report.txt
.\sm19.exe --open=C:\sm19probe\LINK10 --menuselftest=work\r12l\menuselftest_r12n.txt
```

## 7. 证据

| 路径 | 内容 |
|---|---|
| `units\smlinks.pas` | 概念挂链实现（`LnkConcept*`） |
| `units\smrefs.pas` | `RefLinkExisting` + Text/Reference 链助手 |
| `units\uElWind.pas` | 7 个 handler 转发（+约 180 行） |
| `work\r12l\r12n_verify.py` / `r12n_report.txt` | 15 项断言，0 失败 |
| `work\r12l\menuselftest_r12n.txt` | `RESULT: ALL PASS` / 139 tag=0 |
| `work\r12n_ghidra1*.txt` | GetConceptNo / SetConceptNo / GetHyperlink / SetHyperlink 反编译 |
| `work\r12l\shots\r12n_orig_*` | 原版打开挂引用副本的截图（落在元素 8，未构成证据，如实记录） |
