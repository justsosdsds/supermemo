# -*- coding: utf-8 -*-
"""Assert that the uElWind.pas diff contains nothing but forwarders."""
lines = open(r'F:\Projects\逆向\work\elwind.diff', encoding='utf-8').read().split('\n')
adds = [l[1:] for l in lines if l.startswith('+') and not l.startswith('+++')]
dels = [l[1:] for l in lines if l.startswith('-') and not l.startswith('---')]
print('added', len(adds), 'deleted', len(dels))
bad = []
for l in adds:
    t = l.strip()
    if t.startswith('if ElWindEditRun(Self, FCollection, FCurrentSlot,'):
        continue
    if t == 'RefreshAfterEdit;':
        continue
    if t.startswith('WiredAction(Sender,'):
        continue
    if t == 'smelwindedit;':
        continue
    if t == 'smcomponwr, smtextreg, smwrite, smelwindlearn, smelwindfmt,':
        continue
    bad.append(l)
badd = []
for l in dels:
    t = l.strip()
    if t.startswith('DispatchAction(Sender,'):
        continue
    if t == 'smcomponwr, smtextreg, smwrite, smelwindlearn, smelwindfmt;':
        continue
    badd.append(l)
print('unexpected added:', len(bad))
for b in bad[:20]:
    print('  +', b)
print('unexpected deleted:', len(badd))
for b in badd[:20]:
    print('  -', b)
print('forwarder count =', sum(1 for l in adds if 'ElWindEditRun' in l))
