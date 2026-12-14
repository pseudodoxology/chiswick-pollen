"""stampassets.py PUBLISH_DIR -- give every page the current version of each asset link.

Pages link their stylesheet and scripts as "styles.css?v=NNN" so that a browser
holding an old copy fetches the new one (pollen.rkt, asset-url). The number is
written when a page is rendered, but Pollen re-renders only the pages whose own
source changed: after a stylesheet-only change most pages kept the old number,
and browsers went on using their cached old stylesheet under that old address.

This runs on the published copy, after `raco pollen publish`, and rewrites every
"<asset>?v=..." in every HTML file to a hash of that asset's published contents.
The stamp now changes exactly when the file does, whichever pages were rendered.
"""
import hashlib, re, sys
from pathlib import Path

publish = Path(sys.argv[1])
stamps = {}

def stamp(rel):
    if rel not in stamps:
        f = publish / rel
        stamps[rel] = hashlib.sha1(f.read_bytes()).hexdigest()[:10] if f.exists() else None
    return stamps[rel]

pattern = re.compile(r'((?:\.\./)*)([A-Za-z0-9_./-]+\.(?:css|js))\?v=[0-9A-Za-z]+')
changed = 0
for page in publish.rglob('*.html'):
    text = page.read_text(encoding='utf8')
    def fix(m):
        # resolve the link against the page's folder, then back to a publish-relative path
        rel = (page.parent / (m.group(1) + m.group(2))).resolve().relative_to(publish.resolve()).as_posix()
        s = stamp(rel)
        return m.group(0) if s is None else '%s%s?v=%s' % (m.group(1), m.group(2), s)
    new = pattern.sub(fix, text)
    if new != text:
        page.write_text(new, encoding='utf8', newline='')
        changed += 1
missing = sorted(k for k, v in stamps.items() if v is None)
if missing:
    print('FAILED: linked but not published: ' + ', '.join(missing))
    sys.exit(1)
print('%d pages stamped; %s' % (changed, ', '.join('%s=%s' % kv for kv in sorted(stamps.items()))))
