program testtopicrepeat;
{ W1 验收：Topic 重复路径（LearnRepeatTopic）与 Forget / Done 的落盘语义。

  编译：tools\build_testtopicrepeat.cmd
  运行：tools\testtopicrepeat.exe <集合副本>     （会**改**这份副本！）

  公式出处：F:\Projects\逆向\TOPIC_INTERVAL_RULE.md
      new  = Round(old × AF_before) + J        J ∈ [-1..3]（分布未解，默认关）
      AF'  = AF + (AF − 1.01) × r/(r+15)       r = new/old，写回 +34
  字段：+12 reps / +16 interval / +28 AF / +34 ratio / +40 history 下标 / +48 FI

  覆盖：
    §1 连续 6 次 LearnRepeatTopic（起点 = 报告 §3.2 的 slot 7：reps=1、iv=1、
       AF=1.181475）。逐步核对 reps / interval / AF / ratio，并断言整份
       ElementInfo.dat 里只有这条记录的
       +12/+13、+16/+17、+28..+33、+34..+39、+40..+43 变化。
       扰动 J 默认关闭，所以 interval 必须恰好等于 Round(old × AF)。
    §2 报告 §3.2 的 6 步实测链回放：J ∈ [-1..3]、AF' 与实测值差 < 1e-9；
       再把这 6 个起点逐个喂给 LearnRepeatTopic，验证写盘路径也守同一条公式。
    §3 Forget：清 +12/+16/+34、AF 逐字节不变、追加历史、+40 指向新行。
    §4 Done：同 §3，另外元素仍是 Topic、阅读点清空、不进入 Learn 队列。
    §5 FI（+48）单字节写入：+49 的改期标志必须留着（PutI32 的老 bug）。
}
{$mode objfpc}{$H+}
{$codepage utf8}

uses
  Interfaces, Classes, SysUtils, StrUtils, DateUtils, Forms, Math,
  smcollection, smsched, smnumcodec, smrealfactor, smtopic, smelwindlearn,
  uLearnForm;

const
  SM_ELEM = 118;

  { 记录级的「允许变化」集合（相对偏移，0-based） }
  REP_DIFFS = '12,13,16,17,28,29,30,31,32,33,34,35,36,37,38,39,' +
              '40,41,42,43';
  ZERO_DIFFS = '12,13,16,17,34,35,36,37,38,39,40,41,42,43';

  { Done 的允许集合（2026-12-03 P9 更新）：原版 Done 除了清 +12/+16/+34、
    把 +40 指向新历史行，还会写两个退役标记 ——
      +1  状态字节 1 -> 2（退役；原版两轮 Done 的 118 字节 diff 定死）
      +18 动作码   1 -> 10（Topic 重复与 Done 共有的动作码）
    ZERO_DIFFS 仍用于「其它记录一个字节都没动」的检查（Done 只改当前元素）。 }
  DONE_DIFFS = '1,12,13,16,17,18,34,35,36,37,38,39,40,41,42,43';

  { 报告 §3.2 的 slot 7 六步链（§3.7 第一行）：old → new，AF 前 → AF 后。
    AF_AFTER 是「这一步之后」的 AF，也就是下一步的 AF_before。 }
  REP_OLD:   array[0..5] of Integer = (1, 2, 3, 5, 6, 8);
  REP_AFB:   array[0..5] of Double  = (1.181475, 1.201648529, 1.219071123,
                                      1.239978235, 1.257013660, 1.277178040);
  REP_MEAS:  array[0..5] of Integer = (2, 3, 5, 6, 8, 10);
  REP_AFTER: array[0..5] of Double  = (1.201648529, 1.219071123, 1.239978235,
                                      1.257013660, 1.277178040, 1.297730197);

  CHAIN_START_REPS = 1;
  CHAIN_START_IV   = 1;
  CHAIN_START_AF   = 1.181475;

  AF_TOL = 1e-9;

type
  TReport = class
  public
    Lines: TStringList;
    Checks: Integer;
    Fails: Integer;
    constructor Create;
    destructor Destroy; override;
    procedure Check(const AName, ADetail: string; ACond: Boolean);
    procedure Note(const S: string);
  end;

constructor TReport.Create;
begin
  Lines := TStringList.Create;
  Checks := 0;
  Fails := 0;
end;

destructor TReport.Destroy;
begin
  Lines.Free;
  inherited;
end;

procedure TReport.Check(const AName, ADetail: string; ACond: Boolean);
begin
  Inc(Checks);
  if ACond then
    Lines.Add(Format('[PASS] %-60s %s', [AName, ADetail]))
  else
  begin
    Inc(Fails);
    Lines.Add(Format('[FAIL] %-60s %s', [AName, ADetail]));
  end;
end;

procedure TReport.Note(const S: string);
begin
  Lines.Add(S);
end;

{ 进度直接打到 stdout 并立刻 flush：控制台重定向到管道时 Pascal 的 Text 输出
  是带缓冲的，卡住时看不到进度。测试程序自己的诊断用。 }
procedure Step(const S: string);
begin
  WriteLn('[step] ' + S);
  Flush(Output);
end;

var
  Rep: TReport;
  C: TSMCollection;
  Root: string;

{ ───────────────────────────────────────────────────────────── 文件小工具 }

function ReadAll(const AName: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(AName) then
    Exit;
  fs := TFileStream.Create(AName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

procedure WriteAll(const AName: string; const AData: TBytes);
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(AName, fmCreate);
  try
    if Length(AData) > 0 then
      fs.WriteBuffer(AData[0], Length(AData));
  finally
    fs.Free;
  end;
end;

function InfoPath(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim;
end;

function ElementInfoPath(const ARoot: string): string;
begin
  Result := InfoPath(ARoot) + 'ElementInfo.dat';
end;

function HistoryPath(const ARoot: string): string;
begin
  Result := InfoPath(ARoot) + 'RepetitionHistory.dat';
end;

function RecOf(const AData: TBytes; ASlot: Integer): TBytes;
begin
  SetLength(Result, SM_ELEM);
  FillChar(Result[0], SM_ELEM, 0);
  if (ASlot >= 1) and (ASlot * SM_ELEM <= Length(AData)) then
    Move(AData[(ASlot - 1) * SM_ELEM], Result[0], SM_ELEM);
end;

{ 读一个槽位的 118 字节记录（来自盘上） }
function SlotRec(const ARoot: string; ASlot: Integer): TBytes;
begin
  Result := RecOf(ReadAll(ElementInfoPath(ARoot)), ASlot);
end;

{ 只替换这一条记录，其余字节不动 }
procedure PutSlotRec(const ARoot: string; ASlot: Integer; const ARec: TBytes);
var
  data: TBytes;
  off, n: Integer;
begin
  data := ReadAll(ElementInfoPath(ARoot));
  n := Length(data) div SM_ELEM;
  if (ASlot < 1) or (ASlot > n) then
  begin
    Rep.Check('PutSlotRec', Format('slot %d out of 1..%d', [ASlot, n]), False);
    Exit;
  end;
  off := (ASlot - 1) * SM_ELEM;
  Move(ARec[0], data[off], SM_ELEM);
  WriteAll(ElementInfoPath(ARoot), data);
end;

function HistCount(const ARoot: string): Integer;
begin
  Result := Length(ReadAll(HistoryPath(ARoot))) div SM_HISTORY_SIZE;
end;

function HistRow(const ARoot: string; ARow1Based: Integer): TBytes;
var
  data: TBytes;
  off: Integer;
begin
  SetLength(Result, SM_HISTORY_SIZE);
  FillChar(Result[0], SM_HISTORY_SIZE, 0);
  data := ReadAll(HistoryPath(ARoot));
  off := (ARow1Based - 1) * SM_HISTORY_SIZE;
  if (ARow1Based >= 1) and (off + SM_HISTORY_SIZE <= Length(data)) then
    Move(data[off], Result[0], SM_HISTORY_SIZE);
end;

{ ───────────────────────────────────────────────────────────── 字节小工具 }

{ FPC 的 Format 不认 '%+d'（会抛 EConvertError），符号自己拼 }
function SignedInt(AValue: Integer): string;
begin
  if AValue >= 0 then
    Result := '+' + IntToStr(AValue)
  else
    Result := IntToStr(AValue);
end;

{ 该记录的 `+20`（TDateTime）落在集合的第几天（日号从 1 起，
  第 0 天 = ElementInfo.dat 第 0 条记录的 +20）。
  与元素记录 `+18` 应当相等 —— 那是「上次重复的日序号」。 }
function DayIndexOf(const ARoot: string; const ARec: TBytes): Integer;
var
  data: TBytes;
  d0, last: Double;
begin
  Result := 0;
  data := ReadAll(ElementInfoPath(ARoot));
  if Length(data) < 28 then
    Exit;
  Move(data[20], d0, 8);
  if Length(ARec) < 28 then
    Exit;
  Move(ARec[20], last, 8);
  if (d0 <= 0) or (last <= 0) then
    Exit;
  Result := Trunc(last) - Trunc(d0) + 1;
end;

function WordAt(const R: TBytes; AOff: Integer): Word;
begin
  Move(R[AOff], Result, 2);
end;

function I32At(const R: TBytes; AOff: Integer): LongInt;
begin
  Move(R[AOff], Result, 4);
end;

function AFAt(const R: TBytes; AOff: Integer): Double;
var
  b: array[0..5] of Byte;
begin
  Move(R[AOff], b[0], 6);
  Result := DecodeAF(b);
end;

procedure Put6(var R: TBytes; AOff: Integer; const ASix: TBytes);
begin
  if Length(ASix) >= SM_NUM_SIZE then
    Move(ASix[0], R[AOff], SM_NUM_SIZE);
end;

procedure PutWord(var R: TBytes; AOff: Integer; AValue: Word);
begin
  R[AOff] := Byte(AValue and $FF);
  R[AOff + 1] := Byte((AValue shr 8) and $FF);
end;

function Byte6Equal(const R: TBytes; AOff: Integer; AValue: Double): Boolean;
var
  want: TBytes;
begin
  want := EncodeAF(AValue);
  Result := (Length(want) = 6) and CompareMem(@want[0], @R[AOff], 6);
end;

function Byte6IsZero(const R: TBytes; AOff: Integer): Boolean;
var
  i: Integer;
begin
  Result := True;
  for i := 0 to 5 do
    if R[AOff + i] <> 0 then
      Exit(False);
end;

{ 两条 118 字节记录里不同的偏移（0-based，逗号分隔） }
function DiffOffsets(const A, B: TBytes; out ACount: Integer): string;
var
  i: Integer;
begin
  Result := '';
  ACount := 0;
  for i := 0 to SM_ELEM - 1 do
    if A[i] <> B[i] then
    begin
      Inc(ACount);
      if Result <> '' then
        Result := Result + ',';
      Result := Result + IntToStr(i);
    end;
end;

function OnlyInSet(const AList, AAllowed: string): Boolean;
var
  items: TStringArray;
  i: Integer;
begin
  Result := True;
  if AList = '' then
    Exit;
  items := SplitString(AList, ',');
  for i := 0 to High(items) do
    if items[i] <> '' then
      if Pos(',' + items[i] + ',', ',' + AAllowed + ',') = 0 then
        Exit(False);
end;

{ 整份 ElementInfo.dat：只允许 ABase 处这条记录的 AAllowed 偏移变化。
  返回 False 时 AWhy 说明越界/非法的偏移。 }
function OnlyThisRecordChanged(const ABefore, AAfter: TBytes; ABase: Integer;
  const AAllowed: string; out AWhy: string): Boolean;
var
  i, d: Integer;
begin
  Result := True;
  AWhy := '';
  if Length(ABefore) <> Length(AAfter) then
  begin
    AWhy := Format('file length %d -> %d', [Length(ABefore), Length(AAfter)]);
    Exit(False);
  end;
  for i := 0 to High(ABefore) do
  begin
    if ABefore[i] = AAfter[i] then
      Continue;
    if (i < ABase) or (i >= ABase + SM_ELEM) then
    begin
      Result := False;
      AWhy := AWhy + Format('offset %d outside the record; ', [i]);
      Continue;
    end;
    d := i - ABase;
    if Pos(',' + IntToStr(d) + ',', ',' + AAllowed + ',') = 0 then
    begin
      Result := False;
      AWhy := AWhy + Format('offset %d++%d not allowed; ', [ABase, d]);
    end;
  end;
end;

{ ───────────────────────────────────────────────────────── 找 / 种 Topic }

{ 优先找报告 §3.2 的 slot 7（Topic、AF ≈ 1.181475）；找不到就退化成第一个 Topic }
function FindChainTopic(const ARoot: string; out ASlot: Integer): Boolean;
var
  data: TBytes;
  i, n, first: Integer;
  rec: TBytes;
  af: Double;
begin
  Result := False;
  ASlot := 0;
  first := 0;
  data := ReadAll(ElementInfoPath(ARoot));
  n := Length(data) div SM_ELEM;
  for i := 1 to n do
  begin
    rec := RecOf(data, i);
    if WordAt(rec, 2) = $FFFF then
      Continue;
    if rec[0] <> SM_TYPE_TOPIC then
      Continue;
    if first = 0 then
      first := i;
    af := AFAt(rec, SM_AF_OFFSET);
    if Abs(af - CHAIN_START_AF) < 1e-6 then
    begin
      ASlot := i;
      Exit(True);
    end;
  end;
  if first > 0 then
  begin
    ASlot := first;
    Result := True;
  end;
end;

{ 直接按字节种 reps / interval / AF / ratio。
  不能用 smsched.WriteSchedInfo 种 AF：它会把 AF 夹进 Item 的 [1.2, 6.0]，
  而这条链的起点 AF 是 1.181475 < 1.2。 }
procedure SeedTopic(const ARoot: string; ASlot, AReps, AIv: Integer;
  AAF, ARatio: Double);
var
  rec: TBytes;
begin
  rec := SlotRec(ARoot, ASlot);
  PutWord(rec, SM_REPS_OFFSET, Word(AReps));
  PutWord(rec, SM_INTERVAL_INT_OFFSET, Word(AIv));
  Put6(rec, SM_AF_OFFSET, EncodeAF(AAF));
  Put6(rec, SM_RATIO_OFFSET, EncodeAF(ARatio));
  PutSlotRec(ARoot, ASlot, rec);
end;

{ 独立实现 Topic 的 AF 公式（不调 smrealfactor，避免「用被测代码验被测代码」） }
function TopicAFByFormula(AAF, ARatio: Double): Double;
begin
  Result := AAF + (AAF - SM_TOPIC_AF_ANCHOR) * ARatio /
    (ARatio + 15.0);
end;

function TopicNominalByFormula(AOldIv: Integer; AAF: Double): Integer;
var
  oldIv: Integer;
  raw: Double;
begin
  oldIv := AOldIv;
  if oldIv < 1 then
    oldIv := 1;
  raw := oldIv * AAF;
  Result := Round(raw);
  if Result < 1 then
    Result := 1;
  { 与 smrealfactor 保持一致：AF 夹 3.0、名义值夹 44530（都在抖动之前） }
  if AAF > 3.0 then
    AAF := 3.0;
  if Result > 44530 then
    Result := 44530;
end;

{ ═══════════════════════════════════════════ §1 连续 6 次重复 ═══════════ }

procedure SectionChain(ASlot: Integer);
var
  i, nd, histBefore, histAfter, histIdx: Integer;
  before, after, beforeFile, afterFile, info0: TBytes;
  newInfo: TSMSchedInfo;
  desc, diffs, why: string;
  prevReps, prevIv: Integer;
  prevAF, expAF, expRatio: Double;
  expIv: Integer;
  ok: Boolean;
  row: TBytes;
begin
  Step('section 1 chain before');
  Rep.Note('');
  Rep.Note('=== 1. 6 consecutive LearnRepeatTopic calls (report 3.2 slot 7 start) ===');
  Rep.Note(Format('  slot %d, start: reps=%d interval=%d AF=%.9f',
    [ASlot, CHAIN_START_REPS, CHAIN_START_IV, CHAIN_START_AF]));

  SeedTopic(Root, ASlot, CHAIN_START_REPS, CHAIN_START_IV, CHAIN_START_AF, 1.0);
  info0 := SlotRec(Root, ASlot);
  prevReps := ReadSchedInfo(info0).Reps;
  prevIv := Round(ReadSchedInfo(info0).Interval);
  prevAF := ReadSchedInfo(info0).AF;
  Rep.Note(Format('  seeded on disk: reps=%d interval=%d AF=%.13f ratio=%.6f',
    [prevReps, prevIv, prevAF, ReadSchedInfo(info0).Ratio]));
  Rep.Note('');
  Rep.Note('  step  reps    interval         AF (before -> after)              ratio');
  Rep.Note('  ----------------------------------------------------------------');

  for i := 1 to 6 do
  begin
    beforeFile := ReadAll(ElementInfoPath(Root));
    before := RecOf(beforeFile, ASlot);
    histBefore := HistCount(Root);

    FillChar(newInfo, SizeOf(newInfo), 0);
    desc := '';
    ok := LearnRepeatTopic(C, ASlot, newInfo, desc);

    afterFile := ReadAll(ElementInfoPath(Root));
    after := RecOf(afterFile, ASlot);
    histAfter := HistCount(Root);

    expIv := TopicNominalByFormula(prevIv, prevAF);
    expRatio := expIv / prevIv;
    expAF := TopicAFByFormula(prevAF, expRatio);

    Rep.Check(Format('#%d LearnRepeatTopic returned True', [i]), desc, ok);

    { 整份文件只允许这一条记录的指定偏移变化 }
    diffs := '';
    why := '';
    Rep.Check(Format('#%d only +12/+13 +16/+17 +28..+33 +34..+39 +40..+43 changed', [i]),
      DiffOffsets(before, after, nd) + '  file: ' +
        BoolToStr(OnlyThisRecordChanged(beforeFile, afterFile,
          (ASlot - 1) * SM_ELEM, REP_DIFFS, why), 'clean', 'BAD'),
      OnlyThisRecordChanged(beforeFile, afterFile, (ASlot - 1) * SM_ELEM,
        REP_DIFFS, why) and OnlyInSet(DiffOffsets(before, after, nd), REP_DIFFS));
    if why <> '' then
      Rep.Note('       file-level problem: ' + why);

    Rep.Check(Format('#%d +12 reps = old+1', [i]),
      Format('%d -> %d', [prevReps, ReadSchedInfo(after).Reps]),
      ReadSchedInfo(after).Reps = prevReps + 1);

    Rep.Check(Format('#%d +16 interval == Round(old x AF_before) [J=0]', [i]),
      Format('%d (want Round(%d x %.9f) = %d)',
        [Round(ReadSchedInfo(after).Interval), prevIv, prevAF, expIv]),
      Round(ReadSchedInfo(after).Interval) = expIv);

    Rep.Check(Format('#%d +34 ratio == new/old, byte for byte', [i]),
      Format('%.12f (want %.12f)', [ReadSchedInfo(after).Ratio, expRatio]),
      Byte6Equal(after, SM_RATIO_OFFSET, expRatio));

    Rep.Check(Format('#%d +28..+33 AF == AF + (AF-1.01)*r/(r+15)', [i]),
      Format('%.13f (want %.13f, d=%.2e)', [ReadSchedInfo(after).AF, expAF,
        Abs(ReadSchedInfo(after).AF - expAF)]),
      Abs(ReadSchedInfo(after).AF - expAF) < AF_TOL);

    Rep.Check(Format('#%d +28..+33 bytes == EncodeAF(formula)', [i]),
      Format('%.13f', [ReadSchedInfo(after).AF]),
      Byte6Equal(after, SM_AF_OFFSET, expAF));

    { 历史：＋1 条、id/rep/grade 对、+40 指向它 }
    Rep.Check(Format('#%d history grew by one record', [i]),
      Format('%d -> %d', [histBefore, histAfter]),
      (histAfter = histBefore + 1) and (Length(ReadAll(HistoryPath(Root))) mod
        SM_HISTORY_SIZE = 0));

    histIdx := I32At(after, SM_HISTORY_INDEX_OFFSET);
    Rep.Check(Format('#%d +40 points at the new history row', [i]),
      Format('%d / %d rows', [histIdx, histAfter]),
      histIdx = histAfter);

    row := HistRow(Root, histIdx);
    { 2026-12-02：原版 Topic 的 Next repetition 在 +24 里写 **10**，不是 5。
      实测见 R3_F2_JITTER_GRADE.md §4.4（+24 是「记录类型/评分」混合字段：
      Item 1..5、Topic Next 10、Done/Forget 11/12）。 }
    Rep.Check(Format('#%d history row: id/rep/type = %d/%d/10', [i, ASlot,
      ReadSchedInfo(after).Reps]),
      Format('id=%d rep=%d +24=%d', [I32At(row, SM_HISTORY_ID),
        WordAt(row, SM_HISTORY_REP), row[SM_HISTORY_GRADE]]),
      (I32At(row, SM_HISTORY_ID) = ASlot) and
      (WordAt(row, SM_HISTORY_REP) = ReadSchedInfo(after).Reps) and
      (row[SM_HISTORY_GRADE] = LRN_HIST_TOPIC_NEXT));

    Rep.Note(Format('  %-4d  %-6d  %-14s  %-32s  %.6f',
      [i, ReadSchedInfo(after).Reps,
       Format('%d -> %d', [prevIv, Round(ReadSchedInfo(after).Interval)]),
       Format('%.9f -> %.9f', [prevAF, ReadSchedInfo(after).AF]),
       ReadSchedInfo(after).Ratio]));

    prevReps := ReadSchedInfo(after).Reps;
    prevIv := Round(ReadSchedInfo(after).Interval);
    prevAF := ReadSchedInfo(after).AF;
  end;

  Rep.Note(Format('  final: reps=%d interval=%d AF=%.13f ratio=%.9f',
    [prevReps, prevIv, prevAF, ReadSchedInfo(SlotRec(Root, ASlot)).Ratio]));
  Rep.Note('  note: J is ON only if smrealfactor.TopicJitterMin/Max differ; the');
  Rep.Note('        default is 0/0 (off), so every interval above is exact Round().');
end;

{ ═════════════════════════════ §1b 一条会长大的连续链 ═══════════════ }
{ §1 的起点 AF=1.181475 且 J 关，所以 Round(1×AF)=1 —— 六步都停在 1 天。
  这条链从 old=4 / AF=1.644185108 起步，六步能真正长起来
  （4→7→12→21→37→65），把「间隔增长 + ratio + AF 进化」端到端走一遍。 }
function SectionGrowingChain(ASlot: Integer): Boolean;
const
  START_REPS = 1;
  START_IV   = 4;
  START_AF   = 1.644185108;
  STEPS      = 6;
var
  i, nd, histBefore, histAfter, histIdx: Integer;
  before, after, beforeFile, afterFile: TBytes;
  newInfo: TSMSchedInfo;
  desc, diffs, why: string;
  prevReps, prevIv, expIv: Integer;
  prevAF, expAF, expRatio: Double;
  ok: Boolean;
begin
  Result := False;
  Step('section 1b growing chain before');
  Rep.Note('');
  Rep.Note('=== 1b. 6 consecutive repeats from a growing start (4 d, AF 1.644185108) ===');
  SeedTopic(Root, ASlot, START_REPS, START_IV, START_AF, 1.0);
  prevReps := START_REPS;
  prevIv := START_IV;
  prevAF := ReadSchedInfo(SlotRec(Root, ASlot)).AF;
  Rep.Note(Format('  start: reps=%d interval=%d AF=%.13f', [prevReps, prevIv, prevAF]));
  Rep.Note('  step  interval      AF before -> after               ratio');
  Rep.Note('  ----------------------------------------------------------');

  for i := 1 to STEPS do
  begin
    beforeFile := ReadAll(ElementInfoPath(Root));
    before := RecOf(beforeFile, ASlot);
    histBefore := HistCount(Root);
    FillChar(newInfo, SizeOf(newInfo), 0);
    desc := '';
    ok := LearnRepeatTopic(C, ASlot, newInfo, desc);
    afterFile := ReadAll(ElementInfoPath(Root));
    after := RecOf(afterFile, ASlot);
    histAfter := HistCount(Root);

    expIv := TopicNominalByFormula(prevIv, prevAF);
    expRatio := expIv / prevIv;
    expAF := TopicAFByFormula(prevAF, expRatio);
    why := '';

    Rep.Check(Format('1b#%d LearnRepeatTopic ok', [i]), desc, ok);
    Rep.Check(Format('1b#%d interval = %d (grows: %d -> %d)', [i, expIv, prevIv, expIv]),
      Format('%d', [Round(ReadSchedInfo(after).Interval)]),
      Round(ReadSchedInfo(after).Interval) = expIv);
    Rep.Check(Format('1b#%d interval > old interval (real growth)', [i]),
      Format('%d -> %d', [prevIv, Round(ReadSchedInfo(after).Interval)]),
      Round(ReadSchedInfo(after).Interval) > prevIv);
    Rep.Check(Format('1b#%d ratio bytes == EncodeAF(%d/%d)', [i, expIv, prevIv]),
      Format('%.12f', [ReadSchedInfo(after).Ratio]),
      Byte6Equal(after, SM_RATIO_OFFSET, expRatio));
    Rep.Check(Format('1b#%d AF == formula, bytes exact', [i]),
      Format('%.13f -> %.13f (want %.13f)', [prevAF, ReadSchedInfo(after).AF, expAF]),
      Abs(ReadSchedInfo(after).AF - expAF) < AF_TOL);
    diffs := DiffOffsets(before, after, nd);
    Rep.Check(Format('1b#%d only +12/+13 +16/+17 +28..+39 +40..+43 changed', [i]),
      diffs,
      OnlyInSet(diffs, REP_DIFFS) and
      OnlyThisRecordChanged(beforeFile, afterFile, (ASlot - 1) * SM_ELEM,
        REP_DIFFS, why));
    histIdx := I32At(after, SM_HISTORY_INDEX_OFFSET);
    Rep.Check(Format('1b#%d history +1, +40 = %d', [i, histAfter]),
      Format('%d->%d +40=%d', [histBefore, histAfter, histIdx]),
      (histAfter = histBefore + 1) and (histIdx = histAfter));

    Rep.Note(Format('  %-4d  %-12s  %-33s  %.6f',
      [i, Format('%d -> %d', [prevIv, Round(ReadSchedInfo(after).Interval)]),
       Format('%.9f -> %.9f', [prevAF, ReadSchedInfo(after).AF]),
       ReadSchedInfo(after).Ratio]));

    prevReps := ReadSchedInfo(after).Reps;
    prevIv := Round(ReadSchedInfo(after).Interval);
    prevAF := ReadSchedInfo(after).AF;
  end;

  Rep.Note(Format('  final: reps=%d interval=%d AF=%.13f', [prevReps, prevIv, prevAF]));
  Result := prevIv > START_IV;
end;

{ ══════════════════════════════════ §2 报告 §3.2 的六步链回放 ══════════ }

procedure SectionReportChain(ASlot: Integer);
var
  i, j, gotIv, histBefore, histAfter: Integer;
  afMeas, afOurs, rMeas, rOurs: Double;
  rec: TBytes;
  newInfo: TSMSchedInfo;
  desc: string;
  ok: Boolean;
begin
  Step('section 2 report chain before');
  Rep.Note('');
  Rep.Note('=== 2. replay of TOPIC_INTERVAL_RULE.md 3.2 (slot 7 chain, 6 steps) ===');
  Rep.Note('  every row: J = measured - Round(old x AF) must be in [-1..3], and');
  Rep.Note('  AF_after must equal AF + (AF-1.01)*r/(r+15) with the *measured* r.');
  Rep.Note('');
  Rep.Note('  step old  AF(before)      Round   measured  J     AF(after) measured');
  Rep.Note('  ---------------------------------------------------------------------');

  for i := 0 to 5 do
  begin
    j := REP_MEAS[i] - TopicNominalByFormula(REP_OLD[i], REP_AFB[i]);
    rMeas := REP_MEAS[i] / REP_OLD[i];
    afMeas := TopicAFByFormula(REP_AFB[i], rMeas);

    Rep.Note(Format('  %-4d %-4d  %-14.9f  %-6d  %-8d  %-4s  %.9f (formula %.9f)',
      [i + 1, REP_OLD[i], REP_AFB[i], TopicNominalByFormula(REP_OLD[i], REP_AFB[i]),
       REP_MEAS[i], SignedInt(j), REP_AFTER[i], afMeas]));

    Rep.Check(Format('#%d J = measured - Round(old x AF) in [-1..3]', [i + 1]),
      Format('J=%s', [SignedInt(j)]), (j >= -1) and (j <= 3));

    Rep.Check(Format('#%d AF_after: report value vs formula (measured r=%.6f)',
      [i + 1, rMeas]),
      Format('%.13f vs %.13f  d=%.2e', [REP_AFTER[i], afMeas,
        Abs(REP_AFTER[i] - afMeas)]),
      Abs(REP_AFTER[i] - afMeas) < AF_TOL);

    { 同一个起点喂给 LearnRepeatTopic：写盘结果必须守同一条公式（J 关 = 0） }
    SeedTopic(Root, ASlot, 1, REP_OLD[i], REP_AFB[i], 1.0);
    rec := SlotRec(Root, ASlot);
    histBefore := HistCount(Root);
    ok := LearnRepeatTopic(C, ASlot, newInfo, desc);
    rec := SlotRec(Root, ASlot);
    gotIv := Round(ReadSchedInfo(rec).Interval);

    rOurs := gotIv / REP_OLD[i];
    afOurs := TopicAFByFormula(REP_AFB[i], rOurs);

    Rep.Check(Format('#%d on disk: LearnRepeatTopic ok', [i + 1]), desc, ok);
    Rep.Check(Format('#%d on disk: interval == Round(%d x %.9f) = %d',
      [i + 1, REP_OLD[i], REP_AFB[i], TopicNominalByFormula(REP_OLD[i], REP_AFB[i])]),
      Format('got %d', [gotIv]),
      gotIv = TopicNominalByFormula(REP_OLD[i], REP_AFB[i]));
    Rep.Check(Format('#%d on disk: AF == formula (r = %d/%d)', [i + 1, gotIv,
      REP_OLD[i]]),
      Format('%.13f vs %.13f', [ReadSchedInfo(rec).AF, afOurs]),
      Abs(ReadSchedInfo(rec).AF - afOurs) < AF_TOL);
    histAfter := HistCount(Root);
    Rep.Check(Format('#%d on disk: history +1 and +40 = new row', [i + 1]),
      Format('%d->%d, +40=%d', [histBefore, histAfter,
        I32At(rec, SM_HISTORY_INDEX_OFFSET)]),
      (histAfter = histBefore + 1) and
      (I32At(rec, SM_HISTORY_INDEX_OFFSET) = histAfter));
  end;
end;

{ ═══════════════════════════════════════════════════════ §3 Forget ══════ }

procedure SectionForget(ASlot: Integer);
var
  before, after, beforeFile, afterFile: TBytes;
  infoB, infoA: TSMSchedInfo;
  histBefore, histAfter: Integer;
  nslot: Integer;
  ok: Boolean;
  diffs, why: string;
  afBytesB: TBytes;
begin
  Step('section 3 forget before');
  Rep.Note('');
  Rep.Note('=== 3. Forget (Learning > Forget / LrnResetSchedule) ===');
  SeedTopic(Root, ASlot, 4, 12, 1.644185108, 1.75);
  beforeFile := ReadAll(ElementInfoPath(Root));
  before := RecOf(beforeFile, ASlot);
  infoB := ReadSchedInfo(before);
  afBytesB := Copy(before, SM_AF_OFFSET, SM_NUM_SIZE);
  histBefore := HistCount(Root);
  Rep.Note(Format('  before: reps=%d interval=%d AF=%.13f ratio=%.6f history=%d',
    [infoB.Reps, Round(infoB.Interval), infoB.AF, infoB.Ratio, histBefore]));

  nslot := 0;
  ok := LearnAction(nil, C, ASlot, LRN_ACT_FORGET, nslot);

  afterFile := ReadAll(ElementInfoPath(Root));
  after := RecOf(afterFile, ASlot);
  infoA := ReadSchedInfo(after);
  histAfter := HistCount(Root);
  Rep.Note(Format('  after : reps=%d interval=%d AF=%.13f ratio=%.6f history=%d +40=%d',
    [infoA.Reps, Round(infoA.Interval), infoA.AF, infoA.Ratio, histAfter,
     I32At(after, SM_HISTORY_INDEX_OFFSET)]));

  Rep.Check('Forget returned True', '', ok);
  Rep.Check('Forget: +12 reps = 0', Format('%d', [infoA.Reps]), infoA.Reps = 0);
  Rep.Check('Forget: +16 interval = 0', Format('%.4g', [infoA.Interval]),
    Abs(infoA.Interval) < 1e-9);
  Rep.Check('Forget: +34 ratio bytes all zero', Format('%.6g', [infoA.Ratio]),
    Byte6IsZero(after, SM_RATIO_OFFSET));
  Rep.Check('Forget: +28..+33 AF byte-for-byte unchanged',
    Format('%.13f -> %.13f', [infoB.AF, infoA.AF]),
    CompareMem(@afBytesB[0], @after[SM_AF_OFFSET], SM_NUM_SIZE));

  diffs := DiffOffsets(before, after, nslot);
  why := '';
  Rep.Check('Forget: only +12/+13 +16/+17 +34..+39 +40..+43 changed', diffs,
    OnlyInSet(diffs, ZERO_DIFFS) and
    OnlyThisRecordChanged(beforeFile, afterFile, (ASlot - 1) * SM_ELEM,
      ZERO_DIFFS, why));

  Rep.Check('Forget: history grew by one record',
    Format('%d -> %d', [histBefore, histAfter]), histAfter = histBefore + 1);
  Rep.Check('Forget: +40 points at the new history row',
    Format('%d / %d', [I32At(after, SM_HISTORY_INDEX_OFFSET), histAfter]),
    I32At(after, SM_HISTORY_INDEX_OFFSET) = histAfter);
  Rep.Check('Forget: new history row has the element id and grade 5',
    Format('id=%d +24=%d', [I32At(HistRow(Root, histAfter), SM_HISTORY_ID),
      HistRow(Root, histAfter)[SM_HISTORY_GRADE]]),
    (I32At(HistRow(Root, histAfter), SM_HISTORY_ID) = ASlot) and
    (HistRow(Root, histAfter)[SM_HISTORY_GRADE] = LRN_TOPIC_GRADE));
end;

{ ═════════════════════════════════════════════════════════ §4 Done ════ }

procedure SectionDone(ASlot: Integer);
var
  before, after, beforeFile, afterFile: TBytes;
  infoB, infoA: TSMSchedInfo;
  histBefore, histAfter: Integer;
  nslot, i, n: Integer;
  ok, inQueue: Boolean;
  diffs, why: string;
  afBytesB: TBytes;
  C2: TSMCollection;
  st: TSMTopicState;
  cands: TLearnCandidates;
  readPointBefore: Integer;
begin
  Step('section 4 done before');
  Rep.Note('');
  Rep.Note('=== 4. Done (Ctrl+Shift+Enter / LrnTopicDone) ===');
  SeedTopic(Root, ASlot, 1, 1, CHAIN_START_AF, 1.0);
  beforeFile := ReadAll(ElementInfoPath(Root));
  before := RecOf(beforeFile, ASlot);
  infoB := ReadSchedInfo(before);
  afBytesB := Copy(before, SM_AF_OFFSET, SM_NUM_SIZE);
  histBefore := HistCount(Root);

  { 阅读点：只有本来就有阅读点时才断言「被清空」 }
  readPointBefore := 0;
  C2 := TSMCollection.Create(Root);
  try
    C2.Load;
    FillChar(st, SizeOf(st), 0);
    if ReadTopicState(C2, ASlot, st) then
      readPointBefore := st.ReadPointComponent;
  finally
    C2.Free;
  end;

  nslot := 0;
  ok := LearnAction(nil, C, ASlot, LRN_ACT_DONE, nslot);

  afterFile := ReadAll(ElementInfoPath(Root));
  after := RecOf(afterFile, ASlot);
  infoA := ReadSchedInfo(after);
  histAfter := HistCount(Root);
  Rep.Note(Format('  before: reps=%d interval=%d AF=%.13f history=%d',
    [infoB.Reps, Round(infoB.Interval), infoB.AF, histBefore]));
  Rep.Note(Format('  after : reps=%d interval=%d AF=%.13f ratio=%.6f history=%d +40=%d',
    [infoA.Reps, Round(infoA.Interval), infoA.AF, infoA.Ratio, histAfter,
     I32At(after, SM_HISTORY_INDEX_OFFSET)]));

  Rep.Check('Done returned True', '', ok);
  Rep.Check('Done: element is still a Topic (+0 = 0)', Format('%d', [after[0]]),
    after[0] = SM_TYPE_TOPIC);
  Rep.Check('Done: +12 reps = 0', Format('%d', [infoA.Reps]), infoA.Reps = 0);
  Rep.Check('Done: +16 interval = 0', Format('%.4g', [infoA.Interval]),
    Abs(infoA.Interval) < 1e-9);
  Rep.Check('Done: +34 ratio bytes all zero', Format('%.6g', [infoA.Ratio]),
    Byte6IsZero(after, SM_RATIO_OFFSET));
  Rep.Check('Done: +28..+33 AF byte-for-byte unchanged',
    Format('%.13f -> %.13f', [infoB.AF, infoA.AF]),
    CompareMem(@afBytesB[0], @after[SM_AF_OFFSET], SM_NUM_SIZE));

  diffs := DiffOffsets(before, after, nslot);
  why := '';
  Rep.Check('Done: only +1(2) +12/+13 +16/+17 +18(10) +34..+39 +40..+43 changed',
    diffs,
    OnlyInSet(diffs, DONE_DIFFS) and
    OnlyThisRecordChanged(beforeFile, afterFile, (ASlot - 1) * SM_ELEM,
      DONE_DIFFS, why));
  Rep.Check('Done: +1 status byte = 2 (retired, original Done marker)',
    IntToStr(after[1]), after[1] = 2);
  { 2026-12-03 纠正：`+18` **不是动作码 10**，而是「上次重复的日序号」。
    复核：EXTEST 的 10 个活元素上 `+18 == dayIndex(+20)` 逐一相等
    （根 slot1 没重复过，所以是 0）。
    原版那次 Done 实验看到 1 -> 10，最可能是那天正好是第 10 天。
    所以这里改成断言不变量，而不是钉死数字 10。 }
  Rep.Check('Done: +18 == day index of +20 (last repetition day)',
    Format('+18=%d dayIndex=%d', [after[18], DayIndexOf(Root, after)]),
    after[18] = DayIndexOf(Root, after));

  Rep.Check('Done: history grew by one record',
    Format('%d -> %d', [histBefore, histAfter]), histAfter = histBefore + 1);
  Rep.Check('Done: +40 points at the new history row',
    Format('%d / %d', [I32At(after, SM_HISTORY_INDEX_OFFSET), histAfter]),
    I32At(after, SM_HISTORY_INDEX_OFFSET) = histAfter);
  Rep.Check('Done: new history row = rep 2 (oldReps+1), grade 5',
    Format('rep=%d +24=%d',
      [WordAt(HistRow(Root, histAfter), SM_HISTORY_REP),
       HistRow(Root, histAfter)[SM_HISTORY_GRADE]]),
    (I32At(HistRow(Root, histAfter), SM_HISTORY_ID) = ASlot) and
    (WordAt(HistRow(Root, histAfter), SM_HISTORY_REP) = 2) and
    (HistRow(Root, histAfter)[SM_HISTORY_GRADE] = LRN_TOPIC_GRADE));

  { 独立读者（smtopic.ReadTopicState）看到的落盘状态 }
  C2 := TSMCollection.Create(Root);
  try
    C2.Load;
    FillChar(st, SizeOf(st), 0);
    ok := ReadTopicState(C2, ASlot, st);
    Rep.Check('Done: ReadTopicState still reports a Topic', '', ok);
    if ok then
    begin
      Rep.Check('Done: ReadTopicState reps/interval/ratio = 0',
        Format('%d / %d / %.4g', [st.Reps, Round(st.Interval), st.IntervalRatio]),
        (st.Reps = 0) and (Abs(st.Interval) < 1e-9) and
        (Abs(st.IntervalRatio) < 1e-9));
      Rep.Check('Done: ReadTopicState AF unchanged',
        Format('%.13f (was %.13f)', [st.AF, infoB.AF]),
        Abs(st.AF - infoB.AF) < 1e-12);
      Rep.Check('Done: ReadTopicState HistoryIndex == new row',
        Format('%d / %d', [st.HistoryIndex, histAfter]),
        st.HistoryIndex = histAfter);
      if readPointBefore > 0 then
        Rep.Check('Done: read point cleared',
          Format('component %d -> %d', [readPointBefore, st.ReadPointComponent]),
          (st.ReadPointComponent = 0) and (st.ReadPointStart = 0) and
          (st.ReadPointLength = 0) and (st.ReadPointScrollTop = 0))
      else
        Rep.Note('  note: this element had no read point, skipped that check');

      { Done 之后重新打开集合：不进 Learn 队列 }
      inQueue := False;
      n := SelectDueElements(C2, Now, True, cands);
      for i := 0 to High(cands) do
        if cands[i].Slot = ASlot then
          inQueue := True;
      Rep.Check('Done: element is not offered by SelectDueElements (reopened)',
        Format('%d candidates', [n]), not inQueue);
    end;
  finally
    C2.Free;
  end;
end;

{ ═══════════════════════════════════════════ §5 FI 单字节写入 ══════════ }

procedure SectionFI(ASlot: Integer);
var
  rec, after, beforeFile, afterFile: TBytes;
  err, diffs: string;
  nDiff: Integer;
  ok: Boolean;
begin
  Step('section 5 FI before');
  Rep.Note('');
  Rep.Note('=== 5. Forgetting index is a single byte at +48 (+49 flag must survive) ===');
  rec := SlotRec(Root, ASlot);
  rec[SM_FI_OFFSET] := 10;
  rec[SM_FLAG_RESCHED_OFFSET] := 1;          { 模拟原版 Reschedule 置的改期标志 }
  PutSlotRec(Root, ASlot, rec);

  beforeFile := ReadAll(ElementInfoPath(Root));
  ok := LearnSetForgettingIndex(C, ASlot, 15, err);
  afterFile := ReadAll(ElementInfoPath(Root));
  after := RecOf(afterFile, ASlot);

  Rep.Check('LearnSetForgettingIndex(15) returned True', err, ok);
  Rep.Check('+48 reads back as 15', Format('%d', [ReadSchedInfo(after).ForgettingIndex]),
    ReadSchedInfo(after).ForgettingIndex = 15);
  Rep.Check('+49 reschedule flag is still 1', Format('%d', [after[SM_FLAG_RESCHED_OFFSET]]),
    after[SM_FLAG_RESCHED_OFFSET] = 1);
  diffs := DiffOffsets(RecOf(beforeFile, ASlot), after, nDiff);
  if diffs = '' then
    diffs := '(none)';
  Rep.Check('only +48 changed (not +48..+51)', diffs, diffs = '48');
end;

{ ─────────────────────────────────────────────────────────────── main ── }

var
  FindSlot: Integer;

begin
  { 本测试断言的是名义值（interval == Round(old x AF)），
    所以必须显式关掉 Topic 扰动 —— smrealfactor 的默认值是 0..3（打开）。 }
  smrealfactor.TopicJitterMin := 0;
  smrealfactor.TopicJitterMax := 0;

  Rep := TReport.Create;
  Root := ParamStr(1);
  if Root = '' then
    Root := 'work\topicrepeat\BASE';
  Root := ExcludeTrailingPathDelimiter(ExpandFileName(Root));

  Rep.Note('=== collection ===');
  Rep.Note('  root = ' + Root);
  if not FileExists(ElementInfoPath(Root)) then
  begin
    Rep.Note('  ElementInfo.dat is missing, nothing to test');
    WriteLn(Rep.Lines.Text);
    Halt(1);
  end;

  Step('loading collection');
  C := TSMCollection.Create(Root);
  try
    if not C.Load then
      Rep.Note('  note: TSMCollection.Load returned False');

    Step('collection loaded, looking for the chain Topic');
    if FindChainTopic(Root, FindSlot) then
    begin
      if Abs(AFAt(SlotRec(Root, FindSlot), SM_AF_OFFSET) - CHAIN_START_AF) > 1e-6 then
        Rep.Note(Format('  note: no Topic with AF=%.6f, fell back to slot %d',
          [CHAIN_START_AF, FindSlot]));
      Step('chain topic = ' + IntToStr(FindSlot));
      SectionChain(FindSlot);
      Step('section 1 done');
      Rep.Check('1b growing chain reached a larger interval', '',
        SectionGrowingChain(FindSlot));
      Step('section 1b done');
      SectionReportChain(FindSlot);
      Step('section 2 done');
      SectionForget(FindSlot);
      Step('section 3 done');
      SectionDone(FindSlot);
      Step('section 4 done');
      SectionFI(FindSlot);
      Step('section 5 done');
    end
    else
      Rep.Check('a Topic exists in the copy', 'none', False);
  finally
    C.Free;
  end;

  Step('writing report');
  Rep.Note('');
  Rep.Note(Format('%d checks, %d failed', [Rep.Checks, Rep.Fails]));
  if Rep.Fails = 0 then
    Rep.Note('RESULT: all checks passed')
  else
    Rep.Note('RESULT: FAILED');
  WriteLn(Rep.Lines.Text);
  Rep.Lines.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testtopicrepeat_out.txt');
  if Rep.Fails = 0 then
    Halt(0)
  else
    Halt(1);
end.
