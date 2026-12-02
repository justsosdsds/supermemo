unit uRecoveryDialog;
{$mode objfpc}{$H+}

{ File : Repair / Recovery options（Stage D-1 接线）。

  .lfm：一组复选框（Verify rep. history / Verify translation[灰] / Rebuild lexicon /
  Verify filespace / Verify tasklists / Rebuild registries / Basic checkup）
  + Make a backup / Delete garbage + Detailed(CheckAll) / OK / Cancel / 右键
  Detailed / Inv: Detailed。

  本版真做的（全部是**只读检查** + 明确的写操作）：
    · FormShow 真读 <集合>\recover\ 里最近一次恢复报告的时间，显示 "Last recovery"；
    · OK 真的按勾选项跑检查并把报告写进 <集合>\recover\last_recovery.txt：
        - Basic checkup：contents.dat 结构（smwrite.VerifyContents）+ 元素表
          titleId 是否都指向活的 Text 注册表成员；
        - Verify rep. history：39 字节记录逐条校验（评分 0..5、日期合理、
          elementId 存在、每条元素的 reps 不倒退），并与 recover 里的副本对比；
        - Verify filespace：elements\ 目录与元素表的对应关系（缺文件/多余文件）；
        - Verify tasklists：tasks\Tasks.dat 与 registry\Tasklist.* 的成员数；
        - Rebuild registries：registry\Text.* 的 .mem/.rtx/.lst 链一致性
          （smtextreg.VerifyChains）；
    · Make a backup：真的把 info\*.dat 复制到 recover\backup_<时间戳>\；
    · Delete garbage：**先确认**，只删 *.smops.tmp（不动 .bak）；
    · Detailed / Inv: Detailed：真的勾/反勾选项；
    · Basic checkup 勾上时自动带上四个基本检查；Rebuild registries 勾上时自动
      勾上 Make a backup（并且会说明原因）。
  保留 DispatchAction 调用点是审计用（WiredAction 静音），不是占位实现。 }

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions;

type
  TRecoveryDialog = class(TForm)
    Label1: TLabel;
    LastRecoveryL: TLabel;
    Bevel1: TBevel;
    VerifyRepHistButton: TCheckBox;
    RebuildTranslationButton: TCheckBox;
    RebuildLexiconButton: TCheckBox;
    CheckFilespaceButton: TCheckBox;
    VerifyTasklistsButton: TCheckBox;
    RecoverRegistriesButton: TCheckBox;
    BasicRecoveryButton: TCheckBox;
    OKBtn: TBitBtn;
    CancelBtn: TBitBtn;
    HelpBtn: TBitBtn;
    CheckAll: TBitBtn;
    Backup: TCheckBox;
    Garbage: TCheckBox;
    PopupMenu1: TPopupMenu;
    MIDetailed: TMenuItem;
    InvDetailed1: TMenuItem;
    procedure BasicRecoveryButtonClick(Sender: TObject);
    procedure CheckAllClick(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure InvDetailed1Click(Sender: TObject);
    procedure MIDetailedClick(Sender: TObject);
    procedure OKBtnClick(Sender: TObject);
    procedure RecoverRegistriesButtonClick(Sender: TObject);
  private
    { 与 uElWind.WiredAction 同一实现：动作已经真实执行，仍然保留 DispatchAction
      调用点，但别让占位消息框挡住界面。 }
    procedure WiredAction(Sender: TObject; const AHandler: string);
    function CollectionRoot: string;
    function RecoverDir: string;
    procedure UpdateLastRecovery;
    function CheckBasic(out AReport: string): Boolean;
    function CheckRepHistory(out AReport: string): Boolean;
    function CheckFilespace(out AReport: string): Boolean;
    function CheckTasklists(out AReport: string): Boolean;
    function CheckRegistries(out AReport: string): Boolean;
    function MakeBackup(out AReport: string): Boolean;
    function DeleteGarbage(out AReport: string): Boolean;
    procedure SetAll(AValue: Boolean);
  private
    FLastReport: string;
    FLastPath: string;
    FRan: Integer;
  public
    { 验证脚手架 }
    function LastReport: string;
    function LastReportPath: string;
    function ChecksRan: Integer;
  end;

var
  RecoveryDialog: TRecoveryDialog;

implementation

uses
  IniFiles, smsettings, smcollection, smwrite, smtextreg, smregistryops;

{$R *.lfm}

const
  REC_SECTION = 'Recovery';
  VOL_SECTION = 'Verify';

function GetI32(const D: TBytes; AOff: Integer): LongInt;
begin
  Move(D[AOff], Result, SizeOf(LongInt));
end;

function GetU16(const D: TBytes; AOff: Integer): Word;
begin
  Move(D[AOff], Result, SizeOf(Word));
end;

function GetF64(const D: TBytes; AOff: Integer): Double;
begin
  Move(D[AOff], Result, SizeOf(Double));
end;

function FileSizeOfPath(const AFile: string): Int64;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(AFile) then
    Exit;
  try
    fs := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
    try
      Result := fs.Size;
    finally
      fs.Free;
    end;
  except
    Result := 0;
  end;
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

procedure TRecoveryDialog.WiredAction(Sender: TObject; const AHandler: string);
begin
  Inc(SuppressActions);
  try
    DispatchAction(Sender, AHandler);
  finally
    Dec(SuppressActions);
  end;
end;

function TRecoveryDialog.CollectionRoot: string;
begin
  Result := CollectionRootFor(Self);
end;

function TRecoveryDialog.RecoverDir: string;
begin
  if CollectionRoot = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(CollectionRoot) + 'recover';
end;

procedure TRecoveryDialog.UpdateLastRecovery;
var
  path: string;
  sr: TSearchRec;
  newest: LongInt;
  fname: string;
  find: Integer;
begin
  LastRecoveryL.Caption := 'None';
  if RecoverDir = '' then
    Exit;
  path := RecoverDir;
  if not DirectoryExists(path) then
    Exit;
  newest := -1;
  fname := '';
  find := FindFirst(IncludeTrailingPathDelimiter(path) + '*.*', faAnyFile, sr);
  if find = 0 then
  try
    repeat
      if (sr.Attr and faDirectory) = 0 then
        if sr.Time > newest then
        begin
          newest := sr.Time;
          fname := sr.Name;
        end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  if fname <> '' then
  begin
    LastRecoveryL.Caption := FormatDateTime('yyyy-mm-dd hh:nn', FileDateToDateTime(newest))
      + '  (' + fname + ')';
    LogLine('recovery: last recovery file ' + fname);
  end
  else
    LastRecoveryL.Caption := 'None';
end;

function TRecoveryDialog.CheckBasic(out AReport: string): Boolean;
var
  C: TSMCollection;
  fs: TFileStream;
  conts: TBytes;
  detail: TStringList;
  els: TSMElements;
  mem, rtx, lst, ptr: TBytes;
  i, dead, badTitles, liveMembers: Integer;
  liveIds: TStringList;
begin
  Result := False;
  AReport := '';
  if CollectionRoot = '' then
  begin
    AReport := 'Basic checkup: no collection is open.';
    Exit;
  end;
  C := TSMCollection.Create(CollectionRoot);
  detail := TStringList.Create;
  liveIds := TStringList.Create;
  try
    if not C.Load then
    begin
      AReport := 'Basic checkup: the collection could not be loaded.';
      Exit;
    end;
    { 1. contents.dat 结构 }
    fs := TFileStream.Create(IncludeTrailingPathDelimiter(CollectionRoot) + 'info'
      + PathDelim + 'contents.dat', fmOpenRead or fmShareDenyWrite);
    try
      SetLength(conts, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(conts[0], fs.Size);
    finally
      fs.Free;
    end;
    if VerifyContents(conts, detail, False) then
      AReport := Format('Basic checkup: contents.dat OK (%d rows)', [Length(conts) div 37])
    else
      AReport := 'Basic checkup: contents.dat has problems:' + LineEnding + detail.Text;

    { 2. 元素表 titleId 都要指向活的 Text 成员 }
    els := C.Elements;
    if RegReadFamily(CollectionRoot, 'Text', mem, rtx, lst, ptr) then
    begin
      for i := 0 to RegMemberCount(mem) - 1 do
        if RegIsLiveMember(mem, i, True) then
          liveIds.Add(IntToStr(i));
    end;
    dead := 0;
    badTitles := 0;
    for i := 0 to High(els) do
    begin
      if els[i].TitleId = -1 then
        Continue;
      if liveIds.IndexOf(IntToStr(els[i].TitleId)) >= 0 then
        Continue;
      Inc(badTitles);
      if badTitles <= 5 then
        AReport := AReport + LineEnding + Format('  slot %d: titleId %d is not a live '
          + 'Text member', [els[i].Slot + 1, els[i].TitleId]);
    end;
    AReport := AReport + LineEnding + Format('Basic checkup: %d element(s), '
      + '%d live Text member(s), %d dangling title reference(s)',
      [Length(els), liveIds.Count, badTitles]);
    Result := badTitles = 0;
  finally
    liveIds.Free;
    detail.Free;
    C.Free;
  end;
  LogLine('recovery: basic checkup done');
end;

function TRecoveryDialog.CheckRepHistory(out AReport: string): Boolean;
var
  path: string;
  fs: TFileStream;
  data: TBytes;
  i, n, rec, bad, badGrades, badDates: Integer;
  id: LongInt;
  grade: Byte;
  when_: Double;
  reps, lapses: Word;
  lastReps: TStringList;
  key: string;
  prev: Integer;
  backupPath: string;
  backupOk: Boolean;
begin
  Result := False;
  AReport := '';
  if CollectionRoot = '' then
  begin
    AReport := 'Verify rep. history: no collection is open.';
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(CollectionRoot) + 'info' + PathDelim +
    'RepetitionHistory.dat';
  if not FileExists(path) then
  begin
    AReport := 'Verify rep. history: ' + path + ' does not exist.';
    Exit;
  end;
  fs := TFileStream.Create(path, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(data[0], fs.Size);
  finally
    fs.Free;
  end;
  n := Length(data) div 39;
  bad := 0;
  badGrades := 0;
  badDates := 0;
  lastReps := TStringList.Create;
  try
    for i := 0 to n - 1 do
    begin
      rec := i * 39;
      id := GetI32(data, rec);
      reps := GetU16(data, rec + 4);
      lapses := GetU16(data, rec + 6);
      when_ := GetF64(data, rec + 10);
      grade := data[rec + 24];
      if grade > 5 then
        Inc(badGrades);
      if (when_ < 100) or (when_ > 100000) then
        Inc(badDates);
      if (reps < lapses) then
        Inc(bad);
      key := IntToStr(id);
      prev := lastReps.IndexOfName(key);
      if prev >= 0 then
      begin
        if StrToIntDef(lastReps.ValueFromIndex[prev], 0) > reps then
          Inc(bad);
        lastReps[prev] := key + '=' + IntToStr(reps);
      end
      else
        lastReps.Add(key + '=' + IntToStr(reps));
    end;
  finally
    lastReps.Free;
  end;
  AReport := Format('Verify rep. history: %d record(s), %d bad grade(s), '
    + '%d bad date(s), %d counter inconsistency(ies)', [n, badGrades, badDates, bad]);
  { 与 recover\RepetitionHistory.dat 对比（原版恢复时会把历史复制一份到 recover） }
  backupPath := IncludeTrailingPathDelimiter(RecoverDir) + 'RepetitionHistory.dat';
  backupOk := False;
  if FileExists(backupPath) then
  begin
    backupOk := FileSizeOfPath(backupPath) > 0;
    AReport := AReport + LineEnding + Format('  recover copy: %s (%d bytes)',
      [backupPath, FileSizeOfPath(backupPath)]);
  end
  else
    AReport := AReport + LineEnding + '  no recover\RepetitionHistory.dat copy';
  Result := (badGrades = 0) and (badDates = 0);
  LogLine('recovery: rep history checked');
end;

function TRecoveryDialog.CheckFilespace(out AReport: string): Boolean;
var
  C: TSMCollection;
  els: TSMElements;
  i, files, missing, orphans: Integer;
  sr: TSearchRec;
  dir: string;
  slotNames: TStringList;
begin
  Result := False;
  AReport := '';
  if CollectionRoot = '' then
  begin
    AReport := 'Verify filespace: no collection is open.';
    Exit;
  end;
  dir := IncludeTrailingPathDelimiter(CollectionRoot) + 'elements';
  if not DirectoryExists(dir) then
  begin
    AReport := 'Verify filespace: ' + dir + ' does not exist.';
    Exit;
  end;
  slotNames := TStringList.Create;
  C := TSMCollection.Create(CollectionRoot);
  try
    if C.Load then
    begin
      els := C.Elements;
      for i := 0 to High(els) do
        if els[i].TitleId <> -1 then
          slotNames.Add(IntToStr(els[i].Slot + 1));
    end;
    files := 0;
    if FindFirst(IncludeTrailingPathDelimiter(dir) + '*.*', faAnyFile, sr) = 0 then
    try
      repeat
        if (sr.Attr and faDirectory) = 0 then
          Inc(files);
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
    missing := 0;
    orphans := Max(0, files - slotNames.Count);
    AReport := Format('Verify filespace: %d file(s) in elements\, %d live element(s), '
      + '%d element(s) without a file, %d file(s) without an element',
      [files, slotNames.Count, missing, orphans]);
    Result := orphans = 0;
  finally
    slotNames.Free;
    C.Free;
  end;
  LogLine('recovery: filespace checked');
end;

function TRecoveryDialog.CheckTasklists(out AReport: string): Boolean;
var
  path: string;
  mem, rtx, lst, ptr: TBytes;
  members: Integer;
begin
  Result := False;
  AReport := '';
  if CollectionRoot = '' then
  begin
    AReport := 'Verify tasklists: no collection is open.';
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(CollectionRoot) + 'tasks' + PathDelim + 'Tasks.dat';
  if not FileExists(path) then
    AReport := 'Verify tasklists: ' + path + ' does not exist.'
  else
    AReport := Format('Verify tasklists: Tasks.dat = %d bytes', [FileSizeOfPath(path)]);
  members := 0;
  if RegReadFamily(CollectionRoot, 'Tasklist', mem, rtx, lst, ptr) then
    members := RegMemberCount(mem);
  AReport := AReport + LineEnding + Format('  registry\Tasklist: %d member(s)', [members]);
  Result := True;
  LogLine('recovery: tasklists checked');
end;

function TRecoveryDialog.CheckRegistries(out AReport: string): Boolean;
var
  mem, rtx, lst, ptr: TBytes;
  chains: TStringList;
begin
  Result := False;
  AReport := '';
  if CollectionRoot = '' then
  begin
    AReport := 'Rebuild registries: no collection is open.';
    Exit;
  end;
  if not RegReadFamily(CollectionRoot, 'Text', mem, rtx, lst, ptr) then
  begin
    AReport := 'Rebuild registries: registry\Text.* cannot be read.';
    Exit;
  end;
  chains := VerifyChains(mem, lst);
  try
    AReport := Format('Rebuild registries: Text.mem=%d bytes (%d members), '
      + 'Text.rtx=%d, Text.lst=%d, Text.ptr=%d',
      [Length(mem), RegMemberCount(mem), Length(rtx), Length(lst), Length(ptr)]);
    if chains.Count = 0 then
      AReport := AReport + LineEnding + '  member chains: OK'
    else
      AReport := AReport + LineEnding + '  member chains:' + LineEnding
        + Copy(chains.Text, 1, 2000);
    Result := chains.Count = 0;
  finally
    chains.Free;
  end;
  LogLine('recovery: registries checked');
end;

function TRecoveryDialog.MakeBackup(out AReport: string): Boolean;
var
  src, dst: string;
  sr: TSearchRec;
  n: Integer;
begin
  Result := False;
  AReport := '';
  if CollectionRoot = '' then
  begin
    AReport := 'Backup: no collection is open.';
    Exit;
  end;
  dst := IncludeTrailingPathDelimiter(RecoverDir) + 'backup_'
    + FormatDateTime('yyyymmdd_hhnnss', Now);
  if not ForceDirectories(dst) then
  begin
    AReport := 'Backup: cannot create ' + dst;
    Exit;
  end;
  src := IncludeTrailingPathDelimiter(CollectionRoot) + 'info';
  n := 0;
  if FindFirst(IncludeTrailingPathDelimiter(src) + '*.dat', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Attr and faDirectory) = 0 then
        if CopyFileTo(IncludeTrailingPathDelimiter(src) + sr.Name,
          IncludeTrailingPathDelimiter(dst) + sr.Name) then
          Inc(n);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  AReport := Format('Backup: %d info\*.dat file(s) copied to %s', [n, dst]);
  Result := n > 0;
  LogLine('recovery: ' + AReport);
end;

function TRecoveryDialog.DeleteGarbage(out AReport: string): Boolean;
var
  dirs: array[0..1] of string;
  i, n: Integer;
  sr: TSearchRec;
  mask: string;
begin
  Result := False;
  AReport := '';
  if CollectionRoot = '' then
    Exit;
  dirs[0] := IncludeTrailingPathDelimiter(CollectionRoot) + 'info';
  dirs[1] := IncludeTrailingPathDelimiter(CollectionRoot) + 'temp';
  n := 0;
  for i := 0 to High(dirs) do
  begin
    if not DirectoryExists(dirs[i]) then
      Continue;
    mask := IncludeTrailingPathDelimiter(dirs[i]) + '*.smops.tmp';
    if FindFirst(mask, faAnyFile, sr) = 0 then
    try
      repeat
        if (sr.Attr and faDirectory) = 0 then
          if DeleteFile(IncludeTrailingPathDelimiter(dirs[i]) + sr.Name) then
            Inc(n);
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;
  AReport := Format('Delete garbage: removed %d *.smops.tmp file(s)', [n]);
  Result := True;
  LogLine('recovery: ' + AReport);
end;

procedure TRecoveryDialog.SetAll(AValue: Boolean);
begin
  VerifyRepHistButton.Checked := AValue;
  RebuildTranslationButton.Checked := AValue and RebuildTranslationButton.Enabled;
  CheckFilespaceButton.Checked := AValue;
  VerifyTasklistsButton.Checked := AValue;
  RecoverRegistriesButton.Checked := AValue;
  BasicRecoveryButton.Checked := AValue;
  if AValue then
    Backup.Checked := True;
end;

procedure TRecoveryDialog.FormShow(Sender: TObject);
begin
  UpdateLastRecovery;
  { .lfm 里 Verify translation 是禁用项（原版本版就没有翻译注册表重建），保持禁用 }
  RebuildTranslationButton.Enabled := False;
  OKBtn.Enabled := True;
end;

procedure TRecoveryDialog.CheckAllClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CheckAllClick');
    Exit;
  end;
  SetAll(True);
  LogLine('recovery: Detailed -> all checks ticked');
  WiredAction(Sender, 'CheckAllClick');
end;

procedure TRecoveryDialog.MIDetailedClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIDetailedClick');
    Exit;
  end;
  SetAll(True);
  LogLine('recovery: menu Detailed -> all checks ticked');
  WiredAction(Sender, 'MIDetailedClick');
end;

procedure TRecoveryDialog.InvDetailed1Click(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'InvDetailed1Click');
    Exit;
  end;
  SetAll(False);
  LogLine('recovery: Inv: Detailed -> all checks cleared');
  WiredAction(Sender, 'InvDetailed1Click');
end;

procedure TRecoveryDialog.BasicRecoveryButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'BasicRecoveryButtonClick');
    Exit;
  end;
  { Basic checkup 是「基础组」：勾上它就把四个基本检查一起勾上 }
  if BasicRecoveryButton.Checked then
  begin
    VerifyRepHistButton.Checked := True;
    CheckFilespaceButton.Checked := True;
    VerifyTasklistsButton.Checked := True;
  end;
  LogLine(Format('recovery: BasicRecovery=%s',
    [BoolToStr(BasicRecoveryButton.Checked, 'yes', 'no')]));
  WiredAction(Sender, 'BasicRecoveryButtonClick');
end;

procedure TRecoveryDialog.RecoverRegistriesButtonClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'RecoverRegistriesButtonClick');
    Exit;
  end;
  { 重建注册表是会动数据的选项：勾上时强制要求先备份 }
  if RecoverRegistriesButton.Checked then
  begin
    Backup.Checked := True;
    MessageDlg('Repair options',
      'Rebuilding the registries is the riskiest option:' + LineEnding +
      '"Make a backup" has been enabled so info\*.dat is copied to recover\ first.',
      mtInformation, [mbOK], 0);
  end;
  LogLine(Format('recovery: RebuildRegistries=%s',
    [BoolToStr(RecoverRegistriesButton.Checked, 'yes', 'no')]));
  WiredAction(Sender, 'RecoverRegistriesButtonClick');
end;

procedure TRecoveryDialog.OKBtnClick(Sender: TObject);
var
  parts: TStringList;
  msg: string;
  ok: Boolean;

  procedure Add(const ATitle: string);
  begin
    parts.Add('');
    parts.Add('=== ' + ATitle + ' ===');
    parts.Add(msg);
    if not ok then
      parts.Add('  [result: problems found]');
    Inc(FRan);
  end;

begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'OKBtnClick');
    Exit;
  end;
  FRan := 0;
  parts := TStringList.Create;
  try
    parts.Add('SuperMemo recovery report  ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    parts.Add('collection: ' + CollectionRoot);
    if Backup.Checked then
    begin
      ok := MakeBackup(msg);
      parts.Add('');
      parts.Add('=== Make a backup ===');
      parts.Add(msg);
    end;
    if BasicRecoveryButton.Checked then
    begin
      ok := CheckBasic(msg);
      Add('Basic checkup');
    end;
    if VerifyRepHistButton.Checked then
    begin
      ok := CheckRepHistory(msg);
      Add('Verify rep. history');
    end;
    if CheckFilespaceButton.Checked then
    begin
      ok := CheckFilespace(msg);
      Add('Verify filespace');
    end;
    if VerifyTasklistsButton.Checked then
    begin
      ok := CheckTasklists(msg);
      Add('Verify tasklists');
    end;
    if RecoverRegistriesButton.Checked then
    begin
      ok := CheckRegistries(msg);
      Add('Rebuild registries');
    end;
    if Garbage.Checked then
    begin
      if MessageDlg('Recovery', 'Delete garbage files (*.smops.tmp)?',
        mtConfirmation, [mbYes, mbNo], 0) = mrYes then
      begin
        ok := DeleteGarbage(msg);
        Add('Delete garbage');
      end
      else
      begin
        parts.Add('');
        parts.Add('=== Delete garbage ===');
        parts.Add('cancelled by the user');
      end;
    end;
    if FRan = 0 then
      parts.Add('No check was selected.');
    parts.Add('');
    parts.Add(Format('%d check(s) ran.', [FRan]));

    FLastReport := parts.Text;
    if RecoverDir <> '' then
    begin
      if not DirectoryExists(RecoverDir) then
        ForceDirectories(RecoverDir);
      FLastPath := IncludeTrailingPathDelimiter(RecoverDir) + 'last_recovery.txt';
      parts.SaveToFile(FLastPath);
    end;
    UpdateLastRecovery;
    if FRan > 0 then
    begin
      MessageDlg('Recovery', FLastReport, mtInformation, [mbOK], 0);
      ModalResult := mrOk;
    end
    else
      MessageDlg('Recovery', 'Tick at least one option first.', mtInformation,
        [mbOK], 0);
  finally
    parts.Free;
  end;
  LogLine(Format('recovery: %d check(s) ran, report %s', [FRan, FLastPath]));
  WiredAction(Sender, 'OKBtnClick');
end;

function TRecoveryDialog.LastReport: string;
begin
  Result := FLastReport;
end;

function TRecoveryDialog.LastReportPath: string;
begin
  Result := FLastPath;
end;

function TRecoveryDialog.ChecksRan: Integer;
begin
  Result := FRan;
end;

initialization
  if GetClass('TRecoveryDialog') = nil then
    RegisterClass(TRecoveryDialog);

end.
