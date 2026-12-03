unit smderived;
{ 调度「派生缓存」的公共更新逻辑（P4 / P7 / P9 共用）。

  本单元只管两个文件，不碰元素记录、不碰 history、不碰 UI：
    <root>\info\repetitions.dat   4 字节/槽位（int32）
    <root>\info\workload.dat      8 字节/天

  ══════════════════════════════════════════════════════════════════════════
  一、repetitions.dat
  ══════════════════════════════════════════════════════════════════════════
    index = 槽位号 - 1，值（任务书/测试口径，见 P0_SCHED_WRITEBACK.md §2）：
      已排程 -> interval + 1
      无排程（pending / Done 退役）-> 0
    文件没有文件头；长度 = 记录数 × 4；不够长时补 0 扩展。

    本单元的写路径**直接复用** smcommands.ReadRepetitionsEx / WriteRepetitionsEx
    （任务书要求：能复用就不要重写），只在「补长 + 设值」这一层做文章。

  ══════════════════════════════════════════════════════════════════════════
  二、workload.dat
  ══════════════════════════════════════════════════════════════════════════
    8 字节/天，无文件头：
      +0 u16 该日到期的 Item 数
      +2 u16 该日到期的 Topic 数
      +4 u32 未用（原版恒 0）
    第 d 天 = 集合首日 + d，首日 = ElementInfo.dat 第 1 条记录的 +20（取整）。
    原版语义（P0 报告 §1.1 的 I1/I2 逐字节证据）：
      评分/重复：旧到期日 −1、新到期日 +1（不是「评分当天 +1」）
      Done     ：只做旧到期日 −1
    文件不够长时补零扩展到那一天（原版也是只在末尾增长）。

  ══════════════════════════════════════════════════════════════════════════
  三、两阶段提交
  ══════════════════════════════════════════════════════════════════════════
    DerivedCommitFile 与 smcommands.CommitBytes / smextract.CommitFiles 同一套做法：
    先写 <path>.smdertmp，再删旧文件、再改名。临时后缀单独一个，避免互相踩。

  边界：workload.dat / repetitions.dat 的长度不是记录尺寸整数倍时**拒绝**操作
  （返回 False + 原因），绝不静默截断。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, DateUtils,
  smcollection, smsched, smcommands;

const
  SM_DERIVED_INFO_DIR   = 'info';
  SM_DERIVED_REPS_FILE  = 'repetitions.dat';
  SM_DERIVED_WORK_FILE  = 'workload.dat';
  SM_DERIVED_REP_SIZE   = 4;      { int32 }
  SM_DERIVED_WORK_DAY   = 8;      { 8 字节/天 }
  SM_DERIVED_WORK_MAX   = 65535;  { 计数是 u16 }
  SM_DERIVED_TMP_SUFFIX = '.smdertmp';

  { DerivedApplyWorkloadDelta 的 AElementType：Item 落 +0，Topic 落 +2。
    这里直接用 smsched.SM_TYPE_ITEM / SM_TYPE_TOPIC，避免第二套枚举。 }

{ ---- 路径 ---- }
function DerivedInfoPath(AColl: TSMCollection; const AFile: string): string;
function DerivedRepetitionsPath(AColl: TSMCollection): string;
function DerivedWorkloadPath(AColl: TSMCollection): string;

{ ---- 日期换算 ---- }
{ 集合首日 = ElementInfo.dat 第 1 条记录 +20 的整数天；读不到返回 0。 }
function DerivedFirstDay(AColl: TSMCollection): TDateTime;
{ ADate（0 = 现在）相对首日的 0-based 天数；首日未知返回 -1。 }
function DerivedDayIndexOf(AColl: TSMCollection; ADate: TDateTime): Integer;

{ ---- 文件小工具 ---- }
{ 读整个文件；文件不存在 -> 空数组 + True。 }
function DerivedReadFile(const APath: string; out AData: TBytes;
  out AMsg: string): Boolean;
{ 两阶段写整个文件（空数组也合法）。 }
function DerivedCommitFile(const APath: string; const AData: TBytes;
  out AMsg: string): Boolean;

{ ---- repetitions.dat ---- }
{ 读成 int32 字节流（经 smcommands.ReadRepetitionsEx，不重复解析格式）。 }
function DerivedRepetitionsBytes(AColl: TSMCollection; out AData: TBytes;
  out AMsg: string): Boolean;
{ 在 AData 上把第 Slot 项设成值：AInterval < 0 -> 0；否则 interval + 1。
  数组不够长时补 0 扩到 Slot 项。纯内存，不写盘。 }
procedure DerivedApplyRepetition(var AData: TBytes; Slot, AInterval: Integer);
{ 任务书签名：读-改-两阶段提交。返回 False 时 AMsg 里是原因。 }
function DerivedSetRepetitions(AColl: TSMCollection; Slot, AInterval: Integer;
  out AMsg: string): Boolean;

{ 同 DerivedSetRepetitions，但不返回原因。
  给「内容创建路径」用：那里是在两阶段提交成功之后顺手更新派生缓存，
  失败不该阻断主流程，调用点也不需要多一个局部变量。 }
procedure DerivedSetRepetitionsQuiet(AColl: TSMCollection; Slot, AInterval: Integer);

{ ---- workload.dat ---- }
{ 读成字节流；文件不存在 -> 空数组 + True；长度非法 -> False。 }
function DerivedLoadWorkload(AColl: TSMCollection; out AData: TBytes;
  out AMsg: string): Boolean;
{ 给第 ADayIndex 天（0 = 首日）的 Item/Topic 计数加 ADelta（可负）。
  ADayIndex < 0 -> False + 原因（调用方跳过，不当成错误）。
  文件不够长补 0 到那一天；计数夹在 [0, 65535]。纯内存，不写盘。 }
function DerivedApplyWorkloadDelta(var AData: TBytes; ADayIndex, ADelta,
  AElementType: Integer; out AMsg: string): Boolean;
{ 任务书签名：读-改-两阶段提交。ADayIndex < 0 时也返回 False + 原因。 }
function DerivedBumpWorkload(AColl: TSMCollection; ADayIndex, ADelta,
  AElementType: Integer; out AMsg: string): Boolean;

{ ★ 2026-12-03 定论：`info/repetitions.dat` 的语义

  `repetitions.dat[slot-1]` **不是「interval + 1」**，而是
  **绝对的集合日号** = 上次复习的日号 + interval。
  日号从 1 起，第 0 天 = `ElementInfo.dat` 第 0 条记录的 `+20`。

  为什么以前会以为它是 interval+1：
    EXTEST 里所有活元素的上次复习日号**都恰好是 1**，于是
    `1 + interval` 与 `interval + 1` 数值完全重合，两种口径在那份数据上分不开。
    （我逐条核算过 EXTEST 的 10 个活元素：last 日号全是 1。）

  判别证据：
    · 原版在第 12 天做一次重复，得到 `repetitions[6] = 12`（不是 3）
    · 研究任务 A2 的 10 批 Topic 重复全部成立 `repetitions = 12 + new_interval`
  两个口径只在「上次复习日号 = 1」时才相同。

  `DerivedRepetitionDayBase` 就是「本次复习发生在哪一天」。
  默认 1（与 EXTEST 那些元素的旧行为兼容）。
  **调用方知道今天的日号时应当先设置它**，例如：
      DerivedRepetitionDayBase := (今天 - 第0天) + 1;
}
var
  DerivedRepetitionDayBase: Integer = 1;

implementation

{ ------------------------------------------------------------- 小工具 }

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Move(D[Off], Result, SizeOf(LongInt));
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
begin
  Move(Value, D[Off], SizeOf(LongInt));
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

function GetF64(const D: TBytes; Off: Integer): Double; inline;
begin
  Move(D[Off], Result, SizeOf(Double));
end;

function DerivedInfoPath(AColl: TSMCollection; const AFile: string): string;
begin
  Result := IncludeTrailingPathDelimiter(AColl.Root) + SM_DERIVED_INFO_DIR +
    PathDelim + AFile;
end;

function DerivedRepetitionsPath(AColl: TSMCollection): string;
begin
  Result := DerivedInfoPath(AColl, SM_DERIVED_REPS_FILE);
end;

function DerivedWorkloadPath(AColl: TSMCollection): string;
begin
  Result := DerivedInfoPath(AColl, SM_DERIVED_WORK_FILE);
end;

{ ------------------------------------------------------------- 日期换算 }

function DerivedFirstDay(AColl: TSMCollection): TDateTime;
var
  path: string;
  data: TBytes;
  st: TFileStream;
  v: Double;
begin
  Result := 0;
  if AColl = nil then
    Exit;
  path := DerivedInfoPath(AColl, 'ElementInfo.dat');
  if not FileExists(path) then
    Exit;
  try
    st := TFileStream.Create(path, fmOpenRead or fmShareDenyNone);
    try
      if st.Size < SM_ELEMENT_SIZE then
        Exit;
      SetLength(data, SM_ELEMENT_SIZE);
      st.ReadBuffer(data[0], SM_ELEMENT_SIZE);
    finally
      st.Free;
    end;
  except
    Exit;
  end;
  v := GetF64(data, SM_CREATED_OFFSET);
  if v < 1 then
    Exit;
  Result := Int(v);
end;

function DerivedDayIndexOf(AColl: TSMCollection; ADate: TDateTime): Integer;
var
  first, d: TDateTime;
begin
  Result := -1;
  if AColl = nil then
    Exit;
  first := DerivedFirstDay(AColl);
  if first <= 0 then
    Exit;
  if ADate <= 0 then
    d := Now
  else
    d := ADate;
  if d < first then
    Exit;
  Result := Trunc(Int(d) - first);
end;

{ ------------------------------------------------------------- 文件小工具 }

function DerivedReadFile(const APath: string; out AData: TBytes;
  out AMsg: string): Boolean;
var
  st: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  AMsg := '';
  if not FileExists(APath) then
  begin
    { 文件不存在 = 空集合的合法形态（与 smcommands.ReadRepetitions 同一口径） }
    Result := True;
    Exit;
  end;
  try
    st := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(AData, st.Size);
      if st.Size > 0 then
        st.ReadBuffer(AData[0], st.Size);
    finally
      st.Free;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      SetLength(AData, 0);
      AMsg := 'cannot read ' + APath + ': ' + E.Message;
    end;
  end;
end;

function DerivedCommitFile(const APath: string; const AData: TBytes;
  out AMsg: string): Boolean;
var
  tmp: string;
  fs: TFileStream;
begin
  Result := False;
  AMsg := '';
  tmp := APath + SM_DERIVED_TMP_SUFFIX;
  try
    if FileExists(tmp) then
      DeleteFile(tmp);
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(AData) > 0 then
        fs.WriteBuffer(AData[0], Length(AData));
    finally
      fs.Free;
    end;
    if FileExists(APath) then
      if not DeleteFile(APath) then
      begin
        AMsg := 'cannot remove the old ' + APath;
        DeleteFile(tmp);
        Exit;
      end;
    if not RenameFile(tmp, APath) then
    begin
      AMsg := 'cannot rename ' + tmp;
      Exit;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AMsg := APath + ': ' + E.Message;
      if FileExists(tmp) then
        DeleteFile(tmp);
    end;
  end;
end;

{ ------------------------------------------------------- repetitions.dat }

function DerivedRepetitionsBytes(AColl: TSMCollection; out AData: TBytes;
  out AMsg: string): Boolean;
var
  vals: TIntArray;
  i: Integer;
begin
  Result := False;
  SetLength(AData, 0);
  AMsg := '';
  if AColl = nil then
  begin
    AMsg := 'no collection';
    Exit;
  end;
  if not smcommands.ReadRepetitionsEx(AColl, vals, AMsg) then
  begin
    AMsg := 'info\' + SM_DERIVED_REPS_FILE + ': ' + AMsg;
    Exit;
  end;
  SetLength(AData, Length(vals) * SM_DERIVED_REP_SIZE);
  for i := 0 to High(vals) do
    PutI32(AData, i * SM_DERIVED_REP_SIZE, vals[i]);
  Result := True;
end;

procedure DerivedApplyRepetition(var AData: TBytes; Slot, AInterval: Integer);
var
  need, oldLen, v: Integer;
begin
  if Slot < 1 then
    Exit;
  need := Slot * SM_DERIVED_REP_SIZE;
  if Length(AData) < need then
  begin
    oldLen := Length(AData);
    SetLength(AData, need);
    FillChar(AData[oldLen], need - oldLen, 0);
  end;
  if AInterval < 0 then
    v := 0                     { 没有排程：pending / Done 退役 }
  else
    v := DerivedRepetitionDayBase + AInterval;   { 绝对日号 = 上次复习日号 + interval }
  PutI32(AData, (Slot - 1) * SM_DERIVED_REP_SIZE, v);
end;

function DerivedSetRepetitions(AColl: TSMCollection; Slot, AInterval: Integer;
  out AMsg: string): Boolean;
var
  vals: TIntArray;
  i, n: Integer;
begin
  Result := False;
  AMsg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    AMsg := 'no collection / bad slot';
    Exit;
  end;
  if not smcommands.ReadRepetitionsEx(AColl, vals, AMsg) then
  begin
    AMsg := 'info\' + SM_DERIVED_REPS_FILE + ': ' + AMsg;
    Exit;
  end;
  n := Length(vals);
  if Slot > n then
  begin
    SetLength(vals, Slot);
    for i := n to Slot - 1 do
      vals[i] := 0;
  end;
  if AInterval < 0 then
    vals[Slot - 1] := 0
  else
    vals[Slot - 1] := DerivedRepetitionDayBase + AInterval;   { 绝对日号 }
  { 写盘直接复用 smcommands（两阶段提交 + 结构校验都在那边，不重写第二套） }
  Result := smcommands.WriteRepetitionsEx(AColl, vals, AMsg);
end;


procedure DerivedSetRepetitionsQuiet(AColl: TSMCollection; Slot, AInterval: Integer);
var
  ignored: string;
begin
  try
    DerivedSetRepetitions(AColl, Slot, AInterval, ignored);
  except
    { 派生缓存写不进去不该打断调用方的主流程 }
  end;
end;

{ ---------------------------------------------------------- workload.dat }

function DerivedLoadWorkload(AColl: TSMCollection; out AData: TBytes;
  out AMsg: string): Boolean;
begin
  Result := False;
  SetLength(AData, 0);
  AMsg := '';
  if AColl = nil then
  begin
    AMsg := 'no collection';
    Exit;
  end;
  if not DerivedReadFile(DerivedWorkloadPath(AColl), AData, AMsg) then
    Exit;
  if (Length(AData) mod SM_DERIVED_WORK_DAY) <> 0 then
  begin
    AMsg := Format('info\%s is %d bytes, not a multiple of %d; refusing to touch it',
      [SM_DERIVED_WORK_FILE, Length(AData), SM_DERIVED_WORK_DAY]);
    SetLength(AData, 0);
    Exit;
  end;
  Result := True;
end;

function DerivedApplyWorkloadDelta(var AData: TBytes; ADayIndex, ADelta,
  AElementType: Integer; out AMsg: string): Boolean;
var
  need, oldLen, off, v: Integer;
begin
  Result := False;
  AMsg := '';
  if ADelta = 0 then
  begin
    Result := True;
    Exit;
  end;
  if ADayIndex < 0 then
  begin
    AMsg := Format('day index %d is before the collection first day; ' +
      'workload.dat not touched', [ADayIndex]);
    Exit;
  end;
  need := (ADayIndex + 1) * SM_DERIVED_WORK_DAY;
  if Length(AData) < need then
  begin
    oldLen := Length(AData);
    SetLength(AData, need);
    FillChar(AData[oldLen], need - oldLen, 0);
  end;
  if AElementType = SM_TYPE_ITEM then
    off := ADayIndex * SM_DERIVED_WORK_DAY          { +0 Item }
  else
    off := ADayIndex * SM_DERIVED_WORK_DAY + 2;     { +2 Topic }
  v := GetU16(AData, off);
  Inc(v, ADelta);
  if v < 0 then
    v := 0
  else if v > SM_DERIVED_WORK_MAX then
    v := SM_DERIVED_WORK_MAX;
  PutU16(AData, off, Word(v));
  Result := True;
end;

function DerivedBumpWorkload(AColl: TSMCollection; ADayIndex, ADelta,
  AElementType: Integer; out AMsg: string): Boolean;
var
  data: TBytes;
begin
  Result := False;
  AMsg := '';
  if not DerivedLoadWorkload(AColl, data, AMsg) then
    Exit;
  if not DerivedApplyWorkloadDelta(data, ADayIndex, ADelta, AElementType, AMsg) then
    Exit;
  Result := DerivedCommitFile(DerivedWorkloadPath(AColl), data, AMsg);
end;

end.
