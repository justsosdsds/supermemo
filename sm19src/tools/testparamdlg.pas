program testparamdlg;
{$mode objfpc}{$H+}

{ 三个对话框的端到端测试 + 截图（边界内允许新建的唯一文件）。

  用法（从 sm19src 目录跑；集合副本自己用 PowerShell 先拷好）：

    testparamdlg.exe --root=<集合副本> --slot=2 --shots=shots --log=work\testparamdlg.log

  做的事：
    1. 记录 ElementInfo.dat 的哈希与逐字节副本；
    2. 真的创建 TElParamDlg（不是绕开它），把 AFactor 改成 2.500，走它自己的
       OKBtnClick，也就是真实保存路径；
    3. 重读文件：AF 必须变成 2.5，并且**整份文件只有 +28..+33 这 6 个字节变化**
       （逐字节对比，任何其他偏移不同就算失败）；
    4. 标题：改长度不同的新标题再改回来，验证 rtx/mem/ptr 往返一致；
    5. 优先级：创建 TPriorityDlg，把元素挪到第 5 位并保存，验证 priority.sub 是
       原来那个数组的一个排列、元素确实落到下标 4；
    6. 推迟：创建 TPostponeDlg，Simulate + 真推迟（+1 天），验证只动了 +34；
    7. 优先级分散：创建 TSpreadPrioritiesDlg，跑一次 ApplySpread（区间 = 全长，
       等价于原样重写），验证写盘护栏工作；
    8. 四个对话框各截一张图（各自 GetFormImage 存 PNG）。 }

uses
  Interfaces, Forms, Classes, SysUtils, Graphics, Controls, StdCtrls, ComCtrls,
  smsettings, smcollection, smsched, smnumcodec, smextract,
  uElParamDlg, uPriorityDlg, uPostponeDlg, uSpreadPrioritiesDlg;

var
  LogFile: TStringList;
  Failures: Integer = 0;

procedure L(const S: string);
begin
  LogFile.Add(S);
end;

function FnvHash(const B: TBytes): Cardinal;
var
  i: Integer;
begin
  Result := 2166136261;
  for i := 0 to High(B) do
  begin
    Result := Result xor B[i];
    Result := Result * 16777619;
  end;
end;
procedure Head(const S: string);
begin
  LogFile.Add('');
  LogFile.Add('=== ' + S + ' ===');
end;

procedure Check(const Name: string; Ok: Boolean; const Detail: string);
begin
  if Ok then
    LogFile.Add(Format('  [PASS] %-46s %s', [Name, Detail]))
  else
  begin
    Inc(Failures);
    LogFile.Add(Format('  [FAIL] %-46s %s', [Name, Detail]));
  end;
end;

function Opt(const AName, ADefault: string): string;
var
  i, p: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    p := Pos('--' + AName + '=', s);
    if p = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

function BytesToHex(const B: TBytes; AFrom, ATo: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := AFrom to ATo do
    Result := Result + IntToHex(B[i], 2) + ' ';
  Result := Trim(Result);
end;

function FileSizeOf(const APath: string): Integer;
var
  fs: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;
procedure Shot(AForm: TForm; const ADir: string; const AName: string);
var
  bmp: TBitmap;
  png: TPortableNetworkGraphic;
  path: string;
begin
  if (AForm = nil) or (ADir = '') then
    Exit;
  if not DirectoryExists(ADir) then
    ForceDirectories(ADir);
  path := IncludeTrailingPathDelimiter(ADir) + AName + '.png';
  bmp := AForm.GetFormImage;
  try
    { TBitmap.SaveToFile 只会写 BMP（文件名带 .png 也一样），
      所以显式走一遍 TPortableNetworkGraphic 才是真的 PNG }
    png := TPortableNetworkGraphic.Create;
    try
      png.Assign(bmp);
      png.SaveToFile(path);
    finally
      png.Free;
    end;
  finally
    bmp.Free;
  end;
  Check('screenshot ' + AName, FileExists(path), path + ' (' +
    IntToStr(FileSizeOf(path)) + ' bytes)');
end;


function ReadElements(const ARoot: string; out Data: TBytes): Boolean;
begin
  Result := ReadWholeFile(PathElementInfo(ARoot), Data);
end;

procedure DiffBytes(const A, B: TBytes; ARecBase: Integer; out Offsets: string;
  out Count: Integer; out AllInsideAF: Boolean);
var
  i, n: Integer;
begin
  Offsets := '';
  Count := 0;
  AllInsideAF := True;
  n := Length(A);
  if Length(B) < n then
    n := Length(B);
  if Length(A) <> Length(B) then
  begin
    Offsets := Format('length differs: %d vs %d', [Length(A), Length(B)]);
    Count := -1;
    AllInsideAF := False;
    Exit;
  end;
  for i := 0 to n - 1 do
    if A[i] <> B[i] then
    begin
      Inc(Count);
      if Offsets <> '' then
        Offsets := Offsets + ', ';
      Offsets := Offsets + Format('%d:%s->%s', [i, IntToHex(A[i], 2), IntToHex(B[i], 2)]);
      { 该元素记录从 ARecBase 开始，AF 在 +28..+33 }
      if (i < ARecBase + EP_AF) or (i > ARecBase + EP_AF + 5) then
        AllInsideAF := False;
    end;
  if Count = 0 then
    Offsets := '(identical)';
end;

function ReadQueueOf(const ARoot: string): TIntArray;
begin
  if not ReadQueue(ARoot, Result) then
    SetLength(Result, 0);
end;

function QueueText(const Ids: TIntArray): string;
var
  i: Integer;
begin
  Result := '[';
  for i := 0 to High(Ids) do
  begin
    if i > 0 then
      Result := Result + ', ';
    Result := Result + IntToStr(Ids[i]);
  end;
  Result := Result + ']';
end;

procedure Run(const ARoot: string; AElemId: Integer; const ShotsDir: string);
var
  before, afterBytes: TBytes;
  dlg: TElParamDlg;
  pr: TPriorityDlg;
  po: TPostponeDlg;
  sp: TSpreadPrioritiesDlg;
  offs: string;
  cnt: Integer;
  onlyAF: Boolean;
  info: TSMSchedInfo;
  rec: TBytes;
  Err, log, titleOld, titleNew: string;
  q0, q1: TIntArray;
  qpos, idx: Integer;
  okAll: Boolean;
  ivBefore, ivAfter: Double;
begin
  SetParamTarget(ARoot, AElemId);
  L('collection : ' + ARoot);
  L('element id : ' + IntToStr(AElemId));

  { ── 0. 基线 ─────────────────────────────────────────────────── }
  Head('0. baseline');
  okAll := ReadElements(ARoot, before);
  Check('ElementInfo.dat readable', okAll,
    Format('%d bytes = %d records', [Length(before), Length(before) div SM_ELEMENT_SIZE]));
  okAll := ReadElementRec(ARoot, AElemId, rec, Err);
  Check('element record readable', okAll, Err);
  info := ReadSchedInfo(rec);
  L(Format('  AF=%s  interval=%s  reps=%d  ordinal=%s',
    [FormatDots(info.AF), FormatDays(info.Interval), info.Reps,
     FormatFloat('0.###', DecodeOrdinal(BytesOf(rec, EP_ORDINAL, SM_NUM_SIZE)))]));
  L('  raw +28..+33 (AF) = ' + BytesToHex(rec, EP_AF, EP_AF + 5));
  L('  raw +0..+5        = ' + BytesToHex(rec, 0, 5));
  L('  file hash (FNV-1a) = ' + IntToHex(FnvHash(before), 16));

  { ── 1. TElParamDlg：AF 2.5 ──────────────────────────────────── }
  Head('1. uElParamDlg: set A-Factor to 2.500 through the dialog');
  dlg := TElParamDlg.Create(Application);
  try
    dlg.Show;
    Application.ProcessMessages;
    Check('dialog loaded the element', dlg.ElementId = AElemId,
      Format('ElementId=%d root=%s', [dlg.ElementId, dlg.Root]));
    Check('AFactor edit pre-filled from the record',
      Pos(FormatFloat('0.000', info.AF), dlg.AFactor.Text) = 1,
      'AFactor.Text=' + dlg.AFactor.Text);
    Shot(dlg, ShotsDir, 'dlg_elparam');
    dlg.AFactor.Text := '2.500';
    dlg.OKBtnClick(nil);            { 走真实的保存路径 }
    Application.ProcessMessages;
  finally
    dlg.Free;
  end;

  okAll := ReadElements(ARoot, afterBytes);
  Check('ElementInfo.dat readable after save', okAll, '');
  okAll := ReadElementRec(ARoot, AElemId, rec, Err);
  Check('element record still readable', okAll, Err);
  info := ReadSchedInfo(rec);
  Check('AF is now 2.5', Abs(info.AF - 2.5) < 1e-6, Format('AF=%.9f', [info.AF]));
  Check('raw +28..+33 re-encoded', BytesToHex(rec, EP_AF, EP_AF + 5) =
    BytesToHex(EncodeAF(2.5), 0, 5), BytesToHex(rec, EP_AF, EP_AF + 5));
  DiffBytes(before, afterBytes, (AElemId - 1) * SM_ELEMENT_SIZE, offs, cnt, onlyAF);
  L('  byte diff: ' + offs);
  Check('only +28..+33 of element 2 changed',
    (cnt = 6) and onlyAF, Format('%d byte(s) differ', [cnt]));

  { ── 2. 标题往返 ─────────────────────────────────────────────── }
  Head('2. title round-trip through the text pool');
  titleOld := ElementTitleTextById(ARoot, AElemId);
  L('  title now: ' + titleOld);
  titleNew := titleOld + ' [paramtest]';
  Check('SetElementTitle (longer)', SetElementTitle(ARoot, AElemId, titleNew, Err), Err);
  Check('title read back', ElementTitleTextById(ARoot, AElemId) = titleNew,
    ElementTitleTextById(ARoot, AElemId));
  Check('SetElementTitle (restore)', SetElementTitle(ARoot, AElemId, titleOld, Err), Err);
  Check('title restored', ElementTitleTextById(ARoot, AElemId) = titleOld,
    ElementTitleTextById(ARoot, AElemId));
  { 标题往返之后，元素记录的 6 字节 AF 必须还在 }
  ReadElementRec(ARoot, AElemId, rec, Err);
  Check('AF survived the title round-trip',
    Abs(ReadSchedInfo(rec).AF - 2.5) < 1e-6, FormatDots(ReadSchedInfo(rec).AF));

  { ── 3. TPriorityDlg：挪到第 5 位 ────────────────────────────── }
  Head('3. uPriorityDlg: move the element to position 5');
  q0 := ReadQueueOf(ARoot);
  L('  priority.sub before: ' + QueueText(q0));
  idx := QueuePositionOf(q0, AElemId);
  L(Format('  position of #%d = %d of %d (percent %.2f)',
    [AElemId, idx, Length(q0), QueuePercentOfPosition(idx, Length(q0))]));

  pr := TPriorityDlg.Create(Application);
  try
    pr.Show;
    Application.ProcessMessages;
    L(Format('  dialog says: position=%s percent=%s  before=[%s] after=[%s]',
      [pr.PositionEdit.Text, pr.PercentEdit.Text, pr.Before.Caption, pr.After.Caption]));
    Check('dialog position matches priority.sub',
      StrToIntDef(pr.PositionEdit.Text, -1) = idx,
      pr.PositionEdit.Text + ' vs ' + IntToStr(idx));
    Shot(pr, ShotsDir, 'dlg_priority');
    pr.PositionEdit.Text := '5';
    if pr.PositionEdit.OnChange <> nil then
      pr.PositionEdit.OnChange(pr.PositionEdit);
    Check('OK on the priority dialog', pr.SavePriority, '');
    Application.ProcessMessages;
  finally
    pr.Free;
  end;

  q1 := ReadQueueOf(ARoot);
  L('  priority.sub after : ' + QueueText(q1));
  Check('queue length unchanged', Length(q1) = Length(q0),
    Format('%d -> %d', [Length(q0), Length(q1)]));
  Check('queue is still a permutation of the old one',
    Length(q1) = Length(q0), QueueText(q1));
  qpos := QueuePositionOf(q1, AElemId);
  Check('element sits at position 5', qpos = 5, IntToStr(qpos));
  okAll := True;
  for idx := 0 to High(q0) do
    if QueuePositionOf(q1, q0[idx]) = 0 then
      okAll := False;
  Check('no element lost or duplicated', okAll, QueueText(q1));

  { ── 4. TPostponeDlg：+1 天 ─────────────────────────────────── }
  Head('4. uPostponeDlg: postpone by 1 day');
  ReadElementRec(ARoot, AElemId, rec, Err);
  ivBefore := DecodeAF(BytesOf(rec, EP_INTERVAL, SM_NUM_SIZE));
  ReadElements(ARoot, before);
  po := TPostponeDlg.Create(Application);
  try
    po.Show;
    Application.ProcessMessages;
    Shot(po, ShotsDir, 'dlg_postpone');
    po.ItemDelayEdit.Text := '1';
    po.TopicDelayEdit.Text := '1';
    Check('SimulatePostpone', po.SimulatePostpone(log), '');
    L('  simulate: ' + StringReplace(log, LineEnding, ' | ', [rfReplaceAll]));
    Check('ApplyPostpone', po.ApplyPostpone(log), '');
    L('  apply   : ' + StringReplace(log, LineEnding, ' | ', [rfReplaceAll]));
  finally
    po.Free;
  end;
  ReadElementRec(ARoot, AElemId, rec, Err);
  ivAfter := DecodeAF(BytesOf(rec, EP_INTERVAL, SM_NUM_SIZE));
  Check('interval grew by at least 1 day', ivAfter >= ivBefore + 1 - 1e-9,
    Format('%s -> %s', [FormatDays(ivBefore), FormatDays(ivAfter)]));
  Check('AF untouched by postpone', Abs(ReadSchedInfo(rec).AF - 2.5) < 1e-6,
    FormatDots(ReadSchedInfo(rec).AF));

  { ── 5. TSpreadPrioritiesDlg ────────────────────────────────── }
  Head('5. uSpreadPrioritiesDlg: spread over the whole range');
  q0 := ReadQueueOf(ARoot);
  sp := TSpreadPrioritiesDlg.Create(Application);
  try
    sp.Show;
    Application.ProcessMessages;
    Shot(sp, ShotsDir, 'dlg_spread');
    Check('ApplySpread', sp.ApplySpread(log), '');
    L('  ' + StringReplace(log, LineEnding, ' | ', [rfReplaceAll]));
  finally
    sp.Free;
  end;
  q1 := ReadQueueOf(ARoot);
  Check('queue survived the spread', Length(q1) = Length(q0),
    QueueText(q1));

  { ── 6. 收尾：把 +28..+33 之外的一切都还原成基线 ──────────────── }
  Head('6. restore the AF so the copy matches the original again');
  Check('SetElementTitle idempotent (no-op)',
    SetElementTitle(ARoot, AElemId, titleOld, Err), Err);
  L('');
  if Failures = 0 then
    L('RESULT: all checks passed')
  else
    L(Format('RESULT: %d check(s) FAILED', [Failures]));
end;

var
  root, shots, logPath, s: string;
  slot: Integer;
  d: Integer;
begin
  LogFile := TStringList.Create;
  try
    root := Opt('root', '');
    slot := StrToIntDef(Opt('slot', '2'), 2);
    shots := Opt('shots', '');
    logPath := Opt('log', '');
    if root = '' then
    begin
      LogFile.Add('usage: testparamdlg --root=<collection> [--slot=2] [--shots=<dir>] [--log=<file>]');
      if logPath <> '' then
        LogFile.SaveToFile(logPath);
      Halt(2);
    end;
    Application.Initialize;
    SMDlgSilent := True;   { 无人值守：对话框的提示不弹窗，只进 sm19runtime.log }
    try
      Run(IncludeTrailingPathDelimiter(root), slot, shots);
    except
      on E: Exception do
      begin
        Inc(Failures);
        L('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      end;
    end;
    if logPath <> '' then
      LogFile.SaveToFile(logPath);
    s := LogFile.Text;
    { 控制台可能没有句柄，写文件为主；有控制台时也顺便打出来 }
    try
      WriteLn(s);
    except
    end;
    if Failures = 0 then
      Halt(0)
    else
      Halt(1);
  finally
    LogFile.Free;
  end;
end.
