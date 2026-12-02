unit uBrImp;
{ R13：Web Import（批量导入）菜单接线。

  原版这个窗口从浏览器采集已打开标签页，再按行选择 text/link/html/parse/
  images/ignore 模式，最后 Import 一次性建成元素。本版没有浏览器通道，
  所以这一轮把「文档清单 → 真建元素」整条链路做实：

    · 清单来源：窗体接受**拖放文件**（FormCreate 里挂 OnDropFiles），
      启动时还会读集合根目录下的 webimport.txt（每行 `模式|来源|标题`，
      见 LoadSourceList）。浏览器采集按钮（Collect）保持 DispatchAction。
    · 每行 6 列：勾选 / 来源 / 模式 / 标题 / 浏览器动作 / 状态。
      工具栏与右键菜单真的改这些单元格，全选/删除/预览/生成标题都真操作控件。
    · Import 调 smbatchimp.ImportDocuments：真的写 info\ElementInfo.dat、
      info\contents.dat、info\compon.dat、registry\Text.*、elements\<slot>.HTM，
      两阶段提交。建完把每个槽位写回「状态」列。
    · 格式选项真的影响结果：Location 决定父节点（新节点 / 根 / 当前元素），
      Create concept 决定新节点是 Concept(4) 还是 Topic(0)，标题取文档标题
      或手填 TitleEdit。
    · Filter duplicates 真的扫描 registry\Text.rtx 里的正文/标题并删掉重复行。
    · 优先级区间只做校验与持久化（原版用它安排自动导入的调度；这一版
      导入的 Topic 不进学习队列，所以不假装用它排序）。

  保持 DispatchAction 的入口（详见各 handler 注释）都是本版确实做不到的：
  浏览器进程交互与「切到元素窗口」的跨窗口导航。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions,
  smsettings, smactivectx, smcollection, smregistryops, smbatchimp;

type
  TBrImpRowArray = array of Integer;

  TBrImp = class(TForm)
    ConceptGroupLabel: TLabel;
    Label3: TLabel;
    PriorityGroup: TGroupBox;
    Label1: TLabel;
    Label2: TLabel;
    MinPriorEdit: TEdit;
    MaxPriorEdit: TEdit;
    StringGrid1: TStringGrid;
    ImportBtn: TBitBtn;
    CollectBtn: TBitBtn;
    ToolBar1: TToolBar;
    SetLinks: TToolButton;
    SetTextMode: TToolButton;
    ParseBtn: TToolButton;
    IgnoreAllBtn: TToolButton;
    KeepBrowsersBtn: TToolButton;
    CloseAllBtn: TToolButton;
    FilterDuplicatesBtn: TToolButton;
    ToolButton1: TToolButton;
    ToolButton4: TToolButton;
    GenerateTitleBtn: TToolButton;
    ToolButton3: TToolButton;
    Label4: TLabel;
    YouTubeBtn: TToolButton;
    WikiBtn: TToolButton;
    SMButton: TToolButton;
    PDFBtn: TToolButton;
    ImgBtn: TToolButton;
    ImportLocation: TRadioGroup;
    CreateConceptBox: TCheckBox;
    ImageLocation: TRadioGroup;
    ConceptEdit: TEdit;
    TitleEdit: TEdit;
    TheMemo: TMemo;
    HelpBtn: TButton;
    PopUpMenu_Ctl: TPopupMenu;
    MIText: TMenuItem;
    Link1: TMenuItem;
    HTML1: TMenuItem;
    Parse1: TMenuItem;
    Images1: TMenuItem;
    N2: TMenuItem;
    Ignore1: TMenuItem;
    MIKeep: TMenuItem;
    MICloseBrowser: TMenuItem;
    N3: TMenuItem;
    MIView: TMenuItem;
    MIViewInBrowser: TMenuItem;
    ViewinSuperMemo1: TMenuItem;
    MISelectall: TMenuItem;
    Delete1: TMenuItem;
    N4: TMenuItem;
    Filterduplicates1: TMenuItem;
    MIBrowseDuplicates: TMenuItem;
    MIPriorityRange: TMenuItem;
    N1: TMenuItem;
    Exist1: TMenuItem;
    N5: TMenuItem;
    InvHome1: TMenuItem;
    InvEnd1: TMenuItem;
    procedure CloseAllBtnClick(Sender: TObject);
    procedure CollectBtnClick(Sender: TObject);
    procedure ConceptEditClick(Sender: TObject);
    procedure ConceptEditEnter(Sender: TObject);
    procedure CreateConceptBoxClick(Sender: TObject);
    procedure Delete1Click(Sender: TObject);
    procedure Exist1Click(Sender: TObject);
    procedure FilterDuplicatesBtnClick(Sender: TObject);
    procedure Filterduplicates1Click(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDeactivate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormHelp(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure GenerateTitleBtnClick(Sender: TObject);
    procedure HTML1Click(Sender: TObject);
    procedure HelpBtnClick(Sender: TObject);
    procedure Ignore1Click(Sender: TObject);
    procedure IgnoreAllBtnClick(Sender: TObject);
    procedure Images1Click(Sender: TObject);
    procedure ImgBtnClick(Sender: TObject);
    procedure ImportBtnClick(Sender: TObject);
    procedure ImportLocationClick(Sender: TObject);
    procedure InvEnd1Click(Sender: TObject);
    procedure InvHome1Click(Sender: TObject);
    procedure KeepBrowsersBtnClick(Sender: TObject);
    procedure Link1Click(Sender: TObject);
    procedure MIBrowseDuplicatesClick(Sender: TObject);
    procedure MICloseBrowserClick(Sender: TObject);
    procedure MIKeepClick(Sender: TObject);
    procedure MIPriorityRangeClick(Sender: TObject);
    procedure MISelectallClick(Sender: TObject);
    procedure MITextClick(Sender: TObject);
    procedure MIViewClick(Sender: TObject);
    procedure MIViewInBrowserClick(Sender: TObject);
    procedure PDFBtnClick(Sender: TObject);
    procedure Parse1Click(Sender: TObject);
    procedure ParseClick(Sender: TObject);
    procedure PriorityGroupEnter(Sender: TObject);
    procedure SMButtonClick(Sender: TObject);
    procedure SetLinksClick(Sender: TObject);
    procedure SetTextModeClick(Sender: TObject);
    procedure StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer; ARect: TRect; AState: TGridDrawState);
    procedure StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure ToolButton4Click(Sender: TObject);
    procedure ViewinSuperMemo1Click(Sender: TObject);
    procedure WikiBtnClick(Sender: TObject);
    procedure YouTubeBtnClick(Sender: TObject);
  private
    FGridReady: Boolean;
    FCollectionRoot: string;
    { 与 uElWind.WiredAction 同一实现的私有版：真实动作已经跑完，仍然保留
      DispatchAction 调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    { 列号 }
    function ResolveRoot: string;
    procedure SetupGrid;
    procedure FormDropFiles(Sender: TObject; const AFileNames: array of string);
    function  HasDocs: Boolean;
    function  SourceOfRow(ARow: Integer): string;
    function  ModeOfRow(ARow: Integer): string;
    procedure SetCellIfChanged(ARow, ACol: Integer; const AValue: string);
    procedure SetStatus(ARow: Integer; const AStatus: string);
    procedure SetRowMode(ARow: Integer; const AMode: string);
    procedure SetSelectedMode(const AOnlySelected: Boolean; const AMode: string);
    procedure SetFlagForSelection(const AFlag: string);
    procedure SelectAllRows;
    procedure ToggleRowSelection(ARow: Integer);
    function  SelectedRowCount: Integer;
    procedure DeleteSelectedRows;
    procedure EnsureBlankRow;
    procedure AppendSource(const ASource, AMode, ATitle, AFlag: string);
    procedure LoadSourceList;
    procedure UpdateImportEnabled;
    procedure UpdateInstructions(const AText: string);
    function  PreviewRow(ARow: Integer): Boolean;
    function  PickConcept: Boolean;
    function  CollectionHasText(const ARoot, ANeedle: string): Boolean;
    function  RowDuplicateInGrid(ARow: Integer): Boolean;
    procedure FilterDuplicates;
    procedure BrowseDuplicates;
    function  AutoDetect(const APatterns: array of string; const AMode,
      ALabel: string): Integer;
    function  CurrentRow: Integer;
    function  BuildDocs(out ADocs: TSMImportDocs; out ARows: TBrImpRowArray): Integer;
    procedure ShowImportHelp;
    procedure NormalizePriorityEdits;
    procedure LayoutControls;
  public
    { 给自测/自动化用：直接喂清单并跑 ImportBtn 的真实 OnClick。 }
    function  AddDocument(const ASource, AMode, ATitle: string): Integer;
    function  RunImport: string;
    property  CollectionRoot: string read FCollectionRoot;
  end;

var
  BrImp: TBrImp;

implementation

{$R *.lfm}

const
  CR = #13;
  LF = #10;
  COL_CHECK = 0;
  COL_SOURCE = 1;
  COL_MODE = 2;
  COL_TITLE = 3;
  COL_BROWSER = 4;
  COL_STATUS = 5;

{ ------------------------------------------------------------------ 小工具 }

function RawLower(const S: RawByteString): RawByteString;
var
  i: Integer;
begin
  Result := S;
  for i := 1 to Length(Result) do
    if Result[i] in ['A'..'Z'] then
      Result[i] := Chr(Ord(Result[i]) + 32);
end;

function ReadFileBytesLocal(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(AData, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(AData[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    SetLength(AData, 0);
    Result := False;
  end;
end;

function BytesToRawLocal(const B: TBytes): RawByteString;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function ValidCollectionRoot(const ARoot: string): Boolean;
begin
  Result := (ARoot <> '') and
    FileExists(ExcludeTrailingPathDelimiter(ARoot) + PathDelim + 'info' +
      PathDelim + 'ElementInfo.dat');
end;

{ ------------------------------------------------------------------ 生命周期 }

procedure TBrImp.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TBrImp.FormCreate(Sender: TObject);
begin
  FGridReady := False;
  FCollectionRoot := ResolveRoot;
  SetupGrid;
  { 拖放文件就是本版的「采集」入口；原版走浏览器，这里走资源管理器。 }
  Self.AllowDropFiles := True;
  Self.OnDropFiles := @FormDropFiles;
  { 选项持久化（TitleEdit / MinPriorEdit / MaxPriorEdit / CreateConceptBox） }
  try
    LoadFormFromIni(Self, 'TBrImp');
  except
    { 设置文件坏掉不该挡住窗口 }
  end;
  NormalizePriorityEdits;
  LayoutControls;
  FGridReady := True;
  LoadSourceList;
  UpdateInstructions('');
  UpdateImportEnabled;
  WiredAction(Sender, 'FormCreate');
end;

procedure TBrImp.FormShow(Sender: TObject);
var
  r: string;
begin
  r := ResolveRoot;
  if ValidCollectionRoot(r) then
    FCollectionRoot := r;
  if ValidCollectionRoot(FCollectionRoot) then
    Caption := 'Web Import - ' + FCollectionRoot
  else
    Caption := 'Web Import - (no collection open)';
  UpdateImportEnabled;
  if (StringGrid1.RowCount > 1) and (StringGrid1.Cells[COL_SOURCE, 1] = '') then
    if StringGrid1.CanFocus then
      if Self.Visible and StringGrid1.CanFocus then
      StringGrid1.SetFocus;
  WiredAction(Sender, 'FormShow');
end;

procedure TBrImp.FormActivate(Sender: TObject);
begin
  { 回到窗口时刷新 Import 可用性与根目录（集合可能刚被打开/关闭） }
  if ValidCollectionRoot(ResolveRoot) then
    FCollectionRoot := ResolveRoot;
  UpdateImportEnabled;
  WiredAction(Sender, 'FormActivate');
end;

procedure TBrImp.FormDeactivate(Sender: TObject);
begin
  { 焦点离开就把选项落盘，和 smactions.OpenRebuiltForm 的 SaveFormToIni 对齐 }
  try
    SaveFormToIni(Self, 'TBrImp');
  except
  end;
  WiredAction(Sender, 'FormDeactivate');
end;

procedure TBrImp.FormDestroy(Sender: TObject);
begin
  try
    SaveFormToIni(Self, 'TBrImp');
  except
  end;
  WiredAction(Sender, 'FormDestroy');
end;

procedure TBrImp.FormResize(Sender: TObject);
begin
  LayoutControls;
  WiredAction(Sender, 'FormResize');
end;

procedure TBrImp.FormHelp(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FormHelp');
    Exit;
  end;
  ShowImportHelp;
  WiredAction(Sender, 'FormHelp');
end;

procedure TBrImp.HelpBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HelpBtnClick');
    Exit;
  end;
  ShowImportHelp;
  WiredAction(Sender, 'HelpBtnClick');
end;

procedure TBrImp.ShowImportHelp;
begin
  MessageDlg('Web import',
    'This build imports documents from files, not from a browser session.' + CR + LF +
    CR + LF +
    '1. Drag files onto this window (or drop a .txt list of paths).' + CR + LF +
    '2. The window also reads <collection>\webimport.txt at startup:' + CR + LF +
    '     mode|source|title      (mode = text/link/html/parse/images/ignore)' + CR + LF +
    '     source                 (plain path, mode defaults to text)' + CR + LF +
    '3. Right-click a row or use the toolbar to set the import mode.' + CR + LF +
    '4. Location decides where the elements go: New node / root / current element.' + CR + LF +
    '5. Import writes the elements straight into the open collection.' + CR + LF +
    CR + LF +
    'Not implemented in this reconstruction: http(s) page fetching, image import,' + CR + LF +
    'and keeping/closing browser tabs.',
    mtInformation, [mbOK], 0);
end;

procedure TBrImp.UpdateInstructions(const AText: string);
begin
  if AText <> '' then
  begin
    TheMemo.Lines.Text := AText;
    Exit;
  end;
  if TheMemo.Lines.Text = 'Text preview' then
    TheMemo.Lines.Text := '';
  if (TheMemo.Lines.Text = '') and (not HasDocs) then
    TheMemo.Lines.Text :=
      'No documents queued yet.' + CR + LF +
      CR + LF +
      'Drop files here, or put a list in:' + CR + LF +
      '  ' + FCollectionRoot + PathDelim + 'webimport.txt' + CR + LF +
      CR + LF +
      'Format:  mode|source|title' + CR + LF +
      '         source';
end;

procedure TBrImp.LayoutControls;
var
  rightCol, gridW, avail: Integer;
begin
  if (StringGrid1 = nil) or (TheMemo = nil) or (ImportBtn = nil) then
    Exit;
  avail := ClientWidth;
  rightCol := avail - 229 - 16;
  if rightCol < 640 then
    rightCol := 640;
  ImportBtn.Left := rightCol;
  HelpBtn.Left := rightCol;
  ImportLocation.Left := rightCol;
  PriorityGroup.Left := rightCol;
  CreateConceptBox.Left := rightCol + 1;
  gridW := rightCol - 8 - 356 - 16;
  if gridW < 240 then
    gridW := 240;
  StringGrid1.Left := 8;
  StringGrid1.Top := 136;
  StringGrid1.Width := gridW;
  StringGrid1.Height := ClientHeight - 136 - 8;
  TheMemo.Left := StringGrid1.Left + gridW + 8;
  TheMemo.Top := 136;
  TheMemo.Width := 356;
  TheMemo.Height := StringGrid1.Height;
end;

{ ------------------------------------------------------------------ 网格模型 }

function TBrImp.ResolveRoot: string;
var
  c: TSMCollection;
begin
  Result := '';
  { 优先用元素窗口发布出来的活动集合（smactivectx 不反向依赖窗口单元） }
  c := ActiveColl;
  if c <> nil then
    Result := c.Root;
  if not ValidCollectionRoot(Result) then
    Result := CollectionRootFor(Self);
  Result := ExcludeTrailingPathDelimiter(Trim(Result));
end;

procedure TBrImp.SetupGrid;
begin
  StringGrid1.ColCount := 6;
  StringGrid1.RowCount := 2;
  StringGrid1.FixedRows := 1;
  StringGrid1.FixedCols := 0;
  StringGrid1.Options := (StringGrid1.Options - [goRangeSelect]) + [goRowSelect];
  StringGrid1.DefaultRowHeight := 20;
  StringGrid1.ColWidths[COL_CHECK] := 30;
  StringGrid1.ColWidths[COL_SOURCE] := 480;
  StringGrid1.ColWidths[COL_MODE] := 72;
  StringGrid1.ColWidths[COL_TITLE] := 260;
  StringGrid1.ColWidths[COL_BROWSER] := 68;
  StringGrid1.ColWidths[COL_STATUS] := 240;
  StringGrid1.Cells[COL_CHECK, 0] := 'Sel';
  StringGrid1.Cells[COL_SOURCE, 0] := 'Source / URL';
  StringGrid1.Cells[COL_MODE, 0] := 'Mode';
  StringGrid1.Cells[COL_TITLE, 0] := 'Title';
  StringGrid1.Cells[COL_BROWSER, 0] := 'Browser';
  StringGrid1.Cells[COL_STATUS, 0] := 'Status';
  StringGrid1.Font.Name := 'Tahoma';
  StringGrid1.Font.Size := 9;
  StringGrid1.Cells[COL_SOURCE, 1] := '';
end;

function TBrImp.HasDocs: Boolean;
var
  row: Integer;
begin
  Result := False;
  for row := 1 to StringGrid1.RowCount - 1 do
    if Trim(StringGrid1.Cells[COL_SOURCE, row]) <> '' then
      Exit(True);
end;

function TBrImp.SourceOfRow(ARow: Integer): string;
begin
  if (ARow < 1) or (ARow >= StringGrid1.RowCount) then
    Result := ''
  else
    Result := Trim(StringGrid1.Cells[COL_SOURCE, ARow]);
end;

function TBrImp.ModeOfRow(ARow: Integer): string;
var
  m: string;
begin
  Result := smbatchimp.SM_IMPORT_TEXT;
  if (ARow < 1) or (ARow >= StringGrid1.RowCount) then
    Exit;
  m := NormalizeImportMode(StringGrid1.Cells[COL_MODE, ARow]);
  if m = '' then
    m := smbatchimp.SM_IMPORT_TEXT;
  Result := m;
end;

procedure TBrImp.SetCellIfChanged(ARow, ACol: Integer; const AValue: string);
begin
  if (ARow < 0) or (ARow >= StringGrid1.RowCount) then
    Exit;
  if StringGrid1.Cells[ACol, ARow] <> AValue then
    StringGrid1.Cells[ACol, ARow] := AValue;
end;

procedure TBrImp.SetStatus(ARow: Integer; const AStatus: string);
begin
  SetCellIfChanged(ARow, COL_STATUS, AStatus);
end;

procedure TBrImp.SetRowMode(ARow: Integer; const AMode: string);
begin
  SetCellIfChanged(ARow, COL_MODE, ImportModeDisplay(AMode));
  SetStatus(ARow, 'mode = ' + ImportModeDisplay(AMode));
end;

procedure TBrImp.SetSelectedMode(const AOnlySelected: Boolean; const AMode: string);
var
  row, n: Integer;
  useSel: Boolean;
begin
  n := 0;
  useSel := AOnlySelected and (SelectedRowCount > 0);
  for row := 1 to StringGrid1.RowCount - 1 do
  begin
    if SourceOfRow(row) = '' then
      Continue;
    if useSel and (StringGrid1.Cells[COL_CHECK, row] <> 'X') then
      Continue;
    SetRowMode(row, AMode);
    Inc(n);
  end;
  if n = 0 then
    SetStatus(CurrentRow, 'no matching row (select a row first)')
  else
    UpdateInstructions(Format('Mode "%s" applied to %d row(s).', [AMode, n]));
  UpdateImportEnabled;
end;

procedure TBrImp.SetFlagForSelection(const AFlag: string);
var
  row, n: Integer;
begin
  n := 0;
  for row := 1 to StringGrid1.RowCount - 1 do
  begin
    if SourceOfRow(row) = '' then
      Continue;
    if (SelectedRowCount > 0) and (StringGrid1.Cells[COL_CHECK, row] <> 'X') then
      Continue;
    SetCellIfChanged(row, COL_BROWSER, AFlag);
    if AFlag = 'close' then
      SetStatus(row, 'browser: to be closed (this build cannot close browsers)')
    else if AFlag = 'keep' then
      SetStatus(row, 'browser: keep open')
    else
      SetStatus(row, 'browser: -');
    Inc(n);
  end;
  UpdateInstructions(Format('Browser action "%s" recorded for %d row(s).',
    [AFlag, n]));
end;

procedure TBrImp.SelectAllRows;
var
  row: Integer;
begin
  for row := 1 to StringGrid1.RowCount - 1 do
    if SourceOfRow(row) <> '' then
      StringGrid1.Cells[COL_CHECK, row] := 'X';
  UpdateImportEnabled;
end;

procedure TBrImp.ToggleRowSelection(ARow: Integer);
begin
  if SourceOfRow(ARow) = '' then
    Exit;
  if StringGrid1.Cells[COL_CHECK, ARow] = 'X' then
    StringGrid1.Cells[COL_CHECK, ARow] := ''
  else
    StringGrid1.Cells[COL_CHECK, ARow] := 'X';
end;

function TBrImp.SelectedRowCount: Integer;
var
  row: Integer;
begin
  Result := 0;
  for row := 1 to StringGrid1.RowCount - 1 do
    if (SourceOfRow(row) <> '') and (StringGrid1.Cells[COL_CHECK, row] = 'X') then
      Inc(Result);
end;

procedure TBrImp.DeleteSelectedRows;
var
  row: Integer;
  onlyRow: Boolean;
begin
  onlyRow := SelectedRowCount = 0;
  for row := StringGrid1.RowCount - 1 downto 1 do
  begin
    if SourceOfRow(row) = '' then
      Continue;
    if onlyRow then
    begin
      if row = StringGrid1.Row then
        StringGrid1.DeleteRow(row);
    end
    else if StringGrid1.Cells[COL_CHECK, row] = 'X' then
      StringGrid1.DeleteRow(row);
  end;
  EnsureBlankRow;
  UpdateImportEnabled;
end;

procedure TBrImp.EnsureBlankRow;
var
  row: Integer;
  hasBlank: Boolean;
begin
  hasBlank := False;
  for row := 1 to StringGrid1.RowCount - 1 do
    if SourceOfRow(row) = '' then
    begin
      hasBlank := True;
      Break;
    end;
  if not hasBlank then
    StringGrid1.RowCount := StringGrid1.RowCount + 1;
end;

procedure TBrImp.AppendSource(const ASource, AMode, ATitle, AFlag: string);
var
  row: Integer;
begin
  if Trim(ASource) = '' then
    Exit;
  row := 0;
  for row := 1 to StringGrid1.RowCount - 1 do
    if SourceOfRow(row) = '' then
      Break;
  if (row < 1) or (row > StringGrid1.RowCount - 1) or (SourceOfRow(row) <> '') then
  begin
    StringGrid1.RowCount := StringGrid1.RowCount + 1;
    row := StringGrid1.RowCount - 1;
  end;
  StringGrid1.Cells[COL_CHECK, row] := 'X';
  StringGrid1.Cells[COL_SOURCE, row] := Trim(ASource);
  StringGrid1.Cells[COL_MODE, row] := ImportModeDisplay(AMode);
  StringGrid1.Cells[COL_TITLE, row] := ATitle;
  StringGrid1.Cells[COL_BROWSER, row] := AFlag;
  if SourceLooksSupported(Trim(ASource)) then
    SetStatus(row, 'ready')
  else
    SetStatus(row, 'will be skipped: http(s) fetch not implemented');
  EnsureBlankRow;
  UpdateImportEnabled;
end;

procedure TBrImp.LoadSourceList;
var
  cand: array[0..1] of string;
  i, lineNo: Integer;
  lines: TStringList;

  procedure HandleLine(const ALine: string);
  var
    parts: TStringList;
    src, md, ttl: string;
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
      if NormalizeImportMode(md) = '' then
      begin
        { 第一段不是模式：整行当来源 }
        src := Trim(ALine);
        md := '';
        ttl := '';
      end;
      if src <> '' then
        AppendSource(src, md, ttl, '');
    finally
      parts.Free;
    end;
  end;

begin
  if not ValidCollectionRoot(FCollectionRoot) then
    Exit;
  if HasDocs then
    Exit;
  cand[0] := FCollectionRoot + PathDelim + 'webimport.txt';
  cand[1] := ExtractFilePath(ParamStr(0)) + 'webimport.txt';
  for i := 0 to High(cand) do
  begin
    if not FileExists(cand[i]) then
      Continue;
    lines := TStringList.Create;
    try
      try
        lines.LoadFromFile(cand[i]);
      except
        Continue;
      end;
      if (lines.Count > 0) and (Copy(lines[0], 1, 1) = #$EF) then
        lines[0] := Copy(lines[0], 4, MaxInt);
      for lineNo := 0 to lines.Count - 1 do
        HandleLine(Trim(lines[lineNo]));
    finally
      lines.Free;
    end;
    UpdateInstructions('Loaded document list from:' + CR + LF + '  ' + cand[i]);
    Break;
  end;
end;

procedure TBrImp.UpdateImportEnabled;
begin
  ImportBtn.Enabled := HasDocs and ValidCollectionRoot(FCollectionRoot);
  if Assigned(CollectBtn) then
    CollectBtn.Enabled := False;
end;

function TBrImp.CurrentRow: Integer;
begin
  Result := StringGrid1.Row;
  if Result < 1 then
    Result := 1;
  if Result >= StringGrid1.RowCount then
    Result := StringGrid1.RowCount - 1;
end;

function TBrImp.BuildDocs(out ADocs: TSMImportDocs;
  out ARows: TBrImpRowArray): Integer;
var
  row: Integer;
  doc: TSMImportDoc;
begin
  SetLength(ADocs, 0);
  SetLength(ARows, 0);
  Result := 0;
  for row := 1 to StringGrid1.RowCount - 1 do
  begin
    if SourceOfRow(row) = '' then
      Continue;
    doc.Source := SourceOfRow(row);
    doc.Mode := ModeOfRow(row);
    doc.Title := Trim(StringGrid1.Cells[COL_TITLE, row]);
    doc.Flag := StringGrid1.Cells[COL_BROWSER, row];
    doc.Selected := StringGrid1.Cells[COL_CHECK, row] = 'X';
    SetLength(ADocs, Length(ADocs) + 1);
    ADocs[High(ADocs)] := doc;
    SetLength(ARows, Length(ARows) + 1);
    ARows[High(ARows)] := row;
    Inc(Result);
  end;
end;

function TBrImp.AddDocument(const ASource, AMode, ATitle: string): Integer;
begin
  AppendSource(ASource, AMode, ATitle, '');
  Result := StringGrid1.RowCount;
end;

{ ------------------------------------------------------------------ 预览 / 标题 }

function TBrImp.PreviewRow(ARow: Integer): Boolean;
var
  src, m: string;
  raw: RawByteString;
  isHtml: Boolean;
  err: string;
  info: string;
begin
  Result := False;
  src := SourceOfRow(ARow);
  if src = '' then
    Exit;
  if not ReadDocumentSource(src, raw, isHtml, err) then
  begin
    UpdateInstructions('Cannot preview:' + CR + LF + '  ' + err);
    Result := False;
    Exit;
  end;
  if Length(raw) > 200000 then
    raw := Copy(raw, 1, 200000) + CR + LF + '[... truncated ...]';
  m := ModeOfRow(ARow);
  info := 'row ' + IntToStr(ARow) + '  mode=' + m + '  html=' +
    BoolToStr(isHtml, 'yes', 'no') + CR + LF +
    StringOfChar('-', 60) + CR + LF;
  if isHtml and (m <> smbatchimp.SM_IMPORT_HTML) then
    UpdateInstructions(info + string(smbatchimp.HtmlToPlain(raw)))
  else
    UpdateInstructions(info + string(raw));
  Result := True;
end;

procedure TBrImp.GenerateTitleBtnClick(Sender: TObject);
var
  row: Integer;
  raw: RawByteString;
  isHtml: Boolean;
  err, t: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'GenerateTitleBtnClick');
    Exit;
  end;
  row := CurrentRow;
  { 有勾选时优先用第一个被勾选的行 }
  for row := 1 to StringGrid1.RowCount - 1 do
    if (SourceOfRow(row) <> '') and (StringGrid1.Cells[COL_CHECK, row] = 'X') then
      Break;
  if (row > StringGrid1.RowCount - 1) or (SourceOfRow(row) = '') then
    row := CurrentRow;
  if SourceOfRow(row) = '' then
  begin
    MessageDlg('Generate title', 'Select a document row first.',
      mtInformation, [mbOK], 0);
    WiredAction(Sender, 'GenerateTitleBtnClick');
    Exit;
  end;
  t := Trim(StringGrid1.Cells[COL_TITLE, row]);
  if t = '' then
  begin
    if ReadDocumentSource(SourceOfRow(row), raw, isHtml, err) then
      t := DocumentTitleOf(raw, SourceOfRow(row), isHtml)
    else
      t := ChangeFileExt(ExtractFileName(SourceOfRow(row)), '');
  end;
  TitleEdit.Text := t;
  SetCellIfChanged(row, COL_TITLE, t);
  SetStatus(row, 'title generated');
  WiredAction(Sender, 'GenerateTitleBtnClick');
end;

{ ------------------------------------------------------------------ 位置 / 概念 }

procedure TBrImp.ImportLocationClick(Sender: TObject);
begin
  case ImportLocation.ItemIndex of
    0:
      begin
        CreateConceptBox.Enabled := True;
        ConceptEdit.Enabled := CreateConceptBox.Checked;
        UpdateInstructions('Location = New node: a new node titled "' +
          TitleEdit.Text + '" will be created and the documents go under it.');
      end;
    1:
      begin
        CreateConceptBox.Enabled := False;
        CreateConceptBox.Checked := False;
        ConceptEdit.Enabled := True;
        UpdateInstructions('Location = Group hook: documents go under the root ' +
          'element. The concept hook cannot be resolved by this build.');
      end;
  else
    begin
      CreateConceptBox.Enabled := False;
      CreateConceptBox.Checked := False;
      ConceptEdit.Enabled := False;
      if ActiveSlot > 0 then
        UpdateInstructions('Location = Child: documents go under the current ' +
          'element (slot ' + IntToStr(ActiveSlot) + ').')
      else
        UpdateInstructions('Location = Child: no current element; documents ' +
          'will go under the root element.');
    end;
  end;
  UpdateImportEnabled;
  WiredAction(Sender, 'ImportLocationClick');
end;

procedure TBrImp.CreateConceptBoxClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CreateConceptBoxClick');
    Exit;
  end;
  if CreateConceptBox.Checked then
  begin
    ConceptEdit.Enabled := True;
    if Trim(ConceptEdit.Text) = '' then
      ConceptEdit.Text := TitleEdit.Text;
    SetStatus(CurrentRow, 'new node will be a Concept element');
  end
  else
  begin
    ConceptEdit.Enabled := ImportLocation.ItemIndex = 1;
    SetStatus(CurrentRow, 'new node will be a Topic element');
  end;
  WiredAction(Sender, 'CreateConceptBoxClick');
end;

function TBrImp.PickConcept: Boolean;
var
  mem, rtx, lst, ptr: TBytes;
  names: TStringList;
  i, n: Integer;
  value: string;
begin
  Result := False;
  names := TStringList.Create;
  try
    if ValidCollectionRoot(FCollectionRoot) and
      RegReadFamily(FCollectionRoot, 'Concept', mem, rtx, lst, ptr) then
    begin
      n := RegMemberCount(mem);
      for i := 1 to n do
        { 2026-12-02 修正：Concept 族的**活记录 linkType 也是 0**（不是 Text 族的 3），
          墓碑标志是 rtxOffset = 0。用 RegIsLive（按 linkType 判）一个成员都看不到。
          证据见 smregistryops.RegIsLiveMember 的注释与 R16_REPORT.md。
          Link / Reference / Concept 三个族都必须走 rtxOffset 判据。 }
        if RegIsLiveMember(mem, i, True) then
          names.Add(RegMemberName(mem, rtx, i));
    end;
    if names.Count = 0 then
    begin
      MessageDlg('Concept group',
        'No concept members found in registry\Concept.* of this collection.',
        mtInformation, [mbOK], 0);
      Exit;
    end;
    value := ConceptEdit.Text;
    if not InputQuery('Concept group',
      'Concepts in registry\Concept.*:' + CR + LF + names.Text + CR + LF +
      'Enter a concept name (used as the hook label):', value) then
      Exit;
    value := Trim(value);
    if value = '' then
      Exit;
    ConceptEdit.Text := value;
    Result := True;
  finally
    names.Free;
  end;
end;

procedure TBrImp.ConceptEditClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ConceptEditClick');
    Exit;
  end;
  PickConcept;
  WiredAction(Sender, 'ConceptEditClick');
end;

procedure TBrImp.ConceptEditEnter(Sender: TObject);
begin
  { 进入概念框时把可选概念数显示在状态栏式提示里（不弹模态框） }
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ConceptEditEnter');
    Exit;
  end;
  if ConceptEdit.Text = '' then
    UpdateInstructions('No concept hook selected. Click the Concept group edit ' +
      'box to pick one from registry\Concept.*.');
  WiredAction(Sender, 'ConceptEditEnter');
end;

procedure TBrImp.NormalizePriorityEdits;
var
  v: Integer;
begin
  if not ParsePriorityValue(MinPriorEdit.Text, v) then
    MinPriorEdit.Text := '0';
  if not ParsePriorityValue(MaxPriorEdit.Text, v) then
    MaxPriorEdit.Text := '100';
end;

procedure TBrImp.PriorityGroupEnter(Sender: TObject);
begin
  NormalizePriorityEdits;
  WiredAction(Sender, 'PriorityGroupEnter');
end;

procedure TBrImp.MIPriorityRangeClick(Sender: TObject);
var
  a, b, i: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIPriorityRangeClick');
    Exit;
  end;
  if not ParsePriorityValue(MinPriorEdit.Text, a) then
    a := 0;
  if not ParsePriorityValue(MaxPriorEdit.Text, b) then
    b := 100;
  if a > b then
  begin
    i := a;
    a := b;
    b := i;
  end;
  MinPriorEdit.Text := IntToStr(a);
  MaxPriorEdit.Text := IntToStr(b);
  MessageDlg('Priority range',
    Format('Priority range %d%%..%d%% validated and saved.' + CR + LF + CR + LF +
      'Note: imported topics are not scheduled by this build, so the range does ' +
      'not reorder the new elements; it is stored with the dialog options.',
      [a, b]),
    mtInformation, [mbOK], 0);
  WiredAction(Sender, 'MIPriorityRangeClick');
end;

{ ------------------------------------------------------------------ 工具按钮 }

procedure TBrImp.SetLinksClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SetLinksClick');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_LINK);
  WiredAction(Sender, 'SetLinksClick');
end;

procedure TBrImp.SetTextModeClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SetTextModeClick');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_TEXT);
  WiredAction(Sender, 'SetTextModeClick');
end;

procedure TBrImp.ParseClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ParseClick');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_PARSE);
  WiredAction(Sender, 'ParseClick');
end;

procedure TBrImp.Link1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Link1Click');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_LINK);
  WiredAction(Sender, 'Link1Click');
end;

procedure TBrImp.HTML1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HTML1Click');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_HTML);
  WiredAction(Sender, 'HTML1Click');
end;

procedure TBrImp.Parse1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Parse1Click');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_PARSE);
  WiredAction(Sender, 'Parse1Click');
end;

procedure TBrImp.MITextClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MITextClick');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_TEXT);
  WiredAction(Sender, 'MITextClick');
end;

procedure TBrImp.Images1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Images1Click');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_IMAGES);
  WiredAction(Sender, 'Images1Click');
end;

procedure TBrImp.Ignore1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Ignore1Click');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_IGNORE);
  WiredAction(Sender, 'Ignore1Click');
end;

procedure TBrImp.IgnoreAllBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'IgnoreAllBtnClick');
    Exit;
  end;
  SetSelectedMode(True, smbatchimp.SM_IMPORT_IGNORE);
  WiredAction(Sender, 'IgnoreAllBtnClick');
end;

procedure TBrImp.KeepBrowsersBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'KeepBrowsersBtnClick');
    Exit;
  end;
  SetFlagForSelection('keep');
  WiredAction(Sender, 'KeepBrowsersBtnClick');
end;

procedure TBrImp.CloseAllBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloseAllBtnClick');
    Exit;
  end;
  SetFlagForSelection('close');
  WiredAction(Sender, 'CloseAllBtnClick');
end;

procedure TBrImp.MIKeepClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIKeepClick');
    Exit;
  end;
  SetFlagForSelection('keep');
  WiredAction(Sender, 'MIKeepClick');
end;

procedure TBrImp.MICloseBrowserClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseBrowserClick');
    Exit;
  end;
  SetFlagForSelection('close');
  WiredAction(Sender, 'MICloseBrowserClick');
end;

function TBrImp.AutoDetect(const APatterns: array of string;
  const AMode, ALabel: string): Integer;
var
  row, i: Integer;
  low, src: string;
  hit: Boolean;
begin
  Result := 0;
  for row := 1 to StringGrid1.RowCount - 1 do
  begin
    src := SourceOfRow(row);
    if src = '' then
      Continue;
    low := LowerCase(src);
    hit := False;
    for i := 0 to High(APatterns) do
      if Pos(LowerCase(APatterns[i]), low) > 0 then
      begin
        hit := True;
        Break;
      end;
    if hit then
    begin
      SetRowMode(row, AMode);
      SetStatus(row, ALabel);
      Inc(Result);
    end;
  end;
  UpdateImportEnabled;
end;

procedure TBrImp.YouTubeBtnClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'YouTubeBtnClick');
    Exit;
  end;
  n := AutoDetect(['youtube.com', 'youtu.be'], smbatchimp.SM_IMPORT_LINK,
    'YouTube: link only (no video download)');
  UpdateInstructions(Format('YouTube check: %d matching row(s) set to link.', [n]));
  WiredAction(Sender, 'YouTubeBtnClick');
end;

procedure TBrImp.WikiBtnClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'WikiBtnClick');
    Exit;
  end;
  n := AutoDetect(['wikipedia.org', 'wiki/'], smbatchimp.SM_IMPORT_PARSE,
    'Wikipedia article: parse mode');
  UpdateInstructions(Format('Wikipedia check: %d matching row(s) set to parse.', [n]));
  WiredAction(Sender, 'WikiBtnClick');
end;

procedure TBrImp.SMButtonClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'SMButtonClick');
    Exit;
  end;
  n := AutoDetect(['help.supermemo.org', 'supermemopedia', 'supermemo.com',
    'guru.supermemo'], smbatchimp.SM_IMPORT_PARSE,
    'SuperMemo document: parse mode');
  UpdateInstructions(Format('SuperMemo check: %d matching row(s) set to parse.', [n]));
  WiredAction(Sender, 'SMButtonClick');
end;

procedure TBrImp.PDFBtnClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'PDFBtnClick');
    Exit;
  end;
  n := AutoDetect(['.pdf'], smbatchimp.SM_IMPORT_LINK,
    'PDF: link only (no PDF text extraction in this build)');
  UpdateInstructions(Format('PDF check: %d matching row(s) set to link.', [n]));
  WiredAction(Sender, 'PDFBtnClick');
end;

procedure TBrImp.ImgBtnClick(Sender: TObject);
var
  n: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImgBtnClick');
    Exit;
  end;
  n := AutoDetect(['.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp'],
    smbatchimp.SM_IMPORT_IMAGES,
    'image: images mode is not implemented and will be skipped');
  UpdateInstructions(Format(
    'Image check: %d matching row(s) marked images (import will skip them).', [n]));
  WiredAction(Sender, 'ImgBtnClick');
end;

procedure TBrImp.MISelectallClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MISelectallClick');
    Exit;
  end;
  SelectAllRows;
  UpdateInstructions(Format('Selected all %d document row(s).',
    [SelectedRowCount]));
  WiredAction(Sender, 'MISelectallClick');
end;

procedure TBrImp.Delete1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Delete1Click');
    Exit;
  end;
  DeleteSelectedRows;
  WiredAction(Sender, 'Delete1Click');
end;

procedure TBrImp.Exist1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Exist1Click');
    Exit;
  end;
  Close;
  WiredAction(Sender, 'Exist1Click');
end;

{ ------------------------------------------------------------------ 预览 / 浏览器 }

procedure TBrImp.MIViewClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewClick');
    Exit;
  end;
  if not PreviewRow(CurrentRow) then
    UpdateInstructions('Nothing to preview: select a row with a source.');
  WiredAction(Sender, 'MIViewClick');
end;

procedure TBrImp.MIViewInBrowserClick(Sender: TObject);
var
  src: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIViewInBrowserClick');
    Exit;
  end;
  src := SourceOfRow(CurrentRow);
  if src = '' then
  begin
    MessageDlg('View in the browser', 'Select a row first.', mtInformation,
      [mbOK], 0);
    WiredAction(Sender, 'MIViewInBrowserClick');
    Exit;
  end;
  if (Copy(LowerCase(src), 1, 7) = 'http://') or
     (Copy(LowerCase(src), 1, 8) = 'https://') then
    OpenURL(src)
  else if not OpenDocument(src) then
    MessageDlg('View in the browser', 'Cannot open:' + CR + LF + src,
      mtWarning, [mbOK], 0);
  WiredAction(Sender, 'MIViewInBrowserClick');
end;

{ ------------------------------------------------------------------ 重复检测 }

function TBrImp.CollectionHasText(const ARoot, ANeedle: string): Boolean;
var
  data: TBytes;
  raw, needle: RawByteString;
begin
  Result := False;
  if Trim(ANeedle) = '' then
    Exit;
  if not ReadFileBytesLocal(ExcludeTrailingPathDelimiter(ARoot) + PathDelim +
    'registry' + PathDelim + 'Text.rtx', data) then
    Exit;
  raw := RawLower(BytesToRawLocal(data));
  needle := RawLower(RawByteString(Trim(ANeedle)));
  Result := Pos(needle, raw) > 0;
end;

function TBrImp.RowDuplicateInGrid(ARow: Integer): Boolean;
var
  row: Integer;
  src: string;
begin
  Result := False;
  src := LowerCase(SourceOfRow(ARow));
  if src = '' then
    Exit;
  for row := 1 to StringGrid1.RowCount - 1 do
    if (row <> ARow) and (LowerCase(SourceOfRow(row)) = src) then
      Exit(True);
end;

procedure TBrImp.FilterDuplicates;
var
  row, removed: Integer;
  src: string;
  hasCollection: Boolean;
begin
  removed := 0;
  hasCollection := ValidCollectionRoot(FCollectionRoot);
  for row := StringGrid1.RowCount - 1 downto 1 do
  begin
    src := SourceOfRow(row);
    if src = '' then
      Continue;
    if RowDuplicateInGrid(row) or
      (hasCollection and CollectionHasText(FCollectionRoot, src)) then
    begin
      StringGrid1.DeleteRow(row);
      Inc(removed);
    end;
  end;
  EnsureBlankRow;
  UpdateImportEnabled;
  UpdateInstructions(Format(
    'Filter duplicates: removed %d row(s).' + CR + LF +
    'Rows were matched against registry\Text.rtx (title/body text) and against ' +
    'other rows in this list.', [removed]));
end;

procedure TBrImp.FilterDuplicatesBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FilterDuplicatesBtnClick');
    Exit;
  end;
  FilterDuplicates;
  WiredAction(Sender, 'FilterDuplicatesBtnClick');
end;

procedure TBrImp.Filterduplicates1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Filterduplicates1Click');
    Exit;
  end;
  FilterDuplicates;
  WiredAction(Sender, 'Filterduplicates1Click');
end;

procedure TBrImp.BrowseDuplicates;
var
  row, hits: Integer;
  src: string;
  sl: TStringList;
begin
  hits := 0;
  sl := TStringList.Create;
  try
    sl.Add('Documents on this list whose URL/title already appears in the collection:');
    sl.Add('');
    for row := 1 to StringGrid1.RowCount - 1 do
    begin
      src := SourceOfRow(row);
      if src = '' then
        Continue;
      if ValidCollectionRoot(FCollectionRoot) and
        CollectionHasText(FCollectionRoot, src) then
      begin
        sl.Add(Format('  row %d: %s', [row, src]));
        Inc(hits);
      end;
    end;
    if hits = 0 then
      sl.Add('  (none)');
    sl.Add('');
    sl.Add(Format('%d duplicate row(s) found in %s',
      [hits, FCollectionRoot]));
    MessageDlg('Browse duplicates', sl.Text, mtInformation, [mbOK], 0);
    UpdateInstructions(sl.Text);
  finally
    sl.Free;
  end;
end;

procedure TBrImp.MIBrowseDuplicatesClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowseDuplicatesClick');
    Exit;
  end;
  BrowseDuplicates;
  WiredAction(Sender, 'MIBrowseDuplicatesClick');
end;

procedure TBrImp.ToolButton4Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ToolButton4Click');
    Exit;
  end;
  BrowseDuplicates;
  WiredAction(Sender, 'ToolButton4Click');
end;

{ ------------------------------------------------------------------ 网格事件 }

procedure TBrImp.StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer;
  ARect: TRect; AState: TGridDrawState);
var
  g: TStringGrid;
  m: string;
  txt: string;
  r: TRect;
  bg: TColor;
  html: Boolean;
begin
  g := TStringGrid(Sender);
  if AARow = 0 then
  begin
    g.Canvas.Brush.Color := $00E8E8E8;
    g.Canvas.FillRect(ARect);
    g.Canvas.Font.Style := [fsBold];
    g.Canvas.TextRect(ARect, ARect.Left + 3, ARect.Top + 2, g.Cells[ACol, AARow]);
    Exit;
  end;
  html := SourceOfRow(AARow) <> '';
  bg := clWhite;
  if gdSelected in AState then
    bg := $00FFF2CC
  else if (AARow mod 2 = 0) then
    bg := $00F7F7F7;
  m := ModeOfRow(AARow);
  if m = smbatchimp.SM_IMPORT_IGNORE then
    bg := $00E0E0E0
  else if m = smbatchimp.SM_IMPORT_IMAGES then
    bg := $00E6E6FF;
  g.Canvas.Brush.Color := bg;
  g.Canvas.FillRect(ARect);
  txt := g.Cells[ACol, AARow];
  g.Canvas.Font.Style := [];
  g.Canvas.Font.Color := clBlack;
  if ACol = COL_CHECK then
  begin
    g.Canvas.Font.Style := [fsBold];
    g.Canvas.Font.Color := clGreen;
  end
  else if (ACol = COL_SOURCE) and html and
    (not SourceLooksSupported(SourceOfRow(AARow))) then
    g.Canvas.Font.Color := clRed
  else if (ACol = COL_MODE) then
  begin
    if m = smbatchimp.SM_IMPORT_IGNORE then
      g.Canvas.Font.Color := clGray
    else if m = smbatchimp.SM_IMPORT_IMAGES then
      g.Canvas.Font.Color := $000080FF;
  end;
  r := ARect;
  r.Left := r.Left + 3;
  g.Canvas.TextRect(r, r.Left, r.Top + 2, txt);
end;

procedure TBrImp.StringGrid1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  row: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StringGrid1KeyDown');
    Exit;
  end;
  row := CurrentRow;
  if (AKey = VK_SPACE) and (row >= 1) then
  begin
    ToggleRowSelection(row);
    AKey := 0;
  end
  else if (AKey = Ord('A')) and (ssCtrl in AShift) then
  begin
    SelectAllRows;
    AKey := 0;
  end
  else if AKey = VK_DELETE then
  begin
    DeleteSelectedRows;
    AKey := 0;
  end
  else if AKey = VK_RETURN then
  begin
    PreviewRow(row);
    AKey := 0;
  end
  else if AKey = VK_F5 then
  begin
    ImportBtnClick(Sender);
    AKey := 0;
  end;
  WiredAction(Sender, 'StringGrid1KeyDown');
end;

procedure TBrImp.StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  c, r: Integer;
  pt: TPoint;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'StringGrid1MouseDown');
    Exit;
  end;
  StringGrid1.MouseToCell(X, AY, c, r);
  if r >= 1 then
  begin
    StringGrid1.Row := r;
    if (AButton = mbLeft) and (c = COL_CHECK) then
      ToggleRowSelection(r)
    else if AButton = mbLeft then
      PreviewRow(r);
  end;
  if AButton = mbRight then
  begin
    pt := StringGrid1.ClientToScreen(Point(X, AY));
    PopUpMenu_Ctl.Popup(pt.X, pt.Y);
  end;
  WiredAction(Sender, 'StringGrid1MouseDown');
end;

{ ------------------------------------------------------------------ 导入 }

function TBrImp.RunImport: string;
var
  docs: TSMImportDocs;
  rows: TBrImpRowArray;
  opts: TSMImportOptions;
  rep: TSMImportReport;
  root: string;
  i, n: Integer;
  st: string;
begin
  Result := '';
  root := FCollectionRoot;
  if not ValidCollectionRoot(root) then
  begin
    Result := 'No collection is open (looked for info\ElementInfo.dat under "' +
      root + '").';
    Exit;
  end;
  n := BuildDocs(docs, rows);
  if n = 0 then
  begin
    Result := 'No documents in the list. Drop files onto the window or add ' +
      'them to ' + root + PathDelim + 'webimport.txt.';
    Exit;
  end;

  opts.NodeTitle := TitleEdit.Text;
  opts.ParentSlot := 0;
  opts.CreateNode := ImportLocation.ItemIndex = 0;
  opts.MakeConcept := CreateConceptBox.Checked;
  opts.ConceptName := ConceptEdit.Text;
  opts.MinPriority := Trim(MinPriorEdit.Text);
  opts.MaxPriority := Trim(MaxPriorEdit.Text);
  if ImportLocation.ItemIndex = 2 then
    opts.ParentSlot := ActiveSlot;

  if not smbatchimp.ImportDocuments(root, opts, docs, rep) then
  begin
    Result := 'Import failed: ' + rep.Message;
    UpdateInstructions('IMPORT FAILED' + CR + LF + rep.Message);
    Exit;
  end;

  { 每行状态按 DocSlots 回填，未建出来的行说明原因 }
  for i := 0 to High(docs) do
  begin
    if (i <= High(rep.DocSlots)) and (rep.DocSlots[i] > 0) then
      st := Format('imported -> slot %d', [rep.DocSlots[i]])
    else if NormalizeImportMode(docs[i].Mode) = smbatchimp.SM_IMPORT_IGNORE then
      st := 'ignored'
    else if NormalizeImportMode(docs[i].Mode) = smbatchimp.SM_IMPORT_IMAGES then
      st := 'skipped: images mode not implemented'
    else if not SourceLooksSupported(docs[i].Source) then
      st := 'skipped: http(s) fetch not implemented'
    else
      st := 'not imported (see summary)';
    if (i <= High(rows)) and (rows[i] >= 1) and
      (rows[i] < StringGrid1.RowCount) then
      SetStatus(rows[i], st);
  end;

  UpdateInstructions('IMPORT OK' + CR + LF + rep.Message);
  EnsureBlankRow;
  UpdateImportEnabled;
  Result := rep.Message;
end;

procedure TBrImp.ImportBtnClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ImportBtnClick');
    Exit;
  end;
  msg := RunImport;
  if msg <> '' then
    MessageDlg('Import', msg, mtInformation, [mbOK], 0);
  WiredAction(Sender, 'ImportBtnClick');
end;

{ ------------------------------------------------------------------ 剩余入口 }

procedure TBrImp.CollectBtnClick(Sender: TObject);
begin
  { 原版从这里触发浏览器采集（读浏览器进程里打开的标签页）。
    这一版没有浏览器通道，CollectBtn 还是 Visible=False 的原样占位。 }
  DispatchAction(Sender, 'CollectBtnClick');
end;

procedure TBrImp.ViewinSuperMemo1Click(Sender: TObject);
begin
  { 原版在元素窗口里定位「与所选文档重复的元素」。这一版没有跨窗口
    导航接口（uElWind 与 uSMMain 都不能从这里 uses），保留占位。 }
  DispatchAction(Sender, 'ViewinSuperMemo1Click');
end;

procedure TBrImp.InvHome1Click(Sender: TObject);
begin
  { .lfm 里 Visible=False，语义未定（原版内部调试项），保留占位。 }
  DispatchAction(Sender, 'InvHome1Click');
end;

procedure TBrImp.InvEnd1Click(Sender: TObject);
begin
  { 同上。 }
  DispatchAction(Sender, 'InvEnd1Click');
end;

procedure TBrImp.FormDropFiles(Sender: TObject; const AFileNames: array of string);
var
  i: Integer;
begin
  for i := 0 to High(AFileNames) do
    AppendSource(AFileNames[i], smbatchimp.SM_IMPORT_TEXT, '', '');
  UpdateInstructions(Format('Dropped %d file(s). Set modes, then press Import.',
    [Length(AFileNames)]));
end;

initialization
  if GetClass('TBrImp') = nil then
    RegisterClass(TBrImp);

end.
