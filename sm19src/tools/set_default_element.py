"""Point collection.ini's Default Element at a slot so the ORIGINAL SuperMemo
shows that element at startup (it opens the root concept otherwise).

usage: python tools/set_default_element.py <copy-dir> <slot>
"""
import io
import os
import re
import sys

coll = os.path.abspath(sys.argv[1])
slot = sys.argv[2] if len(sys.argv) > 2 else '4'
ini = os.path.join(coll, 'collection.ini')
data = io.open(ini, 'rb').read().decode('latin-1')
data, n = re.subn(r'Default Element=\d+', 'Default Element=' + slot, data)
io.open(ini, 'wb').write(data.encode('latin-1'))
print('collection.ini: Default Element -> %s (%d substitution(s))' % (slot, n))
