unit smelwindfmt;
{ 元素窗口「格式化」菜单（P2）的实现。

  ── 为什么单独建单元 ────────────────────────────────────────────────
  units/uElWind.pas 已经 147 KB，且另一个 agent 同时在改它（图片渲染 /
  学习菜单 / 媒体菜单）。约定与 smelwindcomp / smelwindtmpl 相同：
    * uElWind.pas 只保留「事件转发」：每个 handler 一行调 ElWindFmtRun，
      然后保留原来的 DispatchAction 调用点（外面套 WiredAction）；
    * 格式化的全部逻辑（正文改写、对话框、运行时 Text 弹出菜单）在本单元。

  ── 接口只用 TForm，实现段才 uses uElWind ───────────────────────────
  TElWind 是 TForm 的后代。本单元 interface 不 uses uElWind，所以
  uElWind(impl) -> smelwindfmt(interface) 与 smelwindfmt(impl) -> uElWind(interface)
  不是接口循环（FPC 允许实现段互引，已用 work/cyctest 验证）。这样本单元
  可以调用 TElWind 的 public 成员（CurrentSlot / CurrentSelection /
  SelectWordRange / ShowElement / CurrentBodyText），而 uElWind.pas 不需要
  为本单元加任何类字段或公开方法。

  ── 写盘路径（和 smextract / smelwindtmpl 完全同一条） ──────────────
    1. 读当前正文 AColl.ElementBodyBySlot(Slot)（= 第一个 HTML 组件的
       registryId 指向的 Text 成员）；
    2. 在正文里插入 HTML 标签（纯字符串操作，见 FmtApplyToBody）；
    3. smtextreg.AddTextLinked 新建一条文本记录（useCount=1、新 lst 节点），
       **绝不在原地改共享记录**——useCount>1 的记录属于别的元素；
    4. 第一个 HTML 组件的 registryId 改指新记录（组件组长度不变 => 原地覆盖）；
    5. elements\<slot>.HTM 与 registry\Text.rtx/.mem/.lst/.ptr 四份文件
       走 smextract.CommitFiles 同一次两阶段提交（ElWindWriteComponentsEx
       的 ExtraFiles），任一步失败全部回滚。

  ── 对齐 / 样式的表示（一条可解析的包裹 div） ───────────────────────
  对齐和样式都写成正文最外层的一个 div，id 固定为 "smfmt"：

      <div id="smfmt" align="center" style="font-family:Georgia">正文</div>

  好处：可解析（FmtGetAlignment 读当前对齐）、可幂等（再设一次只改属性，
  不再嵌套）、可清除（一次拿掉）。用的是 align / style 属性，IPRO（复刻版
  渲染器）和 IE（原版 SM19 渲染器）都认：
    * iphtmlparser.ParseDiv / ParseSpan 都有 ParseAlignment（align 属性）；
    * ipcss 解析 style="text-align:justify"（justify 走这条）。

  ── 字体 / 颜色 / 段落 ──────────────────────────────────────────────
  选中区间用 <font face size color> / <b> / <i> / <u> / <s> / <sup> / <sub> /
  <blockquote> / <ul><li> / <ol><li> / <hr> 包裹。IPRO 的 ParseFont 支持
  FACE / SIZE / COLOR，ParseFontStyle 支持 B/I/U/S/STRIKE/SUB/SUP，
  ParseUnorderedList / ParseOrderedList / IpHtmlTagHR 也都在。

  ── 没有 .lfm 菜单项的动作走哪里 ────────────────────────────────────
  uElWind.lfm 里只有「字体 / 对齐 / 样式 / Convert / 查找」这些菜单项，
  没有粗体/斜体/字号/列表/缩进的菜单项（.lfm 不许改），所以：
    * 这些动作挂在 FormKeyDown 的快捷键上（Ctrl+B / Ctrl+I / Ctrl+U ...），
      和原版 SM19 一样（原版也是工具栏按钮 + 快捷键）；
    * 同时在运行期建一个 TPopupMenu（Name='Text'，正好补上 .lfm 里
      FontBtn.PopupMenu = Text / PlainTextBtn.PopupMenu = Text 这两处
      「引用了不存在的菜单」的空档），菜单项命名成 MIFmt*，所以
      --elclick=MIFmtBold 这样的既有自动化钩子直接可用。

  ── 不改的 ──────────────────────────────────────────────────────────
  不碰任何 .lfm、不碰 smcompon/smcomponwr/smextract/smmedia/smtemplate/
  smelwindcomp/smelwindtmpl/uContents/uSMMain/sm19.lpi；不碰
  C:\supermemo\systems 原始集合。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, Menus,
  ComCtrls, Clipbrd,
  smcollection, smtextreg, smextract;

const
  { 本单元插入的包裹 div 的 id（对齐 / 样式都挂在它上面） }
  SM_FMT_DIV_ID = 'smfmt';
  { 开关状态（只读 / 透明 / 区分大小写）落在 exe 旁边的 ini 里 }
  SM_FMT_INI = 'sm19fmt.ini';
  { 运行时弹出菜单的名字：.lfm 里 FontBtn/PlainTextBtn 写的就是它 }
  SM_FMT_MENU = 'Text';

type
  { 大小写转换模式 }
  TFmtCaseMode = (fcmLower, fcmUpper, fcmSentence);

  { 运行时 Text 弹出菜单的菜单项：带「命令名 + 宿主窗体 + 集合根路径」。
    点一下就走 ElWindFmtRun，和菜单 handler 完全同一条路径。 }
  TFmtMenuItem = class(TMenuItem)
  private
    { 注意：TMenuItem 自己有一个 protected 的 FCommand（菜单命令号），
      所以这里不能用 FCommand 这个名字。 }
    FFmtCommand: string;
    FFmtHostForm: TForm;
    FFmtHostRoot: string;
  public
    property Command: string read FFmtCommand write FFmtCommand;
    property HostForm: TForm read FFmtHostForm write FFmtHostForm;
    property HostRoot: string read FFmtHostRoot write FFmtHostRoot;
  end;

var
  { ---- 自动化开关（默认空 = 弹真实对话框） ------------------------
    --auto-font=Name,Pt        跳过 TFontDialog，直接用这个字体
    --auto-color=#RRGGBB       跳过 TColorDialog
    --auto-find=TERM           跳过查找输入框
    --auto-replace=FIND=>REPL  跳过替换输入框
    --auto-text=TEXT           跳过「粘贴 HTML」的剪贴板 }
  ElWindAutoFont: string = '';
  ElWindAutoColor: string = '';
  ElWindAutoFind: string = '';
  ElWindAutoReplace: string = '';
  ElWindAutoText: string = '';
  { --auto-style=CSS 跳过「Edit style」输入框 }
  ElWindAutoStyle: string = '';

{ 主入口：uElWind 的每个格式化 handler 一行调它。返回 True = 认得出的命令 }
function ElWindFmtRun(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 把一条命令作用到正文上（纯函数、不碰磁盘、不弹框）。
  StartOff/EndOff < 0 表示「没有选区 => 作用于整个正文」。
  AArg 是该命令的参数（字体规格 / 颜色 / 查找串 / 替换串 ...）。 }
function FmtApplyToBody(const Body, ACommand: string;
  StartOff, EndOff: Integer; const AArg: string; out Msg: string): string;

{ ---- 纯函数（tools/testfmt.exe 直接调，不需要 GUI） ---- }

{ 在 Html 里按「可见码点偏移」把 [StartOff, EndOff) 包上 OpenTag/CloseTag。
  标签原样保留，标记不会插进标签内部；区间先 clamp 到 [0, VisibleLength]；
  EndOff <= StartOff 时原样返回。 }
function FmtWrapRange(const Html: string; StartOff, EndOff: Integer;
  const OpenTag, CloseTag: string): string;

function FmtWrapAll(const Html, OpenTag, CloseTag: string): string;

{ 用 NewText 替换 Html 的可见字符区间 [StartOff, EndOff)（空区间 = 纯插入） }
function FmtReplaceRange(const Html: string; StartOff, EndOff: Integer;
  const NewText: string): string;

{ 可见字符区间 [StartOff, EndOff) 的原文（保留 CR/LF；不含任何标签） }
function FmtVisibleSlice(const Html: string; StartOff, EndOff: Integer): string;

{ ---- 对齐 / 样式包裹 div ---- }
function FmtSetAlignment(const Body, AAlign: string): string;
function FmtGetAlignment(const Body: string): string;
function FmtSetStyleAttr(const Body, ACss: string): string;
function FmtGetStyleAttr(const Body: string): string;

{ ---- 字体 / 颜色 / 字号 ---- }
function FmtApplyColor(const Body: string; StartOff, EndOff: Integer;
  const ColorHex: string; Background: Boolean): string;
function FmtApplyFont(const Body: string; StartOff, EndOff: Integer;
  const Face: string; SizePt: Integer): string;
function FmtFontSizeAt(const Body: string; Off: Integer): Integer;
function FmtChangeFontSize(const Body: string; StartOff, EndOff: Integer;
  Delta: Integer): string;
function FmtFontSizeToHtml(SizePt: Integer): Integer;

{ ---- 段落 ---- }
function FmtMakeList(const Body: string; StartOff, EndOff: Integer;
  Ordered: Boolean): string;
function FmtIndentRange(const Body: string; StartOff, EndOff: Integer;
  Outdent: Boolean): string;
function FmtInsertHr(const Body: string; At: Integer): string;

{ ---- 文本转换 ---- }
function FmtChangeCase(const Body: string; StartOff, EndOff: Integer;
  Mode: TFmtCaseMode): string;
function FmtConvertUnits(const Body: string; StartOff, EndOff: Integer): string;
function FmtToPlainText(const Body: string): string;
function FmtStripFmtTags(const Body: string): string;
function FmtCleanLeadTags(const Body: string): string;
function FmtParseEntities(const Body: string): string;
function FmtReplaceText(const Body, Find, Replace: string; ReplaceAll: Boolean;
  CaseSensitive: Boolean; out Count: Integer): string;
function FmtFindInBody(const Body, Term: string; CaseSensitive: Boolean;
  out CharOff, CharLen: Integer): Boolean;

{ ANSI(Latin-1) <-> UTF-8：字节级、不依赖系统代码页、严格互逆 }
function FmtAnsiToUtf8(const Body: string): string;
function FmtUtf8ToAnsi(const Body: string): string;
function FmtLooksUtf8(const S: string): Boolean;

{ 快捷键 -> 命令名（元素窗口 FormKeyDown 用）。'' = 不是格式化快捷键。
  对应 uElWind.lfm 里没有菜单项的格式化动作（粗体/字号/列表/缩进...） }
function ElWindFmtKeyCommand(Key: Word; Shift: TShiftState): string;

{ ---- 数据层 ---- }
{ 把 NewBody 写成元素 Slot 的新正文记录，并让第一个 HTML 组件指向它。
  AForm 可以为 nil（测试程序）。 }
function FmtWriteBody(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const NewBody: string; out Msg: string): Boolean;

{ 只读 / 透明 / 区分大小写 三个开关（exe 旁边的 sm19fmt.ini） }
function FmtGetSwitch(const AName: string; ADefault: Boolean): Boolean;
procedure FmtSetSwitch(const AName: string; AValue: Boolean);
function FmtIsReadOnly(const ARoot: string; Slot: Integer): Boolean;

{ 运行时 Text 弹出菜单（幂等）。ElWindFmtRun 第一次跑时会自动装。 }
procedure ElWindFmtInstall(AForm: TForm);

{ 单元自检：纯函数的行为对不对（tools/testfmt.exe 用；返回失败项数） }
function FmtSelfTest: Integer;

implementation

uses
  IniFiles, LCLType,
  uElWind, smelwindcomp;

const
  LOG_PREFIX = 'fmt ';
  ST_PRESET_NEW     = 'font-family:Georgia,''Times New Roman'',serif;font-size:14pt';
  ST_PRESET_TITLE   = 'font-size:16pt';
  ST_PRESET_CODE    = 'font-family:''Courier New'',monospace;font-size:10pt;' +
                      'background-color:#f0f0f0';

{ ================================================================ 前置声明 }
function TagEndAt(const S: string; At: Integer): Integer forward;
function Utf8LenAt(const S: string; At: Integer): Integer forward;
function IsWsChar(C: Char): Boolean forward;
function TrimRightSpace(const S: string): string forward;
function FmtOwnWrapper(const Body: string; out OpenLen: Integer): Boolean forward;
function FmtSplitWrapper(const Body: string; out Core, Attributes: string): Boolean forward;
function AttrValue(const Attrs, AName: string; const Separators: string): string forward;
procedure AttrSet(var Attrs: string; const AName, AValue: string) forward;
function MergeCss(const ACss, AAdd: string): string forward;
function RemoveCssProp(const ACss, AProp: string): string forward;
function MergeCssAttrs(const Attrs, AAdd: string): string forward;
function FmtApplyAttrs(const Core, Attrs: string): string forward;
function FmtTransformRun(const S: string; Mode: TFmtCaseMode;
  var ASentenceStart: Boolean): string forward;
function FmtUpdateSentence(var ASentenceStart: Boolean; const C: string): Boolean forward;
function FmtConvertUnitRun(const S: string; var Changed: Boolean): string forward;
function FmtApplyRunsSlow(const Html: string; StartOff, EndOff: Integer;
  Mode: TFmtCaseMode; Units: Boolean; out Changed: Boolean): string forward;
function FmtReplaceInRuns(const Html, Find, Replace: string;
  Flags: TReplaceFlags; out Count: Integer): string forward;
function FmtRunFontDialog(AForm: TForm): string forward;
function FmtRunColorDialog(AForm: TForm): string forward;
function FmtFindAndSelect(AForm: TForm): Boolean forward;
function FmtDoReplace(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean forward;
function FmtDumpStyleFile(AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean forward;
function FmtBindMenuHost(AForm: TForm; const ARoot: string): Boolean forward;
function FmtIsBodyCommand(const ACommand: string): Boolean forward;
procedure FmtMenuClick(Sender: TObject) forward;
procedure FmtSetClick(AMenuItem: TMenuItem) forward;

{ ================================================================== 日志 }

procedure FmtLog(const S: string);
begin
  ElWindLogComp(LOG_PREFIX + S);
end;

procedure FmtStatus(AForm: TForm; const S: string);
begin
  if AForm <> nil then
    ElWindSetCompStatus(AForm, S);
  FmtLog(S);
end;

{ ============================================================== 字节工具 }

function TagEndAt(const S: string; At: Integer): Integer;
var
  i, n: Integer;
begin
  Result := 0;
  n := Length(S);
  if (At < 1) or (At > n) or (S[At] <> '<') then
    Exit;
  i := At + 1;
  while i <= n do
  begin
    if S[i] = '>' then
      Exit(i);
    if S[i] = '<' then
      Exit(0);
    Inc(i);
  end;
end;

function Utf8LenAt(const S: string; At: Integer): Integer;
begin
  Result := Utf8CharLen(S, At);
  if Result < 1 then
    Result := 1;
end;

function IsWsChar(C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9) or (C = #13) or (C = #10);
end;

function LoadFileBytes(const Path: string; out Data: TBytes): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(Path) then
    Exit;
  try
    fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(Data, fs.Size);
      if fs.Size > 0 then
        fs.ReadBuffer(Data[0], fs.Size);
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

function StrToBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function TrimRightSpace(const S: string): string;
var
  n: Integer;
begin
  n := Length(S);
  while (n > 0) and IsWsChar(S[n]) do
    Dec(n);
  Result := Copy(S, 1, n);
end;

{ ============================================================== 区间操作 }

function FmtWrapRange(const Html: string; StartOff, EndOff: Integer;
  const OpenTag, CloseTag: string): string;
var
  n, total, s, e, i, j, cp, o, vis: Integer;
  opened, closed: Boolean;
begin
  n := Length(Html);
  if n = 0 then
    Exit('');
  if (OpenTag = '') or (CloseTag = '') then
    Exit(Html);
  total := VisibleLength(Html);
  s := StartOff;
  e := EndOff;
  if s < 0 then
    s := 0;
  if s > total then
    s := total;
  if e > total then
    e := total;
  if e <= s then
    Exit(Html);

  SetLength(Result, n + Length(OpenTag) + Length(CloseTag) + 4);
  o := 0;
  vis := 0;
  opened := False;
  closed := False;
  i := 1;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEndAt(Html, i);
      if j > 0 then
      begin
        Move(Html[i], Result[o + 1], j - i + 1);
        Inc(o, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    if (not opened) and (vis = s) then
    begin
      Move(OpenTag[1], Result[o + 1], Length(OpenTag));
      Inc(o, Length(OpenTag));
      opened := True;
    end;
    cp := Utf8LenAt(Html, i);
    Move(Html[i], Result[o + 1], cp);
    Inc(o, cp);
    Inc(i, cp);
    Inc(vis);
    if opened and (not closed) and (vis = e) then
    begin
      Move(CloseTag[1], Result[o + 1], Length(CloseTag));
      Inc(o, Length(CloseTag));
      closed := True;
    end;
  end;
  if opened and (not closed) then
  begin
    Move(CloseTag[1], Result[o + 1], Length(CloseTag));
    Inc(o, Length(CloseTag));
  end;
  SetLength(Result, o);
end;

function FmtWrapAll(const Html, OpenTag, CloseTag: string): string;
begin
  if (OpenTag = '') or (CloseTag = '') then
    Exit(Html);
  Result := OpenTag + Html + CloseTag;
end;

function FmtReplaceRange(const Html: string; StartOff, EndOff: Integer;
  const NewText: string): string;
var
  n, total, s, e, i, j, cp, o, vis: Integer;
  inserted: Boolean;

  procedure EmitNew;
  begin
    if Length(NewText) > 0 then
    begin
      Move(NewText[1], Result[o + 1], Length(NewText));
      Inc(o, Length(NewText));
    end;
    inserted := True;
  end;

begin
  n := Length(Html);
  total := VisibleLength(Html);
  s := StartOff;
  e := EndOff;
  if s < 0 then
    s := 0;
  if s > total then
    s := total;
  if e < s then
    e := s;
  if e > total then
    e := total;

  SetLength(Result, n + Length(NewText) + 4);
  o := 0;
  vis := 0;
  inserted := False;
  i := 1;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEndAt(Html, i);
      if j > 0 then
      begin
        if (vis >= s) and (vis < e) then
        begin
          i := j + 1;
          Continue;
        end;
        if (vis >= e) and (not inserted) then
          EmitNew;
        Move(Html[i], Result[o + 1], j - i + 1);
        Inc(o, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    if (vis >= s) and (vis < e) then
    begin
      i := i + Utf8LenAt(Html, i);
      Inc(vis);
      Continue;
    end;
    if (vis >= e) and (not inserted) then
      EmitNew;
    cp := Utf8LenAt(Html, i);
    Move(Html[i], Result[o + 1], cp);
    Inc(o, cp);
    Inc(i, cp);
    Inc(vis);
  end;
  if not inserted then
    EmitNew;
  SetLength(Result, o);
end;

function FmtVisibleSlice(const Html: string; StartOff, EndOff: Integer): string;
var
  n, total, s, e, i, j, cp, o, vis: Integer;
begin
  Result := '';
  n := Length(Html);
  total := VisibleLength(Html);
  s := StartOff;
  e := EndOff;
  if s < 0 then
    s := 0;
  if s > total then
    s := total;
  if e > total then
    e := total;
  if e <= s then
    Exit;
  SetLength(Result, n);
  o := 0;
  vis := 0;
  i := 1;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEndAt(Html, i);
      if j > 0 then
      begin
        i := j + 1;
        Continue;
      end;
    end;
    cp := Utf8LenAt(Html, i);
    if (vis >= s) and (vis < e) then
    begin
      Move(Html[i], Result[o + 1], cp);
      Inc(o, cp);
    end;
    Inc(i, cp);
    Inc(vis);
    if vis >= e then
      Break;
  end;
  SetLength(Result, o);
end;

{ ============================================================== 包裹 div }

function FmtOwnWrapper(const Body: string; out OpenLen: Integer): Boolean;
var
  j: Integer;
  tag: string;
begin
  Result := False;
  OpenLen := 0;
  if Length(Body) < 8 then
    Exit;
  if LowerCase(Copy(Body, 1, 5)) <> '<div ' then
    Exit;
  j := TagEndAt(Body, 1);
  if j = 0 then
    Exit;
  tag := LowerCase(Copy(Body, 1, j));
  if Pos('id="' + SM_FMT_DIV_ID + '"', tag) = 0 then
    Exit;
  OpenLen := j;
  Result := True;
end;

function FmtSplitWrapper(const Body: string; out Core, Attributes: string): Boolean;
var
  openLen, n: Integer;
  s: string;
begin
  Result := False;
  Core := Body;
  Attributes := '';
  if not FmtOwnWrapper(Body, openLen) then
    Exit;
  s := TrimRightSpace(Body);
  n := Length(s);
  if (n < 6) or (LowerCase(Copy(s, n - 5, 6)) <> '</div>') then
    Exit;
  Attributes := Copy(Body, 7, openLen - 7);
  Core := Copy(Body, openLen + 1, n - openLen - 6);
  Result := True;
end;

function AttrValue(const Attrs, AName: string; const Separators: string): string;
var
  low: string;
  i, p, q: Integer;
  v: string;
begin
  Result := '';
  low := LowerCase(Attrs);
  p := 1;
  while True do
  begin
    i := Pos(AName + '=', Copy(low, p, MaxInt));
    if i = 0 then
      Exit;
    i := i + p - 1;
    if (i > 1) and (Attrs[i - 1] <> ' ') then
    begin
      p := i + Length(AName);
      Continue;
    end;
    q := i + Length(AName) + 1;
    if (q <= Length(Attrs)) and ((Attrs[q] = '"') or (Attrs[q] = '''')) then
    begin
      v := Attrs[q];
      Inc(q);
      while (q <= Length(Attrs)) and (Attrs[q] <> v) do
        Inc(q);
      Result := Copy(Attrs, i + Length(AName) + 2, q - (i + Length(AName) + 2));
      Exit;
    end;
    v := '';
    while (q <= Length(Attrs)) and (Attrs[q] <> ' ') and
          (Pos(Attrs[q], Separators) = 0) do
    begin
      v := v + Attrs[q];
      Inc(q);
    end;
    Result := v;
    Exit;
  end;
end;

procedure AttrSet(var Attrs: string; const AName, AValue: string);
var
  low: string;
  i, p, q: Integer;
begin
  low := LowerCase(Attrs);
  i := 0;
  p := 1;
  while True do
  begin
    q := Pos(AName + '=', Copy(low, p, MaxInt));
    if q = 0 then
      Break;
    q := q + p - 1;
    if (q = 1) or (Attrs[q - 1] = ' ') then
    begin
      i := q;
      Break;
    end;
    p := q + Length(AName);
  end;
  if i = 0 then
  begin
    if AValue <> '' then
    begin
      if (Attrs <> '') and (Attrs[Length(Attrs)] <> ' ') then
        Attrs := Attrs + ' ';
      Attrs := Attrs + AName + '="' + AValue + '"';
    end;
    Exit;
  end;
  q := i + Length(AName) + 1;
  if (q <= Length(Attrs)) and ((Attrs[q] = '"') or (Attrs[q] = '''')) then
  begin
    p := q + 1;
    while (p <= Length(Attrs)) and (Attrs[p] <> Attrs[q]) do
      Inc(p);
    if p > Length(Attrs) then
      p := Length(Attrs);
    Delete(Attrs, i, p - i + 1);
  end
  else
  begin
    p := q;
    while (p <= Length(Attrs)) and (Attrs[p] <> ' ') do
      Inc(p);
    Delete(Attrs, i, p - i);
  end;
  if AValue <> '' then
  begin
    if (Trim(Attrs) <> '') then
      Attrs := AName + '="' + AValue + '" ' + Trim(Attrs)
    else
      Attrs := AName + '="' + AValue + '"';
  end;
end;

function RemoveCssProp(const ACss, AProp: string): string;
var
  parts: TStringList;
  i, p: Integer;
  name, outS: string;
begin
  Result := ACss;
  if (ACss = '') or (AProp = '') then
    Exit;
  parts := TStringList.Create;
  try
    parts.Delimiter := ';';
    parts.StrictDelimiter := True;
    parts.DelimitedText := ACss;
    outS := '';
    for i := 0 to parts.Count - 1 do
    begin
      p := Pos(':', parts[i]);
      if p > 0 then
        name := LowerCase(Trim(Copy(parts[i], 1, p - 1)))
      else
        name := '';
      if (name = '') or (name <> LowerCase(AProp)) then
        if Trim(parts[i]) <> '' then
        begin
          if outS <> '' then
            outS := outS + '; ';
          outS := outS + Trim(parts[i]);
        end;
    end;
    Result := outS;
  finally
    parts.Free;
  end;
end;

function MergeCss(const ACss, AAdd: string): string;
var
  propName, rest, res: string;
  p: Integer;
begin
  propName := AAdd;
  p := Pos(':', propName);
  if p > 0 then
    propName := Trim(Copy(propName, 1, p - 1));
  rest := RemoveCssProp(ACss, propName);
  res := TrimRightSpace(Trim(rest));
  if (res <> '') and (res[Length(res)] <> ';') then
    res := res + ';';
  if res <> '' then
    res := res + ' ';
  Result := res + AAdd;
end;

function MergeCssAttrs(const Attrs, AAdd: string): string;
var
  a: string;
begin
  a := Attrs;
  AttrSet(a, 'style', MergeCss(AttrValue(a, 'style', ';'), AAdd));
  Result := a;
end;

function FmtApplyAttrs(const Core, Attrs: string): string;
var
  a: string;
begin
  a := TrimRightSpace(Trim(Attrs));
  if a = '' then
    Exit(Core);
  Result := '<div id="' + SM_FMT_DIV_ID + '" ' + a + '>' + Core + '</div>';
end;

function FmtSetAlignment(const Body, AAlign: string): string;
var
  core, attrs, a: string;
begin
  core := Body;
  attrs := '';
  FmtSplitWrapper(Body, core, attrs);
  a := LowerCase(Trim(AAlign));
  AttrSet(attrs, 'align', '');
  AttrSet(attrs, 'dir', '');
  if a = 'justify' then
  begin
    AttrSet(attrs, 'style', MergeCss(AttrValue(attrs, 'style', ';'),
      'text-align:justify'));
  end
  else if a = 'rtl' then
  begin
    AttrSet(attrs, 'style', RemoveCssProp(AttrValue(attrs, 'style', ';'),
      'text-align'));
    AttrSet(attrs, 'dir', 'rtl');
    AttrSet(attrs, 'align', 'right');
  end
  else if (a = 'left') or (a = 'center') or (a = 'right') then
  begin
    AttrSet(attrs, 'style', RemoveCssProp(AttrValue(attrs, 'style', ';'),
      'text-align'));
    AttrSet(attrs, 'align', a);
  end
  else
    AttrSet(attrs, 'style', RemoveCssProp(AttrValue(attrs, 'style', ';'),
      'text-align'));
  Result := FmtApplyAttrs(core, attrs);
end;

function FmtGetAlignment(const Body: string): string;
var
  core, attrs, a: string;
begin
  Result := 'default';
  if not FmtSplitWrapper(Body, core, attrs) then
    Exit;
  if Pos('text-align:justify', LowerCase(attrs)) > 0 then
    Exit('justify');
  if Pos('dir="rtl"', LowerCase(attrs)) > 0 then
    Exit('rtl');
  a := LowerCase(Trim(AttrValue(attrs, 'align', ' ')));
  if (a = 'left') or (a = 'center') or (a = 'right') then
    Exit(a);
end;

function FmtSetStyleAttr(const Body, ACss: string): string;
var
  core, attrs: string;
begin
  core := Body;
  attrs := '';
  FmtSplitWrapper(Body, core, attrs);
  if Trim(ACss) = '' then
    AttrSet(attrs, 'style', '')
  else
    AttrSet(attrs, 'style', Trim(ACss));
  Result := FmtApplyAttrs(core, attrs);
end;

function FmtGetStyleAttr(const Body: string): string;
var
  core, attrs: string;
begin
  Result := '';
  if FmtSplitWrapper(Body, core, attrs) then
    Result := AttrValue(attrs, 'style', ';');
end;

{ ================================================================== 字体 }

function FmtColorHex(const ARgb: TColor): string;
var
  c: LongInt;
begin
  c := ColorToRGB(ARgb);
  Result := Format('#%.6x', [c and $FFFFFF]);
end;

function FmtApplyColor(const Body: string; StartOff, EndOff: Integer;
  const ColorHex: string; Background: Boolean): string;
var
  hex, core, attrs: string;
begin
  hex := Trim(ColorHex);
  if hex = '' then
    Exit(Body);
  if hex[1] <> '#' then
    hex := '#' + hex;
  if Background then
    Result := FmtWrapRange(Body, StartOff, EndOff,
      '<span style="background-color:' + hex + '">', '</span>')
  else
    Result := FmtWrapRange(Body, StartOff, EndOff,
      '<font color=' + hex + '>', '</font>');
  if Result = Body then
  begin
    FmtSplitWrapper(Body, core, attrs);
    if Background then
      Result := FmtApplyAttrs(core, MergeCssAttrs(attrs,
        'background-color:' + hex))
    else
      Result := FmtApplyAttrs(core, MergeCssAttrs(attrs, 'color:' + hex));
  end;
end;

function FmtFontSizeToHtml(SizePt: Integer): Integer;
begin
  if SizePt <= 7 then
    Result := 1
  else if SizePt <= 10 then
    Result := 2
  else if SizePt <= 12 then
    Result := 3
  else if SizePt <= 14 then
    Result := 4
  else if SizePt <= 18 then
    Result := 5
  else if SizePt <= 24 then
    Result := 6
  else
    Result := 7;
end;

function FmtApplyFont(const Body: string; StartOff, EndOff: Integer;
  const Face: string; SizePt: Integer): string;
var
  open, core, attrs: string;
begin
  open := '<font';
  if Trim(Face) <> '' then
    open := open + ' face="' + Trim(Face) + '"';
  if SizePt > 0 then
    open := open + ' size=' + IntToStr(FmtFontSizeToHtml(SizePt));
  open := open + '>';
  Result := FmtWrapRange(Body, StartOff, EndOff, open, '</font>');
  if Result = Body then
  begin
    core := Body;
    attrs := '';
    FmtSplitWrapper(Body, core, attrs);
    if Trim(Face) <> '' then
      attrs := MergeCssAttrs(attrs, 'font-family:' + Trim(Face));
    if SizePt > 0 then
      attrs := MergeCssAttrs(attrs, 'font-size:' + IntToStr(SizePt) + 'pt');
    Result := FmtApplyAttrs(core, attrs);
  end;
end;

function FmtFontSizeAt(const Body: string; Off: Integer): Integer;
var
  n, i, j, vis, cp, p, depth: Integer;
  low: string;
  stack: array of Integer;
begin
  Result := 3;
  n := Length(Body);
  SetLength(stack, 32);
  depth := 0;
  vis := 0;
  i := 1;
  while i <= n do
  begin
    if vis >= Off then
      Break;
    if Body[i] = '<' then
    begin
      j := TagEndAt(Body, i);
      if j > 0 then
      begin
        low := LowerCase(Copy(Body, i, j - i + 1));
        if Pos('<font', low) = 1 then
        begin
          if depth >= Length(stack) then
            SetLength(stack, depth + 8);
          p := Pos('size=', low);
          if p > 0 then
            stack[depth] := StrToIntDef(Trim(Copy(low, p + 5, 2)), 3)
          else
            stack[depth] := 3;
          Inc(depth);
        end
        else if low = '</font>' then
        begin
          if depth > 0 then
            Dec(depth);
        end;
        i := j + 1;
        Continue;
      end;
    end;
    cp := Utf8LenAt(Body, i);
    Inc(i, cp);
    Inc(vis);
  end;
  if depth > 0 then
    Result := stack[depth - 1];
end;

function FmtChangeFontSize(const Body: string; StartOff, EndOff: Integer;
  Delta: Integer): string;
var
  cur, nw: Integer;
begin
  if StartOff < 0 then
    StartOff := 0;
  cur := FmtFontSizeAt(Body, StartOff);
  nw := cur + Delta;
  if nw < 1 then
    nw := 1;
  if nw > 7 then
    nw := 7;
  if nw = cur then
    Exit(Body);
  if (EndOff <= StartOff) or (EndOff > VisibleLength(Body)) then
    Exit(FmtWrapAll(Body, '<font size=' + IntToStr(nw) + '>', '</font>'));
  Result := FmtWrapRange(Body, StartOff, EndOff,
    '<font size=' + IntToStr(nw) + '>', '</font>');
end;

{ ================================================================== 段落 }

function FmtMakeList(const Body: string; StartOff, EndOff: Integer;
  Ordered: Boolean): string;
var
  txt, line, items, open, close: string;
  i, n: Integer;
begin
  if (EndOff <= StartOff) or (EndOff > VisibleLength(Body)) then
  begin
    StartOff := 0;
    EndOff := VisibleLength(Body);
  end;
  txt := FmtVisibleSlice(Body, StartOff, EndOff);
  if Trim(txt) = '' then
    Exit(Body);
  items := '';
  line := '';
  i := 1;
  n := Length(txt);
  while i <= n do
  begin
    if (txt[i] = #13) or (txt[i] = #10) then
    begin
      if Trim(line) <> '' then
        items := items + '<li>' + Trim(line) + '</li>';
      line := '';
      if (txt[i] = #13) and (i < n) and (txt[i + 1] = #10) then
        Inc(i);
    end
    else
      line := line + txt[i];
    Inc(i);
  end;
  if Trim(line) <> '' then
    items := items + '<li>' + Trim(line) + '</li>';
  if items = '' then
    Exit(Body);
  if Ordered then
  begin
    open := '<ol>';
    close := '</ol>';
  end
  else
  begin
    open := '<ul>';
    close := '</ul>';
  end;
  Result := FmtReplaceRange(Body, StartOff, EndOff, open + items + close);
end;

function FmtIndentRange(const Body: string; StartOff, EndOff: Integer;
  Outdent: Boolean): string;
var
  n, i, j, vis, cp, openAt, closeAt, closeLen: Integer;
  low: string;
begin
  if not Outdent then
    Exit(FmtWrapRange(Body, StartOff, EndOff, '<blockquote>', '</blockquote>'));

  n := Length(Body);
  openAt := 0;
  closeAt := 0;
  closeLen := 0;
  vis := 0;
  i := 1;
  while i <= n do
  begin
    if Body[i] = '<' then
    begin
      j := TagEndAt(Body, i);
      if j > 0 then
      begin
        low := LowerCase(Copy(Body, i, j - i + 1));
        if (low = '<blockquote>') and (vis <= StartOff) then
          openAt := i;
        if (low = '</blockquote>') and (vis >= EndOff) and (closeAt = 0) then
        begin
          closeAt := i;
          closeLen := j - i + 1;
        end;
        i := j + 1;
        Continue;
      end;
    end;
    cp := Utf8LenAt(Body, i);
    Inc(i, cp);
    Inc(vis);
  end;
  if (openAt = 0) or (closeAt = 0) then
    Exit(Body);
  Result := Body;
  Delete(Result, closeAt, closeLen);
  Delete(Result, openAt, Length('<blockquote>'));
end;

function FmtInsertHr(const Body: string; At: Integer): string;
begin
  if At < 0 then
    At := VisibleLength(Body);
  Result := FmtReplaceRange(Body, At, At, '<hr>');
end;

{ ================================================================== 转换 }

function FmtUpdateSentence(var ASentenceStart: Boolean; const C: string): Boolean;
var
  i: Integer;
begin
  i := 1;
  while i <= Length(C) do
  begin
    if (C[i] = '.') or (C[i] = '!') or (C[i] = '?') or (C[i] = #13) or
       (C[i] = #10) then
      ASentenceStart := True
    else if (C[i] <> ' ') and (C[i] <> #9) and (C[i] <> '"') and
            (C[i] <> '''') and (C[i] <> '(') and (C[i] <> ')') then
      ASentenceStart := False;
    Inc(i);
  end;
  Result := ASentenceStart;
end;

function FmtTransformRun(const S: string; Mode: TFmtCaseMode;
  var ASentenceStart: Boolean): string;
var
  i, n: Integer;
  c: Char;
begin
  { 只处理 ASCII 字母；多字节（中文）原样保留——不做 UTF-8 大小写映射，
    避免把 UTF-8 字节当单字节改坏。 }
  Result := '';
  n := Length(S);
  i := 1;
  while i <= n do
  begin
    c := S[i];
    if (Mode = fcmUpper) and (c >= 'a') and (c <= 'z') then
      c := Chr(Ord(c) - 32)
    else if (Mode = fcmLower) and (c >= 'A') and (c <= 'Z') then
      c := Chr(Ord(c) + 32)
    else if (Mode = fcmSentence) and (c >= 'A') and (c <= 'Z') then
      c := Chr(Ord(c) + 32);
    if (Mode = fcmSentence) and ASentenceStart and (c >= 'a') and (c <= 'z') then
      c := Chr(Ord(c) - 32);
    if Mode = fcmSentence then
      FmtUpdateSentence(ASentenceStart, c);
    Result := Result + c;
    Inc(i);
  end;
end;

function FmtConvertUnitRun(const S: string; var Changed: Boolean): string;
{ 把 "12 in" / "5 ft" / "3 lb" / "1 mile" 换成米制。只处理「数字 + 空格 +
  单位」这一种形式，其它原样返回。 }
const
  UNITS: array[0..6, 0..2] of string =
    (('in', 'cm', '2.54'), ('inch', 'cm', '2.54'), ('ft', 'cm', '30.48'),
     ('mi', 'km', '1.609'), ('mile', 'km', '1.609'), ('oz', 'g', '28.35'),
     ('lb', 'kg', '0.4535'));
var
  i, n, p, j, consumed: Integer;
  num, rest, unitName, tok: string;
  v, factor: Double;
begin
  Result := '';
  i := 1;
  n := Length(S);
  while i <= n do
  begin
    if (S[i] >= '0') and (S[i] <= '9') then
    begin
      p := i;
      while (p <= n) and (((S[p] >= '0') and (S[p] <= '9')) or (S[p] = '.')) do
        Inc(p);
      num := Copy(S, i, p - i);
      rest := Copy(S, p, MaxInt);
      consumed := 0;
      if (Length(rest) >= 2) and (rest[1] = ' ') then
      begin
        unitName := LowerCase(Copy(rest, 2, 4));
        for j := 0 to High(UNITS) do
          if Copy(unitName, 1, Length(UNITS[j, 0])) = UNITS[j, 0] then
          begin
            v := StrToFloatDef(num, -1);
            factor := StrToFloatDef(UNITS[j, 2], 0);
            if (v >= 0) and (factor > 0) then
            begin
              tok := FormatFloat('0.##', v * factor) + ' ' + UNITS[j, 1];
              Result := Result + tok;
              consumed := 1 + Length(UNITS[j, 0]);
              Changed := True;
            end;
            Break;
          end;
      end;
      if consumed = 0 then
        Result := Result + num + Copy(S, p, 1)
      else
        Result := Result + Copy(S, p + consumed, 1);
      if consumed = 0 then
        i := p
      else
        i := p + consumed;
      if (consumed = 0) and (p > i - 1) and (i > p) then
        i := p;
      Continue;
    end;
    Result := Result + S[i];
    Inc(i);
  end;
end;

function FmtApplyRunsSlow(const Html: string; StartOff, EndOff: Integer;
  Mode: TFmtCaseMode; Units: Boolean; out Changed: Boolean): string;
var
  i, j, n, vis, cp: Integer;
  run, u: string;
  sentenceStart: Boolean;

  procedure FlushRun;
  var
    t: string;
  begin
    if run = '' then
      Exit;
    if Units then
      t := FmtConvertUnitRun(run, Changed)
    else
      t := FmtTransformRun(run, Mode, sentenceStart);
    if t <> run then
      Changed := True;
    Result := Result + t;
    run := '';
  end;

begin
  n := Length(Html);
  Result := '';
  Changed := False;
  sentenceStart := True;
  vis := 0;
  run := '';
  i := 1;
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEndAt(Html, i);
      if j > 0 then
      begin
        FlushRun;
        Result := Result + Copy(Html, i, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    cp := Utf8LenAt(Html, i);
    if (vis >= StartOff) and (vis < EndOff) then
      run := run + Copy(Html, i, cp)
    else
    begin
      FlushRun;
      u := Copy(Html, i, cp);
      Result := Result + u;
      if Mode = fcmSentence then
        FmtUpdateSentence(sentenceStart, u);
    end;
    Inc(i, cp);
    Inc(vis);
  end;
  FlushRun;
end;

function FmtChangeCase(const Body: string; StartOff, EndOff: Integer;
  Mode: TFmtCaseMode): string;
var
  ch: Boolean;
begin
  Result := FmtApplyRunsSlow(Body, StartOff, EndOff, Mode, False, ch);
end;

function FmtConvertUnits(const Body: string; StartOff, EndOff: Integer): string;
var
  ch: Boolean;
begin
  Result := FmtApplyRunsSlow(Body, StartOff, EndOff, fcmLower, True, ch);
end;

function FmtParseEntities(const Body: string): string;
begin
  Result := Body;
  Result := StringReplace(Result, '&lt;', '<', [rfReplaceAll]);
  Result := StringReplace(Result, '&gt;', '>', [rfReplaceAll]);
  Result := StringReplace(Result, '&quot;', '"', [rfReplaceAll]);
  Result := StringReplace(Result, '&apos;', '''', [rfReplaceAll]);
  Result := StringReplace(Result, '&nbsp;', ' ', [rfReplaceAll]);
  Result := StringReplace(Result, '&amp;', '&', [rfReplaceAll]);
end;

function IsFormatTagName(const AName: string): Boolean;
var
  n: string;
begin
  n := LowerCase(AName);
  Result := (n = 'b') or (n = 'i') or (n = 'u') or (n = 's') or
            (n = 'strike') or (n = 'font') or (n = 'sup') or (n = 'sub') or
            (n = 'big') or (n = 'small') or (n = 'em') or (n = 'strong');
end;

function FmtStripFmtTags(const Body: string): string;
{ 去掉纯格式标签（b/i/u/s/strike/font/sup/sub/big/small/em/strong），
  以及带 style 属性的 <span>（本单元自己的颜色/背景包裹）。
  <span class=extract>/<span class=cloze> 这类语义标记原样保留。 }
var
  i, j, n, o, p: Integer;
  low, name: string;
begin
  n := Length(Body);
  SetLength(Result, n + 1);
  o := 0;
  i := 1;
  while i <= n do
  begin
    if Body[i] = '<' then
    begin
      j := TagEndAt(Body, i);
      if j > 0 then
      begin
        low := LowerCase(Copy(Body, i, j - i + 1));
        if (Length(low) > 2) and (low[2] = '/') then
          p := 3
        else
          p := 2;
        name := '';
        while (p <= Length(low)) and (low[p] >= 'a') and (low[p] <= 'z') do
        begin
          name := name + low[p];
          Inc(p);
        end;
        if IsFormatTagName(name) then
        begin
          i := j + 1;
          Continue;
        end;
        if (name = 'span') and (Pos('style=', low) > 0) then
        begin
          i := j + 1;
          Continue;
        end;
        Move(Body[i], Result[o + 1], j - i + 1);
        Inc(o, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    Move(Body[i], Result[o + 1], 1);
    Inc(o);
    Inc(i);
  end;
  SetLength(Result, o);
end;

function FmtCleanLeadTags(const Body: string): string;
var
  j, s, i: Integer;
  name: string;
begin
  Result := Body;
  { 开头连续的纯格式标签 }
  while (Result <> '') and (Result[1] = '<') do
  begin
    j := TagEndAt(Result, 1);
    if j <= 2 then
      Break;
    name := Copy(Result, 2, j - 2);
    if not IsFormatTagName(name) then
      Break;
    Delete(Result, 1, j);
  end;
  { 结尾连续的纯格式闭合标签 }
  while Result <> '' do
  begin
    s := Length(Result);
    if Result[s] <> '>' then
      Break;
    i := s;
    while (i > 1) and (Result[i] <> '<') do
      Dec(i);
    if (i = s) or (Result[i] <> '<') then
      Break;
    if Copy(Result, i, 2) <> '</' then
      Break;
    name := Copy(Result, i + 2, s - i - 2);
    if not IsFormatTagName(name) then
      Break;
    Delete(Result, i, s - i + 1);
  end;
end;

function FmtToPlainText(const Body: string): string;
var
  n, i, j, o: Integer;
  low: string;
begin
  n := Length(Body);
  SetLength(Result, n * 2 + 8);
  o := 0;
  i := 1;
  while i <= n do
  begin
    if Body[i] = '<' then
    begin
      j := TagEndAt(Body, i);
      if j > 0 then
      begin
        low := LowerCase(Copy(Body, i, j - i + 1));
        if (low = '<br>') or (low = '<br/>') or (low = '<br />') or
           (low = '</p>') or (low = '</li>') or (low = '</tr>') or
           (low = '<hr>') or (low = '<hr/>') or (low = '<hr />') then
        begin
          Inc(o);
          Result[o] := #10;
        end;
        i := j + 1;
        Continue;
      end;
    end;
    Inc(o);
    Result[o] := Body[i];
    Inc(i);
  end;
  SetLength(Result, o);
  Result := StringReplace(Result, #13, '', [rfReplaceAll]);
  while Pos(#10#10#10, Result) > 0 do
    Result := StringReplace(Result, #10#10#10, #10#10, [rfReplaceAll]);
end;

function FmtReplaceInRuns(const Html, Find, Replace: string;
  Flags: TReplaceFlags; out Count: Integer): string;
var
  i, j, n: Integer;
  run, u: string;
begin
  n := Length(Html);
  Result := '';
  Count := 0;
  i := 1;
  run := '';
  while i <= n do
  begin
    if Html[i] = '<' then
    begin
      j := TagEndAt(Html, i);
      if j > 0 then
      begin
        if run <> '' then
        begin
          u := StringReplace(run, Find, Replace, Flags);
          if u <> run then
            Inc(Count);
          Result := Result + u;
          run := '';
        end;
        Result := Result + Copy(Html, i, j - i + 1);
        i := j + 1;
        Continue;
      end;
    end;
    run := run + Html[i];
    Inc(i);
  end;
  if run <> '' then
  begin
    u := StringReplace(run, Find, Replace, Flags);
    if u <> run then
      Inc(Count);
    Result := Result + u;
  end;
end;

function FmtReplaceText(const Body, Find, Replace: string; ReplaceAll: Boolean;
  CaseSensitive: Boolean; out Count: Integer): string;
var
  flags: TReplaceFlags;
begin
  Count := 0;
  if Find = '' then
    Exit(Body);
  flags := [];
  if ReplaceAll then
    flags := flags + [rfReplaceAll];
  if not CaseSensitive then
    flags := flags + [rfIgnoreCase];
  Result := FmtReplaceInRuns(Body, Find, Replace, flags, Count);
end;

function FmtFindInBody(const Body, Term: string; CaseSensitive: Boolean;
  out CharOff, CharLen: Integer): Boolean;
var
  plain, t, src: string;
  p, i, cp, n: Integer;
begin
  Result := False;
  CharOff := -1;
  CharLen := 0;
  if Term = '' then
    Exit;
  plain := FmtVisibleSlice(Body, 0, VisibleLength(Body));
  if CaseSensitive then
  begin
    src := plain;
    t := Term;
  end
  else
  begin
    src := LowerCase(plain);
    t := LowerCase(Term);
  end;
  p := Pos(t, src);
  if p = 0 then
    Exit;
  CharOff := 0;
  i := 1;
  n := p - 1;
  while i <= n do
  begin
    cp := Utf8LenAt(plain, i);
    Inc(i, cp);
    Inc(CharOff);
  end;
  CharLen := 0;
  i := p;
  while (i <= Length(plain)) and (CharLen < Length(t)) do
  begin
    cp := Utf8LenAt(plain, i);
    Inc(i, cp);
    Inc(CharLen);
  end;
  Result := True;
end;

{ ================================================================== ini 开关 }

function FmtIniPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + SM_FMT_INI;
end;

function FmtGetSwitch(const AName: string; ADefault: Boolean): Boolean;
var
  ini: TIniFile;
  s: string;
begin
  Result := ADefault;
  if not FileExists(FmtIniPath) then
    Exit;
  ini := TIniFile.Create(FmtIniPath);
  try
    s := ini.ReadString('format', AName, BoolToStr(ADefault, True));
    Result := (s = '1') or (LowerCase(s) = 'true');
  finally
    ini.Free;
  end;
end;

procedure FmtSetSwitch(const AName: string; AValue: Boolean);
var
  ini: TIniFile;
begin
  ini := TIniFile.Create(FmtIniPath);
  try
    ini.WriteString('format', AName, BoolToStr(AValue, True));
  finally
    ini.Free;
  end;
end;

function FmtIsReadOnly(const ARoot: string; Slot: Integer): Boolean;
begin
  Result := FmtGetSwitch('ReadOnly.' + IntToStr(Slot), False);
end;

function FmtLooksUtf8(const S: string): Boolean;
var
  i, n, need, k, b: Integer;
begin
  Result := True;
  n := Length(S);
  i := 1;
  while i <= n do
  begin
    b := Ord(S[i]);
    if b < $80 then
    begin
      Inc(i);
      Continue;
    end
    else if (b and $E0) = $C0 then
      need := 1
    else if (b and $F0) = $E0 then
      need := 2
    else if (b and $F8) = $F0 then
      need := 3
    else
      Exit(False);
    for k := 1 to need do
    begin
      Inc(i);
      if (i > n) or ((Ord(S[i]) and $C0) <> $80) then
        Exit(False);
    end;
    Inc(i);
  end;
end;

function FmtAnsiToUtf8(const Body: string): string;
var
  i, n, o, b: Integer;
begin
  n := Length(Body);
  SetLength(Result, n * 2 + 4);
  o := 0;
  for i := 1 to n do
  begin
    b := Ord(Body[i]);
    if b < $80 then
    begin
      Inc(o);
      Result[o] := Char(b);
    end
    else
    begin
      Inc(o);
      Result[o] := Char($C0 or (b shr 6));
      Inc(o);
      Result[o] := Char($80 or (b and $3F));
    end;
  end;
  SetLength(Result, o);
end;

function FmtUtf8ToAnsi(const Body: string): string;
var
  i, n, o, b, cp, need, k: Integer;
begin
  n := Length(Body);
  SetLength(Result, n + 2);
  o := 0;
  i := 1;
  while i <= n do
  begin
    b := Ord(Body[i]);
    if b < $80 then
    begin
      Inc(o);
      Result[o] := Char(b);
      Inc(i);
      Continue;
    end;
    if (b and $E0) = $C0 then
    begin
      cp := b and $1F;
      need := 1;
    end
    else if (b and $F0) = $E0 then
    begin
      cp := b and $0F;
      need := 2;
    end
    else if (b and $F8) = $F0 then
    begin
      cp := b and $07;
      need := 3;
    end
    else
    begin
      Inc(o);
      Result[o] := '?';
      Inc(i);
      Continue;
    end;
    if i + need > n then
    begin
      Inc(o);
      Result[o] := '?';
      Inc(i);
      Continue;
    end;
    for k := 1 to need do
    begin
      Inc(i);
      cp := (cp shl 6) or (Ord(Body[i]) and $3F);
    end;
    Inc(i);
    if (cp > 0) and (cp <= $FF) then
    begin
      Inc(o);
      Result[o] := Char(cp);
    end
    else
    begin
      Inc(o);
      Result[o] := '?';
    end;
  end;
  SetLength(Result, o);
end;

function ElWindFmtKeyCommand(Key: Word; Shift: TShiftState): string;
var
  hasCtrl, hasShift: Boolean;
begin
  Result := '';
  hasCtrl := ssCtrl in Shift;
  hasShift := ssShift in Shift;
  if not hasCtrl then
  begin
    { 无 Ctrl 的：Tab / Shift+Tab 当缩进/取消缩进（原版也是这两个键） }
    if (Key = 9) and not hasShift then
      Exit('indent');
    if (Key = 9) and hasShift then
      Exit('outdent');
    Exit;
  end;
  case Key of
    Ord('B'): if hasShift then Result := 'bullet-list' else Result := 'bold';
    Ord('I'): Result := 'italic';
    Ord('U'): Result := 'underline';
    Ord('S'): if hasShift then Result := 'strike';
    Ord('L'): if hasShift then Result := 'bullet-list';
    Ord('N'): if hasShift then Result := 'number-list';
    Ord('H'): if hasShift then Result := 'hr';
    Ord('F'): Result := 'find';
    Ord('R'): Result := 'replace';
    Ord('J'): Result := 'align-justify';
    Ord('0'): if hasShift then Result := 'clear-format';
    Ord('='), Ord('+'): Result := 'size-up';
    Ord('-'), VK_SUBTRACT: Result := 'size-down';
    VK_ADD: Result := 'size-up';
    VK_UP: if hasShift then Result := 'sup';
    VK_DOWN: if hasShift then Result := 'sub';
  end;
end;

{ ================================================================== 数据层 }

type
  TFmtPaths = record
    Elements: string;
    TextRtx: string;
    TextMem: string;
    TextLst: string;
    TextPtr: string;
  end;

function FmtPathsOf(const ARoot: string): TFmtPaths;
var
  b: string;
begin
  b := IncludeTrailingPathDelimiter(ARoot);
  Result.Elements := b + 'elements';
  Result.TextRtx := b + 'registry' + PathDelim + 'Text.rtx';
  Result.TextMem := b + 'registry' + PathDelim + 'Text.mem';
  Result.TextLst := b + 'registry' + PathDelim + 'Text.lst';
  Result.TextPtr := b + 'registry' + PathDelim + 'Text.ptr';
end;

procedure AddWrite(var Files: TSMFileWrites; const APath: string;
  const AData: TBytes);
var
  n: Integer;
begin
  n := Length(Files);
  SetLength(Files, n + 1);
  Files[n].Path := APath;
  Files[n].Data := AData;
end;

function FmtWriteBody(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const NewBody: string; out Msg: string): Boolean;
var
  P: TFmtPaths;
  Rtx, Mem, Lst, Ptr: TBytes;
  rid, i, n, cpos: Integer;
  Specs, NewSpecs: TSMCompSpecs;
  extra: TSMFileWrites;
  Chains: TStringList;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '没有可写的元素（先打开集合并选中一个元素）';
    Exit;
  end;
  if FmtIsReadOnly(AColl.Root, Slot) then
  begin
    Msg := Format('组件 slot %d 是只读的（Text > Read only）', [Slot]);
    Exit;
  end;
  P := FmtPathsOf(AColl.Root);
  if not LoadFileBytes(P.TextRtx, Rtx) then
    SetLength(Rtx, 0);
  if not LoadFileBytes(P.TextMem, Mem) then
  begin
    Msg := 'registry\Text.mem 读不到：' + P.TextMem;
    Exit;
  end;
  if not LoadFileBytes(P.TextLst, Lst) then
    SetLength(Lst, 0);
  if not LoadFileBytes(P.TextPtr, Ptr) then
    SetLength(Ptr, 0);

  { 1. 新正文 = 新的 Text 成员（useCount=1、新 lst 节点；旧记录一个字节不动） }
  try
    rid := AddTextLinked(Rtx, Mem, Lst, Ptr, StrToBytes(NewBody), Slot);
  except
    on E: Exception do
    begin
      Msg := '文本注册表写入失败：' + E.Message;
      Exit;
    end;
  end;
  Chains := VerifyChains(Mem, Lst);
  try
    if Chains.Count > 0 then
    begin
      Msg := '文本链自检失败：' + Chains.Text;
      Exit;
    end;
  finally
    Chains.Free;
  end;

  { 2. 第一个 HTML 组件的 registryId 指到新成员 }
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  NewSpecs := Specs;
  i := -1;
  for n := 0 to High(NewSpecs) do
    if NewSpecs[n].TypeHeader = SM_COMP_HTML then
    begin
      i := n;
      Break;
    end;
  if i < 0 then
  begin
    Msg := Format('元素 slot %d 没有 HTML 组件，正文无处可放', [Slot]);
    Exit;
  end;
  NewSpecs[i].RegistryId := rid;

  { 3. 注册表四个文件 + 元素两个文件 + elements\<slot>.HTM 同一次两阶段提交 }
  SetLength(extra, 0);
  AddWrite(extra, P.TextRtx, Rtx);
  AddWrite(extra, P.TextMem, Mem);
  AddWrite(extra, P.TextLst, Lst);
  AddWrite(extra, P.TextPtr, Ptr);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, NewBody, True,
    False, 0, extra, Msg) then
  begin
    Msg := '落盘失败：' + Msg;
    Exit;
  end;
  Msg := Format('slot %d 新正文 = Text 成员 %d（%d 字节）',
    [Slot, rid, Length(NewBody)]);
  FmtLog(Msg);
  Result := True;
end;

{ ================================================================== 命令表 }

function FmtApplyToBody(const Body, ACommand: string;
  StartOff, EndOff: Integer; const AArg: string; out Msg: string): string;
var
  cmd, s, txt: string;
  n, p: Integer;
  whole: Boolean;
  bodyLen: Integer;
begin
  Result := Body;
  Msg := '';
  cmd := LowerCase(Trim(ACommand));
  s := AArg;
  bodyLen := VisibleLength(Body);
  whole := (StartOff < 0) or (EndOff <= StartOff) or (StartOff >= bodyLen);
  if StartOff < 0 then
    StartOff := 0;
  if whole then
  begin
    StartOff := 0;
    EndOff := bodyLen;
  end;
  txt := '';

  if cmd = 'bold' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<b>', '</b>');
    Msg := 'bold';
  end
  else if cmd = 'italic' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<i>', '</i>');
    Msg := 'italic';
  end
  else if cmd = 'underline' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<u>', '</u>');
    Msg := 'underline';
  end
  else if cmd = 'strike' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<s>', '</s>');
    Msg := 'strike-through';
  end
  else if cmd = 'sup' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<sup>', '</sup>');
    Msg := 'superscript';
  end
  else if cmd = 'sub' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<sub>', '</sub>');
    Msg := 'subscript';
  end
  else if cmd = 'size-up' then
  begin
    Result := FmtChangeFontSize(Body, StartOff, EndOff, 1);
    Msg := Format('font size +1 (从 %d)', [FmtFontSizeAt(Body, StartOff)]);
  end
  else if cmd = 'size-down' then
  begin
    Result := FmtChangeFontSize(Body, StartOff, EndOff, -1);
    Msg := Format('font size -1 (从 %d)', [FmtFontSizeAt(Body, StartOff)]);
  end
  else if cmd = 'font' then
  begin
    { AArg = 'Name,Pt' }
    p := LastDelimiter(',', s);
    if p = 0 then
      Result := FmtApplyFont(Body, StartOff, EndOff, Trim(s), 0)
    else
      Result := FmtApplyFont(Body, StartOff, EndOff,
        Trim(Copy(s, 1, p - 1)), StrToIntDef(Trim(Copy(s, p + 1, MaxInt)), 0));
    Msg := 'font ' + s;
  end
  else if cmd = 'font-default' then
  begin
    Result := FmtStripFmtTags(Body);
    Result := FmtSetStyleAttr(Result,
      RemoveCssProp(FmtGetStyleAttr(Result), 'font-family'));
    Result := FmtSetStyleAttr(Result,
      RemoveCssProp(FmtGetStyleAttr(Result), 'font-size'));
    Msg := 'default font (font tags + css removed)';
  end
  else if cmd = 'font-color' then
  begin
    Result := FmtApplyColor(Body, StartOff, EndOff, s, False);
    Msg := 'font color ' + s;
  end
  else if cmd = 'font-bg' then
  begin
    Result := FmtApplyColor(Body, StartOff, EndOff, s, True);
    Msg := 'background color ' + s;
  end
  else if cmd = 'align-left' then
  begin
    Result := FmtSetAlignment(Body, 'left');
    Msg := 'align left';
  end
  else if cmd = 'align-center' then
  begin
    Result := FmtSetAlignment(Body, 'center');
    Msg := 'align center';
  end
  else if cmd = 'align-right' then
  begin
    Result := FmtSetAlignment(Body, 'right');
    Msg := 'align right';
  end
  else if cmd = 'align-justify' then
  begin
    Result := FmtSetAlignment(Body, 'justify');
    Msg := 'align justify';
  end
  else if cmd = 'align-cycle' then
  begin
    case FmtGetAlignment(Body) of
      'left': Result := FmtSetAlignment(Body, 'center');
      'center': Result := FmtSetAlignment(Body, 'right');
      'right': Result := FmtSetAlignment(Body, 'justify');
      'justify', 'rtl': Result := FmtSetAlignment(Body, 'left');
    else
      Result := FmtSetAlignment(Body, 'left');
    end;
    Msg := 'alignment -> ' + FmtGetAlignment(Result);
  end
  else if cmd = 'align-default' then
  begin
    Result := FmtSetAlignment(Body, '');
    Msg := 'alignment cleared';
  end
  else if cmd = 'rtl' then
  begin
    if FmtGetAlignment(Body) = 'rtl' then
      Result := FmtSetAlignment(Body, 'left')
    else
      Result := FmtSetAlignment(Body, 'rtl');
    Msg := 'RTL flow -> ' + FmtGetAlignment(Result);
  end
  else if cmd = 'indent' then
  begin
    Result := FmtIndentRange(Body, StartOff, EndOff, False);
    Msg := 'indent';
  end
  else if cmd = 'outdent' then
  begin
    Result := FmtIndentRange(Body, StartOff, EndOff, True);
    Msg := 'outdent';
  end
  else if cmd = 'bullet-list' then
  begin
    Result := FmtMakeList(Body, StartOff, EndOff, False);
    Msg := 'bullet list';
  end
  else if cmd = 'number-list' then
  begin
    Result := FmtMakeList(Body, StartOff, EndOff, True);
    Msg := 'numbered list';
  end
  else if cmd = 'hr' then
  begin
    Result := FmtInsertHr(Body, EndOff);
    Msg := 'insert <hr>';
  end
  else if cmd = 'quote' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<blockquote>', '</blockquote>');
    Msg := 'preset: quote block';
  end
  else if cmd = 'code' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<pre>', '</pre>');
    Msg := 'preset: code block';
  end
  else if cmd = 'heading' then
  begin
    Result := FmtWrapRange(Body, StartOff, EndOff, '<h3>', '</h3>');
    Msg := 'preset: heading';
  end
  else if cmd = 'style-new' then
  begin
    Result := FmtSetStyleAttr(Body, ST_PRESET_NEW);
    Msg := 'new style: ' + ST_PRESET_NEW;
  end
  else if cmd = 'style-link' then
  begin
    if Trim(s) = '' then
      s := ST_PRESET_TITLE;
    Result := FmtSetStyleAttr(Body, MergeCss(FmtGetStyleAttr(Body), s));
    Msg := 'style += ' + s;
  end
  else if cmd = 'style-default' then
  begin
    Result := FmtSetStyleAttr(Body, '');
    Msg := 'default style (style attribute cleared)';
  end
  else if cmd = 'clear-format' then
  begin
    Result := FmtSetStyleAttr(FmtStripFmtTags(Body), '');
    Msg := 'formatting removed';
  end
  else if cmd = 'plain-text' then
  begin
    Result := FmtToPlainText(Body);
    Msg := 'converted to plain text';
  end
  else if cmd = 'clean-lead' then
  begin
    Result := FmtCleanLeadTags(Body);
    Msg := 'leading format tags removed';
  end
  else if cmd = 'parse-html' then
  begin
    Result := FmtParseEntities(Body);
    Msg := 'HTML entities parsed';
  end
  else if cmd = 'encode-utf8' then
  begin
    if FmtLooksUtf8(Body) then
      Msg := 'already UTF-8 (unchanged)'
    else
    begin
      Result := FmtAnsiToUtf8(Body);
      Msg := 'ANSI -> UTF-8';
    end;
  end
  else if cmd = 'ansi-unicode' then
  begin
    if FmtLooksUtf8(Body) then
      Msg := 'already UTF-8 (unchanged)'
    else
    begin
      Result := FmtAnsiToUtf8(Body);
      Msg := 'ANSI -> Unicode(UTF-8)';
    end;
  end
  else if cmd = 'decode-utf8' then
  begin
    if not FmtLooksUtf8(Body) then
      Msg := 'not UTF-8 (unchanged)'
    else
    begin
      Result := FmtUtf8ToAnsi(Body);
      Msg := 'UTF-8 -> ANSI';
    end;
  end
  else if cmd = 'case-lower' then
  begin
    Result := FmtChangeCase(Body, StartOff, EndOff, fcmLower);
    Msg := 'lowercase';
  end
  else if cmd = 'case-upper' then
  begin
    Result := FmtChangeCase(Body, StartOff, EndOff, fcmUpper);
    Msg := 'UPPERCASE';
  end
  else if cmd = 'case-sentence' then
  begin
    Result := FmtChangeCase(Body, StartOff, EndOff, fcmSentence);
    Msg := 'Sentence case';
  end
  else if cmd = 'unit-convert' then
  begin
    Result := FmtConvertUnits(Body, StartOff, EndOff);
    Msg := 'imperial -> metric';
  end
  else if cmd = 'replace' then
  begin
    { AArg = 'FIND=>REPL' 或 'FIND=>REPL=>one' }
    s := StringReplace(s, '=>', #1, [rfReplaceAll]);
    p := Pos(#1, s);
    if p > 0 then
    begin
      txt := Copy(s, 1, p - 1);
      s := Copy(s, p + 1, MaxInt);
      p := Pos(#1, s);
      if p > 0 then
      begin
        Result := FmtReplaceText(Body, txt, Copy(s, 1, p - 1),
          LowerCase(Copy(s, p + 1, MaxInt)) <> 'one', True, n);
        Msg := Format('replaced %d occurrence(s)', [n]);
      end
      else
      begin
        Result := FmtReplaceText(Body, txt, s, True, True, n);
        Msg := Format('replaced %d occurrence(s)', [n]);
      end;
    end
    else
      Msg := 'replace: 参数格式应为 FIND=>REPL';
  end
  else if cmd = 'paste-html' then
  begin
    if s = '' then
      Msg := 'paste HTML: 没有内容'
    else
    begin
      if whole then
        Result := s
      else
        Result := FmtReplaceRange(Body, StartOff, EndOff, s);
      Msg := Format('inserted %d bytes of HTML', [Length(s)]);
    end;
  end
  else
    Msg := 'unknown command: ' + ACommand;
end;

{ ================================================================== 查找/替换 }

function FmtFindAndSelect(AForm: TForm): Boolean;
var
  el: TElWind;
  body, term, msg, plain: string;
  off, len, slot, words, i, n, cp: Integer;
begin
  Result := False;
  if not (AForm is TElWind) then
    Exit;
  el := TElWind(AForm);
  slot := el.CurrentSlot;
  if slot < 1 then
    Exit;
  body := el.CurrentBodyText;
  if Trim(body) = '' then
  begin
    FmtStatus(AForm, 'find: 当前元素没有正文');
    Exit;
  end;
  term := Trim(ElWindAutoFind);
  if term = '' then
  begin
    if not InputQuery('Find in article', 'Find text:', term) then
    begin
      FmtStatus(AForm, 'find cancelled');
      Exit;
    end;
  end;
  term := Trim(term);
  if term = '' then
  begin
    FmtStatus(AForm, 'find: 空串');
    Exit;
  end;
  if not FmtFindInBody(body, term, False, off, len) then
  begin
    FmtStatus(AForm, Format('find "%s": 没找到', [term]));
    Exit;
  end;
  { 可见码点偏移 -> 第几个非空白词（SelectWordRange 的口径，0-based） }
  plain := FmtVisibleSlice(body, 0, VisibleLength(body));
  words := 0;
  i := 1;
  n := 0;
  while (i <= Length(plain)) and (n < off) do
  begin
    cp := Utf8LenAt(plain, i);
    if (not IsWsChar(plain[i])) and ((i = 1) or IsWsChar(plain[i - 1])) then
      Inc(words);
    Inc(i, cp);
    Inc(n);
  end;
  if words > 0 then
    Dec(words);
  Result := el.SelectWordRange(words, words);
  if Result then
    msg := Format('find "%s" -> char %d (word %d)', [term, off, words])
  else
    msg := Format('find "%s" -> char %d, 但面板里选不中', [term, off]);
  FmtStatus(AForm, msg);
end;

function FmtDoReplace(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  spec, findText, replText, body, msg, newBody: string;
  ok: Boolean;
begin
  Result := False;
  body := AColl.ElementBodyBySlot(Slot);
  spec := Trim(ElWindAutoReplace);
  if spec = '' then
  begin
    findText := '';
    replText := '';
    if not InputQuery('Search and replace', 'Find text:', findText) then
    begin
      FmtStatus(AForm, 'replace cancelled');
      Exit;
    end;
    if not InputQuery('Search and replace', 'Replace with:', replText) then
    begin
      FmtStatus(AForm, 'replace cancelled');
      Exit;
    end;
    spec := findText + '=>' + replText;
  end;
  newBody := FmtApplyToBody(body, 'replace', -1, -1, spec, msg);
  if newBody = body then
  begin
    FmtStatus(AForm, 'replace: ' + msg + '（正文没变）');
    Exit;
  end;
  ok := FmtWriteBody(AForm, AColl, Slot, newBody, msg);
  if ok then
  begin
    FmtStatus(AForm, 'replace: ' + msg);
    if AForm is TElWind then
      TElWind(AForm).ShowElement(Slot);
  end
  else
    FmtStatus(AForm, 'replace 失败：' + msg);
  Result := ok;
end;

{ ============================================================== 运行时菜单 }

procedure ElWindFmtInstall(AForm: TForm);
var
  pm: TPopupMenu;
  tb: TComponent;
  sub: TMenuItem;

  function AddFmtItem(const ACaption, ACommand: string): TFmtMenuItem;
  begin
    Result := TFmtMenuItem.Create(AForm);
    Result.Caption := ACaption;
    Result.Command := ACommand;
    Result.HostForm := AForm;
    FmtSetClick(Result);
    Result.Name := 'MIFmt' + StringReplace(ACommand, '-', '', [rfReplaceAll]);
    pm.Items.Add(Result);
  end;

  procedure AddSubItem(AParent: TMenuItem; const ACaption, ACommand: string);
  var
    mi: TFmtMenuItem;
  begin
    mi := TFmtMenuItem.Create(AForm);
    mi.Caption := ACaption;
    mi.Command := ACommand;
    mi.HostForm := AForm;
    FmtSetClick(mi);
    mi.Name := 'MIFmt' + StringReplace(ACommand, '-', '', [rfReplaceAll]);
    AParent.Add(mi);
  end;

begin
  if AForm = nil then
    Exit;
  if AForm.FindComponent(SM_FMT_MENU) is TPopupMenu then
    Exit;
  pm := TPopupMenu.Create(AForm);
  pm.Name := SM_FMT_MENU;
  AddFmtItem('&Bold', 'bold');
  AddFmtItem('&Italic', 'italic');
  AddFmtItem('&Underline', 'underline');
  AddFmtItem('&Strike through', 'strike');
  AddFmtItem('&Superscript', 'sup');
  AddFmtItem('&Subscript', 'sub');
  pm.Items.AddSeparator;
  AddFmtItem('&Bigger font', 'size-up');
  AddFmtItem('&Smaller font', 'size-down');
  AddFmtItem('&Font...', 'font-dialog');
  AddFmtItem('Font &color...', 'font-color');
  AddFmtItem('&Background color...', 'font-bg');
  AddFmtItem('&Default font', 'font-default');
  pm.Items.AddSeparator;
  sub := TMenuItem.Create(AForm);
  sub.Caption := '&Alignment';
  sub.Name := 'MIFmtAlignment';
  pm.Items.Add(sub);
  AddSubItem(sub, '&Left', 'align-left');
  AddSubItem(sub, '&Center', 'align-center');
  AddSubItem(sub, '&Right', 'align-right');
  AddSubItem(sub, '&Justify', 'align-justify');
  pm.Items.AddSeparator;
  AddFmtItem('Bullet &list', 'bullet-list');
  AddFmtItem('&Numbered list', 'number-list');
  AddFmtItem('&Indent', 'indent');
  AddFmtItem('&Outdent', 'outdent');
  AddFmtItem('&Horizontal line', 'hr');
  pm.Items.AddSeparator;
  AddFmtItem('Preset: &quote', 'quote');
  AddFmtItem('Preset: &code', 'code');
  AddFmtItem('Preset: &heading', 'heading');
  pm.Items.AddSeparator;
  AddFmtItem('&Plain text', 'plain-text');
  AddFmtItem('Clear &formatting', 'clear-format');
  pm.Items.AddSeparator;
  AddFmtItem('&Find...', 'find');
  AddFmtItem('&Replace...', 'replace');

  tb := AForm.FindComponent('FontBtn');
  if tb is TToolButton then
    TToolButton(tb).PopupMenu := pm;
  tb := AForm.FindComponent('PlainTextBtn');
  if tb is TToolButton then
    TToolButton(tb).PopupMenu := pm;
  FmtLog('installed runtime Text menu (' + IntToStr(pm.Items.Count) +
    ' items) on ' + AForm.Name);
end;

function FmtBindMenuHost(AForm: TForm; const ARoot: string): Boolean;
var
  c: TComponent;
  pm: TPopupMenu;
  i: Integer;
begin
  Result := False;
  c := AForm.FindComponent(SM_FMT_MENU);
  if not (c is TPopupMenu) then
    Exit;
  pm := TPopupMenu(c);
  for i := 0 to pm.Items.Count - 1 do
    if pm.Items[i] is TFmtMenuItem then
    begin
      TFmtMenuItem(pm.Items[i]).HostRoot := ARoot;
      Result := True;
    end;
end;

procedure FmtMenuClick(Sender: TObject);
var
  mi: TFmtMenuItem;
  coll: TSMCollection;
  el: TElWind;
begin
  if not (Sender is TFmtMenuItem) then
    Exit;
  mi := TFmtMenuItem(Sender);
  if (mi.HostForm = nil) or (not (mi.HostForm is TElWind)) then
    Exit;
  el := TElWind(mi.HostForm);
  if el.CurrentSlot < 1 then
    Exit;
  coll := nil;
  try
    { 菜单可能是很久以后点的（用户换过集合），所以不缓存 TSMCollection：
      按根路径新建一个实例，文件才是唯一真相。 }
    if mi.HostRoot <> '' then
    begin
      coll := TSMCollection.Create(mi.HostRoot);
      coll.Load;
    end;
    ElWindFmtRun(mi.HostForm, coll, el.CurrentSlot, mi.Command);
  finally
    coll.Free;
  end;
end;

{ 把普通过程包成 TNotifyEvent（OnClick 是 of object 方法指针，
  单元级过程需要 TMethod 这一层；Data=nil，所以过程里不能碰 Self）。 }
procedure FmtSetClick(AMenuItem: TMenuItem);
var
  m: TMethod;
begin
  m.Code := @FmtMenuClick;
  m.Data := nil;
  AMenuItem.OnClick := TNotifyEvent(m);
end;

{ ================================================================== 主入口 }

function FmtIsBodyCommand(const ACommand: string): Boolean;
const
  { 2026-12-02：补进 case-sentence / case-lower / case-upper。
    FmtApplyToBody 里这三个命令本来就实现了，只是白名单漏了它们，
    导致 MICapitalizeClick、Transliterateall1Click 和 uElWind 的同名项
    全部返回 False（日志里显示「未知的格式化命令」）。 }
  CMDS: array[0..39] of string =
    ('bold', 'italic', 'underline', 'strike', 'sup', 'sub', 'size-up', 'size-down',
     'font', 'font-default', 'font-color', 'font-bg',
     'align-left', 'align-center', 'align-right', 'align-justify', 'align-cycle',
     'align-default', 'rtl', 'indent', 'outdent', 'bullet-list', 'number-list',
     'hr', 'quote', 'code', 'heading', 'style-new', 'style-link', 'style-default',
     'clear-format', 'plain-text', 'clean-lead', 'parse-html',
     'encode-utf8', 'decode-utf8', 'ansi-unicode',
     'case-sentence', 'case-lower', 'case-upper');
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(CMDS) do
    if ACommand = CMDS[i] then
      Exit(True);
end;

function FmtRunFontDialog(AForm: TForm): string;
var
  dlg: TFontDialog;
begin
  Result := Trim(ElWindAutoFont);
  if Result <> '' then
    Exit;
  dlg := TFontDialog.Create(AForm);
  try
    if dlg.Execute then
      Result := dlg.Font.Name + ',' + IntToStr(dlg.Font.Size);
  finally
    dlg.Free;
  end;
end;

function FmtRunColorDialog(AForm: TForm): string;
var
  dlg: TColorDialog;
begin
  Result := Trim(ElWindAutoColor);
  if Result <> '' then
    Exit;
  dlg := TColorDialog.Create(AForm);
  try
    if dlg.Execute then
      Result := FmtColorHex(dlg.Color);
  finally
    dlg.Free;
  end;
end;

function FmtDumpStyleFile(AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  fn, css, body: string;
  sl: TStringList;
begin
  Result := False;
  Msg := '';
  body := AColl.ElementBodyBySlot(Slot);
  css := FmtGetStyleAttr(body);
  if Trim(css) = '' then
  begin
    Msg := 'edit file: 这个组件没有样式（Style > New style 先建一个）';
    Exit;
  end;
  fn := IncludeTrailingPathDelimiter(AColl.Root) + 'elements' +
        PathDelim + 'style-' + IntToStr(Slot) + '.css';
  sl := TStringList.Create;
  try
    sl.Text := '/* SuperMemo element ' + IntToStr(Slot) +
               ' inline style (smelwindfmt) */' + LineEnding +
               'div#' + SM_FMT_DIV_ID + ' { ' + css + ' }';
    try
      sl.SaveToFile(fn);
    except
      on E: Exception do
      begin
        Msg := 'edit file: 写不进 ' + fn + '：' + E.Message;
        Exit;
      end;
    end;
  finally
    sl.Free;
  end;
  Msg := 'edit file: 样式已写成 ' + fn;
  Result := True;
end;

function ElWindFmtRun(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  el: TElWind;
  cmd, body, arg, msg, newBody, applyMsg: string;
  sel: TSMSelection;
  hasSel, ok, flag: Boolean;
  s, e: Integer;
begin
  Result := False;
  if AForm = nil then
    Exit;
  ElWindFmtInstall(AForm);
  cmd := LowerCase(Trim(ACommand));
  if cmd = '' then
    Exit;

  if AColl <> nil then
    FmtBindMenuHost(AForm, AColl.Root);

  el := nil;
  if AForm is TElWind then
    el := TElWind(AForm);
  sel.StartOffset := 0;
  sel.EndOffset := 0;
  sel.Text := '';
  hasSel := False;
  if el <> nil then
    hasSel := el.CurrentSelection(sel);

  { ---- 不需要正文 / 集合的命令 ---- }
  if cmd = 'rtl-default' then
  begin
    flag := FmtGetSwitch('DefaultRTL', False);
    FmtSetSwitch('DefaultRTL', not flag);
    FmtStatus(AForm, 'RTL alignments = ' + BoolToStr(not flag, True));
    Exit(True);
  end;
  if cmd = 'case-sensitive' then
  begin
    flag := FmtGetSwitch('CaseSensitive', False);
    FmtSetSwitch('CaseSensitive', not flag);
    FmtStatus(AForm, 'case sensitive = ' + BoolToStr(not flag, True));
    Exit(True);
  end;
  if cmd = 'transparent' then
  begin
    flag := FmtGetSwitch('Transparent', False);
    FmtSetSwitch('Transparent', not flag);
    FmtStatus(AForm, 'transparent = ' + BoolToStr(not flag, True));
    Exit(True);
  end;
  if cmd = 'find' then
    Exit(FmtFindAndSelect(AForm));
  if cmd = 'spell-check' then
  begin
    FmtStatus(AForm, 'spell-check: 复刻版没有词典（uSpellDlg 仍是占位窗体）');
    Exit(True);
  end;

  if (AColl = nil) or (Slot < 1) then
  begin
    FmtStatus(AForm, '格式化需要先打开集合并显示一个元素');
    Exit(False);
  end;
  body := AColl.ElementBodyBySlot(Slot);
  arg := '';

  if cmd = 'read-only' then
  begin
    flag := FmtGetSwitch('ReadOnly.' + IntToStr(Slot), False);
    FmtSetSwitch('ReadOnly.' + IntToStr(Slot), not flag);
    FmtStatus(AForm, Format('slot %d read-only = %s',
      [Slot, BoolToStr(not flag, True)]));
    Exit(True);
  end
  else if cmd = 'font-dialog' then
  begin
    arg := FmtRunFontDialog(AForm);
    if arg = '' then
    begin
      FmtStatus(AForm, 'font: 取消');
      Exit(False);
    end;
    cmd := 'font';
  end
  else if cmd = 'font-color' then
  begin
    arg := FmtRunColorDialog(AForm);
    if arg = '' then
    begin
      FmtStatus(AForm, 'font color: 取消');
      Exit(False);
    end;
  end
  else if cmd = 'font-bg' then
  begin
    arg := FmtRunColorDialog(AForm);
    if arg = '' then
    begin
      FmtStatus(AForm, 'background color: 取消');
      Exit(False);
    end;
  end
  else if cmd = 'replace' then
    Exit(FmtDoReplace(AForm, AColl, Slot))
  else if cmd = 'paste-html' then
  begin
    arg := Trim(ElWindAutoText);
    if arg = '' then
      arg := Clipboard.AsText;
    if arg = '' then
    begin
      FmtStatus(AForm, 'paste HTML: 剪贴板是空的');
      Exit(False);
    end;
  end
  else if cmd = 'style-editfile' then
  begin
    ok := FmtDumpStyleFile(AColl, Slot, msg);
    FmtStatus(AForm, msg);
    Exit(ok);
  end
  else if cmd = 'style-edit' then
  begin
    arg := Trim(ElWindAutoStyle);
    if arg = '' then
    begin
      arg := FmtGetStyleAttr(body);
      if not InputQuery('Edit style', 'CSS for the component:', arg) then
      begin
        FmtStatus(AForm, 'edit style: 取消');
        Exit(False);
      end;
    end;
    cmd := 'style-link';
  end
  else if cmd = 'style-link' then
  begin
    if Trim(ElWindAutoStyle) <> '' then
      arg := ElWindAutoStyle;
  end;

  if not FmtIsBodyCommand(cmd) then
  begin
    FmtStatus(AForm, '未知的格式化命令：' + ACommand);
    Exit(False);
  end;

  s := -1;
  e := -1;
  if hasSel then
  begin
    s := sel.StartOffset;
    e := sel.EndOffset;
  end;
  newBody := FmtApplyToBody(body, cmd, s, e, arg, applyMsg);
  if newBody = body then
  begin
    FmtStatus(AForm, Format('%s：正文没有变化（%s）', [cmd, applyMsg]));
    Exit(True);
  end;
  ok := FmtWriteBody(AForm, AColl, Slot, newBody, msg);
  if ok then
  begin
    FmtStatus(AForm, Format('%s：%s；%s', [cmd, applyMsg, msg]));
    if el <> nil then
      el.ShowElement(Slot);
  end
  else
    FmtStatus(AForm, Format('%s 失败：%s', [cmd, msg]));
  Result := ok;
end;

{ ================================================================== 自检 }

function FmtSelfTest: Integer;
var
  b, r: string;
  n: Integer;

  procedure Check(const AName: string; ACond: Boolean);
  begin
    if ACond then
      WriteLn('ok   ', AName)
    else
    begin
      WriteLn('FAIL ', AName);
      Inc(Result);
    end;
  end;

begin
  Result := 0;
  b := 'AAA first paragraph'#13#10'BBB second paragraph'#13#10'CCC';
  r := FmtWrapRange(b, 4, 9, '<b>', '</b>');
  Check('wrap-range bold', Pos('<b>first</b>', r) > 0);
  Check('wrap-range keeps prefix', Pos('AAA ', r) = 1);
  Check('wrap empty range = unchanged', FmtWrapRange(b, 5, 5, '<b>', '</b>') = b);
  r := FmtSetAlignment(b, 'center');
  Check('align center wraps', Pos('<div id="smfmt" align="center">', r) = 1);
  Check('align center closes',
    (Length(r) > 6) and (Copy(r, Length(r) - 5, 6) = '</div>'));
  Check('align get center', FmtGetAlignment(r) = 'center');
  r := FmtSetAlignment(r, 'right');
  Check('align replaces (no nesting)', Pos('align="center"', r) = 0);
  Check('align get right', FmtGetAlignment(r) = 'right');
  r := FmtSetAlignment(r, 'justify');
  Check('align justify via css', FmtGetAlignment(r) = 'justify');
  r := FmtSetAlignment(b, '');
  Check('align clear', FmtGetAlignment(r) = 'default');
  r := FmtSetStyleAttr(b, 'font-family:Georgia');
  Check('style attr set', Pos('style="font-family:Georgia"', r) > 0);
  r := FmtSetStyleAttr(r, '');
  Check('style attr clear', FmtGetStyleAttr(r) = '');
  r := FmtApplyColor(b, 0, 3, '#ff0000', False);
  Check('color wrap', Pos('<font color=#ff0000>AAA</font>', r) = 1);
  r := FmtApplyColor('AAA', 0, 0, '#00ff00', True);
  Check('bg color whole', Pos('background-color:#00ff00', r) > 0);
  r := FmtApplyFont(b, 0, 3, 'Arial', 16);
  Check('font wrap', Pos('<font face="Arial" size=5>AAA</font>', r) = 1);
  Check('font size map', FmtFontSizeToHtml(12) = 3);
  r := FmtApplyFont('AAA', 0, 0, 'Arial', 16);
  Check('font whole via css', Pos('font-family:Arial', r) > 0);
  r := FmtInsertHr(b, 0);
  Check('hr insert', Pos('<hr>', r) = 1);
  r := FmtMakeList(b, 0, 17, False);
  Check('bullet list', Pos('<ul><li>AAA first paragraph</li></ul>', r) = 1);
  r := FmtMakeList(b, 0, 17, True);
  Check('number list', Pos('<ol><li>', r) = 1);
  r := FmtReplaceRange(b, 0, 3, 'zzz');
  Check('replace range', Copy(r, 1, 14) = 'zzz first para');
  Check('case upper', Pos('FIRST', FmtChangeCase(b, 4, 9, fcmUpper)) > 0);
  Check('case lower', Pos('aaa', FmtChangeCase(b, 0, 3, fcmLower)) = 1);
  Check('case sentence',
    Pos('Aaa bbb', FmtChangeCase('aaa bbb', 0, 7, fcmSentence)) = 1);
  r := FmtToPlainText('<b>one</b><br><i>two</i>');
  Check('plain text', r = 'one'#10'two');
  r := FmtStripFmtTags('<b>x</b><span class=extract>y</span>');
  Check('strip format keeps span class',
    (Pos('<b>', r) = 0) and (Pos('class=extract', r) > 0));
  Check('clean lead', FmtCleanLeadTags('<b><i>lead</i></b>') = 'lead');
  Check('clean lead keeps text', FmtCleanLeadTags('<b>lead</b>tail') = 'leadtail');
  Check('parse entities', FmtParseEntities('a &lt;b&gt; c') = 'a <b> c');
  Check('unit convert', Pos('2.54 cm', FmtConvertUnits('1 in', 0, 4)) > 0);
  r := FmtReplaceText('AAA<b>AAA</b>', 'AAA', 'BBB', True, True, n);
  Check('replace in runs', (n = 2) and (Pos('BBB<b>BBB</b>', r) = 1));
  Check('find in body',
    FmtFindInBody('AAA first'#13#10'BBB second', 'second', True, n, n));
  Check('visible slice',
    FmtVisibleSlice('<b>AA</b>'#13#10'BB', 2, 5) = #13#10'B');
  Check('indent wraps',
    Pos('<blockquote>', FmtIndentRange(b, 0, 3, False)) = 1);
  Check('outdent removes',
    Pos('<blockquote>', FmtIndentRange(
      FmtIndentRange(b, 0, 3, False), 0, 3, True)) = 0);
end;

end.
