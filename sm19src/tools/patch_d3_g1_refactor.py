# -*- coding: utf-8 -*-
"""D-3：把两个几何对话框的写盘核心抽成显式 (root, slot) 入口（处理 CRLF）。"""
import os

BASE = r"F:\Projects\逆向\sm19src\units"


def load(name):
    p = os.path.join(BASE, name)
    raw = open(p, "rb").read().decode("utf-8")
    nl = "\r\n" if "\r\n" in raw else "\n"
    return p, raw.replace("\r\n", "\n"), nl


def save(p, text, nl):
    open(p, "wb").write(text.replace("\n", nl).encode("utf-8"))


# ------------------------------------------------------------------ uAlignDlg
p, s, nl = load("uAlignDlg.pas")

old_decl = """    function ApplyAlignment(out AMsg: string): Boolean;
  public"""
new_decl = """    function ApplyAlignment(out AMsg: string): Boolean;
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplyAlignmentFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
  public"""
assert old_decl in s, "align decl"
s = s.replace(old_decl, new_decl, 1)

old_sig = """function TAlignDlg.ApplyAlignment(out AMsg: string): Boolean;
var
  root, path, err: string;"""
new_sig = """function TAlignDlg.ApplyAlignment(out AMsg: string): Boolean;
var
  root: string;
  slot: Integer;
begin
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    Result := False;
    AMsg := 'no collection is open';
    Exit;
  end;
  if (ElWind = nil) or (ElWind.CurrentSlot <= 0) then
  begin
    Result := False;
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  Result := ApplyAlignmentFor(root, slot, AMsg);
end;

function TAlignDlg.ApplyAlignmentFor(const ARoot: string; ASlot: Integer;
  out AMsg: string): Boolean;
var
  root, path, err: string;"""
assert old_sig in s, "align sig"
s = s.replace(old_sig, new_sig, 1)

old_pre = """  Result := False;
  AMsg := '';
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open';
    Exit;
  end;
  if (ElWind = nil) or (ElWind.CurrentSlot <= 0) then
  begin
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  coll := TSMCollection.Create(root);"""
new_pre = """  Result := False;
  AMsg := '';
  root := ARoot;
  slot := ASlot;
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open';
    Exit;
  end;
  if slot <= 0 then
  begin
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  coll := TSMCollection.Create(root);"""
assert old_pre in s, "align pre"
s = s.replace(old_pre, new_pre, 1)
save(p, s, nl)
print("uAlignDlg ok")

# -------------------------------------------------------------- uChangeCompSize
p, s, nl = load("uChangeCompSize.pas")

old_decl = """    function ApplySize(out AMsg: string): Boolean;
  public"""
new_decl = """    function ApplySize(out AMsg: string): Boolean;
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplySizeFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
  public"""
assert old_decl in s, "size decl"
s = s.replace(old_decl, new_decl, 1)

old_sig = """function TChangeCompSize.ApplySize(out AMsg: string): Boolean;
var
  root, path, err, typeKey: string;"""
new_sig = """function TChangeCompSize.ApplySize(out AMsg: string): Boolean;
var
  root: string;
  slot: Integer;
begin
  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    Result := False;
    AMsg := 'no collection is open';
    Exit;
  end;
  if (ElWind = nil) or (ElWind.CurrentSlot <= 0) then
  begin
    Result := False;
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  Result := ApplySizeFor(root, slot, AMsg);
end;

function TChangeCompSize.ApplySizeFor(const ARoot: string; ASlot: Integer;
  out AMsg: string): Boolean;
var
  root, path, err, typeKey: string;"""
assert old_sig in s, "size sig"
s = s.replace(old_sig, new_sig, 1)

old_pre = """  root := CollectionRootFor(Self);
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open';
    Exit;
  end;
  if (ElWind = nil) or (ElWind.CurrentSlot <= 0) then
  begin
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  slot := ElWind.CurrentSlot;
  coll := TSMCollection.Create(root);"""
new_pre = """  root := ARoot;
  slot := ASlot;
  if (root = '') or (not DirectoryExists(root)) then
  begin
    AMsg := 'no collection is open';
    Exit;
  end;
  if slot <= 0 then
  begin
    AMsg := 'no element is displayed in the element window';
    Exit;
  end;
  coll := TSMCollection.Create(root);"""
assert old_pre in s, "size pre"
s = s.replace(old_pre, new_pre, 1)
save(p, s, nl)
print("uChangeCompSize ok")
