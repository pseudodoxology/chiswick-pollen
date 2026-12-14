#lang pollen

@define-meta[page-title]{Index}
@define-meta[nav-hide]{yes}
@define-meta[summary]{The people, works and subjects discussed on the site, with links to each place they appear.}

@page-title{Index}

@; Built from every page's @idx entries (pollen.rkt, site-index), which each
@; page records in xref/ as it is rendered. The build renders twice, so a page
@; indexed for the first time appears here on the second pass.
@site-index[]
