unit smtemplate;
{ 模板注册表（registry\Template.*）读写。

  本单元是在原版 SuperMemo 19 上做实验后写出来的，下面每条结论都有实测依据
  （见 tools\testtemplate.pas 与 tools\testtemplate_out.txt）：

  ── Template.mem ───────────────────────────────────────────────────
    每条 30 字节，行号（1 基）就是成员号。EXTEST 里 510 字节 = 17 条。
    字段（与 Text.mem 同构，30 字节记录）：
      +0   i32  useCount      引用元素数
      +4   byte linkType      模板恒 3
      +5   5 字节 未知，模板恒 0
      +10  i32  rtxOffset     Template.rtx 里的一基字节偏移
      +14  i32  rtxLength     该条 RTX 记录的总字节数（text + NUL + i32 + byte）
      +18  i32  lstRelated    Template.lst 里的一基节点号，0 = 无引用
      +22  i32  componPos     compon.dat 里组件组的字节偏移，-1 = 无组件
      +26  i32  未知，模板恒 0

    +22 的原版证据：17 条记录的值依次是
      0,118,246,390,564,650,735,1011,1167,1295,1437,1522,1635,1751,1867,2003,2122
    与 compon.dat 里前 17 组（模板库组）的起始偏移逐一吻合；
    例如 "Article Picture"（成员 12）+22=1522，@1522 的组恰为 [html,image]。

  ── Template.rtx ───────────────────────────────────────────────────
    连续记录：text 字节 + #0 + i32 A + byte B。A = 成员号，B = 1（已验证 17/17）。
    rtxOffset 指向记录首字节，rtxLength 覆盖整条记录。

  ── Template.lst ───────────────────────────────────────────────────
    与 Text.lst 完全同构：每节点 8 字节 = (i32 元素槽位, i32 下一节点号)，
    节点号 1 基，0 = 链尾；成员记录的 +18 是链头。
    EXTEST 的 Template.lst 是 0 字节，原因是 17 个模板的 useCount 全 0
    ——没有任何元素引用模板，而不是"模板不用引用链"。

    原版实测（Ctrl+Shift+M → Template Registry → Accept）：
      · 把元素 2 应用成员 11 "Article"：
          ElementInfo +61 (TemplateId) 0 → 11
          成员 11 useCount 0 → 1，lstRelated 0 → 1
          Template.lst 从 0 字节长成 8 字节：节点 1 = (2, 0)
      · 再把元素 2 改应用成员 12 "Article Picture"：
          ElementInfo +61 11 → 12
          成员 11 useCount 1 → 0、lstRelated 1 → 0（节点 1 留在文件里不再引用）
          成员 12 useCount 0 → 1、lstRelated 0 → 2
          Template.lst 追加成 16 字节：节点 2 = (2, 0)
      · 两次实验 compon.dat 一个字节都没变。

  ── 应用模板到底改什么 ─────────────────────────────────────────────
    原版"应用模板"只做三件事：
      1. 元素记录 +61 写入模板成员号；
      2. 旧模板 useCount -1（减到 0 时 lstRelated 清 0）、从旧引用链摘掉该元素节点；
      3. 新模板 useCount +1、lstRelated 指向文件末尾新追加的节点。
    元素自己的组件组（+6 componPos）与 compon.dat 都不动。
    模板的"外观"是运行时把模板组件组和元素自己的组件合并出来的：
    重开原版后元素 2 显示为模板 12 的布局（HTML 在左半幅、右侧空的 image），
    但 compon.dat 仍是元素原来那一个单 HTML 组。所以 ApplyTemplate 只写
    注册表与元素记录，绝不复制组件。

  ── Template.ptr ───────────────────────────────────────────────────
    i32 成员号数组，按模板名的无符号字节序排列（EXTEST 实测 17/17：
    Article, Article Picture, Classic, Item, Item Picture, Link, Multiple Choice,
    Occlusion, Pronunciation, RTF Article, RTF Item, Sound, Sound item, Spelling,
    Task, Video, YouTube）。应用模板不改 ptr；新建模板要把新成员号插进排序位置。

  ── 新建模板（SaveAsTemplate）写什么 ───────────────────────────────
    按已验证格式：
      · compon.dat 末尾追加元素组件组的副本：组 dummy（+4）清 0，
        每个组件的 registryId（组件内 +20）清 0，其余字节原样保留；
      · Template.rtx 末尾追加记录（text + #0 + i32 新成员 + byte 1）；
      · Template.mem 末尾追加 30 字节记录（useCount=0、linkType=3、
        lstRelated=0、componPos=新组偏移、+26=0）；
      · Template.ptr 按名字字节序插入新成员号；
      · Template.lst 不动（新模板还没有引用）。

  注意：Name 与 RTX 文本按集合原始字节处理（中文集合是 CP936），
  本单元不做编码转换；FindTemplate 按字节精确比较。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, smcollection, smcompon;

const
  SM_MEM_REC_SIZE = 30;     { Template.mem / Text.mem 记录长度 }
  SM_LST_NODE_SIZE = 8;     { .lst 引用链节点长度 }
  SM_ELEM_REC_SIZE = 118;   { info\ElementInfo.dat 记录长度 }
  SM_TPL_LINKTYPE = 3;      { 模板记录的 linkType }

  SM_EL_TEMPLATE_ID = 61;   { 元素记录里 TemplateId 的偏移 }

type
  TSMTemplate = record
    Member: Integer;        { 成员号 = mem 行号（1 基） }
    Name: string;           { 模板名，从 Template.rtx 取（原始字节） }
    ComponPos: Integer;     { 组件组在 compon.dat 的偏移，-1 = 无组件 }
    Components: TSMComponents;
    Layout: string;         { per-type / agree / empty / truncated / inconsistent / invalid }
    UseCount: Integer;      { mem +0 的引用计数 }
    LstRelated: Integer;    { mem +18 的引用链头（1 基节点号，0 = 无） }
    RtxOffset: Integer;     { mem +10 的一基 RTX 偏移 }
    RtxLength: Integer;     { mem +14 的 RTX 记录长度 }
  end;
  TSMTemplates = array of TSMTemplate;

{ 读出集合里所有模板（按成员号 1..n 排列）。读不到 mem 返回空数组。 }
function ReadTemplates(ACollection: TSMCollection): TSMTemplates;

{ 按名字找模板（字节精确比较，与 FindTemplate 的 Registry 语义一致）。
  找到返回 True 并给出 0 基的 Index，否则 Index=-1。 }
function FindTemplate(ACollection: TSMCollection; const Name: string;
  out Index: Integer): Boolean;

{ 把模板应用到某个元素：改元素 +61 TemplateId，维护 Template.mem 的
  useCount/lstRelated 与 Template.lst 引用链。ElementSlot 是 1 基槽位
  （与 SuperMemo 元素号、ElementBodyBySlot 一致）。
  compon.dat 不动（原版实测如此），模板外观是运行时合并的。
  所有校验在任何写入之前完成；失败时文件不动。 }
function ApplyTemplate(ACollection: TSMCollection; ElementSlot,
  TemplateIndex: Integer; out Message: string): Boolean;

{ 把某个元素当前的组件组保存成新模板（追加式）。
  返回新成员号 Member。不修改元素本身，也不改 Template.lst。
  ElementSlot 是 1 基槽位；元素没有组件时新模板 componPos=-1。 }
function SaveAsTemplate(ACollection: TSMCollection; ElementSlot: Integer;
  const Name: string; out Member: Integer; out Message: string): Boolean;

implementation

type
  TRtxRec = record
    Start: Integer;      { 记录首字节在 .rtx 里的 0 基偏移 }
    Text: string;        { 文本（已去掉 0x02 控制符） }
    A: Integer;          { 记录尾部的 i32，模板集合里 = 成员号 }
    B: Byte;
  end;
  TRtxRecs = array of TRtxRec;

{ ------------------------------------------------------------------ 路径 }

function RegPath(ACollection: TSMCollection; const ARes, AExt: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + 'registry' +
    PathDelim + ARes + '.' + AExt;
end;

function InfoPath(ACollection: TSMCollection; const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ACollection.Root) + 'info' +
    PathDelim + AName;
end;

{ ------------------------------------------------------------------ 文件 }

function ReadBytes(const AFile: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  if not FileExists(AFile) then
    Exit;
  fs := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(AData, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(AData[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

procedure WriteBytes(const AFile: string; const AData: TBytes);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(AFile, fmCreate);
  try
    if Length(AData) > 0 then
      fs.WriteBuffer(AData[0], Length(AData));
  finally
    fs.Free;
  end;
end;

function CloneBytes(const AData: TBytes): TBytes;
begin
  SetLength(Result, Length(AData));
  if Length(AData) > 0 then
    Move(AData[0], Result[0], Length(AData));
end;

{ ------------------------------------------------------------------ 字节小工具 }

function GetI32(const AData: TBytes; AOff: Integer): Integer; inline;
var
  u: LongWord;
begin
  u := LongWord(AData[AOff]) or (LongWord(AData[AOff + 1]) shl 8) or
       (LongWord(AData[AOff + 2]) shl 16) or (LongWord(AData[AOff + 3]) shl 24);
  Result := Integer(u);
end;

procedure PutI32(var AData: TBytes; AOff: Integer; AValue: Integer); inline;
var
  u: LongWord;
begin
  u := LongWord(AValue);
  AData[AOff] := Byte(u and $FF);
  AData[AOff + 1] := Byte((u shr 8) and $FF);
  AData[AOff + 2] := Byte((u shr 16) and $FF);
  AData[AOff + 3] := Byte((u shr 24) and $FF);
end;

function GetU16(const AData: TBytes; AOff: Integer): Word; inline;
begin
  Result := Word(AData[AOff]) or (Word(AData[AOff + 1]) shl 8);
end;

procedure PutU16(var AData: TBytes; AOff: Integer; AValue: Word); inline;
begin
  AData[AOff] := Byte(AValue and $FF);
  AData[AOff + 1] := Byte((AValue shr 8) and $FF);
end;

function StringBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function BytesString(const AData: TBytes; AStart, ALen: Integer): string;
begin
  Result := '';
  if (AStart < 0) or (ALen <= 0) or (AStart + ALen > Length(AData)) then
    Exit;
  SetLength(Result, ALen);
  Move(AData[AStart], Result[1], ALen);
end;

{ 无符号字节序比较，与 Template.ptr 的排序一致。 }
function CompareBytes(const A, B: string): Integer;
var
  i, n, ca, cb: Integer;
begin
  n := Length(A);
  if Length(B) < n then
    n := Length(B);
  for i := 1 to n do
  begin
    ca := Ord(A[i]);
    cb := Ord(B[i]);
    if ca < cb then
      Exit(-1);
    if ca > cb then
      Exit(1);
  end;
  if Length(A) < Length(B) then
    Result := -1
  else if Length(A) > Length(B) then
    Result := 1
  else
    Result := 0;
end;

{ ------------------------------------------------------------------ RTX }

function ParseRtx(const AData: TBytes): TRtxRecs;
var
  i, z, n: Integer;
  s: string;
begin
  SetLength(Result, 0);
  i := 0;
  n := 0;
  while i < Length(AData) do
  begin
    z := i;
    while (z < Length(AData)) and (AData[z] <> 0) do
      Inc(z);
    if z >= Length(AData) then
      Break;
    { text + #0 + i32 + byte = 至少 6 字节尾巴 }
    if z + 6 > Length(AData) then
      Break;
    s := '';
    if z > i then
      s := BytesString(AData, i, z - i);
    if Pos(#2, s) > 0 then
      s := StringReplace(s, #2, '', [rfReplaceAll]);
    SetLength(Result, n + 1);
    Result[n].Start := i;
    Result[n].Text := s;
    Result[n].A := GetI32(AData, z + 1);
    Result[n].B := AData[z + 5];
    Inc(n);
    i := z + 6;
  end;
end;

function RtxNameAt(const ARecs: TRtxRecs; AOffset: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(ARecs) do
    if ARecs[i].Start = AOffset - 1 then
      Exit(ARecs[i].Text);
end;

function RtxNameOfMember(const ARecs: TRtxRecs; AMember: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(ARecs) do
    if ARecs[i].A = AMember then
      Exit(ARecs[i].Text);
end;

{ ------------------------------------------------------------------ 读取 }

function ReadTemplates(ACollection: TSMCollection): TSMTemplates;
var
  mem, rtx, compon: TBytes;
  recs: TRtxRecs;
  n, i, off: Integer;
  g: TSMComponentGroup;
begin
  SetLength(Result, 0);
  if ACollection = nil then
    Exit;
  if not ReadBytes(RegPath(ACollection, 'Template', 'mem'), mem) then
    Exit;
  if Length(mem) < SM_MEM_REC_SIZE then
    Exit;
  ReadBytes(RegPath(ACollection, 'Template', 'rtx'), rtx);
  recs := ParseRtx(rtx);
  compon := ACollection.ComponData;

  n := Length(mem) div SM_MEM_REC_SIZE;
  SetLength(Result, n);
  for i := 0 to n - 1 do
  begin
    off := i * SM_MEM_REC_SIZE;
    Result[i].Member := i + 1;
    Result[i].UseCount := GetI32(mem, off + 0);
    Result[i].RtxOffset := GetI32(mem, off + 10);
    Result[i].RtxLength := GetI32(mem, off + 14);
    Result[i].LstRelated := GetI32(mem, off + 18);
    Result[i].ComponPos := GetI32(mem, off + 22);
    Result[i].Name := RtxNameAt(recs, Result[i].RtxOffset);
    if Result[i].Name = '' then
      Result[i].Name := RtxNameOfMember(recs, Result[i].Member);
    SetLength(Result[i].Components, 0);
    Result[i].Layout := 'empty';
    if Result[i].ComponPos >= 0 then
    begin
      if ParseGroup(compon, Result[i].ComponPos, g) then
      begin
        Result[i].Components := g.Components;
        Result[i].Layout := g.Layout;
      end
      else
        Result[i].Layout := 'invalid';
    end;
  end;
end;

function FindTemplate(ACollection: TSMCollection; const Name: string;
  out Index: Integer): Boolean;
var
  ts: TSMTemplates;
  i: Integer;
begin
  Result := False;
  Index := -1;
  ts := ReadTemplates(ACollection);
  for i := 0 to High(ts) do
    if ts[i].Name = Name then
    begin
      Index := i;
      Exit(True);
    end;
end;

{ ------------------------------------------------------------------ 应用 }

function ApplyTemplate(ACollection: TSMCollection; ElementSlot,
  TemplateIndex: Integer; out Message: string): Boolean;
var
  ts: TSMTemplates;
  mem, lst, elems, newMem, newLst, newElems: TBytes;
  n, nodeCount, elemOff, oldTpl, newMember: Integer;
  oldUse, newUse, oldHead, newHead: Integer;
  newIndex, nodeIndex: Integer;
  prevNode, curNode, nodePos, nodeSlot, nextNode: Integer;
  memPath, lstPath, elemPath: string;
begin
  Result := False;
  Message := '';
  if ACollection = nil then
  begin
    Message := 'collection is nil';
    Exit;
  end;

  ts := ReadTemplates(ACollection);
  if (TemplateIndex < 0) or (TemplateIndex > High(ts)) then
  begin
    Message := Format('template index %d out of range (0..%d)',
      [TemplateIndex, High(ts)]);
    Exit;
  end;
  newMember := ts[TemplateIndex].Member;

  memPath := RegPath(ACollection, 'Template', 'mem');
  lstPath := RegPath(ACollection, 'Template', 'lst');
  elemPath := InfoPath(ACollection, 'ElementInfo.dat');

  if not ReadBytes(memPath, mem) then
  begin
    Message := 'Template.mem not found';
    Exit;
  end;
  if (Length(mem) < SM_MEM_REC_SIZE) or (Length(mem) mod SM_MEM_REC_SIZE <> 0) then
  begin
    Message := Format('Template.mem size %d is not a multiple of %d',
      [Length(mem), SM_MEM_REC_SIZE]);
    Exit;
  end;
  n := Length(mem) div SM_MEM_REC_SIZE;

  ReadBytes(lstPath, lst);
  if Length(lst) mod SM_LST_NODE_SIZE <> 0 then
  begin
    Message := Format('Template.lst size %d is not a multiple of %d',
      [Length(lst), SM_LST_NODE_SIZE]);
    Exit;
  end;
  nodeCount := Length(lst) div SM_LST_NODE_SIZE;

  if not ReadBytes(elemPath, elems) then
  begin
    Message := 'info\ElementInfo.dat not found';
    Exit;
  end;
  if (ElementSlot < 1) or
     ((ElementSlot - 1) * SM_ELEM_REC_SIZE + SM_ELEM_REC_SIZE > Length(elems)) then
  begin
    Message := Format('element slot %d out of range (1..%d)',
      [ElementSlot, Length(elems) div SM_ELEM_REC_SIZE]);
    Exit;
  end;
  elemOff := (ElementSlot - 1) * SM_ELEM_REC_SIZE;

  if (newMember < 1) or (newMember > n) then
  begin
    Message := Format('template member %d out of range (1..%d)', [newMember, n]);
    Exit;
  end;

  oldTpl := GetI32(elems, elemOff + SM_EL_TEMPLATE_ID);
  if oldTpl = newMember then
  begin
    Message := Format('element %d already uses template "%s" (member %d); nothing to do',
      [ElementSlot, ts[TemplateIndex].Name, newMember]);
    Result := True;
    Exit;
  end;

  { ---- 先克隆，全部校验完再写 ---- }
  newMem := CloneBytes(mem);
  newLst := CloneBytes(lst);
  newElems := CloneBytes(elems);

  { 旧模板：useCount -1，从旧引用链里摘掉这个元素 }
  if (oldTpl >= 1) and (oldTpl <= n) then
  begin
    oldUse := GetI32(newMem, (oldTpl - 1) * SM_MEM_REC_SIZE + 0);
    oldHead := GetI32(newMem, (oldTpl - 1) * SM_MEM_REC_SIZE + 18);
    if oldUse > 0 then
      Dec(oldUse);
    prevNode := 0;
    curNode := oldHead;
    while (curNode >= 1) and (curNode <= nodeCount) do
    begin
      nodePos := (curNode - 1) * SM_LST_NODE_SIZE;
      nodeSlot := GetI32(newLst, nodePos);
      nextNode := GetI32(newLst, nodePos + 4);
      if nodeSlot = ElementSlot then
      begin
        if prevNode = 0 then
          oldHead := nextNode
        else
          PutI32(newLst, (prevNode - 1) * SM_LST_NODE_SIZE + 4, nextNode);
        Break;
      end;
      prevNode := curNode;
      curNode := nextNode;
    end;
    if oldUse = 0 then
      oldHead := 0;
    PutI32(newMem, (oldTpl - 1) * SM_MEM_REC_SIZE + 0, oldUse);
    PutI32(newMem, (oldTpl - 1) * SM_MEM_REC_SIZE + 18, oldHead);
  end;

  { 新模板：useCount +1，链头指向文件末尾新追加的节点（原版追加式） }
  newIndex := (newMember - 1) * SM_MEM_REC_SIZE;
  newUse := GetI32(newMem, newIndex + 0) + 1;
  newHead := GetI32(newMem, newIndex + 18);
  nodeIndex := nodeCount + 1;
  SetLength(newLst, Length(newLst) + SM_LST_NODE_SIZE);
  PutI32(newLst, nodeCount * SM_LST_NODE_SIZE, ElementSlot);
  PutI32(newLst, nodeCount * SM_LST_NODE_SIZE + 4, newHead);
  PutI32(newMem, newIndex + 0, newUse);
  PutI32(newMem, newIndex + 18, nodeIndex);

  { 元素记录：TemplateId }
  PutI32(newElems, elemOff + SM_EL_TEMPLATE_ID, newMember);

  { ---- 写 ---- }
  try
    WriteBytes(memPath, newMem);
    WriteBytes(lstPath, newLst);
    WriteBytes(elemPath, newElems);
  except
    on E: Exception do
    begin
      Message := 'write failed: ' + E.Message;
      Exit;
    end;
  end;

  Message := Format('applied "%s" (member %d) to element %d; TemplateId %d -> %d; ' +
    'useCount %d; lstRelated=%d; Template.lst nodes %d -> %d',
    [ts[TemplateIndex].Name, newMember, ElementSlot, oldTpl, newMember,
     newUse, nodeIndex, nodeCount, nodeCount + 1]);
  Result := True;
end;

{ ------------------------------------------------------------------ 另存 }

function SaveAsTemplate(ACollection: TSMCollection; ElementSlot: Integer;
  const Name: string; out Member: Integer; out Message: string): Boolean;
var
  mem, rtx, compon, elems, ptr: TBytes;
  recs: TRtxRecs;
  n, elemOff, elemComponPos, newMember, newCpos: Integer;
  g: TSMComponentGroup;
  group: TBytes;
  compCount: Integer;
  nameBytes, rec, newMemRec: TBytes;
  newRtxOffset, newRecLen, i: Integer;
  cur, k, hdr, sz: Integer;
  ptrVals, newPtr: array of Integer;
  insertAt, oldMember: Integer;
  oldName: string;
  memPath, rtxPath, ptrPath, elemPath, componPath: string;
begin
  Result := False;
  Member := 0;
  Message := '';
  if ACollection = nil then
  begin
    Message := 'collection is nil';
    Exit;
  end;
  if Trim(Name) = '' then
  begin
    Message := 'template name is empty';
    Exit;
  end;

  memPath := RegPath(ACollection, 'Template', 'mem');
  rtxPath := RegPath(ACollection, 'Template', 'rtx');
  ptrPath := RegPath(ACollection, 'Template', 'ptr');
  elemPath := InfoPath(ACollection, 'ElementInfo.dat');
  componPath := InfoPath(ACollection, 'compon.dat');

  if not ReadBytes(memPath, mem) then
  begin
    Message := 'Template.mem not found';
    Exit;
  end;
  if Length(mem) mod SM_MEM_REC_SIZE <> 0 then
  begin
    Message := Format('Template.mem size %d is not a multiple of %d',
      [Length(mem), SM_MEM_REC_SIZE]);
    Exit;
  end;
  n := Length(mem) div SM_MEM_REC_SIZE;
  newMember := n + 1;

  ReadBytes(rtxPath, rtx);
  if not ReadBytes(componPath, compon) then
  begin
    Message := 'info\compon.dat not found';
    Exit;
  end;
  if not ReadBytes(elemPath, elems) then
  begin
    Message := 'info\ElementInfo.dat not found';
    Exit;
  end;
  if (ElementSlot < 1) or
     ((ElementSlot - 1) * SM_ELEM_REC_SIZE + SM_ELEM_REC_SIZE > Length(elems)) then
  begin
    Message := Format('element slot %d out of range (1..%d)',
      [ElementSlot, Length(elems) div SM_ELEM_REC_SIZE]);
    Exit;
  end;
  elemOff := (ElementSlot - 1) * SM_ELEM_REC_SIZE;
  if GetI32(elems, elemOff + 2) = -1 then
  begin
    Message := Format('element slot %d is empty (TitleId=-1)', [ElementSlot]);
    Exit;
  end;

  { ---- 准备组件组：复制元素自己的组，dummy 清 0、registryId 清 0 ---- }
  SetLength(group, 0);
  newCpos := -1;
  compCount := 0;
  elemComponPos := GetI32(elems, elemOff + 6);
  if elemComponPos >= 0 then
  begin
    if not ParseGroup(compon, elemComponPos, g) then
    begin
      Message := Format('element %d componPos %d is not a valid component group',
        [ElementSlot, elemComponPos]);
      Exit;
    end;
    if (g.Span <= 0) or (elemComponPos + g.Span > Length(compon)) then
    begin
      Message := Format('element %d component group at %d has bad span %d',
        [ElementSlot, elemComponPos, g.Span]);
      Exit;
    end;
    SetLength(group, g.Span);
    Move(compon[elemComponPos], group[0], g.Span);
    { 模板组：dummy 恒 0（模板库 18 组实测），组件 registryId 恒 0 }
    PutI32(group, 4, 0);
    cur := 11 + g.Skip;
    for k := 0 to g.Count - 1 do
    begin
      if cur + 2 > Length(group) then
      begin
        Message := Format('element %d component %d runs past group', [ElementSlot, k]);
        Exit;
      end;
      hdr := GetU16(group, cur);
      sz := ComponentSize(hdr);
      if (sz < 3) or (cur + sz > Length(group)) then
      begin
        Message := Format('element %d component %d has bad size %d', [ElementSlot, k, sz]);
        Exit;
      end;
      if sz >= 22 then
        PutI32(group, cur + 20, 0);
      Inc(cur, sz);
    end;
    newCpos := Length(compon);
    compCount := g.Count;
  end
  else
    newCpos := -1;

  { ---- RTX 记录：text + #0 + i32 成员号 + byte 1 ---- }
  nameBytes := StringBytes(Name);
  newRecLen := Length(nameBytes) + 6;
  newRtxOffset := Length(rtx) + 1;
  SetLength(rec, newRecLen);
  FillChar(rec[0], newRecLen, 0);
  if Length(nameBytes) > 0 then
    Move(nameBytes[0], rec[0], Length(nameBytes));
  PutI32(rec, Length(nameBytes) + 1, newMember);
  rec[Length(nameBytes) + 5] := 1;

  { ---- mem 记录 ---- }
  SetLength(newMemRec, SM_MEM_REC_SIZE);
  FillChar(newMemRec[0], SM_MEM_REC_SIZE, 0);
  newMemRec[4] := SM_TPL_LINKTYPE;
  PutI32(newMemRec, 10, newRtxOffset);
  PutI32(newMemRec, 14, newRecLen);
  PutI32(newMemRec, 18, 0);          { lstRelated：新模板还没有引用 }
  PutI32(newMemRec, 22, newCpos);
  PutI32(newMemRec, 26, 0);

  { ---- ptr：按名字字节序插入新成员号 ---- }
  ReadBytes(ptrPath, ptr);
  SetLength(ptrVals, Length(ptr) div 4);
  for i := 0 to High(ptrVals) do
    ptrVals[i] := GetI32(ptr, i * 4);
  recs := ParseRtx(rtx);
  insertAt := Length(ptrVals);
  for i := 0 to High(ptrVals) do
  begin
    oldMember := ptrVals[i];
    oldName := RtxNameOfMember(recs, oldMember);
    if CompareBytes(Name, oldName) < 0 then
    begin
      insertAt := i;
      Break;
    end;
  end;
  SetLength(newPtr, Length(ptrVals) + 1);
  for i := 0 to insertAt - 1 do
    newPtr[i] := ptrVals[i];
  newPtr[insertAt] := newMember;
  for i := insertAt to High(ptrVals) do
    newPtr[i + 1] := ptrVals[i];
  SetLength(ptr, Length(newPtr) * 4);
  for i := 0 to High(newPtr) do
    PutI32(ptr, i * 4, newPtr[i]);

  { ---- 追加 ---- }
  if newCpos >= 0 then
  begin
    SetLength(compon, Length(compon) + Length(group));
    Move(group[0], compon[newCpos], Length(group));
  end;
  SetLength(rtx, Length(rtx) + Length(rec));
  Move(rec[0], rtx[Length(rtx) - Length(rec)], Length(rec));
  SetLength(mem, Length(mem) + SM_MEM_REC_SIZE);
  Move(newMemRec[0], mem[Length(mem) - SM_MEM_REC_SIZE], SM_MEM_REC_SIZE);

  { ---- 写 ---- }
  try
    if newCpos >= 0 then
      WriteBytes(componPath, compon);
    WriteBytes(rtxPath, rtx);
    WriteBytes(memPath, mem);
    WriteBytes(ptrPath, ptr);
  except
    on E: Exception do
    begin
      Message := 'write failed: ' + E.Message;
      Exit;
    end;
  end;

  Member := newMember;
  Message := Format('saved element %d as template "%s" (member %d); componPos=%d; ' +
    'components=%d; rtxOffset=%d len=%d; ptr insert at %d',
    [ElementSlot, Name, newMember, newCpos, compCount,
     newRtxOffset, newRecLen, insertAt]);
  Result := True;
end;

end.
