# -*- coding: utf-8 -*-
"""Temporarily log every swept menu item so a blocking handler can be found."""
import io

P = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'
s = io.open(P, encoding='utf-8', errors='surrogateescape').read()
old = """        Inc(ACount);
        try
          AMenu.Items[i].Click;"""
assert s.count(old) == 1
s = s.replace(old, """        Inc(ACount);
        LogLine('sweep: ' + AMenu.Items[i].Name);
        try
          AMenu.Items[i].Click;""")
io.open(P, 'w', encoding='utf-8', errors='surrogateescape').write(s)
print('instrumented sweep')
