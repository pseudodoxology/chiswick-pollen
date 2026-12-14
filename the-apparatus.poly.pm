#lang pollen

@define-meta[page-title]{The Apparatus}
@define-meta[nav-hide]{yes}
@; One template per output target: a web page, LaTeX, a PDF and an e-book.
@(define-meta template (list "template-essay.html" "template.ltx" "template.pdf" "template.epub"))
@define-meta[date]{2026-03-01}
@define-meta[summary]{An example essay: numbered sections, a figure, a note on sources, and an index.}

@essay-title{The Apparatus}

@byline{A. N. Author}

@title-note{The title note is unnumbered, and set with a dagger.}

@bibnote{@i{A note on sources.} Written at the top, printed above the
bibliography. Its citations count from where it prints, so the first
reference in the essay to @cite["Grafton1994-cb"] is still the full one.}

@section[#:label "sec:notes"]{Notes}

Every number in this essay is counted once, by the engine, and handed to the
web page and the PDF alike.@note[#:label "fn:once"]{So a reference to this
note, @xref["fn:once"], cannot disagree with it.} For the scholars who built
the apparatus, see @cite["Grafton1994-cb" #:at "1--22"].

@section[#:label "sec:figures"]{Figures}

@fig[#:src "images/initials/A.png" #:alt "A woodcut initial A, ivy on a dark ground" #:label "fig:initial"]{One of the decorated initials the posts open with.}

@xref["fig:initial"] is numbered the same way; so is @xref["sec:notes"].

@section{The Index}

Each @idx["Index, the"]{index} entry is written where the word is, with its key
spelled out, so that @idx["Grafton, Anthony"]{Grafton} and
@idx["Grafton, Anthony"]{he} are one entry.

@keywords{notes, citations, cross-references, indexing}
