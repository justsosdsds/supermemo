# -*- coding: utf-8 -*-
"""Locate each toolbar button-name string inside the original payload exe and
classify its home region (.rsrc/DFM vs code/.text vs .data). Purpose: confirm the
buttons are defined in the DFM resource (not assembled by a code loop whose string
literals would sit in .text). Also scan for TToolButton.Create-style dynamic
construction evidence (a button factory loop would reference TToolButton RTTI in
.text near a Create call).
"""
import struct, os, re, json

P = r'F:\Projects\逆向\extracted\SuperMemo19_payload.exe'
data = open(P, 'rb').read()

pe = struct.unpack_from('<I', data, 0x3C)[0]
nsec = struct.unpack_from('<H', data, pe + 6)[0]
optsize = struct.unpack_from('<H', data, pe + 20)[0]
secoff = pe + 24 + optsize
secs = []
for i in range(nsec):
    o = secoff + i * 40
    name = data[o:o + 8].rstrip(b'\0').decode('latin1')
    vsz, va, rsz, ra = struct.unpack_from('<IIII', data, o + 8)
    secs.append((name, ra, rsz, va, vsz))

def region(off):
    for name, ra, rsz, va, vsz in secs:
        if ra <= off < ra + rsz:
            return name
    return '?'

BUTTONS = ['PickCollection','ContentsBtn','SearchBtn','BackBtn','ForwardBtn','HistoryBtn',
           'HomeB','PElementB','ParentB','NElementB','EndB','FindBtn','ReplaceBtn',
           'ReferenceBtn','ToolsBtn','MailBtn','CommanderBtn','DownloadBtn','LayoutsBtn',
           'HelpBtn','LinkConceptBtn','DefaultConceptBtn','ConceptEdit',
           'ComputePasswordBtn','Test','ToolButton25','CaptionPanel',
           'Stop','AddNoteBtn','PasteArticleBtn','ExtractButton','ClozeButton',
           'PriorityBtn','ForceRepetitionBtn','NextRepDate','Done','ApplyTemplateBtn',
           'FontBtn','PlainTextBtn','EditBtn','DuplicateBtn','CopyBtn','PasteBtn',
           'ImportBtn','EditFileBtn','LearnBarHelp','NavBar','LearnBar',
           'TToolButton','TToolBar']

out = []
out.append('=== button-name string locations in SuperMemo19_payload.exe ===')
out.append('sections: ' + ', '.join('%s@0x%x' % (n, ra) for n, ra, rsz, va, vsz in secs))
out.append('')
for b in BUTTONS:
    pat = b.encode('ascii')
    offs = []
    start = 0
    while True:
        i = data.find(pat, start)
        if i < 0:
            break
        offs.append(i)
        start = i + 1
    regs = {}
    for i in offs:
        r = region(i)
        regs.setdefault(r, []).append(i)
    regstr = ', '.join('%s x%d' % (r, len(v)) for r, v in sorted(regs.items()))
    out.append('%-20s total=%-3d regions={%s}' % (b, len(offs), regstr))

# crude dynamic-construction signal: count occurrences of 'TToolButton' and 'TToolBar'
out.append('')
out.append('=== class-name string counts (RTTI lives in code, DFM refs in .rsrc) ===')
for cls in ['TToolButton', 'TToolBar', 'TToolButtonClass', 'CreateControl', 'TControl.Create']:
    pat = cls.encode('ascii')
    offs = []
    start = 0
    while True:
        i = data.find(pat, start)
        if i < 0:
            break
        offs.append(i); start = i + 1
    regs = {}
    for i in offs:
        regs.setdefault(region(i), []).append(i)
    out.append('%-18s total=%-3d regions={%s}' % (cls, len(offs),
        ', '.join('%s x%d' % (r, len(v)) for r, v in sorted(regs.items()))))

txt = '\n'.join(out)
open(r'F:\Projects\逆向\work\toolbar\strloc.txt', 'w', encoding='utf-8').write(txt + '\n')
print(txt)
