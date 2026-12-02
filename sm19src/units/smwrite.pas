unit smwrite;
{ 元素记录（info\ElementInfo.dat）与 contents 树（info\contents.dat）的写入。

  这是 units\smcollection.pas 的写侧对应物：smcollection 只读，本单元负责
  开辟空槽、以模板记录为底稿生成新元素、把记录写进指定槽位，以及维护
  contents 树的双向链和 DescendantCount。不修改任何现有单元。

  ── info\ElementInfo.dat：118 字节/条 ──────────────────────────────
    +0    Byte     elementType     0=Topic 1=Item 4=Concept
    +1    Byte     unknownbyte1    子元素恒 1（根为 2）
    +2    LongInt  titleTextId     -1 = 空槽（元素已删除 / 从未使用）
    +6    LongInt  componPos       -1 = 无组件
    +10   LongInt  unknownId       Topic 常见 0x00010059，Item 常见 0x00010070
    +14   LongInt  unknown3
    +18   LongInt  unknown4
    +22   LongInt  unknown5
    +26   2 字节   （未命名，实测 0x7D 0x26 之类的时间戳片段）
    +28   6 字节   AF             编码见 smnumcodec（Real48，指数在前）
    +34   6 字节   同编码，语义未定（实测 1.0 / 0.0），照抄模板
    +40   u32      **最后一条** RepetitionHistory 记录的 1-based 行号（0 = 无历史）。
                  不是元素 ID / 创建序号。
                  实测 EXTEST slot2..11 = 4..13，正是各自历史里的「最后一行」
                  （slot2 的历史行是 3、4）；重复一次后 9 -> 16（追加了新记录）。
    +44   i32      **ReferenceNo**（引用编号；0 = 没有引用）。
                  2026-12-02 由 R3-C 解开（R3_REFERENCES_FORMAT.md）：
                    · 建引用时元素记录 +44 从 0 -> 1（新建元素 -> 2）
                    · 删引用 -> 0
                    · 静态侧印证：GetReferenceNo@0x00a6a028 / SetReferenceNo@0x00a68b7c
                      都是先 GetElementRecord 再读写 buf+0x2C（= 44）
                  SMA 的「+42/+46 两个 int」边界是错的。
                  引用本体不在元素记录里，而是 registry/Reference.* 四件套
                  + registry/reference.dat（32B/引用，7 个 Text id）。
    +48   u32      Forgetting index（默认 10；原版 GUI 改 FI 后整条记录只有这个 u32 变）
    +52   u32      恒 0
    +56   5 字节   恒 0
    +61   LongInt  templateId
    +65   LongInt  conceptId
    +73   i32      **LinkNo**（元素链接编号；0 = 没有链接，N = registry/Link.mem 第 N 号成员）
                   2026-12-02 由 R12-L 解开（R12_LINKS_REPORT.md）：
                     · 静态：Ghidra GetLinkNo 读 buf+0x49（= 73）
                     · 实测：Create link 后 +73 从 0 变 N；Unlink 后回 0
                     · 原版交叉验证：我们写 7<->8 的链接，原版
                       Concepts -> List links 弹出 "Subset elements (2 elements)"，
                       两行正是 7 和 8；原版干净关闭后那 5 个文件 SHA-256 全不变
                   链接本体不在正文 <A> 里，而是 registry/Link.{mem,rtx,lst,ptr}
                   （Link.mem 的 +26 是 ownerElement）。
                   另注：Link / Reference 族的活记录 linkType 就是 0，
                   墓碑标志是 rtxOffset=0 —— 判活别用 linkType，
                   用 smregistryops.RegIsLiveMember(..., True)。
    +103  6 字节   ordinal        编码见 smnumcodec（+103..+108）
    +109  9 字节   尾部未解字段

  写回策略：以整条 118 字节原始记录为底稿，只覆盖"已知且确定"的字段：
    elementType、unknownbyte1、titleTextId、componPos、AF、ordinal。
  其余（unknownId / +14 / +18 / +22 / +34 / templateId / conceptId / 尾部）
  一律原样保留——不猜的字段不写。

  ── info\contents.dat：37 字节/条，一行 = 一个元素槽位（1-based）────
    +0   Byte     flags           实测：根/普通元素 0，空槽残留 1
    +1   Word     parent           0 = 根
    +5   Word     firstChild       0 = 无子元素
    +9   Word     lastChild
    +13  Word     prevSibling
    +17  Word     nextSibling
    +21  Word     DescendantCount  子孙总数（不是直接子数）；已实测：
                                   EXTEST_base 根只有 1 个直接子，count=1；
                                   插一层后根 count=2
    +23  Word     未解（实测 0）
    +25  Word     ChildCount       直接子元素个数（不是子孙总数）
                                   实测：EXTEST_base root=1；EXTEST root=2，
                                   其 slot2/slot7 各=4，其余元素 0。
                                   不维护它，原版 Contents 树不给主题画展开框，
                                   新元素在界面上完全看不到。
    +27  10 字节  未解字段

  ── 与 Python 侧的关系 ────────────────────────────────────────────
  tools\smwrite.py 的 new_element_record / find_free_slot / attach_child /
  recount_subtrees 是行为基准；本单元把它们做成可独立验证的整数运算，
  并额外提供 VerifyContents（Python 侧没有对应的自检，只能靠 sm_nav.py 目视）。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, smcollection, smnumcodec;

const
  { 记录尺寸 }
  SM_ELEMENT_SIZE = 118;
  SM_CONTENT_SIZE = 37;

  { ElementInfo.dat 字段偏移 }
  EI_TYPE       = 0;
  EI_UNKNOWN1   = 1;    { 状态字节：0 = pending / 1 = 已排程 / 3 = 空槽
                          （2026-12-02 由 REMEMBER_SCHEDULE_QUEUE.md 实测；
                           Remember / Queue extract 都会写它） }
  EI_TITLE_ID   = 2;
  EI_COMPON_POS = 6;
  EI_UNKNOWN_ID = 10;
  EI_UNKNOWN3   = 14;
  EI_UNKNOWN4   = 18;
  EI_UNKNOWN5   = 22;
  EI_AF         = SM_AF_OFFSET;        { 28 }
  EI_AF2        = SM_AF2_OFFSET;       { 34，同编码、语义未定、保留原值 }
  EI_TEMPLATE   = 61;
  EI_CONCEPT    = 65;
  EI_ORDINAL    = SM_ORDINAL_OFFSET;   { 103 }
  EI_ORDINAL_LEN = SM_NUM_SIZE;        { 6，+103..+108 }

  { 元素类型 }
  SM_TYPE_TOPIC   = 0;
  SM_TYPE_ITEM    = 1;
  SM_TYPE_CONCEPT = 4;

  { 空槽标记 }
  SM_FREE_TITLE_ID = -1;
  SM_NO_COMPON     = -1;

  { contents.dat 字段偏移 }
  CT_FLAGS  = 0;
  CT_PARENT = 1;
  CT_FIRST  = 5;
  CT_LAST   = 9;
  CT_PREV   = 13;
  CT_NEXT   = 17;
  CT_DESC   = 21;
  CT_CHILD_COUNT = 25;   { 直接子元素个数（Word）}

type
  ESMWriteError = class(Exception);

  TSMNewElementSpec = record
    ElementType: Byte;
    TitleId: LongInt;
    ComponPos: LongInt;
    AF: Double;          { 0 = 用类型默认值（Topic/Concept 1.2，Item 3.92） }
    Ordinal: Double;     { -1 = 自动分配 10000 + 活元素数 + 1（原版规则） }
  end;

{ 找第一个空槽（titleTextId = -1）。没有空槽返回 0。 }
function FindFreeSlot(const Info: TBytes): Integer;

{ 空槽数量（titleTextId = -1 的记录数）。Info 不是 118 的整数倍时只数整条。 }
function CountFreeSlots(const Info: TBytes): Integer;

{ 当前活元素数量（titleTextId <> -1）。Info 不是 118 的整数倍时只数整条。 }
function LiveElementCount(const Info: TBytes): Integer;

{ ★ 内容创建路径专用：返回「把 Slot 并进 priority.sub，并修好队列缺口」之后的
  新 priority.sub 字节（int32 数组）。

  为什么需要（研究任务 C2 的 P1 + P6）：
    导入 / 摘录 / 挖空建出的元素以前**从不进 priority.sub**，
    于是新元素永远不出现在阅读队列里（实测 22 个活元素 / 队列只有 18 条）。
    而 smpriority.SMPWriteQueue 的成员护栏要求队列是全部活元素的排列，
    缺口会让所有队列写入（MoveToQueueTail / Done 挪队尾 / 优先级调整）
    **全部被拒绝**，集合无法自愈。

  这个函数做的事正是原版维护命令「Reset FI vs priority record」在做的事：
    1. 丢掉 AQueue 里已经不是活元素的 id
    2. 保留其余原顺序
    3. Slot 优先补到队尾，再按槽位升序补其余缺失的活元素

  AQueue 为空（文件不存在）时等价于「按槽位升序建一条完整队列」。
  纯字节运算，不做 IO，调用方把它塞进自己的两阶段提交里。 }
function QueueAfterAddingSlot(const AInfo, AQueue: TBytes; Slot: Integer): TBytes;

{ 当前活元素（titleTextId <> -1）里最大的 ordinal。空集合返回 0。 }

function MaxOrdinal(const Info: TBytes): Double;

{ 原版给新建元素的 ordinal 基数。
  2026-12-01 实测纠正（ORDINAL_MECHANISM.md 第 3 节）：
    原版 = 10000 + 当前活元素数，**不是** MaxOrdinal + 1。
    11 个活元素时新建元素拿到 10011（我们之前算成 11）。
    全新集合首建 = 10001，与这个规则自洽（0 个活元素 -> 10000？实测是 10001，
    说明基数上再加 1；下面 AutoOrdinal 统一按 10000 + 活元素数 + 1 实现，
    并在注释里标清这是从「11 个活元素 -> 10011」反推的）。 }
const
  SM_ORDINAL_AUTO_BASE = 10000.0;

{ 以模板记录为底稿，写入新元素的已知字段。
  AF 传 0 时按类型取默认（Topic/Concept 1.2，Item 3.92）；
  Ordinal 传负数时——两参数版本没有 Info 可看，只能取 1.0；
  需要"10000 + 活元素数 + 1"语义时用下面带 Info 的重载。 }
function NewElementRecord(const Template: TBytes;
  const Spec: TSMNewElementSpec): TBytes; overload;

{ 同上，但把整个 ElementInfo 缓冲区一并传入，Ordinal 传负数时自动取
  SM_ORDINAL_AUTO_BASE + LiveElementCount(Info) + 1（原版规则）。 }
function NewElementRecord(const Info, Template: TBytes;
  const Spec: TSMNewElementSpec): TBytes; overload;

{ 把一条 118 字节记录写到指定槽位（1-based）。槽位超出当前长度时自动扩展，
  新扩出来的中间槽位一律标成空槽（titleTextId=-1、componPos=-1）。 }
procedure PutElementRecord(var Info: TBytes; Slot: Integer; const Rec: TBytes);

{ 在 contents 树里把 NewSlot 作为 ParentSlot 的最后一个子元素插入。
  会同时维护 Parent 的 FirstChild/LastChild、NewSlot 的 PrevSibling/NextSibling、
  以及 Parent 和它所有祖先的 DescendantCount（+1）。 }
procedure InsertAsLastChild(var Conts: TBytes; ParentSlot, NewSlot: Integer);

{ 校验 contents 是否自洽：父子互指、兄弟链完整、DescendantCount 正确。
  Detail 里是 ASCII 明细（首行是统计）。

  SkipDeadRows = False（默认）：严格按活元素校验。原版删掉元素后留在 contents.dat 里的
    死行（flags <> 0，parent 还指着旧父元素、但早就不在子链里——EXTEST 的 slot12/13 就是）
    会被当成"有 parent 却不在父链里"，报 orphan 错。这是本单元一直以来的行为，
    tools\testwrite.pas 第 4 步就是拿它来验证"插入前必须先报错"，所以默认不动。
  SkipDeadRows = True：把这些死行只统计、不检查父链归属（仍然要求它们没有子元素、
    计数为 0）。要校验"原版删过元素的集合"时用它。 }
function VerifyContents(const Conts: TBytes; out Detail: TStringList;
  SkipDeadRows: Boolean = False): Boolean;

{ ---- 以下是给上层单元（smelementops 等）复用的 contents 工具 ---- }

{ contents 行数（字节数 / 37）。 }
function ContentsRows(const Conts: TBytes): Integer;

{ 把 Conts 扩到至少 Needed 行，新增行清 0。 }
procedure EnsureContentsRows(var Conts: TBytes; Needed: Integer);

{ 按行号（1-based）+ 字段偏移读/写 Word 字段。
  字段偏移用本单元的 CT_* 常量（CT_PARENT / CT_FIRST / ... / CT_CHILD_COUNT）。 }
function ContentsWord(const Conts: TBytes; Row, Field: Integer): Word;
procedure SetContentsWord(var Conts: TBytes; Row, Field: Integer; Value: Word);

{ 行是否死行（flags <> 0）。原版用 1 标记已删除 / 空槽残留。 }
function IsDeadRow(const Conts: TBytes; Row: Integer): Boolean;

{ 把 NewSlot 从它当前的父链上摘下来（如果挂着），再挂成 ParentSlot 的 AfterSlot
  之后的下一个兄弟；AfterSlot = 0 表示挂成第一个子元素。
  会同时维护两端的 first/last/prev/next、ParentSlot 的直接子数（+25）
  与 ParentSlot 及所有祖先的子孙总数（+21）。 }
procedure InsertAfterSibling(var Conts: TBytes; ParentSlot, AfterSlot, NewSlot: Integer);

{ 把一行标成死行：flags := 1，first/last/prev/next/DescendantCount/ChildCount 清 0。
  KeepParent = True 时保留 parent（= 原版行为：EXTEST 的 slot12/13 都还写着 parent=7）；
  False 时 parent 也清 0（smelementops.DeleteElement 的默认：树里只留一个根，
  VerifyContents 也就不会把死行算成第二个根）。 }
procedure MarkRowDead(var Conts: TBytes; Row: Integer; KeepParent: Boolean);

{ 把 Row 从它当前的父节点子链上摘下来（若确实挂着）：修好两端 first/last/prev/next，
  旧父元素直接子数 -1，旧祖先链子孙总数各 -1。 }
procedure DetachRow(var Conts: TBytes; Row, Rows: Integer);

{ 从 StartRow 起沿 parent 链往上（含 StartRow 自己），每行 DescendantCount 加 Delta。 }
procedure BumpAncestors(var Conts: TBytes; StartRow, Delta, Rows: Integer);

implementation

type
  TBoolArray = array of Boolean;

{ ------------------------------------------------------------------ 小工具 }

function GetU16(const D: TBytes; Off: Integer): Word;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutU16(var D: TBytes; Off: Integer; Value: Word);
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

{ 用 Move 而不是移位拼接：不受符号位影响，也不依赖字节序推断 }
function GetI32(const D: TBytes; Off: Integer): LongInt;
begin
  Move(D[Off], Result, SizeOf(LongInt));
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt);
begin
  Move(Value, D[Off], SizeOf(LongInt));
end;

{ 从 Info 里切出第 Slot 条记录（1-based），返回 118 字节副本 }
function ElementSlice(const Info: TBytes; Slot: Integer): TBytes;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(Info[(Slot - 1) * SM_ELEMENT_SIZE], Result[0], SM_ELEMENT_SIZE);
end;

{ 从 D 的 Off 处切出 6 字节（AF / ordinal 字段），给 smnumcodec 用 }
function NumSlice(const D: TBytes; Off: Integer): TBytes;
begin
  SetLength(Result, SM_NUM_SIZE);
  Move(D[Off], Result[0], SM_NUM_SIZE);
end;

{ 把 Info 扩到至少 Needed 条记录，新增部分清 0 并标成空槽 }
procedure EnsureElementRows(var Info: TBytes; Needed: Integer);
var
  oldLen, newLen, firstNew, r: Integer;
begin
  if (Length(Info) mod SM_ELEMENT_SIZE) <> 0 then
    raise ESMWriteError.CreateFmt(
      'ElementInfo buffer is %d bytes, not a whole number of %d-byte records',
      [Length(Info), SM_ELEMENT_SIZE]);
  newLen := Needed * SM_ELEMENT_SIZE;
  if Length(Info) >= newLen then
    Exit;
  oldLen := Length(Info);
  SetLength(Info, newLen);
  FillChar(Info[oldLen], newLen - oldLen, 0);
  firstNew := oldLen div SM_ELEMENT_SIZE;
  for r := firstNew to Needed - 1 do
  begin
    PutI32(Info, r * SM_ELEMENT_SIZE + EI_TITLE_ID, SM_FREE_TITLE_ID);
    PutI32(Info, r * SM_ELEMENT_SIZE + EI_COMPON_POS, SM_NO_COMPON);
  end;
end;

{ 把 Conts 扩到至少 Needed 条记录，新增部分清 0 }
procedure EnsureContentRows(var Conts: TBytes; Needed: Integer);
var
  oldLen, newLen: Integer;
begin
  if (Length(Conts) mod SM_CONTENT_SIZE) <> 0 then
    raise ESMWriteError.CreateFmt(
      'contents buffer is %d bytes, not a whole number of %d-byte records',
      [Length(Conts), SM_CONTENT_SIZE]);
  newLen := Needed * SM_CONTENT_SIZE;
  if Length(Conts) >= newLen then
    Exit;
  oldLen := Length(Conts);
  SetLength(Conts, newLen);
  FillChar(Conts[oldLen], newLen - oldLen, 0);
end;

{ ------------------------------------------------------------------ 元素表 }

function FindFreeSlot(const Info: TBytes): Integer;
var
  n, i: Integer;
begin
  Result := 0;
  n := Length(Info) div SM_ELEMENT_SIZE;
  for i := 1 to n do
    if GetI32(Info, (i - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID) = SM_FREE_TITLE_ID then
      Exit(i);
end;

function CountFreeSlots(const Info: TBytes): Integer;
var
  n, i: Integer;
begin
  Result := 0;
  n := Length(Info) div SM_ELEMENT_SIZE;
  for i := 1 to n do
    if GetI32(Info, (i - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID) = SM_FREE_TITLE_ID then
      Inc(Result);
end;

function LiveElementCount(const Info: TBytes): Integer;
var
  n, i, off: Integer;
begin
  Result := 0;
  n := Length(Info) div SM_ELEMENT_SIZE;
  for i := 1 to n do
  begin
    off := (i - 1) * SM_ELEMENT_SIZE;
    if GetI32(Info, off + EI_TITLE_ID) <> SM_FREE_TITLE_ID then
      Inc(Result);
  end;
end;

{ 见接口处的说明 } 
function QueueAfterAddingSlot(const AInfo, AQueue: TBytes; Slot: Integer): TBytes;
var
  nLive, nQ, nOut, i, k, off: Integer;
  isLive, present: array of Boolean;
  ids: array of LongInt;
begin
  SetLength(Result, 0);
  nLive := Length(AInfo) div SM_ELEMENT_SIZE;
  if nLive = 0 then
    Exit;

  SetLength(isLive, nLive + 2);
  for i := 1 to nLive do
  begin
    off := (i - 1) * SM_ELEMENT_SIZE;
    if GetI32(AInfo, off + EI_TITLE_ID) <> SM_FREE_TITLE_ID then
      isLive[i] := True;
  end;

  SetLength(present, nLive + 2);
  SetLength(ids, nLive + 1);
  nOut := 0;

  { 第一遍：保留旧队列里仍然活着的 id（去重） }
  nQ := Length(AQueue) div 4;
  for i := 0 to nQ - 1 do
  begin
    k := GetI32(AQueue, i * 4);
    if (k >= 1) and (k <= nLive) and isLive[k] and (not present[k]) then
    begin
      present[k] := True;
      ids[nOut] := k;
      Inc(nOut);
    end;
  end;

  { 第二遍：Slot 优先补 }
  if (Slot >= 1) and (Slot <= nLive) and isLive[Slot] and (not present[Slot]) then
  begin
    present[Slot] := True;
    ids[nOut] := Slot;
    Inc(nOut);
  end;

  { 第三遍：按槽位升序补其余缺失的活元素 }
  for i := 1 to nLive do
    if isLive[i] and (not present[i]) then
    begin
      present[i] := True;
      ids[nOut] := i;
      Inc(nOut);
    end;

  SetLength(Result, nOut * 4);
  for i := 0 to nOut - 1 do
    PutI32(Result, i * 4, ids[i]);
end;
function MaxOrdinal(const Info: TBytes): Double;
var
  n, i, off: Integer;
  v: Double;
begin
  Result := 0.0;
  n := Length(Info) div SM_ELEMENT_SIZE;
  for i := 1 to n do
  begin
    off := (i - 1) * SM_ELEMENT_SIZE;
    if GetI32(Info, off + EI_TITLE_ID) = SM_FREE_TITLE_ID then
      Continue;                       { 空槽不参与：它们的 ordinal 是历史残留 }
    v := DecodeOrdinal(NumSlice(Info, off + EI_ORDINAL));
    if v > Result then
      Result := v;
  end;
end;

function NewElementRecord(const Info, Template: TBytes;
  const Spec: TSMNewElementSpec): TBytes;
var
  i: Integer;
  afValue, ordValue: Double;
  tmpNow: TDateTime;
  num: TBytes;
begin
  if Length(Template) <> SM_ELEMENT_SIZE then
    raise ESMWriteError.CreateFmt('template record must be %d bytes, got %d',
      [SM_ELEMENT_SIZE, Length(Template)]);

  { 底稿 = 整条原始记录，未解字段一个都不动 }
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(Template[0], Result[0], SM_ELEMENT_SIZE);

  Result[EI_TYPE] := Spec.ElementType;
  Result[EI_UNKNOWN1] := $01;                    { 子元素恒 1，根才是 2 }
  PutI32(Result, EI_TITLE_ID, Spec.TitleId);
  PutI32(Result, EI_COMPON_POS, Spec.ComponPos);

  { ★ 2026-12-03 修 Bug（研究任务 C2 的 P2）：
    底稿是整条模板记录，于是新元素会**继承模板的复习状态**：
    实测导入出来的元素 `+40=4`、`+20=2026-11-22 01:52`（都是 slot2 的值），
    在已复习 4 次的文章上挖空得到的新 Item 直接 `reps=4, +40=18`
    —— 新元素「假装自己已经被复习过」，due 日期和间隔全是别人的。

    新元素必须是干净的未复习状态：
      +12 reps = 0、+16 interval = 0、+20 last rep = 0、
      +34 ratio = 1.0（EncodeAF(1.0)）、+40 历史行号 = 0
    真正第一次复习时由 LearnRepeatTopic / LearnGrade 去初始化
    （Topic 首个重复：名义 1 + J；Item 首次：用首间隔）。 }
  { 偏移用字面量：这几个是 smsched 的常量，smwrite 不 uses smsched
    （会成环）。数值与 smsched.SM_REPS_OFFSET 等完全一致。

    取值来自原版实测（研究任务 C2 的 P2）：原版的新元素是
      reps=1、interval=1、+20=创建时刻、+34=1.0、+40=0
    （EXTEST 里的新建元素都是这个状态，且原版创建时会写两行历史：
      rep=0/+24=11 与 rep=1/+24=9 —— 那两行由调用方负责，这里不写）。
    之前完全是「继承模板」，导致导入的元素带着别人的 reps/+40/日期。 }
  PutU16(Result, 12, 1);                           { +12 reps = 1 }
  PutU16(Result, 16, 1);                           { +16 interval = 1 }
  tmpNow := Now;                                   { +20 创建时刻 = 今天 }
  Move(tmpNow, Result[20], 8);
  num := EncodeAF(1.0);
  for i := 0 to SM_NUM_SIZE - 1 do
    Result[34 + i] := num[i];                      { +34 ratio = 1.0 }
  PutI32(Result, 40, 0);                           { +40 还没有历史行 }

  { A-Factor：0 表示"按类型取默认" }
  afValue := Spec.AF;
  if afValue = 0.0 then
    if Spec.ElementType = SM_TYPE_ITEM then
      afValue := AF_DEFAULT_ITEM       { 3.92 }
    else
      afValue := AF_DEFAULT_TOPIC;     { 1.2，Topic 与 Concept 相同 }
  num := EncodeAF(afValue);
  for i := 0 to SM_NUM_SIZE - 1 do
    Result[EI_AF + i] := num[i];

  { ordinal：负数表示自动分配。
    原版规则（ORDINAL_MECHANISM.md §3 实测）：**10000 + 当前活元素数**。
      11 个活元素 -> 新建元素拿到 10011；12 个 -> 10012。
      （不是 MaxOrdinal+1；不是固定 10001；也不是 20001。）
    2026-12-02 二次纠正：我上一版在这条公式上多加了 1，
      11 个活元素会算成 10012，与实测 10011 差一。
      「全新集合首建 10001」的说法与「10000 + 活元素数」并不冲突：
      当时的集合已经有 1 个活元素（根元素），所以 10000 + 1 = 10001。 }
  ordValue := Spec.Ordinal;
  if ordValue < 0.0 then
    ordValue := SM_ORDINAL_AUTO_BASE + LiveElementCount(Info);
  num := EncodeOrdinal(ordValue);
  for i := 0 to SM_NUM_SIZE - 1 do
    Result[EI_ORDINAL + i] := num[i];
end;

function NewElementRecord(const Template: TBytes;
  const Spec: TSMNewElementSpec): TBytes;
var
  empty: TBytes;
begin
  SetLength(empty, 0);
  Result := NewElementRecord(empty, Template, Spec);
end;

procedure PutElementRecord(var Info: TBytes; Slot: Integer; const Rec: TBytes);
begin
  if Slot < 1 then
    raise ESMWriteError.CreateFmt('slot must be >= 1, got %d', [Slot]);
  if Length(Rec) <> SM_ELEMENT_SIZE then
    raise ESMWriteError.CreateFmt('record must be %d bytes, got %d',
      [SM_ELEMENT_SIZE, Length(Rec)]);
  EnsureElementRows(Info, Slot);
  Move(Rec[0], Info[(Slot - 1) * SM_ELEMENT_SIZE], SM_ELEMENT_SIZE);
end;

{ --------------------------------------------------------------- contents }

{ 把 Row 从它当前的父节点子链上摘下来（如果确实挂着）。
  只清理 Parent/Prev/Next 与父节点的 First/Last，并给旧祖先的
  DescendantCount 各 -1；否则同一个元素同时挂在两处，树就不自洽了。 }
procedure DetachRow(var Conts: TBytes; Row, Rows: Integer);
var
  p, cur, nxtRow, prvRow, d, guard: Integer;
  found: Boolean;
begin
  p := GetU16(Conts, (Row - 1) * SM_CONTENT_SIZE + CT_PARENT);
  if p = 0 then
    Exit;

  { 先确认 Row 真在 p 的子链里；有的集合里被删元素会留下 parent 字段但不在链上 }
  cur := GetU16(Conts, (p - 1) * SM_CONTENT_SIZE + CT_FIRST);
  found := False;
  guard := 0;
  while (cur <> 0) and (guard <= Rows) do
  begin
    if cur = Row then
    begin
      found := True;
      Break;
    end;
    cur := GetU16(Conts, (cur - 1) * SM_CONTENT_SIZE + CT_NEXT);
    Inc(guard);
  end;
  if not found then
    Exit;

  prvRow := GetU16(Conts, (Row - 1) * SM_CONTENT_SIZE + CT_PREV);
  nxtRow := GetU16(Conts, (Row - 1) * SM_CONTENT_SIZE + CT_NEXT);

  if prvRow <> 0 then
    PutU16(Conts, (prvRow - 1) * SM_CONTENT_SIZE + CT_NEXT, Word(nxtRow))
  else
    PutU16(Conts, (p - 1) * SM_CONTENT_SIZE + CT_FIRST, Word(nxtRow));

  if nxtRow <> 0 then
    PutU16(Conts, (nxtRow - 1) * SM_CONTENT_SIZE + CT_PREV, Word(prvRow))
  else
    PutU16(Conts, (p - 1) * SM_CONTENT_SIZE + CT_LAST, Word(prvRow));

  PutU16(Conts, (Row - 1) * SM_CONTENT_SIZE + CT_PREV, 0);
  PutU16(Conts, (Row - 1) * SM_CONTENT_SIZE + CT_NEXT, 0);
  PutU16(Conts, (Row - 1) * SM_CONTENT_SIZE + CT_PARENT, 0);

  { 旧父元素的直接子数 -1 }
  d := GetU16(Conts, (p - 1) * SM_CONTENT_SIZE + CT_CHILD_COUNT);
  if d > 0 then
    PutU16(Conts, (p - 1) * SM_CONTENT_SIZE + CT_CHILD_COUNT, Word(d - 1));

  { 旧祖先链上的子孙计数各减 1 }
  cur := p;
  guard := 0;
  while (cur >= 1) and (cur <= Rows) and (guard <= Rows) do
  begin
    d := GetU16(Conts, (cur - 1) * SM_CONTENT_SIZE + CT_DESC);
    if d > 0 then
      PutU16(Conts, (cur - 1) * SM_CONTENT_SIZE + CT_DESC, Word(d - 1));
    cur := GetU16(Conts, (cur - 1) * SM_CONTENT_SIZE + CT_PARENT);
    Inc(guard);
  end;
end;

{ 从 StartRow 起沿 parent 链往上，每行 DescendantCount 加 Delta }
procedure BumpAncestors(var Conts: TBytes; StartRow, Delta, Rows: Integer);
var
  cur, v, guard: Integer;
begin
  cur := StartRow;
  guard := 0;
  while (cur >= 1) and (cur <= Rows) and (guard <= Rows) do
  begin
    v := GetU16(Conts, (cur - 1) * SM_CONTENT_SIZE + CT_DESC) + Delta;
    if v < 0 then
      v := 0
    else if v > 65535 then
      v := 65535;
    PutU16(Conts, (cur - 1) * SM_CONTENT_SIZE + CT_DESC, Word(v));
    cur := GetU16(Conts, (cur - 1) * SM_CONTENT_SIZE + CT_PARENT);
    Inc(guard);
  end;
end;

procedure InsertAsLastChild(var Conts: TBytes; ParentSlot, NewSlot: Integer);
var
  rows, last, pbase, nbase: Integer;
begin
  if NewSlot < 1 then
    raise ESMWriteError.CreateFmt('new slot must be >= 1, got %d', [NewSlot]);
  if ParentSlot < 1 then
    raise ESMWriteError.CreateFmt('parent slot must be >= 1, got %d', [ParentSlot]);
  if ParentSlot = NewSlot then
    raise ESMWriteError.Create('an element cannot be its own child');

  EnsureContentRows(Conts, ParentSlot);
  EnsureContentRows(Conts, NewSlot);
  rows := Length(Conts) div SM_CONTENT_SIZE;

  { 同一个槽位只能有一条父边 }
  DetachRow(Conts, NewSlot, rows);

  last := GetU16(Conts, (ParentSlot - 1) * SM_CONTENT_SIZE + CT_LAST);
  pbase := (ParentSlot - 1) * SM_CONTENT_SIZE;
  nbase := (NewSlot - 1) * SM_CONTENT_SIZE;

  PutU16(Conts, nbase + CT_PREV, Word(last));
  PutU16(Conts, nbase + CT_NEXT, 0);
  PutU16(Conts, nbase + CT_PARENT, Word(ParentSlot));

  if last <> 0 then
    PutU16(Conts, (last - 1) * SM_CONTENT_SIZE + CT_NEXT, Word(NewSlot))
  else
    PutU16(Conts, pbase + CT_FIRST, Word(NewSlot));
  PutU16(Conts, pbase + CT_LAST, Word(NewSlot));

  { ParentSlot 自己的直接子数 +1。
    contents 行的 +21 是「子孙总数」，+25 是「直接子元素个数」——
    两个都要维护。少了 +25，原版 Contents 树不给主题画展开框，
    新元素在界面上完全看不到（实测：EXTEST_base root=1、EXTEST slot2=4） }
  PutU16(Conts, pbase + CT_CHILD_COUNT, GetU16(Conts, pbase + CT_CHILD_COUNT) + 1);

  { ParentSlot 自己 + 它所有祖先，子孙总数各 +1（不是直接子数） }
  rows := Length(Conts) div SM_CONTENT_SIZE;
  BumpAncestors(Conts, ParentSlot, 1, rows);
end;

function VerifyContents(const Conts: TBytes; out Detail: TStringList;
  SkipDeadRows: Boolean): Boolean;
var
  n, i, cur, prevRow, guard, errors, roots, checks, dead: Integer;
  par, fst, lst, prv, nxt, dsc: TIntArray;
  isdead: TBoolArray;
  seen: TBoolArray;
  actual: Integer;
  loopFound: Boolean;

  procedure Err(const Msg: string);
  begin
    Inc(errors);
    Detail.Add('ERROR ' + Msg);
  end;

  { 以 Row 为根，数它的全部子孙（显式栈，防递归爆栈）。环会让访问数超过 n。 }
  function SubtreeSize(Row: Integer; out LoopFound: Boolean): Integer;
  var
    st: TIntArray;
    tp, c, kid, g, visits: Integer;
  begin
    Result := 0;
    LoopFound := False;
    SetLength(st, n + 1);
    tp := 0;
    st[tp] := Row;
    Inc(tp);
    visits := 0;
    while tp > 0 do
    begin
      Dec(tp);
      c := st[tp];
      kid := fst[c];
      g := 0;
      while kid <> 0 do
      begin
        if (kid < 1) or (kid > n) then
          Break;
        Inc(Result);
        Inc(visits);
        if (visits > n) or (tp >= n) then
        begin
          LoopFound := True;
          Exit;
        end;
        st[tp] := kid;
        Inc(tp);
        kid := nxt[kid];
        Inc(g);
        if g > n then
        begin
          LoopFound := True;
          Exit;
        end;
      end;
    end;
  end;

begin
  Detail.Clear;
  errors := 0;
  checks := 0;
  if (Length(Conts) mod SM_CONTENT_SIZE) <> 0 then
  begin
    Detail.Add(Format('ERROR contents buffer is %d bytes, not a multiple of %d',
      [Length(Conts), SM_CONTENT_SIZE]));
    Result := False;
    Exit;
  end;

  n := Length(Conts) div SM_CONTENT_SIZE;
  if n = 0 then
  begin
    Detail.Add('contents: 0 rows (empty tree)');
    Result := False;
    Exit;
  end;

  SetLength(par, n + 1);
  SetLength(fst, n + 1);
  SetLength(lst, n + 1);
  SetLength(prv, n + 1);
  SetLength(nxt, n + 1);
  SetLength(dsc, n + 1);
  SetLength(seen, n + 1);
  SetLength(isdead, n + 1);
  FillChar(seen[0], (n + 1) * SizeOf(Boolean), 0);
  FillChar(isdead[0], (n + 1) * SizeOf(Boolean), 0);

  for i := 1 to n do
  begin
    isdead[i] := Conts[(i - 1) * SM_CONTENT_SIZE + CT_FLAGS] <> 0;
    par[i] := GetU16(Conts, (i - 1) * SM_CONTENT_SIZE + CT_PARENT);
    fst[i] := GetU16(Conts, (i - 1) * SM_CONTENT_SIZE + CT_FIRST);
    lst[i] := GetU16(Conts, (i - 1) * SM_CONTENT_SIZE + CT_LAST);
    prv[i] := GetU16(Conts, (i - 1) * SM_CONTENT_SIZE + CT_PREV);
    nxt[i] := GetU16(Conts, (i - 1) * SM_CONTENT_SIZE + CT_NEXT);
    dsc[i] := GetU16(Conts, (i - 1) * SM_CONTENT_SIZE + CT_DESC);
  end;

  { 越界的引用先报错再清零，后面的遍历就不会拿着野下标去索引 }
  for i := 1 to n do
  begin
    if par[i] > n then
    begin
      Err(Format('row %d: parent %d out of range (rows=%d)', [i, par[i], n]));
      par[i] := 0;
    end;
    if fst[i] > n then
    begin
      Err(Format('row %d: firstChild %d out of range', [i, fst[i]]));
      fst[i] := 0;
    end;
    if lst[i] > n then
    begin
      Err(Format('row %d: lastChild %d out of range', [i, lst[i]]));
      lst[i] := 0;
    end;
    if prv[i] > n then
    begin
      Err(Format('row %d: prevSibling %d out of range', [i, prv[i]]));
      prv[i] := 0;
    end;
    if nxt[i] > n then
    begin
      Err(Format('row %d: nextSibling %d out of range', [i, nxt[i]]));
      nxt[i] := 0;
    end;
  end;

  { 1) 每个节点的子链：首尾、prev/next 互指、每个子的 parent 回指 }
  for i := 1 to n do
  begin
    if fst[i] = 0 then
    begin
      if lst[i] <> 0 then
        Err(Format('row %d: firstChild=0 but lastChild=%d', [i, lst[i]]));
      if dsc[i] <> 0 then
        Err(Format('row %d: no children but DescendantCount=%d', [i, dsc[i]]));
      Continue;
    end;

    cur := fst[i];
    prevRow := 0;
    guard := 0;
    while cur <> 0 do
    begin
      Inc(checks);
      if (cur < 1) or (cur > n) then
      begin
        Err(Format('row %d: child index %d out of range', [i, cur]));
        Break;
      end;
      if par[cur] <> i then
        Err(Format('row %d: child %d has parent %d', [i, cur, par[cur]]));
      if prv[cur] <> prevRow then
        Err(Format('row %d: child %d prevSibling=%d, expected %d',
          [i, cur, prv[cur], prevRow]));
      if prevRow <> 0 then
        if nxt[prevRow] <> cur then
          Err(Format('row %d: sibling %d nextSibling=%d, expected %d',
            [i, prevRow, nxt[prevRow], cur]));
      seen[cur] := True;
      prevRow := cur;
      cur := nxt[cur];
      Inc(guard);
      if guard > n then
      begin
        Err(Format('row %d: cycle in child chain', [i]));
        Break;
      end;
    end;
    if prevRow <> lst[i] then
      Err(Format('row %d: lastChild=%d but chain ends at %d',
        [i, lst[i], prevRow]));
  end;

  { 2) 每个有 parent 的行都必须出现在父节点的子链里（父子互指）
       死行（flags <> 0）不参与：原版留下的删除痕迹 parent 字段还指着旧父元素，
       但它早就不在子链里了（EXTEST 的 slot12/13 就是），那不是损坏。 }
  roots := 0;
  dead := 0;
  for i := 1 to n do
  begin
    if SkipDeadRows and isdead[i] then
    begin
      Inc(dead);
      { 死行只能是叶子：它自己被摘出树了，不可能还挂着子元素 }
      if (fst[i] <> 0) or (lst[i] <> 0) then
        Err(Format('dead row %d: firstChild=%d lastChild=%d, expected 0/0',
          [i, fst[i], lst[i]]));
      if dsc[i] <> 0 then
        Err(Format('dead row %d: DescendantCount=%d, expected 0', [i, dsc[i]]));
      Continue;
    end;
    if par[i] = 0 then
    begin
      Inc(roots);
      if (prv[i] <> 0) or (nxt[i] <> 0) then
        Err(Format('root %d: prevSibling=%d nextSibling=%d, expected 0/0',
          [i, prv[i], nxt[i]]));
    end
    else if (par[i] >= 1) and (par[i] <= n) and (not seen[i]) then
      Err(Format('row %d: parent=%d but it is not in that parent child chain',
        [i, par[i]]));
  end;
  if roots = 0 then
    Err('no root row (every row has a parent)');

  { 3) DescendantCount = 子孙总数，不是直接子数 }
  for i := 1 to n do
  begin
    if fst[i] = 0 then
      Continue;
    if SkipDeadRows and isdead[i] then
      Continue;
    actual := SubtreeSize(i, loopFound);
    if loopFound then
      Err(Format('row %d: cycle while counting descendants', [i]))
    else if actual <> dsc[i] then
      Err(Format('row %d: DescendantCount=%d, actual=%d', [i, dsc[i], actual]))
    else
      Inc(checks);
  end;

  if dead > 0 then
    Detail.Insert(0, Format(
      'contents: %d rows, %d root(s), %d dead row(s), %d check(s), %d error(s)',
      [n, roots, dead, checks, errors]))
  else
    Detail.Insert(0, Format(
      'contents: %d rows, %d root(s), %d check(s), %d error(s)',
      [n, roots, checks, errors]));
  if errors = 0 then
    Detail.Add('RESULT: OK (parent/child links, sibling chains, DescendantCount)');
  Result := errors = 0;
end;

{ --------------------------------------------------- 给上层复用的 contents 工具 }

function ContentsRows(const Conts: TBytes): Integer;
begin
  Result := Length(Conts) div SM_CONTENT_SIZE;
end;

procedure EnsureContentsRows(var Conts: TBytes; Needed: Integer);
begin
  EnsureContentRows(Conts, Needed);
end;

function ContentsWord(const Conts: TBytes; Row, Field: Integer): Word;
begin
  if (Row < 1) or (Row > ContentsRows(Conts)) then
    raise ESMWriteError.CreateFmt('contents row %d out of range (rows=%d)',
      [Row, ContentsRows(Conts)]);
  Result := GetU16(Conts, (Row - 1) * SM_CONTENT_SIZE + Field);
end;

procedure SetContentsWord(var Conts: TBytes; Row, Field: Integer; Value: Word);
begin
  EnsureContentRows(Conts, Row);
  PutU16(Conts, (Row - 1) * SM_CONTENT_SIZE + Field, Value);
end;

function IsDeadRow(const Conts: TBytes; Row: Integer): Boolean;
begin
  Result := (Row >= 1) and (Row <= ContentsRows(Conts)) and
    (Conts[(Row - 1) * SM_CONTENT_SIZE + CT_FLAGS] <> 0);
end;

procedure InsertAfterSibling(var Conts: TBytes; ParentSlot, AfterSlot, NewSlot: Integer);
var
  rows, pbase, nbase, prevRow, nextRow: Integer;
begin
  if NewSlot < 1 then
    raise ESMWriteError.CreateFmt('new slot must be >= 1, got %d', [NewSlot]);
  if ParentSlot < 1 then
    raise ESMWriteError.CreateFmt('parent slot must be >= 1, got %d', [ParentSlot]);
  if ParentSlot = NewSlot then
    raise ESMWriteError.Create('an element cannot be its own child');
  if AfterSlot < 0 then
    raise ESMWriteError.CreateFmt('after slot must be >= 0, got %d', [AfterSlot]);

  EnsureContentRows(Conts, ParentSlot);
  EnsureContentRows(Conts, NewSlot);
  rows := ContentsRows(Conts);

  { 同一个槽位只能有一条父边 }
  DetachRow(Conts, NewSlot, rows);

  pbase := (ParentSlot - 1) * SM_CONTENT_SIZE;
  nbase := (NewSlot - 1) * SM_CONTENT_SIZE;

  prevRow := AfterSlot;
  if prevRow <> 0 then
    nextRow := GetU16(Conts, (prevRow - 1) * SM_CONTENT_SIZE + CT_NEXT)
  else
    nextRow := GetU16(Conts, pbase + CT_FIRST);

  PutU16(Conts, nbase + CT_PREV, Word(prevRow));
  PutU16(Conts, nbase + CT_NEXT, Word(nextRow));
  PutU16(Conts, nbase + CT_PARENT, Word(ParentSlot));

  if prevRow <> 0 then
    PutU16(Conts, (prevRow - 1) * SM_CONTENT_SIZE + CT_NEXT, Word(NewSlot))
  else
    PutU16(Conts, pbase + CT_FIRST, Word(NewSlot));
  if nextRow <> 0 then
    PutU16(Conts, (nextRow - 1) * SM_CONTENT_SIZE + CT_PREV, Word(NewSlot))
  else
    PutU16(Conts, pbase + CT_LAST, Word(NewSlot));

  PutU16(Conts, pbase + CT_CHILD_COUNT, GetU16(Conts, pbase + CT_CHILD_COUNT) + 1);
  BumpAncestors(Conts, ParentSlot, 1, ContentsRows(Conts));
end;

procedure MarkRowDead(var Conts: TBytes; Row: Integer; KeepParent: Boolean);
var
  b: Integer;
begin
  if (Row < 1) or (Row > ContentsRows(Conts)) then
    raise ESMWriteError.CreateFmt('contents row %d out of range (rows=%d)',
      [Row, ContentsRows(Conts)]);
  b := (Row - 1) * SM_CONTENT_SIZE;
  Conts[b + CT_FLAGS] := 1;
  PutU16(Conts, b + CT_FIRST, 0);
  PutU16(Conts, b + CT_LAST, 0);
  PutU16(Conts, b + CT_PREV, 0);
  PutU16(Conts, b + CT_NEXT, 0);
  PutU16(Conts, b + CT_DESC, 0);
  PutU16(Conts, b + CT_CHILD_COUNT, 0);
  if not KeepParent then
    PutU16(Conts, b + CT_PARENT, 0);
end;

end.
