#lang racket/base

;; build.rkt — build, test and publish the site, on any system:
;;
;;     racket tools/build.rkt
;;
;; Every step is Pollen's own command, run as `raco` would run it; this only
;; puts them in order and stops at the first that fails:
;;
;;   1. the unit tests (raco test);
;;   2. `raco pollen render`, twice. A directory render builds every
;;      preprocessor file (the stylesheet, the feed, the sitemap, the BibTeX
;;      file) and every page in index.ptree. Twice, as LaTeX runs twice: each
;;      page records its labels, links and index entries in xref/ as it
;;      renders (lib/xrefdb.rkt), and a page that refers to one rendered after
;;      it, the Index, and every "Referred to in" list read those records. The
;;      second pass picks up what the first wrote. Every pass renders
;;      everything: the render cache is off (pollen.rkt, setup), so nothing
;;      can be stale;
;;   3. the e-books and PDFs: `raco pollen render -t epub …` and `-t pdf …`,
;;      each in its own run, for the sources pollen.rkt's book-builds names
;;      (a poly source is compiled once per run, for whichever target asks
;;      first, so each format needs a run of its own);
;;   4. `raco pollen publish` to the publish folder (config.rkt);
;;   5. tools/check.rkt over what was published.
;;
;; Serial on purpose: Pollen's parallel render (-p, -j) can corrupt its cache
;; on a synced folder (OneDrive, Dropbox) and still exit 0.
;;
;; A command's own output is shown only when it fails.

(require racket/list racket/match racket/path racket/port racket/runtime-path
         racket/string racket/system compiler/find-exe pollen/setup)

(define-runtime-path project "..")
(define-runtime-path pollen-rkt "../pollen.rkt")
(define-runtime-path check-rkt "check.rkt")

(define racket-exe (find-exe))

(define (step name . args)
  (printf "== ~a\n" name)
  (flush-output)
  (define out (open-output-string))
  (define ok?
    (parameterize ([current-directory project]
                   [current-output-port out]
                   [current-error-port out])
      (apply system* racket-exe args)))
  (unless ok?
    (write-string (get-output-string out))
    (printf "FAILED: ~a\n" name)
    (exit 1)))

(define (raco . args) (list* "-l-" "raco" args))

(module+ main
  (define publish (dynamic-require `(submod ,pollen-rkt setup) 'publish-directory))
  (apply step "unit tests" (raco "test" "pollen.rkt" "lib"))
  (apply step "render (1 of 2)" (raco "pollen" "render" "-r" "."))
  (apply step "render (2 of 2)" (raco "pollen" "render" "-r" "."))
  (define books
    (parameterize ([current-directory project]
                   [current-project-root (simplify-path (path->complete-path project))])
      ((dynamic-require pollen-rkt 'book-builds))))
  (for ([fmt (in-list (remove-duplicates (map car books)))])
    (define sources (for/list ([b (in-list books)] #:when (equal? (car b) fmt)) (cdr b)))
    (apply step (format "render ~a (~a)" fmt (length sources))
           (apply raco "pollen" "render" "-t" fmt sources)))
  (apply step "publish" (raco "pollen" "publish" "." publish))
  ;; check.rkt prints what it checked and every problem it finds.
  (printf "== check\n")
  (flush-output)
  (unless (parameterize ([current-directory project])
            (system* racket-exe (path->string check-rkt) publish))
    (printf "FAILED: check\n")
    (exit 1))
  (printf "done: ~a\n" publish))
