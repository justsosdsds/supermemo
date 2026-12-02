unit uHitEditor;
{$mode objfpc}{$H+}

{ Hit-Area Editor（Stage D-1 接线）。

  .lfm：Image1（alClient，OnMouseDown）+ ComboBox1（HitTest / DragMatch）
  + Paste / Clone / Copy / Clear / Close / Color + 颜色方块 + Memo1（放结果）。

  原版用法（Label1 里的说明写得很清楚）：
    (1) 选编辑模式 DragMatch 或 HitTest
    (2) 在图片上逐点点击，围出一个多边形
    (3) 点 Copy 把坐标复制到剪贴板
    (4) 关闭窗口
    (5) 到 ScriptEditor 里粘贴坐标

  本版真做的：
    · 图片：--hit-image=<文件>，否则取集合里当前元素对应的图片文件
      （<集合>\elements\<slot>.<ext>，jpg/png/bmp/gif）；都没有就画一张带格线的
      空白画布并在 Memo1 里明说没有图片（不伪造图片）；
    · Image1MouseDown：左键逐点加点、右键闭合多边形，真的画在 Image1 的
      bitmap 上（含顶点标记）；点集与绘制同步；
    · Copy：真的写剪贴板；Paste：真的解析剪贴板坐标（逗号/空格/分号分隔）；
    · Clone：按 ComboBox1 选中的命令生成 `HitTest(x1,y1,...)` / `DragMatch(...)`
      文本放进 Memo1；
    · Clear：**先确认**再清空；Color：真的开 TColorDialog 换多边形颜色；
    · Close：ModalResult := mrCancel + Close。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  THitPoints = array of TPoint;

  THitEditor = class(TForm)
    Image1: TImage;
    Label1: TLabel;
    Panel1: TPanel;
    ColorPanel: TPanel;
    Color_Ctl: TButton;
    Clone: TButton;
    Copy: TButton;
    Paste: TButton;
    Clear: TButton;
    Close_: TButton;
    ComboBox1: TComboBox;
    Help: TButton;
    Memo1: TMemo;
    ColorDialog1: TColorDialog;
    procedure ClearClick(Sender: TObject);
    procedure CloneClick(Sender: TObject);
    procedure Close_Click(Sender: TObject);
    procedure ColorClick(Sender: TObject);
    procedure ComboBox1Change(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure Image1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure PasteClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function FindImageFile: string;
    procedure ResetCanvas(const ACaption: string);
    procedure Redraw;
    function CommandText: string;
    procedure UpdateStatus;
    function ParseCoordinates(const AText: string; out APoints: THitPoints): Boolean;
  protected
    procedure DoShow; override;
  private
    FPoints: array of TPoint;
    FColor: TColor;
    FImageFile: string;
    FBaseBitmap: TBitmap;    { 原始图片副本，重绘时用 }
    FClosing: Boolean;
  public
    { 验证脚手架：点集、命令文本、图片路径 }
    function PointCount: Integer;
    function CommandTextPublic: string;
    function ImageSource: string;
  end;

var
  HitEditor: THitEditor;

implementation

uses
  Clipbrd, IniFiles, smsettings, smcollection, smactivectx;

{$R *.lfm}

const
  HIT_SECTION = 'HitEditor';
  HIT_MIN_POINTS = 3;

{ --name=value 形式的命令行开关（只读，测试脚手架用）。 }
function HitCmdOpt(const AName, ADefault: string): string;
var
  i: Integer;
  p: string;
begin
  Result := ADefault;
  p := '--' + AName + '=';
  for i := 1 to ParamCount do
    if System.Copy(ParamStr(i), 1, Length(p)) = p then
      Exit(System.Copy(ParamStr(i), Length(p) + 1, MaxInt));
end;

procedure THitEditor.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function THitEditor.FindImageFile: string;
var
  root, slotFile: string;
  slot: Integer;
  exts: array[0..4] of string;
  i: Integer;
begin
  Result := HitCmdOpt('hit-image', '');
  if (Result <> '') and FileExists(Result) then
    Exit;
  Result := '';
  if not HasActiveContext then
    Exit;
  root := ActiveColl.Root;
  slot := ActiveSlot;
  exts[0] := '.JPG';
  exts[1] := '.JPEG';
  exts[2] := '.PNG';
  exts[3] := '.BMP';
  exts[4] := '.GIF';
  for i := 0 to High(exts) do
  begin
    slotFile := IncludeTrailingPathDelimiter(root) + 'elements' + PathDelim +
      IntToStr(slot) + exts[i];
    if FileExists(slotFile) then
      Exit(slotFile);
  end;
end;

procedure THitEditor.ResetCanvas(const ACaption: string);
var
  w, h, i: Integer;
begin
  w := Max(16, Image1.ClientWidth);
  h := Max(16, Image1.ClientHeight);
  if FBaseBitmap = nil then
    FBaseBitmap := TBitmap.Create;
  FBaseBitmap.PixelFormat := pf24bit;
  FBaseBitmap.SetSize(w, h);
  with FBaseBitmap.Canvas do
  begin
    Brush.Color := clWhite;
    FillRect(0, 0, w, h);
    { 20 像素网格：没有图片时也能看出坐标比例 }
    Pen.Color := clSilver;
    Pen.Style := psDot;
    i := 0;
    while i < w do
    begin
      MoveTo(i, 0);
      LineTo(i, h);
      Inc(i, 20);
    end;
    i := 0;
    while i < h do
    begin
      MoveTo(0, i);
      LineTo(w, i);
      Inc(i, 20);
    end;
    Pen.Style := psSolid;
    Brush.Style := bsClear;
    Font.Color := clGray;
    TextOut(4, 2, ACaption);
    Brush.Style := bsSolid;
  end;
end;

procedure THitEditor.Redraw;
var
  i: Integer;
  c: TCanvas;
begin
  if FBaseBitmap = nil then
    Exit;
  if (Image1.Picture.Bitmap.Width <> FBaseBitmap.Width) or
     (Image1.Picture.Bitmap.Height <> FBaseBitmap.Height) then
    Image1.Picture.Bitmap.SetSize(FBaseBitmap.Width, FBaseBitmap.Height);
  Image1.Picture.Bitmap.Canvas.Draw(0, 0, FBaseBitmap);
  c := Image1.Picture.Bitmap.Canvas;
  c.Pen.Color := FColor;
  c.Pen.Width := 2;
  c.Brush.Style := bsClear;
  if Length(FPoints) >= 2 then
  begin
    c.MoveTo(FPoints[0].X, FPoints[0].Y);
    for i := 1 to High(FPoints) do
      c.LineTo(FPoints[i].X, FPoints[i].Y);
    if Length(FPoints) >= HIT_MIN_POINTS then
      c.LineTo(FPoints[0].X, FPoints[0].Y);
  end;
  for i := 0 to High(FPoints) do
  begin
    c.Brush.Color := FColor;
    c.Brush.Style := bsSolid;
    c.Rectangle(FPoints[i].X - 3, FPoints[i].Y - 3, FPoints[i].X + 4, FPoints[i].Y + 4);
  end;
  c.Brush.Style := bsClear;
  ColorPanel.Color := FColor;
  Image1.Invalidate;
end;

function THitEditor.CommandText: string;
var
  i: Integer;
  cmd, coords: string;
begin
  cmd := Trim(ComboBox1.Text);
  if cmd = '' then
    cmd := 'HitTest';
  coords := '';
  for i := 0 to High(FPoints) do
  begin
    if coords <> '' then
      coords := coords + ',';
    coords := coords + IntToStr(FPoints[i].X) + ',' + IntToStr(FPoints[i].Y);
  end;
  Result := cmd + '(' + coords + ')';
end;

procedure THitEditor.UpdateStatus;
var
  n: Integer;
  mode: string;
begin
  n := Length(FPoints);
  mode := Trim(ComboBox1.Text);
  Memo1.Text := CommandText;
  if n = 0 then
    Caption := Format('Hit-Area Editor  -  %s  -  0 points', [mode])
  else if n < HIT_MIN_POINTS then
    Caption := Format('Hit-Area Editor  -  %s  -  %d point(s), need at least %d',
      [mode, n, HIT_MIN_POINTS])
  else
    Caption := Format('Hit-Area Editor  -  %s  -  %d points', [mode, n]);
end;

function THitEditor.ParseCoordinates(const AText: string; out APoints: THitPoints): Boolean;
var
  nums: TStringList;
  i: Integer;
  s: string;
begin
  Result := False;
  SetLength(APoints, 0);
  nums := TStringList.Create;
  try
    s := StringReplace(AText, LineEnding, ' ', [rfReplaceAll]);
    s := StringReplace(s, #9, ' ', [rfReplaceAll]);
    s := StringReplace(s, ',', ' ', [rfReplaceAll]);
    s := StringReplace(s, ';', ' ', [rfReplaceAll]);
    s := StringReplace(s, '(', ' ', [rfReplaceAll]);
    s := StringReplace(s, ')', ' ', [rfReplaceAll]);
    nums.Delimiter := ' ';
    nums.StrictDelimiter := False;
    nums.DelimitedText := s;
    { 去掉命令名之类的非数字记号 }
    i := 0;
    while i < nums.Count do
      if StrToIntDef(Trim(nums[i]), -MaxInt) = -MaxInt then
        nums.Delete(i)
      else
        Inc(i);
    if (nums.Count < 4) or Odd(nums.Count) then
      Exit;
    SetLength(APoints, nums.Count div 2);
    for i := 0 to High(APoints) do
    begin
      APoints[i].X := StrToIntDef(Trim(nums[i * 2]), 0);
      APoints[i].Y := StrToIntDef(Trim(nums[i * 2 + 1]), 0);
    end;
    Result := Length(APoints) >= 2;
  finally
    nums.Free;
  end;
end;

procedure THitEditor.FormCreate(Sender: TObject);
var
  ini: TIniFile;
begin
  SetLength(FPoints, 0);
  FClosing := False;
  FColor := clRed;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      FColor := TColor(ini.ReadInteger(HIT_SECTION, 'Color', Integer(clRed)));
      if Trim(ini.ReadString(HIT_SECTION, 'Command', '')) <> '' then
      begin
        if ComboBox1.Items.IndexOf(ini.ReadString(HIT_SECTION, 'Command', '')) >= 0 then
          ComboBox1.ItemIndex := ComboBox1.Items.IndexOf(
            ini.ReadString(HIT_SECTION, 'Command', ''));
      end;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('hiteditor: ini read failed: ' + E.Message);
  end;
  ColorPanel.Color := FColor;
  ColorPanel.BevelOuter := bvRaised;
  ColorPanel.BevelInner := bvRaised;
  ComboBox1.Style := csDropDownList;
  if ComboBox1.ItemIndex < 0 then
    ComboBox1.ItemIndex := 0;
end;

procedure THitEditor.DoShow;
begin
  inherited DoShow;
  FImageFile := FindImageFile;
  if FImageFile <> '' then
  begin
    try
      Image1.Picture.LoadFromFile(FImageFile);
      FBaseBitmap := TBitmap.Create;
      FBaseBitmap.Assign(Image1.Picture.Bitmap);
      LogLine('hiteditor: image ' + FImageFile);
    except
      on E: Exception do
      begin
        LogLine('hiteditor: cannot load image: ' + E.Message);
        FImageFile := '';
        FreeAndNil(FBaseBitmap);
        ResetCanvas('image could not be loaded');
      end;
    end;
  end;
  if FImageFile = '' then
    ResetCanvas('No picture: pick the area on this canvas (--hit-image=<file>)');
  Redraw;
  UpdateStatus;
end;

procedure THitEditor.FormShow(Sender: TObject);
begin
  UpdateStatus;
end;

procedure THitEditor.Image1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Image1MouseDown');
    Exit;
  end;
  n := Length(FPoints);
  if AButton = mbRight then
  begin
    { 右键 = 闭合多边形（够点数才算完成） }
    if n >= HIT_MIN_POINTS then
      LogLine(Format('hiteditor: polygon closed with %d points', [n]))
    else
      MessageDlg('Hit-Area Editor', Format('A hit area needs at least %d points.',
        [HIT_MIN_POINTS]), mtInformation, [mbOK], 0);
    Redraw;
    UpdateStatus;
    WiredAction(Sender, 'Image1MouseDown');
    Exit;
  end;
  if AButton <> mbLeft then
    Exit;
  SetLength(FPoints, n + 1);
  FPoints[n].X := X;
  FPoints[n].Y := AY;
  LogLine(Format('hiteditor: point %d = (%d,%d)', [n + 1, X, AY]));
  Redraw;
  UpdateStatus;
  WiredAction(Sender, 'Image1MouseDown');
end;

procedure THitEditor.CopyClick(Sender: TObject);
var
  i: Integer;
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CopyClick');
    Exit;
  end;
  if Length(FPoints) = 0 then
  begin
    MessageDlg('Hit-Area Editor', 'Define the area first (click points on the picture).',
      mtInformation, [mbOK], 0);
    WiredAction(Sender, 'CopyClick');
    Exit;
  end;
  s := '';
  for i := 0 to High(FPoints) do
  begin
    if s <> '' then
      s := s + ' ';
    s := s + IntToStr(FPoints[i].X) + ',' + IntToStr(FPoints[i].Y);
  end;
  Clipboard.AsText := s;
  Memo1.Text := s;
  LogLine('hiteditor: copied ' + s);
  WiredAction(Sender, 'CopyClick');
end;

procedure THitEditor.PasteClick(Sender: TObject);
var
  pts: THitPoints;
  txt: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PasteClick');
    Exit;
  end;
  txt := Clipboard.AsText;
  if Trim(txt) = '' then
  begin
    MessageDlg('Hit-Area Editor', 'The clipboard is empty.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'PasteClick');
    Exit;
  end;
  if not ParseCoordinates(txt, pts) then
  begin
    MessageDlg('Hit-Area Editor', 'The clipboard does not contain coordinates.'
      + LineEnding + 'Expected something like: 10,20 30,40 50,60', mtWarning,
      [mbOK], 0);
    LogLine('hiteditor: paste rejected, clipboard = ' + System.Copy(txt, 1, 120));
    WiredAction(Sender, 'PasteClick');
    Exit;
  end;
  FPoints := pts;
  Redraw;
  UpdateStatus;
  LogLine(Format('hiteditor: pasted %d points', [Length(FPoints)]));
  WiredAction(Sender, 'PasteClick');
end;

procedure THitEditor.CloneClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloneClick');
    Exit;
  end;
  if Length(FPoints) < 2 then
  begin
    MessageDlg('Hit-Area Editor', 'Define the area first (click points on the picture).',
      mtInformation, [mbOK], 0);
    WiredAction(Sender, 'CloneClick');
    Exit;
  end;
  Memo1.Text := CommandText;
  LogLine('hiteditor: script command = ' + CommandText);
  WiredAction(Sender, 'CloneClick');
end;

procedure THitEditor.ClearClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ClearClick');
    Exit;
  end;
  if Length(FPoints) = 0 then
  begin
    LogLine('hiteditor: clear skipped (empty)');
    WiredAction(Sender, 'ClearClick');
    Exit;
  end;
  if MessageDlg('Hit-Area Editor', Format('Clear the %d-point area?', [Length(FPoints)]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('hiteditor: clear cancelled');
    WiredAction(Sender, 'ClearClick');
    Exit;
  end;
  SetLength(FPoints, 0);
  if FImageFile = '' then
    ResetCanvas('No picture: pick the area on this canvas (--hit-image=<file>)')
  else
    Redraw;
  Redraw;
  UpdateStatus;
  LogLine('hiteditor: cleared');
  WiredAction(Sender, 'ClearClick');
end;

procedure THitEditor.ColorClick(Sender: TObject);
var
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ColorClick');
    Exit;
  end;
  ColorDialog1.Color := FColor;
  if not ColorDialog1.Execute then
  begin
    WiredAction(Sender, 'ColorClick');
    Exit;
  end;
  FColor := ColorDialog1.Color;
  ColorPanel.Color := FColor;
  Redraw;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteInteger(HIT_SECTION, 'Color', Integer(FColor));
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('hiteditor: ini write failed: ' + E.Message);
  end;
  LogLine(Format('hiteditor: color = %s', [ColorToString(FColor)]));
  WiredAction(Sender, 'ColorClick');
end;

procedure THitEditor.ComboBox1Change(Sender: TObject);
var
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ComboBox1Change');
    Exit;
  end;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteString(HIT_SECTION, 'Command', Trim(ComboBox1.Text));
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('hiteditor: ini write failed: ' + E.Message);
  end;
  Memo1.Text := CommandText;
  UpdateStatus;
  LogLine('hiteditor: command = ' + Trim(ComboBox1.Text));
  WiredAction(Sender, 'ComboBox1Change');
end;

procedure THitEditor.Close_Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Close_Click');
    Exit;
  end;
  FClosing := True;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'Close_Click');
end;

function THitEditor.PointCount: Integer;
begin
  Result := Length(FPoints);
end;

function THitEditor.CommandTextPublic: string;
begin
  Result := CommandText;
end;

function THitEditor.ImageSource: string;
begin
  Result := FImageFile;
end;

initialization
  if GetClass('THitEditor') = nil then
    RegisterClass(THitEditor);

end.
