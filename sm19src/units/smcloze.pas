unit smcloze;
{ Cloze（挖空）：把父元素正文里选中的词变成挖空标记，并做成子 Item。

  ── 一次 Cloze 的结果（任务书语义） ───────────────────────────────
    父元素正文  AAA first paragraph\r\nBBB <SPAN class=cloze>[...]</SPAN> paragraph\r\nCCC third paragraph
    子元素      elementType = 1（Item），AF = 3.92，ordinal = MaxOrdinal + 1
    子元素标题  单行形态，挖空词是 [.]
    子 Q 正文   多行形态，挖空词是 <SPAN class=cloze>[...]</SPAN>
    子 A 正文   多行形态，真实词包成 <SPAN class=clozed>second</SPAN>（注意带 d）
    组件组      两个 HTML：GEO_CLOZE_Q = 100/57/9701/7848 displayAt=255
                              GEO_CLOZE_A = 100/7961/4989/1495 displayAt=223
    父元素组件  组里第一个 HTML 组件的 registryId 改成父新正文记录（不动 +2）

  ── 四条新文本记录（都是 useCount=1、各挂一个 lst 节点） ────────────
    标题  -> 新槽位      正文里没有任何标签
    Q 正文 -> 新槽位
    A 正文 -> 新槽位
    父正文 -> 父槽位（内容与 Q 正文相同，但为了各自 useCount=1 / 一个链节点，
                       照 smextract 的做法写两条内容相同的记录，不改 smtextreg）

  ── 两套标记形态，默认按任务书 ──────────────────────────────────────
    任务书要求正文记录里带 <SPAN class=cloze>；而 C:\supermemo\systems\EXTEST
    里原版写进 registry 的是**纯** "[...]"（没有 SPAN），SPAN 只出现在
    elements\<slot>.HTM 里。两者都能被读侧解析；差别在 Text.ptr 的排序键：
      - 纯 [...] ：排序键 ... \r\nBBB \xFF ...  >  ... \r\nBBB second ...
                    => 挖空文本排在原文之后（与 EXTEST 的 ptr 实测一致）
      - 带 SPAN   ：排序键 ... \r\nBBB <SPAN ...  因为 '<'(0x3C) < 's'(0x73)
                    => 挖空文本会排到原文**之前**，与 "挖空排在原文之后" 相反
    所以 TSMClozeOptions.MarkWithSpan 默认 True（任务书语义），测试里两套都跑，
    开关一翻就是 EXTEST 实测形态。纯函数签名按任务书固定（带 SPAN 版），
    另给出带 WithSpan 参数的 *Ex 版本，供选项和交叉验证使用。

  ── 答案区正文形态 ─────────────────────────────────────────────────
    任务书：完整正文 + <SPAN class=clozed>second</SPAN>（默认）
    EXTEST 实测：comp1 的 registryId 指向成员 8，内容就是 "second" 一个词
    TSMClozeOptions.AnswerBodyFromKeyword 开关切换。

  ── 偏移语义 ────────────────────────────────────────────────────────
    按「去掉 HTML 标签后的纯文本」的 UTF-8 **码点**计数（0-based，End 不含），
    与 smextract.TSMSelection 完全一致；字节下标用
    smextract.MarkSelectionByteOffsets / CharToByteOffset 先换算。

  ── 复用空槽 ────────────────────────────────────────────────────────
    空槽在 contents.dat 里留着 flags = 1（删除标记），InsertAsLastChild 不动
    flags，所以复用后必须在本单元里清成 0（与 smextract 相同的坑）。

  ── 落盘 ────────────────────────────────────────────────────────────
    复用 smextract.CommitFiles：两阶段（先写 *.smcloze.tmp 再改名），失败回滚。
    落盘前跑 VerifyContents / VerifyChains / VerifyTiling 自检，任一不过直接放弃。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils,
  smcollection, smwrite, smtextreg, smcompon, smcomponwr, smnumcodec, smextract, smderived;

const
  { 原版标记：class 值不带引号。问题区/父元素是 cloze，答案区是 clozed（带 d）。 }
  SM_CLOZE_Q_CLASS = 'cloze';
  SM_CLOZE_A_CLASS = 'clozed';
  { 多行正文里的挖空占位；单行标题里换成 [.] }
  SM_CLOZE_DELETION = '[...]';
  SM_CLOZE_TITLE_DELETION = '[.]';
  { Item 的默认 A-Factor。注意：浮点常量默认是 Single，必须显式 Double。 }
  SM_CLOZE_AF: Double = 3.92;
  { 组件组 dummy 的低字节是槽位号（BuildBlockEx 的 SlotNo 只收 0..255） }
  SM_CLOZE_MAX_SLOT = 255;
  { contents 行内偏移（37 字节/行）。前 23 字节 smwrite 已经维护，这里只补
    +25 那个 Word：**直接子元素个数**：
      EXTEST_base：root=1（1 个子）、其余 0
      EXTEST     ：root=2、row2=4、row7=4，无子元素的行一律 0
    原版 Contents 树用这个数决定给不给节点画展开框：不维护它，新子元素在原版
    里根本看不到（实测：主题节点没有 + 号；补上之后两棵子树都能展开、能点开）。 }
  CT_CHILD_COUNT = 25;

type
  TSMClozeSelection = record
    StartOffset: Integer;   { 字符（UTF-8 码点）偏移，0-based，按去标签后的纯文本计 }
    EndOffset: Integer;     { 不含 }
    Word: string;           { 被挖空的词，供校验；空串表示不做内容校验 }
  end;

  TSMClozeResult = record
    Ok: Boolean;
    NewSlot: Integer;
    TitleId: Integer;       { 子元素标题记录号 }
    QuestionBodyId: Integer;
    AnswerBodyId: Integer;
    ParentBodyId: Integer;
    ComponPos: Integer;
    Message: string;
    { 以下为扩展信息，不影响上面八个字段 }
    OldParentBodyId: Integer; { 改写前的父正文记录号 }
    TitleText: string;        { 实际写进标题记录的文本 }
    QuestionText: string;     { 实际写进 Q 正文记录的文本 }
    AnswerText: string;       { 实际写进 A 正文记录的文本 }
  end;

  TSMClozeOptions = record
    { True（默认，任务书语义）= 正文里写 <SPAN class=cloze>[...]</SPAN>；
      False = 只写 [...]（C:\supermemo\systems\EXTEST 里原版 registry 的实测形态） }
    MarkWithSpan: Boolean;
    { True = 答案区正文只有那个词（EXTEST 实测：成员 8 = 'second'）；
      False（默认，任务书语义）= 完整正文 + <SPAN class=clozed>word</SPAN> }
    AnswerBodyFromKeyword: Boolean;
    { 同步写 elements\<slot>.HTM（父元素 = Q 形态，子元素 = A 形态） }
    WriteElementHtml: Boolean;
    { 维护 contents 行 +25 的「直接子元素个数」（默认 True）。
      smwrite.InsertAsLastChild 不动这个字段，而原版 Contents 树用它决定
      是否给节点画展开框；不写它，新子元素在原版里看不到（实测）。 }
    MaintainChildCount: Boolean;
  end;

{ 默认选项 = 任务书语义 }
function DefaultClozeOptions: TSMClozeOptions;

{ 纯函数：把正文里 [StartOffset, EndOffset) 这段可见字符替换成
  <SPAN class=cloze>[...]</SPAN>，返回问题区正文。
  * 不把标记插进标签内部（按可见字符边界切）；
  * 区间 clamp 到 [0, VisibleLength(Html)]；EndOffset <= StartOffset 时原样返回；
  * 区段内部原有的标签（例如上一次挖空留下的 <SPAN>）随被删字符一起消失。 }
function MarkClozeQuestion(const Html: string; StartOffset, EndOffset: Integer): string;

{ 同上，但用 <SPAN class=clozed> 包住**原来的词**，返回答案区正文。 }
function MarkClozeAnswer(const Html: string; StartOffset, EndOffset: Integer): string;

{ 纯函数：单行标题形态——先把挖空词换成 [...]（不带 SPAN），再折成一行，
  最后把 [...] 收成 [.]。与 EXTEST 成员 7 的形态一致。 }
function ClozeTitleText(const Html: string; StartOffset, EndOffset: Integer): string;

{ 带开关的版本：WithSpan = False 时问题区只写纯 [...]；
  答案区的 WithSpan = False 表示「答案只有词本身」（EXTEST 实测形态）。 }
function MarkClozeQuestionEx(const Html: string; StartOffset, EndOffset: Integer;
  WithSpan: Boolean): string;
function MarkClozeAnswerEx(const Html: string; StartOffset, EndOffset: Integer;
  WithSpan: Boolean): string;

{ 主流程（默认选项） }
function ClozeElement(ACollection: TSMCollection;
  ParentSlot: Integer; const Sel: TSMClozeSelection;
  out Res: TSMClozeResult): Boolean; overload;

function ClozeElement(ACollection: TSMCollection;
  ParentSlot: Integer; const Sel: TSMClozeSelection;
  const Options: TSMClozeOptions;
  out Res: TSMClozeResult): Boolean; overload;

implementation

{ 落盘复用 smextract.CommitFiles：两阶段写盘用的是它自己的
  *.smextract.tmp / *.smextract.bak 后缀（失败回滚逻辑也一并复用）。 }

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

function CopyBytes(const B: TBytes): TBytes;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[0], Length(B));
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

{ 纯 ASCII 字符串替换（只用于把 [...] 收成 [.]，避免依赖 StrUtils） }
function ReplaceAll(const S, Find, Replace: string): string;
var
  p: Integer;
begin
  Result := S;
  if Find = '' then
    Exit;
  p := Pos(Find, Result);
  while p > 0 do
  begin
    Result := Copy(Result, 1, p - 1) + Replace +
      Copy(Result, p + Length(Find), MaxInt);
    p := Pos(Find, Result, p + Length(Replace));
  end;
end;

{ ------------------------------------------------------------------ 纯函数 }

{ 按「可见字符」数出区间两端的**字节**位置。
  CutA = 第 StartOffset 个可见字符的起始字节（1-based，找不到则 Length+1）
  CutB = 第 EndOffset 个可见字符之后的那个字节（即 CutB 起是后缀） }
procedure ClozeCutPoints(const Html: string; StartOffset, EndOffset: Integer;
  out CutA, CutB: Integer);
var
  i, n, j, vis, cpLen: Integer;
begin
  n := Length(Html);
  CutA := n + 1;
  CutB := n + 1;
  i := 1;
  vis := 0;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      { 标签整段跳过：TagEnd 语义与 smextract.StripTags / VisibleLength 一致 }
      j := i;
      while (j <= n) and (Html[j] <> '>') do
        Inc(j);
      if j <= n then
      begin
        i := j + 1;
        Continue;
      end;
    end;
    if vis = StartOffset then
      CutA := i;
    cpLen := smextract.Utf8CharLen(Html, i);
    { 最后一个被删字符之后立刻收口：紧跟其后的结构标签（</P> 之类）留在标记外面，
      与 smextract.MarkSelection 的语义一致，正文不会因为挖空丢掉段落标签。 }
    if vis = EndOffset - 1 then
    begin
      CutB := i + cpLen;
      Break;
    end;
    Inc(i, cpLen);
    Inc(vis);
  end;
end;

{ 把区间 clamp 成合法值；返回 False 表示「空区间 / 全越界」，调用方原样返回 }
function ClozeClampRange(const Html: string; var S, E: Integer): Boolean;
var
  total: Integer;
begin
  total := VisibleLength(Html);
  if S < 0 then
    S := 0;
  if S > total then
    S := total;
  if E > total then
    E := total;
  if E < S then
    E := S;
  Result := (Length(Html) > 0) and (E > S);
end;

function MarkClozeQuestionEx(const Html: string; StartOffset, EndOffset: Integer;
  WithSpan: Boolean): string;
var
  s, e, CutA, CutB: Integer;
  mark: string;
begin
  if Length(Html) = 0 then
    Exit('');
  s := StartOffset;
  e := EndOffset;
  if not ClozeClampRange(Html, s, e) then
    Exit(Html);
  ClozeCutPoints(Html, s, e, CutA, CutB);
  if WithSpan then
    mark := '<SPAN class=' + SM_CLOZE_Q_CLASS + '>' + SM_CLOZE_DELETION + '</SPAN>'
  else
    mark := SM_CLOZE_DELETION;
  Result := Copy(Html, 1, CutA - 1) + mark + Copy(Html, CutB, MaxInt);
end;

function MarkClozeAnswerEx(const Html: string; StartOffset, EndOffset: Integer;
  WithSpan: Boolean): string;
var
  s, e, CutA, CutB: Integer;
  word, mark: string;
begin
  if Length(Html) = 0 then
    Exit('');
  s := StartOffset;
  e := EndOffset;
  if not ClozeClampRange(Html, s, e) then
    Exit(Html);
  { 真实词永远从去标签后的纯文本取，不从带标记的正文里猜 }
  word := SliceChars(StripTags(Html), s, e);
  if not WithSpan then
    Exit(word);                      { EXTEST 实测形态：答案区只有词本身 }
  ClozeCutPoints(Html, s, e, CutA, CutB);
  mark := '<SPAN class=' + SM_CLOZE_A_CLASS + '>' + word + '</SPAN>';
  Result := Copy(Html, 1, CutA - 1) + mark + Copy(Html, CutB, MaxInt);
end;

function MarkClozeQuestion(const Html: string; StartOffset, EndOffset: Integer): string;
begin
  Result := MarkClozeQuestionEx(Html, StartOffset, EndOffset, True);
end;

function MarkClozeAnswer(const Html: string; StartOffset, EndOffset: Integer): string;
begin
  Result := MarkClozeAnswerEx(Html, StartOffset, EndOffset, True);
end;

function ClozeTitleText(const Html: string; StartOffset, EndOffset: Integer): string;
var
  plain, raw, folded: string;
  s, e, total: Integer;
begin
  { 标题永远是**纯文本**：不继承正文里的任何标签（原版标题记录里从来只有 [.]
    和空格，见 EXTEST 成员 4 / 7 / 10 / 12），所以这里直接在去标签后的纯文本上
    用同一套码点偏移重建，再折成一行，最后把 [...] 收成 [.]。
    正文里已经存在的 [...] （上一次挖空留下的）也会一并收成 [.]，
    与 python 参考实现 single_line() 的行为一致。 }
  if Length(Html) = 0 then
    Exit('');
  plain := StripTags(Html);
  total := VisibleLength(plain);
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
    Exit(TitleTextOf(ReplaceAll(plain, SM_CLOZE_DELETION, SM_CLOZE_TITLE_DELETION)));
  raw := SliceChars(plain, 0, s) + SM_CLOZE_DELETION +
    SliceChars(plain, e, total);
  folded := TitleTextOf(raw);
  Result := ReplaceAll(folded, SM_CLOZE_DELETION, SM_CLOZE_TITLE_DELETION);
end;

{ ------------------------------------------------------------------ 小工具 }

function RecSlice(const Info: TBytes; Slot: Integer): TBytes;
begin
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(Info[(Slot - 1) * SM_ELEMENT_SIZE], Result[0], SM_ELEMENT_SIZE);
end;

{ 组件组里第一个 HTML 组件：组内序号、registryId、在缓冲区里的绝对偏移。 }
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

function DefaultClozeOptions: TSMClozeOptions;
begin
  Result.MarkWithSpan := True;            { 任务书语义 }
  { 2026-12-03 改默认（研究任务 C2 的 P11）：
    原来是 False = 「答案区 = 完整正文 + clozed 词」，
    实测原版 EXTEST 的 Item slot4/slot8 的答案区**只有那个词**（"second"）。
    完整正文进答案区等于背面泄题（复习时整段都能看到）。
    所以默认改成 True（只取关键词）；需要完整正文的调用方显式置 False。 }
  Result.AnswerBodyFromKeyword := True;
  Result.WriteElementHtml := True;
  { smwrite.InsertAsLastChild 现在已经自己维护 contents 行的 +25（直接子元素个数），
    这里必须关掉，否则会重复 +1。保留开关是为了兼容旧调用方。 }
  Result.MaintainChildCount := False;
end;

procedure InitClozeResult(out R: TSMClozeResult);
begin
  R.Ok := False;
  R.NewSlot := 0;
  R.TitleId := 0;
  R.QuestionBodyId := 0;
  R.AnswerBodyId := 0;
  R.ParentBodyId := 0;
  R.ComponPos := -1;
  R.Message := '';
  R.OldParentBodyId := 0;
  R.TitleText := '';
  R.QuestionText := '';
  R.AnswerText := '';
end;

{ ------------------------------------------------------------------ 主流程 }

function ClozeElement(ACollection: TSMCollection;
  ParentSlot: Integer; const Sel: TSMClozeSelection;
  out Res: TSMClozeResult): Boolean;
begin
  Result := ClozeElement(ACollection, ParentSlot, Sel, DefaultClozeOptions, Res);
end;

function ClozeElement(ACollection: TSMCollection;
  ParentSlot: Integer; const Sel: TSMClozeSelection;
  const Options: TSMClozeOptions;
  out Res: TSMClozeResult): Boolean;
var
  P: TSMCollectionPaths;
  Info, Conts, Compon, Rtx, Mem, Lst, Ptr: TBytes;
  qPath: string;
  qCur: TBytes;
  qOk: Boolean;
  InfoBefore: TBytes;
  ParentRec, ChildRec, Block: TBytes;
  Rows, Free, NewSlot: Integer;
  ComponPos, OldBodyId, CompIndex, CompAbs: Integer;
  BodyBytes: TBytes;
  Body, Plain, SelText, TitleText, QText, AText: string;
  Total, S, E: Integer;
  TitleId, QBodyId, ABodyId, ParentBodyId, NewComponPos: Integer;
  Spec: TSMNewElementSpec;
  Detail, Chains: TStringList;
  Writes: TSMFileWrites;
  Err: string;
  Ok: Boolean;

  procedure Fail(const Msg: string);
  begin
    Res.Ok := False;
    Res.Message := Msg;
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
  InitClozeResult(Res);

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
  Res.OldParentBodyId := OldBodyId;

  BodyBytes := MemberTextById(Mem, Rtx, OldBodyId);
  if Length(BodyBytes) = 0 then
  begin
    Fail(Format('slot %d: body text record %d is empty', [ParentSlot, OldBodyId]));
    Exit;
  end;
  Body := RawBytesToStr(BodyBytes);

  Plain := StripTags(Body);
  Total := VisibleLength(Body);
  S := Sel.StartOffset;
  E := Sel.EndOffset;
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
  if Sel.Word <> '' then
    if SelText <> Sel.Word then
    begin
      Fail('selection text does not match the body: got "' + SelText +
        '", expected "' + Sel.Word + '"');
      Exit;
    end;

  { ---------------------------------------------------------- 2. 三份文本 }
  TitleText := ClozeTitleText(Body, S, E);
  QText := MarkClozeQuestionEx(Body, S, E, Options.MarkWithSpan);
  { 答案区：MarkWithSpan 且不是「只要词」时 = 完整正文 + <SPAN class=clozed>word</SPAN>；
    否则只有那个词本身（EXTEST 里 comp1 的 registryId 指向的就是 'second'）。 }
  AText := MarkClozeAnswerEx(Body, S, E,
    Options.MarkWithSpan and (not Options.AnswerBodyFromKeyword));
  Res.TitleText := TitleText;
  Res.QuestionText := QText;
  Res.AnswerText := AText;
  if Pos(SM_CLOZE_DELETION, QText) = 0 then
  begin
    Fail('cloze marker was not inserted (body = "' + Body + '")');
    Exit;
  end;

  Free := FindFreeSlot(Info);
  if Free > 0 then
    NewSlot := Free
  else
    NewSlot := Rows + 1;
  if NewSlot > SM_CLOZE_MAX_SLOT then
  begin
    Fail(Format('new slot %d exceeds %d: the component group dummy only holds one byte',
      [NewSlot, SM_CLOZE_MAX_SLOT]));
    Exit;
  end;

  { ---------------------------------------------------------- 3. 四条文本记录 }
  try
    TitleId := AddTextLinked(Rtx, Mem, Lst, Ptr, StrToRawBytes(TitleText), NewSlot);
    QBodyId := AddTextLinked(Rtx, Mem, Lst, Ptr, StrToRawBytes(QText), NewSlot);
    ABodyId := AddTextLinked(Rtx, Mem, Lst, Ptr, StrToRawBytes(AText), NewSlot);
    ParentBodyId := AddTextLinked(Rtx, Mem, Lst, Ptr, StrToRawBytes(QText), ParentSlot);
  except
    on Ex: Exception do
    begin
      Fail('registry write failed: ' + Ex.Message);
      Exit;
    end;
  end;
  Res.TitleId := TitleId;
  Res.QuestionBodyId := QBodyId;
  Res.AnswerBodyId := ABodyId;
  Res.ParentBodyId := ParentBodyId;
  Res.NewSlot := NewSlot;

  { ---------------------------------------------------------- 4. 双 HTML 组件 }
  try
    Block := BuildBlockEx(NewSlot,
      [SM_HTML_HEADER, SM_HTML_HEADER],
      [GEO_CLOZE_Q, GEO_CLOZE_A],
      [QBodyId, ABodyId],
      StandardReserved);
    NewComponPos := AppendBlock(Compon, Block);
  except
    on Ex: Exception do
    begin
      Fail('component block build failed: ' + Ex.Message);
      Exit;
    end;
  end;
  Res.ComponPos := NewComponPos;

  { ---------------------------------------------------------- 5. 父元素组件 }
  { 只改第一个 HTML 组件的 registryId；元素记录 +2 是元素身份，不动。 }
  if (CompAbs < 0) or (CompAbs + CO_REGISTRY_ID + 4 > Length(Compon)) then
  begin
    Fail('parent component lies outside compon.dat');
    Exit;
  end;
  PutI32(Compon, CompAbs + CO_REGISTRY_ID, ParentBodyId);

  { ---------------------------------------------------------- 6. 子元素记录 }
  Spec.ElementType := SM_TYPE_ITEM;
  Spec.TitleId := TitleId;
  Spec.ComponPos := NewComponPos;
  Spec.AF := SM_CLOZE_AF;      { 3.92 }
  Spec.Ordinal := -1.0;        { 负数 = MaxOrdinal(InfoBefore) + 1 }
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

  { ---------------------------------------------------------- 7. contents }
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

  { contents 行 +25 = 直接子元素个数。smwrite.InsertAsLastChild 只维护
    First/Last/Prev/Next 和 DescendantCount，不碰这个字段；原版 Contents 树
    却用它决定是否画展开框（不写就看不到新子元素，见常量说明）。
    这里自己补：父行 +1，新行清 0（复用空槽时可能留着历史值）。 }
  if Options.MaintainChildCount then
  begin
    if Length(Conts) >= ParentSlot * SM_CONTENT_SIZE then
      PutU16(Conts, (ParentSlot - 1) * SM_CONTENT_SIZE + CT_CHILD_COUNT,
        GetU16(Conts, (ParentSlot - 1) * SM_CONTENT_SIZE + CT_CHILD_COUNT) + 1);
    if Length(Conts) >= NewSlot * SM_CONTENT_SIZE then
      PutU16(Conts, (NewSlot - 1) * SM_CONTENT_SIZE + CT_CHILD_COUNT, 0);
  end;

  { ---------------------------------------------------------- 8. 自检 }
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

  { ---------------------------------------------------------- 9. 一次性落盘 }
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
    { 父元素 .HTM 用问题区形态；子元素 .HTM 用答案区形态
      （EXTEST：2.HTM 带 cloze 标记，4.HTM 带 clozed 标记）。 }
    AddWrite(IncludeTrailingPathDelimiter(P.ElementsDir) +
      IntToStr(ParentSlot) + '.HTM', StrToRawBytes(BodyToElementHtml(QText)));
    AddWrite(IncludeTrailingPathDelimiter(P.ElementsDir) +
      IntToStr(NewSlot) + '.HTM', StrToRawBytes(BodyToElementHtml(AText)));
  end;

  { 2026-12-03 修 Bug（研究任务 C2 的 P1）：挖空出来的 Item 以前从不进 priority.sub，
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

  Res.Ok := True;
  Res.Message := Format('cloze ok: parent %d -> new item slot %d ' +
    '(title %d, q %d, a %d, parent body %d)',
    [ParentSlot, NewSlot, TitleId, QBodyId, ABodyId, ParentBodyId]);
  Result := True;
end;

end.
