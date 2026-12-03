# -*- coding: utf-8 -*-
"""Fix: geometry entry points must be public; harness syntax issues."""
import os

BASE = r"F:\Projects\逆向\sm19src\units"


def load(name):
    p = os.path.join(BASE, name)
    raw = open(p, "rb").read().decode("utf-8")
    nl = "\r\n" if "\r\n" in raw else "\n"
    return p, raw.replace("\r\n", "\n"), nl


def save(p, text, nl):
    open(p, "wb").write(text.replace("\n", nl).encode("utf-8"))


p, s, nl = load("uAlignDlg.pas")
old = """    function ApplyAlignment(out AMsg: string): Boolean;
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplyAlignmentFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
  public
    { 只读状态，给验证脚手架 / 日志用 }
    function StatusText: string;"""
new = """    function ApplyAlignment(out AMsg: string): Boolean;
  public
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplyAlignmentFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
    { 只读状态，给验证脚手架 / 日志用 }
    function StatusText: string;"""
assert old in s
s = s.replace(old, new, 1)
save(p, s, nl)
print("uAlignDlg public ok")

p, s, nl = load("uChangeCompSize.pas")
old = """    function ApplySize(out AMsg: string): Boolean;
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplySizeFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
  public
    function StatusText: string;"""
new = """    function ApplySize(out AMsg: string): Boolean;
  public
    { 显式 (root, slot) 版本：不给元素窗口也能算/验证（UI 用上面那个包一层的） }
    function ApplySizeFor(const ARoot: string; ASlot: Integer;
      out AMsg: string): Boolean;
    function StatusText: string;"""
assert old in s
s = s.replace(old, new, 1)
save(p, s, nl)
print("uChangeCompSize public ok")

# ---------------------------------------------------------------- harness
p = r"F:\Projects\逆向\sm19src\tools\testd3.pas"
s = open(p, encoding="utf-8").read()
s = s.replace(
    "  Interfaces, Forms, Classes, SysUtils, Graphics, Controls, StdCtrls, Dialogs, IniFiles,",
    "  Interfaces, Forms, Classes, SysUtils, Graphics, Controls, StdCtrls, Dialogs, IniFiles,\n  LCLType,")
s = s.replace("(pb.TimePassed.Caption.Length = 8) and (pb.TimePassed.Caption[3] = ':')",
              "(Length(pb.TimePassed.Caption) = 8) and (pb.TimePassed.Caption[3] = ':')")
open(p, "w", encoding="utf-8", newline="").write(s.replace("\r\n", "\n"))
print("harness ok")
