import sys, io, os
sys.stdout = io.TextIOWrapper(sys.stdout.buffer, encoding='utf-8', errors='replace')
base = r'F:\Projects\逆向\sm19src\units'
names = ['uAnalysisDlg','uFileBrowser','uImportTXTDlg','uImportMailDlg','uLayoutDlg',
         'uLocalizationDlg','uTranslationDlg','uImgScaler','uImgDown','uChangeCompSize',
         'uTileDlg','uAlignDlg','uCommanderDlg','uURLOpenDlg','uChoicesDlg','uChecksDlg',
         'uInputDlg','uMsgDialog','uInfoDialog']
for n in names:
    p = os.path.join(base, n + '.pas')
    if not os.path.exists(p):
        print('#'*30, n, 'MISSING')
        continue
    txt = open(p, encoding='utf-8', errors='replace').read()
    lines = txt.splitlines()
    # strip the giant glyph lines
    out = []
    for ln in lines:
        if len(ln) > 300:
            ln = ln[:120] + ' ...[GEO]'
        out.append(ln)
        if len(out) >= 45:
            break
    print('#'*30, n, f'({len(txt)} chars)')
    print('\n'.join(out))
    print()
