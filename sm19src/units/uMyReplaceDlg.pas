unit uMyReplaceDlg;

{ 替换窗口（Replacing texts）：找 + 替换，改的是文本注册表。

  ── 为什么不能原地改 registry\Text.rtx ────────────────────────────────
    同一条文本记录可以被多个元素共享（Text.mem 的 useCount > 1，引用链
    Text.lst 里挂着多个槽位）。EXTEST 里就有现成例子：
      成员 3  = 'BBB second paragraph'                链 [3, 9]   （槽位 3 和 9 共用）
      成员 7  = 'AAA ... BBB [.] paragraph ...'        链 [4, 8]   （槽位 4 和 8 共用）
      成员 2  = 'AAA ... \r\nBBB [...] paragraph...'   链 [4, 8]   （同一正文正文记录）
    原地改字节会让「另一个元素」的文本一起变——那是数据损坏，不是替换。

  ── 因此的四步（与 smextract.ExtractElement 改父元素正文同一套路） ────
    1. 读出旧成员的原样字节（smtextreg.MemberTextById，保留 0x02 格式标记）
    2. 在字节层面找 -> 替换，得到新文本
    3. smtextreg.AddTextLinked 追加一条**新**记录（useCount = 1，链 = [本槽位]）
    4. 把**本元素**的组件 registryId（compon.dat 组件 +20）指向新记录；
       旧记录一个字节都不动（useCount / 链保持原样，VerifyChains 依旧通过，
       代价是泄漏一条旧记录 —— 与原版改写正文时的做法一致）
    标题替换同理，只是改的是元素记录 +2（titleTextId）。注意 +2 是元素身份，
    改它等于给它换 id，所以默认只替换正文（界面上的 Titles 复选框默认不勾）。

  ── 落盘 ──────────────────────────────────────────────────────────────
    全部改动先在内存里做完，跑 VerifyChains(Mem, Lst) 自检，再用
    smextract.CommitFiles 两阶段落盘（写 tmp -> 改名替换，失败按备份还原）。
    元素窗口读的是磁盘，替换后 ShowElement 立刻能看到新正文。 }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Types, Math, Forms, Controls, Graphics, Dialogs, Menus, StdCtrls, ExtCtrls, ComCtrls, Buttons, Grids, ExtDlgs, ImgList, FileCtrl, CheckLst, Spin, ColorBox, MaskEdit, ActnList, Calendar, LCLType, LCLIntf, LResources, compat, smactions,
  smsettings, smcollection, smcompon, smcomponwr, smnav, smtextreg, smwrite, smextract, IniFiles;

type
  TSMReplaceOptions = record
    CaseSensitive: Boolean;
    WholeWord: Boolean;
    InTitles: Boolean;
    InBodies: Boolean;
    WriteElementHtml: Boolean;
  end;

  TSMReplaceHit = record
    Slot: Integer;
    InTitle: Boolean;
    InBody: Boolean;
    Count: Integer;        { 这个元素里被替换掉的次数 }
    NewTitleId: Integer;
    NewBodyId: Integer;
  end;
  TSMReplaceHits = array of TSMReplaceHit;

  TMyReplaceDlg = class(TForm)
    Label1: TLabel;
    Label2: TLabel;
    FindEdit: TEdit;
    ReplaceEdit: TEdit;
    FindBtn: TBitBtn;
    ReplaceBtn: TBitBtn;
    ReplaceAllBtn: TBitBtn;
    Cancel: TBitBtn;
    PopupMenu1: TPopupMenu;
    MIEscape: TMenuItem;
    procedure CancelClick(Sender: TObject);
    procedure FindBtnClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var AAction: TCloseAction);
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure MIEscapeClick(Sender: TObject);
    procedure ReplaceAllBtnClick(Sender: TObject);
    procedure ReplaceBtnClick(Sender: TObject);
  private
    FCollection: TSMCollection;
    FElems: TSMElements;
    FOrder: TIntArray;
    FCompon: TBytes;
    FTexts: array of string;
    FMatchSlot: Integer;
    FMatchWhere: string;
    FNextSearch: Integer;
    FStatus: TLabel;
    FLogView: TMemo;
    FMatchingCase: TCheckBox;
    FMatchingWords: TCheckBox;
    FInTitles: TCheckBox;
    FInBodies: TCheckBox;
    procedure BuildRuntimeUi;
    function ResolveRoot: string;
    procedure LoadCollectionRoot(const ARoot: string);
    procedure LoadPool;
    procedure FreeData;
    function TextOf(const AMember: Integer): string;
    function BodyRecordOf(const ASlot: Integer): Integer;
    function Options: TSMReplaceOptions;
    procedure Log(const S: string);
    procedure SetStatus(const S: string);
    function ReplaceOne(const AAll: Boolean): Boolean;
    procedure JumpToSlot(const ASlot: Integer);
  public
    procedure OpenCollection(const ARoot: string);
    procedure SetQuery(const AFind, AReplace: string);
    function FindNextMatch: Boolean;
    function MatchSlot: Integer;
    function MatchWhere: string;
    function ReplaceOneElement: Boolean;
    function ReplaceEverywhere: Boolean;
    function StatusText: string;
    function LogText: string;
    property Collection: TSMCollection read FCollection;
  end;

var
  MyReplaceDlg: TMyReplaceDlg;

{ ---- 纯函数（测试直接调用） ---- }

{ 大小写不敏感 = 只对 ASCII A-Z 折叠；整词 = 边界字节不是 [A-Za-z0-9_>=128]。 }
function ReplaceAllBytes(const Src, Find, Repl: TBytes; ACaseSensitive,
  AWholeWord: Boolean; out ACount: Integer): TBytes;

{ 一条文本在字节层面出现几次（与 ReplaceAllBytes 的判定完全一致） }
function CountOccurrences(const Src, Find: TBytes; ACaseSensitive,
  AWholeWord: Boolean): Integer;

{ 集合级替换：AOnlySlot = 0 表示所有活元素，否则只处理该槽位。
  成功返回 True 并已落盘；失败返回 False，AErr 说明原因，磁盘不动。 }
function ReplaceInCollection(const ARoot, AFind, AReplace: string;
  const AOpts: TSMReplaceOptions; AOnlySlot: Integer;
  out AHits: TSMReplaceHits; out AErr: string): Boolean;

implementation

{$R *.lfm}

uses
  uElWind;

const
  TSM_ELEM_SIZE = 118;
  TSM_EI_TITLE_ID = 2;
  TSM_EI_COMPON_POS = 6;
  TSM_FREE_TITLE_ID = -1;

{ ------------------------------------------------------------------ 工具 }

function BytesToStr(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function StrToBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function LoadFileBytes(const APath: string; out AOk: Boolean): TBytes;
var
  fs: TFileStream;
begin
  AOk := False;
  SetLength(Result, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
    AOk := True;
  finally
    fs.Free;
  end;
end;

function GetI32(const D: TBytes; Off: Integer): LongInt; inline;
var
  u: LongWord;
begin
  u := LongWord(D[Off]) or (LongWord(D[Off + 1]) shl 8) or
       (LongWord(D[Off + 2]) shl 16) or (LongWord(D[Off + 3]) shl 24);
  Result := LongInt(u);
end;

procedure PutI32(var D: TBytes; Off: Integer; Value: LongInt); inline;
var
  u: LongWord;
begin
  u := LongWord(Value);
  D[Off] := Byte(u and $FF);
  D[Off + 1] := Byte((u shr 8) and $FF);
  D[Off + 2] := Byte((u shr 16) and $FF);
  D[Off + 3] := Byte((u shr 24) and $FF);
end;

function LowerB(const B: Byte): Byte; inline;
begin
  if (B >= Ord('A')) and (B <= Ord('Z')) then
    Result := B + 32
  else
    Result := B;
end;

function IsWordB(const B: Byte): Boolean; inline;
begin
  Result := (B >= Ord('0')) and (B <= Ord('9'));
  if not Result then
    Result := (B >= Ord('A')) and (B <= Ord('Z'));
  if not Result then
    Result := (B >= Ord('a')) and (B <= Ord('z'));
  if not Result then
    Result := B >= 128;
end;

{ Src[AIndex] 起是否命中 Find（0-based） }
function MatchAt(const Src, Find: TBytes; AIndex: Integer; ACaseSensitive: Boolean): Boolean;
var
  j: Integer;
  a, b: Byte;
begin
  Result := False;
  if AIndex + Length(Find) > Length(Src) then
    Exit;
  for j := 0 to High(Find) do
  begin
    a := Src[AIndex + j];
    b := Find[j];
    if not ACaseSensitive then
    begin
      a := LowerB(a);
      b := LowerB(b);
    end;
    if a <> b then
      Exit;
  end;
  Result := True;
end;

function BoundaryOk(const Src, Find: TBytes; AIndex, ACount: Integer;
  AWholeWord: Boolean): Boolean;
begin
  Result := True;
  if not AWholeWord then
    Exit;
  if (AIndex > 0) and IsWordB(Src[AIndex - 1]) then
    Exit(False);
  if (AIndex + ACount < Length(Src)) and IsWordB(Src[AIndex + ACount]) then
    Exit(False);
end;

function CountOccurrences(const Src, Find: TBytes; ACaseSensitive,
  AWholeWord: Boolean): Integer;
var
  i, n: Integer;
begin
  Result := 0;
  n := Length(Find);
  if (n = 0) or (Length(Src) < n) then
    Exit;
  i := 0;
  while i <= Length(Src) - n do
  begin
    if MatchAt(Src, Find, i, ACaseSensitive) and
       BoundaryOk(Src, Find, i, n, AWholeWord) then
    begin
      Inc(Result);
      Inc(i, n);
    end
    else
      Inc(i);
  end;
end;

function ReplaceAllBytes(const Src, Find, Repl: TBytes; ACaseSensitive,
  AWholeWord: Boolean; out ACount: Integer): TBytes;
var
  i, n, m, outLen: Integer;
  found: Boolean;
begin
  ACount := 0;
  n := Length(Find);
  m := Length(Repl);
  if (n = 0) or (Length(Src) < n) then
  begin
    Result := Copy(Src, 0, Length(Src));
    Exit;
  end;

  { 先数一遍，好一次性分配 }
  i := 0;
  while i <= Length(Src) - n do
  begin
    if MatchAt(Src, Find, i, ACaseSensitive) and
       BoundaryOk(Src, Find, i, n, AWholeWord) then
    begin
      Inc(ACount);
      Inc(i, n);
    end
    else
      Inc(i);
  end;
  if ACount = 0 then
  begin
    Result := Copy(Src, 0, Length(Src));
    Exit;
  end;

  outLen := Length(Src) + ACount * (m - n);
  SetLength(Result, outLen);
  i := 0;
  outLen := 0;
  while i < Length(Src) do
  begin
    found := (i <= Length(Src) - n) and MatchAt(Src, Find, i, ACaseSensitive) and
      BoundaryOk(Src, Find, i, n, AWholeWord);
    if found then
    begin
      if m > 0 then
        Move(Repl[0], Result[outLen], m);
      Inc(outLen, m);
      Inc(i, n);
    end
    else
    begin
      Result[outLen] := Src[i];
      Inc(outLen);
      Inc(i);
    end;
  end;
  SetLength(Result, outLen);
end;

{ 组件组里第一个 HTML 组件：registryId 与它在 compon.dat 里的绝对偏移 }
function FindFirstHtmlEx(const Data: TBytes; ComponPos: Integer;
  out ARid, AAbsOffset: Integer): Boolean;
var
  g: TSMComponentGroup;
  k, cursor: Integer;
begin
  Result := False;
  ARid := 0;
  AAbsOffset := -1;
  if ComponPos < 0 then
    Exit;
  if not ParseGroup(Data, ComponPos, g) then
    Exit;
  if Length(g.Components) = 0 then
    Exit;
  cursor := ComponPos + 11 + g.Skip;
  for k := 0 to High(g.Components) do
  begin
    if g.Components[k].TypeHeader = SM_HTML_HEADER then
    begin
      ARid := g.Components[k].RegistryId;
      AAbsOffset := cursor;
      Exit(True);
    end;
    Inc(cursor, g.Components[k].Size);
  end;
end;

{ ------------------------------------------------------------------ 主引擎 }

function ReplaceInCollection(const ARoot, AFind, AReplace: string;
  const AOpts: TSMReplaceOptions; AOnlySlot: Integer;
  out AHits: TSMReplaceHits; out AErr: string): Boolean;
var
  base, pInfo, pCompon, pRtx, pMem, pLst, pPtr, pElements: string;
  Info, Compon, Rtx, Mem, Lst, Ptr: TBytes;
  ok: Boolean;
  rows, i, slot, titleId, componPos, bodyId, compAbs, newId: Integer;
  findB, replB, oldB, newB: TBytes;
  cnt, n: Integer;
  chains: TStringList;
  writes: TSMFileWrites;
  elBody, elTitle: Boolean;
  hit: TSMReplaceHit;
  bodyForHtml: string;
  htmlPath: string;

  procedure AddWrite(const APath: string; const AData: TBytes);
  var
    k: Integer;
  begin
    k := Length(writes);
    SetLength(writes, k + 1);
    writes[k].Path := APath;
    writes[k].Data := AData;
  end;

begin
  Result := False;
  SetLength(AHits, 0);
  AErr := '';
  base := IncludeTrailingPathDelimiter(ARoot);
  pInfo := base + 'info' + PathDelim + 'ElementInfo.dat';
  pCompon := base + 'info' + PathDelim + 'compon.dat';
  pRtx := base + 'registry' + PathDelim + 'Text.rtx';
  pMem := base + 'registry' + PathDelim + 'Text.mem';
  pLst := base + 'registry' + PathDelim + 'Text.lst';
  pPtr := base + 'registry' + PathDelim + 'Text.ptr';
  pElements := base + 'elements' + PathDelim;

  if Trim(AFind) = '' then
  begin
    AErr := 'find text is empty';
    Exit;
  end;
  findB := StrToBytes(AFind);
  replB := StrToBytes(AReplace);
  for i := 0 to High(findB) do
    if findB[i] = 0 then
    begin
      AErr := 'find text must not contain #0';
      Exit;
    end;
  for i := 0 to High(replB) do
    if replB[i] = 0 then
    begin
      AErr := 'replace text must not contain #0';
      Exit;
    end;

  Info := LoadFileBytes(pInfo, ok);
  if not ok then
  begin
    AErr := 'cannot read info\ElementInfo.dat';
    Exit;
  end;
  Compon := LoadFileBytes(pCompon, ok);
  if not ok then
  begin
    AErr := 'cannot read info\compon.dat';
    Exit;
  end;
  Rtx := LoadFileBytes(pRtx, ok);
  if not ok then
  begin
    AErr := 'cannot read registry\Text.rtx';
    Exit;
  end;
  Mem := LoadFileBytes(pMem, ok);
  if not ok then
  begin
    AErr := 'cannot read registry\Text.mem';
    Exit;
  end;
  Lst := LoadFileBytes(pLst, ok);
  if not ok then
  begin
    AErr := 'cannot read registry\Text.lst';
    Exit;
  end;
  Ptr := LoadFileBytes(pPtr, ok);
  if not ok then
  begin
    AErr := 'cannot read registry\Text.ptr';
    Exit;
  end;

  if (Length(Info) mod TSM_ELEM_SIZE) <> 0 then
  begin
    AErr := 'ElementInfo.dat is not a whole number of 118-byte records';
    Exit;
  end;
  rows := Length(Info) div TSM_ELEM_SIZE;

  SetLength(writes, 0);
  n := 0;
  for slot := 1 to rows do
  begin
    if (AOnlySlot > 0) and (slot <> AOnlySlot) then
      Continue;
    titleId := GetI32(Info, (slot - 1) * TSM_ELEM_SIZE + TSM_EI_TITLE_ID);
    if titleId = TSM_FREE_TITLE_ID then
      Continue;                                    { 空槽 / 已删除 }
    componPos := GetI32(Info, (slot - 1) * TSM_ELEM_SIZE + TSM_EI_COMPON_POS);

    hit.Slot := slot;
    hit.InTitle := False;
    hit.InBody := False;
    hit.Count := 0;
    hit.NewTitleId := 0;
    hit.NewBodyId := 0;
    elBody := False;
    elTitle := False;

    { ---- 正文：组件 registryId -> 新记录 ---- }
    if AOpts.InBodies and (componPos >= 0) then
    begin
      bodyId := 0;
      compAbs := -1;
      if FindFirstHtmlEx(Compon, componPos, bodyId, compAbs) and (bodyId >= 1) then
      begin
        oldB := MemberTextById(Mem, Rtx, bodyId);
        if Length(oldB) > 0 then
        begin
          newB := ReplaceAllBytes(oldB, findB, replB, AOpts.CaseSensitive,
            AOpts.WholeWord, cnt);
          if cnt > 0 then
          begin
            try
              newId := AddTextLinked(Rtx, Mem, Lst, Ptr, newB, slot);
            except
              on E: Exception do
              begin
                AErr := 'registry write failed on slot ' + IntToStr(slot) + ': ' + E.Message;
                Exit;
              end;
            end;
            if (compAbs < 0) or (compAbs + CO_REGISTRY_ID + 4 > Length(Compon)) then
            begin
              AErr := 'component of slot ' + IntToStr(slot) + ' lies outside compon.dat';
              Exit;
            end;
            PutI32(Compon, compAbs + CO_REGISTRY_ID, newId);
            hit.NewBodyId := newId;
            hit.Count := hit.Count + cnt;
            elBody := True;
            { elements\<slot>.HTM 跟着改（原版 Extract 也同步这个文件） }
            if AOpts.WriteElementHtml then
            begin
              htmlPath := pElements + IntToStr(slot) + '.HTM';
              if FileExists(htmlPath) then
              begin
                bodyForHtml := BytesToStr(newB);
                AddWrite(htmlPath, StrToBytes(BodyToElementHtml(bodyForHtml)));
              end;
            end;
          end;
        end;
      end;
    end;

    { ---- 标题：元素记录 +2 -> 新记录 ---- }
    if AOpts.InTitles and (titleId > 0) then
    begin
      oldB := MemberTextById(Mem, Rtx, titleId);
      if Length(oldB) > 0 then
      begin
        newB := ReplaceAllBytes(oldB, findB, replB, AOpts.CaseSensitive,
          AOpts.WholeWord, cnt);
        if cnt > 0 then
        begin
          try
            newId := AddTextLinked(Rtx, Mem, Lst, Ptr, newB, slot);
          except
            on E: Exception do
            begin
              AErr := 'registry write failed on slot ' + IntToStr(slot) + ': ' + E.Message;
              Exit;
            end;
          end;
          PutI32(Info, (slot - 1) * TSM_ELEM_SIZE + TSM_EI_TITLE_ID, newId);
          hit.NewTitleId := newId;
          hit.Count := hit.Count + cnt;
          elTitle := True;
        end;
      end;
    end;

    if elBody or elTitle then
    begin
      hit.InBody := elBody;
      hit.InTitle := elTitle;
      SetLength(AHits, n + 1);
      AHits[n] := hit;
      Inc(n);
    end;
  end;

  if n = 0 then
  begin
    AErr := 'nothing to replace';
    SetLength(AHits, 0);
    Exit;
  end;

  { ---- 落盘前自检：引用链必须仍然自洽 ---- }
  chains := VerifyChains(Mem, Lst);
  try
    if chains.Count > 0 then
    begin
      AErr := 'registry chain self-check failed: ' + chains.Text;
      Exit;
    end;
  finally
    chains.Free;
  end;

  AddWrite(pCompon, Compon);
  AddWrite(pRtx, Rtx);
  AddWrite(pMem, Mem);
  AddWrite(pLst, Lst);
  AddWrite(pPtr, Ptr);
  if AOpts.InTitles then
    AddWrite(pInfo, Info);

  if not CommitFiles(writes, AErr) then
  begin
    AErr := 'commit failed: ' + AErr;
    Exit;
  end;
  Result := True;
end;

{ ------------------------------------------------------------------ 数据 }

procedure TMyReplaceDlg.FreeData;
begin
  FreeAndNil(FCollection);
  SetLength(FElems, 0);
  SetLength(FOrder, 0);
  SetLength(FCompon, 0);
  SetLength(FTexts, 0);
  FMatchSlot := 0;
  FMatchWhere := '';
  FNextSearch := 0;
end;

function IsCollectionRoot(const ARoot: string): Boolean;
begin
  Result := (Trim(ARoot) <> '') and DirectoryExists(IncludeTrailingPathDelimiter(ARoot) + 'info');
end;

function TMyReplaceDlg.ResolveRoot: string;
var
  ini: TIniFile;
  s, nm: string;
begin
  Result := CollectionRootFor(Self);
  if IsCollectionRoot(Result) then
    Exit;
  Result := '';
  s := ExtractFilePath(ParamStr(0)) + 'sm19contents.ini';
  if FileExists(s) then
  begin
    ini := TIniFile.Create(s);
    try
      s := ini.ReadString('Contents', 'Root', '');
    finally
      ini.Free;
    end;
    if IsCollectionRoot(s) then
      Exit(s);
  end;
  if ElWind <> nil then
  begin
    nm := ElWind.Caption;
    if Pos(' - ', nm) > 0 then
    begin
      nm := Copy(nm, Pos(' - ', nm) + 3, MaxInt);
      if Pos(' - ', nm) > 0 then
        nm := Copy(nm, 1, Pos(' - ', nm) - 1);
      nm := Trim(nm);
      if nm <> '' then
      begin
        if IsCollectionRoot('C:\supermemo\systems\' + nm) then
          Exit('C:\supermemo\systems\' + nm);
        if IsCollectionRoot('F:\SMCollections\' + nm) then
          Exit('F:\SMCollections\' + nm);
      end;
    end;
  end;
end;

procedure TMyReplaceDlg.OpenCollection(const ARoot: string);
begin
  LoadCollectionRoot(ARoot);
end;

procedure TMyReplaceDlg.LoadCollectionRoot(const ARoot: string);
var
  c: TSMCollection;
begin
  FreeData;
  if Trim(ARoot) = '' then
    Exit;
  c := TSMCollection.Create(ARoot);
  try
    c.Load;
    FCollection := c;
    FElems := c.Elements;
    FOrder := FlattenTree(c.Contents);
    FCompon := c.ComponData;
  except
    on E: Exception do
    begin
      c.Free;
      FCollection := nil;
      SetStatus('cannot read collection: ' + E.Message);
      Exit;
    end;
  end;
  LoadPool;
end;

procedure TMyReplaceDlg.LoadPool;
var
  recs: TSMTextRecords;
  i, n: Integer;
begin
  SetLength(FTexts, 0);
  if FCollection = nil then
    Exit;
  recs := FCollection.TextPool('Text');
  n := 0;
  for i := 0 to High(recs) do
    if recs[i].A > n then
      n := recs[i].A;
  SetLength(FTexts, n + 2);
  for i := 0 to High(recs) do
    if (recs[i].A >= 0) and (recs[i].A < Length(FTexts)) then
      FTexts[recs[i].A] := recs[i].Text;
end;

function TMyReplaceDlg.TextOf(const AMember: Integer): string;
begin
  if (AMember >= 0) and (AMember < Length(FTexts)) then
    Result := FTexts[AMember]
  else
    Result := '';
end;

function TMyReplaceDlg.BodyRecordOf(const ASlot: Integer): Integer;
var
  rid: Integer;
begin
  Result := 0;
  if (ASlot < 1) or (ASlot > Length(FElems)) then
    Exit;
  if FElems[ASlot - 1].ComponPos < 0 then
    Exit;
  rid := FirstHtmlRegistryId(FCompon, FElems[ASlot - 1].ComponPos);
  if rid > 0 then
    Result := rid;
end;

function TMyReplaceDlg.Options: TSMReplaceOptions;
begin
  Result.CaseSensitive := FMatchingCase.Checked;
  Result.WholeWord := FMatchingWords.Checked;
  Result.InTitles := FInTitles.Checked;
  Result.InBodies := FInBodies.Checked;
  Result.WriteElementHtml := True;
end;

{ ------------------------------------------------------------------ UI }

procedure TMyReplaceDlg.BuildRuntimeUi;
begin
  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Name := 'StatusLine';
  FStatus.Left := 8;
  FStatus.Top := 78;
  FStatus.Width := 700;
  FStatus.Height := 16;
  FStatus.Caption := 'Ready.';

  FMatchingCase := TCheckBox.Create(Self);
  FMatchingCase.Parent := Self;
  FMatchingCase.Name := 'MatchCaseBox';
  FMatchingCase.Left := 8;
  FMatchingCase.Top := 100;
  FMatchingCase.Width := 120;
  FMatchingCase.Caption := 'Match case';
  FMatchingCase.Checked := False;

  FMatchingWords := TCheckBox.Create(Self);
  FMatchingWords.Parent := Self;
  FMatchingWords.Name := 'MatchWordBox';
  FMatchingWords.Left := 140;
  FMatchingWords.Top := 100;
  FMatchingWords.Width := 150;
  FMatchingWords.Caption := 'Whole words';
  FMatchingWords.Checked := False;

  FInTitles := TCheckBox.Create(Self);
  FInTitles.Parent := Self;
  FInTitles.Name := 'InTitlesBox';
  FInTitles.Left := 300;
  FInTitles.Top := 100;
  FInTitles.Width := 150;
  FInTitles.Caption := 'Titles (new id)';
  FInTitles.Checked := False;

  FInBodies := TCheckBox.Create(Self);
  FInBodies.Parent := Self;
  FInBodies.Name := 'InBodiesBox';
  FInBodies.Left := 460;
  FInBodies.Top := 100;
  FInBodies.Width := 150;
  FInBodies.Caption := 'Bodies';
  FInBodies.Checked := True;

  FLogView := TMemo.Create(Self);
  FLogView.Parent := Self;
  FLogView.Name := 'LogView';
  FLogView.Left := 8;
  FLogView.Top := 252;
  FLogView.Width := 704;
  FLogView.Height := 110;
  FLogView.ScrollBars := ssAutoVertical;
  FLogView.WordWrap := False;
  FLogView.ReadOnly := True;

  { 尺寸放在最后设：运行期控件建完之后再定客户区，宽度才不会被
    「控件超出客户区」的那套自动调整改大。 }
  AutoScroll := False;
  ClientWidth := 720;
  ClientHeight := 372;
end;

procedure TMyReplaceDlg.Log(const S: string);
begin
  if FLogView = nil then
    Exit;
  FLogView.Lines.Add(S);
  if FLogView.Lines.Count > 400 then
    FLogView.Lines.Delete(0);
end;

procedure TMyReplaceDlg.SetStatus(const S: string);
begin
  if FStatus <> nil then
    FStatus.Caption := S;
end;

function TMyReplaceDlg.StatusText: string;
begin
  if FStatus = nil then
    Result := ''
  else
    Result := FStatus.Caption;
end;

function TMyReplaceDlg.LogText: string;
begin
  if FLogView = nil then
    Result := ''
  else
    Result := FLogView.Lines.Text;
end;

procedure TMyReplaceDlg.SetQuery(const AFind, AReplace: string);
begin
  FindEdit.Text := AFind;
  ReplaceEdit.Text := AReplace;
end;

procedure TMyReplaceDlg.JumpToSlot(const ASlot: Integer);
var
  needLoad: Boolean;
begin
  if ElWind = nil then
    Exit;
  needLoad := True;
  if FCollection <> nil then
    if Pos(FCollection.Name, ElWind.Caption) > 0 then
      needLoad := False;
  try
    if needLoad and (FCollection <> nil) then
      ElWind.LoadCollection(FCollection.Root);
    ElWind.ShowElement(ASlot);
    ElWind.Show;
    ElWind.BringToFront;
  except
    on E: Exception do
      SetStatus('cannot show slot ' + IntToStr(ASlot) + ': ' + E.Message);
  end;
end;

{ ------------------------------------------------------------------ 查找 }

function TMyReplaceDlg.FindNextMatch: Boolean;
var
  findB: TBytes;
  opts: TSMReplaceOptions;
  i, slot, k, start, n: Integer;
  bodyId, titleId, cnt: Integer;
  raw: TBytes;
  where_: string;
  hay: string;
begin
  Result := False;
  FMatchSlot := 0;
  FMatchWhere := '';
  if FCollection = nil then
  begin
    SetStatus('No collection open.');
    Exit;
  end;
  if Trim(FindEdit.Text) = '' then
  begin
    SetStatus('Find what: is empty.');
    Exit;
  end;
  opts := Options;
  findB := StrToBytes(FindEdit.Text);

  n := Length(FOrder);
  if n = 0 then
    Exit;
  start := FNextSearch;
  if (start < 0) or (start >= n) then
    start := 0;
  for k := 0 to n - 1 do
  begin
    i := (start + k) mod n;
    slot := FOrder[i];
    if (slot < 1) or (slot > Length(FElems)) then
      Continue;
    if FElems[slot - 1].TitleId = TSM_FREE_TITLE_ID then
      Continue;
    where_ := '';
    cnt := 0;
    titleId := FElems[slot - 1].TitleId;
    if titleId > 0 then
    begin
      raw := StrToBytes(TextOf(titleId));
      cnt := CountOccurrences(raw, findB, opts.CaseSensitive, opts.WholeWord);
      if cnt > 0 then
        where_ := 'title';
    end;
    bodyId := BodyRecordOf(slot);
    if bodyId > 0 then
    begin
      hay := StripTags(TextOf(bodyId));
      raw := StrToBytes(hay);
      if CountOccurrences(raw, findB, opts.CaseSensitive, opts.WholeWord) > 0 then
      begin
        if where_ = '' then
          where_ := 'body'
        else
          where_ := 'title+body';
      end;
    end;
    if where_ <> '' then
    begin
      FMatchSlot := slot;
      FMatchWhere := where_;
      FNextSearch := (i + 1) mod n;
      Result := True;
      SetStatus(Format('found in slot %d (%s)', [slot, where_]));
      Log(Format('find: slot %d %s', [slot, where_]));
      JumpToSlot(slot);
      Exit;
    end;
  end;
  SetStatus('not found: ' + FindEdit.Text);
  Log('find: no match for "' + FindEdit.Text + '"');
end;

function TMyReplaceDlg.MatchSlot: Integer;
begin
  Result := FMatchSlot;
end;

function TMyReplaceDlg.MatchWhere: string;
begin
  Result := FMatchWhere;
end;

{ ------------------------------------------------------------------ 替换 }

function TMyReplaceDlg.ReplaceOne(const AAll: Boolean): Boolean;
var
  hits: TSMReplaceHits;
  err: string;
  i, total: Integer;
  root, scope: string;
begin
  Result := False;
  if FCollection = nil then
  begin
    SetStatus('No collection open.');
    Exit;
  end;
  if Trim(FindEdit.Text) = '' then
  begin
    SetStatus('Find what: is empty.');
    Exit;
  end;
  root := FCollection.Root;
  if AAll then
  begin
    if not FindNextMatch then
      { 没有命中就别改盘上的东西：先查一遍 }
      Exit;
  end
  else if FMatchSlot <= 0 then
  begin
    if not FindNextMatch then
      Exit;
  end;

  if AAll then
    scope := 'all elements'
  else
    scope := 'slot ' + IntToStr(FMatchSlot);

  if not ReplaceInCollection(root, FindEdit.Text, ReplaceEdit.Text, Options,
    IfThen(AAll, 0, FMatchSlot), hits, err) then
  begin
    SetStatus('replace failed: ' + err);
    Log('replace failed (' + scope + '): ' + err);
    Exit;
  end;

  total := 0;
  for i := 0 to High(hits) do
  begin
    total := total + hits[i].Count;
    Log(Format('replace: slot %d  %d hit(s)  title=%s body=%s  newBody=%d newTitle=%d',
      [hits[i].Slot, hits[i].Count, BoolToStr(hits[i].InTitle, 'yes', 'no'),
       BoolToStr(hits[i].InBody, 'yes', 'no'), hits[i].NewBodyId, hits[i].NewTitleId]));
  end;
  SetStatus(Format('replaced %d occurrence(s) in %d element(s) [%s]',
    [total, Length(hits), scope]));

  { 磁盘变了：重新读一遍，界面数据保持同步 }
  LoadCollectionRoot(root);
  if Length(hits) > 0 then
    JumpToSlot(hits[0].Slot);
  FMatchSlot := 0;
  FMatchWhere := '';
  Result := True;
end;

function TMyReplaceDlg.ReplaceOneElement: Boolean;
begin
  Result := ReplaceOne(False);
end;

function TMyReplaceDlg.ReplaceEverywhere: Boolean;
begin
  Result := ReplaceOne(True);
end;

{ ------------------------------------------------------------------ 事件 }

procedure TMyReplaceDlg.FormCreate(Sender: TObject);
var
  root: string;
begin
  BuildRuntimeUi;
  root := ResolveRoot;
  if IsCollectionRoot(root) then
  begin
    LoadCollectionRoot(root);
    if FCollection <> nil then
      SetStatus(Format('%s: %d element(s) in tree.', [FCollection.Name, Length(FOrder)]));
  end
  else
    SetStatus('No collection open: open one from Contents / --open.');
end;

procedure TMyReplaceDlg.FormShow(Sender: TObject);
begin
  { 这张表的 .lfm 里有 akRight 锚点的控件：流式化后 ClientWidth 报 720，可真实
    窗口宽 1120（锚点重算把 Width 撑大了 400 像素）。句柄建出来以后再把客户区
    压回设计尺寸，否则右边的按钮会离输入框老远。 }
  if ClientWidth > 760 then
    ClientWidth := 720;
  if ClientHeight > 420 then
    ClientHeight := 372;
  if FindEdit.CanFocus then
    FindEdit.SetFocus;
end;

procedure TMyReplaceDlg.FormClose(Sender: TObject; var AAction: TCloseAction);
begin
  FMatchSlot := 0;
end;

procedure TMyReplaceDlg.FindBtnClick(Sender: TObject);
begin
  FindNextMatch;
end;

procedure TMyReplaceDlg.ReplaceBtnClick(Sender: TObject);
begin
  if FMatchSlot <= 0 then
    if not FindNextMatch then
      Exit;
  ReplaceOne(False);
end;

procedure TMyReplaceDlg.ReplaceAllBtnClick(Sender: TObject);
begin
  ReplaceOne(True);
end;

procedure TMyReplaceDlg.CancelClick(Sender: TObject);
begin
  Close;
end;

procedure TMyReplaceDlg.MIEscapeClick(Sender: TObject);
begin
  Close;
end;

initialization
  if GetClass('TMyReplaceDlg') = nil then
    RegisterClass(TMyReplaceDlg);

end.
