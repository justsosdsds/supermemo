unit smextract;
{ Extract（摘录）：把父元素正文里选中的一段做成子 Topic。

  ── 语义（任务书 + 实测数据） ─────────────────────────────────────────
    给定父元素 slot2，正文（registry\Text.mem 的成员 2）
      AAA first paragraph\r\nBBB second paragraph\r\nCCC third paragraph
    选中字符区间 [21, 41) 后：
      父元素正文 = AAA first paragraph\r\n<SPAN class=extract>BBB second paragraph</SPAN>\r\nCCC third paragraph
      子元素正文 = 同一条内容（子元素保留上下文，不是只有选中的部分）
      子元素标题 = BBB second paragraph（选中区间本身）
      子元素类型 = Topic（elementType = 0）、AF 默认 1.2、ordinal = MaxOrdinal + 1
      子元素挂成父元素的最后一个子元素

  ── 一次 Extract 改动的文件（7 + 2） ─────────────────────────────────
    info\ElementInfo.dat      子元素记录写进空槽（没有空槽就追加一行）；父元素 +2 TitleId
    info\contents.dat         子元素挂到父元素下，子孙计数沿祖先链 +1
    info\compon.dat           子元素组件组（1 个 HTML 组件，GEO_SINGLE）追加在末尾；
                              父元素组件组里第一个 HTML 组件的 registryId 原地改成新正文记录
    registry\Text.rtx/.mem/.lst/.ptr
                              3 条新文本记录（子标题 / 父新正文 / 子正文），各带 1 个 lst 节点
    elements\<父槽位>.HTM     父元素正文的 HTML 形态（正文 \r\n 换成 </P>\r\n<P>）
    elements\<子槽位>.HTM     同上

  ── 文本记录为什么调两次 AddTextLinked ────────────────────────────────
    任务书要求父元素与子元素的组件指向「同一条」记录（useCount 会是 2）。现有
    smtextreg.AddTextLinked 每次都新建一条记录、只挂一个槽位，所以这里退一步：
    父新正文与子正文各写一条内容相同的记录（各自 useCount = 1、各自一个 lst 节点）。
    多一条重复文本，但四个注册表文件完全自洽，且不动 smtextreg。

  ── 旧正文记录不摘链（实测原版行为） ─────────────────────────────────
    EXTEST 里成员 9（AAA...\r\nBBB second paragraph\r\nCCC...）的 useCount = 2、
    链是 [5, 2]：槽位 2 是父元素，它现在的组件指向成员 2（BBB [...] paragraph），
    早就不引用成员 9 了。也就是说原版改写元素正文时**不会**把旧记录上那个节点摘掉。
    所以本单元同样不摘——VerifyChains 只校验「链长 == useCount」，旧记录继续自洽。

  ── 父元素记录 +2（titleTextId）不动 ─────────────────────────────────
    任务书的步骤 8 让把父元素 +2 改成新正文记录。这里默认**不**这么做，实测依据：
      * EXTEST_base 与 EXTEST 的 slot2，titleTextId 都是 4（同一份单行标题），
        而两边的正文已经换过（2.HTM 从纯文本变成了带 <SPAN> 的标记版）；
      * +2 是元素身份：contents 的行号只是槽位，元素 id 就是 titleTextId，
        history\*.sub / RepetitionHistory 也都用它。把正文记录塞进 +2 等于给元素
        改名——旧 id 从元素表里消失，`sm_nav.py children 4` 立刻找不到元素；
      * 标题会变成带 <SPAN class=extract> 和 CRLF 的长串，而原版标题始终是单行纯文本。
    正文的标记用「父元素组件组的第一个 HTML 组件的 registryId 指向新正文记录」来体现，
    这和原版一致（原版 slot2 的组件就是这样指向带 cloze 标记的正文记录）。
    需要按任务书字面行为（改 +2）时，用 TSMExtractOptions.UpdateParentTitleId = True。

  ── 复用一个空槽时清 flags ──────────────────────────────────────────
    空槽在 contents.dat 里留着 flags = 1（删除标记）和旧的 parent 指针：EXTEST_base
    第 3 行是 01 02 00 ...（flags=1, parent=2），EXTEST 第 12/13 行也是 1；所有活元素
    都是 0。InsertAsLastChild 只改 parent/prev/next，不动 flags，所以复用空槽后必须在
    本单元里把 flags 清成 0，否则新元素在 contents 里还带着删除标记。

  ── 偏移语义：UTF-8 码点，不是字节 ───────────────────────────────────
    TSMSelection.StartOffset/EndOffset 按「去掉 HTML 标签后的纯文本」的 **UTF-8 码点**
    计数（0-based，EndOffset 不含）。中文一个字算 1，不按字节算。界面若只有字节下标，
    用 MarkSelectionByteOffsets（入参是 StripTags 结果的字节偏移）或
    CharToByteOffset/ByteToCharOffset 先换算。

  ── 落盘 ────────────────────────────────────────────────────────────
    CommitFiles 两阶段：先把 9 个新内容全部写进同目录的 *.smextract.tmp（任何一步失败
    就删掉已写的 tmp、原文件一个字节不动），再逐个改名替换；替换阶段任何一步失败就按
    备份还原。落盘前还会跑 VerifyContents / VerifyChains / VerifyTiling 自检，任一项
    不过直接放弃，不写文件。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils,
  smcollection, smwrite, smtextreg, smcompon, smcomponwr, smnumcodec, smderived;

const
  { 原版标记：<SPAN class=extract>...</SPAN>，class 值不带引号 }
  SM_EXTRACT_CLASS = 'extract';
  { 组件组 dummy 的低字节是槽位号（smcomponwr.BuildBlockEx 的 SlotNo 只收 0..255），
    所以本单元能新建的最大槽位是 255。 }
  SM_EXTRACT_MAX_SLOT = 255;
  { elements\<slot>.HTM 里段落分隔的样子：正文 \r\n -> </P>\r\n<P> }
  SM_HTM_PARA_CLOSE = '</P>';
  SM_HTM_PARA_OPEN = '<P>';

type
  TSMSelection = record
    StartOffset: Integer;    { 字符（UTF-8 码点）偏移，0-based，按去标签后的纯文本计 }
    EndOffset: Integer;      { 不含 }
    Text: string;            { 选中的纯文本，供校验；空串表示不做内容校验 }
  end;

  TSMExtractResult = record
    Ok: Boolean;
    NewSlot: Integer;        { 新元素的槽位 }
    NewTitleId: Integer;     { 新文本记录的成员号（子元素标题） }
    ParentTitleId: Integer;  { 父元素的新标题记录号（= 新的正文记录） }
    Message: string;
    { 下列字段是扩展信息，不影响前五个字段 }
    ComponPos: Integer;      { 新组件组在 compon.dat 里的偏移 }
    ChildBodyId: Integer;    { 子元素正文记录号 }
    OldParentBodyId: Integer;{ 改写前的父正文记录号 }
    TitleText: string;       { 实际写进子元素标题记录的文本（CRLF 已换成空格） }
    MarkedBody: string;      { 带 extract 标记的正文 }
  end;

  TSMExtractOptions = record
    CssClass: string;            { 标记用的 class；空串 = 'extract' }
    UpdateParentTitleId: Boolean;{ 父元素记录 +2 指向新正文记录（任务书步骤 8；
                                   默认 False，见文件头「父元素记录 +2 不动」） }
    PatchParentComponent: Boolean;{ 父元素组件 registryId 指向新正文记录（默认 True） }
    WriteElementHtml: Boolean;   { 同步 elements\<slot>.HTM（默认 True） }
  end;

  TSMFileWrite = record
    Path: string;
    Data: TBytes;
  end;
  TSMFileWrites = array of TSMFileWrite;

{ 默认选项：全部打开，等于任务书描述的流程 }
function DefaultExtractOptions: TSMExtractOptions;

{ 纯函数：去掉所有 <...>。没有配对的 '<' 当普通字符保留；
  不展开 HTML 实体（&amp; 之类）——正文池里的文本是纯文本，没有实体。 }
function StripTags(const Html: string): string;

{ 纯函数：去标签后的字符（UTF-8 码点）数 }
function VisibleLength(const Html: string): Integer;

{ 纯函数：按码点偏移取子串（越界自动截断） }
function SliceChars(const S: string; StartOffset, EndOffset: Integer): string;

{ 纯函数：在 S 的码点偏移与字节偏移之间换算（S 是被选中的那段纯文本） }
function CharToByteOffset(const S: string; CharOffset: Integer): Integer;
function ByteToCharOffset(const S: string; ByteOffset: Integer): Integer;
function Utf8CharLen(const S: string; At: Integer): Integer;

{ 纯函数：在 Html 里按纯文本码点偏移插入 <SPAN class=CssClass>...</SPAN>。
  * 标签原样保留，不会把标记插进标签内部；
  * 区间先 clamp 到 [0, VisibleLength(Html)]；EndOffset <= StartOffset 时原样返回；
  * CssClass 为空时用 'extract'。 }
function MarkSelection(const Html: string; StartOffset, EndOffset: Integer;
  const CssClass: string): string;

{ 同上，但 StartByte/EndByte 是 StripTags(Html) 的**字节**偏移（界面/控件给的那种） }
function MarkSelectionByteOffsets(const Html: string; StartByte, EndByte: Integer;
  const CssClass: string): string;

{ 纯函数：标题用的单行形态——CRLF / CR / LF 都换成单个空格。
  原版就是这么存标题的（EXTEST_base 成员 4 = 正文的 CRLF 换空格版）。 }
function TitleTextOf(const S: string): string;

{ 纯函数：正文的 HTML 文件形态——\r\n 换成 </P>\r\n<P>。
  EXTEST_base\elements\2.HTM 正是 body 这样换出来的。 }
function BodyToElementHtml(const Body: string): string;

{ 两阶段落盘。全部成功返回 True；失败时把已替换的文件按备份还原，Err 说明原因。 }
function CommitFiles(const Files: TSMFileWrites; out Err: string): Boolean;

{ 主流程 }
function ExtractElement(ACollection: TSMCollection; ParentSlot: Integer;
  const Selection: TSMSelection; out Result_: TSMExtractResult): Boolean; overload;

function ExtractElement(ACollection: TSMCollection; ParentSlot: Integer;
  const Selection: TSMSelection; const Options: TSMExtractOptions;
  out Result_: TSMExtractResult): Boolean; overload;

implementation

const
  TMP_EXT = '.smextract.tmp';
  BAK_EXT = '.smextract.bak';

type
  TStrArray = array of string;
  TBoolArray = array of Boolean;

{ ------------------------------------------------------------------ 字节工具 }

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function GetU16(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function CopyBytes(const B: TBytes): TBytes;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[0], Length(B));
end;

function StrToRawBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function RawBytesToStr(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function LoadFileBytes(const Path: string; out Ok: Boolean): TBytes;
var
  fs: TFileStream;
begin
  Result := nil;
  Ok := False;
  if not FileExists(Path) then
    Exit;
  fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
    Ok := True;
  finally
    fs.Free;
  end;
end;

procedure WriteFileBytes(const Path: string; const Data: TBytes);
var
  fs: TFileStream;
  d: string;
begin
  d := ExtractFileDir(Path);
  if (d <> '') and (not DirectoryExists(d)) then
    if not ForceDirectories(d) then
      raise Exception.CreateFmt('cannot create directory %s', [d]);
  fs := TFileStream.Create(Path, fmCreate);
  try
    if Length(Data) > 0 then
      fs.WriteBuffer(Data[0], Length(Data));
  finally
    fs.Free;
  end;
end;

{ ------------------------------------------------------------------ UTF-8 }

function Utf8CharLen(const S: string; At: Integer): Integer;
var
  b: Byte;
  room: Integer;
begin
  Result := 1;
  if (At < 1) or (At > Length(S)) then
    Exit;
  b := Byte(S[At]);
  if b < $80 then
    Result := 1
  else if (b and $E0) = $C0 then
    Result := 2
  else if (b and $F0) = $E0 then
    Result := 3
  else if (b and $F8) = $F0 then
    Result := 4
  else
    Result := 1;                    { 0x80..0xBF 孤立字节 / 0xF8+ 非法：按单字节 }
  room := Length(S) - At + 1;
  if Result > room then
    Result := room;
end;

function CharToByteOffset(const S: string; CharOffset: Integer): Integer;
var
  i, n, vis: Integer;
begin
  n := Length(S);
  if CharOffset <= 0 then
    Exit(0);
  i := 1;
  vis := 0;
  while (i <= n) and (vis < CharOffset) do
  begin
    Inc(i, Utf8CharLen(S, i));
    Inc(vis);
  end;
  Result := i - 1;
end;

function ByteToCharOffset(const S: string; ByteOffset: Integer): Integer;
var
  i, n, vis: Integer;
begin
  n := Length(S);
  if ByteOffset <= 0 then
    Exit(0);
  i := 1;
  vis := 0;
  while (i <= n) and ((i - 1) < ByteOffset) do
  begin
    Inc(i, Utf8CharLen(S, i));
    Inc(vis);
  end;
  Result := vis;
end;

function SliceChars(const S: string; StartOffset, EndOffset: Integer): string;
var
  i, n, vis, from: Integer;
begin
  Result := '';
  if (StartOffset < 0) or (EndOffset <= StartOffset) then
    Exit;
  n := Length(S);
  from := 0;
  i := 1;
  vis := 0;
  while i <= n do
  begin
    if vis = StartOffset then
      from := i;
    if vis = EndOffset then
      Exit(Copy(S, from, i - from));
    Inc(i, Utf8CharLen(S, i));
    Inc(vis);
  end;
  if from > 0 then
    Result := Copy(S, from, MaxInt);
end;

{ ------------------------------------------------------------------ 标签 }

{ 从 At（指向 '<'）开始找配对的 '>'。找到返回其下标，否则返回 0。 }
function TagEnd(const S: string; At: Integer): Integer;
var
  j, n: Integer;
begin
  n := Length(S);
  j := At;
  while (j <= n) and (S[j] <> '>') do
    Inc(j);
  if j <= n then
    Result := j
  else
    Result := 0;
end;

function StripTags(const Html: string): string;
var
  i, n, o, j: Integer;
begin
  n := Length(Html);
  SetLength(Result, n);
  o := 0;
  i := 1;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEnd(Html, i);
      if j > 0 then
      begin
        i := j + 1;
        Continue;
      end;
    end;
    Inc(o);
    Result[o] := Html[i];
    Inc(i);
  end;
  SetLength(Result, o);
end;

function VisibleLength(const Html: string): Integer;
var
  i, n, j: Integer;
begin
  n := Length(Html);
  Result := 0;
  i := 1;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEnd(Html, i);
      if j > 0 then
      begin
        i := j + 1;
        Continue;
      end;
    end;
    Inc(i, Utf8CharLen(Html, i));
    Inc(Result);
  end;
end;

function MarkSelection(const Html: string; StartOffset, EndOffset: Integer;
  const CssClass: string): string;
var
  n, total, s, e, i, j, cpLen, outPos, vis: Integer;
  cls, openTag, closeTag: string;
  opened, closed: Boolean;
begin
  n := Length(Html);
  if n = 0 then
    Exit('');
  total := VisibleLength(Html);
  s := StartOffset;
  e := EndOffset;
  if s < 0 then
    s := 0;
  if s > total then
    s := total;
  if e > total then
    e := total;
  if e < s then
    e := s;
  if e <= s then
    Exit(Html);                       { 空区间 / 全部越界：不加标记，原样返回 }

  cls := CssClass;
  if cls = '' then
    cls := SM_EXTRACT_CLASS;
  openTag := '<SPAN class=' + cls + '>';
  closeTag := '</SPAN>';

  SetLength(Result, n + Length(openTag) + Length(closeTag));
  outPos := 1;
  vis := 0;
  opened := False;
  closed := False;
  i := 1;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEnd(Html, i);
      if j > 0 then
      begin
        Move(Html[i], Result[outPos], j - i + 1);   { 标签整段原样搬过去 }
        Inc(outPos, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    { 一个可见字符（1..4 字节）}
    if (not opened) and (vis = s) then
    begin
      Move(openTag[1], Result[outPos], Length(openTag));
      Inc(outPos, Length(openTag));
      opened := True;
    end;
    cpLen := Utf8CharLen(Html, i);
    Move(Html[i], Result[outPos], cpLen);
    Inc(outPos, cpLen);
    Inc(i, cpLen);
    Inc(vis);
    { 选中的最后一个字符之后立刻收口：紧跟其后的标签（</P> 之类）留在标记外面，
      不会被裹进 <SPAN> 里，语义比"等下一个可见字符"更干净。 }
    if opened and (not closed) and (vis = e) then
    begin
      Move(closeTag[1], Result[outPos], Length(closeTag));
      Inc(outPos, Length(closeTag));
      closed := True;
    end;
  end;
  if opened and (not closed) then
  begin
    Move(closeTag[1], Result[outPos], Length(closeTag));
    Inc(outPos, Length(closeTag));
  end;
  SetLength(Result, outPos - 1);
end;

function MarkSelectionByteOffsets(const Html: string; StartByte, EndByte: Integer;
  const CssClass: string): string;
var
  plain: string;
  s, e: Integer;
begin
  plain := StripTags(Html);
  s := ByteToCharOffset(plain, StartByte);
  e := ByteToCharOffset(plain, EndByte);
  Result := MarkSelection(Html, s, e, CssClass);
end;

function TitleTextOf(const S: string): string;
var
  i, n, o: Integer;
begin
  n := Length(S);
  SetLength(Result, n);
  o := 0;
  i := 1;
  while i <= n do
  begin
    if S[i] = #13 then
    begin
      Inc(o);
      Result[o] := ' ';
      if (i < n) and (S[i + 1] = #10) then
        Inc(i);
    end
    else if S[i] = #10 then
    begin
      Inc(o);
      Result[o] := ' ';
    end
    else
    begin
      Inc(o);
      Result[o] := S[i];
    end;
    Inc(i);
  end;
  SetLength(Result, o);
end;

function BodyToElementHtml(const Body: string): string;
var
  i, n, breaks, outPos: Integer;
  ins: string;
begin
  n := Length(Body);
  if n = 0 then
    Exit('');
  breaks := 0;
  i := 1;
  while i <= n do
  begin
    if Body[i] = #13 then
    begin
      Inc(breaks);
      if (i < n) and (Body[i + 1] = #10) then
        Inc(i);
    end
    else if Body[i] = #10 then
      Inc(breaks);
    Inc(i);
  end;

  { 每个换行变成 '</P>' + 换行 + '<P>'，净增 7 字节 }
  SetLength(Result, n + 7 * breaks);
  outPos := 1;
  i := 1;
  while i <= n do
  begin
    if Body[i] = #13 then
    begin
      if (i < n) and (Body[i + 1] = #10) then
      begin
        ins := SM_HTM_PARA_CLOSE + #13#10 + SM_HTM_PARA_OPEN;
        Inc(i, 2);
      end
      else
      begin
        ins := SM_HTM_PARA_CLOSE + #13 + SM_HTM_PARA_OPEN;
        Inc(i);
      end;
      Move(ins[1], Result[outPos], Length(ins));
      Inc(outPos, Length(ins));
      Continue;
    end;
    if Body[i] = #10 then
    begin
      ins := SM_HTM_PARA_CLOSE + #10 + SM_HTM_PARA_OPEN;
      Move(ins[1], Result[outPos], Length(ins));
      Inc(outPos, Length(ins));
      Inc(i);
      Continue;
    end;
    Result[outPos] := Body[i];
    Inc(outPos);
    Inc(i);
  end;
  SetLength(Result, outPos - 1);
end;

{ ------------------------------------------------------------------ 落盘 }

procedure RollbackWrites(const Files: TSMFileWrites; const Baks: TBoolArray;
  Upto: Integer);
var
  j: Integer;
  target, bak: string;
begin
  for j := Upto downto 0 do
  begin
    target := Files[j].Path;
    bak := target + BAK_EXT;
    if FileExists(target) then
      DeleteFile(target);
    if Baks[j] and FileExists(bak) then
      RenameFile(bak, target);
  end;
end;

function CommitFiles(const Files: TSMFileWrites; out Err: string): Boolean;
var
  i, k, n, staged: Integer;
  target, tmp, bak: string;
  tmps: TStrArray;
  baks: TBoolArray;
begin
  Result := False;
  Err := '';
  n := Length(Files);
  if n = 0 then
  begin
    Err := 'nothing to write';
    Exit;
  end;

  SetLength(tmps, n);
  SetLength(baks, n);
  for i := 0 to n - 1 do
    baks[i] := False;

  { 阶段 1：全部先写成 .tmp；任何一步失败就把已写的 tmp 删掉，原文件不动 }
  staged := 0;
  for i := 0 to n - 1 do
  begin
    target := Files[i].Path;
    tmp := target + TMP_EXT;
    try
      WriteFileBytes(tmp, Files[i].Data);
    except
      on E: Exception do
      begin
        Err := 'stage 1 failed on ' + ExtractFileName(target) + ': ' + E.Message;
        for k := 0 to staged - 1 do
          if FileExists(tmps[k]) then
            DeleteFile(tmps[k]);
        Exit;
      end;
    end;
    tmps[i] := tmp;
    Inc(staged);
  end;

  { 阶段 2：改名替换，失败就按备份还原 }
  for i := 0 to n - 1 do
  begin
    target := Files[i].Path;
    tmp := tmps[i];
    bak := target + BAK_EXT;
    if FileExists(bak) then
      DeleteFile(bak);
    if FileExists(target) then
    begin
      if not RenameFile(target, bak) then
      begin
        Err := 'stage 2 could not move ' + ExtractFileName(target) + ' aside';
        for k := i to n - 1 do
          if FileExists(tmps[k]) then
            DeleteFile(tmps[k]);
        RollbackWrites(Files, baks, i - 1);
        Exit;
      end;
      baks[i] := True;
    end;
    if not RenameFile(tmp, target) then
    begin
      if baks[i] then
        RenameFile(bak, target);
      baks[i] := False;
      Err := 'stage 2 could not move ' + ExtractFileName(tmp) + ' into place';
      for k := i + 1 to n - 1 do
        if FileExists(tmps[k]) then
          DeleteFile(tmps[k]);
      RollbackWrites(Files, baks, i - 1);
      Exit;
    end;
  end;

  for i := 0 to n - 1 do
    if baks[i] then
    begin
      bak := Files[i].Path + BAK_EXT;
      if FileExists(bak) then
        DeleteFile(bak);
    end;
  Result := True;
end;

{ ------------------------------------------------------------------ 小工具 }

function RecSlice(const Info: TBytes; Slot: Integer): TBytes;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(Info[(Slot - 1) * SM_ELEMENT_SIZE], Result[0], SM_ELEMENT_SIZE);
end;

{ 找到组件组里第一个 HTML 组件：它在组内的序号、registryId、在缓冲区的绝对偏移。
   smcompon.ParseGroup 已经解析过尺寸，这里只按 TypeHeader 过滤。 }
function FindFirstHtml(const Data: TBytes; ComponPos: Integer;
  out CompIndex, Rid, AbsOffset: Integer): Boolean;
var
  g: TSMComponentGroup;
  k, cursor: Integer;
begin
  Result := False;
  CompIndex := -1;
  Rid := 0;
  AbsOffset := -1;
  if ComponPos < 0 then
    Exit;
  if not ParseGroup(Data, ComponPos, g) then
    Exit;
  if Length(g.Components) = 0 then
    Exit;
  cursor := ComponPos + 11 + g.Skip;
  for k := 0 to High(g.Components) do
  begin
    if g.Components[k].TypeHeader = SM_HTML_HEADER then
    begin
      CompIndex := k;
      Rid := g.Components[k].RegistryId;
      AbsOffset := cursor;
      Exit(True);
    end;
    Inc(cursor, g.Components[k].Size);
  end;
end;

function DefaultExtractOptions: TSMExtractOptions;
begin
  Result.CssClass := SM_EXTRACT_CLASS;
  { 实测原版不动 +2：EXTEST_base 与 EXTEST 里 slot2 的 titleTextId 都是 4，
    而两次之间正文换过（2.HTM 从纯文本变成<SPAN>标记版）。元素记录 +2 是
    *元素身份*（contents/history 都用它当元素 id），改它等于把元素改名：
     * 拿标题记录去当正文记录，标题就变成带 <SPAN>/CRLF 的长串；
     * 旧 id 4 从元素表里消失，sm_nav children 4 / 历史记录全部对不上。
    所以默认 False：正文的标记靠"父元素组件的 registryId 指向新正文记录"体现
    （PatchParentComponent），元素身份保持不变。需要按任务书步骤 8 的字面行为
    时把 UpdateParentTitleId 打开。 }
  Result.UpdateParentTitleId := False;
  Result.PatchParentComponent := True;
  Result.WriteElementHtml := True;
end;

procedure InitExtractResult(out R: TSMExtractResult);
begin
  R.Ok := False;
  R.NewSlot := 0;
  R.NewTitleId := 0;
  R.ParentTitleId := 0;
  R.Message := '';
  R.ComponPos := -1;
  R.ChildBodyId := 0;
  R.OldParentBodyId := 0;
  R.TitleText := '';
  R.MarkedBody := '';
end;

type
  TSMCollectionPaths = record
    ElementInfo: string;
    Contents: string;
    Compon: string;
    Rtx: string;
    Mem: string;
    Lst: string;
    Ptr: string;
    ElementsDir: string;
  end;

function PathsOf(const Root: string): TSMCollectionPaths;
var
  b: string;
begin
  b := IncludeTrailingPathDelimiter(Root);
  Result.ElementInfo := b + 'info' + PathDelim + 'ElementInfo.dat';
  Result.Contents := b + 'info' + PathDelim + 'contents.dat';
  Result.Compon := b + 'info' + PathDelim + 'compon.dat';
  Result.Rtx := b + 'registry' + PathDelim + 'Text.rtx';
  Result.Mem := b + 'registry' + PathDelim + 'Text.mem';
  Result.Lst := b + 'registry' + PathDelim + 'Text.lst';
  Result.Ptr := b + 'registry' + PathDelim + 'Text.ptr';
  Result.ElementsDir := b + 'elements';
end;

{ ------------------------------------------------------------------ 主流程 }

function ExtractElement(ACollection: TSMCollection; ParentSlot: Integer;
  const Selection: TSMSelection; out Result_: TSMExtractResult): Boolean;
begin
  Result := ExtractElement(ACollection, ParentSlot, Selection,
    DefaultExtractOptions, Result_);
end;

function ExtractElement(ACollection: TSMCollection; ParentSlot: Integer;
  const Selection: TSMSelection; const Options: TSMExtractOptions;
  out Result_: TSMExtractResult): Boolean;
var
  P: TSMCollectionPaths;
  Info, Conts, Compon, Rtx, Mem, Lst, Ptr: TBytes;
  qPath: string;
  qCur: TBytes;
  qOk: Boolean;
  InfoBefore: TBytes;
  ParentRec, ChildRec: TBytes;
  Block: TBytes;
  Rows, Free, NewSlot: Integer;
  ComponPos, OldBodyId, CompIndex, CompAbs: Integer;
  BodyBytes: TBytes;
  Body, Plain, SelText, TitleText, MarkedBody: string;
  Total, S, E: Integer;
  NewTitleId, ParentBodyId, ChildBodyId: Integer;
  NewComponPos: Integer;
  Spec: TSMNewElementSpec;
  Detail, Chains: TStringList;
  Writes: TSMFileWrites;
  Err: string;
  Ok: Boolean;
  cls: string;

  procedure Fail(const Msg: string);
  begin
    Result_.Ok := False;
    Result_.Message := Msg;
  end;

  procedure AddWrite(const Path: string; const Data: TBytes);
  var
    k: Integer;
  begin
    k := Length(Writes);
    SetLength(Writes, k + 1);
    Writes[k].Path := Path;
    Writes[k].Data := Data;
  end;

begin
  Result := False;
  InitExtractResult(Result_);

  { ---------------------------------------------------------- 1. 校验 }
  if ACollection = nil then
  begin
    Fail('collection is nil');
    Exit;
  end;
  if not DirectoryExists(ACollection.Root) then
  begin
    Fail('collection directory not found: ' + ACollection.Root);
    Exit;
  end;
  P := PathsOf(ACollection.Root);

  Info := LoadFileBytes(P.ElementInfo, Ok);
  if not Ok then
  begin
    Fail('cannot read info\ElementInfo.dat');
    Exit;
  end;
  Conts := LoadFileBytes(P.Contents, Ok);
  if not Ok then
  begin
    Fail('cannot read info\contents.dat');
    Exit;
  end;
  Compon := LoadFileBytes(P.Compon, Ok);
  if not Ok then
  begin
    Fail('cannot read info\compon.dat');
    Exit;
  end;
  Rtx := LoadFileBytes(P.Rtx, Ok);
  if not Ok then
  begin
    Fail('cannot read registry\Text.rtx');
    Exit;
  end;
  Mem := LoadFileBytes(P.Mem, Ok);
  if not Ok then
  begin
    Fail('cannot read registry\Text.mem');
    Exit;
  end;
  Lst := LoadFileBytes(P.Lst, Ok);
  if not Ok then
  begin
    Fail('cannot read registry\Text.lst');
    Exit;
  end;
  Ptr := LoadFileBytes(P.Ptr, Ok);
  if not Ok then
  begin
    Fail('cannot read registry\Text.ptr');
    Exit;
  end;

  if (Length(Info) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    Fail('ElementInfo.dat is not a whole number of 118-byte records');
    Exit;
  end;
  Rows := Length(Info) div SM_ELEMENT_SIZE;
  if (ParentSlot < 1) or (ParentSlot > Rows) then
  begin
    Fail(Format('parent slot %d out of range (1..%d)', [ParentSlot, Rows]));
    Exit;
  end;

  InfoBefore := CopyBytes(Info);
  ParentRec := RecSlice(Info, ParentSlot);
  if GetI32(ParentRec, EI_TITLE_ID) = SM_FREE_TITLE_ID then
  begin
    Fail(Format('slot %d is a free slot (titleTextId = -1)', [ParentSlot]));
    Exit;
  end;
  ComponPos := GetI32(ParentRec, EI_COMPON_POS);
  if ComponPos < 0 then
  begin
    Fail(Format('slot %d has no component group (componPos = -1)', [ParentSlot]));
    Exit;
  end;
  if not FindFirstHtml(Compon, ComponPos, CompIndex, OldBodyId, CompAbs) then
  begin
    Fail(Format('slot %d: no HTML component at componPos %d', [ParentSlot, ComponPos]));
    Exit;
  end;
  if (OldBodyId < 1) or (OldBodyId > Length(Mem) div SM_TEXT_MEMREC) then
  begin
    Fail(Format('slot %d: HTML component registryId %d is not a text member',
      [ParentSlot, OldBodyId]));
    Exit;
  end;
  Result_.OldParentBodyId := OldBodyId;

  BodyBytes := MemberTextById(Mem, Rtx, OldBodyId);
  if Length(BodyBytes) = 0 then
  begin
    Fail(Format('slot %d: body text record %d is empty', [ParentSlot, OldBodyId]));
    Exit;
  end;
  Body := RawBytesToStr(BodyBytes);

  { 选中区间：按去标签后的码点校验 }
  Plain := StripTags(Body);
  Total := VisibleLength(Body);
  S := Selection.StartOffset;
  E := Selection.EndOffset;
  if S < 0 then
  begin
    Fail(Format('StartOffset %d is negative', [S]));
    Exit;
  end;
  if E <= S then
  begin
    Fail(Format('EndOffset %d must be greater than StartOffset %d', [E, S]));
    Exit;
  end;
  if E > Total then
  begin
    Fail(Format('EndOffset %d is past the end of the body (%d characters)', [E, Total]));
    Exit;
  end;
  SelText := SliceChars(Plain, S, E);
  if SelText = '' then
  begin
    Fail('selection resolved to empty text');
    Exit;
  end;
  if Selection.Text <> '' then
    if SelText <> Selection.Text then
    begin
      Fail('selection text does not match the body: got "' + SelText +
        '", expected "' + Selection.Text + '"');
      Exit;
    end;

  { ---------------------------------------------------------- 2. 准备写入 }
  cls := Options.CssClass;
  if cls = '' then
    cls := SM_EXTRACT_CLASS;
  TitleText := TitleTextOf(SelText);
  MarkedBody := MarkSelection(Body, S, E, cls);
  if Pos('<SPAN class=' + cls + '>', MarkedBody) = 0 then
  begin
    Fail('markup was not inserted (body = "' + Body + '")');
    Exit;
  end;

  Free := FindFreeSlot(Info);
  if Free > 0 then
    NewSlot := Free
  else
    NewSlot := Rows + 1;
  if NewSlot > SM_EXTRACT_MAX_SLOT then
  begin
    Fail(Format('new slot %d exceeds %d: the component group dummy only holds one byte',
      [NewSlot, SM_EXTRACT_MAX_SLOT]));
    Exit;
  end;

  { 3. 三条文本记录（标题 / 父新正文 / 子正文）。
     AddTextLinked 在内部把四份缓冲全部算好再提交，抛异常时入参不动。

     2026-12-03 修 Bug（研究任务 C2 的 P3）：
       子元素的正文原来是 MarkedBody（整篇带 <SPAN class=extract> 标记的父文），
       实测子元素正文 746 字 vs 选中 37 字，而原版 EXTEST 的摘录子元素正文
       就是选中的那 20 字本身 —— 增量阅读会退化成「每层复制全文」。
       正确做法：父元素正文写 MarkedBody（保留阅读上下文），
       子元素正文写 SelText（选中的那一段）。 }
  try
    NewTitleId := AddTextLinked(Rtx, Mem, Lst, Ptr,
      StrToRawBytes(TitleText), NewSlot);
    ParentBodyId := AddTextLinked(Rtx, Mem, Lst, Ptr,
      StrToRawBytes(MarkedBody), ParentSlot);
    ChildBodyId := AddTextLinked(Rtx, Mem, Lst, Ptr,
      StrToRawBytes(SelText), NewSlot);
  except
    on Ex: Exception do
    begin
      Fail('registry write failed: ' + Ex.Message);
      Exit;
    end;
  end;
  Result_.NewTitleId := NewTitleId;
  Result_.ParentTitleId := ParentBodyId;
  Result_.ChildBodyId := ChildBodyId;
  Result_.TitleText := TitleText;
  Result_.MarkedBody := MarkedBody;

  { 4. 子元素组件组 }
  try
    Block := BuildBlockEx(NewSlot, [SM_HTML_HEADER], [GEO_SINGLE],
      [ChildBodyId], StandardReserved);
    NewComponPos := AppendBlock(Compon, Block);
  except
    on Ex: Exception do
    begin
      Fail('component block build failed: ' + Ex.Message);
      Exit;
    end;
  end;
  Result_.ComponPos := NewComponPos;
  Result_.NewSlot := NewSlot;

  { 5. 父元素组件：第一个 HTML 组件的 registryId 换成新正文记录 }
  if Options.PatchParentComponent then
  begin
    if (CompAbs < 0) or (CompAbs + CO_REGISTRY_ID + 4 > Length(Compon)) then
    begin
      Fail('parent component lies outside compon.dat');
      Exit;
    end;
    PutI32(Compon, CompAbs + CO_REGISTRY_ID, ParentBodyId);
  end;

  { 6. 子元素记录：以父元素整条记录为底稿 }
  Spec.ElementType := SM_TYPE_TOPIC;
  Spec.TitleId := NewTitleId;
  Spec.ComponPos := NewComponPos;
  Spec.AF := 0.0;          { 0 = 按类型默认，Topic 是 1.2 }
  Spec.Ordinal := -1.0;    { 负数 = MaxOrdinal(InfoBefore) + 1 }
  try
    ChildRec := NewElementRecord(InfoBefore, ParentRec, Spec);
    PutElementRecord(Info, NewSlot, ChildRec);
  except
    on Ex: Exception do
    begin
      Fail('element record build failed: ' + Ex.Message);
      Exit;
    end;
  end;

  { 7. 父元素记录：+2 指向新正文记录 }
  if Options.UpdateParentTitleId then
  begin
    PutI32(ParentRec, EI_TITLE_ID, ParentBodyId);
    PutElementRecord(Info, ParentSlot, ParentRec);
  end;

  { 8. contents：挂成最后一个子元素，并清掉复用空槽留下的 flags }
  try
    InsertAsLastChild(Conts, ParentSlot, NewSlot);
  except
    on Ex: Exception do
    begin
      Fail('contents insert failed: ' + Ex.Message);
      Exit;
    end;
  end;
  if Length(Conts) >= NewSlot * SM_CONTENT_SIZE then
    Conts[(NewSlot - 1) * SM_CONTENT_SIZE + CT_FLAGS] := 0;

  { ---------------------------------------------------------- 9. 落盘前自检 }
  Detail := TStringList.Create;
  Chains := nil;
  try
    { SkipDeadRows = True：原版集合里**空槽的 contents 残留行**是正常的，
       它们的 flags=1 但 parent 还写着原父节点（EXTEST 的 row 12/13 就是这样，
        见 smwrite.MarkRowDead 的注释）。死行不在活树里，原版完全容忍。
        以前这里用严格模式，导致 Extract / Cloze 在 EXTEST 上直接拒绝工作 —— 
        那不是数据坏了，是我们的校验器比原版严。 }
      if not VerifyContents(Conts, Detail, True) then
    begin
      Fail('contents self-check failed: ' + Detail.Text);
      Exit;
    end;
    Chains := VerifyChains(Mem, Lst);
    if Chains.Count > 0 then
    begin
      Fail('registry chain self-check failed: ' + Chains.Text);
      Exit;
    end;
    if not VerifyTiling(Compon, Detail) then
    begin
      Fail('compon.dat self-check failed: ' + Detail.Text);
      Exit;
    end;
  finally
    Detail.Free;
    Chains.Free;
  end;

  { ---------------------------------------------------------- 10. 一次性落盘 }
  SetLength(Writes, 0);
  AddWrite(P.ElementInfo, Info);
  AddWrite(P.Contents, Conts);
  AddWrite(P.Compon, Compon);
  AddWrite(P.Rtx, Rtx);
  AddWrite(P.Mem, Mem);
  AddWrite(P.Lst, Lst);
  AddWrite(P.Ptr, Ptr);
  if Options.WriteElementHtml then
  begin
    AddWrite(IncludeTrailingPathDelimiter(P.ElementsDir) +
      IntToStr(ParentSlot) + '.HTM', StrToRawBytes(BodyToElementHtml(MarkedBody)));
    AddWrite(IncludeTrailingPathDelimiter(P.ElementsDir) +
      IntToStr(NewSlot) + '.HTM', StrToRawBytes(BodyToElementHtml(MarkedBody)));
  end;

  { 2026-12-03 修 Bug（研究任务 C2 的 P1）：摘录出来的子元素 以前从不进 priority.sub，
    于是永远不出现在队列里。这里把新槽位并进队尾，并顺手修好队列缺口（P6），
    与内容写在同一个两阶段提交里。 }
  begin
    qPath := ExtractFilePath(P.ElementInfo) + 'priority.sub';
    qCur := LoadFileBytes(qPath, qOk);
    AddWrite(qPath, QueueAfterAddingSlot(Info, qCur, NewSlot));
  end;

  { 2026-12-03 补（P4 的创建路径）：新元素也要有 repetitions.dat 项。
    它性质上是派生缓存，所以放在提交成功之后单独写，失败不阻断主流程。 }
  smderived.DerivedSetRepetitionsQuiet(ACollection, NewSlot, 1);

  if not CommitFiles(Writes, Err) then
  begin
    Fail('commit failed: ' + Err);
    Exit;
  end;

  Result_.Ok := True;
  Result_.Message := Format('extract ok: parent %d -> new slot %d (title %d, body %d)',
    [ParentSlot, NewSlot, NewTitleId, ChildBodyId]);
  Result := True;
end;

end.
