unit uTitleEdit;
{$mode objfpc}{$H+}

{ 元素标题编辑器（Stage D-1 接线）。

  原版这张小窗体是元素窗口 Ctrl+T / Edit : Title 用的「就地改标题」条：
  一个多行 Memo + 三个 SpeedButton（Save / Restore / Close）。

  本版真做的：
    · 打开时从**真实集合**读当前元素的标题（ElementInfo.dat 的 titleTextId ->
      registry\Text.*），没有元素上下文时退回集合根元素。
    · Save：调 smelementops.RenameElement 真正改写 registry（Text.* 的 .rtx/.mem/
      .lst/.ptr 四件套），并回读校验。
    · Restore：重新从磁盘读标题（不是内存里的副本），所以能撤销手工编辑。
    · Enter 保存 / Esc 直接关闭 / Ctrl+Z 还原（与原版 Hint 一致）。
    · 空标题、只有空白、与磁盘标题相同 —— 都不写盘，并给出明确状态。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TTitleEdit = class(TForm)
    TitleMemo: TMemo;
    ButtonPanel: TPanel;
    Save: TSpeedButton;
    CloseButton: TSpeedButton;
    RestoreTitle: TSpeedButton;
    procedure CloseButtonClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure RestoreTitleClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure TitleMemoChange(Sender: TObject);
    procedure TitleMemoKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    { 当前元素上下文：优先 smactivectx（元素窗口发布的活动元素），
      否则退回集合根元素。返回 False = 没有可用的集合。 }
    function ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
    { 从磁盘读某个元素的标题（不是内存副本）。 }
    function ReadDiskTitle(const ARoot: string; ASlot: Integer): string;
    procedure LoadFromDisk;
    procedure UpdateButtonState;
  private
    FRoot: string;
    FSlot: Integer;
    FSavedTitle: string;   { 磁盘上的标题（Restore 的基准） }
    FLoading: Boolean;
    FLastSaveOk: Boolean;
  public
    { 验证脚手架用：最近一次 Save 是否真的写进 registry。 }
    function SavedOk: Boolean;
    property ContextRoot: string read FRoot;
    property ContextSlot: Integer read FSlot;
  end;

var
  TitleEdit: TTitleEdit;

implementation

uses
  IniFiles, smsettings, smcollection, smelementops, smactivectx;

{$R *.lfm}

procedure TTitleEdit.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TTitleEdit.ResolveContext(out ARoot: string; out ASlot: Integer): Boolean;
var
  C: TSMCollection;
begin
  Result := False;
  ARoot := '';
  ASlot := 0;
  { 1. 元素窗口发布的活动元素 —— 这是 Ctrl+T 的真实场景 }
  if HasActiveContext then
  begin
    ARoot := ActiveColl.Root;
    ASlot := ActiveSlot;
    Exit(ARoot <> '');
  end;
  { 2. 退回：集合根元素 }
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

function TTitleEdit.ReadDiskTitle(const ARoot: string; ASlot: Integer): string;
var
  C: TSMCollection;
  els: TSMElements;
begin
  Result := '';
  if (ARoot = '') or (ASlot < 1) then
    Exit;
  C := TSMCollection.Create(ARoot);
  try
    if not C.Load then
      Exit;
    els := C.Elements;
    if ASlot > Length(els) then
      Exit;
    Result := C.ElementText(els[ASlot - 1].TitleId);
  finally
    C.Free;
  end;
end;

procedure TTitleEdit.UpdateButtonState;
begin
  { .lfm 里三个按钮默认都是可用的；真正的使能条件在这里：没有集合就没有保存目标，
    文本框被清空时也不允许保存。 }
  Save.Enabled := (FRoot <> '') and (FSlot >= 1) and (Trim(TitleMemo.Text) <> '');
  RestoreTitle.Enabled := (FRoot <> '') and (FSlot >= 1);
  CloseButton.Enabled := True;
end;

procedure TTitleEdit.LoadFromDisk;
begin
  FLoading := True;
  try
    FSavedTitle := ReadDiskTitle(FRoot, FSlot);
    TitleMemo.Text := FSavedTitle;
    TitleMemo.SelStart := Length(TitleMemo.Text);
  finally
    FLoading := False;
  end;
  UpdateButtonState;
  LogLine(Format('title: load slot=%d root=%s len=%d', [FSlot, FRoot, Length(FSavedTitle)]));
end;

procedure TTitleEdit.FormCreate(Sender: TObject);
var
  slot: Integer;
  root: string;
begin
  FLoading := True;
  try
    FSavedTitle := '';
    if ResolveContext(root, slot) then
    begin
      FRoot := root;
      FSlot := slot;
    end
    else
    begin
      FRoot := '';
      FSlot := 0;
    end;
    if FRoot = '' then
    begin
      TitleMemo.Text := '';
      TitleMemo.ReadOnly := True;
      TitleMemo.Hint := 'No element selected: open a collection and select an element first.';
    end
    else
      TitleMemo.ReadOnly := False;
  finally
    FLoading := False;
  end;
  LoadFromDisk;
  { .lfm 的 ClientHeight 只有 25，Memo 高度 24；保持原样（这是一个就地编辑条） }
end;

procedure TTitleEdit.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caHide;
end;

procedure TTitleEdit.TitleMemoChange(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TitleMemoChange');
    Exit;
  end;
  if FLoading then
    Exit;
  UpdateButtonState;
  WiredAction(Sender, 'TitleMemoChange');
end;

procedure TTitleEdit.TitleMemoKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'TitleMemoKeyDown');
    Exit;
  end;
  case AKey of
    VK_RETURN:
      begin
        if ssShift in AShift then
          Exit;                    { Shift+Enter = 换行（Memo 本来就要） }
        AKey := 0;
        SaveClick(Sender);
      end;
    VK_ESCAPE:
      begin
        AKey := 0;
        CloseButtonClick(Sender);
      end;
    Ord('Z'):
      if ssCtrl in AShift then
      begin
        AKey := 0;
        RestoreTitleClick(Sender);
      end;
  end;
  WiredAction(Sender, 'TitleMemoKeyDown');
end;

procedure TTitleEdit.SaveClick(Sender: TObject);
var
  C: TSMCollection;
  newTitle, msg: string;
  ok: Boolean;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;
  FLastSaveOk := False;
  newTitle := Trim(TitleMemo.Text);
  if FRoot = '' then
  begin
    MessageDlg('Edit title', 'No collection/element is open.' + LineEnding +
      'Open a collection and pick an element first.', mtWarning, [mbOK], 0);
    LogLine('title: save rejected (no context)');
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;
  if newTitle = '' then
  begin
    { 真校验：不允许把标题清空 —— 原版元素必须有标题（registry 里没有空标题成员） }
    MessageDlg('Edit title', 'The title cannot be empty.', mtWarning, [mbOK], 0);
    TitleMemo.SetFocus;
    LogLine('title: save rejected (empty)');
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;
  if newTitle = FSavedTitle then
  begin
    LogLine('title: save skipped (unchanged)');
    ModalResult := mrOk;
    WiredAction(Sender, 'SaveClick');
    Exit;
  end;

  ok := False;
  msg := '';
  C := TSMCollection.Create(FRoot);
  try
    if not C.Load then
      msg := 'collection could not be loaded'
    else
      ok := RenameElement(C, FSlot, newTitle, msg);
  finally
    C.Free;
  end;

  if ok then
  begin
    { 回读校验：真的从 registry 再读一遍，确认写进去了 }
    FSavedTitle := ReadDiskTitle(FRoot, FSlot);
    ok := FSavedTitle = newTitle;
    if not ok then
      msg := 'written title reads back as "' + FSavedTitle + '"';
  end;

  FLastSaveOk := ok;
  if ok then
  begin
    LogLine(Format('title: renamed slot=%d -> "%s"', [FSlot, FSavedTitle]));
    ModalResult := mrOk;
  end
  else
  begin
    LogLine('title: rename failed: ' + msg);
    MessageDlg('Edit title', 'Could not save the title:' + LineEnding + msg,
      mtError, [mbOK], 0);
    TitleMemo.SetFocus;
  end;
  UpdateButtonState;
  WiredAction(Sender, 'SaveClick');
end;

procedure TTitleEdit.RestoreTitleClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RestoreTitleClick');
    Exit;
  end;
  { 真实还原：重新从磁盘读（这样连"上次保存后又被别处改过"的情况也能处理） }
  if FRoot = '' then
  begin
    LogLine('title: restore rejected (no context)');
    WiredAction(Sender, 'RestoreTitleClick');
    Exit;
  end;
  LoadFromDisk;
  TitleMemo.SetFocus;
  WiredAction(Sender, 'RestoreTitleClick');
end;

procedure TTitleEdit.CloseButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloseButtonClick');
    Exit;
  end;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CloseButtonClick');
end;

function TTitleEdit.SavedOk: Boolean;
begin
  Result := FLastSaveOk;
end;

initialization
  if GetClass('TTitleEdit') = nil then
    RegisterClass(TTitleEdit);

end.
