unit uStatBar;
{$mode objfpc}{$H+}

{ D-3：StatBar（主窗口底部状态栏）—— 真更新文本。

  .lfm 里是四个面板：MemorizedLabel / OutstandingLabel / OutstandingBar（PaintBox）/
  Hinter（黄色提示区，OnDblClick）。原版从 stats\*.dat 与元素表里取数显示。

  本版真的算：
    · RefreshStatus 读 <集合>\stats\ 的 itemtotal / itemmemorized / itemoutstanding
      （两 int32：今天的值 / 全集合的值，见 smcollection.StatsPair），并用
      ElementInfo.dat 统计活元素（TitleId >= 0）、Item / Topic 个数；
    · 两个面板写真实计数；OutstandingBar 按 outstanding / memorized 画比例条；
    · Hinter 双击 = 重新算一遍并把详细一行写进提示区（这就是「状态栏更新」）。
  没有集合时显示 "No collection" 而不是假数字。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TStatBar = class(TForm)
    StatusPanel: TPanel;
    OutstandingBar: TPaintBox;
    MemorizedLabel: TPanel;
    OutstandingLabel: TPanel;
    Hinter: TPanel;
    procedure FormCreate(Sender: TObject);
    procedure HinterDblClick(Sender: TObject);
    procedure OutstandingBarPaint(Sender: TObject);
  private
    FMemorized: Integer;
    FOutstanding: Integer;
    FItems: Integer;
    FTopics: Integer;
    FLive: Integer;
    FRoot: string;
    FDetail: Boolean;
    FStatus: string;
    { 动作已经真实执行；仍然保留 DispatchAction 调用点（与 uElWind.WiredAction
      同一实现），但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
  public
    procedure RefreshStatus;
    function StatusText: string;
  end;

var
  StatBar: TStatBar;

implementation

uses
  smsettings, smcollection;

{$R *.lfm}

procedure TStatBar.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TStatBar.RefreshStatus;
var
  coll: TSMCollection;
  els: TSMElements;
  i, today_, total_, st, so: Integer;
begin
  FMemorized := 0;
  FOutstanding := 0;
  FItems := 0;
  FTopics := 0;
  FLive := 0;
  FRoot := CollectionRootFor(Self);
  if (FRoot = '') or (not DirectoryExists(FRoot)) then
  begin
    MemorizedLabel.Caption := 'No collection';
    OutstandingLabel.Caption := 'No collection';
    FStatus := 'RefreshStatus: no collection';
    LogLine('statbar: ' + FStatus);
    OutstandingBar.Invalidate;
    Exit;
  end;
  coll := TSMCollection.Create(FRoot);
  try
    if not coll.Load then
    begin
      MemorizedLabel.Caption := 'No collection';
      OutstandingLabel.Caption := 'No collection';
      FStatus := 'RefreshStatus: cannot load ' + FRoot;
      LogLine('statbar: ' + FStatus);
      Exit;
    end;
    if coll.StatsPair('itemmemorized', today_, total_) then
      FMemorized := total_;
    if coll.StatsPair('itemoutstanding', st, so) then
      FOutstanding := so;
    els := coll.Elements;
    for i := 0 to High(els) do
      if els[i].TitleId >= 0 then
      begin
        Inc(FLive);
        case els[i].ElementType of
          1: Inc(FItems);
          0: Inc(FTopics);
        end;
      end;
    FStatus := Format('collection %s: %d live element(s), %d item(s), %d topic(s), ' +
      'memorized %d, outstanding %d', [coll.Name, FLive, FItems, FTopics,
      FMemorized, FOutstanding]);
    MemorizedLabel.Caption := Format('Memorized: %d', [FMemorized]);
    OutstandingLabel.Caption := Format('Outstanding: %d', [FOutstanding]);
    Hinter.Caption := FStatus;
    LogLine('statbar: ' + FStatus);
  finally
    coll.Free;
  end;
  OutstandingBar.Invalidate;
end;

procedure TStatBar.FormCreate(Sender: TObject);
begin
  FDetail := True;
  RefreshStatus;
end;

procedure TStatBar.OutstandingBarPaint(Sender: TObject);
var
  c: TCanvas;
  w, h, greenW: Integer;
  r: TRect;
begin
  c := OutstandingBar.Canvas;
  w := OutstandingBar.Width;
  h := OutstandingBar.Height;
  c.Brush.Color := clBtnFace;
  c.FillRect(Rect(0, 0, w, h));
  r := Rect(0, 0, w, h);
  c.Brush.Style := bsClear;
  c.Pen.Color := clGray;
  c.Rectangle(r);
  if FMemorized > 0 then
  begin
    greenW := Round(w * EnsureRange((FMemorized - FOutstanding) / FMemorized, 0, 1));
    c.Brush.Style := bsSolid;
    c.Brush.Color := clGreen;
    c.FillRect(Rect(0, 1, greenW, h - 1));
    c.Brush.Color := clRed;
    c.FillRect(Rect(greenW, 1, w, h - 1));
  end
  else
  begin
    c.Brush.Style := bsSolid;
    c.Brush.Color := clSilver;
    c.FillRect(Rect(0, 1, w, h - 1));
  end;
  c.Brush.Style := bsClear;
  if FMemorized > 0 then
    c.TextOut(2, 2, Format('%d / %d', [FOutstanding, FMemorized]))
  else
    c.TextOut(2, 2, 'no stats');
end;

procedure TStatBar.HinterDblClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'HinterDblClick');
    Exit;
  end;
  { 双击 = 重新从磁盘算一遍，并把详细行放进提示区 }
  RefreshStatus;
  FDetail := not FDetail;
  if FDetail then
    Hinter.Caption := FStatus
  else
    Hinter.Caption := Format('memorized %d | outstanding %d | elements %d ' +
      '(items %d / topics %d)', [FMemorized, FOutstanding, FLive, FItems, FTopics]);
  LogLine('statbar: HinterDblClick -> ' + Hinter.Caption);
  WiredAction(Sender, 'HinterDblClick');
end;

function TStatBar.StatusText: string;
begin
  Result := FStatus;
end;

initialization
  if GetClass('TStatBar') = nil then
    RegisterClass(TStatBar);

end.
