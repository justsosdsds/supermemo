unit smautopostpone;
{$mode objfpc}{$H+}

{ Auto-postpone 的两种实现，可切换：

    apmOriginal —— 原版真算法（AUTOPOSTPONE_BALANCE.md §2，逐指令核对过的公式）
    apmFsrs     —— FSRS 版负载调平（同报告 §5 的设计）

  ── 原版公式（§2.5，逐指令核对） ────────────────────────────────────────
    today   = 集合日序号（collection.ini [Stats] Day，缺省 [Learning] Outstanding day）
    elapsed = max(today − 元素记录 +0x12(上次重复日序号), +0x10(interval))
    d0      = Round(elapsed × (1 + delay%/100)) − elapsed
    delta   = Round(2 × d0 × Sqrt(优先级百分比 / 100))
    delta   = clamp(delta, MinInterval, MaxInterval)      ← 夹的是 delta，不是结果
    if delta > 200: 只提示「Interval increase > 200 days」，不夹
    if 真推迟（非 Simulate）: delta := Round(抖动(delta));  Simulate 不加
    if delta < 1: delta := 1
    new     = elapsed + delta                              ← 写进 +0x10 / +0x34
    ratio   = new / elapsed                                ← 只用于统计，不写回

  注意 §2.8：元素记录 +34..+39 写的是**新 interval**（不是 new/old 倍率）。
  原版写回还会 +1 两个推迟计数（+49/+53）；本单元按任务书「只改 +16 / +34」
  的范围**不写**它们（报告里明说）。

  ── +0x12 是「上次重复的日序号」而不是 TDateTime ─────────────────────────
  AUTOPOSTPONE_BALANCE.md §2.3 由 ABC 集合实证：+18=15 ↔ 2026-11-19、
  +18=13 ↔ 2026-11-17（首日 11-05 → dayIndex = 日期−首日+1）。
  本单元另做了一条独立复核（tools/testautopostpone.pas §1）：
  对每个活元素，+20 换算出的日序号 == +18；且 workload.dat 的每天计数
  恰好等于「按 +18+interval 归类的元素数」。→ +18 的语义钉死。

  ── FSRS 版设计（§5） ────────────────────────────────────────────────────
  决策变量 d_i = 新复习日距今天的天数（整数，≥ d0_i）。
  目标：min Σ_t (L_t − L̄)² + γ Σ_i (δ_i/d0_i)²，δ_i = d_i − d0_i
  硬约束：
    (C1) R_i(d_i) ≥ RMin   ⇒ d_i ≤ dmaxR_i（**二分**求最大整数 d）
    (C2) d_i ≤ ceil(d0_i × (1 + delay%/100))     （沿用 Item/Topic delay%）
    (C3) d_i ≥ d0_i
    (C4) L_t ≤ Capacity                         （可选，0 = 不启用）
    (C5) 高优先级保护：prio% 低于 Item/Topic priority 的卡不参与（沿用原版），
         另加 PriorityLimit（priority.sub 最前 N 个不推）
  R 的算法完全照 units/smfsrs.pas：R(t,S) = (1 + FACTOR·t/S)^DECAY，
  FACTOR = 0.9^(1/DECAY)−1，DECAY = −w[20]（FSRS-6 默认 w[20]=0.1542）。
  因此 R(S) = 0.9；本实现的 interval→S 反函数使 S ≈ interval，d0 ≈ interval。

  写盘：newInterval = 元素距上次重复天数 + d_i（这样「上次重复日 + interval」
  = 今天 + d_i，与 SM 的到期日语义一致，也与原版 new=elapsed+delta 同构）。
  只改 +16（u16）与 +34（6 字节 Real48 = 新 interval），两阶段提交；
  Simulate=True 时一个字节都不写。

  与 smpriority.AutoPostpone 的关系：那个函数保持原样（72+57 项回归依赖它），
  本单元是**新入口**，不调用、也不修改它。
}

interface

uses
  Classes, SysUtils, Math, IniFiles,
  smcollection, smnumcodec, smfsrs, smpostponedata;

const
  SMA_REC_SIZE = 118;

  { 118 字节元素记录里本单元用到的偏移 }
  SMA_EP_TYPE              = 0;    { +0   0=Topic 1=Item }
  SMA_EP_STATUS            = 1;    { +1   1=已排程；2=Done/退役 }
  SMA_EP_TITLEID           = 2;    { +2   int32；-1 = 空槽 }
  SMA_EP_REPS              = 12;   { +12  u16 reps }
  SMA_EP_INTERVAL          = 16;   { +16  u16 interval（天） }
  SMA_EP_LASTREP_DAY       = 18;   { +18  u16 上次重复的集合日序号（§2.3） }
  SMA_EP_LASTREP_DATE      = 20;   { +20  f64 TDateTime（+18 缺失时的后备） }
  SMA_EP_AF                = 28;   { +28  6B Real48 A-Factor }
  SMA_EP_RATIO             = 34;   { +34  6B Real48 原版写新 interval }
  SMA_EP_FI                = 48;   { +48  u8 forgetting index }
  SMA_EP_TOTAL_POSTPONES   = 49;   { +49  i32（本单元不写） }
  SMA_EP_RECENT_POSTPONES  = 53;   { +53  i32 原版 skip 条件读它 }

  SMA_TYPE_TOPIC = 0;
  SMA_TYPE_ITEM  = 1;

  { 原版 delta>200 只提示的阈值（§2.5） }
  SMA_WARN_DELTA = 200;

  { FSRS 目标保留率（d0 的定义点） }
  SMA_DESIRED_RETENTION = 0.9;

type
  TSMAPMode = (apmOriginal, apmFsrs);

  { 抖动来源：apjNone = 确定性（测试/Simulate 用）；
    apjDelphi = 复刻原版 FUN_00948090 + Delphi LCG。 }
  TSMAPJitter = (apjNone, apjDelphi);

  TSMAPSkip = (skNone, skNotOutstanding, skPriorityLimit, skTypeOff,
    skSkipInterval, skSkipFI, skSkipAF, skSkipPostpone, skPriorityPercent,
    skNotScheduled);

  TSMAutoPostponeParams = record
    { ── 任务书要求的最少 8 项 ── }
    DelayPercent: Double;      { >0 时覆盖两种类型的 delay%；0 = 用分类型值 }
    MinInterval: Integer;      { >0 时覆盖两种类型的 min（原版夹 delta） }
    MaxInterval: Integer;      { >0 时再夹两种类型的 max }
    RMin: Double;              { FSRS 硬约束 R_i(d) ≥ RMin }
    Gamma: Double;             { 目标第二项权重（建议 0.25） }
    PriorityLimit: Integer;    { 最前 N 个 priority.sub 位置不推（TopPriority） }
    Dilute: Boolean;           { True = 未到期也纳入；False = 只 outstanding }
    Simulate: Boolean;         { True = 只算不写 }

    { ── 分类型原版参数（UseIni=True 时由 postpone.ini 覆盖） ── }
    UseIni: Boolean;
    ItemDelay, TopicDelay: Double;
    ItemMinInterval, TopicMinInterval: Integer;
    ItemMaxInterval, TopicMaxInterval: Integer;
    SkipItems, SkipTopics: Boolean;
    ItemSkipInterval, TopicSkipInterval: Integer;
    ItemSkipFI: Integer;
    TopicSkipAF: Double;
    ItemSkipPostpone, TopicSkipPostpone: Integer;
    ItemPriority, TopicPriority: Double;   { 优先级百分比阈值（%），低于它不推 }
    PriorityFlag: Boolean;                 { ini 'Priority'：启用 PriorityLimit }

    { ── 其它 ── }
    ReRun: Boolean;            { 原版 §2.6 分支（按优先级线性插值） }
    Jitter: TSMAPJitter;
    JitterSeed: LongWord;
    Capacity: Integer;         { FSRS 每日容量 C_t；0 = 不启用 }
    Horizon: Integer;          { 负载窗口；0 = 自动 }
    TodayDay: Integer;         { 0 = 从 collection.ini 读 }
    EnforceMinDelta: Boolean;  { §5.3 的 δ_min 解释（默认关，见报告说明） }
  end;

  TSMAPCard = record
    Slot: Integer;
    Typ: Byte;
    Reps: Integer;
    Interval: Integer;         { +16 }
    LastRepDay: Integer;       { +18 }
    DaysSinceRep: Integer;     { today − LastRepDay（≥0），写盘用 }
    Elapsed: Integer;          { 原版 elapsed = max(DaysSinceRep, Interval) }
    DueDay: Integer;           { LastRepDay + Interval }
    FI: Integer;
    AF: Double;
    RecentPostpones: Integer;
    QueuePos: Integer;
    PrioPercent: Double;
    S: Double;                 { FSRS stability（interval 反推） }
    D0: Integer;               { FSRS 基线（天，从今天算） }
    DMaxR: Integer;
    DMaxDelay: Integer;
    DMaxType: Integer;
    DMax: Integer;
    DMin: Integer;             { 下界（默认 = D0；EnforceMinDelta 时更高） }
    DChosen: Integer;          { 选择的天数（从今天算） }
    Changed: Boolean;
    RLimited: Boolean;         { RMin 太紧，dmaxR < D0 }
    Skip: TSMAPSkip;
    SkipReason: string;
  end;
  TSMAPCards = array of TSMAPCard;

  TSMAPDecision = record
    Slot: Integer;
    Typ: Byte;
    OldInterval: Integer;
    NewInterval: Integer;
    D0: Integer;               { 基线天数（从今天算） }
    DMax: Integer;
    DMin: Integer;
    DMaxR: Integer;
    DMaxDelay: Integer;
    DMaxType: Integer;
    DChosen: Integer;          { 选择的天数（从今天算） }
    DeltaDays: Integer;        { NewInterval − OldInterval }
    PostponeDays: Integer;     { DChosen − D0 }
    PrioPercent: Double;
    DaysSinceRep: Integer;
    Elapsed: Integer;
    RAt: Double;
    RLoss: Double;
    Changed: Boolean;
    RLimited: Boolean;
    Over200: Boolean;
    Eligible: Boolean;
    Skip: TSMAPSkip;
    Reason: string;
  end;
  TSMAPDecisions = array of TSMAPDecision;

  TSMAutoPostponeStats = record
    Mode: TSMAPMode;
    FirstDay: TDateTime;
    TodayDay: Integer;
    QueueLen: Integer;
    LiveCards: Integer;        { 队列里活着的 item/topic 且已排程 }
    Candidates: Integer;       { = LiveCards（入统计的卡） }
    Eligible: Integer;
    Postponed: Integer;        { 真改了的卡 = 被动过的元素数 }
    Skipped: Integer;
    RInfeasible: Integer;      { RMin 太紧、只能留在 d0 的卡 }
    Over200: Integer;
    SkippedNotOutstanding: Integer;
    SkippedPriorityLimit: Integer;
    SkippedTypeOff: Integer;
    SkippedSkipInterval: Integer;
    SkippedSkipFI: Integer;
    SkippedSkipAF: Integer;
    SkippedSkipPostpone: Integer;
    SkippedPriorityPercent: Integer;
    LoadBefore: TIntArray;     { 长度 H；LoadBefore[i] = 今天+i+1 天的卡数 }
    LoadAfter: TIntArray;
    Horizon: Integer;
    VarBefore, VarAfter: Double;            { 总体方差（/H） }
    VarBeforeSample, VarAfterSample: Double; { 样本方差（/(H−1)） }
    MaxRLoss, MeanRLoss: Double;
    ElementsChanged: Integer;
    Wrote: Boolean;
    ErrorCount: Integer;
  end;

{ ── 参数 ─────────────────────────────────────────────────────────────── }

function DefaultAutoPostponeParams: TSMAutoPostponeParams;
procedure InitAutoPostponeStats(out AStats: TSMAutoPostponeStats);
function ModeName(AMode: TSMAPMode): string;
function SkipName(ASkip: TSMAPSkip): string;
procedure AutoPostponeParamsFromIni(var AParams: TSMAutoPostponeParams;
  const AD: TPostponeDataC);

{ collection.ini 的当前集合日：先 [Stats] Day，再 [Learning] Outstanding day。
  都没有时返回 False（Day=0），调用方自行决定。 }
function ReadCollectionDayIndex(const ARoot: string; out ADay: Integer;
  out ASource: string): Boolean;

{ ── 原版公式的纯函数（不碰文件，供逐条对照） ─────────────────────────── }

{ elapsed = max(today − lastRepDay, interval)；0 → 1 }
function OriginalElapsed(ATodayDay, ALastRepDay, AInterval: Integer): Integer;

{ d0 = Round(elapsed × (1 + delay%/100)) − elapsed }
function OriginalD0(AElapsed: Integer; ADelayPercent: Double): Integer;

{ delta = Round(2 × d0 × Sqrt(prio%/100))，未夹取 }
function OriginalDeltaRaw(AElapsed: Integer; ADelayPercent,
  APriorityPercent: Double; out AD0: Integer): Integer;

{ 原版夹取顺序：先 > max 夹 max，再 < min 夹 min（§2.5） }
function OriginalClampDelta(ADelta, AMinDelta, AMaxDelta: Integer): Integer;

{ §2.6 ReRun：delta = min + Round((max−min) × prio/100) }
function OriginalReRunDelta(APriorityPercent: Double;
  AMinDelta, AMaxDelta: Integer): Integer;

{ §2.7 抖动：(a,b) = (delta×0.5, delta)，r1/r2 ∈ [0,1)。
  返回 Round(delta + a×n/50)，下限 1。 }
function JitterDelta(ADelta: Integer; ARandom1, ARandom2: Double): Integer;

{ Delphi LCG（Random）：Seed := Seed × $08088405 + 1；返回 [0,1)。 }
function DelphiRandomNext(var ASeed: LongWord): Double;

{ ── FSRS 纯函数 ──────────────────────────────────────────────────────── }

{ S = interval 反推（R=0.9 处） }
function FsrsCardStability(AIntervalDays: Integer;
  const AW: array of Double): Double;

{ d0 = Round(FsrsNextInterval(0.9))（对 FSRS-6 默认参数 ≈ interval） }
function FsrsBaselineInterval(AIntervalDays: Integer;
  const AW: array of Double): Integer;

{ R(d, S)，d = 距今天数 }
function FsrsRetrievabilityAt(AStab: Double; ADays: Double;
  const AW: array of Double): Double;

{ 解析反函数：R(d,S) = R 时的 d（Double），用于交叉验证二分 }
function FsrsDaysForRetrievability(AStab, ARetention: Double;
  const AW: array of Double): Double;

{ 二分：最大的整数 d ≥ 1 使 R(d,S) ≥ ARMin；没有返回 0 }
function FsrsMaxDaysForR(AStab, ARMin: Double;
  const AW: array of Double): Integer;

{ 纯调平：输入候选卡（Eligible/D0/DMax/PrioPercent/S 已填），
  输出每卡 DChosen 与负载统计。不接触文件。 }
function FsrsBalance(var ACards: TSMAPCards;
  const AParams: TSMAutoPostponeParams; const AW: array of Double;
  out AStats: TSMAutoPostponeStats): Boolean;

{ 原版单卡决策（不写盘）。AUseJitter=False 时不做 §2.7 抖动。 }
function OriginalDecide(const ACard: TSMAPCard;
  const AParams: TSMAutoPostponeParams; AUseJitter: Boolean;
  ARandom1, ARandom2: Double; out ADec: TSMAPDecision): Boolean;

{ 单卡跳过条件（原版 §2.5 的 qualify 链 + PriorityLimit）。
  返回 '' 表示参与；否则是原因，ASkip 给分类。 }
function CardSkipReason(const ACard: TSMAPCard;
  const AParams: TSMAutoPostponeParams; AMode: TSMAPMode;
  out ASkip: TSMAPSkip): string;

{ ── collection 级入口 ────────────────────────────────────────────────── }

{ 只分析不写盘（无论 Simulate 取值）。 }
function AutoPostponeAnalyze(AColl: TSMCollection; AMode: TSMAPMode;
  const AParams: TSMAutoPostponeParams; out ADecisions: TSMAPDecisions;
  out AStats: TSMAutoPostponeStats; out AMsg: string): Boolean;

{ 两种模式统一入口。apmOriginal 走原版公式（对照用），apmFsrs 走调平。
  Simulate=True 时只算不写；否则只改 +16/+34，两阶段提交。 }
function AutoPostponeRun(AColl: TSMCollection; AMode: TSMAPMode;
  const AParams: TSMAutoPostponeParams; out AStats: TSMAutoPostponeStats;
  out AMsg: string): Boolean;

implementation

{ ══════════════════════════ 小工具 ══════════════════════════ }

function IMin(A, B: Integer): Integer; inline;
begin
  if A < B then Result := A else Result := B;
end;

function IMax(A, B: Integer): Integer; inline;
begin
  if A > B then Result := A else Result := B;
end;

function DMin(A, B: Double): Double; inline;
begin
  if A < B then Result := A else Result := B;
end;

function DMax(A, B: Double): Double; inline;
begin
  if A > B then Result := A else Result := B;
end;

function ClampD(A, ALo, AHi: Double): Double; inline;
begin
  if A < ALo then A := ALo;
  if A > AHi then A := AHi;
  Result := A;
end;

function IIfStr(ACond: Boolean; const AYes, ANo: string): string; inline;
begin
  if ACond then Result := AYes else Result := ANo;
end;

function ReadWholeFile(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  AData := nil;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(AData, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(AData[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Result := LongInt(D[Off]) or (LongInt(D[Off + 1]) shl 8) or
    (LongInt(D[Off + 2]) shl 16) or (LongInt(D[Off + 3]) shl 24);
end;

procedure PutU16(var D: TBytes; Off: Integer; Value: Word); inline;
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

function GetDouble(const D: TBytes; Off: Integer): Double; inline;
var
  tmp: array[0..7] of Byte;
begin
  Move(D[Off], tmp[0], 8);
  Move(tmp[0], Result, 8);
end;

{ +28 / +34 的 6 字节 Real48（指数在前） }
function GetReal6(const D: TBytes; Off: Integer): Double;
var
  b: array[0..5] of Byte;
begin
  b[0] := D[Off];
  b[1] := D[Off + 1];
  b[2] := D[Off + 2];
  b[3] := D[Off + 3];
  b[4] := D[Off + 4];
  b[5] := D[Off + 5];
  Result := DecodeAF(b);
end;

function InfoPath(const ARoot, AFile: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + AFile;
end;

function QueuePositionOf(const AIds: TIntArray; ASlot: Integer): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(AIds) do
    if AIds[i] = ASlot then
      Exit(i + 1);
end;

{ 与 smpriority.SMPQueuePercentOfPosition 同口径：100×index/(n−1) }
function QueuePercentOfPosition(APosition, ATotal: Integer): Double;
begin
  if ATotal <= 1 then
    Exit(0);
  if APosition < 1 then
    APosition := 1;
  if APosition > ATotal then
    APosition := ATotal;
  Result := 100.0 * (APosition - 1) / (ATotal - 1);
end;

function ReadQueueIds(const ARoot: string; out AIds: TIntArray): Boolean;
var
  data: TBytes;
  i, n: Integer;
begin
  Result := False;
  AIds := nil;
  if not ReadWholeFile(InfoPath(ARoot, 'priority.sub'), data) then
    Exit;
  n := Length(data) div 4;
  SetLength(AIds, n);
  for i := 0 to n - 1 do
    AIds[i] := GetI32(data, i * 4);
  Result := n > 0;
end;

{ 活元素槽位（titleTextId <> -1），priority.sub 不可用时的后备顺序 }
function LiveSlotsOf(const AData: TBytes): TIntArray;
var
  n, i: Integer;
begin
  Result := nil;
  SetLength(Result, 0);
  n := Length(AData) div SMA_REC_SIZE;
  for i := 0 to n - 1 do
    if GetI32(AData, i * SMA_REC_SIZE + SMA_EP_TITLEID) <> -1 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i + 1;
    end;
end;

{ Outstanding 集合：优 info\Outstanding.sub，再 Items.sub ++ Topics.sub。
  AExists=False 表示三份都不存在（此时 Dilute=0 退回整条队列，与原版一致）。 }
function ReadOutstandingSet(const ARoot: string; ASlotCount: Integer;
  out AIsOut: TBytes; out AExists: Boolean; out ASource: string): Boolean;
var
  data: TBytes;
  id: Integer;

  procedure AddFile(const AName: string);
  var
    j, m: Integer;
  begin
    if not FileExists(InfoPath(ARoot, AName)) then
      Exit;
    if not ReadWholeFile(InfoPath(ARoot, AName), data) then
      Exit;
    m := Length(data) div 4;
    for j := 0 to m - 1 do
    begin
      id := GetI32(data, j * 4);
      if (id >= 1) and (id <= ASlotCount) then
        AIsOut[id] := 1;
    end;
  end;

begin
  Result := False;
  AIsOut := nil;
  AExists := False;
  ASource := '';
  SetLength(AIsOut, ASlotCount + 2);
  if FileExists(InfoPath(ARoot, 'Outstanding.sub')) then
  begin
    AddFile('Outstanding.sub');
    AExists := True;
    ASource := 'info\Outstanding.sub';
    Exit(True);
  end;
  AExists := FileExists(InfoPath(ARoot, 'OutstandingItems.sub')) or
    FileExists(InfoPath(ARoot, 'OutstandingTopics.sub'));
  if not AExists then
  begin
    ASource := '(info\Outstanding*.sub is missing)';
    Exit(True);
  end;
  AddFile('OutstandingItems.sub');
  AddFile('OutstandingTopics.sub');
  ASource := 'info\OutstandingItems.sub + info\OutstandingTopics.sub';
  Result := True;
end;

{ 两阶段提交：tmp → 备份旧文件 → 换名 → 删备份。失败时原文件不动。 }
function CommitFileTwoPhase(const APath: string; const AData: TBytes;
  out AErr: string): Boolean;
var
  tmp, bak: string;
  fs: TFileStream;
begin
  Result := False;
  AErr := '';
  tmp := APath + '.fsrsaptmp';
  bak := APath + '.fsrsapbak';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(AData) > 0 then
        fs.WriteBuffer(AData[0], Length(AData));
    finally
      fs.Free;
    end;
  except
    on E: Exception do
    begin
      AErr := 'cannot write ' + tmp + ': ' + E.Message;
      if FileExists(tmp) then
        SysUtils.DeleteFile(tmp);
      Exit;
    end;
  end;
  if FileExists(bak) then
    SysUtils.DeleteFile(bak);
  if FileExists(APath) then
    if not RenameFile(APath, bak) then
    begin
      AErr := 'cannot move the old file aside: ' + APath;
      SysUtils.DeleteFile(tmp);
      Exit;
    end;
  if not RenameFile(tmp, APath) then
  begin
    AErr := 'cannot replace ' + APath;
    if FileExists(bak) then
      RenameFile(bak, APath);
    SysUtils.DeleteFile(tmp);
    Exit;
  end;
  if FileExists(bak) then
    SysUtils.DeleteFile(bak);
  Result := True;
end;

{ ══════════════════════════ 参数 / 统计 ══════════════════════════ }

function DefaultAutoPostponeParams: TSMAutoPostponeParams;
begin
  Result := Default(TSMAutoPostponeParams);
  Result.DelayPercent := 0;        { 0 = 用分类型值 }
  Result.MinInterval := 0;
  Result.MaxInterval := 0;
  Result.RMin := 0.85;
  Result.Gamma := 0.25;
  Result.PriorityLimit := 50;
  Result.Dilute := False;
  Result.Simulate := True;         { 默认安全：只算不写 }
  Result.UseIni := True;
  Result.ItemDelay := 20;
  Result.TopicDelay := 50;
  Result.ItemMinInterval := 1;
  Result.TopicMinInterval := 6;
  Result.ItemMaxInterval := 50;
  Result.TopicMaxInterval := 100;
  Result.SkipItems := False;
  Result.SkipTopics := False;
  Result.ItemSkipInterval := 500;
  Result.TopicSkipInterval := 800;
  Result.ItemSkipFI := 6;
  Result.TopicSkipAF := 1.01;
  Result.ItemSkipPostpone := 50;
  Result.TopicSkipPostpone := 100;
  Result.ItemPriority := 6;
  Result.TopicPriority := 3;
  Result.PriorityFlag := False;
  Result.Jitter := apjDelphi;
  Result.JitterSeed := 1;
  Result.Capacity := 0;
  Result.Horizon := 0;
  Result.TodayDay := 0;
  Result.EnforceMinDelta := False;
end;

procedure InitAutoPostponeStats(out AStats: TSMAutoPostponeStats);
begin
  AStats := Default(TSMAutoPostponeStats);
  AStats.Mode := apmOriginal;
  AStats.LoadBefore := nil;
  AStats.LoadAfter := nil;
end;

function ModeName(AMode: TSMAPMode): string;
begin
  if AMode = apmFsrs then
    Result := 'fsrs'
  else
    Result := 'original';
end;

function SkipName(ASkip: TSMAPSkip): string;
begin
  case ASkip of
    skNotOutstanding: Result := 'not outstanding';
    skPriorityLimit: Result := 'priority limit (top N)';
    skTypeOff: Result := 'type skipped (Skip items/topics)';
    skSkipInterval: Result := 'skip interval';
    skSkipFI: Result := 'skip FI';
    skSkipAF: Result := 'skip AF';
    skSkipPostpone: Result := 'skip postpone count';
    skPriorityPercent: Result := 'priority percent';
    skNotScheduled: Result := 'not scheduled';
  else
    Result := 'none';
  end;
end;

procedure AutoPostponeParamsFromIni(var AParams: TSMAutoPostponeParams;
  const AD: TPostponeDataC);
begin
  AParams.ItemDelay := AD.ItemDelay;
  AParams.TopicDelay := AD.TopicDelay;
  AParams.ItemMinInterval := AD.ItemMinInterval;
  AParams.TopicMinInterval := AD.TopicMinInterval;
  AParams.ItemMaxInterval := AD.ItemMaxInterval;
  AParams.TopicMaxInterval := AD.TopicMaxInterval;
  AParams.SkipItems := AD.SkipItems <> 0;
  AParams.SkipTopics := AD.SkipTopics <> 0;
  AParams.ItemSkipInterval := AD.ItemSkipInterval;
  AParams.TopicSkipInterval := AD.TopicSkipInterval;
  AParams.ItemSkipFI := AD.ItemSkipFI;
  AParams.TopicSkipAF := AD.TopicSkipAF;
  AParams.ItemSkipPostpone := AD.ItemSkipPostpone;
  AParams.TopicSkipPostpone := AD.TopicSkipPostpone;
  AParams.ItemPriority := AD.ItemPriorityDelay;
  AParams.TopicPriority := AD.TopicPriorityDelay;
  AParams.PriorityLimit := AD.PriorityLimit;
  AParams.PriorityFlag := AD.TopPriority <> 0;
  AParams.Dilute := AD.DelayAll <> 0;
  { Simulate / RMin / Gamma / Capacity / Horizon / TodayDay 等
    不属于 postpone.ini 的键，保持调用方传入值。 }
end;

function ReadCollectionDayIndex(const ARoot: string; out ADay: Integer;
  out ASource: string): Boolean;
var
  ini: TIniFile;
  p: string;
begin
  Result := False;
  ADay := 0;
  ASource := '';
  p := IncludeTrailingPathDelimiter(ARoot) + 'collection.ini';
  if not FileExists(p) then
  begin
    ASource := '(collection.ini is missing)';
    Exit;
  end;
  ini := TIniFile.Create(p);
  try
    ADay := ini.ReadInteger('Stats', 'Day', 0);
    if ADay > 0 then
      ASource := 'collection.ini [Stats] Day'
    else
    begin
      ADay := ini.ReadInteger('Learning', 'Outstanding day', 0);
      if ADay > 0 then
        ASource := 'collection.ini [Learning] Outstanding day';
    end;
  finally
    ini.Free;
  end;
  Result := ADay > 0;
end;

{ ══════════════════════════ 原版公式 ══════════════════════════ }

function OriginalElapsed(ATodayDay, ALastRepDay, AInterval: Integer): Integer;
begin
  Result := ATodayDay - ALastRepDay;
  if Result < AInterval then
    Result := AInterval;
  if Result = 0 then
    Result := 1;
end;

function OriginalD0(AElapsed: Integer; ADelayPercent: Double): Integer;
begin
  if AElapsed <= 0 then
    AElapsed := 1;
  { Round(elapsed × (1 + pct/100)) − elapsed }
  Result := Integer(Round(AElapsed * (1.0 + ADelayPercent / 100.0))) - AElapsed;
end;

function OriginalDeltaRaw(AElapsed: Integer; ADelayPercent,
  APriorityPercent: Double; out AD0: Integer): Integer;
var
  p: Double;
begin
  p := APriorityPercent;
  if p <> p then
    p := 0;
  if p < 0 then
    p := 0;
  if p > 100 then
    p := 100;
  AD0 := OriginalD0(AElapsed, ADelayPercent);
  { Round(2 × d0 × Sqrt(prio/100)) }
  Result := Integer(Round(2.0 * AD0 * Sqrt(p / 100.0)));
end;

function OriginalClampDelta(ADelta, AMinDelta, AMaxDelta: Integer): Integer;
begin
  { 原版顺序：if delta > max then delta := max; if delta < min then delta := min }
  if ADelta > AMaxDelta then
    ADelta := AMaxDelta;
  if ADelta < AMinDelta then
    ADelta := AMinDelta;
  Result := ADelta;
end;

function OriginalReRunDelta(APriorityPercent: Double;
  AMinDelta, AMaxDelta: Integer): Integer;
var
  p: Double;
begin
  p := ClampD(APriorityPercent, 0, 100);
  Result := AMinDelta + Integer(Round((AMaxDelta - AMinDelta) * p / 100.0));
end;

function DelphiRandomNext(var ASeed: LongWord): Double;
begin
  { Delphi Random：RandSeed := RandSeed*$08088405 + 1; Result := RandSeed/2^32 }
  ASeed := ASeed * LongWord($08088405) + 1;
  Result := ASeed / 4294967296.0;
end;

function JitterDelta(ADelta: Integer; ARandom1, ARandom2: Double): Integer;
const
  C1 = 10.857763300760043;      { 0x8bcc?? 的系数 }
  C2 = 1.9797936371453138;
var
  a, b, x, n, res: Double;
begin
  b := ADelta;
  x := ClampD(ARandom1, 0, 0.999999) / 2.0;
  if x >= 0.5 then
    x := 0.4999999;
  n := -C1 * Ln(1.0 - C2 * x);
  if ARandom2 > 0.5 then
    n := -n;
  a := ADelta * 0.5;
  if a < 4.0 then
    a := 1.0;
  a := DMin(a, b + 4.0);
  a := ClampD(a, 0, 100);
  res := b + a * n / 50.0;
  if res < 1.0 then
    res := 1.0;
  Result := Integer(Round(res));
end;

function OriginalDecide(const ACard: TSMAPCard;
  const AParams: TSMAutoPostponeParams; AUseJitter: Boolean;
  ARandom1, ARandom2: Double; out ADec: TSMAPDecision): Boolean;
var
  pct: Double;
  minD, maxD, raw, d0v: Integer;
begin
  ADec := Default(TSMAPDecision);
  ADec.Slot := ACard.Slot;
  ADec.Typ := ACard.Typ;
  ADec.OldInterval := ACard.Interval;
  ADec.D0 := ACard.Interval;      { 原版的基准量是 elapsed；D0 字段记录 interval 基线 }
  ADec.PrioPercent := ACard.PrioPercent;
  ADec.DaysSinceRep := ACard.DaysSinceRep;
  ADec.Elapsed := ACard.Elapsed;
  if ACard.Typ = SMA_TYPE_ITEM then
  begin
    pct := AParams.ItemDelay;
    if AParams.DelayPercent > 0 then
      pct := AParams.DelayPercent;
    minD := AParams.ItemMinInterval;
    maxD := AParams.ItemMaxInterval;
  end
  else
  begin
    pct := AParams.TopicDelay;
    if AParams.DelayPercent > 0 then
      pct := AParams.DelayPercent;
    minD := AParams.TopicMinInterval;
    maxD := AParams.TopicMaxInterval;
  end;
  if AParams.MinInterval > 0 then
    minD := AParams.MinInterval;
  if AParams.MaxInterval > 0 then
    maxD := AParams.MaxInterval;
  ADec.DMax := maxD;

  if AParams.ReRun then
  begin
    { §2.6：直接返回，不再 clamp/sqrt/抖动 }
    ADec.DeltaDays := OriginalReRunDelta(ACard.PrioPercent, minD, maxD);
    d0v := 0;
    ADec.D0 := 0;
  end
  else
  begin
    raw := OriginalDeltaRaw(ACard.Elapsed, pct, ACard.PrioPercent, d0v);
    ADec.D0 := d0v;
    ADec.DeltaDays := OriginalClampDelta(raw, minD, maxD);
    ADec.Over200 := ADec.DeltaDays > SMA_WARN_DELTA;
  end;
  if AUseJitter then
    ADec.DeltaDays := JitterDelta(ADec.DeltaDays, ARandom1, ARandom2);
  if ADec.DeltaDays < 1 then
    ADec.DeltaDays := 1;
  ADec.NewInterval := ACard.Elapsed + ADec.DeltaDays;
  { 结果写成「距今天数」：new 到期日 = lastRep + new = today + (new − daysSinceRep) }
  ADec.DChosen := ADec.NewInterval - ACard.DaysSinceRep;
  if ADec.DChosen < 1 then
    ADec.DChosen := 1;
  ADec.PostponeDays := ADec.DChosen - ACard.Interval;
  ADec.RAt := FsrsRetrievabilityAt(ACard.S, ADec.DChosen, FSRS6_DEFAULT_W);
  ADec.RLoss := FsrsRetrievabilityAt(ACard.S, ACard.D0, FSRS6_DEFAULT_W) - ADec.RAt;
  if ADec.RLoss < 0 then
    ADec.RLoss := 0;
  ADec.Changed := ADec.NewInterval > ACard.Interval;
  ADec.Eligible := True;
  ADec.Skip := skNone;
  if ADec.Changed then
    ADec.Reason := Format('original: elapsed %d, d0 %d, delta %d -> interval %d',
      [ACard.Elapsed, ADec.D0, ADec.DeltaDays, ADec.NewInterval])
  else
    ADec.Reason := Format('original: no change (elapsed %d, delta %d)',
      [ACard.Elapsed, ADec.DeltaDays]);
  Result := True;
end;

{ ══════════════════════════ FSRS 纯函数 ══════════════════════════ }

function FsrsCardStability(AIntervalDays: Integer;
  const AW: array of Double): Double;
begin
  if AIntervalDays <= 0 then
    Exit(STABILITY_MIN);
  Result := FsrsIntervalToStability(AIntervalDays, AW, SMA_DESIRED_RETENTION);
end;

function FsrsBaselineInterval(AIntervalDays: Integer;
  const AW: array of Double): Integer;
var
  st: TFSRSState;
  iv: Double;
begin
  Result := 1;
  if AIntervalDays <= 0 then
    Exit;
  st := FsrsStateOfStability(FsrsCardStability(AIntervalDays, AW), 5.0);
  iv := FsrsNextInterval(st, AW, SMA_DESIRED_RETENTION);
  Result := Integer(Round(iv));
  if Result < 1 then
    Result := 1;
end;

function FsrsRetrievabilityAt(AStab: Double; ADays: Double;
  const AW: array of Double): Double;
var
  st: TFSRSState;
begin
  if (AStab <= 0) or (AStab <> AStab) then
    Exit(0);
  st := FsrsStateOfStability(AStab, 5.0);
  Result := FsrsRetrievabilityW(st, ADays, AW);
end;

function FsrsDaysForRetrievability(AStab, ARetention: Double;
  const AW: array of Double): Double;
var
  f, d: Double;
begin
  if (AStab <= 0) or (ARetention <= 0) or (ARetention >= 1) then
    Exit(0);
  f := FsrsFactor(AW);
  d := FsrsDecay(AW);
  Result := AStab / f * (Power(ARetention, 1.0 / d) - 1.0);
  if Result < 0 then
    Result := 0;
end;

function FsrsMaxDaysForR(AStab, ARMin: Double;
  const AW: array of Double): Integer;
var
  lo, hi, mid, best: Integer;
begin
  Result := 0;
  if (AStab <= 0) or (AStab <> AStab) then
    Exit;
  if ARMin <= 0 then
    Exit(36500);
  { 二分：最大的整数 d 使 R(d,S) ≥ ARMin }
  lo := 1;
  hi := Integer(MAX_INTERVAL_DAYS);
  best := 0;
  while lo <= hi do
  begin
    mid := lo + (hi - lo) div 2;
    if FsrsRetrievabilityAt(AStab, mid, AW) >= ARMin then
    begin
      best := mid;
      lo := mid + 1;
    end
    else
      hi := mid - 1;
  end;
  Result := best;
end;

function CardSkipReason(const ACard: TSMAPCard;
  const AParams: TSMAutoPostponeParams; AMode: TSMAPMode;
  out ASkip: TSMAPSkip): string;
var
  d0i: Integer;
begin
  Result := '';
  ASkip := skNone;
  { 原版在 FUN_008bcda0 的外层主循环里先处理 TopPriority，再进单元素函数，
    所以 PriorityLimit 先判（同一元素同时命中时归到 priority limit）。 }
  if AParams.PriorityFlag and (AParams.PriorityLimit > 0) and
     (ACard.QueuePos > 0) and (ACard.QueuePos <= AParams.PriorityLimit) then
  begin
    ASkip := skPriorityLimit;
    Exit(Format('priority limit: queue position %d in the top %d',
      [ACard.QueuePos, AParams.PriorityLimit]));
  end;
  if ACard.Typ = SMA_TYPE_ITEM then
  begin
    if AParams.SkipItems then
    begin
      ASkip := skTypeOff;
      Exit('Skip items=1');
    end;
    if AMode = apmOriginal then
    begin
      if ACard.Elapsed >= AParams.ItemSkipInterval then
      begin
        ASkip := skSkipInterval;
        Exit(Format('elapsed %d >= item skip interval %d',
          [ACard.Elapsed, AParams.ItemSkipInterval]));
      end;
    end
    else
    begin
      d0i := ACard.D0;
      if d0i > AParams.ItemSkipInterval then
      begin
        ASkip := skSkipInterval;
        Exit(Format('d0 %d > item skip interval %d',
          [d0i, AParams.ItemSkipInterval]));
      end;
    end;
    if ACard.FI < AParams.ItemSkipFI then
    begin
      ASkip := skSkipFI;
      Exit(Format('FI %d < item skip FI %d', [ACard.FI, AParams.ItemSkipFI]));
    end;
  end
  else
  begin
    if AParams.SkipTopics then
    begin
      ASkip := skTypeOff;
      Exit('Skip topics=1');
    end;
    if AMode = apmOriginal then
    begin
      if ACard.Elapsed >= AParams.TopicSkipInterval then
      begin
        ASkip := skSkipInterval;
        Exit(Format('elapsed %d >= topic skip interval %d',
          [ACard.Elapsed, AParams.TopicSkipInterval]));
      end;
    end
    else
    begin
      d0i := ACard.D0;
      if d0i > AParams.TopicSkipInterval then
      begin
        ASkip := skSkipInterval;
        Exit(Format('d0 %d > topic skip interval %d',
          [d0i, AParams.TopicSkipInterval]));
      end;
    end;
    { §2.5：qualified := ... or (elemAF <= settings.+0x27)，原版没有 AF>0 的护栏 }
    if ACard.AF <= AParams.TopicSkipAF then
    begin
      ASkip := skSkipAF;
      Exit(Format('A-Factor %.4g <= topic skip AF %.4g',
        [ACard.AF, AParams.TopicSkipAF]));
    end;
  end;
  if ACard.Typ = SMA_TYPE_ITEM then
  begin
    if ACard.RecentPostpones >= AParams.ItemSkipPostpone then
    begin
      ASkip := skSkipPostpone;
      Exit(Format('recent postpones %d >= item skip postpone %d',
        [ACard.RecentPostpones, AParams.ItemSkipPostpone]));
    end;
    if ACard.PrioPercent < AParams.ItemPriority then
    begin
      ASkip := skPriorityPercent;
      Exit(Format('priority %.3g%% < item priority %.3g%%',
        [ACard.PrioPercent, AParams.ItemPriority]));
    end;
  end
  else
  begin
    if ACard.RecentPostpones >= AParams.TopicSkipPostpone then
    begin
      ASkip := skSkipPostpone;
      Exit(Format('recent postpones %d >= topic skip postpone %d',
        [ACard.RecentPostpones, AParams.TopicSkipPostpone]));
    end;
    if ACard.PrioPercent < AParams.TopicPriority then
    begin
      ASkip := skPriorityPercent;
      Exit(Format('priority %.3g%% < topic priority %.3g%%',
        [ACard.PrioPercent, AParams.TopicPriority]));
    end;
  end;
end;

function VarianceOf(const AValues: array of Integer; ASample: Boolean): Double;
var
  i, n: Integer;
  mean, ss: Double;
begin
  n := Length(AValues);
  Result := 0;
  if n = 0 then
    Exit;
  mean := 0;
  for i := 0 to n - 1 do
    mean := mean + AValues[i];
  mean := mean / n;
  ss := 0;
  for i := 0 to n - 1 do
    ss := ss + (AValues[i] - mean) * (AValues[i] - mean);
  if ASample then
  begin
    if n > 1 then
      Result := ss / (n - 1)
    else
      Result := 0;
  end
  else
    Result := ss / n;
end;

procedure ComputeLoadStats(var ACards: TSMAPCards;
  const AParams: TSMAutoPostponeParams; const AW: array of Double;
  AHorizonHint: Integer; var AStats: TSMAutoPostponeStats);
var
  i, h, t, d0i, di, eligible, changed, rinf: Integer;
  maxDay: Integer;
  r0, r1, lossSum: Double;
  before, after: array of Integer;
begin
  h := AHorizonHint;
  if AParams.Horizon > h then
    h := AParams.Horizon;
  eligible := 0;
  changed := 0;
  rinf := 0;
  for i := 0 to High(ACards) do
  begin
    if ACards[i].DChosen < 1 then
      ACards[i].DChosen := IMax(1, ACards[i].D0);
    maxDay := IMax(ACards[i].D0, ACards[i].DChosen);
    if maxDay > h then
      h := maxDay;
    if ACards[i].Skip = skNone then
      Inc(eligible);
    if ACards[i].Changed then
      Inc(changed);
    if (ACards[i].Skip = skNone) and ACards[i].RLimited then
      Inc(rinf);
  end;
  if h < 1 then
    h := 1;
  AStats.Horizon := h;
  SetLength(before, h);
  SetLength(after, h);
  for t := 0 to h - 1 do
  begin
    before[t] := 0;
    after[t] := 0;
  end;
  for i := 0 to High(ACards) do
  begin
    d0i := ACards[i].D0;
    if d0i < 1 then
      d0i := 1;
    if d0i > h then
      d0i := h;
    before[d0i - 1] := before[d0i - 1] + 1;
    di := ACards[i].DChosen;
    if di < 1 then
      di := 1;
    if di > h then
      di := h;
    after[di - 1] := after[di - 1] + 1;
  end;
  SetLength(AStats.LoadBefore, h);
  SetLength(AStats.LoadAfter, h);
  for t := 0 to h - 1 do
  begin
    AStats.LoadBefore[t] := before[t];
    AStats.LoadAfter[t] := after[t];
  end;
  AStats.VarBefore := VarianceOf(before, False);
  AStats.VarAfter := VarianceOf(after, False);
  AStats.VarBeforeSample := VarianceOf(before, True);
  AStats.VarAfterSample := VarianceOf(after, True);
  AStats.Candidates := Length(ACards);
  AStats.LiveCards := Length(ACards);
  AStats.Eligible := eligible;
  AStats.Postponed := changed;
  AStats.ElementsChanged := changed;
  AStats.Skipped := Length(ACards) - eligible;
  AStats.RInfeasible := rinf;
  lossSum := 0;
  AStats.MaxRLoss := 0;
  AStats.MeanRLoss := 0;
  for i := 0 to High(ACards) do
  begin
    if ACards[i].Skip <> skNone then
      Continue;
    d0i := ACards[i].D0;
    if d0i < 1 then
      d0i := 1;
    di := ACards[i].DChosen;
    r0 := FsrsRetrievabilityAt(ACards[i].S, d0i, AW);
    r1 := FsrsRetrievabilityAt(ACards[i].S, di, AW);
    if r1 > r0 then
      r1 := r0;
    lossSum := lossSum + (r0 - r1);
    if (r0 - r1) > AStats.MaxRLoss then
      AStats.MaxRLoss := r0 - r1;
  end;
  if eligible > 0 then
    AStats.MeanRLoss := lossSum / eligible;
end;

function FsrsBalance(var ACards: TSMAPCards;
  const AParams: TSMAutoPostponeParams; const AW: array of Double;
  out AStats: TSMAutoPostponeStats): Boolean;
var
  i, j, k, n, h, cur, best, d, moved: Integer;
  bestCost, c: Double;
  order: array of Integer;
  L: array of Integer;
  eligibleCount: Integer;

  { 把第 k 张卡从 ACur 移到 ADay 后的代价；ADay = ACur 表示不动。
    L 里包含该卡当前所在的那一天，所以 ADay<>ACur 时 L[ADay] 还要 +1。 }
  function CostMove(ACardIdx, ADay, ACur: Integer): Double;
  var
    loadAt, excess: Integer;
    v, gg: Double;
  begin
    loadAt := L[ADay];
    if ADay <> ACur then
      loadAt := loadAt + 1;
    v := loadAt * loadAt;
    if (AParams.Capacity > 0) and (loadAt > AParams.Capacity) then
    begin
      excess := loadAt - AParams.Capacity;
      v := v + 1000.0 * excess * excess;
    end;
    gg := AParams.Gamma *
      (1.0 + (100.0 - ClampD(ACards[ACardIdx].PrioPercent, 0, 100)) / 100.0);
    v := v + gg * Sqr((ADay - ACards[ACardIdx].D0) / ACards[ACardIdx].D0);
    Result := v;
  end;

begin
  Result := False;
  if Length(ACards) = 0 then
  begin
    ComputeLoadStats(ACards, AParams, AW, 0, AStats);
    Exit(True);
  end;

  n := Length(ACards);
  h := 0;
  for i := 0 to n - 1 do
  begin
    if ACards[i].D0 < 1 then
      ACards[i].D0 := 1;
    if ACards[i].DMax < ACards[i].D0 then
      ACards[i].DMax := ACards[i].D0;
    if ACards[i].DMin < ACards[i].D0 then
      ACards[i].DMin := ACards[i].D0;
    if ACards[i].DMin > ACards[i].DMax then
      ACards[i].DMin := ACards[i].D0;
    ACards[i].DChosen := ACards[i].D0;
    ACards[i].Changed := False;
    { EnforceMinDelta：强制下界（可选，默认关） }
    if (ACards[i].Skip = skNone) and (ACards[i].DMin > ACards[i].D0) then
    begin
      ACards[i].DChosen := ACards[i].DMin;
      ACards[i].Changed := True;
    end;
    if ACards[i].Skip = skNone then
      h := IMax(h, ACards[i].DMax);
    h := IMax(h, IMax(ACards[i].D0, ACards[i].DChosen));
  end;
  if AParams.Horizon > h then
    h := AParams.Horizon;
  if h < 1 then
    h := 1;
  SetLength(L, h + 2);
  for i := 0 to h + 1 do
    L[i] := 0;
  for i := 0 to n - 1 do
    L[ACards[i].DChosen] := L[ACards[i].DChosen] + 1;

  { 可推空间小的先定，避免把别人挤死（§5.2 第 3 步） }
  SetLength(order, 0);
  for i := 0 to n - 1 do
    if ACards[i].Skip = skNone then
    begin
      SetLength(order, Length(order) + 1);
      order[High(order)] := i;
    end;
  eligibleCount := Length(order);
  for i := 1 to eligibleCount - 1 do
  begin
    k := order[i];
    j := i - 1;
    while (j >= 0) and
      ((ACards[order[j]].DMax - ACards[order[j]].D0 >
        ACards[k].DMax - ACards[k].D0) or
       ((ACards[order[j]].DMax - ACards[order[j]].D0 =
        ACards[k].DMax - ACards[k].D0) and
        ((ACards[order[j]].D0 > ACards[k].D0) or
         ((ACards[order[j]].D0 = ACards[k].D0) and
          (ACards[order[j]].Slot > ACards[k].Slot))))) do
    begin
      order[j + 1] := order[j];
      Dec(j);
    end;
    order[j + 1] := k;
  end;

  { 贪心 }
  for i := 0 to eligibleCount - 1 do
  begin
    k := order[i];
    cur := ACards[k].DChosen;
    best := cur;
    bestCost := CostMove(k, cur, cur);
    for d := ACards[k].DMin to ACards[k].DMax do
    begin
      if d = cur then
        Continue;
      c := CostMove(k, d, cur);
      if c < bestCost - 1e-12 then
      begin
        bestCost := c;
        best := d;
      end;
    end;
    if best <> cur then
    begin
      L[cur] := L[cur] - 1;
      L[best] := L[best] + 1;
      ACards[k].DChosen := best;
      ACards[k].Changed := True;
    end;
  end;

  { 局部下降 refine（最多 4 轮），替代 §5.2 第 4 步的可选最小费用流 }
  for j := 1 to 4 do
  begin
    moved := 0;
    for i := 0 to eligibleCount - 1 do
    begin
      k := order[i];
      cur := ACards[k].DChosen;
      best := cur;
      bestCost := CostMove(k, cur, cur);
      for d := ACards[k].DMin to ACards[k].DMax do
      begin
        if d = cur then
          Continue;
        c := CostMove(k, d, cur);
        if c < bestCost - 1e-12 then
        begin
          bestCost := c;
          best := d;
        end;
      end;
      if best <> cur then
      begin
        L[cur] := L[cur] - 1;
        L[best] := L[best] + 1;
        ACards[k].DChosen := best;
        ACards[k].Changed := True;
        Inc(moved);
      end;
    end;
    if moved = 0 then
      Break;
  end;

  ComputeLoadStats(ACards, AParams, AW, h, AStats);
  Result := True;
end;

{ ══════════════════════════ 读集合 → 候选卡 ══════════════════════════ }

function BuildCards(AColl: TSMCollection; const AParams: TSMAutoPostponeParams;
  AMode: TSMAPMode; out ACards: TSMAPCards; out AStats: TSMAutoPostponeStats;
  out AMsg: string): Boolean;
var
  data: TBytes;
  n, i, slot, typ, status, reps, iv, lastDay, day, minD: Integer;
  delay: Double;
  queue: TIntArray;
  isOut: TBytes;
  hasOut: Boolean;
  outSource, daySource: string;
  P: TSMAutoPostponeParams;
  c: TSMAPCard;
  W: TFSRSWeights;
  lastRepDate, firstDay: TDateTime;
begin
  Result := False;
  InitAutoPostponeStats(AStats);
  AStats.Mode := AMode;
  ACards := nil;
  AMsg := '';
  if AColl = nil then
  begin
    AMsg := 'no collection';
    Exit;
  end;
  P := AParams;
  if P.RMin <= 0 then
    P.RMin := 0.85;
  if P.RMin > 1 then
    P.RMin := 1;
  if P.Gamma < 0 then
    P.Gamma := 0;

  if not ReadWholeFile(InfoPath(AColl.Root, 'ElementInfo.dat'), data) then
  begin
    AMsg := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  n := Length(data) div SMA_REC_SIZE;
  if n = 0 then
  begin
    AMsg := 'info\ElementInfo.dat has no records';
    Exit;
  end;
  firstDay := GetDouble(data, SMA_EP_LASTREP_DATE);
  AStats.FirstDay := firstDay;

  if P.TodayDay > 0 then
  begin
    day := P.TodayDay;
    daySource := 'params.TodayDay';
  end
  else if ReadCollectionDayIndex(AColl.Root, day, daySource) then
  begin
    { 用 collection.ini 里的日号 }
  end
  else
  begin
    day := 1;
    daySource := '(no collection.ini day: falling back to 1)';
  end;
  AStats.TodayDay := day;

  if not ReadQueueIds(AColl.Root, queue) then
    queue := LiveSlotsOf(data);
  if Length(queue) = 0 then
  begin
    AMsg := 'info\priority.sub is missing and there are no live elements';
    Exit;
  end;
  AStats.QueueLen := Length(queue);

  ReadOutstandingSet(AColl.Root, n, isOut, hasOut, outSource);

  W := DefaultWeights;
  SetLength(ACards, 0);
  for i := 0 to High(queue) do
  begin
    slot := queue[i];
    if (slot < 1) or (slot > n) then
      Continue;
    if GetI32(data, (slot - 1) * SMA_REC_SIZE + SMA_EP_TITLEID) = -1 then
      Continue;
    typ := data[(slot - 1) * SMA_REC_SIZE + SMA_EP_TYPE];
    if (typ <> SMA_TYPE_TOPIC) and (typ <> SMA_TYPE_ITEM) then
      Continue;
    status := data[(slot - 1) * SMA_REC_SIZE + SMA_EP_STATUS];
    if status <> 1 then
      Continue;   { 原版写回也只处理 +1 = 1（已排程）；2 = Done/退役 }
    reps := GetU16(data, (slot - 1) * SMA_REC_SIZE + SMA_EP_REPS);
    iv := GetU16(data, (slot - 1) * SMA_REC_SIZE + SMA_EP_INTERVAL);
    if (reps <= 0) or (iv <= 0) then
      Continue;   { 未排程的元素不参与推迟 }

    c := Default(TSMAPCard);
    c.Slot := slot;
    c.Typ := typ;
    c.Reps := reps;
    c.Interval := iv;
    lastDay := GetU16(data, (slot - 1) * SMA_REC_SIZE + SMA_EP_LASTREP_DAY);
    if lastDay <= 0 then
    begin
      { +18 缺失：从 +20 的 TDateTime 反推集合日序号 }
      lastRepDate := GetDouble(data, (slot - 1) * SMA_REC_SIZE + SMA_EP_LASTREP_DATE);
      lastDay := Trunc(lastRepDate - firstDay) + 1;
      if lastDay < 1 then
        lastDay := 1;
    end;
    c.LastRepDay := lastDay;
    c.DaysSinceRep := day - lastDay;
    if c.DaysSinceRep < 0 then
      c.DaysSinceRep := 0;
    c.Elapsed := OriginalElapsed(day, lastDay, iv);
    c.DueDay := lastDay + iv;
    c.FI := data[(slot - 1) * SMA_REC_SIZE + SMA_EP_FI];
    c.AF := GetReal6(data, (slot - 1) * SMA_REC_SIZE + SMA_EP_AF);
    c.RecentPostpones := GetI32(data, (slot - 1) * SMA_REC_SIZE + SMA_EP_RECENT_POSTPONES);
    c.QueuePos := i + 1;
    c.PrioPercent := QueuePercentOfPosition(c.QueuePos, Length(queue));
    c.S := FsrsCardStability(iv, W);
    c.D0 := FsrsBaselineInterval(iv, W);
    if c.D0 < 1 then
      c.D0 := 1;

    { FSRS 上限的三个来源，取最小；下界 = d0（只推不提前） }
    if typ = SMA_TYPE_ITEM then
      delay := P.ItemDelay
    else
      delay := P.TopicDelay;
    if P.DelayPercent > 0 then
      delay := P.DelayPercent;
    c.DMaxR := FsrsMaxDaysForR(c.S, P.RMin, W);
    c.DMaxDelay := Integer(Ceil(c.D0 * (1.0 + delay / 100.0)));
    if typ = SMA_TYPE_ITEM then
      c.DMaxType := P.ItemMaxInterval
    else
      c.DMaxType := P.TopicMaxInterval;
    if P.MaxInterval > 0 then
      c.DMaxType := IMin(c.DMaxType, P.MaxInterval);
    c.DMax := IMin(IMin(c.DMaxR, c.DMaxDelay), c.DMaxType);
    if c.DMax < c.D0 then
    begin
      c.RLimited := c.DMaxR < c.D0;
      c.DMax := c.D0;
    end;
    c.DMin := c.D0;
    if P.EnforceMinDelta then
    begin
      { §5.3 的 δ_min 解释：d ≥ d0 + min interval；放不下则留在 d0 }
      if typ = SMA_TYPE_ITEM then
        minD := P.ItemMinInterval
      else
        minD := P.TopicMinInterval;
      if (minD > 0) and (c.D0 + minD <= c.DMax) then
        c.DMin := c.D0 + minD;
    end;

    { Dilute=0 时只收 outstanding }
    if (not P.Dilute) and hasOut and
       ((slot > High(isOut)) or (isOut[slot] = 0)) then
    begin
      c.Skip := skNotOutstanding;
      c.SkipReason := 'not outstanding (Dilute=0)';
    end
    else
      c.SkipReason := CardSkipReason(c, P, AMode, c.Skip);
    c.DChosen := c.D0;

    SetLength(ACards, Length(ACards) + 1);
    ACards[High(ACards)] := c;
    AStats.LiveCards := Length(ACards);
    if c.Skip <> skNone then
    begin
      case c.Skip of
        skNotOutstanding: Inc(AStats.SkippedNotOutstanding);
        skPriorityLimit: Inc(AStats.SkippedPriorityLimit);
        skTypeOff: Inc(AStats.SkippedTypeOff);
        skSkipInterval: Inc(AStats.SkippedSkipInterval);
        skSkipFI: Inc(AStats.SkippedSkipFI);
        skSkipAF: Inc(AStats.SkippedSkipAF);
        skSkipPostpone: Inc(AStats.SkippedSkipPostpone);
        skPriorityPercent: Inc(AStats.SkippedPriorityPercent);
      end;
    end;
  end;

  AStats.Skipped := AStats.SkippedNotOutstanding + AStats.SkippedPriorityLimit +
    AStats.SkippedTypeOff + AStats.SkippedSkipInterval + AStats.SkippedSkipFI +
    AStats.SkippedSkipAF + AStats.SkippedSkipPostpone +
    AStats.SkippedPriorityPercent;
  AMsg := Format('%s: %d live scheduled card(s), source day %s = %d, ' +
    'first day %s', [ModeName(AMode), Length(ACards), daySource, day,
     FormatDateTime('yyyy-mm-dd', firstDay)]);
  Result := True;
end;

{ ══════════════════════════ 分析 ══════════════════════════ }

function AutoPostponeAnalyze(AColl: TSMCollection; AMode: TSMAPMode;
  const AParams: TSMAutoPostponeParams; out ADecisions: TSMAPDecisions;
  out AStats: TSMAutoPostponeStats; out AMsg: string): Boolean;
var
  cards: TSMAPCards;
  P: TSMAutoPostponeParams;
  W: TFSRSWeights;
  i, seed: LongWord;
  dec: TSMAPDecision;
  r1, r2: Double;
  useJitter: Boolean;
  lines: TStringList;
  ok: Boolean;
  msg1: string;
  D: TPostponeDataC;
  iniSec, iniMsg: string;

  procedure AddLoadLine(const ATitle: string; const ALoad: TIntArray);
  var
    t2: Integer;
    s: string;
  begin
    s := '';
    for t2 := 0 to High(ALoad) do
    begin
      if t2 > 0 then
        s := s + ' ';
      s := s + IntToStr(ALoad[t2]);
    end;
    lines.Add(Format('%s (day 1..%d): %s', [ATitle, Length(ALoad), s]));
  end;

begin
  Result := False;
  ADecisions := nil;
  InitAutoPostponeStats(AStats);
  AMsg := '';
  P := AParams;
  if P.RMin <= 0 then
    P.RMin := 0.85;
  if P.Gamma < 0 then
    P.Gamma := 0;
  if P.UseIni then
  begin
    if LoadPostponeDataC(AColl.Root, D, iniSec, iniMsg) then
      AutoPostponeParamsFromIni(P, D);
  end;
  W := DefaultWeights;

  if not BuildCards(AColl, P, AMode, cards, AStats, msg1) then
  begin
    AMsg := msg1;
    Exit;
  end;
  if Length(cards) = 0 then
  begin
    AMsg := msg1 + LineEnding + 'no candidate cards';
    AStats.Mode := AMode;
    Exit(True);
  end;

  if AMode = apmFsrs then
  begin
    ok := FsrsBalance(cards, P, W, AStats);
    if not ok then
    begin
      AMsg := 'FsrsBalance failed';
      Exit;
    end;
  end
  else
  begin
    useJitter := (not P.Simulate) and (P.Jitter = apjDelphi);
    seed := P.JitterSeed;
    for i := 0 to High(cards) do
    begin
      if cards[i].Skip <> skNone then
      begin
        cards[i].DChosen := cards[i].D0;
        Continue;
      end;
      r1 := DelphiRandomNext(seed);
      r2 := DelphiRandomNext(seed);
      OriginalDecide(cards[i], P, useJitter, r1, r2, dec);
      cards[i].DChosen := dec.DChosen;
      cards[i].Changed := dec.Changed;
    end;
    ComputeLoadStats(cards, P, W, 0, AStats);
  end;
  AStats.Mode := AMode;

  { 决策表 }
  SetLength(ADecisions, Length(cards));
  for i := 0 to High(cards) do
  begin
    ADecisions[i] := Default(TSMAPDecision);
    ADecisions[i].Slot := cards[i].Slot;
    ADecisions[i].Typ := cards[i].Typ;
    ADecisions[i].OldInterval := cards[i].Interval;
    ADecisions[i].D0 := cards[i].D0;
    ADecisions[i].DMax := cards[i].DMax;
    ADecisions[i].DMin := cards[i].DMin;
    ADecisions[i].DMaxR := cards[i].DMaxR;
    ADecisions[i].DMaxDelay := cards[i].DMaxDelay;
    ADecisions[i].DMaxType := cards[i].DMaxType;
    ADecisions[i].DChosen := cards[i].DChosen;
    ADecisions[i].NewInterval := cards[i].DaysSinceRep + cards[i].DChosen;
    ADecisions[i].DeltaDays := ADecisions[i].NewInterval - cards[i].Interval;
    ADecisions[i].PostponeDays := cards[i].DChosen - cards[i].D0;
    ADecisions[i].PrioPercent := cards[i].PrioPercent;
    ADecisions[i].DaysSinceRep := cards[i].DaysSinceRep;
    ADecisions[i].Elapsed := cards[i].Elapsed;
    ADecisions[i].RAt := FsrsRetrievabilityAt(cards[i].S, cards[i].DChosen, W);
    ADecisions[i].RLoss := FsrsRetrievabilityAt(cards[i].S, cards[i].D0, W) -
      ADecisions[i].RAt;
    if ADecisions[i].RLoss < 0 then
      ADecisions[i].RLoss := 0;
    ADecisions[i].Changed := cards[i].Changed;
    ADecisions[i].RLimited := cards[i].RLimited;
    ADecisions[i].Eligible := cards[i].Skip = skNone;
    ADecisions[i].Skip := cards[i].Skip;
    ADecisions[i].Reason := cards[i].SkipReason;
    if ADecisions[i].Eligible then
    begin
      if AMode = apmOriginal then
        ADecisions[i].Reason := Format('elapsed %d, interval %d -> %d (+%d)',
          [cards[i].Elapsed, cards[i].Interval, ADecisions[i].NewInterval,
           ADecisions[i].DeltaDays])
      else if cards[i].Changed then
        ADecisions[i].Reason := Format('d0 %d -> d %d (+%d d), R %.4f',
          [cards[i].D0, cards[i].DChosen, ADecisions[i].PostponeDays,
           ADecisions[i].RAt])
      else
        ADecisions[i].Reason := Format('kept at d0 %d', [cards[i].D0]);
      if cards[i].RLimited then
        ADecisions[i].Reason := ADecisions[i].Reason +
          ' [RMin too high: no room]';
    end;
  end;

  { 汇总消息 }
  lines := TStringList.Create;
  try
    lines.Add(Format('auto-postpone [%s]: %s', [ModeName(AMode), msg1]));
    lines.Add(Format('  today = collection day %d, horizon %d d, queue %d, ' +
      'eligible %d/%d, postponed %d, skipped %d, R-infeasible %d',
      [AStats.TodayDay, AStats.Horizon, AStats.QueueLen, AStats.Eligible,
       AStats.Candidates, AStats.Postponed, AStats.Skipped,
       AStats.RInfeasible]));
    lines.Add(Format('  skip breakdown: outstanding %d, priority limit %d, ' +
      'type %d, interval %d, FI %d, AF %d, postpone count %d, priority %% %d',
      [AStats.SkippedNotOutstanding, AStats.SkippedPriorityLimit,
       AStats.SkippedTypeOff, AStats.SkippedSkipInterval, AStats.SkippedSkipFI,
       AStats.SkippedSkipAF, AStats.SkippedSkipPostpone,
       AStats.SkippedPriorityPercent]));
    AddLoadLine('  load before', AStats.LoadBefore);
    AddLoadLine('  load after ', AStats.LoadAfter);
    lines.Add(Format('  variance (pop): %.4f -> %.4f   (sample): %.4f -> %.4f',
      [AStats.VarBefore, AStats.VarAfter, AStats.VarBeforeSample,
       AStats.VarAfterSample]));
    lines.Add(Format('  R loss: max %.4f, mean %.4f (RMin %.3f)',
      [AStats.MaxRLoss, AStats.MeanRLoss, P.RMin]));
    for i := 0 to High(ADecisions) do
      if ADecisions[i].Eligible then
      begin
        if AMode = apmOriginal then
          lines.Add(Format('  slot %2d %-5s iv %2d elapsed %2d prio %5.1f%% ' +
            'delta %3d -> new interval %4d   R %.4f loss %.4f %s',
            [ADecisions[i].Slot,
             IIfStr(ADecisions[i].Typ = SMA_TYPE_ITEM, 'item', 'topic'),
             ADecisions[i].OldInterval, ADecisions[i].Elapsed,
             ADecisions[i].PrioPercent,
             ADecisions[i].NewInterval - ADecisions[i].Elapsed,
             ADecisions[i].NewInterval, ADecisions[i].RAt,
             ADecisions[i].RLoss,
             IIfStr(ADecisions[i].Changed, 'CHANGED', 'kept')]))
        else
          lines.Add(Format('  slot %2d %-5s iv %2d elapsed %2d prio %5.1f%% ' +
            'd0 %2d dmax %2d (R %2d/delay %2d/type %2d) d %2d  R %.4f loss %.4f %s%s',
            [ADecisions[i].Slot,
             IIfStr(ADecisions[i].Typ = SMA_TYPE_ITEM, 'item', 'topic'),
             ADecisions[i].OldInterval, ADecisions[i].Elapsed,
             ADecisions[i].PrioPercent, ADecisions[i].D0,
             ADecisions[i].DMax, ADecisions[i].DMaxR,
             ADecisions[i].DMaxDelay, ADecisions[i].DMaxType,
             ADecisions[i].DChosen, ADecisions[i].RAt,
             ADecisions[i].RLoss,
             IIfStr(ADecisions[i].Changed, 'CHANGED', 'kept'),
             IIfStr(ADecisions[i].RLimited, ' [RMin too high: no room]', '')]))
      end
      else
        lines.Add(Format('  slot %2d skipped: %s',
          [ADecisions[i].Slot, ADecisions[i].Reason]));
    AMsg := lines.Text;
  finally
    lines.Free;
  end;
  Result := True;
end;

function AutoPostponeRun(AColl: TSMCollection; AMode: TSMAPMode;
  const AParams: TSMAutoPostponeParams; out AStats: TSMAutoPostponeStats;
  out AMsg: string): Boolean;
var
  dec: TSMAPDecisions;
  stats: TSMAutoPostponeStats;
  msg, err: string;
  ok: Boolean;
  data: TBytes;
  i, slot, off, newIv: Integer;
  enc: TBytes;
  path: string;
begin
  Result := False;
  AStats := Default(TSMAutoPostponeStats);
  AMsg := '';
  ok := AutoPostponeAnalyze(AColl, AMode, AParams, dec, stats, msg);
  AStats := stats;
  AStats.Mode := AMode;
  AStats.Wrote := False;
  if not ok then
  begin
    AMsg := msg;
    Exit;
  end;

  if AParams.Simulate then
  begin
    AMsg := msg + LineEnding + 'simulate: no bytes written';
    Exit(True);
  end;
  if stats.Postponed = 0 then
  begin
    AMsg := msg + LineEnding + 'nothing to write (no interval changed)';
    Exit(True);
  end;

  path := InfoPath(AColl.Root, 'ElementInfo.dat');
  if not ReadWholeFile(path, data) then
  begin
    AMsg := msg + LineEnding + 'write failed: cannot read ' + path;
    AStats.ErrorCount := AStats.ErrorCount + 1;
    Exit;
  end;
  for i := 0 to High(dec) do
  begin
    if not dec[i].Changed then
      Continue;
    slot := dec[i].Slot;
    if (slot < 1) or (slot * SMA_REC_SIZE > Length(data)) then
      Continue;
    off := (slot - 1) * SMA_REC_SIZE;
    newIv := dec[i].NewInterval;
    if newIv < 1 then
      newIv := 1;
    if newIv > 65535 then
      newIv := 65535;
    PutU16(data, off + SMA_EP_INTERVAL, Word(newIv));
    { +34..+39：原版写的是新 interval（不是倍率），见 §2.8。
      6 字节 Real48（指数在前），与 smnumcodec.EncodeAF 同编码。 }
    enc := EncodeAF(newIv);
    data[off + SMA_EP_RATIO] := 0;
    data[off + SMA_EP_RATIO + 1] := 0;
    data[off + SMA_EP_RATIO + 2] := 0;
    data[off + SMA_EP_RATIO + 3] := 0;
    data[off + SMA_EP_RATIO + 4] := 0;
    data[off + SMA_EP_RATIO + 5] := 0;
    if Length(enc) = 6 then
      Move(enc[0], data[off + SMA_EP_RATIO], 6);
  end;
  if not CommitFileTwoPhase(path, data, err) then
  begin
    AMsg := msg + LineEnding + 'write failed: ' + err;
    AStats.ErrorCount := AStats.ErrorCount + 1;
    Exit;
  end;
  AStats.Wrote := True;
  AStats.ElementsChanged := stats.Postponed;
  AMsg := msg + LineEnding + Format(
    'wrote info\ElementInfo.dat (+16 and +34 only): %d card(s) changed',
    [stats.Postponed]);
  Result := True;
end;

end.
