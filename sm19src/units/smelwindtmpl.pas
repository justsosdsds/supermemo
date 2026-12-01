unit smelwindtmpl;
{ 元素窗口「模板菜单」的实现（P1）。

  ── 为什么单独建单元 ────────────────────────────────────────────────
  同 smelwindcomp：uElWind.pas 只保留事件转发，模板的 UI 逻辑全在这里。
  本单元 uses smelwindcomp 复用组件组读写，uses smtemplate 复用已经由
  D2 实测确认过的模板注册表读写（registry\Template.*）。

  ── 模板的真相（smtemplate.pas 文件头，原版实测）──────────────────
    * Template.mem 每条 30 字节：+0 useCount / +4 linkType=3 /
      +10 rtx 偏移 / +14 rtx 长度 / +18 lstRelated / +22 compon.dat 组偏移；
    * 「应用模板」**不改 compon.dat**，只改三处：
        元素记录 +61 (TemplateId)、Template.mem 的 useCount、
        Template.lst 追加引用链节点；
    * 模板外观是原版运行时把「模板组件组」和「元素自己的组件组」合并出来的
      —— 所以本层应用模板后，元素窗口里能看见的变化是：组件条标题上的
      tpl#成员号 + 状态行，正文/组件组本身不动。
    * 「保存模板」= 把元素组件组复制到 compon.dat 末尾（组 dummy 清 0、
      组件 registryId 清 0）+ Template.rtx/mem/ptr 追加记录。
  以上读写全部走 smtemplate.pas，本单元不重复实现。

  ── 本单元自己实现的三个入口（smtemplate 没有对应 API）──────────
    * Impose：把模板的组件组烘焙进元素自己的组件组（+61 清 0）；
    * Add template：把模板的组件追加到元素现有组件后面；
    * Detach：只把元素记录 +61 清 0（模板注册表的 useCount/链不动，
      属于最小实现；真正的摘链逻辑原版才有，本层不臆造）。

  ── 从 .htm 文件加载/保存模板（最小版本）────────────────────────
  原版模板文件格式没有实测样本，本层不臆造二进制格式：
    * Save to file  = 把当前元素正文原样写成 .htm 文件；
    * Load from file= 把 .htm 文件内容注册成新的 Text 成员，挂到元素第一个
                      HTML 组件上，正文/ elements\<slot>.HTM 一起换（原子落盘）。
  等拿到原版模板文件样本后再替换。
}
{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, Dialogs,
  smcollection, smcompon, smcomponwr, smtextreg, smwrite, smextract,
  smtemplate, smelwindcomp;

const
  TPL_MODE_APPLY  = 0;
  TPL_MODE_IMPOSE = 1;
  TPL_MODE_ADD    = 2;

type
  TSMCompTemplate = record
    Member: Integer;
    Name: string;
    ComponPos: Integer;
    Count: Integer;
    Valid: Boolean;
  end;
  TSMCompTemplates = array of TSMCompTemplate;

{ ---- 自动化开关（默认空 = 弹真实对话框） --------------------------
  --auto-template=NAME      应用/添加模板时自动选中该名字
  --auto-save-template=NAME 保存模板时不弹输入框，直接用该名字
  --auto-file=PATH          保存/加载模板文件时不弹文件框，直接用该路径 }
var
  ElWindAutoTemplate: string = '';
  ElWindAutoSaveTemplate: string = '';
  ElWindAutoFile: string = '';

{ 列出集合里的模板（名字/成员号/组件数），供选择框和自动化使用。 }
function ElWindListTemplates(AColl: TSMCollection;
  out Items: TSMCompTemplates): Boolean;

{ ---- 菜单入口 ---- }
function ElWindApplyTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindImposeTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindAddTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindSaveAsTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindDetachTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindSaveTemplateToFile(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
function ElWindLoadTemplateFromFile(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;

{ ---- 自动化/测试入口：不弹对话框 ---- }
function ElWindApplyTemplateNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AName: string; AMode: Integer): Boolean;
function ElWindSaveAsTemplateNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AName: string): Boolean;
function ElWindSaveTemplateToFileNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AFile: string): Boolean;
function ElWindLoadTemplateFromFileNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AFile: string): Boolean;

implementation

type
  TLongArray = array of LongInt;

function DoGroupFromTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  TemplateIndex: Integer; const Item: TSMCompTemplate; AMode: Integer): Boolean; forward;

{ ================================================================== 字节工具 }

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

function StrToBytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
    Move(S[1], Result[0], Length(S));
end;

function BytesToStr(const B: TBytes): string;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
    Move(B[0], Result[1], Length(B));
end;

function SliceBytes(const B: TBytes; Pos, Count: Integer): TBytes;
begin
  SetLength(Result, 0);
  if (Pos < 0) or (Count <= 0) or (Pos + Count > Length(B)) then
    Exit;
  SetLength(Result, Count);
  Move(B[Pos], Result[0], Count);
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

{ ================================================================== 路径 }

type
  TTemplatePaths = record
    Compon: string;
    TextRtx: string;
    TextMem: string;
    TextLst: string;
    TextPtr: string;
  end;

function TemplatePathsOf(const ARoot: string): TTemplatePaths;
var
  b: string;
begin
  b := IncludeTrailingPathDelimiter(ARoot);
  Result.Compon := b + 'info' + PathDelim + 'compon.dat';
  Result.TextRtx := b + 'registry' + PathDelim + 'Text.rtx';
  Result.TextMem := b + 'registry' + PathDelim + 'Text.mem';
  Result.TextLst := b + 'registry' + PathDelim + 'Text.lst';
  Result.TextPtr := b + 'registry' + PathDelim + 'Text.ptr';
end;

{ ================================================================== 列表 }

function ElWindListTemplates(AColl: TSMCollection;
  out Items: TSMCompTemplates): Boolean;
var
  ts: TSMTemplates;
  i: Integer;
begin
  SetLength(Items, 0);
  Result := False;
  if AColl = nil then
    Exit;
  ts := ReadTemplates(AColl);
  SetLength(Items, Length(ts));
  for i := 0 to High(ts) do
  begin
    Items[i].Member := ts[i].Member;
    Items[i].Name := ts[i].Name;
    Items[i].ComponPos := ts[i].ComponPos;
    Items[i].Count := Length(ts[i].Components);
    Items[i].Valid := (ts[i].ComponPos >= 0) and
      (ts[i].Layout <> 'invalid') and (ts[i].Layout <> 'truncated') and
      (ts[i].Layout <> 'inconsistent');
  end;
  Result := True;
end;

function FindTemplateIndex(const Items: TSMCompTemplates; const AName: string): Integer;
var
  i: Integer;
  n: string;
begin
  Result := -1;
  n := Trim(AName);
  for i := 0 to High(Items) do
    if Trim(Items[i].Name) = n then
      Exit(i);
end;

{ ================================================================== 选择框 }

function PickTemplate(AForm: TForm; AColl: TSMCollection; const ATitle: string;
  out AName: string; out AIndex: Integer): Boolean;
var
  Items: TSMCompTemplates;
  names: TStringList;
  i, pick: Integer;
begin
  Result := False;
  AName := '';
  AIndex := -1;
  if not ElWindListTemplates(AColl, Items) then
  begin
    ElWindSetCompStatus(AForm, 'Cannot read the template registry');
    Exit;
  end;
  if Length(Items) = 0 then
  begin
    ElWindSetCompStatus(AForm, 'The collection has no templates');
    Exit;
  end;
  if Trim(ElWindAutoTemplate) <> '' then
  begin
    i := FindTemplateIndex(Items, ElWindAutoTemplate);
    if i < 0 then
    begin
      ElWindSetCompStatus(AForm, '--auto-template not found: ' + ElWindAutoTemplate);
      Exit;
    end;
    AName := Items[i].Name;
    AIndex := i;
    Exit(True);
  end;
  names := TStringList.Create;
  try
    for i := 0 to High(Items) do
      names.Add(Format('%s  (%d components, member %d)',
        [Items[i].Name, Items[i].Count, Items[i].Member]));
    if not ElWindPickFromList(ATitle,
      'Choose a template for this element:', names, pick) then
    begin
      ElWindSetCompStatus(AForm, 'Template selection cancelled');
      Exit;
    end;
    if (pick >= 0) and (pick <= High(Items)) then
    begin
      AName := Items[pick].Name;
      AIndex := pick;
      Result := True;
    end;
  finally
    names.Free;
  end;
end;

{ ================================================================== 应用 }

function ElWindApplyTemplateNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AName: string; AMode: Integer): Boolean;
var
  Items: TSMCompTemplates;
  idx: Integer;
  msg: string;
begin
  Result := False;
  if (AForm = nil) or (AColl = nil) or (Slot < 1) then
    Exit;
  if not ElWindListTemplates(AColl, Items) then
  begin
    ElWindSetCompStatus(AForm, 'Cannot read the template registry');
    Exit;
  end;
  idx := FindTemplateIndex(Items, AName);
  if idx < 0 then
  begin
    ElWindSetCompStatus(AForm, 'Template not found: ' + AName);
    if AForm.Visible then
      MessageDlg('Template', 'Template not found: ' + AName, mtWarning, [mbOK], 0);
    Exit;
  end;

  if AMode = TPL_MODE_APPLY then
  begin
    { 原版语义：只写元素 +61 和 Template.mem/lst，compon.dat 不动 }
    if not ApplyTemplate(AColl, Slot, idx, msg) then
    begin
      ElWindSetCompStatus(AForm, 'Apply template failed: ' + msg);
      if AForm.Visible then
        MessageDlg('Apply template', msg, mtError, [mbOK], 0);
      Exit;
    end;
    ElWindSetCompStatus(AForm, Format('Applied template "%s" (member %d)',
      [Items[idx].Name, Items[idx].Member]));
    Result := True;
    Exit;
  end;

  { Impose / Add 需要改元素自己的组件组，这里自己算 }
  Result := DoGroupFromTemplate(AForm, AColl, Slot, idx, Items[idx], AMode);
end;

{ 把模板的组件组烘焙进元素（Impose）或追加到元素后面（Add）。
  smtemplate 只提供「关联模板」语义，这两种改 componPos 的入口没有 API。 }
function DoGroupFromTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer;
  TemplateIndex: Integer; const Item: TSMCompTemplate; AMode: Integer): Boolean;
var
  ts: TSMTemplates;
  Compon: TBytes;
  G: TSMComponentGroup;
  OldSpecs, NewSpecs: TSMCompSpecs;
  cpos, i, n, htmlOrd: Integer;
  rids: TLongArray;
  msg: string;
begin
  Result := False;
  ts := ReadTemplates(AColl);
  if (TemplateIndex < 0) or (TemplateIndex > High(ts)) then
  begin
    ElWindSetCompStatus(AForm, 'Template index out of range');
    Exit;
  end;
  if (ts[TemplateIndex].ComponPos < 0) or
     (not ParseGroup(AColl.ComponData, ts[TemplateIndex].ComponPos, G)) then
  begin
    ElWindSetCompStatus(AForm, Format('Template "%s" has no valid component group',
      [Item.Name]));
    Exit;
  end;
  if not ElWindReadComponents(AColl, Slot, OldSpecs, cpos) then
  begin
    ElWindSetCompStatus(AForm, 'Cannot read the element component group');
    Exit;
  end;

  { 旧元素的 HTML registryId，按顺序映射给模板的 HTML 组件（正文不能丢） }
  SetLength(rids, 0);
  n := 0;
  for i := 0 to High(OldSpecs) do
    if OldSpecs[i].TypeHeader = SM_COMP_HTML then
    begin
      SetLength(rids, n + 1);
      rids[n] := OldSpecs[i].RegistryId;
      Inc(n);
    end;

  { 模板组件 -> 可写规格 }
  SetLength(NewSpecs, Length(G.Components));
  htmlOrd := 0;
  for i := 0 to High(G.Components) do
  begin
    NewSpecs[i].TypeHeader := G.Components[i].TypeHeader;
    NewSpecs[i].Geo.Left := G.Components[i].Left;
    NewSpecs[i].Geo.Top := G.Components[i].Top;
    NewSpecs[i].Geo.Width := G.Components[i].Width;
    NewSpecs[i].Geo.Height := G.Components[i].Height;
    NewSpecs[i].Geo.DisplayAt := G.Components[i].DisplayAt;
    NewSpecs[i].Geo.IsFullHtml := G.Components[i].IsFullHtml;
    NewSpecs[i].RegistryId := 0;
    if G.Components[i].TypeHeader = SM_COMP_HTML then
    begin
      if Length(rids) > 0 then
      begin
        if htmlOrd <= High(rids) then
          NewSpecs[i].RegistryId := rids[htmlOrd]
        else
          NewSpecs[i].RegistryId := rids[High(rids)];
      end;
      Inc(htmlOrd);
    end
    else if G.Components[i].TypeHeader = SM_COMP_SHAPE then
      NewSpecs[i].RegistryId := G.Components[i].RegistryId;
  end;

  if AMode = TPL_MODE_ADD then
  begin
    n := Length(OldSpecs);
    SetLength(NewSpecs, n + Length(G.Components));
    for i := 0 to High(G.Components) do
    begin
      NewSpecs[n + i].TypeHeader := G.Components[i].TypeHeader;
      NewSpecs[n + i].Geo.Left := G.Components[i].Left;
      NewSpecs[n + i].Geo.Top := G.Components[i].Top;
      NewSpecs[n + i].Geo.Width := G.Components[i].Width;
      NewSpecs[n + i].Geo.Height := G.Components[i].Height;
      NewSpecs[n + i].Geo.DisplayAt := G.Components[i].DisplayAt;
      NewSpecs[n + i].Geo.IsFullHtml := G.Components[i].IsFullHtml;
      NewSpecs[n + i].RegistryId := 0;
      if G.Components[i].TypeHeader = SM_COMP_HTML then
      begin
        if Length(rids) > 0 then
          NewSpecs[n + i].RegistryId := rids[0];
      end
      else if G.Components[i].TypeHeader = SM_COMP_SHAPE then
        NewSpecs[n + i].RegistryId := G.Components[i].RegistryId;
    end;
  end;

  if not ElWindWriteComponents(AForm, AColl, Slot, NewSpecs, '', False,
    AMode = TPL_MODE_IMPOSE, 0, msg) then
  begin
    ElWindSetCompStatus(AForm, 'Template bake failed: ' + msg);
    if AForm.Visible then
      MessageDlg('Template', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  if AMode = TPL_MODE_ADD then
    ElWindSetCompStatus(AForm, Format('Added template "%s": %d -> %d components',
      [Item.Name, Length(OldSpecs), Length(NewSpecs)]))
  else
    ElWindSetCompStatus(AForm, Format('Imposed template "%s" (%d components, tpl id cleared)',
      [Item.Name, Length(NewSpecs)]));
  Result := True;
end;

function ElWindApplyTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  name: string;
  idx: Integer;
begin
  Result := False;
  if not PickTemplate(AForm, AColl, 'Apply template', name, idx) then
    Exit;
  Result := ElWindApplyTemplateNamed(AForm, AColl, Slot, name, TPL_MODE_APPLY);
end;

function ElWindImposeTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  name: string;
  idx: Integer;
begin
  Result := False;
  if not PickTemplate(AForm, AColl, 'Impose template', name, idx) then
    Exit;
  Result := ElWindApplyTemplateNamed(AForm, AColl, Slot, name, TPL_MODE_IMPOSE);
end;

function ElWindAddTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  name: string;
  idx: Integer;
begin
  Result := False;
  if not PickTemplate(AForm, AColl, 'Add template', name, idx) then
    Exit;
  Result := ElWindApplyTemplateNamed(AForm, AColl, Slot, name, TPL_MODE_ADD);
end;

{ ================================================================== 保存 }

function ElWindSaveAsTemplateNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AName: string): Boolean;
var
  name: string;
  member: Integer;
  msg: string;
begin
  Result := False;
  name := Trim(AName);
  if name = '' then
  begin
    ElWindSetCompStatus(AForm, 'Template name is empty');
    Exit;
  end;
  if (AColl = nil) or (Slot < 1) then
    Exit;
  if not SaveAsTemplate(AColl, Slot, name, member, msg) then
  begin
    ElWindSetCompStatus(AForm, 'Save as template failed: ' + msg);
    if AForm.Visible then
      MessageDlg('Save as template', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindSetCompStatus(AForm, Format('Saved template "%s" (member %d)', [name, member]));
  Result := True;
end;

function ElWindSaveAsTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  name: string;
begin
  Result := False;
  name := Trim(ElWindAutoSaveTemplate);
  if name = '' then
  begin
    name := 'Template';
    if not InputQuery('Save as template', 'Template name:', name) then
    begin
      ElWindSetCompStatus(AForm, 'Save as template cancelled');
      Exit;
    end;
  end;
  Result := ElWindSaveAsTemplateNamed(AForm, AColl, Slot, name);
end;

{ ================================================================== Detach }

function ElWindDetachTemplate(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  Specs: TSMCompSpecs;
  cpos: Integer;
  msg: string;
begin
  Result := False;
  if (AColl = nil) or (Slot < 1) then
    Exit;
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
  begin
    ElWindSetCompStatus(AForm, 'Cannot read the element component group');
    Exit;
  end;
  { 最小实现：只清元素记录 +61。Template.mem 的 useCount / Template.lst
    的摘链留给后续（D2 的 smtemplate 没有 Detach API）。 }
  if not ElWindWriteComponents(AForm, AColl, Slot, Specs, '', False,
    True, 0, msg) then
  begin
    ElWindSetCompStatus(AForm, 'Detach template failed: ' + msg);
    if AForm.Visible then
      MessageDlg('Detach template', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, 'Template detached (element +61 cleared)');
  Result := True;
end;

{ ================================================================== 文件模板 }

function ElWindSaveTemplateToFileNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AFile: string): Boolean;
var
  body: string;
  fs: TFileStream;
begin
  Result := False;
  if (AColl = nil) or (Slot < 1) or (Trim(AFile) = '') then
    Exit;
  body := AColl.ElementBodyBySlot(Slot);
  if body = '' then
  begin
    ElWindSetCompStatus(AForm, 'The element has no text body to save');
    if AForm.Visible then
      MessageDlg('Save template to file',
        'The element has no text body to save.', mtWarning, [mbOK], 0);
    Exit;
  end;
  try
    fs := TFileStream.Create(AFile, fmCreate);
    try
      if Length(body) > 0 then
        fs.WriteBuffer(body[1], Length(body));
    finally
      fs.Free;
    end;
  except
    on E: Exception do
    begin
      ElWindSetCompStatus(AForm, 'Save template to file failed: ' + E.Message);
      if AForm.Visible then
        MessageDlg('Save template to file', E.Message, mtError, [mbOK], 0);
      Exit;
    end;
  end;
  ElWindSetCompStatus(AForm, Format('Saved template file %s (%d bytes)',
    [ExtractFileName(AFile), Length(body)]));
  Result := True;
end;

function ElWindSaveTemplateToFile(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  dlg: TSaveDialog;
  fn: string;
begin
  Result := False;
  fn := Trim(ElWindAutoFile);
  if fn = '' then
  begin
    dlg := TSaveDialog.Create(nil);
    try
      dlg.Title := 'Save template to file';
      dlg.Filter := 'HTML template (*.htm;*.html)|*.htm;*.html|All files (*.*)|*.*';
      dlg.DefaultExt := 'htm';
      dlg.FileName := 'template.htm';
      if not dlg.Execute then
      begin
        ElWindSetCompStatus(AForm, 'Save template to file cancelled');
        Exit;
      end;
      fn := dlg.FileName;
    finally
      dlg.Free;
    end;
  end;
  Result := ElWindSaveTemplateToFileNamed(AForm, AColl, Slot, fn);
end;

function ElWindLoadTemplateFromFileNamed(AForm: TForm; AColl: TSMCollection;
  Slot: Integer; const AFile: string): Boolean;
var
  data, Rtx, Mem, Lst, Ptr: TBytes;
  P: TTemplatePaths;
  Specs, NewSpecs: TSMCompSpecs;
  cpos, rid, i, n: Integer;
  extra: TSMFileWrites;
  msg, body: string;
  Chains: TStringList;
begin
  Result := False;
  if (AColl = nil) or (Slot < 1) or (Trim(AFile) = '') then
    Exit;
  if not FileExists(AFile) then
  begin
    ElWindSetCompStatus(AForm, 'Template file not found: ' + AFile);
    Exit;
  end;
  if not LoadFileBytes(AFile, data) then
  begin
    ElWindSetCompStatus(AForm, 'Cannot read template file: ' + AFile);
    Exit;
  end;
  if Length(data) = 0 then
  begin
    ElWindSetCompStatus(AForm, 'Template file is empty: ' + AFile);
    Exit;
  end;
  P := TemplatePathsOf(AColl.Root);
  if not LoadFileBytes(P.TextRtx, Rtx) then
    SetLength(Rtx, 0);
  if not FileExists(P.TextMem) then
  begin
    ElWindSetCompStatus(AForm, 'registry\Text.mem not found');
    Exit;
  end;
  if not LoadFileBytes(P.TextMem, Mem) then
    Exit;
  if not LoadFileBytes(P.TextLst, Lst) then
    SetLength(Lst, 0);
  if not LoadFileBytes(P.TextPtr, Ptr) then
    SetLength(Ptr, 0);

  { 1. 文件内容注册成新的 Text 成员 }
  try
    rid := AddTextLinked(Rtx, Mem, Lst, Ptr, data, Slot);
  except
    on E: Exception do
    begin
      ElWindSetCompStatus(AForm, 'Text registry write failed: ' + E.Message);
      Exit;
    end;
  end;
  Chains := VerifyChains(Mem, Lst);
  try
    if Chains.Count > 0 then
    begin
      ElWindSetCompStatus(AForm, 'Text registry chain self-check failed: ' + Chains.Text);
      Exit;
    end;
  finally
    Chains.Free;
  end;

  { 2. 第一个 HTML 组件指到新成员；没有 HTML 就补一个 }
  if not ElWindReadComponents(AColl, Slot, Specs, cpos) then
  begin
    ElWindSetCompStatus(AForm, 'Cannot read the element component group');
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
  if i >= 0 then
  begin
    NewSpecs[i].RegistryId := rid;
  end
  else
  begin
    n := Length(NewSpecs);
    SetLength(NewSpecs, n + 1);
    NewSpecs[n].TypeHeader := SM_COMP_HTML;
    NewSpecs[n].RegistryId := rid;
    NewSpecs[n].Geo := GEO_SINGLE;
    NewSpecs[n].Geo.DisplayAt := SM_DISPLAY_Q;
    NewSpecs[n].Geo.IsFullHtml := True;
  end;

  { 3. 注册表四个文件与元素两组文件同一次两阶段提交 }
  SetLength(extra, 4);
  extra[0].Path := P.TextRtx;
  extra[0].Data := Rtx;
  extra[1].Path := P.TextMem;
  extra[1].Data := Mem;
  extra[2].Path := P.TextLst;
  extra[2].Data := Lst;
  extra[3].Path := P.TextPtr;
  extra[3].Data := Ptr;

  body := BytesToStr(data);
  if not ElWindWriteComponentsEx(AForm, AColl, Slot, NewSpecs, body, True,
    False, 0, extra, msg) then
  begin
    ElWindLogComp('load template file FAILED: ' + msg);
    if AForm.Visible then
      MessageDlg('Load template from file', msg, mtError, [mbOK], 0);
    Exit;
  end;
  ElWindRefreshCompBar(AForm, AColl, Slot);
  ElWindSetCompStatus(AForm, Format('Loaded template file %s -> Text member %d',
    [ExtractFileName(AFile), rid]));
  Result := True;
end;

function ElWindLoadTemplateFromFile(AForm: TForm; AColl: TSMCollection; Slot: Integer): Boolean;
var
  dlg: TOpenDialog;
  fn: string;
begin
  Result := False;
  fn := Trim(ElWindAutoFile);
  if fn = '' then
  begin
    dlg := TOpenDialog.Create(nil);
    try
      dlg.Title := 'Load template from file';
      dlg.Filter := 'HTML template (*.htm;*.html)|*.htm;*.html|All files (*.*)|*.*';
      if not dlg.Execute then
      begin
        ElWindSetCompStatus(AForm, 'Load template from file cancelled');
        Exit;
      end;
      fn := dlg.FileName;
    finally
      dlg.Free;
    end;
  end;
  Result := ElWindLoadTemplateFromFileNamed(AForm, AColl, Slot, fn);
end;

end.
