unit uChecksDlg;
{$mode objfpc}{$H+}

{ 通用「多选」工具对话框（原版 TChecksDlg）。

  原版它是被别处 ShowModal 出来的：调用方先往 CheckListBox1 里填条目、
  给 MessageLabel 设提示，然后读回哪些条目被勾选。本复刻接上的真实行为：

    * OK：把当前勾选项收进 Checked 列表并返回 mrOk；
    * Cancel（Kind=bkCancel，无 OnClick，由 LCL 给 ModalResult）→ mrCancel；
    * Select All / Inv: Select All：真勾选 / 真反选 CheckListBox1 的全部条目；
    * Ctrl+A = 全选，Ctrl+I = 反选，Esc = 取消，Enter = OK（FormKeyDown）；
    * FormCreate 建立结果列表，FormShow 去掉 smsettings.PopulateForm 造的
      占位 Memo、显示提示文字并聚焦列表。

  对外接口（供调用方）：
    SetMessage / AddChoice / CheckedCount / CheckedItem / SelectedIndex。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TChecksDlg = class(TForm)
    MessageLabel: TLabel;
    Cancel: TBitBtn;
    OK: TBitBtn;
    CheckListBox1: TCheckListBox;
    PopupMenu1: TPopupMenu;
    MISelectAll: TMenuItem;
    InvSelectAll1: TMenuItem;
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormShow(Sender: TObject);
    procedure InvSelectAll1Click(Sender: TObject);
    procedure MISelectAllClick(Sender: TObject);
    procedure OKClick(Sender: TObject);
  private
    FChecked: TStringList;
    FMessage: string;
    FSelIndex: Integer;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure SetAllChecked(AValue: Boolean);
  public
    procedure SetMessage(const S: string);
    procedure AddChoice(const S: string; AChecked: Boolean = False);
    function CheckedCount: Integer;
    function CheckedItem(AIndex: Integer): string;
    property SelectedIndex: Integer read FSelIndex;
    property Checked: TStringList read FChecked;
  end;

var
  ChecksDlg: TChecksDlg;

implementation

uses
  smsettings, uElParamDlg;

{$R *.lfm}

procedure TChecksDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TChecksDlg.SetMessage(const S: string);
begin
  FMessage := S;
  if MessageLabel <> nil then
    MessageLabel.Caption := S;
end;

procedure TChecksDlg.AddChoice(const S: string; AChecked: Boolean);
var
  i: Integer;
begin
  if CheckListBox1 = nil then
    Exit;
  i := CheckListBox1.Items.Add(S);
  CheckListBox1.Checked[i] := AChecked;
end;

function TChecksDlg.CheckedCount: Integer;
begin
  if FChecked = nil then
    Result := 0
  else
    Result := FChecked.Count;
end;

function TChecksDlg.CheckedItem(AIndex: Integer): string;
begin
  if (FChecked = nil) or (AIndex < 0) or (AIndex >= FChecked.Count) then
    Result := ''
  else
    Result := FChecked[AIndex];
end;

procedure TChecksDlg.SetAllChecked(AValue: Boolean);
var
  i: Integer;
begin
  if CheckListBox1 = nil then
    Exit;
  Inc(SuppressActions);
  try
    for i := 0 to CheckListBox1.Items.Count - 1 do
      CheckListBox1.Checked[i] := AValue;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TChecksDlg.FormCreate(Sender: TObject);
begin
  FChecked := TStringList.Create;
  FSelIndex := -1;
end;

procedure TChecksDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  AAction := caHide;
end;

procedure TChecksDlg.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  if FMessage <> '' then
    MessageLabel.Caption := FMessage
  else
    FMessage := MessageLabel.Caption;
  if (CheckListBox1 <> nil) and (CheckListBox1.Items.Count > 0) and CheckListBox1.CanFocus then
    CheckListBox1.SetFocus;
end;

procedure TChecksDlg.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
    Exit;
  if (AKey = Ord('A')) and (ssCtrl in AShift) then
  begin
    AKey := 0;
    SetAllChecked(True);
    Exit;
  end;
  if (AKey = Ord('I')) and (ssCtrl in AShift) then
  begin
    AKey := 0;
    InvSelectAll1Click(Sender);
    Exit;
  end;
  if AKey = VK_RETURN then
  begin
    AKey := 0;
    OKClick(Sender);
    Exit;
  end;
  if AKey = VK_ESCAPE then
  begin
    AKey := 0;
    ModalResult := mrCancel;
    Close;
  end;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TChecksDlg.MISelectAllClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  SetAllChecked(True);
  WiredAction(Sender, 'MISelectAllClick');
end;

procedure TChecksDlg.InvSelectAll1Click(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  Inc(SuppressActions);
  try
    for i := 0 to CheckListBox1.Items.Count - 1 do
      CheckListBox1.Checked[i] := not CheckListBox1.Checked[i];
  finally
    Dec(SuppressActions);
  end;
  WiredAction(Sender, 'InvSelectAll1Click');
end;

procedure TChecksDlg.OKClick(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  FChecked.Clear;
  if CheckListBox1 <> nil then
  begin
    for i := 0 to CheckListBox1.Items.Count - 1 do
      if CheckListBox1.Checked[i] then
        FChecked.Add(CheckListBox1.Items[i]);
    if (CheckListBox1.SelCount > 0) then
      FSelIndex := CheckListBox1.ItemIndex;
  end;
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'OKClick');
end;

initialization
  if GetClass('TChecksDlg') = nil then
    RegisterClass(TChecksDlg);

end.
