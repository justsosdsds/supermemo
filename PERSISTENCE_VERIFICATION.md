# 端到端持久性验证：生成 → 打开 → 编辑 → 关闭 → 重开

日期：2026-11-30
集合：`C:\supermemo\systems\EX_PERSIST`（生成快照在 `work\persist\gen`）

## 结论：数据零丢失

| 项目 | 生成后 | 重开后 | 判定 |
|---|---|---|---|
| 元素数 | 4 | 4 | 一致 |
| `info\ElementInfo.dat` | 472 B | 472 B | **逐字节相同** |
| `info\contents.dat` | 148 B | 148 B | **逐字节相同**（parent/first/last/prev/next/kids 全不变）|
| 树结构 | Concept#1 → Topic#4 → {Topic#6, Item#8} | 同 | 一致 |
| 正文 | — | `AAA first paragraph / ZZBBB [█] paragraph / CCC third paragraph` | 编辑内容保留 |
| Cloze 标记 | `<SPAN class=cloze>[...]</SPAN>` | 保留，黄色高亮块 | 一致 |
| Extract 子 Topic | slot3 / title6 / rid[6]，`3.HTM` 109 B | 同 | 一致 |
| Cloze 子 Item | slot4 / title8 / 双组件 rid[7,9]，`4.HTM` 135 B | 同 | 一致 |

## 原版改写了哪些文件

| 文件 | 生成 | 编辑+关闭后 | 说明 |
|---|---|---|---|
| `elements\1.HTM` | — | 121 B（新建） | 原版改号后的正文 |
| `elements\2.HTM` | 119 B | 删除 | 旧编号被回收 |
| `info\compon.dat` | 2779 | 2779（slot2 的 registryId 2→3） | 文本记录换新 |
| `registry\Text.rtx` | 2450 | 2520 | 删旧记录、追加新记录、**文件内顺序被重排** |
| `registry\Text.lst/.ptr/.mem` | 120/32/270 | 128/32/270 | 新增成员、重排序 |
| `info\emptyslots.dat` | [4,3,1] | [4,3,2] | 空槽标记变化 |
| `collection.ini` | 3411 | 3410 | 仅 `[Stats] Time=` |
| `info\priority.sub` / `history.sub` | 8 / 12 | 16 / 16 | 优先队列与历史补齐 |
| **`ElementInfo.dat` / `contents.dat`** | 472 / 148 | **未变** | **我们写的数据原版一个字节没动** |

## 四条对工具有影响的结论

### 1. `Ctrl+S` 在原版里是 "Find elements"，不是保存

提交时机只有「切换元素」或「关闭集合」。GUI 自动化脚本别再按 Ctrl+S。

### 2. `elements\<n>.HTM` 的编号**不是持久身份**

实测 `2.HTM → 1.HTM → 2.HTM` 来回变。原版保存后会换号并删旧文件。

- 生成端写 `<slot>.HTM` 是**对的**（首次打开确实读它：把 `1.HTM`/`2.HTM` 分别标成 `AAA1`/`AAA2` 后重开显示 `AAA1`，证明读的是 `1.HTM`）
- 但离线工具**不能假设文件名**，必须以「重新列举 `elements\` 目录」为前提
- 编号规则未定：已排除 slot、组件组头 slot 字段、ElementInfo 全字段、Text.rtx 记录 id；与 `emptyslots.dat` 第三个 uint32（1↔2 摆动）相关但未证实

### 3. `info\history.sub` 打开期间被截成 8 B、关闭后恢复 12 B

上一份里程碑里记的「12→8 丢 4 字节」是**这个现象**，不是我们的写入错误。原版运行期的临时状态。

### 4. Extract 子元素渲染的是它自己的注册表文本，不是 `3.HTM`

未编辑的生成副本同样如此，属生成端既有行为。

要让 Extract 子元素显示整篇文章，得把 HTML 写进**子元素的注册表文本记录**（像 Cloze item 的 rid 7 那样），只写 body 文件没用。

**但注意**：原版自己做 Extract 时，子元素的注册表文本也只有段落（EXTEST 的 slot3 rid=3，`id=3` = `BBB second paragraph`）。所以「只显示段落」本身是正常行为，不是缺陷。

## 仍未解决

`RepetitionHistory.dat` 复制失败（每次打开报 8~12 次）。

- 那是**非模态** `TProgressBox`，Esc 无效，必须 `BM_CLICK` 它的 Cancel 按钮
- 不影响功能，只影响自动化脚本

## 运维要点

- 原版允许**多实例共存**，但窗口布局是**全局记忆**的 → 注入脚本必须运行时枚举 `Internet Explorer_Server` 子窗口矩形，不能写死坐标
- 启动期弹窗链：`Question`（old statistics，回车=Yes）与 `Element missing from the priority queue`（回车=Yes）会在**同一会话重复出现**，要循环处理
- `Collecting retention data` 会抢前台焦点，必须先关它再 `SetForegroundWindow`
