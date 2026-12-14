#lang racket/base

;; bibtex.rkt — the site's public BibTeX file (works.bib.pp).
;;
;; The bibliography (config.rkt's bibliography-file) is often biblatex, and a
;; working file: entries may carry `file` (local paths), abstracts and private notes.
;; The download is neither. Each cited entry is parsed and written again as
;; plain BibTeX with a fixed list of fields, so nothing reaches the public file
;; unless it is named below:
;;   biblatex      -> BibTeX
;;   location      -> address
;;   journaltitle  -> journal
;;   date          -> year (and month, when the date gives one)
;;   issue         -> number (when there is no number)
;;   subtitle      -> joined to the title with a colon
;;   translator    -> note ("Translated by …"): BibTeX has no translator field
;;   editor        -> note ("Edited by …") on a book or chapter that also has
;;                    an author, since BibTeX's styles cannot use both there
;;   no author or editor -> a `key` field, which BibTeX sorts by
;; Entry types BibTeX does not know become the nearest standard one.

(require racket/string racket/list racket/file racket/contract)

(provide
 (contract-out
  [export-bibtex (->* ((listof string?) path-string?) (#:header string?) string?)]
  [parse-bib (-> string? (listof (list/c string? string? (listof (cons/c string? string?)))))]))

;; Fields copied (after the renames above), in this order.
(define kept-fields
  '("author" "editor" "title" "booktitle" "journal" "edition" "series"
    "volume" "number" "pages" "publisher" "address" "year" "month" "note" "key"
    "isbn" "issn" "doi" "url"))

;; "Bennett, Kate and Hoover, Benjamin B" -> "Kate Bennett and Benjamin B Hoover"
(define (readable-names s)
  (define names
    (for/list ([n (in-list (regexp-split #px"\\s+and\\s+" s))])
      (define parts (map string-trim (string-split n ",")))
      (if (= (length parts) 2) (string-append (cadr parts) " " (car parts)) n)))
  (cond
    [(= (length names) 1) (car names)]
    [(= (length names) 2) (string-append (car names) " and " (cadr names))]
    [else (string-append (string-join (drop-right names 1) ", ") ", and " (last names))]))

(define type-map
  (hash "book" "book" "article" "article" "incollection" "incollection"
        "inbook" "inbook" "collection" "book" "mvbook" "book" "thesis" "phdthesis"
        "phdthesis" "phdthesis" "mastersthesis" "mastersthesis" "inproceedings" "inproceedings"
        "proceedings" "proceedings" "report" "techreport" "techreport" "techreport"
        "unpublished" "unpublished" "online" "misc" "misc" "misc" "manual" "manual"
        "booklet" "booklet"))

(define months '#("jan" "feb" "mar" "apr" "may" "jun" "jul" "aug" "sep" "oct" "nov" "dec"))

;; parse-bib : string -> (listof (list type key (listof (cons field value))))
;; Values keep their inner text (braces balanced, outer braces or quotes off).
(define (parse-bib text)
  (define n (string-length text))
  (define (skip-ws i) (if (and (< i n) (char-whitespace? (string-ref text i))) (skip-ws (add1 i)) i))
  (define (read-braced i) ; i at "{"; returns (values inner next-index)
    (let loop ([j (add1 i)] [depth 1])
      (cond
        [(>= j n) (error 'parse-bib "unbalanced braces from ~a" i)]
        [(char=? (string-ref text j) #\\) (loop (+ j 2) depth)]
        [(char=? (string-ref text j) #\{) (loop (add1 j) (add1 depth))]
        [(char=? (string-ref text j) #\})
         (if (= depth 1) (values (substring text (add1 i) j) (add1 j)) (loop (add1 j) (sub1 depth)))]
        [else (loop (add1 j) depth)])))
  (define (read-quoted i)
    (let loop ([j (add1 i)] [depth 0])
      (cond
        [(>= j n) (error 'parse-bib "unterminated quote from ~a" i)]
        [(char=? (string-ref text j) #\{) (loop (add1 j) (add1 depth))]
        [(char=? (string-ref text j) #\}) (loop (add1 j) (sub1 depth))]
        [(and (char=? (string-ref text j) #\") (= depth 0)) (values (substring text (add1 i) j) (add1 j))]
        [else (loop (add1 j) depth)])))
  (define (read-bare i)
    (let loop ([j i])
      (if (and (< j n) (not (memv (string-ref text j) '(#\, #\} #\space #\newline #\return #\tab))))
          (loop (add1 j))
          (values (substring text i j) j))))
  (let entries ([i 0] [acc '()])
    (define at (let find ([j i]) (cond [(>= j n) #f] [(char=? (string-ref text j) #\@) j] [else (find (add1 j))])))
    (cond
      [(not at) (reverse acc)]
      [else
       (define m (regexp-match-positions #px"^@([A-Za-z]+)\\s*\\{\\s*([^,\\s]+)\\s*," text at))
       (cond
         [(not m) (entries (add1 at) acc)] ; @comment, @string and the like
         [else
          (define type (string-downcase (substring text (car (cadr m)) (cdr (cadr m)))))
          (define key (substring text (car (caddr m)) (cdr (caddr m))))
          (let fields ([j (cdr (car m))] [fs '()])
            (define k (skip-ws j))
            (cond
              [(>= k n) (reverse (cons (list type key (reverse fs)) acc))]
              [(char=? (string-ref text k) #\,) (fields (add1 k) fs)]
              [(char=? (string-ref text k) #\})
               (entries (add1 k) (cons (list type key (reverse fs)) acc))]
              [else
               (define fm (regexp-match-positions #px"^([A-Za-z][A-Za-z0-9_-]*)\\s*=\\s*" text k))
               (unless fm (error 'parse-bib "bad field in ~a near ~s" key (substring text k (min n (+ k 40)))))
               (define name (string-downcase (substring text (car (cadr fm)) (cdr (cadr fm)))))
               (define v (cdr (car fm)))
               (define-values (value next)
                 (case (string-ref text v)
                   [(#\{) (read-braced v)]
                   [(#\") (read-quoted v)]
                   [else (read-bare v)]))
               (fields next (cons (cons name value) fs))]))])])))

(define (clean s) (string-normalize-spaces s))

;; One parsed entry, as plain BibTeX with only the kept fields.
(define (entry->bibtex e)
  (define-values (type key fs) (apply values e))
  (define (get f) (let ([p (assoc f fs)]) (and p (clean (cdr p)))))
  (define date (get "date"))
  (define dm (and date (regexp-match #px"^(\\d{4})(?:-(\\d{2}))?" date)))
  (define year (or (and dm (cadr dm)) (get "year")))
  (define month (and dm (caddr dm) (let ([i (sub1 (string->number (caddr dm)))])
                                       (and (<= 0 i 11) (vector-ref months i)))))
  (define title (let ([t (get "title")] [s (get "subtitle")])
                  (if (and t s) (string-append t ": " s) t)))
  (define author (get "author"))
  (define bibtype (hash-ref type-map type "misc"))
  ;; In @incollection the editor is the volume's, which BibTeX expects;
  ;; on a book that has an author it can only go in the note.
  (define editor-in-note? (and author (get "editor") (member bibtype '("book" "inbook")) #t))
  (define note
    (let ([parts (filter values
                         (list (and editor-in-note? (string-append "Edited by " (readable-names (get "editor"))))
                               (and (get "translator") (string-append "Translated by " (readable-names (get "translator"))))))])
      (and (pair? parts) (string-append (string-join parts ". ") "."))))
  (define values-by-field
    (hash "author" author "editor" (and (not editor-in-note?) (get "editor"))
          "note" note
          "key" (and (not author) (not (get "editor")) title
                     (car (regexp-match #px"^[^:,.]+" (regexp-replace* #px"[{}]" title ""))))
          "title" title "booktitle" (get "booktitle")
          "journal" (or (get "journal") (get "journaltitle"))
          "edition" (get "edition") "series" (get "series") "volume" (get "volume")
          "number" (or (get "number") (get "issue")) "pages" (get "pages")
          "publisher" (get "publisher") "address" (or (get "address") (get "location"))
          "year" year "month" (or month (get "month"))
          "isbn" (get "isbn") "issn" (get "issn") "doi" (get "doi") "url" (get "url")))
  (define present (filter (lambda (f) (hash-ref values-by-field f #f)) kept-fields))
  (define width (apply max 4 (map string-length present)))
  (string-append
   (format "@~a{~a,\n" bibtype key)
   (string-join
    (for/list ([f (in-list present)])
      (define v (hash-ref values-by-field f))
      ;; month is a bare macro (jan … dec), everything else braced
      (format "  ~a = ~a" (string-append f (make-string (- width (string-length f)) #\space))
              (if (and (equal? f "month") (member v (vector->list months))) v (format "{~a}" v))))
    ",\n")
   "\n}"))

;; export-bibtex : (listof string) path -> string
;; The entries for keys, in the order given; keys not in the file are skipped.
(define (export-bibtex keys bib-path #:header [header "% Works cited on this site, as BibTeX."])
  (define entries (for/hash ([e (in-list (parse-bib (file->string bib-path)))])
                    (values (cadr e) e)))
  (string-append
   header "\n\n"
   (string-join (for*/list ([k (in-list keys)] [e (in-value (hash-ref entries k #f))] #:when e)
                  (entry->bibtex e))
                "\n\n")
   "\n"))

(module+ test
  (require rackunit)
  (define sample #<<BIB
@BOOK{A2000-x,
  title     = {The making of {Percy's} \textit{Reliques}},
  subtitle  = {A study},
  author    = {Groom, Nick},
  location  = {Oxford},
  date      = {1999-05},
  file      = {C:/secret/path.pdf},
  abstract  = {private}
}

@ARTICLE{B2001-y,
  journaltitle = {Journal of the history of ideas},
  issue = 2, title = "Ossian",
  date = {1998}
}
BIB
    )
  (define p (parse-bib sample))
  (check-equal? (map cadr p) '("A2000-x" "B2001-y"))
  (define a (entry->bibtex (car p)))
  (check-false (regexp-match? #rx"secret|private|file|abstract" a))
  (check-true (regexp-match? #px"title += " a))
  (check-true (string-contains? a "{The making of {Percy's} \\textit{Reliques}: A study}"))
  (check-true (regexp-match? #px"address += \\{Oxford\\}" a))
  (check-true (regexp-match? #px"month += may" a))
  (define c (entry->bibtex (car (parse-bib "@BOOK{C,\n author = {Aubrey, John},\n editor = {Bennett, Kate},\n translator = {Grafton, Anthony and Most, Glenn W},\n title = {Lives}\n}"))))
  (check-false (regexp-match? #rx"editor|translator" c))
  (check-true (string-contains? c "{Edited by Kate Bennett. Translated by Anthony Grafton and Glenn W Most.}"))
  (define d (entry->bibtex (car (parse-bib "@BOOK{D,\n title = {Lectures on {Gold}, for emigrants}\n}"))))
  (check-true (string-contains? d "{Lectures on Gold}"))
  (define b (entry->bibtex (cadr p)))
  (check-true (regexp-match? #rx"^@article{B2001-y," b))
  (check-true (regexp-match? #rx"journal = {Journal of the history of ideas}" b))
  (check-true (regexp-match? #rx"number  = {2}" b)))
