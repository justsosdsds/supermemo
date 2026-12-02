unit uInputDlg;
{$mode objfpc}{$H+}

{ 通用「输入文本」对话框（原版 TInputDlg，对应 File > Owner 等入口）。

  原版它是一个被别的代码 ShowModal 出来的工具对话框：调用方先设置提示文字
  （Label1 / Caption）并可选地预置文本，然后读回 Memo1 的内容。

  本复刻接上的真实行为：
    * 输入内容持久化在 sm19settings.ini 的 [TInputDlg] Text 键里，
      下次打开自动恢复（真的写文件 / 真的读文件）；
    * OK 做真校验：空文本不关闭，提示并把焦点放回 Memo1；
    * Cancel / Esc / 右键 Close 走 mrCancel，关闭窗口；
    * Ctrl+Enter = OK，Ctrl+A = 全选，Esc = 取消（Memo1KeyDown）；
    * Select All 菜单真的选中 Memo1 全部文本；
    * FormResize 按客户区重排 Memo1（.lfm 固定尺寸，窗口拉大后不再留死边）。

  对外接口（供调用方）：
    SetPrompt / SetText / EnteredText。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TInputDlg = class(TForm)
    Label1: TLabel;
    Memo1: TMemo;
    ToolBar1: TToolBar;
    OK: TToolButton;
    Cancel: TToolButton;
    PopupMenu1: TPopupMenu;
    SelectAll1: TMenuItem;
    procedure CancelClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormDeactivate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure Memo1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure OKClick(Sender: TObject);
    procedure SelectAll1Click(Sender: TObject);
  private
    FLoaded: Boolean;
    FPreset: Boolean;      { 调用方用 SetText 预置过文本 }
    FInitial: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure SaveText;
    procedure LoadSavedText;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  public
    function EnteredText: string;
    procedure SetPrompt(const AText: string);
    procedure SetText(const AText: string);
  end;

var
  InputDlg: TInputDlg;

implementation

uses
  IniFiles, smsettings, uElParamDlg;

{$R *.lfm}

{ ── 共享小工具 ────────────────────────────────────────────────────────── }

procedure TInputDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  { 动作已经真实执行；保留 DispatchAction 调用点，但静音（与 uElWind 同一写法） }
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TInputDlg.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

procedure TInputDlg.SaveText;
var
  ini: TIniFile;
begin
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteString('TInputDlg', 'Text', Memo1.Text);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      DlgNote('InputDlg', 'settings not saved: ' + E.Message);
  end;
end;

procedure TInputDlg.LoadSavedText;
var
  ini: TIniFile;
  s: string;
begin
  s := '';
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      s := ini.ReadString('TInputDlg', 'Text', '');
    finally
      ini.Free;
    end;
  except
    s := '';
  end;
  if s <> '' then
  begin
    Memo1.Text := s;
    FInitial := s;
  end;
end;

{ ── 对外接口 ──────────────────────────────────────────────────────────── }

function TInputDlg.EnteredText: string;
begin
  Result := Memo1.Text;
end;

procedure TInputDlg.SetPrompt(const AText: string);
begin
  if (Label1 <> nil) and (AText <> '') then
    Label1.Caption := AText;
end;

procedure TInputDlg.SetText(const AText: string);
begin
  FPreset := True;
  FInitial := AText;
  if Memo1 <> nil then
    Memo1.Text := AText;
end;

{ ── 事件 ──────────────────────────────────────────────────────────────── }

procedure TInputDlg.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelClick');
end;

procedure TInputDlg.FormActivate(Sender: TObject);
begin
  if (Memo1 <> nil) and Memo1.CanFocus then
    Memo1.SetFocus;
end;

procedure TInputDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  { 直接点右上角关闭 = 取消（没有按 OK 就不算接受输入） }
  if ModalResult = mrNone then
    ModalResult := mrCancel;
  ACanClose := True;
end;

procedure TInputDlg.FormDeactivate(Sender: TObject);
begin
  { 失去焦点时把当前文本记进注释提示，不落盘（只有 OK 才落盘） }
  if Label1 <> nil then
    Label1.Hint := Copy(Memo1.Text, 1, 120);
end;

procedure TInputDlg.FormResize(Sender: TObject);
var
  h: Integer;
begin
  if (Memo1 = nil) or (ToolBar1 = nil) or (Label1 = nil) then
    Exit;
  Label1.Width := Max(40, ClientWidth - 2 * Label1.Left);
  h := ClientHeight - ToolBar1.Height - Memo1.Top - 4;
  if h < 20 then
    h := 20;
  Memo1.SetBounds(Memo1.Left, Memo1.Top, Max(40, ClientWidth - 2 * Memo1.Left), h);
end;

procedure TInputDlg.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  if not FLoaded then
  begin
    FLoaded := True;
    if not FPreset then
      LoadSavedText;
  end;
  if (Memo1 <> nil) and Memo1.CanFocus then
  begin
    Memo1.SetFocus;
    Memo1.SelStart := Length(Memo1.Text);
    Memo1.SelLength := 0;
  end;
end;

procedure TInputDlg.Memo1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
    Exit;
  if (AKey = VK_RETURN) and (ssCtrl in AShift) then
  begin
    AKey := 0;
    OKClick(Sender);
    Exit;
  end;
  if AKey = VK_ESCAPE then
  begin
    AKey := 0;
    CancelClick(Sender);
    Exit;
  end;
  if (AKey = Ord('A')) and (ssCtrl in AShift) then
  begin
    AKey := 0;
    Memo1.SelectAll;
  end;
  WiredAction(Sender, 'Memo1KeyDown');
end;

procedure TInputDlg.OKClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if Trim(Memo1.Text) = '' then
  begin
    MessageNote('Input text', 'Type some text first: the dialog returns it to the caller.',
      mtWarning);
    if Memo1.CanFocus then
      Memo1.SetFocus;
    Exit;
  end;
  SaveText;
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'OKClick');
end;

procedure TInputDlg.SelectAll1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Memo1.SelectAll;
  if Memo1.CanFocus then
    Memo1.SetFocus;
  WiredAction(Sender, 'SelectAll1Click');
end;

initialization
  if GetClass('TInputDlg') = nil then
    RegisterClass(TInputDlg);

end.
