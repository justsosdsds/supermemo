unit smelementops;
{ 元素删除 / 恢复 / 移动 / 重命名。

  这是 smwrite（开辟空槽、写元素记录、维护 contents 树）之上的**元素级操作层**：
  smwrite 只管"把一条记录写进槽位"、"把槽位挂成最后一个子元素"，本单元负责
  "把一个元素从树里拿掉并留下可恢复的痕迹"、"按原位置挂回去"、"换父元素/换顺序"、
  "改标题"。

  ── 删除为什么是逻辑删除 ─────────────────────────────────────────────
  原版 SuperMemo 删元素时的落盘结果是（EXTEST 实测，slot12/13 是删掉的两个子元素）：
      ElementInfo.dat  titleTextId = -1        记录留着，不算"空槽已回收"
      contents.dat     flags = 1              行留着，parent 还指着旧父元素(7)，
                                              但 7 的子链里已经没有它（7 的子链是
                                              8,9,10,11，last=11）
      registry\Text.*  该槽位从引用链里摘掉   （所以原版自己删完是**不能**恢复的）
  本单元照抄前两条（记录与行都留着），第三条**不照抄**：文本池与组件块一个字节都不动，
  这样才可能把元素原样挂回去。代价是删除后 Text.lst 的引用链里仍然写着这个槽位
  （useCount 不变，VerifyChains 照样自洽），原版只会多看一条"已不再使用的引用"，
  不影响载入。

  ── 恢复靠撤销日志 ───────────────────────────────────────────────────
  titleTextId 被改成 -1 之后，元素身份就丢了；要"逐字节复原"必须记住删除前的原始值。
  唯一能存它的地方只有自己的文件，所以删除时往 <collection>\info\smops.undo.dat
  追加一条 45 字节的撤销记录：
      +0   int32  slot          被删的槽位
      +4   int32  titleTextId   删除前的 titleTextId
      +8   37 字节 删除前的 contents 行原始字节
  文件头：8 字节 'SMOPSUND' + int32 版本 + int32 条数。
  原版不认识这个文件（info\ 下它只读自己那几个名字），不会因为它在而报错；
  它也不受原版维护，所以**如果之后用原版改过这个集合，恢复前必须再看一眼**
  ——RestoreElement 会先校验该槽位 titleTextId 仍是 -1、contents 行 flags 仍是 1，
  槽位被原版复用了就直接拒绝恢复，不会覆盖别人的数据。

  ── 恢复为什么能逐字节相同 ───────────────────────────────────────────
  一次 DeleteElement 只改这些字节：
      ElementInfo.dat   4 字节（+2 titleTextId）-1
      contents.dat      死行 flags=1 / first / last / prev / next / desc / ccount 清 0，
                        parent 清 0（见下）；
                        前一兄弟的 next、后一兄弟的 prev、父元素的 first 或 last、
                        父元素的 ChildCount（+25）与父元素及所有祖先的 DescendantCount（+21）
  撤销记录里带着那一行的原始 37 字节，恢复时按行整行写回，其余链接按记录里的
  parent/prev/next 反向修好，计数反向 +1。所以 ElementInfo.dat 与 contents.dat
  都能回到删除前的字节，测试里做了逐字节比对（tools\testelementops.pas 第 4 步）。

  ── 死行的 parent 清 0，与原版不同 ───────────────────────────────────
  原版留着 parent=旧父元素。本工程清 0，理由：
    * VerifyContents（smwrite）要求"有 parent 的行必须在父的元素子链里"，
      原版留着 parent 会让这条检查误报——而 smextract / smcloze 落盘前都会跑它，
      不清 0 的话，删过一次元素的集合再 Extract/Cloze 就会被自己的自检拦下来；
    * 清 0 后死行就是一个"没有子元素的根"，树里仍然只有一棵真树（唯一的活根），
      死行被 VerifyContents 当 root 统计但不报错。
  要原子地照抄原版行为时，把 SM_DELETE_KEEP_PARENT 打开；那时调用方得自己知道
  VerifyContents 会把死行当孤儿报出来。

  ── 落盘 ─────────────────────────────────────────────────────────────
  CommitWrites 两阶段（照 smextract.CommitFiles 的算法）：先把所有要改的文件写成
  <name>.smops.tmp，全部成功后再逐个 rename 覆盖，中途失败按 .smops.bak 回滚。
  落盘前先跑 VerifyContents（contents 自检）、必要时 VerifyChains（文本引用链自检），
  不过就不写。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils,
  smcollection, smwrite, smtextreg, smcomponwr, smnumcodec;

const
  { 撤销日志：<collection>\info\smops.undo.dat }
  SM_UNDO_FILE = 'smops.undo.dat';
  SM_UNDO_MAGIC = 'SMOPSUND';                 { 8 字节 }
  SM_UNDO_VERSION = 1;
  SM_UNDO_HEADER = 8 + 4 + 4;                 { magic + version + count }
  SM_UNDO_RECSIZE = 4 + 4 + SM_CONTENT_SIZE;  { slot + titleTextId + 原始 contents 行 = 45 }

  { 删除时是否保留死行的 parent（= 原版行为）。默认 False，理由见文件头。 }
  SM_DELETE_KEEP_PARENT = False;

type
  TSMDeleteResult = record
    Ok: Boolean;
    Slot: Integer;
    ParentSlot: Integer;          { 删除前的父元素 }
    PrevSlot, NextSlot: Integer;  { 删除前的兄弟，用于恢复时插回原位 }
    Message: string;
    { ---- 以下为扩展字段，不影响上面五个约定字段 ---- }
    TitleId: Integer;                          { 删除前的 titleTextId }
    ComponPos: Integer;                        { 删除前的 componPos（本单元不动它） }
    ContentsRowBefore: array[0..SM_CONTENT_SIZE - 1] of Byte;  { 删除前的 contents 行 }
    DeletedCount: Integer;                     { 本次一共删了几个（DeleteSubtree 才会 > 1） }
  end;

  TSMRestoreResult = record
    Ok: Boolean;
    Slot: Integer;
    Message: string;
    RestoredTitleId: Integer;     { 恢复后的 titleTextId }
    RestoredCount: Integer;       { 恢复的元素个数（RestoreSubtree 才会 > 1） }
  end;

  TSMUndoEntry = record
    Slot: Integer;
    TitleId: Integer;
    Row: array[0..SM_CONTENT_SIZE - 1] of Byte;
  end;
  TSMUndoLog = array of TSMUndoEntry;

{ 逻辑删除一个元素（不物理删除记录，只标 titleTextId = -1）。
  有子元素时**拒绝**删除（Res.Message 说明有几个子元素）；要连子树一起删用
  DeleteSubtree。根元素（parent = 0）拒绝删除：树里必须留一个根。
  成功时 Res 里带回恢复所需的全部信息。 }
function DeleteElement(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMDeleteResult): Boolean;

{ 连子树一起删（先记所有后代，再把整棵子树的每一行标死、每条记录 titleTextId 置 -1，
  最后把子树根从父链上摘下来，父元素直接子数 -1、祖先子孙总数 -子树大小）。
  撤销日志里会留下子树里每一个元素的原始行，RestoreSubtree 能把整棵子树挂回去。 }
function DeleteSubtree(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMDeleteResult): Boolean;

{ 恢复一个被删除的元素，挂回原父元素的原位置。
  ParentSlot / PrevSlot 用 DeleteElement 返回的那两个值（只做交叉校验，以撤销日志为准）。 }
function RestoreElement(ACollection: TSMCollection; Slot, ParentSlot, PrevSlot: Integer;
  out Res: TSMRestoreResult): Boolean;

{ 恢复 slot 和它的整棵子树（撤销日志里按原来的 parent 关系认亲）。 }
function RestoreSubtree(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMRestoreResult): Boolean;

{ 把元素移到另一个父元素下（也用于重排顺序）。
  AfterSlot = 0 表示挂成 NewParent 的第一个子元素；否则挂在 AfterSlot 之后。
  拒绝把元素移进自己的子树（会造成环）。 }
function MoveElement(ACollection: TSMCollection; Slot, NewParent: Integer;
  AfterSlot: Integer; out Message: string): Boolean;

{ 重命名：改 titleTextId 指向的文本记录，或新建一条。
  文本长度不变时原地改 rtx 字节；长度变了就在 rtx 末尾追加一条新记录，把 mem 的
  rtxOffset/rtxLength 指过去（成员号、useCount、引用链全部不变，只是老字节留在原地
  成为死块——原版也是这么追加的）。ptr（按文本排序的索引）会重新定位这条成员。 }
function RenameElement(ACollection: TSMCollection; Slot: Integer;
  const NewTitle: string; out Message: string): Boolean;

{ 查 emptyslots.dat 的语义（只读，用于报告）。
  Detail 里是 ASCII 明细：原始 int32 列表、元素槽位数、\elements\ 里实际存在的槽位、
  按"空 filespace 槽位集合"假设推算出来的集合、以及两者的差异。 }
function InspectEmptySlots(ACollection: TSMCollection; out Detail: TStringList): Boolean;

{ 撤销日志里还剩多少条（0 = 没有可恢复的删除）。 }
function UndoDepth(ACollection: TSMCollection): Integer;

{ 直接读撤销日志（测试与 UI 层列"可恢复列表"用）。 }
function LoadUndoLog(ACollection: TSMCollection; out Log: TSMUndoLog;
  out Err: string): Boolean;

implementation

const
  TMP_EXT = '.smops.tmp';
  BAK_EXT = '.smops.bak';

type
  TSMFileWrite = record
    Path: string;
    Data: TBytes;
  end;
  TSMFileWrites = array of TSMFileWrite;
  TSMOpIntArray = array of Integer;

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

function InsertBytes(const Src, Ins: TBytes; At: Integer): TBytes;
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

{ ------------------------------------------------------------------ 落盘 }

procedure RollbackWrites(const Files: TSMFileWrites; const Baks: array of Boolean;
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

{ 两阶段落盘（算法与 smextract.CommitFiles 相同，只是 tmp/bak 后缀换成 .smops.*）：
  阶段 1 全部写 .tmp（任何一步失败就删掉已写的 tmp，原文件一个字节不动）；
  阶段 2 逐个 rename 覆盖（失败按 .bak 回滚）。 }
function CommitWrites(const Files: TSMFileWrites; out Err: string): Boolean;
var
  i, k, n, staged: Integer;
  target, tmp, bak: string;
  tmps: array of string;
  baks: array of Boolean;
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

{ ------------------------------------------------------------------ 路径 }

type
  TSMCollectionPaths = record
    Root: string;
    ElementInfo: string;
    Contents: string;
    Undo: string;
    ElementsDir: string;
    Rtx: string;
    Mem: string;
    Lst: string;
    Ptr: string;
  end;

function PathsOf(const Root: string): TSMCollectionPaths;
var
  b: string;
begin
  b := IncludeTrailingPathDelimiter(Root);
  Result.Root := b;
  Result.ElementInfo := b + 'info' + PathDelim + 'ElementInfo.dat';
  Result.Contents := b + 'info' + PathDelim + 'contents.dat';
  Result.Undo := b + 'info' + PathDelim + SM_UNDO_FILE;
  Result.ElementsDir := b + 'elements';
  Result.Rtx := b + 'registry' + PathDelim + 'Text.rtx';
  Result.Mem := b + 'registry' + PathDelim + 'Text.mem';
  Result.Lst := b + 'registry' + PathDelim + 'Text.lst';
  Result.Ptr := b + 'registry' + PathDelim + 'Text.ptr';
end;

{ ------------------------------------------------------------------ 撤销日志 }

function BuildUndoLog(const Log: TSMUndoLog): TBytes;
var
  i, n, off: Integer;
begin
  n := Length(Log);
  SetLength(Result, SM_UNDO_HEADER + n * SM_UNDO_RECSIZE);
  FillChar(Result[0], Length(Result), 0);
  Move(SM_UNDO_MAGIC[1], Result[0], 8);
  PutI32(Result, 8, SM_UNDO_VERSION);
  PutI32(Result, 12, n);
  off := SM_UNDO_HEADER;
  for i := 0 to n - 1 do
  begin
    PutI32(Result, off, Log[i].Slot);
    PutI32(Result, off + 4, Log[i].TitleId);
    Move(Log[i].Row[0], Result[off + 8], SM_CONTENT_SIZE);
    Inc(off, SM_UNDO_RECSIZE);
  end;
end;

function ParseUndoLog(const Data: TBytes; out Log: TSMUndoLog; out Err: string): Boolean;
var
  i, n, off: Integer;
  magic: string;
begin
  Result := False;
  Err := '';
  SetLength(Log, 0);
  if Length(Data) = 0 then
    Exit(True);                              { 空文件 = 没有撤销记录 }
  if Length(Data) < SM_UNDO_HEADER then
  begin
    Err := Format('undo log is %d bytes, shorter than the %d-byte header',
      [Length(Data), SM_UNDO_HEADER]);
    Exit;
  end;
  SetLength(magic, 8);
  Move(Data[0], magic[1], 8);
  if magic <> SM_UNDO_MAGIC then
  begin
    Err := 'undo log magic mismatch (not an smelementops undo file)';
    Exit;
  end;
  if GetI32(Data, 8) <> SM_UNDO_VERSION then
  begin
    Err := Format('undo log version %d, this unit understands %d',
      [GetI32(Data, 8), SM_UNDO_VERSION]);
    Exit;
  end;
  n := GetI32(Data, 12);
  if (n < 0) or (SM_UNDO_HEADER + n * SM_UNDO_RECSIZE > Length(Data)) then
  begin
    Err := Format('undo log declares %d records but only holds %d bytes',
      [n, Length(Data)]);
    Exit;
  end;
  SetLength(Log, n);
  off := SM_UNDO_HEADER;
  for i := 0 to n - 1 do
  begin
    Log[i].Slot := GetI32(Data, off);
    Log[i].TitleId := GetI32(Data, off + 4);
    Move(Data[off + 8], Log[i].Row[0], SM_CONTENT_SIZE);
    Inc(off, SM_UNDO_RECSIZE);
  end;
  Result := True;
end;

function FindUndo(const Log: TSMUndoLog; Slot: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(Log) do
    if Log[i].Slot = Slot then
      Exit(i);
end;

function RemoveUndo(var Log: TSMUndoLog; Slot: Integer): Boolean;
var
  i, n: Integer;
begin
  Result := False;
  i := FindUndo(Log, Slot);
  if i < 0 then
    Exit;
  n := Length(Log);
  if i < n - 1 then
    Move(Log[i + 1], Log[i], (n - 1 - i) * SizeOf(TSMUndoEntry));
  SetLength(Log, n - 1);
  Result := True;
end;

function UndoDepth(ACollection: TSMCollection): Integer;
var
  Log: TSMUndoLog;
  Data: TBytes;
  Ok: Boolean;
  Err: string;
begin
  Result := 0;
  if ACollection = nil then
    Exit;
  Data := LoadFileBytes(PathsOf(ACollection.Root).Undo, Ok);
  if not Ok then
    Exit;
  if ParseUndoLog(Data, Log, Err) then
    Result := Length(Log);
end;

function LoadUndoLog(ACollection: TSMCollection; out Log: TSMUndoLog;
  out Err: string): Boolean;
var
  Data: TBytes;
  Ok: Boolean;
begin
  Result := False;
  Err := '';
  SetLength(Log, 0);
  if ACollection = nil then
  begin
    Err := 'collection is nil';
    Exit;
  end;
  Data := LoadFileBytes(PathsOf(ACollection.Root).Undo, Ok);
  if not Ok then
    Exit(True);                       { 没有日志文件：空日志，不算错 }
  Result := ParseUndoLog(Data, Log, Err);
end;

{ ------------------------------------------------------------------ 小工具 }

function ElementInfoRows(const Info: TBytes): Integer;
begin
  Result := Length(Info) div SM_ELEMENT_SIZE;
end;

function RowSlice(const Conts: TBytes; Row: Integer): TBytes;
begin
  SetLength(Result, SM_CONTENT_SIZE);
  Move(Conts[(Row - 1) * SM_CONTENT_SIZE], Result[0], SM_CONTENT_SIZE);
end;

{ 直接数一行有几个直接子元素（沿子链走，不信 +25） }
function ChildCountOf(const Conts: TBytes; Row: Integer): Integer;
var
  cur, guard, n: Integer;
begin
  Result := 0;
  n := ContentsRows(Conts);
  if (Row < 1) or (Row > n) then
    Exit;
  cur := ContentsWord(Conts, Row, CT_FIRST);
  guard := 0;
  while (cur >= 1) and (cur <= n) and (guard <= n) do
  begin
    Inc(Result);
    cur := ContentsWord(Conts, cur, CT_NEXT);
    Inc(guard);
  end;
end;

function ChildrenOfSlot(const Conts: TBytes; Row: Integer): TSMOpIntArray;
var
  cur, guard, n, k: Integer;
begin
  SetLength(Result, 0);
  n := ContentsRows(Conts);
  if (Row < 1) or (Row > n) then
    Exit;
  cur := ContentsWord(Conts, Row, CT_FIRST);
  guard := 0;
  k := 0;
  while (cur >= 1) and (cur <= n) and (guard <= n) do
  begin
    SetLength(Result, k + 1);
    Result[k] := cur;
    Inc(k);
    cur := ContentsWord(Conts, cur, CT_NEXT);
    Inc(guard);
  end;
end;

{ 收集 Row 的全部子孙（不含自己），DFS 序 }
procedure CollectDescendants(const Conts: TBytes; Row: Integer; var List: TSMOpIntArray);
var
  kids: TSMOpIntArray;
  i, n: Integer;

  procedure Add(Value: Integer);
  begin
    SetLength(List, n + 1);
    List[n] := Value;
    Inc(n);
  end;

begin
  n := Length(List);
  kids := ChildrenOfSlot(Conts, Row);
  for i := 0 to High(kids) do
  begin
    Add(kids[i]);
    CollectDescendants(Conts, kids[i], List);
  end;
end;

function IntArrayIndexOf(const A: TSMOpIntArray; Value: Integer): Integer;
var
  i: Integer;
begin
  for i := 0 to High(A) do
    if A[i] = Value then
      Exit(i);
  Result := -1;
end;

{ 沿 parent 链往上找 Row 的祖先里有没有 Target（判断"移进自己的子树"） }
function IsAncestorOf(const Conts: TBytes; Target, Row: Integer): Boolean;
var
  cur, guard, n: Integer;
begin
  Result := False;
  n := ContentsRows(Conts);
  cur := Row;
  guard := 0;
  while (cur >= 1) and (cur <= n) and (guard <= n) do
  begin
    if cur = Target then
      Exit(True);
    cur := ContentsWord(Conts, cur, CT_PARENT);
    Inc(guard);
  end;
end;

{ 落盘前的 contents 自检。
  先按**严格**模式跑（和其它单元、tools\testwrite.pas 看到的行为完全一致）；
  只有严格模式报的错全部是"死行不在父链里"这一类（原版删过元素留下的痕迹）时，
  才退回宽松模式（SkipDeadRows）再确认一次。两种模式都过不了才算失败。
  Fail 返回严格模式的明细；Tolerant 说明是宽松模式救回来的。 }
function VerifyAfterChange(const Conts: TBytes; Detail: TStringList): Boolean;
var
  Strict: TStringList;
  OkStrict: Boolean;
  i, otherErrors: Integer;
  ln: string;
begin
  Strict := TStringList.Create;
  try
    OkStrict := VerifyContents(Conts, Strict, False);
    if OkStrict then
    begin
      Detail.Assign(Strict);
      Exit(True);
    end;
    { 严格模式失败：看看是不是只有死行/孤儿 parent 这类问题 }
    otherErrors := 0;
    for i := 0 to Strict.Count - 1 do
    begin
      ln := Strict[i];
      if Copy(ln, 1, 5) = 'ERROR' then
        if Pos('it is not in that parent child chain', ln) = 0 then
          Inc(otherErrors);
    end;
    if otherErrors = 0 then
    begin
      if VerifyContents(Conts, Detail, True) then
        Exit(True);
    end
    else
      Detail.Assign(Strict);
  finally
    Strict.Free;
  end;
  Result := False;
end;

procedure InitDeleteResult(out Res: TSMDeleteResult);
begin
  Res.Ok := False;
  Res.Slot := 0;
  Res.ParentSlot := 0;
  Res.PrevSlot := 0;
  Res.NextSlot := 0;
  Res.Message := '';
  Res.TitleId := 0;
  Res.ComponPos := -1;
  FillChar(Res.ContentsRowBefore, SizeOf(Res.ContentsRowBefore), 0);
  Res.DeletedCount := 0;
end;

procedure InitRestoreResult(out Res: TSMRestoreResult);
begin
  Res.Ok := False;
  Res.Slot := 0;
  Res.Message := '';
  Res.RestoredTitleId := 0;
  Res.RestoredCount := 0;
end;

procedure AddWrite(var Writes: TSMFileWrites; const Path: string; const Data: TBytes);
var
  k: Integer;
begin
  k := Length(Writes);
  SetLength(Writes, k + 1);
  Writes[k].Path := Path;
  Writes[k].Data := Data;
end;

{ ------------------------------------------------------------------ 删除 }

function DeleteElement(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMDeleteResult): Boolean;
var
  Paths: TSMCollectionPaths;
  Info, Conts, UndoData: TBytes;
  Log: TSMUndoLog;
  E: TSMUndoEntry;
  InfoOk, ContsOk: Boolean;
  rows, contsRows, n, kids, par, prevSlot, nextSlot, cc: Integer;
  Detail: TStringList;
  Writes: TSMFileWrites;
  Err: string;
begin
  Result := False;
  InitDeleteResult(Res);

  if ACollection = nil then
  begin
    Res.Message := 'collection is nil';
    Exit;
  end;
  if not DirectoryExists(ACollection.Root) then
  begin
    Res.Message := 'collection directory not found: ' + ACollection.Root;
    Exit;
  end;
  Paths := PathsOf(ACollection.Root);

  Info := LoadFileBytes(Paths.ElementInfo, InfoOk);
  if not InfoOk then
  begin
    Res.Message := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  Conts := LoadFileBytes(Paths.Contents, ContsOk);
  if not ContsOk then
  begin
    Res.Message := 'cannot read info\contents.dat';
    Exit;
  end;
  if not LoadUndoLog(ACollection, Log, Err) then
  begin
    Res.Message := 'undo log is unusable: ' + Err;
    Exit;
  end;

  if (Length(Info) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    Res.Message := 'ElementInfo.dat is not a whole number of 118-byte records';
    Exit;
  end;
  if (Length(Conts) mod SM_CONTENT_SIZE) <> 0 then
  begin
    Res.Message := 'contents.dat is not a whole number of 37-byte records';
    Exit;
  end;
  rows := ElementInfoRows(Info);
  contsRows := ContentsRows(Conts);
  if (Slot < 1) or (Slot > rows) or (Slot > contsRows) then
  begin
    Res.Message := Format('slot %d out of range (1..%d element records, 1..%d contents rows)',
      [Slot, rows, contsRows]);
    Exit;
  end;

  Res.Slot := Slot;
  Res.TitleId := GetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID);
  Res.ComponPos := GetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_COMPON_POS);
  if Res.TitleId = SM_FREE_TITLE_ID then
  begin
    Res.Message := Format('slot %d is already deleted (titleTextId = -1)', [Slot]);
    Exit;
  end;
  if IsDeadRow(Conts, Slot) then
  begin
    Res.Message := Format('slot %d is already marked deleted in contents.dat (flags <> 0)', [Slot]);
    Exit;
  end;

  par := ContentsWord(Conts, Slot, CT_PARENT);
  prevSlot := ContentsWord(Conts, Slot, CT_PREV);
  nextSlot := ContentsWord(Conts, Slot, CT_NEXT);
  Res.ParentSlot := par;
  Res.PrevSlot := prevSlot;
  Res.NextSlot := nextSlot;
  if par = 0 then
  begin
    Res.Message := Format('slot %d is the root element (parent = 0); the tree must keep a root', [Slot]);
    Exit;
  end;
  kids := ChildCountOf(Conts, Slot);
  if kids > 0 then
  begin
    Res.Message := Format('slot %d still has %d child element(s); delete them first ' +
      'or use DeleteSubtree', [Slot, kids]);
    Exit;
  end;

  { 原始行留档（恢复用） }
  Move(Conts[(Slot - 1) * SM_CONTENT_SIZE], Res.ContentsRowBefore[0], SM_CONTENT_SIZE);
  E.Slot := Slot;
  E.TitleId := Res.TitleId;
  Move(Res.ContentsRowBefore[0], E.Row[0], SM_CONTENT_SIZE);

  { 1) 兄弟链：前一兄弟的 next / 后一兄弟的 prev，以及父元素的 first/last }
  if prevSlot <> 0 then
    SetContentsWord(Conts, prevSlot, CT_NEXT, Word(nextSlot))
  else
    SetContentsWord(Conts, par, CT_FIRST, Word(nextSlot));
  if nextSlot <> 0 then
    SetContentsWord(Conts, nextSlot, CT_PREV, Word(prevSlot))
  else
    SetContentsWord(Conts, par, CT_LAST, Word(prevSlot));

  { 2) 父元素直接子数 -1，父元素及所有祖先子孙总数 -1 }
  cc := ContentsWord(Conts, par, CT_CHILD_COUNT);
  if cc > 0 then
    SetContentsWord(Conts, par, CT_CHILD_COUNT, Word(cc - 1));
  BumpAncestors(Conts, par, -1, contsRows);

  { 3) 死行：flags = 1，first/last/prev/next/desc/ccount 清 0（parent 见 SM_DELETE_KEEP_PARENT） }
  MarkRowDead(Conts, Slot, SM_DELETE_KEEP_PARENT);

  { 4) 元素记录：titleTextId = -1，其余（含 componPos / templateId / ordinal）原样保留 }
  PutI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID, SM_FREE_TITLE_ID);

  { 5) 落盘前自检 }
  Detail := TStringList.Create;
  try
    if not VerifyAfterChange(Conts, Detail) then
    begin
      Res.Message := 'contents self-check failed: ' + Detail.Text;
      Exit;
    end;
  finally
    Detail.Free;
  end;

  { 6) 撤销日志追加一条 }
  n := Length(Log);
  SetLength(Log, n + 1);
  Log[n] := E;
  UndoData := BuildUndoLog(Log);

  SetLength(Writes, 0);
  AddWrite(Writes, Paths.ElementInfo, Info);
  AddWrite(Writes, Paths.Contents, Conts);
  AddWrite(Writes, Paths.Undo, UndoData);
  if not CommitWrites(Writes, Err) then
  begin
    Res.Message := 'commit failed: ' + Err;
    Exit;
  end;

  Res.Ok := True;
  Res.DeletedCount := 1;
  Res.Message := Format('deleted slot %d (titleTextId %d), was child %d/%d of slot %d',
    [Slot, Res.TitleId, prevSlot, nextSlot, par]);
  Result := True;
end;

function DeleteSubtree(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMDeleteResult): Boolean;
var
  Paths: TSMCollectionPaths;
  Info, Conts, UndoData: TBytes;
  Log: TSMUndoLog;
  InfoOk, ContsOk: Boolean;
  rows, contsRows, par, prevSlot, nextSlot, cc, total, i, s, titleId, n: Integer;
  Sub: TSMOpIntArray;
  E: TSMUndoEntry;
  Detail: TStringList;
  Writes: TSMFileWrites;
  Err: string;
begin
  Result := False;
  InitDeleteResult(Res);

  if ACollection = nil then
  begin
    Res.Message := 'collection is nil';
    Exit;
  end;
  Paths := PathsOf(ACollection.Root);
  Info := LoadFileBytes(Paths.ElementInfo, InfoOk);
  Conts := LoadFileBytes(Paths.Contents, ContsOk);
  if not (InfoOk and ContsOk) then
  begin
    Res.Message := 'cannot read info\ElementInfo.dat or info\contents.dat';
    Exit;
  end;
  if not LoadUndoLog(ACollection, Log, Err) then
  begin
    Res.Message := 'undo log is unusable: ' + Err;
    Exit;
  end;
  rows := ElementInfoRows(Info);
  contsRows := ContentsRows(Conts);
  if (Slot < 1) or (Slot > rows) or (Slot > contsRows) then
  begin
    Res.Message := Format('slot %d out of range (1..%d)', [Slot, rows]);
    Exit;
  end;
  titleId := GetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID);
  if titleId = SM_FREE_TITLE_ID then
  begin
    Res.Message := Format('slot %d is already deleted', [Slot]);
    Exit;
  end;
  par := ContentsWord(Conts, Slot, CT_PARENT);
  prevSlot := ContentsWord(Conts, Slot, CT_PREV);
  nextSlot := ContentsWord(Conts, Slot, CT_NEXT);
  if par = 0 then
  begin
    Res.Message := Format('slot %d is the root element (parent = 0); the tree must keep a root', [Slot]);
    Exit;
  end;

  { 子树成员：自己 + 全部子孙 }
  SetLength(Sub, 1);
  Sub[0] := Slot;
  CollectDescendants(Conts, Slot, Sub);
  total := Length(Sub);

  Res.Slot := Slot;
  Res.ParentSlot := par;
  Res.PrevSlot := prevSlot;
  Res.NextSlot := nextSlot;
  Res.TitleId := titleId;
  Res.ComponPos := GetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_COMPON_POS);
  Move(Conts[(Slot - 1) * SM_CONTENT_SIZE], Res.ContentsRowBefore[0], SM_CONTENT_SIZE);
  Res.DeletedCount := total;

  { 先把整棵子树的原始行都记进撤销日志，再动手 }
  for i := 0 to total - 1 do
  begin
    s := Sub[i];
    E.Slot := s;
    E.TitleId := GetI32(Info, (s - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID);
    Move(Conts[(s - 1) * SM_CONTENT_SIZE], E.Row[0], SM_CONTENT_SIZE);
    n := Length(Log);
    SetLength(Log, n + 1);
    Log[n] := E;
  end;

  { 子树根从父链上摘下来 }
  if prevSlot <> 0 then
    SetContentsWord(Conts, prevSlot, CT_NEXT, Word(nextSlot))
  else
    SetContentsWord(Conts, par, CT_FIRST, Word(nextSlot));
  if nextSlot <> 0 then
    SetContentsWord(Conts, nextSlot, CT_PREV, Word(prevSlot))
  else
    SetContentsWord(Conts, par, CT_LAST, Word(prevSlot));
  cc := ContentsWord(Conts, par, CT_CHILD_COUNT);
  if cc > 0 then
    SetContentsWord(Conts, par, CT_CHILD_COUNT, Word(cc - 1));

  { 父元素及所有祖先减掉整棵子树的大小 }
  BumpAncestors(Conts, par, -total, contsRows);

  { 子树里每一行都标死，每条记录的 titleTextId 置 -1 }
  for i := 0 to total - 1 do
  begin
    s := Sub[i];
    MarkRowDead(Conts, s, SM_DELETE_KEEP_PARENT);
    PutI32(Info, (s - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID, SM_FREE_TITLE_ID);
  end;

  Detail := TStringList.Create;
  try
    if not VerifyAfterChange(Conts, Detail) then
    begin
      Res.Message := 'contents self-check failed: ' + Detail.Text;
      Exit;
    end;
  finally
    Detail.Free;
  end;

  UndoData := BuildUndoLog(Log);
  SetLength(Writes, 0);
  AddWrite(Writes, Paths.ElementInfo, Info);
  AddWrite(Writes, Paths.Contents, Conts);
  AddWrite(Writes, Paths.Undo, UndoData);
  if not CommitWrites(Writes, Err) then
  begin
    Res.Message := 'commit failed: ' + Err;
    Exit;
  end;

  Res.Ok := True;
  Res.Message := Format('deleted slot %d and %d descendant(s) (%d elements), was child of slot %d',
    [Slot, total - 1, total, par]);
  Result := True;
end;

{ ------------------------------------------------------------------ 恢复 }
function RestoreCore(ACollection: TSMCollection; Slot, ParentSlot, PrevSlot: Integer;
  Subtree: Boolean; out Res: TSMRestoreResult): Boolean;
var
  Paths: TSMCollectionPaths;
  Info, Conts, UndoData: TBytes;
  Log: TSMUndoLog;
  InfoOk, ContsOk: Boolean;
  idx, i, j, contsRows, titleId, par, prevSib, nextSlot, cc, total: Integer;
  Entry: TSMUndoEntry;
  Members: TSMOpIntArray;
  Detail: TStringList;
  Writes: TSMFileWrites;
  Err, note: string;

  function RowParent(const R: TSMUndoEntry): Integer;
  begin
    Result := Word(R.Row[CT_PARENT]) or (Word(R.Row[CT_PARENT + 1]) shl 8);
  end;

begin
  Result := False;
  InitRestoreResult(Res);
  note := '';

  if ACollection = nil then
  begin
    Res.Message := 'collection is nil';
    Exit;
  end;
  Paths := PathsOf(ACollection.Root);
  Info := LoadFileBytes(Paths.ElementInfo, InfoOk);
  Conts := LoadFileBytes(Paths.Contents, ContsOk);
  if not (InfoOk and ContsOk) then
  begin
    Res.Message := 'cannot read info\ElementInfo.dat or info\contents.dat';
    Exit;
  end;
  if not LoadUndoLog(ACollection, Log, Err) then
  begin
    Res.Message := 'undo log is unusable: ' + Err;
    Exit;
  end;
  idx := FindUndo(Log, Slot);
  if idx < 0 then
  begin
    Res.Message := Format('no undo record for slot %d in info\%s', [Slot, SM_UNDO_FILE]);
    Exit;
  end;
  contsRows := ContentsRows(Conts);

  { 日志里的那一条就是权威：先确认这个槽位现在还是"已删除"状态 }
  if (Slot < 1) or (Slot > ElementInfoRows(Info)) or (Slot > contsRows) then
  begin
    Res.Message := Format('slot %d is outside the current element table', [Slot]);
    Exit;
  end;
  titleId := GetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID);
  if titleId <> SM_FREE_TITLE_ID then
  begin
    Res.Message := Format('slot %d is occupied again (titleTextId = %d); ' +
      'the slot was reused after the delete, restoring would overwrite it',
      [Slot, titleId]);
    Exit;
  end;
  if not IsDeadRow(Conts, Slot) then
  begin
    Res.Message := Format('slot %d is not marked deleted in contents.dat (flags = 0)', [Slot]);
    Exit;
  end;

  { 要恢复的成员集合 }
  SetLength(Members, 0);
  SetLength(Members, 1);
  Members[0] := Slot;
  if Subtree then
  begin
    { 按日志里的 parent 关系，把以 Slot 为根的子树成员都找出来（BFS 到不动为止） }
    i := 0;
    while i < Length(Members) do
    begin
      for j := 0 to High(Log) do
        if RowParent(Log[j]) = Members[i] then
          if IntArrayIndexOf(Members, Log[j].Slot) < 0 then
          begin
            SetLength(Members, Length(Members) + 1);
            Members[High(Members)] := Log[j].Slot;
          end;
      Inc(i);
    end;
  end;
  total := Length(Members);

  { 每个成员都必须还是"已删除"状态，否则整笔放弃，免得写坏别人的数据 }
  for i := 1 to total - 1 do
  begin
    if (Members[i] < 1) or (Members[i] > ElementInfoRows(Info)) or (Members[i] > contsRows) then
    begin
      Res.Message := Format('subtree member slot %d is outside the current element table',
        [Members[i]]);
      Exit;
    end;
    if GetI32(Info, (Members[i] - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID) <> SM_FREE_TITLE_ID then
    begin
      Res.Message := Format('subtree member slot %d was reused after the delete', [Members[i]]);
      Exit;
    end;
  end;

  { 1) 逐行写回原始 37 字节（子树内部的 first/last/prev/next/desc/ccount 一次到位） }
  for i := 0 to total - 1 do
  begin
    j := FindUndo(Log, Members[i]);
    if j < 0 then
      Continue;
    Entry := Log[j];
    Move(Entry.Row[0], Conts[(Members[i] - 1) * SM_CONTENT_SIZE], SM_CONTENT_SIZE);
    PutI32(Info, (Members[i] - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID, Entry.TitleId);
  end;

  { 2) 只有子树根需要接到外部父链上 }
  j := FindUndo(Log, Slot);
  Entry := Log[j];
  par := RowParent(Entry);
  prevSib := Word(Entry.Row[CT_PREV]) or (Word(Entry.Row[CT_PREV + 1]) shl 8);
  nextSlot := Word(Entry.Row[CT_NEXT]) or (Word(Entry.Row[CT_NEXT + 1]) shl 8);
  if (ParentSlot <> 0) and (ParentSlot <> par) then
    note := Format(' (caller said parent %d, undo log says %d; using the log)',
      [ParentSlot, par]);
  if (PrevSlot <> 0) and (PrevSlot <> prevSib) then
    note := note + Format(' (caller said prev %d, undo log says %d; using the log)',
      [PrevSlot, prevSib]);
  if (par < 1) or (par > contsRows) then
  begin
    Res.Message := Format('undo record for slot %d has parent %d, outside 1..%d',
      [Slot, par, contsRows]);
    Exit;
  end;
  if IsDeadRow(Conts, par) then
  begin
    Res.Message := Format('the former parent (slot %d) is deleted as well; ' +
      'restore it first', [par]);
    Exit;
  end;

  if prevSib <> 0 then
  begin
    if (prevSib < 1) or (prevSib > contsRows) or IsDeadRow(Conts, prevSib) then
    begin
      Res.Message := Format('former previous sibling (slot %d) is gone or deleted; ' +
        'restore it first', [prevSib]);
      Exit;
    end;
    SetContentsWord(Conts, prevSib, CT_NEXT, Word(Slot));
  end
  else
    SetContentsWord(Conts, par, CT_FIRST, Word(Slot));

  if nextSlot <> 0 then
  begin
    if (nextSlot < 1) or (nextSlot > contsRows) or IsDeadRow(Conts, nextSlot) then
    begin
      Res.Message := Format('former next sibling (slot %d) is gone or deleted; ' +
        'restore it first', [nextSlot]);
      Exit;
    end;
    SetContentsWord(Conts, nextSlot, CT_PREV, Word(Slot));
  end
  else
    SetContentsWord(Conts, par, CT_LAST, Word(Slot));

  { 3) 父元素直接子数 +1，父元素及祖先子孙总数 +子树大小 }
  cc := ContentsWord(Conts, par, CT_CHILD_COUNT);
  SetContentsWord(Conts, par, CT_CHILD_COUNT, Word(cc + 1));
  BumpAncestors(Conts, par, total, contsRows);

  Detail := TStringList.Create;
  try
    if not VerifyAfterChange(Conts, Detail) then
    begin
      Res.Message := 'contents self-check failed after restore: ' + Detail.Text;
      Exit;
    end;
  finally
    Detail.Free;
  end;

  { 4) 从撤销日志里删掉这些条目 }
  for i := 0 to total - 1 do
    RemoveUndo(Log, Members[i]);
  UndoData := BuildUndoLog(Log);

  SetLength(Writes, 0);
  AddWrite(Writes, Paths.ElementInfo, Info);
  AddWrite(Writes, Paths.Contents, Conts);
  AddWrite(Writes, Paths.Undo, UndoData);
  if not CommitWrites(Writes, Err) then
  begin
    Res.Message := 'commit failed: ' + Err;
    Exit;
  end;

  { 撤销日志空了就把文件删掉：全恢复完的集合里不留本单元的任何痕迹 }
  if (Length(Log) = 0) and FileExists(Paths.Undo) then
    DeleteFile(Paths.Undo);

  Res.Ok := True;
  Res.Slot := Slot;
  Res.RestoredCount := total;
  Res.RestoredTitleId := GetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID);
  Res.Message := Format('restored slot %d (%d element(s)) as child %d/%d of slot %d%s',
    [Slot, total, prevSib, nextSlot, par, note]);
  Result := True;
end;

function RestoreElement(ACollection: TSMCollection; Slot, ParentSlot, PrevSlot: Integer;
  out Res: TSMRestoreResult): Boolean;
begin
  Result := RestoreCore(ACollection, Slot, ParentSlot, PrevSlot, False, Res);
end;

function RestoreSubtree(ACollection: TSMCollection; Slot: Integer;
  out Res: TSMRestoreResult): Boolean;
begin
  Result := RestoreCore(ACollection, Slot, 0, 0, True, Res);
end;

{ ------------------------------------------------------------------ 移动 }

function MoveElement(ACollection: TSMCollection; Slot, NewParent: Integer;
  AfterSlot: Integer; out Message: string): Boolean;
var
  Paths: TSMCollectionPaths;
  Info, Conts: TBytes;
  InfoOk, ContsOk: Boolean;
  rows, contsRows, oldParent, prevRow, nextRow, cc: Integer;
  Detail: TStringList;
  Writes: TSMFileWrites;
  Err: string;
begin
  Result := False;
  Message := '';
  if ACollection = nil then
  begin
    Message := 'collection is nil';
    Exit;
  end;
  Paths := PathsOf(ACollection.Root);
  Info := LoadFileBytes(Paths.ElementInfo, InfoOk);
  Conts := LoadFileBytes(Paths.Contents, ContsOk);
  if not (InfoOk and ContsOk) then
  begin
    Message := 'cannot read info\ElementInfo.dat or info\contents.dat';
    Exit;
  end;
  rows := ElementInfoRows(Info);
  contsRows := ContentsRows(Conts);
  if (Slot < 1) or (Slot > rows) or (Slot > contsRows) then
  begin
    Message := Format('slot %d out of range (1..%d)', [Slot, rows]);
    Exit;
  end;
  if (NewParent < 1) or (NewParent > rows) or (NewParent > contsRows) then
  begin
    Message := Format('new parent %d out of range (1..%d)', [NewParent, rows]);
    Exit;
  end;
  if Slot = NewParent then
  begin
    Message := 'an element cannot be moved into itself';
    Exit;
  end;
  if GetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID) = SM_FREE_TITLE_ID then
  begin
    Message := Format('slot %d is deleted; restore it before moving it', [Slot]);
    Exit;
  end;
  if GetI32(Info, (NewParent - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID) = SM_FREE_TITLE_ID then
  begin
    Message := Format('new parent %d is deleted', [NewParent]);
    Exit;
  end;
  if IsDeadRow(Conts, Slot) or IsDeadRow(Conts, NewParent) then
  begin
    Message := 'slot or new parent is marked deleted in contents.dat';
    Exit;
  end;
  if IsAncestorOf(Conts, Slot, NewParent) then
  begin
    Message := Format('slot %d is an ancestor of %d: moving would create a cycle',
      [Slot, NewParent]);
    Exit;
  end;
  if (AfterSlot < 0) or (AfterSlot > contsRows) then
  begin
    Message := Format('after slot %d out of range (0..%d)', [AfterSlot, contsRows]);
    Exit;
  end;
  if AfterSlot = Slot then
  begin
    Message := 'cannot insert an element after itself';
    Exit;
  end;
  if AfterSlot <> 0 then
  begin
    if ContentsWord(Conts, AfterSlot, CT_PARENT) <> NewParent then
    begin
      Message := Format('after slot %d is not a child of %d', [AfterSlot, NewParent]);
      Exit;
    end;
    if IsDeadRow(Conts, AfterSlot) then
    begin
      Message := Format('after slot %d is marked deleted', [AfterSlot]);
      Exit;
    end;
  end;

  oldParent := ContentsWord(Conts, Slot, CT_PARENT);
  if (oldParent = NewParent) and (ContentsWord(Conts, Slot, CT_PREV) = AfterSlot) then
  begin
    Message := Format('slot %d is already at that position under %d', [Slot, NewParent]);
    Exit(True);
  end;

  { 摘下来（DetachRow 顺手修好旧父的 first/last、旧父直接子数 -1、旧祖先子孙总数 -1） }
  DetachRow(Conts, Slot, contsRows);

  { 挂到 AfterSlot 之后（AfterSlot = 0 → 挂成第一个子元素） }
  prevRow := AfterSlot;
  if prevRow <> 0 then
    nextRow := ContentsWord(Conts, prevRow, CT_NEXT)
  else
    nextRow := ContentsWord(Conts, NewParent, CT_FIRST);

  SetContentsWord(Conts, Slot, CT_PARENT, Word(NewParent));
  SetContentsWord(Conts, Slot, CT_PREV, Word(prevRow));
  SetContentsWord(Conts, Slot, CT_NEXT, Word(nextRow));
  if prevRow <> 0 then
    SetContentsWord(Conts, prevRow, CT_NEXT, Word(Slot))
  else
    SetContentsWord(Conts, NewParent, CT_FIRST, Word(Slot));
  if nextRow <> 0 then
    SetContentsWord(Conts, nextRow, CT_PREV, Word(Slot))
  else
    SetContentsWord(Conts, NewParent, CT_LAST, Word(Slot));

  cc := ContentsWord(Conts, NewParent, CT_CHILD_COUNT);
  SetContentsWord(Conts, NewParent, CT_CHILD_COUNT, Word(cc + 1));
  BumpAncestors(Conts, NewParent, 1, ContentsRows(Conts));

  Detail := TStringList.Create;
  try
    if not VerifyAfterChange(Conts, Detail) then
    begin
      Message := 'contents self-check failed: ' + Detail.Text;
      Exit;
    end;
  finally
    Detail.Free;
  end;

  SetLength(Writes, 0);
  AddWrite(Writes, Paths.Contents, Conts);
  if not CommitWrites(Writes, Err) then
  begin
    Message := 'commit failed: ' + Err;
    Exit;
  end;

  Message := Format('moved slot %d: parent %d -> %d, after %d', [Slot, oldParent, NewParent, AfterSlot]);
  Result := True;
end;

{ ------------------------------------------------------------------ 重命名 }

{ 把 ptr 里 member 这一条挪到它在新文本下的排序位置。ptr 只存成员号，
  顺序 = 成员文本的排序键字节序（见 smtextreg）。 }
function RepositionPtrEntry(const Ptr, Mem, Rtx: TBytes; Member: Integer;
  const NewText: TBytes): TBytes;
var
  i, insertAt, k: Integer;
  without: TBytes;
  ids: TSMTextMem;
  entry: TBytes;
  entryId: Integer;
begin
  { 先造一份"不含该成员"的 ptr }
  SetLength(without, 0);
  i := 0;
  while i + SM_TEXT_PTRREC <= Length(Ptr) do
  begin
    entryId := GetI32(Ptr, i);
    if entryId <> Member then
    begin
      k := Length(without);
      SetLength(without, k + SM_TEXT_PTRREC);
      Move(Ptr[i], without[k], SM_TEXT_PTRREC);
    end;
    Inc(i, SM_TEXT_PTRREC);
  end;

  ids := ParseMem(Mem);
  insertAt := PtrInsertPosition(without, ids, Rtx, NewText, 0);

  SetLength(entry, SM_TEXT_PTRREC);
  PutI32(entry, 0, Member);
  Result := InsertBytes(without, entry, insertAt);
end;

function RenameElement(ACollection: TSMCollection; Slot: Integer;
  const NewTitle: string; out Message: string): Boolean;
var
  Paths: TSMCollectionPaths;
  Info, Rtx, Mem, Lst, Ptr: TBytes;
  OkInfo, OkRtx, OkMem, OkLst, OkPtr: Boolean;
  rows, titleId, base, oldLen, newLen, i, NewTitleId: Integer;
  NewBytes: TBytes;
  PtrDone: Boolean;
  Chains: TStringList;
  Writes: TSMFileWrites;
  Err: string;
begin
  Result := False;
  Message := '';
  if ACollection = nil then
  begin
    Message := 'collection is nil';
    Exit;
  end;
  Paths := PathsOf(ACollection.Root);
  Info := LoadFileBytes(Paths.ElementInfo, OkInfo);
  Rtx := LoadFileBytes(Paths.Rtx, OkRtx);
  Mem := LoadFileBytes(Paths.Mem, OkMem);
  Lst := LoadFileBytes(Paths.Lst, OkLst);
  Ptr := LoadFileBytes(Paths.Ptr, OkPtr);
  if not (OkInfo and OkRtx and OkMem and OkLst and OkPtr) then
  begin
    Message := 'cannot read ElementInfo.dat / registry\Text.rtx/.mem/.lst/.ptr';
    Exit;
  end;
  rows := ElementInfoRows(Info);
  if (Slot < 1) or (Slot > rows) then
  begin
    Message := Format('slot %d out of range (1..%d)', [Slot, rows]);
    Exit;
  end;
  base := (Slot - 1) * SM_ELEMENT_SIZE;
  titleId := GetI32(Info, base + EI_TITLE_ID);
  if titleId = SM_FREE_TITLE_ID then
  begin
    Message := Format('slot %d is deleted (titleTextId = -1); restore it before renaming', [Slot]);
    Exit;
  end;
  if (titleId < 1) or ((titleId - 1) * SM_TEXT_MEMREC + SM_TEXT_MEMREC > Length(Mem)) then
  begin
    Message := Format('slot %d: titleTextId %d is not a text member (mem holds %d)',
      [Slot, titleId, Length(Mem) div SM_TEXT_MEMREC]);
    Exit;
  end;

  NewBytes := StrToRawBytes(NewTitle);
  if Length(NewBytes) = 0 then
  begin
    Message := 'new title is empty';
    Exit;
  end;
  for i := 0 to Length(NewBytes) - 1 do
    if NewBytes[i] = 0 then
    begin
      Message := 'new title contains 0x00, which would collide with the rtx record separator';
      Exit;
    end;

  oldLen := GetI32(Mem, (titleId - 1) * SM_TEXT_MEMREC + SM_MEM_RTX_LENGTH) - SM_RTX_TRAIL_SIZE;
  newLen := Length(NewBytes);
  NewTitleId := titleId;
  PtrDone := False;

  if newLen = oldLen then
  begin
    { 长度不变：原地改 rtx 的那几个字节，mem 一个字节都不动。
      只需要把 ptr（按文本排序的索引）里这条成员挪到新的排序位置。 }
    i := GetI32(Mem, (titleId - 1) * SM_TEXT_MEMREC + SM_MEM_RTX_OFFSET) - 1;
    if (i < 0) or (i + newLen > Length(Rtx)) then
    begin
      Message := Format('member %d rtx window [%d..%d) is outside Text.rtx (%d bytes)',
        [titleId, i, i + newLen, Length(Rtx)]);
      Exit;
    end;
    Move(NewBytes[0], Rtx[i], newLen);
  end
  else
  begin
    { 长度变了：新建一条文本记录，把元素记录 +2 指过去。
      为什么不改写原记录：
        * Text.rtx 不是"一条接一条"的密集布局——里面本来就有大量被弃用的
          0x02 填充块（EXTEST_base 的 rtx 2167 字节里，能被 5 个 mem 记录覆盖的
          只有 168 字节，剩下 1918 字节是 0x02 填充），所以"顺序扫描重建 rtx"这条路
          会在这里直接踩到填充块上，把别的成员的 rtxOffset 改坏（实测过）；
        * 在 rtx 末尾追加一条**同成员号**的记录也不行：smcollection.TextPool 按
          成员号线性认亲，先出现的那条赢，标题读回来还是旧文本（实测过）；
        * 原版自己替换正文时也是**新开成员**（旧记录的字节被 0x02 覆盖，成员号不再指向它，
          见 EXTEST 里那些 0x02 填充块），所以这里沿用同一条路：AddTextLinked 追加
          新成员、挂新 lst 节点、按排序键插进 ptr，然后把 +2 改成新成员号。
      代价：改一次标题就多一条文本记录（原版同样如此）。 }
    try
      NewTitleId := AddTextLinked(Rtx, Mem, Lst, Ptr, NewBytes, Slot);
    except
      on Ex: Exception do
      begin
        Message := 'registry write failed: ' + Ex.Message;
        Exit;
      end;
    end;
    PutI32(Info, base + EI_TITLE_ID, NewTitleId);
    PtrDone := True;                    { AddTextLinked 已经把 ptr 插好 }
  end;

  { ptr 重新定位（原地改名时成员号不变，排序位置随文本变） }
  if (not PtrDone) and (Length(Ptr) >= SM_TEXT_PTRREC) then
    Ptr := RepositionPtrEntry(Ptr, Mem, Rtx, titleId, NewBytes);

  { 引用链自检：改名不该动已有节点的 useCount/链长 }
  Chains := VerifyChains(Mem, Lst);
  try
    if Chains.Count > 0 then
    begin
      Message := 'registry chain self-check failed: ' + Chains.Text;
      Exit;
    end;
  finally
    Chains.Free;
  end;

  SetLength(Writes, 0);
  AddWrite(Writes, Paths.Rtx, Rtx);
  AddWrite(Writes, Paths.Mem, Mem);
  AddWrite(Writes, Paths.Lst, Lst);
  AddWrite(Writes, Paths.Ptr, Ptr);
  if NewTitleId <> titleId then
    AddWrite(Writes, Paths.ElementInfo, Info);
  if not CommitWrites(Writes, Err) then
  begin
    Message := 'commit failed: ' + Err;
    Exit;
  end;

  if NewTitleId = titleId then
    Message := Format('renamed slot %d: member %d rewritten in place, %d -> %d bytes',
      [Slot, titleId, oldLen, newLen])
  else
    Message := Format('renamed slot %d: new text member %d (%d bytes, was member %d/%d bytes)',
      [Slot, NewTitleId, newLen, titleId, oldLen]);
  Result := True;
end;

{ ------------------------------------------------------------------ emptyslots.dat }

{ 列 <root>\elements\ 里出现过的槽位号（1.N.HTM / N.del / N.lnk 都算）。
  返回升序去重的槽位数组。 }
function SlotsWithFiles(const Dir: string): TSMOpIntArray;
var
  sr: TSearchRec;
  namePart: string;
  v, i, n, pass, tmp: Integer;
  found: Boolean;
begin
  SetLength(Result, 0);
  n := 0;
  if not DirectoryExists(Dir) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr) = 0 then
  begin
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
        Continue;
      namePart := ChangeFileExt(sr.Name, '');
      v := StrToIntDef(namePart, -1);
      if v < 1 then
        Continue;
      found := False;
      for i := 0 to n - 1 do
        if Result[i] = v then
        begin
          found := True;
          Break;
        end;
      if found then
        Continue;
      SetLength(Result, n + 1);
      Result[n] := v;
      Inc(n);
    until FindNext(sr) <> 0;
    FindClose(sr);
  end;
  { 插入排序（槽位数很少） }
  for pass := 1 to n - 1 do
  begin
    tmp := Result[pass];
    i := pass - 1;
    while (i >= 0) and (Result[i] > tmp) do
    begin
      Result[i + 1] := Result[i];
      Dec(i);
    end;
    Result[i + 1] := tmp;
  end;
end;

function InspectEmptySlots(ACollection: TSMCollection; out Detail: TStringList): Boolean;
var
  Paths: TSMCollectionPaths;
  Data, Info: TBytes;
  Ok, OkInfo: Boolean;
  n32, i, rows, slotCount, maxEntry, freeCount, staleNow, k: Integer;
  Raw: TSMOpIntArray;
  WithFiles: TSMOpIntArray;
  IsFree: array of Boolean;
  SetMatch, DescOK: Boolean;
  s: string;
begin
  Result := False;
  Detail.Clear;
  if ACollection = nil then
  begin
    Detail.Add('ERROR collection is nil');
    Exit;
  end;
  Paths := PathsOf(ACollection.Root);
  Data := LoadFileBytes(IncludeTrailingPathDelimiter(Paths.Root) + 'info' + PathDelim +
    'emptyslots.dat', Ok);
  Info := LoadFileBytes(Paths.ElementInfo, OkInfo);
  rows := 0;
  if OkInfo then
    rows := ElementInfoRows(Info);

  if not Ok then
  begin
    Detail.Add('file=info\emptyslots.dat missing');
    Result := False;
    Exit;
  end;

  n32 := Length(Data) div 4;
  SetLength(Raw, n32);
  for i := 0 to n32 - 1 do
    Raw[i] := GetI32(Data, i * 4);

  Detail.Add(Format('file=info\emptyslots.dat bytes=%d int32_count=%d', [Length(Data), n32]));
  s := 'raw=[';
  for i := 0 to n32 - 1 do
  begin
    if i > 0 then
      s := s + ', ';
    s := s + IntToStr(Raw[i]);
  end;
  s := s + ']';
  Detail.Add(s);
  Detail.Add(Format('element_records=%d', [rows]));

  { 假设 A：这是"空 filespace 槽位集合"——槽位 1..slotCount 里，
    \elements\ 下没有任何文件的那些槽位。 }
  slotCount := rows;
  maxEntry := 0;
  for i := 0 to n32 - 1 do
    if Raw[i] > maxEntry then
      maxEntry := Raw[i];
  if maxEntry > slotCount then
    slotCount := maxEntry;
  Detail.Add(Format('slot_count_guess=%d (max(element_records, max entry))', [slotCount]));

  WithFiles := SlotsWithFiles(Paths.ElementsDir);
  SetLength(IsFree, slotCount + 1);
  for i := 0 to slotCount do
    IsFree[i] := True;
  for i := 0 to High(WithFiles) do
    if (WithFiles[i] >= 1) and (WithFiles[i] <= slotCount) then
      IsFree[WithFiles[i]] := False;

  s := 'elements_files_slots=[';
  for i := 0 to High(WithFiles) do
  begin
    if i > 0 then
      s := s + ', ';
    s := s + IntToStr(WithFiles[i]);
  end;
  s := s + ']';
  Detail.Add(s);

  freeCount := 0;
  s := 'predicted_empty=[';
  k := 0;
  for i := slotCount downto 1 do                  { 观察到的顺序是降序 }
    if IsFree[i] then
    begin
      Inc(freeCount);
      if k > 0 then
        s := s + ', ';
      s := s + IntToStr(i);
      Inc(k);
    end;
  s := s + ']';
  Detail.Add(s);
  Detail.Add(Format('predicted_empty_count=%d', [freeCount]));

  SetMatch := freeCount = n32;
  if SetMatch then
  begin
    { 逐位比对（顺序也要一致） }
    k := 0;
    for i := slotCount downto 1 do
      if IsFree[i] then
      begin
        if (k <= High(Raw)) and (Raw[k] <> i) then
          SetMatch := False;
        Inc(k);
      end;
  end;
  staleNow := 0;
  for i := 0 to n32 - 1 do
    if (Raw[i] >= 1) and (Raw[i] <= slotCount) and (not IsFree[Raw[i]]) then
      Inc(staleNow);
  Detail.Add(Format('entries_that_are_used_now=%d', [staleNow]));
  Detail.Add(Format('hypothesis_empty_filespace_slots=%s',
    [BoolToStr(SetMatch, 'MATCH', 'MISMATCH')]));
  DescOK := True;
  for i := 1 to n32 - 1 do
    if Raw[i] > Raw[i - 1] then
      DescOK := False;
  Detail.Add(Format('order_is_descending=%s', [BoolToStr(DescOK, 'yes', 'no')]));

  Detail.Add('note=SM19 own literals: "Creating the set of empty filespace slots", ' +
    '"Inspecting %d filespace slots", "Unused filespace slot count: %d", ' +
    '"Original empty slots file reports %d slots", "Error adding to empty filespace slots file", ' +
    '"\\info\\emptyslots.dat" -> this file is the filespace (registry/elements\\ file) ' +
    'free-slot set, NOT the element-tree free-slot list.');
  Detail.Add('note=SM19 rebuilds it when the file is missing/unreadable ("Error reading empty ' +
    'slots file" -> "Creating the set of empty filespace slots"), and only warns on drift ' +
    '("Slot #%d reported as unused", "Warning! Files found at the unused Slot #%d"), ' +
    'so a stale copy is not fatal.');
  Detail.Add('note=smelementops does not write it: the delete is logical (records kept so the ' +
    'delete stays reversible), and rewriting the file would make RestoreElement unable to bring ' +
    'contents.dat back byte-identical.');
  Result := True;
end;

end.
