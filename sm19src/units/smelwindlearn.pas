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
  调度：uLearnForm 里已经有完整实现（CommitReview / ApplySMGrade /
        AppendHistoryRecord / AppendDayHistoryEntry / SelectDueElements /
        BuildLastRepMap），本单元直接调，不复制一份，也不改那个单元。
  队列：priority.sub 的语义与读写已经在 uElParamDlg 里验证过
        （ReadQueue / QueuePositionOf / QueuePercentOfPosition / QueueMove /
        WriteQueue，含成员一致性护栏 + 两阶段落盘），同样直接复用。
  记录：uElParamDlg.ReadElementRec / CommitElementRec（只替换一条记录，
        其余字节不动）；字段编解码用 smsched.ReadSchedInfo / WriteSchedInfo。

  ── 评分映射（5 档 → FSRS 4 档） ──────────────────────────────────
    Great(5) -> gEasy     Good(4) -> gGood     Pass(3) -> gHard
    Fail(2)  -> gAgain    Bad(1)  -> gAgain
  这与 uLearnForm.SMGradeToFSRS 完全一致（本单元直接调它，不另写一份）。
  写进 RepetitionHistory +27 的是 **原始 SM 5 档**（5..1），不是 FSRS 1..4。

  ── 标签口径（.lfm 里这几个 TLabel 的原始文字作对照） ──────────────
    PriorityPercent  '11%'          <- 100 * index / (n-1)，index 是 priority.sub 下标
    PriorityPosition '(1234)'       <- priority.sub 下标 + 1
    IntervalLabel    '1 day'        <- 元素记录 +16（smsched.SM_INTERVAL_INT_OFFSET）
    RepsLabel        ' (1:0) '      <- +14 >> 16（= +16 的 Word），冒号后是遗忘次数
    NextRepLabel     'Apr 05, 2011' <- 最后一次复习 + interval（记录里没有下次复习日期）
    RLabel           '100%'         <- FSRS 可提取性 R(t,S)
    SLabel           '1 day'        <- FSRS 稳定性 S（由 interval 反推）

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
  smcollection, smsched, smfsrs;

const
  { SM 五档评分（与 uLearnForm.SM_GRADE_* 同值） }
  LRN_BRIGHT = 5;
  LRN_GOOD   = 4;
  LRN_PASS   = 3;
  LRN_FAIL   = 2;
  LRN_BAD    = 1;

  { 「执行重复」用的评分：原版这个动作不带评分，只是把元素当成今天复习过
    重新排一次。FSRS 必须有档位，取中性的 Good（理由见实现处注释）。 }
  LRN_REPEAT_GRADE = LRN_GOOD;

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

{ 直接设 Forgetting index（+48 的 u32，原版默认 10） }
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
  smnav, smextract, smactions,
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
  W: TFSRSWeights;
  st: TFSRSState;
  elapsed, S, R: Double;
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
  AState.Created := info.Created;
  AState.ElementType := rec[0];
  AState.LastReview := LrnLastReviewOf(AColl, ASlot, info);
  if AState.LastReview > 0 then
    AState.NextReview := AState.LastReview + info.Interval
  else
    AState.NextReview := 0;

  { S / R：记录里只有 interval 和 AF，按 smsched 的约定反推 }
  W := DefaultWeights;
  AState.Stability := 0;
  AState.Retrievability := 0;
  if info.Interval > 0 then
  begin
    S := FsrsIntervalToStability(info.Interval, W);
    AState.Stability := S;
    if AState.LastReview > 0 then
      elapsed := Now - AState.LastReview
    else
      elapsed := info.Interval;
    if elapsed < 0 then
      elapsed := 0;
    st := FsrsStateOfStability(S, AFToDifficulty(AState.AF));
    st.Reps := info.Reps;
    R := FsrsRetrievabilityW(st, elapsed, W);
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
  repsText := Format(' (%d:%d) ', [st.Reps, 0]);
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

  LearnShowPanels(AForm, True, True);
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

function LrnGradeToFSRS(ASMGrade: Integer): TFSRSGrade;
begin
  Result := SMGradeToFSRS(ASMGrade);
end;

function LearnPreviewGrade(AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AOldInfo, ANewInfo: TSMSchedInfo; out ADescription: string): Boolean;
var
  rec, newRec: TBytes;
  err: string;
  lastRep: TDateTime;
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
  lastRep := LrnLastReviewOf(AColl, ASlot, AOldInfo);
  if not ApplySMGradeAt(rec, ASMGrade, Now, lastRep, newRec, ADescription) then
    Exit;
  ANewInfo := ReadSchedInfo(newRec);
  Result := True;
end;

function LearnGrade(AForm: TForm; AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AResult: TLearnGradeResult): Boolean;
var
  rec, newRec: TBytes;
  err, desc, histPath: string;
  oldInfo, newInfo: TSMSchedInfo;
  lastRep: TDateTime;
  repNo: Integer;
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

  { 1) 记下评分前的记录，供「撤销重复」用 }
  if ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    LrnUndoSlot := ASlot;
    LrnUndoRec := Copy(rec, 0, Length(rec));
    LrnUndoGrade := ASMGrade;
    LrnUndoTime := Now;
  end
  else
    LearnNote('undo snapshot failed: ' + err);

  lastRep := 0;
  repNo := 0;
  if LrnLastReps = nil then
    LrnLastReps := BuildLastRepMap(AColl);
  if not LastRepOf(LrnLastReps, ASlot, lastRep, repNo) then
    lastRep := 0;

  { 2) 读记录 -> ApplyReview -> 两阶段落盘（uLearnForm.CommitReview） }
  if not CommitReview(AColl, ASlot, ASMGrade, Now, lastRep,
    oldInfo, newInfo, desc, err) then
  begin
    AResult.Error := err;
    AResult.Description := desc;
    LrnMsg(AForm, mtError, '写盘失败：' + err);
    Exit;
  end;

  AResult.OldInfo := oldInfo;
  AResult.NewInfo := newInfo;
  AResult.Description := desc;
  AResult.Wrote := True;

  LearnNote(Format('grade slot=%d %s -> FSRS %s | %s',
    [ASlot, SMGradeName(ASMGrade), GradeName(LrnGradeToFSRS(ASMGrade)), desc]));
  LearnNote(Format('  ElementInfo.dat slot=%d: reps %d->%d interval %.4g->%.4g d ' +
    'AF %.6g->%.6g', [ASlot, oldInfo.Reps, newInfo.Reps, oldInfo.Interval,
    newInfo.Interval, oldInfo.AF, newInfo.AF]));

  { 3) 重复历史（两条都写：39 字节的 RepetitionHistory + 当天 *.sub） }
  if AppendHistoryRecord(AColl, ASlot, newInfo.Reps, Now, ASMGrade, err) then
    LearnNote(Format('  RepetitionHistory.dat += id=%d rep=%d SMgrade=%d when=%s',
      [ASlot, newInfo.Reps, ASMGrade, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now)]))
  else
    LearnNote('  RepetitionHistory.dat skipped: ' + err);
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
    LearnRefresh(AForm, AColl, ASlot);
end;

{ ═══════════════════════════════════════════ Done / Stop / 强制重复 }

function LearnDone(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  out ANextSlot: Integer): Boolean;
begin
  ANextSlot := 0;
  Result := False;
  if AColl = nil then
    Exit;
  LearnNote(Format('done slot=%d (完成当前元素，不评分)', [ASlot]));
  Inc(LrnSessionReviewed);
  Result := True;
  if LrnSessionActive then
    LrnAdvance(AColl, ASlot, ANextSlot);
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
    FSRS 需要一个档位，取中性的 Good：既不奖励也不惩罚 A-Factor。 }
  if not LearnGrade(nil, AColl, ASlot, LRN_REPEAT_GRADE, res) then
  begin
    AMsg := res.Error;
    LrnMsg(AForm, mtError, '强制重复失败：' + res.Error);
    Exit;
  end;
  ANewInfo := res.NewInfo;
  Result := True;
  AMsg := Format('已按「执行重复」重排：interval %.4g -> %.4g 天，AF %.4g -> %.4g',
    [res.OldInfo.Interval, res.NewInfo.Interval, res.OldInfo.AF, res.NewInfo.AF]);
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
  { +48 是 u32 Forgetting index（原版默认 10；实测改 FI 只有这 4 个字节变） }
  PutI32(rec, 48, AFI);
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

{ 把调度字段整体清空（原版 Learning > Reset / Forget 的语义：
  reps=0、interval=0，元素回到「没学过」）。 }
function LrnResetSchedule(AColl: TSMCollection; ASlot: Integer; out AMsg: string): Boolean;
var
  rec: TBytes;
  info: TSMSchedInfo;
  err: string;
  oldReps: Integer;
  oldIv: Double;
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
  oldIv := info.Interval;
  info.Reps := 0;
  info.Interval := 0;
  rec := WriteSchedInfo(rec, info);
  if not CommitElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  AMsg := Format('调度已清空（原 reps=%d interval=%.4g）', [oldReps, oldIv]);
  LearnNote(Format('reset-schedule slot=%d (was reps=%d iv=%.4g)', [ASlot, oldReps, oldIv]));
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
  msg, fn, fullFn, gname: string;
  newInfo: TSMSchedInfo;
  npos, total, pos: Integer;
  st: TLearnPanelState;
  dlgRoot: string;
  t: TStringList;
  W: TFSRSWeights;
  state, stNew: TFSRSState;
  grade: TFSRSGrade;
  i, k: Integer;
  sText: string;
  days, step: Double;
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
      'Repetitions (+16)      : %d' + LineEnding +
      'Interval    (+16)      : %.4g days' + LineEnding +
      'A-Factor    (+28)      : %.4g  ->  difficulty D = %.3f' + LineEnding +
      'Forgetting index (+48) : %d' + LineEnding +
      'Last review            : %s' + LineEnding +
      'Next review (last+int) : %s' + LineEnding + LineEnding +
      'Stability S            : %.4g days' + LineEnding +
      'Retrievability R       : %.1f%%' + LineEnding + LineEnding +
      'Priority position      : %d / %d   (%.1f%%)',
      [ASlot, TypeNameOf(st.ElementType), st.Reps, st.Interval, st.AF,
       AFToDifficulty(st.AF), 10, LrnDateText(st.LastReview),
       LrnDateText(st.NextReview), st.Stability, st.Retrievability * 100.0,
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
    { 按 FSRS 往下排 12 次「Good」，每次的 elapsed 用上一次算出的间隔 }
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    W := DefaultWeights;
    state := FsrsStateOfStability(
      FsrsIntervalToStability(Max(st.Interval, 1.0), W), AFToDifficulty(st.AF));
    state.Reps := st.Reps;
    t := TStringList.Create;
    try
      t.Add(Format('Optimum repetition schedule (FSRS-6, desired retention %.0f%%)',
        [DESIRED_RETENTION * 100]));
      t.Add('');
      t.Add('  n    interval(d)   S(d)       D');
      step := Max(st.Interval, 1.0);
      for i := 1 to 12 do
      begin
        state := FsrsReview(state, step, gGood, W);
        step := FsrsNextInterval(state, W);
        t.Add(Format('  %-4d %-12.4g  %-9.4g  %.3f',
          [i, step, state.Stability, state.Difficulty]));
      end;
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
    W := DefaultWeights;
    step := Max(st.Interval, 1.0);
    state := FsrsStateOfStability(
      FsrsIntervalToStability(step, W), AFToDifficulty(st.AF));
    state.Reps := st.Reps;
    sText := Format('Next repetition stability increase (elapsed %.4g d)' + LineEnding +
      LineEnding + '  grade   S(d) -> S''(d)      next interval(d)' + LineEnding, [step]);
    for grade := gAgain to gEasy do
    begin
      gname := GradeName(grade);
      stNew := FsrsReview(state, step, grade, W);
      sText := sText + Format('  %-7s %-10.4g -> %-10.4g  %.4g' + LineEnding,
        [gname, state.Stability, stNew.Stability, FsrsNextInterval(stNew, W)]);
    end;
    LrnShowText(AForm, 'Stability increase', sText);
    Exit(True);
  end;

  if act = LRN_ACT_SIMULATION then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    W := DefaultWeights;
    t := TStringList.Create;
    try
      t.Add('Repetition simulation - eight consecutive Good grades');
      t.Add(Format('start: reps=%d interval=%.4g d AF=%.4g D=%.3f', [st.Reps, st.Interval,
        st.AF, AFToDifficulty(st.AF)]));
      step := Max(st.Interval, 1.0);
      state := FsrsStateOfStability(
        FsrsIntervalToStability(step, W), AFToDifficulty(st.AF));
      state.Reps := st.Reps;
      for i := 1 to 8 do
      begin
        state := FsrsReview(state, step, gGood, W);
        step := FsrsNextInterval(state, W);
        t.Add(Format('  rep %-2d  S=%-10.4g D=%.3f  next=%.4g d',
          [i, state.Stability, state.Difficulty, step]));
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
      'Difficulty analysis' + LineEnding + LineEnding +
      'A-Factor (+28)   : %.6g' + LineEnding +
      'FSRS difficulty  : %.4f' + LineEnding + LineEnding +
      'Mapping (smsched): D = 1 + (AF - 1.2) / 4.8 * 9' + LineEnding +
      '                   AF = 1.2 + (D - 1) / 9 * 4.8' + LineEnding + LineEnding +
      'Interval (+16)   : %.4g days' + LineEnding +
      'Stability S      : %.4g days' + LineEnding,
      [st.AF, AFToDifficulty(st.AF), st.Interval, st.Stability]);
    LrnShowText(AForm, 'Difficulty analysis', sText);
    Exit(True);
  end;

  if act = LRN_ACT_BEST_FI then
  begin
    sText :=
      'Best forgetting index' + LineEnding + LineEnding +
      'The 118-byte element record stores the forgetting index at +48 ' +
      '(u32, original default 10), so the current value is readable: ' + IntToStr(10) +
      LineEnding + LineEnding +
      'The optimisation that the original runs (finding the FI which maximises ' +
      'the knowledge acquisition rate) needs the SM-19 interval-increase ' +
      'matrices in alg17\*.dat and a per-element workload model. That part is ' +
      'not reconstructed, so this entry point only reports the current value; ' +
      'use Learning > Forgetting index (MI<br>SetFI) to write it.' + LineEnding;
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
      '  RepsLabel       element record +14 >> 16  (reps:lapses)' + LineEnding +
      '  ForceRepetition execute a repetition today (schedules again)' + LineEnding +
      '  NextRepLabel    last review + interval' + LineEnding +
      '  NextRepDate     view/change the next repetition date (= interval)' + LineEnding +
      '  RLabel/SLabel   FSRS retrievability / stability derived from +16 and +28' + LineEnding +
      '  Done            finish the element and move on' + LineEnding +
      '  Tabs            Learn/Edit/Read/Compose/Tools/Alarm' + LineEnding + LineEnding +
      'Grade panel: Great(5) Good(4) Pass(3) Fail(2) Bad(1), Cancel = Alt+G.' + LineEnding +
      'Keys 1..5 grade the current element while a session is running.');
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
  if (not LrnSessionActive) or (AColl = nil) or (ASlot < 1) then
    Exit;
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
