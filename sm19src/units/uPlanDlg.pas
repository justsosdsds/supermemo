unit uPlanDlg;

{ SuperMemo 19 Plan (uPlanDlg) —— 从「空壳 + DispatchAction」接到真实数据。

  数据格式（实测自原版 sm19.exe，见 work/t6 的探针脚本与 REPORT）：

    <SuperMemo>\plans\<schedule>.txt   (全局 plans 目录；原版 [Schedule] Last schedule
                                       写在 <SuperMemo>\bin\supermemo.ini)

      [Length]
      Hours=16
      [Schedule]
      Activity1=0 00:00 Read a book
      Activity2=0 01:30 Write report

  即：`[Length] Hours=<一天的小时数>`；`[Schedule]` 下每个 ActivityN 一行，
  第一个记号是 F/R 标志（实测默认 0），第二个是开始时间 HH:MM，其余是活动描述。
  我们只写这三样（不猜别的字段），未知键原样保留。

  界面行为：
    - 计划列表：序号 / 开始时间 / 活动描述 / 累计时间
    - 选择计划（ComboBox）、修改小时数（LenEdit）、保存（Save）
    - 添加（Insert）、删除、上下移动、编辑描述、拆分、合并、终止
    - Begin：把选中活动的开始时间设为当前时间；Begin and Shift：后续活动一起平移
    - 报警 / MP3 / 导入日记 / 统计归档 / 调整优化 等：没有数据格式证据，给明确提示

  Plan 参数（PlanParams）在原版存于 <SuperMemo>\bin\supermemo.ini 的 [Plan]；
  本复刻把「活动选项」写进自己的 sm19settings.ini，见 uPlanParamDlg。
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, IniFiles, compat, smactions, smsettings;

type
  TPlanActivity = record
    Flags: string;      { F/R 标志，实测 "0" }
    StartMin: Integer;  { 0..1439 }
    Text: string;
  end;
  TPlanActivityArray = array of TPlanActivity;

  TPlanDlg = class(TForm)
    StringGrid1: TStringGrid;
    ToolBar1: TToolBar;
    Panel2: TPanel;
    Label1: TLabel;
    LenEdit: TEdit;
    ComboBox1: TComboBox;
    ToolButton4: TToolButton;
    MenuBtn: TToolButton;
    SaveBtn: TToolButton;
    SetTimeBtn: TToolButton;
    ExportBtn: TToolButton;
    OffendersBtn: TToolButton;
    EditBtn: TToolButton;
    Totals: TToolButton;
    AdjustBtn: TToolButton;
    SplitBtn: TToolButton;
    ToolButton2: TToolButton;
    PopupMenu1: TPopupMenu;
    MIOpen: TMenuItem;
    MINew: TMenuItem;
    Save1: TMenuItem;
    MISaveAs: TMenuItem;
    N2: TMenuItem;
    MIEdit: TMenuItem;
    MIEditParameters: TMenuItem;
    N3: TMenuItem;
    MIBegin1: TMenuItem;
    MIInsert: TMenuItem;
    MIDelete: TMenuItem;
    MISplit: TMenuItem;
    MIMerge: TMenuItem;
    MIFixStartTime: TMenuItem;
    MITerminate: TMenuItem;
    N4: TMenuItem;
    Alarm1: TMenuItem;
    MIBegin2: TMenuItem;
    MIREmind: TMenuItem;
    N7: TMenuItem;
    MISetAlarm: TMenuItem;
    MIStopAlarm: TMenuItem;
    N6: TMenuItem;
    MIChooseMP3: TMenuItem;
    Tools1: TMenuItem;
    MIExport: TMenuItem;
    otals1: TMenuItem;
    MIDelays: TMenuItem;
    MIArchive: TMenuItem;
    N5: TMenuItem;
    MIAdjust: TMenuItem;
    MIAdjustFromNow: TMenuItem;
    MIAdjustFromSelected: TMenuItem;
    N10: TMenuItem;
    MIBeginAndShift: TMenuItem;
    MIReset: TMenuItem;
    N9: TMenuItem;
    MIImportDiary: TMenuItem;
    MIImportStatistics: TMenuItem;
    MIArchiveSchedules: TMenuItem;
    MIPasteFromDiary: TMenuItem;
    N11: TMenuItem;
    MIProcessSchedules: TMenuItem;
    N1: TMenuItem;
    Close1: TMenuItem;
    N8: TMenuItem;
    MISelectPlan: TMenuItem;
    InvBlockedShortcuts1: TMenuItem;
    InvNone1: TMenuItem;
    Inv1: TMenuItem;
    InvBlockF31: TMenuItem;
    InvBlockCtrlD1: TMenuItem;
    BlockCtrlR1: TMenuItem;
    Randomize1: TMenuItem;
    InvSleepChart1: TMenuItem;
    SaveDialog1: TSaveDialog;
    OpenDialog1: TOpenDialog;
    Timer1: TTimer;
    procedure AdjustBtnClick(Sender: TObject);
    procedure Alarm1Click(Sender: TObject);
    procedure Close1Click(Sender: TObject);
    procedure ComboBox1Change(Sender: TObject);
    procedure ComboBox1Click(Sender: TObject);
    procedure ComboBox1DropDown(Sender: TObject);
    procedure ComboBox1KeyPress(Sender: TObject; var AKey: Char);
    procedure EditBtnClick(Sender: TObject);
    procedure ExportBtnClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure InvSleepChart1Click(Sender: TObject);
    procedure LenEditChange(Sender: TObject);
    procedure LenEditExit(Sender: TObject);
    procedure LenEditKeyPress(Sender: TObject; var AKey: Char);
    procedure MIAdjustFromNowClick(Sender: TObject);
    procedure MIAdjustFromSelectedClick(Sender: TObject);
    procedure MIArchiveClick(Sender: TObject);
    procedure MIArchiveSchedulesClick(Sender: TObject);
    procedure MIBegin2Click(Sender: TObject);
    procedure MIBeginAndShiftClick(Sender: TObject);
    procedure MIChooseMP3Click(Sender: TObject);
    procedure MIDelaysClick(Sender: TObject);
    procedure MIDeleteClick(Sender: TObject);
    procedure MIEditClick(Sender: TObject);
    procedure MIEditParametersClick(Sender: TObject);
    procedure MIExportClick(Sender: TObject);
    procedure MIFixStartTimeClick(Sender: TObject);
    procedure MIImportDiaryClick(Sender: TObject);
    procedure MIImportStatisticsClick(Sender: TObject);
    procedure MIInsertClick(Sender: TObject);
    procedure MIMergeClick(Sender: TObject);
    procedure MINewClick(Sender: TObject);
    procedure MIOpenClick(Sender: TObject);
    procedure MIPasteFromDiaryClick(Sender: TObject);
    procedure MIProcessSchedulesClick(Sender: TObject);
    procedure MIREmindClick(Sender: TObject);
    procedure MIResetClick(Sender: TObject);
    procedure MISaveAsClick(Sender: TObject);
    procedure MISelectPlanClick(Sender: TObject);
    procedure MISetAlarmClick(Sender: TObject);
    procedure MISplitClick(Sender: TObject);
    procedure MIStopAlarmClick(Sender: TObject);
    procedure MITerminateClick(Sender: TObject);
    procedure MenuBtnClick(Sender: TObject);
    procedure SaveBtnClick(Sender: TObject);
    procedure SetTimeBtnClick(Sender: TObject);
    procedure SplitBtnClick(Sender: TObject);
    procedure StringGrid1DblClick(Sender: TObject);
    procedure StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer; ARect: TRect; AState: TGridDrawState);
    procedure StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure StringGrid1KeyPress(Sender: TObject; var AKey: Char);
    procedure StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid1MouseUp(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid1RowMoved(Sender: TObject; FromIndex, AToIndex: Integer);
    procedure StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
    procedure Timer1Timer(Sender: TObject);
    procedure TotalsClick(Sender: TObject);
  private
    FScheduleName: string;
    FHours: Integer;
    FActivities: TPlanActivityArray;
    FExtra: TStringList;
    FModified: Boolean;
    FSelected: Integer;
    FLoading: Boolean;
    procedure SetModified(AValue: Boolean);
    procedure RefreshScheduleNames;
    procedure RefreshGrid;
    procedure SelectRow(ARow: Integer);
    function CurrentIndex: Integer;
    function GridRowToIndex(ARow: Integer): Integer;
    function IndexToGridRow(AIndex: Integer): Integer;
    function SchedulePath(const AName: string): string;
    procedure LoadCurrent;
    procedure LoadFromFile(const APath: string; const AName: string);
    procedure SaveCurrent(ASilent: Boolean);
    procedure NewSchedule(const AName: string);
    procedure AddActivity(const AText: string; AStartMin: Integer; AAfter: Integer);
    procedure DeleteActivity(AIndex: Integer);
    procedure MoveActivity(AFrom, ATo: Integer);
    procedure EditActivity(AIndex: Integer);
    procedure BeginActivity(AShift: Boolean);
    procedure SplitActivity(AIndex: Integer);
    procedure MergeActivity(AIndex: Integer);
    procedure TerminateFrom(AIndex: Integer);
    procedure ReflowFrom(AIndex, AStepMin: Integer);
    procedure ShowTotals;
    procedure ShowDelays;
    procedure ExportHTML;
    procedure NotWired(const AWhat, AWhy: string);
    procedure PersistLastSchedule;
    function NowMinutes: Integer;
    procedure FillScheduleNames;
  public
  end;

var
  PlanDlg: TPlanDlg;

implementation

{$R *.lfm}

const
  PLAN_COL_F = 0;
  PLAN_COL_R = 1;
  PLAN_COL_START = 2;
  PLAN_COL_ACT = 3;
  PLAN_COL_TOTAL = 5;

function Pad2(N: Integer): string;
begin
  Result := Format('%.2d', [N]);
end;

{ 原版把日程文件放在 <SuperMemo>\plans\*.txt，日程目录是全局的（与集合无关）。
  本复刻优先用自己的 exe\plans，其次用原版安装的 C:\supermemo\plans（这样复刻
  版能直接读到已经存在的日程）；都没有就建 exe\plans。 }
function PlanDir: string;
var
  d: string;
begin
  d := ExtractFilePath(ParamStr(0)) + 'plans';
  if DirectoryExists(d) then
    Exit(d);
  if DirectoryExists('C:\supermemo\plans') then
    Exit('C:\supermemo\plans');
  ForceDirectories(d);
  Result := d;
end;

{ 原版全局配置：<SuperMemo>\bin\supermemo.ini，[Schedule] Last schedule 指向
  当前日程文件。找不到时返回空串。 }
function BinIniPath: string;
begin
  Result := 'C:\supermemo\bin\supermemo.ini';
end;

function MinutesToHHMM(M: Integer): string;
begin
  M := M mod (24 * 60);
  if M < 0 then
    M := 0;
  Result := Pad2(M div 60) + ':' + Pad2(M mod 60);
end;

function TryHHMM(const S: string; out M: Integer): Boolean;
var
  p, h, mi: Integer;
  a, b: string;
begin
  Result := False;
  M := 0;
  p := Pos(':', S);
  if p = 0 then
    Exit;
  a := Trim(Copy(S, 1, p - 1));
  b := Trim(Copy(S, p + 1, MaxInt));
  if not TryStrToInt(a, h) then
    Exit;
  if not TryStrToInt(b, mi) then
    Exit;
  if (h < 0) or (h > 23) or (mi < 0) or (mi > 59) then
    Exit;
  M := h * 60 + mi;
  Result := True;
end;

function TPlanDlg.SchedulePath(const AName: string): string;
begin
  Result := PlanDir + PathDelim + AName + '.txt';
end;

procedure TPlanDlg.SetModified(AValue: Boolean);
begin
  FModified := AValue;
  Caption := 'Schedule plan';
  if FModified then
    Caption := Caption + ' *';
end;

procedure TPlanDlg.PersistLastSchedule;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteString('Plan', 'LastSchedule', FScheduleName);
    ini.WriteInteger('Plan', 'Hours', FHours);
  finally
    ini.Free;
  end;
end;

procedure TPlanDlg.FillScheduleNames;
var
  sr: TSearchRec;
  base: string;
  saved: string;
begin
  saved := ComboBox1.Text;
  Inc(SuppressActions);
  try
    ComboBox1.Items.BeginUpdate;
    try
      ComboBox1.Items.Clear;
      if FindFirst(PlanDir + PathDelim + '*.txt', faAnyFile, sr) = 0 then
      begin
        repeat
          if (sr.Attr and faDirectory) = 0 then
          begin
            base := ChangeFileExt(sr.Name, '');
            if base <> '' then
              ComboBox1.Items.Add(base);
          end;
        until FindNext(sr) <> 0;
        FindClose(sr);
      end;
    finally
      ComboBox1.Items.EndUpdate;
    end;
  finally
    Dec(SuppressActions);
  end;
  FLoading := True;
  try
    if (saved <> '') and (ComboBox1.Items.IndexOf(saved) >= 0) then
      ComboBox1.Text := saved
    else if FScheduleName <> '' then
      ComboBox1.Text := FScheduleName;
  finally
    FLoading := False;
  end;
end;

procedure TPlanDlg.RefreshScheduleNames;
begin
  FillScheduleNames;
end;

function TPlanDlg.CurrentIndex: Integer;
begin
  Result := GridRowToIndex(StringGrid1.Row);
  if (Result < 0) or (Result >= Length(FActivities)) then
    Result := -1;
end;

function TPlanDlg.GridRowToIndex(ARow: Integer): Integer;
begin
  Result := ARow - StringGrid1.FixedRows;
  if (Result < 0) or (Result >= Length(FActivities)) then
    Result := -1;
end;

function TPlanDlg.IndexToGridRow(AIndex: Integer): Integer;
begin
  Result := AIndex + StringGrid1.FixedRows;
end;

function TPlanDlg.NowMinutes: Integer;
var
  h, m, s, ms: Word;
begin
  DecodeTime(Now, h, m, s, ms);
  Result := h * 60 + m;
end;

procedure TPlanDlg.RefreshGrid;
var
  i, row, total: Integer;
  nextStart: Integer;
begin
  Inc(SuppressActions);
  StringGrid1.BeginUpdate;
  try
    StringGrid1.RowCount := Max(Length(FActivities) + StringGrid1.FixedRows + 8,
      StringGrid1.FixedRows + 2);
    for i := 0 to StringGrid1.RowCount - 1 do
    begin
      StringGrid1.Cells[PLAN_COL_F, i] := '';
      StringGrid1.Cells[PLAN_COL_R, i] := '';
      StringGrid1.Cells[PLAN_COL_START, i] := '';
      StringGrid1.Cells[PLAN_COL_ACT, i] := '';
      StringGrid1.Cells[4, i] := '';
      StringGrid1.Cells[PLAN_COL_TOTAL, i] := '';
    end;
    row := StringGrid1.FixedRows;
    StringGrid1.Cells[PLAN_COL_F, 0] := 'F';
    StringGrid1.Cells[PLAN_COL_R, 0] := 'R';
    StringGrid1.Cells[PLAN_COL_START, 0] := 'Start';
    StringGrid1.Cells[PLAN_COL_ACT, 0] := 'Activity';
    StringGrid1.Cells[PLAN_COL_TOTAL, 0] := 'Total';
    for i := 0 to High(FActivities) do
    begin
      StringGrid1.Cells[PLAN_COL_START, row] := MinutesToHHMM(FActivities[i].StartMin);
      StringGrid1.Cells[PLAN_COL_ACT, row] := FActivities[i].Text;
      if Length(FActivities[i].Flags) >= 1 then
        StringGrid1.Cells[PLAN_COL_F, row] := FActivities[i].Flags[1];
      if Length(FActivities[i].Flags) >= 2 then
        StringGrid1.Cells[PLAN_COL_R, row] := FActivities[i].Flags[2];
      if i < High(FActivities) then
      begin
        nextStart := FActivities[i + 1].StartMin;
        if nextStart < FActivities[i].StartMin then
          nextStart := nextStart + 24 * 60;
        total := nextStart - FActivities[i].StartMin;
        StringGrid1.Cells[PLAN_COL_TOTAL, row] := IntToStr(total);
      end
      else
        StringGrid1.Cells[PLAN_COL_TOTAL, row] := '-';
      Inc(row);
    end;
    LenEdit.Text := IntToStr(FHours);
  finally
    StringGrid1.EndUpdate;
    Dec(SuppressActions);
  end;
  SelectRow(FSelected);
end;

procedure TPlanDlg.SelectRow(ARow: Integer);
begin
  if ARow < 0 then
    ARow := 0;
  if ARow >= StringGrid1.RowCount then
    ARow := StringGrid1.RowCount - 1;
  FSelected := ARow;
  StringGrid1.Row := ARow;
end;

procedure TPlanDlg.LoadCurrent;
var
  schedName, iniPath, saved: string;
  ini: TIniFile;
  sr: TSearchRec;
begin
  schedName := FScheduleName;
  if schedName = '' then
  begin
    schedName := '';
    ini := TIniFile.Create(SettingsFilePath);
    try
      schedName := ini.ReadString('Plan', 'LastSchedule', '');
      FHours := ini.ReadInteger('Plan', 'Hours', 16);
    finally
      ini.Free;
    end;
  end;
  { 回退：读原版 <SuperMemo>\bin\supermemo.ini 的 [Schedule] Last schedule }
  if schedName = '' then
  begin
    iniPath := BinIniPath;
    if FileExists(iniPath) then
    begin
      ini := TIniFile.Create(iniPath);
      try
        saved := ini.ReadString('Schedule', 'Last schedule', '');
      finally
        ini.Free;
      end;
      if saved <> '' then
        schedName := ChangeFileExt(ExtractFileName(saved), '');
    end;
  end;
  if schedName = '' then
  begin
    if FindFirst(PlanDir + PathDelim + '*.txt', faAnyFile, sr) = 0 then
    begin
      try
        if (sr.Attr and faDirectory) = 0 then
          schedName := ChangeFileExt(sr.Name, '');
      finally
        FindClose(sr);
      end;
    end;
  end;
  if schedName = '' then
    schedName := 'Default schedule';
  LoadFromFile(SchedulePath(schedName), schedName);
  RefreshScheduleNames;
  ComboBox1.Text := schedName;
end;

procedure TPlanDlg.LoadFromFile(const APath, AName: string);
var
  sl: TStringList;
  i, p: Integer;
  line, sec, key, val, flags, tim, txt: string;
  n, sp, m: Integer;
  act: TPlanActivity;
begin
  FScheduleName := AName;
  FHours := 16;
  FActivities := nil;
  FExtra.Clear;
  if FileExists(APath) then
  begin
    sl := TStringList.Create;
    try
      sl.LoadFromFile(APath);
      sec := '';
      for i := 0 to sl.Count - 1 do
      begin
        line := Trim(sl[i]);
        if line = '' then
          Continue;
        if (line[1] = '[') and (line[Length(line)] = ']') then
        begin
          sec := LowerCase(Trim(Copy(line, 2, Length(line) - 2)));
          Continue;
        end;
        p := Pos('=', line);
        if p = 0 then
        begin
          FExtra.Add(line);
          Continue;
        end;
        key := Trim(Copy(line, 1, p - 1));
        val := Trim(Copy(line, p + 1, MaxInt));
        if (sec = 'length') and SameText(key, 'Hours') then
          FHours := StrToIntDef(val, 16)
        else if (sec = 'schedule') and (Copy(UpperCase(key), 1, 8) = 'ACTIVITY') then
        begin
          { <flags> <HH:MM> <text> }
          flags := '';
          tim := '';
          txt := '';
          n := Length(val);
          sp := Pos(' ', val);
          if sp > 0 then
          begin
            flags := Copy(val, 1, sp - 1);
            val := Trim(Copy(val, sp + 1, MaxInt));
            sp := Pos(' ', val);
            if sp > 0 then
            begin
              tim := Copy(val, 1, sp - 1);
              txt := Trim(Copy(val, sp + 1, MaxInt));
            end
            else
              tim := val;
          end
          else
            txt := val;
          if not TryHHMM(tim, m) then
          begin
            { 没时间就当成纯文本 }
            if txt = '' then
              txt := val;
            m := 0;
          end;
          act.Flags := flags;
          act.StartMin := m;
          act.Text := txt;
          SetLength(FActivities, Length(FActivities) + 1);
          FActivities[High(FActivities)] := act;
        end
        else
          FExtra.Add(line);
      end;
    finally
      sl.Free;
    end;
  end;
  FSelected := 0;
  SetModified(False);
  RefreshGrid;
  LogLine(Format('plan: loaded %s activities=%d hours=%d',
    [APath, Length(FActivities), FHours]));
end;

procedure TPlanDlg.NewSchedule(const AName: string);
begin
  FScheduleName := AName;
  FHours := 16;
  FActivities := nil;
  FExtra.Clear;
  FSelected := 0;
  SetModified(True);
  RefreshGrid;
  FillScheduleNames;
  ComboBox1.Text := AName;
end;

procedure TPlanDlg.SaveCurrent(ASilent: Boolean);
var
  sl: TStringList;
  i: Integer;
  p: string;
begin
  p := SchedulePath(FScheduleName);
  ForceDirectories(ExtractFileDir(p));
  sl := TStringList.Create;
  try
    sl.Add('[Length]');
    sl.Add('Hours=' + IntToStr(FHours));
    sl.Add('[Schedule]');
    for i := 0 to High(FActivities) do
      sl.Add(Format('Activity%d=%s %s %s',
        [i + 1, FActivities[i].Flags, MinutesToHHMM(FActivities[i].StartMin),
         FActivities[i].Text]));
    for i := 0 to FExtra.Count - 1 do
      sl.Add(FExtra[i]);
    try
      sl.SaveToFile(p);
    except
      on E: Exception do
      begin
        if not ASilent then
          MessageDlg('Save schedule', 'Cannot write ' + p + LineEnding + E.Message,
            mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    sl.Free;
  end;
  SetModified(False);
  PersistLastSchedule;
  if not ASilent then
  begin
    RefreshScheduleNames;
    MessageDlg('Plan', Format('Saved %s (%d activities).', [FScheduleName,
      Length(FActivities)]), mtInformation, [mbOK], 0);
  end;
  LogLine('plan: saved ' + p);
end;

procedure TPlanDlg.AddActivity(const AText: string; AStartMin, AAfter: Integer);
var
  i: Integer;
  act: TPlanActivity;
begin
  act.Flags := '0';
  act.StartMin := AStartMin;
  act.Text := AText;
  if AAfter < 0 then
    AAfter := Length(FActivities) - 1;
  SetLength(FActivities, Length(FActivities) + 1);
  for i := High(FActivities) downto AAfter + 2 do
    FActivities[i] := FActivities[i - 1];
  FActivities[AAfter + 1] := act;
  FSelected := AAfter + 1;
  SetModified(True);
  RefreshGrid;
  SelectRow(IndexToGridRow(AAfter + 1));
end;

procedure TPlanDlg.DeleteActivity(AIndex: Integer);
var
  i: Integer;
begin
  if (AIndex < 0) or (AIndex >= Length(FActivities)) then
    Exit;
  for i := AIndex to High(FActivities) - 1 do
    FActivities[i] := FActivities[i + 1];
  SetLength(FActivities, Length(FActivities) - 1);
  if FSelected > High(FActivities) then
    FSelected := Max(0, High(FActivities));
  SetModified(True);
  RefreshGrid;
end;

procedure TPlanDlg.MoveActivity(AFrom, ATo: Integer);
var
  i: Integer;
  act: TPlanActivity;
begin
  if (AFrom < 0) or (AFrom > High(FActivities)) then
    Exit;
  if (ATo < 0) or (ATo > High(FActivities)) then
    Exit;
  if AFrom = ATo then
    Exit;
  act := FActivities[AFrom];
  if AFrom < ATo then
  begin
    for i := AFrom to ATo - 1 do
      FActivities[i] := FActivities[i + 1];
  end
  else
  begin
    for i := AFrom downto ATo + 1 do
      FActivities[i] := FActivities[i - 1];
  end;
  FActivities[ATo] := act;
  FSelected := ATo;
  SetModified(True);
  RefreshGrid;
  SelectRow(IndexToGridRow(ATo));
end;

procedure TPlanDlg.EditActivity(AIndex: Integer);
var
  s: string;
  t: string;
  m: Integer;
  act: TPlanActivity;
begin
  if (AIndex < 0) or (AIndex >= Length(FActivities)) then
  begin
    MessageDlg('Plan', 'Select an activity first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  act := FActivities[AIndex];
  s := act.Text;
  if not InputQuery('Editing Plan Activity', 'Activity description', s) then
    Exit;
  t := MinutesToHHMM(act.StartMin);
  if not InputQuery('Editing Plan Activity',
    'Start time (HH:MM)', t) then
    Exit;
  if not TryHHMM(t, m) then
  begin
    MessageDlg('Plan', 'Invalid start time: ' + t, mtError, [mbOK], 0);
    Exit;
  end;
  act.Text := Trim(s);
  act.StartMin := m;
  FActivities[AIndex] := act;
  SetModified(True);
  RefreshGrid;
  SelectRow(IndexToGridRow(AIndex));
end;

procedure TPlanDlg.BeginActivity(AShift: Boolean);
var
  idx, nowM, delta, i: Integer;
begin
  idx := CurrentIndex;
  if idx < 0 then
  begin
    MessageDlg('Plan', 'Select the activity you want to begin.', mtInformation,
      [mbOK], 0);
    Exit;
  end;
  nowM := NowMinutes;
  delta := nowM - FActivities[idx].StartMin;
  FActivities[idx].StartMin := nowM;
  if AShift then
    for i := idx + 1 to High(FActivities) do
      FActivities[i].StartMin := (FActivities[i].StartMin + delta + 24 * 60) mod (24 * 60);
  SetModified(True);
  RefreshGrid;
  SelectRow(IndexToGridRow(idx));
  LogLine(Format('plan: begin "%s" at %s shift=%s', [FActivities[idx].Text,
    MinutesToHHMM(nowM), BoolToStr(AShift, True)]));
  MessageDlg('Plan', Format('Begun: %s' + LineEnding + 'Start time set to %s.',
    [FActivities[idx].Text, MinutesToHHMM(nowM)]), mtInformation, [mbOK], 0);
end;

procedure TPlanDlg.SplitActivity(AIndex: Integer);
var
  act: TPlanActivity;
  nextStart, half: Integer;
begin
  if (AIndex < 0) or (AIndex > High(FActivities)) then
    Exit;
  act := FActivities[AIndex];
  if AIndex < High(FActivities) then
    nextStart := FActivities[AIndex + 1].StartMin
  else
    nextStart := act.StartMin + 60;
  if nextStart <= act.StartMin then
    nextStart := nextStart + 24 * 60;
  half := act.StartMin + (nextStart - act.StartMin) div 2;
  AddActivity(act.Text + ' (2)', half, AIndex);
  SetModified(True);
  RefreshGrid;
end;

procedure TPlanDlg.MergeActivity(AIndex: Integer);
var
  i: Integer;
begin
  if (AIndex < 0) or (AIndex >= High(FActivities)) then
  begin
    MessageDlg('Plan', 'There is no next activity to merge with.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Plan', 'Merge "' + FActivities[AIndex].Text + '" with "' +
    FActivities[AIndex + 1].Text + '"?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  FActivities[AIndex].Text := FActivities[AIndex].Text + ' / ' +
    FActivities[AIndex + 1].Text;
  for i := AIndex + 1 to High(FActivities) - 1 do
    FActivities[i] := FActivities[i + 1];
  SetLength(FActivities, Length(FActivities) - 1);
  SetModified(True);
  RefreshGrid;
end;

procedure TPlanDlg.TerminateFrom(AIndex: Integer);
begin
  if (AIndex < 0) or (AIndex > High(FActivities)) then
    Exit;
  if MessageDlg('Plan', Format('Terminate the schedule after activity #%d? This deletes %d later activities.',
    [AIndex + 1, Length(FActivities) - AIndex - 1]), mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then
    Exit;
  SetLength(FActivities, AIndex + 1);
  if FSelected > High(FActivities) then
    FSelected := High(FActivities);
  SetModified(True);
  RefreshGrid;
end;

{ 没有活动长度字段可依据：按 60 分钟步长顺排后续开始时间（不写长度）。 }
procedure TPlanDlg.ReflowFrom(AIndex, AStepMin: Integer);
var
  i, base: Integer;
begin
  if (AIndex < 0) or (AIndex > High(FActivities)) then
    Exit;
  base := FActivities[AIndex].StartMin;
  for i := AIndex + 1 to High(FActivities) do
    FActivities[i].StartMin := (base + (i - AIndex) * AStepMin) mod (24 * 60);
  SetModified(True);
  RefreshGrid;
end;

procedure TPlanDlg.ShowTotals;
var
  sl: TStringList;
  i: Integer;
  total, lastStart: Integer;
begin
  sl := TStringList.Create;
  try
    sl.Add(Format('Schedule: %s   hours: %d', [FScheduleName, FHours]));
    sl.Add(Format('Activities: %d', [Length(FActivities)]));
    if Length(FActivities) > 0 then
    begin
      total := 0;
      lastStart := FActivities[High(FActivities)].StartMin;
      if lastStart < FActivities[0].StartMin then
        lastStart := lastStart + 24 * 60;
      total := lastStart - FActivities[0].StartMin;
      sl.Add('Span: ' + MinutesToHHMM(total) + ' (' + IntToStr(total) + ' min)');
      sl.Add('');
      for i := 0 to High(FActivities) do
        sl.Add(Format('%s  %s', [MinutesToHHMM(FActivities[i].StartMin),
          FActivities[i].Text]));
    end;
    MessageDlg('Plan totals', sl.Text, mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

procedure TPlanDlg.ShowDelays;
var
  sl: TStringList;
  i, nowM, d: Integer;
begin
  nowM := NowMinutes;
  sl := TStringList.Create;
  try
    sl.Add('Activities whose planned start is already in the past:');
    for i := 0 to High(FActivities) do
      if FActivities[i].StartMin < nowM then
      begin
        d := nowM - FActivities[i].StartMin;
        sl.Add(Format('%s  %s  (late by %d min)',
          [MinutesToHHMM(FActivities[i].StartMin), FActivities[i].Text, d]));
      end;
    if sl.Count = 1 then
      sl.Add('(none)');
    MessageDlg('Plan delays', sl.Text, mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

procedure TPlanDlg.ExportHTML;
var
  sl: TStringList;
  i: Integer;
  fn: string;
begin
  SaveDialog1.Filter := 'HTML|*.htm;*.html';
  SaveDialog1.DefaultExt := 'htm';
  if not SaveDialog1.Execute then
    Exit;
  fn := SaveDialog1.FileName;
  sl := TStringList.Create;
  try
    sl.Add('<html><head><meta charset="utf-8"><title>' + FScheduleName + '</title></head><body>');
    sl.Add('<h2>Schedule plan: ' + FScheduleName + ' (' + IntToStr(FHours) + ' hours)</h2>');
    sl.Add('<table border="1" cellspacing="0" cellpadding="4">');
    sl.Add('<tr><th>Start</th><th>Activity</th><th>Minutes</th></tr>');
    for i := 0 to High(FActivities) do
      sl.Add(Format('<tr><td>%s</td><td>%s</td><td>%s</td></tr>',
        [MinutesToHHMM(FActivities[i].StartMin), FActivities[i].Text,
         StringGrid1.Cells[PLAN_COL_TOTAL, IndexToGridRow(i)]]));
    sl.Add('</table></body></html>');
    sl.SaveToFile(fn);
  finally
    sl.Free;
  end;
  MessageDlg('Plan', 'Exported to ' + fn, mtInformation, [mbOK], 0);
end;

procedure TPlanDlg.NotWired(const AWhat, AWhy: string);
begin
  MessageDlg(AWhat, AWhat + LineEnding + LineEnding + AWhy + LineEnding +
    LineEnding + 'No data-format evidence was recovered for this command, so the' +
    LineEnding + 'reconstruction leaves it as a UI stub instead of inventing' +
    LineEnding + 'a file format.', mtInformation, [mbOK], 0);
  LogLine('plan: not wired - ' + AWhat);
end;

procedure TPlanDlg.FormCreate(Sender: TObject);
begin
  FExtra := TStringList.Create;
  FActivities := nil;
  FHours := 16;
  FSelected := 0;
  FLoading := False;
  StringGrid1.ColCount := 6;
  StringGrid1.FixedCols := 2;
  StringGrid1.FixedRows := 1;
  StringGrid1.RowCount := 12;
  StringGrid1.ColWidths[PLAN_COL_F] := 22;
  StringGrid1.ColWidths[PLAN_COL_R] := 22;
  StringGrid1.ColWidths[PLAN_COL_START] := 90;
  StringGrid1.ColWidths[PLAN_COL_ACT] := 520;
  StringGrid1.ColWidths[4] := 70;
  StringGrid1.ColWidths[PLAN_COL_TOTAL] := 70;
  StringGrid1.Options := StringGrid1.Options + [goColSizing, goRowMoving, goEditing];
  StringGrid1.Cells[PLAN_COL_F, 0] := 'F';
  StringGrid1.Cells[PLAN_COL_R, 0] := 'R';
  StringGrid1.Cells[PLAN_COL_START, 0] := 'Start';
  StringGrid1.Cells[PLAN_COL_ACT, 0] := 'Activity';
  StringGrid1.Cells[PLAN_COL_TOTAL, 0] := 'Total';
  Timer1.Interval := 20000;
  LogLine('plan: form created, plans dir = ' + PlanDir);
end;

procedure TPlanDlg.FormShow(Sender: TObject);
begin
  Inc(SuppressActions);
  try
    LoadCurrent;
  finally
    Dec(SuppressActions);
  end;
  Timer1.Enabled := True;
end;

procedure TPlanDlg.FormActivate(Sender: TObject);
begin
  Timer1.Enabled := True;
end;

procedure TPlanDlg.FormDeactivate(Sender: TObject);
begin
  Timer1.Enabled := False;
end;

procedure TPlanDlg.FormResize(Sender: TObject);
begin
  if StringGrid1 <> nil then
    StringGrid1.Invalidate;
end;

procedure TPlanDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
  if FModified then
  begin
    case MessageDlg('Plan', 'The schedule has unsaved changes. Save before closing?',
      mtConfirmation, [mbYes, mbNo, mbCancel], 0) of
      mrYes: SaveCurrent(True);
      mrCancel: ACanClose := False;
    end;
  end;
end;

procedure TPlanDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  PersistLastSchedule;
  Timer1.Enabled := False;
end;

procedure TPlanDlg.ComboBox1Change(Sender: TObject);
begin
  if FLoading or (SuppressActions > 0) then
    Exit;
  if ComboBox1.Text = '' then
    Exit;
  if SameText(ComboBox1.Text, FScheduleName) then
    Exit;
  LoadFromFile(SchedulePath(ComboBox1.Text), ComboBox1.Text);
end;

procedure TPlanDlg.ComboBox1Click(Sender: TObject);
begin
  RefreshScheduleNames;
end;

procedure TPlanDlg.ComboBox1DropDown(Sender: TObject);
begin
  RefreshScheduleNames;
end;

procedure TPlanDlg.ComboBox1KeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    AKey := #0;
    if ComboBox1.Text <> '' then
      LoadFromFile(SchedulePath(ComboBox1.Text), ComboBox1.Text);
  end
  else if AKey = #27 then
  begin
    AKey := #0;
    ComboBox1.Text := FScheduleName;
  end;
end;

procedure TPlanDlg.LenEditChange(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
end;

procedure TPlanDlg.LenEditExit(Sender: TObject);
var
  v: Integer;
begin
  v := StrToIntDef(Trim(LenEdit.Text), -1);
  if (v < 1) or (v > 24) then
  begin
    LenEdit.Text := IntToStr(FHours);
    Exit;
  end;
  if v <> FHours then
  begin
    FHours := v;
    SetModified(True);
  end;
end;

procedure TPlanDlg.LenEditKeyPress(Sender: TObject; var AKey: Char);
begin
  if not (AKey in ['0'..'9', #8, #13, #27]) then
    AKey := #0;
  if AKey = #13 then
  begin
    AKey := #0;
    LenEditExit(nil);
  end;
end;

procedure TPlanDlg.SaveBtnClick(Sender: TObject);
begin
  LenEditExit(nil);
  SaveCurrent(False);
end;

procedure TPlanDlg.MenuBtnClick(Sender: TObject);
var
  p: TPoint;
begin
  p := MenuBtn.ClientToScreen(Point(0, MenuBtn.Height));
  PopupMenu1.Popup(p.X, p.Y);
end;

procedure TPlanDlg.SetTimeBtnClick(Sender: TObject);
begin
  BeginActivity(False);
end;


procedure TPlanDlg.MIBegin2Click(Sender: TObject);
begin
  BeginActivity(False);
end;

procedure TPlanDlg.MIBeginAndShiftClick(Sender: TObject);
begin
  BeginActivity(True);
end;

procedure TPlanDlg.MIInsertClick(Sender: TObject);
var
  idx, startM: Integer;
  s: string;
begin
  idx := CurrentIndex;
  if idx < 0 then
  begin
    if Length(FActivities) > 0 then
      startM := FActivities[High(FActivities)].StartMin
    else
      startM := NowMinutes;
  end
  else
    startM := FActivities[idx].StartMin;
  s := '';
  if not InputQuery('Plan', 'New activity description', s) then
    Exit;
  AddActivity(Trim(s), startM, idx);
  SetModified(True);
end;

procedure TPlanDlg.MIDeleteClick(Sender: TObject);
var
  idx: Integer;
begin
  idx := CurrentIndex;
  if idx < 0 then
    Exit;
  if MessageDlg('Plan', 'Delete activity "' + FActivities[idx].Text + '"?',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  DeleteActivity(idx);
end;

procedure TPlanDlg.MIEditClick(Sender: TObject);
begin
  EditActivity(CurrentIndex);
end;

procedure TPlanDlg.EditBtnClick(Sender: TObject);
begin
  EditActivity(CurrentIndex);
end;

procedure TPlanDlg.MIEditParametersClick(Sender: TObject);
begin
  if not OpenRebuiltForm('TPlanParamDlg') then
    MessageDlg('Activity parameters', 'Activity options dialog is not registered.',
      mtError, [mbOK], 0);
end;

procedure TPlanDlg.MISplitClick(Sender: TObject);
begin
  SplitActivity(CurrentIndex);
end;

procedure TPlanDlg.SplitBtnClick(Sender: TObject);
begin
  SplitActivity(CurrentIndex);
end;

procedure TPlanDlg.MIMergeClick(Sender: TObject);
begin
  MergeActivity(CurrentIndex);
end;

procedure TPlanDlg.MITerminateClick(Sender: TObject);
begin
  TerminateFrom(CurrentIndex);
end;

procedure TPlanDlg.MIFixStartTimeClick(Sender: TObject);
begin
  NotWired('Fix start time',
    'The 0/1 flag of an activity line was not decoded far enough to represent a fixed start time.');
end;


procedure TPlanDlg.AdjustBtnClick(Sender: TObject);
begin
  MIAdjustFromSelectedClick(Sender);
end;

procedure TPlanDlg.MIAdjustFromNowClick(Sender: TObject);
begin
  ReflowFrom(CurrentIndex, 60);
end;

procedure TPlanDlg.MIAdjustFromSelectedClick(Sender: TObject);
begin
  ReflowFrom(CurrentIndex, 60);
end;

procedure TPlanDlg.MIResetClick(Sender: TObject);
begin
  if Length(FActivities) = 0 then
    Exit;
  FActivities[0].StartMin := 0;
  ReflowFrom(0, 60);
end;

procedure TPlanDlg.MIExportClick(Sender: TObject);
begin
  ExportHTML;
end;

procedure TPlanDlg.ExportBtnClick(Sender: TObject);
begin
  ExportHTML;
end;

procedure TPlanDlg.TotalsClick(Sender: TObject);
begin
  ShowTotals;
end;

procedure TPlanDlg.MIDelaysClick(Sender: TObject);
begin
  ShowDelays;
end;


procedure TPlanDlg.MISaveAsClick(Sender: TObject);
var
  s: string;
begin
  s := FScheduleName;
  if not InputQuery('Save schedule as', 'Schedule name (without .txt)', s) then
    Exit;
  s := Trim(s);
  if s = '' then
    Exit;
  FScheduleName := s;
  SaveCurrent(False);
  FillScheduleNames;
  ComboBox1.Text := s;
end;

procedure TPlanDlg.MINewClick(Sender: TObject);
var
  s: string;
begin
  s := 'New schedule';
  if not InputQuery('New schedule', 'Schedule name (without .txt)', s) then
    Exit;
  s := Trim(s);
  if s = '' then
    Exit;
  NewSchedule(s);
end;

procedure TPlanDlg.MIOpenClick(Sender: TObject);
begin
  OpenDialog1.Filter := 'SuperMemo Schedule|*.txt|All files|*.*';
  if not OpenDialog1.Execute then
    Exit;
  LoadFromFile(OpenDialog1.FileName,
    ChangeFileExt(ExtractFileName(OpenDialog1.FileName), ''));
  FillScheduleNames;
  ComboBox1.Text := FScheduleName;
  SetModified(False);
end;

procedure TPlanDlg.MIArchiveClick(Sender: TObject);
begin
  NotWired('Archive schedule',
    'Archiving needs the diary/statistics file layout (plans\*.txt importers), which was not reconstructed.');
end;

procedure TPlanDlg.MIArchiveSchedulesClick(Sender: TObject);
begin
  NotWired('Archive schedules', 'Same missing evidence as Archive schedule.');
end;

procedure TPlanDlg.MIImportDiaryClick(Sender: TObject);
begin
  NotWired('Import diary', 'The diary collection layout was not recovered.');
end;

procedure TPlanDlg.MIImportStatisticsClick(Sender: TObject);
begin
  NotWired('Import statistics', 'The statistics import layout was not recovered.');
end;

procedure TPlanDlg.MIPasteFromDiaryClick(Sender: TObject);
begin
  NotWired('Paste from diary', 'HTML diary text -> schedule conversion rules were not recovered.');
end;

procedure TPlanDlg.MIProcessSchedulesClick(Sender: TObject);
begin
  NotWired('Process schedules', 'Batch diary import + statistics needs the same missing format.');
end;

procedure TPlanDlg.MIChooseMP3Click(Sender: TObject);
begin
  NotWired('Choose music', 'Alarm sound settings are stored in the alarm subsystem, not in the plan file.');
end;

procedure TPlanDlg.MISetAlarmClick(Sender: TObject);
begin
  NotWired('Set alarm', 'The alarm timer state is not part of the schedule text file.');
end;

procedure TPlanDlg.MIStopAlarmClick(Sender: TObject);
begin
  NotWired('Stop alarm', 'The alarm timer state is not part of the schedule text file.');
end;

procedure TPlanDlg.MIREmindClick(Sender: TObject);
begin
  NotWired('Remind', 'The alarm timer state is not part of the schedule text file.');
end;

procedure TPlanDlg.Alarm1Click(Sender: TObject);
begin
  NotWired('Alarm', 'Alarm settings live outside the schedule text file and were not reconstructed.');
end;

procedure TPlanDlg.MISelectPlanClick(Sender: TObject);
begin
  RefreshScheduleNames;
  ComboBox1.DroppedDown := True;
end;

procedure TPlanDlg.InvSleepChart1Click(Sender: TObject);
begin
  NotWired('Inv: SleepChart', 'Sleep chart data is not part of the plan file.');
end;


procedure TPlanDlg.Close1Click(Sender: TObject);
begin
  Close;
end;

procedure TPlanDlg.StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer;
  var ACanSelect: Boolean);
begin
  FSelected := AARow;
  ACanSelect := True;
end;

procedure TPlanDlg.StringGrid1DblClick(Sender: TObject);
begin
  FSelected := StringGrid1.Row;
  EditActivity(CurrentIndex);
end;

procedure TPlanDlg.StringGrid1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  idx: Integer;
begin
  idx := CurrentIndex;
  if AKey = VK_INSERT then
  begin
    AKey := 0;
    MIInsertClick(nil);
  end
  else if AKey = VK_DELETE then
  begin
    AKey := 0;
    MIDeleteClick(nil);
  end
  else if AKey = VK_RETURN then
  begin
    AKey := 0;
    EditActivity(idx);
  end
  else if AKey = VK_F2 then
  begin
    AKey := 0;
    EditActivity(idx);
  end
  else if (AKey = VK_UP) and (ssCtrl in AShift) then
  begin
    AKey := 0;
    if idx > 0 then
      MoveActivity(idx, idx - 1);
  end
  else if (AKey = VK_DOWN) and (ssCtrl in AShift) then
  begin
    AKey := 0;
    if (idx >= 0) and (idx < High(FActivities)) then
      MoveActivity(idx, idx + 1);
  end;
end;

procedure TPlanDlg.StringGrid1KeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
    AKey := #0;
end;

procedure TPlanDlg.StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  c, r: Integer;
begin
  StringGrid1.MouseToCell(X, AY, c, r);
  if r >= StringGrid1.FixedRows then
    FSelected := r;
end;

procedure TPlanDlg.StringGrid1MouseUp(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  c, r: Integer;
begin
  StringGrid1.MouseToCell(X, AY, c, r);
  if r >= StringGrid1.FixedRows then
    FSelected := r;
end;

procedure TPlanDlg.StringGrid1RowMoved(Sender: TObject; FromIndex, AToIndex: Integer);
var
  a, b: Integer;
begin
  a := GridRowToIndex(FromIndex);
  b := GridRowToIndex(AToIndex);
  if (a >= 0) and (b >= 0) then
    MoveActivity(a, b);
end;

procedure TPlanDlg.StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer;
  ARect: TRect; AState: TGridDrawState);
var
  idx, nowM: Integer;
begin
  if (AARow = StringGrid1.FixedRows - 1) then
    Exit;
  idx := GridRowToIndex(AARow);
  if idx < 0 then
    Exit;
  nowM := NowMinutes;
  if (FActivities[idx].StartMin <= nowM) and
     ((idx = High(FActivities)) or (FActivities[idx + 1].StartMin > nowM)) then
  begin
    StringGrid1.Canvas.Brush.Color := $00E0FFE0;
    StringGrid1.Canvas.FillRect(ARect);
    StringGrid1.DefaultDrawCell(ACol, AARow, ARect, AState);
  end;
end;

procedure TPlanDlg.Timer1Timer(Sender: TObject);
begin
  StringGrid1.Invalidate;
  if not FModified then
    Caption := 'Schedule plan - ' + FScheduleName + ' (' + MinutesToHHMM(NowMinutes) + ')';
end;

initialization
  if GetClass('TPlanDlg') = nil then
    RegisterClass(TPlanDlg);

end.
