# 原版验收记录：首次成功

日期：2026-11-30
集合：`C:\supermemo\systems\EX_VERIFY`（由 `sm_extract.py` + `sm_cloze.py` 生成）
原版：`C:\supermemo\sm19.exe`（12.56 MB）

## 生成流程

```powershell
Copy-Item EXTEST_base EX_VERIFY -Recurse
python sm_extract.py EX_VERIFY 4 "BBB second paragraph"
python sm_cloze.py   EX_VERIFY 4 "second"
```

生成结果：

| 元素 | 类型 | titleId | 组件 registryId |
|---|---|---|---|
| slot1 | Concept (0x04) | 1 | — |
| slot2 | Topic (0x00) | 4 | [2] |
| slot3 | Topic (0x00) | 6 | [6]（Extract 产物） |
| slot4 | Item (0x01) | 8 | [7, 9]（Cloze 产物，双组件） |

注册表校验：

- `Text.lst` 引用链：全部成员 useCount 与链长一致
- `Text.ptr` 排序：按 `[...]`/`[.]` → 0xFF 规则，与计算值完全一致

## 原版表现

### 成功项

1. **集合能被打开**，窗口标题 `EX_VERIFY (SuperMemo 19: c:\supermemo\systems\)`
2. **正文正确渲染**：
   ```
   AAA first paragraph
   BBB [█] paragraph
   CCC third paragraph
   ```
   其中 `[█]` 是 Cloze 挖空标记，原版把它渲染成黄色高亮块。
3. **元素类型被正确识别**：底部状态栏 `Int=1` 表示是 Item
4. **调度参数被初始化**：`Priority=0% Last=[Nov 30, 2026] Next=[Dec 01, 2026] 1 rep`
5. **Contents 面板显示集合根**：`📚 EXTEST`

### 遇到的问题

#### 1. 升级提示（已处理）

首次打开时弹出：

```
Question
This collection contains old statistics
Those statistics will now be deleted
Do you want to delete?
```

原因：`EXTEST_base` 的 `stats/` 是旧格式。点 Yes 后原版重建，属正常升级流程。

#### 2. `RepetitionHistory.dat` 复制失败（未解决）

```
Collecting retention data        0%
Cannot copy c:\supermemo\systems\ex_verify\info\RepetitionHistory.dat to ...
Errors: 8    Total: 4
```

排查结果：

| 文件 | 基线 | 生成后 | 官方 ABC |
|---|---|---|---|
| `Ret.dat` | 12 | 12 | 12 |
| `RepetitionHistory.dat` | 156 | 156 | 156 |
| `history.sub` | 12 | **8** | 12 |
| `repetitions.dat` | 12 | 12 | 12 |

- `RepetitionHistory.dat` 本身长度正确
- `history.sub` 少了 4 字节，但这**是原版自己改写的**（我们的脚本不碰此文件）
- `history/` 目录为空，`EXTEST/history/` 里有 `2026`（1 字节）

**影响**：界面功能正常，只是统计收集报错 8 次。不影响正文阅读、Extract、Cloze。

#### 3. 写入锁未清理（已定位）

`sm_transaction.commit_files` 会创建 `.sm-write.lock` 但成功后不删除。
第一次启动原版时该锁还在，因此报了一轮错误。手动删除后正常。

**待修**：`commit_files` 应在成功提交后删除锁文件。

## 结论

**数据层兼容性的核心目标已达成**：原版能读出我们生成的主题、摘录、Cloze 卡片，正文与挖空标记都正确渲染。

剩余问题是配套统计文件的处理，不影响主要功能。
