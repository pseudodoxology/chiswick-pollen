# Chiswick Pollen

A [Pollen](https://docs.racket-lang.org/pollen/) project for publishing
scholarly essays and a blog as a static website, with PDFs and e-books built
from the same sources. It gives you:

- **Numbered notes**, shown in a side pane, inline, as tooltips or as endnotes
  (the reader chooses), and as real footnotes in the PDF and the EPUB.
- **Chicago citations** from a BibTeX/biblatex file, through pandoc's citeproc:
  a full note the first time, a short form after, and a Works Cited list.
- **Cross-references** to notes, sections and figures (`@xref`), within a page
  and between pages, resolved in two passes as LaTeX does.
- **An index** of names and subjects gathered from every page (`@idx`), and a
  printed index in the PDF.
- **A blog**: a dated list, previous/next links, an RSS feed with each post's
  full text, a sitemap, and a "Referred to in" list on each post.
- **A site-wide bibliography** page and a clean BibTeX download, which never
  copies private fields (file paths, abstracts, notes) out of your working
  `.bib`.
- **A typographic design** after Victorian private-press books: woodcut
  initials, headpieces and tailpieces from an 1844 Chiswick Press book, red
  rubrication, light and dark modes.

The example site in this repository shows all of it: two blog posts, an essay
built as a web page, PDF and EPUB, an index and a bibliography.

## The one rule

Every fact that more than one output needs (a note's number, a
cross-reference's number, a citation's text) is computed **once**, in
`pollen.rkt`, and handed to every renderer. The renderers in `lib/render.rkt`
choose markup; they never choose content. So the web page, the PDF and the
e-book cannot disagree about which note is which. The same goes for settings:
the site's name and address are written once, in `config.rkt`.

## Requirements

- [Racket](https://racket-lang.org) 8.9 or later, and Pollen:
  `raco pkg install pollen`
- [pandoc](https://pandoc.org) 3 or later, for citations and e-books
- A TeX distribution with `pdflatex`, `makeindex` and `bibtex` (TeX Live or
  MiKTeX), for the PDFs and for checking the BibTeX download
- Optional: `pdftotext` (Poppler), for the PDF checks in `tests/test-features.rkt`

Everything else, the build and its checks included, is Racket.

## Getting started

1. Set your name, your site's address and your bibliography in `config.rkt`.
2. Build:

   ```sh
   racket tools/build.rkt
   ```

   The build runs the unit tests, renders the site twice with
   `raco pollen render` (so cross-references between pages settle), publishes
   it with `raco pollen publish` to `publish-folder` (beside the project by
   default), and checks what was published (`tools/check.rkt`): no source file
   got in; every internal link and `#fragment` lands; no unresolved reference;
   every stylesheet and script stamp matches the published file; the feed,
   sitemap, e-books and PDFs are sound; and the BibTeX download is valid BibTeX
   with public fields only. Any failure stops the build.

3. Upload the published folder to any static host.

While writing, `raco pollen start` serves the project with live rendering, at
http://localhost:8088. Look at pages through it (or any local server), not by
opening the files: the ornaments are CSS masks, which browsers do not load
from `file://`.

## How it uses Pollen

The build is Pollen's own commands; the rest is Pollen's extension points.

- **`raco pollen render` builds it.** A directory render builds every page in
  `index.ptree`, the stylesheet, the feed, the sitemap and the BibTeX file.
  The e-books and PDFs are `raco pollen render -t epub …` and `-t pdf …`, for
  the sources `book-builds` (pollen.rkt) names from each page's `template`
  list. Each format needs a run of its own: Pollen compiles a poly source once
  per run, for whichever target asks first, and hands every later target that
  same doc, so a PDF rendered in the web pages' run would get the HTML.
- **A custom renderer.** `lib/renderer.rkt` is set as
  `setup:external-renderer`. Pollen's own `render` builds every page in a
  fresh namespace, loading `pollen.rkt`, its libraries and the template again
  each time; this keeps them loaded for the whole run. The output is the same,
  byte for byte, and comes back as bytes with LF line ends, so a site built on
  Windows is identical to one built on Linux.
- **No render cache.** With the custom renderer, drawing a page from its
  compiled doc is quicker than fetching it from Pollen's render cache, so the
  render cache is off (`render-cache-active`), and the feed, sitemap and BibTeX
  file, which read other pages, can never be stale. Compiled docs are still
  cached, keyed on the files in the setup module's `cache-watchlist`.
- **The PDF is a template.** `template.pdf.p` is one line: the LaTeX the `.ltx`
  target makes, typeset by `lib/typeset.rkt` (pdflatex, makeindex, pdflatex).
- **Asset stamps.** Stylesheet and script links carry a hash of the file
  (`asset-url`), which first asks Pollen to bring `styles.css` up to date: a
  directory render does not build the stylesheet before the pages.

## Writing

Sources use `@` as the command character, not Pollen's usual `◊`. Every tag is
listed in [TAGS.md](TAGS.md). In brief:

```racket
#lang pollen

@define-meta[page-title]{On Footnotes}
@(define-meta template (list "template-essay.html" "template.epub"))
@define-meta[date]{2026-01-10}
@define-meta[summary]{One sentence for the blog list, the feed and link previews.}

A claim.@note[#:label "fn:claim"]{@cite["Grafton1997-cj" #:at "1--33"].}
As @xref["fn:claim"] says, @idx["Grafton, Anthony"]{Grafton} …
```

- A page becomes a **blog post** by being nested under `writing.html` in
  `index.ptree`, and by having a `date`.
- A source named `name.poly.pm` can build several targets. Its `template` meta
  lists them: `template-essay.html` (the web page), `template.epub`,
  `template.ltx` and `template.pdf`.
- An unknown tag is an **error**, not a silently invented one
  (`allow-unbound-ids?` is off), so a typo stops the build.

## Layout

| Path | What it is |
|---|---|
| `config.rkt` | Your site's name, address, bibliography and publish folder |
| `pollen.rkt` | The tags, and `root`, which numbers and resolves everything |
| `lib/render.rkt` | The HTML and LaTeX back ends, and the plain HTML for e-books and the feed |
| `lib/citeproc.rkt` | The one citation formatter (pandoc + CSL) |
| `lib/xrefdb.rkt` | What each page records for the others: labels, links, index entries, works |
| `lib/bibtex.rkt` | The public BibTeX export |
| `lib/components.rkt` | Lets an element's CSS sit beside the code that draws it |
| `lib/preamble.rkt` | The LaTeX preamble for PDFs |
| `lib/typeset.rkt` | LaTeX to PDF |
| `lib/renderer.rkt` | Pollen's custom renderer |
| `styles.css.pp` | The stylesheet |
| `js/essay.js`, `js/theme.js` | Note modes, notes search, light/dark |
| `template*.p` | Page, essay, LaTeX, PDF and EPUB templates |
| `index.ptree` | Every page, and the navigation |
| `feed.xml.pp`, `sitemap.xml.pp`, `works.bib.pp`, `robots.txt.pp` | Generated files |
| `tools/build.rkt`, `tools/check.rkt` | The build, and the checks it runs on what it published |
| `tests/` | Regression tests on fixture pages |

## Tests

```sh
raco test pollen.rkt lib     # unit tests; the build runs these first
raco test tests              # fixture pages rendered from a clean cache: slower
```

`tests/test-features.rkt` checks sections, figures, the index, every kind of
cross-reference and the e-book; `tests/test-bibnote.rkt` checks the note on
sources.

## Notes and caveats

- Build **serially**. Pollen's parallel rendering (`-j`, `-p`) can corrupt its
  cache on synced folders (OneDrive, Dropbox) while still exiting 0.
- A page that refers to another page reads that page's record in `xref/`,
  written when that page was last rendered; this is why the build renders
  twice. A record whose page has been deleted is ignored.
- The contact form tag (`@contact-form`) needs a form handler on your server;
  the static site cannot receive a POST by itself.

## Credits

- Citation style: `lib/chicago-notes-bibliography-classic.csl`, from the
  [Citation Style Language](https://citationstyles.org) project, licensed
  CC BY-SA 3.0 (see the file's header).
- Decorated initials (`images/initials/`): drawn with
  [Initialis](https://github.com/azlen/initialis) (MIT licence) in IM Fell
  French Canon (SIL Open Font Licence).
- Headpieces and tailpieces (`images/ornaments/willoughby-*.png`): from *The
  Diary of Lady Willoughby* (Chiswick Press, 1844; scanned from the 1873
  reprint), public domain.
- The knot chain (`images/ornaments/fell-knot*.png`): rendered from IM Fell
  Flowers 2 by Igino Marini (SIL Open Font Licence).
- The leaf chain (`images/ornaments/caslon-leafchain-*.png`): from a Caslon
  flower plate, public domain.
- Fonts are loaded from Google Fonts: IM Fell Double Pica, Libre Caslon Text
  and Libre Caslon Display (SIL Open Font Licence).

## Licence

The code is released under the MIT licence (see [LICENSE](LICENSE)). The
images and the CSL style keep the licences given under Credits.
