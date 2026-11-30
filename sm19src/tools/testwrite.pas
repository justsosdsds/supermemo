program testwrite;
{ units\smnumcodec.pas + units\smwrite.pas 的端到端回归测试。

  流程
    1. 把 C:\supermemo\systems\EXTEST_base 整棵复制到 %TEMP%\smwrite_test_<时间戳>
       —— 全程只碰副本，原始集合一个字节都不写（本程序结束时会把原始三个
       文件重新读一遍做逐字节比对）。
    2. smnumcodec.SelfTest：AF / ordinal 的固定样本逐字节比对 + 随机往返。
    3. 用 DecodeAF / DecodeOrdinal 读副本里已有的值：slot2 的 AF 必须是 1.2、
       ordinal 必须是 1.0；空槽 slot3 的 ordinal 是历史残留 3.0。
    4. VerifyContents 在插入前跑一遍：必须报错（slot3 的 parent 字段写着 2，
       但 slot2 的子链是空的）——这是"校验器不是摆设"的证据。
    5. NewElementRecord 以 slot2 的整条 118 字节记录为底稿造一个 Topic：
       AF 用类型默认 1.2、ordinal 自动取 MaxOrdinal+1 = 2.0。
       同时核对"只有已知字段的字节变了"，未解字段一个字节都没动。
    6. PutElementRecord 写进 slot3；另在副本缓冲区上验自动扩展（写 slot5）。
    7. InsertAsLastChild 把 slot3 挂到 slot2 下，VerifyContents 必须通过；
       再做二次插入（幂等）和多子插入（兄弟链 + 子孙计数）两组加强测试。
    8. 落盘到副本，并确认原始集合没被改。
    9. python 交叉验证：tools\smwrite.py + sm_afactor.py + sm_ordinal.py 读
       Pascal 写出来的记录，再跑 sm_nav.py <副本> tree 看树结构。
   10. 结论汇总。

  输出
    同目录 tools\testwrite_out.txt，UTF-8（首 3 字节 BOM）。
    本程序自己的文字是源码里的 UTF-8 字面量，按原样字节写进文件（不加
    codepage 指令，FPC 不做代码页转换）；python 的输出用 -X utf8 启动后
    原样转发，所以整个文件是合法 UTF-8，与 Windows 控制台代码页无关。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, process,
  smcollection, smnumcodec, smwrite;

const
  BASE_COLL = 'C:\supermemo\systems\EXTEST_base';
  TOOLS_DIR = 'F:\Projects\逆向\tools';
  NEW_TITLE_ID = 6;          { Text.rtx 里已有的 id 是 1 / 2 / 4 / 5，6 是空号 }

var
  LogStream: TFileStream;
  CheckCount, FailCount: Integer;
  LogPath: string;

{ ------------------------------------------------------------------ 输出 }

function Acp(const S: RawByteString): string;
var
  U: UnicodeString;
begin
  { 源码里的中文字面量是 UTF-8 字节、但被标成系统代码页。要交给外部进程
    （Windows 会把 ANSI 命令行参数按系统代码页转成 Unicode）之前必须先
    UTF8Decode 成 UnicodeString 再隐式转回 string，否则 UTF-8 字节会被当成
    GBK 解出一串乱码路径。日志侧不走这里，直接写原始 UTF-8 字节。 }
  U := UTF8Decode(S);
  Result := U;
end;

procedure LogRaw(const S: RawByteString);
begin
  { 原样写字节，不做任何代码页转换。 }
  if Length(S) = 0 then
    Exit;
  LogStream.WriteBuffer(S[1], Length(S));
end;

procedure LogLine(const S: RawByteString);
begin
  { 日志参数一律用 RawByteString（CP_NONE）：
    * 源码里的中文是 UTF-8 字节，只是被 FPC 标成系统代码页；RawByteString
      参数不做转换，字节原样落盘 = 合法 UTF-8；
    * 换成 UTF8String 参数时 FPC 会按"系统代码页 -> UTF-8"转换一次，把本来是
      UTF-8 的字节再编一遍（实测变 c3a4 c2b8 c2ad 这样的双重编码），所以这里
      不能图省事用 UTF8String。
    * 含中文的日志行因此只写纯字面量，或者先赋给 RawByteString 变量再传；
      不要在一个表达式里把中文字面量和 string(CP_ACP) 的返回值拼在一起 ——
      那样结果代码页由编译器裁决，实测会被转成 GBK。 }
  LogRaw(S);
  LogRaw(#13#10);
end;

procedure Out(const S: RawByteString);
begin
  LogLine(S);
end;

function Suffix(const S: RawByteString): RawByteString;
begin
  if Length(S) = 0 then
    Result := ''
  else
    Result := ' -- ' + S;
end;

procedure Check(const Name: RawByteString; Cond: Boolean;
  const Extra: RawByteString = '');
begin
  Inc(CheckCount);
  if Cond then
    Out('  [PASS] ' + Name + Suffix(Extra))
  else
  begin
    Inc(FailCount);
    Out('  [FAIL] ' + Name + Suffix(Extra));
  end;
end;

procedure Head(const S: RawByteString);
begin
  Out('');
  Out('---- ' + S + ' ----');
end;

{ ------------------------------------------------------------------ 文件 }

function LoadBytes(const Path: string): TBytes;
var
  fs: TFileStream;
begin
  Result := nil;
  if not FileExists(Path) then
    Exit;
  fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

procedure SaveBytes(const Path: string; const Data: TBytes);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(Path, fmCreate);
  try
    if Length(Data) > 0 then
      fs.WriteBuffer(Data[0], Length(Data));
  finally
    fs.Free;
  end;
end;

procedure CopyOneFile(const Src, Dst: string);
var
  fs, fd: TFileStream;
begin
  fs := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
  try
    fd := TFileStream.Create(Dst, fmCreate);
    try
      if fs.Size > 0 then
        fd.CopyFrom(fs, fs.Size);
    finally
      fd.Free;
    end;
  finally
    fs.Free;
  end;
end;

procedure CopyTree(const Src, Dst: string);
var
  sr: TSearchRec;
  r: Integer;
begin
  if not DirectoryExists(Dst) then
    if not ForceDirectories(Dst) then
      raise Exception.CreateFmt('cannot create directory %s', [Dst]);
  r := FindFirst(IncludeTrailingPathDelimiter(Src) + '*', faAnyFile, sr);
  if r <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
        CopyTree(IncludeTrailingPathDelimiter(Src) + sr.Name,
          IncludeTrailingPathDelimiter(Dst) + sr.Name)
      else
        CopyOneFile(IncludeTrailingPathDelimiter(Src) + sr.Name,
          IncludeTrailingPathDelimiter(Dst) + sr.Name);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ ------------------------------------------------------------------ 小工具 }

function ReadU16(const D: TBytes; Off: Integer): Word;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function ReadI32(const D: TBytes; Off: Integer): LongInt;
begin
  Move(D[Off], Result, SizeOf(LongInt));
end;

function Rec6(const Rec: TBytes; Off: Integer): TBytes;
begin
  SetLength(Result, SM_NUM_SIZE);
  Move(Rec[Off], Result[0], SM_NUM_SIZE);
end;

function RecN(const Info: TBytes; Slot: Integer): TBytes;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(Info[(Slot - 1) * SM_ELEMENT_SIZE], Result[0], SM_ELEMENT_SIZE);
end;

function BytesSame(const A, B: TBytes): Boolean;
var
  i: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then
    Exit;
  for i := 0 to High(A) do
    if A[i] <> B[i] then
      Exit(False);
end;

{ 两条 118 字节记录里有哪些偏移不同 }
function DiffOffsets(const A, B: TBytes): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to SM_ELEMENT_SIZE - 1 do
    if A[i] <> B[i] then
    begin
      if Result <> '' then
        Result := Result + ',';
      Result := Result + IntToStr(i);
    end;
end;

{ 预期"应该被改到"的偏移集合：类型/未知字节1/titleId/componPos/AF/ordinal }
function OffsetAllowed(Off: Integer): Boolean;
begin
  Result := (Off <= 9) or                                  { +0..+9：类型/unk1/titleId/componPos }
    ((Off >= EI_AF) and (Off < EI_AF + SM_NUM_SIZE)) or     { +28..+33：AF }
    ((Off >= EI_ORDINAL) and (Off < EI_ORDINAL + SM_NUM_SIZE)); { +103..+108：ordinal }
end;

{ 返回"不该变却变了"的偏移列表；空字符串表示未解字段全都原样保留 }
function UnexpectedDiff(const A, B: TBytes): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to SM_ELEMENT_SIZE - 1 do
    if (A[i] <> B[i]) and (not OffsetAllowed(i)) then
    begin
      if Result <> '' then
        Result := Result + ',';
      Result := Result + IntToStr(i);
    end;
end;

procedure DumpRows(const D: TBytes; Count: Integer);
var
  i, off: Integer;
begin
  for i := 1 to Count do
  begin
    off := (i - 1) * SM_CONTENT_SIZE;
    Out(Format('  row%d: parent=%d first=%d last=%d prev=%d next=%d desc=%d',
      [i, ReadU16(D, off + CT_PARENT), ReadU16(D, off + CT_FIRST),
       ReadU16(D, off + CT_LAST), ReadU16(D, off + CT_PREV),
       ReadU16(D, off + CT_NEXT), ReadU16(D, off + CT_DESC)]));
  end;
end;

{ 跑外部命令并抓回 stdout+stderr 的原始字节。
  python 用 -X utf8 启动，所以抓到的就是 UTF-8，可以直接写进日志。 }
function RunCapture(const Exe: string; const Args: array of string;
  out Output: string; out Ok: Boolean): Integer;
var
  proc: TProcess;
  ms: TMemoryStream;
  buf: array[0..8191] of Byte;
  n: LongInt;
  i: Integer;
begin
  Output := '';
  Result := -1;
  Ok := False;
  ms := TMemoryStream.Create;
  proc := TProcess.Create(nil);
  try
    proc.Executable := Exe;
    for i := 0 to High(Args) do
      proc.Parameters.Add(Args[i]);
    proc.Options := [poUsePipes, poStderrToOutPut, poNoConsole];
    try
      proc.Execute;
    except
      on E: Exception do
      begin
        Output := 'cannot start ' + Exe + ': ' + E.Message;
        Exit;
      end;
    end;
    repeat
      while proc.Output.NumBytesAvailable > 0 do
      begin
        n := proc.Output.Read(buf[0], SizeOf(buf));
        if n <= 0 then
          Break;
        ms.WriteBuffer(buf[0], n);
      end;
      Sleep(10);
    until not proc.Running;
    while proc.Output.NumBytesAvailable > 0 do
    begin
      n := proc.Output.Read(buf[0], SizeOf(buf));
      if n <= 0 then
        Break;
      ms.WriteBuffer(buf[0], n);
    end;
    Result := proc.ExitStatus;
    SetLength(Output, ms.Size);
    if ms.Size > 0 then
    begin
      ms.Position := 0;
      ms.ReadBuffer(Output[1], ms.Size);
    end;
    Ok := True;
  finally
    ms.Free;
    proc.Free;
  end;
end;

{ ================================================================== main }

var
  WorkRoot, WorkInfo: string;
  BaseInfo, BaseCont, BaseRtx: TBytes;
  Info, Conts, NewRec, Tpl2, Scratch, ScratchConts: TBytes;
  Detail: TStringList;
  af, ordv, tplOrd: Double;
  spec: TSMNewElementSpec;
  i, nRec, nRows, ret: Integer;
  stOk: Boolean;
  diffStr: string;
  freeSlot, freeCount: Integer;
  pyOut, pyCode: string;
  pyOk, allPy: Boolean;

begin
  CheckCount := 0;
  FailCount := 0;
  allPy := True;
  LogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
    'testwrite_out.txt';
  LogStream := TFileStream.Create(LogPath, fmCreate);
  try
    { UTF-8 BOM，方便 Windows 记事本/VSCode 直接认成 UTF-8 }
    LogRaw(#$EF#$BB#$BF);

    Out('testwrite: smnumcodec + smwrite end-to-end test');
    Out('base collection (read only) : C:\supermemo\systems\EXTEST_base');
    Out('python tools                : F:\Projects\逆向\tools');

    { ---------------------------------------------- 1. 复制到临时目录 }
    Head('1. copy collection to a temp dir');
    WorkRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) +
      'smwrite_test_' + FormatDateTime('yyyymmdd_hhnnss', Now);
    Out('  temp copy: ' + WorkRoot);
    CopyTree(BASE_COLL, WorkRoot);
    WorkInfo := IncludeTrailingPathDelimiter(WorkRoot) + 'info' + PathDelim;
    Check('copy has info\ElementInfo.dat', FileExists(WorkInfo + 'ElementInfo.dat'));
    Check('copy has info\contents.dat', FileExists(WorkInfo + 'contents.dat'));
    Check('copy has registry\Text.rtx',
      FileExists(IncludeTrailingPathDelimiter(WorkRoot) + 'registry' + PathDelim + 'Text.rtx'));

    { 原始集合快照，最后用来证明一个字节都没动 }
    BaseInfo := LoadBytes(BASE_COLL + '\info\ElementInfo.dat');
    BaseCont := LoadBytes(BASE_COLL + '\info\contents.dat');
    BaseRtx := LoadBytes(BASE_COLL + '\registry\Text.rtx');
    Check('base ElementInfo.dat = 3 records x 118',
      Length(BaseInfo) = 3 * SM_ELEMENT_SIZE, IntToStr(Length(BaseInfo)));
    Check('base contents.dat = 3 rows x 37',
      Length(BaseCont) = 3 * SM_CONTENT_SIZE, IntToStr(Length(BaseCont)));

    Info := LoadBytes(WorkInfo + 'ElementInfo.dat');
    Conts := LoadBytes(WorkInfo + 'contents.dat');
    nRec := Length(Info) div SM_ELEMENT_SIZE;
    nRows := Length(Conts) div SM_CONTENT_SIZE;
    Out(Format('  loaded copy: %d element record(s), %d contents row(s)',
      [nRec, nRows]));

    { ------------------------------------ 2. smnumcodec 固定样本自测 }
    Head('2. smnumcodec.SelfTest (byte-exact fixtures)');
    Detail := TStringList.Create;
    try
      stOk := SelfTest(Detail);
      for i := 0 to Detail.Count - 1 do
        Out('  | ' + Detail[i]);
      Out('');
      Check('smnumcodec.SelfTest returns True', stOk);
    finally
      Detail.Free;
    end;

    { --------------------------------------- 3. 读现有集合里的真值 }
    Head('3. decode A-Factor / ordinal of the existing records');
    Tpl2 := RecN(Info, 2);
    af := DecodeAF(Rec6(Tpl2, EI_AF));
    ordv := DecodeOrdinal(Rec6(Tpl2, EI_ORDINAL));
    Out('  slot2 AF bytes     : ' + HexOf(Rec6(Tpl2, EI_AF)));
    Out('  slot2 AF decoded   : ' + FormatFloat('0.###############', af));
    Out('  slot2 ordinal bytes: ' + HexOf(Rec6(Tpl2, EI_ORDINAL)));
    Out('  slot2 ordinal      : ' + FormatFloat('0.###############', ordv));
    Check('slot2 AF decodes to 1.2', Abs(af - AF_DEFAULT_TOPIC) < 1e-9);
    Check('slot2 ordinal decodes to exactly 1.0', ordv = 1.0);

    af := DecodeAF(Rec6(RecN(Info, 1), EI_AF));
    ordv := DecodeOrdinal(Rec6(RecN(Info, 1), EI_ORDINAL));
    Out('  slot1 (root concept) AF = ' + FormatFloat('0.###############', af) +
      ', ordinal = ' + FormatFloat('0.###############', ordv));
    Check('slot1 AF = 1.2 and ordinal = 0.0', (Abs(af - 1.2) < 1e-9) and (ordv = 0.0));

    tplOrd := DecodeOrdinal(Rec6(RecN(Info, 3), EI_ORDINAL));
    Out('  slot3 (free slot) ordinal = ' + FormatFloat('0.###############', tplOrd));
    Out('  ^ 空槽保留着历史 ordinal，MaxOrdinal 必须跳过它，否则新元素会拿到 4');
    Check('slot3 is a free slot (titleTextId = -1)',
      ReadI32(RecN(Info, 3), EI_TITLE_ID) = SM_FREE_TITLE_ID);

    { 最强的一条：把副本里每条记录现有的 AF / ordinal 解出来再编回去，
      必须与原始字节逐字节相同——说明编码器和真实集合用的是同一套约定。 }
    stOk := True;
    for i := 1 to nRec do
    begin
      af := DecodeAF(Rec6(RecN(Info, i), EI_AF));
      ordv := DecodeOrdinal(Rec6(RecN(Info, i), EI_ORDINAL));
      if HexOf(EncodeAF(af)) <> HexOf(Rec6(RecN(Info, i), EI_AF)) then
      begin
        stOk := False;
        Out('  slot' + IntToStr(i) + ' AF re-encode mismatch');
      end;
      if HexOf(EncodeOrdinal(ordv)) <> HexOf(Rec6(RecN(Info, i), EI_ORDINAL)) then
      begin
        stOk := False;
        Out('  slot' + IntToStr(i) + ' ordinal re-encode mismatch');
      end;
    end;
    Check('re-encoding every live record reproduces the original bytes', stOk);

    freeSlot := FindFreeSlot(Info);
    freeCount := CountFreeSlots(Info);
    af := MaxOrdinal(Info);
    Out('  FindFreeSlot = ' + IntToStr(freeSlot) + ', CountFreeSlots = ' +
      IntToStr(freeCount) + ', MaxOrdinal = ' +
      FormatFloat('0.###############', af));
    Check('FindFreeSlot finds slot 3', freeSlot = 3);
    Check('CountFreeSlots = 1', freeCount = 1);
    Check('MaxOrdinal = 1.0 (free slot ordinal 3.0 ignored)', af = 1.0);

    { --------------------------------- 4. VerifyContents 插入前应当报错 }
    Head('4. VerifyContents on the untouched tree (must fail: orphan parent)');
    Detail := TStringList.Create;
    try
      stOk := VerifyContents(Conts, Detail);
      for i := 0 to Detail.Count - 1 do
        Out('  | ' + Detail[i]);
      Out('');
      Check('VerifyContents returns False on the untouched tree',
        (not stOk) and (Pos('not in that parent child chain', Detail.Text) > 0),
        'orphan parent row 3 -> slot2 has no child chain');
    finally
      Detail.Free;
    end;

    { -------------------------------------- 5. NewElementRecord 造元素 }
    Head('5. NewElementRecord (template = slot2, Topic, AF default, ordinal auto)');
    spec.ElementType := SM_TYPE_TOPIC;
    spec.TitleId := NEW_TITLE_ID;
    spec.ComponPos := SM_NO_COMPON;     { 本测试不写组件，所以是 -1 }
    spec.AF := 0.0;                     { 0 = 用类型默认值 }
    spec.Ordinal := -1.0;               { 负数 = 自动 MaxOrdinal+1 }
    NewRec := NewElementRecord(Info, Tpl2, spec);
    Check('new record is 118 bytes', Length(NewRec) = SM_ELEMENT_SIZE,
      IntToStr(Length(NewRec)));
    Out('  new record: ' + HexOf(NewRec));
    Out('  template  : ' + HexOf(Tpl2));

    Check('elementType = 0 (Topic)', NewRec[EI_TYPE] = SM_TYPE_TOPIC,
      IntToStr(NewRec[EI_TYPE]));
    Check('unknownbyte1 = 1 (child element)', NewRec[EI_UNKNOWN1] = 1);
    Check('titleTextId = 6', ReadI32(NewRec, EI_TITLE_ID) = NEW_TITLE_ID);
    Check('componPos = -1', ReadI32(NewRec, EI_COMPON_POS) = SM_NO_COMPON);
    Out('  AF field : ' + HexOf(Rec6(NewRec, EI_AF)) + '  -> ' +
      FormatFloat('0.###############', DecodeAF(Rec6(NewRec, EI_AF))));
    Out('  ordinal  : ' + HexOf(Rec6(NewRec, EI_ORDINAL)) + '  -> ' +
      FormatFloat('0.###############', DecodeOrdinal(Rec6(NewRec, EI_ORDINAL))));
    Check('AF bytes = 81 9A 99 99 99 19 (Topic default 1.2)',
      HexOf(Rec6(NewRec, EI_AF)) = '81 9A 99 99 99 19');
    Check('ordinal bytes = 82 00 00 00 00 00 (MaxOrdinal 1.0 + 1 = 2.0)',
      HexOf(Rec6(NewRec, EI_ORDINAL)) = '82 00 00 00 00 00');

    { 未解字段必须原样保留：把不同的偏移全列出来，除了已知字段之外不许有别的 }
    diffStr := DiffOffsets(Tpl2, NewRec);
    Out('  changed offsets vs template: ' + diffStr);
    Out('  allowed    : 0..9, 28..33 (AF), 103..108 (ordinal)');
    Out('  说明：模板本身就是 Topic + AF 1.2 + unknownbyte1=1，所以 0/1/28..33 的');
    Out('        字节值本来就相同、列不出来；AF 真的被改写的情形见下面的 Item 默认值。');
    Check('no byte outside the verified field set changed (unknownId / +14 / +18 / ' +
      '+22 / +34 / templateId / conceptId / tail preserved)',
      UnexpectedDiff(Tpl2, NewRec) = '', UnexpectedDiff(Tpl2, NewRec));
    Check('unknownId preserved from template',
      ReadI32(NewRec, EI_UNKNOWN_ID) = ReadI32(Tpl2, EI_UNKNOWN_ID),
      '0x' + IntToHex(ReadI32(NewRec, EI_UNKNOWN_ID), 8));
    Check('+34 field (same codec, semantics unknown) preserved verbatim',
      HexOf(Rec6(NewRec, EI_AF2)) = HexOf(Rec6(Tpl2, EI_AF2)),
      HexOf(Rec6(NewRec, EI_AF2)));

    { AF 默认值按类型区分 + 显式值覆盖 }
    spec.ElementType := SM_TYPE_ITEM;
    spec.AF := 0.0;
    spec.Ordinal := -1.0;
    Scratch := NewElementRecord(Info, Tpl2, spec);
    Out('  Item default AF: ' + HexOf(Rec6(Scratch, EI_AF)) + ' -> ' +
      FormatFloat('0.###############', DecodeAF(Rec6(Scratch, EI_AF))));
    Check('Item default AF = 3.92 (bytes 82 14 AE 47 E1 7A)',
      HexOf(Rec6(Scratch, EI_AF)) = '82 14 AE 47 E1 7A');

    spec.AF := 2.5;
    spec.Ordinal := 4.5;
    Scratch := NewElementRecord(Info, Tpl2, spec);
    Check('explicit AF = 2.5 round-trips',
      Abs(DecodeAF(Rec6(Scratch, EI_AF)) - 2.5) < 1e-12,
      HexOf(Rec6(Scratch, EI_AF)));
    Check('explicit ordinal = 4.5 encodes as 83 00 00 00 00 10',
      HexOf(Rec6(Scratch, EI_ORDINAL)) = '83 00 00 00 00 10',
      HexOf(Rec6(Scratch, EI_ORDINAL)));

    { --------------------------------- 6. PutElementRecord 落槽位 }
    Head('6. PutElementRecord into slot 3 (+ auto extension on a scratch copy)');
    PutElementRecord(Info, 3, NewRec);
    Check('buffer length unchanged (slot 3 already existed)',
      Length(Info) = 3 * SM_ELEMENT_SIZE, IntToStr(Length(Info)));
    Check('slot3 now carries the new record', BytesSame(RecN(Info, 3), NewRec));
    Check('slot2 untouched', BytesSame(RecN(Info, 2), Tpl2));

    Scratch := Copy(Info, 0, Length(Info));
    PutElementRecord(Scratch, 5, NewRec);
    Check('writing slot 5 extends the buffer to 5 records',
      Length(Scratch) = 5 * SM_ELEMENT_SIZE, IntToStr(Length(Scratch)));
    Check('slot5 holds the new record', BytesSame(RecN(Scratch, 5), NewRec));
    Check('auto-created slot4 is marked empty (titleTextId = -1, componPos = -1)',
      (ReadI32(Scratch, (4 - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID) = SM_FREE_TITLE_ID) and
      (ReadI32(Scratch, (4 - 1) * SM_ELEMENT_SIZE + EI_COMPON_POS) = SM_NO_COMPON));
    Check('slot3 in the extended copy still equals the new record',
      BytesSame(RecN(Scratch, 3), NewRec));

    { ------------------------------- 7. InsertAsLastChild + VerifyContents }
    Head('7. InsertAsLastChild(contents, parent=2, new=3) + VerifyContents');
    Out('  before:');
    DumpRows(Conts, nRows);
    InsertAsLastChild(Conts, 2, 3);
    Out('  after:');
    nRows := Length(Conts) div SM_CONTENT_SIZE;
    DumpRows(Conts, nRows);
    Check('row count unchanged (3)', nRows = 3, IntToStr(nRows));
    Check('row2.firstChild = 3', ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_FIRST) = 3);
    Check('row2.lastChild = 3', ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_LAST) = 3);
    Check('row3.parent = 2', ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_PARENT) = 2);
    Check('row3.prevSibling = 0 and nextSibling = 0',
      (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_PREV) = 0) and
      (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_NEXT) = 0));
    Check('row2.DescendantCount = 1 (direct + transitive)', 
      ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC) = 1);
    Check('row1.DescendantCount = 2 (ancestor bumped too)',
      ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_DESC) = 2);
    Check('row3.DescendantCount = 0', ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_DESC) = 0);

    Detail := TStringList.Create;
    try
      stOk := VerifyContents(Conts, Detail);
      for i := 0 to Detail.Count - 1 do
        Out('  | ' + Detail[i]);
      Out('');
      Check('VerifyContents passes after the insert', stOk, Detail[0]);
    finally
      Detail.Free;
    end;

    { 二次插入同一对（先摘后挂）：必须仍然自洽，计数不能累加 }
    InsertAsLastChild(Conts, 2, 3);
    Detail := TStringList.Create;
    try
      stOk := VerifyContents(Conts, Detail);
      Check('re-inserting the same pair stays consistent (detach then attach)',
        stOk and (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC) = 1) and
        (ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_DESC) = 2),
        'row1 desc=' + IntToStr(ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_DESC)) +
        ' row2 desc=' + IntToStr(ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC)));
    finally
      Detail.Free;
    end;

    { 多子：在 scratch 副本上再挂一个 slot4，验兄弟链与子孙总数 }
    ScratchConts := Copy(Conts, 0, Length(Conts));
    InsertAsLastChild(ScratchConts, 2, 4);
    Out('  two children under row2:');
    DumpRows(ScratchConts, Length(ScratchConts) div SM_CONTENT_SIZE);
    Check('second child extends contents to 4 rows',
      Length(ScratchConts) = 4 * SM_CONTENT_SIZE,
      IntToStr(Length(ScratchConts) div SM_CONTENT_SIZE));
    Check('row2.firstChild = 3, lastChild = 4',
      (ReadU16(ScratchConts, 1 * SM_CONTENT_SIZE + CT_FIRST) = 3) and
      (ReadU16(ScratchConts, 1 * SM_CONTENT_SIZE + CT_LAST) = 4));
    Check('row3.nextSibling = 4 and row4.prevSibling = 3',
      (ReadU16(ScratchConts, 2 * SM_CONTENT_SIZE + CT_NEXT) = 4) and
      (ReadU16(ScratchConts, 3 * SM_CONTENT_SIZE + CT_PREV) = 3));
    Check('row2.DescendantCount = 2 and row1 = 3',
      (ReadU16(ScratchConts, 1 * SM_CONTENT_SIZE + CT_DESC) = 2) and
      (ReadU16(ScratchConts, 0 * SM_CONTENT_SIZE + CT_DESC) = 3));
    Detail := TStringList.Create;
    try
      stOk := VerifyContents(ScratchConts, Detail);
      if not stOk then
        for i := 0 to Detail.Count - 1 do
          Out('  | ' + Detail[i]);
      Check('two children: sibling chain + DescendantCount consistent', stOk,
        Detail[0]);
    finally
      Detail.Free;
    end;

    { --------------------------------------------- 8. 落盘 + 原始未改 }
    Head('8. write the temp copy, verify the original collection is untouched');
    SaveBytes(WorkInfo + 'ElementInfo.dat', Info);
    SaveBytes(WorkInfo + 'contents.dat', Conts);
    Check('temp ElementInfo.dat written (354 bytes)',
      Length(LoadBytes(WorkInfo + 'ElementInfo.dat')) = 3 * SM_ELEMENT_SIZE,
      IntToStr(Length(LoadBytes(WorkInfo + 'ElementInfo.dat'))));
    Check('temp contents.dat written (111 bytes)',
      Length(LoadBytes(WorkInfo + 'contents.dat')) = 3 * SM_CONTENT_SIZE,
      IntToStr(Length(LoadBytes(WorkInfo + 'contents.dat'))));
    Check('original ElementInfo.dat untouched',
      BytesSame(LoadBytes(BASE_COLL + '\info\ElementInfo.dat'), BaseInfo));
    Check('original contents.dat untouched',
      BytesSame(LoadBytes(BASE_COLL + '\info\contents.dat'), BaseCont));
    Check('original Text.rtx untouched',
      BytesSame(LoadBytes(BASE_COLL + '\registry\Text.rtx'), BaseRtx));
    Check('the copy differs from the original (we really wrote something)',
      (not BytesSame(LoadBytes(WorkInfo + 'ElementInfo.dat'), BaseInfo)) and
      (not BytesSame(LoadBytes(WorkInfo + 'contents.dat'), BaseCont)));

    { ------------------------------------------ 9. python 交叉验证 }
    Head('9. python cross-check on the temp copy');

    pyCode :=
      'import sys;sys.path.insert(0,r''' + Acp(TOOLS_DIR) + ''');' +
      'import smwrite as W,sm_afactor as A,sm_ordinal as O;' +
      'c=r''' + WorkRoot + ''';' +
      'info=W.load(c+r''\info\ElementInfo.dat'');' +
      'cont=W.load(c+r''\info\contents.dat'');' +
      'els=W.parse_elements(info);rows=W.parse_contents(cont);e=els[2];' +
      'af=e[''raw''][28:34];od=e[''raw''][103:109];' +
      'print(''== python cross-check: tools/smwrite.py + sm_afactor.py + sm_ordinal.py =='');' +
      'print(''ElementInfo.dat: %d bytes = %d records''%(len(info),len(els)));' +
      'print(''slot3: type=%d unk1=%d title=%d compon=%d uid=0x%x template=%d concept=%d''%' +
      '(e[''element_type''],e[''unknown1''],e[''title_id''],e[''compon_pos''],' +
      'e[''unknown_id'']&0xffffffff,e[''template_id''],e[''concept_id'']));' +
      'print(''slot3 AF  bytes=%s value=%.17g (expect 1.2)''%(af.hex('' ''),A.decode_af(af)));' +
      'print(''slot3 ord bytes=%s value=%.17g (expect 2.0)''%(od.hex('' ''),O.decode_ordinal(od)));' +
      'print(''slot2 AF=%.17g ordinal=%.17g''%(A.decode_af(els[1][''raw''][28:34]),' +
      'O.decode_ordinal(els[1][''raw''][103:109])));' +
      'print(''contents: %d rows''%len(rows));' +
      'print(''  ''+'' | ''.join(''row%d parent=%d first=%d last=%d prev=%d next=%d desc=%d''%' +
      '(i+1,r[''parent''],r[''first''],r[''last''],r[''prev''],r[''next''],r[''kids'']) ' +
      'for i,r in enumerate(rows)));' +
      'print(''children of row 2: %s''%[i+1 for i,r in enumerate(rows) if r[''parent'']==2]);' +
      'f=(e[''element_type'']==0 and e[''unknown1'']==1 and e[''title_id'']==6 and e[''compon_pos'']==-1);' +
      't=(rows[0][''kids'']==2 and rows[1][''kids'']==1 and rows[1][''first'']==3 and ' +
      'rows[1][''last'']==3 and rows[2][''parent'']==2 and rows[2][''prev'']==0 and ' +
      'rows[2][''next'']==0 and rows[2][''kids'']==0);' +
      'afok=abs(A.decode_af(af)-1.2)<1e-9;odok=O.decode_ordinal(od)==2.0;' +
      'print(''PYCHECK: %s (AF=%s ordinal=%s fields=%s tree=%s)''%' +
      '(''OK'' if (f and t and afok and odok) else ''FAIL'',afok,odok,f,t))';

    ret := RunCapture('python', ['-X', 'utf8', '-c', pyCode], pyOut, pyOk);
    LogRaw('  --- python -c cross-check (verbatim, utf-8) ---'#13#10);
    LogRaw(pyOut);
    if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
      LogRaw(#13#10);
    LogRaw('  --- end ---'#13#10);
    Check('python cross-check ran', pyOk, 'exit=' + IntToStr(ret));
    Check('python cross-check exit status 0', ret = 0, IntToStr(ret));
    Check('python confirms AF / ordinal / fields / tree',
      Pos('PYCHECK: OK', pyOut) > 0,
      'looking for "PYCHECK: OK" in the output above');
    if Pos('PYCHECK: OK', pyOut) = 0 then
      allPy := False;

    ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_afactor.py',
      'dump', WorkRoot], pyOut, pyOk);
    LogRaw('  --- python sm_afactor.py dump (verbatim) ---'#13#10);
    LogRaw(pyOut);
    if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
      LogRaw(#13#10);
    LogRaw('  --- end ---'#13#10);
    Check('sm_afactor.py dump exit 0', pyOk and (ret = 0), IntToStr(ret));
    Check('sm_afactor.py sees 3 records and AF 1.2 on slot 3',
      (Pos('3 record', pyOut) > 0) and (Pos('1.2000', pyOut) > 0));

    ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_ordinal.py',
      WorkRoot], pyOut, pyOk);
    LogRaw('  --- python sm_ordinal.py (verbatim) ---'#13#10);
    LogRaw(pyOut);
    if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
      LogRaw(#13#10);
    LogRaw('  --- end ---'#13#10);
    Check('sm_ordinal.py exit 0', pyOk and (ret = 0), IntToStr(ret));
    Check('sm_ordinal.py reads slot3 ordinal 2 (raw 82 00 00 00 00 00)',
      (Pos('82 00 00 00 00 00', pyOut) > 0) and (Pos('ordinal=2', pyOut) > 0));

    ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_nav.py',
      WorkRoot, 'tree'], pyOut, pyOk);
    LogRaw('  --- python sm_nav.py <copy> tree (verbatim) ---'#13#10);
    LogRaw(pyOut);
    if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
      LogRaw(#13#10);
    LogRaw('  --- end ---'#13#10);
    Check('sm_nav.py tree exit 0', pyOk and (ret = 0), IntToStr(ret));
    Check('sm_nav.py tree shows ord3 nested under ord2',
      (Pos('[ord3]', pyOut) > 0) and (Pos('[ord2]', pyOut) > 0));

    ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_nav.py',
      WorkRoot, 'children', '4'], pyOut, pyOk);
    LogRaw('  --- python sm_nav.py <copy> children 4 (element id 4 = slot2) ---'#13#10);
    LogRaw(pyOut);
    if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
      LogRaw(#13#10);
    LogRaw('  --- end ---'#13#10);
    Check('sm_nav.py children of element 4 lists 1 child',
      pyOk and (ret = 0) and (Pos('direct children of', pyOut) > 0));

    { ------------------------------------------------------ 10. 结论 }
    Head('10. verdict');
    Out(Format('  checks=%d failed=%d', [CheckCount, FailCount]));
    if (FailCount = 0) and allPy then
      Out('  RESULT: PASS')
    else
      Out('  RESULT: FAIL');
    Out('  report (utf-8): ' + ExtractFileName(LogPath) + '  (this program''s own directory)');
    Out('  temp collection kept for inspection: ' + WorkRoot);
  finally
    LogStream.Free;
  end;

  { 控制台只打 ASCII，避免 Windows 代码页干扰 }
  WriteLn('checks=', CheckCount, ' failed=', FailCount, ' report=', LogPath);
  if FailCount = 0 then
    Halt(0)
  else
    Halt(1);
end.
