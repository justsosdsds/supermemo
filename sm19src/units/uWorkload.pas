unit uWorkload;

{ 学习负载窗口（Workload Calendar）—— **只读** 接线。

  这个窗口只做四件事：
    1. 读 info/workload.dat（LoadWorkload）显示未来/已排期每天要复习多少
       Item / Topic，按天分页（Daily），并给出预计耗时；
    2. 从元素记录算 burden（Σ 1/interval，Item 与 Topic 分开，×1000），
       显示平均每天、峰值一天；
    3. 预览今天的学习队列：OutstandingItems / OutstandingTopics，
       并按 [Learning] Topic Proportion 贪心交错出混合顺序（默认 5%，
       结果是 Item 先学完再学 Topic）；
    4. 把负载表导出成 CSV。

  **绝不写 workload.dat**：那是原版在复习/保存时自己维护的缓存表。
  本单元对集合只读（TFileStream 全是 fmOpenRead）；唯一的写路径是用户选择的
  CSV / 测试转储文件（ExportCSV、启动钩子里的 --workload-dump/-csv）。

  ── 字段口径（2026-12-01 校正后的布局，见 units/smsched.pas） ─────────
    +0   Byte     0=Topic 1=Item 4=Concept
    +2   LongInt  titleId（-1 = 空槽）
    +12  u16      reps
    +16  u16      interval（整数天）—— 下次复习 = DayOnly(+20) + interval
    +20  Double   元素建立/最近一次重复的 TDateTime
    +28  6B       A-Factor（Real48，指数在前）
    +34  6B       上一次重复的倍率 new/old —— **不是** interval
    workload.dat：8 字节/天，+0 u16 items、+2 u16 topics、+4 u32 未用；
    记录 #0 = 集合第一天（ElementInfo.dat 记录 #0 的 +20）。

  ── burden ───────────────────────────────────────────────────────────
    itemBurden  = round(Σ 1/interval over live Items  × 1000)
    topicBurden = round(Σ 1/interval over live Topics × 1000)
    burden      = round((Σitem + Σtopic) × 1000)     ← 先加再取整
    EXTEST：1667 / 4667 / 6333（与 stats\\burden.dat 逐值一致）。
    注意合计不能拿 1667+4667=6334 去凑 —— 原版是 6333，必须从未取整的和算。

  ── 为什么不直接用 smworkload.PredictWorkload ────────────────────────
    smworkload.pas 是 2026-12-01 早些时候写的，里面把 +34（倍率）当成
    interval 解码；smsched.pas 当天晚些时候由 Topic/Item 调度实验纠正为
    +16。本单元因此自己做「下次复习日」的分桶（ReadSchedInfo），
    只复用 smworkload 的 LoadWorkload / BuildTodayQueue / 平均分钟数。
    （已向协调人报告该接口问题；按任务边界没有改 smworkload.pas。）

  ── 界面 ─────────────────────────────────────────────────────────────
    .lfm 里的 DailyTab + StringGrid1、MonthlyTab + StringGrid2 直接用；
    其余控件全部运行期创建（不改 .lfm）：
      - 底部 TStatusBar：burden / 平均 / 峰值 / 队列计数
      - GraphTab 里一个 TPaintBox：柱状图（Smooth / Zoom 有实际效果）
      - 新增 Queue 页：今天队列 + 混合顺序；双击某天/眼睛按钮显示当天明细
    导航：Home=排期第一天；Back/Ahead 一次一周（7 天）；Back4/Ahead4 四周；
    End=最后一个有负载的天。TypeCombo：Workload / Items only / Topics only。
    FormatCombo：日期的五种写法。Export / MIExportData 导出 CSV。 }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus,
  StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl,
  CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf,
  LResources, compat, smactions, smcollection, smworkload, smsched, smsettings,
  IniFiles;

const
  WM_DAYS_VISIBLE  = 28;   { 一屏 4 个面板，每面板 7 天 }
  WM_PANEL_DAYS    = 7;
  WM_PANELS_JUMP   = 4;

  WM_BG_HEADER     = $00E8D8C8;
  WM_BG_EMPTY      = $00F4F4F4;
  WM_BG_TODAY      = $00D8F4D8;
  WM_BG_ITEM       = $00FFF0E8;
  WM_BG_TOPIC      = $00ECF8EC;

type
  TWorkloadMode = (wmAll, wmItems, wmTopics);

  { 一个元素的调度快照（队列 / 当天明细用） }
  TWorkloadElementInfo = record
    Slot: Integer;
    Kind: Byte;          { 0 = Topic, 1 = Item }
    Title: string;
    Reps: Integer;
    Interval: Integer;   { +16，整数天 }
    NextDate: TDateTime;
  end;
  TWorkloadElementInfos = array of TWorkloadElementInfo;

  { 按月聚合的一行（Monthly 页） }
  TWorkloadMonthInfo = record
    Year: Word;
    MonthNo: Word;
    Days: Integer;
    Items: Integer;
    Topics: Integer;
    Total: Integer;
    Minutes: Double;
    FirstIndex: Integer;
  end;
  TWorkloadMonthInfos = array of TWorkloadMonthInfo;

  TWorkload = class(TForm)
    PageControl1: TPageControl;
    DailyTab: TTabSheet;
    StringGrid1: TStringGrid;
    MonthlyTab: TTabSheet;
    StringGrid2: TStringGrid;
    GraphTab: TTabSheet;
    ToolBar1: TToolBar;
    ToolButton1: TToolButton;
    ToolButton9: TToolButton;
    ToolButton3: TToolButton;
    ToolButton4: TToolButton;
    ToolButton5: TToolButton;
    ToolButton6: TToolButton;
    ToolButton7: TToolButton;
    ToolButton8: TToolButton;
    ToolButton10: TToolButton;
    ZoomIn: TToolButton;
    ZoomOut: TToolButton;
    ToolButton14: TToolButton;
    SmoothBtn: TToolButton;
    ToolButton13: TToolButton;
    ToolButton2: TToolButton;
    ExportWorkload: TToolButton;
    ToolButton12: TToolButton;
    TypeCombo: TComboBox;
    ChangeType: TToolButton;
    FormatCombo: TComboBox;
    WorkloadLabel: TLabel;
    PopupMenu1: TPopupMenu;
    MIDaily: TMenuItem;
    MIMonthly: TMenuItem;
    Workloadgraph1: TMenuItem;
    N1: TMenuItem;
    MIGoTo: TMenuItem;
    View1: TMenuItem;
    MISwitchPanels: TMenuItem;
    N2: TMenuItem;
    MIExportData: TMenuItem;
    N4: TMenuItem;
    Close1: TMenuItem;
    procedure Ahead4Click(Sender: TObject);
    procedure AheadClick(Sender: TObject);
    procedure Back4Click(Sender: TObject);
    procedure BackClick(Sender: TObject);
    procedure ChangeTypeClick(Sender: TObject);
    procedure Close1Click(Sender: TObject);
    procedure End_Click(Sender: TObject);
    procedure EyeButtonClick(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormatComboChange(Sender: TObject);
    procedure HomeClick(Sender: TObject);
    procedure MIDailyClick(Sender: TObject);
    procedure MIExportDataClick(Sender: TObject);
    procedure MIGoToClick(Sender: TObject);
    procedure MIMonthlyClick(Sender: TObject);
    procedure MISwitchPanelsClick(Sender: TObject);
    procedure PageControl1Change(Sender: TObject);
    procedure PageControl1Changing(Sender: TObject; var AAllowChange: Boolean);
    procedure SmoothBtnClick(Sender: TObject);
    procedure StringGrid1DblClick(Sender: TObject);
    procedure StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer; ARect: TRect; AState: TGridDrawState);
    procedure StringGrid1KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
    procedure StringGrid2DblClick(Sender: TObject);
    procedure StringGrid2KeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure StringGrid2MouseDown(Sender: TObject; AButton: TMouseButton; AShift: TShiftState; X, AY: Integer);
    procedure StringGrid2SelectCell(Sender: TObject; ACol, AARow: Integer; var ACanSelect: Boolean);
    procedure TypeComboChange(Sender: TObject);
    procedure Workloadgraph1Click(Sender: TObject);
    procedure ZoomInClick(Sender: TObject);
    procedure ZoomOutClick(Sender: TObject);
  private
    FCollection: TSMCollection;
    FElements: TSMElements;

    FWorkload: TSMWorkload;         { workload.dat（或缺失时的预测） }
    FMonths: TWorkloadMonthInfos;
    FDayElements: TWorkloadElementInfos;   { 当天明细 }
    FDayDetailDate: TDateTime;
    FFirstDay: TDateTime;
    FTodayIndex: Integer;           { 今天相对第一天的天序号（高亮用） }
    FWindowStart: Integer;
    FSelectedDay: Integer;
    FMode: TWorkloadMode;
    FFormatIdx: Integer;
    FLoaded: Boolean;
    FBusy: Integer;

    FAvgMinPerRep: Double;
    FBurdenItemF: Double;
    FBurdenTopicF: Double;
    FBurdenItems: Integer;
    FBurdenTopics: Integer;
    FBurdenTotal: Integer;
    FDays: Integer;                 { 第一天到最后一个有负载的日子 }
    FItemsTotal: Integer;
    FTopicsTotal: Integer;
    FAvgPerDay: Double;
    FPeakCount: Integer;
    FPeakDate: TDateTime;
    FLastLoadIndex: Integer;

    FItemsQueue: TIntArray;         { info/OutstandingItems.sub }
    FTopicsQueue: TIntArray;        { info/OutstandingTopics.sub }
    FMixedQueue: TIntArray;         { Auto-sort 交错预览 }
    FPersistedQueue: TIntArray;     { info/Outstanding.sub }
    FProportion: Integer;
    FQueueIsDay: Boolean;

    FStatus: TStatusBar;
    FQueueTab: TTabSheet;
    FQueueGrid: TStringGrid;
    FQueueLabel: TLabel;
    FGraph: TPaintBox;
    FGraphSmooth: Boolean;
    FGraphZoom: Integer;

    procedure BuildRuntimeControls;
    procedure RestoreGridLayout;
    procedure SetupGrid(AGrid: TStringGrid);
    procedure FillPlaceholder;

    function ResolveRoot: string;
    function CollectionFile(const ASub: string): string;
    function IsCollectionRoot(const ARoot: string): Boolean;

    procedure LoadData;
    procedure ComputeMetrics;
    procedure ComputeDailyStats;
    procedure ComputeMonths;
    procedure BuildQueueData;
    procedure BuildPredictedWorkload(ADays: Integer);
    procedure CollectDueQueues(out ATopics, AItems: TIntArray);
    procedure MixQueues(const AItems, ATopics: TIntArray; AProportion: Integer;
      out AMixed: TIntArray);

    function ElementInfoAtSlot(ASlot: Integer; out AInfo: TWorkloadElementInfo): Boolean;
    procedure BuildDayDetail(ADate: TDateTime);
    procedure SetWindowToDate(ADate: TDateTime);

    procedure RefreshView;
    procedure FillDailyGrid;
    procedure FillMonthlyGrid;
    procedure FillQueueGrid;
    procedure FillQueuePreview;
    procedure FillDayDetailGrid;
    procedure UpdateQueueLabel;
    procedure UpdateStatus;
    procedure UpdateGraphState;

    procedure ApplyModeFromCombo;
    function ComboTextIndex(AC: TComboBox): Integer;
    function FormatDay(ADate: TDateTime): string;
    function VisibleRowCount: Integer;
    procedure SetStatus(const S: string);

    procedure GraphPaint(Sender: TObject);
    procedure QueueGridDraw(Sender: TObject; ACol, AARow: Integer; ARect: TRect;
      AState: TGridDrawState);
  public
    { 宿主 / 测试入口 }
    procedure OpenCollection(const ARoot: string);
    procedure ShowTab(const AName: string);
    procedure ShowDayDetailForDate(const ADate: TDateTime);
    procedure ShowSelectedDayDetail;
    function FullDump: string;
    function RunSelfTest: string;
    function ExportCSV(const APath: string): Boolean;
    function QueueSlots(const AKind: string): TIntArray;
    function SelectedDate: TDateTime;
    property Collection: TSMCollection read FCollection;
    property BurdenTotal: Integer read FBurdenTotal;
    property BurdenItems: Integer read FBurdenItems;
    property BurdenTopics: Integer read FBurdenTopics;
    property WorkloadRecordCount: Integer read FLastLoadIndex;
  end;

var
  Workload: TWorkload;

implementation

{$R *.lfm}

{ ================================================================== 小工具 }

function DayOnly(const AValue: TDateTime): TDateTime;
begin
  Result := Int(AValue);
end;

function LiveInt(const AValue: Int64): Integer;
begin
  if AValue > High(Integer) then
    Result := High(Integer)
  else if AValue < Low(Integer) then
    Result := Low(Integer)
  else
    Result := Integer(AValue);
end;

function DateText(const AValue: TDateTime): string;
begin
  if AValue <= 0 then
    Result := '-'
  else
    Result := FormatDateTime('yyyy-mm-dd', AValue);
end;

function CleanTitle(const S: string): string;
var
  t: string;
begin
  t := StringReplace(S, #13, ' ', [rfReplaceAll]);
  t := StringReplace(t, #10, ' ', [rfReplaceAll]);
  t := StringReplace(t, #9, ' ', [rfReplaceAll]);
  t := Trim(t);
  if Length(t) > 60 then
    t := Copy(t, 1, 60) + '...';
  Result := t;
end;

{ 明细里 Item 排 Topic 前面（与混合队列一致） }
function KindOrder(AKind: Byte): Integer;
begin
  if AKind = SM_TYPE_ITEM then
    Result := 0
  else
    Result := 1;
end;

function SlotsText(const A: TIntArray): string;
var
  i: Integer;
begin
  if Length(A) = 0 then
    Exit('[]');
  Result := '[';
  for i := 0 to High(A) do
  begin
    if i > 0 then
      Result := Result + ', ';
    Result := Result + IntToStr(A[i]);
  end;
  Result := Result + ']';
end;

{ 读 int32 数组（priority.sub / Outstanding*.sub 都是这个形态） }
function ReadInt32File(const APath: string; out AData: TIntArray): Boolean;
var
  St: TFileStream;
  N: Integer;
begin
  SetLength(AData, 0);
  Result := False;
  if not FileExists(APath) then
    Exit;
  try
    St := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      N := St.Size div SizeOf(LongInt);
      if N < 0 then
        N := 0;
      SetLength(AData, N);
      if N > 0 then
        St.ReadBuffer(AData[0], N * SizeOf(LongInt));
    finally
      St.Free;
    end;
    Result := True;
  except
    SetLength(AData, 0);
    Result := False;
  end;
end;

{ CSV 用 UTF-8 + BOM 写：集合目录可能含中文，Excel 直接双击也能认。 }
procedure SaveUtf8File(const APath, AText: string);
var
  St: TFileStream;
  Data: RawByteString;
  Bom: array[0..2] of Byte = ($EF, $BB, $BF);
  Dir: string;
begin
  Dir := ExtractFileDir(APath);
  if Dir <> '' then
    ForceDirectories(Dir);
  Data := UTF8Encode(AText);
  St := TFileStream.Create(APath, fmCreate);
  try
    St.WriteBuffer(Bom[0], 3);
    if Length(Data) > 0 then
      St.WriteBuffer(Data[1], Length(Data));
  finally
    St.Free;
  end;
end;

function ElementRecBytes(const AElem: TSMElement): TBytes;
begin
  SetLength(Result, smsched.SM_ELEMENT_SIZE);
  Move(AElem.Raw[0], Result[0], smsched.SM_ELEMENT_SIZE);
end;

{ +16 interval 与 +20 的「下次复习日」。+34 是倍率，不参与。 }
function NextReviewOf(const ARec: TBytes; out AInfo: TSMSchedInfo): Boolean;
begin
  Result := False;
  AInfo.Reps := 0;
  AInfo.Interval := 0;
  AInfo.Ratio := 0;
  AInfo.AF := 0;
  AInfo.Created := 0;
  AInfo.LastReview := 0;
  AInfo.HasLastReview := False;
  AInfo.ForgettingIndex := 0;
  try
    AInfo := ReadSchedInfo(ARec);
    Result := AInfo.Created > 0;
  except
    Result := False;
  end;
end;

{ ================================================================== 运行时控件 }

procedure TWorkload.SetupGrid(AGrid: TStringGrid);
begin
  if AGrid = nil then
    Exit;
  AGrid.Options := AGrid.Options - [goEditing, goAlwaysShowEditor, goRowMoving,
    goColMoving, goRowSelect];
  AGrid.FixedRows := 1;
  AGrid.FixedCols := 0;
  AGrid.Color := clWhite;
  AGrid.FixedColor := WM_BG_HEADER;
  AGrid.Font.Name := 'Consolas';
  AGrid.Font.Height := -13;
  AGrid.ScrollBars := ssBoth;
  AGrid.DefaultRowHeight := 20;
  AGrid.DefaultColWidth := 72;
  AGrid.Visible := True;
end;

procedure TWorkload.BuildRuntimeControls;
begin
  { 底部状态栏：burden / 平均 / 峰值 / 队列计数 }
  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Name := 'StatusBar1';
  FStatus.SimplePanel := True;
  FStatus.Align := alBottom;
  FStatus.Panels.Clear;
  FStatus.SimpleText := 'Workload: no collection.';

  { Graph 页：.lfm 里这个 TabSheet 是空的，运行期放一个 PaintBox }
  FGraph := TPaintBox.Create(Self);
  FGraph.Parent := GraphTab;
  FGraph.Name := 'WorkloadGraphPaint';
  FGraph.Align := alClient;
  FGraph.OnPaint := @GraphPaint;

  { Queue 页：.lfm 里没有，运行期加一个 TabSheet + 标签 + 网格 }
  FQueueTab := TTabSheet.Create(PageControl1);
  FQueueTab.PageControl := PageControl1;
  FQueueTab.Name := 'QueueTab';
  FQueueTab.Caption := '&Queue';
  FQueueTab.ImageIndex := 3;

  FQueueLabel := TLabel.Create(Self);
  FQueueLabel.Parent := FQueueTab;
  FQueueLabel.Name := 'QueueCaption';
  FQueueLabel.Align := alTop;
  FQueueLabel.Height := 66;
  FQueueLabel.AutoSize := False;
  FQueueLabel.WordWrap := True;
  FQueueLabel.Transparent := True;
  FQueueLabel.Font.Height := -12;
  FQueueLabel.Caption := 'Queue preview';

  FQueueGrid := TStringGrid.Create(Self);
  FQueueGrid.Parent := FQueueTab;
  FQueueGrid.Name := 'QueueGrid';
  FQueueGrid.Align := alClient;
  FQueueGrid.Top := 66;
  SetupGrid(FQueueGrid);
  FQueueGrid.OnDrawCell := @QueueGridDraw;

  { .lfm 的两个网格：关掉编辑、白底、等宽字体；布局在 FormShow 里再钉一次
    （smactions.OpenRebuiltForm 的 PopulateForm 会把网格抢到窗体上） }
  SetupGrid(StringGrid1);
  SetupGrid(StringGrid2);
  StringGrid1.Align := alClient;
  StringGrid2.Align := alClient;

  { lfm 里的黄底网格：统计页用白底更好读；这里同样改成白底 }
  StringGrid1.Color := clWhite;
  StringGrid2.Color := clWhite;

  WorkloadLabel.AutoSize := False;
  WorkloadLabel.Width := 282;
  WorkloadLabel.Font.Height := -12;
  WorkloadLabel.Caption := 'burden -';

  if TypeCombo.ItemIndex < 0 then
    TypeCombo.ItemIndex := 0;
  if FormatCombo.ItemIndex < 0 then
    FormatCombo.ItemIndex := 0;

  SmoothBtn.Style := tbsCheck;
  SmoothBtn.Down := False;

  ClientWidth := 1059;
  ClientHeight := 805;
end;

procedure TWorkload.RestoreGridLayout;
begin
  if (StringGrid1 <> nil) and (StringGrid1.Parent <> DailyTab) then
    StringGrid1.Parent := DailyTab;
  if StringGrid1 <> nil then
  begin
    StringGrid1.Align := alClient;
    StringGrid1.Visible := True;
  end;
  if (StringGrid2 <> nil) and (StringGrid2.Parent <> MonthlyTab) then
    StringGrid2.Parent := MonthlyTab;
  if StringGrid2 <> nil then
  begin
    StringGrid2.Align := alClient;
    StringGrid2.Visible := True;
  end;
end;

procedure TWorkload.FillPlaceholder;
var
  i: Integer;
  head: array[0..5] of string;
begin
  head[0] := 'Rec';
  head[1] := 'Date';
  head[2] := 'Items';
  head[3] := 'Topics';
  head[4] := 'Total';
  head[5] := 'Minutes';
  Inc(FBusy);
  try
    if StringGrid1 <> nil then
    begin
      StringGrid1.ColCount := 6;
      StringGrid1.RowCount := 2;
      for i := 0 to 5 do
        StringGrid1.Cells[i, 0] := head[i];
      StringGrid1.Cells[0, 1] := '-';
      StringGrid1.Cells[1, 1] := 'no collection / workload.dat';
    end;
    if StringGrid2 <> nil then
    begin
      StringGrid2.ColCount := 6;
      StringGrid2.RowCount := 2;
      StringGrid2.Cells[0, 0] := 'Month';
      StringGrid2.Cells[1, 0] := 'Days';
      StringGrid2.Cells[2, 0] := 'Items';
      StringGrid2.Cells[3, 0] := 'Topics';
      StringGrid2.Cells[4, 0] := 'Total';
      StringGrid2.Cells[5, 0] := 'Minutes';
      StringGrid2.Cells[0, 1] := '-';
    end;
    if FQueueGrid <> nil then
    begin
      FQueueGrid.ColCount := 2;
      FQueueGrid.RowCount := 2;
      FQueueGrid.Cells[0, 0] := 'Queue';
      FQueueGrid.Cells[1, 0] := 'no collection';
    end;
    if FQueueLabel <> nil then
      FQueueLabel.Caption := 'No collection loaded.';
    if FGraph <> nil then
      FGraph.Invalidate;
  finally
    Dec(FBusy);
  end;
  UpdateStatus;
end;

{ ================================================================== 集合 }

function TWorkload.IsCollectionRoot(const ARoot: string): Boolean;
begin
  Result := (Trim(ARoot) <> '') and
    DirectoryExists(IncludeTrailingPathDelimiter(ARoot) + 'info');
end;

function TWorkload.CollectionFile(const ASub: string): string;
begin
  if FCollection = nil then
    Exit('');
  Result := IncludeTrailingPathDelimiter(FCollection.Root) + ASub;
end;

{ 和 uStats 一样的三层来源：smactions 设置的默认集合 -> sm19contents.ini ->
   元素窗口标题。菜单路径会在 OpenRebuiltForm 之前 SetDefaultCollection。 }
function TWorkload.ResolveRoot: string;
var
  ini: TIniFile;
  s: string;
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
end;

{ ================================================================== 数据 }

procedure TWorkload.OpenCollection(const ARoot: string);
var
  c: TSMCollection;
  root: string;
begin
  root := ExcludeTrailingPathDelimiter(Trim(ARoot));
  FreeAndNil(FCollection);
  FElements := nil;
  SetLength(FWorkload, 0);
  SetLength(FMonths, 0);
  SetLength(FDayElements, 0);
  SetLength(FItemsQueue, 0);
  SetLength(FTopicsQueue, 0);
  SetLength(FMixedQueue, 0);
  SetLength(FPersistedQueue, 0);
  FLoaded := False;
  FWindowStart := 0;
  FSelectedDay := -1;
  FQueueIsDay := False;

  if not IsCollectionRoot(root) then
  begin
    FillPlaceholder;
    SetStatus('Not a collection folder: ' + root);
    Exit;
  end;

  c := TSMCollection.Create(root);
  try
    if not c.Load then
    begin
      c.Free;
      FillPlaceholder;
      SetStatus('Cannot read collection: ' + root);
      Exit;
    end;
    FCollection := c;
  except
    on E: Exception do
    begin
      c.Free;
      FCollection := nil;
      FillPlaceholder;
      SetStatus('Collection error: ' + E.Message);
      Exit;
    end;
  end;

  LoadData;
  FLoaded := True;
  RefreshView;
  SetStatus(Format('%s: workload.dat %d record(s), burden %d',
    [FCollection.Name, Length(FWorkload), FBurdenTotal]));
  LogLine(Format('workload: opened %s, %d record(s), burden=%d (%d+%d)',
    [FCollection.Name, Length(FWorkload), FBurdenTotal, FBurdenItems, FBurdenTopics]));
end;

procedure TWorkload.LoadData;
var
  i: Integer;
  c: TSMCollection;
begin
  if FCollection = nil then
    Exit;
  c := FCollection;
  FElements := c.Elements;
  FFirstDay := CollectionFirstDay(c);
  if not LoadWorkload(c, FWorkload) then
    BuildPredictedWorkload(WM_DAYS_VISIBLE);
  if (FFirstDay <= 0) and (Length(FWorkload) > 0) then
  begin
    { ElementInfo 记录 #0 的日期读不到：以今天为第一天，别显示 1899 年 }
    FFirstDay := DayOnly(Now);
    for i := 0 to High(FWorkload) do
      FWorkload[i].Date := FFirstDay + i;
  end;
  FAvgMinPerRep := AverageMinutesPerRepetition(c);
  if FAvgMinPerRep < 0 then
    FAvgMinPerRep := 0;
  for i := 0 to High(FWorkload) do
    FWorkload[i].Minutes := FWorkload[i].Count * FAvgMinPerRep;
  FTodayIndex := Trunc(DayOnly(Now) - FFirstDay);
  ComputeMetrics;
  ComputeDailyStats;
  ComputeMonths;
  BuildQueueData;
  FSelectedDay := -1;
  FQueueIsDay := False;
end;

procedure TWorkload.ComputeMetrics;
var
  i: Integer;
  si: TSMSchedInfo;
  sumI, sumT: Double;
begin
  sumI := 0;
  sumT := 0;
  if FCollection <> nil then
    for i := 0 to High(FElements) do
    begin
      if FElements[i].TitleId < 0 then
        Continue;
      if (FElements[i].ElementType <> SM_TYPE_ITEM) and
         (FElements[i].ElementType <> SM_TYPE_TOPIC) then
        Continue;
      if not NextReviewOf(ElementRecBytes(FElements[i]), si) then
        Continue;
      if si.Interval <= 0 then
        Continue;
      if FElements[i].ElementType = SM_TYPE_ITEM then
        sumI := sumI + 1.0 / si.Interval
      else
        sumT := sumT + 1.0 / si.Interval;
    end;
  FBurdenItemF := sumI;
  FBurdenTopicF := sumT;
  FBurdenItems := LiveInt(Round(sumI * 1000.0));
  FBurdenTopics := LiveInt(Round(sumT * 1000.0));
  { 合计必须从未取整的和算：EXTEST 1667 + 4667 单独取整会得 6334，
    原版 stats\burden.dat 是 6333。 }
  FBurdenTotal := LiveInt(Round((sumI + sumT) * 1000.0));
end;

procedure TWorkload.ComputeDailyStats;
var
  i: Integer;
begin
  FDays := 0;
  FItemsTotal := 0;
  FTopicsTotal := 0;
  FPeakCount := 0;
  FPeakDate := 0;
  FLastLoadIndex := -1;
  for i := 0 to High(FWorkload) do
  begin
    Inc(FItemsTotal, FWorkload[i].Items);
    Inc(FTopicsTotal, FWorkload[i].Topics);
    if FWorkload[i].Count > 0 then
    begin
      FLastLoadIndex := i;
      if FWorkload[i].Count > FPeakCount then
      begin
        FPeakCount := FWorkload[i].Count;
        FPeakDate := FWorkload[i].Date;
      end;
    end;
  end;
  FDays := FLastLoadIndex + 1;
  if FDays > 0 then
    FAvgPerDay := (FItemsTotal + FTopicsTotal) / FDays
  else
    FAvgPerDay := 0;
end;

procedure TWorkload.ComputeMonths;
var
  i, n: Integer;
  y, m, d: Word;
begin
  SetLength(FMonths, 0);
  for i := 0 to High(FWorkload) do
  begin
    if FWorkload[i].Date <= 0 then
      Continue;
    DecodeDate(FWorkload[i].Date, y, m, d);
    n := Length(FMonths);
    if (n = 0) or (FMonths[n - 1].Year <> y) or (FMonths[n - 1].MonthNo <> m) then
    begin
      SetLength(FMonths, n + 1);
      FMonths[n].Year := y;
      FMonths[n].MonthNo := m;
      FMonths[n].Days := 0;
      FMonths[n].Items := 0;
      FMonths[n].Topics := 0;
      FMonths[n].Total := 0;
      FMonths[n].Minutes := 0;
      FMonths[n].FirstIndex := i;
    end;
    with FMonths[High(FMonths)] do
    begin
      Inc(Days);
      Inc(Items, FWorkload[i].Items);
      Inc(Topics, FWorkload[i].Topics);
      Inc(Total, FWorkload[i].Count);
      Minutes := Minutes + FWorkload[i].Minutes;
    end;
  end;
end;

{ workload.dat 缺失时的兜底：从元素自身的 +16 间隔预测未来 N 天。
   已逾期（下次复习 < 今天）的算在今天，因为它们今天就得学。 }
procedure TWorkload.BuildPredictedWorkload(ADays: Integer);
var
  i, off: Integer;
  si: TSMSchedInfo;
  today, next_: TDateTime;
begin
  SetLength(FWorkload, 0);
  if ADays <= 0 then
    Exit;
  today := DayOnly(Now);
  SetLength(FWorkload, ADays);
  for i := 0 to ADays - 1 do
  begin
    FWorkload[i].Date := today + i;
    FWorkload[i].Items := 0;
    FWorkload[i].Topics := 0;
    FWorkload[i].Count := 0;
    FWorkload[i].Minutes := 0;
  end;
  for i := 0 to High(FElements) do
  begin
    if FElements[i].TitleId < 0 then
      Continue;
    if (FElements[i].ElementType <> SM_TYPE_ITEM) and
       (FElements[i].ElementType <> SM_TYPE_TOPIC) then
      Continue;
    if not NextReviewOf(ElementRecBytes(FElements[i]), si) then
      Continue;
    next_ := DayOnly(si.Created) + Integer(Round(si.Interval));
    off := Trunc(next_ - today);
    if off < 0 then
      off := 0;
    if off >= ADays then
      Continue;
    if FElements[i].ElementType = SM_TYPE_ITEM then
      Inc(FWorkload[off].Items)
    else
      Inc(FWorkload[off].Topics);
    Inc(FWorkload[off].Count);
  end;
end;

procedure TWorkload.BuildQueueData;
var
  topics, items: TIntArray;
  ini: TIniFile;
begin
  SetLength(FItemsQueue, 0);
  SetLength(FTopicsQueue, 0);
  SetLength(FMixedQueue, 0);
  SetLength(FPersistedQueue, 0);
  FProportion := 5;
  if FCollection = nil then
    Exit;
  try
    ini := TIniFile.Create(CollectionFile('collection.ini'));
    try
      FProportion := ini.ReadInteger('Learning', 'Topic Proportion', 5);
    finally
      ini.Free;
    end;
  except
    FProportion := 5;
  end;
  if (FProportion < 0) or (FProportion > 100) then
    FProportion := 5;

  if not BuildTodayQueue(FCollection, topics, items) then
  begin
    SetLength(topics, 0);
    SetLength(items, 0);
    CollectDueQueues(topics, items);
  end;
  if (Length(topics) = 0) and (Length(items) = 0) then
    CollectDueQueues(topics, items);
  FTopicsQueue := topics;
  FItemsQueue := items;
  MixQueues(FItemsQueue, FTopicsQueue, FProportion, FMixedQueue);
  ReadInt32File(CollectionFile('info/Outstanding.sub'), FPersistedQueue);
end;

{ .sub 文件缺失时按 priority.sub 顺序重建（与报告 §4.2 同口径：只收到期） }
procedure TWorkload.CollectDueQueues(out ATopics, AItems: TIntArray);
var
  prio: TIntArray;
  i, slot, ni, nt: Integer;
  si: TSMSchedInfo;
  next_: TDateTime;
  today: TDateTime;
begin
  SetLength(ATopics, 0);
  SetLength(AItems, 0);
  if FCollection = nil then
    Exit;
  if not LoadPriorityQueue(FCollection, prio) then
    Exit;
  today := DayOnly(Now);
  ni := 0;
  nt := 0;
  for i := 0 to High(prio) do
  begin
    slot := prio[i];
    if (slot < 1) or (slot > Length(FElements)) then
      Continue;
    if FElements[slot - 1].TitleId < 0 then
      Continue;
    if (FElements[slot - 1].ElementType <> SM_TYPE_ITEM) and
       (FElements[slot - 1].ElementType <> SM_TYPE_TOPIC) then
      Continue;
    if not NextReviewOf(ElementRecBytes(FElements[slot - 1]), si) then
      Continue;
    next_ := DayOnly(si.Created) + Integer(Round(si.Interval));
    if next_ > today then
      Continue;
    if FElements[slot - 1].ElementType = SM_TYPE_ITEM then
    begin
      SetLength(AItems, ni + 1);
      AItems[ni] := slot;
      Inc(ni);
    end
    else
    begin
      SetLength(ATopics, nt + 1);
      ATopics[nt] := slot;
      Inc(nt);
    end;
  end;
end;

{ 报告 §4.4：ratio = itemsUsed / (itemsUsed + topicsUsed + 1)；
   只要 ratio < 1 - p/100 就放 Item（默认 p=5 = 95%）。 }
procedure TWorkload.MixQueues(const AItems, ATopics: TIntArray;
  AProportion: Integer; out AMixed: TIntArray);
var
  i, t, pos, ni, nt: Integer;
  takeItem: Boolean;
  ratio: Double;
begin
  SetLength(AMixed, 0);
  ni := Length(AItems);
  nt := Length(ATopics);
  if ni + nt = 0 then
    Exit;
  SetLength(AMixed, ni + nt);
  i := 0;
  t := 0;
  for pos := 0 to ni + nt - 1 do
  begin
    ratio := i / (i + t + 1);
    takeItem := ratio < (1.0 - AProportion / 100.0);
    if takeItem and (i >= ni) then
      takeItem := False;
    if (not takeItem) and (t >= nt) then
      takeItem := True;
    if takeItem then
    begin
      AMixed[pos] := AItems[i];
      Inc(i);
    end
    else
    begin
      AMixed[pos] := ATopics[t];
      Inc(t);
    end;
  end;
end;

function TWorkload.ElementInfoAtSlot(ASlot: Integer;
  out AInfo: TWorkloadElementInfo): Boolean;
var
  si: TSMSchedInfo;
begin
  AInfo.Slot := ASlot;
  AInfo.Kind := 255;
  AInfo.Title := '';
  AInfo.Reps := 0;
  AInfo.Interval := 0;
  AInfo.NextDate := 0;
  Result := False;
  if (FCollection = nil) or (ASlot < 1) or (ASlot > Length(FElements)) then
    Exit;
  if FElements[ASlot - 1].TitleId < 0 then
    Exit;
  if (FElements[ASlot - 1].ElementType <> SM_TYPE_ITEM) and
     (FElements[ASlot - 1].ElementType <> SM_TYPE_TOPIC) then
    Exit;
  if not NextReviewOf(ElementRecBytes(FElements[ASlot - 1]), si) then
    Exit;
  AInfo.Kind := FElements[ASlot - 1].ElementType;
  AInfo.Reps := si.Reps;
  AInfo.Interval := LiveInt(Round(si.Interval));
  AInfo.NextDate := DayOnly(si.Created) + AInfo.Interval;
  AInfo.Title := CleanTitle(FCollection.ElementText(FElements[ASlot - 1].TitleId));
  Result := True;
end;

procedure TWorkload.BuildDayDetail(ADate: TDateTime);
var
  i, n: Integer;
  si: TSMSchedInfo;
  rec: TBytes;
  next_: TDateTime;
  info: TWorkloadElementInfo;
  tmp: TWorkloadElementInfo;
begin
  SetLength(FDayElements, 0);
  FDayDetailDate := DayOnly(ADate);
  if FCollection = nil then
    Exit;
  n := 0;
  for i := 0 to High(FElements) do
  begin
    if FElements[i].TitleId < 0 then
      Continue;
    if (FElements[i].ElementType <> SM_TYPE_ITEM) and
       (FElements[i].ElementType <> SM_TYPE_TOPIC) then
      Continue;
    rec := ElementRecBytes(FElements[i]);
    if not NextReviewOf(rec, si) then
      Continue;
    next_ := DayOnly(si.Created) + Integer(Round(si.Interval));
    if Trunc(DayOnly(next_) - FDayDetailDate) <> 0 then
      Continue;
    info.Slot := i + 1;
    info.Kind := FElements[i].ElementType;
    info.Title := CleanTitle(FCollection.ElementText(FElements[i].TitleId));
    info.Reps := si.Reps;
    info.Interval := LiveInt(Round(si.Interval));
    info.NextDate := next_;
    SetLength(FDayElements, n + 1);
    FDayElements[n] := info;
    Inc(n);
  end;
  { Item 在前、Topic 在后，各自按槽位（= 优先级文件里的稳定顺序） }
  for n := 1 to High(FDayElements) do
  begin
    tmp := FDayElements[n];
    i := n - 1;
    while (i >= 0) and
      ((KindOrder(FDayElements[i].Kind) > KindOrder(tmp.Kind)) or
       ((FDayElements[i].Kind = tmp.Kind) and (FDayElements[i].Slot > tmp.Slot))) do
    begin
      FDayElements[i + 1] := FDayElements[i];
      Dec(i);
    end;
    FDayElements[i + 1] := tmp;
  end;
end;

procedure TWorkload.SetWindowToDate(ADate: TDateTime);
var
  idx, vis: Integer;
begin
  if (FFirstDay <= 0) or (Length(FWorkload) = 0) then
    Exit;
  idx := Trunc(DayOnly(ADate) - FFirstDay);
  if idx < 0 then
    idx := 0;
  if idx > High(FWorkload) then
    idx := High(FWorkload);
  vis := VisibleRowCount;
  if (vis <= 0) or (idx < FWindowStart) then
    FWindowStart := idx
  else if idx >= FWindowStart + vis then
    FWindowStart := idx - vis + 1;
  if FWindowStart < 0 then
    FWindowStart := 0;
  FSelectedDay := idx;
  RefreshView;
  Inc(FBusy);
  try
    StringGrid1.Row := idx - FWindowStart + 1;
  finally
    Dec(FBusy);
  end;
end;

function TWorkload.SelectedDate: TDateTime;
begin
  if (FSelectedDay >= 0) and (FSelectedDay <= High(FWorkload)) then
    Result := FWorkload[FSelectedDay].Date
  else
    Result := 0;
end;

{ ================================================================== 网格 }

function TWorkload.VisibleRowCount: Integer;
begin
  Result := Length(FWorkload) - FWindowStart;
  if Result > WM_DAYS_VISIBLE then
    Result := WM_DAYS_VISIBLE;
  if Result < 0 then
    Result := 0;
end;

function TWorkload.FormatDay(ADate: TDateTime): string;
const
  DAY_NAMES: array[1..7] of string =
    ('Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat');
  MON_NAMES: array[1..12] of string =
    ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
     'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
var
  y, m, d: Word;
begin
  if ADate <= 0 then
    Exit('-');
  DecodeDate(ADate, y, m, d);
  case FFormatIdx of
    1: Result := Format('%s %s %d, %d', [DAY_NAMES[DayOfWeek(ADate)],
         MON_NAMES[m], d, y]);
    2: Result := Format('%s %d, %d', [MON_NAMES[m], d, y]);
    3: Result := DAY_NAMES[DayOfWeek(ADate)];
    4: Result := Format('%.2d-%.2d', [m, d]);
  else
    Result := FormatDateTime('yyyy-mm-dd', ADate);
  end;
end;

procedure TWorkload.FillDailyGrid;
const
  HEAD: array[0..5] of string =
    ('Rec', 'Date', 'Items', 'Topics', 'Total', 'Minutes');
  COLW: array[0..5] of Integer = (48, 132, 66, 66, 66, 78);
var
  i, idx, rows, items, topics, shown: Integer;
  wd: TSMWorkloadDay;
begin
  if StringGrid1 = nil then
    Exit;
  Inc(FBusy);
  try
    rows := VisibleRowCount;
    StringGrid1.ColCount := 6;
    StringGrid1.FixedRows := 1;
    StringGrid1.FixedCols := 0;
    StringGrid1.RowCount := rows + 1;
    if StringGrid1.RowCount < 2 then
      StringGrid1.RowCount := 2;
    for i := 0 to 5 do
    begin
      StringGrid1.ColWidths[i] := COLW[i];
      StringGrid1.Cells[i, 0] := HEAD[i];
    end;
    for i := 0 to rows - 1 do
    begin
      idx := FWindowStart + i;
      wd := FWorkload[idx];
      items := wd.Items;
      topics := wd.Topics;
      shown := items + topics;
      case FMode of
        wmItems:
          begin
            topics := 0;
            shown := items;
          end;
        wmTopics:
          begin
            items := 0;
            shown := topics;
          end;
      end;
      StringGrid1.Cells[0, i + 1] := IntToStr(idx);
      StringGrid1.Cells[1, i + 1] := FormatDay(wd.Date);
      if FMode = wmTopics then
        StringGrid1.Cells[2, i + 1] := '-'
      else
        StringGrid1.Cells[2, i + 1] := IntToStr(wd.Items);
      if FMode = wmItems then
        StringGrid1.Cells[3, i + 1] := '-'
      else
        StringGrid1.Cells[3, i + 1] := IntToStr(wd.Topics);
      StringGrid1.Cells[4, i + 1] := IntToStr(shown);
      StringGrid1.Cells[5, i + 1] := FormatFloat('0.0', shown * FAvgMinPerRep);
    end;
    if rows = 0 then
    begin
      StringGrid1.Cells[0, 1] := '-';
      StringGrid1.Cells[1, 1] := 'no workload.dat records';
      StringGrid1.Cells[2, 1] := '-';
      StringGrid1.Cells[3, 1] := '-';
      StringGrid1.Cells[4, 1] := '-';
      StringGrid1.Cells[5, 1] := '-';
    end;
    for i := rows + 1 to StringGrid1.RowCount - 1 do
      StringGrid1.Rows[i].Clear;
    if rows > 0 then
      StringGrid1.Row := 1
    else
      StringGrid1.Row := 0;
  finally
    Dec(FBusy);
  end;
end;

procedure TWorkload.FillMonthlyGrid;
const
  HEAD: array[0..5] of string =
    ('Month', 'Days', 'Items', 'Topics', 'Total', 'Minutes');
  COLW: array[0..5] of Integer = (110, 62, 66, 66, 66, 78);
var
  i, items, topics, shown: Integer;
  m: TWorkloadMonthInfo;
begin
  if StringGrid2 = nil then
    Exit;
  Inc(FBusy);
  try
    StringGrid2.ColCount := 6;
    StringGrid2.FixedRows := 1;
    StringGrid2.FixedCols := 0;
    StringGrid2.RowCount := Length(FMonths) + 1;
    if StringGrid2.RowCount < 2 then
      StringGrid2.RowCount := 2;
    for i := 0 to 5 do
    begin
      StringGrid2.ColWidths[i] := COLW[i];
      StringGrid2.Cells[i, 0] := HEAD[i];
    end;
    for i := 0 to High(FMonths) do
    begin
      m := FMonths[i];
      items := m.Items;
      topics := m.Topics;
      shown := m.Total;
      case FMode of
        wmItems:
          begin
            topics := 0;
            shown := items;
          end;
        wmTopics:
          begin
            items := 0;
            shown := topics;
          end;
      end;
      StringGrid2.Cells[0, i + 1] := Format('%.4d-%.2d', [m.Year, m.MonthNo]);
      StringGrid2.Cells[1, i + 1] := IntToStr(m.Days);
      if FMode = wmTopics then
        StringGrid2.Cells[2, i + 1] := '-'
      else
        StringGrid2.Cells[2, i + 1] := IntToStr(m.Items);
      if FMode = wmItems then
        StringGrid2.Cells[3, i + 1] := '-'
      else
        StringGrid2.Cells[3, i + 1] := IntToStr(m.Topics);
      StringGrid2.Cells[4, i + 1] := IntToStr(shown);
      StringGrid2.Cells[5, i + 1] := FormatFloat('0.0', shown * FAvgMinPerRep);
    end;
    for i := Length(FMonths) + 1 to StringGrid2.RowCount - 1 do
      StringGrid2.Rows[i].Clear;
    if Length(FMonths) > 0 then
      StringGrid2.Row := 1
    else
      StringGrid2.Row := 0;
  finally
    Dec(FBusy);
  end;
end;

procedure TWorkload.UpdateQueueLabel;
var
  s1, s2: string;
  ii, tt, j: Integer;
begin
  if FQueueLabel = nil then
    Exit;
  if not FLoaded then
  begin
    FQueueLabel.Caption := 'No collection loaded.';
    Exit;
  end;
  if FQueueIsDay then
  begin
    ii := 0;
    tt := 0;
    for j := 0 to High(FDayElements) do
      if FDayElements[j].Kind = SM_TYPE_ITEM then
        Inc(ii)
      else
        Inc(tt);
    s1 := 'Day detail: ' + DateText(FDayDetailDate);
    s2 := Format('%d element(s) from +20 + round(+16 interval): ' +
      '%d item(s) / %d topic(s).', [Length(FDayElements), ii, tt]);
    if (FSelectedDay >= 0) and (FSelectedDay <= High(FWorkload)) then
    begin
      s1 := s1 + Format('  (record #%d)', [FSelectedDay]);
      if (FWorkload[FSelectedDay].Items = ii) and
         (FWorkload[FSelectedDay].Topics = tt) then
        s2 := s2 + Format('  workload.dat says %d / %d: MATCH',
          [FWorkload[FSelectedDay].Items, FWorkload[FSelectedDay].Topics])
      else
        s2 := s2 + Format('  workload.dat says %d / %d: MISMATCH',
          [FWorkload[FSelectedDay].Items, FWorkload[FSelectedDay].Topics]);
    end;
    FQueueLabel.Caption := s1 + LineEnding + s2;
  end
  else
    FQueueLabel.Caption :=
      Format('Today''s outstanding queue: %d item(s) + %d topic(s).  ' +
        'Topic proportion = %d%%; auto-sort preview is Item-first (ratio < %d%%).',
        [Length(FItemsQueue), Length(FTopicsQueue), FProportion, 100 - FProportion]) +
      LineEnding +
      'items ' + SlotsText(FItemsQueue) + '  +  topics ' + SlotsText(FTopicsQueue) +
      '  ->  mixed ' + SlotsText(FMixedQueue) +
      LineEnding + 'persisted info/Outstanding.sub: ' + SlotsText(FPersistedQueue);
end;

procedure TWorkload.FillQueuePreview;
var
  i, n: Integer;
  info: TWorkloadElementInfo;
  kind: string;
begin
  if FQueueGrid = nil then
    Exit;
  n := Length(FMixedQueue);
  FQueueGrid.ColCount := 6;
  FQueueGrid.FixedRows := 1;
  FQueueGrid.FixedCols := 0;
  FQueueGrid.RowCount := n + 1;
  if FQueueGrid.RowCount < 2 then
    FQueueGrid.RowCount := 2;
  FQueueGrid.ColWidths[0] := 44;
  FQueueGrid.ColWidths[1] := 64;
  FQueueGrid.ColWidths[2] := 50;
  FQueueGrid.ColWidths[3] := 380;
  FQueueGrid.ColWidths[4] := 66;
  FQueueGrid.ColWidths[5] := 96;
  FQueueGrid.Cells[0, 0] := '#';
  FQueueGrid.Cells[1, 0] := 'Kind';
  FQueueGrid.Cells[2, 0] := 'Slot';
  FQueueGrid.Cells[3, 0] := 'Title';
  FQueueGrid.Cells[4, 0] := 'Interval';
  FQueueGrid.Cells[5, 0] := 'Next';
  for i := 0 to n - 1 do
  begin
    if not ElementInfoAtSlot(FMixedQueue[i], info) then
    begin
      FQueueGrid.Cells[0, i + 1] := IntToStr(i + 1);
      FQueueGrid.Cells[1, i + 1] := '?';
      FQueueGrid.Cells[2, i + 1] := IntToStr(FMixedQueue[i]);
      FQueueGrid.Cells[3, i + 1] := '(slot not found)';
      FQueueGrid.Cells[4, i + 1] := '-';
      FQueueGrid.Cells[5, i + 1] := '-';
      Continue;
    end;
    if info.Kind = SM_TYPE_ITEM then
      kind := 'Item'
    else
      kind := 'Topic';
    FQueueGrid.Cells[0, i + 1] := IntToStr(i + 1);
    FQueueGrid.Cells[1, i + 1] := kind;
    FQueueGrid.Cells[2, i + 1] := IntToStr(info.Slot);
    FQueueGrid.Cells[3, i + 1] := info.Title;
    FQueueGrid.Cells[4, i + 1] := IntToStr(info.Interval);
    FQueueGrid.Cells[5, i + 1] := DateText(info.NextDate);
  end;
  if n = 0 then
  begin
    FQueueGrid.Cells[0, 1] := '-';
    FQueueGrid.Cells[1, 1] := '-';
    FQueueGrid.Cells[3, 1] := 'outstanding queue is empty';
  end;
end;

procedure TWorkload.FillDayDetailGrid;
var
  i, n: Integer;
  e: TWorkloadElementInfo;
  kind: string;
begin
  if FQueueGrid = nil then
    Exit;
  n := Length(FDayElements);
  FQueueGrid.ColCount := 6;
  FQueueGrid.RowCount := n + 1;
  if FQueueGrid.RowCount < 2 then
    FQueueGrid.RowCount := 2;
  FQueueGrid.ColWidths[0] := 44;
  FQueueGrid.ColWidths[1] := 64;
  FQueueGrid.ColWidths[2] := 50;
  FQueueGrid.ColWidths[3] := 380;
  FQueueGrid.ColWidths[4] := 66;
  FQueueGrid.ColWidths[5] := 96;
  FQueueGrid.Cells[0, 0] := '#';
  FQueueGrid.Cells[1, 0] := 'Kind';
  FQueueGrid.Cells[2, 0] := 'Slot';
  FQueueGrid.Cells[3, 0] := 'Title';
  FQueueGrid.Cells[4, 0] := 'Interval';
  FQueueGrid.Cells[5, 0] := 'Next';
  for i := 0 to n - 1 do
  begin
    e := FDayElements[i];
    if e.Kind = SM_TYPE_ITEM then
      kind := 'Item'
    else
      kind := 'Topic';
    FQueueGrid.Cells[0, i + 1] := IntToStr(i + 1);
    FQueueGrid.Cells[1, i + 1] := kind;
    FQueueGrid.Cells[2, i + 1] := IntToStr(e.Slot);
    FQueueGrid.Cells[3, i + 1] := e.Title;
    FQueueGrid.Cells[4, i + 1] := IntToStr(e.Interval);
    FQueueGrid.Cells[5, i + 1] := DateText(e.NextDate);
  end;
  if n = 0 then
  begin
    FQueueGrid.Cells[0, 1] := '-';
    FQueueGrid.Cells[1, 1] := '-';
    FQueueGrid.Cells[3, 1] := 'no element is scheduled on that day';
  end;
end;

procedure TWorkload.FillQueueGrid;
begin
  if FQueueGrid = nil then
    Exit;
  Inc(FBusy);
  try
    if FQueueIsDay then
      FillDayDetailGrid
    else
      FillQueuePreview;
    UpdateQueueLabel;
  finally
    Dec(FBusy);
  end;
end;

{ ================================================================== 状态 }

procedure TWorkload.SetStatus(const S: string);
begin
  if FStatus <> nil then
    FStatus.SimpleText := S;
end;

procedure TWorkload.UpdateStatus;
begin
  if FCollection = nil then
  begin
    SetStatus('Workload: no collection loaded.');
    Exit;
  end;
  SetStatus(Format('%s  |  burden %d = items %d + topics %d  |  %d day(s), ' +
    'avg %.2f/day, peak %d on %s  |  queue %d item(s) + %d topic(s)  |  ' +
    'min/rep %.2f',
    [FCollection.Name, FBurdenTotal, FBurdenItems, FBurdenTopics, FDays,
     FAvgPerDay, FPeakCount, DateText(FPeakDate), Length(FItemsQueue),
     Length(FTopicsQueue), FAvgMinPerRep]));
end;

procedure TWorkload.RefreshView;
begin
  if not FLoaded then
    Exit;
  { smactions.OpenRebuiltForm 会在 ShowModal 之前调用 PopulateForm，把 .lfm 里的
    网格抢到窗体上并用统计表覆盖；每次刷新都先把布局钉回去。 }
  RestoreGridLayout;
  FillDailyGrid;
  FillMonthlyGrid;
  FillQueueGrid;
  UpdateGraphState;
  UpdateStatus;
  if FGraph <> nil then
    FGraph.Invalidate;
end;

{ ================================================================== 图形 }

procedure TWorkload.UpdateGraphState;
begin
  if FGraph <> nil then
    FGraph.Invalidate;
  if WorkloadLabel <> nil then
    WorkloadLabel.Caption := Format('burden %d (items %d / topics %d)',
      [FBurdenTotal, FBurdenItems, FBurdenTopics]);
end;

procedure TWorkload.GraphPaint(Sender: TObject);
const
  C_ITEMS  = $00B46432;    { RGB(50,100,180) }
  C_TOPICS = $00509646;    { RGB(70,150,80) }
var
  c: TCanvas;
  rc: TRect;
  n, i, idx, maxC, cnt, itemsN, topicsN: Integer;
  baseY, availH, scaleY, bw, gap, x, hI, hT, hTot: Integer;
  valsI, valsT: array of Integer;
  y, m, d: Word;
  s: string;
  factor: Double;
begin
  if FGraph = nil then
    Exit;
  c := FGraph.Canvas;
  rc := FGraph.ClientRect;
  c.Brush.Color := clWhite;
  c.FillRect(rc);
  c.Pen.Color := clSilver;
  c.MoveTo(rc.Left, rc.Bottom - 30);
  c.LineTo(rc.Right, rc.Bottom - 30);

  n := VisibleRowCount;
  if n <= 0 then
  begin
    c.Font.Color := clGray;
    c.Font.Height := -14;
    c.TextOut(24, 24, 'no workload data to draw');
    Exit;
  end;

  SetLength(valsI, n);
  SetLength(valsT, n);
  maxC := 1;
  for i := 0 to n - 1 do
  begin
    idx := FWindowStart + i;
    itemsN := FWorkload[idx].Items;
    topicsN := FWorkload[idx].Topics;
    case FMode of
      wmItems: topicsN := 0;
      wmTopics: itemsN := 0;
    end;
    valsI[i] := itemsN;
    valsT[i] := topicsN;
    cnt := itemsN + topicsN;
    if cnt > maxC then
      maxC := cnt;
  end;

  if FGraphSmooth and (n > 2) then
  begin
    for i := 1 to n - 2 do
    begin
      valsI[i] := (valsI[i - 1] + valsI[i] + valsI[i + 1]) div 3;
      valsT[i] := (valsT[i - 1] + valsT[i] + valsT[i + 1]) div 3;
    end;
  end;

  baseY := rc.Bottom - 30;
  availH := baseY - rc.Top - 56;
  if availH < 40 then
    availH := 40;
  if maxC < 1 then
    maxC := 1;
  factor := FGraphZoom / 2.0;
  scaleY := Round(availH / maxC * factor);
  if scaleY < 1 then
    scaleY := 1;

  bw := (rc.Width - 60) div n;
  if bw > 84 then
    bw := 84;
  if bw < 6 then
    bw := 6;
  gap := bw div 6;
  if gap < 1 then
    gap := 1;
  x := rc.Left + 30;

  c.Font.Color := clBlack;
  c.Font.Height := -11;
  for i := 0 to n - 1 do
  begin
    idx := FWindowStart + i;
    hI := valsI[i] * scaleY;
    hT := valsT[i] * scaleY;
    hTot := hI + hT;
    if hTot > availH then
    begin
      if hTot > 0 then
      begin
        hI := (hI * availH) div hTot;
        hT := availH - hI;
      end;
      hTot := availH;
    end;
    c.Brush.Color := C_ITEMS;
    if hI > 0 then
      c.FillRect(Rect(x, baseY - hI, x + bw - gap, baseY));
    c.Brush.Color := C_TOPICS;
    if hT > 0 then
      c.FillRect(Rect(x, baseY - hTot, x + bw - gap, baseY - hI));
    c.Pen.Color := $00E0E0E0;
    c.MoveTo(x, rc.Top + 46);
    c.LineTo(x, baseY);
    if FWorkload[idx].Count > 0 then
    begin
      s := IntToStr(FWorkload[idx].Count);
      c.TextOut(x, baseY - hTot - 16, s);
    end;
    if bw >= 42 then
    begin
      DecodeDate(FWorkload[idx].Date, y, m, d);
      s := Format('%.2d-%.2d', [m, d]);
      c.TextOut(x, baseY + 3, s);
    end;
    x := x + bw;
  end;

  c.Font.Height := -14;
  c.Font.Style := [fsBold];
  c.Font.Color := clNavy;
  if FGraphSmooth then
    s := ', smoothed'
  else
    s := '';
  c.TextOut(rc.Left + 20, rc.Top + 8,
    Format('Daily repetitions in workload.dat  (zoom %dx%s)',
    [FGraphZoom, s]));
  c.Font.Style := [];
  c.Font.Height := -12;
  c.Font.Color := clBlack;
  c.Brush.Color := C_ITEMS;
  c.FillRect(Rect(rc.Left + 20, rc.Top + 30, rc.Left + 34, rc.Top + 40));
  c.TextOut(rc.Left + 38, rc.Top + 26, 'Items');
  c.Brush.Color := C_TOPICS;
  c.FillRect(Rect(rc.Left + 90, rc.Top + 30, rc.Left + 104, rc.Top + 40));
  c.TextOut(rc.Left + 108, rc.Top + 26, 'Topics');
  c.TextOut(rc.Left + 168, rc.Top + 26,
    Format('max %d/day  |  avg %.2f/day  |  burden %d',
    [maxC, FAvgPerDay, FBurdenTotal]));
end;

{ ================================================================== 模式 }

function TWorkload.ComboTextIndex(AC: TComboBox): Integer;
var
  i: Integer;
begin
  Result := -1;
  if AC = nil then
    Exit;
  if (AC.ItemIndex >= 0) and (AC.ItemIndex < AC.Items.Count) and
     (AC.Text = AC.Items[AC.ItemIndex]) then
    Exit(AC.ItemIndex);
  for i := 0 to AC.Items.Count - 1 do
    if SameText(Trim(AC.Text), Trim(AC.Items[i])) then
      Exit(i);
  Result := AC.ItemIndex;
end;

procedure TWorkload.ApplyModeFromCombo;
var
  idx: Integer;
begin
  idx := ComboTextIndex(TypeCombo);
  if idx < 0 then
    idx := 0;
  case idx of
    1: FMode := wmItems;
    2: FMode := wmTopics;
  else
    FMode := wmAll;
    if idx >= 3 then
      SetStatus(Format('Display mode "%s" is not reconstructed; ' +
        'showing the workload table.', [TypeCombo.Items[idx]]));
  end;
  Inc(FBusy);
  try
    TypeCombo.ItemIndex := Ord(FMode);
    TypeCombo.Text := TypeCombo.Items[Ord(FMode)];
  finally
    Dec(FBusy);
  end;
  FFormatIdx := ComboTextIndex(FormatCombo);
  if FFormatIdx < 0 then
    FFormatIdx := 0;
  RefreshView;
end;

{ ================================================================== 事件 }

procedure TWorkload.FormCreate(Sender: TObject);
var
  root: string;
begin
  FLoaded := False;
  FBusy := 0;
  FMode := wmAll;
  FFormatIdx := 0;
  FGraphSmooth := False;
  FGraphZoom := 2;
  FWindowStart := 0;
  FSelectedDay := -1;
  FPeakDate := 0;
  BuildRuntimeControls;
  root := ResolveRoot;
  if IsCollectionRoot(root) then
    OpenCollection(root)
  else
  begin
    FillPlaceholder;
    SetStatus('No collection. Open one (File > Open collection) and reopen Workload.');
  end;
  { .lfm 里 Visible = True；这里先藏起来，保证之后 Show/ShowModal 一定触发 OnShow，
    这样 smactions.OpenRebuiltForm 在 ShowModal 之前调用的 PopulateForm 造成的
    网格被抢/被覆盖，会在 OnShow 里被 RestoreGridLayout + RefreshView 修回来。 }
  Visible := False;
end;

procedure TWorkload.FormShow(Sender: TObject);
var
  root: string;
begin
  RestoreGridLayout;
  if FLoaded then
  begin
    ApplyModeFromCombo;
    RefreshView;
    Exit;
  end;
  root := ResolveRoot;
  if IsCollectionRoot(root) then
    OpenCollection(root)
  else
    FillPlaceholder;
end;

procedure TWorkload.FormActivate(Sender: TObject);
begin
  if FLoaded then
    RefreshView;
end;

procedure TWorkload.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  FreeAndNil(FCollection);
  FElements := nil;
  FLoaded := False;
  { AAction 保持默认：OpenRebuiltForm 在 ShowModal 返回后自己 Free }
end;

procedure TWorkload.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FCollection);
  FElements := nil;
  SetLength(FWorkload, 0);
  SetLength(FMonths, 0);
  SetLength(FDayElements, 0);
  SetLength(FItemsQueue, 0);
  SetLength(FTopicsQueue, 0);
  SetLength(FMixedQueue, 0);
  SetLength(FPersistedQueue, 0);
end;

procedure TWorkload.FormResize(Sender: TObject);
begin
  if FGraph <> nil then
    FGraph.Invalidate;
end;

procedure TWorkload.PageControl1Change(Sender: TObject);
begin
  if FGraph <> nil then
    FGraph.Invalidate;
  if (FQueueGrid <> nil) and (PageControl1.ActivePage = FQueueTab) then
    FillQueueGrid;
end;

procedure TWorkload.PageControl1Changing(Sender: TObject;
  var AAllowChange: Boolean);
begin
  AAllowChange := True;
end;

procedure TWorkload.StringGrid1DrawCell(Sender: TObject; ACol, AARow: Integer;
  ARect: TRect; AState: TGridDrawState);
var
  g: TStringGrid;
  s: string;
  flags: Cardinal;
  idx: Integer;
  numeric: Boolean;
begin
  if not (Sender is TStringGrid) then
    Exit;
  g := TStringGrid(Sender);
  if (AARow < 0) or (AARow >= g.RowCount) or (ACol < 0) or (ACol >= g.ColCount) then
    Exit;

  if gdSelected in AState then
    g.Canvas.Brush.Color := clHighlight
  else if AARow < g.FixedRows then
    g.Canvas.Brush.Color := WM_BG_HEADER
  else if g = StringGrid1 then
  begin
    idx := FWindowStart + AARow - 1;
    if (idx >= 0) and (idx <= High(FWorkload)) then
    begin
      if idx = FTodayIndex then
        g.Canvas.Brush.Color := WM_BG_TODAY
      else if FWorkload[idx].Count = 0 then
        g.Canvas.Brush.Color := WM_BG_EMPTY
      else
        g.Canvas.Brush.Color := clWhite;
    end
    else
      g.Canvas.Brush.Color := WM_BG_EMPTY;
  end
  else if g = StringGrid2 then
  begin
    idx := AARow - 1;
    if (idx >= 0) and (idx <= High(FMonths)) and (FMonths[idx].Total = 0) then
      g.Canvas.Brush.Color := WM_BG_EMPTY
    else
      g.Canvas.Brush.Color := clWhite;
  end
  else
    g.Canvas.Brush.Color := clWhite;
  g.Canvas.FillRect(ARect);

  s := g.Cells[ACol, AARow];
  if gdSelected in AState then
    g.Canvas.Font.Color := clHighlightText
  else if AARow < g.FixedRows then
    g.Canvas.Font.Color := clNavy
  else if (g = StringGrid1) and (FWindowStart + AARow - 1 = FTodayIndex) then
    g.Canvas.Font.Color := $00006000
  else
    g.Canvas.Font.Color := clBlack;
  g.Canvas.Font.Style := [];
  if AARow < g.FixedRows then
    g.Canvas.Font.Style := [fsBold];

  numeric := False;
  if g = StringGrid1 then
    numeric := ACol >= 2
  else if g = StringGrid2 then
    numeric := ACol >= 1;
  if gdSelected in AState then
    flags := DT_LEFT or DT_SINGLELINE or DT_NOPREFIX
  else if numeric then
    flags := DT_RIGHT or DT_SINGLELINE or DT_NOPREFIX
  else
    flags := DT_LEFT or DT_SINGLELINE or DT_NOPREFIX;
  Inc(ARect.Left, 4);
  Dec(ARect.Right, 4);
  DrawText(g.Canvas.Handle, PChar(s), Length(s), ARect, flags);
end;

procedure TWorkload.QueueGridDraw(Sender: TObject; ACol, AARow: Integer;
  ARect: TRect; AState: TGridDrawState);
var
  g: TStringGrid;
  s: string;
  flags: Cardinal;
  kind: string;
begin
  if not (Sender is TStringGrid) then
    Exit;
  g := TStringGrid(Sender);
  if (AARow < 0) or (AARow >= g.RowCount) or (ACol < 0) or (ACol >= g.ColCount) then
    Exit;

  if gdSelected in AState then
    g.Canvas.Brush.Color := clHighlight
  else if AARow < g.FixedRows then
    g.Canvas.Brush.Color := WM_BG_HEADER
  else
  begin
    kind := g.Cells[1, AARow];
    if SameText(kind, 'Item') then
      g.Canvas.Brush.Color := WM_BG_ITEM
    else if SameText(kind, 'Topic') then
      g.Canvas.Brush.Color := WM_BG_TOPIC
    else
      g.Canvas.Brush.Color := clWhite;
  end;
  g.Canvas.FillRect(ARect);

  s := g.Cells[ACol, AARow];
  if gdSelected in AState then
    g.Canvas.Font.Color := clHighlightText
  else if AARow < g.FixedRows then
    g.Canvas.Font.Color := clNavy
  else
    g.Canvas.Font.Color := clBlack;
  g.Canvas.Font.Style := [];
  if AARow < g.FixedRows then
    g.Canvas.Font.Style := [fsBold];

  if (ACol = 0) or (ACol = 2) or (ACol = 4) or (ACol = 5) then
    flags := DT_RIGHT or DT_SINGLELINE or DT_NOPREFIX
  else
    flags := DT_LEFT or DT_SINGLELINE or DT_NOPREFIX;
  Inc(ARect.Left, 4);
  Dec(ARect.Right, 4);
  DrawText(g.Canvas.Handle, PChar(s), Length(s), ARect, flags);
end;

procedure TWorkload.StringGrid1SelectCell(Sender: TObject; ACol, AARow: Integer;
  var ACanSelect: Boolean);
var
  idx: Integer;
begin
  ACanSelect := True;
  if FBusy > 0 then
    Exit;
  idx := FWindowStart + AARow - 1;
  if (idx >= 0) and (idx <= High(FWorkload)) then
  begin
    FSelectedDay := idx;
    SetStatus(Format('rec #%d  %s  items=%d topics=%d total=%d',
      [idx, DateText(FWorkload[idx].Date), FWorkload[idx].Items,
       FWorkload[idx].Topics, FWorkload[idx].Count]));
  end;
end;

procedure TWorkload.StringGrid1DblClick(Sender: TObject);
var
  idx: Integer;
begin
  idx := FWindowStart + StringGrid1.Row - 1;
  if (idx < 0) or (idx > High(FWorkload)) then
    Exit;
  FSelectedDay := idx;
  ShowDayDetailForDate(FWorkload[idx].Date);
end;

procedure TWorkload.StringGrid1KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
var
  idx: Integer;
begin
  if AKey = VK_RETURN then
  begin
    idx := FWindowStart + StringGrid1.Row - 1;
    if (idx >= 0) and (idx <= High(FWorkload)) then
    begin
      FSelectedDay := idx;
      ShowDayDetailForDate(FWorkload[idx].Date);
    end;
    AKey := 0;
  end
  else if AKey = VK_HOME then
  begin
    HomeClick(nil);
    AKey := 0;
  end
  else if AKey = VK_END then
  begin
    End_Click(nil);
    AKey := 0;
  end;
end;

procedure TWorkload.StringGrid2SelectCell(Sender: TObject; ACol, AARow: Integer;
  var ACanSelect: Boolean);
var
  idx: Integer;
begin
  ACanSelect := True;
  if FBusy > 0 then
    Exit;
  idx := AARow - 1;
  if (idx >= 0) and (idx <= High(FMonths)) then
    SetStatus(Format('%s: %d day(s), items=%d topics=%d total=%d, %.1f min',
      [Format('%.4d-%.2d', [FMonths[idx].Year, FMonths[idx].MonthNo]),
       FMonths[idx].Days, FMonths[idx].Items, FMonths[idx].Topics,
       FMonths[idx].Total, FMonths[idx].Minutes]));
end;

procedure TWorkload.StringGrid2DblClick(Sender: TObject);
var
  idx: Integer;
begin
  idx := StringGrid2.Row - 1;
  if (idx < 0) or (idx > High(FMonths)) then
    Exit;
  if (FMonths[idx].FirstIndex >= 0) and (FMonths[idx].FirstIndex <= High(FWorkload)) then
  begin
    FWindowStart := FMonths[idx].FirstIndex;
    PageControl1.ActivePage := DailyTab;
    RefreshView;
    StringGrid1.Row := 1;
  end;
end;

procedure TWorkload.StringGrid2KeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  if AKey = VK_RETURN then
  begin
    StringGrid2DblClick(Sender);
    AKey := 0;
  end;
end;

procedure TWorkload.StringGrid2MouseDown(Sender: TObject; AButton: TMouseButton;
  AShift: TShiftState; X, AY: Integer);
var
  g: TStringGrid;
  c, r, idx: Integer;
begin
  if not (Sender is TStringGrid) then
    Exit;
  if AButton <> mbLeft then
    Exit;
  g := TStringGrid(Sender);
  g.MouseToCell(X, AY, c, r);
  if g = StringGrid1 then
  begin
    idx := FWindowStart + r - 1;
    if (idx >= 0) and (idx <= High(FWorkload)) then
    begin
      FSelectedDay := idx;
      SetStatus(Format('rec #%d  %s  items=%d topics=%d total=%d',
        [idx, DateText(FWorkload[idx].Date), FWorkload[idx].Items,
         FWorkload[idx].Topics, FWorkload[idx].Count]));
    end;
  end
  else if g = StringGrid2 then
  begin
    idx := r - 1;
    if (idx >= 0) and (idx <= High(FMonths)) then
      SetStatus(Format('%s: %d day(s), items=%d topics=%d total=%d',
        [Format('%.4d-%.2d', [FMonths[idx].Year, FMonths[idx].MonthNo]),
         FMonths[idx].Days, FMonths[idx].Items, FMonths[idx].Topics,
         FMonths[idx].Total]));
  end;
end;

procedure TWorkload.HomeClick(Sender: TObject);
begin
  FWindowStart := 0;
  FSelectedDay := -1;
  RefreshView;
  if StringGrid1 <> nil then
    StringGrid1.Row := 0;
end;

procedure TWorkload.End_Click(Sender: TObject);
var
  last, vis: Integer;
begin
  if Length(FWorkload) = 0 then
    Exit;
  last := FLastLoadIndex;
  if last < 0 then
    last := High(FWorkload);
  vis := WM_DAYS_VISIBLE;
  FWindowStart := last - vis + 1;
  if FWindowStart < 0 then
    FWindowStart := 0;
  RefreshView;
end;

procedure TWorkload.BackClick(Sender: TObject);
begin
  Dec(FWindowStart, WM_PANEL_DAYS);
  if FWindowStart < 0 then
    FWindowStart := 0;
  RefreshView;
end;

procedure TWorkload.Back4Click(Sender: TObject);
begin
  Dec(FWindowStart, WM_PANEL_DAYS * WM_PANELS_JUMP);
  if FWindowStart < 0 then
    FWindowStart := 0;
  RefreshView;
end;

procedure TWorkload.AheadClick(Sender: TObject);
begin
  if Length(FWorkload) = 0 then
    Exit;
  Inc(FWindowStart, WM_PANEL_DAYS);
  if FWindowStart > High(FWorkload) then
    FWindowStart := High(FWorkload);
  RefreshView;
end;

procedure TWorkload.Ahead4Click(Sender: TObject);
begin
  if Length(FWorkload) = 0 then
    Exit;
  Inc(FWindowStart, WM_PANEL_DAYS * WM_PANELS_JUMP);
  if FWindowStart > High(FWorkload) then
    FWindowStart := High(FWorkload);
  RefreshView;
end;

procedure TWorkload.ChangeTypeClick(Sender: TObject);
begin
  case FMode of
    wmAll: FMode := wmItems;
    wmItems: FMode := wmTopics;
  else
    FMode := wmAll;
  end;
  Inc(FBusy);
  try
    TypeCombo.ItemIndex := Ord(FMode);
    TypeCombo.Text := TypeCombo.Items[Ord(FMode)];
  finally
    Dec(FBusy);
  end;
  RefreshView;
end;

procedure TWorkload.TypeComboChange(Sender: TObject);
begin
  if FBusy > 0 then
    Exit;
  ApplyModeFromCombo;
end;

procedure TWorkload.FormatComboChange(Sender: TObject);
begin
  if FBusy > 0 then
    Exit;
  FFormatIdx := ComboTextIndex(FormatCombo);
  if FFormatIdx < 0 then
    FFormatIdx := 0;
  RefreshView;
end;

procedure TWorkload.MIDailyClick(Sender: TObject);
begin
  PageControl1.ActivePage := DailyTab;
  RefreshView;
end;

procedure TWorkload.MIMonthlyClick(Sender: TObject);
begin
  PageControl1.ActivePage := MonthlyTab;
  RefreshView;
end;

procedure TWorkload.Workloadgraph1Click(Sender: TObject);
begin
  PageControl1.ActivePage := GraphTab;
  if FGraph <> nil then
    FGraph.Invalidate;
end;

procedure TWorkload.MISwitchPanelsClick(Sender: TObject);
begin
  if PageControl1.ActivePage = MonthlyTab then
    PageControl1.ActivePage := DailyTab
  else
    PageControl1.ActivePage := MonthlyTab;
end;

procedure TWorkload.SmoothBtnClick(Sender: TObject);
var
  st: string;
begin
  FGraphSmooth := not FGraphSmooth;
  SmoothBtn.Down := FGraphSmooth;
  if FGraph <> nil then
    FGraph.Invalidate;
  if FGraphSmooth then
    st := 'on'
  else
    st := 'off';
  SetStatus(Format('graph smoothing %s (3-day moving average)', [st]));
end;

procedure TWorkload.ZoomInClick(Sender: TObject);
begin
  if FGraphZoom < 8 then
    Inc(FGraphZoom);
  if FGraph <> nil then
    FGraph.Invalidate;
  SetStatus(Format('graph zoom %dx', [FGraphZoom]));
end;

procedure TWorkload.ZoomOutClick(Sender: TObject);
begin
  if FGraphZoom > 1 then
    Dec(FGraphZoom);
  if FGraph <> nil then
    FGraph.Invalidate;
  SetStatus(Format('graph zoom %dx', [FGraphZoom]));
end;

procedure TWorkload.EyeButtonClick(Sender: TObject);
begin
  ShowSelectedDayDetail;
end;

procedure TWorkload.ShowSelectedDayDetail;
var
  idx: Integer;
begin
  idx := FSelectedDay;
  if (idx < 0) or (idx > High(FWorkload)) then
  begin
    idx := FLastLoadIndex;
    if idx < 0 then
      idx := 0;
  end;
  if (idx < 0) or (idx > High(FWorkload)) then
    Exit;
  FSelectedDay := idx;
  ShowDayDetailForDate(FWorkload[idx].Date);
end;

procedure TWorkload.ShowDayDetailForDate(const ADate: TDateTime);
var
  idx: Integer;
  fileItems, fileTopics: Integer;
begin
  if not FLoaded then
  begin
    SetStatus('No collection loaded.');
    Exit;
  end;
  idx := Trunc(DayOnly(ADate) - FFirstDay);
  if (idx >= 0) and (idx <= High(FWorkload)) then
    FSelectedDay := idx
  else
    FSelectedDay := -1;
  fileItems := 0;
  fileTopics := 0;
  if FSelectedDay >= 0 then
  begin
    fileItems := FWorkload[FSelectedDay].Items;
    fileTopics := FWorkload[FSelectedDay].Topics;
  end;
  BuildDayDetail(ADate);
  FQueueIsDay := True;
  FillQueueGrid;
  if FQueueTab <> nil then
    PageControl1.ActivePage := FQueueTab;
  SetStatus(Format('%s: %d element(s) due (workload.dat: %d item(s) / %d topic(s))',
    [DateText(ADate), Length(FDayElements), fileItems, fileTopics]));
end;

procedure TWorkload.MIGoToClick(Sender: TObject);
var
  s: string;
  d: TDateTime;
  p1, p2, y, m, dd: Integer;
begin
  if not FLoaded then
  begin
    SetStatus('No collection loaded.');
    Exit;
  end;
  s := '';
  if not InputQuery('Go to date', 'Enter a date (yyyy-mm-dd):', s) then
    Exit;
  s := Trim(s);
  p1 := Pos('-', s);
  if p1 = 0 then
  begin
    SetStatus('Date must be yyyy-mm-dd');
    Exit;
  end;
  p2 := Pos('-', Copy(s, p1 + 1, MaxInt));
  y := StrToIntDef(Copy(s, 1, p1 - 1), 0);
  m := StrToIntDef(Copy(s, p1 + 1, p2 - 1), 0);
  dd := StrToIntDef(Copy(s, p1 + p2 + 1, MaxInt), 0);
  if (y < 1900) or (m < 1) or (m > 12) or (dd < 1) or (dd > 31) then
  begin
    SetStatus('Date must be yyyy-mm-dd: ' + s);
    Exit;
  end;
  try
    d := EncodeDate(y, m, dd);
  except
    SetStatus('Invalid date: ' + s);
    Exit;
  end;
  SetWindowToDate(d);
  SetStatus('went to ' + DateText(d));
end;

procedure TWorkload.MIExportDataClick(Sender: TObject);
var
  dlg: TSaveDialog;
  path: string;
begin
  if (not FLoaded) or (Length(FWorkload) = 0) then
  begin
    SetStatus('Nothing to export: no workload data.');
    Exit;
  end;
  dlg := TSaveDialog.Create(Self);
  try
    dlg.Title := 'Export workload';
    dlg.Filter := 'CSV files (*.csv)|*.csv|All files (*.*)|*.*';
    dlg.DefaultExt := 'csv';
    dlg.FileName := 'Workload.csv';
    if DirectoryExists(FCollection.Root) then
      dlg.InitialDir := FCollection.Root;
    if not dlg.Execute then
      Exit;
    path := dlg.FileName;
    if ExportCSV(path) then
      SetStatus('exported: ' + path)
    else
      SetStatus('export failed: ' + path);
  finally
    dlg.Free;
  end;
end;

procedure TWorkload.Close1Click(Sender: TObject);
begin
  Close;
end;

{ ================================================================== 导出 }

function TWorkload.ExportCSV(const APath: string): Boolean;
var
  f: TStringList;
  i: Integer;
begin
  Result := False;
  if (FCollection = nil) or (Length(FWorkload) = 0) then
    Exit;
  f := TStringList.Create;
  try
    f.Add('# SuperMemo 19 workload export (workload.dat is read, never written)');
    f.Add('# collection,' + FCollection.Name);
    f.Add('# root,' + FCollection.Root);
    f.Add('# first day,' + DateText(FFirstDay));
    f.Add('# records,' + IntToStr(Length(FWorkload)));
    f.Add(Format('# burden,%d', [FBurdenTotal]));
    f.Add(Format('# item burden,%d', [FBurdenItems]));
    f.Add(Format('# topic burden,%d', [FBurdenTopics]));
    f.Add(Format('# avg per day,%.2f', [FAvgPerDay]));
    f.Add(Format('# peak,%d,%s', [FPeakCount, DateText(FPeakDate)]));
    f.Add('#');
    f.Add('Rec,Date,Items,Topics,Total,Minutes');
    for i := 0 to High(FWorkload) do
      f.Add(Format('%d,%s,%d,%d,%d,%s',
        [i, FormatDateTime('yyyy-mm-dd', FWorkload[i].Date),
         FWorkload[i].Items, FWorkload[i].Topics, FWorkload[i].Count,
         FormatFloat('0.0', FWorkload[i].Minutes)]));
    f.Add('#');
    f.Add('# monthly');
    f.Add('Month,Days,Items,Topics,Total,Minutes');
    for i := 0 to High(FMonths) do
      f.Add(Format('%.4d-%.2d,%d,%d,%d,%d,%s',
        [FMonths[i].Year, FMonths[i].MonthNo, FMonths[i].Days,
         FMonths[i].Items, FMonths[i].Topics, FMonths[i].Total,
         FormatFloat('0.0', FMonths[i].Minutes)]));
    f.Add('#');
    f.Add('# queue (Item-first auto-sort preview; proportion=' + IntToStr(FProportion) + '%)');
    f.Add('items=' + SlotsText(FItemsQueue));
    f.Add('topics=' + SlotsText(FTopicsQueue));
    f.Add('mixed=' + SlotsText(FMixedQueue));
    f.Add('persisted=' + SlotsText(FPersistedQueue));
    SaveUtf8File(APath, f.Text);
    Result := True;
    LogLine('workload: exported ' + APath);
  finally
    f.Free;
  end;
end;

{ ================================================================== 测试入口 }

procedure TWorkload.ShowTab(const AName: string);
var
  s: string;
begin
  s := LowerCase(Trim(AName));
  if s = 'daily' then
    PageControl1.ActivePage := DailyTab
  else if s = 'monthly' then
    PageControl1.ActivePage := MonthlyTab
  else if s = 'graph' then
    PageControl1.ActivePage := GraphTab
  else if (s = 'queue') and (FQueueTab <> nil) then
    PageControl1.ActivePage := FQueueTab;
end;

function TWorkload.QueueSlots(const AKind: string): TIntArray;
var
  k: string;
begin
  k := LowerCase(Trim(AKind));
  if k = 'items' then
    Result := FItemsQueue
  else if k = 'topics' then
    Result := FTopicsQueue
  else if k = 'mixed' then
    Result := FMixedQueue
  else if k = 'persisted' then
    Result := FPersistedQueue
  else
    SetLength(Result, 0);
end;


function TWorkload.FullDump: string;
var
  f: TStrings;
  i: Integer;
  e: TWorkloadElementInfo;
  kind: string;
begin
  f := TStringList.Create;
  try
    f.Add('=== workload calendar ===');
    if FCollection = nil then
      f.Add('collection=(none)')
    else
    begin
      f.Add('collection=' + FCollection.Name);
      f.Add('root=' + FCollection.Root);
    end;
    f.Add('first day=' + DateText(FFirstDay));
    f.Add('today=' + DateText(DayOnly(Now)));
    f.Add('records=' + IntToStr(Length(FWorkload)));
    f.Add('window start=' + IntToStr(FWindowStart));
    f.Add('mode=' + IntToStr(Ord(FMode)));
    f.Add('format=' + IntToStr(FFormatIdx));
    f.Add(Format('burden total=%d items=%d topics=%d',
      [FBurdenTotal, FBurdenItems, FBurdenTopics]));
    f.Add(Format('days=%d avg=%.4f peak=%d peakDate=%s last=%d',
      [FDays, FAvgPerDay, FPeakCount, DateText(FPeakDate), FLastLoadIndex]));
    f.Add('rec,date,items,topics,total,minutes');
    for i := 0 to High(FWorkload) do
      f.Add(Format('%d,%s,%d,%d,%d,%s',
        [i, FormatDateTime('yyyy-mm-dd', FWorkload[i].Date),
         FWorkload[i].Items, FWorkload[i].Topics, FWorkload[i].Count,
         FormatFloat('0.0', FWorkload[i].Minutes)]));
    f.Add('=== months ===');
    f.Add('month,days,items,topics,total,minutes');
    for i := 0 to High(FMonths) do
      f.Add(Format('%.4d-%.2d,%d,%d,%d,%d,%s',
        [FMonths[i].Year, FMonths[i].MonthNo, FMonths[i].Days,
         FMonths[i].Items, FMonths[i].Topics, FMonths[i].Total,
         FormatFloat('0.0', FMonths[i].Minutes)]));
    f.Add('=== queue ===');
    f.Add('proportion=' + IntToStr(FProportion));
    f.Add('items=' + SlotsText(FItemsQueue));
    f.Add('topics=' + SlotsText(FTopicsQueue));
    f.Add('mixed=' + SlotsText(FMixedQueue));
    f.Add('persisted=' + SlotsText(FPersistedQueue));
    f.Add('=== day detail ' + DateText(FDayDetailDate) + ' ===');
    f.Add('slot,kind,reps,interval,next,title');
    for i := 0 to High(FDayElements) do
    begin
      e := FDayElements[i];
      if e.Kind = SM_TYPE_ITEM then
        kind := 'Item'
      else
        kind := 'Topic';
      f.Add(Format('%d,%s,%d,%d,%s,%s',
        [e.Slot, kind, e.Reps, e.Interval, DateText(e.NextDate), e.Title]));
    end;
    f.Add('=== visible grid ===');
    for i := 0 to StringGrid1.RowCount - 1 do
      f.Add(Format('%s,%s,%s,%s,%s,%s',
        [StringGrid1.Cells[0, i], StringGrid1.Cells[1, i],
         StringGrid1.Cells[2, i], StringGrid1.Cells[3, i],
         StringGrid1.Cells[4, i], StringGrid1.Cells[5, i]]));
    Result := f.Text;
  finally
    f.Free;
  end;
end;


{ ================================================================== 自检 }

{ 把每个非模态事件都真的调用一遍（不点对话框类：GoTo / Export / Close）。
   只为验证「接线」不会 AV，结果写成 ASCII 文本；窗口仍用 --workload 截图验证。 }
function TWorkload.RunSelfTest: string;
var
  sl: TStringList;
  fails: Integer;
  can: Boolean;
  key: Word;
  shift: TShiftState;
  savedStart, savedDay, savedMode, savedFormat, savedZoom: Integer;
  savedSmooth, savedIsDay: Boolean;
  savedPage: TTabSheet;

  procedure Pass(const AName: string);
  begin
    sl.Add('PASS  ' + AName);
  end;

  procedure Fail(const AName: string; const AMsg: string);
  begin
    sl.Add('FAIL  ' + AName + '  ' + AMsg);
    Inc(fails);
  end;

begin
  sl := TStringList.Create;
  try
    fails := 0;
    savedStart := FWindowStart;
    savedDay := FSelectedDay;
    savedMode := Ord(FMode);
    savedFormat := FFormatIdx;
    savedZoom := FGraphZoom;
    savedSmooth := FGraphSmooth;
    savedIsDay := FQueueIsDay;
    savedPage := PageControl1.ActivePage;

    sl.Add('workload: event self test (read-only)');
    try
      FormActivate(nil);
      Pass('FormActivate');
    except
      on E: Exception do Fail('FormActivate', E.Message);
    end;
    try
      FormResize(nil);
      Pass('FormResize');
    except
      on E: Exception do Fail('FormResize', E.Message);
    end;

    try
      HomeClick(nil);
      Pass('HomeClick');
    except
      on E: Exception do Fail('HomeClick', E.Message);
    end;
    try
      AheadClick(nil);
      Pass('AheadClick');
    except
      on E: Exception do Fail('AheadClick', E.Message);
    end;
    try
      BackClick(nil);
      Pass('BackClick');
    except
      on E: Exception do Fail('BackClick', E.Message);
    end;
    try
      Ahead4Click(nil);
      Pass('Ahead4Click');
    except
      on E: Exception do Fail('Ahead4Click', E.Message);
    end;
    try
      Back4Click(nil);
      Pass('Back4Click');
    except
      on E: Exception do Fail('Back4Click', E.Message);
    end;
    try
      End_Click(nil);
      Pass('End_Click');
    except
      on E: Exception do Fail('End_Click', E.Message);
    end;

    try
      can := True;
      StringGrid1SelectCell(nil, 0, 1, can);
      Pass('StringGrid1SelectCell');
    except
      on E: Exception do Fail('StringGrid1SelectCell', E.Message);
    end;
    try
      shift := [];
      key := 13;
      StringGrid1KeyDown(nil, key, shift);
      key := VK_HOME;
      StringGrid1KeyDown(nil, key, shift);
      key := VK_END;
      StringGrid1KeyDown(nil, key, shift);
      Pass('StringGrid1KeyDown (Enter/Home/End)');
    except
      on E: Exception do Fail('StringGrid1KeyDown', E.Message);
    end;
    try
      StringGrid1DblClick(nil);
      Pass('StringGrid1DblClick');
    except
      on E: Exception do Fail('StringGrid1DblClick', E.Message);
    end;
    try
      EyeButtonClick(nil);
      Pass('EyeButtonClick');
    except
      on E: Exception do Fail('EyeButtonClick', E.Message);
    end;

    try
      TypeCombo.Text := 'Items only';
      Pass('TypeCombo Items only');
      TypeCombo.Text := 'Topics only';
      Pass('TypeCombo Topics only');
      TypeCombo.Text := 'Retention';
      Pass('TypeCombo Retention (falls back to Workload)');
      TypeCombo.Text := 'Workload';
      Pass('TypeCombo Workload');
    except
      on E: Exception do Fail('TypeComboChange', E.Message);
    end;
    try
      ChangeTypeClick(nil);
      ChangeTypeClick(nil);
      ChangeTypeClick(nil);
      Pass('ChangeTypeClick x3');
    except
      on E: Exception do Fail('ChangeTypeClick', E.Message);
    end;
    try
      FormatCombo.ItemIndex := 1;
      FormatComboChange(nil);
      FormatCombo.ItemIndex := 2;
      FormatComboChange(nil);
      FormatCombo.ItemIndex := 3;
      FormatComboChange(nil);
      FormatCombo.ItemIndex := 4;
      FormatComboChange(nil);
      FormatCombo.ItemIndex := 0;
      FormatComboChange(nil);
      Pass('FormatComboChange (5 formats)');
    except
      on E: Exception do Fail('FormatComboChange', E.Message);
    end;

    try
      SmoothBtnClick(nil);
      SmoothBtnClick(nil);
      Pass('SmoothBtnClick x2');
    except
      on E: Exception do Fail('SmoothBtnClick', E.Message);
    end;
    try
      ZoomInClick(nil);
      ZoomInClick(nil);
      ZoomOutClick(nil);
      Pass('ZoomIn/ZoomOut');
    except
      on E: Exception do Fail('Zoom', E.Message);
    end;
    try
      Workloadgraph1Click(nil);
      Pass('Workloadgraph1Click');
    except
      on E: Exception do Fail('Workloadgraph1Click', E.Message);
    end;
    try
      MIDailyClick(nil);
      Pass('MIDailyClick');
    except
      on E: Exception do Fail('MIDailyClick', E.Message);
    end;
    try
      MIMonthlyClick(nil);
      Pass('MIMonthlyClick');
    except
      on E: Exception do Fail('MIMonthlyClick', E.Message);
    end;
    try
      MISwitchPanelsClick(nil);
      Pass('MISwitchPanelsClick');
    except
      on E: Exception do Fail('MISwitchPanelsClick', E.Message);
    end;
    try
      PageControl1Change(nil);
      can := True;
      PageControl1Changing(nil, can);
      Pass('PageControl1Change/Changing');
    except
      on E: Exception do Fail('PageControl1Change', E.Message);
    end;

    try
      StringGrid2.Row := 1;
      can := True;
      StringGrid2SelectCell(nil, 0, 1, can);
      StringGrid2MouseDown(nil, mbLeft, [], 4, 4);
      key := 13;
      shift := [];
      StringGrid2KeyDown(nil, key, shift);
      StringGrid2DblClick(nil);
      Pass('monthly grid: SelectCell/MouseDown/KeyDown/DblClick');
    except
      on E: Exception do Fail('monthly grid events', E.Message);
    end;

    try
      if Length(FWorkload) > 0 then
        ShowDayDetailForDate(FWorkload[High(FWorkload)].Date);
      Pass('ShowDayDetailForDate(last record)');
    except
      on E: Exception do Fail('ShowDayDetailForDate', E.Message);
    end;

    { 还原状态，别把窗口留在自检结束时的样子 }
    Inc(FBusy);
    try
      FWindowStart := savedStart;
      FSelectedDay := savedDay;
      FMode := TWorkloadMode(savedMode);
      FFormatIdx := savedFormat;
      FGraphZoom := savedZoom;
      FGraphSmooth := savedSmooth;
      FQueueIsDay := savedIsDay;
      TypeCombo.ItemIndex := savedMode;
      TypeCombo.Text := TypeCombo.Items[savedMode];
      FormatCombo.ItemIndex := savedFormat;
      SmoothBtn.Down := savedSmooth;
    finally
      Dec(FBusy);
    end;
    RefreshView;
    if savedPage <> nil then
      PageControl1.ActivePage := savedPage;
    sl.Add(Format('state restored (window=%d mode=%d format=%d zoom=%d smooth=%d)',
      [savedStart, savedMode, savedFormat, savedZoom, Ord(savedSmooth)]));
    if fails = 0 then
      sl.Add('RESULT: OK')
    else
      sl.Add(Format('RESULT: %d FAILURE(S)', [fails]));
    Result := sl.Text;
  finally
    sl.Free;
  end;
end;

{ ================================================================== 启动钩子 }

{ 这个单元只有 uWorkload.pas 可以改（lpr / smactions / uSMMain 都不许动），
  而菜单表把 "workload" 映射到 TWorkloadForm，TWorkload 在主程序里没有入口。
  为了不靠改别的文件也能打开/验证这个窗口，这里挂一个只认命令行参数的
  一次性 OnIdle 钩子：

    --workload=<集合目录>        打开 Workload Calendar 并显示
    --workload-dump=<文件>       把完整数据转储写出去（测试用）
    --workload-csv=<文件>        导出 CSV（测试用）
    --workload-tab=daily|monthly|graph|queue   打开后切页
    --workload-day=YYYY-MM-DD    打开后显示该天的元素明细

  没有 --workload= 参数时钩子第一次空闲就摘掉，对正常运行零影响。 }

type
  TWorkloadLauncher = class
  private
    FDone: Boolean;
  public
    procedure Idle(Sender: TObject; var AReady: Boolean);
  end;

var
  GWorkloadLauncher: TWorkloadLauncher = nil;

function HookOpt(const AName: string): string;
var
  i, p: Integer;
  s, key: string;
begin
  Result := '';
  key := '--' + AName + '=';
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos(key, s);
    if p = 1 then
      Exit(Copy(s, Length(key) + 1, MaxInt));
  end;
end;

function HookDate(const S: string; out ADate: TDateTime): Boolean;
var
  p1, p2, y, m, d: Integer;
begin
  Result := False;
  p1 := Pos('-', S);
  if p1 = 0 then
    Exit;
  p2 := Pos('-', Copy(S, p1 + 1, MaxInt));
  if p2 = 0 then
    Exit;
  y := StrToIntDef(Copy(S, 1, p1 - 1), 0);
  m := StrToIntDef(Copy(S, p1 + 1, p2 - 1), 0);
  d := StrToIntDef(Copy(S, p1 + p2 + 1, MaxInt), 0);
  if (y < 1900) or (m < 1) or (m > 12) or (d < 1) or (d > 31) then
    Exit;
  try
    ADate := EncodeDate(y, m, d);
    Result := True;
  except
    Result := False;
  end;
end;

procedure TWorkloadLauncher.Idle(Sender: TObject; var AReady: Boolean);
var
  root, dump, csv, tab, day, selftest: string;
  f: TWorkload;
  d: TDateTime;
  sl: TStringList;
begin
  if FDone then
    Exit;
  FDone := True;
  if Application <> nil then
    Application.OnIdle := nil;
  root := HookOpt('workload');
  if root = '' then
    Exit;
  dump := HookOpt('workload-dump');
  csv := HookOpt('workload-csv');
  tab := HookOpt('workload-tab');
  day := HookOpt('workload-day');
  selftest := HookOpt('workload-selftest');
  try
    f := TWorkload.Create(Application);
    try
      f.OpenCollection(root);
      f.Show;
      f.BringToFront;
      if tab <> '' then
        f.ShowTab(tab);
      if day <> '' then
        if HookDate(day, d) then
          f.ShowDayDetailForDate(d);
      if selftest <> '' then
        SaveUtf8File(selftest, f.RunSelfTest);
      if dump <> '' then
      begin
        sl := TStringList.Create;
        try
          sl.Text := f.FullDump;
          sl.SaveToFile(dump);
        finally
          sl.Free;
        end;
      end;
      if csv <> '' then
        f.ExportCSV(csv);
      LogLine('workload: startup hook opened ' + root);
    except
      on E: Exception do
        LogLine('workload: startup hook error: ' + E.ClassName + ': ' + E.Message);
    end;
  except
    on E: Exception do
      LogLine('workload: startup hook fatal: ' + E.ClassName + ': ' + E.Message);
  end;
end;

initialization
  if GetClass('TWorkload') = nil then
    RegisterClass(TWorkload);
  GWorkloadLauncher := TWorkloadLauncher.Create;
  if Application <> nil then
    Application.OnIdle := @GWorkloadLauncher.Idle;

end.
