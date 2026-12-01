unit smtopic;

{ Topic（阅读材料 / incremental reading）调度状态读取。
  只读，不写任何集合文件。

  ============================================================================
  2026-12-01 行为实验对字段表的更正（证据见 TOPIC_SCHEDULING_REPORT.md）
  ============================================================================

  任务书里给的 +14/i32 = reps<<16、+34 = interval 两个说法，经原版副本实验
  证明都是错的：

    +12  Word   Reps            真正的重复次数。状态栏 "N rep" 读它；
                                每次 Execute/Next repetition 加 1；Done 后清 0。
    +14  Word   未知            实测恒 0（+14..+17 作为 i32 时高字才是 +16）
    +16  Word   Interval        间隔天数（整数）。状态栏 "N day" 读它，
                                "Next" = 上次复习日期 + 它。
                                决定性证据：只把 +16 从 1 改成 5，状态栏同时显示
                                "5 days" 和 "1 rep"（+12 仍为 1），说明 +16 是间隔、
                                +12 才是 reps。
    +34  6B     IntervalRatio   上一次重复的间隔倍率 = newInterval/oldInterval，
                                不是间隔本身（Real48，和 AF 同一套编码）。
                                实测：old=5 -> new=6 时 +34=1.2；
                                      old=4 -> new=7 时 +34=1.75；
                                      old=7 -> new=10 时 +34≈1.428571。
    +40  LongInt HistoryIndex   该元素最后一次复习在 info/RepetitionHistory.dat
                                里的 1-based 行号（不是元素 ID！）。
                                EXTEST slot2..11 依次为 4..13，正好指向各自最后
                                一条历史记录；做一次重复后从 9 变成 16（新记录）。

  推论：原版判断"到期 / 上次复习日期 / 下次复习日期"用的是
        RepetitionHistory.dat（最后一条记录）+ ElementInfo +16，
        而不是 +20 / +34。+20 在重复时会被写成"当前时间"，但它不是
        状态栏 "Last" 的来源（把 +20 改成 11-30，状态栏仍显示历史记录里的
        11-22）。+34 同样是保存时重算的派生量。

  ============================================================================
  未解 / 不做预测
  ============================================================================

  间隔增长只确认了"大约 old*AF，向上取整到天"，并且观察到小幅扰动：
       old=1 -> 2, 2 -> 3, 3 -> 4, 4 -> 7, 5 -> 6, 7 -> 10
  同一份集合状态重复跑结果一致（确定性），但扰动与 read point 的关系没有
  复现出来（read point 扫描 9 个点，结果 2,2,2,4,3,2,2,3，非单调；同一
  read point 再跑又可能不同）。所以本单元**不提供 PredictAfterReading**，
  只提供确定读到的状态 + 名义公式 TopicNominalNextInterval（明确标注为近似）。
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils,
  smcollection, smcompon, smnumcodec;

const
  { ElementInfo.dat }
  EI_RECORD_SIZE   = 118;
  EI_OFF_TYPE      = 0;    { Byte 0=Topic 1=Item 4=Concept }
  EI_OFF_TITLE_ID  = 2;    { LongInt }
  EI_OFF_COMPON    = 6;    { LongInt }
  EI_OFF_REPS      = 12;   { Word  }
  EI_OFF_INTERVAL  = 16;   { Word, days }
  EI_OFF_AF        = 28;   { 6B Real48 (exponent first) }
  EI_OFF_RATIO     = 34;   { 6B Real48, newInterval/oldInterval }
  EI_OFF_HIST_IDX  = 40;   { LongInt, 1-based row in RepetitionHistory.dat }
  EI_OFF_FI        = 48;   { LongInt, forgetting index }
  EI_OFF_ORDINAL   = 103;  { 6B Real48 }

  SM_TYPE_TOPIC   = 0;
  SM_TYPE_ITEM    = 1;
  SM_TYPE_CONCEPT = 4;

  { RepetitionHistory.dat }
  RH_RECORD_SIZE = 39;
  RH_OFF_ELEM    = 0;      { LongInt, 实测等于槽位号 }
  RH_OFF_REP     = 4;      { LongInt }
  RH_OFF_ACTUAL  = 8;      { Word, 距上一次复习的实际天数 }
  RH_OFF_WHEN    = 10;     { Double TDateTime }
  RH_OFF_MARK    = 25;     { Word, 0xFFFF }
  RH_OFF_GRADE   = 27;     { LongInt }
  RH_OFF_TRAIL   = 38;     { Byte: 0xFF=Topic, 0x63=Item }

type
  TSMTopicState = record
    { 任务书要求的字段 }
    Reps: Integer;               { +12 }
    Interval: Double;            { +16，天 }
    AF: Double;                  { +28 }
    ReadPointStart: LongInt;
    ReadPointLength: Word;
    ReadPointComponent: Byte;
    ReadFraction: Double;        { ReadPointStart / 正文可读字符数，0..1 }

    { 本轮实验补出来的字段 }
    IntervalRatio: Double;       { +34 = 上次的 new/old，0 = 未设置 }
    ElementType: Byte;
    BodyLength: Integer;         { 正文按 innerText 口径的字符数 }
    ReadPointScrollTop: LongInt;
    HistoryIndex: Integer;       { +40，1-based；0 = 无 }
    LastRepDate: TDateTime;      { 来自 RepetitionHistory，0 = 无记录 }
    LastRepGrade: Integer;       { 0 = 无记录 }
    LastRepActualDays: Integer;  { 历史记录 +8 }
    ForgettingIndex: Integer;
    Outstanding: Boolean;        { 槽位在 OutstandingTopics.sub 里 }
    PriorityPosition: Integer;   { priority.sub 里的 1-based 位置，0 = 不在队列 }
    PriorityTotal: Integer;
  end;

{ 读一个槽位（1-based）的 Topic 调度状态。
  Slot 越界、空槽、或元素类型不是 Topic(0) 时返回 False。 }
function ReadTopicState(ACollection: TSMCollection; Slot: Integer;
  out State: TSMTopicState): Boolean;

{ 名义间隔：ceil(old * AF)，至少 old+1。只用于旁证，不是原版逐位复现。 }
function TopicNominalNextInterval(const State: TSMTopicState): Double;

{ 读 info/*.sub 里的 i32 数组；文件不存在返回空。 }
function LoadSubSlots(const ACollection: TSMCollection;
  const AFileName: string): TIntArray;

{ priority.sub 里 slot 的位置（1-based）与总长。 }
function PriorityPositionOf(const ACollection: TSMCollection;
  Slot: Integer; out Total: Integer): Integer;

implementation

function LoadSubSlots(const ACollection: TSMCollection;
  const AFileName: string): TIntArray;
var
  path: string;
  fs: TFileStream;
  n, i: Integer;
begin
  Result := nil;
  path := IncludeTrailingPathDelimiter(ACollection.Root) + 'info' + PathDelim
    + AFileName;
  if not FileExists(path) then
    Exit;
  fs := TFileStream.Create(path, fmOpenRead or fmShareDenyWrite);
  try
    n := fs.Size div SizeOf(LongInt);
    SetLength(Result, n);
    for i := 0 to n - 1 do
      fs.ReadBuffer(Result[i], SizeOf(LongInt));
  finally
    fs.Free;
  end;
end;

function PriorityPositionOf(const ACollection: TSMCollection;
  Slot: Integer; out Total: Integer): Integer;
var
  slots: TIntArray;
  i: Integer;
begin
  Result := 0;
  slots := LoadSubSlots(ACollection, 'priority.sub');
  Total := Length(slots);
  for i := 0 to High(slots) do
    if slots[i] = Slot then
      Exit(i + 1);
end;

{ 正文的"可读字符数"：与原版 read point 的口径一致 ——
  * #2 富文本标记不算字符（TSMCollection.TextPool 已经去掉，这里再保险一次）
  * CRLF / CR / LF 各算 1 个字符
  * UTF-8 多字节序列算 1 个字符
  证据：EXTEST slot2 正文 "AAA first paragraph \r\nBBB second paragraph..."
  共 63 字节、2 个 CRLF；ReadPointStart=40 时原版光标在 "BBB..." 行末，
  按本函数的 61 字符口径 40/61=0.656。 }
function TextDisplayLength(const S: string): Integer;
var
  i, n: Integer;
  b: Byte;
begin
  n := 0;
  i := 1;
  while i <= Length(S) do
  begin
    b := Ord(S[i]);
    if b = 2 then
      Inc(i)
    else if (b = 13) and (i < Length(S)) and (S[i + 1] = #10) then
    begin
      Inc(n);
      Inc(i, 2);
    end
    else if (b = 13) or (b = 10) then
    begin
      Inc(n);
      Inc(i);
    end
    else
    begin
      if (b and $80) = 0 then
        Inc(i)
      else if (b and $E0) = $C0 then
        Inc(i, 2)
      else if (b and $F0) = $E0 then
        Inc(i, 3)
      else
        Inc(i, 4);
      Inc(n);
    end;
  end;
  Result := n;
end;

function ReadHistoryActualDays(ACollection: TSMCollection; Row: Integer): Integer;
{ 历史记录 +8：距上一次复习的实际天数。 }
var
  path: string;
  fs: TFileStream;
  w: Word;
begin
  Result := 0;
  if Row < 1 then
    Exit;
  path := IncludeTrailingPathDelimiter(ACollection.Root) + 'info' + PathDelim
    + 'RepetitionHistory.dat';
  if not FileExists(path) then
    Exit;
  fs := TFileStream.Create(path, fmOpenRead or fmShareDenyWrite);
  try
    if (Row - 1) * RH_RECORD_SIZE + RH_OFF_ACTUAL + SizeOf(Word) <= fs.Size then
    begin
      fs.Seek((Row - 1) * RH_RECORD_SIZE + RH_OFF_ACTUAL, soBeginning);
      fs.ReadBuffer(w, SizeOf(w));
      Result := w;
    end;
  finally
    fs.Free;
  end;
end;

function ReadTopicState(ACollection: TSMCollection; Slot: Integer;
  out State: TSMTopicState): Boolean;
var
  els: TSMElements;
  comp: TBytes;
  grp: TSMComponentGroup;
  body: string;
  reps: TSMRepetitions;
  raw: array[0..EI_RECORD_SIZE - 1] of Byte;
  i, bodyLen: Integer;
  slots: TIntArray;
  fi: LongInt;
begin
  Result := False;
  FillChar(State, SizeOf(State), 0);
  if ACollection = nil then
    Exit;
  els := ACollection.Elements;
  if (Slot < 1) or (Slot > Length(els)) then
    Exit;
  if els[Slot - 1].TitleId = -1 then
    Exit;
  if not (els[Slot - 1].ElementType = SM_TYPE_TOPIC) then
    Exit;

  Move(els[Slot - 1].Raw[0], raw[0], EI_RECORD_SIZE);

  State.ElementType := raw[EI_OFF_TYPE];
  State.Reps := PWord(@raw[EI_OFF_REPS])^;
  State.Interval := PWord(@raw[EI_OFF_INTERVAL])^;
  State.AF := DecodeAF(raw[EI_OFF_AF .. EI_OFF_AF + 5]);
  State.IntervalRatio := DecodeAF(raw[EI_OFF_RATIO .. EI_OFF_RATIO + 5]);
  fi := PLongInt(@raw[EI_OFF_FI])^;
  State.ForgettingIndex := fi;
  State.HistoryIndex := PLongInt(@raw[EI_OFF_HIST_IDX])^;

  { 正文长度 + 阅读点 }
  body := ACollection.ElementBodyBySlot(Slot);
  bodyLen := TextDisplayLength(body);
  State.BodyLength := bodyLen;
  if els[Slot - 1].ComponPos >= 0 then
  begin
    comp := ACollection.ComponData;
    if ParseGroup(comp, els[Slot - 1].ComponPos, grp) then
    begin
      State.ReadPointStart := grp.ReadPointStart;
      State.ReadPointLength := grp.ReadPointLength;
      State.ReadPointComponent := grp.ReadPointComponent;
      State.ReadPointScrollTop := grp.ReadPointScrollTop;
    end;
  end;
  if (State.ReadPointComponent > 0) and (bodyLen > 0) then
  begin
    State.ReadFraction := State.ReadPointStart / bodyLen;
    if State.ReadFraction < 0 then
      State.ReadFraction := 0
    else if State.ReadFraction > 1 then
      State.ReadFraction := 1;
  end;

  { 最后一次复习记录：+40 是 1-based 行号，原版就是这么取的。
    校验记录里的元素号，避免 +40 被别的东西占用时给出假数据。 }
  if State.HistoryIndex > 0 then
  begin
    reps := ACollection.RepetitionHistory;
    i := State.HistoryIndex - 1;
    if (i >= 0) and (i < Length(reps)) and (reps[i].ElementId = Slot) then
    begin
      State.LastRepDate := reps[i].When;
      State.LastRepGrade := reps[i].Grade;
      State.LastRepActualDays := ReadHistoryActualDays(ACollection, State.HistoryIndex);
    end;
  end;

  { 队列成员 }
  slots := LoadSubSlots(ACollection, 'OutstandingTopics.sub');
  for i := 0 to High(slots) do
    if slots[i] = Slot then
    begin
      State.Outstanding := True;
      Break;
    end;
  State.PriorityPosition := PriorityPositionOf(ACollection, Slot, State.PriorityTotal);

  Result := True;
end;

function TopicNominalNextInterval(const State: TSMTopicState): Double;
var
  exact: Double;
begin
  exact := State.Interval * State.AF;
  Result := Int(exact);
  if Result < exact then
    Result := Result + 1;
  if Result < State.Interval + 1 then
    Result := State.Interval + 1;
  if Result < 1 then
    Result := 1;
end;

end.
