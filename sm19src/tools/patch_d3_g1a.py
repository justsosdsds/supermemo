# -*- coding: utf-8 -*-
"""D-3 第一批（A）：uAlignDlg + uChangeCompSize —— 真改 compon.dat 组件几何。

两个文件都是 CRLF、无 BOM、UTF-8；这里只重写 .pas，.lfm 不碰。
"""
import os

BASE = r"F:\Projects\逆向\sm19src\units"


def write_crlf(name, text):
    path = os.path.join(BASE, name)
    old = os.path.getsize(path)
    text = text.replace("\r\n", "\n").replace("\n", "\r\n")
    data = text.encode("utf-8")
    with open(path, "wb") as f:
        f.write(data)
    print("%-24s %6d -> %6d bytes" % (name, old, len(data)))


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
  slot, cpos, i, n, cursor, k, tmpIdx: Integer;
  data: TBytes;
  g: TSMComponentGroup;
  geo: TAlignGeos;
  hMode, vMode, wMode, hgtMode: Integer;
  minLeft, maxRight, minTop, maxBottom, sumW, sumH: Integer;
  c, bbox, base, gap, cur: Integer;
  order: array of Integer;
  changed: Boolean;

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

U_CHANGE = r"""unit uChangeCompSize;
{$mode objfpc}{$H+}

{ D-3：Change component size（改组件几何）—— 真实现。

  原版这个对话框按「组件类型 + X/Y/Width/Height」改元素窗口里组件的几何；
  每个字段都可以留 "No change" 表示不动那一项。本版真的写 compon.dat：

    · 组件几何在 compon.dat 的组件记录 +3/+5/+7/+9（各 2 字节 LE，
      见 smcompon.pas），所以是原地字节补丁，不重建组、不移动其它字节；
    · 目标 = 元素窗口当前槽位（ElWind.CurrentSlot）的组件组；
    · 只改 ComboBox1 里选的那种类型（Text/HTML/RTF/Spell/Sound/Image/Video
      对应 smcompon.ComponentTypeName 的 text/html/rtf/spelling/sound/image/video）；
      一个都没有就报错、保持对话框打开，不写盘；
    · 落盘走 .d3tmp 两阶段；只有字节真的变了才写；
    · 成功后调用 ElWind.ShowElement 让元素窗口重新读盘，几何立刻生效。

  注：元素窗口自己的「改组件大小」菜单（smelwindcomp.ElWindChangeGeometry）
  已经把这个对话框当纯输入控件用（它把 OKBtn.OnClick 摘掉、靠 bkOK 取
  ModalResult、自己写盘）。所以这里改 OKBtnClick 不会让它写两遍。 }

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

{ 一个编辑框：空 / "No change" = 保持旧值；否则必须是区间内的整数。 }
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
    AErr := AEdit.Name + ' is not a number: "' + s + '"';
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
    x := 0;
    y := 0;
    w := 0;
    h := 0;
    for i := 0 to n - 1 do
      if SameText(g.Components[i].TypeName, typeKey) then
      begin
        if matched = 0 then
        begin
          x := g.Components[i].Left;
          y := g.Components[i].Top;
          w := g.Components[i].Width;
          h := g.Components[i].Height;
        end;
        Inc(matched);
      end;
    if matched = 0 then
    begin
      AMsg := Format('element %d has no %s component', [slot, typeKey]);
      Exit;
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

write_crlf("uAlignDlg.pas", U_ALIGN)
write_crlf("uChangeCompSize.pas", U_CHANGE)
