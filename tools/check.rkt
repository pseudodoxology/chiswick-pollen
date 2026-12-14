#lang racket/base

;; check.rkt — check a published site before it is deployed.
;;
;;     racket tools/check.rkt [publish-folder]
;;
;; The folder defaults to the project's publish folder (config.rkt). Exits
;; non-zero, listing every problem, if any of these fails:
;;
;;   sources   nothing that should stay private reached the folder: Pollen
;;             sources, Racket code, the .ltx intermediate, scripts, notes;
;;   links     every link from one page of the site to another, and every
;;             #fragment, lands on a file that exists and an id that is on it;
;;   xrefs     no page still prints an unresolved cross-reference (from an
;;             @xref into a page that had not been built: render again);
;;   stamps    every "?v=" stamp on a stylesheet or script link is a hash of
;;             the file as published, so no browser keeps a stale copy;
;;   feed      feed.xml is well-formed XML, every item has its title, link,
;;             guid, date and full text, and the full text has no relative
;;             links (a feed reader would resolve them against the wrong site);
;;   sitemap   sitemap.xml is well-formed and every page it lists exists;
;;   books     every .epub is a zip whose first entry is an uncompressed
;;             "mimetype" saying application/epub+zip, with a package file;
;;             every .pdf begins %PDF;
;;   bibtex    the BibTeX download (any .bib in the folder) is valid BibTeX,
;;             run through BibTeX itself; has exactly the works the
;;             Bibliography page lists, each key once; and carries no field
;;             outside lib/bibtex.rkt's public list.
;;
;; Pollen's own `raco pollen render --dry-run` only lists the sources it would
;; render, stale or not, so it cannot catch any of this.

(require racket/contract racket/file racket/list racket/path racket/port racket/string
         racket/system racket/match racket/runtime-path
         file/sha1 file/unzip net/uri-codec xml
         "../config.rkt")

(provide (contract-out [check-site (path-string? . -> . (listof string?))]))

(define-runtime-path pollen-rkt "../pollen.rkt")
(define-runtime-path project "..")

;; ---------------------------------------------------------------------------
;; Reading pages. The pages are Pollen's own output, so attributes are always
;; double-quoted; a scan of the tags is enough, and needs no HTML parser.

(define (unescape s)
  (for/fold ([s s]) ([pair (in-list '(("&quot;" . "\"") ("&#39;" . "'") ("&lt;" . "<")
                                      ("&gt;" . ">") ("&amp;" . "&")))])
    (string-replace s (car pair) (cdr pair))))

(struct page (ids links unresolved) #:transparent)

(define (read-page path)
  (define text (file->string path))
  (define ids (mutable-set))
  (define links '())
  (define unresolved 0)
  (for ([tag (in-list (regexp-match* #px"<([a-zA-Z][a-zA-Z0-9]*)(\\s[^>]*)?>" text #:match-select values))])
    (define name (string-downcase (cadr tag)))
    (define attrs (for/hash ([m (in-list (regexp-match* #px"([a-zA-Z_:][-a-zA-Z0-9_:.]*)=\"([^\"]*)\""
                                                        (or (caddr tag) "") #:match-select cdr))])
                    (values (string-downcase (car m)) (unescape (cadr m)))))
    (cond [(hash-ref attrs "id" #f) => (lambda (id) (set-add! ids id))])
    (when (equal? name "a")
      (cond [(hash-ref attrs "name" #f) => (lambda (n) (set-add! ids n))]))
    (for ([k (in-list '("href" "src"))])
      (cond [(hash-ref attrs k #f) => (lambda (url) (set! links (cons (list k url) links)))]))
    (when (member "xref-unresolved" (string-split (hash-ref attrs "class" "")))
      (set! unresolved (add1 unresolved))))
  (page ids (reverse links) unresolved))

(define (mutable-set) (make-hash))
(define (set-add! h k) (hash-set! h k #t))
(define (set-member? h k) (hash-ref h k #f))

;; A link into the site, as (path . fragment), or #f for one out of it. A link
;; to the site's own address (config.rkt, site-url) is a link into it.
(define (internal url)
  (cond
    [(regexp-match? #rx"^(mailto|tel|data|javascript):" url) #f]
    [(regexp-match? #rx"^([a-zA-Z][a-zA-Z0-9+.-]*:)?//" url)
     (define site (string-trim site-url "/" #:left? #f))
     (and (or (equal? url site) (regexp-match? (regexp (string-append "^" (regexp-quote site) "[/?#]")) url))
          (split-url (substring url (string-length site))))]
    [else (split-url url)]))

(define (split-url rest)
  (match-define (list _ path _ frag) (regexp-match #rx"^([^?#]*)(\\?[^#]*)?(?:#(.*))?$" rest))
  (cons (uri-decode path) (or frag "")))

;; Where a link from page `from` (a path in the folder, with / separators) lands.
(define (resolve from path)
  (define target
    (cond
      [(equal? path "") from]
      [(string-prefix? path "/") (let ([p (string-trim path "/" #:right? #f)]) (if (equal? p "") "index.html" p))]
      [else (normalize (string-append (dirname from) path))]))
  (if (or (equal? target "") (string-suffix? target "/"))
      (string-append target "index.html")
      target))

(define (dirname p) (match (regexp-match #rx"^(.*/)[^/]*$" p) [(list _ d) d] [_ ""]))

(define (normalize p)
  (string-join
   (reverse
    (for/fold ([acc '()]) ([part (in-list (string-split p "/" #:trim? #f))])
      (cond [(member part '("" ".")) acc]
            [(equal? part "..") (if (null? acc) acc (cdr acc))]
            [else (cons part acc)])))
   "/"))

;; ---------------------------------------------------------------------------
;; The checks. Each returns a list of problems, as strings.

(define private-suffixes
  '(".pm" ".pp" ".p" ".ptree" ".rkt" ".rktd" ".csl" ".ltx" ".py" ".ps1" ".sh" ".md" ".orig" ".rej" ".bak" "~"))

;; Source files, leftovers and dotfiles (git's, an editor's, the system's),
;; and the working bibliography (config.rkt's bibliography-file), which may
;; hold local file paths, abstracts and private notes: the public download is
;; the .bib.pp's, written through lib/bibtex.rkt.
(define (check-sources root files)
  (define working-bib (build-path project bibliography-file))
  (define working-bytes (and (file-exists? working-bib) (file->bytes working-bib)))
  (for/list ([f (in-list files)]
             #:when (or (for/or ([s (in-list private-suffixes)]) (string-suffix? f s))
                        (regexp-match? #rx"(^|/)[.]" f)
                        (and working-bytes (string-suffix? f ".bib")
                             (equal? (file->bytes (build-path root f)) working-bytes))))
    (format "~a: a source file, published" f)))

(define (check-links root pages)
  (append*
   (for/list ([(name pg) (in-hash pages)])
     (append
      (if (zero? (page-unresolved pg))
          '()
          (list (format "~a: ~a unresolved cross-reference(s) (render again)" name (page-unresolved pg))))
      (for*/list ([l (in-list (page-links pg))]
                  [hit (in-value (internal (cadr l)))]
                  #:when hit
                  [problem (in-value (link-problem root pages name (car l) (cadr l) hit))]
                  #:when problem)
        problem)))))

(define (link-problem root pages name attr url hit)
  (define target0 (resolve name (car hit)))
  (define target
    (cond [(file-exists? (build-path root target0)) target0]
          ;; a server may serve /labor as labor.html
          [(file-exists? (build-path root (string-append target0 ".html"))) (string-append target0 ".html")]
          [else #f]))
  (cond
    [(not target) (format "~a: ~a=~s -> no file ~a" name attr url target0)]
    [(and (not (equal? (cdr hit) "")) (string-suffix? target ".html")
          (not (set-member? (page-ids (hash-ref pages target)) (cdr hit))))
     (format "~a: ~s -> no id ~s on ~a" name url (cdr hit) target)]
    [else #f]))

(define (check-stamps root files)
  (define hashes (make-hash))
  (define (hash-of rel)
    (hash-ref! hashes rel
               (lambda ()
                 (define f (build-path root rel))
                 (and (file-exists? f) (substring (call-with-input-file f sha1) 0 10)))))
  (remove-duplicates
   (for*/list ([f (in-list files)]
               #:when (string-suffix? f ".html")
               [m (in-list (regexp-match* #px"((?:\\.\\./)*)([A-Za-z0-9_./-]+\\.(?:css|js))\\?v=([0-9A-Za-z]+)"
                                          (file->string (build-path root f)) #:match-select cdr))]
               [rel (in-value (normalize (string-append (dirname f) (car m) (cadr m))))]
               [h (in-value (hash-of rel))]
               #:unless (equal? h (caddr m)))
     (if h
         (format "~a: ~a is stamped ~a, but the published file is ~a (render again)" f rel (caddr m) h)
         (format "~a: links ~a, which is not published" f rel)))))

;; The text of an element, whatever mix of strings, entities and CDATA it is.
(define (text-of x)
  (match x
    [(? string?) x]
    [(? symbol?) (case x [(lt) "<"] [(gt) ">"] [(amp) "&"] [(quot) "\""] [(apos) "'"] [else ""])]
    [(? exact-integer?) (string (integer->char x))]
    [(? cdata?) (regexp-replace* #rx"^<!\\[CDATA\\[|\\]\\]>$" (cdata-string x) "")]
    [(list* (? symbol?) (? list?) kids) (apply string-append (map text-of kids))]
    [_ ""]))

(define (children-named x name)
  (match x
    [(list* (? symbol? tag) (? list?) kids)
     (append (if (eq? tag name) (list x) '())
             (append-map (lambda (k) (children-named k name)) kids))]
    [_ '()]))

(define (read-xexpr path)
  (parameterize ([collapse-whitespace #f] [xexpr-drop-empty-attributes #f])
    (xml->xexpr (document-element (call-with-input-file path read-xml)))))

(define (check-feed root)
  (define feed (build-path root "feed.xml"))
  (cond
    [(not (file-exists? feed)) '("feed.xml is missing")]
    [else
     (with-handlers ([exn:fail? (lambda (e) (list (format "feed.xml: not well-formed XML: ~a" (exn-message e))))])
       (define items (children-named (read-xexpr feed) 'item))
       (if (null? items)
           '("feed.xml: no items")
           (append*
            (for/list ([it (in-list items)])
              (define (field k) (string-trim (apply string-append (map text-of (children-named it k)))))
              (define title (let ([t (field 'title)]) (if (> (string-length t) 40) (substring t 0 40) t)))
              (define body (field 'content:encoded))
              (append
               (for/list ([k (in-list '(title link guid pubDate))] #:when (equal? (field k) ""))
                 (format "feed.xml: item ~s has no ~a" title k))
               (if (equal? body "") (list (format "feed.xml: item ~s has no full text" title)) '())
               (for/list ([u (in-list (regexp-match* #px"(?:href|src)=\"([^\"]+)\"" body #:match-select cadr))]
                          #:unless (regexp-match? #px"^([a-zA-Z][a-zA-Z0-9+.-]*:|#)" u))
                 (format "feed.xml: item ~s has a relative link ~s" title u)))))))]))

(define (check-sitemap root)
  (define sm (build-path root "sitemap.xml"))
  (cond
    [(not (file-exists? sm)) '()]
    [else
     (with-handlers ([exn:fail? (lambda (e) (list (format "sitemap.xml: not well-formed XML: ~a" (exn-message e))))])
       (for*/list ([loc (in-list (children-named (read-xexpr sm) 'loc))]
                   [url (in-value (string-trim (text-of loc)))]
                   [hit (in-value (internal url))]
                   [path (in-value (let ([p (string-trim (if hit (car hit) "") "/" #:right? #f)])
                                     (if (equal? p "") "index.html" p)))]
                   #:unless (file-exists? (build-path root path)))
         (format "sitemap.xml: lists ~a, which is not built" url)))]))

;; An EPUB's first entry must be "mimetype", stored, not compressed, so a
;; reader can identify the file from its first bytes: read the zip's first
;; local header directly (signature, method, sizes, name, data).
(define (epub-problems f)
  (define name (file-name-from-path f))
  (define bs (file->bytes f))
  (define (u16 at) (integer-bytes->integer bs #f #f at (+ at 2)))
  (define (u32 at) (integer-bytes->integer bs #f #f at (+ at 4)))
  (cond
    [(or (< (bytes-length bs) 30) (not (equal? (subbytes bs 0 4) #"PK\3\4")))
     (list (format "~a: not a zip file" name))]
    [else
     (define n (u16 26))
     (define start (+ 30 n (u16 28)))
     (define size (u32 18))
     (append
      (if (and (zero? (u16 8))
               (equal? (subbytes bs 30 (+ 30 n)) #"mimetype")
               (<= (+ start size) (bytes-length bs))
               (equal? (subbytes bs start (+ start size)) #"application/epub+zip"))
          '()
          (list (format "~a: mimetype is not the first, uncompressed entry" name)))
      (with-handlers ([exn:fail? (lambda (e) (list (format "~a: not a readable zip file" name)))])
        (define dir (call-with-input-file f read-zip-directory))
        (if (for/or ([e (in-list (zip-directory-entries dir))])
              (regexp-match? #rx"\\.opf$" (if (bytes? e) (bytes->string/utf-8 e #\?) (format "~a" e))))
            '()
            (list (format "~a: no package (.opf) file" name)))))]))

(define (check-books root files)
  (append*
   (for/list ([f (in-list files)])
     (define full (build-path root f))
     (cond
       [(string-suffix? f ".epub") (epub-problems full)]
       [(string-suffix? f ".pdf")
        (if (equal? (call-with-input-file full (lambda (in) (read-bytes 5 in))) #"%PDF-")
            '()
            (list (format "~a: does not begin %PDF- (an HTML render named .pdf?)" f)))]
       [else '()]))))

;; ---------------------------------------------------------------------------
;; The BibTeX download. lib/bibtex.rkt writes only these fields and types.

(define allowed-fields
  '("author" "editor" "note" "key" "title" "booktitle" "journal" "edition" "series" "volume"
    "number" "pages" "publisher" "address" "year" "month" "isbn" "issn" "doi" "url"))
(define bibtex-types
  '("book" "article" "incollection" "inbook" "phdthesis" "mastersthesis" "inproceedings"
    "proceedings" "techreport" "unpublished" "misc" "manual" "booklet"))

(define (check-bibtex root files)
  (define bibs (filter (lambda (f) (and (string-suffix? f ".bib") (not (regexp-match? #rx"/" f)))) files))
  (append* (for/list ([b (in-list bibs)]) (bib-problems root b))))

(define (bib-problems root name)
  (define text (file->string (build-path root name)))
  (define entries (regexp-match* #px"(?m:^@(\\w+)\\{([^,\\s]+),)" text #:match-select cdr))
  (define keys (map cadr entries))
  (define (fail fmt . args) (list (string-append name ": " (apply format fmt args))))
  (define dups (remove-duplicates (filter (lambda (k) (> (count (lambda (x) (equal? x k)) keys) 1)) keys)))
  (define bad-types (remove-duplicates (filter (lambda (t) (not (member t bibtex-types))) (map car entries))))
  (define fields (remove-duplicates (regexp-match* #px"(?m:^\\s+(\\w+)\\s*=)" text #:match-select cadr)))
  (define extra (sort (filter (lambda (f) (not (member f allowed-fields))) fields) string<?))
  (define bib-page (build-path root "bibliography.html"))
  (define listed (if (file-exists? bib-page)
                     (length (regexp-match-positions* #rx"class=\"bib-entry\"" (file->string bib-page)))
                     0))
  (cond
    [(null? keys) (fail "no entries")]
    [(pair? dups) (fail "duplicate keys: ~a" (string-join dups ", "))]
    [(pair? bad-types) (fail "non-BibTeX entry types: ~a" (string-join bad-types ", "))]
    [(pair? extra) (fail "fields outside the public list: ~a" (string-join extra ", "))]
    [(not (= listed (length keys)))
     (fail "the Bibliography page lists ~a works, the BibTeX file ~a" listed (length keys))]
    [else (run-bibtex name text keys fail)]))

;; BibTeX itself, style plain, every entry cited, in a scratch folder.
(define (run-bibtex name text keys fail)
  (define exe (or (find-executable-path "bibtex") (find-executable-path "bibtex.exe")))
  (cond
    [(not exe) (fail "bibtex is not on the PATH (install TeX Live or MiKTeX)")]
    [else
     (define dir (make-temporary-file "check-bib-~a" 'directory))
     (dynamic-wind
      void
      (lambda ()
        (display-to-file text (build-path dir "check.bib"))
        (display-to-file "\\relax\n\\citation{*}\n\\bibstyle{plain}\n\\bibdata{check}\n" (build-path dir "check.aux"))
        (define out (open-output-string))
        (define code
          (parameterize ([current-directory dir] [current-output-port out] [current-error-port out])
            (system*/exit-code exe "check")))
        (define (read-in f) (let ([p (build-path dir f)]) (if (file-exists? p) (file->string p) "")))
        (define blg (let ([b (read-in "check.blg")]) (if (equal? b "") (get-output-string out) b)))
        (define made (length (regexp-match-positions* #rx"\\\\bibitem" (read-in "check.bbl"))))
        ;; An anonymous work (no author or editor) carries a key for sorting,
        ;; and the plain style still warns that it has no names: expected.
        (define keyed
          (for/list ([e (in-list (regexp-split #rx"\n@" text))]
                     #:when (regexp-match? #px"(?m:^\\s+key\\s*=)" e)
                     [m (in-value (regexp-match #px"^\\s*@?\\w+\\{([^,\\s]+)," e))]
                     #:when m)
            (cadr m)))
        (define problems
          (for/list ([l (in-list (string-split blg "\n"))]
                     #:when (regexp-match? #rx"error message|^Warning--|I was expecting|I'm skipping" l)
                     #:unless (match (regexp-match #px"^Warning--empty author and editor in (\\S+)" l)
                                [(list _ k) (member k keyed)]
                                [_ #f]))
            l))
        (cond
          [(or (not (memv code '(0 1))) (pair? problems))
           (fail "BibTeX:\n  ~a" (string-join (if (pair? problems) problems (list (get-output-string out))) "\n  "))]
          [(not (= made (length keys))) (fail "BibTeX formatted ~a of ~a entries" made (length keys))]
          [else
           (printf "~a: ~a entries, valid BibTeX, public fields only\n" name (length keys))
           '()]))
      (lambda () (delete-directory/files dir #:must-exist? #f)))]))

;; ---------------------------------------------------------------------------

(define (check-site root)
  (define files
    (sort (for/list ([f (in-directory root)] #:when (file-exists? f))
            (string-join (map path->string (explode-path (find-relative-path (simple-form-path root) (simple-form-path f)))) "/"))
          string<?))
  (define pages
    (for/hash ([f (in-list files)] #:when (string-suffix? f ".html"))
      (values f (read-page (build-path root f)))))
  (printf "checked ~a pages\n" (hash-count pages))
  (append (check-sources root files)
          (sort (check-links root pages) string<?)
          (check-stamps root files)
          (check-feed root)
          (check-sitemap root)
          (check-books root files)
          (check-bibtex root files)))

(module+ main
  (define root
    (match (current-command-line-arguments)
      [(vector dir) dir]
      [(vector) (dynamic-require `(submod ,pollen-rkt setup) 'publish-directory)]))
  (define problems (check-site root))
  (for ([p (in-list problems)]) (printf "  PROBLEM ~a\n" p))
  (exit (if (null? problems) 0 1)))
