#!/bin/sh
# Build, test and publish the site (macOS, Linux). Run from anywhere:
#
#     sh tools/build.sh
#
# The same steps as tools/build.ps1; see the comments there.
set -e
cd "$(dirname "$0")/.."

step() { echo "== $1"; shift; "$@" || { echo "FAILED"; exit 1; }; }

step 'unit tests' raco test pollen.rkt lib/render.rkt lib/citeproc.rkt lib/xrefdb.rkt lib/components.rkt lib/bibtex.rkt

publish=$(racket tools/config-value.rkt publish-directory)
site=$(racket tools/config-value.rkt site-url)
[ -n "$publish" ] && [ -n "$site" ] || { echo "FAILED: could not read config.rkt"; exit 1; }

step 'render (1 of 2)' raco pollen render -r . >/dev/null
step 'render (2 of 2)' raco pollen render -r . >/dev/null

for src in *.poly.pm; do
  [ -e "$src" ] || continue
  for t in epub pdf; do
    if grep -q "\"template\.$t\"" "$src"; then
      step "render $t $src" raco pollen render -t "$t" "$src" >/dev/null
    fi
  done
done

step 'feed, sitemap and bibtex' raco pollen render -f feed.xml sitemap.xml works.bib >/dev/null
step 'publish' raco pollen publish . "$publish"
step 'stamp assets' python3 tools/stampassets.py "$publish"

stray=$(find "$publish" -type f \( -name '*.pm' -o -name '*.pp' -o -name '*.p' -o -name '*.rkt' -o -name '*.rktd' \
        -o -name '*.csl' -o -name '*.ltx' -o -name '*.py' -o -name '*.ps1' -o -name '*.sh' -o -name '*.md' \))
[ -z "$stray" ] || { echo "FAILED: source files in the publish folder:"; echo "$stray"; exit 1; }

step 'check site' python3 tools/checksite.py "$publish" "$site"
step 'check bibtex' python3 tools/checkbib.py "$publish"
echo "done: $publish"
