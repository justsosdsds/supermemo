import re, sys
b = open(r'C:\supermemo\sm19.exe', 'rb').read()

words = ['Author', 'Journal', 'Publisher', 'ISBN', 'ISSN', 'Pages', 'Volume', 'Issue',
         'Year', 'Citation', 'Bibliography', 'reference', 'Reference', 'REFERENCE',
         'Source', 'Comment', 'Title', 'Link']
print('=== ASCII occurrences (word, offsets) ===')
for w in words:
    hits = [m.start() for m in re.finditer(re.escape(w).encode(), b)]
    if hits:
        print('%-14s %6d  %s' % (w, len(hits), ', '.join(hex(h) for h in hits[:12])))
print('=== UTF-16 occurrences ===')
for w in words:
    pat = w.encode('utf-16-le')
    hits = [m.start() for m in re.finditer(re.escape(pat), b)]
    if hits:
        print('%-14s %6d  %s' % (w, len(hits), ', '.join(hex(h) for h in hits[:12])))
