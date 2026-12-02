unit uAlignDlg;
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
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplyAlignmentFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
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
  root: string;
  slot: Integer;
begin
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    Result := False;
    AMsg := 'no collection is open';
    Exit;
  end;
  if (ElWind = nil) or (ElWind.CurrentSlot <= 0) then
  begin
    Result := False;
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  Result := ApplyAlignmentFor(root, slot, AMsg);
end;

function TAlignDlg.ApplyAlignmentFor(const ARoot: string; ASlot: Integer;
  out AMsg: string): Boolean;
var
  root, path, err: string;
  coll: TSMCollection;
  els: TSMElements;
  slot, cpos, i, n, curPos, k, tmpIdx: Integer;
  data: TBytes;
  g: TSMComponentGroup;
  geo: TAlignGeos;
  hMode, vMode, wMode, hgtMode: Integer;
  minLeft, maxRight, minTop, maxBottom, sumW, sumH: Integer;
  c, bbox, base, gap, cur: Integer;
  order: array of Integer;
  didChange: Boolean;

  procedure ClampAll;
  var
    j: Integer;
  begin
    for j := 0 to n - 1 do
    begin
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
  root := ARoot;
  slot := ASlot;
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open';
    Exit;
  end;
  if slot <= 0 then
  begin
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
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
    curPos := g.Pos + 11 + g.Skip;
    didChange := False;
    for i := 0 to n - 1 do
    begin
      if curPos + 11 > Length(data) then
      begin
        AMsg := 'compon.dat: component runs past the end of the file';
        Exit;
      end;
      if (GetU16(data, curPos + 3) <> Word(geo[i].Left)) or
         (GetU16(data, curPos + 5) <> Word(geo[i].Top)) or
         (GetU16(data, curPos + 7) <> Word(geo[i].Width)) or
         (GetU16(data, curPos + 9) <> Word(geo[i].Height)) then
        didChange := True;
      PutU16(data, curPos + 3, Word(geo[i].Left));
      PutU16(data, curPos + 5, Word(geo[i].Top));
      PutU16(data, curPos + 7, Word(geo[i].Width));
      PutU16(data, curPos + 9, Word(geo[i].Height));
      Inc(curPos, g.Components[i].Size);
    end;
    path := IncludeTrailingPathDelimiter(root) + 'info' + PathDelim + 'compon.dat';
    if didChange then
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
