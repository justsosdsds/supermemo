# -*- coding: utf-8 -*-
"""Move the SweepUnwired nested procedure above the function's outer `begin`
(the first patch dropped it inside the body, which is illegal)."""
import io
import re

P = r'F:\Projects\逆向\sm19src\units\uSMMain.pas'
s = io.open(P, encoding='utf-8', errors='surrogateescape').read()

pat = re.compile(r"\nbegin\n(  \{[^\n]*\n)  procedure SweepUnwired")
m = pat.search(s)
assert m, 'pattern not found'
s = s[:m.start()] + "\n" + m.group(1) + "  procedure SweepUnwired" + s[m.end():]
io.open(P, 'w', encoding='utf-8', errors='surrogateescape').write(s)
print('moved SweepUnwired above the outer begin')
