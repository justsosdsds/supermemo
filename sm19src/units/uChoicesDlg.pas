unit uChoicesDlg;
{$mode objfpc}{$H+}

{ 通用「单项选择」工具对话框（原版 TChoicesDlg）。

  原版：调用方填 MessageLabel 和 RadioGroup1.Items，ShowModal 后读
  RadioGroup1.ItemIndex。本复刻接上的真实行为：

    * OK：真校验至少选中一项（未选时提示并聚焦，不关闭），
      然后把选中项记进 SelectedIndex / SelectedText 并返回 mrOk；
    * Cancel / Esc：mrCancel 关闭，选中项不变；
    * Copy：把提示文字和全部选项真的复制到剪贴板（Clipbrd）；
    * FormKeyDown：Enter = OK，Esc = Cancel，数字 1..9 = 选第 N 项；
    * FormShow：去掉 smsettings 造的占位控件并把焦点给 RadioGroup1；
    * FormCreate：保证 ItemIndex 合法（.lfm 里是 0）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TChoicesDlg = class(TForm)
    MessageLabel: TLabel;
    RadioGroup1: TRadioGroup;
    Cancel: TBitBtn;
    OK: TBitBtn;
    CopyBtn: TBitBtn;
    procedure CancelClick(Sender: TObject);
    procedure CopyBtnClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormShow(Sender: TObject);
    procedure OKClick(Sender: TObject);
  private
    FMessage: string;
    FSelected: Integer;
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    procedure SetMessage(const S: string);
    procedure AddChoice(const S: string);
    function SelectedIndex: Integer;
    function SelectedText: string;
  end;

var
  ChoicesDlg: TChoicesDlg;

implementation

uses
  Clipbrd, smsettings, uElParamDlg;

{$R *.lfm}

procedure TChoicesDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TChoicesDlg.SetMessage(const S: string);
begin
  FMessage := S;
  if MessageLabel <> nil then
    MessageLabel.Caption := S;
end;

procedure TChoicesDlg.AddChoice(const S: string);
begin
  if RadioGroup1 <> nil then
    RadioGroup1.Items.Add(S);
end;

function TChoicesDlg.SelectedIndex: Integer;
begin
  Result := FSelected;
end;

function TChoicesDlg.SelectedText: string;
begin
  if (RadioGroup1 <> nil) and (FSelected >= 0) and (FSelected < RadioGroup1.Items.Count) then
    Result := RadioGroup1.Items[FSelected]
  else
    Result := '';
end;

procedure TChoicesDlg.FormCreate(Sender: TObject);
begin
  FSelected := -1;
  if RadioGroup1 <> nil then
  begin
    if (RadioGroup1.ItemIndex < 0) and (RadioGroup1.Items.Count > 0) then
      RadioGroup1.ItemIndex := 0;
    RadioGroup1.Caption := RadioGroup1.Caption;
  end;
end;

procedure TChoicesDlg.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  if FMessage <> '' then
    MessageLabel.Caption := FMessage
  else
    FMessage := MessageLabel.Caption;
  if (RadioGroup1 <> nil) and RadioGroup1.CanFocus then
    RadioGroup1.SetFocus;
end;

procedure TChoicesDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caHide;
end;

procedure TChoicesDlg.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
var
  n: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if AKey = VK_RETURN then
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
  { 数字键 1..9 = 选第 N 项 }
  if (AKey >= Ord('1')) and (AKey <= Ord('9')) then
  begin
    n := AKey - Ord('1');
    if (RadioGroup1 <> nil) and (n < RadioGroup1.Items.Count) then
    begin
      RadioGroup1.ItemIndex := n;
      AKey := 0;
      Exit;
    end;
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TChoicesDlg.OKClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if (RadioGroup1 = nil) or (RadioGroup1.Items.Count = 0) then
  begin
    DlgNote('Choices', 'no item was filled in by the caller');
    if not SMDlgSilent then
      MessageDlg('Choices', 'This dialog has no items to choose from.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if RadioGroup1.ItemIndex < 0 then
  begin
    if not SMDlgSilent then
      MessageDlg('Choices', 'Select one of the options first.', mtWarning, [mbOK], 0);
    if RadioGroup1.CanFocus then
      RadioGroup1.SetFocus;
    Exit;
  end;
  FSelected := RadioGroup1.ItemIndex;
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'OKClick');
end;

procedure TChoicesDlg.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelClick');
end;

procedure TChoicesDlg.CopyBtnClick(Sender: TObject);
var
  sl: TStringList;
  i: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add(FMessage);
    if RadioGroup1 <> nil then
      for i := 0 to RadioGroup1.Items.Count - 1 do
        sl.Add(IntToStr(i + 1) + '. ' + RadioGroup1.Items[i]);
    Clipboard.AsText := sl.Text;
  finally
    sl.Free;
  end;
  WiredAction(Sender, 'CopyBtnClick');
end;

initialization
  if GetClass('TChoicesDlg') = nil then
    RegisterClass(TChoicesDlg);

end.
