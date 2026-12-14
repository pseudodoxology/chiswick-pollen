#lang racket/base

;; render.rkt — the two back ends.
;;
;; Both consume the same resolved AST and the same note list. Neither computes
;; a number, formats a citation, or decides what a note says; they only decide
;; what a note *looks like*. Everything a reader could compare between the PDF
;; and the web page has already been settled by the time control reaches here.

(require txexpr
         racket/list
         racket/string
         racket/format
         ;; define-component: an element's CSS sits beside the code that draws
         ;; it, and styles.css.pp gathers it (see components.rkt).
         racket/contract
         "components.rkt")

(provide
 (contract-out
  [render-document (->* (#:target (or/c 'html 'epub 'ltx 'pdf)
                         #:body txexpr?
                         #:notes (listof (list/c exact-positive-integer? list?))
                         #:bibliography list?)
                        (#:bibnote list?
                         #:footer list?
                         #:referrers (listof (list/c string? string?))
                         #:site-url (or/c string? #f)
                         #:initials? boolean?
                         #:tailpiece? boolean?)
                        any/c)]
  [html-fragment (-> list? list?)]
  [latex-escape (-> string? string?)]
  [static-article (->* (txexpr?) (#:link-base (or/c string? #f) #:media-base (or/c string? #f)) txexpr?)]))

;; Pollen-level elements to HTML x-expressions, outside a whole document: the
;; essay template uses it for a post's previous/next links.
(define (html-fragment elements)
  (splice-@ (map (lambda (e) (html-element e (hash))) elements)))

(define (render-document #:target target #:body body #:notes notes
                         #:bibnote [bibnote '()] #:bibliography bibliography
                         #:footer [footer '()]
                         #:referrers [referrers '()]
                         #:site-url [site-url #f]
                         #:initials? [initials? #f]
                         #:tailpiece? [tailpiece? #f])
  (case target
    [(html) (html-document body notes bibnote bibliography initials? footer referrers tailpiece?)]
    ;; The e-book is the web page made plain (static-article, below), so it
    ;; cannot say anything the page does not.
    [(epub) (static-article (html-document body notes bibnote bibliography #f footer '())
                            #:link-base site-url)]
    [else (latex-document body notes bibnote bibliography)]))

;; ===========================================================================
;; Plain HTML: the e-book and the feed
;;
;; The web page is built for a reader with the site's stylesheet and script:
;; notes sit inside the paragraph and essay.js moves them, the initial is an
;; image mask with the word repeated for screen readers, verse lines are
;; spans the stylesheet breaks. Without the stylesheet and script — in an
;; e-book, in a feed reader, in a converter — that markup reads wrongly.
;; static-article rewrites a page into ordinary HTML:
;;   - notes become standard footnotes, in the markup pandoc writes and reads
;;     (a.footnote-ref -> section.footnotes), so pandoc turns them into real
;;     EPUB footnotes that pop up in the reader;
;;   - the initial goes back to a plain first word;
;;   - verse lines end in <br>;
;;   - a section head becomes "<h2>I. Title</h2>";
;;   - site furniture (contents list, breadcrumbs, the notes checkbox) goes.
;; #:link-base makes relative links absolute: in an e-book or a feed item a
;; link to another essay must go to the site, not to a file beside the reader.
;; #:media-base does the same for images — for the feed only; the e-book keeps
;; them relative so pandoc can find the files and pack them in.
;; A link to a note (#note-12) is renamed to the footnote's anchor (#fn12).
;; ===========================================================================

(define (static-article article #:link-base [link-base #f] #:media-base [media-base #f])
  (define notes '())
  (define (absolute u base)
    (cond
      [(not base) u]
      [(regexp-match? #rx"^([a-zA-Z][a-zA-Z0-9+.-]*:|#)" u) u]
      [else (string-append base "/" (regexp-replace #rx"^(\\./)+" u ""))]))
  (define (fix-attrs attrs)
    (for/list ([a (in-list attrs)])
      (case (car a)
        [(href) (list 'href (absolute (regexp-replace #rx"^#note-([0-9]+)$" (cadr a) "#fn\\1") link-base))]
        [(src) (list 'src (absolute (cadr a) media-base))]
        [else a])))
  (define (walk e)
    (cond
      [(not (txexpr? e)) (list e)]
      [else
       (define tag (get-tag e))
       (define cls (attr-ref e 'class ""))
       (cond
         [(equal? (attr-ref e 'aria-hidden #f) "true") '()]
         [(and (eq? tag 'nav) (member cls '("contents" "crumbs" "post-nav"))) '()]
         [(and (eq? tag 'span) (equal? cls "sr-only")) (append-map walk (get-elements e))]
         [(and (eq? tag 'span) (equal? cls "noteref"))
          (define n (attr-ref e 'data-for))
          (define body (findf (lambda (k) (and (txexpr? k) (equal? (attr-ref k 'class #f) "note-body")))
                              (get-elements e)))
          (define text (findf (lambda (k) (and (txexpr? k) (equal? (attr-ref k 'class #f) "note-text")))
                              (get-elements body)))
          (set! notes (cons (list n (append-map walk (get-elements text))) notes))
          (list `(a ((href ,(format "#fn~a" n)) (class "footnote-ref") (id ,(format "fnref~a" n))
                     (role "doc-noteref"))
                    (sup () ,n)))]
         [(and (eq? tag 'span) (equal? cls "v")) (append (append-map walk (get-elements e)) (list '(br ())))]
         [(and (eq? tag 'span) (equal? cls "sc"))
          (list `(span ((class "smallcaps")) ,@(append-map walk (get-elements e))))]
         [(and (eq? tag 'div) (equal? cls "section-head"))
          (define roman (attr-ref e 'data-roman #f))
          (define h2 (findf (lambda (k) (and (txexpr? k) (eq? (get-tag k) 'h2))) (get-elements e)))
          (list `(h2 (,@(if (attrs-have-key? e 'id) `((id ,(attr-ref e 'id))) '()))
                     ,@(if roman (list (string-append roman ". ")) '())
                     ,@(append-map walk (get-elements h2))))]
         [(and (eq? tag 'ol) (equal? cls "endnotes")) '()]
         ;; pandoc keeps a class on a <div> but drops it from a <p>, and
         ;; reads <cite> as plain text, so the byline, date line, attribution
         ;; and bibliography entries would lose their look in the e-book.
         [(or (and (eq? tag 'p) (not (string=? cls "")) (not (regexp-match? #rx"^body" cls)))
              (and (eq? tag 'cite) (equal? cls "attrib")))
          (define c (if (eq? tag 'cite) "attrib-line" cls))
          (list `(div ((class ,c)) (p () ,@(append-map walk (get-elements e)))))]
         [else (list (txexpr tag (fix-attrs (get-attrs e)) (append-map walk (get-elements e))))])]))
  (define kids (append-map walk (get-elements article)))
  (define ordered (sort notes < #:key (lambda (n) (string->number (car n)))))
  (txexpr 'article (get-attrs article)
          (append kids
                  (if (null? ordered)
                      '()
                      (list `(section ((class "footnotes") (role "doc-endnotes"))
                                      (hr ())
                                      (ol ()
                                          ,@(for/list ([n (in-list ordered)])
                                              `(li ((id ,(format "fn~a" (car n))))
                                                   (p () ,@(cadr n)
                                                      " "
                                                      (a ((href ,(format "#fnref~a" (car n)))
                                                          (class "footnote-back") (role "doc-backlink"))
                                                         "↩︎")))))))))))

;; ===========================================================================
;; HTML
;; ===========================================================================

;; Notes are emitted once, in place, carrying their full text. The display mode
;; is a runtime choice (a data-notes attribute on <html>), not a build-time one:
;; sidenote and inline modes are pure CSS, and the footnote mode *moves* the
;; note bodies to the foot of the article rather than duplicating them, so the
;; document never contains two copies of a note that could drift apart.
(define (html-document body notes bibnote bibliography initials? [footer '()] [referrers '()]
                       [tailpiece? #f])
  (define note-table (for/hash ([n (in-list notes)]) (values (car n) (cadr n))))
  (define blocks (add-contents
                  (splice-@ (map (lambda (e) (html-element e note-table)) (get-elements body)))))
  `(article ((class "essay"))
            ,@(if initials? (add-initials blocks) blocks)
            ;; The tailpiece that ends the text, before its apparatus. Which
            ;; one is the template's (pollen.rkt, ornament-classes).
            ,@(if tailpiece?
                  `((div ((class "tailpiece") (role "presentation"))))
                  '())
            ;; Only the essay pages carry notes; an empty list on About would
            ;; still draw its rule.
            ,@(if (null? notes) '() `((ol ((class "endnotes") (id "endnotes")))))
            ;; Heading, then the note on sources, then the entries — biblatex's
            ;; order for a prenote. With no bibliography there is nothing for the
            ;; note to preface, so it does not print, which is also what
            ;; \printbibliography[prenote=…] does.
            ,@(if (null? bibliography)
                  '()
                  `((section ((class "bibliography"))
                             (h2 () "Works Cited")
                             ,@(for/list ([block (in-list bibnote)])
                                 `(div ((class "bibnote"))
                                       ,@(splice-@ (map (lambda (e) (html-element e note-table))
                                                        block))))
                             ,@(for/list ([entry (in-list bibliography)])
                                 `(p ((class "bib-entry")) ,@entry)))))
            ;; The other essays that link here (pollen.rkt, "Referred to in").
            ,@(if (null? referrers)
                  '()
                  `((aside ((class "referrers") (aria-label "Referred to in"))
                           (h2 () "Referred to in")
                           (ul ()
                               ,@(for/list ([r (in-list referrers)])
                                   `(li () (a ((href ,(car r))) (em () ,(cadr r)))))))))
            ;; A post's previous/next links, after its notes and bibliography.
            ,@(splice-@ (map (lambda (e) (html-element e note-table)) footer))))

;; ---------------------------------------------------------------------------
;; Contents
;;
;; An essay with three or more numbered sections gets a list of them, in the
;; manner of Scribble's local-table-of-contents, just before the first. The
;; numerals and anchors are the ones pollen.rkt gave the heads; nothing here is
;; counted a second time. Fewer than three and the list is longer than the
;; reading it saves.
;; ---------------------------------------------------------------------------

(define (numbered-head? e)
  (and (has-class? e "section-head") (attrs-have-key? e 'data-roman)))

(define (add-contents blocks)
  (define heads (filter numbered-head? blocks))
  (if (< (length heads) 3)
      blocks
      (let-values ([(before after) (splitf-at blocks (lambda (e) (not (numbered-head? e))))])
        (append before
                (list `(nav ((class "contents") (aria-label "Contents"))
                            (h2 ((class "contents-title")) "Contents")
                            (ol ()
                                ,@(for/list ([h (in-list heads)])
                                    `(li ()
                                         (a ((href ,(string-append "#" (attr-ref h 'id))))
                                            (span ((class "contents-num")) ,(attr-ref h 'data-roman))
                                            " "
                                            ,@(get-elements (findf (lambda (k) (and (txexpr? k) (eq? (get-tag k) 'h2)))
                                                                   (get-elements h)))))))))
                after))))

(define-component contents #:css
#<<CSS
/* The contents list (render.rkt, add-contents): an essay of three or more
   numbered sections, set like the bibliography's head, before the first. */
.contents {
  margin: 2.2rem auto 2.6rem;
  padding: 1.1rem 0 1.2rem;
  max-width: 24rem;
  position: relative;
}
/* the Fell knot chain of styles.css, above and below */
.contents::before {
  content: ''; position: absolute; left: 0; right: 0; top: -4px; height: 8px;
  background-color: var(--accent);
  -webkit-mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
  mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
}
.contents::after {
  content: ''; position: absolute; left: 0; right: 0; bottom: -4px; height: 8px;
  background-color: var(--accent);
  -webkit-mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
  mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
}
.contents-title {
  font-variant: small-caps;
  letter-spacing: .13em;
  font-size: .92rem;
  font-weight: 400;
  color: var(--accent);
  text-align: center;
  margin: 0 0 .6rem;
}
.contents ol { list-style: none; margin: 0; padding: 0; }
.contents li { margin: .2rem 0; line-height: 1.35; }
.contents a { color: var(--ink); text-decoration: none; display: grid; grid-template-columns: 2.6rem 1fr; }
.contents a:hover { color: var(--accent); }
.contents-num {
  font-variant: small-caps;
  letter-spacing: .1em;
  color: var(--muted);
  text-align: right;
  padding-right: .7rem;
}
CSS
  )

;; ---------------------------------------------------------------------------
;; Decorated initials
;;
;; On essay-template pages, a post's first body paragraph (when the page has a
;; page title) and the paragraph straight after each section head open with a
;; woodcut initial: images/initials/X.png, an alpha mask the stylesheet fills
;; with the accent colour. The rest of the opening word follows in small
;; capitals; two words when the first is a lone letter ("I wanted").
;;
;; This used to be done by a script in the template after the page loaded,
;; which meant a plain first letter on screen until the script ran, nothing at
;; all without script, and a reflow under the two-pane reader's measurements.
;; Done here, the initial is in the HTML as served.
;; ---------------------------------------------------------------------------

(define (body-paragraph? e)
  (and (txexpr? e) (eq? (get-tag e) 'p) (equal? (attr-ref e 'class #f) "body")))

(define (has-class? e cls)
  (and (txexpr? e)
       (member cls (string-split (attr-ref e 'class "")))
       #t))

(define (add-initials blocks)
  (define post? (for/or ([e (in-list blocks)]) (has-class? e "page-title")))
  (let loop ([es blocks] [prev #f] [first-done? (not post?)] [acc '()])
    (cond
      [(null? es) (reverse acc)]
      [(and (string? (car es)) (string=? (string-trim (car es)) ""))
       (loop (cdr es) prev first-done? (cons (car es) acc))]
      [else
       (define e (car es))
       (define want? (and (body-paragraph? e)
                          (or (not first-done?) (has-class? prev "section-head"))))
       (define out (if want? (or (with-initial e) e) e))
       (loop (cdr es) e (or first-done? (body-paragraph? e)) (cons out acc))])))

;; opening-word : string -> (or/c #f string)
;; The text the initial and the small capitals take from the start of s.
(define (opening-word s)
  (define m (regexp-match #px"^(\\S+)(\\s+\\S+)?" s))
  (and m
       (let* ([w1 (cadr m)]
              [word (if (and (= (string-length w1) 1) (caddr m)) (car m) w1)]
              [word (regexp-replace #px"[,.;:!?]+$" word "")])
         (and (regexp-match? #px"^[A-Za-z]" word) word))))

;; A paragraph with its opening word dressed, or #f when it opens with
;; something other than plain text beginning with a letter.
(define (with-initial p)
  (define kids (get-elements p))
  (define s (and (pair? kids) (string? (car kids)) (car kids)))
  (define word (and s (opening-word s)))
  (and word
       (let ([letter (string-upcase (substring word 0 1))])
         (txexpr 'p '((class "body has-initial"))
                 ;; The letter's image is chosen by class (cap-A … cap-Z in the
                 ;; stylesheet), not by an inline style, so the site's content
                 ;; security policy can forbid inline styles outright.
                 (list* `(span ((class ,(format "initial cap-~a" letter)) (aria-hidden "true"))
                               ,(substring word 0 1))
                        ;; Screen readers get the word whole, once.
                        `(span ((class "sr-only")) ,word)
                        `(span ((class "first-word") (aria-hidden "true")) ,(substring word 1))
                        (substring s (string-length word))
                        (cdr kids))))))

(define-component initials #:css
#<<CSS
/* The rest of the opening word in small capitals, as the printers set it
   after an initial (with-initial wraps the word). */
.first-word { font-variant: small-caps; letter-spacing: .04em; }

/* The initial is a real element (with-initial makes it), so it can be a true
   square three lines deep — ::first-letter cannot be given a width, and an I
   came out a sliver. 4.6rem is two body lines (1.8rem each) plus a capital's
   height, so the block's foot sits on the third line. */
.initial {
  float: left;
  width: 4.6rem;
  height: 4.6rem;
  margin: .32rem .8rem 0 0;
  background-color: var(--accent);
  /* The letter's PNG (images/initials/X.png, chosen by its cap-X class) is
     an alpha mask: the woodcut is cut out of the accent colour, so it follows
     light and dark mode. The letter itself stays in the element for copying,
     but is not painted. */
  -webkit-mask: var(--cap) center / contain no-repeat;
          mask: var(--cap) center / contain no-repeat;
  color: transparent;
  font-size: 1px;
  overflow: hidden;
  text-indent: 0;
  user-select: none;
}

/* Text for screen readers only (the opening word, whole, beside its initial). */
.sr-only {
  position: absolute; width: 1px; height: 1px; padding: 0; margin: -1px;
  overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; border: 0;
}

/* The letters, one class each (with-initial sets cap-X): classes, not an
   inline style, so the content security policy in _headers can forbid
   inline styles entirely. */

CSS
  ;; One rule per letter, from the alphabet rather than typed 26 times.
  (string-append*
   (for/list ([c (in-string "ABCDEFGHIJKLMNOPQRSTUVWXYZ")])
     (format ".cap-~a { --cap: url(images/initials/~a.png); }\n" c c))))

(module+ test
  (require rackunit)
  (check-equal? (opening-word "Hello, and greetings") "Hello")
  (check-equal? (opening-word "I wanted to put up") "I wanted")
  (check-equal? (opening-word "It’s a conspicuous feature") "It’s")
  (check-equal? (opening-word "“Quoted” opening") #f)
  (check-equal? (opening-word "") #f)
  (check-equal? (with-initial '(p ((class "body")) (em "Capital") " opens"))
                #f)
  (check-equal? (with-initial '(p ((class "body")) "Who are they?"))
                '(p ((class "body has-initial"))
                    (span ((class "initial cap-W") (aria-hidden "true")) "W")
                    (span ((class "sr-only")) "Who")
                    (span ((class "first-word") (aria-hidden "true")) "ho")
                    " are they?"))
  ;; A post's first paragraph, and only the paragraph straight after a head.
  (define out
    (add-initials '((h1 ((class "page-title")) "T")
                    (p ((class "entry-meta")) "date")
                    (p ((class "body")) "Alpha one")
                    (p ((class "body")) "Beta two")
                    (div ((class "section-head")) (h2 () "Head"))
                    (p ((class "body")) "Gamma three")
                    (p ((class "body")) "Delta four"))))
  (check-equal? (map (lambda (e) (attr-ref e 'class)) out)
                '("page-title" "entry-meta" "body has-initial" "body"
                  "section-head" "body has-initial" "body"))
  ;; Without a page title (an essay with its own title page) only the heads.
  (check-equal? (map (lambda (e) (attr-ref e 'class))
                     (add-initials '((p ((class "body")) "Alpha")
                                     (div ((class "section-head")) (h2 () "H"))
                                     (p ((class "body")) "Beta"))))
                '("body" "section-head" "body has-initial")))

;; ---------------------------------------------------------------------------
;; Hanging quotation marks
;;
;; A paragraph or quotation that opens with a quotation mark gets the mark
;; wrapped in its own span, so the stylesheet can hang it into the margin and
;; the text, not the mark, lines up with the edge of the column. (Pollen's
;; wrap-hanging-quotes, in pollen/unstable/typography, wraps the rest of the
;; opening string along with the mark; this wraps only the mark.) Whether it
;; actually hangs is the stylesheet's decision: only where the line starts flush
;; left, never inside a paragraph's indent.
;; ---------------------------------------------------------------------------

(define (hang-quote elements)
  (cond
    [(and (pair? elements) (string? (car elements))
          (> (string-length (car elements)) 1)
          (memv (string-ref (car elements) 0) '(#\“ #\‘)))
     (define s (car elements))
     (define cls (if (char=? (string-ref s 0) #\“) "dquo" "squo"))
     (list* `(span ((class ,cls)) ,(substring s 0 1)) (substring s 1) (cdr elements))]
    [else elements]))

(define-component hanging-quotes #:css
#<<CSS
/* The mark is pulled into the margin, so the first letter of the text lines
   up with the column's edge, as on a well-set page. Only where the line
   starts flush left (a quotation, or a paragraph that opens a section and so
   has no indent): inside an indent a hung mark would only shorten it. */
blockquote > .dquo:first-child,
:is(.section-head, .lede, .epigraph, .verse, blockquote, .ornament, .page-title,
    .entry-meta, figure, ul, pre) + p.body > .dquo:first-child { margin-left: -.42em; }
blockquote > .squo:first-child,
:is(.section-head, .lede, .epigraph, .verse, blockquote, .ornament, .page-title,
    .entry-meta, figure, ul, pre) + p.body > .squo:first-child { margin-left: -.26em; }
CSS
  )

(module+ test
  (check-equal? (hang-quote '("“Quoted,” he said")) '((span ((class "dquo")) "“") "Quoted,” he said"))
  (check-equal? (hang-quote '("‘single’ one")) '((span ((class "squo")) "‘") "single’ one"))
  (check-equal? (hang-quote '("Plain text")) '("Plain text"))
  (check-equal? (hang-quote '((em () "x") " y")) '((em () "x") " y"))
  (check-equal? (makeindex-entry "Marx, Karl" "Capital") "Marx, Karl!Capital")
  (check-equal? (makeindex-entry "A!B @ C" #f) "A\"!B \"@ C")
  (check-equal? (makeindex-entry "50% & co" #f) "50\\% \\& co")
  ;; The contents list goes before the first numbered head, only at three.
  (define (head n) `(div ((class "section-head") (id ,(format "s~a" n)) (data-roman ,(format "R~a" n)))
                         (span ((class "num")) "") (h2 () ,(format "H~a" n))))
  (check-equal? (length (add-contents (list '(p () "x") (head 1) (head 2)))) 3)
  (define with (add-contents (list '(p () "x") (head 1) (head 2) (head 3))))
  (check-equal? (map get-tag with) '(p nav div div div))
  (define first-link
    (let* ([nav (cadr with)]
           [ol (cadr (get-elements nav))]
           [li (car (get-elements ol))])
      (car (get-elements li))))
  (check-equal? (attr-ref first-link 'href) "#s1")
  ;; Plain HTML: the note becomes a standard footnote, the initial a plain
  ;; word, the contents list goes, links leave for the site, a link to a note
  ;; follows it to the footnote.
  (define page
    '(article ((class "essay"))
              (nav ((class "contents")) "x")
              (p ((class "body has-initial"))
                 (span ((class "initial cap-W") (aria-hidden "true")) "W")
                 (span ((class "sr-only")) "Who")
                 (span ((class "first-word") (aria-hidden "true")) "ho")
                 " said it."
                 (span ((class "noteref") (id "noteref-1") (data-for "1"))
                       (input ((type "checkbox") (aria-hidden "true")))
                       (a ((href "#note-1") (class "note-number")) "1")
                       (span ((class "note-body") (id "note-1"))
                             (span ((class "note-body-number")) "1. ")
                             (span ((class "note-text")) "See " (a ((href "labor.html")) "Labor") ".")
                             (a ((href "#noteref-1") (class "note-backlink")) " ↑")))
                 " As " (a ((href "#note-1") (class "xref")) "note 1") " says.")
              (div ((class "verse")) (span ((class "v")) "one") (span ((class "v")) "two"))
              (img ((src "images/x.png")))))
  (check-equal?
   (static-article page #:link-base "https://example.org")
   '(article ((class "essay"))
             (p ((class "body has-initial"))
                "Who" " said it."
                (a ((href "#fn1") (class "footnote-ref") (id "fnref1") (role "doc-noteref")) (sup () "1"))
                " As " (a ((href "#fn1") (class "xref")) "note 1") " says.")
             (div ((class "verse")) "one" (br ()) "two" (br ()))
             (img ((src "images/x.png")))
             (section ((class "footnotes") (role "doc-endnotes"))
                      (hr ())
                      (ol () (li ((id "fn1"))
                                 (p () "See " (a ((href "https://example.org/labor.html")) "Labor") "."
                                    " "
                                    (a ((href "#fnref1") (class "footnote-back") (role "doc-backlink")) "↩︎"))))))))

;; Flatten (@ ...) splice nodes into their parent's element list, recursively,
;; so the HTML writer never has to know about them.
(define (splice-@ elements)
  (append*
   (for/list ([e (in-list elements)])
     (cond
       [(not (txexpr? e)) (list e)]
       [(eq? (get-tag e) '@) (splice-@ (get-elements e))]
       [else (list (txexpr (get-tag e) (get-attrs e) (splice-@ (get-elements e))))]))))

(define (html-element e note-table)
  (cond
    [(string? e) e]
    [(not (txexpr? e)) e]
    [else
     (define tag (get-tag e))
     (define kids (lambda () (map (lambda (k) (html-element k note-table)) (get-elements e))))
     (case tag
       [(essay-title) `(h1 ((class "title")) ,@(kids))]
       [(byline) `(p ((class "byline")) ,@(kids))]
       [(section-head)
        ;; The numeral sits in the marginal column, where the diary puts its year.
        ;; Every head has an id, from its text (pollen.rkt's slugify), so a page
        ;; can link to its sections (the blog posts' "All posts" goes to
        ;; writing.html#blog), and the contents list and @xref can too.
        (define slug (attr-ref e 'anchor ""))
        (define fleuron? (attrs-have-key? e 'fleuron))
        `(div ((class "section-head")
               ,@(if (string=? slug "") '() `((id ,slug)))
               ,@(if fleuron? '() `((data-roman ,(attr-ref e 'roman "")))))
              ,(if fleuron?
                   '(span ((class "num fleuron") (aria-hidden "true")) "❧")
                   `(span ((class "num")) ,(attr-ref e 'roman "")))
              (h2 () ,@(kids)))]
       [(plate-block)
        `(figure ((class "plate"))
                 (img ((src ,(attr-ref e 'src)) (alt ,(attr-ref e 'alt))))
                 ,@(if (null? (get-elements e)) '() `((figcaption () ,@(kids)))))]
       [(fig-block)
        `(figure ((class "fig") (id ,(attr-ref e 'anchor)))
                 (img ((src ,(attr-ref e 'src)) (alt ,(attr-ref e 'alt)) (loading "lazy")))
                 (figcaption ()
                             (span ((class "fig-num")) ,(format "Figure ~a." (attr-ref e 'n)))
                             " " ,@(kids)))]
       [(idx-mark) `(span ((class "idx") (id ,(attr-ref e 'anchor))) ,@(kids))]
       [(xref-link)
        (if (attrs-have-key? e 'href)
            `(a ((class "xref") (href ,(attr-ref e 'href))) ,@(kids))
            `(span ((class ,(attr-ref e 'class "xref"))) ,@(kids)))]
       [(ornament) `(div ((class "ornament")))]
       [(verse) `(div ((class "verse")) ,@(kids))]
       [(vline) `(span ((class "v")) ,@(kids))]
       [(small-caps) `(span ((class "sc")) ,@(kids))]
       [(rubric) `(span ((class "rubric")) ,@(kids))]
       [(keywords) `(p ((class "keywords")) (span ((class "k-label")) "Keywords") " " ,@(kids))]
       [(emph) `(em () ,@(kids))]
       [(strong) `(strong () ,@(kids))]
       [(attrib) `(p ((class "attrib-line")) ,@(kids))]
       [(title-note) `(p ((class "titlenote")) (span ((class "dag")) "†") ,@(kids))]
       ;; The note itself was lifted out at definition time; what is left where
       ;; it was written is a marker that renders as nothing.
       [(bibnote-mark) '(@)]
       [(pull-quote) `(blockquote ((class "pull")) ,@(hang-quote (kids)))]
       [(epigraph)
        (define source (attr-ref e 'source ""))
        `(div ((class "epigraph"))
              (blockquote () ,@(hang-quote (kids)))
              ,@(if (string=? source "") '() `((cite ((class "attrib")) ,source))))]
       [(page-title) `(h1 ((class "page-title")) ,@(kids))]
       [(lede) `(p ((class "lede")) ,@(kids))]
       [(origin-note) `(p ((class "origin")) ,@(kids))]
       [(entries) `(div ((class "entries")) ,@(kids))]
       [(entry) `(div ((class "entry")) ,@(kids))]
       [(entry-title) `(h2 ((class "entry-title")) ,@(kids))]
       [(entry-meta) `(p ((class "entry-meta")) ,@(kids))]
       [(link) `(a ((href ,(attr-ref e 'href "")) (class "link")) ,@(kids))]
       ;; Above a post's title: back to the Writing page and its Blog section.
       [(crumbs)
        '(nav ((class "crumbs") (aria-label "Breadcrumb"))
              (a ((href "writing.html")) "Writing")
              (span ((class "crumbs-sep") (aria-hidden "true")) "›")
              (a ((href "writing.html#blog")) "Blog"))]
       ;; At a post's foot: the older post, all posts, the newer post. An end
       ;; of the series keeps an empty cell, so the grid does not shift.
       [(post-nav)
        (define links (get-elements e))
        (define (side rel) (findf (lambda (l) (equal? (attr-ref l 'rel #f) rel)) links))
        `(nav ((class "post-nav") (aria-label "More posts"))
              ,(post-link (side "prev") "post-nav-prev" "← Previous" note-table)
              (a ((class "post-nav-all") (href "writing.html#blog")) "All posts")
              ,(post-link (side "next") "post-nav-next" "Next →" note-table))]
       [(button-link)
        `(p ((class "button-row"))
            (a ((href ,(attr-ref e 'href "")) (class "button-link"))
               (span ((class "rss-mark") (aria-hidden "true")))
               ,@(kids))
            ;; Quieter links beside the button, one above the other.
            ,@(let ([asides (for/list ([k (in-list '(aside aside2))]
                                       #:when (attr-ref e k #f))
                              `(a ((href ,(attr-ref e (string->symbol (format "~a-href" k)) ""))
                                   (class "button-aside"))
                                  ,(attr-ref e k)))])
                (if (null? asides) '() `((span ((class "button-asides")) ,@asides)))))]
       [(deflist) `(dl ((class "deflist")) ,@(kids))]
       [(defterm) `(dt () ,@(kids))]
       [(defdesc) `(dd () ,@(kids))]
       [(note-mark)
        (define n (string->number (attr-ref e 'n)))
        (html-note n (hash-ref note-table n '()) note-table)]
       [(@) `(@ ,@(kids))]
       ;; Bare <p>s are the ones decode-paragraphs made from body prose. Marking
       ;; them positively lets the stylesheet target body text directly, instead
       ;; of targeting every <p> and then excluding the byline, the lede, the
       ;; bibliography and whatever gets added next.
       [(p) `(p ((class "body")) ,@(hang-quote (kids)))]
       [else (txexpr tag (get-attrs e) (kids))])]))

(define (post-link l cls label note-table)
  (if (and l (attrs-have-key? l 'href))
      `(a ((class ,cls) (href ,(attr-ref l 'href)) (rel ,(attr-ref l 'rel)))
          (span ((class "post-nav-label")) ,label)
          (span ((class "post-nav-title"))
                ,@(splice-@ (map (lambda (k) (html-element k note-table)) (get-elements l)))))
      `(span ((class ,cls)))))

(define-component cross-references #:css
#<<CSS
/* @xref: an ordinary link in running text. One that could not be resolved
   prints "??" and is flagged, as LaTeX does; tools/check.rkt refuses to deploy
   a page that still has one. */
a.xref { color: inherit; text-decoration-color: var(--accent); text-underline-offset: 2px; }
.xref-unresolved { color: var(--accent); font-weight: 700; outline: 1px dashed var(--accent); }
CSS
  )

(define-component figure-numbers #:css
#<<CSS
/* @fig's number, before the caption. */
.fig-num { font-variant: small-caps; letter-spacing: .06em; font-style: normal; color: var(--muted); }
CSS
  )

(define-component referrers #:css
#<<CSS
/* The other essays that link to this one, after the bibliography. */
.referrers {
  margin-top: 2.6rem;
  padding-top: 1.1rem;
  text-align: center;
  position: relative;
}
.referrers::before {
  content: ''; position: absolute; left: 0; right: 0; top: -4px; height: 8px;
  background-color: var(--accent);
  -webkit-mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
  mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
}
.referrers h2 {
  font-variant: small-caps;
  letter-spacing: .13em;
  font-size: .85rem;
  font-weight: 400;
  color: var(--accent);
  margin: 0 0 .5rem;
}
.referrers ul { list-style: none; margin: 0; padding: 0; }
.referrers li { margin: .15rem 0; }
CSS
  )

(define (html-note n content note-table)
  (define id (format "note-~a" n))
  (define toggle (format "note-toggle-~a" n))
  ;; The note's prose is wrapped separately from its number and backlink so the
  ;; pane's search filter can rewrite the text — highlighting matches — without
  ;; having to reconstruct the furniture around it.
  ;;
  ;; The mark is a real link to its note (role doc-noteref, the DPUB-ARIA and
  ;; EPUB name for it), so tapping it reaches the note in every mode, with or
  ;; without scripting, and readers and converters see an ordinary footnote
  ;; reference. It used to be a <label> for the checkbox, which did nothing in
  ;; the modes the script did not handle — pane mode on a phone, where the
  ;; panes stack. The checkbox stays only as the open/closed state the
  ;; stylesheet reads in "in the text" and tooltip modes; essay.js sets it.
  ;; It is out of the tab order: the link is the keyboard handle now.
  `(span ((class "noteref") (id ,(format "noteref-~a" n)) (data-for ,(number->string n)))
         (input ((type "checkbox") (id ,toggle) (class "note-toggle") (tabindex "-1") (aria-hidden "true")))
         (a ((href ,(format "#~a" id)) (class "note-number") (role "doc-noteref")) ,(number->string n))
         (span ((class "note-body") (id ,id) (data-note ,(number->string n)))
               (span ((class "note-body-number")) ,(number->string n) ". ")
               (span ((class "note-text")) ,@(map (lambda (k) (html-element k note-table)) content))
               (a ((href ,(format "#noteref-~a" n)) (class "note-backlink") (role "doc-backlink")) " ↑"))))

;; ===========================================================================
;; LaTeX
;; ===========================================================================

;; The note number is passed to LaTeX explicitly rather than letting LaTeX
;; count. If LaTeX kept its own counter it would be a second place where note
;; numbers are decided, and the two would agree right up until they didn't.
(define (latex-document body notes bibnote bibliography)
  (define note-table (for/hash ([n (in-list notes)]) (values (car n) (cadr n))))
  (string-append
   (string-join (for/list ([e (in-list (get-elements body))]) (latex-element e note-table)) "")
   (if (null? bibliography)
       ""
       (string-append
        "\n\n\\section*{Works Cited}\n\n"
        (string-join
         (for/list ([block (in-list bibnote)])
           (format "\n{\\small ~a}\\par\\bigskip\n\n"
                   (string-join
                    (for/list ([e (in-list block)]) (latex-element e note-table)) "")))
         "")
        (string-join
         (for/list ([entry (in-list bibliography)])
           (format "\\noindent\\hangindent=1.5em\\hangafter=1 ~a\\par\\medskip\n" entry))
         "")))))

(define (latex-element e note-table)
  (cond
    [(string? e) (latex-escape e)]
    [(not (txexpr? e)) ""]
    [else
     (define tag (get-tag e))
     (define (kids) (string-join
                     (for/list ([k (in-list (get-elements e))]) (latex-element k note-table))
                     ""))
     (case tag
       [(raw-latex) (string-join (filter string? (get-elements e)) "")]
       [(essay-title) (format "\\begin{center}{\\LARGE ~a}\\end{center}\n\n" (kids))]
       [(byline) (format "\\begin{center}\\textsc{~a}\\end{center}\n\n" (kids))]
       [(section-head)
        (if (attrs-have-key? e 'fleuron)
            (format "\n\\begin{center}\\large\\ding{167}\\end{center}\n\\section*{~a}\n\n" (kids))
            (format "\n\\section*{\\textsc{~a.}\\quad ~a}\n\n" (attr-ref e 'roman "") (kids)))]
       ;; \ding{167} is the floral heart; the literal ❧ has no T1 slot and
       ;; would stop pdflatex.
       [(ornament) "\n\\begin{center}\\large\\ding{167}\\end{center}\n\n"]
       [(plate-block)
        (format "\n\\begin{center}\n\\includegraphics[width=\\linewidth,height=.45\\textheight,keepaspectratio]{~a}~a\n\\end{center}\n\n"
                (string-replace (attr-ref e 'file) "\\" "/")
                (let ([c (kids)]) (if (string=? c "") "" (format "\\par\\smallskip{\\small\\itshape ~a}" c))))]
       [(fig-block)
        ;; pdflatex runs in a temporary folder (template.pdf.p), so the image
        ;; is named by its full path, with forward slashes, which TeX wants
        ;; even on Windows.
        (format "\n\\begin{figure}[htbp]\\centering\n\\includegraphics[width=\\linewidth,height=.7\\textheight,keepaspectratio]{~a}\n\\caption*{\\small\\textsc{Figure ~a.}\\enspace ~a}\n\\end{figure}\n\n"
                (string-replace (attr-ref e 'file) "\\" "/")
                (attr-ref e 'n) (kids))]
       [(idx-mark)
        (string-append (kids) (format "\\index{~a}" (makeindex-entry (attr-ref e 'key) (attr-ref e 'sub #f))))]
       [(xref-link) (kids)]
       [(verse)
        (format "\n\\begin{verse}\\itshape ~a\\end{verse}\n\n"
                (string-join
                 (for/list ([line (in-list (get-elements e))]) (latex-element line note-table))
                 "\\\\\n"))]
       [(vline) (kids)]
       [(small-caps) (format "\\textsc{~a}" (kids))]
       [(rubric) (format "\\textcolor{rubric}{~a}" (kids))]
       [(keywords)
        (format "\n\\begin{center}\\small\\textsc{Keywords}\\\\[.3em]~a\\end{center}\\normalsize\n\n" (kids))]
       [(emph) (format "\\emph{~a}" (kids))]
       [(strong) (format "\\textbf{~a}" (kids))]
       [(attrib)
        (format "\\nopagebreak{\\par\\raggedleft\\itshape ~a\\par}\\medskip\n\n" (kids))]
       [(bibnote-mark) ""]
       ;; Web-only furniture.
       [(crumbs post-nav post-link) ""]
       [(title-note)
        (format "\n\\begin{center}\\small\\itshape\\textdagger~~~a\\end{center}\n\n" (kids))]
       [(pull-quote) (format "\n\\begin{quotation}\\itshape ~a\\end{quotation}\n" (kids))]
       [(epigraph)
        (define source (attr-ref e 'source ""))
        (string-append
         (format "\n\\begin{quotation}\\itshape ~a\\end{quotation}\n" (kids))
         (if (string=? source "")
             ""
             (format "\\nopagebreak{\\par\\raggedleft\\itshape ~a\\par}\\medskip\n\n"
                     (latex-escape source))))]
       [(note-mark)
        (define n (string->number (attr-ref e 'n)))
        (format "\\footnotemark[~a]\\footnotetext[~a]{~a}"
                n n
                (string-join
                 (for/list ([k (in-list (hash-ref note-table n '()))]) (latex-element k note-table))
                 ""))]
       [(page-title) (format "\n\\section*{~a}\n\n" (kids))]
       [(lede) (format "\n{\\itshape ~a}\n\n" (kids))]
       [(origin-note) (format "\n\\noindent{\\itshape ~a}\n\\bigskip\n\n" (kids))]
       [(entries) (kids)]
       [(entry) (kids)]
       [(entry-title) (format "\n\\subsection*{~a}\n\n" (kids))]
       [(entry-meta) (format "\n\\noindent{\\small\\itshape ~a}\\par\\medskip\n\n" (kids))]
       [(link) (kids)]
       [(deflist) (format "\n\\begin{description}~a\\end{description}\n\n" (kids))]
       [(defterm) (format "\n\\item[~a] " (kids))]
       [(defdesc) (kids)]
       [(p) (format "~a\n\n" (kids))]
       [(@) (kids)]
       [else (kids)])]))

;; An \index{…} argument. makeindex gives " @ ! | meanings of its own, so they
;; are quoted with "; the term is then LaTeX-escaped like any other text. The
;; key and sub-entry are pollen.rkt's, the same strings the web Index groups on.
(define (makeindex-entry key sub)
  (define (part s)
    (latex-escape (regexp-replace* #rx"([\"@!|])" s "\"\\1")))
  (if sub (string-append (part key) "!" (part sub)) (part key)))

;; Escape only author-supplied text. Citation text is marked raw-latex and
;; never reaches this function.
(define (latex-escape s)
  (for/fold ([out s])
            ([pair (in-list '(("\\" . "\\textbackslash{}")
                              ("{" . "\\{")
                              ("}" . "\\}")
                              ("$" . "\\$")
                              ("&" . "\\&")
                              ("#" . "\\#")
                              ("%" . "\\%")
                              ("_" . "\\_")
                              ("~" . "\\textasciitilde{}")
                              ("^" . "\\textasciicircum{}")))])
    (string-replace out (car pair) (cdr pair))))
