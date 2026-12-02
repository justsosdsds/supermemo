unit uElDataWind;
{$mode objfpc}{$H+}

{ Window : Element data（Stage D-1 接线）。

  .lfm：SM17Stats（原版是 TCategoryButtons 分组面板，本版 compat.pas 把它降级成
  TPanel）+ 右键菜单（Difficulty / Restore layout / Element window / Format
  intervals）。

  本版真做的：
    · 打开时从 info\ElementInfo.dat 里取当前元素（元素窗口发布的
      smactivectx.ActiveSlot，没有就取集合根元素）的 118 字节记录，逐字段解码
      并显示：类型 / titleId / componPos / reps / interval / 下次复习日期(TDateTime)
      / A-Factor(Real48, smnumcodec.DecodeAF) / AF2 / 最后一条历史行号 /
      ReferenceNo / FI(单字节) / TotalPostpones / RecentPostpones / templateId /
      conceptId / ConceptNo / LinkNo / ordinal(6 字节实数)。标题从 registry\Text.*
      取，历史条数从 info\RepetitionHistory.dat 真数。
    · Difficulty：用真实历史算「实测保持率」（grade >= 3 的比例）并与配置的 FI 对比，
      数据不足时明说。
    · Format intervals：在「天数」和「年/月/天」两种写法之间真的切换。
    · Restore layout：把窗口位置/大小恢复成 ini 里记住的那一份（关闭时保存）。
    · Element window：真的把元素窗口 bring to front。
    · 右键菜单弹出时按「有没有数据」启用/禁用条目并同步勾选状态。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TElDataWind = class(TForm)
    SM17Stats: TCategoryButtons;
    PopupMenu1: TPopupMenu;
    MIDifficulty: TMenuItem;
    MIRestoreLayout: TMenuItem;
    MIBringUpTheElementWindow: TMenuItem;
    N1: TMenuItem;
    MIFormatIntervals: TMenuItem;
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormResize(Sender: TObject);
    procedure MIBringUpTheElementWindowClick(Sender: TObject);
    procedure MIDifficultyClick(Sender: TObject);
    procedure MIFormatIntervalsClick(Sender: TObject);
    procedure MIRestoreLayoutClick(Sender: TObject);
    procedure PopupMenu1Popup(Sender: TObject);
    procedure SM17StatsButtonClicked(Sender: TObject);
    procedure SM17StatsCategoryCollapase(Sender: TObject);
    procedure SM17StatsKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure SM17StatsMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function IniPath: string;
    procedure LoadLayout;
    procedure SaveLayout;
    function ResolveSlot(out ARoot: string; out ASlot: Integer): Boolean;
    procedure BuildGrid;
    procedure LoadElementData;
    function FormatIntervalDays(ADays: Integer): string;
    function HistoryStats(ARoot: string; AElemId: Integer;
      out ARows, AGood, ABad: Integer): Boolean;
  protected
    procedure DoShow; override;
  private
    FGrid: TStringGrid;
    FValues: TStringList;      { 字段名 = 值 }
    FRoot: string;
    FSlot: Integer;
    FElemId: Integer;
    FLoaded: Boolean;
    FFormatIntervals: Boolean;
    FIntervalDays: Integer;
  public
    { 验证脚手架 }
    function Loaded: Boolean;
    function FieldCount: Integer;
    function FieldValue(const AName: string): string;
    function DumpText: string;
  end;

var
  ElDataWind: TElDataWind;

implementation

uses
  IniFiles, smsettings, smcollection, smactivectx, smnumcodec;

{$R *.lfm}

const
  ED_SECTION = 'ElementData';

{ 元素类型名（+0 字段） }
function ElementTypeName(AType: Byte): string;
begin
  case AType of
    0: Result := '(Topic)';
    1: Result := '(Item)';
    2: Result := '(Task)';
    3: Result := '(Task?)';
    4: Result := '(Concept)';
  else
    Result := '(unknown)';
  end;
end;

{ 118 字节记录读取（不依赖对齐） }
function RawI32(const Raw: array of Byte; AOff: Integer): LongInt;
begin
  Move(Raw[AOff], Result, SizeOf(LongInt));
end;

function RawU16(const Raw: array of Byte; AOff: Integer): Word;
begin
  Move(Raw[AOff], Result, SizeOf(Word));
end;

function RawU8(const Raw: array of Byte; AOff: Integer): Byte;
begin
  Result := Raw[AOff];
end;

function RawF64(const Raw: array of Byte; AOff: Integer): Double;
begin
  Move(Raw[AOff], Result, SizeOf(Double));
end;

function Raw6Hex(const Raw: array of Byte; AOff: Integer): string;
var
  b: array[0..5] of Byte;
  i: Integer;
begin
  Result := '';
  for i := 0 to 5 do
  begin
    b[i] := Raw[AOff + i];
    Result := Result + IntToHex(b[i], 2);
  end;
end;

function Raw6AsAF(const Raw: array of Byte; AOff: Integer): Double;
var
  b: array[0..5] of Byte;
  i: Integer;
begin
  for i := 0 to 5 do
    b[i] := Raw[AOff + i];
  Result := DecodeAF(b);
end;

function Raw6AsOrdinal(const Raw: array of Byte; AOff: Integer): Double;
var
  b: array[0..5] of Byte;
  i: Integer;
begin
  for i := 0 to 5 do
    b[i] := Raw[AOff + i];
  Result := DecodeOrdinal(b);
end;

procedure TElDataWind.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TElDataWind.IniPath: string;
begin
  Result := SettingsFilePath;
end;

procedure TElDataWind.LoadLayout;
var
  ini: TIniFile;
begin
  if not FileExists(IniPath) then
    Exit;
  try
    ini := TIniFile.Create(IniPath);
    try
      Left := ini.ReadInteger(ED_SECTION, 'Left', Left);
      Top := ini.ReadInteger(ED_SECTION, 'Top', Top);
      if ini.ReadInteger(ED_SECTION, 'Width', 0) > 120 then
        Width := ini.ReadInteger(ED_SECTION, 'Width', Width);
      if ini.ReadInteger(ED_SECTION, 'Height', 0) > 80 then
        Height := ini.ReadInteger(ED_SECTION, 'Height', Height);
      if (ini.ReadInteger(ED_SECTION, 'GridRowH', 0) > 10) and (FGrid <> nil) then
        FGrid.DefaultRowHeight := ini.ReadInteger(ED_SECTION, 'GridRowH', 18);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('eldata: layout read failed: ' + E.Message);
  end;
end;

procedure TElDataWind.SaveLayout;
var
  ini: TIniFile;
begin
  try
    ini := TIniFile.Create(IniPath);
    try
      ini.WriteInteger(ED_SECTION, 'Left', Left);
      ini.WriteInteger(ED_SECTION, 'Top', Top);
      ini.WriteInteger(ED_SECTION, 'Width', Width);
      ini.WriteInteger(ED_SECTION, 'Height', Height);
      if FGrid <> nil then
        ini.WriteInteger(ED_SECTION, 'GridRowH', FGrid.DefaultRowHeight);
      ini.WriteBool(ED_SECTION, 'FormatIntervals', FFormatIntervals);
      ini.UpdateFile;
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('eldata: layout write failed: ' + E.Message);
  end;
end;

function TElDataWind.ResolveSlot(out ARoot: string; out ASlot: Integer): Boolean;
var
  C: TSMCollection;
begin
  Result := False;
  ARoot := '';
  ASlot := 0;
  if HasActiveContext then
  begin
    ARoot := ActiveColl.Root;
    ASlot := ActiveSlot;
    Exit(ARoot <> '');
  end;
  ARoot := CollectionRootFor(Self);
  if ARoot = '' then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if not C.Load then
      Exit;
    ASlot := C.RootOrdinal;
  finally
    C.Free;
  end;
  Result := ASlot >= 1;
end;

procedure TElDataWind.BuildGrid;
begin
  if FGrid <> nil then
    Exit;
  { .lfm 里这个是 TCategoryButtons（compat 里 = TPanel，没有按钮集合）。
    没有可用的分组控件，就真的建一张两列表格来放字段。 }
  FGrid := TStringGrid.Create(Self);
  FGrid.Name := 'SMDataGrid';
  FGrid.Parent := SM17Stats;
  FGrid.Align := alClient;
  FGrid.FixedRows := 1;
  FGrid.FixedCols := 1;
  FGrid.ColCount := 2;
  FGrid.RowCount := 2;
  FGrid.Options := FGrid.Options + [goColSizing, goRowSelect, goVertLine, goHorzLine];
  FGrid.Cells[0, 0] := 'field';
  FGrid.Cells[1, 0] := 'value';
  FGrid.ColWidths[0] := 150;
  FGrid.ColWidths[1] := 260;
  FGrid.DefaultDrawing := True;
end;

function TElDataWind.FormatIntervalDays(ADays: Integer): string;
var
  y, m, d, rest: Integer;
begin
  if not FFormatIntervals then
    Exit(Format('%d days', [ADays]));
  rest := ADays;
  y := rest div 365;
  rest := rest mod 365;
  m := rest div 30;
  d := rest mod 30;
  Result := '';
  if y > 0 then
    Result := Result + IntToStr(y) + 'y ';
  if (y > 0) or (m > 0) then
    Result := Result + IntToStr(m) + 'm ';
  Result := Result + IntToStr(d) + 'd';
  Result := Format('%d days (%s)', [ADays, Trim(Result)]);
end;

function TElDataWind.HistoryStats(ARoot: string; AElemId: Integer;
  out ARows, AGood, ABad: Integer): Boolean;
var
  C: TSMCollection;
  reps: TSMRepetitions;
  i: Integer;
begin
  Result := False;
  ARows := 0;
  AGood := 0;
  ABad := 0;
  if (ARoot = '') or (AElemId < 0) then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if not C.Load then
      Exit;
    reps := C.RepetitionHistory;
    for i := 0 to High(reps) do
      if reps[i].ElementId = AElemId then
      begin
        Inc(ARows);
        { grade >= 3 视为「记住了」；< 3 是遗忘（与 SM 的评分口径一致） }
        if reps[i].Grade >= 3 then
          Inc(AGood)
        else
          Inc(ABad);
      end;
    Result := True;
  finally
    C.Free;
  end;
end;

procedure TElDataWind.LoadElementData;
var
  C: TSMCollection;
  els: TSMElements;
  e: TSMElement;
  title: string;
  i, rows, good, bad: Integer;
  dt: TDateTime;
begin
  FValues.Clear;
  FLoaded := False;
  FElemId := -1;
  FIntervalDays := 0;
  if not ResolveSlot(FRoot, FSlot) then
  begin
    FValues.Add('status=no collection / no element selected');
    Exit;
  end;
  C := TSMCollection.Create(FRoot);
  try
    if not C.Load then
    begin
      FValues.Add('status=collection could not be loaded: ' + FRoot);
      Exit;
    end;
    els := C.Elements;
    if (FSlot < 1) or (FSlot > Length(els)) then
    begin
      FValues.Add(Format('status=slot %d is outside the element table (%d slots)',
        [FSlot, Length(els)]));
      Exit;
    end;
    e := els[FSlot - 1];
    FElemId := e.TitleId;
    title := C.ElementText(e.TitleId);

    FValues.Add(Format('element slot=%d', [FSlot]));
    FValues.Add(Format('title=%s', [title]));
    FValues.Add(Format('+0 type=%d %s', [RawU8(e.Raw, 0), ElementTypeName(RawU8(e.Raw, 0))]));
    FValues.Add(Format('+1 kind/unknown1=%d', [RawU8(e.Raw, 1)]));
    FValues.Add(Format('+2 titleTextId=%d', [RawI32(e.Raw, 2)]));
    FValues.Add(Format('+6 componPos=%d', [RawI32(e.Raw, 6)]));
    FValues.Add(Format('+10 unknownId=%d ($%.8x)', [RawI32(e.Raw, 10), LongWord(RawI32(e.Raw, 10))]));
    FValues.Add(Format('+12 reps=%d', [RawI32(e.Raw, 12)]));
    FValues.Add(Format('+16 interval=%s', [FormatIntervalDays(RawI32(e.Raw, 16))]));
    FIntervalDays := RawI32(e.Raw, 16);
    dt := RawF64(e.Raw, 20);
    if (dt > 100) and (dt < 100000) then
      FValues.Add(Format('+20 next repetition=%s (%.6f)',
        [FormatDateTime('yyyy-mm-dd hh:nn:ss', dt), dt]))
    else
      FValues.Add(Format('+20 next repetition=invalid (%.6f)', [dt]));
    FValues.Add(Format('+28 A-Factor=%.4f (raw %s)', [Raw6AsAF(e.Raw, 28), Raw6Hex(e.Raw, 28)]));
    FValues.Add(Format('+34 ratio/AF2=%.4f (raw %s)', [Raw6AsAF(e.Raw, 34), Raw6Hex(e.Raw, 34)]));
    FValues.Add(Format('+40 last history row=%d', [RawI32(e.Raw, 40)]));
    FValues.Add(Format('+44 ReferenceNo=%d', [RawI32(e.Raw, 44)]));
    FValues.Add(Format('+48 FI=%d (%d%%)', [RawU8(e.Raw, 48), RawU8(e.Raw, 48)]));
    FValues.Add(Format('+49 TotalPostpones=%d', [RawI32(e.Raw, 49)]));
    FValues.Add(Format('+53 RecentPostpones=%d', [RawI32(e.Raw, 53)]));
    FValues.Add(Format('+57 unknown=%d', [RawI32(e.Raw, 57)]));
    FValues.Add(Format('+61 templateId=%d', [RawI32(e.Raw, 61)]));
    FValues.Add(Format('+65 conceptId=%d', [RawI32(e.Raw, 65)]));
    FValues.Add(Format('+69 ConceptNo=%d', [RawI32(e.Raw, 69)]));
    FValues.Add(Format('+73 LinkNo=%d', [RawI32(e.Raw, 73)]));
    FValues.Add(Format('+103 ordinal=%.4f (raw %s)',
      [Raw6AsOrdinal(e.Raw, 103), Raw6Hex(e.Raw, 103)]));

    if HistoryStats(FRoot, FElemId, rows, good, bad) then
    begin
      FValues.Add(Format('history rows=%d (good=%d lapsed=%d)', [rows, good, bad]));
      if rows > 0 then
        FValues.Add(Format('history retention=%.1f%%', [100.0 * good / rows]));
    end
    else
      FValues.Add('history rows=unavailable');

    { 集合级统计里也有一份「今天/总计」，一并显示，便于和上面交叉核对 }
    FValues.Add(Format('stats itemtotal=%d/%d',
      [C.StatsToday('itemtotal'), C.StatsTotal('itemtotal')]));
    FLoaded := True;
  finally
    C.Free;
  end;
end;

procedure TElDataWind.DoShow;
var
  i: Integer;
  p: Integer;
begin
  inherited DoShow;
  BuildGrid;
  LoadElementData;
  Inc(SuppressActions);
  try
    if FValues.Count = 0 then
    begin
      FGrid.RowCount := 2;
      FGrid.Cells[0, 1] := 'status';
      FGrid.Cells[1, 1] := 'no data';
    end
    else
    begin
      FGrid.RowCount := FValues.Count + 1;
      for i := 0 to FValues.Count - 1 do
      begin
        p := Pos('=', FValues[i]);
        if p > 0 then
        begin
          FGrid.Cells[0, i + 1] := System.Copy(FValues[i], 1, p - 1);
          FGrid.Cells[1, i + 1] := System.Copy(FValues[i], p + 1, MaxInt);
        end
        else
        begin
          FGrid.Cells[0, i + 1] := 'info';
          FGrid.Cells[1, i + 1] := FValues[i];
        end;
      end;
    end;
  finally
    Dec(SuppressActions);
  end;
  if FLoaded then
    Caption := Format('Element data  -  slot %d  -  %s',
      [FSlot, FieldValue('title')])
  else
    Caption := 'Element data  -  ' + FieldValue('status');
  LogLine(Format('eldata: slot=%d fields=%d loaded=%s',
    [FSlot, FValues.Count, BoolToStr(FLoaded, 'yes', 'no')]));
end;

procedure TElDataWind.FormCreate(Sender: TObject);
var
  ini: TIniFile;
begin
  FValues := TStringList.Create;
  FLoaded := False;
  FRoot := '';
  FSlot := 0;
  FElemId := -1;
  FFormatIntervals := False;
  try
    ini := TIniFile.Create(IniPath);
    try
      FFormatIntervals := ini.ReadBool(ED_SECTION, 'FormatIntervals', False);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      LogLine('eldata: ini read failed: ' + E.Message);
  end;
  MIFormatIntervals.Checked := FFormatIntervals;
  LoadLayout;
  BuildGrid;
end;

procedure TElDataWind.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  SaveLayout;
  AAction := caHide;
end;

procedure TElDataWind.FormResize(Sender: TObject);
begin
  if FGrid <> nil then
  begin
    FGrid.ColWidths[0] := Max(110, (ClientWidth - 40) div 3);
    FGrid.ColWidths[1] := Max(160, ClientWidth - FGrid.ColWidths[0] - 32);
  end;
end;

procedure TElDataWind.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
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
        Close;
      end;
    VK_F5:
      begin
        AKey := 0;
        DoShow;
      end;
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TElDataWind.PopupMenu1Popup(Sender: TObject);
var
  has: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PopupMenu1Popup');
    Exit;
  end;
  has := FLoaded and (FElemId >= 0);
  MIDifficulty.Enabled := has;
  MIRestoreLayout.Enabled := True;
  MIBringUpTheElementWindow.Enabled := HasActiveContext;
  MIFormatIntervals.Checked := FFormatIntervals;
  MIFormatIntervals.Enabled := has;
  WiredAction(Sender, 'PopupMenu1Popup');
end;

procedure TElDataWind.MIDifficultyClick(Sender: TObject);
var
  rows, good, bad: Integer;
  measured, af: Double;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDifficultyClick');
    Exit;
  end;
  if not FLoaded then
  begin
    MessageDlg('Element data', 'No element data is loaded.', mtInformation, [mbOK], 0);
    WiredAction(Sender, 'MIDifficultyClick');
    Exit;
  end;
  af := StrToFloatDef(FieldValue('+28 A-Factor'), 0);
  msg := Format('Element slot %d' + LineEnding +
    'A-Factor: %.4f' + LineEnding + 'FI setting: %s' + LineEnding +
    'interval: %s' + LineEnding,
    [FSlot, af, FieldValue('+48 FI'), FieldValue('+16 interval')]);
  if HistoryStats(FRoot, FElemId, rows, good, bad) and (rows > 0) then
  begin
    measured := 100.0 * good / rows;
    msg := msg + LineEnding + Format('measured retention: %.1f%% over %d repetitions '
      + '(%d lapses)', [measured, rows, bad]) + LineEnding;
    if measured < StrToFloatDef(FieldValue('+48 FI'), 10) then
      msg := msg + 'The element is harder than the forgetting index suggests.'
    else
      msg := msg + 'The element keeps at least the configured forgetting index.';
  end
  else
    msg := msg + LineEnding + 'No repetition history: difficulty cannot be measured yet.';
  MessageDlg('Element difficulty', msg, mtInformation, [mbOK], 0);
  LogLine('eldata: difficulty requested');
  WiredAction(Sender, 'MIDifficultyClick');
end;

procedure TElDataWind.MIFormatIntervalsClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIFormatIntervalsClick');
    Exit;
  end;
  FFormatIntervals := not FFormatIntervals;
  MIFormatIntervals.Checked := FFormatIntervals;
  SaveLayout;
  DoShow;
  LogLine(Format('eldata: FormatIntervals=%s',
    [BoolToStr(FFormatIntervals, 'yes', 'no')]));
  WiredAction(Sender, 'MIFormatIntervalsClick');
end;

procedure TElDataWind.MIRestoreLayoutClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIRestoreLayoutClick');
    Exit;
  end;
  LoadLayout;
  if FGrid <> nil then
  begin
    FGrid.ColWidths[0] := Max(110, (ClientWidth - 40) div 3);
    FGrid.ColWidths[1] := Max(160, ClientWidth - FGrid.ColWidths[0] - 32);
    FGrid.DefaultRowHeight := 18;
  end;
  LogLine(Format('eldata: layout restored %d,%d %dx%d',
    [Left, Top, Width, Height]));
  WiredAction(Sender, 'MIRestoreLayoutClick');
end;

procedure TElDataWind.MIBringUpTheElementWindowClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBringUpTheElementWindowClick');
    Exit;
  end;
  if (ActiveForm <> nil) and ActiveForm.Visible then
  begin
    ActiveForm.BringToFront;
    ActiveForm.SetFocus;
    LogLine('eldata: element window brought to front');
  end
  else
  begin
    MessageDlg('Element data', 'The element window is not open.', mtInformation,
      [mbOK], 0);
    LogLine('eldata: element window not available');
  end;
  WiredAction(Sender, 'MIBringUpTheElementWindowClick');
end;

procedure TElDataWind.SM17StatsButtonClicked(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SM17StatsButtonClicked');
    Exit;
  end;
  { compat 把 TCategoryButtons 换成 TPanel，没有按钮可点：
    这里让点击面板等于刷新数据（原版点分组标签也是重新聚焦） }
  DoShow;
  LogLine('eldata: refresh by panel click');
  WiredAction(Sender, 'SM17StatsButtonClicked');
end;

procedure TElDataWind.SM17StatsCategoryCollapase(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SM17StatsCategoryCollapase');
    Exit;
  end;
  LogLine('eldata: category collapse not applicable (panel stub)');
  WiredAction(Sender, 'SM17StatsCategoryCollapase');
end;

procedure TElDataWind.SM17StatsKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SM17StatsKeyDown');
    Exit;
  end;
  case AKey of
    VK_F5:
      begin
        AKey := 0;
        DoShow;
      end;
    VK_ESCAPE:
      begin
        AKey := 0;
        Close;
      end;
  end;
  WiredAction(Sender, 'SM17StatsKeyDown');
end;

procedure TElDataWind.SM17StatsMouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
var
  p: TPoint;
  r, c: Integer;
begin
  if (FGrid = nil) or not FLoaded then
    Exit;
  p := FGrid.ScreenToClient(Mouse.CursorPos);
  FGrid.MouseToCell(p.X, p.Y, c, r);
  if (r >= 1) and (r < FGrid.RowCount) and (c >= 0) then
    SM17Stats.Hint := FGrid.Cells[0, r] + ' = ' + FGrid.Cells[1, r]
  else
    SM17Stats.Hint := '';
end;

function TElDataWind.Loaded: Boolean;
begin
  Result := FLoaded;
end;

function TElDataWind.FieldCount: Integer;
begin
  Result := FValues.Count;
end;

function TElDataWind.FieldValue(const AName: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to FValues.Count - 1 do
    if System.Copy(FValues[i], 1, Length(AName) + 1) = AName + '=' then
      Exit(System.Copy(FValues[i], Length(AName) + 2, MaxInt));
end;

function TElDataWind.DumpText: string;
begin
  Result := FValues.Text;
end;

initialization
  if GetClass('TElDataWind') = nil then
    RegisterClass(TElDataWind);

end.
