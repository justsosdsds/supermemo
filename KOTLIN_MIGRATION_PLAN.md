# Kotlin + Compose Desktop 迁移可行性评估

## 1. 现有代码耦合分析

### 架构分层（已验证）

```
┌─────────────────────────────────────────────┐
│  LCL UI 层（53 个单元，Forms/Controls 依赖）  │
│  uElWind / uSMMain / uContents / uBrowser... │
├─────────────────────────────────────────────┤
│  纯业务逻辑层（27 个单元，零 LCL 依赖）        │
│  smcollection / smwrite / smsched /          │
│  smrealfactor / smcommands / smextract /     │
│  smcloze / smpriority / smworkload / ...     │
├─────────────────────────────────────────────┤
│  RTL 基础（Classes, SysUtils, Math）          │
└─────────────────────────────────────────────┘
```

**关键发现：业务逻辑已经完全解耦！**

- 27 个纯业务单元只依赖 `Classes, SysUtils, Math`（RTL）和彼此
- 没有任何 `Forms, Controls, LCL, Graphics, ExtCtrls, StdCtrls` 依赖
- 这意味着**可以直接转译为 Kotlin，不需要通过进程接口调用**

### 核心模块清单

| 模块 | 行数 | 接口数 | 功能 | 转译难度 |
|---|---|---|---|---|
| smcollection | 668 | 52 | 集合读取（ElementInfo/contents/registry） | 低 |
| smwrite | 1010 | 48 | 元素/contents 写入（两阶段提交） | 低 |
| smsched | 537 | 34 | 调度字段读写（reps/interval/AF） | 低 |
| smrealfactor | 457 | 12 | AF 公式 + Topic 间隔公式 | **极低** |
| smcommands | 1034 | 43 | Remember/Reschedule/Queue | 低 |
| smextract | 1178 | 44 | 摘录（Extract） | 中 |
| smcloze | 866 | 33 | 挖空（Cloze） | 中 |
| smpriority | 1559 | 58 | 优先级/队列管理 | 中 |
| smworkload | 540 | 27 | 负载统计 | 低 |
| smoutstanding | 939 | 41 | 到期队列重建 | 中 |
| smderived | 481 | 33 | 派生缓存维护 | 低 |
| smfsrs | 730 | 44 | FSRS 记忆算法 | **极低** |
| smtextreg | 531 | 34 | 文本注册表读写 | 低 |
| smcompon/wr | 824 | 50 | 组件读写 | 中 |
| smordinal | 553 | 25 | Ordinal 排序 | 低 |
| **总计** | **~11,700** | **~530** | | |

## 2. 两条路线的成本对比

### 路线 A：进程接口调用 Pascal 引擎

```
Kotlin UI ──stdin/stdout──> Pascal CLI 引擎 ──文件──> 集合数据
```

**优点**：
- 不改现有代码，零风险
- 1-2 天就能跑通

**缺点**：
- 每次操作都要启动进程（延迟 ~100ms）
- 数据序列化/反序列化开销
- 无法在 Kotlin 侧做增量操作（如拖拽排序）
- 调试困难（两套代码栈）
- **AnkiDroid 接入时要再包一层**

**成本估计**：3-5 天（CLI 封装 + JSON 协议 + Kotlin 调用层）

### 路线 B：直接转译为 Kotlin（推荐）

```
Kotlin UI ──函数调用──> Kotlin 业务层 ──文件──> 集合数据
```

**优点**：
- 零延迟（函数调用）
- 统一代码栈，调试方便
- Compose Desktop 原生支持
- AnkiDroid 接入时直接复用
- 可以逐步迁移（先转核心 5 个模块）

**缺点**：
- 需要逐行转译 Pascal → Kotlin
- 字节级操作（`Move`, `PutU16`, `GetI32`）要小心

**成本估计**：
- 核心 5 模块（smcollection/smsched/smrealfactor/smcommands/smwrite）：**5-7 天**
- 完整 27 模块：**15-20 天**
- Kotlin 已有 `ByteBuffer` / `ByteArray` 天然支持字节操作

### 结论：**路线 B（直接转译）**

理由：
1. 业务逻辑已经解耦，转译是机械工作
2. 11,700 行 Pascal → Kotlin 约 8,000 行（Pascal 冗长）
3. 530 个接口中核心学习路径约 100 个
4. Kotlin 的 `ByteBuffer` 比 Pascal 的 `Move`/`PutU16` 更安全
5. 长期看 AnkiDroid 接入成本更低

## 3. Kotlin 原型计划

### 最小可运行原型（MVP）

目标：验证 5 个核心流程
1. **知识树**（Contents 树形显示）
2. **文章显示**（HTML 渲染）
3. **文本选择**（鼠标拖选）
4. **Extract**（选中 → 摘录成子元素）
5. **Next repetition**（Topic 调度）

### 技术栈

```
Kotlin 2.0 + Compose Desktop 1.7
├── ui/          Compose 界面
│   ├── MainScreen.kt      主窗口（菜单+工具栏+内容区）
│   ├── ContentsTree.kt    知识树
│   ├── ArticleView.kt     文章显示（WebView 或自绘）
│   └── StatusBar.kt       状态栏
├── engine/      业务逻辑（从 Pascal 转译）
│   ├── Collection.kt      集合读取
│   ├── ElementWriter.kt   元素写入
│   ├── Scheduler.kt       调度公式
│   ├── Commands.kt        Remember/Reschedule/Queue
│   └── Extractor.kt       摘录
└── data/        数据模型
    ├── ElementInfo.kt     118 字节记录
    ├── Contents.kt        37 字节记录
    └── Registry.kt        注册表
```

### 阶段计划

| 阶段 | 内容 | 时间 | 验收 |
|---|---|---|---|
| P1 | 项目骨架 + Collection 读取 | 1 天 | 能读 EXTEST 并显示元素列表 |
| P2 | 知识树 + 文章显示 | 2 天 | 树形导航 + HTML 渲染 |
| P3 | 文本选择 + Extract | 2 天 | 选中文字 → 创建子元素 |
| P4 | Next repetition + 状态栏 | 1 天 | Topic 调度公式 + 状态显示 |
| P5 | 数据安全验证 | 1 天 | 与 Pascal 版本字节级对比 |

**总计：7 天出 MVP**

## 4. 数据安全保证

- 所有写操作走**两阶段提交**（先写 .tmp 再改名）
- 与 Pascal 版本**字节级对比**验证一致性
- 原始 Pascal 工程**完全保留**，不做任何修改
- 新 Kotlin 代码在独立目录 `kotlin/`，不影响现有构建

## 5. AnkiDroid 接入预留

Kotlin 业务层可以直接被 AnkiDroid 复用：
- `engine/` 模块是纯 Kotlin，无 UI 依赖
- 数据模型（ElementInfo/Contents）可以直接映射到 Anki 的 Note/Card
- FSRS 算法已经有 Kotlin 实现（`smfsrs.pas` 的转译）
