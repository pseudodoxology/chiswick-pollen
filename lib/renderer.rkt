#lang racket/base

;; renderer.rkt — Pollen's custom renderer for this project
;; (setup:external-renderer, named in pollen.rkt's setup module).
;;
;; Pollen calls `render-page` instead of its own `render` for every file it
;; renders. A markup page with a template (every page, e-book and PDF) is
;; drawn here; anything else (styles.css.pp, feed.xml.pp, the pagetrees) goes
;; to Pollen's own `render`, unchanged.
;;
;; What this changes is speed, not output. Pollen's `render` builds a module
;; from the template in a brand-new namespace for every page, so every page
;; loads pollen.rkt and some 1,200 library modules again and expands the
;; template again: about 4 of the 5 seconds a page takes. Here each template
;; is compiled once per run, into a procedure of doc, metas and here, in one
;; namespace that keeps pollen.rkt loaded.
;;
;; The templates are still the only description of a page. They are read by
;; the include-template Pollen uses, with the same doc, metas, here and
;; parameters as Pollen's own render (pollen/render.rkt,
;; pollen/private/render-helper.rkt), so the output is the same, byte for
;; byte; checked against Pollen's own render of every page and book.
;;
;; Sharing one pollen.rkt between pages is safe because nothing a template
;; calls keeps state between pages: `root` resets its counters whenever it
;; finishes (and it runs when a page is compiled, not here), and the
;; cross-reference records are read from xref/ when they are asked for.

(require racket/contract racket/runtime-path racket/splicing racket/path racket/string
         pollen/core pollen/cache pollen/setup pollen/file pollen/render pollen/pagetree
         (only-in pollen/private/file-utils ->source-path)
         (only-in pollen/private/log message))

(provide (contract-out
          [render-page (complete-path? (or/c #f complete-path?) (or/c #f complete-path?)
                                       . -> . (or/c string? bytes?))]))

(define-runtime-path pollen-rkt "../pollen.rkt")
(define-namespace-anchor anchor)

;; One namespace for the run, sharing this module's instances of Pollen, so
;; current-metas and the setup values are the ones raco is using.
(define ns #f)
(define (the-namespace)
  (unless ns
    (set! ns (namespace-anchor->empty-namespace anchor))
    (parameterize ([current-namespace ns])
      (namespace-require 'racket/base)))
  ns)

;; template source path -> (doc metas here -> string or bytes)
(define procs (make-hash))
(define (template-proc template-source)
  (hash-ref! procs template-source
             (lambda ()
               (define modname (string->symbol (format "chiswick-template-~a" (hash-count procs))))
               (parameterize ([current-namespace (the-namespace)])
                 (eval `(module ,modname racket/base
                          (require (for-syntax racket/base)
                                   pollen/private/external/include-template
                                   racket/splicing
                                   (file ,(path->string pollen-rkt)))
                          (provide proc)
                          (define (proc doc metas here)
                            ;; as render-helper.rkt: `require` in a template is local-require
                            (splicing-let-syntax ([require (make-rename-transformer #'local-require)])
                              (include-template #:command-char #\@ (file ,(path->string template-source)))))))
                 (dynamic-require `',modname 'proc)))))

;; The template's source: template.html.p for template.html. A template with
;; no file is left to Pollen, which says so in its own words.
(define (template-source-of template-path)
  (and template-path
       (let ([s (or (->source-path template-path) template-path)])
         (and (file-exists? s) (simplify-path s)))))

;; Every text output goes back as UTF-8 bytes with plain LF line ends. Pollen
;; writes a string in text mode, which on Windows turns each newline into
;; CRLF, but bytes as they are; and a source file saved with CRLF line ends
;; carries its CRs into anything it contributes (the CSS in a here-string, for
;; one), so the same stylesheet could come out with different bytes, and a
;; different stamp, depending on which files an editor last saved. Binary
;; outputs (the e-books and PDFs) are returned as they are.
(define (as-bytes result)
  (if (string? result)
      (string->bytes/utf-8 (string-replace result "\r\n" "\n"))
      result))

(define (render-page source-path template-path output-path)
  (define template-source (template-source-of template-path))
  (cond
    [(and template-source output-path (markup-source? source-path))
     ;; The parameters Pollen's render sets before drawing a page.
     (parameterize ([current-directory (let-values ([(dir name _) (split-path source-path)]) dir)]
                    [current-poly-target (string->symbol (cadr (regexp-match #rx"\\.([^.]+)$"
                                                                             (path->string output-path))))]
                    [current-render-source source-path]
                    [current-output-port (current-error-port)])
       (message (format "rendering /~a" (find-relative-path (current-project-root) output-path)))
       (define doc (cached-doc source-path))
       (define metas (cached-metas source-path))
       (if (bytes? doc)
           doc
           (parameterize ([current-metas metas]
                          [current-pagetree (make-project-pagetree (current-project-root))])
             (define here (path->pagenode (or (select-from-metas 'here-path metas) 'unknown)))
             (as-bytes ((template-proc template-source) doc metas here)))))]
    [else (as-bytes (render source-path template-path output-path))]))
