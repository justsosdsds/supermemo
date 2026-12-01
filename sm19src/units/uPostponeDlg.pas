unit uPostponeDlg;
{$mode objfpc}{$H+}

{ 推迟复习对话框（对应原版的 Postpone Repetitions，TPostponeDlg）。

  ══════════════════════════════════════════════════════════════════════════
  一、推迟 = 乘百分比，不是加天数（2026-12-01 更正）
  ══════════════════════════════════════════════════════════════════════════
  第七轮在隔离副本上用原版实测（SCHEDULING_ENGINE_LEDGER.md 第四节、
  PRIORITY_POSTPONE_REPORT.md §4.4/§4.5）拿到了真实算法：

      newInterval = interval × (1 + delay% / 100)
      newInterval = min(newInterval, Item/Topic max interval)
      newInterval = max(newInterval, Item/Topic min interval)

  本单元之前实现的是「interval + 天数」，那是按推测写的，已删除。

  两条逐字节实测对账（副本 EXTEST，postpone.ini 默认 item 20% / topic 50%）：

      topic slot 2: interval 1, AF 1.1905 → 1×(1+50%×1.1905/1.2) = 1.496
                                          → 撞下限 min=6      → 6   ✔ 原版 6
      topic slot 3: interval 6, AF 1.6836 → 6×(1+50%×1.6836/1.2) = 10.209
                                          → 10                     ✔ 原版 10

  ══════════════════════════════════════════════════════════════════════════
  二、只写两个字段
  ══════════════════════════════════════════════════════════════════════════
      +16  u16                interval（整数天，见 smsched.SM_INTERVAL_INT_OFFSET）
      +34  6 字节 Real48      倍率 = 新 interval / 旧 interval
  其余 116 个字节逐字节不动 —— 不是事后检查，是按构造只写这两处。
  priority.sub / RepetitionHistory.dat 一个字节都不碰（原版实测也不碰）。

  ══════════════════════════════════════════════════════════════════════════
  三、参数来自 postpone.ini，不来自 sm19settings.ini
  ══════════════════════════════════════════════════════════════════════════
  集合根目录的 postpone.ini（三段式、22 个键）就是本对话框 Parameters /
  Adjust 两页的控件值。读写一律走 smpriority.ReadPostponeSettings /
  WritePostponeSettings / DefaultPostponeSettings，绝不自己解析 ini —— 否则
  单位（百分数 vs 倍数、AF 的 ×1000）迟早两处漂移。

  Delay factor 的界面口径与原版一致：编辑框里是**倍数**（1.2 = ×1.2），右边
  的标签显示等价百分比（20%），postpone.ini 里存的是百分比（20）。编辑框额外
  接受 "20%" 的写法（见 ParseDelayFactor），免得用户猜是倍数还是百分数。

  ══════════════════════════════════════════════════════════════════════════
  四、未解开的过滤条件（显式写进报告，不静默糊弄）
  ══════════════════════════════════════════════════════════════════════════
    * Item/Topic skip postpone（已推迟次数）：计数在 info\RepetitionHistory.dat
      的 TRepHistRecord 里，字段偏移尚未定死；
    * Item/Topic priority（累计延迟百分比）：同一个记录里的 Postpones 字段。
  这两条只读进设置、写进报告，不参与筛选。其余 skip 条件全部生效：
  Skip items/topics、skip interval、item skip FI（读 +48 的 u32）、topic skip AF。

  公式与夹取顺序刻意和 smpriority.AutoPostpone 保持一致（同一套
  TSMPostponeSettings、同一个 Round），两条路径在默认参数下逐条对得上。
}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls,
  ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList,
  Calendar, LCLType, LCLIntf, LResources, IniFiles,
  compat, smactions, smsettings, smcollection, smsched, smnumcodec, smextract,
  smpriority, uElParamDlg;

const
  { 元素记录里本单元只写这两个字段。刻意不引用 uElParamDlg.EP_INTERVAL：
    那个常量（= 34）是第七轮之前的错误定义（把倍率当 interval），这里用
    smsched 里更正过的真值，并且在本单元写成显式常量，避免再被旧名带跑。 }
  PP_INTERVAL = 16;   { u16 interval（天）  = smsched.SM_INTERVAL_INT_OFFSET }
  PP_RATIO    = 34;   { 6B Real48 new/old   = smsched.SM_RATIO_OFFSET }
  PP_FI       = 48;   { **u8** forgetting index，原版默认 10 = smsched.SM_FI_OFFSET
                        2026-12-02 纠正：不是 u32。+49 是原版 Reschedule 的改期标志，
                        按 u32 读会把它算进 FI（0x010A = 266）。 }

  { 编辑框允许的延迟百分比上限（防手滑输入），不是原版约束 }
  PP_MAX_DELAY_PCT = 100000.0;

type
  TPostponeDlg = class(TForm)
    PageControl1: TPageControl;
    Scope: TTabSheet;
    ScopeGroup: TRadioGroup;
    GroupBox1: TGroupBox;
    Label1: TLabel;
    Label11: TLabel;
    BranchScope: TEdit;
    ComboBox1: TComboBox;
    Save: TButton;
    Delete: TButton;
    Default: TButton;
    ChangeBranch: TButton;
    MethodGroup: TRadioGroup;
    RangeEdit: TEdit;
    Parameters: TTabSheet;
    Bevel1: TBevel;
    Bevel2: TBevel;
    Bevel3: TBevel;
    Bevel4: TBevel;
    Label2: TLabel;
    Label3: TLabel;
    Label4: TLabel;
    Label5: TLabel;
    Label6: TLabel;
    ItemDelayPercent: TLabel;
    TopicDelayPercent: TLabel;
    Label12: TLabel;
    Label14: TLabel;
    Label15: TLabel;
    Label16: TLabel;
    PriorityLabel: TLabel;
    Label7: TLabel;
    Label8: TLabel;
    ItemDelayEdit: TEdit;
    TopicDelayEdit: TEdit;
    ItemMaxIntervalEdit: TEdit;
    ItemMinIntervalEdit: TEdit;
    TopicMaxIntervalEdit: TEdit;
    TopicMinIntervalEdit: TEdit;
    SkipItemsBox: TCheckBox;
    SkipTopicsBox: TCheckBox;
    ItemSkipIntervalEdit: TEdit;
    TopicSkipIntervalEdit: TEdit;
    ItemSkipFIEdit: TEdit;
    ItemPriorityEdit: TEdit;
    TopicPriorityEdit: TEdit;
    Edit12: TEdit;
    Edit13: TEdit;
    TopicSkipAFEdit: TEdit;
    RestoreDefaultsBtn: TButton;
    ItemSkipPostponeEdit: TEdit;
    TopicSkipPostponeEdit: TEdit;
    Adjust: TTabSheet;
    ItemModifyByFIBox: TCheckBox;
    TopicModifyByAFBox: TCheckBox;
    SubBranchPostpones: TRadioGroup;
    DelayAllBox: TCheckBox;
    List: TButton;
    ModifyByPriorityCheckBox: TCheckBox;
    Postpone: TButton;
    Simulate: TButton;
    CloseDlg: TButton;
    BitBtn1: TBitBtn;
    procedure CloseDlgClick(Sender: TObject);
    procedure ComboBox1Change(Sender: TObject);
    procedure DefaultClick(Sender: TObject);
    procedure DelayAllBoxClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure ListClick(Sender: TObject);
    procedure MethodGroupClick(Sender: TObject);
    procedure PostponeClick(Sender: TObject);
    procedure RestoreDefaultsBtnClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure ScopeGroupClick(Sender: TObject);
    procedure SimulateClick(Sender: TObject);
    procedure SkipItemsBoxClick(Sender: TObject);
    procedure SkipTopicsBoxClick(Sender: TObject);
  private
    FRoot: string;
    FElemId: Integer;
    FLoaded: Boolean;
    FBusy: Boolean;
    FReport: string;
    FScopeNote: string;
    FSettings: TSMPostponeSettings;
    procedure ApplyDefaults;
    procedure ApplySettingsToControls(const S: TSMPostponeSettings);
    procedure CollectSettings;
    procedure EnableSkipFields;
    function TargetElements(out Ids: TIntArray): Boolean;
    function ComputePostpone(const AIds: TIntArray; AWrite: Boolean; out Log: string): Boolean;
    procedure ShowReport(const S: string);
    function ScopeName: string;
  public
    property Report: string read FReport;
    { 当前生效的推迟参数（postpone.ini 读来的或控件里改的） }
    property Settings: TSMPostponeSettings read FSettings;
    { 核心逻辑（不弹任何对话框），供 PostponeClick / SimulatePostpone / 测试程序共用 }
    function ApplyPostpone(out Log: string): Boolean;
    function SimulatePostpone(out Log: string): Boolean;
    { 从集合根目录的 postpone.ini（读不到就用原版内置默认值）重新装填控件 }
    function LoadSettings: Boolean;
  end;

var
  PostponeDlg: TPostponeDlg;

{ ── 纯函数：延迟百分比的界面文本 <-> 数值 ─────────────────────────────── }
{ "20%" -> 20；"1.2" -> 20（原版口径：编辑框里是倍数）；"20" -> 20；
  "0.5" -> 0.5；"1" -> 0（倍数 1 = 不推迟）。返回 False = 不是数字。 }
function ParseDelayFactor(const S: string; out Pct: Double): Boolean;

{ 20 -> '1.2'（回到原版编辑框里的倍数写法） }
function DelayFactorToText(APct: Double): string;

{ ── 一个元素的推迟判定（不写盘） ────────────────────────────────────────
  与 smpriority.AutoPostpone 里的 PostponeOneElement 同口径：同一套设置、
  同一个公式、同一个夹取顺序。返回 False 表示跳过（Why 写原因）。
  OldInterval / NewInterval 是改写前/后的 interval（单位：天）。 }
function PostponeDecision(const Rec: TBytes; const Settings: TSMPostponeSettings;
  out OldInterval, NewInterval: Double; out Why: string): Boolean;

{ ── 真正干活的那个（不弹窗，测试程序直接调） ────────────────────────────
  按 Settings 把 AIds 里每个元素的 +16 / +34 改写。
  AWrite=False 时只算不写（= Simulate）。只写 +16 和 +34，其余字节不动。 }
function PostponeElements(const ARoot: string; const AIds: TIntArray;
  const Settings: TSMPostponeSettings; AWrite: Boolean; out Log: string): Boolean;

implementation

{$R *.lfm}

{ 静默模式：本单元的 MessageDlg(标题, 正文, 类型, 按钮, 帮助) 统一走这个壳，
  为 True 时不弹出任何窗口，只记 sm19runtime.log。 }
function MessageDlg(const aCaption, aMsg: string; DlgType: TMsgDlgType;
  Buttons: TMsgDlgButtons; HelpCtx: Longint): Integer;
begin
  DlgNote(aCaption, aMsg);
  if SMDlgSilent then
    Result := mrOk
  else
    Result := Dialogs.MessageDlg(aCaption, aMsg, DlgType, Buttons, HelpCtx);
end;

{ ────────────────────────────── 小工具 ─────────────────────────────────── }

function GetWord(const D: TBytes; Off: Integer): Word;
begin
  Result := 0;
  if (Off < 0) or (Off + 2 > Length(D)) then
    Exit;
  Result := Word(D[Off]) or (Word(D[Off + 1]) shl 8);
end;

procedure PutWord(var D: TBytes; Off: Integer; Value: Word);
begin
  if (Off < 0) or (Off + 2 > Length(D)) then
    Exit;
  D[Off] := Byte(Value and $FF);
  D[Off + 1] := Byte((Value shr 8) and $FF);
end;

{ Val 只认 '.' 作小数点（与系统区域设置无关），比 StrToFloat 稳 }
function NumOr(const S: string; ADef: Double): Double;
var
  code: Integer;
  t: string;
begin
  t := Trim(S);
  Result := ADef;
  if t = '' then
    Exit;
  Val(t, Result, code);
  if code <> 0 then
    Result := ADef;
end;

function DelayFactorToText(APct: Double): string;
begin
  Result := FormatFloat('0.###', 1.0 + APct / 100.0);
end;

function ParseDelayFactor(const S: string; out Pct: Double): Boolean;
var
  t: string;
  v: Double;
  code: Integer;
  hasPctSign: Boolean;
begin
  Result := False;
  Pct := 0;
  t := Trim(S);
  if t = '' then
    Exit;
  hasPctSign := False;
  if t[Length(t)] = '%' then
  begin
    hasPctSign := True;
    t := Trim(Copy(t, 1, Length(t) - 1));
  end;
  Val(t, v, code);
  if code <> 0 then
    Exit;
  Result := True;
  if hasPctSign then
    Pct := v
  else if (v >= 1.0) and (v < 2.0) then
    { 原版口径：编辑框里是倍数（1.2 = +20%，1.01 = +1%） }
    Pct := (v - 1.0) * 100.0
  else
    { 2 / 20 / 50 / 0.5 这类按百分比理解（倍数 2.0 = +100% 请写 100%） }
    Pct := v;
  if Pct < 0 then
    Pct := 0;
  if Pct > PP_MAX_DELAY_PCT then
    Pct := PP_MAX_DELAY_PCT;
end;

{ 读一个 info\*.sub（4 字节小端元素 id 数组） }
function ReadSlotFile(const ARoot, AName: string; out Ids: TIntArray): Boolean;
var
  data: TBytes;
  i, n: Integer;
  path: string;
begin
  Result := False;
  SetLength(Ids, 0);
  path := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + AName;
  if not ReadWholeFile(path, data) then
    Exit;
  n := Length(data) div EP_PRIORITY_ENTRY;
  SetLength(Ids, n);
  for i := 0 to n - 1 do
    Ids[i] := GetI32(data, i * EP_PRIORITY_ENTRY);
  Result := n > 0;
end;

{ 待复习队列：Outstanding.sub，或 OutstandingItems.sub ++ OutstandingTopics.sub
  （原版重建时就是简单拼接，见台账第五节）。两个都没有时退化成整条
  priority.sub，并把原因写进 Why。 }
function OutstandingSlots(const ARoot: string; out Ids: TIntArray;
  out Why: string): Boolean;
var
  i: Integer;
  it, tp: TIntArray;
  n, k: Integer;
begin
  Result := False;
  SetLength(Ids, 0);
  Why := '';
  if ReadSlotFile(ARoot, 'Outstanding.sub', Ids) then
    Exit(True);
  if ReadSlotFile(ARoot, 'OutstandingItems.sub', it) and
     ReadSlotFile(ARoot, 'OutstandingTopics.sub', tp) then
  begin
    n := Length(it) + Length(tp);
    SetLength(Ids, n);
    k := 0;
    for i := 0 to High(it) do
    begin
      Ids[k] := it[i];
      Inc(k);
    end;
    for i := 0 to High(tp) do
    begin
      Ids[k] := tp[i];
      Inc(k);
    end;
    Exit(n > 0);
  end;
  { 兜底：整条 priority.sub（= 全部活元素，按队列顺序） }
  if ReadQueue(ARoot, Ids) and (Length(Ids) > 0) then
  begin
    Why := 'info\Outstanding*.sub is missing: the whole priority queue was used ' +
      'as the outstanding set';
    Exit(True);
  end;
  if Length(Ids) = 0 then
    Ids := LiveElementIds(ARoot);
  Why := 'info\Outstanding*.sub and info\priority.sub are missing: ' +
    'all live elements were used';
  Result := Length(Ids) > 0;
end;

{ ─────────────────────── 单个元素的推迟判定 ───────────────────────────── }

function PostponeDecision(const Rec: TBytes; const Settings: TSMPostponeSettings;
  out OldInterval, NewInterval: Double; out Why: string): Boolean;
var
  typ: Byte;
  iv, af, fi, pct: Double;
begin
  Result := False;
  Why := '';
  OldInterval := 0;
  NewInterval := 0;
  if Length(Rec) < SM_ELEMENT_SIZE then
  begin
    Why := Format('short record (%d bytes)', [Length(Rec)]);
    Exit;
  end;
  typ := Rec[EP_TYPE];
  if (typ <> SM_TYPE_ITEM) and (typ <> SM_TYPE_TOPIC) then
  begin
    Why := 'not an item/topic (' + TypeNameOf(typ) + ')';
    Exit;
  end;

  iv := GetWord(Rec, PP_INTERVAL);
  OldInterval := iv;
  af := DecodeAF(BytesOf(Rec, EP_AF, SM_NUM_SIZE));

  if typ = SM_TYPE_ITEM then
  begin
    if Settings.SkipItems then
    begin
      Why := 'Skip items=1';
      Exit;
    end;
    if iv > Settings.ItemSkipInterval then
    begin
      Why := Format('interval %s d > item skip interval %s d',
        [FormatDays(iv), FormatDays(Settings.ItemSkipInterval)]);
      Exit;
    end;
    { +48 u32 Forgeting index（原版默认 10）。字段没写过（0）时按默认 10 算。 }
    fi := Rec[PP_FI];   { 单字节 }
    if fi <= 0 then
      fi := 10;
    if fi < Settings.ItemSkipFI then
    begin
      Why := Format('FI %s < item skip FI %s', [FormatDays(fi),
        FormatDays(Settings.ItemSkipFI)]);
      Exit;
    end;
    pct := Settings.ItemDelay;
    if Settings.ItemModifyByFI then
      { "Modify item delay in proportion to forgetting index"：以默认 FI=10% 归一 }
      pct := pct * fi / 10.0;
    NewInterval := iv * (1 + pct / 100.0);
    if NewInterval > Settings.ItemMaxInterval then
      NewInterval := Settings.ItemMaxInterval;
    if NewInterval < Settings.ItemMinInterval then
      NewInterval := Settings.ItemMinInterval;
  end
  else
  begin
    if Settings.SkipTopics then
    begin
      Why := 'Skip topics=1';
      Exit;
    end;
    if iv > Settings.TopicSkipInterval then
    begin
      Why := Format('interval %s d > topic skip interval %s d',
        [FormatDays(iv), FormatDays(Settings.TopicSkipInterval)]);
      Exit;
    end;
    if (af > 0) and (af < Settings.TopicSkipAF) then
    begin
      Why := Format('A-Factor %.4g < topic skip AF %.4g',
        [af, Settings.TopicSkipAF]);
      Exit;
    end;
    pct := Settings.TopicDelay;
    if Settings.TopicModifyByAF and (af > 0) then
      { "Modify topic delay in proportion to A-Factor"：以默认 AF=1.2 归一 }
      pct := pct * af / 1.2;
    NewInterval := iv * (1 + pct / 100.0);
    if NewInterval > Settings.TopicMaxInterval then
      NewInterval := Settings.TopicMaxInterval;
    if NewInterval < Settings.TopicMinInterval then
      NewInterval := Settings.TopicMinInterval;
  end;

  { 原版 Interval 对话框的硬上限（43800 天） }
  if NewInterval > SMP_MAX_INTERVAL then
    NewInterval := SMP_MAX_INTERVAL;
  if (iv > 0) and (NewInterval <= iv) then
  begin
    Why := Format('no delay (interval %s d -> %s d)',
      [FormatDays(iv), FormatDays(NewInterval)]);
    Exit;
  end;
  Result := True;
end;

{ ─────────────────────────── 批量改写 +16/+34 ─────────────────────────── }

function PostponeElements(const ARoot: string; const AIds: TIntArray;
  const Settings: TSMPostponeSettings; AWrite: Boolean; out Log: string): Boolean;
var
  data: TBytes;
  lines: TStringList;
  i, off, n, candidates, didChange, skipped, unchanged, skippedTop: Integer;
  rec: TBytes;
  oldIv, newIv, dSum, pctSum, maxFound: Double;
  newWord: Integer;
  ratioVal: Double;
  why, err: string;
begin
  Result := False;
  Log := '';
  lines := TStringList.Create;
  try
    if not ReadWholeFile(PathElementInfo(ARoot), data) then
    begin
      Log := 'cannot read ' + PathElementInfo(ARoot);
      Exit;
    end;
    n := Length(data) div SM_ELEMENT_SIZE;
    candidates := 0;
    didChange := 0;
    skipped := 0;
    unchanged := 0;
    dSum := 0;
    pctSum := 0;
    maxFound := 0;

    { MethodGroup = 'Skip the following number of top priority elements' →
      postpone.ini 的 Priority=1 + Priority limit=N：队列最前 N 个不推迟 }
    skippedTop := 0;
    if Settings.PriorityFlag <> 0 then
      skippedTop := Trunc(Settings.PriorityLimit);
    if skippedTop < 0 then
      skippedTop := 0;

    for i := 0 to High(AIds) do
    begin
      if (AIds[i] < 1) or (AIds[i] > n) then
        Continue;
      off := (AIds[i] - 1) * SM_ELEMENT_SIZE;
      rec := BytesOf(data, off, SM_ELEMENT_SIZE);
      if GetI32(rec, EP_TITLEID) = -1 then
        Continue;
      Inc(candidates);
      if i < skippedTop then
      begin
        Inc(skipped);
        lines.Add(Format('#%d  skipped: priority limit (top %d)',
          [AIds[i], skippedTop]));
        Continue;
      end;
      if not PostponeDecision(rec, Settings, oldIv, newIv, why) then
      begin
        Inc(skipped);
        lines.Add(Format('#%d  skipped: %s', [AIds[i], why]));
        Continue;
      end;

      newWord := Round(newIv);
      if newWord < 0 then
        newWord := 0;
      if newWord > 65535 then
        newWord := 65535;
      if newWord = Round(oldIv) then
      begin
        { 四舍五入之后还是原来的天数：没有真正的推迟，不碰字节 }
        Inc(unchanged);
        lines.Add(Format('#%d  interval %s d (unchanged after rounding)',
          [AIds[i], FormatDays(oldIv)]));
        Continue;
      end;

      if oldIv > 0 then
        ratioVal := newWord / oldIv
      else
        ratioVal := 1.0;

      { 只写这两处：+16 u16 interval、+34 6 字节 Real48 倍率 }
      PutWord(data, off + PP_INTERVAL, Word(newWord));
      Put6(data, off + PP_RATIO, EncodeAF(ratioVal));

      Inc(didChange);
      dSum := dSum + (newWord - oldIv);
      if oldIv > 0 then
        pctSum := pctSum + (newWord - oldIv) / oldIv * 100.0;
      if oldIv > maxFound then
        maxFound := oldIv;
      lines.Add(Format('#%d  %-8s interval %s -> %s d  (ratio %.4f)',
        [AIds[i], TypeNameOf(rec[EP_TYPE]), FormatDays(oldIv),
         FormatDays(newWord), ratioVal]));
    end;

    if AWrite then
      Log := Format('postpone: %d candidate(s), %d postponed, %d skipped, ' +
        '%d unchanged', [candidates, didChange, skipped, unchanged])
    else
      Log := Format('simulate (nothing written): %d candidate(s), %d would be ' +
        'postponed, %d skipped, %d unchanged',
        [candidates, didChange, skipped, unchanged]);
    Log := Log + LineEnding + Format(
      'item delay %s%%, topic delay %s%%; item interval %s..%s d, ' +
      'topic interval %s..%s d',
      [FormatFloat('0.##', Settings.ItemDelay),
       FormatFloat('0.##', Settings.TopicDelay),
       FormatDays(Settings.ItemMinInterval), FormatDays(Settings.ItemMaxInterval),
       FormatDays(Settings.TopicMinInterval), FormatDays(Settings.TopicMaxInterval)]);
    if didChange > 0 then
      Log := Log + LineEnding + Format(
        'average delay: %.2f d / %.1f%%; max interval found: %s d',
        [dSum / didChange, pctSum / didChange, FormatDays(maxFound)]);
    Log := Log + LineEnding +
      'note: skip postpone-count / item-priority% checks need the ' +
      'TRepHistRecord layout (info\RepetitionHistory.dat) and are not applied yet';
    Log := Log + LineEnding + lines.Text;

    if not AWrite then
      Exit(True);
    if didChange = 0 then
      Exit(True);
    if not CommitOneFile(PathElementInfo(ARoot), data, err) then
    begin
      Log := 'write failed: ' + err;
      Exit;
    end;
    Result := True;
  finally
    lines.Free;
  end;
end;

{ ──────────────────────────── 对话框实现 ─────────────────────────────── }

function TPostponeDlg.ScopeName: string;
begin
  if (ScopeGroup = nil) or (ScopeGroup.ItemIndex < 0) then
    Exit('All outstanding repetitions');
  Result := ScopeGroup.Items[ScopeGroup.ItemIndex];
end;

procedure TPostponeDlg.FormCreate(Sender: TObject);
begin
  FLoaded := False;
  FBusy := False;
  FReport := '';
  FScopeNote := '';
  FSettings := DefaultPostponeSettings;
  Inc(SuppressActions);
  try
    { 页面上那几组的 Items 都在 .lfm 里按原版写好了（Scope 三项、Method 两项、
      Sub-branch 四项）。第七轮之前的代码把它们覆盖成「Postpone by days」之类，
      那是错的，这里不再覆盖，只在空的时候兜底。 }
    if (MethodGroup <> nil) and (MethodGroup.Items.Count = 0) then
    begin
      MethodGroup.Items.Add('Skip the following number of top priority elements');
      MethodGroup.Items.Add('Skip elements as defined by Parameters (next page)');
    end;
    if (MethodGroup <> nil) and (MethodGroup.ItemIndex < 0) then
      MethodGroup.ItemIndex := 0;
    if (ScopeGroup <> nil) and (ScopeGroup.ItemIndex < 0) then
      ScopeGroup.ItemIndex := 0;
    if (SubBranchPostpones <> nil) and (SubBranchPostpones.ItemIndex < 0) then
      SubBranchPostpones.ItemIndex := 0;
    if ComboBox1 <> nil then
    begin
      if ComboBox1.Items.Count = 0 then
        ComboBox1.Items.Add('(this collection)');
      ComboBox1.ItemIndex := 0;
    end;
    if PriorityLabel <> nil then
      PriorityLabel.Caption := 'Priority (%)';
  finally
    Dec(SuppressActions);
  end;
  ApplyDefaults;
  EnableSkipFields;
end;

{ 原版内置默认值（= smpriority.DefaultPostponeSettings，也就是没有任何
  postpone.ini 时原版对话框给出的那组值：20%/50%、50/100、1/6、
  500/800、FI 6、AF 1.01、postpone 50/100、priority 6/3） }
procedure TPostponeDlg.ApplyDefaults;
begin
  FSettings := DefaultPostponeSettings;
  ApplySettingsToControls(FSettings);
end;

procedure TPostponeDlg.ApplySettingsToControls(const S: TSMPostponeSettings);
begin
  FBusy := True;
  Inc(SuppressActions);
  try
    if ItemDelayEdit <> nil then
    begin
      ItemDelayEdit.Text := DelayFactorToText(S.ItemDelay);
      ItemDelayEdit.Enabled := True;
    end;
    if TopicDelayEdit <> nil then
      TopicDelayEdit.Text := DelayFactorToText(S.TopicDelay);
    if ItemDelayPercent <> nil then
      ItemDelayPercent.Caption := FormatFloat('0.##', S.ItemDelay) + '%';
    if TopicDelayPercent <> nil then
      TopicDelayPercent.Caption := FormatFloat('0.##', S.TopicDelay) + '%';
    if ItemMaxIntervalEdit <> nil then
      ItemMaxIntervalEdit.Text := FormatDays(S.ItemMaxInterval);
    if ItemMinIntervalEdit <> nil then
      ItemMinIntervalEdit.Text := FormatDays(S.ItemMinInterval);
    if TopicMaxIntervalEdit <> nil then
      TopicMaxIntervalEdit.Text := FormatDays(S.TopicMaxInterval);
    if TopicMinIntervalEdit <> nil then
      TopicMinIntervalEdit.Text := FormatDays(S.TopicMinInterval);
    if ItemSkipIntervalEdit <> nil then
      ItemSkipIntervalEdit.Text := FormatDays(S.ItemSkipInterval);
    if TopicSkipIntervalEdit <> nil then
      TopicSkipIntervalEdit.Text := FormatDays(S.TopicSkipInterval);
    if ItemSkipFIEdit <> nil then
      ItemSkipFIEdit.Text := FormatDays(S.ItemSkipFI);
    if TopicSkipAFEdit <> nil then
      TopicSkipAFEdit.Text := FormatFloat('0.###', S.TopicSkipAF);
    if ItemSkipPostponeEdit <> nil then
      ItemSkipPostponeEdit.Text := IntToStr(S.ItemSkipPostpone);
    if TopicSkipPostponeEdit <> nil then
      TopicSkipPostponeEdit.Text := IntToStr(S.TopicSkipPostpone);
    if ItemPriorityEdit <> nil then
      ItemPriorityEdit.Text := FormatDays(S.ItemPriority);
    if TopicPriorityEdit <> nil then
      TopicPriorityEdit.Text := FormatDays(S.TopicPriority);
    if SkipItemsBox <> nil then
      SkipItemsBox.Checked := S.SkipItems;
    if SkipTopicsBox <> nil then
      SkipTopicsBox.Checked := S.SkipTopics;
    if DelayAllBox <> nil then
      DelayAllBox.Checked := S.Dilute;
    if ItemModifyByFIBox <> nil then
      ItemModifyByFIBox.Checked := S.ItemModifyByFI;
    if TopicModifyByAFBox <> nil then
      TopicModifyByAFBox.Checked := S.TopicModifyByAF;
    if ModifyByPriorityCheckBox <> nil then
      ModifyByPriorityCheckBox.Checked := False;
    if SubBranchPostpones <> nil then
    begin
      if (S.SubBranchUse >= 0) and (S.SubBranchUse < SubBranchPostpones.Items.Count) then
        SubBranchPostpones.ItemIndex := S.SubBranchUse;
    end;
    if MethodGroup <> nil then
    begin
      if S.PriorityFlag <> 0 then
        MethodGroup.ItemIndex := 0
      else
        MethodGroup.ItemIndex := 1;
    end;
    if RangeEdit <> nil then
      RangeEdit.Text := FormatDays(S.PriorityLimit);
    if BranchScope <> nil then
      BranchScope.Text := S.Branch;
  finally
    Dec(SuppressActions);
    FBusy := False;
  end;
end;

{ 从控件读回一整组设置（ApplyPostpone / Simulate / Save 之前调） }
procedure TPostponeDlg.CollectSettings;
var
  pct: Double;
begin
  FSettings.Branch := Trim(BranchScope.Text);
  if FSettings.Branch = '' then
    FSettings.Branch := 'Global scope';
  if MethodGroup <> nil then
    FSettings.PriorityFlag := Ord(MethodGroup.ItemIndex = 0);
  if RangeEdit <> nil then
    FSettings.PriorityLimit := NumOr(RangeEdit.Text, FSettings.PriorityLimit);
  if ItemDelayEdit <> nil then
    if ParseDelayFactor(ItemDelayEdit.Text, pct) then
      FSettings.ItemDelay := pct;
  if TopicDelayEdit <> nil then
    if ParseDelayFactor(TopicDelayEdit.Text, pct) then
      FSettings.TopicDelay := pct;
  if ItemMaxIntervalEdit <> nil then
    FSettings.ItemMaxInterval := NumOr(ItemMaxIntervalEdit.Text, FSettings.ItemMaxInterval);
  if ItemMinIntervalEdit <> nil then
    FSettings.ItemMinInterval := NumOr(ItemMinIntervalEdit.Text, FSettings.ItemMinInterval);
  if TopicMaxIntervalEdit <> nil then
    FSettings.TopicMaxInterval := NumOr(TopicMaxIntervalEdit.Text, FSettings.TopicMaxInterval);
  if TopicMinIntervalEdit <> nil then
    FSettings.TopicMinInterval := NumOr(TopicMinIntervalEdit.Text, FSettings.TopicMinInterval);
  if ItemSkipIntervalEdit <> nil then
    FSettings.ItemSkipInterval := NumOr(ItemSkipIntervalEdit.Text, FSettings.ItemSkipInterval);
  if TopicSkipIntervalEdit <> nil then
    FSettings.TopicSkipInterval := NumOr(TopicSkipIntervalEdit.Text, FSettings.TopicSkipInterval);
  if ItemSkipFIEdit <> nil then
    FSettings.ItemSkipFI := NumOr(ItemSkipFIEdit.Text, FSettings.ItemSkipFI);
  if TopicSkipAFEdit <> nil then
    FSettings.TopicSkipAF := NumOr(TopicSkipAFEdit.Text, FSettings.TopicSkipAF);
  if ItemSkipPostponeEdit <> nil then
    FSettings.ItemSkipPostpone := Round(NumOr(ItemSkipPostponeEdit.Text, FSettings.ItemSkipPostpone));
  if TopicSkipPostponeEdit <> nil then
    FSettings.TopicSkipPostpone := Round(NumOr(TopicSkipPostponeEdit.Text, FSettings.TopicSkipPostpone));
  if ItemPriorityEdit <> nil then
    FSettings.ItemPriority := NumOr(ItemPriorityEdit.Text, FSettings.ItemPriority);
  if TopicPriorityEdit <> nil then
    FSettings.TopicPriority := NumOr(TopicPriorityEdit.Text, FSettings.TopicPriority);
  if SkipItemsBox <> nil then
    FSettings.SkipItems := SkipItemsBox.Checked;
  if SkipTopicsBox <> nil then
    FSettings.SkipTopics := SkipTopicsBox.Checked;
  if DelayAllBox <> nil then
    FSettings.Dilute := DelayAllBox.Checked;
  if ItemModifyByFIBox <> nil then
    FSettings.ItemModifyByFI := ItemModifyByFIBox.Checked;
  if TopicModifyByAFBox <> nil then
    FSettings.TopicModifyByAF := TopicModifyByAFBox.Checked;
  if SubBranchPostpones <> nil then
    FSettings.SubBranchUse := SubBranchPostpones.ItemIndex;
  FSettings.Loaded := True;
  { 界面上的百分比标签跟着编辑框走 }
  if ItemDelayPercent <> nil then
    ItemDelayPercent.Caption := FormatFloat('0.##', FSettings.ItemDelay) + '%';
  if TopicDelayPercent <> nil then
    TopicDelayPercent.Caption := FormatFloat('0.##', FSettings.TopicDelay) + '%';
end;

procedure TPostponeDlg.EnableSkipFields;
begin
  Inc(SuppressActions);
  try
    if ItemSkipIntervalEdit <> nil then
      ItemSkipIntervalEdit.Enabled := (SkipItemsBox = nil) or SkipItemsBox.Checked;
    if ItemSkipFIEdit <> nil then
      ItemSkipFIEdit.Enabled := (SkipItemsBox = nil) or SkipItemsBox.Checked;
    if ItemSkipPostponeEdit <> nil then
      ItemSkipPostponeEdit.Enabled := (SkipItemsBox = nil) or SkipItemsBox.Checked;
    if TopicSkipIntervalEdit <> nil then
      TopicSkipIntervalEdit.Enabled := (SkipTopicsBox = nil) or SkipTopicsBox.Checked;
    if TopicSkipAFEdit <> nil then
      TopicSkipAFEdit.Enabled := (SkipTopicsBox = nil) or SkipTopicsBox.Checked;
    if TopicSkipPostponeEdit <> nil then
      TopicSkipPostponeEdit.Enabled := (SkipTopicsBox = nil) or SkipTopicsBox.Checked;
  finally
    Dec(SuppressActions);
  end;
end;

function TPostponeDlg.LoadSettings: Boolean;
var
  C: TSMCollection;
  msg: string;
begin
  Result := False;
  FSettings := DefaultPostponeSettings;
  FScopeNote := '';
  if FRoot = '' then
  begin
    ApplySettingsToControls(FSettings);
    Exit;
  end;
  C := TSMCollection.Create(FRoot);
  try
    { ReadPostponeSettings 在找不到/读不了 postpone.ini 时会先装内置默认值，
      再把原因放进 msg；所以这里 False 不是错误，只是「用默认值」。 }
    Result := ReadPostponeSettings(C, FSettings, msg);
    FScopeNote := msg;
  finally
    C.Free;
  end;
  ApplySettingsToControls(FSettings);
end;

procedure TPostponeDlg.FormShow(Sender: TObject);
var
  rec: TBytes;
  Err: string;
  iv: Double;
begin
  StripSyntheticViewer(Self);
  FRoot := DlgRoot;
  FElemId := DlgElementId;
  FLoaded := False;
  if FRoot = '' then
  begin
    ShowReport('No collection found.' + LineEnding +
      'Start the app with --open=<collection> or set SMDlgRoot.');
    Exit;
  end;
  if not ReadElementRec(FRoot, FElemId, rec, Err) then
  begin
    ShowReport(Format('Element %d: %s', [FElemId, Err]));
    Exit;
  end;
  { 字段更正后：interval 在 +16（u16），不在 +34（那是倍率） }
  iv := GetWord(rec, PP_INTERVAL);
  FLoaded := True;
  LoadSettings;
  { 原版的这个窗口默认停在 Scope 页（Postpone / Simulate / List 都在那儿） }
  if (PageControl1 <> nil) and (Scope <> nil) then
    PageControl1.ActivePage := Scope;
  { 重建的 .lfm 里 PageControl1 铺满客户区，把底部动作按钮盖住了；
    这里给它让出 44px，动作按钮就能看见了（行为不变，只是布局）。 }
  if (PageControl1 <> nil) and (Postpone <> nil) then
  begin
    PageControl1.Align := alNone;
    PageControl1.SetBounds(0, 0, ClientWidth, Max(80, ClientHeight - 44));
    Postpone.SetBounds(8, ClientHeight - 36, 96, 28);
    Simulate.SetBounds(112, ClientHeight - 36, 96, 28);
    List.SetBounds(216, ClientHeight - 36, 96, 28);
    CloseDlg.SetBounds(320, ClientHeight - 36, 96, 28);
    BitBtn1.SetBounds(424, ClientHeight - 36, 96, 28);
    Postpone.Visible := True;
    Simulate.Visible := True;
    List.Visible := True;
    CloseDlg.Visible := True;
    BitBtn1.Visible := True;
    Postpone.BringToFront;
    Simulate.BringToFront;
    List.BringToFront;
    CloseDlg.BringToFront;
    BitBtn1.BringToFront;
  end;
  ShowReport(Format('collection: %s' + LineEnding +
    'element %d   type %s   interval %s d',
    [FRoot, FElemId, TypeNameOf(rec[EP_TYPE]), FormatDays(iv)]));
  EnableSkipFields;
end;

procedure TPostponeDlg.ShowReport(const S: string);
begin
  FReport := S;
  if Label1 <> nil then
    Label1.Hint := S;
  if Caption <> '' then
    Caption := 'Postpone';
end;

procedure TPostponeDlg.ScopeGroupClick(Sender: TObject);
var
  ids: TIntArray;
begin
  if not FLoaded then
    Exit;
  if TargetElements(ids) then
    ShowReport(Format('scope: %s -> %d element(s)', [ScopeName, Length(ids)]))
  else
    ShowReport(Format('scope: %s -> no elements', [ScopeName]));
end;

{ 推迟作用范围 -> 元素 id 列表（原版 Scope 三项，见 .lfm ScopeGroup） }
function TPostponeDlg.TargetElements(out Ids: TIntArray): Boolean;
var
  C: TSMCollection;
  seen: array of Boolean;
  why: string;
  i, k, maxId: Integer;
begin
  Result := False;
  SetLength(Ids, 0);
  FScopeNote := '';
  if not FLoaded then
    Exit;
  if (ScopeGroup = nil) or (ScopeGroup.ItemIndex = 0) then
  begin
    { 0 = All outstanding repetitions（原版默认）。DelayAllBox 勾上就是
      postpone.ini 的 Dilute=1「Include elements that are not outstanding」}
    if (DelayAllBox <> nil) and DelayAllBox.Checked then
    begin
      if not ReadQueue(FRoot, Ids) then
        Ids := LiveElementIds(FRoot);
      FScopeNote := 'Include non-outstanding (Dilute=1): the whole priority queue';
    end
    else
    begin
      why := '';
      if not OutstandingSlots(FRoot, Ids, why) then
        SetLength(Ids, 0);
      if why <> '' then
        FScopeNote := why;
    end;
  end
  else if ScopeGroup.ItemIndex = 1 then
  begin
    { 1 = Selected branch or category：contents.dat 里的子树；没有子树时退化成单个元素 }
    C := TSMCollection.Create(FRoot);
    try
      if C.Load then
        Ids := C.ChildrenOf(FElemId);
    finally
      C.Free;
    end;
    if Length(Ids) = 0 then
    begin
      SetLength(Ids, 1);
      Ids[0] := FElemId;
      FScopeNote := 'the current element has no children: only that element';
    end;
  end
  else
  begin
    { 2 = Current browser：本复刻没有把浏览器选区接进对话框，保守地只推迟当前
      元素（绝不在用户不知情时改动整条队列）。 }
    SetLength(Ids, 1);
    Ids[0] := FElemId;
    FScopeNote := 'the browser selection is not wired into this dialog yet: ' +
      'only the current element is postponed';
  end;
  { 同一个 id 可能重复出现（outstanding 文件里偶尔有），去重保序 ——
    否则同一条记录会被改写两次 }
  if Length(Ids) > 1 then
  begin
    maxId := 0;
    for i := 0 to High(Ids) do
      if Ids[i] > maxId then
        maxId := Ids[i];
    SetLength(seen, maxId + 1);
    k := 0;
    for i := 0 to High(Ids) do
      if (Ids[i] >= 1) and (Ids[i] <= maxId) and (not seen[Ids[i]]) then
      begin
        seen[Ids[i]] := True;
        Ids[k] := Ids[i];
        Inc(k);
      end;
    SetLength(Ids, k);
  end;
  Result := Length(Ids) > 0;
end;

function TPostponeDlg.ComputePostpone(const AIds: TIntArray; AWrite: Boolean;
  out Log: string): Boolean;
begin
  CollectSettings;
  Result := PostponeElements(FRoot, AIds, FSettings, AWrite, Log);
  if FScopeNote <> '' then
    Log := 'scope note: ' + FScopeNote + LineEnding + Log;
end;

function TPostponeDlg.ApplyPostpone(out Log: string): Boolean;
var
  ids: TIntArray;
begin
  Result := False;
  Log := '';
  if not FLoaded then
  begin
    Log := 'No element loaded. ' + FReport;
    Exit;
  end;
  if not TargetElements(ids) then
  begin
    Log := 'Scope produced no elements.';
    Exit;
  end;
  Result := ComputePostpone(ids, True, Log);
  ShowReport(Log);
end;

function TPostponeDlg.SimulatePostpone(out Log: string): Boolean;
var
  ids: TIntArray;
begin
  Result := False;
  Log := '';
  if not FLoaded then
  begin
    Log := 'No element loaded. ' + FReport;
    Exit;
  end;
  if not TargetElements(ids) then
  begin
    Log := 'Scope produced no elements.';
    Exit;
  end;
  Result := ComputePostpone(ids, False, Log);
  ShowReport(Log);
end;

procedure TPostponeDlg.PostponeClick(Sender: TObject);
var
  Log: string;
  ok: Boolean;
begin
  ok := ApplyPostpone(Log);
  if ok then
    MessageDlg('Postpone', Log, mtInformation, [mbOK], 0)
  else
    MessageDlg('Postpone', Log, mtError, [mbOK], 0);
end;

procedure TPostponeDlg.SimulateClick(Sender: TObject);
var
  Log: string;
begin
  SimulatePostpone(Log);
  MessageDlg('Simulate (nothing written)', Log, mtInformation, [mbOK], 0);
end;

procedure TPostponeDlg.ListClick(Sender: TObject);
var
  ids: TIntArray;
  i: Integer;
  rec: TBytes;
  Err: string;
  sl: TStringList;
  ini: TIniFile;
  secs: TStringList;
  path: string;
begin
  if not FLoaded then
    Exit;
  sl := TStringList.Create;
  try
    sl.Add('postpone.ini settings sets:');
    path := IncludeTrailingPathDelimiter(FRoot) + SMP_POSTPONE_INI;
    if FileExists(path) then
    begin
      ini := TIniFile.Create(path);
      secs := TStringList.Create;
      try
        ini.ReadSections(secs);
        for i := 0 to secs.Count - 1 do
          if (Length(secs[i]) > 2) and (secs[i][1] = '#') then
            sl.Add('  [' + secs[i] + ']');
      finally
        secs.Free;
        ini.Free;
      end;
    end
    else
      sl.Add('  (none: ' + path + ' is missing, built-in defaults are in use)');
    sl.Add('');
    if not TargetElements(ids) then
    begin
      sl.Add('elements in scope: (none)');
      ShowReport(sl.Text);
      MessageDlg('Postpone: list', sl.Text, mtInformation, [mbOK], 0);
      Exit;
    end;
    sl.Add(Format('elements in scope (%s): %d', [ScopeName, Length(ids)]));
    for i := 0 to High(ids) do
    begin
      if not ReadElementRec(FRoot, ids[i], rec, Err) then
      begin
        sl.Add(Format('  #%d  (%s)', [ids[i], Err]));
        Continue;
      end;
      sl.Add(Format('  #%d  %-8s interval %-6s AF %-8s ordinal %s  %s',
        [ids[i], TypeNameOf(rec[EP_TYPE]),
         FormatDays(GetWord(rec, PP_INTERVAL)),
         FormatFloat('0.000', DecodeAF(BytesOf(rec, EP_AF, SM_NUM_SIZE))),
         FormatFloat('0.###', DecodeOrdinal(BytesOf(rec, EP_ORDINAL, SM_NUM_SIZE))),
         Copy(ElementTitleText(FRoot, GetI32(rec, EP_TITLEID)), 1, 50)]));
    end;
    ShowReport(sl.Text);
    MessageDlg('Postpone: list', sl.Text, mtInformation, [mbOK], 0);
  finally
    sl.Free;
  end;
end;

procedure TPostponeDlg.SaveClick(Sender: TObject);
var
  C: TSMCollection;
  msg: string;
begin
  if FRoot = '' then
  begin
    MessageDlg('Postpone', 'No collection: ' + FReport, mtError, [mbOK], 0);
    Exit;
  end;
  CollectSettings;
  C := TSMCollection.Create(FRoot);
  try
    if WritePostponeSettings(C, FSettings, msg) then
      MessageDlg('Postpone', 'Settings saved to ' +
        IncludeTrailingPathDelimiter(FRoot) + SMP_POSTPONE_INI + LineEnding + msg,
        mtInformation, [mbOK], 0)
    else
      MessageDlg('Postpone', 'Saving postpone.ini failed: ' + msg, mtError, [mbOK], 0);
  finally
    C.Free;
  end;
end;

procedure TPostponeDlg.DefaultClick(Sender: TObject);
begin
  { 原版这个按钮 = 把当前参数存成默认分支设置（[Branches] Def 1），
    也就是写回 postpone.ini 的默认设置集。 }
  SaveClick(Sender);
end;

procedure TPostponeDlg.DeleteClick(Sender: TObject);
var
  ini: TIniFile;
  secs: TStringList;
  i: Integer;
  path: string;
  erased: Boolean;
begin
  { 删掉 postpone.ini 里那个 [#n: <name>] 设置集，然后回到内置默认值 }
  path := IncludeTrailingPathDelimiter(FRoot) + SMP_POSTPONE_INI;
  if FileExists(path) then
  begin
    ini := TIniFile.Create(path);
    secs := TStringList.Create;
    try
      ini.ReadSections(secs);
      erased := False;
      for i := 0 to secs.Count - 1 do
        if (Length(secs[i]) > 2) and (secs[i][1] = '#') then
        begin
          ini.EraseSection(secs[i]);
          erased := True;
          Break;
        end;
      if erased then
        ini.UpdateFile;
    finally
      secs.Free;
      ini.Free;
    end;
  end;
  FSettings := DefaultPostponeSettings;
  ApplySettingsToControls(FSettings);
end;

procedure TPostponeDlg.RestoreDefaultsBtnClick(Sender: TObject);
begin
  ApplyDefaults;
end;

procedure TPostponeDlg.CloseDlgClick(Sender: TObject);
begin
  Close;
end;

procedure TPostponeDlg.MethodGroupClick(Sender: TObject);
begin
  if RangeEdit <> nil then
    RangeEdit.Enabled := (MethodGroup <> nil) and (MethodGroup.ItemIndex = 0);
end;

procedure TPostponeDlg.SkipItemsBoxClick(Sender: TObject);
begin
  EnableSkipFields;
end;

procedure TPostponeDlg.SkipTopicsBoxClick(Sender: TObject);
begin
  EnableSkipFields;
end;

procedure TPostponeDlg.DelayAllBoxClick(Sender: TObject);
begin
  { 这个勾选只影响候选集（Dilute），不应该禁用 Delay factor 编辑框 }
  if ItemDelayEdit <> nil then
    ItemDelayEdit.Enabled := True;
  if TopicDelayEdit <> nil then
    TopicDelayEdit.Enabled := True;
end;

procedure TPostponeDlg.ComboBox1Change(Sender: TObject);
begin
  { 目前只有一个设置集（[1 Settings] Def 1），切换时重新读一遍参数 }
  if FBusy then
    Exit;
  if FRoot <> '' then
    LoadSettings;
end;

initialization
  if GetClass('TPostponeDlg') = nil then
    RegisterClass(TPostponeDlg);

end.
