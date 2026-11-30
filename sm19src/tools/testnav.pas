program testnav;

{ 验证 units/smnav.pas 的导航函数。

  用法：
    testnav.exe "C:\supermemo\systems\EXTEST"

  结果同时写到 testnav_out.txt（UTF-8 带 BOM），避开控制台编码问题。
  集合只读，不启动 SuperMemo。

  注意：本文件与 smnav.pas 都不加 codepage 指令。FPC 把源码里的中文
  按原样字节存进 AnsiString（标记为系统代码页），所以输出一律用
  RawByteString 逐字节写文件，不做任何 CP 转换，落盘就是标准 UTF-8。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, smcollection, smnav;

var
  C: TSMCollection;
  Conts: TSMContents;
  els: TSMElements;
  Log: TStringList;
  OutPath: string;
  tA: array of Integer;
  tT: array of string;

procedure P(const S: string);
begin
  Log.Add(S);
end;

procedure WriteRaw(fs: TFileStream; const S: string);
begin
  if Length(S) > 0 then
    fs.WriteBuffer(S[1], Length(S));
end;

{ 逐字节写 UTF-8 文件（带 BOM），不经过任何代码页转换 }
procedure SaveUtf8(const AFile: string; sl: TStringList);
var
  fs: TFileStream;
  i: Integer;
  bom: array[0..2] of Byte = ($EF, $BB, $BF);
begin
  fs := TFileStream.Create(AFile, fmCreate);
  try
    fs.WriteBuffer(bom[0], 3);
    for i := 0 to sl.Count - 1 do
    begin
      WriteRaw(fs, sl[i]);
      WriteRaw(fs, #13#10);
    end;
  finally
    fs.Free;
  end;
end;

{ registry/Text.rtx 里同一个 A 只保留第一条，与 python 版 setdefault 一致 }
procedure LoadTitles;
var
  recs: TSMTextRecords;
  i, k, n: Integer;
  dup: Boolean;
begin
  recs := C.TextPool('Text');
  SetLength(tA, Length(recs));
  SetLength(tT, Length(recs));
  n := 0;
  for i := 0 to High(recs) do
  begin
    dup := False;
    for k := 0 to n - 1 do
      if tA[k] = recs[i].A then
      begin
        dup := True;
        Break;
      end;
    if dup then
      Continue;
    tA[n] := recs[i].A;
    tT[n] := recs[i].Text;
    Inc(n);
  end;
  SetLength(tA, n);
  SetLength(tT, n);
end;

function TitleText(ATitleId: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(tA) do
    if tA[i] = ATitleId then
      Exit(tT[i]);
end;

{ 把控制字符变空格、去首尾空白、截断，保证一行一条 }
function Clean(const S: string; AMax: Integer): string;
var
  i: Integer;
  t: string;
begin
  t := '';
  for i := 1 to Length(S) do
    if (S[i] < #32) or (S[i] = #127) then
      t := t + ' '
    else
      t := t + S[i];
  t := Trim(t);
  while Pos('  ', t) > 0 do
    t := StringReplace(t, '  ', ' ', [rfReplaceAll]);
  if Length(t) > AMax then
    t := Copy(t, 1, AMax) + '...';
  Result := t;
end;

function KindName(AType: Byte): string;
begin
  case AType of
    0: Result := 'Topic';
    1: Result := 'Item';
    4: Result := 'Concept';
  else
    Result := '?' + IntToStr(AType);
  end;
end;

function ElementLabel(ASlot: Integer): string;
var
  e: TSMElement;
begin
  if (ASlot < 1) or (ASlot > Length(els)) then
    Exit('<?>');
  e := els[ASlot - 1];
  if e.TitleId = -1 then
    Exit(Format('slot%-3d [空槽]', [ASlot]));
  Result := Format('slot%-3d %-7s #%-3d %s',
    [ASlot, KindName(e.ElementType), e.TitleId, Clean(TitleText(e.TitleId), 56)]);
end;

{ 目标槽位；0 时带上 Kind，方便看清为什么没走成 }
function Show(const R: TNavigationResult): string;
begin
  if R.Slot = 0 then
    Result := '0(' + R.Kind + ')'
  else
    Result := IntToStr(R.Slot);
end;

function PathStr(const A: TIntArray): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(A) do
  begin
    if i > 0 then
      Result := Result + ' > ';
    Result := Result + IntToStr(A[i]);
  end;
  if Result = '' then
    Result := '(空)';
end;

{ 某个槽位在树里的深度：AncestorPath 长度减一（根为 0） }
function DepthOf(ASlot: Integer): Integer;
begin
  Result := Length(AncestorPath(Conts, ASlot)) - 1;
  if Result < 0 then
    Result := -1;
end;

procedure DumpContents;
var
  i: Integer;
begin
  P('=== contents.dat 原始指针（共 ' + IntToStr(Length(Conts)) + ' 条，37 字节/条） ===');
  P(Format('%-5s %-6s %-7s %-6s %-5s %-5s %-5s %-6s',
    ['slot', 'flags', 'parent', 'first', 'last', 'prev', 'next', 'desc']));
  for i := 1 to Length(Conts) do
    P(Format('%-5d %-6d %-7d %-6d %-5d %-5d %-5d %-6d',
      [i, Conts[i - 1].Flags, Conts[i - 1].Parent, Conts[i - 1].FirstChild,
       Conts[i - 1].LastChild, Conts[i - 1].PrevSibling,
       Conts[i - 1].NextSibling, Conts[i - 1].ChildCount]));
  P('');
end;

procedure DumpFlat;
var
  flat: TIntArray;
  i, d: Integer;
  path: TIntArray;
begin
  flat := FlattenTree(Conts);
  P(Format('=== FlattenTree（深度优先，界面顺序，%d 个槽位） ===', [Length(flat)]));
  for i := 0 to High(flat) do
  begin
    path := AncestorPath(Conts, flat[i]);
    d := Length(path) - 1;
    if d < 0 then
      P(Format('%2d. [孤链槽位] %s', [i + 1, ElementLabel(flat[i])]))
    else
      P(Format('%2d. %s%s', [i + 1, StringOfChar(' ', 2 * (d + 1)), ElementLabel(flat[i])]));
  end;
  P('');
end;

{ 非空槽位个数：TitleId <> -1 }
function CountFilled: Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(els) do
    if els[i].TitleId <> -1 then
      Inc(Result);
end;

procedure DumpNavTable;
var
  i: Integer;
  rp, rfc, rlc, rps, rns, rpo, rno: TNavigationResult;
  path: TIntArray;
begin
  P('=== 逐元素导航表（全部 1-based 槽位，0 = 无；括号里是 Kind） ===');
  P(Format('%-5s %-11s %-11s %-11s %-11s %-11s %-13s %-13s %s',
    ['slot', 'parent', 'first_child', 'last_child', 'prev_sib', 'next_sib',
     'prev_in_order', 'next_in_order', '到根路径']));
  for i := 1 to Length(Conts) do
  begin
    rp := NavigateParent(Conts, i);
    rfc := NavigateFirstChild(Conts, i);
    rlc := NavigateLastChild(Conts, i);
    rps := NavigatePrevSibling(Conts, i);
    rns := NavigateNextSibling(Conts, i);
    rpo := NavigatePrevInOrder(Conts, i);
    rno := NavigateNextInOrder(Conts, i);
    path := AncestorPath(Conts, i);
    P(Format('%-5d %-11s %-11s %-11s %-11s %-11s %-13s %-13s %s',
      [i, Show(rp), Show(rfc), Show(rlc), Show(rps), Show(rns),
       Show(rpo), Show(rno), PathStr(path)]));
  end;
  P('');
end;

procedure DumpNavDetail;
var
  i: Integer;
  r: TNavigationResult;

  procedure One(const AName: string; const R: TNavigationResult);
  begin
    if R.Reason <> '' then
      P(Format('    %-14s -> %-11s %s', [AName, Show(R), R.Reason]));
  end;

begin
  P('=== 导航细节（只列带说明的，用于看异常与跨层跳出） ===');
  for i := 1 to Length(Conts) do
  begin
    P(ElementLabel(i));
    One('parent', NavigateParent(Conts, i));
    One('first_child', NavigateFirstChild(Conts, i));
    One('last_child', NavigateLastChild(Conts, i));
    One('prev_sibling', NavigatePrevSibling(Conts, i));
    One('next_sibling', NavigateNextSibling(Conts, i));
    One('prev_in_order', NavigatePrevInOrder(Conts, i));
    One('next_in_order', NavigateNextInOrder(Conts, i));
    r := NavigateToRoot(Conts, i);
    One('to_root', r);
  end;
  P('');
end;

procedure DumpBoundary;
var
  r: TNavigationResult;
  empty: TSMContents;
  path: TIntArray;
begin
  P('=== 越界防御（槽位 0 / 负数 / 超过上界 / 空 contents） ===');
  r := NavigateToRoot(Conts, 0);
  P(Format('NavigateToRoot(0)              -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateParent(Conts, 0);
  P(Format('NavigateParent(0)              -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateFirstChild(Conts, -3);
  P(Format('NavigateFirstChild(-3)         -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateLastChild(Conts, 999);
  P(Format('NavigateLastChild(999)         -> %-12s %s', [Show(r), r.Reason]));
  r := NavigatePrevSibling(Conts, Length(Conts) + 1);
  P(Format('NavigatePrevSibling(n+1)       -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateNextSibling(Conts, 0);
  P(Format('NavigateNextSibling(0)         -> %-12s %s', [Show(r), r.Reason]));
  r := NavigatePrevInOrder(Conts, 0);
  P(Format('NavigatePrevInOrder(0)         -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateNextInOrder(Conts, Length(Conts) + 5);
  P(Format('NavigateNextInOrder(n+5)       -> %-12s %s', [Show(r), r.Reason]));
  path := AncestorPath(Conts, 0);
  P(Format('AncestorPath(0)                -> 长度 %d', [Length(path)]));
  path := AncestorPath(Conts, 999);
  P(Format('AncestorPath(999)              -> 长度 %d', [Length(path)]));
  P(Format('DirectChildren(n+1)            -> 长度 %d', [Length(DirectChildren(Conts, Length(Conts) + 1))]));
  P(Format('DescendantCountOf(-1)          -> %d', [DescendantCountOf(Conts, -1)]));

  SetLength(empty, 0);
  r := NavigateToRoot(empty, 1);
  P(Format('空 contents: NavigateToRoot(1) -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateNextInOrder(empty, 1);
  P(Format('空 contents: NextInOrder(1)    -> %-12s %s', [Show(r), r.Reason]));
  P(Format('空 contents: FlattenTree 长度  -> %d', [Length(FlattenTree(empty))]));
  P('');
end;

procedure DumpSynthetic;
var
  t: TSMContents;
  r: TNavigationResult;
  rep: TStringList;
  i: Integer;
  ok: Boolean;
begin
  P('=== 合成脏数据测试（内存里构树，不碰集合） ===');

  { A. 两个槽位互为父：环 }
  SetLength(t, 2);
  t[0].Ordinal := 1;
  t[0].Parent := 2;
  t[1].Ordinal := 2;
  t[1].Parent := 1;
  r := NavigateToRoot(t, 1);
  P(Format('环 1<->2: NavigateToRoot(1)     -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateNextInOrder(t, 1);
  P(Format('环 1<->2: NavigateNextInOrder(1)-> %-12s %s', [Show(r), r.Reason]));
  r := NavigatePrevInOrder(t, 1);
  P(Format('环 1<->2: NavigatePrevInOrder(1)-> %-12s %s', [Show(r), r.Reason]));
  P(Format('环 1<->2: FlattenTree           -> [%s]', [PathStr(FlattenTree(t))]));
  rep := TStringList.Create;
  try
    ok := SelfTest(t, rep);
    P(Format('环 1<->2: SelfTest = %s（%d 行报告）', [BoolToStr(ok, 'True', 'False'), rep.Count]));
    for i := 0 to rep.Count - 1 do
      if (Pos('ERROR', rep[i]) > 0) or (Pos('结论', rep[i]) > 0) then
        P('    ' + rep[i]);
  finally
    rep.Free;
  end;

  { B. 孤儿：父指向不存在的槽位 }
  SetLength(t, 3);
  t[0].Ordinal := 1;
  t[0].Parent := 0;
  t[1].Ordinal := 2;
  t[1].Parent := 99;
  t[2].Ordinal := 3;
  t[2].Parent := 0;
  r := NavigateParent(t, 2);
  P(Format('孤儿 2->99: NavigateParent(2)    -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateToRoot(t, 2);
  P(Format('孤儿 2->99: NavigateToRoot(2)    -> %-12s %s', [Show(r), r.Reason]));
  P(Format('孤儿 2->99: FlattenTree          -> [%s]', [PathStr(FlattenTree(t))]));

  { C. 兄弟自指：2.next = 2 }
  SetLength(t, 3);
  t[0].Ordinal := 1;
  t[0].Parent := 0;
  t[0].FirstChild := 2;
  t[1].Ordinal := 2;
  t[1].Parent := 1;
  t[1].NextSibling := 2;
  t[2].Ordinal := 3;
  t[2].Parent := 1;
  r := NavigateNextInOrder(t, 2);
  P(Format('自指兄弟: NavigateNextInOrder(2) -> %-12s %s', [Show(r), r.Reason]));
  P(Format('自指兄弟: DirectChildren(1)      -> [%s]',
    [PathStr(DirectChildren(t, 1))]));

  { D. 子链回指父元素：1.first = 1 }
  SetLength(t, 2);
  t[0].Ordinal := 1;
  t[0].Parent := 0;
  t[0].FirstChild := 1;
  t[0].LastChild := 1;
  t[1].Ordinal := 2;
  t[1].Parent := 1;
  r := NavigateFirstChild(t, 1);
  P(Format('自指子: NavigateFirstChild(1)    -> %-12s %s', [Show(r), r.Reason]));
  r := NavigateNextInOrder(t, 1);
  P(Format('自指子: NavigateNextInOrder(1)   -> %-12s %s', [Show(r), r.Reason]));
  P('');
end;

var
  rep: TStringList;
  ok: Boolean;
  i: Integer;
begin
  Log := TStringList.Create;
  rep := TStringList.Create;
  OutPath := ExtractFilePath(ParamStr(0)) + 'testnav_out.txt';

  if ParamCount >= 1 then
    C := TSMCollection.Create(ParamStr(1))
  else
    C := TSMCollection.Create('C:\supermemo\systems\EXTEST');
  try
    C.Load;
    Conts := C.Contents;
    els := C.Elements;
    LoadTitles;

    P('=== smnav 导航自测 ===');
    P('集合: ' + C.Root);
    P(Format('元素记录 %d 条，contents 记录 %d 条', [Length(els), Length(Conts)]));
    P('');

    DumpContents;
    DumpFlat;
    DumpNavTable;
    DumpNavDetail;

    ok := SelfTest(Conts, rep);
    P('=== SelfTest 报告 ===');
    for i := 0 to rep.Count - 1 do
      P(rep[i]);
    P('');
    P('SelfTest 返回值: ' + BoolToStr(ok, 'True', 'False'));
    P('');

    DumpBoundary;
    DumpSynthetic;

    P('=== 总结 ===');
    P(Format('槽位 %d 个，元素 %d 个（其中非空槽位 %d 个，空槽 %d 个）',
      [Length(Conts), Length(els), CountFilled, Length(els) - CountFilled]));
  finally
    C.Free;
  end;

  SaveUtf8(OutPath, Log);
  WriteLn('done -> ' + OutPath);
  rep.Free;
  Log.Free;
end.
