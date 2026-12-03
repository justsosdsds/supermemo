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

  延迟算法（实测两点 + 对话框默认值推导，见 PRIORITY_POSTPONE_REPORT.md §4.5）：
      pct   = Item delay% (item) / Topic delay% (topic)
      若 Item modify by FI → pct := pct * FI / 10        （FI 无字段，按原版默认 10）
      若 Topic modify by AF → pct := pct * AF / 1.2      （1.2 = 默认 A-Factor）
      newInterval = interval * (1 + pct/100)
      newInterval = Min(newInterval, Item/Topic max interval)
      newInterval = Max(newInterval, Item/Topic min interval)
  这一组参数在两处实测上都能对上：topic interval 1 → 6（撞下限 6）、
  6 → 10（AF 1.6836：6*(1+50%*1.6836/1.2) = 10.21 → 10）。

  推迟到底改什么（实测 2026-12-02，副本 R3B_PP1）：原版一次 Postpone 会改
  ElementInfo.dat 里被推迟记录的 +16（interval，u16）、+34..+39（6 字节
  Real48，原版写的是**新 interval**，不是倍率）、+49..+52 和 +53..+56
  （TItemInfov 的 TotalPostpones / RecentPostpones，各 +1），并把被推迟的
  元素从 Outstanding*.sub 里去掉、把这份名单写进 [Path] Subset 的
  postponed.sub；priority.sub、RepetitionHistory.dat 逐字节不变。本单元只
  写 +16 与 +34（保持原有行为，见 AutoPostpone）。

  三个「跳过」条件的字段依据（2026-12-02 新增，证据见
  F:\Projects\逆向\R3_POSTPONE_CONDITIONS.md）：
    * 推迟次数 = ElementInfo.dat 的 TItemInfov 字段
        +49 int32  TotalPostpones   （累计推迟次数）
        +53 int32  RecentPostpones  （上次重复以来的推迟次数）
      字段名来自原版 exe 的 RTTI（偏移 6845986 起 TItemInfov 的字段表：
      EType/EStatus/TitlePtr/ComponentPtr/MaxComponentSize/Repetitions/
      Lapses/Interval/LastRepetition/LastRepDate/AF/UF/RepHistPtr/
      ReferenceNo/FI/**TotalPostpones/RecentPostpones**/Comment/...）。
      +48 的 FI 之后紧接这两个 int32，正好对上实测的 +49 / +53。
      「Item/Topic skip postpone」这个条件读的是 **RecentPostpones（+53）**：
      实测把 recent 预置成 1/2/3/5、阈值 3，结果 recent=3 和 5 被跳过、
      recent=1/2 被推迟（TotalPostpones 同时预置成 0 也不影响），
      即原版在比较前先把计数 +1，等价于 `recent >= N`。
      每推迟一次，两个计数各 +1。
    * Priority / Priority limit = TPostponeDataC 的 TopPriority / PriorityLimit，
      对应 Scope 页 MethodGroup 的「Skip the following number of top priority
      elements」（=1 时启用，跳过 priority.sub 的 index 0..N-1）。
    * Dilute = TPostponeDataC 的 DelayAll，对应 Adjust 页
      「Include elements that are not outstanding」；=0 时只推迟 outstanding
      集合里的元素。注意：原版**不信任** info\Outstanding*.sub 的现存内容
      —— 实测把 .sub 手改成 [2]（甚至连 Items/Topics 一起改）后，原版照样
      按排程状态重算出 10 个 outstanding 并推迟了 9 个。.sub 只是原版输出的
      派生缓存；本单元拿它当 outstanding 集合的近似（见 AutoPostpone）。

  仍未接进 AutoPostpone 的（本单元显式跳过并写进 Message，不静默糊弄）：
    * Item/Topic priority（累计延迟%）的存储位置：与上面两个计数相邻，但
      没有做行为实验定死，暂不参与筛选；
    * item 的 forgetting index 不在元素记录里（原版按优先级/设置推）。 }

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
  SMP_EP_RATIO    = 34;    { 6 字节 Real48：原版写新 interval，旧代码当倍率写 }
  SMP_EP_AF       = 28;    { 6 字节 A-Factor }
  SMP_EP_ORDINAL  = 103;   { 6 字节 ordinal }

  { TItemInfov（原版元素信息结构）里 +44 之后的字段 —— 2026-12-02 新增：
    +44 u32 ReferenceNo, +48 u8 FI, +49 int32 TotalPostpones,
    +53 int32 RecentPostpones。字段名见原版 exe 偏移 6845986 的 RTTI 字段表，
    偏移由 +48 的 FI 与实测「推迟后 +49/+53 从 0 变 1」共同钉死。 }
  SMP_EP_REFERENCENO      = 44;
  SMP_EP_FI               = 48;
  SMP_EP_TOTAL_POSTPONES  = 49;
  SMP_EP_RECENT_POSTPONES = 53;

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
    Dilute: Boolean;               { 'Dilute' = Include non-outstanding（DelayAll） }
    ItemModifyByFI, TopicModifyByAF: Boolean;
    SubBranchUse: Integer;
  end;

  TSMPriorityOps = (spoIncrease, spoDecrease, spoSpread);

{ ── 元素记录里的推迟计数（TItemInfov） ────────────────────────────────── }
{ PostponeCountOf = RecentPostpones（+53，最近一次重复以来的推迟次数）
  —— 也就是「Item/Topic skip postpone」条件真正比较的那个计数；
  TotalPostponeCountOf = TotalPostpones（+49，累计）。
  都是 4 字节小端 int32；读不到记录/槽位越界时返回 0。 }
function PostponeCountOf(ACollection: TSMCollection; ASlot: Integer): Integer;
function TotalPostponeCountOf(ACollection: TSMCollection; ASlot: Integer): Integer;

{ 原版 "outstanding" 集合：优先 info\Outstanding.sub；没有就
  OutstandingItems.sub ++ OutstandingTopics.sub。文件存在但为空 = 空集
  （Exists=True, Ids 为空）；两个都不存在 = Exists=False。 }
function SMPReadOutstandingIds(ACollection: TSMCollection;
  out Ids: TIntArray; out Source: string; out Exists: Boolean): Boolean;

{ ── priority.sub 读写（自带成员校验） ─────────────────────────────────── }
function SMPPriorityPath(ACollection: TSMCollection): string;
function SMPReadQueue(ACollection: TSMCollection; out Ids: TIntArray): Boolean;
function SMPWriteQueue(ACollection: TSMCollection; const Ids: TIntArray;
  out Err: string): Boolean;

{ ★ 内容创建路径专用：把新槽位并进 priority.sub，并顺手修好队列缺口。

  与 SMPWriteQueue 的区别是**不要求队列是全部活元素的排列**。
  它做的正是原版维护命令「Reset FI vs priority record」在做的事：
    1. 丢掉队列里已经不是活元素的 id
    2. 保留其余的原顺序
    3. 把缺的活元素按槽位升序补到队尾（ASlots 里点名的优先靠前）

  为什么需要它（研究任务 C2 的 P1 + P6）：
    实测导入 4 篇后「16 个活元素 / 队列 11 条」，extract、5 次 cloze 之后
    「22 个活元素 / 队列 18 条」。而 SMPWriteQueue 的成员护栏要求队列是
    全部活元素的一个排列，于是所有队列写入（MoveToQueueTail、Done 挪队尾、
    优先级调整、Remember/Reschedule 的队尾动作）**全部被拒绝**，集合无法自愈。
    新增元素永远不进阅读队列 —— 增量阅读的入口就断了。

  失败时队列文件不动。 }
function SMPEnsureQueueHasSlots(ACollection: TSMCollection;
  const ASlots: TIntArray; out Err: string): Boolean;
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

{ B3（研究任务）：新的 Auto-postpone 入口在 smautopostpone 单元
  （apmOriginal = 原版公式对照，apmFsrs = FSRS 负载调平）。
  这里只**引用**它，让主工程（sm19.lpi）也编译并链接该单元；
  本单元 AutoPostpone 的行为一个字都没动（72 + 57 项回归仍锁着它）。 }
uses
  smautopostpone;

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

{ 见接口处的说明。O(n) 两遍：先过滤旧队列，再补缺失的活元素。 }
function SMPEnsureQueueHasSlots(ACollection: TSMCollection;
  const ASlots: TIntArray; out Err: string): Boolean;
var
  oldIds, live, ids: TIntArray;
  isLive: array of Boolean;
  present: array of Boolean;
  i, k, nLive, nSlots: Integer;
  data: TBytes;
begin
  Result := False;
  Err := '';
  if ACollection = nil then
  begin
    Err := 'no collection';
    Exit;
  end;

  live := LiveElementIds(ACollection.Root);
  nLive := Length(live);
  if nLive = 0 then
  begin
    Err := 'collection has no live elements';
    Exit;
  end;
  SetLength(isLive, nLive + 2);
  for i := 0 to nLive - 1 do
    if (live[i] >= 1) and (live[i] <= High(isLive)) then
      isLive[live[i]] := True;

  { 第一遍：保留旧队列里仍然是活元素的 id（去重） }
  SetLength(ids, 0);
  SetLength(present, nLive + 2);
  if SMPReadQueue(ACollection, oldIds) then
    for i := 0 to High(oldIds) do
    begin
      k := oldIds[i];
      if (k >= 1) and (k <= High(isLive)) and isLive[k] and (not present[k]) then
      begin
        present[k] := True;
        SetLength(ids, Length(ids) + 1);
        ids[High(ids)] := k;
      end;
    end;

  { 第二遍：ASlots 里点名的先补，再按槽位升序补其余缺失的活元素 }
  nSlots := Length(ASlots);
  for i := 0 to nSlots - 1 do
  begin
    k := ASlots[i];
    if (k >= 1) and (k <= High(isLive)) and isLive[k] and (not present[k]) then
    begin
      present[k] := True;
      SetLength(ids, Length(ids) + 1);
      ids[High(ids)] := k;
    end;
  end;
  for i := 1 to nLive do
    if isLive[i] and (not present[i]) then
    begin
      present[i] := True;
      SetLength(ids, Length(ids) + 1);
      ids[High(ids)] := i;
    end;

  if Length(ids) = 0 then
  begin
    Err := 'nothing to write';
    Exit;
  end;

  SetLength(data, Length(ids) * 4);
  for i := 0 to High(ids) do
    PutI32(data, i * 4, ids[i]);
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

{ ─────────────── 推迟计数（TotalPostpones / RecentPostpones） ─────────── }

function CountFieldOf(ACollection: TSMCollection; ASlot, AFieldOff: Integer): Integer;
var
  data: TBytes;
  off: Integer;
begin
  Result := 0;
  if ASlot < 1 then
    Exit;
  if not ReadWholeFile(InfoPath(ACollection, 'ElementInfo.dat'), data) then
    Exit;
  off := (ASlot - 1) * SMP_REC_SIZE + AFieldOff;
  if off < 0 then
    Exit;
  if off + 4 > Length(data) then
    Exit;
  Result := GetI32(data, off);
end;

function PostponeCountOf(ACollection: TSMCollection; ASlot: Integer): Integer;
begin
  Result := CountFieldOf(ACollection, ASlot, SMP_EP_RECENT_POSTPONES);
end;

function TotalPostponeCountOf(ACollection: TSMCollection; ASlot: Integer): Integer;
begin
  Result := CountFieldOf(ACollection, ASlot, SMP_EP_TOTAL_POSTPONES);
end;

{ ──────────────── outstanding 集合（Dilute 的判据） ──────────────────── }

{ 读一个 info\*.sub：4 字节小端 id 数组。文件不存在时 Exists=False。
  文件存在但 0 字节时 Exists=True、Ids 为空（这是「队列已经清空」，
  不是「没有这个文件」——两者对 Dilute=0 的候选集含义相反）。 }
function ReadSubFileIds(const ARoot, AName: string; out Ids: TIntArray;
  out Exists: Boolean): Boolean;
var
  data: TBytes;
  i, n: Integer;
  p: string;
begin
  Result := False;
  Ids := nil;
  Exists := False;
  p := IncludeTrailingPathDelimiter(ARoot) + SMP_INFO_DIR + PathDelim + AName;
  if not FileExists(p) then
    Exit;
  Exists := True;
  if not ReadWholeFile(p, data) then
    Exit;
  n := Length(data) div 4;
  SetLength(Ids, n);
  for i := 0 to n - 1 do
    Ids[i] := GetI32(data, i * 4);
  Result := True;
end;

function SMPReadOutstandingIds(ACollection: TSMCollection;
  out Ids: TIntArray; out Source: string; out Exists: Boolean): Boolean;
var
  it, tp: TIntArray;
  itExists, tpExists: Boolean;
  okIt, okTp: Boolean;
  i, k, n: Integer;
begin
  Result := False;
  Ids := nil;
  Source := '';
  Exists := False;
  if ReadSubFileIds(ACollection.Root, 'Outstanding.sub', Ids, Exists) then
  begin
    Source := 'info\Outstanding.sub';
    Result := True;
    Exit;
  end;
  if not Exists then
  begin
    okIt := ReadSubFileIds(ACollection.Root, 'OutstandingItems.sub', it, itExists);
    okTp := ReadSubFileIds(ACollection.Root, 'OutstandingTopics.sub', tp, tpExists);
    if itExists or tpExists then
    begin
      if not okIt then
        it := nil;
      if not okTp then
        tp := nil;
      n := Length(it) + Length(tp);
      SetLength(Ids, n);
      k := 0;
      for i := 0 to High(it) do
      begin
        Ids[k] := it[i];
        Inc(k);
      end;
      for i := 0 to High(tp) do
      begin
        Ids[k] := tp[i];
        Inc(k);
      end;
      Exists := True;
      Source := 'info\OutstandingItems.sub + info\OutstandingTopics.sub';
      Result := True;
    end
    else
      Source := '(info\Outstanding*.sub is missing)';
  end
  else
  begin
    { Outstanding.sub 存在但读不出来（权限/占用）；按空集处理 }
    Source := 'info\Outstanding.sub (unreadable)';
    Result := True;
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
  lastDay, curDay, i, n, off, queued, skipped, skippedTop, skippedNonOut,
  skippedCount, topLimit, cnt, typ, qpos, live: Integer;
  ids, cand, outs: TIntArray;
  data: TBytes;
  rec: TBytes;
  isOut: TBytes;
  hasOutSet, outExists: Boolean;
  outSource, why, err, iniMsg: string;
  newIv, ratioVal: Double;
  oldIv, newWord: Integer;
  changed: Boolean;
  lines: TStringList;

  function SlotIsOutstanding(ASlot: Integer): Boolean;
  begin
    Result := (ASlot >= 1) and (ASlot < Length(isOut)) and (isOut[ASlot] <> 0);
  end;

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

    { ── 候选顺序 = priority.sub（= 全部活元素，队首优先） ── }
    ids := nil;
    if not SMPReadQueue(ACollection, ids) then
      ids := LiveElementIds(ACollection.Root);
    if Length(ids) = 0 then
    begin
      Message := 'info\priority.sub is missing and there are no live elements';
      Exit;
    end;

    { ── Dilute：不勾时只推迟 outstanding 集合里的元素 ── }
    hasOutSet := False;
    isOut := nil;
    outSource := '';
    outs := nil;
    if SMPReadOutstandingIds(ACollection, outs, outSource, outExists) then
    begin
      SetLength(isOut, n + 2);
      for i := 0 to High(outs) do
        if (outs[i] >= 1) and (outs[i] <= n) then
          isOut[outs[i]] := 1;
      hasOutSet := True;
    end;

    SetLength(cand, 0);
    if Settings.Dilute then
      cand := Copy(ids, 0, Length(ids))
    else if hasOutSet then
    begin
      for i := 0 to High(ids) do
        if SlotIsOutstanding(ids[i]) then
        begin
          SetLength(cand, Length(cand) + 1);
          cand[High(cand)] := ids[i];
        end;
    end
    else
    begin
      { 没有 Outstanding*.sub 时退回整条 priority.sub（并在报告里写明） }
      cand := Copy(ids, 0, Length(ids));
    end;

    { ── Priority：'Skip the following number of top priority elements' ── }
    topLimit := 0;
    if Settings.PriorityFlag <> 0 then
      topLimit := Trunc(Settings.PriorityLimit);
    if topLimit < 0 then
      topLimit := 0;

    skipped := 0;
    skippedTop := 0;
    skippedNonOut := 0;
    skippedCount := 0;
    live := 0;

    for i := 0 to High(cand) do
    begin
      if (cand[i] < 1) or (cand[i] > n) then
        Continue;
      off := (cand[i] - 1) * SMP_REC_SIZE;
      rec := BytesOf(data, off, SMP_REC_SIZE);
      if GetI32(rec, SMP_EP_TITLEID) = -1 then
        Continue;
      Inc(live);

      { 1) 优先级最前面 N 个（按 priority.sub 的位置，不是候选下标） }
      if topLimit > 0 then
      begin
        qpos := SMPQueuePositionOf(ids, cand[i]);
        if (qpos > 0) and (qpos <= topLimit) then
        begin
          Inc(skippedTop);
          lines.Add(Format('#%d  skipped: priority limit (top %d, position %d)',
            [cand[i], topLimit, qpos]));
          Continue;
        end;
      end;

      { 2) Dilute=0：只推迟 outstanding 里的元素 }
      if (not Settings.Dilute) and hasOutSet and
         (not SlotIsOutstanding(cand[i])) then
      begin
        Inc(skippedNonOut);
        lines.Add(Format('#%d  skipped: not outstanding (Dilute=0)', [cand[i]]));
        Continue;
      end;

      { 3) 推迟次数达到 Item/Topic skip postpone 的跳过。
          计数在 TItemInfov 的 +53 int32（RecentPostpones）—— 实测原版比较前
          先把计数 +1，等价于 `recent >= N`（N=3 时 recent=3 跳过、recent=2
          推迟；+49 TotalPostpones 不参与）。 }
      typ := rec[SMP_EP_TYPE];
      if (typ = SMP_TYPE_ITEM) or (typ = SMP_TYPE_TOPIC) then
      begin
        cnt := GetI32(rec, SMP_EP_RECENT_POSTPONES);
        if typ = SMP_TYPE_ITEM then
        begin
          if cnt >= Settings.ItemSkipPostpone then
          begin
            Inc(skippedCount);
            lines.Add(Format('#%d  skipped: recent postpones %d >= item skip postpone %d',
              [cand[i], cnt, Settings.ItemSkipPostpone]));
            Continue;
          end;
        end
        else
        begin
          if cnt >= Settings.TopicSkipPostpone then
          begin
            Inc(skippedCount);
            lines.Add(Format('#%d  skipped: recent postpones %d >= topic skip postpone %d',
              [cand[i], cnt, Settings.TopicSkipPostpone]));
            Continue;
          end;
        end;
      end;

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
      { +34..+39（原版写新 interval；本单元保持既有行为写 new/old 倍率） }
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
    if Settings.Dilute then
      outSource := 'Dilute=1: the whole priority queue is used'
    else if not hasOutSet then
      outSource := 'Dilute=0 but no info\Outstanding*.sub: the whole priority ' +
        'queue is used';
    Message := Format('auto-postpone: %d candidate(s), %d postponed, %d skipped, ' +
      '%d skipped by the priority limit, %d not outstanding (Dilute=0), ' +
      '%d skipped by the postpone count (item delay %g%%, topic delay %g%%, ' +
      'item min/max %g..%g d, topic min/max %g..%g d)',
      [queued, Affected, skipped, skippedTop, skippedNonOut, skippedCount,
       Settings.ItemDelay, Settings.TopicDelay, Settings.ItemMinInterval,
       Settings.ItemMaxInterval, Settings.TopicMinInterval,
       Settings.TopicMaxInterval]) +
      LineEnding + 'scope: ' + outSource +
      LineEnding + 'note: Item/Topic priority (cumulative delay%) is still not ' +
      'applied (its per-element field is not pinned down yet)' +
      LineEnding + lines.Text;
    Result := True;
  finally
    lines.Free;
  end;
end;

end.
