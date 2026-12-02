program testd3;
{$mode objfpc}{$H+}

{ D-3 验证脚手架：直接创建本阶段改过的真实窗体，调它们的真实入口，
  把副作用写成 ASCII/UTF-8 文本报告（work\d3\testd3_report.txt）。

  用法（从 sm19src 目录跑；集合先自己复制一份，绝不碰 C:\supermemo\systems）：
    testd3.exe --root=C:\sm19probe\D3_VERIFY --log=work\d3\testd3_report.txt

  覆盖：
    A  uChangeCompSize.ApplySizeFor  真改 compon.dat 组件 width（字节级核对）
    B  uAlignDlg.ApplyAlignmentFor   真改 compon.dat 组件 top（字节级核对）
    C  uStatBar                     真实 stats\*.dat + ElementInfo 计数
    D  uProgressBox                 Start/Update/Cancel 语义
    E  uWebDlg                      Close* 从清单移除 / BrowseDuplicates 报告
    F  uRotateForm                  SelectSubset 读真实 subsets\*.sub
    G  uRepGraphDlg                 真实 ElementInfo 数据
    H  uMemForm                     真实堆用量 + 集合磁盘占用
    I  uPasswordDlg                 collection.ini [Access] Password 校验
    J  uPlayerForm                  URecord/UPlay/UCancel 的真实状态
    K  uAddressDlg / uVBrowser      键盘与关窗语义
}

uses
  Interfaces, Forms, Classes, SysUtils, Graphics, Controls, StdCtrls, Dialogs, IniFiles,
  LCLType,
  smsettings, smcollection, smcompon,
  uAlignDlg, uChangeCompSize, uStatBar, uProgressBox, uWebDlg, uRotateForm,
  uPlayerForm, uRepGraphDlg, uMemForm, uPasswordDlg, uAddressDlg, uVBrowser,
  uContributions;

var
  LogFile: TStringList;
  Failures: Integer = 0;
  Root: string;
  GLogPath: string = '';

procedure L(const S: string);
begin
  LogFile.Add(S);
  if GLogPath <> '' then
    try
      LogFile.SaveToFile(GLogPath);
    except
    end;
end;

procedure Head(const S: string);
begin
  LogFile.Add('');
  LogFile.Add('=== ' + S + ' ===');
  if GLogPath <> '' then
    try
      LogFile.SaveToFile(GLogPath);
    except
    end;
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

function ReadAll(const APath: string; out D: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(D, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(D, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(D[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

function ComponPath: string;
begin
  Result := IncludeTrailingPathDelimiter(Root) + 'info' + PathDelim + 'compon.dat';
end;

{ 找到第一个「组件数 >= 2」的活元素；返回其 1-based 槽位和 componPos。 }
function FindMultiComponentSlot(out ASlot, AComponPos: Integer): Boolean;
var
  coll: TSMCollection;
  els: TSMElements;
  data: TBytes;
  g: TSMComponentGroup;
  i: Integer;
begin
  Result := False;
  ASlot := 0;
  AComponPos := -1;
  coll := TSMCollection.Create(Root);
  try
    if not coll.Load then
      Exit;
    els := coll.Elements;
    data := coll.ComponData;
    for i := 0 to High(els) do
      if (els[i].TitleId >= 0) and (els[i].ComponPos >= 0) then
        if ParseGroup(data, els[i].ComponPos, g) and (Length(g.Components) >= 2) then
        begin
          ASlot := i + 1;
          AComponPos := els[i].ComponPos;
          Exit(True);
        end;
  finally
    coll.Free;
  end;
end;

function CountLiveElements: Integer;
var
  coll: TSMCollection;
  els: TSMElements;
  i: Integer;
begin
  Result := 0;
  coll := TSMCollection.Create(Root);
  try
    if not coll.Load then
      Exit;
    els := coll.Elements;
    for i := 0 to High(els) do
      if els[i].TitleId >= 0 then
        Inc(Result);
  finally
    coll.Free;
  end;
end;

function DirBytes(const ADir: string; ADepth: Integer): Int64;
var
  sr: TSearchRec;
begin
  Result := 0;
  if (ADir = '') or (ADepth > 2) or (not DirectoryExists(ADir)) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
        Inc(Result, DirBytes(IncludeTrailingPathDelimiter(ADir) + sr.Name, ADepth + 1))
      else
        Inc(Result, sr.Size);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function OurCollectionBytes: Int64;
var
  kno: string;
  sr: TSearchRec;
begin
  Result := DirBytes(IncludeTrailingPathDelimiter(Root) + 'info', 0) +
    DirBytes(IncludeTrailingPathDelimiter(Root) + 'registry', 0);
  kno := ChangeFileExt(ExcludeTrailingPathDelimiter(Root), '.Kno');
  if FileExists(kno) then
    if FindFirst(kno, faAnyFile, sr) = 0 then
    try
      Inc(Result, sr.Size);
    finally
      FindClose(sr);
    end;
end;

{ 比较两个字节数组，把差异偏移收集进 ADiff；返回差异字节数。 }
function CollectDiff(const A, B: TBytes; ADiff: TStringList): Integer;
var
  i: Integer;
begin
  Result := 0;
  if Length(A) <> Length(B) then
  begin
    ADiff.Add('length differs');
    Result := -1;
    Exit;
  end;
  for i := 0 to High(A) do
    if A[i] <> B[i] then
    begin
      Inc(Result);
      ADiff.Add(IntToStr(i));
    end;
end;

{ 一组组件里所有几何字段的绝对偏移集合（left +3 / top +5 / width +7 / height +9）。 }
procedure GeometryOffsets(const G: TSMComponentGroup; AList: TStringList);
var
  cursor, k: Integer;
begin
  cursor := G.Pos + 11 + G.Skip;
  for k := 0 to High(G.Components) do
  begin
    AList.Add(IntToStr(cursor + 3));
    AList.Add(IntToStr(cursor + 4));
    AList.Add(IntToStr(cursor + 5));
    AList.Add(IntToStr(cursor + 6));
    AList.Add(IntToStr(cursor + 7));
    AList.Add(IntToStr(cursor + 8));
    AList.Add(IntToStr(cursor + 9));
    AList.Add(IntToStr(cursor + 10));
    Inc(cursor, G.Components[k].Size);
  end;
end;

procedure WriteListFile(const APath, AName: string; const ALines: array of string);
var
  sl: TStringList;
  i: Integer;
begin
  sl := TStringList.Create;
  try
    for i := 0 to High(ALines) do
      sl.Add(ALines[i]);
    sl.SaveToFile(IncludeTrailingPathDelimiter(APath) + AName);
  finally
    sl.Free;
  end;
end;

{ ---------------------------------------------------------------- A / B }

procedure TestGeometry;
var
  dlg: TChangeCompSize;
  adlg: TAlignDlg;
  slot, cpos, i, diffs, nComp, expectedTop, minTop, maxBottom: Integer;
  before, after: TBytes;
  g, g0: TSMComponentGroup;
  diff, geo: TStringList;
  msg, badOff: string;
  okAll: Boolean;
  origTop, origW, origH: array of Integer;
begin
  Head('A  uChangeCompSize: compon.dat 组件几何（HTML width -> 512）');
  if not FindMultiComponentSlot(slot, cpos) then
  begin
    Check('find multi-component element', False, 'no element with >=2 components');
    Exit;
  end;
  L(Format('  target slot=%d componPos=%d', [slot, cpos]));
  ReadAll(ComponPath, before);
  if not ParseGroup(before, cpos, g0) then
  begin
    Check('parse target group before the write', False, 'ParseGroup failed');
    Exit;
  end;
  nComp := Length(g0.Components);
  SetLength(origTop, nComp);
  SetLength(origW, nComp);
  SetLength(origH, nComp);
  minTop := g0.Components[0].Top;
  maxBottom := g0.Components[0].Top + g0.Components[0].Height;
  for i := 0 to nComp - 1 do
  begin
    origTop[i] := g0.Components[i].Top;
    origW[i] := g0.Components[i].Width;
    origH[i] := g0.Components[i].Height;
    if origTop[i] < minTop then
      minTop := origTop[i];
    if origTop[i] + origH[i] > maxBottom then
      maxBottom := origTop[i] + origH[i];
  end;
  L(Format('  before: %d component(s)', [nComp]));
  for i := 0 to nComp - 1 do
    L(Format('    #%d %s left=%d top=%d w=%d h=%d', [i + 1,
      g0.Components[i].TypeName, g0.Components[i].Left, origTop[i], origW[i],
      origH[i]]));

  dlg := TChangeCompSize.Create(Application);
  try
    dlg.ComboBox1.Text := 'HTML';
    dlg.XEdit.Text := 'No change';
    dlg.YEdit.Text := 'No change';
    dlg.WEdit.Text := '512';
    dlg.HEdit.Text := 'No change';
    Check('ApplySizeFor returns true', dlg.ApplySizeFor(Root, slot, msg), msg);
    L('  status: ' + dlg.StatusText);
  finally
    dlg.Free;
  end;

  ReadAll(ComponPath, after);
  Check('compon.dat size unchanged', Length(before) = Length(after),
    Format('%d -> %d bytes', [Length(before), Length(after)]));
  okAll := ParseGroup(after, cpos, g) and (Length(g.Components) = nComp);
  Check('group still parses with the same component count', okAll,
    Format('count=%d expected=%d layout=%s', [Length(g.Components), nComp,
      g.Layout]));
  if okAll then
  begin
    okAll := True;
    for i := 0 to nComp - 1 do
      if SameText(g.Components[i].TypeName, 'html') then
        if g.Components[i].Width <> 512 then
          okAll := False;
    Check('every HTML component width = 512', okAll,
      Format('%d / %d', [g.Components[0].Width, g.Components[1].Width]));
    okAll := True;
    for i := 0 to nComp - 1 do
      if (g.Components[i].Height <> origH[i]) or
         (g.Components[i].Top <> origTop[i]) or
         (g.Components[i].Left <> g0.Components[i].Left) then
        okAll := False;
    Check('left / top / height untouched', okAll,
      Format('top %d/%d h %d/%d', [g.Components[0].Top, g.Components[1].Top,
        g.Components[0].Height, g.Components[1].Height]));
  end;
  diff := TStringList.Create;
  geo := TStringList.Create;
  try
    diffs := CollectDiff(before, after, diff);
    GeometryOffsets(g, geo);
    badOff := '';
    for i := 0 to diff.Count - 1 do
      if geo.IndexOf(diff[i]) < 0 then
        badOff := badOff + diff[i] + ' ';
    Check('only geometry bytes changed', (diffs > 0) and (badOff = ''),
      Format('%d byte(s) changed; outside-geometry: %s', [diffs, Trim(badOff)]));
    Check('change is confined to width fields (+7/+8)', diffs <= 2 * nComp,
      Format('%d changed byte(s) for %d component(s)', [diffs, nComp]));
  finally
    geo.Free;
    diff.Free;
  end;

  Head('B  uAlignDlg: compon.dat 垂直居中（VCenters）');
  ReadAll(ComponPath, before);
  adlg := TAlignDlg.Create(Application);
  try
    adlg.HNoChange.Checked := True;
    adlg.VNoChange.Checked := True;
    adlg.RadioButton3.Checked := True;
    adlg.RadioButton6.Checked := True;
    adlg.VCenters.Checked := True;
    Check('ApplyAlignmentFor returns true', adlg.ApplyAlignmentFor(Root, slot, msg), msg);
    L('  status: ' + adlg.StatusText);
  finally
    adlg.Free;
  end;
  ReadAll(ComponPath, after);
  okAll := ParseGroup(after, cpos, g);
  Check('group still parses', okAll, g.Layout);
  if okAll then
  begin
    okAll := True;
    for i := 0 to nComp - 1 do
    begin
      expectedTop := (minTop + maxBottom) div 2 - origH[i] div 2;
      if g.Components[i].Top <> expectedTop then
        okAll := False;
    end;
    Check('every component centre lands on the group centre', okAll,
      Format('tops %d / %d', [g.Components[0].Top, g.Components[1].Top]));
    okAll := True;
    for i := 0 to nComp - 1 do
      if (g.Components[i].Height <> origH[i]) or
         (g.Components[i].Width <> 512) then
        okAll := False;
    Check('heights and the 512 widths from test A are preserved', okAll,
      Format('h %d/%d w %d/%d', [g.Components[0].Height, g.Components[1].Height,
        g.Components[0].Width, g.Components[1].Width]));
  end;
  diff := TStringList.Create;
  geo := TStringList.Create;
  try
    diffs := CollectDiff(before, after, diff);
    GeometryOffsets(g, geo);
    badOff := '';
    for i := 0 to diff.Count - 1 do
      if geo.IndexOf(diff[i]) < 0 then
        badOff := badOff + diff[i] + ' ';
    Check('only geometry bytes changed', (diffs > 0) and (badOff = ''),
      Format('%d byte(s) changed; outside-geometry: %s', [diffs, Trim(badOff)]));
  finally
    geo.Free;
    diff.Free;
  end;
end;

{ ---------------------------------------------------------------- C 状态栏 }
procedure TestStatBar;
var
  sb: TStatBar;
  coll: TSMCollection;
  today_, total_, so: Integer;
  expectedMem, expectedOut: Integer;
begin
  Head('C  uStatBar: 真实 stats\*.dat + ElementInfo 计数');
  expectedMem := 0;
  expectedOut := 0;
  coll := TSMCollection.Create(Root);
  try
    if coll.Load then
    begin
      if coll.StatsPair('itemmemorized', today_, total_) then
        expectedMem := total_;
      if coll.StatsPair('itemoutstanding', today_, so) then
        expectedOut := so;
    end;
  finally
    coll.Free;
  end;
  sb := TStatBar.Create(Application);
  try
    sb.RefreshStatus;
    L('  StatusText: ' + sb.StatusText);
    Check('MemorizedLabel has the real itemmemorized total',
      sb.MemorizedLabel.Caption = Format('Memorized: %d', [expectedMem]),
      Format('"%s" expected "Memorized: %d"', [sb.MemorizedLabel.Caption, expectedMem]));
    Check('OutstandingLabel has the real itemoutstanding total',
      sb.OutstandingLabel.Caption = Format('Outstanding: %d', [expectedOut]),
      Format('"%s" expected "Outstanding: %d"',
        [sb.OutstandingLabel.Caption, expectedOut]));
    Check('StatusText mentions the live element count',
      Pos(Format('%d live element', [CountLiveElements]), sb.StatusText) > 0,
      sb.StatusText);
    sb.HinterDblClick(nil);
    Check('HinterDblClick rewrites the hint from fresh data',
      Pos('memorized', LowerCase(sb.Hinter.Caption)) > 0, '"' + sb.Hinter.Caption + '"');
  finally
    sb.Free;
  end;
end;

{ ---------------------------------------------------------------- D 进度框 }
procedure TestProgressBox;
var
  pb: TProgressBox;
begin
  Head('D  uProgressBox: Start / Update / Cancel 语义');
  pb := TProgressBox.Create(Application);
  try
    pb.StartProgress('D-3 test', 10);
    Check('StartProgress sets total', Pos('total=10', pb.ProgressText) > 0,
      pb.ProgressText);
    pb.UpdateProgress(3, 'step 3');
    Check('UpdateProgress advances passed', Pos('passed=3', pb.ProgressText) > 0,
      pb.ProgressText);
    pb.AddError;
    pb.CancelClick(nil);
    Check('CancelClick sets the cancelled flag', pb.Cancelled, pb.ProgressText);
    Check('CancelClick disables the button', not pb.Cancel.Enabled,
      BoolToStr(pb.Cancel.Enabled, 'enabled', 'disabled'));
    Check('cancelled dialog keeps reporting',
      Pos('Cancelling', pb.ReportLabel.Caption) > 0, pb.ReportLabel.Caption);
    Check('TimePassed label is a real clock value',
      (Length(pb.TimePassed.Caption) = 8) and (pb.TimePassed.Caption[3] = ':'),
      pb.TimePassed.Caption);
    Check('Memory label is a real heap figure',
      Pos('MB', pb.Memory.Caption) > 0, pb.Memory.Caption);
  finally
    pb.Free;
  end;
end;

{ ---------------------------------------------------------------- E WebDlg }
procedure TestWebDlg;
var
  dlg: TWebDlg;
  n0, n1, n2, n3, n4, n5: Integer;
  i: Integer;
begin
  Head('E  uWebDlg: Close* / BrowseDuplicates（清单语义）');
  WriteListFile(Root, 'webimport.txt',
    ['text|C:\docs\alpha.html|Alpha article',
     'text|C:\docs\beta.html|Beta article',
     'html|C:\docs\alpha.html|Alpha article',
     'link|C:\docs\gamma.html|Gamma article',
     'text|C:\docs\beta.html|Beta duplicate']);
  dlg := TWebDlg.Create(Application);
  try
    dlg.FormShow(nil);
    n0 := dlg.ArticleCount;
    L(Format('  after load: articles=%d checked=%d', [n0, dlg.CheckedCount]));
    Check('5 rows loaded from webimport.txt', n0 = 5, IntToStr(n0));

    { 取消勾选第 0 行，然后 Close checked 应只移除这一行 }
    for i := 0 to dlg.ListBox1.Items.Count - 1 do
      dlg.ListBox1.Checked[i] := False;
    dlg.ListBox1.Checked[0] := True;
    dlg.ListBox1ClickCheck(nil);
    dlg.MICloseCheckedClick(nil);
    n1 := dlg.ArticleCount;
    L('  ' + dlg.StatusText);
    Check('Close checked dropped exactly the 1 checked row', n1 = n0 - 1,
      Format('%d -> %d', [n0, n1]));

    { 再载入一次，测 current / duplicates / unselected / all }
    dlg.FormShow(nil);
    n0 := dlg.ArticleCount;
    dlg.ListBox1.ItemIndex := 0;
    dlg.MICloseCurrentClick(nil);
    n2 := dlg.ArticleCount;
    L('  ' + dlg.StatusText);
    Check('Close current dropped exactly one row', n2 = n0 - 1,
      Format('%d -> %d', [n0, n2]));

    dlg.MICloseDuplicatesClick(nil);
    n3 := dlg.ArticleCount;
    L('  ' + dlg.StatusText);
    Check('Close duplicates dropped the duplicate rows', n3 < n2,
      Format('%d -> %d', [n2, n3]));

    for i := 0 to dlg.ListBox1.Items.Count - 1 do
      dlg.ListBox1.Checked[i] := (i = 0);
    dlg.ListBox1ClickCheck(nil);
    dlg.MICloseUnselectedClick(nil);
    n4 := dlg.ArticleCount;
    L('  ' + dlg.StatusText);
    Check('Close unselected keeps only checked rows', n4 = 1,
      Format('%d -> %d', [n3, n4]));

    dlg.CloseAll1Click(nil);
    n5 := dlg.ArticleCount;
    L('  ' + dlg.StatusText);
    Check('Close all empties the list', n5 = 0, Format('%d -> %d', [n4, n5]));

    dlg.FormShow(nil);
    dlg.BrowseDuplicatesClick(nil);
    Check('BrowseDuplicates reports the real duplicate count',
      (Pos('duplicate', LowerCase(dlg.StatusText)) > 0) and
      (Pos('report', LowerCase(dlg.StatusText)) > 0), dlg.StatusText);
  finally
    dlg.Free;
  end;
end;

{ ---------------------------------------------------------------- F 旋转窗体 }
procedure TestRotateForm;
var
  rf: TRotateForm;
  msg: string;
begin
  Head('F  uRotateForm: SelectSubset 读真实 subsets\*.sub');
  rf := TRotateForm.Create(Application);
  try
    rf.FormShow(nil);
    L('  loaded=' + BoolToStr(rf.DataLoaded, 'yes', 'no'));
    L('  subsets: ' + rf.SubsetNames);
    Check('SubsetNames lists learn.sub with its slot count',
      Pos('learn(5 slots)', rf.SubsetNames) > 0, rf.SubsetNames);
    Check('SelectSubset(learn) returns true', rf.SelectSubset('learn', msg), msg);
    L('  ' + msg);
    Check('subset stats count 5 live elements', Pos('5 live element', msg) > 0, msg);
    Check('subset stats report item/topic split',
      (Pos('items', msg) > 0) and (Pos('topics', msg) > 0), msg);
    Check('status line carries the subset result',
      Pos('subset', LowerCase(rf.StatusText)) > 0, rf.StatusText);
    Check('SelectSubset on a missing file fails honestly',
      not rf.SelectSubset('definitely_missing', msg), msg);
  finally
    rf.Free;
  end;
end;

{ ---------------------------------------------------------------- G 复习图 }
procedure TestRepGraph;
var
  rg: TRepGraphDlg;
  live: Integer;
begin
  Head('G  uRepGraphDlg: 真实 ElementInfo 数据');
  rg := TRepGraphDlg.Create(Application);
  try
    live := CountLiveElements;
    L('  ' + rg.GraphSummary);
    Check('point count equals the live element count', rg.PointCount = live,
      Format('%d vs %d', [rg.PointCount, live]));
    Check('summary carries history rows and intervals',
      (Pos('history=', rg.GraphSummary) > 0) and
      (Pos('maxInterval=', rg.GraphSummary) > 0), rg.GraphSummary);
    rg.PaintBox1.Width := 700;
    rg.PaintBox1.Height := 400;
    rg.PaintBox1Paint(nil);
    Check('PaintBox1Paint runs on the real data', True, 'drawn 700x400');
  finally
    rg.Free;
  end;
end;

{ ---------------------------------------------------------------- H 内存窗体 }
procedure TestMemForm;
var
  mf: TMemForm;
  expected: Int64;
  summary: string;
begin
  Head('H  uMemForm: 真实堆用量 + 集合磁盘占用');
  mf := TMemForm.Create(Application);
  try
    expected := OurCollectionBytes;
    mf.FormShow(nil);
    summary := mf.TimelineSummary;
    L('  ' + summary);
    L('  expected collection bytes: ' + IntToStr(expected));
    Check('one sample was appended', Pos('samples=1', summary) > 0, summary);
    Check('heap sample is positive', Pos('heapCur=0', summary) = 0, summary);
    Check('collection bytes match an independent recount',
      Pos('diskCur=' + IntToStr(expected), summary) > 0, summary);
    mf.PaintBox1.Width := 600;
    mf.PaintBox1.Height := 300;
    mf.PaintBox1Paint(nil);
    Check('PaintBox1Paint runs', True, 'drawn 600x300');
  finally
    mf.Free;
  end;
end;

{ ---------------------------------------------------------------- I 密码 }
procedure TestPassword;
var
  dlg: TPasswordDlg;
  iniPath: string;
  ini: TIniFile;
  canClose: Boolean;
begin
  Head('I  uPasswordDlg: collection.ini [Access] Password 校验');
  iniPath := IncludeTrailingPathDelimiter(Root) + 'collection.ini';
  ini := TIniFile.Create(iniPath);
  try
    ini.WriteString('Access', 'Password', 'd3pass');
  finally
    ini.Free;
  end;
  dlg := TPasswordDlg.Create(Application);
  try
    dlg.FormShow(nil);
    L('  ' + dlg.StatusText);
    Check('expected password read from collection.ini',
      dlg.ExpectedPassword = 'd3pass', '"' + dlg.ExpectedPassword + '"');
    Check('correct password verifies', dlg.VerifyPassword('d3pass'),
      'd3pass');
    Check('wrong password is rejected', not dlg.VerifyPassword('nope'),
      'nope');
    dlg.PasswordEdit.Text := 'd3pass';
    dlg.ModalResult := mrOk;
    canClose := False;
    dlg.FormCloseQuery(nil, canClose);
    Check('FormCloseQuery accepts the right password', canClose and
      (dlg.StatusText = 'unlocked'), dlg.StatusText);
  finally
    dlg.Free;
  end;
  { 收尾：别把测试口令留在集合副本里 }
  ini := TIniFile.Create(iniPath);
  try
    ini.DeleteKey('Access', 'Password');
  finally
    ini.Free;
  end;
end;

{ ---------------------------------------------------------------- J 播放器 }
procedure TestPlayerForm;
var
  pf: TPlayerForm;
  s1, s2, s3: string;
begin
  Head('J  uPlayerForm: URecord / UPlay / UCancel 真实状态');
  pf := TPlayerForm.Create(Application);
  try
    pf.UPlayClick(nil);
    s1 := pf.StatusText;
    L('  UPlay (no recording): ' + s1);
    Check('UPlay without a recording says so', Pos('no user recording', s1) > 0, s1);

    pf.URecordClick(nil);
    s2 := pf.StatusText;
    L('  URecord: ' + s2);
    Check('URecord either starts a real recorder or reports the MCI error',
      (Pos('recording to', s2) > 0) or (Pos('URecord:', s2) > 0), s2);

    pf.UCancelClick(nil);
    s3 := pf.StatusText;
    L('  UCancel: ' + s3);
    Check('UCancel reports discarding (or nothing to discard)',
      (Pos('discarded', s3) > 0) or (Pos('nothing to discard', s3) > 0) or
      (Pos('no user recording', s3) > 0), s3);
  finally
    pf.Free;
  end;
end;

{ ---------------------------------------------------------------- K 小窗体 }
procedure TestSmallWindows;
var
  adlg: TAddressDlg;
  vbr: TVBrowser;
  key: Word;
  shift: TShiftState;
begin
  Head('K  uAddressDlg / uVBrowser 语义');
  adlg := TAddressDlg.Create(Application);
  try
    L('  create: ' + adlg.StatusText);
    key := VK_ESCAPE;
    shift := [];
    adlg.FormKeyDown(nil, key, shift);
    Check('Esc marks the dialog cancelled', Pos('cancelled', adlg.StatusText) > 0,
      adlg.StatusText);
    Check('Esc closes the dialog', not adlg.Visible, 'Visible=False');
  finally
    adlg.Free;
  end;
  vbr := TVBrowser.Create(Application);
  try
    vbr.MIcloseClick(nil);
    Check('VBrowser Close menu closes the window',
      (Pos('closing', vbr.StatusText) > 0) or (Pos('closed', vbr.StatusText) > 0),
      vbr.StatusText);
  finally
    vbr.Free;
  end;
end;

var
  logPath: string;
  i: Integer;

begin
  LogFile := TStringList.Create;
  try
    Root := ExcludeTrailingPathDelimiter(Opt('root', ''));
    logPath := Opt('log', '');
    GLogPath := logPath;
    if Root = '' then
    begin
      WriteLn('usage: testd3.exe --root=<collection> [--log=<file>]');
      Halt(2);
    end;
    Application.Initialize;
    SetDefaultCollection(Root);
    LogFile.Add('D-3 verification harness');
    LogFile.Add('collection: ' + Root);
    LogFile.Add('SM_INTERVAL_INT_OFFSET field reference: smsched');
    try
      TestGeometry;
      TestStatBar;
      TestProgressBox;
      TestWebDlg;
      TestRotateForm;
      TestRepGraph;
      TestMemForm;
      TestPassword;
      TestPlayerForm;
      TestSmallWindows;
    except
      on E: Exception do
      begin
        Inc(Failures);
        L('EXCEPTION: ' + E.ClassName + ': ' + E.Message);
      end;
    end;
    LogFile.Add('');
    if Failures = 0 then
      LogFile.Add('RESULT: ALL PASS')
    else
      LogFile.Add(Format('RESULT: %d FAILED', [Failures]));
    if logPath <> '' then
      LogFile.SaveToFile(logPath);
    for i := 0 to LogFile.Count - 1 do
      WriteLn(LogFile[i]);
    if Failures = 0 then
      Halt(0)
    else
      Halt(1);
  finally
    LogFile.Free;
  end;
end.
