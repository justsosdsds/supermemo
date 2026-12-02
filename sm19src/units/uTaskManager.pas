unit uTaskManager;

{ SuperMemo 19 Tasklist manager (uTaskManager) —— 接到真实任务数据。

  数据格式（实测自原版 sm19.exe，探针见 work\t6）：

    <collection>\tasks\<tasklist>.dat   每条任务 57 字节：
      +0   int32   元素槽位号（Task #N 的 N 就是它）
      +4   int32   描述文本 ID（registry\Text.mem 的 1 基行号；0 = 无）
      +8   double  Introduced（Delphi TDateTime）
      +16  double  Value
      +24  double  Deadline（TDateTime，0 = 无）
      +32  double  Time（小时，实测 0.1）
      +40  double  未解（照抄）
      +48  double  未解（照抄）
      +56  byte    flags（Deadline function 之类，未解）

    <collection>\tasks\<tasklist>.ptr    按优先级排的“任务位置”数组
    <collection>\registry\Tasklist.dat   任务列表注册表（列表名在 Tasklist.rtx）
    <collection>\registry\Text.*         描述文本池（格式见 units\smtextreg.pas）

  任务描述在 Text 池里（同一套 registry 机制），所以这里用 smtextreg 读；
  界面列：No / Priority / Value / Time / Description / Deadline。

  写操作：
    - 添加任务 = 建 Task 元素（ElementInfo + contents + Text 池，逻辑照搬
      uContents.AddChildElement 的已验证流程）+ 追加任务记录 + 更新 .ptr；
    - 删除任务 = 从 .dat 里摘掉记录并压缩（元素本身保留，见 DeleteTask 注释）；
    - 编辑参数 = 改 Value/Time/描述（描述改动会往 Text 池追加一条新文本）。

  没有格式证据的功能（转移任务/列表、记忆化、浏览器内打开、Inv: 分析等）
  一律弹“尚未接线”说明，不伪造数据。
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, IniFiles, LConvEncoding, compat, smactions, smsettings, smcollection, smwrite, smtextreg, smnumcodec;

type
  TTaskRecord = packed record
    ElementNo: Integer;
    DescTextId: Integer;
    Introduced: Double;
    Value: Double;
    Deadline: Double;
    TimeHours: Double;
    X1: Double;
    X2: Double;
    Flags: Byte;
  end;
  TTaskRecordArray = array of TTaskRecord;

  TWriteFile = record
    Path: string;
    Data: TBytes;
  end;
  TWriteFiles = array of TWriteFile;

  TTaskManager = class(TForm)
    StringGrid1: TStringGrid;
    ToolBar1: TToolBar;
    ToolButton8: TToolButton;
    TaskCombo: TComboBox;
    ToolButton3: TToolButton;
    ToolButton1: TToolButton;
    MenuBtn: TToolButton;
    ToolButton13: TToolButton;
    ToolButton4: TToolButton;
    GoToButton: TToolButton;
    ToolButton12: TToolButton;
    AddButton: TToolButton;
    Delete: TToolButton;
    ToolButton16: TToolButton;
    Find: TToolButton;
    ToolButton6: TToolButton;
    ToolButton5: TToolButton;
    SortButton: TToolButton;
    ExportButton: TToolButton;
    SaveDialog1: TSaveDialog;
    OpenDialog1: TOpenDialog;
    PopupMenu1: TPopupMenu;
    MIView: TMenuItem;
    MIGoTo: TMenuItem;
    N2: TMenuItem;
    MIDismiss: TMenuItem;
    MIMemorizedTask: TMenuItem;
    MIEditParameters: TMenuItem;
    N3: TMenuItem;
    MIAddTask: TMenuItem;
    MITransferTask: TMenuItem;
    MISort: TMenuItem;
    MIFind: TMenuItem;
    MIFindNext: TMenuItem;
    Findall1: TMenuItem;
    N8: TMenuItem;
    MISelectTasklist: TMenuItem;
    MIGotoMenu: TMenuItem;
    MIRandomJump: TMenuItem;
    MIRandomPreferred: TMenuItem;
    MISelectedRow: TMenuItem;
    Tools1: TMenuItem;
    MIOpenInBrowser: TMenuItem;
    N5: TMenuItem;
    MIExportAsHTML: TMenuItem;
    MIExportAsText: TMenuItem;
    MIImportText: TMenuItem;
    N6: TMenuItem;
    MITransferTasklist: TMenuItem;
    N4: TMenuItem;
    MIVerify: TMenuItem;
    N1: TMenuItem;
    MIClose: TMenuItem;
    N7: TMenuItem;
    InvEditparamters1: TMenuItem;
    InvTransferTaskOption: TMenuItem;
    InvAnalysis1: TMenuItem;
    procedure AddButtonClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure ExportButtonClick(Sender: TObject);
    procedure FindClick(Sender: TObject);
    procedure Findall1Click(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GoToButtonClick(Sender: TObject);
    procedure InvAnalysis1Click(Sender: TObject);
    procedure InvEditparamters1Click(Sender: TObject);
    procedure MIAddTaskClick(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MIDismissClick(Sender: TObject);
    procedure MIEditParametersClick(Sender: TObject);
    procedure MIExportAsHTMLClick(Sender: TObject);
    procedure MIExportAsTextClick(Sender: TObject);
    procedure MIFindClick(Sender: TObject);
    procedure MIFindNextClick(Sender: TObject);
    procedure MIGoToClick(Sender: TObject);
    procedure MIImportTextClick(Sender: TObject);
    procedure MIMemorizedTaskClick(Sender: TObject);
    procedure MIOpenInBrowserClick(Sender: TObject);
    procedure MIRandomJumpClick(Sender: TObject);
    procedure MIRandomPreferredClick(Sender: TObject);
    procedure MISelectedRowClick(Sender: TObject);
    procedure MISortClick(Sender: TObject);
    procedure MITransferTaskClick(Sender: TObject);
    procedure MITransferTasklistClick(Sender: TObject);
    procedure MIVerifyClick(Sender: TObject);
    procedure MIViewClick(Sender: TObject);
    procedure SetDefaultClick(Sender: TObject);
    procedure SortButtonClick(Sender: TObject);
    procedure StringGrid1ColumnMoved(Sender: TObject);
    procedure StringGrid1DblClick(Sender: TObject);
    procedure StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
    procedure TaskComboChange(Sender: TObject);
    procedure TaskComboClick(Sender: TObject);
    procedure TaskComboDropDown(Sender: TObject);
    procedure TaskComboExit(Sender: TObject);
    procedure TaskComboKeyPress(Sender: TObject; var AKey: Char);
    procedure ToolButton4Click(Sender: TObject);
  private
    FTasklist: string;
    FTasks: TTaskRecordArray;
    FTextMem: TBytes;
    FTextRtx: TBytes;
    FSelected: Integer;
    FLoading: Boolean;
    FSortCol: Integer;
    FSortAsc: Boolean;
    FLastFind: string;
    FFilename: string;
    procedure RefreshTasklists;
    procedure LoadTasklist(const AName: string);
    function LoadTasks(const AName: string; out ATasks: TTaskRecordArray): Boolean;
    function SaveTasks(const AName: string; const ATasks: TTaskRecordArray;
      out AMsg: string): Boolean;
    procedure LoadTextCache;
    function DescText(AId: Integer): string;
    procedure RefreshGrid;
    procedure SelectIndex(AIndex: Integer);
    function CurrentIndex: Integer;
    function TaskFile(const AName: string): string;
    function TaskPtrFile(const AName: string): string;
    function AddTaskRecord(const ADesc: string; AValue, ATime: Double;
      out AMsg: string): Boolean;
    procedure DeleteTask(AIndex: Integer);
    procedure EditTask(AIndex: Integer);
    procedure ExportAsText;
    procedure ExportAsHTML;
    procedure FindNextTask;
    procedure FindAllTasks;
    procedure ViewTask(AIndex: Integer);
    procedure GoToTask(AIndex: Integer);
    procedure VerifyTasks;
    procedure ImportTextFile;
    procedure NotWired(const AWhat, AWhy: string);
    procedure SelectRandom(APreferred: Boolean);
    procedure SortByColumn(ACol: Integer; AAsc: Boolean);
    procedure PersistDefault;
    function CollRoot: string;
  public
  end;

var
  TaskManager: TTaskManager;

implementation

{$R *.lfm}

const
  TASK_REC_SIZE = 57;
  TASK_COL_NO = 0;
  TASK_COL_PRIORITY = 1;
  TASK_COL_VALUE = 2;
  TASK_COL_TIME = 3;
  TASK_COL_DESC = 4;
  TASK_COL_DEADLINE = 5;

function ReadAllBytes(const APath: string; out AOk: Boolean): TBytes;
var
  fs: TFileStream;
begin
  Result := nil;
  AOk := False;
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Result, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(Result[0], fs.Size);
      AOk := True;
    finally
      fs.Free;
    end;
  except
    AOk := False;
  end;
end;

function WriteAllBytes(const APath: string; const AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  try
    fs := TFileStream.Create(APath, fmCreate);
    try
      if Length(AData) > 0 then
        fs.WriteBuffer(AData[0], Length(AData));
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function CopyFileBytes(const AFrom, ATo: string): Boolean;
var
  src, dst: TFileStream;
begin
  Result := False;
  try
    src := TFileStream.Create(AFrom, fmOpenRead or fmShareDenyNone);
    try
      dst := TFileStream.Create(ATo, fmCreate);
      try
        dst.CopyFrom(src, 0);
        Result := True;
      finally
        dst.Free;
      end;
    finally
      src.Free;
    end;
  except
    Result := False;
  end;
end;

function CommitWrites(const AFiles: TWriteFiles; out AErr: string): Boolean;
var
  i: Integer;
  tmp, bak: string;
  made: array of string;
  n: Integer;
begin
  Result := False;
  AErr := '';
  SetLength(made, 0);
  n := 0;
  try
    for i := 0 to High(AFiles) do
    begin
      tmp := AFiles[i].Path + '.t6tmp';
      if not WriteAllBytes(tmp, AFiles[i].Data) then
      begin
        AErr := 'cannot write ' + tmp;
        Exit;
      end;
    end;
    for i := 0 to High(AFiles) do
    begin
      bak := AFiles[i].Path + '.t6bak';
      if FileExists(AFiles[i].Path) then
      begin
        if not CopyFileBytes(AFiles[i].Path, bak) then
        begin
          AErr := 'cannot back up ' + AFiles[i].Path;
          Exit;
        end;
        if not DeleteFile(AFiles[i].Path) then
        begin
          AErr := 'cannot remove old ' + AFiles[i].Path;
          Exit;
        end;
      end;
      if not RenameFile(AFiles[i].Path + '.t6tmp', AFiles[i].Path) then
      begin
        AErr := 'cannot replace ' + AFiles[i].Path;
        Exit;
      end;
      SetLength(made, n + 1);
      made[n] := AFiles[i].Path;
      Inc(n);
    end;
    Result := True;
  finally
    if Result then
    begin
      for i := 0 to High(AFiles) do
        if FileExists(AFiles[i].Path + '.t6bak') then
          DeleteFile(AFiles[i].Path + '.t6bak');
    end
    else
    begin
      for i := 0 to High(AFiles) do
        if FileExists(AFiles[i].Path + '.t6tmp') then
          DeleteFile(AFiles[i].Path + '.t6tmp');
      for i := 0 to High(made) do
        if FileExists(made[i] + '.t6bak') then
        begin
          if FileExists(made[i]) then
            DeleteFile(made[i]);
          RenameFile(made[i] + '.t6bak', made[i]);
        end;
    end;
  end;
end;

function PoolBytes(const S: string): TBytes;
var
  raw: RawByteString;
begin
  raw := UTF8ToCP936(S, False);
  Result := nil;
  SetLength(Result, Length(raw));
  if Length(raw) > 0 then
    Move(raw[1], Result[0], Length(raw));
end;

function PoolToUi(const B: TBytes): string;
var
  raw: RawByteString;
begin
  Result := '';
  if Length(B) = 0 then
    Exit;
  SetLength(raw, Length(B));
  Move(B[0], raw[1], Length(B));
  Result := CP936ToUTF8(raw);
end;

{ 与 sm19.lpr 里同名函数一致：读 --name=value。自动化钩子用。 }
function CmdOpt(const AName, ADefault: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

function PriorityText(const T: TTaskRecord): string;
begin
  if T.Value <= 0 then
    Result := 'max'
  else if T.TimeHours > 0 then
    Result := FormatFloat('0.##', T.Value / T.TimeHours)
  else
    Result := 'max';
end;

function ValueText(const T: TTaskRecord): string;
begin
  if T.Value = 0 then
    Result := 'N/A'
  else
    Result := FormatFloat('0.##', T.Value);
end;

function TimeText(const T: TTaskRecord): string;
begin
  Result := FormatFloat('0.##', T.TimeHours);
end;

function DeadlineText(const T: TTaskRecord): string;
begin
  if T.Deadline <= 0 then
    Result := '-'
  else
    Result := FormatDateTime('yyyy-mm-dd', T.Deadline);
end;

function TTaskManager.CollRoot: string;
begin
  Result := ExcludeTrailingPathDelimiter(CollectionRootFor(nil));
  if Result = '' then
    Result := 'F:\SMCollections\ABC';
end;

function TTaskManager.TaskFile(const AName: string): string;
begin
  Result := CollRoot + PathDelim + 'tasks' + PathDelim + AName + '.dat';
end;

function TTaskManager.TaskPtrFile(const AName: string): string;
begin
  Result := CollRoot + PathDelim + 'tasks' + PathDelim + AName + '.ptr';
end;

procedure TTaskManager.NotWired(const AWhat, AWhy: string);
begin
  MessageDlg(AWhat, AWhat + LineEnding + LineEnding + AWhy + LineEnding +
    LineEnding + 'The reconstruction keeps this as a UI stub: no file-format' +
    LineEnding + 'evidence was recovered for it, so nothing is invented.',
    mtInformation, [mbOK], 0);
  LogLine('tasklist: not wired - ' + AWhat);
end;

procedure TTaskManager.PersistDefault;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteString('Tasklist', 'Current', FTasklist);
  finally
    ini.Free;
  end;
end;

procedure TTaskManager.RefreshTasklists;
var
  sr: TSearchRec;
  dir: string;
  saved: string;
begin
  saved := FTasklist;
  Inc(SuppressActions);
  try
    TaskCombo.Items.BeginUpdate;
    try
      TaskCombo.Items.Clear;
      dir := CollRoot + PathDelim + 'tasks';
      if FindFirst(dir + PathDelim + '*.dat', faAnyFile, sr) = 0 then
      begin
        repeat
          if (sr.Attr and faDirectory) = 0 then
            TaskCombo.Items.Add(ChangeFileExt(sr.Name, ''));
        until FindNext(sr) <> 0;
        FindClose(sr);
      end;
    finally
      TaskCombo.Items.EndUpdate;
    end;
    if (saved <> '') and (TaskCombo.Items.IndexOf(saved) >= 0) then
      TaskCombo.Text := saved
    else if TaskCombo.Items.Count > 0 then
      TaskCombo.ItemIndex := 0;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TTaskManager.LoadTextCache;
var
  ok: Boolean;
begin
  FTextMem := ReadAllBytes(CollRoot + PathDelim + 'registry' + PathDelim + 'Text.mem', ok);
  if not ok then
    FTextMem := nil;
  FTextRtx := ReadAllBytes(CollRoot + PathDelim + 'registry' + PathDelim + 'Text.rtx', ok);
  if not ok then
    FTextRtx := nil;
end;

function TTaskManager.DescText(AId: Integer): string;
var
  b: TBytes;
begin
  Result := '';
  if (AId <= 0) or (Length(FTextMem) = 0) or (Length(FTextRtx) = 0) then
    Exit;
  try
    b := smtextreg.MemberTextById(FTextMem, FTextRtx, AId);
    Result := Trim(PoolToUi(b));
  except
    Result := '';
  end;
end;

function TTaskManager.LoadTasks(const AName: string; out ATasks: TTaskRecordArray): Boolean;
var
  b: TBytes;
  ok: Boolean;
  i, n: Integer;
begin
  ATasks := nil;
  b := ReadAllBytes(TaskFile(AName), ok);
  Result := ok;
  if not ok then
    Exit;
  n := Length(b) div TASK_REC_SIZE;
  SetLength(ATasks, n);
  for i := 0 to n - 1 do
    Move(b[i * TASK_REC_SIZE], ATasks[i], TASK_REC_SIZE);
  FFilename := TaskFile(AName);
end;

function TTaskManager.SaveTasks(const AName: string;
  const ATasks: TTaskRecordArray; out AMsg: string): Boolean;
var
  b, pb: TBytes;
  i, j, n: Integer;
  order: array of Integer;
  tmp: Integer;
  prio: array of Double;
begin
  Result := False;
  AMsg := '';
  SetLength(b, Length(ATasks) * TASK_REC_SIZE);
  for i := 0 to High(ATasks) do
    Move(ATasks[i], b[i * TASK_REC_SIZE], TASK_REC_SIZE);
  { .ptr = 按优先级降序排列的“任务位置”数组（原版实测：1 个任务 [1]） }
  n := Length(ATasks);
  SetLength(order, n);
  SetLength(prio, n);
  for i := 0 to n - 1 do
  begin
    order[i] := i + 1;
    if ATasks[i].TimeHours > 0 then
      prio[i] := ATasks[i].Value / ATasks[i].TimeHours
    else
      prio[i] := -1;
  end;
  for i := 0 to n - 2 do
    for j := 0 to n - 2 - i do
      if prio[j] < prio[j + 1] then
      begin
        tmp := order[j]; order[j] := order[j + 1]; order[j + 1] := tmp;
        prio[0] := prio[j]; prio[j] := prio[j + 1]; prio[j + 1] := prio[0];
      end;
  SetLength(pb, n * 4);
  for i := 0 to n - 1 do
    Move(order[i], pb[i * 4], 4);
  try
    if not WriteAllBytes(TaskFile(AName), b) then
    begin
      AMsg := 'cannot write ' + TaskFile(AName);
      Exit;
    end;
    if not WriteAllBytes(TaskPtrFile(AName), pb) then
    begin
      AMsg := 'cannot write ' + TaskPtrFile(AName);
      Exit;
    end;
  except
    on E: Exception do
    begin
      AMsg := E.Message;
      Exit;
    end;
  end;
  Result := True;
end;

procedure TTaskManager.RefreshGrid;
var
  i: Integer;
  row: Integer;
begin
  LoadTextCache;
  Inc(SuppressActions);
  StringGrid1.BeginUpdate;
  try
    StringGrid1.RowCount := Max(Length(FTasks) + 2, 12);
    for i := 0 to StringGrid1.RowCount - 1 do
    begin
      StringGrid1.Cells[TASK_COL_NO, i] := '';
      StringGrid1.Cells[TASK_COL_PRIORITY, i] := '';
      StringGrid1.Cells[TASK_COL_VALUE, i] := '';
      StringGrid1.Cells[TASK_COL_TIME, i] := '';
      StringGrid1.Cells[TASK_COL_DESC, i] := '';
      StringGrid1.Cells[TASK_COL_DEADLINE, i] := '';
    end;
    StringGrid1.Cells[TASK_COL_NO, 0] := 'No';
    StringGrid1.Cells[TASK_COL_PRIORITY, 0] := 'Priority';
    StringGrid1.Cells[TASK_COL_VALUE, 0] := 'Value';
    StringGrid1.Cells[TASK_COL_TIME, 0] := 'Time';
    StringGrid1.Cells[TASK_COL_DESC, 0] := 'Description';
    StringGrid1.Cells[TASK_COL_DEADLINE, 0] := 'Deadline';
    row := 1;
    for i := 0 to High(FTasks) do
    begin
      StringGrid1.Cells[TASK_COL_NO, row] := IntToStr(row);
      StringGrid1.Cells[TASK_COL_PRIORITY, row] := PriorityText(FTasks[i]);
      StringGrid1.Cells[TASK_COL_VALUE, row] := ValueText(FTasks[i]);
      StringGrid1.Cells[TASK_COL_TIME, row] := TimeText(FTasks[i]);
      if FTasks[i].DescTextId > 0 then
        StringGrid1.Cells[TASK_COL_DESC, row] := DescText(FTasks[i].DescTextId)
      else
        StringGrid1.Cells[TASK_COL_DESC, row] := '-';
      if StringGrid1.Cells[TASK_COL_DESC, row] = '' then
        StringGrid1.Cells[TASK_COL_DESC, row] := '-';
      StringGrid1.Cells[TASK_COL_DEADLINE, row] := DeadlineText(FTasks[i]);
      Inc(row);
    end;
  finally
    StringGrid1.EndUpdate;
    Dec(SuppressActions);
  end;
  Caption := Format('Tasklist: %s (%d tasks) [%s]',
    [FTasklist, Length(FTasks), FFilename]);
end;

procedure TTaskManager.LoadTasklist(const AName: string);
begin
  FTasklist := AName;
  FSelected := 0;
  if not LoadTasks(AName, FTasks) then
    FTasks := nil;
  RefreshGrid;
  LogLine(Format('tasklist: %s tasks=%d', [AName, Length(FTasks)]));
end;

procedure TTaskManager.SelectIndex(AIndex: Integer);
begin
  if AIndex < 0 then
    AIndex := 0;
  if AIndex >= Length(FTasks) then
    AIndex := Length(FTasks) - 1;
  FSelected := AIndex;
  if (AIndex >= 0) and (AIndex + 1 < StringGrid1.RowCount) then
    StringGrid1.Row := AIndex + 1;
end;

function TTaskManager.CurrentIndex: Integer;
begin
  Result := StringGrid1.Row - 1;
  if (Result < 0) or (Result >= Length(FTasks)) then
    Result := -1;
end;


procedure TTaskManager.FormCreate(Sender: TObject);
begin
  FTasklist := '';
  FTasks := nil;
  FSelected := 0;
  FLoading := False;
  FSortCol := -1;
  FSortAsc := False;
  FLastFind := '';
  StringGrid1.ColCount := 6;
  StringGrid1.FixedCols := 0;
  StringGrid1.FixedRows := 1;
  StringGrid1.RowCount := 12;
  StringGrid1.Cells[TASK_COL_NO, 0] := 'No';
  StringGrid1.Cells[TASK_COL_PRIORITY, 0] := 'Priority';
  StringGrid1.Cells[TASK_COL_VALUE, 0] := 'Value';
  StringGrid1.Cells[TASK_COL_TIME, 0] := 'Time';
  StringGrid1.Cells[TASK_COL_DESC, 0] := 'Description';
  StringGrid1.Cells[TASK_COL_DEADLINE, 0] := 'Deadline';
  StringGrid1.ColWidths[TASK_COL_NO] := 40;
  StringGrid1.ColWidths[TASK_COL_PRIORITY] := 70;
  StringGrid1.ColWidths[TASK_COL_VALUE] := 70;
  StringGrid1.ColWidths[TASK_COL_TIME] := 60;
  StringGrid1.ColWidths[TASK_COL_DESC] := 420;
  StringGrid1.ColWidths[TASK_COL_DEADLINE] := 90;
  LogLine('tasklist: form created, root=' + CollRoot);
end;

procedure TTaskManager.FormShow(Sender: TObject);
var
  ini: TIniFile;
  cur: string;
begin
  Inc(SuppressActions);
  try
    RefreshTasklists;
    ini := TIniFile.Create(SettingsFilePath);
    try
      cur := ini.ReadString('Tasklist', 'Current', '');
    finally
      ini.Free;
    end;
    if (cur <> '') and (TaskCombo.Items.IndexOf(cur) >= 0) then
      TaskCombo.Text := cur
    else if TaskCombo.Items.Count > 0 then
      TaskCombo.ItemIndex := 0;
    if TaskCombo.Text <> '' then
      FTasklist := TaskCombo.Text;
  finally
    Dec(SuppressActions);
  end;
  if FTasklist <> '' then
    LoadTasklist(FTasklist)
  else
  begin
    FTasks := nil;
    RefreshGrid;
  end;
end;

procedure TTaskManager.FormResize(Sender: TObject);
begin
  if StringGrid1 <> nil then
    StringGrid1.Invalidate;
end;

procedure TTaskManager.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  PersistDefault;
end;

procedure TTaskManager.TaskComboChange(Sender: TObject);
begin
  if FLoading or (SuppressActions > 0) then
    Exit;
  if TaskCombo.Text = '' then
    Exit;
  if SameText(TaskCombo.Text, FTasklist) then
    Exit;
  LoadTasklist(TaskCombo.Text);
end;

procedure TTaskManager.TaskComboClick(Sender: TObject);
begin
  RefreshTasklists;
end;

procedure TTaskManager.TaskComboDropDown(Sender: TObject);
begin
  RefreshTasklists;
end;

procedure TTaskManager.TaskComboExit(Sender: TObject);
begin
end;

procedure TTaskManager.TaskComboKeyPress(Sender: TObject; var AKey: Char);
begin
  if AKey = #13 then
  begin
    AKey := #0;
    if TaskCombo.Text <> '' then
      LoadTasklist(TaskCombo.Text);
  end;
end;

procedure TTaskManager.SetDefaultClick(Sender: TObject);
begin
  if FTasklist = '' then
    Exit;
  PersistDefault;
  MessageDlg('Tasklist', 'The current tasklist "' + FTasklist +
    '" is now remembered as the default tasklist.', mtInformation, [mbOK], 0);
end;

procedure TTaskManager.AddButtonClick(Sender: TObject);
var
  desc, valS, timeS, auto, rest: string;
  val, tim: Double;
  msg: string;
  p: Integer;
begin
  if TaskCombo.Text = '' then
  begin
    MessageDlg('Add task', 'There is no tasklist in this collection (tasks\*.dat).',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  auto := CmdOpt('autotask', '');
  if auto <> '' then
  begin
    { 自动化：--autotask=description|value|time }
    p := Pos('|', auto);
    if p = 0 then
      desc := auto
    else
    begin
      desc := Copy(auto, 1, p - 1);
      rest := Copy(auto, p + 1, MaxInt);
      p := Pos('|', rest);
      if p = 0 then
        valS := rest
      else
      begin
        valS := Copy(rest, 1, p - 1);
        timeS := Copy(rest, p + 1, MaxInt);
      end;
    end;
  end
  else
  begin
    desc := '';
    if not InputQuery('Add task', 'Task description', desc) then
      Exit;
    valS := '0';
    if not InputQuery('Add task', 'Value (0 = not set)', valS) then
      Exit;
    timeS := '0.1';
    if not InputQuery('Add task', 'Time needed (hours)', timeS) then
      Exit;
  end;
  val := StrToFloatDef(Trim(valS), 0);
  tim := StrToFloatDef(Trim(timeS), 0.1);
  if not AddTaskRecord(Trim(desc), val, tim, msg) then
  begin
    MessageDlg('Add task', msg, mtError, [mbOK], 0);
    Exit;
  end;
  LoadTasklist(FTasklist);
  MessageDlg('Tasklist', 'Task added.' + LineEnding + msg, mtInformation, [mbOK], 0);
end;

procedure TTaskManager.MIAddTaskClick(Sender: TObject);
begin
  AddButtonClick(Sender);
end;

function TTaskManager.AddTaskRecord(const ADesc: string; AValue, ATime: Double;
  out AMsg: string): Boolean;
var
  root: string;
  info, conts, rtx, mem, lst, ptr: TBytes;
  ok: Boolean;
  slot, rows, tmplSlot, i, descId, titleId: Integer;
  tmpl: TBytes;
  spec: TSMNewElementSpec;
  rec: TBytes;
  title: string;
  files: TWriteFiles;
  detail: TStringList;
  errsOld, errsNew: Integer;
  contsBefore: TBytes;
  dat, pdat: TBytes;
  tasks: TTaskRecordArray;
  tr: TTaskRecord;
  off: Integer;
  cur: Integer;

  function CountErrors(const L: TStringList): Integer;
  begin
    Result := 0;
    if L <> nil then
      Result := L.Count - 1;
    if Result < 0 then
      Result := 0;
  end;

begin
  Result := False;
  AMsg := '';
  root := CollRoot;
  info := ReadAllBytes(root + PathDelim + 'info' + PathDelim + 'ElementInfo.dat', ok);
  if not ok then
  begin
    AMsg := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  conts := ReadAllBytes(root + PathDelim + 'info' + PathDelim + 'contents.dat', ok);
  if not ok then
  begin
    AMsg := 'cannot read info\contents.dat';
    Exit;
  end;
  rtx := ReadAllBytes(root + PathDelim + 'registry' + PathDelim + 'Text.rtx', ok);
  if not ok then
  begin
    AMsg := 'cannot read registry\Text.rtx';
    Exit;
  end;
  mem := ReadAllBytes(root + PathDelim + 'registry' + PathDelim + 'Text.mem', ok);
  if not ok then
  begin
    AMsg := 'cannot read registry\Text.mem';
    Exit;
  end;
  lst := ReadAllBytes(root + PathDelim + 'registry' + PathDelim + 'Text.lst', ok);
  if not ok then
  begin
    AMsg := 'cannot read registry\Text.lst';
    Exit;
  end;
  ptr := ReadAllBytes(root + PathDelim + 'registry' + PathDelim + 'Text.ptr', ok);
  if not ok then
  begin
    AMsg := 'cannot read registry\Text.ptr';
    Exit;
  end;
  if (Length(info) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    AMsg := 'info\ElementInfo.dat is not a multiple of 118 bytes';
    Exit;
  end;
  if (Length(conts) mod SM_CONTENT_SIZE) <> 0 then
  begin
    AMsg := 'info\contents.dat is not a multiple of 37 bytes';
    Exit;
  end;

  { 总是追加新槽位：FindFreeSlot 会挑 titleTextId=-1 的槽，但某些集合里
    这种槽的 contents 行还挂着旧 parent（删除残留），复用它相当于改写一个
    仍然出现在树里的元素。追加到 rows+1 是原版扩展文件的方式，最安全。 }
  rows := Length(info) div SM_ELEMENT_SIZE;
  slot := rows + 1;

  if ADesc = '' then
    title := 'Task: ' + FormatDateTime('yyyy:mm:dd hh:nn:ss', Now)
  else
    title := 'Task: ' + Copy(ADesc, 1, 60);

  try
    descId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, PoolBytes(ADesc), slot);
    titleId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, PoolBytes(title), slot);
  except
    on E: Exception do
    begin
      AMsg := 'text pool write failed: ' + E.Message;
      Exit;
    end;
  end;

  { 模板：优先已有的 Task 类型元素，其次父/第 1 条 }
  tmplSlot := 0;
  for i := 1 to rows do
    if info[(i - 1) * SM_ELEMENT_SIZE + 0] = 2 then
    begin
      tmplSlot := i;
      Break;
    end;
  if tmplSlot = 0 then
    tmplSlot := 1;
  if (tmplSlot < 1) or (tmplSlot > rows) then
    tmplSlot := 1;
  SetLength(tmpl, SM_ELEMENT_SIZE);
  Move(info[(tmplSlot - 1) * SM_ELEMENT_SIZE], tmpl[0], SM_ELEMENT_SIZE);

  spec.ElementType := 2;         { Task }
  spec.TitleId := titleId;
  spec.ComponPos := SM_NO_COMPON;
  spec.AF := 0;
  spec.Ordinal := -1;
  rec := NewElementRecord(info, tmpl, spec);
  PutElementRecord(info, slot, rec);

  contsBefore := Copy(conts, 0, Length(conts));
  try
    InsertAsLastChild(conts, 1, slot);
  except
    on E: Exception do
    begin
      AMsg := 'contents insert failed: ' + E.Message;
      Exit;
    end;
  end;
  off := (slot - 1) * SM_CONTENT_SIZE;
  if off + SM_CONTENT_SIZE <= Length(conts) then
    conts[off] := 0;

  detail := TStringList.Create;
  try
    errsOld := 0;
    { SkipDeadRows = True：原版集合里**空槽的 contents 残留行**是正常的，
       它们的 flags=1 但 parent 还写着原父节点（EXTEST 的 row 12/13 就是这样，
        见 smwrite.MarkRowDead 的注释）。死行不在活树里，原版完全容忍。
        以前这里用严格模式，导致 Extract / Cloze 在 EXTEST 上直接拒绝工作 —— 
        那不是数据坏了，是我们的校验器比原版严。 }
      if not VerifyContents(contsBefore, detail, True) then
      errsOld := CountErrors(detail);
    detail.Clear;
    errsNew := 0;
    { SkipDeadRows = True：原版集合里**空槽的 contents 残留行**是正常的，
       它们的 flags=1 但 parent 还写着原父节点（EXTEST 的 row 12/13 就是这样，
        见 smwrite.MarkRowDead 的注释）。死行不在活树里，原版完全容忍。
        以前这里用严格模式，导致 Extract / Cloze 在 EXTEST 上直接拒绝工作 —— 
        那不是数据坏了，是我们的校验器比原版严。 }
      if not VerifyContents(conts, detail, True) then
      errsNew := CountErrors(detail);
    if (detail.Count > 0) and (errsNew > errsOld) then
    begin
      AMsg := 'contents self-check failed: ' + detail.Text;
      Exit;
    end;
  finally
    detail.Free;
  end;

  { 任务记录：追加到 tasks\<name>.dat }
  dat := ReadAllBytes(TaskFile(FTasklist), ok);
  if not ok then
    dat := nil;
  tasks := nil;
  SetLength(tasks, Length(dat) div TASK_REC_SIZE + 1);
  for i := 0 to (Length(dat) div TASK_REC_SIZE) - 1 do
    Move(dat[i * TASK_REC_SIZE], tasks[i], TASK_REC_SIZE);
  FillChar(tr, SizeOf(tr), 0);
  tr.ElementNo := slot;
  tr.DescTextId := descId;
  tr.Introduced := Now;
  tr.Value := AValue;
  tr.Deadline := 0;
  tr.TimeHours := ATime;
  tr.Flags := 0;
  tasks[High(tasks)] := tr;

  SetLength(dat, Length(tasks) * TASK_REC_SIZE);
  for i := 0 to High(tasks) do
    Move(tasks[i], dat[i * TASK_REC_SIZE], TASK_REC_SIZE);
  SetLength(pdat, 4 * Length(tasks));
  for i := 0 to High(tasks) do
  begin
    cur := i + 1;
    Move(cur, pdat[i * 4], 4);
  end;

  SetLength(files, 8);
  files[0].Path := root + PathDelim + 'info' + PathDelim + 'ElementInfo.dat';
  files[0].Data := Copy(info, 0, Length(info));
  files[1].Path := root + PathDelim + 'info' + PathDelim + 'contents.dat';
  files[1].Data := Copy(conts, 0, Length(conts));
  files[2].Path := root + PathDelim + 'registry' + PathDelim + 'Text.rtx';
  files[2].Data := Copy(rtx, 0, Length(rtx));
  files[3].Path := root + PathDelim + 'registry' + PathDelim + 'Text.mem';
  files[3].Data := Copy(mem, 0, Length(mem));
  files[4].Path := root + PathDelim + 'registry' + PathDelim + 'Text.lst';
  files[4].Data := Copy(lst, 0, Length(lst));
  files[5].Path := root + PathDelim + 'registry' + PathDelim + 'Text.ptr';
  files[5].Data := Copy(ptr, 0, Length(ptr));
  files[6].Path := TaskFile(FTasklist);
  files[6].Data := dat;
  files[7].Path := TaskPtrFile(FTasklist);
  files[7].Data := pdat;
  if not CommitWrites(files, AMsg) then
    Exit;
  Result := True;
  AMsg := Format('Element #%d created (title id %d, description id %d).',
    [slot, titleId, descId]);
  LogLine(Format('tasklist: added task element=%d descId=%d title=%s',
    [slot, descId, title]));
end;

procedure TTaskManager.DeleteClick(Sender: TObject);
begin
  DeleteTask(CurrentIndex);
end;

procedure TTaskManager.MIDismissClick(Sender: TObject);
begin
  DeleteTask(CurrentIndex);
end;

procedure TTaskManager.DeleteTask(AIndex: Integer);
var
  i, n: Integer;
  msg: string;
  dat, pdat: TBytes;
  f: TWriteFiles;
begin
  if (AIndex < 0) or (AIndex >= Length(FTasks)) then
  begin
    MessageDlg('Delete task', 'Select a task first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Delete task?', Format('Delete task #%d "%s"?' + LineEnding +
    LineEnding + 'The task element itself is kept in the collection (only the' +
    LineEnding + 'tasklist entry is removed).', [AIndex + 1,
    DescText(FTasks[AIndex].DescTextId)]), mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then
    Exit;
  for i := AIndex to High(FTasks) - 1 do
    FTasks[i] := FTasks[i + 1];
  SetLength(FTasks, Length(FTasks) - 1);
  SetLength(dat, Length(FTasks) * TASK_REC_SIZE);
  for i := 0 to High(FTasks) do
    Move(FTasks[i], dat[i * TASK_REC_SIZE], TASK_REC_SIZE);
  SetLength(pdat, 4 * Length(FTasks));
  for i := 0 to Length(FTasks) - 1 do
  begin
    n := i + 1;
    Move(n, pdat[i * 4], 4);
  end;
  SetLength(f, 2);
  f[0].Path := TaskFile(FTasklist);
  f[0].Data := dat;
  f[1].Path := TaskPtrFile(FTasklist);
  f[1].Data := pdat;
  if not CommitWrites(f, msg) then
  begin
    MessageDlg('Delete task', msg, mtError, [mbOK], 0);
    Exit;
  end;
  FSelected := AIndex;
  RefreshGrid;
  SelectIndex(FSelected);
  LogLine(Format('tasklist: deleted task index %d', [AIndex]));
end;

procedure TTaskManager.MIEditParametersClick(Sender: TObject);
begin
  EditTask(CurrentIndex);
end;

procedure TTaskManager.InvEditparamters1Click(Sender: TObject);
begin
  EditTask(CurrentIndex);
end;

procedure TTaskManager.EditTask(AIndex: Integer);
var
  desc, valS, timeS: string;
  val, tim: Double;
  newId: Integer;
  rtx, mem, lst, ptr: TBytes;
  ok: Boolean;
  f: TWriteFiles;
  err: string;
  dat: TBytes;
  i: Integer;
begin
  if (AIndex < 0) or (AIndex >= Length(FTasks)) then
  begin
    MessageDlg('Task parameters', 'Select a task first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  desc := DescText(FTasks[AIndex].DescTextId);
  if not InputQuery('Task parameters', 'Description', desc) then
    Exit;
  valS := ValueText(FTasks[AIndex]);
  if valS = 'N/A' then
    valS := '0';
  if not InputQuery('Task parameters', 'Value', valS) then
    Exit;
  timeS := TimeText(FTasks[AIndex]);
  if not InputQuery('Task parameters', 'Time needed (hours)', timeS) then
    Exit;
  val := StrToFloatDef(Trim(valS), 0);
  tim := StrToFloatDef(Trim(timeS), 0.1);

  rtx := ReadAllBytes(CollRoot + PathDelim + 'registry' + PathDelim + 'Text.rtx', ok);
  if not ok then
  begin
    MessageDlg('Task parameters', 'Cannot read registry\Text.rtx', mtError, [mbOK], 0);
    Exit;
  end;
  mem := ReadAllBytes(CollRoot + PathDelim + 'registry' + PathDelim + 'Text.mem', ok);
  lst := ReadAllBytes(CollRoot + PathDelim + 'registry' + PathDelim + 'Text.lst', ok);
  ptr := ReadAllBytes(CollRoot + PathDelim + 'registry' + PathDelim + 'Text.ptr', ok);
  try
    if desc <> DescText(FTasks[AIndex].DescTextId) then
    begin
      newId := smtextreg.AddTextLinked(rtx, mem, lst, ptr, PoolBytes(desc),
        Max(1, FTasks[AIndex].ElementNo));
      FTasks[AIndex].DescTextId := newId;
    end
    else
      newId := FTasks[AIndex].DescTextId;
  except
    on E: Exception do
    begin
      MessageDlg('Task parameters', 'Text pool write failed: ' + E.Message,
        mtError, [mbOK], 0);
      Exit;
    end;
  end;
  FTasks[AIndex].Value := val;
  FTasks[AIndex].TimeHours := tim;

  SetLength(dat, Length(FTasks) * TASK_REC_SIZE);
  for i := 0 to High(FTasks) do
    Move(FTasks[i], dat[i * TASK_REC_SIZE], TASK_REC_SIZE);
  SetLength(f, 5);
  f[0].Path := TaskFile(FTasklist);
  f[0].Data := dat;
  f[1].Path := CollRoot + PathDelim + 'registry' + PathDelim + 'Text.rtx';
  f[1].Data := rtx;
  f[2].Path := CollRoot + PathDelim + 'registry' + PathDelim + 'Text.mem';
  f[2].Data := mem;
  f[3].Path := CollRoot + PathDelim + 'registry' + PathDelim + 'Text.lst';
  f[3].Data := lst;
  f[4].Path := CollRoot + PathDelim + 'registry' + PathDelim + 'Text.ptr';
  f[4].Data := ptr;
  if not CommitWrites(f, err) then
  begin
    MessageDlg('Task parameters', err, mtError, [mbOK], 0);
    Exit;
  end;
  RefreshGrid;
  SelectIndex(AIndex);
  LogLine(Format('tasklist: edited task %d value=%g time=%g', [AIndex + 1, val, tim]));
end;

procedure TTaskManager.SortByColumn(ACol: Integer; AAsc: Boolean);
var
  i, j: Integer;
  t: TTaskRecord;
  function KeyOf(const R: TTaskRecord): string;
  begin
    case ACol of
      TASK_COL_NO: Result := Format('%8.3d', [R.ElementNo]);
      TASK_COL_VALUE: Result := Format('%.6f', [R.Value]);
      TASK_COL_TIME: Result := Format('%.6f', [R.TimeHours]);
      TASK_COL_DEADLINE: Result := Format('%.6f', [R.Deadline]);
      TASK_COL_DESC: Result := DescText(R.DescTextId);
    else
      Result := Format('%.6f', [R.Value / Max(0.0001, R.TimeHours)]);
    end;
  end;
  function Cmp(A, B: TTaskRecord): Integer;
  begin
    if (ACol = TASK_COL_VALUE) or (ACol = TASK_COL_TIME) or
       (ACol = TASK_COL_DEADLINE) or (ACol = TASK_COL_PRIORITY) then
    begin
      case ACol of
        TASK_COL_VALUE: Result := CompareValue(A.Value, B.Value);
        TASK_COL_TIME: Result := CompareValue(A.TimeHours, B.TimeHours);
        TASK_COL_DEADLINE: Result := CompareValue(A.Deadline, B.Deadline);
      else
        Result := CompareValue(A.Value / Max(0.0001, A.TimeHours),
          B.Value / Max(0.0001, B.TimeHours));
      end;
    end
    else
      Result := CompareStr(KeyOf(A), KeyOf(B));
  end;
begin
  for i := 0 to High(FTasks) - 1 do
    for j := 0 to High(FTasks) - 1 - i do
    begin
      if AAsc then
      begin
        if Cmp(FTasks[j], FTasks[j + 1]) > 0 then
        begin
          t := FTasks[j]; FTasks[j] := FTasks[j + 1]; FTasks[j + 1] := t;
        end;
      end
      else if Cmp(FTasks[j], FTasks[j + 1]) < 0 then
      begin
        t := FTasks[j]; FTasks[j] := FTasks[j + 1]; FTasks[j + 1] := t;
      end;
    end;
  FSortCol := ACol;
  FSortAsc := AAsc;
  RefreshGrid;
end;

procedure TTaskManager.SortButtonClick(Sender: TObject);
var
  msg: string;
begin
  SortByColumn(TASK_COL_PRIORITY, False);
  if not SaveTasks(FTasklist, FTasks, msg) then
    MessageDlg('Sort', 'Cannot persist sort order: ' + msg, mtError, [mbOK], 0);
end;

procedure TTaskManager.MISortClick(Sender: TObject);
begin
  SortButtonClick(Sender);
end;

procedure TTaskManager.FindClick(Sender: TObject);
begin
  if not InputQuery('Find task', 'Find description containing', FLastFind) then
    Exit;
  FLastFind := Trim(FLastFind);
  if FLastFind = '' then
    Exit;
  FindNextTask;
end;

procedure TTaskManager.MIFindClick(Sender: TObject);
begin
  FindClick(Sender);
end;

procedure TTaskManager.MIFindNextClick(Sender: TObject);
begin
  FindNextTask;
end;

procedure TTaskManager.FindNextTask;
var
  i, start: Integer;
  needle: string;
begin
  needle := LowerCase(FLastFind);
  if needle = '' then
  begin
    FindClick(nil);
    Exit;
  end;
  start := FSelected + 1;
  if start <= 0 then
    start := 0;
  for i := 0 to High(FTasks) do
  begin
    if Pos(needle, LowerCase(DescText(FTasks[i].DescTextId))) > 0 then
    begin
      if i >= start then
      begin
        SelectIndex(i);
        Exit;
      end;
    end;
  end;
  for i := 0 to Min(start - 1, High(FTasks)) do
    if Pos(needle, LowerCase(DescText(FTasks[i].DescTextId))) > 0 then
    begin
      SelectIndex(i);
      Exit;
    end;
  MessageDlg('Find task', 'No task contains "' + FLastFind + '".',
    mtInformation, [mbOK], 0);
end;

procedure TTaskManager.Findall1Click(Sender: TObject);
begin
  FindAllTasks;
end;

procedure TTaskManager.FindAllTasks;
var
  sl: TStringList;
  i: Integer;
  needle: string;
begin
  if not InputQuery('Find all', 'Find description containing', FLastFind) then
    Exit;
  FLastFind := Trim(FLastFind);
  needle := LowerCase(FLastFind);
  sl := TStringList.Create;
  try
    for i := 0 to High(FTasks) do
      if (needle = '') or (Pos(needle, LowerCase(DescText(FTasks[i].DescTextId))) > 0) then
        sl.Add(Format('#%d  %s', [i + 1, DescText(FTasks[i].DescTextId)]));
    if sl.Count = 0 then
      sl.Add('(no matches)');
    MessageDlg('Find all: ' + FLastFind, sl.Text, mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

procedure TTaskManager.ExportButtonClick(Sender: TObject);
begin
  ExportAsText;
end;

procedure TTaskManager.MIExportAsTextClick(Sender: TObject);
begin
  ExportAsText;
end;

procedure TTaskManager.ExportAsText;
var
  sl: TStringList;
  i: Integer;
  fn: string;
begin
  SaveDialog1.Filter := 'Text|*.txt|All files|*.*';
  SaveDialog1.DefaultExt := 'txt';
  if not SaveDialog1.Execute then
    Exit;
  fn := SaveDialog1.FileName;
  sl := TStringList.Create;
  try
    sl.Add(Format('Tasklist: %s (%d tasks)', [FTasklist, Length(FTasks)]));
    sl.Add('No'#9'Priority'#9'Value'#9'Time'#9'Description'#9'Deadline');
    for i := 0 to High(FTasks) do
      sl.Add(Format('%d'#9'%s'#9'%s'#9'%s'#9'%s'#9'%s',
        [i + 1, PriorityText(FTasks[i]), ValueText(FTasks[i]),
         TimeText(FTasks[i]), DescText(FTasks[i].DescTextId),
         DeadlineText(FTasks[i])]));
    sl.SaveToFile(fn);
  finally
    sl.Free;
  end;
  MessageDlg('Export', 'Exported to ' + fn, mtInformation, [mbOK], 0);
end;

procedure TTaskManager.MIExportAsHTMLClick(Sender: TObject);
begin
  ExportAsHTML;
end;

procedure TTaskManager.ExportAsHTML;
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
    sl.Add('<html><head><meta charset="utf-8"><title>' + FTasklist + '</title></head><body>');
    sl.Add('<h2>Tasklist: ' + FTasklist + ' (' + IntToStr(Length(FTasks)) + ' tasks)</h2>');
    sl.Add('<table border="1" cellspacing="0" cellpadding="4">');
    sl.Add('<tr><th>No</th><th>Priority</th><th>Value</th><th>Time</th><th>Description</th><th>Deadline</th></tr>');
    for i := 0 to High(FTasks) do
      sl.Add(Format('<tr><td>%d</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>',
        [i + 1, PriorityText(FTasks[i]), ValueText(FTasks[i]),
         TimeText(FTasks[i]), DescText(FTasks[i].DescTextId),
         DeadlineText(FTasks[i])]));
    sl.Add('</table></body></html>');
    sl.SaveToFile(fn);
  finally
    sl.Free;
  end;
  MessageDlg('Export', 'Exported to ' + fn, mtInformation, [mbOK], 0);
end;

procedure TTaskManager.MIOpenInBrowserClick(Sender: TObject);
begin
  NotWired('Open in browser',
    'The task browser is generated as \subsets\tasklist.sub by the original; the reconstructed browser is not wired to it yet.');
end;

procedure TTaskManager.MIViewClick(Sender: TObject);
begin
  ViewTask(CurrentIndex);
end;

procedure TTaskManager.ToolButton4Click(Sender: TObject);
begin
  ViewTask(CurrentIndex);
end;

procedure TTaskManager.ViewTask(AIndex: Integer);
var
  s: string;
  col: TSMCollection;
begin
  if (AIndex < 0) or (AIndex >= Length(FTasks)) then
  begin
    MessageDlg('View task', 'Select a task first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  s := '';
  col := nil;
  try
    try
      col := TSMCollection.Create(CollRoot);
      if col.Load then
        s := col.ElementText(FTasks[AIndex].ElementNo);
    except
      s := '';
    end;
  finally
    col.Free;
  end;
  MessageDlg(Format('Task #%d (element %d)', [AIndex + 1, FTasks[AIndex].ElementNo]),
    'Description: ' + DescText(FTasks[AIndex].DescTextId) + LineEnding +
    'Value: ' + ValueText(FTasks[AIndex]) + LineEnding +
    'Time: ' + TimeText(FTasks[AIndex]) + ' h' + LineEnding +
    'Deadline: ' + DeadlineText(FTasks[AIndex]) + LineEnding +
    'Introduced: ' + FormatDateTime('yyyy-mm-dd hh:nn', FTasks[AIndex].Introduced) +
    LineEnding + LineEnding +
    'Element body: ' + LineEnding + s, mtInformation, [mbOK], 0);
end;

procedure TTaskManager.GoToButtonClick(Sender: TObject);
begin
  GoToTask(CurrentIndex);
end;

procedure TTaskManager.MIGoToClick(Sender: TObject);
begin
  GoToTask(CurrentIndex);
end;

procedure TTaskManager.GoToTask(AIndex: Integer);
var
  p: string;
begin
  if (AIndex < 0) or (AIndex >= Length(FTasks)) then
  begin
    MessageDlg('Go to', 'Select a task first.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if FTasks[AIndex].ElementNo <= 0 then
  begin
    MessageDlg('Go to', 'This task has no element number.', mtWarning, [mbOK], 0);
    Exit;
  end;
  p := CollRoot;
  MessageDlg('Go to task',
    Format('Task #%d is element slot %d.' + LineEnding + LineEnding +
      'Open it in the Contents window or the element window; this rebuild' + LineEnding +
      'does not own the element window from the tasklist yet.', [AIndex + 1,
      FTasks[AIndex].ElementNo]), mtInformation, [mbOK], 0);
  LogLine(Format('tasklist: goto element %d (root %s)', [FTasks[AIndex].ElementNo, p]));
end;

procedure TTaskManager.MIRandomJumpClick(Sender: TObject);
begin
  SelectRandom(False);
end;

procedure TTaskManager.MIRandomPreferredClick(Sender: TObject);
begin
  SelectRandom(True);
end;

procedure TTaskManager.SelectRandom(APreferred: Boolean);
var
  idx, i, best: Integer;
  bestPrio: Double;
begin
  if Length(FTasks) = 0 then
    Exit;
  if not APreferred then
  begin
    SelectIndex(Random(Length(FTasks)));
    Exit;
  end;
  best := 0;
  bestPrio := -1;
  for i := 0 to High(FTasks) do
    if (FTasks[i].TimeHours > 0) and
       (FTasks[i].Value / FTasks[i].TimeHours > bestPrio) then
    begin
      bestPrio := FTasks[i].Value / FTasks[i].TimeHours;
      best := i;
    end;
  SelectIndex(best);
end;

procedure TTaskManager.MISelectedRowClick(Sender: TObject);
begin
  SelectIndex(0);
end;



procedure TTaskManager.MITransferTaskClick(Sender: TObject);
begin
  NotWired('Transfer task',
    'Transferring a task needs the target tasklist element and registry bookkeeping (Tasklist.mem/ptr/lst), which was not fully decoded.');
end;

procedure TTaskManager.MITransferTasklistClick(Sender: TObject);
begin
  NotWired('Transfer tasklist',
    'Tasklist transfer touches the tasklist registry internals (Tasklist.mem/ptr/lst) not fully decoded.');
end;

procedure TTaskManager.MIMemorizedTaskClick(Sender: TObject);
begin
  NotWired('Memorize task',
    'Introducing a task into the learning process writes element scheduling fields; that path is not reconstructed here.');
end;

procedure TTaskManager.InvAnalysis1Click(Sender: TObject);
begin
  NotWired('Inv: Analysis', 'Not a tasklist command.');
end;

procedure TTaskManager.MIVerifyClick(Sender: TObject);
begin
  VerifyTasks;
end;

procedure TTaskManager.VerifyTasks;
var
  sl: TStringList;
  i, bad: Integer;
  datOk: Boolean;
  b: TBytes;
begin
  sl := TStringList.Create;
  try
    sl.Add('Tasklist: ' + FTasklist);
    sl.Add('File: ' + TaskFile(FTasklist));
    b := ReadAllBytes(TaskFile(FTasklist), datOk);
    sl.Add(Format('File size: %d bytes (%d records of %d)',
      [Length(b), Length(b) div TASK_REC_SIZE, TASK_REC_SIZE]));
    if Length(b) mod TASK_REC_SIZE <> 0 then
      sl.Add('WARNING: file size is not a multiple of 57');
    bad := 0;
    for i := 0 to High(FTasks) do
    begin
      if FTasks[i].ElementNo <= 0 then
      begin
        sl.Add(Format('#%d: element number is 0', [i + 1]));
        Inc(bad);
      end;
      if (FTasks[i].DescTextId > 0) and (Length(FTextMem) > 0) and
         (FTasks[i].DescTextId * 30 > Length(FTextMem)) then
      begin
        sl.Add(Format('#%d: description id %d out of range', [i + 1, FTasks[i].DescTextId]));
        Inc(bad);
      end;
    end;
    sl.Add('');
    if bad = 0 then
      sl.Add('All records look consistent.')
    else
      sl.Add(IntToStr(bad) + ' problem(s) found.');
    MessageDlg('Verify tasklist', sl.Text, mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

procedure TTaskManager.MIImportTextClick(Sender: TObject);
begin
  ImportTextFile;
end;

procedure TTaskManager.ImportTextFile;
var
  sl: TStringList;
  i: Integer;
  added, failed: Integer;
  msg: string;
begin
  OpenDialog1.Filter := 'Text|*.txt|All files|*.*';
  if not OpenDialog1.Execute then
    Exit;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(OpenDialog1.FileName);
    added := 0;
    failed := 0;
    for i := 0 to sl.Count - 1 do
    begin
      if Trim(sl[i]) = '' then
        Continue;
      if AddTaskRecord(Trim(sl[i]), 0, 0.1, msg) then
        Inc(added)
      else
        Inc(failed);
    end;
    LoadTasklist(FTasklist);
    MessageDlg('Import tasklist', Format('Imported %d task(s), %d failed.',
      [added, failed]), mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

procedure TTaskManager.StringGrid1DblClick(Sender: TObject);
begin
  FSelected := CurrentIndex;
  EditTask(FSelected);
end;

procedure TTaskManager.StringGrid1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if AKey = VK_DELETE then
  begin
    AKey := 0;
    DeleteTask(CurrentIndex);
  end
  else if AKey = VK_RETURN then
  begin
    AKey := 0;
    EditTask(CurrentIndex);
  end;
end;

procedure TTaskManager.StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer;
  var ACanSelect: Boolean);
begin
  FSelected := AARow - 1;
  ACanSelect := True;
end;

procedure TTaskManager.StringGrid1ColumnMoved(Sender: TObject);
begin
end;

procedure TTaskManager.MICloseClick(Sender: TObject);
begin
  Close;
end;

initialization
  if GetClass('TTaskManager') = nil then
    RegisterClass(TTaskManager);

end.
