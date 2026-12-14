#lang racket/base
(require "../lib/citeproc.rkt" racket/pretty racket/runtime-path)
;; The site's bibliography, as config.rkt names it.
(define-runtime-path pollen-rkt "../pollen.rkt")
(define bib (dynamic-require `(submod ,pollen-rkt setup) 'bibliography))
(define keys '("Grafton1994-cb" "Clanchy1979-gy" "Grafton1994-cb" "Grafton1997-cj"))
(define-values (n b) (citeproc-render keys bib 'html))
(displayln "== HTML NOTES ==") (pretty-print n)
(displayln "== HTML BIB ==")   (pretty-print b)
(define-values (n2 b2) (citeproc-render keys bib 'latex))
(displayln "== LATEX NOTES ==") (pretty-print n2)
(displayln "== LATEX BIB ==")   (pretty-print b2)
