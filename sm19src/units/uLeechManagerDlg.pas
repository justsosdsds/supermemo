unit uLeechManagerDlg;
{$mode objfpc}{$H+}

{ R12: Leech manager ("Leech Alert!") - real implementation.

  A leech is an element that keeps failing. The only durable per-element
  evidence of failure is info\RepetitionHistory.dat (39 bytes/record):
      +0  i32  element id (= 1-based slot)
      +4  u16  rep number
      +6  u16  lapses
      +10 f64  when
  lapses is a running counter inside the history, so the lapses of an element
  is the maximum over its records (the last record carries the running total,
  the maximum also survives a reset that would zero the last record).

  Everything this dialog offers is a real write:
    Forget      smelwindlearn.LearnAction(LRN_ACT_FORGET)   resets schedule
    Dismiss     smelwindlearn.LearnAction(LRN_ACT_DISMISS)  pushes due date out
    Delete      smelementops.DeleteElement                  marks the slot dead
    Postpone    smcommands.Reschedule                       new interval in days
    Reschedule  smelwindlearn.LearnReschedule               interactive interval
    Bad..Great  smelwindlearn.LearnGrade                    real SM scheduling
    ShowAnswer  smelwindlearn.LearnShowPanels               reveals grade panel
    Edit        opens the rebuilt element data window
    Params      smelwindlearn.LearnAction(LRN_ACT_PARAMS)
    SaveLayout  smsettings.SaveFormToIni
  The three check boxes and the postpone interval are persisted in the
  settings INI and are read back on FormShow. }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TLeechManagerDlg = class(TForm)
    Label2: TLabel;
    ChooseInterval: TSpeedButton;
    LapsesPaintBox: TPaintBox;
    LapsesLabel: TLabel;
    IntervalPaintBox: TPaintBox;
    IntervalLabel: TLabel;
    EditBtn: TBitBtn;
    Forget: TBitBtn;
    Dismiss: TBitBtn;
    Delete: TBitBtn;
    Postpone: TBitBtn;
    Reschedule: TBitBtn;
    Continue: TBitBtn;
    ParamsBtn: TBitBtn;
    ShowAnswer: TBitBtn;
    Great: TBitBtn;
    Good: TBitBtn;
    Pass: TBitBtn;
    Fail: TBitBtn;
    Bad: TBitBtn;
    PostponeIntervalEdit: TEdit;
    HelpBtn: TBitBtn;
    SaveLayout: TBitBtn;
    AutoPostponeBox: TCheckBox;
    AutoForgetBox: TCheckBox;
    UseSemiLeechesBox: TCheckBox;
    procedure AutoForgetBoxClick(Sender: TObject);
    procedure AutoPostponeBoxClick(Sender: TObject);
    procedure BadClick(Sender: TObject);
    procedure ChooseIntervalClick(Sender: TObject);
    procedure ContinueClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure DismissClick(Sender: TObject);
    procedure EditBtnClick(Sender: TObject);
    procedure FailClick(Sender: TObject);
    procedure ForgetClick(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
    procedure FormCreate(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure FormShow(Sender: TObject);
    procedure GoodClick(Sender: TObject);
    procedure GreatClick(Sender: TObject);
    procedure LapsesPaintBoxPaint(Sender: TObject);
    procedure ParamsBtnClick(Sender: TObject);
    procedure PassClick(Sender: TObject);
    procedure PostponeClick(Sender: TObject);
    procedure RescheduleClick(Sender: TObject);
    procedure SaveLayoutClick(Sender: TObject);
    procedure ShowAnswerClick(Sender: TObject);
    procedure UseSemiLeechesBoxClick(Sender: TObject);
  private
    FRoot: string;
    FSlot: Integer;
    FLapses: Integer;
    FHistCount: Integer;
    FStatus: string;
    FBusy: Boolean;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure NoteStatus(const S: string);
    function ResolveRoot: string;
    procedure SetRoot(const ARoot: string);
    function LoadColl(out AColl: TSMCollection; out AMsg: string): Boolean;
    function TargetSlot: Integer;
    function LoadOptions: Boolean;
    procedure SaveOptions;
    function PostponeDays: Integer;
    function UiForm: TForm;
    procedure RefreshFromElement;
    procedure ApplyGrade(AGrade: Integer);
    procedure RunLearnAction(const AAction: string);
    procedure AskAndSetInterval;
    function Threshold: Integer;
  public
    property Root: string read FRoot write SetRoot;
    property Status: string read FStatus;
    { the element currently managed (0 = none) }
    function TargetSlotValue: Integer;
    function SelectElement(ASlot: Integer): Boolean;
  end;

var
  LeechManagerDlg: TLeechManagerDlg;

  { tests / automation: force the target element instead of ElWind.CurrentSlot }
  LeechTargetSlot: Integer = 0;
  { tests / automation: no modal boxes }
  LeechQuiet: Boolean = False;

function LeechThresholdFor(ASemiLeeches: Boolean): Integer;
function LeechHistoryOf(const ARoot: string; ASlot: Integer;
  out Lapses, HistCount, MaxReps: Integer; out Msg: string): Boolean;
function LeechScan(const ARoot: string; AMinLapses: Integer;
  out Slots: TIntArray; out Msg: string): Boolean;

implementation

{$R *.lfm}

uses
  IniFiles, smsettings, smnumcodec, smelwindlearn, smcommands, smelementops,
  smpriority, uElWind;

const
  LEECH_SECTION = 'LeechManager';
  LEECH_THRESHOLD = 5;
  LEECH_SEMI_THRESHOLD = 3;
  LEECH_POSTPONE_DEFAULT = 30;
  LEECH_HISTORY_SIZE = 39;
  LEECH_HISTORY_ID = 0;
  LEECH_HISTORY_REP = 4;
  LEECH_HISTORY_LAPSES = 6;
  LEECH_HISTORY_WHEN = 10;

function LeechThresholdFor(ASemiLeeches: Boolean): Integer;
begin
  if ASemiLeeches then
    Result := LEECH_SEMI_THRESHOLD
  else
    Result := LEECH_THRESHOLD;
end;

function LHGetI32(const D: TBytes; Off: Integer): LongInt;
begin
  Result := 0;
  if (Off < 0) or (Off + 4 > Length(D)) then
    Exit;
  Result := LongInt(D[Off]) or (LongInt(D[Off + 1]) shl 8) or
    (LongInt(D[Off + 2]) shl 16) or (LongInt(D[Off + 3]) shl 24);
end;

function LHGetU16(const D: TBytes; Off: Integer): Word;
begin
  Result := 0;
  if (Off < 0) or (Off + 2 > Length(D)) then
    Exit;
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function LHReadFile(const APath: string; out AData: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(AData, 0);
  if not FileExists(APath) then
    Exit;
  try
    fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      SetLength(AData, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(AData[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function LeechHistoryPath(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim +
    'RepetitionHistory.dat';
end;

function LeechHistoryOf(const ARoot: string; ASlot: Integer;
  out Lapses, HistCount, MaxReps: Integer; out Msg: string): Boolean;
var
  data: TBytes;
  i, n, id: Integer;
begin
  Result := False;
  Lapses := 0;
  HistCount := 0;
  MaxReps := 0;
  Msg := '';
  if not LHReadFile(LeechHistoryPath(ARoot), data) then
  begin
    Msg := 'no repetition history: ' + LeechHistoryPath(ARoot);
    Exit;
  end;
  n := Length(data) div LEECH_HISTORY_SIZE;
  for i := 0 to n - 1 do
  begin
    id := LHGetI32(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_ID);
    if id <> ASlot then
      Continue;
    Inc(HistCount);
    if LHGetU16(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_LAPSES) > Lapses then
      Lapses := LHGetU16(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_LAPSES);
    if LHGetU16(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_REP) > MaxReps then
      MaxReps := LHGetU16(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_REP);
  end;
  Result := True;
end;

function LeechScan(const ARoot: string; AMinLapses: Integer;
  out Slots: TIntArray; out Msg: string): Boolean;
var
  coll: TSMCollection;
  data: TBytes;
  i, n, id, laps: Integer;
  best: array of Integer;
  slot: Integer;
begin
  Result := False;
  Slots := nil;
  Msg := '';
  coll := TSMCollection.Create(ARoot);
  try
    if not coll.Load then
    begin
      Msg := 'cannot load collection ' + ARoot;
      Exit;
    end;
    SetLength(best, Length(coll.Elements) + 1);
    for i := 0 to High(best) do
      best[i] := 0;
    if LHReadFile(LeechHistoryPath(ARoot), data) then
    begin
      n := Length(data) div LEECH_HISTORY_SIZE;
      for i := 0 to n - 1 do
      begin
        id := LHGetI32(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_ID);
        if (id < 1) or (id > High(best)) then
          Continue;
        laps := LHGetU16(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_LAPSES);
        if laps > best[id] then
          best[id] := laps;
      end;
    end;
    for slot := 1 to High(best) do
      if best[slot] >= AMinLapses then
      begin
        SetLength(Slots, Length(Slots) + 1);
        Slots[High(Slots)] := slot;
      end;
    Result := True;
  finally
    coll.Free;
  end;
end;

function BoolToStr2(AValue: Boolean): string; forward;

{ ------------------------------------------------------------------ dialog }

function TLeechManagerDlg.ResolveRoot: string;
begin
  if FRoot <> '' then
    Result := FRoot
  else
    Result := CollectionRootFor(Self);
end;

procedure TLeechManagerDlg.SetRoot(const ARoot: string);
begin
  FRoot := ExcludeTrailingPathDelimiter(ARoot);
end;

function TLeechManagerDlg.LoadColl(out AColl: TSMCollection; out AMsg: string): Boolean;
var
  cr: string;
begin
  Result := False;
  AColl := nil;
  AMsg := '';
  cr := ResolveRoot;
  if (cr = '') or (not DirectoryExists(cr)) then
  begin
    AMsg := 'no collection is open (root="' + cr + '")';
    Exit;
  end;
  AColl := TSMCollection.Create(cr);
  if not AColl.Load then
  begin
    AMsg := 'cannot load collection: ' + cr;
    AColl.Free;
    AColl := nil;
    Exit;
  end;
  Result := True;
end;

function TLeechManagerDlg.TargetSlot: Integer;
begin
  if LeechTargetSlot > 0 then
    Exit(LeechTargetSlot);
  if FSlot > 0 then
    Exit(FSlot);
  if ElWind <> nil then
    Exit(ElWind.CurrentSlot);
  Result := 0;
end;

function TLeechManagerDlg.TargetSlotValue: Integer;
begin
  Result := TargetSlot;
end;

function TLeechManagerDlg.Threshold: Integer;
begin
  Result := LeechThresholdFor(UseSemiLeechesBox.Checked);
end;

function TLeechManagerDlg.UiForm: TForm;
begin
  { quiet mode passes nil: smelwindlearn suppresses every dialog when AForm=nil }
  if LeechQuiet then
    Result := nil
  else
    Result := Self;
end;

function TLeechManagerDlg.PostponeDays: Integer;
begin
  Result := StrToIntDef(Trim(PostponeIntervalEdit.Text), LEECH_POSTPONE_DEFAULT);
  if Result < 1 then
    Result := 1;
  if Result > 36500 then
    Result := 36500;
end;

procedure TLeechManagerDlg.NoteStatus(const S: string);
begin
  FStatus := S;
  LogLine('leech: ' + S);
end;

procedure TLeechManagerDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TLeechManagerDlg.LoadOptions: Boolean;
var
  ini: TIniFile;
  d: Integer;
begin
  Result := False;
  ini := TIniFile.Create(SettingsFilePath);
  try
    AutoForgetBox.Checked := ini.ReadBool(LEECH_SECTION, 'AutoForget', False);
    AutoPostponeBox.Checked := ini.ReadBool(LEECH_SECTION, 'AutoPostpone', False);
    UseSemiLeechesBox.Checked := ini.ReadBool(LEECH_SECTION, 'UseSemiLeeches', False);
    d := ini.ReadInteger(LEECH_SECTION, 'PostponeDays', LEECH_POSTPONE_DEFAULT);
    if d < 1 then
      d := LEECH_POSTPONE_DEFAULT;
    PostponeIntervalEdit.Text := IntToStr(d);
    Result := True;
  finally
    ini.Free;
  end;
end;

procedure TLeechManagerDlg.SaveOptions;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteBool(LEECH_SECTION, 'AutoForget', AutoForgetBox.Checked);
    ini.WriteBool(LEECH_SECTION, 'AutoPostpone', AutoPostponeBox.Checked);
    ini.WriteBool(LEECH_SECTION, 'UseSemiLeeches', UseSemiLeechesBox.Checked);
    ini.WriteInteger(LEECH_SECTION, 'PostponeDays', PostponeDays);
  finally
    ini.Free;
  end;
end;

function TLeechManagerDlg.SelectElement(ASlot: Integer): Boolean;
var
  coll: TSMCollection;
  msg: string;
  lapses, cnt, reps: Integer;
  title: string;
begin
  Result := False;
  FSlot := ASlot;
  LeechTargetSlot := ASlot;
  if not LoadColl(coll, msg) then
  begin
    NoteStatus('SelectElement: ' + msg);
    Exit;
  end;
  try
    if (ASlot < 1) or (ASlot > Length(coll.Elements)) then
    begin
      NoteStatus('SelectElement: slot ' + IntToStr(ASlot) + ' out of range');
      Exit;
    end;
    title := coll.ElementText(ASlot);
    if not LeechHistoryOf(coll.Root, ASlot, lapses, cnt, reps, msg) then
    begin
      NoteStatus('SelectElement: ' + msg);
      lapses := 0;
      cnt := 0;
    end;
    FLapses := lapses;
    FHistCount := cnt;
    LapsesLabel.Caption := Format('Lapses: %d (hist %d, semi=%s, threshold %d)',
      [lapses, cnt, BoolToStr2(UseSemiLeechesBox.Checked), Threshold]);
    IntervalLabel.Caption := Format('Element %d: %s', [ASlot, title]);
    LapsesPaintBox.Invalidate;
    IntervalPaintBox.Invalidate;
    NoteStatus(Format('element %d "%s": lapses=%d hist=%d maxrep=%d',
      [ASlot, title, lapses, cnt, reps]));
    Result := True;
  finally
    coll.Free;
  end;
end;

function BoolToStr2(AValue: Boolean): string;
begin
  if AValue then
    Result := 'yes'
  else
    Result := 'no';
end;

procedure TLeechManagerDlg.RefreshFromElement;
begin
  if FSlot > 0 then
    SelectElement(FSlot);
end;

procedure TLeechManagerDlg.RunLearnAction(const AAction: string);
var
  coll: TSMCollection;
  msg, amsg: string;
  slot, nextSlot, ppos, ptotal: Integer;
  pct: Double;
begin
  slot := TargetSlot;
  if slot <= 0 then
  begin
    NoteStatus(AAction + ': no element selected');
    Exit;
  end;
  if not LoadColl(coll, msg) then
  begin
    NoteStatus(AAction + ': ' + msg);
    Exit;
  end;
  try
    nextSlot := 0;
    amsg := '';
    if AAction = LRN_ACT_DISMISS then
    begin
      if LearnAction(UiForm, coll, slot, LRN_ACT_DISMISS, nextSlot) then
        NoteStatus(Format('dismiss ok (slot %d)', [slot]))
      else
        NoteStatus('dismiss failed');
    end
    else if AAction = LRN_ACT_FORGET then
    begin
      if LearnAction(UiForm, coll, slot, LRN_ACT_FORGET, nextSlot) then
        NoteStatus(Format('forget ok (slot %d) - schedule reset', [slot]))
      else
        NoteStatus('forget failed');
    end
    else if AAction = LRN_ACT_PARAMS then
    begin
      if LearnAction(UiForm, coll, slot, LRN_ACT_PARAMS, nextSlot) then
        NoteStatus('params dialog handled');
    end
    else if AAction = LRN_ACT_PRIORITY then
    begin
      if LearnPriorityOf(coll, slot, ppos, ptotal, pct) then
        NoteStatus(Format('priority %d/%d (%.1f%%)', [ppos, ptotal, pct]));
    end
    else
      NoteStatus('unknown learn action ' + AAction);
    FSlot := slot;
  finally
    coll.Free;
  end;
  RefreshFromElement;
end;

procedure TLeechManagerDlg.ApplyGrade(AGrade: Integer);
var
  coll: TSMCollection;
  msg: string;
  slot: Integer;
  r: TLearnGradeResult;
begin
  slot := TargetSlot;
  if slot <= 0 then
  begin
    NoteStatus('grade: no element selected');
    Exit;
  end;
  if not LoadColl(coll, msg) then
  begin
    NoteStatus('grade: ' + msg);
    Exit;
  end;
  try
    r.NextSlot := 0;
    r.OK := False;
    if LearnGrade(UiForm, coll, slot, AGrade, r) then
      NoteStatus(Format('graded slot %d with %d -> next %d', [slot, AGrade, r.NextSlot]))
    else
      NoteStatus(Format('grade %d failed on slot %d', [AGrade, slot]));
    LearnRefresh(UiForm, coll, slot);
  finally
    coll.Free;
  end;
  FSlot := slot;
  RefreshFromElement;
end;

procedure TLeechManagerDlg.AskAndSetInterval;
var
  s: string;
  d: Integer;
begin
  d := PostponeDays;
  s := IntToStr(d);
  if not LeechQuiet then
    if not InputQuery('Leech manager', 'Postpone interval (days):', s) then
    begin
      WiredAction(nil, 'ChooseIntervalClick');
      Exit;
    end;
  d := StrToIntDef(Trim(s), d);
  if d < 1 then
    d := 1;
  PostponeIntervalEdit.Text := IntToStr(d);
  SaveOptions;
  NoteStatus(Format('postpone interval -> %d days', [d]));
end;

procedure TLeechManagerDlg.AutoForgetBoxClick(Sender: TObject);
begin
  SaveOptions;
  NoteStatus('auto-forget ' + BoolToStr2(AutoForgetBox.Checked));
  WiredAction(Sender, 'AutoForgetBoxClick');
end;

procedure TLeechManagerDlg.AutoPostponeBoxClick(Sender: TObject);
begin
  SaveOptions;
  NoteStatus('auto-postpone ' + BoolToStr2(AutoPostponeBox.Checked));
  WiredAction(Sender, 'AutoPostponeBoxClick');
end;

procedure TLeechManagerDlg.BadClick(Sender: TObject);
begin
  ApplyGrade(1);
  WiredAction(Sender, 'BadClick');
end;

procedure TLeechManagerDlg.ChooseIntervalClick(Sender: TObject);
begin
  AskAndSetInterval;
  WiredAction(Sender, 'ChooseIntervalClick');
end;

procedure TLeechManagerDlg.ContinueClick(Sender: TObject);
begin
  NoteStatus('continue learning');
  ModalResult := mrCancel;
  WiredAction(Sender, 'ContinueClick');
  Close;
end;

procedure TLeechManagerDlg.DeleteClick(Sender: TObject);
var
  coll: TSMCollection;
  msg: string;
  slot: Integer;
  res: TSMDeleteResult;
  answer: Boolean;
begin
  slot := TargetSlot;
  if slot <= 0 then
  begin
    NoteStatus('delete: no element selected');
    WiredAction(Sender, 'DeleteClick');
    Exit;
  end;
  answer := LeechQuiet;
  if not LeechQuiet then
    answer := MessageDlg('Leech manager',
      Format('Delete element %d?' + LineEnding + LineEnding +
        'This marks the element as deleted (it can be restored from the ' +
        'undo log).', [slot]), mtConfirmation, [mbYes, mbNo], 0) = mrYes;
  if answer then
  begin
    if not LoadColl(coll, msg) then
    begin
      NoteStatus('delete: ' + msg);
      WiredAction(Sender, 'DeleteClick');
      Exit;
    end;
    try
      res.Ok := False;
      if DeleteElement(coll, slot, res) then
      begin
        NoteStatus(Format('deleted slot %d (parent %d)', [slot, res.ParentSlot]));
        FSlot := 0;
        LapsesLabel.Caption := 'Element deleted';
        LapsesPaintBox.Invalidate;
        ModalResult := mrOk;
      end
      else
        NoteStatus('delete refused: ' + res.Message);
    finally
      coll.Free;
    end;
  end;
  WiredAction(Sender, 'DeleteClick');
end;

procedure TLeechManagerDlg.DismissClick(Sender: TObject);
begin
  RunLearnAction(LRN_ACT_DISMISS);
  WiredAction(Sender, 'DismissClick');
end;

procedure TLeechManagerDlg.EditBtnClick(Sender: TObject);
begin
  { the rebuilt element data window shows and edits the element fields }
  if not OpenRebuiltForm('TElDataWind') then
    NoteStatus('edit: TElDataWind is not registered');
  WiredAction(Sender, 'EditBtnClick');
end;

procedure TLeechManagerDlg.FailClick(Sender: TObject);
begin
  ApplyGrade(2);
  WiredAction(Sender, 'FailClick');
end;

procedure TLeechManagerDlg.ForgetClick(Sender: TObject);
begin
  RunLearnAction(LRN_ACT_FORGET);
  WiredAction(Sender, 'ForgetClick');
end;

procedure TLeechManagerDlg.FormCloseQuery(Sender: TObject; var ACanClose: Boolean);
begin
  ACanClose := True;
  SaveOptions;
end;

procedure TLeechManagerDlg.FormCreate(Sender: TObject);
begin
  FSlot := 0;
  FLapses := 0;
  FHistCount := 0;
  FBusy := False;
  PostponeIntervalEdit.Text := IntToStr(LEECH_POSTPONE_DEFAULT);
  LoadOptions;
end;

procedure TLeechManagerDlg.FormKeyDown(Sender: TObject; var AKey: Word;
  AShift: TShiftState);
begin
  case AKey of
    VK_ESCAPE:
      ContinueClick(Self);
    Ord('1'):
      BadClick(Self);
    Ord('2'):
      FailClick(Self);
    Ord('3'):
      PassClick(Self);
    Ord('4'):
      GoodClick(Self);
    Ord('5'):
      GreatClick(Self);
  end;
  AKey := 0;
  WiredAction(Sender, 'FormKeyDown');
end;

procedure TLeechManagerDlg.FormShow(Sender: TObject);
begin
  LoadOptions;
  if FSlot <= 0 then
    FSlot := TargetSlot;
  RefreshFromElement;
  if FSlot <= 0 then
    NoteStatus('no element to manage');
end;

procedure TLeechManagerDlg.GoodClick(Sender: TObject);
begin
  ApplyGrade(4);
  WiredAction(Sender, 'GoodClick');
end;

procedure TLeechManagerDlg.GreatClick(Sender: TObject);
begin
  ApplyGrade(5);
  WiredAction(Sender, 'GreatClick');
end;

procedure TLeechManagerDlg.LapsesPaintBoxPaint(Sender: TObject);
var
  data: TBytes;
  i, n, id, lapses, maxL, x, y, h, slot: Integer;
  vals: array of Integer;
  w: Integer;
  c: TCanvas;
  r: TRect;
begin
  c := LapsesPaintBox.Canvas;
  r := LapsesPaintBox.ClientRect;
  c.Brush.Color := clWhite;
  c.FillRect(r);
  c.Pen.Color := clSilver;
  c.Rectangle(r);
  slot := TargetSlot;
  if slot <= 0 then
    Exit;
  if not LHReadFile(LeechHistoryPath(ResolveRoot), data) then
    Exit;
  n := Length(data) div LEECH_HISTORY_SIZE;
  SetLength(vals, 0);
  for i := 0 to n - 1 do
  begin
    id := LHGetI32(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_ID);
    if id = slot then
    begin
      SetLength(vals, Length(vals) + 1);
      vals[High(vals)] := LHGetU16(data, i * LEECH_HISTORY_SIZE + LEECH_HISTORY_LAPSES);
    end;
  end;
  if Length(vals) = 0 then
  begin
    c.TextOut(4, 4, 'no repetition history for this element');
    Exit;
  end;
  maxL := 1;
  for i := 0 to High(vals) do
    if vals[i] > maxL then
      maxL := vals[i];
  w := r.Right - r.Left;
  if Length(vals) > 1 then
    w := (r.Right - r.Left) div Length(vals);
  c.Brush.Color := clNavy;
  for i := 0 to High(vals) do
  begin
    h := (r.Bottom - r.Top - 2) * vals[i] div maxL;
    if vals[i] > 0 then
      if h < 1 then
        h := 1;
    x := r.Left + i * w + 1;
    y := r.Bottom - 1 - h;
    c.Rectangle(x, y, x + Max(1, w - 2), r.Bottom - 1);
  end;
  c.TextOut(4, 2, Format('lapses max %d, records %d', [maxL, Length(vals)]));
end;

procedure TLeechManagerDlg.ParamsBtnClick(Sender: TObject);
begin
  RunLearnAction(LRN_ACT_PARAMS);
  WiredAction(Sender, 'ParamsBtnClick');
end;

procedure TLeechManagerDlg.PassClick(Sender: TObject);
begin
  ApplyGrade(3);
  WiredAction(Sender, 'PassClick');
end;

procedure TLeechManagerDlg.PostponeClick(Sender: TObject);
var
  coll: TSMCollection;
  msg, amsg: string;
  slot, days: Integer;
begin
  slot := TargetSlot;
  days := PostponeDays;
  if slot <= 0 then
  begin
    NoteStatus('postpone: no element selected');
    WiredAction(Sender, 'PostponeClick');
    Exit;
  end;
  if not LoadColl(coll, msg) then
  begin
    NoteStatus('postpone: ' + msg);
    WiredAction(Sender, 'PostponeClick');
    Exit;
  end;
  try
    amsg := '';
    if smcommands.Reschedule(coll, slot, days, amsg) then
      NoteStatus(Format('postponed slot %d by %d days: %s', [slot, days, amsg]))
    else
      NoteStatus('postpone failed: ' + amsg);
  finally
    coll.Free;
  end;
  FSlot := slot;
  SaveOptions;
  RefreshFromElement;
  WiredAction(Sender, 'PostponeClick');
end;

procedure TLeechManagerDlg.RescheduleClick(Sender: TObject);
var
  coll: TSMCollection;
  msg: string;
  slot: Integer;
  newInterval: Double;
begin
  slot := TargetSlot;
  if slot <= 0 then
  begin
    NoteStatus('reschedule: no element selected');
    WiredAction(Sender, 'RescheduleClick');
    Exit;
  end;
  if not LoadColl(coll, msg) then
  begin
    NoteStatus('reschedule: ' + msg);
    WiredAction(Sender, 'RescheduleClick');
    Exit;
  end;
  try
    newInterval := 0;
    if LeechQuiet then
    begin
      if LearnSetInterval(coll, slot, PostponeDays, msg) then
        NoteStatus(Format('reschedule (quiet) slot %d -> %d days', [slot, PostponeDays]))
      else
        NoteStatus('reschedule failed: ' + msg);
    end
    else if LearnReschedule(UiForm, coll, slot, newInterval) then
      NoteStatus(Format('reschedule slot %d -> %.4g days', [slot, newInterval]));
  finally
    coll.Free;
  end;
  FSlot := slot;
  RefreshFromElement;
  WiredAction(Sender, 'RescheduleClick');
end;

procedure TLeechManagerDlg.SaveLayoutClick(Sender: TObject);
begin
  SaveFormToIni(Self, 'TLeechManagerDlg');
  SaveOptions;
  NoteStatus('layout saved to ' + SettingsFilePath);
  if not LeechQuiet then
    MessageDlg('Leech manager', 'Window layout and options saved.',
      mtInformation, [mbOK], 0);
  WiredAction(Sender, 'SaveLayoutClick');
end;

procedure TLeechManagerDlg.ShowAnswerClick(Sender: TObject);
begin
  { reveal the grade panel: this is what "show answer" does in the learned
    material; the panels are the same ones the element window uses }
  LearnShowPanels(UiForm, True, True);
  NoteStatus('answer / grade panel shown');
  WiredAction(Sender, 'ShowAnswerClick');
end;

procedure TLeechManagerDlg.UseSemiLeechesBoxClick(Sender: TObject);
begin
  SaveOptions;
  NoteStatus(Format('semi-leeches %s -> threshold %d',
    [BoolToStr2(UseSemiLeechesBox.Checked), Threshold]));
  RefreshFromElement;
  WiredAction(Sender, 'UseSemiLeechesBoxClick');
end;

initialization
  if GetClass('TLeechManagerDlg') = nil then
    RegisterClass(TLeechManagerDlg);

end.
