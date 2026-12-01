program testsched;
{ SM-19 字段桥接端到端测试（smsched.pas）。

  编译：  cd tools
          fpc.exe -Mobjfpc -Fu"..\units" testsched.pas
  运行：  testsched.exe [源集合路径]
          默认 = C:\supermemo\systems\EXTEST（只读，绝不修改源集合）

  流程：
    1. 整棵复制源集合 -> <temp>\smfsrs_testsched\EXTEST_copy
    2. 找 reps=1 / interval=1.0 / AF≈1.1905 的那条元素记录
       （EXTEST 的 1-based 2 号元素，"AAA first paragraph ..."）
    3. smsched.ApplyReview 模拟一次 Good 评分
    4. 校验 reps 1->2、interval 变成 FSRS 值、AF ∈ [1.2,6.0]、
       除 +16/+17、+28..+33、+34..+39 这 10 个字节以外整条记录逐字节不变、
       其它元素记录与其它文件全部不变
    5. 写回副本的 info/ElementInfo.dat
    6. 打印每个元素「上次复习 + interval => 下次复习」，演示
       「下次复习日期不存盘、由原版现算」
    7. 报告写到 exe 同目录 testsched_out.txt（UTF-8）

  程序不启动原版（避免抢焦点/干扰其它实例）。报告末尾给出副本路径，
  用原版打开它即可确认兼容性。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, DateUtils, smnumcodec, smfsrs, smsched, smrealfactor;

const
  SRC_DEFAULT = 'C:\supermemo\systems\EXTEST';
  SEARCH_REPS = 1;
  SEARCH_INTERVAL = 1.0;
  SEARCH_AF = 1.1905;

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

{ 纯 FPC 控制台没有 FileUtil，自己实现两个 }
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

procedure CompareSnapshots(const Before, After: TFileRecs; const Ignore: string);
var
  i, j, unexpected: Integer;
begin
  unexpected := 0;
  for i := 0 to High(Before) do
  begin
    j := FindRec(After, Before[i].Rel);
    if j < 0 then
    begin
      Fail('file disappeared: ' + Before[i].Rel);
      Inc(unexpected);
      Continue;
    end;
    if (After[j].Size <> Before[i].Size) or (After[j].Crc <> Before[i].Crc) then
    begin
      if SameText(Before[i].Rel, Ignore) then
        Ok(Format('expected change: %s  %d -> %d bytes',
          [Before[i].Rel, Before[i].Size, After[j].Size]))
      else
      begin
        Fail(Format('unexpected change: %s  crc %x -> %x',
          [Before[i].Rel, Before[i].Crc, After[j].Crc]));
        Inc(unexpected);
      end;
    end;
  end;
  for j := 0 to High(After) do
    if FindRec(Before, After[j].Rel) < 0 then
    begin
      Fail('new file appeared: ' + After[j].Rel);
      Inc(unexpected);
    end;
  if unexpected = 0 then
    Ok(Format('%d files compared, nothing but %s changed',
      [Length(Before), Ignore]));
end;

function ReadAll(const FileName: string): TBytes;
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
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

{ --------------------------------------------- 重复历史（只读，用来看 Last） }

function MonthFromName(const s: string): Integer;
const
  NAMES: array[1..12] of string =
    ('jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec');
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to 12 do
    if SameText(Copy(s, 1, 3), NAMES[i]) then
      Exit(i);
end;

function DayOfSubFile(const FileName: string; out Y, M, D: Integer): Boolean;
var
  base, first, rest, second, third: string;
  sp: Integer;
begin
  Result := False;
  base := ChangeFileExt(ExtractFileName(FileName), '');   { 'Nov 21, 2026' }
  sp := Pos(' ', base);
  if sp <= 1 then
    Exit;
  first := Copy(base, 1, sp - 1);
  rest := Copy(base, sp + 1, MaxInt);
  sp := Pos(' ', rest);
  if sp <= 1 then
    Exit;
  second := Copy(rest, 1, sp - 1);                        { '21,' }
  third := Copy(rest, sp + 1, MaxInt);                    { '2026' }
  M := MonthFromName(first);
  if M = 0 then
    Exit;                                                  { 中文月名（11月）不支持 }
  if not TryStrToInt(Copy(third, 1, 4), Y) then
    Exit;
  if not TryStrToInt(StringReplace(second, ',', '', [rfReplaceAll]), D) then
    Exit;
  Result := (Y > 1900) and (D >= 1) and (D <= 31);
end;

procedure FindSubFiles(const Dir: string; List: TStringList);
var
  sr: TSearchRec;
begin
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
        FindSubFiles(IncludeTrailingPathDelimiter(Dir) + sr.Name, List)
      else if SameText(ExtractFileExt(sr.Name), '.sub') then
        List.Add(IncludeTrailingPathDelimiter(Dir) + sr.Name);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ id -> 最近一次复习日（TDateTime，只到日）。返回 0 表示没有历史。 }
function LastReviewMap(const Root: string): TStringList;
var
  files: TStringList;
  i, k, n: Integer;
  raw: TBytes;
  id: LongInt;
  y, m, d: Integer;
  day, cur: TDateTime;
  key, val: string;
  idx: Integer;
begin
  { 'id' -> 'yyyymmdd'，用不排序的 TStringList 当小字典（元素只有几十个） }
  Result := TStringList.Create;
  Result.Sorted := False;
  files := TStringList.Create;
  try
    FindSubFiles(IncludeTrailingPathDelimiter(Root) + 'history', files);
    for i := 0 to files.Count - 1 do
    begin
      if not DayOfSubFile(files[i], y, m, d) then
        Continue;
      day := EncodeDate(y, m, d);
      raw := ReadAll(files[i]);
      n := Length(raw) div 4;
      for k := 0 to n - 1 do
      begin
        Move(raw[k * 4], id, 4);
        if id <= 0 then
          Continue;
        key := IntToStr(id);
        idx := Result.IndexOfName(key);
        if idx < 0 then
          Result.Add(key + '=' + FormatDateTime('yyyymmdd', day))
        else
        begin
          val := Result.ValueFromIndex[idx];
          cur := EncodeDate(StrToInt(Copy(val, 1, 4)),
            StrToInt(Copy(val, 5, 2)), StrToInt(Copy(val, 7, 2)));
          if day > cur then
            Result[idx] := key + '=' + FormatDateTime('yyyymmdd', day);
        end;
      end;
    end;
  finally
    files.Free;
  end;
end;

{ ================================================================= main }

function DayStr(const D: TDateTime): string;
begin
  if D > 0 then
    Result := FormatDateTime('yyyy-mm-dd', D)
  else
    Result := '-';
end;

var
  src, dst, eiPath: string;
  data: TBytes;
  before, after: TFileRecs;
  i, target, count: Integer;
  rec, newRec, other: TBytes;
  info, newInfo, otherInfo: TSMSchedInfo;
  desc: string;
  diffOffsets: string;
  bad: Boolean;
  W: TFSRSWeights;
  st: TFSRSState;
  expS, expD, expI, expAF: Double;
  lastMap: TStringList;
  idx: Integer;
  lastDay, nextDay: TDateTime;
  afMin, afMax: Double;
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

  dst := IncludeTrailingPathDelimiter(GetTempDir) + 'smfsrs_testsched\EXTEST_copy';
  eiPath := IncludeTrailingPathDelimiter(dst) + 'info\ElementInfo.dat';

  Report := TStringList.Create;
  try
    Report.Add('testsched: SM-19 element record <-> FSRS bridge');
    Report.Add('  source      : ' + src);
    Report.Add('  working copy: ' + dst);
    Report.Add('');

    { ---- 1. 复制 }
    if DirectoryExists(dst) then
    begin
      { 清掉上一轮的副本：只删我们自己建的临时目录 }
      if DirectoryExists(IncludeTrailingPathDelimiter(dst) + 'info') then
        RemoveTree(dst);
    end;
    CopyTree(src, dst);
    if not FileExists(eiPath) then
    begin
      WriteLn('copy failed: ', eiPath, ' missing');
      Halt(2);
    end;
    Ok('copied collection to ' + dst);

    { ---- 2. 基线快照 + 找目标元素 }
    Snapshot(dst, '', before);
    Report.Add(Format('  baseline: %d files', [Length(before)]));

    data := ReadAll(eiPath);
    count := Length(data) div SM_ELEMENT_SIZE;
    Report.Add(Format('  ElementInfo.dat: %d bytes = %d records of %d',
      [Length(data), count, SM_ELEMENT_SIZE]));
    if (Length(data) mod SM_ELEMENT_SIZE) <> 0 then
      Fail('ElementInfo.dat size is not a multiple of 118');

    target := -1;
    for i := 0 to count - 1 do
    begin
      rec := Copy(data, i * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      info := ReadSchedInfo(rec);
      if (info.Reps = SEARCH_REPS) and
         (Abs(info.Interval - SEARCH_INTERVAL) < 1e-6) and
         (Abs(info.AF - SEARCH_AF) < 1e-3) then
      begin
        target := i;
        Break;
      end;
    end;
    if target < 0 then
    begin
      Fail(Format('no element with reps=%d interval=%g AF=%g found',
        [SEARCH_REPS, SEARCH_INTERVAL, SEARCH_AF]));
      Report.Add('RESULT: aborted');
      EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testsched_out.txt', Report.Text);
      WriteLn(Report.Text);
      Halt(1);
    end;
    Ok(Format('target = slot %d (1-based element id %d)', [target, target + 1]));

    rec := Copy(data, target * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
    info := ReadSchedInfo(rec);
    Report.Add('  before: ' + SchedSummary(info));
    afMin := info.AF;
    Report.Add('  before +14..+17: ' + HexLine(rec, 14, 4) +
      '   +28..+33: ' + HexLine(rec, 28, 6) +
      '   +34..+39: ' + HexLine(rec, 34, 6));

    { ---- 3. 一次 Good 复习 }
    today := Now;
    if not ApplyReview(rec, gGood, today, newRec, desc) then
    begin
      Fail('ApplyReview failed: ' + desc);
      Report.Add('RESULT: aborted');
      EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testsched_out.txt', Report.Text);
      WriteLn(Report.Text);
      Halt(1);
    end;
    Ok('ApplyReview(Good) -> ' + desc);

    newInfo := ReadSchedInfo(newRec);
    Report.Add('  after : ' + SchedSummary(newInfo));
    Report.Add('  after  +14..+17: ' + HexLine(newRec, 14, 4) +
      '   +28..+33: ' + HexLine(newRec, 28, 6) +
      '   +34..+39: ' + HexLine(newRec, 34, 6));

    { ---- 4. 逐项校验 }
    if newInfo.Reps = info.Reps + 1 then
      Ok(Format('reps %d -> %d', [info.Reps, newInfo.Reps]))
    else
      Fail(Format('reps %d -> %d (want %d)', [info.Reps, newInfo.Reps, info.Reps + 1]));

    if (newInfo.Interval >= 1.0) and (newInfo.Interval <= 36500.0) and
       (Abs(newInfo.Interval - Round(newInfo.Interval)) < 1e-9) then
      Ok(Format('interval %.4g -> %.4g days (integer, in range)',
        [info.Interval, newInfo.Interval]))
    else
      Fail(Format('interval %.4g out of range', [newInfo.Interval]));

    if (newInfo.AF >= AF_MIN - 1e-9) and (newInfo.AF <= AF_MAX + 1e-9) then
      Ok(Format('AF %.6g -> %.6g (in [%.1f, %.1f], D=%.4f)',
        [info.AF, newInfo.AF, AF_MIN, AF_MAX, AFToDifficulty(newInfo.AF)]))
    else
      Fail(Format('AF %.6g outside [%.1f, %.1f]', [newInfo.AF, AF_MIN, AF_MAX]));

    { 独立复算：S 从旧 interval 反推，D 从旧 AF 反推，然后跑一遍 FSRS }
    { 2026-12-01：ApplyReview 已从 FSRS 换成原版真实公式（smrealfactor）。
      所以这里不再拿 FSRS 复算，而是用同一套公式独立重算一遍：
        interval = ceil(old * AF_before)，Bad 一律回 1
        AF'      = 1.2 + (AF - 1.2) * F(grade) }
    expI := NominalInterval(Round(info.Interval),
      info.AF, SM_GRADE_GOOD);
    if Abs(expI - newInfo.Interval) < 1e-9 then
      Ok(Format('interval matches the real SM-19 formula (ceil(%g x %g) = %.0f days)',
        [info.Interval, info.AF, expI]))
    else
      Fail(Format('interval %.4g != recomputed %.4g', [newInfo.Interval, expI]));

    { AF 也要对得上：注意 AF 有 1.2 的下界 }
    expAF := NextAF(info.AF, SM_GRADE_GOOD);
    if Abs(expAF - newInfo.AF) < 1e-9 then
      Ok(Format('AF matches 1.2 + (AF-1.2)*F(4) = %.10g', [expAF]))
    else
      Fail(Format('AF %.10g != recomputed %.10g', [newInfo.AF, expAF]));

    { 10 个允许变的字节之外必须一模一样 }
    bad := False;
    diffOffsets := '';
    if Length(newRec) <> Length(rec) then
      Fail('record length changed')
    else
    begin
      for i := 0 to SM_ELEMENT_SIZE - 1 do
        if newRec[i] <> rec[i] then
        begin
          { 2026-12-01 字段更正后允许变的区间：
            +12..+13 reps、+16..+17 interval、+28..+33 AF、+34..+39 倍率 }
          if ((i >= 12) and (i <= 13)) or ((i >= 16) and (i <= 17)) or
             ((i >= 28) and (i <= 33)) or ((i >= 34) and (i <= 39)) then
            { 允许 }
          else
          begin
            bad := True;
            diffOffsets := diffOffsets + ' +' + IntToStr(i);
          end;
        end;
      if bad then
        Fail('unexpected byte change at' + diffOffsets)
      else
        Ok('only +12..+13 / +16..+17 / +28..+33 / +34..+39 differ (created/+20 and every unknown field intact)');
    end;

    { ---- 5. 写回副本 }
    Move(newRec[0], data[target * SM_ELEMENT_SIZE], SM_ELEMENT_SIZE);
    WriteAll(eiPath, data);
    Ok('wrote back info/ElementInfo.dat (' + IntToStr(Length(data)) + ' bytes)');

    { 其余记录必须原样 }
    data := ReadAll(eiPath);
    if Length(data) <> count * SM_ELEMENT_SIZE then
      Fail('record count changed after write-back')
    else
    begin
      bad := False;
      for i := 0 to count - 1 do
      begin
        if i = target then
          Continue;
        other := Copy(data, i * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
        otherInfo := ReadSchedInfo(other);
        if (otherInfo.Reps < 0) or (otherInfo.Interval < 0) then
          bad := True;
      end;
      if bad then
        Fail('a non-target record became invalid')
      else
        Ok(Format('%d other records still parse', [count - 1]));
      other := Copy(data, target * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
      otherInfo := ReadSchedInfo(other);
      if (otherInfo.Reps = newInfo.Reps) and
         (Abs(otherInfo.Interval - newInfo.Interval) < 1e-9) then
        Ok(Format('re-read of the written record matches (reps=%d interval=%.4g)',
          [otherInfo.Reps, otherInfo.Interval]))
      else
        Fail(Format('re-read mismatch: reps %d, interval %.4g',
          [otherInfo.Reps, otherInfo.Interval]));
    end;

    { ---- 6. 文件级对比 }
    Snapshot(dst, '', after);
    CompareSnapshots(before, after, 'info\ElementInfo.dat');

    { ---- 7. 「下次复习日期是算出来的」演示 }
    Report.Add('');
    Report.Add('-- next repetition = last repetition + interval (derived, not stored)');
    Report.Add('   last comes from info/RepetitionHistory.dat + history\...\*.sub;');
    Report.Add('   the 118-byte element record has no date field for it (+20 is the');
    Report.Add('   element creation stamp and the original never rewrites it).');
    lastMap := LastReviewMap(dst);
    try
      data := ReadAll(eiPath);
      count := Length(data) div SM_ELEMENT_SIZE;
      Report.Add(Format('   %-4s %-5s %-6s %-7s %-22s %-12s %s',
        ['slot', 'eid', 'reps', 'intv', 'created (+20)', 'last rep', 'next rep']));
      for i := 0 to count - 1 do
      begin
        rec := Copy(data, i * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
        info := ReadSchedInfo(rec);
        if not IsLiveElement(rec) then
          Continue;
        idx := lastMap.IndexOfName(IntToStr(i + 1));
        if idx >= 0 then
        begin
          lastDay := EncodeDate(
            StrToInt(Copy(lastMap.ValueFromIndex[idx], 1, 4)),
            StrToInt(Copy(lastMap.ValueFromIndex[idx], 5, 2)),
            StrToInt(Copy(lastMap.ValueFromIndex[idx], 7, 2)));
          nextDay := lastDay + info.Interval;
        end
        else
        begin
          lastDay := 0;
          nextDay := 0;
        end;
        Report.Add(Format('   %-4d %-5d %-6d %-7.4g %-22s %-12s %s',
          [i, i + 1, info.Reps, info.Interval,
           FormatDateTime('yyyy-mm-dd hh:nn:ss', info.Created),
           DayStr(lastDay), DayStr(nextDay)]));
      end;
    finally
      lastMap.Free;
    end;

    Report.Add('');
    Report.Add('-- how to verify with the original');
    Report.Add('   open ' + dst + ' with SuperMemo 19 and check the element');
    Report.Add('   "AAA first paragraph BBB second paragraph CCC third paragraph":');
    Report.Add('   status bar should show Int=' + FloatToStr(newInfo.Interval) +
      ' and the new A-Factor, and the collection must load without errors.');

    Report.Add('');
    if fails = 0 then
      Report.Add('RESULT: OK')
    else
      Report.Add(Format('RESULT: %d FAILURE(S)', [fails]));

    EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testsched_out.txt', Report.Text);
    WriteLn(Report.Text);
    WriteLn('written: ', IncludeTrailingPathDelimiter(outDir), 'testsched_out.txt');
  finally
    Report.Free;
  end;

  if fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
