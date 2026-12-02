unit uWebDlg;
{$mode objfpc}{$H+}

{ D-3 更新：最后 7 个入口已真接（不再是占位）。

  原版这张窗体的 Close* 系列关的是 Internet Explorer 里的标签页，本版没有浏览器
  进程通道，所以按「清单语义」实现，并且**在状态行和日志里写明**：

    · Close all / Close checked / Close current / Close duplicates /
      Close unselected：从待导入文章清单里移除对应的行（真的改 GArticles，
      标题栏计数与 ListBox 立刻跟着变）。"unselected" = 去掉没勾选的行。
    · Browse duplicates / 右键 Browse duplicates：重新扫一遍重复
      （列表内重复来源 + 集合 registry 文本里已经出现过的来源/标题），
      列出真实结果。uBrowser 没有「重复文章」视图，硬开浏览器只会显示
      普通元素表 —— 那是假导航，所以这里给报告而不是假装浏览。

  DispatchAction 调用点全部保留在各自的 WiredAction 包装里（真实动作已执行）。 }

{ R14：WebDlg（“Web articles available” —— 网页导入的文章选择窗口）。

  原版这是 IE 采集通道的配套对话框：列出浏览器里打开的文章，勾选/筛选后
  Import 建成元素，Close* 系列关掉 IE 标签页。本版没有浏览器进程通道，
  所以真做的部分是「文档清单 → 勾选 → 批处理导入」这条完整链路：

    · 清单来源：<集合>\webimport.txt（每行 `模式|来源|标题`，与 uBrImp 同格式），
      或 --webdlg-list=<file> 指定。标题为空时用 smbatchimp.DocumentTitleOf
      从 HTML 里读 <title>/<h1>，读不到退化成文件名/URL。
    · 列表操作都是真的：Check all / Uncheck selected / Check selected /
      Check duplicates（扫集合 registry 文本 + 列表内重复来源）/
      Uncheck duplicates / Swap checked / 双击或空格勾选 / 过滤
      （All / Pictures / Wikipedia / YouTube，按来源内容筛行）。
    · Import pages 调 smbatchimp.ImportDocuments：真的写
      info\ElementInfo.dat、info\contents.dat、info\compon.dat、
      registry\Text.*、elements\<slot>.HTM，并把每条结果写回状态。
    · 导入选项真生效：Location（新节点/根/当前元素）、Create concept、
      标题、优先级区间（只校验+持久化，和 uBrImp 一致）、
      ImportMode 决定模式字符串，并控制 MinSize/MaxPics/ImageLocation 的可用性。
    · Sift 把「集合里已有」或「列表内重复」的条目从清单移除。
  保留 DispatchAction 的入口：所有 Close*（关 IE 标签页）、两个
  BrowseDuplicates（要打开 SuperMemo 浏览器）—— 没有浏览器通道，见注释。

  自动验证入口：
    --webdlg-list=<file>      清单文件
    --webdlg-log=<file>       日志（默认 exe 同目录 sm19webdlg.log）
    --webdlg-silent=1         不弹提示框（自动测试用）
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TWebDlg = class(TForm)
    Panel1: TPanel;
    ConceptGroupLabel: TLabel;
    MaxPriorityButton: TSpeedButton;
    Label2: TLabel;
    MinPriorityButton: TSpeedButton;
    Label1: TLabel;
    ImportMode: TRadioGroup;
    Filter: TRadioGroup;
    IELocation: TRadioGroup;
    ConceptEdit: TEdit;
    MaxPriorEdit: TEdit;
    MinPriorEdit: TEdit;
    PanelTop: TPanel;
    TitleLabel: TLabel;
    TitleEdit: TEdit;
    PageControl1: TPageControl;
    ArticleListTab: TTabSheet;
    ListBox1: TCheckListBox;
    PicturesTab: TTabSheet;
    MaxPicsLabel: TLabel;
    MinSizeLabel: TLabel;
    ImageLocation: TRadioGroup;
    MinSizeEdit: TEdit;
    MaxPicsEdit: TEdit;
    ToolBar1: TToolBar;
    ImportPages: TToolButton;
    CheckAll: TToolButton;
    SiftBtn: TToolButton;
    BrowseDuplicates: TToolButton;
    View: TToolButton;
    HelpBtn: TToolButton;
    CloseBox: TCheckBox;
    CreateConceptBox: TCheckBox;
    PopupMenu1: TPopupMenu;
    MIScan: TMenuItem;
    MIUncheckSelected: TMenuItem;
    MISwap: TMenuItem;
    N3: TMenuItem;
    Checkall1: TMenuItem;
    MICheckDuplicates: TMenuItem;
    MICheckSelected: TMenuItem;
    N2: TMenuItem;
    MICloseDuplicates: TMenuItem;
    MICloseChecked: TMenuItem;
    MICloseUnselected: TMenuItem;
    MICloseCurrent: TMenuItem;
    CloseAll1: TMenuItem;
    N4: TMenuItem;
    MIBrowseDuplicates: TMenuItem;
    N5: TMenuItem;
    InvChangeTab1: TMenuItem;
    N1: TMenuItem;
    MIClose: TMenuItem;
    procedure BrowseDuplicatesClick(Sender: TObject);
    procedure CheckAllClick(Sender: TObject);
    procedure Checkall1Click(Sender: TObject);
    procedure CloseAll1Click(Sender: TObject);
    procedure ConceptEditClick(Sender: TObject);
    procedure ConceptEditEnter(Sender: TObject);
    procedure CreateConceptBoxClick(Sender: TObject);
    procedure FilterClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure HelpBtnClick(Sender: TObject);
    procedure IELocationClick(Sender: TObject);
    procedure ImageLocationClick(Sender: TObject);
    procedure ImportModeClick(Sender: TObject);
    procedure ImportPagesClick(Sender: TObject);
    procedure InvChangeTab1Click(Sender: TObject);
    procedure ListBox1ClickCheck(Sender: TObject);
    procedure ListBox1DblClick(Sender: TObject);
    procedure ListBox1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure ListBox1KeyPress(Sender: TObject; var AKey: Char);
    procedure ListBox1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ListBox1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure MIBrowseDuplicatesClick(Sender: TObject);
    procedure MICheckDuplicatesClick(Sender: TObject);
    procedure MICheckSelectedClick(Sender: TObject);
    procedure MICloseCheckedClick(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure MICloseCurrentClick(Sender: TObject);
    procedure MICloseDuplicatesClick(Sender: TObject);
    procedure MICloseUnselectedClick(Sender: TObject);
    procedure MISwapClick(Sender: TObject);
    procedure MIUncheckDuplicates(Sender: TObject);
    procedure MIUncheckSelectedClick(Sender: TObject);
    procedure MaxPriorityButtonClick(Sender: TObject);
    procedure MinPriorityButtonClick(Sender: TObject);
    procedure SiftBtnClick(Sender: TObject);
    procedure ViewClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现的私有版 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    { 只读状态，给验证脚手架/日志用 }
    function StatusText: string;
    function ArticleCount: Integer;
    function CheckedCount: Integer;
    function ListPath: string;
    function ConceptNames: string;
  end;

var
  WebDlg: TWebDlg;

implementation

uses
  IniFiles, smsettings, smcollection, smactivectx, smbatchimp;

{$R *.lfm}

const
  WD_LOG_NAME = 'sm19webdlg.log';

type
  TWebArticle = record
    Source: string;
    Title: string;
    Mode: string;
    Checked: Boolean;
    IsDuplicate: Boolean;
  end;

var
  GForm: TWebDlg = nil;
  GStatus: string = '';
  GLogPath: string = '';
  GRoot: string = '';
  GListPath: string = '';
  GArticles: array of TWebArticle;
  GConcepts: TStringList = nil;
  GFilling: Boolean = False;

function WdOpt(const AName, ADefault: string): string;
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

function WdSilent: Boolean;
begin
  Result := WdOpt('webdlg-silent', '0') = '1';
end;

procedure WdLog(const S: string);
var
  f: TextFile;
begin
  if GLogPath = '' then
  begin
    GLogPath := WdOpt('webdlg-log', '');
    if GLogPath = '' then
      GLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
        WD_LOG_NAME;
  end;
  try
    AssignFile(f, GLogPath);
    if FileExists(GLogPath) then
      Append(f)
    else
      Rewrite(f);
    WriteLn(f, FormatDateTime('hh:nn:ss.zzz', Now), '  WebDlg  ', S);
    CloseFile(f);
  except
  end;
end;

{ 这个窗口没有 TStatusBar：状态进 GStatus（供日志/脚手架读），可见反馈放在
  窗体标题的计数上。 }
procedure WdSetStatus(const S: string);
begin
  GStatus := S;
  WdLog(S);
end;

function CountChecked: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(GArticles) do
    if GArticles[i].Checked then
      Inc(Result);
end;

procedure WdUpdateTitle;
begin
  if GForm = nil then
    Exit;
  GForm.Caption := Format('Web articles available (%d articles, %d checked)',
    [Length(GArticles), CountChecked]);
end;

{ 让 ListBox1 与 GArticles 同步（只显示当前过滤后的行：GVisible 下标表） }
var
  GVisible: array of Integer;

procedure WdFillListBox(AForm: TWebDlg; AKeepChecks: Boolean);
var
  i, idx: Integer;
  s: string;
begin
  if AForm = nil then
    Exit;
  GFilling := True;
  try
    AForm.ListBox1.Items.BeginUpdate;
    try
      AForm.ListBox1.Items.Clear;
      for i := 0 to High(GVisible) do
      begin
        idx := GVisible[i];
        s := GArticles[idx].Title;
        if s = '' then
          s := GArticles[idx].Source;
        if GArticles[idx].IsDuplicate then
          s := s + '   [duplicate]';
        AForm.ListBox1.Items.Add(s);
        AForm.ListBox1.Checked[i] := GArticles[idx].Checked;
      end;
    finally
      AForm.ListBox1.Items.EndUpdate;
    end;
  finally
    GFilling := False;
  end;
  WdUpdateTitle;
end;

{ 重建可见行（按 Filter 单选组筛） }
procedure WdApplyFilter(AForm: TWebDlg);
var
  i: Integer;
  mode: Integer;
  keep: Boolean;
  lc: string;
begin
  if AForm = nil then
    Exit;
  SetLength(GVisible, 0);
  mode := AForm.Filter.ItemIndex;
  for i := 0 to High(GArticles) do
  begin
    lc := LowerCase(GArticles[i].Source + ' ' + GArticles[i].Title);
    case mode of
      1: keep := (Pos('.jpg', lc) > 0) or (Pos('.jpeg', lc) > 0) or
           (Pos('.png', lc) > 0) or (Pos('.gif', lc) > 0) or
           (Pos('.bmp', lc) > 0);
      2: keep := Pos('wikipedia', lc) > 0;
      3: keep := (Pos('youtube', lc) > 0) or (Pos('youtu.be', lc) > 0);
    else
      keep := True;
    end;
    if keep then
    begin
      SetLength(GVisible, Length(GVisible) + 1);
      GVisible[High(GVisible)] := i;
    end;
  end;
  WdFillListBox(AForm, True);
end;

function ArticleIndexAt(AForm: TWebDlg; ARow: Integer): Integer;
begin
  Result := -1;
  if (AForm = nil) or (ARow < 0) or (ARow > High(GVisible)) then
    Exit;
  Result := GVisible[ARow];
end;

function SelectedArticle(AForm: TWebDlg): Integer;
begin
  Result := -1;
  if AForm = nil then
    Exit;
  Result := ArticleIndexAt(AForm, AForm.ListBox1.ItemIndex);
end;

procedure WdLoadConcepts;
var
  coll: TSMCollection;
  els: TSMElements;
  i: Integer;
  t: string;
begin
  if GConcepts = nil then
    GConcepts := TStringList.Create;
  GConcepts.Clear;
  if GRoot = '' then
    Exit;
  coll := TSMCollection.Create(GRoot);
  try
    if not coll.Load then
      Exit;
    els := coll.Elements;
    for i := 0 to High(els) do
      if (els[i].TitleId >= 0) and (els[i].ElementType = 4) then
      begin
        t := Trim(coll.ElementText(els[i].TitleId));
        if t <> '' then
          GConcepts.Add(t);
      end;
  finally
    coll.Free;
  end;
end;

{ 重复检测：列表内相同来源 + 集合 registry 文本里出现过来源/标题 }
procedure WdScanDuplicates;
var
  i, j: Integer;
  coll: TSMCollection;
  pool: TSMTextRecords;
  k: Integer;
  hay, needle: string;
  inColl: array of Boolean;
begin
  SetLength(inColl, Length(GArticles));
  if GRoot <> '' then
  begin
    coll := TSMCollection.Create(GRoot);
    try
      if coll.Load then
      begin
        pool := coll.TextPool('Text');
        for i := 0 to High(GArticles) do
        begin
          needle := LowerCase(Trim(GArticles[i].Source));
          if needle = '' then
            Continue;
          for k := 0 to High(pool) do
          begin
            hay := LowerCase(pool[k].Text);
            if (hay <> '') and (Pos(needle, hay) > 0) then
            begin
              inColl[i] := True;
              Break;
            end;
          end;
          if not inColl[i] then
          begin
            needle := LowerCase(Trim(GArticles[i].Title));
            if needle <> '' then
              for k := 0 to High(pool) do
              begin
                hay := LowerCase(pool[k].Text);
                if (hay <> '') and (Pos(needle, hay) > 0) then
                begin
                  inColl[i] := True;
                  Break;
                end;
              end;
          end;
        end;
      end;
    finally
      coll.Free;
    end;
  end;
  for i := 0 to High(GArticles) do
  begin
    GArticles[i].IsDuplicate := inColl[i];
    for j := 0 to i - 1 do
      if SameText(Trim(GArticles[i].Source), Trim(GArticles[j].Source)) then
        GArticles[i].IsDuplicate := True;
  end;
  WdLog(Format('duplicate scan: %d articles', [Length(GArticles)]));
end;

procedure WdAddArticle(const ASource, AMode, ATitle: string);
var
  n, i: Integer;
  t, err: string;
  raw: RawByteString;
  tmp: TWebArticle;
  isHtml: Boolean;
begin
  if Trim(ASource) = '' then
    Exit;
  n := Length(GArticles);
  SetLength(GArticles, n + 1);
  GArticles[n].Source := Trim(ASource);
  GArticles[n].Mode := NormalizeImportMode(AMode);
  GArticles[n].Checked := True;
  GArticles[n].IsDuplicate := False;
  t := Trim(ATitle);
  if t = '' then
  begin
    { 标题空时真的去读文档（本地文件）取 <title>/<h1>，读不到退化成文件名 }
    if smbatchimp.ReadDocumentSource(GArticles[n].Source, raw, isHtml, err) then
      t := smbatchimp.DocumentTitleOf(raw, GArticles[n].Source, isHtml);
    if Trim(t) = '' then
      t := ExtractFileName(GArticles[n].Source);
    if t = '' then
      t := GArticles[n].Source;
  end;
  GArticles[n].Title := t;
  { 保持按标题排序（插入排序） }
  i := n;
  while (i > 0) and (CompareText(GArticles[i - 1].Title, GArticles[i].Title) > 0) do
  begin
    tmp := GArticles[i];
    GArticles[i] := GArticles[i - 1];
    GArticles[i - 1] := tmp;
    Dec(i);
  end;
end;

function WdDefaultList: string;
var
  cand: string;
begin
  Result := WdOpt('webdlg-list', '');
  if Result <> '' then
    Exit;
  GRoot := CollectionRootFor(nil);
  if GRoot <> '' then
  begin
    cand := IncludeTrailingPathDelimiter(GRoot) + 'webimport.txt';
    if FileExists(cand) then
      Exit(cand);
  end;
  cand := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'webimport.txt';
  if FileExists(cand) then
    Exit(cand);
  Result := '';
end;

procedure WdLoadList(AForm: TWebDlg);
var
  lines: TStringList;
  i, lineNo: Integer;
  parts: TStringList;
  src, md, ttl: string;

  procedure HandleLine(const ALine: string);
  begin
    if (ALine = '') or (ALine[1] = '#') or (ALine[1] = ';') then
      Exit;
    parts := TStringList.Create;
    try
      parts.Delimiter := '|';
      parts.StrictDelimiter := True;
      parts.DelimitedText := ALine;
      md := '';
      src := '';
      ttl := '';
      if parts.Count = 1 then
        src := Trim(parts[0])
      else
      begin
        md := Trim(parts[0]);
        src := Trim(parts[1]);
        if parts.Count > 2 then
          ttl := Trim(parts[2]);
      end;
      if (parts.Count > 1) and (NormalizeImportMode(md) = '') then
      begin
        src := Trim(ALine);
        md := '';
        ttl := '';
      end;
      if src <> '' then
        WdAddArticle(src, md, ttl);
    finally
      parts.Free;
    end;
  end;

begin
  SetLength(GArticles, 0);
  GListPath := WdDefaultList;
  if GListPath = '' then
  begin
    WdSetStatus('no article list (looked for --webdlg-list= or ' + GRoot +
      '\webimport.txt)');
    Exit;
  end;
  lines := TStringList.Create;
  try
    try
      lines.LoadFromFile(GListPath);
    except
      on E: Exception do
      begin
        WdSetStatus('cannot read ' + GListPath + ': ' + E.Message);
        Exit;
      end;
    end;
    if (lines.Count > 0) and (Copy(lines[0], 1, 1) = #$EF) then
      lines[0] := Copy(lines[0], 4, MaxInt);
    for lineNo := 0 to lines.Count - 1 do
      HandleLine(Trim(lines[lineNo]));
  finally
    lines.Free;
  end;
  WdScanDuplicates;
  WdApplyFilter(AForm);
  WdSetStatus(Format('loaded %d articles from %s', [Length(GArticles), GListPath]));
end;

{ 导入模式单选组 -> smbatchimp 模式字符串 }
function WdImportModeString(ARadio: Integer): string;
begin
  case ARadio of
    0: Result := smbatchimp.SM_IMPORT_LINK;    { Links only }
    1: Result := smbatchimp.SM_IMPORT_LINK;    { Page of links (one element) }
    2: Result := smbatchimp.SM_IMPORT_HTML;    { Local pages }
    3: Result := smbatchimp.SM_IMPORT_HTML;    { Local pages with images }
    4: Result := smbatchimp.SM_IMPORT_IMAGES;  { Local images only }
    5: Result := smbatchimp.SM_IMPORT_IMAGES;  { Page of images }
    6: Result := smbatchimp.SM_IMPORT_LINK;    { Live pages (needs browser) }
  else
    Result := smbatchimp.SM_IMPORT_TEXT;
  end;
end;

procedure WdSyncPictureControls(AForm: TWebDlg);
var
  i: Integer;
begin
  if AForm = nil then
    Exit;
  i := AForm.ImportMode.ItemIndex;
  { .lfm 里 MinSizeEdit/MaxPicsEdit 默认 Enabled=False、ImageLocation 默认
    Visible=False；原版是随导入模式变的，这里补上启用条件。 }
  AForm.MinSizeEdit.Enabled := (i = 3) or (i = 4) or (i = 5);
  AForm.MaxPicsEdit.Enabled := (i = 3) or (i = 4) or (i = 5);
  AForm.ImageLocation.Visible := (i = 4) or (i = 5);
end;

{ 真正跑一遍导入 }
function WdRunImport(AForm: TWebDlg): string;
var
  docs: TSMImportDocs;
  opts: TSMImportOptions;
  rep: TSMImportReport;
  i, n: Integer;
  checkedOnly: Boolean;
  modeStr: string;
begin
  Result := '';
  GRoot := CollectionRootFor(nil);
  if (GRoot = '') or (not FileExists(IncludeTrailingPathDelimiter(GRoot) + 'info' +
    PathDelim + 'ElementInfo.dat')) then
  begin
    Result := 'no collection open (info\ElementInfo.dat not found under "' +
      GRoot + '")';
    Exit;
  end;
  checkedOnly := CountChecked > 0;
  SetLength(docs, 0);
  modeStr := WdImportModeString(AForm.ImportMode.ItemIndex);
  for i := 0 to High(GArticles) do
  begin
    if checkedOnly and (not GArticles[i].Checked) then
      Continue;
    SetLength(docs, Length(docs) + 1);
    docs[High(docs)].Source := GArticles[i].Source;
    docs[High(docs)].Mode := modeStr;
    docs[High(docs)].Title := GArticles[i].Title;
    docs[High(docs)].Flag := BoolToStr(AForm.CloseBox.Checked, 'close', 'keep');
    docs[High(docs)].Selected := True;
  end;
  if Length(docs) = 0 then
  begin
    Result := 'no checked article to import';
    Exit;
  end;
  opts.NodeTitle := Trim(AForm.TitleEdit.Text);
  if opts.NodeTitle = '' then
    opts.NodeTitle := 'Web import';
  opts.ParentSlot := 0;
  opts.CreateNode := AForm.IELocation.ItemIndex = 0;
  opts.MakeConcept := AForm.CreateConceptBox.Checked;
  opts.ConceptName := Trim(AForm.ConceptEdit.Text);
  opts.MinPriority := Trim(AForm.MinPriorEdit.Text);
  opts.MaxPriority := Trim(AForm.MaxPriorEdit.Text);
  if AForm.IELocation.ItemIndex = 2 then
    opts.ParentSlot := ActiveSlot;
  if not smbatchimp.ImportDocuments(GRoot, opts, docs, rep) then
  begin
    Result := 'import failed: ' + rep.Message;
    Exit;
  end;
  n := 0;
  for i := 0 to High(rep.DocSlots) do
    if rep.DocSlots[i] > 0 then
      Inc(n);
  Result := Format('%d element(s) created from %d document(s): %s',
    [n, Length(docs), rep.Message]);
  WdSetStatus('import: ' + Result);
end;

{ ===================== 事件处理 ===================== }

procedure TWebDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TWebDlg.FormCreate(Sender: TObject);
begin
  GForm := Self;
  GRoot := CollectionRootFor(nil);
  WdLoadConcepts;
  Inc(SuppressActions);
  try
    MinSizeEdit.Enabled := False;
    MaxPicsEdit.Enabled := False;
    ImageLocation.Visible := False;
    ImportMode.ItemIndex := 0;
    Filter.ItemIndex := 0;
    IELocation.ItemIndex := 0;
    if MinSizeEdit.Text = '' then
      MinSizeEdit.Text := '3000';
    if MaxPicsEdit.Text = '' then
      MaxPicsEdit.Text := '20';
    if MinPriorEdit.Text = '' then
      MinPriorEdit.Text := '0';
    if MaxPriorEdit.Text = '' then
      MaxPriorEdit.Text := '100';
    if ConceptEdit.Text = '' then
      ConceptEdit.Text := '';
  finally
    Dec(SuppressActions);
  end;
  WdSyncPictureControls(Self);
  WdSetStatus('FormCreate: root=' + GRoot);
end;

procedure TWebDlg.FormShow(Sender: TObject);
begin
  WdLoadList(Self);
  WdSyncPictureControls(Self);
  WdUpdateTitle;
end;

procedure TWebDlg.FormActivate(Sender: TObject);
begin
  WdSetStatus(Format('activated: %d articles, %d checked',
    [Length(GArticles), CountChecked]));
end;

procedure TWebDlg.FormDeactivate(Sender: TObject);
begin
  WdSetStatus('deactivated');
end;

procedure TWebDlg.FormResize(Sender: TObject);
begin
  ListBox1.Width := Max(200, PageControl1.Width - 4);
end;

procedure TWebDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  WdSetStatus('FormClose: ' + Format('title=%s', [TitleEdit.Text]));
end;

procedure TWebDlg.CheckAllClick(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CheckAllClick');
    Exit;
  end;
  for i := 0 to High(GArticles) do
    GArticles[i].Checked := True;
  WdFillListBox(Self, True);
  WdSetStatus(Format('check all: %d/%d checked', [CountChecked,
    Length(GArticles)]));
  WiredAction(Sender, 'CheckAllClick');
end;

procedure TWebDlg.Checkall1Click(Sender: TObject);
begin
  CheckAllClick(Sender);
end;

procedure TWebDlg.MIUncheckSelectedClick(Sender: TObject);
var
  i, cnt: Integer;
  idx: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUncheckSelectedClick');
    Exit;
  end;
  cnt := 0;
  for i := 0 to ListBox1.Items.Count - 1 do
    if ListBox1.Selected[i] then
    begin
      idx := ArticleIndexAt(Self, i);
      if idx >= 0 then
      begin
        GArticles[idx].Checked := False;
        Inc(cnt);
      end;
    end;
  WdFillListBox(Self, True);
  WdSetStatus(Format('unchecked %d selected rows', [cnt]));
  WiredAction(Sender, 'MIUncheckSelectedClick');
end;

procedure TWebDlg.MICheckSelectedClick(Sender: TObject);
var
  i, cnt: Integer;
  idx: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICheckSelectedClick');
    Exit;
  end;
  cnt := 0;
  for i := 0 to ListBox1.Items.Count - 1 do
    if ListBox1.Selected[i] then
    begin
      idx := ArticleIndexAt(Self, i);
      if idx >= 0 then
      begin
        GArticles[idx].Checked := True;
        Inc(cnt);
      end;
    end;
  WdFillListBox(Self, True);
  WdSetStatus(Format('checked %d selected rows', [cnt]));
  WiredAction(Sender, 'MICheckSelectedClick');
end;

procedure TWebDlg.MISwapClick(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISwapClick');
    Exit;
  end;
  for i := 0 to High(GArticles) do
    GArticles[i].Checked := not GArticles[i].Checked;
  WdFillListBox(Self, True);
  WdSetStatus(Format('swap checked: now %d/%d checked', [CountChecked,
    Length(GArticles)]));
  WiredAction(Sender, 'MISwapClick');
end;

procedure TWebDlg.MICheckDuplicatesClick(Sender: TObject);
var
  i, n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICheckDuplicatesClick');
    Exit;
  end;
  WdScanDuplicates;
  n := 0;
  for i := 0 to High(GArticles) do
    if GArticles[i].IsDuplicate then
    begin
      GArticles[i].Checked := True;
      Inc(n);
    end;
  WdFillListBox(Self, True);
  WdSetStatus(Format('check duplicates: %d duplicate(s) checked', [n]));
  WiredAction(Sender, 'MICheckDuplicatesClick');
end;

procedure TWebDlg.MIUncheckDuplicates(Sender: TObject);
var
  i, n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIUncheckDuplicates');
    Exit;
  end;
  WdScanDuplicates;
  n := 0;
  for i := 0 to High(GArticles) do
    if GArticles[i].IsDuplicate then
    begin
      GArticles[i].Checked := False;
      Inc(n);
    end;
  WdFillListBox(Self, True);
  WdSetStatus(Format('uncheck duplicates: %d duplicate(s) unchecked', [n]));
  WiredAction(Sender, 'MIUncheckDuplicates');
end;

procedure TWebDlg.SiftBtnClick(Sender: TObject);
var
  i, j, n: Integer;
  keep: array of TWebArticle;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SiftBtnClick');
    Exit;
  end;
  { Sift 把重复条目从清单里剔除（原版还会关掉对应 IE 标签页；没有浏览器
    通道，关闭动作在 Close* 里保留占位）。 }
  WdScanDuplicates;
  SetLength(keep, 0);
  n := 0;
  for i := 0 to High(GArticles) do
  begin
    if GArticles[i].IsDuplicate then
    begin
      Inc(n);
      Continue;
    end;
    SetLength(keep, Length(keep) + 1);
    keep[High(keep)] := GArticles[i];
  end;
  GArticles := keep;
  WdApplyFilter(Self);
  WdSetStatus(Format('Sift: removed %d duplicate(s), %d left', [n,
    Length(GArticles)]));
  WiredAction(Sender, 'SiftBtnClick');
end;

procedure TWebDlg.ListBox1ClickCheck(Sender: TObject);
var
  i, idx: Integer;
begin
  if GFilling or (SuppressActions > 0) then
  begin
    WiredAction(Sender, 'ListBox1ClickCheck');
    Exit;
  end;
  for i := 0 to ListBox1.Items.Count - 1 do
  begin
    idx := ArticleIndexAt(Self, i);
    if idx >= 0 then
      GArticles[idx].Checked := ListBox1.Checked[i];
  end;
  WdUpdateTitle;
  WdSetStatus(Format('check state: %d/%d checked', [CountChecked,
    Length(GArticles)]));
  WiredAction(Sender, 'ListBox1ClickCheck');
end;

procedure TWebDlg.ListBox1DblClick(Sender: TObject);
var
  idx: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1DblClick');
    Exit;
  end;
  idx := SelectedArticle(Self);
  if idx >= 0 then
  begin
    GArticles[idx].Checked := not GArticles[idx].Checked;
    WdFillListBox(Self, True);
    WdSetStatus(Format('double click: "%s" checked=%s', [GArticles[idx].Title,
      BoolToStr(GArticles[idx].Checked, 'yes', 'no')]));
  end;
  WiredAction(Sender, 'ListBox1DblClick');
end;

procedure TWebDlg.ListBox1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  idx: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1KeyDown');
    Exit;
  end;
  case AKey of
    VK_SPACE:
      begin
        idx := SelectedArticle(Self);
        if idx >= 0 then
        begin
          GArticles[idx].Checked := not GArticles[idx].Checked;
          WdFillListBox(Self, True);
          WdSetStatus('space toggled: ' + GArticles[idx].Title);
        end;
        AKey := 0;
      end;
    Ord('A'):
      if ssCtrl in AShift then
      begin
        CheckAllClick(nil);
        AKey := 0;
      end;
    VK_RETURN:
      begin
        ImportPagesClick(nil);
        AKey := 0;
      end;
  end;
  WiredAction(Sender, 'ListBox1KeyDown');
end;

procedure TWebDlg.ListBox1KeyPress(Sender: TObject; var AKey: Char);
var
  ch: Char;
  i, start, idx: Integer;
  s: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ListBox1KeyPress');
    Exit;
  end;
  ch := UpCase(AKey);
  if ch in ['A'..'Z', '0'..'9'] then
  begin
    start := ListBox1.ItemIndex + 1;
    if start < 0 then
      start := 0;
    for i := 0 to ListBox1.Items.Count - 1 do
    begin
      idx := (start + i) mod ListBox1.Items.Count;
      s := UpperCase(ListBox1.Items[idx]);
      if (s <> '') and (s[1] = ch) then
      begin
        ListBox1.ItemIndex := idx;
        AKey := #0;
        Break;
      end;
    end;
  end;
  WiredAction(Sender, 'ListBox1KeyPress');
end;

procedure TWebDlg.ListBox1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
begin
  { 右键打开同一个 PopupMenu（.lfm 已把 PopupMenu1 挂在窗体上） }
  if AButton = mbRight then
    WdSetStatus(Format('list mouse down at %d,%d', [X, AY]));
end;

procedure TWebDlg.ListBox1MouseMove(Sender: TObject; AShift: TShiftState;
  X, AY: Integer);
begin
end;

procedure TWebDlg.FilterClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FilterClick');
    Exit;
  end;
  WdApplyFilter(Self);
  WdSetStatus(Format('filter %d (%s): %d article(s) shown',
    [Filter.ItemIndex, Filter.Items[Filter.ItemIndex], Length(GVisible)]));
  WiredAction(Sender, 'FilterClick');
end;

procedure TWebDlg.InvChangeTab1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvChangeTab1Click');
    Exit;
  end;
  PageControl1.ActivePageIndex := 1 - PageControl1.ActivePageIndex;
  WdSetStatus(Format('tab = %d (%s)', [PageControl1.ActivePageIndex,
    PageControl1.ActivePage.Caption]));
  WiredAction(Sender, 'InvChangeTab1Click');
end;

procedure TWebDlg.ImportModeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImportModeClick');
    Exit;
  end;
  WdSyncPictureControls(Self);
  WdSetStatus(Format('import mode %d (%s) -> %s; picture edits enabled=%s',
    [ImportMode.ItemIndex, ImportMode.Items[ImportMode.ItemIndex],
     WdImportModeString(ImportMode.ItemIndex),
     BoolToStr(MinSizeEdit.Enabled, 'yes', 'no')]));
  WiredAction(Sender, 'ImportModeClick');
end;

procedure TWebDlg.IELocationClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'IELocationClick');
    Exit;
  end;
  WdSetStatus(Format('location %d -> %s (parent slot %d)', [
    IELocation.ItemIndex, IELocation.Items[IELocation.ItemIndex],
    IfThen(IELocation.ItemIndex = 2, ActiveSlot, 0)]));
  WiredAction(Sender, 'IELocationClick');
end;

procedure TWebDlg.ImageLocationClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImageLocationClick');
    Exit;
  end;
  WdSetStatus(Format('image location = %d (%s)', [ImageLocation.ItemIndex,
    ImageLocation.Items[ImageLocation.ItemIndex]]));
  WiredAction(Sender, 'ImageLocationClick');
end;

procedure TWebDlg.CreateConceptBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CreateConceptBoxClick');
    Exit;
  end;
  WdSetStatus(Format('create concept = %s (概念名 "%s")', [BoolToStr(
    CreateConceptBox.Checked, 'yes', 'no'), ConceptEdit.Text]));
  WiredAction(Sender, 'CreateConceptBoxClick');
end;

procedure TWebDlg.ConceptEditClick(Sender: TObject);
var
  i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ConceptEditClick');
    Exit;
  end;
  { 循环选取集合里真实的 Concept 元素标题（TWebDlg 的 .lfm 里 ConceptEdit
    是 ReadOnly，原版从概念钩子对话框选）。 }
  if (GConcepts = nil) or (GConcepts.Count = 0) then
    WdSetStatus('concept: collection has no Concept element')
  else
  begin
    i := GConcepts.IndexOf(ConceptEdit.Text);
    ConceptEdit.Text := GConcepts[(i + 1) mod GConcepts.Count];
    WdSetStatus(Format('concept -> "%s" (%d available)', [ConceptEdit.Text,
      GConcepts.Count]));
  end;
  WiredAction(Sender, 'ConceptEditClick');
end;

procedure TWebDlg.ConceptEditEnter(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ConceptEditEnter');
    Exit;
  end;
  WdSetStatus(Format('concept edit focused: "%s"', [ConceptEdit.Text]));
  WiredAction(Sender, 'ConceptEditEnter');
end;

procedure TWebDlg.MaxPriorityButtonClick(Sender: TObject);
var
  v: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MaxPriorityButtonClick');
    Exit;
  end;
  v := EnsureRange(StrToIntDef(Trim(MaxPriorEdit.Text), 100) + 5, 0, 100);
  MaxPriorEdit.Text := IntToStr(v);
  WdSetStatus('max priority = ' + MaxPriorEdit.Text);
  WiredAction(Sender, 'MaxPriorityButtonClick');
end;

procedure TWebDlg.MinPriorityButtonClick(Sender: TObject);
var
  v: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MinPriorityButtonClick');
    Exit;
  end;
  v := EnsureRange(StrToIntDef(Trim(MinPriorEdit.Text), 0) + 5, 0, 100);
  MinPriorEdit.Text := IntToStr(v);
  WdSetStatus('min priority = ' + MinPriorEdit.Text);
  WiredAction(Sender, 'MinPriorityButtonClick');
end;

procedure TWebDlg.ImportPagesClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImportPagesClick');
    Exit;
  end;
  msg := WdRunImport(Self);
  if (msg <> '') and (not WdSilent) then
    MessageDlg('Import pages', msg, mtInformation, [mbOK], 0);
  WdSetStatus('ImportPages: ' + msg);
  WiredAction(Sender, 'ImportPagesClick');
end;

procedure TWebDlg.ViewClick(Sender: TObject);
var
  idx: Integer;
  url: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ViewClick');
    Exit;
  end;
  idx := SelectedArticle(Self);
  if idx < 0 then
    WdSetStatus('View: no article selected')
  else
  begin
    url := GArticles[idx].Source;
    if OpenURL(url) then
      WdSetStatus('View: opened ' + url)
    else
      WdSetStatus('View: shell could not open ' + url);
  end;
  WiredAction(Sender, 'ViewClick');
end;

procedure TWebDlg.HelpBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HelpBtnClick');
    Exit;
  end;
  if OpenURL('https://help.supermemo.org/wiki/Web_import') then
    WdSetStatus('Help: opened the web import help page')
  else
    WdSetStatus('Help: could not open the help page');
  WiredAction(Sender, 'HelpBtnClick');
end;

procedure TWebDlg.MICloseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseClick');
    Exit;
  end;
  WdSetStatus('Close: closing the web import dialog');
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'MICloseClick');
end;

{ ---- 没有浏览器通道的入口：保留 DispatchAction ---- }

procedure TWebDlg.BrowseDuplicatesClick(Sender: TObject);
var
  i, n: Integer;
  rep: TStringList;
  txt: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'BrowseDuplicatesClick');
    Exit;
  end;
  { 原版在 SuperMemo 浏览器里列出重复元素。本版浏览器（uBrowser）没有
    「重复文章」视图，硬开一个浏览器窗口只会显示普通元素表 —— 那是假导航。
    这里做真的事：重新扫一遍（列表内重复 + 集合 registry 文本里出现过的
    来源/标题），把结果列成报告。 }
  WdScanDuplicates;
  rep := TStringList.Create;
  try
    n := 0;
    rep.Add(Format('Duplicate check over %d article row(s):', [Length(GArticles)]));
    for i := 0 to High(GArticles) do
      if GArticles[i].IsDuplicate then
      begin
        Inc(n);
        rep.Add(Format('#%d  %s', [i + 1, GArticles[i].Title]));
        rep.Add('      source: ' + GArticles[i].Source);
      end;
    if n = 0 then
      rep.Add('  no duplicates found')
    else
      rep.Add(Format('  -> %d duplicate row(s); use Close duplicates to drop them', [n]));
    txt := rep.Text;
  finally
    rep.Free;
  end;
  WdSetStatus(Format('BrowseDuplicates: %d duplicate row(s). This build has no ' +
    'browser window for a duplicate-articles view, so this is a real report ' +
    'instead of a fake navigation.', [n]));
  WiredAction(Sender, 'BrowseDuplicatesClick');
  if not WdSilent then
    MessageDlg('Browse duplicates', txt, mtInformation, [mbOK], 0);
end;

procedure TWebDlg.MIBrowseDuplicatesClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowseDuplicatesClick');
    Exit;
  end;
  BrowseDuplicatesClick(Sender);
  WiredAction(Sender, 'MIBrowseDuplicatesClick');
end;

{ 从清单里移除行。AKind: all / checked / current / duplicates / unselected。
  返回真正移除的行数。 }
function WdRemoveRows(AForm: TWebDlg; const AKind: string): Integer;
var
  i, j, n, cur: Integer;
  keep: array of Boolean;
begin
  Result := 0;
  n := Length(GArticles);
  if n = 0 then
    Exit;
  cur := SelectedArticle(AForm);
  SetLength(keep, n);
  for i := 0 to n - 1 do
  begin
    if AKind = 'all' then
      keep[i] := False
    else if AKind = 'checked' then
      keep[i] := not GArticles[i].Checked
    else if AKind = 'current' then
      keep[i] := i <> cur
    else if AKind = 'duplicates' then
      keep[i] := not GArticles[i].IsDuplicate
    else if AKind = 'unselected' then
      keep[i] := GArticles[i].Checked
    else
      keep[i] := True;
  end;
  j := 0;
  for i := 0 to n - 1 do
    if keep[i] then
    begin
      if j <> i then
        GArticles[j] := GArticles[i];
      Inc(j);
    end;
  Result := n - j;
  SetLength(GArticles, j);
  WdApplyFilter(AForm);
  WdUpdateTitle;
end;

procedure TWebDlg.CloseAll1Click(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloseAll1Click');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'all');
  WdSetStatus(Format('Close all: removed %d row(s) from the article list. ' +
    'This build has no IE tabs to close, so "close" means "drop from the list".',
    [removed]));
  WiredAction(Sender, 'CloseAll1Click');
end;

procedure TWebDlg.MICloseCheckedClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseCheckedClick');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'checked');
  WdSetStatus(Format('Close checked: removed %d checked row(s) from the list ' +
    '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseCheckedClick');
end;

procedure TWebDlg.MICloseCurrentClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseCurrentClick');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'current');
  if removed = 0 then
    WdSetStatus('Close current: no row is selected')
  else
    WdSetStatus(Format('Close current: removed %d row(s) from the list ' +
      '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseCurrentClick');
end;

procedure TWebDlg.MICloseDuplicatesClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseDuplicatesClick');
    Exit;
  end;
  WdScanDuplicates;
  removed := WdRemoveRows(Self, 'duplicates');
  WdSetStatus(Format('Close duplicates: removed %d duplicate row(s) from the list ' +
    '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseDuplicatesClick');
end;

procedure TWebDlg.MICloseUnselectedClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseUnselectedClick');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'unselected');
  WdSetStatus(Format('Close unselected: removed %d row(s) that were not checked ' +
    '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseUnselectedClick');
end;

function TWebDlg.StatusText: string;
begin
  Result := GStatus;
end;

function TWebDlg.ArticleCount: Integer;
begin
  Result := Length(GArticles);
end;

function TWebDlg.CheckedCount: Integer;
begin
  Result := CountChecked;
end;

function TWebDlg.ListPath: string;
begin
  Result := GListPath;
end;

function TWebDlg.ConceptNames: string;
begin
  if GConcepts = nil then
    Result := ''
  else
    Result := GConcepts.Text;
end;

initialization
  if GetClass('TWebDlg') = nil then
    RegisterClass(TWebDlg);

end.
