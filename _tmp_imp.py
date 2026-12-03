import sys, io, re, os
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')
base = r'F:\Projects\逆向\sm19src\units'

def dump(name, needles, before=0, after=3500):
    p = os.path.join(base, name + '.pas')
    d = open(p, encoding='utf-8', errors='replace').read()
    for needle in needles:
        i = d.find(needle)
        print('='*30, name, '::', needle, '(idx', i, ')')
        if i < 0:
            continue
        seg = d[max(0,i-before):i+after]
        seg = '\n'.join(l for l in seg.splitlines() if len(l) < 300)
        print(seg)
        print()

dump('uImportTXTDlg', ['function ParseRecords', 'procedure TImportTXTDlg.OKBtnClick'], after=3200)
dump('uImportMailDlg', ['function ParseMailFile', 'procedure TImportMailDlg.ImportOne'], after=3000)
