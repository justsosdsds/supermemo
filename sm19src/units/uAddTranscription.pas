unit uAddTranscription;
{$mode objfpc}{$H+}

{ 添加发音/音标（原版 TAddTranscription，"Add pronunciation"）。

  .lfm：Word（要加音的单词，Hint 说会加进 Transcription Registry）、
  Transcription（音标）。

  本复刻接上的真实行为（真的写注册表文件）：
    * FormCreate：Word 预填当前元素的标题（ElementTitleTextById，来自
      registry\Text.*）；再到 Text 注册表里找已存在的 "<word> = ..." 成员，
      有就把音标回填到 Transcription（原版口径：Search : Other texts :
      Pronunciation 能搜到，说明这类条目就是文本注册表成员）；
    * OK：两个框都做非空校验；用 smregistryops.RegAddTextMember 在 **Text 族**
      追加一个成员，文本是 "<word> = <transcription>"（useCount=0、无元素
      引用链，不碰任何元素的正文/标题），再用 RegWriteFamily 两阶段写
      registry\Text.mem/.rtx/.lst/.ptr；成功后在消息里给出新成员号；
    * Cancel：mrCancel 关闭，不写。

  说明：原版的 Transcription Registry 是不是独立的注册表族还没有实测证据
  （集合里没有 Transcription.* 文件），所以这里写进已有的 Text 族；写的是
  UTF-8 字节，成员不挂引用链，不会改变任何元素的标题或正文。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TAddTranscription = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    Word: TEdit;
    Transcription: TEdit;
    OK: TBitBtn;
    Cancel: TBitBtn;
    procedure CancelClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure OKClick(Sender: TObject);
  private
    FRoot: string;
    FSlot: Integer;
    FNote: string;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure PrefillFromCollection;
    function FindExisting(const AWord: string): string;
    function SaveTranscription(out AMsg: string): Boolean;
    procedure MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
  end;

var
  AddTranscription: TAddTranscription;

implementation

uses
  smsettings, smregistryops, smtextreg, uElParamDlg;

{$R *.lfm}

procedure TAddTranscription.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TAddTranscription.MessageNote(const ATitle, AMsg: string; AKind: TMsgDlgType);
begin
  DlgNote(ATitle, AMsg);
  if not SMDlgSilent then
    MessageDlg(ATitle, AMsg, AKind, [mbOK], 0);
end;

function StringToBytes(const S: string): TBytes;
var
  u: UTF8String;
begin
  u := UTF8String(S);
  SetLength(Result, Length(u));
  if Length(u) > 0 then
    Move(u[1], Result[0], Length(u));
end;

function TAddTranscription.FindExisting(const AWord: string): string;
var
  mem, rtx, lst, ptr: TBytes;
  i, n: Integer;
  s: string;
begin
  Result := '';
  if (FRoot = '') or (AWord = '') then
    Exit;
  if not RegReadFamily(FRoot, 'Text', mem, rtx, lst, ptr) then
    Exit;
  n := RegMemberCount(mem);
  for i := 1 to n do
  begin
    s := RegMemberName(mem, rtx, i);
    if Pos(AWord + ' = ', s) = 1 then
      Exit(Copy(s, Length(AWord) + 4, MaxInt));
  end;
end;

procedure TAddTranscription.PrefillFromCollection;
begin
  FRoot := DlgRoot;
  FSlot := DlgElementId;
  if FRoot = '' then
  begin
    FNote := 'no collection open';
    Exit;
  end;
  if Word.Text = '' then
    Word.Text := ElementTitleTextById(FRoot, FSlot);
  Transcription.Text := FindExisting(Trim(Word.Text));
  FNote := Format('collection %s, element %d', [FRoot, FSlot]);
end;

function TAddTranscription.SaveTranscription(out AMsg: string): Boolean;
var
  mem, rtx, lst, ptr: TBytes;
  err, changedFiles: string;
  member: Integer;
  b: TBytes;
begin
  Result := False;
  AMsg := '';
  if FRoot = '' then
  begin
    AMsg := 'No collection is open: start with --open=<collection>.';
    Exit;
  end;
  if not RegReadFamily(FRoot, 'Text', mem, rtx, lst, ptr) then
  begin
    { mem 缺失时 RegReadFamily 返回 False，但其余三个文件可能是空数组；
      这里允许从空注册表开始（RegAddTextMember 会从成员 1 建起）。 }
    if Length(mem) > 0 then
    begin
      AMsg := 'Cannot read registry\Text.mem.';
      Exit;
    end;
  end;
  b := StringToBytes(Trim(Word.Text) + ' = ' + Trim(Transcription.Text));
  if not RegAddTextMember(mem, rtx, lst, ptr, b, SM_TEXT_LINK_INLINE, member, err) then
  begin
    AMsg := 'RegAddTextMember failed: ' + err;
    Exit;
  end;
  if not RegWriteFamily(FRoot, 'Text', mem, rtx, lst, ptr, changedFiles, err) then
  begin
    AMsg := 'RegWriteFamily failed: ' + err;
    Exit;
  end;
  AMsg := Format('" = %s" added to registry\Text.* as member %d (changed: %s)',
    [Trim(Transcription.Text), member, changedFiles]);
  Result := True;
end;

procedure TAddTranscription.FormCreate(Sender: TObject);
begin
  FRoot := '';
  FSlot := 0;
  FNote := '';
  { 打开即回填：当前元素标题 + 已有的「word = ...」音标 }
  PrefillFromCollection;
  if (FRoot <> '') and (Word <> nil) and Word.CanFocus then
    Word.SelectAll;
end;

procedure TAddTranscription.OKClick(Sender: TObject);
var
  msg: string;
begin
  if SuppressActions > 0 then
    Exit;
  if Trim(Word.Text) = '' then
  begin
    MessageNote('Add pronunciation', 'The word cannot be empty.', mtWarning);
    Word.SetFocus;
    Exit;
  end;
  if Trim(Transcription.Text) = '' then
  begin
    MessageNote('Add pronunciation', 'The transcription cannot be empty.', mtWarning);
    Transcription.SetFocus;
    Exit;
  end;
  if SaveTranscription(msg) then
  begin
    MessageNote('Add pronunciation', msg, mtInformation);
    ModalResult := mrOk;
    Close;
  end
  else
    MessageNote('Add pronunciation', msg, mtError);
  WiredAction(Sender, 'OKClick');
end;

procedure TAddTranscription.CancelClick(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  ModalResult := mrCancel;
  Close;
  WiredAction(Sender, 'CancelClick');
end;

initialization
  if GetClass('TAddTranscription') = nil then
    RegisterClass(TAddTranscription);

end.
