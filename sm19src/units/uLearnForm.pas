unit uLearnForm;
{ SuperMemo 19 复刻 —— Learn（复习）界面。

  ── 职责 ────────────────────────────────────────────────────────────────
  一张卡两面：displayAt=255 的 HTML 组件是问题面，displayAt=223 的是答案面。
  评分 5 档（Bright/Good/Pass/Fail/Bad）→ FSRS 4 档 → smsched.ApplyReview
  → 写回 info/ElementInfo.dat（两阶段：.tmp → rename，复用 smextract.CommitFiles）。

  ── 挑选规则 ────────────────────────────────────────────────────────────
    elementType = 1（Item）且 reps > 0（已学过）且 Next <= 今天
  细节：
    * Next = LastRep + Interval。LastRep 从 info/RepetitionHistory.dat 的
      +10 TDateTime 取（每条记录 +0 是元素 id = 1-based 槽位）。
      没有历史时用「元素创建时刻 +20」近似；+20 也是 0 就当"现在就到期"。
      —— 118 字节元素记录里没有下次复习日期（smsched 已证明），界面层必须
         自己算，和原版一样。
    * AIncludeNew=True 时把 reps = 0 的 Item 也收进来（未学过的新 Item）。
      原版把新 Item 直接排在队列前面；任务书那条简单规则会漏掉新卡，所以做成
      开关，默认 False，端到端测试用 True。
    * 排序：Contents 深度优先序（smnav.FlattenTree）→ 同序按 Reps 降序 → Slot
      升序。priority.sub 的语义本仓库还没解出来（EXTEST 里 44 字节对 13 个元素，
      数目对不上），所以不用它，只用 Contents 顺序；文件大小写进日志备查。

  ── 评分映射 5 → 4 档，以及理由 ─────────────────────────────────────────
    Bright(5) → gEasy    SM 的 Bright 是"毫不费力"，等于 FSRS 的 Easy
    Good(4)   → gGood    "轻松但花了点劲"，等于 Good
    Pass(3)   → gHard    "想了一下才想起来"，等于 FSRS 的 Hard
    Fail(2)   → gAgain   "没想起来"，必须重来
    Bad(1)    → gAgain   同样遗忘。SM 里 Bad 与 Fail 的差别体现在下一次
                         A-Factor 的惩罚幅度上，FSRS 没有第五档。为了不丢
                         5 档信息：写进 RepetitionHistory +27 的是**原始 SM
                         评分 5..1**（不是 FSRS 的 1..4），界面另外单独数
                         Bad 次数（LapseCount）。调度用 4 档、历史用 5 档。
    * 代价已经说清楚：Bad 与 Fail 在调度上完全等价。要区分就得在 118 字节
      记录之外多存一个字段，记录里没有空位。

  ── 落盘 ────────────────────────────────────────────────────────────────
    ElementInfo.dat、RepetitionHistory.dat、当天 history\...\*.sub 都走
    smextract.CommitFiles：先写 *.smextract.tmp，再改名替换，失败按 .bak 还原。
    除目标记录以外一个字节都不动（smsched.WriteSchedInfo 只改
    +16/+17、+28..+33、+34..+39）。

  ── 界面 ────────────────────────────────────────────────────────────────
    .lfm 里只有表单对象本身；所有控件在 FormCreate / BuildUi 里运行时创建
    （和 uElWind 放 TIpHtmlPanel 的做法一致）。布局用绝对坐标在 Layout 里算，
    不依赖 alTop 的叠放顺序。TIpHtmlPanel 来自 TurboPower IPRO。
}
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DateUtils,
  Forms, Controls, Graphics, StdCtrls, ExtCtrls, ComCtrls, Dialogs,
  LCLType, LResources,
  IpHtml,
  smcollection, smcompon, smnav, smfsrs, smsched, smextract;

const
  { 组件 displayAt：255 = 问题面，223 = 答案面（任务书 / smcompon 实测） }
  LEARN_Q_DISPLAY = 255;
  LEARN_A_DISPLAY = 223;
  { HTML 组件的类型头 }
  LEARN_HTML_TYPE = $1C0D;

  { 元素记录 +1 状态字节（P9 原版 Done 实测；见 smoutstanding.EvaluateSlot）：
    0=pending、1=已排程、2=Done/退役、3=空槽 }
  LEARN_EI_STATUS      = 1;
  LEARN_STATUS_RETIRED = 2;

  { SM 五档评分 }
  SM_GRADE_BRIGHT = 5;
  SM_GRADE_GOOD   = 4;
  SM_GRADE_PASS   = 3;
  SM_GRADE_FAIL   = 2;
  SM_GRADE_BAD    = 1;

  { 会话日志文件名（写在 exe 同目录） }
  LEARN_LOG_NAME = 'learn_session_log.txt';

type
  { 一张待复习卡（纯数据，testlearn 直接断言） }
  TLearnCandidate = record
    Slot: Integer;          { 1-based 元素槽位，也是历史记录里的元素 id }
    Reps: Integer;          { 元素记录 +16 }
    Interval: Double;       { 元素记录 +34 }
    AF: Double;             { 元素记录 +28 }
    LastReview: TDateTime;  { 从 RepetitionHistory 反推；0 = 不知道 }
    NextDue: TDateTime;     { LastReview + Interval；0 = 现在就到期 }
    TreeOrder: Integer;     { Contents 深度优先序里的位置，排序用（后备序） }
    PrioPos: Integer;       { info\priority.sub 里的 1-based 位置；0 = 不在队列。
                              2026-12-03（P10）：**主排序键** —— 原版 Learn 队列按
                              priority.sub 的原始顺序出队，Item/Topic 混在一起，不分类 }
    NewItem: Boolean;       { True = reps = 0，还没学过 }
  end;
  TLearnCandidates = array of TLearnCandidate;

  { RepetitionHistory 的「每元素最后一次」索引 }
  TLastRepEntry = record
    ElementId: Integer;
    When: TDateTime;
    RepNo: Integer;
  end;
  TLastRepEntries = array of TLastRepEntry;

  TLearnForm = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
    procedure GradeButtonClick(Sender: TObject);
    procedure ShowAnswerButtonClick(Sender: TObject);
    procedure CancelButtonClick(Sender: TObject);
    procedure CloseButtonClick(Sender: TObject);
  private
    FCollection: TSMCollection;
    FCollName: string;
    FElems: TSMElements;
    FCompon: TBytes;
    FRecs: TSMTextRecords;
    FLastReps: TLastRepEntries;
    FCandidates: TLearnCandidates;
    FIndex: Integer;          { 0-based；CurrentIndex = FIndex + 1 }
    FShown: Boolean;          { 答案面是否展开 }
    FReviewed: Integer;
    FAnswersShown: Integer;
    FLapses: Integer;         { Bad(1) 的次数 }
    FStart: TDateTime;
    FFinishTime: TDateTime;
    FFinished: Boolean;
    FIncludeNew: Boolean;
    FWriteHistory: Boolean;
    FWriteDaySub: Boolean;
    FLog: TStringList;
    FCurrentQ: string;
    FCurrentA: string;

    { 控件（全部运行时创建） }
    FTopBar: TPanel;
    FGradeButtons: array[0..4] of TButton;   { 5..1 }
    FCancelBtn: TButton;
    FCloseBtn: TButton;
    FBody: TPanel;
    FQHeader: TPanel;
    FQCaption: TLabel;
    FQHost: TPanel;
    FQHtml: TIpHtmlPanel;
    FDivider: TPanel;
    FShowAnswerBtn: TButton;
    FGradeHint: TLabel;
    FAHeader: TPanel;
    FACaption: TLabel;
    FAHost: TPanel;
    FAHtml: TIpHtmlPanel;
    FStatus: TStatusBar;

    procedure BuildUi;
    procedure Layout;
    procedure SetAnswerVisible(AValue: Boolean);
    procedure Log(const S: string);
    procedure SetStatus(const S: string);
    procedure RenderEmpty(const AMessage: string);
    procedure RenderCurrent;
    procedure SetGradeEnabled(AValue: Boolean);
    function CardStatusText: string;
    function DoReview(ASMGrade: Integer): Boolean;
    function GetCandidateCount: Integer;
    function GetCurrentIndex: Integer;
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer = 0); override;

    { 主入口：把集合里"该复习"的元素排成队列，显示第一张。 }
    procedure StartLearning(ACollection: TSMCollection; const AName: string = '');
    { 打开一个集合目录（启动钩子 / 测试程序用） }
    procedure OpenCollection(const ARoot: string);
    { 显示当前卡的问题面（答案面收起） }
    procedure ShowQuestion;
    { 展开答案面（Enter / 空格 / Show Answer） }
    procedure ShowAnswer;
    { 评分：FSRS 4 档入口（任务书签名） }
    procedure Grade(AGrade: TFSRSGrade);
    { 评分：SM 5 档入口（按钮走这个，保留 5 档信息） }
    procedure GradeSM(ASMGrade: Integer);
    { 下一张（评分后自动调用） }
    procedure NextCard;
    { 收尾统计 }
    procedure Finish;
    procedure SaveLog(const AFileName: string);

    property Collection: TSMCollection read FCollection;
    property CollectionName: string read FCollName;
    property Candidates: TLearnCandidates read FCandidates;
    property CandidateCount: Integer read GetCandidateCount;
    property CurrentIndex: Integer read GetCurrentIndex;
    property AnswerShown: Boolean read FShown;
    property ReviewedCount: Integer read FReviewed;
    property AnswersShown: Integer read FAnswersShown;
    property LapseCount: Integer read FLapses;
    property IncludeNewItems: Boolean read FIncludeNew write FIncludeNew;
    property WriteHistory: Boolean read FWriteHistory write FWriteHistory;
    property WriteDaySub: Boolean read FWriteDaySub write FWriteDaySub;
    property Finished: Boolean read FFinished;
    property SessionLog: TStringList read FLog;
    property QuestionText: string read FCurrentQ;
    property AnswerText: string read FCurrentA;
    function SessionSummary: string;
  end;

{ ====================== 纯逻辑（不建窗口，testlearn 直接测） ================ }

{ SM 5 档 → FSRS 4 档（理由见单元头） }
function SMGradeToFSRS(ASMGrade: Integer): TFSRSGrade;
{ 反查：FSRS 4 档 → SM 5 档里最接近的一档（日志/历史用） }
function FSRSGradeToSM(AGrade: TFSRSGrade): Integer;
function SMGradeName(ASMGrade: Integer): string;

{ 一串 UTF-16 码点 → UTF-8 字符串。界面里的中文（状态栏、收尾页）用它，
  免得源码文件编码 / 系统 CP936 / LCL 的 UTF-8 期望打架。 }
function Utf8Of(const ACodes: array of Word): string;

{ 组件 displayAt → 显示在哪一面 }
function FaceOfDisplayAt(ADisplayAt: Byte; out AOnQuestion, AOnAnswer: Boolean): string;

{ 文本池记录里按 registryId 取正文 }
function TextRecordOf(const ARecs: TSMTextRecords; ARegistryId: Integer): string;

{ 元素记录 Raw → TBytes（ReadSchedInfo 只收 TBytes） }
function RawOf(const AElem: TSMElement): TBytes;

{ 读元素两面正文（多组件用换行拼接） }
function ReadFacesOf(const AElems: TSMElements; ASlot: Integer;
  const ACompon: TBytes; const ARecs: TSMTextRecords;
  out AQuestion, AAnswer: string): Boolean;
function ReadFaces(ACollection: TSMCollection; ASlot: Integer;
  const ACompon: TBytes; const ARecs: TSMTextRecords;
  out AQuestion, AAnswer: string): Boolean;

{ 组件清单（打进日志） }
function ComponentDumpOf(const AElems: TSMElements; ASlot: Integer;
  const ACompon: TBytes): string;
function ComponentDump(ACollection: TSMCollection; ASlot: Integer;
  const ACompon: TBytes): string;

{ 正文 → 单条 HTML（保留 <SPAN class=cloze> 之类，换行变 <br>） }
function LearnTextToHtml(const AText: string): string;

{ 「元素 id → 最后一次复习」索引（id 是 1-based 槽位） }
function BuildLastRepMap(ACollection: TSMCollection): TLastRepEntries;
function LastRepOf(const AMap: TLastRepEntries; AElementId: Integer;
  out AWhen: TDateTime; out ARepNo: Integer): Boolean;

{ 挑选该复习的元素。返回候选数（= Length(ACandidates)）。 }
function SelectDueElements(ACollection: TSMCollection; AToday: TDateTime;
  AIncludeNew: Boolean; out ACandidates: TLearnCandidates): Integer;

{ 一次评分，纯内存：不碰文件。ALastReview=0 表示用 interval 近似 elapsed。 }
function ApplySMGradeAt(const ARec: TBytes; ASMGrade: Integer;
  AToday, ALastReview: TDateTime; out ANewRec: TBytes; out ADescription: string): Boolean;
function ApplySMGrade(const ARec: TBytes; ASMGrade: Integer; AToday: TDateTime;
  out ANewRec: TBytes; out ADescription: string): Boolean;

function ReadFileBytes(const AFileName: string): TBytes;

{ 一次复习落盘：ElementInfo.dat 里换掉一条记录（两阶段写入）。 }
function CommitReview(ACollection: TSMCollection; ASlot: Integer;
  ASMGrade: Integer; AToday, ALastReview: TDateTime;
  out AOldInfo, ANewInfo: TSMSchedInfo; out ADescription, AError: string): Boolean;

{ 追加一条 39 字节 RepetitionHistory 记录（模板取最后一条真实记录） }
function AppendHistoryRecord(ACollection: TSMCollection;
  AElementId, ARepNo: Integer; AWhen: TDateTime; ASMGrade: Integer;
  out AError: string): Boolean;

{ 追加当天 history\<yyyy>\<mm> (<Mon>)\<Mon DD, YYYY>.sub 里的 4 字节元素 id }
function AppendDayHistoryEntry(ACollection: TSMCollection; AElementId: Integer;
  AToday: TDateTime; out APath, AError: string): Boolean;

{ 英文短日期（Nov 30）——不依赖系统 locale }
function ShortEnDate(ADate: TDateTime): string;

var
  LearnForm: TLearnForm;

implementation

{ ============================================================== 小工具 ==== }

function Utf8Of(const ACodes: array of Word): string;
var
  i: Integer;
  c: Word;
begin
  Result := '';
  for i := 0 to High(ACodes) do
  begin
    c := ACodes[i];
    if c < $80 then
      Result := Result + Chr(c)
    else if c < $800 then
      Result := Result + Chr($C0 or (c shr 6)) + Chr($80 or (c and $3F))
    else
      Result := Result + Chr($E0 or (c shr 12)) +
        Chr($80 or ((c shr 6) and $3F)) + Chr($80 or (c and $3F));
  end;
end;

function ReadFileBytes(const AFileName: string): TBytes;
var
  fs: TFileStream;
begin
  Result := nil;
  SetLength(Result, 0);
  if not FileExists(AFileName) then
    Exit;
  fs := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

function IsUtf8Text(const S: string): Boolean;
var
  i, n, k, need: Integer;
  b: Byte;
begin
  Result := True;
  i := 1;
  n := Length(S);
  while i <= n do
  begin
    b := Byte(S[i]);
    if b < $80 then
    begin
      Inc(i);
      Continue;
    end
    else if (b and $E0) = $C0 then
    begin
      need := 1;
      Inc(i);
    end
    else if (b and $F0) = $E0 then
    begin
      need := 2;
      Inc(i);
    end
    else if (b and $F8) = $F0 then
    begin
      need := 3;
      Inc(i);
    end
    else
      Exit(False);
    for k := 1 to need do
    begin
      if i > n then
        Exit(False);
      if (Byte(S[i]) and $C0) <> $80 then
        Exit(False);
      Inc(i);
    end;
  end;
end;

function ToUtf8Text(const S: string): string;
begin
  if S = '' then
    Exit('');
  if IsUtf8Text(S) then
    Result := S
  else
    Result := UTF8Encode(S);
end;

function MonthNameEn(AMonth: Word): string;
const
  MON: array[1..12] of string =
    ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
     'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
begin
  if (AMonth >= 1) and (AMonth <= 12) then
    Result := MON[AMonth]
  else
    Result := '???';
end;

function ShortEnDate(ADate: TDateTime): string;
var
  y, m, d: Word;
begin
  if ADate <= 0 then
    Exit('-');
  DecodeDate(ADate, y, m, d);
  if (m < 1) or (m > 12) then
    Exit('-');
  Result := Format('%s %d', [MonthNameEn(m), d]);
end;

function RawOf(const AElem: TSMElement): TBytes;
begin
  Result := nil;
  SetLength(Result, SM_ELEMENT_SIZE);
  Move(AElem.Raw[0], Result[0], SM_ELEMENT_SIZE);
end;

{ ========================================================= 评分映射 ====== }

function SMGradeToFSRS(ASMGrade: Integer): TFSRSGrade;
begin
  case ASMGrade of
    5: Result := gEasy;    { Bright }
    4: Result := gGood;    { Good   }
    3: Result := gHard;    { Pass   }
    2: Result := gAgain;   { Fail   }
  else
    Result := gAgain;      { Bad(1) 以及越界值：当遗忘处理 }
  end;
end;

function FSRSGradeToSM(AGrade: TFSRSGrade): Integer;
begin
  case AGrade of
    gEasy: Result := SM_GRADE_BRIGHT;
    gGood: Result := SM_GRADE_GOOD;
    gHard: Result := SM_GRADE_PASS;
  else
    Result := SM_GRADE_FAIL;
  end;
end;

function SMGradeName(ASMGrade: Integer): string;
begin
  case ASMGrade of
    5: Result := 'Bright';
    4: Result := 'Good';
    3: Result := 'Pass';
    2: Result := 'Fail';
    1: Result := 'Bad';
  else
    Result := 'grade' + IntToStr(ASMGrade);
  end;
end;

function FaceOfDisplayAt(ADisplayAt: Byte; out AOnQuestion, AOnAnswer: Boolean): string;
begin
  AOnQuestion := False;
  AOnAnswer := False;
  case ADisplayAt of
    LEARN_Q_DISPLAY:
      begin
        AOnQuestion := True;
        Result := 'question(255)';
      end;
    LEARN_A_DISPLAY:
      begin
        AOnAnswer := True;
        Result := 'answer(223)';
      end;
  else
    { 其它 displayAt（原版还有 251/219 之类的组合）：两面都放，宁可多显示 }
    AOnQuestion := True;
    AOnAnswer := True;
    Result := Format('both(%d)', [ADisplayAt]);
  end;
end;

{ ======================================================= 正文 / 组件 ===== }

function TextRecordOf(const ARecs: TSMTextRecords; ARegistryId: Integer): string;
var
  i: Integer;
begin
  Result := '';
  if ARegistryId <= 0 then
    Exit;
  for i := 0 to High(ARecs) do
    if ARecs[i].A = ARegistryId then
      Exit(ARecs[i].Text);
end;

function LearnTextToHtml(const AText: string): string;
var
  body: string;
begin
  body := ToUtf8Text(AText);
  body := StringReplace(body, #13#10, #10, [rfReplaceAll]);
  body := StringReplace(body, #13, #10, [rfReplaceAll]);
  body := StringReplace(body, #0, '', [rfReplaceAll]);
  if Trim(body) = '' then
    Exit('<html><body><p style="color:#808080">(no text component)</p></body></html>');

  if Pos('<', body) > 0 then
  begin
    { 正文自带标记（cloze 的 <SPAN class=cloze> 就是这种）：换行仍要变 <br>，
      否则几段会塌成一行。 }
    body := StringReplace(body, #10, '<br>', [rfReplaceAll]);
    if Pos('<html', LowerCase(body)) > 0 then
      Result := body
    else
      Result := '<html><head><style type="text/css">' +
        'body{font-family:"Segoe UI";font-size:11pt}' +
        '.cloze{color:#C00000;font-weight:bold}' +
        '.clozed{color:#006400;font-weight:bold}' +
        '</style></head><body><div>' + body + '</div></body></html>';
    Exit;
  end;

  body := StringReplace(body, '&', '&amp;', [rfReplaceAll]);
  body := StringReplace(body, '<', '&lt;', [rfReplaceAll]);
  body := StringReplace(body, '>', '&gt;', [rfReplaceAll]);
  body := StringReplace(body, #10, '<br>', [rfReplaceAll]);
  Result := '<html><head><style type="text/css">' +
    'body{font-family:"Segoe UI";font-size:11pt}' +
    '</style></head><body><p>' + body + '</p></body></html>';
end;

function ReadFacesOf(const AElems: TSMElements; ASlot: Integer;
  const ACompon: TBytes; const ARecs: TSMTextRecords;
  out AQuestion, AAnswer: string): Boolean;
var
  g: TSMComponentGroup;
  k: Integer;
  s: string;
  onQ, onA: Boolean;
begin
  AQuestion := '';
  AAnswer := '';
  Result := False;
  if (ASlot < 1) or (ASlot > Length(AElems)) then
    Exit;
  if AElems[ASlot - 1].ComponPos < 0 then
    Exit;
  if Length(ACompon) = 0 then
    Exit;
  if not ParseGroup(ACompon, AElems[ASlot - 1].ComponPos, g) then
    Exit;

  Result := True;
  for k := 0 to High(g.Components) do
  begin
    if g.Components[k].TypeHeader <> LEARN_HTML_TYPE then
      Continue;
    s := TextRecordOf(ARecs, g.Components[k].RegistryId);
    if Trim(s) = '' then
      Continue;
    FaceOfDisplayAt(g.Components[k].DisplayAt, onQ, onA);
    if onQ then
    begin
      if AQuestion <> '' then
        AQuestion := AQuestion + #10 + s
      else
        AQuestion := s;
    end;
    if onA then
    begin
      if AAnswer <> '' then
        AAnswer := AAnswer + #10 + s
      else
        AAnswer := s;
    end;
  end;
end;

function ReadFaces(ACollection: TSMCollection; ASlot: Integer;
  const ACompon: TBytes; const ARecs: TSMTextRecords;
  out AQuestion, AAnswer: string): Boolean;
begin
  AQuestion := '';
  AAnswer := '';
  if ACollection = nil then
    Exit(False);
  Result := ReadFacesOf(ACollection.Elements, ASlot, ACompon, ARecs, AQuestion, AAnswer);
end;

function ComponentDumpOf(const AElems: TSMElements; ASlot: Integer;
  const ACompon: TBytes): string;
var
  g: TSMComponentGroup;
  k: Integer;
  face: string;
  onQ, onA: Boolean;
begin
  Result := '';
  if (ASlot < 1) or (ASlot > Length(AElems)) then
  begin
    Result := 'slot out of range';
    Exit;
  end;
  if not ParseGroup(ACompon, AElems[ASlot - 1].ComponPos, g) then
  begin
    Result := Format('ParseGroup failed at componPos=%d', [AElems[ASlot - 1].ComponPos]);
    Exit;
  end;
  Result := Format('group@%d layout=%s count=%d slot=%d',
    [g.Pos, g.Layout, Length(g.Components), g.Slot]);
  for k := 0 to High(g.Components) do
  begin
    face := FaceOfDisplayAt(g.Components[k].DisplayAt, onQ, onA);
    Result := Result + Format(' | #%d %s dispAt=%d %s regId=%d geom=%d,%d %dx%d',
      [k, g.Components[k].TypeName, g.Components[k].DisplayAt, face,
       g.Components[k].RegistryId, g.Components[k].Left, g.Components[k].Top,
       g.Components[k].Width, g.Components[k].Height]);
  end;
end;

function ComponentDump(ACollection: TSMCollection; ASlot: Integer;
  const ACompon: TBytes): string;
begin
  if ACollection = nil then
    Exit('');
  Result := ComponentDumpOf(ACollection.Elements, ASlot, ACompon);
end;

{ ================================================= 重复历史 / 到期计算 ==== }

procedure SortLastReps(var A: TLastRepEntries);
var
  gap, i, j: Integer;
  t: TLastRepEntry;

  function KeyLess(const L, R: TLastRepEntry): Boolean;
  begin
    if L.ElementId <> R.ElementId then
      Result := L.ElementId < R.ElementId
    else
      Result := L.When < R.When;
  end;

begin
  gap := Length(A) div 2;
  while gap > 0 do
  begin
    for i := gap to High(A) do
    begin
      t := A[i];
      j := i;
      while (j >= gap) and KeyLess(t, A[j - gap]) do
      begin
        A[j] := A[j - gap];
        Dec(j, gap);
      end;
      A[j] := t;
    end;
    gap := gap div 2;
  end;
end;

function BuildLastRepMap(ACollection: TSMCollection): TLastRepEntries;
var
  reps: TSMRepetitions;
  i, n: Integer;
begin
  Result := nil;
  SetLength(Result, 0);
  if ACollection = nil then
    Exit;
  reps := ACollection.RepetitionHistory;
  SetLength(Result, Length(reps));
  n := 0;
  for i := 0 to High(reps) do
  begin
    if reps[i].ElementId <= 0 then
      Continue;
    if reps[i].When <= 0 then
      Continue;
    Result[n].ElementId := reps[i].ElementId;
    Result[n].When := reps[i].When;
    Result[n].RepNo := reps[i].Rep;
    Inc(n);
  end;
  SetLength(Result, n);
  SortLastReps(Result);
end;

function LastRepOf(const AMap: TLastRepEntries; AElementId: Integer;
  out AWhen: TDateTime; out ARepNo: Integer): Boolean;
var
  lo, hi, mid, i: Integer;
begin
  Result := False;
  AWhen := 0;
  ARepNo := 0;
  if Length(AMap) = 0 then
    Exit;
  lo := 0;
  hi := High(AMap);
  while lo <= hi do
  begin
    mid := (lo + hi) div 2;
    if AMap[mid].ElementId < AElementId then
      lo := mid + 1
    else
      hi := mid - 1;
  end;
  i := lo;
  while (i <= High(AMap)) and (AMap[i].ElementId = AElementId) do
  begin
    if (not Result) or (AMap[i].When > AWhen) then
    begin
      AWhen := AMap[i].When;
      ARepNo := AMap[i].RepNo;
      Result := True;
    end;
    Inc(i);
  end;
end;

{ 学习队列排序（P10，2026-12-03 改）
  主键 = info\priority.sub 里的位置：原版 Learn 队列按发布顺序出队，Item 与
  Topic **混排**，不按类型分组。不在队列里的元素排最后。
  主键相同（或都没有位置）时才退回旧口径：Contents 深度优先序、reps 多的先、
  槽位小的先 —— 只是为了让「队列没重建、priority.sub 缺元素」时仍然确定性。 }
procedure SortCandidates(var A: TLearnCandidates);
var
  i, j: Integer;
  t: TLearnCandidate;

  function Less(const L, R: TLearnCandidate): Boolean;
  begin
    if L.PrioPos <> R.PrioPos then
    begin
      if L.PrioPos = 0 then
        Exit(False);                 { 不在 priority.sub 里 -> 最后 }
      if R.PrioPos = 0 then
        Exit(True);
      Exit(L.PrioPos < R.PrioPos);   { 位置 1 = 最优先 }
    end;
    if L.TreeOrder <> R.TreeOrder then
      Exit(L.TreeOrder < R.TreeOrder);
    if L.Reps <> R.Reps then
      Exit(L.Reps > R.Reps);
    Result := L.Slot < R.Slot;
  end;

begin
  for i := 1 to High(A) do
  begin
    t := A[i];
    j := i - 1;
    while (j >= 0) and Less(t, A[j]) do
    begin
      A[j + 1] := A[j];
      Dec(j);
    end;
    A[j + 1] := t;
  end;
end;

{ info\priority.sub 的 int32 数组（0-based，[0] = 最高优先级）。
  读不到时返回空数组 + False —— 调用方退化成"没有优先级信息"，不报错。 }
function LoadPrioOrder(const ARoot: string; out AIds: TIntArray): Boolean;
var
  path: string;
  st: TFileStream;
  n: Integer;
begin
  SetLength(AIds, 0);
  Result := False;
  path := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'priority.sub';
  if not FileExists(path) then
    Exit;
  try
    st := TFileStream.Create(path, fmOpenRead or fmShareDenyNone);
    try
      n := st.Size div SizeOf(LongInt);
      SetLength(AIds, n);
      if n > 0 then
        st.ReadBuffer(AIds[0], n * SizeOf(LongInt));
    finally
      st.Free;
    end;
    Result := True;
  except
    SetLength(AIds, 0);
    Result := False;
  end;
end;

function SelectDueElements(ACollection: TSMCollection; AToday: TDateTime;
  AIncludeNew: Boolean; out ACandidates: TLearnCandidates): Integer;
var
  els: TSMElements;
  conts: TSMContents;
  order: TIntArray;
  prio: TIntArray;
  treeIdx: array of Integer;
  prioPos: array of Integer;
  map: TLastRepEntries;
  i, n, slot: Integer;
  info: TSMSchedInfo;
  rec: TBytes;
  last, nextDue: TDateTime;
  repNo: Integer;
  todayInt: Integer;
  c: TLearnCandidate;
begin
  SetLength(ACandidates, 0);
  if ACollection = nil then
    Exit(0);
  els := ACollection.Elements;
  if Length(els) = 0 then
    Exit(0);

  conts := ACollection.Contents;
  order := FlattenTree(conts);
  SetLength(treeIdx, Length(els) + 1);
  for i := 0 to High(treeIdx) do
    treeIdx[i] := Length(order) + i;      { 不在树里的元素排后面 }
  for i := 0 to High(order) do
    if (order[i] >= 1) and (order[i] < Length(treeIdx)) then
      treeIdx[order[i]] := i;

  { P10：priority.sub 的 1-based 位置（0 = 不在队列里），用作队列主排序键 }
  LoadPrioOrder(ACollection.Root, prio);
  SetLength(prioPos, Length(els) + 1);
  for i := 0 to High(prioPos) do
    prioPos[i] := 0;
  for i := 0 to High(prio) do
    if (prio[i] >= 1) and (prio[i] <= High(els)) then
      prioPos[prio[i]] := i + 1;

  map := BuildLastRepMap(ACollection);
  todayInt := Trunc(AToday);

  n := 0;
  for i := 0 to High(els) do
  begin
    slot := i + 1;
    { P10：Topic 与 Item 一样进 Learn 队列（原版 Learn 同时过两类）。
      例外：Done 过的 Topic 不进 —— 原版 Done 写 +1=2、reps/interval 清 0，
      这里用「reps=0 且 interval=0」做兼容判据（见 P0_SCHED_WRITEBACK.md §1）。 }
    if (els[i].ElementType <> SM_TYPE_ITEM) and
       (els[i].ElementType <> SM_TYPE_TOPIC) then
      Continue;
    if els[i].TitleId = -1 then
      Continue;                            { 空槽 / 已删除 }

    rec := RawOf(els[i]);
    info := ReadSchedInfo(rec);
    { P9 退役判据，与 smoutstanding.EvaluateSlot 同口径：
      1) +1 = 2 是原版 Done 的退役标记（2026-12-03 原版两轮 Done 的逐字节
         diff 定死；最可靠，优先用它）；
      2) 旧数据兼容：Done 在还没写 +1 的版本里留下 reps=0 且 interval=0，
         此时若 +1 <> 0（已排程过）就当退役。
      +1 = 0 的 pending 元素是「新建还没学」，不能当退役 —— 这也是不能只用
      reps=0 且 interval=0 的原因（会把新 Topic 误杀）。 }
    if rec[LEARN_EI_STATUS] = LEARN_STATUS_RETIRED then
      Continue;
    if (info.Reps <= 0) and (info.Interval <= 0) and
       (rec[LEARN_EI_STATUS] <> 0) then
      Continue;
    if (info.Reps <= 0) and (not AIncludeNew) then
      Continue;                            { 任务书：只要 reps > 0 }

    { 「上次复习」用元素记录 +20（原版口径：到期 = +20 + interval，见
      TOPIC_BOUNDARY_CONDITIONS.md §2.1 与 smworkload.BuildTodayQueue）。
      2026-12-03（P10）：旧代码优先用 RepetitionHistory 里该元素的**最大 When**，
      当 +20 与历史最后一行不一致时（例如外部工具只回填了 +20）会把已到期元素
      判成未到期 —— testworkflow2 的 extract Topic 就是这样被漏掉的。
      历史只在 +20 为 0（没有记录）时当后备。 }
    last := info.Created;
    repNo := 0;
    if last <= 0 then
      if not LastRepOf(map, slot, last, repNo) then
        last := 0;

    if last > 0 then
      nextDue := last + info.Interval
    else
      nextDue := 0;                      { 0 = 现在就到期 }

    if (nextDue > 0) and (Trunc(nextDue) > todayInt) then
      Continue;                          { 还没到期 }

    c.Slot := slot;
    c.Reps := info.Reps;
    c.Interval := info.Interval;
    c.AF := info.AF;
    c.LastReview := last;
    c.NextDue := nextDue;
    c.TreeOrder := treeIdx[slot];
    c.PrioPos := prioPos[slot];
    c.NewItem := info.Reps <= 0;

    SetLength(ACandidates, n + 1);
    ACandidates[n] := c;
    Inc(n);
  end;

  SortCandidates(ACandidates);
  Result := Length(ACandidates);
end;

{ ========================================================== 评分 / 落盘 == }

function ApplySMGradeAt(const ARec: TBytes; ASMGrade: Integer;
  AToday, ALastReview: TDateTime; out ANewRec: TBytes; out ADescription: string): Boolean;
var
  g: TFSRSGrade;
  inner: string;
begin
  g := SMGradeToFSRS(ASMGrade);
  if ALastReview > 0 then
    Result := ApplyReviewAt(ARec, g, AToday, ALastReview, ANewRec, inner)
  else
    Result := ApplyReview(ARec, g, AToday, ANewRec, inner);
  ADescription := Format('SM %d(%s) -> FSRS %s | %s',
    [ASMGrade, SMGradeName(ASMGrade), GradeName(g), inner]);
end;

function ApplySMGrade(const ARec: TBytes; ASMGrade: Integer; AToday: TDateTime;
  out ANewRec: TBytes; out ADescription: string): Boolean;
begin
  Result := ApplySMGradeAt(ARec, ASMGrade, AToday, 0, ANewRec, ADescription);
end;

function CommitReview(ACollection: TSMCollection; ASlot: Integer;
  ASMGrade: Integer; AToday, ALastReview: TDateTime;
  out AOldInfo, ANewInfo: TSMSchedInfo; out ADescription, AError: string): Boolean;
var
  path: string;
  data: TBytes;
  rec, newRec: TBytes;
  files: TSMFileWrites;
begin
  Result := False;
  ADescription := '';
  AError := '';
  AOldInfo.Reps := 0;
  AOldInfo.Interval := 0;
  AOldInfo.AF := 0;
  AOldInfo.Created := 0;
  AOldInfo.LastReview := 0;
  AOldInfo.HasLastReview := False;
  ANewInfo := AOldInfo;

  if ACollection = nil then
  begin
    AError := 'no collection';
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(ACollection.Root) + 'info' + PathDelim +
    'ElementInfo.dat';
  data := ReadFileBytes(path);
  if Length(data) = 0 then
  begin
    AError := 'cannot read ' + path;
    Exit;
  end;
  if (Length(data) mod SM_ELEMENT_SIZE) <> 0 then
  begin
    AError := Format('ElementInfo.dat size %d is not a multiple of %d',
      [Length(data), SM_ELEMENT_SIZE]);
    Exit;
  end;
  if (ASlot < 1) or (ASlot > Length(data) div SM_ELEMENT_SIZE) then
  begin
    AError := Format('slot %d out of 1..%d', [ASlot, Length(data) div SM_ELEMENT_SIZE]);
    Exit;
  end;

  rec := Copy(data, (ASlot - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  AOldInfo := ReadSchedInfo(rec);
  if not ApplySMGradeAt(rec, ASMGrade, AToday, ALastReview, newRec, ADescription) then
  begin
    AError := ADescription;
    Exit;
  end;
  ANewInfo := ReadSchedInfo(newRec);

  Move(newRec[0], data[(ASlot - 1) * SM_ELEMENT_SIZE], SM_ELEMENT_SIZE);

  SetLength(files, 1);
  files[0].Path := path;
  files[0].Data := data;
  if not CommitFiles(files, AError) then
    Exit;

  Result := True;
end;

function AppendHistoryRecord(ACollection: TSMCollection;
  AElementId, ARepNo: Integer; AWhen: TDateTime; ASMGrade: Integer;
  out AError: string): Boolean;
var
  path: string;
  data, tmpl, rec: TBytes;
  files: TSMFileWrites;
  off, n, i: Integer;
begin
  Result := False;
  AError := '';
  if ACollection = nil then
  begin
    AError := 'no collection';
    Exit;
  end;
  path := IncludeTrailingPathDelimiter(ACollection.Root) + 'info' + PathDelim +
    'RepetitionHistory.dat';
  data := ReadFileBytes(path);
  if (Length(data) > 0) and ((Length(data) mod SM_HISTORY_SIZE) <> 0) then
  begin
    AError := Format('RepetitionHistory.dat size %d is not a multiple of %d',
      [Length(data), SM_HISTORY_SIZE]);
    Exit;
  end;

  { 模板 = 最后一条真实记录（未解字段照抄）；没有历史就用全 0 }
  SetLength(tmpl, SM_HISTORY_SIZE);
  for i := 0 to SM_HISTORY_SIZE - 1 do
    tmpl[i] := 0;
  n := Length(data) div SM_HISTORY_SIZE;
  if n > 0 then
  begin
    off := (n - 1) * SM_HISTORY_SIZE;
    for i := 0 to SM_HISTORY_SIZE - 1 do
      tmpl[i] := data[off + i];
  end;

  try
    rec := BuildHistoryRecord(tmpl, AElementId, ARepNo, AWhen, ASMGrade);
  except
    on E: Exception do
    begin
      AError := E.Message;
      Exit;
    end;
  end;

  if Length(data) = 0 then
    data := rec
  else
  begin
    off := Length(data);
    SetLength(data, off + SM_HISTORY_SIZE);
    Move(rec[0], data[off], SM_HISTORY_SIZE);
  end;

  SetLength(files, 1);
  files[0].Path := path;
  files[0].Data := data;
  Result := CommitFiles(files, AError);
end;

function AppendDayHistoryEntry(ACollection: TSMCollection; AElementId: Integer;
  AToday: TDateTime; out APath, AError: string): Boolean;
var
  root, ydir, found, fname: string;
  y, m, d: Word;
  eng: string;
  sr: TSearchRec;
  data, entry: TBytes;
  files: TSMFileWrites;
begin
  Result := False;
  APath := '';
  AError := '';
  if ACollection = nil then
  begin
    AError := 'no collection';
    Exit;
  end;
  DecodeDate(AToday, y, m, d);
  root := IncludeTrailingPathDelimiter(ACollection.Root) + 'history' + PathDelim;
  ydir := root + IntToStr(y) + PathDelim;
  if not DirectoryExists(ydir) then
  begin
    AError := 'no history dir for year ' + IntToStr(y) + ' (skipped)';
    Exit;
  end;

  eng := Format('%d (%s)', [m, MonthNameEn(m)]);
  found := '';
  if DirectoryExists(ydir + eng) then
    found := ydir + eng
  else
  begin
    { 系统语言不是英文时目录名会变：取 history\<year> 下唯一以 "<month> (" 开头的目录 }
    if FindFirst(ydir + '*', faDirectory, sr) = 0 then
    try
      repeat
        if (sr.Name = '.') or (sr.Name = '..') then
          Continue;
        if (sr.Attr and faDirectory) = 0 then
          Continue;
        if Pos(IntToStr(m) + ' (', sr.Name) = 1 then
          if found = '' then
            found := ydir + sr.Name;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  end;
  if found = '' then
  begin
    { 跨月后的第一次复习：原版自己会建 "12 (Dec)" 这样的目录，这里照做。
      内容形态（目录名 "<month> (<Mon>)"、文件名 "<Mon DD, YYYY>.sub"）与
      集合里已有的完全一致。 }
    found := ydir + eng;
    try
      if not ForceDirectories(found) then
      begin
        AError := 'cannot create ' + found;
        Exit;
      end;
    except
      on E: Exception do
      begin
        AError := 'cannot create ' + found + ': ' + E.Message;
        Exit;
      end;
    end;
  end;

  fname := ShortEnDate(AToday) + ', ' + IntToStr(y) + '.sub';
  APath := IncludeTrailingPathDelimiter(found) + fname;

  data := ReadFileBytes(APath);
  entry := BuildDayHistoryEntry(AElementId);
  if Length(data) = 0 then
    data := entry
  else
  begin
    SetLength(data, Length(data) + 4);
    Move(entry[0], data[Length(data) - 4], 4);
  end;

  SetLength(files, 1);
  files[0].Path := APath;
  files[0].Data := data;
  Result := CommitFiles(files, AError);
end;

{ ======================================================== TLearnForm ===== }

constructor TLearnForm.CreateNew(AOwner: TComponent; Num: Integer);
begin
  inherited CreateNew(AOwner, Num);
  BuildUi;
end;

procedure TLearnForm.Log(const S: string);
begin
  if FLog <> nil then
    FLog.Add(FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + ' ' + S);
end;

procedure TLearnForm.SetStatus(const S: string);
begin
  if FStatus = nil then
    Exit;
  FStatus.SimplePanel := True;
  FStatus.SimpleText := S;
end;

procedure TLearnForm.BuildUi;
var
  i: Integer;
  b: TButton;
begin
  if FTopBar <> nil then
    Exit;                                 { 幂等：Create 与 CreateNew 两条路都会进来 }

  { 默认值放在这里，两条构造路径都会经过 }
  FIncludeNew := False;                   { 任务书的规则：只排 reps > 0 }
  { 历史默认不写。实测（见 tools/learn_verify_original.py 的两轮对照）：
      写 history + 当天 .sub 之后，原版会把「上次复习」认成今天，然后用它自己的
      算法重算间隔（把我们的 interval=4 显示成 2 days / Dec 03），并且在
      reports\Collecting retention data.txt 里刷一堆 "Element mismatch /
      Negative priority in repetition history"（原版自己标注 can be ignored）。
      不写历史时，原版照 smsched 的结论办事：只读 +16/+28/+34，自己算
      Next = Last + Int —— 状态栏正好是 Dec 05, 2026（= 今天 + 4 天），
      报告也干净。所以调度只写 ElementInfo.dat，历史写入做成可选开关。 }
  FWriteHistory := False;
  FWriteDaySub := False;

  if FLog = nil then
    FLog := TStringList.Create;

  Caption := 'Learn';
  BorderStyle := bsSizeable;
  Position := poScreenCenter;
  ClientWidth := 940;
  ClientHeight := 640;
  Color := clBtnFace;
  Font.Name := 'Segoe UI';
  Font.Height := -12;
  KeyPreview := True;
  OnCreate := @FormCreate;
  OnDestroy := @FormDestroy;
  OnResize := @FormResize;
  OnKeyDown := @FormKeyDown;

  { ---- 顶部评分条 ---- }
  FTopBar := TPanel.Create(Self);
  FTopBar.Parent := Self;
  FTopBar.Name := 'TopBar';
  { LCL 的 TControl.SetName 会顺手把 Caption 设成控件名，面板上就会多出
    "TopBar" 这种字样；显式清掉。 }
  FTopBar.Caption := '';
  FTopBar.BevelOuter := bvNone;
  FTopBar.SetBounds(0, 0, ClientWidth, 46);

  for i := 0 to 4 do
  begin
    b := TButton.Create(Self);
    b.Parent := FTopBar;
    b.Name := 'GradeBtn' + IntToStr(5 - i);
    b.SetBounds(8 + i * 92, 8, 84, 30);
    b.Tag := 5 - i;                       { 5=Bright 4=Good 3=Pass 2=Fail 1=Bad }
    case b.Tag of
      5: b.Caption := 'Bright (5)';
      4: b.Caption := 'Good (4)';
      3: b.Caption := 'Pass (3)';
      2: b.Caption := 'Fail (2)';
    else
      b.Caption := 'Bad (1)';
    end;
    b.OnClick := @GradeButtonClick;
    FGradeButtons[i] := b;
  end;

  FCancelBtn := TButton.Create(Self);
  FCancelBtn.Parent := FTopBar;
  FCancelBtn.Name := 'CancelBtn';
  FCancelBtn.Caption := 'Cancel';
  FCancelBtn.Tag := 0;
  FCancelBtn.SetBounds(8 + 5 * 92 + 24, 8, 84, 30);
  FCancelBtn.OnClick := @CancelButtonClick;

  FCloseBtn := TButton.Create(Self);
  FCloseBtn.Parent := FTopBar;
  FCloseBtn.Name := 'CloseBtn';
  FCloseBtn.Caption := 'Close';
  FCloseBtn.SetBounds(8 + 5 * 92 + 24, 8, 84, 30);
  FCloseBtn.OnClick := @CloseButtonClick;
  FCloseBtn.Visible := False;

  { ---- 主体 ---- }
  FBody := TPanel.Create(Self);
  FBody.Parent := Self;
  FBody.Name := 'Body';
  FBody.Caption := '';
  FBody.BevelOuter := bvNone;
  FBody.SetBounds(0, FTopBar.Height, ClientWidth, 400);

  FQHeader := TPanel.Create(Self);
  FQHeader.Parent := FBody;
  FQHeader.Name := 'QuestionHeader';
  FQHeader.Caption := '';
  FQHeader.BevelOuter := bvNone;
  FQHeader.Color := $00E8E8E8;
  FQHeader.SetBounds(0, 0, ClientWidth, 22);
  FQCaption := TLabel.Create(Self);
  FQCaption.Parent := FQHeader;
  FQCaption.Name := 'QuestionCaption';
  FQCaption.Caption := 'Question   (displayAt = 255)';
  FQCaption.Font.Style := [fsBold];
  FQCaption.SetBounds(8, 4, 600, 18);

  FQHost := TPanel.Create(Self);
  FQHost.Parent := FBody;
  FQHost.Name := 'QuestionHost';
  FQHost.Caption := '';
  FQHost.BevelOuter := bvNone;
  FQHost.BorderStyle := bsSingle;
  FQHost.Color := clWhite;
  FQHost.SetBounds(0, 22, ClientWidth, 300);

  FQHtml := TIpHtmlPanel.Create(Self);
  FQHtml.Name := 'QuestionHtml';
  FQHtml.Parent := FQHost;
  FQHtml.Align := alClient;
  FQHtml.BorderStyle := bsNone;
  FQHtml.BgColor := clWhite;
  FQHtml.TextColor := clBlack;
  FQHtml.MarginWidth := 10;
  FQHtml.MarginHeight := 8;
  FQHtml.ScrollDist := 32;
  FQHtml.AllowTextSelect := True;
  FQHtml.DefaultTypeFace := 'Segoe UI';
  FQHtml.DefaultFontSize := 11;
  FQHtml.SetHtmlFromStr('<html><body><p style="color:#808080">No card.</p></body></html>');

  FDivider := TPanel.Create(Self);
  FDivider.Parent := FBody;
  FDivider.Name := 'Divider';
  FDivider.Caption := '';
  FDivider.BevelOuter := bvNone;
  FDivider.SetBounds(0, 322, ClientWidth, 36);
  FShowAnswerBtn := TButton.Create(Self);
  FShowAnswerBtn.Parent := FDivider;
  FShowAnswerBtn.Name := 'ShowAnswerBtn';
  FShowAnswerBtn.Caption := 'Show Answer  (Enter)';
  FShowAnswerBtn.SetBounds(8, 5, 170, 26);
  FShowAnswerBtn.Default := True;
  FShowAnswerBtn.OnClick := @ShowAnswerButtonClick;

  { 答案展开后"Show Answer"按钮消失，这条提示占它的位置（也说明键盘快捷键） }
  FGradeHint := TLabel.Create(Self);
  FGradeHint.Parent := FDivider;
  FGradeHint.Name := 'GradeHint';
  FGradeHint.Caption := 'Answer shown - click Bright/Good/Pass/Fail/Bad or press 5..1' +
    '   (Enter = Good)';
  FGradeHint.Font.Color := $00606060;
  FGradeHint.SetBounds(10, 10, 620, 18);
  FGradeHint.Visible := False;

  FAHeader := TPanel.Create(Self);
  FAHeader.Parent := FBody;
  FAHeader.Name := 'AnswerHeader';
  FAHeader.Caption := '';
  FAHeader.BevelOuter := bvNone;
  FAHeader.Color := $00E8E8E8;
  FAHeader.SetBounds(0, 358, ClientWidth, 22);
  FACaption := TLabel.Create(Self);
  FACaption.Parent := FAHeader;
  FACaption.Name := 'AnswerCaption';
  FACaption.Caption := 'Answer   (displayAt = 223)';
  FACaption.Font.Style := [fsBold];
  FACaption.SetBounds(8, 4, 600, 18);

  FAHost := TPanel.Create(Self);
  FAHost.Parent := FBody;
  FAHost.Name := 'AnswerHost';
  FAHost.Caption := '';
  FAHost.BevelOuter := bvNone;
  FAHost.BorderStyle := bsSingle;
  FAHost.Color := $00F2FFF2;
  FAHost.SetBounds(0, 380, ClientWidth, 60);

  FAHtml := TIpHtmlPanel.Create(Self);
  FAHtml.Name := 'AnswerHtml';
  FAHtml.Parent := FAHost;
  FAHtml.Align := alClient;
  FAHtml.BorderStyle := bsNone;
  FAHtml.BgColor := $00F2FFF2;
  FAHtml.TextColor := clBlack;
  FAHtml.MarginWidth := 10;
  FAHtml.MarginHeight := 8;
  FAHtml.ScrollDist := 32;
  FAHtml.AllowTextSelect := True;
  FAHtml.DefaultTypeFace := 'Segoe UI';
  FAHtml.DefaultFontSize := 11;
  FAHtml.SetHtmlFromStr('<html><body><p style="color:#808080">(hidden)</p></body></html>');

  { ---- 状态栏 ---- }
  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.Name := 'StatusBar';
  FStatus.SimplePanel := True;
  FStatus.SimpleText := 'Learn - no collection';

  SetAnswerVisible(False);
  Layout;
  Log('ui built');
end;

procedure TLearnForm.Layout;
var
  w, h, qh, divH, hdrH, ah: Integer;
begin
  if (FBody = nil) or (FTopBar = nil) or (FStatus = nil) then
    Exit;
  w := ClientWidth;
  h := ClientHeight - FTopBar.Height - FStatus.Height;
  if h < 140 then
    h := 140;
  FBody.SetBounds(0, FTopBar.Height, w, h);

  divH := FDivider.Height;
  hdrH := FQHeader.Height;

  if FShown then
  begin
    qh := (h * 5) div 10;
    if qh < 120 then
      qh := 120;
    if qh > h - 170 then
      qh := h - 170;
    if qh < 110 then
      qh := 110;
  end
  else
    qh := h - divH;

  ah := h - qh - divH - hdrH;
  if ah < 0 then
    ah := 0;

  FQHeader.SetBounds(0, 0, w, hdrH);
  FQHost.SetBounds(0, hdrH, w, qh - hdrH);
  FDivider.SetBounds(0, qh, w, divH);
  FAHeader.SetBounds(0, qh + divH, w, hdrH);
  FAHost.SetBounds(0, qh + divH + hdrH, w, ah);
  FAHeader.Visible := FShown;
  FAHost.Visible := FShown;
  FShowAnswerBtn.Visible := not FShown;
  if FGradeHint <> nil then
  begin
    FGradeHint.Visible := FShown and (not FFinished);
    FGradeHint.Caption := 'Answer shown - click Bright/Good/Pass/Fail/Bad or press 5..1' +
      '   (Enter = Good)';
  end;

  FCancelBtn.Left := w - FCancelBtn.Width - 8;
  FCloseBtn.Left := FCancelBtn.Left;
end;

procedure TLearnForm.SetGradeEnabled(AValue: Boolean);
var
  i: Integer;
begin
  for i := 0 to High(FGradeButtons) do
    if FGradeButtons[i] <> nil then
      FGradeButtons[i].Enabled := AValue;
end;

procedure TLearnForm.SetAnswerVisible(AValue: Boolean);
begin
  FShown := AValue;
  Layout;
end;

procedure TLearnForm.FormCreate(Sender: TObject);
begin
  if FLog = nil then
    FLog := TStringList.Create;
  BuildUi;                                { CreateNew 那条路可能已经建好了 }
  SetStatus('Learn - no collection');
  Log('LearnForm created');
end;

procedure TLearnForm.FormDestroy(Sender: TObject);
begin
  if FLog <> nil then
    FreeAndNil(FLog);
  FCandidates := nil;
  FElems := nil;
  FRecs := nil;
  FCompon := nil;
  FLastReps := nil;
  FCollection := nil;                     { 集合由调用方拥有 }
end;

procedure TLearnForm.FormResize(Sender: TObject);
begin
  Layout;
end;

procedure TLearnForm.FormKeyDown(Sender: TObject; var AKey: Word; AShift: TShiftState);
begin
  case AKey of
    VK_RETURN, VK_SPACE:
      begin
        if not FShown then
          ShowAnswer
        else
          GradeSM(SM_GRADE_GOOD);         { 答案已看过：Enter = Good }
        AKey := 0;
      end;
    VK_ESCAPE:
      begin
        CancelButtonClick(Self);
        AKey := 0;
      end;
    Ord('1'), Ord('2'), Ord('3'), Ord('4'), Ord('5'):
      begin
        GradeSM(AKey - Ord('0'));         { 5=Bright ... 1=Bad }
        AKey := 0;
      end;
  end;
end;

procedure TLearnForm.GradeButtonClick(Sender: TObject);
begin
  if Sender is TButton then
    GradeSM(TButton(Sender).Tag);
end;

procedure TLearnForm.ShowAnswerButtonClick(Sender: TObject);
begin
  ShowAnswer;
end;

procedure TLearnForm.CancelButtonClick(Sender: TObject);
begin
  Log('cancel pressed');
  Close;
end;

procedure TLearnForm.CloseButtonClick(Sender: TObject);
begin
  Close;
end;

procedure TLearnForm.OpenCollection(const ARoot: string);
begin
  if FCollection <> nil then
  begin
    FCollection.Free;
    FCollection := nil;
  end;
  FCollection := TSMCollection.Create(ARoot);
  StartLearning(FCollection, ExtractFileName(ExcludeTrailingPathDelimiter(ARoot)));
end;

procedure TLearnForm.StartLearning(ACollection: TSMCollection; const AName: string);
var
  n: Integer;
  prioPath: string;
  prioSize: Int64;
  fs: TFileStream;
begin
  if ACollection <> nil then
  begin
    FCollection := ACollection;
    if AName <> '' then
      FCollName := AName
    else
      FCollName := ExtractFileName(ExcludeTrailingPathDelimiter(ACollection.Root));
  end;
  FElems := nil;
  FRecs := nil;
  FCompon := nil;
  FLastReps := nil;
  SetLength(FCandidates, 0);
  FIndex := 0;
  FReviewed := 0;
  FAnswersShown := 0;
  FLapses := 0;
  FStart := Now;
  FFinishTime := 0;
  FFinished := False;
  FCloseBtn.Visible := False;
  FCancelBtn.Visible := True;
  SetGradeEnabled(True);
  SetAnswerVisible(False);

  if FCollection = nil then
  begin
    RenderEmpty('No collection loaded.');
    SetStatus('Learn - no collection');
    Exit;
  end;

  FElems := FCollection.Elements;
  FCompon := FCollection.ComponData;
  FRecs := FCollection.TextPool('Text');
  FLastReps := BuildLastRepMap(FCollection);

  prioPath := IncludeTrailingPathDelimiter(FCollection.Root) + 'info' + PathDelim +
    'priority.sub';
  prioSize := 0;
  if FileExists(prioPath) then
  begin
    fs := TFileStream.Create(prioPath, fmOpenRead or fmShareDenyNone);
    try
      prioSize := fs.Size;
    finally
      fs.Free;
    end;
  end;

  n := SelectDueElements(FCollection, Now, FIncludeNew, FCandidates);

  Log(Format('start collection=%s root=%s', [FCollName, FCollection.Root]));
  Log(Format('elements=%d text_records=%d compon_bytes=%d history_entries=%d',
    [Length(FElems), Length(FRecs), Length(FCompon), Length(FLastReps)]));
  Log(Format('priority.sub=%d bytes (=%d records of 4) -- not used for ordering',
    [prioSize, prioSize div 4]));
  Log(Format('select: include_new=%s -> %d candidate(s) [Item, reps>0, Next<=today]',
    [BoolToStr(FIncludeNew, 'yes', 'no'), n]));
  Caption := Format('Learn - %s - %d card(s)', [FCollName, n]);

  if n = 0 then
  begin
    FFinished := True;
    FFinishTime := Now;
    RenderEmpty('No element is due today. Nothing to learn.');
    SetStatus(Format('Learn - %s - 0 due', [FCollName]));
    Log('select: nothing due, session finished immediately');
    Exit;
  end;

  RenderCurrent;
end;

procedure TLearnForm.RenderEmpty(const AMessage: string);
begin
  FCurrentQ := '';
  FCurrentA := '';
  SetAnswerVisible(False);
  FQCaption.Caption := 'Question';
  FQHtml.SetHtmlFromStr('<html><body><p style="color:#808080">' +
    ToUtf8Text(AMessage) + '</p></body></html>');
  FAHtml.SetHtmlFromStr('<html><body><p style="color:#808080">(hidden)</p></body></html>');
end;

function TLearnForm.DoReview(ASMGrade: Integer): Boolean;
var
  c: TLearnCandidate;
  oldInfo, newInfo: TSMSchedInfo;
  desc, err: string;
  lastRep: TDateTime;
  lastRepNo: Integer;
  historyPath: string;
begin
  Result := False;
  if (FIndex < 0) or (FIndex > High(FCandidates)) then
    Exit;
  c := FCandidates[FIndex];

  lastRep := 0;
  lastRepNo := 0;
  if LastRepOf(FLastReps, c.Slot, lastRep, lastRepNo) then
  begin
    { 用真实的"上次复习"算 elapsed，比 interval 近似更准 }
  end;

  if not CommitReview(FCollection, c.Slot, ASMGrade, Now, lastRep,
    oldInfo, newInfo, desc, err) then
  begin
    Log(Format('grade #%d/%d slot=%d %s -> WRITE FAILED: %s',
      [FIndex + 1, Length(FCandidates), c.Slot, SMGradeName(ASMGrade), err]));
    SetStatus('Write failed: ' + err);
    Exit(False);
  end;

  Log(Format('grade #%d/%d slot=%d %s (last rep %s)',
    [FIndex + 1, Length(FCandidates), c.Slot, SMGradeName(ASMGrade),
     ShortEnDate(lastRep)]));
  Log('  ' + desc);
  Log(Format('  ElementInfo.dat: reps %d->%d  interval %.4g->%.4g d  AF %.6g->%.6g',
    [oldInfo.Reps, newInfo.Reps, oldInfo.Interval, newInfo.Interval,
     oldInfo.AF, newInfo.AF]));

  if FWriteHistory then
  begin
    if AppendHistoryRecord(FCollection, c.Slot, newInfo.Reps, Now, ASMGrade, err) then
      Log(Format('  RepetitionHistory.dat += id=%d rep=%d SMgrade=%d when=%s',
        [c.Slot, newInfo.Reps, ASMGrade, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now)]))
    else
      Log('  RepetitionHistory.dat skipped: ' + err);
  end;

  if FWriteDaySub then
  begin
    if AppendDayHistoryEntry(FCollection, c.Slot, Now, historyPath, err) then
      Log('  day sub += ' + historyPath)
    else
      Log('  day sub skipped: ' + err);
  end;

  Inc(FReviewed);
  if ASMGrade = SM_GRADE_BAD then
    Inc(FLapses);

  { 内存里同步新值，状态栏立刻反映，不必重读整份 ElementInfo.dat }
  FCandidates[FIndex].Reps := newInfo.Reps;
  FCandidates[FIndex].Interval := newInfo.Interval;
  FCandidates[FIndex].AF := newInfo.AF;
  FCandidates[FIndex].LastReview := Now;
  FCandidates[FIndex].NextDue := Now + newInfo.Interval;
  Result := True;
end;

procedure TLearnForm.GradeSM(ASMGrade: Integer);
begin
  if FFinished then
    Exit;
  if (FIndex < 0) or (FIndex > High(FCandidates)) then
    Exit;
  if not DoReview(ASMGrade) then
    Exit;
  NextCard;
end;

procedure TLearnForm.Grade(AGrade: TFSRSGrade);
begin
  GradeSM(FSRSGradeToSM(AGrade));
end;

procedure TLearnForm.NextCard;
begin
  Inc(FIndex);
  if FIndex > High(FCandidates) then
  begin
    FIndex := Length(FCandidates);
    Finish;
    Exit;
  end;
  RenderCurrent;
end;

procedure TLearnForm.RenderCurrent;
var
  c: TLearnCandidate;
  q, a: string;
  dump: string;
  ok: Boolean;
begin
  if (FIndex < 0) or (FIndex > High(FCandidates)) then
  begin
    RenderEmpty('Nothing left.');
    Exit;
  end;
  c := FCandidates[FIndex];

  ok := ReadFacesOf(FElems, c.Slot, FCompon, FRecs, q, a);

  { 问题面兜底：没有 displayAt=255 的组件时退回"第一个 HTML 组件"，
    与原版对老数据（早期元素只有一组组件）的表现一致 }
  if (not ok) or (Trim(q) = '') then
    q := FCollection.ElementBodyBySlot(c.Slot);
  if Trim(a) = '' then
    a := q;

  FCurrentQ := q;
  FCurrentA := a;

  FQCaption.Caption := Format('Question   (displayAt = %d)    slot %d    #%d/%d',
    [LEARN_Q_DISPLAY, c.Slot, FIndex + 1, Length(FCandidates)]);
  FQHtml.SetHtmlFromStr(LearnTextToHtml(FCurrentQ));
  FAHtml.SetHtmlFromStr(LearnTextToHtml(FCurrentA));
  FACaption.Caption := Format('Answer   (displayAt = %d)', [LEARN_A_DISPLAY]);
  SetAnswerVisible(False);
  SetStatus(CardStatusText);
  Caption := Format('Learn - %s - card %d/%d', [FCollName, FIndex + 1,
    Length(FCandidates)]);

  dump := ComponentDumpOf(FElems, c.Slot, FCompon);
  Log(Format('card #%d/%d slot=%d reps=%d int=%.4g AF=%.6g last=%s next=%s new=%s',
    [FIndex + 1, Length(FCandidates), c.Slot, c.Reps, c.Interval, c.AF,
     ShortEnDate(c.LastReview), ShortEnDate(c.NextDue), BoolToStr(c.NewItem, 'yes', 'no')]));
  Log('  components: ' + dump);
  Log(Format('  question=%d bytes  answer=%d bytes  faces_ok=%s',
    [Length(FCurrentQ), Length(FCurrentA), BoolToStr(ok, 'yes', 'no')]));
end;

function TLearnForm.CardStatusText: string;
var
  c: TLearnCandidate;
begin
  if (FIndex < 0) or (FIndex > High(FCandidates)) then
    Exit(Format('Learn - %s', [FCollName]));
  c := FCandidates[FIndex];
  Result := Format('%s %d/%d %s   Int=%s   AF=%s   Last=%s   Next=%s   %d reps',
    [Utf8Of([$7B2C]),                        { 第 }
     FIndex + 1, Length(FCandidates), Utf8Of([$5F20]),   { 张 }
     FloatToStrF(c.Interval, ffGeneral, 4, 0),
     FloatToStrF(c.AF, ffGeneral, 4, 0),
     ShortEnDate(c.LastReview),
     ShortEnDate(c.NextDue),
     c.Reps]);
end;

procedure TLearnForm.ShowQuestion;
begin
  SetAnswerVisible(False);
end;

procedure TLearnForm.ShowAnswer;
begin
  if (FIndex < 0) or (FIndex > High(FCandidates)) then
    Exit;
  SetAnswerVisible(True);
  Inc(FAnswersShown);
  Log(Format('show answer #%d/%d slot=%d', [FIndex + 1, Length(FCandidates),
    FCandidates[FIndex].Slot]));
  FAHtml.SetFocus;
end;

procedure TLearnForm.Finish;
var
  secs, mm, ss: Integer;
  body: string;
begin
  FFinished := True;
  FFinishTime := Now;
  if FFinishTime < FStart then
    FFinishTime := FStart;
  secs := Round((FFinishTime - FStart) * SecsPerDay);
  mm := secs div 60;
  ss := secs mod 60;

  body := '<html><head><style type="text/css">' +
    'body{font-family:"Segoe UI";font-size:11pt}' +
    'h2{font-size:14pt;margin:0 0 8px 0}' +
    'td{padding:2px 14px 2px 0}' +
    '</style></head><body>' +
    '<h2>' + Utf8Of([$590D, $4E60, $5B8C, $6210]) + '</h2>' +      { 复习完成 }
    '<table>' +
    '<tr><td>' + Utf8Of([$590D, $4E60, $5361, $7247]) + '</td><td>' +  { 复习卡片 }
      IntToStr(FReviewed) + ' / ' + IntToStr(Length(FCandidates)) + '</td></tr>' +
    '<tr><td>' + Utf8Of([$7528, $65F6]) + '</td><td>' +                { 用时 }
      Format('%d min %d s (%d s)', [mm, ss, secs]) + '</td></tr>' +
    '<tr><td>' + Utf8Of([$770B, $7B54, $6848]) + '</td><td>' +         { 看答案 }
      IntToStr(FAnswersShown) + '</td></tr>' +
    '<tr><td>Bad</td><td>' + IntToStr(FLapses) + '</td></tr>' +
    '<tr><td>' + Utf8Of([$96C6, $5408]) + '</td><td>' +                { 集合 }
      ToUtf8Text(FCollName) + '</td></tr>' +
    '</table></body></html>';

  SetAnswerVisible(True);
  FACaption.Caption := 'Session finished';
  FAHtml.SetHtmlFromStr(body);
  FQCaption.Caption := 'Learn session finished';
  FQHtml.SetHtmlFromStr('<html><body><p style="color:#606060">' +
    Utf8Of([$672C, $6B21, $5B66, $4E60, $5DF2, $7ED3, $675F]) +       { 本次学习已结束 }
    '</p><p>collection: ' + ToUtf8Text(FCollName) + '</p></body></html>');
  FShowAnswerBtn.Visible := False;
  FCancelBtn.Visible := False;
  FCloseBtn.Visible := True;
  SetGradeEnabled(False);
  SetStatus(Format('Learn - %s - done: %d reviewed in %d s',
    [FCollName, FReviewed, secs]));
  Caption := Format('Learn - %s - finished (%d reviewed)', [FCollName, FReviewed]);
  Log(Format('finish reviewed=%d answers=%d bad=%d elapsed=%d s',
    [FReviewed, FAnswersShown, FLapses, secs]));
end;

function TLearnForm.SessionSummary: string;
var
  secs: Integer;
begin
  if FFinished then
    secs := Round((FFinishTime - FStart) * SecsPerDay)
  else
    secs := Round((Now - FStart) * SecsPerDay);
  Result := Format(
    'collection=%s candidates=%d index=%d reviewed=%d answers=%d bad=%d elapsed=%d s finished=%s',
    [FCollName, Length(FCandidates), FIndex, FReviewed, FAnswersShown, FLapses, secs,
     BoolToStr(FFinished, 'yes', 'no')]);
end;

procedure TLearnForm.SaveLog(const AFileName: string);
var
  fs: TFileStream;
  s: RawByteString;
begin
  if FLog = nil then
    Exit;
  s := UTF8Encode(FLog.Text);
  fs := TFileStream.Create(AFileName, fmCreate);
  try
    if Length(s) > 0 then
      fs.WriteBuffer(s[1], Length(s));
  finally
    fs.Free;
  end;
end;

function TLearnForm.GetCandidateCount: Integer;
begin
  Result := Length(FCandidates);
end;

function TLearnForm.GetCurrentIndex: Integer;
begin
  if Length(FCandidates) = 0 then
    Exit(0);
  if FIndex > High(FCandidates) then
    Exit(Length(FCandidates));
  Result := FIndex + 1;
end;

initialization
  if GetClass('TLearnForm') = nil then
    RegisterClass(TLearnForm);

end.
