program testregistry;
{ 模板注册表编辑器（uRegistryForm）接线的回归自测。

  只碰副本：源集合先整棵复制到 %TEMP%\smtestreg_<ts>\EXTEST，原始集合不动。

  覆盖两组（写完都用 ReadTemplates + ParseGroup 回读校验格式没坏）：
    A. D2 已实测的 smtemplate：ApplyTemplate / SaveAsTemplate。
    B. uRegistryForm 自带字节操作：OpRenameTemplate / OpCopyTemplate /
       OpDeleteTemplate / OpTemplateGeometry。

  编译（tools\build_testregistry.cmd，learnui 同款 fpc + LCL）：
    fpc.exe -Mobjfpc -Sh -O1 -vw -vn -Fu"..\\units" -Fu<lcl...> -FU<out> testregistry.pas
  运行：
    testregistry.exe [源集合]   默认 C:\\supermemo\\systems\\EXTEST（只读！）
}
{$mode objfpc}{$H+}

uses
  Interfaces, Classes, SysUtils, smcollection, smcompon, smtemplate, uRegistryForm;

const
  SRC_DEFAULT = 'C:\supermemo\systems\EXTEST';

var
  GPass, GFail: Integer;
  GLog: TStringList;

procedure Out(const S: string);
begin
  GLog.Add(S);
end;

procedure Check(const ACond: Boolean; const AWhat: string);
begin
  if ACond then
  begin
    Inc(GPass);
    Out('  PASS  ' + AWhat);
  end
  else
  begin
    Inc(GFail);
    Out('  FAIL  ' + AWhat);
  end;
end;

procedure Head(const S: string);
begin
  Out('');
  Out('== ' + S);
end;

function CopyOneFile(const AFrom, ATo: string): Boolean;
var
  src, dst: TFileStream;
begin
  Result := False;
  try
    src := TFileStream.Create(AFrom, fmOpenRead or fmShareDenyWrite);
    try
      dst := TFileStream.Create(ATo, fmCreate);
      try
        if src.Size > 0 then
          dst.CopyFrom(src, src.Size);
        Result := True;
      finally
        dst.Free;
      end;
    finally
      src.Free;
    end;
  except
    Result := False;
  end;
end;

{ 递归复制目录（源只读）。 }
procedure CopyTree(const AFrom, ATo: string);
var
  rec: TSearchRec;
  src, dst: string;
begin
  ForceDirectories(ATo);
  if FindFirst(IncludeTrailingPathDelimiter(AFrom) + '*', faAnyFile, rec) = 0 then
  try
    repeat
      if (rec.Name = '.') or (rec.Name = '..') then
        Continue;
      src := IncludeTrailingPathDelimiter(AFrom) + rec.Name;
      dst := IncludeTrailingPathDelimiter(ATo) + rec.Name;
      if (rec.Attr and faDirectory) <> 0 then
        CopyTree(src, dst)
      else if not CopyOneFile(src, dst) then
        Out('  WARN copy failed: ' + src);
    until FindNext(rec) <> 0;
  finally
    FindClose(rec);
  end;
end;

function CountNamed(const TS: TSMTemplates): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(TS) do
    if TS[i].Name <> '' then
      Inc(Result);
end;

function NameOf(const TS: TSMTemplates; Member: Integer): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to High(TS) do
    if TS[i].Member = Member then
    begin
      Result := TS[i].Name;
      Exit;
    end;
end;

{ 格式自检：ReadTemplates 非空、每个活模板组能 ParseGroup。 }
function FormatOk(const ARoot: string; out AWhy: string): Boolean;
var
  C: TSMCollection;
  ts: TSMTemplates;
  i, bad: Integer;
  comp: TBytes;
  g: TSMComponentGroup;
begin
  Result := False;
  AWhy := '';
  C := TSMCollection.Create(ARoot);
  try
    if not C.Load then
    begin
      AWhy := 'cannot load collection';
      Exit;
    end;
    ts := ReadTemplates(C);
    if Length(ts) = 0 then
    begin
      AWhy := 'ReadTemplates empty';
      Exit;
    end;
    comp := C.ComponData;
    bad := 0;
    for i := 0 to High(ts) do
      if (ts[i].Name <> '') and (ts[i].ComponPos >= 0) then
        if not ParseGroup(comp, ts[i].ComponPos, g) then
          Inc(bad);
    if bad > 0 then
    begin
      AWhy := Format('%d template groups fail ParseGroup', [bad]);
      Exit;
    end;
    Result := True;
  finally
    C.Free;
  end;
end;

{ 一次性读出模板（每次新建集合，避免 compon 缓存过期）。 }
function ReadNow(const ARoot: string): TSMTemplates;
var
  C: TSMCollection;
begin
  C := TSMCollection.Create(ARoot);
  try
    C.Load;
    Result := ReadTemplates(C);
  finally
    C.Free;
  end;
end;

var
  Src, Work, outTxt: string;
  C: TSMCollection;
  TS: TSMTemplates;
  msg, why: string;
  member, newMember, idx: Integer;
  fs: TFileStream;
  memLen: Integer;
begin
  GPass := 0;
  GFail := 0;
  GLog := TStringList.Create;
  try
    Src := ParamStr(1);
    if Src = '' then
      Src := SRC_DEFAULT;
    Work := IncludeTrailingPathDelimiter(GetTempDir) +
      'smtestreg_' + FormatDateTime('yyyymmddhhnnss', Now) + PathDelim + 'EXTEST';
    Out('source (read only): ' + Src);
    Out('work copy         : ' + Work);
    CopyTree(Src, Work);

    Head('A. smtemplate 应用/另存（D2 已实测）');
    C := TSMCollection.Create(Work);
    try
      Check(C.Load, 'collection loads');
      TS := ReadTemplates(C);
      Check(Length(TS) = 17, Format('ReadTemplates = 17 (got %d)', [Length(TS)]));
      Check(CountNamed(TS) = 17, Format('17 named templates (got %d)', [CountNamed(TS)]));

      idx := 10;  { member 11 "Article" }
      Check(ApplyTemplate(C, 2, idx, msg), 'ApplyTemplate(element 2, "Article"): ' + msg);
    finally
      C.Free;
    end;
    TS := ReadNow(Work);
    Check(TS[10].UseCount = 1, Format('Article useCount = 1 (got %d)', [TS[10].UseCount]));
    Check(FormatOk(Work, why), 'format ok after ApplyTemplate  ' + why);

    C := TSMCollection.Create(Work);
    try
      Check(SaveAsTemplate(C, 2, 'RegTest Tpl', member, msg),
        Format('SaveAsTemplate -> member %d: ', [member]) + msg);
    finally
      C.Free;
    end;
    TS := ReadNow(Work);
    Check(Length(TS) = 18, Format('after save: 18 records (got %d)', [Length(TS)]));
    Check(NameOf(TS, member) = 'RegTest Tpl', 'new member name = RegTest Tpl');
    Check(FormatOk(Work, why), 'format ok after SaveAsTemplate  ' + why);

    Head('B. uRegistryForm 字节操作（自研，回读校验）');
    Check(OpRenameTemplate(Work, 1, 'RTF Item Renamed', msg), 'OpRenameTemplate(member 1): ' + msg);
    TS := ReadNow(Work);
    Check(TS[0].Name = 'RTF Item Renamed', 'member 1 renamed (got "' + TS[0].Name + '")');
    Check(Length(TS) = 18, Format('record count still 18 (got %d)', [Length(TS)]));
    Check(CountNamed(TS) = 18, Format('still 18 named (got %d)', [CountNamed(TS)]));
    Check(FormatOk(Work, why), 'format ok after rename  ' + why);

    Check(OpCopyTemplate(Work, 2, 'Classic Copy', newMember, msg),
      Format('OpCopyTemplate(member 2) -> %d: ', [newMember]) + msg);
    TS := ReadNow(Work);
    Check(Length(TS) = 19, Format('after copy: 19 records (got %d)', [Length(TS)]));
    Check(NameOf(TS, newMember) = 'Classic Copy', 'copy name = Classic Copy');
    Check(FormatOk(Work, why), 'format ok after copy  ' + why);

    Check(OpDeleteTemplate(Work, 3, msg), 'OpDeleteTemplate(member 3): ' + msg);
    TS := ReadNow(Work);
    Check(CountNamed(TS) = 18, Format('after delete: 18 named (got %d)', [CountNamed(TS)]));
    Check(TS[2].Name = '', 'member 3 tombstoned (name empty)');
    Check(FormatOk(Work, why), 'format ok after delete  ' + why);

    Check(OpTemplateGeometry(Work, 2, 1, 10, 20, 200, 80, msg), 'OpTemplateGeometry(member 2 #1): ' + msg);
    TS := ReadNow(Work);
    Check(FormatOk(Work, why), 'format ok after geometry  ' + why);
    Check((TS[1].Components[0].Left = 10) and (TS[1].Components[0].Top = 20) and
      (TS[1].Components[0].Width = 200) and (TS[1].Components[0].Height = 80),
      Format('member 2 #1 geometry = 10,20 200x80 (got %d,%d %dx%d)',
        [TS[1].Components[0].Left, TS[1].Components[0].Top,
         TS[1].Components[0].Width, TS[1].Components[0].Height]));

    fs := TFileStream.Create(Work + PathDelim + 'registry' + PathDelim + 'Template.mem',
      fmOpenRead or fmShareDenyWrite);
    try
      memLen := fs.Size;
    finally
      fs.Free;
    end;
    Check(memLen mod 30 = 0, Format('Template.mem %d is multiple of 30', [memLen]));

    Out('');
    Out(Format('RESULT  pass=%d  fail=%d', [GPass, GFail]));
    outTxt := Work + PathDelim + 'testregistry_out.txt';
    GLog.SaveToFile(outTxt);
    GLog.SaveToFile(ExtractFilePath(ParamStr(0)) + 'testregistry_out.txt');
  finally
    GLog.Free;
  end;
  if GFail > 0 then
    Halt(1);
end.
