# -*- coding: utf-8 -*-
"""D-3 第二批（A）：uRotateForm 的 Button1Click（Subset）真实现。

文件是 LF、无 BOM、UTF-8。只做精确替换，不动 .lfm。
"""
import io, os, re

BASE = r"F:\Projects\逆向\sm19src\units"
path = os.path.join(BASE, "uRotateForm.pas")
s = open(path, encoding="utf-8", newline="").read()
orig = s

# ---------------------------------------------------------------- 1. 头部说明
old_head = "unit uRotateForm;\n{$mode objfpc}{$H+}\n"
new_head = """unit uRotateForm;
{$mode objfpc}{$H+}

{ D-3 更新：Button1Click（Subset）已真接。

  原版按「元素子集」重算矩阵统计。本版可以做的那一半做实了：

    · 扫 <集合>\\subsets\\*.sub（4 字节小端 int32 数组 = 元素槽位，证据见
      uSMMain 的 R6ReadIntFile 与 info\\*.sub 的实测解码）；
    · 让用户从真实文件列表里选一个（代码里建的 TListBox 对话框，不改 .lfm）；
    · 读出该子集的槽位，用元素记录本身算真实统计：
        +0 类型、+12 reps（u16）、+16 interval 天（u16）；
    · 结果写进 RTSStatus（画在 PaintBox 底部）并落 sm19rotate.log。

  没有做的那一半照实说：alg17 矩阵是**集合级**的（flat[R*441+S*21+D]），
  按子集「重建」它需要 interval -> S 分桶的量化规则，这条规则本轮没有证据，
  所以不去写 alg17 —— 只做不造假的子集统计与显示。 }
"""
assert old_head in s, "header not found"
s = s.replace(old_head, new_head, 1)

# ---------------------------------------------------------------- 2. 类声明（public）
old_pub = """  public
    { 只读状态，给本单元之外的验证脚手架/日志用（不改原版任何字段） }
    function StatusText: string;
    function DataLoaded: Boolean;
    function DataSummary: string;
  end;"""
new_pub = """  public
    { 只读状态，给本单元之外的验证脚手架/日志用（不改原版任何字段） }
    function StatusText: string;
    function DataLoaded: Boolean;
    function DataSummary: string;
    { D-3：Subset。SubsetNames 列出 subsets\\*.sub 的真实文件与槽位数；
      SelectSubset 读选中的 .sub 并按其中元素算真实统计（返回是否成功）。
      两者都供 UI 与验证脚手架共用，不弹窗。 }
    function SubsetNames: string;
    function SelectSubset(const AName: string; out AMsg: string): Boolean;
  end;"""
assert old_pub in s, "public block not found"
s = s.replace(old_pub, new_pub, 1)

# ---------------------------------------------------------------- 3. 实现：辅助函数
anchor = """function TRotateForm.StatusText: string;
begin
  Result := RTSStatus;
end;"""
assert anchor in s
helpers = r"""{ ===================== D-3：Subset（真实 .sub 文件） ===================== }

var
  RTSSubsetName: string = '';
  RTSSubsetSlots: TIntArray;

function RTSSubsetsDir: string;
begin
  Result := IncludeTrailingPathDelimiter(RTSRoot) + 'subsets';
end;

{ 列出 subsets\*.sub；返回 TStringList（调用方释放），每行是文件名（不含 .sub）。 }
function RTSListSubsets: TStringList;
var
  sr: TSearchRec;
  d: string;
begin
  Result := TStringList.Create;
  d := RTSSubsetsDir;
  if (RTSRoot = '') or (not DirectoryExists(d)) then
    Exit;
  if FindFirst(IncludeTrailingPathDelimiter(d) + '*.sub', faAnyFile, sr) <> 0 then
    Exit;
  try
    repeat
      if (sr.Attr and faDirectory) = 0 then
        Result.Add(ChangeFileExt(sr.Name, ''));
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
  Result.Sort;
end;

{ 代码里建的小选择框（不改 .lfm）：只选一个子集文件名。 }
function RTSAskSubset(const ANames: TStrings; out AIndex: Integer): Boolean;
var
  F: TForm;
  LB: TListBox;
  OK, CancelBtn: TButton;
begin
  Result := False;
  AIndex := -1;
  F := TForm.CreateNew(nil);
  try
    F.Caption := 'Matrix subset';
    F.BorderStyle := bsDialog;
    F.Position := poScreenCenter;
    F.ClientWidth := 360;
    F.ClientHeight := 300;
    LB := TListBox.Create(F);
    LB.Parent := F;
    LB.SetBounds(8, 8, 344, 232);
    LB.Items.Assign(ANames);
    if LB.Items.Count > 0 then
      LB.ItemIndex := 0;
    OK := TButton.Create(F);
    OK.Parent := F;
    OK.Caption := 'OK';
    OK.ModalResult := mrOk;
    OK.SetBounds(180, 250, 80, 28);
    CancelBtn := TButton.Create(F);
    CancelBtn.Parent := F;
    CancelBtn.Caption := 'Cancel';
    CancelBtn.ModalResult := mrCancel;
    CancelBtn.SetBounds(272, 250, 80, 28);
    if F.ShowModal = mrOk then
    begin
      AIndex := LB.ItemIndex;
      Result := AIndex >= 0;
    end;
  finally
    F.Free;
  end;
end;

{ 按子集里元素的真实记录算统计，并把结果写进状态行（PaintBox 底部可见）。 }
function TRotateForm.SelectSubset(const AName: string; out AMsg: string): Boolean;
var
  c: TSMCollection;
  els: TSMElements;
  vals: TIntArray;
  sub: string;
  i, slot, n, items, topics, memorized, repsN, intv, totalReps, maxIntv: Integer;
  meanIntv: Double;
begin
  Result := False;
  AMsg := '';
  if (RTSRoot = '') or (not RTSValidCollection(RTSRoot)) then
  begin
    if not RTSLoadData then
    begin
      AMsg := 'no collection: ' + RTSRoot;
      RTSSetStatus('Subset: ' + AMsg);
      Exit;
    end;
  end;
  sub := IncludeTrailingPathDelimiter(RTSSubsetsDir) + AName + '.sub';
  if not RTSReadInts(sub, vals) then
  begin
    AMsg := 'cannot read ' + sub;
    RTSSetStatus('Subset: ' + AMsg);
    Exit;
  end;
  c := TSMCollection.Create(RTSRoot);
  try
    if not c.Load then
    begin
      AMsg := 'cannot load collection: ' + RTSRoot;
      RTSSetStatus('Subset: ' + AMsg);
      Exit;
    end;
    els := c.Elements;
    n := 0;
    items := 0;
    topics := 0;
    memorized := 0;
    totalReps := 0;
    maxIntv := 0;
    for i := 0 to High(vals) do
    begin
      slot := vals[i];
      if (slot < 1) or (slot > Length(els)) then
        Continue;
      if els[slot - 1].TitleId < 0 then
        Continue;
      Inc(n);
      repsN := PWord(@els[slot - 1].Raw[12])^;   { +12 reps }
      intv := PWord(@els[slot - 1].Raw[16])^;    { +16 interval 天 }
      Inc(totalReps, repsN);
      if repsN > 0 then
        Inc(memorized);
      if intv > maxIntv then
        maxIntv := intv;
      case els[slot - 1].ElementType of
        1: Inc(items);
        0: Inc(topics);
      end;
    end;
    if n > 0 then
      meanIntv := totalReps / n
    else
      meanIntv := 0;
    RTSSubsetSlots := Copy(vals, 0, Length(vals));
    RTSSubsetName := AName;
    AMsg := Format('subset "%s": %d live element(s) of %d slot(s) ' +
      '(items %d / topics %d), memorized %d, reps total %d, mean reps %.2f, ' +
      'max interval %d d', [AName, n, Length(vals), items, topics, memorized,
      totalReps, meanIntv, maxIntv]);
    RTSSetStatus('Subset: ' + AMsg);
    RTSSyncLabels(Self);
    RTSRefresh(Self);
    Result := n > 0;
    if not Result then
      AMsg := AMsg + ' (no live element in this subset)';
  finally
    c.Free;
  end;
end;

function TRotateForm.SubsetNames: string;
var
  names: TStringList;
  i: Integer;
  vals: TIntArray;
  sub: string;
begin
  Result := '';
  names := RTSListSubsets;
  try
    for i := 0 to names.Count - 1 do
    begin
      sub := IncludeTrailingPathDelimiter(RTSSubsetsDir) + names[i] + '.sub';
      if RTSReadInts(sub, vals) then
        Result := Result + Format('%s(%d slots) ', [names[i], Length(vals)])
      else
        Result := Result + Format('%s(unreadable) ', [names[i]]);
    end;
  finally
    names.Free;
  end;
  Result := Trim(Result);
end;

"""
s = s.replace(anchor, helpers + anchor, 1)

# ---------------------------------------------------------------- 4. Button1Click
old_btn = """procedure TRotateForm.Button1Click(Sender: TObject);
begin
  { Subset"""
i = s.index(old_btn)
j = s.index("  DispatchAction(Sender, 'Button1Click');", i)
j2 = s.index("end;", j) + len("end;")
new_btn = """procedure TRotateForm.Button1Click(Sender: TObject);
var
  names: TStringList;
  idx: Integer;
  msg: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'Button1Click');
    Exit;
  end;
  if not RTSLoaded then
    RTSLoadData;
  names := RTSListSubsets;
  try
    if names.Count = 0 then
    begin
      RTSSetStatus('Subset: no subsets\\*.sub under ' + RTSRoot);
      MessageDlg('Matrix subset', 'No subsets\\*.sub files were found under' +
        LineEnding + RTSSubsetsDir, mtInformation, [mbOK], 0);
    end
    else if RTSAskSubset(names, idx) then
    begin
      if not SelectSubset(names[idx], msg) then
        MessageDlg('Matrix subset', msg, mtWarning, [mbOK], 0);
    end
    else
      RTSSetStatus('Subset: selection cancelled');
  finally
    names.Free;
  end;
  WiredAction(Sender, 'Button1Click');
end;"""
s = s[:i] + new_btn + s[j2:]

open(path, "w", encoding="utf-8", newline="").write(s)
print("uRotateForm.pas %d -> %d bytes" % (len(orig.encode()), len(s.encode())))
print("DispatchAction left:", s.count("DispatchAction("))
