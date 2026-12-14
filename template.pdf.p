@(local-require racket/file racket/system racket/port)@(let ()
   ;; `doc` for the pdf target is the same LaTeX string the .ltx target gets —
   ;; render.rkt treats both as one back end — so the PDF is not a second,
   ;; separately-maintained way of producing LaTeX. It is the .ltx output, typeset.
   ;; One expression, so nothing but the PDF's bytes reaches the output.
   (define (typeset work-dir)
     (display-to-file (wrap-latex doc #:title (latex-title here)) (build-path work-dir "doc.tex") #:exists 'replace)
     (define log-port (open-output-string))
     (define (run program . args)
       (define ok?
         (parameterize ([current-directory work-dir]
                        [current-output-port log-port])
           (apply system* (find-executable-path program) args)))
       (unless ok?
         (error 'pdf-template "~a failed:\n~a" program (get-output-string log-port))))
     (define (pdflatex) (run "pdflatex" "-interaction=nonstopmode" "-halt-on-error" "doc.tex"))
     (pdflatex)
     ;; An essay with an index (lib/preamble.rkt): sort the entries LaTeX wrote
     ;; out, then typeset again so the index and its page numbers are in the PDF.
     ;; Notes carry their own numbers, so no other pass needs a rerun.
     (when (file-exists? (build-path work-dir "doc.idx"))
       (run "makeindex" "-q" "doc.idx")
       (pdflatex))
     (file->bytes (build-path work-dir "doc.pdf")))
   (define work-dir (make-temporary-file "pollen-pdf-~a" 'directory))
   ;; Removed however typesetting ends, a LaTeX error included.
   (dynamic-wind void
                 (lambda () (typeset work-dir))
                 (lambda () (delete-directory/files work-dir #:must-exist? #f))))