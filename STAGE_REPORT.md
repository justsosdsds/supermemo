# 阶段总结：数据格式逆向完成，进入复刻实现阶段

日期：2026-11-30
范围：从「逐字节试错」到「完整掌握 SuperMemo 19 数据格式」

---

## 一句话

**SuperMemo 19 的数据格式已经全部解开，Python 侧具备了完整的读写能力，原版能正确读出我们生成的数据。接下来的工作是把这些能力移植到 Windows 复刻版和 Android 版。**

---

## 一、本阶段的核心成果

### 1.1 从「猜」到「解」的方法转变

本阶段之前，理解格式靠「改一个字节、看看原版什么反应」——效率低且容易得出错误结论。

转折点是发现 **SuperMemoAssistant**（MIT 许可的开源项目，196 个 C# 文件）里有完整的集合格式定义：

```
InfElementsElem17.cs     元素记录 118 字节的全部字段偏移
InfComponentsElem17.cs   8 种组件的精确结构体布局
ComponentRegistry.cs     组件组解析与类型常量表
RegMemElem17.cs          文本注册表成员记录
```

用它的定义做交叉验证后，**一次性纠正了 6 个读错的字段**。

### 1.2 纠正的错误理解

| 旧理解（错） | 实际 |
|---|---|
| `+0` 是 flags（0x04=根, 0x01=子） | **`+0` 是 elementType**（0=Topic, 1=Item, 4=Concept） |
| `+2` 是 u16 元素 id | **`+2` 是 int32 titleTextId** |
| `+10` 是组件块大小 | **`+10` 是 unknownId** |
| `+40` 是 ordinal | **ordinal 在 `+103`，且是 6 字节实数** |
| 组件固定 31 字节 | **尺寸由类型头决定**：`(header>>8)+3` |
| `Text.mem` 的 `+18` 是文本 id | **是 lstRelated（引用链起始节点）** |
| 空槽是 `kind=3 / id=65535` | **是 `titleTextId == -1`** |

**这些错误在小数值时恰好产生正确结果**，所以之前"看起来能跑"。一旦 id 超过 65535、或遇到非 HTML 组件，就会出错。

### 1.3 全部解出的数据结构

#### `info/ElementInfo.dat` — 元素记录 118 字节

| 偏移 | 字段 | 状态 |
|---|---|---|
| +0 | elementType（0=Topic 1=Item 4=Concept） | ✅ |
| +1 | unknownbyte1 | ⚠️ 语义未定（子元素恒 1） |
| +2 | titleTextId (int32) | ✅ |
| +6 | componPos (int32) | ✅ |
| +10 | unknownId（Topic 0x10059 / Item 0x10070） | ⚠️ 只复制 |
| +14/+18/+22 | unknown3/4/5 | ⚠️ 只复制 |
| **+28** | **AF[6] — A-Factor** | ✅ **已解（Real48 指数在前）** |
| +34 | 同 AF 编码，值∈{0,1,2,3,4,6} | ⚠️ 语义未定 |
| +61 | templateId | ✅ |
| +65 | conceptId | ✅ |
| **+103** | **ordinal（6 字节实数）** | ✅ **已解** |

**A-Factor 编码**（原版 UI 双向验证）
```
+28   E              指数字节，bias 129
+29   f0..f4         39 位尾数，小端，bit39 = 符号
value = (-1)^sign * (1 + f/2^39) * 2^(E-129)

81 9a 99 99 99 19 = 1.2    Topic/Concept 默认
82 14 ae 47 e1 7a = 3.92   新建 Item 默认
```

关键：SMA 说 Real48 没错，但 SM19 把 6 字节**整体右旋 1 字节**（指数在前），经典 Real48 是尾数在前。

**Ordinal 编码**（原版 GUI 写入 12 组逐字节验证）
```
+103        exponent   偏置 129
+104..+108  mantissa   40 位无符号，小端
value = (1 + M / 2**39) * 2**(exponent - 129)
```

关键：SMA 把 `+103..+107` 叫 `ordinal[5]`、`+108` 叫 `unknownbyte21`，**切错了**——丢掉的 `+108` 是尾数最高 8 位，所以 `4.0` 和 `4.5` 在 5 字节口径下同值。

#### `info/contents.dat` — 父子树 37 字节/行

| 偏移 | 字段 |
|---|---|
| +1 | parent |
| +5 | firstChild |
| +9 | lastChild |
| +13 | prevSibling |
| +17 | nextSibling |
| **+21** | **DescendantCount（子孙总数，不是直接子数）** |

**来源导航不需要额外字段**——这套父子指针已经够了。

#### `info/compon.dat` — 界面组件

```
组件组：
  +0   u16  0xD431
  +2   u16  length = 11 + skip + Σsize - 4
  +4   i32  dummy（低字节是槽位号，0 表示模板库组）
  +8   u8   组件数
  +9   u16  skip = 43
  +11  43B  参数块（含阅读位置）
  +54  n 个组件
```

**组件尺寸不是固定 31 字节**：

```
size = (type_header >> 8) + 3

HTML   0x1C0D → 31      Text   0x2200 → 37      Image  0x1902 → 28
Sound  0x3003 → 51      Video  0x1F04 → 34      Shape  0x1B0x → 30
Rtf    0x1D0C → 32      Spell  0x2201 → 37
```

实测验证：`ABC` 的 `compon.dat` 2578 字节 = 21 组首尾相接，**精确铺满零间隙**。

**阅读位置**（在参数块内）：

| 字段 | 参数块内 | 绝对地址 | 含义 |
|---|---|---|---|
| Scaled | +23 | componPos+34 | 恒 1 |
| **ReadPointStart** | **+24** | **componPos+35** | 正文纯文本字符偏移 |
| **ReadPointLength** | **+28** | **componPos+39** | 选择长度 |
| **ReadPointComponent** | **+30** | **componPos+41** | 组件号，0 = 没有阅读点 |
| **ReadPointScrollTop** | **+35** | **componPos+46** | HTML scrollTop |

写入时机：**不是滚动时自动前移**，而是 `Ctrl+F7` 手动设置（`Alt+F7` 跳转、`Ctrl+Shift+F7` 清除）。

#### `registry/Text.*` — 文本注册表

**`Text.mem` 30 字节/条**：

| 偏移 | 字段 |
|---|---|
| +0 | useCount（引用次数） |
| +4 | linkType |
| **+10** | **rtxOffset（int32，一基）** |
| **+14** | **rtxLength（int32）** |
| **+18** | **lstRelated（引用链起始节点）** |

文本 ID = mem 的一基行号。

**`Text.lst`** — 8 字节/节点：`(引用元素槽位, 下一节点)`，链长 == useCount。同一元素可在链中重复。

**`Text.ptr`** — 排序规则（本轮解出）：

```python
def ptr_sort_key(text):
    return text.replace(b'[...]', b'\xff').replace(b'[.]', b'\xff')
# 然后按字节序
```

**把挖空标记替换成 0xFF 单字节**，让挖空文本排在原文之后。16 个成员逐字节复现。

---

## 二、原版验收结果

### 2.1 首次成功

从 `EXTEST_base` 生成 Extract + Cloze，原版打开后：

```
标题: AAA first paragraph BBB second paragraph CCC third paragraph
正文: AAA first paragraph
      BBB [█] paragraph        ← Cloze 标记渲染成黄色高亮块
      CCC third paragraph
状态栏: Priority=100%  0 reps
```

| 验收项 | 结果 |
|---|---|
| 集合能打开 | ✅ |
| 正文正确渲染 | ✅ |
| Cloze 标记显示为高亮块 | ✅ |
| 元素识别为 Item（`Int=1`） | ✅ |
| A-Factor 正确（Topic 1.2 / Item 3.92） | ✅ |
| Ordinal 递增正确（0,1,2,3） | ✅ |
| 调度参数初始化（`Next=[Dec 01, 2026]`） | ✅ |

### 2.2 持久性往返

```
生成 → 打开 → 编辑 → 关闭 → 重开

ElementInfo.dat   472 B  逐字节不变
contents.dat      148 B  逐字节不变
树结构 / 正文 / Cloze 标记  全部保留
```

### 2.3 修掉的问题

| 问题 | 根因 | 修法 |
|---|---|---|
| `Collecting retention data` 报 8 条错误 | 基线的复习历史（日期 Nov 21）与新元素冲突，日期早于统计起点（Nov 30） | 清空 `RepetitionHistory.dat` + 补齐 `priority.sub` |
| `.sm-write.lock` 残留，原版误判集合被占用 | 锁用完只解锁不删除 | `try/finally` 保证六条路径都清理 |
| 组件组整组被丢弃（42 个只认出 12 个） | 用 `length != 50+n*31` 校验 | 按类型头算真实尺寸 |

---

## 三、三条产品线的状态

### 3.1 逆向数据格式 —— ✅ 基本完成

```
能读：全部文件
能写：元素 / 组件 / contents / 文本池 / 阅读位置 / 配套文件
能验证：38 个单元测试 + 原版打开验证
```

**工具清单**（`tools/`）：

| 文件 | 用途 |
|---|---|
| `smwrite.py` | 集合写入层（元素/组件/contents/原子写入） |
| `sm_textreg.py` | 文本注册表（rtx/mem/lst/ptr，含 ptr 排序） |
| `sm_afactor.py` | A-Factor 编解码 |
| `sm_ordinal.py` | Ordinal 编解码 |
| `sm_readpoint.py` | 阅读位置读写 |
| `sm_component.py` | 组件解析（可变尺寸） |
| `sm_companions.py` | 配套文件规范化 |
| `sm_transaction.py` | 原子提交 + 锁 |
| `sm_extract.py` | Extract 业务 |
| `sm_cloze.py` | Cloze 业务 |
| `sm_nav.py` | 来源导航 |

### 3.2 Windows 复刻版（`sm19src`）—— 🔄 骨架好，没肉

```
89 个界面窗口（从原版 exe 恢复）
       ↓
能编译（22237 行，17.7 秒）、能启动、窗口能显示
       ↓
但点任何按钮都没反应     ← 现在卡在这
```

**本轮改动**：修正了 `TSMElement` 的数据模型（原来字段偏移是错的）。

**还差**：把 Python 验证好的能力用 Pascal 重写，接到按钮上。

### 3.3 Android 版（`mobile`）—— 🔄 半成品

| 功能 | 状态 |
|---|---|
| 导入 TXT / HTML（含格式保留） | ✅ |
| Contents 树视图 | ✅ |
| 阅读 + 位置保存 | ✅ |
| Extract（中文选区 → 子 Topic） | ✅ 真机验证 |
| Insert / View / 重命名 / 删除 / 移动 / 导出 | ✅ |
| 长按上下文菜单 | ✅ |
| **Cloze 挖空制卡** | ❌ |
| **复习（FSRS）** | ❌ |

---

## 四、还差什么

| 缺口 | 影响 | 工作量 |
|---|---|---|
| **Windows 版接功能** | 复刻版点按钮没反应 | 大 |
| **Android 挖空制卡** | 手机版不能做卡片 | 中 |
| **Android 复习算法** | 手机版不能复习 | 大 |
| `+34` 字段语义 | 只能照抄模板 | 小（不阻塞） |
| `unknownId` / `+14` / `+18` | 只能照抄模板 | 小（不阻塞） |
| 多场景回归（T1–T4） | 需要原版操作 | 依赖人工 |

---

## 五、下一步建议

### 优先做 Windows 版的最小可用功能

选最简单的目标：**重建版能打开集合、点开文章、看到正文**。

现在重建版能启动、窗口能出来，但内容是空的。做到"能看"是从 0 到 1。

顺序：
```
1. smtextreg.pas    文本注册表（rtx/mem/lst/ptr + ptr 排序）
2. smcompon.pas     组件块（可变尺寸 + 阅读位置）
3. smelement.pas    元素写入（AF + ordinal 已可正确编码）
4. 显示正文          接到 uElWind
5. smextract.pas    Extract
6. smcloze.pas      Cloze
7. 接界面
```

### 或先做 Android 的挖空

Android 版现在能用（导入/阅读/提取），只缺 Cloze。补上就能形成"阅读 → 提取 → 挖空"的闭环，只剩复习。

---

## 附：本阶段提交

```
7aedfcf  ordinal 编码解出：6 字节实数
b49a6ae  AF[6] 编码解出：Real48 指数在前
374c278  组件尺寸不是固定 31 字节
f8abfb0  复刻路径 G：修正 Pascal 侧元素数据模型
283bd8e  修复 retention 错误：清空历史 + 补齐优先级队列
4bb001d  阅读位置写入时机：确认是手动 Ctrl+F7
01fce04  清理临时脚本，修正 .gitignore
d7a2107  新增持久性验证 + 阅读位置逆向文档
1f5d730  阅读位置：定位到 compon.dat 参数块
6192ad9  修复测试：fixture 补齐 Text.lst
34b8191  修复：写入锁不再残留
9e9540e  测试：连续插入多条文本
19a3fad  Text.ptr 排序规则解出并逐字节验证
```
