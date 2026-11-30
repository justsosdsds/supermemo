unit uMyFindDlg;

{ 查找窗口（Find elements）：在元素「标题 + 正文」里做全文检索。

  ── 数据来源 ──────────────────────────────────────────────────────────
    标题：info/ElementInfo.dat 的 +2（titleTextId）-> registry\Text.rtx 的成员
    正文：元素组件组的第一个 HTML 组件的 registryId（compon.dat 组件 +20）
          -> 同一条 Text.rtx
    正文是 HTML / 带控制字符，搜索前用 smextract.StripTags 剥标签
    （ElementText / TextPool 已经把 0x02 格式标记去掉了）。

  ── 检索语义（与原版 Find 窗口一致） ──────────────────────────────────
    Find text       必含短语（AND，可空）
    MustFindList    每行都必须在元素里出现（AND）
    MayFindList     至少有一行出现（OR）
    MustNotFindList 任何一行出现就排除（NOT）
    选项            Match case（区分大小写）/ Match whole word /
                    Titles only / Bodies only（后两个是本复刻加的，
                    原版靠 OR/AND 面板表达，空间不够所以用复选框）

  ── 结果 ──────────────────────────────────────────────────────────────
    .lfm 里没有结果列表控件（原版把结果丢给浏览器），这里在 FormCreate 里
    运行期建一个 TListView（不改 .lfm），列 = 槽位 / 树序 / 类型 / 命中位置 /
    匹配片段。双击 -> ElWind.ShowElement(槽位)。

  ── 面板切换 ──────────────────────────────────────────────────────────
    原版 << Details 按钮把 AND/OR/NOT 面板折叠起来，折叠出来的空间正好放
    结果列表。打开时默认折叠（结果可见），点 << Details 换成编辑面板。 }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions,
  smsettings, smcollection, smcompon, smnav, smextract, IniFiles;

type
  TSMStrArray = array of string;

  { 一条命中：槽位 + 类型 + 命中位置 + 片段 }
  TSMFindHit = record
    Slot: Integer;         { 1-based 元素槽位 }
    TreeIndex: Integer;    { 树序（FlattenTree 里的位置，1-based） }
    Kind: Byte;            { 0 Topic / 1 Item / 4 Concept }
    Where: string;         { 'title' / 'body' / 'title+body' }
    Snippet: string;       { 匹配点前后的片段，单行 }
    TitleId: Integer;      { 标题文本记录号（-1 = 空槽） }
    BodyId: Integer;       { 正文文本记录号（0 = 没有 HTML 组件） }
  end;
  TSMFindHits = array of TSMFindHit;

  { 一次检索的全部条件 }
  TSMFindSpec = record
    CaseSensitive: Boolean;
    WholeWord: Boolean;
    SearchTitle: Boolean;
    SearchBody: Boolean;
    AndTerms: TSMStrArray;
    OrTerms: TSMStrArray;
    NotTerms: TSMStrArray;
  end;

  TMyFindDlg = class(TForm)
    Label1: TLabel;
    Bevel1: TBevel;
    Label2: TLabel;
    Label3: TLabel;
    Delete: TSpeedButton;
    Label4: TLabel;
    LastUsed: TSpeedButton;
    FindText: TEdit;
    FindNextBtn: TButton;
    MatchingWords: TCheckBox;
    MatchingCase: TCheckBox;
    Cancel: TButton;
    Details: TButton;
    MayFindList: TMemo;
    MustNotFindList: TMemo;
    SearchDefinitions: TComboBox;
    MustFindList: TMemo;
    Google: TBitBtn;
    Save: TBitBtn;
    PopupMenu1: TPopupMenu;
    MIRestoreLast: TMenuItem;
    MIChooseDefinition: TMenuItem;
    N1: TMenuItem;
    Edittext1: TMenuItem;
    EditANDtext1: TMenuItem;
    EditORtext1: TMenuItem;
    EditNOTtext1: TMenuItem;
    N2: TMenuItem;
    Close1: TMenuItem;
    N3: TMenuItem;
    InvEitFindtext1: TMenuItem;
    InvChangeMatchcase1: TMenuItem;
    procedure CancelClick(Sender: TObject);
    procedure Close1Click(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure DetailsClick(Sender: TObject);
    procedure EditANDtext1Click(Sender: TObject);
    procedure EditNOTtext1Click(Sender: TObject);
    procedure EditORtext1Click(Sender: TObject);
    procedure Edittext1Click(Sender: TObject);
    procedure FindNextBtnClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GoogleClick(Sender: TObject);
    procedure InvChangeMatchcase1Click(Sender: TObject);
    procedure InvEitFindtext1Click(Sender: TObject);
    procedure LastUsedClick(Sender: TObject);
    procedure MIChooseDefinitionClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure SearchDefinitionsChange(Sender: TObject);
  private
    FCollection: TSMCollection;
    FTexts: TSMStrArray;          { 成员号 -> 文本（下标 0 不用） }
    FCompon: TBytes;
    FElems: TSMElements;
    FContents: TSMContents;
    FOrder: TIntArray;
    FHits: TSMFindHits;
    FNextHit: Integer;
    FStale: Boolean;
    FDetailsShown: Boolean;
    FApplyingDef: Boolean;
    FLastDefName: string;
    { 运行期建的结果控件（.lfm 不动） }
    FList: TListView;
    FStatus: TLabel;
    FTitleOnly: TCheckBox;
    FBodyOnly: TCheckBox;
    procedure BuildRuntimeUi;
    procedure ShowDetails(const AShow: Boolean);
    procedure FreeData;
    function ResolveRoot: string;
    procedure LoadCollectionRoot(const ARoot: string);
    procedure LoadPool;
    function TextOf(const AMember: Integer): string;
    function BodyRecordOf(const ASlot: Integer): Integer;
    function BuildSpec: TSMFindSpec;
    function RunSearch(ASelectFirst: Boolean): Integer;
    procedure FillList;
    procedure UpdateStatus(const AMsg: string);
    function SelectNextHit: Boolean;
    procedure JumpToSlot(const ASlot: Integer);
    procedure FillResult(const AHit: TSMFindHit; const ARow: Integer);
    { 运行期控件的回调 }
    procedure ListDblClick(Sender: TObject);
    procedure ListSelect(Sender: TObject; AItem: TListItem; AChange: TItemChange);
    procedure ScopeChanged(Sender: TObject);
    { 搜索定义（存在 exe 同目录的 sm19find.ini 里） }
    function DefinitionsFile: string;
    procedure LoadDefinitions;
    procedure ApplyDefinition(const AName: string);
    procedure SaveDefinition(const AName: string);
    procedure DeleteDefinition(const AName: string);
  public
    { 测试/宿主用：显式打开一个集合（不填则自动解析） }
    procedure OpenCollection(const ARoot: string);
    function HitCount: Integer;
    function HitAt(const AIndex: Integer): TSMFindHit;
    { 供自动化：按当前控件内容检索并返回命中数 }
    function Search: Integer;
    { 搜索范围开关（Titles only / Bodies only）}
    procedure SetScope(const ATitlesOnly, ABodiesOnly: Boolean);
    function GetTitlesOnly: Boolean;
    function GetBodiesOnly: Boolean;
    property TitlesOnly: Boolean read GetTitlesOnly;
    property BodiesOnly: Boolean read GetBodiesOnly;
    property Collection: TSMCollection read FCollection;
  end;

var
  MyFindDlg: TMyFindDlg;

{ 纯函数，测试用：ASCII 大小写无关比较 / 整词匹配 / 单行片段 }
function FindLowerAscii(const S: string): string;
function FindPos(const Hay, Needle: string; ACaseSensitive, AWholeWord: Boolean): Integer;
function FindSnippet(const Text, Needle: string; ACaseSensitive: Boolean): string;
function FindTypeName(const AKind: Byte): string;

implementation

{$R *.lfm}

uses
  uElWind;   { 只在实现段引用：ElWind 是全局元素窗口，双击结果要跳过去 }

{ ------------------------------------------------------------------ 纯函数 }

function FindLowerAscii(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := S;
  for i := 1 to Length(Result) do
  begin
    c := Result[i];
    if (c >= 'A') and (c <= 'Z') then
      Result[i] := Chr(Ord(c) + 32);
  end;
end;

function IsWordByte(const C: Char): Boolean;
begin
  Result := (C >= '0') and (C <= '9');
  if not Result then
    Result := (C >= 'A') and (C <= 'Z');
  if not Result then
    Result := (C >= 'a') and (C <= 'z');
  { 高位字节一律算单词字符：UTF-8 多字节序列里任何一字节都不是边界 }
  if not Result then
    Result := Byte(C) >= 128;
end;

function FindPos(const Hay, Needle: string; ACaseSensitive, AWholeWord: Boolean): Integer;
var
  h, n, i, j: Integer;
  hc, nc: Char;
  ok: Boolean;
begin
  Result := 0;
  n := Length(Needle);
  h := Length(Hay);
  if (n = 0) or (n > h) then
    Exit;
  for i := 1 to h - n + 1 do
  begin
    ok := True;
    for j := 1 to n do
    begin
      hc := Hay[i + j - 1];
      nc := Needle[j];
      if not ACaseSensitive then
      begin
        if (hc >= 'A') and (hc <= 'Z') then
          hc := Chr(Ord(hc) + 32);
        if (nc >= 'A') and (nc <= 'Z') then
          nc := Chr(Ord(nc) + 32);
      end;
      if hc <> nc then
      begin
        ok := False;
        Break;
      end;
    end;
    if not ok then
      Continue;
    if AWholeWord then
    begin
      if (i > 1) and IsWordByte(Hay[i - 1]) then
        Continue;
      if (i + n <= h) and IsWordByte(Hay[i + n]) then
        Continue;
    end;
    Exit(i);
  end;
end;

function OneLineFind(const S: string): string;
begin
  Result := StringReplace(S, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #9, ' ', [rfReplaceAll]);
  while Pos('  ', Result) > 0 do
    Result := StringReplace(Result, '  ', ' ', [rfReplaceAll]);
  Result := Trim(Result);
end;

function FindSnippet(const Text, Needle: string; ACaseSensitive: Boolean): string;
const
  CTX = 34;
var
  p, a, b: Integer;
  s: string;
begin
  s := OneLineFind(Text);
  Result := '';
  if s = '' then
    Exit;
  if Trim(Needle) = '' then
  begin
    Result := Copy(s, 1, 2 * CTX + 1);
    Exit;
  end;
  p := FindPos(s, Needle, ACaseSensitive, False);
  if p = 0 then
  begin
    Result := Copy(s, 1, 2 * CTX + 1);
    Exit;
  end;
  a := p - CTX;
  if a < 1 then
    a := 1;
  b := p + Length(Needle) + CTX;
  if b > Length(s) then
    b := Length(s);
  Result := Copy(s, a, b - a + 1);
  if a > 1 then
    Result := '...' + Result;
  if b < Length(s) then
    Result := Result + '...';
end;

function FindTypeName(const AKind: Byte): string;
begin
  case AKind of
    0: Result := 'Topic';
    1: Result := 'Item';
    4: Result := 'Concept';
  else
    Result := 'type ' + IntToStr(AKind);
  end;
end;

function UrlEncodeTerm(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    if ((c >= '0') and (c <= '9')) or ((c >= 'A') and (c <= 'Z')) or
       ((c >= 'a') and (c <= 'z')) or (c = '-') or (c = '_') or (c = '.') or (c = '~') then
      Result := Result + c
    else if c = ' ' then
      Result := Result + '+'
    else
      Result := Result + '%' + IntToHex(Byte(c), 2);
  end;
end;

function IsCollectionRoot(const ARoot: string): Boolean;
begin
  Result := (Trim(ARoot) <> '') and DirectoryExists(IncludeTrailingPathDelimiter(ARoot) + 'info');
end;

{ ------------------------------------------------------------------ 数据 }

procedure TMyFindDlg.FreeData;
begin
  FreeAndNil(FCollection);
  SetLength(FTexts, 0);
  SetLength(FCompon, 0);
  SetLength(FElems, 0);
  SetLength(FContents, 0);
  SetLength(FOrder, 0);
  SetLength(FHits, 0);
  FNextHit := -1;
  FStale := True;
end;

function TMyFindDlg.ResolveRoot: string;
var
  ini: TIniFile;
  s, nm: string;
begin
  { 1) 全局默认集合（smactions.CollectionRootFor 也走这个） }
  Result := CollectionRootFor(Self);
  if IsCollectionRoot(Result) then
    Exit;
  Result := '';
  { 2) Contents 窗口最近打开的集合（sm19contents.ini） }
  s := ExtractFilePath(ParamStr(0)) + 'sm19contents.ini';
  if FileExists(s) then
  begin
    ini := TIniFile.Create(s);
    try
      s := ini.ReadString('Contents', 'Root', '');
    finally
      ini.Free;
    end;
    if IsCollectionRoot(s) then
      Exit(s);
  end;
  { 3) 元素窗口已经装着的集合：标题形如
       'Element Window - EXTEST - slot 7/13 - Topic'
     名字能解析出来但完整路径拿不到（FCollection 是私有的），所以只按名字
     去两个已知的集合根目录下面找。 }
  if ElWind <> nil then
  begin
    nm := ElWind.Caption;
    if Pos(' - ', nm) > 0 then
    begin
      nm := Copy(nm, Pos(' - ', nm) + 3, MaxInt);
      if Pos(' - ', nm) > 0 then
        nm := Copy(nm, 1, Pos(' - ', nm) - 1);
      nm := Trim(nm);
      if nm <> '' then
      begin
        if IsCollectionRoot('C:\supermemo\systems\' + nm) then
          Exit('C:\supermemo\systems\' + nm);
        if IsCollectionRoot('F:\SMCollections\' + nm) then
          Exit('F:\SMCollections\' + nm);
      end;
    end;
  end;
end;

procedure TMyFindDlg.LoadPool;
var
  recs: TSMTextRecords;
  i, n: Integer;
begin
  SetLength(FTexts, 0);
  if FCollection = nil then
    Exit;
  recs := FCollection.TextPool('Text');
  n := 0;
  for i := 0 to High(recs) do
    if recs[i].A > n then
      n := recs[i].A;
  SetLength(FTexts, n + 2);
  for i := 0 to High(recs) do
    if (recs[i].A >= 0) and (recs[i].A < Length(FTexts)) then
      FTexts[recs[i].A] := recs[i].Text;
end;

function TMyFindDlg.TextOf(const AMember: Integer): string;
begin
  if (AMember >= 0) and (AMember < Length(FTexts)) then
    Result := FTexts[AMember]
  else
    Result := '';
end;

function TMyFindDlg.BodyRecordOf(const ASlot: Integer): Integer;
begin
  Result := 0;
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  if FElems[ASlot - 1].ComponPos < 0 then
    Exit;
  Result := FirstHtmlRegistryId(FCompon, FElems[ASlot - 1].ComponPos);
  if Result < 0 then
    Result := 0;
end;

procedure TMyFindDlg.OpenCollection(const ARoot: string);
begin
  LoadCollectionRoot(ARoot);
end;

procedure TMyFindDlg.LoadCollectionRoot(const ARoot: string);
var
  c: TSMCollection;
begin
  FreeData;
  if Trim(ARoot) = '' then
    Exit;
  c := TSMCollection.Create(ARoot);
  try
    { alg17 矩阵缺失时 Load 返回 False，但 Elements/Contents 仍然可读 }
    c.Load;
    FCollection := c;
    FElems := c.Elements;
    FContents := c.Contents;
    FOrder := FlattenTree(FContents);
    FCompon := c.ComponData;
  except
    on E: Exception do
    begin
      c.Free;
      FCollection := nil;
      UpdateStatus('cannot read collection: ' + E.Message);
      Exit;
    end;
  end;
  LoadPool;
end;

{ ------------------------------------------------------------------ UI }

procedure TMyFindDlg.BuildRuntimeUi;
begin
  { 结果列表：放在折叠出来的下半区（Bevel1 之下） }
  FList := TListView.Create(Self);
  FList.Parent := Self;
  FList.Name := 'ResultList';
  FList.Left := 8;
  FList.Top := 146;
  FList.Width := 630;
  FList.Height := 386;
  FList.ViewStyle := vsReport;
  FList.RowSelect := True;
  FList.HideSelection := False;
  FList.ReadOnly := True;
  FList.GridLines := True;
  FList.TabOrder := 20;
  FList.Columns.Add;
  FList.Columns[0].Caption := 'Slot';
  FList.Columns[0].Width := 52;
  FList.Columns.Add;
  FList.Columns[1].Caption := 'Tree';
  FList.Columns[1].Width := 52;
  FList.Columns.Add;
  FList.Columns[2].Caption := 'Type';
  FList.Columns[2].Width := 72;
  FList.Columns.Add;
  FList.Columns[3].Caption := 'Match';
  FList.Columns[3].Width := 90;
  FList.Columns.Add;
  FList.Columns[4].Caption := 'Snippet';
  FList.Columns[4].Width := 348;
  FList.OnDblClick := @ListDblClick;
  FList.OnChange := @ListSelect;

  { 状态行：显示命中数与当前检索条件摘要 }
  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Name := 'StatusLine';
  FStatus.Left := 8;
  FStatus.Top := 538;
  FStatus.Width := 630;
  FStatus.Height := 16;
  FStatus.Caption := 'Ready.';

  { 只搜标题 / 只搜正文（原版靠 AND/OR 面板表达，这里给两个开关） }
  FTitleOnly := TCheckBox.Create(Self);
  FTitleOnly.Parent := Self;
  FTitleOnly.Name := 'TitleOnlyBox';
  FTitleOnly.Left := 14;
  FTitleOnly.Top := 106;
  FTitleOnly.Width := 180;
  FTitleOnly.Caption := 'Titles only';
  FTitleOnly.OnClick := @ScopeChanged;

  FBodyOnly := TCheckBox.Create(Self);
  FBodyOnly.Parent := Self;
  FBodyOnly.Name := 'BodyOnlyBox';
  FBodyOnly.Left := 200;
  FBodyOnly.Top := 106;
  FBodyOnly.Width := 180;
  FBodyOnly.Caption := 'Bodies only';
  FBodyOnly.OnClick := @ScopeChanged;

  ShowDetails(False);
end;

{ 折叠 AND/OR/NOT 面板（原版 << Details 的语义：折叠 = 显示结果） }
procedure TMyFindDlg.ShowDetails(const AShow: Boolean);
begin
  FDetailsShown := AShow;
  Label2.Visible := AShow;
  Label3.Visible := AShow;
  Label4.Visible := AShow;
  MustFindList.Visible := AShow;
  MayFindList.Visible := AShow;
  MustNotFindList.Visible := AShow;
  SearchDefinitions.Visible := AShow;
  Delete.Visible := AShow;
  LastUsed.Visible := AShow;
  Save.Visible := AShow;
  Google.Visible := AShow;
  if FList <> nil then
    FList.Visible := not AShow;
  if Details <> nil then
  begin
    if AShow then
      Details.Caption := '>> &Details'
    else
      Details.Caption := '<< &Details';
  end;
end;

procedure TMyFindDlg.UpdateStatus(const AMsg: string);
begin
  if FStatus <> nil then
    FStatus.Caption := AMsg;
end;

procedure TMyFindDlg.FillResult(const AHit: TSMFindHit; const ARow: Integer);
var
  it: TListItem;
begin
  if (FList = nil) or (ARow < 0) then
    Exit;
  while FList.Items.Count <= ARow do
    FList.Items.Add;
  it := FList.Items[ARow];
  it.Caption := IntToStr(AHit.Slot);
  while it.SubItems.Count < 4 do
    it.SubItems.Add('');
  it.SubItems[0] := IntToStr(AHit.TreeIndex);
  it.SubItems[1] := FindTypeName(AHit.Kind);
  it.SubItems[2] := AHit.Where;
  it.SubItems[3] := AHit.Snippet;
end;

procedure TMyFindDlg.FillList;
var
  i: Integer;
begin
  if FList = nil then
    Exit;
  FList.Items.BeginUpdate;
  try
    FList.Items.Clear;
    for i := 0 to High(FHits) do
      FillResult(FHits[i], i);
  finally
    FList.Items.EndUpdate;
  end;
end;

{ ------------------------------------------------------------------ 检索 }

function TMyFindDlg.BuildSpec: TSMFindSpec;
var
  i: Integer;

  procedure AddLine(var A: TSMStrArray; const AText: string);
  var
    k: Integer;
    line: string;
  begin
    line := Trim(AText);
    if line = '' then
      Exit;
    k := Length(A);
    SetLength(A, k + 1);
    A[k] := line;
  end;

begin
  Result.CaseSensitive := MatchingCase.Checked;
  Result.WholeWord := MatchingWords.Checked;
  Result.SearchTitle := not FBodyOnly.Checked;
  Result.SearchBody := not FTitleOnly.Checked;
  if FTitleOnly.Checked and FBodyOnly.Checked then
  begin
    { 两个都勾 = 搜索范围为空，按「都搜」处理，别让用户得到 0 结果 }
    Result.SearchTitle := True;
    Result.SearchBody := True;
  end;
  SetLength(Result.AndTerms, 0);
  SetLength(Result.OrTerms, 0);
  SetLength(Result.NotTerms, 0);

  AddLine(Result.AndTerms, FindText.Text);
  for i := 0 to MustFindList.Lines.Count - 1 do
    AddLine(Result.AndTerms, MustFindList.Lines[i]);
  for i := 0 to MayFindList.Lines.Count - 1 do
    AddLine(Result.OrTerms, MayFindList.Lines[i]);
  for i := 0 to MustNotFindList.Lines.Count - 1 do
    AddLine(Result.NotTerms, MustNotFindList.Lines[i]);
end;

{ 对一条元素跑「必含 / 或 / 排除」三组条件。命中返回 True。 }
function SpecMatches(const Spec: TSMFindSpec; const Title, Body: string;
  out AWhere, ASnippet: string): Boolean;
var
  i: Integer;
  inTitle, inBody, orOk: Boolean;
  need: string;

  function Hit(const Hay, Term: string): Boolean;
  begin
    Result := FindPos(Hay, Term, Spec.CaseSensitive, Spec.WholeWord) > 0;
  end;

begin
  Result := False;
  AWhere := '';
  ASnippet := '';
  need := '';
  orOk := Length(Spec.OrTerms) = 0;

  { AND 组：每一行都要在（标题或正文）里出现 }
  for i := 0 to High(Spec.AndTerms) do
  begin
    inTitle := Spec.SearchTitle and Hit(Title, Spec.AndTerms[i]);
    inBody := (not inTitle) and Spec.SearchBody and Hit(Body, Spec.AndTerms[i]);
    if not (inTitle or inBody) then
      Exit;
    if need = '' then
      need := Spec.AndTerms[i];
  end;

  { OR 组：至少一行出现 }
  if not orOk then
    for i := 0 to High(Spec.OrTerms) do
    begin
      inTitle := Spec.SearchTitle and Hit(Title, Spec.OrTerms[i]);
      inBody := (not inTitle) and Spec.SearchBody and Hit(Body, Spec.OrTerms[i]);
      if inTitle or inBody then
      begin
        orOk := True;
        if need = '' then
          need := Spec.OrTerms[i];
        Break;
      end;
    end;
  if not orOk then
    Exit;

  { NOT 组：任何一行出现就排除 }
  for i := 0 to High(Spec.NotTerms) do
  begin
    if Spec.SearchTitle and Hit(Title, Spec.NotTerms[i]) then
      Exit;
    if Spec.SearchBody and Hit(Body, Spec.NotTerms[i]) then
      Exit;
  end;

  { 命中位置与片段 }
  inTitle := (need <> '') and Spec.SearchTitle and Hit(Title, need);
  inBody := (need <> '') and Spec.SearchBody and Hit(Body, need);
  if inTitle and inBody then
    AWhere := 'title+body'
  else if inTitle then
    AWhere := 'title'
  else if inBody then
    AWhere := 'body'
  else
    AWhere := 'any';
  if inTitle then
    ASnippet := FindSnippet(Title, need, Spec.CaseSensitive)
  else if inBody then
    ASnippet := FindSnippet(Body, need, Spec.CaseSensitive)
  else
    ASnippet := FindSnippet(Title + ' ' + Body, need, Spec.CaseSensitive);
  Result := True;
end;

function TMyFindDlg.RunSearch(ASelectFirst: Boolean): Integer;
var
  spec: TSMFindSpec;
  i, slot, n: Integer;
  title, body, where_, snip: string;
  treeOf: TIntArray;
  el: TSMElement;
begin
  SetLength(FHits, 0);
  FNextHit := -1;
  FStale := False;
  if FCollection = nil then
  begin
    FillList;
    UpdateStatus('No collection open.');
    Result := 0;
    Exit;
  end;

  spec := BuildSpec;
  if (Length(spec.AndTerms) = 0) and (Length(spec.OrTerms) = 0) then
  begin
    FillList;
    UpdateStatus('Enter a phrase to find (Find text, Must find, or May find).');
    Result := 0;
    Exit;
  end;

  { 树序：FlattenTree 给出顺序，槽位 -> 树序 反查表 }
  SetLength(treeOf, Length(FElems) + 1);
  for i := 0 to High(FOrder) do
  begin
    slot := FOrder[i];
    if (slot >= 1) and (slot < Length(treeOf)) then
      treeOf[slot] := i + 1;
  end;

  n := 0;
  for i := 0 to High(FOrder) do
  begin
    slot := FOrder[i];
    if (slot < 1) or (slot > Length(FElems)) then
      Continue;
    el := FElems[slot - 1];
    if el.TitleId < 0 then
      Continue;                        { 空槽 / 已删除元素不参与检索 }
    title := TextOf(el.TitleId);
    body := '';
    if el.ComponPos >= 0 then
      body := StripTags(TextOf(BodyRecordOf(slot)));
    if not SpecMatches(spec, title, body, where_, snip) then
      Continue;
    SetLength(FHits, n + 1);
    FHits[n].Slot := slot;
    FHits[n].TreeIndex := treeOf[slot];
    FHits[n].Kind := el.ElementType;
    FHits[n].Where := where_;
    FHits[n].Snippet := snip;
    FHits[n].TitleId := el.TitleId;
    FHits[n].BodyId := BodyRecordOf(slot);
    Inc(n);
  end;

  FillList;
  UpdateStatus(Format('%d element(s) found in %s', [n, FCollection.Name]));
  if (n > 0) and ASelectFirst then
  begin
    FNextHit := 0;
    if FList <> nil then
      FList.ItemIndex := 0;
  end;
  Result := n;
end;

function TMyFindDlg.Search: Integer;
begin
  Result := RunSearch(True);
end;

procedure TMyFindDlg.SetScope(const ATitlesOnly, ABodiesOnly: Boolean);
begin
  if FTitleOnly <> nil then
    FTitleOnly.Checked := ATitlesOnly;
  if FBodyOnly <> nil then
    FBodyOnly.Checked := ABodiesOnly;
  FStale := True;
end;

function TMyFindDlg.GetTitlesOnly: Boolean;
begin
  Result := (FTitleOnly <> nil) and FTitleOnly.Checked;
end;

function TMyFindDlg.GetBodiesOnly: Boolean;
begin
  Result := (FBodyOnly <> nil) and FBodyOnly.Checked;
end;

function TMyFindDlg.HitCount: Integer;
begin
  Result := Length(FHits);
end;

function TMyFindDlg.HitAt(const AIndex: Integer): TSMFindHit;
begin
  Result.Slot := 0;
  Result.TreeIndex := 0;
  Result.Kind := 0;
  Result.Where := '';
  Result.Snippet := '';
  Result.TitleId := -1;
  Result.BodyId := 0;
  if (AIndex >= 0) and (AIndex <= High(FHits)) then
    Result := FHits[AIndex];
end;

function TMyFindDlg.SelectNextHit: Boolean;
begin
  Result := False;
  if Length(FHits) = 0 then
    Exit;
  Inc(FNextHit);
  if FNextHit >= Length(FHits) then
    FNextHit := 0;
  if FList <> nil then
  begin
    FList.ItemIndex := FNextHit;
    if FList.Selected <> nil then
      FList.Selected.MakeVisible(False);
  end;
  JumpToSlot(FHits[FNextHit].Slot);
  UpdateStatus(Format('element %d/%d: slot %d (%s)',
    [FNextHit + 1, Length(FHits), FHits[FNextHit].Slot, FHits[FNextHit].Where]));
  Result := True;
end;

procedure TMyFindDlg.JumpToSlot(const ASlot: Integer);
var
  needLoad: Boolean;
begin
  if ElWind = nil then
  begin
    UpdateStatus('Element window is not available in this build.');
    Exit;
  end;
  needLoad := True;
  if FCollection <> nil then
  begin
    { 元素窗口的标题里有集合名：同名就不重装，免得把它的当前位置冲掉 }
    if Pos(FCollection.Name, ElWind.Caption) > 0 then
      needLoad := False;
  end;
  try
    if needLoad and (FCollection <> nil) then
      ElWind.LoadCollection(FCollection.Root);
    ElWind.Show;
    ElWind.ShowElement(ASlot);
    ElWind.BringToFront;
  except
    on E: Exception do
      UpdateStatus('cannot show slot ' + IntToStr(ASlot) + ': ' + E.Message);
  end;
end;

{ ------------------------------------------------------------------ 搜索定义 }

function TMyFindDlg.DefinitionsFile: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + 'sm19find.ini';
end;

procedure RememberLine(ini: TIniFile; const ASection, APrefix: string; const ALines: TStrings);
var
  i: Integer;
begin
  ini.WriteInteger(ASection, APrefix + 'Count', ALines.Count);
  for i := 0 to ALines.Count - 1 do
    ini.WriteString(ASection, APrefix + IntToStr(i), ALines[i]);
end;

procedure ReadBackLines(ini: TIniFile; const ASection, APrefix: string; ALines: TStrings);
var
  i, n: Integer;
begin
  ALines.Clear;
  n := ini.ReadInteger(ASection, APrefix + 'Count', 0);
  for i := 0 to n - 1 do
    ALines.Add(ini.ReadString(ASection, APrefix + IntToStr(i), ''));
end;

procedure TMyFindDlg.LoadDefinitions;
var
  ini: TIniFile;
  i, n: Integer;
  defName: string;
begin
  SearchDefinitions.Items.Clear;
  SearchDefinitions.Items.Add('Recent searches');
  if not FileExists(DefinitionsFile) then
    Exit;
  ini := TIniFile.Create(DefinitionsFile);
  try
    n := ini.ReadInteger('Searches', 'Count', 0);
    for i := 0 to n - 1 do
    begin
      defName := ini.ReadString('Searches', 'Name' + IntToStr(i), '');
      if defName <> '' then
        SearchDefinitions.Items.Add(defName);
    end;
  finally
    ini.Free;
  end;
end;

procedure TMyFindDlg.ApplyDefinition(const AName: string);
var
  ini: TIniFile;
  sec: string;
begin
  if (AName = '') or (AName = 'Recent searches') then
    Exit;
  if not FileExists(DefinitionsFile) then
    Exit;
  FApplyingDef := True;
  ini := TIniFile.Create(DefinitionsFile);
  try
    sec := 'Def.' + AName;
    if not ini.SectionExists(sec) then
      Exit;
    FindText.Text := ini.ReadString(sec, 'FindText', '');
    MatchingCase.Checked := ini.ReadBool(sec, 'MatchCase', False);
    MatchingWords.Checked := ini.ReadBool(sec, 'MatchWord', False);
    FTitleOnly.Checked := ini.ReadBool(sec, 'TitleOnly', False);
    FBodyOnly.Checked := ini.ReadBool(sec, 'BodyOnly', False);
    ReadBackLines(ini, sec, 'And', MustFindList.Lines);
    ReadBackLines(ini, sec, 'Or', MayFindList.Lines);
    ReadBackLines(ini, sec, 'Not', MustNotFindList.Lines);
    FLastDefName := AName;
  finally
    ini.Free;
    FApplyingDef := False;
  end;
  FStale := True;
  UpdateStatus('search definition loaded: ' + AName);
end;

procedure TMyFindDlg.SaveDefinition(const AName: string);
var
  ini: TIniFile;
  i, n: Integer;
  sec, defName: string;
  names: TStringList;
begin
  defName := Trim(AName);
  if defName = '' then
    defName := 'Search ' + FormatDateTime('mm-dd hh:nn', Now);
  ini := TIniFile.Create(DefinitionsFile);
  names := TStringList.Create;
  try
    sec := 'Def.' + defName;
    ini.WriteString(sec, 'FindText', FindText.Text);
    ini.WriteBool(sec, 'MatchCase', MatchingCase.Checked);
    ini.WriteBool(sec, 'MatchWord', MatchingWords.Checked);
    ini.WriteBool(sec, 'TitleOnly', FTitleOnly.Checked);
    ini.WriteBool(sec, 'BodyOnly', FBodyOnly.Checked);
    RememberLine(ini, sec, 'And', MustFindList.Lines);
    RememberLine(ini, sec, 'Or', MayFindList.Lines);
    RememberLine(ini, sec, 'Not', MustNotFindList.Lines);

    n := ini.ReadInteger('Searches', 'Count', 0);
    for i := 0 to n - 1 do
      names.Add(ini.ReadString('Searches', 'Name' + IntToStr(i), ''));
    if names.IndexOf(defName) < 0 then
      names.Add(defName);
    ini.WriteInteger('Searches', 'Count', names.Count);
    for i := 0 to names.Count - 1 do
      ini.WriteString('Searches', 'Name' + IntToStr(i), names[i]);
    FLastDefName := defName;
  finally
    names.Free;
    ini.Free;
  end;
  LoadDefinitions;
  SearchDefinitions.Text := defName;
  UpdateStatus('search definition saved: ' + defName);
end;

procedure TMyFindDlg.DeleteDefinition(const AName: string);
var
  ini: TIniFile;
  i, n: Integer;
  names: TStringList;
  s: string;
begin
  if (AName = '') or (AName = 'Recent searches') then
    Exit;
  if not FileExists(DefinitionsFile) then
    Exit;
  ini := TIniFile.Create(DefinitionsFile);
  names := TStringList.Create;
  try
    ini.EraseSection('Def.' + AName);
    n := ini.ReadInteger('Searches', 'Count', 0);
    for i := 0 to n - 1 do
    begin
      s := ini.ReadString('Searches', 'Name' + IntToStr(i), '');
      if s <> AName then
        names.Add(s);
    end;
    ini.WriteInteger('Searches', 'Count', names.Count);
    for i := 0 to names.Count - 1 do
      ini.WriteString('Searches', 'Name' + IntToStr(i), names[i]);
  finally
    names.Free;
    ini.Free;
  end;
  LoadDefinitions;
  SearchDefinitions.Text := 'Recent searches';
  UpdateStatus('search definition deleted: ' + AName);
end;

{ ------------------------------------------------------------------ 事件 }

procedure TMyFindDlg.FormCreate(Sender: TObject);
var
  root: string;
begin
  BuildRuntimeUi;
  LoadDefinitions;
  root := ResolveRoot;
  if IsCollectionRoot(root) then
  begin
    LoadCollectionRoot(root);
    if FCollection <> nil then
      UpdateStatus(Format('%s: %d element(s), %d live in tree.',
        [FCollection.Name, Length(FElems), Length(FOrder)]));
  end
  else
    UpdateStatus('No collection open: open one from Contents / --open.');
end;

procedure TMyFindDlg.FormShow(Sender: TObject);
begin
  if FindText.CanFocus then
    FindText.SetFocus;
  if FindText.SelLength = 0 then
    FindText.SelectAll;
end;

procedure TMyFindDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
var
  ini: TIniFile;
begin
  { 搜索定义是显式 Save 的；这里只把「最近使用」记住 }
  if FLastDefName = '' then
    Exit;
  ini := TIniFile.Create(DefinitionsFile);
  try
    ini.WriteString('Searches', 'LastUsed', FLastDefName);
  finally
    ini.Free;
  end;
end;

procedure TMyFindDlg.FindNextBtnClick(Sender: TObject);
begin
  { 条件没变就走到下一条命中；变了就重新检索 }
  if FStale or (Length(FHits) = 0) then
    RunSearch(True)
  else
    SelectNextHit;
end;

procedure TMyFindDlg.CancelClick(Sender: TObject);
begin
  Close;
end;

procedure TMyFindDlg.Close1Click(Sender: TObject);
begin
  Close;
end;

procedure TMyFindDlg.DetailsClick(Sender: TObject);
begin
  ShowDetails(not FDetailsShown);
  if FDetailsShown then
    UpdateStatus('AND / OR / NOT search options')
  else
    UpdateStatus(Format('%d element(s) in the result list.', [Length(FHits)]));
end;

procedure TMyFindDlg.DeleteClick(Sender: TObject);
begin
  DeleteDefinition(SearchDefinitions.Text);
end;

procedure TMyFindDlg.Edittext1Click(Sender: TObject);
begin
  FindText.SetFocus;
  FindText.SelectAll;
end;

procedure TMyFindDlg.EditANDtext1Click(Sender: TObject);
begin
  ShowDetails(True);
  MustFindList.SetFocus;
end;

procedure TMyFindDlg.EditORtext1Click(Sender: TObject);
begin
  ShowDetails(True);
  MayFindList.SetFocus;
end;

procedure TMyFindDlg.EditNOTtext1Click(Sender: TObject);
begin
  ShowDetails(True);
  MustNotFindList.SetFocus;
end;

procedure TMyFindDlg.GoogleClick(Sender: TObject);
var
  q: string;
begin
  q := Trim(FindText.Text);
  if q = '' then
    q := Trim(MustFindList.Text);
  if q = '' then
  begin
    UpdateStatus('Nothing to search for on the web.');
    Exit;
  end;
  q := 'https://www.google.com/search?q=' + UrlEncodeTerm(q);
  if not OpenURL(q) then
    UpdateStatus('cannot open ' + q)
  else
    UpdateStatus('opened ' + q);
end;

procedure TMyFindDlg.InvChangeMatchcase1Click(Sender: TObject);
begin
  MatchingCase.Checked := not MatchingCase.Checked;
  FStale := True;
  if MatchingCase.Checked then
    UpdateStatus('match case = on')
  else
    UpdateStatus('match case = off');
end;

procedure TMyFindDlg.InvEitFindtext1Click(Sender: TObject);
begin
  FindText.SetFocus;
  FindText.SelectAll;
end;

procedure TMyFindDlg.LastUsedClick(Sender: TObject);
var
  ini: TIniFile;
  defName: string;
begin
  if not FileExists(DefinitionsFile) then
  begin
    UpdateStatus('no saved search definitions yet.');
    Exit;
  end;
  ini := TIniFile.Create(DefinitionsFile);
  try
    defName := ini.ReadString('Searches', 'LastUsed', '');
    if (defName = '') and (ini.ReadInteger('Searches', 'Count', 0) > 0) then
      defName := ini.ReadString('Searches', 'Name0', '');
  finally
    ini.Free;
  end;
  if defName = '' then
    UpdateStatus('no saved search definitions yet.')
  else
  begin
    SearchDefinitions.Text := defName;
    ApplyDefinition(defName);
  end;
end;

procedure TMyFindDlg.MIChooseDefinitionClick(Sender: TObject);
begin
  ShowDetails(True);
  LoadDefinitions;
  SearchDefinitions.SetFocus;
  if SearchDefinitions.Items.Count > 1 then
    SearchDefinitions.DroppedDown := True;
end;

procedure TMyFindDlg.SaveClick(Sender: TObject);
begin
  SaveDefinition(SearchDefinitions.Text);
  ShowDetails(False);
end;

procedure TMyFindDlg.SearchDefinitionsChange(Sender: TObject);
begin
  if FApplyingDef then
    Exit;
  ApplyDefinition(SearchDefinitions.Text);
end;

{ 运行期控件的回调（不能在 .lfm 里挂，所以这里挂方法） }

procedure TMyFindDlg.ListDblClick(Sender: TObject);
begin
  if (FList = nil) or (FList.ItemIndex < 0) then
    Exit;
  if FList.ItemIndex > High(FHits) then
    Exit;
  FNextHit := FList.ItemIndex;
  JumpToSlot(FHits[FNextHit].Slot);
  UpdateStatus(Format('jumped to slot %d (%s)', [FHits[FNextHit].Slot,
    FHits[FNextHit].Where]));
end;

procedure TMyFindDlg.ListSelect(Sender: TObject; AItem: TListItem; AChange: TItemChange);
begin
  if (FList = nil) or (FList.ItemIndex < 0) or (FList.ItemIndex > High(FHits)) then
    Exit;
  UpdateStatus(Format('slot %d  %s  %s', [FHits[FList.ItemIndex].Slot,
    FindTypeName(FHits[FList.ItemIndex].Kind), FHits[FList.ItemIndex].Snippet]));
end;

procedure TMyFindDlg.ScopeChanged(Sender: TObject);
var
  scope: string;
begin
  FStale := True;
  if FTitleOnly.Checked and not FBodyOnly.Checked then
    scope := 'titles only'
  else if FBodyOnly.Checked and not FTitleOnly.Checked then
    scope := 'bodies only'
  else
    scope := 'titles + bodies';
  UpdateStatus('scope: ' + scope);
end;

initialization
  if GetClass('TMyFindDlg') = nil then
    RegisterClass(TMyFindDlg);

end.
