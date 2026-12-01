program testpostpone_extra;
{$mode objfpc}{$H+}

{ Auto-postpone 的三个「跳过」条件（R3-B）的端到端自测。

  测试对象：units\smpriority.pas 的 AutoPostpone（不是 uPostponeDlg）。
  覆盖：
    1. Priority / Priority limit：'Skip the following number of top priority
       elements' —— Priority=1 时跳过 priority.sub 最前 N 个；
    2. Item/Topic skip postpone：推迟次数（ElementInfo.dat +53
       RecentPostpones）达到阈值时跳过（原版比较前先 +1，等价于 >=）；
    3. Dilute：=0 时只推迟 info\Outstanding*.sub 里的元素，=1 时整条
       priority.sub 都要。
  以及整树 diff：AutoPostpone 只允许改 info\ElementInfo.dat 的 +16..+17 与
  +34..+39；priority.sub / RepetitionHistory.dat / Outstanding*.sub 逐字节不变。

  ── 用法（从 sm19src 目录跑；自己准备副本，不写 C:\supermemo\systems）──
    testpostpone_extra.exe --src=<pristine collection> --dst=<working dir>
                           [--log=<file>] [--keep]

    --src  只读的原始副本（例如 robocopy 自 C:\supermemo\systems\EXTEST）
    --dst  工作副本；每个用例前清空并从 --src 重新拷一份
    --log  日志文件（不给就只写 stdout）
    --keep 保留最后一个用例的 dst（调试用）

  退出码：0 = 全部通过，1 = 有失败，2 = 用法错误。
}

uses
  Classes, SysUtils,
  smcollection, smnumcodec, smpriority;

const
  RECSIZE = 118;
  EP_TYPE = 0;
  EP_TITLEID = 2;
  EP_INTERVAL = 16;
  EP_RATIO = 34;

var
  Checks: Integer = 0;
  Failures: Integer = 0;
  Log: TStringList;
  WorkDst: string = '';

procedure L(const S: string);
begin
  Log.Add(S);
end;

procedure Head(const S: string);
begin
  Log.Add('');
  Log.Add('=== ' + S + ' ===');
end;

procedure Check(const AName: string; AOk: Boolean; const ADetail: string);
begin
  Inc(Checks);
  if AOk then
    Log.Add(Format('  [PASS] %-62s %s', [AName, ADetail]))
  else
  begin
    Inc(Failures);
    Log.Add(Format('  [FAIL] %-62s %s', [AName, ADetail]));
  end;
end;

function Opt(const AName, ADefault: string): string;
var
  i: Integer;
  s: string;
begin
  Result := ADefault;
  for i := 1 to ParamCount do
  begin
    s := ParamStr(i);
    if Pos('--' + AName + '=', s) = 1 then
      Exit(Copy(s, Length(AName) + 4, MaxInt));
  end;
end;

function Flag(const AName: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 1 to ParamCount do
    if ParamStr(i) = '--' + AName then
      Exit(True);
end;

{ ───────────────────────────── 字节小工具 ───────────────────────────── }

function ReadWholeFile(const APath: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  Data := nil;
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Data, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Data[0], fs.Size);
    Result := True;
  finally
    fs.Free;
  end;
end;

function WriteWholeFile(const APath: string; const Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  try
    fs := TFileStream.Create(APath, fmCreate);
    try
      if Length(Data) > 0 then
        fs.WriteBuffer(Data[0], Length(Data));
    finally
      fs.Free;
    end;
    Result := True;
  except
    Result := False;
  end;
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
begin
  Result := 0;
  if (Off < 0) or (Off + 4 > Length(D)) then
    Exit;
  Result := LongInt(D[Off]) or (LongInt(D[Off + 1]) shl 8) or
    (LongInt(D[Off + 2]) shl 16) or (LongInt(D[Off + 3]) shl 24);
end;

function GetU16(const D: TBytes; Off: Integer): Integer; inline;
begin
  Result := Integer(Word(D[Off]) or (Word(D[Off + 1]) shl 8));
end;

procedure PutU16(var D: TBytes; Off, Value: Integer); inline;
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
begin
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
  D[Off + 2] := Byte((Value shr 16) and $FF);
  D[Off + 3] := Byte((Value shr 24) and $FF);
end;

function BytesOf(const D: TBytes; Off, Len: Integer): TBytes;
begin
  SetLength(Result, Len);
  if (Off < 0) or (Off + Len > Length(D)) then
  begin
    SetLength(Result, 0);
    Exit;
  end;
  Move(D[Off], Result[0], Len);
end;

function SameBytes(const A, B: TBytes): Boolean;
begin
  Result := (Length(A) = Length(B)) and
    ((Length(A) = 0) or CompareMem(@A[0], @B[0], Length(A)));
end;

function FnvHash(const B: TBytes): LongWord;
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

function IntervalOf(const Data: TBytes; Slot: Integer): Integer;
begin
  Result := GetU16(Data, (Slot - 1) * RECSIZE + EP_INTERVAL);
end;

function TitleOf(const Data: TBytes; Slot: Integer): LongInt;
begin
  Result := GetI32(Data, (Slot - 1) * RECSIZE + EP_TITLEID);
end;

function IsLive(const Data: TBytes; Slot: Integer): Boolean;
begin
  Result := (Slot >= 1) and ((Slot - 1) * RECSIZE + RECSIZE <= Length(Data)) and
    (TitleOf(Data, Slot) <> -1);
end;

function QueueStr(const Ids: TIntArray): string;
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

{ ───────────────────────── 文件 / 目录小工具 ────────────────────────── }

function CopyOneFile(const ASrc, ADst: string): Boolean;
var
  fsIn, fsOut: TFileStream;
begin
  Result := False;
  try
    fsIn := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
    try
      fsOut := TFileStream.Create(ADst, fmCreate);
      try
        fsOut.CopyFrom(fsIn, 0);
      finally
        fsOut.Free;
      end;
    finally
      fsIn.Free;
    end;
    Result := True;
  except
    Result := False;
  end;
end;

function CopyTree(const ASrc, ADst: string): Boolean;
var
  sr: TSearchRec;
  target: string;
begin
  Result := False;
  if not DirectoryExists(ASrc) then
    Exit;
  if not DirectoryExists(ADst) then
    if not ForceDirectories(ADst) then
      Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ASrc) + '*', faAnyFile, sr) <> 0 then
    Exit(True);
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      target := IncludeTrailingPathDelimiter(ADst) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
      begin
        if not CopyTree(IncludeTrailingPathDelimiter(ASrc) + sr.Name, target) then
          Exit;
      end
      else if not CopyOneFile(IncludeTrailingPathDelimiter(ASrc) + sr.Name, target) then
        Exit;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  Result := True;
end;

procedure WipeDir(const ADir: string);
var
  sr: TSearchRec;
  target: string;
begin
  if not DirectoryExists(ADir) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      target := IncludeTrailingPathDelimiter(ADir) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        WipeDir(target)
      else
        DeleteFile(target);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(ADir);
end;

{ ─────────────────────── 目录树快照 / 整树 diff ─────────────────────── }

procedure AddTree(const ARoot, ARel: string; A: TStringList);
var
  sr: TSearchRec;
  dir, rel, full: string;
  b: TBytes;
begin
  dir := IncludeTrailingPathDelimiter(ARoot);
  if ARel <> '' then
    dir := dir + ARel;
  dir := IncludeTrailingPathDelimiter(dir);
  if FindFirst(dir + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      rel := sr.Name;
      if ARel <> '' then
        rel := ARel + PathDelim + sr.Name;
      full := dir + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        AddTree(ARoot, rel, A)
      else
      begin
        if not ReadWholeFile(full, b) then
          b := nil;
        A.Add(rel + #9 + Format('%8.8x/%d', [FnvHash(b), Length(b)]));
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function SnapshotTree(const ARoot: string): TStringList;
begin
  Result := TStringList.Create;
  Result.Sorted := True;
  Result.Duplicates := dupIgnore;
  AddTree(ARoot, '', Result);
end;

function LineName(const Line: string): string;
var
  p: Integer;
begin
  p := Pos(#9, Line);
  if p > 0 then
    Result := Copy(Line, 1, p - 1)
  else
    Result := Line;
end;

function FindByName(const List: TStringList; const AName: string): Integer;
var
  i: Integer;
begin
  for i := 0 to List.Count - 1 do
    if LineName(List[i]) = AName then
      Exit(i);
  Result := -1;
end;

function SnapshotDiff(const A, B: TStringList): string;
var
  i, j: Integer;
  changed, added, removed: TStringList;

  function Joined(const AL: TStringList): string;
  begin
    Result := StringReplace(Trim(AL.Text), LineEnding, ', ', [rfReplaceAll]);
  end;

begin
  changed := TStringList.Create;
  added := TStringList.Create;
  removed := TStringList.Create;
  try
    for i := 0 to A.Count - 1 do
    begin
      j := FindByName(B, LineName(A[i]));
      if j < 0 then
        removed.Add(LineName(A[i]))
      else if A[i] <> B[j] then
        changed.Add(LineName(A[i]));
    end;
    for j := 0 to B.Count - 1 do
      if FindByName(A, LineName(B[j])) < 0 then
        added.Add(LineName(B[j]));
    Result := '';
    if changed.Count > 0 then
      Result := Result + 'changed [' + Joined(changed) + '] ';
    if removed.Count > 0 then
      Result := Result + 'removed [' + Joined(removed) + '] ';
    if added.Count > 0 then
      Result := Result + 'added [' + Joined(added) + '] ';
    Result := Trim(Result);
    if Result = '' then
      Result := '(no file changed)';
  finally
    changed.Free;
    added.Free;
    removed.Free;
  end;
end;

{ ─────────────────────────── 用例准备工作 ─────────────────────────── }

function QuickSettings: TSMPostponeSettings;
begin
  Result := DefaultPostponeSettings;
  Result.Dilute := True;
  Result.PriorityFlag := 0;
  Result.PriorityLimit := 0;
  { 100% 延迟 + 1..500 的区间：EXTEST 里每个 item/topic 都会被放大 }
  Result.ItemDelay := 100;
  Result.TopicDelay := 100;
  Result.ItemModifyByFI := False;
  Result.TopicModifyByAF := False;
  Result.ItemMinInterval := 1;
  Result.TopicMinInterval := 1;
  Result.ItemMaxInterval := 500;
  Result.TopicMaxInterval := 500;
  Result.ItemSkipInterval := 100000;
  Result.TopicSkipInterval := 100000;
  Result.ItemSkipFI := 0;
  Result.TopicSkipAF := 0;
  Result.ItemSkipPostpone := 1000;
  Result.TopicSkipPostpone := 1000;
  Result.ItemPriority := 100000;
  Result.TopicPriority := 100000;
  Result.SkipItems := False;
  Result.SkipTopics := False;
  Result.ItemModifyByFI := False;
  Result.TopicModifyByAF := False;
  Result.SubBranchUse := 1;
end;

function Prepare(const ASrc: string; const S: TSMPostponeSettings;
  out ACollection: TSMCollection; out AMsg: string): Boolean;
var
  ADst: string;
begin
  Result := False;
  ADst := WorkDst;
  WipeDir(ADst);
  if not CopyTree(ASrc, ADst) then
  begin
    AMsg := 'cannot copy ' + ASrc + ' -> ' + ADst;
    Exit;
  end;
  ACollection := TSMCollection.Create(ADst);
  if not WritePostponeSettings(ACollection, S, AMsg) then
  begin
    ACollection.Free;
    ACollection := nil;
    Exit;
  end;
  Result := True;
end;

{ 直接改 ElementInfo.dat 里的 +49/+53（造出「已经推迟过 N 次」的状态） }
procedure PatchCounts(const ARoot: string; ASlot, ATotal, ARecent: Integer);
var
  p: string;
  b: TBytes;
  off: Integer;
begin
  p := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'ElementInfo.dat';
  if not ReadWholeFile(p, b) then
    raise Exception.Create('cannot read ' + p);
  off := (ASlot - 1) * RECSIZE;
  PutI32(b, off + 49, ATotal);
  PutI32(b, off + 53, ARecent);
  if not WriteWholeFile(p, b) then
    raise Exception.Create('cannot write ' + p);
end;

procedure WriteSlotFile(const ARoot, AName: string; const ASlots: array of Integer);
var
  p: string;
  b: TBytes;
  i: Integer;
begin
  p := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + AName;
  SetLength(b, Length(ASlots) * 4);
  for i := 0 to High(ASlots) do
    PutI32(b, i * 4, ASlots[i]);
  if not WriteWholeFile(p, b) then
    raise Exception.Create('cannot write ' + p);
end;

procedure DeleteIfExists(const APath: string);
begin
  if FileExists(APath) then
    DeleteFile(APath);
end;

function MsgHas(const AMsg, ANeedle: string): Boolean;
begin
  Result := Pos(LowerCase(ANeedle), LowerCase(AMsg)) > 0;
end;

{ ── 字节级 diff：只允许 +16..+17 与 +34..+39 ── }
procedure DiffRecords(const A, B: TBytes; out ChangedSlots: string;
  out DiffCount: Integer; out OnlyAllowed: Boolean);
var
  i, slot, localOff: Integer;
  seen: array of Boolean;
  badList: string;
begin
  ChangedSlots := '';
  DiffCount := 0;
  OnlyAllowed := True;
  badList := '';
  if Length(A) <> Length(B) then
  begin
    OnlyAllowed := False;
    ChangedSlots := Format('length differs %d vs %d', [Length(A), Length(B)]);
    Exit;
  end;
  if Length(A) = 0 then
    Exit;
  SetLength(seen, Length(A) div RECSIZE + 2);
  for i := 0 to High(A) do
    if A[i] <> B[i] then
    begin
      Inc(DiffCount);
      slot := i div RECSIZE + 1;
      localOff := i mod RECSIZE;
      if not ((localOff = 16) or (localOff = 17) or
              ((localOff >= 34) and (localOff <= 39))) then
      begin
        OnlyAllowed := False;
        badList := badList + Format(' slot%d+%d(%s->%s)',
          [slot, localOff, IntToHex(A[i], 2), IntToHex(B[i], 2)]);
      end;
      if (slot >= 0) and (slot < Length(seen)) then
        seen[slot] := True;
    end;
  for slot := 1 to High(seen) do
    if seen[slot] then
    begin
      if ChangedSlots <> '' then
        ChangedSlots := ChangedSlots + ', ';
      ChangedSlots := ChangedSlots + IntToStr(slot);
    end;
end;

{ ─────────────────────────────── 用例 ─────────────────────────────── }

procedure CasePriorityTopN(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  before, after, pqB, pqA, histB, histA: TBytes;
  treeB, treeA: TStringList;
  ids: TIntArray;
  affected: Integer;
  msg, changed, snap: string;
  diffCount: Integer;
  onlyAllowed: Boolean;
begin
  Head('1. Priority = top N (Priority=1, limit=3): first 3 of priority.sub are not postponed');
  S := QuickSettings;
  S.PriorityFlag := 1;
  S.PriorityLimit := 3;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  L('  settings: Priority=1, Priority limit=3, Dilute=1, item/topic delay 100%');
  try
    if not SMPReadQueue(C, ids) then
    begin
      Check('priority.sub readable', False, '');
      Exit;
    end;
    L('  priority.sub: ' + QueueStr(ids));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', before);
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\priority.sub', pqB);
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\RepetitionHistory.dat', histB);
    treeB := SnapshotTree(C.Root);
    try
      Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
        StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
      L('  ' + StringReplace(msg, LineEnding, ' # ', [rfReplaceAll]));
      Check('affected = 7 (10 postponeable - top 3)', affected = 7,
        IntToStr(affected));
      Check('message says 3 skipped by the priority limit',
        MsgHas(msg, '3 skipped by the priority limit'), msg);
      L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
      after := nil;
      ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
      Check('slot 8 (position 1) not postponed: interval stays 1',
        IntervalOf(after, 8) = 1, IntToStr(IntervalOf(after, 8)));
      Check('slot 9 (position 2) not postponed: interval stays 4',
        IntervalOf(after, 9) = 4, IntToStr(IntervalOf(after, 9)));
      Check('slot 10 (position 3) not postponed: interval stays 4',
        IntervalOf(after, 10) = 4, IntToStr(IntervalOf(after, 10)));
      Check('slot 11 (position 4) postponed: 3 -> 6',
        IntervalOf(after, 11) = 6, IntToStr(IntervalOf(after, 11)));
      Check('slot 2 postponed: 1 -> 2', IntervalOf(after, 2) = 2,
        IntToStr(IntervalOf(after, 2)));
      Check('slot 3 postponed: 6 -> 12', IntervalOf(after, 3) = 12,
        IntToStr(IntervalOf(after, 3)));
      Check('slot 4 postponed: 3 -> 6', IntervalOf(after, 4) = 6,
        IntToStr(IntervalOf(after, 4)));
      ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\priority.sub', pqA);
      ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\RepetitionHistory.dat', histA);
      Check('priority.sub byte-identical', SameBytes(pqB, pqA), '');
      Check('RepetitionHistory.dat byte-identical', SameBytes(histB, histA), '');
      DiffRecords(before, after, changed, diffCount, onlyAllowed);
      Check('only +16..+17 and +34..+39 changed in ElementInfo.dat',
        onlyAllowed and (diffCount > 0),
        Format('%d byte(s) in slot(s) %s', [diffCount, changed]));
      treeA := SnapshotTree(C.Root);
      try
        snap := SnapshotDiff(treeB, treeA);
        L('  files changed: ' + snap);
        Check('whole tree: only info\ElementInfo.dat changed',
          snap = 'changed [info\ElementInfo.dat]', snap);
      finally
        treeA.Free;
      end;
    finally
      treeB.Free;
    end;
  finally
    C.Free;
  end;
end;

procedure CasePriorityOff(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  before, after: TBytes;
  affected: Integer;
  msg: string;
begin
  Head('2. Priority=0: the limit is ignored (Parameters method)');
  S := QuickSettings;
  S.PriorityFlag := 0;
  S.PriorityLimit := 3;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  L('  settings: Priority=0, Priority limit=3 (must be ignored), Dilute=1');
  try
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', before);
    Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
    Check('affected = 10 (limit ignored)', affected = 10, IntToStr(affected));
    Check('slot 8 (queue position 1) WAS postponed: 1 -> 2',
      IntervalOf(after, 8) = 2, IntToStr(IntervalOf(after, 8)));
    Check('slot 9 (queue position 2) WAS postponed: 4 -> 8',
      IntervalOf(after, 9) = 8, IntToStr(IntervalOf(after, 9)));
    Check('slot 10 (queue position 3) WAS postponed: 4 -> 8',
      IntervalOf(after, 10) = 8, IntToStr(IntervalOf(after, 10)));
    Check('message does not claim any priority-limit skip',
      not MsgHas(msg, 'skipped by the priority limit (top'), msg);
  finally
    C.Free;
  end;
end;

procedure CasePriorityLimitTooBig(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  before, after: TBytes;
  treeB, treeA: TStringList;
  affected: Integer;
  msg, snap: string;
begin
  Head('3. boundary: Priority limit (50) exceeds the queue length (11)');
  S := QuickSettings;
  S.PriorityFlag := 1;
  S.PriorityLimit := 50;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  try
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', before);
    treeB := SnapshotTree(C.Root);
    try
      Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
        StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
      L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
      Check('affected = 0 (every candidate sits in the top 50)', affected = 0,
        IntToStr(affected));
      ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
      Check('ElementInfo.dat byte-identical when nothing is postponed',
        SameBytes(before, after), '');
      treeA := SnapshotTree(C.Root);
      try
        snap := SnapshotDiff(treeB, treeA);
        Check('no file changed in the whole tree', snap = '(no file changed)', snap);
      finally
        treeA.Free;
      end;
    finally
      treeB.Free;
    end;
  finally
    C.Free;
  end;
end;

procedure CaseSkipPostponeItem(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  before, after: TBytes;
  affected: Integer;
  msg, changed: string;
  diffCount: Integer;
  onlyAllowed: Boolean;
begin
  Head('4. Item skip postpone: recent >= threshold is skipped (items only)');
  S := QuickSettings;
  S.ItemSkipPostpone := 3;
  S.TopicSkipPostpone := 100;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  L('  settings: Item skip postpone=3, Topic skip postpone=100, Dilute=1');
  L('  patched(Total/Recent): slot4 (item) 4/4, slot5 (topic) 4/4, slot8 (item) 99/0');
  PatchCounts(C.Root, 4, 4, 4);
  PatchCounts(C.Root, 5, 4, 4);
  PatchCounts(C.Root, 8, 99, 0);
  try
    Check('PostponeCountOf(slot 4) = 4 (RecentPostpones +53)',
      PostponeCountOf(C, 4) = 4, IntToStr(PostponeCountOf(C, 4)));
    Check('TotalPostponeCountOf(slot 8) = 99 (TotalPostpones +49)',
      TotalPostponeCountOf(C, 8) = 99, IntToStr(TotalPostponeCountOf(C, 8)));
    Check('PostponeCountOf(slot 5) = 4', PostponeCountOf(C, 5) = 4,
      IntToStr(PostponeCountOf(C, 5)));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', before);
    Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
    Check('slot 4 (item, recent 4 >= 3) skipped: interval stays 3',
      IntervalOf(after, 4) = 3, IntToStr(IntervalOf(after, 4)));
    Check('slot 5 (topic, recent 4 < 100) postponed: 1 -> 2',
      IntervalOf(after, 5) = 2, IntToStr(IntervalOf(after, 5)));
    Check('slot 8 (item, Total=99 but Recent=0) postponed: 1 -> 2',
      IntervalOf(after, 8) = 2, IntToStr(IntervalOf(after, 8)));
    Check('affected = 9 (10 - item slot 4)', affected = 9, IntToStr(affected));
    Check('message counts 1 skipped by the postpone count',
      MsgHas(msg, '1 skipped by the postpone count'), msg);
    DiffRecords(before, after, changed, diffCount, onlyAllowed);
    Check('only +16..+17 and +34..+39 changed',
      onlyAllowed and (diffCount > 0), Format('%d byte(s)', [diffCount]));
  finally
    C.Free;
  end;
end;

procedure CaseSkipPostponeTopic(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  before, after: TBytes;
  affected: Integer;
  msg: string;
begin
  Head('5. Topic skip postpone: recent >= threshold is skipped (topics only)');
  S := QuickSettings;
  S.ItemSkipPostpone := 100;
  S.TopicSkipPostpone := 3;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  L('  settings: Item skip postpone=100, Topic skip postpone=3, Dilute=1');
  L('  patched(Total/Recent): slot2 (topic) 4/4, slot4 (item) 4/4');
  PatchCounts(C.Root, 2, 4, 4);
  PatchCounts(C.Root, 4, 4, 4);
  try
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', before);
    Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
    Check('slot 2 (topic, recent 4 >= 3) skipped: interval stays 1',
      IntervalOf(after, 2) = 1, IntToStr(IntervalOf(after, 2)));
    Check('slot 4 (item, recent 4 < 100) postponed: 3 -> 6',
      IntervalOf(after, 4) = 6, IntToStr(IntervalOf(after, 4)));
    Check('affected = 9', affected = 9, IntToStr(affected));
  finally
    C.Free;
  end;
end;

procedure CaseSkipPostponeBoundary(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  before, after: TBytes;
  affected: Integer;
  msg: string;
begin
  Head('6. boundary: skip postpone=3 skips recent>=3 but not recent=0/2');
  S := QuickSettings;
  S.ItemSkipPostpone := 3;
  S.TopicSkipPostpone := 3;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  L('  settings: Item/Topic skip postpone=3');
  L('  patched(Recent): slot5=3 (skip), slot6=0 (postpone), slot7=2 (postpone)');
  PatchCounts(C.Root, 5, 0, 3);
  PatchCounts(C.Root, 6, 0, 0);
  PatchCounts(C.Root, 7, 0, 2);
  try
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', before);
    Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
    Check('slot 5 (recent 3 >= 3) skipped: interval stays 1',
      IntervalOf(after, 5) = 1, IntToStr(IntervalOf(after, 5)));
    Check('slot 6 (recent 0 < 3) postponed: 1 -> 2',
      IntervalOf(after, 6) = 2, IntToStr(IntervalOf(after, 6)));
    Check('slot 7 (recent 2 < 3) postponed: 1 -> 2',
      IntervalOf(after, 7) = 2, IntToStr(IntervalOf(after, 7)));
    Check('affected = 9', affected = 9, IntToStr(affected));
  finally
    C.Free;
  end;
end;

procedure CaseDiluteOff(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  before, after: TBytes;
  ids: TIntArray;
  affected: Integer;
  msg, src: string;
  exists: Boolean;
begin
  Head('7. Dilute=0: only elements in info\Outstanding*.sub are postponed');
  S := QuickSettings;
  S.Dilute := False;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  WriteSlotFile(C.Root, 'Outstanding.sub', [8]);
  DeleteIfExists(IncludeTrailingPathDelimiter(C.Root) + 'info\OutstandingItems.sub');
  DeleteIfExists(IncludeTrailingPathDelimiter(C.Root) + 'info\OutstandingTopics.sub');
  L('  Outstanding.sub := [8] (only slot 8 is outstanding)');
  try
    Check('SMPReadOutstandingIds reads [8]',
      SMPReadOutstandingIds(C, ids, src, exists) and (Length(ids) = 1) and
      (ids[0] = 8), QueueStr(ids));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', before);
    Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
    Check('affected = 1 (only the outstanding item)', affected = 1,
      IntToStr(affected));
    Check('slot 8 (outstanding item) postponed: 1 -> 2',
      IntervalOf(after, 8) = 2, IntToStr(IntervalOf(after, 8)));
    Check('slot 2 (topic, not outstanding) NOT postponed: interval stays 1',
      IntervalOf(after, 2) = 1, IntToStr(IntervalOf(after, 2)));
    Check('slot 3 (topic, not outstanding) NOT postponed: interval stays 6',
      IntervalOf(after, 3) = 6, IntToStr(IntervalOf(after, 3)));
    Check('slot 4 (item, not outstanding) NOT postponed: interval stays 3',
      IntervalOf(after, 4) = 3, IntToStr(IntervalOf(after, 4)));
    Check('message mentions Dilute=0 scope', MsgHas(msg, 'Dilute=0'), msg);
  finally
    C.Free;
  end;
end;

procedure CaseDiluteOn(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  after: TBytes;
  affected: Integer;
  msg: string;
begin
  Head('8. Dilute=1: every live item/topic is postponed (Outstanding=[8])');
  S := QuickSettings;
  S.Dilute := True;
  if not Prepare(ASrc, S, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  WriteSlotFile(C.Root, 'Outstanding.sub', [8]);
  DeleteIfExists(IncludeTrailingPathDelimiter(C.Root) + 'info\OutstandingItems.sub');
  DeleteIfExists(IncludeTrailingPathDelimiter(C.Root) + 'info\OutstandingTopics.sub');
  L('  Outstanding.sub := [8], Dilute=1');
  try
    Check('AutoPostpone returns True', AutoPostpone(C, affected, msg, True),
      StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    L('  log: ' + StringReplace(msg, LineEnding, ' | ', [rfReplaceAll]));
    ReadWholeFile(IncludeTrailingPathDelimiter(C.Root) + 'info\ElementInfo.dat', after);
    Check('affected = 10 (all live items/topics, not just the outstanding one)',
      affected = 10, IntToStr(affected));
    Check('slot 2 (not outstanding, Dilute=1) postponed: 1 -> 2',
      IntervalOf(after, 2) = 2, IntToStr(IntervalOf(after, 2)));
    Check('slot 3 postponed: 6 -> 12', IntervalOf(after, 3) = 12,
      IntToStr(IntervalOf(after, 3)));
  finally
    C.Free;
  end;
end;

procedure CaseDiluteDefault(const ASrc: string);
var
  C: TSMCollection;
  S: TSMPostponeSettings;
  msg: string;
  affected: Integer;
begin
  Head('9. Dilute default: a collection without postpone.ini reads Dilute=0');
  if not Prepare(ASrc, DefaultPostponeSettings, C, msg) then
  begin
    Check('prepare working copy', False, msg);
    Exit;
  end;
  DeleteIfExists(IncludeTrailingPathDelimiter(C.Root) + 'postpone.ini');
  try
    Check('ReadPostponeSettings falls back to the built-in defaults',
      (not ReadPostponeSettings(C, S, msg)) and (not S.Dilute) and
      (S.PriorityFlag = 0) and (S.ItemSkipPostpone = 50) and
      (S.TopicSkipPostpone = 100),
      msg);
    Check('default Dilute is False (outstanding-only)', not S.Dilute,
      BoolToStr(S.Dilute, True));
  finally
    C.Free;
  end;
end;

{ ─────────────────────────────── 主程序 ─────────────────────────────── }

var
  src, dst, logPath: string;
  i: Integer;
  ok: Boolean;
begin
  Log := TStringList.Create;
  try
    src := ExcludeTrailingPathDelimiter(Opt('src', ''));
    dst := ExcludeTrailingPathDelimiter(Opt('dst', ''));
    logPath := Opt('log', '');
    if (src = '') or (dst = '') then
    begin
      WriteLn('usage: testpostpone_extra --src=<pristine collection> ' +
        '--dst=<working dir> [--log=<file>] [--keep]');
      Halt(2);
    end;
    if not DirectoryExists(src) then
    begin
      WriteLn('source collection does not exist: ', src);
      Halt(2);
    end;
    if SameFileName(src, dst) then
    begin
      WriteLn('refusing to run: --src and --dst are the same directory');
      Halt(2);
    end;

    WorkDst := dst;
    L('testpostpone_extra - R3-B auto-postpone skip conditions');
    L('source  : ' + src);
    L('working : ' + dst);

    { 每个用例自己 Prepare；这里先建一次目录避免空路径 }
    if not DirectoryExists(dst) then
      ok := ForceDirectories(dst);

    CasePriorityTopN(src);
    CasePriorityOff(src);
    CasePriorityLimitTooBig(src);
    CaseSkipPostponeItem(src);
    CaseSkipPostponeTopic(src);
    CaseSkipPostponeBoundary(src);
    CaseDiluteOff(src);
    CaseDiluteOn(src);
    CaseDiluteDefault(src);

    Log.Add('');
    Log.Add(Format('checks=%d failures=%d', [Checks, Failures]));
    if Failures = 0 then
      Log.Add('RESULT: all checks passed')
    else
      Log.Add(Format('RESULT: %d check(s) FAILED', [Failures]));
    if logPath <> '' then
      Log.SaveToFile(logPath);
    try
      WriteLn(Log.Text);
    except
    end;
    if Failures = 0 then
      Halt(0)
    else
      Halt(1);
  finally
    Log.Free;
  end;
end.
