#lang racket/base

;; Regression test for the @bibnote tag:
;;
;;     raco test tests/test-bibnote.rkt
;;
;; Renders tests/test-bibnote.poly.pm with the note printing, then with it
;; suppressed (#:print #f), each from a clean cache, and checks the three
;; behaviours the tag exists to provide: the note prints after the body and
;; before the entries; its citations count from where it prints, so the
;; body's first reference stays the full one; and a suppressed note's
;; citations leave the bibliography with it. The source is restored however
;; the test ends.

(require rackunit racket/file racket/string racket/system racket/runtime-path compiler/find-exe)

(define-runtime-path project "..")
(define-runtime-path src "test-bibnote.poly.pm")
(define-runtime-path out "test-bibnote.html")
(define-runtime-path cache "compiled")

(define (render)
  (delete-directory/files cache #:must-exist? #f)
  (when (file-exists? out) (delete-file out))
  (define log (open-output-string))
  (unless (parameterize ([current-directory project] [current-output-port log] [current-error-port log])
            (system* (find-exe) "-l-" "raco" "pollen" "render" "-t" "html" "tests/test-bibnote.poly.pm"))
    (error 'render "~a" (get-output-string log)))
  (file->string out))

(define (position text s)
  (cond [(regexp-match-positions (regexp-quote s) text) => caar] [else #f]))
(define (entries text) (length (regexp-match* #rx"class=\"bib-entry\"" text)))
(define full-body-reference "See Anthony Grafton, <em>Defenders of the Text")

(module+ test
  (define original (file->string src))
  (dynamic-wind
   void
   (lambda ()
     (test-case "with the note printing"
       (define h (render))
       (define note (position h "class=\"bibnote\""))
       (check-true (and note #t) "note is rendered")
       (check-true (> note (position h "The body cites Grafton first")) "note comes after the body")
       (check-true (< note (position h "class=\"bib-entry\"")) "note comes before the entries")
       (check-equal? (entries h) 2 "both works are in the bibliography")
       (check-true (string-contains? h full-body-reference) "body's first reference is full")
       (check-true (regexp-match? #px"(?s:class=\"bibnote\".{0,400}?Grafton, <em>Defenders of the Text</em>)" h)
                   "note's reference is a short form")
       (check-false (regexp-match? #px"(?s:class=\"bibnote\".{0,400}?Anthony Grafton)" h)
                    "note's reference is not full"))

     (test-case "with #:print #f"
       (display-to-file (string-replace original "@bibnote{" "@bibnote[#:print #f]{") src #:exists 'truncate)
       (define h (render))
       (check-false (string-contains? h "class=\"bibnote\"") "note is not rendered")
       (check-false (string-contains? h "From Memory to Written Record") "its unique work leaves the bib")
       (check-equal? (entries h) 1 "only the body's work remains")
       (check-true (string-contains? h full-body-reference) "body's reference is still full")))
   (lambda ()
     (display-to-file original src #:exists 'truncate)
     (when (file-exists? out) (delete-file out))
     (delete-directory/files cache #:must-exist? #f))))
