# Tags

Every tag the site's sources can use, with what it does and how to write it.
They are defined in `pollen.rkt`, and drawn by `lib/render.rkt` (web page, PDF, EPUB).

The command character here is **`@`**, not Pollen's usual `◊`. To type a literal
`@` in text, write `@"@"` (as in `example.org/@"@"name`).

A tag that is not on this list is an **error**, not a new tag: `allow-unbound-ids?`
is off, so a typo such as `@idz` stops the build rather than slipping through.

Contents: [Page set-up (metas)](#page-set-up-metas) · [Text](#text) ·
[Notes, citations and cross-references](#notes-citations-and-cross-references) ·
[Structure](#structure) · [Quotations and verse](#quotations-and-verse) ·
[Figures and images](#figures-and-images) · [Index](#index) ·
[Ordinary pages](#ordinary-pages) · [Generated lists](#generated-lists) ·
[Plain HTML tags](#plain-html-tags-imported-posts) · [Reminders](#reminders)

---

## Page set-up (metas)

Metas are written anywhere in the file (usually at the top) and print nothing.

| Meta | What it does | Example |
|---|---|---|
| `page-title` | The page's title: heading, browser tab, feed, Writing list. May contain `@i` and needs `@title` around mixed text. | `@define-meta[page-title]{@title{Editing the 1887 English @i{Capital}}}` |
| `date` | Publication date, `YYYY-MM-DD`. Makes the page a dated post: date line, headpiece, drop cap, tailpiece, place in the blog. | `@define-meta[date]{2026-12-13}` |
| `summary` | One sentence for the Writing list, the feed and link previews. | `@define-meta[summary]{E. S. Beesly and Frederic Harrison…}` |
| `template` | Which template to use. Essays (with the notes pane) use the essay template. | `@(define-meta template "template-essay.html")` |
| `original` | Marks a post imported from elsewhere: its own typography (spaced em dashes) is kept as published. | `@define-meta[original]{yes}` |
| `draft` | Hides the post from Writing, the feed, the sitemap and previous/next links. Build with `POLLEN=draft` to preview it. | `@define-meta[draft]{yes}` |
| `nav-title` | Shorter name for the top navigation. | `@define-meta[nav-title]{Writing}` |
| `nav-hide` | Keeps the page out of the top navigation. | `@define-meta[nav-hide]{yes}` |

`title` inside a meta: `@title{…}` groups mixed text and tags into one value.

---

## Text

| Tag | What it does | Example |
|---|---|---|
| `@i{…}` | Italic (titles of books, foreign words, emphasis). | `@i{Capital}` |
| `@b{…}` | Bold. | `@b{not}` |
| `@sc{…}` | Small capitals. | `@sc{ms}` |
| `@rubric{…}` | **Rubrication**: the words in red (the site's accent colour; red in the PDF too). | `@rubric{Nota bene}` |
| `@link[#:href "…"]{…}` | A link. | `@link[#:href "https://example.org"]{Example}` |

Paragraphs are made by blank lines; a single line break inside a paragraph is a space.
Quotes, dashes (`--`, `---`) and `...` are set typographically on their own.

---

## Notes, citations and cross-references

| Tag                               | What it does                                                                                                  | Example                                                           |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| `@note{…}`                        | A numbered note (side pane on the web, footnote in the PDF).                                                  | `…in 1871.@note{See Harrison, 12–14.}`                            |
| `@note[#:label "…"]{…}`           | A note that can be referred to with `@xref`.                                                                  | `@note[#:label "fn:asylum"]{…}`                                   |
| `@cite["key"]`                    | A citation, formatted in Chicago style from the bibliography named in `config.rkt`; first use is a full note, later ones short. | `@note{@cite["Harrison1971-ab"]}`                                 |
| `@cite["key" #:at "…"]`           | With a page or locator (`--` becomes an en dash).                                                             | `@cite["Harrison1971-ab" #:at "12--14"]`                          |
| `@cite["key" #:terminal "."]`     | When the citation ends the sentence and needs its full stop.                                                  | `@cite["Groom1999" #:terminal "."]`                               |
| `@nocite["k1" "k2"]`              | Puts works in Works Cited without citing them in a note. Prints nothing.                                      | `@nocite["Davis1989-vw" "Ross1939-bc"]`                           |
| `@xref["label"]`                  | "note 32", "section II", "figure 1", worked out and linked.                                                   | `see @xref["fn:asylum"]`                                          |
| `@xref["label" #:in "page.html"]` | The same, into another page.                                                                                  | `@xref["fn:reformation" #:in "defenders-of-the-text.html"]`       |
| `@bibnote{…}`                     | A note on sources, printed under the Works Cited heading, before the list.                                    | `@bibnote{A note on sources. …}`                                  |
| `@bibnote[#:print #f]{…}`         | Kept in the source, not printed (its citations are dropped too).                                              |                                                                   |
| `@title-note{…}`                  | The unnumbered note on the title (dagger), outside the numbering.                                             | `@title-note{The title is borrowed from @cite["Grafton1994-cb"]}` |

---

## Structure

| Tag | What it does | Example |
|---|---|---|
| `@section{…}` | A numbered section (I, II, III…); three or more give the essay a contents list. | `@section{The Reformation}` |
| `@section[#:label "…"]{…}` | Labelled, for `@xref`. | `@section[#:label "sec:ref"]{The Reformation}` |
| `@heading{…}` | An unnumbered head with a fleuron (❦) above it, for posts and ordinary pages. Don't put `@ornament[]` before it. | `@heading{Thomas Percy}` |
| `@ornament[]` | A section break: a centred fleuron. | `@ornament[]` |
| `@origin{…}` | Where a post first appeared, set apart above the text. | `@origin{First published in the Example Review, 2025}` |
| `@keywords{…}` | A keywords line at the foot of an essay. | `@keywords{textual criticism, bibliography}` |
| `@essay-title{…}` / `@byline{…}` | Title and author of a long essay (older essay layout). | `@essay-title{Defenders of the Text}` |

The **headpiece** under the date and the closing **tailpiece** (the Willoughby
ornaments, nine and thirteen, taken in turn) are added by the engine to every
dated post; they need no tag.

---

## Quotations and verse

| Tag | What it does | Example |
|---|---|---|
| `@epigraph[#:source "…"]{…}` | An epigraph under the title, with its source. | `@epigraph[#:source "E. S. Beesly, …"]{Everybody knows…}` |
| `@blockquote{…}` | A block (displayed) quotation. | `@blockquote{The book is a program.}` |
| `@attrib{…}` | A right-aligned attribution under a quotation or stanza. | `@attrib{— Chatterton}` |
| `@verse{…}` | Verse: each source line stays a line, in the PDF too. Blank line = new stanza. | `@verse{Line one` ↵ `Line two}` |

---

## Figures and images

| Tag | What it does | Example |
|---|---|---|
| `@fig[#:src "…" #:alt "…"]{caption}` | A numbered figure ("Figure 1."), in the PDF too. `#:alt` is required. | `@fig[#:src "images/title.jpg" #:alt "The title page" #:label "fig:title"]{The title page.}` |
| `@plate[#:src "…" #:alt "…"]{caption}` | A post's lead picture, unnumbered. Put it first in the source: it sits under the date, and the headpiece moves below it. Caption optional. | `@plate[#:src "images/plates/work.jpg" #:alt "Navvies digging a street"]{Ford Madox Brown, @i{Work} (1852–65).}` |
| `@figure`, `@img`, `@figcaption` | Plain HTML figures, used by the imported posts (not numbered). | `@figure{@img[#:src "…" #:alt "…"]@figcaption{…}}` |
| `@iframe[…]` | An embedded video (YouTube's no-cookie address only). | |

---

## Index

| Tag | What it does | Example |
|---|---|---|
| `@idx["Key"]{text}` | Indexes the words, which stay in the text. The key is written out in full, so "she" and "Eleanor" go to one entry. | `@idx["Marx, Eleanor"]{Eleanor}` |
| `@idx["Key" #:sub "…"]{text}` | A sub-entry. | `@idx["Marx, Karl" #:sub "Capital, English edition"]{…}` |
| `@idx["Key"]` | An entry with no text. | `@idx["Engels, Friedrich"]` |

Every page's entries are gathered into the site's Index page and the PDF's printed index.

---

## Ordinary pages

(About, Writing, Bibliography and the like.)

| Tag | What it does | Example |
|---|---|---|
| `@page-title{…}` | The big centred title. | `@page-title{Projects}` |
| `@lede{…}` | An introductory line under the title, with the knot chain beneath. | `@lede{…}` |
| `@entry{…}` | One block in a list of projects or writings. | `@entry{@entry-title{A project}@entry-meta{Racket · 2026}…}` |
| `@entry-title{…}` | Its title (rubricated, in red). | |
| `@entry-meta{…}` | Its italic line under the title, knot chain beneath. | `@entry-meta{A meta-historical novel · in progress}` |
| `@entries{…}` | A run of entries set as a dated list. | |
| `@dl{…}`, `@dt{…}`, `@dd{…}` | A definition list. | `@dl{@dt{Email}@dd{@link[…]{…}}}` |
| `@button-link[#:href "…"]{…}` | A link set as a button. `#:aside`/`#:aside-href` (and `#:aside2`/`#:aside2-href`) add quiet links beside it. | `@button-link[#:href "feed.xml" #:aside "Index" #:aside-href "site-index.html"]{Subscribe by RSS}` |
| `@download-button[#:href "…"]{…}` | A small outlined download link. | `@download-button[#:href "works.bib"]{BibTeX}` |
| `@contact-form[]` | A contact form. It posts to `#:action` (default `thanks.html`), which needs a small form handler on your server. `#:placeholder` sets the message box's grey text. | `@contact-form[#:action "thanks.html" #:placeholder "Correspondence is welcome…"]` |

---

## Generated lists

Each prints a whole list built from the other pages. Use once, on its page.

| Tag | Where | What it prints |
|---|---|---|
| `@blog-list[]` | Writing | The blog posts, newest first, with dates and summaries. |
| `@site-index[]` | Index | The index of names and subjects from every page's `@idx`. |
| `@site-bibliography[]` | Bibliography | Every work cited anywhere on the site. |

---

## Plain HTML tags (imported posts)

For posts imported as HTML: `@ul{…}` and `@li{…}` (lists),
`@pre{…}` (preformatted text), `@figure`, `@img`, `@figcaption`, `@iframe`.
Prefer the tags above in new writing.

---

## Reminders

- A tag's options go in `[ ]` with `#:name "value"`, its text in `{ }`, with no space
  between: `@cite["key" #:at "12"]`, `@link[#:href "…"]{text}`.
- A tag with no text still needs brackets: `@ornament[]`, `@blog-list[]`.
- Comments: `@; …` to the end of the line, or `@;{ … }` for a block.
- Run a source file in DrRacket to see the tree it produces, before the template.
