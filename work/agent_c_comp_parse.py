import sys, os
sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite as W
for coll in (r'F:\Projects\逆向\work\persist\gen', r'C:\supermemo\systems\EX_PERSIST'):
    print('==', coll)
    comp = W.load(os.path.join(coll, 'info', 'compon.dat'))
    rtx = W.load(os.path.join(coll, 'registry', 'Text.rtx'))
    info = W.load(os.path.join(coll, 'info', 'ElementInfo.dat'))
    texts = {r['id']: r['text'] for r in W.parse_text(rtx)}
    els = W.parse_elements(info)
    for e in els:
        if e['compon_pos'] < 0:
            continue
        grp = [b for b in W.component_blocks(comp) if b['pos'] == e['compon_pos']]
        g = grp[0] if grp else None
        print(' slot%d title=%r comp_pos=%d group=%s' % (
            e['slot'], texts.get(e['title_id'], b'')[:40], e['compon_pos'],
            None if not g else ('slot_field=%d count=%d ids=%s' % (g['slot'], g['count'], [c['registry_id'] for c in g['components']]))))
        if g:
            for c in g['components']:
                t = texts.get(c['registry_id'], b'')
                print('    rid=%-3d text=%r' % (c['registry_id'], t[:90]))
