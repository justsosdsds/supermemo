unit uTasklistEditor;

{ SuperMemo 19 Tasklist 属性编辑器 (uTasklistEditor)。

  数据（实测自原版 sm19.exe）：
    <collection>\registry\tasklist.dat   每个任务列表 29 字节记录：
      +0   int32   列表名在 Tasklist.rtx 里的文本 ID（实测 1 = "Tasks"）
      +4   int32   未解（0）
      +8   double  默认 Value（实测 100.0）
      +16  double  默认 Time（实测 1.0）
      +24  5 字节 未解（0）
    <collection>\registry\Tasklist.rtx   单条文本池记录："Tasks\0" + int32(1) + 0x01

  PriorityEdit 在原版是只读的（优先级由 Value/Time 推出来），这里显示同样的
  推导值，不写盘。Category（概念）关联字段没有解出来：CategoryEdit 只显示
  "(category not decoded)"，点 Concept 按钮给明确提示，不伪造数据。

  TimeEdit / ValueEdit 的 OnExit 会写回 tasklist.dat 的两个 double（29 字节
  记录原地改，文件其余字节不动）。
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, LConvEncoding, compat, smactions, smsettings;

type
  TTasklistEditor = class(TForm)
    Bevel1: TBevel;
    Bevel2: TBevel;
    DefaultTimeLabel: TLabel;
    DefaultPriorityLabel: TLabel;
    DefaultValueLabel: TLabel;
    LinkCategory: TSpeedButton;
    TimeEdit: TEdit;
    PriorityEdit: TEdit;
    ValueEdit: TEdit;
    CategoryEdit: TMemo;
    PopupMenu1: TPopupMenu;
    MIQuit: TMenuItem;
    procedure FormCreate(Sender: TObject);
    procedure LinkCategoryClick(Sender: TObject);
    procedure MIQuitClick(Sender: TObject);
    procedure TimeEditExit(Sender: TObject);
    procedure ValueEditExit(Sender: TObject);
  private
    FTasklistName: string;
    FData: TBytes;
    FLoaded: Boolean;
    function CollRoot: string;
    function TasklistDataFile: string;
    procedure LoadTasklist;
    procedure SaveTasklist;
    procedure RefreshPriority;
  end;

var
  TasklistEditor: TTasklistEditor;

implementation

{$R *.lfm}

const
  TASKLIST_REC_SIZE = 29;
  TL_OFF_NAME_ID = 0;
  TL_OFF_VALUE = 8;
  TL_OFF_TIME = 16;

function TTasklistEditor.CollRoot: string;
begin
  Result := ExcludeTrailingPathDelimiter(CollectionRootFor(nil));
  if Result = '' then
    Result := 'F:\SMCollections\ABC';
end;

function TTasklistEditor.TasklistDataFile: string;
begin
  Result := CollRoot + PathDelim + 'registry' + PathDelim + 'tasklist.dat';
end;

function ReadBytesFile(const APath: string; out AOk: Boolean): TBytes;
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

procedure TTasklistEditor.LoadTasklist;
var
  rtx: TBytes;
  ok: Boolean;
  i, p, nameId: Integer;
  s: RawByteString;
begin
  FLoaded := False;
  FData := ReadBytesFile(TasklistDataFile, ok);
  if not ok then
  begin
    FTasklistName := '(no registry\tasklist.dat)';
    TimeEdit.Text := '';
    ValueEdit.Text := '';
    CategoryEdit.Text := '(no tasklist registry in ' + CollRoot + ')';
    Exit;
  end;
  FTasklistName := '';
  rtx := ReadBytesFile(CollRoot + PathDelim + 'registry' + PathDelim + 'Tasklist.rtx', ok);
  if ok and (Length(rtx) > 0) then
  begin
    p := 0;
    while (p < Length(rtx)) and (rtx[p] <> 0) do
      Inc(p);
    if p > 0 then
    begin
      SetLength(s, p);
      Move(rtx[0], s[1], p);
      FTasklistName := CP936ToUTF8(s);
    end;
  end;
  if FTasklistName = '' then
    FTasklistName := 'Tasks';
  ValueEdit.Text := FormatFloat('0.##', PDouble(@FData[TL_OFF_VALUE])^);
  TimeEdit.Text := FormatFloat('0.##', PDouble(@FData[TL_OFF_TIME])^);
  CategoryEdit.Text := '(category/concept link not decoded; list: ' + FTasklistName + ')';
  Caption := 'Tasklist: ' + FTasklistName;
  FLoaded := True;
  RefreshPriority;
  LogLine('tasklist editor: loaded ' + TasklistDataFile);
end;

procedure TTasklistEditor.RefreshPriority;
var
  v, t: Double;
begin
  v := StrToFloatDef(Trim(ValueEdit.Text), 0);
  t := StrToFloatDef(Trim(TimeEdit.Text), 0);
  if (v <= 0) then
    PriorityEdit.Text := 'max'
  else if t > 0 then
    PriorityEdit.Text := FormatFloat('0.##', v / t)
  else
    PriorityEdit.Text := 'max';
end;

procedure TTasklistEditor.SaveTasklist;
var
  v, t: Double;
  ok: Boolean;
  fs: TFileStream;
begin
  if not FLoaded then
    Exit;
  if Length(FData) < TASKLIST_REC_SIZE then
    Exit;
  v := StrToFloatDef(Trim(ValueEdit.Text), 100);
  t := StrToFloatDef(Trim(TimeEdit.Text), 1);
  Move(v, FData[TL_OFF_VALUE], 8);
  Move(t, FData[TL_OFF_TIME], 8);
  try
    fs := TFileStream.Create(TasklistDataFile, fmCreate);
    try
      fs.WriteBuffer(FData[0], Length(FData));
      ok := True;
    finally
      fs.Free;
    end;
  except
    ok := False;
  end;
  if ok then
    LogLine(Format('tasklist editor: saved value=%g time=%g', [v, t]))
  else
    MessageDlg('Tasklist editor', 'Cannot write ' + TasklistDataFile,
      mtError, [mbOK], 0);
  RefreshPriority;
end;

procedure TTasklistEditor.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FData := nil;
  CategoryEdit.ReadOnly := True;
  PriorityEdit.ReadOnly := True;
  LoadTasklist;
end;

procedure TTasklistEditor.LinkCategoryClick(Sender: TObject);
begin
  MessageDlg('Tasklist category',
    'The category (concept) link of a tasklist was not decoded from' + LineEnding +
    'registry\tasklist.dat, so this reconstruction does not write it.' + LineEnding +
    LineEnding + 'Current tasklist: ' + FTasklistName,
    mtInformation, [mbOK], 0);
  LogLine('tasklist editor: category link is not wired (no format evidence)');
end;

procedure TTasklistEditor.MIQuitClick(Sender: TObject);
begin
  Close;
end;

procedure TTasklistEditor.TimeEditExit(Sender: TObject);
begin
  RefreshPriority;
  SaveTasklist;
end;

procedure TTasklistEditor.ValueEditExit(Sender: TObject);
begin
  RefreshPriority;
  SaveTasklist;
end;

initialization
  if GetClass('TTasklistEditor') = nil then
    RegisterClass(TTasklistEditor);

end.
