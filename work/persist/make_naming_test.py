"""Naming experiment: which elements\\<n>.HTM does the stock build read?

Works on a throw-away copy (EX_PERSIST2) built from the post-edit EX_PERSIST, so
each candidate body file carries a unique marker.
"""
import os, shutil, sys

SRC = r'C:\supermemo\systems\EX_PERSIST'
DST = r'C:\supermemo\systems\EX_PERSIST2'

def main():
    if os.path.isdir(DST):
        shutil.rmtree(DST)
    shutil.copytree(SRC, DST)
    el = os.path.join(DST, 'elements')
    base = open(os.path.join(el, '1.HTM'), 'rb').read()
    print('base body (1.HTM):', base)
    variants = {}
    for n in (1, 2, 3, 4, 5):
        data = base.replace(b'AAA', b'AAA%d' % n)
        variants[n] = data
        with open(os.path.join(el, '%d.HTM' % n), 'wb') as fh:
            fh.write(data)
    for n in sorted(variants):
        p = os.path.join(el, '%d.HTM' % n)
        print('%d.HTM len=%d  %r' % (n, os.path.getsize(p), variants[n][:40]))
    print('files now:', sorted(os.listdir(el)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
