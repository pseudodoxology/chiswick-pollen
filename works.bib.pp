#lang pollen
@(let ()
  ;; The download on the Bibliography page: every work cited anywhere on the
  ;; site (pollen.rkt's site-works, from the pages' xref/ records), written as
  ;; plain BibTeX by lib/bibtex.rkt, which keeps a fixed list of standard
  ;; fields only — never the working file's paths, abstracts or notes. One
  ;; expression, so nothing stray lands before the first entry. It is
  ;; rendered on both of the build's passes, so the published file has every
  ;; record current, and tools/check.rkt runs BibTeX itself over it.
  (local-require pollen/setup "lib/bibtex.rkt")
  (export-bibtex (site-works (build-path (current-project-root) "works.bib.pp"))
                 bib-path
                 #:header bibtex-header))
