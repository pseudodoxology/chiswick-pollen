"""Check a built site before it is deployed. Run by tools/deploy.ps1:

    python tools/checksite.py <publish folder>

Exits non-zero, listing every problem, if any of these fails:

  links     every link from one page of the site to another, and every
            #fragment, lands on a file that exists and an id that is on it;
  xrefs     no page still prints an unresolved cross-reference ("??", from
            @xref into a page that had not been built: render again);
  feed      feed.xml is well-formed XML, every item has its title, link,
            guid, date and full text, and the full text has no relative
            links (a feed reader would resolve them against the wrong site);
  sitemap   sitemap.xml is well-formed and every page it lists exists;
  books     every .epub is a zip whose first entry is an uncompressed
            "mimetype" saying application/epub+zip, with a package file;
            every .pdf begins %PDF.

Pollen's own `raco pollen render --dry-run` only lists the sources it would
render, stale or not, so it cannot catch any of this.
"""
import sys, os, re, zipfile
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from urllib.parse import urlsplit, unquote

# The site's address, from config.rkt: deploy.ps1 passes it as the second
# argument. Links to it are checked as links within the site.
SITE = sys.argv[2].rstrip("/") if len(sys.argv) > 2 else ""


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids, self.links, self.unresolved = set(), [], 0

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if a.get("id"):
            self.ids.add(a["id"])
        if tag == "a" and a.get("name"):
            self.ids.add(a["name"])
        for k in ("href", "src"):
            if a.get(k):
                self.links.append((tag, k, a[k]))
        if "xref-unresolved" in (a.get("class") or "").split():
            self.unresolved += 1


def parse(path):
    p = Page()
    with open(path, encoding="utf-8") as f:
        p.feed(f.read())
    return p


def internal(url):
    """The (path, fragment) of a link into the site, or None for one out of it."""
    parts = urlsplit(url)
    if parts.scheme in ("mailto", "tel", "data", "javascript"):
        return None
    if parts.scheme or parts.netloc:
        if (parts.scheme + "://" + parts.netloc) != SITE:
            return None
    return unquote(parts.path), parts.fragment


def main(root):
    problems = []
    pages = {}
    for dirpath, _, files in os.walk(root):
        for f in files:
            if f.endswith(".html"):
                full = os.path.join(dirpath, f)
                pages[os.path.relpath(full, root).replace(os.sep, "/")] = parse(full)

    # links and xrefs
    for name, page in sorted(pages.items()):
        if page.unresolved:
            problems.append(f"{name}: {page.unresolved} unresolved cross-reference(s) (render again)")
        base = os.path.dirname(name)
        for tag, attr, url in page.links:
            hit = internal(url)
            if hit is None:
                continue
            path, frag = hit
            if path == "" or path is None:
                target = name
            elif path.startswith("/"):
                target = path.lstrip("/") or "index.html"
            else:
                target = os.path.normpath(os.path.join(base, path)).replace(os.sep, "/")
            if target.endswith("/") or target == ".":
                target = (target.rstrip("/") + "/index.html").lstrip("/")
            if not os.path.exists(os.path.join(root, target)):
                # a server may serve /labor as labor.html
                if os.path.exists(os.path.join(root, target + ".html")):
                    target = target + ".html"
                else:
                    problems.append(f"{name}: {attr}={url!r} -> no file {target}")
                    continue
            if frag and target.endswith(".html"):
                if frag not in pages[target].ids:
                    problems.append(f"{name}: {url!r} -> no id {frag!r} on {target}")

    # feed
    feed = os.path.join(root, "feed.xml")
    if os.path.exists(feed):
        try:
            tree = ET.parse(feed)
            C = "{http://purl.org/rss/1.0/modules/content/}encoded"
            items = list(tree.getroot().iter("item"))
            if not items:
                problems.append("feed.xml: no items")
            for it in items:
                title = (it.findtext("title") or "?")[:40]
                for k in ("title", "link", "guid", "pubDate"):
                    if not (it.findtext(k) or "").strip():
                        problems.append(f"feed.xml: item {title!r} has no {k}")
                body = it.findtext(C) or ""
                if not body.strip():
                    problems.append(f"feed.xml: item {title!r} has no full text")
                for u in re.findall(r'(?:href|src)="([^"]+)"', body):
                    if not re.match(r"^([a-zA-Z][a-zA-Z0-9+.-]*:|#)", u):
                        problems.append(f"feed.xml: item {title!r} has a relative link {u!r}")
        except ET.ParseError as e:
            problems.append(f"feed.xml: not well-formed XML: {e}")
    else:
        problems.append("feed.xml is missing")

    # sitemap
    sm = os.path.join(root, "sitemap.xml")
    if os.path.exists(sm):
        try:
            ns = "{http://www.sitemaps.org/schemas/sitemap/0.9}"
            for loc in ET.parse(sm).getroot().iter(ns + "loc"):
                hit = internal(loc.text or "")
                path = (hit[0] if hit else "").lstrip("/") or "index.html"
                if not os.path.exists(os.path.join(root, path)):
                    problems.append(f"sitemap.xml: lists {loc.text}, which is not built")
        except ET.ParseError as e:
            problems.append(f"sitemap.xml: not well-formed XML: {e}")

    # books
    for dirpath, _, files in os.walk(root):
        for f in files:
            full = os.path.join(dirpath, f)
            if f.endswith(".epub"):
                try:
                    with zipfile.ZipFile(full) as z:
                        first = z.infolist()[0]
                        if (first.filename != "mimetype" or first.compress_type != zipfile.ZIP_STORED
                                or z.read("mimetype") != b"application/epub+zip"):
                            problems.append(f"{f}: mimetype is not the first, uncompressed entry")
                        if not any(n.endswith(".opf") for n in z.namelist()):
                            problems.append(f"{f}: no package (.opf) file")
                except zipfile.BadZipFile:
                    problems.append(f"{f}: not a zip file")
            elif f.endswith(".pdf"):
                with open(full, "rb") as fh:
                    if fh.read(5) != b"%PDF-":
                        problems.append(f"{f}: does not begin %PDF- (an HTML render named .pdf?)")

    print(f"checked {len(pages)} pages")
    for p in problems:
        print("  PROBLEM", p)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
