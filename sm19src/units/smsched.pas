unit smsched;
{ SM-19 元素记录（info/ElementInfo.dat，118 字节/条）与 FSRS 之间的桥接层。

  ── 调度相关的字段（实测确认的只有这三个） ───────────────────────────
    +16  Word   reps       复习次数。等价说法：+14 的 LongInt 是 reps<<16
                           （低 16 位恒 0，实测 113 条记录无例外）。
    +28  6 字节 A-Factor   走 smnumcodec.DecodeAF / EncodeAF（Real48 指数在前）
    +34  6 字节 interval   同一套编码。实测值只出现 0/1/2/3/4/6 这些整数天。

  ── 下次复习日期不存在（本单元最重要的结论） ─────────────────────────
  118 字节记录里没有「下次复习日期」，也没有「上次复习日期」。
  证据链：

  1) 把 13 条 EXTEST 记录 + 3 条 EXTEST_base 记录逐字节扫过，把每个偏移
     当成 8 字节 little-endian double 解码，只有 +20 解得出 TDateTime
     （=元素建立时刻）；全表没有任何「未来日期」的 double。
  2) 用原版打开副本再关掉，info/ElementInfo.dat 逐字节不变（SHA-256 相同）。
  3) 原版元素窗口状态栏实测：Int=1  Last=[Nov 30, 2026]  Next=[Dec 01, 2026]
     ——那个元素的 +20 是 2026-11-22 01:52:46。所以 +20 不是 last review，
     而 Next = Last + Int 是**算出来的**（Nov 30 + 1 天 = Dec 01）。
  4) 原版 Statistics 窗口（EXTEST）：
        Last Rep (I) Nov 22, 2026   Interval (I) 2 days   Next Rep (I) Nov 24
        Last Rep (T) Nov 22, 2026   Interval (T) 3 days   Next Rep (T) Nov 25
     Items 的 interval 实测是 3/1/3（均值 2.33→2），Next 是 22+3/22+1/22+3
     （均值 24.3→24）；Topics 同理。整表都满足 Next = Last + Interval。
  5) 「上次复习日期」来自重复历史：
       info/RepetitionHistory.dat  39 字节/条：+0 元素槽位号（不是 titleTextId）、+4 第几次、
                                   +10 TDateTime、+25 u16、+27 评分
       history\YYYY\MM\<Mon DD, YYYY>.sub  每天一个文件，4 字节/条元素 id
     两者在 EXTEST 上 11/11 完全对得上（见 testsched 的输出）。
     当元素没有历史（或历史被判为不一致，原版会写
     reports\Collecting retention data.txt 报错）时，Last 退化成今天。

  => 结论：**只要写 reps / interval / AF，原版就会自己算出 Next 并排进队列。**
     不需要、也不应该去覆盖 +20（那是元素建立/编辑时刻）。
     如果想让原版看到的「上次复习」正好是今天，把元素 id 追加到当天的
     history\<...>.sub 里即可（BuildDayHistoryEntry / BuildHistoryRecord）。

  ── AF ↔ difficulty 的映射（任务书规定） ──────────────────────────────
    AF = 1.2 + (D - 1) / 9 * (6.0 - 1.2)        D ∈ [1,10]  ->  AF ∈ [1.2,6.0]
    D  = 1 + (AF - 1.2) / 4.8 * 9
  这样写进去的 AF 永远落在原版认的 [1.2, 6.0] 里（默认 Topic 1.2、Item 3.92
  都在区间内），原版界面不会出现乱码数字。

  ── stability 存哪 ────────────────────────────────────────────────────
  记录里没有地方放 stability，所以用 interval 反推：
    S = I * FACTOR / (R_target^(1/DECAY) - 1)
  这一步是 FSRS 间隔公式的解析反函数，往返误差 < 0.5 天（SelfTest 已验证
  I = 1..400 天全部精确复原）。于是「AF ↔ D、interval ↔ S」就构成一套
  自洽、无需新增字段的 FSRS 状态编码。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils, smnumcodec, smfsrs, smrealfactor;

const
  { 元素记录长度 }
  SM_ELEMENT_SIZE = 118;

  { --- 调度字段偏移（2026-12-01 由 Topic 调度逆向纠正） --- }
  { 旧定义「+14 i32 = reps<<16」「+34 = interval」都被推翻。
    真实布局（逐字节验证过，见 TOPIC_SCHEDULING_REPORT.md）：
      +12 u16  reps
      +14 u16  恒 0
      +16 u16  interval（天数，整数）
      +18 u16  恒 1
      +20 f64  TDateTime（创建/最近一次重复时刻）
      +28 6B   AF（Real48 指数在前）
      +34 6B   上一次重复的倍率 new/old（与 AF 同编码）
    我们之前把 +14 处的 i32 读成 reps<<16，实际那是 (interval<<16)|0，
    等于把 interval 当成了 reps；而 +34 被当成 interval，实际是倍率。 }
  SM_REPS_OFFSET         = 12;   { u16 reps }
  SM_INTERVAL_INT_OFFSET = 16;   { u16 interval（天） }
  SM_RATIO_OFFSET        = 34;   { 6B Real48：new/old }
  SM_CREATED_OFFSET      = 20;

{ ★ 2026-12-03：上界从 36500 改成 50000（研究任务 A3 静态 + 实测）

  原来的 36500 是**我们自己编的**，原版镜像里根本不存在这个常量。

  原版真实的两道关（静态 FUN_00a7993c 的提交路径）：
    · 各类型自己的**计算函数**先夹名义值：
        Topic：FUN_00a8e788 夹到 **44530**（f32 @0xa8e9a8），且夹在加抖动之前
        Item ：FUN_00943c5c 夹到 **43800**（f32 @0x943f64）
    · **提交层**统一再夹到 **50000**（0xa79d2d `cmp …,0xC350`）
    · 之后才写 `+16`（0xa79d4c），紧接着那个 `cmp eax,0xffff` 检查是死代码
      （50000 < 65535，永远走不到），所以既不会回绕也不会抛异常。

  这个函数是 Topic / Item / 三命令共用的写回口，不知道元素类型，
  所以按**提交层**的 50000 夹；类型各自的更紧上界由调用方的计算函数负责。 }
  SM_SCHED_INTERVAL_MAX  = 50000;   { Double TDateTime：元素建立/最近重复时刻 }
  SM_FI_OFFSET           = 48;   { **u8** Forgetting index，原版默认 10。
                                   2026-12-02 纠正：不是 u32。
                                   依据 REMEMBER_SCHEDULE_QUEUE.md §4.2/§4.6：
                                     基线 +48 = 0x0A，+49..+51 = 0；
                                     原版 Reschedule 会把 +49 置 1；
                                     按 u32 读会得到 0x010A = 266（错）。
                                   另据 UNKNOWN_FIELDS_REPORT.md：
                                     GUI 把 FI 从 10 改成 15，整条记录只有 +48 一个字节变。 }
  SM_FLAG_RESCHED_OFFSET = 49;   { **int32 TotalPostpones**（推迟总数）。
                                   2026-12-02 由 R3-B 从原版 exe 的 RTTI 字段表挖出
                                   （偏移 6845986 起的 TItemInfov 字段名），
                                   并经「原版每推迟一次 +49 和 +53 都 +1」实测印证。
                                   旧记录把它当「u8 手工改期标志」是不完整的：
                                   Reschedule 也会把它置 1（原版可能把改期算作一次推迟），
                                   但字段本身的语义是推迟计数，不是布尔标志。 }
  SM_FLAG53_OFFSET       = 53;   { **int32 RecentPostpones**（近期推迟数）。
                                   与 +49 同批 +1；具体「近期」的窗口未解。 }
  SM_HISTORY_INDEX_OFFSET = 40;  { u32 **最后一条** RepetitionHistory 记录的 1-based 行号，
                                    0 = 还没有历史。不是元素 ID。
                                    2026-12-02 二次纠正（agent-31 用 base 字节证死）：
                                      是「最后一行」不是「下一行」。
                                      证据：EXTEST slot2 的历史行是 3、4 -> +40 = 4（最后一行）；
                                            slot3 -> 5、slot7 -> 9、slot11 -> 13。
                                      追加一条新记录后，「最后一行」正好等于新行号，
                                      所以写入时 +40 = 新行号 这个做法不变。 }
  SM_ELEMENT_ID_OFFSET   = 40;   { 名字留着兼容，语义见上：其实是 history 行号 }

  { AF ↔ difficulty 的值域 }
  AF_MIN = 1.2;
  AF_MAX = 6.0;

  { 元素类型（+0） }
  SM_TYPE_TOPIC   = 0;
  SM_TYPE_ITEM    = 1;
  SM_TYPE_CONCEPT = 4;

  { RepetitionHistory.dat 记录长度与字段偏移
    （2026-12-01 由 Item 调度逆向纠正：原版原生记录里评分在 +24，不是 +27）
    原版原生记录（4 组评分实验的原始字节，见 ITEM_SCHEDULING_REPORT.md）：
      +0  i32   元素 id
      +4  u16   reps
      +6  u16   lapses（Bad 那条为 1）
      +8  u16   标记（1）
      +10 f64   when
      +18 6B    Real48（约 20.4，疑似 SM17 stability）
      +24 u8    grade（Great/Good/Pass/Bad -> 05/04/03/01）
      +25 u16   疑似新间隔 x1000（0x1454 / 0x2710）
      +27 i32   类别字段（恒 9）
      +34 / +38 未定
    旧代码把 grade 写在 +27、marker 写在 +25，是 bug。 }
  SM_HISTORY_SIZE     = 39;
  SM_HISTORY_ID       = 0;    { i32 **元素槽位号本身**（不是 titleTextId，也不是槽位+1）。
                                  2026-12-02 由 R15 实测定论：
                                    ABC 集合槽位 5 的 titleTextId 是 6，但它的历史记录 +0 = 5。
                                  所以按 titleTextId 过滤历史会把整条记录漏掉 ——
                                  统计/导出/信息窗口都必须按槽位过滤。 }
  SM_HISTORY_REP      = 4;    { u16 第几次 }
  SM_HISTORY_LAPSES   = 6;    { u16 lapses }
  SM_HISTORY_MARK8    = 8;    { u16 标记，正常记录为 1 }
  SM_HISTORY_WHEN     = 10;   { f64 TDateTime }
  SM_HISTORY_GRADE    = 24;   { u8 评分 / 动作码。Item: 1..5；
                                 Topic Next repetition = 10、Done = 11、Forget = 12。
                                 2026-12-02 R3-A 实测定论。 }
  SM_HISTORY_CATEGORY = 27;   { **与评分无关**：按元素固定的常量
                                 （同一元素上四种评分的值完全相同）。
                                 保留模板原字节，不要写。 }
  SM_HISTORY_NEWIV    = 25;   { u16 新间隔 x1000（未完全确认） }

type
  ESMSchedError = class(Exception);

  TSMSchedInfo = record
    Reps: Integer;          { 来自 +16 }
    Interval: Double;       { 来自 +16（u16，整数天） }
    Ratio: Double;          { 来自 +34（6B Real48）= 上一重复的 new/old 倍率 }
    AF: Double;             { 来自 +28 }
    Created: TDateTime;     { 来自 +20 }
    LastReview: TDateTime;  { 记录里没有，ReadSchedInfo 恒为 0 }
    HasLastReview: Boolean; { 记录里没有，ReadSchedInfo 恒为 False }
    ForgettingIndex: Integer; { 来自 +48，默认 10。
                                原版 GUI 把 FI 从 10 改成 15 后，整条 118 字节记录
                                只有 +48 这一个 u32 变了（0a -> 0f），重开读回 15。 }
  end;

{ 从 118 字节元素记录读出调度字段。长度不对抛 ESMSchedError。 }
function ReadSchedInfo(const Rec: TBytes): TSMSchedInfo;

{ 写回调度字段，返回新的 118 字节记录。
  只动 +16 / +28 / +34 这 10 个字节，其余原样复制。
  Interval 会被 clamp 到 [0, SM_SCHED_INTERVAL_MAX]，AF 到 [1.2, 6.0]，Reps 到 [0, 65535]。 }
function WriteSchedInfo(const Rec: TBytes; const Info: TSMSchedInfo): TBytes;

{ 只改 +48 的单字节 Forgetting index，其余字节原样保留。
  **这是唯一安全的 FI 写法**：+48 是 u8，+49/+53 是原版 Reschedule 的改期标志；
  用 PutI32 会把 +49 抹成 0（或把 FI 读成 0x010A=266）。 }
function SetFIInRecord(const Rec: TBytes; AFI: Integer): TBytes;

{ AF <-> FSRS difficulty（见单元头的映射） }
function AFToDifficulty(AF: Double): Double;
function DifficultyToAF(Difficulty: Double): Double;

{ 高层：给定元素记录 + 评分，算出新记录。
  ElapsedDays 用 interval（= SM 上次排的间隔）；记录里有 LastReview 时优先用它。
  返回 False 表示记录长度不对，Description 里是原因。 }
function ApplyReview(const Rec: TBytes; Grade: TFSRSGrade; Today: TDateTime;
  out NewRec: TBytes; out Description: string): Boolean;

{ 同上，但显式给「上次复习时间」，用它算 elapsed（更精确） }
function ApplyReviewAt(const Rec: TBytes; Grade: TFSRSGrade; Today: TDateTime;
  LastReview: TDateTime; out NewRec: TBytes; out Description: string): Boolean;

{ 状态摘要，人读/日志用（ASCII） }
function SchedSummary(const Info: TSMSchedInfo): string;

{ 记录是不是合法的 118 字节元素记录（非空槽） }
function IsLiveElement(const Rec: TBytes): Boolean;

{ ---- 重复历史写入（可选，让原版看到的「上次复习」= 今天） ---------- }

{ 以一条现成的 39 字节历史记录为模板，只改 id / 第几次 / 时间 / 评分。
  模板里那些还没解出来的字节（+18..+24 的稳定性快照、+31..+38）原样保留，
  这样写回去的记录形态与原版自己写的一致。 }
function BuildHistoryRecord(const Template: TBytes; ElementId, RepNo: Integer;
  When: TDateTime; Grade: Integer): TBytes;

{ 当天的 history\<年>\<月>\<Mon DD, YYYY>.sub 里的一条：4 字节 little-endian
  元素 id。返回该追加的 4 个字节。 }
function BuildDayHistoryEntry(ElementId: Integer): TBytes;

implementation

{ ------------------------------------------------------------- 小工具 }

function BytesOk(const Rec: TBytes): Boolean;
begin
  Result := Length(Rec) = SM_ELEMENT_SIZE;
end;

procedure NeedSize(const Rec: TBytes; const Who: string);
begin
  if not BytesOk(Rec) then
    raise ESMSchedError.CreateFmt('%s: expected %d bytes, got %d',
      [Who, SM_ELEMENT_SIZE, Length(Rec)]);
end;

function GetWordLE(const Rec: TBytes; Off: Integer): Word;
begin
  Result := Word(Rec[Off]) or (Word(Rec[Off + 1]) shl 8);
end;

procedure SetWordLE(var Rec: TBytes; Off: Integer; Value: Word);
begin
  Rec[Off] := Byte(Value and $FF);
  Rec[Off + 1] := Byte((Value shr 8) and $FF);
end;

function GetU32LE(const Rec: TBytes; Off: Integer): LongWord;
begin
  Result := LongWord(Rec[Off])
         or (LongWord(Rec[Off + 1]) shl 8)
         or (LongWord(Rec[Off + 2]) shl 16)
         or (LongWord(Rec[Off + 3]) shl 24);
end;

procedure SetU32LE(var Rec: TBytes; Off: Integer; Value: LongWord);
begin
  Rec[Off]     := Byte(Value and $FF);
  Rec[Off + 1] := Byte((Value shr 8)  and $FF);
  Rec[Off + 2] := Byte((Value shr 16) and $FF);
  Rec[Off + 3] := Byte((Value shr 24) and $FF);
end;

function GetDoubleLE(const Rec: TBytes; Off: Integer): Double;
var
  tmp: array[0..7] of Byte;
begin
  Move(Rec[Off], tmp[0], 8);
  Move(tmp[0], Result, 8);
end;

procedure SetDoubleLE(var Rec: TBytes; Off: Integer; Value: Double);
var
  tmp: array[0..7] of Byte;
begin
  Move(Value, tmp[0], 8);
  Move(tmp[0], Rec[Off], 8);
end;

function GetInt32LE(const Rec: TBytes; Off: Integer): LongInt;
begin
  Move(Rec[Off], Result, 4);
end;

procedure SetInt32LE(var Rec: TBytes; Off: Integer; Value: LongInt);
begin
  Move(Value, Rec[Off], 4);
end;

function BytesOf6(const Rec: TBytes; Off: Integer): TBytes;
begin
  SetLength(Result, SM_NUM_SIZE);
  Move(Rec[Off], Result[0], SM_NUM_SIZE);
end;

procedure Put6(var Rec: TBytes; Off: Integer; const Src: TBytes);
begin
  if Length(Src) <> SM_NUM_SIZE then
    raise ESMSchedError.CreateFmt('6-byte field expected, got %d', [Length(Src)]);
  Move(Src[0], Rec[Off], SM_NUM_SIZE);
end;

{ ------------------------------------------------------------- 读写 }

function ReadSchedInfo(const Rec: TBytes): TSMSchedInfo;
begin
  NeedSize(Rec, 'ReadSchedInfo');
  Result.Reps := GetWordLE(Rec, SM_REPS_OFFSET);
  Result.Interval := GetWordLE(Rec, SM_INTERVAL_INT_OFFSET);
  Result.Ratio := DecodeAF(BytesOf6(Rec, SM_RATIO_OFFSET));
  Result.AF := DecodeAF(BytesOf6(Rec, SM_AF_OFFSET));
  Result.Created := GetDoubleLE(Rec, SM_CREATED_OFFSET);
  { 记录里没有上下次复习日期，见单元头 }
  Result.LastReview := 0.0;
  Result.HasLastReview := False;
  { +48 Forgetting index 是**单字节**（见常量声明处）。
    不要用 GetU32LE —— +49 是改期标志，一个 Reschedule 就会让它变成 266。 }
  Result.ForgettingIndex := Rec[SM_FI_OFFSET];
end;

function WriteSchedInfo(const Rec: TBytes; const Info: TSMSchedInfo): TBytes;
var
  reps: Integer;
  iv, af: Double;
  oldIv: Word;
begin
  NeedSize(Rec, 'WriteSchedInfo');
  Result := Copy(Rec, 0, Length(Rec));       { 先整条复制，未确认字段一律保留 }

  reps := Info.Reps;
  if reps < 0 then
    reps := 0;
  if reps > 65535 then
    reps := 65535;

  iv := Info.Interval;
  if iv <> iv then
    iv := 0.0;
  if iv < 0.0 then
    iv := 0.0;
  if iv > SM_SCHED_INTERVAL_MAX then
    iv := SM_SCHED_INTERVAL_MAX;

  af := Info.AF;
  if af <> af then
    af := AF_MIN;
  if af <> 0.0 then                   { 0.0 = 未初始化，允许留空 }
  begin
    if af < AF_MIN then
      af := AF_MIN;
    if af > AF_MAX then
      af := AF_MAX;
  end;

  { +12..+13  reps }
  SetWordLE(Result, SM_REPS_OFFSET, Word(reps));
  { +16..+17  interval（整数天，原版就是 Word） }
  if iv > 65535.0 then
    SetWordLE(Result, SM_INTERVAL_INT_OFFSET, 65535)
  else
    SetWordLE(Result, SM_INTERVAL_INT_OFFSET, Word(Round(iv)));
  { +28..+33  AF }
  Put6(Result, SM_AF_OFFSET, EncodeAF(af));
  { +34..+39  倍率 = 新间隔 / 旧间隔（原版行为：Agent-13 实测
    5->6 得 1.2、4->7 得 1.75、7->10 得 10/7，逐位吻合） }
  oldIv := GetWordLE(Rec, SM_INTERVAL_INT_OFFSET);
  if (oldIv > 0) and (iv > 0.0) then
    Put6(Result, SM_RATIO_OFFSET, EncodeAF(iv / oldIv))
  else
    Put6(Result, SM_RATIO_OFFSET, EncodeAF(1.0));
  { 注意：WriteSchedInfo **不写** +48 FI。
    FI 不是调度四件套（reps/interval/AF/ratio）之一，而且默认值 0 会把真实 FI 覆盖掉
    （TSMSchedInfo.ForgettingIndex 没赋值的调用方会踩这个坑）。
    要改 FI 请用 SetFIInRecord。 }
end;

{ 只改 +48 的单字节 FI，其余字节原样保留。
  这是唯一安全的 FI 写法 —— 不能用 PutI32，+49 是改期标志。 }
function SetFIInRecord(const Rec: TBytes; AFI: Integer): TBytes;
begin
  Result := Copy(Rec, 0, Length(Rec));
  if Length(Result) < SM_ELEMENT_SIZE then
    Exit;
  if AFI < 0 then
    AFI := 0;
  if AFI > 100 then
    AFI := 100;
  Result[SM_FI_OFFSET] := Byte(AFI);
end;

function IsLiveElement(const Rec: TBytes): Boolean;
begin
  Result := BytesOk(Rec) and (GetInt32LE(Rec, 2) <> -1);
end;

{ ------------------------------------------------------- AF <-> D }

function AFToDifficulty(AF: Double): Double;
begin
  if (AF <> AF) or (AF <= 0.0) then
  begin
    { AF 从没写过（全 0）：给一个中位难度，避免把 D 钉在 1 或 10 }
    Result := (MIN_DIFFICULTY + MAX_DIFFICULTY) / 2.0;
    Exit;
  end;
  Result := 1.0 + (AF - AF_MIN) / (AF_MAX - AF_MIN) * 9.0;
  Result := FsrsClampDifficulty(Result);
end;

function DifficultyToAF(Difficulty: Double): Double;
var
  d: Double;
begin
  d := FsrsClampDifficulty(Difficulty);
  Result := AF_MIN + (d - 1.0) / 9.0 * (AF_MAX - AF_MIN);
  if Result < AF_MIN then
    Result := AF_MIN;
  if Result > AF_MAX then
    Result := AF_MAX;
end;

function SchedSummary(const Info: TSMSchedInfo): string;
begin
  Result := Format('reps=%d interval=%.4g d AF=%.6g D=%.4f created=%s',
    [Info.Reps, Info.Interval, Info.AF, AFToDifficulty(Info.AF),
     FormatDateTime('yyyy-mm-dd hh:nn:ss', Info.Created)]);
end;

{ ------------------------------------------------------------ 高层 }

function ApplyReviewAt(const Rec: TBytes; Grade: TFSRSGrade; Today: TDateTime;
  LastReview: TDateTime; out NewRec: TBytes; out Description: string): Boolean;
var
  info, outInfo: TSMSchedInfo;
  iv: Double;
  afBefore, newAF: Double;
  grade5: Integer;
  mode: string;
begin
  NewRec := nil;
  if not BytesOk(Rec) then
  begin
    Description := Format('bad record length %d (want %d)',
      [Length(Rec), SM_ELEMENT_SIZE]);
    Exit(False);
  end;

  info := ReadSchedInfo(Rec);

  { 2026-12-01：不再走 FSRS。改用原版实测公式（smrealfactor）：
      AF'      = 1.2 + (AF - 1.2) * F(grade)     与实测差 ~1e-12
      interval = ceil(old * AF_before)，Bad 一律回 1 天
    grade 传进来是 TFSRSGrade，映射到原版五档：
      gAgain -> 1 (Bad)  gHard -> 3 (Pass)  gGood -> 4 (Good)  gEasy -> 5 (Great)
    注意 TFSRSGrade 只有 4 档，所以从外部进来时 Fail(2) 用不到；
    smelwindlearn 走的是五档接口，直接用 1..5。 }
  case Grade of
    gAgain: grade5 := SM_GRADE_BAD;
    gHard:  grade5 := SM_GRADE_PASS;
    gGood:  grade5 := SM_GRADE_GOOD;
  else
    grade5 := SM_GRADE_BRIGHT;
  end;

  afBefore := info.AF;
  if afBefore <= 0.0 then
    afBefore := SM_AF_BASE;          { 未初始化：按 AF 下界起步 }

  if (info.Reps <= 0) or (info.Interval <= 0.0) then
    mode := 'initial'
  else
    mode := 'review';

  iv := NominalInterval(Round(info.Interval), afBefore, grade5);
  newAF := NextAF(afBefore, grade5);

  outInfo := info;
  outInfo.Reps := info.Reps + 1;
  outInfo.Interval := iv;
  outInfo.AF := newAF;
  outInfo.Ratio := 0.0;
  if info.Interval > 0.0 then
    outInfo.Ratio := iv / info.Interval;
  outInfo.LastReview := Today;
  outInfo.HasLastReview := True;

  NewRec := WriteSchedInfo(Rec, outInfo);

  Description := Format
    ('%s %s(grade=%d): reps %d->%d  interval %.4g->%.4g d  ' +
     'AF %.10g->%.10g  ratio %.4g',
    [mode, GradeName(Grade), grade5, info.Reps, outInfo.Reps,
     info.Interval, iv, info.AF, outInfo.AF, outInfo.Ratio]);
  Result := True;
end;

function ApplyReview(const Rec: TBytes; Grade: TFSRSGrade; Today: TDateTime;
  out NewRec: TBytes; out Description: string): Boolean;
begin
  Result := ApplyReviewAt(Rec, Grade, Today, 0.0, NewRec, Description);
end;

{ --------------------------------------------------- 重复历史（可选） }

function BuildHistoryRecord(const Template: TBytes; ElementId, RepNo: Integer;
  When: TDateTime; Grade: Integer): TBytes;
begin
  if Length(Template) <> SM_HISTORY_SIZE then
    raise ESMSchedError.CreateFmt(
      'BuildHistoryRecord: template must be %d bytes, got %d',
      [SM_HISTORY_SIZE, Length(Template)]);
  Result := Copy(Template, 0, SM_HISTORY_SIZE);
  SetInt32LE(Result, SM_HISTORY_ID, LongInt(ElementId));
  SetWordLE(Result, SM_HISTORY_REP, Word(RepNo));      { +4 是 u16，不是 i32 }
  SetWordLE(Result, SM_HISTORY_MARK8, 1);              { +8 标记 = 1 }
  SetDoubleLE(Result, SM_HISTORY_WHEN, When);
  { 评分字节位置 2026-12-02 **已定论**（R3-A，见 R3_F2_JITTER_GRADE.md §4）：
      +24 是评分/动作码（Item 5 分制；Topic Next=10、Done=11、Forget=12）
      +27 **与评分无关**，是按元素固定的常量
          （同一元素上 Great/Good/Pass/Fail 的 +27 完全相同：元素 8 恒 1、元素 11 恒 4）
    所以：只写 +24；+27 保留模板原字节，绝不覆盖。 }
  Result[SM_HISTORY_GRADE] := Byte(Grade);             { +24 u8 评分 }
  { +18..+23 的 Real48 稳定性快照、+25 的缩放间隔、+31..+38 的保留字节
    一律保留模板里的原值，宁可少写也不猜。 }
end;

function BuildDayHistoryEntry(ElementId: Integer): TBytes;
begin
  SetLength(Result, 4);
  SetInt32LE(Result, 0, LongInt(ElementId));
end;

end.
