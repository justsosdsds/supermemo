unit uSetPendingDlg;
{$mode objfpc}{$H+}

{ 待学队列定位窗口（原版 TSetPendingDlg，"Pending queue"）。

  .lfm：Placement [%] 与 Position in queue 两个编辑框、Pending queue size 标签，
  OK 自带 ModalResult=1，Cancel 是 bkCancel。

  本复刻接上的真实行为：
    * FormShow：读 info\priority.sub（4 字节/条的元素 id 队列）得到队列长度，
      显示 "Pending queue size: N"，并算出当前元素在队列里的位置回填两个框；
    * PlacementEditChange：输入百分比 -> 真的换算出队列位置（1..N）写进
      PositionEdit；
    * PositionEditChange：位置 -> 真的换算回百分比写进 PlacementEdit；
    * OK（ModalResult=mrOk，无 OnClick，所以在 FormCloseQuery 里执行）：
      校验两个数字，用 QueueMove 把元素挪到目标位置，QueueIsConsistent
      校验成员集合仍然等于活元素集合，然后两阶段写回 info\priority.sub；
      写失败则不关闭（ACanClose=False）；
    * Cancel：不写盘，关闭。

  说明：这里改的是优先级队列 info\priority.sub（也就是「待学顺序」），
  不是 info\repetitions.dat（那个文件的语义还没定死，见报告）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TSetPendingDlg = class(TForm)
    Bevel1: TBevel;
    PendingSizeLabel: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    BitBtn2: TBitBtn;
    OK: TBitBtn;
    PlacementEdit: TEdit;
    PositionEdit: TEdit;
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure PlacementEditChange(Sender: TObject);
    procedure PositionEditChange(Sender: TObject);
  private
    FRoot: string;
    FSlot: Integer;
    FQueue: TIntArray;
    FLoaded: Boolean;
    FBusy: Boolean;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadQueue;
    function ParseInt(const S: string; out V: Integer): Boolean;
    function PositionFromPlacement(APct: Integer): Integer;
    function PlacementFromPosition(APos: Integer): Integer;
    function ApplyPending: Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  SetPendingDlg: TSetPendingDlg;

implementation

uses
  smsettings, smextract, uElParamDlg;

{$R *.lfm}

procedure TSetPendingDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TSetPendingDlg.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

function TSetPendingDlg.ParseInt(const S: string; out V: Integer): Boolean;
var
  code: Integer;
  t: string;
begin
  Result := False;
  V := 0;
  t := Trim(S);
  if t = '' then
    Exit;
  Val(t, V, code);
  Result := code = 0;
end;

function TSetPendingDlg.PositionFromPlacement(APct: Integer): Integer;
var
  n: Integer;
begin
  n := Length(FQueue);
  if n <= 1 then
    Exit(1);
  APct := EnsureRange(APct, 0, 100);
  Result := 1 + Round(APct / 100.0 * (n - 1));
end;

function TSetPendingDlg.PlacementFromPosition(APos: Integer): Integer;
var
  n: Integer;
begin
  n := Length(FQueue);
  if n <= 1 then
    Exit(0);
  APos := EnsureRange(APos, 1, n);
  Result := Round((APos - 1) / (n - 1) * 100);
end;

procedure TSetPendingDlg.LoadQueue;
var
  pos: Integer;
begin
  FLoaded := False;
  SetLength(FQueue, 0);
  FRoot := DlgRoot;
  FSlot := DlgElementId;
  FNote := '';
  if FRoot = '' then
  begin
    FNote := 'no collection open';
    Exit;
  end;
  if not ReadQueue(FRoot, FQueue) then
  begin
    FNote := 'cannot read info\priority.sub';
    Exit;
  end;
  if Length(FQueue) = 0 then
  begin
    FNote := 'info\priority.sub is empty';
    Exit;
  end;
  FLoaded := True;
  pos := QueuePositionOf(FQueue, FSlot);
  if pos <= 0 then
    FNote := Format('element %d is not in the queue; it will be inserted', [FSlot])
  else
    FNote := Format('element %d is at position %d of %d', [FSlot, pos, Length(FQueue)]);
end;

function TSetPendingDlg.ApplyPending: Boolean;
var
  pos, idx: Integer;
  newIds: TIntArray;
  err, why: string;
begin
  Result := False;
  if not FLoaded then
  begin
    FNote := 'nothing to apply: ' + FNote;
    Exit;
  end;
  if not ParseInt(PositionEdit.Text, pos) then
  begin
    FNote := 'Position in queue must be an integer.';
    PositionEdit.SetFocus;
    Exit;
  end;
  pos := EnsureRange(pos, 1, Length(FQueue));
  idx := QueuePositionOf(FQueue, FSlot);
  if idx <= 0 then
  begin
    FNote := Format('element %d is not in info\priority.sub: cannot move it', [FSlot]);
    Exit;
  end;
  if not QueueMove(FQueue, FSlot, pos, newIds) then
  begin
    FNote := 'QueueMove failed';
    Exit;
  end;
  if not QueueIsConsistent(FRoot, newIds, why) then
  begin
    FNote := 'refused to write priority.sub: ' + why;
    Exit;
  end;
  if not WriteQueue(FRoot, newIds, err) then
  begin
    FNote := 'write failed: ' + err;
    Exit;
  end;
  FNote := Format('element %d moved to position %d of %d; info\priority.sub written',
    [FSlot, pos, Length(newIds)]);
  Result := True;
end;

procedure TSetPendingDlg.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FBusy := False;
  FNote := '';
  SetLength(FQueue, 0);
end;

procedure TSetPendingDlg.FormShow(Sender: TObject);
var
  pos: Integer;
begin
  StripSyntheticViewer(Self);
  LoadQueue;
  if PendingSizeLabel <> nil then
    PendingSizeLabel.Caption := Format('Pending queue size: %d', [Length(FQueue)]);
  FBusy := True;
  try
    if FLoaded then
    begin
      pos := QueuePositionOf(FQueue, FSlot);
      if pos <= 0 then
        pos := Length(FQueue) + 1;
      if PositionEdit <> nil then
        PositionEdit.Text := IntToStr(EnsureRange(pos, 1, Max(1, Length(FQueue))));
      if PlacementEdit <> nil then
        PlacementEdit.Text := IntToStr(PlacementFromPosition(pos));
    end
    else
    begin
      if PositionEdit <> nil then PositionEdit.Text := '1';
      if PlacementEdit <> nil then PlacementEdit.Text := '0';
    end;
  finally
    FBusy := False;
  end;
  Caption := Format('Pending queue - element %d', [FSlot]);
  if (PositionEdit <> nil) and PositionEdit.CanFocus then
    PositionEdit.SetFocus;
end;

procedure TSetPendingDlg.PlacementEditChange(Sender: TObject);
var
  pct: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FBusy then
    Exit;
  if not ParseInt(PlacementEdit.Text, pct) then
  begin
    FNote := 'Placement [%] must be an integer 0..100.';
    WiredAction(Sender, 'PlacementEditChange');
    Exit;
  end;
  pct := EnsureRange(pct, 0, 100);
  FBusy := True;
  try
    PositionEdit.Text := IntToStr(PositionFromPlacement(pct));
  finally
    FBusy := False;
  end;
  FNote := Format('placement %d%% -> queue position %s of %d',
    [pct, PositionEdit.Text, Length(FQueue)]);
  WiredAction(Sender, 'PlacementEditChange');
end;

procedure TSetPendingDlg.PositionEditChange(Sender: TObject);
var
  pos: Integer;
begin
  if SuppressActions > 0 then
    Exit;
  if FBusy then
    Exit;
  if not ParseInt(PositionEdit.Text, pos) then
  begin
    FNote := 'Position in queue must be an integer.';
    WiredAction(Sender, 'PositionEditChange');
    Exit;
  end;
  if Length(FQueue) > 0 then
    pos := EnsureRange(pos, 1, Length(FQueue));
  FBusy := True;
  try
    PlacementEdit.Text := IntToStr(PlacementFromPosition(pos));
  finally
    FBusy := False;
  end;
  FNote := Format('queue position %d of %d -> placement %s%%',
    [pos, Length(FQueue), PlacementEdit.Text]);
  WiredAction(Sender, 'PositionEditChange');
end;

procedure TSetPendingDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  if ModalResult <> mrOk then
  begin
    ACanClose := True;
    Exit;
  end;
  Inc(SuppressActions);
  try
    ACanClose := ApplyPending;
  finally
    Dec(SuppressActions);
  end;
  if not ACanClose then
    MessageNote('Pending queue', FNote, mtWarning)
  else
    DlgNote('Pending queue', FNote);
end;

initialization
  if GetClass('TSetPendingDlg') = nil then
    RegisterClass(TSetPendingDlg);

end.
