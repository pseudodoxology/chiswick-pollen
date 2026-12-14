#lang racket/base

;; citeproc.rkt — the project's ONE citation formatter.
;;
;; Both targets (HTML and LaTeX/PDF) get their citation text from this module,
;; from a single citeproc pass over a single .bib file. Nothing downstream is
;; allowed to format a citation independently: if the PDF and the web page ever
;; disagree about how a work is cited, that is a bug here, not a divergence to
;; be reconciled by hand.
;;
;; The pass runs over the whole ordered key list at once because Chicago
;; notes-and-bibliography is *positional* — the second reference to a work is a
;; short form, not a repeat of the full note. Formatting keys one at a time
;; would silently produce a document in which every note is a first reference.

(require racket/system
         racket/port
         racket/file
         racket/string
         racket/list
         racket/runtime-path
         racket/contract
         json
         xml)

;; pandoc-exe is shared with the e-book (pollen.rkt's epub-bytes), so pandoc
;; is looked for in one place.
(provide
 (contract-out
  [citeproc-render (-> (listof (or/c string? (cons/c string? string?)))
                       path-string?
                       (or/c 'html 'latex)
                       (values list? list?))]
  [pandoc-exe (-> path?)]))

(define-runtime-path here ".")

;; Looked for when first needed, not when the module loads, so a site whose
;; pages cite nothing builds without pandoc installed.
(define pandoc-path #f)
(define (pandoc-exe)
  (unless pandoc-path
    (set! pandoc-path
          (or (find-executable-path "pandoc.exe")
              (find-executable-path "pandoc")
              (error 'citeproc "pandoc is needed for citations and e-books, and is not on PATH"))))
  pandoc-path)

;; The "classic" variant, not plain chicago-notes-bibliography. Chicago's 18th
;; edition dropped the publisher's place from notes; this one keeps it, which is
;; what the existing biblatex-chicago PDF and the hand-built web edition both
;; print — "(Cambridge, MA: Harvard University Press, 1994)". Changing styles is
;; a one-line change here, and it changes both targets at once.
(define csl-path (build-path here "chicago-notes-bibliography-classic.csl"))

;; ---------------------------------------------------------------------------
;; Public entry point
;; ---------------------------------------------------------------------------

;; citeproc-render : (listof (or/c string (cons string string))) path symbol
;;                   -> (values (listof any) (listof any))
;;
;; Each key is a citation key, or a (key . locator) pair. The locator goes to
;; pandoc in braces, [@key, {locator}], which pandoc takes literally (no label
;; parsing, so "81* (§ 114)" and "no. 757" survive) as a page-type locator;
;; Chicago prints a page locator with no "p.".
;;
;; Returns two values: the formatted notes (one per key, in the order given)
;; and the formatted bibliography (one entry per distinct work, sorted by
;; citeproc). For 'html each is a list of txexpr-elements; for 'latex each is a
;; list of strings.
(define (citeproc-render keys bib-path fmt)
  (cond
    [(null? keys) (values '() '())]
    [else
     (define md (make-temporary-file "pollen-cite-~a.md"))
     (define bib (suppress-fields bib-path))
     (dynamic-wind
       void
       (lambda ()
         (display-to-file
          (string-join (for/list ([k (in-list keys)]) (citation-markdown k)) "\n\n")
          md
          #:exists 'replace)
         (define out (run-pandoc md bib fmt))
         (if (eq? fmt 'html)
             (values (html-notes out) (html-bibliography out))
             (values (latex-notes out) (latex-bibliography out))))
       (lambda ()
         (when (file-exists? md) (delete-file md))
         ;; The converted .bib is a shared cache (suppress-fields): kept.
         (void)))]))

;; One citation as pandoc markdown. Markdown's own punctuation in a locator is
;; backslash-escaped, so an asterisk or bracket in "81* (§ 114)" stays text.
(define (citation-markdown k)
  (if (pair? k)
      (format "[@~a, {~a}]" (car k) (regexp-replace* #px"([\\\\`*_{}\\[\\]<>#|])" (cdr k) "\\\\\\1"))
      (format "[@~a]" k)))

(module+ test
  (require rackunit)
  (check-equal? (citation-markdown "Kapp2018-em") "[@Kapp2018-em]")
  (check-equal? (citation-markdown '("Kapp2018-em" . "735, 740")) "[@Kapp2018-em, {735, 740}]")
  (check-equal? (citation-markdown '("Littledale1885-tnk" . "81* (§ 114)"))
                "[@Littledale1885-tnk, {81\\* (§ 114)}]"))

;; The .tex loads biblatex-chicago with [isbn=false, doi=false, url=false], so
;; the essay's notes and bibliography carry no links. biblatex implements that
;; by suppressing the *fields*, and so does this: pandoc parses the .bib into
;; CSL JSON, the fields come out, and citeproc never sees them. Doing it here
;; rather than in the CSL means both targets are governed by one decision, and
;; no stock Chicago style has to be edited.
(define suppressed-fields '(URL DOI ISBN ISSN accessed))

(define (suppress-fields bib-path)
  ;; Converting the whole .bib (7,000 lines) through pandoc takes about half a
  ;; second, and every citing page used to do it again. The result is cached in
  ;; the temp folder, keyed by the .bib's modification time and size, so it is
  ;; redone only when the bibliography changes. Written to a scratch name and
  ;; renamed into place, so parallel builds (raco pollen render -j 4) never
  ;; read a half-written file.
  (define key (format "pollen-bib-~a-~a-~a.json"
                      (equal-hash-code (path->string bib-path))
                      (file-or-directory-modify-seconds bib-path)
                      (file-size bib-path)))
  (define cached (build-path (find-system-path 'temp-dir) key))
  (if (file-exists? cached)
      cached
      (let ([fresh (convert-bib bib-path)])
        (with-handlers ([exn:fail:filesystem? (lambda (e) (void))])
          (rename-file-or-directory fresh cached #t))
        (if (file-exists? cached) cached fresh))))

(define (convert-bib bib-path)
  (define json-path (make-temporary-file "pollen-bib-~a.json"))
  (define raw
    (with-output-to-string
      (lambda ()
        (unless (system* (pandoc-exe) (path->string bib-path) "-t" "csljson")
          (error 'citeproc "pandoc could not read ~a" bib-path)))))
  (define cleaned
    (for/list ([entry (in-list (string->jsexpr raw))])
      (for/fold ([entry entry]) ([field (in-list suppressed-fields)])
        (hash-remove entry field))))
  (call-with-output-file json-path #:exists 'replace
    (lambda (op) (write-json cleaned op)))
  json-path)

(define (run-pandoc md bib-path fmt)
  (define stdout (open-output-string))
  (define ok?
    (parameterize ([current-output-port stdout])
      (system* (pandoc-exe)
               (path->string md)
               "--citeproc"
               "--csl" (path->string csl-path)
               "--bibliography" (path->string bib-path)
               ;; Without this pandoc hard-wraps, and a citation's text arrives
               ;; carrying newlines that survive into the rendered page.
               "--wrap=none"
               "-t" (if (eq? fmt 'html) "html5" "latex"))))
  (unless ok? (error 'citeproc "pandoc exited non-zero"))
  (get-output-string stdout))

;; ---------------------------------------------------------------------------
;; HTML side
;; ---------------------------------------------------------------------------

;; citeproc emits raw UTF-8 rather than named entities, but XML parsing dies on
;; any named entity that isn't one of the five predefined ones, so normalize the
;; one that shows up in practice before parsing.
(define (xml-safe s) (string-replace s "&nbsp;" " "))

(define (parse-fragment s)
  (xml->xexpr (document-element (read-xml (open-input-string (xml-safe s))))))

(define (block-between s open-rx close)
  (define m (regexp-match-positions open-rx s))
  (and m
       (let* ([start (caar m)]
              [end (regexp-match-positions (regexp (regexp-quote close)) s start)])
         (and end (substring s start (cdar end))))))

;; The synthetic markdown has no lists of its own, so the only <ol> in the
;; output is the one citeproc built for the notes.
(define (html-notes out)
  (define ol (block-between out #rx"<ol>" "</ol>"))
  (cond
    [(not ol) '()]
    [else
     (for/list ([li (in-list (element-children (parse-fragment ol) 'li))])
       (strip-backlink (paragraph-contents li)))]))

;; csl-entry divs never nest, so each one can be lifted whole. Taking them
;; individually avoids having to find the matching close of the outer #refs div.
(define (html-bibliography out)
  (for/list ([m (in-list (regexp-match* #rx"<div id=\"ref-[^\"]*\" class=\"csl-entry\"[^>]*>.*?</div>"
                                        out))])
    (trim-edge-strings (cddr (parse-fragment m)))))

;; The pretty-printed markup leaves a newline just inside each entry's div.
(define (trim-edge-strings elements)
  ;; trim the leading string on its left, then (via reverse) the trailing
  ;; string on its right; drop either if trimming empties it
  (define (trim-leading es side)
    (cond
      [(null? es) es]
      [(string? (car es))
       (define t (if (eq? side 'left)
                     (string-trim (car es) #:right? #f)
                     (string-trim (car es) #:left? #f)))
       (if (string=? t "") (cdr es) (cons t (cdr es)))]
      [else es]))
  (reverse (trim-leading (reverse (trim-leading elements 'left)) 'right)))

;; xexpr helpers — an xexpr element is (tag attrs child ...)
(define (element-children x tag)
  (for/list ([c (in-list (cddr x))]
             #:when (and (pair? c) (eq? (car c) tag)))
    c))

;; citeproc wraps each note's text in a <p>; take that <p>'s contents if present.
(define (paragraph-contents li)
  (define ps (element-children li 'p))
  (if (null? ps) (cddr li) (cddr (car ps))))

;; Drop citeproc's "↩︎" link back to the reference mark; our own note
;; machinery supplies backlinks, and two of them would render as two arrows.
(define (strip-backlink elements)
  (for/list ([e (in-list elements)]
             #:unless (and (pair? e)
                           (eq? (car e) 'a)
                           (let ([cls (assq 'class (cadr e))])
                             (and cls (string-contains? (cadr cls) "footnote-back")))))
    e))

;; ---------------------------------------------------------------------------
;; LaTeX side
;; ---------------------------------------------------------------------------

;; Pull the body out of each \footnote{...}, matching braces rather than
;; regexping, because citation text contains braces of its own ({1450--1800}).
(define (latex-notes out)
  (let loop ([start 0] [acc '()])
    (define m (regexp-match-positions #rx"\\\\footnote\\{" out start))
    (cond
      [(not m) (reverse acc)]
      [else
       (define open (sub1 (cdar m)))        ; index of the opening brace
       (define close (matching-brace out open))
       (loop (add1 close)
             (cons (unwrap-latex (substring out (add1 open) close)) acc))])))

(define (matching-brace s open)
  (let loop ([i (add1 open)] [depth 1])
    (cond
      [(>= i (string-length s)) (error 'citeproc "unbalanced braces in pandoc LaTeX output")]
      [(char=? (string-ref s i) #\\) (loop (+ i 2) depth)]   ; skip escaped char
      [(char=? (string-ref s i) #\{) (loop (add1 i) (add1 depth))]
      [(char=? (string-ref s i) #\}) (if (= depth 1) i (loop (add1 i) (sub1 depth)))]
      [else (loop (add1 i) depth)])))

;; pandoc hard-wraps its output; a note is a single run of text, so unwrap it.
(define (unwrap-latex s)
  (string-normalize-spaces (string-replace s "\n" " ")))

(define (latex-bibliography out)
  (define block (block-between out #rx"\\\\begin\\{CSLReferences\\}" "\\end{CSLReferences}"))
  (cond
    [(not block) '()]
    [else
     (for/list ([chunk (in-list (cdr (regexp-split #rx"\\\\bibitem\\[\\\\citeproctext\\]\\{[^}]*\\}" block)))])
       (unwrap-latex (string-trim (string-replace chunk "\\end{CSLReferences}" ""))))]))
