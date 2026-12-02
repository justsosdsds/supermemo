unit uURLOpenDlg;
{$mode objfpc}{$H+}

{ 网页链接窗口（原版 TURLOpenDlg，"Web link available"）。

  .lfm 里的 Hint 说明原版列的是「Internet Explorer 里打开的网页」，勾选后
  Open 会把文章导入 SuperMemo、Close Selected 会关掉 IE 实例。

  本复刻没有 IE 桥接，所以列表换成两个**真实**来源：
    1. 当前元素正文里的 <a href="..."> 链接（正文来自 registry\Text 注册表，
       由 smcollection.ElementBodyBySlot 读取）；
    2. 集合根目录的 urls.txt（一行一个 URL，存在才读）。
  没有链接时列表为空并给出说明，不塞假数据。

  接上的真实行为：
    * Open：只对勾选且格式合法的 URL 调 LCLIntf.OpenURL 真打开（http/https/
      ftp/mailto）；一个都没勾或都不合法时提示，不关闭；打开后显示结果清单。
    * Select All：真的勾选全部条目。
    * Cancel：mrCancel 关闭。
    * FormActivate：把焦点放到列表上。
    * 原版的「导入正文 / 关闭 IE 实例」没有重建（没有 IE 桥接，也还没有
      网页正文导入这条路径），所以 Close Selected 按钮保持不接线且不假装。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TURLOpenDlg = class(TForm)
    ListBox1: TCheckListBox;
    Panel1: TPanel;
    OpenURLs: TButton;
    Cancel: TButton;
    SelectAll: TButton;
    CloseSelected: TButton;
    procedure CancelClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure OpenURLsClick(Sender: TObject);
    procedure SelectAllClick(Sender: TObject);
  private
    FLoaded: Boolean;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadLinks;
    function ValidUrl(const S: string): Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  URLOpenDlg: TURLOpenDlg;

implementation

uses
  StrUtils, smsettings, smcollection, uElParamDlg;

{$R *.lfm}

procedure TURLOpenDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TURLOpenDlg.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

function TURLOpenDlg.ValidUrl(const S: string): Boolean;
var
  t: string;
begin
  t := LowerCase(Trim(S));
  Result := (Pos('http://', t) = 1) or (Pos('https://', t) = 1)
    or (Pos('ftp://', t) = 1) or (Pos('mailto:', t) = 1);
end;

procedure TURLOpenDlg.LoadLinks;
var
  coll: TSMCollection;
  body, low: string;
  i, p, q: Integer;
  quote: Char;
  url, root, txt: string;
  sl: TStringList;

  procedure AddUrl(const AUrl: string);
  begin
    if (AUrl = '') or (ListBox1.Items.IndexOf(AUrl) >= 0) then
      Exit;
    ListBox1.Items.Add(AUrl);
    ListBox1.Checked[ListBox1.Items.Count - 1] := True;
  end;

begin
  FLoaded := True;
  ListBox1.Items.Clear;
  { 1) 当前元素正文里的 href }
  body := '';
  coll := nil;
  try
    if DlgRoot <> '' then
    begin
      coll := TSMCollection.Create(DlgRoot);
      body := coll.ElementBodyBySlot(DlgElementId);
    end;
  except
    body := '';
  end;
  coll.Free;
  low := LowerCase(body);
  i := 1;
  while i <= Length(low) do
  begin
    p := PosEx('href=', low, i);
    if p = 0 then
      Break;
    i := p + 5;
    while (i <= Length(body)) and (body[i] = ' ') do
      Inc(i);
    if i > Length(body) then
      Break;
    quote := body[i];
    if (quote = '"') or (quote = '''') then
    begin
      q := PosEx(quote, body, i + 1);
      if q = 0 then
        Break;
      AddUrl(Trim(Copy(body, i + 1, q - i - 1)));
      i := q + 1;
    end
    else
    begin
      q := i;
      while (q <= Length(body)) and (body[q] > ' ') and (body[q] <> '>') do
        Inc(q);
      AddUrl(Trim(Copy(body, i, q - i)));
      i := q;
    end;
  end;
  { 2) 集合根目录的 urls.txt（一行一个） }
  root := DlgRoot;
  if root <> '' then
  begin
    txt := IncludeTrailingPathDelimiter(root) + 'urls.txt';
    if FileExists(txt) then
    begin
      sl := TStringList.Create;
      try
        sl.LoadFromFile(txt);
        for i := 0 to sl.Count - 1 do
        begin
          url := Trim(sl[i]);
          if ValidUrl(url) then
            AddUrl(url);
        end;
      finally
        sl.Free;
      end;
    end;
  end;
end;

procedure TURLOpenDlg.FormCreate(Sender: TObject);
begin
  FLoaded := False;
end;

procedure TURLOpenDlg.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  if not FLoaded then
    LoadLinks;
  if (ListBox1 <> nil) and ListBox1.CanFocus then
    ListBox1.SetFocus;
end;

procedure TURLOpenDlg.FormActivate(Sender: TObject);
begin
  if (ListBox1 <> nil) and (ListBox1.Items.Count > 0) and ListBox1.CanFocus then
    ListBox1.SetFocus;
end;

procedure TURLOpenDlg.FormDeactivate(Sender: TObject);
begin
  { 失焦不改动任何数据；只把窗口提示恢复成条数，避免残留上一次的结果 }
  if (Panel1 <> nil) and (Panel1.Hint <> '') then
    Panel1.Hint := Format('%d link(s)', [ListBox1.Items.Count]);
end;

procedure TURLOpenDlg.SelectAllClick(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  Inc(SuppressActions);
  try
    for i := 0 to ListBox1.Items.Count - 1 do
      ListBox1.Checked[i] := True;
  finally
    Dec(SuppressActions);
  end;
  WiredAction(Sender, 'SelectAllClick');
end;

procedure TURLOpenDlg.OpenURLsClick(Sender: TObject);
var
  i, n, opened: Integer;
  bad: TStringList;
  url: string;
begin
  if SuppressActions > 0 then
    Exit;
  n := 0;
  opened := 0;
  bad := TStringList.Create;
  try
    for i := 0 to ListBox1.Items.Count - 1 do
    begin
      if not ListBox1.Checked[i] then
        Continue;
      Inc(n);
      url := ListBox1.Items[i];
      if not ValidUrl(url) then
      begin
        bad.Add(url + '  (unsupported scheme)');
        Continue;
      end;
      if OpenURL(url) then
        Inc(opened)
      else
        bad.Add(url + '  (OpenURL failed)');
    end;
    if n = 0 then
      MessageNote('Web links', 'Select at least one link first.', mtWarning)
    else
    begin
      DlgNote('Web links', Format('%d selected, %d opened, %d failed',
        [n, opened, bad.Count]));
      if not SMDlgSilent then
      begin
        if bad.Count = 0 then
          MessageDlg('Web links', Format('%d link(s) opened in the default browser.', [opened]),
            mtInformation, [mbOK], 0)
        else
          MessageDlg('Web links', Format('%d opened, %d failed:', [opened, bad.Count]) +
            LineEnding + bad.Text, mtWarning, [mbOK], 0);
      end;
      if opened > 0 then
      begin
        ModalResult := mrOk;
        Close;
      end;
    end;
  finally
    bad.Free;
  end;
  WiredAction(Sender, 'OpenURLsClick');
end;

procedure TURLOpenDlg.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelClick');
end;

initialization
  if GetClass('TURLOpenDlg') = nil then
    RegisterClass(TURLOpenDlg);

end.
