# -*- coding: utf-8 -*-
"""uPlayerForm: MCI 错误文本为空时也别输出 'failed: ' 这种半句。"""
import os

p = os.path.join(r"F:\Projects\逆向\sm19src\units", "uPlayerForm.pas")
raw = open(p, "rb").read().decode("utf-8")
nl = "\r\n" if "\r\n" in raw else "\n"
s = raw.replace("\r\n", "\n")

old = """  if not PlrMci('record ' + PLR_REC_ALIAS, s) then
  begin
    PlrMci('close ' + PLR_REC_ALIAS, s);
    AErr := 'MCI record failed: ' + s;
    Exit;
  end;"""
new = """  if not PlrMci('record ' + PLR_REC_ALIAS, s) then
  begin
    PlrMci('close ' + PLR_REC_ALIAS, s);
    if s <> '' then
      AErr := 'MCI record failed: ' + s
    else
      AErr := 'MCI record failed without an error text ' +
        '(no input device is available on this machine)';
    Exit;
  end;"""
assert old in s
s = s.replace(old, new, 1)

old = """  if not PlrMci('save ' + PLR_REC_ALIAS + ' "' + GRecPath + '"', s) then
  begin
    PlrMci('close ' + PLR_REC_ALIAS, s);
    GRecOpen := False;
    AErr := 'MCI save failed: ' + s;
    Exit;
  end;"""
new = """  if not PlrMci('save ' + PLR_REC_ALIAS + ' "' + GRecPath + '"', s) then
  begin
    PlrMci('close ' + PLR_REC_ALIAS, s);
    GRecOpen := False;
    if s <> '' then
      AErr := 'MCI save failed: ' + s
    else
      AErr := 'MCI save failed without an error text';
    Exit;
  end;"""
assert old in s
s = s.replace(old, new, 1)

open(p, "wb").write(s.replace("\n", nl).encode("utf-8"))
print("uPlayerForm mci text ok")
