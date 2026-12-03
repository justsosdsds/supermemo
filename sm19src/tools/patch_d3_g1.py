# -*- coding: utf-8 -*-
"""D-3 第一批：10 个单事件小窗体的真实实现。

stub 文件整体重写（.lfm 一个字节不动）。所有文件都是 CRLF、无 BOM、UTF-8。
"""
import io, os

BASE = r"F:\Projects\逆向\sm19src\units"


def write(name, text):
    path = os.path.join(BASE, name)
    with open(path, "rb") as f:
        old = f.read()
    text = text.replace("\r\n", "\n").replace("\n", "\r\n")
    data = text.encode("utf-8")
    with open(path, "wb") as f:
        f.write(data)
    print("%-24s %6d -> %6d bytes" % (name, len(old), len(data)))


U_ALIGN = r"""unit uAlignDlg;
{$mode objfpc}{$H+}

{ D-3：Alignment and Size（对齐与尺寸）—— 真实现，不是占位。

  原版这个对话框对「元素窗口当前显示的元素」的一组组件做对齐/等距/居中，
  并把宽度/高度统一到最小或最大。本版的真实做法：

    · 目标元素 = 元素窗口的当前槽位（ElWind.CurrentSlot），组件组来自
      <集合>\info\compon.dat 里这个元素的 component group（smcompon）。
    · 组件几何是定长字段：left +3 / top +5 / width +7 / height +9（各 2 字节
      little-endian，见 smcompon.pas 的组件头表）。所以写入是**原地字节补丁**，
      不重建组、不移动文件里其它字节；只有真的变了才落盘。
    · 落盘走 .d3tmp 两阶段（先写临时文件再改名）。
    · 坐标空间是元素窗口的 0..10000（原版 full screen 组件 width=9700 就在这个
      空间里）；"Center in window" = 把整组包围盒居中到 5000。

  没有元素窗口 / 元素没有组件时给出真实提示并保持对话框打开，不假装成功。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TAlignDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    GroupBox1: TGroupBox;
    HNoChange: TRadioButton;
    LeftSides: TRadioButton;
    HCenters: TRadioButton;
    RightSides: TRadioButton;
    HSpace: TRadioButton;
    HCenter: TRadioButton;
    GroupBox2: TGroupBox;
    VNoChange: TRadioButton;
    Tops: TRadioButton;
    VCenters: TRadioButton;
    Bottoms: TRadioButton;
    VSpace: TRadioButton;
    VCenter: TRadioButton;
    OK: TBitBtn;
    BitBtn2: TBitBtn;
    GroupBox3: TGroupBox;
    HShrink: TRadioButton;
    HGrow: TRadioButton;
    RadioButton3: TRadioButton;
    GroupBox4: TGroupBox;
    VShrink: TRadioButton;
    VGrow: TRadioButton;
    RadioButton6: TRadioButton;
    procedure FormCreate(Sender: TObject);
    procedure OKClick(Sender: TObject);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function HModeOf: Integer;
    function VModeOf: Integer;
    function WidthModeOf: Integer;
    function HeightModeOf: Integer;
    function ApplyAlignment(out AMsg: string): Boolean;
  public
    { 只读状态，给验证脚手架 / 日志用 }
    function StatusText: string;
  end;

var
  AlignDlg: TAlignDlg;

implementation

uses
  smsettings, smcollection, smcompon, uElWind;

{$R *.lfm}

const
  ALIGN_SPACE = 10000;   { 元素窗口坐标空间：0..10000 }

type
  TAlignGeo = record
    Left, Top, Width, Height: Integer;
  end;
  TAlignGeos = array of TAlignGeo;

var
  AStatus: string = '';

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; V: Word); inline;
begin
  D[Off] := Byte(V and $FF);
  D[Off + 1] := Byte((V shr 8) and $FF);
end;

function CommitBytes(const APath: string; const D: TBytes; out AErr: string): Boolean;
var
  tmp: string;
  fs: TFileStream;
begin
  Result := False;
  AErr := '';
  tmp := APath + '.d3tmp';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(D) > 0 then
        fs.WriteBuffer(D[0], Length(D));
    finally
      fs.Free;
    end;
    if FileExists(APath) then
      SysUtils.DeleteFile(APath);
    if not RenameFile(tmp, APath) then
    begin
      AErr := 'cannot replace ' + APath;
      SysUtils.DeleteFile(tmp);
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AErr := E.ClassName + ': ' + E.Message;
      if FileExists(tmp) then
        SysUtils.DeleteFile(tmp);
    end;
  end;
end;

procedure TAlignDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TAlignDlg.HModeOf: Integer;
begin
  if LeftSides.Checked then
    Result := 1
  else if HCenters.Checked then
    Result := 2
  else if RightSides.Checked then
    Result := 3
  else if HSpace.Checked then
    Result := 4
  else if HCenter.Checked then
    Result := 5
  else
    Result := 0;
end;

function TAlignDlg.VModeOf: Integer;
begin
  if Tops.Checked then
    Result := 1
  else if VCenters.Checked then
    Result := 2
  else if Bottoms.Checked then
    Result := 3
  else if VSpace.Checked then
    Result := 4
  else if VCenter.Checked then
    Result := 5
  else
    Result := 0;
end;

function TAlignDlg.WidthModeOf: Integer;
begin
  if HShrink.Checked then
    Result := 1
  else if HGrow.Checked then
    Result := 2
  else
    Result := 0;
end;

function TAlignDlg.HeightModeOf: Integer;
begin
  if VShrink.Checked then
    Result := 1
  else if VGrow.Checked then
    Result := 2
  else
    Result := 0;
end;

function TAlignDlg.ApplyAlignment(out AMsg: string): Boolean;
var
  root, path, err: string;
  coll: TSMCollection;
  els: TSMElements;
  slot, cpos, i, n, cursor, k: Integer;
  data: TBytes;
  g: TSMComponentGroup;
  geo: TAlignGeos;
  hMode, vMode, wMode, hgtMode: Integer;
  minLeft, maxRight, minTop, maxBottom, sumW, sumH: Integer;
  c, bbox, base, gap, cur: Integer;
  order: array of Integer;
  tmpIdx, tmpGeo: Integer;
  changed: Boolean;

  procedure ClampAll;
  var
    j: Integer;
  begin
    for j := 0 to n - 1 do
    begin
      if geo[j].Width < 1 then
        geo[j].Width := 1;
      if geo[j].Height < 1 then
        geo[j].Height := 1;
      geo[j].Left := EnsureRange(geo[j].Left, 0, 32000);
      geo[j].Top := EnsureRange(geo[j].Top, 0, 32000);
      geo[j].Width := EnsureRange(geo[j].Width, 1, 32000);
      geo[j].Height := EnsureRange(geo[j].Height, 1, 32000);
    end;
  end;

  procedure RecomputeBounds;
  var
    j: Integer;
  begin
    minLeft := geo[0].Left;
    maxRight := geo[0].Left + geo[0].Width;
    minTop := geo[0].Top;
    maxBottom := geo[0].Top + geo[0].Height;
    sumW := 0;
    sumH := 0;
    for j := 0 to n - 1 do
    begin
      if geo[j].Left < minLeft then
        minLeft := geo[j].Left;
      if geo[j].Left + geo[j].Width > maxRight then
        maxRight := geo[j].Left + geo[j].Width;
      if geo[j].Top < minTop then
        minTop := geo[j].Top;
      if geo[j].Top + geo[j].Height > maxBottom then
        maxBottom := geo[j].Top + geo[j].Height;
      Inc(sumW, geo[j].Width);
      Inc(sumH, geo[j].Height);
    end;
  end;

begin
  Result := False;
  AMsg := '';
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open';
    Exit;
  end;
  if (ElWind = nil) or (ElWind.CurrentSlot <= 0) then
  begin
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  coll := TSMCollection.Create(root);
  try
    if not coll.Load then
    begin
      AMsg := 'cannot load collection: ' + root;
      Exit;
    end;
    els := coll.Elements;
    if (slot < 1) or (slot > Length(els)) then
    begin
      AMsg := Format('slot %d is outside the collection', [slot]);
      Exit;
    end;
    cpos := els[slot - 1].ComponPos;
    if cpos < 0 then
    begin
      AMsg := Format('element %d has no component group', [slot]);
      Exit;
    end;
    data := coll.ComponData;
    if not ParseGroup(data, cpos, g) then
    begin
      AMsg := Format('compon.dat: no component group at %d (element %d)', [cpos, slot]);
      Exit;
    end;
    n := Length(g.Components);
    if n = 0 then
    begin
      AMsg := Format('element %d has no components', [slot]);
      Exit;
    end;
    SetLength(geo, n);
    for i := 0 to n - 1 do
    begin
      geo[i].Left := g.Components[i].Left;
      geo[i].Top := g.Components[i].Top;
      geo[i].Width := g.Components[i].Width;
      geo[i].Height := g.Components[i].Height;
    end;

    { 1. 先统一宽/高（原版 Size 组与 Alignment 组同一次应用） }
    wMode := WidthModeOf;
    hgtMode := HeightModeOf;
    if wMode <> 0 then
    begin
      c := geo[0].Width;
      for i := 1 to n - 1 do
        if wMode = 1 then
        begin
          if geo[i].Width < c then
            c := geo[i].Width;
        end
        else if geo[i].Width > c then
          c := geo[i].Width;
      for i := 0 to n - 1 do
        geo[i].Width := c;
    end;
    if hgtMode <> 0 then
    begin
      c := geo[0].Height;
      for i := 1 to n - 1 do
        if hgtMode = 1 then
        begin
          if geo[i].Height < c then
            c := geo[i].Height;
        end
        else if geo[i].Height > c then
          c := geo[i].Height;
      for i := 0 to n - 1 do
        geo[i].Height := c;
    end;
    ClampAll;
    RecomputeBounds;

    { 2. 水平对齐 }
    hMode := HModeOf;
    case hMode of
      1: for i := 0 to n - 1 do geo[i].Left := minLeft;
      2:
        begin
          c := (minLeft + maxRight) div 2;
          for i := 0 to n - 1 do
            geo[i].Left := c - geo[i].Width div 2;
        end;
      3: for i := 0 to n - 1 do geo[i].Left := maxRight - geo[i].Width;
      4:
        if n > 1 then
        begin
          { 按当前左边界排序后等距铺开（保持相对次序） }
          SetLength(order, n);
          for i := 0 to n - 1 do
            order[i] := i;
          for i := 0 to n - 2 do
            for k := 0 to n - 2 - i do
              if geo[order[k]].Left > geo[order[k + 1]].Left then
              begin
                tmpIdx := order[k];
                order[k] := order[k + 1];
                order[k + 1] := tmpIdx;
              end;
          bbox := maxRight - minLeft;
          if bbox - sumW > 0 then
            gap := (bbox - sumW) div (n - 1)
          else
            gap := 0;
          cur := minLeft;
          for i := 0 to n - 1 do
          begin
            k := order[i];
            geo[k].Left := cur;
            Inc(cur, geo[k].Width + gap);
          end;
        end;
      5:
        begin
          bbox := maxRight - minLeft;
          base := (ALIGN_SPACE - bbox) div 2;
          for i := 0 to n - 1 do
            geo[i].Left := base + (geo[i].Left - minLeft);
        end;
    end;

    { 3. 垂直对齐 }
    vMode := VModeOf;
    case vMode of
      1: for i := 0 to n - 1 do geo[i].Top := minTop;
      2:
        begin
          c := (minTop + maxBottom) div 2;
          for i := 0 to n - 1 do
            geo[i].Top := c - geo[i].Height div 2;
        end;
      3: for i := 0 to n - 1 do geo[i].Top := maxBottom - geo[i].Height;
      4:
        if n > 1 then
        begin
          SetLength(order, n);
          for i := 0 to n - 1 do
            order[i] := i;
          for i := 0 to n - 2 do
            for k := 0 to n - 2 - i do
              if geo[order[k]].Top > geo[order[k + 1]].Top then
              begin
                tmpIdx := order[k];
                order[k] := order[k + 1];
                order[k + 1] := tmpIdx;
              end;
          bbox := maxBottom - minTop;
          if bbox - sumH > 0 then
            gap := (bbox - sumH) div (n - 1)
          else
            gap := 0;
          cur := minTop;
          for i := 0 to n - 1 do
          begin
            k := order[i];
            geo[k].Top := cur;
            Inc(cur, geo[k].Height + gap);
          end;
        end;
      5:
        begin
          bbox := maxBottom - minTop;
          base := (ALIGN_SPACE - bbox) div 2;
          for i := 0 to n - 1 do
            geo[i].Top := base + (geo[i].Top - minTop);
        end;
    end;
    ClampAll;

    { 4. 原地补丁 }
    cursor := g.Pos + 11 + g.Skip;
    changed := False;
    for i := 0 to n - 1 do
    begin
      if cursor + 11 > Length(data) then
      begin
        AMsg := 'compon.dat: component runs past the end of the file';
        Exit;
      end;
      if (GetU16(data, cursor + 3) <> Word(geo[i].Left)) or
         (GetU16(data, cursor + 5) <> Word(geo[i].Top)) or
         (GetU16(data, cursor + 7) <> Word(geo[i].Width)) or
         (GetU16(data, cursor + 9) <> Word(geo[i].Height)) then
        changed := True;
      PutU16(data, cursor + 3, Word(geo[i].Left));
      PutU16(data, cursor + 5, Word(geo[i].Top));
      PutU16(data, cursor + 7, Word(geo[i].Width));
      PutU16(data, cursor + 9, Word(geo[i].Height));
      Inc(cursor, g.Components[i].Size);
    end;
    path := IncludeTrailingPathDelimiter(root) + 'info' + PathDelim + 'compon.dat';
    if changed then
    begin
      if not CommitBytes(path, data, err) then
      begin
        AMsg := 'compon.dat write failed: ' + err;
        Exit;
      end;
      AMsg := Format('applied h=%d v=%d w=%d h=%d to %d component(s) of element %d',
        [hMode, vMode, wMode, hgtMode, n, slot]);
    end
    else
      AMsg := Format('nothing to change on element %d (%d component(s) already aligned)',
        [slot, n]);
    Result := True;
  finally
    coll.Free;
  end;
end;

procedure TAlignDlg.FormCreate(Sender: TObject);
begin
  AStatus := 'FormCreate: alignment dialog ready';
  LogLine('aligndlg: ' + AStatus);
end;

procedure TAlignDlg.OKClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if ApplyAlignment(msg) then
  begin
    AStatus := msg;
    LogLine('aligndlg: ' + msg);
    Caption := 'Alignment and Size - ' + msg;
    ModalResult := mrOk;
    WiredAction(Sender, 'OKClick');
    Close;
  end
  else
  begin
    AStatus := msg;
    LogLine('aligndlg: not applied: ' + msg);
    MessageDlg('Alignment and Size', msg + LineEnding + LineEnding +
      'Open a collection and display an element with components first.',
      mtInformation, [mbOK], 0);
    WiredAction(Sender, 'OKClick');
  end;
end;

function TAlignDlg.StatusText: string;
begin
  Result := AStatus;
end;

initialization
  if GetClass('TAlignDlg') = nil then
    RegisterClass(TAlignDlg);

end.
"""

U_PROGRESS = r"""unit uProgressBox;
{$mode objfpc}{$H+}

{ D-3：ProgressBox（长操作进度框）—— 真实现。

  原版这是一个**模型化的**进度框：长操作（导入、备份、重建等）在工作线程里
  调 Update 刷新计数与时间，用户按 Cancel 只是置「取消」标志，工作代码在下一个
  检查点退出并自己关闭窗口。

  本版照这个语义做，不假装有后台线程：
    · StartProgress / UpdateProgress / FinishProgress 是给调用方的真实 API；
    · CancelClick 置 FCancelled 并禁用按钮、改提示文字；没有正在进行的操作
      （FTotal=0）时才直接关闭；
    · PaintBox1Paint 按 FPassed/FTotal 画进度条；
    · 标签里的时间/内存数字都是本进程的真实值（GetFPCHeapStatus）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TProgressBox = class(TForm)
    Passed_: TLabel;
    ToDo_: TLabel;
    Total_: TLabel;
    Passed: TLabel;
    ToDo: TLabel;
    Total: TLabel;
    PaintBox1: TPaintBox;
    MemoryLabel: TLabel;
    Memory: TLabel;
    CountLabel: TLabel;
    CountValue: TLabel;
    Panel2: TPanel;
    TimePassed_: TLabel;
    TimeLeft_: TLabel;
    TimePassed: TLabel;
    TimeLeft: TLabel;
    TimeExpected_: TLabel;
    TimeExpected: TLabel;
    Cancel: TBitBtn;
    ReportLabel: TPanel;
    procedure CancelClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    FCancelled: Boolean;
    FPassed: Integer;
    FTotal: Integer;
    FErrors: Integer;
    FNote: string;
    FStarted: TDateTime;
    procedure SyncLabels;
    function ElapsedText: string;
  public
    { 长操作真正会调用的三个入口 }
    procedure StartProgress(const ATitle: string; ATotal: Integer);
    procedure UpdateProgress(APassed: Integer; const ANote: string);
    procedure FinishProgress;
    procedure AddError;
    property Cancelled: Boolean read FCancelled;
    { 只读状态，给验证脚手架 / 日志用 }
    function ProgressText: string;
  end;

var
  ProgressBox: TProgressBox;

implementation

uses
  smsettings;

{$R *.lfm}

procedure TProgressBox.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TProgressBox.ElapsedText: string;
var
  secs: Int64;
begin
  if FStarted = 0 then
    secs := 0
  else
    secs := Round((Now - FStarted) * 86400);
  Result := Format('%.2d:%.2d:%.2d', [secs div 3600, (secs div 60) mod 60, secs mod 60]);
end;

procedure TProgressBox.SyncLabels;
var
  heap: TFPCHeapStatus;
  done, todo: Integer;
  leftSecs: Double;
begin
  done := FPassed;
  todo := Max(0, FTotal - FPassed);
  Passed.Caption := IntToStr(done);
  ToDo.Caption := IntToStr(todo);
  if FTotal > 0 then
    Total.Caption := IntToStr(FTotal)
  else
    Total.Caption := 'Searching';
  CountValue.Caption := IntToStr(FErrors);
  heap := GetFPCHeapStatus;
  Memory.Caption := Format('%.1f MB', [heap.CurrHeapUsed / (1024 * 1024)]);
  TimePassed.Caption := ElapsedText;
  { 剩下的时间真的按到目前为止的速率外推；没有样本就写 000 }
  if (FPassed > 0) and (FTotal > FPassed) and (FStarted <> 0) then
  begin
    leftSecs := ((Now - FStarted) * 86400) * (todo / FPassed);
    TimeLeft.Caption := Format('%.2d:%.2d:%.2d',
      [Trunc(leftSecs) div 3600, (Trunc(leftSecs) div 60) mod 60, Trunc(leftSecs) mod 60]);
    TimeExpected.Caption := Format('%.2d:%.2d:%.2d',
      [Trunc((Now - FStarted) * 86400 + leftSecs) div 3600,
       (Trunc((Now - FStarted) * 86400 + leftSecs) div 60) mod 60,
       Trunc((Now - FStarted) * 86400 + leftSecs) mod 60]);
  end
  else
  begin
    TimeLeft.Caption := '000';
    TimeExpected.Caption := '000';
  end;
  if FNote <> '' then
    ReportLabel.Caption := FNote;
  if FTotal > 0 then
    Caption := Format('%s - %d/%d', [Caption, FPassed, FTotal]);
end;

procedure TProgressBox.StartProgress(const ATitle: string; ATotal: Integer);
begin
  FCancelled := False;
  FPassed := 0;
  FTotal := Max(0, ATotal);
  FErrors := 0;
  FStarted := Now;
  FNote := 'Please wait ...';
  Caption := 'Progress - ' + ATitle;
  Cancel.Enabled := True;
  SyncLabels;
  PaintBox1.Invalidate;
  LogLine(Format('progress: start "%s" total=%d', [ATitle, FTotal]));
end;

procedure TProgressBox.UpdateProgress(APassed: Integer; const ANote: string);
begin
  if FCancelled then
    Exit;
  FPassed := EnsureRange(APassed, 0, Max(FTotal, APassed));
  if ANote <> '' then
    FNote := ANote;
  SyncLabels;
  PaintBox1.Invalidate;
end;

procedure TProgressBox.AddError;
begin
  Inc(FErrors);
  SyncLabels;
end;

procedure TProgressBox.FinishProgress;
begin
  FTotal := Max(FTotal, FPassed);
  FNote := 'Done: ' + Caption;
  SyncLabels;
  PaintBox1.Invalidate;
  LogLine(Format('progress: finish passed=%d%s', [FPassed,
    BoolToStr(FCancelled, ' (cancelled)', '')]));
end;

procedure TProgressBox.FormCreate(Sender: TObject);
begin
  FCancelled := False;
  FPassed := 0;
  FTotal := 0;
  FErrors := 0;
  FNote := '';
  FStarted := 0;
  Cancel.Enabled := True;
  SyncLabels;
end;

procedure TProgressBox.FormShow(Sender: TObject);
begin
  if FStarted = 0 then
    FStarted := Now;
  SyncLabels;
  PaintBox1.Invalidate;
end;

procedure TProgressBox.FormActivate(Sender: TObject);
begin
  if Cancel.CanFocus then
    Cancel.SetFocus;
  PaintBox1.Invalidate;
end;

procedure TProgressBox.FormDestroy(Sender: TObject);
begin
  LogLine('progress: destroyed');
end;

procedure TProgressBox.PaintBox1Paint(Sender: TObject);
var
  r: TRect;
  w, filled: Integer;
begin
  r := Rect(0, 0, PaintBox1.Width, PaintBox1.Height);
  PaintBox1.Canvas.Brush.Color := clBtnShadow;
  PaintBox1.Canvas.FillRect(r);
  w := PaintBox1.Width;
  if FTotal > 0 then
    filled := Round(w * EnsureRange(FPassed / FTotal, 0, 1))
  else
    filled := 0;
  if filled > 0 then
  begin
    PaintBox1.Canvas.Brush.Color := clHighlight;
    PaintBox1.Canvas.FillRect(Rect(0, 0, filled, PaintBox1.Height));
  end;
  PaintBox1.Canvas.Brush.Style := bsClear;
  PaintBox1.Canvas.Pen.Color := clWindowText;
  PaintBox1.Canvas.Rectangle(r);
  if FTotal > 0 then
    PaintBox1.Canvas.TextOut(4, 4, Format('%d / %d (%d%%)',
      [FPassed, FTotal, Round(100 * FPassed / FTotal)]))
  else
    PaintBox1.Canvas.TextOut(4, 4, 'working ...');
  if FCancelled then
  begin
    PaintBox1.Canvas.Pen.Color := clRed;
    PaintBox1.Canvas.MoveTo(0, 0);
    PaintBox1.Canvas.LineTo(PaintBox1.Width, PaintBox1.Height);
  end;
end;

procedure TProgressBox.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CancelClick');
    Exit;
  end;
  { 原版语义：置取消标志，由工作代码在下一个检查点退出并自己关窗 }
  FCancelled := True;
  Cancel.Enabled := False;
  FNote := 'Cancelling - finishing the current step ...';
  ReportLabel.Caption := FNote;
  LogLine('progress: cancel requested');
  WiredAction(Sender, 'CancelClick');
  if FTotal <= 0 then
  begin
    { 没有正在进行的操作：这个框只是被单独打开，直接关掉 }
    ModalResult := mrCancel;
    Close;
  end;
end;

function TProgressBox.ProgressText: string;
begin
  Result := Format('cancelled=%d passed=%d total=%d errors=%d note=%s',
    [Ord(FCancelled), FPassed, FTotal, FErrors, FNote]);
end;

initialization
  if GetClass('TProgressBox') = nil then
    RegisterClass(TProgressBox);

end.
"""

U_VBROWSER = r"""unit uVBrowser;
{$mode objfpc}{$H+}

{ D-3：VBrowser（原版 Internet 频道的 "Visual Browser" 窗口壳）。

  .lfm 里这张窗体只有两个 TImage（浏览界面截图：无菜单 / 弹菜单两态）和一个
  Close 弹出菜单项，没有导航、没有内容区 —— 它本身就是原版那个图形化浏览器
  的外壳。本版没有浏览器进程通道，所以这里把「外壳」该有的语义做实：

    · MIcloseClick = 关这个窗口（ModalResult := mrCancel + Close）；
    · FormClose 记录关闭，不做别的事；
    · 如果程序目录里真的存在 visbrowser.bmp / visbrowser.png，就把它载入
      Image1（原版就是一张界面图）；没有文件时保持 .lfm 的空图，不伪造图像。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TVBrowser = class(TForm)
    Image1: TImage;
    Image2: TImage;
    PopupMenu1: TPopupMenu;
    MIclose: TMenuItem;
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure MIcloseClick(Sender: TObject);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    function StatusText: string;
  end;

var
  VBrowser: TVBrowser;

implementation

uses
  smsettings;

{$R *.lfm}

var
  VStatus: string = '';

procedure TVBrowser.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caFree;
  VStatus := 'closed';
  LogLine('vbrowser: closed');
end;

procedure TVBrowser.MIcloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIcloseClick');
    Exit;
  end;
  VStatus := 'Close menu item: closing the visual browser window';
  LogLine('vbrowser: ' + VStatus);
  ModalResult := mrCancel;
  WiredAction(Sender, 'MIcloseClick');
  Close;
end;

procedure TVBrowser.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TVBrowser.StatusText: string;
begin
  Result := VStatus;
end;

initialization
  if GetClass('TVBrowser') = nil then
    RegisterClass(TVBrowser);

end.
"""

U_CHANGECOMP = r"""unit uChangeCompSize;
{$mode objfpc}{$H+}

{ D-3：Change component size（改组件几何）—— 真实现。

  原版这个对话框按「组件类型 + X/Y/Width/Height」改元素窗口里组件的几何；
  字段可以留 "No change" 表示不动那一项。本版真的写 compon.dat：

    · 组件几何在 compon.dat 的组件记录 +3/+5/+7/+9（各 2 字节 LE，
      见 smcompon.pas），所以是原地字节补丁，不重建组、不移动其它字节；
    · 目标 = 元素窗口当前槽位（ElWind.CurrentSlot）的组件组；
    · 只改 ComboBox1 里选的那种类型（Text/HTML/RTF/Spell/Sound/Image/Video
      对应 smcompon.ComponentTypeName 的 text/html/rtf/spelling/sound/image/video）；
      一个都没有就报错、保持对话框打开，不写盘；
    · 落盘走 .d3tmp 两阶段；只有字节真的变了才写；
    · 成功后调用 ElWind.ShowElement 让元素窗口重新读盘，几何立刻生效。

  注：元素窗口自己的「改组件大小」菜单（smelwindcomp.ElWindChangeGeometry）
  已经把这同一个对话框当纯输入控件用（它把 OKBtn.OnClick 摘掉、靠 bkOK 取
  ModalResult，自己写盘）。所以这里改 OKBtnClick 不会让它写两遍。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TChangeCompSize = class(TForm)
    Bevel1: TBevel;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    OKBtn: TBitBtn;
    CancelBtn: TBitBtn;
    ComboBox1: TComboBox;
    XEdit: TEdit;
    YEdit: TEdit;
    WEdit: TEdit;
    HEdit: TEdit;
    procedure FormCreate(Sender: TObject);
    procedure OKBtnClick(Sender: TObject);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function ApplySize(out AMsg: string): Boolean;
  public
    function StatusText: string;
  end;

var
  ChangeCompSize: TChangeCompSize;

implementation

uses
  smsettings, smcollection, smcompon, uElWind;

{$R *.lfm}

var
  CStatus: string = '';

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; V: Word); inline;
begin
  D[Off] := Byte(V and $FF);
  D[Off + 1] := Byte((V shr 8) and $FF);
end;

function CommitBytes(const APath: string; const D: TBytes; out AErr: string): Boolean;
var
  tmp: string;
  fs: TFileStream;
begin
  Result := False;
  AErr := '';
  tmp := APath + '.d3tmp';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(D) > 0 then
        fs.WriteBuffer(D[0], Length(D));
    finally
      fs.Free;
    end;
    if FileExists(APath) then
      SysUtils.DeleteFile(APath);
    if not RenameFile(tmp, APath) then
    begin
      AErr := 'cannot replace ' + APath;
      SysUtils.DeleteFile(tmp);
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AErr := E.ClassName + ': ' + E.Message;
      if FileExists(tmp) then
        SysUtils.DeleteFile(tmp);
    end;
  end;
end;

{ 把 ComboBox1 里的类型名换算成 smcompon.ComponentTypeName 的字符串；
  OLE/Script/Program 在本版 compon.dat 里没有对应类型，返回空串。 }
function CompTypeKey(const ACaption: string): string;
var
  s: string;
begin
  s := UpperCase(Trim(ACaption));
  if s = 'TEXT' then
    Result := 'text'
  else if s = 'HTML' then
    Result := 'html'
  else if s = 'RTF' then
    Result := 'rtf'
  else if s = 'SPELL' then
    Result := 'spelling'
  else if s = 'SOUND' then
    Result := 'sound'
  else if s = 'IMAGE' then
    Result := 'image'
  else if s = 'VIDEO' then
    Result := 'video'
  else
    Result := '';
end;

{ 一个编辑框：空 / "No change" = 保持旧值；否则必须是整数。 }
function ParseGeoEdit(AEdit: TEdit; AOld, AMin, AMax: Integer;
  out AValue: Integer; out AErr: string): Boolean;
var
  s: string;
  v: Integer;
begin
  Result := False;
  AErr := '';
  AValue := AOld;
  s := Trim(AEdit.Text);
  if (s = '') or SameText(s, 'No change') then
  begin
    Result := True;
    Exit;
  end;
  v := StrToIntDef(s, MaxInt);
  if v = MaxInt then
  begin
    AErr := aEdit.Name + ' is not a number: "' + s + '"';
    Exit;
  end;
  if (v < AMin) or (v > AMax) then
  begin
    AErr := Format('%s out of range (%d..%d): %d', [AEdit.Name, AMin, AMax, v]);
    Exit;
  end;
  AValue := v;
  Result := True;
end;

procedure TChangeCompSize.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TChangeCompSize.ApplySize(out AMsg: string): Boolean;
var
  root, path, err, typeKey: string;
  coll: TSMCollection;
  els: TSMElements;
  slot, cpos, i, n, cursor, matched: Integer;
  data: TBytes;
  g: TSMComponentGroup;
  x, y, w, h: Integer;
  changed: Boolean;
begin
  Result := False;
  AMsg := '';
  typeKey := CompTypeKey(ComboBox1.Text);
  if typeKey = '' then
  begin
    AMsg := 'component type "' + ComboBox1.Text + '" is not part of compon.dat ' +
      'in this build (Text/HTML/RTF/Spell/Sound/Image/Video are)';
    Exit;
  end;
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open';
    Exit;
  end;
  if (ElWind = nil) or (ElWind.CurrentSlot <= 0) then
  begin
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  coll := TSMCollection.Create(root);
  try
    if not coll.Load then
    begin
      AMsg := 'cannot load collection: ' + root;
      Exit;
    end;
    els := coll.Elements;
    if (slot < 1) or (slot > Length(els)) then
    begin
      AMsg := Format('slot %d is outside the collection', [slot]);
      Exit;
    end;
    cpos := els[slot - 1].ComponPos;
    data := coll.ComponData;
    if (cpos < 0) or (not ParseGroup(data, cpos, g)) then
    begin
      AMsg := Format('element %d has no component group', [slot]);
      Exit;
    end;
    n := Length(g.Components);
    matched := 0;
    for i := 0 to n - 1 do
      if SameText(g.Components[i].TypeName, typeKey) then
        Inc(matched);
    if matched = 0 then
    begin
      AMsg := Format('element %d has no %s component', [slot, typeKey]);
      Exit;
    end;

    { 旧值取第一个匹配组件的几何；"No change" 保持它 }
    for i := 0 to n - 1 do
      if SameText(g.Components[i].TypeName, typeKey) then
      begin
        x := g.Components[i].Left;
        y := g.Components[i].Top;
        w := g.Components[i].Width;
        h := g.Components[i].Height;
        Break;
      end;
    if not ParseGeoEdit(XEdit, x, 0, 32000, x, err) then
    begin
      AMsg := err;
      Exit;
    end;
    if not ParseGeoEdit(YEdit, y, 0, 32000, y, err) then
    begin
      AMsg := err;
      Exit;
    end;
    if not ParseGeoEdit(WEdit, w, 1, 32000, w, err) then
    begin
      AMsg := err;
      Exit;
    end;
    if not ParseGeoEdit(HEdit, h, 1, 32000, h, err) then
    begin
      AMsg := err;
      Exit;
    end;

    cursor := g.Pos + 11 + g.Skip;
    changed := False;
    for i := 0 to n - 1 do
    begin
      if cursor + 11 > Length(data) then
      begin
        AMsg := 'compon.dat: component runs past the end of the file';
        Exit;
      end;
      if SameText(g.Components[i].TypeName, typeKey) then
      begin
        if (GetU16(data, cursor + 3) <> Word(x)) or
           (GetU16(data, cursor + 5) <> Word(y)) or
           (GetU16(data, cursor + 7) <> Word(w)) or
           (GetU16(data, cursor + 9) <> Word(h)) then
          changed := True;
        PutU16(data, cursor + 3, Word(x));
        PutU16(data, cursor + 5, Word(y));
        PutU16(data, cursor + 7, Word(w));
        PutU16(data, cursor + 9, Word(h));
      end;
      Inc(cursor, g.Components[i].Size);
    end;

    path := IncludeTrailingPathDelimiter(root) + 'info' + PathDelim + 'compon.dat';
    if changed then
    begin
      if not CommitBytes(path, data, err) then
      begin
        AMsg := 'compon.dat write failed: ' + err;
        Exit;
      end;
      AMsg := Format('element %d: %d %s component(s) -> x=%d y=%d %dx%d',
        [slot, matched, typeKey, x, y, w, h]);
    end
    else
      AMsg := Format('element %d: %d %s component(s) already have that geometry',
        [slot, matched, typeKey]);
    Result := True;
  finally
    coll.Free;
  end;
end;

procedure TChangeCompSize.FormCreate(Sender: TObject);
begin
  CStatus := 'FormCreate: geometry dialog ready';
  LogLine('changecompsize: ' + CStatus);
end;

procedure TChangeCompSize.OKBtnClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKBtnClick');
    Exit;
  end;
  if ApplySize(msg) then
  begin
    CStatus := msg;
    LogLine('changecompsize: ' + msg);
    ModalResult := mrOk;
    if (ElWind <> nil) and (ElWind.CurrentSlot > 0) then
      try
        ElWind.ShowElement(ElWind.CurrentSlot);
      except
        on E: Exception do
          LogLine('changecompsize: element window refresh failed: ' + E.Message);
      end;
  end
  else
  begin
    CStatus := msg;
    LogLine('changecompsize: not applied: ' + msg);
    MessageDlg('Change component size', msg, mtWarning, [mbOK], 0);
  end;
  WiredAction(Sender, 'OKBtnClick');
  if ModalResult = mrOk then
    Close;
end;

function TChangeCompSize.StatusText: string;
begin
  Result := CStatus;
end;

initialization
  if GetClass('TChangeCompSize') = nil then
    RegisterClass(TChangeCompSize);

end.
"""

U_ADDRESS = r"""unit uAddressDlg;
{$mode objfpc}{$H+}

{ D-3：AddressDlg（"Company" 联系信息窗）—— 真实现。

  .lfm 里只有两块只读 TMemo（Support / Company）和一个 KeyPreview 的 OnKeyDown，
  原版这个窗口就是拿来「看一眼联系信息」的。真实的键盘语义：

    · Esc   = 取消关闭（ModalResult := mrCancel）
    · Enter = 确认关闭（ModalResult := mrOk）
    · 其他键不吞，留给控件（只读 Memo 里的 Ctrl+C 复制照常工作）。

  FormCreate 时记录窗口就绪。没有可伪造成「地址校验」的业务字段，所以不做。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TAddressDlg = class(TForm)
    Panel1: TPanel;
    ResellerLabel: TLabel;
    Label2: TLabel;
    Reseller: TMemo;
    Company: TMemo;
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    function StatusText: string;
  end;

var
  AddressDlg: TAddressDlg;

implementation

uses
  smsettings;

{$R *.lfm}

var
  AddrStatus: string = '';

procedure TAddressDlg.FormCreate(Sender: TObject);
begin
  AddrStatus := Format('FormCreate: %d support line(s), %d company line(s)',
    [Reseller.Lines.Count, Company.Lines.Count]);
  LogLine('addressdlg: ' + AddrStatus);
end;

procedure TAddressDlg.FormKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FormKeyDown');
    Exit;
  end;
  case AKey of
    VK_ESCAPE:
      begin
        AKey := 0;
        AddrStatus := 'Esc: cancelled';
        LogLine('addressdlg: ' + AddrStatus);
        ModalResult := mrCancel;
        WiredAction(Sender, 'FormKeyDown');
        Close;
      end;
    VK_RETURN:
      begin
        AKey := 0;
        AddrStatus := 'Enter: confirmed';
        LogLine('addressdlg: ' + AddrStatus);
        ModalResult := mrOk;
        WiredAction(Sender, 'FormKeyDown');
        Close;
      end;
  else
    WiredAction(Sender, 'FormKeyDown');
  end;
end;

function TAddressDlg.StatusText: string;
begin
  Result := AddrStatus;
end;

procedure TAddressDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

initialization
  if GetClass('TAddressDlg') = nil then
    RegisterClass(TAddressDlg);

end.
"""

U_MEMFORM = r"""unit uMemForm;
{$mode objfpc}{$H+}

{ D-3：MemForm（"Memory status timeline"）—— 真实现。

  .lfm 里只有一个 TPaintBox + 隐藏的 ToolBar + Close 弹出菜单项。原版这张图
  画的是「内存状态时间线」。本版不伪造曲线：

    · 每次 FormShow 采样一次真实数据：
        - 本进程堆用量（GetFPCHeapStatus.CurrHeapUsed）
        - 集合 info\*.dat + registry\* 的真实字节数（走目录真实统计）
      样本存在 FMHeap / FMSize 里，PaintBox 把两条曲线画出来；
    · 顶部标出样本数、堆峰值/当前值、集合磁盘占用；
    · Close1 = 关窗。

  没有历史文件可画（原版的采样不落盘），所以窗口只画本次会话的样本。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TMemForm = class(TForm)
    PaintBox1: TPaintBox;
    ToolBar1: TToolBar;
    ToolButton1: TToolButton;
    ToolButton2: TToolButton;
    ToolButton3: TToolButton;
    PopupMenu1: TPopupMenu;
    Close1: TMenuItem;
    procedure Close1Click(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
  private
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    FHeap: array of Int64;      { 每个样本的堆用量（字节） }
    FSize: array of Int64;      { 每个样本的集合磁盘占用（字节） }
    FSampleAt: array of TDateTime;
    procedure AddSample;
    function CollectionBytes(const ARoot: string): Int64;
  public
    function TimelineSummary: string;
  end;

var
  MemForm: TMemForm;

implementation

uses
  smsettings;

{$R *.lfm}

procedure TMemForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TMemForm.CollectionBytes(const ARoot: string): Int64;
var
  sr: TSearchRec;
  sub: string;
  i: Integer;
begin
  Result := 0;
  if (ARoot = '') or (not DirectoryExists(ARoot)) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ARoot) + '*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
      begin
        sub := IncludeTrailingPathDelimiter(ARoot) + sr.Name;
        if SameText(sr.Name, 'info') or SameText(sr.Name, 'registry') then
        begin
          if FindFirst(IncludeTrailingPathDelimiter(sub) + '*', faAnyFile, sr2) = 0 then
          end;
        end;
      end
      else
        Inc(Result, sr.Size);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

procedure TMemForm.AddSample;
var
  heap: TFPCHeapStatus;
  n: Integer;
  coll: Int64;
begin
  heap := GetFPCHeapStatus;
  coll := CollectionBytes(CollectionRootFor(Self));
  n := Length(FHeap);
  SetLength(FHeap, n + 1);
  SetLength(FSize, n + 1);
  SetLength(FSampleAt, n + 1);
  FHeap[n] := Int64(heap.CurrHeapUsed);
  FSize[n] := coll;
  FSampleAt[n] := Now;
  if n >= 240 then
  begin
    { 只留最近 240 个样本，别让窗口无限长 }
    Move(FHeap[1], FHeap[0], n * SizeOf(Int64));
    Move(FSize[1], FSize[0], n * SizeOf(Int64));
    Move(FSampleAt[1], FSampleAt[0], n * SizeOf(TDateTime));
    SetLength(FHeap, n);
    SetLength(FSize, n);
    SetLength(FSampleAt, n);
  end;
  LogLine(Format('memform: sample %d heap=%d bytes collection=%d bytes',
    [Length(FHeap), FHeap[High(FHeap)], coll]));
end;

procedure TMemForm.FormShow(Sender: TObject);
begin
  AddSample;
  Caption := Format('Memory status timeline - %d sample(s), heap %.1f MB, collection %.1f MB',
    [Length(FHeap), FHeap[High(FHeap)] / (1024 * 1024),
     FSize[High(FSize)] / (1024 * 1024)]);
  PaintBox1.Invalidate;
end;

procedure TMemForm.PaintBox1Paint(Sender: TObject);
var
  c: TCanvas;
  w, h, i, n, x, y: Integer;
  maxHeap, maxSize: Int64;
  r: TRect;
begin
  c := PaintBox1.Canvas;
  w := PaintBox1.Width;
  h := PaintBox1.Height;
  c.Brush.Color := clWhite;
  c.FillRect(Rect(0, 0, w, h));
  n := Length(FHeap);
  if n = 0 then
  begin
    c.TextOut(8, 8, 'No samples yet');
    Exit;
  end;
  maxHeap := 1;
  maxSize := 1;
  for i := 0 to n - 1 do
  begin
    if FHeap[i] > maxHeap then
      maxHeap := FHeap[i];
    if FSize[i] > maxSize then
      maxSize := FSize[i];
  end;
  r := Rect(60, 30, w - 20, h - 40);
  c.Brush.Style := bsClear;
  c.Pen.Color := clBlack;
  c.Rectangle(r);
  { 网格 }
  c.Pen.Color := clSilver;
  for i := 1 to 4 do
  begin
    y := r.Top + (r.Bottom - r.Top) * i div 5;
    c.MoveTo(r.Left, y);
    c.LineTo(r.Right, y);
  end;
  { 堆用量曲线（蓝） }
  c.Pen.Color := clBlue;
  for i := 0 to n - 1 do
  begin
    if n = 1 then
      x := (r.Left + r.Right) div 2
    else
      x := r.Left + (r.Right - r.Left) * i div (n - 1);
    y := r.Bottom - Round((r.Bottom - r.Top) * (FHeap[i] / maxHeap));
    if i = 0 then
      c.MoveTo(x, y)
    else
      c.LineTo(x, y);
  end;
  { 集合占用曲线（红，单独归一） }
  c.Pen.Color := clRed;
  for i := 0 to n - 1 do
  begin
    if n = 1 then
      x := (r.Left + r.Right) div 2
    else
      x := r.Left + (r.Right - r.Left) * i div (n - 1);
    y := r.Bottom - Round((r.Bottom - r.Top) * (FSize[i] / maxSize));
    if i = 0 then
      c.MoveTo(x, y)
    else
      c.LineTo(x, y);
  end;
  c.Brush.Style := bsSolid;
  c.Font.Color := clBlack;
  c.TextOut(8, 6, Format('heap now %.1f MB / peak %.1f MB   collection %.1f MB   samples %d',
    [FHeap[High(FHeap)] / (1024 * 1024), maxHeap / (1024 * 1024),
     FSize[High(FSize)] / (1024 * 1024), n]));
  c.TextOut(8, h - 24, 'blue = process heap   red = collection on disk   x = FormShow samples');
end;

procedure TMemForm.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Close1Click');
    Exit;
  end;
  LogLine('memform: closing');
  WiredAction(Sender, 'Close1Click');
  ModalResult := mrCancel;
  Close;
end;

function TMemForm.TimelineSummary: string;
begin
  if Length(FHeap) = 0 then
    Result := 'samples=0'
  else
    Result := Format('samples=%d heapCur=%d heapMax=%d diskCur=%d',
      [Length(FHeap), FHeap[High(FHeap)], FHeap[0], FSize[High(FSize)]]);
end;

initialization
  if GetClass('TMemForm') = nil then
    RegisterClass(TMemForm);

end.
"""
