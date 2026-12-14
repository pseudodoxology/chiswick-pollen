#lang racket/base

;; typeset.rkt — LaTeX source to PDF bytes, for template.pdf.p.
;;
;; The PDF is the .ltx output typeset: template.pdf.p hands this the same
;; LaTeX the .ltx target gets (render.rkt treats both as one back end), so
;; there is no second, separately maintained way of producing LaTeX.
;;
;; pdflatex runs in a fresh temporary folder, which is removed however the run
;; ends, a LaTeX error included. An essay with an index (lib/preamble.rkt) has
;; its entries sorted by makeindex and is typeset again, so the index and its
;; page numbers are in the PDF; notes carry their own numbers, so no other
;; pass needs a rerun.

(require racket/contract racket/file racket/system racket/port)

(provide (contract-out [typeset (string? . -> . bytes?)]))

(define (run work-dir log program . args)
  (define exe (or (find-executable-path program)
                  (find-executable-path (string-append program ".exe"))
                  (error 'typeset "~a is not on the PATH: install TeX Live or MiKTeX" program)))
  (define ok?
    (parameterize ([current-directory work-dir]
                   [current-output-port log]
                   [current-error-port log])
      (apply system* exe args)))
  (unless ok?
    (error 'typeset "~a failed:\n~a" program (get-output-string log))))

(define (typeset latex)
  (define work-dir (make-temporary-file "pollen-pdf-~a" 'directory))
  (dynamic-wind
   void
   (lambda ()
     (define log (open-output-string))
     (display-to-file latex (build-path work-dir "doc.tex") #:exists 'replace)
     (define (pdflatex) (run work-dir log "pdflatex" "-interaction=nonstopmode" "-halt-on-error" "doc.tex"))
     (pdflatex)
     (when (file-exists? (build-path work-dir "doc.idx"))
       (run work-dir log "makeindex" "-q" "doc.idx")
       (pdflatex))
     (file->bytes (build-path work-dir "doc.pdf")))
   (lambda () (delete-directory/files work-dir #:must-exist? #f))))
