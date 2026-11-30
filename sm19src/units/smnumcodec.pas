unit smnumcodec;
{ SuperMemo 19 元素记录里的两种 6 字节实数编解码。

  本单元是 tools\sm_afactor.py 与 tools\sm_ordinal.py 的 Pascal 对侧实现，
  只做纯计算，不碰任何文件。

  ── AF（A-Factor），info\ElementInfo.dat +28 .. +33 ────────────────────
    +28   E            指数字节，偏置 129
    +29   f0..f4       39 位尾数，小端（+29 是最低字节）
                       bit39 = 符号位，落在 +33 的 bit7

    value = (-1)^sign * (1 + f / 2^39) * 2^(E-129)
    全 0 六字节 = 0.0（字段从未初始化）

  这是 Borland Real48 / MBF-40 的"指数在前 + 尾数小端"换位版，不是教材里
  "5 字节尾数 + 指数在最后"的布局。判据是三条互相独立的实测：

    * 每个未动过的元素都带 81 9A 99 99 99 19，解得 1.2 —— SM-19 的默认 A-Factor；
    * 每个新建 Item 带 82 14 AE 47 E1 7A，解得 3.92；
    * 相邻字段 +34 用同一编码，81 00 00 00 00 00 / 82 00 00 00 00 00 /
      82 00 00 00 00 40 / 83 00 00 00 00 00 恰好是 1 / 2 / 3 / 4 这样的整数。
      尾数全 0 解成 1.0 同时钉死了偏置 129 和"隐含前导 1"两点；换成
      (0 + f)*2^(E-128) 的写法会要求 1.0 存成 ...00 80，被实测排除。

  ── ordinal（元素序号），info\ElementInfo.dat +103 .. +108 ────────────
    +103        E      指数，偏置 129
    +104..+108  M      40 位无符号尾数，小端（+104 最低字节，+108 最高字节）

    value = (1 + M / 2^39) * 2^(E-129)
    全 0 = 0.0；没有符号位，原版拒绝负序号。

  SuperMemoAssistant 把这个字段切成 ordinal[5]（+103..+107）+ unknownbyte21
  （+108）。那个切法把小端尾数里最高、最粗的 8 位切掉了，于是 4.0 和 4.5
  读成同一个数，得出"多个元素序号相同"的假象。真实长度是 6 字节。

  ── 精度 ────────────────────────────────────────────────────────────
  解码用整数乘 2 的幂（Scale2），不经过 Power/Exp/Ln，所以结果与 Python 侧
  完全一致（bit-for-bit），不会因为 exp(y*ln2) 的舍入差 1 LSB。
  编码按"尾数 39 位、四舍五入（.5 向上）"实现，与 sm19.exe 写出的字节相同。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

const
  { 两个字段的长度都是 6 字节：1 字节指数 + 5 字节尾数 }
  SM_NUM_SIZE = 6;

  { 指数偏置；E=129 表示 2^0 }
  SM_NUM_EXP_BIAS = 129;

  { 尾数有效位数：5 字节 = 40 位，其中 AF 的最高位是符号 }
  SM_NUM_FRAC_BITS = 39;

  { 2^39，尾数分数的分母；Double 能精确表示 }
  SM_NUM_FRAC_ONE = 549755813888.0;

  { 尾数 39 位的掩码（$7F FF FF FF FF）与符号位（$80 00 00 00 00） }
  SM_NUM_FRAC_MASK = $7FFFFFFFFF;
  SM_NUM_SIGN_BIT  = $8000000000;

  { 6 字节字段在 118 字节元素记录里的偏移 }
  SM_AF_OFFSET      = 28;
  SM_AF2_OFFSET     = 34;   { 同编码，语义未定，实测恒为 1.0 / 0.0 }
  SM_ORDINAL_OFFSET = 103;

  { 原版新建元素时的默认 A-Factor }
  AF_DEFAULT_TOPIC = 1.2;    { Topic / Concept }
  AF_DEFAULT_ITEM  = 3.92;   { Item }

type
  ESMNumCodecError = class(Exception);

{ A-Factor：Real48 但指数在前。Raw 取 Raw[0..5]，多给的字节忽略。 }
function DecodeAF(const Raw: array of Byte): Double;

{ A-Factor 编码，返回 6 字节。Value=0 或 NaN 时返回全 0（= 字段未初始化）。 }
function EncodeAF(Value: Double): TBytes;

{ ordinal：1 字节指数 + 40 位无符号尾数，小端。 }
function DecodeOrdinal(const Raw: array of Byte): Double;

{ ordinal 编码，返回 6 字节。Value=0 返回全 0；负数抛 ESMNumCodecError
  （原版也拒绝负序号）。 }
function EncodeOrdinal(Value: Double): TBytes;

{ 固定样本自测：AF 与 ordinal 逐字节比对编码结果 + 解码回读 + 随机往返。
  全部通过返回 True，Report 里是 ASCII 明细（可以安全塞进 TStringList）。 }
function SelfTest(out Report: TStringList): Boolean;

{ 6 字节转 "81 9A 99 99 99 19"，日志用 }
function HexOf(const B: array of Byte): string;

implementation

{ Double 版 Max，自己写：System/Math 里的 Max 有整数/浮点多份重载，
  跨单元引用时容易歧义。 }
function DMax(A, B: Double): Double;
begin
  if A >= B then
    Result := A
  else
    Result := B;
end;

{ 乘 / 除以 2 的整数次幂。只用 * 和 * 0.5（0.5 是精确的 2 的幂），
  所以不引入任何舍入误差——这一点是与 Python 侧逐位对齐的关键。 }
function Scale2(X: Double; E: Integer): Double;
begin
  Result := X;
  while E > 0 do
  begin
    Result := Result * 2.0;
    Dec(E);
  end;
  while E < 0 do
  begin
    Result := Result * 0.5;
    Inc(E);
  end;
end;

{ 把 Raw[1..5] 拼成 40 位无符号整数（小端）。必须用 QWord 位运算，
  否则 0xFF 在 Byte 当整数用时会被当成负数。 }
function ReadMant40(const Raw: array of Byte): QWord;
var
  i: Integer;
begin
  Result := 0;
  for i := 5 downto 1 do
    Result := (Result shl 8) or QWord(Raw[i]);
end;

{ 把 40 位无符号整数拆回 Dst[1..5]（小端） }
procedure WriteMant40(var Dst: TBytes; Mant: QWord);
var
  i: Integer;
begin
  for i := 1 to 5 do
  begin
    Dst[i] := Byte(Mant and $FF);
    Mant := Mant shr 8;
  end;
end;

function AllZero(const Raw: array of Byte): Boolean;
var
  i: Integer;
begin
  Result := True;
  for i := 0 to SM_NUM_SIZE - 1 do
    if Raw[i] <> 0 then
      Exit(False);
end;

function HexOf(const B: array of Byte): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to Length(B) - 1 do
  begin
    if i > 0 then
      Result := Result + ' ';
    Result := Result + IntToHex(B[i], 2);
  end;
end;

function DecodeAF(const Raw: array of Byte): Double;
var
  exp: Integer;
  mant: QWord;
  frac: Double;
  sgn: Double;
begin
  if Length(Raw) < SM_NUM_SIZE then
    raise ESMNumCodecError.CreateFmt('DecodeAF needs %d bytes, got %d',
      [SM_NUM_SIZE, Length(Raw)]);
  if AllZero(Raw) then
    Exit(0.0);

  exp := Raw[0];
  mant := ReadMant40(Raw);
  if (mant and QWord(SM_NUM_SIGN_BIT)) <> 0 then
    sgn := -1.0
  else
    sgn := 1.0;
  frac := Double(mant and QWord(SM_NUM_FRAC_MASK)) / SM_NUM_FRAC_ONE;
  Result := sgn * (1.0 + frac) * Scale2(1.0, exp - SM_NUM_EXP_BIAS);
end;

function EncodeAF(Value: Double): TBytes;
var
  x: Double;
  exp: Integer;
  mant: QWord;
  neg: Boolean;
begin
  SetLength(Result, SM_NUM_SIZE);
  FillChar(Result[0], SM_NUM_SIZE, 0);
  if (Value = 0.0) or (Value <> Value) then   { 0 或 NaN -> 字段未初始化 }
    Exit;

  neg := Value < 0.0;
  x := Abs(Value);
  exp := SM_NUM_EXP_BIAS;
  while x >= 2.0 do
  begin
    x := x * 0.5;
    Inc(exp);
  end;
  while x < 1.0 do
  begin
    x := x * 2.0;
    Dec(exp);
  end;

  { 尾数四舍五入（.5 向上）。x-1 与 2^39 都是精确运算，y 不会带上误差。 }
  mant := QWord(Trunc((x - 1.0) * SM_NUM_FRAC_ONE + 0.5));
  if mant >= QWord(SM_NUM_SIGN_BIT) then      { 进位到下一个 2 的幂 }
  begin
    mant := 0;
    Inc(exp);
  end;
  if (exp < 0) or (exp > 255) then
    raise ESMNumCodecError.CreateFmt('A-Factor out of Real48 range: %g', [Value]);
  if neg then
    mant := mant or QWord(SM_NUM_SIGN_BIT);

  Result[0] := Byte(exp);
  WriteMant40(Result, mant);
end;

function DecodeOrdinal(const Raw: array of Byte): Double;
var
  exp: Integer;
  mant: QWord;
begin
  if Length(Raw) < SM_NUM_SIZE then
    raise ESMNumCodecError.CreateFmt('DecodeOrdinal needs %d bytes, got %d',
      [SM_NUM_SIZE, Length(Raw)]);
  exp := Raw[0];
  mant := ReadMant40(Raw);
  if (exp = 0) and (mant = 0) then
    Exit(0.0);
  Result := (1.0 + Double(mant) / SM_NUM_FRAC_ONE) * Scale2(1.0, exp - SM_NUM_EXP_BIAS);
end;

function EncodeOrdinal(Value: Double): TBytes;
var
  x: Double;
  exp: Integer;
  mant: QWord;
begin
  SetLength(Result, SM_NUM_SIZE);
  FillChar(Result[0], SM_NUM_SIZE, 0);
  if (Value <> Value) or (Abs(Value) > 1.0E300) then
    raise ESMNumCodecError.Create('ordinal must be a finite number');
  if Value < 0.0 then
    raise ESMNumCodecError.CreateFmt('negative ordinal rejected: %g', [Value]);
  if Value = 0.0 then
    Exit;

  x := Value;
  exp := SM_NUM_EXP_BIAS;
  while x >= 2.0 do
  begin
    x := x * 0.5;
    Inc(exp);
  end;
  while x < 1.0 do
  begin
    x := x * 2.0;
    Dec(exp);
  end;

  mant := QWord(Trunc((x - 1.0) * SM_NUM_FRAC_ONE + 0.5));
  if mant >= QWord(SM_NUM_SIGN_BIT) then
  begin
    mant := 0;
    Inc(exp);
  end;
  if (exp < 0) or (exp > 255) then
    raise ESMNumCodecError.CreateFmt('ordinal out of 6-byte range: %g', [Value]);

  Result[0] := Byte(exp);
  WriteMant40(Result, mant);
end;

{ ------------------------------------------------------------------ 自测 }

type
  TByte6 = array[0..5] of Byte;

  TNumCase = record
    Value: Double;
    Hex: TByte6;
  end;

const
  { 任务书给定的固定样本：值 -> sm19.exe 实际写出的 6 字节 }
  ORD_CASES: array[0..12] of TNumCase = (
    (Value: 0.0;        Hex: ($00, $00, $00, $00, $00, $00)),
    (Value: 1.0;        Hex: ($81, $00, $00, $00, $00, $00)),
    (Value: 2.0;        Hex: ($82, $00, $00, $00, $00, $00)),
    (Value: 3.0;        Hex: ($82, $00, $00, $00, $00, $40)),
    (Value: 4.0;        Hex: ($83, $00, $00, $00, $00, $00)),
    (Value: 4.5;        Hex: ($83, $00, $00, $00, $00, $10)),
    (Value: 5.0;        Hex: ($83, $00, $00, $00, $00, $20)),
    (Value: 7.0;        Hex: ($83, $00, $00, $00, $00, $60)),
    (Value: 128.0;      Hex: ($88, $00, $00, $00, $00, $00)),
    (Value: 1000.0;     Hex: ($8A, $00, $00, $00, $00, $7A)),
    (Value: 12345.0;    Hex: ($8E, $00, $00, $00, $E4, $40)),
    (Value: 12345.6789; Hex: ($8E, $90, $31, $B7, $E6, $40)),
    (Value: 1000000.0;  Hex: ($94, $00, $00, $00, $24, $74)));

const
  { AF：默认值 + 从 26 个真实集合的 113 条记录里量出来的几个干净短小数 }
  AF_CASES: array[0..6] of TNumCase = (
    (Value: 1.2;    Hex: ($81, $9A, $99, $99, $99, $19)),
    (Value: 3.92;   Hex: ($82, $14, $AE, $47, $E1, $7A)),
    (Value: 1.1905; Hex: ($81, $F2, $D2, $4D, $62, $18)),
    (Value: 0.0;    Hex: ($00, $00, $00, $00, $00, $00)),
    (Value: 1.0;    Hex: ($81, $00, $00, $00, $00, $00)),
    (Value: 2.0;    Hex: ($82, $00, $00, $00, $00, $00)),
    (Value: 6.0;    Hex: ($83, $00, $00, $00, $00, $40)));

const
  { FPC 的浮点常量默认是 Single（-CF32）：写成 `n / 100000.0` 时整个除法会按
    float32 算，结果只剩 24 位有效数字，于是"编码 39 位尾数再解回来"当然零误差。
    自测里必须显式给出 Double 类型的常量，才能真的踩到 39 位尾数的舍入。 }
  RT_DIVISOR: Double = 100000.0;
  RT_DIVISOR_ORD: Double = 7.0;

function Hex6(const B: TBytes): string;
begin
  Result := HexOf(B);
end;

function CaseBytes(const C: TNumCase): TBytes;
var
  j: Integer;
begin
  SetLength(Result, SM_NUM_SIZE);
  for j := 0 to 5 do
    Result[j] := C.Hex[j];
end;

function SelfTest(out Report: TStringList): Boolean;
var
  fails: Integer;
  i: Integer;
  enc, want, neg: TBytes;
  got: Double;
  seed: LongWord;
  worst, err: Double;
  v: Double;
  raised: Boolean;

  procedure Fail(const Msg: string);
  begin
    Inc(fails);
    Report.Add('FAIL ' + Msg);
  end;

  { 编码后逐字节比对，再把样本解回来核对数值 }
  procedure CheckOrdinal(const C: TNumCase);
  var
    bad: Boolean;
    j: Integer;
  begin
    want := CaseBytes(C);
    enc := EncodeOrdinal(C.Value);
    bad := False;
    for j := 0 to 5 do
      if enc[j] <> want[j] then
        bad := True;
    if bad then
      Fail(Format('ordinal %-12g encode -> %-17s want %-17s',
        [C.Value, Hex6(enc), Hex6(want)]))
    else
      Report.Add(Format('ok   ordinal %-12g encode -> %s', [C.Value, Hex6(enc)]));
    got := DecodeOrdinal(want);
    if Abs(got - C.Value) > DMax(Abs(C.Value) * 1e-12, 1e-12) then
      Fail(Format('ordinal %g decode <- %s = %.17g',
        [C.Value, Hex6(want), got]))
    else
      Report.Add(Format('ok   ordinal %-12g decode <- %-17s = %.17g',
        [C.Value, Hex6(want), got]));
  end;

  procedure CheckAF(const C: TNumCase);
  var
    bad: Boolean;
    j: Integer;
  begin
    want := CaseBytes(C);
    enc := EncodeAF(C.Value);
    bad := False;
    for j := 0 to 5 do
      if enc[j] <> want[j] then
        bad := True;
    if bad then
      Fail(Format('AF      %-12g encode -> %-17s want %-17s',
        [C.Value, Hex6(enc), Hex6(want)]))
    else
      Report.Add(Format('ok   AF      %-12g encode -> %s', [C.Value, Hex6(enc)]));
    got := DecodeAF(want);
    if Abs(got - C.Value) > DMax(Abs(C.Value) * 1e-10, 1e-12) then
      Fail(Format('AF %g decode <- %s = %.17g', [C.Value, Hex6(want), got]))
    else
      Report.Add(Format('ok   AF      %-12g decode <- %-17s = %.17g',
        [C.Value, Hex6(want), got]));
  end;

begin
  Report.Clear;
  fails := 0;
  Report.Add('smnumcodec: 6-byte real codec self test');
  Report.Add('  AF      = (-1)^s * (1 + f/2^39) * 2^(E-129),  E at +0, f at +1..+5 LE');
  Report.Add('  ordinal = (1 + M/2^39) * 2^(E-129),         E at +0, M at +1..+5 LE');
  Report.Add('');

  for i := 0 to High(ORD_CASES) do
    CheckOrdinal(ORD_CASES[i]);
  for i := 0 to High(AF_CASES) do
    CheckAF(AF_CASES[i]);

  Report.Add('');
  { 解码 -> 重编码必须还原同样的字节（证明两个方向用的是同一个约定） }
  for i := 0 to High(ORD_CASES) do
  begin
    want := CaseBytes(ORD_CASES[i]);
    enc := EncodeOrdinal(DecodeOrdinal(want));
    if Hex6(enc) <> Hex6(want) then
      Fail('ordinal re-encode ' + Hex6(want) + ' -> ' + Hex6(enc))
    else
      Report.Add('ok   ordinal re-encode ' + Hex6(want));
  end;
  for i := 0 to High(AF_CASES) do
  begin
    want := CaseBytes(AF_CASES[i]);
    enc := EncodeAF(DecodeAF(want));
    if Hex6(enc) <> Hex6(want) then
      Fail('AF re-encode ' + Hex6(want) + ' -> ' + Hex6(enc))
    else
      Report.Add('ok   AF      re-encode ' + Hex6(want));
  end;

  Report.Add('');
  { 往返精度：用 LCG 生成，固定种子，结果可复现（不用 Random 以便跨平台一致） }
  worst := 0.0;
  seed := 19;
  for i := 1 to 5000 do
  begin
    seed := seed * 1103515245 + 12345;
    v := 1.0 + (seed mod 500000) / RT_DIVISOR;     { 1.0 .. 6.0，A-Factor 量程 }
    err := Abs(DecodeAF(EncodeAF(v)) - v) / v;
    if err > worst then
      worst := err;
    if err > 1e-11 then
      Fail('AF roundtrip ' + FloatToStr(v) + ' rel err ' + FloatToStr(err));

    seed := seed * 1103515245 + 12345;
    v := (seed mod 1000000) / RT_DIVISOR_ORD;      { 0 .. 142857，序号量程 }
    err := Abs(DecodeOrdinal(EncodeOrdinal(v)) - v) / DMax(v, 1.0);
    if err > 1e-11 then
      Fail('ordinal roundtrip ' + FloatToStr(v) + ' rel err ' + FloatToStr(err));
  end;
  Report.Add('ok   AF/or ordinal roundtrip 5000 pairs, worst AF relative error ' +
    FloatToStr(worst) + ' (39-bit tail, 1 LSB ~ 1.8e-12)');

  { 边界：负 AF 要能编码（符号位在 +5 的 bit7），负序号要被拒绝 }
  neg := EncodeAF(-2.0);
  if (neg[0] <> $82) or ((neg[5] and $80) = 0) then
    Fail('AF -2.0 -> ' + Hex6(neg) + ' (sign bit expected at +5 bit7)')
  else if Abs(DecodeAF(neg) + 2.0) > 1e-12 then
    Fail('AF -2.0 decode = ' + FormatFloat('0.##########', DecodeAF(neg)))
  else
    Report.Add('ok   AF      -2.0 -> ' + Hex6(neg) + ' (sign bit at +5 bit7)');

  raised := False;
  try
    enc := EncodeOrdinal(-1.0);
  except
    on E: ESMNumCodecError do
      raised := True;
  end;
  if raised then
    Report.Add('ok   ordinal -1.0 rejected (ESMNumCodecError)')
  else
    Fail('negative ordinal must be rejected, got ' + Hex6(enc));

  Report.Add('');
  if fails = 0 then
    Report.Add(Format('RESULT: OK (%d fixed samples, 5000 roundtrips)',
      [Length(ORD_CASES) + Length(AF_CASES)]))
  else
    Report.Add(Format('RESULT: %d FAILURE(S)', [fails]));
  Result := fails = 0;
end;

end.
