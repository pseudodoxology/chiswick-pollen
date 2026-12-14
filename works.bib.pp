#lang pollen
@(let ()
  ;; The download on the Bibliography page: every work cited anywhere on the
  ;; site (pollen.rkt's site-works, from the pages' xref/ records), written as
  ;; plain BibTeX by lib/bibtex.rkt, which keeps a fixed list of standard
  ;; fields only — never the working file's paths, abstracts or notes. One
  ;; expression, so nothing stray lands before the first entry. deploy.ps1
  ;; renders it after both page passes, when every record is current, and
  ;; tools/checkbib.py runs BibTeX itself over the result.
  (local-require pollen/setup "lib/bibtex.rkt")
  (export-bibtex (site-works (build-path (current-project-root) "works.bib.pp"))
                 bib-path
                 #:header bibtex-header))
