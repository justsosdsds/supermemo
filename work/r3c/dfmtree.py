import re, sys, os

def tree(path, filt=None, maxdepth=99):
    lines = open(path, encoding='latin1', errors='replace').read().splitlines()
    depth = -1
    for n, line in enumerate(lines):
        m = re.match(r'^(\s*)object (\w+): (\w+)', line)
        if m:
            depth = len(m.group(1)) // 2
            name, cls = m.group(2), m.group(3)
            if depth <= maxdepth:
                print('%4d %s%s: %s' % (n+1, '  ' * depth, name, cls))
            continue
        m2 = re.match(r'^(\s*)(Caption|ShortCut|Hint|Text|Items\.Strings) = (.*)', line)
        if m2 and depth <= maxdepth:
            d = len(m2.group(1)) // 2
            if d >= depth:
                print('       %s%s = %s' % ('  ' * d, m2.group(2), m2.group(3)[:100]))

if __name__ == '__main__':
    path = sys.argv[1]
    md = int(sys.argv[2]) if len(sys.argv) > 2 else 99
    tree(path, maxdepth=md)
