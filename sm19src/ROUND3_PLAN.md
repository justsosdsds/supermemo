# 第三轮任务计划：数据层缺口 + uElWind 元素窗口

日期：2026-12-01
目标：补齐数据层剩余缺口，接上元素窗口的组件/模板功能——**让日常使用没有"点了没反应"的明显缺口**

---

## 任务总览

| # | 任务 | 类型 | 改哪些文件 |
|---|---|---|---|
| D1 | 媒体文件读写 | 新建 | `units/smmedia.pas` |
| D2 | 模板系统写入 | 新建 | `units/smtemplate.pas` |
| D3 | 未解字段语义 | 只读分析 | 报告 + `work/` 脚本 |
| D4 | Forgetting index | 只读分析 | 报告 |
| D5 | 推迟的 Skip 条件 | 只读分析 | 报告 |
| T1 | `uElWind` 元素窗口 | 改现有 + 新建 | `units/uElWind.pas` + 新建 `units/smelwind*.pas` |

**D3/D4/D5 合并为一个 agent**（都是"查清楚某个东西在哪"）。

---

## D1：媒体文件读写

### 现状

```
registry/Image.mem   不存在（或 0 字节）
registry/Sound.mem   不存在
registry/Video.mem   不存在
```

样本集合里**没有任何真实媒体数据**，只有空的媒体组件实例（`registryId = 0`）。

### 要查清楚的

1. **媒体文件存在哪**
   - `registry/Image.mem` 的成员记录是什么结构？（30 字节，同 Text.mem？）
   - 图片文件本身存在哪？`elements/` 下？`registry/` 下？
   - 文件名怎么关联到成员？

2. **`registryId` 怎么指向文件**
   - `Image.mem` 的成员文本是不是文件名？
   - 有没有独立的文件存储目录？

3. **造一个测试样本**
   - 用原版 SuperMemo 的 `Insert image` 命令插一张图
   - 抓出它写了哪些文件、什么格式
   - 这是**最可靠的路径**——原版的产物就是 ground truth

### 交付

```pascal
unit smmedia;
interface
uses Classes, SysUtils, smcollection;

type
  TSMMediaKind = (mkImage, mkSound, mkVideo);

{ 列出集合里所有媒体成员 }
function ListMedia(ACollection: TSMCollection; Kind: TSMMediaKind;
  out Names: TStringList): Boolean;

{ 取某个媒体成员的实际文件路径（可能是临时导出） }
function MediaFilePath(ACollection: TSMCollection; Kind: TSMMediaKind;
  Member: Integer; out Path: string): Boolean;

{ 添加一张图片：把文件复制进集合，注册成员，返回 member id }
function AddImage(ACollection: TSMCollection; const SourceFile: string;
  out Member: Integer; out Message: string): Boolean;
```

---

## D2：模板系统写入

### 现状

```
Template.mem   510 字节
Template.rtx   246 字节
Template.lst     0 字节（空！）
Template.ptr    68 字节
```

**能读，不能写。**

### 要查清楚的

1. **`Template.mem` 的成员记录**（30 字节？同 `Text.mem`？）
2. **成员记录 `+22` 的 i32** —— 子 agent 之前发现「`RegMemElem17` 成员记录 +22 = 该成员的 compon.dat 组偏移」，要验证模板是不是也这样
3. **`Template.lst` 为 0 字节说明什么** —— 模板不需要引用链？
4. **怎么用原版造模板** —— 原版的「Save as template」会写什么

### 交付

```pascal
unit smtemplate;
interface
uses Classes, SysUtils, smcollection, smcompon;

type
  TSMTemplate = record
    Member: Integer;
    Name: string;
    ComponPos: Integer;     { 组件组在 compon.dat 的偏移 }
    Components: TSMComponents;  { smcompon 里的类型 }
  end;
  TSMTemplates = array of TSMTemplate;

function ReadTemplates(ACollection: TSMCollection): TSMTemplates;
function FindTemplate(ACollection: TSMCollection; const Name: string;
  out Index: Integer): Boolean;
function ApplyTemplate(ACollection: TSMCollection; ElementSlot,
  TemplateIndex: Integer; out Message: string): Boolean;
```

---

## D3 + D4 + D5：未解字段语义（合并）

### 要查的五个东西

| 字段 | 位置 | 已知 |
|---|---|---|
| `+34` | ElementInfo 6 字节 | 值 ∈ {0,1,2,3,4,6}，是 interval（Agent O 已确认） |
| `+40` | ElementInfo 21 字节 | 完全未解 |
| `+109` | ElementInfo 9 字节 | 尾部未解 |
| `+23` | contents 行 Word | 实测 0 |
| `+27` | contents 行 10 字节 | 未解 |

加上两个功能性的：

| 项 | 说明 |
|---|---|
| **Forgetting index** | 原版有"遗忘指数"设置，但元素记录里没找到对应字段 |
| **推迟的 Skip 条件** | `Postpone` 对话框里有 `Skip` 选项，判定逻辑存在哪 |

### 方法（**不用反汇编**，用行为实验）

```powershell
# 1. 复制一个集合
Copy-Item C:\supermemo\systems\EXTEST C:\smtmp\PROBE -Recurse

# 2. 用原版打开，做一个操作（改 Forgetting index / 推迟 / 设置某种属性）
C:\supermemo\sm19.exe C:\smtmp\PROBE

# 3. 关闭，逐字节 diff
#    看哪个字段变了 -> 那就是该属性存储的位置
```

**这是最可靠的方法**——比反汇编快得多，而且证据直接。

### 交付

报告 `UNKNOWN_FIELDS_REPORT.md`，每个字段给出：
1. 位置
2. 值域
3. 语义
4. **证据**（哪次实验、哪个 diff）
5. 如果没解出来，说明排除了什么

---

## T1：`uElWind` 元素窗口（384 个空事件）

### 现状

已接：Extract / Cloze / 5 个导航按钮

### 分组与优先级

| 优先级 | 组 | 约数量 | 内容 |
|---|---|---|---|
| **P0** | **组件菜单** | ~80 | 添加/删除/调整组件、显示设置、全屏 HTML |
| **P1** | **模板** | ~30 | 应用模板、保存模板、从文件加载 |
| P2 | 格式化 | ~40 | 字体、颜色、对齐、段落、样式 |
| P3 | 发送/引用 | ~50 | Send HTML、引用、参考、Citation |
| P4 | 学习面板 | ~60 | 评分按钮联动、Next/Prev、Done/Fail |
| P5 | 其他 | ~124 | 朗读、翻译、Wikipedia、YouTube、下载 |

**本轮只做 P0 + P1（约 110 个）**。

### 实现方式：不要把所有代码堆进 uElWind.pas

`uElWind.pas` 已经 123 KB。继续堆会失控。

**建议**：
- 新建 `units/smelwindcomp.pas` — 组件菜单的实现
- 新建 `units/smelwindtmpl.pas` — 模板菜单的实现
- `uElWind.pas` 里只加 `uses` 和转发调用

```pascal
// uElWind.pas
procedure TElWind.MIAddHTMLComponentClick(Sender: TObject);
begin
  ElWindAddHtmlComponent(Self, FCollection, FCurrentSlot);  { 在 smelwindcomp 里 }
  DispatchAction(Sender, 'MIAddHTMLComponentClick');
end;
```

**这样以后 P2~P5 可以继续往新单元里加，不用改 uElWind.pas。**

### 关键数据

组件相关的操作需要：
- `smcompon.pas` — 读组件
- `smcomponwr.pas` — 写组件（`BuildComponent` / `BuildBlockEx` / `AppendBlock`）
- 组件的 `displayAt`：255 = 问题面，223 = 答案面
- 几何常量：`GEO_SINGLE` / `GEO_CLOZE_Q` / `GEO_CLOZE_A`

---

## 并行边界

| Agent | 改哪些文件 | 绝对不动 |
|---|---|---|
| **D1** | 新建 `units/smmedia.pas`、`tools/testmedia.pas` | `units/` 下其他所有文件 |
| **D2** | 新建 `units/smtemplate.pas`、`tools/testtemplate.pas` | 同上 |
| **D3** | 只读 + 报告 | 所有源码 |
| **T1** | `units/uElWind.pas`、新建 `units/smelwindcomp.pas`、`units/smelwindtmpl.pas` | 其他 `units/` |

**D1/D2/T1 都要改 `sm19.lpi`**（登记新单元）→ **冲突风险**。

**解决**：
- 只有 T1 改 `sm19.lpi`（它新建两个单元且必须编译进工程）
- D1/D2 的单元先不登记，用独立的测试程序验证；等合并时统一登记

---

## 验收标准

每个任务：
1. **编译通过**（如果改了工程）
2. **单测 / 自测**
3. **原版验收**（改动后的集合用 `C:\supermemo\sm19.exe` 打开）
4. **截图**（界面任务）
5. **报告**

---

## 时间估算

| 任务 | 难度 | 说明 |
|---|---|---|
| D1 媒体 | 中 | 核心难点是"造样本"（要用原版插一张图） |
| D2 模板 | 中 | 结构应该和 Text 类似 |
| D3 未解字段 | 中 | 行为实验，不反汇编 |
| T1 P0+P1 | 较大 | 110 个事件 + 两个新单元 |

预计 **2 轮**完成。
