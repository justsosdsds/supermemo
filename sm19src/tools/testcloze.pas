program testcloze;
{ units\smcloze.pas 的端到端回归测试。

  流程
    1. 纯函数 MarkClozeQuestion / MarkClozeAnswer / ClozeTitleText：
       中间 / 开头 / 结尾 / 跨行（区间吃掉 CRLF）/ 中文 / 带 HTML 标签 /
       空区间 / 越界 clamp / 空串 / 嵌套标记，以及 3.92 与 ordinal 的编码字节。
    2. 把 C:\supermemo\systems\EXTEST_base 整棵复制到 %TEMP%\smcloze_test_*，
       选 slot2 正文里的 'second'（码点 [25,31)），调 ClozeElement。
    3. 验证：子元素 Item(1) / AF 3.92 / ordinal 2.0（MaxOrdinal+1）/
       双 HTML 组件几何 100/57/9701/7848 + 100/7961/4989/1495 /
       displayAt 255 + 223 / 三条子元素文本内容 / 父元素正文改动 /
       contents 树 / .HTM / VerifyContents + VerifyChains + VerifyTiling /
       原始集合一个字节都没变 / 没有残留 tmp-bak。
    4. Text.ptr 排序验证：
       带 SPAN 的正文（任务书语义）与纯 [...] 正文（EXTEST 实测形态）各跑一遍，
       比较挖空文本在 ptr 里的位置是否落在那条原文之后。
    5. 第二次 Cloze（没有空槽，走扩展元素表分支）。
    6. 失败路径（区间越界 / 词不符 / 空区间 / 父槽位越界）→ 一个字节都不写。
    7. python 交叉验证（smwrite.py / sm_textreg.py / sm_component.py）。
    8. 结论。

  输出
    tools\testcloze_out.txt（UTF-8 带 BOM）
    tools\testcloze_work.txt（两份副本的绝对路径，供原版打开 / 截图使用）
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, process,
  smcollection, smnumcodec, smwrite, smtextreg, smcompon, smcomponwr,
  smextract, smcloze;

const
  BASE_COLL = 'C:\supermemo\systems\EXTEST_base';
  TOOLS_DIR = 'F:\Projects\逆向\tools';

  { slot2 的正文（EXTEST_base 成员 2） }
  BODY_SLOT2 = 'AAA first paragraph'#13#10'BBB second paragraph'#13#10'CCC third paragraph';
  { 0-based 码点偏移：0..18 = 'AAA first paragraph'，19=CR 20=LF，
    21..40 = 'BBB second paragraph'，41=CR 42=LF，43..61 = 'CCC third paragraph' }
  WORD_SEL = 'second';
  WORD_START = 25;
  WORD_END = 31;

  Q_EXPECT = 'AAA first paragraph'#13#10 +
    'BBB <SPAN class=cloze>[...]</SPAN> paragraph'#13#10'CCC third paragraph';
  A_EXPECT = 'AAA first paragraph'#13#10 +
    'BBB <SPAN class=clozed>second</SPAN> paragraph'#13#10'CCC third paragraph';
  T_EXPECT = 'AAA first paragraph BBB [.] paragraph CCC third paragraph';
  { EXTEST 实测形态：registry 里只有纯 [...]，没有 SPAN }
  Q_PLAIN_EXPECT = 'AAA first paragraph'#13#10 +
    'BBB [...] paragraph'#13#10'CCC third paragraph';

  AF_BYTES_392 = '82 14 AE 47 E1 7A';
  ORD_BYTES_2 = '82 00 00 00 00 00';

var
  LogStream: TFileStream;
  CheckCount, FailCount: Integer;
  LogPath, WorkPathFile: string;

{ ------------------------------------------------------------------ 输出 }

function Acp(const S: RawByteString): string;
var
  U: UnicodeString;
begin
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
              (Pos(Suffix, sr.Name) = Length(sr.Name) - Length(Suffix) + 1) then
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

{ 成员在 Text.ptr 里的序号（0-based）；不在表里返回 -1 }
function PtrIndexOfMember(const Pool: TPool; Member: Integer): Integer;
var
  ids: TSMIntArray;
  i: Integer;
begin
  Result := -1;
  ids := PtrIds(Pool.Ptr);
  for i := 0 to High(ids) do
    if ids[i] = Member then
      Exit(i);
end;

function PtrOrderStr(const Pool: TPool): string;
var
  ids: TSMIntArray;
  i: Integer;
begin
  ids := PtrIds(Pool.Ptr);
  Result := '';
  for i := 0 to High(ids) do
  begin
    if i > 0 then
      Result := Result + ' ';
    Result := Result + IntToStr(ids[i]);
  end;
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

function CompGeoStr(const g: TSMComponentGroup; Index: Integer): string;
begin
  if (Index < 0) or (Index > High(g.Components)) then
    Exit('(no component)');
  Result := Format('%d/%d/%d/%d displayAt=%d type=$%.4x fullHtml=%s',
    [g.Components[Index].Left, g.Components[Index].Top, g.Components[Index].Width,
     g.Components[Index].Height, g.Components[Index].DisplayAt,
     g.Components[Index].TypeHeader,
     BoolToStr(g.Components[Index].IsFullHtml, 'yes', 'no')]);
end;

{ ------------------------------------------------------------------ 主体 }

var
  WorkRoot, WorkPlain, WorkInfo, WorkReg, WorkEl: string;
  WorkPlainInfo, WorkPlainReg, WorkPlainEl: string;
  pyCode, pyOut, CrossPy: string;
  ret: Integer;
  pyOk, allPy, Ok: Boolean;
  coll: TSMCollection;
  selSel: TSMClozeSelection;
  res: TSMClozeResult;
  Opts: TSMClozeOptions;
  got: Boolean;
  BaseInfo, BaseCont, BaseComp, BaseRtx, BaseMem, BaseLst, BasePtr, BaseHtm2: TBytes;
  Info, Conts, Compon: TBytes;
  Pool, PlainPool: TPool;
  Rec2, Rec3: TBytes;
  Body2, Body3, Plain, Title3: string;
  g: TSMComponentGroup;
  gPlain: TSMComponentGroup;
  Detail, Detached: TStringList;
  i, pos1, selStart, selEnd, idxQ, idxOrig: Integer;
  afVal, ordVal: Double;
  workFileLog: TStringList;

  function BodyOfSlot(Slot: Integer): string;
  begin
    Result := coll.ElementBodyBySlot(Slot);
  end;

  function TitleOfSlot(Slot: Integer): string;
  begin
    Result := coll.ElementText(coll.Elements[Slot - 1].TitleId);
  end;

  { 组里第 k 个 HTML 组件的 registryId 指向的文本 }
  function CompText(const Pool_: TPool; const Compon_: TBytes;
    ComponPos, CompIdx: Integer): string;
  var
    gg: TSMComponentGroup;
    k, nth: Integer;
  begin
    Result := '';
    if not ParseGroup(Compon_, ComponPos, gg) then
      Exit;
    nth := -1;
    for k := 0 to High(gg.Components) do
      if gg.Components[k].TypeHeader = SM_HTML_HEADER then
      begin
        Inc(nth);
        if nth = CompIdx then
          Exit(MemberTextOf(Pool_.Mem, Pool_.Rtx, gg.Components[k].RegistryId));
      end;
  end;

begin
  LogPath := ExtractFilePath(ParamStr(0)) + 'testcloze_out.txt';
  WorkPathFile := ExtractFilePath(ParamStr(0)) + 'testcloze_work.txt';
  LogStream := TFileStream.Create(LogPath, fmCreate);
  CheckCount := 0;
  FailCount := 0;
  allPy := True;
  try
    LogRaw(#$EF#$BB#$BF);
    Out('==============================================================================');
    Out(' smcloze.pas 端到端测试：Cloze（挖空词 -> 子 Item + 双 HTML 组件）');
    Out(' 样本集合：' + BASE_COLL);
    Out('==============================================================================');

    WorkRoot := IncludeTrailingPathDelimiter(GetEnvironmentVariable('TEMP')) +
      'smcloze_test_' + FormatDateTime('yyyymmdd_hhnnss', Now);
    WorkPlain := WorkRoot + '_plain';
    WorkInfo := IncludeTrailingPathDelimiter(WorkRoot) + 'info' + PathDelim;
    WorkReg := IncludeTrailingPathDelimiter(WorkRoot) + 'registry' + PathDelim;
    WorkEl := IncludeTrailingPathDelimiter(WorkRoot) + 'elements' + PathDelim;
    WorkPlainInfo := IncludeTrailingPathDelimiter(WorkPlain) + 'info' + PathDelim;
    WorkPlainReg := IncludeTrailingPathDelimiter(WorkPlain) + 'registry' + PathDelim;
    WorkPlainEl := IncludeTrailingPathDelimiter(WorkPlain) + 'elements' + PathDelim;

    { ================================================== 1. 纯函数 }
    Head('1. 纯函数 MarkClozeQuestion —— 中间 / 开头 / 结尾');
    Check('中间 [25,31) 挖空 ''second''',
      MarkClozeQuestion(BODY_SLOT2, WORD_START, WORD_END) = Q_EXPECT,
      Vis(MarkClozeQuestion(BODY_SLOT2, WORD_START, WORD_END)));
    Check('开头 [0,3) 挖空 ''AAA''',
      MarkClozeQuestion('abcdef', 0, 3) =
        '<SPAN class=cloze>[...]</SPAN>def',
      MarkClozeQuestion('abcdef', 0, 3));
    Check('结尾 [3,6) 挖空 ''def''',
      MarkClozeQuestion('abcdef', 3, 6) =
        'abc<SPAN class=cloze>[...]</SPAN>',
      MarkClozeQuestion('abcdef', 3, 6));
    Check('整段 [0,6) 只剩标记',
      MarkClozeQuestion('abcdef', 0, 6) =
        '<SPAN class=cloze>[...]</SPAN>');

    Head('2. 纯函数 —— 跨行 / 中文 / 带标签 / 非法区间');
    { [19,41) = CR LF + 'BBB second paragraph'：区间吃掉换行 }
    Check('跨行 [19,41) 把 CRLF 一起替换掉',
      MarkClozeQuestion(BODY_SLOT2, 19, 41) =
        'AAA first paragraph<SPAN class=cloze>[...]</SPAN>'#13#10 +
        'CCC third paragraph',
      Vis(MarkClozeQuestion(BODY_SLOT2, 19, 41)));
    { [21,42) = 'BBB second paragraph' + CR }
    Check('跨行 [21,42) 只吃掉前半 CR',
      MarkClozeQuestion(BODY_SLOT2, 21, 42) =
        'AAA first paragraph'#13#10'<SPAN class=cloze>[...]</SPAN>'#10 +
        'CCC third paragraph',
      Vis(MarkClozeQuestion(BODY_SLOT2, 21, 42)));
    { [43,62) 结尾整段 }
    Check('结尾整段 [43,62) 挖空 ''CCC third paragraph''',
      MarkClozeQuestion(BODY_SLOT2, 43, 62) =
        'AAA first paragraph'#13#10'BBB second paragraph'#13#10 +
        '<SPAN class=cloze>[...]</SPAN>',
      Vis(MarkClozeQuestion(BODY_SLOT2, 43, 62)));
    Check('中文 [5,8) 挖空 ''第二段''（按码点算，不按字节）',
      MarkClozeQuestion('第一段'#13#10'第二段'#13#10'第三段', 5, 8) =
        '第一段'#13#10'<SPAN class=cloze>[...]</SPAN>'#13#10'第三段',
      Vis(MarkClozeQuestion('第一段'#13#10'第二段'#13#10'第三段', 5, 8)));
    Check('中文 [0,3) 挖空 ''第一段''',
      MarkClozeQuestion('第一段第二段', 0, 3) =
        '<SPAN class=cloze>[...]</SPAN>第二段',
      MarkClozeQuestion('第一段第二段', 0, 3));
    Check('带 HTML 标签时不把标记插进标签里',
      MarkClozeQuestion('AAA</P>'#13#10'<P>BBB</P>'#13#10'<P>CCC', 5, 8) =
        'AAA</P>'#13#10'<P><SPAN class=cloze>[...]</SPAN></P>'#13#10'<P>CCC',
      MarkClozeQuestion('AAA</P>'#13#10'<P>BBB</P>'#13#10'<P>CCC', 5, 8));
    Check('已有 <SPAN class=clozed> 包着的词再挖空：外层标签保留，标记嵌套在里层',
      MarkClozeQuestion('<SPAN class=clozed>second</SPAN>', 0, 6) =
        '<SPAN class=clozed><SPAN class=cloze>[...]</SPAN></SPAN>',
      MarkClozeQuestion('<SPAN class=clozed>second</SPAN>', 0, 6));
    Check('EndOffset <= StartOffset 原样返回',
      MarkClozeQuestion('abcdef', 4, 4) = 'abcdef');
    Check('区间越界自动 clamp 到末尾',
      MarkClozeQuestion('abc', 0, 99) =
        '<SPAN class=cloze>[...]</SPAN>',
      MarkClozeQuestion('abc', 0, 99));
    Check('负起点 clamp 到 0',
      MarkClozeQuestion('abc', -5, 1) =
        '<SPAN class=cloze>[...]</SPAN>bc',
      MarkClozeQuestion('abc', -5, 1));
    Check('空串返回空串', MarkClozeQuestion('', 0, 3) = '');
    Check('标记不改变纯文本长度以外的内容（去标记后剩 [...]）',
      StripTags(MarkClozeQuestion(BODY_SLOT2, WORD_START, WORD_END)) =
        'AAA first paragraph'#13#10'BBB [...] paragraph'#13#10'CCC third paragraph',
      Vis(StripTags(MarkClozeQuestion(BODY_SLOT2, WORD_START, WORD_END))));

    Head('3. 纯函数 MarkClozeAnswer（clozed，带 d）');
    Check('中间 [25,31) = 完整正文 + <SPAN class=clozed>second</SPAN>',
      MarkClozeAnswer(BODY_SLOT2, WORD_START, WORD_END) = A_EXPECT,
      Vis(MarkClozeAnswer(BODY_SLOT2, WORD_START, WORD_END)));
    Check('开头 [0,3) 答案词 = ''AAA''',
      MarkClozeAnswer('abcdef', 0, 3) = '<SPAN class=clozed>abc</SPAN>def');
    Check('中文答案词按码点取',
      MarkClozeAnswer('第一段第二段', 3, 6) = '第一段<SPAN class=clozed>第二段</SPAN>',
      MarkClozeAnswer('第一段第二段', 3, 6));
    Check('带标签时答案词仍取自纯文本',
      MarkClozeAnswer('AAA</P>'#13#10'<P>BBB</P>', 5, 8) =
        'AAA</P>'#13#10'<P><SPAN class=clozed>BBB</SPAN></P>');
    Check('AnswerBodyFromKeyword 形态（WithSpan=False）= 只有那个词',
      MarkClozeAnswerEx(BODY_SLOT2, WORD_START, WORD_END, False) = WORD_SEL,
      MarkClozeAnswerEx(BODY_SLOT2, WORD_START, WORD_END, False));
    Check('cloze 与 clozed 是两个不同的 class',
      (Pos('class=cloze>', MarkClozeQuestion(BODY_SLOT2, WORD_START, WORD_END)) > 0) and
      (Pos('class=clozed>', MarkClozeAnswer(BODY_SLOT2, WORD_START, WORD_END)) > 0));

    Head('4. 纯函数 ClozeTitleText（单行 + [.]）');
    Check('标题 = 单行 + [.]（不带 SPAN）',
      ClozeTitleText(BODY_SLOT2, WORD_START, WORD_END) = T_EXPECT,
      ClozeTitleText(BODY_SLOT2, WORD_START, WORD_END));
    Check('标题里没有 CRLF',
      Pos(#13, ClozeTitleText(BODY_SLOT2, WORD_START, WORD_END)) = 0);
    Check('标题里没有 <SPAN',
      Pos('<SPAN', ClozeTitleText(BODY_SLOT2, WORD_START, WORD_END)) = 0);
    Check('选中的是整行时，标题里整行变 [.]',
      ClozeTitleText(BODY_SLOT2, 21, 41) =
        'AAA first paragraph [.] CCC third paragraph',
      ClozeTitleText(BODY_SLOT2, 21, 41));
    Check('中文标题：CRLF -> 空格，词 -> [.]',
      ClozeTitleText('第一段'#13#10'第二段'#13#10'第三段', 5, 8) =
        '第一段 [.] 第三段',
      ClozeTitleText('第一段'#13#10'第二段'#13#10'第三段', 5, 8));

    Head('5. 数值编码：AF = 3.92 / ordinal = 2.0');
    Check('EncodeAF(3.92) = ' + AF_BYTES_392,
      HexOf(EncodeAF(SM_CLOZE_AF)) = AF_BYTES_392, HexOf(EncodeAF(SM_CLOZE_AF)));
    Check('EncodeOrdinal(2.0) = ' + ORD_BYTES_2,
      HexOf(EncodeOrdinal(2.0)) = ORD_BYTES_2, HexOf(EncodeOrdinal(2.0)));
    Check('SM_CLOZE_AF 是 Double 常量（不是 Single）',
      Abs(SM_CLOZE_AF - 3.92) < 1e-12, Format('%.17g', [SM_CLOZE_AF]));

    { ================================================== 6. 副本（默认语义） }
    Head('6. 复制 EXTEST_base 到临时目录（原始集合只读）');
    CopyTree(BASE_COLL, WorkRoot);
    CopyTree(BASE_COLL, WorkPlain);
    Out('  副本 A（任务书语义，带 SPAN）：' + WorkRoot);
    Out('  副本 B（EXTEST 实测形态，纯 [...]）：' + WorkPlain);

    workFileLog := TStringList.Create;
    try
      workFileLog.Add('default=' + WorkRoot);
      workFileLog.Add('plain=' + WorkPlain);
      workFileLog.SaveToFile(WorkPathFile);
    finally
      workFileLog.Free;
    end;

    BaseInfo := LoadBytes(BASE_COLL + '\info\ElementInfo.dat');
    BaseCont := LoadBytes(BASE_COLL + '\info\contents.dat');
    BaseComp := LoadBytes(BASE_COLL + '\info\compon.dat');
    BaseRtx := LoadBytes(BASE_COLL + '\registry\Text.rtx');
    BaseMem := LoadBytes(BASE_COLL + '\registry\Text.mem');
    BaseLst := LoadBytes(BASE_COLL + '\registry\Text.lst');
    BasePtr := LoadBytes(BASE_COLL + '\registry\Text.ptr');
    BaseHtm2 := LoadBytes(BASE_COLL + '\elements\2.HTM');
    Check('副本 ElementInfo.dat = 3 条记录',
      Length(LoadBytes(WorkInfo + 'ElementInfo.dat')) = 3 * SM_ELEMENT_SIZE);
    Check('副本 contents.dat = 3 行',
      Length(LoadBytes(WorkInfo + 'contents.dat')) = 3 * SM_CONTENT_SIZE);

    coll := TSMCollection.Create(WorkRoot);
    try
      Body2 := BodyOfSlot(2);
      Check('slot2 正文 = 三段纯文本（带 CRLF）', Body2 = BODY_SLOT2, Vis(Body2));
      Plain := StripTags(Body2);
      pos1 := Pos(WORD_SEL, Plain);
      Check('纯文本里 ''second'' 的 0-based 偏移 = 25（''BBB '' 之后）',
        pos1 - 1 = WORD_START, 'found at ' + IntToStr(pos1 - 1));

      { ---------------------------------------------- 7. Cloze }
      Head('7. ClozeElement(slot2, ''second'' @ [25,31)) —— 复用空槽 slot3');
      selSel.StartOffset := WORD_START;
      selSel.EndOffset := WORD_END;
      selSel.Word := WORD_SEL;
      got := ClozeElement(coll, 2, selSel, res);
      Check('ClozeElement 返回 True', got, res.Message);
      Check('result.Ok', res.Ok, res.Message);
      Check('消息里带 parent/new slot', Pos('cloze ok', res.Message) = 1, res.Message);
      Check('新元素槽位 = 3（复制来的空槽被复用）', res.NewSlot = 3,
        IntToStr(res.NewSlot));
      Check('旧父正文记录号 = 2（EXTEST_base 成员 2）', res.OldParentBodyId = 2,
        IntToStr(res.OldParentBodyId));
      Check('四条新记录号 = 6/7/8/9（标题 / Q / A / 父正文）',
        (res.TitleId = 6) and (res.QuestionBodyId = 7) and
        (res.AnswerBodyId = 8) and (res.ParentBodyId = 9),
        Format('title=%d q=%d a=%d parent=%d',
          [res.TitleId, res.QuestionBodyId, res.AnswerBodyId, res.ParentBodyId]));
      Check('Q 文本 = <SPAN class=cloze>[...]</SPAN> 形态', res.QuestionText = Q_EXPECT,
        Vis(res.QuestionText));
      Check('A 文本 = <SPAN class=clozed>second</SPAN> 形态', res.AnswerText = A_EXPECT,
        Vis(res.AnswerText));
      Check('标题文本 = 单行 [.] 形态', res.TitleText = T_EXPECT, res.TitleText);

      { ---------------------------------------------- 8. 磁盘结果 }
      Head('8. 重新从磁盘读回（smcollection 读侧 + 直接读字节）');
      coll.Free;
      coll := TSMCollection.Create(WorkRoot);

      Info := LoadBytes(WorkInfo + 'ElementInfo.dat');
      Conts := LoadBytes(WorkInfo + 'contents.dat');
      Compon := LoadBytes(WorkInfo + 'compon.dat');
      LoadPool(WorkRoot, Pool);

      Check('ElementInfo.dat 仍是 3 条记录（复用空槽没长大）',
        Length(Info) = 3 * SM_ELEMENT_SIZE,
        IntToStr(Length(Info) div SM_ELEMENT_SIZE));
      Check('contents.dat 仍是 3 行', Length(Conts) = 3 * SM_CONTENT_SIZE);

      Rec2 := Copy(Info, 1 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Rec3 := Copy(Info, 2 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Check('slot3 elementType = 1 (Item)，不是 Topic',
        Rec3[EI_TYPE] = SM_TYPE_ITEM, IntToStr(Rec3[EI_TYPE]));
      Check('slot3 unknown1 = 1', Rec3[EI_UNKNOWN1] = 1, IntToStr(Rec3[EI_UNKNOWN1]));
      Check('slot3 titleTextId = 子标题记录',
        ReadI32(Rec3, EI_TITLE_ID) = res.TitleId,
        IntToStr(ReadI32(Rec3, EI_TITLE_ID)));
      Check('slot3 componPos = 新组件组偏移',
        ReadI32(Rec3, EI_COMPON_POS) = res.ComponPos,
        IntToStr(ReadI32(Rec3, EI_COMPON_POS)));
      afVal := DecodeAF(Rec6(Rec3, EI_AF));
      ordVal := DecodeOrdinal(Rec6(Rec3, EI_ORDINAL));
      Check('slot3 AF = 3.92', Abs(afVal - 3.92) < 1e-9, Format('%.10g', [afVal]));
      Check('slot3 AF 字节 = ' + AF_BYTES_392, HexOf(Rec6(Rec3, EI_AF)) = AF_BYTES_392,
        HexOf(Rec6(Rec3, EI_AF)));
      Check('slot3 ordinal = 2.0（MaxOrdinal 1.0 + 1）', Abs(ordVal - 2.0) < 1e-12,
        Format('%.10g', [ordVal]));
      Check('slot3 ordinal 字节 = ' + ORD_BYTES_2,
        HexOf(Rec6(Rec3, EI_ORDINAL)) = ORD_BYTES_2, HexOf(Rec6(Rec3, EI_ORDINAL)));
      Check('slot3 的未解字段照抄父元素（+10 unknownId）',
        ReadI32(Rec3, EI_UNKNOWN_ID) = ReadI32(Rec2, EI_UNKNOWN_ID),
        Format('slot2=0x%.8x slot3=0x%.8x',
          [LongWord(ReadI32(Rec2, EI_UNKNOWN_ID)),
           LongWord(ReadI32(Rec3, EI_UNKNOWN_ID))]));
      Check('slot2 titleTextId 保持 4（元素身份没动）',
        ReadI32(Rec2, EI_TITLE_ID) = 4, IntToStr(ReadI32(Rec2, EI_TITLE_ID)));
      Check('slot2 elementType 仍是 0、componPos 未变',
        (Rec2[EI_TYPE] = SM_TYPE_TOPIC) and
        (ReadI32(Rec2, EI_COMPON_POS) = 2493),
        IntToStr(ReadI32(Rec2, EI_COMPON_POS)));

      Check('文本池成员数 = 5 + 4 = 9',
        Length(Pool.Mem) div SM_TEXT_MEMREC = 9,
        IntToStr(Length(Pool.Mem) div SM_TEXT_MEMREC));
      Check('成员 6 = 子标题（单行 [.]）',
        MemberTextOf(Pool.Mem, Pool.Rtx, res.TitleId) = T_EXPECT,
        Vis(MemberTextOf(Pool.Mem, Pool.Rtx, res.TitleId)));
      Check('成员 7 = 子 Q 正文（多行，含 cloze 标记）',
        MemberTextOf(Pool.Mem, Pool.Rtx, res.QuestionBodyId) = Q_EXPECT,
        Vis(MemberTextOf(Pool.Mem, Pool.Rtx, res.QuestionBodyId)));
      Check('成员 8 = 子 A 正文（含 clozed 标记）',
        MemberTextOf(Pool.Mem, Pool.Rtx, res.AnswerBodyId) = A_EXPECT,
        Vis(MemberTextOf(Pool.Mem, Pool.Rtx, res.AnswerBodyId)));
      Check('成员 9 = 父元素新正文（与 Q 正文同内容）',
        MemberTextOf(Pool.Mem, Pool.Rtx, res.ParentBodyId) = Q_EXPECT,
        Vis(MemberTextOf(Pool.Mem, Pool.Rtx, res.ParentBodyId)));
      Check('四条新记录 useCount 都是 1',
        (UseCountOf(Pool, res.TitleId) = 1) and
        (UseCountOf(Pool, res.QuestionBodyId) = 1) and
        (UseCountOf(Pool, res.AnswerBodyId) = 1) and
        (UseCountOf(Pool, res.ParentBodyId) = 1),
        Format('title=%d q=%d a=%d parent=%d',
          [UseCountOf(Pool, res.TitleId), UseCountOf(Pool, res.QuestionBodyId),
           UseCountOf(Pool, res.AnswerBodyId), UseCountOf(Pool, res.ParentBodyId)]));
      Check('引用链：标题->[3]，Q->[3]，A->[3]，父正文->[2]',
        (ChainToString(ChainOf(Pool, res.TitleId)) = '[3]') and
        (ChainToString(ChainOf(Pool, res.QuestionBodyId)) = '[3]') and
        (ChainToString(ChainOf(Pool, res.AnswerBodyId)) = '[3]') and
        (ChainToString(ChainOf(Pool, res.ParentBodyId)) = '[2]'),
        Format('title=%s q=%s a=%s parent=%s',
          [ChainToString(ChainOf(Pool, res.TitleId)),
           ChainToString(ChainOf(Pool, res.QuestionBodyId)),
           ChainToString(ChainOf(Pool, res.AnswerBodyId)),
           ChainToString(ChainOf(Pool, res.ParentBodyId))]));
      Check('旧父正文记录（成员 2）内容与 useCount 没被动过',
        (MemberTextOf(Pool.Mem, Pool.Rtx, 2) = BODY_SLOT2) and (UseCountOf(Pool, 2) = 1),
        MemberTextOf(Pool.Mem, Pool.Rtx, 2));
      Detached := VerifyChains(Pool.Mem, Pool.Lst);
      try
        Check('smtextreg.VerifyChains 通过（useCount == 链长）',
          Detached.Count = 0, Detached.Text);
      finally
        Detached.Free;
      end;

      { --- 正文：父元素与子元素（组件路径） --- }
      Body2 := BodyOfSlot(2);
      Body3 := BodyOfSlot(3);
      Check('父元素正文（组件路径）= Q 形态', Body2 = Q_EXPECT, Vis(Body2));
      Check('父元素正文含 <SPAN class=cloze>[...]</SPAN>',
        Pos('<SPAN class=cloze>[...]</SPAN>', Body2) > 0, Vis(Body2));
      Check('父元素正文里已经没有 ''second''', Pos('second', Body2) = 0, Vis(Body2));
      Check('子元素 Q 组件正文（comp0）= Q 形态', Body3 = Q_EXPECT, Vis(Body3));
      Check('子元素 A 组件正文（comp1）= A 形态',
        CompText(Pool, Compon, res.ComponPos, 1) = A_EXPECT,
        Vis(CompText(Pool, Compon, res.ComponPos, 1)));
      Check('子元素 A 正文含 <SPAN class=clozed>second</SPAN>',
        Pos('<SPAN class=clozed>second</SPAN>',
          CompText(Pool, Compon, res.ComponPos, 1)) > 0);
      Title3 := TitleOfSlot(3);
      Check('子元素标题（smcollection.ElementText）含 [.]',
        (Title3 = T_EXPECT) and (Pos('[.]', Title3) > 0), Title3);

      { --- 组件组 --- }
      g.Span := 0;
      Check('新组件组能被 smcompon.ParseGroup 解析',
        ParseGroup(Compon, res.ComponPos, g));
      Check('新组件组：2 个组件', g.Count = 2, IntToStr(g.Count));
      Check('新组件组 dummy 低字节 = 槽位号 3', g.Slot = 3, IntToStr(g.Slot));
      Check('新组件组 skip = 43（StandardReserved）', g.Skip = 43, IntToStr(g.Skip));
      Check('两个组件都是 HTML ($1C0D)',
        (Length(g.Components) = 2) and
        (g.Components[0].TypeHeader = SM_HTML_HEADER) and
        (g.Components[1].TypeHeader = SM_HTML_HEADER));
      Check('comp0 几何 = 100/57/9701/7848，displayAt=255，isFullHtml',
        (g.Components[0].Left = 100) and (g.Components[0].Top = 57) and
        (g.Components[0].Width = 9701) and (g.Components[0].Height = 7848) and
        (g.Components[0].DisplayAt = 255) and g.Components[0].IsFullHtml,
        CompGeoStr(g, 0));
      Check('comp1 几何 = 100/7961/4989/1495，displayAt=223，isFullHtml',
        (g.Components[1].Left = 100) and (g.Components[1].Top = 7961) and
        (g.Components[1].Width = 4989) and (g.Components[1].Height = 1495) and
        (g.Components[1].DisplayAt = 223) and g.Components[1].IsFullHtml,
        CompGeoStr(g, 1));
      Check('comp0 的 registryId = Q 正文记录',
        g.Components[0].RegistryId = res.QuestionBodyId,
        IntToStr(g.Components[0].RegistryId));
      Check('comp1 的 registryId = A 正文记录',
        g.Components[1].RegistryId = res.AnswerBodyId,
        IntToStr(g.Components[1].RegistryId));
      Check('GEO_CLOZE_Q = 100/57/9701/7848/255 常量本身正确',
        (GEO_CLOZE_Q.Left = 100) and (GEO_CLOZE_Q.Top = 57) and
        (GEO_CLOZE_Q.Width = 9701) and (GEO_CLOZE_Q.Height = 7848) and
        (GEO_CLOZE_Q.DisplayAt = 255));
      Check('GEO_CLOZE_A = 100/7961/4989/1495/223 常量本身正确',
        (GEO_CLOZE_A.Left = 100) and (GEO_CLOZE_A.Top = 7961) and
        (GEO_CLOZE_A.Width = 4989) and (GEO_CLOZE_A.Height = 1495) and
        (GEO_CLOZE_A.DisplayAt = 223));
      Detail := TStringList.Create;
      try
        Check('compon.dat 仍然完整铺满（VerifyTiling）',
          VerifyTiling(Compon, Detail), Detail.Text);
      finally
        Detail.Free;
      end;

      { --- 父元素组件被改 --- }
      Check('父元素组件的 registryId 指向父新正文记录',
        FirstHtmlRegistryId(Compon, 2493) = res.ParentBodyId,
        IntToStr(FirstHtmlRegistryId(Compon, 2493)));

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
      Check('row3.parent = 2，flags = 0，prev = next = 0，DescendantCount = 0',
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_PARENT) = 2) and
        (Conts[2 * SM_CONTENT_SIZE + CT_FLAGS] = 0) and
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_PREV) = 0) and
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_NEXT) = 0) and
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_DESC) = 0));
      Check('row2.firstChild = lastChild = 3，DescendantCount = 1；row1 = 2',
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_FIRST) = 3) and
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_LAST) = 3) and
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC) = 1) and
        (ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_DESC) = 2));
      Check('smcollection.ChildrenOf(2) = [3]',
        (Length(coll.ChildrenOf(2)) = 1) and (coll.ChildrenOf(2)[0] = 3),
        IntToStr(Length(coll.ChildrenOf(2))));
      Check('contents 行 +25（直接子元素个数）：row2 = 1，row3 = 0',
        (ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_CHILD_COUNT) = 1) and
        (ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_CHILD_COUNT) = 0),
        Format('row2=%d row3=%d',
          [ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_CHILD_COUNT),
           ReadU16(Conts, 2 * SM_CONTENT_SIZE + CT_CHILD_COUNT)]));
      Check('contents 行 +25：row1（根）仍 = 1',
        ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_CHILD_COUNT) = 1,
        IntToStr(ReadU16(Conts, 0 * SM_CONTENT_SIZE + CT_CHILD_COUNT)));

      { --- .HTM --- }
      Check('elements\2.HTM = 父元素 Q 形态的 HTML',
        FileExists(WorkEl + '2.HTM') and
        (StrOfBytes(LoadBytes(WorkEl + '2.HTM')) = BodyToElementHtml(Q_EXPECT)),
        Vis(StrOfBytes(LoadBytes(WorkEl + '2.HTM'))));
      Check('elements\3.HTM = 子元素 A 形态的 HTML（EXTEST 里 4.HTM 就是答案形态）',
        FileExists(WorkEl + '3.HTM') and
        (StrOfBytes(LoadBytes(WorkEl + '3.HTM')) = BodyToElementHtml(A_EXPECT)),
        Vis(StrOfBytes(LoadBytes(WorkEl + '3.HTM'))));

      { --- 原始集合没被动过 --- }
      Check('原始 ElementInfo.dat / contents.dat / compon.dat 未变',
        BytesSame(LoadBytes(BASE_COLL + '\info\ElementInfo.dat'), BaseInfo) and
        BytesSame(LoadBytes(BASE_COLL + '\info\contents.dat'), BaseCont) and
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

      { ---------------------------------------------- 9. Text.ptr 排序 }
      Head('9. Text.ptr 排序验证（挖空文本 vs 它的原文）');
      Out('  ptr 顺序：' + PtrOrderStr(Pool));
      for i := 0 to 8 do
        Out(Format('    成员 %d: use=%d %s',
          [i + 1, UseCountOf(Pool, i + 1),
           Vis(Copy(MemberTextOf(Pool.Mem, Pool.Rtx, i + 1), 1, 90))]));
      Check('Text.ptr 成员数 = 4 + 4 = 8',
        Length(Pool.Ptr) div SM_TEXT_PTRREC = 8,
        IntToStr(Length(Pool.Ptr) div SM_TEXT_PTRREC));
      Check('Text.ptr 整份仍按 PtrSortKey 升序（PtrInsertPosition 的判定标准）',
        PtrIsSorted(Pool, i), '第一个乱序位置 ' + IntToStr(i));
      idxOrig := PtrIndexOfMember(Pool, 2);       { 原文（second 未挖空） }
      idxQ := PtrIndexOfMember(Pool, res.QuestionBodyId);
      Check('原文成员 2 在 ptr 里', idxOrig >= 0, IntToStr(idxOrig));
      Check('挖空 Q 成员在 ptr 里', idxQ >= 0, IntToStr(idxQ));
      Out(Format('  带 SPAN 形态下：原文下标 %d，挖空下标 %d', [idxOrig, idxQ]));
      Out('  说明：<SPAN 的 ''<''(0x3C) 小于 ''s''(0x73)，所以带标签的挖空文本按字节序');
      Out('  会排在原文**之前**；任务书「挖空排在原文之后」只有在正文里写纯 [...]');
      Out('  （= EXTEST registry 的实际形态）时才成立。副本 B 里验证这一点。');
      Check('带 SPAN 时 ptr 顺序仍自洽（不违反排序规则本身）',
        PtrIsSorted(Pool, i), '第一个乱序位置 ' + IntToStr(i));

      { ----------- 10. 副本 B：EXTEST 实测形态（纯 [...]，答案只有词） ----------- }
      Head('10. 副本 B：MarkWithSpan=False + AnswerBodyFromKeyword=True（EXTEST 实测形态）');
      coll.Free;
      coll := TSMCollection.Create(WorkPlain);
      Opts := DefaultClozeOptions;
      { MaintainChildCount 现在默认 False：smwrite.InsertAsLastChild 已自己维护
        contents 行的 +25，Cloze 再维护会重复 +1。开关保留供旧调用方使用。 }
      Check('默认选项（MarkWithSpan / 完整答案正文 / 写 HTM / 子数交给 smwrite）',
        Opts.MarkWithSpan and (not Opts.AnswerBodyFromKeyword) and
        Opts.WriteElementHtml and (not Opts.MaintainChildCount),
        Format('span=%s answerFromKeyword=%s htm=%s childCount=%s',
          [BoolToStr(Opts.MarkWithSpan, 'on', 'off'),
           BoolToStr(Opts.AnswerBodyFromKeyword, 'on', 'off'),
           BoolToStr(Opts.WriteElementHtml, 'on', 'off'),
           BoolToStr(Opts.MaintainChildCount, 'on', 'off')]));
      Opts.MarkWithSpan := False;
      Opts.AnswerBodyFromKeyword := True;
      selSel.StartOffset := WORD_START;
      selSel.EndOffset := WORD_END;
      selSel.Word := WORD_SEL;
      got := ClozeElement(coll, 2, selSel, Opts, res);
      Check('副本 B 的 ClozeElement 返回 True', got, res.Message);
      Check('  新槽位 = 3', res.NewSlot = 3, IntToStr(res.NewSlot));
      Check('  Q 文本 = 纯 [...] 形态', res.QuestionText = Q_PLAIN_EXPECT,
        Vis(res.QuestionText));
      Check('  A 文本 = 只有那个词（EXTEST 成员 8 = second）',
        res.AnswerText = WORD_SEL, res.AnswerText);
      Check('  标题仍是单行 [.] 形态', res.TitleText = T_EXPECT, res.TitleText);

      coll.Free;
      coll := TSMCollection.Create(WorkPlain);
      LoadPool(WorkPlain, PlainPool);
      Info := LoadBytes(WorkPlainInfo + 'ElementInfo.dat');
      Compon := LoadBytes(WorkPlainInfo + 'compon.dat');
      Rec3 := Copy(Info, 2 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Check('  slot3 也是 Item(1)、AF 3.92',
        (Rec3[EI_TYPE] = SM_TYPE_ITEM) and
        (Abs(DecodeAF(Rec6(Rec3, EI_AF)) - 3.92) < 1e-9));
      Check('  Q 正文成员 = 纯 [...]',
        MemberTextOf(PlainPool.Mem, PlainPool.Rtx, res.QuestionBodyId) = Q_PLAIN_EXPECT,
        Vis(MemberTextOf(PlainPool.Mem, PlainPool.Rtx, res.QuestionBodyId)));
      Check('  A 正文成员 = ''second''',
        MemberTextOf(PlainPool.Mem, PlainPool.Rtx, res.AnswerBodyId) = WORD_SEL);
      gPlain.Span := 0;
      Check('  两个 HTML 组件 + 同一套几何/displayAt',
        ParseGroup(Compon, res.ComponPos, gPlain) and
        (gPlain.Count = 2) and
        (gPlain.Components[0].Top = 57) and (gPlain.Components[1].Top = 7961) and
        (gPlain.Components[0].DisplayAt = 255) and
        (gPlain.Components[1].DisplayAt = 223));
      Out('  副本 B 的 ptr 顺序：' + PtrOrderStr(PlainPool));
      idxOrig := PtrIndexOfMember(PlainPool, 2);
      idxQ := PtrIndexOfMember(PlainPool, res.QuestionBodyId);
      Out(Format('  纯 [...] 形态下：原文下标 %d，挖空下标 %d', [idxOrig, idxQ]));
      Check('纯 [...] 形态下挖空文本排在原文之后（ptr）', idxQ > idxOrig,
        Format('orig=%d cloze=%d', [idxOrig, idxQ]));
      Check('  且紧跟在原文后面一位', idxQ = idxOrig + 1,
        Format('orig=%d cloze=%d', [idxOrig, idxQ]));
      Check('  ptr 整体仍升序', PtrIsSorted(PlainPool, i),
        '第一个乱序位置 ' + IntToStr(i));
      Detached := VerifyChains(PlainPool.Mem, PlainPool.Lst);
      try
        Check('  副本 B 的引用链也通过 VerifyChains', Detached.Count = 0, Detached.Text);
      finally
        Detached.Free;
      end;
      Check('  副本 B 的 elements\2.HTM = 纯 [...] 形态',
        StrOfBytes(LoadBytes(WorkPlainEl + '2.HTM')) = BodyToElementHtml(Q_PLAIN_EXPECT),
        Vis(StrOfBytes(LoadBytes(WorkPlainEl + '2.HTM'))));

      { ---------------------------------------------- 11. 第二次 Cloze }
      Head('11. 第二次 Cloze（父正文已有挖空标记，且没有空槽 -> 扩展元素表）');
      coll.Free;
      coll := TSMCollection.Create(WorkRoot);
      Plain := StripTags(BodyOfSlot(2));
      selStart := Pos('third', Plain) - 1;
      selEnd := selStart + Length('third');
      Check('  ''third'' 在挖空后的正文里仍能找到', selStart >= 0,
        IntToStr(selStart));
      selSel.StartOffset := selStart;
      selSel.EndOffset := selEnd;
      selSel.Word := 'third';
      got := ClozeElement(coll, 2, selSel, res);
      Check('  第二次 ClozeElement 返回 True', got, res.Message);
      Check('  新槽位 = 4（没有空槽，追加一行）', res.NewSlot = 4,
        IntToStr(res.NewSlot));
      Info := LoadBytes(WorkInfo + 'ElementInfo.dat');
      Conts := LoadBytes(WorkInfo + 'contents.dat');
      LoadPool(WorkRoot, Pool);
      Check('  ElementInfo.dat 扩到 4 条记录',
        Length(Info) = 4 * SM_ELEMENT_SIZE,
        IntToStr(Length(Info) div SM_ELEMENT_SIZE));
      Check('  contents.dat 扩到 4 行', Length(Conts) = 4 * SM_CONTENT_SIZE);
      Rec3 := Copy(Info, 3 * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      Check('  slot4 也是 Item，ordinal = 3.0',
        (Rec3[EI_TYPE] = SM_TYPE_ITEM) and
        (Abs(DecodeOrdinal(Rec6(Rec3, EI_ORDINAL)) - 3.0) < 1e-12),
        Format('type=%d ord=%.10g',
          [Rec3[EI_TYPE], DecodeOrdinal(Rec6(Rec3, EI_ORDINAL))]));
      Check('  第二次的标题仍是纯文本（不继承正文里的 <SPAN>）',
        (res.TitleText = 'AAA first paragraph BBB [.] paragraph CCC [.] paragraph') and
        (Pos('<', res.TitleText) = 0),
        res.TitleText);
      Body2 := BodyOfSlot(2);
      Check('  父正文里现在有两处 cloze 标记',
        (Pos('[.]', Body2) = 0) and
        (Pos('<SPAN class=cloze>[...]</SPAN>', Body2) > 0) and
        (Pos('third paragraph', Body2) = 0),
        Vis(Copy(Body2, 1, 200)));
      Detail := TStringList.Create;
      try
        Check('  两次 Cloze 后 VerifyContents 仍通过', VerifyContents(Conts, Detail),
          Detail.Text);
      finally
        Detail.Free;
      end;
      Detached := VerifyChains(Pool.Mem, Pool.Lst);
      try
        Check('  两次 Cloze 后 VerifyChains 仍通过', Detached.Count = 0, Detached.Text);
      finally
        Detached.Free;
      end;
      Check('  row2.DescendantCount = 2', ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC) = 2,
        IntToStr(ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_DESC)));
      Check('  两次 Cloze 后 row2 的直接子元素个数 = 2',
        ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_CHILD_COUNT) = 2,
        IntToStr(ReadU16(Conts, 1 * SM_CONTENT_SIZE + CT_CHILD_COUNT)));
      Check('  row4 的直接子元素个数 = 0',
        ReadU16(Conts, 3 * SM_CONTENT_SIZE + CT_CHILD_COUNT) = 0,
        IntToStr(ReadU16(Conts, 3 * SM_CONTENT_SIZE + CT_CHILD_COUNT)));

      { ---------------------------------------------- 12. 失败路径 }
      Head('12. 失败路径：应该返回 False 且一个字节都不写');
      BaseInfo := LoadBytes(WorkInfo + 'ElementInfo.dat');
      BaseCont := LoadBytes(WorkInfo + 'contents.dat');
      BaseComp := LoadBytes(WorkInfo + 'compon.dat');
      BaseRtx := LoadBytes(WorkReg + 'Text.rtx');
      BaseMem := LoadBytes(WorkReg + 'Text.mem');
      BaseLst := LoadBytes(WorkReg + 'Text.lst');
      BasePtr := LoadBytes(WorkReg + 'Text.ptr');
      BaseHtm2 := LoadBytes(WorkEl + '2.HTM');

      selSel.StartOffset := 0;
      selSel.EndOffset := 9999;
      selSel.Word := '';
      got := ClozeElement(coll, 2, selSel, res);
      Check('区间超出正文长度 -> False', (not got) and (not res.Ok), res.Message);
      Check('  错误信息说明了长度', Pos('past the end', res.Message) > 0, res.Message);

      selSel.StartOffset := WORD_START;
      selSel.EndOffset := WORD_END;
      selSel.Word := 'not-this-word';
      got := ClozeElement(coll, 2, selSel, res);
      Check('选中文本与正文不符 -> False', not got, res.Message);
      Check('  错误信息说明了不匹配', Pos('does not match', res.Message) > 0,
        res.Message);

      selSel.StartOffset := 5;
      selSel.EndOffset := 5;
      selSel.Word := '';
      got := ClozeElement(coll, 2, selSel, res);
      Check('EndOffset <= StartOffset -> False', not got, res.Message);

      selSel.StartOffset := 1;
      selSel.EndOffset := 4;
      got := ClozeElement(coll, 99, selSel, res);
      Check('父槽位越界 -> False', not got, res.Message);

      Check('四类非法调用之后 ElementInfo.dat / contents.dat / compon.dat 逐字节没变',
        BytesSame(LoadBytes(WorkInfo + 'ElementInfo.dat'), BaseInfo) and
        BytesSame(LoadBytes(WorkInfo + 'contents.dat'), BaseCont) and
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
        Check('  失败调用后没有残留 tmp / bak', i = 0,
          'found=' + IntToStr(i) + ' ' + Detached.Text);
      finally
        Detached.Free;
      end;

      { ---------------------------------------------- 13. python 交叉验证 }
      Head('13. python 交叉验证（smwrite.py / sm_textreg.py / sm_component.py）');
      CrossPy := WorkRoot + PathDelim + 'crosscheck.py';
      SaveBytes(CrossPy, BytesOfStr(
        'import sys'#10 +
        'sys.path.insert(0, r''' + TOOLS_DIR + ''')'#10 +
        'import smwrite as W, sm_textreg as T, sm_component as C'#10 +
        'c = r''' + WorkRoot + ''''#10 +
        'P = W.paths(c)'#10 +
        'els = W.parse_elements(W.load(P[''info'']))'#10 +
        'rows = W.parse_contents(W.load(P[''cont'']))'#10 +
        'rtx = W.load(P[''rtx'']); mem = W.load(P[''mem''])'#10 +
        'lst = W.load(P[''lst'']); ptr = W.load(P[''ptr'']); comp = W.load(P[''comp''])'#10 +
        'groups = {g[''pos'']: g for g in W.component_blocks(comp)}'#10 +
        'def grp(slot):'#10 +
        '    return groups[els[slot - 1][''compon_pos'']]'#10 +
        'def rids(slot):'#10 +
        '    return [x[''registry_id''] for x in grp(slot)[''components'']'#10 +
        '            if x[''type_header''] == 0x1C0D]'#10 +
        'def body(slot):'#10 +
        '    return T.member_text(mem, rtx, rids(slot)[0])'#10 +
        'def answer(slot):'#10 +
        '    return T.member_text(mem, rtx, rids(slot)[1])'#10 +
        'def title(slot):'#10 +
        '    return T.member_text(mem, rtx, els[slot - 1][''title_id''])'#10 +
        'print(''== python 看到的副本 A =='')'#10 +
        'print(''elements: %d'' % len(els))'#10 +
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
        '           T.member_text(mem, rtx, m[''member''])[:90]))'#10 +
        'print(''verify(mem, lst) -> %s'' % (T.verify(mem, lst) or ''OK''))'#10 +
        'print(''ptr order = %s'' %'#10 +
        '      [__import__(''struct'').unpack_from(''<i'', ptr, i)[0]'#10 +
        '       for i in range(0, len(ptr), 4)])'#10 +
        'g3 = grp(3)'#10 +
        'print(''slot3 group: n=%d slot=%d skip=%d'' % (g3[''count''], g3[''slot''], g3[''skip'']))'#10 +
        'for k, cp in enumerate(g3[''components'']):'#10 +
        '    import struct as _s'#10 +
        '    print(''  comp%d geo=%d/%d/%d/%d displayAt=%d rid=%d'' %'#10 +
        '          (k, _s.unpack_from(''<h'', cp[''raw''], 3)[0],'#10 +
        '           _s.unpack_from(''<h'', cp[''raw''], 5)[0],'#10 +
        '           _s.unpack_from(''<h'', cp[''raw''], 7)[0],'#10 +
        '           _s.unpack_from(''<h'', cp[''raw''], 9)[0],'#10 +
        '           cp[''raw''][11], cp[''registry_id'']))'#10 +
        'print(''slot2 body = %r'' % body(2))'#10 +
        'print(''slot3 body = %r'' % body(3))'#10 +
        'print(''slot3 answer = %r'' % answer(3))'#10 +
        'print(''slot3 title = %r'' % title(3))'#10 +
        'ok1 = els[2][''element_type''] == 1'#10 +
        'ok2 = (g3[''count''] == 2 and g3[''components''][0][''registry_id''] == rids(3)[0]'#10 +
        '       and g3[''components''][1][''registry_id''] == rids(3)[1])'#10 +
        'ok3 = (b''<SPAN class=cloze>[...]</SPAN>'' in body(2)'#10 +
        '       and b''<SPAN class=cloze>[...]</SPAN>'' in body(3))'#10 +
        'ok4 = (b''<SPAN class=clozed>second</SPAN>'' in answer(3))'#10 +
        'ok5 = title(3) == b''AAA first paragraph BBB [.] paragraph CCC third paragraph'''#10 +
        'ok6 = (rows[1][''first''] == 3 and rows[1][''kids''] == 2'#10 +
        '       and rows[2][''parent''] == 2 and rows[3][''parent''] == 2'#10 +
        '       and rows[0][''kids''] == 3)'#10 +
        'ok7 = not T.verify(mem, lst)'#10 +
        'print(''PYCHECK: %s (item=%s comps=%s markup=%s answer=%s title=%s tree=%s chains=%s)'' %'#10 +
        '      (''OK'' if (ok1 and ok2 and ok3 and ok4 and ok5 and ok6 and ok7) else ''FAIL'','#10 +
        '       ok1, ok2, ok3, ok4, ok5, ok6, ok7))'#10 +
        'print(''PYCHECK-CLOZE-Q: %r'' % body(2))'#10));
      ret := RunCapture('python', ['-X', 'utf8', Acp(CrossPy)], pyOut, pyOk);
      LogRaw('  --- python crosscheck.py（原样，UTF-8） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('python crosscheck.py 退出码 0', pyOk and (ret = 0), IntToStr(ret));
      Check('python 确认 Item / 双组件 / 标记 / 标题 / 树 / 引用链',
        Pos('PYCHECK: OK', pyOut) > 0);
      if Pos('PYCHECK: OK', pyOut) = 0 then
        allPy := False;

      pyCode :=
        'import sys;sys.path.insert(0,r''' + Acp(TOOLS_DIR) + ''');' +
        'import smwrite as W,sm_textreg as T;' +
        'c=r''' + WorkRoot + ''';P=W.paths(c);' +
        'els=W.parse_elements(W.load(P[''info'']));' +
        'rtx=W.load(P[''rtx'']);mem=W.load(P[''mem'']);lst=W.load(P[''lst'']);' +
        'comp=W.load(P[''comp'']);' +
        'gp={g[''pos'']:g for g in W.component_blocks(comp)};' +
        'rids=lambda s:[x[''registry_id''] for x in gp[els[s-1][''compon_pos'']][''components''] ' +
        'if x[''type_header'']==0x1C0D];' +
        'body=lambda s:T.member_text(mem,rtx,rids(s)[0]);' +
        'ans=lambda s:T.member_text(mem,rtx,rids(s)[1]);' +
        'f=(els[2][''element_type'']==1 and len(rids(3))==2);' +
        'm=(b''<SPAN class=cloze>[...]</SPAN>'' in body(2));' +
        'a=(b''<SPAN class=clozed>second</SPAN>'' in ans(3));' +
        'k=(not T.verify(mem,lst));' +
        'print(''PYCHECK2: %s (item=%s markup=%s answer=%s chains=%s)''%(' +
        '''OK'' if (f and m and a and k) else ''FAIL'',f,m,a,k))';
      ret := RunCapture('python', ['-X', 'utf8', '-c', pyCode], pyOut, pyOk);
      LogRaw('  --- python -c 关键事实核对（原样，UTF-8） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('python -c 退出码 0', pyOk and (ret = 0), IntToStr(ret));
      Check('python -c 确认 item/markup/answer/chains', Pos('PYCHECK2: OK', pyOut) > 0);
      if Pos('PYCHECK2: OK', pyOut) = 0 then
        allPy := False;

      ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_nav.py',
        Acp(WorkRoot), 'tree'], pyOut, pyOk);
      LogRaw('  --- python sm_nav.py <副本 A> tree（原样） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('sm_nav.py tree 退出码 0', pyOk and (ret = 0), IntToStr(ret));

      ret := RunCapture('python', ['-X', 'utf8', Acp(TOOLS_DIR) + '\sm_nav.py',
        Acp(WorkRoot), 'children', '4'], pyOut, pyOk);
      LogRaw('  --- python sm_nav.py <副本 A> children 4（元素 4 = slot2） ---'#13#10);
      LogRaw(pyOut);
      if (Length(pyOut) > 0) and (pyOut[Length(pyOut)] <> #10) then
        LogRaw(#13#10);
      LogRaw('  --- end ---'#13#10);
      Check('sm_nav.py children 4 退出码 0', pyOk and (ret = 0), IntToStr(ret));

      { ---------------------------------------------- 14. 结论 }
      Head('14. 结论');
      Out(Format('  checks=%d failed=%d', [CheckCount, FailCount]));
      if (FailCount = 0) and allPy then
        Out('  RESULT: PASS')
      else
        Out('  RESULT: FAIL');
      Out('  报告：' + ExtractFileName(LogPath) + '（本程序所在目录，UTF-8）');
      Out('  副本 A（默认语义）：' + WorkRoot);
      Out('  副本 B（EXTEST 形态）：' + WorkPlain);
      Out('  路径清单：' + ExtractFileName(WorkPathFile));
    finally
      coll.Free;
    end;
  finally
    LogStream.Free;
  end;

  WriteLn('checks=', CheckCount, ' failed=', FailCount, ' report=', LogPath);
  if FailCount = 0 then
    Halt(0)
  else
    Halt(1);
end.
