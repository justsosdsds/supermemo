# 「上次阅读到哪里」= ReadPoint，存在 `info/compon.dat` 的组件组参数块里

更新：2026-11-30。只读分析 + 一次性副本实验（`_tmp\rp2\*`）。没有改动
`C:\supermemo\systems\` 下任何集合，没有改 `tools/`，没有 git commit。

## 结论（有证据）

阅读位置不是"当前元素指针"，而是**每个元素（更准确说每个组件组）自己的
read-point**：起始字符偏移 + 长度 + 组件号 + 滚动偏移，四元组一起存在
`info/compon.dat` 里该元素组件组的参数块中。

绝对偏移（`componPos` = `ElementInfo.dat` 记录 +6 的 int32 = 组件组起始处）：

| 字段 | 在参数块内 | 在组件组内 | 绝对地址 | 类型 |
|---|---|---|---|---|
| `Scaled` | +23 | +34 | `componPos + 34` | u8（本机恒 1） |
| **`ReadPointStart`** | **+24** | **+35** | **`componPos + 35`** | **i32，纯文本字符偏移** |
| **`ReadPointLength`** | **+28** | **+39** | **`componPos + 39`** | **u16，选择长度** |
| **`ReadPointComponent`** | **+30** | **+41** | **`componPos + 41`** | **u8，组件号；0 = 没有阅读点** |
| `unknown` | +31 | +42 | `componPos + 42` | 4 字节，恒 0 |
| **`ReadPointScrollTop`** | **+35** | **+46** | **`componPos + 46`** | **i32，HTML 组件的 scrollTop** |
| `unknown` | +39 | +50 | `componPos + 50` | 4 字节（组记录到 +54 结束） |

组件组结构（已解出部分）：

```
+0   u16  0xD431
+2   u16  length = 50 + 31*n
+4   i32  (未知，通常 0)
+8   u8   n = 组件数
+9   u16  skip = 43
+11  43B  参数块  <-- read-point 在这里 (+23..+38)
+54  n × 31B 组件记录
```

## 字段名的来源（静态证据）

`C:\supermemo\sm19.exe`（32 位 Delphi，字符串常量在 .text，UTF-16LE）。
偏移 `0x5de6fc..0x5de8b0` 是一整串"元素参数转文本"的键：

```
ElementColor=  AutoPlay=  BackgroundImage=  BackgroundFile=
BackgroundStyle=  Scaled=  ReadPointComponent=  ReadPointStart=
ReadPointLength=  ReadPointScrollTop=  "Error converting element parameters to text"
```

序列化函数在 `0x9df1a0`–`0x9df299`（VA），从栈上一份紧凑记录里取值：

```
[ebp-0x18] byte   -> Scaled=
[ebp-0x17] int32  -> ReadPointStart=
[ebp-0x13] word   -> ReadPointLength=
[ebp-0x11] byte   -> ReadPointComponent=
[ebp-0x0c] int32  -> ReadPointScrollTop=
```

即结构体相对布局：`Scaled +0, ReadPointStart +1, ReadPointLength +5,
ReadPointComponent +7, ScrollTop +12`，与上表在参数块中的相对位置一致
（参数块基址 = 组 +11 + 23 = 组 +34，即 `Scaled` 处）。

快捷键来自 DFM（`work/dfm_json/023_0.json`，TElWind）：
`Set read-point = Ctrl+F7`、`Go to read-point = Alt+F7`、
`Clear read-point = Ctrl+Shift+F7`。

## 行为验证（副本实验，PrintWindow 截图，独立于窗口遮挡）

每次都是：复制 `EXTEST_base` → 打补丁 → 启动 `sm19.exe <副本>` → 回车关掉
"old statistics" 模态框 → 截元素窗口 → 关闭。

| 实验 | 补丁（组 0x9bd） | 观察结果 |
|---|---|---|
| V0 对照 | 不动 | 无光标、无焦点框 |
| V2 | Start=0 Len=1 Comp=1 | 光标在正文最开头（"AAA" 之前） |
| V1 | Start=40 Len=1 Comp=1 | 光标正好在 "BBB second paragraph" 行末（innerText 偏移 40） |
| V3 | Start=60 Len=1 Comp=1 | 光标在 "CCC third paragraph" 行末 |
| V4 | Start=21 Len=19 Comp=1 | "BBB second paragraph" 整句被选中（蓝底） |
| V5 | Start=40 Len=1 **Comp=0** | 与对照完全一样 → Comp=0 表示"没有阅读点" |
| L1 | 长文 60 行，Start=1230 Len=1 ScrollTop=0 | 视图停在顶部（Line 00） |
| L2 | 长文，Start=1230 Len=1 **ScrollTop=600** | 视图滚到 Line 16，光标落在 Line 31 → **ScrollTop 生效** |

L2 同时证明"打开文章就回到上次读到的地方"就是这两个字段配合的结果：
`ReadPointScrollTop` 决定滚动，`ReadPointStart` 决定光标/选择。

## 原版写入的被动证据（EXTEST vs EXTEST_base）

同一个组件组 `@0x9bd`（元素 2，标题 "AAA first paragraph …"）：

```
EXTEST_base : 05 00 00 ff 01 00*18 01 | 00 00 00 00 | 00 00 | 00 | ...
              Scaled=1 Start=0  Len=0 Comp=0
EXTEST      : 05 00 00 ff 01 00*18 01 | 28 00 00 00 | 01 00 | 01 | ...
              Scaled=1 Start=40 Len=1 Comp=1
```

其他非零组：

* `@0x8d5` Start=114 Len=1 Comp=1 —— 在 **base 和 EXTEST 里都存在**，
  是从官方模板继承下来的旧值，不是本次操作写出来的。
* `@0xbda`（元素 7，仅 EXTEST 有此组）Start=70 Len=1 Comp=1 —— 原版建的
  元素，创建时就带 read-point。
* 其余 15 个组在两个集合里都是 `Start=0 Len=0 Comp=0`。

所以：**原版在读过 / 做过 Extract、Cloze 之后会把 read-point 写进
`compon.dat`**，干净集合里是 0。

## 排除掉的位置

* `info/sm8opt.dat`（18876 B）：`EXTEST_base`、`EXTEST`、`ABC of SuperMemo 19`、
  `EX_VERIFY` 四个集合 **SHA 完全相同**（bf98a11d…）。它是选项/默认值块，
  不含任何位置状态；每次关闭会重写但内容不变。
* `collection.ini`：`Default Element=0`、`Current Concept=1`、`Current Tasklist=1`
  在两个集合里完全一样。`Default Element` 指默认模板元素（0=无），
  `Current Concept/Tasklist` 是注册表记录号，都不是"当前元素"。
  干净打开→关闭只会改 `[Stats] Time=`。
* `info/ElementInfo.dat`：打开/关闭不改；`+6 componPos` 只是指向组件组，
  阅读点在它指向的那块里。
* `info/history.sub`、`priority.sub`、`repetitions.dat`、`Ret.dat`、
  `subsets/learn.sub`：分别是重复历史/优先级/重复次数索引和学习队列
  （`collection.ini` 的 `Subset file`、`Branch root`），不是位置。
* `<集合>.Kno`（950 B，在集合目录**同级**）：每次打开都会生成/改写，
  我 8 次运行的 Kno 只有两种形态（差异只在 0xDE–0xF9 那段位图数据），
  与显示的元素位置无关。
* `temp\Element#N-Component#M.htm`：关闭时留下的、**当前显示的那个**
  组件正文快照（N = 元素槽位）。这是"上次显示的是哪个元素"的痕迹，
  但不是持久化的位置字段，下次打开会被覆盖。

## 打开/关闭一次会写什么（干净副本，无操作）

```
collection.ini                    [Stats] Time= 变化
info\Ret.dat                      12B -> 0B
stats\time.tim                    12B -> 24B
recover\RepetitionHistory.dat     0 -> 156B
reports\*.txt                     统计报告重算
temp\Element#2-Component#1.htm    新建
stats\memorized.dat / topicreps.dat  删除（"old statistics" 被清理）
```
`info\compon.dat` 不变，`elements\*.HTM` 不变 —— 什么都没读时不会写阅读点。

## 顺带解出的其它结构

* `stats\*.dat`：按天的 i32 数组，**4 字节/天**，长度 = 已跟踪天数 ×4
  （base 1 天 4 B，EXTEST 9 天 36 B，ABC 18 天 72 B）。数值多为放大整数：
  `R`/`Recall`/`retention` 90000 = 0.9（×100000），`burden` 6333、`itemburden`
  1667（×1000）。`itemoutstanding.dat`/`outstanding.dat` 是 2×i32。
* `stats\time.tim` / `time.~ti`：12 字节/条（3×i32），每次学习会话一条。
* `compon.dat` 组件组带 43 字节参数块，`skip` 字段恒 43；参数块前面
  22 字节是颜色/背景/自动播放一类（对应同一序列化器里
  `ElementColor=`、`AutoPlay=`、`BackgroundImage=`、`BackgroundFile=`、
  `BackgroundStyle=`），本次没有逐字节解。
* 组内组件记录 31 B：`+0` u16 类型头（0x1C0D = HTML），`+3` left、`+5` top、
  `+7` width、`+9` height、`+11` displayAt、`+17` isFullHtml、`+20` registryId。

## 尚未确定

* read-point 的**自动推进**规则（滚动到哪、何时把 Start 前移）没做单次可复现
  实验：原版的 Set read-point 需要 Ctrl+F7 在选中文本上触发，而本机同时有
  3 个 sm19 实例抢前台，按键被截断，所以只验证了"写入后能正确恢复"。
* `ReadPointStart` 的偏移基准是组件渲染后的 innerText（CRLF 参与计数），
  差 1 个字符的精度还没做严格标定。
* `compon.dat` 里同组 2 组件时 Comp=2 指向第二个组件的组合没有单独测。
