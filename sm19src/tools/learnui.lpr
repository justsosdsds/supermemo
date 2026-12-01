program learnui;
{ 界面测试程序：把 uLearnForm（Learn 表单）单独跑起来，不改 sm19.lpr、不改 units/。

  用法：
    learnui.exe --collection=PATH   集合目录（默认 C:\supermemo\systems\EXTEST）
    learnui.exe --new=0|1           把 reps=0 的新 Item 也排进队列（默认 1）
    learnui.exe --log=PATH          会话日志（默认 exe 同目录 learn_ui_log.txt）
    learnui.exe --autograde=1       自动走完队列：Show Answer + Good × N，然后自己关窗

  这个程序只是把表单当普通窗口用（TLearnForm.Create + .lfm 流式加载），
  所以它同时验证了 uLearnForm.lfm 能被正常解析、控件都在、流程能跑完。

  编译：tools\build_learnui.cmd
}
{$mode objfpc}{$H+}

uses
  Interfaces, Classes, SysUtils, Forms, Controls, LCLType, ExtCtrls,
  uLearnForm, smcollection;

type
  TSideCar = class
  private
    FTimer: TTimer;
    FSteps: Integer;
  public
    Form: TLearnForm;
    LogFile: string;
    AutoGrade: Boolean;
    constructor Create(AForm: TLearnForm; const ALogFile: string; AAuto: Boolean);
    destructor Destroy; override;
    procedure Prepare;
    procedure Tick(Sender: TObject);
    { OnClose 必须是 of object 方法，不能是普通过程 }
    procedure HandleClose(Sender: TObject; var Action: TCloseAction);
  end;

var
  LearnUiForm: TLearnForm;
  SideCar: TSideCar;
  LogFile: string;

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

constructor TSideCar.Create(AForm: TLearnForm; const ALogFile: string; AAuto: Boolean);
begin
  inherited Create;
  Form := AForm;
  LogFile := ALogFile;
  AutoGrade := AAuto;
  FSteps := 0;
  Form.OnClose := @HandleClose;
  if AutoGrade then
  begin
    FTimer := TTimer.Create(nil);
    FTimer.Interval := 700;
    FTimer.OnTimer := @Tick;
    FTimer.Enabled := True;
  end;
end;

destructor TSideCar.Destroy;
begin
  if FTimer <> nil then
  begin
    FTimer.Enabled := False;
    FTimer.Free;
  end;
  inherited Destroy;
end;

procedure TSideCar.Prepare;
begin
  if Form = nil then
    Exit;
  WriteLn('learnui: opened ', Form.CollectionName,
    '  candidates=', Form.CandidateCount,
    '  current=', Form.CurrentIndex,
    '  write_history=', Form.WriteHistory,
    '  write_day_sub=', Form.WriteDaySub,
    '  include_new=', Form.IncludeNewItems);
end;

procedure TSideCar.Tick(Sender: TObject);
begin
  if Form = nil then
  begin
    FTimer.Enabled := False;
    Application.Terminate;
    Exit;
  end;
  Inc(FSteps);
  if Form.Finished or (FSteps > 200) then
  begin
    FTimer.Enabled := False;
    if LogFile <> '' then
      Form.SaveLog(LogFile);
    Form.Close;
    Exit;
  end;
  if not Form.AnswerShown then
    Form.ShowAnswer
  else
    Form.GradeSM(SM_GRADE_GOOD);
end;

procedure TSideCar.HandleClose(Sender: TObject; var Action: TCloseAction);
begin
  { 主窗体关闭时先把会话日志落盘，然后直接退出：Application.Run 返回之后
    LCL 有时不会干净退出（实测卡在消息循环收尾），而这个程序只是个测试壳子，
    日志已经落盘就没必要再等它。 }
  if Form <> nil then
  begin
    Form.SaveLog(LogFile);
    Form := nil;
  end;
  Halt(0);
end;

begin
  Application.Initialize;
  Application.Title := 'sm19 Learn UI test';

  LogFile := CmdOpt('log', ExtractFilePath(ParamStr(0)) + 'learn_ui_log.txt');

  LearnUiForm := TLearnForm.Create(Application);
  LearnUiForm.IncludeNewItems := CmdOpt('new', '1') = '1';
  SideCar := TSideCar.Create(LearnUiForm, LogFile, CmdOpt('autograde', '0') = '1');
  LearnUiForm.OpenCollection(CmdOpt('collection', 'C:\supermemo\systems\EXTEST'));
  LearnUiForm.Show;
  SideCar.Prepare;

  Application.Run;

  SideCar.Free;
  WriteLn('learnui: done; log = ', LogFile);
end.
