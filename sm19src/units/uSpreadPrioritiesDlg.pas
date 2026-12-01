unit uSpreadPrioritiesDlg;
{$mode objfpc}{$H+}

{ 优先级分散对话框（对应原版的 Modify Priorities，TSpreadPrioritiesDlg）。

  ══════════════════════════════════════════════════════════════════════════
  一、优先级没有计算公式（第七轮结论）
  ══════════════════════════════════════════════════════════════════════════
  info\priority.sub 本身就是**权威有序表**：4 字节小端 int32 数组，
  下标 0 = 队首 = 最高优先级，成员 = 全部活元素。

      Position = index + 1
      Percent  = 100 * index / (n - 1)        ← 位置到百分比的线性映射

  把 24 个集合里每个 1/2/4 字节字段与队列顺序做过单调性比对，**没有任何
  字段能解释顺序**（SCHEDULING_ENGINE_LEDGER.md 第三节）。所以「改优先级」
  只能是重排这张表，没有「从属性算出目标百分比」这一步。

  ══════════════════════════════════════════════════════════════════════════
  二、原版的四组操作里，本单元只做 Priority 轴（见原版 ProcessMenu）
  ══════════════════════════════════════════════════════════════════════════
      Priority 组  Increase / Decrease / Spread / Adjust
                   —— 只重排 priority.sub 的 4 字节 id 数组，
                      元素 118 字节记录一个字节都不动
      Ordinal  组  Set / Spread / Blend / ... ordinal
                   —— 只改 +103..+108 的 6 字节 ordinal，priority.sub 不变

  本单元只做 Priority 轴（任务边界）：写盘只经 smpriority.SpreadPriorities /
  ChangePriorities → SMPWriteQueue，成员校验（必须是活元素集合的一个排列）
  不通过就拒绝写，落盘两阶段（.smtmp + rename）。

  ══════════════════════════════════════════════════════════════════════════
  三、第七轮之前的实现为什么「什么都没做」
  ══════════════════════════════════════════════════════════════════════════
  旧 SpreadRange 把「区间内的成员」按原顺序放回「同一个区间」——那恒等于
  原队列，所以什么都没重排。原版的口径是：
      成员 = 被选中的那个子集
      目标 = 把成员均匀摊到 [Min%, Max%]（或 [MinPos, MaxPos]）
  成员按目标百分比换算成目标下标落位，非成员保持相对顺序。

  ══════════════════════════════════════════════════════════════════════════
  四、成员集合（本复刻的接口现实）
  ══════════════════════════════════════════════════════════════════════════
  原版的成员集合来自浏览器选区。本复刻的对话框没有把浏览器选区接进来，所以：

    * SelectionSlots 非空  → 用它（调用方/测试显式给的子集）；
    * SelectionSlots 为空  → 用整条队列（唯一能确定知道的子集）。

  这不是偷懒，而是数学事实：整条队列在 0..100% 上本来就均匀，Spread 的
  结果必然是恒等；要看到真正的重排，必须给一个**真子集**（SelectionSlots）
  或者一个更窄的区间配合 Increase/Decrease。

  Step / Adjust in proportion 的语义已经在原版 hint 里（见 .lfm 的 Hint），
  但队列是稠密的：Step=1 就是「挨着」，等价于本实现；Step>1 需要留空位，
  这一条和 Adjust in proportion 都还没解出精确规则，报告里明说，不猜。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls,
  ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList,
  Calendar, LCLType, LCLIntf, LResources,
  compat, smactions, smcollection, smsched, smnumcodec, smsettings,
  smpriority, uElParamDlg;

type
  TSpreadPrioritiesDlg = class(TForm)
    Bevel4: TBevel;
    Label1: TLabel;
    Label2: TLabel;
    ChangeLabel: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Bevel1: TBevel;
    Bevel2: TBevel;
    Bevel3: TBevel;
    MinLabel: TLabel;
    MaxLabel: TLabel;
    StepLabel: TLabel;
    RadioGroup1: TRadioGroup;
    ChangeBar: TTrackBar;
    OK: TBitBtn;
    BitBtn2: TBitBtn;
    ChangeEdit: TEdit;
    MinPercentEdit: TEdit;
    MaxPercentEdit: TEdit;
    MinPositEdit: TEdit;
    MaxPositEdit: TEdit;
    Limits: TCheckBox;
    Adjust: TCheckBox;
    StepEdit: TEdit;
    BitBtn1: TBitBtn;
    procedure ChangeBarChange(Sender: TObject);
    procedure ChangeEditChange(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure LimitsClick(Sender: TObject);
    procedure MaxPercentEditChange(Sender: TObject);
    procedure MaxPositEditChange(Sender: TObject);
    procedure MinPercentEditChange(Sender: TObject);
    procedure MinPositEditChange(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure RadioGroup1Click(Sender: TObject);
    procedure StepEditChange(Sender: TObject);
  private
    FRoot: string;
    FIds: TIntArray;
    FSelection: TIntArray;
    FLoaded: Boolean;
    FBusy: Boolean;
    FUsePosition: Boolean;
    procedure LoadQueue;
    procedure SyncLimits;
    procedure SyncPercentFromPosition;
    procedure SyncPositionFromPercent;
    function MemberSlots: TIntArray;
    function ParseChange(out Factor: Double; out Msg: string): Boolean;
    function TargetPercents(out MinPct, MaxPct: Double; out Info: string): Boolean;
    procedure ShowPlan(const S: string);
  public
    function ApplySpread(out Log: string): Boolean;
    property PriorityIds: TIntArray read FIds;
    { 被改写的成员子集。空 = 整条队列。原版这个子集来自浏览器选区，
      本复刻由调用方显式给（也方便测试）。 }
    property SelectionSlots: TIntArray read FSelection write FSelection;
  end;

var
  SpreadPrioritiesDlg: TSpreadPrioritiesDlg;

{ ── 任务书 §任务2 的核心函数 ────────────────────────────────────────────
  把 ASlots 里的元素在 [MinPct, MaxPct] 区间内均匀分布，重排 info\priority.sub；
  **元素 118 字节记录一个字节都不动**。

  口径（与原版一致）：
      Percent = 100 * index / (n - 1)                    （位置 -> 百分比）
      targetPos(i) = Round(pct_i / 100 * (n - 1)) + 1     （百分比 -> 位置）
      pct_i = MinPct + (MaxPct - MinPct) * i / (m - 1)
  成员按它们在队列里现在的先后顺序落位，非成员保持相对顺序；位置重复时向后
  顺延（队列稠密，两个成员不能占同一个位置）。

  实现直接复用 smpriority.SpreadPriorities（同一套口径 + 写盘护栏），
  这样「自动/手动」两条路径不会各写一份公式。 }
function SpreadToInterval(ACollection: TSMCollection;
  const ASlots: array of Integer; MinPct, MaxPct: Double;
  out Message: string): Boolean;

implementation

{$R *.lfm}

{ 静默模式：本单元的 MessageDlg(标题, 正文, 类型, 按钮, 帮助) 统一走这个壳，
  为 True 时不弹出任何窗口，只记 sm19runtime.log。 }
function MessageDlg(const aCaption, aMsg: string; DlgType: TMsgDlgType;
  Buttons: TMsgDlgButtons; HelpCtx: Longint): Integer;
begin
  DlgNote(aCaption, aMsg);
  if SMDlgSilent then
    Result := mrOk
  else
    Result := Dialogs.MessageDlg(aCaption, aMsg, DlgType, Buttons, HelpCtx);
end;

function NumOr(const S: string; ADef: Double): Double;
var
  code: Integer;
  t: string;
begin
  t := Trim(S);
  Result := ADef;
  if t = '' then
    Exit;
  Val(t, Result, code);
  if code <> 0 then
    Result := ADef;
end;

function QueueText(const Ids: TIntArray): string;
var
  i: Integer;
begin
  Result := '[';
  for i := 0 to High(Ids) do
  begin
    if i > 0 then
      Result := Result + ', ';
    Result := Result + IntToStr(Ids[i]);
  end;
  Result := Result + ']';
end;

function ModeName(AMode: Integer): string;
begin
  case AMode of
    0: Result := 'Increase';
    1: Result := 'Decrease';
    2: Result := 'Spread';
  else
    Result := 'Mode ' + IntToStr(AMode);
  end;
end;

{ ───────────────────────────── 核心函数 ───────────────────────────────── }

function SpreadToInterval(ACollection: TSMCollection;
  const ASlots: array of Integer; MinPct, MaxPct: Double;
  out Message: string): Boolean;
var
  ids, slots: TIntArray;
  lo, hi: Double;
  i, n, m: Integer;
begin
  Result := False;
  Message := '';
  if ACollection = nil then
  begin
    Message := 'no collection';
    Exit;
  end;
  n := Length(ASlots);
  if n = 0 then
  begin
    Message := 'no elements to spread';
    Exit;
  end;
  { 区间归一化：反向输入按 [小, 大] 处理，越界夹到 0..100 }
  if MinPct > MaxPct then
  begin
    lo := MaxPct;
    hi := MinPct;
  end
  else
  begin
    lo := MinPct;
    hi := MaxPct;
  end;
  if lo < 0 then
    lo := 0;
  if hi > 100 then
    hi := 100;
  if not SMPReadQueue(ACollection, ids) then
  begin
    Message := 'info\priority.sub is missing or unreadable';
    Exit;
  end;
  m := Length(ids);
  if m <= 1 then
  begin
    Message := 'the priority queue has a single entry: nothing to spread';
    Exit;
  end;
  { 转发给 smpriority（open array 先落成动态数组，避免重载歧义） }
  SetLength(slots, n);
  for i := 0 to n - 1 do
    slots[i] := ASlots[i];
  SetLength(ids, 0);
  if not SpreadPriorities(ACollection, slots, lo, hi, Message) then
    Exit;
  Result := True;
  Message := Message + LineEnding + Format(
    'interval %.2f%%..%.2f%% = positions %d..%d of %d (Percent = 100*index/(n-1))',
    [lo, hi, QueuePositionOfPercent(lo, m), QueuePositionOfPercent(hi, m), m]);
end;

{ ──────────────────────────── 对话框实现 ─────────────────────────────── }

procedure TSpreadPrioritiesDlg.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  LoadQueue;
end;

procedure TSpreadPrioritiesDlg.LoadQueue;
begin
  FBusy := True;
  try
    FRoot := DlgRoot;
    FLoaded := ReadQueue(FRoot, FIds) and (Length(FIds) > 0);
    if RadioGroup1 <> nil then
    begin
      { .lfm 里就是原版的三项：&Increase / &Decrease / &Spread（共用同一个
        对话框，标题 'Modify Priorities'）。第七轮之前的代码把它们覆盖成
        「Spread positions (1..N) / Spread percent (0..100)」，那是不存在的
        两种模式，已删除；这里只在空的时候兜底，绝不覆盖 .lfm 的原文。 }
      if RadioGroup1.Items.Count = 0 then
      begin
        RadioGroup1.Items.Add('&Increase');
        RadioGroup1.Items.Add('&Decrease');
        RadioGroup1.Items.Add('&Spread');
      end;
      { 这个单元是从「Priority ▸ Spread」打开的那一支，默认选 Spread }
      RadioGroup1.ItemIndex := 2;
    end;
    if not FLoaded then
    begin
      ShowPlan('No priority queue found in ' + FRoot);
      Exit;
    end;
    FUsePosition := False;
    if ChangeEdit <> nil then
      ChangeEdit.Text := '100%';
    if ChangeBar <> nil then
    begin
      ChangeBar.Min := 0;
      ChangeBar.Max := 200;
      ChangeBar.Position := 100;
      ChangeBar.Frequency := 10;
    end;
    if MinPercentEdit <> nil then
      MinPercentEdit.Text := '0';
    if MaxPercentEdit <> nil then
      MaxPercentEdit.Text := '100';
    if MinPositEdit <> nil then
      MinPositEdit.Text := '1';
    if MaxPositEdit <> nil then
      MaxPositEdit.Text := IntToStr(Length(FIds));
    if StepEdit <> nil then
      StepEdit.Text := '1';
    if Limits <> nil then
      Limits.Checked := True;
    if Adjust <> nil then
      Adjust.Checked := False;
    SyncLimits;
  finally
    FBusy := False;
  end;
  if MinLabel <> nil then
    MinLabel.Caption := 'Min';
  if MaxLabel <> nil then
    MaxLabel.Caption := 'Max';
  if StepLabel <> nil then
    StepLabel.Caption := 'Step';
  if ChangeLabel <> nil then
  begin
    ChangeLabel.Caption := '&Change (%)';
    ChangeLabel.Hint := 'Priority of elements will be multiplied by this Change ' +
      'factor (e.g. Change=50% for Priority=2% will result in Priority=1%)';
  end;
  ShowPlan(Format('queue: %d element(s); target percent 0.00%%..100.00%%',
    [Length(FIds)]));
end;

procedure TSpreadPrioritiesDlg.SyncLimits;
var
  usePos: Boolean;
begin
  if FBusy then
    Exit;
  usePos := FUsePosition;
  Inc(SuppressActions);
  try
    if MinPositEdit <> nil then
      MinPositEdit.Enabled := usePos;
    if MaxPositEdit <> nil then
      MaxPositEdit.Enabled := usePos;
    if MinPercentEdit <> nil then
      MinPercentEdit.Enabled := not usePos;
    if MaxPercentEdit <> nil then
      MaxPercentEdit.Enabled := not usePos;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TSpreadPrioritiesDlg.ShowPlan(const S: string);
begin
  { 不占用任何控件的 Caption（.lfm 的 Caption 是原版的标签文字），
    计划文本放 Hint，真正的报告在 OK 之后的对话框里 }
  if ChangeLabel <> nil then
    ChangeLabel.Hint := S;
  Caption := 'Modify Priorities';
end;

{ 位置区间 -> 百分比区间（同步另一对编辑框） }
procedure TSpreadPrioritiesDlg.SyncPercentFromPosition;
var
  n, a, b: Integer;
begin
  n := Length(FIds);
  if n = 0 then
    Exit;
  a := Round(NumOr(MinPositEdit.Text, 1));
  b := Round(NumOr(MaxPositEdit.Text, n));
  if a < 1 then
    a := 1;
  if b > n then
    b := n;
  if b < a then
    b := a;
  FBusy := True;
  try
    if MinPercentEdit <> nil then
      MinPercentEdit.Text := FormatFloat('0.##', QueuePercentOfPosition(a, n));
    if MaxPercentEdit <> nil then
      MaxPercentEdit.Text := FormatFloat('0.##', QueuePercentOfPosition(b, n));
  finally
    FBusy := False;
  end;
end;

{ 百分比区间 -> 位置区间（同步另一对编辑框） }
procedure TSpreadPrioritiesDlg.SyncPositionFromPercent;
var
  n: Integer;
  lo, hi: Double;
begin
  n := Length(FIds);
  if n = 0 then
    Exit;
  lo := NumOr(MinPercentEdit.Text, 0);
  hi := NumOr(MaxPercentEdit.Text, 100);
  if lo > hi then
  begin
    { 反向输入：按原版「从最小到最大」处理 }
    lo := NumOr(MaxPercentEdit.Text, 100);
    hi := NumOr(MinPercentEdit.Text, 0);
  end;
  FBusy := True;
  try
    if MinPositEdit <> nil then
      MinPositEdit.Text := IntToStr(QueuePositionOfPercent(lo, n));
    if MaxPositEdit <> nil then
      MaxPositEdit.Text := IntToStr(QueuePositionOfPercent(hi, n));
  finally
    FBusy := False;
  end;
end;

function TSpreadPrioritiesDlg.MemberSlots: TIntArray;
begin
  if Length(FSelection) > 0 then
    Exit(Copy(FSelection, 0, Length(FSelection)));
  Result := FIds;
end;

function TSpreadPrioritiesDlg.ParseChange(out Factor: Double; out Msg: string): Boolean;
var
  pct: Double;
  code: Integer;
  t: string;
begin
  Result := False;
  Factor := 1.0;
  Msg := '';
  t := Trim(ChangeEdit.Text);
  if (Length(t) > 0) and (t[Length(t)] = '%') then
    t := Trim(Copy(t, 1, Length(t) - 1));
  Val(t, pct, code);
  if (code <> 0) or (pct <= 0) then
  begin
    Msg := 'Change (%) must be a positive number, got "' + ChangeEdit.Text + '"';
    Exit;
  end;
  { 原版 hint：Change=50% 让 Priority=2% 变成 1% —— 所以 Change 是百分比，
    真乘数是 Change/100（100% = 不变） }
  Factor := pct / 100.0;
  Msg := Format('Change = %s%% (multiplier %.4g)',
    [FormatFloat('0.##', pct), Factor]);
  Result := True;
end;

function TSpreadPrioritiesDlg.TargetPercents(out MinPct, MaxPct: Double;
  out Info: string): Boolean;
var
  n, a, b: Integer;
  tmp: Double;
begin
  Result := False;
  MinPct := 0;
  MaxPct := 100;
  Info := '';
  n := Length(FIds);
  if n = 0 then
  begin
    Info := 'the priority queue is empty';
    Exit;
  end;
  if FUsePosition then
  begin
    a := Round(NumOr(MinPositEdit.Text, 1));
    b := Round(NumOr(MaxPositEdit.Text, n));
    if a < 1 then
      a := 1;
    if b > n then
      b := n;
    if b < a then
    begin
      Info := Format('empty position range %d..%d (queue has %d entries)',
        [a, b, n]);
      Exit;
    end;
    MinPct := QueuePercentOfPosition(a, n);
    MaxPct := QueuePercentOfPosition(b, n);
    Info := Format('positions %d..%d = percent %.2f%%..%.2f%%',
      [a, b, MinPct, MaxPct]);
  end
  else
  begin
    MinPct := NumOr(MinPercentEdit.Text, 0);
    MaxPct := NumOr(MaxPercentEdit.Text, 100);
    if MinPct > MaxPct then
    begin
      { 反向输入：按 [小, 大] 处理 }
      tmp := MaxPct;
      MaxPct := MinPct;
      MinPct := tmp;
    end;
    if MinPct < 0 then
      MinPct := 0;
    if MaxPct > 100 then
      MaxPct := 100;
    if MaxPct < MinPct then
    begin
      Info := 'the percent range is empty';
      Exit;
    end;
    Info := Format('percent %.2f%%..%.2f%% = positions %d..%d of %d',
      [MinPct, MaxPct, QueuePositionOfPercent(MinPct, n),
       QueuePositionOfPercent(MaxPct, n), n]);
  end;
  Result := True;
end;

function TSpreadPrioritiesDlg.ApplySpread(out Log: string): Boolean;
var
  C: TSMCollection;
  slots, before, after: TIntArray;
  lo, hi, factor: Double;
  rangeText, changeText, msg: string;
  mode: Integer;
  okDone: Boolean;
  useLimits: Boolean;
begin
  Result := False;
  Log := '';
  if not FLoaded then
  begin
    Log := 'No priority queue loaded: ' + FRoot;
    Exit;
  end;
  if not TargetPercents(lo, hi, rangeText) then
  begin
    Log := rangeText;
    Exit;
  end;
  slots := MemberSlots;
  if Length(slots) = 0 then
  begin
    Log := 'the priority queue is empty';
    Exit;
  end;
  if not ParseChange(factor, changeText) then
  begin
    Log := changeText;
    Exit;
  end;
  mode := 2;
  if RadioGroup1 <> nil then
    mode := RadioGroup1.ItemIndex;
  useLimits := (Limits = nil) or Limits.Checked;
  before := FIds;

  C := TSMCollection.Create(FRoot);
  try
    case mode of
      0:
        okDone := ChangePriorities(C, slots, spoIncrease, factor, lo, hi, useLimits, msg);
      1:
        okDone := ChangePriorities(C, slots, spoDecrease, factor, lo, hi, useLimits, msg);
    else
      okDone := SpreadToInterval(C, slots, lo, hi, msg);
    end;
    if okDone then
    begin
      { 重读队列：ApplySpread 的返回值之后 PriorityIds 必须是盘上的真值 }
      ReadQueue(FRoot, after);
      FIds := after;
      FBusy := True;
      try
        if MinPositEdit <> nil then
          MinPositEdit.Text := '1';
        if MaxPositEdit <> nil then
          MaxPositEdit.Text := IntToStr(Length(FIds));
      finally
        FBusy := False;
      end;
    end;
  finally
    C.Free;
  end;

  if not okDone then
  begin
    Log := msg;
    Exit;
  end;

  Log := Format('%s: %d of %d queue element(s) selected; %s',
    [ModeName(mode), Length(slots), Length(after), rangeText]) + LineEnding +
    changeText + LineEnding + msg + LineEnding +
    'member set: ';
  if Length(FSelection) > 0 then
    Log := Log + Format('%d explicitly selected slot(s)', [Length(FSelection)])
  else
    Log := Log + 'the whole queue (no browser selection wired in)';
  Log := Log + LineEnding +
    'queue before: ' + QueueText(before) + LineEnding +
    'queue after : ' + QueueText(after);
  if (Length(FSelection) = 0) and (Length(slots) = Length(after)) and
     (mode = 2) and (Abs(lo) < 1e-9) and (Abs(hi - 100) < 1e-9) then
    Log := Log + LineEnding + 'note: an even spread of the whole queue over the ' +
      'full 0..100% range is the identity (Percent = 100*index/(n-1)); ' +
      'give a narrower Min/Max or a SelectionSlots subset to see a reordering';
  if (Adjust <> nil) and Adjust.Checked then
    Log := Log + LineEnding + 'note: "Adjust in proportion" is not applied yet ' +
      '(exact rule not reverse-engineered; see the unit header)';
  if (StepEdit <> nil) and (NumOr(StepEdit.Text, 1) > 1.5) then
    Log := Log + LineEnding + Format('note: Step=%s is not applied: the queue is ' +
      'dense, only Step=1 (consecutive) is reproduced',
      [FormatFloat('0.##', NumOr(StepEdit.Text, 1))]);
  Result := True;
end;

procedure TSpreadPrioritiesDlg.ChangeBarChange(Sender: TObject);
begin
  if FBusy then
    Exit;
  if ChangeEdit <> nil then
  begin
    FBusy := True;
    try
      ChangeEdit.Text := IntToStr(ChangeBar.Position) + '%';
    finally
      FBusy := False;
    end;
  end;
end;

procedure TSpreadPrioritiesDlg.ChangeEditChange(Sender: TObject);
var
  pct: Double;
  code: Integer;
  t: string;
begin
  if FBusy then
    Exit;
  t := Trim(ChangeEdit.Text);
  if (Length(t) > 0) and (t[Length(t)] = '%') then
    t := Trim(Copy(t, 1, Length(t) - 1));
  Val(t, pct, code);
  if (code <> 0) or (ChangeBar = nil) then
    Exit;
  FBusy := True;
  try
    if pct < ChangeBar.Min then
      pct := ChangeBar.Min;
    if pct > ChangeBar.Max then
      pct := ChangeBar.Max;
    ChangeBar.Position := Round(pct);
  finally
    FBusy := False;
  end;
end;

procedure TSpreadPrioritiesDlg.LimitsClick(Sender: TObject);
begin
  SyncLimits;
end;

procedure TSpreadPrioritiesDlg.RadioGroup1Click(Sender: TObject);
begin
  SyncLimits;
end;

procedure TSpreadPrioritiesDlg.MinPercentEditChange(Sender: TObject);
begin
  if FBusy then
    Exit;
  FUsePosition := False;
  SyncPositionFromPercent;
end;

procedure TSpreadPrioritiesDlg.MaxPercentEditChange(Sender: TObject);
begin
  if FBusy then
    Exit;
  FUsePosition := False;
  SyncPositionFromPercent;
end;

procedure TSpreadPrioritiesDlg.MinPositEditChange(Sender: TObject);
begin
  if FBusy then
    Exit;
  FUsePosition := True;
  SyncPercentFromPosition;
end;

procedure TSpreadPrioritiesDlg.MaxPositEditChange(Sender: TObject);
begin
  if FBusy then
    Exit;
  FUsePosition := True;
  SyncPercentFromPosition;
end;

procedure TSpreadPrioritiesDlg.StepEditChange(Sender: TObject);
begin
end;

procedure TSpreadPrioritiesDlg.OKClick(Sender: TObject);
var
  Log: string;
begin
  if ApplySpread(Log) then
    MessageDlg('Spread priorities', Log, mtInformation, [mbOK], 0)
  else
    MessageDlg('Spread priorities', Log, mtWarning, [mbOK], 0);
end;

initialization
  if GetClass('TSpreadPrioritiesDlg') = nil then
    RegisterClass(TSpreadPrioritiesDlg);

end.
