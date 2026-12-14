#lang pollen

@define-meta[page-title]{On Footnotes}
@; Poly: the web page and an e-book (template.epub.p) from this one source.
@(define-meta template (list "template-essay.html" "template.epub"))
@define-meta[date]{2026-01-10}
@define-meta[summary]{Why a note's number belongs to the text, not to the page that displays it.}

@epigraph[#:source "An old printer's saying"]{The note is the proof.}

A footnote is a promise that the reader could, in principle, follow the
author back to the source. The @idx["Footnote, the"]{footnote} has a history
of its own, and a good one.@note[#:label "fn:history"]{The standard account is
@cite["Grafton1997-cj" #:at "1--33"].} This post shows the engine's notes: each
is numbered once, when the page is built, so the web page, the e-book and any
PDF agree about which note is which.

A second reference to the same work comes out in its short form, as Chicago
asks.@note{@cite["Grafton1997-cj" #:at "57"].} The reader can choose, under
@rubric{View}, whether notes appear in a side pane, inline, as tooltips or as
endnotes.

@verse{
The note beneath the line
Is a door left open:
Who wrote it, and from where.
}
