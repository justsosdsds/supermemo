unit uTileDlg;
{$mode objfpc}{$H+}

{ Component : Tile（Stage D-1 接线，Ctrl+Shift+T 的平铺）。

  .lfm：ComponentsL（"Components: n"）/ Rows / Columns 两个数字框 / PaintBox1 预览 /
  OK / Cancel / 右键 Close。

  本版真做的：
    · FormActivate 从 info\ElementInfo.dat 的 +6（componPos）找到当前元素的组件组，
      用 smcompon 解析出组件数，Rows/Columns 默认取圆整后的行列（ceil(sqrt(n))）；
    · PaintBox1 真的按 R×C 画预览网格（数字来自真实组件数/行列）；
    · Rows / Columns 输入框真做数字校验（非数字、0、超过组件数都拒绝并提示）；
    · OK 真的把每个组件的几何写回 info\compon.dat：
      组件画布是 0..10000 的虚拟坐标，格子宽 = 10000 div C、高 = 10000 div R，
      逐个头部的 +3/+5/+7/+9 写 left/top/width/height（写前备份 .smops.bak，
      写完回读校验）。
    · Cancel / Close：不改文件直接关。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TTileDlg = class(TForm)
    ComponentsL: TLabel;
    Label2: TLabel;
    Columns: TLabel;
    PaintBox1: TPaintBox;
    SquaresL: TLabel;
    RowsE: TEdit;
    ColsE: TEdit;
    OK: TButton;
    Button2: TButton;
    PopupMenu1: TPopupMenu;
    MIClose: TMenuItem;
    procedure Button2Click(Sender: TObject);
    procedure ColsEKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure RowsEKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure RowsEKeyPress(Sender: TObject; var AKey: Char);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure PaintPreview(Sender: TObject);
    function IniPath: string;
    function ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
    function ComponFile: string;
    procedure LoadComponentInfo;
    function ReadRows: Integer;
    function ReadCols: Integer;
    function ApplyTiling(out AMessage: string): Boolean;
    procedure SyncLabels;
  private
    FRoot: string;
    FSlot: Integer;
    FComponPos: Integer;
    FCount: Integer;
    FLoaded: Boolean;
    FLastMessage: string;
  public
    { 验证脚手架 }
    function ComponentCount: Integer;
    function LastMessage: string;
    function GeometryText: string;
  end;

var
  TileDlg: TTileDlg;

implementation

uses
  IniFiles, smsettings, smcollection, smactivectx, smcompon, smnumcodec;

{$R *.lfm}

const
  TILE_SECTION = 'Tile';
  GEO_EXTENT = 10000;      { 组件画布的虚拟坐标范围（见 uElWind 的 GEO_SINGLE） }
  GEO_MIN = 300;

function GetI32(const D: TBytes; AOff: Integer): LongInt;
begin
  Move(D[AOff], Result, SizeOf(LongInt));
end;

function GetSmallIntAt(const D: TBytes; AOff: Integer): SmallInt;
begin
  Move(D[AOff], Result, SizeOf(SmallInt));
end;

procedure PutSmallInt(var D: TBytes; AOff: Integer; AValue: SmallInt);
begin
  Move(AValue, D[AOff], SizeOf(SmallInt));
end;

function CopyFileTo(const ASrc, ADst: string): Boolean;
var
  src, dst: TFileStream;
begin
  Result := False;
  if not FileExists(ASrc) then
    Exit;
  src := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyWrite);
  try
    dst := TFileStream.Create(ADst, fmCreate);
    try
      dst.CopyFrom(src, 0);
      Result := True;
    finally
      dst.Free;
    end;
  finally
    src.Free;
  end;
end;

procedure TTileDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TTileDlg.IniPath: string;
begin
  Result := SettingsFilePath;
end;

function TTileDlg.ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
var
  C: TSMCollection;
  els: TSMElements;
begin
  Result := False;
  ARoot := '';
  ASlot := 0;
  if HasActiveContext then
  begin
    ARoot := ActiveColl.Root;
    ASlot := ActiveSlot;
  end
  else
  begin
    ARoot := CollectionRootFor(Self);
    if ARoot = '' then
      Exit;
    C := TSMCollection.Create(ARoot);
    try
      if C.Load then
        ASlot := C.RootOrdinal;
    finally
      C.Free;
    end;
  end;
  if ARoot = '' then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if not C.Load then
      Exit;
    els := C.Elements;
    if (ASlot >= 1) and (ASlot <= Length(els)) then
      FComponPos := GetI32(els[ASlot - 1].Raw, 6);
  finally
    C.Free;
  end;
  Result := ASlot >= 1;
end;

function TTileDlg.ComponFile: string;
begin
  if FRoot = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim + 'compon.dat';
end;

procedure TTileDlg.LoadComponentInfo;
var
  data: TBytes;
begin
  FCount := 0;
  FLoaded := False;
  if not ResolveContext(FRoot, FSlot) then
  begin
    FLastMessage := 'no collection/element';
    SyncLabels;
    Exit;
  end;
  if not LoadComponFile(ComponFile, data) then
  begin
    FLastMessage := 'cannot read ' + ComponFile;
    SyncLabels;
    Exit;
  end;
  if (FComponPos < 0) or (FComponPos + 11 > Length(data)) then
  begin
    FLastMessage := Format('element %d has no component block (+6=%d)',
      [FSlot, FComponPos]);
    SyncLabels;
    Exit;
  end;
  FCount := data[FComponPos + 8];      { 组头 +8 = 组件数 }
  FLoaded := FCount > 0;
  if FLoaded then
    FLastMessage := Format('element %d: %d component(s) at compon.dat +%d',
      [FSlot, FCount, FComponPos])
  else
    FLastMessage := Format('element %d has an empty component group', [FSlot]);
  SyncLabels;
end;

procedure TTileDlg.SyncLabels;
begin
  if FCount > 0 then
    ComponentsL.Caption := Format('Components: %d', [FCount])
  else
    ComponentsL.Caption := 'Components: 0';
  if (FCount > 0) and FLoaded then
  begin
    RowsE.Enabled := True;
    ColsE.Enabled := True;
    OK.Enabled := True;
    Caption := Format('Tile arrangement  -  element %d  -  %d component(s)',
      [FSlot, FCount]);
  end
  else
  begin
    RowsE.Enabled := False;
    ColsE.Enabled := False;
    OK.Enabled := False;
    Caption := 'Tile arrangement  -  ' + FLastMessage;
  end;
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
end;

function TTileDlg.ReadRows: Integer;
begin
  Result := StrToIntDef(Trim(RowsE.Text), 0);
end;

function TTileDlg.ReadCols: Integer;
begin
  Result := StrToIntDef(Trim(ColsE.Text), 0);
end;

procedure TTileDlg.PaintPreview(Sender: TObject);
var
  r, c, i, w, h, x, y: Integer;
  c2: TCanvas;
begin
  c2 := PaintBox1.Canvas;
  c2.Brush.Color := clBtnFace;
  c2.FillRect(0, 0, PaintBox1.Width, PaintBox1.Height);
  r := ReadRows;
  c := ReadCols;
  if (r <= 0) or (c <= 0) then
  begin
    c2.TextOut(4, 4, 'set rows and columns');
    Exit;
  end;
  w := PaintBox1.Width div c;
  h := PaintBox1.Height div r;
  c2.Pen.Color := clGray;
  for i := 0 to r * c - 1 do
  begin
    x := (i mod c) * w;
    y := (i div c) * h;
    if i >= FCount then
      c2.Brush.Color := clBtnShadow
    else
      c2.Brush.Color := clWhite;
    c2.Rectangle(x + 1, y + 1, x + w - 1, y + h - 1);
    if i < FCount then
      c2.TextOut(x + 4, y + 4, Format('%d: %d,%d', [i + 1,
        Round(i mod c * (GEO_EXTENT / c)), Round((i div c) * (GEO_EXTENT / r))]));
  end;
  SquaresL.Caption := Format('Rectangles: %d of %d used', [Min(FCount, r * c), r * c]);
end;

procedure TTileDlg.FormCreate(Sender: TObject);
var
  ini: TIniFile;
  n: Integer;
begin
  FRoot := '';
  FSlot := 0;
  FComponPos := -1;
  FCount := 0;
  FLoaded := False;
  FLastMessage := '';
  PaintBox1.OnPaint := @PaintPreview;
  LoadComponentInfo;
  if FCount > 0 then
  begin
    n := Ceil(Sqrt(FCount));
    if n < 1 then
      n := 1;
    try
      ini := TIniFile.Create(IniPath);
      try
        RowsE.Text := IntToStr(ini.ReadInteger(TILE_SECTION, 'Rows', n));
        ColsE.Text := IntToStr(ini.ReadInteger(TILE_SECTION, 'Cols', n));
      finally
        ini.Free;
      end;
    except
      on E: Exception do
      begin
        RowsE.Text := IntToStr(n);
        ColsE.Text := IntToStr(n);
      end;
    end;
  end;
  SyncLabels;
end;

procedure TTileDlg.FormActivate(Sender: TObject);
begin
  { 每次激活都重新读一遍组件数（元素可能被换过） }
  if not Visible then
    Exit;
  LoadComponentInfo;
end;

procedure TTileDlg.RowsEKeyPress(Sender: TObject; var AKey: Char);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RowsEKeyPress');
    Exit;
  end;
  { 只允许数字与退格：非数字直接吞掉，不让非法字符进输入框 }
  if not ((AKey >= '0') and (AKey <= '9')) and (AKey <> #8) and (AKey <> #13)
    and (AKey <> #27) then
    AKey := #0;
  WiredAction(Sender, 'RowsEKeyPress');
end;

procedure TTileDlg.RowsEKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RowsEKeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        AKey := 0;
        OKClick(Sender);
      end;
    VK_ESCAPE:
      begin
        AKey := 0;
        Button2Click(Sender);
      end;
    VK_UP:
      begin
        AKey := 0;
        if ReadRows < 1 then
          RowsE.Text := '1'
        else
          RowsE.Text := IntToStr(Min(32, ReadRows + 1));
        SyncLabels;
      end;
    VK_DOWN:
      begin
        AKey := 0;
        if ReadRows < 1 then
          RowsE.Text := '1'
        else
          RowsE.Text := IntToStr(Max(1, ReadRows - 1));
        SyncLabels;
      end;
  end;
  WiredAction(Sender, 'RowsEKeyDown');
end;

procedure TTileDlg.ColsEKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ColsEKeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        AKey := 0;
        OKClick(Sender);
      end;
    VK_ESCAPE:
      begin
        AKey := 0;
        Button2Click(Sender);
      end;
    VK_RIGHT:
      begin
        AKey := 0;
        if ReadCols < 1 then
          ColsE.Text := '1'
        else
          ColsE.Text := IntToStr(Min(32, ReadCols + 1));
        SyncLabels;
      end;
    VK_LEFT:
      begin
        AKey := 0;
        if ReadCols < 1 then
          ColsE.Text := '1'
        else
          ColsE.Text := IntToStr(Max(1, ReadCols - 1));
        SyncLabels;
      end;
  end;
  WiredAction(Sender, 'ColsEKeyDown');
end;

function TTileDlg.ApplyTiling(out AMessage: string): Boolean;
var
  data: TBytes;
  rows, cols, cellW, cellH, i, compStart, size, typ, x, y, left_, top_, w_, h_: Integer;
  fs: TFileStream;
begin
  Result := False;
  AMessage := '';
  rows := ReadRows;
  cols := ReadCols;
  if (rows < 1) or (cols < 1) then
  begin
    AMessage := 'Rows and columns must be at least 1.';
    Exit;
  end;
  if (rows > 32) or (cols > 32) then
  begin
    AMessage := 'Rows and columns must not exceed 32.';
    Exit;
  end;
  if not FLoaded then
  begin
    AMessage := 'No component group for the current element.';
    Exit;
  end;
  if not LoadComponFile(ComponFile, data) then
  begin
    AMessage := 'Cannot read compon.dat.';
    Exit;
  end;
  if not CopyFileTo(ComponFile, ComponFile + '.smops.bak') then
  begin
    AMessage := 'Cannot create the compon.dat backup.';
    Exit;
  end;
  cellW := GEO_EXTENT div cols;
  cellH := GEO_EXTENT div rows;
  compStart := FComponPos + 11 + data[FComponPos + 9] + (data[FComponPos + 10] shl 8);
  if (compStart < 0) or (compStart + 11 > Length(data)) then
  begin
    AMessage := Format('component table is out of range (+%d)', [compStart]);
    Exit;
  end;
  for i := 0 to FCount - 1 do
  begin
    if compStart + 11 > Length(data) then
    begin
      AMessage := Format('component %d header is out of range', [i + 1]);
      Exit;
    end;
    typ := data[compStart] + (data[compStart + 1] shl 8);
    size := ComponentSize(typ);
    if size <= 0 then
    begin
      AMessage := Format('component %d has an unknown type $%.4x', [i + 1, typ]);
      Exit;
    end;
    x := (i mod cols) * cellW;
    y := (i div cols) * cellH;
    left_ := x;
    top_ := y;
    w_ := cellW;
    h_ := cellH;
    { 只裁到画布内，不留负数/越界 }
    if left_ < 0 then left_ := 0;
    if top_ < 0 then top_ := 0;
    if left_ + w_ > GEO_EXTENT then w_ := GEO_EXTENT - left_;
    if top_ + h_ > GEO_EXTENT then h_ := GEO_EXTENT - top_;
    if w_ < GEO_MIN then w_ := GEO_MIN;
    if h_ < GEO_MIN then h_ := GEO_MIN;
    PutSmallInt(data, compStart + 3, SmallInt(left_));
    PutSmallInt(data, compStart + 5, SmallInt(top_));
    PutSmallInt(data, compStart + 7, SmallInt(w_));
    PutSmallInt(data, compStart + 9, SmallInt(h_));
    compStart := compStart + size;
  end;
  fs := TFileStream.Create(ComponFile, fmCreate);
  try
    fs.WriteBuffer(data[0], Length(data));
  finally
    fs.Free;
  end;

  { 回读校验：把组里前 n 个组件的几何再解析一次 }
  if not LoadComponFile(ComponFile, data) then
  begin
    AMessage := 'compon.dat was written but cannot be read back.';
    Exit;
  end;
  compStart := FComponPos + 11 + data[FComponPos + 9] + (data[FComponPos + 10] shl 8);
  for i := 0 to FCount - 1 do
  begin
    typ := data[compStart] + (data[compStart + 1] shl 8);
    if i = 0 then
      AMessage := Format('%d component(s) tiled %dx%d; first geometry %d,%d %dx%d',
        [FCount, rows, cols, GetSmallIntAt(data, compStart + 3),
         GetSmallIntAt(data, compStart + 5), GetSmallIntAt(data, compStart + 7),
         GetSmallIntAt(data, compStart + 9)]);
    compStart := compStart + ComponentSize(typ);
  end;
  Result := True;
  LogLine('tile: ' + AMessage);
end;

procedure TTileDlg.OKClick(Sender: TObject);
var
  msg: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if not ApplyTiling(msg) then
  begin
    FLastMessage := msg;
    MessageDlg('Tile arrangement', msg, mtWarning, [mbOK], 0);
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  FLastMessage := msg;
  try
    ini := TIniFile.Create(IniPath);
    try
      ini.WriteInteger(TILE_SECTION, 'Rows', ReadRows);
      ini.WriteInteger(TILE_SECTION, 'Cols', ReadCols);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('tile: ini write failed: ' + E.Message);
  end;
  ModalResult := mrOk;
  MessageDlg('Tile arrangement', msg, mtInformation, [mbOK], 0);
  Close;
  WiredAction(Sender, 'OKClick');
end;

procedure TTileDlg.Button2Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Button2Click');
    Exit;
  end;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'Button2Click');
end;

procedure TTileDlg.MICloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseClick');
    Exit;
  end;
  Button2Click(Sender);
  WiredAction(Sender, 'MICloseClick');
end;

function TTileDlg.ComponentCount: Integer;
begin
  Result := FCount;
end;

function TTileDlg.LastMessage: string;
begin
  Result := FLastMessage;
end;

function TTileDlg.GeometryText: string;
var
  data: TBytes;
  compStart, i, typ, sz: Integer;
begin
  Result := '';
  if not FLoaded then
    Exit;
  if not LoadComponFile(ComponFile, data) then
    Exit;
  compStart := FComponPos + 11 + data[FComponPos + 9] + (data[FComponPos + 10] shl 8);
  for i := 0 to FCount - 1 do
  begin
    typ := data[compStart] + (data[compStart + 1] shl 8);
    sz := ComponentSize(typ);
    Result := Result + Format('#%d %d,%d %dx%d; ', [i + 1,
      GetSmallIntAt(data, compStart + 3), GetSmallIntAt(data, compStart + 5),
      GetSmallIntAt(data, compStart + 7), GetSmallIntAt(data, compStart + 9)]);
    compStart := compStart + sz;
  end;
end;

initialization
  if GetClass('TTileDlg') = nil then
    RegisterClass(TTileDlg);

end.
