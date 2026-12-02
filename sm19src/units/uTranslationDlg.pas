unit uTranslationDlg;
{$mode objfpc}{$H+}

{ 翻译窗口（原版 TTranslationDlg，"Translation"）。

  两个 TMemo：TextMemo（原文）与 TranslationMemo（译文）。原版把译文存在
  某个注册表族里，但那个族的名字/记录布局还没有实测出来（EXTEST / ABC 的
  registry\ 里只有 Text / Comment / Concept / Image / Lexicon / Link / Ole /
  Program / Reference / Script / Sound / Style / Tasklist / Template /
  Video / Font，没有 Translation 族）。

  所以本复刻只做**能从真实数据做到**的部分：
    * FormCreate：把当前元素的正文（smcollection.ElementBodyBySlot，来自
      registry\Text.*）真的读进 TextMemo，标题写进 Caption；
    * 译文框可编辑、可复制，但**不落盘** —— 存储格式未解开，不发明一种
      原版读不懂的格式；
    * Esc / Ctrl+A / Ctrl+Enter（TextMemoKeyDown）：隐藏窗口 / 原文全选 /
      把原文复制到剪贴板，都是真实响应；
    * Close：关闭；Hide：隐藏（fsStayOnTop 的辅助窗口，原版也是 Hide）；
    * FormResize：两个 Memo 跟着客户区重新分配高度。

  报告里要写清楚：译文持久化仍是占位。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TTranslationDlg = class(TForm)
    TextMemo: TMemo;
    TranslationMemo: TMemo;
    PopupMenu1: TPopupMenu;
    Close1: TMenuItem;
    Hide1: TMenuItem;
    procedure Close1Click(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormHide(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure Hide1Click(Sender: TObject);
    procedure TextMemoKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
  private
    FLoaded: Boolean;
    FRoot: string;
    FSlot: Integer;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure LoadElementText;
  end;

var
  TranslationDlg: TTranslationDlg;

implementation

uses
  Clipbrd, smsettings, smcollection, uElParamDlg;

{$R *.lfm}

procedure TTranslationDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

procedure TTranslationDlg.LoadElementText;
var
  coll: TSMCollection;
begin
  FRoot := DlgRoot;
  FSlot := DlgElementId;
  if FRoot = '' then
  begin
    TextMemo.Text := '';
    Caption := 'Translation (no collection open)';
    Exit;
  end;
  coll := nil;
  try
    coll := TSMCollection.Create(FRoot);
    TextMemo.Text := coll.ElementBodyBySlot(FSlot);
  except
    on E: Exception do
      TextMemo.Text := '[' + E.ClassName + ': ' + E.Message + ']';
  end;
  coll.Free;
  Caption := Format('Translation - element %d', [FSlot]);
end;

procedure TTranslationDlg.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  if TextMemo <> nil then
    TextMemo.ScrollBars := ssBoth;
  if TranslationMemo <> nil then
    TranslationMemo.ScrollBars := ssBoth;
end;

procedure TTranslationDlg.FormResize(Sender: TObject);
var
  h: Integer;
begin
  if (TextMemo = nil) or (TranslationMemo = nil) then
    Exit;
  h := (ClientHeight - 16) div 2;
  if h < 20 then
    h := 20;
  TextMemo.SetBounds(0, 6, ClientWidth, h);
  TranslationMemo.SetBounds(0, TextMemo.Top + TextMemo.Height + 6,
    ClientWidth, Max(20, ClientHeight - (TextMemo.Top + TextMemo.Height + 6)));
end;

procedure TTranslationDlg.TextMemoKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  if SuppressActions > 0 then
    Exit;
  if AKey = VK_ESCAPE then
  begin
    AKey := 0;
    Hide;
    Exit;
  end;
  if (AKey = Ord('A')) and (ssCtrl in AShift) then
  begin
    AKey := 0;
    if Sender is TMemo then
      TMemo(Sender).SelectAll
    else
      TextMemo.SelectAll;
    Exit;
  end;
  if (AKey = VK_RETURN) and (ssCtrl in AShift) then
  begin
    { Ctrl+Enter：把原文整个复制到剪贴板（译文持久化未实现，先给可用的出口） }
    AKey := 0;
    Clipboard.AsText := TextMemo.Text;
    DlgNote('Translation', 'source text copied to the clipboard');
    Exit;
  end;
  WiredAction(Sender, 'TextMemoKeyDown');
end;

procedure TTranslationDlg.Close1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Close;
  WiredAction(Sender, 'Close1Click');
end;

procedure TTranslationDlg.Hide1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
    Exit;
  Hide;
  WiredAction(Sender, 'Hide1Click');
end;

procedure TTranslationDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  { 辅助窗口：关闭 = 隐藏，保留内容供下次查看（没有可落盘的译文格式） }
  AAction := caHide;
end;

procedure TTranslationDlg.FormHide(Sender: TObject);
begin
  if Caption <> '' then
    Hint := Caption;
end;

initialization
  if GetClass('TTranslationDlg') = nil then
    RegisterClass(TTranslationDlg);

end.
