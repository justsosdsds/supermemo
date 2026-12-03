import sys, io, re
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')
p = r'F:\Projects\逆向\sm19src\units\uAnalysisDlg.pas'
d = open(p, encoding='utf-8', errors='replace').read()
for name in ['procedure AnaLoadElements', 'procedure AnaHistOf', 'procedure AnaAFHist',
             'procedure AnaIvalHist', 'procedure AnaRepHist', 'procedure AnaStabCurve',
             'procedure AnaRecallCurve', 'function AnaExportCsv']:
    i = d.find(name)
    if i < 0:
        print('MISSING', name); continue
    # find next 'procedure ' or 'function ' at column 0
    m = re.search(r'\n(procedure|function) ', d[i+10:])
    j = i + 10 + (m.start() if m else 4000)
    seg = d[i:j]
    seg = '\n'.join(l for l in seg.splitlines() if len(l) < 400)
    print('='*25, name)
    print(seg[:4000])
    print()
