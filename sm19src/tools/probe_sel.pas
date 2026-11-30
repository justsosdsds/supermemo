program probe_sel;
{ 探针：TIpHtmlPanel (TurboPower IPRO) 的选区 API 到底暴露什么、坐标语义是什么。

  iphtml.pas 的事实（先看源码，再在这里实证）：
    public 面：HaveSelection / SelectAll / DeselectAll / CopyToClipboard /
               AllowTextSelect / MasterFrame / HotNode / Scroll / VScrollPos
               —— 没有 SelStart / SelLength / SelText / GetSelText。
    protected：TIpHtmlInternalPanel.SelStart / SelEnd : TPoint   页面坐标
               TIpHtml.FStartSel / FEndSel : TPoint              页面坐标
               TIpHtml.SetSelection(Point, Point)
               TIpHtml.RectList : TFPList   仅含当前视口内被绘制的元素
               TIpHtml.ElementPool
               TIpHtmlNodeBlock.Layouter.FElementQueue : TFPList  每个块的词队列
               TIpHtmlElement.AnsiWord / IsSelected
  Pascal 的 protected 对「本单元 + 后代类」可见，本程序用 cracker 子类（只加方法、
  不加字段）在不改 IPRO 源码的前提下读这些成员，实证：
    1) 访问链 panel -> FMasterFrame -> HyperPanel -> Hyper 通不通
    2) SetSelection 入参坐标语义（页面坐标 vs 客户区坐标）
    3) 程序化选区 -> 取回文本 / 每词 Rect / IsSelected
    4) 鼠标拖拽路径（MouseDown/MouseMove/MouseUp）等价性
    5) RectList 只是视口窗口；整篇词流要走「块树 Layouter.FElementQueue」
    6) 中文 / HTML 实体在词流里的样子（给偏移换算用）

  输出：stdout + tools\probe_sel.txt
}
{$mode objfpc}{$H+}
{$APPTYPE CONSOLE}

uses
  Interfaces, Forms, Controls, Graphics, Classes, SysUtils,
  iphtml, iphtmltypes;

type
  TSelFlags = array of Boolean;

  { TIpHtml 的后代：暴露 protected 的选区状态与 RectList }
  TIpHtmlCrack = class(TIpHtml)
  public
    function StartSelPt: TPoint;
    function EndSelPt: TPoint;
    function Rects: TFPList;
    function HaveSel: Boolean;
    procedure ForceSelection(aStart, aEnd: TPoint);
  end;

  { AppendSelection 是 TIpHtmlNode 的 protected：用它取选中文本，不动剪贴板 }
  TIpHtmlNodeCrack = class(TIpHtmlNode)
  public
    function SelectedText: string;
  end;

  { 每个块的词队列：TIpHtmlBaseLayouter.FElementQueue (protected) }
  TLayouterCrack = class(TIpHtmlBaseLayouter)
  public
    function Queue: TFPList;
  end;

  { TIpHtmlNodeBlock.Layouter 是 public，队列本身要在 cracker 里读 }
  TBlockCrack = class(TIpHtmlNodeBlock)
  public
    function Queue: TFPList;
  end;

  { 内部绘制面板：直接调用 MouseDown/MouseMove/MouseUp 模拟用户拖选 }
  TIpHtmlIntPanelCrack = class(TIpHtmlInternalPanel)
  public
    procedure DragSelect(ax, ay, bx, by: Integer);
    function SelStartPt: TPoint;
    function SelEndPt: TPoint;
    function HasSel: Boolean;
    function ViewLeftValue: Integer;
    function ViewTopValue: Integer;
  end;

  TIpHtmlFrameCrack = class(TIpHtmlFrame)
  public
    function Panel: TIpHtmlInternalPanel;
  end;

  TIpHtmlPanelCrack = class(TIpHtmlPanel)
  public
    function Frame: TIpHtmlFrame;
    function IntPanel: TIpHtmlInternalPanel;
    function Doc: TIpHtmlCrack;
    function Rects: TFPList;
    function DocWords(out AWords: TStringArray; out ASel: TSelFlags): Boolean;
  end;

  TWordRec = record
    W: string;
    Sel: Boolean;
    R: TRect;
  end;
  TWordArr = array of TWordRec;

{ ---------------------------------------------------------------- TIpHtmlCrack }

function TIpHtmlCrack.StartSelPt: TPoint;
begin
  Result := FStartSel;
end;

function TIpHtmlCrack.EndSelPt: TPoint;
begin
  Result := FEndSel;
end;

function TIpHtmlCrack.Rects: TFPList;
begin
  Result := RectList;
end;

function TIpHtmlCrack.HaveSel: Boolean;
begin
  Result := HaveSelection;
end;

procedure TIpHtmlCrack.ForceSelection(aStart, aEnd: TPoint);
begin
  SetSelection(aStart, aEnd);
end;

{ ------------------------------------------------------------ TIpHtmlNodeCrack }

function TIpHtmlNodeCrack.SelectedText: string;
var
  completed: Boolean;
begin
  Result := '';
  completed := False;
  AppendSelection(Result, completed);
end;

{ ------------------------------------------------------------- TLayouterCrack }

function TLayouterCrack.Queue: TFPList;
begin
  Result := FElementQueue;
end;

function TBlockCrack.Queue: TFPList;
begin
  Result := nil;
  if Layouter <> nil then
    Result := TLayouterCrack(Layouter).Queue;
end;

{ -------------------------------------------------------- TIpHtmlIntPanelCrack }

procedure TIpHtmlIntPanelCrack.DragSelect(ax, ay, bx, by: Integer);
begin
  MouseDown(mbLeft, [], ax, ay);
  MouseMove([ssLeft], (ax + bx) div 2, (ay + by) div 2);
  MouseMove([ssLeft], bx, by);
  MouseUp(mbLeft, [], bx, by);
end;

function TIpHtmlIntPanelCrack.SelStartPt: TPoint;
begin
  Result := SelStart;
end;

function TIpHtmlIntPanelCrack.SelEndPt: TPoint;
begin
  Result := SelEnd;
end;

function TIpHtmlIntPanelCrack.HasSel: Boolean;
begin
  Result := HaveSelection;
end;

function TIpHtmlIntPanelCrack.ViewLeftValue: Integer;
begin
  Result := ViewLeft;
end;

function TIpHtmlIntPanelCrack.ViewTopValue: Integer;
begin
  Result := ViewTop;
end;

{ ----------------------------------------------------------- TIpHtmlFrameCrack }

function TIpHtmlFrameCrack.Panel: TIpHtmlInternalPanel;
begin
  Result := HyperPanel;
end;

function TIpHtmlPanelCrack.Frame: TIpHtmlFrame;
begin
  Result := FMasterFrame;
end;

function TIpHtmlPanelCrack.IntPanel: TIpHtmlInternalPanel;
begin
  Result := nil;
  if FMasterFrame <> nil then
    Result := TIpHtmlFrameCrack(FMasterFrame).Panel;
end;

function TIpHtmlPanelCrack.Doc: TIpHtmlCrack;
var
  ip: TIpHtmlInternalPanel;
begin
  Result := nil;
  ip := IntPanel;
  if (ip <> nil) and (ip.Hyper <> nil) then
    Result := TIpHtmlCrack(ip.Hyper);
end;

function TIpHtmlPanelCrack.Rects: TFPList;
var
  d: TIpHtmlCrack;
begin
  Result := nil;
  d := Doc;
  if d <> nil then
    Result := d.Rects;
end;

{ 整篇词流：沿节点树按文档顺序走，每个 TIpHtmlNodeBlock 取出它自己的词队列。
  与 RectList 不同，这个不看视口，短文档/长文档都完整。 }
function TIpHtmlPanelCrack.DocWords(out AWords: TStringArray; out ASel: TSelFlags): Boolean;
var
  acc: TWordArr;
  n: Integer;

  procedure Emit(const W: string; ASelFlag: Boolean);
  begin
    if n >= Length(acc) then
      SetLength(acc, n * 2 + 16);
    acc[n].W := W;
    acc[n].Sel := ASelFlag;
    Inc(n);
  end;

  procedure Walk(Node: TIpHtmlNode);
  var
    i, k: Integer;
    q: TFPList;
    e: PIpHtmlElement;
    multi: TIpHtmlNodeMulti;
  begin
    if Node = nil then
      Exit;
    if Node is TIpHtmlNodeBlock then
    begin
      q := TBlockCrack(TIpHtmlNodeBlock(Node)).Queue;
      if q <> nil then
        for k := 0 to q.Count - 1 do
        begin
          e := PIpHtmlElement(q[k]);
          if e^.ElementType = etWord then
            Emit(e^.AnsiWord, e^.IsSelected);
        end;
    end;
    if Node is TIpHtmlNodeMulti then
    begin
      multi := TIpHtmlNodeMulti(Node);
      for i := 0 to multi.ChildCount - 1 do
        Walk(multi.ChildNode[i]);
    end;
  end;

var
  d: TIpHtmlCrack;
  i: Integer;
begin
  Result := False;
  AWords := nil;
  ASel := nil;
  d := Doc;
  if (d = nil) or (d.HtmlNode = nil) then
    Exit;
  acc := nil;
  n := 0;
  Walk(d.HtmlNode);
  SetLength(AWords, n);
  SetLength(ASel, n);
  for i := 0 to n - 1 do
  begin
    AWords[i] := acc[i].W;
    ASel[i] := acc[i].Sel;
  end;
  Result := n > 0;
end;

{ ---------------------------------------------------------------------- utils }

var
  GLog: TStringList;

procedure L(const S: string);
begin
  WriteLn(S);
  if GLog <> nil then
    GLog.Add(S);
end;

procedure LBlank;
begin
  L('');
end;

function RectStr(const R: TRect): string;
begin
  Result := Format('[%d,%d..%d,%d]', [R.Left, R.Top, R.Right, R.Bottom]);
end;

function ElemKindName(t: TElementType): string;
begin
  case t of
    etWord:       Result := 'word';
    etObject:     Result := 'obj ';
    etSoftLF:     Result := 'slf ';
    etHardLF:     Result := 'hlf ';
    etClearLeft:  Result := 'clL ';
    etClearRight: Result := 'clR ';
    etClearBoth:  Result := 'clB ';
    etIndent:     Result := 'ind ';
    etOutdent:    Result := 'out ';
    etSoftHyphen: Result := 'shy ';
  else
    Result := '??? ';
  end;
end;

function Showable(const S: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(S) do
    if S[i] = ' ' then
      Result := Result + '<SP>'
    else if S[i] = #10 then
      Result := Result + '<LF>'
    else if S[i] = #13 then
      Result := Result + '<CR>'
    else
      Result := Result + S[i];
end;

procedure ForceLayout(P: TIpHtmlPanelCrack);
var
  ip: TIpHtmlInternalPanel;
begin
  ip := P.IntPanel;
  if ip <> nil then
  begin
    ip.Invalidate;
    ip.Repaint;
  end;
  P.Invalidate;
  P.Repaint;
  Application.ProcessMessages;
  Sleep(30);
  Application.ProcessMessages;
  if ip <> nil then
    ip.Repaint;
  Application.ProcessMessages;
end;

procedure DumpRects(P: TIpHtmlPanelCrack; const ATitle: string);
var
  d: TIpHtmlCrack;
  rl: TFPList;
  i: Integer;
  e: PIpHtmlRectListEntry;
  cat: string;
begin
  d := P.Doc;
  if d = nil then
  begin
    L(ATitle + ': Doc = nil');
    Exit;
  end;
  rl := d.Rects;
  if rl = nil then
  begin
    L(ATitle + ': RectList = nil');
    Exit;
  end;
  L(Format('%s: RectList.Count=%d  (仅视口内被绘制的元素)', [ATitle, rl.Count]));
  cat := '';
  for i := 0 to rl.Count - 1 do
  begin
    e := PIpHtmlRectListEntry(rl[i]);
    L(Format('  [%3d] %s sel=%d %s word="%s"',
      [i, ElemKindName(e^.Element^.ElementType),
       Ord(e^.Element^.IsSelected), RectStr(e^.Rect),
       Showable(e^.Element^.AnsiWord)]));
    if e^.Element^.ElementType = etWord then
      cat := cat + e^.Element^.AnsiWord;
  end;
  L('  拼接(RectList 流) = "' + Showable(cat) + '"');
end;

procedure DumpDocWords(P: TIpHtmlPanelCrack; const ATitle: string;
  APrintAll: Boolean);
var
  w: TStringArray;
  s: TSelFlags;
  i: Integer;
  cat, selcat: string;
  nsel: Integer;
begin
  if not P.DocWords(w, s) then
  begin
    L(ATitle + ': 块树词流为空 (枚举失败)');
    Exit;
  end;
  L(Format('%s: 块树词流 %d 个 word 元素（整篇，与视口无关）', [ATitle, Length(w)]));
  cat := '';
  selcat := '';
  nsel := 0;
  for i := 0 to High(w) do
  begin
    if APrintAll then
      L(Format('   w[%3d] sel=%d "%s"', [i, Ord(s[i]), Showable(w[i])]));
    cat := cat + w[i];
    if s[i] then
    begin
      Inc(nsel);
      selcat := selcat + w[i];
    end;
  end;
  L('  整篇拼接 = "' + Showable(cat) + '"');
  L(Format('  其中被选中 %d 个，拼接 = "%s"', [nsel, Showable(selcat)]));
end;

{ 第 K 个非空白词在 RectList 里的矩形 }
function NthRealWordRect(P: TIpHtmlPanelCrack; K: Integer; out R: TRect;
  out W: string): Boolean;
var
  rl: TFPList;
  i, n: Integer;
  e: PIpHtmlRectListEntry;
begin
  Result := False;
  R := Rect(0, 0, 0, 0);
  W := '';
  rl := P.Rects;
  if rl = nil then
    Exit;
  n := 0;
  for i := 0 to rl.Count - 1 do
  begin
    e := PIpHtmlRectListEntry(rl[i]);
    if (e^.Element^.ElementType = etWord) and (Trim(e^.Element^.AnsiWord) <> '') then
    begin
      if n = K then
      begin
        R := e^.Rect;
        W := e^.Element^.AnsiWord;
        Exit(True);
      end;
      Inc(n);
    end;
  end;
end;

function PanelSelText(P: TIpHtmlPanelCrack): string;
var
  d: TIpHtmlCrack;
begin
  Result := '';
  d := P.Doc;
  if d = nil then
    Exit;
  Result := TIpHtmlNodeCrack(TIpHtmlNode(Pointer(d.HtmlNode))).SelectedText;
end;

function SelectWordsDirect(P: TIpHtmlPanelCrack; K1, K2: Integer;
  out aPt, bPt: TPoint): Boolean;
var
  d: TIpHtmlCrack;
  R1, R2: TRect;
  w: string;
begin
  Result := False;
  d := P.Doc;
  if d = nil then
    Exit;
  if not NthRealWordRect(P, K1, R1, w) then
    Exit;
  if not NthRealWordRect(P, K2, R2, w) then
    Exit;
  { PtInRect 语义 [Left,Right) x [Top,Bottom)：用内部点 }
  aPt := Point(R1.Left + 1, (R1.Top + R1.Bottom) div 2);
  bPt := Point(R2.Right - 1, (R2.Top + R2.Bottom) div 2);
  d.ForceSelection(aPt, bPt);
  Result := True;
end;

{ ---------------------------------------------------------------- 探针主流程 }

procedure RunCase(P: TIpHtmlPanelCrack; const AName, AHtml: string;
  APrintAllWords: Boolean);
var
  d: TIpHtmlCrack;
  aPt, bPt, sa, sb, pc1, pc2, sc1, sc2: TPoint;
  txt: string;
  ip: TIpHtmlInternalPanel;
  R1, R2: TRect;
  w: string;
begin
  LBlank;
  L('==================================================================');
  L('CASE: ' + AName);
  L('  html = ' + AHtml);
  P.SetHtmlFromStr(AHtml);
  ForceLayout(P);
  d := P.Doc;
  if d = nil then
  begin
    L('  !!! Doc=nil，内部文档链没通');
    Exit;
  end;
  L(Format('  panel.HaveSelection(public) = %s', [BoolToStr(P.HaveSelection, True)]));
  DumpRects(P, '  rects');
  DumpDocWords(P, '  words', APrintAllWords);

  if not NthRealWordRect(P, 0, R1, w) then
  begin
    L('  视口里没有词，跳过选区测试');
    Exit;
  end;

  { --- 1) 程序化选区：页面坐标 --- }
  if SelectWordsDirect(P, 1, 2, aPt, bPt) then
  begin
    ForceLayout(P);
    sa := d.StartSelPt;
    sb := d.EndSelPt;
    txt := PanelSelText(P);
    L(Format('  [direct] SetSelection(page %d,%d -> %d,%d)', [aPt.X, aPt.Y, bPt.X, bPt.Y]));
    L(Format('    d.HaveSelection=%s  FStartSel=(%d,%d) FEndSel=(%d,%d)',
      [BoolToStr(d.HaveSel, True), sa.X, sa.Y, sb.X, sb.Y]));
    L('    选中文本(AppendSelection) = "' + Showable(txt) + '"  字节=' + IntToStr(Length(txt)));
    DumpDocWords(P, '    after-direct', False);
  end;

  { --- 2) 鼠标拖拽路径（真实用户路径） --- }
  ip := P.IntPanel;
  if (ip <> nil) and NthRealWordRect(P, 0, R1, w) and NthRealWordRect(P, 2, R2, w) then
  begin
    pc1 := Point(R1.Left + 1, (R1.Top + R1.Bottom) div 2);
    pc2 := Point(R2.Right - 1, (R2.Top + R2.Bottom) div 2);
    sc1 := d.PagePtToScreen(pc1);
    sc2 := d.PagePtToScreen(pc2);
    L(Format('  [mouse] page %d,%d -> client %d,%d ; page %d,%d -> client %d,%d',
      [pc1.X, pc1.Y, sc1.X, sc1.Y, pc2.X, pc2.Y, sc2.X, sc2.Y]));
    L(Format('  [mouse] ViewLeft=%d ViewTop=%d',
      [TIpHtmlIntPanelCrack(ip).ViewLeftValue, TIpHtmlIntPanelCrack(ip).ViewTopValue]));
    TIpHtmlIntPanelCrack(ip).DragSelect(sc1.X, sc1.Y, sc2.X, sc2.Y);
    ForceLayout(P);
    L(Format('  [mouse] ip.SelStart=(%d,%d) ip.SelEnd=(%d,%d) ip.HaveSelection=%s',
      [TIpHtmlIntPanelCrack(ip).SelStartPt.X, TIpHtmlIntPanelCrack(ip).SelStartPt.Y,
       TIpHtmlIntPanelCrack(ip).SelEndPt.X, TIpHtmlIntPanelCrack(ip).SelEndPt.Y,
       BoolToStr(TIpHtmlIntPanelCrack(ip).HasSel, True)]));
    L(Format('  [mouse] d.FStartSel=(%d,%d) d.FEndSel=(%d,%d)',
      [d.StartSelPt.X, d.StartSelPt.Y, d.EndSelPt.X, d.EndSelPt.Y]));
    L('  [mouse] 选中文本 = "' + Showable(PanelSelText(P)) + '"');
    DumpDocWords(P, '  [mouse] after', False);
  end;

  { --- 3) DeselectAll 之后 HaveSelection 的坑（源码 HaveSelection 只看 FEndSel） --- }
  P.DeselectAll;
  ForceLayout(P);
  L(Format('  [deselect] panel.HaveSelection=%s FStartSel=(%d,%d) FEndSel=(%d,%d)',
    [BoolToStr(P.HaveSelection, True), d.StartSelPt.X, d.StartSelPt.Y,
     d.EndSelPt.X, d.EndSelPt.Y]));
  DumpDocWords(P, '  [deselect] after', False);
end;

{ 追加检查 1：<style> 里的 class 选择器 IPRO 认不认（Extract/Cloze 标记要上色，
  标记是 <SPAN class=extract> / <SPAN class=cloze>，没有内联样式）。 }
procedure TestStyle(P: TIpHtmlPanelCrack);
var
  w: TStringArray;
  s: TSelFlags;
  d: TIpHtmlCrack;
  doc: TIpHtml;
  i: Integer;
  R1: TRect;
  W1: string;

  procedure Walk(Node: TIpHtmlNode);
  var
    k: Integer;
    q: TFPList;
    e: PIpHtmlElement;
    multi: TIpHtmlNodeMulti;
  begin
    if Node = nil then
      Exit;
    if Node is TIpHtmlNodeBlock then
    begin
      q := TBlockCrack(TIpHtmlNodeBlock(Node)).Queue;
      if q <> nil then
        for k := 0 to q.Count - 1 do
        begin
          e := PIpHtmlElement(q[k]);
          if (e^.ElementType = etWord) and (Trim(e^.AnsiWord) <> '') then
          begin
            if (e^.Props <> nil) then
              L(Format('   word "%-6s" FontColor=%s BgColor=%s rect=%s',
                [e^.AnsiWord, ColorToString(e^.Props.FontColor),
                 ColorToString(e^.Props.BgColor), RectStr(e^.WordRect2)]))
            else
              L(Format('   word "%-6s" Props=nil rect=%s',
                [e^.AnsiWord, RectStr(e^.WordRect2)]));
          end;
        end;
    end;
    if Node is TIpHtmlNodeMulti then
    begin
      multi := TIpHtmlNodeMulti(Node);
      for k := 0 to multi.ChildCount - 1 do
        Walk(multi.ChildNode[k]);
    end;
  end;

begin
  LBlank;
  L('==================================================================');
  L('CASE: <style> class selector support');
  P.SetHtmlFromStr('<html><head><style>' +
    '.zz { background-color:#ffff00; color:#0000ff }' +
    '</style></head><body><p>plain <span class="zz">marked</span> tail</p></body></html>');
  ForceLayout(P);
  d := P.Doc;
  if d = nil then
  begin
    L('  Doc=nil');
    Exit;
  end;
  doc := d;
  Walk(doc.HtmlNode);
  L('  期望 marked 的 BgColor=yellow(clYellow=$00ffff) FontColor=blue(clBlue)');

  LBlank;
  L('  --- inline style 变体 ---');
  P.SetHtmlFromStr('<html><body><p>p1 ' +
    '<span style="background-color:#ffff00;color:#0000ff">inline1</span> ' +
    '<span style="background:#00ff00">inline2</span> ' +
    '<span bgcolor="#ff00ff">inline3</span> ' +
    '<span style="color:red">inline4</span> t</p></body></html>');
  ForceLayout(P);
  d := P.Doc;
  if d <> nil then
    Walk(d.HtmlNode);
  { 顺带核对：块队列里的 WordRect2 和 RectList 里的 Rect 是不是同一套坐标 }
  if P.DocWords(w, s) then
    L(Format('  块树词流 %d 个', [Length(w)]));
  for i := 0 to 2 do
    if NthRealWordRect(P, i, R1, W1) then
      L(Format('  rectlist 第 %d 个词 "%s" rect=%s', [i, W1, RectStr(R1)]));
end;

var
  F: TForm;
  P: TIpHtmlPanelCrack;
  outFile: string;
  longHtml: string;
  i: Integer;
begin
  GLog := TStringList.Create;
  Application.Initialize;
  Application.Title := 'IPRO selection probe';
  outFile := ExtractFilePath(ParamStr(0)) + 'probe_sel.txt';

  F := TForm.CreateNew(nil);
  try
    F.Caption := 'probe';
    F.SetBounds(60, 60, 720, 300);   { 故意矮一点：长文档时视口 < 文档 }
    P := TIpHtmlPanelCrack.Create(F);
    P.Parent := F;
    P.Align := alClient;
    P.BorderStyle := bsNone;
    P.BgColor := clWhite;
    P.TextColor := clBlack;
    P.MarginWidth := 8;
    P.MarginHeight := 6;
    P.AllowTextSelect := True;
    P.DefaultTypeFace := 'Segoe UI';
    P.DefaultFontSize := 11;
    F.Show;
    Application.ProcessMessages;

    L('=== IPRO TIpHtmlPanel 选区探针 ===');
    L('IPRO 源：C:\lazarus\components\turbopower_ipro\iphtml.pas');
    L(Format('panel.MasterFrame<>nil = %s', [BoolToStr(P.Frame <> nil, True)]));
    L(Format('panel.IntPanel<>nil    = %s', [BoolToStr(P.IntPanel <> nil, True)]));

    RunCase(P, 'ascii 3 paragraphs',
      '<html><body><p>AAA first paragraph</p>' +
      '<p>BBB second paragraph</p>' +
      '<p>CCC third paragraph</p></body></html>', True);

    RunCase(P, 'chinese',
      '<html><body><p>第一段落 中文内容</p>' +
      '<p>第二段落 测试 用</p></body></html>', True);

    RunCase(P, 'entities + span',
      '<html><body><p>A &amp; B &lt;tag&gt; C</p>' +
      '<p>D <span style="color:#0000ff">E</span> F</p></body></html>', True);

    RunCase(P, 'crlf -> br',
      '<html><body><p>line one here<br>line two here<br>line three</p></body></html>', True);

    { 长文档：视口只有约 300px，验证 RectList 是窗口、块树词流是整篇 }
    longHtml := '<html><body>';
    for i := 1 to 40 do
      longHtml := longHtml + Format('<p>Para%d alpha%d beta%d gamma%d</p>', [i, i, i, i]);
    longHtml := longHtml + '</body></html>';
    RunCase(P, 'long 40 paragraphs (viewport window test)', longHtml, False);

    TestStyle(P);

    LBlank;
    L('=== done ===');
  finally
    GLog.SaveToFile(outFile);
    L('log -> ' + outFile);
    GLog.Free;
    F.Free;
  end;
end.
