# -*- coding: utf-8 -*-
"""Make an isolated, uniquely-named copy of a SuperMemo collection.

  python mk_copy.py <src_coll> <dst_coll> [--reset]

Rules enforced here (the two incidents that motivated them):
  * dst must not live under C:\\supermemo\\systems
  * dst basename must not collide with any REGISTERED collection
    (C:\\supermemo\\systems\\*.Kno basenames + supermemo.ini Collection/SystemN values),
    otherwise the original silently opens the registered collection instead
  * both the folder AND <name>.Kno are copied
  * every path inside dst\\collection.ini that points at the source is rewritten to
    point at the copy (so a report/subset round-trip can never write into
    C:\\supermemo\\systems)
"""
import os
import re
import shutil
import sys

SYSTEMS = r'C:\supermemo\systems'
INI_GLOBAL = r'C:\supermemo\bin\supermemo.ini'


def registered_names():
    names = set()
    if os.path.isdir(SYSTEMS):
        for f in os.listdir(SYSTEMS):
            if f.lower().endswith('.kno'):
                names.add(f[:-4].lower())
    if os.path.isfile(INI_GLOBAL):
        txt = open(INI_GLOBAL, 'rb').read().decode('latin-1', 'replace')
        for m in re.finditer(r'(?im)^\s*(?:Collection|System\d*)\s*=\s*(.+?)\s*$', txt):
            names.add(os.path.basename(m.group(1).strip().replace('/', '\\')).lower())
    return names


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    src = os.path.abspath(argv[1]).rstrip('\\')
    dst = os.path.abspath(argv[2]).rstrip('\\')
    reset = '--reset' in argv

    leaf = os.path.basename(dst)
    if not os.path.isdir(src):
        raise SystemExit('source missing: %s' % src)
    if dst.lower().startswith(SYSTEMS.lower() + '\\'):
        raise SystemExit('refusing: destination under %s' % SYSTEMS)
    if leaf.lower() in registered_names():
        raise SystemExit('refusing: basename %r collides with a REGISTERED collection' % leaf)
    if not os.path.isfile(os.path.join(src, 'info', 'ElementInfo.dat')):
        raise SystemExit('source does not look like a collection: %s' % src)

    if os.path.isdir(dst):
        if not reset:
            raise SystemExit('destination exists (use --reset): %s' % dst)
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    src_kno, dst_kno = src + '.Kno', dst + '.Kno'
    if os.path.isfile(src_kno):
        shutil.copy2(src_kno, dst_kno)
    if os.path.isfile(src + '.kno'):
        shutil.copy2(src + '.kno', dst_kno)

    # rewrite absolute paths inside collection.ini that point at the source
    ini = os.path.join(dst, 'collection.ini')
    npath = 0
    if os.path.isfile(ini):
        raw = open(ini, 'rb').read()
        txt = raw.decode('latin-1')
        pat = re.compile(re.escape(src), re.I)
        txt2, npath = pat.subn(lambda _m: dst, txt)
        # also redirect ANY other path under C:\supermemo\systems into our copy
        # (e.g. the memorised "last subset folder"); a copy is disposable, the
        # originals are not
        pat2 = re.compile(r'[A-Za-z]:\\supermemo\\systems\\([^"\r\n]*)', re.I)
        txt2, npath2 = pat2.subn(lambda m: os.path.join(dst, m.group(1)), txt2)
        npath += npath2
        if txt2 != txt:
            open(ini, 'wb').write(txt2.encode('latin-1'))

    total = sum(len(f) for _dp, _dn, f in os.walk(dst))
    print('copied %s -> %s (%d files, %d path rewrites in collection.ini)'
          % (src, dst, total, npath))
    print('kno: %s' % ('copied' if os.path.isfile(dst_kno) else 'MISSING'))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
