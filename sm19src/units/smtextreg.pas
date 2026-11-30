unit smtextreg;

{ 文本注册表（registry\Text.rtx / .mem / .lst / .ptr）的读取与写入。

  这是 Python 参考实现 tools\sm_textreg.py 的 Pascal 移植。字段偏移、引用链
  语义、ptr 排序规则全部以那个实现 + EXTEST 实测为准，不做“看着合理”的推测。

    Text.mem   30 字节/条
      +0   int32  useCount     引用次数
      +4   byte   linkType     内联文本 = 3
      +10  int32  rtxOffset    Text.rtx 里的一基偏移
      +14  int32  rtxLength    文本字节 + 1(NUL) + 4(成员号) + 1(0x01)
      +18  int32  lstRelated   引用链起始“节点号”（一基），不是成员号
    文本 ID = mem 的一基行号（第 1 条记录 id=1）。

    Text.lst   8 字节/节点
      +0  int32  槽位（一基元素槽位；同一槽位可在一条链里重复出现）
      +4  int32  下一节点号，0 = 链结束

    Text.ptr   4 字节/成员，只存成员号；顺序 = 成员文本的排序键字节序。

    Text.rtx   记录 = <文本字节> 0x00 <int32 成员号> 0x01

  排序键（EXTEST 16 个成员 16/16 复现原版顺序）：把挖空标记 [...] 与 [.]
  各替换成单字节 0xFF，再按无符号字节序比较。含义是挖空文本排在原文之后——
  不这么做的话 '... second'(0x73) 会排在 '... [...]'(0x5B) 后面，与实测相反。

  写入约定：AddTextLinked 先把四个缓冲区的新内容全部算好放在局部变量里，
  校验失败就抛异常、调用方的 var 参数一个字节都不动。 }
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils;

const
  SM_TEXT_MEMREC = 30;          { Text.mem 记录长度 }
  SM_TEXT_LSTREC = 8;           { Text.lst 节点长度 }
  SM_TEXT_PTRREC = 4;           { Text.ptr 条目长度 }
  SM_TEXT_LINK_INLINE = 3;      { linkType：内联文本 }

  SM_MEM_USE_COUNT   = 0;       { +0  int32 }
  SM_MEM_LINK_TYPE   = 4;       { +4  byte  }
  SM_MEM_RTX_OFFSET  = 10;      { +10 int32 }
  SM_MEM_RTX_LENGTH  = 14;      { +14 int32 }
  SM_MEM_LST_RELATED = 18;      { +18 int32 }

  SM_RTX_TRAIL_SIZE  = 6;       { NUL + int32 成员号 + 0x01 }
  SM_PTR_KEY_MARK    = $FF;     { 挖空标记在排序键里的替换字节 }

type
  ESMTextRegError = class(Exception);

  TSMTextMemRecord = record
    Member: Integer;       { 1-based }
    UseCount: Integer;
    LinkType: Byte;
    RtxOffset: Integer;    { 一基 }
    RtxLength: Integer;
    LstRelated: Integer;
  end;
  TSMTextMem = array of TSMTextMemRecord;

  TSMTextLstNode = record
    Slot: Integer;
    Next: Integer;
  end;
  TSMTextLst = array of TSMTextLstNode;

  TSMIntArray = array of Integer;

function ParseMem(const Data: TBytes): TSMTextMem;
function ParseLst(const Data: TBytes): TSMTextLst;
function MemberText(const Rtx: TBytes; const M: TSMTextMemRecord): TBytes;

{ 排序键：把 [...] / [.] 替换成 0xFF 后返回，供比较用 }
function PtrSortKey(const Text: TBytes): TBytes;
function PtrSortKeyString(const S: string): RawByteString;

{ 计算新文本在 ptr 里的插入字节偏移 }
function PtrInsertPosition(const Ptr: TBytes; const Mem: TSMTextMem;
  const Rtx: TBytes; const NewText: TBytes; ExcludeMember: Integer = 0): Integer;

{ 追加一条文本并维护四个文件。返回新的成员号（= mem 行号）。 }
function AddTextLinked(var Rtx, Mem, Lst, Ptr: TBytes;
  const TextBytes: TBytes; RefSlot: Integer): Integer;

{ 校验：每个成员的链长是否等于 useCount。返回问题列表，空表示全部一致。 }
function VerifyChains(const Mem, Lst: TBytes): TStringList;

{ ---- 以下是移植时补的辅助函数，供调用方和测试复用 ---- }

{ 无符号字节序比较，语义与 Python 的 bytes 比较一致（前缀相同则短的更小）。 }
function CompareBytes(const A, B: TBytes): Integer;

{ 按成员号（一基行号）取文本；越界返回空，与参考实现一致。 }
function MemberTextById(const Mem, Rtx: TBytes; Member: Integer): TBytes;

{ 在已解析的 mem 数组上取文本；Member 越界返回空。 }
function MemberTextOf(const Rtx: TBytes; const Mem: TSMTextMem; Member: Integer): TBytes;

{ 从 start 节点（一基节点号）沿 next 走出引用链，返回槽位列表。
  节点号非法或成环时提前停止（上限 1000，与参考实现同样处理）。 }
function ChainSlots(const Lst: TBytes; StartNode: Integer): TSMIntArray;

{ Text.ptr 里的成员号，按文件顺序。 }
function PtrIds(const Ptr: TBytes): TSMIntArray;

{ 链的文本表示：[9, 9, 3, 3] }
function ChainToString(const Chain: TSMIntArray): string;

implementation

const
  MARK_DOTS: array[0..4] of Byte = ($5B, $2E, $2E, $2E, $5D);   { '[...]' }
  MARK_DOT:  array[0..2] of Byte = ($5B, $2E, $5D);              { '[.]' }

{ ------------------------------------------------------------------ 字节工具 }

{ 显式小端解码。不用 PInteger 强转，避免对齐问题和端序假设。 }
function GetI32(const D: TBytes; Off: Integer): Integer; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: Integer); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function ConcatBytes(const A, B: TBytes): TBytes;
var
  na, nb: Integer;
begin
  na := Length(A);
  nb := Length(B);
  SetLength(Result, na + nb);
  if na > 0 then
    Move(A[0], Result[0], na);
  if nb > 0 then
    Move(B[0], Result[na], nb);
end;

function InsertBytes(const Src, Insert: TBytes; At: Integer): TBytes;
var
  n, m: Integer;
begin
  n := Length(Src);
  m := Length(Insert);
  if (At < 0) or (At > n) then
    raise ESMTextRegError.CreateFmt('插入位置越界：%d（长度 %d）', [At, n]);
  SetLength(Result, n + m);
  if At > 0 then
    Move(Src[0], Result[0], At);
  if m > 0 then
    Move(Insert[0], Result[At], m);
  if n - At > 0 then
    Move(Src[At], Result[At + m], n - At);
end;

function CompareBytes(const A, B: TBytes): Integer;
var
  i, n: Integer;
begin
  n := Length(A);
  if Length(B) < n then
    n := Length(B);
  for i := 0 to n - 1 do
    if A[i] <> B[i] then
    begin
      if A[i] < B[i] then
        Exit(-1)
      else
        Exit(1);
    end;
  if Length(A) = Length(B) then
    Result := 0
  else if Length(A) < Length(B) then
    Result := -1
  else
    Result := 1;
end;

{ 单次左到右扫描，把 Pat 的非重叠出现替换成单字节 Rep。 }
function ReplacePattern(const Src: TBytes; const Pat: array of Byte;
  Rep: Byte): TBytes;
var
  i, j, n, plen, slen: Integer;
  match: Boolean;
begin
  plen := Length(Pat);
  slen := Length(Src);
  SetLength(Result, slen);
  n := 0;
  i := 0;
  while i < slen do
  begin
    match := (plen > 0) and (i + plen <= slen);
    if match then
      for j := 0 to plen - 1 do
        if Src[i + j] <> Pat[j] then
        begin
          match := False;
          Break;
        end;
    if match then
    begin
      Result[n] := Rep;
      Inc(n);
      Inc(i, plen);
    end
    else
    begin
      Result[n] := Src[i];
      Inc(n);
      Inc(i);
    end;
  end;
  SetLength(Result, n);
end;

{ ------------------------------------------------------------------ 解析 }

function ParseMem(const Data: TBytes): TSMTextMem;
var
  n, i, off: Integer;
begin
  n := Length(Data) div SM_TEXT_MEMREC;
  SetLength(Result, n);
  for i := 0 to n - 1 do
  begin
    off := i * SM_TEXT_MEMREC;
    Result[i].Member := i + 1;
    Result[i].UseCount := GetI32(Data, off + SM_MEM_USE_COUNT);
    Result[i].LinkType := Data[off + SM_MEM_LINK_TYPE];
    Result[i].RtxOffset := GetI32(Data, off + SM_MEM_RTX_OFFSET);
    Result[i].RtxLength := GetI32(Data, off + SM_MEM_RTX_LENGTH);
    Result[i].LstRelated := GetI32(Data, off + SM_MEM_LST_RELATED);
  end;
end;

function ParseLst(const Data: TBytes): TSMTextLst;
var
  n, i, off: Integer;
begin
  n := Length(Data) div SM_TEXT_LSTREC;
  SetLength(Result, n);
  for i := 0 to n - 1 do
  begin
    off := i * SM_TEXT_LSTREC;
    Result[i].Slot := GetI32(Data, off);
    Result[i].Next := GetI32(Data, off + 4);
  end;
end;

function MemberText(const Rtx: TBytes; const M: TSMTextMemRecord): TBytes;
var
  start, n: Integer;
begin
  SetLength(Result, 0);
  if (M.RtxOffset < 1) or (M.RtxLength < SM_RTX_TRAIL_SIZE) then
    Exit;
  start := M.RtxOffset - 1;
  n := M.RtxLength - SM_RTX_TRAIL_SIZE;
  if (n <= 0) or (start >= Length(Rtx)) then
    Exit;
  { Python 的 rtx[start:start+n] 越界时会截断，这里同样截断，不报错。 }
  if start + n > Length(Rtx) then
    n := Length(Rtx) - start;
  SetLength(Result, n);
  Move(Rtx[start], Result[0], n);
end;

function MemberTextById(const Mem, Rtx: TBytes; Member: Integer): TBytes;
var
  base: Integer;
  m: TSMTextMemRecord;
begin
  SetLength(Result, 0);
  if Member < 1 then
    Exit;
  base := (Member - 1) * SM_TEXT_MEMREC;
  if base + SM_TEXT_MEMREC > Length(Mem) then
    Exit;
  m.Member := Member;
  m.UseCount := GetI32(Mem, base + SM_MEM_USE_COUNT);
  m.LinkType := Mem[base + SM_MEM_LINK_TYPE];
  m.RtxOffset := GetI32(Mem, base + SM_MEM_RTX_OFFSET);
  m.RtxLength := GetI32(Mem, base + SM_MEM_RTX_LENGTH);
  m.LstRelated := GetI32(Mem, base + SM_MEM_LST_RELATED);
  Result := MemberText(Rtx, m);
end;

function MemberTextOf(const Rtx: TBytes; const Mem: TSMTextMem;
  Member: Integer): TBytes;
begin
  Result := nil;
  if (Member < 1) or (Member > Length(Mem)) then
    Exit;
  Result := MemberText(Rtx, Mem[Member - 1]);
end;

{ ------------------------------------------------------------------ 排序键 }

function PtrSortKey(const Text: TBytes): TBytes;
begin
  { 先换 '[...]'（5 字节），再换 '[.]'（3 字节）——顺序与参考实现一致。 }
  Result := ReplacePattern(Text, MARK_DOTS, SM_PTR_KEY_MARK);
  Result := ReplacePattern(Result, MARK_DOT, SM_PTR_KEY_MARK);
end;

function PtrSortKeyString(const S: string): RawByteString;
var
  src, key: TBytes;
  n: Integer;
begin
  { string 是 UTF-8 编码的字节串，直接取字节，不做任何字符级转换。 }
  n := Length(S);
  SetLength(src, n);
  if n > 0 then
    Move(S[1], src[0], n);
  key := PtrSortKey(src);
  SetLength(Result, Length(key));
  if Length(key) > 0 then
    Move(key[0], Result[1], Length(key));
end;

function PtrIds(const Ptr: TBytes): TSMIntArray;
var
  n, i: Integer;
begin
  n := Length(Ptr) div SM_TEXT_PTRREC;
  SetLength(Result, n);
  for i := 0 to n - 1 do
    Result[i] := GetI32(Ptr, i * SM_TEXT_PTRREC);
end;

function PtrInsertPosition(const Ptr: TBytes; const Mem: TSMTextMem;
  const Rtx: TBytes; const NewText: TBytes; ExcludeMember: Integer): Integer;
var
  key: TBytes;
  i, otherId: Integer;
  other: TBytes;
begin
  key := PtrSortKey(NewText);
  i := 0;
  while i + SM_TEXT_PTRREC <= Length(Ptr) do
  begin
    otherId := GetI32(Ptr, i);
    { ExcludeMember 用于“已有成员换内容后重新定位”：跳过它自己的旧条目，
      否则相等键会让它落到自己后面，产生一位偏移。0 表示不排除。 }
    if (ExcludeMember <> 0) and (otherId = ExcludeMember) then
    begin
      Inc(i, SM_TEXT_PTRREC);
      Continue;
    end;
    other := MemberTextOf(Rtx, Mem, otherId);
    { 严格小于才插到它前面：键相同的成员保持“新条目排在后面”，与稳定排序一致。 }
    if CompareBytes(key, PtrSortKey(other)) < 0 then
      Exit(i);
    Inc(i, SM_TEXT_PTRREC);
  end;
  Result := Length(Ptr);
end;

{ ------------------------------------------------------------------ 引用链 }

function ChainSlots(const Lst: TBytes; StartNode: Integer): TSMIntArray;
var
  count, cur, guard, n, off: Integer;
begin
  SetLength(Result, 0);
  count := Length(Lst) div SM_TEXT_LSTREC;
  cur := StartNode;
  guard := 0;
  n := 0;
  while (cur <> 0) and (cur >= 1) and (cur <= count) and (guard < 1000) do
  begin
    off := (cur - 1) * SM_TEXT_LSTREC;
    SetLength(Result, n + 1);
    Result[n] := GetI32(Lst, off);
    cur := GetI32(Lst, off + 4);
    Inc(n);
    Inc(guard);
  end;
end;

function ChainToString(const Chain: TSMIntArray): string;
var
  i: Integer;
begin
  Result := '[';
  for i := 0 to High(Chain) do
  begin
    if i > 0 then
      Result := Result + ', ';
    Result := Result + IntToStr(Chain[i]);
  end;
  Result := Result + ']';
end;

function VerifyChains(const Mem, Lst: TBytes): TStringList;
var
  recs: TSMTextMem;
  i: Integer;
  chain: TSMIntArray;
begin
  Result := TStringList.Create;
  try
    recs := ParseMem(Mem);
    for i := 0 to High(recs) do
    begin
      if recs[i].LstRelated <> 0 then
        chain := ChainSlots(Lst, recs[i].LstRelated)
      else
        SetLength(chain, 0);
      if Length(chain) <> recs[i].UseCount then
        Result.Add(Format('member %d: useCount=%d but chain=%s',
          [recs[i].Member, recs[i].UseCount, ChainToString(chain)]));
    end;
  except
    Result.Free;
    raise;
  end;
end;

{ ------------------------------------------------------------------ 写入 }

{ mem 记录编码：只写已验证的四个字段 + linkType，其余字节留 0。 }
function EncodeMemRecord(Offset, Length, UseCount, LstRelated: Integer): TBytes;
begin
  SetLength(Result, SM_TEXT_MEMREC);
  FillChar(Result[0], SM_TEXT_MEMREC, 0);
  PutI32(Result, SM_MEM_USE_COUNT, UseCount);
  Result[SM_MEM_LINK_TYPE] := SM_TEXT_LINK_INLINE;
  PutI32(Result, SM_MEM_RTX_OFFSET, Offset);
  PutI32(Result, SM_MEM_RTX_LENGTH, Length);
  PutI32(Result, SM_MEM_LST_RELATED, LstRelated);
end;

function AddTextLinked(var Rtx, Mem, Lst, Ptr: TBytes;
  const TextBytes: TBytes; RefSlot: Integer): Integer;
var
  newId, newNode, offset, blobLen, textLen, insertAt: Integer;
  blob, rec, node, ptrEntry, nRtx, nMem, nLst, nPtr: TBytes;
  memParsed: TSMTextMem;
  i: Integer;
begin
  { ---------- 1. 先把所有输入校验完，失败就抛异常，var 参数一个字节不动 ---------- }
  textLen := Length(TextBytes);
  for i := 0 to textLen - 1 do
    if TextBytes[i] = 0 then
      raise ESMTextRegError.Create('文本里不允许出现 0x00（会撞上 rtx 记录分隔符）');

  if Length(Mem) mod SM_TEXT_MEMREC <> 0 then
    raise ESMTextRegError.CreateFmt('Text.mem 长度 %d 不是 %d 的整数倍（文件被截断）',
      [Length(Mem), SM_TEXT_MEMREC]);
  if Length(Lst) mod SM_TEXT_LSTREC <> 0 then
    raise ESMTextRegError.CreateFmt('Text.lst 长度 %d 不是 %d 的整数倍（文件被截断）',
      [Length(Lst), SM_TEXT_LSTREC]);
  if Length(Ptr) mod SM_TEXT_PTRREC <> 0 then
    raise ESMTextRegError.CreateFmt('Text.ptr 长度 %d 不是 %d 的整数倍（文件被截断）',
      [Length(Ptr), SM_TEXT_PTRREC]);
  if RefSlot < 1 then
    raise ESMTextRegError.CreateFmt('RefSlot 必须是一基元素槽位（>=1），实际 %d', [RefSlot]);
  if textLen > 0 then
  begin
    if textLen + SM_RTX_TRAIL_SIZE > High(Integer) then
      raise ESMTextRegError.Create('文本过长');
  end;

  { 新成员号 = mem 行数 + 1；新节点号 = lst 节点数 + 1 }
  newId := Length(Mem) div SM_TEXT_MEMREC + 1;
  newNode := Length(Lst) div SM_TEXT_LSTREC + 1;
  offset := Length(Rtx) + 1;                        { 一基 }
  blobLen := textLen + SM_RTX_TRAIL_SIZE;
  if (newId < 1) or (newNode < 1) or (offset < 1) or (blobLen < SM_RTX_TRAIL_SIZE) then
    raise ESMTextRegError.Create('成员号/偏移溢出，注册表过大');

  memParsed := ParseMem(Mem);

  { ---------- 2. 在局部变量里把四份新内容全部拼好 ---------- }

  { rtx 记录：<文本> 0x00 <int32 成员号> 0x01 }
  SetLength(blob, blobLen);
  if textLen > 0 then
    Move(TextBytes[0], blob[0], textLen);
  blob[textLen] := $00;
  PutI32(blob, textLen + 1, newId);
  blob[textLen + 1 + 4] := $01;

  { mem 记录：一条新链，useCount=1，链头就是新节点 }
  rec := EncodeMemRecord(offset, blobLen, 1, newNode);

  { lst 节点：指向本元素槽位，next=0 结束 }
  SetLength(node, SM_TEXT_LSTREC);
  PutI32(node, 0, RefSlot);
  PutI32(node, 4, 0);

  { ptr：按排序键找插入位置 }
  insertAt := PtrInsertPosition(Ptr, memParsed, Rtx, TextBytes);
  SetLength(ptrEntry, SM_TEXT_PTRREC);
  PutI32(ptrEntry, 0, newId);

  nRtx := ConcatBytes(Rtx, blob);
  nMem := ConcatBytes(Mem, rec);
  nLst := ConcatBytes(Lst, node);
  nPtr := InsertBytes(Ptr, ptrEntry, insertAt);

  { ---------- 3. 一次性提交 ---------- }
  Rtx := nRtx;
  Mem := nMem;
  Lst := nLst;
  Ptr := nPtr;
  Result := newId;
end;

end.
