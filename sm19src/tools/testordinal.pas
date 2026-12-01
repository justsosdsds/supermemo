program testordinal;
{ smordinal.pas（SM-19 ordinal / +103..+108）端到端测试。

  编译：  cd tools
          fpc.exe -Mobjfpc -Sh -Fu"..\units" -FUordobj -FE. testordinal.pas
  运行：  testordinal.exe [源集合路径] [工作副本路径]
          源默认 = C:\supermemo\systems\EXTEST（**只读**，绝不写它）
          副本默认 = C:\sm19probe\R2_W2_testordinal_<时间戳>（唯一命名，已存在则加 _2/_3）
          也可以显式给第二个参数覆盖目标目录。

  覆盖：
    1. ReadOrdinal / ReadOrdinals：EXTEST 副本 slot 1..11 读出 0..10，
       与「直接从文件字节解码」独立对照；空槽 / 越界 / 空列表的边界。
       顺带核对 SuggestedNewOrdinal = 10000 + 11 = 10011（ORDINAL_MECHANISM.md §3）。
    2. SetOrdinal(777)：所有选中元素 -> 777；**逐字节 diff 只有 +103..+108 变**；
       原始 6 字节 = 8A 00 00 00 40 42（R11 实测原版写出的字节）；
       priority.sub 前后 SHA-256 相同。
    3. SetPositionOrdinal：1..11；另外验证「第 i 个选中元素 -> i」的口径。
    4. SpreadOrdinals【推断】：落在 [AMin,AMax] 内、首尾正确、单元素取中点、
       区间写反自动交换、负区间被拒且文件不变。
    5. BlendOrdinals【推断】：按 new = old + (pos-old)*factor 验证；
       factor=0 逐字节不变，factor=1 等价于 SetPositionOrdinal，factor 越界被拒。
    6. 边界：空列表 / 越界槽位 / 空槽 / 负值 / 重复槽位；失败时文件一个字节都不变。

  不启动原版、不碰 C:\supermemo\systems\、不 git commit。
  报告写到 exe 同目录 testordinal_out.txt（UTF-8），并回显到 stdout。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils,
  smcollection, smwrite, smordinal, smnumcodec;

const
  SRC_DEFAULT = 'C:\supermemo\systems\EXTEST';
  PROBE_ROOT  = 'C:\sm19probe';
  LIVE_SLOTS  = 11;             { EXTEST：slot 1..11 活，slot 12/13 空槽 }

var
  outDir: string;
  coll: TSMCollection;
  eiPath: string;
  prioPath: string;
  Report: TStringList;
  checks: Integer = 0;
  failures: Integer = 0;

{ SHA-256 在下面实现；FileSha 先用到，所以前置声明 }
function Sha256Hex(const Data: TBytes): string; forward;

{ ------------------------------------------------------------ 基础工具 }

procedure Ok(const What: string);
begin
  Inc(checks);
  Report.Add('  ok   ' + What);
end;

procedure Fail(const What: string);
begin
  Inc(checks);
  Inc(failures);
  Report.Add('  FAIL ' + What);
end;

procedure EmitUtf8(const FileName, Text: string);
var
  fs: TFileStream;
begin
  { 本文件是 UTF-8 源码，FPC 在 {$H+} 下把字符串字面量按系统代码页原样
    保存在 AnsiString 里（字节不变），所以这里**直接写字节**就是 UTF-8。
    不要再套 UTF8Encode：那会把 UTF-8 字节当成 GBK 再转一次（双重编码）。 }
  fs := TFileStream.Create(FileName, fmCreate);
  try
    if Length(Text) > 0 then
      fs.WriteBuffer(Text[1], Length(Text));
  finally
    fs.Free;
  end;
end;

procedure MakeDir(const Dir: string);
begin
  if Dir = '' then
    Exit;
  if DirectoryExists(Dir) then
    Exit;
  MakeDir(ExtractFileDir(ExcludeTrailingPathDelimiter(Dir)));
  if not CreateDir(Dir) then
    if not DirectoryExists(Dir) then
      raise Exception.Create('cannot create ' + Dir);
end;

function CopyFileTo(const Src, Dst: string): Boolean;
var
  fi, fo: TFileStream;
begin
  Result := False;
  fi := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
  try
    fo := TFileStream.Create(Dst, fmCreate);
    try
      fo.CopyFrom(fi, 0);
      Result := True;
    finally
      fo.Free;
    end;
  finally
    fi.Free;
  end;
end;

procedure CopyTree(const Src, Dst: string);
var
  sr: TSearchRec;
  s, d: string;
begin
  MakeDir(Dst);
  if FindFirst(IncludeTrailingPathDelimiter(Src) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      s := IncludeTrailingPathDelimiter(Src) + sr.Name;
      d := IncludeTrailingPathDelimiter(Dst) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        CopyTree(s, d)
      else
      begin
        MakeDir(ExtractFileDir(d));
        if not CopyFileTo(s, d) then
          raise Exception.CreateFmt('copy failed: %s -> %s', [s, d]);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function ReadAll(const FileName: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(FileName) then
    Exit;
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

function FileSha(const FileName: string): string;
begin
  Result := '';
  if not FileExists(FileName) then
    Exit;
  Result := Sha256Hex(ReadAll(FileName));
end;

function BytesOfStr(const S: AnsiString): TBytes;
var
  i: Integer;
begin
  SetLength(Result, Length(S));
  for i := 1 to Length(S) do
    Result[i - 1] := Ord(S[i]);
end;

function BytesHex(const B: TBytes; From, Count: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := From to From + Count - 1 do
  begin
    if i > From then
      Result := Result + ' ';
    if (i >= 0) and (i < Length(B)) then
      Result := Result + IntToHex(B[i], 2);
  end;
end;

function SlotsRange(AFirst, ACount: Integer): TIntArray;
var
  i: Integer;
begin
  SetLength(Result, ACount);
  for i := 0 to ACount - 1 do
    Result[i] := AFirst + i;
end;

function MakeSlots(const A: array of Integer): TIntArray;
var
  i: Integer;
begin
  SetLength(Result, Length(A));
  for i := 0 to High(A) do
    Result[i] := A[i];
end;

{ 直接从文件字节解码 ordinal —— 刻意不走 smordinal，作为独立对照 }
function RawOrdinalAt(const Data: TBytes; ASlot: Integer): Double;
var
  six: TBytes;
  off: Integer;
begin
  SetLength(six, SM_NUM_SIZE);
  off := (ASlot - 1) * SM_ELEMENT_SIZE + smordinal.SMO_ORDINAL_OFFSET;
  Move(Data[off], six[0], SM_NUM_SIZE);
  Result := DecodeOrdinal(six);
end;

procedure CheckRawOrdinal(const Data: TBytes; ASlot: Integer; Want: Double;
  const What: string);
var
  got: Double;
begin
  got := RawOrdinalAt(Data, ASlot);
  if Abs(got - Want) <= 1e-9 * (1.0 + Abs(Want)) then
    Ok(Format('%s: slot %d ordinal = %.12g (want %.12g)', [What, ASlot, got, Want]))
  else
    Fail(Format('%s: slot %d ordinal = %.12g, want %.12g',
      [What, ASlot, got, Want]));
end;

{ 整个 ElementInfo.dat 的逐字节 diff：允许变的只有每条记录的 +103..+108。
  返回 True 表示「其余 112 字节 × 全部记录 + 文件长度」都没动。 }
function DiffOnlyOrdinalField(const Before, After: TBytes;
  out Detail: string): Boolean;
var
  i, off, rec, shown: Integer;
  bad: Boolean;
begin
  Result := False;
  Detail := '';
  if Length(Before) <> Length(After) then
  begin
    Detail := Format('size %d -> %d bytes', [Length(Before), Length(After)]);
    Exit;
  end;
  if (Length(Before) = 0) or ((Length(Before) mod SM_ELEMENT_SIZE) <> 0) then
  begin
    Detail := Format('%d bytes is not a whole number of records', [Length(Before)]);
    Exit;
  end;
  bad := False;
  shown := 0;
  for i := 0 to Length(Before) - 1 do
    if Before[i] <> After[i] then
    begin
      off := i mod SM_ELEMENT_SIZE;
      rec := i div SM_ELEMENT_SIZE + 1;
      if (off >= smordinal.SMO_ORDINAL_OFFSET) and
         (off < smordinal.SMO_ORDINAL_OFFSET + SM_NUM_SIZE) then
        Continue;                       { 允许：ordinal 字段本身 }
      bad := True;
      if shown < 12 then
      begin
        Detail := Detail + Format(' +%d(rec %d)', [off, rec]);
        Inc(shown);
      end;
    end;
  Result := not bad;
end;

{ ------------------------------------------------------------- SHA-256 }

const
  SHA256_K: array[0..63] of LongWord = (
    $428A2F98, $71374491, $B5C0FBCF, $E9B5DBA5, $3956C25B, $59F111F1,
    $923F82A4, $AB1C5ED5, $D807AA98, $12835B01, $243185BE, $550C7DC3,
    $72BE5D74, $80DEB1FE, $9BDC06A7, $C19BF174, $E49B69C1, $EFBE4786,
    $0FC19DC6, $240CA1CC, $2DE92C6F, $4A7484AA, $5CB0A9DC, $76F988DA,
    $983E5152, $A831C66D, $B00327C8, $BF597FC7, $C6E00BF3, $D5A79147,
    $06CA6351, $14292967, $27B70A85, $2E1B2138, $4D2C6DFC, $53380D13,
    $650A7354, $766A0ABB, $81C2C92E, $92722C85, $A2BFE8A1, $A81A664B,
    $C24B8B70, $C76C51A3, $D192E819, $D6990624, $F40E3585, $106AA070,
    $19A4C116, $1E376C08, $2748774C, $34B0BCB5, $391C0CB3, $4ED8AA4A,
    $5B9CCA4F, $682E6FF3, $748F82EE, $78A5636F, $84C87814, $8CC70208,
    $90BEFFFA, $A4506CEB, $BEF9A3F7, $C67178F2);

function RotR32(X: LongWord; N: Integer): LongWord; inline;
begin
  Result := (X shr N) or (X shl (32 - N));
end;

function Sha256Hex(const Data: TBytes): string;
var
  HS: array[0..7] of LongWord;
  W: array[0..63] of LongWord;
  buf: TBytes;
  n, blocks, off, i: Integer;
  a, b, c, d, e, f, g, h, t1, t2, s0, s1, ch, maj: LongWord;
  bitLen: QWord;
begin
  HS[0] := $6A09E667; HS[1] := $BB67AE85; HS[2] := $3C6EF372; HS[3] := $A54FF53A;
  HS[4] := $510E527F; HS[5] := $9B05688C; HS[6] := $1F83D9AB; HS[7] := $5BE0CD19;

  n := Length(Data);
  blocks := (n + 8) div 64 + 1;
  SetLength(buf, blocks * 64);
  FillChar(buf[0], Length(buf), 0);
  if n > 0 then
    Move(Data[0], buf[0], n);
  buf[n] := $80;
  bitLen := QWord(n) * 8;
  for i := 0 to 7 do
    buf[Length(buf) - 1 - i] := Byte((bitLen shr (8 * i)) and $FF);

  for off := 0 to blocks - 1 do
  begin
    for i := 0 to 15 do
      W[i] := (LongWord(buf[off * 64 + i * 4]) shl 24) or
              (LongWord(buf[off * 64 + i * 4 + 1]) shl 16) or
              (LongWord(buf[off * 64 + i * 4 + 2]) shl 8) or
               LongWord(buf[off * 64 + i * 4 + 3]);
    for i := 16 to 63 do
    begin
      s0 := RotR32(W[i - 15], 7) xor RotR32(W[i - 15], 18) xor (W[i - 15] shr 3);
      s1 := RotR32(W[i - 2], 17) xor RotR32(W[i - 2], 19) xor (W[i - 2] shr 10);
      W[i] := W[i - 16] + s0 + W[i - 7] + s1;
    end;

    a := HS[0]; b := HS[1]; c := HS[2]; d := HS[3];
    e := HS[4]; f := HS[5]; g := HS[6]; h := HS[7];
    for i := 0 to 63 do
    begin
      s1 := RotR32(e, 6) xor RotR32(e, 11) xor RotR32(e, 25);
      ch := (e and f) xor ((not e) and g);
      t1 := h + s1 + ch + SHA256_K[i] + W[i];
      s0 := RotR32(a, 2) xor RotR32(a, 13) xor RotR32(a, 22);
      maj := (a and b) xor (a and c) xor (b and c);
      t2 := s0 + maj;
      h := g; g := f; f := e; e := d + t1;
      d := c; c := b; b := a; a := t1 + t2;
    end;
    Inc(HS[0], a); Inc(HS[1], b); Inc(HS[2], c); Inc(HS[3], d);
    Inc(HS[4], e); Inc(HS[5], f); Inc(HS[6], g); Inc(HS[7], h);
  end;

  Result := '';
  for i := 0 to 7 do
    Result := Result + LowerCase(IntToHex(HS[i], 8));
end;

{ ============================================================ 测试 1：读 }

procedure TestReadBaseline;
var
  info: TBytes;
  vals: TDoubleArray;
  slot, i: Integer;
  got, want: Double;
  allOk: Boolean;
begin
  Report.Add('-- 1. ReadOrdinal / ReadOrdinals（EXTEST 副本：slot 1..11 = 0..10）');

  info := ReadAll(eiPath);
  if (Length(info) div SM_ELEMENT_SIZE) = 13 then
    Ok('ElementInfo.dat = 13 records x 118 bytes')
  else
    Fail(Format('ElementInfo.dat = %d bytes, want 13 records', [Length(info)]));

  for slot := 1 to LIVE_SLOTS do
  begin
    want := slot - 1;                    { EXTEST 的初始 ordinal = 槽位号 - 1 }
    got := ReadOrdinal(coll, slot);
    if Abs(got - want) <= 1e-12 then
      Ok(Format('ReadOrdinal(slot %d) = %.12g (want %.12g)', [slot, got, want]))
    else
      Fail(Format('ReadOrdinal(slot %d) = %.12g, want %.12g',
        [slot, got, want]));
  end;

  { 批量读 + 与独立字节解码对照 }
  vals := nil;
  if ReadOrdinals(coll, SlotsRange(1, LIVE_SLOTS), vals) then
  begin
    Ok(Format('ReadOrdinals(1..%d) = True, %d values', [LIVE_SLOTS, Length(vals)]));
    allOk := Length(vals) = LIVE_SLOTS;
    for i := 0 to High(vals) do
      if Abs(vals[i] - RawOrdinalAt(info, i + 1)) > 1e-12 then
        allOk := False;
    if allOk then
      Ok('batch values == independent byte-level decode of the same file')
    else
      Fail('batch values differ from byte-level decode');
  end
  else
    Fail('ReadOrdinals(1..11) returned False');

  { 空槽 / 越界 -> 0.0 }
  if ReadOrdinal(coll, 12) = 0.0 then
    Ok('ReadOrdinal(empty slot 12) = 0 (residual bytes not exposed)')
  else
    Fail('ReadOrdinal(empty slot 12) <> 0');
  if ReadOrdinal(coll, 13) = 0.0 then
    Ok('ReadOrdinal(empty slot 13) = 0')
  else
    Fail('ReadOrdinal(empty slot 13) <> 0');
  if ReadOrdinal(coll, 0) = 0.0 then
    Ok('ReadOrdinal(slot 0) = 0')
  else
    Fail('ReadOrdinal(slot 0) <> 0');
  if ReadOrdinal(coll, 99) = 0.0 then
    Ok('ReadOrdinal(slot 99) = 0')
  else
    Fail('ReadOrdinal(slot 99) <> 0');
  if ReadOrdinal(coll, -1) = 0.0 then
    Ok('ReadOrdinal(slot -1) = 0')
  else
    Fail('ReadOrdinal(slot -1) <> 0');

  { 空列表 / 含非法槽位的批量读 }
  vals := nil;
  if (not ReadOrdinals(coll, MakeSlots([]), vals)) and (Length(vals) = 0) then
    Ok('ReadOrdinals([]) = False, no values')
  else
    Fail('ReadOrdinals([]) should be False with no values');
  vals := nil;
  if (not ReadOrdinals(coll, MakeSlots([1, 99]), vals)) and (Length(vals) = 0) then
    Ok('ReadOrdinals([1, 99]) = False (out of range), no half batch')
  else
    Fail('ReadOrdinals([1, 99]) should be False with no values');
  vals := nil;
  if (not ReadOrdinals(coll, MakeSlots([1, 12]), vals)) and (Length(vals) = 0) then
    Ok('ReadOrdinals([1, 12]) = False (empty slot), no half batch')
  else
    Fail('ReadOrdinals([1, 12]) should be False with no values');

  { 新建元素的 ordinal 公式（ORDINAL_MECHANISM.md §3：10000 + 活元素数） }
  info := ReadAll(eiPath);
  if LiveElementCount(info) = LIVE_SLOTS then
    Ok(Format('smwrite.LiveElementCount = %d', [LiveElementCount(info)]))
  else
    Fail(Format('LiveElementCount = %d, want %d',
      [LiveElementCount(info), LIVE_SLOTS]));
  if Abs(SuggestedNewOrdinal(coll) - 10011.0) < 1e-12 then
    Ok('SuggestedNewOrdinal = 10000 + 11 live = 10011')
  else
    Fail(Format('SuggestedNewOrdinal = %g, want 10011', [SuggestedNewOrdinal(coll)]));
end;

{ ==================================================== 测试 2：SetOrdinal }

procedure TestSetOrdinal;
var
  before, after: TBytes;
  shaBefore, shaAfter, msg, detail: string;
  slots: TIntArray;
  okRes: Boolean;
  i: Integer;
begin
  Report.Add('');
  Report.Add('-- 2. Set ordinal 777（实测：R11 里原版把 555 写成 777）');

  before := ReadAll(eiPath);
  shaBefore := FileSha(prioPath);
  slots := SlotsRange(1, LIVE_SLOTS);
  okRes := SetOrdinal(coll, slots, 777, msg);
  if okRes then
    Ok('SetOrdinal(777) = True: ' + msg)
  else
    Fail('SetOrdinal(777) = False: ' + msg);

  after := ReadAll(eiPath);
  if Length(after) = Length(before) then
    Ok(Format('ElementInfo.dat size unchanged (%d bytes)', [Length(after)]))
  else
    Fail(Format('ElementInfo.dat size %d -> %d', [Length(before), Length(after)]));

  if DiffOnlyOrdinalField(before, after, detail) then
    Ok('only +103..+108 changed (all other 112 bytes of every record intact)')
  else
    Fail('unexpected byte(s) changed:' + detail);

  for i := 1 to LIVE_SLOTS do
    CheckRawOrdinal(after, i, 777.0, 'SetOrdinal');

  if BytesHex(after, smordinal.SMO_ORDINAL_OFFSET, SM_NUM_SIZE) =
     '8A 00 00 00 40 42' then
    Ok('slot 1 raw +103..+108 = 8A 00 00 00 40 42 (the bytes sm19.exe wrote for 777)')
  else
    Fail('slot 1 raw = ' + BytesHex(after, smordinal.SMO_ORDINAL_OFFSET, SM_NUM_SIZE) +
      ', want 8A 00 00 00 40 42');

  shaAfter := FileSha(prioPath);
  if (shaBefore <> '') and (shaBefore = shaAfter) then
    Ok('priority.sub SHA-256 unchanged: ' + Copy(shaAfter, 1, 16) + '...')
  else
    Fail('priority.sub changed: ' + Copy(shaBefore, 1, 16) + ' -> ' +
      Copy(shaAfter, 1, 16));

  { 空槽的 ordinal 字节不能被顺手改掉 }
  if (after[11 * SM_ELEMENT_SIZE + smordinal.SMO_ORDINAL_OFFSET] =
      before[11 * SM_ELEMENT_SIZE + smordinal.SMO_ORDINAL_OFFSET]) and
     (after[12 * SM_ELEMENT_SIZE + smordinal.SMO_ORDINAL_OFFSET] =
      before[12 * SM_ELEMENT_SIZE + smordinal.SMO_ORDINAL_OFFSET]) then
    Ok('empty slots 12/13 (+103) untouched')
  else
    Fail('empty-slot ordinal bytes changed');
end;

{ ================================================ 测试 3：SetPositionOrdinal }

procedure TestSetPosition;
var
  before, after: TBytes;
  shaBefore, shaAfter, msg, detail: string;
  okRes: Boolean;
  i: Integer;
begin
  Report.Add('');
  Report.Add('-- 3. Set position ordinal（实测：555 -> 1,2,3,...,11）');

  before := ReadAll(eiPath);
  shaBefore := FileSha(prioPath);
  if SetPositionOrdinal(coll, SlotsRange(1, LIVE_SLOTS), msg) then
    Ok('SetPositionOrdinal(1..11) = True: ' + msg)
  else
    Fail('SetPositionOrdinal(1..11) = False');

  after := ReadAll(eiPath);
  if DiffOnlyOrdinalField(before, after, detail) then
    Ok('only +103..+108 changed')
  else
    Fail('unexpected byte(s) changed:' + detail);

  for i := 1 to LIVE_SLOTS do
    CheckRawOrdinal(after, i, i * 1.0, 'SetPositionOrdinal');

  shaAfter := FileSha(prioPath);
  if (shaBefore <> '') and (shaBefore = shaAfter) then
    Ok('priority.sub SHA-256 unchanged: ' + Copy(shaAfter, 1, 16) + '...')
  else
    Fail('priority.sub changed');

  { 「第 i 个选中元素 -> i」：选 [5, 9] 时 slot5=1、slot9=2，未选中的 slot7 不动 }
  okRes := SetPositionOrdinal(coll, MakeSlots([5, 9]), msg);
  if okRes then
    Ok('SetPositionOrdinal([5, 9]) = True: ' + msg)
  else
    Fail('SetPositionOrdinal([5, 9]) = False');
  after := ReadAll(eiPath);
  CheckRawOrdinal(after, 5, 1.0, 'SetPositionOrdinal selection order');
  CheckRawOrdinal(after, 9, 2.0, 'SetPositionOrdinal selection order');
  CheckRawOrdinal(after, 7, 7.0, 'SetPositionOrdinal leaves unselected slot 7');
end;

{ ================================================= 测试 4：SpreadOrdinals }

procedure TestSpread;
var
  before, after: TBytes;
  shaBefore, shaAfter, msg, detail: string;
  okRes: Boolean;
  i: Integer;
  prev, got: Double;
  monotonic: Boolean;
begin
  Report.Add('');
  Report.Add('-- 4. Spread ordinals【推断】: 按选中顺序在 [AMin, AMax] 等距线性摊');

  before := ReadAll(eiPath);
  shaBefore := FileSha(prioPath);
  if SpreadOrdinals(coll, SlotsRange(1, LIVE_SLOTS), 1000, 2000, msg) then
    Ok('SpreadOrdinals(1..11, 1000, 2000) = True: ' + msg)
  else
    Fail('SpreadOrdinals(1..11, 1000, 2000) = False');

  after := ReadAll(eiPath);
  if DiffOnlyOrdinalField(before, after, detail) then
    Ok('only +103..+108 changed')
  else
    Fail('unexpected byte(s) changed:' + detail);

  monotonic := True;
  prev := -1.0;
  for i := 0 to LIVE_SLOTS - 1 do
  begin
    got := RawOrdinalAt(after, i + 1);
    CheckRawOrdinal(after, i + 1, 1000.0 + 100.0 * i, 'SpreadOrdinals');
    if (got < 1000.0 - 1e-9) or (got > 2000.0 + 1e-9) or (got < prev - 1e-9) then
      monotonic := False;
    prev := got;
  end;
  if monotonic then
    Ok('all 11 values inside [1000, 2000] and non-decreasing')
  else
    Fail('spread result not monotonic / out of [1000, 2000]');

  shaAfter := FileSha(prioPath);
  if (shaBefore <> '') and (shaBefore = shaAfter) then
    Ok('priority.sub SHA-256 unchanged: ' + Copy(shaAfter, 1, 16) + '...')
  else
    Fail('priority.sub changed');

  { 单元素 -> 区间中点（与 smpriority.SpreadPriorities 的单元素口径一致） }
  if SpreadOrdinals(coll, MakeSlots([3]), 5, 9, msg) then
  begin
    after := ReadAll(eiPath);
    CheckRawOrdinal(after, 3, 7.0, 'SpreadOrdinals single element midpoint');
  end
  else
    Fail('SpreadOrdinals([3], 5, 9) = False');

  { 区间写反自动交换 }
  if SpreadOrdinals(coll, MakeSlots([2, 4]), 50, 10, msg) then
  begin
    after := ReadAll(eiPath);
    CheckRawOrdinal(after, 2, 10.0, 'SpreadOrdinals reversed range swapped');
    CheckRawOrdinal(after, 4, 50.0, 'SpreadOrdinals reversed range swapped');
  end
  else
    Fail('SpreadOrdinals([2, 4], 50, 10) = False');

  { 负数区间：EncodeOrdinal 拒绝，文件必须一个字节不动 }
  before := ReadAll(eiPath);
  okRes := SpreadOrdinals(coll, MakeSlots([1, 2]), -5, 5, msg);
  after := ReadAll(eiPath);
  if not okRes then
    Ok('SpreadOrdinals(-5..5) rejected: ' + msg)
  else
    Fail('SpreadOrdinals(-5..5) should be rejected (negative ordinal)');
  if Sha256Hex(before) = Sha256Hex(after) then
    Ok('rejected spread left ElementInfo.dat byte-identical')
  else
    Fail('rejected spread modified ElementInfo.dat');
end;

{ ================================================== 测试 5：BlendOrdinals }

procedure TestBlend;
var
  before, after, before2: TBytes;
  shaBefore, shaAfter, msg, detail: string;
  okRes: Boolean;
  i: Integer;
  want: Double;
begin
  Report.Add('');
  Report.Add('-- 5. Blend ordinals【推断】: new = old + (position - old) * factor');

  { 把 11 个元素都设成 100，便于验证混合公式 }
  if not SetOrdinal(coll, SlotsRange(1, LIVE_SLOTS), 100, msg) then
  begin
    Fail('setup SetOrdinal(100) failed: ' + msg);
    Exit;
  end;
  before := ReadAll(eiPath);
  shaBefore := FileSha(prioPath);

  okRes := BlendOrdinals(coll, SlotsRange(1, LIVE_SLOTS), 0.25, msg);
  if okRes then
    Ok('BlendOrdinals(factor 0.25) = True: ' + msg)
  else
    Fail('BlendOrdinals(factor 0.25) = False');

  after := ReadAll(eiPath);
  if DiffOnlyOrdinalField(before, after, detail) then
    Ok('only +103..+108 changed')
  else
    Fail('unexpected byte(s) changed:' + detail);

  for i := 0 to LIVE_SLOTS - 1 do
  begin
    want := 100.0 + ((i + 1) - 100.0) * 0.25;
    CheckRawOrdinal(after, i + 1, want, 'BlendOrdinals factor 0.25');
  end;

  shaAfter := FileSha(prioPath);
  if (shaBefore <> '') and (shaBefore = shaAfter) then
    Ok('priority.sub SHA-256 unchanged: ' + Copy(shaAfter, 1, 16) + '...')
  else
    Fail('priority.sub changed');

  { factor = 0 -> 逐字节不变（decode -> encode 是稳定的） }
  before2 := ReadAll(eiPath);
  if BlendOrdinals(coll, SlotsRange(1, LIVE_SLOTS), 0.0, msg) then
  begin
    after := ReadAll(eiPath);
    if Sha256Hex(before2) = Sha256Hex(after) then
      Ok('factor 0 leaves ElementInfo.dat byte-identical')
    else
      Fail('factor 0 changed bytes (should be a no-op)');
  end
  else
    Fail('BlendOrdinals(factor 0) = False');

  { factor = 1 -> 等价于 Set position ordinal（1..n） }
  if BlendOrdinals(coll, SlotsRange(1, LIVE_SLOTS), 1.0, msg) then
  begin
    after := ReadAll(eiPath);
    for i := 1 to LIVE_SLOTS do
      CheckRawOrdinal(after, i, i * 1.0, 'BlendOrdinals factor 1 == position');
  end
  else
    Fail('BlendOrdinals(factor 1) = False');

  { factor 越界 -> 拒绝且文件不变 }
  before := ReadAll(eiPath);
  okRes := BlendOrdinals(coll, SlotsRange(1, LIVE_SLOTS), 1.5, msg);
  after := ReadAll(eiPath);
  if (not okRes) and (Pos('[0..1]', msg) > 0) then
    Ok('factor 1.5 rejected: ' + msg)
  else
    Fail('factor 1.5 should be rejected with a [0..1] message');
  if Sha256Hex(before) = Sha256Hex(after) then
    Ok('rejected factor 1.5 left ElementInfo.dat byte-identical')
  else
    Fail('rejected factor 1.5 modified ElementInfo.dat');

  okRes := BlendOrdinals(coll, SlotsRange(1, LIVE_SLOTS), -0.1, msg);
  after := ReadAll(eiPath);
  if not okRes then
    Ok('factor -0.1 rejected: ' + msg)
  else
    Fail('factor -0.1 should be rejected');
  if Sha256Hex(before) = Sha256Hex(after) then
    Ok('rejected factor -0.1 left ElementInfo.dat byte-identical')
  else
    Fail('rejected factor -0.1 modified ElementInfo.dat');
end;

{ ==================================================== 测试 6：边界/原子性 }

procedure TestBoundaries;
var
  before, after: TBytes;
  shaInfo, shaPrio, msg: string;
  okRes: Boolean;
  i: Integer;
begin
  Report.Add('');
  Report.Add('-- 6. 边界：空列表 / 越界 / 空槽 / 负值 / 重复槽位');

  before := ReadAll(eiPath);
  shaInfo := Sha256Hex(before);
  shaPrio := FileSha(prioPath);

  { 所有失败的操作都必须不落盘 }
  if not SetOrdinal(coll, MakeSlots([]), 5, msg) then
    Ok('empty list rejected: ' + msg)
  else
    Fail('empty list should be rejected');
  if not SetOrdinal(coll, MakeSlots([1, 99]), 5, msg) then
    Ok('out-of-range slot rejected: ' + msg)
  else
    Fail('[1, 99] should be rejected');
  if not SetOrdinal(coll, MakeSlots([1, 12]), 5, msg) then
    Ok('empty slot rejected: ' + msg)
  else
    Fail('[1, 12] should be rejected');
  if not SetOrdinal(coll, MakeSlots([-3]), 5, msg) then
    Ok('negative slot rejected: ' + msg)
  else
    Fail('[-3] should be rejected');
  if not SetOrdinal(coll, MakeSlots([1]), -1, msg) then
    Ok('negative ordinal value rejected: ' + msg)
  else
    Fail('SetOrdinal(-1) should be rejected');
  if not ApplyOrdinalOp(coll, MakeSlots([]), ooSetPosition, 0, msg) then
    Ok('ApplyOrdinalOp with empty list rejected: ' + msg)
  else
    Fail('ApplyOrdinalOp(empty) should be rejected');

  after := ReadAll(eiPath);
  if Sha256Hex(after) = shaInfo then
    Ok('no failed operation modified ElementInfo.dat')
  else
    Fail('a failed operation modified ElementInfo.dat');
  if (shaPrio <> '') and (FileSha(prioPath) = shaPrio) then
    Ok('priority.sub unchanged through all boundary cases')
  else
    Fail('priority.sub changed during boundary cases');

  { 重复槽位只处理一次（保留首次出现） }
  okRes := SetOrdinal(coll, MakeSlots([1, 1, 2]), 5, msg);
  if okRes and (Pos('duplicate', msg) > 0) then
    Ok('duplicate slots handled: ' + msg)
  else
    Fail('duplicate slots were not reported: ' + msg);
  after := ReadAll(eiPath);
  CheckRawOrdinal(after, 1, 5.0, 'dedup');
  CheckRawOrdinal(after, 2, 5.0, 'dedup');
  CheckRawOrdinal(after, 3, RawOrdinalAt(before, 3), 'dedup leaves slot 3 alone');

  { 统一入口的 ooSpread：没有两个边界可传，按默认 [1..n] 摊开 }
  okRes := ApplyOrdinalOp(coll, MakeSlots([1, 2, 3, 4, 5]), ooSpread, 0, msg);
  if okRes then
    Ok('ApplyOrdinalOp(ooSpread) uses default range 1..n: ' + msg)
  else
    Fail('ApplyOrdinalOp(ooSpread) = False');
  after := ReadAll(eiPath);
  for i := 1 to 5 do
    CheckRawOrdinal(after, i, i * 1.0, 'ApplyOrdinalOp spread default');

  { 统一入口的 ooSpread 遇到重复槽位时，默认区间应按去重后的个数算 }
  okRes := ApplyOrdinalOp(coll, MakeSlots([6, 6, 7]), ooSpread, 0, msg);
  if okRes then
  begin
    after := ReadAll(eiPath);
    CheckRawOrdinal(after, 6, 1.0, 'ApplyOrdinalOp spread dedup range');
    CheckRawOrdinal(after, 7, 2.0, 'ApplyOrdinalOp spread dedup range');
  end
  else
    Fail('ApplyOrdinalOp(ooSpread, duplicate slots) = False');

  { ordinal = 0 是合法的（全 0 六字节） }
  if SetOrdinal(coll, MakeSlots([1]), 0, msg) then
  begin
    after := ReadAll(eiPath);
    if BytesHex(after, smordinal.SMO_ORDINAL_OFFSET, SM_NUM_SIZE) =
       '00 00 00 00 00 00' then
      Ok('SetOrdinal(0) writes six zero bytes')
    else
      Fail('SetOrdinal(0) raw = ' +
        BytesHex(after, smordinal.SMO_ORDINAL_OFFSET, SM_NUM_SIZE));
  end
  else
    Fail('SetOrdinal(0) should be accepted');
end;

{ ================================================================= main }

var
  src, dst, base: string;
  suffix: Integer;
  shaOk: Boolean;

begin
  outDir := ExtractFileDir(ExpandFileName(ParamStr(0)));
  if outDir = '' then
    outDir := '.';

  Report := TStringList.Create;
  try
    if ParamCount >= 1 then
      src := ParamStr(1)
    else
      src := SRC_DEFAULT;
    if not DirectoryExists(src) then
    begin
      WriteLn('source collection not found: ', src);
      Halt(2);
    end;

    if ParamCount >= 2 then
      dst := ExpandFileName(ParamStr(2))
    else
    begin
      MakeDir(PROBE_ROOT);
      base := IncludeTrailingPathDelimiter(PROBE_ROOT) + 'R2_W2_testordinal_' +
        FormatDateTime('yyyymmdd_hhnnss', Now);
      dst := base;
      suffix := 1;
      while DirectoryExists(dst) do
      begin
        Inc(suffix);
        dst := base + '_' + IntToStr(suffix);
      end;
    end;

    Report.Add('testordinal: SM-19 ordinal (+103..+108) read/write/ops');
    Report.Add('  source      : ' + src);
    Report.Add('  working copy: ' + dst);
    Report.Add('  (source is only read; the copy is the only thing written)');
    Report.Add('');

    CopyTree(src, dst);
    eiPath := IncludeTrailingPathDelimiter(dst) + 'info\ElementInfo.dat';
    prioPath := IncludeTrailingPathDelimiter(dst) + 'info\priority.sub';
    if not FileExists(eiPath) then
    begin
      WriteLn('copy failed: ', eiPath, ' missing');
      Halt(2);
    end;
    Ok('copied collection to ' + dst);

    { SHA-256 自测（对照 FIPS 180-4 的两个标准向量） }
    shaOk := (Sha256Hex(BytesOfStr('abc')) =
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad') and
      (Sha256Hex(BytesOfStr('')) =
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
    if shaOk then
      Ok('SHA-256 self-test ("abc" and "") matches the standard vectors')
    else
      Fail('SHA-256 self-test failed');

    coll := TSMCollection.Create(dst);
    try
      try
        TestReadBaseline;
        TestSetOrdinal;
        TestSetPosition;
        TestSpread;
        TestBlend;
        TestBoundaries;
      except
        on E: Exception do
          Fail('unhandled exception: ' + E.ClassName + ': ' + E.Message);
      end;
    finally
      coll.Free;
    end;

    Report.Add('');
    Report.Add('-- evidence notes');
    Report.Add('  * Set ordinal / Set position ordinal：原版实测（ORDINAL_MECHANISM.md §5.3）');
    Report.Add('  * Spread / Blend：原版算法未实测，本单元按【推断】实现，' +
      '这里只验证自己声明的公式与边界');
    Report.Add('  * ordinal 与 priority.sub 是两条独立轴：本测试全程核对 priority.sub 的 SHA-256');
    Report.Add('');
    Report.Add('-- how to verify with the original');
    Report.Add('   open ' + dst + ' with SuperMemo 19 and check Element parameters');
    Report.Add('   (Ctrl+Shift+P) shows the ordinals written here.');
    Report.Add('');
    Report.Add('========================================================================');
    Report.Add(Format('checks=%d failures=%d', [checks, failures]));
    if failures = 0 then
      Report.Add('RESULT: ALL PASS')
    else
      Report.Add('RESULT: FAIL');

    EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testordinal_out.txt',
      Report.Text);
    WriteLn(Report.Text);
    WriteLn('written: ', IncludeTrailingPathDelimiter(outDir), 'testordinal_out.txt');
  finally
    Report.Free;
  end;

  if failures = 0 then
    Halt(0)
  else
    Halt(1);
end.
