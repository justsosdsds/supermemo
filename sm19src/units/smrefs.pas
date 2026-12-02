unit smrefs;

{ references（来源导航）子系统的读写与界面。

  格式依据（全部实测，见 R3_REFERENCES_FORMAT.md 与 work\r3c\evidence\）：
    registry/Reference.mem  30 字节/条（与 Text 族同一个 RegMemElem17）
        +0  i32 useCount
        +4  u8  linkType   = 0（Text 族是 3）
        +5  5B  reserved   = 0
        +10 i32 rtxOffset  （一基）
        +14 i32 rtxLength  （含 6 字节尾：00 + i32 成员号 + 01）
        +18 i32 lstRelated （Reference.lst 里的一基节点号；不是元素槽位）
        +22 i32 fileSlot
        +26 i32 unknown
    registry/Reference.rtx   <text> 00 <i32 成员号> 01
    registry/Reference.lst   8 字节/节点：(元素槽位, 下一节点)
    registry/Reference.ptr   4 字节/成员号，顺序 = 成员文本的排序键（同 Text.ptr）
    registry/reference.dat   32 字节/引用：
        +0 flags（观测恒 0）, +4 Title, +8 Author, +0xC Date, +0x10 Source,
        +0x14 E-mail, +0x18 Link, +0x1C Comment —— 每个是 Text 成员号，0 = 空
    info/ElementInfo.dat     118 字节/条：+2 titleTextId, +44 ReferenceNo

  本单元复核出的三处关键细节（与 R3 报告有出入，一律以证据为准）：

    1) 建引用时引用文本作为元素标题写进 Text 注册表，并且**注册两次**：
       Text.mem 的 useCount = 2，Text.lst 上挂两个**同槽位**节点，链 = [slot, slot]。
       证据：R3C_REF1 的 T18（use=2 lst=52；node52=(7,51) -> node51=(7,0)）。
       含义：一次是「元素标题」，一次是「引用记录 +4 字段注册的文本」。

    2) 删引用时 Reference.rtx 里该成员那段字节被填 0x02（空洞/墓碑填充，和
       smmedia.DeleteMedia、Text.rtx 是同一约定）；Reference.mem 的
       use/off/lst 清零、**rtxLength 保留**。
       证据：registry_Reference.mem rec2 = use 0 / off 0 / len 45 / lst 0，
       registry_Reference.rtx 尾部 45 字节全是 0x02。

    3) 删引用会改 Text.mem：标题文本 useCount 2->1，lstRelated 从长链挪到短链；
       Text.rtx / Text.lst / Text.ptr / reference.dat / 元素标题都不变。

  写入策略：
    * 全部改动先在内存里算完，再用 smextract.CommitFiles 两阶段落盘（.tmp -> rename）。
    * 只把**字节真的变了**的文件写下去（RefAddWrite 会比对旧内容），
      所以「删引用时 .lst / reference.dat 不变」在文件系统层面也成立（mtime 都不动）。
    * 复刻版**不复用**被释放的注册表成员（原版会复用被 tombstone 的成员，见证据里
      T15 先 use=0 后被新元素重新启用）；我们一律追加新成员，语义等价、
      只是成员号增长速度不同。

  自动化开关（只为验收存在，正常点菜单仍然弹真实窗口）：
    --auto-silent=1        不弹任何模态框，只写日志
    --auto-log=PATH        日志文件（默认 exe 目录下 sm19refs.log）
    --auto-reftext=TEXT    跳过「编辑引用」输入框，直接用 TEXT
    --auto-refyes=1        跳过删除确认框，直接 Yes
}

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, Dialogs, Clipbrd,
  smcollection, smtextreg, smextract;

const
  SM_REF_MEMREC = 30;             { Reference.mem / Text.mem 记录长度 }
  SM_REF_LSTREC = 8;              { .lst 节点长度 }
  SM_REF_PTRREC = 4;              { .ptr 条目长度 }
  SM_REF_DATREC = 32;             { reference.dat 每条引用长度 }
  SM_REF_ELEM_RECSIZE = 118;      { info\ElementInfo.dat 记录长度 }
  SM_REF_TRAIL = 6;               { rtx 尾部：NUL + i32 成员号 + 0x01 }
  SM_REF_FIELDS = 7;              { Title/Author/Date/Source/E-mail/Link/Comment }
  SM_REF_FILL = $02;              { 墓碑填充字节（通用约定） }
  SM_REF_LINKTYPE = 0;            { Reference.mem 的 linkType（Text 族是 3） }
  SM_TEXT_LINKTYPE = 3;           { Text 族的 linkType }
  SM_REF_OFF_TITLE = 4;           { reference.dat 里 Title 字段的偏移 }
  SM_REF_ELEM_TITLEID = 2;        { 元素记录 +2 }
  SM_REF_ELEM_REFNO = 44;         { 元素记录 +44 }

  SM_REF_LOG_NAME = 'sm19refs.log';

var
  { 七项字段的中文/英文标签（原版顺序，索引即 reference.dat 的字段下标） }
  SMRefLabels: array[0..SM_REF_FIELDS - 1] of string = (
    'Title', 'Author', 'Date', 'Source', 'E-mail', 'Link', 'Comment');

type
  TSMRefFields = array[0..SM_REF_FIELDS - 1] of string;

  { 一个集合里 references 要用的全部文件路径。 }
  TSMRefPathsRec = record
    ElementInfo: string;                                     { info\ElementInfo.dat }
    RefMem, RefRtx, RefLst, RefPtr, RefDat: string;          { registry\Reference.* + reference.dat }
    TxtMem, TxtRtx, TxtLst, TxtPtr: string;                  { registry\Text.* }
  end;

  { 读出来的一个元素的引用状态。 }
  TSMRefInfo = record
    Slot: Integer;
    TitleTextId: Integer;        { 元素记录 +2 }
    RefNo: Integer;              { 元素记录 +44；0 = 没有引用 }
    HasRef: Boolean;
    DatFlags: Integer;           { reference.dat 记录 +0 }
    FieldIds: array[0..SM_REF_FIELDS - 1] of Integer;
    FieldText: TSMRefFields;     { 每个字段的 Text 成员原文（未解析） }
    RawTitleText: string;        { FieldText[Title]，即 element 里的「活文本」 }
  end;

{ ---- 路径 / 选项 / 日志 ------------------------------------------------ }

function RefPaths(AColl: TSMCollection): TSMRefPathsRec;

{ 命令行选项（与 sm19.lpr 的 CmdOpt、smelwindedit 的 EdOpt 同款） }
function RefOpt(const AName, ADefault: string): string;
function RefSilent: Boolean;

procedure RefLog(const S: string);
function RefLogText: string;

{ ---- 七项字段的文本换算 ------------------------------------------------ }

{ 把七项拼成原版那句规范文本：单行，非空字段按
  "Title: xxx Author: yyy ..." 连接。空字段不出现。 }
function RefBuildText(const Fields: TSMRefFields): string;

{ 从规范文本（或用户在编辑框里敲的多行文本）里拆出七项。
  识别 "Label:" 前缀；第一个标签之前的文字算进 Title。
  一个标签都认不出来时整段进 Title、返回 False。 }
function RefParseText(const S: string; out Fields: TSMRefFields): Boolean;

{ 编辑框里的七行形态（"Title: ..." / "Author: ..." 各一行）。 }
function RefFieldsToMemo(const Fields: TSMRefFields): string;

{ ---- 读 ---------------------------------------------------------------- }

{ 读一个元素的引用状态。Result=False 表示「读不了」（错在 Msg）；
  Result=True 且 HasRef=False 表示「这个元素没有引用」（Msg 里有说明）。 }
function RefReadInfo(AColl: TSMCollection; Slot: Integer;
  out Info: TSMRefInfo; out Msg: string): Boolean;

{ MIShowReferencesClick：只读弹窗显示七项。 }
function RefShowReferences(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ ---- 写 ---------------------------------------------------------------- }

{ MIAddReferenceClick：给元素建一条引用。
  返回 True = 集合文件真的变了（调用方据此 RefreshAfterEdit）。 }
function RefAddReference(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ MILinkReferenceClick：把**已有**的 Reference 注册表成员挂到当前元素上。
  与 RefAddReference 的区别：不新建成员/文本，而是复用选中的成员：
    +44 := member、+2 := reference.dat[member].+4 (Title 文本)，
    Reference.lst 加一个 (slot, oldHead) 节点、useCount+1，
    Text 标题成员按原版规则给该槽位注册两次（两条 (slot,…) 节点）。 }
function RefLinkExisting(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ MIEditReferenceClick：改元素已有的引用（没有就等价于 Add）。
  原版两个怪癖照抄：Edit 会替换元素标题；二次 Edit 不动 Reference.rtx/.mem。 }
function RefEditReference(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ MIDeleteReferenceClick：删元素已挂的引用。 }
function RefDeleteReference(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 引用拼成 citation 文本（非空字段用 ". " 连接，缺字段就跳过）。 }
function RefCitationText(AColl: TSMCollection; Slot: Integer;
  out Citation: string; out Msg: string): Boolean;

{ MIShowCitationClick：把 citation 文本显示出来（只读窗口）。 }
function RefShowCitation(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ MICopyReferencesClick：把引用原文（reference.dat +4 指向的活文本）放进剪贴板。 }
function RefCopyToClipboard(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 自检：把「纯函数 + 字节编解码」的关键断言跑一遍，返回失败条数。 }
function RefSelfTest(out Report: TStringList): Integer;

implementation

type
  { 一次操作要用到的 10 份文件内容。 }
  TRefData = record
    P: TSMRefPathsRec;
    Info: TBytes;      { info\ElementInfo.dat }
    RefMem, RefRtx, RefLst, RefPtr, Dat: TBytes;
    TMem, TRtx, TLst, TPtr: TBytes;
  end;

var
  RefLogFile: TStringList = nil;
  RefLogPath: string = '';

{ ================================================================= 基础工具 }

function RefOpt(const AName, ADefault: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

function RefSilent: Boolean;
begin
  Result := RefOpt('auto-silent', '0') = '1';
end;

procedure RefLog(const S: string);
begin
  if RefLogFile = nil then
    RefLogFile := TStringList.Create;
  RefLogFile.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  if RefLogFile.Count > 4000 then
    RefLogFile.Delete(0);
  try
    if RefLogPath = '' then
    begin
      { 不跟 smelwindedit 抢同一个文件：它用 --auto-log=，这里用 --auto-reflog=，
        默认落在 exe 目录的 sm19refs.log。 }
      RefLogPath := RefOpt('auto-reflog', '');
      if RefLogPath = '' then
        RefLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
          SM_REF_LOG_NAME;
    end;
    RefLogFile.SaveToFile(RefLogPath);
  except
    { 日志写不了也不能影响功能 }
  end;
end;

function RefLogText: string;
begin
  if RefLogFile = nil then
    Result := ''
  else
    Result := RefLogFile.Text;
end;

{ handler 级日志：一行说清「哪个命令、哪个槽位、成没成、为什么」。
  测试脚本按 [命令名] 抓这一行。 }
procedure RefLogAction(const ACommand: string; Slot: Integer; AOk: Boolean;
  const AMsg: string);
begin
  RefLog(Format('[%s] slot=%d result=%s msg=%s',
    [ACommand, Slot, BoolToStr(AOk, True), AMsg]));
end;

function RefGetI32(const D: TBytes; Off: Integer): LongInt; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure RefPutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function RefConcat(const A, B: TBytes): TBytes;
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

function RefInsertBytes(const Src, Ins: TBytes; At: Integer): TBytes;
var
  n, m: Integer;
begin
  n := Length(Src);
  m := Length(Ins);
  if (At < 0) or (At > n) then
    At := n;
  SetLength(Result, n + m);
  if At > 0 then
    Move(Src[0], Result[0], At);
  if m > 0 then
    Move(Ins[0], Result[At], m);
  if n - At > 0 then
    Move(Src[At], Result[At + m], n - At);
end;

function RefStrToBytes(const S: string): TBytes;
var
  n: Integer;
begin
  n := Length(S);
  SetLength(Result, n);
  if n > 0 then
    Move(S[1], Result[0], n);
end;

function RefBytesToStr(const B: TBytes): string;
var
  n: Integer;
begin
  n := Length(B);
  SetLength(Result, n);
  if n > 0 then
    Move(B[0], Result[1], n);
end;

{ CRLF / CR / LF -> 单个空格，再 Trim、再把连续空格压成一个。
  原版落盘就是这个形态（evidence: Reference.rtx 第 1 成员 123 字节正文）。 }
function RefSingleLine(const S: string): string;
var
  i: Integer;
  c: Char;
  prevSpace: Boolean;
begin
  Result := '';
  prevSpace := False;
  for i := 1 to Length(S) do
  begin
    c := S[i];
    if (c = #13) or (c = #10) then
      c := ' ';
    if c = ' ' then
    begin
      if prevSpace then
        Continue;
      prevSpace := True;
    end
    else
      prevSpace := False;
    Result := Result + c;
  end;
  Result := Trim(Result);
end;

{ ================================================================= 路径 / 文件 }

function RefPaths(AColl: TSMCollection): TSMRefPathsRec;
var
  b: string;
begin
  FillChar(Result, SizeOf(Result), 0);
  if AColl = nil then
    Exit;
  b := IncludeTrailingPathDelimiter(AColl.Root);
  Result.ElementInfo := b + 'info' + PathDelim + 'ElementInfo.dat';
  Result.RefMem := b + 'registry' + PathDelim + 'Reference.mem';
  Result.RefRtx := b + 'registry' + PathDelim + 'Reference.rtx';
  Result.RefLst := b + 'registry' + PathDelim + 'Reference.lst';
  Result.RefPtr := b + 'registry' + PathDelim + 'Reference.ptr';
  Result.RefDat := b + 'registry' + PathDelim + 'reference.dat';
  Result.TxtMem := b + 'registry' + PathDelim + 'Text.mem';
  Result.TxtRtx := b + 'registry' + PathDelim + 'Text.rtx';
  Result.TxtLst := b + 'registry' + PathDelim + 'Text.lst';
  Result.TxtPtr := b + 'registry' + PathDelim + 'Text.ptr';
end;

{ 读一个文件；不存在 = 成功 + 空字节串（Reference.* 在没建过引用时就是 0 字节）。 }
function RefReadFile(const APath: string; out AData: TBytes; out AErr: string): Boolean;
var
  fs: TFileStream;
begin
  Result := True;
  AData := nil;
  AErr := '';
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(AData, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(AData[0], fs.Size);
    finally
      fs.Free;
    end;
  except
    on E: Exception do
    begin
      Result := False;
      AErr := ExtractFileName(APath) + ': ' + E.ClassName + ': ' + E.Message;
    end;
  end;
end;

function RefDeepCopy(const A: TRefData): TRefData;
  function CopyBytes(const B: TBytes): TBytes;
  begin
    SetLength(Result, Length(B));
    if Length(B) > 0 then
      Move(B[0], Result[0], Length(B));
  end;
begin
  Result.P := A.P;
  Result.Info := CopyBytes(A.Info);
  Result.RefMem := CopyBytes(A.RefMem);
  Result.RefRtx := CopyBytes(A.RefRtx);
  Result.RefLst := CopyBytes(A.RefLst);
  Result.RefPtr := CopyBytes(A.RefPtr);
  Result.Dat := CopyBytes(A.Dat);
  Result.TMem := CopyBytes(A.TMem);
  Result.TRtx := CopyBytes(A.TRtx);
  Result.TLst := CopyBytes(A.TLst);
  Result.TPtr := CopyBytes(A.TPtr);
end;

{ 把 10 份文件（含 ElementInfo）全部读进来。ElementInfo 和 Text.mem 必须存在，
  其余缺失一律按空文件对待（EXTEST 的 Reference.* 就是 4 个 0 字节文件）。 }
function RefLoad(const P: TSMRefPathsRec; out D: TRefData; out Err: string): Boolean;
var
  e: string;
begin
  Result := False;
  Err := '';
  FillChar(D, SizeOf(D), 0);
  D.P := P;
  if not RefReadFile(P.ElementInfo, D.Info, e) then
  begin
    Err := '读不到 info\ElementInfo.dat：' + e;
    Exit;
  end;
  if Length(D.Info) = 0 then
  begin
    Err := 'info\ElementInfo.dat 是空的';
    Exit;
  end;
  if Length(D.Info) mod SM_REF_ELEM_RECSIZE <> 0 then
  begin
    Err := Format('info\ElementInfo.dat 长度 %d 不是 %d 的整数倍',
      [Length(D.Info), SM_REF_ELEM_RECSIZE]);
    Exit;
  end;
  if not RefReadFile(P.RefMem, D.RefMem, e) then
  begin
    Err := '读不到 registry\Reference.mem：' + e;
    Exit;
  end;
  if not RefReadFile(P.RefRtx, D.RefRtx, e) then
  begin
    Err := '读不到 registry\Reference.rtx：' + e;
    Exit;
  end;
  if not RefReadFile(P.RefLst, D.RefLst, e) then
  begin
    Err := '读不到 registry\Reference.lst：' + e;
    Exit;
  end;
  if not RefReadFile(P.RefPtr, D.RefPtr, e) then
  begin
    Err := '读不到 registry\Reference.ptr：' + e;
    Exit;
  end;
  if not RefReadFile(P.RefDat, D.Dat, e) then
  begin
    Err := '读不到 registry\reference.dat：' + e;
    Exit;
  end;
  if not RefReadFile(P.TxtMem, D.TMem, e) then
  begin
    Err := '读不到 registry\Text.mem：' + e;
    Exit;
  end;
  if Length(D.TMem) = 0 then
  begin
    Err := 'registry\Text.mem 不存在或为空（Text 注册表是引用文本的宿主）';
    Exit;
  end;
  if not RefReadFile(P.TxtRtx, D.TRtx, e) then
  begin
    Err := '读不到 registry\Text.rtx：' + e;
    Exit;
  end;
  if not RefReadFile(P.TxtLst, D.TLst, e) then
  begin
    Err := '读不到 registry\Text.lst：' + e;
    Exit;
  end;
  if not RefReadFile(P.TxtPtr, D.TPtr, e) then
  begin
    Err := '读不到 registry\Text.ptr：' + e;
    Exit;
  end;
  if Length(D.RefMem) mod SM_REF_MEMREC <> 0 then
  begin
    Err := Format('Reference.mem 长度 %d 不是 %d 的整数倍（文件被截断）',
      [Length(D.RefMem), SM_REF_MEMREC]);
    Exit;
  end;
  if Length(D.RefLst) mod SM_REF_LSTREC <> 0 then
  begin
    Err := 'Reference.lst 长度不是 8 的整数倍';
    Exit;
  end;
  if Length(D.RefPtr) mod SM_REF_PTRREC <> 0 then
  begin
    Err := 'Reference.ptr 长度不是 4 的整数倍';
    Exit;
  end;
  if Length(D.Dat) mod SM_REF_DATREC <> 0 then
  begin
    Err := Format('reference.dat 长度 %d 不是 %d 的整数倍',
      [Length(D.Dat), SM_REF_DATREC]);
    Exit;
  end;
  Result := True;
end;

function RefBytesEqual(const A, B: TBytes): Boolean;
begin
  if Length(A) <> Length(B) then
    Exit(False);
  Result := (Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A));
end;

{ 只把「字节真的变了」的文件加进落盘清单，这样没动的文件连 mtime 都不变。 }
procedure RefAddWrite(var Files: TSMFileWrites; const APath: string;
  const NewData, OldData: TBytes);
begin
  if RefBytesEqual(NewData, OldData) then
    Exit;
  SetLength(Files, Length(Files) + 1);
  Files[High(Files)].Path := APath;
  Files[High(Files)].Data := NewData;
end;

{ 把 D 相对 O（操作前的快照）的所有差异两阶段落盘。 }
function RefCommit(const D, O: TRefData; out Err: string): Boolean;
var
  Files: TSMFileWrites;
begin
  Files := nil;
  RefAddWrite(Files, D.P.ElementInfo, D.Info, O.Info);
  RefAddWrite(Files, D.P.RefMem, D.RefMem, O.RefMem);
  RefAddWrite(Files, D.P.RefRtx, D.RefRtx, O.RefRtx);
  RefAddWrite(Files, D.P.RefLst, D.RefLst, O.RefLst);
  RefAddWrite(Files, D.P.RefPtr, D.RefPtr, O.RefPtr);
  RefAddWrite(Files, D.P.RefDat, D.Dat, O.Dat);
  RefAddWrite(Files, D.P.TxtMem, D.TMem, O.TMem);
  RefAddWrite(Files, D.P.TxtRtx, D.TRtx, O.TRtx);
  RefAddWrite(Files, D.P.TxtLst, D.TLst, O.TLst);
  RefAddWrite(Files, D.P.TxtPtr, D.TPtr, O.TPtr);
  if Length(Files) = 0 then
  begin
    Err := '没有任何字节变化，无需落盘';
    Exit(False);
  end;
  Result := CommitFiles(Files, Err);
  if not Result then
    RefLog('ERR 落盘失败：' + Err);
end;

{ ================================================================= 元素记录 }

function RefElemBase(Slot: Integer): Integer; inline;
begin
  Result := (Slot - 1) * SM_REF_ELEM_RECSIZE;
end;

function RefSlotOk(const D: TRefData; Slot: Integer; out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if Slot < 1 then
  begin
    Err := '槽位号必须 >= 1';
    Exit;
  end;
  if RefElemBase(Slot) + SM_REF_ELEM_RECSIZE > Length(D.Info) then
  begin
    Err := Format('槽位 %d 超出 ElementInfo.dat（%d 条记录）',
      [Slot, Length(D.Info) div SM_REF_ELEM_RECSIZE]);
    Exit;
  end;
  Result := True;
end;

function RefElementTitleId(const D: TRefData; Slot: Integer): Integer;
begin
  Result := RefGetI32(D.Info, RefElemBase(Slot) + SM_REF_ELEM_TITLEID);
end;

function RefElementRefNo(const D: TRefData; Slot: Integer): Integer;
begin
  Result := RefGetI32(D.Info, RefElemBase(Slot) + SM_REF_ELEM_REFNO);
end;

procedure RefSetElementTitleId(var D: TRefData; Slot, TextId: Integer);
begin
  RefPutI32(D.Info, RefElemBase(Slot) + SM_REF_ELEM_TITLEID, TextId);
end;

procedure RefSetElementRefNo(var D: TRefData; Slot, RefNo: Integer);
begin
  RefPutI32(D.Info, RefElemBase(Slot) + SM_REF_ELEM_REFNO, RefNo);
end;

{ ================================================================= 文本记录 }

{ 追加一个注册表成员，并按 UseCount 挂同样多的「同槽位」链节点。
    UseCount=1：一个节点 (slot, 0)，成员 +18 指向它（Reference 族）。
    UseCount=2：两个节点 (slot,0) -> (slot, node1)，成员 +18 指向 node2，
                链 = [slot, slot]（Text 族，引用标题文本的注册方式）。
  所有输入先校验完，失败就抛错、var 参数一个字节不动。 }
function RefAddMemberN(var Rtx, Mem, Lst, Ptr: TBytes; const TextBytes: TBytes;
  Slot, UseCount, LinkType: Integer; out NewMember: Integer; out Err: string): Boolean;
var
  textLen, newId, i, nodeFirst, offset, blobLen, insertAt, lstCount: Integer;
  blob, rec, node, ptrEntry: TBytes;
  memParsed: TSMTextMem;
begin
  Result := False;
  Err := '';
  NewMember := 0;

  textLen := Length(TextBytes);
  for i := 0 to textLen - 1 do
    if TextBytes[i] = 0 then
    begin
      Err := '文本里不允许出现 0x00（会撞上 rtx 记录分隔符）';
      Exit;
    end;
  if Length(Mem) mod SM_REF_MEMREC <> 0 then
  begin
    Err := 'mem 长度不是 30 的整数倍（文件被截断）';
    Exit;
  end;
  if Length(Lst) mod SM_REF_LSTREC <> 0 then
  begin
    Err := 'lst 长度不是 8 的整数倍（文件被截断）';
    Exit;
  end;
  if Length(Ptr) mod SM_REF_PTRREC <> 0 then
  begin
    Err := 'ptr 长度不是 4 的整数倍（文件被截断）';
    Exit;
  end;
  if Slot < 1 then
  begin
    Err := Format('Slot 必须是一基元素槽位（>=1），实际 %d', [Slot]);
    Exit;
  end;
  if UseCount < 1 then
  begin
    Err := 'UseCount 必须 >= 1';
    Exit;
  end;

  newId := Length(Mem) div SM_REF_MEMREC + 1;
  lstCount := Length(Lst) div SM_REF_LSTREC;
  nodeFirst := lstCount + 1;
  offset := Length(Rtx) + 1;
  blobLen := textLen + SM_REF_TRAIL;

  { rtx 记录：<文本> 0x00 <i32 成员号> 0x01 }
  SetLength(blob, blobLen);
  if textLen > 0 then
    Move(TextBytes[0], blob[0], textLen);
  blob[textLen] := $00;
  RefPutI32(blob, textLen + 1, newId);
  blob[textLen + 1 + 4] := $01;

  { lst 节点：第 1 个 next=0，后面每个指向前一个（链头 = 最后追加的那个） }
  SetLength(node, UseCount * SM_REF_LSTREC);
  for i := 0 to UseCount - 1 do
  begin
    RefPutI32(node, i * SM_REF_LSTREC, Slot);
    if i = 0 then
      RefPutI32(node, i * SM_REF_LSTREC + 4, 0)
    else
      RefPutI32(node, i * SM_REF_LSTREC + 4, nodeFirst + i - 1);
  end;

  { mem 记录 }
  SetLength(rec, SM_REF_MEMREC);
  FillChar(rec[0], SM_REF_MEMREC, 0);
  RefPutI32(rec, 0, UseCount);
  rec[4] := Byte(LinkType);
  RefPutI32(rec, 10, offset);
  RefPutI32(rec, 14, blobLen);
  RefPutI32(rec, 18, nodeFirst + UseCount - 1);   { 链头 }
  { +22 fileSlot / +26 unknown 都是 0 }

  { ptr：按排序键找插入位置 }
  memParsed := ParseMem(Mem);
  insertAt := PtrInsertPosition(Ptr, memParsed, Rtx, TextBytes);
  SetLength(ptrEntry, SM_REF_PTRREC);
  RefPutI32(ptrEntry, 0, newId);

  Rtx := RefConcat(Rtx, blob);
  Mem := RefConcat(Mem, rec);
  Lst := RefConcat(Lst, node);
  Ptr := RefInsertBytes(Ptr, ptrEntry, insertAt);
  NewMember := newId;
  Result := True;
end;

{ 墓碑化一个成员：use / linkType / off / lst 清零，rtxLength 保留，
  并把 rtx 里那段字节填 0x02（与 smmedia.DeleteMedia 同一约定）。 }
procedure RefTombstone(var Rtx, Mem: TBytes; Member: Integer; AScrub: Boolean);
var
  base, off, len, i: Integer;
begin
  if Member < 1 then
    Exit;
  base := (Member - 1) * SM_REF_MEMREC;
  if base + SM_REF_MEMREC > Length(Mem) then
    Exit;
  off := RefGetI32(Mem, base + 10);
  len := RefGetI32(Mem, base + 14);
  if AScrub and (off > 0) and (len > 0) and (off - 1 + len <= Length(Rtx)) then
    for i := off - 1 to off - 1 + len - 1 do
      Rtx[i] := SM_REF_FILL;
  RefPutI32(Mem, base + 0, 0);
  Mem[base + 4] := 0;
  RefPutI32(Mem, base + 10, 0);
  RefPutI32(Mem, base + 18, 0);
  { rtxLength（+14）故意保留：原版删除时不清零（证据 rec2 len=45） }
end;

{ 把一个成员的 useCount 减 1，并摘掉链上第一个「本槽位」节点。
   useCount 减到 0 时按墓碑处理（含 rtx 填 0x02）。
   链头正好是本槽位时只挪 mem 的 lstRelated，lst 字节不动 —— 这正是原版
   删引用时「Text.lst 不变、Text.mem 变」的形态（证据 T15: use 2->1, lst 55->54）。 }
procedure RefDropTextUse(var Rtx, Mem, Lst: TBytes; Member, Slot: Integer);
var
  base, use, lstRel, cur, nxt, prev, guard, nodeCount: Integer;
begin
  if Member < 1 then
    Exit;
  base := (Member - 1) * SM_REF_MEMREC;
  if base + SM_REF_MEMREC > Length(Mem) then
    Exit;
  use := RefGetI32(Mem, base + 0);
  if use <= 0 then
    Exit;
  Dec(use);
  if use = 0 then
  begin
    RefTombstone(Rtx, Mem, Member, True);
    Exit;
  end;

  lstRel := RefGetI32(Mem, base + 18);
  nodeCount := Length(Lst) div SM_REF_LSTREC;
  prev := 0;
  cur := lstRel;
  guard := 0;
  while (cur >= 1) and (cur <= nodeCount) and (guard < 1000) do
  begin
    if RefGetI32(Lst, (cur - 1) * SM_REF_LSTREC) = Slot then
    begin
      nxt := RefGetI32(Lst, (cur - 1) * SM_REF_LSTREC + 4);
      if prev = 0 then
        lstRel := nxt
      else
        RefPutI32(Lst, (prev - 1) * SM_REF_LSTREC + 4, nxt);
      Break;
    end;
    prev := cur;
    cur := RefGetI32(Lst, (cur - 1) * SM_REF_LSTREC + 4);
    Inc(guard);
  end;
  RefPutI32(Mem, base + 0, use);
  RefPutI32(Mem, base + 18, lstRel);
end;

function RefMemberText(const Mem, Rtx: TBytes; Member: Integer): string;
begin
  Result := RefBytesToStr(MemberTextById(Mem, Rtx, Member));
end;

{ ================================================================= 七项字段 }

function RefBuildText(const Fields: TSMRefFields): string;
var
  k: Integer;
  v: string;
begin
  Result := '';
  for k := 0 to SM_REF_FIELDS - 1 do
  begin
    v := RefSingleLine(Fields[k]);
    if v = '' then
      Continue;
    if Result <> '' then
      Result := Result + ' ';
    Result := Result + SMRefLabels[k] + ': ' + v;
  end;
end;

function RefFieldsToMemo(const Fields: TSMRefFields): string;
var
  k: Integer;
begin
  Result := '';
  for k := 0 to SM_REF_FIELDS - 1 do
  begin
    if k > 0 then
      Result := Result + LineEnding;
    Result := Result + SMRefLabels[k] + ': ' + RefSingleLine(Fields[k]);
  end;
end;

function RefParseText(const S: string; out Fields: TSMRefFields): Boolean;
var
  low: string;
  k, i, p, n, pos1, nextPos, labelLen, found: Integer;
  order: array[0..SM_REF_FIELDS - 1] of Integer;
  positions: array[0..SM_REF_FIELDS - 1] of Integer;
  prefix: string;
begin
  for k := 0 to SM_REF_FIELDS - 1 do
  begin
    Fields[k] := '';
    positions[k] := -1;
    order[k] := -1;
  end;
  low := LowerCase(S);

  { 逐个标签从左到右找第一次出现（不区分大小写） }
  i := 1;
  while i <= Length(low) do
  begin
    found := -1;
    for k := 0 to SM_REF_FIELDS - 1 do
    begin
      if positions[k] >= 0 then
        Continue;
      labelLen := Length(SMRefLabels[k]);
      if Copy(low, i, labelLen + 1) = LowerCase(SMRefLabels[k]) + ':' then
      begin
        found := k;
        Break;
      end;
    end;
    if found >= 0 then
    begin
      positions[found] := i;
      Inc(i, Length(SMRefLabels[found]));
    end
    else
      Inc(i);
  end;

  { 按出现位置排序（成员数很少，直接插入排序） }
  n := 0;
  for k := 0 to SM_REF_FIELDS - 1 do
    if positions[k] > 0 then
    begin
      order[n] := k;
      Inc(n);
    end;
  for i := 1 to n - 1 do
  begin
    k := order[i];
    p := i - 1;
    while (p >= 0) and (positions[order[p]] > positions[k]) do
    begin
      order[p + 1] := order[p];
      Dec(p);
    end;
    order[p + 1] := k;
  end;

  if n = 0 then
  begin
    { 一个标签都认不出来：整段算 Title }
    Fields[0] := RefSingleLine(S);
    Exit(Fields[0] <> '');
  end;

  for i := 0 to n - 1 do
  begin
    k := order[i];
    pos1 := positions[k] + Length(SMRefLabels[k]) + 1;   { 跳过 "Label:" }
    if i + 1 < n then
      nextPos := positions[order[i + 1]]
    else
      nextPos := Length(S) + 1;
    if nextPos <= pos1 then
      Fields[k] := ''
    else
      Fields[k] := RefSingleLine(Copy(S, pos1, nextPos - pos1));
  end;

  { 第一个标签之前的文字并进 Title }
  prefix := RefSingleLine(Copy(S, 1, positions[order[0]] - 1));
  if prefix <> '' then
  begin
    if Fields[0] = '' then
      Fields[0] := prefix
    else
      Fields[0] := prefix + ' ' + Fields[0];
  end;
  Result := True;
end;

{ ================================================================= 只读界面 }

function RefShowMemo(const ACaption, AText: string): Boolean;
var
  f: TForm;
  memo: TMemo;
  btn: TButton;
begin
  Result := False;
  if RefSilent then
  begin
    RefLog(Format('  静默模式：不弹窗口 %s（%d 字节）', [ACaption, Length(AText)]));
    Exit(True);
  end;
  f := TForm.CreateNew(Application);
  try
    f.Caption := ACaption;
    f.Width := 820;
    f.Height := 560;
    f.Position := poMainFormCenter;
    memo := TMemo.Create(f);
    memo.Parent := f;
    memo.Align := alClient;
    memo.ScrollBars := ssBoth;
    memo.WordWrap := False;
    memo.ReadOnly := True;
    memo.Font.Name := 'Consolas';
    memo.Font.Size := 10;
    memo.Lines.Text := AText;
    btn := TButton.Create(f);
    btn.Parent := f;
    btn.Align := alBottom;
    btn.Caption := 'Close';
    btn.ModalResult := mrOk;
    f.ShowModal;
    Result := True;
  finally
    f.Free;
  end;
end;

{ 编辑引用文本。ACaption 是窗口标题，APrompt 是提示行，AInitial 是七行初值。
   静默模式直接用 --auto-reftext= 的值（没有就取消）。 }
function RefAskMemo(const ACaption, APrompt, AInitial: string;
  out AText: string): Boolean;
var
  f: TForm;
  memo: TMemo;
  lbl: TLabel;
  pnl: TPanel;
  okBtn, cancelBtn: TButton;
  auto: string;
begin
  AText := AInitial;
  auto := RefOpt('auto-reftext', '');
  if RefSilent or (auto <> '') then
  begin
    if auto <> '' then
      AText := auto;
    Result := Trim(AText) <> '';
    if not Result then
      RefLog('  静默模式：没有 --auto-reftext=，取消编辑');
    Exit;
  end;
  Result := False;
  f := TForm.CreateNew(Application);
  try
    f.Caption := ACaption;
    f.Width := 760;
    f.Height := 500;
    f.Position := poMainFormCenter;
    lbl := TLabel.Create(f);
    lbl.Parent := f;
    lbl.Align := alTop;
    lbl.Height := 26;
    lbl.Caption := ' ' + APrompt;
    pnl := TPanel.Create(f);
    pnl.Parent := f;
    pnl.Align := alBottom;
    pnl.Height := 44;
    pnl.BevelOuter := bvNone;
    memo := TMemo.Create(f);
    memo.Parent := f;
    memo.Align := alClient;
    memo.ScrollBars := ssBoth;
    memo.WordWrap := False;
    memo.Font.Name := 'Consolas';
    memo.Font.Size := 10;
    memo.Lines.Text := AInitial;
    okBtn := TButton.Create(f);
    okBtn.Parent := pnl;
    okBtn.Caption := 'OK';
    okBtn.ModalResult := mrOk;
    okBtn.Left := 8;
    okBtn.Top := 8;
    okBtn.Width := 96;
    cancelBtn := TButton.Create(f);
    cancelBtn.Parent := pnl;
    cancelBtn.Caption := 'Cancel';
    cancelBtn.ModalResult := mrCancel;
    cancelBtn.Left := 116;
    cancelBtn.Top := 8;
    cancelBtn.Width := 96;
    f.ActiveControl := memo;
    if f.ShowModal = mrOk then
    begin
      AText := memo.Lines.Text;
      Result := True;
    end;
  finally
    f.Free;
  end;
end;

function RefConfirmDelete: Boolean;
begin
  if RefOpt('auto-refyes', '0') = '1' then
    Exit(True);
  if RefSilent then
  begin
    RefLog('  静默模式：没有 --auto-refyes=1，不删除');
    Exit(False);
  end;
  Result := MessageDlg('References',
    'Do you want to delete element''s references?', mtConfirmation,
    [mbYes, mbNo], 0) = mrYes;
end;

{ ================================================================= 读 }

function RefReadInfo(AColl: TSMCollection; Slot: Integer;
  out Info: TSMRefInfo; out Msg: string): Boolean;
var
  P: TSMRefPathsRec;
  D: TRefData;
  datBase, k, id: Integer;
begin
  Result := False;
  Msg := '';
  FillChar(Info, SizeOf(Info), 0);
  Info.Slot := Slot;
  if AColl = nil then
  begin
    Msg := '没有打开集合';
    Exit;
  end;
  P := RefPaths(AColl);
  if not RefLoad(P, D, Msg) then
    Exit;
  if not RefSlotOk(D, Slot, Msg) then
    Exit;
  Info.TitleTextId := RefElementTitleId(D, Slot);
  Info.RefNo := RefElementRefNo(D, Slot);
  if Info.RefNo = 0 then
  begin
    Msg := Format('元素 %d 没有引用（+44 = 0）', [Slot]);
    Exit(True);
  end;
  if Info.RefNo < 0 then
  begin
    Msg := Format('元素 %d 的 +44 = %d 非法（应为 0 或引用号）', [Slot, Info.RefNo]);
    Exit;
  end;
  if Info.RefNo * SM_REF_DATREC > Length(D.Dat) then
  begin
    Msg := Format('reference.dat 里没有第 %d 条记录（文件只有 %d 字节）',
      [Info.RefNo, Length(D.Dat)]);
    Exit(True);
  end;
  datBase := (Info.RefNo - 1) * SM_REF_DATREC;
  Info.HasRef := True;
  Info.DatFlags := RefGetI32(D.Dat, datBase);
  for k := 0 to SM_REF_FIELDS - 1 do
  begin
    id := RefGetI32(D.Dat, datBase + SM_REF_OFF_TITLE + k * 4);
    Info.FieldIds[k] := id;
    Info.FieldText[k] := '';
    if id > 0 then
      Info.FieldText[k] := RefMemberText(D.TMem, D.TRtx, id);
  end;
  Info.RawTitleText := Info.FieldText[0];
  Result := True;
end;

function RefDescribeInfo(const Info: TSMRefInfo): string;
var
  k: Integer;
  sl: TStringList;
  Fields: TSMRefFields;
  parsed: Boolean;
  txt: string;
begin
  sl := TStringList.Create;
  try
    sl.Add(Format('元素槽位 %d   引用号 #%d', [Info.Slot, Info.RefNo]));
    sl.Add(Format('元素记录 +2 titleTextId = %d', [Info.TitleTextId]));
    sl.Add('');
    sl.Add(Format('--- registry\reference.dat 第 %d 条记录（32 字节） ---',
      [Info.RefNo]));
    sl.Add(Format('+0  flags   = %d', [Info.DatFlags]));
    for k := 0 to SM_REF_FIELDS - 1 do
      sl.Add(Format('+$%x %-8s = Text 成员 %d', [
        SM_REF_OFF_TITLE + k * 4, SMRefLabels[k], Info.FieldIds[k]]));
    sl.Add('');
    sl.Add('--- 七项内容 ---');
    parsed := RefParseText(Info.RawTitleText, Fields);
    for k := 0 to SM_REF_FIELDS - 1 do
    begin
      txt := Fields[k];
      if (txt = '') and (Info.FieldIds[k] > 0) then
        txt := Info.FieldText[k];
      sl.Add(Format('%-8s: %s', [SMRefLabels[k], txt]));
    end;
    if not parsed then
    begin
      sl.Add('');
      sl.Add('（Title 文本里没有认出 "Label:" 前缀，整段按 Title 显示）');
    end;
    sl.Add('');
    sl.Add('--- 活文本（reference.dat +4 指向的 Text 成员原文） ---');
    sl.Add(Info.RawTitleText);
    Result := sl.Text;
  finally
    sl.Free;
  end;
end;

function RefShowReferences(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  Info: TSMRefInfo;
  Msg: string;
begin
  Result := False;
  if AColl = nil then
  begin
    RefLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  if not RefReadInfo(AColl, Slot, Info, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('References', Msg, mtWarning, [mbOK], 0);
    Exit;
  end;
  if not Info.HasRef then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('References', Msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  RefShowMemo(Format('References of element %d (#%d)', [Slot, Info.RefNo]),
    RefDescribeInfo(Info));
  Result := True;
  RefLogAction(ACommand, Slot, True,
    Format('引用 #%d：titleTextId=%d Title="%s"', [
      Info.RefNo, Info.TitleTextId,
      Copy(Info.RawTitleText, 1, 120)]));
end;

{ ================================================================= 写：公共骨架 }

{ 从编辑框/--auto-reftext 拿到规范文本。取消返回 False。 }
function RefAskCanonical(AForm: TForm; const ACaption, APrompt: string;
  const InitFields: TSMRefFields; out Canon: string; out Fields: TSMRefFields;
  out Msg: string): Boolean;
var
  raw: string;
begin
  Result := False;
  Msg := '';
  Fields := InitFields;
  if not RefAskMemo(ACaption, APrompt, RefFieldsToMemo(InitFields), raw) then
  begin
    Msg := '已取消';
    Exit;
  end;
  RefParseText(raw, Fields);
  if RefBuildText(Fields) = '' then
  begin
    Msg := '引用文本为空，没有写入';
    Exit;
  end;
  { 原版落盘形态：用户输入的多行文本 CRLF 全部换成单个空格 }
  Canon := RefSingleLine(raw);
  if Canon = '' then
    Canon := RefBuildText(Fields);
  Result := True;
end;

{ 建一条新引用：10 份文件。返回 True = 已落盘。 }
function RefCreate(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string; const Fields: TSMRefFields; const Canon: string;
  out Msg: string): Boolean;
var
  D, O: TRefData;
  P: TSMRefPathsRec;
  newTextId, newRefNo, oldTitleId, datCount: Integer;
  err: string;
  textBytes: TBytes;
begin
  Result := False;
  Msg := '';
  P := RefPaths(AColl);
  if not RefLoad(P, D, Msg) then
    Exit;
  if not RefSlotOk(D, Slot, Msg) then
    Exit;
  O := RefDeepCopy(D);

  oldTitleId := RefElementTitleId(D, Slot);
  datCount := Length(D.Dat) div SM_REF_DATREC;
  textBytes := RefStrToBytes(Canon);

  { 1) 引用文本进 Text 注册表，注册两次（use=2，链 [slot, slot]） }
  if not RefAddMemberN(D.TRtx, D.TMem, D.TLst, D.TPtr, textBytes, Slot, 2,
    SM_TEXT_LINKTYPE, newTextId, err) then
  begin
    Msg := '写 Text 注册表失败：' + err;
    Exit;
  end;

  { 2) 旧标题文本释放一次引用（原来 useCount=1 → 墓碑；共享时只减一） }
  if (oldTitleId > 0) and (oldTitleId <> newTextId) then
    RefDropTextUse(D.TRtx, D.TMem, D.TLst, oldTitleId, Slot);

  { 3) Reference 注册表：新成员（use=1、linkType=0、链上 1 个节点） }
  if not RefAddMemberN(D.RefRtx, D.RefMem, D.RefLst, D.RefPtr, textBytes, Slot, 1,
    SM_REF_LINKTYPE, newRefNo, err) then
  begin
    Msg := '写 Reference 注册表失败：' + err;
    Exit;
  end;
  if newRefNo <> datCount + 1 then
  begin
    Msg := Format('Reference.mem 成员号 %d 与 reference.dat 记录数 %d 不一致',
      [newRefNo, datCount]);
    Exit;
  end;

  { 4) reference.dat 追加 32 字节：+0 flags=0，+4 Title = 新 Text 成员 }
  SetLength(D.Dat, Length(D.Dat) + SM_REF_DATREC);
  FillChar(D.Dat[Length(D.Dat) - SM_REF_DATREC], SM_REF_DATREC, 0);
  RefPutI32(D.Dat, (newRefNo - 1) * SM_REF_DATREC, 0);
  RefPutI32(D.Dat, (newRefNo - 1) * SM_REF_DATREC + SM_REF_OFF_TITLE, newTextId);

  { 5) 元素记录：+44 = 引用号，+2 = 新标题文本（原版怪癖：Edit 会替换标题） }
  RefSetElementRefNo(D, Slot, newRefNo);
  RefSetElementTitleId(D, Slot, newTextId);

  if not RefCommit(D, O, Msg) then
    Exit;
  Msg := Format('新建引用 #%d：Text 成员 %d（use=2）、Reference 成员 %d、'
    + '旧标题文本 %d 已释放；%s',
    [newRefNo, newTextId, newRefNo, oldTitleId, Copy(Canon, 1, 120)]);
  Result := True;
end;

function RefAddReference(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  Info: TSMRefInfo;
  Fields, InitF: TSMRefFields;
  Canon, Msg, err: string;
  k: Integer;
begin
  Result := False;
  for k := 0 to SM_REF_FIELDS - 1 do
    Fields[k] := '';
  if AColl = nil then
  begin
    RefLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  if not RefReadInfo(AColl, Slot, Info, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if Info.HasRef then
  begin
    Msg := Format('元素 %d 已经有引用 #%d，请用 Edit', [Slot, Info.RefNo]);
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('References', Msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  if not RefAskCanonical(AForm,
    Format('Add reference (element %d)', [Slot]),
    'Seven lines: Title / Author / Date / Source / E-mail / Link / Comment',
    InitF, Canon, Fields, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if not RefCreate(AForm, AColl, Slot, ACommand, Fields, Canon, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('References', Msg, mtError, [mbOK], 0);
    Exit;
  end;
  RefLogAction(ACommand, Slot, True, Msg);
  Result := True;
end;

{ MILinkReferenceClick：挂已有的 Reference 成员（不新建）。
  证据来源：R3C/R8B 的 +44 / reference.dat 32B / Reference.lst / Text.mem useCount
  规则，以及 R12-L 同构的 Link 注册表挂链实现。
  说明：元素已经有引用时不做替换（与原版 Add 的“已有引用请用 Edit”一致），
  避免在没有替换语义证据的情况下猜字节。 }
function RefCountLive(const Mem: TBytes): Integer;
var
  i, base: Integer;
begin
  Result := 0;
  for i := 1 to Length(Mem) div SM_REF_MEMREC do
  begin
    base := (i - 1) * SM_REF_MEMREC;
    if (base + SM_REF_MEMREC <= Length(Mem)) and (RefGetI32(Mem, base + 10) >= 1) then
      Inc(Result);
  end;
end;

{ 给 Text 成员的链上追加 Count 个 (Slot, …) 节点：新节点指旧链头，mem[+18] 指新头，
  useCount += Count。与 RefAddMemberN 建成员时的节点写法完全一致。 }
procedure RefAddTextNodes(var TMem, TLst: TBytes; Member, Slot, Count: Integer);
var
  base, lstCount, nodeFirst, i, oldHead: Integer;
  node: TBytes;
begin
  if (Member < 1) or (Count < 1) then
    Exit;
  base := (Member - 1) * SM_REF_MEMREC;
  if base + SM_REF_MEMREC > Length(TMem) then
    Exit;
  oldHead := RefGetI32(TMem, base + 18);
  lstCount := Length(TLst) div SM_REF_LSTREC;
  nodeFirst := lstCount + 1;
  SetLength(node, Count * SM_REF_LSTREC);
  for i := 0 to Count - 1 do
  begin
    RefPutI32(node, i * SM_REF_LSTREC, Slot);
    if i = 0 then
      RefPutI32(node, i * SM_REF_LSTREC + 4, oldHead)
    else
      RefPutI32(node, i * SM_REF_LSTREC + 4, nodeFirst + i - 1);
  end;
  TLst := RefConcat(TLst, node);
  RefPutI32(TMem, base + 0, RefGetI32(TMem, base + 0) + Count);
  RefPutI32(TMem, base + 18, nodeFirst + Count - 1);
end;

function RefLinkExisting(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  D, O: TRefData;
  P: TSMRefPathsRec;
  Msg, err, autoS, s: string;
  member, titleId, datCount, memCount, oldRef, base, titleBase: Integer;
begin
  Result := False;
  if AColl = nil then
  begin
    RefLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  P := RefPaths(AColl);
  if not RefLoad(P, D, err) then
  begin
    RefLogAction(ACommand, Slot, False, err);
    Exit;
  end;
  if not RefSlotOk(D, Slot, err) then
  begin
    RefLogAction(ACommand, Slot, False, err);
    Exit;
  end;
  oldRef := RefElementRefNo(D, Slot);
  if oldRef > 0 then
  begin
    Msg := Format('元素 %d 已经有引用 #%d，请用 Edit 修改（Link 只挂空引用的元素）',
      [Slot, oldRef]);
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('Link reference', Msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  memCount := Length(D.RefMem) div SM_REF_MEMREC;
  datCount := Length(D.Dat) div SM_REF_DATREC;
  if (memCount < 1) or (datCount < 1) then
  begin
    Msg := 'Reference 注册表是空的：先用 Add 建一条引用';
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('Link reference', Msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  autoS := RefOpt('auto-refmember', '');
  if autoS <> '' then
    member := StrToIntDef(Trim(autoS), 0)
  else
  begin
    s := '1';
    if not InputQuery('Link reference',
      Format('Reference member number (1..%d):', [memCount]), s) then
    begin
      RefLogAction(ACommand, Slot, False, '用户取消');
      Exit;
    end;
    member := StrToIntDef(Trim(s), 0);
  end;
  base := (member - 1) * SM_REF_MEMREC;
  if (member < 1) or (member > memCount) or
     (member > datCount) or (RefGetI32(D.RefMem, base + 10) < 1) then
  begin
    Msg := Format('Reference 成员 %d 不是活的注册表成员（1..%d）', [member, memCount]);
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('Link reference', Msg, mtWarning, [mbOK], 0);
    Exit;
  end;
  titleId := RefGetI32(D.Dat, (member - 1) * SM_REF_DATREC + SM_REF_OFF_TITLE);
  if titleId < 1 then
  begin
    Msg := Format('Reference #%d 的 reference.dat 没有 Title 文本号（+4=%d）',
      [member, titleId]);
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  titleBase := (titleId - 1) * SM_REF_MEMREC;
  if (titleBase + SM_REF_MEMREC > Length(D.TMem)) or
     (RefGetI32(D.TMem, titleBase + 10) < 1) then
  begin
    Msg := Format('Reference #%d 的 Title 文本成员 %d 不是活的 Text 成员',
      [member, titleId]);
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;

  O := RefDeepCopy(D);

  { 1) 标题文本：原版规则是该槽位注册两次（标题 + 引用数据） }
  RefAddTextNodes(D.TMem, D.TLst, titleId, Slot, 2);

  { 2) Reference 注册表：useCount+1，链上追加 (Slot, oldHead) }
  RefAddTextNodes(D.RefMem, D.RefLst, member, Slot, 1);

  { 3) 元素记账：+44 = 成员号，+2 = 标题文本号 }
  RefSetElementRefNo(D, Slot, member);
  RefSetElementTitleId(D, Slot, titleId);

  Msg := Format('元素 %d 挂上已有引用 #%d（Title 文本 %d，Reference 链 +1，Text 链 +2）',
    [Slot, member, titleId]);
  if not RefCommit(D, O, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, '落盘失败：' + Msg);
    if not RefSilent then
      MessageDlg('Link reference', Msg, mtError, [mbOK], 0);
    Exit;
  end;
  Msg := Format('挂上已有引用 #%d：+44=%d，+2=%d，Text 成员 %d use+2，Reference use+1',
    [member, member, titleId, titleId]);
  RefLogAction(ACommand, Slot, True, Msg);
  Result := True;
end;

{ 改已有引用。原版怪癖：
    * 会替换元素标题（+2 指向新 Text 成员）
    * Reference.rtx / Reference.mem / Reference.lst / Reference.ptr 都不动
    * 只改 Text 族 + reference.dat[+4] + ElementInfo+2   }
function RefEditReference(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  D, O: TRefData;
  P: TSMRefPathsRec;
  Info: TSMRefInfo;
  Fields, InitF: TSMRefFields;
  Canon, Msg, err: string;
  k, refNo, datBase, oldTitleId, newTextId: Integer;
  textBytes: TBytes;
begin
  Result := False;
  if AColl = nil then
  begin
    RefLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  if not RefReadInfo(AColl, Slot, Info, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;

  { 没有引用：原版 Edit 第一次就是「新建」 }
  if not Info.HasRef then
  begin
    for k := 0 to SM_REF_FIELDS - 1 do
    begin
      Fields[k] := '';
      InitF[k] := '';
    end;
    if not RefAskCanonical(AForm,
      Format('Editing references (element %d)', [Slot]),
      'Seven lines: Title / Author / Date / Source / E-mail / Link / Comment',
      InitF, Canon, Fields, Msg) then
    begin
      RefLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    if not RefCreate(AForm, AColl, Slot, ACommand, Fields, Canon, Msg) then
    begin
      RefLogAction(ACommand, Slot, False, Msg);
      Exit;
    end;
    RefLogAction(ACommand, Slot, True, Msg);
    Exit(True);
  end;

  { 预填：把当前活文本拆成七项 }
  refNo := Info.RefNo;
  RefParseText(Info.RawTitleText, InitF);
  if not RefAskCanonical(AForm,
    Format('Editing references (element %d, #%d)', [Slot, refNo]),
    'Seven lines: Title / Author / Date / Source / E-mail / Link / Comment',
    InitF, Canon, Fields, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;

  P := RefPaths(AColl);
  if not RefLoad(P, D, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  O := RefDeepCopy(D);
  datBase := (refNo - 1) * SM_REF_DATREC;
  oldTitleId := RefGetI32(D.Dat, datBase + SM_REF_OFF_TITLE);
  textBytes := RefStrToBytes(Canon);

  { 新 Text 成员，依旧注册两次 }
  if not RefAddMemberN(D.TRtx, D.TMem, D.TLst, D.TPtr, textBytes, Slot, 2,
    SM_TEXT_LINKTYPE, newTextId, err) then
  begin
    Msg := '写 Text 注册表失败：' + err;
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if (oldTitleId > 0) and (oldTitleId <> newTextId) then
    RefDropTextUse(D.TRtx, D.TMem, D.TLst, oldTitleId, Slot);

  { reference.dat 只改 +4；元素记录 +2 换新标题，+44 不动 }
  RefPutI32(D.Dat, datBase + SM_REF_OFF_TITLE, newTextId);
  RefSetElementTitleId(D, Slot, newTextId);

  if not RefCommit(D, O, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  Msg := Format('改引用 #%d：标题文本 %d -> %d；Reference.* 未改动；%s',
    [refNo, oldTitleId, newTextId, Copy(Canon, 1, 120)]);
  RefLogAction(ACommand, Slot, True, Msg);
  Result := True;
end;

{ 删引用：5 个文件的写入集合（其余字节不变就不落盘）。
    info\ElementInfo.dat      +44 -> 0（+2 不动）
    registry\Reference.mem    该记录墓碑化（use/off/lst 清零，len 保留）
    registry\Reference.rtx    该段字节填 0x02
    registry\Reference.ptr    移除成员号
    registry\Text.mem         标题文本 useCount -1、lstRelated 换短链
   .lst / reference.dat / Text.rtx / Text.lst / Text.ptr / 元素标题 都不变。 }
function RefDeleteReference(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  D, O: TRefData;
  P: TSMRefPathsRec;
  Info: TSMRefInfo;
  Msg: string;
  refNo, titleId, i, n, cnt: Integer;
  newPtr: TBytes;
begin
  Result := False;
  if AColl = nil then
  begin
    RefLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  if not RefReadInfo(AColl, Slot, Info, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if not Info.HasRef then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('References', Msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  if not RefConfirmDelete then
  begin
    RefLogAction(ACommand, Slot, False, '用户选择了 No：没有删除');
    Exit;
  end;

  refNo := Info.RefNo;
  P := RefPaths(AColl);
  if not RefLoad(P, D, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  O := RefDeepCopy(D);

  titleId := RefGetI32(D.Dat, (refNo - 1) * SM_REF_DATREC + SM_REF_OFF_TITLE);

  { Reference.mem 墓碑 + Reference.rtx 填 0x02 }
  RefTombstone(D.RefRtx, D.RefMem, refNo, True);

  { Reference.ptr 去掉成员号，其余顺序不变 }
  cnt := Length(D.RefPtr) div SM_REF_PTRREC;
  SetLength(newPtr, 0);
  n := 0;
  for i := 0 to cnt - 1 do
    if RefGetI32(D.RefPtr, i * SM_REF_PTRREC) <> refNo then
    begin
      SetLength(newPtr, (n + 1) * SM_REF_PTRREC);
      RefPutI32(newPtr, n * SM_REF_PTRREC, RefGetI32(D.RefPtr, i * SM_REF_PTRREC));
      Inc(n);
    end;
  D.RefPtr := newPtr;

  { 元素 +44 -> 0（+2 / 标题不动） }
  RefSetElementRefNo(D, Slot, 0);

  { 标题文本少一次注册（正常是 2 -> 1，链头后移一个节点） }
  if titleId > 0 then
    RefDropTextUse(D.TRtx, D.TMem, D.TLst, titleId, Slot);

  if not RefCommit(D, O, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('References', Msg, mtError, [mbOK], 0);
    Exit;
  end;
  Msg := Format('删除引用 #%d：+44 -> 0；Reference.mem 墓碑（use=0 off=0 len 保留）、'
    + 'Reference.rtx 该段填 0x02、Reference.ptr 移除 %d；标题文本 %d useCount -1',
    [refNo, refNo, titleId]);
  RefLogAction(ACommand, Slot, True, Msg);
  Result := True;
end;

{ ================================================================= citation }

function RefCitationText(AColl: TSMCollection; Slot: Integer;
  out Citation: string; out Msg: string): Boolean;
var
  Info: TSMRefInfo;
  Fields: TSMRefFields;
  k: Integer;
  s: string;
begin
  Result := False;
  Citation := '';
  if not RefReadInfo(AColl, Slot, Info, Msg) then
    Exit;
  if not Info.HasRef then
    Exit;
  RefParseText(Info.RawTitleText, Fields);
  { Author (Date). Title. Source. E-mail. Link. Comment —— 空项跳过 }
  s := '';
  if Fields[1] <> '' then
    s := Fields[1];
  if Fields[2] <> '' then
  begin
    if s <> '' then
      s := s + ' ';
    s := s + '(' + Fields[2] + ')';
  end;
  if s <> '' then
    s := s + '. ';
  if Fields[0] = '' then
    Fields[0] := Info.RawTitleText;
  s := s + Fields[0];
  for k := 3 to SM_REF_FIELDS - 1 do
    if Fields[k] <> '' then
      s := s + '. ' + Fields[k];
  Citation := Trim(s);
  Result := Citation <> '';
  if not Result then
    Msg := Format('引用 #%d 的七项全是空的', [Info.RefNo]);
end;

function RefShowCitation(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  cit, Msg: string;
begin
  Result := False;
  if AColl = nil then
  begin
    RefLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  if not RefCitationText(AColl, Slot, cit, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('Citation', Msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  RefShowMemo(Format('Citation of element %d', [Slot]), cit);
  RefLogAction(ACommand, Slot, True, 'citation：' + Copy(cit, 1, 160));
  Result := True;
end;

function RefCopyToClipboard(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  Info: TSMRefInfo;
  Msg, cit: string;
  txt: string;
begin
  Result := False;
  if AColl = nil then
  begin
    RefLogAction(ACommand, Slot, False, '没有打开集合');
    Exit;
  end;
  if not RefReadInfo(AColl, Slot, Info, Msg) then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    Exit;
  end;
  if not Info.HasRef then
  begin
    RefLogAction(ACommand, Slot, False, Msg);
    if not RefSilent then
      MessageDlg('References', Msg, mtInformation, [mbOK], 0);
    Exit;
  end;
  txt := 'Reference #' + IntToStr(Info.RefNo) + LineEnding + Info.RawTitleText;
  if RefCitationText(AColl, Slot, cit, Msg) and (cit <> '') then
    txt := txt + LineEnding + LineEnding + cit;
  try
    Clipboard.AsText := txt;
  except
    on E: Exception do
    begin
      RefLogAction(ACommand, Slot, False, '写剪贴板失败：' + E.Message);
      Exit;
    end;
  end;
  RefLogAction(ACommand, Slot, True,
    Format('引用 #%d 已放进剪贴板（%d 字节）', [Info.RefNo, Length(txt)]));
  Result := True;
end;

{ ================================================================= 自检 }
function RefSelfTest(out Report: TStringList): Integer;
var
  Fields, Back: TSMRefFields;
  k, fails: Integer;
  s: string;
  Rtx, Mem, Lst, Ptr: TBytes;
  id, id2: Integer;
  err: string;

  procedure Check(const AName: string; AOk: Boolean; const ADetail: string);
  begin
    if AOk then
      Report.Add('PASS  ' + AName + '  ' + ADetail)
    else
    begin
      Report.Add('FAIL  ' + AName + '  ' + ADetail);
      Inc(fails);
    end;
  end;

begin
  fails := 0;
  Report.Add('# smrefs 自检（纯函数与注册表写入）');

  { 七项 -> 规范文本 -> 拆回来 }
  for k := 0 to SM_REF_FIELDS - 1 do
    Fields[k] := '';
  Fields[0] := 'TITLE-ONE';
  Fields[1] := 'AUTHOR-ONE';
  Fields[6] := 'COMMENT-ONE';
  s := RefBuildText(Fields);
  Check('build-text', s = 'Title: TITLE-ONE Author: AUTHOR-ONE Comment: COMMENT-ONE', s);
  RefParseText(s, Back);
  Check('parse-text-title', Back[0] = 'TITLE-ONE', Back[0]);
  Check('parse-text-author', Back[1] = 'AUTHOR-ONE', Back[1]);
  Check('parse-text-comment', Back[6] = 'COMMENT-ONE', Back[6]);

  { 无标签文本：整段进 Title }
  RefParseText('just a source name', Back);
  Check('parse-plain', Back[0] = 'just a source name', Back[0]);

  { 多行文本的 CRLF -> 空格 }
  s := RefSingleLine('Title: A'#13#10'Author: B'#13#10);
  Check('single-line', s = 'Title: A Author: B', s);

  { 建成员：use=2、链 [slot,slot]、rtx 尾 00 id 01 }
  Rtx := nil; Mem := nil; Lst := nil; Ptr := nil;
  Check('add-member-1', RefAddMemberN(Rtx, Mem, Lst, Ptr,
    RefStrToBytes('Title: X'), 7, 2, SM_TEXT_LINKTYPE, id, err), err);
  Check('add-member-1-id', id = 1, IntToStr(id));
  Check('add-member-1-memlen', Length(Mem) = 30, IntToStr(Length(Mem)));
  Check('add-member-1-lstlen', Length(Lst) = 16, IntToStr(Length(Lst)));
  Check('add-member-1-use', RefGetI32(Mem, 0) = 2, IntToStr(RefGetI32(Mem, 0)));
  Check('add-member-1-linktype', Mem[4] = SM_TEXT_LINKTYPE, IntToStr(Mem[4]));
  Check('add-member-1-off', RefGetI32(Mem, 10) = 1, IntToStr(RefGetI32(Mem, 10)));
  Check('add-member-1-len', RefGetI32(Mem, 14) = Length(Rtx),
    IntToStr(RefGetI32(Mem, 14)));
  Check('add-member-1-ptr', (Length(Ptr) = 4) and (RefGetI32(Ptr, 0) = 1), '');
  { 链头 = 2 号节点，node2 -> node1 -> 0，槽位都是 7 }
  Check('chain-head', RefGetI32(Mem, 18) = 2, IntToStr(RefGetI32(Mem, 18)));
  Check('chain-n2', (RefGetI32(Lst, 8) = 7) and (RefGetI32(Lst, 12) = 1), '');
  Check('chain-n1', (RefGetI32(Lst, 0) = 7) and (RefGetI32(Lst, 4) = 0), '');

  { 再建一个：ptr 按文本排序 }
  Check('add-member-2', RefAddMemberN(Rtx, Mem, Lst, Ptr,
    RefStrToBytes('Title: A'), 8, 1, SM_REF_LINKTYPE, id2, err), err);
  Check('add-member-2-ptr', (Length(Ptr) = 8) and
    (RefGetI32(Ptr, 0) = 2) and (RefGetI32(Ptr, 4) = 1), '');

  { 减一次 use：2 -> 1，链头后移、lst 字节不动 }
  RefDropTextUse(Rtx, Mem, Lst, 1, 7);
  Check('drop-use', RefGetI32(Mem, 0) = 1, IntToStr(RefGetI32(Mem, 0)));
  Check('drop-use-head', RefGetI32(Mem, 18) = 1, IntToStr(RefGetI32(Mem, 18)));
  Check('drop-use-lst-untouched',
    (RefGetI32(Lst, 8) = 7) and (RefGetI32(Lst, 12) = 1), '');

  { 再减一次：0 -> 墓碑，rtx 该段填 0x02，len 保留 }
  s := IntToStr(RefGetI32(Mem, 14));
  RefDropTextUse(Rtx, Mem, Lst, 1, 7);
  Check('tomb-use', RefGetI32(Mem, 0) = 0, '');
  Check('tomb-off', RefGetI32(Mem, 10) = 0, '');
  Check('tomb-lst', RefGetI32(Mem, 18) = 0, '');
  Check('tomb-len-kept', IntToStr(RefGetI32(Mem, 14)) = s, IntToStr(RefGetI32(Mem, 14)));
  Check('tomb-scrub', Rtx[0] = SM_REF_FILL, IntToStr(Rtx[0]));

  Result := fails;
end;

end.
