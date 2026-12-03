# -*- coding: utf-8 -*-
"""修 harness 的几何断言（按目标组的真实旧值算期望），以及密码框在未显示时的焦点保护。"""
import os

BASE = r"F:\Projects\逆向\sm19src\units"


def load(name):
    p = os.path.join(BASE, name)
    raw = open(p, "rb").read().decode("utf-8")
    nl = "\r\n" if "\r\n" in raw else "\n"
    return p, raw.replace("\r\n", "\n"), nl


def save(p, text, nl):
    open(p, "wb").write(text.replace("\n", nl).encode("utf-8"))


# ---------------------------------------------------------------- uPasswordDlg
p, s, nl = load("uPasswordDlg.pas")
old = """  if PasswordEdit.CanFocus then
    PasswordEdit.SetFocus;"""
new = """  if Visible and PasswordEdit.CanFocus then
    try
      PasswordEdit.SetFocus;
    except
      on E: Exception do
        LogLine('passworddlg: focus failed: ' + E.Message);
    end;"""
assert old in s
s = s.replace(old, new, 1)
old = """    PasswordEdit.SelectAll;
    if PasswordEdit.CanFocus then
      PasswordEdit.SetFocus;"""
new = """    PasswordEdit.SelectAll;
    if Visible and PasswordEdit.CanFocus then
      try
        PasswordEdit.SetFocus;
      except
        on E: Exception do
          LogLine('passworddlg: focus failed: ' + E.Message);
      end;"""
assert old in s
s = s.replace(old, new, 1)
save(p, s, nl)
print("uPasswordDlg ok")

# ---------------------------------------------------------------- harness tests
p = r"F:\Projects\逆向\sm19src\tools\testd3.pas"
s = open(p, encoding="utf-8").read()

i = s.index("procedure TestGeometry;")
j = s.index("{ ---------------------------------------------------------------- C 状态栏 }")
new_geom = r"""procedure TestGeometry;
var
  dlg: TChangeCompSize;
  adlg: TAlignDlg;
  slot, cpos, i, diffs, nComp, expectedTop, minTop, maxBottom: Integer;
  before, after: TBytes;
  g, g0: TSMComponentGroup;
  diff, geo: TStringList;
  msg, badOff: string;
  okAll: Boolean;
  origTop, origW, origH: array of Integer;
begin
  Head('A  uChangeCompSize: compon.dat 组件几何（HTML width -> 512）');
  if not FindMultiComponentSlot(slot, cpos) then
  begin
    Check('find multi-component element', False, 'no element with >=2 components');
    Exit;
  end;
  L(Format('  target slot=%d componPos=%d', [slot, cpos]));
  ReadAll(ComponPath, before);
  if not ParseGroup(before, cpos, g0) then
  begin
    Check('parse target group before the write', False, 'ParseGroup failed');
    Exit;
  end;
  nComp := Length(g0.Components);
  SetLength(origTop, nComp);
  SetLength(origW, nComp);
  SetLength(origH, nComp);
  minTop := g0.Components[0].Top;
  maxBottom := g0.Components[0].Top + g0.Components[0].Height;
  for i := 0 to nComp - 1 do
  begin
    origTop[i] := g0.Components[i].Top;
    origW[i] := g0.Components[i].Width;
    origH[i] := g0.Components[i].Height;
    if origTop[i] < minTop then
      minTop := origTop[i];
    if origTop[i] + origH[i] > maxBottom then
      maxBottom := origTop[i] + origH[i];
  end;
  L(Format('  before: %d component(s)', [nComp]));
  for i := 0 to nComp - 1 do
    L(Format('    #%d %s left=%d top=%d w=%d h=%d', [i + 1,
      g0.Components[i].TypeName, g0.Components[i].Left, origTop[i], origW[i],
      origH[i]]));

  dlg := TChangeCompSize.Create(Application);
  try
    dlg.ComboBox1.Text := 'HTML';
    dlg.XEdit.Text := 'No change';
    dlg.YEdit.Text := 'No change';
    dlg.WEdit.Text := '512';
    dlg.HEdit.Text := 'No change';
    Check('ApplySizeFor returns true', dlg.ApplySizeFor(Root, slot, msg), msg);
    L('  status: ' + dlg.StatusText);
  finally
    dlg.Free;
  end;

  ReadAll(ComponPath, after);
  Check('compon.dat size unchanged', Length(before) = Length(after),
    Format('%d -> %d bytes', [Length(before), Length(after)]));
  okAll := ParseGroup(after, cpos, g) and (Length(g.Components) = nComp);
  Check('group still parses with the same component count', okAll,
    Format('count=%d expected=%d layout=%s', [Length(g.Components), nComp,
      g.Layout]));
  if okAll then
  begin
    okAll := True;
    for i := 0 to nComp - 1 do
      if SameText(g.Components[i].TypeName, 'html') then
        if g.Components[i].Width <> 512 then
          okAll := False;
    Check('every HTML component width = 512', okAll,
      Format('%d / %d', [g.Components[0].Width, g.Components[1].Width]));
    okAll := True;
    for i := 0 to nComp - 1 do
      if (g.Components[i].Height <> origH[i]) or
         (g.Components[i].Top <> origTop[i]) or
         (g.Components[i].Left <> g0.Components[i].Left) then
        okAll := False;
    Check('left / top / height untouched', okAll,
      Format('top %d/%d h %d/%d', [g.Components[0].Top, g.Components[1].Top,
        g.Components[0].Height, g.Components[1].Height]));
  end;
  diff := TStringList.Create;
  geo := TStringList.Create;
  try
    diffs := CollectDiff(before, after, diff);
    GeometryOffsets(g, geo);
    badOff := '';
    for i := 0 to diff.Count - 1 do
      if geo.IndexOf(diff[i]) < 0 then
        badOff := badOff + diff[i] + ' ';
    Check('only geometry bytes changed', (diffs > 0) and (badOff = ''),
      Format('%d byte(s) changed; outside-geometry: %s', [diffs, Trim(badOff)]));
    Check('change is confined to width fields (+7/+8)', diffs <= 2 * nComp,
      Format('%d changed byte(s) for %d component(s)', [diffs, nComp]));
  finally
    geo.Free;
    diff.Free;
  end;

  Head('B  uAlignDlg: compon.dat 垂直居中（VCenters）');
  ReadAll(ComponPath, before);
  adlg := TAlignDlg.Create(Application);
  try
    adlg.HNoChange.Checked := True;
    adlg.VNoChange.Checked := True;
    adlg.RadioButton3.Checked := True;
    adlg.RadioButton6.Checked := True;
    adlg.VCenters.Checked := True;
    Check('ApplyAlignmentFor returns true', adlg.ApplyAlignmentFor(Root, slot, msg), msg);
    L('  status: ' + adlg.StatusText);
  finally
    adlg.Free;
  end;
  ReadAll(ComponPath, after);
  okAll := ParseGroup(after, cpos, g);
  Check('group still parses', okAll, g.Layout);
  if okAll then
  begin
    okAll := True;
    for i := 0 to nComp - 1 do
    begin
      expectedTop := (minTop + maxBottom) div 2 - origH[i] div 2;
      if g.Components[i].Top <> expectedTop then
        okAll := False;
    end;
    Check('every component centre lands on the group centre', okAll,
      Format('tops %d / %d', [g.Components[0].Top, g.Components[1].Top]));
    okAll := True;
    for i := 0 to nComp - 1 do
      if (g.Components[i].Height <> origH[i]) or
         (g.Components[i].Width <> 512) then
        okAll := False;
    Check('heights and the 512 widths from test A are preserved', okAll,
      Format('h %d/%d w %d/%d', [g.Components[0].Height, g.Components[1].Height,
        g.Components[0].Width, g.Components[1].Width]));
  end;
  diff := TStringList.Create;
  geo := TStringList.Create;
  try
    diffs := CollectDiff(before, after, diff);
    GeometryOffsets(g, geo);
    badOff := '';
    for i := 0 to diff.Count - 1 do
      if geo.IndexOf(diff[i]) < 0 then
        badOff := badOff + diff[i] + ' ';
    Check('only geometry bytes changed', (diffs > 0) and (badOff = ''),
      Format('%d byte(s) changed; outside-geometry: %s', [diffs, Trim(badOff)]));
  finally
    geo.Free;
    diff.Free;
  end;
end;

"""
s = s[:i] + new_geom + s[j:]

# Close checked：语义是「移除勾选的行」，不是移除未勾选的行
old = """    for i := 0 to dlg.ListBox1.Items.Count - 1 do
      dlg.ListBox1.Checked[i] := False;
    dlg.ListBox1.Checked[0] := True;
    dlg.ListBox1ClickCheck(nil);
    dlg.MICloseCheckedClick(nil);
    n1 := dlg.ArticleCount;
    L('  ' + dlg.StatusText);
    Check('Close checked dropped the 4 unchecked rows', n1 = 1,
      Format('%d -> %d', [n0, n1]));"""
new = """    for i := 0 to dlg.ListBox1.Items.Count - 1 do
      dlg.ListBox1.Checked[i] := False;
    dlg.ListBox1.Checked[0] := True;
    dlg.ListBox1ClickCheck(nil);
    dlg.MICloseCheckedClick(nil);
    n1 := dlg.ArticleCount;
    L('  ' + dlg.StatusText);
    Check('Close checked dropped exactly the 1 checked row', n1 = n0 - 1,
      Format('%d -> %d', [n0, n1]));"""
assert old in s
s = s.replace(old, new, 1)

open(p, "w", encoding="utf-8", newline="").write(s.replace("\r\n", "\n"))
print("harness ok")
