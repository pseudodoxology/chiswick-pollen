#lang racket/base

;; Regression test for labelled sections and the contents list, @fig, @idx
;; (web and printed index), @xref to a note, a section, a figure and into
;; another page, "Referred to in", and the e-book.
;;
;;     raco test tests/test-features.rkt
;;
;; Renders tests/test-other.html.pm and tests/test-features.poly.pm (html, pdf,
;; epub) from a clean cache and checks the output. The fixtures' records go to
;; tests/xref/, never the site's xref/. The PDF's text is read with pdftotext
;; (Poppler); without it those checks are skipped, and say so.

(require rackunit racket/file racket/port racket/system racket/runtime-path
         file/unzip compiler/find-exe "../config.rkt")

(define-runtime-path project "..")
(define-runtime-path tests ".")

(define (raco . args)
  (define out (open-output-string))
  (define ok?
    (parameterize ([current-directory project] [current-output-port out] [current-error-port out])
      (apply system* (find-exe) "-l-" "raco" "pollen" "render" args)))
  (unless ok? (error 'render "~a\n~a" args (get-output-string out))))

(define (in-tests f) (build-path tests f))

(module+ test
  (delete-directory/files (in-tests "compiled") #:must-exist? #f)
  (delete-directory/files (in-tests "xref") #:must-exist? #f)

  ;; Twice, so each page can resolve the other's record, as the build does.
  ;; The second pass is forced: the cache watches the site's xref/ folder, not
  ;; tests/xref/, so it would not know the fixtures' records had changed.
  (raco "tests/test-other.html.pm")
  (raco "-t" "html" "tests/test-features.poly.pm")
  (raco "-f" "tests/test-other.html.pm")
  (raco "-f" "-t" "html" "tests/test-features.poly.pm")
  (raco "-t" "pdf" "tests/test-features.poly.pm")
  (raco "-t" "epub" "tests/test-features.poly.pm")

  (define html (file->string (in-tests "test-features.html")))
  (define other (file->string (in-tests "test-other.html")))
  (define (has? text s) (regexp-match? (regexp-quote s) text))

  (test-case "web page"
    (check-true (has? html "<nav class=\"contents\"") "contents list")
    (check-equal? (length (regexp-match* #rx"class=\"contents-num\"" html)) 3 "three sections")
    (check-true (has? html "id=\"the-second-part\"") "section anchors from their text")
    (check-true (has? html "<a class=\"xref\" href=\"#the-second-part\">section II</a>") "xref to a section")
    (check-true (has? html "<a class=\"xref\" href=\"#note-1\">note 1</a>") "xref to a note")
    (check-true (has? html "<a class=\"xref\" href=\"#fig-1\">figure 1</a>") "xref to a figure")
    (check-true (has? html "<a class=\"xref\" href=\"test-other.html#note-2\">note 2</a>") "xref into another page")
    (check-false (has? html "xref-unresolved") "no unresolved xref")
    (check-true (has? html "<span class=\"fig-num\">Figure 1.</span>") "figure numbered")
    (check-true (has? html "<span class=\"idx\" id=\"idx-3\">she</span>") "index anchors")
    (check-true (has? html "edited it—closely") "em dash closed up")
    (check-true (and (has? html "class=\"referrers\"") (has? other "class=\"referrers\"")) "referred to in, both ways"))

  (test-case "PDF"
    (define pdftotext (or (find-executable-path "pdftotext") (find-executable-path "pdftotext.exe")))
    (cond
      [(not pdftotext) (printf "skipped the PDF's text: pdftotext (Poppler) is not on the PATH\n")]
      [else
       (define pdf
         (with-output-to-string
           (lambda ()
             (parameterize ([current-error-port (open-output-nowhere)])
               (system* pdftotext "-enc" "UTF-8" "-layout" (path->string (in-tests "test-features.pdf")) "-")))))
       ;; pdftotext prints the "fi" of "fixture" as one ligature character
       (check-true (regexp-match? #px"Features .{1,2}xture\\s+1" pdf) "running head is the page title")
       (check-true (and (has? pdf "Index") (has? pdf "Marx, Eleanor, 1") (has? pdf "Capital, 1")) "printed index with sub-entry")
       (check-true (has? pdf "Figure 1.") "figure caption")]))

  (test-case "e-book"
    (define book
      (call-with-input-file (in-tests "test-features.epub")
        (lambda (in)
          (define dir (read-zip-directory in))
          (define entry
            (for/first ([e (in-list (zip-directory-entries dir))]
                        #:when (regexp-match? #rx"^EPUB/text/.*\\.xhtml$" (bytes->string/utf-8 e)))
              e))
          (with-output-to-string
            (lambda () (unzip-entry in dir entry (lambda (name dir? content) (copy-port content (current-output-port)))))))))
    (check-true (and (has? book "epub:type=\"footnote\"") (has? book "epub:type=\"noteref\"")) "real footnote")
    (check-true (has? book "<h2>II. The Second Part</h2>") "numbered heads")
    (check-true (has? book "href=\"#fn1\"") "note xref follows to the footnote")
    (check-true (has? book (string-append site-url "/test-other.html#note-2")) "link to another page goes to the site")))
