"""One-shot patch for units/smelwindlearn.pas: replace the FSRS-6 scheduling
path with the reconstructed real SM-19 algorithm (smitem.ScheduleNext for the
A-Factor, nominal ceil(old*AF) for the interval).

Applied bottom-up by line range against the pristine 2031-line file, so every
line number is the one from the pre-patch file.
"""
import io
import sys

PATH = r'units/smelwindlearn.pas'

src = io.open(PATH, encoding='utf-8').read()
lines = src.split('\n')
assert len(lines) == 2032 and lines[-1] == '', 'unexpected line count %d' % len(lines)

EDITS = []  # (start1, end1, newtext, label)


def add(start, end, text, label):
    EDITS.append((start, end, text, label))


# ---------------------------------------------------------------- E1 header 13-36
add(13, 36, '''  ── 数据层复用 ─────────────────────────────────────────────────────
  队列构建 / 历史索引 / 历史追加：uLearnForm 的 SelectDueElements /
        BuildLastRepMap / AppendHistoryRecord / AppendDayHistoryEntry 直接用。
  **调度本身不再走 uLearnForm.CommitReview** —— 那条路是 FSRS-6。
        真实 SM-19 算法见下面「调度后端」一节。
  队列：priority.sub 的语义与读写已经在 uElParamDlg 里验证过
        （ReadQueue / QueuePositionOf / QueuePercentOfPosition / QueueMove /
        WriteQueue，含成员一致性护栏 + 两阶段落盘），同样直接复用。
  记录：uElParamDlg.ReadElementRec / CommitElementRec（只替换一条记录，
         其余字节不动）；字段编解码用 smsched.ReadSchedInfo / WriteSchedInfo。

  ── 调度后端：真实 SM-19 算法（第八轮，替换掉 FSRS-6） ────────────────
  A-Factor：**直接调 units/smitem.pas 的 ScheduleNext**（实测逐位到 1e-9，
        不在本单元重写一份）：
            AF' = 1.2 + (AF − 1.2) × F(grade)
            F(5)=1.001748520  F(4)=0.510046064  F(3)=0.408243457
            F(1)=0.150000000  F(2)=0.279121729（未实测，F(1)..F(3) 内插）
  interval：名义值 ceil(old × AF)（评分 Bad 重置回 1 天）。
        原版还有 0~2 天随机扰动，**尚未完全解出**，所以做成开关
        LrnIntervalJitter，默认关闭（确定性优先、可逐位验收）。
        独立证据：探针 exp12（干净退出）old=1 / AF=3.92 / Great -> 4.0 天，
        与 ceil(1 × 3.92) = 4 逐位相同（ITEM_SCHEDULING_REPORT §2.4）。
  +34 倍率：new / old，由 smsched.WriteSchedInfo 写。
  评分映射：原版 5 档数值就是我们的 5 档 —— Great 5 / Good 4 / Pass 3 /
        Fail 2 / Bad 1（原版界面从左到右 Great..Bad；uLearnForm.SMGradeName
        把 5 叫 Bright，只是命名不同）。
        写进 RepetitionHistory **+24** 的是原始 5 档（不是 FSRS 1..4）。
  Topic：原版学习条没有 5 档评分，重复/Done 一律写 grade=5；Done 还要清
        +12/+16/+34、清阅读点、priority 挪到最后（见 LrnTopicDone）。

  ── 标签口径（.lfm 里这几个 TLabel 的原始文字作对照） ──────────────
    PriorityPercent  '11%'          <- 100 * index / (n-1)，index 是 priority.sub 下标
    PriorityPosition '(1234)'       <- priority.sub 下标 + 1
    IntervalLabel    '1 day'        <- 元素记录 +16（smsched.SM_INTERVAL_INT_OFFSET）
    RepsLabel        ' (1:0) '      <- +12 reps；冒号后是 RepetitionHistory 里
                                       grade<=2 的条数（118 字节记录里没有 lapses）
    NextRepLabel     'Apr 05, 2011' <- 最后一次复习 + interval（记录里没有下次复习日期）
    RLabel           '100%'         <- 标称遗忘曲线 R = 0.9^(elapsed/S)
    SLabel           '1 day'        <- S = interval / kFI（SM-17 定义：回忆率
                                       = 1-FI/100 处的间隔；FI=10 时 S=interval）''',
    'header')

# ---------------------------------------------------------------- E2 uses 55
add(55, 55, '  smcollection, smsched;', 'interface uses')

# ---------------------------------------------------------------- E3 consts 65-67
add(65, 67, '''  { 「执行重复」用的评分（Item）：原版这个动作不带评分，只是把元素当成今天
    复习过重新排一次。真实算法必须有档位，取中性的 Good（不奖励也不惩罚
    A-Factor）。Topic 不受它影响 —— 原版 Topic 重复一律写 grade=5。 }
  LRN_REPEAT_GRADE = LRN_GOOD;

  { Topic 重复 / Done 写进 RepetitionHistory 的评分（原版行为，非推断） }
  LRN_TOPIC_GRADE = LRN_BRIGHT;

  { 原版 interval 的随机扰动上限（天）。分布尚未解出，见 LrnIntervalJitter。 }
  LRN_JITTER_MAX = 2;''', 'consts')

# ------------------------------------------------- E4 panel state 118 (one line)
add(118, 118, '''    ElementType: Byte;
    ForgettingIndex: Integer;    { +48 }
    Ratio: Double;               { +34 = 上一次重复的 new/old 倍率 }
    Lapses: Integer;             { 历史里 grade<=2 的条数（记录里没有这个字段） }''',
    'panel state')

# ---------------------------------------------------------------- E5 decls 174-176
add(174, 176, '''{ 纯数据层：算一条记录的新值但不落盘（测试/预览用）。 }
function LearnPreviewGrade(AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AOldInfo, ANewInfo: TSMSchedInfo; out ADescription: string): Boolean;

{ ══════════════════════════════════════════ 真实 SM-19 调度（纯计算） }

{ 118 字节元素记录 + SM 五档评分 -> 新记录（不落盘）。
  A-Factor 走 smitem.ScheduleNext（实测 1e-9），interval 走名义 ceil(old × AF)。
  只改 +12/+13/+16/+17/+28..+39，其余字节原样保留。 }
function LearnApplyRealGrade(const ARec: TBytes; ASMGrade: Integer;
  out ANewRec: TBytes; out ADescription: string): Boolean;

{ interval 的 0~2 天随机扰动开关（默认 False = 确定性）。
  原版同一状态下复跑会得到 1->3/2/2、4->7/6，分布未解出，所以默认关。 }
procedure LearnSetIntervalJitter(AValue: Boolean);
function LearnIntervalJitter: Boolean;''', 'decls')

# ---------------------------------------------------------------- E6 impl uses 238-241
add(238, 241, '''uses
  Graphics, LCLType, Math, DateUtils, Spin,
  smnav, smextract, smactions, smitem, smnumcodec, smcompon,
  uLearnForm, uElParamDlg;''', 'impl uses')

# ---------------------------------------------------------------- E25 vars 281
add(281, 281, '''  LrnActsQueue: TIntArray = nil;

  { ---- 真实 SM-19 调度 ---- }
  { interval 的 0~2 天随机扰动：默认关（原版分布未解出） }
  LrnIntervalJitter: Boolean = False;
  { alg17\\*.dat 已经为哪个集合根加载过（只用于 Explain 旁证） }
  LrnAlgRoot: string = '';''', 'vars')

# ---------------------------------------------------------------- E7 core 421-427
add(421, 427, '''function LrnSafeAF(V: Double): Double;
begin
  if (V <> V) or (V <= 0) then
    Result := 0.0
  else
    Result := V;
end;

{ ════════════════════════════════════════════ 真实 SM-19 调度核心 }
{ 这一节是第八轮替换 FSRS-6 的全部内容：
    AF        -> smitem.ScheduleNext（公式实测 1e-9，别处不重写）
    interval  -> 名义 ceil(old × AF)，Bad 重置 1 天
    +34 倍率  -> smsched.WriteSchedInfo 写 new/old }

{ 原版 5 档的名字（uLearnForm.SMGradeName 把 5 叫 Bright，这里是原版界面
  从左到右的名称，只用于本单元新写的对话框/日志）。 }
function LrnGradeNameOf(ASMGrade: Integer): string;
begin
  case ASMGrade of
    5: Result := 'Great';
    4: Result := 'Good';
    3: Result := 'Pass';
    2: Result := 'Fail';
    1: Result := 'Bad';
  else
    Result := 'grade' + IntToStr(ASMGrade);
  end;
end;

{ 我们的 5 档 (1..5) -> smitem.TSMGrade。数值本来就一一对应，
  显式转一次是为了不让两边的枚举定义悄悄漂开。 }
function LrnTSMGrade(ASMGrade: Integer): TSMGrade;
begin
  case ASMGrade of
    1: Result := gBad;
    2: Result := gFail;
    3: Result := gPass;
    4: Result := gGood;
  else
    Result := gBright;
  end;
end;

procedure LearnSetIntervalJitter(AValue: Boolean);
begin
  LrnIntervalJitter := AValue;
  LearnNote('interval jitter = ' + BoolToStr(AValue, 'on', 'off'));
end;

function LearnIntervalJitter: Boolean;
begin
  Result := LrnIntervalJitter;
end;

{ alg17 矩阵只用来给 ScheduleNext 的 Explain 提供 SInc 行（旁证）。
  A-Factor 公式不依赖矩阵，缺文件照样算对。每个集合根只加载一次。 }
procedure LrnEnsureAlg17(const ARoot: string);
var
  rep: TStringList;
  one: string;
begin
  if (ARoot = '') or (ARoot = LrnAlgRoot) then
    Exit;
  rep := TStringList.Create;
  try
    LoadAlg17(ARoot, rep);
    LrnAlgRoot := ARoot;
    one := Trim(rep.Text);
    one := StringReplace(one, LineEnding, ' | ', [rfReplaceAll]);
    LearnNote('alg17 ' + ARoot + ': ' + one);
  finally
    rep.Free;
  end;
end;

function LrnGetI32(const ARec: TBytes; AOff: Integer): LongInt;
begin
  Move(ARec[AOff], Result, 4);
end;

{ 名义 interval。
    Bad(1)    -> 1 天（原版重置；FirstInterval 矩阵为空时 ScheduleNext 也退化到这）
    其他评分  -> ceil(old × AF)，可选 + 0..2 天随机扰动（默认关）
  old < 1（没排过 / Done 清空）时按 1 天参与计算。
  AHow 带回人读的推导式，进日志与对话框。 }
function LrnNominalInterval(AOldIv, AAF: Double; AGrade: TSMGrade;
  out AHow: string): Double;
var
  oldIv, v: Double;
begin
  oldIv := AOldIv;
  if (oldIv <> oldIv) or (oldIv < 1.0) then
    oldIv := 1.0;
  if AGrade = gBad then
  begin
    AHow := 'Bad -> 重置 1 天';
    Exit(1.0);
  end;
  if (AAF <> AAF) or (AAF < 1.0) then
    AAF := 1.0;
  v := Ceil(oldIv * AAF);
  AHow := Format('ceil(%.6g × %.9g) = %.6g', [oldIv, AAF, v]);
  if LrnIntervalJitter then
  begin
    v := v + Random(LRN_JITTER_MAX + 1);
    AHow := AHow + Format(' + 扰动 -> %.6g', [v]);
  end;
  if v < 1.0 then
    v := 1.0;
  if v > 36500.0 then
    v := 36500.0;
  Result := v;
end;

function LearnApplyRealGrade(const ARec: TBytes; ASMGrade: Integer;
  out ANewRec: TBytes; out ADescription: string): Boolean;
var
  info, outInfo: TSMSchedInfo;
  st, ns: TSMItemState;
  grade: TSMGrade;
  explain, how: string;
  iv, afOld, afForIv: Double;
begin
  Result := False;
  ANewRec := nil;
  ADescription := '';
  if Length(ARec) <> SM_ELEMENT_SIZE then
  begin
    ADescription := Format('记录长度 %d（应为 %d）', [Length(ARec), SM_ELEMENT_SIZE]);
    Exit;
  end;
  if (ASMGrade < LRN_BAD) or (ASMGrade > LRN_BRIGHT) then
  begin
    ADescription := Format('评分越界：%d', [ASMGrade]);
    Exit;
  end;

  info := ReadSchedInfo(ARec);
  afOld := info.AF;
  grade := LrnTSMGrade(ASMGrade);

  st.Reps := info.Reps;
  st.Interval := info.Interval;
  st.AF := afOld;
  st.ForgettingIndex := info.ForgettingIndex;

  { ① A-Factor / reps / FI：直接用 smitem.ScheduleNext（实测 1e-9，别重写） }
  if not ScheduleNext(st, grade, ns, explain) then
  begin
    ADescription := 'smitem.ScheduleNext 失败：' + Trim(explain);
    Exit;
  end;

  { ② interval：名义 ceil(old × AF)。
    A-Factor 还没初始化（新建元素 AF=0）时用刚算出来的 AF。 }
  if (afOld <> afOld) or (afOld <= 0.0) then
    afForIv := ns.AF
  else
    afForIv := afOld;
  iv := LrnNominalInterval(info.Interval, afForIv, grade, how);

  outInfo := info;
  outInfo.Reps := ns.Reps;                 { 旧 reps + 1 }
  outInfo.Interval := iv;
  outInfo.AF := ns.AF;                     { 实测公式值，逐位 }
  outInfo.ForgettingIndex := ns.ForgettingIndex;
  outInfo.LastReview := Now;
  outInfo.HasLastReview := True;

  try
    { 只动 +12..+13 / +16..+17 / +28..+39；+34 由 WriteSchedInfo 写成 new/old }
    ANewRec := WriteSchedInfo(ARec, outInfo);
  except
    on E: Exception do
    begin
      ADescription := 'WriteSchedInfo: ' + E.Message;
      Exit;
    end;
  end;

  ADescription := Format(
    '真实 SM-19：reps %d->%d  interval %.4g->%.4g d (%s)  ' +
    'AF %.9g->%.9g (F(%d)=%.9g)',
    [info.Reps, outInfo.Reps, info.Interval, iv, how,
     afOld, outInfo.AF, ASMGrade, AFGradeFactor(grade)]);
  if Trim(explain) <> '' then
    ADescription := ADescription + '  [matrix 旁证: ' +
      StringReplace(Trim(explain), LineEnding, '; ', [rfReplaceAll]) + ']';
  Result := True;
end;

{ +34 倍率清零（Topic Done 用）：6 个 0 字节 = EncodeAF(0.0)。 }
procedure LrnClearRatio(var ARec: TBytes);
var
  z: TBytes;
begin
  z := EncodeAF(0.0);
  if Length(z) = 6 then
    Move(z[0], ARec[SM_RATIO_OFFSET], 6);
end;

{ 遗忘次数：118 字节记录里没有 lapses 字段，用 RepetitionHistory 里该元素
  grade<=2 的条数代替。原版把评分写在 +24（u8），早期 rebuild 写在 +27（i32），
  两种格式都兼容（+24 不在 1..5 时看 +27）。 }
function LrnLapsesOf(AColl: TSMCollection; ASlot: Integer): Integer;
var
  path: string;
  data: TBytes;
  n, i, off, g24, g27: Integer;
begin
  Result := 0;
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  path := IncludeTrailingPathDelimiter(AColl.Root) + 'info' + PathDelim +
    'RepetitionHistory.dat';
  if not ReadWholeFile(path, data) then
    Exit;
  n := Length(data) div SM_HISTORY_SIZE;
  for i := 0 to n - 1 do
  begin
    off := i * SM_HISTORY_SIZE;
    if off + SM_HISTORY_SIZE > Length(data) then
      Break;
    if LrnGetI32(data, off + SM_HISTORY_ID) <> ASlot then
      Continue;
    g24 := data[off + SM_HISTORY_GRADE];
    if (g24 >= 1) and (g24 <= 5) then
    begin
      if g24 <= 2 then
        Inc(Result);
    end
    else
    begin
      Move(data[off + SM_HISTORY_CATEGORY], g27, 4);
      if (g27 >= 1) and (g27 <= 2) then
        Inc(Result);
    end;
  end;
end;''', 'core')

# ---------------------------------------------------------------- E8 LearnStateOf 455-519
add(455, 519, '''function LearnStateOf(AColl: TSMCollection; ASlot: Integer;
  out AState: TLearnPanelState): Boolean;
var
  rec: TBytes;
  err: string;
  info: TSMSchedInfo;
  elapsed, S, R, kFI: Double;
  pos, total: Integer;
  pct: Double;
begin
  FillChar(AState, SizeOf(AState), 0);
  Result := False;
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    LearnNote(Format('state slot=%d: %s', [ASlot, err]));
    Exit;
  end;
  info := ReadSchedInfo(rec);
  AState.Valid := True;
  AState.Reps := info.Reps;
  AState.Interval := info.Interval;
  AState.AF := LrnSafeAF(info.AF);
  AState.Ratio := info.Ratio;
  AState.Created := info.Created;
  AState.ElementType := rec[0];
  AState.ForgettingIndex := info.ForgettingIndex;
  if (AState.ForgettingIndex < 0) or (AState.ForgettingIndex > 50) then
    AState.ForgettingIndex := 10;
  AState.Lapses := LrnLapsesOf(AColl, ASlot);
  AState.LastReview := LrnLastReviewOf(AColl, ASlot, info);
  if AState.LastReview > 0 then
    AState.NextReview := AState.LastReview + info.Interval
  else
    AState.NextReview := 0;

  { S / R：不再走 FSRS。
    S 用 SM-17/18 的定义「回忆概率 = 1-FI/100 处的间隔」：
        kFI = ln(1 - FI/100) / ln(0.9)   =>   S = interval / kFI
        （FI=10 时 kFI=1，S 就是 interval 本身）
    R 用标称指数遗忘曲线 R = 0.9^(elapsed/S)：t=S 时 R=0.9，
        t=interval 时 R = 0.9^kFI = 1-FI/100，与 FI 的定义自洽。
    注意：alg17/ForgettingCurve.dat 在出厂集合里全 0，拟合曲线未解出，
    所以 R 是标称值，不是逐位复现（见报告「还留着的近似」一节）。 }
  AState.Stability := 0;
  AState.Retrievability := 0;
  if info.Interval > 0 then
  begin
    kFI := Ln(1.0 - AState.ForgettingIndex / 100.0) / Ln(0.9);
    if kFI <= 0.0 then
      kFI := 1.0;
    S := info.Interval / kFI;
    AState.Stability := S;
    if AState.LastReview > 0 then
      elapsed := Now - AState.LastReview
    else
      elapsed := info.Interval;
    if elapsed < 0 then
      elapsed := 0;
    if S > 0 then
      R := Power(0.9, elapsed / S)
    else
      R := 0;
    if R < 0 then
      R := 0;
    if R > 1 then
      R := 1;
    AState.Retrievability := R;
  end;

  AState.PriorityPosition := 0;
  AState.PriorityTotal := 0;
  AState.PriorityPercent := 0;
  if LearnPriorityOf(AColl, ASlot, pos, total, pct) then
  begin
    AState.PriorityPosition := pos;
    AState.PriorityTotal := total;
    AState.PriorityPercent := pct;
  end;
  Result := True;
end;''', 'LearnStateOf')

# ---------------------------------------------------------------- E9 reps text 554
add(554, 554, "  repsText := Format(' (%d:%d) ', [st.Reps, st.Lapses]);", 'reps label')

# ------------------------------------------------- E10 panels visible 591-597
add(591, 597, '''function LearnPanelsVisible(AForm: TForm): Boolean;
var
  c: TControl;
begin
  c := LrnCtl(AForm, LRN_PANEL_LEARN);
  Result := (c <> nil) and c.Visible;
end;

{ 评分面板只在 Item 上出现。原版 Topic 的学习条没有 5 档评分，
  只有 Next repetition / Cancel / Done（台账第六节，实测）。 }
function LrnGradePanelNeeded(AColl: TSMCollection; ASlot: Integer): Boolean;
var
  rec: TBytes;
  err: string;
begin
  Result := False;
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    Exit;
  Result := rec[0] = SM_TYPE_ITEM;
end;

{ 面板可见性跟着「当前显示的元素类型」走：Item 显示评分按钮，Topic 收起来。 }
procedure LrnSyncPanels(AForm: TForm; AColl: TSMCollection; ASlot: Integer);
begin
  if AForm = nil then
    Exit;
  if not LrnSessionActive then
  begin
    LearnShowPanels(AForm, False, False);
    Exit;
  end;
  LearnShowPanels(AForm, True, LrnGradePanelNeeded(AColl, ASlot));
end;''', 'panels')

# ---------------------------------------------------------------- E11 session start 701
add(701, 701, '  LrnSyncPanels(AForm, AColl, AFirstSlot);', 'session start')

# ---------------------------------------------------------------- E12 preview 758-782
add(758, 782, '''function LearnPreviewGrade(AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AOldInfo, ANewInfo: TSMSchedInfo; out ADescription: string): Boolean;
var
  rec, newRec: TBytes;
  err: string;
begin
  Result := False;
  ADescription := '';
  FillChar(AOldInfo, SizeOf(AOldInfo), 0);
  FillChar(ANewInfo, SizeOf(ANewInfo), 0);
  if (AColl = nil) or (ASlot < 1) then
    Exit;
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    ADescription := err;
    Exit;
  end;
  AOldInfo := ReadSchedInfo(rec);
  if not LearnApplyRealGrade(rec, ASMGrade, newRec, ADescription) then
    Exit;
  ANewInfo := ReadSchedInfo(newRec);
  Result := True;
end;''', 'preview')

# ---------------------------------------------------------------- E13 LearnGrade 784-883
add(784, 883, '''function LearnGrade(AForm: TForm; AColl: TSMCollection; ASlot, ASMGrade: Integer;
  out AResult: TLearnGradeResult): Boolean;
var
  rec, newRec: TBytes;
  err, desc, histPath, typeName: string;
  oldInfo, newInfo: TSMSchedInfo;
  lastRep: TDateTime;
  repNo, effGrade: Integer;
begin
  FillChar(AResult, SizeOf(AResult), 0);
  AResult.Grade := ASMGrade;
  AResult.NextSlot := 0;
  Result := False;
  if (AColl = nil) or (ASlot < 1) then
  begin
    AResult.Error := '没有集合 / 没有当前元素';
    Exit;
  end;
  if (ASMGrade < LRN_BAD) or (ASMGrade > LRN_BRIGHT) then
  begin
    AResult.Error := Format('评分越界：%d', [ASMGrade]);
    Exit;
  end;

  { Drill 会话：只过不写 }
  if LrnSessionActive and LrnSessionDrillMode then
  begin
    AResult.OK := True;
    AResult.Wrote := False;
    AResult.Description := Format('drill: %s 不落盘', [SMGradeName(ASMGrade)]);
    LearnNote(Format('drill slot=%d %s (no write)', [ASlot, SMGradeName(ASMGrade)]));
    Inc(LrnSessionReviewed);
    LrnAdvance(AColl, ASlot, AResult.NextSlot);
    Result := True;
    Exit;
  end;

  { 1) 读记录（撤销快照 + 元素类型都从这里来） }
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AResult.Error := err;
    LrnMsg(AForm, mtError, '读不到元素记录：' + err);
    Exit;
  end;
  LrnUndoSlot := ASlot;
  LrnUndoRec := Copy(rec, 0, Length(rec));
  LrnUndoGrade := ASMGrade;
  LrnUndoTime := Now;
  typeName := TypeNameOf(rec[0]);

  { Topic 没有 5 档评分（原版学习条只有 Next repetition / Cancel / Done），
    重复一律写 grade=5。误点 5 档按钮/数字键时按原版语义折算成 5。 }
  effGrade := ASMGrade;
  if rec[0] = SM_TYPE_TOPIC then
  begin
    effGrade := LRN_TOPIC_GRADE;
    if effGrade <> ASMGrade then
      LearnNote(Format('grade slot=%d 是 Topic：评分 %d 折算成原版 grade %d',
        [ASlot, ASMGrade, effGrade]));
  end;
  AResult.Grade := effGrade;

  lastRep := 0;
  repNo := 0;
  if LrnLastReps = nil then
    LrnLastReps := BuildLastRepMap(AColl);
  if not LastRepOf(LrnLastReps, ASlot, lastRep, repNo) then
    lastRep := 0;

  { 2) 真实 SM-19 算法 -> 两阶段落盘（只换这一条 118 字节记录） }
  LrnEnsureAlg17(AColl.Root);
  oldInfo := ReadSchedInfo(rec);
  if not LearnApplyRealGrade(rec, effGrade, newRec, desc) then
  begin
    AResult.Error := desc;
    AResult.Description := desc;
    LrnMsg(AForm, mtError, '调度失败：' + desc);
    Exit;
  end;
  newInfo := ReadSchedInfo(newRec);
  if not CommitElementRec(AColl.Root, ASlot, newRec, err) then
  begin
    AResult.Error := err;
    AResult.Description := desc;
    LrnMsg(AForm, mtError, '写盘失败：' + err);
    Exit;
  end;

  AResult.OldInfo := oldInfo;
  AResult.NewInfo := newInfo;
  AResult.Description := desc;
  AResult.Wrote := True;

  LearnNote(Format('grade slot=%d %s %s(%d) last=%s | %s',
    [ASlot, typeName, LrnGradeNameOf(effGrade), effGrade, LrnDateText(lastRep), desc]));
  LearnNote(Format('  ElementInfo.dat slot=%d: reps %d->%d interval %.4g->%.4g d ' +
    'AF %.9g->%.9g ratio %.6g',
    [ASlot, oldInfo.Reps, newInfo.Reps, oldInfo.Interval, newInfo.Interval,
     oldInfo.AF, newInfo.AF, newInfo.Ratio]));

  { 3) 重复历史（两条都写：39 字节的 RepetitionHistory + 当天 *.sub）
        +24 = 原始 SM 5 档（原版行为） }
  if AppendHistoryRecord(AColl, ASlot, newInfo.Reps, Now, effGrade, err) then
    LearnNote(Format('  RepetitionHistory.dat += id=%d rep=%d SMgrade=%d when=%s',
      [ASlot, newInfo.Reps, effGrade, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now)]))
  else
    LearnNote('  RepetitionHistory.dat skipped: ' + err);
  if AppendDayHistoryEntry(AColl, ASlot, Now, histPath, err) then
    LearnNote('  day sub += ' + histPath)
  else
    LearnNote('  day sub skipped: ' + err);

  { 内存里的索引同步，下一次评分/刷新用新值 }
  LrnLastReps := nil;

  Inc(LrnSessionReviewed);
  AResult.OK := True;
  AResult.NextSlot := 0;
  if LrnSessionActive then
    LrnAdvance(AColl, ASlot, AResult.NextSlot);
  Result := True;

  if AForm <> nil then
  begin
    LearnRefresh(AForm, AColl, ASlot);
    LrnSyncPanels(AForm, AColl, AResult.NextSlot);
  end;
end;''', 'LearnGrade')

# ---------------------------------------------------------------- E14 Done 885-899
add(885, 899, '''{ ═══════════════════════════════════════════ Done / Stop / 强制重复 }

{ Topic 的「Done」（原版 Ctrl+Shift+Enter 的语义）：
    +12 reps = 0、+16 interval = 0、+34 倍率 = 0（6 个 0 字节），
    阅读点清空（compon.dat 该组参数块 +24/+28/+30/+35 归 0），
    追加一条 grade=5 的 RepetitionHistory，priority.sub 挪到最后。
  证据：TOPIC_SCHEDULING_REPORT.md、SCHEDULING_ENGINE_LEDGER.md 第六节。
  未做（见报告 TODO）：原版还会清空子元素的正文。 }
function LrnClearTopicReadPoint(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;
var
  rec, comp: TBytes;
  err, path: string;
  grp: TSMComponentGroup;
  pos, base: Integer;
begin
  Result := False;
  AMsg := '';
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  pos := LrnGetI32(rec, 6);              { +6 componPos }
  if pos < 0 then
  begin
    AMsg := '没有组件组';
    Exit(True);
  end;
  path := IncludeTrailingPathDelimiter(AColl.Root) + 'info' + PathDelim +
    'compon.dat';
  if not ReadWholeFile(path, comp) then
  begin
    AMsg := '读不到 info\\compon.dat';
    Exit;
  end;
  if not ParseGroup(comp, pos, grp) then
  begin
    AMsg := Format('componPos %d 处的组件组解析失败', [pos]);
    Exit(True);
  end;
  if (grp.ReadPointComponent = 0) and (grp.ReadPointStart = 0) and
     (grp.ReadPointLength = 0) and (grp.ReadPointScrollTop = 0) then
  begin
    AMsg := '阅读点本来就是空的';
    Exit(True);
  end;
  base := pos + 11;                      { 参数块在组头 11 字节之后 }
  if base + RP_SCROLL + 3 > High(comp) then
  begin
    AMsg := '参数块越界（compon.dat 太短）';
    Exit;
  end;
  FillChar(comp[base + RP_START], 4, 0);
  FillChar(comp[base + RP_LENGTH], 2, 0);
  comp[base + RP_COMPONENT] := 0;
  FillChar(comp[base + RP_SCROLL], 4, 0);
  if not CommitOneFile(path, comp, err) then
  begin
    AMsg := '写 compon.dat 失败：' + err;
    Exit;
  end;
  AMsg := Format('阅读点已清空（原 component=%d start=%d len=%d）',
    [grp.ReadPointComponent, grp.ReadPointStart, grp.ReadPointLength]);
  Result := True;
end;

function LrnTopicDone(AColl: TSMCollection; ASlot: Integer;
  out AMsg: string): Boolean;
var
  rec: TBytes;
  info: TSMSchedInfo;
  err, rp: string;
  oldReps, oldIv, npos, pos, total: Integer;
begin
  Result := False;
  AMsg := '';
  if not ReadElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := err;
    Exit;
  end;
  info := ReadSchedInfo(rec);
  oldReps := info.Reps;
  oldIv := Round(info.Interval);
  { +12 / +16 清 0；+34 另外显式写成 6 个 0（WriteSchedInfo 在 interval=0 时
    会写 EncodeAF(1.0)，那不是「清空」）。+28 A-Factor 原版 Done 不清。 }
  info.Reps := 0;
  info.Interval := 0;
  try
    rec := WriteSchedInfo(rec, info);
    LrnClearRatio(rec);
  except
    on E: Exception do
    begin
      AMsg := '调度字段清空失败：' + E.Message;
      Exit;
    end;
  end;
  if not CommitElementRec(AColl.Root, ASlot, rec, err) then
  begin
    AMsg := '写 ElementInfo.dat 失败：' + err;
    Exit;
  end;
  { 原版 Done 也追加一条 grade=5 的历史 }
  if AppendHistoryRecord(AColl, ASlot, oldReps + 1, Now, LRN_TOPIC_GRADE, err) then
    LearnNote(Format('  done: RepetitionHistory.dat += id=%d rep=%d grade=%d',
      [ASlot, oldReps + 1, LRN_TOPIC_GRADE]))
  else
    LearnNote('  done: RepetitionHistory.dat skipped: ' + err);
  LrnClearTopicReadPoint(AColl, ASlot, rp);
  { priority 挪到最后 }
  pos := 0;
  total := 0;
  if ReadQueue(AColl.Root, LrnActsQueue) then
  begin
    total := Length(LrnActsQueue);
    pos := QueuePositionOf(LrnActsQueue, ASlot);
  end;
  if (pos > 0) and (pos < total) then
  begin
    if LearnPriorityStep(AColl, ASlot, total - pos, npos, err) then
      AMsg := Format('reps %d->0、interval %d->0、倍率清零；%s；priority %d->%d/%d',
        [oldReps, oldIv, rp, pos, npos, total])
    else
      AMsg := Format('reps %d->0、interval %d->0；%s；priority 未改（%s）',
        [oldReps, oldIv, rp, err]);
  end
  else
    AMsg := Format('reps %d->0、interval %d->0、倍率清零；%s',
      [oldReps, oldIv, rp]);
  LrnLastReps := nil;
  Result := True;
end;

function LearnDone(AForm: TForm; AColl: TSMCollection; ASlot: Integer;
  out ANextSlot: Integer): Boolean;
var
  rec: TBytes;
  err, msg: string;
  isTopic: Boolean;
begin
  ANextSlot := 0;
  Result := False;
  if AColl = nil then
    Exit;
  isTopic := False;
  if ASlot >= 1 then
    if ReadElementRec(AColl.Root, ASlot, rec, err) then
      isTopic := rec[0] = SM_TYPE_TOPIC;
  if isTopic then
  begin
    { 原版 Topic 的 Done 会把调度字段清空（Item 的 Done 不动调度） }
    if not LrnTopicDone(AColl, ASlot, msg) then
    begin
      LrnMsg(AForm, mtError, 'Done 失败：' + msg);
      Exit;
    end;
    LearnNote(Format('done(topic) slot=%d: %s', [ASlot, msg]));
  end
  else
    LearnNote(Format('done slot=%d (完成当前元素，不评分)', [ASlot]));
  Inc(LrnSessionReviewed);
  Result := True;
  if LrnSessionActive then
    LrnAdvance(AColl, ASlot, ANextSlot);
  if AForm <> nil then
    LrnSyncPanels(AForm, AColl, ANextSlot);
end;''', 'Done')

# ---------------------------------------------------------------- E15 force rep 907-929
add(907, 929, '''function LearnForceRepetition(AForm: TForm; AColl: TSMCollection;
  ASlot: Integer; out ANewInfo: TSMSchedInfo; out AMsg: string): Boolean;
var
  res: TLearnGradeResult;
begin
  Result := False;
  AMsg := '';
  FillChar(ANewInfo, SizeOf(ANewInfo), 0);
  { 原版「Execute repetition」不带评分，只是把元素当成今天复习过重新排期。
    真实算法必须有档位：Item 取中性的 Good（不奖励也不惩罚 A-Factor），
    Topic 由 LearnGrade 内部折算成原版 grade 5（只有 Next repetition）。 }
  if not LearnGrade(nil, AColl, ASlot, LRN_REPEAT_GRADE, res) then
  begin
    AMsg := res.Error;
    LrnMsg(AForm, mtError, '强制重复失败：' + res.Error);
    Exit;
  end;
  ANewInfo := res.NewInfo;
  Result := True;
  AMsg := Format('已按「执行重复」重排：interval %.4g -> %.4g 天，AF %.9g -> %.9g（grade %d）',
    [res.OldInfo.Interval, res.NewInfo.Interval, res.OldInfo.AF, res.NewInfo.AF,
     res.Grade]);
  LearnNote('force-repetition slot=' + IntToStr(ASlot) + ': ' + res.Description);
  LearnRefresh(AForm, AColl, ASlot);
end;''', 'force repetition')

# ---------------------------------------------------------------- E16 var block 1477-1490
add(1477, 1490, '''var
  act: string;
  msg, fn, fullFn, d, err: string;
  newInfo, num: TSMSchedInfo;
  npos, total, pos: Integer;
  st: TLearnPanelState;
  dlgRoot: string;
  t: TStringList;
  rec, cur, nxt: TBytes;
  i, k: Integer;
  sText: string;
  days: Double;''', 'LearnAction vars')

# ---------------------------------------------------------------- E17 memory status 1634-1655
add(1634, 1655, '''  if act = LRN_ACT_MEMORY then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    sText := Format(
      'Element #%d   type = %s' + LineEnding + LineEnding +
      'Repetitions (+12)      : %d' + LineEnding +
      'Lapses (from history)  : %d' + LineEnding +
      'Interval    (+16)      : %.4g days' + LineEnding +
      'Ratio       (+34)      : %.6g  (last new/old)' + LineEnding +
      'A-Factor    (+28)      : %.9g   (display D = %.3f)' + LineEnding +
      'Forgetting index (+48) : %d%%' + LineEnding +
      'Last review            : %s' + LineEnding +
      'Next review (last+int) : %s' + LineEnding + LineEnding +
      'Stability S (nominal)  : %.4g days    (interval / kFI)' + LineEnding +
      'Retrievability R (nom.) : %.1f%%   (0.9^(elapsed/S))' + LineEnding + LineEnding +
      'Priority position      : %d / %d   (%.1f%%)',
      [ASlot, TypeNameOf(st.ElementType), st.Reps, st.Lapses, st.Interval,
       st.Ratio, st.AF, AFToDifficulty(st.AF), st.ForgettingIndex,
       LrnDateText(st.LastReview), LrnDateText(st.NextReview),
       st.Stability, st.Retrievability * 100.0,
       st.PriorityPosition, st.PriorityTotal, st.PriorityPercent]);
    LrnShowText(AForm, 'Memory status - element ' + IntToStr(ASlot), sText);
    Exit(True);
  end;''', 'memory status')

# ---------------------------------------------------------------- E18 optimum 1778-1806
add(1778, 1806, '''  if act = LRN_ACT_OPTIMUM then
  begin
    { 按真实 SM-19 公式往下排 12 次「Good」，每次吃上一次算出的记录 }
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    begin
      LrnMsg(AForm, mtError, '读不到当前元素：' + err);
      Exit;
    end;
    t := TStringList.Create;
    try
      t.Add('Optimum repetition schedule (real SM-19, always grade Good = 4)');
      t.Add('');
      t.Add('  n    reps    interval(d)      AF');
      cur := Copy(rec, 0, Length(rec));
      for i := 1 to 12 do
      begin
        if not LearnApplyRealGrade(cur, LRN_GOOD, nxt, d) then
        begin
          t.Add('  stop: ' + d);
          Break;
        end;
        cur := nxt;
        num := ReadSchedInfo(cur);
        t.Add(Format('  %-4d %-7d %-16.4g %.9g', [i, num.Reps, num.Interval, num.AF]));
      end;
      t.Add('');
      t.Add('interval = ceil(old × AF);  AF = 1.2 + (AF - 1.2) × F(4)');
      LrnShowText(AForm, 'Optimum repetition schedule', t.Text);
    finally
      t.Free;
    end;
    Exit(True);
  end;''', 'optimum')

# ---------------------------------------------------------------- E19 next sinc 1808-1828
add(1808, 1828, '''  if act = LRN_ACT_NEXT_SINC then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    begin
      LrnMsg(AForm, mtError, '读不到当前元素：' + err);
      Exit;
    end;
    sText := Format('Next repetition increase (real SM-19)' + LineEnding +
      LineEnding + 'start: reps=%d interval=%.4g d AF=%.9g' + LineEnding + LineEnding +
      '  grade  SM      interval -> new       AF -> new          F(grade)' + LineEnding,
      [st.Reps, st.Interval, st.AF]);
    for k := LRN_BAD to LRN_BRIGHT do
    begin
      if not LearnApplyRealGrade(rec, k, nxt, d) then
        Continue;
      num := ReadSchedInfo(nxt);
      sText := sText + Format(
        '  %-6s %d   %8.4g -> %-8.4g  %8.6g -> %-8.6g  %.9g' + LineEnding,
        [LrnGradeNameOf(k), k, st.Interval, num.Interval, st.AF, num.AF,
         AFGradeFactor(LrnTSMGrade(k))]);
    end;
    sText := sText + LineEnding +
      'interval'' = ceil(interval × AF); AF'' = 1.2 + (AF - 1.2) × F(grade)';
    LrnShowText(AForm, 'Stability increase', sText);
    Exit(True);
  end;''', 'next sinc')

# ---------------------------------------------------------------- E20 simulation 1830-1856
add(1830, 1856, '''  if act = LRN_ACT_SIMULATION then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    if not ReadElementRec(AColl.Root, ASlot, rec, err) then
    begin
      LrnMsg(AForm, mtError, '读不到当前元素：' + err);
      Exit;
    end;
    t := TStringList.Create;
    try
      t.Add('Repetition simulation - eight consecutive Good grades (real SM-19)');
      t.Add(Format('start: reps=%d interval=%.4g d AF=%.9g',
        [st.Reps, st.Interval, st.AF]));
      cur := Copy(rec, 0, Length(rec));
      for i := 1 to 8 do
      begin
        if not LearnApplyRealGrade(cur, LRN_GOOD, nxt, d) then
          Break;
        cur := nxt;
        num := ReadSchedInfo(cur);
        t.Add(Format('  rep %-2d  reps=%-4d interval=%-10.4g AF=%.9g',
          [i, num.Reps, num.Interval, num.AF]));
      end;
      LrnShowText(AForm, 'Repetitions simulation', t.Text);
    finally
      t.Free;
    end;
    Exit(True);
  end;''', 'simulation')

# ---------------------------------------------------------------- E21 difficulty 1858-1873
add(1858, 1873, '''  if act = LRN_ACT_DIFFICULTY then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    sText := Format(
      'Difficulty analysis (real SM-19)' + LineEnding + LineEnding +
      'A-Factor (+28)          : %.9g' + LineEnding +
      'difficulty D (display)  : %.4f   [D = 1 + (AF-1.2)/4.8*9]' + LineEnding +
      'Forgetting index (+48)  : %d%%' + LineEnding +
      'reps (+12) / interval   : %d / %.4g d' + LineEnding +
      'stability S (nominal)   : %.4g d' + LineEnding +
      'retrievability R (nom.) : %.1f%%' + LineEnding + LineEnding +
      'A-Factor grade factors (measured to 1e-9):' + LineEnding +
      '  F(5)=%.9g   F(4)=%.9g   F(3)=%.9g' + LineEnding +
      '  F(2)=%.9g (interpolated, NOT measured)   F(1)=%.9g' + LineEnding + LineEnding +
      'AF'' = 1.2 + (AF - 1.2) × F(grade)' + LineEnding +
      'interval'' = ceil(interval × AF)      [grade Bad: 1 day]',
      [st.AF, AFToDifficulty(st.AF), st.ForgettingIndex, st.Reps, st.Interval,
       st.Stability, st.Retrievability * 100.0,
       AFGradeFactor(gBright), AFGradeFactor(gGood), AFGradeFactor(gPass),
       AFGradeFactor(gFail), AFGradeFactor(gBad)]);
    LrnShowText(AForm, 'Difficulty analysis', sText);
    Exit(True);
  end;''', 'difficulty')

# ---------------------------------------------------------------- E22 best fi 1875-1889
add(1875, 1889, '''  if act = LRN_ACT_BEST_FI then
  begin
    FillChar(st, SizeOf(st), 0);
    LearnStateOf(AColl, ASlot, st);
    sText :=
      'Best forgetting index' + LineEnding + LineEnding +
      'Current value (+48, u32) : ' + IntToStr(st.ForgettingIndex) + '%' +
      LineEnding + LineEnding +
      'The optimisation the original runs (finding the FI which maximises the ' +
      'knowledge acquisition rate) needs the SM-19 retention/interval matrices ' +
      'plus a per-element workload model. That part is not reconstructed, so this ' +
      'entry point only reports the real current value; use Learning > ' +
      'Forgetting index (MISetFI) to write it.' + LineEnding;
    LrnShowText(AForm, 'Best forgetting index', sText);
    Exit(True);
  end;''', 'best fi')

# ---------------------------------------------------------------- E23 help 1936-1955
add(1936, 1955, '''  if act = LRN_ACT_HELP then
  begin
    LrnShowText(AForm, 'Learnbar help',
      'Learnbar (bottom toolbar) - reconstructed entry points' + LineEnding + LineEnding +
      '  Stop            stop the learning session (Esc)' + LineEnding +
      '  Extract/Cloze   already wired by the extract/cloze task' + LineEnding +
      '  Priority        PriorityPercent / PriorityPosition show the element''s' + LineEnding +
      '                  position in info\\priority.sub (index 0 = head)' + LineEnding +
      '  IntervalLabel   element record +16 (days)' + LineEnding +
      '  RepsLabel       element record +12 (reps) : lapses counted from history' + LineEnding +
      '  ForceRepetition execute a repetition today (schedules again)' + LineEnding +
      '  NextRepLabel    last review + interval' + LineEnding +
      '  NextRepDate     view/change the next repetition date (= interval)' + LineEnding +
      '  RLabel/SLabel   nominal forgetting curve from +16 / +28 / +48' + LineEnding +
      '  Done            Item: finish and move on; Topic: clear the schedule' + LineEnding +
      '  Tabs            Learn/Edit/Read/Compose/Tools/Alarm' + LineEnding + LineEnding +
      'Scheduling is the real SM-19 formula: AF'' = 1.2 + (AF - 1.2) * F(grade),' + LineEnding +
      'interval = ceil(old * AF) (Bad: 1 day). Grade panel: Great(5) Good(4)' + LineEnding +
      'Pass(3) Fail(2) Bad(1), Cancel = Alt+G. Topics have no 5-grade bar.' + LineEnding +
      'Keys 1..5 grade the current Item while a session is running.');
    Exit(True);
  end;''', 'help')

# ---------------------------------------------------------------- E24 keydown 1996-1998
add(1996, 1998, '''  { Topic 没有 5 档评分：数字键不评分（原版学习条只有 Next repetition /
    Cancel / Done）。Item 才继续往下走。 }
  if not LrnGradePanelNeeded(AColl, ASlot) then
  begin
    LearnNote(Format('key %d ignored: slot %d 是 Topic，没有 5 档评分', [g, ASlot]));
    Exit;
  end;
  if LearnGrade(AForm, AColl, ASlot, g, res) then''', 'keydown')

# ---- apply bottom-up
EDITS.sort(key=lambda e: -e[0])
for start, end, text, label in EDITS:
    assert 1 <= start <= end <= len(lines), label
    new = text.split('\n')
    lines[start - 1:end] = new
    print('patched %-16s lines %d-%d -> %d lines' % (label, start, end, len(new)))

out = '\n'.join(lines)
io.open(PATH, 'w', encoding='utf-8', newline='\n').write(out)
print('wrote %s: %d lines' % (PATH, len(lines) - 1))
