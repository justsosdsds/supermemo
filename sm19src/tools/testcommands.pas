program testcommands;
{ 三命令（Remember / Reschedule / Queue）与 repetitions.dat 的端到端验证。

  编译：  cd tools
          fpc.exe -Mobjfpc -Sh -O1 -Fu"..\units" testcommands.pas
  运行：  testcommands.exe [源集合路径]
          默认 = C:\supermemo\systems\EXTEST（**只读**，绝不修改源集合）

  每个用例：把源集合整棵复制到 C:\sm19probe\R2_W3_<用例名>，在副本上执行命令，
  然后做四层断言：
    1. 记录级：被操作的那条 118 字节记录，只有报告列出的偏移变了；
    2. 语义级：+1 / reps / interval / ratio / +20 / +40 / +49 / +53 /
               repetitions.dat / workload.dat / RepetitionHistory.dat 的值；
    3. 整树级：全集合逐文件 CRC 对比，只有该命令声明的文件变化
               （顺带证明"没写多余文件"、"没留下 .smcmdtmp 临时文件"）；
    4. 边界级：空槽 / 越界 / interval 越界全部失败且**零副作用**。

  报告写到 exe 同目录 testcommands_out.txt（UTF-8），stdout 同时打印。
  程序不启动原版（避免抢焦点），只读 C:\supermemo\systems，只在
  C:\sm19probe\R2_W3_* 上写。
}
{$mode objfpc}{$H+}

uses
  Classes, SysUtils, DateUtils,
  smcollection, smnumcodec, smsched, smwrite, smpriority, smworkload,
  smcommands;

const
  SRC_DEFAULT = 'C:\supermemo\systems\EXTEST';
  CASE_ROOT   = 'C:\sm19probe';
  CASE_PREFIX = 'R2_W3_';

  { 各命令允许变化的文件（相对集合根目录） }
  F_ELEM = 'info\ElementInfo.dat';
  F_REPS = 'info\repetitions.dat';
  F_WORK = 'info\workload.dat';
  F_HIST = 'info\RepetitionHistory.dat';
  F_PRIO = 'info\priority.sub';

  { EXTEST 的元素布局（逐字节 dump 得出，见 units\smcommands.pas 单元头）：
    slot 2..11 已排程，slot 1 是 Concept 根，slot 12/13 是空槽。 }
  SLOT_ROOT    = 1;
  SLOT_TOPIC_A = 7;    { reps=1 interval=1 Topic }
  SLOT_TOPIC_B = 3;    { reps=1 interval=6 Topic }
  SLOT_ITEM    = 4;    { reps=1 interval=3 Item  }
  SLOT_TOPIC_C = 5;    { reps=1 interval=1 Topic }
  SLOT_EMPTY   = 12;   { 空槽 }
  SLOT_EMPTY2  = 13;
  SLOT_OUT     = 99;   { 越界 }

type
  TAllowedSet = set of Byte;

  TFileRec = record
    Rel: string;
    Size: Int64;
    Crc: LongWord;
  end;
  TFileRecs = array of TFileRec;

  TElState = record
    Exists: Boolean;
    Status: Byte;        { +1 }
    ElemType: Byte;      { +0 }
    TitleId: Integer;    { +2 }
    Reps: Integer;       { +12 u16 }
    Interval: Integer;   { +16 u16 }
    Ratio: Double;       { +34 }
    AF: Double;          { +28 }
    Created: TDateTime;  { +20 }
    HistPtr: LongWord;   { +40 }
    FI: Byte;            { +48 }
    F49: Byte;
    F53: Byte;
    Raw: TBytes;
  end;

const
  { 各命令允许变动的记录偏移（118 字节内；set of Byte 覆盖 0..255） }
  OFF_REMEMBER: TAllowedSet = [1, 12, 13, 16, 17, 20..27, 34..39, 40..43];
  OFF_RESCHED:  TAllowedSet = [16, 17, 34..39, 49, 53];
  OFF_QUEUE:    TAllowedSet = [1, 12, 13, 16, 17, 34..39, 40..43];

var
  Report: TStringList;
  checks: Integer = 0;
  failures: Integer = 0;
  outDir: string;

{ ================================================================== 断言 }

procedure Ok(const Msg: string);
begin
  Inc(checks);
  Report.Add('  ok   ' + Msg);
end;

procedure Fail(const Msg: string);
begin
  Inc(checks);
  Inc(failures);
  Report.Add('  FAIL ' + Msg);
end;

procedure Check(const What: string; ACond: Boolean);
begin
  if ACond then
    Ok(What)
  else
    Fail(What);
end;

procedure EqInt(const What: string; AGot, AWanted: Integer);
begin
  if AGot = AWanted then
    Ok(Format('%s = %d', [What, AGot]))
  else
    Fail(Format('%s = %d but want %d', [What, AGot, AWanted]));
end;

procedure Near(const What: string; AGot, AWanted, ATol: Double);
begin
  if Abs(AGot - AWanted) <= ATol then
    Ok(Format('%s = %.12g', [What, AGot]))
  else
    Fail(Format('%s = %.12g but want %.12g (d=%.3g > %.0e)',
      [What, AGot, AWanted, Abs(AGot - AWanted), ATol]));
end;

procedure EqStr(const What, AGot, AWanted: string);
begin
  if AGot = AWanted then
    Ok(Format('%s = %s', [What, AGot]))
  else
    Fail(Format('%s = "%s" but want "%s"', [What, AGot, AWanted]));
end;

{ ================================================================= 文件工具 }

{ 报告里的中文在源码里就是 UTF-8 字节（{$H+} 的 AnsiString 原样保存），
  所以直接写字节，不要再 UTF8Encode —— 那会按系统代码页（936）二次转码成乱码。 }
procedure EmitUtf8(const FileName, Text: string);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(FileName, fmCreate);
  try
    if Length(Text) > 0 then
      fs.WriteBuffer(Text[1], Length(Text));
  finally
    fs.Free;
  end;
end;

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

function ReadAll(const FileName: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(FileName) then
    Exit;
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

{ ---- CRC32 ---- }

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

{ ---- 整树快照 / 对比 ---- }

procedure SnapshotTree(const Root, Sub: string; var Recs: TFileRecs);
var
  sr: TSearchRec;
  s: string;
  n: Integer;
begin
  n := Length(Recs);
  if FindFirst(IncludeTrailingPathDelimiter(IncludeTrailingPathDelimiter(Root) + Sub) +
    '*', faAnyFile, sr) <> 0 then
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
        SnapshotTree(Root, s, Recs)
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

{ SnapshotTree 是"追加"语义，复用变量会把旧快照叠进去，所以每次从空表开始。 }
procedure Snapshot(const ARoot: string; out ARecs: TFileRecs);
begin
  SetLength(ARecs, 0);
  SnapshotTree(ARoot, '', ARecs);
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

function IsAllowed(const Rel: string; const Allowed: array of string): Boolean;
var
  i: Integer;
begin
  for i := 0 to High(Allowed) do
    if SameText(Rel, Allowed[i]) then
      Exit(True);
  Result := False;
end;

{ 逐文件对比。Changed 里返回"真的变了的文件"（调用方负责 Free）。
  不在 Allowed 里的变化 / 文件消失 / 文件新增，都记 FAIL。 }
function DiffTree(const Before, After: TFileRecs;
  const Allowed: array of string; out Changed: TStringList;
  const AWhat: string): Boolean;
var
  i, j, bad: Integer;
begin
  Result := False;
  Changed := TStringList.Create;
  bad := 0;
  for i := 0 to High(Before) do
  begin
    j := FindRec(After, Before[i].Rel);
    if j < 0 then
    begin
      Fail(AWhat + ': file disappeared: ' + Before[i].Rel);
      Inc(bad);
      Continue;
    end;
    if (After[j].Size <> Before[i].Size) or (After[j].Crc <> Before[i].Crc) then
    begin
      Changed.Add(Before[i].Rel);
      if IsAllowed(Before[i].Rel, Allowed) then
        Ok(Format('%s: changed %s (%d -> %d bytes) - as documented',
          [AWhat, Before[i].Rel, Before[i].Size, After[j].Size]))
      else
      begin
        Fail(Format('%s: UNEXPECTED change in %s (%d -> %d bytes, crc %x -> %x)',
          [AWhat, Before[i].Rel, Before[i].Size, After[j].Size,
           Before[i].Crc, After[j].Crc]));
        Inc(bad);
      end;
    end;
  end;
  for j := 0 to High(After) do
    if FindRec(Before, After[j].Rel) < 0 then
    begin
      Changed.Add(After[j].Rel);
      if IsAllowed(After[j].Rel, Allowed) then
        Ok(Format('%s: new file %s (%d bytes) - as documented',
          [AWhat, After[j].Rel, After[j].Size]))
      else
      begin
        Fail(Format('%s: UNEXPECTED new file %s (%d bytes)',
          [AWhat, After[j].Rel, After[j].Size]));
        Inc(bad);
      end;
    end;
  if bad = 0 then
  begin
    Ok(Format('%s: %d files compared, %d changed, none outside the documented list',
      [AWhat, Length(Before), Changed.Count]));
    Result := True;
  end;
end;

{ ============================================================ 集合 / 记录读取 }

function CaseDir(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(CASE_ROOT) + CASE_PREFIX + AName;
end;

function FreshCopy(const ASrc, AName: string): string;
var
  dst, guard: string;
begin
  dst := CaseDir(AName);
  guard := IncludeTrailingPathDelimiter(CASE_ROOT) + CASE_PREFIX;
  if Copy(dst, 1, Length(guard)) <> guard then
    raise Exception.Create('refusing to delete anything outside ' + guard + ': ' + dst);
  if DirectoryExists(dst) then
    RemoveTree(dst);
  CopyTree(ASrc, dst);
  Result := dst;
end;

function OpenColl(const ADir: string): TSMCollection;
begin
  Result := TSMCollection.Create(ADir);
  Result.Load;                     { 返回 False 也照样能用：读记录不需要 alg17 }
end;

function GetU16LE(const D: TBytes; Off: Integer): Word; inline;
begin
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

function GetI32LE(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Move(D[Off], Result, SizeOf(LongInt));
end;

function GetU32LE(const D: TBytes; Off: Integer): LongWord; inline;
begin
  Move(D[Off], Result, SizeOf(LongWord));
end;

function GetF64LE(const D: TBytes; Off: Integer): Double; inline;
begin
  Move(D[Off], Result, SizeOf(Double));
end;

function Real6Of(const D: TBytes; Off: Integer): Double;
var
  six: TBytes;
begin
  SetLength(six, SM_NUM_SIZE);
  Move(D[Off], six[0], SM_NUM_SIZE);
  Result := DecodeAF(six);
end;

function ReadEl(const ADir: string; ASlot: Integer): TElState;
var
  data: TBytes;
  base: Integer;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.Exists := False;
  data := ReadAll(IncludeTrailingPathDelimiter(ADir) + F_ELEM);
  if (Length(data) mod SM_ELEMENT_SIZE) <> 0 then
    Exit;
  if (ASlot < 1) or (ASlot > Length(data) div SM_ELEMENT_SIZE) then
    Exit;
  base := (ASlot - 1) * SM_ELEMENT_SIZE;
  Result.Raw := Copy(data, base, SM_ELEMENT_SIZE);
  Result.Exists := True;
  Result.Status := Result.Raw[EI_UNKNOWN1];
  Result.ElemType := Result.Raw[EI_TYPE];
  Result.TitleId := GetI32LE(Result.Raw, EI_TITLE_ID);
  Result.Reps := GetU16LE(Result.Raw, SM_REPS_OFFSET);
  Result.Interval := GetU16LE(Result.Raw, SM_INTERVAL_INT_OFFSET);
  Result.Ratio := Real6Of(Result.Raw, SM_RATIO_OFFSET);
  Result.AF := Real6Of(Result.Raw, SM_AF_OFFSET);
  Result.Created := GetF64LE(Result.Raw, SM_CREATED_OFFSET);
  Result.HistPtr := GetU32LE(Result.Raw, SM_HISTORY_INDEX_OFFSET);
  Result.FI := Result.Raw[SM_FI_OFFSET];
  Result.F49 := Result.Raw[SM_FLAG_RESCHED_OFFSET];
  Result.F53 := Result.Raw[SM_FLAG53_OFFSET];
end;

function ElementRowCount(const ADir: string): Integer;
var
  data: TBytes;
begin
  data := ReadAll(IncludeTrailingPathDelimiter(ADir) + F_ELEM);
  Result := Length(data) div SM_ELEMENT_SIZE;
end;

{ repetitions.dat 的原始读法（独立于被测试的 smcommands，做交叉核对） }
function ReadRepsRaw(const ADir: string): TIntArray;
var
  data: TBytes;
  i, n: Integer;
begin
  SetLength(Result, 0);
  data := ReadAll(IncludeTrailingPathDelimiter(ADir) + F_REPS);
  if (Length(data) mod 4) <> 0 then
    Exit;
  n := Length(data) div 4;
  SetLength(Result, n);
  for i := 0 to n - 1 do
    Result[i] := GetI32LE(data, i * 4);
end;

function RepsPath(const ADir: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ADir) + F_REPS;
end;

function RepsRawByteCount(const ADir: string): Integer;
begin
  Result := Length(ReadAll(RepsPath(ADir)));
end;

{ priority.sub }
function ReadPrioRaw(const ADir: string): TIntArray;
var
  data: TBytes;
  i, n: Integer;
begin
  SetLength(Result, 0);
  data := ReadAll(IncludeTrailingPathDelimiter(ADir) + F_PRIO);
  n := Length(data) div 4;
  SetLength(Result, n);
  for i := 0 to n - 1 do
    Result[i] := GetI32LE(data, i * 4);
end;

procedure WritePrioRaw(const ADir: string; const V: TIntArray);
var
  data: TBytes;
  i: Integer;
begin
  SetLength(data, Length(V) * 4);
  for i := 0 to High(V) do
    Move(V[i], data[i * 4], 4);
  WriteAll(IncludeTrailingPathDelimiter(ADir) + F_PRIO, data);
end;

function PrioTail(const ADir: string): Integer;
var
  v: TIntArray;
begin
  v := ReadPrioRaw(ADir);
  if Length(v) = 0 then
    Exit(0);
  Result := v[High(v)];
end;

function PrioCount(const ADir: string): Integer;
begin
  Result := Length(ReadPrioRaw(ADir));
end;

{ workload.dat：8 字节/天，+0 items u16，+2 topics u16 }
function ReadWork(const ADir: string): TBytes;
begin
  Result := ReadAll(IncludeTrailingPathDelimiter(ADir) + F_WORK);
end;

function WorkDays(const W: TBytes): Integer;
begin
  Result := Length(W) div SM_WORKLOAD_DAY_SIZE;
end;

function WorkItems(const W: TBytes; ADay: Integer): Integer;
begin
  Result := GetU16LE(W, ADay * SM_WORKLOAD_DAY_SIZE);
end;

function WorkTopics(const W: TBytes; ADay: Integer): Integer;
begin
  Result := GetU16LE(W, ADay * SM_WORKLOAD_DAY_SIZE + 2);
end;

function HistRows(const ADir: string): Integer;
begin
  Result := Length(ReadAll(IncludeTrailingPathDelimiter(ADir) + F_HIST)) div
    SM_HISTORY_SIZE;
end;

function LastHistRow(const ADir: string): TBytes;
var
  data: TBytes;
  n: Integer;
begin
  SetLength(Result, 0);
  data := ReadAll(IncludeTrailingPathDelimiter(ADir) + F_HIST);
  n := Length(data) div SM_HISTORY_SIZE;
  if n = 0 then
    Exit;
  Result := Copy(data, (n - 1) * SM_HISTORY_SIZE, SM_HISTORY_SIZE);
end;

{ 记录里只允许 ASet 里的偏移变化 }
procedure CheckRecordOffsets(const AWhat: string; const ABefore, AAfter: TBytes;
  ASet: TAllowedSet);
var
  i: Integer;
  bad: string;
begin
  if Length(ABefore) <> Length(AAfter) then
  begin
    Fail(AWhat + ': record length changed');
    Exit;
  end;
  bad := '';
  for i := 0 to Length(ABefore) - 1 do
    if ABefore[i] <> AAfter[i] then
      if not (Byte(i) in ASet) then
        bad := bad + Format(' +%d(%02x->%02x)', [i, ABefore[i], AAfter[i]]);
  if bad = '' then
    Ok(AWhat + ': only the documented offsets changed')
  else
    Fail(AWhat + ': UNEXPECTED byte change at' + bad);
end;

function HexRange(const D: TBytes; AFrom, ACount: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := AFrom to AFrom + ACount - 1 do
  begin
    if i >= Length(D) then
      Break;
    if i > AFrom then
      Result := Result + ' ';
    Result := Result + IntToHex(D[i], 2);
  end;
end;

{ workload 到期日的独立复算：index = Trunc(due - 首日)。 }
function DueIndex(const AColl: TSMCollection; AIntervalDays: Integer): Integer;
var
  first: TDateTime;
begin
  first := CollectionFirstDay(AColl);
  if first <= 0 then
    first := Int(Now);
  Result := Trunc(IncDay(Int(Now), AIntervalDays) - Int(first));
end;

{ ================================================================ 用例 1 }
{ ReadRepetitions：EXTEST 副本里 repetitions.dat[i] == interval + 1（已排程元素），
  根元素 / 空槽为 0；长度不是 4 的整数倍时拒绝而不是截断。 }
procedure CaseReadRepetitions(const ASrc: string);
var
  dir, p: string;
  coll: TSMCollection;
  vals: TIntArray;
  before, after: TFileRecs;
  changed: TStringList;
  st: TElState;
  i, rows, bad, sz: Integer;
  msg: string;
  orig, corrupt: TBytes;
  rawVals: TIntArray;
begin
  Report.Add('');
  Report.Add('--- 1. ReadRepetitions（EXTEST 副本，只读） ---');
  dir := FreshCopy(ASrc, 'c1_reps');
  coll := OpenColl(dir);
  try
    Snapshot(dir, before);

    Check('ReadRepetitions returns True', ReadRepetitions(coll, vals));
    rows := ElementRowCount(dir);
    EqInt('repetitions.dat entries', Length(vals), rows);
    Ok(Format('  repetitions.dat = %d bytes = %d x int32',
      [RepsRawByteCount(dir), Length(vals)]));

    { 与原始字节交叉核对 }
    bad := 0;
    rawVals := ReadRepsRaw(dir);
    for i := 0 to High(vals) do
      if (i > High(rawVals)) or (vals[i] <> rawVals[i]) then
        Inc(bad);
    Check('ReadRepetitions matches the raw int32 dump', bad = 0);

    { 不变量：已排程元素 = interval + 1，其余（根 / 空槽）= 0 }
    bad := 0;
    for i := 1 to rows do
    begin
      st := ReadEl(dir, i);
      if (st.Status = 1) and (st.Interval >= 1) then
      begin
        if vals[i - 1] <> st.Interval + 1 then
        begin
          Inc(bad);
          Fail(Format('slot %d: repetitions.dat = %d but interval %d + 1 = %d',
            [i, vals[i - 1], st.Interval, st.Interval + 1]));
        end;
      end
      else if vals[i - 1] <> 0 then
      begin
        Inc(bad);
        Fail(Format('slot %d: not scheduled (status=%d interval=%d) but ' +
          'repetitions.dat = %d, want 0', [i, st.Status, st.Interval, vals[i - 1]]));
      end;
    end;
    if bad = 0 then
      Ok(Format('all %d slots: scheduled -> interval+1, root/empty -> 0 ' +
        '(e.g. slot 2: interval %d -> %d, slot 3: interval %d -> %d)',
        [rows, ReadEl(dir, 2).Interval, ReadEl(dir, 2).Interval + 1,
         ReadEl(dir, 3).Interval, ReadEl(dir, 3).Interval + 1]));

    { 文件不存在 = 空数组 + 成功 }
    p := RepsPath(dir);
    orig := ReadAll(p);
    DeleteFile(p);
    Check('missing repetitions.dat -> True + empty array',
      ReadRepetitions(coll, vals) and (Length(vals) = 0));
    WriteAll(p, orig);

    { 长度不是 4 的倍数：拒绝（不截断）+ 原文件不动 }
    sz := Length(orig);
    SetLength(corrupt, sz + 1);
    Move(orig[0], corrupt[0], sz);
    corrupt[sz] := $AA;
    WriteAll(p, corrupt);
    msg := '';
    Check(Format('corrupt length (%d bytes) -> ReadRepetitionsEx = False', [sz + 1]),
      not ReadRepetitionsEx(coll, vals, msg));
    Check('corrupt length reason mentions repetitions.dat: ' + msg,
      (msg <> '') and (Pos('repetitions.dat', msg) > 0));
    EqInt('corrupt file left untouched', Length(ReadAll(p)), sz + 1);
    WriteAll(p, orig);
    EqInt('restored repetitions.dat size', Length(ReadAll(p)), sz);
  finally
    coll.Free;
  end;

  { 另起一份干净副本，验证"只读操作零变化" }
  dir := FreshCopy(ASrc, 'c1_reps2');
  coll := OpenColl(dir);
  try
    Snapshot(dir, before);
    ReadRepetitions(coll, vals);
    ReadRepetitionsEx(coll, vals, msg);
    Snapshot(dir, after);
    DiffTree(before, after, [], changed, 'ReadRepetitions leaves the collection untouched');
    Check('ReadRepetitions changed 0 files', changed.Count = 0);
    changed.Free;
  finally
    coll.Free;
  end;
end;

{ ================================================================ 用例 2 }
{ QueueElement(slot 7) 之后 Remember(N=10)：完整排程。 }
procedure CaseRememberPending(const ASrc: string);
var
  dir: string;
  coll: TSMCollection;
  before, after: TFileRecs;
  changed: TStringList;
  st, beforeEl: TElState;
  msg, histBefore: string;
  repsBytesBefore, histRowsBefore, histRowsAfter: Integer;
  workBefore, workAfter: TBytes;
  dueIdx, oldItems, oldTopics, i: Integer;
begin
  Report.Add('');
  Report.Add('--- 2. QueueElement(slot 7) -> Remember(N=10)（pending 元素） ---');
  dir := FreshCopy(ASrc, 'c2_remember_pending');
  coll := OpenColl(dir);
  try
    { ---- 2a. 先用 QueueElement 把 slot 7 变成 pending ---- }
    Snapshot(dir, before);
    beforeEl := ReadEl(dir, SLOT_TOPIC_A);
    repsBytesBefore := RepsRawByteCount(dir);
    histBefore := IntToStr(HistRows(dir));
    msg := '';
    Check('QueueElement(slot 7) returns True', QueueElement(coll, SLOT_TOPIC_A, msg));
    Report.Add('       [' + msg + ']');
    st := ReadEl(dir, SLOT_TOPIC_A);
    EqInt('  after QueueElement: +1 = 0', st.Status, 0);
    EqInt('  after QueueElement: reps = 0', st.Reps, 0);
    EqInt('  after QueueElement: interval = 0', st.Interval, 0);
    Near('  after QueueElement: ratio', st.Ratio, 0.0, 1e-12);
    EqInt('  after QueueElement: +40 = 0', Integer(st.HistPtr), 0);
    EqInt('  after QueueElement: repetitions.dat size unchanged',
      RepsRawByteCount(dir), repsBytesBefore);
    EqStr('  after QueueElement: history rows unchanged', IntToStr(HistRows(dir)),
      histBefore);
    CheckRecordOffsets('  QueueElement record', beforeEl.Raw, st.Raw, OFF_QUEUE);
    Snapshot(dir, after);
    DiffTree(before, after, [F_ELEM, F_PRIO], changed, 'QueueElement(slot 7)');
    Check('QueueElement: ElementInfo changed', changed.IndexOf(F_ELEM) >= 0);
    Check('QueueElement: repetitions.dat NOT changed', changed.IndexOf(F_REPS) < 0);
    Check('QueueElement: workload.dat NOT changed', changed.IndexOf(F_WORK) < 0);
    Check('QueueElement: RepetitionHistory.dat NOT changed', changed.IndexOf(F_HIST) < 0);
    changed.Free;
    EqInt('QueueElement: priority tail', PrioTail(dir), SLOT_TOPIC_A);

    { ---- 2b. 再 Remember(N = 10) ---- }
    workBefore := ReadWork(dir);
    histRowsBefore := HistRows(dir);
    beforeEl := st;
    { QueueElement 刚把 slot 7 排到队尾，所以 Remember 里的 MoveToQueueTail
      应该识别出"已经在队尾"而不重写 priority.sub —— 下面按这个口径断言。 }
    EqInt('  precondition: QueueElement 已把 slot 7 排到队尾',
      PrioTail(dir), SLOT_TOPIC_A);
    Snapshot(dir, before);
    msg := '';
    Check('Remember(slot 7, 10) returns True', Remember(coll, SLOT_TOPIC_A, 10, msg));
    Report.Add('       [' + msg + ']');

    st := ReadEl(dir, SLOT_TOPIC_A);
    EqInt('  +1 (status) = 1', st.Status, 1);
    EqInt('  reps = 1', st.Reps, 1);
    EqInt('  interval = 10', st.Interval, 10);
    Near('  ratio = interval / old(=1) = 10.0', st.Ratio, 10.0, 1e-9);
    Check('  +20 (TDateTime) = now',
      Abs(st.Created - Now) * 86400.0 < 60.0);
    Check('  +40 > 0', st.HistPtr > 0);
    histRowsAfter := HistRows(dir);
    EqInt('  +40 = 写完后的历史行数', Integer(st.HistPtr), histRowsAfter);
    EqInt('  history rows +1', histRowsAfter, histRowsBefore + 1);
    EqInt('  +48 FI untouched', st.FI, beforeEl.FI);
    EqInt('  +49 untouched', st.F49, beforeEl.F49);
    EqInt('  +53 untouched', st.F53, beforeEl.F53);
    Near('  AF untouched (Remember 不跟 AF 噪声)', st.AF, beforeEl.AF, 1e-12);
    CheckRecordOffsets('  Remember record', beforeEl.Raw, st.Raw, OFF_REMEMBER);

    { 新历史的字段 }
    EqInt('  new history +0 (element id)', GetI32LE(LastHistRow(dir), SM_HISTORY_ID),
      SLOT_TOPIC_A);
    EqInt('  new history +4 (rep)', GetU16LE(LastHistRow(dir), SM_HISTORY_REP), 1);
    EqInt('  new history +24 (grade)', LastHistRow(dir)[SM_HISTORY_GRADE],
      SM_CMD_HISTORY_GRADE);
    Check('  new history +10 (when) = now',
      Abs(GetF64LE(LastHistRow(dir), SM_HISTORY_WHEN) - Now) * 86400.0 < 60.0);
    Report.Add(Format('       history row %d: id=%d rep=%d when=%s',
      [histRowsAfter, GetI32LE(LastHistRow(dir), SM_HISTORY_ID),
       GetU16LE(LastHistRow(dir), SM_HISTORY_REP),
       FormatDateTime('yyyy-mm-dd hh:nn:ss',
         GetF64LE(LastHistRow(dir), SM_HISTORY_WHEN))]));

    { repetitions.dat[slot] = interval + 1 }
    EqInt('  repetitions.dat[7] = 10 + 1', ReadRepsRaw(dir)[SLOT_TOPIC_A - 1], 11);
    EqInt('  repetitions.dat entry count unchanged',
      Length(ReadRepsRaw(dir)), ElementRowCount(dir));

    { workload：到期日（今天 + 10）那一天 +1 个 topic }
    workAfter := ReadWork(dir);
    dueIdx := DueIndex(coll, 10);
    Report.Add(Format('       workload due index = %d (first day %s, due %s)',
      [dueIdx, FormatDateTime('yyyy-mm-dd', Int(CollectionFirstDay(coll))),
       FormatDateTime('yyyy-mm-dd', IncDay(Int(Now), 10))]));
    Check('  workload.dat grew to dueIdx+1 days', WorkDays(workAfter) >= dueIdx + 1);
    if WorkDays(workBefore) > dueIdx then
    begin
      oldTopics := WorkTopics(workBefore, dueIdx);
      oldItems := WorkItems(workBefore, dueIdx);
    end
    else
    begin
      oldTopics := 0;
      oldItems := 0;
    end;
    EqInt('  workload[due].topics = old + 1', WorkTopics(workAfter, dueIdx),
      oldTopics + 1);
    EqInt('  workload[due].items unchanged', WorkItems(workAfter, dueIdx), oldItems);
    Check('  the days that already existed are byte-identical',
      (Length(workBefore) = 0) or
      CompareMem(@workBefore[0], @workAfter[0], Length(workBefore)));
    if WorkDays(workAfter) > WorkDays(workBefore) + 1 then
    begin
      i := WorkDays(workBefore) + 1;
      Check(Format('  the %d in-between days are zero-filled',
        [WorkDays(workAfter) - 1 - i]),
        (WorkItems(workAfter, i) = 0) and (WorkTopics(workAfter, i) = 0));
    end;

    EqInt('  priority tail = slot 7', PrioTail(dir), SLOT_TOPIC_A);

    Snapshot(dir, after);
    DiffTree(before, after, [F_ELEM, F_REPS, F_WORK, F_HIST, F_PRIO], changed,
      'Remember(slot 7, 10)');
    Check('Remember: ElementInfo changed', changed.IndexOf(F_ELEM) >= 0);
    Check('Remember: repetitions.dat changed', changed.IndexOf(F_REPS) >= 0);
    Check('Remember: workload.dat changed', changed.IndexOf(F_WORK) >= 0);
    Check('Remember: RepetitionHistory.dat changed', changed.IndexOf(F_HIST) >= 0);
    Check('Remember: priority.sub NOT rewritten（元素本来就在队尾）',
      changed.IndexOf(F_PRIO) < 0);
    EqInt('Remember: exactly 4 files changed', changed.Count, 4);
    changed.Free;
  finally
    coll.Free;
  end;
end;

{ ================================================================ 用例 3 }
{ 已排程元素上直接 Remember：先重置为 pending 再排程，最终状态与用例 2 相同。 }
procedure CaseRememberScheduled(const ASrc: string);
var
  dir: string;
  coll: TSMCollection;
  before, after: TFileRecs;
  changed: TStringList;
  st, beforeEl: TElState;
  msg: string;
  rowsBefore, dueIdx, expectedTopics: Integer;
  workBefore, workAfter: TBytes;
begin
  Report.Add('');
  Report.Add('--- 3. Remember(N=10) 在已排程元素上（slot 3, interval 6 -> 10） ---');
  dir := FreshCopy(ASrc, 'c3_remember_sched');
  coll := OpenColl(dir);
  try
    beforeEl := ReadEl(dir, SLOT_TOPIC_B);
    EqInt('  precondition: slot 3 已排程（+1）', beforeEl.Status, 1);
    EqInt('  precondition: reps', beforeEl.Reps, 1);
    EqInt('  precondition: interval', beforeEl.Interval, 6);
    rowsBefore := HistRows(dir);
    workBefore := ReadWork(dir);
    Snapshot(dir, before);
    msg := '';
    Check('Remember(slot 3, 10) returns True', Remember(coll, SLOT_TOPIC_B, 10, msg));
    Report.Add('       [' + msg + ']');

    st := ReadEl(dir, SLOT_TOPIC_B);
    EqInt('  +1 = 1 (reset to pending, then scheduled)', st.Status, 1);
    EqInt('  reps = 1 (reset to 0, then 1)', st.Reps, 1);
    EqInt('  interval = 10', st.Interval, 10);
    Near('  ratio = 10.0（重置后按首次重复口径，不是 10/6）', st.Ratio, 10.0, 1e-9);
    EqInt('  +40 = 写完后的历史行数', Integer(st.HistPtr), rowsBefore + 1);
    EqInt('  history rows +1（任务书口径：重置不额外记历史）', HistRows(dir),
      rowsBefore + 1);
    Near('  AF untouched', st.AF, beforeEl.AF, 1e-12);
    CheckRecordOffsets('  已排程元素上的 Remember', beforeEl.Raw, st.Raw, OFF_REMEMBER);
    EqInt('  repetitions.dat[3] = 11', ReadRepsRaw(dir)[SLOT_TOPIC_B - 1], 11);
    EqInt('  priority tail', PrioTail(dir), SLOT_TOPIC_B);

    workAfter := ReadWork(dir);
    dueIdx := DueIndex(coll, 10);
    if WorkDays(workBefore) > dueIdx then
      expectedTopics := WorkTopics(workBefore, dueIdx) + 1
    else
      expectedTopics := 1;
    EqInt('  workload[due].topics', WorkTopics(workAfter, dueIdx), expectedTopics);

    Snapshot(dir, after);
    DiffTree(before, after, [F_ELEM, F_REPS, F_WORK, F_HIST, F_PRIO], changed,
      'Remember(slot 3, 10) on a scheduled element');
    EqInt('  exactly 5 files changed', changed.Count, 5);
    changed.Free;
  finally
    coll.Free;
  end;
end;

{ ================================================================ 用例 4 }
{ Reschedule(slot 4 = Item, N=10)：只改 interval/ratio/两个改期标志，
  AF / reps / +20 一律不动，也不碰 history / workload。 }
procedure CaseReschedule(const ASrc: string);
var
  dir: string;
  coll: TSMCollection;
  before, after: TFileRecs;
  changed: TStringList;
  st, beforeEl: TElState;
  msg: string;
  rowsBefore: Integer;
  workBefore: TBytes;
begin
  Report.Add('');
  Report.Add('--- 4. Reschedule(slot 4 = Item, N=10) ---');
  dir := FreshCopy(ASrc, 'c4_reschedule');
  coll := OpenColl(dir);
  try
    beforeEl := ReadEl(dir, SLOT_ITEM);
    EqInt('  precondition: Item +0 = 1', beforeEl.ElemType, SM_TYPE_ITEM);
    EqInt('  precondition: interval', beforeEl.Interval, 3);
    EqInt('  precondition: reps', beforeEl.Reps, 1);
    EqInt('  precondition: +49', beforeEl.F49, 0);
    EqInt('  precondition: +53', beforeEl.F53, 0);
    rowsBefore := HistRows(dir);
    workBefore := ReadWork(dir);
    Snapshot(dir, before);
    msg := '';
    Check('Reschedule(slot 4, 10) returns True', Reschedule(coll, SLOT_ITEM, 10, msg));
    Report.Add('       [' + msg + ']');

    st := ReadEl(dir, SLOT_ITEM);
    EqInt('  interval = 10', st.Interval, 10);
    Near('  ratio = 10.0', st.Ratio, 10.0, 1e-9);
    EqInt('  +49 = 1 (手工改期标志)', st.F49, 1);
    EqInt('  +53 = 1 (第二个改期标志)', st.F53, 1);
    Near('  AF untouched（Item 的 AF 完全不动）', st.AF, beforeEl.AF, 1e-12);
    EqInt('  reps untouched', st.Reps, beforeEl.Reps);
    Check('  +20 untouched', Abs(st.Created - beforeEl.Created) < 1e-12);
    EqInt('  +1 (status) untouched', st.Status, beforeEl.Status);
    EqInt('  +48 FI untouched', st.FI, beforeEl.FI);
    CheckRecordOffsets('  Reschedule record', beforeEl.Raw, st.Raw, OFF_RESCHED);

    EqInt('  repetitions.dat[4] = 11', ReadRepsRaw(dir)[SLOT_ITEM - 1], 11);
    EqInt('  history rows unchanged（Reschedule 不记历史）', HistRows(dir),
      rowsBefore);
    EqInt('  workload.dat size unchanged', Length(ReadWork(dir)), Length(workBefore));
    EqInt('  priority tail = slot 4', PrioTail(dir), SLOT_ITEM);

    Snapshot(dir, after);
    DiffTree(before, after, [F_ELEM, F_REPS, F_PRIO], changed,
      'Reschedule(slot 4, 10)');
    Check('Reschedule: history untouched', changed.IndexOf(F_HIST) < 0);
    Check('Reschedule: workload untouched', changed.IndexOf(F_WORK) < 0);
    EqInt('Reschedule: exactly 3 files changed', changed.Count, 3);
    changed.Free;
  finally
    coll.Free;
  end;
end;

{ ================================================================ 用例 5 }
{ QueueElement(slot 5)：只建 pending 记录，repetitions / workload / history 不动。 }
procedure CaseQueueElement(const ASrc: string);
var
  dir: string;
  coll: TSMCollection;
  before, after: TFileRecs;
  changed: TStringList;
  st, beforeEl: TElState;
  msg: string;
  repsBefore, workBefore, histBefore: string;
begin
  Report.Add('');
  Report.Add('--- 5. QueueElement(slot 5) ---');
  dir := FreshCopy(ASrc, 'c5_queue');
  coll := OpenColl(dir);
  try
    beforeEl := ReadEl(dir, SLOT_TOPIC_C);
    repsBefore := HexRange(ReadAll(RepsPath(dir)), 0, RepsRawByteCount(dir));
    workBefore := HexRange(ReadWork(dir), 0, Length(ReadWork(dir)));
    histBefore := IntToStr(HistRows(dir));
    Snapshot(dir, before);
    msg := '';
    Check('QueueElement(slot 5) returns True', QueueElement(coll, SLOT_TOPIC_C, msg));
    Report.Add('       [' + msg + ']');

    st := ReadEl(dir, SLOT_TOPIC_C);
    EqInt('  +1 = 0', st.Status, 0);
    EqInt('  reps = 0', st.Reps, 0);
    EqInt('  interval = 0', st.Interval, 0);
    Near('  ratio = 0.0', st.Ratio, 0.0, 1e-12);
    EqInt('  +40 = 0', Integer(st.HistPtr), 0);
    EqInt('  +48 FI untouched', st.FI, beforeEl.FI);
    Near('  AF untouched', st.AF, beforeEl.AF, 1e-12);
    CheckRecordOffsets('  QueueElement record', beforeEl.Raw, st.Raw, OFF_QUEUE);

    EqStr('  repetitions.dat byte-identical',
      HexRange(ReadAll(RepsPath(dir)), 0, RepsRawByteCount(dir)), repsBefore);
    EqStr('  workload.dat byte-identical',
      HexRange(ReadWork(dir), 0, Length(ReadWork(dir))), workBefore);
    EqStr('  history row count unchanged', IntToStr(HistRows(dir)), histBefore);
    EqInt('  priority tail = slot 5', PrioTail(dir), SLOT_TOPIC_C);

    Snapshot(dir, after);
    DiffTree(before, after, [F_ELEM, F_PRIO], changed, 'QueueElement(slot 5)');
    EqInt('QueueElement: exactly 2 files changed', changed.Count, 2);
    changed.Free;
  finally
    coll.Free;
  end;
end;

{ ================================================================ 用例 6 }
{ 边界：空槽 / 越界 / interval 越界 / 非 Topic-Item —— 必须失败且零副作用。 }
procedure CaseBoundaries(const ASrc: string);
var
  dir: string;
  coll: TSMCollection;
  before, after: TFileRecs;
  changed: TStringList;
  msg: string;
  r: Boolean;
begin
  Report.Add('');
  Report.Add('--- 6. 边界（失败 + 零副作用） ---');
  dir := FreshCopy(ASrc, 'c6_boundary');
  coll := OpenColl(dir);
  try
    msg := '';
    r := Remember(coll, SLOT_EMPTY, 10, msg);
    Check('Remember(空槽 12) -> False', not r);
    Check('   reason: ' + msg, (msg <> '') and (Pos('empty slot', msg) > 0));
    r := Remember(coll, SLOT_EMPTY2, 10, msg);
    Check('Remember(空槽 13) -> False', not r);

    r := Remember(coll, 0, 10, msg);
    Check('Remember(slot 0) -> False', not r);
    Check('   reason: ' + msg, (msg <> '') and (Pos('out of range', msg) > 0));
    r := Remember(coll, SLOT_OUT, 10, msg);
    Check('Remember(slot 99) -> False', not r);
    r := Remember(coll, -1, 10, msg);
    Check('Remember(slot -1) -> False', not r);

    r := Remember(coll, SLOT_ROOT, 10, msg);
    Check('Remember(Concept 根) -> False', not r);
    Check('   reason: ' + msg, (msg <> '') and (Pos('not a topic/item', msg) > 0));

    r := Remember(coll, SLOT_TOPIC_A, 0, msg);
    Check('Remember(interval 0) -> False', not r);
    Check('   reason: ' + msg, (msg <> '') and (Pos('[1..1825]', msg) > 0));
    r := Remember(coll, SLOT_TOPIC_A, 1826, msg);
    Check('Remember(interval 1826) -> False', not r);
    r := Remember(coll, SLOT_TOPIC_A, -5, msg);
    Check('Remember(interval -5) -> False', not r);

    r := Reschedule(coll, SLOT_ITEM, 0, msg);
    Check('Reschedule(interval 0) -> False', not r);
    Check('   reason: ' + msg, (msg <> '') and (Pos('[1..43800]', msg) > 0));
    r := Reschedule(coll, SLOT_ITEM, 43801, msg);
    Check('Reschedule(interval 43801) -> False', not r);
    r := Reschedule(coll, SLOT_EMPTY, 10, msg);
    Check('Reschedule(空槽) -> False', not r);
    r := Reschedule(coll, SLOT_OUT, 10, msg);
    Check('Reschedule(越界) -> False', not r);

    r := QueueElement(coll, SLOT_EMPTY, msg);
    Check('QueueElement(空槽) -> False', not r);
    r := QueueElement(coll, 0, msg);
    Check('QueueElement(slot 0) -> False', not r);
    r := QueueElement(coll, SLOT_ROOT, msg);
    Check('QueueElement(Concept 根) -> False', not r);

    r := MoveToQueueTail(coll, SLOT_EMPTY, msg);
    Check('MoveToQueueTail(空槽) -> False', not r);
    r := MoveToQueueTail(coll, SLOT_OUT, msg);
    Check('MoveToQueueTail(越界) -> False', not r);

    { 合法上界必须成功（在这份副本上做，零副作用验证用另一份） }
    r := Reschedule(coll, SLOT_ITEM, SM_CMD_RESCHED_MAX, msg);
    Check('Reschedule(interval 43800) -> True（上界合法）', r);
    r := Remember(coll, SLOT_TOPIC_A, SM_CMD_REMEMBER_MAX, msg);
    Check('Remember(interval 1825) -> True（上界合法）', r);
    EqInt('  1825 + 1 写进 repetitions.dat[7]',
      ReadRepsRaw(dir)[SLOT_TOPIC_A - 1], 1826);
  finally
    coll.Free;
  end;

  { 干净副本：只跑失败用例，整棵树必须一个字节都不动 }
  dir := FreshCopy(ASrc, 'c6_boundary_pure');
  coll := OpenColl(dir);
  try
    Snapshot(dir, before);
    Remember(coll, SLOT_EMPTY, 10, msg);
    Remember(coll, SLOT_EMPTY2, 10, msg);
    Remember(coll, 0, 10, msg);
    Remember(coll, SLOT_OUT, 10, msg);
    Remember(coll, -1, 10, msg);
    Remember(coll, SLOT_ROOT, 10, msg);
    Remember(coll, SLOT_TOPIC_A, 0, msg);
    Remember(coll, SLOT_TOPIC_A, 1826, msg);
    Reschedule(coll, SLOT_ITEM, 0, msg);
    Reschedule(coll, SLOT_ITEM, 43801, msg);
    Reschedule(coll, SLOT_EMPTY, 10, msg);
    Reschedule(coll, SLOT_OUT, 10, msg);
    QueueElement(coll, SLOT_EMPTY, msg);
    QueueElement(coll, 0, msg);
    QueueElement(coll, SLOT_ROOT, msg);
    MoveToQueueTail(coll, SLOT_EMPTY, msg);
    MoveToQueueTail(coll, SLOT_OUT, msg);
    Snapshot(dir, after);
    DiffTree(before, after, [], changed,
      '17 failing calls leave the whole collection untouched');
    Check('failed commands changed 0 files', changed.Count = 0);
    changed.Free;
  finally
    coll.Free;
  end;
end;

{ ================================================================ 用例 7 }
{ MoveToQueueTail：移队尾 / 已在队尾不重写 / 不在队列里就追加。 }
procedure CaseMoveToQueueTail(const ASrc: string);
var
  dir: string;
  coll: TSMCollection;
  before, after: TFileRecs;
  changed: TStringList;
  msg, elemBefore: string;
  prio: TIntArray;
  i: Integer;
begin
  Report.Add('');
  Report.Add('--- 7. MoveToQueueTail ---');
  dir := FreshCopy(ASrc, 'c7_queue_tail');
  coll := OpenColl(dir);
  try
    { ---- 7a. slot 8 本来在队首 -> 移到队尾 ---- }
    prio := ReadPrioRaw(dir);
    EqInt('  precondition: slot 8 is at the head', prio[0], 8);
    elemBefore := HexRange(ReadEl(dir, 8).Raw, 0, SM_ELEMENT_SIZE);
    Snapshot(dir, before);
    msg := '';
    Check('MoveToQueueTail(slot 8) -> True', MoveToQueueTail(coll, 8, msg));
    Report.Add('       [' + msg + ']');
    EqInt('  slot 8 is now last', PrioTail(dir), 8);
    EqInt('  queue length unchanged', PrioCount(dir), Length(prio));
    EqStr('  element record byte-identical',
      HexRange(ReadEl(dir, 8).Raw, 0, SM_ELEMENT_SIZE), elemBefore);

    prio := ReadPrioRaw(dir);
    Check('  the other 10 elements kept their relative order',
      (Length(prio) = 11) and (prio[0] = 9) and (prio[1] = 10) and
      (prio[2] = 11) and (prio[3] = 7) and (prio[4] = 6) and
      (prio[5] = 5) and (prio[6] = 3) and (prio[7] = 4) and
      (prio[8] = 2) and (prio[9] = 1) and (prio[10] = 8));
    Report.Add('       queue now = ' + IntToStr(prio[0]) + ',' + IntToStr(prio[1]) +
      ',' + IntToStr(prio[2]) + ',' + IntToStr(prio[3]) + ',' + IntToStr(prio[4]) +
      ',' + IntToStr(prio[5]) + ',' + IntToStr(prio[6]) + ',' + IntToStr(prio[7]) +
      ',' + IntToStr(prio[8]) + ',' + IntToStr(prio[9]) + ',' + IntToStr(prio[10]));

    Snapshot(dir, after);
    DiffTree(before, after, [F_PRIO], changed, 'MoveToQueueTail(slot 8)');
    EqInt('  exactly 1 file changed', changed.Count, 1);
    changed.Free;

    { ---- 7b. 已经在队尾 -> 不重写文件 ---- }
    Snapshot(dir, before);
    msg := '';
    Check('MoveToQueueTail(slot 8) again -> True', MoveToQueueTail(coll, 8, msg));
    Report.Add('       [' + msg + ']');
    Snapshot(dir, after);
    DiffTree(before, after, [], changed, 'MoveToQueueTail(已经在队尾)');
    Check('  already-at-tail: 0 files changed', changed.Count = 0);
    changed.Free;

    { ---- 7c. 不在队列里 -> 追加到末尾 ---- }
    prio := ReadPrioRaw(dir);
    for i := 0 to High(prio) do
      if prio[i] = 5 then
      begin
        prio[i] := prio[High(prio)];
        SetLength(prio, Length(prio) - 1);
        Break;
      end;
    WritePrioRaw(dir, prio);
    EqInt('  precondition: queue has 10 entries, slot 5 missing', PrioCount(dir), 10);
    elemBefore := HexRange(ReadEl(dir, 5).Raw, 0, SM_ELEMENT_SIZE);
    Snapshot(dir, before);
    msg := '';
    Check('MoveToQueueTail(slot 5, not in the queue) -> True',
      MoveToQueueTail(coll, 5, msg));
    Report.Add('       [' + msg + ']');
    EqInt('  slot 5 appended at the tail', PrioTail(dir), 5);
    EqInt('  queue length back to 11', PrioCount(dir), 11);
    EqStr('  element 5 record byte-identical',
      HexRange(ReadEl(dir, 5).Raw, 0, SM_ELEMENT_SIZE), elemBefore);
    Snapshot(dir, after);
    DiffTree(before, after, [F_PRIO], changed, 'MoveToQueueTail(追加)');
    EqInt('  exactly 1 file changed', changed.Count, 1);
    changed.Free;
  finally
    coll.Free;
  end;
end;

{ ================================================================ 用例 8 }
{ PendingCount / WriteRepetitions 两阶段写 / 临时文件不残留。 }
procedure CasePendingCountAndWrite(const ASrc: string);
var
  dir: string;
  coll: TSMCollection;
  vals: TIntArray;
  msg: string;
  sr: TSearchRec;
  tmpLeft: Integer;
begin
  Report.Add('');
  Report.Add('--- 8. PendingCount / WriteRepetitions ---');
  dir := FreshCopy(ASrc, 'c8_pending');
  coll := OpenColl(dir);
  try
    EqInt('PendingCount(slot 2)', PendingCount(coll, 2), ReadRepsRaw(dir)[1]);
    EqInt('PendingCount(slot 2) = interval + 1', PendingCount(coll, 2),
      ReadEl(dir, 2).Interval + 1);
    EqInt('PendingCount(空槽 12)', PendingCount(coll, SLOT_EMPTY), 0);
    EqInt('PendingCount(越界 0)', PendingCount(coll, 0), 0);
    EqInt('PendingCount(越界 999)', PendingCount(coll, 999), 0);

    Check('ReadRepetitions returns True', ReadRepetitions(coll, vals));
    vals[1] := 42;
    msg := '';
    Check('WriteRepetitionsEx returns True: ' + msg, WriteRepetitionsEx(coll, vals, msg));
    EqInt('  re-read after write', ReadRepsRaw(dir)[1], 42);
    EqInt('  file size unchanged', RepsRawByteCount(dir), Length(vals) * 4);

    Check('WriteRepetitions (plain) returns True', WriteRepetitions(coll, vals));
    EqInt('  plain WriteRepetitions too', ReadRepsRaw(dir)[1], 42);

    tmpLeft := 0;
    if FindFirst(IncludeTrailingPathDelimiter(dir) + 'info\*.smcmdtmp',
      faAnyFile, sr) = 0 then
    begin
      repeat
        Inc(tmpLeft);
      until FindNext(sr) <> 0;
      FindClose(sr);
    end;
    EqInt('  no *.smcmdtmp left in info\', tmpLeft, 0);
  finally
    coll.Free;
  end;
end;

{ =================================================================== main }

var
  src: string;
  okAll: Boolean;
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

  Report := TStringList.Create;
  try
    Report.Add('testcommands: Remember / Reschedule / Queue + repetitions.dat');
    Report.Add('  source collection : ' + src + '  (read-only)');
    Report.Add('  working copies    : ' + IncludeTrailingPathDelimiter(CASE_ROOT) +
      CASE_PREFIX + '*');
    Report.Add('  semantics         : REMEMBER_SCHEDULE_QUEUE.md (R1 field tables)');

    CaseReadRepetitions(src);
    CaseRememberPending(src);
    CaseRememberScheduled(src);
    CaseReschedule(src);
    CaseQueueElement(src);
    CaseBoundaries(src);
    CaseMoveToQueueTail(src);
    CasePendingCountAndWrite(src);

    okAll := failures = 0;

    Report.Add('');
    Report.Add('=======================================================================');
    Report.Add(Format('checks=%d failures=%d', [checks, failures]));
    if okAll then
      Report.Add('RESULT: ALL PASS')
    else
      Report.Add('RESULT: FAIL');

    EmitUtf8(IncludeTrailingPathDelimiter(outDir) + 'testcommands_out.txt', Report.Text);
    WriteLn(Report.Text);
    WriteLn('written: ', IncludeTrailingPathDelimiter(outDir), 'testcommands_out.txt');
  finally
    Report.Free;
  end;

  if okAll then
    Halt(0)
  else
    Halt(1);
end.
