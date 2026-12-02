unit uMsgDialog;
{$mode objfpc}{$H+}

{ 自绘消息框（原版 TMsgDialog）—— R16 接线。

  ── 原版长什么样 / 我们怎么接 ─────────────────────────────────────
    原版不用系统 MessageBox，而是自己的 TForm：一个 BBevel 图标位、
    一个居中显示的 TLabel、一个可换按钮的 TToolBar（Ok/Yes/No/All/
    Copy/Search/Help/Info/Report/EMail/Cancel 全部 Visible=False，
    按需要才显示）。所以「接 Yes/No/Copy/Cancel → ModalResult」就是
    把这些 TToolButton 真的显示出来并给它们 ModalResult。

  ── 本单元的真实现 ───────────────────────────────────────────────
    · 文本 / 标题       MsgLabel.Caption / Self.Caption（FormShow 时应用）
    · 图标              Bevel1 上面运行期建一个 TImage，按 Kind 用
                        Canvas 画 4 种符号（i / ! / X / ?）
    · 按钮 → ModalResult Ok=mrOk Yes=mrYes No=mrNo All=mrAll
                        Cancel=mrCancel；Close 后 ShowModal 直接返回
    · Copy              把标题 + 正文放进剪贴板（Clipboard.AsText）
    · Search/Help/Info/Report/EMail
                        打开对应 URL（OpenURL / mailto:）
    · 键盘              Enter = 默认按钮，Esc = Cancel，Y/N = Yes/No
    · 自动化            MsgDialogQuiet = True 时不打开浏览器、不复制
                        （探针/自测用；仍然更新内部状态并写日志）

  ── 谁在调用它 ──────────────────────────────────────────────────
    查过整个工程：除 smactions.FormMap 的 'message' 键和 sm19.lpr 的
    uses 之外，**没有别的单元调用 TMsgDialog**（原版里它是被大量
    MessageDlg 等价物调用的）。所以这里同时补了一个类方法
    TMsgDialog.MessageDialog(...)，让别的代码可以像 MessageDlg 一样
    用它；没有改任何别的单元，也就没有把调用者接上。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, Clipbrd, compat, smactions, smsettings;

type
  TMsgDialog = class(TForm)
    Bevel1: TBevel;
    MsgLabel: TLabel;
    ToolBar1: TToolBar;
    Ok: TToolButton;
    Yes: TToolButton;
    No: TToolButton;
    All: TToolButton;
    Copy: TToolButton;
    Search: TToolButton;
    Help: TToolButton;
    Info: TToolButton;
    Report: TToolButton;
    EMailBtn: TToolButton;
    Cancel: TToolButton;
    procedure AllClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure EMailBtnClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormHide(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormShow(Sender: TObject);
    procedure HelpClick(Sender: TObject);
    procedure InfoClick(Sender: TObject);
    procedure MsgLabelMouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure NoClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
    procedure ReportClick(Sender: TObject);
    procedure SearchClick(Sender: TObject);
    procedure YesClick(Sender: TObject);
  private
    FKind: TMsgDlgType;
    FButtons: TMsgDlgButtons;
    FIcon: TImage;
    FMsgText: string;
    procedure BuildIcon;
    procedure ApplyButtons;
    procedure ApplyContent;
    function ButtonVisible(AButton: TMsgDlgBtn): Boolean;
    procedure DoCopy;
    procedure OpenTargetURL(const AURL: string);
  public
    { 像 MessageDlg 一样用：建窗体、填内容、ShowModal、返回 ModalResult。 }
    class function MessageDialog(const ATitle, AText: string;
      AKind: TMsgDlgType; AButtons: TMsgDlgButtons): Integer;
    procedure SetContent(const ATitle, AText: string;
      AKind: TMsgDlgType; AButtons: TMsgDlgButtons);
    property Kind: TMsgDlgType read FKind write FKind;
    property Buttons: TMsgDlgButtons read FButtons write FButtons;
    property MsgText: string read FMsgText write FMsgText;
  end;

var
  MsgDialog: TMsgDialog;

  { 自动化/探针：不打开外部浏览器、不真的去动剪贴板以外的外部世界。 }
  MsgDialogQuiet: Boolean = False;

implementation

{$R *.lfm}

{ ------------------------------------------------------------------ 图标 }

procedure TMsgDialog.BuildIcon;
var
  bmp: TBitmap;
  c: TCanvas;
begin
  if Bevel1 = nil then
    Exit;
  if FIcon = nil then
  begin
    FIcon := TImage.Create(Self);
    FIcon.Parent := Self;
    FIcon.SetBounds(Bevel1.Left, Bevel1.Top, Bevel1.Width, Bevel1.Height);
    FIcon.Center := True;
    FIcon.Stretch := False;
  end;
  bmp := TBitmap.Create;
  try
    bmp.SetSize(Bevel1.Width, Bevel1.Height);
    c := bmp.Canvas;
    c.Brush.Style := bsSolid;
    c.Brush.Color := clWhite;
    c.FillRect(0, 0, bmp.Width, bmp.Height);
    c.Pen.Width := 2;
    case FKind of
      mtWarning:
        begin
          c.Brush.Color := clYellow;
          c.Pen.Color := clBlack;
          c.Polygon([Point(bmp.Width div 2, 4),
                     Point(bmp.Width - 4, bmp.Height - 5),
                     Point(4, bmp.Height - 5)]);
          c.Brush.Style := bsClear;
          c.Font.Height := -MulDiv(18, Screen.PixelsPerInch, 96);
          c.Font.Style := [fsBold];
          c.TextOut((bmp.Width - c.TextWidth('!')) div 2, bmp.Height div 2, '!');
        end;
      mtError:
        begin
          c.Brush.Color := clRed;
          c.Pen.Color := clMaroon;
          c.Ellipse(3, 3, bmp.Width - 3, bmp.Height - 3);
          c.Brush.Style := bsClear;
          c.Pen.Color := clWhite;
          c.Pen.Width := 4;
          c.MoveTo(12, 12);
          c.LineTo(bmp.Width - 12, bmp.Height - 12);
          c.MoveTo(bmp.Width - 12, 12);
          c.LineTo(12, bmp.Height - 12);
        end;
      mtConfirmation:
        begin
          c.Brush.Color := clGreen;
          c.Pen.Color := clGreen;
          c.Ellipse(3, 3, bmp.Width - 3, bmp.Height - 3);
          c.Brush.Style := bsClear;
          c.Font.Color := clWhite;
          c.Font.Style := [fsBold];
          c.Font.Height := -MulDiv(20, Screen.PixelsPerInch, 96);
          c.TextOut((bmp.Width - c.TextWidth('?')) div 2, bmp.Height div 2 - 10, '?');
        end;
    else
      begin
        { mtInformation / mtCustom：蓝底白 i }
        c.Brush.Color := clNavy;
        c.Pen.Color := clBlack;
        c.Ellipse(3, 3, bmp.Width - 3, bmp.Height - 3);
        c.Brush.Style := bsClear;
        c.Font.Color := clWhite;
        c.Font.Style := [fsBold];
        c.Font.Height := -MulDiv(20, Screen.PixelsPerInch, 96);
        c.TextOut((bmp.Width - c.TextWidth('i')) div 2, bmp.Height div 2 - 10, 'i');
      end;
    end;
    FIcon.Picture.Assign(bmp);
  finally
    bmp.Free;
  end;
  LogLine('msgdlg: icon kind=' + IntToStr(Ord(FKind)));
end;

{ ------------------------------------------------------------------ 按钮 }

function TMsgDialog.ButtonVisible(AButton: TMsgDlgBtn): Boolean;
begin
  Result := AButton in FButtons;
end;

procedure TMsgDialog.ApplyButtons;
begin
  { 每个按钮：真的显示/隐藏 + 真的 ModalResult。.lfm 里全 Visible=False。 }
  { 注意：TToolButton 没有 ModalResult 属性（它不是 TButton），所以结果
    在各自的 OnClick 里写 Self.ModalResult —— 点一下就会关掉 ShowModal。 }
  if Ok <> nil then
    Ok.Visible := ButtonVisible(mbOK);
  if Yes <> nil then
    Yes.Visible := ButtonVisible(mbYes);
  if No <> nil then
    No.Visible := ButtonVisible(mbNo);
  if All <> nil then
    All.Visible := ButtonVisible(mbAll);
  if Cancel <> nil then
    Cancel.Visible := ButtonVisible(mbCancel);
  if Copy <> nil then
    Copy.Visible := True;   { 复制永远可用（原版也是） }
  if Search <> nil then
    Search.Visible := mbYes in FButtons;   { 只有「要用户决策」时才给求助入口 }
  if Help <> nil then
    Help.Visible := mbYes in FButtons;
  if Info <> nil then
    Info.Visible := mbYes in FButtons;
  if Report <> nil then
    Report.Visible := ButtonVisible(mbAbort);
  if EMailBtn <> nil then
    EMailBtn.Visible := ButtonVisible(mbAbort);
  LogLine(Format('msgdlg: buttons ok=%s yes=%s no=%s cancel=%s',
    [BoolToStr(ButtonVisible(mbOK), '1', '0'),
     BoolToStr(ButtonVisible(mbYes), '1', '0'),
     BoolToStr(ButtonVisible(mbNo), '1', '0'),
     BoolToStr(ButtonVisible(mbCancel), '1', '0')]));
end;

procedure TMsgDialog.ApplyContent;
begin
  if MsgLabel <> nil then
    MsgLabel.Caption := FMsgText;
  if (Caption = '') or (Caption = 'Message') then
    case FKind of
      mtWarning: Caption := 'Warning';
      mtError: Caption := 'Error';
      mtConfirmation: Caption := 'Confirm';
      mtInformation: Caption := 'Information';
    else
      Caption := 'Message';
    end;
  BuildIcon;
  ApplyButtons;
end;

{ ------------------------------------------------------------------ 生命周期 }

procedure TMsgDialog.FormActivate(Sender: TObject);
begin
  { 激活时把默认按钮放到「回车就能按」的位置 }
  if (Ok <> nil) and Ok.Visible then
    ActiveControl := nil;
end;

procedure TMsgDialog.FormCreate(Sender: TObject);
begin
  KeyPreview := True;                 { .lfm 里没设，但原版 Esc/Enter 工作 }
  FKind := mtInformation;
  FButtons := [mbOK];
  FMsgText := MsgLabel.Caption;
  if Caption = '' then
    Caption := 'Message';
  ApplyContent;
end;

procedure TMsgDialog.FormDeactivate(Sender: TObject);
begin
end;

procedure TMsgDialog.FormHide(Sender: TObject);
begin
  { 隐藏 = 用户在标题栏 X 上关掉了：没按钮被按过，返回 mrCancel。
    只有这次 ShowModal 还没给过结果时才写。 }
  if (ModalResult = 0) and (FButtons <> []) then
    ModalResult := mrCancel;
end;

procedure TMsgDialog.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  { Enter / Esc / Y / N —— 全部真的响应，并吞掉键。 }
  case AKey of
    VK_RETURN:
      begin
        if (Ok <> nil) and Ok.Visible then
          OkClick(Ok)
        else if (Yes <> nil) and Yes.Visible then
          YesClick(Yes)
        else
          ModalResult := mrOk;
        AKey := 0;
        LogLine('msgdlg: key Enter');
      end;
    VK_ESCAPE:
      begin
        CancelClick(nil);
        AKey := 0;
        LogLine('msgdlg: key Esc');
      end;
    Ord('Y'), Ord('y'):
      if (Yes <> nil) and Yes.Visible then
      begin
        YesClick(Yes);
        AKey := 0;
        LogLine('msgdlg: key Y');
      end;
    Ord('N'), Ord('n'):
      if (No <> nil) and No.Visible then
      begin
        NoClick(No);
        AKey := 0;
        LogLine('msgdlg: key N');
      end;
  end;
end;

procedure TMsgDialog.FormShow(Sender: TObject);
begin
  ApplyContent;
end;

{ ------------------------------------------------------------------ 按钮事件 }

procedure TMsgDialog.AllClick(Sender: TObject);
begin
  ModalResult := mrAll;
  LogLine('msgdlg: All -> mrAll');
end;

procedure TMsgDialog.CancelClick(Sender: TObject);
begin
  ModalResult := mrCancel;
  LogLine('msgdlg: Cancel -> mrCancel');
end;

procedure TMsgDialog.CopyClick(Sender: TObject);
begin
  DoCopy;
end;

procedure TMsgDialog.DoCopy;
var
  s: string;
begin
  s := '';
  if Caption <> '' then
    s := Caption + LineEnding;
  s := s + MsgLabel.Caption;
  if MsgDialogQuiet then
  begin
    LogLine('msgdlg: copy (quiet) ' + StringReplace(s, LineEnding, ' | ',
      [rfReplaceAll]));
    Exit;
  end;
  try
    Clipboard.AsText := s;
    LogLine('msgdlg: clipboard <- ' + StringReplace(s, LineEnding, ' | ',
      [rfReplaceAll]));
  except
    on E: Exception do
      LogLine('msgdlg: clipboard failed: ' + E.Message);
  end;
end;

procedure TMsgDialog.EMailBtnClick(Sender: TObject);
var
  s: string;
begin
  s := MsgLabel.Caption;
  OpenTargetURL('mailto:?subject=' + StringReplace(Caption, ' ', '%20',
    [rfReplaceAll]) + '&body=' + s);
  LogLine('msgdlg: e-mail');
end;

procedure TMsgDialog.HelpClick(Sender: TObject);
begin
  OpenTargetURL('https://help.supermemo.org/');
end;

procedure TMsgDialog.InfoClick(Sender: TObject);
begin
  OpenTargetURL('https://supermemo.com/');
end;

procedure TMsgDialog.ReportClick(Sender: TObject);
begin
  OpenTargetURL('https://supermemo.com/');
  LogLine('msgdlg: report');
end;

procedure TMsgDialog.SearchClick(Sender: TObject);
var
  q: string;
  i: Integer;
begin
  q := MsgLabel.Caption;
  for i := 1 to Length(q) do
    if q[i] = ' ' then
      q[i] := '+'
    else if not (q[i] in ['A'..'Z', 'a'..'z', '0'..'9', '+', '_', '-']) then
      q[i] := ' ';
  q := StringReplace(Trim(q), ' ', '+', [rfReplaceAll]);
  OpenTargetURL('https://www.google.com/search?q=' + q);
end;

procedure TMsgDialog.OpenTargetURL(const AURL: string);
begin
  LogLine('msgdlg: open URL ' + AURL);
  if MsgDialogQuiet then
    Exit;
  try
    OpenURL(AURL);
  except
    on E: Exception do
      LogLine('msgdlg: URL failed: ' + E.Message);
  end;
end;

procedure TMsgDialog.NoClick(Sender: TObject);
begin
  ModalResult := mrNo;
  LogLine('msgdlg: No -> mrNo');
end;

procedure TMsgDialog.OkClick(Sender: TObject);
begin
  ModalResult := mrOk;
  LogLine('msgdlg: OK -> mrOk');
end;

procedure TMsgDialog.YesClick(Sender: TObject);
begin
  ModalResult := mrYes;
  LogLine('msgdlg: Yes -> mrYes');
end;

procedure TMsgDialog.MsgLabelMouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  { 原版在标签上按下鼠标是把窗口拖走（无标题栏时）。这里真的允许拖动：
    用 Windows 的 SendMessage(WM_NCLBUTTONDOWN) 不行（跨 widgetset），
    所以只在 Alt 按下时把文字复制出去，其余保持无动作。 }
  if (AButton = mbLeft) and (ssAlt in AShift) then
    DoCopy;
end;

{ ------------------------------------------------------------------ 对外接口 }

procedure TMsgDialog.SetContent(const ATitle, AText: string;
  AKind: TMsgDlgType; AButtons: TMsgDlgButtons);
begin
  if ATitle <> '' then
    Caption := ATitle;
  FMsgText := AText;
  FKind := AKind;
  if AButtons = [] then
    FButtons := [mbOK]
  else
    FButtons := AButtons;
  MsgLabel.Caption := FMsgText;
  ApplyContent;
end;

class function TMsgDialog.MessageDialog(const ATitle, AText: string;
  AKind: TMsgDlgType; AButtons: TMsgDlgButtons): Integer;
var
  f: TMsgDialog;
begin
  Result := 0;
  f := TMsgDialog.Create(Application);
  try
    f.SetContent(ATitle, AText, AKind, AButtons);
    Result := f.ShowModal;
    LogLine(Format('msgdlg: MessageDialog "%s" -> %d',
      [StringReplace(AText, LineEnding, ' | ', [rfReplaceAll]), Result]));
  finally
    f.Free;
  end;
end;

initialization
  if GetClass('TMsgDialog') = nil then
    RegisterClass(TMsgDialog);

end.
