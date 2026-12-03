unit smpostponedata;
{$mode objfpc}{$H+}

{ 原版推迟设置记录 TPostponeDataC —— 67 字节结构 + postpone.ini 读取。

  ── 证据来源 ─────────────────────────────────────────────────────────────
  AUTOPOSTPONE_BALANCE.md §2.2（Ghidra 静态逆向）：
    * exe 文件偏移 0x4b55dc 的 Delphi RTTI 类名短字符串 TPostponeDataC，
      紧跟 InstanceSize = 0x43 = 67；
    * 字段表在 0x4b5608 起，每项给出字段名与 EndOffset；每项的起始偏移 =
      上一项的 EndOffset，最后一项正好 0x43；
    * 反汇编 FUN_008bc758 里对每个字段的读写偏移与这张表逐个吻合；
    * postpone.ini 的 23 个键与这些字段一一对应（0x41/0x42 的 Modify by FI/AF
      只被 ini 读取与设置合并引用，推迟量计算函数从不读它们）。

  本单元把 67 字节布局**原样**落成 packed record：字段顺序、类型、偏移与
  §2.2 的表逐条一致，`PostponeDataLayoutOk` 会在运行时用 @Field-@Rec 复核
  全部偏移，任何编译器/改动导致的漂移都会被抓到。

  ── 与 smpriority.TSMPostponeSettings 的关系 ────────────────────────────
  那是本工程早先按 postpone.ini 键名造的一份「扁平设置」，用于
  smpriority.AutoPostpone；本单元是**原版记录**的字节级复刻，供
  smautopostpone 的 apmOriginal 模式使用。两者读同一个 ini，测试会逐字段
  对账（见 tools/testautopostpone.pas §1），但本单元多做了原版的两个夹取：
    Item priority  ∈ [0.01, 100]     （0x8bc164 = 0.01，0x8bc13c = 100.0f）
    Topic priority ∈ [0.0001, 100]   （0x8bc170 = 0.0001）
  —— 这正是 §2.4 说的「if v > 100 then v := 100 / if v < 0.01 then v := 0.01」。
}

interface

uses
  Classes, SysUtils, Math, IniFiles;

const
  { 原版 InstanceSize = 0x43 }
  SMPD_SIZE = 67;

  { 字段偏移（RTTI 字段表 + 反汇编读写偏移，逐个吻合） }
  SMPD_ROOT             = $00;  { LongInt  作用域根元素 id }
  SMPD_SCOPE            = $04;  { Byte     postAll/postBranch/postBrowser }
  SMPD_TOPPRIORITY      = $05;  { Byte     Boolean：'Skip the following N top priority' }
  SMPD_RERUN            = $06;  { Byte     Boolean：按优先级线性插值（§2.6） }
  SMPD_SUBSETFILE       = $07;  { Pointer  作用域子集文件（本复刻不持久化） }
  SMPD_SUBBRANCHES      = $0b;  { Byte     'Sub-branch use' }
  SMPD_PRIORITYLIMIT    = $0c;  { Word     'Priority limit' }
  SMPD_DELAYALL         = $0e;  { Byte     'Dilute' = DelayAll }
  SMPD_SIMULATE         = $0f;  { Byte     'Simulate' }
  SMPD_ITEMDELAY        = $10;  { Word     'Item delay'（百分比） }
  SMPD_TOPICDELAY       = $12;  { Word     'Topic delay' }
  SMPD_ITEMMAXINTERVAL  = $14;  { Word     'Item max interval' → 夹 delta }
  SMPD_TOPICMAXINTERVAL = $16;  { Word     'Topic max interval' → 夹 delta }
  SMPD_ITEMMININTERVAL  = $18;  { Word     'Item min interval' → 夹 delta }
  SMPD_TOPICMININTERVAL = $1a;  { Word     'Topic min interval' → 夹 delta }
  SMPD_SKIPITEMS        = $1c;  { Byte     'Skip items' }
  SMPD_SKIPTOPICS       = $1d;  { Byte     'Skip topics' }
  SMPD_ITEMSKIPINTERVAL = $1e;  { LongInt  'Item skip interval' }
  SMPD_TOPICSKIPINTERVAL= $22;  { LongInt  'Topic skip interval' }
  SMPD_ITEMSKIPFI       = $26;  { Byte     'Item skip FI' }
  SMPD_TOPICSKIPAF      = $27;  { Double   'Topic skip AF'（ini 存 ×1000） }
  SMPD_ITEMSKIPPOSTPONE = $2f;  { Byte     'Item skip postpone' }
  SMPD_TOPICSKIPPOSTPONE= $30;  { Byte     'Topic skip postpone' }
  SMPD_ITEMPRIORITYDELAY= $31;  { Double   'Item priority'（队首百分比阈值） }
  SMPD_TOPICPRIORITYDELAY= $39; { Double   'Topic priority' }
  SMPD_ITEMMODIFYBYFI   = $41;  { Byte     'Item modify by FI'（不参与推迟量） }
  SMPD_TOPICMODIFYBYAF  = $42;  { Byte     'Topic modify by AF'（不参与推迟量） }

type
  { 与原版逐字节同构的 67 字节记录。
    SubsetFile 在原版里是一个 Delphi string（32 位指针），这里保留 4 字节
    原样（LongWord，不持有任何托管内存），这样整条记录仍是纯 POD、SizeOf=67。 }
  TPostponeDataC = packed record
    Root: LongInt;               { +0x00 }
    Scope: Byte;                 { +0x04 }
    TopPriority: Byte;           { +0x05 }
    ReRun: Byte;                 { +0x06 }
    SubsetFilePtr: LongWord;     { +0x07 }
    SubBranches: Byte;           { +0x0b }
    PriorityLimit: Word;         { +0x0c }
    DelayAll: Byte;              { +0x0e }
    Simulate: Byte;              { +0x0f }
    ItemDelay: Word;             { +0x10 }
    TopicDelay: Word;            { +0x12 }
    ItemMaxInterval: Word;       { +0x14 }
    TopicMaxInterval: Word;      { +0x16 }
    ItemMinInterval: Word;       { +0x18 }
    TopicMinInterval: Word;      { +0x1a }
    SkipItems: Byte;             { +0x1c }
    SkipTopics: Byte;            { +0x1d }
    ItemSkipInterval: LongInt;   { +0x1e }
    TopicSkipInterval: LongInt;  { +0x22 }
    ItemSkipFI: Byte;            { +0x26 }
    TopicSkipAF: Double;         { +0x27 }
    ItemSkipPostpone: Byte;      { +0x2f }
    TopicSkipPostpone: Byte;     { +0x30 }
    ItemPriorityDelay: Double;   { +0x31 }
    TopicPriorityDelay: Double;  { +0x39 }
    ItemModifyByFI: Byte;        { +0x41 }
    TopicModifyByAF: Byte;       { +0x42 }
  end;

{ 原版对话框在「没有 postpone.ini」时给出的默认值（§2.2 表里的括号值）。 }
function DefaultPostponeDataC: TPostponeDataC;

{ <root>\postpone.ini（不在 info\ 下） }
function PostponeDataPath(const ARoot: string): string;

{ 读 postpone.ini 的第一个 [#n: <name>] 设置节。文件不存在/无节时返回 False，
  D 保持为默认值（与原版「没有文件就用内置默认」一致），Msg 说明原因。 }
function LoadPostponeDataC(const ARoot: string; out D: TPostponeDataC;
  out Section, Msg: string): Boolean;

{ 运行时自检：SizeOf = 67，且每个字段的实际偏移等于上面的常量。
  失败时 Report 里逐条列出（ASCII）。 }
function PostponeDataLayoutOk(out Report: string): Boolean;

{ 按原版 0x8bbfd5 helper 的口径夹取两个优先级阈值（§2.4）。 }
function ClampItemPriorityDelay(V: Double): Double;
function ClampTopicPriorityDelay(V: Double): Double;

implementation

function DefaultPostponeDataC: TPostponeDataC;
begin
  Result := Default(TPostponeDataC);
  { 默认值来自 §2.2 表与 postpone.ini 实测（569 字节那份） }
  Result.Root := 0;
  Result.Scope := 0;
  Result.TopPriority := 0;
  Result.ReRun := 0;
  Result.SubsetFilePtr := 0;
  Result.SubBranches := 1;
  Result.PriorityLimit := 50;
  Result.DelayAll := 0;
  Result.Simulate := 0;
  Result.ItemDelay := 20;
  Result.TopicDelay := 50;
  Result.ItemMaxInterval := 50;
  Result.TopicMaxInterval := 100;
  Result.ItemMinInterval := 1;
  Result.TopicMinInterval := 6;
  Result.SkipItems := 0;
  Result.SkipTopics := 0;
  Result.ItemSkipInterval := 500;
  Result.TopicSkipInterval := 800;
  Result.ItemSkipFI := 6;
  Result.TopicSkipAF := 1.01;
  Result.ItemSkipPostpone := 50;
  Result.TopicSkipPostpone := 100;
  Result.ItemPriorityDelay := 6.0;
  Result.TopicPriorityDelay := 3.0;
  Result.ItemModifyByFI := 1;
  Result.TopicModifyByAF := 1;
end;

function PostponeDataPath(const ARoot: string): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) + 'postpone.ini';
end;

function ClampItemPriorityDelay(V: Double): Double;
begin
  if V <> V then
    V := 0.01;
  if V > 100.0 then
    V := 100.0;
  if V < 0.01 then
    V := 0.01;
  Result := V;
end;

function ClampTopicPriorityDelay(V: Double): Double;
begin
  if V <> V then
    V := 0.0001;
  if V > 100.0 then
    V := 100.0;
  if V < 0.0001 then
    V := 0.0001;
  Result := V;
end;

{ 取第一个节名以 '#' 开头的节（原版 [#1: Last postpone] 那种）。 }
function FirstHashSection(ini: TIniFile; out Section: string): Boolean;
var
  secs: TStringList;
  i: Integer;
begin
  Result := False;
  Section := '';
  secs := TStringList.Create;
  try
    ini.ReadSections(secs);
    for i := 0 to secs.Count - 1 do
      if (Length(secs[i]) > 2) and (secs[i][1] = '#') then
      begin
        Section := secs[i];
        Exit(True);
      end;
  finally
    secs.Free;
  end;
end;

function LoadPostponeDataC(const ARoot: string; out D: TPostponeDataC;
  out Section, Msg: string): Boolean;
var
  p: string;
  ini: TIniFile;
begin
  D := DefaultPostponeDataC;
  Section := '';
  Msg := '';
  Result := False;
  p := PostponeDataPath(ARoot);
  if not FileExists(p) then
  begin
    Msg := 'postpone.ini is missing: built-in defaults are in use';
    Exit;
  end;
  ini := TIniFile.Create(p);
  try
    if not FirstHashSection(ini, Section) then
    begin
      Msg := 'postpone.ini has no [#n: <name>] settings section';
      Exit;
    end;
    D.TopPriority := Byte(Ord(ini.ReadInteger(Section, 'Priority', 0) <> 0));
    D.PriorityLimit := Word(Max(0, Min(65535,
      ini.ReadInteger(Section, 'Priority limit', 50))));
    D.ItemDelay := Word(Max(0, Min(65535, ini.ReadInteger(Section, 'Item delay', 20))));
    D.TopicDelay := Word(Max(0, Min(65535, ini.ReadInteger(Section, 'Topic delay', 50))));
    D.ItemMaxInterval := Word(Max(0, Min(65535,
      ini.ReadInteger(Section, 'Item max interval', 50))));
    D.TopicMaxInterval := Word(Max(0, Min(65535,
      ini.ReadInteger(Section, 'Topic max interval', 100))));
    D.ItemMinInterval := Word(Max(0, Min(65535,
      ini.ReadInteger(Section, 'Item min interval', 1))));
    D.TopicMinInterval := Word(Max(0, Min(65535,
      ini.ReadInteger(Section, 'Topic min interval', 6))));
    D.SkipItems := Byte(Ord(ini.ReadInteger(Section, 'Skip items', 0) <> 0));
    D.SkipTopics := Byte(Ord(ini.ReadInteger(Section, 'Skip topics', 0) <> 0));
    D.ItemSkipInterval := ini.ReadInteger(Section, 'Item skip interval', 500);
    D.TopicSkipInterval := ini.ReadInteger(Section, 'Topic skip interval', 800);
    D.ItemSkipFI := Byte(Max(0, Min(255, ini.ReadInteger(Section, 'Item skip FI', 6))));
    { ini 存 ×1000：Topic skip AF=1010 → 1.010 }
    D.TopicSkipAF := ini.ReadFloat(Section, 'Topic skip AF', 1010) / 1000.0;
    D.ItemSkipPostpone := Byte(Max(0, Min(255,
      ini.ReadInteger(Section, 'Item skip postpone', 50))));
    D.TopicSkipPostpone := Byte(Max(0, Min(255,
      ini.ReadInteger(Section, 'Topic skip postpone', 100))));
    { 原版 0x8bbfd5 helper 的两个夹取 }
    D.ItemPriorityDelay := ClampItemPriorityDelay(
      ini.ReadFloat(Section, 'Item priority', 6));
    D.TopicPriorityDelay := ClampTopicPriorityDelay(
      ini.ReadFloat(Section, 'Topic priority', 3));
    D.DelayAll := Byte(Ord(ini.ReadInteger(Section, 'Dilute', 0) <> 0));
    D.ItemModifyByFI := Byte(Ord(ini.ReadInteger(Section, 'Item modify by FI', 1) <> 0));
    D.TopicModifyByAF := Byte(Ord(ini.ReadInteger(Section, 'Topic modify by AF', 1) <> 0));
    D.SubBranches := Byte(Max(0, Min(255,
      ini.ReadInteger(Section, 'Sub-branch use', 1))));
    D.Scope := 0;
    D.Simulate := 0;
    D.ReRun := 0;
    D.Root := 0;
    Msg := 'postpone.ini section [' + Section + '] read';
    Result := True;
  finally
    ini.Free;
  end;
end;

function PostponeDataLayoutOk(out Report: string): Boolean;
var
  D: TPostponeDataC;
  bad: Integer;

  procedure Chk(const AName: string; AActual, AExpected: Integer);
  begin
    if AActual <> AExpected then
    begin
      Inc(bad);
      Report := Report + Format('BAD %s offset %d want %d' + LineEnding,
        [AName, AActual, AExpected]);
    end;
  end;

begin
  Report := '';
  bad := 0;
  FillChar(D, SizeOf(D), 0);
  if SizeOf(TPostponeDataC) <> SMPD_SIZE then
  begin
    Inc(bad);
    Report := Report + Format('BAD SizeOf(TPostponeDataC) = %d, want %d' + LineEnding,
      [SizeOf(TPostponeDataC), SMPD_SIZE]);
  end;
  Chk('Root', PtrUInt(@D.Root) - PtrUInt(@D), SMPD_ROOT);
  Chk('Scope', PtrUInt(@D.Scope) - PtrUInt(@D), SMPD_SCOPE);
  Chk('TopPriority', PtrUInt(@D.TopPriority) - PtrUInt(@D), SMPD_TOPPRIORITY);
  Chk('ReRun', PtrUInt(@D.ReRun) - PtrUInt(@D), SMPD_RERUN);
  Chk('SubsetFilePtr', PtrUInt(@D.SubsetFilePtr) - PtrUInt(@D), SMPD_SUBSETFILE);
  Chk('SubBranches', PtrUInt(@D.SubBranches) - PtrUInt(@D), SMPD_SUBBRANCHES);
  Chk('PriorityLimit', PtrUInt(@D.PriorityLimit) - PtrUInt(@D), SMPD_PRIORITYLIMIT);
  Chk('DelayAll', PtrUInt(@D.DelayAll) - PtrUInt(@D), SMPD_DELAYALL);
  Chk('Simulate', PtrUInt(@D.Simulate) - PtrUInt(@D), SMPD_SIMULATE);
  Chk('ItemDelay', PtrUInt(@D.ItemDelay) - PtrUInt(@D), SMPD_ITEMDELAY);
  Chk('TopicDelay', PtrUInt(@D.TopicDelay) - PtrUInt(@D), SMPD_TOPICDELAY);
  Chk('ItemMaxInterval', PtrUInt(@D.ItemMaxInterval) - PtrUInt(@D), SMPD_ITEMMAXINTERVAL);
  Chk('TopicMaxInterval', PtrUInt(@D.TopicMaxInterval) - PtrUInt(@D), SMPD_TOPICMAXINTERVAL);
  Chk('ItemMinInterval', PtrUInt(@D.ItemMinInterval) - PtrUInt(@D), SMPD_ITEMMININTERVAL);
  Chk('TopicMinInterval', PtrUInt(@D.TopicMinInterval) - PtrUInt(@D), SMPD_TOPICMININTERVAL);
  Chk('SkipItems', PtrUInt(@D.SkipItems) - PtrUInt(@D), SMPD_SKIPITEMS);
  Chk('SkipTopics', PtrUInt(@D.SkipTopics) - PtrUInt(@D), SMPD_SKIPTOPICS);
  Chk('ItemSkipInterval', PtrUInt(@D.ItemSkipInterval) - PtrUInt(@D), SMPD_ITEMSKIPINTERVAL);
  Chk('TopicSkipInterval', PtrUInt(@D.TopicSkipInterval) - PtrUInt(@D), SMPD_TOPICSKIPINTERVAL);
  Chk('ItemSkipFI', PtrUInt(@D.ItemSkipFI) - PtrUInt(@D), SMPD_ITEMSKIPFI);
  Chk('TopicSkipAF', PtrUInt(@D.TopicSkipAF) - PtrUInt(@D), SMPD_TOPICSKIPAF);
  Chk('ItemSkipPostpone', PtrUInt(@D.ItemSkipPostpone) - PtrUInt(@D), SMPD_ITEMSKIPPOSTPONE);
  Chk('TopicSkipPostpone', PtrUInt(@D.TopicSkipPostpone) - PtrUInt(@D), SMPD_TOPICSKIPPOSTPONE);
  Chk('ItemPriorityDelay', PtrUInt(@D.ItemPriorityDelay) - PtrUInt(@D), SMPD_ITEMPRIORITYDELAY);
  Chk('TopicPriorityDelay', PtrUInt(@D.TopicPriorityDelay) - PtrUInt(@D), SMPD_TOPICPRIORITYDELAY);
  Chk('ItemModifyByFI', PtrUInt(@D.ItemModifyByFI) - PtrUInt(@D), SMPD_ITEMMODIFYBYFI);
  Chk('TopicModifyByAF', PtrUInt(@D.TopicModifyByAF) - PtrUInt(@D), SMPD_TOPICMODIFYBYAF);
  Result := bad = 0;
end;

end.
