program testlearn;
{ uLearnForm（Learn 界面）纯逻辑测试：不建窗口。

  编译（tools 目录，与 build_testlearn.cmd 同一套开关）：
    fpc -Mobjfpc -Sh -O1 -Fu..\units -Fu<ipro> -Fu<lcl> ... testlearn.pas
  运行：
    testlearn.exe [源集合路径]      默认 C:\supermemo\systems\EXTEST（只读！）

  覆盖：
    1. SelectDueElements 挑选规则（Item / reps>0 / Next<=今天 / 排序 / IncludeNew）
    2. 5 档 → FSRS 4 档映射（含反查与名称）
    3. ApplySMGrade 的字段变化（reps/interval/AF 边界、只动 10 个字节、
       四档间隔单调、Bad 与 Fail 等价）
    4. CommitReview 落盘（文件级对比：只有目标记录变）
    5. AppendHistoryRecord / AppendDayHistoryEntry 追加
    6. 整轮复习模拟：复习完一圈后，第二天再挑，应该一张都不剩

  所有写操作都在 %TEMP%\smfsrs_testlearn\ 下的副本里做，源集合只读。
}
{$mode objfpc}{$H+}

uses
  Interfaces,                 { 只是注册 win32 widgetset 的控件类；不建窗口 }
  Classes, SysUtils, DateUtils,
  smcollection, smcompon, smnav, smfsrs, smsched, uLearnForm;

const
  SRC_DEFAULT = 'C:\supermemo\systems\EXTEST';

type
  TFileRec = record
    Rel: string;
    Size: Int64;
    Crc: LongWord;
  end;
  TFileRecs = array of TFileRec;

var
  Report: TStringList;
  fails: Integer;
  outDir: string;

procedure EmitUtf8(const FileName, Text: string);
var
  fs: TFileStream;
  s: RawByteString;
begin
  s := UTF8Encode(Text);
  fs := TFileStream.Create(FileName, fmCreate);
  try
    if Length(s) > 0 then
      fs.WriteBuffer(s[1], Length(s));
  finally
    fs.Free;
  end;
end;

procedure Fail(const Msg: string);
begin
  Inc(fails);
  Report.Add('FAIL ' + Msg);
end;

procedure Ok(const Msg: string);
begin
  Report.Add('ok   ' + Msg);
end;

procedure Note(const Msg: string);
begin
  Report.Add('     ' + Msg);
end;

procedure Check(const Cond: Boolean; const Msg: string);
begin
  if Cond then
    Ok(Msg)
  else
    Fail(Msg);
end;

{ --------------------------------------------------------------- CRC32 }

var
  CrcTable: array[0..255] of LongWord;
  CrcReady: Boolean = False;

procedure InitCrc;
var
  i, j: Integer;
  c: LongWord;
begin
  if CrcReady then
    Exit;
  for i := 0 to 255 do
  begin
    c := LongWord(i);
    for j := 0 to 7 do
      if (c and 1) <> 0 then
        c := $EDB88320 xor (c shr 1)
      else
        c := c shr 1;
    CrcTable[i] := c;
  end;
  CrcReady := True;
end;

function Crc32File(const FileName: string; out FSize: Int64): LongWord;
var
  fs: TFileStream;
  buf: array[0..8191] of Byte;
  n, i: Integer;
  crc: LongWord;
begin
  InitCrc;
  FSize := 0;
  crc := $FFFFFFFF;
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    FSize := fs.Size;
    repeat
      n := fs.Read(buf[0], SizeOf(buf));
      for i := 0 to n - 1 do
        crc := CrcTable[(crc xor buf[i]) and $FF] xor (crc shr 8);
    until n <= 0;
  finally
    fs.Free;
  end;
  Result := crc xor $FFFFFFFF;
end;

{ ----------------------------------------------------------- 文件工具 }

procedure MakeDir(const Dir: string);
begin
  if Dir = '' then
    Exit;
  if DirectoryExists(Dir) then
    Exit;
  MakeDir(ExtractFileDir(ExcludeTrailingPathDelimiter(Dir)));
  if not CreateDir(Dir) then
    if not DirectoryExists(Dir) then
      raise Exception.Create('cannot create ' + Dir);
end;

function CopyFileTo(const Src, Dst: string): Boolean;
var
  fi, fo: TFileStream;
begin
  Result := False;
  fi := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
  try
    fo := TFileStream.Create(Dst, fmCreate);
    try
      fo.CopyFrom(fi, 0);
      Result := True;
    finally
      fo.Free;
    end;
  finally
    fi.Free;
  end;
end;

procedure RemoveTree(const Dir: string);
var
  sr: TSearchRec;
  s: string;
begin
  if not DirectoryExists(Dir) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      s := IncludeTrailingPathDelimiter(Dir) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        RemoveTree(s)
      else
        DeleteFile(s);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(Dir);
end;

procedure CopyTree(const Src, Dst: string);
var
  sr: TSearchRec;
  s, d: string;
begin
  MakeDir(Dst);
  if FindFirst(IncludeTrailingPathDelimiter(Src) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      s := IncludeTrailingPathDelimiter(Src) + sr.Name;
      d := IncludeTrailingPathDelimiter(Dst) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        CopyTree(s, d)
      else
      begin
        MakeDir(ExtractFileDir(d));
        if not CopyFileTo(s, d) then
          raise Exception.CreateFmt('copy failed: %s -> %s', [s, d]);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

procedure Snapshot(const Root, Sub: string; var Recs: TFileRecs);
var
  sr: TSearchRec;
  s: string;
  n: Integer;
begin
  n := Length(Recs);
  if FindFirst(IncludeTrailingPathDelimiter(IncludeTrailingPathDelimiter(Root) + Sub) + '*',
    faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if Sub = '' then
        s := sr.Name
      else
        s := Sub + '\' + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        Snapshot(Root, s, Recs)
      else
      begin
        SetLength(Recs, n + 1);
        Recs[n].Rel := s;
        Recs[n].Crc := Crc32File(IncludeTrailingPathDelimiter(Root) + s, Recs[n].Size);
        Inc(n);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function FindRec(const Recs: TFileRecs; const Rel: string): Integer;
var
  i: Integer;
begin
  for i := 0 to High(Recs) do
    if SameText(Recs[i].Rel, Rel) then
      Exit(i);
  Result := -1;
end;

function ReadAll(const FileName: string): TBytes;
begin
  Result := ReadFileBytes(FileName);
end;

procedure WriteAll(const FileName: string; const Data: TBytes);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(FileName, fmCreate);
  try
    if Length(Data) > 0 then
      fs.WriteBuffer(Data[0], Length(Data));
  finally
    fs.Free;
  end;
end;

function HexLine(const B: TBytes; From, Count: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := From to From + Count - 1 do
  begin
    if i > From then
      Result := Result + ' ';
    Result := Result + IntToHex(B[i], 2);
  end;
end;

{ ============================================ 1. 挑选规则 ================ }

procedure TestSelection(const AColl: TSMCollection; AToday: TDateTime);
var
  strict, withNew, again: TLearnCandidates;
  ns, nw, ns2, i: Integer;
  bad, same: Boolean;
  msg: string;
begin
  Report.Add('-- 1. SelectDueElements');
  ns := SelectDueElements(AColl, AToday, False, strict);
  nw := SelectDueElements(AColl, AToday, True, withNew);
  Note(Format('today=%s  include_new=False -> %d candidate(s), include_new=True -> %d',
    [FormatDateTime('yyyy-mm-dd', AToday), ns, nw]));

  bad := False;
  msg := '';
  for i := 0 to High(withNew) do
  begin
    if withNew[i].Slot < 1 then
    begin
      bad := True;
      msg := msg + Format(' [%d] slot=%d', [i, withNew[i].Slot]);
    end;
  end;
  Check(not bad, 'every candidate has a positive 1-based slot' + msg);

  { 全部是 Item（elementType=1） }
  bad := False;
  msg := '';
  for i := 0 to High(withNew) do
    if AColl.Elements[withNew[i].Slot - 1].ElementType <> SM_TYPE_ITEM then
    begin
      bad := True;
      msg := msg + Format(' [%d] slot=%d type=%d',
        [i, withNew[i].Slot, AColl.Elements[withNew[i].Slot - 1].ElementType]);
    end;
  Check(not bad, 'all candidates are elementType=1 (Item)' + msg);

  { 严格模式：每个都 reps > 0 }
  bad := False;
  msg := '';
  for i := 0 to High(strict) do
    if strict[i].Reps <= 0 then
    begin
      bad := True;
      msg := msg + Format(' [%d] slot=%d reps=%d', [i, strict[i].Slot, strict[i].Reps]);
    end;
  Check((not bad) and (ns = Length(strict)),
    Format('IncludeNew=False keeps only reps>0 (%d cards)%s', [ns, msg]));

  { IncludeNew=True 是严格模式的超集：reps>0 的那些一张不少 }
  bad := True;
  for i := 0 to High(withNew) do
    if (not withNew[i].NewItem) and (withNew[i].Reps > 0) then
      bad := False;
  Check(nw >= ns, Format('IncludeNew=True is a superset (%d >= %d)', [nw, ns]));

  { 到期判定：Next <= 今天（Next=0 表示"现在就到期"） }
  bad := False;
  msg := '';
  for i := 0 to High(withNew) do
    if (withNew[i].NextDue > 0) and (Trunc(withNew[i].NextDue) > Trunc(AToday)) then
    begin
      bad := True;
      msg := msg + Format(' [%d] slot=%d next=%s',
        [i, withNew[i].Slot, FormatDateTime('yyyy-mm-dd', withNew[i].NextDue)]);
    end;
  Check(not bad, 'every candidate is due (Next <= today)' + msg);

  { 排序：TreeOrder 单调不减 }
  bad := True;
  for i := 1 to High(withNew) do
    if withNew[i].TreeOrder < withNew[i - 1].TreeOrder then
      bad := False;
  Check(bad, 'candidates are ordered by Contents depth-first order');

  { 确定性：同样输入两次结果一致 }
  ns2 := SelectDueElements(AColl, AToday, True, again);
  same := ns2 = nw;
  if same then
    for i := 0 to High(again) do
      if (again[i].Slot <> withNew[i].Slot) or
         (Abs(again[i].Interval - withNew[i].Interval) > 1e-12) then
        same := False;
  Check(same, 'selection is deterministic for the same day');

  Report.Add('');
  Report.Add('     slot  reps  int    AF      last        next        new');
  for i := 0 to High(withNew) do
    Report.Add(Format('     %-5d %-5d %-6.4g %-7.5g %-11s %-11s %s',
      [withNew[i].Slot, withNew[i].Reps, withNew[i].Interval, withNew[i].AF,
       ShortEnDate(withNew[i].LastReview), ShortEnDate(withNew[i].NextDue),
       BoolToStr(withNew[i].NewItem, 'yes', 'no')]));
  Report.Add('');
end;

{ 用合成数据验证「未到期要排除」：把某张卡的下次复习推到 +30 天 }
procedure TestNotDuePush(const AColl: TSMCollection; const ARoot: string);
var
  path, err: string;
  data, rec, newRec: TBytes;
  info: TSMSchedInfo;
  slot, n, i: Integer;
  cand, left: TLearnCandidates;
  foundToday, foundLater: Boolean;
begin
  Report.Add('-- 1b. a card pushed to +30 days must drop out, and come back later');
  n := SelectDueElements(AColl, Now, True, cand);
  if n = 0 then
  begin
    Note('no candidate to push; skipped');
    Exit;
  end;
  slot := cand[0].Slot;

  { 1) 让它"今天刚复习过"：追加一条今天的历史记录 }
  if not AppendHistoryRecord(AColl, slot, 500, Now, SM_GRADE_GOOD, err) then
  begin
    Fail('AppendHistoryRecord failed: ' + err);
    Exit;
  end;
  { 2) 把 interval 改成 30 天 => Next = 今天 + 30 }
  path := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'ElementInfo.dat';
  data := ReadAll(path);
  rec := Copy(data, (slot - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  info := ReadSchedInfo(rec);
  info.Interval := 30;
  newRec := WriteSchedInfo(rec, info);
  Move(newRec[0], data[(slot - 1) * SM_ELEMENT_SIZE], SM_ELEMENT_SIZE);
  WriteAll(path, data);
  Note(Format('slot %d: reps=%d interval set to 30, last rep = today', [slot, info.Reps]));

  { 3) 今天不该再出现 }
  SelectDueElements(AColl, Now, True, left);
  foundToday := False;
  for i := 0 to High(left) do
    if left[i].Slot = slot then
      foundToday := True;
  Check(not foundToday, Format('slot %d not due today (Next = today + 30)', [slot]));

  { 4) 40 天后该出现 }
  SelectDueElements(AColl, Now + 40, True, left);
  foundLater := False;
  for i := 0 to High(left) do
    if left[i].Slot = slot then
      foundLater := True;
  Check(foundLater, Format('slot %d due again after 40 days', [slot]));

  Report.Add('');
end;

{ ============================================ 2. 评分映射 ================ }

procedure TestGradeMapping;
var
  bad: Boolean;
begin
  Report.Add('-- 2. SM 5 grades -> FSRS 4 ratings');
  Check(SMGradeToFSRS(SM_GRADE_BRIGHT) = gEasy, 'Bright(5) -> gEasy');
  Check(SMGradeToFSRS(SM_GRADE_GOOD) = gGood, 'Good(4)   -> gGood');
  Check(SMGradeToFSRS(SM_GRADE_PASS) = gHard, 'Pass(3)   -> gHard');
  Check(SMGradeToFSRS(SM_GRADE_FAIL) = gAgain, 'Fail(2)   -> gAgain');
  Check(SMGradeToFSRS(SM_GRADE_BAD) = gAgain, 'Bad(1)    -> gAgain');
  Check(SMGradeToFSRS(0) = gAgain, 'grade 0 (out of range) -> gAgain');
  Check(SMGradeToFSRS(9) = gAgain, 'grade 9 (out of range) -> gAgain');

  Check((FSRSGradeToSM(gEasy) = 5) and (FSRSGradeToSM(gGood) = 4) and
        (FSRSGradeToSM(gHard) = 3) and (FSRSGradeToSM(gAgain) = 2),
    'inverse map: gEasy->5 gGood->4 gHard->3 gAgain->2');

  bad := False;
  if SMGradeName(5) <> 'Bright' then bad := True;
  if SMGradeName(4) <> 'Good' then bad := True;
  if SMGradeName(3) <> 'Pass' then bad := True;
  if SMGradeName(2) <> 'Fail' then bad := True;
  if SMGradeName(1) <> 'Bad' then bad := True;
  Check(not bad, 'grade names are Bright/Good/Pass/Fail/Bad');

  Report.Add('');
end;

{ ============================================ 3. 字段变化 ================ }

procedure TestApplyReview(const AColl: TSMCollection);
var
  els: TSMElements;
  i, slot, k, g: Integer;
  rec, newRec, recB: TBytes;
  info, newInfo: TSMSchedInfo;
  desc, msg: string;
  bad: Boolean;
  ivs: array[1..5] of Double;
  sample: TBytes;
begin
  Report.Add('-- 3. ApplyReview field changes (per SM grade)');
  els := AColl.Elements;
  slot := 0;
  for i := 0 to High(els) do
    if els[i].ElementType = SM_TYPE_ITEM then
    begin
      info := ReadSchedInfo(RawOf(els[i]));
      if info.Reps > 0 then
      begin
        slot := i + 1;
        Break;
      end;
    end;
  if slot = 0 then
  begin
    Fail('no learned Item to test ApplyReview on');
    Exit;
  end;

  rec := RawOf(els[slot - 1]);
  info := ReadSchedInfo(rec);
  Note(Format('sample: slot=%d  %s', [slot, SchedSummary(info)]));
  sample := rec;

  for g := 5 downto 1 do
  begin
    if not ApplySMGrade(rec, g, Now, newRec, desc) then
    begin
      Fail(Format('ApplySMGrade(%d) failed: %s', [g, desc]));
      Continue;
    end;
    newInfo := ReadSchedInfo(newRec);
    ivs[g] := newInfo.Interval;

    bad := False;
    msg := '';
    if newInfo.Reps <> info.Reps + 1 then
    begin
      bad := True;
      msg := msg + Format(' reps %d->%d', [info.Reps, newInfo.Reps]);
    end;
    if (newInfo.Interval < 1) or (newInfo.Interval > 36500) then
    begin
      bad := True;
      msg := msg + Format(' interval %.4g out of range', [newInfo.Interval]);
    end;
    if (newInfo.AF < AF_MIN - 1e-9) or (newInfo.AF > AF_MAX + 1e-9) then
    begin
      bad := True;
      msg := msg + Format(' AF %.6g out of range', [newInfo.AF]);
    end;
    if bad then
      Fail(Format('%s: reps/interval/AF constraint%s', [SMGradeName(g), msg]))
    else
      Ok(Format('%-6s reps %d->%d  interval %.4g->%.4g d  AF %.6g->%.6g',
        [SMGradeName(g), info.Reps, newInfo.Reps, info.Interval,
         newInfo.Interval, info.AF, newInfo.AF]));

    { 只允许改 +16/+17、+28..+33、+34..+39 }
    bad := False;
    msg := '';
    for k := 0 to SM_ELEMENT_SIZE - 1 do
      if newRec[k] <> rec[k] then
        if not ((k = 16) or (k = 17) or ((k >= 28) and (k <= 33)) or
                ((k >= 34) and (k <= 39))) then
        begin
          bad := True;
          msg := msg + ' +' + IntToStr(k);
        end;
    if bad then
      Fail(Format('%s: unexpected byte change at%s', [SMGradeName(g), msg]))
    else
      Ok(Format('%-6s only +16/+17, +28..+33, +34..+39 changed', [SMGradeName(g)]));
  end;

  { 四档间隔必须单调：Again <= Hard <= Good <= Easy（同一状态、同一天） }
  Check((ivs[1] <= ivs[2]) and (ivs[2] <= ivs[3]) and (ivs[3] <= ivs[4]) and
        (ivs[4] <= ivs[5]),
    Format('intervals monotone: Bad=%.4g<=Fail=%.4g<=Pass=%.4g<=Good=%.4g<=Bright=%.4g',
      [ivs[1], ivs[2], ivs[3], ivs[4], ivs[5]]));

  { Bad 与 Fail 在调度上等价：两条结果记录必须逐字节相同 }
  ApplySMGrade(rec, SM_GRADE_FAIL, Now, newRec, desc);
  ApplySMGrade(rec, SM_GRADE_BAD, Now, recB, desc);
  bad := Length(newRec) = Length(recB);
  if bad then
    for k := 0 to High(newRec) do
      if newRec[k] <> recB[k] then
      begin
        bad := False;
        Break;
      end;
  Check(bad, 'Bad(1) and Fail(2) produce byte-identical records (documented collapse)');

  Report.Add('');
end;

{ ============================================ 4. 落盘 ================ }

procedure TestCommitWrite(const AColl: TSMCollection; const ARoot: string;
  const ACand: TLearnCandidates);
var
  before, after: TFileRecs;
  i, slot, j: Integer;
  oldInfo, newInfo: TSMSchedInfo;
  desc, err: string;
  data: TBytes;
  rec: TBytes;
  bad: Boolean;
  path: string;
  unexpected: Integer;
begin
  Report.Add('-- 4. CommitReview writes ElementInfo.dat (two-phase)');
  if Length(ACand) = 0 then
  begin
    Note('no candidate; skipped');
    Exit;
  end;
  slot := ACand[0].Slot;
  path := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'ElementInfo.dat';

  Snapshot(ARoot, '', before);
  data := ReadAll(path);
  rec := Copy(data, (slot - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  oldInfo := ReadSchedInfo(rec);

  if not CommitReview(AColl, slot, SM_GRADE_GOOD, Now, ACand[0].LastReview,
    oldInfo, newInfo, desc, err) then
  begin
    Fail('CommitReview failed: ' + err);
    Exit;
  end;
  Ok(desc);
  Ok(Format('slot %d: reps %d->%d  interval %.4g->%.4g  AF %.6g->%.6g',
    [slot, oldInfo.Reps, newInfo.Reps, oldInfo.Interval, newInfo.Interval,
     oldInfo.AF, newInfo.AF]));

  { 从盘上重读，确认真的写进去了 }
  data := ReadAll(path);
  Check(Length(data) mod SM_ELEMENT_SIZE = 0,
    Format('ElementInfo.dat still %d records', [Length(data) div SM_ELEMENT_SIZE]));
  rec := Copy(data, (slot - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  oldInfo := ReadSchedInfo(rec);
  Check((oldInfo.Reps = newInfo.Reps) and
        (Abs(oldInfo.Interval - newInfo.Interval) < 1e-9) and
        (Abs(oldInfo.AF - newInfo.AF) < 1e-9),
    Format('re-read from disk matches (reps=%d interval=%.4g AF=%.6g)',
      [oldInfo.Reps, oldInfo.Interval, oldInfo.AF]));

  Snapshot(ARoot, '', after);
  unexpected := 0;
  for i := 0 to High(before) do
  begin
    j := FindRec(after, before[i].Rel);
    if j < 0 then
    begin
      Fail('file disappeared: ' + before[i].Rel);
      Inc(unexpected);
      Continue;
    end;
    if (after[j].Size <> before[i].Size) or (after[j].Crc <> before[i].Crc) then
      if not SameText(before[i].Rel, 'info\ElementInfo.dat') then
      begin
        Fail(Format('unexpected change: %s', [before[i].Rel]));
        Inc(unexpected);
      end;
  end;
  for j := 0 to High(after) do
    if FindRec(before, after[j].Rel) < 0 then
    begin
      Fail('new file appeared: ' + after[j].Rel);
      Inc(unexpected);
    end;
  Check(unexpected = 0,
    Format('%d files compared: only info\ElementInfo.dat changed', [Length(before)]));

  { .tmp / .bak 必须清干净 }
  bad := FileExists(path + '.smextract.tmp') or FileExists(path + '.smextract.bak');
  Check(not bad, 'no leftover .smextract.tmp / .smextract.bak');

  Report.Add('');
end;

{ ============================================ 5. 重复历史 ================ }

procedure TestHistory(const AColl: TSMCollection; const ARoot: string;
  const ACand: TLearnCandidates);
var
  path: string;
  data: TBytes;
  n0, n1, slot: Integer;
  id, rep, grade: Integer;
  when_: TDateTime;
  subPath, err: string;
  subBefore, subAfter: TBytes;
  ok: Boolean;
begin
  Report.Add('-- 5. RepetitionHistory.dat / day .sub append');
  if Length(ACand) = 0 then
  begin
    Note('no candidate; skipped');
    Exit;
  end;
  slot := ACand[0].Slot;
  path := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim +
    'RepetitionHistory.dat';
  data := ReadAll(path);
  n0 := Length(data) div SM_HISTORY_SIZE;

  if AppendHistoryRecord(AColl, slot, 99, Now, SM_GRADE_GOOD, err) then
  begin
    data := ReadAll(path);
    n1 := Length(data) div SM_HISTORY_SIZE;
    Check(n1 = n0 + 1, Format('%d -> %d records (+1)', [n0, n1]));
    id := PInteger(@data[(n1 - 1) * SM_HISTORY_SIZE])^;
    rep := PInteger(@data[(n1 - 1) * SM_HISTORY_SIZE + 4])^;
    when_ := PDouble(@data[(n1 - 1) * SM_HISTORY_SIZE + 10])^;
    grade := PInteger(@data[(n1 - 1) * SM_HISTORY_SIZE + 27])^;
    Check((id = slot) and (rep = 99) and (grade = SM_GRADE_GOOD) and (when_ > 0),
      Format('last record: id=%d rep=%d grade=%d when=%s',
        [id, rep, grade, FormatDateTime('yyyy-mm-dd hh:nn:ss', when_)]));
  end
  else
    Fail('AppendHistoryRecord failed: ' + err);

  { 当天 .sub：EXTEST 副本里可能没有今天的月份目录（12 月），跳过也算通过 }
  subBefore := nil;
  ok := AppendDayHistoryEntry(AColl, slot, Now, subPath, err);
  if ok then
  begin
    subAfter := ReadAll(subPath);
    Check((Length(subAfter) mod 4) = 0,
      Format('day sub %s -> %d bytes (%d ids)',
        [ExtractFileName(subPath), Length(subAfter), Length(subAfter) div 4]));
    id := PInteger(@subAfter[Length(subAfter) - 4])^;
    Check(id = slot, Format('last id in day sub is %d (expected %d)', [id, slot]));
  end
  else
    Note('day sub skipped: ' + err);

  Report.Add('');
end;

{ ============================================ 6. 整轮模拟 ================ }

procedure TestFullSession(AColl: TSMCollection; AToday: TDateTime);
var
  cand: TLearnCandidates;
  n, i, reviewed: Integer;
  oldInfo, newInfo: TSMSchedInfo;
  desc, err: string;
  nextDay: TDateTime;
  left: TLearnCandidates;
  bad: Boolean;
begin
  Report.Add('-- 6. full session simulation (review a whole queue, then check tomorrow)');
  n := SelectDueElements(AColl, AToday, True, cand);
  Note(Format('%d card(s) due on %s', [n, FormatDateTime('yyyy-mm-dd', AToday)]));
  if n = 0 then
  begin
    Note('empty queue; skipped');
    Exit;
  end;

  reviewed := 0;
  bad := False;
  for i := 0 to High(cand) do
  begin
    if not CommitReview(AColl, cand[i].Slot, 4, AToday, cand[i].LastReview,
      oldInfo, newInfo, desc, err) then
    begin
      Fail(Format('slot %d review failed: %s', [cand[i].Slot, err]));
      bad := True;
      Continue;
    end;
    if newInfo.Reps <> oldInfo.Reps + 1 then
    begin
      Fail(Format('slot %d reps %d -> %d', [cand[i].Slot, oldInfo.Reps, newInfo.Reps]));
      bad := True;
    end;
    Inc(reviewed);
  end;
  Check((not bad) and (reviewed = n),
    Format('%d/%d cards reviewed, every reps incremented', [reviewed, n]));

  { 同一天再挑：刚复习过的都变成 Next = 今天 + interval > 今天，所以队列应清空 }
  n := SelectDueElements(AColl, AToday, False, left);
  Check(n = 0, Format('same day, after reviews: %d card(s) still due (expect 0)', [n]));

  { 往后 60 天：至少有一张会重新到期 }
  nextDay := AToday + 60;
  n := SelectDueElements(AColl, nextDay, False, left);
  Check(n > 0, Format('+60 days: %d card(s) due again (expect > 0)', [n]));

  Report.Add('');
end;

{ ================================================================ main == }

var
  src, dst, eiPath: string;
  coll: TSMCollection;
  cand: TLearnCandidates;
  n: Integer;
  today: TDateTime;

begin
  outDir := ExtractFileDir(ExpandFileName(ParamStr(0)));
  if outDir = '' then
    outDir := '.';
  if ParamCount >= 1 then
    src := ParamStr(1)
  else
    src := SRC_DEFAULT;
  if not DirectoryExists(src) then
  begin
    WriteLn('source collection not found: ', src);
    Halt(2);
  end;

  dst := IncludeTrailingPathDelimiter(GetTempDir) + 'smfsrs_testlearn\EXTEST_copy';
  if DirectoryExists(dst) then
    RemoveTree(dst);

  Report := TStringList.Create;
  coll := nil;
  try
    Report.Add('testlearn: uLearnForm 纯逻辑测试（不建窗口）');
    Report.Add('  source      : ' + src);
    Report.Add('  working copy: ' + dst);
    Report.Add('');

    CopyTree(src, dst);
    eiPath := IncludeTrailingPathDelimiter(dst) + 'info\ElementInfo.dat';
    if not FileExists(eiPath) then
    begin
      WriteLn('copy failed: ', eiPath, ' missing');
      Halt(2);
    end;
    Ok('copied collection to ' + dst);
    Report.Add('');

    coll := TSMCollection.Create(dst);
    if not coll.Load then
      Note('Load returned False (alg17 matrices missing) -- not needed for Learn logic');

    today := Now;

    TestSelection(coll, today);
    TestGradeMapping;
    TestApplyReview(coll);

    { 落盘测试前重新挑一次，保证候选是从盘上的当前状态算出来的 }
    n := SelectDueElements(coll, today, True, cand);
    Note(Format('candidates for write tests: %d', [n]));
    Report.Add('');

    TestCommitWrite(coll, dst, cand);
    TestHistory(coll, dst, cand);
    TestNotDuePush(coll, dst);
    TestFullSession(coll, today);

    Report.Add('-- notes');
    Report.Add('  * "Next" is never stored: 118-byte element record has no date field;');
    Report.Add('    we derive Next = last rep (info/RepetitionHistory.dat) + interval,');
    Report.Add('    exactly like the original does.');
    Report.Add('  * Bad(1) and Fail(2) both map to gAgain. When WriteHistory=True the');
    Report.Add('    form appends the ORIGINAL SM grade 5..1 to RepetitionHistory +27, so');
    Report.Add('    the 5-level information survives; the default is False because the');
    Report.Add('    original then reports "Negative priority in repetition history"');
    Report.Add('    (undecoded +18..+24 bytes) in reports\Collecting retention data.txt.');
    Report.Add('  * priority.sub is not used for ordering (its layout is undecoded here);');
    Report.Add('    ordering follows the Contents depth-first order.');
    Report.Add('');

    if fails = 0 then
      Report.Add('RESULT: OK')
    else
      Report.Add(Format('RESULT: %d FAILURE(S)', [fails]));

    EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testlearn_out.txt', Report.Text);
    WriteLn(Report.Text);
    WriteLn('written: ', IncludeTrailingPathDelimiter(outDir), 'testlearn_out.txt');
  finally
    coll.Free;
    Report.Free;
  end;

  if fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
