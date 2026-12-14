"""checkbib.py PUBLISH_DIR -- check the public BibTeX download before a deploy.

Runs BibTeX itself (style plain, \\nocite{*}) over works.bib in a
scratch folder and fails on any error or warning, then checks that
  - the file has exactly the works the Bibliography page lists,
  - every key is unique,
  - no field outside lib/bibtex.rkt's list got through: file paths, abstracts and
    the working file's own notes stay private (the public note is generated).
"""
import re, shutil, subprocess, sys, tempfile
from pathlib import Path

ALLOWED = {"author", "editor", "note", "key", "title", "booktitle", "journal", "edition",
           "series", "volume", "number", "pages", "publisher", "address", "year", "month",
           "isbn", "issn", "doi", "url"}
TYPES = {"book", "article", "incollection", "inbook", "phdthesis", "mastersthesis",
         "inproceedings", "proceedings", "techreport", "unpublished", "misc", "manual", "booklet"}

def fail(msg):
    print("FAILED:", msg)
    sys.exit(1)

def main():
    publish = Path(sys.argv[1])
    bib = publish / "works.bib"
    if not bib.exists():
        fail(f"{bib} is missing")
    text = bib.read_text(encoding="utf8")

    entries = re.findall(r"^@(\w+)\{([^,\s]+),", text, re.M)
    keys = [k for _, k in entries]
    if not keys:
        fail("no entries")
    if len(keys) != len(set(keys)):
        fail("duplicate keys: " + ", ".join(sorted({k for k in keys if keys.count(k) > 1})))
    bad_types = sorted({t for t, _ in entries if t not in TYPES})
    if bad_types:
        fail("non-BibTeX entry types: " + ", ".join(bad_types))
    fields = set(re.findall(r"^\s+(\w+)\s*=", text, re.M))
    if fields - ALLOWED:
        fail("fields outside the public list: " + ", ".join(sorted(fields - ALLOWED)))

    page = (publish / "bibliography.html").read_text(encoding="utf8")
    listed = page.count('class="bib-entry"')
    if listed != len(keys):
        fail(f"the Bibliography page lists {listed} works, the BibTeX file {len(keys)}")

    exe = shutil.which("bibtex")
    if not exe:
        fail("bibtex is not on PATH (MiKTeX's miktex\\bin\\x64)")
    with tempfile.TemporaryDirectory() as d:
        shutil.copy(bib, Path(d) / "check.bib")
        (Path(d) / "check.aux").write_text(
            "\\relax\n\\citation{*}\n\\bibstyle{plain}\n\\bibdata{check}\n", encoding="utf8")
        r = subprocess.run([exe, "check"], cwd=d, capture_output=True, text=True,
                           encoding="utf8", errors="replace")
        blg = (Path(d) / "check.blg").read_text(encoding="utf8", errors="replace") \
            if (Path(d) / "check.blg").exists() else r.stdout
        bbl = (Path(d) / "check.bbl").read_text(encoding="utf8", errors="replace") \
            if (Path(d) / "check.bbl").exists() else ""
    # An anonymous work (no author or editor) carries a key for sorting, and
    # the plain style still warns that it has no names: that one is expected.
    keyed = set(re.findall(r"^@\w+\{([^,\s]+),(?:(?!\n@).)*?^\s+key\s*=", text, re.M | re.S))
    problems = [l for l in blg.splitlines()
                if re.search(r"error message|^Warning--|I was expecting|I'm skipping", l)
                and not (re.match(r"Warning--empty author and editor in (\S+)", l)
                         and re.match(r"Warning--empty author and editor in (\S+)", l).group(1) in keyed)]
    if r.returncode not in (0, 1) or problems:
        fail("BibTeX:\n  " + "\n  ".join(problems or [r.stdout, r.stderr]))
    made = bbl.count("\\bibitem")
    if made != len(keys):
        fail(f"BibTeX formatted {made} of {len(keys)} entries")
    print(f"works.bib: {len(keys)} entries, valid BibTeX, public fields only")

main()
