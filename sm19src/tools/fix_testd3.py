# -*- coding: utf-8 -*-
import re

p = r"F:\Projects\逆向\sm19src\tools\testd3.pas"
s = open(p, encoding="utf-8").read()

s = s.replace(
    "  Interfaces, Forms, Classes, SysUtils, Graphics, Controls, StdCtrls, Dialogs,",
    "  Interfaces, Forms, Classes, SysUtils, Graphics, Controls, StdCtrls, Dialogs, IniFiles,")
s = s.replace("    SMDlgSilent := True;\n", "")
repl = {
    "pb.ProgressText.Contains('total=10')": "Pos('total=10', pb.ProgressText) > 0",
    "pb.ProgressText.Contains('passed=3')": "Pos('passed=3', pb.ProgressText) > 0",
    "pb.ReportLabel.Caption.Contains('Cancelling')": "Pos('Cancelling', pb.ReportLabel.Caption) > 0",
    "pb.Memory.Caption.Contains('MB')": "Pos('MB', pb.Memory.Caption) > 0",
    "summary.Contains('diskCur=' + IntToStr(expected))": "Pos('diskCur=' + IntToStr(expected), summary) > 0",
}
for a, b in repl.items():
    assert a in s, a
    s = s.replace(a, b)
assert 'Contains' not in s, [l for l in s.split('\n') if 'Contains' in l]
open(p, "w", encoding="utf-8", newline="").write(s.replace("\r\n", "\n"))
print("ok")
