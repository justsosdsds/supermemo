# Learn（复习）界面 —— uLearnForm 交付报告

新增文件（只新增，units/ 下没有改任何其它文件）：

| 文件 | 作用 |
|---|---|
| `units/uLearnForm.pas` | Learn 表单 + 全部纯逻辑（挑选、评分映射、落盘） |
| `units/uLearnForm.lfm` | 只有表单对象本身；所有控件运行时创建（同 uElWind 的做法） |
| `tools/testlearn.pas` + `build_testlearn.cmd` + `testlearn_out.txt` | 纯逻辑单元测试（不建窗口） |
| `tools/learnui.lpr` + `build_learnui.cmd` | 把表单当独立窗口跑起来（界面测试/截图/自动复习） |
| `tools/clozeprep.pas` | 造卡（ClozeElement）+ 查字段（ReadSchedInfo） |
| `tools/learn_shots.py` + `shot_win.ps1` | 界面截图（按钮用 BM_CLICK 真点，截图用 PrintWindow） |
| `tools/learn_verify_original.py` | 用原版 `C:\supermemo\sm19.exe` 打开副本验收 |
| `tools/learn_hook_test.py` | 验证 `sm19.exe --learn=` 启动钩子 |

改动（不属于 `units/`，验证要求允许）：`sm19.lpr` 加 `uLearnForm` 与 `--learn=` 钩子，
`sm19.lpi` 的 Units 表加 `units/uLearnForm.pas`（Count 97→98）。

## 1. 接口与界面布局

```pascal
TLearnForm = class(TForm)
  procedure StartLearning(ACollection: TSMCollection; const AName: string = '');
  procedure OpenCollection(const ARoot: string);   // 启动钩子/测试用
  procedure ShowQuestion;        // 收起答案面
  procedure ShowAnswer;          // 展开答案面（Enter / 空格 / 按钮）
  procedure Grade(AGrade: TFSRSGrade);   // 任务书签名
  procedure GradeSM(ASMGrade: Integer);  // 按钮走这个（5 档）
  procedure NextCard;  procedure Finish;  procedure SaveLog(const AFileName: string);
  property CandidateCount / CurrentIndex / AnswerShown / ReviewedCount /
           AnswersShown / LapseCount / IncludeNewItems / WriteHistory /
           WriteDaySub / Finished / SessionLog / QuestionText / AnswerText
  function SessionSummary: string;
end;
```

纯逻辑（不建窗口，可直接单测）：
`SMGradeToFSRS` / `FSRSGradeToSM` / `SMGradeName` / `FaceOfDisplayAt` /
`TextRecordOf` / `ReadFaces` / `ComponentDump` / `LearnTextToHtml` /
`BuildLastRepMap` / `LastRepOf` / `SelectDueElements` / `ApplySMGrade(At)` /
`CommitReview` / `AppendHistoryRecord` / `AppendDayHistoryEntry` / `ShortEnDate`。

布局（`.lfm` 只有表单，控件全部 `BuildUi` 里建，`Layout` 里按绝对坐标算，
不依赖 alTop 的叠放顺序）：

```
┌──────────────────────────────────────────────────────────────┐
│ [Bright (5)][Good (4)][Pass (3)][Fail (2)][Bad (1)]   [Cancel]│ TopBar 46px
├──────────────────────────────────────────────────────────────┤
│ Question  (displayAt = 255)  slot N  #i/total                 │ 22px
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ TIpHtmlPanel（问题面，displayAt=255 的 HTML 组件）        │ │ 上 50%
│ └──────────────────────────────────────────────────────────┘ │
├──────────────────────────────────────────────────────────────┤
│ [Show Answer (Enter)]        ← 答案展开后换成快捷键提示条      │ 36px
├──────────────────────────────────────────────────────────────┤
│ Answer  (displayAt = 223)                                     │ 22px
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ TIpHtmlPanel（答案面，displayAt=223；未展开时 Visible=False）│ │ 下 50%
│ └──────────────────────────────────────────────────────────┘ │
├──────────────────────────────────────────────────────────────┤
│ 第 1/3 张  Int=3  AF=3.92  Last=Nov 22  Next=Nov 25  3 reps    │ StatusBar
└──────────────────────────────────────────────────────────────┘
```

键盘：`Enter/空格` 先揭答案、再评 Good；`5..1` 直接评分（Bright..Bad）；`Esc` 取消。
答案未展开时只显示问题面（问题区一直铺到分隔条），展开后上下各一半。

`TIpHtmlPanel` 用法和 uElWind 一致（`Create(Self)` + `Parent` + `Align=alClient`），
正文里 `<SPAN class=cloze>` / `<SPAN class=clozed>` 会被内联 CSS 染成红/绿加粗；
`\r\n` 一律变 `<br>`（否则 cloze 多行正文会塌成一行）。

## 2. 挑选规则

* `elementType = 1`（Item）、`TitleId <> -1`（非空槽）、`reps > 0`、`Next <= 今天`。
* `Next = LastRep + Interval`；`LastRep` 从 `info/RepetitionHistory.dat` 的 `+10` 取最大值
  （`+0` 元素 id = 1-based 槽位）。没有历史时用元素 `+20` 建立时刻近似，两者都没有就当"现在到期"。
  记录里没有日期字段（smsched 的结论），所以界面层必须自己算。
* `IncludeNewItems=True` 时把 `reps=0` 的新 Item 也排进队列（原版把新卡排最前；
  任务书那条简单规则会漏掉新卡，所以做成开关，默认 False）。
* 排序：`smnav.FlattenTree(contents)` 的深度优先序 → 同序内 `Reps` 降序 → `Slot` 升序。
  `info/priority.sub` 的语义本仓库还没解出来（EXTEST 里 44 字节对 13 个元素，数目对不上），
  所以不用它排序，只把文件大小写进会话日志备查。

## 3. 评分映射

| SM | FSRS | 理由 |
|---|---|---|
| Bright(5) | `gEasy` | 语义都是"毫不费力" |
| Good(4) | `gGood` | "轻松但花了点劲" |
| Pass(3) | `gHard` | FSRS 的 Hard 就是"记得但吃力" |
| Fail(2) | `gAgain` | 没想起来，必须重来 |
| Bad(1) | `gAgain` | 同样遗忘；FSRS 没有第五档 |

`Bad` 与 `Fail` 在调度上完全等价（实测两条结果记录逐字节相同）。不丢信息的办法：
调度用 4 档，**历史用 5 档** —— `WriteHistory=True` 时写进 `RepetitionHistory +27`
的是原始 SM 评分 5..1；界面另外单独统计 `Bad` 次数（`LapseCount`）。
要真正区分 Bad/Fail 只能加惩罚项，而 118 字节记录里没有空位。

## 4. 单元测试（tools/testlearn，`RESULT: OK`，0 FAIL）

`today = 2026-12-01`，副本 `%TEMP%\smfsrs_testlearn\EXTEST_copy`：

* 挑选：3 张（slot 4/8/11，reps 3/1/3，Last=Nov 22，Next=Nov 25/23/25）；全部是 Item；
  严格模式只留 `reps>0`；IncludeNew 是超集；每张都到期；按 Contents 序排列；同样输入两次结果一致。
* 未到期必须掉队：把 slot 8 的 `interval` 改成 30、历史最后一次写成今天 → 今天不出现，+40 天出现。
* 映射：五档 + 反查 + 名称全部符合上表。
* ApplyReview（同一张卡、同一天）：Bright 3→15 天 / Good 3→10 / Pass 3→7 / Fail 3→1 / Bad 3→1；
  `reps` 一律 +1；`AF ∈ [1.2,6.0]`；**除 +16/+17、+28..+33、+34..+39 这 10 个字节外整条记录逐字节不变**。
* 落盘：`CommitReview` 后盘上重读一致；72 个文件对比只有 `info/ElementInfo.dat` 变；
  没有残留 `.smextract.tmp/.bak`。
* 历史：`RepetitionHistory.dat` 15→16 条，最后一条 id/rep/grade/when 全对；
  当天 `.sub` 追加 4 字节 id（跨月目录会自动建 `history\2026\12 (Dec)`）。
* 整轮模拟：复习完整队列后同一天再挑 = 0 张，+60 天 = 3 张。

## 5. 界面截图（shots/）

| 文件 | 内容 |
|---|---|
| `learn_01_question.png` | 问题面（cloze `[...]` 红字），只有 Show Answer |
| `learn_02_answer.png` | 答案面（`second` 绿字），分隔条换成快捷键提示 |
| `learn_03_next_card.png` | 评分 Good 后下一张（状态栏 第 2/3 张 Int=1 Next=Nov 23 1 reps） |
| `learn_04_finished.png` | 收尾统计：复习卡片 3/3、用时 13 s、看答案 3、Bad 0 |
| `learn_05_original_element.png` | 原版打开副本后的元素窗口 |
| `learn_06/07/08/09_*.png` | 原版状态栏放大对照（见第 6 节） |
| `learn_10_sm19_hook.png` | `sm19.exe --learn=` 里跑完的收尾页 |

截图手段：按钮用 `BM_CLICK` 打真正的 Win32 按钮句柄，窗口图用 `PrintWindow`
（`tools/shot_win.ps1`）—— 普通截屏会被另一个 sm19 实例的对话框盖住。

## 6. 端到端

副本 `%TEMP%\smfsrs_learn_e2e\EXTEST_base_copy`：`ClozeElement(slot 2, 'second' @[25,31))`
造出 Item slot 3，然后**用 Learn 表单复习它**（`learnui.exe --new=0 --autograde=1`，
走的是真表单的 `ShowAnswer` + `GradeSM(4)`）：

```
before: reps=1  interval=1     AF=3.92    D=6.1000   last rep = none
after : reps=2  interval=4     AF=3.9142  D=6.0891
ElementInfo.dat 重读一致；history 目录未变（默认不写历史）
```

同样的流程从 `sm19.exe --learn=<副本>` 启动钩子跑一遍（`learn_hook_test.py`）：
窗口 `Learn - hook_copy - card 1/1` → 点 Show Answer + Good → 标题变
`finished (1 reviewed)`，字段 1/1/3.92 → 2/4/3.9142；关掉 Learn 窗口后
元素窗口仍在（`Element Window` / `SuperMemo`），应用没退出。

原版验收（`learn_verify_original.py`，`C:\supermemo\sm19.exe`，Default Element=3）：

* 元素窗口正常显示 cloze 卡：问题面 `BBB [...] paragraph`（红字加黄底），
  答案面 `BBB **second** paragraph`（绿字加粗）—— 与我们的渲染一致。
* **没有**数据损坏对话框；`info/ElementInfo.dat`、`info/RepetitionHistory.dat`
  的 SHA-256 与原版打开前**完全相同**（原版不修我们写的东西）。
* 原版会弹一个 "This collection contains old statistics…"（问要不要删旧统计），
  这是 base 集合本来就带的旧 stats，与本次写入无关。
* 原版状态栏的 Int / Next **不是** `+34` 的回读：把 slot 2 的 `+34` 改成 17、
  把 cloze 卡的 `+34` 改成 40，状态栏仍然显示 `1 day / Dec 02`、`2 days / Dec 03`
  （`learn_08/09_*_statusbar.png`）—— 原版显示的是它自己模型算出来的值。
  所以"原版状态栏数字对上"不能当验收标准，能验收的是：能打开、能渲染、不修盘。
* `reports\Collecting retention data.txt` 里有 "Element mismatch in repetition
  history" 等条目，**对照实验证明这些不是 Learn 写的**：只做 Cloze、不复习的副本
  同样报这些错（3884 vs 3890 字节，条目相同）。原版自己标注
  "Retention data errors can be ignored"。

## 7. 遇到的问题

1. **LCL 的 `TControl.SetName` 会顺手把 `Caption` 也设成控件名**，第一版截图里
   面板上冒出 `TopBar` / `Divider` / `QuestionHeader` 等字样。`BuildUi` 里显式
   `Caption := ''` 解决。
2. **`.lfm` 只在 `TCustomForm.Create` 里被流式加载，`CreateNew` 不加载**
   （LCL `customform.inc`：`Create` → `CreateNew` + `ProcessResource`）。
   所以 `BuildUi` 必须幂等，`CreateNew` 覆盖和 `OnCreate` 两条路都会调它。
3. **窗口类名不是 `TLearnForm`**：LCL/win32 下所有表单的窗口类都是 `Window`，
   按类名找窗口找不到。改成按标题前缀 `Learn - ` 匹配。
4. **截屏会被别的窗口污染**：另一个 sm19 实例的模态框盖在元素窗口上，整屏截取
   再裁剪会把别人的对话框拍进来。改用 `PrintWindow(PW_RENDERFULLCONTENT)`。
5. **`learnui` 关窗后进程不退出**（卡在 LCL 收尾），第一次还因为
   `Application.Run` 返回后再 `SaveLog` 访问已销毁的表单而退出码 1、日志全丢。
   改成在 `OnClose` 里先落盘再 `Halt(0)`。
6. **历史默认不写**（重要决定）：给 `ElementInfo.dat` + 当天 `.sub` + 
   `RepetitionHistory.dat` 都写上以后，原版会多报
   `Negative priority in repetition history`（`BuildHistoryRecord` 故意保留的
   `+18..+24` 未解字节被当成负 priority），而且原版会用"今天复习过"重算显示间隔。
   只写 `ElementInfo.dat` 时原版照 smsched 的结论办事（自己算 Next），报告里也
   不多出这一类错。因此 `WriteHistory/WriteDaySub` 默认 **False**，需要时打开。
7. **并行施工**：00:17 那次 `lazbuild sm19.lpi` 撞上另一个 agent 正在改
   `units/uElWind.pas`（`Fields cannot appear after a method…`），当时的构建是失败的；
   他们改完后 00:32 全量构建通过（`lazbuild` 退出码 0，`sm19.exe` 已更新）。
   最后一次成功构建晚于 `uLearnForm.pas` 的最后一次修改。

## 复现命令

```
cd F:\Projects\逆向\sm19src
C:\lazarus\lazbuild.exe sm19.lpi                     # 全量编译（含 uLearnForm）
cd tools
build_testlearn.cmd && learnobj\testlearn.exe        # 纯逻辑测试 → testlearn_out.txt
build_learnui.cmd                                    # 界面测试程序
python learn_shots.py "%TEMP%\smlearn_ui\EXTEST_copy"                     # 4 张界面图
learnobj\clozeprep.exe --src=C:\supermemo\systems\EXTEST_base --dst=<copy> # 造卡
learnobj\learnui.exe --collection=<copy> --new=0 --autograde=1 --log=<log> # 表单复习
learnobj\clozeprep.exe --verify=<copy> --slot=3                            # 字段前后对比
python learn_verify_original.py <copy> 3                                   # 原版验收
python learn_hook_test.py <copy>                                           # sm19.exe --learn 钩子
```
