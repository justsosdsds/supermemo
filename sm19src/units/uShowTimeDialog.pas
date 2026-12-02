unit uShowTimeDialog;
{$mode objfpc}{$H+}

{ 组件显示条件窗口（原版 TShowTimeDialog，"Display At"）。

  .lfm 的六个复选框：At editing / At dragging / At browsing / On question /
  On answer / After grading —— 这正是组件头 +11 的 displayAt 位域（smcompon
  的 TSMComponent.DisplayAt，见 units\smcompon.pas 的组件头偏移表）。

  本复刻接上的真实行为（真的改 info\compon.dat）：
    * FormShow：读当前元素（DlgElementId）的组件组（ElementInfo +6 = componPos），
      smcompon.ParseGroup 取第 1 个组件的 displayAt 字节，把位 0..5 映射到
      六个复选框；Caption 里写出元素号 / 组件类型 / 原字节值；
    * Clear：六个复选框全部取消（Hint 原文：clear all checkboxes -> 组件不可见）；
    * OK：把六个复选框折算回 displayAt 字节，**只写组件的 +11 一个字节**，
      两阶段写回 info\compon.dat，然后 mrOk 关闭；
    * Cancel：不写盘。

  说明：位顺序（bit0=At editing … bit5=After grading）是按 .lfm 控件顺序
  重建的口径，原版这 6 个位的具体次序还没有逐位实测；写入后重新读回来
  做一次往返校验（同一个字节写进去再读出来必须相同）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection, smcompon;

type
  TShowTimeDialog = class(TForm)
    Bevel1: TBevel;
    AtEditing: TCheckBox;
    AtDragging: TCheckBox;
    AtBrowsing: TCheckBox;
    QuestionBox: TCheckBox;
    AnswerBox: TCheckBox;
    PostGradeBox: TCheckBox;
    OK: TBitBtn;
    Cancel: TBitBtn;
    Clear: TBitBtn;
    procedure ClearClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure OKClick(Sender: TObject);
  private
    FRoot: string;
    FSlot: Integer;
    FComponPos: Integer;
    FCompon: TBytes;
    FGroup: TSMComponentGroup;
    FCompOffset: Integer;
    FHighBits: Byte;      { displayAt 的高 2 位：位序未实测，原样保留 }
    FLoaded: Boolean;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function LoadDisplayAt: Boolean;
    function DisplayByte: Byte;
    procedure SetCheckboxes(AValue: Byte);
    function ApplyDisplayAt: Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  ShowTimeDialog: TShowTimeDialog;

implementation

uses
  smsettings, smextract, uElParamDlg;

{$R *.lfm}

procedure TShowTimeDialog.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TShowTimeDialog.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

procedure TShowTimeDialog.SetCheckboxes(AValue: Byte);
begin
  AtEditing.Checked := (AValue and $01) <> 0;
  AtDragging.Checked := (AValue and $02) <> 0;
  AtBrowsing.Checked := (AValue and $04) <> 0;
  QuestionBox.Checked := (AValue and $08) <> 0;
  AnswerBox.Checked := (AValue and $10) <> 0;
  PostGradeBox.Checked := (AValue and $20) <> 0;
end;

function TShowTimeDialog.DisplayByte: Byte;
begin
  Result := 0;
  if AtEditing.Checked then Result := Result or $01;
  if AtDragging.Checked then Result := Result or $02;
  if AtBrowsing.Checked then Result := Result or $04;
  if QuestionBox.Checked then Result := Result or $08;
  if AnswerBox.Checked then Result := Result or $10;
  if PostGradeBox.Checked then Result := Result or $20;
end;

function TShowTimeDialog.LoadDisplayAt: Boolean;
var
  rec: TBytes;
  err, path: string;
begin
  Result := False;
  FLoaded := False;
  FNote := '';
  FRoot := DlgRoot;
  FSlot := DlgElementId;
  if FRoot = '' then
  begin
    FNote := 'no collection open';
    Exit;
  end;
  if not ReadElementRec(FRoot, FSlot, rec, err) then
  begin
    FNote := err;
    Exit;
  end;
  FComponPos := GetI32(rec, EP_COMPONPOS);
  if FComponPos < 0 then
  begin
    FNote := Format('element %d has no components', [FSlot]);
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim + 'compon.dat';
  if not ReadWholeFile(path, FCompon) then
  begin
    FNote := 'cannot read ' + path;
    Exit;
  end;
  if not ParseGroup(FCompon, FComponPos, FGroup) then
  begin
    FNote := Format('componPos %d is not a component group', [FComponPos]);
    Exit;
  end;
  if FGroup.Count = 0 then
  begin
    FNote := 'the component group is empty';
    Exit;
  end;
  { 第 1 个组件的起始偏移 = 组头 11 字节 + skip 参数块 }
  FCompOffset := FComponPos + 11 + FGroup.Skip;
  if FCompOffset + 11 >= Length(FCompon) then
  begin
    FNote := 'component area truncated';
    Exit;
  end;
  FHighBits := FGroup.Components[0].DisplayAt and $C0;
  SetCheckboxes(FGroup.Components[0].DisplayAt);
  FLoaded := True;
  FNote := Format('element %d, component 1 (%s), displayAt = 0x%.2x',
    [FSlot, FGroup.Components[0].TypeName, FGroup.Components[0].DisplayAt]);
  Result := True;
end;

function TShowTimeDialog.ApplyDisplayAt: Boolean;
var
  value: Byte;
  outData: TBytes;
  err, path, recheck: string;
  rec: TBytes;
  g: TSMComponentGroup;
begin
  Result := False;
  if not FLoaded then
  begin
    FNote := 'nothing to write: ' + FNote;
    Exit;
  end;
  { 低 6 位 = 六个显示条件；高 2 位语义未实测，按读到的原值写回 }
  value := DisplayByte or FHighBits;
  SetLength(outData, Length(FCompon));
  Move(FCompon[0], outData[0], Length(FCompon));
  if FCompOffset + 11 >= Length(outData) then
  begin
    FNote := 'component offset out of range';
    Exit;
  end;
  outData[FCompOffset + 11] := value;
  path := IncludeTrailingPathDelimiter(FRoot) + 'info' + PathDelim + 'compon.dat';
  if not CommitOneFile(path, outData, err) then
  begin
    FNote := 'write failed: ' + err;
    Exit;
  end;
  { 往返校验：重新读文件、再解析一次，displayAt 必须等于刚写的值 }
  if not ReadWholeFile(path, rec) then
  begin
    FNote := 'written but cannot re-read ' + path;
    Exit;
  end;
  if not ParseGroup(rec, FComponPos, g) then
  begin
    FNote := 'written but re-parse failed';
    Exit;
  end;
  if g.Components[0].DisplayAt <> value then
  begin
    FNote := Format('round-trip mismatch: wrote 0x%.2x, read 0x%.2x',
      [value, g.Components[0].DisplayAt]);
    Exit;
  end;
  recheck := Format('displayAt of element %d component 1 set to 0x%.2x (round-trip OK)',
    [FSlot, value]);
  FNote := recheck;
  Result := True;
end;

procedure TShowTimeDialog.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FNote := '';
  FCompon := nil;
  FCompOffset := 0;
  FHighBits := 0;
end;

procedure TShowTimeDialog.FormShow(Sender: TObject);
begin
  StripSyntheticViewer(Self);
  LoadDisplayAt;
  if FLoaded then
    Caption := Format('Display At - element %d', [FSlot])
  else
    Caption := 'Display At';
  if (AtEditing <> nil) and AtEditing.CanFocus then
    AtEditing.SetFocus;
end;

procedure TShowTimeDialog.ClearClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Inc(SuppressActions);
  try
    SetCheckboxes(0);
  finally
    Dec(SuppressActions);
  end;
  FNote := 'all display conditions cleared (component will be invisible after OK)';
  WiredAction(Sender, 'ClearClick');
end;

procedure TShowTimeDialog.OKClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  if ApplyDisplayAt then
  begin
    MessageNote('Display At', FNote, mtInformation);
    ModalResult := mrOk;
    Close;
  end
  else
    MessageNote('Display At', FNote, mtError);
  WiredAction(Sender, 'OKClick');
end;

initialization
  if GetClass('TShowTimeDialog') = nil then
    RegisterClass(TShowTimeDialog);

end.
