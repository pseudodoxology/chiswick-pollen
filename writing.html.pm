#lang pollen

@define-meta[page-title]{Writing}
@define-meta[nav-title]{Writing}
@define-meta[summary]{Posts and essays on notes, citations and the scholarly apparatus.}

@page-title{Writing}

@button-link[#:href "feed.xml" #:aside "Index of names and subjects" #:aside-href "site-index.html" #:aside2 "Bibliography" #:aside2-href "bibliography.html"]{Subscribe by RSS}

@heading{Blog}

@; Made from the posts nested under writing.html in index.ptree, newest
@; first, from each post's own title, date and summary metas.
@blog-list[]

@heading{Essays}

@entries{
@entry{
@entry-title{@link[#:href "the-apparatus.html"]{The Apparatus}}
@entry-meta{2026}

An essay with numbered sections, a figure, a note on sources and a printed
index, built as a web page, a PDF and an e-book.

@link[#:href "the-apparatus.html"]{Read it} ·
@link[#:href "the-apparatus.pdf"]{PDF} ·
@link[#:href "the-apparatus.epub"]{EPUB}
}
}
