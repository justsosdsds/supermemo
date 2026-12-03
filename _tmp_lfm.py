import re, sys, io
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')
d = open(r'F:\Projects\逆向\sm19src\units\uScriptEditor.pas', encoding='utf-8', errors='replace').read()
i = d.find('procedure TScriptEditor.InsertAtCaret')
if i < 0:
    i = d.find('MIElementClick')
print(d[i-200:i+16000])
