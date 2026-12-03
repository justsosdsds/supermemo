unit smelwindlearn;
{ 元素窗口「学习面板」（LearnPanel / GradePanel / 学习菜单）的实现。

  ── 为什么单独建单元 ────────────────────────────────────────────────
  沿用 T1 组给组件菜单/模板菜单定下的规矩（见 smelwindcomp.pas 单元头）：
    * units/uElWind.pas 只保留「事件转发」：handler 调本单元一个函数，然后
      保留原来的 DispatchAction 调用点（实现里用 WiredAction，它会调
      DispatchAction 但先把 smsettings.SuppressActions 加一，避免占位消息框）；
    * 业务、数据层、会话状态、标签刷新全在本单元。
  本单元的 **接口段不 uses uElWind**（只用 TForm / TSMCollection），所以
  uElWind(implementation) -> smelwindlearn(interface) 不构成接口循环。

  ── 数据层复用 ─────────────────────────────────────────────────────
  队列构建 / 历史索引 / 历史追加：uLearnForm 的 SelectDueElements /
        BuildLastRepMap / AppendHistoryRecord / AppendDayHistoryEntry 直接用。
  **调度本身不再走 uLearnForm.CommitReview** —— 那条路是 FSRS-6。
        真实 SM-19 算法见下面「调度后端」一节。
  队列：priority.sub 的语义与读写已经在 uElParamDlg 里验证过
        （ReadQueue / QueuePositionOf / QueuePercentOfPosition / QueueMove /
        WriteQueue，含成员一致性护栏 + 两阶段落盘），同样直接复用。
  记录：uElParamDlg.ReadElementRec / CommitElementRec（只替换一条记录，
         其余字节不动）；字段编解码用 smsched.ReadSchedInfo / WriteSchedInfo。

  ── 调度后端：真实 SM-19 算法（第八轮，替换掉 FSRS-6） ────────────────
  **Item 和 Topic 是两套独立算法，入口在 LearnGrade 分流**：

  Item（LearnApplyRealGrade，第七/八轮解出）：
    A-Factor：**直接调 units/smitem.pas 的 ScheduleNext**（实测逐位到 1e-9，
          不在本单元重写一份）：
              AF' = 1.2 + (AF − 1.2) × F(grade)
              F(5)=1.001748520  F(4)=0.510046064  F(3)=0.408243457
              F(1)=0.150000000  F(2)=0.279121729（未实测，F(1)..F(3) 内插）
    interval：名义值 ceil(old × AF)（评分 Bad 重置回 1 天）。
          原版还有 0~2 天随机扰动，**尚未完全解出**，所以做成开关
          LrnIntervalJitter，默认关闭（确定性优先、可逐位验收）。
          独立证据：探针 exp12（干净退出）old=1 / AF=3.92 / Great -> 4.0 天，
          与 ceil(1 × 3.92) = 4 逐位相同（ITEM_SCHEDULING_REPORT §2.4）。
    +34 倍率：new / old，由 smsched.WriteSchedInfo 写。
    评分映射：原版 5 档数值就是我们的 5 档 —— Great 5 / Good 4 / Pass 3 /
          Fail 2 / Bad 1（原版界面从左到右 Great..Bad；uLearnForm.SMGradeName
          把 5 叫 Bright，只是命名不同）。
          写进 RepetitionHistory **+24** 的是原始 5 档（不是 FSRS 1..4）。

  Topic（LearnRepeatTopic，本轮 W1 校正；公式在 smrealfactor）：
    间隔：new = Round(old × AF_before) + J     J ∈ [-1..3]
     AF ：AF' = AF + (AF − 1.01) × r/(r+15)    r = new/old（写回 +34）
          **锚点是 1.01，不是 Item 的 1.2**（TOPIC_INTERVAL_RULE.md，24/25 步、
          16 个 AF 点 1e-12）。旧的实现把 Topic 塞进 Item 路径——ceil 和 1.2
          两处都错，还会被 WriteSchedInfo 把 AF 从 1.181475 夹成 1.2。
    扰动 J 的分布未解（原版是按进程推进的小整数伪随机序列），
          smrealfactor.TopicJitterMin/Max 默认 0 = 关（确定性优先）。
    Topic 没有 5 档评分：重复/Done 一律写 grade=5。
    Done 还要清 +12/+16/+34、清阅读点、priority 挪到最后（见 LrnTopicDone）；
    Forget 只清 +12/+16/+34、AF 不动（见 LrnResetSchedule）。
    Done / Forget / Repeat 都会追加一条 RepetitionHistory 并把 +40 指向新行
    （+40 是「该元素最后一条历史记录的 1-based 行号」，不是元素 ID）。

  ── 标签口径（.lfm 里这几个 TLabel 的原始文字作对照） ──────────────
    PriorityPercent  '11%'          <- 100 * index / (n-1)，index 是 priority.sub 下标
    PriorityPosition '(1234)'       <- priority.sub 下标 + 1
    IntervalLabel    '1 day'        <- 元素记录 +16（smsched.SM_INTERVAL_INT_OFFSET）
    RepsLabel        ' (1:0) '      <- +12 reps；冒号后是 RepetitionHistory 里
                                       grade<=2 的条数（118 字节记录里没有 lapses）
    NextRepLabel     'Apr 05, 2011' <- 最后一次复习 + interval（记录里没有下次复习日期）
    RLabel           '100%'         <- 标称遗忘曲线 R = 0.9^(elapsed/S)
    SLabel           '1 day'        <- S = interval / kFI（SM-17 定义：回忆率
                                       = 1-FI/100 处的间隔；FI=10 时 S=interval）

  ── 会话 ───────────────────────────────────────────────────────────
  原版的 learnbar 只在「学习中」出现（.lfm 里 LearnPanel.Visible = False，
  同时显示 Learn 按钮）。本单元同样：Learn 按钮 -> LearnSessionStart 建队列
  （uLearnForm.SelectDueElements，Item + 已到期 + 可选新卡）-> 面板显示。
  评分/完成之后前进到队列里的下一张；队列走完就结束会话。
  Drill（MIDrill）是「只过不写」的会话：评分不落盘。

  ── 边界 ───────────────────────────────────────────────────────────
  本单元不碰 .lfm，不改 uElWind 的类声明（不加字段/方法），也不改其他单元。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ComCtrls, Dialogs,
  smcollection, smsched;

const
  { SM 五档评分（与 uLearnForm.SM_GRADE_* 同值） }
  LRN_BRIGHT = 5;
  LRN_GOOD   = 4;
  LRN_PASS   = 3;
  LRN_FAIL   = 2;
  LRN_BAD    = 1;

  { 「执行重复」用的评分（Item）：原版这个动作不带评分，只是把元素当成今天
    复习过重新排一次。真实算法必须有档位，取中性的 Good（不奖励也不惩罚
    A-Factor）。Topic 不受它影响 —— 原版 Topic 重复一律写 grade=5。 }
  LRN_REPEAT_GRADE = LRN_GOOD;

  { Topic 重复 / Done 写进 RepetitionHistory 的评分（原版行为，非推断） }
  { Topic 的「Next repetition」在 RepetitionHistory 的 +24 里写的**不是评分**，是 10。
    2026-12-02 R3-A 实测（R3_F2_JITTER_GRADE.md §4.4）：
      +24 是「记录类型 / 评分」混合字段：
        1..5  = Item 五档评分（Great=5 .. Bad=1）
        10    = Topic 的 Next repetition
        11/12 = Done / Forget 之类（本轮未复测，【推断】，且 11 与 12 谁对谁未定）
    所以 Topic 重复必须写 10；把它写成 5 会被原版当成 Item 的 Great。 }
  LRN_HIST_TOPIC_NEXT = 10;
  { Done / Forget 的真实码未实测，暂时仍写 5 并在下方标注 TODO。
    改成 11/12 前需要一次干净实验，否则可能把两个动作写反。 }
  LRN_TOPIC_GRADE = LRN_BRIGHT;

  { 原版 interval 的随机扰动上限（天）。分布尚未解出，见 LrnIntervalJitter。 }
  LRN_JITTER_MAX = 2;

  { 元素记录里的两个「动作 / 状态」字节（P9 原版实测，见
    F:\Projects\逆向\P0_SCHED_WRITEBACK.md §1）：
      +1  状态字节：0=pending、1=已排程、2=Done/忽略（退役）、3=空槽
      +18 动作码：Topic 的重复与 Done 都写 10（Done 前是 1）
    证据：原版 I1 / E6 两轮 Done 的 118 字节逐字节 diff 完全一致。 }
  LRN_EI_STATUS      = 1;
  LRN_EI_ACTION      = 18;
  LRN_STATUS_RETIRED = 2;
  { ★ 2026-12-03 纠正（另一个 agent 的独立发现 + 我的复核）：
    `+18` **不是「动作码」，而是「上次重复的日序号」**（日号从 1 起，
    第 0 天 = ElementInfo.dat 第 0 条记录的 +20）。

    复核证据：EXTEST 的 10 个活元素上 `+18 == dayIndex(+20)` **逐一相等**
    （slot1 是根、没有重复过，所以是 0）。

    之前 P9 把它当成动作码、Done 时硬写 10 —— 那会让
    我们自己 Done 过的元素出现 `+18 = 10` 而日号是 1 或 7 的**矛盾状态**
    （在 C:\sm19probe\P0A_* / P0B_* 的副本里能直接看到，28 个）。

    原版那次 Done 实验里看到 `+18: 1 -> 10`，最可能的解释是
    **Done 那天正好是第 10 天**、且 Done 同时更新了 +18（与 +20 一致）。
    在拿到反向证据之前，这里按不变量实现：`+18 := dayIndex(+20)`。 }
  LRN_TOPIC_ACTION   = 10;   { 旧名保留，只用于「历史里的 Topic 重复码」，
                               不要再拿它去写元素记录的 +18 }

  { 学习菜单动作名（LearnAction 的 AAction 参数） }
  LRN_ACT_REPEAT       = 'repeat';        { MIForceRepetition / ForceRepetitionBtn }
  LRN_ACT_RESCHEDULE   = 'reschedule';    { MIJumpInterval / NextRepDate }
  LRN_ACT_LATER_TODAY  = 'later-today';   { MILaterToday }
  LRN_ACT_REMEMBER     = 'remember';      { MIRemember / MIRemember2 }
  LRN_ACT_FORGET       = 'forget';        { MIForget (Reset) }
  LRN_ACT_DISMISS      = 'dismiss';       { MIDismiss }
  LRN_ACT_DONE         = 'done';          { MIDone / Done }
  LRN_ACT_UNDO_REP     = 'undo-rep';      { MIUndoRepetition }
  LRN_ACT_RESET_HIST   = 'reset-history'; { MIResetRepHist }
  LRN_ACT_SHOW_HIST    = 'show-history';  { MIShowRepetitionHistory }
  LRN_ACT_MEMORY       = 'memory-status'; { MIMemoryStatus }
  LRN_ACT_LOCATE       = 'locate';        { MILocateExtracts }
  LRN_ACT_DRILL        = 'drill';         { MIDrill }
  LRN_ACT_LEARN_BRANCH = 'learn-branch';  { MILearnBranch }
  LRN_ACT_ADD_SUBSET   = 'add-subset';    { MIAddToSubset }
  LRN_ACT_POSTPONE     = 'postpone';      { MIPostpone }
  LRN_ACT_OPTIMUM      = 'optimum';       { MIOptimumRepetitionSchedule }
  LRN_ACT_NEXT_SINC    = 'next-sinc';     { MINextRepetitionSInc }
  LRN_ACT_SIMULATION   = 'simulation';    { MIRepetitionsSimulation }
  LRN_ACT_DIFFICULTY   = 'difficulty';    { MIDifficultyAnalysis }
  LRN_ACT_BEST_FI      = 'best-fi';       { MIBestForgettingIndex }
  LRN_ACT_PARAMS       = 'params';        { MIEditParamters }
  LRN_ACT_PRIORITY     = 'priority';      { MIModifyPriority / PriorityBtn }
  LRN_ACT_PRIO_UP      = 'prio-up';       { MIIncreasePriority }
  LRN_ACT_PRIO_DOWN    = 'prio-down';     { MIDecreasePriority }
  LRN_ACT_SET_FI       = 'set-fi';        { MISetFI }
  LRN_ACT_MERCY        = 'mercy';         { MIMercy }
  LRN_ACT_OUTSTANDING  = 'outstanding';   { MIOutstanding }
  LRN_ACT_WORKLOAD     = 'workload';      { MIWorkload }
  LRN_ACT_HELP         = 'help';          { LearnBarHelp }

  LRN_LOG_NAME = 'sm19learn.log';

type
  { 面板上要显示的调度快照（测试程序直接断言这些值） }
  TLearnPanelState = record
    Valid: Boolean;
    Reps: Integer;
    Interval: Double;
    AF: Double;
    Created: TDateTime;
    LastReview: TDateTime;
    NextReview: TDateTime;
    Stability: Double;
    Retrievability: Double;
    PriorityPosition: Integer;   { 0 = 不在 priority.sub 里 }
    PriorityTotal: Integer;
    PriorityPercent: Double;
    ElementType: Byte;
    ForgettingIndex: Integer;    { +48 }
    Ratio: Double;               { +34 = 上一次重复的 new/old 倍率 }
    Lapses: Integer;             { 历史里 grade<=2 的条数（记录里没有这个字段） }
  end;

  { 一次评分的结果（日志 / 测试用） }
  TLearnGradeResult = record
    OK: Boolean;
    Wrote: Boolean;              { False = Drill 会话，只过不写 }
    OldInfo: TSMSchedInfo;
    NewInfo: TSMSchedInfo;
    Description: string;
    Error: string;
    NextSlot: Integer;           { 0 = 队列走完了 }
    Grade: Integer;
  end;

{ ════════════════════════════════════════════════════ 面板：绑定 / 刷新 }

{ 把面板上 7 个 TLabel 按当前元素重算一遍。AColl 可以为 nil（清空显示）。
  AForm 可以为 nil（无 UI 模式，只返回 False）。 }
function LearnRefresh(AForm: TForm; AColl: TSMCollection; ASlot: Integer): Boolean;

{ 当前元素的完整调度快照（含优先级、S、R）。不碰 UI。 }
function LearnStateOf(AColl: TSMCollection; ASlot: Integer;
  out AState: TLearnPanelState): Boolean;

{ 学习面板 / 评分面板的显示与隐藏。ASession = 显示 learnbar，
  AGrade = 显示 5 个评分按钮。Learn 按钮在会话中隐藏。 }
procedure LearnShowPanels(AForm: TForm; ASession, AGrade: Boolean);
function LearnPanelsVisible(AForm: TForm): Boolean;

{ 面板上 7 个标签的当前文字（截图/测试核对用；没绑定时返回 ''） }
function LearnLabelText(AForm: TForm; const AName: string): string;

{ ════════════════════════════════════════════════════════════ 会话 }

function LearnSessionActive: Boolean;
function LearnSessionDrill: Boolean;
function LearnSessionReviewed: Integer;
function LearnSessionQueueLen: Integer;
function LearnSessionSummary: string;

{ 建队列并显示学习面板。AStartSlot 为当前元素：如果它在队列里就从它开始，
  否则从队首开始。ADrill=True 时只过不写。AFirstSlot 返回要显示的元素。 }
function LearnSessionStart(AForm: TForm; AColl: TSMCollection;
  AStartSlot: Integer; ADrill: Boolean; out AFirstSlot: Integer): Boolean;

function LearnSessionStop(AForm: TForm): Boolean;

{ ════════════════════════════════════════════════════════════ 评分 }

{ 评分一次。只做「读记录 -> ApplyReview -> 两阶段落盘 -> 前进」，
  真正把下一个元素显示出来由调用方（uElWind 的 handler）做。
  ANext = 0 表示队列走完了。 }
function LearnGrade(AForm: TForm; AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AResult: TLearnGradeResult): Boolean;

{ 纯数据层：算一条记录的新值但不落盘（测试/预览用）。 }
function LearnPreviewGrade(AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AOldInfo, ANewInfo: TSMSchedInfo; out ADescription: string): Boolean;

{ ══════════════════════════════════════════ 真实 SM-19 调度（纯计算） }

{ 118 字节元素记录 + SM 五档评分 -> 新记录（不落盘）—— **只给 Item 用**。
  A-Factor 走 smitem.ScheduleNext（实测 1e-9），interval 走名义 ceil(old × AF)。
  只改 +12/+13/+16/+17/+28..+39，其余字节原样保留。
  Topic 不要走这里：Topic 是另一套算法（Round + 锚点 1.01），见 LearnRepeatTopic。 }
function LearnApplyRealGrade(const ARec: TBytes; ASMGrade: Integer;
  out ANewRec: TBytes; out ADescription: string): Boolean;

{ Topic 的一次重复（原版没有五档评分，一律按 grade=5 记历史）。
  公式（TOPIC_INTERVAL_RULE.md 实测，24/25 步吻合、16 个 AF 点 1e-12）：
      new   = Round(old × AF_before) + J        J ∈ [-1..3]，默认关（确定性优先）
      AF'   = AF + (AF − 1.01) × r/(r+15)       r = new/old，写回 +34
  计算本身复用 smrealfactor.TopicRepeat（34 项测试对照报告 §3.2 全过）。

  落盘：只改 +12/+13（reps）、+16/+17（interval）、+28..+33（AF）、
  +34..+39（ratio）、+40..+43（history 下标）；
  再追加一条 grade=5 的 RepetitionHistory。ElementInfo.dat 与
  RepetitionHistory.dat 放在同一次两阶段提交里，不会只写成功一半。 }
function LearnRepeatTopic(AColl: TSMCollection; ASlot: Integer;
  out ANewInfo: TSMSchedInfo; out ADesc: string): Boolean;

{ interval 的 0~2 天随机扰动开关（默认 False = 确定性）。
  原版同一状态下复跑会得到 1->3/2/2、4->7/6，分布未解出，所以默认关。 }
procedure LearnSetIntervalJitter(AValue: Boolean);
function LearnIntervalJitter: Boolean;

{ ══════════════════════════════════════════════════ 导航 / 学习按钮 }

{ Done：完成当前元素（不评分、不改调度），跳到队列里的下一张。 }
function LearnDone(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  out ANextSlot: Integer): Boolean;

{ Stop：结束会话，收起学习面板。 }
function LearnStop(AForm: TForm): Boolean;

{ ForceRepetition：把元素当成今天又复习了一次重新排（写 +16/+28..+39）。 }
function LearnForceRepetition(AForm: TForm; AColl: TSMCollection;
  ASlot: Integer; out ANewInfo: TSMSchedInfo; out AMsg: string): Boolean;

{ NextRepDate / Reschedule：显示并可改「下次复习日期」。
  记录里没有下次复习日期字段，所以实现方式是改 +16 的 interval（u16 天）：
  下次复习 = 最后一次复习 + interval。对话框里填的是 interval 天数，
  同时实时显示换算出来的日期。 }
function LearnReschedule(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  out ANewInterval: Double): Boolean;

{ 直接设 interval（不弹框；对话框和测试都走这里） }
function LearnSetInterval(AColl: TSMCollection; ASlot: Integer; ADays: Double;
  out AMsg: string): Boolean;

{ 直接设 Forgetting index（+48 的**单字节**，原版默认 10） }
function LearnSetForgettingIndex(AColl: TSMCollection; ASlot: Integer;
  AFI: Integer; out AMsg: string): Boolean;

{ ══════════════════════════════════════════════════════════ 优先级 }

function LearnPriorityOf(AColl: TSMCollection; ASlot: Integer;
  out APosition, ATotal: Integer; out APercent: Double): Boolean;

{ 在 priority.sub 里把元素上移/下移 ADelta 位（真写盘）。 }
function LearnPriorityStep(AColl: TSMCollection; ASlot, ADelta: Integer;
  out ANewPosition: Integer; out AMsg: string): Boolean;

{ ═════════════════════════════════════════════════════ 学习菜单动作 }

{ 学习菜单（MILearningMenu 的 20 项 + Priority 菜单 + Schedule 菜单）的统一
  入口。返回 True = 动作真的执行了（或打开了对应对话框）。 }
function LearnAction(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  const AAction: string; out ANextSlot: Integer): Boolean;

{ ════════════════════════════════════════════════════════ 其它 }

{ 快捷键：1..5 = Bad..Great，Esc = 停止学习。返回 True = 这个键被吃掉了。
  ANextSlot 是评分后要显示的下一个元素（0 = 没有下一个）。 }
function LearnKeyDown(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  var AKey: Word; AShift: TShiftState; out ANextSlot: Integer): Boolean;

{ LearnbarTabs 切页：返回当前页名字，并把 learnbar 上与该页无关的按钮灰掉。 }
function LearnTabChanged(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  ATabIndex: Integer): string;

function LearnLogText: string;
procedure LearnNote(const S: string);

implementation

uses
  Graphics, LCLType, Math, DateUtils, Spin,
  smnav, smextract, smactions, smitem, smnumcodec, smcompon, smrealfactor,
  smderived, smoutstanding,
  uLearnForm, uElParamDlg;

const
  LRN_LABEL_PERCENT  = 'PriorityPercent';
  LRN_LABEL_POSITION = 'PriorityPosition';
  LRN_LABEL_INTERVAL = 'IntervalLabel';
  LRN_LABEL_REPS     = 'RepsLabel';
  LRN_LABEL_NEXTREP  = 'NextRepLabel';
  LRN_LABEL_R        = 'RLabel';
  LRN_LABEL_S        = 'SLabel';

  LRN_PANEL_LEARN    = 'LearnPanel';
  LRN_PANEL_GRADE    = 'GradePanel';
  LRN_BTN_LEARN      = 'Learn';
  LRN_TAB_LEARNTABS  = 'LearnbarTabs';

var
  { 无 UI 模式（测试）下不弹任何框 }
  LrnSilent: Boolean = False;
  LrnLogBuf: TStringList = nil;

  { ---- 会话状态（只有一个元素窗口，所以是单元级单例） ---- }
  LrnSessionActive: Boolean = False;
  LrnSessionDrillMode: Boolean = False;
  LrnSessionRoot: string = '';
  LrnSessionQueue: TIntArray = nil;
  LrnSessionPos: Integer = -1;
  LrnSessionReviewed: Integer = 0;
  LrnSessionAnswers: Integer = 0;
  LrnSessionStartTime: TDateTime = 0;
  LrnLastReps: TLastRepEntries = nil;      { uLearnForm 的「每元素最后复习」索引 }
  LrnCands: TLearnCandidates = nil;

  { ---- 一级撤销：最近一次评分前的 118 字节记录 ---- }
  LrnUndoSlot: Integer = 0;
  LrnUndoRec: TBytes = nil;
  LrnUndoGrade: Integer = 0;
  LrnUndoTime: TDateTime = 0;

  { 学习菜单动作的临时缓冲（避免每次动作都在栈上再分配一份） }
  LrnActsQueue: TIntArray = nil;

  { ---- 真实 SM-19 调度 ---- }
  { interval 的 0~2 天随机扰动：默认关（原版分布未解出） }
  LrnIntervalJitter: Boolean = False;
  { alg17\*.dat 已经为哪个集合根加载过（只用于 Explain 旁证） }
  LrnAlgRoot: string = '';

{ ═══════════════════════════════════════════════════════════ 小工具 }

procedure LearnNote(const S: string);
var
  fn: string;
  f: TextFile;
begin
  if LrnLogBuf = nil then
    LrnLogBuf := TStringList.Create;
  LrnLogBuf.Add(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + S);
  try
    fn := ExtractFilePath(ParamStr(0)) + LRN_LOG_NAME;
    AssignFile(f, fn);
    if FileExists(fn) then
      Append(f)
    else
      Rewrite(f);
    try
      WriteLn(f, FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now), ' ', S);
    finally
      CloseFile(f);
    end;
  except
    { 日志绝不能挡住功能 }
  end;
end;

function LearnLogText: string;
begin
  if LrnLogBuf = nil then
    Result := ''
  else
    Result := LrnLogBuf.Text;
end;

function LrnCtl(AForm: TForm; const AName: string): TControl;
var
  c: TComponent;
begin
  Result := nil;
  if AForm = nil then
    Exit;
  c := AForm.FindComponent(AName);
  if (c <> nil) and (c is TControl) then
    Result := TControl(c);
end;

procedure LrnSetLabel(AForm: TForm; const AName, AText: string);
var
  c: TControl;
begin
  c := LrnCtl(AForm, AName);
  if c <> nil then
    c.Caption := AText;
end;

function LearnLabelText(AForm: TForm; const AName: string): string;
var
  c: TControl;
begin
  c := LrnCtl(AForm, AName);
  if c = nil then
    Result := ''
  else
    Result := c.Caption;
end;

procedure LrnSetVisible(AForm: TForm; const AName: string; AValue: Boolean);
var
  c: TControl;
begin
  c := LrnCtl(AForm, AName);
  if c <> nil then
    c.Visible := AValue;
end;

procedure LrnMsg(AForm: TForm; ADlgType: TMsgDlgType; const AMsg: string);
begin
  LearnNote('[msg] ' + StringReplace(AMsg, LineEnding, ' | ', [rfReplaceAll]));
  if LrnSilent or (AForm = nil) then
    Exit;
  MessageDlg(AMsg, ADlgType, [mbOK], 0);
end;

function LrnFileSize(const APath: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;

function LrnDaysText(V: Double): string;begin
  if V <= 0.0 then
    Exit('None');
  if Abs(V - Round(V)) < 1e-9 then
  begin
    if Round(V) = 1 then
      Result := '1 day'
    else
      Result := IntToStr(Round(V)) + ' days';
  end
  else
    Result := FormatFloat('0.##', V) + ' days';
end;

function LrnMonthEn(AMonth: Word): string;
const
  MON: array[1..12] of string =
    ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
     'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
begin
  if (AMonth >= 1) and (AMonth <= 12) then
    Result := MON[AMonth]
  else
    Result := '???';
end;

{ 'Apr 05, 2011' —— 与 .lfm 里 NextRepLabel 的原始文字同一格式，不依赖 locale }
function LrnDateText(ADate: TDateTime): string;
var
  yy, mm, dd: Word;
begin
  if ADate <= 0 then
    Exit('-');
  DecodeDate(ADate, yy, mm, dd);
  if (mm < 1) or (mm > 12) then
    Exit('-');
  Result := Format('%s %.2d, %.4d', [LrnMonthEn(mm), dd, yy]);
end;

function LrnSafeAF(V: Double): Double;
begin
  if (V <> V) or (V <= 0) then
    Result := 0.0
  else
    Result := V;
end;

{ ════════════════════════════════════════════ 真实 SM-19 调度核心 }
{ 这一节是第八轮替换 FSRS-6 的全部内容：
    AF        -> smitem.ScheduleNext（公式实测 1e-9，别处不重写）
    interval  -> 名义 ceil(old × AF)，Bad 重置 1 天
    +34 倍率  -> smsched.WriteSchedInfo 写 new/old }

{ 原版 5 档的名字（uLearnForm.SMGradeName 把 5 叫 Bright，这里是原版界面
  从左到右的名称，只用于本单元新写的对话框/日志）。 }
function LrnGradeNameOf(ASMGrade: Integer): string;
begin
  case ASMGrade of
    5: Result := 'Great';
    4: Result := 'Good';
    3: Result := 'Pass';
    2: Result := 'Fail';
    1: Result := 'Bad';
  else
    Result := 'grade' + IntToStr(ASMGrade);
  end;
end;

{ 我们的 5 档 (1..5) -> smitem.TSMGrade。数值本来就一一对应，
  显式转一次是为了不让两边的枚举定义悄悄漂开。 }
function LrnTSMGrade(ASMGrade: Integer): TSMGrade;
begin
  case ASMGrade of
    1: Result := gBad;
    2: Result := gFail;
    3: Result := gPass;
    4: Result := gGood;
  else
    Result := gBright;
  end;
end;

procedure LearnSetIntervalJitter(AValue: Boolean);
begin
  LrnIntervalJitter := AValue;
  LearnNote('interval jitter = ' + BoolToStr(AValue, 'on', 'off'));
end;

function LearnIntervalJitter: Boolean;
begin
  Result := LrnIntervalJitter;
end;

{ alg17 矩阵只用来给 ScheduleNext 的 Explain 提供 SInc 行（旁证）。
  A-Factor 公式不依赖矩阵，缺文件照样算对。每个集合根只加载一次。 }
procedure LrnEnsureAlg17(const ARoot: string);
var
  rep: TStringList;
  one: string;
begin
  if (ARoot = '') or (ARoot = LrnAlgRoot) then
    Exit;
  rep := TStringList.Create;
  try
    LoadAlg17(ARoot, rep);
    LrnAlgRoot := ARoot;
    one := Trim(rep.Text);
    one := StringReplace(one, LineEnding, ' | ', [rfReplaceAll]);
    LearnNote('alg17 ' + ARoot + ': ' + one);
  finally
    rep.Free;
  end;
end;

function LrnGetI32(const ARec: TBytes; AOff: Integer): LongInt;
begin
  Move(ARec[AOff], Result, 4);
end;

{ ceil 到整天，但要吸收「12.000000000000002」这类表示误差：
  AF 从 +28 的 Real48 解回来时只能到 ~1e-16 相对精度（1.2 会解成
  1.2000000000000002），直接 Ceil(10 × 1.2000000000000002) 会得到 13。
  原版 interval 存的是整数天，所以按 1e-9 的相对容差先把「几乎整数」钳回去。 }
function LrnCeilDays(V: Double): Double;
var
  t: Double;
begin
  if (V <> V) or (V <= 0.0) then
    Exit(1.0);
  t := Int(V);
  if Abs(V - t) <= 1e-9 * Max(1.0, Abs(V)) then
    Result := t
  else
    Result := t + 1.0;
end;

{ 名义 interval。
    Bad(1)    -> 1 天（原版重置；FirstInterval 矩阵为空时 ScheduleNext 也退化到这）
    其他评分  -> ceil(old × AF)，可选 + 0..2 天随机扰动（默认关）
  old < 1（没排过 / Done 清空）时按 1 天参与计算。
  AHow 带回人读的推导式，进日志与对话框。 }
function LrnNominalInterval(AOldIv, AAF: Double; AGrade: TSMGrade;
  out AHow: string): Double;
var
  oldIv, v: Double;
begin
  oldIv := AOldIv;
  if (oldIv <> oldIv) or (oldIv < 1.0) then
    oldIv := 1.0;
  if AGrade = gBad then
  begin
    AHow := 'Bad -> 重置 1 天';
    Exit(1.0);
  end;
  if (AAF <> AAF) or (AAF < 1.0) then
    AAF := 1.0;
  v := LrnCeilDays(oldIv * AAF);
  AHow := Format('ceil(%.6g × %.9g) = %.6g', [oldIv, AAF, v]);
  if LrnIntervalJitter then
  begin
    v := v + Random(LRN_JITTER_MAX + 1);
    AHow := AHow + Format(' + 扰动 -> %.6g', [v]);
  end;
  if v < 1.0 then
    v := 1.0;
  if v > 36500.0 then
    v := 36500.0;
  Result := v;
end;

function LearnApplyRealGrade(const ARec: TBytes; ASMGrade: Integer;
  out ANewRec: TBytes; out ADescription: string): Boolean;
var
  info, outInfo: TSMSchedInfo;
  st, ns: TSMItemState;
  grade: TSMGrade;
  explain, how: string;
  iv, afOld, afForIv: Double;
begin
  Result := False;
  ANewRec := nil;
  ADescription := '';
  if Length(ARec) <> SM_ELEMENT_SIZE then
  begin
    ADescription := Format('记录长度 %d（应为 %d）', [Length(ARec), SM_ELEMENT_SIZE]);
    Exit;
  end;
  if (ASMGrade < LRN_BAD) or (ASMGrade > LRN_BRIGHT) then
  begin
    ADescription := Format('评分越界：%d', [ASMGrade]);
    Exit;
  end;

  info := ReadSchedInfo(ARec);
  afOld := info.AF;
  grade := LrnTSMGrade(ASMGrade);

  st.Reps := info.Reps;
  st.Interval := info.Interval;
  st.AF := afOld;
  st.ForgettingIndex := info.ForgettingIndex;

  { ① A-Factor / reps / FI：直接用 smitem.ScheduleNext（实测 1e-9，别重写） }
  if not ScheduleNext(st, grade, ns, explain) then
  begin
    ADescription := 'smitem.ScheduleNext 失败：' + Trim(explain);
    Exit;
  end;

  { ② interval：名义 ceil(old × AF)。
    A-Factor 还没初始化（新建元素 AF=0）时用刚算出来的 AF。 }
  if (afOld <> afOld) or (afOld <= 0.0) then
    afForIv := ns.AF
  else
    afForIv := afOld;
  iv := LrnNominalInterval(info.Interval, afForIv, grade, how);

  outInfo := info;
  outInfo.Reps := ns.Reps;                 { 旧 reps + 1 }
  outInfo.Interval := iv;
  outInfo.AF := ns.AF;                     { 实测公式值，逐位 }
  outInfo.ForgettingIndex := ns.ForgettingIndex;
  outInfo.LastReview := Now;
  outInfo.HasLastReview := True;

  try
    { 只动 +12..+13 / +16..+17 / +28..+39；+34 由 WriteSchedInfo 写成 new/old }
    ANewRec := WriteSchedInfo(ARec, outInfo);
  except
    on E: Exception do
    begin
      ADescription := 'WriteSchedInfo: ' + E.Message;
      Exit;
    end;
  end;

  ADescription := Format(
    '真实 SM-19：reps %d->%d  interval %.4g->%.4g d (%s)  ' +
    'AF %.9g->%.9g (F(%d)=%.9g)',
    [info.Reps, outInfo.Reps, info.Interval, iv, how,
     afOld, outInfo.AF, ASMGrade, AFGradeFactor(grade)]);
  if Trim(explain) <> '' then
    ADescription := ADescription + '  [matrix 旁证: ' +
      StringReplace(Trim(explain), LineEnding, '; ', [rfReplaceAll]) + ']';
  Result := True;
end;

{ +34 倍率清零（Topic Done 用）：6 个 0 字节 = EncodeAF(0.0)。 }
procedure LrnClearRatio(var ARec: TBytes);
var
  z: TBytes;
begin
  z := EncodeAF(0.0);
  if Length(z) = 6 then
    Move(z[0], ARec[SM_RATIO_OFFSET], 6);
end;

{ 把 6 字节 Real48 写进记录的某个偏移，其余字节不动。
  为什么需要它：smsched.WriteSchedInfo 会把 AF 夹进 **Item** 的 [1.2, 6.0]，
  而 Topic 的 AF 锚点是 1.01（实测 1.181475 / 1.1905 是常态）。也就是说
  WriteSchedInfo 会「顺手」把 Topic 的 AF 抬到 1.2 —— 所以 Topic 路径必须在
  WriteSchedInfo 之后按公式值逐字节覆盖 +28..+33 / +34..+39。 }
procedure LrnPut6(var ARec: TBytes; AOff: Integer; const ASix: TBytes);
begin
  if (Length(ASix) >= SM_NUM_SIZE) and
     (AOff >= 0) and (AOff + SM_NUM_SIZE <= Length(ARec)) then
    Move(ASix[0], ARec[AOff], SM_NUM_SIZE);
end;

{ 落盘一条新的元素记录 + 一条新的 RepetitionHistory 记录，并把记录的 +40
  改成新记录的下标（1-based，语义见 smsched.SM_HISTORY_INDEX_OFFSET：
  它指向 RepetitionHistory.dat 里该元素的最后一条记录，不是元素 ID）。

  为什么不用 uLearnForm.AppendHistoryRecord：
    * 它只追加文件，既不返回新行号，也不写 +40；
    * 而 +40 必须和元素记录**同时**落盘，否则中途崩溃会留下
      「+40 指向不存在的行」或「历史多了一条、+40 还指旧行」的坏状态。
  所以这里把两个文件放进同一个 smextract.CommitFiles 两阶段提交。

  历史模板取最后一条真实记录（未解字段照抄），与 AppendHistoryRecord 同一做法。

  2026-12-03（P0 / P4 + P7）：派生缓存 `info\repetitions.dat` 与 `info\workload.dat`
  也并入**同一次**两阶段提交。两个文件都从元素记录推出来，不再由调用方各写一遍：
    repetitions.dat[slot-1] = interval + 1（+16 = 0 时写 0 = 无排程/Done 退役）
    workload.dat：旧到期日 −1、新到期日 +1（按元素类型分 item/topic 两列）
  旧到期日取 AOldRec 的 +20 + interval；AOldRec = nil 时不做 −1（调用方没给旧记录）。
  语义与证据见 F:\Projects\逆向\P0_SCHED_WRITEBACK.md §2/§3。 }
function LrnCommitWithHistory(AColl: TSMCollection; ASlot: Integer;
  var ARec: TBytes; ARepNo, AGrade: Integer; out AHistIndex: Integer;
  out AMsg: string; const AOldRec: TBytes = nil): Boolean;
var
  elPath, histPath: string;
  elData, histData, tmpl, hrec: TBytes;
  repsData, workData: TBytes;
  files: TSMFileWrites;
  n, off, i, nFiles: Integer;
  oldInfo, newInfo: TSMSchedInfo;
  oldDay, newDay: Integer;
  workTouched: Boolean;
  dayMsg: string;
  nTopics, nItems: Integer;
  outMsg: string;
begin
  Result := False;
  AHistIndex := 0;
  AMsg := '';
  if (AColl = nil) or (ASlot < 1) then
  begin
    AMsg := '没有集合 / 没有当前元素';
    Exit;
  end;
  if Length(ARec) <> SM_ELEMENT_SIZE then
  begin
    AMsg := Format('记录长度 %d（应为 %d）', [Length(ARec), SM_ELEMENT_SIZE]);
    Exit;
  end;

  elPath := PathElementInfo(AColl.Root);
  if not ReadWholeFile(elPath, elData) then
  begin
    AMsg := '读不到 ElementInfo.dat';
    Exit;
  end;
  n := Length(elData) div SM_ELEMENT_SIZE;
  if ASlot > n then
  begin
    AMsg := Format('元素 %d 越界（1..%d）', [ASlot, n]);
    Exit;
  end;

  histPath := ExtractFileDir(elPath) + PathDelim + 'RepetitionHistory.dat';
  if not ReadWholeFile(histPath, histData) then
    SetLength(histData, 0);
  if (Length(histData) mod SM_HISTORY_SIZE) <> 0 then
  begin
    AMsg := Format('RepetitionHistory.dat 长度 %d 不是 %d 的整数倍',
      [Length(histData), SM_HISTORY_SIZE]);
    Exit;
  end;

  { 模板 = 最后一条真实记录；一条历史都没有时用全 0 }
  SetLength(tmpl, SM_HISTORY_SIZE);
  for i := 0 to SM_HISTORY_SIZE - 1 do
    tmpl[i] := 0;
  off := Length(histData) - SM_HISTORY_SIZE;
  if off >= 0 then
    for i := 0 to SM_HISTORY_SIZE - 1 do
      tmpl[i] := histData[off + i];

  try
    hrec := BuildHistoryRecord(tmpl, ASlot, ARepNo, Now, AGrade);
  except
    on E: Exception do
    begin
      AMsg := 'BuildHistoryRecord: ' + E.Message;
      Exit;
    end;
  end;

  AHistIndex := (Length(histData) div SM_HISTORY_SIZE) + 1;   { 1-based }
  off := Length(histData);
  SetLength(histData, off + SM_HISTORY_SIZE);
  Move(hrec[0], histData[off], SM_HISTORY_SIZE);

  { +40 = 新记录的下标（1-based） }
  PutI32(ARec, SM_HISTORY_INDEX_OFFSET, AHistIndex);
  Move(ARec[0], elData[(ASlot - 1) * SM_ELEMENT_SIZE], SM_ELEMENT_SIZE);

  { ═══════════ 派生缓存（P4 repetitions.dat / P7 workload.dat） ═══════════
    两个文件与「元素记录 + 历史」放进同一次 CommitFiles：中途失败时四者要么都
    换、要么都不换，不会留下「记录已换、排程缓存还是旧的」。

    repetitions.dat：`smderived` 复用 smcommands 的读法/写盘（不重写第二套）。
    workload.dat：旧到期日 −1、新到期日 +1。规则来自原版 I1（Done）与 I2
    （Exec repetition）的逐字节 diff：Done 只 −1 旧到期日，重复还会在**新到期日**
    +1；评分当天那一格不动。 }
  newInfo := ReadSchedInfo(ARec);

  if not smderived.DerivedRepetitionsBytes(AColl, repsData, AMsg) then
  begin
    AHistIndex := 0;
    Exit;
  end;
  if newInfo.Interval >= 1 then
    smderived.DerivedApplyRepetition(repsData, ASlot, Round(newInfo.Interval))
  else
    smderived.DerivedApplyRepetition(repsData, ASlot, -1);   { 无排程 / Done 退役 }

  workTouched := False;
  oldDay := -1;
  newDay := -1;
  if not smderived.DerivedLoadWorkload(AColl, workData, dayMsg) then
  begin
    AMsg := dayMsg;
    AHistIndex := 0;
    Exit;
  end;
  if (Length(AOldRec) = SM_ELEMENT_SIZE) and (AOldRec <> nil) then
  begin
    oldInfo := ReadSchedInfo(AOldRec);
    if (oldInfo.Reps >= 1) and (oldInfo.Interval >= 1) and (oldInfo.Created > 0) then
    begin
      oldDay := smderived.DerivedDayIndexOf(AColl,
        Int(oldInfo.Created) + Round(oldInfo.Interval));
      if oldDay >= 0 then
      begin
        if not smderived.DerivedApplyWorkloadDelta(workData, oldDay, -1,
          ARec[0], dayMsg) then
        begin
          AMsg := dayMsg;
          AHistIndex := 0;
          Exit;
        end;
        workTouched := True;
      end
      else
        LearnNote(Format('  workload: old due day outside the collection (%s); no -1',
          [dayMsg]));
    end;
  end;
  if newInfo.Interval >= 1 then
  begin
    newDay := smderived.DerivedDayIndexOf(AColl,
      Int(newInfo.Created) + Round(newInfo.Interval));
    if newDay >= 0 then
    begin
      if not smderived.DerivedApplyWorkloadDelta(workData, newDay, 1,
        ARec[0], dayMsg) then
      begin
        AMsg := dayMsg;
        AHistIndex := 0;
        Exit;
      end;
      workTouched := True;
    end
    else
      LearnNote(Format('  workload: new due day outside the collection (%s); no +1',
        [dayMsg]));
  end;

  nFiles := 3;                       { ElementInfo + RepetitionHistory + repetitions }
  if workTouched then
    Inc(nFiles);
  SetLength(files, nFiles);
  files[0].Path := elPath;
  files[0].Data := elData;
  files[1].Path := histPath;
  files[1].Data := histData;
  files[2].Path := smderived.DerivedRepetitionsPath(AColl);
  files[2].Data := repsData;
  if workTouched then
  begin
    files[3].Path := smderived.DerivedWorkloadPath(AColl);
    files[3].Data := workData;
  end;
  if not CommitFiles(files, AMsg) then
  begin
    AHistIndex := 0;
    Exit;
  end;
  LearnNote(Format('  derived: repetitions[%d]=%s  workload: old day %d (%s) / ' +
    'new day %d (%s)',
    [ASlot,
     BoolToStr(newInfo.Interval >= 1, IntToStr(Round(newInfo.Interval) + 1), '0'),
     oldDay, BoolToStr(oldDay >= 0, '-1', 'skipped'),
     newDay, BoolToStr(newDay >= 0, '+1', 'skipped')]));

  { P8（smoutstanding）：原版 Done / 重复会立刻更新 info\Outstanding*.sub。
    这里同一次操作后重建一次，下游（BuildTodayQueue 的快速路径）立刻看到新状态。
    重建失败**不阻断**评分：smworkload.BuildTodayQueue 走 EnsureOutstanding，
    内容不一致时会懒惰重建兜底。 }
  try
    if smoutstanding.RebuildOutstanding(AColl, nTopics, nItems, outMsg) then
      LearnNote(Format('  outstanding rebuilt: %d topic(s) / %d item(s)',
        [nTopics, nItems]))
    else
      LearnNote('  outstanding rebuild skipped: ' + outMsg);
  except
    on E: Exception do
      LearnNote('  outstanding rebuild raised: ' + E.Message);
  end;
  Result := True;
end;

function LearnRepeatTopic(AColl: TSMCollection; ASlot: Integer;
  out ANewInfo: TSMSchedInfo; out ADesc: string): Boolean;
var
  rec, oldRec: TBytes;
  info, outInfo: TSMSchedInfo;
  err: string;
  newIv, oldIv, nominalIv, jitter, histIndex: Integer;
  newAF, ratio: Double;
  jt: string;
begin
  Result := False;
  ADesc := '';
  FillChar(ANewInfo, SizeOf(ANewInfo), 0);
  if (AColl = nil) or (ASlot < 1) then
  begin
    ADesc := '没有集合 / 没有当前元素';
    Exit;
  end;

  { 1) 118 字节记录 }
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    ADesc := err;
    Exit;
  end;
  if rec[0] <> SM_TYPE_TOPIC then
  begin
    ADesc := Format('元素 %d 不是 Topic（type=%d）—— Item 必须走 LearnApplyRealGrade',
      [ASlot, rec[0]]);
    Exit;
  end;

  { 2) reps / interval / AF（AF 用**本次重复前**的值） }
  info := ReadSchedInfo(rec);
  { 派生缓存要用的「旧到期日」= 旧 +20 + 旧 interval，先留一份原记录 }
  oldRec := Copy(rec, 0, Length(rec));

  { 3) Topic 公式，一次算出 new interval / new AF / ratio。
     TSMSchedInfo.Interval 是 Double（历史原因），记录里 +16 是 u16 整数天，
     所以这里按整数天传进去。 }
  if not TopicRepeat(Round(info.Interval), info.AF, newIv, newAF, ratio) then
  begin
    ADesc := Format('TopicRepeat 失败：interval=%.4g AF=%.9g',
      [info.Interval, info.AF]);
    Exit;
  end;

  { 4) 写回 +12/+16/+28/+34。
     reps/interval 交给 WriteSchedInfo；+28/+34 随后按公式值覆盖，原因是
     WriteSchedInfo 的 AF 夹取区间是 Item 的 [1.2, 6.0]（见 LrnPut6 的注释）。 }
  outInfo := info;
  outInfo.Reps := info.Reps + 1;
  outInfo.Interval := newIv;
  outInfo.AF := newAF;
  try
    rec := WriteSchedInfo(rec, outInfo);
    LrnPut6(rec, SM_AF_OFFSET, EncodeAF(newAF));
    LrnPut6(rec, SM_RATIO_OFFSET, EncodeAF(ratio));
  except
    on E: Exception do
    begin
      ADesc := '写调度字段失败：' + E.Message;
      Exit;
    end;
  end;

  { 5) 追加一条 grade=5 的 RepetitionHistory，并把 +40 指向它（同一次提交） }
  if not LrnCommitWithHistory(AColl, ASlot, rec, outInfo.Reps, LRN_HIST_TOPIC_NEXT,
    histIndex, err, oldRec) then
  begin
    ADesc := err;
    Exit;
  end;

  ANewInfo := ReadSchedInfo(rec);

  { 日志里把 J 显式写出来。默认关闭扰动时 J 恒为 0，interval 应等于
    Round(old × AF) —— 这正是 tests 的确定性断言。 }
  oldIv := Round(info.Interval);
  if oldIv < 1 then
    oldIv := 1;
  if info.AF >= SM_TOPIC_AF_ANCHOR then
    nominalIv := Round(oldIv * info.AF)
  else
    nominalIv := Round(oldIv * SM_TOPIC_AF_ANCHOR);
  jitter := newIv - nominalIv;
  if jitter >= 0 then
    jt := '+' + IntToStr(jitter)          { FPC 的 Format 不认 '%+d'，自己拼符号 }
  else
    jt := IntToStr(jitter);

  ADesc := Format('Topic：reps %d->%d  interval %.4g->%d d ' +
    '(Round(%d×%.9g)=%d, J=%s)  AF %.9g->%.9g  ratio %.9g  history #%d',
    [info.Reps, outInfo.Reps, info.Interval, newIv, oldIv, info.AF, nominalIv,
     jt, info.AF, newAF, ratio, histIndex]);
  LearnNote('repeat(topic) slot=' + IntToStr(ASlot) + ': ' + ADesc);
  Result := True;
end;

{ 遗忘次数：118 字节记录里没有 lapses 字段，用 RepetitionHistory 里该元素
  grade<=2 的条数代替。原版把评分写在 +24（u8），早期 rebuild 写在 +27（i32），
  两种格式都兼容（+24 不在 1..5 时看 +27）。 }
function LrnLapsesOf(AColl: TSMCollection; ASlot: Integer): Integer;
var
  path: string;
  data: TBytes;
  n, i, off, g24, g27: Integer;
begin
  Result := 0;
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  path := IncludeTrailingPathDelimiter(AColl.Root) + 'info' + PathDelim +
    'RepetitionHistory.dat';
  if not ReadWholeFile(path, data) then
    Exit;
  n := Length(data) div SM_HISTORY_SIZE;
  for i := 0 to n - 1 do
  begin
    off := i * SM_HISTORY_SIZE;
    if off + SM_HISTORY_SIZE > Length(data) then
      Break;
    if LrnGetI32(data, off + SM_HISTORY_ID) <> ASlot then
      Continue;
    g24 := data[off + SM_HISTORY_GRADE];
    if (g24 >= 1) and (g24 <= 5) then
    begin
      if g24 <= 2 then
        Inc(Result);
    end
    else
    begin
      Move(data[off + SM_HISTORY_CATEGORY], g27, 4);
      if (g27 >= 1) and (g27 <= 2) then
        Inc(Result);
    end;
  end;
end;

{ ═══════════════════════════════════════════ 读一条元素的调度快照 }

{ 最后一次复习时刻：优先 RepetitionHistory（uLearnForm 的索引），没有就用
  元素记录 +20 的建立时刻（与原版/元素参数对话框同一口径）。 }
function LrnLastReviewOf(AColl: TSMCollection; ASlot: Integer;
  const AInfo: TSMSchedInfo): TDateTime;
var
  when: TDateTime;
  repNo: Integer;
begin
  when := 0;
  repNo := 0;
  if (AColl <> nil) and (ASlot > 0) then
  begin
    if LrnLastReps = nil then
      LrnLastReps := BuildLastRepMap(AColl);
    if LastRepOf(LrnLastReps, ASlot, when, repNo) then
      Exit(when);
  end;
  { 没历史：用建立时刻近似（smsched 单元头第 5 条） }
  if AInfo.Created > 0 then
    Result := AInfo.Created
  else
    Result := 0;
end;

function LearnStateOf(AColl: TSMCollection; ASlot: Integer;
  out AState: TLearnPanelState): Boolean;
var
  rec: TBytes;
  err: string;
  info: TSMSchedInfo;
  elapsed, S, R, kFI: Double;
  pos, total: Integer;
  pct: Double;
begin
  FillChar(AState, SizeOf(AState), 0);
  Result := False;
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    LearnNote(Format('state slot=%d: %s', [ASlot, err]));
    Exit;
  end;
  info := ReadSchedInfo(rec);
  AState.Valid := True;
  AState.Reps := info.Reps;
  AState.Interval := info.Interval;
  AState.AF := LrnSafeAF(info.AF);
  AState.Ratio := info.Ratio;
  AState.Created := info.Created;
  AState.ElementType := rec[0];
  AState.ForgettingIndex := info.ForgettingIndex;
  if (AState.ForgettingIndex < 0) or (AState.ForgettingIndex > 50) then
    AState.ForgettingIndex := 10;
  AState.Lapses := LrnLapsesOf(AColl, ASlot);
  AState.LastReview := LrnLastReviewOf(AColl, ASlot, info);
  if AState.LastReview > 0 then
    AState.NextReview := AState.LastReview + info.Interval
  else
    AState.NextReview := 0;

  { S / R：不再走 FSRS。
    S 用 SM-17/18 的定义「回忆概率 = 1-FI/100 处的间隔」：
        kFI = ln(1 - FI/100) / ln(0.9)   =>   S = interval / kFI
        （FI=10 时 kFI=1，S 就是 interval 本身）
    R 用标称指数遗忘曲线 R = 0.9^(elapsed/S)：t=S 时 R=0.9，
        t=interval 时 R = 0.9^kFI = 1-FI/100，与 FI 的定义自洽。
    注意：alg17/ForgettingCurve.dat 在出厂集合里全 0，拟合曲线未解出，
    所以 R 是标称值，不是逐位复现（见报告「还留着的近似」一节）。 }
  AState.Stability := 0;
  AState.Retrievability := 0;
  if info.Interval > 0 then
  begin
    kFI := Ln(1.0 - AState.ForgettingIndex / 100.0) / Ln(0.9);
    if kFI <= 0.0 then
      kFI := 1.0;
    S := info.Interval / kFI;
    AState.Stability := S;
    if AState.LastReview > 0 then
      elapsed := Now - AState.LastReview
    else
      elapsed := info.Interval;
    if elapsed < 0 then
      elapsed := 0;
    if S > 0 then
      R := Power(0.9, elapsed / S)
    else
      R := 0;
    if R < 0 then
      R := 0;
    if R > 1 then
      R := 1;
    AState.Retrievability := R;
  end;

  AState.PriorityPosition := 0;
  AState.PriorityTotal := 0;
  AState.PriorityPercent := 0;
  if LearnPriorityOf(AColl, ASlot, pos, total, pct) then
  begin
    AState.PriorityPosition := pos;
    AState.PriorityTotal := total;
    AState.PriorityPercent := pct;
  end;
  Result := True;
end;

{ ════════════════════════════════════════════════ 面板刷新 / 显示 }

function LearnRefresh(AForm: TForm; AColl: TSMCollection; ASlot: Integer): Boolean;
var
  st: TLearnPanelState;
  pctText, posText, ivText, repsText, nextText, rText, sText: string;
begin
  Result := False;
  if AForm = nil then
    Exit;
  if (AColl = nil) or (ASlot < 1) or (not LearnStateOf(AColl, ASlot, st)) then
  begin
    LrnSetLabel(AForm, LRN_LABEL_PERCENT, '-');
    LrnSetLabel(AForm, LRN_LABEL_POSITION, '-');
    LrnSetLabel(AForm, LRN_LABEL_INTERVAL, '-');
    LrnSetLabel(AForm, LRN_LABEL_REPS, '-');
    LrnSetLabel(AForm, LRN_LABEL_NEXTREP, '-');
    LrnSetLabel(AForm, LRN_LABEL_R, '-');
    LrnSetLabel(AForm, LRN_LABEL_S, '-');
    Exit;
  end;

  if st.PriorityPosition > 0 then
  begin
    pctText := Format('%.0f%%', [st.PriorityPercent]);
    posText := Format('(%d)', [st.PriorityPosition]);
  end
  else
  begin
    pctText := '-';
    posText := '(-)';
  end;
  ivText := LrnDaysText(st.Interval);
  repsText := Format(' (%d:%d) ', [st.Reps, st.Lapses]);
  nextText := LrnDateText(st.NextReview);
  if st.Interval <= 0 then
    rText := '-'
  else
    rText := Format('%.0f%%', [st.Retrievability * 100.0]);
  if st.Stability <= 0 then
    sText := 'None'
  else
    sText := LrnDaysText(st.Stability);

  LrnSetLabel(AForm, LRN_LABEL_PERCENT, pctText);
  LrnSetLabel(AForm, LRN_LABEL_POSITION, posText);
  LrnSetLabel(AForm, LRN_LABEL_INTERVAL, ivText);
  LrnSetLabel(AForm, LRN_LABEL_REPS, repsText);
  LrnSetLabel(AForm, LRN_LABEL_NEXTREP, nextText);
  LrnSetLabel(AForm, LRN_LABEL_R, rText);
  LrnSetLabel(AForm, LRN_LABEL_S, sText);

  LearnNote(Format('panel slot=%d type=%s reps=%d int=%.4g AF=%.4g pos=%d/%d pct=%.1f ' +
    'last=%s next=%s S=%.4g R=%.1f%%', [ASlot, TypeNameOf(st.ElementType), st.Reps,
    st.Interval, st.AF, st.PriorityPosition, st.PriorityTotal, st.PriorityPercent,
    LrnDateText(st.LastReview), LrnDateText(st.NextReview), st.Stability,
    st.Retrievability * 100.0]));
  Result := True;
end;

procedure LearnShowPanels(AForm: TForm; ASession, AGrade: Boolean);
begin
  if AForm = nil then
    Exit;
  LrnSetVisible(AForm, LRN_PANEL_LEARN, ASession);
  LrnSetVisible(AForm, LRN_PANEL_GRADE, AGrade);
  { 原版：不在学习状态时显示大大的 Learn 按钮，学习时换成 learnbar }
  LrnSetVisible(AForm, LRN_BTN_LEARN, not ASession);
end;

function LearnPanelsVisible(AForm: TForm): Boolean;
var
  c: TControl;
begin
  c := LrnCtl(AForm, LRN_PANEL_LEARN);
  Result := (c <> nil) and c.Visible;
end;

{ 评分面板只在 Item 上出现。原版 Topic 的学习条没有 5 档评分，
  只有 Next repetition / Cancel / Done（台账第六节，实测）。 }
function LrnGradePanelNeeded(AColl: TSMCollection; ASlot: Integer): Boolean;
var
  rec: TBytes;
  err: string;
begin
  Result := False;
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    Exit;
  Result := rec[0] = SM_TYPE_ITEM;
end;

{ 面板可见性跟着「当前显示的元素类型」走：Item 显示评分按钮，Topic 收起来。 }
procedure LrnSyncPanels(AForm: TForm; AColl: TSMCollection; ASlot: Integer);
begin
  if AForm = nil then
    Exit;
  if not LrnSessionActive then
  begin
    LearnShowPanels(AForm, False, False);
    Exit;
  end;
  LearnShowPanels(AForm, True, LrnGradePanelNeeded(AColl, ASlot));
end;

{ ═════════════════════════════════════════════════════════════ 会话 }

function LearnSessionActive: Boolean;
begin
  Result := LrnSessionActive;
end;

function LearnSessionDrill: Boolean;
begin
  Result := LrnSessionActive and LrnSessionDrillMode;
end;

function LearnSessionReviewed: Integer;
begin
  Result := LrnSessionReviewed;
end;

function LearnSessionQueueLen: Integer;
begin
  Result := Length(LrnSessionQueue);
end;

function LearnSessionSummary: string;
begin
  Result := Format('active=%s drill=%s root=%s queue=%d pos=%d reviewed=%d answers=%d',
    [BoolToStr(LrnSessionActive, 'yes', 'no'), BoolToStr(LrnSessionDrillMode, 'yes', 'no'),
     LrnSessionRoot, Length(LrnSessionQueue), LrnSessionPos, LrnSessionReviewed,
     LrnSessionAnswers]);
end;

procedure LrnSessionReset;
begin
  LrnSessionActive := False;
  LrnSessionDrillMode := False;
  LrnSessionRoot := '';
  SetLength(LrnSessionQueue, 0);
  LrnSessionPos := -1;
  LrnSessionReviewed := 0;
  LrnSessionAnswers := 0;
  LrnSessionStartTime := 0;
end;

{ 队列位置：返回 AQueue 里等于 ASlot 的下标，没有返回 -1 }
function LrnIndexOfSlot(const AQueue: TIntArray; ASlot: Integer): Integer;
var
  i: Integer;
begin
  for i := 0 to High(AQueue) do
    if AQueue[i] = ASlot then
      Exit(i);
  Result := -1;
end;

function LearnSessionStart(AForm: TForm; AColl: TSMCollection;
  AStartSlot: Integer; ADrill: Boolean; out AFirstSlot: Integer): Boolean;
var
  n, i, idx: Integer;
begin
  Result := False;
  AFirstSlot := 0;
  if AColl = nil then
  begin
    LrnMsg(AForm, mtWarning, '请先打开一个集合');
    Exit;
  end;

  LrnSessionReset;
  LrnLastReps := BuildLastRepMap(AColl);
  { 与新学/复习口径一致：Item、已到期；新卡（reps=0）也收进来 }
  n := SelectDueElements(AColl, Now, True, LrnCands);

  SetLength(LrnSessionQueue, n);
  for i := 0 to n - 1 do
    LrnSessionQueue[i] := LrnCands[i].Slot;

  LrnSessionActive := True;
  LrnSessionDrillMode := ADrill;
  LrnSessionRoot := AColl.Root;
  LrnSessionStartTime := Now;
  LrnSessionReviewed := 0;
  LrnSessionAnswers := 0;
  LrnSessionPos := 0;

  LearnNote(Format('session start root=%s drill=%s due=%d start_slot=%d',
    [AColl.Root, BoolToStr(ADrill, 'yes', 'no'), n, AStartSlot]));

  if n = 0 then
  begin
    { 没有到期元素：仍然显示面板（原版也会进学习状态，只是队列空） }
    LrnSessionActive := False;
    LrnSessionPos := -1;
    LearnShowPanels(AForm, False, False);
    LrnMsg(AForm, mtInformation, '今天没有到期的元素（没有可学习的 Item）。');
    Exit;
  end;

  { 从当前元素开始，如果它在队列里 }
  idx := LrnIndexOfSlot(LrnSessionQueue, AStartSlot);
  if idx >= 0 then
    LrnSessionPos := idx;
  AFirstSlot := LrnSessionQueue[LrnSessionPos];

  LrnSyncPanels(AForm, AColl, AFirstSlot);
  Result := True;
end;

function LearnSessionStop(AForm: TForm): Boolean;
begin
  Result := LrnSessionActive;
  LearnNote('session stop: ' + LearnSessionSummary);
  LrnSessionReset;
  LearnShowPanels(AForm, False, False);
end;

{ 前进：评分/完成之后确定下一个要显示的元素。 }
function LrnAdvance(AColl: TSMCollection; ASlot: Integer; out ANextSlot: Integer): Boolean;
var
  idx, i, count: Integer;
begin
  Result := False;
  ANextSlot := 0;
  if not LrnSessionActive then
    Exit;
  idx := LrnIndexOfSlot(LrnSessionQueue, ASlot);
  if idx >= 0 then
    LrnSessionPos := idx + 1
  else
    Inc(LrnSessionPos);

  { 跳过已经不存在/空槽的元素（只取一次元素总数，别在循环里重读整份文件） }
  count := 0;
  if AColl <> nil then
    count := Length(AColl.Elements);
  i := LrnSessionPos;
  while (i >= 0) and (i <= High(LrnSessionQueue)) do
  begin
    if (LrnSessionQueue[i] >= 1) and (LrnSessionQueue[i] <= count) then
      Break;
    Inc(i);
  end;
  LrnSessionPos := i;

  if (LrnSessionPos < 0) or (LrnSessionPos > High(LrnSessionQueue)) then
  begin
    LrnSessionPos := Length(LrnSessionQueue);
    LearnNote('session queue exhausted');
    Exit;
  end;
  ANextSlot := LrnSessionQueue[LrnSessionPos];
  Result := True;
end;

{ ═════════════════════════════════════════════════════════════ 评分 }

function LearnPreviewGrade(AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AOldInfo, ANewInfo: TSMSchedInfo; out ADescription: string): Boolean;
var
  rec, newRec: TBytes;
  err: string;
begin
  Result := False;
  ADescription := '';
  FillChar(AOldInfo, SizeOf(AOldInfo), 0);
  FillChar(ANewInfo, SizeOf(ANewInfo), 0);
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    ADescription := err;
    Exit;
  end;
  AOldInfo := ReadSchedInfo(rec);
  if not LearnApplyRealGrade(rec, ASMGrade, newRec, ADescription) then
    Exit;
  ANewInfo := ReadSchedInfo(newRec);
  Result := True;
end;

function LearnGrade(AForm: TForm; AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AResult: TLearnGradeResult): Boolean;
var
  rec, newRec: TBytes;
  err, desc, histPath, typeName: string;
  oldInfo, newInfo: TSMSchedInfo;
  lastRep: TDateTime;
  repNo, effGrade: Integer;
  histRow: Integer;          { LrnCommitWithHistory 返回的新 +40 值（1-based） }
begin
  FillChar(AResult, SizeOf(AResult), 0);
  AResult.Grade := ASMGrade;
  AResult.NextSlot := 0;
  Result := False;
  if (AColl = nil) or (ASlot < 1) then
  begin
    AResult.Error := '没有集合 / 没有当前元素';
    Exit;
  end;
  if (ASMGrade < LRN_BAD) or (ASMGrade > LRN_BRIGHT) then
  begin
    AResult.Error := Format('评分越界：%d', [ASMGrade]);
    Exit;
  end;

  { Drill 会话：只过不写 }
  if LrnSessionActive and LrnSessionDrillMode then
  begin
    AResult.OK := True;
    AResult.Wrote := False;
    AResult.Description := Format('drill: %s 不落盘', [SMGradeName(ASMGrade)]);
    LearnNote(Format('drill slot=%d %s (no write)', [ASlot, SMGradeName(ASMGrade)]));
    Inc(LrnSessionReviewed);
    LrnAdvance(AColl, ASlot, AResult.NextSlot);
    Result := True;
    Exit;
  end;

  { 1) 读记录（撤销快照 + 元素类型都从这里来） }
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AResult.Error := err;
    LrnMsg(AForm, mtError, '读不到元素记录：' + err);
    Exit;
  end;
  LrnUndoSlot := ASlot;
  LrnUndoRec := Copy(rec, 0, Length(rec));
  LrnUndoGrade := ASMGrade;
  LrnUndoTime := Now;
  typeName := TypeNameOf(rec[0]);

  { Topic 没有 5 档评分（原版学习条只有 Next repetition / Cancel / Done），
    重复一律写 grade=5。误点 5 档按钮/数字键时按原版语义折算成 5。 }
  effGrade := ASMGrade;
  if rec[0] = SM_TYPE_TOPIC then
  begin
    effGrade := LRN_TOPIC_GRADE;
    if effGrade <> ASMGrade then
      LearnNote(Format('grade slot=%d 是 Topic：评分 %d 折算成原版 grade %d',
        [ASlot, ASMGrade, effGrade]));
  end;
  AResult.Grade := effGrade;

  lastRep := 0;
  repNo := 0;
  if LrnLastReps = nil then
    LrnLastReps := BuildLastRepMap(AColl);
  if not LastRepOf(LrnLastReps, ASlot, lastRep, repNo) then
    lastRep := 0;

  { 2) 调度计算 -> 两阶段落盘（只换这一条 118 字节记录）。
     Topic 和 Item 是**两套独立算法**，绝不能互相套用：
       Topic：new = Round(old×AF) + J、AF 锚点 1.01，历史一律 grade=5
              -> LearnRepeatTopic（公式在 smrealfactor，34 项测试对照报告 §3.2）
       Item ：new = ceil(old×AF)、AF 锚点 1.2、五档评分
              -> LearnApplyRealGrade（smitem.ScheduleNext，实测 1e-9）
     Topic 的历史记录与 +40 由 LearnRepeatTopic 一次提交写完，所以下面第 3 步的
     Item 历史追加**只给 Item 走**，否则 Topic 会多出一条历史。 }
  oldInfo := ReadSchedInfo(rec);
  if rec[0] = SM_TYPE_TOPIC then
  begin
    if not LearnRepeatTopic(AColl, ASlot, newInfo, desc) then
    begin
      AResult.Error := desc;
      AResult.Description := desc;
      LrnMsg(AForm, mtError, 'Topic 重复失败：' + desc);
      Exit;
    end;
  end
  else
  begin
    LrnEnsureAlg17(AColl.Root);
    if not LearnApplyRealGrade(rec, effGrade, newRec, desc) then
    begin
      AResult.Error := desc;
      AResult.Description := desc;
      LrnMsg(AForm, mtError, '调度失败：' + desc);
      Exit;
    end;
    newInfo := ReadSchedInfo(newRec);

    { 3) 重复历史
          2026-12-02：Item 路径也改走 LrnCommitWithHistory ——
          原来的 CommitElementRec + AppendHistoryRecord 两步里，
          AppendHistoryRecord **从不写 +40**（agent-29 发现），
          导致 Item 每次评分后 +40 都是陈旧的。
          LrnCommitWithHistory 把「ElementInfo 换这条记录（含 +40）」
          和「RepetitionHistory 追加一条」放进同一次两阶段提交。 }
    if LrnCommitWithHistory(AColl, ASlot, newRec, newInfo.Reps, effGrade,
      histRow, err, rec) then
      LearnNote(Format('  RepetitionHistory.dat += id=%d rep=%d SMgrade=%d when=%s ' +
        '(+40 -> %d)',
        [ASlot, newInfo.Reps, effGrade,
         FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), histRow]))
    else
    begin
      AResult.Error := err;
      AResult.Description := desc;
      LrnMsg(AForm, mtError, '写重复历史失败：' + err);
      Exit;
    end;
  end;

  AResult.OldInfo := oldInfo;
  AResult.NewInfo := newInfo;
  AResult.Description := desc;
  AResult.Wrote := True;

  LearnNote(Format('grade slot=%d %s %s(%d) last=%s | %s',
    [ASlot, typeName, LrnGradeNameOf(effGrade), effGrade, LrnDateText(lastRep), desc]));
  LearnNote(Format('  ElementInfo.dat slot=%d: reps %d->%d interval %.4g->%.4g d ' +
    'AF %.9g->%.9g ratio %.6g',
    [ASlot, oldInfo.Reps, newInfo.Reps, oldInfo.Interval, newInfo.Interval,
     oldInfo.AF, newInfo.AF, newInfo.Ratio]));

  { 当天 history\YYYY\MM\*.sub（Topic / Item 都写：这是原版「上次复习 = 今天」的
    来源之一，与 RepetitionHistory.dat 不是同一个文件） }
  if AppendDayHistoryEntry(AColl, ASlot, Now, histPath, err) then
    LearnNote('  day sub += ' + histPath)
  else
    LearnNote('  day sub skipped: ' + err);

  { 内存里的索引同步，下一次评分/刷新用新值 }
  LrnLastReps := nil;

  Inc(LrnSessionReviewed);
  AResult.OK := True;
  AResult.NextSlot := 0;
  if LrnSessionActive then
    LrnAdvance(AColl, ASlot, AResult.NextSlot);
  Result := True;

  if AForm <> nil then
  begin
    LearnRefresh(AForm, AColl, ASlot);
    LrnSyncPanels(AForm, AColl, AResult.NextSlot);
  end;
end;

{ ═══════════════════════════════════════════ Done / Stop / 强制重复 }

{ Topic 的「Done」（原版 Ctrl+Shift+Enter 的语义）：
    +12 reps = 0、+16 interval = 0、+34 倍率 = 0（6 个 0 字节），
    阅读点清空（compon.dat 该组参数块 +24/+28/+30/+35 归 0），
    追加一条 grade=5 的 RepetitionHistory，priority.sub 挪到最后。
  证据：TOPIC_SCHEDULING_REPORT.md、SCHEDULING_ENGINE_LEDGER.md 第六节。
  未做（见报告 TODO）：原版还会清空子元素的正文。 }
function LrnClearTopicReadPoint(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;
var
  rec, comp: TBytes;
  err, path: string;
  grp: TSMComponentGroup;
  pos, base: Integer;
begin
  Result := False;
  AMsg := '';
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  pos := LrnGetI32(rec, 6);              { +6 componPos }
  if pos < 0 then
  begin
    AMsg := '没有组件组';
    Exit(True);
  end;
  path := IncludeTrailingPathDelimiter(AColl.Root) + 'info' + PathDelim +
    'compon.dat';
  if not ReadWholeFile(path, comp) then
  begin
    AMsg := '读不到 info\compon.dat';
    Exit;
  end;
  if not ParseGroup(comp, pos, grp) then
  begin
    AMsg := Format('componPos %d 处的组件组解析失败', [pos]);
    Exit(True);
  end;
  if (grp.ReadPointComponent = 0) and (grp.ReadPointStart = 0) and
     (grp.ReadPointLength = 0) and (grp.ReadPointScrollTop = 0) then
  begin
    AMsg := '阅读点本来就是空的';
    Exit(True);
  end;
  base := pos + 11;                      { 参数块在组头 11 字节之后 }
  if base + RP_SCROLL + 3 > High(comp) then
  begin
    AMsg := '参数块越界（compon.dat 太短）';
    Exit;
  end;
  FillChar(comp[base + RP_START], 4, 0);
  FillChar(comp[base + RP_LENGTH], 2, 0);
  comp[base + RP_COMPONENT] := 0;
  FillChar(comp[base + RP_SCROLL], 4, 0);
  if not CommitOneFile(path, comp, err) then
  begin
    AMsg := '写 compon.dat 失败：' + err;
    Exit;
  end;
  AMsg := Format('阅读点已清空（原 component=%d start=%d len=%d）',
    [grp.ReadPointComponent, grp.ReadPointStart, grp.ReadPointLength]);
  Result := True;
end;

function LrnTopicDone(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;
var
  rec, oldRec: TBytes;
  info: TSMSchedInfo;
  err, rp: string;
  oldReps, oldIv, npos, pos, total, histIndex: Integer;
  dIdx: Integer;
  afBytes: TBytes;
begin
  Result := False;
  AMsg := '';
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  info := ReadSchedInfo(rec);
  oldReps := info.Reps;
  oldIv := Round(info.Interval);
  { 派生缓存（P4/P7）要的「旧到期日」从这里来；必须在改写前留一份 }
  oldRec := Copy(rec, 0, Length(rec));
  { AF 必须逐字节不动 —— 先把 +28..+33 的原字节留住。不能只靠
    WriteSchedInfo：它会把 AF 夹进 Item 的 [1.2, 6.0]，Topic 的 1.181475
    会被悄悄改成 1.2（实测 Done 后 AF 仍是 1.181475）。 }
  afBytes := Copy(rec, SM_AF_OFFSET, SM_NUM_SIZE);
  { +12 / +16 清 0；+34 另外显式写成 6 个 0（WriteSchedInfo 在 interval=0 时
    会写 EncodeAF(1.0)，那不是「清空」）。 }
  info.Reps := 0;
  info.Interval := 0;
  try
    rec := WriteSchedInfo(rec, info);
    LrnClearRatio(rec);
    LrnPut6(rec, SM_AF_OFFSET, afBytes);
    { P9：Done 的退役标记（2026-12-03 实测：原版 Done 后 `+1` 从 1 变 2）。
      这是「重建队列时 Done 过的文章不再出现」的判据
      （另一重是 repetitions.dat[slot-1] = 0，由 LrnCommitWithHistory 同事务写入）。

      `+18` 是**上次重复的日序号**，不是动作码 —— 见 LRN_TOPIC_ACTION 旁的说明。
      这里按不变量写 `dayIndex(+20)`；Done 不改 +20，所以它通常保持原值。 }
    rec[LRN_EI_STATUS] := LRN_STATUS_RETIRED;
    { 注意两套约定不同：
      · smderived.DerivedDayIndexOf 与 workload.dat 是 **0 基**（第 0 天 = 首日）
      · 元素记录 `+18` 是 **1 基**（首日 = 1；EXTEST 的 10 个活元素上逐一对上）
      所以这里要 +1。 }
    dIdx := smderived.DerivedDayIndexOf(AColl, info.Created) + 1;
    if dIdx > 0 then
    begin
      rec[LRN_EI_ACTION] := Byte(dIdx and $FF);
      rec[LRN_EI_ACTION + 1] := Byte((dIdx shr 8) and $FF);
    end;
  except
    on E: Exception do
    begin
      AMsg := '调度字段清空失败：' + E.Message;
      Exit;
    end;
  end;
  { 原版 Done 也追加一条 grade=5 的历史，并把 +40 指向它 —— 两个文件同一次提交 }
  if not LrnCommitWithHistory(AColl, ASlot, rec, oldReps + 1, LRN_TOPIC_GRADE,
    histIndex, err, oldRec) then
  begin
    AMsg := '写盘失败：' + err;
    Exit;
  end;
  LearnNote(Format('  done: RepetitionHistory.dat += id=%d row=%d rep=%d grade=%d',
    [ASlot, histIndex, oldReps + 1, LRN_TOPIC_GRADE]));
  LrnClearTopicReadPoint(AColl, ASlot, rp);
  { priority 挪到最后 }
  pos := 0;
  total := 0;
  if ReadQueue(AColl.Root, LrnActsQueue) then
  begin
    total := Length(LrnActsQueue);
    pos := QueuePositionOf(LrnActsQueue, ASlot);
  end;
  if (pos > 0) and (pos < total) then
  begin
    if LearnPriorityStep(AColl, ASlot, total - pos, npos, err) then
      AMsg := Format('reps %d->0、interval %d->0、倍率清零；%s；priority %d->%d/%d',
        [oldReps, oldIv, rp, pos, npos, total])
    else
      AMsg := Format('reps %d->0、interval %d->0；%s；priority 未改（%s）',
        [oldReps, oldIv, rp, err]);
  end
  else
    AMsg := Format('reps %d->0、interval %d->0、倍率清零；%s',
      [oldReps, oldIv, rp]);
  LrnLastReps := nil;
  Result := True;
end;

function LearnDone(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  out ANextSlot: Integer): Boolean;
var
  rec: TBytes;
  err, msg: string;
  isTopic: Boolean;
begin
  ANextSlot := 0;
  Result := False;
  if AColl = nil then
    Exit;
  isTopic := False;
  if ASlot >= 1 then
    if ReadElementRec(AColl.Root, ASlot, rec, err) then
      isTopic := rec[0] = SM_TYPE_TOPIC;
  if isTopic then
  begin
    { 原版 Topic 的 Done 会把调度字段清空（Item 的 Done 不动调度） }
    if not LrnTopicDone(AColl, ASlot, msg) then
    begin
      LrnMsg(AForm, mtError, 'Done 失败：' + msg);
      Exit;
    end;
    LearnNote(Format('done(topic) slot=%d: %s', [ASlot, msg]));
  end
  else
    LearnNote(Format('done slot=%d (完成当前元素，不评分)', [ASlot]));
  Inc(LrnSessionReviewed);
  Result := True;
  if LrnSessionActive then
    LrnAdvance(AColl, ASlot, ANextSlot);
  if AForm <> nil then
    LrnSyncPanels(AForm, AColl, ANextSlot);
end;

function LearnStop(AForm: TForm): Boolean;
begin
  Result := LearnSessionStop(AForm);
  LearnNote('stop: 学习会话结束');
end;

function LearnForceRepetition(AForm: TForm; AColl: TSMCollection;
  ASlot: Integer; out ANewInfo: TSMSchedInfo; out AMsg: string): Boolean;
var
  res: TLearnGradeResult;
begin
  Result := False;
  AMsg := '';
  FillChar(ANewInfo, SizeOf(ANewInfo), 0);
  { 原版「Execute repetition」不带评分，只是把元素当成今天复习过重新排期。
    真实算法必须有档位：Item 取中性的 Good（不奖励也不惩罚 A-Factor），
    Topic 由 LearnGrade 内部折算成原版 grade 5（只有 Next repetition）。 }
  if not LearnGrade(nil, AColl, ASlot, LRN_REPEAT_GRADE, res) then
  begin
    AMsg := res.Error;
    LrnMsg(AForm, mtError, '强制重复失败：' + res.Error);
    Exit;
  end;
  ANewInfo := res.NewInfo;
  Result := True;
  AMsg := Format('已按「执行重复」重排：interval %.4g -> %.4g 天，AF %.9g -> %.9g（grade %d）',
    [res.OldInfo.Interval, res.NewInfo.Interval, res.OldInfo.AF, res.NewInfo.AF,
     res.Grade]);
  LearnNote('force-repetition slot=' + IntToStr(ASlot) + ': ' + res.Description);
  LearnRefresh(AForm, AColl, ASlot);
end;

{ ══════════════════════════════════════════════════ 下次复习日期 / 间隔 }

function LearnSetInterval(AColl: TSMCollection; ASlot: Integer; ADays: Double;
  out AMsg: string): Boolean;
var
  rec: TBytes;
  info: TSMSchedInfo;
  err: string;
begin
  Result := False;
  AMsg := '';
  if (AColl = nil) or (ASlot < 1) then
  begin
    AMsg := '没有集合 / 没有当前元素';
    Exit;
  end;
  if ADays < 0 then
    ADays := 0;
  if ADays > 36500 then
    ADays := 36500;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  info := ReadSchedInfo(rec);
  info.Interval := ADays;
  try
    rec := WriteSchedInfo(rec, info);
  except
    on E: Exception do
    begin
      AMsg := E.Message;
      Exit;
    end;
  end;
  if not CommitElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  AMsg := Format('interval = %.4g 天', [ADays]);
  LearnNote(Format('set-interval slot=%d -> %.4g d (%s)', [ASlot, ADays, AMsg]));
  Result := True;
end;

{ interval 天数对话框：一个 TSpinEdit + 实时显示换算出来的下次复习日期。
  记录里没有「下次复习日期」字段，所以唯一能写的量就是 interval（smsched 单元头）。 }
function LrnAskInterval(AColl: TSMCollection; ASlot: Integer;
  ACurrent: Double; out AValue: Integer): Boolean;
var
  f: TForm;
  lbl, dlbl: TLabel;
  sp: TSpinEdit;
  ok, cancel: TButton;
  st: TLearnPanelState;
  lastRep: TDateTime;
begin
  Result := False;
  AValue := Round(ACurrent);
  if AValue < 0 then
    AValue := 0;
  lastRep := 0;
  st.Valid := False;
  if (AColl <> nil) and (ASlot > 0) then
    LearnStateOf(AColl, ASlot, st);
  if st.Valid then
    lastRep := st.LastReview;

  f := TForm.CreateNew(nil);
  try
    f.Caption := 'Next repetition';
    f.Position := poScreenCenter;
    f.BorderStyle := bsDialog;
    f.ClientWidth := 380;
    f.ClientHeight := 150;
    f.Font.Name := 'Segoe UI';
    f.Font.Size := 9;

    lbl := TLabel.Create(f);
    lbl.Parent := f;
    lbl.Left := 16;
    lbl.Top := 14;
    lbl.Width := 340;
    lbl.Caption := 'Interval [days]:';
    lbl.Name := 'IntervalCaption';

    sp := TSpinEdit.Create(f);
    sp.Parent := f;
    sp.Left := 16;
    sp.Top := 36;
    sp.Width := 110;
    sp.MinValue := 0;
    sp.MaxValue := 36500;
    sp.Value := AValue;
    sp.Name := 'IntervalDays';

    dlbl := TLabel.Create(f);
    dlbl.Parent := f;
    dlbl.Left := 16;
    dlbl.Top := 68;
    dlbl.Width := 340;
    dlbl.Name := 'NextDate';
    if lastRep > 0 then
      dlbl.Caption := 'Next repetition: ' + LrnDateText(lastRep + sp.Value) +
        '  (last review ' + LrnDateText(lastRep) + ')'
    else
      dlbl.Caption := 'Next repetition: ' + LrnDateText(Now + sp.Value) +
        '  (no repetition history, counted from today)';

    ok := TButton.Create(f);
    ok.Parent := f;
    ok.Caption := 'OK';
    ok.Left := 176;
    ok.Top := 108;
    ok.Width := 84;
    ok.Height := 28;
    ok.ModalResult := mrOk;
    ok.Default := True;
    ok.Name := 'OKBtn';

    cancel := TButton.Create(f);
    cancel.Parent := f;
    cancel.Caption := 'Cancel';
    cancel.Left := 270;
    cancel.Top := 108;
    cancel.Width := 84;
    cancel.Height := 28;
    cancel.ModalResult := mrCancel;
    cancel.Cancel := True;
    cancel.Name := 'CancelBtn';

    LearnNote(Format('next-rep dialog slot=%d interval=%d last=%s', [ASlot, sp.Value,
      LrnDateText(lastRep)]));
    if f.ShowModal <> mrOk then
      Exit;
    AValue := sp.Value;
    Result := True;
  finally
    f.Free;
  end;
end;

function LearnReschedule(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  out ANewInterval: Double): Boolean;
var
  st: TLearnPanelState;
  days: Integer;
  msg: string;
begin
  Result := False;
  ANewInterval := 0;
  if (AColl = nil) or (ASlot < 1) then
  begin
    LrnMsg(AForm, mtWarning, '请先打开一个集合 / 选中一个元素');
    Exit;
  end;
  st.Valid := False;
  LearnStateOf(AColl, ASlot, st);
  if not st.Valid then
  begin
    LrnMsg(AForm, mtWarning, '读不到当前元素的调度字段');
    Exit;
  end;
  if LrnSilent or (AForm = nil) then
  begin
    { 无 UI / 静默模式：只显示不修改 }
    LearnNote(Format('reschedule slot=%d 只读：interval=%.4g next=%s', [ASlot,
      st.Interval, LrnDateText(st.NextReview)]));
    Exit;
  end;
  if not LrnAskInterval(AColl, ASlot, st.Interval, days) then
  begin
    LearnNote('reschedule cancelled');
    Exit;
  end;
  if not LearnSetInterval(AColl, ASlot, days, msg) then
  begin
    LrnMsg(AForm, mtError, '改间隔失败：' + msg);
    Exit;
  end;
  ANewInterval := days;
  LearnRefresh(AForm, AColl, ASlot);
  LrnMsg(AForm, mtInformation, Format('下次复习 = 最后一次复习 + %d 天 = %s', [days,
    LrnDateText(st.LastReview + days)]));
  Result := True;
end;

function LearnSetForgettingIndex(AColl: TSMCollection; ASlot: Integer;
  AFI: Integer; out AMsg: string): Boolean;
var
  rec: TBytes;
  err: string;
begin
  Result := False;
  AMsg := '';
  if (AColl = nil) or (ASlot < 1) then
  begin
    AMsg := '没有集合 / 没有当前元素';
    Exit;
  end;
  if AFI < 0 then
    AFI := 0;
  if AFI > 100 then
    AFI := 100;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  { +48 是**单字节** Forgetting index（原版默认 10）。
    不能用 PutI32：它会连 +49..+51 一起写成 0，而 +49/+53 是原版 Reschedule
    置位的「改期标志」（基线提交 cd66eaf 修的就是这个：按 u32 读会得到 266）。
    SetFIInRecord 只改 +48 一个字节，其余原样。 }
  rec := SetFIInRecord(rec, AFI);
  if not CommitElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  AMsg := Format('Forgetting index = %d', [AFI]);
  LearnNote(Format('set-fi slot=%d -> %d', [ASlot, AFI]));
  Result := True;
end;

{ ══════════════════════════════════════════════════════════ 优先级 }

function LearnPriorityOf(AColl: TSMCollection; ASlot: Integer;
  out APosition, ATotal: Integer; out APercent: Double): Boolean;
var
  ids: TIntArray;
begin
  Result := False;
  APosition := 0;
  ATotal := 0;
  APercent := 0;
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  if not ReadQueue(AColl.Root, ids) then
    Exit;
  ATotal := Length(ids);
  APosition := QueuePositionOf(ids, ASlot);
  if APosition > 0 then
    APercent := QueuePercentOfPosition(APosition, ATotal);
  Result := True;
end;

function LearnPriorityStep(AColl: TSMCollection; ASlot, ADelta: Integer;
  out ANewPosition: Integer; out AMsg: string): Boolean;
var
  ids, newIds: TIntArray;
  pos, target: Integer;
  err: string;
begin
  Result := False;
  ANewPosition := 0;
  AMsg := '';
  if (AColl = nil) or (ASlot < 1) then
  begin
    AMsg := '没有集合 / 没有当前元素';
    Exit;
  end;
  if not ReadQueue(AColl.Root, ids) then
  begin
    AMsg := '读不到 priority.sub';
    Exit;
  end;
  pos := QueuePositionOf(ids, ASlot);
  if pos <= 0 then
  begin
    AMsg := Format('元素 %d 不在 priority.sub 队列里', [ASlot]);
    Exit;
  end;
  target := pos + ADelta;
  if target < 1 then
    target := 1;
  if target > Length(ids) then
    target := Length(ids);
  if target = pos then
  begin
    if ADelta < 0 then
      AMsg := Format('已经在队首（位置 %d / %d）', [pos, Length(ids)])
    else
      AMsg := Format('已经在队尾（位置 %d / %d）', [pos, Length(ids)]);
    ANewPosition := pos;
    Exit;
  end;
  if not QueueMove(ids, ASlot, target, newIds) then
  begin
    AMsg := 'QueueMove 失败';
    Exit;
  end;
  if not WriteQueue(AColl.Root, newIds, err) then
  begin
    AMsg := err;
    Exit;
  end;
  ANewPosition := target;
  AMsg := Format('优先级 %d -> %d（共 %d）', [pos, target, Length(newIds)]);
  LearnNote(Format('priority slot=%d %d -> %d', [ASlot, pos, target]));
  Result := True;
end;

{ ════════════════════════════════════════════════ 结果展示对话框 }

procedure LrnShowText(AForm: TForm; const ACaption, AText: string);
var
  f: TForm;
  m: TMemo;
  b: TButton;
begin
  LearnNote('[' + ACaption + '] ' + StringReplace(AText, LineEnding, ' | ', [rfReplaceAll]));
  if LrnSilent or (AForm = nil) then
    Exit;
  f := TForm.CreateNew(nil);
  try
    f.Caption := ACaption;
    f.Position := poScreenCenter;
    f.ClientWidth := 620;
    f.ClientHeight := 380;
    f.Font.Name := 'Segoe UI';
    f.Font.Size := 9;
    m := TMemo.Create(f);
    m.Parent := f;
    m.Left := 8;
    m.Top := 8;
    m.Width := 604;
    m.Height := 324;
    m.ScrollBars := ssBoth;
    m.ReadOnly := True;
    m.WordWrap := False;
    m.Name := 'LearnText';
    m.Text := AText;
    b := TButton.Create(f);
    b.Parent := f;
    b.Caption := 'OK';
    b.Left := 528;
    b.Top := 340;
    b.Width := 84;
    b.Height := 28;
    b.ModalResult := mrOk;
    b.Default := True;
    b.Cancel := True;
    b.Name := 'OKBtn';
    f.ShowModal;
  finally
    f.Free;
  end;
end;

{ ══════════════════════════════════════════════ 学习菜单各动作实现 }

function LrnOpenDlg(const AClassName, ARoot: string; AElementId: Integer): Boolean;
begin
  SetParamTarget(ARoot, AElementId);
  Result := OpenRebuiltForm(AClassName);
end;

{ Forget / Reset：把调度字段清空、元素回到「没学过」。
  实测（TOPIC_INTERVAL_RULE.md §7、REMEMBER_SCHEDULE_QUEUE.md §3.2）：
      reps -> 0、interval -> 0、ratio(+34) -> 0（六字节全 0）
      **AF(+28) 逐字节不变**
      追加一条 RepetitionHistory，并把 +40 指向新行
  与 Done 的区别（§7 末尾）：Done 还会清阅读点、删后代正文、priority 挪最后。 }
function LrnResetSchedule(AColl: TSMCollection; ASlot: Integer; out AMsg: string): Boolean;
var
  rec, oldRec: TBytes;
  info: TSMSchedInfo;
  err: string;
  oldReps, histIndex: Integer;
  oldIv, oldAF: Double;
  afBytes: TBytes;
begin
  Result := False;
  AMsg := '';
  if (AColl = nil) or (ASlot < 1) then
  begin
    AMsg := '没有集合 / 没有当前元素';
    Exit;
  end;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  info := ReadSchedInfo(rec);
  oldReps := info.Reps;
  oldIv := info.Interval;
  oldAF := info.AF;
  { 派生缓存要的「旧到期日」= 旧 +20 + 旧 interval；改写前留一份 }
  oldRec := Copy(rec, 0, Length(rec));
  { AF 要逐字节不动：先留住原字节，WriteSchedInfo 之后写回去
    （它会把 AF 夹进 Item 的 [1.2, 6.0]，Topic 的 1.181475 会被改成 1.2） }
  afBytes := Copy(rec, SM_AF_OFFSET, SM_NUM_SIZE);
  info.Reps := 0;
  info.Interval := 0;
  try
    rec := WriteSchedInfo(rec, info);
    LrnClearRatio(rec);                    { +34 -> EncodeAF(0.0) = 六个 0 字节 }
    LrnPut6(rec, SM_AF_OFFSET, afBytes);   { +28..+33 原样 }
  except
    on E: Exception do
    begin
      AMsg := '调度字段清空失败：' + E.Message;
      Exit;
    end;
  end;
  { 追加一条历史（grade=5，与 Repeat/Done 同一口径）+ 更新 +40，一次提交 }
  if not LrnCommitWithHistory(AColl, ASlot, rec, oldReps + 1, LRN_TOPIC_GRADE,
    histIndex, err, oldRec) then
  begin
    AMsg := err;
    Exit;
  end;
  AMsg := Format('调度已清空（原 reps=%d interval=%.4g，AF %.9g 保持；历史 +1 条 #%d）',
    [oldReps, oldIv, oldAF, histIndex]);
  LearnNote(Format('reset-schedule slot=%d (was reps=%d iv=%.4g AF=%.9g, ' +
    'history row %d)', [ASlot, oldReps, oldIv, oldAF, histIndex]));
  LrnLastReps := nil;
  Result := True;
end;

{ Dismiss：保留元素但不让它今天再出现。记录里没有「下次复习日期」，
  所以把 interval 调到「最后一次复习到今天的天数 + 1」，于是 due > 今天。 }
function LrnDismiss(AColl: TSMCollection; ASlot: Integer; out AMsg: string): Boolean;
var
  rec: TBytes;
  info: TSMSchedInfo;
  err: string;
  lastRep: TDateTime;
  need: Double;
begin
  Result := False;
  AMsg := '';
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  info := ReadSchedInfo(rec);
  lastRep := LrnLastReviewOf(AColl, ASlot, info);
  if lastRep > 0 then
    need := Trunc(Now) - Trunc(lastRep) + 1
  else
    need := info.Interval + 1;
  if need < info.Interval then
    need := info.Interval;
  info.Interval := need;
  rec := WriteSchedInfo(rec, info);
  if not CommitElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  AMsg := Format('已 Dismiss：interval %.4g -> %.4g 天（下次 %s）',
    [info.Interval, need, LrnDateText(lastRep + need)]);
  LearnNote(Format('dismiss slot=%d interval->%.4g', [ASlot, need]));
  Result := True;
end;

{ Remember：把元素标成「已记住」并排进学习队列 —— reps 至少 1、interval 至少
  1 天。reps > 0 才是原版眼里的「已学过」，所以这两个字段要一起写。 }
function LrnMarkRemembered(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;
var
  rec: TBytes;
  info: TSMSchedInfo;
  err: string;
  wasReps: Integer;
  wasIv: Double;
begin
  Result := False;
  AMsg := '';
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  info := ReadSchedInfo(rec);
  wasReps := info.Reps;
  wasIv := info.Interval;
  if info.Reps < 1 then
    info.Reps := 1;
  if info.Interval < 1.0 then
    info.Interval := 1.0;
  rec := WriteSchedInfo(rec, info);
  if not CommitElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  AMsg := Format('Remember：reps %d->%d、interval %.4g->%.4g 天',
    [wasReps, info.Reps, wasIv, info.Interval]);
  LearnNote(Format('remember slot=%d reps=%d interval=%.4g', [ASlot, info.Reps,
    info.Interval]));
  Result := True;
end;

{ Undo repetition：把最近一次评分前的 118 字节记录写回去，并把
  RepetitionHistory 里该元素最后一条删掉。只支持撤销本进程里的最后一次。 }
function LrnTruncateHistory(AColl: TSMCollection; ASlot: Integer; out AMsg: string): Boolean;
var
  path, err: string;
  data, keep: TBytes;
  n, i, found, off: Integer;
  files: TSMFileWrites;
  id: Integer;
begin
  Result := False;
  AMsg := '';
  path := PathElementInfo(AColl.Root);
  path := ExtractFileDir(path) + PathDelim + 'RepetitionHistory.dat';
  if not ReadWholeFile(path, data) then
  begin
    AMsg := '读不到 RepetitionHistory.dat';
    Exit;
  end;
  if (Length(data) mod SM_HISTORY_SIZE) <> 0 then
  begin
    AMsg := 'RepetitionHistory.dat 长度不是 39 的整数倍';
    Exit;
  end;
  n := Length(data) div SM_HISTORY_SIZE;
  found := -1;
  for i := n - 1 downto 0 do
  begin
    off := i * SM_HISTORY_SIZE;
    Move(data[off], id, 4);
    if id = ASlot then
    begin
      found := i;
      Break;
    end;
  end;
  if found < 0 then
  begin
    AMsg := '该元素没有重复历史记录';
    Exit;
  end;
  SetLength(keep, found * SM_HISTORY_SIZE);
  if found > 0 then
    Move(data[0], keep[0], found * SM_HISTORY_SIZE);
  SetLength(files, 1);
  files[0].Path := path;
  files[0].Data := keep;
  if not CommitFiles(files, err) then
  begin
    AMsg := err;
    Exit;
  end;
  AMsg := Format('已删除第 %d 条历史记录（元素 %d）', [found + 1, ASlot]);
  LearnNote(Format('truncate-history slot=%d removed record #%d', [ASlot, found + 1]));
  Result := True;
end;

function LrnShowHistory(AColl: TSMCollection; ASlot: Integer): string;
var
  reps: TSMRepetitions;
  i, n: Integer;
begin
  n := 0;
  Result := 'Element ' + IntToStr(ASlot) + ' - repetition history' + LineEnding + LineEnding;
  Result := Result + '  idx  rep   when                  SM grade  marker' + LineEnding;
  reps := AColl.RepetitionHistory;
  for i := 0 to High(reps) do
    if reps[i].ElementId = ASlot then
    begin
      Inc(n);
      Result := Result + Format('  %-4d %-5d %s  %-9d 0x%.4x%s',
        [i + 1, reps[i].Rep,
         FormatDateTime('yyyy-mm-dd hh:nn:ss', reps[i].When),
         reps[i].Grade, reps[i].Marker, LineEnding]);
    end;
  if n = 0 then
    Result := Result + '  (no record for this element)' + LineEnding;
  Result := Result + LineEnding + Format('%d record(s) for element %d.', [n, ASlot]);
end;

function LearnAction(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  const AAction: string; out ANextSlot: Integer): Boolean;
var
  act: string;
  msg, fn, fullFn, d, err: string;
  newInfo, num: TSMSchedInfo;
  npos, total, pos: Integer;
  st: TLearnPanelState;
  dlgRoot: string;
  t: TStringList;
  rec, cur, nxt: TBytes;
  i, k: Integer;
  sText: string;
  days: Double;
begin
  Result := False;
  ANextSlot := 0;
  act := LowerCase(Trim(AAction));
  if (AColl = nil) and (act <> LRN_ACT_HELP) then
  begin
    LrnMsg(AForm, mtWarning, '请先打开一个集合');
    Exit;
  end;
  if (ASlot < 1) and (act <> LRN_ACT_HELP) and (act <> LRN_ACT_DRILL) then
  begin
    LrnMsg(AForm, mtWarning, '没有当前元素');
    Exit;
  end;
  dlgRoot := '';
  if AColl <> nil then
    dlgRoot := AColl.Root;

  if act = LRN_ACT_REPEAT then
    Exit(LearnForceRepetition(AForm, AColl, ASlot, newInfo, msg));

  if act = LRN_ACT_RESCHEDULE then
  begin
    days := 0;
    Exit(LearnReschedule(AForm, AColl, ASlot, days));
  end;

  if act = LRN_ACT_LATER_TODAY then
  begin
    { 「Later today」= 把元素挪到优先级队列末尾（今天最后再出现）。
      顺序就是优先队列，所以这是数据层能精确表达的语义。 }
    if not ReadQueue(dlgRoot, LrnActsQueue) then
    begin
      LrnMsg(AForm, mtInformation, '读不到 priority.sub，无法改队列顺序');
      Exit;
    end;
    total := Length(LrnActsQueue);
    pos := QueuePositionOf(LrnActsQueue, ASlot);
    if pos <= 0 then
    begin
      LrnMsg(AForm, mtInformation,
        Format('元素 %d 不在 priority.sub 队列里，无法移到后面', [ASlot]));
      Exit;
    end;
    if pos = total then
    begin
      LrnMsg(AForm, mtInformation, Format('已经在队尾（位置 %d / %d）', [pos, total]));
      Exit(True);
    end;
    if not LearnPriorityStep(AColl, ASlot, total - pos, npos, msg) then
    begin
      LrnMsg(AForm, mtInformation, msg);
      Exit;
    end;
    LearnRefresh(AForm, AColl, ASlot);
    LrnMsg(AForm, mtInformation,
      Format('已移到队列末尾（%d -> %d / %d）：今天最后再复习', [pos, npos, total]));
    Exit(True);
  end;

  if act = LRN_ACT_REMEMBER then
  begin
    if not LrnMarkRemembered(AColl, ASlot, msg) then
    begin
      LrnMsg(AForm, mtError, 'Remember 失败：' + msg);
      Exit;
    end;
    LearnRefresh(AForm, AColl, ASlot);
    LrnMsg(AForm, mtInformation, msg);
    Exit(True);
  end;

  if act = LRN_ACT_FORGET then
  begin
    if not LrnResetSchedule(AColl, ASlot, msg) then
    begin
      LrnMsg(AForm, mtError, 'Reset 失败：' + msg);
      Exit;
    end;
    LearnRefresh(AForm, AColl, ASlot);
    LrnMsg(AForm, mtInformation, 'Reset/Forget：' + msg);
    Exit(True);
  end;

  if act = LRN_ACT_DISMISS then
  begin
    if not LrnDismiss(AColl, ASlot, msg) then
    begin
      LrnMsg(AForm, mtError, 'Dismiss 失败：' + msg);
      Exit;
    end;
    LearnRefresh(AForm, AColl, ASlot);
    LrnMsg(AForm, mtInformation, msg);
    Exit(True);
  end;

  if act = LRN_ACT_DONE then
    Exit(LearnDone(AForm, AColl, ASlot, ANextSlot));

  if act = LRN_ACT_UNDO_REP then
  begin
    if (LrnUndoSlot <> ASlot) or (Length(LrnUndoRec) <> SM_ELEMENT_SIZE) then
    begin
      LrnMsg(AForm, mtInformation,
        '没有可撤销的评分：只能撤销本次运行里最近一次对当前元素的评分。');
      Exit;
    end;
    if not CommitElementRec(dlgRoot, ASlot, LrnUndoRec, msg) then
    begin
      LrnMsg(AForm, mtError, '撤销失败：' + msg);
      Exit;
    end;
    if LrnTruncateHistory(AColl, ASlot, msg) then
      LearnNote('undo: ' + msg);
    LrnUndoSlot := 0;
    LrnUndoRec := nil;
    LrnLastReps := nil;
    LearnRefresh(AForm, AColl, ASlot);
    LrnMsg(AForm, mtInformation, '已撤销最近一次评分（记录与最后一条历史都回滚）');
    Exit(True);
  end;

  if act = LRN_ACT_RESET_HIST then
  begin
    k := 0;
    while LrnTruncateHistory(AColl, ASlot, msg) do
      Inc(k);
    LrnLastReps := nil;
    LearnRefresh(AForm, AColl, ASlot);
    if k = 0 then
      LrnMsg(AForm, mtInformation, Format('元素 %d 没有重复历史记录', [ASlot]))
    else
      LrnMsg(AForm, mtInformation, Format('已删除该元素的 %d 条重复历史记录', [k]));
    Exit(k > 0);
  end;

  if act = LRN_ACT_SHOW_HIST then
  begin
    LrnShowText(AForm, 'Repetition history - element ' + IntToStr(ASlot),
      LrnShowHistory(AColl, ASlot));
    Exit(True);
  end;

  if act = LRN_ACT_MEMORY then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    sText := Format(
      'Element #%d   type = %s' + LineEnding + LineEnding +
      'Repetitions (+12)      : %d' + LineEnding +
      'Lapses (from history)  : %d' + LineEnding +
      'Interval    (+16)      : %.4g days' + LineEnding +
      'Ratio       (+34)      : %.6g  (last new/old)' + LineEnding +
      'A-Factor    (+28)      : %.9g   (display D = %.3f)' + LineEnding +
      'Forgetting index (+48) : %d%%' + LineEnding +
      'Last review            : %s' + LineEnding +
      'Next review (last+int) : %s' + LineEnding + LineEnding +
      'Stability S (nominal)  : %.4g days    (interval / kFI)' + LineEnding +
      'Retrievability R (nom.) : %.1f%%   (0.9^(elapsed/S))' + LineEnding + LineEnding +
      'Priority position      : %d / %d   (%.1f%%)',
      [ASlot, TypeNameOf(st.ElementType), st.Reps, st.Lapses, st.Interval,
       st.Ratio, st.AF, AFToDifficulty(st.AF), st.ForgettingIndex,
       LrnDateText(st.LastReview), LrnDateText(st.NextReview),
       st.Stability, st.Retrievability * 100.0,
       st.PriorityPosition, st.PriorityTotal, st.PriorityPercent]);
    LrnShowText(AForm, 'Memory status - element ' + IntToStr(ASlot), sText);
    Exit(True);
  end;

  if act = LRN_ACT_LOCATE then
  begin
    { 提取物 = contents.dat 里当前元素的直接子元素（Extract/Cloze 都把新元素
      挂成子元素）。列出并跳到第一个。 }
    Result := False;
    t := TStringList.Create;
    try
      st.Valid := LearnStateOf(AColl, ASlot, st);
      k := 0;
      t.Text := '';
      for i := 1 to Length(AColl.Contents) do
        if AColl.Contents[i - 1].Parent = ASlot then
        begin
          Inc(k);
          t.Add(Format('  #%d  slot %d  type %s', [k, i,
            TypeNameOf(AColl.Elements[i - 1].ElementType)]));
          if ANextSlot = 0 then
            ANextSlot := i;
        end;
      if k = 0 then
        LrnMsg(AForm, mtInformation, Format('元素 %d 没有提取物（没有子元素）', [ASlot]))
      else
      begin
        LrnShowText(AForm, 'Extracts of element ' + IntToStr(ASlot),
          Format('元素 %d 的提取物（子元素）：' + LineEnding + LineEnding, [ASlot]) + t.Text);
        LearnNote(Format('locate-extracts slot=%d children=%d first=%d', [ASlot, k, ANextSlot]));
        Result := True;
      end;
    finally
      t.Free;
    end;
    Exit;
  end;

  if act = LRN_ACT_DRILL then
  begin
    Result := LearnSessionStart(AForm, AColl, ASlot, True, ANextSlot);
    if Result then
      LrnMsg(AForm, mtInformation, 'Drill 会话：只过不写，重复次数/间隔/AF 都不变。');
    Exit;
  end;

  if act = LRN_ACT_LEARN_BRANCH then
  begin
    { 分支学习：只在当前元素所在的子树里挑到期元素 }
    Result := LearnSessionStart(AForm, AColl, ASlot, False, ANextSlot);
    if Result then
      LearnNote(Format('learn-branch (session) first=%d', [ANextSlot]));
    Exit;
  end;

  if act = LRN_ACT_ADD_SUBSET then
  begin
    LrnMsg(AForm, mtInformation,
      'Add to subset：subset 成员文件（subsets\ 下的 .sub）还没有读写实现，' +
      '本版只接上了入口。priority.sub 与 Outstanding*.sub 已经能读，' +
      'subset 选择器属于另一组的范围。');
    Exit(False);
  end;

  if act = LRN_ACT_POSTPONE then
  begin
    { 推迟对话框已经在 uPostponeDlg 里实现（W 组），直接把目标指过去打开它 }
    if LrnOpenDlg('TPostponeDlg', dlgRoot, ASlot) then
      Exit(True);
    LrnMsg(AForm, mtError, '打不开推迟对话框（TPostponeDlg）');
    Exit;
  end;

  if act = LRN_ACT_PARAMS then
  begin
    if LrnOpenDlg('TElParamDlg', dlgRoot, ASlot) then
      Exit(True);
    LrnMsg(AForm, mtError, '打不开元素参数对话框（TElParamDlg）');
    Exit;
  end;

  if act = LRN_ACT_PRIORITY then
  begin
    Result := LrnOpenDlg('TPriorityDlg', dlgRoot, ASlot);
    if Result then
      LearnRefresh(AForm, AColl, ASlot)
    else
      LrnMsg(AForm, mtError, '打不开优先级对话框（TPriorityDlg）');
    Exit;
  end;

  if (act = LRN_ACT_PRIO_UP) or (act = LRN_ACT_PRIO_DOWN) then
  begin
    if act = LRN_ACT_PRIO_UP then
      k := -1
    else
      k := +1;
    if not LearnPriorityStep(AColl, ASlot, k, npos, msg) then
    begin
      LrnMsg(AForm, mtInformation, msg);
      Exit;
    end;
    LearnRefresh(AForm, AColl, ASlot);
    LrnMsg(AForm, mtInformation, msg);
    Exit(True);
  end;

  if act = LRN_ACT_SET_FI then
  begin
    { 记录里 +48 就是 Forgetting index（u32，原版默认 10），可以真写 }
    if LrnSilent or (AForm = nil) then
      Exit(False);
    if InputQuery('Forgetting index', 'New forgetting index [%]:', sText) then
      if TryStrToInt(Trim(sText), k) then
      begin
        if LearnSetForgettingIndex(AColl, ASlot, k, msg) then
        begin
          LrnMsg(AForm, mtInformation, msg);
          Exit(True);
        end;
        LrnMsg(AForm, mtError, msg);
      end;
    Exit;
  end;

  if act = LRN_ACT_OPTIMUM then
  begin
    { 按真实 SM-19 公式往下排 12 次「Good」，每次吃上一次算出的记录 }
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    begin
      LrnMsg(AForm, mtError, '读不到当前元素：' + err);
      Exit;
    end;
    t := TStringList.Create;
    try
      t.Add('Optimum repetition schedule (real SM-19, always grade Good = 4)');
      t.Add('');
      t.Add('  n    reps    interval(d)      AF');
      cur := Copy(rec, 0, Length(rec));
      for i := 1 to 12 do
      begin
        if not LearnApplyRealGrade(cur, LRN_GOOD, nxt, d) then
        begin
          t.Add('  stop: ' + d);
          Break;
        end;
        cur := nxt;
        num := ReadSchedInfo(cur);
        t.Add(Format('  %-4d %-7d %-16.4g %.9g', [i, num.Reps, num.Interval, num.AF]));
      end;
      t.Add('');
      t.Add('interval = ceil(old × AF);  AF = 1.2 + (AF - 1.2) × F(4)');
      LrnShowText(AForm, 'Optimum repetition schedule', t.Text);
    finally
      t.Free;
    end;
    Exit(True);
  end;

  if act = LRN_ACT_NEXT_SINC then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    begin
      LrnMsg(AForm, mtError, '读不到当前元素：' + err);
      Exit;
    end;
    sText := Format('Next repetition increase (real SM-19)' + LineEnding +
      LineEnding + 'start: reps=%d interval=%.4g d AF=%.9g' + LineEnding + LineEnding +
      '  grade  SM      interval -> new       AF -> new          F(grade)' + LineEnding,
      [st.Reps, st.Interval, st.AF]);
    for k := LRN_BAD to LRN_BRIGHT do
    begin
      if not LearnApplyRealGrade(rec, k, nxt, d) then
        Continue;
      num := ReadSchedInfo(nxt);
      sText := sText + Format(
        '  %-6s %d   %8.4g -> %-8.4g  %8.6g -> %-8.6g  %.9g' + LineEnding,
        [LrnGradeNameOf(k), k, st.Interval, num.Interval, st.AF, num.AF,
         AFGradeFactor(LrnTSMGrade(k))]);
    end;
    sText := sText + LineEnding +
      'interval'' = ceil(interval × AF); AF'' = 1.2 + (AF - 1.2) × F(grade)';
    LrnShowText(AForm, 'Stability increase', sText);
    Exit(True);
  end;

  if act = LRN_ACT_SIMULATION then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    begin
      LrnMsg(AForm, mtError, '读不到当前元素：' + err);
      Exit;
    end;
    t := TStringList.Create;
    try
      t.Add('Repetition simulation - eight consecutive Good grades (real SM-19)');
      t.Add(Format('start: reps=%d interval=%.4g d AF=%.9g',
        [st.Reps, st.Interval, st.AF]));
      cur := Copy(rec, 0, Length(rec));
      for i := 1 to 8 do
      begin
        if not LearnApplyRealGrade(cur, LRN_GOOD, nxt, d) then
          Break;
        cur := nxt;
        num := ReadSchedInfo(cur);
        t.Add(Format('  rep %-2d  reps=%-4d interval=%-10.4g AF=%.9g',
          [i, num.Reps, num.Interval, num.AF]));
      end;
      LrnShowText(AForm, 'Repetitions simulation', t.Text);
    finally
      t.Free;
    end;
    Exit(True);
  end;

  if act = LRN_ACT_DIFFICULTY then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    sText := Format(
      'Difficulty analysis (real SM-19)' + LineEnding + LineEnding +
      'A-Factor (+28)          : %.9g' + LineEnding +
      'difficulty D (display)  : %.4f   [D = 1 + (AF-1.2)/4.8*9]' + LineEnding +
      'Forgetting index (+48)  : %d%%' + LineEnding +
      'reps (+12) / interval   : %d / %.4g d' + LineEnding +
      'stability S (nominal)   : %.4g d' + LineEnding +
      'retrievability R (nom.) : %.1f%%' + LineEnding + LineEnding +
      'A-Factor grade factors (measured to 1e-9):' + LineEnding +
      '  F(5)=%.9g   F(4)=%.9g   F(3)=%.9g' + LineEnding +
      '  F(2)=%.9g (interpolated, NOT measured)   F(1)=%.9g' + LineEnding + LineEnding +
      'AF'' = 1.2 + (AF - 1.2) × F(grade)' + LineEnding +
      'interval'' = ceil(interval × AF)      [grade Bad: 1 day]',
      [st.AF, AFToDifficulty(st.AF), st.ForgettingIndex, st.Reps, st.Interval,
       st.Stability, st.Retrievability * 100.0,
       AFGradeFactor(gBright), AFGradeFactor(gGood), AFGradeFactor(gPass),
       AFGradeFactor(gFail), AFGradeFactor(gBad)]);
    LrnShowText(AForm, 'Difficulty analysis', sText);
    Exit(True);
  end;

  if act = LRN_ACT_BEST_FI then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    sText :=
      'Best forgetting index' + LineEnding + LineEnding +
      'Current value (+48, u32) : ' + IntToStr(st.ForgettingIndex) + '%' +
      LineEnding + LineEnding +
      'The optimisation the original runs (finding the FI which maximises the ' +
      'knowledge acquisition rate) needs the SM-19 retention/interval matrices ' +
      'plus a per-element workload model. That part is not reconstructed, so this ' +
      'entry point only reports the real current value; use Learning > ' +
      'Forgetting index (MISetFI) to write it.' + LineEnding;
    LrnShowText(AForm, 'Best forgetting index', sText);
    Exit(True);
  end;

  if act = LRN_ACT_MERCY then
  begin
    if LrnOpenDlg('TMercyOptions', dlgRoot, ASlot) then
      Exit(True);
    Exit(False);
  end;

  if act = LRN_ACT_OUTSTANDING then
  begin
    t := TStringList.Create;
    try
      t.Add('Outstanding queue files (info\) :');
      t.Add('');
      for i := 0 to 2 do
      begin
        case i of
          0: fn := 'Outstanding.sub';
          1: fn := 'OutstandingItems.sub';
        else
          fn := 'OutstandingTopics.sub';
        end;
        fullFn := IncludeTrailingPathDelimiter(dlgRoot) + 'info' + PathDelim + fn;
        if FileExists(fullFn) then
          t.Add(Format('  %-24s %6d bytes = %d entries of 4',
            [fn, LrnFileSize(fullFn), LrnFileSize(fullFn) div 4]))
        else
          t.Add(Format('  %-24s (missing)', [fn]));
      end;
      t.Add('');
      t.Add('4-byte little-endian element ids, same shape as priority.sub.');
      t.Add('Reading them is implemented; the queue editor is not.');
      LrnShowText(AForm, 'Outstanding queue', t.Text);
    finally
      t.Free;
    end;
    Exit(True);
  end;

  if act = LRN_ACT_WORKLOAD then
  begin
    if LrnOpenDlg('TWorkloadForm', dlgRoot, ASlot) then
      Exit(True);
    Exit(False);
  end;

  if act = LRN_ACT_HELP then
  begin
    LrnShowText(AForm, 'Learnbar help',
      'Learnbar (bottom toolbar) - reconstructed entry points' + LineEnding + LineEnding +
      '  Stop            stop the learning session (Esc)' + LineEnding +
      '  Extract/Cloze   already wired by the extract/cloze task' + LineEnding +
      '  Priority        PriorityPercent / PriorityPosition show the element''s' + LineEnding +
      '                  position in info\priority.sub (index 0 = head)' + LineEnding +
      '  IntervalLabel   element record +16 (days)' + LineEnding +
      '  RepsLabel       element record +12 (reps) : lapses counted from history' + LineEnding +
      '  ForceRepetition execute a repetition today (schedules again)' + LineEnding +
      '  NextRepLabel    last review + interval' + LineEnding +
      '  NextRepDate     view/change the next repetition date (= interval)' + LineEnding +
      '  RLabel/SLabel   nominal forgetting curve from +16 / +28 / +48' + LineEnding +
      '  Done            Item: finish and move on; Topic: clear the schedule' + LineEnding +
      '  Tabs            Learn/Edit/Read/Compose/Tools/Alarm' + LineEnding + LineEnding +
      'Scheduling is the real SM-19 formula: AF'' = 1.2 + (AF - 1.2) * F(grade),' + LineEnding +
      'interval = ceil(old * AF) (Bad: 1 day). Grade panel: Great(5) Good(4)' + LineEnding +
      'Pass(3) Fail(2) Bad(1), Cancel = Alt+G. Topics have no 5-grade bar.' + LineEnding +
      'Keys 1..5 grade the current Item while a session is running.');
    Exit(True);
  end;

  LearnNote('LearnAction: unknown action "' + AAction + '"');
  Result := False;
end;

{ ════════════════════════════════════════════════════ 键盘 / Tabs }

function LearnKeyDown(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  var AKey: Word; AShift: TShiftState; out ANextSlot: Integer): Boolean;
var
  g: Integer;
  res: TLearnGradeResult;
begin
  Result := False;
  ANextSlot := 0;
  g := 0;
  { 带 Shift/Ctrl/Alt 的组合键不抢（那些是别的菜单快捷键） }
  if AShift <> [] then
    Exit;
  case AKey of
    Ord('1'): g := LRN_BAD;
    Ord('2'): g := LRN_FAIL;
    Ord('3'): g := LRN_PASS;
    Ord('4'): g := LRN_GOOD;
    Ord('5'): g := LRN_BRIGHT;
  end;
  if g = 0 then
  begin
    if AKey = VK_ESCAPE then
    begin
      if LrnSessionActive then
      begin
        LearnStop(AForm);
        AKey := 0;
        Exit(True);
      end;
    end;
    Exit;
  end;
  { 只有会话在跑的时候数字键才是评分；否则放行（别抢 Contents 的输入） }
  { Topic 没有 5 档评分：数字键不评分（原版学习条只有 Next repetition /
    Cancel / Done）。Item 才继续往下走。 }
  if not LrnGradePanelNeeded(AColl, ASlot) then
  begin
    LearnNote(Format('key %d ignored: slot %d 是 Topic，没有 5 档评分', [g, ASlot]));
    Exit;
  end;
  if LearnGrade(AForm, AColl, ASlot, g, res) then
  begin
    ANextSlot := res.NextSlot;
    LearnNote(Format('key %d -> grade %s next=%d', [g, SMGradeName(g), ANextSlot]));
    Result := True;
    AKey := 0;
  end;
end;

function LearnTabChanged(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  ATabIndex: Integer): string;
var
  tc: TControl;
begin
  Result := '';
  if AForm = nil then
    Exit;
  tc := LrnCtl(AForm, LRN_TAB_LEARNTABS);
  if (tc is TTabControl) and (TTabControl(tc).TabIndex >= 0) then
    Result := TTabControl(tc).Tabs[TTabControl(tc).TabIndex];
  LearnNote(Format('learnbar tab %d = "%s" (slot=%d)', [ATabIndex, Result, ASlot]));
  { 只有 Learn 页需要评分面板；其它页把评分面板收起来，避免点错 }
  LrnSetVisible(AForm, LRN_PANEL_GRADE, Result = 'Learn');
  LearnRefresh(AForm, AColl, ASlot);
end;

initialization
  LrnLogBuf := TStringList.Create;

finalization
  if LrnLogBuf <> nil then
    FreeAndNil(LrnLogBuf);

end.
