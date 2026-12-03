import sys, io, re
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')
p = r'F:\Projects\逆向\sm19src\units\uAnalysisDlg.pas'
d = open(p, encoding='utf-8', errors='replace').read()
lines = [l for l in d.splitlines() if len(l) < 400]
txt = '\n'.join(lines)
# print procedure headers and key strings
print('--- procedures ---')
for m in re.finditer(r'(?m)^(procedure|function)\s+[\w.]+[^;]*;', txt):
    print(m.group(0))
print('\n--- string literals of interest ---')
for m in re.finditer(r"'([^']{4,90})'", txt):
    s = m.group(1)
    if any(k in s.lower() for k in ['dupl','orphan','stale','health','anomal','verif','check','ambig','leech','outstand','retention','matrix','curve','tab','knowledge']):
        print(repr(s))
