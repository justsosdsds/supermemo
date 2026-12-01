# -*- coding: utf-8 -*-
"""Extract ASCII + UTF-16LE strings mentioning a pattern from sm19.exe."""
import re
import sys

EXE = r'C:\supermemo\sm19.exe'


def strings(buf, minlen=4):
    # ASCII
    for m in re.finditer(rb'[\x20-\x7e]{%d,}' % minlen, buf):
        yield m.start(), 'ascii', m.group().decode('latin-1')
    # UTF-16LE
    for m in re.finditer((rb'(?:[\x20-\x7e]\x00){%d,}' % minlen), buf):
        try:
            s = m.group().decode('utf-16-le')
        except UnicodeDecodeError:
            continue
        yield m.start(), 'utf16', s


def main():
    pat = sys.argv[1] if len(sys.argv) > 1 else 'ordinal'
    lim = int(sys.argv[2]) if len(sys.argv) > 2 else 200
    buf = open(EXE, 'rb').read()
    rx = re.compile(pat, re.I)
    n = 0
    seen = set()
    for off, kind, s in strings(buf):
        if not rx.search(s):
            continue
        if (kind, s) in seen:
            continue
        seen.add((kind, s))
        n += 1
        if n > lim:
            break
        print('%-8d %-6s %s' % (off, kind, s))
    print('-- %d hits' % n)


if __name__ == '__main__':
    main()
