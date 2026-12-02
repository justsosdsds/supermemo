unit uChangeCompSize;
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
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplySizeFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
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

function EditIsNoChange(AEdit: TEdit): Boolean;
var
  t: string;
begin
  t := Trim(AEdit.Text);
  Result := (t = '') or SameText(t, 'No change');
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
  Result := ApplySizeFor(root, slot, AMsg);
end;

function TChangeCompSize.ApplySizeFor(const ARoot: string; ASlot: Integer;
  out AMsg: string): Boolean;
var
  root, path, err, typeKey: string;
  coll: TSMCollection;
  els: TSMElements;
  slot, cpos, i, n, curPos, matched: Integer;
  data: TBytes;
  g: TSMComponentGroup;
  x, y, w, h, nx, ny, nw, nh: Integer;
  hasX, hasY, hasW, hasH: Boolean;
  didChange: Boolean;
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
    hasX := not EditIsNoChange(XEdit);
    hasY := not EditIsNoChange(YEdit);
    hasW := not EditIsNoChange(WEdit);
    hasH := not EditIsNoChange(HEdit);

    curPos := g.Pos + 11 + g.Skip;
    didChange := False;
    for i := 0 to n - 1 do
    begin
      if curPos + 11 > Length(data) then
      begin
        AMsg := 'compon.dat: component runs past the end of the file';
        Exit;
      end;
      if SameText(g.Components[i].TypeName, typeKey) then
      begin
        { "No change" 按每个组件自己的旧值保留（同类型有多个组件时不能串值） }
        nx := x;
        ny := y;
        nw := w;
        nh := h;
        if not hasX then
          nx := g.Components[i].Left;
        if not hasY then
          ny := g.Components[i].Top;
        if not hasW then
          nw := g.Components[i].Width;
        if not hasH then
          nh := g.Components[i].Height;
        if (GetU16(data, curPos + 3) <> Word(nx)) or
           (GetU16(data, curPos + 5) <> Word(ny)) or
           (GetU16(data, curPos + 7) <> Word(nw)) or
           (GetU16(data, curPos + 9) <> Word(nh)) then
          didChange := True;
        PutU16(data, curPos + 3, Word(nx));
        PutU16(data, curPos + 5, Word(ny));
        PutU16(data, curPos + 7, Word(nw));
        PutU16(data, curPos + 9, Word(nh));
      end;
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
      AMsg := Format('element %d: %d %s component(s) -> x=%s y=%s w=%s h=%s',
        [slot, matched, typeKey,
         BoolToStr(hasX, IntToStr(x), 'No change'),
         BoolToStr(hasY, IntToStr(y), 'No change'),
         BoolToStr(hasW, IntToStr(w), 'No change'),
         BoolToStr(hasH, IntToStr(h), 'No change')]);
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
