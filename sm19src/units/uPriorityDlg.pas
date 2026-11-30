unit uPriorityDlg;
{$mode objfpc}{$H+}

{ 元素优先级对话框（对应原版 Alt+P 的 TPriorityDlg，窗口标题 "Element Priority"）。

  ── info\priority.sub 的语义（实测，见报告） ──────────────────────────
  4 字节小端 int32 数组，元素 id = 槽位 = ElementInfo.dat 记录下标 + 1：

      priority.sub = [8, 9, 10, 11, 7, 6, 5, 3, 4, 2, 1]   (EXTEST, 11 个活元素)

  * 下标 0 = 队首 = 最高优先级；覆盖全部「活」元素（title ≠ -1），空槽不在里面；
  * Position = 下标 + 1；
  * Percent  = 100 * 下标 / (总数 - 1)（总数 ≤ 1 时为 0）；
  * Before / After = 同一个数组里相邻的两个元素。

  证据（在 F:\Projects\逆向\run3 的原版隔离副本上做的）：
    1) 把 priority.sub 换成 [1..11] 后启动原版：Concept #1 显示 Position 1 /
       Percent 0 / After: Topic #2（数组里紧跟其后的是 2）；
    2) 换回原版自带的 [8,9,10,11,7,6,5,3,4,2,1]：Concept #1 变成 Position 11 /
       Percent 100 / Before: Topic #2 / After: '-'，滑块跑到最右；
    3) 在原版对话框里改位置并 OK，priority.sub 立刻被整表重写成
       [1, 8, 9, 10, 11, 7, 6, 5, 3, 4, 2]（元素挪到队首、其余顺移）。

  ── 写盘 ──────────────────────────────────────────────────────────────
  只在用户按 OK 且位置真的变了时写：先做成员集合校验（必须恰好等于活元素集合，
  不许重复、不许越界），再走 smextract.CommitFiles 两阶段落盘。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls,
  ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList,
  Calendar, LCLType, LCLIntf, LResources,
  compat, smactions, smcollection, smsched, smnumcodec, uElParamDlg;

type
  TPriorityDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    Before: TLabel;
    After: TLabel;
    Label5: TLabel;
    Label6: TLabel;
    Label7: TLabel;
    GoAfter: TSpeedButton;
    GoBefore: TSpeedButton;
    Label3: TLabel;
    IntervalBtn: TSpeedButton;
    GoThis: TSpeedButton;
    This: TLabel;
    PaintBox1: TPaintBox;
    OK: TBitBtn;
    Cancel: TBitBtn;
    TrackBar1: TTrackBar;
    PositionEdit: TEdit;
    PercentEdit: TEdit;
    FI: TEdit;
    AF: TEdit;
    Ordinal: TEdit;
    IntervalEdit: TEdit;
    PositUpDown: TUpDown;
    BitBtn1: TBitBtn;
    PopupMenu1: TPopupMenu;
    MIIncrease: TMenuItem;
    MIDecrease: TMenuItem;
    N1: TMenuItem;
    InvPercent1: TMenuItem;
    InvPosition1: TMenuItem;
    InvInterval1: TMenuItem;
    procedure FormCreate(Sender: TObject);
    procedure FormHide(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GoAfterClick(Sender: TObject);
    procedure GoBeforeClick(Sender: TObject);
    procedure GoThisClick(Sender: TObject);
    procedure IntervalBtnClick(Sender: TObject);
    procedure InvInterval1Click(Sender: TObject);
    procedure InvPercent1Click(Sender: TObject);
    procedure InvPosition1Click(Sender: TObject);
    procedure MIDecreaseClick(Sender: TObject);
    procedure MIIncreaseClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
    procedure PercentEditChange(Sender: TObject);
    procedure PositUpDownMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PositionEditChange(Sender: TObject);
    procedure TrackBar1Change(Sender: TObject);
  private
    FRoot: string;
    FElemId: Integer;
    FIds: TIntArray;
    FLoaded: Boolean;
    FBusy: Boolean;
    FLoadPos: Integer;
    FAF: Double;
    FInterval: Double;
    FOrdinal: Double;
    procedure LoadPriority;
    procedure SyncNow(APosition: Integer);
    procedure SyncFromPosition(APosition: Integer);
    procedure PaintGradient;
    function DescribeId(AId: Integer): string;
    procedure ClearNeighbours(AAfter: Boolean);
  public
    function SavePriority: Boolean;
    property Loaded: Boolean read FLoaded;
    property PriorityIds: TIntArray read FIds;
  end;

var
  PriorityDlg: TPriorityDlg;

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


var
  { 渐变条上这些位置的颜色（0..1），与原版一样 红 -> 黄 -> 绿 -> 青 -> 蓝 }
  GRAD_STOPS: array[0..4] of TColor = (clRed, clYellow, clLime, clAqua, clBlue);

function GradColor(T: Double): TColor;
var
  seg: Integer;
  f: Double;
  c1, c2: TColor;
  r1, g1, b1, r2, g2, b2: Byte;
begin
  if T < 0 then T := 0;
  if T > 1 then T := 1;
  seg := Trunc(T * 4);
  if seg > 3 then seg := 3;
  f := T * 4 - seg;
  c1 := GRAD_STOPS[seg];
  c2 := GRAD_STOPS[seg + 1];
  r1 := GetRValue(c1); g1 := GetGValue(c1); b1 := GetBValue(c1);
  r2 := GetRValue(c2); g2 := GetGValue(c2); b2 := GetBValue(c2);
  Result := RGB(Round(r1 + (r2 - r1) * f), Round(g1 + (g2 - g1) * f),
    Round(b1 + (b2 - b1) * f));
end;

procedure TPriorityDlg.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FBusy := False;
  FIds := nil;
end;

procedure TPriorityDlg.FormHide(Sender: TObject);
begin
end;

procedure TPriorityDlg.ClearNeighbours(AAfter: Boolean);
begin
  if AAfter then
  begin
    if After <> nil then After.Caption := '-';
  end
  else if Before <> nil then
    Before.Caption := '-';
end;

function TPriorityDlg.DescribeId(AId: Integer): string;
var
  rec: TBytes;
  Err: string;
  t: Byte;
  title: string;
begin
  Result := '#' + IntToStr(AId);
  if not ReadElementRec(FRoot, AId, rec, Err) then
    Exit;
  t := rec[EP_TYPE];
  title := ElementTitleText(FRoot, GetI32(rec, EP_TITLEID));
  if Length(title) > 60 then
    title := Copy(title, 1, 60) + '...';
  Result := Format('%s %d: %s', [TypeNameOf(t), AId, title]);
end;

procedure TPriorityDlg.LoadPriority;
var
  rec: TBytes;
  Err: string;
  pos: Integer;
begin
  FRoot := DlgRoot;
  FElemId := DlgElementId;
  FLoaded := False;
  FIds := nil;
  FBusy := True;
  try
    if (FRoot = '') or (not ReadElementRec(FRoot, FElemId, rec, Err)) then
    begin
      if This <> nil then
        This.Caption := 'Current: (no element)   ' + FRoot;
      if PositionEdit <> nil then PositionEdit.Text := '-';
      if PercentEdit <> nil then PercentEdit.Text := '-';
      Exit;
    end;
    if not ReadQueue(FRoot, FIds) then
    begin
      if This <> nil then
        This.Caption := 'Current: info\priority.sub missing or unreadable';
      Exit;
    end;
    FAF := DecodeAF(BytesOf(rec, EP_AF, SM_NUM_SIZE));
    FInterval := DecodeAF(BytesOf(rec, EP_INTERVAL, SM_NUM_SIZE));
    FOrdinal := DecodeOrdinal(BytesOf(rec, EP_ORDINAL, SM_NUM_SIZE));

    pos := QueuePositionOf(FIds, FElemId);
    FLoadPos := pos;
    if (TrackBar1 <> nil) then
    begin
      TrackBar1.Min := 1;
      TrackBar1.Max := Max(1, Length(FIds));
      TrackBar1.Frequency := Max(1, Length(FIds) div 10);
    end;
    if (PositUpDown <> nil) then
    begin
      PositUpDown.Min := 1;
      PositUpDown.Max := Max(1, Length(FIds));
    end;

    SyncNow(pos);

    if AF <> nil then AF.Text := FormatFloat('0.000', FAF);
    if Ordinal <> nil then Ordinal.Text := FormatFloat('0.###', FOrdinal);
    if IntervalEdit <> nil then IntervalEdit.Text := FormatDays(FInterval);
    if FI <> nil then FI.Text := '10';
    if This <> nil then
      This.Caption := 'Current: ' + DescribeId(FElemId);
    FLoaded := pos > 0;
  finally
    FBusy := False;
  end;
end;

procedure TPriorityDlg.SyncFromPosition(APosition: Integer);
begin
  if FBusy then
    Exit;
  SyncNow(APosition);
end;

{ 真正干活的那个：不查 FBusy，LoadPriority 在装填过程中直接调它 }
procedure TPriorityDlg.SyncNow(APosition: Integer);
var
  total, idx: Integer;
begin
  FBusy := True;
  try
    total := Length(FIds);
    if total = 0 then
      Exit;
    if APosition < 1 then APosition := 1;
    if APosition > total then APosition := total;
    idx := APosition - 1;

    if PositionEdit <> nil then
      PositionEdit.Text := IntToStr(APosition);
    if PercentEdit <> nil then
      PercentEdit.Text := FormatFloat('0.00', QueuePercentOfPosition(APosition, total));
    if TrackBar1 <> nil then
      TrackBar1.Position := APosition;
    if PositUpDown <> nil then
      PositUpDown.Position := APosition;

    if Before <> nil then
      if idx > 0 then
        Before.Caption := 'Before: ' + DescribeId(FIds[idx - 1])
      else
        Before.Caption := '-';
    if After <> nil then
      if idx < total - 1 then
        After.Caption := 'After: ' + DescribeId(FIds[idx + 1])
      else
        After.Caption := '-';
    if Label5 <> nil then
      Label5.Caption := Format('%d..%d', [1, total]);
  finally
    FBusy := False;
  end;
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
end;

procedure TPriorityDlg.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  LoadPriority;
end;

procedure TPriorityDlg.PaintBox1Paint(Sender: TObject);
begin
  PaintGradient;
end;

procedure TPriorityDlg.PaintGradient;
var
  x, w, h: Integer;
begin
  if PaintBox1 = nil then
    Exit;
  w := PaintBox1.Width;
  h := PaintBox1.Height;
  for x := 0 to w - 1 do
  begin
    PaintBox1.Canvas.Pen.Color := GradColor(x / Max(1, w - 1));
    PaintBox1.Canvas.MoveTo(x, 0);
    PaintBox1.Canvas.LineTo(x, h);
  end;
  { 当前优先级位置的指示块 }
  if (Length(FIds) > 1) and FLoaded then
  begin
    x := Round((QueuePositionOf(FIds, FElemId) - 1) / (Length(FIds) - 1) * (w - 1));
    PaintBox1.Canvas.Brush.Color := clWhite;
    PaintBox1.Canvas.Pen.Color := clBlack;
    PaintBox1.Canvas.Rectangle(x - 3, 0, x + 4, Min(h, 8));
  end;
end;

procedure TPriorityDlg.PositionEditChange(Sender: TObject);
var
  v, code: Integer;
begin
  if FBusy then
    Exit;
  Val(Trim(PositionEdit.Text), v, code);
  if code <> 0 then
    Exit;
  SyncFromPosition(v);
end;

procedure TPriorityDlg.PercentEditChange(Sender: TObject);
var
  pct: Double;
  code: Integer;
begin
  if FBusy then
    Exit;
  Val(Trim(PercentEdit.Text), pct, code);
  if code <> 0 then
    Exit;
  SyncFromPosition(QueuePositionOfPercent(pct, Length(FIds)));
end;

procedure TPriorityDlg.TrackBar1Change(Sender: TObject);
begin
  if FBusy then
    Exit;
  SyncFromPosition(TrackBar1.Position);
end;

procedure TPriorityDlg.PositUpDownMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  { 上下箭头已经由 TUpDown 自己改 Position，这里只要把界面同步回去 }
  if FBusy then
    Exit;
  SyncFromPosition(PositUpDown.Position);
end;

procedure TPriorityDlg.MIIncreaseClick(Sender: TObject);
var
  p: Integer;
begin
  p := StrToIntDef(Trim(PositionEdit.Text), 1);
  SyncFromPosition(p - 1);
end;

procedure TPriorityDlg.MIDecreaseClick(Sender: TObject);
var
  p: Integer;
begin
  p := StrToIntDef(Trim(PositionEdit.Text), 1);
  SyncFromPosition(p + 1);
end;

procedure TPriorityDlg.GoBeforeClick(Sender: TObject);
var
  p: Integer;
begin
  p := StrToIntDef(Trim(PositionEdit.Text), 1);
  SyncFromPosition(p - 1);
end;

procedure TPriorityDlg.GoAfterClick(Sender: TObject);
var
  p: Integer;
begin
  p := StrToIntDef(Trim(PositionEdit.Text), 1);
  SyncFromPosition(p + 1);
end;

procedure TPriorityDlg.GoThisClick(Sender: TObject);
begin
  SyncFromPosition(QueuePositionOf(FIds, FElemId));
end;

procedure TPriorityDlg.IntervalBtnClick(Sender: TObject);
var
  iv: Double;
  code: Integer;
begin
  Val(Trim(IntervalEdit.Text), iv, code);
  if code <> 0 then
    iv := 0;
  IntervalEdit.Text := FormatDays(iv + 1);
end;

procedure TPriorityDlg.InvPosition1Click(Sender: TObject);
var
  ids: TIntArray;
  i, n: Integer;
begin
  { 反转优先级顺序（队首 <-> 队尾） }
  if Length(FIds) = 0 then
    Exit;
  n := Length(FIds);
  SetLength(ids, n);
  for i := 0 to n - 1 do
    ids[i] := FIds[n - 1 - i];
  FIds := ids;
  SyncFromPosition(QueuePositionOf(FIds, FElemId));
end;

procedure TPriorityDlg.InvPercent1Click(Sender: TObject);
var
  pct: Double;
begin
  { Percent 取反：0 <-> 100 }
  pct := 100.0 - QueuePercentOfPosition(QueuePositionOf(FIds, FElemId), Length(FIds));
  SyncFromPosition(QueuePositionOfPercent(pct, Length(FIds)));
end;

procedure TPriorityDlg.InvInterval1Click(Sender: TObject);
var
  iv: Double;
  code: Integer;
begin
  Val(Trim(IntervalEdit.Text), iv, code);
  if code <> 0 then
    Exit;
  if iv <= 0 then
    IntervalEdit.Text := FormatDays(1)
  else
    IntervalEdit.Text := FormatDays(1 / iv);
end;

function TPriorityDlg.SavePriority: Boolean;
var
  newIds: TIntArray;
  pos: Integer;
  Err: string;
begin
  Result := False;
  if not FLoaded then
  begin
    MessageDlg('Element priority',
      'Nothing to save: no element or no info\priority.sub.', mtWarning, [mbOK], 0);
    Exit;
  end;
  pos := StrToIntDef(Trim(PositionEdit.Text), FLoadPos);
  if not QueueMove(FIds, FElemId, pos, newIds) then
  begin
    MessageDlg('Element priority',
      Format('Cannot move element %d: it is not in the priority queue.', [FElemId]),
      mtError, [mbOK], 0);
    Exit;
  end;
  if not WriteQueue(FRoot, newIds, Err) then
  begin
    MessageDlg('Element priority', 'Write failed: ' + Err, mtError, [mbOK], 0);
    Exit;
  end;
  FIds := newIds;
  Result := True;
end;

procedure TPriorityDlg.OKClick(Sender: TObject);
begin
  SavePriority;
end;

initialization
  if GetClass('TPriorityDlg') = nil then
    RegisterClass(TPriorityDlg);

end.
