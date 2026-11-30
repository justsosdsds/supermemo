unit smnav;

{ 元素导航：在 contents.dat 描述的树里上下移动。

  纯逻辑单元：不涉及界面，不做 IO，不修改 smcollection 或集合文件。
  所有槽位参数和返回值都是 1-based 元素槽位
  （元素槽位 = TSMElement.Slot + 1 = TSMContentItem.Ordinal）。

  返回 Slot = 0 表示"没有可去的地方"：
    Kind   说明这次导航是怎么做的 / 为什么做不了
    Reason 人类可读的细节，成功时也可能带补充说明（例如"经祖先的兄弟跨层"）

  Kind 取值（成功）：
    root  parent  first_child  last_child
    prev_sibling  next_sibling  prev_in_order  next_in_order
  Kind 取值（失败）：
    out_of_range  contents 为空，或槽位参数不在 1..Length(Conts)
    root_element  已经是根（Parent = 0），没有父
    no_child      没有子元素（FirstChild = 0）
    no_sibling    没有兄弟（PrevSibling/NextSibling = 0）
    tree_start    已经在 Contents 顺序表头
    tree_end      已经在 Contents 顺序表尾
    orphan        parent / child / sibling 指针指向不存在的槽位
    cycle         指针成环，遍历已停止

  不假设树是良构的：每个循环都同时有 visited 位图和步数上限两道保险，
  遇到环一定停下来并报告，不会挂死。
}

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, smcollection;

type
  TNavigationResult = record
    Slot: Integer;        { 目标槽位，0 = 无 }
    Kind: string;         { 怎样导航的 / 为什么没成功，见单元头说明 }
    Reason: string;       { 无法导航时的原因（成功时可为空或补充说明） }
  end;

{ 槽位是否落在 1..Length(Conts) 内 }
function ValidSlot(const Conts: TSMContents; ASlot: Integer): Boolean;

{ 沿 parent 一直上溯到根，返回根的槽位 }
function NavigateToRoot(const Conts: TSMContents; ASlot: Integer): TNavigationResult;

{ 父元素 }
function NavigateParent(const Conts: TSMContents; ASlot: Integer): TNavigationResult;

{ 第一个 / 最后一个直接子元素 }
function NavigateFirstChild(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
function NavigateLastChild(const Conts: TSMContents; ASlot: Integer): TNavigationResult;

{ 上一个 / 下一个兄弟 }
function NavigatePrevSibling(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
function NavigateNextSibling(const Conts: TSMContents; ASlot: Integer): TNavigationResult;

{ Contents 顺序里的上一个 / 下一个（深度优先，跨层级） }
function NavigatePrevInOrder(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
function NavigateNextInOrder(const Conts: TSMContents; ASlot: Integer): TNavigationResult;

{ 整棵树扁平化（深度优先），便于界面按顺序显示。
  每个槽位恰好出现一次：先按根的深度优先顺序，再补上从根走不到的槽位
  （孤儿、孤立子链、环成员），保证 Length(Result) = Length(Conts)。 }
function FlattenTree(const Conts: TSMContents): TIntArray;

{ 从某元素往上到根的完整路径（根在前，自己在最后）。
  参数非法返回空数组；遇到环只保留不重复的那一段。 }
function AncestorPath(const Conts: TSMContents; ASlot: Integer): TIntArray;

{ FirstChild -> NextSibling 链上的直接子元素，带 visited 保护。
  越界、孤链、环都不抛异常，返回能走到的部分。 }
function DirectChildren(const Conts: TSMContents; ASlot: Integer): TIntArray;

{ 实际子孙总数（去重、防环），可与 TSMContentItem.ChildCount 对照 }
function DescendantCountOf(const Conts: TSMContents; ASlot: Integer): Integer;

{ 自检：在给定集合上验证这些导航函数。
  Report 由调用方创建（不清空，只追加）；返回 True 表示没有 ERROR 级问题
  （WARN 不算失败，例如空槽不可达）。 }
function SelfTest(const Conts: TSMContents; out Report: TStringList): Boolean;

implementation

type
  TBoolArray = array of Boolean;

function ValidSlot(const Conts: TSMContents; ASlot: Integer): Boolean;
begin
  Result := (ASlot >= 1) and (ASlot <= Length(Conts));
end;

function MakeRes(ASlot: Integer; const AKind, AReason: string): TNavigationResult;
begin
  Result.Slot := ASlot;
  Result.Kind := AKind;
  Result.Reason := AReason;
end;

procedure ResetFlags(var Flags: TBoolArray; ACount: Integer);
begin
  SetLength(Flags, ACount);
  if ACount > 0 then
    FillChar(Flags[0], ACount, 0);
end;

function OutOfRangeRes(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
begin
  if Length(Conts) = 0 then
    Result := MakeRes(0, 'out_of_range', 'contents 为空')
  else
    Result := MakeRes(0, 'out_of_range',
      Format('槽位 %d 越界（有效范围 1..%d）', [ASlot, Length(Conts)]));
end;

function NavigateToRoot(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  seen: TBoolArray;
  cur, parent, steps: Integer;
  trace: string;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));

  ResetFlags(seen, Length(Conts));
  cur := ASlot;
  seen[cur - 1] := True;
  trace := IntToStr(cur);
  steps := 0;
  while True do
  begin
    parent := Conts[cur - 1].Parent;
    if parent = 0 then
    begin
      if cur = ASlot then
        Result := MakeRes(cur, 'root', '自己就是根')
      else
        Result := MakeRes(cur, 'root',
          Format('上溯 %d 步到达根（路径 %s）', [steps, trace]));
      Exit;
    end;
    if not ValidSlot(Conts, parent) then
      Exit(MakeRes(0, 'orphan',
        Format('槽位 %d 的父指针为 %d，超出 1..%d（已走路径 %s）',
          [cur, parent, Length(Conts), trace])));
    if seen[parent - 1] then
      Exit(MakeRes(0, 'cycle',
        Format('父链成环：%d 已经走过（已走路径 %s）', [parent, trace])));
    cur := parent;
    seen[cur - 1] := True;
    trace := trace + '->' + IntToStr(cur);
    Inc(steps);
    if steps > Length(Conts) then
      Exit(MakeRes(0, 'cycle',
        Format('父链超过 %d 步仍未到根，按环处理（路径 %s）', [Length(Conts), trace])));
  end;
end;

function NavigateParent(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  parent: Integer;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));
  parent := Conts[ASlot - 1].Parent;
  if parent = 0 then
    Exit(MakeRes(0, 'root_element', Format('槽位 %d 是根（Parent = 0）', [ASlot])));
  if not ValidSlot(Conts, parent) then
    Exit(MakeRes(0, 'orphan',
      Format('槽位 %d 的父指针为 %d，超出 1..%d', [ASlot, parent, Length(Conts)])));
  if parent = ASlot then
    Exit(MakeRes(0, 'cycle', Format('槽位 %d 的父指针指向自己', [ASlot])));
  Result := MakeRes(parent, 'parent', '');
end;

function NavigateFirstChild(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  fc: Integer;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));
  fc := Conts[ASlot - 1].FirstChild;
  if fc = 0 then
    Exit(MakeRes(0, 'no_child',
      Format('槽位 %d 没有子元素（FirstChild = 0）', [ASlot])));
  if not ValidSlot(Conts, fc) then
    Exit(MakeRes(0, 'orphan',
      Format('槽位 %d 的 FirstChild = %d，超出 1..%d', [ASlot, fc, Length(Conts)])));
  if fc = ASlot then
    Exit(MakeRes(0, 'cycle', Format('槽位 %d 的 FirstChild 指向自己', [ASlot])));
  if Conts[fc - 1].Parent <> ASlot then
    Result := MakeRes(fc, 'first_child',
      Format('子元素 %d 的 Parent = %d，与槽位 %d 不一致（数据异常，仍按 FirstChild 返回）',
        [fc, Conts[fc - 1].Parent, ASlot]))
  else
    Result := MakeRes(fc, 'first_child', '');
end;

function NavigateLastChild(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  lc: Integer;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));
  lc := Conts[ASlot - 1].LastChild;
  if lc = 0 then
    Exit(MakeRes(0, 'no_child',
      Format('槽位 %d 没有子元素（LastChild = 0）', [ASlot])));
  if not ValidSlot(Conts, lc) then
    Exit(MakeRes(0, 'orphan',
      Format('槽位 %d 的 LastChild = %d，超出 1..%d', [ASlot, lc, Length(Conts)])));
  if lc = ASlot then
    Exit(MakeRes(0, 'cycle', Format('槽位 %d 的 LastChild 指向自己', [ASlot])));
  if Conts[lc - 1].Parent <> ASlot then
    Result := MakeRes(lc, 'last_child',
      Format('子元素 %d 的 Parent = %d，与槽位 %d 不一致（数据异常，仍按 LastChild 返回）',
        [lc, Conts[lc - 1].Parent, ASlot]))
  else
    Result := MakeRes(lc, 'last_child', '');
end;

function NavigatePrevSibling(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  ps: Integer;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));
  ps := Conts[ASlot - 1].PrevSibling;
  if ps = 0 then
    Exit(MakeRes(0, 'no_sibling',
      Format('槽位 %d 是第一个兄弟（PrevSibling = 0）', [ASlot])));
  if not ValidSlot(Conts, ps) then
    Exit(MakeRes(0, 'orphan',
      Format('槽位 %d 的 PrevSibling = %d，超出 1..%d', [ASlot, ps, Length(Conts)])));
  if ps = ASlot then
    Exit(MakeRes(0, 'cycle', Format('槽位 %d 的 PrevSibling 指向自己', [ASlot])));
  if Conts[ps - 1].Parent <> Conts[ASlot - 1].Parent then
    Result := MakeRes(ps, 'prev_sibling',
      Format('兄弟 %d 的 Parent = %d，与槽位 %d 的 Parent = %d 不一致（数据异常，仍返回）',
        [ps, Conts[ps - 1].Parent, ASlot, Conts[ASlot - 1].Parent]))
  else
    Result := MakeRes(ps, 'prev_sibling', '');
end;

function NavigateNextSibling(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  ns: Integer;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));
  ns := Conts[ASlot - 1].NextSibling;
  if ns = 0 then
    Exit(MakeRes(0, 'no_sibling',
      Format('槽位 %d 是最后一个兄弟（NextSibling = 0）', [ASlot])));
  if not ValidSlot(Conts, ns) then
    Exit(MakeRes(0, 'orphan',
      Format('槽位 %d 的 NextSibling = %d，超出 1..%d', [ASlot, ns, Length(Conts)])));
  if ns = ASlot then
    Exit(MakeRes(0, 'cycle', Format('槽位 %d 的 NextSibling 指向自己', [ASlot])));
  if Conts[ns - 1].Parent <> Conts[ASlot - 1].Parent then
    Result := MakeRes(ns, 'next_sibling',
      Format('兄弟 %d 的 Parent = %d，与槽位 %d 的 Parent = %d 不一致（数据异常，仍返回）',
        [ns, Conts[ns - 1].Parent, ASlot, Conts[ASlot - 1].Parent]))
  else
    Result := MakeRes(ns, 'next_sibling', '');
end;

function NavigateNextInOrder(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  seen: TBoolArray;
  cur, fc, ns, parent, steps: Integer;
  trace: string;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));

  ResetFlags(seen, Length(Conts));
  cur := ASlot;
  seen[cur - 1] := True;
  trace := IntToStr(cur);

  { 1) 有子元素就先下到第一个子元素（深度优先） }
  fc := Conts[cur - 1].FirstChild;
  if ValidSlot(Conts, fc) and (fc <> cur) and (not seen[fc - 1]) then
    Exit(MakeRes(fc, 'first_child', '进入第一个子元素'));

  { 2) 没有子元素（或子元素指回自己），向上爬到某个祖先的下一个兄弟 }
  steps := 0;
  while True do
  begin
    ns := Conts[cur - 1].NextSibling;
    if ValidSlot(Conts, ns) then
    begin
      if seen[ns - 1] then
        Exit(MakeRes(0, 'cycle',
          Format('兄弟链成环：槽位 %d 的 NextSibling = %d 已经走过（路径 %s）',
            [cur, ns, trace])));
      if cur = ASlot then
        Result := MakeRes(ns, 'next_sibling', '')
      else
        Result := MakeRes(ns, 'next_sibling',
          Format('向上跳出到祖先的兄弟（路径 %s -> %d）', [trace, ns]));
      Exit;
    end;
    if ns <> 0 then
      Exit(MakeRes(0, 'orphan',
        Format('槽位 %d 的 NextSibling = %d，超出 1..%d', [cur, ns, Length(Conts)])));

    parent := Conts[cur - 1].Parent;
    if parent = 0 then
      Exit(MakeRes(0, 'tree_end',
        Format('已到树尾：从槽位 %d 上溯到根都没有下一个元素（路径 %s）',
          [ASlot, trace])));
    if not ValidSlot(Conts, parent) then
      Exit(MakeRes(0, 'orphan',
        Format('槽位 %d 的父指针为 %d，超出 1..%d（路径 %s）',
          [cur, parent, Length(Conts), trace])));
    if seen[parent - 1] then
      Exit(MakeRes(0, 'cycle',
        Format('父链成环：%d 已经走过（路径 %s）', [parent, trace])));

    cur := parent;
    seen[cur - 1] := True;
    trace := trace + '->' + IntToStr(cur);
    Inc(steps);
    if steps > Length(Conts) then
      Exit(MakeRes(0, 'cycle',
        Format('上溯超过 %d 步仍未结束，按环处理（路径 %s）', [Length(Conts), trace])));
  end;
end;

function NavigatePrevInOrder(const Conts: TSMContents; ASlot: Integer): TNavigationResult;
var
  seen: TBoolArray;
  ps, parent, cur, lc, steps: Integer;
  trace: string;
begin
  if not ValidSlot(Conts, ASlot) then
    Exit(OutOfRangeRes(Conts, ASlot));

  ResetFlags(seen, Length(Conts));
  seen[ASlot - 1] := True;

  { 1) 有上一个兄弟：取它的最后一个最深子孙 }
  ps := Conts[ASlot - 1].PrevSibling;
  if ps <> 0 then
  begin
    if not ValidSlot(Conts, ps) then
      Exit(MakeRes(0, 'orphan',
        Format('槽位 %d 的 PrevSibling = %d，超出 1..%d', [ASlot, ps, Length(Conts)])));
    cur := ps;
    seen[cur - 1] := True;
    trace := IntToStr(cur);
    steps := 0;
    while True do
    begin
      lc := Conts[cur - 1].LastChild;
      { 只有子元素真的挂在这个节点下才继续下钻，防脏数据 }
      if (not ValidSlot(Conts, lc)) or (lc = cur) or seen[lc - 1] then
        Break;
      if Conts[lc - 1].Parent <> cur then
        Break;
      cur := lc;
      seen[cur - 1] := True;
      trace := trace + '->' + IntToStr(cur);
      Inc(steps);
      if steps > Length(Conts) then
        Break;
    end;
    Exit(MakeRes(cur, 'prev_sibling',
      Format('取上一个兄弟的最后子孙（路径 %s）', [trace])));
  end;

  { 2) 没有上一个兄弟：顺序里的前一个就是父元素 }
  parent := Conts[ASlot - 1].Parent;
  if parent = 0 then
    Exit(MakeRes(0, 'tree_start',
      Format('已到树头：槽位 %d 是根，前面没有元素', [ASlot])));
  if not ValidSlot(Conts, parent) then
    Exit(MakeRes(0, 'orphan',
      Format('槽位 %d 的父指针为 %d，超出 1..%d', [ASlot, parent, Length(Conts)])));
  Result := MakeRes(parent, 'parent', '无上一个兄弟，顺序前一个即父元素');
end;

function DirectChildren(const Conts: TSMContents; ASlot: Integer): TIntArray;
var
  seen: TBoolArray;
  cur: Integer;
begin
  Result := nil;
  if not ValidSlot(Conts, ASlot) then
    Exit;
  ResetFlags(seen, Length(Conts));
  cur := Conts[ASlot - 1].FirstChild;
  while ValidSlot(Conts, cur) do
  begin
    if seen[cur - 1] then
      Break;
    seen[cur - 1] := True;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := cur;
    cur := Conts[cur - 1].NextSibling;
  end;
end;

function DescendantCountOf(const Conts: TSMContents; ASlot: Integer): Integer;
var
  seen: TBoolArray;
  total: Integer;

  procedure Walk(ASub: Integer);
  var
    cur: Integer;
  begin
    cur := Conts[ASub - 1].FirstChild;
    while ValidSlot(Conts, cur) do
    begin
      if seen[cur - 1] then
        Break;
      seen[cur - 1] := True;
      Inc(total);
      Walk(cur);
      cur := Conts[cur - 1].NextSibling;
    end;
  end;

begin
  total := 0;
  if not ValidSlot(Conts, ASlot) then
    Exit(0);
  ResetFlags(seen, Length(Conts));
  seen[ASlot - 1] := True;
  Walk(ASlot);
  Result := total;
end;

function FlattenTree(const Conts: TSMContents): TIntArray;
var
  seen: TBoolArray;
  n, i: Integer;

  procedure Walk(ASub: Integer);
  var
    cur: Integer;
  begin
    if seen[ASub - 1] then
      Exit;
    seen[ASub - 1] := True;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := ASub;
    cur := Conts[ASub - 1].FirstChild;
    while ValidSlot(Conts, cur) do
    begin
      if seen[cur - 1] then
        Break;
      Walk(cur);
      cur := Conts[cur - 1].NextSibling;
    end;
  end;

begin
  SetLength(Result, 0);
  n := Length(Conts);
  if n = 0 then
    Exit;
  ResetFlags(seen, n);

  { 先按根的深度优先顺序 }
  for i := 1 to n do
    if Conts[i - 1].Parent = 0 then
      Walk(i);

  { 再把从任何根都走不到的槽位补在后面（孤儿、孤立子链、环成员），保证全覆盖 }
  for i := 1 to n do
    if not seen[i - 1] then
      Walk(i);
end;

function AncestorPath(const Conts: TSMContents; ASlot: Integer): TIntArray;
var
  seen: TBoolArray;
  cur, parent, cnt: Integer;
begin
  Result := nil;
  if not ValidSlot(Conts, ASlot) then
    Exit;
  ResetFlags(seen, Length(Conts));
  cnt := 0;
  SetLength(Result, Length(Conts));
  cur := ASlot;
  seen[cur - 1] := True;
  Result[cnt] := cur;
  Inc(cnt);
  while True do
  begin
    parent := Conts[cur - 1].Parent;
    if not ValidSlot(Conts, parent) then
      Break;                      { 0 = 到根；越界 = 孤儿 }
    if seen[parent - 1] then
      Break;                      { 成环，停在这里 }
    cur := parent;
    seen[cur - 1] := True;
    Result[cnt] := cur;
    Inc(cnt);
    if cnt >= Length(Conts) then
      Break;
  end;
  SetLength(Result, cnt);
  { 当前是 自己 -> ... -> 根，反过来变成 根 -> ... -> 自己 }
  for cnt := 0 to (Length(Result) div 2) - 1 do
  begin
    cur := Result[cnt];
    Result[cnt] := Result[High(Result) - cnt];
    Result[High(Result) - cnt] := cur;
  end;
end;

{ SelfTest 的 Report 是调用方创建、本单元只追加的 out 参数，
  FPC 3.2.2 会对这类 out 参数误报 5037 "does not seem to be initialized"，
  这里只在这个函数范围内关掉该警告。 }
{$push}{$warn 5037 off}
function SelfTest(const Conts: TSMContents; out Report: TStringList): Boolean;
var
  n, i, k, cnt, prev, cur, fc, lc, errs, warns, checks, fails: Integer;
  seen: TBoolArray;
  state: array of Byte;
  chain: TIntArray;
  roots: TIntArray;
  flat, path: TIntArray;
  res, back: TNavigationResult;
  flags: Byte;
  chainLen, reachCount: Integer;
  tailList: string;
  errA: Integer;                  { 当前判定涉及的主槽位，见 IsFreeSlot }

  { 槽位是否被标成空槽/已删除（contents 里 Flags <> 0）。
    原版删元素后就是留下空槽 + 旧指针，这种残留不算破坏结构。 }
  function IsFreeSlot(ASlot: Integer): Boolean;
  begin
    Result := ValidSlot(Conts, ASlot) and (Conts[ASlot - 1].Flags <> 0);
  end;

  { 问题定级：errA 指向空槽时降为 WARN，指向正常元素（Flags = 0）才算 ERROR }
  procedure Err(const S: string);
  var
    t: string;
  begin
    if IsFreeSlot(errA) then
    begin
      Inc(warns);
      t := S;
      if Copy(t, 1, 7) = 'ERROR: ' then
        Delete(t, 1, 7);
      Report.Add('WARN(空槽，已降级): ' + t);
    end
    else
    begin
      Inc(errs);
      Report.Add(S);
    end;
  end;

  procedure Warn(const S: string);
  begin
    Inc(warns);
    Report.Add(S);
  end;

  { 检查项失败同样按 errA 定级 }
  procedure Check(const AOk: Boolean; const S: string);
  begin
    Inc(checks);
    if AOk then
      Exit;
    if IsFreeSlot(errA) then
    begin
      Inc(warns);
      Report.Add('WARN(空槽) CHECK FAIL: ' + S);
    end
    else
    begin
      Inc(fails);
      Report.Add('CHECK FAIL: ' + S);
    end;
  end;

  { 按 FirstChild -> NextSibling 链把子树标记进 seen }
  procedure MarkSubtree(ASub: Integer);
  var
    cur: Integer;
  begin
    if seen[ASub - 1] then
      Exit;
    seen[ASub - 1] := True;
    cur := Conts[ASub - 1].FirstChild;
    while ValidSlot(Conts, cur) do
    begin
      if seen[cur - 1] then
        Break;
      MarkSubtree(cur);
      cur := Conts[cur - 1].NextSibling;
    end;
  end;

begin
  errs := 0;
  warns := 0;
  checks := 0;
  fails := 0;
  n := Length(Conts);

  Report.Add('--- 结构自检 ---');
  Report.Add(Format('槽位总数: %d', [n]));
  if n = 0 then
  begin
    Err('ERROR: contents 为空，没有任何元素槽位');
    Report.Add('自检结论: 有 ERROR（contents 为空）');
    Exit(False);
  end;

  { 1) 父指针合法性 + 找根 }
  SetLength(roots, 0);
  for i := 1 to n do
  begin
    errA := i;
    cur := Conts[i - 1].Parent;
    if cur = 0 then
    begin
      SetLength(roots, Length(roots) + 1);
      roots[High(roots)] := i;
    end
    else if (cur < 1) or (cur > n) then
      Err(Format('ERROR: 孤儿槽位 %d，Parent = %d 超出 1..%d', [i, cur, n]))
    else if cur = i then
      Err(Format('ERROR: 槽位 %d 的 Parent 指向自己', [i]));
  end;
  if Length(roots) = 0 then
    Err('ERROR: 没有根（不存在 Parent = 0 的槽位），整棵树上溯不到根')
  else
  begin
    Report.Add(Format('根: %d 个', [Length(roots)]));
    for i := 0 to High(roots) do
      Report.Add(Format('  root -> 槽位 %d', [roots[i]]));
    if Length(roots) > 1 then
      Warn(Format('WARN: 有 %d 个根，正常集合应当只有一个', [Length(roots)]));
  end;

  { 2) 父链成环检测：白/灰/黑三色，整体 O(n)，每个环只报一次 }
  errA := 0;                      { 环与根的问题一律按 ERROR 报 }
  SetLength(state, n);
  FillChar(state[0], n, 0);
  SetLength(chain, n);
  for i := 1 to n do
  begin
    if state[i - 1] <> 0 then
      Continue;
    chainLen := 0;
    cur := i;
    while (cur >= 1) and (cur <= n) and (state[cur - 1] = 0) do
    begin
      state[cur - 1] := 1;
      chain[chainLen] := cur;
      Inc(chainLen);
      cur := Conts[cur - 1].Parent;
    end;
    if (cur >= 1) and (cur <= n) and (state[cur - 1] = 1) then
      Err(Format('ERROR: 父链成环，环入口槽位 %d（从槽位 %d 上溯时撞到）', [cur, i]));
    for k := 0 to chainLen - 1 do
      state[chain[k] - 1] := 2;
  end;

  { 3) 子链一致性：Parent 回指、LastChild 就是链尾、链不成环 }
  for i := 1 to n do
  begin
    errA := i;
    fc := Conts[i - 1].FirstChild;
    lc := Conts[i - 1].LastChild;
    if (fc = 0) <> (lc = 0) then
      Err(Format('ERROR: 槽位 %d 的 FirstChild = %d 与 LastChild = %d 不一致',
        [i, fc, lc]));
    if (fc < 0) or (fc > n) then
      Err(Format('ERROR: 槽位 %d 的 FirstChild = %d 超出 1..%d', [i, fc, n]));
    if (lc < 0) or (lc > n) then
      Err(Format('ERROR: 槽位 %d 的 LastChild = %d 超出 1..%d', [i, lc, n]));
    if not ValidSlot(Conts, fc) then
      Continue;
    ResetFlags(seen, n);
    cur := fc;
    prev := 0;
    cnt := 0;
    while ValidSlot(Conts, cur) do
    begin
      if seen[cur - 1] then
      begin
        Err(Format('ERROR: 槽位 %d 的子链在槽位 %d 处成环', [i, cur]));
        Break;
      end;
      seen[cur - 1] := True;
      if Conts[cur - 1].Parent <> i then
        Err(Format('ERROR: 槽位 %d 的子链含槽位 %d，但它 Parent = %d',
          [i, cur, Conts[cur - 1].Parent]));
      prev := cur;
      cur := Conts[cur - 1].NextSibling;
      Inc(cnt);
      if cnt > n then
      begin
        Err(Format('ERROR: 槽位 %d 的子链超过 %d 个节点，按环处理', [i, n]));
        Break;
      end;
    end;
    if (cur < 0) or (cur > n) then
      Err(Format('ERROR: 槽位 %d 的子链尾 NextSibling = %d 超出 1..%d', [i, cur, n]));
    if (prev <> 0) and (lc <> prev) then
      Err(Format('ERROR: 槽位 %d 的 LastChild = %d，子链实际链尾 = %d', [i, lc, prev]));
  end;

  { 4) 兄弟指针互反 }
  for i := 1 to n do
  begin
    errA := i;
    cur := Conts[i - 1].NextSibling;
    if ValidSlot(Conts, cur) and (Conts[cur - 1].PrevSibling <> i) then
      Err(Format('ERROR: 槽位 %d 的 NextSibling = %d，但对方 PrevSibling = %d',
        [i, cur, Conts[cur - 1].PrevSibling]));
    cur := Conts[i - 1].PrevSibling;
    if ValidSlot(Conts, cur) and (Conts[cur - 1].NextSibling <> i) then
      Err(Format('ERROR: 槽位 %d 的 PrevSibling = %d，但对方 NextSibling = %d',
        [i, cur, Conts[cur - 1].NextSibling]));
  end;

  { 5) 可达性（按子链+兄弟链从根实际走一遍，不能用 FlattenTree 的覆盖当可达）
        + 子孙数与 ChildCount 对照 }
  flat := FlattenTree(Conts);
  Report.Add(Format('扁平平铺: %d / %d 个槽位', [Length(flat), n]));
  Check(Length(flat) = n,
    Format('FlattenTree 只覆盖 %d 个槽位，实际 %d 个', [Length(flat), n]));

  ResetFlags(seen, n);
  for i := 1 to n do
    if Conts[i - 1].Parent = 0 then
      MarkSubtree(i);
  reachCount := 0;
  for i := 0 to High(flat) do
    if seen[flat[i] - 1] then
      Inc(reachCount)
    else
      Break;                        { 不可达槽位都堆在扁平列表尾部 }
  for i := 1 to n do
    if not seen[i - 1] then
    begin
      errA := i;
      flags := Conts[i - 1].Flags;
      if flags = 0 then
        Err(Format('ERROR: 槽位 %d 从任何根的链上都走不到（Flags = 0，疑似丢链）', [i]))
      else
        Warn(Format('WARN: 槽位 %d 从链上不可达（Flags = %d，疑似空槽/已删除残留）',
          [i, flags]));
    end;

  for i := 1 to n do
  begin
    cnt := DescendantCountOf(Conts, i);
    if cnt <> Conts[i - 1].ChildCount then
      Warn(Format('WARN: 槽位 %d 的 ChildCount = %d，实际子孙数 = %d'
        + '（该字段是子孙总数，不是直接子数）',
        [i, Conts[i - 1].ChildCount, cnt]));
  end;

  { 6) 扁平列表的"可达前缀"与顺序导航的尾部衔接 }
  if reachCount < Length(flat) then
  begin
    tailList := '';
    for i := reachCount to High(flat) do
    begin
      if tailList <> '' then
        tailList := tailList + ',';
      tailList := tailList + IntToStr(flat[i]);
    end;
    if reachCount > 0 then
    begin
      res := NavigateNextInOrder(Conts, flat[reachCount - 1]);
      if res.Slot = 0 then
        Warn(Format('WARN: 扁平列表尾部有 %d 个从链上走不到的槽位（%s），'
          + '而槽位 %d 的 next_in_order 已经是 %s；界面要按自身需要决定是否过滤这些槽位',
          [Length(flat) - reachCount, tailList, flat[reachCount - 1], res.Kind]));
    end;
  end;

  { 7) 函数级自检：边界防御、到根、路径、顺序互逆、父子与兄弟互逆 }
  errA := 0;
  res := NavigateParent(Conts, 0);
  Check((res.Slot = 0) and (res.Kind = 'out_of_range'),
    'NavigateParent(0) 应返回 out_of_range');
  res := NavigateParent(Conts, n + 1);
  Check((res.Slot = 0) and (res.Kind = 'out_of_range'),
    'NavigateParent(n+1) 应返回 out_of_range');
  res := NavigateNextInOrder(Conts, -5);
  Check((res.Slot = 0) and (res.Kind = 'out_of_range'),
    'NavigateNextInOrder(-5) 应返回 out_of_range');
  res := NavigatePrevInOrder(Conts, n + 100);
  Check((res.Slot = 0) and (res.Kind = 'out_of_range'),
    'NavigatePrevInOrder(n+100) 应返回 out_of_range');
  res := NavigateToRoot(Conts, 0);
  Check((res.Slot = 0) and (res.Kind = 'out_of_range'),
    'NavigateToRoot(0) 应返回 out_of_range');
  Check(Length(AncestorPath(Conts, 0)) = 0, 'AncestorPath(0) 应返回空数组');
  Check(Length(DirectChildren(Conts, n + 1)) = 0, 'DirectChildren(n+1) 应返回空数组');
  Check(DescendantCountOf(Conts, 0) = 0, 'DescendantCountOf(0) 应为 0');

  for i := 1 to n do
  begin
    errA := i;
    { 根一致性 }
    if Length(roots) = 1 then
    begin
      res := NavigateToRoot(Conts, i);
      Check(res.Slot = roots[0],
        Format('槽位 %d 的 NavigateToRoot = %d，期望 %d', [i, res.Slot, roots[0]]));
    end;

    { 到根路径：首元素是根，末元素是自己，逐级父指针吻合 }
    path := AncestorPath(Conts, i);
    Check(Length(path) > 0, Format('槽位 %d 的 AncestorPath 为空', [i]));
    if Length(path) > 0 then
    begin
      Check(path[High(path)] = i,
        Format('槽位 %d 的 AncestorPath 末尾 = %d', [i, path[High(path)]]));
      if Length(roots) = 1 then
        Check(path[0] = roots[0],
          Format('槽位 %d 的 AncestorPath 开头 = %d，期望根 %d', [i, path[0], roots[0]]));
      for k := 0 to High(path) - 1 do
        Check(Conts[path[k + 1] - 1].Parent = path[k],
          Format('槽位 %d 的路径 %d -> %d 不是父子关系', [i, path[k], path[k + 1]]));
    end;

    { 顺序前后互逆 }
    res := NavigateNextInOrder(Conts, i);
    if res.Slot <> 0 then
    begin
      back := NavigatePrevInOrder(Conts, res.Slot);
      Check(back.Slot = i,
        Format('槽位 %d 的下一个 %d 的再前一个 = %d', [i, res.Slot, back.Slot]));
    end;
    res := NavigatePrevInOrder(Conts, i);
    if res.Slot <> 0 then
    begin
      back := NavigateNextInOrder(Conts, res.Slot);
      Check(back.Slot = i,
        Format('槽位 %d 的上一个 %d 的再下一个 = %d', [i, res.Slot, back.Slot]));
    end;

    { 首子 / 末子的父回指 }
    res := NavigateFirstChild(Conts, i);
    if res.Slot <> 0 then
      Check(NavigateParent(Conts, res.Slot).Slot = i,
        Format('槽位 %d 的首子 %d 的父不是它', [i, res.Slot]));
    res := NavigateLastChild(Conts, i);
    if res.Slot <> 0 then
      Check(NavigateParent(Conts, res.Slot).Slot = i,
        Format('槽位 %d 的末子 %d 的父不是它', [i, res.Slot]));

    { 兄弟互逆 }
    res := NavigateNextSibling(Conts, i);
    if res.Slot <> 0 then
    begin
      back := NavigatePrevSibling(Conts, res.Slot);
      Check(back.Slot = i,
        Format('槽位 %d 的下兄弟 %d 的上兄弟 = %d', [i, res.Slot, back.Slot]));
    end;
    res := NavigatePrevSibling(Conts, i);
    if res.Slot <> 0 then
    begin
      back := NavigateNextSibling(Conts, res.Slot);
      Check(back.Slot = i,
        Format('槽位 %d 的上兄弟 %d 的下兄弟 = %d', [i, res.Slot, back.Slot]));
    end;
  end;

  Report.Add(Format('结构问题: ERROR %d 条, WARN %d 条', [errs, warns]));
  Report.Add(Format('函数自检: %d 项，失败 %d 项', [checks, fails]));
  if (errs = 0) and (fails = 0) then
  begin
    if warns = 0 then
      Report.Add('自检结论: 良构（无孤儿、无环、指针自洽）')
    else
      Report.Add('自检结论: 可用（结构自洽，但有 WARN 需要留意）');
    Result := True;
  end
  else
  begin
    Report.Add('自检结论: 有问题（见上面的 ERROR / CHECK FAIL）');
    Result := False;
  end;
end;
{$pop}

end.
