#lang pollen

@define-meta[page-title]{Bibliography}
@define-meta[nav-hide]{yes}
@define-meta[summary]{Every work cited on the site, in one bibliography.}

@page-title{Bibliography}

@download-button[#:href "works.bib"]{Download as BibTeX}

@; Built from the works each page records in xref/ as it is rendered
@; (pollen.rkt, site-bibliography), formatted by the same citeproc run as the
@; essays' own bibliographies. works.bib.pp makes the download from the same list.
@site-bibliography[]
