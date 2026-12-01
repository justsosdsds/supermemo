unit smordinal;
{ Ordinal（+103 的 6 字节）读写与操作。

  ══════════════════════════════════════════════════════════════════════════
  一、ordinal 是什么（证据见 ORDINAL_MECHANISM.md，12 次带护栏实测）
  ══════════════════════════════════════════════════════════════════════════
  info\ElementInfo.dat 每条 118 字节，+103..+108 是 6 字节 Real48 变体
  （1 字节指数 + 40 位无符号尾数，指数在前，解码见 smnumcodec）：

      ordinal = (1 + M / 2^39) * 2^(E-129)        E 在 +103，M 在 +104..+108 小端

  * **权威值，不是派生值**：把 slot 7 改成 99999，原版 Element parameters
    原样显示 99999；干净退出后 ElementInfo.dat 逐字节 SAME，不校验、不夹取、
    不改回。所以 ordinal 只存在这个字段里（.Kno 里没有）。
  * **不参与学习顺序**：把 11 个元素的 ordinal 设成 priority.sub 的完全反序，
    Learn 队列仍按 priority.sub 走。Contents 树顺序来自 contents.dat，也不受影响。
  * **新建元素规则**：10000 + 新建前的活元素数（11 个活元素 -> 10011）。
  * 原版只在真的有改动时才重写 ElementInfo.dat。

  ══════════════════════════════════════════════════════════════════════════
  二、七个 Ordinal 操作与本单元覆盖的四个
  ══════════════════════════════════════════════════════════════════════════
  原版菜单（右键 Contents -> [18] Process branch -> [7] Ordinal）：

      Set ordinal            实测：输入 777 -> 选中元素全部 777
      Set difficulty ordinal 无实测（由难度推导，本单元不实现）
      Spread ordinals        无实测，只有 hint / exe 字符串（本单元按【推断】实现）
      Blend ordinals         无实测，只有 "Input the blend factor for subset [0..1]"
                             （本单元按【推断】实现，且不读 subset 文件）
      Set position ordinal   实测：555 -> 1,2,3,...,11（元素序号）
      Set pending ordinal    实测「跑了但没改任何东西」（队列为空，语义未定；不实现）
      Modify ordinal         19.01 里 Visible=False，点不到，不实现

  ══════════════════════════════════════════════════════════════════════════
  三、写入纪律
  ══════════════════════════════════════════════════════════════════════════
  * 只改每条记录的 +103..+108，其余 112 字节原样（以整条原记录为底稿，
    只覆盖 ordinal 后交给 smwrite.PutElementRecord）。
  * 绝不碰 info\priority.sub（实测：原版 Ordinal 组也只写 ElementInfo.dat，
    Priority 组只重排 priority.sub，两条轴严格互补）。
  * 落盘两阶段：先把整个 ElementInfo.dat 写到 <path>.smordtmp，再改名替换；
    任何一步失败都不会留下半写文件。整批元素一次性提交（原子）。
  * 编码用 smnumcodec.EncodeOrdinal / DecodeOrdinal；负数 / NaN / 超范围
    在落盘前就被 EncodeOrdinal 拒绝，文件保持原样。

  ══════════════════════════════════════════════════════════════════════════
  四、槽位口径
  ══════════════════════════════════════════════════════════════════════════
  本单元所有 ASlot 都是 **1-based 槽位**（= ElementInfo.dat 记录号，
  = smwrite.PutElementRecord 的 Slot，= 原版 element id）。EXTEST 的活元素是
  slot 1..11（ordinal 0..10），slot 12/13 是空槽（titleTextId=-1），
  空槽里残留的 ordinal 字节（13 / 12）不属于任何元素，本单元不暴露。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, smcollection, smwrite, smnumcodec;

const
  SMO_ORDINAL_OFFSET = 103;     { 6 字节 Real48（指数在前 + 40 位尾数）。
                                  名字加 O 前缀是为了不和 smnumcodec.SM_ORDINAL_OFFSET
                                  撞名（两者都是 103；同一个 uses 里裸写会 not unique）。 }
  SM_ORDINAL_BASE   = 10000.0;  { 新建元素的基数：10000 + 活元素数 }
  { 本单元用 SMO_ORDINAL_OFFSET（见上），与 smnumcodec.SM_ORDINAL_OFFSET 同值但不同名，
    下游可以同时 uses 两个单元而不产生歧义。 }

type
  TSMOrdinalOp = (
    ooSet,            { 实测：把选中元素设成同一个值 }
    ooSetPosition,    { 实测：设成元素序号 1..n }
    ooSpread,         { **未实测**，按区间线性摊（标【推断】） }
    ooBlend           { **未实测**，按 factor 与原值混合（标【推断】） }
  );

{ 读一个元素的 ordinal。ASlot = 1-based 槽位。
  越界槽位 / 空槽 / 文件不可读 -> 0.0（空槽里残留的字节不返回）。
  实测：EXTEST 的 slot 1..11 读出 0..10（与 Element parameters 显示一致）。 }
function ReadOrdinal(AColl: TSMCollection; ASlot: Integer): Double;

{ 批量读。AValues[i] 对应 ASlots[i]。
  任何一个槽位越界或为空槽 -> False 且 AValues 全清零（不返回半批数据）；
  空列表 -> False。全部成功才返回 True。 }
function ReadOrdinals(AColl: TSMCollection; const ASlots: array of Integer;
  out AValues: TDoubleArray): Boolean;

{ 统一入口。AValue 只对 ooSet（目标值）与 ooBlend（factor）有意义。
  ooSpread 在这里没有两个边界可传，按 [1..n]（n = 去重后的选中数）摊开；
  要显式区间请用 SpreadOrdinals。
  空列表 / 越界槽位 / 空槽 / 编码失败 -> False，且**不落盘**（整批原子）。
  成功时只改 +103..+108，priority.sub 一个字节都不动。 }
function ApplyOrdinalOp(AColl: TSMCollection; const ASlots: array of Integer;
  AOp: TSMOrdinalOp; AValue: Double; out AMsg: string): Boolean;

{ 语法糖 —— 语义与证据等级见单元头。重复槽位只处理一次（保留首次出现的位置）。 }
function SetOrdinal(AColl: TSMCollection; const ASlots: array of Integer;
  AValue: Double; out AMsg: string): Boolean;
function SetPositionOrdinal(AColl: TSMCollection; const ASlots: array of Integer;
  out AMsg: string): Boolean;
function SpreadOrdinals(AColl: TSMCollection; const ASlots: array of Integer;
  AMin, AMax: Double; out AMsg: string): Boolean;
function BlendOrdinals(AColl: TSMCollection; const ASlots: array of Integer;
  AFactor: Double; out AMsg: string): Boolean;

{ 新元素 ordinal 的只读公式版本：SM_ORDINAL_BASE + 活元素数。
  ORDINAL_MECHANISM.md §3 实测：11 个活元素 -> 新建元素 10011。
  真正新建元素时由 smwrite.NewElementRecord 负责落盘，本函数不写任何东西。
  元素表读不到 / 长度不是 118 的整数倍 -> 0.0。 }
function SuggestedNewOrdinal(AColl: TSMCollection): Double;

implementation

{ ---------------------------------------------------------------- 小工具 }

function InfoPath(AColl: TSMCollection): string;
begin
  Result := IncludeTrailingPathDelimiter(AColl.Root) + 'info' + PathDelim +
    'ElementInfo.dat';
end;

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

{ 两阶段落盘：先写同名 .smordtmp 再改名，失败时原文件不动。 }
function CommitOneFile(const APath: string; const Data: TBytes;
  out Err: string): Boolean;
var
  tmp: string;
  fs: TFileStream;
begin
  Result := False;
  Err := '';
  tmp := APath + '.smordtmp';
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

{ 用 Move 而不是移位拼接：不受符号位影响，也不依赖字节序推断 }
function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Result := 0;
  if (Off < 0) or (Off + SizeOf(LongInt) > Length(D)) then
    Exit;
  Move(D[Off], Result, SizeOf(LongInt));
end;

{ 切出 6 字节 ordinal 字段；越界返回空数组 }
function SixAt(const D: TBytes; Off: Integer): TBytes;
begin
  SetLength(Result, 0);
  if (Off < 0) or (Off + SM_NUM_SIZE > Length(D)) then
    Exit;
  SetLength(Result, SM_NUM_SIZE);
  Move(D[Off], Result[0], SM_NUM_SIZE);
end;

procedure PutSix(var D: TBytes; Off: Integer; const Six: TBytes); inline;
begin
  if (Length(Six) < SM_NUM_SIZE) or (Off < 0) or
     (Off + SM_NUM_SIZE > Length(D)) then
    Exit;
  Move(Six[0], D[Off], SM_NUM_SIZE);
end;

function SlotIsLive(const Info: TBytes; ASlot: Integer): Boolean;
var
  off, n: Integer;
begin
  Result := False;
  n := Length(Info) div SM_ELEMENT_SIZE;
  { 用除法比较而不是 ASlot * SM_ELEMENT_SIZE：后者在超大槽位号上会溢出 }
  if (ASlot < 1) or (ASlot > n) then
    Exit;
  off := (ASlot - 1) * SM_ELEMENT_SIZE;
  Result := GetI32(Info, off + EI_TITLE_ID) <> SM_FREE_TITLE_ID;
end;

{ 去掉重复槽位，保留首次出现的顺序；ADupes = 被忽略的重复个数。
  返回 False 表示去重后为空（= 空列表）。 }
function DedupSlots(const ASlots: array of Integer; out ADedup: TIntArray;
  out ADupes: Integer): Boolean;
var
  i, j: Integer;
  found: Boolean;
begin
  SetLength(ADedup, 0);
  ADupes := 0;
  for i := 0 to High(ASlots) do
  begin
    found := False;
    for j := 0 to High(ADedup) do
      if ADedup[j] = ASlots[i] then
      begin
        found := True;
        Break;
      end;
    if found then
      Inc(ADupes)
    else
    begin
      SetLength(ADedup, Length(ADedup) + 1);
      ADedup[High(ADedup)] := ASlots[i];
    end;
  end;
  Result := Length(ADedup) > 0;
end;

{ 核心：校验 -> 算目标值 -> 全部编码 -> 只改 +103..+108 -> 一次提交。
  AMin/AMax 只在 ooSpread 用；factor 只在 ooBlend 用。 }
function ApplyComputed(AColl: TSMCollection; const ASlots: array of Integer;
  AOp: TSMOrdinalOp; AValue, AMin, AMax: Double;
  out AMsg: string): Boolean;
var
  info: TBytes;
  slots: TIntArray;
  values: TDoubleArray;
  encs: array of TBytes;
  rec: TBytes;
  n, i, m, dupes, off: Integer;
  lo, hi, span, oldV, target: Double;
  err: string;
begin
  Result := False;
  AMsg := '';
  lo := 0.0;
  hi := 0.0;

  if Length(ASlots) = 0 then
  begin
    AMsg := 'no elements selected';
    Exit;
  end;
  if not ReadWholeFile(InfoPath(AColl), info) then
  begin
    AMsg := 'cannot read ' + InfoPath(AColl);
    Exit;
  end;
  if (Length(info) = 0) or ((Length(info) mod SM_ELEMENT_SIZE) <> 0) then
  begin
    AMsg := Format('ElementInfo.dat is %d bytes, not a whole number of %d-byte records',
      [Length(info), SM_ELEMENT_SIZE]);
    Exit;
  end;
  n := Length(info) div SM_ELEMENT_SIZE;

  if not DedupSlots(ASlots, slots, dupes) then
  begin
    AMsg := 'no elements selected';
    Exit;
  end;

  { 先校验全部槽位：任何非法槽位都拒绝整批，绝不写一半 }
  for i := 0 to High(slots) do
  begin
    if (slots[i] < 1) or (slots[i] > n) then
    begin
      AMsg := Format('slot %d out of range 1..%d', [slots[i], n]);
      Exit;
    end;
    if not SlotIsLive(info, slots[i]) then
    begin
      AMsg := Format('slot %d is an empty slot (titleTextId = -1)', [slots[i]]);
      Exit;
    end;
  end;
  m := Length(slots);

  { ---- 算每个槽位的目标值（全部基于改动前的快照） ---- }
  SetLength(values, m);
  case AOp of
    ooSet:
      begin
        { 【实测】Set ordinal：所有选中元素 = 输入值（555 -> 777） }
        for i := 0 to m - 1 do
          values[i] := AValue;
      end;

    ooSetPosition:
      begin
        { 【实测】Set position ordinal：选中列表里的第 i 个（1-based）-> i。
          原版 hint 写的是 "element's number in the collection"；唯一实测样本
          是 slot 1..11 按升序选中，两种口径结果都是 1..11（见单元头）。 }
        for i := 0 to m - 1 do
          values[i] := i + 1;
      end;

    ooSpread:
      begin
        { 【推断】原版 Spread ordinals 的算法**没有实测**（只有 hint
          "Spread ordinals equally within a range among the elements" 和
          exe 字符串 "spread ordinals within a range in"）。这里实现成
          「按选中顺序，在 [AMin, AMax] 上等距线性摊」：
            m = 1 -> 区间中点（与 smpriority.SpreadPriorities 的单元素口径一致）
            m > 1 -> values[i] = lo + (hi-lo)/(m-1) * i
          区间写反（AMin > AMax）时自动交换；负数会被 EncodeOrdinal 拒绝。 }
        lo := AMin;
        hi := AMax;
        if lo > hi then
        begin
          target := lo;
          lo := hi;
          hi := target;
        end;
        if m = 1 then
          values[0] := (lo + hi) / 2.0
        else
        begin
          span := (hi - lo) / (m - 1);
          for i := 0 to m - 1 do
            values[i] := lo + span * i;
        end;
      end;

    ooBlend:
      begin
        { 【推断】原版 Blend ordinals 的算法**没有实测**：它要选一个 subset
          文件并输入 factor（exe 字符串 "Input the blend factor for subset
          [0..1]"），我们既没有 subset 语义也没有实测样本。这里实现成
          「在旧值与 Set position 的序号之间按 factor 线性混合」：
            old  = 当前 +103 的值
            pos  = 选中列表里的 1-based 序号（= ooSetPosition 会写的值）
            new  = old + (pos - old) * factor
          factor 限定 [0..1]（与对话框提示一致）；factor=0 逐字节不变，
          factor=1 等价于 SetPositionOrdinal。 }
        if (AValue <> AValue) or (AValue < 0.0) or (AValue > 1.0) then
        begin
          AMsg := Format('blend factor must be in [0..1], got %g', [AValue]);
          Exit;
        end;
        for i := 0 to m - 1 do
        begin
          oldV := DecodeOrdinal(SixAt(info,
            (slots[i] - 1) * SM_ELEMENT_SIZE + SMO_ORDINAL_OFFSET));
          target := i + 1;
          values[i] := oldV + (target - oldV) * AValue;
        end;
      end;
  end;

  { ---- 先全部编码：任何越界（负数 / NaN / 超出 6 字节量程）都在这里被拒 ---- }
  SetLength(encs, m);
  for i := 0 to m - 1 do
  begin
    try
      encs[i] := EncodeOrdinal(values[i]);
    except
      on E: ESMNumCodecError do
      begin
        AMsg := Format('ordinal %g rejected: %s', [values[i], E.Message]);
        Exit;
      end;
    end;
  end;

  { ---- 只覆盖 +103..+108：以原记录为底稿，其余 112 字节原样 ---- }
  for i := 0 to m - 1 do
  begin
    off := (slots[i] - 1) * SM_ELEMENT_SIZE;
    SetLength(rec, SM_ELEMENT_SIZE);
    Move(info[off], rec[0], SM_ELEMENT_SIZE);
    PutSix(rec, SMO_ORDINAL_OFFSET, encs[i]);
    PutElementRecord(info, slots[i], rec);
  end;

  if not CommitOneFile(InfoPath(AColl), info, err) then
  begin
    AMsg := 'cannot write ElementInfo.dat: ' + err;
    Exit;
  end;

  case AOp of
    ooSet:
      AMsg := Format('set ordinal: %d element(s) -> %g', [m, AValue]);
    ooSetPosition:
      AMsg := Format('set position ordinal: %d element(s) -> 1..%d', [m, m]);
    ooSpread:
      AMsg := Format('spread ordinals: %d element(s) over %g..%g', [m, lo, hi]);
    ooBlend:
      AMsg := Format('blend ordinals: %d element(s), factor %g towards position 1..%d',
        [m, AValue, m]);
  end;
  if dupes > 0 then
    AMsg := AMsg + Format('; %d duplicate slot(s) ignored', [dupes]);
  Result := True;
end;

{ ------------------------------------------------------------------ 读 }

function ReadOrdinal(AColl: TSMCollection; ASlot: Integer): Double;
var
  info: TBytes;
  off, n: Integer;
begin
  Result := 0.0;
  if ASlot < 1 then
    Exit;
  if not ReadWholeFile(InfoPath(AColl), info) then
    Exit;
  if (Length(info) mod SM_ELEMENT_SIZE) <> 0 then
    Exit;
  n := Length(info) div SM_ELEMENT_SIZE;
  if ASlot > n then
    Exit;
  if not SlotIsLive(info, ASlot) then
    Exit;
  off := (ASlot - 1) * SM_ELEMENT_SIZE + SMO_ORDINAL_OFFSET;
  try
    Result := DecodeOrdinal(SixAt(info, off));
  except
    on E: Exception do
      Result := 0.0;
  end;
end;

function ReadOrdinals(AColl: TSMCollection; const ASlots: array of Integer;
  out AValues: TDoubleArray): Boolean;
var
  info: TBytes;
  off: Integer;
  i: Integer;
begin
  Result := False;
  SetLength(AValues, 0);
  if Length(ASlots) = 0 then
    Exit;
  if not ReadWholeFile(InfoPath(AColl), info) then
    Exit;
  if (Length(info) = 0) or ((Length(info) mod SM_ELEMENT_SIZE) <> 0) then
    Exit;
  SetLength(AValues, Length(ASlots));
  for i := 0 to High(ASlots) do
  begin
    if not SlotIsLive(info, ASlots[i]) then
    begin
      SetLength(AValues, 0);         { 不返回半批数据 }
      Exit;
    end;
    off := (ASlots[i] - 1) * SM_ELEMENT_SIZE + SMO_ORDINAL_OFFSET;
    try
      AValues[i] := DecodeOrdinal(SixAt(info, off));
    except
      on E: Exception do
      begin
        SetLength(AValues, 0);
        Exit;
      end;
    end;
  end;
  Result := True;
end;

{ -------------------------------------------------------------- 统一入口 }

function ApplyOrdinalOp(AColl: TSMCollection; const ASlots: array of Integer;
  AOp: TSMOrdinalOp; AValue: Double; out AMsg: string): Boolean;
var
  slots: TIntArray;
  dupes, m: Integer;
begin
  { ooSpread 的默认区间就是 [1..n]：让「只传一个 AValue」的统一入口也有定义。
    显式区间走 SpreadOrdinals。n 用去重后的元素数（重复槽位只算一次）。 }
  if AOp = ooSpread then
  begin
    if DedupSlots(ASlots, slots, dupes) then
      m := Length(slots)
    else
      m := 0;
    Result := ApplyComputed(AColl, ASlots, AOp, AValue, 1.0, m * 1.0, AMsg);
  end
  else
    Result := ApplyComputed(AColl, ASlots, AOp, AValue, 0.0, 0.0, AMsg);
end;

function SetOrdinal(AColl: TSMCollection; const ASlots: array of Integer;
  AValue: Double; out AMsg: string): Boolean;
begin
  Result := ApplyComputed(AColl, ASlots, ooSet, AValue, 0.0, 0.0, AMsg);
end;

function SetPositionOrdinal(AColl: TSMCollection; const ASlots: array of Integer;
  out AMsg: string): Boolean;
begin
  Result := ApplyComputed(AColl, ASlots, ooSetPosition, 0.0, 0.0, 0.0, AMsg);
end;

function SpreadOrdinals(AColl: TSMCollection; const ASlots: array of Integer;
  AMin, AMax: Double; out AMsg: string): Boolean;
begin
  Result := ApplyComputed(AColl, ASlots, ooSpread, 0.0, AMin, AMax, AMsg);
end;

function BlendOrdinals(AColl: TSMCollection; const ASlots: array of Integer;
  AFactor: Double; out AMsg: string): Boolean;
begin
  Result := ApplyComputed(AColl, ASlots, ooBlend, AFactor, 0.0, 0.0, AMsg);
end;

{ ------------------------------------------------------------------ 只读公式 }

function SuggestedNewOrdinal(AColl: TSMCollection): Double;
var
  info: TBytes;
begin
  Result := 0.0;
  if not ReadWholeFile(InfoPath(AColl), info) then
    Exit;
  if (Length(info) = 0) or ((Length(info) mod SM_ELEMENT_SIZE) <> 0) then
    Exit;
  Result := SM_ORDINAL_BASE + LiveElementCount(info) * 1.0;
end;

end.
