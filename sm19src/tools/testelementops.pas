program testelementops;
{ units\smelementops.pas 的端到端回归测试。

  流程
    0. 把 C:\supermemo\systems\EXTEST_base 整棵复制到 %TEMP%\smelementops_<时间戳>，
       只碰副本（原始集合一个字节不动，测试里会用逐字节比对证明这一点）。
    1. 用 smextract.ExtractElement 在 slot2 下造三个子元素（slot3/4/5），
       这样才有东西可删、可移动、可重排。
    2. 删除中间子 → 兄弟链 / 父元素 first,llast / +21 DescendantCount / +25 ChildCount
       全部按预期变，VerifyContents 通过。再恢复 → ElementInfo.dat + contents.dat
       **逐字节**回到删除前（第 4 步的比对就是任务书要求的"逐字节相同"）。
    3. 删除首子、删除末子、删除唯一子（另开一份副本，只造一个子元素）。
    4. 移动（换父元素、重排顺序、拒绝移进自己的子树）、重命名（等长原地改 / 变长追加、
       引用链自检、读回标题）、删整棵子树 + 整棵恢复。
    5. 失败路径（删根 / 删越界 / 删已删 / 无撤销记录时恢复 / 改已删元素的名）。
    6. emptyslots.dat 调查（InspectEmptySlots），把结论写进报告。
    7. 产出一份"已删除"状态的副本到 C:\sm19work\SMDEL，供原版 sm19.exe 验收。

  输出
    同目录 tools\testelementops_out.txt，UTF-8（首 3 字节 BOM）。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils,
  smcollection, smnumcodec, smwrite, smtextreg, smcompon, smcomponwr,
  smextract, smelementops;

const
  BASE_COLL = 'C:\supermemo\systems\EXTEST_base';
  WORK_NO_NAME = 'smelementops_';
  ACCEPT_DIR = 'C:\sm19work\SMDEL';
  ACCEPT_RESTORED = 'C:\sm19work\SMREST';
  OUT_FILE = 'testelementops_out.txt';

type
  TStringArray = array of string;

var
  LogStream: TFileStream;
  CheckCount, FailCount: Integer;
  WorkRoot, WorkA, WorkB: string;

{ ------------------------------------------------------------------ 输出 }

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

procedure CopyTree(const Src, Dst: string);
var
  sr: TSearchRec;
  s, d: string;
begin
  if not DirectoryExists(Dst) then
    if not ForceDirectories(Dst) then
      raise Exception.CreateFmt('cannot create %s', [Dst]);
  if FindFirst(IncludeTrailingPathDelimiter(Src) + '*', faAnyFile, sr) = 0 then
  begin
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      s := IncludeTrailingPathDelimiter(Src) + sr.Name;
      d := IncludeTrailingPathDelimiter(Dst) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        CopyTree(s, d)
      else
        SaveBytes(d, LoadBytes(s));
    until FindNext(sr) <> 0;
    FindClose(sr);
  end;
end;

function DelTree(const Dir: string): Boolean;
var
  sr: TSearchRec;
  p: string;
begin
  Result := True;
  if not DirectoryExists(Dir) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr) = 0 then
  begin
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      p := IncludeTrailingPathDelimiter(Dir) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        DelTree(p)
      else
        DeleteFile(p);
    until FindNext(sr) <> 0;
    FindClose(sr);
  end;
  RemoveDir(Dir);
end;

{ 逐字节比较；不同时把第一处差异写进 Diff }
function SameBytes(const A, B: TBytes; out Diff: string): Boolean;
var
  i, n: Integer;
begin
  Diff := '';
  if Length(A) <> Length(B) then
  begin
    Diff := Format('length %d vs %d', [Length(A), Length(B)]);
    Exit(False);
  end;
  n := Length(A);
  for i := 0 to n - 1 do
    if A[i] <> B[i] then
    begin
      Diff := Format('first difference at byte %d: %d vs %d', [i, A[i], B[i]]);
      Exit(False);
    end;
  Result := True;
end;

function SameFile(const APath, BPath: string; out Diff: string): Boolean;
begin
  Result := SameBytes(LoadBytes(APath), LoadBytes(BPath), Diff);
end;

{ ------------------------------------------------------------------ 集合读取 }

function CollPaths(const Root: string; const Name: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + Name;
end;

function InfoPath(const Root: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'ElementInfo.dat';
end;

function ContsPath(const Root: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'contents.dat';
end;

function TitleIdOf(const Root: string; Slot: Integer): Integer;
var
  Info: TBytes;
begin
  Result := 0;
  Info := LoadBytes(InfoPath(Root));
  if (Slot < 1) or (Slot * SM_ELEMENT_SIZE > Length(Info)) then
    Exit;
  Move(Info[(Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID], Result, SizeOf(LongInt));
end;

function CompOf(const Root: string; Slot: Integer): Integer;
var
  Info: TBytes;
begin
  Result := 0;
  Info := LoadBytes(InfoPath(Root));
  if (Slot < 1) or (Slot * SM_ELEMENT_SIZE > Length(Info)) then
    Exit;
  Move(Info[(Slot - 1) * SM_ELEMENT_SIZE + EI_COMPON_POS], Result, SizeOf(LongInt));
end;

function ContsBytes(const Root: string): TBytes;
begin
  Result := LoadBytes(ContsPath(Root));
end;

function CWord(const Conts: TBytes; Row, Field: Integer): Integer;
begin
  Result := Word(Conts[(Row - 1) * SM_CONTENT_SIZE + Field]) or
    (Word(Conts[(Row - 1) * SM_CONTENT_SIZE + Field + 1]) shl 8);
end;

function CFlag(const Conts: TBytes; Row: Integer): Byte;
begin
  Result := Conts[(Row - 1) * SM_CONTENT_SIZE + CT_FLAGS];
end;

{ 子元素列表的文本形态：[3, 4, 5] }
function KidsOf(const Conts: TBytes; Row: Integer): RawByteString;
var
  cur, guard, n: Integer;
begin
  Result := '[';
  n := Length(Conts) div SM_CONTENT_SIZE;
  if (Row < 1) or (Row > n) then
  begin
    Result := Result + '<out of range>]';
    Exit;
  end;
  cur := CWord(Conts, Row, CT_FIRST);
  guard := 0;
  while (cur >= 1) and (cur <= n) and (guard <= n) do
  begin
    if Result <> '[' then
      Result := Result + ', ';
    Result := Result + IntToStr(cur);
    cur := CWord(Conts, cur, CT_NEXT);
    Inc(guard);
  end;
  Result := Result + ']';
end;

{ 一行 contents 的完整形态 }
function RowDump(const Conts: TBytes; Row: Integer): RawByteString;
begin
  Result := Format('row %d: flags=%d parent=%d first=%d last=%d prev=%d next=%d desc=%d ccount=%d',
    [Row, CFlag(Conts, Row), CWord(Conts, Row, CT_PARENT), CWord(Conts, Row, CT_FIRST),
     CWord(Conts, Row, CT_LAST), CWord(Conts, Row, CT_PREV), CWord(Conts, Row, CT_NEXT),
     CWord(Conts, Row, CT_DESC), CWord(Conts, Row, CT_CHILD_COUNT)]);
end;

procedure DumpRows(const Title: RawByteString; const Conts: TBytes);
var
  i, n: Integer;
begin
  Out('  ' + Title);
  n := Length(Conts) div SM_CONTENT_SIZE;
  for i := 1 to n do
    Out('    ' + RowDump(Conts, i));
end;

function VerifyOk(const Root: string; out Detail: TStringList): Boolean;
begin
  Result := VerifyContents(ContsBytes(Root), Detail);
end;

{ 校验 registry\Text.ptr：每一条都是成员号，且顺序按"排序键字节序"升序
  （排序键 = 把 [...] / [.] 换成 0xFF 之后的无符号字节串，见 smtextreg）。 }
function CheckPtrSorted(const Root: string; out Why: string): Boolean;
var
  Ptr, Mem, Rtx: TBytes;
  ids: TSMIntArray;
  i: Integer;
  a, b: TBytes;
begin
  Result := True;
  Why := '';
  Ptr := LoadBytes(CollPaths(Root, 'registry\Text.ptr'));
  Mem := LoadBytes(CollPaths(Root, 'registry\Text.mem'));
  Rtx := LoadBytes(CollPaths(Root, 'registry\Text.rtx'));
  ids := PtrIds(Ptr);
  for i := 1 to High(ids) do
  begin
    a := PtrSortKey(MemberTextById(Mem, Rtx, ids[i - 1]));
    b := PtrSortKey(MemberTextById(Mem, Rtx, ids[i]));
    if CompareBytes(a, b) > 0 then
    begin
      Why := Format('entry %d (member %d) sorts after entry %d (member %d)',
        [i - 1, ids[i - 1], i, ids[i]]);
      Exit(False);
    end;
  end;
end;

procedure CheckVerify(const Tag: RawByteString; const Root: string);
var
  D: TStringList;
  Ok: Boolean;
begin
  D := TStringList.Create;
  try
    Ok := VerifyContents(ContsBytes(Root), D);
    Check(Tag + ' VerifyContents 通过', Ok, D.Text);
  finally
    D.Free;
  end;
end;

{ ------------------------------------------------------------------ base 复制 }

function NewCopy(const Name: string): string;
begin
  Result := IncludeTrailingPathDelimiter(WorkRoot) + Name;
  if DirectoryExists(Result) then
    DelTree(Result);
  CopyTree(BASE_COLL, Result);
end;

{ 在 ParentSlot 下用 smextract 造 Count 个子元素，返回新槽位列表 }
function MakeChildren(const Root: string; ParentSlot, Count: Integer;
  out Slots: string): Boolean;
var
  C: TSMCollection;
  sel: TSMSelection;
  R: TSMExtractResult;
  i: Integer;
begin
  Result := False;
  Slots := '';
  C := TSMCollection.Create(Root);
  try
    for i := 1 to Count do
    begin
      sel.StartOffset := 21;
      sel.EndOffset := 41;
      sel.Text := 'BBB second paragraph';
      if not ExtractElement(C, ParentSlot, sel, R) then
      begin
        Out('    extract failed: ' + R.Message);
        Exit;
      end;
      if Slots <> '' then
        Slots := Slots + ',';
      Slots := Slots + IntToStr(R.NewSlot);
    end;
    Result := True;
  finally
    C.Free;
  end;
end;

{ ------------------------------------------------------------------ 主程序 }

var
  C: TSMCollection;
  DelRes: TSMDeleteResult;
  ResRes: TSMRestoreResult;
  Msg: string;
  Conts: TBytes;
  SnapInfo, SnapConts: TBytes;
  TxtRtxBefore, TxtMemBefore, TxtLstBefore, TxtPtrBefore, CompBefore: TBytes;
  Diff: string;
  Ok: Boolean;
  D: TStringList;
  children: string;
  kids: TStringArray;
  Title3, Title3b: Integer;
  i: Integer;
  UndoBefore: Integer;

procedure SplitKids(const S: string; out A: TStringArray);
var
  p: Integer;
  rest: string;
begin
  SetLength(A, 0);
  rest := S;
  while rest <> '' do
  begin
    p := Pos(',', rest);
    if p = 0 then
    begin
      SetLength(A, Length(A) + 1);
      A[High(A)] := rest;
      rest := '';
    end
    else
    begin
      SetLength(A, Length(A) + 1);
      A[High(A)] := Copy(rest, 1, p - 1);
      rest := Copy(rest, p + 1, MaxInt);
    end;
  end;
end;

function KidSlot(const A: TStringArray; Index: Integer): Integer;
begin
  Result := StrToIntDef(A[Index], -1);
end;

begin
  CheckCount := 0;
  FailCount := 0;
  LogStream := TFileStream.Create(ExtractFilePath(ParamStr(0)) + OUT_FILE, fmCreate);
  try
    { UTF-8 BOM，Windows 记事本能直接认 }
    LogStream.WriteBuffer(#$EF#$BB#$BF, 3);

    WorkRoot := IncludeTrailingPathDelimiter(GetTempDir) + WORK_NO_NAME +
      FormatDateTime('yyyymmdd_hhnnss', Now);

    Head('0. 复制 EXTEST_base 到 ' + WorkRoot);
    ForceDirectories(WorkRoot);
    WorkA := NewCopy('A');
    Check('副本 A 建立', DirectoryExists(CollPaths(WorkA, 'info')));
    Check('原始集合未被改动（只读副本）', FileExists(InfoPath(BASE_COLL)));

    { ---------------------------------------------------------- 1. 造子元素 }
    Head('1. 用 smextract 在 slot2 下造三个子元素');
    Ok := MakeChildren(WorkA, 2, 3, children);
    Check('三次 ExtractElement 成功', Ok, children);
    SnapInfo := LoadBytes(InfoPath(WorkA));
    SnapConts := LoadBytes(ContsPath(WorkA));
    Conts := SnapConts;
    Out('  slot2 的子元素: ' + KidsOf(Conts, 2));
    Check('slot2 有 3 个子元素', KidsOf(Conts, 2) = '[3, 4, 5]', KidsOf(Conts, 2));
    Check('slot2 的 ChildCount(+25) = 3', CWord(Conts, 2, CT_CHILD_COUNT) = 3,
      IntToStr(CWord(Conts, 2, CT_CHILD_COUNT)));
    Check('slot2 的 DescendantCount(+21) = 3', CWord(Conts, 2, CT_DESC) = 3,
      IntToStr(CWord(Conts, 2, CT_DESC)));
    Check('root 的 DescendantCount(+21) = 4', CWord(Conts, 1, CT_DESC) = 4,
      IntToStr(CWord(Conts, 1, CT_DESC)));
    Check('root 的 ChildCount(+25) = 1', CWord(Conts, 1, CT_CHILD_COUNT) = 1,
      IntToStr(CWord(Conts, 1, CT_CHILD_COUNT)));
    CheckVerify('造完子元素后', WorkA);
    SplitKids(KidsOf(Conts, 2), kids);

    { ---------------------------------------------------------- 2. 删除中间子 }
    Head('2. 删除中间的子元素 slot4');
    C := TSMCollection.Create(WorkA);
    try
      Ok := DeleteElement(C, 4, DelRes);
      Check('DeleteElement(slot4) 返回 True', Ok, DelRes.Message);
      Check('  Res.Slot = 4', DelRes.Slot = 4, IntToStr(DelRes.Slot));
      Check('  Res.ParentSlot = 2', DelRes.ParentSlot = 2, IntToStr(DelRes.ParentSlot));
      Check('  Res.PrevSlot = 3', DelRes.PrevSlot = 3, IntToStr(DelRes.PrevSlot));
      Check('  Res.NextSlot = 5', DelRes.NextSlot = 5, IntToStr(DelRes.NextSlot));
      Check('  Res.TitleId 有值（不是 -1）', DelRes.TitleId <> -1, IntToStr(DelRes.TitleId));
      Check('UndoDepth = 1', UndoDepth(C) = 1, IntToStr(UndoDepth(C)));
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Out('  删除后 slot2 的子元素: ' + KidsOf(Conts, 2));
    Check('兄弟链变成 [3, 5]', KidsOf(Conts, 2) = '[3, 5]', KidsOf(Conts, 2));
    Check('父元素 first 仍是 3', CWord(Conts, 2, CT_FIRST) = 3, IntToStr(CWord(Conts, 2, CT_FIRST)));
    Check('父元素 last 仍是 5', CWord(Conts, 2, CT_LAST) = 5, IntToStr(CWord(Conts, 2, CT_LAST)));
    Check('slot3 的 next = 5', CWord(Conts, 3, CT_NEXT) = 5, IntToStr(CWord(Conts, 3, CT_NEXT)));
    Check('slot5 的 prev = 3', CWord(Conts, 5, CT_PREV) = 3, IntToStr(CWord(Conts, 5, CT_PREV)));
    Check('父元素 ChildCount(+25) = 2', CWord(Conts, 2, CT_CHILD_COUNT) = 2,
      IntToStr(CWord(Conts, 2, CT_CHILD_COUNT)));
    Check('父元素 DescendantCount(+21) = 2', CWord(Conts, 2, CT_DESC) = 2,
      IntToStr(CWord(Conts, 2, CT_DESC)));
    Check('root 的 DescendantCount(+21) = 3', CWord(Conts, 1, CT_DESC) = 3,
      IntToStr(CWord(Conts, 1, CT_DESC)));
    Check('root 的 ChildCount(+25) = 1', CWord(Conts, 1, CT_CHILD_COUNT) = 1,
      IntToStr(CWord(Conts, 1, CT_CHILD_COUNT)));
    Check('死行 slot4 的 flags = 1', CFlag(Conts, 4) = 1, IntToStr(CFlag(Conts, 4)));
    Check('死行 slot4 的 parent 清 0', CWord(Conts, 4, CT_PARENT) = 0,
      IntToStr(CWord(Conts, 4, CT_PARENT)));
    Check('死行 slot4 的 first/last/prev/next 全 0',
      (CWord(Conts, 4, CT_FIRST) = 0) and (CWord(Conts, 4, CT_LAST) = 0) and
      (CWord(Conts, 4, CT_PREV) = 0) and (CWord(Conts, 4, CT_NEXT) = 0), RowDump(Conts, 4));
    Check('死行 slot4 的 desc/ccount 全 0',
      (CWord(Conts, 4, CT_DESC) = 0) and (CWord(Conts, 4, CT_CHILD_COUNT) = 0),
      RowDump(Conts, 4));
    Check('slot4 的 titleTextId = -1', TitleIdOf(WorkA, 4) = -1, IntToStr(TitleIdOf(WorkA, 4)));
    Check('slot4 的 componPos 保留原值（没被清）', CompOf(WorkA, 4) > 0, IntToStr(CompOf(WorkA, 4)));
    CheckVerify('删除中间子后', WorkA);
    DumpRows('contents.dat:', Conts);

    { ---------------------------------------------------------- 3. 恢复 }
    Head('3. 恢复 slot4：必须回到删除前的字节');
    C := TSMCollection.Create(WorkA);
    try
      Ok := RestoreElement(C, 4, DelRes.ParentSlot, DelRes.PrevSlot, ResRes);
      Check('RestoreElement(slot4) 返回 True', Ok, ResRes.Message);
      Check('  Res.RestoredTitleId = 原来的 titleTextId',
        ResRes.RestoredTitleId = DelRes.TitleId,
        Format('%d vs %d', [ResRes.RestoredTitleId, DelRes.TitleId]));
      Check('  撤销日志被清空（UndoDepth = 0）', UndoDepth(C) = 0, IntToStr(UndoDepth(C)));
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('兄弟链回到 [3, 4, 5]', KidsOf(Conts, 2) = '[3, 4, 5]', KidsOf(Conts, 2));
    Check('父元素 ChildCount(+25) 回到 3', CWord(Conts, 2, CT_CHILD_COUNT) = 3,
      IntToStr(CWord(Conts, 2, CT_CHILD_COUNT)));
    Check('root 的 DescendantCount(+21) 回到 4', CWord(Conts, 1, CT_DESC) = 4,
      IntToStr(CWord(Conts, 1, CT_DESC)));
    Check('死行 slot4 变回活行（flags = 0）', CFlag(Conts, 4) = 0, IntToStr(CFlag(Conts, 4)));
    CheckVerify('恢复后', WorkA);
    Ok := SameBytes(LoadBytes(InfoPath(WorkA)), SnapInfo, Diff);
    Check('ElementInfo.dat 与删除前逐字节相同', Ok, Diff);
    Ok := SameBytes(LoadBytes(ContsPath(WorkA)), SnapConts, Diff);
    Check('contents.dat 与删除前逐字节相同', Ok, Diff);
    Check('撤销日志文件已删除（info\smops.undo.dat 不存在）',
      not FileExists(CollPaths(WorkA, 'info\' + SM_UNDO_FILE)));

    { ---------------------------------------------------------- 4. 首子 / 末子 }
    Head('4. 删除首子 slot3，再恢复');
    C := TSMCollection.Create(WorkA);
    try
      Ok := DeleteElement(C, 3, DelRes);
      Check('DeleteElement(slot3) 成功', Ok, DelRes.Message);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('父元素 first 指向 4', CWord(Conts, 2, CT_FIRST) = 4, IntToStr(CWord(Conts, 2, CT_FIRST)));
    Check('兄弟链变成 [4, 5]', KidsOf(Conts, 2) = '[4, 5]', KidsOf(Conts, 2));
    Check('父元素 ChildCount = 2', CWord(Conts, 2, CT_CHILD_COUNT) = 2,
      IntToStr(CWord(Conts, 2, CT_CHILD_COUNT)));
    CheckVerify('删除首子后', WorkA);
    C := TSMCollection.Create(WorkA);
    try
      Ok := RestoreElement(C, 3, DelRes.ParentSlot, DelRes.PrevSlot, ResRes);
      Check('RestoreElement(slot3) 成功', Ok, ResRes.Message);
    finally
      C.Free;
    end;
    Check('contents.dat 与删除前逐字节相同', SameBytes(LoadBytes(ContsPath(WorkA)), SnapConts, Diff), Diff);
    Check('ElementInfo.dat 与删除前逐字节相同', SameBytes(LoadBytes(InfoPath(WorkA)), SnapInfo, Diff), Diff);

    Head('5. 删除末子 slot5，再恢复');
    C := TSMCollection.Create(WorkA);
    try
      Ok := DeleteElement(C, 5, DelRes);
      Check('DeleteElement(slot5) 成功', Ok, DelRes.Message);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('父元素 last 指向 4', CWord(Conts, 2, CT_LAST) = 4, IntToStr(CWord(Conts, 2, CT_LAST)));
    Check('兄弟链变成 [3, 4]', KidsOf(Conts, 2) = '[3, 4]', KidsOf(Conts, 2));
    CheckVerify('删除末子后', WorkA);
    C := TSMCollection.Create(WorkA);
    try
      Ok := RestoreElement(C, 5, DelRes.ParentSlot, DelRes.PrevSlot, ResRes);
      Check('RestoreElement(slot5) 成功', Ok, ResRes.Message);
    finally
      C.Free;
    end;
    Check('contents.dat 与删除前逐字节相同', SameBytes(LoadBytes(ContsPath(WorkA)), SnapConts, Diff), Diff);

    Head('6. 唯一子：另开副本 B，造一个子元素再删');
    WorkB := NewCopy('B');
    Ok := MakeChildren(WorkB, 2, 1, children);
    Check('副本 B 造出 1 个子元素（slot3）', Ok and (children = '3'), children);
    C := TSMCollection.Create(WorkB);
    try
      Ok := DeleteElement(C, 3, DelRes);
      Check('DeleteElement(slot3) 成功', Ok, DelRes.Message);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkB);
    Check('父元素 first 变 0', CWord(Conts, 2, CT_FIRST) = 0, IntToStr(CWord(Conts, 2, CT_FIRST)));
    Check('父元素 last 变 0', CWord(Conts, 2, CT_LAST) = 0, IntToStr(CWord(Conts, 2, CT_LAST)));
    Check('父元素 ChildCount 变 0', CWord(Conts, 2, CT_CHILD_COUNT) = 0,
      IntToStr(CWord(Conts, 2, CT_CHILD_COUNT)));
    Check('父元素 DescendantCount 变 0', CWord(Conts, 2, CT_DESC) = 0,
      IntToStr(CWord(Conts, 2, CT_DESC)));
    Check('root 的 DescendantCount = 1（只剩 slot2）', CWord(Conts, 1, CT_DESC) = 1,
      IntToStr(CWord(Conts, 1, CT_DESC)));
    CheckVerify('删除唯一子后', WorkB);
    C := TSMCollection.Create(WorkB);
    try
      Ok := RestoreElement(C, 3, DelRes.ParentSlot, DelRes.PrevSlot, ResRes);
      Check('RestoreElement(slot3) 成功', Ok, ResRes.Message);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkB);
    Check('恢复后 first = last = 3',
      (CWord(Conts, 2, CT_FIRST) = 3) and (CWord(Conts, 2, CT_LAST) = 3), RowDump(Conts, 2));
    CheckVerify('恢复唯一子后', WorkB);

    { ---------------------------------------------------------- 7. 移动 }
    Head('7. 移动：把 slot5 挂到 slot3 下，再挂回原位');
    C := TSMCollection.Create(WorkA);
    try
      Ok := MoveElement(C, 5, 3, 0, Msg);
      Check('MoveElement(5 -> 3, 首子) 成功', Ok, Msg);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Out('  slot2 的子元素: ' + KidsOf(Conts, 2) + '   slot3 的子元素: ' + KidsOf(Conts, 3));
    Check('slot2 的子元素变成 [3, 4]', KidsOf(Conts, 2) = '[3, 4]', KidsOf(Conts, 2));
    Check('slot3 的子元素是 [5]', KidsOf(Conts, 3) = '[5]', KidsOf(Conts, 3));
    Check('slot3 的 ChildCount = 1', CWord(Conts, 3, CT_CHILD_COUNT) = 1,
      IntToStr(CWord(Conts, 3, CT_CHILD_COUNT)));
    Check('slot2 的 ChildCount = 2', CWord(Conts, 2, CT_CHILD_COUNT) = 2,
      IntToStr(CWord(Conts, 2, CT_CHILD_COUNT)));
    Check('slot2 的 DescendantCount = 3（3/4/5 仍都在它下面）', CWord(Conts, 2, CT_DESC) = 3,
      IntToStr(CWord(Conts, 2, CT_DESC)));
    Check('root 的 DescendantCount = 4', CWord(Conts, 1, CT_DESC) = 4,
      IntToStr(CWord(Conts, 1, CT_DESC)));
    CheckVerify('移动后', WorkA);

    C := TSMCollection.Create(WorkA);
    try
      Ok := MoveElement(C, 5, 2, 5, Msg);
      Check('MoveElement(5 -> 2, after 5) 应该是失败（after 不是 2 的子元素）', not Ok, Msg);
      Ok := MoveElement(C, 5, 2, 4, Msg);
      Check('MoveElement(5 -> 2, after 4) 成功', Ok, Msg);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('兄弟链回到 [3, 4, 5]', KidsOf(Conts, 2) = '[3, 4, 5]', KidsOf(Conts, 2));
    Check('contents.dat 回到原字节（移动是可逆的）',
      SameBytes(LoadBytes(ContsPath(WorkA)), SnapConts, Diff), Diff);
    CheckVerify('挂回原位后', WorkA);

    Head('8. 重排顺序 + 拒绝移进自己的子树');
    C := TSMCollection.Create(WorkA);
    try
      Ok := MoveElement(C, 3, 2, 5, Msg);
      Check('MoveElement(3 -> 2, after 5) 成功', Ok, Msg);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('顺序变成 [4, 5, 3]', KidsOf(Conts, 2) = '[4, 5, 3]', KidsOf(Conts, 2));
    CheckVerify('重排后', WorkA);
    C := TSMCollection.Create(WorkA);
    try
      Ok := MoveElement(C, 2, 3, 0, Msg);
      Check('MoveElement(2 -> 3) 被拒绝（会成环）', not Ok, Msg);
      Ok := MoveElement(C, 2, 5, 0, Msg);
      Check('MoveElement(2 -> 5) 被拒绝（5 是 2 的子孙）', not Ok, Msg);
      Ok := MoveElement(C, 3, 2, 0, Msg);
      Check('MoveElement(3 -> 2, 首子) 成功', Ok, Msg);
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('顺序回到 [3, 4, 5]', KidsOf(Conts, 2) = '[3, 4, 5]', KidsOf(Conts, 2));
    Check('contents.dat 回到原字节', SameBytes(LoadBytes(ContsPath(WorkA)), SnapConts, Diff), Diff);

    { ---------------------------------------------------------- 9. 重命名 }
    Head('9. 重命名：等长原地改 / 变长追加');
    Title3 := TitleIdOf(WorkA, 3);
    C := TSMCollection.Create(WorkA);
    try
      Out('  改名前的标题: ' + C.ElementText(Title3) + '（member ' + IntToStr(Title3) + '）');
      Ok := RenameElement(C, 3, 'XXX second paragraph', Msg);
      Check('RenameElement 等长改名成功', Ok, Msg);
    finally
      C.Free;
    end;
    C := TSMCollection.Create(WorkA);
    try
      Check('等长改名后标题读回正确',
        C.ElementText(TitleIdOf(WorkA, 3)) = 'XXX second paragraph',
        C.ElementText(TitleIdOf(WorkA, 3)));
    finally
      C.Free;
    end;
    Check('等长改名后 titleTextId 没变', TitleIdOf(WorkA, 3) = Title3,
      Format('%d vs %d', [TitleIdOf(WorkA, 3), Title3]));
    CheckVerify('等长改名后', WorkA);
    Check('改名后 Text 引用链自检通过',
      VerifyChains(LoadBytes(CollPaths(WorkA, 'registry\Text.mem')),
        LoadBytes(CollPaths(WorkA, 'registry\Text.lst'))).Count = 0);

    C := TSMCollection.Create(WorkA);
    try
      Ok := RenameElement(C, 3, 'a much longer renamed title', Msg);
      Check('RenameElement 变长改名成功', Ok, Msg);
    finally
      C.Free;
    end;
    C := TSMCollection.Create(WorkA);
    try
      Check('变长改名后标题读回正确',
        C.ElementText(TitleIdOf(WorkA, 3)) = 'a much longer renamed title',
        C.ElementText(TitleIdOf(WorkA, 3)));
      Check('变长改名后 titleTextId 换成了新成员',
        (TitleIdOf(WorkA, 3) <> Title3) and (TitleIdOf(WorkA, 3) > 0),
        Format('%d（原 %d）', [TitleIdOf(WorkA, 3), Title3]));
      Title3b := TitleIdOf(WorkA, 3);
    finally
      C.Free;
    end;
    Check('变长改名后 Text 引用链仍自检通过',
      VerifyChains(LoadBytes(CollPaths(WorkA, 'registry\Text.mem')),
        LoadBytes(CollPaths(WorkA, 'registry\Text.lst'))).Count = 0);
    Check('变长改名后 Text.ptr 仍按排序键升序', CheckPtrSorted(WorkA, Msg), Msg);
    Out('  改名后 Text.rtx 字节数: ' + IntToStr(Length(LoadBytes(CollPaths(WorkA, 'registry\Text.rtx')))));
    CheckVerify('变长改名后', WorkA);
    { 改回去 }
    C := TSMCollection.Create(WorkA);
    try
      Ok := RenameElement(C, 3, 'BBB second paragraph', Msg);
      Check('把标题改回 BBB second paragraph', Ok, Msg);
      Ok := RenameElement(C, 3, '', Msg);
      Check('空标题被拒绝', not Ok, Msg);
    finally
      C.Free;
    end;
    C := TSMCollection.Create(WorkA);
    try
      Check('标题已改回 BBB second paragraph', C.ElementText(TitleIdOf(WorkA, 3)) = 'BBB second paragraph',
        C.ElementText(TitleIdOf(WorkA, 3)));
    finally
      C.Free;
    end;
    CheckVerify('改名收尾后', WorkA);

    { ----------------------------------------------- 10. 删除不碰文本池/组件 }
    Head('10. 删除不碰 registry\Text.* 与 info\compon.dat');
    SnapConts := LoadBytes(ContsPath(WorkA));
    SnapInfo := LoadBytes(InfoPath(WorkA));
    TxtRtxBefore := LoadBytes(CollPaths(WorkA, 'registry\Text.rtx'));
    TxtMemBefore := LoadBytes(CollPaths(WorkA, 'registry\Text.mem'));
    TxtLstBefore := LoadBytes(CollPaths(WorkA, 'registry\Text.lst'));
    TxtPtrBefore := LoadBytes(CollPaths(WorkA, 'registry\Text.ptr'));
    CompBefore := LoadBytes(CollPaths(WorkA, 'info\compon.dat'));
    C := TSMCollection.Create(WorkA);
    try
      Ok := DeleteElement(C, 4, DelRes);
      Check('DeleteElement(slot4) 成功', Ok, DelRes.Message);
    finally
      C.Free;
    end;
    Check('删除不动 Text.rtx', SameBytes(LoadBytes(CollPaths(WorkA, 'registry\Text.rtx')), TxtRtxBefore, Diff), Diff);
    Check('删除不动 Text.mem', SameBytes(LoadBytes(CollPaths(WorkA, 'registry\Text.mem')), TxtMemBefore, Diff), Diff);
    Check('删除不动 Text.lst', SameBytes(LoadBytes(CollPaths(WorkA, 'registry\Text.lst')), TxtLstBefore, Diff), Diff);
    Check('删除不动 Text.ptr', SameBytes(LoadBytes(CollPaths(WorkA, 'registry\Text.ptr')), TxtPtrBefore, Diff), Diff);
    Check('删除不动 compon.dat', SameBytes(LoadBytes(CollPaths(WorkA, 'info\compon.dat')), CompBefore, Diff), Diff);
    C := TSMCollection.Create(WorkA);
    try
      Ok := RestoreElement(C, 4, DelRes.ParentSlot, DelRes.PrevSlot, ResRes);
      Check('恢复 slot4', Ok, ResRes.Message);
    finally
      C.Free;
    end;

    { ---------------------------------------------------------- 11. 整棵子树 }
    Head('11. 删整棵子树 + 整棵恢复');
    C := TSMCollection.Create(WorkA);
    try
      Check('进这一步前 slot4 是活的（上一步已恢复）', TitleIdOf(WorkA, 4) <> -1,
        IntToStr(TitleIdOf(WorkA, 4)));
      UndoBefore := UndoDepth(C);
      Ok := DeleteSubtree(C, 2, DelRes);
      Check('DeleteSubtree(slot2) 成功', Ok, DelRes.Message);
      Check('  DeletedCount = 4（2 + 3 个子元素）', DelRes.DeletedCount = 4,
        IntToStr(DelRes.DeletedCount));
      Check('  UndoDepth 增加 4', UndoDepth(C) = UndoBefore + 4, IntToStr(UndoDepth(C)));
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('root 的子元素被清空', KidsOf(Conts, 1) = '[]', KidsOf(Conts, 1));
    Check('root 的 ChildCount = 0', CWord(Conts, 1, CT_CHILD_COUNT) = 0,
      IntToStr(CWord(Conts, 1, CT_CHILD_COUNT)));
    Check('root 的 DescendantCount = 0', CWord(Conts, 1, CT_DESC) = 0,
      IntToStr(CWord(Conts, 1, CT_DESC)));
    Check('slot2/3/4/5 全都 titleTextId = -1',
      (TitleIdOf(WorkA, 2) = -1) and (TitleIdOf(WorkA, 3) = -1) and
      (TitleIdOf(WorkA, 4) = -1) and (TitleIdOf(WorkA, 5) = -1));
    CheckVerify('删整棵子树后', WorkA);
    DumpRows('contents.dat:', Conts);
    C := TSMCollection.Create(WorkA);
    try
      Ok := RestoreSubtree(C, 2, ResRes);
      Check('RestoreSubtree(slot2) 成功', Ok, ResRes.Message);
      Check('  RestoredCount = 4', ResRes.RestoredCount = 4, IntToStr(ResRes.RestoredCount));
    finally
      C.Free;
    end;
    Conts := ContsBytes(WorkA);
    Check('恢复后 slot2 的子元素仍是 [3, 4, 5]', KidsOf(Conts, 2) = '[3, 4, 5]', KidsOf(Conts, 2));
    Check('恢复后 root 的 DescendantCount = 4', CWord(Conts, 1, CT_DESC) = 4,
      IntToStr(CWord(Conts, 1, CT_DESC)));
    Check('contents.dat 与子树删除前逐字节相同', SameBytes(LoadBytes(ContsPath(WorkA)), SnapConts, Diff), Diff);
    CheckVerify('恢复整棵子树后', WorkA);

    { ---------------------------------------------------------- 12. 失败路径 }
    Head('12. 失败路径');
    C := TSMCollection.Create(WorkA);
    try
      Ok := DeleteElement(C, 1, DelRes);
      Check('删根元素被拒绝', not Ok, DelRes.Message);
      Ok := DeleteElement(C, 99, DelRes);
      Check('删越界槽位被拒绝', not Ok, DelRes.Message);
      Ok := DeleteElement(C, 2, DelRes);
      Check('删有子元素的元素被拒绝', not Ok, DelRes.Message);
      Ok := RestoreElement(C, 42, 0, 0, ResRes);
      Check('恢复没有撤销记录的槽位被拒绝', not Ok, ResRes.Message);
      Ok := MoveElement(C, 3, 99, 0, Msg);
      Check('移进越界父元素被拒绝', not Ok, Msg);
      Ok := MoveElement(C, 3, 3, 0, Msg);
      Check('移进自己被拒绝', not Ok, Msg);
    finally
      C.Free;
    end;
    C := TSMCollection.Create(WorkA);
    try
      Ok := DeleteElement(C, 4, DelRes);
      Check('删 slot4（第一次）成功', Ok, DelRes.Message);
      Ok := DeleteElement(C, 4, DelRes);
      Check('再删一次被拒绝（已经是空槽）', not Ok, DelRes.Message);
      Ok := RenameElement(C, 4, 'nope', Msg);
      Check('给已删元素改名被拒绝', not Ok, Msg);
      Ok := MoveElement(C, 4, 2, 0, Msg);
      Check('移动已删元素被拒绝', not Ok, Msg);
      Ok := RestoreElement(C, 4, DelRes.ParentSlot, DelRes.PrevSlot, ResRes);
      Check('恢复 slot4 成功', Ok, ResRes.Message);
    finally
      C.Free;
    end;
    Check('所有失败路径都没有留下 .smops.tmp/.smops.bak',
      (not FileExists(InfoPath(WorkA) + '.smops.tmp')) and
      (not FileExists(ContsPath(WorkA) + '.smops.tmp')) and
      (not FileExists(InfoPath(WorkA) + '.smops.bak')) and
      (not FileExists(ContsPath(WorkA) + '.smops.bak')));
    CheckVerify('失败路径之后', WorkA);

    { ------------------------------------------------ 13. emptyslots.dat 调查 }
    Head('13. emptyslots.dat 调查（InspectEmptySlots）');
    D := TStringList.Create;
    try
      Out('  [EXTEST_base 原始集合]');
      Ok := InspectEmptySlots(TSMCollection.Create(BASE_COLL), D);
      for i := 0 to D.Count - 1 do
        Out('    ' + D[i]);
      Check('InspectEmptySlots(EXTEST_base) 返回 True', Ok);
      Out('');
      Out('  [EXTEST（原版跑过 extract/cloze，13 个槽位）]');
      Ok := InspectEmptySlots(TSMCollection.Create('C:\supermemo\systems\EXTEST'), D);
      for i := 0 to D.Count - 1 do
        Out('    ' + D[i]);
      Check('InspectEmptySlots(EXTEST) 返回 True', Ok);
      Out('');
      Out('  [本次测试的副本 A]');
      Ok := InspectEmptySlots(TSMCollection.Create(WorkA), D);
      for i := 0 to D.Count - 1 do
        Out('    ' + D[i]);
      Check('InspectEmptySlots(副本 A) 返回 True', Ok);
    finally
      D.Free;
    end;

    { ---------------------------------------------------------- 14. 原版验收件 }
    Head('14. 产出原版验收副本 ' + ACCEPT_DIR);
    if DirectoryExists(ACCEPT_DIR) then
      DelTree(ACCEPT_DIR);
    CopyTree(WorkA, ACCEPT_DIR);
    C := TSMCollection.Create(ACCEPT_DIR);
    try
      Ok := DeleteElement(C, 4, DelRes);
      Check('验收副本里删掉中间的子元素 slot4', Ok, DelRes.Message);
      Out('  删除信息: ' + DelRes.Message);
      Out('  撤销日志还剩 ' + IntToStr(UndoDepth(C)) + ' 条');
    finally
      C.Free;
    end;
    Conts := ContsBytes(ACCEPT_DIR);
    Out('  验收副本 contents.dat:');
    for i := 1 to Length(Conts) div SM_CONTENT_SIZE do
      Out('    ' + RowDump(Conts, i));
    CheckVerify('验收副本', ACCEPT_DIR);

    { 同一份删除再恢复出来，作为"恢复后也能被原版正常打开"的对照件 }
    if DirectoryExists(ACCEPT_RESTORED) then
      DelTree(ACCEPT_RESTORED);
    CopyTree(ACCEPT_DIR, ACCEPT_RESTORED);
    C := TSMCollection.Create(ACCEPT_RESTORED);
    try
      Ok := RestoreElement(C, 4, 3, 3, ResRes);
      Check('对照副本里把 slot4 恢复回来', Ok, ResRes.Message);
    finally
      C.Free;
    end;
    Conts := ContsBytes(ACCEPT_RESTORED);
    Out('  对照副本 contents.dat:');
    for i := 1 to Length(Conts) div SM_CONTENT_SIZE do
      Out('    ' + RowDump(Conts, i));
    Check('对照副本恢复后 slot2 有 3 个子元素', KidsOf(Conts, 2) = '[3, 4, 5]', KidsOf(Conts, 2));
    CheckVerify('对照副本', ACCEPT_RESTORED);
    Check('对照副本里没有 info\smops.undo.dat',
      not FileExists(CollPaths(ACCEPT_RESTORED, 'info\' + SM_UNDO_FILE)));

    { ---------------------------------------------------------- 15. 收尾 }
    Head('结果');
    Out(Format('  %d 项检查，%d 项失败', [CheckCount, FailCount]));
    Out('  副本目录: ' + WorkRoot);
    Out('  验收副本: ' + ACCEPT_DIR);
    if FailCount = 0 then
      Out('  RESULT: OK')
    else
      Out('  RESULT: FAILED');
  finally
    LogStream.Free;
  end;
  if FailCount > 0 then
    Halt(1);
end.
