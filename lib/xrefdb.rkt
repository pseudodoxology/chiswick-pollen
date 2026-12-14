#lang racket/base

;; xrefdb.rkt — what each page tells the others.
;;
;; Scribble resolves a document in passes: a *collect* pass in which every part
;; records what it defines (section numbers, labels, index entries), then a
;; *resolve* pass in which references look those records up, with the records
;; of other documents read from serialized files. This is that, for Pollen.
;;
;; Each page's root, once it has numbered its own notes, sections and figures,
;; writes one record here: xref/<page>.rktd, holding
;;   title    the page's plain title
;;   labels   label -> (list kind number anchor), kind 'note 'section 'figure
;;   links    the site pages this page links to
;;   index    its @idx entries: (list key sub anchor)
;; and reads the other pages' records to resolve @xref[#:in …], its "Referred
;; to in" list, and (on the Index page) the whole index.
;;
;; Reading files rather than other pages' docs is deliberate: a root that asked
;; Pollen for another page's doc would build that page, whose root might ask
;; for this one's, and two essays that cite each other would deadlock.
;;
;; The price is LaTeX's: a reference to a page not yet built, or to a label
;; just added, resolves on the next run. The records are on the cache
;; watchlist (pollen.rkt), so when one changes every page is rebuilt on the
;; next render, and tools/build.rkt renders twice. A record is rewritten only when
;; its content changes, so a second pass with nothing new is a no-op and the
;; build settles instead of chasing its own tail.

(require racket/file racket/path racket/list racket/string racket/contract)

(provide
 (contract-out
  [xref-dir (-> path-string? path?)]
  [write-record! (-> path-string? (or/c string? symbol?) hash? void?)]
  [read-record (-> path-string? (or/c string? symbol?) (or/c hash? #f))]
  [all-records (-> path-string? (hash/c string? hash?))]
  [record-ref (->* ((or/c hash? #f) symbol?) (any/c) any/c)]))

;; The records live beside the page they describe, in xref/. A page in tests/
;; therefore writes to tests/xref/ and never reaches the site's index.
(define (xref-dir source-path)
  (define-values (dir name must-be-dir?) (split-path (path->complete-path source-path)))
  (build-path dir "xref"))

(define (record-path source-path page)
  (build-path (xref-dir source-path) (string-append (format "~a" page) ".rktd")))

(define (write-record! source-path page record)
  (define p (record-path source-path page))
  (define old (and (file-exists? p) (with-handlers ([exn:fail? (lambda (e) #f)]) (file->value p))))
  (unless (equal? old record)
    (make-directory* (xref-dir source-path))
    ;; Written whole to a temporary file and renamed into place, so a reader
    ;; never sees half a record.
    (define tmp (make-temporary-file "xref-~a.tmp" #f (xref-dir source-path)))
    (write-to-file record tmp #:exists 'truncate)
    (rename-file-or-directory tmp p #t))
  (void))

;; A record outlives its page: delete or rename a post and its record is still
;; in xref/. Only a record whose page still has a source counts, so a deleted
;; post's index entries and works leave the Index and the Bibliography, and a
;; reference into it prints "??" (which tools/check.rkt fails) instead of
;; linking to a page that is no longer built.
(define source-suffixes '(".pm" ".pp" ".pmd" ".p"))
(define (page-has-source? dir page)
  (define name (format "~a" page))
  (define base (regexp-replace #rx"\\.html$" name ""))
  (or (for/or ([suffix (in-list source-suffixes)])
        (file-exists? (build-path dir (string-append name suffix))))
      (file-exists? (build-path dir (string-append base ".poly.pm")))))

;; #f when the page has not been built yet, or no longer exists.
(define (read-record source-path page)
  (define p (record-path source-path page))
  (and (file-exists? p)
       (page-has-source? (dir-of source-path) page)
       (with-handlers ([exn:fail? (lambda (e) #f)]) (file->value p))))

(define (dir-of source-path)
  (define-values (dir name must-be-dir?) (split-path (path->complete-path source-path)))
  dir)

;; page-name -> record, for every page that has one.
(define (all-records source-path)
  (define dir (xref-dir source-path))
  (define pages (dir-of source-path))
  (if (directory-exists? dir)
      (for*/hash ([f (in-list (directory-list dir))]
                  #:when (regexp-match? #rx"\\.rktd$" (path->string f))
                  #:when (page-has-source? pages (regexp-replace #rx"\\.rktd$" (path->string f) ""))
                  [rec (in-value (with-handlers ([exn:fail? (lambda (e) #f)])
                                   (file->value (build-path dir f))))]
                  #:when (hash? rec))
        (values (regexp-replace #rx"\\.rktd$" (path->string f) "") rec))
      (hash)))

(define (record-ref rec key [default '()])
  (if (hash? rec) (hash-ref rec key default) default))

(module+ test
  (require rackunit)
  (define dir (make-temporary-file "xrefdb-test-~a" 'directory))
  (define src (build-path dir "a.html.pm"))
  (display-to-file "#lang pollen\n" src)
  (define rec (hash 'title "A" 'labels (hash "fn:x" '(note 3 "note-3")) 'links '("b.html") 'index '()))
  (write-record! src "a.html" rec)
  (check-equal? (read-record src "a.html") rec)
  (check-false (read-record src "b.html"))
  (check-equal? (hash-keys (all-records src)) '("a.html"))
  ;; Unchanged content leaves the file alone, so the watchlist does not fire.
  (define t0 (file-or-directory-modify-seconds (build-path dir "xref" "a.html.rktd")))
  (sleep 1.1)
  (write-record! src "a.html" rec)
  (check-equal? (file-or-directory-modify-seconds (build-path dir "xref" "a.html.rktd")) t0)
  ;; A record whose page has gone no longer counts; a poly source counts.
  (write-record! src "gone.html" rec)
  (write-record! src "b.html" rec)
  (display-to-file "#lang pollen\n" (build-path dir "b.poly.pm"))
  (check-false (read-record src "gone.html"))
  (check-equal? (sort (hash-keys (all-records src)) string<?) '("a.html" "b.html"))
  (delete-directory/files dir))
