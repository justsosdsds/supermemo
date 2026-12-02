unit uSpellDlg;
{$mode objfpc}{$H+}

{ 拼写检查对话框（原版 TSpellDlg，"Spelling"）。

  .lfm 的控件：ErrorEdit（词典里没有的词）、ReplaceEdit（替换成）、
  lbSuggestions（建议列表）、Ignore / Change / Cancel。

  本复刻没有 Hunspell / 词典文件（集合里连 Spelling 注册表族都不存在，见
  EXTEST / ABC 的 registry 目录），所以「查词 / 生成建议」这一步没有数据源，
  lbSuggestions 由调用方填或保持空 —— **不伪造建议**。

  接上的真实行为（对话框本身的语义，与调用方解耦）：
    * lbSuggestionsClick：把选中的建议真填进 ReplaceEdit；
    * Change：ReplaceEdit 为空则提示并聚焦、不关闭；否则返回 mrOk
      （由调用方拿 ErrorEdit / ReplaceEdit 做替换）；
    * Ignore：返回 mrIgnore（调用方跳过这个词）；
    * Cancel：Kind=bkCancel，由 LCL 给 mrCancel。

  说明：真正的拼写检查循环（逐个词查词典、生成候选）要等词典格式解开，
  这里不假装做了。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TSpellDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    ErrorEdit: TEdit;
    lbSuggestions: TListBox;
    ReplaceEdit: TEdit;
    Ignore: TBitBtn;
    Change: TBitBtn;
    Cancel: TBitBtn;
    procedure ChangeClick(Sender: TObject);
    procedure IgnoreClick(Sender: TObject);
    procedure lbSuggestionsClick(Sender: TObject);
  private
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    { 调用方入口：交给对话框一个待查词（建议列表由调用方填） }
    procedure SetWord(const AWord: string);
    function Replacement: string;
  end;

var
  SpellDlg: TSpellDlg;

implementation

uses
  smsettings, uElParamDlg;

{$R *.lfm}

procedure TSpellDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TSpellDlg.SetWord(const AWord: string);
begin
  if ErrorEdit <> nil then
    ErrorEdit.Text := AWord;
  if ReplaceEdit <> nil then
    ReplaceEdit.Text := AWord;
end;

function TSpellDlg.Replacement: string;
begin
  Result := ReplaceEdit.Text;
end;

procedure TSpellDlg.lbSuggestionsClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if (lbSuggestions.ItemIndex >= 0) and (lbSuggestions.ItemIndex < lbSuggestions.Items.Count) then
    ReplaceEdit.Text := lbSuggestions.Items[lbSuggestions.ItemIndex];
  WiredAction(Sender, 'lbSuggestionsClick');
end;

procedure TSpellDlg.ChangeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if Trim(ReplaceEdit.Text) = '' then
  begin
    DlgNote('Spelling', 'empty replacement refused for "' + ErrorEdit.Text + '"');
    if not SMDlgSilent then
      MessageDlg('Spelling', 'Type or pick a replacement word first.', mtWarning, [mbOK], 0);
    if ReplaceEdit.CanFocus then
      ReplaceEdit.SetFocus;
    Exit;
  end;
  DlgNote('Spelling', '"' + ErrorEdit.Text + '" -> "' + ReplaceEdit.Text + '"');
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'ChangeClick');
end;

procedure TSpellDlg.IgnoreClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  DlgNote('Spelling', 'ignored "' + ErrorEdit.Text + '"');
  ModalResult := mrIgnore;
  Close;
  WiredAction(Sender, 'IgnoreClick');
end;

initialization
  if GetClass('TSpellDlg') = nil then
    RegisterClass(TSpellDlg);

end.
