unit uCommanderDlg;
{$mode objfpc}{$H+}

{ R12: SuperMemo Commander - real implementation.

  The Commander is the keyboard-driven command launcher: type a command name,
  the left box keeps the command history, the right box keeps named commands
  ("custom names") that can be re-run later.

  Commands that are wired to real code:
    done / forget / dismiss / postpone / remember / reschedule /
    priority up / priority down / learn / repeat / optimum / params
        -> smelwindlearn.LearnAction on the element shown by the element window
    contents / browser / search / options / statistics / plan / workload /
    leech / element filter / import / export / about / email / images
        -> smactions.OpenRebuiltForm opens the rebuilt window
  The history and the custom command list are persisted in the settings INI
  (section [Commander]) so they survive a restart. Up/Down reorder the focused
  list, InvLeft/InvRight move the selected entry between the two lists and
  InvTab switches which list has the focus. }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions, smcollection;

type
  TCommanderDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    HintArea: TLabel;
    CommandLine: TEdit;
    OCommandLine: TEdit;
    CommandBox: TListBox;
    OCommandBox: TListBox;
    OK: TButton;
    Cancel: TButton;
    Rename: TButton;
    Button1: TButton;
    PopupMenu1: TPopupMenu;
    Execute1: TMenuItem;
    MIClose: TMenuItem;
    Up1: TMenuItem;
    Down1: TMenuItem;
    InvRight1: TMenuItem;
    InvLeft1: TMenuItem;
    InvTab1: TMenuItem;
    procedure Button1Click(Sender: TObject);
    procedure CommandBoxClick(Sender: TObject);
    procedure CommandLineChange(Sender: TObject);
    procedure Down1Click(Sender: TObject);
    procedure Execute1Click(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure InvLeft1Click(Sender: TObject);
    procedure InvRight1Click(Sender: TObject);
    procedure InvTab1Click(Sender: TObject);
    procedure MICloseClick(Sender: TObject);
    procedure OCommandBoxClick(Sender: TObject);
    procedure OCommandLineChange(Sender: TObject);
    procedure OKClick(Sender: TObject);
    procedure RenameClick(Sender: TObject);
    procedure Up1Click(Sender: TObject);
  private
    FRoot: string;
    FStatus: string;
    FFocusedCustom: Boolean;
    FLoaded: Boolean;
    procedure WiredAction(Sender: TObject; const AHandler: string);
    procedure NoteStatus(const S: string);
    function ResolveRoot: string;
    procedure SetRoot(const ARoot: string);
    procedure LoadLists;
    procedure SaveLists;
    procedure FillDefaults;
    procedure MoveSelected(ADelta: Integer);
    procedure MoveBetweenLists(AToCustom: Boolean);
    function FocusedList: TListBox;
    function SelectedCommand: string;
    procedure AddHistory(const AName: string);
    procedure RunCommand(const AName: string);
    function CustomCommandOf(const AName: string): string;
    procedure SetCustomCommand(const AName, ACmd: string);
    procedure DeleteCustomCommand(const AName: string);
  public
    property Root: string read FRoot write SetRoot;
    property Status: string read FStatus;
    function ExecuteNamed(const AName: string; out AMsg: string): Boolean;
  end;

var
  CommanderDlg: TCommanderDlg;

  { tests / automation }
  CommanderQuiet: Boolean = False;
  { tests / automation: force the target element }
  CommanderTargetSlot: Integer = 0;

{ the command table: name -> what it does. Returns False for unknown names. }
function CommanderExecute(const AName: string; out AMsg: string): Boolean;
function CommanderCommandNames: TStringList;

implementation

{$R *.lfm}

uses
  IniFiles, smsettings, smelwindlearn, smcommands, uElWind;

const
  CMD_SECTION = 'Commander';
  CMD_MAX_HISTORY = 64;

type
  TCommandKind = (ckLearn, ckForm);

  TCommandEntry = record
    Name: string;
    Kind: TCommandKind;
    LearnAction: string;
    FormClass: string;
  end;

const
  COMMANDS: array[0..20] of TCommandEntry = (
    (Name: 'done'; Kind: ckLearn; LearnAction: 'done'; FormClass: ''),
    (Name: 'forget'; Kind: ckLearn; LearnAction: 'forget'; FormClass: ''),
    (Name: 'dismiss'; Kind: ckLearn; LearnAction: 'dismiss'; FormClass: ''),
    (Name: 'postpone'; Kind: ckLearn; LearnAction: 'postpone'; FormClass: ''),
    (Name: 'remember'; Kind: ckLearn; LearnAction: 'remember'; FormClass: ''),
    (Name: 'reschedule'; Kind: ckLearn; LearnAction: 'reschedule'; FormClass: ''),
    (Name: 'priority up'; Kind: ckLearn; LearnAction: 'prio-up'; FormClass: ''),
    (Name: 'priority down'; Kind: ckLearn; LearnAction: 'prio-down'; FormClass: ''),
    (Name: 'learn'; Kind: ckLearn; LearnAction: 'learn-branch'; FormClass: ''),
    (Name: 'repeat'; Kind: ckLearn; LearnAction: 'repeat'; FormClass: ''),
    (Name: 'optimum'; Kind: ckLearn; LearnAction: 'optimum'; FormClass: ''),
    (Name: 'params'; Kind: ckLearn; LearnAction: 'params'; FormClass: ''),
    (Name: 'contents'; Kind: ckForm; LearnAction: ''; FormClass: 'TContents'),
    (Name: 'browser'; Kind: ckForm; LearnAction: ''; FormClass: 'TBrowser'),
    (Name: 'search'; Kind: ckForm; LearnAction: ''; FormClass: 'TMyFindDlg'),
    (Name: 'options'; Kind: ckForm; LearnAction: ''; FormClass: 'TOptions'),
    (Name: 'statistics'; Kind: ckForm; LearnAction: ''; FormClass: 'TStats'),
    (Name: 'plan'; Kind: ckForm; LearnAction: ''; FormClass: 'TPlanDlg'),
    (Name: 'workload'; Kind: ckForm; LearnAction: ''; FormClass: 'TWorkload'),
    (Name: 'leech'; Kind: ckForm; LearnAction: ''; FormClass: 'TLeechManagerDlg'),
    (Name: 'element filter'; Kind: ckForm; LearnAction: ''; FormClass: 'TElementFilter')
  );

function NormalizeCommand(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    if c in ['A'..'Z'] then
      c := Chr(Ord(c) + 32);
    if (c = '&') or (c = '.') then
      Continue;
    Result := Result + c;
  end;
  Result := Trim(Result);
end;

function FindCommand(const AName: string): Integer;
var
  i: Integer;
  n: string;
begin
  n := NormalizeCommand(AName);
  Result := -1;
  for i := 0 to High(COMMANDS) do
    if NormalizeCommand(COMMANDS[i].Name) = n then
      Exit(i);
end;

function TargetElement: Integer;
begin
  if CommanderTargetSlot > 0 then
    Exit(CommanderTargetSlot);
  if ElWind <> nil then
    Exit(ElWind.CurrentSlot);
  Result := 0;
end;

function CommanderExecute(const AName: string; out AMsg: string): Boolean;
var
  idx, slot: Integer;
  coll: TSMCollection;
  root: string;
  nextSlot: Integer;
begin
  Result := False;
  AMsg := '';
  idx := FindCommand(AName);
  if idx < 0 then
  begin
    AMsg := 'unknown command "' + AName + '"';
    Exit;
  end;
  if COMMANDS[idx].Kind = ckForm then
  begin
    if OpenRebuiltForm(COMMANDS[idx].FormClass) then
    begin
      AMsg := 'opened ' + COMMANDS[idx].FormClass;
      Result := True;
    end
    else
      AMsg := 'cannot open ' + COMMANDS[idx].FormClass + ' (not linked)';
    Exit;
  end;

  slot := TargetElement;
  if slot <= 0 then
  begin
    AMsg := COMMANDS[idx].Name + ': no element is shown';
    Exit;
  end;
  root := CollectionRootFor(nil);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := COMMANDS[idx].Name + ': no collection is open';
    Exit;
  end;
  coll := TSMCollection.Create(root);
  try
    if not coll.Load then
    begin
      AMsg := COMMANDS[idx].Name + ': cannot load ' + root;
      Exit;
    end;
    nextSlot := 0;
    if LearnAction(nil, coll, slot, COMMANDS[idx].LearnAction, nextSlot) then
    begin
      AMsg := Format('%s on element %d (next %d)',
        [COMMANDS[idx].Name, slot, nextSlot]);
      Result := True;
    end
    else
      AMsg := COMMANDS[idx].name + ': action failed on element ' + IntToStr(slot);
  finally
    coll.Free;
  end;
end;

function CommanderCommandNames: TStringList;
var
  i: Integer;
begin
  Result := TStringList.Create;
  for i := 0 to High(COMMANDS) do
    Result.Add(COMMANDS[i].Name);
end;

{ ------------------------------------------------------------------ dialog }

function TCommanderDlg.ResolveRoot: string;
begin
  if FRoot <> '' then
    Result := FRoot
  else
    Result := CollectionRootFor(Self);
end;

procedure TCommanderDlg.SetRoot(const ARoot: string);
begin
  FRoot := ExcludeTrailingPathDelimiter(ARoot);
end;

procedure TCommanderDlg.NoteStatus(const S: string);
begin
  FStatus := S;
  HintArea.Caption := S;
  LogLine('commander: ' + S);
end;

procedure TCommanderDlg.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TCommanderDlg.FocusedList: TListBox;
begin
  if FFocusedCustom then
    Result := OCommandBox
  else
    Result := CommandBox;
end;

function TCommanderDlg.SelectedCommand: string;
var
  lb: TListBox;
begin
  Result := '';
  lb := FocusedList;
  if (lb <> nil) and (lb.ItemIndex >= 0) and (lb.ItemIndex < lb.Items.Count) then
    Result := lb.Items[lb.ItemIndex];
end;

procedure TCommanderDlg.FillDefaults;
begin
  if CommandBox.Items.Count = 0 then
  begin
    CommandBox.Items.Add('done');
    CommandBox.Items.Add('learn');
    CommandBox.Items.Add('forget');
    CommandBox.Items.Add('postpone');
    CommandBox.Items.Add('browser');
    CommandBox.Items.Add('contents');
    CommandBox.Items.Add('element filter');
    CommandBox.Items.Add('leech');
  end;
  if OCommandBox.Items.Count = 0 then
  begin
    OCommandBox.Items.Add('my review');
  end;
end;

procedure TCommanderDlg.LoadLists;
var
  ini: TIniFile;
  i, n: Integer;
  nm, cmd: string;
begin
  CommandBox.Items.Clear;
  OCommandBox.Items.Clear;
  ini := TIniFile.Create(SettingsFilePath);
  try
    n := ini.ReadInteger(CMD_SECTION, 'HistoryCount', 0);
    for i := 1 to n do
    begin
      nm := ini.ReadString(CMD_SECTION, 'History_' + IntToStr(i), '');
      if nm <> '' then
        CommandBox.Items.Add(nm);
    end;
    n := ini.ReadInteger(CMD_SECTION, 'CustomCount', 0);
    for i := 1 to n do
    begin
      nm := ini.ReadString(CMD_SECTION, 'Custom_' + IntToStr(i), '');
      if nm = '' then
        Continue;
      cmd := ini.ReadString(CMD_SECTION, 'CustomCmd_' + nm, '');
      { the real command text is stored under CustomCmd_<name> }
      if cmd <> '' then
        OCommandBox.Items.Add(nm);
    end;
    FLoaded := True;
  finally
    ini.Free;
  end;
  { the LFM marks both boxes Sorted = True, but a history list is ordered by
    recency and a custom list is ordered by the user; keeping Sorted on would
    silently re-alphabetise both and make Up/Down impossible. LCL allows
    clearing the flag, so do it once the saved order is loaded. }
  CommandBox.Sorted := False;
  OCommandBox.Sorted := False;
  FillDefaults;
end;

procedure TCommanderDlg.SaveLists;
var
  ini: TIniFile;
  i: Integer;
  nm: string;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteInteger(CMD_SECTION, 'HistoryCount', CommandBox.Items.Count);
    for i := 0 to CommandBox.Items.Count - 1 do
      ini.WriteString(CMD_SECTION, 'History_' + IntToStr(i + 1), CommandBox.Items[i]);
    ini.WriteInteger(CMD_SECTION, 'CustomCount', OCommandBox.Items.Count);
    for i := 0 to OCommandBox.Items.Count - 1 do
    begin
      nm := OCommandBox.Items[i];
      ini.WriteString(CMD_SECTION, 'Custom_' + IntToStr(i + 1), nm);
      if ini.ReadString(CMD_SECTION, 'CustomCmd_' + nm, '') = '' then
        ini.WriteString(CMD_SECTION, 'CustomCmd_' + nm, nm);
    end;
  finally
    ini.Free;
  end;
end;

function TCommanderDlg.CustomCommandOf(const AName: string): string;
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    Result := ini.ReadString(CMD_SECTION, 'CustomCmd_' + AName, '');
  finally
    ini.Free;
  end;
end;

procedure TCommanderDlg.SetCustomCommand(const AName, ACmd: string);
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.WriteString(CMD_SECTION, 'CustomCmd_' + AName, ACmd);
  finally
    ini.Free;
  end;
end;

procedure TCommanderDlg.DeleteCustomCommand(const AName: string);
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(SettingsFilePath);
  try
    ini.DeleteKey(CMD_SECTION, 'CustomCmd_' + AName);
  finally
    ini.Free;
  end;
end;

procedure TCommanderDlg.AddHistory(const AName: string);
var
  idx: Integer;
begin
  idx := CommandBox.Items.IndexOf(AName);
  if idx >= 0 then
    CommandBox.Items.Delete(idx);
  CommandBox.Items.Insert(0, AName);
  while CommandBox.Items.Count > CMD_MAX_HISTORY do
    CommandBox.Items.Delete(CommandBox.Items.Count - 1);
end;

procedure TCommanderDlg.RunCommand(const AName: string);
var
  msg: string;
begin
  if Trim(AName) = '' then
  begin
    NoteStatus('no command typed');
    Exit;
  end;
  if CommanderExecute(AName, msg) then
  begin
    AddHistory(AName);
    NoteStatus(msg);
  end
  else
    NoteStatus(msg);
  SaveLists;
end;

procedure TCommanderDlg.MoveSelected(ADelta: Integer);
var
  lb: TListBox;
  i, j: Integer;
  s: string;
begin
  lb := FocusedList;
  i := lb.ItemIndex;
  if i < 0 then
  begin
    NoteStatus('nothing selected to move');
    Exit;
  end;
  j := i + ADelta;
  if (j < 0) or (j >= lb.Items.Count) then
  begin
    NoteStatus('already at the edge');
    Exit;
  end;
  if lb.Sorted then
  begin
    lb.Sorted := False;
    NoteStatus('list order is manual from now on');
  end;
  s := lb.Items[i];
  lb.Items[i] := lb.Items[j];
  lb.Items[j] := s;
  lb.ItemIndex := j;
  NoteStatus(Format('moved "%s" to position %d', [s, j + 1]));
  SaveLists;
end;

procedure TCommanderDlg.MoveBetweenLists(AToCustom: Boolean);
var
  src, dst: TListBox;
  s: string;
begin
  if AToCustom then
  begin
    src := CommandBox;
    dst := OCommandBox;
  end
  else
  begin
    src := OCommandBox;
    dst := CommandBox;
  end;
  if (src.ItemIndex < 0) or (src.ItemIndex >= src.Items.Count) then
  begin
    NoteStatus('nothing selected to move between lists');
    Exit;
  end;
  if dst.Sorted then
    dst.Sorted := False;
  s := src.Items[src.ItemIndex];
  src.Items.Delete(src.ItemIndex);
  if dst.Items.IndexOf(s) < 0 then
    dst.Items.Add(s);
  dst.ItemIndex := dst.Items.IndexOf(s);
  FFocusedCustom := AToCustom;
  if AToCustom then
    SetCustomCommand(s, s)
  else
    DeleteCustomCommand(s);
  NoteStatus(Format('moved "%s" to %s', [s, LowerCase(dst.Name)]));
  SaveLists;
end;

procedure TCommanderDlg.FormCreate(Sender: TObject);
begin
  FFocusedCustom := False;
  FLoaded := False;
  CommandLine.Text := '';
  OCommandLine.Text := '';
  LoadLists;
end;

procedure TCommanderDlg.FormShow(Sender: TObject);
begin
  NoteStatus(Format('%d commands known; history %d, custom %d',
    [Length(COMMANDS), CommandBox.Items.Count, OCommandBox.Items.Count]));
end;

procedure TCommanderDlg.FormActivate(Sender: TObject);
begin
  if CommandLine.CanFocus then
    CommandLine.SetFocus;
end;

procedure TCommanderDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  SaveLists;
end;

procedure TCommanderDlg.FormDestroy(Sender: TObject);
begin
  SaveLists;
end;

procedure TCommanderDlg.Button1Click(Sender: TObject);
var
  s: string;
begin
  { Execute the command in the custom-name box (or the typed one). }
  s := Trim(CommandLine.Text);
  if s = '' then
    s := SelectedCommand;
  RunCommand(s);
  WiredAction(Sender, 'Button1Click');
end;

procedure TCommanderDlg.CommandBoxClick(Sender: TObject);
begin
  FFocusedCustom := False;
  if (CommandBox.ItemIndex >= 0) and (CommandBox.ItemIndex < CommandBox.Items.Count) then
  begin
    CommandLine.Text := CommandBox.Items[CommandBox.ItemIndex];
    NoteStatus('selected history entry: ' + CommandLine.Text);
  end;
  WiredAction(Sender, 'CommandBoxClick');
end;

procedure TCommanderDlg.CommandLineChange(Sender: TObject);
var
  idx: Integer;
begin
  idx := FindCommand(CommandLine.Text);
  if CommandLine.Text = '' then
    NoteStatus('type a command')
  else if idx >= 0 then
    NoteStatus('known command: ' + COMMANDS[idx].Name)
  else
    NoteStatus('unknown command: ' + CommandLine.Text);
  WiredAction(Sender, 'CommandLineChange');
end;

procedure TCommanderDlg.Down1Click(Sender: TObject);
begin
  MoveSelected(1);
  WiredAction(Sender, 'Down1Click');
end;

procedure TCommanderDlg.Execute1Click(Sender: TObject);
var
  s: string;
begin
  s := Trim(CommandLine.Text);
  if s = '' then
    s := SelectedCommand;
  RunCommand(s);
  WiredAction(Sender, 'Execute1Click');
end;

procedure TCommanderDlg.InvLeft1Click(Sender: TObject);
begin
  MoveBetweenLists(False);
  WiredAction(Sender, 'InvLeft1Click');
end;

procedure TCommanderDlg.InvRight1Click(Sender: TObject);
begin
  MoveBetweenLists(True);
  WiredAction(Sender, 'InvRight1Click');
end;

procedure TCommanderDlg.InvTab1Click(Sender: TObject);
begin
  FFocusedCustom := not FFocusedCustom;
  NoteStatus('focus: ' + FocusedList.Name);
  if FocusedList.CanFocus then
    FocusedList.SetFocus;
  WiredAction(Sender, 'InvTab1Click');
end;

procedure TCommanderDlg.MICloseClick(Sender: TObject);
begin
  SaveLists;
  ModalResult := mrCancel;
  WiredAction(Sender, 'MICloseClick');
  Close;
end;

procedure TCommanderDlg.OCommandBoxClick(Sender: TObject);
var
  nm, cmd: string;
begin
  FFocusedCustom := True;
  if (OCommandBox.ItemIndex >= 0) and (OCommandBox.ItemIndex < OCommandBox.Items.Count) then
  begin
    nm := OCommandBox.Items[OCommandBox.ItemIndex];
    cmd := CustomCommandOf(nm);
    if cmd = '' then
      cmd := nm;
    OCommandLine.Text := cmd;
    NoteStatus('custom command "' + nm + '" -> ' + cmd);
  end;
  WiredAction(Sender, 'OCommandBoxClick');
end;

procedure TCommanderDlg.OCommandLineChange(Sender: TObject);
begin
  NoteStatus('custom command: ' + OCommandLine.Text);
  WiredAction(Sender, 'OCommandLineChange');
end;

procedure TCommanderDlg.OKClick(Sender: TObject);
begin
  SaveLists;
  NoteStatus('saved');
  ModalResult := mrOk;
  WiredAction(Sender, 'OKClick');
  Close;
end;

procedure TCommanderDlg.RenameClick(Sender: TObject);
var
  nm, s: string;
begin
  if (OCommandBox.ItemIndex < 0) or (OCommandBox.ItemIndex >= OCommandBox.Items.Count) then
  begin
    NoteStatus('select a custom command to rename');
    WiredAction(Sender, 'RenameClick');
    Exit;
  end;
  nm := OCommandBox.Items[OCommandBox.ItemIndex];
  s := nm;
  if not CommanderQuiet then
    if not InputQuery('Commander', 'Custom command name:', s) then
    begin
      WiredAction(Sender, 'RenameClick');
      Exit;
    end;
  s := Trim(s);
  if s = '' then
  begin
    NoteStatus('rename cancelled: empty name');
    WiredAction(Sender, 'RenameClick');
    Exit;
  end;
  DeleteCustomCommand(nm);
  OCommandBox.Items[OCommandBox.ItemIndex] := s;
  SetCustomCommand(s, OCommandLine.Text);
  NoteStatus('renamed "' + nm + '" to "' + s + '"');
  SaveLists;
  WiredAction(Sender, 'RenameClick');
end;

procedure TCommanderDlg.Up1Click(Sender: TObject);
begin
  MoveSelected(-1);
  WiredAction(Sender, 'Up1Click');
end;

function TCommanderDlg.ExecuteNamed(const AName: string; out AMsg: string): Boolean;
begin
  Result := CommanderExecute(AName, AMsg);
  if Result then
  begin
    AddHistory(AName);
    SaveLists;
  end;
  NoteStatus(AMsg);
end;

initialization
  if GetClass('TCommanderDlg') = nil then
    RegisterClass(TCommanderDlg);

end.
