unit smactivectx;
{$mode objfpc}{$H+}

{ 活动上下文注册点 —— 用来打破 uSMMain 与 uElWind 的循环依赖。

  问题：
    uElWind.pas  uses  uSMMain.pas   （元素窗口要调主窗口）
    所以 uSMMain.pas **不能** uses uElWind.pas。
    但主窗口上有一大批菜单/工具栏项（格式工具栏 Bold/Italic/Align、阅读点
    Clear/GoTo/Set、Extract/Cloze/Done/Drill…）本质是**元素级**操作，
    需要「当前集合 + 当前元素槽位 + 一个能执行格式命令的回调」，
    这些东西只存在 uElWind 里。

  解法：
    两边都 uses 这个叶子单元（它不 uses 任何窗口单元）。
    uElWind 在切换到某个元素时把自己注册进来；
    uSMMain 从这里取上下文去执行真正的命令。

  约定：
    · 注册是可选的 —— 没有元素窗口时 Active* 全部返回 nil / 0 / False，
      调用方必须处理这种情况并给出明确提示，不许假装成功。
    · 不持有对象的生命周期（不 Free 任何东西），只存裸指针。
    · 只在 UI 线程用。
}

interface

uses
  Classes, SysUtils, Forms, smcollection;

type
  { 执行一条格式/编辑命令。签名与 smelwindfmt.ElWindFmtRun 一致，
    所以 uElWind 可以直接把 @ElWindFmtRun 注册进来。
    返回 True = 命令被处理；False = 命令未知或当前控件不支持。 }
  TSMFmtRunner = function(AForm: TForm; AColl: TSMCollection;
    ASlot: Integer; const ACommand: string): Boolean;

{ 由 uElWind 在显示元素时调用。ARunner 可以为 nil。 }
procedure PublishActive(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  ARunner: TSMFmtRunner);

{ 元素窗口关闭 / 集合关闭时调用。 }
procedure ClearActive;

function ActiveForm: TForm;
function ActiveColl: TSMCollection;
function ActiveSlot: Integer;

{ 有可用的「集合 + 有效槽位」。uSMMain 的元素级 handler 应先查这个。 }
function HasActiveContext: Boolean;

{ 有可用的格式命令执行器。 }
function HasFmtRunner: Boolean;

{ 跑一条格式命令。没有上下文/没有执行器时返回 False（不弹框、不抛异常），
  由调用方决定怎么提示用户。 }
function RunFormatCommand(const ACommand: string): Boolean;

{ 便于日志与自检。 }
function ActiveContextText: string;

implementation

var
  GCtxForm: TForm = nil;
  GCtxColl: TSMCollection = nil;
  GCtxSlot: Integer = 0;
  GCtxRunner: TSMFmtRunner = nil;

procedure PublishActive(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  ARunner: TSMFmtRunner);
begin
  GCtxForm := AForm;
  GCtxColl := AColl;
  GCtxSlot := ASlot;
  GCtxRunner := ARunner;
end;

procedure ClearActive;
begin
  GCtxForm := nil;
  GCtxColl := nil;
  GCtxSlot := 0;
  GCtxRunner := nil;
end;

function ActiveForm: TForm;
begin
  Result := GCtxForm;
end;

function ActiveColl: TSMCollection;
begin
  Result := GCtxColl;
end;

function ActiveSlot: Integer;
begin
  if GCtxSlot < 1 then
    Result := 0
  else
    Result := GCtxSlot;
end;

function HasActiveContext: Boolean;
begin
  Result := (GCtxColl <> nil) and (GCtxSlot >= 1);
end;

function HasFmtRunner: Boolean;
begin
  Result := Assigned(GCtxRunner);
end;

function RunFormatCommand(const ACommand: string): Boolean;
begin
  Result := False;
  if not Assigned(GCtxRunner) then
    Exit;
  if not HasActiveContext then
    Exit;
  Result := GCtxRunner(GCtxForm, GCtxColl, GCtxSlot, ACommand);
end;

function ActiveContextText: string;
begin
  if not HasActiveContext then
    Exit('no active element context');
  Result := Format('slot=%d coll=%s fmt-runner=%s',
    [GCtxSlot,
     GCtxColl.Root,
     BoolToStr(Assigned(GCtxRunner), 'yes', 'no')]);
end;

initialization
  ClearActive;

finalization
  ClearActive;

end.
