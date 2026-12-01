unit smpriority;
{$mode objfpc}{$H+}

{ 优先级队列（info\priority.sub）与 Auto-postpone（自动推迟）的原版规则。

  ══════════════════════════════════════════════════════════════════════════
  一、优先级是什么（实测结论，证据见 PRIORITY_POSTPONE_REPORT.md）
  ══════════════════════════════════════════════════════════════════════════
  info\priority.sub = 4 字节小端 int32 数组，元素 id = 槽位号 = ElementInfo.dat
  记录下标 + 1，成员 = 全部「活」元素（titleTextId <> -1），空槽不在里面：

      index 0 = 队首 = 最高优先级
      Position = index + 1
      Percent  = 100 * index / (总数 - 1)      （总数 <= 1 时为 0）

  118 字节元素记录里**没有**优先级字段：把 24 个集合的 priority.sub 与记录里
  每一个 1/2/4 字节字段逐一做过单调性比对，除了「根元素总在队尾」这种与根元素
  标记字节有关的伪匹配之外，没有任何字段能解释队列顺序（详见报告 §1.3）。
  所以「优先级」不是从属性算出来的百分比，而是**一张有序表本身**：
  百分比只是表里位置到 [0,100] 的线性映射。

  新元素进队（实测）：会插到队列顶部附近 —— 空集合里第 1 个元素占 Position 1；
  EXTEST 副本里连续新建 3 个元素（创建顺序 14,12,15），队列从
  [8,9,10,11,7,6,5,3,4,2,1] 变成 [8,15,12,14,9,10,11,7,6,5,3,4,2,1]：
  三个新元素全部紧跟在原队首 8 之后，且彼此是「后建的在前」。
  新元素被赋予 ordinal = 10001/10002/10003（+103，创建顺序递增），
  10001+ 这个量级是原版给新建元素留的序号带。

  ══════════════════════════════════════════════════════════════════════════
  二、Set / Spread / Blend / Modify 分别动哪张表
  ══════════════════════════════════════════════════════════════════════════
  原版把这两件事分成**两个互不相干的分组**（内容窗口右键 ProcessMenu，
  work\dfm_text\018_0.dfm 第 889..981 行）：

    Priority 组：&Increase / &Decrease / &Spread / &Adjust
                 —— 全部只重排 priority.sub，不碰任何元素记录字节
                    （Adjust 的 hint: 'Adjust priorities to match a specified
                     priority range'）
    Ordinal  组：Set ordinal / Set difficulty ordinal / Spread ordinals /
                 **Blend ordinals** / Set position ordinal / Set pending ordinal /
                 Modify ordinal
                 —— 全部只改 +103 的 6 字节 ordinal，不碰 priority.sub
                    （Blend 的 hint: 'Modify the ordinal order by blending with
                     an order from a subset file'）

  即：**Blend 只存在于 Ordinal 轴，Priority 轴没有 Blend**；
  Priority 的 Increase/Decrease/Spread/Adjust 共用一个对话框
  （原版 TSpreadPrioritiesDlg，标题 'Modify Priorities'），
  对话框自带的 hint 说明了算法：
    * Change (%) ：'Priority of elements will be multiplied by this Change factor
                    (e.g. Change=50% for Priority=2% will result in Priority=1%)'
      → Increase / Decrease 就是把百分比乘上 Change 系数；
    * Min/Max (%) 与 Min/Max Position：区间两种口径；
    * Step ：'The increment between successive priority positions
              (e.g. Step=1 implies consecutive sequence)'
      → 相邻成员在队列里的位置间隔（1 = 挨着）；
    * Limit changes ：把结果夹在 Min..Max 之间；
    * Adjust in proportion ：'When spreading priorities within a range,
      adjust them in proportion to the present value'。
  因为 priority.sub 是稠密表，Spread 的实际动作 = 把成员按目标百分比换算成
  目标下标，再在表里重新落位，非成员保持相对顺序。

  ══════════════════════════════════════════════════════════════════════════
  三、Auto-postpone
  ══════════════════════════════════════════════════════════════════════════
  触发（实测 + 原版菜单 hint / 提示框原文）：
    * 菜单 Learn ▸ Postpone ▸ Auto-postpone 是可勾选项，
      hint: 'Automatically postpone repetitions left from previous days at the
             beginning of a learning day'；
    * 打开时原版提示：'Do you want to postpone repetition leftovers now?
      This will reduce your today's load of material to learn'，
      确定后：'Auto-postpone has been turned on. Material overload will be
      reduced at the beginning of each day.'；
    * 开关与状态都存在 collection.ini 的 [Learning] 段：
        Auto-postpone=0/1      ← 开关
        Last Auto-postpone=<n>  ← 上次自动推迟的「集合日」（不是日期）
        （平行的还有 Auto-sort=1 / Last Auto-sort=9）
    * 观察：执行一次后 Last Auto-postpone 被写成当前集合日（我们的副本 Day=1）。
      → 规则是「每个学习日最多自动跑一次」，判据是
        (当前集合日 > Last Auto-postpone)，而不是「积压超过某个数量」。

  设置文件 postpone.ini（集合根目录，不在 info\ 下）：原版在**每次真正推迟之后**
  才会写它（我们实测点 Postpone 之后才出现，569 字节），结构是

      [#1: Last postpone]          ← 每个「设置集」一节，节名 = #<集号>: <集名>
      Branch=Global scope: EXTEST
      Priority=0                   ← 「跳过最前面 N 个高优先级元素」开关
      Priority limit=50            ← 那个 N
      Item delay=20                ← 延迟系数，存的是**百分比**（20 = +20%）
      Topic delay=50
      Item max interval=50 / Topic max interval=100   ← 结果 interval 上限
      Item min interval=1  / Topic min interval=6     ← 结果 interval 下限
      Skip items=0 / Skip topics=0                    ← 整类跳过
      Item skip interval=500 / Topic skip interval=800 ← interval 大于它就跳过
      Item skip FI=6        ← item 的 FI 小于 6% 就跳过
      Topic skip AF=1010    ← topic 的 A-Factor 小于 1.010 就跳过（存的是 ×1000）
      Item skip postpone=50 / Topic skip postpone=100 ← 推迟次数大于它就跳过
      Item priority=6 / Topic priority=3              ← 累计延迟超过 interval 的
                                                        这个百分比就不再推迟
      Dilute=1              ← 「Include elements that are not outstanding」
      Item modify by FI=1 / Topic modify by AF=1      ← 按 FI / AF 比例缩放延迟
      Sub-branch use=1      ← 子分支设置：0 尊重 / 1 忽略 / 2 最保守 / 3 最自由
      [Branches]
      Def 1=0000001 (EXTEST)       ← 分支登记：<分支号 7 位> (<分支标题>)
      [1 Settings]
      Def 1=Last postpone          ← 集号 1 的名字
      Branch=Global scope: EXTEST

  推迟到底改什么（实测）：**只改元素记录 +34 的 interval**，不动 priority.sub、
  不动 ordinal、不动 outstanding 列表。副本上点 Postpone 后逐字节对比：
  ElementInfo.dat 只有被推迟的那几条记录 +34..+39 变了（加上 workload.dat），
  priority.sub / RepetitionHistory.dat 逐字节不变。

  延迟算法（实测两点 + 对话框默认值推导，见报告 §2.4 的置信度说明）：
      pct   = Item delay% (item) / Topic delay% (topic)
      若 Item modify by FI → pct := pct * FI / 10        （FI 无字段，按原版默认 10）
      若 Topic modify by AF → pct := pct * AF / 1.2      （1.2 = 默认 A-Factor）
      newInterval = Trunc(interval * (1 + pct/100))
      newInterval = Min(newInterval, Item/Topic max interval)
      newInterval = Max(newInterval, Item/Topic min interval)
  这一组参数在两处实测上都能对上：topic interval 1 → 6（撞下限 6）、
  6 → 10（AF 1.6836：6*(1+50%*1.6836/1.2) = 10.21 → 10）。

  未解开的（本单元里显式跳过并写进 Message，不静默糊弄）：
    * 「推迟次数」（skip postpone）与「累计延迟」（priority%）的计数存在
      info\RepetitionHistory.dat 的 TRepHistRecord 里（RTTI 字段名：
      ElNo/Repetitions/Lapses/LastInterval/RepDate/TheHour/Grade/Difficulty/
      PriorityPos/Postpones/RecType/Next/ExpFI，每条 39 字节），字段偏移尚未定死；
    * item 的 forgetting index 不在元素记录里（原版按优先级/设置推）。
  所以 SkipPostpone / ItemPriorityDelay / TopicPriorityDelay 这三条判定
  目前只做「读进来 + 记日志」，不参与筛选。 }

interface

uses
  Classes, SysUtils, Math, IniFiles,
  smcollection, smnumcodec;

const
  SMP_QUEUE_FILE   = 'priority.sub';
  SMP_INFO_DIR     = 'info';
  SMP_COLLECTION_INI = 'collection.ini';
  SMP_POSTPONE_INI   = 'postpone.ini';

  { ElementInfo.dat 里本单元要用的偏移 —— 与 uElParamDlg.pas 的 EP_* 一致 }
  SMP_REC_SIZE    = 118;
  SMP_EP_TYPE     = 0;
  SMP_EP_TITLEID  = 2;
  SMP_EP_REPS     = 12;    { u16 reps }
  SMP_EP_INTERVAL = 16;    { u16 interval（整数天）—— 2026-12-01 字段更正 }
  SMP_EP_RATIO    = 34;    { 6 字节 Real48：上一重复的 new/old 倍率（旧代码误当成 interval） }
  SMP_EP_AF       = 28;    { 6 字节 A-Factor }
  SMP_EP_ORDINAL  = 103;   { 6 字节 ordinal }

  SMP_TYPE_TOPIC   = 0;
  SMP_TYPE_ITEM    = 1;
  SMP_TYPE_CONCEPT = 4;

  { 新建元素从原版那里拿到的 ordinal 起点（实测 10001 / 10002 / 10003） }
  SMP_NEW_ORDINAL_BASE = 10000.0;

  { 原版 postpone 的硬上限（Interval 对话框上限 43800 天） }
  SMP_MAX_INTERVAL = 43800.0;

type
  TSMPriorityInfo = record
    Position: Integer;     { 1-based，1 = 队首 = 最高优先级 }
    Percent: Double;       { 0..100，位置到百分比线性映射 }
    Total: Integer;        { 队列长度 }
  end;

  { postpone.ini 的一整组设置（字段名与键名的对应关系写在单元头） }
  TSMPostponeSettings = record
    Loaded: Boolean;
    Branch: string;
    PriorityFlag: Integer;         { 'Priority'：跳过最前面 N 个高优先级元素 }
    PriorityLimit: Double;         { 'Priority limit'：N }
    ItemDelay, TopicDelay: Double; { 'Item delay' / 'Topic delay'，百分比 }
    ItemMaxInterval, TopicMaxInterval: Double;
    ItemMinInterval, TopicMinInterval: Double;
    SkipItems, SkipTopics: Boolean;
    ItemSkipInterval, TopicSkipInterval: Double;
    ItemSkipFI: Double;            { item：FI 下限（%） }
    TopicSkipAF: Double;           { topic：A-Factor 下限（×1000 存储，读出时 ÷1000） }
    ItemSkipPostpone, TopicSkipPostpone: Integer;
    ItemPriority, TopicPriority: Double;
    Dilute: Boolean;               { 'Dilute' = Include non-outstanding }
    ItemModifyByFI, TopicModifyByAF: Boolean;
    SubBranchUse: Integer;
  end;

  TSMPriorityOps = (spoIncrease, spoDecrease, spoSpread);

{ ── priority.sub 读写（自带成员校验） ─────────────────────────────────── }
function SMPPriorityPath(ACollection: TSMCollection): string;
function SMPReadQueue(ACollection: TSMCollection; out Ids: TIntArray): Boolean;
function SMPWriteQueue(ACollection: TSMCollection; const Ids: TIntArray;
  out Err: string): Boolean;
function SMPQueuePositionOf(const Ids: TIntArray; AElementId: Integer): Integer;
function SMPQueuePercentOfPosition(APosition, ATotal: Integer): Double;
function SMPQueuePositionOfPercent(APercent: Double; ATotal: Integer): Integer;

{ 槽位在优先级队列里的位置 / 百分比 / 总数。不在队列里返回 False。 }
function ReadPriorityInfo(ACollection: TSMCollection; Slot: Integer;
  out Info: TSMPriorityInfo): Boolean;

{ 按原版规则重排优先级：把 Slots 这批元素在 [MinPct, MaxPct] 这个百分比区间里
  均匀重排（按现有队列顺序），其余元素的相对顺序不动，写回 info\priority.sub。
  写盘前做成员校验（结果必须是活元素集合的一个排列），不通过就拒绝写。 }
function SpreadPriorities(ACollection: TSMCollection;
  const Slots: array of Integer; MinPct, MaxPct: Double; out Message: string): Boolean;

{ 原版 Increase / Decrease 的口径：把成员的优先级百分比乘上 AChangePercent，
  可选夹到 [MinPct, MaxPct]，再按新百分比重新落位。 }
function ChangePriorities(ACollection: TSMCollection;
  const Slots: array of Integer; AOps: TSMPriorityOps; AChangePercent: Double;
  MinPct, MaxPct: Double; ALimitToRange: Boolean; out Message: string): Boolean;

{ ── Auto-postpone ─────────────────────────────────────────────────────── }
function DefaultPostponeSettings: TSMPostponeSettings;
function ReadPostponeSettings(ACollection: TSMCollection;
  out Settings: TSMPostponeSettings; out Message: string): Boolean;
function WritePostponeSettings(ACollection: TSMCollection;
  const Settings: TSMPostponeSettings; out Message: string): Boolean;

{ collection.ini [Learning] 里的 Auto-postpone / Last Auto-postpone }
function ReadAutoPostponeState(ACollection: TSMCollection;
  out Enabled: Boolean; out LastDay, CurrentDay: Integer): Boolean;

{ 自动推迟。AForce=True 时忽略「今天已经跑过」的判据（= 菜单里手动 Postpone）。
  Affected = 真正改了 interval 的元素数。 }
function AutoPostpone(ACollection: TSMCollection; out Affected: Integer;
  out Message: string; AForce: Boolean = False): Boolean;

implementation

{ ────────────────────────────── 小工具 ─────────────────────────────────── }

function ReadWholeFile(const APath: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  Data := nil;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Data[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

{ 两阶段落盘：先写同名 .smtmp 再改名，失败时原文件不动。 }
function CommitOneFile(const APath: string; const Data: TBytes; out Err: string): Boolean;
var
  tmp: string;
  fs: TFileStream;
begin
  Result := False;
  Err := '';
  tmp := APath + '.smtmp';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(Data) > 0 then
        fs.WriteBuffer(Data[0], Length(Data));
    finally
      fs.Free;
    end;
    if FileExists(APath) then
      SysUtils.DeleteFile(APath);
    if not RenameFile(tmp, APath) then
    begin
      Err := 'cannot replace ' + APath;
      SysUtils.DeleteFile(tmp);
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      Err := E.Message;
      if FileExists(tmp) then
        SysUtils.DeleteFile(tmp);
    end;
  end;
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Result := 0;
  if (Off < 0) or (Off + 4 > Length(D)) then
    Exit;
  Result := LongInt(D[Off]) or (LongInt(D[Off + 1]) shl 8) or
    (LongInt(D[Off + 2]) shl 16) or (LongInt(D[Off + 3]) shl 24);
end;

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; Value: Word); inline;
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
  D[Off + 2] := Byte((Value shr 16) and $FF);
  D[Off + 3] := Byte((Value shr 24) and $FF);
end;

function BytesOf(const D: TBytes; Off, Len: Integer): TBytes;
begin
  Result := nil;
  SetLength(Result, Len);
  if Len <= 0 then
    Exit;
  if (Off < 0) or (Off + Len > Length(D)) then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  Move(D[Off], Result[0], Len);
end;

procedure PutBytes(var D: TBytes; Off: Integer; const B: TBytes); inline;
begin
  if (B = nil) or (Length(B) = 0) or (Off < 0) or (Off + Length(B) > Length(D)) then
    Exit;
  Move(B[0], D[Off], Length(B));
end;

function DecodeReal6(const Rec: TBytes; Off: Integer): Double;
var
  b: array[0..5] of Byte;
begin
  Result := 0;
  if (Off < 0) or (Off + 6 > Length(Rec)) then
    Exit;
  Move(Rec[Off], b[0], 6);
  Result := DecodeAF(b);
end;

function EncodeReal6(Value: Double): TBytes;
begin
  Result := nil;
  Result := EncodeAF(Value);
end;

function InfoPath(ACollection: TSMCollection; const AFile: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + SMP_INFO_DIR +
    PathDelim + AFile;
end;

function LiveElementIds(const ARoot: string): TIntArray;
var
  data: TBytes;
  i, n: Integer;
  p: string;
begin
  Result := nil;
  p := IncludeTrailingPathDelimiter(ARoot) + SMP_INFO_DIR + PathDelim +
    'ElementInfo.dat';
  if not ReadWholeFile(p, data) then
    Exit;
  n := Length(data) div SMP_REC_SIZE;
  SetLength(Result, 0);
  for i := 0 to n - 1 do
    if GetI32(data, i * SMP_REC_SIZE + SMP_EP_TITLEID) <> -1 then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := i + 1;
    end;
end;

{ 队列必须是「活元素集合」的一个排列：不重、不漏、不越界、不含空槽 }
function QueueIsConsistent(const ARoot: string; const Ids: TIntArray;
  out Why: string): Boolean;
var
  live: TIntArray;
  seen: array of Boolean;
  i, id: Integer;
begin
  Result := False;
  Why := '';
  live := LiveElementIds(ARoot);
  if Length(live) = 0 then
  begin
    Why := 'collection has no live elements';
    Exit;
  end;
  if Length(Ids) <> Length(live) then
  begin
    Why := Format('queue has %d entries, collection has %d live elements',
      [Length(Ids), Length(live)]);
    Exit;
  end;
  SetLength(seen, Length(live) + 2);
  for i := 0 to High(Ids) do
  begin
    id := Ids[i];
    if (id < 1) or (id > High(seen)) then
    begin
      Why := Format('element id %d out of range 1..%d', [id, High(seen)]);
      Exit;
    end;
    if seen[id] then
    begin
      Why := Format('duplicate element id %d', [id]);
      Exit;
    end;
    seen[id] := True;
  end;
  for i := 0 to High(live) do
    if not seen[live[i]] then
    begin
      Why := Format('element %d is missing from the queue', [live[i]]);
      Exit;
    end;
  Result := True;
end;

{ ─────────────────────── priority.sub 读写 ────────────────────────────── }

function SMPPriorityPath(ACollection: TSMCollection): string;
begin
  Result := InfoPath(ACollection, SMP_QUEUE_FILE);
end;

function SMPReadQueue(ACollection: TSMCollection; out Ids: TIntArray): Boolean;
var
  data: TBytes;
  i, n: Integer;
begin
  Result := False;
  Ids := nil;
  if not ReadWholeFile(SMPPriorityPath(ACollection), data) then
    Exit;
  n := Length(data) div 4;
  SetLength(Ids, n);
  for i := 0 to n - 1 do
    Ids[i] := GetI32(data, i * 4);
  Result := n > 0;
end;

function SMPWriteQueue(ACollection: TSMCollection; const Ids: TIntArray;
  out Err: string): Boolean;
var
  data: TBytes;
  i, n: Integer;
  why: string;
begin
  Result := False;
  Err := '';
  n := Length(Ids);
  if n = 0 then
  begin
    Err := 'refusing to write an empty priority queue';
    Exit;
  end;
  if not QueueIsConsistent(ACollection.Root, Ids, why) then
  begin
    Err := 'queue refused: ' + why;
    Exit;
  end;
  SetLength(data, n * 4);
  for i := 0 to n - 1 do
    PutI32(data, i * 4, Ids[i]);
  Result := CommitOneFile(SMPPriorityPath(ACollection), data, Err);
end;

function SMPQueuePositionOf(const Ids: TIntArray; AElementId: Integer): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(Ids) do
    if Ids[i] = AElementId then
      Exit(i + 1);
end;

function SMPQueuePercentOfPosition(APosition, ATotal: Integer): Double;
begin
  if ATotal <= 1 then
    Exit(0);
  if APosition < 1 then
    APosition := 1;
  if APosition > ATotal then
    APosition := ATotal;
  Result := 100.0 * (APosition - 1) / (ATotal - 1);
end;

function SMPQueuePositionOfPercent(APercent: Double; ATotal: Integer): Integer;
begin
  if ATotal <= 1 then
    Exit(1);
  if APercent < 0 then
    APercent := 0;
  if APercent > 100 then
    APercent := 100;
  Result := Round(APercent / 100.0 * (ATotal - 1)) + 1;
  if Result < 1 then
    Result := 1;
  if Result > ATotal then
    Result := ATotal;
end;

function ReadPriorityInfo(ACollection: TSMCollection; Slot: Integer;
  out Info: TSMPriorityInfo): Boolean;
var
  ids: TIntArray;
  pos: Integer;
begin
  Result := False;
  Info.Position := 0;
  Info.Percent := 0;
  Info.Total := 0;
  if not SMPReadQueue(ACollection, ids) then
    Exit;
  pos := SMPQueuePositionOf(ids, Slot);
  if pos = 0 then
    Exit;
  Info.Total := Length(ids);
  Info.Position := pos;
  Info.Percent := SMPQueuePercentOfPosition(pos, Length(ids));
  Result := True;
end;

{ ─────────────────── 重排：Increase / Decrease / Spread ───────────────── }

{ 把 AMembers 依次放到 ATargets（1-based，已升序、互不相同）这些位置上，
  其余元素保持原来的相对顺序。 }
function RebuildQueue(const Ids: TIntArray; const AMembers: TIntArray;
  const ATargets: TIntArray; out NewIds: TIntArray): Boolean;
var
  isMember: array of Boolean;
  i, m, pos, mi: Integer;
begin
  Result := False;
  m := Length(AMembers);
  if (m = 0) or (Length(ATargets) <> m) then
    Exit;
  SetLength(isMember, Length(Ids) + 2);
  for i := 0 to m - 1 do
  begin
    if (AMembers[i] < 1) or (AMembers[i] > High(isMember)) then
      Exit;
    isMember[AMembers[i]] := True;
  end;
  { 成员按它们现在在队列里的先后顺序落位（原版 Spread 保持成员的相对顺序） }
  SetLength(NewIds, Length(Ids));
  pos := 0;
  mi := 0;
  for i := 0 to High(Ids) do
  begin
    if isMember[Ids[i]] then
      Continue;
    Inc(pos);
    while (mi < m) and (ATargets[mi] = pos) do
    begin
      NewIds[pos - 1] := AMembers[mi];
      Inc(mi);
      Inc(pos);
    end;
    if pos > Length(Ids) then
      Exit;
    NewIds[pos - 1] := Ids[i];
  end;
  Inc(pos);
  while (mi < m) and (ATargets[mi] = pos) do
  begin
    NewIds[pos - 1] := AMembers[mi];
    Inc(mi);
    Inc(pos);
  end;
  Result := mi = m;
end;

function MemberSlotsOf(const Ids: TIntArray; const Slots: array of Integer;
  out AMembers: TIntArray; out Missed: Integer): Boolean;
var
  i: Integer;
begin
  Result := False;
  SetLength(AMembers, 0);
  Missed := 0;
  for i := 0 to High(Slots) do
    if SMPQueuePositionOf(Ids, Slots[i]) > 0 then
    begin
      SetLength(AMembers, Length(AMembers) + 1);
      AMembers[High(AMembers)] := Slots[i];
    end
    else
      Inc(Missed);
  Result := Length(AMembers) > 0;
end;

{ 成员在队列里的顺序（不是调用者给的顺序）—— 与原版一致 }
procedure SortMembersByQueuePosition(const Ids, AMembers: TIntArray;
  out Ordered: TIntArray);
var
  i, j, t: Integer;
  posA, posB: Integer;
begin
  Ordered := Copy(AMembers, 0, Length(AMembers));
  for i := 0 to High(Ordered) - 1 do
    for j := i + 1 to High(Ordered) do
    begin
      posA := SMPQueuePositionOf(Ids, Ordered[i]);
      posB := SMPQueuePositionOf(Ids, Ordered[j]);
      if posB < posA then
      begin
        t := Ordered[i];
        Ordered[i] := Ordered[j];
        Ordered[j] := t;
      end;
    end;
end;

function SpreadPriorities(ACollection: TSMCollection;
  const Slots: array of Integer; MinPct, MaxPct: Double; out Message: string): Boolean;
var
  ids, members, ordered, targets, newIds: TIntArray;
  i, n, m, missed: Integer;
  lo, hi, span: Double;
begin
  Result := False;
  Message := '';
  if not SMPReadQueue(ACollection, ids) then
  begin
    Message := 'info\priority.sub is missing or unreadable';
    Exit;
  end;
  n := Length(ids);
  if not MemberSlotsOf(ids, Slots, members, missed) then
  begin
    Message := 'none of the given elements is in the priority queue';
    Exit;
  end;
  if MinPct > MaxPct then
  begin
    lo := MaxPct;
    hi := MinPct;
  end
  else
  begin
    lo := MinPct;
    hi := MaxPct;
  end;
  SortMembersByQueuePosition(ids, members, ordered);
  m := Length(ordered);
  SetLength(targets, m);
  if m = 1 then
    targets[0] := SMPQueuePositionOfPercent((lo + hi) / 2, n)
  else
  begin
    span := (hi - lo) / (m - 1);
    for i := 0 to m - 1 do
      targets[i] := SMPQueuePositionOfPercent(lo + span * i, n);
  end;
  { 去重并保证升序：原版队列是稠密的，两个成员不能占同一个位置 }
  for i := 1 to m - 1 do
    if targets[i] <= targets[i - 1] then
      targets[i] := targets[i - 1] + 1;
  if targets[m - 1] > n then
  begin
    Message := Format('the range is too narrow for %d elements in a %d-entry queue',
      [m, n]);
    Exit;
  end;
  if not RebuildQueue(ids, ordered, targets, newIds) then
  begin
    Message := 'could not rebuild the queue';
    Exit;
  end;
  if not SMPWriteQueue(ACollection, newIds, Message) then
    Exit;
  Message := Format('spread %d element(s) over %.2f%%..%.2f%% (queue %d entries); ' +
    'info\priority.sub rewritten', [m, lo, hi, n]);
  if missed > 0 then
    Message := Message + Format('; %d element(s) were not in the queue', [missed]);
  Result := True;
end;

function ChangePriorities(ACollection: TSMCollection;
  const Slots: array of Integer; AOps: TSMPriorityOps; AChangePercent: Double;
  MinPct, MaxPct: Double; ALimitToRange: Boolean; out Message: string): Boolean;
var
  ids, members, ordered, targets, newIds: TIntArray;
  i, n, m, missed: Integer;
  pct, lo, hi: Double;
begin
  Result := False;
  Message := '';
  if AOps = spoSpread then
    Exit(SpreadPriorities(ACollection, Slots, MinPct, MaxPct, Message));
  if not SMPReadQueue(ACollection, ids) then
  begin
    Message := 'info\priority.sub is missing or unreadable';
    Exit;
  end;
  n := Length(ids);
  if not MemberSlotsOf(ids, Slots, members, missed) then
  begin
    Message := 'none of the given elements is in the priority queue';
    Exit;
  end;
  if MinPct > MaxPct then
  begin
    lo := MaxPct;
    hi := MinPct;
  end
  else
  begin
    lo := MinPct;
    hi := MaxPct;
  end;
  SortMembersByQueuePosition(ids, members, ordered);
  m := Length(ordered);
  SetLength(targets, m);
  for i := 0 to m - 1 do
  begin
    pct := SMPQueuePercentOfPosition(SMPQueuePositionOf(ids, ordered[i]), n);
    if AOps = spoIncrease then
      pct := pct * AChangePercent
    else
      pct := pct / AChangePercent;
    if ALimitToRange then
    begin
      if pct < lo then pct := lo;
      if pct > hi then pct := hi;
    end
    else
    begin
      if pct < 0 then pct := 0;
      if pct > 100 then pct := 100;
    end;
    targets[i] := SMPQueuePositionOfPercent(pct, n);
  end;
  for i := 1 to m - 1 do
    if targets[i] <= targets[i - 1] then
      targets[i] := targets[i - 1] + 1;
  if targets[m - 1] > n then
  begin
    Message := 'the resulting positions do not fit into the queue';
    Exit;
  end;
  if not RebuildQueue(ids, ordered, targets, newIds) then
  begin
    Message := 'could not rebuild the queue';
    Exit;
  end;
  if not SMPWriteQueue(ACollection, newIds, Message) then
    Exit;
  if AOps = spoIncrease then
    Message := Format('priority of %d element(s) multiplied by %.4g (queue %d entries); ' +
      'info\priority.sub rewritten', [m, AChangePercent, n])
  else
    Message := Format('priority of %d element(s) divided by %.4g (queue %d entries); ' +
      'info\priority.sub rewritten', [m, AChangePercent, n]);
  Result := True;
end;

{ ────────────────────────── Auto-postpone ─────────────────────────────── }

function DefaultPostponeSettings: TSMPostponeSettings;
begin
  Result := Default(TSMPostponeSettings);
  Result.Loaded := True;
  Result.Branch := 'Global scope';
  Result.PriorityFlag := 0;
  Result.PriorityLimit := 50;
  { 实测：原版对话框在没有任何 postpone.ini 的集合上给出的就是这组值 }
  Result.ItemDelay := 20;
  Result.TopicDelay := 50;
  Result.ItemMaxInterval := 50;
  Result.TopicMaxInterval := 100;
  Result.ItemMinInterval := 1;
  Result.TopicMinInterval := 6;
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
  Result.Dilute := False;
  Result.ItemModifyByFI := True;
  Result.TopicModifyByAF := True;
  Result.SubBranchUse := 1;
end;

function PostponeIniPath(ACollection: TSMCollection): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + SMP_POSTPONE_INI;
end;

{ 读 postpone.ini 里「第一个设置集」的值（节名形如 [#1: Last postpone]）。
  原版把每类设置存成独立小节，这里按小节前缀找出全部 [# 节，取第一个。 }
function ReadPostponeSettings(ACollection: TSMCollection;
  out Settings: TSMPostponeSettings; out Message: string): Boolean;
var
  ini: TIniFile;
  secs: TStringList;
  sec, branch: string;
  i: Integer;
begin
  Result := False;
  Message := '';
  Settings := DefaultPostponeSettings;
  if not FileExists(PostponeIniPath(ACollection)) then
  begin
    Message := 'postpone.ini is missing: built-in defaults are in use ' +
      '(item delay 20%, topic delay 50%, min interval 1/6, max 50/100, ' +
      'skip interval 500/800, skip FI 6, skip AF 1.01, postpone count 50/100)';
    Exit;
  end;
  ini := TIniFile.Create(PostponeIniPath(ACollection));
  try
    secs := TStringList.Create;
    try
      ini.ReadSections(secs);
      sec := '';
      for i := 0 to secs.Count - 1 do
        if (Length(secs[i]) > 2) and (secs[i][1] = '#') then
        begin
          sec := secs[i];
          Break;
        end;
      if sec = '' then
      begin
        Message := 'postpone.ini has no [#n: <name>] settings section';
        Exit;
      end;
      branch := ini.ReadString(sec, 'Branch', 'Global scope');
      Settings.Branch := branch;
      Settings.PriorityFlag := ini.ReadInteger(sec, 'Priority', 0);
      Settings.PriorityLimit := ini.ReadFloat(sec, 'Priority limit', 50);
      Settings.ItemDelay := ini.ReadFloat(sec, 'Item delay', 20);
      Settings.TopicDelay := ini.ReadFloat(sec, 'Topic delay', 50);
      Settings.ItemMaxInterval := ini.ReadFloat(sec, 'Item max interval', 50);
      Settings.TopicMaxInterval := ini.ReadFloat(sec, 'Topic max interval', 100);
      Settings.ItemMinInterval := ini.ReadFloat(sec, 'Item min interval', 1);
      Settings.TopicMinInterval := ini.ReadFloat(sec, 'Topic min interval', 6);
      Settings.SkipItems := ini.ReadInteger(sec, 'Skip items', 0) <> 0;
      Settings.SkipTopics := ini.ReadInteger(sec, 'Skip topics', 0) <> 0;
      Settings.ItemSkipInterval := ini.ReadFloat(sec, 'Item skip interval', 500);
      Settings.TopicSkipInterval := ini.ReadFloat(sec, 'Topic skip interval', 800);
      Settings.ItemSkipFI := ini.ReadFloat(sec, 'Item skip FI', 6);
      { 文件里是 ×1000 的整数：Topic skip AF=1010 → A-Factor 1.010 }
      Settings.TopicSkipAF := ini.ReadFloat(sec, 'Topic skip AF', 1010) / 1000.0;
      Settings.ItemSkipPostpone := ini.ReadInteger(sec, 'Item skip postpone', 50);
      Settings.TopicSkipPostpone := ini.ReadInteger(sec, 'Topic skip postpone', 100);
      Settings.ItemPriority := ini.ReadFloat(sec, 'Item priority', 6);
      Settings.TopicPriority := ini.ReadFloat(sec, 'Topic priority', 3);
      Settings.Dilute := ini.ReadInteger(sec, 'Dilute', 0) <> 0;
      Settings.ItemModifyByFI := ini.ReadInteger(sec, 'Item modify by FI', 1) <> 0;
      Settings.TopicModifyByAF := ini.ReadInteger(sec, 'Topic modify by AF', 1) <> 0;
      Settings.SubBranchUse := ini.ReadInteger(sec, 'Sub-branch use', 1);
      Settings.Loaded := True;
      Message := 'postpone.ini section [' + sec + '] read';
      Result := True;
    finally
      secs.Free;
    end;
  finally
    ini.Free;
  end;
end;

function WritePostponeSettings(ACollection: TSMCollection;
  const Settings: TSMPostponeSettings; out Message: string): Boolean;
var
  ini: TIniFile;
  sec: string;
begin
  Result := False;
  Message := '';
  sec := '#1: Last postpone';
  ini := TIniFile.Create(PostponeIniPath(ACollection));
  try
    ini.WriteString(sec, 'Branch', Settings.Branch);
    ini.WriteInteger(sec, 'Priority', Settings.PriorityFlag);
    ini.WriteFloat(sec, 'Priority limit', Settings.PriorityLimit);
    ini.WriteFloat(sec, 'Item delay', Settings.ItemDelay);
    ini.WriteFloat(sec, 'Topic delay', Settings.TopicDelay);
    ini.WriteFloat(sec, 'Item max interval', Settings.ItemMaxInterval);
    ini.WriteFloat(sec, 'Topic max interval', Settings.TopicMaxInterval);
    ini.WriteFloat(sec, 'Item min interval', Settings.ItemMinInterval);
    ini.WriteFloat(sec, 'Topic min interval', Settings.TopicMinInterval);
    ini.WriteInteger(sec, 'Skip items', Ord(Settings.SkipItems));
    ini.WriteInteger(sec, 'Skip topics', Ord(Settings.SkipTopics));
    ini.WriteFloat(sec, 'Item skip interval', Settings.ItemSkipInterval);
    ini.WriteFloat(sec, 'Topic skip interval', Settings.TopicSkipInterval);
    ini.WriteFloat(sec, 'Item skip FI', Settings.ItemSkipFI);
    ini.WriteFloat(sec, 'Topic skip AF', Settings.TopicSkipAF * 1000.0);
    ini.WriteInteger(sec, 'Item skip postpone', Settings.ItemSkipPostpone);
    ini.WriteInteger(sec, 'Topic skip postpone', Settings.TopicSkipPostpone);
    ini.WriteFloat(sec, 'Item priority', Settings.ItemPriority);
    ini.WriteFloat(sec, 'Topic priority', Settings.TopicPriority);
    ini.WriteInteger(sec, 'Dilute', Ord(Settings.Dilute));
    ini.WriteInteger(sec, 'Item modify by FI', Ord(Settings.ItemModifyByFI));
    ini.WriteInteger(sec, 'Topic modify by AF', Ord(Settings.TopicModifyByAF));
    ini.WriteInteger(sec, 'Sub-branch use', Settings.SubBranchUse);
    ini.WriteString('Branches', 'Def 1', '0000001 (see collection.ini)');
    ini.WriteString('1 Settings', 'Def 1', 'Last postpone');
    ini.WriteString('1 Settings', 'Branch', Settings.Branch);
    ini.UpdateFile;
    Message := 'postpone.ini written: [' + sec + ']';
    Result := True;
  finally
    ini.Free;
  end;
end;

function ReadAutoPostponeState(ACollection: TSMCollection;
  out Enabled: Boolean; out LastDay, CurrentDay: Integer): Boolean;
var
  ini: TIniFile;
  p: string;
begin
  Result := False;
  Enabled := False;
  LastDay := 0;
  CurrentDay := 0;
  p := IncludeTrailingPathDelimiter(ACollection.Root) + SMP_COLLECTION_INI;
  if not FileExists(p) then
    Exit;
  ini := TIniFile.Create(p);
  try
    Enabled := ini.ReadInteger('Learning', 'Auto-postpone', 0) <> 0;
    LastDay := ini.ReadInteger('Learning', 'Last Auto-postpone', 0);
    { [Stats] Day 是当前的集合日；[Learning] Outstanding day 是待复习队列对应的日 }
    CurrentDay := ini.ReadInteger('Stats', 'Day', 0);
    if CurrentDay <= 0 then
      CurrentDay := ini.ReadInteger('Learning', 'Outstanding day', 0);
    Result := True;
  finally
    ini.Free;
  end;
end;

function MarkAutoPostponeDone(ACollection: TSMCollection; ADay: Integer): Boolean;
var
  ini: TIniFile;
  p: string;
begin
  Result := False;
  p := IncludeTrailingPathDelimiter(ACollection.Root) + SMP_COLLECTION_INI;
  if not FileExists(p) then
    Exit;
  ini := TIniFile.Create(p);
  try
    ini.WriteInteger('Learning', 'Last Auto-postpone', ADay);
    ini.UpdateFile;
    Result := True;
  finally
    ini.Free;
  end;
end;

{ 一条候选元素在推迟时的判定 + 新 interval（不写盘）。ARun 返回 false 表示跳过。 }
function PostponeOneElement(const Rec: TBytes; const Settings: TSMPostponeSettings;
  out NewInterval: Double; out Why: string): Boolean;
var
  typ: Byte;
  iv, af, pct: Double;
begin
  Result := False;
  Why := '';
  NewInterval := 0;
  if Length(Rec) < SMP_REC_SIZE then
  begin
    Why := 'short record';
    Exit;
  end;
  typ := Rec[SMP_EP_TYPE];
  if (typ <> SMP_TYPE_ITEM) and (typ <> SMP_TYPE_TOPIC) then
  begin
    Why := 'not an item/topic';
    Exit;
  end;
  iv := GetU16(Rec, SMP_EP_INTERVAL);   { +16 u16 整数天，字段更正后 }
  af := DecodeReal6(Rec, SMP_EP_AF);
  if typ = SMP_TYPE_ITEM then
  begin
    if Settings.SkipItems then
    begin
      Why := 'Skip items=1';
      Exit;
    end;
    if iv > Settings.ItemSkipInterval then
    begin
      Why := Format('interval %g > item skip interval %g',
        [iv, Settings.ItemSkipInterval]);
      Exit;
    end;
    pct := Settings.ItemDelay;
    if Settings.ItemModifyByFI then
      { item 记录里没有 forgetting index 字段，按原版默认 FI=10% 归一化 }
      pct := pct * 10.0 / 10.0;
    NewInterval := iv * (1 + pct / 100.0);
    if NewInterval > Settings.ItemMaxInterval then
      NewInterval := Settings.ItemMaxInterval;
    if NewInterval < Settings.ItemMinInterval then
      NewInterval := Settings.ItemMinInterval;
  end
  else
  begin
    if Settings.SkipTopics then
    begin
      Why := 'Skip topics=1';
      Exit;
    end;
    if iv > Settings.TopicSkipInterval then
    begin
      Why := Format('interval %g > topic skip interval %g',
        [iv, Settings.TopicSkipInterval]);
      Exit;
    end;
    if (af > 0) and (af < Settings.TopicSkipAF) then
    begin
      Why := Format('A-Factor %.4g < topic skip AF %.4g', [af, Settings.TopicSkipAF]);
      Exit;
    end;
    pct := Settings.TopicDelay;
    if Settings.TopicModifyByAF and (af > 0) then
      { "Modify topic delay in proportion to A-Factor"：以默认 AF=1.2 归一化 }
      pct := pct * af / 1.2;
    NewInterval := iv * (1 + pct / 100.0);
    if NewInterval > Settings.TopicMaxInterval then
      NewInterval := Settings.TopicMaxInterval;
    if NewInterval < Settings.TopicMinInterval then
      NewInterval := Settings.TopicMinInterval;
  end;
  if NewInterval > SMP_MAX_INTERVAL then
    NewInterval := SMP_MAX_INTERVAL;
  if (iv > 0) and (NewInterval <= iv) then
  begin
    Why := Format('no delay (interval %g -> %g)', [iv, NewInterval]);
    Exit;
  end;
  Result := True;
end;

function AutoPostpone(ACollection: TSMCollection; out Affected: Integer;
  out Message: string; AForce: Boolean): Boolean;
var
  Settings: TSMPostponeSettings;
  iniEnabled: Boolean;
  lastDay, curDay, i, n, off, queued, skipped, skippedTop: Integer;
  ids, cand: TIntArray;
  data: TBytes;
  rec, six: TBytes;

  newIv, ratioVal: Double;
  oldIv, newWord: Integer;
  why, err, iniMsg: string;
  changed: Boolean;
  lines: TStringList;
begin
  Result := False;
  Affected := 0;
  Message := '';
  lines := TStringList.Create;
  try
    if not ReadPostponeSettings(ACollection, Settings, iniMsg) then
    begin
      { 没有 postpone.ini 时原版用内置默认值，这里也一样，只把 iniMsg 记进报告 }
    end;
    if not ReadAutoPostponeState(ACollection, iniEnabled, lastDay, curDay) then
    begin
      Message := 'collection.ini is missing or unreadable: ' +
        IncludeTrailingPathDelimiter(ACollection.Root) + SMP_COLLECTION_INI;
      Exit;
    end;
    { 判据：每个学习日最多自动跑一次 }
    if (not AForce) and (iniEnabled = False) then
    begin
      Message := 'Auto-postpone is off in collection.ini ([Learning] Auto-postpone=0)';
      Exit;
    end;
    if (not AForce) and (curDay > 0) and (lastDay >= curDay) then
    begin
      Message := Format('auto-postpone already ran on collection day %d ' +
        '(Last Auto-postpone=%d)', [curDay, lastDay]);
      Exit;
    end;

    if not ReadWholeFile(InfoPath(ACollection, 'ElementInfo.dat'), data) then
    begin
      Message := 'cannot read info\ElementInfo.dat';
      Exit;
    end;
    n := Length(data) div SMP_REC_SIZE;

    { 候选：outstanding 队列（保序）或全部活元素（Dilute） }
    if Settings.Dilute then
      cand := LiveElementIds(ACollection.Root)
    else
    begin
      ids := nil;
      if SMPReadQueue(ACollection, ids) then
        cand := ids
      else
        cand := LiveElementIds(ACollection.Root);
    end;

    skippedTop := 0;
    skipped := 0;
    if Settings.PriorityFlag <> 0 then
      skippedTop := Trunc(Settings.PriorityLimit);

    for i := 0 to High(cand) do
    begin
      if i < skippedTop then
      begin
        lines.Add(Format('#%d  skipped: priority limit (top %d)',
          [cand[i], skippedTop]));
        Continue;
      end;
      if (cand[i] < 1) or (cand[i] > n) then
        Continue;
      off := (cand[i] - 1) * SMP_REC_SIZE;
      rec := BytesOf(data, off, SMP_REC_SIZE);
      if GetI32(rec, SMP_EP_TITLEID) = -1 then
        Continue;
      if not PostponeOneElement(rec, Settings, newIv, why) then
      begin
        Inc(skipped);
        lines.Add(Format('#%d  skipped: %s', [cand[i], why]));
        Continue;
      end;
      oldIv := GetU16(rec, SMP_EP_INTERVAL);
      newWord := Round(newIv);
      if newWord < 0 then newWord := 0;
      if newWord > 65535 then newWord := 65535;
      PutU16(data, off + SMP_EP_INTERVAL, Word(newWord));
      { +34..+39 = new/old 倍率（原版行为，Agent-13 实测 5->6 得 1.2） }
      if oldIv > 0 then
        ratioVal := newWord / oldIv
      else
        ratioVal := 1.0;
      PutBytes(data, off + SMP_EP_RATIO, EncodeReal6(ratioVal));
      lines.Add(Format('#%d  interval %d -> %d d',
        [cand[i], oldIv, newWord]));
      Inc(Affected);
    end;

    changed := Affected > 0;
    if changed then
    begin
      if not CommitOneFile(InfoPath(ACollection, 'ElementInfo.dat'), data, err) then
      begin
        Message := 'write failed: ' + err;
        Affected := 0;
        Exit;
      end;
    end;
    if AForce = False then
      MarkAutoPostponeDone(ACollection, curDay);
    queued := Length(cand);
    Message := Format('auto-postpone: %d candidate(s), %d postponed, %d skipped, ' +
      '%d skipped by the priority limit (item delay %g%%, topic delay %g%%, ' +
      'item min/max %g..%g d, topic min/max %g..%g d)',
      [queued, Affected, skipped, Min(skippedTop, queued), Settings.ItemDelay,
       Settings.TopicDelay, Settings.ItemMinInterval, Settings.ItemMaxInterval,
       Settings.TopicMinInterval, Settings.TopicMaxInterval]) +
      LineEnding + 'note: skip postpone-count / priority% checks need the ' +
      'TRepHistRecord layout (info\RepetitionHistory.dat) and are not applied yet' +
      LineEnding + lines.Text;
    Result := True;
  finally
    lines.Free;
  end;
end;

end.
