#lang pollen

@; Fixture for tests/test-features.ps1 — every tag added on 24 Nov 2026:
@; labelled sections (and the contents list three of them bring), @fig,
@; @idx, @xref to a note, a section and a figure, and @xref #:in another page.
@; Not part of the site: omitted-path? skips tests/, and its records go to
@; tests/xref/, not the site's xref/.

@define-meta[page-title]{Features fixture}
@define-meta[nav-hide]{yes}
@(define-meta template (list "template-essay.html" "template.ltx" "template.pdf" "template.epub"))

@essay-title{Features fixture}

@section[#:label "sec:one"]{The First Part}

@idx["Marx, Eleanor"]{Eleanor} edited it — closely.@note[#:label "fn:a"]{A note about @idx["Engels, Friedrich"]{Engels}.}
See @xref["sec:two"], @xref["fn:a"] and @xref["fig:cap"].

@section[#:label "sec:two"]{The Second Part}

@fig[#:src "../images/initials/A.png" #:alt "A woodcut initial A" #:label "fig:cap"]{A woodcut initial.}

Eleanor again: @idx["Marx, Eleanor"]{she}. And @idx["Marx, Karl" #:sub "Capital"]{Capital}.

@section{The Third Part}

Over in the other page, @xref["fn:other" #:in "test-other.html"].
