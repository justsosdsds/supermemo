program clozeprep;
{ 端到端测试的两个小工具（Learn 表单用不到界面，但需要一张新卡来复习）：

  A) 造卡：把源集合整棵复制到目标目录，然后在 slot 2 的正文里把 'second'
     挖空，生成一个 Cloze Item（smcloze.ClozeElement），打印新卡槽位和
     造卡前/后的调度字段。

       clozeprep.exe --src=C:\supermemo\systems\EXTEST_base --dst=%TEMP%\...\copy

  B) 查字段：把某个槽位的 118 字节记录用 smsched.ReadSchedInfo 解出来，
     并给出 RepetitionHistory 里该元素的最后一次复习。

       clozeprep.exe --verify=<copy dir> --slot=3

  两件事都只碰副本。源集合只读。
}
{$mode objfpc}{$H+}

uses
  Interfaces, Classes, SysUtils, DateUtils,
  smcollection, smcloze, smsched, smfsrs;

var
  Log: TStringList;

procedure L(const S: string);
begin
  Log.Add(S);
  WriteLn(S);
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

procedure MakeDir(const Dir: string);
begin
  if Dir = '' then
    Exit;
  if DirectoryExists(Dir) then
    Exit;
  MakeDir(ExtractFileDir(ExcludeTrailingPathDelimiter(Dir)));
  if not CreateDir(Dir) then
    if not DirectoryExists(Dir) then
      raise Exception.Create('cannot create ' + Dir);
end;

procedure RemoveTree(const Dir: string);
var
  sr: TSearchRec;
  s: string;
begin
  if not DirectoryExists(Dir) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, sr) = 0 then
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      s := IncludeTrailingPathDelimiter(Dir) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        RemoveTree(s)
      else
        DeleteFile(s);
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  RemoveDir(Dir);
end;

function CopyFileTo(const Src, Dst: string): Boolean;
var
  fi, fo: TFileStream;
begin
  Result := False;
  fi := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
  try
    fo := TFileStream.Create(Dst, fmCreate);
    try
      fo.CopyFrom(fi, 0);
      Result := True;
    finally
      fo.Free;
    end;
  finally
    fi.Free;
  end;
end;

procedure CopyTree(const Src, Dst: string);
var
  sr: TSearchRec;
  s, d: string;
begin
  MakeDir(Dst);
  if FindFirst(IncludeTrailingPathDelimiter(Src) + '*', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Name = '.') or (sr.Name = '..') then
        Continue;
      s := IncludeTrailingPathDelimiter(Src) + sr.Name;
      d := IncludeTrailingPathDelimiter(Dst) + sr.Name;
      if (sr.Attr and faDirectory) <> 0 then
        CopyTree(s, d)
      else
      begin
        MakeDir(ExtractFileDir(d));
        if not CopyFileTo(s, d) then
          raise Exception.CreateFmt('copy failed: %s -> %s', [s, d]);
      end;
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function ReadAll(const FileName: string): TBytes;
var
  fs: TFileStream;
begin
  SetLength(Result, 0);
  if not FileExists(FileName) then
    Exit;
  fs := TFileStream.Create(FileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, fs.Size);
    if fs.Size > 0 then
      fs.ReadBuffer(Result[0], fs.Size);
  finally
    fs.Free;
  end;
end;

function LastRepOfElement(AColl: TSMCollection; AElementId: Integer): string;
var
  reps: TSMRepetitions;
  i: Integer;
  best: TDateTime;
  bestRep: Integer;
begin
  Result := 'none';
  best := 0;
  bestRep := 0;
  reps := AColl.RepetitionHistory;
  for i := 0 to High(reps) do
    if (reps[i].ElementId = AElementId) and (reps[i].When >= best) then
    begin
      best := reps[i].When;
      bestRep := reps[i].Rep;
    end;
  if best > 0 then
    Result := Format('%s (rep %d)',
      [FormatDateTime('yyyy-mm-dd hh:nn:ss', best), bestRep]);
end;

function LastRepDateOfElement(AColl: TSMCollection; AElementId: Integer): TDateTime;
var
  reps: TSMRepetitions;
  i: Integer;
begin
  Result := 0;
  reps := AColl.RepetitionHistory;
  for i := 0 to High(reps) do
    if (reps[i].ElementId = AElementId) and (reps[i].When > Result) then
      Result := reps[i].When;
end;

procedure DescribeSlot(AColl: TSMCollection; ASlot: Integer; const ATag: string);
var
  els: TSMElements;
  data: TBytes;
  rec: TBytes;
  info: TSMSchedInfo;
  last: TDateTime;
begin
  data := ReadAll(IncludeTrailingPathDelimiter(AColl.Root) + 'info' + PathDelim +
    'ElementInfo.dat');
  els := AColl.Elements;
  if (ASlot < 1) or (ASlot > Length(els)) then
  begin
    L(Format('%s slot %d: out of range (1..%d)', [ATag, ASlot, Length(els)]));
    Exit;
  end;
  rec := Copy(data, (ASlot - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  info := ReadSchedInfo(rec);
  L(Format('%s slot %d: elementType=%d titleId=%d componPos=%d', [ATag, ASlot,
    els[ASlot - 1].ElementType, els[ASlot - 1].TitleId, els[ASlot - 1].ComponPos]));
  L(Format('%s slot %d: reps=%d interval=%.6g AF=%.6g D=%.4f created=%s',
    [ATag, ASlot, info.Reps, info.Interval, info.AF, AFToDifficulty(info.AF),
     FormatDateTime('yyyy-mm-dd hh:nn:ss', info.Created)]));
  L(Format('%s slot %d: last rep = %s', [ATag, ASlot, LastRepOfElement(AColl, ASlot)]));
  last := LastRepDateOfElement(AColl, ASlot);
  if last > 0 then
    L(Format('%s slot %d: next = %s (last + interval %.4g d)', [ATag, ASlot,
      FormatDateTime('yyyy-mm-dd', last + info.Interval), info.Interval]))
  else
    L(Format('%s slot %d: next = now (no history)', [ATag, ASlot]));
end;

procedure DoPrep(const ASrc, ADst: string);
var
  coll: TSMCollection;
  sel: TSMClozeSelection;
  res: TSMClozeResult;
  before: Integer;
begin
  if not DirectoryExists(ASrc) then
  begin
    WriteLn('source not found: ', ASrc);
    Halt(2);
  end;
  if DirectoryExists(ADst) then
    RemoveTree(ADst);
  CopyTree(ASrc, ADst);
  L('copied ' + ASrc + ' -> ' + ADst);

  coll := TSMCollection.Create(ADst);
  try
    coll.Load;
    L(Format('elements=%d contents=%d', [Length(coll.Elements), Length(coll.Contents)]));

    sel.StartOffset := 25;      { slot 2 正文里 'second' 的码点区间 [25,31) }
    sel.EndOffset := 31;
    sel.Word := 'second';

    if not ClozeElement(coll, 2, sel, res) then
    begin
      L('ClozeElement FAILED: ' + res.Message);
      Halt(1);
    end;
    L(Format('ClozeElement ok: newSlot=%d titleId=%d Q=%d A=%d parentBody=%d componPos=%d',
      [res.NewSlot, res.TitleId, res.QuestionBodyId, res.AnswerBodyId,
       res.ParentBodyId, res.ComponPos]));
    L('  title   = ' + res.TitleText);
    L('  question= ' + res.QuestionText);
    L('  answer  = ' + res.AnswerText);

    { 新卡是 reps=0 的新 Item；Learn 表单用 IncludeNewItems=True 才会排到它 }
    DescribeSlot(coll, res.NewSlot, 'new card');
    L(Format('LEARN_SLOT=%d', [res.NewSlot]));
  finally
    coll.Free;
  end;
end;

procedure DoVerify(const ARoot: string; ASlot: Integer);
var
  coll: TSMCollection;
begin
  coll := TSMCollection.Create(ARoot);
  try
    coll.Load;
    DescribeSlot(coll, ASlot, 'verify');
  finally
    coll.Free;
  end;
end;

procedure DoSetInterval(const ARoot: string; ASlot: Integer; AInterval: Double);
var
  path: string;
  data, rec, newRec: TBytes;
  info: TSMSchedInfo;
  fs: TFileStream;
begin
  path := IncludeTrailingPathDelimiter(ARoot) + 'info' + PathDelim + 'ElementInfo.dat';
  data := ReadAll(path);
  if Length(data) = 0 then
  begin
    L('cannot read ' + path);
    Halt(1);
  end;
  rec := Copy(data, (ASlot - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  info := ReadSchedInfo(rec);
  L(Format('before: reps=%d interval=%.6g AF=%.6g', [info.Reps, info.Interval, info.AF]));
  info.Interval := AInterval;
  newRec := WriteSchedInfo(rec, info);
  Move(newRec[0], data[(ASlot - 1) * SM_ELEMENT_SIZE], SM_ELEMENT_SIZE);
  fs := TFileStream.Create(path, fmCreate);
  try
    fs.WriteBuffer(data[0], Length(data));
  finally
    fs.Free;
  end;
  data := ReadAll(path);
  rec := Copy(data, (ASlot - 1) * SM_ELEMENT_SIZE, SM_ELEMENT_SIZE);
  info := ReadSchedInfo(rec);
  L(Format('after : reps=%d interval=%.6g AF=%.6g', [info.Reps, info.Interval, info.AF]));
end;

var
  src, dst, verifyRoot: string;
  slot: Integer;
  iv: Double;
  setRoot: string;
begin
  Log := TStringList.Create;
  src := CmdOpt('src', 'C:\supermemo\systems\EXTEST_base');
  dst := CmdOpt('dst', '');
  verifyRoot := CmdOpt('verify', '');
  slot := StrToIntDef(CmdOpt('slot', '0'), 0);
  setRoot := CmdOpt('setinterval', '');
  iv := StrToFloatDef(CmdOpt('interval', '0'), 0);

  if setRoot <> '' then
    DoSetInterval(setRoot, slot, iv)
  else if verifyRoot <> '' then
    DoVerify(verifyRoot, slot)
  else
  begin
    if dst = '' then
      dst := IncludeTrailingPathDelimiter(GetTempDir) + 'smfsrs_learn_e2e\EXTEST_base_copy';
    DoPrep(src, dst);
  end;
  Log.Free;
end.
