# -*- coding: utf-8 -*-
"""D-3 第二批（C）：uWebDlg 的 7 个入口（BrowseDuplicates 系 + Close* 系）。

本版没有 IE 标签页可关：Close* 的语义改成「从待导入清单里移除对应行」，
并在状态行/日志里明说这是本版语义。文件 LF、无 BOM、UTF-8。
"""
import os

BASE = r"F:\Projects\逆向\sm19src\units"
path = os.path.join(BASE, "uWebDlg.pas")
s = open(path, encoding="utf-8", newline="").read()
orig = s

# ---------------------------------------------------------------- 1. 头部 D-3 说明
old_head = "unit uWebDlg;\n{$mode objfpc}{$H+}\n"
assert old_head in s
new_head = """unit uWebDlg;
{$mode objfpc}{$H+}

{ D-3 更新：最后 7 个入口已真接（不再是占位）。

  原版这张窗体的 Close* 系列关的是 Internet Explorer 里的标签页，本版没有浏览器
  进程通道，所以按「清单语义」实现，并且**在状态行和日志里写明**：

    · Close all / Close checked / Close current / Close duplicates /
      Close unselected：从待导入文章清单里移除对应的行（真的改 GArticles，
      标题栏计数与 ListBox 立刻跟着变）。"unselected" = 去掉没勾选的行。
    · Browse duplicates / 右键 Browse duplicates：重新扫一遍重复
      （列表内重复来源 + 集合 registry 文本里已经出现过的来源/标题），
      列出真实结果。uBrowser 没有「重复文章」视图，硬开浏览器只会显示
      普通元素表 —— 那是假导航，所以这里给报告而不是假装浏览。

  DispatchAction 调用点全部保留在各自的 WiredAction 包装里（真实动作已执行）。 }
"""
s = s.replace(old_head, new_head, 1)

# ---------------------------------------------------------------- 2. 替换 7 个 handler
i = s.index("procedure TWebDlg.BrowseDuplicatesClick(Sender: TObject);")
j = s.index("function TWebDlg.StatusText: string;")

new_block = r"""procedure TWebDlg.BrowseDuplicatesClick(Sender: TObject);
var
  i, n: Integer;
  rep: TStringList;
  txt: string;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'BrowseDuplicatesClick');
    Exit;
  end;
  { 原版在 SuperMemo 浏览器里列出重复元素。本版浏览器（uBrowser）没有
    「重复文章」视图，硬开一个浏览器窗口只会显示普通元素表 —— 那是假导航。
    这里做真的事：重新扫一遍（列表内重复 + 集合 registry 文本里出现过的
    来源/标题），把结果列成报告。 }
  WdScanDuplicates;
  rep := TStringList.Create;
  try
    n := 0;
    rep.Add(Format('Duplicate check over %d article row(s):', [Length(GArticles)]));
    for i := 0 to High(GArticles) do
      if GArticles[i].IsDuplicate then
      begin
        Inc(n);
        rep.Add(Format('#%d  %s', [i + 1, GArticles[i].Title]));
        rep.Add('      source: ' + GArticles[i].Source);
      end;
    if n = 0 then
      rep.Add('  no duplicates found')
    else
      rep.Add(Format('  -> %d duplicate row(s); use Close duplicates to drop them', [n]));
    txt := rep.Text;
  finally
    rep.Free;
  end;
  WdSetStatus(Format('BrowseDuplicates: %d duplicate row(s). This build has no ' +
    'browser window for a duplicate-articles view, so this is a real report ' +
    'instead of a fake navigation.', [n]));
  WiredAction(Sender, 'BrowseDuplicatesClick');
  if not WdSilent then
    MessageDlg('Browse duplicates', txt, mtInformation, [mbOK], 0);
end;

procedure TWebDlg.MIBrowseDuplicatesClick(Sender: TObject);
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MIBrowseDuplicatesClick');
    Exit;
  end;
  BrowseDuplicatesClick(Sender);
  WiredAction(Sender, 'MIBrowseDuplicatesClick');
end;

{ 从清单里移除行。AKind: all / checked / current / duplicates / unselected。
  返回真正移除的行数。 }
function WdRemoveRows(AForm: TWebDlg; const AKind: string): Integer;
var
  i, j, n, cur: Integer;
  keep: array of Boolean;
begin
  Result := 0;
  n := Length(GArticles);
  if n = 0 then
    Exit;
  cur := SelectedArticle(AForm);
  SetLength(keep, n);
  for i := 0 to n - 1 do
  begin
    if AKind = 'all' then
      keep[i] := False
    else if AKind = 'checked' then
      keep[i] := not GArticles[i].Checked
    else if AKind = 'current' then
      keep[i] := i <> cur
    else if AKind = 'duplicates' then
      keep[i] := not GArticles[i].IsDuplicate
    else if AKind = 'unselected' then
      keep[i] := GArticles[i].Checked
    else
      keep[i] := True;
  end;
  j := 0;
  for i := 0 to n - 1 do
    if keep[i] then
    begin
      if j <> i then
        GArticles[j] := GArticles[i];
      Inc(j);
    end;
  Result := n - j;
  SetLength(GArticles, j);
  WdApplyFilter(AForm);
  WdUpdateTitle;
end;

procedure TWebDlg.CloseAll1Click(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'CloseAll1Click');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'all');
  WdSetStatus(Format('Close all: removed %d row(s) from the article list. ' +
    'This build has no IE tabs to close, so "close" means "drop from the list".',
    [removed]));
  WiredAction(Sender, 'CloseAll1Click');
end;

procedure TWebDlg.MICloseCheckedClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseCheckedClick');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'checked');
  WdSetStatus(Format('Close checked: removed %d checked row(s) from the list ' +
    '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseCheckedClick');
end;

procedure TWebDlg.MICloseCurrentClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseCurrentClick');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'current');
  if removed = 0 then
    WdSetStatus('Close current: no row is selected')
  else
    WdSetStatus(Format('Close current: removed %d row(s) from the list ' +
      '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseCurrentClick');
end;

procedure TWebDlg.MICloseDuplicatesClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseDuplicatesClick');
    Exit;
  end;
  WdScanDuplicates;
  removed := WdRemoveRows(Self, 'duplicates');
  WdSetStatus(Format('Close duplicates: removed %d duplicate row(s) from the list ' +
    '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseDuplicatesClick');
end;

procedure TWebDlg.MICloseUnselectedClick(Sender: TObject);
var
  removed: Integer;
begin
  if SuppressActions > 0 then
  begin
    WiredAction(Sender, 'MICloseUnselectedClick');
    Exit;
  end;
  removed := WdRemoveRows(Self, 'unselected');
  WdSetStatus(Format('Close unselected: removed %d row(s) that were not checked ' +
    '(no IE tabs in this build).', [removed]));
  WiredAction(Sender, 'MICloseUnselectedClick');
end;

"""
s = s[:i] + new_block + s[j:]

open(path, "w", encoding="utf-8", newline="").write(s)
print("uWebDlg.pas %d -> %d bytes" % (len(orig.encode()), len(s.encode())))
print("DispatchAction left:", s.count("DispatchAction("))
