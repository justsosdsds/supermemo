program testextract;
{ units\smextract.pas 的端到端回归测试。

  流程
    1. 纯函数：StripTags / VisibleLength / SliceChars / MarkSelection /
       TitleTextOf / BodyToElementHtml，含边界（区间在开头、结尾、跨行、含中文、
       含 HTML 标签、非法区间、自定义 class），并核对 BodyToElementHtml 的输出
       与 C:\supermemo\systems\EXTEST_base\elements\2.HTM 逐字节相同。
    2. 把 EXTEST_base 整棵复制到 %TEMP%\smextract_test_<时间戳>，只碰副本。
    3. 在副本上 ExtractElement(slot2, [21,41))，验证：
         子元素被创建、槽位/类型/标题/正文标记、父元素正文也被标记、
         contents 父子关系、旧正文记录未被摘链、AF/ordinal、组件组、
         elements\<slot>.HTM、VerifyContents / VerifyChains / VerifyTiling，
         以及原始集合一个字节都没变。
    4. 第二次 Extract（此时没有空槽，走"扩展元素表"分支）：
         slot4，contents 扩到 4 行，计数/兄弟链正确。
    5. 失败路径：非法区间 / 选中文本不匹配 → 返回 False，副本一个字节不变，
         且不留下 *.smextract.tmp / *.smextract.bak。
    6. python 交叉验证：python -X utf8 -c（关键事实）+ 完整交叉脚本
       （元素/contents/文本池/组件/reference 链）。
    7. 结论。

  输出
    同目录 tools\testextract_out.txt，UTF-8（首 3 字节 BOM）。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, process,
  smcollection, smnumcodec, smwrite, smtextreg, smcompon, smcomponwr, smextract;

const
  BASE_COLL = 'C:\supermemo\systems\EXTEST_base';
  TOOLS_DIR = 'F:\Projects\逆向\tools';

  BODY_SLOT2 = 'AAA first paragraph'#13#10'BBB second paragraph'#13#10'CCC third paragraph';
  SEL_BBB = 'BBB second paragraph';
  SEL_CCC = 'CCC third paragraph';
  SEL_BBB_START = 21;          { 'AAA first paragraph' 19 字符 + CRLF 2 字符 }
  SEL_BBB_END = 41;
  MARKED_SLOT2 = 'AAA first paragraph'#13#10 +
    '<SPAN class=extract>BBB second paragraph</SPAN>'#13#10'CCC third paragraph';
  HTM_SLOT2 = 'AAA first paragraph</P>'#13#10'<P>BBB second paragraph</P>'#13#10 +
    '<P>CCC third paragraph';

var
  LogStream: TFileStream;
  CheckCount, FailCount: Integer;
  LogPath: string;

{ ------------------------------------------------------------------ 输出 }

function Acp(const S: RawByteString): string;
var
  U: UnicodeString;
begin
  { 只给外部进程传非 ASCII 路径（F:\Projects\逆向\tools）时用：Windows 会按
    系统代码页把命令行参数转成 UTF-16，先 UTF8Decode 就不会出现乱码路径。 }
  U := UTF8Decode(S);
  Result := U;
end;

procedure LogRaw(const S: RawByteString);
begin
  if Length(S) = 0 then
    Exit;
  LogStream.WriteBuffer(S[1], Length(S));
end;

procedure LogLine(const S: RawByteString);
begin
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

function StrOfBytes(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function BytesOfStr(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

{ 日志用：把 CR/LF/TAB 换成可见写法，其余字节原样 }
function Vis(const S: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(S) do
    case S[i] of
      #13: Result := Result + '\r';
      #10: Result := Result + '\n';
      #9:  Result := Result + '\t';
      #0:  Result := Result + '\0';
    else
      Result := Result + S[i];
    end;
end;

function HexOf(const B: TBytes; MaxBytes: Integer = 32): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(B) do
  begin
    if (MaxBytes > 0) and (i >= MaxBytes) then
    begin
      Result := Result + ' ...';
      Break;
    end;
    if i > 0 then
      Result := Result + ' ';
    Result := Result + IntToHex(B[i], 2);
  end;
end;

{ 递归找某个后缀的文件（用于确认没有残留 tmp/bak） }
function FindFilesWithSuffix(const Dir, Suffix: string; List: TStringList): Integer;
var
  sr: TSearchRec;
  r: Integer;
  p: string;
begin
  Result := 0;
  if List = nil then
    Exit;
  r := FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr);
  if r <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      p := IncludeTrailingPathDelimiter(Dir) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        Inc(Result, FindFilesWithSuffix(p, Suffix, List))
      else if (Length(sr.Name) >= Length(Suffix)) and
              (Pos(Suffix, sr.Name) = Length(sr.Name) - Length(Suffix) + 1) and
              (Pos(Suffix, sr.Name) > 0) then
      begin
        List.Add(p);
        Inc(Result);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ ------------------------------------------------------------------ 外部 }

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

{ ------------------------------------------------------------------ 读数 }

function Rec6(const Rec: TBytes; Off: Integer): TBytes;
begin
  SetLength(Result, SM_NUM_SIZE);
  Move(Rec[Off], Result[0], SM_NUM_SIZE);
end;

function ReadU16(const D: TBytes; Off: Integer): Word;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function ReadI32(const D: TBytes; Off: Integer): LongInt;
begin
  Move(D[Off], Result, SizeOf(LongInt));
end;

function MemberTextOf(const Mem, Rtx: TBytes; Member: Integer): string;
begin
  Result := StrOfBytes(MemberTextById(Mem, Rtx, Member));
end;

type
  TPool = record
    Rtx, Mem, Lst, Ptr: TBytes;
  end;

procedure LoadPool(const Root: string; out Pool: TPool);
var
  b: string;
begin
  b := IncludeTrailingPathDelimiter(Root) + 'registry' + PathDelim;
  Pool.Rtx := LoadBytes(b + 'Text.rtx');
  Pool.Mem := LoadBytes(b + 'Text.mem');
  Pool.Lst := LoadBytes(b + 'Text.lst');
  Pool.Ptr := LoadBytes(b + 'Text.ptr');
end;

function ChainOf(const Pool: TPool; Member: Integer): TSMIntArray;
var
  recs: TSMTextMem;
begin
  SetLength(Result, 0);
  recs := ParseMem(Pool.Mem);
  if (Member >= 1) and (Member <= Length(recs)) then
    if recs[Member - 1].LstRelated <> 0 then
      Result := ChainSlots(Pool.Lst, recs[Member - 1].LstRelated);
end;

function UseCountOf(const Pool: TPool; Member: Integer): Integer;
var
  recs: TSMTextMem;
begin
  Result := -1;
  recs := ParseMem(Pool.Mem);
  if (Member >= 1) and (Member <= Length(recs)) then
    Result := recs[Member - 1].UseCount;
end;

{ 组件组里第一个组件的 registryId / 几何，做日志用（组为空时返回占位串） }
function CompRidOf(const g: TSMComponentGroup): Integer;
begin
  if Length(g.Components) = 0 then
    Result := -1
  else
    Result := g.Components[0].RegistryId;
end;

function CompGeoOf(const g: TSMComponentGroup): string;
begin
  if Length(g.Components) = 0 then
    Exit('(no component)');
  Result := Format('%d/%d/%d/%d displayAt=%d type=$%.4x fullHtml=%s',
    [g.Components[0].Left, g.Components[0].Top, g.Components[0].Width,
     g.Components[0].Height, g.Components[0].DisplayAt,
     g.Components[0].TypeHeader,
     BoolToStr(g.Components[0].IsFullHtml, 'yes', 'no')]);
end;

{ Text.ptr 是否整份按排序键有序（PtrInsertPosition 的判定标准） }
function PtrIsSorted(const Pool: TPool; out Where: Integer): Boolean;
var
  ids: TSMIntArray;
  i, cmp: Integer;
  prevKey, key: TBytes;
begin
  Result := True;
  Where := -1;
  ids := PtrIds(Pool.Ptr);
  prevKey := nil;
  for i := 0 to High(ids) do
  begin
    key := PtrSortKey(BytesOfStr(MemberTextOf(Pool.Mem, Pool.Rtx, ids[i])));
    if i > 0 then
    begin
      cmp := CompareBytes(prevKey, key);
      if cmp > 0 then
      begin
        Result := False;
        Where := i;
        Exit;
      end;
    end;
    prevKey := key;
  end;
end;

{ ------------------------------------------------------------------ 主体 }

var
  WorkRoot, WorkInfo, WorkReg, WorkEl: string;
  pyCode, pyOut, CrossPy: string;
  ret: Integer;
  pyOk, Ok, allPy: Boolean;
  coll: TSMCollection;
  sel: TSMSelection;
  res: TSMExtractResult;
  Opts: TSMExtractOptions;
  TitleBefore: string;
  got: Boolean;

  BaseInfo, BaseCont, BaseComp, BaseRtx, BaseMem, BaseLst, BasePtr: TBytes;
  BaseHtm2: TBytes;
  Htm2Now: TBytes;

  Info, Conts, Compon: TBytes;
  Pool: TPool;
  Rec3, Rec2: TBytes;
  Body2, Body3, Plain: string;
  g: TSMComponentGroup;
  Detail: TStringList;
  i, pos1, selStart, selEnd: Integer;
  afVal, ordVal: Double;
  Detached: TStringList;

  function BodyOfSlot(Slot: Integer): string;
  begin
    Result := coll.ElementBodyBySlot(Slot);
  end;

  function TitleOfSlot(Slot: Integer): string;
  begin
    Result := coll.ElementText(coll.Elements[Slot - 1].TitleId);
  end;

begin
  LogPath := ExtractFilePath(ParamStr(0)) + 'testextract_out.txt';
  LogStream := TFileStream.Create(LogPath, fmCreate);
  CheckCount := 0;
  FailCount := 0;
  allPy := True;
  try
    LogRaw(#$EF#$BB#$BF);   { UTF-8 BOM }
    Out('==============================================================================');
    Out(' smextract.pas 端到端测试：Extract（选中段落 -> 子 Topic）');
    Out(' 样本集合：' + BASE_COLL);
    Out('==============================================================================');

    WorkRoot := IncludeTrailingPathDelimiter(GetEnvironmentVariable('TEMP')) +
      'smextract_test_' + FormatDateTime('yyyymmdd_hhnnss', Now);
    WorkInfo := IncludeTrailingPathDelimiter(WorkRoot) + 'info' + PathDelim;
    WorkReg := IncludeTrailingPathDelimiter(WorkRoot) + 'registry' + PathDelim;
    WorkEl := IncludeTrailingPathDelimiter(WorkRoot) + 'elements' + PathDelim;

    { ================================================== 1. 纯函数 }
    Head('1. 纯函数 StripTags / VisibleLength / SliceChars');
    Check('StripTags('''') = ''''', StripTags('') = '');
    Check('StripTags(''abc'') = ''abc''', StripTags('abc') = 'abc');
    Check('StripTags(''<P>abc</P>'') = ''abc''', StripTags('<P>abc</P>') = 'abc');
    Check('StripTags 跨行去标签',
      StripTags('AAA</P>'#13#10'<P>BBB') = 'AAA'#13#10'BBB',
      Vis(StripTags('AAA</P>'#13#10'<P>BBB')));
    Check('StripTags 去掉 extract 标记',
      StripTags('<SPAN class=extract>BBB second paragraph</SPAN>') = 'BBB second paragraph');
    Check('StripTags 保留没有配对的 ''<''', StripTags('a < b') = 'a < b',
      Vis(StripTags('a < b')));
    Check('StripTags(''<P></P>'') = ''''', StripTags('<P></P>') = '');
    Check('StripTags 中文不动',
      StripTags('<P>第一段</P><P>第二段</P>') = '第一段第二段',
      StripTags('<P>第一段</P><P>第二段</P>'));

    Check('VisibleLength: ASCII 62 字符', VisibleLength(BODY_SLOT2) = 62,
      IntToStr(VisibleLength(BODY_SLOT2)));
    Check('VisibleLength: 中文按码点算（8）', VisibleLength('第一段'#13#10'第二段') = 8,
      IntToStr(VisibleLength('第一段'#13#10'第二段')));
    Check('VisibleLength: 带标签时只看纯文本',
      VisibleLength('AAA</P>'#13#10'<P>BBB</P>') = 8,
      IntToStr(VisibleLength('AAA</P>'#13#10'<P>BBB</P>')));
    Check('VisibleLength(''<P></P>'') = 0', VisibleLength('<P></P>') = 0);

    Check('SliceChars(BODY_SLOT2, 21, 41) = ''BBB second paragraph''',
      SliceChars(BODY_SLOT2, SEL_BBB_START, SEL_BBB_END) = SEL_BBB,
      SliceChars(BODY_SLOT2, SEL_BBB_START, SEL_BBB_END));
    Check('SliceChars 中文边界 [3,6) = 第二段',
      SliceChars('第一段第二段', 3, 6) = '第二段', SliceChars('第一段第二段', 3, 6));
    Check('SliceChars 越界截断 [3,99) = 第二段',
      SliceChars('第一段第二段', 3, 99) = '第二段', SliceChars('第一段第二段', 3, 99));
    Check('SliceChars 空区间返回空串', SliceChars('abc', 2, 2) = '');
    Check('CharToByteOffset/ByteToCharOffset 中文往返',
      (CharToByteOffset('第一段第二段', 3) = 9) and
      (ByteToCharOffset('第一段第二段', 9) = 3),
      'char3->byte' + IntToStr(CharToByteOffset('第一段第二段', 3)) +
      ' byte9->char' + IntToStr(ByteToCharOffset('第一段第二段', 9)));

    Head('2. 纯函数 MarkSelection（开头 / 中间 / 结尾 / 跨行 / 中文 / 带标签 / 非法）');
    Check('区间在开头 [0,3)',
      MarkSelection('abcdef', 0, 3, 'extract') =
        '<SPAN class=extract>abc</SPAN>def',
      MarkSelection('abcdef', 0, 3, 'extract'));
    Check('区间在中间 [2,4)',
      MarkSelection('abcdef', 2, 4, 'extract') =
        'ab<SPAN class=extract>cd</SPAN>ef',
      MarkSelection('abcdef', 2, 4, 'extract'));
    Check('区间在结尾 [3,6)',
      MarkSelection('abcdef', 3, 6, 'extract') =
        'abc<SPAN class=extract>def</SPAN>',
      MarkSelection('abcdef', 3, 6, 'extract'));
    Check('跨行 [21,41) 覆盖 BBB second paragraph',
      MarkSelection(BODY_SLOT2, SEL_BBB_START, SEL_BBB_END, 'extract') = MARKED_SLOT2,
      Vis(MarkSelection(BODY_SLOT2, SEL_BBB_START, SEL_BBB_END, 'extract')));
    Check('含中文 [5,8) = 第二段',
      MarkSelection('第一段'#13#10'第二段'#13#10'第三段', 5, 8, 'extract') =
        '第一段'#13#10'<SPAN class=extract>第二段</SPAN>'#13#10'第三段',
      Vis(MarkSelection('第一段'#13#10'第二段'#13#10'第三段', 5, 8, 'extract')));
    Check('带 HTML 标签时不把标记插进标签里',
      MarkSelection('AAA</P>'#13#10'<P>BBB</P>'#13#10'<P>CCC', 5, 8, 'extract') =
        'AAA</P>'#13#10'<P><SPAN class=extract>BBB</SPAN></P>'#13#10'<P>CCC',
      MarkSelection('AAA</P>'#13#10'<P>BBB</P>'#13#10'<P>CCC', 5, 8, 'extract'));
    Check('已有标签不被拆开（嵌套 cloze）',
      MarkSelection('<SPAN class=clozed>second</SPAN>', 0, 6, 'extract') =
        '<SPAN class=clozed><SPAN class=extract>second</SPAN></SPAN>',
      MarkSelection('<SPAN class=clozed>second</SPAN>', 0, 6, 'extract'));
    Check('空 class 默认 extract',
      MarkSelection('abc', 0, 1, '') = '<SPAN class=extract>a</SPAN>bc');
    Check('自定义 class = cloze',
      MarkSelection('abc', 1, 2, 'cloze') = 'a<SPAN class=cloze>b</SPAN>c',
      MarkSelection('abc', 1, 2, 'cloze'));
    Check('EndOffset <= StartOffset 原样返回',
      MarkSelection('abcdef', 4, 4, 'extract') = 'abcdef');
    Check('区间越界自动 clamp 到文本末尾',
      MarkSelection('abc', 0, 99, 'extract') = '<SPAN class=extract>abc</SPAN>',
      MarkSelection('abc', 0, 99, 'extract'));
    Check('负起点 clamp 到 0',
      MarkSelection('abc', -5, 1, 'extract') = '<SPAN class=extract>a</SPAN>bc',
      MarkSelection('abc', -5, 1, 'extract'));
    Check('标记不改变纯文本（StripTags 不变式，全部用例）',
      (StripTags(MarkSelection('abcdef', 0, 3, 'extract')) = 'abcdef') and
      (StripTags(MarkSelection(BODY_SLOT2, 21, 41, 'extract')) = BODY_SLOT2) and
      (StripTags(MarkSelection('AAA</P>'#13#10'<P>BBB</P>', 2, 7, 'extract')) =
        'AAA'#13#10'BBB') and
      (StripTags(MarkSelection('第一段'#13#10'第二段', 5, 8, 'extract')) =
        '第一段'#13#10'第二段'));
    Check('MarkSelectionByteOffsets([27,47) 字节) 与码点版一致',
      MarkSelectionByteOffsets(BODY_SLOT2, 21, 41, 'extract') = MARKED_SLOT2);

    Head('3. 纯函数 TitleTextOf / BodyToElementHtml');
    Check('TitleTextOf CRLF -> 单个空格',
      TitleTextOf('aaa'#13#10'bbb') = 'aaa bbb', TitleTextOf('aaa'#13#10'bbb'));
    Check('TitleTextOf 单个 CR / LF 也各换一个空格',
      (TitleTextOf('a'#13'b') = 'a b') and (TitleTextOf('a'#10'b') = 'a b'));
    Check('TitleTextOf 两连换行 -> 两个空格',
      TitleTextOf('a'#13#10#13#10'b') = 'a  b', '[' + TitleTextOf('a'#13#10#13#10'b') + ']');
    Check('TitleTextOf 单段不变', TitleTextOf(SEL_BBB) = SEL_BBB);
    Check('BodyToElementHtml = EXTEST_base\elements\2.HTM 的内容',
      BodyToElementHtml(BODY_SLOT2) = HTM_SLOT2, Vis(BodyToElementHtml(BODY_SLOT2)));
    Check('BodyToElementHtml('''') = ''''', BodyToElementHtml('') = '');
    Check('BodyToElementHtml 无换行时不变',
      BodyToElementHtml('abc') = 'abc');
    Check('BodyToElementHtml 与真实 2.HTM 文件逐字节相同',
      BytesSame(BytesOfStr(BodyToElementHtml(BODY_SLOT2)),
        LoadBytes(BASE_COLL + '\elements\2.HTM')),
      'file=' + Vis(StrOfBytes(LoadBytes(BASE_COLL + '\elements\2.HTM'))));

    { ================================================== 4. 副本 }
    Head('4. 复制 EXTEST_base 到临时目录（原始集合只读）');
    CopyTree(BASE_COLL, WorkRoot);
    Out('  副本：' + WorkRoot);
    BaseInfo := LoadBytes(BASE_COLL + '\info\ElementInfo.dat');
    BaseCont := LoadBytes(BASE_COLL + '\info\contents.dat');
    BaseComp := LoadBytes(BASE_COLL + '\info\compon.dat');
    BaseRtx := LoadBytes(BASE_COLL + '\registry\Text.rtx');
    BaseMem := LoadBytes(BASE_COLL + '\registry\Text.mem');
    BaseLst := LoadBytes(BASE_COLL + '\registry\Text.lst');
    BasePtr := LoadBytes(BASE_COLL + '\registry\Text.ptr');
    BaseHtm2 := LoadBytes(BASE_COLL + '\elements\2.HTM');
    Check('副本 ElementInfo.dat = 354 字节 / 3 条记录',
      Length(LoadBytes(WorkInfo + 'ElementInfo.dat')) = 3 * SM_ELEMENT_SIZE);
    Check('副本 contents.dat = 111 字节 / 3 行',
      Length(LoadBytes(WorkInfo + 'contents.dat')) = 3 * SM_CONTENT_SIZE);

    coll := TSMCollection.Create(WorkRoot);
    try
      Body2 := BodyOfSlot(2);
      Check('slot2 正文 = 三段纯文本（带 CRLF）', Body2 = BODY_SLOT2, Vis(Body2));
      Plain := StripTags(Body2);
      pos1 := Pos(SEL_BBB, Plain);
      Check('纯文本里 ''BBB second paragraph'' 的 0-based 偏移 = 21',
        pos1 - 1 = SEL_BBB_START, 'found at ' + IntToStr(pos1 - 1));
      Check('条选中区间之外还能找到 ''CCC third paragraph'' 的偏移',
        Pos(SEL_CCC, Plain) - 1 = 43, IntToStr(Pos(SEL_CCC, Plain) - 1));

      { ---------------------------------------------- 5. 第一次 Extract }
      Head('5. ExtractElement(slot2, [21,41)) —— 复用空槽 slot3');
      sel.StartOffset := SEL_BBB_START;
      sel.EndOffset := SEL_BBB_END;
      sel.Text := SEL_BBB;
      got := ExtractElement(coll, 2, sel, res);
      Check('ExtractElement 返回 True', got, res.Message);
      Check('result.Ok', res.Ok, res.Message);
      Check('新元素槽位 = 3（复制来的空槽被复用）', res.NewSlot = 3,
        IntToStr(res.NewSlot));
      Check('新标题记录号 > 0', res.NewTitleId > 0, IntToStr(res.NewTitleId));
      Check('父元素新标题记录号 > 0', res.ParentTitleId > 0,
        IntToStr(res.ParentTitleId));
      Check('旧父正文记录号 = 2（EXTEST_base 的成员 2）',
        res.OldParentBodyId = 2, IntToStr(res.OldParentBodyId));
      Check('子标题文本 = ''BBB second paragraph''', res.TitleText = SEL_BBB,
        res.TitleText);
      Check('带标记的正文 = 期望字符串', res.MarkedBody = MARKED_SLOT2,
        Vis(res.MarkedBody));

      { ---------------------------------------------- 6. 磁盘结果 }
      Head('6. 重新从磁盘读回（smcollection 读侧 + smtextreg 直读）');
      coll.Free;
      coll := TSMCollection.Create(WorkRoot);

      Info := LoadBytes(WorkInfo + 'ElementInfo.dat');
      Conts := LoadBytes(WorkInfo + 'contents.dat');
      Compon := LoadBytes(WorkInfo + 'compon.dat');
      LoadPool(WorkRoot, Pool);

      Check('ElementInfo.dat 仍是 3 条记录（复用空槽，没有长大）',
        Length(Info) = 3 * SM_ELEMENT_SIZE,
        IntToStr(Length(Info) div SM_ELEMENT_SIZE));
      Check('contents.dat 仍是 3 行', Length(Conts) = 3 * SM_CONTENT_SIZE,
        IntToStr(Length(Conts) div SM_CONTENT_SIZE));

      Rec3 := Copy(Info, 2 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Rec2 := Copy(Info, 1 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Check('slot3 elementType = 0 (Topic)', Rec3[EI_TYPE] = SM_TYPE_TOPIC,
        IntToStr(Rec3[EI_TYPE]));
      Check('slot3 unknown1 = 1', Rec3[EI_UNKNOWN1] = 1, IntToStr(Rec3[EI_UNKNOWN1]));
      Check('slot3 titleTextId = 新标题记录',
        ReadI32(Rec3, EI_TITLE_ID) = res.NewTitleId,
        IntToStr(ReadI32(Rec3, EI_TITLE_ID)));
      Check('slot3 componPos = 新组件组偏移',
        ReadI32(Rec3, EI_COMPON_POS) = res.ComponPos,
        IntToStr(ReadI32(Rec3, EI_COMPON_POS)));
      afVal := DecodeAF(Rec6(Rec3, EI_AF));
      ordVal := DecodeOrdinal(Rec6(Rec3, EI_ORDINAL));
      Check('slot3 AF = 1.2（Topic 默认）', Abs(afVal - 1.2) < 1e-9,
        Format('%.10g', [afVal]));
      Check('slot3 ordinal = 2.0（MaxOrdinal 1.0 + 1）', Abs(ordVal - 2.0) < 1e-12,
        Format('%.10g', [ordVal]));
      Check('slot3 AF 字节 = 81 9A 99 99 99 19（与官方默认值一致）',
        HexOf(Rec6(Rec3, EI_AF)) = '81 9A 99 99 99 19',
        HexOf(Rec6(Rec3, EI_AF)));
      Check('slot3 ordinal 字节 = 82 00 00 00 00 00',
        HexOf(Rec6(Rec3, EI_ORDINAL)) = '82 00 00 00 00 00',
        HexOf(Rec6(Rec3, EI_ORDINAL)));
      Check('slot3 的未解字段照抄父元素（+10 unknownId）',
        ReadI32(Rec3, EI_UNKNOWN_ID) = ReadI32(Rec2, EI_UNKNOWN_ID),
        Format('slot2=0x%.8x slot3=0x%.8x',
          [LongWord(ReadI32(Rec2, EI_UNKNOWN_ID)), LongWord(ReadI32(Rec3, EI_UNKNOWN_ID))]));
      Check('slot2 titleTextId 保持 4（默认不动元素身份）',
        ReadI32(Rec2, EI_TITLE_ID) = 4,
        IntToStr(ReadI32(Rec2, EI_TITLE_ID)) +
        '（=4 表示元素 id 不变；任务书步骤 8 的写法要用 UpdateParentTitleId=True）');
      Check('slot2 正文靠组件 registryId 指向新记录（而不是改 +2）',
        ReadI32(Rec2, EI_TITLE_ID) <> res.ParentTitleId,
        'ParentTitleId=' + IntToStr(res.ParentTitleId));
      Check('slot2 elementType 仍是 0、componPos 未变',
        (Rec2[EI_TYPE] = SM_TYPE_TOPIC) and
        (ReadI32(Rec2, EI_COMPON_POS) = 2493),
        IntToStr(ReadI32(Rec2, EI_COMPON_POS)));

      Check('文本池成员数 = 5 + 3 = 8',
        Length(Pool.Mem) div SM_TEXT_MEMREC = 8,
        IntToStr(Length(Pool.Mem) div SM_TEXT_MEMREC));
      Check('子元素标题记录内容 = ''BBB second paragraph''',
        MemberTextOf(Pool.Mem, Pool.Rtx, res.NewTitleId) = SEL_BBB,
        MemberTextOf(Pool.Mem, Pool.Rtx, res.NewTitleId));
      Check('新正文记录内容 = 带 extract 标记的那段',
        MemberTextOf(Pool.Mem, Pool.Rtx, res.ParentTitleId) = MARKED_SLOT2,
        Vis(MemberTextOf(Pool.Mem, Pool.Rtx, res.ParentTitleId)));
      Check('子正文记录与父新正文记录内容相同（同一文本两条记录）',
        MemberTextOf(Pool.Mem, Pool.Rtx, res.ChildBodyId) =
        MemberTextOf(Pool.Mem, Pool.Rtx, res.ParentTitleId));
      Check('三条新记录的 useCount 都是 1',
        (UseCountOf(Pool, res.NewTitleId) = 1) and
        (UseCountOf(Pool, res.ParentTitleId) = 1) and
        (UseCountOf(Pool, res.ChildBodyId) = 1),
        Format('title=%d parent=%d child=%d',
          [UseCountOf(Pool, res.NewTitleId), UseCountOf(Pool, res.ParentTitleId),
           UseCountOf(Pool, res.ChildBodyId)]));
      Check('引用链：标题->[新槽位]，父正文->[父槽位]，子正文->[新槽位]',
        (ChainToString(ChainOf(Pool, res.NewTitleId)) = '[3]') and
        (ChainToString(ChainOf(Pool, res.ParentTitleId)) = '[2]') and
        (ChainToString(ChainOf(Pool, res.ChildBodyId)) = '[3]'),
        Format('title=%s parent=%s child=%s',
          [ChainToString(ChainOf(Pool, res.NewTitleId)),
           ChainToString(ChainOf(Pool, res.ParentTitleId)),
           ChainToString(ChainOf(Pool, res.ChildBodyId))]));
      Check('旧父正文记录（成员 2）内容与 useCount 没被动过',
        (MemberTextOf(Pool.Mem, Pool.Rtx, 2) = BODY_SLOT2) and
        (UseCountOf(Pool, 2) = 1),
        MemberTextOf(Pool.Mem, Pool.Rtx, 2));
      Detached := VerifyChains(Pool.Mem, Pool.Lst);
      try
        Check('smtextreg.VerifyChains 通过（useCount == 链长）',
          Detached.Count = 0, Detached.Text);
      finally
        Detached.Free;
      end;
      Check('Text.ptr 仍是按排序键升序（PtrInsertPosition 的判定标准）',
        PtrIsSorted(Pool, i), '第一个乱序位置 ' + IntToStr(i));
      Check('Text.ptr 成员数 = 4 + 3 = 7',
        Length(Pool.Ptr) div SM_TEXT_PTRREC = 7,
        IntToStr(Length(Pool.Ptr) div SM_TEXT_PTRREC));

      { --- 正文：父元素与子元素都带标记 --- }
      Body2 := BodyOfSlot(2);
      Body3 := BodyOfSlot(3);
      Check('父元素正文（组件路径）带 extract 标记', Body2 = MARKED_SLOT2, Vis(Body2));
      Check('父元素正文包含 <SPAN class=extract>BBB second paragraph</SPAN>',
        Pos('<SPAN class=extract>BBB second paragraph</SPAN>', Body2) > 0);
      Check('子元素正文 = 父元素的完整正文（保留上下文）', Body3 = MARKED_SLOT2,
        Vis(Body3));
      Check('子元素标题（smcollection.ElementText）= ''BBB second paragraph''',
        TitleOfSlot(3) = SEL_BBB, TitleOfSlot(3));

      { --- 组件组 --- }
      g.Span := 0;
      Check('新组件组能被 smcompon.ParseGroup 解析',
        ParseGroup(Compon, res.ComponPos, g));
      Check('新组件组：1 个组件', g.Count = 1, IntToStr(g.Count));
      Check('新组件组 dummy 低字节 = 槽位号 3', g.Slot = 3, IntToStr(g.Slot));
      Check('新组件组 skip = 43（StandardReserved）', g.Skip = 43, IntToStr(g.Skip));
      Check('组件类型 = HTML ($1C0D)',
        (Length(g.Components) = 1) and (g.Components[0].TypeHeader = SM_HTML_HEADER));
      Check('组件 registryId = 子正文记录',
        (Length(g.Components) = 1) and
        (g.Components[0].RegistryId = res.ChildBodyId),
        IntToStr(CompRidOf(g)));
      Check('几何 = GEO_SINGLE 100/200/9700/9300，displayAt=255，isFullHtml',
        (Length(g.Components) = 1) and
        (g.Components[0].Left = 100) and (g.Components[0].Top = 200) and
        (g.Components[0].Width = 9700) and (g.Components[0].Height = 9300) and
        (g.Components[0].DisplayAt = 255) and g.Components[0].IsFullHtml,
        CompGeoOf(g));
      Detail := TStringList.Create;
      try
        Check('compon.dat 仍然完整铺满（VerifyTiling）',
          VerifyTiling(Compon, Detail), Detail.Text);
      finally
        Detail.Free;
      end;

      { --- contents --- }
      Detail := TStringList.Create;
      try
        Ok := VerifyContents(Conts, Detail);
        for i := 0 to Detail.Count - 1 do
          Out('  | ' + Detail[i]);
        Check('smwrite.VerifyContents 通过（父子/兄弟/DescendantCount）', Ok);
      finally
        Detail.Free;
      end;
      Check('row2.firstChild = lastChild = 3',
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_FIRST) = 3) and
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_LAST) = 3));
      Check('row3.parent = 2，prev = next = 0，DescendantCount = 0',
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_PARENT) = 2) and
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_PREV) = 0) and
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_NEXT) = 0) and
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_DESC) = 0));
      Check('复用空槽后 row3.flags 被清成 0（原值是 1 = 删除标记）',
        Conts[2 * SM_CONTENT_SIZE + CT_FLAGS] = 0,
        IntToStr(Conts[2 * SM_CONTENT_SIZE + CT_FLAGS]));
      Check('row2.DescendantCount = 1，row1 = 2',
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC) = 1) and
        (ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_DESC) = 2));
      Check('smcollection.ChildrenOf(2) = [3]',
        (Length(coll.ChildrenOf(2)) = 1) and (coll.ChildrenOf(2)[0] = 3),
        IntToStr(Length(coll.ChildrenOf(2))));

      { --- elements\<slot>.HTM --- }
      Check('elements\3.HTM 已写出，内容 = 带标记正文的 HTML 形态',
        FileExists(WorkEl + '3.HTM') and
        (StrOfBytes(LoadBytes(WorkEl + '3.HTM')) =
          BodyToElementHtml(MARKED_SLOT2)),
        Vis(StrOfBytes(LoadBytes(WorkEl + '3.HTM'))));
      Htm2Now := LoadBytes(WorkEl + '2.HTM');
      Check('elements\2.HTM 也被改写成同样的标记',
        StrOfBytes(Htm2Now) = BodyToElementHtml(MARKED_SLOT2),
        Vis(StrOfBytes(Htm2Now)));

      { --- 原始集合一个字节都没动 --- }
      Check('原始 ElementInfo.dat 未变',
        BytesSame(LoadBytes(BASE_COLL + '\info\ElementInfo.dat'), BaseInfo));
      Check('原始 contents.dat 未变',
        BytesSame(LoadBytes(BASE_COLL + '\info\contents.dat'), BaseCont));
      Check('原始 compon.dat 未变',
        BytesSame(LoadBytes(BASE_COLL + '\info\compon.dat'), BaseComp));
      Check('原始 Text.rtx / .mem / .lst / .ptr 未变',
        BytesSame(LoadBytes(BASE_COLL + '\registry\Text.rtx'), BaseRtx) and
        BytesSame(LoadBytes(BASE_COLL + '\registry\Text.mem'), BaseMem) and
        BytesSame(LoadBytes(BASE_COLL + '\registry\Text.lst'), BaseLst) and
        BytesSame(LoadBytes(BASE_COLL + '\registry\Text.ptr'), BasePtr));
      Check('原始 elements\2.HTM 未变',
        BytesSame(LoadBytes(BASE_COLL + '\elements\2.HTM'), BaseHtm2));

      Detached := TStringList.Create;
      try
        i := FindFilesWithSuffix(WorkRoot, '.smextract.tmp', Detached);
        i := i + FindFilesWithSuffix(WorkRoot, '.smextract.bak', Detached);
        Check('落盘后没有残留 .smextract.tmp / .smextract.bak', i = 0,
          'found=' + IntToStr(i) + ' ' + Detached.Text);
      finally
        Detached.Free;
      end;

      { ---------------------------------------------- 7. 第二次 Extract }
      Head('7. 第二次 Extract(slot2, ''CCC third paragraph'') —— 没有空槽，扩展元素表');
      Plain := StripTags(BodyOfSlot(2));
      selStart := Pos(SEL_CCC, Plain) - 1;
      selEnd := selStart + Length(SEL_CCC);
      Check('第二次选中区间 = 43..62', (selStart = 43) and (selEnd = 62),
        Format('%d..%d', [selStart, selEnd]));
      sel.StartOffset := selStart;
      sel.EndOffset := selEnd;
      sel.Text := SEL_CCC;
      got := ExtractElement(coll, 2, sel, res);
      Check('第二次 ExtractElement 返回 True', got, res.Message);
      Check('新元素槽位 = 4（没有空槽，追加一行）', res.NewSlot = 4,
        IntToStr(res.NewSlot));

      coll.Free;
      coll := TSMCollection.Create(WorkRoot);
      Info := LoadBytes(WorkInfo + 'ElementInfo.dat');
      Conts := LoadBytes(WorkInfo + 'contents.dat');
      Compon := LoadBytes(WorkInfo + 'compon.dat');
      LoadPool(WorkRoot, Pool);
      Check('ElementInfo.dat 扩到 4 条记录',
        Length(Info) = 4 * SM_ELEMENT_SIZE,
        IntToStr(Length(Info) div SM_ELEMENT_SIZE));
      Check('contents.dat 扩到 4 行', Length(Conts) = 4 * SM_CONTENT_SIZE,
        IntToStr(Length(Conts) div SM_CONTENT_SIZE));
      Rec3 := Copy(Info, 3 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Check('slot4 是 Topic，标题 = ''CCC third paragraph''',
        (Rec3[EI_TYPE] = SM_TYPE_TOPIC) and
        (MemberTextOf(Pool.Mem, Pool.Rtx, ReadI32(Rec3, EI_TITLE_ID)) = SEL_CCC),
        MemberTextOf(Pool.Mem, Pool.Rtx, ReadI32(Rec3, EI_TITLE_ID)));
      Check('slot4 ordinal = 3.0',
        Abs(DecodeOrdinal(Rec6(Rec3, EI_ORDINAL)) - 3.0) < 1e-12,
        Format('%.10g', [DecodeOrdinal(Rec6(Rec3, EI_ORDINAL))]));
      Check('row2.DescendantCount = 2，row1 = 3',
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC) = 2) and
        (ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_DESC) = 3),
        Format('row2=%d row1=%d',
          [ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC),
           ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_DESC)]));
      Check('row3.nextSibling = 4，row4.prevSibling = 3',
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_NEXT) = 4) and
        (ReadU16(Conts, 3 * SM_CONTENT_SIZE + CT_PREV) = 3));
      Check('row4.flags = 0，parent = 2',
        (Conts[3 * SM_CONTENT_SIZE + CT_FLAGS] = 0) and
        (ReadU16(Conts, 3 * SM_CONTENT_SIZE + CT_PARENT) = 2));
      Detail := TStringList.Create;
      try
        Ok := VerifyContents(Conts, Detail);
        Check('两次 Extract 后 VerifyContents 仍通过', Ok, Detail.Text);
      finally
        Detail.Free;
      end;
      Detached := VerifyChains(Pool.Mem, Pool.Lst);
      try
        Check('两次 Extract 后 VerifyChains 仍通过', Detached.Count = 0,
          Detached.Text);
      finally
        Detached.Free;
      end;
      Body2 := BodyOfSlot(2);
      Check('父元素正文里现在有两处 extract 标记',
        (Pos('<SPAN class=extract>BBB second paragraph</SPAN>', Body2) > 0) and
        (Pos('<SPAN class=extract>CCC third paragraph</SPAN>', Body2) > 0),
        Vis(Body2));
      Check('子元素 4 的正文 = 父元素正文（第二处标记）',
        BodyOfSlot(4) = Body2, Vis(BodyOfSlot(4)));

      { ---------------------------------------------- 8. 失败路径 }
      Head('8. 失败路径：应该返回 False 且一个字节都不写');

      { 先把「所有改动文件」的当前内容存下来，四类非法调用之后必须逐字节相同 }
      BaseInfo := LoadBytes(WorkInfo + 'ElementInfo.dat');
      BaseCont := LoadBytes(WorkInfo + 'contents.dat');
      BaseComp := LoadBytes(WorkInfo + 'compon.dat');
      BaseRtx := LoadBytes(WorkReg + 'Text.rtx');
      BaseMem := LoadBytes(WorkReg + 'Text.mem');
      BaseLst := LoadBytes(WorkReg + 'Text.lst');
      BasePtr := LoadBytes(WorkReg + 'Text.ptr');
      BaseHtm2 := LoadBytes(WorkEl + '2.HTM');

      sel.StartOffset := 0;
      sel.EndOffset := 9999;
      sel.Text := '';
      got := ExtractElement(coll, 2, sel, res);
      Check('区间超出正文长度 -> False', (not got) and (not res.Ok), res.Message);
      Check('  错误信息说明了长度', Pos('past the end', res.Message) > 0,
        res.Message);

      sel.StartOffset := 0;
      sel.EndOffset := 10;
      sel.Text := 'XYZ not in the body';
      got := ExtractElement(coll, 2, sel, res);
      Check('选中文本与正文不符 -> False', (not got), res.Message);
      Check('  错误信息说明了不匹配', Pos('does not match', res.Message) > 0,
        res.Message);

      sel.StartOffset := 5;
      sel.EndOffset := 5;
      sel.Text := '';
      got := ExtractElement(coll, 2, sel, res);
      Check('EndOffset <= StartOffset -> False', (not got), res.Message);

      sel.StartOffset := 1;
      sel.EndOffset := 5;
      sel.Text := '';
      got := ExtractElement(coll, 99, sel, res);
      Check('父槽位越界 -> False', (not got), res.Message);

      Check('四类非法调用之后 ElementInfo.dat 逐字节没变',
        BytesSame(LoadBytes(WorkInfo + 'ElementInfo.dat'), BaseInfo));
      Check('  contents.dat 逐字节没变',
        BytesSame(LoadBytes(WorkInfo + 'contents.dat'), BaseCont));
      Check('  compon.dat 逐字节没变',
        BytesSame(LoadBytes(WorkInfo + 'compon.dat'), BaseComp));
      Check('  Text.rtx / .mem / .lst / .ptr 逐字节没变',
        BytesSame(LoadBytes(WorkReg + 'Text.rtx'), BaseRtx) and
        BytesSame(LoadBytes(WorkReg + 'Text.mem'), BaseMem) and
        BytesSame(LoadBytes(WorkReg + 'Text.lst'), BaseLst) and
        BytesSame(LoadBytes(WorkReg + 'Text.ptr'), BasePtr));
      Check('  elements\2.HTM 逐字节没变',
        BytesSame(LoadBytes(WorkEl + '2.HTM'), BaseHtm2));
      Detached := TStringList.Create;
      try
        i := FindFilesWithSuffix(WorkRoot, '.smextract.tmp', Detached);
        i := i + FindFilesWithSuffix(WorkRoot, '.smextract.bak', Detached);
        Check('失败调用后没有残留 *.smextract.tmp / *.smextract.bak', i = 0,
          'found=' + IntToStr(i) + ' ' + Detached.Text);
      finally
        Detached.Free;
      end;

      { ---------------------------------------------- 9. python 交叉验证 }
      Head('9. python 交叉验证（tools\smwrite.py / sm_textreg.py / sm_component.py）');

      { 先落一份完整交叉脚本，再跑；输出原样转发 }
      CrossPy := WorkRoot + PathDelim + 'crosscheck.py';
      SaveBytes(CrossPy, BytesOfStr(
        'import sys'#10 +
        'sys.path.insert(0, r''' + TOOLS_DIR + ''')'#10 +
        'import smwrite as W, sm_textreg as T'#10 +
        'c = r''' + WorkRoot + ''''#10 +
        'P = W.paths(c)'#10 +
        'els = W.parse_elements(W.load(P[''info'']))'#10 +
        'rows = W.parse_contents(W.load(P[''cont'']))'#10 +
        'rtx = W.load(P[''rtx'']); mem = W.load(P[''mem''])'#10 +
        'lst = W.load(P[''lst'']); ptr = W.load(P[''ptr'']); comp = W.load(P[''comp''])'#10 +
        'groups = {g[''pos'']: g for g in W.component_blocks(comp)}'#10 +
        'def body(slot):'#10 +
        '    e = els[slot - 1]'#10 +
        '    g = groups[e[''compon_pos'']]'#10 +
        '    rid = [x[''registry_id''] for x in g[''components''] if x[''type_header''] == 0x1C0D][0]'#10 +
        '    return T.member_text(mem, rtx, rid)'#10 +
        'def title(slot):'#10 +
        '    return T.member_text(mem, rtx, els[slot - 1][''title_id''])'#10 +
        'print(''== python 看到的副本 =='')'#10 +
        'print(''elements: %d 条'' % len(els))'#10 +
        'for e in els:'#10 +
        '    print(''  slot %d type=%d unk1=%d title=%d compon=%d'' %'#10 +
        '          (e[''slot''], e[''element_type''], e[''unknown1''],'#10 +
        '           e[''title_id''], e[''compon_pos'']))'#10 +
        'print(''contents: %d 行'' % len(rows))'#10 +
        'for i, r in enumerate(rows):'#10 +
        '    print(''  row%d parent=%d first=%d last=%d prev=%d next=%d kids=%d'' %'#10 +
        '          (i + 1, r[''parent''], r[''first''], r[''last''], r[''prev''],'#10 +
        '           r[''next''], r[''kids'']))'#10 +
        'print(''text members: %d'' % len(T.parse_mem(mem)))'#10 +
        'for m in T.parse_mem(mem):'#10 +
        '    chain = T.chain_slots(lst, m[''lst_related'']) if m[''lst_related''] else []'#10 +
        '    print(''  #%d use=%d chain=%s text=%r'' %'#10 +
        '          (m[''member''], m[''use_count''], chain,'#10 +
        '           T.member_text(mem, rtx, m[''member''])[:96]))'#10 +
        'print(''verify(mem, lst) -> %s'' % (T.verify(mem, lst) or ''OK''))'#10 +
        'print(''slot2 body = %r'' % body(2))'#10 +
        'print(''slot3 body = %r'' % body(3))'#10 +
        'print(''slot3 title = %r'' % title(3))'#10 +
        'print(''slot4 body = %r'' % body(4))'#10 +
        'print(''slot4 title = %r'' % title(4))'#10 +
        'print(''element count = %d'' % len(els))'#10 +
        'ok3 = (b''<SPAN class=extract>BBB second paragraph</SPAN>'' in body(3)'#10 +
        '       and b''<SPAN class=extract>CCC'' not in body(3)'#10 +
        '       and title(3) == b''BBB second paragraph'''#10 +
        '       and els[2][''element_type''] == 0)'#10 +
        'ok4 = (b''<SPAN class=extract>CCC third paragraph</SPAN>'' in body(4)'#10 +
        '       and body(4) == body(2)'#10 +
        '       and title(4) == b''CCC third paragraph'')'#10 +
        'oktree = (rows[1][''first''] == 3 and rows[1][''last''] == 4'#10 +
        '          and rows[1][''kids''] == 2 and rows[0][''kids''] == 3'#10 +
        '          and rows[2][''next''] == 4 and rows[3][''prev''] == 3)'#10 +
        'okchains = not T.verify(mem, lst)'#10 +
        'print(''PYCHECK: %s (slot3=%s slot4=%s tree=%s chains=%s)'' %'#10 +
        '      (''OK'' if (ok3 and ok4 and oktree and okchains) else ''FAIL'','#10 +
        '       ok3, ok4, oktree, okchains))'#10));

      ret := RunCapture('python', ['-X', 'utf8', Acp(CrossPy)], pyOut, pyOk);
      LogRaw('  --- python crosscheck.py（原样，UTF-8） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('python crosscheck.py 退出码 0', pyOk and (ret = 0), IntToStr(ret));
      Check('python 确认元素/正文/标题/树/引用链', Pos('PYCHECK: OK', pyOut) > 0);
      if Pos('PYCHECK: OK', pyOut) = 0 then
        allPy := False;

      { 再来一条 python -c 一行的关键事实核对 }
      pyCode :=
        'import sys;sys.path.insert(0,r''' + Acp(TOOLS_DIR) + ''');' +
        'import smwrite as W,sm_textreg as T;' +
        'c=r''' + WorkRoot + ''';P=W.paths(c);' +
        'els=W.parse_elements(W.load(P[''info'']));' +
        'rows=W.parse_contents(W.load(P[''cont'']));' +
        'rtx=W.load(P[''rtx'']);mem=W.load(P[''mem'']);' +
        'lst=W.load(P[''lst'']);' +
        'comp=W.load(P[''comp'']);' +
        'gp={g[''pos'']:g for g in W.component_blocks(comp)};' +
        'rid=lambda s:[x[''registry_id''] for x in gp[els[s-1][''compon_pos'']][''components''] ' +
        'if x[''type_header'']==0x1C0D][0];' +
        'body=lambda s:T.member_text(mem,rtx,rid(s));' +
        'title=lambda s:T.member_text(mem,rtx,els[s-1][''title_id'']);' +
        'f=(els[2][''element_type'']==0 and title(3)==b''BBB second paragraph'');' +
        'm=(b''<SPAN class=extract>BBB second paragraph</SPAN>'' in body(2)' +
        ' and b''<SPAN class=extract>CCC third paragraph</SPAN>'' in body(2));' +
        't=(rows[1][''kids'']==2 and rows[2][''parent'']==2 and rows[3][''parent'']==2);' +
        'k=(not T.verify(mem,lst));' +
        'print(''PYCHECK2: %s (fields=%s markup=%s tree=%s chains=%s)''%(' +
        '''OK'' if (f and m and t and k) else ''FAIL'',f,m,t,k))';
      ret := RunCapture('python', ['-X', 'utf8', '-c', pyCode], pyOut, pyOk);
      LogRaw('  --- python -c 关键事实核对（原样，UTF-8） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('python -c 退出码 0', pyOk and (ret = 0), IntToStr(ret));
      Check('python -c 确认 fields/markup/tree/chains', Pos('PYCHECK2: OK', pyOut) > 0);
      if Pos('PYCHECK2: OK', pyOut) = 0 then
        allPy := False;

      ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_nav.py',
        Acp(WorkRoot), 'tree'], pyOut, pyOk);
      LogRaw('  --- python sm_nav.py <副本> tree（原样） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('sm_nav.py tree 退出码 0', pyOk and (ret = 0), IntToStr(ret));

      ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_nav.py',
        Acp(WorkRoot), 'children', '4'], pyOut, pyOk);
      LogRaw('  --- python sm_nav.py <副本> children 4（元素 4 = slot2） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('sm_nav.py children 4 退出码 0', pyOk and (ret = 0), IntToStr(ret));

      { ------------------------ 10. 第三次 Extract：UpdateParentTitleId = True }
      Head('10. 第三次 Extract（在子元素 slot3 上取 ''AAA''），并打开任务书步骤 8 的选项');
      Plain := StripTags(BodyOfSlot(3));
      selStart := Pos('AAA first paragraph', Plain) - 1;
      sel.EndOffset := selStart + 3;
      sel.StartOffset := selStart;
      sel.Text := 'AAA';

      Opts := DefaultExtractOptions;
      Check('默认选项 UpdateParentTitleId = False（不动元素身份）',
        (not Opts.UpdateParentTitleId) and Opts.PatchParentComponent and
        Opts.WriteElementHtml and (Opts.CssClass = 'extract'),
        Format('title=%s patch=%s htm=%s class=%s',
          [BoolToStr(Opts.UpdateParentTitleId, 'on', 'off'),
           BoolToStr(Opts.PatchParentComponent, 'on', 'off'),
           BoolToStr(Opts.WriteElementHtml, 'on', 'off'), Opts.CssClass]));
      Opts.UpdateParentTitleId := True;

      TitleBefore := TitleOfSlot(3);
      got := ExtractElement(coll, 3, sel, Opts, res);
      Check('ExtractElementEx(UpdateParentTitleId=True) 返回 True', got, res.Message);
      Check('  新槽位 = 5（4 个活元素之后追加）', res.NewSlot = 5,
        IntToStr(res.NewSlot));
      Body3 := BodyOfSlot(3);
      Check('  slot3 正文开头被标记：<SPAN class=extract>AAA</SPAN> first paragraph',
        Pos('<SPAN class=extract>AAA</SPAN> first paragraph', Body3) > 0,
        Vis(Body3));
      Check('  子元素 5 的正文 = 父元素正文', BodyOfSlot(5) = Body3,
        Vis(BodyOfSlot(5)));
      Info := LoadBytes(WorkInfo + 'ElementInfo.dat');
      Conts := LoadBytes(WorkInfo + 'contents.dat');
      LoadPool(WorkRoot, Pool);
      Rec3 := Copy(Info, 2 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Check('  打开的选项生效：slot3 的 +2 被改成新正文记录',
        ReadI32(Rec3, EI_TITLE_ID) = res.ParentTitleId,
        IntToStr(ReadI32(Rec3, EI_TITLE_ID)) +
        '（原来是标题 ''' + TitleBefore + '''）');
      Check('  元素 id 因此改变（这就是默认关掉它的原因）',
        TitleOfSlot(3) <> TitleBefore,
        'now ''' + Copy(TitleOfSlot(3), 1, 40) + '...''');
      Detail := TStringList.Create;
      try
        Check('  三次 Extract 后 VerifyContents 仍通过',
          VerifyContents(Conts, Detail), Detail.Text);
      finally
        Detail.Free;
      end;
      Detached := VerifyChains(Pool.Mem, Pool.Lst);
      try
        Check('  三次 Extract 后 VerifyChains 仍通过', Detached.Count = 0,
          Detached.Text);
      finally
        Detached.Free;
      end;
      Detached := TStringList.Create;
      try
        i := FindFilesWithSuffix(WorkRoot, '.smextract.tmp', Detached);
        i := i + FindFilesWithSuffix(WorkRoot, '.smextract.bak', Detached);
        Check('  三次落盘后仍然没有残留 tmp/bak', i = 0,
          'found=' + IntToStr(i) + ' ' + Detached.Text);
      finally
        Detached.Free;
      end;

      { ---------------------------------------------- 11. 结论 }
      Head('11. 结论');
      Out(Format('  checks=%d failed=%d', [CheckCount, FailCount]));
      if (FailCount = 0) and allPy then
        Out('  RESULT: PASS')
      else
        Out('  RESULT: FAIL');
      Out('  报告：' + ExtractFileName(LogPath) + '（本程序所在目录，UTF-8）');
      Out('  临时集合保留以便复查：' + WorkRoot);
    finally
      coll.Free;
    end;
  finally
    LogStream.Free;
  end;

  { 控制台只写 ASCII，免得 Windows 代码页把中文搅乱 }
  WriteLn('checks=', CheckCount, ' failed=', FailCount, ' report=', LogPath);
  if FailCount = 0 then
    Halt(0)
  else
    Halt(1);
end.
