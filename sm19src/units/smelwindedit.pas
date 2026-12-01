unit smelwindedit;
{ 元素窗口「剩余菜单」的实现（第八轮 T7）。

  ── 范围 ────────────────────────────────────────────────────────────
  本单元接管 uElWind.pas 里剩下的 258 个 DispatchAction 占位里挑出来的
  100 个，按价值分成六组：

    ① 菜单弹出 / 子菜单容器          9 个   （点了不再弹「Not implemented」）
    ② 文本操作与剪贴板              24 个   （Copy/Cut/Paste/Delete/全选/撤销/
                                             高亮/忽略/删除前后文/元素级 Copy）
    ③ 阅读位置（read-point）         3 个   （Set / Go to / Clear）
    ④ 发送与引用                     8 个   （剪贴板 + 默认邮件客户端）
    ⑤ 元素属性与跳转                20 个   （标题/类型/删除/移动/Ancestor/兄弟）
    ⑥ 朗读与本机程序 + 其它界面      36 个   （SAPI 朗读、默认程序打开、布局、
                                             背景、MCT、闹钟、组件导入）

  ── 为什么单独建单元 ────────────────────────────────────────────────
  沿用 T1/T4/T5/T6 定下的规矩（见 smelwindcomp.pas 单元头）：
    * units/uElWind.pas 只保留「事件转发」：handler 里调 ElWindEditRun 一行，
      然后保留原来的 DispatchAction 调用点（WiredAction）；
    * 业务、数据层全部在本单元；
    * 本单元的 interface 不 uses uElWind，只吃 TForm，所以不构成接口环。
      implementation 段 uses uElWind 拿 TElWind 的 public 成员
      （ShowElement / CurrentSelection / SelectWordRange / BodyWordCount /
      CurrentBodyText），和 smelwindfmt.pas 完全同一条路子。

  ── 写盘路径（和 smextract / smcloze / smelwindfmt 完全同一条） ─────
    1. 读正文 AColl.ElementBodyBySlot(Slot)（= 第一个 HTML 组件的
       registryId 指向的 Text 成员）；
    2. 在正文里做纯字符串操作（可见码点偏移，标签不参与计数）；
    3. 写回走 smelwindfmt.FmtWriteBody：新建 Text 成员 + 四份注册表文件 +
       第一个 HTML 组件的 registryId 改指新成员 + elements\<slot>.HTM，
       一次 smextract.CommitFiles 两阶段提交；
    4. 组件组的增删走 smelwindcomp.ElWindWriteComponentsEx（同样两阶段）。
  绝不发明新的写文件流程。

  ── 选区口径 ────────────────────────────────────────────────────────
  TElWind.CurrentSelection 给的是「可见码点」偏移（smextract.MarkSelection /
  smelwindfmt.FmtReplaceRange 的口径：标签不计入）。本单元统一用
  FmtVisibleSlice / FmtReplaceRange / FmtWrapRange 处理，和 Extract/Cloze/
  格式化菜单完全一致。

  ── 不碰的东西 ──────────────────────────────────────────────────────
  不改任何 .lfm、不改 sm19.lpi、不碰 C:\supermemo\systems 原始集合。
  需要外部依赖的入口（YouTube / Wikipedia / 下载器 / OLE 对象 / 引用注册表
  的真实存储格式未解）保持 DispatchAction，见 ELWIND_REMAINING_REPORT.md。

  ── 自动化开关 ──────────────────────────────────────────────────────
  全部走命令行，不需要改 sm19.lpr：
    --auto-silent=1      不弹任何消息框（只写日志），自动化必用
    --auto-title=TEXT    跳过「改标题」输入框
    --auto-goto=N        跳过「跳到元素号」输入框
    --auto-number=N      通用数字参数（父元素 / 移动目标 / 数量）
    --auto-text=TEXT     跳过「插入文本」输入框
    --auto-color=#RRGGBB 跳过取色对话框
    --auto-nomail=1      修改/发送类动作只写剪贴板，不启动邮件客户端
    --auto-noshell=1     不启动任何外部程序（View file / Web search ...）
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, smcollection;

const
  SME_LOG_NAME = 'sm19edit.log';
  SME_INI_NAME = 'sm19edit.ini';
  { 撤销栈深度（只在本进程内存里，不落盘：原版的组件级 Undo 也不是持久化的） }
  SME_UNDO_MAX = 24;
  { 高亮 / 忽略 用的包裹标签 }
  SME_HIGHLIGHT_OPEN  = '<span style="background-color:#ffff00">';
  SME_HIGHLIGHT_CLOSE = '</span>';
  SME_IGNORE_OPEN     = '<span class="ignore">';
  { 背景排布（只落在 sm19edit.ini 里：原版的元素背景图存储格式未解，
    这里只保存「当前是哪一种排布」这个界面状态） }
  SME_BCKG_NAMES: array[0..3] of string = ('topleft', 'center', 'tile', 'stretch');

var
  { 日志文件（--auto-log=... 可改；默认 exe 目录下的 sm19edit.log） }
  EditLogPath: string = '';
  { ---- 自动化开关（默认空/False = 走真实交互） ---- }
  EditAutoTitle: string = '';
  EditAutoGoto: string = '';
  EditAutoNumber: string = '';
  EditAutoText: string = '';
  EditAutoColor: string = '';
  EditAutoNoMail: Boolean = False;
  EditAutoNoShell: Boolean = False;
  EditSilent: Boolean = False;

{ 主入口：uElWind 的每个 handler 一行调它。
  返回 True = 数据或集合文件真的变了，handler 据此调 RefreshAfterEdit。 }
function ElWindEditRun(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;

{ 本单元认得的全部命令名（100 个；报告与自检用）。调用方负责 Free。 }
function ElWindEditCommands: TStringList;

{ 命令表自检：100 条、无重复、每条都有分组。返回失败项数，Report 由调用方创建。 }
function ElWindEditSelfTest(out Report: TStringList): Integer;

{ 命令 → 所属分组（①..⑥），报告用。未知命令返回 ''。 }
function ElWindEditGroupOf(const ACommand: string): string;

function ElWindEditLogText: string;
procedure ElWindEditLog(const S: string);

implementation

uses
  LCLIntf, LCLType, Dialogs, Controls, Menus, Graphics, Clipbrd, ComObj, IniFiles,
  StdCtrls, ComCtrls, Math,
  smextract, smtextreg, smcompon, smcomponwr, smwrite, smmedia, smnav,
  smelementops, smelwindcomp, smelwindfmt, smelwindlearn, smactions,
  uElWind;

const
  { 组件组块内：+8 计数、+9 skip、+11 参数块（= smcompon.RP_* 的基准） }
  SME_GROUP_COUNT_OFF = 8;
  SME_GROUP_SKIP_OFF  = 9;
  SME_GROUP_RES_OFF   = 11;
  { 参数块至少要够到 RP_SCROLL + 4 }
  SME_RES_MIN = 39;

type
  TEditPaths = record
    Root: string;
    ElementInfo: string;
    Compon: string;
    Elements: string;
    TextRtx: string;
    TextMem: string;
    TextLst: string;
    TextPtr: string;
  end;

  TEditUndo = record
    Root: string;
    Slot: Integer;
    Body: string;
  end;

var
  EditLog: TStringList = nil;
  EditUndo: array of TEditUndo;
  EditUndoLen: Integer = 0;
  EditVoice: OleVariant;
  EditVoiceReady: Boolean = False;
  EditVoiceBroken: Boolean = False;

{ ================================================================= 基础工具 }

function EdOpt(const AName, ADefault: string): string;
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

procedure ElWindEditLog(const S: string);
begin
  if EditLog = nil then
    EditLog := TStringList.Create;
  EditLog.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
  if EditLog.Count > 4000 then
    EditLog.Delete(0);
  try
    if EditLogPath = '' then
      EditLogPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
        SME_LOG_NAME;
    EditLog.SaveToFile(EditLogPath);
  except
    { 日志写不了也不能影响功能 }
  end;
end;

function ElWindEditLogText: string;
begin
  if EditLog = nil then
    Result := ''
  else
    Result := EditLog.Text;
end;

procedure EdInfo(const S: string);
begin
  ElWindEditLog('  ' + S);
end;

procedure EdErr(const S: string);
begin
  ElWindEditLog('ERR ' + S);
  if not EditSilent then
    MessageDlg('元素窗口', S, mtWarning, [mbOK], 0);
end;

function EdPaths(const ARoot: string): TEditPaths;
var
  b: string;
begin
  b := IncludeTrailingPathDelimiter(ARoot);
  Result.Root := b;
  Result.ElementInfo := b + 'info' + PathDelim + 'ElementInfo.dat';
  Result.Compon := b + 'info' + PathDelim + 'compon.dat';
  Result.Elements := b + 'elements';
  Result.TextRtx := b + 'registry' + PathDelim + 'Text.rtx';
  Result.TextMem := b + 'registry' + PathDelim + 'Text.mem';
  Result.TextLst := b + 'registry' + PathDelim + 'Text.lst';
  Result.TextPtr := b + 'registry' + PathDelim + 'Text.ptr';
end;

function EdReadBytes(const Path: string; out Data: TBytes): Boolean;
var
  st: TFileStream;
begin
  Result := False;
  SetLength(Data, 0);
  if not FileExists(Path) then
    Exit;
  try
    st := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Data, st.Size);
      if st.Size > 0 then
        st.ReadBuffer(Data[0], st.Size);
      Result := True;
    finally
      st.Free;
    end;
  except
    SetLength(Data, 0);
    Result := False;
  end;
end;

{ string 的原始字节（不做编码转换；正文里的 UTF-8 字节必须原样进出） }
function EdStrBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

procedure EdAddWrite(var Files: TSMFileWrites; const Path: string;
  const Data: TBytes);
var
  n: Integer;
begin
  n := Length(Files);
  SetLength(Files, n + 1);
  Files[n].Path := Path;
  Files[n].Data := Data;
end;

function EdGetI32(const D: TBytes; Off: Integer): LongInt; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure EdPutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

{ ============================================================== 标题 / 正文 }

{ 元素标题：记录 +2 的 titleTextId -> 文本池成员（和 smcollection.ElementText 同一条） }
function EdTitleOf(AColl: TSMCollection; Slot: Integer): string;
var
  els: TSMElements;
begin
  Result := '';
  if (AColl = nil) or (Slot < 1) then
    Exit;
  els := AColl.Elements;
  if Slot > Length(els) then
    Exit;
  if els[Slot - 1].TitleId = SM_FREE_TITLE_ID then
    Exit;
  Result := AColl.ElementText(els[Slot - 1].TitleId);
end;

function EdBodyOf(AColl: TSMCollection; Slot: Integer): string;
begin
  Result := '';
  if (AColl = nil) or (Slot < 1) then
    Exit;
  try
    Result := AColl.ElementBodyBySlot(Slot);
  except
    Result := '';
  end;
end;

{ 任何文本注册表成员（组件 registryId -> 文本 / 媒体名） }
function EdTextById(AColl: TSMCollection; Id: Integer): string;
var
  recs: TSMTextRecords;
  i: Integer;
begin
  Result := '';
  if (AColl = nil) or (Id <= 0) then
    Exit;
  recs := AColl.TextPool('Text');
  for i := 0 to High(recs) do
    if recs[i].A = Id then
      Exit(recs[i].Text);
end;

{ registryId -> 媒体文件路径（Image / Sound / Video 三个族都试） }
function EdMediaPathOf(AColl: TSMCollection; Id: Integer; out Path: string): Boolean;
begin
  Result := False;
  Path := '';
  if (AColl = nil) or (Id <= 0) then
    Exit;
  if MediaFilePath(AColl, mkImage, Id, Path) and (Path <> '') then
    Exit(True);
  if MediaFilePath(AColl, mkSound, Id, Path) and (Path <> '') then
    Exit(True);
  if MediaFilePath(AColl, mkVideo, Id, Path) and (Path <> '') then
    Exit(True);
  Path := '';
end;

{ ================================================================== 撤销栈 }

procedure EdPushUndo(AColl: TSMCollection; Slot: Integer; const Body: string);
var
  i: Integer;
begin
  if AColl = nil then
    Exit;
  if EditUndoLen >= SME_UNDO_MAX then
  begin
    for i := 1 to High(EditUndo) do
      EditUndo[i - 1] := EditUndo[i];
    Dec(EditUndoLen);
  end;
  if Length(EditUndo) < SME_UNDO_MAX then
    SetLength(EditUndo, Length(EditUndo) + 1);
  EditUndo[EditUndoLen].Root := AColl.Root;
  EditUndo[EditUndoLen].Slot := Slot;
  EditUndo[EditUndoLen].Body := Body;
  Inc(EditUndoLen);
end;

{ 写正文：先压栈（旧正文），再走 smelwindfmt.FmtWriteBody 的两阶段提交。 }
function EdSetBody(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const NewBody: string; out Msg: string): Boolean;
var
  old: string;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '还没有打开集合或没有当前元素';
    Exit;
  end;
  old := EdBodyOf(AColl, Slot);
  if old = NewBody then
  begin
    Msg := '正文没有变化';
    Exit;
  end;
  if not FmtWriteBody(AForm, AColl, Slot, NewBody, Msg) then
    Exit;
  EdPushUndo(AColl, Slot, old);
  Result := True;
end;

function EdUndo(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  i: Integer;
  e: TEditUndo;
  hit: Integer;
begin
  Result := False;
  Msg := '';
  hit := -1;
  for i := EditUndoLen - 1 downto 0 do
    if (EditUndo[i].Root = AColl.Root) and (EditUndo[i].Slot = Slot) then
    begin
      hit := i;
      Break;
    end;
  if hit < 0 then
  begin
    Msg := '没有可撤销的正文修改（本进程内）';
    Exit;
  end;
  e := EditUndo[hit];
  for i := hit + 1 to EditUndoLen - 1 do
    EditUndo[i - 1] := EditUndo[i];
  Dec(EditUndoLen);
  Msg := '';
  if not FmtWriteBody(AForm, AColl, Slot, e.Body, Msg) then
    Exit;
  Msg := Format('撤销到 %d 字节的正文', [Length(e.Body)]);
  Result := True;
end;

{ ============================================================ 选区 / 导航 }

{ 当前 UI 选区（可见码点偏移）。没有选区返回 False。 }
function EdSelection(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out s, e: Integer; out Txt: string): Boolean;
var
  sel: TSMSelection;
begin
  Result := False;
  s := 0;
  e := 0;
  Txt := '';
  if AForm = nil then
    Exit;
  if not TElWind(AForm).CurrentSelection(sel) then
    Exit;
  s := sel.StartOffset;
  e := sel.EndOffset;
  { CurrentSelection 给的是可见码点偏移；正文自己按同一口径切一遍更可靠 }
  Txt := FmtVisibleSlice(EdBodyOf(AColl, Slot), s, e);
  Result := e > s;
end;

function EdShowSlot(AForm: TForm; Slot: Integer; const Kind: string): Boolean;
begin
  Result := False;
  if (AForm = nil) or (Slot < 1) then
    Exit;
  TElWind(AForm).ShowElement(Slot);
  EdInfo(Format('%s -> slot %d', [Kind, Slot]));
  Result := True;
end;

{ 按 contents 树/顺序导航（smnav），成功就切过去 }
function EdNav(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AKind: string): Boolean;
var
  conts: TSMContents;
  r: TNavigationResult;
begin
  Result := False;
  if (AColl = nil) or (Slot < 1) then
  begin
    EdErr('还没有打开集合或没有当前元素');
    Exit;
  end;
  conts := AColl.Contents;
  if AKind = 'parent' then
    r := NavigateParent(conts, Slot)
  else if AKind = 'first-child' then
    r := NavigateFirstChild(conts, Slot)
  else if AKind = 'last-child' then
    r := NavigateLastChild(conts, Slot)
  else if AKind = 'prev-sibling' then
    r := NavigatePrevSibling(conts, Slot)
  else if AKind = 'next-sibling' then
    r := NavigateNextSibling(conts, Slot)
  else if AKind = 'prev-order' then
    r := NavigatePrevInOrder(conts, Slot)
  else if AKind = 'next-order' then
    r := NavigateNextInOrder(conts, Slot)
  else if AKind = 'root' then
    r := NavigateToRoot(conts, Slot)
  else
  begin
    EdErr('未知的导航类型：' + AKind);
    Exit;
  end;
  if r.Slot < 1 then
  begin
    EdErr(Format('%s 走不通（slot %d）：%s', [AKind, Slot, r.Reason]));
    Exit;
  end;
  EdInfo(Format('%s: slot %d -> %d（%s）', [AKind, Slot, r.Slot, r.Kind]));
  Result := EdShowSlot(AForm, r.Slot, AKind);
end;

{ =========================================================== 组件 / 注册表 }

{ 当前元素当前选中的组件（组件条没选中时退回第一个） }
function EdSelectedSpec(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Spec: TSMCompSpec; out Idx: Integer; out Cpos: Integer): Boolean;
var
  Specs: TSMCompSpecs;
begin
  Result := False;
  Idx := -1;
  Cpos := SM_NO_COMPON;
  if (AColl = nil) or (Slot < 1) then
    Exit;
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
    Exit;
  if Length(Specs) = 0 then
    Exit;
  Idx := ElWindSelectedComponent(AForm);
  if (Idx < 0) or (Idx > High(Specs)) then
    Idx := 0;
  Spec := Specs[Idx];
  Result := True;
end;

{ 组件的可读内容：HTML/Text 取注册表文本，媒体取文件路径 }
function EdComponentContent(AColl: TSMCollection; const Spec: TSMCompSpec;
  out Text: string; out IsMedia: Boolean; out MediaPath: string): Boolean;
begin
  Result := False;
  Text := '';
  IsMedia := False;
  MediaPath := '';
  if AColl = nil then
    Exit;
  if (Spec.TypeHeader = SM_COMP_HTML) or (Spec.TypeHeader = SM_COMP_TEXT) or
     (Spec.TypeHeader = SM_COMP_RTF) then
  begin
    Text := EdTextById(AColl, Spec.RegistryId);
    Result := True;
    Exit;
  end;
  if EdMediaPathOf(AColl, Spec.RegistryId, MediaPath) then
  begin
    IsMedia := True;
    Text := '';
    Result := True;
  end;
end;

{ 新建一条 Text 成员（useCount=1）。返回成员号和四份注册表的新字节。 }
function EdNewTextRecord(AColl: TSMCollection; Slot: Integer; const Text: string;
  out Rid: Integer; out Rtx, Mem, Lst, Ptr: TBytes; out Msg: string): Boolean;
var
  P: TEditPaths;
  Chains: TStringList;
begin
  Result := False;
  Rid := 0;
  Msg := '';
  P := EdPaths(AColl.Root);
  if not EdReadBytes(P.TextRtx, Rtx) then
    SetLength(Rtx, 0);
  if not EdReadBytes(P.TextMem, Mem) then
  begin
    Msg := '读不到 registry\Text.mem';
    Exit;
  end;
  if not EdReadBytes(P.TextLst, Lst) then
    SetLength(Lst, 0);
  if not EdReadBytes(P.TextPtr, Ptr) then
    SetLength(Ptr, 0);
  try
    Rid := AddTextLinked(Rtx, Mem, Lst, Ptr, EdStrBytes(Text), Slot);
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
  Result := Rid > 0;
  if not Result then
    Msg := '新建文本成员失败';
end;

procedure EdCopyToClip(const S: string);
begin
  Clipboard.AsText := S;
end;

function EdClipText: string;
begin
  Result := Clipboard.AsText;
end;

{ ====================================================== 元素记录 / 参数块 }

{ 改元素记录里的一个字节（+0 类型），走两阶段提交 }
function EdWriteElementByte(AColl: TSMCollection; Slot: Integer;
  Offset: Integer; Value: Byte; out Msg: string): Boolean;
var
  P: TEditPaths;
  Info: TBytes;
  Files: TSMFileWrites;
begin
  Result := False;
  Msg := '';
  P := EdPaths(AColl.Root);
  if not EdReadBytes(P.ElementInfo, Info) then
  begin
    Msg := '读不到 info\ElementInfo.dat';
    Exit;
  end;
  if Length(Info) < Slot * SM_ELEMENT_SIZE then
  begin
    Msg := Format('slot %d 超出 ElementInfo.dat', [Slot]);
    Exit;
  end;
  if EdGetI32(Info, (Slot - 1) * SM_ELEMENT_SIZE + EI_TITLE_ID) = SM_FREE_TITLE_ID then
  begin
    Msg := Format('slot %d 是空槽', [Slot]);
    Exit;
  end;
  Info[(Slot - 1) * SM_ELEMENT_SIZE + Offset] := Value;
  SetLength(Files, 0);
  EdAddWrite(Files, P.ElementInfo, Info);
  if not CommitFiles(Files, Msg) then
  begin
    Msg := '落盘失败：' + Msg;
    Exit;
  end;
  Result := True;
end;

{ ---- 阅读位置（compon.dat 组件组参数块 +23..+38） ---- }

function EdReadReadPoint(AColl: TSMCollection; Slot: Integer;
  out RP: TSMReadPoint; out Msg: string): Boolean;
var
  P: TEditPaths;
  Compon: TBytes;
  Specs: TSMCompSpecs;
  cpos: Integer;
  G: TSMComponentGroup;
begin
  Result := False;
  Msg := '';
  RP := NoReadPoint;
  P := EdPaths(AColl.Root);
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  if cpos < 0 then
  begin
    Msg := '元素没有组件组，先给它加一个正文组件';
    Exit;
  end;
  if not EdReadBytes(P.Compon, Compon) then
  begin
    Msg := '读不到 info\compon.dat';
    Exit;
  end;
  if not ParseGroup(Compon, cpos, G) then
  begin
    Msg := Format('compon.dat 偏移 %d 处的组件组解析不了', [cpos]);
    Exit;
  end;
  if Length(G.Reserved) < SME_RES_MIN then
  begin
    Msg := Format('参数块只有 %d 字节，放不下阅读位置', [Length(G.Reserved)]);
    Exit;
  end;
  if not ReadPointOfReserved(G.Reserved, RP) then
  begin
    Msg := '参数块里的阅读位置读不出来';
    Exit;
  end;
  Result := True;
end;

function EdWriteReadPoint(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const RP: TSMReadPoint; out Msg: string): Boolean;
var
  P: TEditPaths;
  Compon, NewRes: TBytes;
  Specs: TSMCompSpecs;
  cpos: Integer;
  G: TSMComponentGroup;
  Files: TSMFileWrites;
begin
  Result := False;
  Msg := '';
  P := EdPaths(AColl.Root);
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  if cpos < 0 then
  begin
    Msg := '元素没有组件组';
    Exit;
  end;
  if not EdReadBytes(P.Compon, Compon) then
  begin
    Msg := '读不到 info\compon.dat';
    Exit;
  end;
  if not ParseGroup(Compon, cpos, G) then
  begin
    Msg := Format('compon.dat 偏移 %d 处的组件组解析不了', [cpos]);
    Exit;
  end;
  if Length(G.Reserved) < SME_RES_MIN then
  begin
    Msg := '参数块太短，放不下阅读位置';
    Exit;
  end;
  NewRes := SetReadPointInReserved(G.Reserved, RP);
  { 长度不变 => 原地覆盖，元素记录 +6 不动，compon.dat 长度不变 }
  Move(NewRes[0], Compon[cpos + SME_GROUP_RES_OFF], Length(NewRes));
  SetLength(Files, 0);
  EdAddWrite(Files, P.Compon, Compon);
  if not CommitFiles(Files, Msg) then
  begin
    Msg := '落盘失败：' + Msg;
    Exit;
  end;
  EdInfo(Format('read-point slot %d: %s', [Slot, ReadPointToStr(RP)]));
  if AForm <> nil then
    ElWindRefreshCompBar(AForm, AColl, Slot);
  Result := True;
end;

{ ================================================================ 朗读 }

function EdSpeak(const S: string; out Msg: string): Boolean;
begin
  Result := False;
  Msg := '';
  if Trim(S) = '' then
  begin
    Msg := '没有可朗读的文字';
    Exit;
  end;
  if EditVoiceBroken then
  begin
    Msg := 'SAPI 语音引擎不可用（本次会话已失败过一次）';
    Exit;
  end;
  try
    if not EditVoiceReady then
    begin
      EditVoice := CreateOleObject('SAPI.SpVoice');
      EditVoiceReady := True;
    end;
    { 1 = SVSFlagsAsync：不阻塞界面 }
    EditVoice.Speak(WideString(S), 1);
    Msg := 'SAPI 朗读：' + Copy(S, 1, 60);
    Result := True;
  except
    on E: Exception do
    begin
      EditVoiceBroken := True;
      EditVoiceReady := False;
      Msg := 'SAPI 朗读失败：' + E.ClassName + ': ' + E.Message;
    end;
  end;
end;

function EdStopSpeak(out Msg: string): Boolean;
begin
  Result := False;
  Msg := '';
  if not EditVoiceReady then
  begin
    Msg := '当前没有在朗读';
    Exit;
  end;
  try
    EditVoice.Speak('', 2);   { 2 = SVSFPurgeBeforeSpeak }
    Msg := '已停止朗读';
    Result := True;
  except
    on E: Exception do
      Msg := '停止朗读失败：' + E.Message;
  end;
end;

{ =========================================================== ini 小状态 }

function EdIniPath: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + SME_INI_NAME;
end;

function EdIniGet(const Section, Key, Def: string): string;
var
  ini: TIniFile;
begin
  Result := Def;
  try
    ini := TIniFile.Create(EdIniPath);
    try
      Result := ini.ReadString(Section, Key, Def);
    finally
      ini.Free;
    end;
  except
    Result := Def;
  end;
end;

function EdIniGetInt(const Section, Key: string; Def: Integer): Integer;
begin
  Result := StrToIntDef(EdIniGet(Section, Key, IntToStr(Def)), Def);
end;

procedure EdIniSet(const Section, Key, Value: string);
var
  ini: TIniFile;
begin
  try
    ini := TIniFile.Create(EdIniPath);
    try
      ini.WriteString(Section, Key, Value);
    finally
      ini.Free;
    end;
  except
    { 存不下也无所谓，只是界面状态 }
  end;
end;

function EdParseColor(const S: string; ADef: TColor): TColor;
var
  t: string;
  v: Integer;
begin
  Result := ADef;
  t := Trim(S);
  if t = '' then
    Exit;
  if t[1] = '#' then
    t := '$' + Copy(t, 6, 2) + Copy(t, 4, 2) + Copy(t, 2, 2);
  v := StrToIntDef(t, -1);
  if v >= 0 then
    Result := TColor(v and $FFFFFF);
end;

procedure EdInstallControls;
begin
  EditLogPath := EdOpt('auto-log', '');
  EditSilent := EdOpt('auto-silent', '0') = '1';
  EditAutoTitle := EdOpt('auto-title', '');
  EditAutoGoto := EdOpt('auto-goto', '');
  EditAutoNumber := EdOpt('auto-number', '');
  EditAutoText := EdOpt('auto-text', '');
  EditAutoColor := EdOpt('auto-color', '');
  EditAutoNoMail := EdOpt('auto-nomail', '0') = '1';
  EditAutoNoShell := EdOpt('auto-noshell', '0') = '1';
  ElWindEditLog(Format(
    'init silent=%s title=[%s] goto=[%s] number=[%s] nomail=%s noshell=%s',
    [BoolToStr(EditSilent, True), EditAutoTitle, EditAutoGoto, EditAutoNumber,
     BoolToStr(EditAutoNoMail, True), BoolToStr(EditAutoNoShell, True)]));
end;

{ ============================================================ ① 菜单弹出 }

{ 弹出类 handler（TPopupMenu.OnPopup）绝对不能弹「Not implemented」——
  否则菜单还没出来就被模态框挡住（--elmenu=element 会永久阻塞）。
  这里只刷新菜单项的勾选/可用状态，不产生任何数据变化。 }
function EdMenuPopupState(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AWhich: string): Boolean;
var
  els: TSMElements;
  t: Byte;
  bckg, mct: string;

  procedure Mark(const AName: string; AChecked: Boolean);
  var
    c: TComponent;
  begin
    if AForm = nil then
      Exit;
    c := AForm.FindComponent(AName);
    if c is TMenuItem then
      TMenuItem(c).Checked := AChecked;
  end;

begin
  Result := False;
  t := 255;
  if (AColl <> nil) and (Slot >= 1) then
  begin
    els := AColl.Elements;
    if Slot <= Length(els) then
      t := els[Slot - 1].ElementType;
  end;
  bckg := EdIniGet('background', 'arrangement', 'topleft');
  mct := EdIniGet('mct', 'mode', 'none');
  if AWhich = 'element' then
  begin
    Mark('MIItem', t = SM_TYPE_ITEM);
    Mark('MITopic', t = SM_TYPE_TOPIC);
    Mark('MIConcept', t = SM_TYPE_CONCEPT);
    Mark('MITask', t = 5);
    Mark('MIBckgTopLeft', bckg = 'topleft');
    Mark('MIBckgCenter', bckg = 'center');
    Mark('MIBckgTile', bckg = 'tile');
    Mark('MIBckgStretch', bckg = 'stretch');
    Mark('MIScaleable', EdIniGetInt('element', 'scaled', 1) = 1);
    Mark('MITestNone', mct = 'none');
    Mark('MITestWrong', mct = 'wrong');
    Mark('MITestCorrect', mct = 'correct');
    Mark('MIAutoPlay', EdIniGetInt('element', 'autoplay', 0) = 1);
  end
  else if AWhich = 'text' then
    Mark('MICaseSensitive', EdIniGetInt('text', 'casesensitive', 0) = 1)
  else if AWhich = 'files' then
    Mark('MIViewFile2', True);
  EdInfo(Format('popup %s slot=%d type=%d', [AWhich, Slot, t]));
end;

{ ======================================================= ② 选区与剪贴板 }

function EdSelectAll(AForm: TForm; const AKind: string): Boolean;
var
  n: Integer;
begin
  Result := False;
  if AForm = nil then
    Exit;
  n := TElWind(AForm).BodyWordCount;
  if n <= 0 then
  begin
    EdErr('当前元素没有可选的正文（或正文还没渲染出来）');
    Exit;
  end;
  Result := TElWind(AForm).SelectWordRange(0, n - 1);
  if Result then
    EdInfo(Format('%s: 选中 1..%d（共 %d 个词）', [AKind, n, n]))
  else
    EdErr('全选失败：IPRO 面板还没有词流');
end;

{ 当前组件的内容 -> 剪贴板 }
function EdCopyComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AKind: string; out Msg: string): Boolean;
var
  Spec: TSMCompSpec;
  Idx, Cpos: Integer;
  txt, mp: string;
  isMedia: Boolean;
begin
  Result := False;
  Msg := '';
  if not EdSelectedSpec(AForm, AColl, Slot, Spec, Idx, Cpos) then
  begin
    Msg := '当前元素没有组件（组件条是空的）';
    Exit;
  end;
  if not EdComponentContent(AColl, Spec, txt, isMedia, mp) then
  begin
    Msg := Format('组件 #%d（类型 $%s）的内容取不到',
      [Idx + 1, IntToHex(Spec.TypeHeader, 4)]);
    Exit;
  end;
  if isMedia then
  begin
    EdCopyToClip(mp);
    Msg := Format('%s: 组件 #%d 是媒体，剪贴板 = 文件路径 %s',
      [AKind, Idx + 1, mp]);
    Result := True;
    Exit;
  end;
  EdCopyToClip(txt);
  Msg := Format('%s: 组件 #%d（%s，registryId %d）%d 字节进了剪贴板',
    [AKind, Idx + 1, ElWindCompTypeName(Spec.TypeHeader), Spec.RegistryId,
     Length(txt)]);
  Result := True;
end;

function EdDeleteSelectedComponent(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; out Msg: string): Boolean;
var
  Specs, NewSpecs: TSMCompSpecs;
  Empty: TSMFileWrites;
  Cpos, Idx, i, k: Integer;
begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  if Length(Specs) = 0 then
  begin
    Msg := '当前元素没有组件';
    Exit;
  end;
  Idx := ElWindSelectedComponent(AForm);
  if (Idx < 0) or (Idx > High(Specs)) then
    Idx := 0;
  SetLength(NewSpecs, Length(Specs) - 1);
  k := 0;
  for i := 0 to High(Specs) do
    if i <> Idx then
    begin
      NewSpecs[k] := Specs[i];
      Inc(k);
    end;
  SetLength(Empty, 0);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, '', False,
    False, 0, Empty, Msg) then
  begin
    Msg := '删除组件落盘失败：' + Msg;
    Exit;
  end;
  Msg := Format('删掉组件 #%d（%s），剩 %d 个组件',
    [Idx + 1, ElWindCompTypeName(Specs[Idx].TypeHeader), Length(NewSpecs)]);
  Result := True;
end;

{ 剪贴板文字 -> 新 HTML 组件（追加在组件组末尾） }
function EdPasteComponent(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  txt: string;
  Specs, NewSpecs: TSMCompSpecs;
  Cpos, Idx, Rid, i: Integer;
  Rtx, Mem, Lst, Ptr: TBytes;
  Extra: TSMFileWrites;
  P: TEditPaths;
begin
  Result := False;
  Msg := '';
  txt := EdClipText;
  if Trim(txt) = '' then
  begin
    Msg := '剪贴板里没有文字，粘贴不了';
    Exit;
  end;
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  if not EdNewTextRecord(AColl, Slot, txt, Rid, Rtx, Mem, Lst, Ptr, Msg) then
    Exit;
  SetLength(NewSpecs, Length(Specs) + 1);
  for i := 0 to High(Specs) do
    NewSpecs[i] := Specs[i];
  Idx := High(NewSpecs);
  NewSpecs[Idx].TypeHeader := SM_COMP_HTML;
  NewSpecs[Idx].Geo := GEO_SINGLE;
  NewSpecs[Idx].RegistryId := Rid;
  P := EdPaths(AColl.Root);
  SetLength(Extra, 0);
  EdAddWrite(Extra, P.TextRtx, Rtx);
  EdAddWrite(Extra, P.TextMem, Mem);
  EdAddWrite(Extra, P.TextLst, Lst);
  EdAddWrite(Extra, P.TextPtr, Ptr);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, '', False,
    False, 0, Extra, Msg) then
  begin
    Msg := '粘贴组件落盘失败：' + Msg;
    Exit;
  end;
  Msg := Format('粘贴成组件 #%d（Text 成员 %d，%d 字节文字）',
    [Idx + 1, Rid, Length(txt)]);
  Result := True;
end;

{ 元素级 Copy：把不同形态写进剪贴板 }
function EdClipboardElement(AColl: TSMCollection; Slot: Integer;
  const AMode: string; out Msg: string): Boolean;
var
  title, body, plain, s: string;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '还没有打开集合或没有当前元素';
    Exit;
  end;
  title := EdTitleOf(AColl, Slot);
  body := EdBodyOf(AColl, Slot);
  plain := StripTags(body);
  if AMode = 'source' then
  begin
    s := '<html><head><meta http-equiv="Content-Type" ' +
         'content="text/html; charset=utf-8"></head><body>' + LineEnding +
         '<h3>' + title + '</h3>' + LineEnding + body + LineEnding +
         '</body></html>';
    EdCopyToClip(s);
    Msg := Format('元素源码（%d 字节 HTML）进剪贴板', [Length(s)]);
  end
  else if AMode = 'qa' then
  begin
    s := title + LineEnding + LineEnding + plain;
    EdCopyToClip(s);
    Msg := Format('Q&A（%d 字节）进剪贴板', [Length(s)]);
  end
  else if AMode = 'texts' then
  begin
    s := title + LineEnding + plain;
    EdCopyToClip(s);
    Msg := Format('全部文字（%d 字节）进剪贴板', [Length(s)]);
  end
  else if AMode = 'element' then
  begin
    s := '<h3>' + title + '</h3>' + body;
    EdCopyToClip(s);
    Msg := Format('元素（%d 字节 HTML）进剪贴板', [Length(s)]);
  end
  else if AMode = 'transcription' then
  begin
    EdCopyToClip(plain);
    Msg := Format('正文纯文本（%d 字节）进剪贴板', [Length(plain)]);
  end
  else
  begin
    Msg := '未知的复制形态：' + AMode;
    Exit;
  end;
  Result := True;
end;

function EdCopyComponentPath(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; out Msg: string): Boolean;
var
  Spec: TSMCompSpec;
  Idx, Cpos: Integer;
  mp: string;
  P: TEditPaths;
begin
  Result := False;
  Msg := '';
  if not EdSelectedSpec(AForm, AColl, Slot, Spec, Idx, Cpos) then
  begin
    Msg := '当前元素没有组件';
    Exit;
  end;
  if EdMediaPathOf(AColl, Spec.RegistryId, mp) then
  begin
    EdCopyToClip(mp);
    Msg := '组件 #' + IntToStr(Idx + 1) + ' 的文件路径进剪贴板：' + mp;
    Result := True;
    Exit;
  end;
  { 非媒体组件：给 elements\<slot>.HTM 这条正文文件 }
  P := EdPaths(AColl.Root);
  mp := IncludeTrailingPathDelimiter(P.Elements) + IntToStr(Slot) + '.HTM';
  EdCopyToClip(mp);
  Msg := '组件 #' + IntToStr(Idx + 1) + ' 没有独立文件，剪贴板 = 正文文件 ' + mp;
  Result := FileExists(mp);
end;

{ 删除选区之前 / 之后的全部正文 }
function EdDeleteAround(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  ABefore: Boolean; out Msg: string): Boolean;
var
  s, e: Integer;
  txt, body, nb: string;
begin
  Result := False;
  Msg := '';
  if not EdSelection(AForm, AColl, Slot, s, e, txt) then
  begin
    Msg := '请先在正文里选一段文字：选区边界就是删除的刀口';
    Exit;
  end;
  body := EdBodyOf(AColl, Slot);
  if ABefore then
    nb := FmtReplaceRange(body, 0, s, '')
  else
    nb := FmtReplaceRange(body, e, VisibleLength(body), '');
  if not EdSetBody(AForm, AColl, Slot, nb, Msg) then
  begin
    Msg := '删除失败：' + Msg;
    Exit;
  end;
  if ABefore then
    Msg := Format('已删除选区之前的正文（%d -> %d 个可见字符）',
      [VisibleLength(body), VisibleLength(nb)])
  else
    Msg := Format('已删除选区之后的正文（%d -> %d 个可见字符）',
      [VisibleLength(body), VisibleLength(nb)]);
  Result := True;
end;

{ 把选区包进标签（高亮 / 忽略） }
function EdWrapSelection(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AOpen, AWhat: string; out Msg: string): Boolean;
var
  s, e: Integer;
  txt, body, nb: string;
begin
  Result := False;
  Msg := '';
  if not EdSelection(AForm, AColl, Slot, s, e, txt) then
  begin
    Msg := '请先在正文里选中要' + AWhat + '的文字';
    Exit;
  end;
  if Pos(AOpen, EdBodyOf(AColl, Slot)) > 0 then
  begin
    { 已经有同一种标记：不重复套（幂等） }
    Msg := '正文里已经有' + AWhat + '标记了';
    Exit;
  end;
  body := EdBodyOf(AColl, Slot);
  nb := FmtWrapRange(body, s, e, AOpen, SME_HIGHLIGHT_CLOSE);
  if not EdSetBody(AForm, AColl, Slot, nb, Msg) then
  begin
    Msg := AWhat + '失败：' + Msg;
    Exit;
  end;
  Msg := Format('%s：%d 个字符（"%s"）', [AWhat, e - s, Copy(txt, 1, 60)]);
  Result := True;
end;

{ ============================================================ ③ 阅读位置 }

function EdFirstHtmlIndex(AColl: TSMCollection; Slot: Integer): Integer;
var
  Specs: TSMCompSpecs;
  Cpos, i: Integer;
begin
  Result := 0;
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
    Exit;
  for i := 0 to High(Specs) do
    if Specs[i].TypeHeader = SM_COMP_HTML then
      Exit(i + 1);
end;

function EdReadPointSet(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  s, e: Integer;
  txt, body: string;
  RP: TSMReadPoint;
  ci, len: Integer;
begin
  Result := False;
  Msg := '';
  if not EdSelection(AForm, AColl, Slot, s, e, txt) then
  begin
    Msg := '请先在正文里选中要当作阅读起点的一段文字';
    Exit;
  end;
  body := EdBodyOf(AColl, Slot);
  if (s < 0) or (s >= VisibleLength(body)) then
  begin
    Msg := '选区偏移超出正文范围';
    Exit;
  end;
  ci := EdFirstHtmlIndex(AColl, Slot);
  if ci <= 0 then
  begin
    Msg := '元素没有 HTML 正组件，设不了阅读位置';
    Exit;
  end;
  len := e - s;
  if len > $FFFF then
    len := $FFFF;
  RP := NoReadPoint;
  RP.Scaled := 1;
  RP.Start := s;
  RP.Length := Word(len);
  RP.Component := Byte(ci and $FF);
  RP.ScrollTop := 0;
  if not EdWriteReadPoint(AForm, AColl, Slot, RP, Msg) then
    Exit;
  Msg := Format('阅读位置 = 组件 %d 的第 %d 个字符起 %d 个字符（"%s"）',
    [ci, s, len, Copy(txt, 1, 60)]);
  Result := True;
end;

{ 前面有多少个「非空白词」——用来把字符偏移换算成 SelectWordRange 的词下标 }
function IsSpaceChar(const C: Char): Boolean;
begin
  Result := (C = ' ') or (C = #9) or (C = #13) or (C = #10);
end;

function EdWordsBefore(const S: string): Integer;
var
  i, n: Integer;
  inWord: Boolean;
begin
  Result := 0;
  n := Length(S);
  i := 1;
  inWord := False;
  while i <= n do
  begin
    if IsSpaceChar(S[i]) then
      inWord := False
    else
    begin
      if not inWord then
        Inc(Result);
      inWord := True;
    end;
    Inc(i, Utf8CharLen(S, i));
  end;
end;

function EdReadPointGoTo(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  RP: TSMReadPoint;
  body, before: string;
  k, n: Integer;
begin
  Result := False;
  Msg := '';
  if not EdReadReadPoint(AColl, Slot, RP, Msg) then
    Exit;
  if RP.Component = 0 then
  begin
    Msg := '这个元素没有设过阅读位置';
    Exit;
  end;
  body := EdBodyOf(AColl, Slot);
  if RP.Start >= VisibleLength(body) then
  begin
    Msg := Format('阅读位置 %d 超出正文（%d 个字符）', [RP.Start, VisibleLength(body)]);
    Exit;
  end;
  before := FmtVisibleSlice(body, 0, RP.Start);
  k := EdWordsBefore(before);
  n := TElWind(AForm).BodyWordCount;
  if k >= n then
    k := n - 1;
  if k < 0 then
    k := 0;
  { IPRO 面板没有公开的「滚动到某字符」接口，用「选中阅读位置那个词」达到
    同样的可见效果：面板会自动滚到选区处，而且不会改任何数据。
    RectList / 词队列要真正绘制过才有内容，所以先强制走一次 Update + 抽消息
    （和 sm19.lpr 的 --select 钩子同一条路子）。 }
  if AForm <> nil then
  begin
    AForm.Update;
    Application.ProcessMessages;
  end;
  if not TElWind(AForm).SelectWordRange(k, k) then
  begin
    Msg := '跳转失败：IPRO 面板还没有词流';
    Exit;
  end;
  Msg := Format('跳到阅读位置：字符 %d = 第 %d 个词（组件 %d）',
    [RP.Start, k + 1, RP.Component]);
  Result := True;
end;

function EdReadPointClear(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  RP: TSMReadPoint;
begin
  Result := False;
  Msg := '';
  { 只用「Component = 0」表示没有阅读位置；参数块里 Scaled 字节原版是 1，
    写成 NoReadPoint（全 0）会把这一字节也改掉，所以这里显式保留 1。 }
  RP := NoReadPoint;
  RP.Scaled := 1;
  if not EdWriteReadPoint(AForm, AColl, Slot, RP, Msg) then
    Exit;
  Msg := '阅读位置已清除';
  Result := True;
end;

{ ================================================================ ④ 发送 }

function EdUrlEncode(const S: string): string;
var
  i: Integer;
  b: Byte;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    b := Byte(S[i]);
    if ((b >= Ord('a')) and (b <= Ord('z'))) or
       ((b >= Ord('A')) and (b <= Ord('Z'))) or
       ((b >= Ord('0')) and (b <= Ord('9'))) or
       (Chr(b) = '-') or (Chr(b) = '_') or (Chr(b) = '.') then
      Result := Result + Chr(b)
    else if b = Ord(' ') then
      Result := Result + '%20'
    else if b = 13 then
      Result := Result + '%0D'
    else if b = 10 then
      Result := Result + '%0A'
    else
      Result := Result + '%' + IntToHex(b, 2);
  end;
end;

function EdSend(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AMode: string; out Msg: string): Boolean;
var
  title, body, plain, subject, text, url, sp: string;
  s, e: Integer;
  stxt: string;
  Spec: TSMCompSpec;
  Idx, Cpos: Integer;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '还没有打开集合或没有当前元素';
    Exit;
  end;
  title := EdTitleOf(AColl, Slot);
  body := EdBodyOf(AColl, Slot);
  plain := StripTags(body);
  subject := title;
  if AMode = 'html' then
  begin
    subject := 'SuperMemo: ' + title;
    text := '<html><head><meta http-equiv="Content-Type" ' +
            'content="text/html; charset=utf-8"></head><body>' + LineEnding +
            '<h3>' + title + '</h3>' + LineEnding + body + LineEnding +
            '</body></html>';
  end
  else if AMode = 'texts' then
  begin
    subject := 'SuperMemo texts: ' + title;
    text := title + LineEnding + LineEnding + plain;
  end
  else if AMode = 'qa' then
  begin
    subject := 'SuperMemo Q&A: ' + title;
    text := 'Q: ' + title + LineEnding + LineEnding + 'A: ' + plain;
  end
  else if AMode = 'element' then
  begin
    subject := 'SuperMemo element: ' + title;
    text := '<h3>' + title + '</h3>' + body;
  end
  else if AMode = 'picture' then
  begin
    if not EdSelectedSpec(AForm, AColl, Slot, Spec, Idx, Cpos) then
    begin
      Msg := '当前元素没有组件';
      Exit;
    end;
    if not EdMediaPathOf(AColl, Spec.RegistryId, sp) then
    begin
      Msg := Format('组件 #%d 没有对应的媒体文件', [Idx + 1]);
      Exit;
    end;
    subject := 'SuperMemo picture: ' + title;
    text := sp;
    EdCopyToClip(text);
    Msg := '发送图片：图片文件路径进剪贴板（' + sp + '）';
    if not EditAutoNoMail then
      if not OpenURL('mailto:?subject=' + EdUrlEncode(subject) +
        '&body=' + EdUrlEncode(sp)) then
        Msg := Msg + '；但没有可用的邮件客户端';
    Result := True;
    Exit;
  end
  else if AMode = 'selection' then
  begin
    if not EdSelection(AForm, AColl, Slot, s, e, stxt) then
    begin
      Msg := '请先选中要回复的那段文字';
      Exit;
    end;
    subject := 'Re: ' + title;
    text := 'On SuperMemo element "' + title + '" you wrote:' + LineEnding +
            '> ' + StringReplace(stxt, LineEnding, LineEnding + '> ',
              [rfReplaceAll]) + LineEnding + LineEnding;
  end
  else
  begin
    Msg := '未知的发送模式：' + AMode;
    Exit;
  end;
  EdCopyToClip(text);
  Msg := Format('发送（%s）：%d 字节正文已进剪贴板', [AMode, Length(text)]);
  if not EditAutoNoMail then
  begin
    { 正文太长会超出 mailto: 的 URL 长度限制，截断到 1200 字节；
      完整内容一定已经在剪贴板里了。 }
    url := 'mailto:?subject=' + EdUrlEncode(subject) + '&body=' +
           EdUrlEncode(Copy(text, 1, 1200));
    if not OpenURL(url) then
      Msg := Msg + '；但没有可用的邮件客户端（内容已在剪贴板）';
  end;
  Result := True;
end;

{ ========================================================= ⑤ 属性 / 跳转 }

function EdSetTitle(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  old, nt: string;
begin
  Result := False;
  Msg := '';
  old := EdTitleOf(AColl, Slot);
  nt := EditAutoTitle;
  if nt = '' then
  begin
    nt := old;
    if not InputQuery('元素标题', '标题：', nt) then
    begin
      Msg := '取消';
      Exit;
    end;
  end;
  nt := Trim(StringReplace(StringReplace(nt, #13, ' ', [rfReplaceAll]),
    #10, ' ', [rfReplaceAll]));
  if nt = '' then
  begin
    Msg := '标题不能为空';
    Exit;
  end;
  if nt = old then
  begin
    Msg := '标题没变';
    Exit;
  end;
  if not RenameElement(AColl, Slot, nt, Msg) then
  begin
    Msg := '改标题失败：' + Msg;
    Exit;
  end;
  Msg := Format('标题 [%s] -> [%s]', [old, nt]);
  Result := True;
end;

function EdSetElementType(AColl: TSMCollection; Slot: Integer;
  AType: Byte; const AName: string; out Msg: string): Boolean;
var
  els: TSMElements;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '还没有打开集合或没有当前元素';
    Exit;
  end;
  els := AColl.Elements;
  if Slot > Length(els) then
  begin
    Msg := Format('slot %d 超出集合', [Slot]);
    Exit;
  end;
  if els[Slot - 1].ElementType = AType then
  begin
    Msg := Format('元素已经是 %s', [AName]);
    Exit;
  end;
  if not EdWriteElementByte(AColl, Slot, EI_TYPE, AType, Msg) then
  begin
    Msg := Format('改成 %s 失败：%s', [AName, Msg]);
    Exit;
  end;
  Msg := Format('元素类型 %d -> %d（%s）',
    [els[Slot - 1].ElementType, AType, AName]);
  Result := True;
end;

function EdDeleteElement(AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  res: TSMDeleteResult;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '还没有打开集合或没有当前元素';
    Exit;
  end;
  if not EditSilent then
    if MessageDlg('删除元素',
      Format('删除 slot %d「%s」？（只标死记录，可在 Contents 里恢复）',
        [Slot, EdTitleOf(AColl, Slot)]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    begin
      Msg := '取消';
      Exit;
    end;
  if not DeleteElement(AColl, Slot, res) then
  begin
    Msg := '删除失败：' + res.Message;
    Exit;
  end;
  Msg := Format('删除 slot %d（父 %d，撤销日志 %d 条）',
    [Slot, res.ParentSlot, UndoDepth(AColl)]);
  Result := True;
end;

function EdMoveElement(AColl: TSMCollection; Slot: Integer;
  const AKind: string; out Msg: string): Boolean;
var
  t: string;
  parent, after: Integer;
begin
  Result := False;
  Msg := '';
  t := EditAutoNumber;
  if t = '' then
  begin
    t := '';
    if not InputQuery(AKind, '目标父元素槽位号：', t) then
    begin
      Msg := '取消';
      Exit;
    end;
  end;
  parent := StrToIntDef(Trim(t), -1);
  if parent < 1 then
  begin
    Msg := '父元素槽位号不合法：' + t;
    Exit;
  end;
  after := 0;
  if not MoveElement(AColl, Slot, parent, after, Msg) then
  begin
    Msg := AKind + '失败：' + Msg;
    Exit;
  end;
  Msg := Format('%s：slot %d -> 父 %d 的第一个子元素', [AKind, Slot, parent]);
  Result := True;
end;

{ Swap Q&A：把前两个 HTML 组件的正文内容互换（原版的「Swap Q&A」） }
function EdSwapQA(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  Specs, NewSpecs: TSMCompSpecs;
  Empty: TSMFileWrites;
  Cpos, i, a, b, tmp: Integer;
begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  a := -1;
  b := -1;
  for i := 0 to High(Specs) do
    if Specs[i].TypeHeader = SM_COMP_HTML then
      if a < 0 then
        a := i
      else if b < 0 then
      begin
        b := i;
        Break;
      end;
  if (a < 0) or (b < 0) then
  begin
    Msg := 'Swap Q&A 需要至少两个 HTML 组件（问题面 + 答案面）';
    Exit;
  end;
  NewSpecs := Specs;
  tmp := NewSpecs[a].RegistryId;
  NewSpecs[a].RegistryId := NewSpecs[b].RegistryId;
  NewSpecs[b].RegistryId := tmp;
  SetLength(Empty, 0);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, '', False,
    False, 0, Empty, Msg) then
  begin
    Msg := 'Swap Q&A 落盘失败：' + Msg;
    Exit;
  end;
  Msg := Format('Swap Q&A：组件 #%d 与 #%d 的正文互换', [a + 1, b + 1]);
  Result := True;
end;

function EdGotoElement(AForm: TForm; AColl: TSMCollection;
  out Msg: string): Boolean;
var
  t: string;
  n, total: Integer;
begin
  Result := False;
  Msg := '';
  if AColl = nil then
  begin
    Msg := '还没有打开集合';
    Exit;
  end;
  total := Length(AColl.Elements);
  t := EditAutoGoto;
  if t = '' then
  begin
    t := IntToStr(TElWind(AForm).CurrentSlot);
    if not InputQuery('跳到元素', Format('元素槽位号（1..%d）：', [total]), t) then
    begin
      Msg := '取消';
      Exit;
    end;
  end;
  n := StrToIntDef(Trim(t), -1);
  if (n < 1) or (n > total) then
  begin
    Msg := Format('槽位号不合法：%s（集合有 %d 个槽位）', [t, total]);
    Exit;
  end;
  Result := EdShowSlot(AForm, n, 'go to element');
  Msg := Format('跳到 slot %d', [n]);
end;

function EdAncestors(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  conts: TSMContents;
  path: TIntArray;
  i: Integer;
  s: string;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '还没有打开集合或没有当前元素';
    Exit;
  end;
  conts := AColl.Contents;
  path := AncestorPath(conts, Slot);
  s := '';
  for i := 0 to High(path) do
    s := s + IntToStr(path[i]) + ' > ';
  Msg := '祖先链：' + s + IntToStr(Slot);
  EdInfo(Msg);
  if not EditSilent then
  begin
    { 复刻版里 TAncestors 这张窗体已经重建好了，优先用它 }
    if not OpenRebuiltForm('TAncestors') then
      MessageDlg('Ancestors', Msg, mtInformation, [mbOK], 0);
  end;
  Result := True;
end;

{ ================================================== ⑥ 朗读 / 本机程序 / 其它 }

function EdSpeakFrom(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  s, e: Integer;
  txt: string;
  use: string;
begin
  Result := False;
  Msg := '';
  if AForm = nil then
    Exit;
  if EdSelection(AForm, AColl, Slot, s, e, txt) then
    use := txt
  else
    use := StripTags(EdBodyOf(AColl, Slot));
  if Trim(use) = '' then
  begin
    Msg := '没有可朗读的文字（正文是空的）';
    Exit;
  end;
  Result := EdSpeak(use, Msg);
end;

function EdCopyFileTo(const ASrc, ADst: string): Boolean;
var
  fi, fo: TFileStream;
begin
  Result := False;
  if not FileExists(ASrc) then
    Exit;
  try
    fi := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
    try
      fo := TFileStream.Create(ADst, fmCreate);
      try
        fo.CopyFrom(fi, 0);
      finally
        fo.Free;
      end;
    finally
      fi.Free;
    end;
    Result := True;
  except
    Result := False;
  end;
end;

function EdComponentFile(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AAction: string; out Msg: string): Boolean;
var
  Spec: TSMCompSpec;
  Idx, Cpos: Integer;
  mp, target: string;
  P: TEditPaths;
  sd: TSaveDialog;
begin
  Result := False;
  Msg := '';
  if not EdSelectedSpec(AForm, AColl, Slot, Spec, Idx, Cpos) then
  begin
    Msg := '当前元素没有组件，没有文件可操作';
    Exit;
  end;
  if not EdMediaPathOf(AColl, Spec.RegistryId, mp) then
  begin
    P := EdPaths(AColl.Root);
    if (Spec.TypeHeader = SM_COMP_HTML) or (Spec.TypeHeader = SM_COMP_TEXT) then
      mp := IncludeTrailingPathDelimiter(P.Elements) + IntToStr(Slot) + '.HTM'
    else
    begin
      Msg := Format('组件 #%d（%s）没有独立文件', [Idx + 1,
        ElWindCompTypeName(Spec.TypeHeader)]);
      Exit;
    end;
  end;
  if AAction = 'view' then
  begin
    if not FileExists(mp) then
    begin
      Msg := '文件不存在：' + mp;
      Exit;
    end;
    if EditAutoNoShell then
      Msg := '（--auto-noshell=1）本该用默认程序打开：' + mp
    else if OpenDocument(mp) then
      Msg := '用默认程序打开：' + mp
    else
    begin
      Msg := '默认程序打不开：' + mp;
      Exit;
    end;
    Result := True;
    Exit;
  end;
  if AAction = 'edit' then
  begin
    if not FileExists(mp) then
    begin
      Msg := '文件不存在：' + mp;
      Exit;
    end;
    if EditAutoNoShell then
      Msg := '（--auto-noshell=1）本该用关联的编辑器打开：' + mp
    else if OpenDocument(mp) then
      Msg := '用关联编辑器打开：' + mp
    else
    begin
      Msg := '编辑器打不开：' + mp;
      Exit;
    end;
    Result := True;
    Exit;
  end;
  if AAction = 'save' then
  begin
    if not FileExists(mp) then
    begin
      Msg := '文件不存在：' + mp;
      Exit;
    end;
    target := '';
    if EditAutoText <> '' then
      target := EditAutoText
    else
    begin
      sd := TSaveDialog.Create(nil);
      try
        sd.FileName := ExtractFileName(mp);
        if not sd.Execute then
        begin
          Msg := '取消';
          Exit;
        end;
        target := sd.FileName;
      finally
        sd.Free;
      end;
    end;
    if not EdCopyFileTo(mp, target) then
    begin
      Msg := '另存失败：' + target;
      Exit;
    end;
    Msg := '组件文件另存为：' + target;
    Result := True;
    Exit;
  end;
  if AAction = 'delete' then
  begin
    if not FileExists(mp) then
    begin
      Msg := '文件不存在：' + mp;
      Exit;
    end;
    { 只允许删集合 elements 目录里的文件，避免误删用户机器上别处的东西 }
    if Pos(IncludeTrailingPathDelimiter(EdPaths(AColl.Root).Elements), mp) <> 1 then
    begin
      Msg := '拒绝删除集合目录之外的文件：' + mp;
      Exit;
    end;
    if not EditSilent then
      if MessageDlg('删除文件', '删除 ' + ExtractFileName(mp) + '？',
        mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      begin
        Msg := '取消';
        Exit;
      end;
    if not DeleteFile(mp) then
    begin
      Msg := '删除失败：' + mp;
      Exit;
    end;
    Msg := '删掉组件文件：' + mp;
    Result := True;
    Exit;
  end;
  Msg := '未知的文件动作：' + AAction;
end;

function EdWebSearch(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  s, e: Integer;
  txt, term, url: string;
begin
  Result := False;
  Msg := '';
  if EdSelection(AForm, AColl, Slot, s, e, txt) then
    term := txt
  else
    term := EdTitleOf(AColl, Slot);
  term := Trim(term);
  if term = '' then
  begin
    Msg := '没有可搜索的词（先选中一段文字）';
    Exit;
  end;
  if Length(term) > 300 then
    term := Copy(term, 1, 300);
  url := 'https://www.google.com/search?q=' + EdUrlEncode(term);
  if EditAutoNoShell then
  begin
    Msg := '（--auto-noshell=1）本该打开：' + url;
    Result := True;
    Exit;
  end;
  if not OpenURL(url) then
  begin
    Msg := '打不开浏览器：' + url;
    Exit;
  end;
  Msg := 'Web search：' + url;
  Result := True;
end;

function EdToggleIni(const ASection, AKey: string; ADef: Integer;
  out ANew: Integer): Boolean;
begin
  ANew := EdIniGetInt(ASection, AKey, ADef);
  if ANew = 0 then
    ANew := 1
  else
    ANew := 0;
  EdIniSet(ASection, AKey, IntToStr(ANew));
  Result := True;
end;

function EdImportIntoComponent(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AWhat: string; out Msg: string): Boolean;
var
  dlg: TOpenDialog;
  src: string;
  member, i: Integer;
  Specs, NewSpecs: TSMCompSpecs;
  Empty: TSMFileWrites;
  Cpos: Integer;
  NS: TSMCompSpec;
begin
  Result := False;
  Msg := '';
  if (AColl = nil) or (Slot < 1) then
  begin
    Msg := '还没有打开集合或没有当前元素';
    Exit;
  end;
  src := EditAutoText;
  if src = '' then
  begin
    dlg := TOpenDialog.Create(nil);
    try
      dlg.Title := '导入文件作为' + AWhat;
      dlg.Options := dlg.Options + [ofFileMustExist];
      if not dlg.Execute then
      begin
        Msg := '取消';
        Exit;
      end;
      src := dlg.FileName;
    finally
      dlg.Free;
    end;
  end;
  if not FileExists(src) then
  begin
    Msg := '文件不存在：' + src;
    Exit;
  end;
  if not AddMedia(AColl, mkImage, src, member, Msg) then
  begin
    Msg := '导入媒体失败：' + Msg;
    Exit;
  end;
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  SetLength(NewSpecs, Length(Specs) + 1);
  for i := 0 to High(Specs) do
    NewSpecs[i] := Specs[i];
  NS.TypeHeader := SM_COMP_IMAGE;
  NS.Geo := GEO_SINGLE;
  NS.Geo.DisplayAt := SM_DISPLAY_Q;
  NS.RegistryId := member;
  NewSpecs[High(NewSpecs)] := NS;
  SetLength(Empty, 0);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, '', False,
    False, 0, Empty, Msg) then
  begin
    Msg := '加图片组件落盘失败：' + Msg;
    Exit;
  end;
  Msg := Format('导入 %s：Image 成员 %d，新组件 #%d',
    [ExtractFileName(src), member, Length(NewSpecs)]);
  Result := True;
end;

function EdShowTextWindow(const ACaption, AText: string): Boolean;
var
  f: TForm;
  memo: TMemo;
  btn: TButton;
begin
  Result := False;
  if EditSilent then
  begin
    EdInfo(Format('%s（%d 字节，静默模式只写日志）：%s',
      [ACaption, Length(AText), Copy(AText, 1, 300)]));
    Exit(True);
  end;
  f := TForm.CreateNew(Application);
  try
    f.Caption := ACaption;
    f.Width := 780;
    f.Height := 540;
    f.Position := poMainFormCenter;
    memo := TMemo.Create(f);
    memo.Parent := f;
    memo.Align := alClient;
    memo.ScrollBars := ssBoth;
    memo.WordWrap := False;
    memo.ReadOnly := True;
    memo.Font.Name := 'Consolas';
    memo.Lines.Text := AText;
    btn := TButton.Create(f);
    btn.Parent := f;
    btn.Align := alBottom;
    btn.Caption := 'Close';
    btn.ModalResult := mrOk;
    f.ShowModal;
    Result := True;
  finally
    f.Free;
  end;
end;

function EdViewSource(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  Spec: TSMCompSpec;
  Idx, Cpos: Integer;
  txt, mp: string;
  isMedia: Boolean;
begin
  Result := False;
  Msg := '';
  if not EdSelectedSpec(AForm, AColl, Slot, Spec, Idx, Cpos) then
  begin
    Msg := '当前元素没有组件';
    Exit;
  end;
  if not EdComponentContent(AColl, Spec, txt, isMedia, mp) then
  begin
    Msg := '组件内容取不到';
    Exit;
  end;
  if isMedia then
  begin
    Msg := Format('组件 #%d 是媒体，文件：%s', [Idx + 1, mp]);
    EdShowTextWindow('Component source', mp + LineEnding + LineEnding +
      Format('type=$%s registryId=%d', [IntToHex(Spec.TypeHeader, 4),
        Spec.RegistryId]));
    Result := True;
    Exit;
  end;
  EdShowTextWindow(Format('Component #%d source（%s）',
    [Idx + 1, ElWindCompTypeName(Spec.TypeHeader)]),
    Format('type=$%s  registryId=%d  bytes=%d',
      [IntToHex(Spec.TypeHeader, 4), Spec.RegistryId, Length(txt)]) +
    LineEnding + LineEnding + txt);
  Msg := Format('查看组件 #%d 源码（%d 字节）', [Idx + 1, Length(txt)]);
  Result := True;
end;

{ ---- 布局：把当前组件几何存进 sm19edit.ini，再能应用回来 ---- }

function EdLayoutKey(AColl: TSMCollection): string;
begin
  Result := 'layout:' + LowerCase(ExtractFileName(AColl.Root));
end;

function EdLayoutToStr(const Specs: TSMCompSpecs): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(Specs) do
    Result := Result + Format('%d,%d,%d,%d;',
      [Specs[i].Geo.Left, Specs[i].Geo.Top,
       Specs[i].Geo.Width, Specs[i].Geo.Height]);
end;

function EdLayoutSave(AColl: TSMCollection; Slot: Integer;
  const AName: string; out Msg: string): Boolean;
var
  Specs: TSMCompSpecs;
  Cpos: Integer;
begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  if Length(Specs) = 0 then
  begin
    Msg := '当前元素没有组件，没有布局可存';
    Exit;
  end;
  EdIniSet(EdLayoutKey(AColl), AName, EdLayoutToStr(Specs));
  Msg := Format('布局 "%s" 已存（%d 个组件）', [AName, Length(Specs)]);
  Result := True;
end;

function EdLayoutApply(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const AName: string; out Msg: string): Boolean;
var
  Specs, NewSpecs: TSMCompSpecs;
  Empty: TSMFileWrites;
  Cpos, i, n: Integer;
  s: string;
  vals: array[0..3] of Integer;
  p, got: Integer;

  function NextInt: Boolean;
  var
    q: Integer;
    part: string;
  begin
    Result := False;
    q := Pos(',', s);
    if q = 0 then
    begin
      q := Pos(';', s);
      if q = 0 then
        Exit;
      part := Copy(s, 1, q - 1);
      s := Copy(s, q + 1, MaxInt);
    end
    else
    begin
      part := Copy(s, 1, q - 1);
      s := Copy(s, q + 1, MaxInt);
    end;
    p := StrToIntDef(Trim(part), 0);
    Result := True;
  end;

begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  s := EdIniGet(EdLayoutKey(AColl), AName, '');
  if s = '' then
  begin
    Msg := '还没有存过布局 "' + AName + '"';
    Exit;
  end;
  NewSpecs := Specs;
  n := 0;
  while (s <> '') and (n <= High(NewSpecs)) do
  begin
    got := 0;
    for i := 0 to 3 do
    begin
      if not NextInt then
        Break;
      vals[i] := p;
      Inc(got);
    end;
    if got < 4 then
      Break;
    NewSpecs[n].Geo.Left := vals[0];
    NewSpecs[n].Geo.Top := vals[1];
    NewSpecs[n].Geo.Width := vals[2];
    NewSpecs[n].Geo.Height := vals[3];
    Inc(n);
  end;
  if n = 0 then
  begin
    Msg := '布局 "' + AName + '" 里没有可用的数据';
    Exit;
  end;
  SetLength(Empty, 0);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, '', False,
    False, 0, Empty, Msg) then
  begin
    Msg := '应用布局落盘失败：' + Msg;
    Exit;
  end;
  Msg := Format('应用布局 "%s"：改了 %d 个组件的几何', [AName, n]);
  Result := True;
end;

function EdBackgroundSet(const AValue: string; out Msg: string): Boolean;
begin
  EdIniSet('background', 'arrangement', AValue);
  Msg := '背景排布 = ' + AValue +
    '（元素背景图的存储格式还没解，这里只保存界面状态）';
  Result := True;
end;

function EdMctSet(AForm: TForm; const AValue: string; out Msg: string): Boolean;
var
  c: TComponent;
begin
  EdIniSet('mct', 'mode', AValue);
  if AForm <> nil then
  begin
    c := AForm.FindComponent('MITestNone');
    if c is TMenuItem then
      TMenuItem(c).Checked := AValue = 'none';
    c := AForm.FindComponent('MITestWrong');
    if c is TMenuItem then
      TMenuItem(c).Checked := AValue = 'wrong';
    c := AForm.FindComponent('MITestCorrect');
    if c is TMenuItem then
      TMenuItem(c).Checked := AValue = 'correct';
  end;
  Msg := 'MCT 选择 = ' + AValue +
    '（原版的 MCT 评分写入 RepetitionHistory 的 +27 类别字段，格式未确认，'
    + '这里只记界面状态）';
  Result := True;
end;

function EdAlarm(AForm: TForm; const AKind: string; out Msg: string): Boolean;
begin
  if AKind = 'set' then
  begin
    EdIniSet('alarm', 'set', '1');
    EdIniSet('alarm', 'when', FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    Msg := '已记下闹钟（' + EdIniGet('alarm', 'when', '') +
      '）——原版闹钟的服务进程没有复刻';
  end
  else
  begin
    EdIniSet('alarm', 'set', '0');
    EdIniSet('alarm', 'when', '');
    Msg := '闹钟已取消';
  end;
  Result := True;
end;

function EdChooseMusic(AForm: TForm; out Msg: string): Boolean;
var
  dlg: TOpenDialog;
begin
  Result := False;
  Msg := '';
  dlg := TOpenDialog.Create(nil);
  try
    dlg.Title := 'Choose music';
    dlg.Filter := 'Audio|*.wav;*.mp3;*.wma;*.mid|All files|*.*';
    if not dlg.Execute then
    begin
      Msg := '取消';
      Exit;
    end;
    EdIniSet('alarm', 'music', dlg.FileName);
    Msg := '闹钟音乐 = ' + dlg.FileName;
    Result := True;
  finally
    dlg.Free;
  end;
end;

{ 把所有图片组件拉到标准几何（Image > Fit pictures） }
function EdFitAllPictures(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  out Msg: string): Boolean;
var
  Specs, NewSpecs: TSMCompSpecs;
  Empty: TSMFileWrites;
  Cpos, i, n: Integer;
begin
  Result := False;
  Msg := '';
  if not ElWindReadComponents(AColl, Slot, Specs, Cpos) then
  begin
    Msg := '读不到元素的组件组';
    Exit;
  end;
  NewSpecs := Specs;
  n := 0;
  for i := 0 to High(NewSpecs) do
    if NewSpecs[i].TypeHeader = SM_COMP_IMAGE then
    begin
      NewSpecs[i].Geo := GEO_SINGLE;
      Inc(n);
    end;
  if n = 0 then
  begin
    Msg := '当前元素没有图片组件';
    Exit;
  end;
  SetLength(Empty, 0);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, '', False,
    False, 0, Empty, Msg) then
  begin
    Msg := 'Fit pictures 落盘失败：' + Msg;
    Exit;
  end;
  Msg := Format('Fit pictures：%d 个图片组件拉到标准几何 %d,%d,%d,%d',
    [n, GEO_SINGLE.Left, GEO_SINGLE.Top, GEO_SINGLE.Width, GEO_SINGLE.Height]);
  Result := True;
end;

{ 元素背景色（写在正文最外层 div 的 style 上，走 smelwindfmt 的 color 逻辑） }
function EdElementColor(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACss: string; out Msg: string): Boolean;
var
  body, nb, css: string;
  dlg: TColorDialog;
  hex: string;
begin
  Result := False;
  Msg := '';
  css := ACss;
  if (css = '') and (EditAutoColor <> '') then
    css := 'background-color:' + EditAutoColor
  else if css = '' then
  begin
    dlg := TColorDialog.Create(nil);
    try
      if not dlg.Execute then
      begin
        Msg := '取消';
        Exit;
      end;
      hex := Format('#%.2x%.2x%.2x',
        [GetRValue(ColorToRGB(dlg.Color)), GetGValue(ColorToRGB(dlg.Color)),
         GetBValue(ColorToRGB(dlg.Color))]);
      css := 'background-color:' + hex;
    finally
      dlg.Free;
    end;
  end;
  body := EdBodyOf(AColl, Slot);
  hex := FmtGetStyleAttr(body);
  if (hex <> '') and (Pos(LowerCase(css), LowerCase(hex)) = 0) then
    css := hex + ';' + css;
  nb := FmtSetStyleAttr(body, css);
  if not EdSetBody(AForm, AColl, Slot, nb, Msg) then
  begin
    Msg := '设元素颜色失败：' + Msg;
    Exit;
  end;
  Msg := '元素颜色：' + css;
  Result := True;
end;

{ ============================================================== 命令表 }

const
  SME_CMD_COUNT = 100;
  { 「命令名|分组」；分组 ①菜单②剪贴板③阅读位置④发送⑤属性跳转⑥程序与界面 }
  SME_CMD: array[0..SME_CMD_COUNT - 1] of string = (
    { ---- ① 菜单弹出 / 子菜单容器（15） ---- }
    'ElementMenuPopup|1',
    'FilesPopup|1',
    'SearchesPopup|1',
    'TextPopup|1',
    'MICopyCutPasteClick|1',
    'MICopyTextsClick|1',
    'MIElementTypeClick|1',
    'MIModeClick|1',
    'MIEMailElementClick|1',
    'MICompModeClick|1',
    'MIBackgroundClick|1',
    'MIBckgArrangementClick|1',
    'MIImageMenuClick|1',
    'MISoundMenuClick|1',
    'MIImageSizeClick|1',
    { ---- ② 文本操作与剪贴板（18） ---- }
    'MISelectAllClick|2',
    'InvSelectAll1Click|2',
    'MICopyClick|2',
    'MICutClick|2',
    'MIComponentPasteClick|2',
    'MIDeleteContentClick|2',
    'MIUndoClick|2',
    'MICopyElementSourceClick|2',
    'MICopyQAClick|2',
    'MICopyTextClick|2',
    'MICopyComponentClick|2',
    'MICopyToClipboardClick|2',
    'MICopyTranscriptionClick|2',
    'MICopyPathClick|2',
    'MIDeleteBeforeCursorClick|2',
    'MIDeleteAfterTextClick|2',
    'MIHighlightClick|2',
    'MIIgnoreTextClick|2',
    { ---- ③ 阅读位置（3） ---- }
    'MISetReadPointClick|3',
    'MIGoToReadPointClick|3',
    'MIClearReadPointClick|3',
    { ---- ④ 发送（8） ---- }
    'MISendHTMLClick|4',
    'MIMailTextsClick|4',
    'MIMailQAClick|4',
    'MISendElementClick|4',
    'MailBtnClick|4',
    'MISendPictureClick|4',
    'MIEMailClick|4',
    'MIReplyToSelectionClick|4',
    { ---- ⑤ 元素属性与跳转（20） ---- }
    'MITitleClick|5',
    'MIItemClick|5',
    'MITopicClick|5',
    'MIConceptClick|5',
    'MIElementMenuClick|5',
    'MIDeleteElementClick|5',
    'MIMoveElementClick|5',
    'MITransferElementClick|5',
    'MISwapClick|5',
    'MIGoToElementClick|5',
    'MIParentElementClick|5',
    'MINextSiblingClick|5',
    'MIPreviousSiblingClick|5',
    'MIFirstChildClick|5',
    'MILastChildClick|5',
    'MIPathClick|5',
    'MINextElementClick|5',
    'MIPreviousElementClick|5',
    'MIOptionsClick|5',
    'MICommanderClick|5',
    { ---- ⑥ 朗读 / 本机程序 / 其它界面（36） ---- }
    'MIPlayButtonTextClick|6',
    'MIStopButtonTextClick|6',
    'MIViewFileClick|6',
    'MIEditFileClick|6',
    'MISaveFileClick|6',
    'MIDeleteFileClick|6',
    'MIWebSearchClick|6',
    'MIAutoPlayClick|6',
    'MITestRepetitionClick|6',
    'MIRepleatAutoPlayClick|6',
    'MIImportClick|6',
    'MIViewSourceClick|6',
    'MIScriptClick|6',
    'MILayoutManagerClick|6',
    'MIApplydefaultlayoutClick|6',
    'MISaveLayoutClick|6',
    'MISaveDefaultLayoutClick|6',
    'MIBckgTopLeftClick|6',
    'MIBckgCenterClick|6',
    'MIBckgTileClick|6',
    'MIBckgStretchClick|6',
    'MIBckgDeleteClick|6',
    'MICompColorClick|6',
    'MIElColorClick|6',
    'MIDefaultColorClick|6',
    'MIFitAllPicturesClick|6',
    'MITestClick|6',
    'MITestNoneClick|6',
    'MITestWrongClick|6',
    'MITestCorrectClick|6',
    'InvCancelgrade1Click|6',
    'MISetAlarmClick|6',
    'Cancelalarm1Click|6',
    'Choosemusic1Click|6',
    'MIImportBackgroundClick|6',
    'MIBrowserMenuClick|6'
  );

function ElWindEditCommands: TStringList;
var
  i: Integer;
begin
  Result := TStringList.Create;
  for i := 0 to SME_CMD_COUNT - 1 do
    Result.Add(Copy(SME_CMD[i], 1, Pos('|', SME_CMD[i]) - 1));
end;

function ElWindEditGroupOf(const ACommand: string): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to SME_CMD_COUNT - 1 do
    if Copy(SME_CMD[i], 1, Pos('|', SME_CMD[i]) - 1) = ACommand then
      Exit(Copy(SME_CMD[i], Pos('|', SME_CMD[i]) + 1, MaxInt));
end;

{ ============================================================== 总入口 }

function EdRun(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string; out Msg: string): Boolean;
var
  txt: string;
  n: Integer;
begin
  Result := False;
  Msg := '';

  { ---- ① 菜单弹出 / 子菜单容器 ---- }
  if ACommand = 'ElementMenuPopup' then
    Exit(EdMenuPopupState(AForm, AColl, Slot, 'element'));
  if ACommand = 'FilesPopup' then
    Exit(EdMenuPopupState(AForm, AColl, Slot, 'files'));
  if ACommand = 'SearchesPopup' then
    Exit(EdMenuPopupState(AForm, AColl, Slot, 'searches'));
  if ACommand = 'TextPopup' then
    Exit(EdMenuPopupState(AForm, AColl, Slot, 'text'));
  if (ACommand = 'MICopyCutPasteClick') or (ACommand = 'MICopyTextsClick') or
     (ACommand = 'MIElementTypeClick') or (ACommand = 'MIModeClick') or
     (ACommand = 'MIEMailElementClick') or (ACommand = 'MICompModeClick') or
     (ACommand = 'MIBackgroundClick') or (ACommand = 'MIBckgArrangementClick') or
     (ACommand = 'MIImageMenuClick') or (ACommand = 'MISoundMenuClick') or
     (ACommand = 'MIImageSizeClick') then
  begin
    EdInfo('容器项 ' + ACommand + '（只管展开子菜单，无动作）');
    Exit(False);
  end;

  { ---- ② 文本操作与剪贴板 ---- }
  if ACommand = 'MISelectAllClick' then
    Exit(EdSelectAll(AForm, 'Select all'));
  if ACommand = 'InvSelectAll1Click' then
    Exit(EdSelectAll(AForm, 'Inv: Select All'));
  if ACommand = 'MICopyClick' then
  begin
    Result := EdCopyComponent(AForm, AColl, Slot, 'Copy', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICutClick' then
  begin
    if EdCopyComponent(AForm, AColl, Slot, 'Cut', Msg) then
      Result := EdDeleteSelectedComponent(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIComponentPasteClick' then
  begin
    Result := EdPasteComponent(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIDeleteContentClick' then
  begin
    Result := EdDeleteSelectedComponent(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIUndoClick' then
  begin
    if (AColl <> nil) and (Slot >= 1) then
      Result := EdUndo(AForm, AColl, Slot, Msg)
    else
      Msg := '还没有打开集合';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICopyElementSourceClick' then
  begin
    Result := EdClipboardElement(AColl, Slot, 'source', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICopyQAClick' then
  begin
    Result := EdClipboardElement(AColl, Slot, 'qa', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICopyTextClick' then
  begin
    Result := EdClipboardElement(AColl, Slot, 'texts', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICopyComponentClick' then
  begin
    Result := EdCopyComponent(AForm, AColl, Slot, 'Copy component', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICopyToClipboardClick' then
  begin
    Result := EdClipboardElement(AColl, Slot, 'element', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICopyTranscriptionClick' then
  begin
    Result := EdClipboardElement(AColl, Slot, 'transcription', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICopyPathClick' then
  begin
    Result := EdCopyComponentPath(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIDeleteBeforeCursorClick' then
  begin
    Result := EdDeleteAround(AForm, AColl, Slot, True, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIDeleteAfterTextClick' then
  begin
    Result := EdDeleteAround(AForm, AColl, Slot, False, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIHighlightClick' then
  begin
    Result := EdWrapSelection(AForm, AColl, Slot, SME_HIGHLIGHT_OPEN, '高亮', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIIgnoreTextClick' then
  begin
    Result := EdWrapSelection(AForm, AColl, Slot, SME_IGNORE_OPEN, '标记忽略', Msg);
    EdInfo(Msg);
    Exit;
  end;

  { ---- ③ 阅读位置 ---- }
  if ACommand = 'MISetReadPointClick' then
  begin
    Result := EdReadPointSet(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIGoToReadPointClick' then
  begin
    Result := EdReadPointGoTo(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIClearReadPointClick' then
  begin
    Result := EdReadPointClear(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;

  { ---- ④ 发送 ---- }
  if ACommand = 'MISendHTMLClick' then
  begin
    Result := EdSend(AForm, AColl, Slot, 'html', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIMailTextsClick' then
  begin
    Result := EdSend(AForm, AColl, Slot, 'texts', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIMailQAClick' then
  begin
    Result := EdSend(AForm, AColl, Slot, 'qa', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if (ACommand = 'MISendElementClick') or (ACommand = 'MailBtnClick') then
  begin
    Result := EdSend(AForm, AColl, Slot, 'element', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MISendPictureClick' then
  begin
    Result := EdSend(AForm, AColl, Slot, 'picture', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIEMailClick' then
  begin
    if EdSelection(AForm, AColl, Slot, n, n, txt) then
      Result := EdSend(AForm, AColl, Slot, 'texts', Msg)
    else
      Result := EdSend(AForm, AColl, Slot, 'element', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIReplyToSelectionClick' then
  begin
    Result := EdSend(AForm, AColl, Slot, 'selection', Msg);
    EdInfo(Msg);
    Exit;
  end;

  { ---- ⑤ 元素属性与跳转 ---- }
  if ACommand = 'MITitleClick' then
  begin
    Result := EdSetTitle(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIItemClick' then
  begin
    Result := EdSetElementType(AColl, Slot, SM_TYPE_ITEM, 'Item', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MITopicClick' then
  begin
    Result := EdSetElementType(AColl, Slot, SM_TYPE_TOPIC, 'Topic', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIConceptClick' then
  begin
    Result := EdSetElementType(AColl, Slot, SM_TYPE_CONCEPT, 'Concept', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIElementMenuClick' then
  begin
    if (AForm <> nil) and (not EditSilent) and
       (AForm.FindComponent('ElementMenu') is TPopupMenu) then
    begin
      { 在窗口左上角弹出元素菜单（和原版的 Tools > Element menu 一致） }
      TPopupMenu(AForm.FindComponent('ElementMenu')).Popup(24, 120);
      Result := True;
      Msg := '弹出元素菜单';
    end
    else
      Msg := '静默模式：不弹菜单';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIDeleteElementClick' then
  begin
    Result := EdDeleteElement(AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIMoveElementClick' then
  begin
    Result := EdMoveElement(AColl, Slot, 'Move element', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MITransferElementClick' then
  begin
    Result := EdMoveElement(AColl, Slot, 'Transfer element', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MISwapClick' then
  begin
    Result := EdSwapQA(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIGoToElementClick' then
  begin
    Result := EdGotoElement(AForm, AColl, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIParentElementClick' then
    Exit(EdNav(AForm, AColl, Slot, 'parent'));
  if ACommand = 'MINextSiblingClick' then
    Exit(EdNav(AForm, AColl, Slot, 'next-sibling'));
  if ACommand = 'MIPreviousSiblingClick' then
    Exit(EdNav(AForm, AColl, Slot, 'prev-sibling'));
  if ACommand = 'MIFirstChildClick' then
    Exit(EdNav(AForm, AColl, Slot, 'first-child'));
  if ACommand = 'MILastChildClick' then
    Exit(EdNav(AForm, AColl, Slot, 'last-child'));
  if ACommand = 'MIPathClick' then
  begin
    Result := EdAncestors(AForm, AColl, Slot, Msg);
    Exit;
  end;
  if ACommand = 'MINextElementClick' then
    Exit(EdNav(AForm, AColl, Slot, 'next-order'));
  if ACommand = 'MIPreviousElementClick' then
    Exit(EdNav(AForm, AColl, Slot, 'prev-order'));
  if ACommand = 'MIOptionsClick' then
  begin
    Result := OpenRebuiltForm('TOptions');
    Msg := '打开 Options 对话框';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICommanderClick' then
  begin
    Result := OpenRebuiltForm('TCommanderDlg');
    Msg := '打开 Commander 对话框';
    EdInfo(Msg);
    Exit;
  end;

  { ---- ⑥ 朗读 / 本机程序 / 其它界面 ---- }
  if ACommand = 'MIPlayButtonTextClick' then
  begin
    Result := EdSpeakFrom(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIStopButtonTextClick' then
  begin
    Result := EdStopSpeak(Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIViewFileClick' then
  begin
    Result := EdComponentFile(AForm, AColl, Slot, 'view', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIEditFileClick' then
  begin
    Result := EdComponentFile(AForm, AColl, Slot, 'edit', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MISaveFileClick' then
  begin
    Result := EdComponentFile(AForm, AColl, Slot, 'save', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIDeleteFileClick' then
  begin
    Result := EdComponentFile(AForm, AColl, Slot, 'delete', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIWebSearchClick' then
  begin
    Result := EdWebSearch(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIAutoPlayClick' then
  begin
    Result := EdToggleIni('element', 'autoplay', 0, n);
    Msg := 'AutoPlay = ' + IntToStr(n) + '（只记界面状态）';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MITestRepetitionClick' then
  begin
    Msg := 'Test repetition cycle：需要学习会话（用 Learn 按钮开一次会话再试）';
    EdInfo(Msg);
    Exit(False);
  end;
  if ACommand = 'MIRepleatAutoPlayClick' then
  begin
    Result := EdToggleIni('element', 'repeat-autoplay', 0, n);
    Msg := 'Repeat Autoplay = ' + IntToStr(n) + '（只记界面状态）';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIImportClick' then
  begin
    Result := EdImportIntoComponent(AForm, AColl, Slot, '图片组件', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIViewSourceClick' then
  begin
    Result := EdViewSource(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIScriptClick' then
  begin
    Result := OpenRebuiltForm('TScriptEditor');
    Msg := '打开脚本编辑器';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MILayoutManagerClick' then
  begin
    Result := OpenRebuiltForm('TLayoutDlg');
    Msg := '打开 Layout 对话框';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIApplydefaultlayoutClick' then
  begin
    Result := EdLayoutApply(AForm, AColl, Slot, 'default', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MISaveLayoutClick' then
  begin
    Result := EdLayoutSave(AColl, Slot, 'current', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MISaveDefaultLayoutClick' then
  begin
    Result := EdLayoutSave(AColl, Slot, 'default', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIBckgTopLeftClick' then
  begin
    Result := EdBackgroundSet('topleft', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIBckgCenterClick' then
  begin
    Result := EdBackgroundSet('center', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIBckgTileClick' then
  begin
    Result := EdBackgroundSet('tile', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIBckgStretchClick' then
  begin
    Result := EdBackgroundSet('stretch', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIBckgDeleteClick' then
  begin
    Result := EdBackgroundSet('', Msg);
    Msg := '背景图/排布已清空（界面状态）';
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MICompColorClick' then
  begin
    Msg := '组件颜色只记界面状态（compon.dat 里没有颜色字段）';
    EdIniSet('component', 'color', EditAutoColor);
    EdInfo(Msg);
    Exit(True);
  end;
  if ACommand = 'MIElColorClick' then
  begin
    Result := EdElementColor(AForm, AColl, Slot, '', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIDefaultColorClick' then
  begin
    Result := EdElementColor(AForm, AColl, Slot, 'background-color:#ffffff', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIFitAllPicturesClick' then
  begin
    Result := EdFitAllPictures(AForm, AColl, Slot, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MITestClick' then
  begin
    Msg := 'MCT 子菜单（当前 = ' + EdIniGet('mct', 'mode', 'none') + '）';
    EdInfo(Msg);
    Exit(False);
  end;
  if ACommand = 'MITestNoneClick' then
  begin
    Result := EdMctSet(AForm, 'none', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MITestWrongClick' then
  begin
    Result := EdMctSet(AForm, 'wrong', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MITestCorrectClick' then
  begin
    Result := EdMctSet(AForm, 'correct', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'InvCancelgrade1Click' then
  begin
    if AForm <> nil then
      LearnShowPanels(AForm, LearnPanelsVisible(AForm), False);
    Msg := 'Inv: Cancel Grade —— 收起评分面板';
    EdInfo(Msg);
    Exit(True);
  end;
  if ACommand = 'MISetAlarmClick' then
  begin
    Result := EdAlarm(AForm, 'set', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'Cancelalarm1Click' then
  begin
    Result := EdAlarm(AForm, 'cancel', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'Choosemusic1Click' then
  begin
    Result := EdChooseMusic(AForm, Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIImportBackgroundClick' then
  begin
    Result := EdImportIntoComponent(AForm, AColl, Slot, '背景图片', Msg);
    EdInfo(Msg);
    Exit;
  end;
  if ACommand = 'MIBrowserMenuClick' then
  begin
    Result := OpenRebuiltForm('TBrowser');
    Msg := '打开元素浏览器';
    EdInfo(Msg);
    Exit;
  end;

  EdInfo('未实现的命令（保持 DispatchAction）：' + ACommand);
  Msg := '未实现：' + ACommand;
end;

function ElWindEditRun(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  const ACommand: string): Boolean;
var
  msg: string;
begin
  Result := False;
  msg := '';
  try
    Result := EdRun(AForm, AColl, Slot, ACommand, msg);
    if msg <> '' then
      ElWindEditLog(Format('[%s] slot=%d result=%s msg=%s',
        [ACommand, Slot, BoolToStr(Result, True), msg]))
    else
      ElWindEditLog(Format('[%s] slot=%d result=%s',
        [ACommand, Slot, BoolToStr(Result, True)]));
  except
    on E: Exception do
    begin
      ElWindEditLog(Format('[%s] EXCEPTION %s: %s',
        [ACommand, E.ClassName, E.Message]));
      if not EditSilent then
        MessageDlg('元素窗口', Format('%s 出错：%s: %s',
          [ACommand, E.ClassName, E.Message]), mtError, [mbOK], 0);
      Result := False;
    end;
  end;
end;

{ 自检：命令表本身是否自洽（100 条、无重复、每条都在分组里）。
  返回失败项数；Report 由调用方创建。 }
function ElWindEditSelfTest(out Report: TStringList): Integer;
var
  i, j: Integer;
  a, b: string;
begin
  Result := 0;
  if Report = nil then
    Exit(1);
  Report.Add(Format('command count = %d (expect %d)', [SME_CMD_COUNT, 100]));
  if SME_CMD_COUNT <> 100 then
  begin
    Report.Add('ERROR: count mismatch');
    Inc(Result);
  end;
  for i := 0 to SME_CMD_COUNT - 1 do
  begin
    a := Copy(SME_CMD[i], 1, Pos('|', SME_CMD[i]) - 1);
    if ElWindEditGroupOf(a) = '' then
    begin
      Report.Add('ERROR: no group for ' + a);
      Inc(Result);
    end;
    for j := i + 1 to SME_CMD_COUNT - 1 do
    begin
      b := Copy(SME_CMD[j], 1, Pos('|', SME_CMD[j]) - 1);
      if a = b then
      begin
        Report.Add('ERROR: duplicate ' + a);
        Inc(Result);
      end;
    end;
  end;
  Report.Add(Format('self test: %d problem(s)', [Result]));
end;

initialization
  EditLog := TStringList.Create;
  EditUndoLen := 0;
  SetLength(EditUndo, SME_UNDO_MAX);
  EdInstallControls;

finalization
  FreeAndNil(EditLog);

end.
