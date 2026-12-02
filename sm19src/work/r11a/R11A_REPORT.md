# R11-A：uBrowser 排序 / 筛选 / 查找 接线报告

改动文件：**只有 `units/uBrowser.pas`**（`.lfm` / `sm19.lpi` / 其它 `.pas` 一个字节没动，未 commit）。
基线 `96a7ae8`。`lazbuild sm19.lpi` 绿。

> 复现：`.\sm19.exe --browser=C:\sm19probe\<干净副本> --browser-selftest=work\r11a\xx.txt --browser-exit=1`
> 自测最后会删一个元素，所以每次都要用新的 `R10_FINAL3` 副本（本轮的副本都叫 `C:\sm19probe\R11A_*`）。
> 证据文件：`work/r11a/final_selftest.txt`、`work/r11a/menuselftest.txt`、
> `work/r11a/sort_*.txt`、`work/r11a/sortverify.py`、`work/r11a/hash_before2.txt`、`work/r11a/hash_after2.txt`。

## 1. 空事件数

| 项 | 基线 | 现在 |
|---|---|---|
| `DispatchAction(` 调用点 | 72 | **37**（36 个保留 + `WiredAction` 里唯一那处） |
| 真正实现的 handler | — | **36** |

## 2. 真实现的 36 个（效果 / 证据）

### 2.1 排序 10 个（新排序键，只排序不显示，同时写进 GridDump 末尾）

| handler | 键 | 来源 | 方向 |
|---|---|---|---|
| MISortByDifficultyClick | D | `smsched.AFToDifficulty(AF)` | asc |
| MISortByFIClick | FI | 元素记录 `+48` **单字节** | asc |
| MISortByFirstRepetitionClick | 首次重复 | `RepetitionHistory` 该元素第一条 `When`；无历史退化 `+20` | asc |
| MISortByPostponeClick | 推迟次数 | `+49` int32 TotalPostpones | desc |
| MISortByRetrievabilityClick | R | `R = 0.9^(elapsed/S)`（smitem 口径） | asc |
| MISortByStabilityClick | S | `S = interval / kFI`，`kFI = ln(1-FI/100)/ln(0.9)` | asc |
| MISortByUFactorClick | U-Factor | `alg17 StabilityIncrease[0,1,D]`；缺矩阵退化 AF | asc |
| Byfilesize1Click | 文件大小 | `elements/<slot>.<ext>` 实际字节数（同名多扩展取最大） | desc |
| Bytextsize1Click | 正文长度 | `ElementBodyBySlot` 文本长度 | desc |
| MIByForgettingClick | 失误次数 | 历史 `+24` 里 Bad(1)/Fail(2)/Forget(12) 的行数 | desc |

全部走已有的 `SetSortColumn` → `CompareRows` → `TList.Sort` → `FillGrid` 链路，
数值比较，不按字符串。`SORT_COLS` 12 → 22，`COL_HEADERS` 同步加 10 项。

### 2.2 Child 菜单 6 个

| handler | 语义（取自 .lfm Hint） | 判据 |
|---|---|---|
| MIChildArticlesClick | top-level topics and tasks | 父 = 根元素的 Topic/Task |
| MIExtractsClick | only article extracts | 非顶层、挂在别的元素下的 Topic/Item |
| MIChildBranchClick | elements of a given branch | 当前行元素 + 全部子孙 |
| MIChildDescendantsClick | children and descendants of the current browser | 视图元素的子孙并集 |
| MIChildSourcesClick | sources of all extracts and clozes | 视图元素的文章型祖先（顶层 Topic/Task） |
| MIChildTaskClick / MIChildTasksAndTopicsClick | tasks / tasks+topics | 元素 `+0` = 2 / {0,2} |

新增筛选档位 `fmUnselected / fmBranch / fmDescendants / fmArticles /
fmExtracts / fmSources / fmTask / fmTasksTopics`，`--browser-filter=` 也认这些名字。

### 2.3 查找 4 个

- `FindButtonClick`：在标题里从当前行往下找，回绕；命中行选中 + `ElWind.ShowElement`。
- `Findnext1Click`：用上次搜索串继续（F3 语义）。
- `MIFindAllClick`：全部标题子串检索，列出命中并选中。
- `MISearchBrowserClick`：当前视图元素「标题 + 正文」全文检索，列出 `slot [类型] 片段` 并选中。

### 2.4 选择 / 子集 / 队列 4 个

- `MIUnselectedClick` / `ChildUnselectedClick`：`fmUnselected`（.lfm Hint 就是 only unselected）。
- `MISavePendingClick`：把当前视图顺序写进 `info\priority.sub`（pending/outstanding 队列就是这张表）。
- `MISaveRepetitionsClick`：把视图元素写进 `info\repetitions.dat` = 1（interval+1 口径 → 今天到期）。
- `MITextSubsetClick`：标题/正文含给定文本的视图元素存成子集并载入。

### 2.5 导出 / 其它 12 个

`MIExportQATextClick`（Q:/A: 文本文件，真写）、`MIExtractsClick`、
`Memorize1Click`（`smcommands.Remember`，可多选）、
`AdvanceItemsBtnClick` / `AdvanceTopicsBtnClick`（照 uContents.AdvanceIntervals：
Topic 减天数、Item 乘百分比，只写 `+16/+17`）、
`PostponeBtnClick`（`smpriority.AutoPostpone(Force=True)`）、
`SourcesClick`（列出引用，`smrefs.RefCitationText`）、
`StandardSizeClick`（40,40,1240x560）、`GoToButtonClick`、`ThumbCanvasDblClick`、
`MISwapQAClick`（交换 Item 前两个文本组件的 registryId，写 compon.dat）、
`MIChildTaskClick` 见上。

### 2.6 守卫 / 调用点

36 个 handler 全部：
```pascal
if SuppressActions > 0 then
begin
  WiredAction(Sender, 'XxxClick');
  Exit;
end;
...真实效果...
WiredAction(Sender, 'XxxClick');
```
`WiredAction` 照 `uElWind.pas` 同名私有实现（`SuppressActions` 包住 `DispatchAction`）。
脚本核对：36/36 有守卫、36/36 结尾有 `WiredAction`、0 个 handler 里还有直接 `DispatchAction`。

## 3. 保留 DispatchAction 的 36 个 + 原因

1. `FormKeyDown` — 表单级键盘语义未解（网格自己的 KeyDown 已处理 Enter/空格）。
2. `InsertPictureClick` — 给全部元素插图片 = 写多媒体 registry + 组件，破坏性写，未做。
3. `Inv*` 18 个（InvApplytemplate/Close/Commander/CountBurden/Dismiss/Done/ElParam/
   Executerepetition/Goto/Impose/Plan/Postpone/Reviewall/Shift/ShowAncestors/Tasklist/
   Title/Transfer）— Inventory 面板语义完全未解，.lfm 里控件可能不存在。
4. `Linkmember1Click` — link member 语义未解。
5. `Nextcomponent1Click` — 需要元素窗口的「组件焦点」API，ElWind 未暴露。
6. `Savedrill1Click` — final drill 队列文件未定位。
7. `SleepChart1Click` — 需要 SleepChart 图表。
8. `SynchClick` — 任务书明确保留。
9. `ToolButton8Click` — Hint 是「把全部元素显示成缩略图」，是多图网格模式，未复刻。
10. `MIChildFilterClick` — 组合筛选对话框；`uElementFilter.pas` 只有未实现的骨架。
11. `MIDismissedClick` — 118 字节元素记录里没有 dismissed 标志。
12. `MIExportDocumentClick` — 单 HTML 文档导出格式未解。
13. `MIExportasXMLClick` — XML Q/A 格式未解。
14. `MIGoNeuralClick` — neural review 未复刻。
15. `MIProcessBrowserClick` — Process browser 分支语义未解。
16. `MIRepetitionsGraphClick` — 图表。
17. `MISearchAndReplaceClick` — 会改文本注册表；重建的 `TMyReplaceDlg` 用
    `CollectionRootFor` 解析集合，可能与浏览器打开的不是同一个集合，为避免写错集合不接线。
18. `MITotalKnowledgeClick` — 统计估计未复刻。
19. `MITransferClick` — 跨集合复制元素未复刻。

## 4. 排序验证（--browser-sort / --browser-log，同一集合）

`C:\sm19probe\R11A_SORT`（= EXTEST 副本，11 行活元素）。14 次 dump →
**8 种不同的 slot 顺序**，且每个 dump 的排序键单调：

```
tree       : 1,2,3,4,5,6,7,8,9,10,11
difficulty : 2,7,1,5,6,9,10,3,4,8,11   diff 1,1,1,1,1,1.83,1.84,1.91,6.1,6.1,6.1
fi         : 1,2,3,4,5,6,7,8,9,10,11   (全 10，见下)
firstrep   : 2,1,3,4,5,6,7,8,9,10,11   firstrep 46347,46348.1,...
postpone   : 1,2,3,4,5,6,7,8,9,10,11   (全 0，见下)
r          : 1,2,5,6,7,8,4,11,9,10,3   r 0,.322,.339,...,.828
s          : 1,2,5,6,7,8,4,11,9,10,3   s 0,1,1,1,1,1,3,3,4,4,6
ufactor    : 1,2,5,6,7,9,10,3,4,8,11   uf 1.514,1.514,...,2.654
filesize   : 7,9,10,11,5,1,4,2,6,3,8   fsize 0,0,0,0,19,71,98,132,203,214,303
textsize   : 1,10,3,9,6,4,8,2,5,11,7   tsize 0,9,20,20,41,62,62,63,63,70,74
lapses     : 1,2,3,4,5,6,7,8,9,10,11   (全 0，见下)
```

FI / postpone / lapses 在这份 EXTEST 副本上全同值（FI 全 10、+49 全 0、
历史里没有 1/2/12 码），所以在 **`C:\sm19probe\R11A_DEGEN`**（同一副本上把
+48 改成 5/25/15/20/30/1、+49 改成 7/3/5/1/9/2、追加 5 条 grade 1/2/12 的历史）
上再验证，三种键都真的换了顺序：

```
tree     : 1,2,3,4,5,6,7,8,9,10,11
fi       : 8,2,1,6,9,10,11,4,5,3,7    fi   1,5,10,10,10,10,10,15,20,25,30
postpone : 1,6,9,10,11,5,8,3,4,2,7    post 0,0,0,0,0,1,2,3,5,7,9
lapses   : 1,6,8,9,10,11,2,3,4,5,7    laps 0,0,0,0,0,0,1,1,1,1,1
s        : 1,7,5,6,4,2,3,11,9,10,8    stab 0,.295,.472,1,1.945,2.054,2.197,3,4,4,10.48
```

`--browser-sort=filesize:desc` 也按降序（`asc=False`）单调。

## 5. 自测（--browser-selftest）

```
# result: 0 FAIL      (122 PASS)
```
R11-A 新增 `## 22`~`## 27` 共 44 条断言，全部 PASS：

```
## 22) R11-A sort keys (sortcol + monotonic key)      18 PASS
## 23) R11-A child filters                            7 PASS
## 24) R11-A unselected filters                       2 PASS
## 25) R11-A find / search                            4 PASS
## 26) R11-A queues / subset / export                 5 PASS
## 27) R11-A mutating handlers                        8 PASS
```

## 6. 5+ handler 前后证据（最终一次自测）

```
Memorize slot 2: reps 1 -> 1, +20 46348.078 -> 46358.822
Advance topics slot 2: interval 1 -> 0
Advance items slot 4: interval 3 -> 2
Postpone: total interval 23 -> 55 days
Swap Q&A slot 4: 2/8 -> 8/2
Save pending -> priority.sub starts with 7 view slot(s)
Save repetitions -> repetitions.dat = 1 for every visible slot
Child > Branch root=2 rows=5
Child > Descendants rows=10 / Articles rows=2 / Extracts rows=8 / Tasks rows=0 / Tasks+Topics rows=7 / Sources rows=2
Find title "BBB" -> slot 2 ; Find next -> slot 3 ; Find all -> 8 selected ; Search "CCC" -> 7 selected
Text subset "BBB" rows=8 -> subsets\browser-text.sub
Q&A export lines=9
StandardSize -> 1240x560
```

文件级证据（同一副本跑自测前后 SHA-256 前 16 位）：

| 文件 | before | after | 触发它的 handler |
|---|---|---|---|
| info\ElementInfo.dat | ecec7fac6849a9ff | cd80fa9c8ea6d510 | Memorize / Advance / Postpone / Delete |
| info\contents.dat | 1cb6ef5dae282ffd | f8605fe9eb24b09f | Delete |
| info\repetitions.dat | 14015353d4480337 | 1fab50872b16d444 | Save repetitions |
| info\priority.sub | 997413fbf6b876c2 | 05288303e4171432 | Save pending（及 Remember/Queue） |
| info\compon.dat | 3ee85aba2cb83c0e | c0441ca954601ddc | Swap Q&A |
| info\RepetitionHistory.dat | 157ca8d57c7947fd / 585 B | bac5b9f8c15db605 / 624 B | Memorize（+1 条 39 字节历史） |
| registry\Text.* | 不变 | 不变 | 设计如此：替换/交换不原地改文本池 |

## 7. 回归

- `lazbuild sm19.lpi` → 绿（`sm19.lpr` 412 lines compiled, exit 0）。
- `--browser-menu=1`（LoadFormFromIni → WireOkButtons → PopulateForm 那条路径）
  照旧出 11 行，表头 / 新 dump 列完整。
- `--menuselftest`：`RESULT: ALL PASS`，`139 个 tag=0 菜单项全部 Click 过，异常 0 个`。
- `tools/browserdiff.py` 仍兼容：新排序键追加在 dump 第 13 列之后，它只读前 13 列。

## 8. 意外发现

1. **旧版把两个按钮接错了**：`ChildUnselected`（Hint: only unselected）被改接成
   `fmUnmemorized`，`Sources`（Hint: List sources）被改接成「显示全部」。
   本轮纠正为真实语义；「只看未记忆 / 显示全部」挪到运行期菜单（toolunmem / toolall），能力没丢。
2. **`+49` 的写入方不是 AutoPostpone**：`smsched` 文档说 +49 是 TotalPostpones，
   但 `smpriority.AutoPostpone` 实际只写 `+16/+34`（它自己的注释也写明 +49 不参与）。
   所以 Postpone 的自测按 interval 总和取证（23 → 55 天）。
3. **Topic 历史的 `+24` 是动作码**：EXTEST 里 Topic 行出现 8/9/10/11（Next=10、Done=11），
   不是 5 分制；失误次数只在 1/2/12 上计数，本集合为 0，故用合成副本证明排序有效。
4. **任务元素 `+0 = 2`**（`uTaskManager.AddTaskRecord` 的 `spec.ElementType := 2`），
   `KindName` 已加 `Task`，自测的类型求和也把 Task 算进去。
5. **`--browser-sort=` 不带 `:desc` 时一律升序**（与旧 CLI 语义一致），
   菜单 handler 自己决定方向（大小/次数类为降序）。
