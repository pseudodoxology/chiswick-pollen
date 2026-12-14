#lang pollen

@define-meta[page-title]{About}
@define-meta[nav-title]{About}
@define-meta[summary]{An example site for the engine: a short About page, two blog posts and an essay.}

@page-title{About}

This is the example site that comes with the engine. Replace this page with
your own, set your name and address in @i{config.rkt}, and build with
@i{tools/build.ps1} or @i{tools/build.sh}.

@heading{What is here}

Two blog posts, under @link[#:href "writing.html"]{Writing}, show notes,
citations, cross-references between pages and index entries; and an essay,
@link[#:href "the-apparatus.html"]{The Apparatus}, is built as a web page, a
PDF and an e-book from one source. The @link[#:href "site-index.html"]{Index}
and the @link[#:href "bibliography.html"]{Bibliography} are made from what the
pages record as they are built.
