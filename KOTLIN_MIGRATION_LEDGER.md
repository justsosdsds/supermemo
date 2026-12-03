# SuperMemo 界面 Kotlin 化迁移台账

> 起点：`a2c90fc`（feature/android-m0-m1）
> 分支：`kotlin-migration`
> 目标：全部用户界面迁到 Kotlin + Compose Desktop，Pascal 保留为参考/验证平台

---

## 一、审计结果（2026-12-03 自动扫描）

| 指标 | 数值 |
|---|---|
| Pascal 窗体 | **90 个** |
| 事件处理器 | **2,873 个** |
| 未接 stub | **250 个** |
| 纯业务单元（零 LCL 依赖） | **27 个** |
| UI 混合单元 | 53 个 |
| 核心业务单元代码量 | 452 KB |

### 分层结论

```
┌─────────────────────────────────────────────┐
│  LCL UI 层（53 单元）  ← 全部由 Kotlin 重写   │
├─────────────────────────────────────────────┤
│  纯业务层（27 单元，零 LCL）← 直接转译 Kotlin  │
│  smcollection/smwrite/smsched/smrealfactor/  │
│  smcommands/smextract/smcloze/smpriority/    │
│  smworkload/smoutstanding/smderived/smfsrs/  │
│  smtextreg/smcompon/smcomponwr/smordinal/    │
│  smelwindlearn                               │
├─────────────────────────────────────────────┤
│  RTL（Classes/SysUtils/Math）← Kotlin 标准库   │
└─────────────────────────────────────────────┘
```

**关键判断：不需要 pascal-bridge。** 业务层零 LCL 依赖，直接转译比做跨语言桥接更简单、更可维护。这也直接满足「为 AnkiDroid 做准备」——转译后的 Kotlin 代码在 Android 上可直接复用。

---

## 二、17 个功能组 × 窗体映射

| 组 | 名称 | 窗体数 | 处理器 | 未接 | Kotlin 目标 |
|---|---|---|---|---|---|
| 1 | 主窗口与导航 | 4 | 483 | 34 | `ui/shell/` |
| 2 | 集合管理 | 3 | 15 | 0 | `ui/welcome/` |
| 3 | 知识树 Contents | 1 | 187 | 16 | `ui/contents/` |
| 4 | Browser 知识浏览器 | 5 | 268 | 5 | `ui/browser/` |
| 5 | Element 阅读与编辑 | 7 | 519 | 100 | `ui/reader/` + `reader/` |
| 6/7 | Topic 阅读 / Item 复习 | 1 | 120 | 0 | `ui/learn/` |
| 8 | Extract / Cloze | 2 | 18 | 0 | `ui/tools/` |
| 9 | 优先级 | 3 | 51 | 0 | `ui/priority/` |
| 10 | Auto-postpone | 3 | 58 | 0 | `ui/postpone/` |
| 11 | 学习队列 | 2 | 15 | 0 | `ui/learn/` |
| 12 | Workload | 3 | 60 | 0 | `ui/workload/` |
| 13 | 统计与历史 | 7 | 85 | 0 | `ui/stats/` |
| 14 | Concept/Reference/Link | 5 | 185 | 15 | `ui/concept/` |
| 15 | 导入导出/搜索/设置 | 24 | 322 | 10 | `ui/dialogs/` |
| 16 | 备份与恢复 | 2 | 34 | 0 | `ui/recovery/` |
| 17 | 其他 | 21 | 355 | 79 | `ui/misc/` |

**明确不迁移**：`uSleepForm`（76 个未接，用户已排除睡眠优化子系统）

---

## 三、Kotlin 工程架构

```
kotlin/
├── build.gradle.kts
├── src/main/kotlin/com/supermemo/
│   ├── core/Contracts.kt          共享契约（接口定义，四方共用）
│   ├── audit/FormInventory.kt      90 窗体迁移台账
│   ├── data/                       数据模型
│   │   ├── ElementInfo.kt          118 字节元素记录
│   │   ├── Contents.kt             37 字节树记录
│   │   ├── Registry.kt             注册表 4 文件族
│   │   ├── Compon.kt               组件
│   │   └── Real48.kt               Delphi 6 字节浮点
│   ├── engine/                     业务逻辑（纯 Kotlin，无 UI）
│   │   ├── Collection.kt           集合读取
│   │   ├── CollectionWriter.kt     集合写入 + 两阶段提交
│   │   ├── Scheduler.kt            Topic/Item 调度公式
│   │   ├── Commands.kt             Remember/Reschedule/Queue
│   │   ├── Extractor.kt            Extract
│   │   ├── Clozer.kt               Cloze
│   │   ├── Priority.kt             优先级 + Auto-postpone
│   │   └── Workload.kt             负载 + Outstanding
│   ├── reader/                     阅读器
│   │   ├── ReaderView.kt           WebView / 选区
│   │   └── HtmlText.kt             HTML ↔ 纯文本偏移
│   └── ui/                         Compose 界面
│       ├── theme/Theme.kt          设计系统
│       ├── shell/MainScreen.kt     三栏布局
│       ├── contents/ContentsPanel.kt
│       ├── reader/ReaderPane.kt
│       ├── properties/PropertiesPanel.kt
│       └── ...
└── src/test/kotlin/com/supermemo/  单测
```

---

## 四、并行分工（写作用域互不重叠）

| Agent | 模块 | 文件所有权 | 状态 |
|---|---|---|---|
| **data-core** | 数据核心 | `data/**`, `engine/Collection.kt`, `engine/CollectionWriter.kt`, `engine/Registry.kt` | IN_PROGRESS |
| **learning-core** | 学习引擎 | `engine/Scheduler.kt`, `Commands.kt`, `Extractor.kt`, `Clozer.kt`, `Priority.kt`, `Workload.kt` | IN_PROGRESS |
| **desktop-ui** | 现代化界面 | `ui/**`, `Main.kt` | IN_PROGRESS |
| **reader** | 阅读器 | `reader/**` | IN_PROGRESS |
| **lead** | 契约+审计+集成 | `core/Contracts.kt`, `audit/**`, 集成验证 | 契约/审计完成 |

---

## 五、迁移进度（按功能组）

| 组 | 状态 | 说明 |
|---|---|---|
| 共享契约 | ✅ 完成 | `core/Contracts.kt` 编译通过 |
| 审计台账 | ✅ 完成 | 90 窗体 × 17 组 |
| 数据核心 | ⏳ 进行中 | Real48 + 两阶段提交 + CollectionWriter |
| 学习引擎 | ⏳ 进行中 | Scheduler + Commands + Extract + Cloze |
| 现代化界面 | ⏳ 进行中 | 三栏布局 + 主题 + 命令面板 |
| 阅读器 | ⏳ 进行中 | WebView 评估 + 选区 |
| 集成验证 | ⏸ 待启动 | 等 A/B/C/D 完成 |

---

## 六、验证标准（每个功能必须过）

1. **能实际执行** —— 按钮真的调用引擎，不是空实现
2. **结果符合逆向结论** —— 用 Pascal 测试数据对照
3. **数据正确保存** —— 写盘后重新读一致
4. **关闭重开状态一致** —— 持久化验证
5. **不损坏知识库** —— 原始集合哈希不变
6. **不引入排程错误** —— repetitions/workload/history 一致

### 已有 Pascal 测试可直接复用为验收依据

| 测试 | 项数 | 用途 |
|---|---|---|
| `testworkflow2` | 324 | 完整增量阅读工作流 |
| `testtopicrepeat` | 170 | Topic 调度 |
| `testcommands` | 193 | 三命令 |
| `testautopostpone` | 193 | 自动推迟 |
| `testordinal` | 132 | Ordinal |
| `testoutstanding` | 76 | 到期队列 |
| `testtopicrule` | 34 | Topic 规则 |
| `testtopicjitter` | 12 | 抖动 |
| `testcontentsdead` | 5 | 死行校验 |

**Kotlin 侧要写等价的测试**，用同一份 EXTEST 数据，对比同样的断言。

---

## �ߡ��׶� 2 �ƻ��������У�

�׶� 1 ���������ݲ� + ѧϰ���� + �����̽��� + �Ķ�����161 ���� + 30 �˵���ȫ�̡�
�׶� 2 Ŀ�꣺���빦���� 4/6/7/11/12/13/14/15/16��

### ��Լ��չ��lead������ɣ�
`core/Contracts2.kt` ������
- `TxScope2`��9 ��д��������`putQueueOrder` / `putElementHtml` / `putReadPoint` /
  `clearReadPoint` / `putHighlight` / `putPostponeCounters` / `putOutstanding` / `putOutstandingDay`
- `LearningSession`��Item Q/A ����Ự��
- `KnowledgeOrganizer`��Reference / Link / Concept��
- `StatsAndWorkload`��ͳ�� / ���� / Auto-postpone��
- `ImportExport` + `BackupService`

### ���зֹ�

| Agent | ģ�� | �ļ�����Ȩ | ������ |
|---|---|---|---|
| **txscope2** | д�����չ | `engine/CollectionWriter.kt`, `engine/Collection.kt` | ���� |
| **learning-flow** | Item ��ϰ�Ự | `engine/Session.kt`, `engine/ItemReview.kt`, `ui/learn/**` | 6/7/11 |
| **knowledge-org** | ֪ʶ��֯ + Browser | `engine/{References,Links,Concepts,KnowledgeStore}.kt`, `ui/browser/**`, `ui/concept/**` | 4/14 |
| **stats-workload** | ͳ�� + �Ƴ� | `engine/{Statistics,PostponeService,StatsStore}.kt`, `ui/stats/**`, `ui/workload/**` | 9/10/12/13 |
| **import-export** | ���뵼�� + ���� | `engine/{Importer,Exporter,BackupService}.kt`, `ui/import/**` | 15/16 |

### �׶� 2 ���ձ�׼

ÿ��������������
1. �½�����ʵ��ִ�У���ť��ĵ����棩
2. �������������ۣ��� Pascal �����ݶ��գ�
3. ������ȷ���棨д�̺��ض�һ�£�
4. �ر��ؿ�״̬һ��
5. ����֪ʶ�⣨master ���Ϲ�ϣ���䣩
6. �������ų�/��ʷ����

����ʱҪ������
- `run-tests.ps1` ���������׶� 1 ���� 161���׶� 2 Ӧ�������ӣ�
- �˵�����֤����չ��`tools/E2eVerify.kt` Ҫ�������̣�
- ���������ʵ���ͼ
