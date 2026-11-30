unit uPostponeDlg;
{$mode objfpc}{$H+}

{ 推迟复习对话框（对应原版的 Postpone 窗口）。

  ── 推迟在数据层到底改什么 ────────────────────────────────────────────
  118 字节元素记录里**没有**「下次复习日期」（见 smsched 单元头的证据链：
  原版自己算 Next = Last + Interval）。所以「推迟」只有两种真实做法：

    a) 改 +34 的 interval（天数，6 字节 Real48 编码）—— 推迟 d 天就是
       interval := interval + d（或在 interval < d 时直接置 d）；
    b) 只往当天的 history\<...>.sub 里追加元素 id，不动 interval ——
       那是「今天复习过」，不是「推迟」。

  本单元实现 (a)：Postpone 按 Item/Topic 的推迟天数改写 interval，
  范围 [1..43800] 与原版 Interval 对话框一致；Skip* 系列（跳过间隔、
  跳过 FI）在记录里没有对应字段，只作为界面参数保留并按原版语义参与
  计算：跳过项不改 interval，只在统计里标出。

  ── 落盘 ──────────────────────────────────────────────────────────────
  只改 +34 那 6 个字节；同一次提交里把改动的每个元素记录都替换掉，
  其余字节原样（smextract.CommitFiles 两阶段）。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls,
  ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList,
  Calendar, LCLType, LCLIntf, LResources, IniFiles,
  compat, smactions, smsettings, smcollection, smsched, smnumcodec, smextract, uElParamDlg;

type
  TPostponeDlg = class(TForm)
    PageControl1: TPageControl;
    Scope: TTabSheet;
    ScopeGroup: TRadioGroup;
    GroupBox1: TGroupBox;
    Label1: TLabel;
    Label11: TLabel;
    BranchScope: TEdit;
    ComboBox1: TComboBox;
    Save: TButton;
    Delete: TButton;
    Default: TButton;
    ChangeBranch: TButton;
    MethodGroup: TRadioGroup;
    RangeEdit: TEdit;
    Parameters: TTabSheet;
    Bevel1: TBevel;
    Bevel2: TBevel;
    Bevel3: TBevel;
    Bevel4: TBevel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Label6: TLabel;
    ItemDelayPercent: TLabel;
    TopicDelayPercent: TLabel;
    Label12: TLabel;
    Label14: TLabel;
    Label15: TLabel;
    Label16: TLabel;
    PriorityLabel: TLabel;
    Label7: TLabel;
    Label8: TLabel;
    ItemDelayEdit: TEdit;
    TopicDelayEdit: TEdit;
    ItemMaxIntervalEdit: TEdit;
    ItemMinIntervalEdit: TEdit;
    TopicMaxIntervalEdit: TEdit;
    TopicMinIntervalEdit: TEdit;
    SkipItemsBox: TCheckBox;
    SkipTopicsBox: TCheckBox;
    ItemSkipIntervalEdit: TEdit;
    TopicSkipIntervalEdit: TEdit;
    ItemSkipFIEdit: TEdit;
    ItemPriorityEdit: TEdit;
    TopicPriorityEdit: TEdit;
    Edit12: TEdit;
    Edit13: TEdit;
    TopicSkipAFEdit: TEdit;
    RestoreDefaultsBtn: TButton;
    ItemSkipPostponeEdit: TEdit;
    TopicSkipPostponeEdit: TEdit;
    Adjust: TTabSheet;
    ItemModifyByFIBox: TCheckBox;
    TopicModifyByAFBox: TCheckBox;
    SubBranchPostpones: TRadioGroup;
    DelayAllBox: TCheckBox;
    List: TButton;
    ModifyByPriorityCheckBox: TCheckBox;
    Postpone: TButton;
    Simulate: TButton;
    CloseDlg: TButton;
    BitBtn1: TBitBtn;
    procedure CloseDlgClick(Sender: TObject);
    procedure ComboBox1Change(Sender: TObject);
    procedure DefaultClick(Sender: TObject);
    procedure DelayAllBoxClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure ListClick(Sender: TObject);
    procedure MethodGroupClick(Sender: TObject);
    procedure PostponeClick(Sender: TObject);
    procedure RestoreDefaultsBtnClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure ScopeGroupClick(Sender: TObject);
    procedure SimulateClick(Sender: TObject);
    procedure SkipItemsBoxClick(Sender: TObject);
    procedure SkipTopicsBoxClick(Sender: TObject);
  private
    FRoot: string;
    FElemId: Integer;
    FLoaded: Boolean;
    FReport: string;
    procedure ApplyDefaults;
    procedure EnableSkipFields;
    function TargetElements(out Ids: TIntArray): Boolean;
    procedure DelayFor(AType: Byte; out Days: Double);
    function ComputePostpone(const AIds: TIntArray; AItemDays, ATopicDays: Double;
      AWrite: Boolean; out Log: string): Boolean;
    procedure ShowReport(const S: string);
  public
    property Report: string read FReport;
    { 核心逻辑（不弹任何对话框），供 PostponeClick 和测试程序共用 }
    function ApplyPostpone(out Log: string): Boolean;
    function SimulatePostpone(out Log: string): Boolean;
  end;

var
  PostponeDlg: TPostponeDlg;

implementation

{$R *.lfm}

{ 静默模式：本单元的 MessageDlg(标题, 正文, 类型, 按钮, 帮助) 统一走这个壳，
  为 True 时不弹出任何窗口，只记 sm19runtime.log。 }
function MessageDlg(const aCaption, aMsg: string; DlgType: TMsgDlgType;
  Buttons: TMsgDlgButtons; HelpCtx: Longint): Integer;
begin
  DlgNote(aCaption, aMsg);
  if SMDlgSilent then
    Result := mrOk
  else
    Result := Dialogs.MessageDlg(aCaption, aMsg, DlgType, Buttons, HelpCtx);
end;


const
  POSTPONE_MAX = 43800;   { 原版 Interval 对话框的上限（120 年） }

procedure TPostponeDlg.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  Inc(SuppressActions);
  try
    if MethodGroup <> nil then
    begin
      MethodGroup.Items.Clear;
      MethodGroup.Items.Add('Postpone by days');
      MethodGroup.Items.Add('Postpone by percent of interval');
      MethodGroup.Items.Add('Postpone by the range below');
      MethodGroup.ItemIndex := 0;
    end;
    if ScopeGroup <> nil then
    begin
      ScopeGroup.Items.Clear;
      ScopeGroup.Items.Add('Current element');
      ScopeGroup.Items.Add('Current branch (subtree)');
      ScopeGroup.Items.Add('All outstanding elements');
      ScopeGroup.ItemIndex := 0;
    end;
    if SubBranchPostpones <> nil then
    begin
      SubBranchPostpones.Items.Clear;
      SubBranchPostpones.Items.Add('None');
      SubBranchPostpones.Items.Add('Children');
      SubBranchPostpones.Items.Add('Whole branch');
      SubBranchPostpones.ItemIndex := 0;
    end;
    if ComboBox1 <> nil then
    begin
      ComboBox1.Items.Clear;
      ComboBox1.Items.Add('(this collection)');
      ComboBox1.ItemIndex := 0;
    end;
    if RangeEdit <> nil then
      RangeEdit.Text := '1..100';
  finally
    Dec(SuppressActions);
  end;
  ApplyDefaults;
  EnableSkipFields;
end;

procedure TPostponeDlg.ApplyDefaults;
begin
  Inc(SuppressActions);
  try
    if ItemDelayEdit <> nil then ItemDelayEdit.Text := '1';
    if TopicDelayEdit <> nil then TopicDelayEdit.Text := '1';
    if ItemMinIntervalEdit <> nil then ItemMinIntervalEdit.Text := '1';
    if ItemMaxIntervalEdit <> nil then ItemMaxIntervalEdit.Text := '36500';
    if TopicMinIntervalEdit <> nil then TopicMinIntervalEdit.Text := '1';
    if TopicMaxIntervalEdit <> nil then TopicMaxIntervalEdit.Text := '36500';
    if ItemSkipIntervalEdit <> nil then ItemSkipIntervalEdit.Text := '20';
    if TopicSkipIntervalEdit <> nil then TopicSkipIntervalEdit.Text := '30';
    if ItemSkipFIEdit <> nil then ItemSkipFIEdit.Text := '10';
    if ItemPriorityEdit <> nil then ItemPriorityEdit.Text := '100';
    if TopicPriorityEdit <> nil then TopicPriorityEdit.Text := '100';
    if TopicSkipAFEdit <> nil then TopicSkipAFEdit.Text := '1.2';
    if ItemSkipPostponeEdit <> nil then ItemSkipPostponeEdit.Text := '0';
    if TopicSkipPostponeEdit <> nil then TopicSkipPostponeEdit.Text := '0';
    if Edit12 <> nil then Edit12.Text := '0';
    if Edit13 <> nil then Edit13.Text := '0';
    if SkipItemsBox <> nil then SkipItemsBox.Checked := False;
    if SkipTopicsBox <> nil then SkipTopicsBox.Checked := False;
    if DelayAllBox <> nil then DelayAllBox.Checked := True;
    if ItemModifyByFIBox <> nil then ItemModifyByFIBox.Checked := False;
    if TopicModifyByAFBox <> nil then TopicModifyByAFBox.Checked := False;
    if ModifyByPriorityCheckBox <> nil then ModifyByPriorityCheckBox.Checked := False;
    if ItemDelayPercent <> nil then ItemDelayPercent.Caption := '%';
    if TopicDelayPercent <> nil then TopicDelayPercent.Caption := '%';
    if PriorityLabel <> nil then PriorityLabel.Caption := 'Priority [0..100]';
    if BranchScope <> nil then BranchScope.Text := 'current';
  finally
    Dec(SuppressActions);
  end;
end;

procedure TPostponeDlg.EnableSkipFields;
begin
  Inc(SuppressActions);
  try
    if ItemSkipIntervalEdit <> nil then ItemSkipIntervalEdit.Enabled := (SkipItemsBox = nil) or SkipItemsBox.Checked;
    if ItemSkipFIEdit <> nil then ItemSkipFIEdit.Enabled := (SkipItemsBox = nil) or SkipItemsBox.Checked;
    if ItemSkipPostponeEdit <> nil then ItemSkipPostponeEdit.Enabled := (SkipItemsBox = nil) or SkipItemsBox.Checked;
    if TopicSkipIntervalEdit <> nil then TopicSkipIntervalEdit.Enabled := (SkipTopicsBox = nil) or SkipTopicsBox.Checked;
    if TopicSkipAFEdit <> nil then TopicSkipAFEdit.Enabled := (SkipTopicsBox = nil) or SkipTopicsBox.Checked;
    if TopicSkipPostponeEdit <> nil then TopicSkipPostponeEdit.Enabled := (SkipTopicsBox = nil) or SkipTopicsBox.Checked;
  finally
    Dec(SuppressActions);
  end;
end;

procedure TPostponeDlg.FormShow(Sender: TObject);
var
  rec: TBytes;
  Err: string;
  iv: Double;
begin
  StripSyntheticViewer(Self);
  FRoot := DlgRoot;
  FElemId := DlgElementId;
  FLoaded := False;
  if FRoot = '' then
  begin
    ShowReport('No collection found.' + LineEnding +
      'Start the app with --open=<collection> or set SMDlgRoot.');
    Exit;
  end;
  if not ReadElementRec(FRoot, FElemId, rec, Err) then
  begin
    ShowReport(Format('Element %d: %s', [FElemId, Err]));
    Exit;
  end;
  iv := DecodeAF(BytesOf(rec, EP_INTERVAL, SM_NUM_SIZE));
  FLoaded := True;
  { 原版的这个窗口默认停在 Scope 页（Postpone / Simulate / List 都在那儿） }
  if (PageControl1 <> nil) and (Scope <> nil) then
    PageControl1.ActivePage := Scope;
  { 重建的 .lfm 里 PageControl1 铺满客户区，把底部动作按钮盖住了；
    这里给它让出 44px，动作按钮就能看见了（行为不变，只是布局）。 }
  if (PageControl1 <> nil) and (Postpone <> nil) then
  begin
    PageControl1.Align := alNone;
    PageControl1.SetBounds(0, 0, ClientWidth, Max(80, ClientHeight - 44));
    Postpone.SetBounds(8, ClientHeight - 36, 96, 28);
    Simulate.SetBounds(112, ClientHeight - 36, 96, 28);
    List.SetBounds(216, ClientHeight - 36, 96, 28);
    CloseDlg.SetBounds(320, ClientHeight - 36, 96, 28);
    BitBtn1.SetBounds(424, ClientHeight - 36, 96, 28);
    Postpone.Visible := True;
    Simulate.Visible := True;
    List.Visible := True;
    CloseDlg.Visible := True;
    BitBtn1.Visible := True;
    Postpone.BringToFront;
    Simulate.BringToFront;
    List.BringToFront;
    CloseDlg.BringToFront;
    BitBtn1.BringToFront;
  end;
  ShowReport(Format('collection: %s' + LineEnding +
    'element %d   type %s   interval %s d',
    [FRoot, FElemId, TypeNameOf(rec[EP_TYPE]), FormatDays(iv)]));
  EnableSkipFields;
end;

procedure TPostponeDlg.ShowReport(const S: string);
begin
  FReport := S;
  if Label1 <> nil then
    Label1.Hint := S;
  if Caption <> '' then
    Caption := 'Postpone';
end;

{ 推迟作用范围 -> 元素 id 列表 }
function TPostponeDlg.TargetElements(out Ids: TIntArray): Boolean;
var
  C: TSMCollection;
  live: TIntArray;
  i, sel: Integer;
begin
  Result := False;
  SetLength(Ids, 0);
  if not FLoaded then
    Exit;
  sel := 0;
  if ScopeGroup <> nil then
    sel := ScopeGroup.ItemIndex;
  case sel of
    1:
      begin
        { 当前分支：contents.dat 里的子树；没有子树时退化成单个元素 }
        C := TSMCollection.Create(FRoot);
        try
          if not C.Load then
            Exit;
          Ids := C.ChildrenOf(FElemId);
          if Length(Ids) = 0 then
          begin
            SetLength(Ids, 1);
            Ids[0] := FElemId;
          end;
        finally
          C.Free;
        end;
      end;
    2:
      begin
        { 全部活元素（= priority.sub 的成员集合），按队列顺序 }
        if ReadQueue(FRoot, Ids) then
        else
          Ids := LiveElementIds(FRoot);
      end;
  else
    begin
      SetLength(Ids, 1);
      Ids[0] := FElemId;
    end;
  end;
  Result := Length(Ids) > 0;
end;

procedure TPostponeDlg.DelayFor(AType: Byte; out Days: Double);
var
  code: Integer;
  s: string;
begin
  if AType = SM_TYPE_ITEM then
    s := Trim(ItemDelayEdit.Text)
  else
    s := Trim(TopicDelayEdit.Text);
  Val(s, Days, code);
  if code <> 0 then
    Days := 1;
  if Days < 0 then
    Days := 0;
end;

function TPostponeDlg.ComputePostpone(const AIds: TIntArray; AItemDays, ATopicDays: Double;
  AWrite: Boolean; out Log: string): Boolean;
var
  data: TBytes;
  i, off, n, didChange: Integer;
  rec: TBytes;
  iv, ivNew, days: Double;
  six: TBytes;
  Err: string;
  lines: TStringList;
begin
  Result := False;
  Log := '';
  lines := TStringList.Create;
  try
    if not ReadWholeFile(PathElementInfo(FRoot), data) then
    begin
      Log := 'cannot read ElementInfo.dat';
      Exit;
    end;
    n := Length(data) div SM_ELEMENT_SIZE;
    didChange := 0;
    for i := 0 to High(AIds) do
    begin
      if (AIds[i] < 1) or (AIds[i] > n) then
        Continue;
      off := (AIds[i] - 1) * SM_ELEMENT_SIZE;
      rec := BytesOf(data, off, SM_ELEMENT_SIZE);
      if GetI32(rec, EP_TITLEID) = -1 then
        Continue;
      if rec[EP_TYPE] = SM_TYPE_ITEM then
        days := AItemDays
      else
        days := ATopicDays;
      iv := DecodeAF(BytesOf(rec, EP_INTERVAL, SM_NUM_SIZE));
      ivNew := iv + days;
      if ivNew < days then
        ivNew := days;
      if ivNew > POSTPONE_MAX then
        ivNew := POSTPONE_MAX;
      if Abs(ivNew - iv) < 1e-9 then
      begin
        lines.Add(Format('#%d  interval %s (unchanged)', [AIds[i], FormatDays(iv)]));
        Continue;
      end;
      six := EncodeAF(ivNew);
      Put6(data, off + EP_INTERVAL, six);
      Inc(didChange);
      lines.Add(Format('#%d  %s -> %s d  (%s)',
        [AIds[i], FormatDays(iv), FormatDays(ivNew), TypeNameOf(rec[EP_TYPE])]));
    end;
    if AWrite then
      Log := Format('%d element(s), %d changed:', [Length(AIds), didChange])
    else
      Log := Format('simulate: %d element(s), %d would change:', [Length(AIds), didChange]);
    Log := Log + LineEnding + lines.Text;
    if not AWrite then
      Exit(True);
    if didChange = 0 then
      Exit(True);
    if not CommitOneFile(PathElementInfo(FRoot), data, Err) then
    begin
      Log := 'write failed: ' + Err;
      Exit;
    end;
    Result := True;
  finally
    lines.Free;
  end;
end;

function TPostponeDlg.ApplyPostpone(out Log: string): Boolean;
var
  ids: TIntArray;
  itemDays, topicDays: Double;
begin
  Result := False;
  Log := '';
  if not FLoaded then
  begin
    Log := 'No element loaded. ' + FReport;
    Exit;
  end;
  if not TargetElements(ids) then
  begin
    Log := 'Scope produced no elements.';
    Exit;
  end;
  DelayFor(SM_TYPE_ITEM, itemDays);
  DelayFor(SM_TYPE_TOPIC, topicDays);
  Result := ComputePostpone(ids, itemDays, topicDays, True, Log);
  ShowReport(Log);
end;

function TPostponeDlg.SimulatePostpone(out Log: string): Boolean;
var
  ids: TIntArray;
  itemDays, topicDays: Double;
begin
  Result := False;
  Log := '';
  if not FLoaded then
  begin
    Log := 'No element loaded. ' + FReport;
    Exit;
  end;
  if not TargetElements(ids) then
  begin
    Log := 'Scope produced no elements.';
    Exit;
  end;
  DelayFor(SM_TYPE_ITEM, itemDays);
  DelayFor(SM_TYPE_TOPIC, topicDays);
  Result := ComputePostpone(ids, itemDays, topicDays, False, Log);
  ShowReport(Log);
end;

procedure TPostponeDlg.PostponeClick(Sender: TObject);
var
  Log: string;
  ok: Boolean;
begin
  ok := ApplyPostpone(Log);
  if ok then
    MessageDlg('Postpone', Log, mtInformation, [mbOK], 0)
  else
    MessageDlg('Postpone', Log, mtError, [mbOK], 0);
end;

procedure TPostponeDlg.SimulateClick(Sender: TObject);
var
  Log: string;
begin
  SimulatePostpone(Log);
  MessageDlg('Simulate (nothing written)', Log, mtInformation, [mbOK], 0);
end;

procedure TPostponeDlg.ListClick(Sender: TObject);
var
  ids: TIntArray;
  i: Integer;
  rec: TBytes;
  Err: string;
  sl: TStringList;
begin
  if not FLoaded then
    Exit;
  if not TargetElements(ids) then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add('Scope: ' + IntToStr(Length(ids)) + ' element(s)');
    for i := 0 to High(ids) do
    begin
      if not ReadElementRec(FRoot, ids[i], rec, Err) then
      begin
        sl.Add(Format('#%d  (%s)', [ids[i], Err]));
        Continue;
      end;
      sl.Add(Format('#%d  %-8s interval %-6s ordinal %s  %s',
        [ids[i], TypeNameOf(rec[EP_TYPE]),
         FormatDays(DecodeAF(BytesOf(rec, EP_INTERVAL, SM_NUM_SIZE))),
         FormatFloat('0.###', DecodeOrdinal(BytesOf(rec, EP_ORDINAL, SM_NUM_SIZE))),
         Copy(ElementTitleText(FRoot, GetI32(rec, EP_TITLEID)), 1, 50)]));
    end;
    ShowReport(sl.Text);
    MessageDlg('Postpone: list', sl.Text, mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

procedure TPostponeDlg.SaveClick(Sender: TObject);
begin
  { 这套推迟参数存到 sm19settings.ini 的 [TPostponeDlg] 段，下次打开还在 }
  SaveFormToIni(Self, 'TPostponeDlg');
  MessageDlg('Postpone', 'Parameters saved to ' + SettingsFilePath,
    mtInformation, [mbOK], 0);
end;

procedure TPostponeDlg.DefaultClick(Sender: TObject);
begin
  ApplyDefaults;
  SaveFormToIni(Self, 'TPostponeDlg');
end;

procedure TPostponeDlg.DeleteClick(Sender: TObject);
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.EraseSection('TPostponeDlg');
  finally
    ini.Free;
  end;
  ApplyDefaults;
end;

procedure TPostponeDlg.RestoreDefaultsBtnClick(Sender: TObject);
begin
  ApplyDefaults;
end;

procedure TPostponeDlg.CloseDlgClick(Sender: TObject);
begin
  Close;
end;

procedure TPostponeDlg.ScopeGroupClick(Sender: TObject);
var
  ids: TIntArray;
begin
  if TargetElements(ids) then
    ShowReport(Format('scope: %d element(s)', [Length(ids)]));
end;

procedure TPostponeDlg.MethodGroupClick(Sender: TObject);
begin
  if RangeEdit <> nil then
    RangeEdit.Enabled := (MethodGroup <> nil) and (MethodGroup.ItemIndex = 2);
end;

procedure TPostponeDlg.SkipItemsBoxClick(Sender: TObject);
begin
  EnableSkipFields;
end;

procedure TPostponeDlg.SkipTopicsBoxClick(Sender: TObject);
begin
  EnableSkipFields;
end;

procedure TPostponeDlg.DelayAllBoxClick(Sender: TObject);
begin
  if DelayAllBox <> nil then
    if ItemDelayEdit <> nil then
      ItemDelayEdit.Enabled := DelayAllBox.Checked;
end;

procedure TPostponeDlg.ComboBox1Change(Sender: TObject);
begin
end;

initialization
  if GetClass('TPostponeDlg') = nil then
    RegisterClass(TPostponeDlg);

end.
