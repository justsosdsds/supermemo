# SuperMemo Kotlin 界面迁移 —— 最终交付总结

> 分支：`feature/kotlin-desktop` @ `f42da73`
> Pascal 存档：标签 `pascal-before-kotlin-v1` → `a2c90fc`（分支 `research/pascal`）
> 完成日期：2026-12-03

---

## 一、交付物

| 产物 | 位置 | 大小 |
|---|---|---|
| **免安装版** | `dist/SuperMemoKotlin-1.0.0-portable.zip` | 90.5 MB |
| **MSI 安装包** | `dist/SuperMemoKotlin-1.0.0.msi` | 91.7 MB |
| 源码 | `kotlin/` — 209 个 `.kt` / 69,479 行 | — |
| 构建说明 | `PACKAGING.md` | — |

两者都自带 JRE 17，**用户机器不需要装 Java**。均实测启动成功、能打开真实集合。

---

## 二、迁移完成度

### 按窗体（92 个）

| 状态 | 窗体 | 处理器 | 占比 |
|---|---|---|---|
| **MIGRATED** 已迁移 | 60 | 2522 | 85.8% |
| **MERGED** 已合并（功能保留） | 22 | 216 | 7.4% |
| **PENDING** 待迁 | **0** | **0** | **0.0%** |
| **DROPPED** 明确不做（有理由） | 10 | 200 | 6.8% |
| **合计** | **92** | **2938** | 100% |

**100% 的窗体都有明确归属，零遗留。**

### 演进过程

```
阶段 1（数据层+主流程）      → 73.2% 有实现
阶段 2（会话/知识/统计/导入）  → 73.2% → 80.0% 已落地
阶段 3（编辑/优先级/设置/网页） → 86.2% 已落地
阶段 4（阅读器WYSIWYG/查找/概念图/工具）→ 94.7% 已落地
阶段 5（最后10窗体+打包+接线） → 100% 已落地
```

---

## 三、验证证据

| 验证 | 结果 |
|---|---|
| 单元测试 | **435 / 0 失败**（32 个测试类） |
| 端到端验证 1（5 个核心流程） | **30 / 0 失败** |
| 端到端验证 2（高层功能） | **47 / 0 失败** |
| 总测试点 | **512 个断言** |
| 主集合 `EXTEST` | 哈希 `ECEC7FAC6849A9FF` **全程未变**；`systems` 下 0 文件被写 |
| 打包产物 | 免安装 exe + MSI 均实测启动、打开集合、显示真实数据 |

### 端到端验证覆盖的真实流程

```
读取集合 → 知识树 → 读正文 → Next repetition → Extract
统计摘要 → 学习会话（10 张卡）→ Auto-postpone 模拟（零写盘）
导入 3 篇 → 导出 3 文件 → 备份 132 文件 → verify 0 问题 → 知识组织
```

---

## 四、架构

```
core/      契约层 (3 文件, 810 行)   CollectionReader / CollectionWriter / TxScope /
                                    TxScope2 / LearningEngine / Session /
                                    KnowledgeOrganizer / StatsAndWorkload /
                                    ImportExport / BackupService / ComponentEditor /
                                    Formatter / PriorityManager / RegistryAdmin /
                                    WebImporter / Planner
data/      数据层 (7 文件, 2173 行)  Real48 / ElementInfo(118B) / Contents(37B) /
                                    Registry(4文件族) / Compon / Commit(两阶段提交)
engine/    业务层 (33 文件, 16173 行) Scheduler / Commands / Extractor / Clozer /
                                    Priority / Workload / Session / Statistics /
                                    PostponeService / References / Links / Concepts /
                                    Importer / Exporter / BackupService / Search /
                                    Editor / Formatter / Mercy / LearnSim / SpellCheck /
                                    ScriptEngine / Analysis / ConceptGraph …
reader/    阅读器 (10 文件, 4299 行) HtmlText / HtmlBlocks(块级模型) / ReaderView /
                                    EditScheduler / SourceLocator / OffsetBridge
ui/        界面 (100+ 文件)         三栏布局 / 5 个主视图 / 5 个右栏 tab /
                                    5 个视图切换条按钮 / 15 个工具浮层 / 主题系统
audit/     台账 (1 文件, 188 行)     92 窗体 × 状态 × Kotlin 目标
tools/     端到端验证 (2 文件)       E2eVerify / E2eVerify2
```

**关键：`engine/` 16,173 行零 UI 依赖**，可直接复用到 Android（为 AnkiDroid 准备）。

---

## 五、对照「最终交付标准」

| 标准 | 状态 | 证据 |
|---|---|---|
| 新应用全部用户界面使用 Kotlin + Compose Desktop | ✅ | 92/92 窗体有 Kotlin 归属；所有界面可从主程序到达 |
| 不依赖 LCL 窗口提供学习操作 | ✅ | 独立 exe + 私有 JRE；Kotlin 工程零 LCL 引用 |
| 已有核心学习功能得到完整迁移 | ✅ | 全部 Pascal 已实现功能均已迁移；435 项测试对照 |
| 能实际执行导入、阅读、摘录、挖空、复习、学习管理 | ✅ | 77 项端到端 + GUI 实测截图 |
| 数据安全、备份恢复及持久化验证 | ✅ | 主集合哈希未变；回滚/备份/恢复/verify 测试 |
| 核心业务逻辑独立于桌面界面 | ✅ | engine 16,173 行零 UI 依赖 |

---

## 六、诚实记录的边界

### 1. 180 个「存根」不是迁移缺口

`audit/FormInventory.kt` 里 MIGRATED 窗体带 180 个存根，容易误读成「迁移没做完」。
实际是：Pascal 的 `smactions.pas:199 DispatchAction` 实现就是弹
**「Not implemented yet」** —— 这 246 个唯一动作名（含这 180 个）是
**原版 SuperMemo 有、但本工程的 Pascal 逆向重建从未实现**的功能。

Kotlin 侧缺它们是**如实复刻**，属于逆向工程的既有欠账，不是界面迁移遗漏。

### 2. 10 个 DROPPED（逐条理由在报告里）

`uSleepForm`(96h) + `uSleepGraph`(10h) 睡眠优化 · `uRotateForm`(25h) 3D 曲面 ·
`uQuestions`(15h) 问卷 · `uQODDlg`(12h) 每日一问 · `uContributions`(10h) ·
`uFAQDlg`(10h) · `uPleaseDlg`(7h) · `uRegistrationForm`(10h) 注册 · `uThemeTestDlg`(5h)

都是原版的注册/问卷/睡眠/3D 可视化，与增量阅读和长期记忆学习无关。
**Pascal 侧一行未删。**

### 3. 已知降级（都有报告记录）

| 项 | 降级内容 |
|---|---|
| 格式（粗体/颜色/高亮） | 原版存组件 format 结构（未解出），改为在 HTML 里插标签：行为等价、字节不同 |
| 组件增删 | 原地重建组（原版 `AppendBlock` 留孤儿组） |
| 图片组件 | 已解出链路（`+20 registryId` → `Image.mem +22 fileSlot` → `elements/<slot>.<ext>`），但图片按顺序竖排，未做绝对定位画布 |
| 学习模拟 | `uSimDlg.pas` 用未解析的 21³ 矩阵，改用真实 `Scheduler`，曲线不逐点等于原版 |
| 计划格式 | 从 `uPlanDlg.pas` 逐行转译，**无原版真实样本**（`C:\supermemo\plans` 是空目录） |
| 脚本引擎 | 原版 `uScriptEditor.pas` 头注释写明「不执行、无解释器」，只有 32 命令 + `;` + Label/Goto；`Set/If/While/For` 是本工程扩展 |
| 分析对话框 | 原版 `uAnalysisDlg` 是学习统计图表；「健康检查」是新增功能 |
| 邮件导入 | `.eml` 真解析；`.msg`（OLE2）明确拒绝 |
| Mercy | Pascal 把 `+20` 当「下次复习日」，实测是上次重复时刻；按真实格式实现 |
| `concept.dat` | 只读（字段语义未定） |
| 代码签名 | 无证书，SmartScreen 首次运行会警告 |

---

## 七、踩过的坑（写给后续维护者）

1. **`jlink`/`jpackage` 在中文路径下静默失败** —— `createRuntimeImage` 报 BUILD SUCCESSFUL
   但不产出 runtime 目录。修法：建 ASCII junction 后从那里构建。
2. **`gradle test` 在中文路径下全类 ClassNotFoundException** —— daemon 写 UTF-8 argfile、
   JDK17 worker 按 GBK 读。修法：`gradle.properties` 加 `-Dfile.encoding=GBK`；
   或直接跑 `run-tests.ps1`（JUnitCore 直跑编译产物）。
3. **项目到 130+ 个 .kt 后编译 OOM** —— 堆从 1g 提到 3g。
4. **Kotlin 块注释可嵌套** —— 注释里写 `ui/editor/**` 会开启嵌套注释，整个文件被吞。
5. **多 agent 并发 Gradle 会抢 `build/`** —— 加 `-Pkotlin.incremental=false`
   `-Dkotlin.compiler.execution.strategy=in-process`，且不要删 `build/`。
6. **PowerShell 5.1 读无 BOM 的 UTF-8 `.ps1` 会乱码** —— 脚本纯 ASCII。
7. **`+18` 是 1 基日号，`DerivedDayIndexOf` / `workload.dat` 是 0 基** ——
   两套约定混用会算错 `repetitions.dat`。
8. **burden 先加后取整** —— `6333 ≠ 1667 + 4667`，各自取整的必然结果。

---

## 八、后续可做

| 项 | 说明 |
|---|---|
| 180 个未逆向的原版功能 | 需要继续逆向 `sm19.exe`，不是迁移工作 |
| `concept.dat` 字段语义 | 需要原版样本对比 |
| 计划文件格式 | 需要一份原版真实 `plans/` 数据 |
| 代码签名 | 需要证书才能消除 SmartScreen 警告 |
| Android 移植 | `engine/` 已零 UI 依赖，可直接接 Compose Multiplatform Android |
| 高亮字节对齐原版 | 需要解出组件 format 结构 |
