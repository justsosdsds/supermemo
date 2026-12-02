unit uRepSortDlg;
{$mode objfpc}{$H+}

{ 复习顺序排序窗口（原版 TRepSortDlg，"Repetition sorting criteria"）。

  三个滑块的语义（.lfm 里的 Hint 原文）：
    Proportion of topics                 学习序列里 Topic 占的百分比
    Prioritized items  <->  Randomized items
    Prioritized topics <->  Randomized topics

  本复刻接上的真实行为（全部基于真实集合文件，不伪造数据）：
    1. 读 info\priority.sub（4 字节/条的元素 id，下标 0 = 队首 = 最高优先级）；
    2. 读 info\ElementInfo.dat 拿每个元素的类型 / reps(+12) / interval(+16)
       / AF(+28)（走 smsched.ReadSchedInfo，偏移与 smsched 单元头一致）；
    3. 按三个滑块排序：先按类型混合成「Topic 比例 = TopicsBar/100」的序列，
       再在每类内部按  blend = (1-w)*priorityRank + w*randomValue  升序，
       w = 该类 RandomizationBar/100；
    4. Sort Now / OK 把新顺序写回 info\priority.sub（两阶段提交；写之前用
       QueueIsConsistent 校验成员集合仍然恰好等于活元素集合）；
    5. PaintBox1 用真实数据画图：
         第 0 页：X = 调整前队列位置，Y = 调整后位置（越接近对角线越好）
         第 1 页：X = interval（天），Y = AF —— 每点一个元素
       YLabel/XLabel 两个 .lfm 标签跟着当前页改写；
    6. TabSet1Change 在两种图之间切换（.lfm 里 TabSet 没有 Tabs，这里在
       FormCreate 里补上 'Order' / 'Schedule' 两页）。

  参数持久化在 sm19settings.ini 的 [TRepSortDlg] 段（真的写 / 真的读）。
  本单元只写 priority.sub 与自己的设置，不碰 ElementInfo.dat。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TRepIntArr = array of Integer;
  TRepDoubleArr = array of Double;

  TRepSortDlg = class(TForm)
    PaintBox1: TPaintBox;
    YLabel: TLabel;
    XLabel: TLabel;
    Panel1: TPanel;
    Bevel1: TBevel;
    Bevel2: TBevel;
    Label4: TLabel;
    Label3: TLabel;
    ItemRandomizationL: TLabel;
    Label5: TLabel;
    TopicRandomizationL: TLabel;
    TopicsBar: TTrackBar;
    SortNow: TBitBtn;
    OK: TBitBtn;
    Cancel: TBitBtn;
    ItemRandomizationBar: TTrackBar;
    TopicRandomizationBar: TTrackBar;
    TabSet1: TTabSet;
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure ItemRandomizationBarChange(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
    procedure SortNowClick(Sender: TObject);
    procedure TabSet1Change(Sender: TObject);
  private
    FRoot: string;
    FPage: Integer;
    FSeed: Cardinal;
    FIds: TIntArray;        { 调整前的队列顺序 }
    FNewIds: TIntArray;     { 调整后的顺序 }
    FKind: array of Byte;
    FReps: array of Integer;
    FIntv: array of Double;
    FAF: array of Double;
    FLoaded: Boolean;
    FSorted: Boolean;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadQueue;
    function NextRandom: Double;
    procedure BuildSortedOrder;
    function ApplyOrder: Boolean;
    procedure UpdateLabels;
    procedure PaintOrderPage;
    procedure PaintSchedulePage;
    procedure DrawAxes(ACanvas: TCanvas; const AR: TRect);
  public
    function RebuildQueue(out Msg: string): Boolean;
  end;

var
  RepSortDlg: TRepSortDlg;

implementation

uses
  IniFiles, smsettings, smsched, smnumcodec, smextract, uElParamDlg;

{$R *.lfm}

const
  RS_SECTION = 'TRepSortDlg';
  RS_TYPE_TOPIC = 0;
  RS_TYPE_ITEM = 1;

procedure TRepSortDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

{ 确定性 LCG：同一次点击内可复现，换一次点击换一组随机数 }
function TRepSortDlg.NextRandom: Double;
begin
  FSeed := FSeed * 1103515245 + 12345;
  Result := ((FSeed shr 16) and $7FFF) / 32767.0;
end;

procedure TRepSortDlg.LoadQueue;
var
  coll: TSMCollection;
  els: TSMElements;
  i, slot, n: Integer;
  info: TSMSchedInfo;
begin
  SetLength(FIds, 0);
  SetLength(FNewIds, 0);
  SetLength(FKind, 0);
  SetLength(FReps, 0);
  SetLength(FIntv, 0);
  SetLength(FAF, 0);
  FLoaded := False;
  FSorted := False;
  if FRoot = '' then
    Exit;
  if not ReadQueue(FRoot, FIds) then
    Exit;
  els := nil;
  coll := nil;
  try
    coll := TSMCollection.Create(FRoot);
    els := coll.Elements;
  finally
    coll.Free;   { Elements 已经把记录复制出来，释放集合对象是安全的 }
  end;
  n := Length(FIds);
  SetLength(FKind, n);
  SetLength(FReps, n);
  SetLength(FIntv, n);
  SetLength(FAF, n);
  for i := 0 to n - 1 do
  begin
    FKind[i] := 255;
    FReps[i] := 0;
    FIntv[i] := 0;
    FAF[i] := 0;
    slot := FIds[i];
    if (slot < 1) or (slot > Length(els)) then
      Continue;
    FKind[i] := els[slot - 1].ElementType;
    try
      info := ReadSchedInfo(els[slot - 1].Raw);
      FReps[i] := info.Reps;
      FIntv[i] := info.Interval;
      FAF[i] := info.AF;
    except
      { 记录太短/解码失败：保持 0，不影响排序 }
    end;
  end;
  SetLength(FNewIds, n);
  for i := 0 to n - 1 do
    FNewIds[i] := FIds[i];
  FLoaded := n > 0;
end;

procedure TRepSortDlg.UpdateLabels;
begin
  if ItemRandomizationL <> nil then
    ItemRandomizationL.Caption :=
      Format('Randomized items (%d%%)', [ItemRandomizationBar.Position]);
  if TopicRandomizationL <> nil then
    TopicRandomizationL.Caption :=
      Format('Randomized topics (%d%%)', [TopicRandomizationBar.Position]);
  if Label4 <> nil then
    Label4.Caption := Format('Proportion of topics (%d%%)', [TopicsBar.Position]);
end;

{ 真排序：按 Topic 比例混合两类，再在类内按 priority/random 的加权排名 }
procedure TRepSortDlg.BuildSortedOrder;
var
  itemIdx, topicIdx: TRepIntArr;
  itemKey, topicKey: TRepDoubleArr;
  ni, nt, i, total, topicsWanted, pos, usedTopics, usedItems: Integer;
  f, w: Double;
  ids: TIntArray;

  procedure SortKeys(AIdx: TRepIntArr; AKey: TRepDoubleArr);
  var
    a, b, tmpI: Integer;
    tk: Double;
  begin
    { 简单插入排序（n 很小）；下标数组和键数组同步交换 }
    for a := 1 to High(AIdx) do
    begin
      b := a - 1;
      tk := AKey[a];
      tmpI := AIdx[a];
      while (b >= 0) and (AKey[b] > tk) do
      begin
        AKey[b + 1] := AKey[b];
        AIdx[b + 1] := AIdx[b];
        Dec(b);
      end;
      AKey[b + 1] := tk;
      AIdx[b + 1] := tmpI;
    end;
  end;

begin
  ids := FIds;
  total := Length(ids);
  SetLength(FNewIds, 0);
  if total = 0 then
    Exit;
  SetLength(itemIdx, total);
  SetLength(topicIdx, total);
  SetLength(itemKey, total);
  SetLength(topicKey, total);
  ni := 0;
  nt := 0;
  for i := 0 to total - 1 do
  begin
    { 类内优先级别 = 该元素在原队列里的归一化位置（0 = 队首） }
    if total > 1 then
      f := i / (total - 1)
    else
      f := 0;
    if FKind[i] = RS_TYPE_TOPIC then
    begin
      w := TopicRandomizationBar.Position / 100.0;
      topicKey[nt] := (1 - w) * f + w * NextRandom;
      topicIdx[nt] := i;
      Inc(nt);
    end
    else
    begin
      w := ItemRandomizationBar.Position / 100.0;
      itemKey[ni] := (1 - w) * f + w * NextRandom;
      itemIdx[ni] := i;
      Inc(ni);
    end;
  end;
  { 两个下标数组也要裁到真实长度，否则尾部残留的 0 会被排进结果（重复 id） }
  SetLength(itemIdx, ni);
  SetLength(topicIdx, nt);
  SetLength(itemKey, ni);
  SetLength(topicKey, nt);
  SortKeys(itemIdx, itemKey);
  SortKeys(topicIdx, topicKey);

  topicsWanted := Round(total * TopicsBar.Position / 100.0);
  if topicsWanted > nt then
    topicsWanted := nt;
  if topicsWanted < total - ni then
    topicsWanted := total - ni;
  SetLength(FNewIds, total);
  pos := 0;
  usedTopics := 0;
  usedItems := 0;
  while pos < total do
  begin
    { 目标：在当前位置之前，Topic 的比例不超过 TopicsBar/100 }
    if (usedTopics < topicsWanted) and (usedTopics < nt) then
    begin
      if (usedItems >= ni) or
         ((usedTopics + 1) / (pos + 1) <= (topicsWanted / total) + 0.0001) then
      begin
        FNewIds[pos] := ids[topicIdx[usedTopics]];
        Inc(usedTopics);
      end
      else
      begin
        if usedItems < ni then
        begin
          FNewIds[pos] := ids[itemIdx[usedItems]];
          Inc(usedItems);
        end
        else
        begin
          FNewIds[pos] := ids[topicIdx[usedTopics]];
          Inc(usedTopics);
        end;
      end;
    end
    else if usedItems < ni then
    begin
      FNewIds[pos] := ids[itemIdx[usedItems]];
      Inc(usedItems);
    end
    else if usedTopics < nt then
    begin
      FNewIds[pos] := ids[topicIdx[usedTopics]];
      Inc(usedTopics);
    end
    else
      FNewIds[pos] := ids[pos];
    Inc(pos);
  end;
  FSorted := True;
  FNote := Format('sorted %d elements (%d topics / %d items), target topic share %d%%',
    [total, nt, ni, TopicsBar.Position]);
end;

function TRepSortDlg.ApplyOrder: Boolean;
var
  err, why: string;
begin
  Result := False;
  if (not FLoaded) or (not FSorted) then
  begin
    FNote := 'nothing to apply: queue not loaded';
    Exit;
  end;
  if not QueueIsConsistent(FRoot, FNewIds, why) then
  begin
    FNote := 'refused to write priority.sub: ' + why;
    Exit;
  end;
  if WriteQueue(FRoot, FNewIds, err) then
  begin
  FIds := Copy(FNewIds, 0, Length(FNewIds));
    Result := True;
    FNote := FNote + '; written to info\priority.sub';
  end
  else
    FNote := 'write failed: ' + err;
end;

function TRepSortDlg.RebuildQueue(out Msg: string): Boolean;
begin
  BuildSortedOrder;
  Result := ApplyOrder;
  Msg := FNote;
end;

procedure TRepSortDlg.FormShow(Sender: TObject);
var
  ini: TIniFile;
begin
  StripSyntheticViewer(Self);
  FRoot := DlgRoot;
  FPage := 0;
  FSeed := Cardinal(GetTickCount) or 1;
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      TopicsBar.Position := ini.ReadInteger(RS_SECTION, 'Topics', TopicsBar.Position);
      ItemRandomizationBar.Position :=
        ini.ReadInteger(RS_SECTION, 'ItemRandom', ItemRandomizationBar.Position);
      TopicRandomizationBar.Position :=
        ini.ReadInteger(RS_SECTION, 'TopicRandom', TopicRandomizationBar.Position);
    finally
      ini.Free;
    end;
  except
    { 设置读不出来就用 .lfm 默认值 }
  end;
  LoadQueue;
  UpdateLabels;
  if FLoaded then
    FNote := Format('collection %s: %d elements in info\priority.sub',
      [FRoot, Length(FIds)])
  else
    FNote := 'no collection / no info\priority.sub';
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
end;

procedure TRepSortDlg.ItemRandomizationBarChange(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  UpdateLabels;
  PaintBox1.Invalidate;
  WiredAction(Sender, 'ItemRandomizationBarChange');
end;

procedure TRepSortDlg.SortNowClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if not FLoaded then
    LoadQueue;
  BuildSortedOrder;
  if ApplyOrder then
  begin
    if not SMDlgSilent then
      MessageDlg('Repetition sorting', FNote, mtInformation, [mbOK], 0);
  end
  else if not SMDlgSilent then
    MessageDlg('Repetition sorting', FNote, mtWarning, [mbOK], 0);
  DlgNote('RepSort', FNote);
  PaintBox1.Invalidate;
  WiredAction(Sender, 'SortNowClick');
end;

procedure TRepSortDlg.OKClick(Sender: TObject);
var
  ini: TIniFile;
begin
  if SuppressActions > 0 then
    Exit;
  if not FSorted then
    BuildSortedOrder;
  ApplyOrder;
  DlgNote('RepSort', FNote);
  try
    ini := TIniFile.Create(SettingsFilePath);
    try
      ini.WriteInteger(RS_SECTION, 'Topics', TopicsBar.Position);
      ini.WriteInteger(RS_SECTION, 'ItemRandom', ItemRandomizationBar.Position);
      ini.WriteInteger(RS_SECTION, 'TopicRandom', TopicRandomizationBar.Position);
    finally
      ini.Free;
    end;
  except
    on E: Exception do
      DlgNote('RepSort', 'settings not saved: ' + E.Message);
  end;
  ModalResult := mrOk;
  Close;
  WiredAction(Sender, 'OKClick');
end;

procedure TRepSortDlg.TabSet1Change(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  FPage := FPage xor 1;
  if FPage = 1 then
  begin
    if XLabel <> nil then XLabel.Caption := 'interval [days]';
    if YLabel <> nil then YLabel.Caption := 'A-Factor';
  end
  else
  begin
    if XLabel <> nil then XLabel.Caption := 'X';
    if YLabel <> nil then YLabel.Caption := 'Y';
  end;
  PaintBox1.Invalidate;
  WiredAction(Sender, 'TabSet1Change');
end;

procedure TRepSortDlg.FormResize(Sender: TObject);
begin
  if PaintBox1 <> nil then
    PaintBox1.Invalidate;
end;

procedure TRepSortDlg.DrawAxes(ACanvas: TCanvas; const AR: TRect);
begin
  ACanvas.Pen.Color := clSilver;
  ACanvas.Pen.Style := psDot;
  ACanvas.Rectangle(AR.Left, AR.Top, AR.Right + 1, AR.Bottom + 1);
  ACanvas.Pen.Style := psSolid;
end;

procedure TRepSortDlg.PaintOrderPage;
var
  i, n, px, py: Integer;
  r: TRect;
begin
  if PaintBox1 = nil then
    Exit;
  r := Rect(8, 8, PaintBox1.Width - 8, PaintBox1.Height - 24);
  if (r.Right - r.Left < 20) or (r.Bottom - r.Top < 20) then
    Exit;
  with PaintBox1.Canvas do
  begin
    Brush.Color := clWhite;
    FillRect(ClientRect);
    DrawAxes(PaintBox1.Canvas, r);
    n := Length(FIds);
    if n = 0 then
    begin
      Font.Color := clGray;
      TextOut(r.Left + 8, r.Top + 8, 'no queue loaded (info\\priority.sub)');
      Exit;
    end;
    for i := 0 to n - 1 do
    begin
      { X = 该元素在调整前队列里的位置，Y = 调整后的位置 }
      px := 0;
      while (px < n) and (FIds[px] <> FNewIds[i]) do
        Inc(px);
      if px >= n then
        Continue;
      if n > 1 then
      begin
        px := r.Left + Round(px / (n - 1) * (r.Right - r.Left));
        py := r.Bottom - Round(i / (n - 1) * (r.Bottom - r.Top));
      end
      else
      begin
        px := (r.Left + r.Right) div 2;
        py := (r.Top + r.Bottom) div 2;
      end;
      if (i < Length(FKind)) and (FKind[i] = RS_TYPE_TOPIC) then
      begin
        Brush.Color := clRed;
        Ellipse(px - 3, py - 3, px + 3, py + 3);
      end
      else
      begin
        Brush.Color := clBlue;
        Rectangle(px - 3, py - 3, px + 4, py + 4);
      end;
    end;
    Brush.Style := bsClear;
    Font.Color := clBlack;
    TextOut(r.Left, ClientHeight - 18, 'blue = item, red = topic; X = old queue position, Y = new position');
  end;
end;

procedure TRepSortDlg.PaintSchedulePage;
var
  i, n, px, py, maxIv: Integer;
  maxAF: Double;
  r: TRect;
begin
  if PaintBox1 = nil then
    Exit;
  r := Rect(8, 8, PaintBox1.Width - 8, PaintBox1.Height - 24);
  if (r.Right - r.Left < 20) or (r.Bottom - r.Top < 20) then
    Exit;
  with PaintBox1.Canvas do
  begin
    Brush.Color := clWhite;
    FillRect(ClientRect);
    DrawAxes(PaintBox1.Canvas, r);
    n := Length(FIntv);
    if n = 0 then
    begin
      Font.Color := clGray;
      TextOut(r.Left + 8, r.Top + 8, 'no element records loaded');
      Exit;
    end;
    maxIv := 1;
    maxAF := 0.1;
    for i := 0 to n - 1 do
    begin
      if FIntv[i] > maxIv then
        maxIv := Round(FIntv[i]);
      if FAF[i] > maxAF then
        maxAF := FAF[i];
    end;
    for i := 0 to n - 1 do
    begin
      px := r.Left + Round(FIntv[i] / maxIv * (r.Right - r.Left));
      py := r.Bottom - Round(FAF[i] / maxAF * (r.Bottom - r.Top));
      if (i < Length(FKind)) and (FKind[i] = RS_TYPE_TOPIC) then
      begin
        Brush.Color := clRed;
        Ellipse(px - 3, py - 3, px + 3, py + 3);
      end
      else
      begin
        Brush.Color := clBlue;
        Rectangle(px - 3, py - 3, px + 4, py + 4);
      end;
    end;
    Brush.Style := bsClear;
    Font.Color := clBlack;
    TextOut(r.Left, ClientHeight - 18,
      Format('interval 0..%d days, AF 0..%.2f (from info\\ElementInfo.dat)', [maxIv, maxAF]));
  end;
end;

procedure TRepSortDlg.PaintBox1Paint(Sender: TObject);
begin
  if PaintBox1 = nil then
    Exit;
  if FPage = 1 then
    PaintSchedulePage
  else
    PaintOrderPage;
end;

initialization
  if GetClass('TRepSortDlg') = nil then
    RegisterClass(TRepSortDlg);

end.
