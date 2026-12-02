unit uOrderEditor;
{$mode objfpc}{$H+}

{ 组件顺序编辑器（原版 TOrderEditor，"Component Order Editor"）。

  .lfm 里 StringGrid1 开了 goRowMoving，Hint 写的是「拖放行改变组件顺序」。

  本复刻接上的真实行为（真的改 compon.dat）：
    1. 当前元素（DlgElementId）的组件组位置来自 ElementInfo 的 +6（componPos）；
    2. 用 smcompon.ParseGroup 解析出组头 / 参数块 / 每个组件的类型头与大小，
       填进网格：列 0 = 原组件序号、列 1 = 类型、列 2 = 注册表成员号、
       列 3 = 几何（left,top,width,height）；
    3. StringGrid1RowMoved：把拖动的行真的记进内存顺序（FOrder），并重排网格；
    4. OK：按新顺序重建组件区（每个组件块自带头和尺寸，交换顺序后仍是
       合法的首尾相接字节流），**只改组件顺序**；组头里的阅读位置
       ReadPointComponent 归零（否则会指到换位后的别的组件），其余字节不动；
       两阶段写回 info\compon.dat；
    5. Cancel / Esc：放弃修改，mrCancel 关闭；
    6. 没有组件的元素：网格为空并说明，不写盘。

  说明：这里只改元素自己的组件组，不动 Template 族里的模板组。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection, smcompon;

type
  TOrderEditor = class(TForm)
    StringGrid1: TStringGrid;
    Panel1: TPanel;
    OK: TBitBtn;
    Cancel: TBitBtn;
    procedure CancelKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure StringGrid1RowMoved(Sender: TObject; FromIndex, AToIndex: Integer);
  private
    FRoot: string;
    FSlot: Integer;
    FComponPos: Integer;
    FCompon: TBytes;
    FGroup: TSMComponentGroup;
    FOrder: array of Integer;        { 新顺序：新位置 -> 原组件下标 }
    FLoaded: Boolean;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function LoadGroup: Boolean;
    procedure FillGrid;
    procedure MoveOrder(AFrom, ATo: Integer);
    function ApplyOrder: Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  public
    function MoveComponent(AFrom, ATo: Integer): Boolean;
    property Note: string read FNote;
  end;

var
  OrderEditor: TOrderEditor;

implementation

uses
  smsettings, smextract, uElParamDlg;

{$R *.lfm}

procedure TOrderEditor.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TOrderEditor.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

function TOrderEditor.LoadGroup: Boolean;
var
  rec: TBytes;
  err: string;
  i: Integer;
  path: string;
  data: TBytes;
begin
  Result := False;
  FLoaded := False;
  FNote := '';
  SetLength(FOrder, 0);
  FRoot := DlgRoot;
  FSlot := DlgElementId;
  if FRoot = '' then
  begin
    FNote := 'no collection open';
    Exit;
  end;
  if not ReadElementRec(FRoot, FSlot, rec, err) then
  begin
    FNote := 'element ' + IntToStr(FSlot) + ': ' + err;
    Exit;
  end;
  FComponPos := GetI32(rec, EP_COMPONPOS);
  if FComponPos < 0 then
  begin
    FNote := Format('element %d has no component group (componPos = -1)', [FSlot]);
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim + 'compon.dat';
  if not ReadWholeFile(path, data) then
  begin
    FNote := 'cannot read ' + path;
    Exit;
  end;
  if not ParseGroup(data, FComponPos, FGroup) then
  begin
    FNote := Format('componPos %d is not a component group in compon.dat', [FComponPos]);
    Exit;
  end;
  if FGroup.Count = 0 then
  begin
    FNote := 'the component group of this element is empty';
    Exit;
  end;
  if (FGroup.Layout = 'truncated') or (FGroup.Layout = 'inconsistent') then
  begin
    FNote := 'component group layout is ' + FGroup.Layout + '; refusing to rewrite it';
    Exit;
  end;
  FCompon := data;
  SetLength(FOrder, FGroup.Count);
  for i := 0 to FGroup.Count - 1 do
    FOrder[i] := i;
  FLoaded := True;
  FNote := Format('element %d: %d component(s) at componPos %d (%s layout)',
    [FSlot, FGroup.Count, FComponPos, FGroup.Layout]);
  Result := True;
end;

procedure TOrderEditor.FillGrid;
var
  i, idx: Integer;
  c: TSMComponent;
begin
  if StringGrid1 = nil then
    Exit;
  if not FLoaded then
  begin
    StringGrid1.RowCount := 2;
    StringGrid1.ColCount := 4;
    StringGrid1.Cells[0, 0] := '#';
    StringGrid1.Cells[1, 0] := 'Type';
    StringGrid1.Cells[2, 0] := 'Registry';
    StringGrid1.Cells[3, 0] := 'Geometry';
    StringGrid1.Cells[0, 1] := FNote;
    StringGrid1.Cells[1, 1] := '';
    StringGrid1.Cells[2, 1] := '';
    StringGrid1.Cells[3, 1] := '';
    Exit;
  end;
  StringGrid1.ColCount := 4;
  StringGrid1.RowCount := FGroup.Count + 1;
  StringGrid1.Cells[0, 0] := '#';
  StringGrid1.Cells[1, 0] := 'Type';
  StringGrid1.Cells[2, 0] := 'Registry';
  StringGrid1.Cells[3, 0] := 'Geometry';
  StringGrid1.ColWidths[0] := 34;
  StringGrid1.ColWidths[1] := 90;
  StringGrid1.ColWidths[2] := 80;
  StringGrid1.ColWidths[3] := 230;
  for i := 0 to FGroup.Count - 1 do
  begin
    idx := FOrder[i];
    c := FGroup.Components[idx];
    StringGrid1.Cells[0, i + 1] := IntToStr(idx + 1);
    StringGrid1.Cells[1, i + 1] := c.TypeName;
    StringGrid1.Cells[2, i + 1] := IntToStr(c.RegistryId);
    StringGrid1.Cells[3, i + 1] := Format('%d,%d %dx%d',
      [c.Left, c.Top, c.Width, c.Height]);
  end;
end;

procedure TOrderEditor.MoveOrder(AFrom, ATo: Integer);
var
  i, v: Integer;
  tmp: array of Integer;
begin
  if (not FLoaded) or (AFrom < 0) or (ATo < 0)
    or (AFrom >= Length(FOrder)) or (ATo >= Length(FOrder)) or (AFrom = ATo) then
    Exit;
  SetLength(tmp, Length(FOrder));
  for i := 0 to High(FOrder) do
    tmp[i] := FOrder[i];
  v := tmp[AFrom];
  if AFrom < ATo then
    for i := AFrom to ATo - 1 do
      tmp[i] := tmp[i + 1]
  else
    for i := AFrom downto ATo + 1 do
      tmp[i] := tmp[i - 1];
  tmp[ATo] := v;
  for i := 0 to High(tmp) do
    FOrder[i] := tmp[i];
end;

function TOrderEditor.MoveComponent(AFrom, ATo: Integer): Boolean;
begin
  Result := False;
  if not FLoaded then
    Exit;
  MoveOrder(AFrom, ATo);
  FillGrid;
  Result := True;
end;

function TOrderEditor.ApplyOrder: Boolean;
var
  areaStart, areaLen, pos, i, k, sz, header, count: Integer;
  blocks: array of TBytes;
  newArea: TBytes;
  prefixLen, suffixStart: Integer;
  outData: TBytes;
  err: string;
  path: string;
begin
  Result := False;
  if not FLoaded then
  begin
    FNote := 'nothing to apply: no component group loaded';
    Exit;
  end;
  { 组件区起点：组头 11 字节 + skip 参数块 }
  areaStart := FComponPos + 11 + FGroup.Skip;
  count := FGroup.Count;
  SetLength(blocks, count);
  pos := areaStart;
  areaLen := 0;
  for i := 0 to count - 1 do
  begin
    if pos + 2 > Length(FCompon) then
    begin
      FNote := 'component area truncated';
      Exit;
    end;
    Move(FCompon[pos], header, 2);
    sz := ComponentSize(header);
    if (sz < 3) or (pos + sz > Length(FCompon)) then
    begin
      FNote := Format('component %d has a bad size (%d)', [i + 1, sz]);
      Exit;
    end;
    blocks[i] := Copy(FCompon, pos, sz);
    Inc(pos, sz);
    Inc(areaLen, sz);
  end;
  { 按新顺序拼接 }
  SetLength(newArea, areaLen);
  k := 0;
  for i := 0 to count - 1 do
  begin
    sz := Length(blocks[FOrder[i]]);
    Move(blocks[FOrder[i]][0], newArea[k], sz);
    Inc(k, sz);
  end;
  { 组头 + 前缀 + 新组件区 + 后缀；阅读位置组件号归零（偏移 RP_COMPONENT=30） }
  prefixLen := areaStart;
  suffixStart := areaStart + areaLen;
  SetLength(outData, Length(FCompon));
  Move(FCompon[0], outData[0], prefixLen);
  Move(newArea[0], outData[prefixLen], areaLen);
  if suffixStart < Length(FCompon) then
    Move(FCompon[suffixStart], outData[suffixStart], Length(FCompon) - suffixStart);
  if FGroup.Skip >= RP_COMPONENT + 1 then
    outData[FComponPos + 11 + RP_COMPONENT] := 0;

  path := IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim + 'compon.dat';
  if not CommitOneFile(path, outData, err) then
  begin
    FNote := 'write failed: ' + err;
    Exit;
  end;
  FNote := Format('component order of element %d written to info\compon.dat (%d components)',
    [FSlot, count]);
  Result := True;
end;

procedure TOrderEditor.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  SetLength(FOrder, 0);
  if StringGrid1 <> nil then
  begin
    StringGrid1.Options := StringGrid1.Options + [goRowMoving, goColSizing];
    StringGrid1.FixedRows := 1;
  end;
end;

procedure TOrderEditor.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  LoadGroup;
  FillGrid;
  Caption := Format('Component Order Editor - element %d', [FSlot]);
end;

procedure TOrderEditor.FormActivate(Sender: TObject);
begin
  if (StringGrid1 <> nil) and StringGrid1.CanFocus then
    StringGrid1.SetFocus;
end;

procedure TOrderEditor.FormDeactivate(Sender: TObject);
begin
  if Caption <> '' then
    Hint := FNote;
end;

procedure TOrderEditor.FormResize(Sender: TObject);
begin
  if (StringGrid1 <> nil) and (Panel1 <> nil) then
    StringGrid1.Height := Max(20, ClientHeight - Panel1.Height);
end;

procedure TOrderEditor.StringGrid1RowMoved(Sender: TObject; FromIndex, AToIndex: Integer);
begin
  if SuppressActions > 0 then
    Exit;
  { 网格行 1..N 对应组件 0..N-1 }
  MoveOrder(FromIndex - 1, AToIndex - 1);
  FillGrid;
  FNote := Format('component order changed: row %d -> %d', [FromIndex, AToIndex]);
  WiredAction(Sender, 'StringGrid1RowMoved');
end;

procedure TOrderEditor.OKClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if not FLoaded then
  begin
    MessageNote('Component order', FNote, mtWarning);
    Exit;
  end;
  if ApplyOrder then
  begin
    MessageNote('Component order', FNote, mtInformation);
    ModalResult := mrOk;
    Close;
  end
  else
    MessageNote('Component order', FNote, mtError);
  WiredAction(Sender, 'OKClick');
end;

procedure TOrderEditor.CancelKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
    Exit;
  if AKey = VK_ESCAPE then
  begin
    AKey := 0;
    ModalResult := mrCancel;
    Close;
    Exit;
  end;
  WiredAction(Sender, 'CancelKeyDown');
end;

initialization
  if GetClass('TOrderEditor') = nil then
    RegisterClass(TOrderEditor);

end.
