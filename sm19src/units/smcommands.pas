unit smcommands;
{ 三命令（Remember / Reschedule / Queue）与 repetitions.dat。

  语义全部来自 REMEMBER_SCHEDULE_QUEUE.md 的实测字段表（同源冻结副本 + 原版
  GUI 单命令 + 逐字节 diff），不碰界面：对话框（TGetIntervalDlg "Interval
  [1..1825]" / "Interval [1..43800]"）留在 W4 里接。

  ══════════════════════════════════════════════════════════════════════════
  一、repetitions.dat
  ══════════════════════════════════════════════════════════════════════════
    <root>\info\repetitions.dat = int32 小端数组，没有文件头。
    index = 槽位号 - 1（与 ElementInfo.dat 的记录号一一对应）。

    值 = **距下次重复还有几天**（= interval + 1），不是"重复次数"：
      已排程元素         interval + 1
      pending 元素       0（不是 1）
      根元素 / 空槽      0
    证据（EXTEST base，逐项核对，见 tools\testcommands.pas 用例 1）：
      slot 2  interval 1 -> 2    slot 3  interval 6  -> 7
      slot 4  interval 3 -> 4    slot 9  interval 4  -> 5
      slot 1（Concept 根）0      slot 12/13（空槽）0
    所以「文件里每一项都等于 interval+1」这条不变量只对「已排程的活元素」成立；
    根元素与空槽是 0。本单元的 ReadRepetitions 只做读取 + 结构校验，不猜语义。

  ══════════════════════════════════════════════════════════════════════════
  二、三个命令各写哪些字节（ElementInfo.dat，118 字节/条）
  ══════════════════════════════════════════════════════════════════════════
    Remember（把元素纳入学习 / 重新纳入学习）
      +1        0 -> 1                      状态字节：0=pending 1=已排程 3=空槽
      +12 u16   0 -> 1                      reps
      +16 u16   0 -> interval               用户输入的首次间隔
      +20 f64   -> now                      最近一次重复时刻
      +34 6B    -> interval                 ratio = interval / 1（old 视为 1）
      +40 u32   -> 新历史行号               该元素最后一条 RepetitionHistory 行（1-based）
      （+0/+2/+6/+10/+18/+28 AF/+48 FI/+44/+49/+53 等全部原样保留）
      已排程元素（+1 = 1）先重置为 pending（+1=0、reps=0、interval=0、ratio=0）
      再执行上面的排程。两步在本单元里合并成**一次写盘**：中间态没有观察者，
      落盘结果与"重置 → 排程"完全一样（原来 +1=1 的那条记录，写完还是 +1=1）。

    Reschedule（Ctrl+J，手工改期）
      +16 u16   -> interval                 用户输入（1..43800）
      +34 6B    -> interval                 ratio = interval / 1（首次重复口径）
      +49 u8    -> 1                        手工改期标志（原版实测置 1）
      +53 u8    -> 1                        第二个改期标志（原版同时置 1）
      **不动** AF(+28)、reps(+12)、+20、+48 FI；也不追加历史记录。

    QueueElement（提取后的 pending 形态 / 打回待学队列）
      +1        -> 0
      +12 u16   -> 0
      +16 u16   -> 0
      +34 6B    -> 0（EncodeAF(0) = 全 0）
      +40 u32   -> 0
      **不写** repetitions.dat、**不写** workload.dat、不追加历史。

    三个命令都会把元素移到 info\priority.sub 的**队尾**（最低优先级）。

  ══════════════════════════════════════════════════════════════════════════
  三、workload.dat（info\workload.dat，8 字节/天）
  ══════════════════════════════════════════════════════════════════════════
    +0 Word = 该日到期的 Item 数，+2 Word = 该日到期的 Topic 数，+4 u32 恒 0。
    第 d 条记录属于「集合首日 + d 天」，首日 = ElementInfo.dat 第 1 条记录的 +20
    （见 smworkload.CollectionFirstDay）。

    Remember 的写法（本单元的选择，理由见下）：
      到期日 due = Trunc(now) + interval（+20 也就是 now，所以是"今天 + N 天"）
      index = Trunc(due - 首日)，把该 index 那条记录的 items/topics 计数 +1；
      index 超出当前文件长度时**补零追加**（原版实测也是"末尾追加新的一天条目"）。

    ⚠ 未定：REMEMBER_SCHEDULE_QUEUE.md §3.4 里观察到的是 index10 +1，而按上面的
    算法（首日 11/22、now 12/2、interval 5）应该落到 index 15。R1 那轮集合的日期
    统计被启动对话框清过（[Stats] Day 被重置为 1），所以"落到第几条"不可信；
    "每天的形态（16 位 items / 16 位 topics）+ 文件只会在末尾增长"是可信的。
    本单元按「due 那天 +1、不够长就补零」实现，并在 testcommands 里用同一套
    独立复算做断言。Reschedule / QueueElement 不动 workload.dat（任务书口径；
    原版 Reschedule 也动 workload，见 R1 §4.2 —— 这一条本轮不复刻）。

  ══════════════════════════════════════════════════════════════════════════
  四、+40 到底是"最后一行"还是"下一行"
  ══════════════════════════════════════════════════════════════════════════
    用 EXTEST base 的原始字节可以定死：**+40 = 该元素最后一条 RepetitionHistory
    记录的 1-based 行号**（0 = 还没有历史）。
      slot 2 的历史行是 3、4（id=2, rep=0 / rep=1）-> +40 = 4
      slot 3 -> 行 5 -> +40 = 5      slot 7 -> 行 9 -> +40 = 9
      slot 11 -> 行 13 -> +40 = 13
    TOPIC_SCHEDULING_REPORT.md §2.4 的结论与这条逐位一致（"A1 做一次重复后
    slot7 +40 = 9 -> 16，新记录是第 16 行"）。
    REMEMBER_SCHEDULE_QUEUE.md §3.7 说"+40 = 最后一行 + 1 = 下一行"，是因为它的
    表格用了 0-based 行号（少 1）；它的两处增量观察（9->16、16->17）在
    "最后一行"口径下同样成立。本单元按 1-based 最后一行实现，测试里直接与
    "写完之后 RepetitionHistory.dat 的行数"比对。

  ══════════════════════════════════════════════════════════════════════════
  五、本单元刻意不做的事（都写在这里，不静默糊弄）
  ══════════════════════════════════════════════════════════════════════════
    * 不动 AF(+28)：Remember 的 AF 变化在实测环境里是统计噪声（R1 §7），任务书
      也要求不跟；Reschedule 对 Item 完全不动 AF，对 Topic 的 +0.07 是副作用。
    * 不写 +49/+53 以外的"改期次数"类字段，不写 +18，不写 +103 ordinal。
    * 不写 info\intact.dat（R1 说 Remember(已排程) 与 Queue extract 会写它，
      元素被重新排程时删除；语义只到"最近一次进入 pending 的元素号"，本轮不复刻）。
    * 不改 contents.dat / 文本注册表 / HTM —— 这些是 extract 命令（W? 提取类）
      的事，本单元只处理"已存在的元素"上的三命令。
    * Remember(已排程) 的"重置那一步"原版会额外追加一条 history（rep=2）并把旧
      到期日的 workload 计数 -1；任务书规定"先重置再执行上面的 Remember（1 条
      history）"，本单元按任务书实现，所以 history 只 +1 条、workload 只 +1。
    * repetitions.dat / workload.dat / RepetitionHistory.dat 的长度不是记录尺寸的
      整数倍时一律**拒绝操作**（返回 False + 原因），绝不静默截断。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils,
  smcollection, smnumcodec, smsched, smwrite, smpriority, smworkload;

const
  SM_CMD_REMEMBER_MIN   = 1;
  SM_CMD_REMEMBER_MAX   = 1825;    { Remember 对话框的上限（实测） }
  SM_CMD_RESCHED_MAX    = 43800;   { Reschedule 对话框的上限（实测） }

  { 三命令涉及的文件（都在 <root>\info 下） }
  SM_CMD_INFO_DIR  = 'info';
  SM_CMD_ELEM_FILE = 'ElementInfo.dat';
  SM_CMD_REPS_FILE = 'repetitions.dat';
  SM_CMD_WORK_FILE = 'workload.dat';
  SM_CMD_HIST_FILE = 'RepetitionHistory.dat';

  { Remember 追加的那条历史的评分：原版五档里 5 = Great（首轮重复的最高档） }
  SM_CMD_HISTORY_GRADE = 5;

type
  ESMCmdError = class(Exception);

{ ---------- repetitions.dat ---------- }

{ int32 数组，index = 槽位号 - 1，值 = interval + 1。
  文件不存在时返回空数组且 Result = True。
  长度不是 4 的整数倍时返回 False（不截断）——原因只能从 Ex 版本拿到。 }
function ReadRepetitions(AColl: TSMCollection; out AValues: TIntArray): Boolean;

{ 同上，失败时 AMsg 里给出原因（成功时 AMsg = ''）。 }
function ReadRepetitionsEx(AColl: TSMCollection; out AValues: TIntArray;
  out AMsg: string): Boolean;

{ 两阶段写（同名 .smcmdtmp -> 删旧 -> 改名）。空数组是合法的。 }
function WriteRepetitions(AColl: TSMCollection; const AValues: TIntArray): Boolean;
function WriteRepetitionsEx(AColl: TSMCollection; const AValues: TIntArray;
  out AMsg: string): Boolean;

{ 取某个元素的 pending 重复数；越界返回 0。
  注意返回值就是 repetitions.dat 那一项：已排程 = interval+1，pending = 0。 }
function PendingCount(AColl: TSMCollection; ASlot: Integer): Integer;

{ ---------- 三命令 ---------- }

{ Remember：把元素纳入学习（完整排程）。
  已排程的元素会先被重置为 pending 再排程（实测行为）。
  AIntervalDays 就是对话框里输入的天数（1..1825）。 }
function Remember(AColl: TSMCollection; ASlot, AIntervalDays: Integer;
  out AMsg: string): Boolean;

{ Reschedule：只改间隔与排程，不动 AF。
  AIntervalDays 范围 1..43800。 }
function Reschedule(AColl: TSMCollection; ASlot, AIntervalDays: Integer;
  out AMsg: string): Boolean;

{ Queue：把元素标成 pending（进待学队列的候选），不排程。 }
function QueueElement(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;

{ ---------- 辅助 ---------- }

{ 把元素移到 priority.sub 队尾（三个命令都做这件事）。
  * 不在队列里就追加到末尾（原版语义）；
  * 已经在末尾就直接返回 True，不重写文件（字节不变，diff 也就看不到变化）；
  * 只重排那 4 字节数组，不动元素记录。 }
function MoveToQueueTail(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;

implementation

const
  { 两阶段落盘的临时后缀。和 smpriority / smtextreg 的写法保持同一风格，
    但后缀不同，避免两个单元互相踩临时文件。 }
  SMCmdTmpSuffix = '.smcmdtmp';

{ ------------------------------------------------------------------ 小工具 }

function SMCmdInfoPath(AColl: TSMCollection; const AFile: string): string;
begin
  Result := IncludeTrailingPathDelimiter(AColl.Root) + SM_CMD_INFO_DIR +
    PathDelim + AFile;
end;

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; Value: Word); inline;
begin
  D[Off]     := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Move(D[Off], Result, SizeOf(LongInt));
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
begin
  Move(Value, D[Off], SizeOf(LongInt));
end;

procedure PutU32(var D: TBytes; Off: Integer; Value: LongWord); inline;
begin
  Move(Value, D[Off], SizeOf(LongWord));
end;

function GetF64(const D: TBytes; Off: Integer): Double; inline;
begin
  Move(D[Off], Result, SizeOf(Double));
end;

procedure PutF64(var D: TBytes; Off: Integer; Value: Double); inline;
begin
  Move(Value, D[Off], SizeOf(Double));
end;

{ 6 字节实数（Real48，指数在前）的写入；值 0 -> 全 0 六字节 }
procedure PutReal6(var D: TBytes; Off: Integer; AValue: Double);
var
  six: TBytes;
begin
  six := EncodeAF(AValue);
  Move(six[0], D[Off], SM_NUM_SIZE);
end;

function Real6Of(const D: TBytes; Off: Integer): Double;
var
  six: TBytes;
begin
  SetLength(six, SM_NUM_SIZE);
  Move(D[Off], six[0], SM_NUM_SIZE);
  Result := DecodeAF(six);
end;

function ReadWholeFile(const APath: string; out AData: TBytes): Boolean;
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
    finally
      fs.Free;
    end;
    Result := True;
  except
    SetLength(AData, 0);
    Result := False;
  end;
end;

{ 两阶段落盘：先写 <file>.smcmdtmp，成功后再替换原文件。
  中途失败时原文件保持不动（最多留一个临时文件，异常路径会删掉）。 }
function CommitBytes(const APath: string; const AData: TBytes;
  out AErr: string): Boolean;
var
  tmp: string;
  fs: TFileStream;
begin
  Result := False;
  AErr := '';
  tmp := APath + SMCmdTmpSuffix;
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(AData) > 0 then
        fs.WriteBuffer(AData[0], Length(AData));
    finally
      fs.Free;
    end;
    if FileExists(APath) and (not SysUtils.DeleteFile(APath)) then
    begin
      AErr := 'cannot delete the old ' + APath;
      SysUtils.DeleteFile(tmp);
      Exit;
    end;
    if not RenameFile(tmp, APath) then
    begin
      AErr := 'cannot replace ' + APath;
      SysUtils.DeleteFile(tmp);
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AErr := E.Message;
      if FileExists(tmp) then
        SysUtils.DeleteFile(tmp);
    end;
  end;
end;

{ ------------------------------------------------------------ 元素记录访问 }

function ElementCount(const AData: TBytes): Integer; inline;
begin
  Result := Length(AData) div SM_ELEMENT_SIZE;
end;

function ElementBase(ASlot: Integer): Integer; inline;
begin
  Result := (ASlot - 1) * SM_ELEMENT_SIZE;
end;

function ExtractRecord(const AData: TBytes; ASlot: Integer): TBytes;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(AData[ElementBase(ASlot)], Result[0], SM_ELEMENT_SIZE);
end;

function LoadElementTable(AColl: TSMCollection; out AData: TBytes;
  out ACount: Integer; out AMsg: string): Boolean;
var
  p: string;
begin
  Result := False;
  ACount := 0;
  SetLength(AData, 0);
  AMsg := '';
  p := SMCmdInfoPath(AColl, SM_CMD_ELEM_FILE);
  if not FileExists(p) then
  begin
    AMsg := 'info\ElementInfo.dat is missing';
    Exit;
  end;
  if not ReadWholeFile(p, AData) then
  begin
    AMsg := 'cannot read ' + p;
    Exit;
  end;
  if (Length(AData) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    AMsg := Format('info\ElementInfo.dat is %d bytes, not a whole number of ' +
      '%d-byte records', [Length(AData), SM_ELEMENT_SIZE]);
    Exit;
  end;
  ACount := ElementCount(AData);
  Result := True;
end;

{ 槽位号合法 + 不是空槽（titleTextId = -1）+ 状态字节不是 3（已删除）。 }
function CheckLiveSlot(const AData: TBytes; ASlot: Integer;
  out AMsg: string): Boolean;
var
  base, n: Integer;
begin
  Result := False;
  n := ElementCount(AData);
  if (ASlot < 1) or (ASlot > n) then
  begin
    AMsg := Format('slot %d out of range 1..%d', [ASlot, n]);
    Exit;
  end;
  base := ElementBase(ASlot);
  if GetI32(AData, base + EI_TITLE_ID) = -1 then
  begin
    AMsg := Format('slot %d is an empty slot (titleTextId = -1)', [ASlot]);
    Exit;
  end;
  if AData[base + EI_UNKNOWN1] = 3 then
  begin
    AMsg := Format('slot %d is marked deleted (status byte = 3)', [ASlot]);
    Exit;
  end;
  Result := True;
end;

{ 在 CheckLiveSlot 之上再要求元素是 Topic 或 Item：三命令只对学习元素有意义
  （Concept / 根元素 没有 interval/AF 语义，原版也不会对它们弹间隔框）。 }
function CheckLearningSlot(const AData: TBytes; ASlot: Integer;
  out AMsg: string): Boolean;
var
  t: Byte;
begin
  Result := False;
  if not CheckLiveSlot(AData, ASlot, AMsg) then
    Exit;
  t := AData[ElementBase(ASlot) + EI_TYPE];
  if (t <> SM_TYPE_TOPIC) and (t <> SM_TYPE_ITEM) then
  begin
    AMsg := Format('slot %d is not a topic/item (elementType = %d)', [ASlot, t]);
    Exit;
  end;
  Result := True;
end;

{ 把一条新记录写回 ElementInfo.dat（两阶段）。 }
function StoreRecord(AColl: TSMCollection; var AData: TBytes; ASlot: Integer;
  const ARec: TBytes; out AMsg: string): Boolean;
var
  data: TBytes;
begin
  Result := False;
  AMsg := '';
  if Length(ARec) <> SM_ELEMENT_SIZE then
  begin
    AMsg := Format('internal: record is %d bytes, want %d',
      [Length(ARec), SM_ELEMENT_SIZE]);
    Exit;
  end;
  data := Copy(AData, 0, Length(AData));
  Move(ARec[0], data[ElementBase(ASlot)], SM_ELEMENT_SIZE);
  if not CommitBytes(SMCmdInfoPath(AColl, SM_CMD_ELEM_FILE), data, AMsg) then
  begin
    AMsg := 'info\ElementInfo.dat: ' + AMsg;
    Exit;
  end;
  AData := data;
  Result := True;
end;

{ ------------------------------------------------- repetitions.dat 读写 }

function ReadRepetitionsEx(AColl: TSMCollection; out AValues: TIntArray;
  out AMsg: string): Boolean;
var
  p: string;
  data: TBytes;
  i, n: Integer;
begin
  Result := False;
  SetLength(AValues, 0);
  AMsg := '';
  p := SMCmdInfoPath(AColl, SM_CMD_REPS_FILE);
  if not FileExists(p) then
  begin
    { 任务书规定：文件不存在 = 空数组 + 成功（空集合 / 全新集合都会这样） }
    Result := True;
    Exit;
  end;
  if not ReadWholeFile(p, data) then
  begin
    AMsg := 'cannot read ' + p;
    Exit;
  end;
  if (Length(data) mod SizeOf(LongInt)) <> 0 then
  begin
    AMsg := Format('info\repetitions.dat is %d bytes, not a multiple of %d; ' +
      'refusing to truncate it', [Length(data), SizeOf(LongInt)]);
    Exit;
  end;
  n := Length(data) div SizeOf(LongInt);
  SetLength(AValues, n);
  for i := 0 to n - 1 do
    AValues[i] := GetI32(data, i * SizeOf(LongInt));
  Result := True;
end;

function ReadRepetitions(AColl: TSMCollection; out AValues: TIntArray): Boolean;
var
  msg: string;
begin
  Result := ReadRepetitionsEx(AColl, AValues, msg);
end;

function WriteRepetitionsEx(AColl: TSMCollection; const AValues: TIntArray;
  out AMsg: string): Boolean;
var
  data: TBytes;
  i: Integer;
begin
  Result := False;
  AMsg := '';
  SetLength(data, Length(AValues) * SizeOf(LongInt));
  for i := 0 to High(AValues) do
    PutI32(data, i * SizeOf(LongInt), AValues[i]);
  if not CommitBytes(SMCmdInfoPath(AColl, SM_CMD_REPS_FILE), data, AMsg) then
  begin
    AMsg := 'info\repetitions.dat: ' + AMsg;
    Exit;
  end;
  Result := True;
end;

function WriteRepetitions(AColl: TSMCollection;
  const AValues: TIntArray): Boolean;
var
  msg: string;
begin
  Result := WriteRepetitionsEx(AColl, AValues, msg);
end;

function PendingCount(AColl: TSMCollection; ASlot: Integer): Integer;
var
  vals: TIntArray;
begin
  Result := 0;
  if ASlot < 1 then
    Exit;
  if not ReadRepetitions(AColl, vals) then
    Exit;
  if ASlot > Length(vals) then
    Exit;
  Result := vals[ASlot - 1];
end;

{ 把第 ASlot 项设成 AValue 并写盘；数组不够长时补 0 扩到 ASlot 项。
  只动 repetitions.dat，不碰 workload.dat / 元素记录。 }
function StoreRepetitionValue(AColl: TSMCollection; var AValues: TIntArray;
  ASlot, AValue: Integer; out AMsg: string): Boolean;
var
  i, n: Integer;
begin
  Result := False;
  AMsg := '';
  n := Length(AValues);
  if ASlot > n then
  begin
    SetLength(AValues, ASlot);
    for i := n to ASlot - 1 do
      AValues[i] := 0;
  end;
  AValues[ASlot - 1] := AValue;
  Result := WriteRepetitionsEx(AColl, AValues, AMsg);
end;

{ ---------------------------------------------------- workload.dat（8B/天） }

{ 把 ADueDate 那天的 items/topics 计数 +1。文件不存在时按空文件处理；
  天数不够时补零追加（原版 workload.dat 只在末尾增长）。 }
function BumpWorkloadDue(AColl: TSMCollection; ADueDate: TDateTime;
  AIsItem: Boolean; out AMsg: string): Boolean;
var
  p: string;
  data: TBytes;
  first, dueDay: TDateTime;
  idx, need, oldLen, off, v: Integer;
begin
  Result := False;
  AMsg := '';
  p := SMCmdInfoPath(AColl, SM_CMD_WORK_FILE);
  SetLength(data, 0);
  if FileExists(p) then
  begin
    if not ReadWholeFile(p, data) then
    begin
      AMsg := 'cannot read ' + p;
      Exit;
    end;
    if (Length(data) mod SM_WORKLOAD_DAY_SIZE) <> 0 then
    begin
      AMsg := Format('info\workload.dat is %d bytes, not a multiple of %d; ' +
        'refusing to touch it', [Length(data), SM_WORKLOAD_DAY_SIZE]);
      Exit;
    end;
  end;

  { 第 0 条记录 = 集合首日；首日读不到时退化成"今天"，此时 index = interval }
  first := CollectionFirstDay(AColl);
  if first <= 0 then
    first := Int(Now);
  dueDay := Int(ADueDate);
  idx := Trunc(dueDay - Int(first));
  if idx < 0 then
  begin
    AMsg := Format('due date %s is before the collection first day %s; ' +
      'workload.dat not touched',
      [FormatDateTime('yyyy-mm-dd', dueDay), FormatDateTime('yyyy-mm-dd', Int(first))]);
    Exit;
  end;

  need := (idx + 1) * SM_WORKLOAD_DAY_SIZE;
  if Length(data) < need then
  begin
    oldLen := Length(data);
    SetLength(data, need);
    FillChar(data[oldLen], need - oldLen, 0);
  end;

  if AIsItem then
    off := idx * SM_WORKLOAD_DAY_SIZE
  else
    off := idx * SM_WORKLOAD_DAY_SIZE + 2;
  v := GetU16(data, off);
  if v < 65535 then
    Inc(v);
  PutU16(data, off, Word(v));

  if not CommitBytes(p, data, AMsg) then
  begin
    AMsg := 'info\workload.dat: ' + AMsg;
    Exit;
  end;
  Result := True;
end;

{ ------------------------------------------- RepetitionHistory.dat（39B/条） }

{ 追加一条历史记录，返回它写进去的 1-based 行号（= 写完后的行数）。
  以"最后一条记录"为模板，只改 id / 第几次 / 时间 / 评分；
  模板里没解出来的字节（+18..+23 的 Real48 快照、+31..+38）原样保留。 }
function AppendHistory(AColl: TSMCollection; ASlot, ARep, AGrade: Integer;
  AWhen: TDateTime; out ARowNo: LongWord; out AMsg: string): Boolean;
var
  p: string;
  data, tmpl, rec: TBytes;
  n: Integer;
begin
  Result := False;
  ARowNo := 0;
  AMsg := '';
  p := SMCmdInfoPath(AColl, SM_CMD_HIST_FILE);
  SetLength(data, 0);
  if FileExists(p) then
  begin
    if not ReadWholeFile(p, data) then
    begin
      AMsg := 'cannot read ' + p;
      Exit;
    end;
    if (Length(data) mod SM_HISTORY_SIZE) <> 0 then
    begin
      AMsg := Format('info\RepetitionHistory.dat is %d bytes, not a whole ' +
        'number of %d-byte records; refusing to append',
        [Length(data), SM_HISTORY_SIZE]);
      Exit;
    end;
  end;

  n := Length(data) div SM_HISTORY_SIZE;
  if n > 0 then
    tmpl := Copy(data, (n - 1) * SM_HISTORY_SIZE, SM_HISTORY_SIZE)
  else
  begin
    { 没有任何历史可当模板：给一个最小可用形态。
      +8 = 1（正常记录标记）、+25 = 0xffff、+38 = 0xff 都是实测里所有正常
      记录共同的字节，其余留 0 而不是去猜。 }
    SetLength(tmpl, SM_HISTORY_SIZE);
    FillChar(tmpl[0], SM_HISTORY_SIZE, 0);
    PutU16(tmpl, SM_HISTORY_MARK8, 1);
    PutU16(tmpl, SM_HISTORY_NEWIV, $FFFF);
    tmpl[SM_HISTORY_SIZE - 1] := $FF;
  end;

  rec := BuildHistoryRecord(tmpl, ASlot, ARep, AWhen, AGrade);
  ARowNo := LongWord(n + 1);

  SetLength(data, (n + 1) * SM_HISTORY_SIZE);
  Move(rec[0], data[n * SM_HISTORY_SIZE], SM_HISTORY_SIZE);
  if not CommitBytes(p, data, AMsg) then
  begin
    AMsg := 'info\RepetitionHistory.dat: ' + AMsg;
    Exit;
  end;
  Result := True;
end;

{ ------------------------------------------------------- 记录构造（纯计算） }

{ QueueElement / Remember 第一步：pending 形态。
  只改 +1 / +12 / +16 / +34 / +40，其余字节原样保留。 }
function PendingRecordBytes(const ARec: TBytes): TBytes;
begin
  Result := Copy(ARec, 0, Length(ARec));
  Result[EI_UNKNOWN1] := 0;                          { +1  状态：pending }
  PutU16(Result, SM_REPS_OFFSET, 0);                 { +12 reps }
  PutU16(Result, SM_INTERVAL_INT_OFFSET, 0);         { +16 interval }
  FillChar(Result[SM_RATIO_OFFSET], SM_NUM_SIZE, 0); { +34 ratio = 0.0 }
  PutU32(Result, SM_HISTORY_INDEX_OFFSET, 0);        { +40 历史行号 = 0 }
end;

{ Remember 第二步：完整排程。
  +1=1、reps=1、interval=N、+20=now、ratio=N、+40=新历史行号。
  AF / FI / +18 / +44 / +49 / +53 一律不动。 }
function ScheduledRecordBytes(const ARec: TBytes; AWhen: TDateTime;
  AIntervalDays: Integer; AHistoryRow: LongWord): TBytes;
begin
  { 已排程的元素先落回 pending 形态（实测行为），再往上写排程字段 }
  Result := PendingRecordBytes(ARec);
  Result[EI_UNKNOWN1] := 1;                          { +1  状态：已排程 }
  PutU16(Result, SM_REPS_OFFSET, 1);                 { +12 reps = 1 }
  PutU16(Result, SM_INTERVAL_INT_OFFSET, Word(AIntervalDays));
  PutF64(Result, SM_CREATED_OFFSET, AWhen);          { +20 = now }
  { +34 = 本次间隔 / 上次间隔。首次重复把 old 视为 1，所以 ratio = N。 }
  PutReal6(Result, SM_RATIO_OFFSET, AIntervalDays);
  PutU32(Result, SM_HISTORY_INDEX_OFFSET, AHistoryRow); { +40 }
end;

{ Reschedule：只改 interval / ratio 与两个手工改期标志。 }
function RescheduledRecordBytes(const ARec: TBytes;
  AIntervalDays: Integer): TBytes;
begin
  Result := Copy(ARec, 0, Length(ARec));
  PutU16(Result, SM_INTERVAL_INT_OFFSET, Word(AIntervalDays));
  PutReal6(Result, SM_RATIO_OFFSET, AIntervalDays);
  Result[SM_FLAG_RESCHED_OFFSET] := 1;               { +49 手工改期标志 }
  Result[SM_FLAG53_OFFSET]       := 1;               { +53 同批出现的第二个标志 }
end;

{ ------------------------------------------------------------ 三命令本体 }

function MoveToQueueTail(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;
var
  elem: TBytes;
  ids, newIds: TIntArray;
  count, n, i, at, t: Integer;
  err: string;
begin
  Result := False;
  AMsg := '';
  try
    if not LoadElementTable(AColl, elem, count, AMsg) then
    begin
      AMsg := 'MoveToQueueTail: ' + AMsg;
      Exit;
    end;
    if not CheckLiveSlot(elem, ASlot, AMsg) then
    begin
      AMsg := 'MoveToQueueTail: ' + AMsg;
      Exit;
    end;
    if not SMPReadQueue(AColl, ids) then
    begin
      AMsg := 'MoveToQueueTail: info\priority.sub is missing or unreadable; ' +
        Format('element #%d not moved', [ASlot]);
      Exit;
    end;
    n := Length(ids);
    at := SMPQueuePositionOf(ids, ASlot);
    if (n > 0) and (at = n) then
    begin
      { 已经在末尾：不重写文件（字节不变，整树 diff 也就看不到变化） }
      AMsg := Format('element #%d is already the last entry of the %d-element ' +
        'priority queue; info\priority.sub left untouched', [ASlot, n]);
      Result := True;
      Exit;
    end;
    if at = 0 then
    begin
      { 不在队列里：追加到末尾（原版语义） }
      SetLength(newIds, n + 1);
      for i := 0 to n - 1 do
        newIds[i] := ids[i];
      newIds[n] := ASlot;
    end
    else
    begin
      { 其余元素保持原相对顺序，把 ASlot 放到最后 }
      SetLength(newIds, n);
      t := 0;
      for i := 0 to n - 1 do
        if ids[i] <> ASlot then
        begin
          newIds[t] := ids[i];
          Inc(t);
        end;
      newIds[n - 1] := ASlot;
    end;
    if not SMPWriteQueue(AColl, newIds, err) then
    begin
      AMsg := 'MoveToQueueTail: ' + err;
      Exit;
    end;
    if at = 0 then
      AMsg := Format('element #%d was not in info\priority.sub; appended at the ' +
        'tail (%d -> %d entries)', [ASlot, n, n + 1])
    else
      AMsg := Format('element #%d moved from position %d to the tail of the ' +
        '%d-entry priority queue', [ASlot, at, n]);
    Result := True;
  except
    on E: Exception do
    begin
      AMsg := 'MoveToQueueTail: ' + E.Message;
      Result := False;
    end;
  end;
end;

function Remember(AColl: TSMCollection; ASlot, AIntervalDays: Integer;
  out AMsg: string): Boolean;
var
  elem: TBytes;
  vals: TIntArray;
  ids: TIntArray;
  rec, newRec: TBytes;
  count: Integer;
  when, due: TDateTime;
  row: LongWord;
  isItem: Boolean;
begin
  Result := False;
  AMsg := '';
  try
    { ---- 1. 前置校验：全部通过之前不写任何文件 ---- }
    if (AIntervalDays < SM_CMD_REMEMBER_MIN) or
       (AIntervalDays > SM_CMD_REMEMBER_MAX) then
    begin
      AMsg := Format('Remember: interval %d is outside the original dialog ' +
        'range [%d..%d]; nothing written',
        [AIntervalDays, SM_CMD_REMEMBER_MIN, SM_CMD_REMEMBER_MAX]);
      Exit;
    end;
    if not LoadElementTable(AColl, elem, count, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;
    if not CheckLearningSlot(elem, ASlot, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;
    if not ReadRepetitionsEx(AColl, vals, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;
    if not SMPReadQueue(AColl, ids) then
    begin
      AMsg := 'Remember: info\priority.sub is missing or unreadable; ' +
        'nothing written';
      Exit;
    end;

    rec := ExtractRecord(elem, ASlot);
    isItem := rec[EI_TYPE] = SM_TYPE_ITEM;
    when := Now;

    { ---- 2. 先追加历史：+40 要指向这一行，先落盘才不会留悬空指针 ---- }
    if not AppendHistory(AColl, ASlot, 1, SM_CMD_HISTORY_GRADE, when, row, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;

    { ---- 3. 元素记录：已排程的先重置为 pending，再写排程字段 ---- }
    newRec := ScheduledRecordBytes(rec, when, AIntervalDays, row);
    if not StoreRecord(AColl, elem, ASlot, newRec, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;

    { ---- 4. repetitions.dat[slot] = interval + 1 ---- }
    if not StoreRepetitionValue(AColl, vals, ASlot, AIntervalDays + 1, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;

    { ---- 5. workload.dat：到期日（今天 + N 天）计数 +1 ---- }
    due := IncDay(Int(when), AIntervalDays);
    if not BumpWorkloadDue(AColl, due, isItem, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;

    { ---- 6. priority.sub：排到队尾 ---- }
    if not MoveToQueueTail(AColl, ASlot, AMsg) then
    begin
      AMsg := 'Remember: ' + AMsg;
      Exit;
    end;

    AMsg := Format('Remember(#%d, %d d): +1=1 reps=1 interval=%d ratio=%d ' +
      '+20=now +40=%d; repetitions.dat[%d]=%d; history row %d added; ' +
      'workload %s +1; priority tail',
      [ASlot, AIntervalDays, AIntervalDays, AIntervalDays, row, ASlot,
       AIntervalDays + 1, row, FormatDateTime('yyyy-mm-dd', due)]);
    Result := True;
  except
    on E: Exception do
    begin
      AMsg := 'Remember: ' + E.Message;
      Result := False;
    end;
  end;
end;

function Reschedule(AColl: TSMCollection; ASlot, AIntervalDays: Integer;
  out AMsg: string): Boolean;
var
  elem: TBytes;
  vals: TIntArray;
  ids: TIntArray;
  rec, newRec: TBytes;
  count: Integer;
begin
  Result := False;
  AMsg := '';
  try
    { ---- 1. 前置校验 ---- }
    if (AIntervalDays < 1) or (AIntervalDays > SM_CMD_RESCHED_MAX) then
    begin
      AMsg := Format('Reschedule: interval %d is outside the original dialog ' +
        'range [1..%d]; nothing written', [AIntervalDays, SM_CMD_RESCHED_MAX]);
      Exit;
    end;
    if not LoadElementTable(AColl, elem, count, AMsg) then
    begin
      AMsg := 'Reschedule: ' + AMsg;
      Exit;
    end;
    if not CheckLearningSlot(elem, ASlot, AMsg) then
    begin
      AMsg := 'Reschedule: ' + AMsg;
      Exit;
    end;
    if not ReadRepetitionsEx(AColl, vals, AMsg) then
    begin
      AMsg := 'Reschedule: ' + AMsg;
      Exit;
    end;
    if not SMPReadQueue(AColl, ids) then
    begin
      AMsg := 'Reschedule: info\priority.sub is missing or unreadable; ' +
        'nothing written';
      Exit;
    end;

    rec := ExtractRecord(elem, ASlot);
    newRec := RescheduledRecordBytes(rec, AIntervalDays);

    { ---- 2. 元素记录（AF / reps / +20 / FI 都不动） ---- }
    if not StoreRecord(AColl, elem, ASlot, newRec, AMsg) then
    begin
      AMsg := 'Reschedule: ' + AMsg;
      Exit;
    end;

    { ---- 3. repetitions.dat[slot] = interval + 1 ---- }
    if not StoreRepetitionValue(AColl, vals, ASlot, AIntervalDays + 1, AMsg) then
    begin
      AMsg := 'Reschedule: ' + AMsg;
      Exit;
    end;

    { ---- 4. priority.sub：排到队尾 ---- }
    if not MoveToQueueTail(AColl, ASlot, AMsg) then
    begin
      AMsg := 'Reschedule: ' + AMsg;
      Exit;
    end;

    AMsg := Format('Reschedule(#%d, %d d): interval=%d ratio=%d +49=1 +53=1; ' +
      'repetitions.dat[%d]=%d; AF/reps/+20 untouched; priority tail',
      [ASlot, AIntervalDays, AIntervalDays, AIntervalDays, ASlot,
       AIntervalDays + 1]);
    Result := True;
  except
    on E: Exception do
    begin
      AMsg := 'Reschedule: ' + E.Message;
      Result := False;
    end;
  end;
end;

function QueueElement(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;
var
  elem: TBytes;
  ids: TIntArray;
  rec, newRec: TBytes;
  count: Integer;
begin
  Result := False;
  AMsg := '';
  try
    { ---- 1. 前置校验 ---- }
    if not LoadElementTable(AColl, elem, count, AMsg) then
    begin
      AMsg := 'QueueElement: ' + AMsg;
      Exit;
    end;
    if not CheckLearningSlot(elem, ASlot, AMsg) then
    begin
      AMsg := 'QueueElement: ' + AMsg;
      Exit;
    end;
    if not SMPReadQueue(AColl, ids) then
    begin
      AMsg := 'QueueElement: info\priority.sub is missing or unreadable; ' +
        'nothing written';
      Exit;
    end;

    { ---- 2. 元素记录：pending 形态，+40 = 0 ---- }
    rec := ExtractRecord(elem, ASlot);
    newRec := PendingRecordBytes(rec);
    if not StoreRecord(AColl, elem, ASlot, newRec, AMsg) then
    begin
      AMsg := 'QueueElement: ' + AMsg;
      Exit;
    end;

    { ---- 3. repetitions.dat / workload.dat 一律不写 ---- }

    { ---- 4. priority.sub：排到队尾 ---- }
    if not MoveToQueueTail(AColl, ASlot, AMsg) then
    begin
      AMsg := 'QueueElement: ' + AMsg;
      Exit;
    end;

    AMsg := Format('QueueElement(#%d): +1=0 reps=0 interval=0 ratio=0 +40=0; ' +
      'repetitions.dat and workload.dat untouched; priority tail', [ASlot]);
    Result := True;
  except
    on E: Exception do
    begin
      AMsg := 'QueueElement: ' + E.Message;
      Result := False;
    end;
  end;
end;

end.
