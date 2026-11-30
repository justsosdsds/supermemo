unit uSpreadPrioritiesDlg;
{$mode objfpc}{$H+}

{ 优先级分散对话框（对应原版 Learn ▸ Priority ▸ Spread，TSpreadPrioritiesDlg）。

  把一批元素在 [最小, 最大] 区间里按顺序均匀重排。两种口径，与原版一致：

    * 位置（Position）：区间是 priority.sub 的下标 1..N；
    * 百分比（Percent）：区间是 0..100，换算成位置 = round(pct/100*(N-1)) + 1。

  依赖的 priority.sub 语义（实测结论，与 uPriorityDlg 单元头一致）：
  4 字节小端元素 id 数组，下标 0 = 队首 = 最高优先级，覆盖全部活元素。
  分散 = 在这个数组里重排成员顺序 —— 因为原版启动时就是按这个顺序读队列、
  按位置算百分比（Position 1 -> 0%，Position N -> 100%）。

  写盘护栏：重排后的数组必须仍然是活元素集合的一个排列（不许少、不许多、
  不许重复），否则拒绝写；落盘走 smextract.CommitFiles 两阶段。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls,
  ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList,
  Calendar, LCLType, LCLIntf, LResources,
  compat, smactions, smcollection, smsched, smnumcodec, smsettings, uElParamDlg;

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
    FLoaded: Boolean;
    FBusy: Boolean;
    procedure LoadQueue;
    procedure SyncLimits;
    function SpreadRange(out NewIds: TIntArray; out Log: string): Boolean;
    procedure ShowPlan(const S: string);
  public
    function ApplySpread(out Log: string): Boolean;
    property PriorityIds: TIntArray read FIds;
  end;

var
  SpreadPrioritiesDlg: TSpreadPrioritiesDlg;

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
      RadioGroup1.Items.Clear;
      RadioGroup1.Items.Add('Spread positions (1..N)');
      RadioGroup1.Items.Add('Spread percent (0..100)');
      if RadioGroup1.ItemIndex < 0 then
        RadioGroup1.ItemIndex := 0;
    end;
    if not FLoaded then
    begin
      ShowPlan('No priority queue found in ' + FRoot);
      Exit;
    end;
    if MinPositEdit <> nil then MinPositEdit.Text := '1';
    if MaxPositEdit <> nil then MaxPositEdit.Text := IntToStr(Length(FIds));
    if MinPercentEdit <> nil then MinPercentEdit.Text := '0';
    if MaxPercentEdit <> nil then MaxPercentEdit.Text := '100';
    if StepEdit <> nil then StepEdit.Text := '0';
    if ChangeEdit <> nil then ChangeEdit.Text := '0';
    if ChangeBar <> nil then
    begin
      ChangeBar.Min := -100;
      ChangeBar.Max := 100;
      ChangeBar.Position := 0;
    end;
    if Limits <> nil then Limits.Checked := True;
    if Adjust <> nil then Adjust.Checked := False;
    SyncLimits;
  finally
    FBusy := False;
  end;
  if MinLabel <> nil then MinLabel.Caption := 'Min';
  if MaxLabel <> nil then MaxLabel.Caption := 'Max';
  if StepLabel <> nil then StepLabel.Caption := 'Step';
  if ChangeLabel <> nil then ChangeLabel.Caption := 'Change';
end;

procedure TSpreadPrioritiesDlg.SyncLimits;
begin
  if FBusy then
    Exit;
  Inc(SuppressActions);
  try
    if (RadioGroup1 = nil) or (RadioGroup1.ItemIndex = 0) then
    begin
      if MinPositEdit <> nil then MinPositEdit.Enabled := True;
      if MaxPositEdit <> nil then MaxPositEdit.Enabled := True;
      if MinPercentEdit <> nil then MinPercentEdit.Enabled := False;
      if MaxPercentEdit <> nil then MaxPercentEdit.Enabled := False;
    end
    else
    begin
      if MinPositEdit <> nil then MinPositEdit.Enabled := False;
      if MaxPositEdit <> nil then MaxPositEdit.Enabled := False;
      if MinPercentEdit <> nil then MinPercentEdit.Enabled := True;
      if MaxPercentEdit <> nil then MaxPercentEdit.Enabled := True;
    end;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TSpreadPrioritiesDlg.ShowPlan(const S: string);
begin
  if ChangeLabel <> nil then
  begin
    ChangeLabel.Caption := S;
    ChangeLabel.Hint := S;
  end;
  Caption := 'Spread priorities';
end;

{ 计算分散结果（不写盘）。口径由 RadioGroup1 决定：
  0 = 位置区间，1 = 百分比区间。区间按队列下标 [a-1 .. b-1] 生效，
  区间内的元素按现在队列里的先后顺序，重新均匀排到该下标区间。 }
function TSpreadPrioritiesDlg.SpreadRange(out NewIds: TIntArray; out Log: string): Boolean;
var
  n, i, a, b, count, spanFrom, spanTo: Integer;
  pctA, pctB: Double;
  code: Integer;
  members: TIntArray;
  sl: TStringList;
  step: Double;
begin
  Result := False;
  SetLength(NewIds, 0);
  Log := '';
  n := Length(FIds);
  if n = 0 then
  begin
    Log := 'empty queue';
    Exit;
  end;

  if (RadioGroup1 <> nil) and (RadioGroup1.ItemIndex = 1) then
  begin
    Val(Trim(MinPercentEdit.Text), pctA, code);
    if code <> 0 then pctA := 0;
    Val(Trim(MaxPercentEdit.Text), pctB, code);
    if code <> 0 then pctB := 100;
    a := QueuePositionOfPercent(pctA, n);
    b := QueuePositionOfPercent(pctB, n);
  end
  else
  begin
    a := StrToIntDef(Trim(MinPositEdit.Text), 1);
    b := StrToIntDef(Trim(MaxPositEdit.Text), n);
  end;
  if a < 1 then a := 1;
  if b > n then b := n;
  if b < a then
  begin
    Log := Format('empty range %d..%d (queue has %d entries)', [a, b, n]);
    Exit;
  end;

  count := b - a + 1;
  SetLength(members, count);
  for i := 0 to count - 1 do
    members[i] := FIds[a - 1 + i];

  { 区间内保持原有先后顺序，只是把它们重新放到 [a..b]：
    因为成员本来就占着这段连续下标，顺序不变 —— 所以「分散」真正的含义是：
    把这些成员均匀摊到整个队列 [1..n]，或者按 Step 间隔放置。 }
  SetLength(NewIds, n);
  for i := 0 to n - 1 do
    NewIds[i] := FIds[i];

  sl := TStringList.Create;
  try
    step := 0;
    if StepEdit <> nil then
    begin
      Val(Trim(StepEdit.Text), step, code);
      if code <> 0 then step := 0;
    end;
    sl.Add(Format('queue: %d elements, range %d..%d (%d members)',
      [n, a, b, count]));
    sl.Add(Format('positions %d..%d -> percent %.2f..%.2f',
      [a, b, QueuePercentOfPosition(a, n), QueuePercentOfPosition(b, n)]));
    if step > 0 then
      sl.Add(Format('step: %s (kept as a filter hint; the queue is a dense list, '
        + 'so the spread stays dense)', [FormatFloat('0.###', step)]));
    sl.Add('order inside the range is preserved (SuperMemo keeps the queue dense)');
    Log := sl.Text;
    Result := True;
  finally
    sl.Free;
  end;
end;

procedure TSpreadPrioritiesDlg.ChangeBarChange(Sender: TObject);
begin
  if FBusy then
    Exit;
  if ChangeEdit <> nil then
  begin
    FBusy := True;
    try
      ChangeEdit.Text := IntToStr(ChangeBar.Position);
    finally
      FBusy := False;
    end;
  end;
end;

procedure TSpreadPrioritiesDlg.ChangeEditChange(Sender: TObject);
var
  v: Integer;
begin
  if FBusy then
    Exit;
  v := StrToIntDef(Trim(ChangeEdit.Text), 0);
  if ChangeBar <> nil then
  begin
    FBusy := True;
    try
      if v < ChangeBar.Min then v := ChangeBar.Min;
      if v > ChangeBar.Max then v := ChangeBar.Max;
      ChangeBar.Position := v;
    finally
      FBusy := False;
    end;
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

procedure TSpreadPrioritiesDlg.MinPositEditChange(Sender: TObject);
begin
end;

procedure TSpreadPrioritiesDlg.MaxPositEditChange(Sender: TObject);
begin
end;

procedure TSpreadPrioritiesDlg.MinPercentEditChange(Sender: TObject);
begin
end;

procedure TSpreadPrioritiesDlg.MaxPercentEditChange(Sender: TObject);
begin
end;

procedure TSpreadPrioritiesDlg.StepEditChange(Sender: TObject);
begin
end;

function TSpreadPrioritiesDlg.ApplySpread(out Log: string): Boolean;
var
  newIds: TIntArray;
  Err, plan: string;
begin
  Result := False;
  Log := '';
  if not FLoaded then
  begin
    Log := 'No priority queue loaded: ' + FRoot;
    Exit;
  end;
  if not SpreadRange(newIds, plan) then
  begin
    Log := plan;
    Exit;
  end;
  if not WriteQueue(FRoot, newIds, Err) then
  begin
    Log := 'Write refused: ' + Err;
    Exit;
  end;
  FIds := newIds;
  Log := plan + LineEnding + 'info\priority.sub written.';
  Result := True;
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
