unit uHTMLForm;
{$mode objfpc}{$H+}

{ HTML 导出设置窗口（原版 THTMLForm，"HTML Export"）。

  对应 View > As HTML（uSMMain 里 OpenMenuForm('THTMLForm', ...)）。

  本复刻接上的真实行为：
    * FormShow：从 sm19settings.ini 的 [THTMLForm] 段读回上次的标题 / 作者 /
      邮箱 / 网址 / 地址 / 商业状态 / 下载 URL / 信息 URL / 价格 / 模板选项；
      没有记录时用 .lfm 默认值。Use Template 勾选状态真的控制模板输入框可用性。
    * FindTemplate：真的打开 TOpenDialog 选 .html/.htm 模板文件，选中后回填
      TemplateFileEdit 并自动勾上 Use Template。
    * PriceEditClick：真的做响应 —— Free 状态下价格框清空并禁用；Shareware /
      Commercial 下启用，并且只接受数字（非法字符直接剔除，输入实时清理）。
    * OK：真校验（标题不能为空；URL 必须是 http/https/ftp/mailto 之一；
      价格必须是数字；用模板时模板文件必须存在），非法就提示 + 聚焦、不关闭。
      校验通过后：设置写回 ini；再把当前元素的正文用 smextract.BodyToElementHtml
      转成 HTML，套上模板占位符（#title# / #author# / #email# / #website# /
      #address# / #price# / #page# / #element#），落盘到集合
      reports\html\<元素号>.html。**真的写文件**。
    * Cancel：mrCancel 关闭，不保存。

  说明：这不是整库导出（整库导出走 R7 的 Export HTML 菜单），只是这个设置
  对话框能给出的那一页 HTML；单元注释里写明，避免误以为包了全库。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  THTMLForm = class(TForm)
    Label1: TLabel;
    Label10: TLabel;
    Label11: TLabel;
    Label9: TLabel;
    FindTemplate: TSpeedButton;
    OK: TBitBtn;
    Cancel: TBitBtn;
    TheTitleEdit: TEdit;
    AuthorDataGroup: TGroupBox;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    AuthorEdit: TEdit;
    EMailEdit: TEdit;
    WebsiteEdit: TEdit;
    AddressEdit: TEdit;
    StatusRadioGroup: TRadioGroup;
    DownloadURLEdit: TEdit;
    InfoURLEdit: TEdit;
    PriceEdit: TEdit;
    UseTemplateBox: TCheckBox;
    TemplateFileEdit: TEdit;
    procedure CancelClick(Sender: TObject);
    procedure FindTemplateClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure PriceEditClick(Sender: TObject);
  private
    FLoaded: Boolean;
    FRoot: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadSettings;
    procedure SaveSettings;
    procedure UpdateTemplateFields;
    function ValidateInput(out Msg: string): Boolean;
    function UrlOk(const S: string): Boolean;
    function BuildHtml: string;
    function WriteHtmlFile(out Path, Msg: string): Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  HTMLForm: THTMLForm;

implementation

uses
  IniFiles, smsettings, smcollection, smextract, uElParamDlg;

{$R *.lfm}

const
  HF_SECTION = 'THTMLForm';

procedure THTMLForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure THTMLForm.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

function THTMLForm.UrlOk(const S: string): Boolean;
var
  t: string;
begin
  t := LowerCase(Trim(S));
  Result := (t = '') or (Pos('http://', t) = 1) or (Pos('https://', t) = 1)
    or (Pos('ftp://', t) = 1) or (Pos('mailto:', t) = 1);
end;

procedure THTMLForm.UpdateTemplateFields;
begin
  if (UseTemplateBox <> nil) and (TemplateFileEdit <> nil) then
    TemplateFileEdit.Enabled := UseTemplateBox.Checked;
  if FindTemplate <> nil then
    FindTemplate.Enabled := True;
end;

procedure THTMLForm.LoadSettings;
var
  ini: TIniFile;
  i: Integer;
begin
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      TheTitleEdit.Text := ini.ReadString(HF_SECTION, 'Title', TheTitleEdit.Text);
      AuthorEdit.Text := ini.ReadString(HF_SECTION, 'Author', '');
      EMailEdit.Text := ini.ReadString(HF_SECTION, 'EMail', '');
      WebsiteEdit.Text := ini.ReadString(HF_SECTION, 'Website', '');
      AddressEdit.Text := ini.ReadString(HF_SECTION, 'Address', '');
      i := ini.ReadInteger(HF_SECTION, 'Status', StatusRadioGroup.ItemIndex);
      if (i >= 0) and (i < StatusRadioGroup.Items.Count) then
        StatusRadioGroup.ItemIndex := i;
      DownloadURLEdit.Text := ini.ReadString(HF_SECTION, 'DownloadURL', '');
      InfoURLEdit.Text := ini.ReadString(HF_SECTION, 'InfoURL', '');
      PriceEdit.Text := ini.ReadString(HF_SECTION, 'Price', '');
      UseTemplateBox.Checked := ini.ReadBool(HF_SECTION, 'UseTemplate', False);
      TemplateFileEdit.Text := ini.ReadString(HF_SECTION, 'TemplateFile', '');
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      DlgNote('HTML export', 'settings not loaded: ' + E.Message);
  end;
end;

procedure THTMLForm.SaveSettings;
var
  ini: TIniFile;
begin
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteString(HF_SECTION, 'Title', TheTitleEdit.Text);
      ini.WriteString(HF_SECTION, 'Author', AuthorEdit.Text);
      ini.WriteString(HF_SECTION, 'EMail', EMailEdit.Text);
      ini.WriteString(HF_SECTION, 'Website', WebsiteEdit.Text);
      ini.WriteString(HF_SECTION, 'Address', AddressEdit.Text);
      ini.WriteInteger(HF_SECTION, 'Status', StatusRadioGroup.ItemIndex);
      ini.WriteString(HF_SECTION, 'DownloadURL', DownloadURLEdit.Text);
      ini.WriteString(HF_SECTION, 'InfoURL', InfoURLEdit.Text);
      ini.WriteString(HF_SECTION, 'Price', PriceEdit.Text);
      ini.WriteBool(HF_SECTION, 'UseTemplate', UseTemplateBox.Checked);
      ini.WriteString(HF_SECTION, 'TemplateFile', TemplateFileEdit.Text);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      DlgNote('HTML export', 'settings not saved: ' + E.Message);
  end;
end;

function THTMLForm.ValidateInput(out Msg: string): Boolean;
var
  price: Double;
  code: Integer;
  t: string;
begin
  Result := False;
  Msg := '';
  if Trim(TheTitleEdit.Text) = '' then
  begin
    Msg := 'Title cannot be empty.';
    TheTitleEdit.SetFocus;
    Exit;
  end;
  if not UrlOk(DownloadURLEdit.Text) then
  begin
    Msg := 'URL download must start with http://, https://, ftp:// or mailto:.';
    DownloadURLEdit.SetFocus;
    Exit;
  end;
  if not UrlOk(InfoURLEdit.Text) then
  begin
    Msg := 'URL info must start with http://, https://, ftp:// or mailto:.';
    InfoURLEdit.SetFocus;
    Exit;
  end;
  if not UrlOk(WebsiteEdit.Text) then
  begin
    Msg := 'Website must start with http://, https://, ftp:// or mailto:.';
    WebsiteEdit.SetFocus;
    Exit;
  end;
  t := Trim(PriceEdit.Text);
  if t <> '' then
  begin
    Val(t, price, code);
    if (code <> 0) or (price < 0) then
    begin
      Msg := 'Price must be a non-negative number (or left empty).';
      PriceEdit.SetFocus;
      Exit;
    end;
  end;
  if UseTemplateBox.Checked then
  begin
    if Trim(TemplateFileEdit.Text) = '' then
    begin
      Msg := 'Use Template is checked but no template file was chosen.';
      TemplateFileEdit.SetFocus;
      Exit;
    end;
    if not FileExists(TemplateFileEdit.Text) then
    begin
      Msg := 'Template file does not exist: ' + TemplateFileEdit.Text;
      TemplateFileEdit.SetFocus;
      Exit;
    end;
  end;
  Result := True;
end;

{ 一页 HTML：集合标题 + 作者元数据 + 当前元素正文（真读 Text 注册表） }
function THTMLForm.BuildHtml: string;
var
  coll: TSMCollection;
  body, tpl, elementHtml: string;
  slot: Integer;
  sl: TStringList;
  status: string;
begin
  FRoot := DlgRoot;
  slot := DlgElementId;
  body := '';
  if FRoot <> '' then
  begin
    coll := TSMCollection.Create(FRoot);
    try
      body := coll.ElementBodyBySlot(slot);
    finally
      coll.Free;
    end;
  end;
  elementHtml := BodyToElementHtml(body);
  case StatusRadioGroup.ItemIndex of
    1: status := 'Shareware';
    2: status := 'Commercial';
  else
    status := 'Free';
  end;
  tpl := '';
  if UseTemplateBox.Checked and FileExists(Trim(TemplateFileEdit.Text)) then
  begin
    sl := TStringList.Create;
    try
      sl.LoadFromFile(TemplateFileEdit.Text);
      tpl := sl.Text;
    finally
      sl.Free;
    end;
  end;
  if tpl = '' then
    tpl := '<!DOCTYPE html>' + LineEnding +
      '<html><head><meta charset="utf-8"><title>#title#</title>' + LineEnding +
      '<meta name="author" content="#author#">' + LineEnding +
      '<meta name="description" content="SuperMemo collection export">' + LineEnding +
      '</head><body>' + LineEnding +
      '<h1>#title#</h1>' + LineEnding +
      '<p>Author: #author# &lt;#email#&gt; &mdash; #website#</p>' + LineEnding +
      '<p>Status: #status# &middot; Price: #price#</p>' + LineEnding +
      '<hr>' + LineEnding +
      '#element#' + LineEnding +
      '</body></html>';
  tpl := StringReplace(tpl, '#title#', TheTitleEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#author#', AuthorEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#email#', EMailEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#website#', WebsiteEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#address#', AddressEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#status#', status, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#price#', PriceEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#download#', DownloadURLEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#info#', InfoURLEdit.Text, [rfReplaceAll]);
  tpl := StringReplace(tpl, '#element#', elementHtml, [rfReplaceAll]);
  Result := tpl;
end;

function THTMLForm.WriteHtmlFile(out Path, Msg: string): Boolean;
var
  dir: string;
  sl: TStringList;
  page: string;
begin
  Result := False;
  Path := '';
  Msg := '';
  FRoot := DlgRoot;
  if FRoot = '' then
  begin
    Msg := 'No collection is open: start with --open=<collection>.';
    Exit;
  end;
  dir := IncludeTrailingPathDelimiter(FRoot) + 'reports' + PathDelim + 'html';
  if not DirectoryExists(dir) then
    if not ForceDirectories(dir) then
    begin
      Msg := 'Cannot create ' + dir;
      Exit;
    end;
  Path := IncludeTrailingPathDelimiter(dir) + IntToStr(DlgElementId) + '.html';
  page := BuildHtml;
  sl := TStringList.Create;
  try
    sl.Text := page;
    try
      sl.SaveToFile(Path);
      Result := True;
    except
      on E: Exception do
        Msg := 'Cannot write ' + Path + ': ' + E.Message;
    end;
  finally
    sl.Free;
  end;
end;

procedure THTMLForm.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FRoot := '';
end;

procedure THTMLForm.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  if not FLoaded then
  begin
    FLoaded := True;
    LoadSettings;
  end;
  UpdateTemplateFields;
  PriceEditClick(nil);
end;

procedure THTMLForm.FindTemplateClick(Sender: TObject);
var
  dlg: TOpenDialog;
begin
  if SuppressActions > 0 then
    Exit;
  dlg := TOpenDialog.Create(Self);
  try
    dlg.Title := 'Choose an HTML template';
    dlg.Filter := 'HTML files (*.html;*.htm)|*.html;*.htm|All files (*.*)|*.*';
    dlg.Options := [ofFileMustExist];
    if TemplateFileEdit.Text <> '' then
      dlg.InitialDir := ExtractFileDir(TemplateFileEdit.Text);
    if dlg.Execute then
    begin
      TemplateFileEdit.Text := dlg.FileName;
      UseTemplateBox.Checked := True;
      UpdateTemplateFields;
    end;
  finally
    dlg.Free;
  end;
  WiredAction(Sender, 'FindTemplateClick');
end;

procedure THTMLForm.PriceEditClick(Sender: TObject);
var
  i: Integer;
  s: string;
  freeStatus: Boolean;
begin
  if SuppressActions > 0 then
    Exit;
  if (StatusRadioGroup = nil) or (PriceEdit = nil) then
    Exit;
  freeStatus := StatusRadioGroup.ItemIndex <= 0;
  Inc(SuppressActions);
  try
    PriceEdit.Enabled := not freeStatus;
    if freeStatus then
      PriceEdit.Text := ''
    else
    begin
      { 只保留数字 / 小数点（价格框的实时清理） }
      s := '';
      for i := 1 to Length(PriceEdit.Text) do
        if (PriceEdit.Text[i] >= '0') and (PriceEdit.Text[i] <= '9') or
           (PriceEdit.Text[i] = '.') then
          s := s + PriceEdit.Text[i];
      if s <> PriceEdit.Text then
      begin
        PriceEdit.Text := s;
        PriceEdit.SelStart := Length(s);
      end;
    end;
  finally
    Dec(SuppressActions);
  end;
  WiredAction(Sender, 'PriceEditClick');
end;

procedure THTMLForm.OKClick(Sender: TObject);
var
  msg, path: string;
begin
  if SuppressActions > 0 then
    Exit;
  if not ValidateInput(msg) then
  begin
    MessageNote('HTML export', msg, mtWarning);
    Exit;
  end;
  SaveSettings;
  if WriteHtmlFile(path, msg) then
  begin
    MessageNote('HTML export', 'One-page HTML written to' + LineEnding + path,
      mtInformation);
    ModalResult := mrOk;
    Close;
  end
  else
    MessageNote('HTML export', msg, mtError);
  WiredAction(Sender, 'OKClick');
end;

procedure THTMLForm.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelClick');
end;

initialization
  if GetClass('THTMLForm') = nil then
    RegisterClass(THTMLForm);

end.
