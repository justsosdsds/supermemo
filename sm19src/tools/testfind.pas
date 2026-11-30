program testfind;

{ 查找 / 替换 / 统计三个窗口的自测宿主（独立于 sm19.lpr，不改 units/ 以外任何文件）。

  用法：
    testfind.exe --test --collection=ROOT [--work=DIR] [--log=FILE]
        跑全部功能自测（查找命中断言、替换的共享记录保护、VerifyChains、
        统计转储）。退出码 0 = 全过。

    testfind.exe --shot=find|replace|stats --collection=ROOT [--dump=FILE]
        把对应窗口显示出来（填好真实数据）保持运行，供 PowerShell 抓窗口截图。

    testfind.exe --dumpstats=FILE --collection=ROOT
        只跑统计并把三页完整转储写到文件（给 Python 独立解码对照）。

  自测用的集合一律是 C:\supermemo\systems\EXTEST 的副本（--collection 指向它），
  原始集合与正在运行的 sm19 一概不碰。 }

{$mode objfpc}{$H+}

uses
  Interfaces, Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  Grids, LCLType, FileUtil,
  smcollection, smcompon, smnav, smsched, smnumcodec, smextract, smtextreg,
  smsettings, uAboutBox, uMyFindDlg, uMyReplaceDlg, uStats;

var
  Log: TStringList;
  Pass: Integer = 0;
  Fail: Integer = 0;

procedure L(const S: string);
begin
  Log.Add(S);
  WriteLn(S);
end;

procedure Check(const AName: string; const AOk: Boolean; const ADetail: string);
begin
  if AOk then
  begin
    Inc(Pass);
    L(Format('PASS  %s  %s', [AName, ADetail]));
  end
  else
  begin
    Inc(Fail);
    L(Format('FAIL  %s  %s', [AName, ADetail]));
  end;
end;

procedure Section(const S: string);
begin
  L('');
  L('== ' + S + ' ==');
end;

procedure AppException(Sender: TObject; E: Exception);
begin
  L('APPLICATION EXCEPTION: ' + E.ClassName + ': ' + E.Message);
end;

type
  TExcSink = class
    procedure OnExc(Sender: TObject; E: Exception);
  end;

procedure TExcSink.OnExc(Sender: TObject; E: Exception);
begin
  L('APPLICATION EXCEPTION: ' + E.ClassName + ': ' + E.Message);
end;

function CmdOpt(const AName, ADefault: string): string;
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

function FileToBytes(const APath: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(APath) then
    Exit;
  fs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

function BytesToText(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function TextToBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

{ ---- 直接读磁盘的小工具：验证「别人看到的」而不是缓存 ---- }

function MemberTextOnDisk(const ARoot: string; const AMember: Integer): string;
var
  mem, rtx: TBytes;
begin
  Result := '';
  mem := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.mem');
  rtx := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.rtx');
  Result := BytesToText(MemberTextById(mem, rtx, AMember));
end;

function ElementTitleIdOnDisk(const ARoot: string; const ASlot: Integer): Integer;
var
  info: TBytes;
  off: Integer;
begin
  Result := -1;
  info := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'ElementInfo.dat');
  off := (ASlot - 1) * 118 + 2;
  if off + 4 <= Length(info) then
    Move(info[off], Result, 4);
end;

function BodyMemberOfSlot(const ARoot: string; const ASlot: Integer): Integer;
var
  c: TSMCollection;
  els: TSMElements;
  comp: TBytes;
  rid: LongInt;
begin
  Result := 0;
  c := TSMCollection.Create(ARoot);
  try
    els := c.Elements;
    comp := c.ComponData;
    if (ASlot < 1) or (ASlot > Length(els)) then
      Exit;
    rid := FirstHtmlRegistryId(comp, els[ASlot - 1].ComponPos);
    if rid > 0 then
      Result := rid;
  finally
    c.Free;
  end;
end;

function BodyOfSlot(const ARoot: string; const ASlot: Integer): string;
{ 注意：不能用 TSMCollection.ElementBodyBySlot —— ElementBody 是先按 titleTextId
  找元素再取组件的，而 EXTEST 里 slot3 / slot9 共用同一个 titleTextId，于是
  ElementBodyBySlot(9) 会返回 slot3 的正文。这里按「槽位 -> componPos -> 第一个
  HTML 组件的 registryId -> 文本成员」逐级定位，才是每个槽位自己的正文。 }
var
  mem, rtx, comp: TBytes;
  els: TSMElements;
  c: TSMCollection;
  rid: LongInt;
begin
  Result := '';
  c := TSMCollection.Create(ARoot);
  try
    els := c.Elements;
    comp := c.ComponData;
    if (ASlot < 1) or (ASlot > Length(els)) then
      Exit;
    rid := FirstHtmlRegistryId(comp, els[ASlot - 1].ComponPos);
    if rid <= 0 then
      Exit;
    mem := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.mem');
    rtx := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.rtx');
    Result := BytesToText(MemberTextById(mem, rtx, rid));
  finally
    c.Free;
  end;
end;

{ 成员 AMember 的 useCount 与引用链（验证「旧记录没被改动」） }
procedure MemberChainInfo(const ARoot: string; const AMember: Integer;
  out AUseCount, AChainLen: Integer; out AChain: string);
var
  mem, lst: TBytes;
  recs: TSMTextMem;
  chain: TSMIntArray;
begin
  AUseCount := -1;
  AChainLen := -1;
  AChain := '';
  mem := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.mem');
  lst := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.lst');
  recs := ParseMem(mem);
  if (AMember < 1) or (AMember > Length(recs)) then
    Exit;
  AUseCount := recs[AMember - 1].UseCount;
  chain := ChainSlots(lst, recs[AMember - 1].LstRelated);
  AChainLen := Length(chain);
  AChain := ChainToString(chain);
end;

function TitleOfSlot(const ARoot: string; const ASlot: Integer): string;
var
  c: TSMCollection;
  id: Integer;
begin
  Result := '';
  id := ElementTitleIdOnDisk(ARoot, ASlot);
  if id < 0 then
    Exit;
  c := TSMCollection.Create(ARoot);
  try
    Result := c.ElementText(id);
  finally
    c.Free;
  end;
end;

function ChainsOk(const ARoot: string; out AReport: string): Boolean;
var
  mem, lst: TBytes;
  list: TStringList;
begin
  mem := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.mem');
  lst := FileToBytes(IncludeTrailingPathDelimiter(ARoot) + 'registry' + PathDelim + 'Text.lst');
  list := VerifyChains(mem, lst);
  try
    Result := list.Count = 0;
    AReport := Trim(list.Text);
    if AReport = '' then
      AReport := Format('chains consistent (%d members)',
        [Length(mem) div SM_TEXT_MEMREC]);
  finally
    list.Free;
  end;
end;

{ ---- 副本管理 ---- }

procedure CopyCollection(const ASrc, ADst: string);
var
  srcName, dstName: string;
begin
  if DirectoryExists(ADst) then
    DeleteDirectory(ADst, False);
  ForceDirectories(ExtractFileDir(ADst));
  if not CopyDirTree(ASrc, ADst) then
    L('WARNING: copy failed ' + ASrc + ' -> ' + ADst);
  srcName := ExtractFileName(ExcludeTrailingPathDelimiter(ASrc));
  dstName := ExtractFileName(ExcludeTrailingPathDelimiter(ADst));
  if FileExists(ExtractFileDir(ExcludeTrailingPathDelimiter(ASrc)) + PathDelim + srcName + '.Kno') then
    CopyFile(ExtractFileDir(ExcludeTrailingPathDelimiter(ASrc)) + PathDelim + srcName + '.Kno',
      ExtractFileDir(ExcludeTrailingPathDelimiter(ADst)) + PathDelim + dstName + '.Kno');
end;

{ ---- 查找 ---- }

procedure TestFind(const ARoot: string; AF: TMyFindDlg);
var
  i, n: Integer;
  slots: string;
  hit: TSMFindHit;

  function SlotList: string;
  var
    k: Integer;
  begin
    Result := '';
    for k := 0 to AF.HitCount - 1 do
    begin
      if k > 0 then
        Result := Result + ',';
      Result := Result + IntToStr(AF.HitAt(k).Slot);
    end;
  end;

  function HasSlot(const S: Integer): Boolean;
  var
    k: Integer;
  begin
    Result := False;
    for k := 0 to AF.HitCount - 1 do
      if AF.HitAt(k).Slot = S then
        Exit(True);
  end;

begin
  Section('FIND: "BBB" in titles + bodies of ' + ARoot);
  AF.OpenCollection(ARoot);
  AF.FindText.Text := 'BBB';
  AF.MatchingCase.Checked := False;
  AF.MatchingWords.Checked := False;
  n := AF.Search;
  slots := SlotList;
  L(Format('hits=%d slots=[%s]', [n, slots]));
  for i := 0 to AF.HitCount - 1 do
  begin
    hit := AF.HitAt(i);
    L(Format('  slot %2d  tree %2d  type %d  where=%-10s  snippet=%s',
      [hit.Slot, hit.TreeIndex, hit.Kind, hit.Where, hit.Snippet]));
  end;
  Check('find/BBB count', n >= 6,
    Format('%d hit(s); task expects the six slots 2/3/4/7/8/9 to be included', [n]));
  Check('find/BBB slot2', HasSlot(2), 'slot 2 in results');
  Check('find/BBB slot3', HasSlot(3), 'slot 3 in results');
  Check('find/BBB slot4', HasSlot(4), 'slot 4 in results');
  Check('find/BBB slot7', HasSlot(7), 'slot 7 in results');
  Check('find/BBB slot8', HasSlot(8), 'slot 8 in results');
  Check('find/BBB slot9', HasSlot(9), 'slot 9 in results');
  Check('find/BBB no slot6', not HasSlot(6),
    'slot 6 body has no BBB (AAA + CCC only)');
  Check('find/snippet non-empty', (n = 0) or (AF.HitAt(0).Snippet <> ''),
    'first snippet = ' + AF.HitAt(0).Snippet);

  Section('FIND: scope switches');
  AF.SetScope(True, False);
  n := AF.Search;
  L(Format('titles only: %d hit(s) [%s]', [n, SlotList]));
  Check('find/titles-only', (n > 0) and (Pos('title', AF.HitAt(0).Where) > 0),
    'where[0]=' + AF.HitAt(0).Where);
  AF.SetScope(False, True);
  n := AF.Search;
  L(Format('bodies only: %d hit(s) [%s]', [n, SlotList]));
  Check('find/bodies-only', n > 0, Format('%d hit(s)', [n]));
  AF.SetScope(False, False);

  Section('FIND: case / whole word');
  AF.MatchingCase.Checked := True;
  AF.FindText.Text := 'bbb';
  n := AF.Search;
  L(Format('case-sensitive "bbb": %d hit(s)', [n]));
  Check('find/case-sensitive-miss', n = 0, Format('%d hit(s) for lowercase bbb', [n]));
  AF.MatchingCase.Checked := False;
  n := AF.Search;
  Check('find/case-insensitive-hit', n >= 6, Format('%d hit(s) for bbb', [n]));

  AF.FindText.Text := 'BB';
  AF.MatchingWords.Checked := True;
  n := AF.Search;
  L(Format('whole word "BB": %d hit(s)', [n]));
  Check('find/whole-word-miss', n = 0, Format('%d hit(s) for whole word BB', [n]));
  AF.MatchingWords.Checked := False;
  n := AF.Search;
  Check('find/substring-hit', n > 0, Format('%d hit(s) for BB as substring', [n]));

  Section('FIND: AND / NOT lists');
  AF.FindText.Text := '';
  AF.MatchingWords.Checked := False;
  AF.MustFindList.Lines.Clear;
  AF.MustFindList.Lines.Add('AAA');
  AF.MustFindList.Lines.Add('CCC');
  AF.MustNotFindList.Lines.Clear;
  AF.MustNotFindList.Lines.Add('supermemo');
  n := AF.Search;
  L(Format('AND(AAA,CCC) NOT(supermemo): %d hit(s) [%s]', [n, SlotList]));
  Check('find/and-not', n > 0, Format('%d hit(s)', [n]));
  Check('find/and-not excludes slot7', not HasSlot(7),
    'slot 7 body contains "supermemo" so NOT hides it');
  AF.MustFindList.Lines.Clear;
  AF.MustNotFindList.Lines.Clear;

  Section('FIND: OR list');
  AF.MayFindList.Lines.Clear;
  AF.MayFindList.Lines.Add('zzz-no-such-text');
  AF.MayFindList.Lines.Add('BBB');
  n := AF.Search;
  L(Format('OR(zzz,BBB): %d hit(s) [%s]', [n, SlotList]));
  Check('find/or', n >= 6, Format('%d hit(s)', [n]));
  AF.MayFindList.Lines.Clear;
  AF.FindText.Text := 'BBB';
  AF.Search;
end;

{ ---- 替换 ---- }

procedure TestReplace(const ASrc, AWork: string);
var
  c1, c2, c3: string;
  before3, after3, after9, after2, after5: string;
  beforeRec3, afterRec3: string;
  rep: string;
  ok: Boolean;
  hits: TSMReplaceHits;
  err: string;
  opts: TSMReplaceOptions;
  titleIdBefore9, titleIdAfter9, titleIdBefore3, titleIdAfter3: Integer;
  bodyIdBefore3, bodyIdAfter3, bodyIdBefore9: Integer;
  useCount, chainLen, useCount2, chainLen2: Integer;
  chainText, chainText2: string;
  useBefore, chainLenBefore: Integer;
  chainBefore: string;
  body4Before, body8Before, body4After, body8After, html3: string;
  bodyIdBefore4, bodyIdBefore8: Integer;

  procedure DefaultOpts(out O: TSMReplaceOptions);
  begin
    O.CaseSensitive := False;
    O.WholeWord := False;
    O.InTitles := False;
    O.InBodies := True;
    O.WriteElementHtml := True;
  end;

begin
  Section('REPLACE: one element, shared text record must survive');
  c1 := IncludeTrailingPathDelimiter(AWork) + 'CNT_REPL_ONE';
  CopyCollection(ASrc, c1);
  beforeRec3 := MemberTextOnDisk(c1, 3);
  bodyIdBefore3 := BodyMemberOfSlot(c1, 3);
  bodyIdBefore9 := BodyMemberOfSlot(c1, 9);
  before3 := BodyOfSlot(c1, 3);
  after9 := BodyOfSlot(c1, 9);
  MemberChainInfo(c1, 3, useBefore, chainLenBefore, chainBefore);
  L(Format('before: slot3 body=%s', [StringReplace(before3, #13#10, '/', [rfReplaceAll])]));
  L(Format('before: slot3 bodyMember=%d  slot9 bodyMember=%d  member3 text=%s',
    [bodyIdBefore3, bodyIdBefore9, beforeRec3]));
  Check('replace/pre: slots 3 and 9 share the body record', bodyIdBefore3 = bodyIdBefore9,
    Format('both = %d', [bodyIdBefore3]));

  DefaultOpts(opts);
  ok := ReplaceInCollection(c1, 'second', 'SECOND', opts, 3, hits, err);
  Check('replace/one ok', ok, err);
  if ok then
    Check('replace/one hits', (Length(hits) = 1) and (hits[0].Slot = 3) and (hits[0].Count = 1),
      Format('%d element(s), first slot %d count %d', [Length(hits),
        hits[0].Slot, hits[0].Count]));

  after3 := BodyOfSlot(c1, 3);
  after9 := BodyOfSlot(c1, 9);
  afterRec3 := MemberTextOnDisk(c1, 3);
  bodyIdAfter3 := BodyMemberOfSlot(c1, 3);
  L(Format('after:  slot3 body=%s  (bodyMember=%d)', [after3, bodyIdAfter3]));
  L(Format('after:  slot9 body=%s  (bodyMember=%d)', [after9, BodyMemberOfSlot(c1, 9)]));
  L(Format('after:  member3 text=%s', [afterRec3]));
  Check('replace/one body changed', Pos('SECOND', after3) > 0, after3);
  Check('replace/one slot9 untouched', Pos('second', after9) > 0,
    'slot 9 still reads: ' + after9);
  Check('replace/one old record untouched', beforeRec3 = afterRec3,
    'member 3 = ' + afterRec3);
  Check('replace/one element points to a new record', bodyIdAfter3 <> bodyIdBefore3,
    Format('member %d -> %d', [bodyIdBefore3, bodyIdAfter3]));
  Check('replace/one new record text', MemberTextOnDisk(c1, bodyIdAfter3) = after3,
    'new member ' + IntToStr(bodyIdAfter3));

  { elements\<slot>.HTM 跟着改（原版 Extract 也维护这个文件） }
  html3 := ReadFileToString(IncludeTrailingPathDelimiter(c1) + 'elements' + PathDelim + '3.HTM');
  L('elements\3.HTM = ' + StringReplace(html3, #13#10, '/', [rfReplaceAll]));
  Check('replace/one html file updated', Pos('SECOND', html3) > 0,
    'elements\3.HTM contains SECOND');

  { 关键证据：旧成员 3 的 useCount / 引用链一个字节都没变 }
  L(Format('before: member3 useCount=%d chain=%s', [useBefore, chainBefore]));
  MemberChainInfo(c1, 3, useCount, chainLen, chainText);
  L(Format('after:  member3 useCount=%d chain=%s', [useCount, chainText]));
  Check('replace/one old record still shared',
    (useCount = useBefore) and (chainText = chainBefore),
    Format('useCount %d -> %d, chain %s -> %s',
      [useBefore, useCount, chainBefore, chainText]));
  ok := ChainsOk(c1, rep);
  Check('replace/one VerifyChains', ok, rep);

  Section('REPLACE: title replace also isolates the shared title record');
  c2 := IncludeTrailingPathDelimiter(AWork) + 'CNT_REPL_TITLE';
  CopyCollection(ASrc, c2);
  titleIdBefore3 := ElementTitleIdOnDisk(c2, 3);
  titleIdBefore9 := ElementTitleIdOnDisk(c2, 9);
  Check('replace/pre: slots 3 and 9 share the title', titleIdBefore3 = titleIdBefore9,
    Format('both = %d', [titleIdBefore3]));
  opts.InTitles := True;
  opts.InBodies := False;
  ok := ReplaceInCollection(c2, 'second', 'SECOND', opts, 3, hits, err);
  Check('replace/title ok', ok, err);
  titleIdAfter3 := ElementTitleIdOnDisk(c2, 3);
  titleIdAfter9 := ElementTitleIdOnDisk(c2, 9);
  L(Format('titles: slot3 "%s" (id %d -> %d)   slot9 "%s" (id %d)',
    [TitleOfSlot(c2, 3), titleIdBefore3, titleIdAfter3,
     TitleOfSlot(c2, 9), titleIdAfter9]));
  Check('replace/title changed', Pos('SECOND', TitleOfSlot(c2, 3)) > 0, TitleOfSlot(c2, 3));
  Check('replace/title slot9 untouched', Pos('second', TitleOfSlot(c2, 9)) > 0,
    TitleOfSlot(c2, 9));
  Check('replace/title id moved', titleIdAfter3 <> titleIdBefore3,
    Format('%d -> %d', [titleIdBefore3, titleIdAfter3]));
  ok := ChainsOk(c2, rep);
  Check('replace/title VerifyChains', ok, rep);

  Section('REPLACE ALL: every live element gets its own new record');
  c3 := IncludeTrailingPathDelimiter(AWork) + 'CNT_REPL_ALL';
  CopyCollection(ASrc, c3);
  bodyIdBefore4 := BodyMemberOfSlot(c3, 4);
  bodyIdBefore8 := BodyMemberOfSlot(c3, 8);
  body4Before := BodyOfSlot(c3, 4);
  body8Before := BodyOfSlot(c3, 8);
  DefaultOpts(opts);
  ok := ReplaceInCollection(c3, 'second', 'SECOND', opts, 0, hits, err);
  Check('replace/all ok', ok, err);
  L(Format('replace/all touched %d element(s)', [Length(hits)]));
  after2 := BodyOfSlot(c3, 2);
  after5 := BodyOfSlot(c3, 5);
  after9 := BodyOfSlot(c3, 9);
  Check('replace/all slot2', Pos('SECOND', after2) > 0, StringReplace(after2, #13#10, '/', [rfReplaceAll]));
  Check('replace/all slot5', Pos('SECOND', after5) > 0, StringReplace(after5, #13#10, '/', [rfReplaceAll]));
  Check('replace/all slot9', Pos('SECOND', after9) > 0, after9);
  { slot 4 / 8 的正文是 'AAA ... BBB [...] paragraph ...'（挖空版，没有 "second"），
    所以它们本来就不该被替换 —— 断言「没被动过」而不是「被改了」。 }
  body4After := BodyOfSlot(c3, 4);
  body8After := BodyOfSlot(c3, 8);
  L('slot4 body after = ' + StringReplace(body4After, #13#10, '/', [rfReplaceAll]));
  Check('replace/all slot4 untouched (no "second" in its body)',
    (Pos('SECOND', body4After) = 0) and (BodyMemberOfSlot(c3, 4) = bodyIdBefore4),
    Format('member %d body=%s', [BodyMemberOfSlot(c3, 4),
      StringReplace(body4After, #13#10, '/', [rfReplaceAll])]));
  Check('replace/all slot8 untouched (shares slot 4 body)',
    (Pos('SECOND', body8After) = 0) and (BodyMemberOfSlot(c3, 8) = bodyIdBefore8),
    Format('member %d', [BodyMemberOfSlot(c3, 8)]));
  ok := ChainsOk(c3, rep);
  Check('replace/all VerifyChains', ok, rep);
  L(Format('work copies: %s  %s  %s', [c1, c2, c3]));
end;

{ ---- 统计 ---- }

procedure TestStats(const ARoot: string; ADump: string);
var
  st: TStats;
  i: Integer;
  sum: TStatSummary;
  r: TStatRow;
begin
  Section('STATS: ' + ARoot);
  L('stats: creating the form...');
  st := TStats.Create(nil);
  try
    L('stats: form created, loading collection...');
    st.OpenCollection(ARoot);
    L('stats: collection loaded, filling page 1...');
    st.ShowPage(PAGE_ELEMENTS);
    L('--- elements page ---');
    L(st.GridDump);
    st.ShowPage(PAGE_SUMMARY);
    L('--- summary page ---');
    L(st.GridDump);
    st.ShowPage(PAGE_HISTORY);
    L('--- history page ---');
    L(st.GridDump);

    sum := st.Summary;
    Check('stats/live count', sum.Live > 0, Format('live=%d of %d slots', [sum.Live, sum.Slots]));
    Check('stats/history records', sum.HistoryRecords > 0,
      Format('%d record(s) x 39 bytes', [sum.HistoryRecords]));
    for i := 0 to st.RowCount - 1 do
    begin
      r := st.RowAt(i);
      if r.Title = '' then
        Continue;
      Check('stats/row ' + IntToStr(r.Slot) + ' has created date', r.Created > 0,
        Format('slot %d created=%.6f', [r.Slot, r.Created]));
      Break;
    end;
    if ADump <> '' then
    begin
      ForceDirectories(ExtractFileDir(ADump));
      with TStringList.Create do
      try
        Text := st.FullDump;
        SaveToFile(ADump);
      finally
        Free;
      end;
      L('stats dump written: ' + ADump);
    end;
  finally
    st.Free;
  end;
end;

{ ---- 主程序 ---- }

var
  mode, root, work, dump, logPath, shotName: string;
  findDlg: TMyFindDlg;
  replDlg: TMyReplaceDlg;
  statsDlg: TStats;
  sink: TExcSink;
  i: Integer;
begin
  Log := TStringList.Create;
  sink := TExcSink.Create;
  try
    mode := '';
    for i := 1 to ParamCount do
    begin
      if ParamStr(i) = '--test' then
        mode := 'test';
      if Copy(ParamStr(i), 1, 6) = '--shot' then
        mode := 'shot';
    end;
    root := CmdOpt('collection', 'C:\supermemo\systems\EXTEST');
    work := CmdOpt('work', ExtractFilePath(ExpandFileName(ParamStr(0))));
    dump := CmdOpt('dumpstats', '');
    logPath := CmdOpt('log', ExtractFilePath(ExpandFileName(ParamStr(0))) + 'testfind_out.txt');
    shotName := CmdOpt('shot', '');

    L('testfind: collection=' + root);
    L('testfind: work=' + work);

    Application.Initialize;
    Application.Title := 'sm19 find/replace/stats harness';
    { LCL 默认会把未处理异常弹成模态对话框（自动化里就变成「卡住」），
      这里换成写日志，测试就能看到真正的错误信息。 }
    Application.OnException := @sink.OnExc;
    { uStats.lfm 的 ToolBar1 引用 AboutBox.ImageList1：这个实例必须先存在 }
    AboutBox := TAboutBox.Create(Application);
    AboutBox.Hide;
    if AboutBox.Panel1 = nil then
      L('PROBE: AboutBox.Panel1 is nil -> .lfm resources are not streaming at all')
    else
      L('PROBE: AboutBox.Panel1 streamed OK (name=' + AboutBox.Panel1.Name + ')');

    if mode = 'shot' then
    begin
      if shotName = 'find' then
      begin
        try
          findDlg := TMyFindDlg.Create(Application);
          if findDlg.FindText = nil then
            L('WARNING: FindText control was not streamed from the .lfm')
          else
          begin
            findDlg.OpenCollection(root);
            findDlg.FindText.Text := 'BBB';
            findDlg.Search;
          end;
          findDlg.Show;
          findDlg.BringToFront;
          L('showing Find dialog');
        except
          on E: Exception do
            L('EXCEPTION in find shot: ' + E.ClassName + ': ' + E.Message);
        end;
      end
      else if shotName = 'replace' then
      begin
        try
          replDlg := TMyReplaceDlg.Create(Application);
          if replDlg.FindEdit = nil then
            L('WARNING: FindEdit control was not streamed from the .lfm')
          else
          begin
            replDlg.OpenCollection(root);
            replDlg.SetQuery('second', 'SECOND');
            replDlg.FindNextMatch;
          end;
          replDlg.Show;
          replDlg.BringToFront;
          L(Format('replace dialog client=%dx%d window=%dx%d',
            [replDlg.ClientWidth, replDlg.ClientHeight, replDlg.Width, replDlg.Height]));
          Application.ProcessMessages;
          L('showing Replace dialog');
        except
          on E: Exception do
            L('EXCEPTION in replace shot: ' + E.ClassName + ': ' + E.Message);
        end;
      end
      else if shotName = 'stats' then
      begin
        try
          statsDlg := TStats.Create(Application);
          statsDlg.OpenCollection(root);
          statsDlg.ShowPage(StrToIntDef(CmdOpt('page', '0'), 0));
          statsDlg.Position := poDesigned;
          statsDlg.Left := 40;
          statsDlg.Top := 40;
          statsDlg.Show;
          statsDlg.BringToFront;
          L('showing Statistics dialog');
        except
          on E: Exception do
            L('EXCEPTION in stats shot: ' + E.ClassName + ': ' + E.Message);
        end;
      end
      else
      begin
        L('unknown --shot value: ' + shotName);
        Halt(2);
      end;
      Application.Run;
      Halt(0);
    end;

    findDlg := TMyFindDlg.Create(Application);
    try
      TestFind(root, findDlg);
    finally
      findDlg.Free;
    end;
    TestReplace(root, work);
    TestStats(root, dump);

    Section('RESULT');
    L(Format('SELF-TEST: %d passed, %d failed', [Pass, Fail]));
    ForceDirectories(ExtractFileDir(logPath));
    Log.SaveToFile(logPath);
    if Fail > 0 then
      Halt(1);
  finally
    Log.Free;
  end;
end.
