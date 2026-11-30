# 阅读位置写入时机实验

日期：2026-11-30
目的：确认 `compon.dat` 参数块里的 `ReadPointStart` 是「滚动时自动前移」还是「手动设置」

## 字段位置（已确认）

```
参数块+23  u8   Scaled             原版恒 1
参数块+24  i32  ReadPointStart     正文纯文本字符偏移
参数块+28  u16  ReadPointLength    选择长度
参数块+30  u8   ReadPointComponent 组件号，0 = 没有阅读点
参数块+35  i32  ReadPointScrollTop HTML 组件的 scrollTop
```

## 实验方法

自动脚本 `work/exp_readpoint_move.py`：

1. 复制 `EXTEST_base` → `EX_READPOS`
2. 记录初始 read point（全 0）
3. 启动 `sm19.exe EX_READPOS`
4. 用 `EnumWindows` 列出所有窗口，定位 `TMsgDialog`（Question 升级弹窗）发 Enter 关掉
5. **分别对 `TApplication`（外层）和 `TElWind`（元素正文窗口）** 发送 `PageDown × 8` + `Down × 5` + `Tab`
6. 发 `WM_CLOSE` 关闭
7. 重新读 `compon.dat` 对比

## 结果

两次实验（目标窗口分别为 `TApplication` 和 `TElWind`）结果完全相同：

```
[初始]   slot2  Start=0  Len=0  Comp=0  Scroll=0  Scaled=1
[关闭后] slot2  Start=0  Len=0  Comp=0  Scroll=0  Scaled=1
```

**滚动与方向键都不触发写入。**

## 结论

`ReadPointStart` 不是滚动时自动前移的，而是**用户主动设置**的。Agent D 从 `sm19.exe` 的 DFM 资源里查到快捷键：

| 快捷键 | 动作 |
|---|---|
| `Ctrl+F7` | 设置阅读点（需要先在正文里选中文本） |
| `Alt+F7` | 跳转到阅读点 |
| `Ctrl+Shift+F7` | 清除阅读点 |

## 对实现的意义

字段语义已经确定（Agent D 用「改文件 + 打开看光标」验证过），写入时机不影响我们使用：

- 我们的工具可以**主动写** `ReadPointStart` 等字段
- 原版打开集合时**读**它并恢复光标位置
- 不需要模拟「用户怎么滚动」

所以阅读位置的读写能力已经完备，不需要再追查自动前移规则。

## 顺带确认的窗口结构

原版启动后的窗口树（对 GUI 自动化有用）：

```
TApplication          "EX_READPOS (SuperMemo 19: c:\supermemo\systems\)"   外层
├── TElWind           "AAA first paragraph BBB second paragraph CCC third"  元素正文
├── TContents         "EXTEST"                                              Contents 面板
├── TStatBar          ""                                                    底部状态栏
└── Internet Explorer_Hidden                                               内嵌浏览器（隐藏）

启动期弹窗：
  TMsgDialog   "Question"（旧统计升级，Enter = Yes）
  TProgressBox "Collecting retention data"（retention 错误，Esc 无效）
```

**注意**：`TElWind` 才是接收内容区键盘/滚轮事件的目标窗口，发给 `TApplication` 不生效。
