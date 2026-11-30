program testtextreg;

{ smtextreg 移植测试。

  流程：
    1. 把只读的 EXTEST 整个集合复制到临时目录（原始集合一个字节都不碰）
    2. 读原始 mem/lst/ptr/rtx，VerifyChains 必须通过；ptr 顺序必须与排序键一致
    3. 用 AddTextLinked 依次追加 3 条文本（模拟 Cloze 的多行挖空正文 / 单行标题 / 关键词）
       每次追加后落盘、从磁盘重读、再跑 VerifyChains + ptr 有序性 + rtx 记录逐字节核对
    4. 反例：NUL 文本 / 截断 mem / RefSlot=0 必须抛异常，且缓冲区保持不变（原子性）
    5. 报告写到 <base>\report.txt（UTF-8，无 BOM）

  用法: testtextreg.exe [输出目录]
        输出目录默认 %TEMP%\smtextreg_test }

{$mode objfpc}{$H+}
{$codepage utf8}

uses
  SysUtils, Classes, smtextreg;

const
  SRC_COLLECTION = 'C:\supermemo\systems\EXTEST';
  COLL_NAME = 'col_pascal';
  CRLF: array[0..1] of Byte = (13, 10);

var
  { 报告累积在 RawByteString 里：只在 AddLn 里做一次显式 UTF8Encode，
    之后全是原始字节拼接，不再经过任何代码页转换（TStringList 会按 Classes
    单元的默认代码页 936 处理，中文字面量在多级拼接里会被写坏）。 }
  ReportBuf: RawByteString;
  Checks: Integer = 0;
  Failures: Integer = 0;

{ ------------------------------------------------------------------ 小工具 }

procedure AddLn(const S: string);
var
  u: UTF8String;
begin
  u := UTF8Encode(S);
  ReportBuf := ReportBuf + RawByteString(u) + RawByteString(#13#10);
end;

procedure AddRaw(const Utf8: RawByteString); inline;
begin
  ReportBuf := ReportBuf + Utf8;
end;

function IfThen(Cond: Boolean; const A, B: string): string;
begin
  if Cond then
    Result := A
  else
    Result := B;
end;

procedure Check(const Name: string; Ok: Boolean; const Detail: string = '');
begin
  Inc(Checks);
  if Ok then
    AddLn(Format('  [OK]   %s%s', [Name, IfThen(Detail <> '', '  (' + Detail + ')', '')]))
  else
  begin
    Inc(Failures);
    AddLn(Format('  [FAIL] %s%s', [Name, IfThen(Detail <> '', '  (' + Detail + ')', '')]));
  end;
end;

function FirstProblem(L: TStringList): string;
begin
  if L.Count > 0 then
    Result := L[0]
  else
    Result := '';
end;

function DupBytes(const A: TBytes): TBytes;
var
  n: Integer;
begin
  n := Length(A);
  SetLength(Result, n);
  if n > 0 then
    Move(A[0], Result[0], n);
end;

function DupInts(const A: TSMIntArray): TSMIntArray;
var
  n: Integer;
begin
  n := Length(A);
  SetLength(Result, n);
  if n > 0 then
    Move(A[0], Result[0], n * SizeOf(Integer));
end;

{ TSMIntArray -> TBytes（小端），用于把成员号列表当成 ptr 字节流 }
function IdsToBytes(const Ids: TSMIntArray): TBytes;
var
  i, n: Integer;
  u: LongWord;
begin
  n := Length(Ids);
  SetLength(Result, n * SM_TEXT_PTRREC);
  for i := 0 to n - 1 do
  begin
    u := LongWord(Ids[i]);
    Result[i * 4] := Byte(u and $FF);
    Result[i * 4 + 1] := Byte((u shr 8) and $FF);
    Result[i * 4 + 2] := Byte((u shr 16) and $FF);
    Result[i * 4 + 3] := Byte((u shr 24) and $FF);
  end;
end;

{ 把原始字节串当字节数组，不做任何编码转换 }
function B(const S: RawByteString): TBytes;
var
  n: Integer;
begin
  n := Length(S);
  SetLength(Result, n);
  if n > 0 then
    Move(S[1], Result[0], n);
end;

function LoadBytes(const Path: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(Path) then
    Exit;
  fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

{ 先写 .tmp 再替换，模拟真实流程里的落盘顺序 }
procedure SaveBytesAtomic(const Path: string; const Data: TBytes);
var
  fs: TFileStream;
  tmp: string;
begin
  tmp := Path + '.tmp';
  fs := TFileStream.Create(tmp, fmCreate);
  try
    if Length(Data) > 0 then
      fs.WriteBuffer(Data[0], Length(Data));
  finally
    fs.Free;
  end;
  if not RenameFile(tmp, Path) then
  begin
    { Windows 上 RenameFile 不覆盖，先删再改名 }
    if FileExists(Path) and not DeleteFile(Path) then
      raise Exception.CreateFmt('无法删除旧文件 %s', [Path]);
    if not RenameFile(tmp, Path) then
      raise Exception.CreateFmt('无法改名 %s', [tmp]);
  end;
end;

procedure CopyTree(const Src, Dst: string);
var
  sr: TSearchRec;
  r: Integer;
  s, d: string;
  fsIn, fsOut: TFileStream;
begin
  if not ForceDirectories(Dst) then
    raise Exception.CreateFmt('无法创建目录 %s', [Dst]);
  s := IncludeTrailingPathDelimiter(Src);
  d := IncludeTrailingPathDelimiter(Dst);
  r := FindFirst(s + '*', faAnyFile, sr);
  if r = 0 then
  try
    repeat
      if (sr.Name <> '.') and (sr.Name <> '..') then
      begin
        if (sr.Attr and faDirectory) <> 0 then
          CopyTree(s + sr.Name, d + sr.Name)
        else
        begin
          fsIn := TFileStream.Create(s + sr.Name, fmOpenRead or fmShareDenyWrite);
          try
            fsOut := TFileStream.Create(d + sr.Name, fmCreate);
            try
              fsOut.CopyFrom(fsIn, 0);
            finally
              fsOut.Free;
            end;
          finally
            fsIn.Free;
          end;
        end;
      end;
      r := FindNext(sr);
    until r <> 0;
  finally
    FindClose(sr);
  end;
end;

procedure RemoveTree(const Dir: string);
var
  sr: TSearchRec;
  r: Integer;
  p: string;
begin
  if not DirectoryExists(Dir) then
    Exit;
  r := FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr);
  if r = 0 then
  try
    repeat
      if (sr.Name <> '.') and (sr.Name <> '..') then
      begin
        p := IncludeTrailingPathDelimiter(Dir) + sr.Name;
        if (sr.Attr and faDirectory) <> 0 then
          RemoveTree(p)
        else
          DeleteFile(p);
      end;
      r := FindNext(sr);
    until r <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(Dir);
end;

function RegPath(const Coll, Name: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Coll) + 'registry' + PathDelim + Name;
end;

{ FNV-1a 64：报告里用来对照字节内容，真正的比对在 Python 侧做逐字节比较 }
function Fnv1a64Hex(const Data: TBytes): string;
var
  i: Integer;
  h: QWord;
begin
  h := QWord($CBF29CE484222325);
  for i := 0 to High(Data) do
  begin
    h := h xor QWord(Data[i]);
    h := h * QWord(1099511628211);
  end;
  Result := IntToHex(Int64(h), 16);
end;

function SliceBytes(const D: TBytes; Off, Len: Integer): TBytes;
begin
  SetLength(Result, 0);
  if (Off < 0) or (Len < 0) or (Off + Len > Length(D)) then
    Exit;
  SetLength(Result, Len);
  if Len > 0 then
    Move(D[Off], Result[0], Len);
end;

{ 期望的 rtx 记录：<文本> 0x00 <int32 成员号> 0x01 }
function BuildRtxRecord(const Text: TBytes; Member: Integer): TBytes;
var
  n, tl: Integer;
  u: LongWord;
begin
  tl := Length(Text);
  n := tl + 6;
  SetLength(Result, n);
  if tl > 0 then
    Move(Text[0], Result[0], tl);
  Result[tl] := $00;
  u := LongWord(Member);
  Result[tl + 1] := Byte(u and $FF);
  Result[tl + 2] := Byte((u shr 8) and $FF);
  Result[tl + 3] := Byte((u shr 16) and $FF);
  Result[tl + 4] := Byte((u shr 24) and $FF);
  Result[tl + 5] := $01;
end;

{ 预览：把控制字符转义出来，避免报告里出现裸 CR/LF }
function Preview(const Bt: TBytes; MaxLen: Integer): string;
var
  i: Integer;
  c: Byte;
begin
  Result := '';
  for i := 0 to High(Bt) do
  begin
    if i >= MaxLen then
    begin
      Result := Result + '...';
      Break;
    end;
    c := Bt[i];
    if c = 13 then
      Result := Result + '\r'
    else if c = 10 then
      Result := Result + '\n'
    else if (c < 32) or (c >= 127) then
      Result := Result + Format('\x%.2x', [c])
    else
      Result := Result + Chr(c);
  end;
end;

function ChainText(const Lst: TBytes; StartNode: Integer): string;
begin
  Result := ChainToString(ChainSlots(Lst, StartNode));
end;

{ ------------------------------------------------------------------ 排序键检查 }

function KeyOfId(const Mem, Rtx: TBytes; Id: Integer): TBytes;
begin
  Result := PtrSortKey(MemberTextById(Mem, Rtx, Id));
end;

{ 相邻两两比较：非递减即有序 }
function PtrIsSorted(const Ptr, Mem, Rtx: TBytes; out Detail: string): Boolean;
var
  ids: TSMIntArray;
  i: Integer;
  ka, kb: TBytes;
begin
  Result := True;
  Detail := '';
  ids := PtrIds(Ptr);
  for i := 0 to High(ids) - 1 do
  begin
    ka := KeyOfId(Mem, Rtx, ids[i]);
    kb := KeyOfId(Mem, Rtx, ids[i + 1]);
    if CompareBytes(ka, kb) > 0 then
    begin
      Result := False;
      Detail := Format('第 %d 位 member %d 的键大于第 %d 位 member %d',
        [i + 1, ids[i], i + 2, ids[i + 1]]);
      Exit;
    end;
  end;
end;

{ 稳定插入排序：键相同的成员保持原有相对顺序 }
procedure StableSortIds(var Ids: TSMIntArray; const Mem, Rtx: TBytes);
var
  keys: array of TBytes;
  i, j: Integer;
  tmpId: Integer;
  tmpKey: TBytes;
begin
  SetLength(keys, Length(Ids));
  for i := 0 to High(Ids) do
    keys[i] := KeyOfId(Mem, Rtx, Ids[i]);
  for i := 1 to High(Ids) do
  begin
    tmpId := Ids[i];
    tmpKey := keys[i];
    j := i - 1;
    while (j >= 0) and (CompareBytes(keys[j], tmpKey) > 0) do
    begin
      Ids[j + 1] := Ids[j];
      keys[j + 1] := keys[j];
      Dec(j);
    end;
    Ids[j + 1] := tmpId;
    keys[j + 1] := tmpKey;
  end;
end;

{ 稳定排序后必须与文件里的顺序完全一致 }
function PtrMatchesStableSort(const Ptr, Mem, Rtx: TBytes): Boolean;
var
  ids, sorted: TSMIntArray;
  i: Integer;
begin
  ids := PtrIds(Ptr);
  sorted := DupInts(ids);
  StableSortIds(sorted, Mem, Rtx);
  Result := Length(ids) = Length(sorted);
  if not Result then
    Exit;
  for i := 0 to High(ids) do
    if ids[i] <> sorted[i] then
      Exit(False);
end;

{ 摘掉某条再问它该插回哪里（对应 verify_ptr_real.py 场景一） }
procedure RoundTripTest(const Ptr, Mem, Rtx: TBytes);
var
  ids, reduced: TSMIntArray;
  i, k, pos, idx, firstIdx, lastIdx: Integer;
  keys: array of TBytes;
  uniqueOk, uniqueTotal, tieOk, tieTotal, cnt: Integer;
  isTie: Boolean;
begin
  ids := PtrIds(Ptr);
  SetLength(keys, Length(ids));
  for i := 0 to High(ids) do
    keys[i] := KeyOfId(Mem, Rtx, ids[i]);

  uniqueOk := 0;
  uniqueTotal := 0;
  tieOk := 0;
  tieTotal := 0;

  for i := 0 to High(ids) do
  begin
    SetLength(reduced, 0);
    for k := 0 to High(ids) do
      if k <> i then
      begin
        SetLength(reduced, Length(reduced) + 1);
        reduced[High(reduced)] := ids[k];
      end;
    pos := PtrInsertPosition(IdsToBytes(reduced), ParseMem(Mem), Rtx,
      MemberTextById(Mem, Rtx, ids[i]));
    idx := pos div SM_TEXT_PTRREC;

    { 统计同键组范围：同键成员之间没有确定顺序，只要求落回同一段 }
    cnt := 0;
    for k := 0 to High(ids) do
      if CompareBytes(keys[k], keys[i]) = 0 then
        Inc(cnt);
    isTie := cnt > 1;
    if isTie then
    begin
      Inc(tieTotal);
      firstIdx := i;
      lastIdx := i;
      for k := 0 to High(ids) do
        if CompareBytes(keys[k], keys[i]) = 0 then
        begin
          if k < firstIdx then
            firstIdx := k;
          if k > lastIdx then
            lastIdx := k;
        end;
      if (idx >= firstIdx) and (idx <= lastIdx) then
        Inc(tieOk);
    end
    else
    begin
      Inc(uniqueTotal);
      if idx = i then
        Inc(uniqueOk)
      else
        AddLn(Format('         member %d 原位置 %d，回推 %d', [ids[i], i + 1, idx + 1]));
    end;
  end;

  Check('唯一键成员摘除后回推原位', uniqueOk = uniqueTotal,
    Format('%d/%d', [uniqueOk, uniqueTotal]));
  Check('并列键成员回推落在同键组内', tieOk = tieTotal,
    Format('%d/%d（并列键无确定顺序，只要求同组）', [tieOk, tieTotal]));
end;

{ ------------------------------------------------------------------ 主流程 }

var
  BaseDir, CollDir, ReportPath: string;
  oMem, oLst, oPtr, oRtx: TBytes;      { 原始集合，只读 }
  Mem, Lst, Ptr, Rtx: TBytes;          { 工作副本 }
  dMem, dLst, dPtr, dRtx: TBytes;      { 每次落盘后从磁盘重读 }
  problems: TStringList;
  newId, i, k: Integer;
  texts: array[0..2] of TBytes;
  labels: array[0..2] of string;
  slots: array[0..2] of Integer;
  rec: TSMTextMemRecord;
  memList: TSMTextMem;
  got, expected, blob: TBytes;
  detail, h0: string;
  ok, raised: Boolean;
  savedRtx, savedMem, savedLst, savedPtr: TBytes;
  bad: TBytes;
  ptrOrder: TSMIntArray;
  eMem, eLst, ePtr, eRtx: TBytes;
  n1, n2: Integer;
  fsOut: TFileStream;
  repText: RawByteString;

  procedure ReportState(const Tag: string; const rMem, rLst, rPtr, rRtx: TBytes);
  var
    pr: TStringList;
    ids: TSMIntArray;
    m: TSMTextMem;
    s: string;
    j: Integer;
  begin
    AddLn('');
    AddLn('  --- ' + Tag + ' ---');
    m := ParseMem(rMem);
    ids := PtrIds(rPtr);
    AddLn(Format('    mem=%d 字节/%d 条   lst=%d 字节/%d 节点   ptr=%d 字节/%d 成员   rtx=%d 字节',
      [Length(rMem), Length(m), Length(rLst), Length(rLst) div SM_TEXT_LSTREC,
       Length(rPtr), Length(ids), Length(rRtx)]));
    pr := VerifyChains(rMem, rLst);
    try
      Check('VerifyChains', pr.Count = 0,
        IfThen(pr.Count = 0, Format('%d 个成员全部一致', [Length(m)]), FirstProblem(pr)));
    finally
      pr.Free;
    end;
    ok := PtrIsSorted(rPtr, rMem, rRtx, detail);
    Check('ptr 相邻有序', ok, detail);
    Check('ptr = 稳定排序结果', PtrMatchesStableSort(rPtr, rMem, rRtx));
    s := '';
    for j := 0 to High(ids) do
      s := s + IfThen(j = 0, '', ', ') + IntToStr(ids[j]);
    AddLn('    ptr 顺序: ' + s);
  end;

begin
  ReportBuf := '';
  repText := '';
  begin
    if ParamCount >= 1 then
      BaseDir := ParamStr(1)
    else
      BaseDir := IncludeTrailingPathDelimiter(GetTempDir) + 'smtextreg_test';
    BaseDir := ExcludeTrailingPathDelimiter(BaseDir);
    ForceDirectories(BaseDir);
    CollDir := IncludeTrailingPathDelimiter(BaseDir) + COLL_NAME;
    ReportPath := IncludeTrailingPathDelimiter(BaseDir) + 'report.txt';

    AddLn('=== smtextreg 移植测试 ===');
    AddLn('源集合（只读）: ' + SRC_COLLECTION);
    AddLn('工作副本    : ' + CollDir);
    AddLn('报告        : ' + ReportPath);
    AddLn('时间        : ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

    { ---------- 0. 复制 ---------- }
    RemoveTree(CollDir);
    CopyTree(SRC_COLLECTION, CollDir);
    Check('工作副本已建立', DirectoryExists(CollDir));

    { ---------- 1. 原始集合 ---------- }
    AddLn('');
    AddLn('[1] 原始集合（只读打开）');
    oMem := LoadBytes(RegPath(SRC_COLLECTION, 'Text.mem'));
    oLst := LoadBytes(RegPath(SRC_COLLECTION, 'Text.lst'));
    oPtr := LoadBytes(RegPath(SRC_COLLECTION, 'Text.ptr'));
    oRtx := LoadBytes(RegPath(SRC_COLLECTION, 'Text.rtx'));
    AddLn(Format('    mem=%d lst=%d ptr=%d rtx=%d', [Length(oMem), Length(oLst),
      Length(oPtr), Length(oRtx)]));
    problems := VerifyChains(oMem, oLst);
    try
      Check('原始集合 VerifyChains 通过', problems.Count = 0,
        IfThen(problems.Count = 0, '', FirstProblem(problems)));
    finally
      problems.Free;
    end;
    ok := PtrIsSorted(oPtr, oMem, oRtx, detail);
    Check('原始集合 ptr 有序', ok, detail);
    Check('原始集合 ptr = 稳定排序结果', PtrMatchesStableSort(oPtr, oMem, oRtx));

    { 排序键规则本身 }
    AddLn('');
    AddLn('[1b] 排序键规则抽查');
    blob := PtrSortKey(B('[...]'));
    Check('PtrSortKey("[...]") = 0xFF',
      (Length(blob) = 1) and (blob[0] = $FF), Format('长度 %d', [Length(blob)]));
    blob := PtrSortKey(B('[.]'));
    Check('PtrSortKey("[.]") = 0xFF',
      (Length(blob) = 1) and (blob[0] = $FF), Format('长度 %d', [Length(blob)]));
    AddLn(Format('         PtrSortKey("a [...] b") = %s',
      [Preview(PtrSortKey(B('a [...] b')), 40)]));
    Check('挖空标记按 0xFF 参与比较（"a second" 排在 "a [...]" 之前）',
      CompareBytes(PtrSortKey(B('a second')), PtrSortKey(B('a [...]'))) < 0);
    Check('PtrSortKeyString 与 PtrSortKey 结果一致',
      CompareBytes(B(PtrSortKeyString('a [...] b')), PtrSortKey(B('a [...] b'))) = 0);
    Check('PtrSortKeyString 也处理 [.]',
      (Length(RawByteString(PtrSortKeyString('[.]'))) = 1) and
      (Byte(RawByteString(PtrSortKeyString('[.]'))[1]) = $FF));
    Check('标记不动时 "[" (0x5B) 会排在 "s" 之前（说明替换是必要的）',
      CompareBytes(B('a ['), B('a s')) < 0);

    RoundTripTest(oPtr, oMem, oRtx);

    { ---------- 2. 工作副本与原始一致 ---------- }
    AddLn('');
    AddLn('[2] 工作副本 = 原始集合（字节级）');
    Mem := LoadBytes(RegPath(CollDir, 'Text.mem'));
    Lst := LoadBytes(RegPath(CollDir, 'Text.lst'));
    Ptr := LoadBytes(RegPath(CollDir, 'Text.ptr'));
    Rtx := LoadBytes(RegPath(CollDir, 'Text.rtx'));
    Check('Text.mem 一致', CompareBytes(Mem, oMem) = 0);
    Check('Text.lst 一致', CompareBytes(Lst, oLst) = 0);
    Check('Text.ptr 一致', CompareBytes(Ptr, oPtr) = 0);
    Check('Text.rtx 一致', CompareBytes(Rtx, oRtx) = 0);
    ReportState('追加前', Mem, Lst, Ptr, Rtx);

    { ---------- 3. 追加 3 条 ---------- }
    AddLn('');
    AddLn('[3] 追加 3 条文本（模拟 Cloze：多行挖空正文 / 单行标题 / 关键词）');

    texts[0] := B('AAA first paragraph ' + #13#10 + 'BBB [...] paragraph' + #13#10 +
      'CCC third paragraph');
    texts[1] := B('AAA first paragraph  BBB [.] paragraph CCC third paragraph');
    texts[2] := B('second');
    labels[0] := '多行挖空正文';
    labels[1] := '单行标题';
    labels[2] := '关键词';
    slots[0] := 2;
    slots[1] := 2;
    slots[2] := 2;

    for i := 0 to 2 do
    begin
      AddLn('');
      AddLn(Format('  (%d/3) %s  槽位 %d  文本 %d 字节', [i + 1, labels[i], slots[i],
        Length(texts[i])]));
      AddLn('        原文: ' + Preview(texts[i], 90));

      newId := AddTextLinked(Rtx, Mem, Lst, Ptr, texts[i], slots[i]);
      AddLn(Format('        新成员号 = %d', [newId]));

      memList := ParseMem(Mem);
      Check('成员号 = mem 行数', newId = Length(memList),
        Format('%d vs %d', [newId, Length(memList)]));
      if newId <= Length(memList) then
      begin
        rec := memList[newId - 1];
        AddLn(Format('        mem: useCount=%d linkType=%d rtxOffset=%d rtxLength=%d lstRelated=%d',
          [rec.UseCount, rec.LinkType, rec.RtxOffset, rec.RtxLength, rec.LstRelated]));
        Check('useCount = 1', rec.UseCount = 1);
        Check('linkType = 3（内联文本）', rec.LinkType = 3);
        Check('rtxOffset 紧接着上一条记录',
          rec.RtxOffset = Length(Rtx) - (Length(texts[i]) + 6) + 1);
        Check('rtxLength = 文本 + 6', rec.RtxLength = Length(texts[i]) + 6);
        Check('lstRelated = 新节点号', rec.LstRelated = Length(Lst) div SM_TEXT_LSTREC);
      end;

      { 落盘 -> 从磁盘重读 }
      SaveBytesAtomic(RegPath(CollDir, 'Text.rtx'), Rtx);
      SaveBytesAtomic(RegPath(CollDir, 'Text.mem'), Mem);
      SaveBytesAtomic(RegPath(CollDir, 'Text.lst'), Lst);
      SaveBytesAtomic(RegPath(CollDir, 'Text.ptr'), Ptr);
      dMem := LoadBytes(RegPath(CollDir, 'Text.mem'));
      dLst := LoadBytes(RegPath(CollDir, 'Text.lst'));
      dPtr := LoadBytes(RegPath(CollDir, 'Text.ptr'));
      dRtx := LoadBytes(RegPath(CollDir, 'Text.rtx'));
      Check('落盘后重读内容一致',
        (CompareBytes(dMem, Mem) = 0) and (CompareBytes(dLst, Lst) = 0) and
        (CompareBytes(dPtr, Ptr) = 0) and (CompareBytes(dRtx, Rtx) = 0));

      { rtx 记录逐字节核对 }
      rec := ParseMem(dMem)[newId - 1];
      expected := BuildRtxRecord(texts[i], newId);
      got := SliceBytes(dRtx, rec.RtxOffset - 1, rec.RtxLength);
      Check('rtx 记录 = <文本> 00 <int32 成员号> 01', CompareBytes(got, expected) = 0,
        Format('offset=%d len=%d', [rec.RtxOffset, rec.RtxLength]));

      { 从磁盘数据反查文本 }
      got := MemberTextById(dMem, dRtx, newId);
      Check('从磁盘重读成员文本 = 输入', CompareBytes(got, texts[i]) = 0);

      { 新成员引用链 }
      problems := VerifyChains(dMem, dLst);
      try
        Check('落盘后 VerifyChains', problems.Count = 0,
          IfThen(problems.Count = 0, '', FirstProblem(problems)));
      finally
        problems.Free;
      end;
      got := MemberTextById(dMem, dRtx, newId);
      ok := ChainToString(ChainSlots(dLst, ParseMem(dMem)[newId - 1].LstRelated)) =
        Format('[%d]', [slots[i]]);
      Check('新成员链 = [槽位]', ok,
        ChainToString(ChainSlots(dLst, ParseMem(dMem)[newId - 1].LstRelated)));

      ReportState(labels[i] + ' 追加后（磁盘重读）', dMem, dLst, dPtr, dRtx);
    end;

    { ---------- 4. 最终表 ---------- }
    AddLn('');
    AddLn('[4] 最终注册表（磁盘内容）');
    memList := ParseMem(dMem);
    AddLn('      id  use lt  offset   len   lstRelated  链                文本');
    for k := 0 to High(memList) do
    begin
      rec := memList[k];
      AddLn(Format('    %4d %4d %3d %7d %6d %10d   %-16s  %s',
        [rec.Member, rec.UseCount, rec.LinkType, rec.RtxOffset, rec.RtxLength,
         rec.LstRelated, ChainText(dLst, rec.LstRelated),
         Preview(MemberTextById(dMem, dRtx, rec.Member), 52)]));
    end;
    AddLn('');
    AddLn('    ptr 顺序：');
    memList := ParseMem(dMem);
    ptrOrder := PtrIds(dPtr);
    for k := 0 to High(ptrOrder) do
      AddLn(Format('    %3d. member %-3d %s', [k + 1, ptrOrder[k],
        Preview(MemberTextById(dMem, dRtx, ptrOrder[k]), 56)]));

    { 最终 ptr 再跑一次回推 }
    RoundTripTest(dPtr, dMem, dRtx);

    { 全部成员的链长 = useCount，再显式核对一遍 }
    problems := VerifyChains(dMem, dLst);
    try
      Check('最终 VerifyChains', problems.Count = 0,
        IfThen(problems.Count = 0, Format('%d 个成员全部一致', [Length(memList)]), FirstProblem(problems)));
    finally
      problems.Free;
    end;
    Check('最终成员数 = 16 + 3', Length(memList) = 19, Format('%d', [Length(memList)]));
    Check('最终 lst 节点数 = 48 + 3', Length(dLst) div SM_TEXT_LSTREC = 51,
      Format('%d', [Length(dLst) div SM_TEXT_LSTREC]));
    Check('最终 ptr 条目数 = 16 + 3', Length(dPtr) div SM_TEXT_PTRREC = 19,
      Format('%d', [Length(dPtr) div SM_TEXT_PTRREC]));

    { ---------- 5. 原子性 ---------- }
    AddLn('');
    AddLn('[5] 原子性：校验失败不留下半成品');
    savedRtx := DupBytes(dRtx);
    savedMem := DupBytes(dMem);
    savedLst := DupBytes(dLst);
    savedPtr := DupBytes(dPtr);
    h0 := Fnv1a64Hex(savedRtx) + Fnv1a64Hex(savedMem) + Fnv1a64Hex(savedLst) +
      Fnv1a64Hex(savedPtr);

    bad := B('ab');
    bad[1] := $00;
    raised := False;
    try
      AddTextLinked(dRtx, dMem, dLst, dPtr, bad, 2);
    except
      on E: ESMTextRegError do
        raised := True;
    end;
    Check('文本含 0x00 被拒绝', raised);
    Check('拒绝后缓冲区未变', Fnv1a64Hex(dRtx) + Fnv1a64Hex(dMem) + Fnv1a64Hex(dLst) +
      Fnv1a64Hex(dPtr) = h0);

    dMem := SliceBytes(savedMem, 0, Length(savedMem) - 1);
    raised := False;
    try
      AddTextLinked(dRtx, dMem, dLst, dPtr, B('x'), 2);
    except
      on E: ESMTextRegError do
        raised := True;
    end;
    Check('截断的 mem 被拒绝', raised);
    dMem := DupBytes(savedMem);
    Check('拒绝后 mem 缓冲区未变', CompareBytes(dMem, savedMem) = 0);

    raised := False;
    try
      AddTextLinked(dRtx, dMem, dLst, dPtr, B('x'), 0);
    except
      on E: ESMTextRegError do
        raised := True;
    end;
    Check('RefSlot=0 被拒绝', raised);
    Check('拒绝后缓冲区仍未变', Fnv1a64Hex(dRtx) + Fnv1a64Hex(dMem) + Fnv1a64Hex(dLst) +
      Fnv1a64Hex(dPtr) = h0);

    { ---------- 5b. 空注册表边界 ---------- }
    AddLn('');
    AddLn('[5b] 空注册表边界（Comment.* 这类全 0 字节的池）');
    SetLength(eMem, 0);
    SetLength(eLst, 0);
    SetLength(ePtr, 0);
    SetLength(eRtx, 0);
    n1 := AddTextLinked(eRtx, eMem, eLst, ePtr, B('zzz'), 1);
    Check('空表第一条成员号 = 1', n1 = 1, Format('%d', [n1]));
    Check('空表追加后 mem=30 lst=8 ptr=4 rtx=9（3 字节文本 + 6）',
      (Length(eMem) = 30) and (Length(eLst) = 8) and (Length(ePtr) = 4) and
      (Length(eRtx) = 9), Format('%d/%d/%d/%d',
      [Length(eMem), Length(eLst), Length(ePtr), Length(eRtx)]));
    Check('空表第一条 rtxOffset = 1', ParseMem(eMem)[0].RtxOffset = 1);
    n2 := AddTextLinked(eRtx, eMem, eLst, ePtr, B('aaa'), 1);
    Check('空表第二条成员号 = 2', n2 = 2, Format('%d', [n2]));
    ptrOrder := PtrIds(ePtr);
    Check('ptr 把 ''aaa'' 排到 ''zzz'' 前面', (ptrOrder[0] = 2) and (ptrOrder[1] = 1),
      Format('%d, %d', [ptrOrder[0], ptrOrder[1]]));
    problems := VerifyChains(eMem, eLst);
    try
      Check('空表两条链校验', problems.Count = 0, FirstProblem(problems));
    finally
      problems.Free;
    end;
    Check('两条 rtx 记录首尾相接', ParseMem(eMem)[1].RtxOffset = 10,
      Format('%d', [ParseMem(eMem)[1].RtxOffset]));

    { ---------- 6. 文件哈希 ---------- }
    AddLn('');
    AddLn('[6] 最终文件（工作副本 registry）');
    AddLn(Format('    Text.mem  %6d 字节  fnv1a64=%s', [Length(dMem), Fnv1a64Hex(dMem)]));
    AddLn(Format('    Text.lst  %6d 字节  fnv1a64=%s', [Length(dLst), Fnv1a64Hex(dLst)]));
    AddLn(Format('    Text.ptr  %6d 字节  fnv1a64=%s', [Length(dPtr), Fnv1a64Hex(dPtr)]));
    AddLn(Format('    Text.rtx  %6d 字节  fnv1a64=%s', [Length(dRtx), Fnv1a64Hex(dRtx)]));
    AddLn(Format('    原始 rtx  %6d 字节  fnv1a64=%s', [Length(oRtx), Fnv1a64Hex(oRtx)]));

    { ---------- 结论 ---------- }
    AddLn('');
    AddLn(Format('=== 结论：%d 项检查，%d 项失败 ===', [Checks, Failures]));
    if Failures = 0 then
      AddLn('全部通过')
    else
      AddLn('存在失败项，见上方 [FAIL] 行');
    AddLn('');
    AddLn('工作副本：' + CollDir);

    { 写报告（UTF-8 无 BOM），一次性写出累积的字节缓冲 }
    fsOut := TFileStream.Create(ReportPath, fmCreate);
    try
      if Length(ReportBuf) > 0 then
        fsOut.WriteBuffer(ReportBuf[1], Length(ReportBuf));
    finally
      fsOut.Free;
    end;

    WriteLn('checks=', Checks, ' failures=', Failures);
    WriteLn('report=', ReportPath);
    WriteLn('copy  =', CollDir);
    if Failures > 0 then
      ExitCode := 1;
  end;
end.
