# SuperMemo 19 复刻：21 轮实施计划

日期：2026-12-01　基线 `4f4c0a4`
当前：空事件 1284 / 起点 1998（已接 714）；90 窗体里 68 个达标；按三层标准加权约 72%

**约定**：
- 一轮 = 一批 agent 并行，文件范围互不重叠
- 每轮结束必须：`lazbuild sm19.lpi` 绿 + 该轮验收通过 + 提交推送
- `gui_lock.ps1` 是唯一允许的原版 GUI 入口，副本必须用唯一名字

---

# 阶段 A：算法收尾（R1~R3）—— 需要开原版实验

## R1　第二层三大空白（3 agent，抢 gui_lock 串行做实验）

| Agent | 任务 | 文件 | 验收 |
|---|---|---|---|
| **A1** | **Topic 阅读间隔规则**：干净副本连续做 N 次 Next repetition，记录 `(reps, interval)`，拟合增长规则；测上下限 | 新建 `TOPIC_INTERVAL_RULE.md` | 给出 rule 表 + 复现脚本 |
| **A2** | **Ordinal 机制**：测 Ordinal 对学习顺序的影响；解 `Spread ordinals` / `Blend ordinals` 算法（原版 Hint 有线索） | 新建 `ORDINAL_MECHANISM.md` | 给出语义 + 算法 |
| **A3** | **Remember / Schedule / Queue 逐字节 diff**：三份相同副本各执行一个命令，diff 出字段级差异 | 新建 `REMEMBER_SCHEDULE_QUEUE.md` | 三者各改哪些字段，列清楚 |

**依赖**：无
**风险**：GUI 串行，可能一轮做不完 → 顺延到 R2

---

## R2　实验收尾 + 实现（3 agent）

| Agent | 任务 | 文件 | 验收 |
|---|---|---|---|
| **B1** | 把 R1 的 Topic 规则实现进 `smtopic.pas` | `smtopic.pas` | 单测：N 次重复的 interval 序列与实测逐条一致 |
| **B2** | 把 R1 的 Ordinal 实现进 `smpriority.pas` + 新建 ordinal 操作 | `smpriority.pas` | `SpreadOrdinals` / `BlendOrdinals` 单测通过 |
| **B3** | **Auto-postpone skip 条件**：`skip postpone 次数` / `Priority limit` / `Dilute` 三个未实现项 | `smpriority.pas` 里 AutoPostpone 段 | 补 3 项；`testpostpone` 全过 |

**依赖**：R1
**冲突**：B2 和 B3 都改 `smpriority.pas` → **必须串行**，或 B3 只做实验文档

**修正**：B3 改为「只做实验 + 文档」，实现放 R3。

---

## R3　第三层收尾 + 第一层小项（4 agent）

| Agent | 任务 | 文件 | 验收 |
|---|---|---|---|
| **C1** | Auto-postpone 三项（skip postpone / Priority limit / Dilute）落地 | `smpriority.pas` | `testpostpone` 72+ 项全过 |
| **C2** | **`F(2)` 实测 + 随机扰动分布**：原版同参数跑 10 次统计 | 新建 `JITTER_DISTRIBUTION.md` | 给出 F(2) 精确值 + 扰动分布 |
| **C3** | **`references`（来源导航）格式**：静态分析 + 可能反汇编 | 新建 `REFERENCES_FORMAT.md` | 解出格式，或明确「未解，降级方案」 |
| **C4** | Workload 收尾（`time.tim` 纪元 + `time.dat` 单位） | `smworkload.pas` | 两项定论或明确未解 |

**依赖**：R2

---

# 阶段 B：界面中文化（R4~R5）

## R4　中文化机制 + 两大窗口（2 agent）

| Agent | 任务 | 文件 | 验收 |
|---|---|---|---|
| **D1** | **建机制**：`smlang.pas`（运行时替换 Caption）+ `lang/zh-CN.ini` + 加载器 | 新建 `smlang.pas`、`lang/zh-CN.ini`、`sm19.lpr` 加一行 | 能切换语言；缺 key 时回退原文 |
| **D2** | `uSMMain` 全部菜单/按钮/标签中文化 | `uSMMain.pas`（只加 Caption 调用） | 主窗口无英文残留 |

**依赖**：无（机制和翻译可并行，D2 先写死中文，R5 再接机制）

---

## R5　中文化铺开（3 agent）

| Agent | 任务 | 文件 |
|---|---|---|
| **E1** | `uElWind` + `smelwind*` 四单元 | `uElWind.pas`, `smelwindcomp/tmpl/learn/fmt/media/edit.pas` |
| **E2** | `uContents` + `uBrowser` + `uRegistryForm` | 三个文件 |
| **E3** | 已达标的小窗体批量（约 40 个） | 各自文件 |

**依赖**：R4
**验收**：`sm19.exe` 全界面截图，无英文残留（专有名词除外）

---

# 阶段 C：剩余菜单（R6~R14）

## R6　`uSMMain` 第一批（2 agent）

| Agent | 内容 | 剩余 |
|---|---|---|
| **F1** | Learn 剩余 + Edit 格式转发 + View 窗口开关 | 213 → 约 160 |
| **F2** | 中文化回归 + `--menuselftest` 保持绿 | — |

## R7　`uSMMain` 第二批（2 agent）

| Agent | 内容 | 剩余 |
|---|---|---|
| **G1** | File 导入导出细分 + Toolkit 注册表族/统计/Commander/Script | 160 → 110 |
| **G2** | Window + Help 菜单剩余 | 110 → 约 90 |

## R8　`uElWind` 第一批（2 agent）

| Agent | 内容 | 剩余 |
|---|---|---|
| **H1** | 图片编辑 24（旋转/缩放/裁剪，复用 `uRotateForm`/`uImgScaler`） | 159 → 约 115 |
| **H2** | 发送 / 引用（能确定的做，未解的标清楚） | 115 → 约 95 |

## R9　`uElWind` 第二批（2 agent）

| Agent | 内容 | 剩余 |
|---|---|---|
| **I1** | 概念链接 27（依赖 R3 的 `references` 结论） | 95 → 约 65 |
| **I2** | 朗读 / TTS / 本机程序 / 外部工具 | 65 → 约 40 |

## R10　三个主体窗口（3 agent 并行）

| Agent | 内容 | 剩余 |
|---|---|---|
| **J1** | `uContents` 批量操作 + 导出格式 | 112 → 约 60 |
| **J2** | `uBrowser` 子集运算 + 列配置 + 批量优先级 | 72 → 约 40 |
| **J3** | `uRegistryForm` 注册表族切换 + 成员编辑 | 72 → 约 40 |

## R11　三窗口收尾（3 agent）

| Agent | 内容 | 剩余 |
|---|---|---|
| **K1** | `uContents` 剩 60 → 30 | |
| **K2** | `uBrowser` 剩 40 → 20 | |
| **K3** | `uRegistryForm` 剩 40 → 20 | |

## R12　B 档第一批（4 agent）

```
uOptions            32   选项（128 个对象，无内容控件，要重建）
uElementFilter      20   元素筛选
uLeechManagerDlg    20   Leech 管理
uImportMailDlg      19   邮件导入
```

## R13　B 档第二批（3 agent）

```
uBrImp              40   浏览器导入
uScriptEditor       39   脚本编辑器
uAnalysisDlg        36   分析
```

## R14　B 档第三批（3 agent）

```
uWebDlg 32 + uPlayerForm 26
uFileBrowser 24 + uRotateForm 18
uImgDown 14 + uCommanderDlg 14
```

---

# 阶段 D：小对话框（R15~R16）

## R15　C 档前半（3 agent，各约 12 个窗体）

约 35 个小窗体，每个 1~12 个事件：
```
uMsgDialog 12 / uConceptSelectBox 12 / uTargetDlg 11 / uStylesheetEditor 10
uFAQDlg 10 / uLocalizationDlg 8 / uConceptEditor 8 / uRepHistoryForm 7
uLayoutDlg 7 / uElDataWind 7 / uHitEditor 7
```

## R16　C 档后半（3 agent）

约 35 个，多数 1~6 个事件。

---

# 阶段 E：工程质量（R17~R18）

## R17　性能（2 agent，**代码去重抵消**）

| Agent | 任务 |
|---|---|
| **L1** | 造 10000+ 元素的大集合，测 `FlattenTree` / `VerifyContents` / Browser 填充 / Contents 树刷新 |
| **L2** | 性能分析 + 优化（索引、缓存、批量操作） |

**验收**：大集合下打开集合 < 3s，Contents 展开不卡，Browser 滚动流畅

## R18　错误处理 + 稳定性（2 agent）

| Agent | 任务 |
|---|---|
| **M1** | 把直接 `raise` 改成友好提示（全库排查） |
| **M2** | 异常路径回归：损坏文件 / 空集合 / 权限 / 磁盘满 |

---

# 阶段 F：收尾（R19~R21）

## R19　全量回归 + 修 bug（2 agent）

| Agent | 任务 |
|---|---|
| **N1** | 跑全部 `tools/test*.pas`（20+ 个），修回归 |
| **N2** | 原版交叉验收：拿改过的集合给原版打开，确认无数据损坏 |

## R20　E 档「明确做不了」的界面提示整理（2 agent）

约 280 个事件散在各窗口，三类：
- 原版存储格式未解（引用/Citation、背景图、MCT、闹钟、播放器状态）
- 外部依赖（YouTube / Wikipedia / 特定 TTS / 邮件客户端）
- 原版内部功能

**做法**：统一的「该功能依赖原版未解格式，暂不支持」提示组件，
替换掉现有的通用「Not implemented yet」。

## R21　最终验收 + 文档（1~2 agent）

- 完整验收清单
- `README` 更新：已实现 / 部分实现 / 不支持，各列清楚
- 完成度最终报告
- 打 tag

---

# 总表

| 轮 | 阶段 | 内容 | Agent 数 | 需要原版 |
|---|---|---|---|---|
| R1 | A | Topic 间隔 + Ordinal + 三命令 diff | 3 | ✅ |
| R2 | A | Topic/Ordinal 实现 + postpone 实验 | 3 | ✅ |
| R3 | A | Auto-postpone 落地 + F(2)/扰动 + references + Workload | 4 | ✅ |
| R4 | B | 中文化机制 + 主窗口 | 2 | — |
| R5 | B | 中文化铺开 | 3 | — |
| R6 | C | `uSMMain` 第一批 | 2 | — |
| R7 | C | `uSMMain` 第二批 | 2 | — |
| R8 | C | `uElWind` 图片编辑 + 发送 | 2 | — |
| R9 | C | `uElWind` 概念链接 + 外部工具 | 2 | — |
| R10 | C | 三主体窗口 | 3 | — |
| R11 | C | 三窗口收尾 | 3 | — |
| R12 | C | B 档第一批 | 4 | — |
| R13 | C | B 档第二批 | 3 | — |
| R14 | C | B 档第三批 | 3 | — |
| R15 | D | C 档前半 | 3 | — |
| R16 | D | C 档后半 | 3 | — |
| R17 | E | 性能 | 2 | — |
| R18 | E | 错误处理 + 稳定性 | 2 | — |
| R19 | F | 全量回归 + 原版交叉验收 | 2 | ✅ |
| R20 | F | E 档提示整理 | 2 | — |
| R21 | F | 最终验收 + 文档 + tag | 2 | — |

**合计 21 轮，约 55 个 agent 批次。**

---

# 每轮固定动作

```
1. 开工前：git status 确认干净
2. 派 agent：文件范围写死在任务书里
3. 每轮结束：
   - lazbuild sm19.lpi 必须绿
   - 该轮自己的验收测试必须过
   - 截图（界面类）
   - git commit + push
4. 记录：更新本文件的「已完成」勾选
```

---

# 里程碑

| 里程碑 | 完成轮次 | 状态 |
|---|---|---|
| **M-A** 算法收尾 | R1~R3 | 第二层 55% → **85%**，第三层 80% → **95%** |
| **M-B** 中文化 | R4~R5 | 界面从全英文 → **全中文** |
| **M-C** 界面可用 | R6~R11 | 空事件 1284 → 约 **450**，窗体 90 个里 **80+** 达标 |
| **M-D** 功能完整 | R12~R16 | 空事件 → 约 **480**（其中 280 是明确做不了） |
| **M-E** 产品级 | R17~R18 | 性能达标 + 错误处理友好 |
| **M-F** 交付 | R19~R21 | 全量回归 + 文档 + tag |

---

# 备注：E 档不做的东西

约 280 个事件，明确不做实现：

| 类别 | 数量 | 处理 |
|---|---|---|
| 原版存储格式未解 | ~120 | R20 统一提示 |
| 外部依赖 | ~80 | R20 统一提示 |
| 原版内部功能 | ~50 | R20 统一提示 |
| `uSleepForm` 睡眠优化 | 80 | **跳过**，或只做界面 |

**这些做完 R20 之后，界面上会明确写「不支持」，而不是假装能用或崩掉。**

---

# 进度快照（2026-12-02，R1 完成后）

## 已完成

| 阶段 | 内容 | 状态 |
|---|---|---|
| R1 | Topic 间隔规则 + Ordinal 机制 + 三命令字段级差异 | ✅ 完成（三份报告 + 代码落地 + 34 项测试） |

**R1 期间纠正的 5 个字段语义**：

| 字段 | 旧认识 | 实际 |
|---|---|---|
| `+40` | 元素 ID / 创建序号 | 该元素下一条 RepetitionHistory 记录下标（1-based，0=无） |
| `+1` | unknown1 | 状态字节：0=pending / 1=已排程 / 3=空槽 |
| `repetitions.dat[i]` | 没处理 | = interval + 1 |
| 新建元素 ordinal | `MaxOrdinal + 1` | `10000 + 活元素数`（EXTEST 上得 10011，我们之前算成 11） |
| **Topic 的 AF 锚点** | 1.2（套用 Item） | **1.01**（Topic 有独立公式） |

**Topic 与 Item 的算法是两套**：

```
Item   interval = ceil(old × AF)        AF' = 1.2 + (AF−1.2)×F(grade)
Topic  interval = Round(old × AF) + J   AF' = AF + (AF−1.01)×r/(r+15)   J ∈ [-1..3]
```

## 剩余：20 轮

| 轮 | 内容 | 剩余事件 |
|---|---|---|
| R2 | Topic 规则接进学习面板 + Ordinal 操作 + repetitions.dat 读写 + 三命令实现 | — |
| R3 | Auto-postpone 三项落地 + F(2)/扰动分布 + references 格式 + Workload 收尾 | — |
| R4 | 中文化机制 `smlang.pas` + 主窗口 | — |
| R5 | 中文化铺开（元素窗口 / 三主体窗口 / 40 个小窗体） | — |
| R6~R7 | `uSMMain` 213 → 90 | 123 |
| R8~R9 | `uElWind` 159 → 40 | 119 |
| R10~R11 | `uContents` 112→30 / `uBrowser` 72→20 / `uRegistryForm` 72→20 | 174 |
| R12 | `uOptions` 32 / `uElementFilter` 20 / `uLeechManagerDlg` 20 / `uImportMailDlg` 19 | 91 |
| R13 | `uBrImp` 40 / `uScriptEditor` 39 / `uAnalysisDlg` 36 | 115 |
| R14 | `uWebDlg` 32 / `uPlayerForm` 26 / `uFileBrowser` 24 / `uRotateForm` 18 / `uImgDown` 14 / `uCommanderDlg` 14 | 128 |
| R15~R16 | C 档 70 个小窗体（约 245 个事件） | 245 → 50 |
| R17 | 性能（10000+ 元素大集合） | — |
| R18 | 错误处理 + 稳定性 | — |
| R19 | 全量回归 + 原版交叉验收 | — |
| R20 | E 档 280 个「明确做不了」的统一提示 | 280 → 提示 |
| R21 | 最终验收 + README + tag | — |

## 明确不做的

| 类别 | 数量 |
|---|---|
| `uSleepForm` 睡眠优化 | 77 + 3 |
| E 档：原版格式未解（引用/Citation、背景图、MCT、闹钟、播放器状态） | ~120 |
| E 档：外部依赖（YouTube / Wikipedia / 特定 TTS / 邮件客户端） | ~80 |
| E 档：原版内部功能（SM 同步、注册服务器、特定搜索引擎） | ~50 |

## 里程碑

| 里程碑 | 完成轮次 | 空事件目标 | 窗体目标 |
|---|---|---|---|
| **M-A** 算法收尾 | R1~R3 ✅(R1) | — | — |
| **M-B** 中文化 | R4~R5 | — | 全中文 |
| **M-C** 界面可用 | R6~R11 | 1284 → ~450 | 80+ |
| **M-D** 功能完整 | R12~R16 | → ~480（含 280 做不了） | 85+ |
| **M-E** 产品级 | R17~R18 | — | 性能+错误处理 |
| **M-F** 交付 | R19~R21 | — | tag |

---

# 本次范围（2026-12-02 用户指定）

## 做：阶段 A / C / D

| 阶段 | 内容 | 轮次 | 状态 |
|---|---|---|---|
| **A** | 算法收尾（第二层阅读调度 + 第三层学习管理） | R1~R3 | R1 ✅ / R2~R3 待做 |
| **C** | 剩余菜单接线（主窗口 / 元素窗口 / 三主体 / B 档） | R6~R14 | 待做 |
| **D** | C 档小对话框 | R15~R16 | 待做 |

**本次范围合计 14 轮，R1 已完成，剩 13 轮。**

## 暂缓：阶段 B / E / F

| 阶段 | 内容 | 轮次 | 暂缓原因 |
|---|---|---|---|
| **B** | 界面中文化 | R4~R5 | 用户暂不做 |
| **E** | 工程质量（性能 / 错误处理） | R17~R18 | 用户暂不做 |
| **F** | 收尾（全量回归 / E 档提示 / tag） | R19~R21 | 用户暂不做 |

**注意**：阶段 B 暂缓意味着后面阶段 C/D 接线的新菜单项**仍用英文**，
等以后做 B 时统一中文化（届时会有一批返工，但结构上不影响）。

## 本次完成后的预期状态

| 指标 | 现在 | A/C/D 完成后 |
|---|---|---|
| 空事件 | 1284 | 约 **480**（其中 280 是明确做不了的 E 档） |
| 窗体达标（<=10 事件） | 68/90 | 约 **85/90** |
| 第一层 记忆算法 | 100% | 100% |
| 第二层 阅读调度 | ~70% | 约 **90%** |
| 第三层 学习管理 | ~80% | 约 **95%** |
| 界面语言 | 英文 | 英文（B 暂缓） |
| 工程质量 | ~15% | ~15%（E 暂缓） |

## 剩余轮次明细（只列 A/C/D）

| 轮 | 阶段 | 内容 |
|---|---|---|
| **R2** | A | Topic 规则接进学习面板 + Ordinal 操作 + `repetitions.dat` 读写 + 三命令实现 |
| **R3** | A | Auto-postpone 三项 + `F(2)`/扰动分布 + `references` 格式 + Workload 收尾 |
| **R6** | C | `uSMMain` 第一批（213 → 160） |
| **R7** | C | `uSMMain` 第二批（160 → 90） |
| **R8** | C | `uElWind` 第一批（159 → 95，图片编辑 / 发送） |
| **R9** | C | `uElWind` 第二批（95 → 40，概念链接 / 外部工具） |
| **R10** | C | 三主体窗口：`uContents` 112→60 / `uBrowser` 72→40 / `uRegistryForm` 72→40 |
| **R11** | C | 三窗口收尾：→ 30 / 20 / 20 |
| **R12** | C | `uOptions` 32 + `uElementFilter` 20 + `uLeechManagerDlg` 20 + `uImportMailDlg` 19 |
| **R13** | C | `uBrImp` 40 + `uScriptEditor` 39 + `uAnalysisDlg` 36 |
| **R14** | C | `uWebDlg` 32 + `uPlayerForm` 26 + `uFileBrowser` 24 + `uRotateForm` 18 + `uImgDown` 14 + `uCommanderDlg` 14 |
| **R15** | D | C 档前半约 35 个窗体 |
| **R16** | D | C 档后半约 35 个窗体 |

## 明确不做（A/C/D 范围内也不碰）

| 类别 | 数量 | 处理 |
|---|---|---|
| `uSleepForm` 睡眠优化 | 80 | 保留 DispatchAction |
| E 档：原版格式未解 | ~120 | 保留 DispatchAction |
| E 档：外部依赖 | ~80 | 保留 DispatchAction |
| E 档：原版内部功能 | ~50 | 保留 DispatchAction |

**这 330 个事件在 A/C/D 完成后仍然是空的**，等以后做 F 阶段时统一成「暂不支持」提示。

---

# 阶段 A 完成（R2 + R3）

日期：2026-12-02

## 交付

| 轮 | 内容 | 提交 |
|---|---|---|
| R2 | Topic 重复走实测公式 / Ordinal 操作 / repetitions + 三命令 / uElWind 集成 | `ed50235` `eb2083e` `2beb39a` `a3f6802` |
| R3 | 评分字节定论 / Topic 扰动定论 / Auto-postpone 三条件 / references / Workload / Item +40 | `a255cf0` `19a177d` `001d50b` `51a790c` `c61ee7b` |

## 新解出的东西

### 第二层（阅读调度）

```
Topic 间隔：new = Round(old × AF) + J          J = +1（实测 11/11）
Topic AF：  AF' = AF + (AF − 1.01) × r/(r+15)  anchor = 1.01
```

- 关掉 J 会让 Topic 卡在 1 天（要 17 次重复 AF 才涨到 1.5）
- J = +1 正好走出原版那条 `1 → 2 → 3 → 5` 链
- Topic 的 `+24` 是 **10**，不是 5（`+24` 是「记录类型/评分」混合字段）

### 第三层（学习管理）

| 项 | 结论 |
|---|---|
| 推迟计数 | `+49` TotalPostpones / `+53` RecentPostpones（int32，RTTI 字段表） |
| skip postpone | 比的是 RecentPostpones，且等价于 `recent >= N` |
| Priority / limit | `Priority=1` 启用，跳过 `priority.sub` 的 index 0..N-1 |
| Dilute | `=1` 连 non-outstanding 也推迟 |
| references | `+44` = ReferenceNo + `registry/Reference.*` + `reference.dat`（32B/引用，7 个 Text id） |
| time.tim | **Unix 秒**，12 字节/条 |
| time.dat | 4 字节/天，单位推断为秒 |

### 纠正的字段语义（阶段 A 累计 8 个）

```
+40        下一条 history  →  最后一条 history 行号（绝对行号）
+44        恒 0            →  ReferenceNo
+48        u32 FI          →  u8 FI（+49 是推迟计数，不是标志）
+49/+53    u8 改期标志     →  int32 TotalPostpones / RecentPostpones
+34        new/old 倍率    →  （待定：原版可能写「新 interval」）
history+24 评分            →  评分/类型混合（Item 1..5、Topic Next 10、Done/Forget 11/12）
history+27 类别恒 9        →  按元素固定的常量，与评分无关
新建 ordinal  10000+活元素+1 →  10000 + 活元素数
```

## 测试（全绿）

| 测试 | 结果 |
|---|---|
| `testtopicrule` | 34 / 0 |
| `testtopicrepeat` | 168 / 0 |
| `testordinal` | 132 / 0 |
| `testcommands` | 193 / 0 |
| `testlearnreal` | 57 / 0（python-side OK） |
| `testpostpone_extra` | 57 / 0 |
| `testpostpone` | 72 / 72 |
| `testsched` | OK |
| `--menuselftest` | ALL PASS（139 项） |

**合计 742+ 项检查全过。**

## 仍未解（已记录，不影响阶段 C 开工）

| 项 | 情况 |
|---|---|
| F 表冲突 | R3-A 测的 F(Great)=1.73 vs 现有表 1.0017，但 R3-A 的 Fail 与现有 F(3) 相同到 12 位 → 疑似 reps 依赖。属第一层（FSRS 负责），记为待查 |
| Topic 间隔上限 | u16 上限，未实测 |
| Done / Forget 的 11 / 12 | 谁对谁未定 |
| `+34` 语义 | 倍率 vs 新间隔，两者在 old=1 时数值相同，早期观察分不开 |
| Spread / Blend ordinal | 无实测，标【推断】 |
| 推迟量公式 | 不是简单 `×(1+delay%)`，原版按当日负担调平 |
| `postpone.ini` | 只写不读，是输出快照，不是配置输入 |

## 数据安全

`C:\supermemo\systems\EXTEST\info\ElementInfo.dat` 哈希 `ECEC7FAC6849A9FF`
与 master 一致；阶段 A 全程零文件变更。

---

# 阶段 C 完成（R6~R16 + D1/D2/D3）

日期：2026-12-02

## 完成判据对照

| 判据 | 目标 | 实际 | 结果 |
|---|---|---|---|
| 空事件 | 1279 → 约 480 | **321**（净减 958；其中约 250 是真实未接 stub，71 处是 WiredAction 自身） | ✅ 超额 |
| 达标窗体 | 68/90 → 约 85/90 | **85 / 90** | ✅ 达成 |
| lazbuild | 每步绿 | 绿 | ✅ |
| --menuselftest | ALL PASS | ALL PASS（139 个 tag=0，异常 0） | ✅ |
| 每轮提交已推送 | 是 | 未推送 0 | ✅ |

## 仍 >10 的 5 个窗体（如实记录）

| 窗体 | 空事件 | 说明 |
|---|---|---|
| `uElWind` | 101 | 元素窗口；剩的是 HTML 内部链接 5 / 组件 hyperlink 3 / Concept 其余 4 / reference 标签 7 / Shape 填充 4 / GIF 无编码器 / 下载邮件 OLE 翻译等 E 档 |
| `uSleepForm` | 77 | **明确不做**（睡眠优化，用户已排除） |
| `uSMMain` | 35 | 主窗口；剩的是 Shape 3 / OLE Program Number / E 档外部依赖 / 无格式依据的一批 |
| `uContents` | 17 | 知识树；剩 Accept/Escape、Linkmember、MakeHook/MakeRoot、MergeReferences、SetDifficultyOrdinal 等 |
| `uRegistryForm` | 12 | 注册表；剩 Neural / 元素生成管线 / filespace 策略 / 翻译存储 / .FLT |

## 本阶段解出 / 纠正的字段与格式

| 项 | 结论 |
|---|---|
| 元素 `+44` | ReferenceNo（原以为是「恒 0」） |
| 元素 `+69` | **ConceptNo**（SetConceptNo 还会改写 `+0` 元素类型） |
| 元素 `+73` | **LinkNo**（元素链接，不是正文 `<A>`） |
| 元素 `+48` | u8 FI（原以为 u32；`+49` 是推迟计数不是标志） |
| 元素 `+49/+53` | int32 TotalPostpones / RecentPostpones |
| 历史 `+0` | **元素槽位号本身**（不是 titleTextId，也不是槽位+1） |
| 历史 `+24` | 评分 / 动作码混合（Item 1..5、Topic Next 10、Done/Forget 11/12） |
| 历史 `+27` | 按元素固定的常量，与评分无关 |
| `registry/Link.*` | 元素链接四件套 + `+26` = ownerElement |
| `registry/Reference.*` | 引用四件套 + `reference.dat` 32B/引用（7 个 Text id） |
| `registry/Concept.*` | 概念四件套（与 Text/Link 同构） |
| **活记录 linkType = 0 的族** | **Link / Reference / Concept 三个**（其余族是 linkType<>0）；判活必须用 `rtxOffset<>0` |
| `registry/*.rtx` 墓碑 | 随机访问族整条填 `0x02`；**Template 族只能填名字字节**（顺序解析） |
| `stats/time.tim` | **Unix 秒**，12 字节/条（旧记录「比 Unix 少 19.62 年」是误读） |
| `concept.dat` | 65 字节/条 = 16 x int32 + 1 字节（统计块，不是可写配置） |

## 四次「原版接受我们写的数据」

| 子系统 | 验证方式 |
|---|---|
| references | 原版把我们的 Text 成员读成元素标题；10 个文件哈希前后不变 |
| 元素链接 | 原版 `Concepts -> List links` 列出我们链的 7、8；5 个文件哈希不变 |
| 元素创建 | `VerifyContents` 通过；Text 链 0 issues |
| alg17 矩阵 | 21 个点**逐个 double** 与矩阵复算一致 |

## 工程教训（写进各单元注释）

1. **漏 `{$R *.lfm}` = 空白窗口，而 lazbuild 不报错**
   （全库 90 个窗体单元已复查：89 个有；`uLearnForm` 是代码建控件，故意没有）
2. **`smactions.OpenRebuiltForm` 的 `PopulateForm` 会覆盖你的表格**
   → 真实数据加载必须放 `DoShow`/`FormShow`，不能放 `FormCreate`
3. **`error code 5` = 僵尸句柄** → 改名 `sm19.exe` 重试，不要重启
4. **同名遮蔽**：`Copy`/`Clear` 按钮会让 `Copy(txt,1,120)` 解析成 TButton
   → 必须 `System.Copy`；局部变量不能叫 Name/Text/Left/Right/Parent/Text
5. **`compat.pas` 把一批控件降级成桩**（TMediaPlayer→TPanel、
   TDirectoryListBox→TListBox、TRichEdit→TMemo、TTabSet→TPanel 等）
6. **本机 LCL 没有样式引擎**（`TStyleManager` 不存在）
7. **exe 没有版本资源** → About 框用真实构建时间/大小，不编造版本号
8. **`--browser-selftest` 不幂等**（会写 `priority.sub`）→ 必须用一次性副本

## 提交

R6 `d669b1e` → D1 `a6fc7ef`，共 17 个提交，全部已推送。
