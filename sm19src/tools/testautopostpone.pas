program testautopostpone;
{$mode objfpc}{$H+}

{ Auto-postpone 的 B3 研究实现自测（原版公式对照 + FSRS 调平 + 写盘安全）。

  覆盖：
    1. smpostponedata：67 字节 TPostponeDataC 的字段偏移、默认值、postpone.ini
       读取（并与 smpriority.TSMPostponeSettings 逐字段对账）、两个夹取。
    2. 原版公式纯函数：elapsed / d0 / delta / clamp / ReRun / 抖动（含报告 §5.4
       的两个样本 1→7（Simulate）/ 1→6（抖动 −1）、6→12）。
    3. 原版单卡决策与跳过条件：Skip items/topics、skip interval、FI、AF、
       推迟计数、优先级百分比、Priority limit。
    4. FSRS 纯函数：S、d0、R(d,S)、二分的 dmaxR（与解析反函数交叉验证）。
    5. FSRS 调平：11 张 d0=6 的合成负载（复现报告 §5.4 的 40.3 基线方差）、
       混合负载、容量约束、高 RMin 无解、单卡、γ 的作用、全部被跳过。
    6. collection 级：EXTEST 副本上 apmOriginal / apmFsrs 的逐卡决策、
       Simulate 不写盘、真写只改 +16/+34、两阶段提交无残留、Dilute /
       PriorityLimit / RMin=0.99 / TodayDay 覆盖。
    7. 回归护栏：smpriority.AutoPostpone 仍在（行为未被我改动，字节范围不变）。

  ── 用法（从 sm19src 目录跑；自己准备副本，绝不碰 C:\supermemo\systems）──
    testautopostpone.exe --src=<pristine collection> --dst=<working copy>
                         [--ini=<postpone.ini>] [--log=<file>] [--keep]

  退出码：0 = 全部通过，1 = 有失败，2 = 用法错误。
}

uses
  Classes, SysUtils, Math,
  smcollection, smnumcodec, smfsrs, smpriority, smpostponedata, smautopostpone;

const
  RECSIZE = 118;

var
  Checks: Integer = 0;
  Failures: Integer = 0;
  Log: TStringList;
  Src, Dst, IniPath: string;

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

procedure CheckI(const AName: string; AGot, AWant: Integer);
begin
  Check(AName, AGot = AWant, Format('got %d want %d', [AGot, AWant]));
end;

procedure CheckD(const AName: string; AGot, AWant, ATol: Double);
begin
  Check(AName, Abs(AGot - AWant) <= ATol,
    Format('got %.12g want %.12g (tol %.3g)', [AGot, AWant, ATol]));
end;

function IIfS(ACond: Boolean; const AYes, ANo: string): string;
begin
  if ACond then Result := AYes else Result := ANo;
end;

function MaxD(A, B: Double): Double;
begin
  if A > B then Result := A else Result := B;
end;

function LoadText(const A: TIntArray): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(A) do
  begin
    if i > 0 then
      Result := Result + ' ';
    Result := Result + IntToStr(A[i]);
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

function HasOpt(const AName: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 1 to ParamCount do
    if ParamStr(i) = '--' + AName then
      Exit(True);
end;

{ ────────────────────────── 文件小工具 ────────────────────────── }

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

function ReadData(const ARoot, ARel: string): TBytes;
var
  p: string;
  fs: TFileStream;
begin
  Result := nil;
  p := IncludeTrailingPathDelimiter(ARoot) + ARel;
  if not FileExists(p) then
    Exit;
  fs := TFileStream.Create(p, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

function WriteData(const ARoot, ARel: string; const B: TBytes): Boolean;
var
  p: string;
  fs: TFileStream;
begin
  Result := False;
  p := IncludeTrailingPathDelimiter(ARoot) + ARel;
  fs := TFileStream.Create(p, fmCreate);
  try
    if Length(B) > 0 then
      fs.WriteBuffer(B[0], Length(B));
    Result := True;
  finally
    fs.Free;
  end;
end;

function CopyOneFile(const ASrc, ADst: string): Boolean;
var
  si, so: TFileStream;
begin
  Result := False;
  si := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
  try
    so := TFileStream.Create(ADst, fmCreate);
    try
      so.CopyFrom(si, 0);
      Result := True;
    finally
      so.Free;
    end;
  finally
    si.Free;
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
        SysUtils.DeleteFile(target);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(ADir);
end;

{ 快照：每个文件一行 "相对路径=字节数|FNV"。路径里的 '=' 不出现，Names/Values 可用。 }
procedure SnapshotTree(const ARoot, ABase: string; AInto: TStringList);
var
  sr: TSearchRec;
  rel: string;
begin
  if FindFirst(IncludeTrailingPathDelimiter(ARoot) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
        SnapshotTree(IncludeTrailingPathDelimiter(ARoot) + sr.Name, ABase, AInto)
      else
      begin
        rel := Copy(IncludeTrailingPathDelimiter(ARoot) + sr.Name,
          Length(IncludeTrailingPathDelimiter(ABase)) + 1, MaxInt);
        AInto.Add(rel + '=' + IntToStr(sr.Size) + '|' +
          IntToStr(FnvHash(ReadData(ABase, rel))));
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function TreeSnapshotOf(const ARoot: string): TStringList;
begin
  Result := TStringList.Create;
  SnapshotTree(ARoot, ARoot, Result);
  Result.Sort;
end;

function SnapshotDiff(const ABefore, AAfter: TStringList): string;
var
  i: Integer;
  rel: string;
  changed, added, removed: TStringList;
begin
  changed := TStringList.Create;
  added := TStringList.Create;
  removed := TStringList.Create;
  try
    for i := 0 to ABefore.Count - 1 do
    begin
      rel := ABefore.Names[i];
      if AAfter.IndexOfName(rel) < 0 then
        removed.Add(rel)
      else if AAfter.Values[rel] <> ABefore.ValueFromIndex[i] then
        changed.Add(rel);
    end;
    for i := 0 to AAfter.Count - 1 do
    begin
      rel := AAfter.Names[i];
      if ABefore.IndexOfName(rel) < 0 then
        added.Add(rel);
    end;
    Result := '';
    if changed.Count > 0 then
      Result := Result + 'changed [' + StringReplace(Trim(changed.Text),
        LineEnding, ',', [rfReplaceAll]) + '] ';
    if added.Count > 0 then
      Result := Result + 'added [' + StringReplace(Trim(added.Text),
        LineEnding, ',', [rfReplaceAll]) + '] ';
    if removed.Count > 0 then
      Result := Result + 'removed [' + StringReplace(Trim(removed.Text),
        LineEnding, ',', [rfReplaceAll]) + '] ';
    Result := Trim(Result);
  finally
    changed.Free;
    added.Free;
    removed.Free;
  end;
end;

{ 递归找文件名以某后缀结尾的文件（检查 .fsrsaptmp/.fsrsapbak 残留） }
function HasFileSuffix(const ARoot, ASuffix: string): Boolean;
var
  sr: TSearchRec;
begin
  Result := False;
  if FindFirst(IncludeTrailingPathDelimiter(ARoot) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      if (sr.Attr and faDirectory) <> 0 then
      begin
        if HasFileSuffix(IncludeTrailingPathDelimiter(ARoot) + sr.Name, ASuffix) then
          Exit(True);
      end
      else if LowerCase(Copy(sr.Name, Length(sr.Name) - Length(ASuffix) + 1,
        MaxInt)) = LowerCase(ASuffix) then
        Exit(True);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

{ 每次从 --src 重建工作副本 }
function PrepareCopy: Boolean;
begin
  Result := False;
  if (Src = '') or (Dst = '') then
    Exit;
  WipeDir(Dst);
  if not CopyTree(Src, Dst) then
    Exit;
  if (IniPath <> '') and FileExists(IniPath) then
    CopyOneFile(IniPath, IncludeTrailingPathDelimiter(Dst) + 'postpone.ini');
  Result := True;
end;

{ ───────────────────── 元素记录字节小工具 ───────────────────── }

function WordAt(const D: TBytes; Off: Integer): Integer;
begin
  Result := Integer(Word(D[Off]) or (Word(D[Off + 1]) shl 8));
end;

function GetI32At(const D: TBytes; Off: Integer): Integer;
begin
  Result := Integer(D[Off]) or (Integer(D[Off + 1]) shl 8) or
    (Integer(D[Off + 2]) shl 16) or (Integer(D[Off + 3]) shl 24);
end;

function DecodeRealAt(const D: TBytes; Off: Integer): Double;
var
  b: array[0..5] of Byte;
begin
  b[0] := D[Off];
  b[1] := D[Off + 1];
  b[2] := D[Off + 2];
  b[3] := D[Off + 3];
  b[4] := D[Off + 4];
  b[5] := D[Off + 5];
  Result := DecodeAF(b);
end;

function GetDoubleAt(const D: TBytes; Off: Integer): Double;
var
  tmp: array[0..7] of Byte;
begin
  Move(D[Off], tmp[0], 8);
  Move(tmp[0], Result, 8);
end;

{ 复用卡槽：跑在已准备好的工作副本上 }
procedure TestLastRepDaySemantics;
var
  data, wl: TBytes;
  n, i, off, lrd, dayFromDate, due, maxDay, d: Integer;
  firstDay: TDateTime;
  ok18, okWl: Boolean;
  cItem, cTopic: array of Integer;
  wi, wt: Integer;
  typ: Byte;
begin
  Head('6a. element +18 = last-repetition day index; due = +18 + interval');
  data := ReadData(Dst, 'info\ElementInfo.dat');
  if Length(data) < RECSIZE then
  begin
    Check('ElementInfo.dat readable', False, '');
    Exit;
  end;
  firstDay := GetDoubleAt(data, 20);
  n := Length(data) div RECSIZE;
  ok18 := True;
  for i := 0 to n - 1 do
  begin
    off := i * RECSIZE;
    if (GetI32At(data, off + 2) = -1) then
      Continue;
    typ := data[off];
    if (typ <> SMA_TYPE_TOPIC) and (typ <> SMA_TYPE_ITEM) then
      Continue;
    if data[off + 1] <> 1 then
      Continue;
    if WordAt(data, off + 12) <= 0 then
      Continue;
    lrd := WordAt(data, off + 18);
    dayFromDate := Trunc(GetDoubleAt(data, off + 20) - firstDay) + 1;
    if lrd <> dayFromDate then
      ok18 := False;
  end;
  Check('+18 == dayIndex(+20) for every live scheduled record', ok18, '');

  wl := ReadData(Dst, 'info\workload.dat');
  maxDay := Length(wl) div 8;
  SetLength(cItem, maxDay + 2);
  SetLength(cTopic, maxDay + 2);
  for i := 0 to n - 1 do
  begin
    off := i * RECSIZE;
    if (GetI32At(data, off + 2) = -1) then
      Continue;
    typ := data[off];
    if (typ <> SMA_TYPE_TOPIC) and (typ <> SMA_TYPE_ITEM) then
      Continue;
    if data[off + 1] <> 1 then
      Continue;
    if WordAt(data, off + 12) <= 0 then
      Continue;
    due := WordAt(data, off + 18) + WordAt(data, off + 16);
    if (due >= 1) and (due <= maxDay) then
    begin
      if typ = SMA_TYPE_ITEM then
        cItem[due] := cItem[due] + 1
      else
        cTopic[due] := cTopic[due] + 1;
    end;
  end;
  okWl := maxDay > 0;
  for d := 1 to maxDay do
  begin
    wi := WordAt(wl, (d - 1) * 8);
    wt := WordAt(wl, (d - 1) * 8 + 2);
    if (wi <> cItem[d]) or (wt <> cTopic[d]) then
      okWl := False;
  end;
  Check('workload.dat day counts == records attributed by (+18 + interval)', okWl,
    Format('workload days=%d', [maxDay]));
end;

{ 逐记录比较：只允许 +16..+17 与 +34..+39 变 }
procedure DiffElementInfo(const ABefore, AAfter: TBytes; out AChangedSlots: string;
  out ADiffBytes, AIllegalBytes: Integer);
var
  n, slot, off: Integer;
  s: string;
begin
  AChangedSlots := '';
  ADiffBytes := 0;
  AIllegalBytes := 0;
  if Length(AAfter) <> Length(ABefore) then
  begin
    AIllegalBytes := 1;
    Exit;
  end;
  n := Length(ABefore) div RECSIZE;
  for slot := 1 to n do
  begin
    s := '';
    for off := 0 to RECSIZE - 1 do
      if ABefore[(slot - 1) * RECSIZE + off] <> AAfter[(slot - 1) * RECSIZE + off] then
      begin
        Inc(ADiffBytes);
        if not (((off >= 16) and (off <= 17)) or ((off >= 34) and (off <= 39))) then
          Inc(AIllegalBytes);
        if s = '' then
          s := IntToStr(slot);
      end;
    if s <> '' then
      AChangedSlots := AChangedSlots + s + ' ';
  end;
  AChangedSlots := Trim(AChangedSlots);
end;

{ ───────────────────── 构造内存里的卡 ───────────────────── }

{ 原版决策用：Elapsed 是 §2.5 的 elapsed；DaysSinceRep 按 elapsed 处理 }
function MakeCard(ASlot, ATyp, AInterval, AElapsed, APrio: Integer): TSMAPCard;
begin
  Result := Default(TSMAPCard);
  Result.Slot := ASlot;
  Result.Typ := ATyp;
  Result.Interval := AInterval;
  Result.Elapsed := AElapsed;
  Result.DaysSinceRep := AElapsed;
  Result.LastRepDay := 1;
  Result.DueDay := 1 + AInterval;
  Result.FI := 10;
  Result.AF := 1.2;
  Result.RecentPostpones := 0;
  Result.QueuePos := ASlot;
  Result.PrioPercent := APrio;
  Result.S := 0;
  Result.D0 := AInterval;
  Result.DMin := AInterval;
  Result.DMax := AInterval;
  Result.DChosen := AInterval;
  Result.Skip := skNone;
end;

function QuietParams: TSMAutoPostponeParams;
begin
  Result := DefaultAutoPostponeParams;
  Result.UseIni := False;
  Result.Simulate := True;
  Result.Jitter := apjNone;
  Result.ItemDelay := 20;
  Result.TopicDelay := 50;
  Result.ItemMinInterval := 1;
  Result.TopicMinInterval := 6;
  Result.ItemMaxInterval := 50;
  Result.TopicMaxInterval := 100;
  Result.ItemPriority := 0;
  Result.TopicPriority := 0;
  Result.ItemSkipPostpone := 1000;
  Result.TopicSkipPostpone := 1000;
  Result.ItemSkipInterval := 100000;
  Result.TopicSkipInterval := 100000;
  Result.ItemSkipFI := 0;
  Result.TopicSkipAF := 0;
  Result.PriorityFlag := False;
end;

function BalanceCards(ACount, AD0, ADmax, APrio, ASInt: Integer): TSMAPCards;
var
  i: Integer;
begin
  SetLength(Result, ACount);
  for i := 0 to ACount - 1 do
  begin
    Result[i] := Default(TSMAPCard);
    Result[i].Slot := i + 1;
    Result[i].Typ := SMA_TYPE_TOPIC;
    Result[i].Interval := AD0;
    Result[i].D0 := AD0;
    Result[i].DMin := AD0;
    Result[i].DMax := ADmax;
    Result[i].DChosen := AD0;
    Result[i].PrioPercent := APrio;
    Result[i].S := ASInt;
    Result[i].Skip := skNone;
    Result[i].FI := 10;
    Result[i].AF := 1.2;
  end;
end;

function MaxOfArray(const A: TIntArray): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(A) do
    if A[i] > Result then
      Result := A[i];
end;

function SumDelta(const ACards: TSMAPCards): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(ACards) do
    Result := Result + (ACards[i].DChosen - ACards[i].D0);
end;

function FindDecision(const ADec: TSMAPDecisions; ASlot: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(ADec) do
    if ADec[i].Slot = ASlot then
      Exit(i);
end;

{ ══════════════════════ 1. TPostponeDataC / postpone.ini ══════════════════════ }

procedure TestPostponeData;
var
  D, D2: TPostponeDataC;
  rep, sec, msg: string;
  layoutOk: Boolean;
  C: TSMCollection;
  S: TSMPostponeSettings;
  okD, okS: Boolean;
  base: PtrUInt;
begin
  Head('1. smpostponedata: 67-byte TPostponeDataC + postpone.ini');
  Check('SizeOf(TPostponeDataC) = 67', SizeOf(TPostponeDataC) = SMPD_SIZE,
    IntToStr(SizeOf(TPostponeDataC)));
  layoutOk := PostponeDataLayoutOk(rep);
  Check('every documented field offset', layoutOk,
    IIfS(layoutOk, 'all 27 offsets match', rep));
  D := DefaultPostponeDataC;
  base := PtrUInt(@D);
  Check('ItemDelay at +0x10', PtrUInt(@D.ItemDelay) - base = $10,
    IntToStr(PtrUInt(@D.ItemDelay) - base));
  Check('TopicDelay at +0x12', PtrUInt(@D.TopicDelay) - base = $12,
    IntToStr(PtrUInt(@D.TopicDelay) - base));
  Check('ItemMaxInterval at +0x14', PtrUInt(@D.ItemMaxInterval) - base = $14,
    IntToStr(PtrUInt(@D.ItemMaxInterval) - base));
  Check('ItemPriorityDelay at +0x31', PtrUInt(@D.ItemPriorityDelay) - base = $31,
    IntToStr(PtrUInt(@D.ItemPriorityDelay) - base));
  Check('TopicPriorityDelay at +0x39', PtrUInt(@D.TopicPriorityDelay) - base = $39,
    IntToStr(PtrUInt(@D.TopicPriorityDelay) - base));
  Check('ItemModifyByFI at +0x41', PtrUInt(@D.ItemModifyByFI) - base = $41,
    IntToStr(PtrUInt(@D.ItemModifyByFI) - base));
  Check('TopicModifyByAF at +0x42', PtrUInt(@D.TopicModifyByAF) - base = $42,
    IntToStr(PtrUInt(@D.TopicModifyByAF) - base));

  CheckI('default Item delay = 20', D.ItemDelay, 20);
  CheckI('default Topic delay = 50', D.TopicDelay, 50);
  CheckI('default Item max interval = 50', D.ItemMaxInterval, 50);
  CheckI('default Topic max interval = 100', D.TopicMaxInterval, 100);
  CheckI('default Item min interval = 1', D.ItemMinInterval, 1);
  CheckI('default Topic min interval = 6', D.TopicMinInterval, 6);
  CheckI('default Item skip interval = 500', D.ItemSkipInterval, 500);
  CheckI('default Topic skip interval = 800', D.TopicSkipInterval, 800);
  CheckI('default Item skip FI = 6', D.ItemSkipFI, 6);
  CheckD('default Topic skip AF = 1.01', D.TopicSkipAF, 1.01, 1e-12);
  CheckI('default Item skip postpone = 50', D.ItemSkipPostpone, 50);
  CheckI('default Topic skip postpone = 100', D.TopicSkipPostpone, 100);
  CheckD('default Item priority = 6', D.ItemPriorityDelay, 6.0, 1e-12);
  CheckD('default Topic priority = 3', D.TopicPriorityDelay, 3.0, 1e-12);
  CheckI('default Priority limit = 50', D.PriorityLimit, 50);

  CheckD('clamp Item priority 200 -> 100', ClampItemPriorityDelay(200), 100, 1e-12);
  CheckD('clamp Item priority 0.001 -> 0.01', ClampItemPriorityDelay(0.001), 0.01, 1e-15);
  CheckD('clamp Topic priority 200 -> 100', ClampTopicPriorityDelay(200), 100, 1e-12);
  CheckD('clamp Topic priority 0.00001 -> 0.0001', ClampTopicPriorityDelay(0.00001),
    0.0001, 1e-16);

  if PrepareCopy and FileExists(IncludeTrailingPathDelimiter(Dst) + 'postpone.ini') then
  begin
    okD := LoadPostponeDataC(Dst, D2, sec, msg);
    Check('LoadPostponeDataC on the real postpone.ini', okD,
      IIfS(okD, sec, msg));
    Check('section name', sec = '#1: Last postpone', sec);
    C := TSMCollection.Create(Dst);
    try
      S := DefaultPostponeSettings;
      okS := ReadPostponeSettings(C, S, msg);
      Check('smpriority.ReadPostponeSettings on the same file', okS, msg);
      CheckI('ini Item delay matches smpriority', D2.ItemDelay, Round(S.ItemDelay));
      CheckI('ini Topic delay matches smpriority', D2.TopicDelay, Round(S.TopicDelay));
      CheckI('ini Item max matches smpriority', D2.ItemMaxInterval,
        Round(S.ItemMaxInterval));
      CheckI('ini Topic max matches smpriority', D2.TopicMaxInterval,
        Round(S.TopicMaxInterval));
      CheckI('ini Item min matches smpriority', D2.ItemMinInterval,
        Round(S.ItemMinInterval));
      CheckI('ini Topic min matches smpriority', D2.TopicMinInterval,
        Round(S.TopicMinInterval));
      CheckD('ini Topic skip AF matches smpriority', D2.TopicSkipAF,
        S.TopicSkipAF, 1e-9);
      CheckI('ini Item skip postpone matches smpriority', D2.ItemSkipPostpone,
        S.ItemSkipPostpone);
      CheckD('ini Item priority matches smpriority', D2.ItemPriorityDelay,
        S.ItemPriority, 1e-9);
      CheckD('ini Topic priority matches smpriority', D2.TopicPriorityDelay,
        S.TopicPriority, 1e-9);
      Check('ini Dilute matches smpriority', (D2.DelayAll <> 0) = S.Dilute,
        IntToStr(D2.DelayAll));
    finally
      C.Free;
    end;
  end
  else
    L('  (no postpone.ini supplied: ini cross-check skipped)');

  okD := LoadPostponeDataC(IncludeTrailingPathDelimiter(Dst) + 'info', D2, sec, msg);
  Check('missing postpone.ini -> False + defaults', (not okD) and (D2.ItemDelay = 20),
    msg);
end;

{ ══════════════════════ 2. 原版公式纯函数 ══════════════════════ }

procedure TestOriginalPrimitives;
var
  d0, raw: Integer;
  j, dd: Integer;
  bad: Boolean;
  dr: Double;
  seed: LongWord;
begin
  Head('2. original formula primitives (AUTOPOSTPONE_BALANCE.md §2.5)');
  CheckI('elapsed(9,1,1) = 8', OriginalElapsed(9, 1, 1), 8);
  CheckI('elapsed(9,1,6) = 8', OriginalElapsed(9, 1, 6), 8);
  CheckI('elapsed(9,5,3) = 4 (today-last wins)', OriginalElapsed(9, 5, 3), 4);
  CheckI('elapsed(9,8,6) = 6 (interval wins)', OriginalElapsed(9, 8, 6), 6);
  CheckI('elapsed(1,1,1) = 1', OriginalElapsed(1, 1, 1), 1);
  CheckI('elapsed(0,0,0) = 1 (zero -> 1)', OriginalElapsed(0, 0, 0), 1);

  CheckI('d0(elapsed 8, 50%) = 4', OriginalD0(8, 50), 4);
  CheckI('d0(elapsed 1, 50%) = 1', OriginalD0(1, 50), 1);
  CheckI('d0(elapsed 6, 50%) = 3', OriginalD0(6, 50), 3);
  CheckI('d0(elapsed 10, 20%) = 2', OriginalD0(10, 20), 2);
  CheckI('d0(elapsed 1, 100%) = 1', OriginalD0(1, 100), 1);
  CheckI('d0(elapsed 6, 100%) = 6', OriginalD0(6, 100), 6);

  raw := OriginalDeltaRaw(8, 50, 50, d0);
  CheckI('raw delta(elapsed 8, 50%, prio 50) d0', d0, 4);
  CheckI('raw delta(elapsed 8, 50%, prio 50) = 6', raw, 6);
  raw := OriginalDeltaRaw(8, 20, 50, d0);
  CheckI('raw delta(elapsed 8, 20%, prio 50) d0', d0, 2);
  CheckI('raw delta(elapsed 8, 20%, prio 50) = 3', raw, 3);
  raw := OriginalDeltaRaw(6, 50, 50, d0);
  CheckI('raw delta(elapsed 6, 50%, prio 50) = 4', raw, 4);
  raw := OriginalDeltaRaw(1, 50, 50, d0);
  CheckI('raw delta(elapsed 1, 50%, prio 50) = 1', raw, 1);
  raw := OriginalDeltaRaw(8, 50, 0, d0);
  CheckI('raw delta(prio 0) = 0', raw, 0);
  raw := OriginalDeltaRaw(8, 50, 100, d0);
  CheckI('raw delta(prio 100) = 2*d0', raw, 2 * d0);

  CheckI('clamp delta 3 in [6,100] -> 6', OriginalClampDelta(3, 6, 100), 6);
  CheckI('clamp delta 150 in [6,100] -> 100', OriginalClampDelta(150, 6, 100), 100);
  CheckI('clamp delta 50 in [10,40] -> 40', OriginalClampDelta(50, 10, 40), 40);
  CheckI('clamp delta 5 in [1,50] -> 5', OriginalClampDelta(5, 1, 50), 5);
  CheckI('clamp order: max first then min (50,100,6) -> 100',
    OriginalClampDelta(50, 100, 6), 100);

  CheckI('ReRun prio 0 -> min', OriginalReRunDelta(0, 1, 50), 1);
  CheckI('ReRun prio 100 -> max', OriginalReRunDelta(100, 1, 50), 50);
  CheckI('ReRun prio 40 -> 1+round(49*0.4) = 21',
    OriginalReRunDelta(40, 1, 50), 21);

  CheckI('jitter r1=0 -> no change', JitterDelta(6, 0, 0.2), 6);
  CheckI('jitter delta 20, +sign -> 21', JitterDelta(20, 0.4, 0.2), 21);
  CheckI('jitter delta 20, -sign -> 19', JitterDelta(20, 0.4, 0.8), 19);
  CheckI('jitter delta 6, extreme -sign -> 5', JitterDelta(6, 0.999, 0.9), 5);

  bad := False;
  dd := 1;
  while dd <= 256 do
  begin
    dr := 0;
    while dr < 1.0 do
    begin
      j := JitterDelta(dd, dr, 0.2);
      if (j < 1) or (Abs(j - dd) > MaxD(1.0, dd / 2.0) + 1) then
        bad := True;
      j := JitterDelta(dd, dr, 0.8);
      if (j < 1) or (Abs(j - dd) > MaxD(1.0, dd / 2.0) + 1) then
        bad := True;
      dr := dr + 0.1;
    end;
    dd := dd * 2;
  end;
  Check('jitter stays within 1..delta+delta/2 (sweep delta 1..256)', not bad, '');

  seed := 1;
  dr := DelphiRandomNext(seed);
  CheckD('Delphi LCG seed 1 first value', dr, 134775814 / 4294967296.0, 1e-12);
  Check('LCG advances the seed', seed <> 1, IntToStr(seed));
end;

{ ══════════════════════ 3. 原版单卡决策 + 跳过条件 ══════════════════════ }

procedure TestOriginalDecide;
var
  P: TSMAutoPostponeParams;
  dec: TSMAPDecision;
  card: TSMAPCard;
  skip: TSMAPSkip;
  reason: string;
begin
  Head('3. original decisions (report §5.4 samples) + skip conditions');
  P := QuietParams;
  P.Simulate := True;

  { §5.4 sample A: topic iv=1, elapsed=1, prio=50 -> d0=1, clamp 到 min 6, new 7 }
  card := MakeCard(2, SMA_TYPE_TOPIC, 1, 1, 50);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('sample A d0 = 1', dec.D0, 1);
  CheckI('sample A delta = 6 (topic min)', dec.DeltaDays, 6);
  CheckI('sample A new interval = 7 (Simulate, no jitter)', dec.NewInterval, 7);
  CheckI('sample A days-from-today = 6 (elapsed 1)', dec.DChosen, 6);

  { 同一张卡真推迟 + 抖动 −1 -> new 6（报告里的 1 -> 6） }
  OriginalDecide(card, P, True, 0.999, 0.9, dec);
  CheckI('sample A with jitter(-1) new = 6 [report measured 1 -> 6]',
    dec.NewInterval, 6);

  { §5.4 sample B: topic iv=6, elapsed=6, prio=50 -> d0=3, raw 4, clamp 6, new 12 }
  card := MakeCard(3, SMA_TYPE_TOPIC, 6, 6, 50);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('sample B d0 = 3', dec.D0, 3);
  CheckI('sample B clamped delta = 6', dec.DeltaDays, 6);
  CheckI('sample B new interval = 12 [report 12]', dec.NewInterval, 12);

  { 逾期 item：iv=3, elapsed=10, prio=80, delay 20 -> d0=2, delta 4, new 14 }
  card := MakeCard(4, SMA_TYPE_ITEM, 3, 10, 80);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('item d0 = 2', dec.D0, 2);
  CheckI('item delta = 4', dec.DeltaDays, 4);
  CheckI('item new interval = 14', dec.NewInterval, 14);
  CheckI('item days-from-today = 4', dec.DChosen, 4);

  { 报告 §3.1 实验 A：Topic min interval=5 时 6 -> 10（抖动 −1）}
  P.TopicMinInterval := 5;
  card := MakeCard(3, SMA_TYPE_TOPIC, 6, 6, 50);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('report A: min=5, topic 6d elapsed 6 -> delta 5 (Simulate new 11)',
    dec.DeltaDays, 5);
  CheckI('report A: min=5, new interval Simulate = 11', dec.NewInterval, 11);
  OriginalDecide(card, P, True, 0.999, 0.9, dec);
  CheckI('report A: min=5 + jitter(-1) -> new 10 [report measured 6 -> 10]',
    dec.NewInterval, 10);
  P := QuietParams;

  { 报告 §3.1 实验 B：逾期到 elapsed 10~12、delay 100% 时 1 -> 20~30 }
  P.TopicDelay := 100;
  card := MakeCard(2, SMA_TYPE_TOPIC, 1, 10, 50);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('report B: elapsed 10, delay 100% -> new 24 (in 20..30)',
    dec.NewInterval, 24);
  card := MakeCard(2, SMA_TYPE_TOPIC, 1, 12, 50);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('report B: elapsed 12, delay 100% -> new 29 (in 20..30)',
    dec.NewInterval, 29);
  P := QuietParams;

  { prio=0 -> raw 0 被 min 抬到 1 }
  card := MakeCard(5, SMA_TYPE_ITEM, 1, 4, 0);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('prio 0 delta = 1 (min)', dec.DeltaDays, 1);

  { delta > 200 只提示不夹 }
  P.DelayPercent := 100;
  P.ItemMaxInterval := 1000;
  card := MakeCard(6, SMA_TYPE_ITEM, 1, 300, 100);
  OriginalDecide(card, P, False, 0, 0, dec);
  Check('delta > 200 sets Over200 (no clamp)', dec.Over200 and (dec.DeltaDays > 200),
    Format('delta=%d', [dec.DeltaDays]));
  P := QuietParams;

  { ReRun 分支 }
  P.ReRun := True;
  card := MakeCard(7, SMA_TYPE_ITEM, 3, 8, 40);
  OriginalDecide(card, P, False, 0, 0, dec);
  CheckI('ReRun delta = 21 (1 + round(49*0.4))', dec.DeltaDays, 21);
  CheckI('ReRun new interval = 29', dec.NewInterval, 29);
  P := QuietParams;

  { ── 跳过条件 ── }
  card := MakeCard(1, SMA_TYPE_ITEM, 1, 2, 50);
  P.SkipItems := True;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('Skip items=1', (skip = skTypeOff) and (reason <> ''), reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_TOPIC, 1, 2, 50);
  P.SkipTopics := True;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('Skip topics=1', (skip = skTypeOff) and (reason <> ''), reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_ITEM, 1, 10, 50);
  P.ItemSkipInterval := 5;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('original: elapsed 10 >= item skip interval 5', skip = skSkipInterval, reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_ITEM, 1, 2, 50);
  card.FI := 5;
  P.ItemSkipFI := 6;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('FI 5 < 6', skip = skSkipFI, reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_TOPIC, 1, 2, 50);
  card.AF := 1.0;
  P.TopicSkipAF := 1.01;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('A-Factor 1.0 <= 1.01', skip = skSkipAF, reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_ITEM, 1, 2, 50);
  card.RecentPostpones := 50;
  P.ItemSkipPostpone := 50;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('recent postpones 50 >= 50', skip = skSkipPostpone, reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_ITEM, 1, 2, 5);
  P.ItemPriority := 6;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('priority 5% < item priority 6%', skip = skPriorityPercent, reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_ITEM, 1, 2, 50);
  card.QueuePos := 2;
  P.PriorityFlag := True;
  P.PriorityLimit := 2;
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('priority limit: queue position 2 in the top 2', skip = skPriorityLimit, reason);
  P := QuietParams;

  card := MakeCard(1, SMA_TYPE_ITEM, 1, 2, 50);
  reason := CardSkipReason(card, P, apmOriginal, skip);
  Check('eligible card has no skip reason', (skip = skNone) and (reason = ''), reason);

  card := MakeCard(1, SMA_TYPE_ITEM, 600, 10, 50);
  card.D0 := 600;
  P.ItemSkipInterval := 500;
  reason := CardSkipReason(card, P, apmFsrs, skip);
  Check('fsrs: d0 600 > item skip interval 500', skip = skSkipInterval, reason);
end;

{ ══════════════════════ 4. FSRS 纯函数 ══════════════════════ }

procedure TestFsrsPrimitives;
var
  W: TFSRSWeights;
  S, r, rmin, analytic: Double;
  iv, b, i: Integer;
  bad: Boolean;
begin
  Head('4. FSRS primitives (smfsrs: R(t,S) = (1+FACTOR*t/S)^DECAY)');
  W := DefaultWeights;
  CheckD('S(iv=1) = 1', FsrsCardStability(1, W), 1.0, 1e-9);
  CheckD('S(iv=6) = 6', FsrsCardStability(6, W), 6.0, 1e-9);
  CheckD('S(iv=10) = 10', FsrsCardStability(10, W), 10.0, 1e-9);
  CheckI('d0(iv=1) = 1', FsrsBaselineInterval(1, W), 1);
  CheckI('d0(iv=3) = 3', FsrsBaselineInterval(3, W), 3);
  CheckI('d0(iv=6) = 6', FsrsBaselineInterval(6, W), 6);
  CheckI('d0(iv=10) = 10', FsrsBaselineInterval(10, W), 10);

  S := FsrsCardStability(6, W);
  CheckD('R(6,6) = 0.9', FsrsRetrievabilityAt(S, 6, W), 0.9, 1e-9);
  CheckD('R(12,6) = 0.8459 (FSRS-6, R(2S))', FsrsRetrievabilityAt(S, 12, W),
    0.8459, 1e-3);
  CheckD('R(0,6) = 1', FsrsRetrievabilityAt(S, 0, W), 1.0, 1e-12);
  bad := False;
  r := 1.0;
  for i := 1 to 60 do
  begin
    if FsrsRetrievabilityAt(S, i, W) >= r then
      bad := True;
    r := FsrsRetrievabilityAt(S, i, W);
  end;
  Check('R(t,S) strictly decreasing in t', not bad, '');

  CheckD('analytic days for R=0.85 (S=6)', FsrsDaysForRetrievability(S, 0.85, W),
    11.44, 0.05);

  bad := False;
  for iv := 1 to 20 do
  begin
    S := FsrsCardStability(iv, W);
    rmin := 0.84;
    while rmin <= 0.88 + 1e-9 do
    begin
      b := FsrsMaxDaysForR(S, rmin, W);
      analytic := FsrsDaysForRetrievability(S, rmin, W);
      if b < 1 then
        bad := True
      else
      begin
        if Abs(b - Floor(analytic)) > 1 then
          bad := True;
        if FsrsRetrievabilityAt(S, b, W) < rmin - 1e-12 then
          bad := True;
        if (b < 36500) and (FsrsRetrievabilityAt(S, b + 1, W) >= rmin - 1e-12) then
          bad := True;
      end;
      rmin := rmin + 0.01;
    end;
  end;
  Check('binary dmaxR matches analytic inverse and is tight (iv 1..20, RMin .84.. .88)',
    not bad, '');
  CheckI('RMin 0.95: dmaxR(S=6) = 2 (below d0=6, so no postponement)',
    FsrsMaxDaysForR(6, 0.95, W), 2);
  CheckI('RMin 0.90: dmaxR(S=6) = 6 (= d0)', FsrsMaxDaysForR(6, 0.90, W), 6);
end;

{ ══════════════════════ 5. FSRS 调平 ══════════════════════ }

procedure TestFsrsBalance;
var
  cards: TSMAPCards;
  st: TSMAutoPostponeStats;
  P: TSMAutoPostponeParams;
  W: TFSRSWeights;
  i: Integer;
  sample3: Double;
  ok: Boolean;
  allOk: Boolean;
  s0, s1: Integer;
begin
  Head('5. FSRS balancing (synthetic loads)');
  W := DefaultWeights;
  P := QuietParams;
  P.RMin := 0.85;
  P.Gamma := 0.25;

  { 报告 §5.4 的 11 张 d0=6 / dmax=9 }
  cards := BalanceCards(11, 6, 9, 50, 6);
  InitAutoPostponeStats(st);
  ok := FsrsBalance(cards, P, W, st);
  Check('FsrsBalance(11 x d0=6) returns True', ok, '');
  Check('variance drops', st.VarAfter < st.VarBefore,
    Format('%.4f -> %.4f', [st.VarBefore, st.VarAfter]));
  Check('variance drops by > 50%', st.VarAfter < 0.5 * st.VarBefore,
    Format('%.4f -> %.4f', [st.VarBefore, st.VarAfter]));
  allOk := True;
  for i := 0 to High(cards) do
    if (cards[i].DChosen < 6) or (cards[i].DChosen > 9) then
      allOk := False;
  Check('every chosen day stays in [d0, dmax] = [6,9]', allOk, '');
  allOk := True;
  for i := 0 to High(cards) do
    if FsrsRetrievabilityAt(cards[i].S, cards[i].DChosen, W) < P.RMin - 1e-9 then
      allOk := False;
  Check('no card ends below RMin=0.85', allOk, '');
  Check('max R loss = 0.0302 (report reference 0.025, same order)',
    Abs(st.MaxRLoss - 0.0302) <= 0.001, Format('%.4f', [st.MaxRLoss]));
  Check('peak load after balancing <= 3', MaxOfArray(st.LoadAfter) <= 3,
    Format('peak %d, after = %s', [MaxOfArray(st.LoadAfter),
     LoadText(st.LoadAfter)]));
  CheckI('postponed count = 8 (3 stay at 6)', st.Postponed, 8);

  { 报告 §5.4 的基线方差 40.3：11 张全在 3 天窗口的第 1 天 }
  sample3 := (Sqr(11 - 11 / 3.0) + 2 * Sqr(0 - 11 / 3.0)) / 2;
  CheckD('report sample: sample variance of (11,0,0) = 40.33', sample3, 40.3333, 0.01);

  { 混合负载：4 张 d0=1/dmax=2 + 5 张 d0=10/dmax=15 }
  SetLength(cards, 9);
  for i := 0 to 8 do
  begin
    cards[i] := Default(TSMAPCard);
    cards[i].Slot := i + 1;
    cards[i].Typ := SMA_TYPE_TOPIC;
    cards[i].Skip := skNone;
    cards[i].PrioPercent := 50;
    if i < 4 then
    begin
      cards[i].D0 := 1;
      cards[i].DMin := 1;
      cards[i].DMax := 2;
      cards[i].S := 1.0;
    end
    else
    begin
      cards[i].D0 := 10;
      cards[i].DMin := 10;
      cards[i].DMax := 15;
      cards[i].S := 10.0;
    end;
    cards[i].DChosen := cards[i].D0;
  end;
  InitAutoPostponeStats(st);
  ok := FsrsBalance(cards, P, W, st);
  Check('FsrsBalance(mixed load) returns True', ok, '');
  Check('mixed load variance drops', st.VarAfter < st.VarBefore,
    Format('%.4f -> %.4f', [st.VarBefore, st.VarAfter]));
  allOk := True;
  for i := 0 to High(cards) do
    if (cards[i].DChosen < cards[i].D0) or (cards[i].DChosen > cards[i].DMax) then
      allOk := False;
  Check('mixed load: every d in [d0,dmax]', allOk, '');

  { 容量约束 C=2 }
  cards := BalanceCards(6, 1, 4, 50, 1);
  P.Capacity := 2;
  InitAutoPostponeStats(st);
  ok := FsrsBalance(cards, P, W, st);
  Check('FsrsBalance(capacity C=2) returns True', ok, '');
  Check('capacity C=2 respected: peak load <= 2', MaxOfArray(st.LoadAfter) <= 2,
    Format('peak %d, after = %s', [MaxOfArray(st.LoadAfter),
     LoadText(st.LoadAfter)]));
  P.Capacity := 0;

  { RMin 太高：没有可推空间 }
  cards := BalanceCards(11, 6, 6, 50, 6);
  for i := 0 to High(cards) do
    cards[i].RLimited := True;
  P.RMin := 0.95;
  InitAutoPostponeStats(st);
  ok := FsrsBalance(cards, P, W, st);
  Check('RMin 0.95: no card moves', ok and (st.Postponed = 0),
    Format('postponed %d', [st.Postponed]));
  CheckI('RMin 0.95: all 11 cards reported R-infeasible', st.RInfeasible, 11);
  P.RMin := 0.85;

  { 单卡 }
  cards := BalanceCards(1, 6, 9, 50, 6);
  InitAutoPostponeStats(st);
  ok := FsrsBalance(cards, P, W, st);
  Check('single card: nothing changes', ok and (st.Postponed = 0), '');
  CheckD('single card: variance unchanged', st.VarAfter, st.VarBefore, 1e-12);

  { gamma 越大推得越少 }
  P.Gamma := 0;
  cards := BalanceCards(11, 6, 20, 50, 6);
  InitAutoPostponeStats(st);
  FsrsBalance(cards, P, W, st);
  s0 := SumDelta(cards);
  P.Gamma := 50;
  cards := BalanceCards(11, 6, 20, 50, 6);
  InitAutoPostponeStats(st);
  FsrsBalance(cards, P, W, st);
  s1 := SumDelta(cards);
  Check('larger gamma postpones less', s1 < s0,
    Format('sum delta gamma0=%d gamma50=%d', [s0, s1]));
  P.Gamma := 0.25;

  { 全部卡被跳过 }
  cards := BalanceCards(5, 3, 6, 90, 3);
  for i := 0 to High(cards) do
  begin
    cards[i].Skip := skNotOutstanding;
    cards[i].SkipReason := 'test';
  end;
  InitAutoPostponeStats(st);
  ok := FsrsBalance(cards, P, W, st);
  Check('all cards skipped -> nothing postponed', ok and (st.Postponed = 0) and
    (st.Eligible = 0), Format('eligible %d', [st.Eligible]));
end;

{ ══════════════════════ 6. collection 级 ══════════════════════ }

procedure TestCollectionLevel;
var
  C: TSMCollection;
  P: TSMAutoPostponeParams;
  dec: TSMAPDecisions;
  st: TSMAutoPostponeStats;
  msg: string;
  ok: Boolean;
  day, slot, i, idx: Integer;
  srcName: string;
  snapA, snapB: TStringList;
  dataA, dataB: TBytes;
  changedSlots: string;
  diffBytes, illegalBytes: Integer;
  newIv: Integer;
  bad: Boolean;
  four: TBytes;
begin
  P := DefaultAutoPostponeParams;
  P.UseIni := True;
  P.Simulate := True;
  P.RMin := 0.85;
  P.Jitter := apjNone;

  if not PrepareCopy then
  begin
    Check('working copy prepared', False, 'copy failed');
    Exit;
  end;

  ok := ReadCollectionDayIndex(Dst, day, srcName);
  Check('ReadCollectionDayIndex finds the day', ok and (day = 9),
    Format('day=%d source=%s', [day, srcName]));
  Check('day source is collection.ini [Stats] Day', Pos('Stats', srcName) > 0, srcName);

  TestLastRepDaySemantics;
  Head('6. collection-level on the EXTEST copy');

  C := TSMCollection.Create(Dst);
  try
    { ── 原版模式 ── }
    ok := AutoPostponeAnalyze(C, apmOriginal, P, dec, st, msg);
    Check('original analyze returns True', ok, msg);
    CheckI('original: 10 live scheduled cards', Length(dec), 10);
    CheckI('original: 9 eligible', st.Eligible, 9);
    CheckI('original: 1 skipped (priority %)', st.SkippedPriorityPercent, 1);
    CheckI('original: 9 postponed', st.Postponed, 9);
    idx := FindDecision(dec, 2);
    Check('original slot 2 decision found', idx >= 0, '');
    if idx >= 0 then
    begin
      CheckI('original slot 2 elapsed = 8', dec[idx].Elapsed, 8);
      CheckI('original slot 2 new interval = 16', dec[idx].NewInterval, 16);
    end;
    idx := FindDecision(dec, 3);
    if idx >= 0 then
      CheckI('original slot 3 new interval = 15', dec[idx].NewInterval, 15);
    idx := FindDecision(dec, 7);
    if idx >= 0 then
      CheckI('original slot 7 new interval = 14 (topic min 6)', dec[idx].NewInterval, 14);
    idx := FindDecision(dec, 11);
    if idx >= 0 then
      CheckI('original slot 11 (item) new interval = 10', dec[idx].NewInterval, 10);
    idx := FindDecision(dec, 8);
    if idx >= 0 then
      Check('original slot 8 skipped (priority 0% < 6%)',
        (not dec[idx].Eligible) and (dec[idx].Skip = skPriorityPercent),
        dec[idx].Reason);
    Check('original: max R loss > 0.15 (no R guarantee)',
      st.MaxRLoss > 0.15, Format('%.4f', [st.MaxRLoss]));

    { ── FSRS RMin=0.85 ── }
    P.RMin := 0.85;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    Check('fsrs analyze (RMin .85) returns True', ok, msg);
    CheckI('fsrs RMin .85: 9 eligible', st.Eligible, 9);
    CheckI('fsrs RMin .85: 1 postponed', st.Postponed, 1);
    idx := FindDecision(dec, 9);
    if idx >= 0 then
    begin
      CheckI('fsrs RMin .85: slot 9 d0 = 4', dec[idx].D0, 4);
      CheckI('fsrs RMin .85: slot 9 moved to d = 5', dec[idx].DChosen, 5);
    end;
    Check('fsrs RMin .85: variance drops', st.VarAfter < st.VarBefore,
      Format('%.4f -> %.4f', [st.VarBefore, st.VarAfter]));
    Check('fsrs RMin .85: max R loss <= 0.05 (hard bound)',
      st.MaxRLoss <= 0.9 - 0.85 + 1e-9, Format('%.4f', [st.MaxRLoss]));

    { ── FSRS RMin=0.80（更松，展示机制）── }
    P.RMin := 0.80;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    Check('fsrs analyze (RMin .80) returns True', ok, msg);
    CheckI('fsrs RMin .80: 3 postponed', st.Postponed, 3);
    Check('fsrs RMin .80: variance drops by > 50%',
      st.VarAfter < 0.5 * st.VarBefore,
      Format('%.4f -> %.4f', [st.VarBefore, st.VarAfter]));
    Check('fsrs RMin .80: max R loss <= 0.10 and > 0.05',
      (st.MaxRLoss <= 0.10 + 1e-9) and (st.MaxRLoss > 0.05),
      Format('%.4f', [st.MaxRLoss]));
    P.RMin := 0.85;

    { ── Simulate 不写盘（两个模式）── }
    snapA := TreeSnapshotOf(Dst);
    try
      P.Simulate := True;
      AutoPostponeRun(C, apmOriginal, P, st, msg);
      AutoPostponeRun(C, apmFsrs, P, st, msg);
      snapB := TreeSnapshotOf(Dst);
      try
        Check('Simulate wrote nothing (original + fsrs, whole tree)',
          SnapshotDiff(snapA, snapB) = '', SnapshotDiff(snapA, snapB));
      finally
        snapB.Free;
      end;
    finally
      snapA.Free;
    end;

    { ── 真写 FSRS（RMin .80）── }
    PrepareCopy;
    C.Free;
    C := TSMCollection.Create(Dst);
    P.Simulate := False;
    P.RMin := 0.80;
    dataA := ReadData(Dst, 'info\ElementInfo.dat');
    snapA := TreeSnapshotOf(Dst);
    try
      ok := AutoPostponeRun(C, apmFsrs, P, st, msg);
      Check('fsrs real write returns True', ok, msg);
      Check('fsrs real write reported Wrote', st.Wrote, '');
      CheckI('fsrs real write changed 3 cards', st.ElementsChanged, 3);
      snapB := TreeSnapshotOf(Dst);
      try
        Check('fsrs write changed only info\ElementInfo.dat in the whole tree',
          SnapshotDiff(snapA, snapB) = 'changed [info\ElementInfo.dat]',
          SnapshotDiff(snapA, snapB));
      finally
        snapB.Free;
      end;
      Check('no .fsrsaptmp leftovers', not HasFileSuffix(Dst, '.fsrsaptmp'), '');
      Check('no .fsrsapbak leftovers', not HasFileSuffix(Dst, '.fsrsapbak'), '');
      dataB := ReadData(Dst, 'info\ElementInfo.dat');
      DiffElementInfo(dataA, dataB, changedSlots, diffBytes, illegalBytes);
      Check('fsrs write changed only +16..+17 and +34..+39',
        (illegalBytes = 0) and (diffBytes > 0),
        Format('%d byte(s), %d illegal, slots [%s]',
         [diffBytes, illegalBytes, changedSlots]));
      Check('fsrs write touched exactly slots 2, 5, 9', changedSlots = '2 5 9',
        changedSlots);
      bad := False;
      for i := 0 to High(dec) do
        if dec[i].Changed then
        begin
          newIv := dec[i].NewInterval;
          if WordAt(dataB, (dec[i].Slot - 1) * RECSIZE + 16) <> newIv then
            bad := True;
          if Abs(DecodeRealAt(dataB, (dec[i].Slot - 1) * RECSIZE + 34) - newIv) > 1e-6 then
            bad := True;
        end;
      Check('written +16 = decision NewInterval and +34 = same value', not bad, '');
      bad := False;
      for slot := 1 to Length(dataB) div RECSIZE do
      begin
        if (slot = 2) or (slot = 5) or (slot = 9) then
          Continue;
        for i := 0 to RECSIZE - 1 do
          if dataA[(slot - 1) * RECSIZE + i] <> dataB[(slot - 1) * RECSIZE + i] then
            bad := True;
      end;
      Check('all other records are byte-identical', not bad, '');
    finally
      snapA.Free;
    end;

    { ── 真写原版（无抖动，确定性）── }
    PrepareCopy;
    C.Free;
    C := TSMCollection.Create(Dst);
    P.Simulate := False;
    P.RMin := 0.85;
    P.Jitter := apjNone;
    dataA := ReadData(Dst, 'info\ElementInfo.dat');
    ok := AutoPostponeRun(C, apmOriginal, P, st, msg);
    Check('original real write returns True', ok, msg);
    CheckI('original real write changed 9 cards', st.ElementsChanged, 9);
    dataB := ReadData(Dst, 'info\ElementInfo.dat');
    DiffElementInfo(dataA, dataB, changedSlots, diffBytes, illegalBytes);
    Check('original write changed only +16..+17 and +34..+39',
      (illegalBytes = 0) and (diffBytes > 0),
      Format('%d byte(s), %d illegal', [diffBytes, illegalBytes]));
    CheckI('original write: slot 2 interval = 16 (elapsed 8 + delta 6)',
      WordAt(dataB, (2 - 1) * RECSIZE + 16), 16);
    Check('original write: slot 2 +34 = 16.0',
      Abs(DecodeRealAt(dataB, (2 - 1) * RECSIZE + 34) - 16.0) < 1e-6,
      FormatFloat('0.######', DecodeRealAt(dataB, (2 - 1) * RECSIZE + 34)));

    { ── RMin 太高：无解但不崩 ── }
    PrepareCopy;
    C.Free;
    C := TSMCollection.Create(Dst);
    P.Simulate := True;
    P.RMin := 0.95;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    Check('RMin 0.95 analyze returns True', ok, '');
    CheckI('RMin 0.95: nothing postponed', st.Postponed, 0);
    CheckI('RMin 0.95: 9 cards R-infeasible', st.RInfeasible, 9);
    Check('RMin 0.95 message mentions the R limit',
      Pos('RMin too high', msg) > 0, '');
    P.RMin := 0.85;

    { ── Priority limit ── }
    P.UseIni := False;
    P.PriorityFlag := True;
    P.PriorityLimit := 2;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    CheckI('PriorityLimit=2 skips 2 queue positions', st.SkippedPriorityLimit, 2);
    CheckI('PriorityLimit=2 leaves 8 eligible', st.Eligible, 8);
    P.PriorityFlag := False;

    { ── Skip items / topics / interval ── }
    P.SkipItems := True;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    CheckI('Skip items: 3 items skipped', st.SkippedTypeOff, 3);
    CheckI('Skip items: 7 eligible (all topics)', st.Eligible, 7);
    P.SkipItems := False;
    P.SkipTopics := True;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    CheckI('Skip topics: 7 topics skipped', st.SkippedTypeOff, 7);
    P.SkipTopics := False;
    P.ItemSkipInterval := 2;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    CheckI('fsrs ItemSkipInterval=2 skips the two d0=3 items',
      st.SkippedSkipInterval, 2);
    P.ItemSkipInterval := 500;

    { ── TodayDay 覆盖 ── }
    P.TodayDay := 100;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    CheckI('TodayDay=100 is used', st.TodayDay, 100);
    idx := FindDecision(dec, 9);
    if idx >= 0 then
    begin
      CheckI('TodayDay=100: slot 9 elapsed = 99', dec[idx].Elapsed, 99);
      CheckI('TodayDay=100: slot 9 new interval = 104',
        dec[idx].NewInterval, 104);
    end;

    { ── Dilute（最后做：会改 Outstanding.sub）── }
    P.TodayDay := 0;
    P.UseIni := False;
    P.Dilute := False;
    SetLength(four, 4);
    four[0] := 2;
    four[1] := 0;
    four[2] := 0;
    four[3] := 0;
    WriteData(Dst, 'info\Outstanding.sub', four);
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    CheckI('Dilute=0 + Outstanding=[2]: only 1 eligible', st.Eligible, 1);
    CheckI('Dilute=0: 9 skipped as not outstanding', st.SkippedNotOutstanding, 9);
    P.Dilute := True;
    ok := AutoPostponeAnalyze(C, apmFsrs, P, dec, st, msg);
    CheckI('Dilute=1: 9 eligible again', st.Eligible, 9);
  finally
    C.Free;
  end;
end;

{ ══════════════════════ 7. smpriority 回归护栏 ══════════════════════ }

procedure TestSmPriorityStillWorks;
var
  C: TSMCollection;
  ok: Boolean;
  affected: Integer;
  msg: string;
  dataA, dataB: TBytes;
  changedSlots: string;
  diffBytes, illegalBytes: Integer;
begin
  Head('7. regression guard: smpriority.AutoPostpone unchanged');
  if not PrepareCopy then
  begin
    Check('working copy prepared', False, 'copy failed');
    Exit;
  end;
  C := TSMCollection.Create(Dst);
  try
    dataA := ReadData(Dst, 'info\ElementInfo.dat');
    ok := smpriority.AutoPostpone(C, affected, msg, True);
    Check('smpriority.AutoPostpone still returns True', ok, msg);
    Check('smpriority.AutoPostpone still postpones elements', affected > 0,
      IntToStr(affected));
    dataB := ReadData(Dst, 'info\ElementInfo.dat');
    DiffElementInfo(dataA, dataB, changedSlots, diffBytes, illegalBytes);
    Check('smpriority still writes only +16..+17 and +34..+39',
      (illegalBytes = 0) and (diffBytes > 0),
      Format('%d byte(s), %d illegal', [diffBytes, illegalBytes]));
  finally
    C.Free;
  end;
end;

{ ══════════════════════ 驱动 ══════════════════════ }

var
  logPath: string;
begin
  Log := TStringList.Create;
  try
    Src := Opt('src', '');
    Dst := Opt('dst', '');
    IniPath := Opt('ini', '');
    logPath := Opt('log', '');
    if (Src = '') or (Dst = '') then
    begin
      Log.Add('usage: testautopostpone --src=<pristine collection> ' +
        '--dst=<working copy> [--ini=<postpone.ini>] [--log=<file>] [--keep]');
      WriteLn(Log.Text);
      Halt(2);
    end;
    Src := ExcludeTrailingPathDelimiter(Src);
    Dst := ExcludeTrailingPathDelimiter(Dst);
    if SameFileName(Src, Dst) then
    begin
      Log.Add('refusing to run: --src and --dst are the same directory');
      WriteLn(Log.Text);
      Halt(2);
    end;

    TestPostponeData;
    TestOriginalPrimitives;
    TestOriginalDecide;
    TestFsrsPrimitives;
    TestFsrsBalance;
    TestCollectionLevel;
    TestSmPriorityStillWorks;

    Log.Add('');
    if Failures = 0 then
      Log.Add(Format('RESULT: ALL PASS (%d checks)', [Checks]))
    else
      Log.Add(Format('RESULT: %d of %d check(s) FAILED', [Failures, Checks]));
    if logPath <> '' then
      Log.SaveToFile(logPath);
    try
      WriteLn(Log.Text);
    except
    end;
    if not HasOpt('keep') then
      WipeDir(Dst);
    if Failures = 0 then
      Halt(0)
    else
      Halt(1);
  finally
    Log.Free;
  end;
end.
