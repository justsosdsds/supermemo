unit uStats;

{ 统计窗口（Statistics）：三页都塞进 .lfm 里已有的那一个 TStringGrid。

  ── 三页 ──────────────────────────────────────────────────────────────
    Elements  树序 / 类型 / 标题 / Reps / Interval / AF / 下次复习 / 创建日期
    Summary   元素总数、Topic / Item / Concept、已记忆(reps>0)、平均 AF、
              平均 Interval、复习历史条数
    History   info\RepetitionHistory.dat 的 39 字节/条明细
    （页签是运行期加在已有的 ToolBar1 上的三个按钮，.lfm 不动；快捷键
      Ctrl+1/2/3 与 F5。）

  ── 每一列怎么来的（全部实证偏移） ────────────────────────────────────
    序号       smnav.FlattenTree 的下标（1-based 树序）
    类型       ElementInfo +0：0=Topic 1=Item 4=Concept
    标题       +2（titleTextId）-> registry\Text.rtx 成员，取前 40 字
    Reps       +16 Word（等价于 +14 的 LongInt >> 16；smsched.ReadSchedInfo）
    Interval   +34，6 字节 Real48（smnumcodec.DecodeAF）
    AF         +28，同一套编码
    下次复习   LastReview + Interval。记录里没有「上下次复习日期」，LastReview
               来自 RepetitionHistory.dat 里该槽位的最大 When（smsched 单元头
               的证据链：原版 Next = Last + Int 是算出来的）
    创建日期   +20 Double TDateTime（元素建立/编辑时刻，不是复习时刻）

  ── RepetitionHistory.dat（39 字节/条） ───────────────────────────────
    +0  int32  元素 id（= 槽位号，不是 titleTextId：EXTEST 里是 2..11）
    +4  int32  第几次复习
    +10 double TDateTime
    +25 Word   0xFFFF 表示第一次
    +27 int32  评分
    「复习历史总条数」= 文件长度 / 39（含 id=0 的空记录）。 }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions,
  smsettings, smcollection, smcompon, smnav, smsched, smnumcodec, smextract, IniFiles;

type
  TStatRow = record
    Slot: Integer;
    TreeIndex: Integer;
    Kind: Byte;
    Title: string;
    Reps: Integer;
    Interval: Double;
    AF: Double;
    Created: TDateTime;
    LastReview: TDateTime;
    NextReview: TDateTime;
    HasLast: Boolean;
  end;
  TStatRows = array of TStatRow;

  TStatSummary = record
    Slots: Integer;          { ElementInfo.dat 的记录数 }
    Live: Integer;           { TitleId <> -1 }
    Topics: Integer;
    Items: Integer;
    Concepts: Integer;
    Other: Integer;
    Memorized: Integer;      { reps > 0 }
    AvAF: Double;
    AvInterval: Double;
    AFCount: Integer;
    IVCount: Integer;
    HistoryRecords: Integer; { RepetitionHistory.dat 长度 / 39 }
    HistoryLive: Integer;    { id > 0 的条数 }
  end;

  TStats = class(TForm)
    StringGrid1: TStringGrid;
    ToolBar1: TToolBar;
    ToolButton4: TToolButton;
    ToolButton7: TToolButton;
    WorkloadBtn: TToolButton;
    AnalysisBtn: TToolButton;
    Graphs4DBtn: TToolButton;
    ToolButton6: TToolButton;
    WarriorLayoutBtn: TToolButton;
    ToolButton8: TToolButton;
    ToolButton5: TToolButton;
    PopupMenu1: TPopupMenu;
    MICalendar: TMenuItem;
    MIReport: TMenuItem;
    MIRestoreLayout: TMenuItem;
    MIElementWindow: TMenuItem;
    procedure AnalysisBtnClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormResize(Sender: TObject);
    procedure Graphs4DBtnClick(Sender: TObject);
    procedure MICalendarClick(Sender: TObject);
    procedure MIElementWindowClick(Sender: TObject);
    procedure MIReportClick(Sender: TObject);
    procedure MIRestoreLayoutClick(Sender: TObject);
    procedure StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer; ARect: TRect; AState: TGridDrawState);
    procedure StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid1RowMoved(Sender: TObject; FromIndex, AToIndex: Integer);
    procedure ToolButton5Click(Sender: TObject);
    procedure WarriorLayoutBtnClick(Sender: TObject);
    procedure WorkloadBtnClick(Sender: TObject);
  private
    FCollection: TSMCollection;
    FRows: TStatRows;
    FSummary: TStatSummary;
    FHistory: TSMRepetitions;
    FPage: Integer;
    FStatus: TStatusBar;
    FPageBar: TPanel;
    FPageButtons: array[0..2] of TSpeedButton;
    procedure BuildPageButtons;
    procedure PageButtonClick(Sender: TObject);
    procedure GridDblClick(Sender: TObject);
    procedure SetStatus(const S: string);
    function ResolveRoot: string;
    procedure LoadCollectionRoot(const ARoot: string);
    function TextOfMember(const AMember: Integer): string;
    procedure CollectRows;
    procedure CollectSummary;
    procedure FillElementsPage;
    procedure FillSummaryPage;
    procedure FillHistoryPage;
    function RowSlotOfGridRow(const AGridRow: Integer): Integer;
    procedure JumpToSlot(const ASlot: Integer);
    { 本轮接上的四个按钮：打开的窗口都是已经重建好的真实窗口，
      另外本单元自己真读 stats\*.dat 把最新一天的统计值放进 Summary 页。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function ReadStatSeries(const AName: string; out Data: TIntArray): Boolean;
    function StatSeriesText(const AName: string; ADivisor: Integer = 1): string;
    procedure OpenStatsWindow(const AKey, ATitle, AHandler: string; Sender: TObject);
  public
    { 宿主 / 测试入口 }
    procedure OpenCollection(const ARoot: string);
    procedure ShowPage(const AIndex: Integer);
    function PageIndex: Integer;
    function RowCount: Integer;
    function RowAt(const AIndex: Integer): TStatRow;
    function Summary: TStatSummary;
    function HistoryCount: Integer;
    function HistoryAt(const AIndex: Integer): TSMRepetition;
    { 当前页的文本转储，用于日志/对照 }
    function GridDump: string;
    { 三页完整转储（测试用） }
    function FullDump: string;
    function ExportReport(const APath: string): Boolean;
    property Collection: TSMCollection read FCollection;
  end;

var
  Stats: TStats;

const
  PAGE_ELEMENTS = 0;
  PAGE_SUMMARY = 1;
  PAGE_HISTORY = 2;

function StatTypeName(const AKind: Byte): string;
function FmtDays(const AValue: Double): string;
function FmtAF(const AValue: Double): string;
function FmtDateOrDash(const AValue: TDateTime; const AHas: Boolean): string;

implementation

{$R *.lfm}

uses
  uElWind, uElParamDlg;

{ ------------------------------------------------------------------ 格式化 }

function StatTypeName(const AKind: Byte): string;
begin
  case AKind of
    SM_TYPE_TOPIC: Result := 'Topic';
    SM_TYPE_ITEM: Result := 'Item';
    SM_TYPE_CONCEPT: Result := 'Concept';
  else
    Result := 'type ' + IntToStr(AKind);
  end;
end;

function FmtDays(const AValue: Double): string;
begin
  if Abs(AValue - Round(AValue)) < 0.000001 then
    Result := IntToStr(Round(AValue))
  else
    Result := FormatFloat('0.##', AValue);
end;

function FmtAF(const AValue: Double): string;
begin
  if AValue = 0.0 then
    Result := '-'
  else
    Result := FormatFloat('0.####', AValue);
end;

function FmtDateOrDash(const AValue: TDateTime; const AHas: Boolean): string;
begin
  if not AHas then
    Result := '-'
  else
    Result := FormatDateTime('yyyy-mm-dd', AValue);
end;

function IsCollectionRoot(const ARoot: string): Boolean;
begin
  Result := (Trim(ARoot) <> '') and DirectoryExists(IncludeTrailingPathDelimiter(ARoot) + 'info');
end;

{ 元素记录 -> 118 字节 TBytes（smsched.ReadSchedInfo 的入参形态） }
function ElementRecordBytes(const AElem: TSMElement): TBytes;
begin
  SetLength(Result, smsched.SM_ELEMENT_SIZE);
  Move(AElem.Raw[0], Result[0], smsched.SM_ELEMENT_SIZE);
end;

{ ------------------------------------------------------------------ 数据 }

procedure TStats.SetStatus(const S: string);
begin
  if FStatus <> nil then
    FStatus.SimpleText := S;
end;

function TStats.ResolveRoot: string;
var
  ini: TIniFile;
  s, nm: string;
begin
  Result := CollectionRootFor(Self);
  if IsCollectionRoot(Result) then
    Exit;
  Result := '';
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

procedure TStats.OpenCollection(const ARoot: string);
begin
  LoadCollectionRoot(ARoot);
end;

function TStats.TextOfMember(const AMember: Integer): string;
begin
  if FCollection = nil then
    Result := ''
  else
    Result := FCollection.ElementText(AMember);
end;

procedure TStats.LoadCollectionRoot(const ARoot: string);
var
  c: TSMCollection;
  hist: TSMRepetitions;
begin
  FreeAndNil(FCollection);
  SetLength(FRows, 0);
  SetLength(FHistory, 0);
  FillChar(FSummary, SizeOf(FSummary), 0);
  if Trim(ARoot) = '' then
    Exit;
  c := TSMCollection.Create(ARoot);
  try
    c.Load;
    FCollection := c;
  except
    on E: Exception do
    begin
      c.Free;
      FCollection := nil;
      SetStatus('cannot read collection: ' + E.Message);
      Exit;
    end;
  end;

  hist := FCollection.RepetitionHistory;
  FHistory := hist;

  CollectRows;
  CollectSummary;
  if FPage = PAGE_HISTORY then
    FillHistoryPage
  else if FPage = PAGE_SUMMARY then
    FillSummaryPage
  else
    FillElementsPage;
  SetStatus(Format('%s  slots=%d live=%d history=%d',
    [FCollection.Name, FSummary.Slots, FSummary.Live, FSummary.HistoryRecords]));
end;

{ 每个槽位一行；树的顺序用 FlattenTree，树外（不该有）的槽位按槽位顺序补在后面 }
procedure TStats.CollectRows;
var
  els: TSMElements;
  conts: TSMContents;
  order: TIntArray;
  i, slot, n, k, hi: Integer;
  info: TSMSchedInfo;
  rec: TBytes;
  r: TStatRow;
  lastOf: array of TDateTime;
  hasLast: array of Boolean;
begin
  SetLength(FRows, 0);
  if FCollection = nil then
    Exit;
  els := FCollection.Elements;
  conts := FCollection.Contents;
  order := FlattenTree(conts);
  LogLine(Format('stats: elements=%d contents=%d order=%d',
    [Length(els), Length(conts), Length(order)]));

  { 每个槽位的最后复习时间：RepetitionHistory 里 +0 是槽位号 }
  hi := Length(els) + 1;
  SetLength(lastOf, hi + 1);
  SetLength(hasLast, hi + 1);
  for i := 0 to High(FHistory) do
  begin
    slot := FHistory[i].ElementId;
    if (slot < 1) or (slot > hi) then
      Continue;
    if FHistory[i].When <= 0 then
      Continue;
    if (not hasLast[slot]) or (FHistory[i].When > lastOf[slot]) then
    begin
      lastOf[slot] := FHistory[i].When;
      hasLast[slot] := True;
    end;
  end;

  SetLength(FRows, Length(els));
  n := 0;
  for k := -1 to High(order) do
  begin
    if k < 0 then
      slot := 0
    else
      slot := order[k];
    if slot = 0 then
      Continue;
    if (slot < 1) or (slot > Length(els)) then
      Continue;

    r.Slot := slot;
    r.TreeIndex := k + 1;
    r.Kind := els[slot - 1].ElementType;
    r.Title := '';
    r.Reps := 0;
    r.Interval := 0.0;
    r.AF := 0.0;
    r.Created := 0.0;
    r.LastReview := 0.0;
    r.NextReview := 0.0;
    r.HasLast := False;
    if els[slot - 1].TitleId >= 0 then
      r.Title := Copy(StringReplace(StringReplace(TextOfMember(els[slot - 1].TitleId),
        #13, ' ', [rfReplaceAll]), #10, ' ', [rfReplaceAll]), 1, 40);

    rec := ElementRecordBytes(els[slot - 1]);
    try
      info := ReadSchedInfo(rec);
      r.Reps := info.Reps;
      r.Interval := info.Interval;
      r.AF := info.AF;
      r.Created := info.Created;
    except
      on E: Exception do
        SetStatus('sched decode failed on slot ' + IntToStr(slot) + ': ' + E.Message);
    end;
    if hasLast[slot] then
    begin
      r.HasLast := True;
      r.LastReview := lastOf[slot];
      r.NextReview := lastOf[slot] + r.Interval;
    end;

    FRows[n] := r;
    Inc(n);
  end;
  SetLength(FRows, n);
  LogLine(Format('stats: rows=%d history=%d', [Length(FRows), Length(FHistory)]));
end;

procedure TStats.CollectSummary;
var
  i: Integer;
  sumAF, sumIV: Double;
begin
  FillChar(FSummary, SizeOf(FSummary), 0);
  if FCollection = nil then
    Exit;
  FSummary.Slots := Length(FCollection.Elements);
  FSummary.HistoryRecords := Length(FHistory);
  for i := 0 to High(FHistory) do
    if FHistory[i].ElementId > 0 then
      Inc(FSummary.HistoryLive);

  sumAF := 0.0;
  sumIV := 0.0;
  for i := 0 to High(FRows) do
  begin
    if FRows[i].Title = '' then
      { 空槽（TitleId = -1）既不算活元素，也不算类型统计 }
      Continue;
    Inc(FSummary.Live);
    case FRows[i].Kind of
      SM_TYPE_TOPIC: Inc(FSummary.Topics);
      SM_TYPE_ITEM: Inc(FSummary.Items);
      SM_TYPE_CONCEPT: Inc(FSummary.Concepts);
    else
      Inc(FSummary.Other);
    end;
    if FRows[i].Reps > 0 then
      Inc(FSummary.Memorized);
    if FRows[i].AF > 0 then
    begin
      sumAF := sumAF + FRows[i].AF;
      Inc(FSummary.AFCount);
    end;
    sumIV := sumIV + FRows[i].Interval;
    Inc(FSummary.IVCount);
  end;
  if FSummary.AFCount > 0 then
    FSummary.AvAF := sumAF / FSummary.AFCount;
  if FSummary.IVCount > 0 then
    FSummary.AvInterval := sumIV / FSummary.IVCount;
end;

{ ------------------------------------------------------------------ 网格 }

procedure TStats.FillElementsPage;
const
  HEAD: array[0..7] of string = ('Tree', 'Type', 'Title (40)', 'Reps',
    'Interval', 'AF', 'Next review', 'Created');
  COLW: array[0..7] of Integer = (46, 70, 240, 56, 70, 60, 100, 96);
var
  i: Integer;
begin
  FPage := PAGE_ELEMENTS;
  StringGrid1.ColCount := Length(HEAD);
  StringGrid1.RowCount := Length(FRows) + 1;
  if StringGrid1.RowCount < 2 then
    StringGrid1.RowCount := 2;
  StringGrid1.FixedRows := 1;
  StringGrid1.FixedCols := 0;
  for i := 0 to High(COLW) do
  begin
    StringGrid1.ColWidths[i] := COLW[i];
    StringGrid1.Cells[i, 0] := HEAD[i];
  end;
  for i := 0 to High(FRows) do
  begin
    StringGrid1.Cells[0, i + 1] := IntToStr(FRows[i].TreeIndex);
    StringGrid1.Cells[1, i + 1] := StatTypeName(FRows[i].Kind);
    StringGrid1.Cells[2, i + 1] := FRows[i].Title;
    StringGrid1.Cells[3, i + 1] := IntToStr(FRows[i].Reps);
    StringGrid1.Cells[4, i + 1] := FmtDays(FRows[i].Interval);
    StringGrid1.Cells[5, i + 1] := FmtAF(FRows[i].AF);
    StringGrid1.Cells[6, i + 1] := FmtDateOrDash(FRows[i].NextReview, FRows[i].HasLast);
    StringGrid1.Cells[7, i + 1] := FmtDateOrDash(FRows[i].Created, FRows[i].Created > 0);
  end;
  for i := Length(FRows) + 1 to StringGrid1.RowCount - 1 do
    StringGrid1.Rows[i].Clear;
  SetStatus(Format('%s: %d row(s), tree order', [FCollection.Name, Length(FRows)]));
end;

procedure TStats.FillSummaryPage;
const
  ROWCAP = 26;
var
  i: Integer;
  keys: array[0..ROWCAP - 1] of string;
  vals: array[0..ROWCAP - 1] of string;
  n: Integer;

  procedure Add(const AKey, AValue: string);
  begin
    if n >= ROWCAP then
      Exit;
    keys[n] := AKey;
    vals[n] := AValue;
    Inc(n);
  end;

begin
  FPage := PAGE_SUMMARY;
  n := 0;
  Add('Collection', FCollection.Name);
  Add('Elements (slots)', IntToStr(FSummary.Slots));
  Add('Elements (live)', IntToStr(FSummary.Live));
  Add('Topics', IntToStr(FSummary.Topics));
  Add('Items', IntToStr(FSummary.Items));
  Add('Concepts', IntToStr(FSummary.Concepts));
  Add('Other types', IntToStr(FSummary.Other));
  Add('Memorized (reps > 0)', IntToStr(FSummary.Memorized));
  Add('Average AF', FmtAF(FSummary.AvAF));
  Add('Average interval', FmtDays(FSummary.AvInterval) + ' day(s)');
  Add('Repetition records', IntToStr(FSummary.HistoryRecords));
  Add('Repetitions (id > 0)', IntToStr(FSummary.HistoryLive));
  Add('ElementInfo.dat', IntToStr(FSummary.Slots * smsched.SM_ELEMENT_SIZE) + ' bytes');
  Add('RepetitionHistory.dat', IntToStr(FSummary.HistoryRecords * SM_HISTORY_SIZE) + ' bytes');
  { 以下 9 行是真读 stats\*.dat（4 字节/天 int32）的最后一天值：
    burden / itemburden / topicburden / retention(×10000) / memorized / total /
    itemtotal / itemmemorized / time（秒）。缺文件就显示 (missing)。 }
  Add('stats burden (last day)', StatSeriesText('burden'));
  Add('stats itemburden', StatSeriesText('itemburden'));
  Add('stats topicburden', StatSeriesText('topicburden'));
  Add('stats retention', StatSeriesText('retention', 10000));
  Add('stats memorized', StatSeriesText('memorized'));
  Add('stats total', StatSeriesText('total'));
  Add('stats itemtotal', StatSeriesText('itemtotal'));
  Add('stats itemmemorized', StatSeriesText('itemmemorized'));
  Add('stats time (seconds)', StatSeriesText('time'));

  StringGrid1.ColCount := 2;
  StringGrid1.RowCount := n + 1;
  StringGrid1.FixedRows := 1;
  StringGrid1.FixedCols := 0;
  StringGrid1.ColWidths[0] := 200;
  StringGrid1.ColWidths[1] := 240;
  StringGrid1.Cells[0, 0] := 'Collection summary';
  StringGrid1.Cells[1, 0] := 'Value';
  for i := 0 to n - 1 do
  begin
    StringGrid1.Cells[0, i + 1] := keys[i];
    StringGrid1.Cells[1, i + 1] := vals[i];
  end;
  SetStatus(Format('%s: summary', [FCollection.Name]));
end;

procedure TStats.FillHistoryPage;
const
  HEAD: array[0..5] of string = ('#', 'Element', 'Rep #', 'When', 'Marker', 'Grade');
  COLW: array[0..5] of Integer = (50, 80, 70, 170, 90, 70);
var
  i: Integer;
  m: string;
begin
  FPage := PAGE_HISTORY;
  StringGrid1.ColCount := Length(HEAD);
  StringGrid1.RowCount := Length(FHistory) + 1;
  if StringGrid1.RowCount < 2 then
    StringGrid1.RowCount := 2;
  StringGrid1.FixedRows := 1;
  StringGrid1.FixedCols := 0;
  for i := 0 to High(COLW) do
  begin
    StringGrid1.ColWidths[i] := COLW[i];
    StringGrid1.Cells[i, 0] := HEAD[i];
  end;
  for i := 0 to High(FHistory) do
  begin
    if FHistory[i].Marker = $FFFF then
      m := 'first'
    else
      m := IntToStr(FHistory[i].Marker);
    StringGrid1.Cells[0, i + 1] := IntToStr(i + 1);
    StringGrid1.Cells[1, i + 1] := IntToStr(FHistory[i].ElementId);
    StringGrid1.Cells[2, i + 1] := IntToStr(FHistory[i].Rep);
    if FHistory[i].When > 0 then
      StringGrid1.Cells[3, i + 1] := FormatDateTime('yyyy-mm-dd hh:nn', FHistory[i].When)
    else
      StringGrid1.Cells[3, i + 1] := '-';
    StringGrid1.Cells[4, i + 1] := m;
    StringGrid1.Cells[5, i + 1] := IntToStr(FHistory[i].Grade);
  end;
  SetStatus(Format('%s: %d repetition record(s) (%d bytes / 39)',
    [FCollection.Name, Length(FHistory), Length(FHistory) * SM_HISTORY_SIZE]));
end;

procedure TStats.ShowPage(const AIndex: Integer);
var
  i: Integer;
begin
  if FCollection = nil then
    Exit;
  case AIndex of
    PAGE_SUMMARY: FillSummaryPage;
    PAGE_HISTORY: FillHistoryPage;
  else
    FillElementsPage;
  end;
  { 页签按下的状态跟着当前页走（键盘切换也要同步） }
  for i := 0 to 2 do
    if FPageButtons[i] <> nil then
      FPageButtons[i].Down := (i = FPage);
end;

function TStats.PageIndex: Integer;
begin
  Result := FPage;
end;

function TStats.RowCount: Integer;
begin
  Result := Length(FRows);
end;

function TStats.RowAt(const AIndex: Integer): TStatRow;
begin
  Result.Slot := 0;
  Result.TreeIndex := 0;
  Result.Kind := 0;
  Result.Title := '';
  Result.Reps := 0;
  Result.Interval := 0;
  Result.AF := 0;
  Result.Created := 0;
  Result.LastReview := 0;
  Result.NextReview := 0;
  Result.HasLast := False;
  if (AIndex >= 0) and (AIndex <= High(FRows)) then
    Result := FRows[AIndex];
end;

function TStats.Summary: TStatSummary;
begin
  Result := FSummary;
end;

function TStats.HistoryCount: Integer;
begin
  Result := Length(FHistory);
end;

function TStats.HistoryAt(const AIndex: Integer): TSMRepetition;
begin
  Result.ElementId := 0;
  Result.Rep := 0;
  Result.When := 0;
  Result.Marker := 0;
  Result.Grade := 0;
  Result.Trail := 0;
  if (AIndex >= 0) and (AIndex <= High(FHistory)) then
    Result := FHistory[AIndex];
end;

function TStats.GridDump: string;
var
  r, c: Integer;
  line: string;
begin
  Result := '';
  for r := 0 to StringGrid1.RowCount - 1 do
  begin
    line := '';
    for c := 0 to StringGrid1.ColCount - 1 do
    begin
      if c > 0 then
        line := line + ' | ';
      line := line + StringGrid1.Cells[c, r];
    end;
    Result := Result + line + LineEnding;
  end;
end;

function TStats.FullDump: string;
var
  i: Integer;
  nl: string;
begin
  nl := LineEnding;
  Result := '# elements page' + nl;
  FillElementsPage;
  Result := Result + GridDump + nl;
  Result := Result + '# summary page' + nl;
  FillSummaryPage;
  Result := Result + GridDump + nl;
  Result := Result + '# history page' + nl;
  FillHistoryPage;
  Result := Result + GridDump;
  { 补一份原始数值，方便和 Python 独立解码逐位对照 }
  Result := Result + nl + '# raw rows' + nl;
  for i := 0 to High(FRows) do
    Result := Result + Format('slot=%d tree=%d type=%d reps=%d interval=%.6f ' +
      'af=%.6f created=%.6f last=%.6f next=%.6f hasLast=%d title=[%s]',
      [FRows[i].Slot, FRows[i].TreeIndex, FRows[i].Kind, FRows[i].Reps,
       FRows[i].Interval, FRows[i].AF, FRows[i].Created, FRows[i].LastReview,
       FRows[i].NextReview, Ord(FRows[i].HasLast), FRows[i].Title]) + nl;
  Result := Result + Format('summary: slots=%d live=%d topics=%d items=%d concepts=%d ' +
    'other=%d memorized=%d avAF=%.6f avIV=%.6f afCount=%d ivCount=%d history=%d historyLive=%d',
    [FSummary.Slots, FSummary.Live, FSummary.Topics, FSummary.Items, FSummary.Concepts,
     FSummary.Other, FSummary.Memorized, FSummary.AvAF, FSummary.AvInterval,
     FSummary.AFCount, FSummary.IVCount, FSummary.HistoryRecords,
     FSummary.HistoryLive]) + nl;
end;

function TStats.ExportReport(const APath: string): Boolean;
var
  f: TStringList;
  dir: string;
begin
  Result := False;
  f := TStringList.Create;
  try
    f.Add('SuperMemo 19 rebuild - Statistics report');
    f.Add('collection: ' + FCollection.Name);
    f.Add('root: ' + FCollection.Root);
    f.Add('generated: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    f.Add('');
    f.Add('--- summary ---');
    ShowPage(PAGE_SUMMARY);
    f.Text := f.Text + GridDump;
    f.Add('--- elements ---');
    ShowPage(PAGE_ELEMENTS);
    f.Text := f.Text + GridDump;
    dir := ExtractFileDir(APath);
    if dir <> '' then
      ForceDirectories(dir);
    f.SaveToFile(APath);
    Result := True;
  finally
    f.Free;
  end;
end;

function TStats.RowSlotOfGridRow(const AGridRow: Integer): Integer;
begin
  Result := 0;
  if FPage <> PAGE_ELEMENTS then
    Exit;
  if (AGridRow >= 1) and (AGridRow - 1 <= High(FRows)) then
    Result := FRows[AGridRow - 1].Slot;
end;

procedure TStats.JumpToSlot(const ASlot: Integer);
var
  needLoad: Boolean;
begin
  if (ASlot <= 0) or (ElWind = nil) then
    Exit;
  needLoad := True;
  if FCollection <> nil then
    if Pos(FCollection.Name, ElWind.Caption) > 0 then
      needLoad := False;
  try
    if needLoad and (FCollection <> nil) then
      ElWind.LoadCollection(FCollection.Root);
    ElWind.ShowElement(ASlot);
    ElWind.Show;
    ElWind.BringToFront;
  except
    on E: Exception do
      SetStatus('cannot show slot ' + IntToStr(ASlot) + ': ' + E.Message);
  end;
end;

{ ------------------------------------------------------------------ 事件 }

procedure TStats.BuildPageButtons;
{ 页签放在状态栏上方的一条扁平工具栏里。不用 ToolBar1：那个工具栏靠
  ShowCaptions 才显示文字，而打开它会把 ToolButton4 / Graphs4DBtn 这些
  .lfm 里的图标按钮名字也一起写出来。 }
var
  i: Integer;
  caps: array[0..2] of string;
  b: TSpeedButton;
begin
  caps[0] := 'Elements';
  caps[1] := 'Summary';
  caps[2] := 'History';

  FPageBar := TPanel.Create(Self);
  FPageBar.Parent := Self;
  FPageBar.Name := 'PageBar';
  FPageBar.Align := alBottom;
  FPageBar.Height := 26;
  FPageBar.BevelOuter := bvNone;
  FPageBar.Caption := '';
  FPageBar.TabOrder := 5;

  for i := 0 to 2 do
  begin
    b := TSpeedButton.Create(Self);
    b.Parent := FPageBar;
    b.Name := 'PageBtn' + IntToStr(i);
    b.Left := 4 + i * 92;
    b.Top := 3;
    b.Width := 86;
    b.Height := 21;
    b.Caption := caps[i];
    b.Flat := True;
    b.GroupIndex := 1;
    b.AllowAllUp := False;
    b.Down := (i = PAGE_ELEMENTS);
    b.Tag := i;
    b.ShowHint := True;
    b.Hint := caps[i] + ' page (Ctrl+' + IntToStr(i + 1) + ')';
    b.OnClick := @PageButtonClick;
    FPageButtons[i] := b;
  end;
end;

procedure TStats.PageButtonClick(Sender: TObject);
begin
  if Sender is TSpeedButton then
    ShowPage(TSpeedButton(Sender).Tag);
end;

procedure TStats.FormCreate(Sender: TObject);
var
  root: string;
begin
  FPage := PAGE_ELEMENTS;
  Width := 900;
  Height := 640;
  Position := poDesigned;
  if Left + Width > Screen.Width then
    Left := 20;

  { .lfm 的网格是 2 列、FixedRows = 0、可编辑：这里按页重建，并且关掉编辑，
    免得在统计表里误输入把数据搞脏 }
  StringGrid1.Options := StringGrid1.Options - [goEditing, goAlwaysShowEditor, goRowMoving];
  StringGrid1.FixedRows := 1;
  StringGrid1.FixedCols := 0;
  { .lfm 里网格底色是黄的，行数以下的空白会露出一大片黄；统计表用白底 }
  StringGrid1.Color := clWhite;
  StringGrid1.FixedColor := clBtnFace;
  StringGrid1.Font.Name := 'Consolas';
  StringGrid1.Font.Height := -13;
  StringGrid1.ScrollBars := ssBoth;
  StringGrid1.OnDblClick := @GridDblClick;

  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Name := 'StatusBar1';
  FStatus.SimplePanel := True;
  FStatus.Align := alBottom;
  FStatus.Panels.Clear;

  BuildPageButtons;

  root := ResolveRoot;
  if IsCollectionRoot(root) then
    LoadCollectionRoot(root)
  else
  begin
    StringGrid1.ColCount := 2;
    StringGrid1.RowCount := 2;
    StringGrid1.Cells[0, 0] := 'No collection';
    StringGrid1.Cells[1, 0] := 'open one with --open=COLLECTION';
    SetStatus('No collection open.');
  end;
end;

procedure TStats.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  FreeAndNil(FCollection);
  SetLength(FRows, 0);
  SetLength(FHistory, 0);
end;

procedure TStats.FormResize(Sender: TObject);
begin
  if (StringGrid1 <> nil) and StringGrid1.Visible then
    StringGrid1.Invalidate;
end;

procedure TStats.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if AKey = VK_F5 then
  begin
    if FCollection <> nil then
      LoadCollectionRoot(FCollection.Root);
    AKey := 0;
    Exit;
  end;
  if ssCtrl in AShift then
  begin
    if AKey = Ord('1') then
    begin
      ShowPage(PAGE_ELEMENTS);
      AKey := 0;
    end
    else if AKey = Ord('2') then
    begin
      ShowPage(PAGE_SUMMARY);
      AKey := 0;
    end
    else if AKey = Ord('3') then
    begin
      ShowPage(PAGE_HISTORY);
      AKey := 0;
    end;
  end;
end;

procedure TStats.GridDblClick(Sender: TObject);
var
  slot: Integer;
begin
  slot := RowSlotOfGridRow(StringGrid1.Row);
  if slot > 0 then
  begin
    SetStatus(Format('slot %d - opening in the element window', [slot]));
    JumpToSlot(slot);
  end
  else
    SetStatus('double-click a row of the Elements page to open that element');
end;

procedure TStats.StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer;
  ARect: TRect; AState: TGridDrawState);
var
  g: TStringGrid;
  s: string;
  flags: Cardinal;
begin
  g := TStringGrid(Sender);
  with g.Canvas do
  begin
    if gdSelected in AState then
      Brush.Color := clHighlight
    else if AARow < g.FixedRows then
      Brush.Color := $00E8D8C8
    else if (FPage = PAGE_ELEMENTS) and (AARow > 0) and (AARow - 1 <= High(FRows)) then
    begin
      case FRows[AARow - 1].Kind of
        SM_TYPE_ITEM: Brush.Color := $00F0F0FF;
        SM_TYPE_CONCEPT: Brush.Color := $00F0FFF0;
      else
        Brush.Color := clWhite;
      end;
      if FRows[AARow - 1].Title = '' then
        Brush.Color := $00EEEEEE;
    end
    else
      Brush.Color := clWhite;
    FillRect(ARect);

    s := g.Cells[ACol, AARow];
    if gdSelected in AState then
      Font.Color := clHighlightText
    else if AARow < g.FixedRows then
      Font.Color := clNavy
    else
      Font.Color := clBlack;
    Font.Style := [];
    if AARow < g.FixedRows then
      Font.Style := [fsBold];

    flags := DT_LEFT or DT_SINGLELINE or DT_NOPREFIX;
    { 数字列右对齐，和原版统计窗口一样 }
    if (FPage = PAGE_ELEMENTS) and (AARow > 0) and (ACol >= 3) and (ACol <= 5) then
      flags := DT_RIGHT or DT_SINGLELINE or DT_NOPREFIX;
    DrawText(Handle, PChar(s), Length(s), ARect, flags);
  end;
end;

procedure TStats.StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
var
  slot: Integer;
begin
  if AKey = VK_RETURN then
  begin
    slot := RowSlotOfGridRow(StringGrid1.Row);
    if slot > 0 then
      JumpToSlot(slot);
    AKey := 0;
  end;
end;

procedure TStats.StringGrid1MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  c, r: Integer;
  slot: Integer;
begin
  if AButton <> mbLeft then
    Exit;
  StringGrid1.MouseToCell(X, AY, c, r);
  slot := RowSlotOfGridRow(r);
  if slot > 0 then
    SetStatus(Format('tree %d  slot %d  %s  reps=%d interval=%s AF=%s next=%s',
      [FRows[r - 1].TreeIndex, slot, StatTypeName(FRows[r - 1].Kind),
       FRows[r - 1].Reps, FmtDays(FRows[r - 1].Interval), FmtAF(FRows[r - 1].AF),
       FmtDateOrDash(FRows[r - 1].NextReview, FRows[r - 1].HasLast)]));
end;

procedure TStats.StringGrid1MouseMove(Sender: TObject; AShift: TShiftState; X, AY: Integer);
var
  c, r: Integer;
begin
  StringGrid1.MouseToCell(X, AY, c, r);
  if (r >= 0) and (r < StringGrid1.RowCount) and (c >= 0) and (c < StringGrid1.ColCount) then
    StringGrid1.Hint := StringGrid1.Cells[c, r];
  StringGrid1.ShowHint := StringGrid1.Hint <> '';
end;

procedure TStats.StringGrid1RowMoved(Sender: TObject; FromIndex, AToIndex: Integer);
begin
  { goRowMoving 在 FormCreate 里已经关掉；这里保留一个可见反馈 }
  SetStatus(Format('row %d -> %d (display order only; the tree order is in column 1)',
    [FromIndex, AToIndex]));
end;

procedure TStats.WorkloadBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  { Workload：打开已经重建好的 TWorkload 日历/负载窗口（它真读 info\workload.dat
    与元素记录算 burden）。 }
  OpenStatsWindow('TWorkload', 'Workload', 'WorkloadBtnClick', Sender);
  WiredAction(Sender, 'WorkloadBtnClick');
end;

procedure TStats.AnalysisBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  { Analysis：TAnalysisDlg 真读 stats\*.dat 并画柱状图（burden / retention /
    itemburden …，见 uAnalysisDlg 单元头）。 }
  OpenStatsWindow('TAnalysisDlg', 'Analysis', 'AnalysisBtnClick', Sender);
  WiredAction(Sender, 'AnalysisBtnClick');
end;

procedure TStats.Graphs4DBtnClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  { Graphs 4D：TRepGraphDlg 画复习历史的四维图（元素/次数/间隔/AF）。 }
  OpenStatsWindow('TRepGraphDlg', '4D graphs', 'Graphs4DBtnClick', Sender);
  WiredAction(Sender, 'Graphs4DBtnClick');
end;

procedure TStats.WarriorLayoutBtnClick(Sender: TObject);
begin
  { warrior layout：把网格铺满、恢复默认列宽 }
  Width := 900;
  Height := 640;
  ShowPage(FPage);
  SetStatus('warrior layout applied (900 x 640, default columns)');
end;

procedure TStats.MICalendarClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  { Calendar 右键项：原版打开的就是 Workload 日历窗口 }
  OpenStatsWindow('TWorkload', 'Calendar', 'MICalendarClick', Sender);
  WiredAction(Sender, 'MICalendarClick');
end;

{ ── 本轮新接的共享实现 ─────────────────────────────────────────────── }

procedure TStats.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TStats.OpenStatsWindow(const AKey, ATitle, AHandler: string; Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if OpenRebuiltForm(AKey) then
    SetStatus(ATitle + ' window opened (' + AKey + ')')
  else
    SetStatus(ATitle + ' window could not be created: ' + AKey + ' is not registered');
end;

{ stats\<name>.dat：4 字节/天的小端 int32，无文件头。原版把 EXTEST 这类
  小集合的这些文件放在集合根目录，ABC 这类放在 stats\ 子目录 —— 两边都找。 }
function TStats.ReadStatSeries(const AName: string; out Data: TIntArray): Boolean;
var
  path: string;
  fs: TFileStream;
  raw: TBytes;
  n, i: Integer;
begin
  Result := False;
  SetLength(Data, 0);
  if FCollection = nil then
    Exit;
  path := IncludeTrailingPathDelimiter(FCollection.Root) + 'stats' + PathDelim + AName + '.dat';
  if not FileExists(path) then
    path := IncludeTrailingPathDelimiter(FCollection.Root) + AName + '.dat';
  if not FileExists(path) then
    Exit;
  fs := TFileStream.Create(path, fmOpenRead or fmShareDenyNone);
  try
    n := fs.Size div 4;
    if n <= 0 then
      Exit;
    SetLength(raw, n * 4);
    fs.ReadBuffer(raw[0], n * 4);
  finally
    fs.Free;
  end;
  SetLength(Data, n);
  for i := 0 to n - 1 do
    Data[i] := PLongInt(@raw[i * 4])^;
  Result := True;
end;

function TStats.StatSeriesText(const AName: string; ADivisor: Integer): string;
var
  ser: TIntArray;
  v: Integer;
begin
  Result := '(missing)';
  if not ReadStatSeries(AName, ser) then
    Exit;
  v := ser[High(ser)];
  if ADivisor > 1 then
    Result := FormatFloat('0.00', v / ADivisor) + ' (' + IntToStr(Length(ser)) + ' day(s))'
  else
    Result := IntToStr(v) + ' (' + IntToStr(Length(ser)) + ' day(s))';
end;

procedure TStats.MIElementWindowClick(Sender: TObject);
begin
  if ElWind <> nil then
  begin
    ElWind.Show;
    ElWind.BringToFront;
    SetStatus('element window focused');
  end;
end;

procedure TStats.MIReportClick(Sender: TObject);
var
  path: string;
begin
  if FCollection = nil then
  begin
    SetStatus('no collection: nothing to report');
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(FCollection.Root) + 'reports' + PathDelim +
    'Statistics.txt';
  if ExportReport(path) then
    SetStatus('report written: ' + path)
  else
    SetStatus('report failed: ' + path);
end;

procedure TStats.MIRestoreLayoutClick(Sender: TObject);
begin
  Width := 900;
  Height := 640;
  Left := 40;
  Top := 40;
  ShowPage(PAGE_ELEMENTS);
  SetStatus('layout restored');
end;

procedure TStats.ToolButton5Click(Sender: TObject);
begin
  SetStatus('Statistics window: Ctrl+1 Elements, Ctrl+2 Summary, Ctrl+3 History, ' +
    'F5 reload, double-click a row to open the element.');
end;

initialization
  if GetClass('TStats') = nil then
    RegisterClass(TStats);

end.
