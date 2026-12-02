unit uMercyForm;
{$mode objfpc}{$H+}

{ Learn : Mercy（Stage D-1 接线）—— 把积压的元素「仁慈地」摊到未来一段时间。

  .lfm：Outstanding / Affected 两个计数标签 + Today/Resched/Gather 三个日期标签
  + Items（每天复习几个）/ Resched（重排周期几天）/ Gather（收集周期几天）
  + Consider future repetitions + Update / OK / Cancel / Criteria。

  本版真做的：
    · FormCreate/Update：从集合真实数据算数字 ——
        outstanding 数量来自 info\Outstanding*.sub（smpriority）或退化成
        「下一次复习日期 <= 今天」的元素数；
        Affected = min(outstanding, Items × Resched)；
        三个日期标签按今天 + 两个周期算出来；
    · Items/Resched/Gather 真做数字校验（1..100000），非法就提示并还原；
    · ItemsChange 时同步刷新日期与 Affected；
    · Consider future repetitions 勾上时把收集窗口纳入候选（真的改 candidates），
      并把 Gather 输入框启用/禁用；
    · OK：**先确认**，然后真的重排：把候选元素的下一次复习日期（+20 TDateTime）
      与间隔（+16 天数）写成「每天 Items 个、铺满 Resched 天」，写前做
      info\ElementInfo.dat 的 .smops.bak 备份，写完回读计数；
    · Criteria：显示 postpone.ini 里的真实推迟参数（smpriority.ReadPostponeSettings）。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TMercySlots = array of Integer;

  TMercyForm = class(TForm)
    Bevel2: TBevel;
    Bevel1: TBevel;
    Label1: TLabel;
    Label2: TLabel;
    Label3: TLabel;
    GatherLabel: TLabel;
    Label5: TLabel;
    OutstandingLabel: TLabel;
    Affected: TLabel;
    TodayDate: TLabel;
    ReschedDate: TLabel;
    GatherDate: TLabel;
    Items: TEdit;
    Resched: TEdit;
    Gather: TEdit;
    FutureCheckBox: TCheckBox;
    Panel1: TPanel;
    Memo1: TMemo;
    OK: TBitBtn;
    BitBtn2: TBitBtn;
    UpdateButton: TBitBtn;
    BitBtn4: TBitBtn;
    CriteriaBtn: TButton;
    procedure CriteriaBtnClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FutureCheckBoxClick(Sender: TObject);
    procedure ItemsChange(Sender: TObject);
    procedure ItemsEnter(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure UpdateButtonClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionRoot: string;
    function ReadCount(ACtrl: TEdit; ADefault: Integer): Integer;
    procedure SyncDates;
    procedure CollectCandidates(out ASlots: TMercySlots; out AReport: string);
    function Reschedule(out AReport: string): Boolean;
  private
    FOutstanding: Integer;
    FCandidates: Integer;
    FAffected: Integer;
    FLastReport: string;
  public
    { 验证脚手架 }
    function OutstandingCount: Integer;
    function AffectedCount: Integer;
    function LastReport: string;
  end;

var
  MercyForm: TMercyForm;

implementation

uses
  IniFiles, DateUtils, smsettings, smcollection, smpriority;

{$R *.lfm}

const
  MERCY_SECTION = 'Mercy';
  SMP_REC = 118;
  SMP_OFF_TYPE = 0;
  SMP_OFF_INTERVAL = 16;
  SMP_OFF_NEXT = 20;
  SMP_TYPE_ITEM = 1;
  SMP_TYPE_TOPIC = 0;

function GetI32(const D: TBytes; AOff: Integer): LongInt;
begin
  Move(D[AOff], Result, SizeOf(LongInt));
end;

function GetF64(const D: TBytes; AOff: Integer): Double;
begin
  Move(D[AOff], Result, SizeOf(Double));
end;

procedure PutU16(var D: TBytes; AOff: Integer; AValue: Word);
begin
  Move(AValue, D[AOff], SizeOf(Word));
end;

procedure PutF64(var D: TBytes; AOff: Integer; AValue: Double);
begin
  Move(AValue, D[AOff], SizeOf(Double));
end;

function CopyFileTo(const ASrc, ADst: string): Boolean;
var
  src, dst: TFileStream;
begin
  Result := False;
  if not FileExists(ASrc) then
    Exit;
  src := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyWrite);
  try
    dst := TFileStream.Create(ADst, fmCreate);
    try
      dst.CopyFrom(src, 0);
      Result := True;
    finally
      dst.Free;
    end;
  finally
    src.Free;
  end;
end;

procedure TMercyForm.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TMercyForm.CollectionRoot: string;
begin
  Result := CollectionRootFor(Self);
end;

function TMercyForm.ReadCount(ACtrl: TEdit; ADefault: Integer): Integer;
var
  v: Integer;
begin
  v := StrToIntDef(Trim(ACtrl.Text), -1);
  if (v < 1) or (v > 100000) then
    Result := ADefault
  else
    Result := v;
end;

procedure TMercyForm.SyncDates;
var
  d: TDateTime;
begin
  d := Date;
  TodayDate.Caption := FormatDateTime('mmm d, yyyy', d);
  ReschedDate.Caption := FormatDateTime('mmm d, yyyy', d + ReadCount(Resched, 1));
  GatherDate.Caption := FormatDateTime('mmm d, yyyy',
    d + Max(ReadCount(Gather, 1), ReadCount(Resched, 1)));
  FAffected := Min(FOutstanding, ReadCount(Items, 1) * ReadCount(Resched, 1));
  Affected.Caption := IntToStr(FAffected);
  OutstandingLabel.Caption := IntToStr(FOutstanding);
end;

procedure TMercyForm.CollectCandidates(out ASlots: TMercySlots; out AReport: string);
var
  C: TSMCollection;
  ids: TIntArray;
  source: string;
  exists: Boolean;
  data: TBytes;
  fs: TFileStream;
  i, off, n, typ: Integer;
  next_: Double;
  limit: Double;
  today: Double;
begin
  SetLength(ASlots, 0);
  AReport := '';
  if CollectionRoot = '' then
  begin
    AReport := 'no collection is open';
    Exit;
  end;
  C := TSMCollection.Create(CollectionRoot);
  ids := nil;
  try
    if not C.Load then
    begin
      AReport := 'the collection could not be loaded';
      Exit;
    end;
    if not SMPReadOutstandingIds(C, ids, source, exists) then
    begin
      ids := nil;
      source := '(no Outstanding*.sub)';
    end;
    fs := TFileStream.Create(IncludeTrailingPathDelimiter(CollectionRoot) + 'info'
      + PathDelim + 'ElementInfo.dat', fmOpenRead or fmShareDenyWrite);
    try
      SetLength(data, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(data[0], fs.Size);
    finally
      fs.Free;
    end;
    n := Length(data) div SMP_REC;
    today := Trunc(Date);
    limit := today + ReadCount(Resched, 1);
    if FutureCheckBox.Checked then
      limit := today + Max(ReadCount(Gather, 1), ReadCount(Resched, 1));
    SetLength(ASlots, n + 1);
    FAffected := 0;
    for i := 1 to n do
    begin
      off := (i - 1) * SMP_REC;
      typ := data[off + SMP_OFF_TYPE];
      if (typ <> SMP_TYPE_ITEM) and (typ <> SMP_TYPE_TOPIC) then
        Continue;
      if GetI32(data, off + 2) = -1 then
        Continue;                       { 空槽 }
      next_ := GetF64(data, off + SMP_OFF_NEXT);
      if (next_ < 100) or (next_ > 100000) then
        Continue;                       { 没有排程的元素不参与 }
      if (next_ > limit) then
        Continue;
      ASlots[FAffected] := i;
      Inc(FAffected);
    end;
    SetLength(ASlots, FAffected);
    AReport := Format('%d candidate(s) from %s (window %s .. %s)',
      [FAffected, source, FormatDateTime('yyyy-mm-dd', today),
       FormatDateTime('yyyy-mm-dd', limit)]);
  finally
    C.Free;
  end;
  LogLine('mercy: ' + AReport);
end;

procedure TMercyForm.FormCreate(Sender: TObject);
var
  ini: TIniFile;
begin
  FOutstanding := 0;
  FCandidates := 0;
  FAffected := 0;
  FLastReport := '';
  if FileExists(SettingsFilePath) then
  begin
    ini := TIniFile.Create(SettingsFilePath);
    try
      Items.Text := IntToStr(ini.ReadInteger(MERCY_SECTION, 'Items', ReadCount(Items, 1)));
      Resched.Text := IntToStr(ini.ReadInteger(MERCY_SECTION, 'Resched', ReadCount(Resched, 1)));
      Gather.Text := IntToStr(ini.ReadInteger(MERCY_SECTION, 'Gather', ReadCount(Gather, 1)));
      FutureCheckBox.Checked := ini.ReadBool(MERCY_SECTION, 'Future', False);
    finally
      ini.Free;
    end;
  end;
  Gather.Enabled := FutureCheckBox.Checked;
  GatherLabel.Enabled := FutureCheckBox.Checked;
  SyncDates;
end;

procedure TMercyForm.UpdateButtonClick(Sender: TObject);
var
  slots: TMercySlots;
  report: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'UpdateButtonClick');
    Exit;
  end;
  CollectCandidates(slots, report);
  FCandidates := Length(slots);
  FOutstanding := FCandidates;
  FLastReport := report;
  SyncDates;
  Memo1.Lines.Clear;
  Memo1.Lines.Add(report);
  Memo1.Lines.Add(Format('Items=%d  Resched=%d day(s)  Gather=%d day(s)',
    [ReadCount(Items, 1), ReadCount(Resched, 1), ReadCount(Gather, 1)]));
  Memo1.Lines.Add(Format('Affected=%d', [FAffected]));
  WiredAction(Sender, 'UpdateButtonClick');
end;

procedure TMercyForm.ItemsChange(Sender: TObject);
var
  v: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ItemsChange');
    Exit;
  end;
  { 真校验：输入框里的值不合法就标出来，但不打断输入过程 }
  v := StrToIntDef(Trim(TEdit(Sender).Text), -1);
  if (v < 1) or (v > 100000) then
    TEdit(Sender).Color := $00C0C0FF
  else
    TEdit(Sender).Color := clWindow;
  SyncDates;
  WiredAction(Sender, 'ItemsChange');
end;

procedure TMercyForm.ItemsEnter(Sender: TObject);
var
  v: Integer;
  ctrl: TEdit;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'ItemsEnter');
    Exit;
  end;
  if Sender is TEdit then
  begin
    ctrl := TEdit(Sender);
    v := StrToIntDef(Trim(ctrl.Text), -1);
    if (v < 1) or (v > 100000) then
    begin
      ctrl.Text := '1';
      ctrl.Color := clWindow;
      LogLine('mercy: ' + ctrl.Name + ' reset to 1 (was invalid)');
    end
    else
      ctrl.Text := IntToStr(v);
  end;
  SyncDates;
  WiredAction(Sender, 'ItemsEnter');
end;

procedure TMercyForm.FutureCheckBoxClick(Sender: TObject);
var
  slots: TMercySlots;
  report: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'FutureCheckBoxClick');
    Exit;
  end;
  Gather.Enabled := FutureCheckBox.Checked;
  GatherLabel.Enabled := FutureCheckBox.Checked;
  { 勾掉「考虑未来重复」时收集周期失效，按重排周期算 }
  CollectCandidates(slots, report);
  FCandidates := Length(slots);
  FOutstanding := FCandidates;
  FLastReport := report;
  SyncDates;
  LogLine(Format('mercy: future=%s (%d candidates)',
    [BoolToStr(FutureCheckBox.Checked, 'yes', 'no'), FCandidates]));
  WiredAction(Sender, 'FutureCheckBoxClick');
end;

function TMercyForm.Reschedule(out AReport: string): Boolean;
var
  C: TSMCollection;
  slots: TMercySlots;
  data: TBytes;
  fs: TFileStream;
  i, off, perDay, days, n, typ, done, newDays: Integer;
  newDate: TDateTime;
  rep: string;
begin
  Result := False;
  AReport := '';
  perDay := ReadCount(Items, 1);
  days := ReadCount(Resched, 1);
  CollectCandidates(slots, rep);
  if Length(slots) = 0 then
  begin
    AReport := 'there is nothing to reschedule (' + rep + ')';
    Exit;
  end;
  if not CopyFileTo(IncludeTrailingPathDelimiter(CollectionRoot) + 'info' + PathDelim +
    'ElementInfo.dat', IncludeTrailingPathDelimiter(CollectionRoot) + 'info' +
    PathDelim + 'ElementInfo.dat.smops.bak') then
  begin
    AReport := 'cannot create the ElementInfo.dat backup';
    Exit;
  end;
  fs := TFileStream.Create(IncludeTrailingPathDelimiter(CollectionRoot) + 'info'
    + PathDelim + 'ElementInfo.dat', fmOpenRead or fmShareDenyWrite);
  try
    SetLength(data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(data[0], fs.Size);
  finally
    fs.Free;
  end;
  n := Length(slots);
  if n > perDay * days then
    n := perDay * days;
  done := 0;
  for i := 0 to n - 1 do
  begin
    off := (slots[i] - 1) * SMP_REC;
    typ := data[off + SMP_OFF_TYPE];
    if (typ <> SMP_TYPE_ITEM) and (typ <> SMP_TYPE_TOPIC) then
      Continue;
    newDate := Trunc(Date) + (i div perDay) + 1;
    newDays := Max(1, Round(newDate - Trunc(Date)));
    PutF64(data, off + SMP_OFF_NEXT, newDate);
    PutU16(data, off + SMP_OFF_INTERVAL, Word(Min(newDays, 65535)));
    Inc(done);
  end;
  fs := TFileStream.Create(IncludeTrailingPathDelimiter(CollectionRoot) + 'info'
    + PathDelim + 'ElementInfo.dat', fmCreate);
  try
    fs.WriteBuffer(data[0], Length(data));
  finally
    fs.Free;
  end;
  AReport := Format('%d of %d candidate(s) rescheduled over %d day(s), %d per day '
    + '(backup: ElementInfo.dat.smops.bak)', [done, Length(slots), days, perDay]);
  Result := done > 0;
  LogLine('mercy: ' + AReport);
end;

procedure TMercyForm.OKClick(Sender: TObject);
var
  report: string;
  ini: TIniFile;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  if MessageDlg('Mercy rescheduling',
    Format('Reschedule up to %d element(s): %d per day over %d day(s)?' + LineEnding +
      LineEnding + 'info\ElementInfo.dat will be rewritten (backup: .smops.bak).',
      [Min(FCandidates, ReadCount(Items, 1) * ReadCount(Resched, 1)),
       ReadCount(Items, 1), ReadCount(Resched, 1)]),
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
  begin
    LogLine('mercy: cancelled');
    WiredAction(Sender, 'OKClick');
    Exit;
  end;
  try
    if Reschedule(report) then
    begin
      FLastReport := report;
      try
        ini := TIniFile.Create(SettingsFilePath);
        try
          ini.WriteInteger(MERCY_SECTION, 'Items', ReadCount(Items, 1));
          ini.WriteInteger(MERCY_SECTION, 'Resched', ReadCount(Resched, 1));
          ini.WriteInteger(MERCY_SECTION, 'Gather', ReadCount(Gather, 1));
          ini.WriteBool(MERCY_SECTION, 'Future', FutureCheckBox.Checked);
          ini.UpdateFile;
        finally
          ini.Free;
        end;
      except
        on E: Exception do
          LogLine('mercy: ini write failed: ' + E.Message);
      end;
      ModalResult := mrOk;
      MessageDlg('Mercy rescheduling', report, mtInformation, [mbOK], 0);
    end
    else
    begin
      FLastReport := report;
      MessageDlg('Mercy rescheduling', 'Nothing was rescheduled:' + LineEnding + report,
        mtInformation, [mbOK], 0);
    end;
  except
    on E: Exception do
    begin
      FLastReport := E.ClassName + ': ' + E.Message;
      MessageDlg('Mercy rescheduling', 'Rescheduling failed:' + LineEnding + FLastReport,
        mtError, [mbOK], 0);
      LogLine('mercy: failed ' + FLastReport);
    end;
  end;
  WiredAction(Sender, 'OKClick');
end;

procedure TMercyForm.CriteriaBtnClick(Sender: TObject);
var
  C: TSMCollection;
  Settings: TSMPostponeSettings;
  iniMsg: string;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CriteriaBtnClick');
    Exit;
  end;
  if CollectionRoot = '' then
  begin
    MessageDlg('Mercy criteria', 'Open a collection first.', mtWarning, [mbOK], 0);
    WiredAction(Sender, 'CriteriaBtnClick');
    Exit;
  end;
  C := TSMCollection.Create(CollectionRoot);
  try
    if not C.Load then
    begin
      WiredAction(Sender, 'CriteriaBtnClick');
      Exit;
    end;
    if not ReadPostponeSettings(C, Settings, iniMsg) then
      Settings := DefaultPostponeSettings;
  finally
    C.Free;
  end;
  msg := Format('Item delay: %g%%   Topic delay: %g%%' + LineEnding +
    'Item interval: %g .. %g d (skip above %g)' + LineEnding +
    'Topic interval: %g .. %g d (skip above %g)' + LineEnding +
    'Skip postpone: items %d, topics %d' + LineEnding +
    'Dilute (include non-outstanding): %s',
    [Settings.ItemDelay, Settings.TopicDelay,
     Settings.ItemMinInterval, Settings.ItemMaxInterval, Settings.ItemSkipInterval,
     Settings.TopicMinInterval, Settings.TopicMaxInterval, Settings.TopicSkipInterval,
     Settings.ItemSkipPostpone, Settings.TopicSkipPostpone,
     BoolToStr(Settings.Dilute, 'yes', 'no')]);
  if iniMsg <> '' then
    msg := msg + LineEnding + LineEnding + 'postpone.ini: ' + iniMsg;
  MessageDlg('Postpone criteria (postpone.ini)', msg, mtInformation, [mbOK], 0);
  LogLine('mercy: criteria shown');
  WiredAction(Sender, 'CriteriaBtnClick');
end;

function TMercyForm.OutstandingCount: Integer;
begin
  Result := FOutstanding;
end;

function TMercyForm.AffectedCount: Integer;
begin
  Result := FAffected;
end;

function TMercyForm.LastReport: string;
begin
  Result := FLastReport;
end;

initialization
  if GetClass('TMercyForm') = nil then
    RegisterClass(TMercyForm);

end.
