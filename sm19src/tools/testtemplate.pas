program testtemplate;
{ units\smtemplate.pas 的回归测试。

  全程只碰 C:\supermemo\systems\EXTEST 的副本（整棵复制到 %TEMP%），
  原始集合一个字节都不写。

  验证内容
    1. 副本的 17 个模板：成员号 1..17、名字与 Template.rtx 一致、
       +22 的 17 个 componPos 与 compon.dat 前 17 组的起始偏移逐一吻合、
       每组组件类型与模板名匹配（如 Article Picture = [html,image]）。
    2. Template.ptr 是按名字字节序排列的成员号；与文件逐字节重建一致。
    3. FindTemplate 按名字命中/落空。
    4. ApplyTemplate 端到端（原版实测行为）：
         · ElementInfo +61 TemplateId 改成模板成员号；
         · 新模板 useCount +1、lstRelated 指向新追加的 Template.lst 节点；
         · 旧模板 useCount -1（减到 0 时 lstRelated 清 0），旧节点留在文件里；
         · compon.dat 一个字节不变。
       对元素 2 先应用 Article Picture、再改应用 Article，逐步核对。
    5. 重复应用同一模板是 no-op（文件不动）。
    6. SaveAsTemplate 端到端：
         · 新成员记录（useCount=0/linkType=3/lstRelated=0/+26=0）、
           RTX 记录（text + NUL + i32 成员号 + 1）、
           compon.dat 追加元素组件组副本（dummy=0、registryId=0）、
           ptr 按名字序插入；Template.lst 不动。
       连续造两个模板，核对第二个的 ptr 插入位置。
    7. 失败路径：空槽/越界槽/越界模板号必须返回 False 且文件零改动。

  输出：tools\testtemplate_out.txt（纯 ASCII，非 ASCII 字节转成 \xNN）。
}
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Classes, SysUtils, smcollection, smcompon, smtemplate;

const
  SRC_COLL = 'C:\supermemo\systems\EXTEST';
  OUT_FILE = 'testtemplate_out.txt';

  { 原版 EXTEST 的 17 个模板：成员号 1..17 对应的名字 / componPos / 组件类型 }
  TPL_COUNT = 17;
  TPL_NAMES: array[0..16] of string = (
    'RTF Item', 'Classic', 'Item Picture', 'Occlusion', 'RTF Article',
    'Task', 'Multiple Choice', 'Sound item', 'Spelling', 'Pronunciation',
    'Article', 'Article Picture', 'Item', 'YouTube', 'Sound', 'Video', 'Link');
  TPL_CPOS: array[0..16] of Integer = (
    0, 118, 246, 390, 564, 650, 735, 1011, 1167, 1295, 1437, 1522, 1635,
    1751, 1867, 2003, 2122);
  TPL_TYPES: array[0..16] of string = (
    'rtf,rtf',
    'text,text',
    'html,html,image',
    'html,html,image,shape',
    'rtf',
    'html',
    'text,text,text,text,text,text',
    'sound,sound',
    'text,spelling',
    'text,sound',
    'html',
    'html,image',
    'html,html',
    'html,html',
    'html,sound',
    'html,video',
    'html');
  TPL_LAYOUT: array[0..16] of string = (
    'per-type', 'per-type', 'per-type', 'per-type', 'per-type',
    'agree', 'per-type', 'per-type', 'per-type', 'per-type',
    'agree', 'per-type', 'agree', 'agree', 'per-type', 'per-type', 'agree');

  { Template.ptr 的原始内容 }
  TPL_PTR: array[0..16] of Integer = (
    11, 12, 2, 13, 3, 17, 7, 4, 10, 5, 1, 15, 8, 9, 6, 16, 14);

  ELEM_SLOT = 2;       { 单 HTML 的 Topic，被原版拿来做过应用实验 }
  ELEM_SLOT2 = 4;      { 双 HTML 的 Item，拿来另存为模板 }
  ELEM_REC = 118;

var
  LogStream: TFileStream;
  CheckCount, FailCount: Integer;
  TempRoot: string;

type
  TRtxRecX = record
    Start: Integer;
    Text: string;
    A: Integer;
    B: Byte;
  end;
  TRtxRecsX = array of TRtxRecX;

{ ------------------------------------------------------------------ 输出 }

procedure LogRaw(const S: string);
begin
  if S = '' then
    Exit;
  LogStream.WriteBuffer(S[1], Length(S));
end;

procedure LogLine(const S: string);
var
  i: Integer;
  c: Byte;
begin
  for i := 1 to Length(S) do
  begin
    c := Ord(S[i]);
    if (c >= 32) and (c < 127) then
      LogRaw(Chr(c))
    else
      LogRaw(Format('\x%.2x', [c]));
  end;
  LogRaw(#13#10);
end;

procedure Out(const S: string);
begin
  WriteLn(S);
  LogLine(S);
end;

function Suffix(const S: string): string;
begin
  if S = '' then
    Result := ''
  else
    Result := ' -- ' + S;
end;

procedure Check(const AName: string; ACond: Boolean; const AExtra: string = '');
begin
  Inc(CheckCount);
  if ACond then
    Out('  [PASS] ' + AName + Suffix(AExtra))
  else
  begin
    Inc(FailCount);
    Out('  [FAIL] ' + AName + Suffix(AExtra));
  end;
end;

procedure Head(const S: string);
begin
  Out('');
  Out('---- ' + S + ' ----');
end;

{ ------------------------------------------------------------------ 文件 }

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

function ReadFileBytes(const AFile: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(AFile) then
    Exit;
  fs := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

function RegFile(const AColl, AName, AExt: string): string;
begin
  Result := IncludeTrailingPathDelimiter(AColl) + 'registry' + PathDelim +
    AName + '.' + AExt;
end;

function InfoFile(const AColl, AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(AColl) + 'info' + PathDelim + AName;
end;

function GetI32(const D: TBytes; Off: Integer): Integer;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := Integer(u);
end;

function BytesEqual(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
    ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

function BytesDiffCount(const A, B: TBytes): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(A) do
    if (i > High(B)) or (A[i] <> B[i]) then
      Inc(Result);
end;

function TypesOf(const T: TSMTemplate): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(T.Components) do
  begin
    if i > 0 then
      Result := Result + ',';
    Result := Result + T.Components[i].TypeName;
  end;
end;

function HexOf(const D: TBytes; Off, Len: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := Off to Off + Len - 1 do
  begin
    if i > Off then
      Result := Result + ' ';
    Result := Result + Format('%.2x', [D[i]]);
  end;
end;

{ ------------------------------------------------------------------ 主程序 }

var
  Coll: TSMCollection;
  ts: TSMTemplates;
  mem, lst, elems, compon, ptr, rtx: TBytes;
  mem0, lst0, elems0, compon0, ptr0: TBytes;
  recs: TRtxRecsX;
  groups: TSMComponentGroups;
  g2: TSMComponentGroup;
  i, idx, member: Integer;
  ok: Boolean;
  msg: string;
  expectPtr: array[0..17] of Integer;

{ 把 .rtx 拆成记录（测试侧独立实现，用于核对） }
procedure ParseRtxTest(const D: TBytes);
var
  p, z: Integer;
begin
  SetLength(recs, 0);
  p := 0;
  while p < Length(D) do
  begin
    z := p;
    while (z < Length(D)) and (D[z] <> 0) do
      Inc(z);
    if z >= Length(D) then
      Break;
    if z + 6 > Length(D) then
      Break;
    SetLength(recs, Length(recs) + 1);
    recs[High(recs)].Start := p;
    SetLength(recs[High(recs)].Text, z - p);
    if z > p then
      Move(D[p], recs[High(recs)].Text[1], z - p);
    recs[High(recs)].A := GetI32(D, z + 1);
    recs[High(recs)].B := D[z + 5];
    p := z + 6;
  end;
end;

function RtxTextOfMember(AMember: Integer): string;
var
  j: Integer;
begin
  Result := '';
  for j := 0 to High(recs) do
    if recs[j].A = AMember then
      Exit(recs[j].Text);
end;

begin
  LogStream := TFileStream.Create(OUT_FILE, fmCreate);
  CheckCount := 0;
  FailCount := 0;
  try
    Out('smtemplate unit test');
    Out('source collection: ' + SRC_COLL);

    Head('1. copy EXTEST to a temp dir (originals untouched)');
    TempRoot := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'smtemplate_' +
      FormatDateTime('yyyymmdd_hhnnss', Now);
    CopyTree(SRC_COLL, TempRoot);
    Check('temp copy has registry\Template.mem',
      FileExists(RegFile(TempRoot, 'Template', 'mem')), TempRoot);
    Out('  TEMP_COLL=' + TempRoot);

    Coll := TSMCollection.Create(TempRoot);
    try
      { ---- 读结构 ---- }
      Head('2. ReadTemplates: 17 members, names/offsets/components');
      ts := ReadTemplates(Coll);
      Check('ReadTemplates returns 17 templates', Length(ts) = TPL_COUNT,
        Format('got %d', [Length(ts)]));
      for i := 0 to High(ts) do
      begin
        Check(Format('member %d number', [i + 1]), ts[i].Member = i + 1);
        Check(Format('member %d name', [i + 1]), ts[i].Name = TPL_NAMES[i],
          ts[i].Name);
        Check(Format('member %d componPos', [i + 1]), ts[i].ComponPos = TPL_CPOS[i],
          Format('got %d want %d', [ts[i].ComponPos, TPL_CPOS[i]]));
        Check(Format('member %d component types', [i + 1]),
          TypesOf(ts[i]) = TPL_TYPES[i],
          Format('got [%s] want [%s]', [TypesOf(ts[i]), TPL_TYPES[i]]));
        Check(Format('member %d layout', [i + 1]), ts[i].Layout = TPL_LAYOUT[i],
          Format('got %s want %s', [ts[i].Layout, TPL_LAYOUT[i]]));
      end;

      Head('3. compon.dat tiling: the 17 componPos are exactly the first 17 groups');
      compon := Coll.ComponData;
      groups := ScanGroups(compon);
      Check('compon.dat has at least 17 groups', Length(groups) >= TPL_COUNT,
        Format('got %d', [Length(groups)]));
      for i := 0 to TPL_COUNT - 1 do
        if i <= High(groups) then
          Check(Format('group %d starts at componPos %d', [i, TPL_CPOS[i]]),
            groups[i].Pos = TPL_CPOS[i],
            Format('got %d', [groups[i].Pos]));
      for i := 0 to TPL_COUNT - 1 do
        if i <= High(groups) then
          Check(Format('group %d Slot=0', [i]), groups[i].Slot = 0,
            Format('slot=%d', [groups[i].Slot]));

      Head('4. Template.ptr is the member IDs sorted by template name bytes');
      ptr := ReadFileBytes(RegFile(TempRoot, 'Template', 'ptr'));
      Check('Template.ptr is 68 bytes', Length(ptr) = 68,
        Format('got %d', [Length(ptr)]));
      for i := 0 to TPL_COUNT - 1 do
        Check(Format('ptr[%d] = %d', [i, TPL_PTR[i]]),
          GetI32(ptr, i * 4) = TPL_PTR[i],
          Format('got %d', [GetI32(ptr, i * 4)]));
      for i := 0 to TPL_COUNT - 2 do
        Check(Format('ptr[%d] name <= ptr[%d] name', [i, i + 1]),
          ts[TPL_PTR[i] - 1].Name <= ts[TPL_PTR[i + 1] - 1].Name);

      Head('5. FindTemplate');
      ok := FindTemplate(Coll, 'Article Picture', idx);
      Check('FindTemplate("Article Picture") found', ok);
      Check('  index is 11 (0-based)', idx = 11, Format('got %d', [idx]));
      Check('  member is 12', (idx >= 0) and (ts[idx].Member = 12));
      Check('  componPos is 1522', (idx >= 0) and (ts[idx].ComponPos = 1522));
      ok := FindTemplate(Coll, 'No Such Template', idx);
      Check('FindTemplate("No Such Template") not found', not ok);
      Check('  index is -1', idx = -1, Format('got %d', [idx]));

      { ---- 应用模板 ---- }
      Head('6. ApplyTemplate: Article Picture (member 12) on element slot 2');
      mem0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      lst0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems0 := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));
      compon0 := ReadFileBytes(InfoFile(TempRoot, 'compon.dat'));
      Check('element 2 starts with TemplateId=0',
        GetI32(elems0, (ELEM_SLOT - 1) * ELEM_REC + 61) = 0);

      ok := ApplyTemplate(Coll, ELEM_SLOT, 11, msg);
      Check('ApplyTemplate(Article Picture) returns True', ok, msg);
      Out('  message: ' + msg);

      mem := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      lst := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));
      compon := ReadFileBytes(InfoFile(TempRoot, 'compon.dat'));

      Check('ElementInfo +61 = 12',
        GetI32(elems, (ELEM_SLOT - 1) * ELEM_REC + 61) = 12,
        Format('got %d', [GetI32(elems, (ELEM_SLOT - 1) * ELEM_REC + 61)]));
      Check('Template.mem member 12 useCount 0->1',
        GetI32(mem, 11 * 30 + 0) = 1);
      Check('Template.mem member 12 lstRelated 0->1',
        GetI32(mem, 11 * 30 + 18) = 1);
      Check('Template.mem member 12 componPos untouched (1522)',
        GetI32(mem, 11 * 30 + 22) = 1522);
      Check('Template.lst grew 0 -> 8 bytes', Length(lst) = 8,
        Format('got %d', [Length(lst)]));
      Check('Template.lst node 1 = (slot 2, next 0)',
        (Length(lst) >= 8) and (GetI32(lst, 0) = 2) and (GetI32(lst, 4) = 0),
        HexOf(lst, 0, Length(lst)));
      Check('compon.dat unchanged by ApplyTemplate', BytesEqual(compon, compon0));
      Check('only useCount/lstRelated bytes of member 12 changed',
        (mem[11 * 30 + 4] = mem0[11 * 30 + 4]) and
        (GetI32(mem, 11 * 30 + 10) = GetI32(mem0, 11 * 30 + 10)) and
        (GetI32(mem, 11 * 30 + 14) = GetI32(mem0, 11 * 30 + 14)) and
        (GetI32(mem, 11 * 30 + 26) = GetI32(mem0, 11 * 30 + 26)));

      Head('7. ApplyTemplate: switch element 2 to Article (member 11)');
      ok := ApplyTemplate(Coll, ELEM_SLOT, 10, msg);
      Check('ApplyTemplate(Article) returns True', ok, msg);
      Out('  message: ' + msg);

      mem := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      lst := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));
      Check('ElementInfo +61 = 11',
        GetI32(elems, (ELEM_SLOT - 1) * ELEM_REC + 61) = 11,
        Format('got %d', [GetI32(elems, (ELEM_SLOT - 1) * ELEM_REC + 61)]));
      Check('old member 12 useCount 1->0', GetI32(mem, 11 * 30 + 0) = 0,
        Format('got %d', [GetI32(mem, 11 * 30 + 0)]));
      Check('old member 12 lstRelated 1->0', GetI32(mem, 11 * 30 + 18) = 0,
        Format('got %d', [GetI32(mem, 11 * 30 + 18)]));
      Check('new member 11 useCount 0->1', GetI32(mem, 10 * 30 + 0) = 1);
      Check('new member 11 lstRelated 0->2', GetI32(mem, 10 * 30 + 18) = 2);
      Check('Template.lst grew 8 -> 16 bytes', Length(lst) = 16,
        Format('got %d', [Length(lst)]));
      Check('old node 1 left in place (2,0)',
        (Length(lst) >= 16) and (GetI32(lst, 0) = 2) and (GetI32(lst, 4) = 0));
      Check('new node 2 = (slot 2, next 0)',
        (Length(lst) >= 16) and (GetI32(lst, 8) = 2) and (GetI32(lst, 12) = 0));
      Check('compon.dat still unchanged', BytesEqual(compon, compon0));

      Head('8. re-applying the same template is a no-op');
      mem0 := mem;
      lst0 := lst;
      elems0 := elems;
      ok := ApplyTemplate(Coll, ELEM_SLOT, 10, msg);
      Check('ApplyTemplate(same) returns True', ok, msg);
      mem := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      lst := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));
      Check('Template.mem unchanged', BytesEqual(mem, mem0));
      Check('Template.lst unchanged', BytesEqual(lst, lst0));
      Check('ElementInfo unchanged', BytesEqual(elems, elems0));

      { ---- 另存为模板 ---- }
      Head('9. SaveAsTemplate: element 4 (two HTMLs) -> "Test Template 42"');
      compon0 := ReadFileBytes(InfoFile(TempRoot, 'compon.dat'));
      ptr0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'ptr'));
      rtx := ReadFileBytes(RegFile(TempRoot, 'Template', 'rtx'));
      mem0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      lst0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems0 := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));

      ok := SaveAsTemplate(Coll, ELEM_SLOT2, 'Test Template 42', member, msg);
      Check('SaveAsTemplate returns True', ok, msg);
      Check('new member id is 18', member = 18, Format('got %d', [member]));
      Out('  message: ' + msg);

      mem := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      rtx := ReadFileBytes(RegFile(TempRoot, 'Template', 'rtx'));
      ptr := ReadFileBytes(RegFile(TempRoot, 'Template', 'ptr'));
      compon := ReadFileBytes(InfoFile(TempRoot, 'compon.dat'));
      lst := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));

      Check('Template.mem grew 510 -> 540 bytes', Length(mem) = 540,
        Format('got %d', [Length(mem)]));
      Check('new mem useCount = 0', GetI32(mem, 17 * 30 + 0) = 0);
      Check('new mem linkType = 3', mem[17 * 30 + 4] = 3);
      Check('new mem +5..+9 are zero',
        (mem[17 * 30 + 5] = 0) and (mem[17 * 30 + 6] = 0) and
        (mem[17 * 30 + 7] = 0) and (mem[17 * 30 + 8] = 0) and
        (mem[17 * 30 + 9] = 0));
      Check('new mem rtxOffset = 247 (old rtx size 246 + 1)',
        GetI32(mem, 17 * 30 + 10) = 247,
        Format('got %d', [GetI32(mem, 17 * 30 + 10)]));
      Check('new mem rtxLength = 22 (16-byte name + 6)',
        GetI32(mem, 17 * 30 + 14) = 22,
        Format('got %d', [GetI32(mem, 17 * 30 + 14)]));
      Check('new mem lstRelated = 0', GetI32(mem, 17 * 30 + 18) = 0);
      Check('new mem componPos = 3861 (old compon.dat size)',
        GetI32(mem, 17 * 30 + 22) = 3861,
        Format('got %d', [GetI32(mem, 17 * 30 + 22)]));
      Check('new mem +26 = 0', GetI32(mem, 17 * 30 + 26) = 0);

      Check('Template.rtx grew 246 -> 268 bytes', Length(rtx) = 268,
        Format('got %d', [Length(rtx)]));
      ParseRtxTest(rtx);
      Check('rtx has 18 records', Length(recs) = 18,
        Format('got %d', [Length(recs)]));
      Check('rtx record 18 starts at byte 246', recs[17].Start = 246);
      Check('rtx record 18 text', recs[17].Text = 'Test Template 42', recs[17].Text);
      Check('rtx record 18 A = 18', recs[17].A = 18);
      Check('rtx record 18 B = 1', recs[17].B = 1);

      Check('compon.dat grew 3861 -> 3977 bytes', Length(compon) = 3977,
        Format('got %d', [Length(compon)]));
      Check('compon.dat prefix unchanged',
        CompareMem(@compon[0], @compon0[0], Length(compon0)));
      Check('new group parses at 3861', ParseGroup(compon, 3861, g2));
      Check('new group Slot = 0', g2.Slot = 0, Format('got %d', [g2.Slot]));
      Check('new group count = 2', g2.Count = 2, Format('got %d', [g2.Count]));
      Check('new group layout = agree (two HTMLs)', g2.Layout = 'agree', g2.Layout);
      Check('new group component types html,html',
        (g2.Count = 2) and (g2.Components[0].TypeName = 'html') and
        (g2.Components[1].TypeName = 'html'));
      Check('new group registryIds are 0',
        (g2.Count = 2) and (g2.Components[0].RegistryId = 0) and
        (g2.Components[1].RegistryId = 0));
      Check('new group geometry matches element 4 group',
        (g2.Count = 2) and
        (g2.Components[0].Left = 100) and (g2.Components[0].Top = 57) and
        (g2.Components[0].Width = 9701) and (g2.Components[0].Height = 7848) and
        (g2.Components[1].Left = 100) and (g2.Components[1].Top = 7961) and
        (g2.Components[1].Width = 4989) and (g2.Components[1].Height = 1495));
      Check('new group dummy = 0', GetI32(compon, 3861 + 4) = 0);
      Check('new group reserved block copied (43 bytes)',
        (g2.Skip = 43) and (Length(g2.Reserved) = 43));

      Check('Template.ptr grew 68 -> 72 bytes', Length(ptr) = 72,
        Format('got %d', [Length(ptr)]));
      begin
        expectPtr[0] := 11; expectPtr[1] := 12; expectPtr[2] := 2;
        expectPtr[3] := 13; expectPtr[4] := 3; expectPtr[5] := 17;
        expectPtr[6] := 7;  expectPtr[7] := 4; expectPtr[8] := 10;
        expectPtr[9] := 5;  expectPtr[10] := 1; expectPtr[11] := 15;
        expectPtr[12] := 8; expectPtr[13] := 9; expectPtr[14] := 6;
        expectPtr[15] := 18; expectPtr[16] := 16; expectPtr[17] := 14;
        for i := 0 to 17 do
          Check(Format('ptr[%d] = %d', [i, expectPtr[i]]),
            GetI32(ptr, i * 4) = expectPtr[i],
            Format('got %d', [GetI32(ptr, i * 4)]));
      end;
      Check('Template.lst untouched by SaveAsTemplate', BytesEqual(lst, lst0));
      Check('element 4 TemplateId untouched (0)',
        GetI32(elems, (ELEM_SLOT2 - 1) * ELEM_REC + 61) = 0);
      Check('element 4 componPos untouched (2748)',
        GetI32(elems, (ELEM_SLOT2 - 1) * ELEM_REC + 6) = 2748,
        Format('got %d', [GetI32(elems, (ELEM_SLOT2 - 1) * ELEM_REC + 6)]));

      Head('10. ReadTemplates sees the new template');
      ts := ReadTemplates(Coll);
      Check('now 18 templates', Length(ts) = 18, Format('got %d', [Length(ts)]));
      if Length(ts) = 18 then
      begin
        Check('member 18 name', ts[17].Name = 'Test Template 42', ts[17].Name);
        Check('member 18 componPos', ts[17].ComponPos = 3861,
          Format('got %d', [ts[17].ComponPos]));
        Check('member 18 components html,html', TypesOf(ts[17]) = 'html,html',
          TypesOf(ts[17]));
        Check('member 18 layout agree', ts[17].Layout = 'agree', ts[17].Layout);
      end;
      ok := FindTemplate(Coll, 'Test Template 42', idx);
      Check('FindTemplate finds the new template', ok);
      Check('  index 17', idx = 17, Format('got %d', [idx]));

      Head('11. second SaveAsTemplate inserts at the front of ptr');
      ok := SaveAsTemplate(Coll, ELEM_SLOT2, 'AAA New', member, msg);
      Check('second SaveAsTemplate returns True', ok, msg);
      Check('member is 19', member = 19, Format('got %d', [member]));
      ptr := ReadFileBytes(RegFile(TempRoot, 'Template', 'ptr'));
      Check('ptr is 76 bytes (19 members)', Length(ptr) = 76,
        Format('got %d', [Length(ptr)]));
      Check('ptr[0] = 19 ("AAA New" sorts first)', GetI32(ptr, 0) = 19,
        Format('got %d', [GetI32(ptr, 0)]));
      Check('ptr[1] = 11 (Article)', GetI32(ptr, 4) = 11,
        Format('got %d', [GetI32(ptr, 4)]));
      mem := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      Check('mem is 570 bytes (19 records)', Length(mem) = 570,
        Format('got %d', [Length(mem)]));
      Check('member 19 useCount = 0', GetI32(mem, 18 * 30) = 0);

      Head('12. failure paths leave the files untouched');
      mem0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      lst0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems0 := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));
      compon0 := ReadFileBytes(InfoFile(TempRoot, 'compon.dat'));
      ptr0 := ReadFileBytes(RegFile(TempRoot, 'Template', 'ptr'));

      ok := ApplyTemplate(Coll, 999, 0, msg);
      Check('ApplyTemplate slot 999 fails', not ok, msg);
      ok := ApplyTemplate(Coll, ELEM_SLOT, 999, msg);
      Check('ApplyTemplate template index 999 fails', not ok, msg);
      ok := SaveAsTemplate(Coll, 12, 'Empty Slot', member, msg);
      Check('SaveAsTemplate empty slot 12 fails', not ok, msg);
      ok := SaveAsTemplate(Coll, ELEM_SLOT2, '   ', member, msg);
      Check('SaveAsTemplate blank name fails', not ok, msg);

      mem := ReadFileBytes(RegFile(TempRoot, 'Template', 'mem'));
      lst := ReadFileBytes(RegFile(TempRoot, 'Template', 'lst'));
      elems := ReadFileBytes(InfoFile(TempRoot, 'ElementInfo.dat'));
      compon := ReadFileBytes(InfoFile(TempRoot, 'compon.dat'));
      ptr := ReadFileBytes(RegFile(TempRoot, 'Template', 'ptr'));
      Check('failed calls left Template.mem unchanged', BytesEqual(mem, mem0));
      Check('failed calls left Template.lst unchanged', BytesEqual(lst, lst0));
      Check('failed calls left ElementInfo unchanged', BytesEqual(elems, elems0));
      Check('failed calls left compon.dat unchanged', BytesEqual(compon, compon0));
      Check('failed calls left Template.ptr unchanged', BytesEqual(ptr, ptr0));

      Head('summary');
      Out(Format('checks=%d failures=%d', [CheckCount, FailCount]));
      Out('temp collection kept for the original-version read-back test:');
      Out('  ' + TempRoot);
      if FailCount = 0 then
        Out('RESULT: ALL PASS')
      else
        Out('RESULT: FAILURES');
    finally
      Coll.Free;
    end;
  finally
    LogStream.Free;
  end;
  if FailCount <> 0 then
    Halt(1);
end.
