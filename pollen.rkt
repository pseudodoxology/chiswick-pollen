#lang racket/base

;; pollen.rkt — tag library for the essay spike.
;;
;; Design rule, and the whole point of the exercise: every fact that both
;; targets need — a note's number, a cross-reference's number, a citation's
;; text — is computed exactly once, here, and handed to both renderers. The
;; renderers choose markup. They never choose content.
;;
;; Notes, cross-references and citations are therefore all emitted as
;; *placeholders* during the body pass and resolved in `root`, which is the
;; first moment at which the whole document is known. A cross-reference to a
;; note further down the page cannot be resolved any earlier.

(require pollen/decode
         pollen/template
         pollen/setup
         pollen/core
         pollen/pagetree
         pollen/tag
         pollen/file
         ;; "..." -> "…", alongside Pollen's smart quotes and dashes.
         (only-in pollen/unstable/typography smart-ellipses)
         txexpr
         racket/list
         racket/set
         racket/string
         racket/runtime-path
         racket/path
         "lib/citeproc.rkt"
         "lib/render.rkt"
         "lib/xrefdb.rkt"
         "lib/preamble.rkt"
         "lib/typeset.rkt"
         "lib/components.rkt"
         (only-in file/sha1 sha1)
         (only-in pollen/render render-to-file-if-needed)
         "config.rkt")

;; wrap-latex and typeset are passed through for the LaTeX and PDF templates.
;; A template that required "lib/preamble.rkt" itself would look for it beside
;; the page being built, so a page in a subfolder (tests/) could not build a PDF.
(provide (all-defined-out) wrap-latex typeset
         ;; for the templates and the feed: the site's name, address, feed title
         (all-from-out "config.rkt")
         ;; for styles.css.pp, which sees what pollen.rkt provides
         components-stylesheet palette-css dark-only media keyframes)

(module setup racket/base
  (require racket/string racket/path racket/runtime-path "config.rkt")
  (provide (all-defined-out))
  ;; @ rather than Pollen's default lozenge (U+25CA), in every source and template. A
  ;; literal @ in text must be written @"@" (inside a Racket string, such as an
  ;; #:href "…", it needs no escape).
  (define command-char #\@)
  ;; Pollen normally turns any unknown name into a tag, so @cie["key"] would
  ;; quietly print as <cie> instead of failing. Off, a typo is an error at
  ;; build time. (So nested pagetree entries are written as quoted data:
  ;; see index.ptree.)
  (define allow-unbound-ids? #f)
  ;; epub: an e-book of the essay, through pandoc (template.epub.p).
  (define poly-targets '(html ltx pdf epub))
  (define project-server-port 8088)

  ;; Pollen draws every page through lib/renderer.rkt, which keeps one copy of
  ;; pollen.rkt and each template loaded for the whole run instead of loading
  ;; them afresh for every page (Pollen's `render` does that): the same output,
  ;; several times faster.
  ;;
  ;; With it, the render cache is off: drawing a page from its compiled doc
  ;; costs less than fetching the finished page back from Pollen's render
  ;; cache (measured 14 Dec 2026: a whole pass of the site, rendered, 23 s;
  ;; the same pass with every page from the cache, 44 s). And nothing is ever
  ;; stale: the feed, the sitemap and the BibTeX file read other pages, which
  ;; their own cache key cannot see. Compiled docs are still cached, keyed on
  ;; the watchlist below; that is where the time goes.
  (define-runtime-path renderer "lib/renderer.rkt")
  (define external-renderer (list renderer 'render-page))
  (define render-cache-active #f)

  ;; The cache keys a page on its source, its template and pollen.rkt, and on
  ;; nothing else unless told. Each file below changes pages without touching
  ;; any of those, so each would otherwise leave stale pages behind:
  ;;   styles.css.pp  the stylesheet's source, and the two scripts: the
  ;;   js/*.js        templates stamp a hash of each into its link (asset-url),
  ;;                  so every page must be rebuilt when one changes;
  ;;   lib/components.rkt  the palette and the component machinery;
  ;;   index.ptree    the nav, the breadcrumbs, the previous/next links, the
  ;;                  Writing page's list, the feed and the sitemap all read it,
  ;;                  and Pollen's docs say outright that it does not track
  ;;                  pagetrees ("you'll ordinarily need to use raco pollen
  ;;                  reset");
  ;;   lib/*.rkt      pollen.rkt requires them, but Pollen watches pollen.rkt's
  ;;                  own mtime, so an edit to render.rkt alone used to need a
  ;;                  `touch pollen.rkt`;
  ;;   the CSL file and the .bib, which decide every citation.
  (define-runtime-path stylesheet "styles.css.pp")
  (define-runtime-path lib-components "lib/components.rkt")
  (define-runtime-path theme-js "js/theme.js")
  (define-runtime-path essay-js "js/essay.js")
  (define-runtime-path pagetree "index.ptree")
  (define-runtime-path lib-render "lib/render.rkt")
  (define-runtime-path lib-citeproc "lib/citeproc.rkt")
  (define-runtime-path lib-preamble "lib/preamble.rkt")
  (define-runtime-path lib-typeset "lib/typeset.rkt")
  (define-runtime-path csl "lib/chicago-notes-bibliography-classic.csl")
  (define-runtime-path project-root ".")
  (define-runtime-path site-config "config.rkt")
  ;; config.rkt names it relative to the project folder.
  (define bibliography (simplify-path (build-path project-root bibliography-file)))
  (define-runtime-path lib-xrefdb "lib/xrefdb.rkt")
  (define-runtime-path lib-epub-css "lib/epub.css")
  ;;   xref/*.rktd    what each page tells the others (lib/xrefdb.rkt): its
  ;;                  labels, links and index entries. A page that cites another
  ;;                  essay's note 32 must be rebuilt when that note becomes 33.
  ;;                  Listed as the folder stands when a build starts; a page's
  ;;                  first record is picked up by the next build, which is why
  ;;                  tools/build.rkt renders twice.
  (define-runtime-path xref-folder "xref")
  (define xref-records
    (if (directory-exists? xref-folder)
        (for/list ([f (in-list (directory-list xref-folder #:build? #t))]
                   #:when (regexp-match? #rx"\\.rktd$" (path->string f)))
          f)
        '()))
  (define cache-watchlist
    (append (list stylesheet theme-js essay-js pagetree renderer lib-render lib-citeproc lib-preamble lib-typeset
                  lib-xrefdb lib-epub-css lib-components csl bibliography site-config)
            xref-records))

  ;; `raco pollen publish .` with no destination publishes here (config.rkt;
  ;; POLLEN_PUBLISH overrides). Made complete against the project folder,
  ;; since Pollen would take a relative one from the desktop.
  (define publish-directory
    (path->string (simplify-path (path->complete-path (or (getenv "POLLEN_PUBLISH") publish-folder)
                                                      project-root))))

  ;; Kept out of rendering and publishing, so a publish is ready to deploy as
  ;; it stands:
  ;;   template*      inputs, not pages (without this Pollen renders
  ;;                  template-essay.html.p to a stray template-essay.html);
  ;;   tests/ test-*  fixtures;
  ;;   lib/ tools/    code (Pollen already skips .rkt, but not .py or .csl);
  ;;   the bibliography  the working file every citation is read from, when it
  ;;                  is inside the project: it may hold local file paths,
  ;;                  abstracts and private notes (the public download is the
  ;;                  .bib.pp's, through lib/bibtex.rkt);
  ;;   dotfiles       git's files, editor and system state;
  ;;   README.md, TAGS.md, LICENSE, the .ltx intermediate, and editor, backup
  ;;                  and patch leftovers.
  ;; Pollen also hands this directories, sometimes with a trailing separator.
  ;; tools/check.rkt fails a build that publishes any of these anyway.
  (define (omitted-path? path)
    (define name
      (let ([n (file-name-from-path path)])
        (if n
            (path->string n)
            (let-values ([(base last must-be-dir?) (split-path path)])
              (if (path? last) (path->string last) "")))))
    (or (for/or ([prefix (in-list '("template" "test-" "."))])
          (string-prefix? name prefix))
        (and (member name '("tests" "lib" "tools" "xref" "compiled" "README.md" "TAGS.md" "LICENSE" "__pycache__")) #t)
        (for/or ([suffix (in-list '(".ltx" ".bak" "~" ".py" ".orig" ".rej"))])
          (string-suffix? name suffix))
        (bibliography-copy? path)))

  ;; The bibliography's place in the project ("bibliography.bib"), or #f when
  ;; it lives outside it. `raco pollen publish` copies the whole project and
  ;; then asks about each path in the copy, so a path is matched on its tail:
  ;; the folders and name the bibliography has inside the project.
  (define bibliography-in-project
    (let ([rel (find-relative-path (simplify-path (path->complete-path project-root)) bibliography)])
      (and (not (member 'up (explode-path rel))) (explode-path rel))))
  (define (bibliography-copy? path)
    (and bibliography-in-project
         (let ([parts (explode-path (simplify-path (path->complete-path path)))]
               [n (length bibliography-in-project)])
           (and (>= (length parts) n)
                (equal? (map path->string (list-tail parts (- (length parts) n)))
                        (map path->string bibliography-in-project))))))

  ;; decode-paragraphs wraps anything it does not know to be a block in <p>.
  ;; The essay's own structural tags have to be declared here or the title
  ;; comes out as <p><h1>…</h1></p>.
  (define block-tags
    (append '(essay-title byline section-head epigraph pull-quote keywords ornament verse vline
              page-title lede entries entry entry-title entry-meta deflist defterm defdesc
              attrib bibnote bibnote-mark title-note button-link crumbs post-nav origin-note
              fig-block plate-block)
            '(article aside blockquote div figcaption figure footer h1 h2 h3 h4 h5 h6
              header hr li main nav ol p pre section table tbody td tfoot th thead tr ul)
            ;; Not blocks in HTML's sense, but a figure's image must not be
            ;; wrapped in a paragraph beside its <figcaption>.
            '(img iframe form))))

;; The bibliography every citation is formatted from: the setup submodule's,
;; so the cache watches the same file the citations are read from.
(require (only-in (submod "." setup) [bibliography setup-bibliography]))
(define bib-path setup-bibliography)

;; ---------------------------------------------------------------------------
;; Per-render state
;;
;; A poly source is evaluated once per target in the same Racket instance, so
;; this state has to be scoped to a single evaluation. `root` runs last, and
;; clears it on the way out, which leaves the next target's pass starting clean.
;; ---------------------------------------------------------------------------

(define notes '())     ; (listof (vector number label content)) in document order
(define cite-keys '()) ; (listof string), indexed by the seq a cite-slot carries
(define labels (hash)) ; label string -> (list kind number anchor), kind 'note 'section 'figure
(define section-count 0)
(define figure-count 0)
(define index-count 0)
(define index-entries '())          ; (list key sub anchor), in document order
(define bibnote-blocks '())        ; the blocks that will print, in order
(define bibnote-seqs '())          ; cite seqs inside ANY bibnote, printed or not
(define printed-bibnote-seqs '())  ; cite seqs inside the printed ones
(define nocite-keys '())           ; works listed in the bibliography with no note

(define (reset-state!)
  (set! nocite-keys '())
  (set! notes '())
  (set! cite-keys '())
  (set! labels (hash))
  (set! section-count 0)
  (set! figure-count 0)
  (set! index-count 0)
  (set! index-entries '())
  (set! bibnote-blocks '())
  (set! bibnote-seqs '())
  (set! printed-bibnote-seqs '()))

;; A label names one thing. A second use is an error, not a silent overwrite
;; that would send every reference to whichever came last.
(define (add-label! label kind n anchor)
  (when (hash-has-key? labels label)
    (error 'label "~s is used twice" label))
  (set! labels (hash-set labels label (list kind n anchor))))

;; An anchor from a heading's text: "The Reformation" -> "the-reformation".
;; Decided here, once, for the heading's id, the contents list and any
;; cross-reference to it.
(define (slugify content)
  (define (text x)
    (cond [(string? x) x]
          [(txexpr? x) (string-append* (map text (get-elements x)))]
          [else ""]))
  (string-trim (regexp-replace* #px"[^a-z0-9]+" (string-downcase (string-append* (map text content))) "-")
               "-"))

;; ---------------------------------------------------------------------------
;; Authoring tags
;; ---------------------------------------------------------------------------

;; @note{...} / @note[#:label "fn:reformation"]{...}
;; Numbered in document order. The number is ours, not LaTeX's and not the
;; browser's, so the PDF and the page cannot disagree about it.
(define (note #:label [label #f] . content)
  (define n (add1 (length notes)))
  (set! notes (append notes (list (vector n label content))))
  (when label (add-label! label 'note n (format "note-~a" n)))
  `(note-mark ((n ,(number->string n)))))

;; @cite["Grafton1994-cb"] — records the key, resolved to formatted text later.
;; Position in this list is what makes Chicago short-forms come out right.
;;
;; citeproc terminates every note with a period because in a bare Chicago note
;; the citation *is* the sentence. Here citations sit inside prose the author
;; punctuates, so the terminal mark is dropped by default and supplied with
;; #:terminal when the citation does end the sentence.
;; The slot carries a *sequence* number, not a position in the final citation
;; order. The two differ because a bibliography note is written at the top and
;; printed at the bottom, so its citations are encountered early and positioned
;; late. `root` maps seq to position once the whole document is known.
;;
;; #:at is the locator — a page, a range, "no. 757" — and goes to citeproc
;; with the key, as in McCann's pollen-citations-mcgill (#:pinpoint), rather
;; than being typed after the tag. citeproc then places it, and its Ibid. and
;; short-form logic can see when a second reference is to a different page.
;;   @cite["Harrison1954-wmc" #:at "14, 31"].
;; "--" in a locator becomes an en dash, as it would in the text.
;; @nocite["Davis1989-vw" "Ross1939-bc"] — biblatex's \nocite: the works go
;; into the bibliography without a note. They are handed to citeproc after
;; every real citation, so no note's full or short form can change because of
;; them. Prints nothing where it is written.
(define (nocite . keys)
  (set! nocite-keys (append nocite-keys keys))
  '(@))

(define (cite key #:at [at #f] #:terminal [terminal ""])
  (set! cite-keys (append cite-keys (list (if at (cons key (string-replace at "--" "–")) key))))
  `(cite-slot ((seq ,(number->string (sub1 (length cite-keys))))
               (terminal ,terminal))))

;; @xref["fn:reformation"] — "note 32", with the number computed and, on the
;; web, a link to the note. Sections and figures take labels too:
;;   @section[#:label "sec:reformation"]{…}   @xref["sec:reformation"] -> "section II"
;;   @fig[#:label "fig:title" …]{…}            @xref["fig:title"]       -> "figure 1"
;; #:in reaches into another page, through that page's record (lib/xrefdb.rkt):
;;   @xref["fn:reformation" #:in "defenders-of-the-text.html"] -> "note 32", linked
;; The words around it are the author's: "see note 32 of @i{Defenders}".
(define (xref label #:in [page #f])
  `(xref-slot ((label ,label) ,@(if page `((in ,page)) '()))))

(define (essay-title . content) `(essay-title () ,@content))
(define (byline . content) `(byline () ,@content))

;; Sections carry a numeral, in the manner of the diary's marginal year. It is
;; counted here for the same reason note numbers are: so that the roman numeral
;; on the page and the one in the PDF cannot come from two different counters.
(define (section #:label [label #f] . content)
  (set! section-count (add1 section-count))
  (define anchor (slugify content))
  (when label (add-label! label 'section section-count anchor))
  `(section-head ((n ,(number->string section-count))
                  (roman ,(roman-numeral section-count))
                  (anchor ,anchor))
                 ,@content))

;; An unnumbered head for the ordinary pages, where a lone "I" counts nothing.
;; It carries a fleuron where the numeral would be, so it is also the break —
;; don't put an @ornament[] in front of it. Not counted, so it cannot disturb
;; the essay's numbering.
(define (heading . content) `(section-head ((fleuron "yes") (anchor ,(slugify content))) ,@content))

;; A numbered figure, in the manner of scriblib/figure: the number is counted
;; here, once, for the caption on the page, the caption in the PDF and any
;; @xref to it.
;;   @fig[#:src "images/title-page.jpg" #:alt "The title page of the 1887 edition"
;;        #:label "fig:title"]{The title page of the first English edition.}
;; #:alt is required: a figure is there to be seen, and someone who cannot see
;; it is owed a description, not the file name.
(define (fig #:src src #:alt alt #:label [label #f] . caption)
  (set! figure-count (add1 figure-count))
  (define anchor (format "fig-~a" figure-count))
  (when label (add-label! label 'figure figure-count anchor))
  (define file (image-file 'fig src))
  `(fig-block ((n ,(number->string figure-count)) (src ,src) (alt ,alt) (anchor ,anchor)
               (file ,file))
              ,@caption))

;; An image named by a page, as a complete path, or an error naming the tag if
;; there is no such file: the web page names the image relative to itself; the
;; PDF, typeset in a temporary folder, and the e-book need it in full.
(define (image-file who src)
  (define here (and (current-metas) (hash-ref (current-metas) 'here-path #f)))
  (define base (if here (let-values ([(d n m) (split-path here)]) d) (current-directory)))
  (define file (simplify-path (path->complete-path src base)))
  (unless (file-exists? file) (error who "no image at ~a" file))
  (path->string file))

;; A post's lead picture: unnumbered, set between the title
;; block and the headpiece (which the stylesheet moves under it), with an
;; optional caption.
;;   @plate[#:src "images/plates/labor.jpg" #:alt "Ford Madox Brown's Work"]{Ford Madox Brown, @i{Work} (1852--65).}
;; Put it first in the source, so that it follows the date line.
(define (plate #:src src #:alt alt . caption)
  (define file (image-file 'plate src))
  `(plate-block ((src ,src) (alt ,alt) (file ,file)) ,@caption))

;; An index entry, in the manner of Scribble's `index`: the text stays where it
;; is, and the entry points at it.
;;   @idx["Marx, Eleanor"]{Eleanor}                   the word "Eleanor", indexed
;;   @idx["Marx, Karl" #:sub "Capital, English edition"]{…}   a sub-entry
;;   @idx["Engels, Friedrich"]                        an entry with no text
;; The key is written out ("Marx, Eleanor"), not taken from the text, because
;; the text says "Eleanor" or "she" or "his daughter" and the index must not
;; split one person into three. Every page's entries are gathered into the
;; site's Index page; the PDF gets its own printed index from the same tags.
(define (idx key #:sub [sub #f] . content)
  (set! index-count (add1 index-count))
  (define anchor (format "idx-~a" index-count))
  (set! index-entries (append index-entries (list (list key sub anchor))))
  `(idx-mark ((key ,key) ,@(if sub `((sub ,sub)) '()) (anchor ,anchor)) ,@content))

;; An ornamented break, the diary's tailpiece.
(define (ornament) `(ornament ()))

;; Verse line breaks are decided here rather than left to each renderer.
;; Relying on the source's own newlines means HTML (which can honour them with
;; white-space) and LaTeX (which cannot) disagree about where the lines fall —
;; and the PDF silently runs the stanza together as prose.
(define (verse . content) `(verse () ,@(verse-lines content)))

;; ---------------------------------------------------------------------------
;; Tags for the ordinary pages (About, Projects, Writing, Contact)
;; ---------------------------------------------------------------------------

(define (page-title . content) `(page-title () ,@content))
(define (lede . content) `(lede () ,@content))

;; @origin{First published in …} — where a post first appeared.
;; Its own block, set apart above the text: not a body paragraph, so the
;; decorated initial goes on the first paragraph of the post itself.
(define (origin . content) `(origin-note () ,@content))

;; @download-button[#:href "works.bib"]{BibTeX} — a small outlined
;; link that downloads the file rather than opening it.
(define (download-button #:href href . content)
  `(div ((class "download-row"))
      (a ((href ,href) (class "download-button") (download ""))
         (span ((class "download-mark") (aria-hidden "true")) "↓")
         ,@content)))

;; A titled block: a project, a piece of writing. The metadata line is its own
;; tag rather than a keyword, so the author decides where it sits.
(define (entry . content) `(entry () ,@content))
;; A run of entries set as a dated list (Writing), rather than as full blocks.
(define (entries . content) `(entries () ,@content))
(define (entry-title . content) `(entry-title () ,@content))
(define (entry-meta . content) `(entry-meta () ,@content))

(define (link #:href href . content)
  `(link ((href ,href)) ,@content))

;; A link set as a button, on its own line: the Writing page's RSS subscription.
;; #:aside adds a quiet text link after it on the same line, e.g. the Index:
;;   @button-link[#:href "feed.xml" #:aside "Index" #:aside-href "site-index.html"]{…}
(define (button-link #:href href #:aside [aside #f] #:aside-href [aside-href #f]
                     #:aside2 [aside2 #f] #:aside2-href [aside2-href #f] . content)
  `(button-link ((href ,href)
                 ,@(if (and aside aside-href) `((aside ,aside) (aside-href ,aside-href)) '())
                 ,@(if (and aside2 aside2-href) `((aside2 ,aside2) (aside2-href ,aside2-href)) '()))
                ,@content))

;; A contact form, for a static site with a small form handler beside it: the
;; page is static, so something on the server has to receive the POST (a few
;; lines of Node, PHP or a hosted forms service). It posts to #:action, so the
;; address never appears on the page. bot-field is a honeypot, which people
;; never see and spam bots fill in; `opened` is filled by js/theme.js with the
;; time the page was opened, so the handler can refuse a message sent within
;; seconds of it, or with no time at all, as a bot's.
;;   @contact-form[#:action "thanks.html"]
(define (contact-form #:action [action "thanks.html"] #:placeholder [placeholder #f])
  (define (field id label type name autocomplete)
    `(div ((class "field"))
          (label ((for ,id)) ,label)
          ,(if (equal? type "textarea")
               `(textarea ((id ,id) (name ,name) (rows "8") (required "")
                           ,@(if placeholder `((placeholder ,placeholder)) '())))
               `(input ((id ,id) (name ,name) (type ,type)
                        (autocomplete ,autocomplete) (required ""))))))
  `(form ((name "contact") (method "POST") (action ,action) (class "contact-form"))
         ;; Inside a div, or decode-paragraphs wraps the bare input in a <p>.
         ;; Hidden fields are still submitted.
         (div ((class "hp") (hidden ""))
              (input ((type "hidden") (name "opened") (value "")))
              (label "Leave this empty " (input ((name "bot-field") (tabindex "-1")))))
         ,(field "cf-name" "Name" "text" "name" "name")
         ,(field "cf-email" "Email" "email" "email" "email")
         ,(field "cf-message" "Message" "textarea" "message" #f)
         (div ((class "field")) (button ((type "submit")) "Send"))))

;; ---------------------------------------------------------------------------
;; Navigation
;;
;; Built from index.ptree, so adding a page to the pagetree adds it to the nav.
;; A hand-written nav is a second list of the site's pages, and the two diverge
;; the first time a page is renamed.
;; ---------------------------------------------------------------------------

;; Links to other sites follow the site's own pages (config.rkt, nav-external).
(define (site-nav here)
  ;; pagetree->list includes the tree's own root node, which is not a page.
  ;; A page can stay in the pagetree (so it keeps its place in the site) while
  ;; staying out of the top nav, which is for sections, not for every leaf.
  (define pages
    (filter (lambda (p)
              (and (string-suffix? (symbol->string p) ".html")
                   (not (select-from-metas 'nav-hide p))))
            ;; The top level only: the blog posts nested under writing.html
            ;; are reached through Writing, not from the bar.
            (or (children 'pagetree-root (site-pagetree)) '())))
  `(nav ((class "wayfinder"))
        ,@(add-between
           (append
            (for/list ([page (in-list pages)])
              (define name (symbol->string page))
              (define label (or (select-from-metas 'nav-title page)
                                (page-title-plain page)
                                name))
              (if (equal? name here)
                  `(span ((class "here")) ,label)
                  `(a ((href ,name)) ,label)))
            (for/list ([link (in-list nav-external)])
              `(a ((href ,(cadr link)) (class "external")) ,(car link))))
           '(span ((class "wayfinder-sep")) "❧"))))

;; ---------------------------------------------------------------------------
;; Titles, dates and the blog
;;
;; A post's title, date and summary are written once, as metas, and everything
;; else is made from them: the heading and date line at the top of the post,
;; the <title> and link-preview tags, the Writing page's Blog list, the
;; previous/next links and the RSS feed. (Before, a post repeated its title in
;; a meta and an @page-title tag, its date in a meta and an @entry-meta line,
;; and the Writing page typed all three out again by hand.)
;;
;; A title with markup is wrapped in @title{…}, because a meta holds a single
;; value:
;;   @define-meta[page-title]{@title{Editing the 1887 English @i{Capital}}}
;; Pollen stores a meta's value as written, without running its tags, so
;; (i "Capital") arrives here as data; title-elements turns it into markup and
;; title-plain into text for places that cannot hold markup.
;; ---------------------------------------------------------------------------

(define (title-elements v)
  (define (convert x)
    (cond
      [(string? x) x]
      [(txexpr? x)
       (define kids (map convert (get-elements x)))
       (case (get-tag x)
         [(i) `(emph () ,@kids)]
         [(b) `(strong () ,@kids)]
         [(sc) `(small-caps () ,@kids)]
         [(title @) `(@ ,@kids)]
         [else (txexpr (get-tag x) (get-attrs x) kids)])]
      [else (format "~a" x)]))
  (cond
    [(not v) '()]
    [(string? v) (list v)]
    [else (let ([c (convert v)])
            (if (and (txexpr? c) (eq? (get-tag c) '@)) (get-elements c) (list c)))]))

(define (title-plain v)
  (let loop ([x (title-elements v)])
    (cond
      [(string? x) x]
      [(txexpr? x) (loop (get-elements x))]
      [(list? x) (string-append* (map loop x))]
      [else ""])))

(define (page-title-plain p) (title-plain (meta-of 'page-title p)))

;; The title for a PDF's running head, escaped for LaTeX.
(define (latex-title p)
  (define t (page-title-plain p))
  (latex-escape (if (string=? t "") "An Essay" t)))

(define month-names
  '#("January" "February" "March" "April" "May" "June" "July" "August"
     "September" "October" "November" "December"))

;; "2026-11-22" -> "22 November 2026"; anything else is returned as written.
(define (format-date ymd)
  (define m (and (string? ymd) (regexp-match #px"^(\\d{4})-(\\d{2})-(\\d{2})$" ymd)))
  (if m
      (format "~a ~a ~a"
              (string->number (cadddr m))
              (vector-ref month-names (sub1 (string->number (caddr m))))
              (cadr m))
      ymd))

;; Drafts: a post with @define-meta[draft]{yes} renders, but stays out of the
;; Writing page, the feed, the sitemap and the previous/next links — unless the
;; build is run with POLLEN=draft, to preview it in place. (POLLEN is part of
;; Pollen's cache key, so the two builds do not overwrite each other's cache.)
(define (showing-drafts?) (equal? (getenv "POLLEN") "draft"))
(define (listed? p)
  (or (showing-drafts?) (not (meta-of 'draft p))))

;; By absolute path, so a page in a subfolder (tests/) finds it too: a bare
;; "index.ptree" is looked up beside whichever source is being rendered.
(define-runtime-path pagetree-path "index.ptree")
(define (site-pagetree) (get-pagetree pagetree-path))

;; Other pages' metas are read only from the Writing page and from the
;; templates, never from a post's own root: a post's root that read another
;; post's metas would make Pollen build that post, whose root would read this
;; one's, and the two builds deadlock. So a post's root uses only its own
;; metas and the pagetree; its previous/next links, which need the
;; neighbours' titles, are added by the template after the page is built.
(define (meta-of key p) (select-from-metas key p))

;; The blog is the pages nested under writing.html in index.ptree, newest first
;; by date.
(define (blog-posts)
  (define kids (or (children 'writing.html (site-pagetree)) '()))
  (sort (filter listed? kids)
        string>? #:key (lambda (p) (format "~a" (or (meta-of 'date p) "")))))

(define (blog-post? p)
  (and (memq p (or (children 'writing.html (site-pagetree)) '())) #t))

;; The pagenode of the source being rendered, from its here-path.
(define (current-pagenode)
  (define here (and (current-metas) (select-from-metas 'here-path (current-metas))))
  (and here
       (string->symbol (path->string (->output-path (file-name-from-path here))))))

;; The Writing page's Blog list: @blog-list[]
(define (blog-list)
  `(entries ()
            ,@(for/list ([p (in-list (blog-posts))])
                `(entry ()
                        (entry-title () (link ((href ,(symbol->string p)))
                                              ,@(title-elements (meta-of 'page-title p))))
                        (entry-meta () ,(format-date (meta-of 'date p)))
                        ,@(let ([s (meta-of 'summary p)]) (if s (list "\n\n" s) '()))))))

;; What a blog post gets above its text and below it.
(define (post-header metas)
  `((crumbs ())
    (page-title () ,@(title-elements (hash-ref metas 'page-title #f)))
    ,@(let ([d (hash-ref metas 'date #f)]) (if d `((entry-meta () ,(format-date d))) '()))))

;; Which of the headpieces (under the date) and tailpieces (at the end) a post
;; takes, of config.rkt's headpiece-count and tailpiece-count (styles.css, .head-N, .tail-N): the blog posts take
;; them in turn, counting from the oldest, so a new post never changes an old
;; one's. An essay outside the blog takes them by its name. The templates put
;; them on <body>: the page's own render cannot ask for the other posts' dates,
;; which would have them render one another.
(define (ornament-classes p)
  (define n (ornament-index p))
  (format "head-~a tail-~a" (add1 (modulo n headpiece-count)) (add1 (modulo n tailpiece-count))))
(define (ornament-index p)
  (define oldest-first (reverse (blog-posts)))
  (or (index-of oldest-first p) (for/sum ([c (in-string (format "~a" p))]) (char->integer c))))

(define (post-nav-html p)
  (if (blog-post? p) (->html (html-fragment (post-footer p))) ""))

(define (post-footer p)
  (define posts (blog-posts))      ; newest first
  (define i (index-of posts p))
  (define newer (and i (> i 0) (list-ref posts (sub1 i))))
  (define older (and i (< i (sub1 (length posts))) (list-ref posts (add1 i))))
  (define (neighbour q rel)
    (if q
        `(post-link ((href ,(symbol->string q)) (rel ,rel))
                    ,@(title-elements (meta-of 'page-title q)))
        `(post-link ((rel ,rel)))))
  `((post-nav () ,(neighbour older "prev") ,(neighbour newer "next"))))

;; Plain HTML tags, for posts imported from elsewhere as HTML. Pollen used to invent these on the
;; fly, as it does for any name it does not know; with allow-unbound-ids? off
;; (see setup), a mistyped tag is now an error instead of a silent new tag, so
;; the real ones are declared.
(define figure (default-tag-function 'figure))
(define figcaption (default-tag-function 'figcaption))
(define img (default-tag-function 'img))
(define iframe (default-tag-function 'iframe))
(define ul (default-tag-function 'ul))
(define li (default-tag-function 'li))
(define pre (default-tag-function 'pre))

(define (dl . content) `(deflist () ,@content))
(define (dt . content) `(defterm () ,@content))
(define (dd . content) `(defdesc () ,@content))

(define (verse-lines content)
  (define lines '())
  (define current '())
  (define (flush!)
    (define line (reverse current))
    (unless (andmap (lambda (x) (and (string? x) (string=? (string-trim x) ""))) line)
      (set! lines (cons line lines)))
    (set! current '()))
  (for ([e (in-list content)])
    (cond
      [(string? e)
       (for ([part (in-list (string-split e "\n" #:trim? #f))]
             [i (in-naturals)])
         (when (> i 0) (flush!))
         (unless (string=? part "") (set! current (cons part current))))]
      [else (set! current (cons e current))]))
  (flush!)
  (for/list ([line (in-list (reverse lines))])
    `(vline () ,@(trim-line line))))

;; Trim only the outer edges of a line, so spacing between inline tags survives.
(define (trim-line line)
  (define (trim-end es side)
    (cond
      [(null? es) es]
      [(string? (car es))
       (define t (if (eq? side 'left)
                     (string-trim (car es) #:right? #f)
                     (string-trim (car es) #:left? #f)))
       (if (string=? t "") (cdr es) (cons t (cdr es)))]
      [else es]))
  (reverse (trim-end (reverse (trim-end line 'left)) 'right)))
(define (sc . content) `(small-caps () ,@content))
;; Rubrication: @rubric{text} sets the words in red, the site's accent (the
;; rubric of a manuscript or a two-colour press). Red in the PDF too.
(define (rubric . content) `(rubric () ,@content))

(define (roman-numeral n)
  (define table '((1000 . "M") (900 . "CM") (500 . "D") (400 . "CD")
                  (100 . "C") (90 . "XC") (50 . "L") (40 . "XL")
                  (10 . "X") (9 . "IX") (5 . "V") (4 . "IV") (1 . "I")))
  (let loop ([n n] [table table] [acc ""])
    (cond
      [(or (zero? n) (null? table)) acc]
      [(>= n (caar table)) (loop (- n (caar table)) table (string-append acc (cdar table)))]
      [else (loop n (cdr table) acc)])))
(define (epigraph #:source [source #f] . content)
  `(epigraph ((source ,(or source ""))) ,@content))
(define (blockquote . content) `(pull-quote () ,@content))
(define (i . content) `(emph () ,@content))
(define (b . content) `(strong () ,@content))

;; A right-aligned attribution under a quotation or a stanza — the .tex's \attrib.
(define (attrib . content) `(attrib () ,@content))

;; The note on the title, set with a dagger and kept out of the numbered
;; sequence. In the .tex it is a \footnote inside \title, and \maketitle resets
;; the footnote counter afterwards — so the PDF has two notes numbered 1, one on
;; the title page and one in the Introduction. Treating it as what it is, an
;; unnumbered title note, removes the collision and makes the body numbering
;; here agree with the numbering in the .aux.
(define (title-note . content) `(title-note () ,@content))

;; A note on sources, in the manner of biblatex's \defbibnote + prenote:
;; written wherever is convenient — conventionally at the head of the document,
;; where the .tex keeps it — and printed immediately before the bibliography's
;; entries, under its heading.
;;
;;   @bibnote{A note on sources. …}            prints
;;   @bibnote[#:print #f]{A note on sources. …} stays in the source, unprinted
;;
;; Its citations are pulled to the end of the citation order, because that is
;; where the note is *printed*. Leaving them where they were *written* would
;; make the note's first reference to a work the full Chicago note and the
;; essay's first reference to the same work a short form pointing back at it —
;; which is backwards, and would look like a citation bug rather than a
;; consequence of where the note sits in the file.
;; #:print #f drops the note's citations along with the note. The `cite` calls
;; inside it have already run by the time this is called — Racket evaluates the
;; arguments first — so their keys are in cite-keys regardless, and without this
;; a suppressed note would still put its works in the bibliography and still
;; shift the short forms of everything it mentioned.
(define (bibnote #:print [print? #t] . content)
  (define seqs (cite-seqs-in content))
  (set! bibnote-seqs (append bibnote-seqs seqs))
  (when print?
    (set! bibnote-blocks (append bibnote-blocks (list content)))
    (set! printed-bibnote-seqs (append printed-bibnote-seqs seqs)))
  '(bibnote-mark ()))

(define (cite-seqs-in elements)
  (for/fold ([acc '()]) ([e (in-list elements)])
    (cond
      [(not (txexpr? e)) acc]
      [(eq? (get-tag e) 'cite-slot)
       (append acc (list (string->number (attr-ref e 'seq))))]
      [else (append acc (cite-seqs-in (get-elements e)))])))
(define (keywords . content) `(keywords () ,@content))

;; ---------------------------------------------------------------------------
;; root — resolve everything, then hand a finished AST to the template
;; ---------------------------------------------------------------------------

;; Swap citeproc's terminal period for whatever the author asked for. Works on
;; both shapes citeproc-render returns: a list of txexpr-elements (html) or a
;; single string (latex).
(define (retermate rendered terminal fmt)
  (define elements (if (list? rendered) rendered (list rendered)))
  ;; A short form ending in a quoted title closes ".”": the period sits
  ;; inside the quotation mark, so strip it there and put the terminal back
  ;; inside the mark for a period or comma, outside for anything else.
  (define (retrim s)
    (define n (string-length s))
    (cond
      [(and (>= n 2) (string-suffix? s ".”"))
       (define base (substring s 0 (- n 2)))
       (if (member terminal '("." ","))
           (string-append base terminal "”")
           (string-append base "”" terminal))]
      [(and (> n 0) (char=? (string-ref s (sub1 n)) #\.))
       (string-append (substring s 0 (sub1 n)) terminal)]
      [else (string-append s terminal)]))
  (cond
    [(null? elements) elements]
    [(string? (last elements)) (append (drop-right elements 1) (list (retrim (last elements))))]
    ;; A quoted title comes back wrapped, e.g. (span () "“Title.”"),
    ;; so reach into the last element when its last child closes ".”".
    [(let ([l (last elements)])
       (and (pair? l) (pair? (cdr l)) (list? (cadr l)) (pair? (cddr l))
            (string? (last l)) (string-suffix? (last l) ".”")))
     (define l (last elements))
     (append (drop-right elements 1)
             (list (append (drop-right l 1) (list (retrim (last l))))))]
    [else (append elements (list terminal))]))

(define (root . body-elements)
  ;; The per-render state is cleared on the way out however root leaves, so a
  ;; page that fails part-way cannot hand its notes and labels to the next page
  ;; built in the same process.
  (dynamic-wind void (lambda () (apply root* body-elements)) reset-state!))

(define (root* . body-elements)
  ;; Only a poly source has a choice of targets. Pollen sets the poly target
  ;; from whatever file is being rendered, so a post read from inside the feed
  ;; would otherwise see 'xml and build itself as LaTeX.
  (define target
    (let ([here (and (current-metas) (hash-ref (current-metas) 'here-path #f))])
      (if (and here (regexp-match? #rx"\\.poly\\.pm$" (format "~a" here)))
          (current-poly-target)
          'html)))
  ;; The e-book is built from the HTML (render.rkt's static-article).
  (define fmt (if (memq target '(html epub)) 'html 'latex))

  ;; A blog post's heading, date line and breadcrumb come from its own metas
  ;; (see "Titles, dates and the blog" above). Only on the web: the posts have
  ;; no PDF target. Its previous/next links are the template's (post-nav-html).
  ;; By its web name whatever the target, so the e-book of a post is still
  ;; known as that post (and keeps its heading and date).
  (define this-page (parameterize ([current-poly-target 'html]) (current-pagenode)))
  (define source-path (and (current-metas) (hash-ref (current-metas) 'here-path #f)))
  (define post? (and (eq? fmt 'html) this-page (blog-post? this-page)))
  (define elements
    (if post? (append (post-header (current-metas)) body-elements) body-elements))

  ;; A post imported from elsewhere (@define-meta[original]{…}) keeps its own
  ;; typography (spaced em dashes), as the rest of its text is kept as published.
  (define typography
    (if (and (current-metas) (hash-ref (current-metas) 'original #f))
        (compose1 smart-quotes smart-dashes smart-ellipses)
        (compose1 fix-em-dashes smart-quotes smart-dashes smart-ellipses)))

  ;; Decode first: paragraphs and typography, before anything is resolved, so
  ;; that placeholders are already sitting in their final paragraphs.
  (define body
    (decode (txexpr 'body '() elements)
            #:txexpr-elements-proc
            (lambda (es) (decode-paragraphs es #:linebreak-proc (lambda (x) (decode-linebreaks x " "))))
            #:string-proc typography
            #:exclude-tags '(pre)))

  ;; Citation order: everything in the body first, in the order written, then
  ;; the bibliography note's citations, because that is where the note prints.
  ;; Chicago short forms are positional, so this is the order citeproc must see.
  (define in-bibnote? (list->seteqv bibnote-seqs))
  (define ordered-seqs
    (append (for/list ([seq (in-range (length cite-keys))]
                       #:unless (set-member? in-bibnote? seq))
              seq)
            (sort printed-bibnote-seqs <)))
  (define ordered-keys (for/list ([seq (in-list ordered-seqs)]) (list-ref cite-keys seq)))
  (define seq->position
    (for/hasheqv ([seq (in-list ordered-seqs)] [position (in-naturals)])
      (values seq position)))

  (define-values (cite-notes bibliography)
    ;; Cited keys come first so the indexes of cite-notes still match
    ;; seq->position; the nocite keys' notes, at the end, are never used.
    (citeproc-render (append ordered-keys
                             (remove* (map (lambda (k) (if (pair? k) (car k) k)) ordered-keys)
                                      (remove-duplicates nocite-keys)))
                     bib-path fmt))

  (define (resolve tx)
    (cond
      [(not (txexpr? tx)) tx]
      [(eq? (get-tag tx) 'cite-slot)
       (define idx (hash-ref seq->position (string->number (attr-ref tx 'seq))))
       (define terminal (attr-ref tx 'terminal ""))
       (define rendered (retermate (list-ref cite-notes idx) terminal fmt))
       ;; The LaTeX side arrives already escaped by pandoc, so it is marked raw
       ;; to keep the serializer from escaping it a second time.
       (if (eq? fmt 'html) `(@ ,@rendered) `(raw-latex () ,@rendered))]
      [(eq? (get-tag tx) 'xref-slot) (resolve-xref tx fmt source-path)]
      [else tx]))

  (define resolved-body (decode body #:txexpr-proc resolve))

  ;; Note bodies are resolved separately: they were captured before decode ran,
  ;; so they are not inside `body` and would otherwise keep their placeholders.
  (define resolved-notes
    (for/list ([nv (in-list notes)])
      (list (vector-ref nv 0)
            (decode-elements (vector-ref nv 2)
                             #:txexpr-proc resolve
                             ;; a note is one run of prose; source line wrapping
                             ;; is the author's convenience, not their intent
                             #:txexpr-elements-proc (lambda (es) (decode-linebreaks es " "))
                             #:string-proc typography))))

  ;; The note was captured before decode ran, so it is decoded here, the same
  ;; way note bodies are.
  (define resolved-bibnote
    (for/list ([block (in-list bibnote-blocks)])
      (decode-elements block
                       #:txexpr-proc resolve
                       #:txexpr-elements-proc
                       (lambda (es)
                         (decode-paragraphs es #:linebreak-proc (lambda (x) (decode-linebreaks x " "))))
                       #:string-proc typography)))

  ;; Collect: what this page tells the others (lib/xrefdb.rkt). Written from
  ;; the html pass only; the other targets number everything identically.
  (define page (and this-page (format "~a" this-page)))
  (when (and page source-path (eq? target 'html))
    (write-record! source-path page
                   ;; From this page's own metas as they stand, not through
                   ;; Pollen: asking Pollen for the metas of the page it is in
                   ;; the middle of building would start building it again.
                   (hash 'title (let ([t (title-plain (hash-ref (current-metas) 'page-title #f))])
                                  (if (string=? t "") page t))
                         'post (post-page? (current-metas))
                         'labels labels
                         'links (remove page (site-links (cons resolved-body
                                                               (map cadr resolved-notes))))
                         'index index-entries
                         ;; Every work cited or @nocite'd, for the Bibliography
                         ;; page (site-bibliography) and works.bib.
                         'works (remove-duplicates
                                 (append (map (lambda (k) (if (pair? k) (car k) k)) cite-keys)
                                         nocite-keys)))))

  ;; "Referred to in": the posts and essays whose records link here. Only
  ;; those: the Writing page and the Index link to everything, and saying so
  ;; at the foot of every essay would tell the reader nothing.
  (define referrers
    (if (and page source-path (eq? target 'html) (post-page? (current-metas)))
        (sort (for/list ([(other rec) (in-hash (all-records source-path))]
                         #:when (and (not (equal? other page))
                                     (record-ref rec 'post #f)
                                     (member page (record-ref rec 'links))))
                (list other (record-ref rec 'title other)))
              string-ci<? #:key cadr)
        '()))

  (define out
    (render-document #:target target
                     #:body resolved-body
                     #:notes resolved-notes
                     #:bibnote resolved-bibnote
                     #:bibliography bibliography
                     #:referrers referrers
                     #:site-url site-url
                     #:initials? (post-page? (current-metas))
                     #:tailpiece? (post-page? (current-metas))))
  out)

;; The site pages an element tree links to: every internal href, by page name,
;; plus every @xref[#:in …]. Fragments and outside addresses are dropped.
(define (site-links trees)
  (define found '())
  (define (walk x)
    (when (txexpr? x)
      (for ([h (in-list (list (attr-ref x 'href #f) (attr-ref x 'in #f)))])
        (when (and (string? h) (not (regexp-match? #rx"^[a-zA-Z][a-zA-Z0-9+.-]*:|^#|^/" h)))
          (define p (car (string-split (string-append h " ") "#")))
          (define p* (string-trim p))
          (when (regexp-match? #rx"\\.html$" p*) (set! found (cons p* found)))))
      (for-each walk (get-elements x))))
  (for ([t (in-list trees)])
    (if (list? t) (if (txexpr? t) (walk t) (for-each walk t)) (walk t)))
  (sort (remove-duplicates found) string<?))

;; Resolve: an @xref becomes its words ("note 32", "section II", "figure 1")
;; and, on the web, a link. A reference into another page that cannot be
;; resolved yet — that page not built, or the label new — prints "??", as
;; LaTeX does, and is reported; tools/check.rkt fails a deploy that still
;; has one after the second render.
(define (resolve-xref tx fmt source-path)
  (define label (attr-ref tx 'label))
  (define in (attr-ref tx 'in #f))
  (define hit
    (if in
        (hash-ref (record-ref (and source-path (read-record source-path in)) 'labels (hash))
                  label #f)
        (hash-ref labels label
                  (lambda () (error 'xref "nothing on this page is labelled ~s" label)))))
  (cond
    [hit
     (define-values (kind n anchor) (apply values hit))
     (define words (format "~a ~a" kind (if (eq? kind 'section) (roman-numeral n) n)))
     (if (eq? fmt 'html)
         `(xref-link ((href ,(string-append (or in "") "#" anchor))) ,words)
         `(@ ,words))]
    [else
     (eprintf "xref: ~s in ~a is not resolved yet (render again)\n" label in)
     (if (eq? fmt 'html)
         `(xref-link ((class "xref-unresolved")) "??")
         `(@ "??"))]))

;; The whole text of a post for the feed: its page made plain (render.rkt's
;; static-article), with every link and image made absolute, since a feed
;; reader shows it away from the site. The heading, date and breadcrumb go:
;; the feed item carries its own title and date. Read through Pollen from the
;; feed, which is not a post, so no post's root is asked for another's doc.
(define (feed-html p)
  (define plain (static-article (parameterize ([current-poly-target 'html]) (get-doc p))
                                #:link-base site-url #:media-base site-url))
  (define kept
    (filter (lambda (e) (not (and (txexpr? e)
                                  (member (attr-ref e 'class #f) '("page-title" "entry-meta")))))
            (get-elements plain)))
  (string-append* (map ->html kept)))

;; ---------------------------------------------------------------------------
;; The e-book
;;
;; template.epub.p calls this with the page's doc, which for the epub target
;; is the web page made plain (render.rkt's static-article). pandoc packages
;; it: it reads the standard footnote markup as footnotes, so they become real
;; EPUB notes that pop up in the reader, and it writes the navigation and
;; metadata files an EPUB needs. Pandoc's own title page is turned off; the
;; essay opens with its own title, as on the web.
;; ---------------------------------------------------------------------------

(define-runtime-path epub-css "lib/epub.css")

(define (epub-bytes doc metas)
  (local-require racket/file racket/system racket/port)
  (define here (hash-ref metas 'here-path))
  (define-values (src-dir src-name must-be-dir?) (split-path here))
  (define title (let ([t (title-plain (hash-ref metas 'page-title #f))]) (if (string=? t "") "An Essay" t)))
  (define date (let ([d (hash-ref metas 'date #f)]) (and d (format "~a" d))))
  (define work (make-temporary-file "pollen-epub-~a" 'directory))
  (dynamic-wind void
                (lambda () (epub-bytes-in work doc metas src-dir src-name title date))
                (lambda () (delete-directory/files work #:must-exist? #f))))

(define (epub-bytes-in work doc metas src-dir src-name title date)
  (local-require racket/file racket/system racket/port)
  (define in (build-path work "essay.html"))
  (define out (build-path work "essay.epub"))
  (display-to-file
   (string-append "<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\">"
                  (->html `(title () ,title))
                  "</head><body>" (->html doc) "</body></html>")
   in #:exists 'replace)
  (define err (open-output-string))
  (define ok?
    (parameterize ([current-error-port err] [current-output-port err])
      (apply system* (pandoc-exe)
             (append
              (list "--from" "html" "--to" "epub3" "--output" (path->string out)
                    "--epub-title-page=false"
                    "--css" (path->string epub-css)
                    ;; images are named relative to the page's source
                    "--resource-path" (path->string src-dir)
                    "--metadata" (string-append "title=" title)
                    ;; A fixed identifier, the essay's address: pandoc would
                    ;; otherwise mint a new one each build, and a reading app
                    ;; would take every rebuild for a different book.
                    "--metadata" (string-append "identifier="
                                                (page-url (regexp-replace #rx"\\.poly\\.pm$|\\.html\\.pm$"
                                                                          (path->string src-name) ".html")))
                    "--metadata" (string-append "author=" site-author)
                    "--metadata" "lang=en")
              (if date (list "--metadata" (string-append "date=" date)) '())
              (list (path->string in))))))
  (unless ok? (error 'epub "pandoc failed:\n~a" (get-output-string err)))
  (file->bytes out))

;; Spaces around an em dash are closed up, the house style ("word—word"): a
;; dash typed with spaces round it is a slip, not a decision.
(define (fix-em-dashes s)
  (regexp-replace* #px"(?<=\\S)[   ]+—[   ]+(?=\\S)" s "—"))

;; @site-index[] — the Index page: every page's @idx entries, merged by key, as
;; scriblib's book-index merges a term's page numbers. Each page a term appears
;; on is listed once, by title, linked to the first place it appears; further
;; places on the same page follow as numbered links.
(define (site-index)
  (define here (and (current-metas) (select-from-metas 'here-path (current-metas))))
  (define records (if here (all-records here) (hash)))
  ;; key -> sub (or #f) -> page -> anchors, in document order
  (define table (make-hash))
  (for* ([(page rec) (in-hash records)]
         [e (in-list (record-ref rec 'index))])
    (define-values (key sub anchor) (apply values e))
    (define subs (hash-ref! table key make-hash))
    (define pages (hash-ref! subs sub make-hash))
    (hash-update! pages page (lambda (as) (append as (list anchor))) '()))
  (define (title-of page) (record-ref (hash-ref records page #f) 'title page))
  (define (places pages)
    (add-between
     (for/list ([page (in-list (sort (hash-keys pages) string-ci<? #:key title-of))])
       (define anchors (hash-ref pages page))
       ;; Spaces between the numbers, so a long run wraps on a phone instead
       ;; of pushing the page wider than the screen.
       `(span ((class "index-place"))
              (a ((href ,(format "~a#~a" page (car anchors)))) (em () ,(title-of page)))
              ,@(append*
                 (for/list ([a (in-list (cdr anchors))] [i (in-naturals 2)])
                   (list " "
                         `(a ((href ,(format "~a#~a" page a)) (class "index-more")
                              (aria-label ,(format "~a, place ~a" (title-of page) i)))
                             ,(number->string i)))))))
     "; "))
  (define keys (sort (hash-keys table) string<? #:key index-sort-key))
  (define (initial k)
    (define s (index-sort-key k))
    (if (string=? s "") "#" (string-upcase (substring s 0 1))))
  (if (null? keys)
      '(div ((class "index-empty")) "Nothing has been indexed yet.")
      `(div ((class "site-index"))
            ,@(for/list ([group (in-list (group-by initial keys))])
                `(section ((class "index-letter") (id ,(format "index-~a" (string-downcase (initial (car group))))))
                          (h2 () ,(initial (car group)))
                          ;; One flat list, sub-entries as items of their own:
                          ;; a list item holding a nested list has its text
                          ;; wrapped in a body paragraph by decode-paragraphs,
                          ;; indent and justification included.
                          (ul ((class "index-list"))
                              ,@(append*
                                 (for/list ([k (in-list group)])
                                   (define subs (hash-ref table k))
                                   (define named (sort (filter values (hash-keys subs)) string<? #:key index-sort-key))
                                   (cons
                                    `(li ((class "index-entry"))
                                         (span ((class "index-key")) ,k)
                                         ,@(if (hash-has-key? subs #f) `(" " ,@(places (hash-ref subs #f))) '()))
                                    (for/list ([s (in-list named)])
                                      `(li ((class "index-entry index-sub-entry"))
                                           (span ((class "index-sub")) ,s) " "
                                           ,@(places (hash-ref subs s)))))))))))))

;; The citation keys of every work cited anywhere on the site, from the pages'
;; records (lib/xrefdb.rkt), sorted. Read by the Bibliography page and by
;; works.bib.pp.
(define (site-works here)
  (sort (remove-duplicates
         (for*/list ([(page rec) (in-hash (all-records here))]
                     [k (in-list (record-ref rec 'works))])
           k))
        string<?))

;; @site-bibliography[] — the Bibliography page: one Chicago bibliography of
;; every work cited in the essays and posts, formatted by the same citeproc
;; run the pages use, so an entry reads here exactly as it does under an essay.
(define (site-bibliography)
  (define here (and (current-metas) (select-from-metas 'here-path (current-metas))))
  (define keys (if here (site-works here) '()))
  (cond
    [(null? keys) '(div ((class "index-empty")) "Nothing has been cited yet.")]
    [else
     (define-values (notes entries) (citeproc-render keys bib-path 'html))
     `(div ((class "bibliography site-bibliography"))
           ,@(for/list ([entry (in-list entries)])
               `(div ((class "bib-entry")) ,@entry)))]))

;; Alphabetical order ignores case, accents and leading punctuation, so
;; "Élie" files under E and "“Das Kapital”" under D.
(define (index-sort-key s)
  (define folded
    (list->string
     (for/list ([c (in-string (string-normalize-nfd (string-downcase s)))]
                #:unless (char-general-category-is-mark? c))
       c)))
  (let ([t (regexp-replace #px"^[^a-z0-9]+" folded "")])
    (if (string=? t "") folded t)))

(define (char-general-category-is-mark? c)
  (memq (char-general-category c) '(mn mc me)))

(define-component site-index #:css
#<<CSS
/* The Index page (pollen.rkt, site-index). */
.site-index { margin-top: 1rem; }
.index-letter h2 {
  font-family: var(--display);
  font-weight: 400;
  font-size: 1.4rem;
  color: var(--accent);
  margin: 1.8rem 0 .5rem;
  padding-bottom: .2rem;
  position: relative;
}
/* the Fell knot chain of styles.css, under each letter */
.index-letter h2::after {
  content: ''; position: absolute; left: 0; right: 0; bottom: -4px; height: 8px;
  background-color: var(--accent);
  -webkit-mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
  mask: url("images/ornaments/fell-knot.png") center / 41px 8px round no-repeat;
}
.index-list { list-style: none; margin: 0; padding: 0; }
.index-entry { margin: .35rem 0; padding-left: 1.4rem; text-indent: -1.4rem; line-height: 1.45; text-align: left; hyphens: manual; }
.index-sub-entry { margin-top: .1rem; padding-left: 2.8rem; }
.index-key { font-weight: 700; }
.index-more {
  font-size: .8em;
  font-variant-numeric: oldstyle-nums;
  color: var(--accent);
  text-decoration: none;
}
.index-more:hover { text-decoration: underline; }
.index-empty { font-style: italic; color: var(--muted); }
/* Two columns on a desktop screen. A letter's heading stays with its first
   entries, and an entry is never split across the columns. */
@media (min-width: 52rem) {
  .site-index { margin-inline: calc((var(--measure) - 44rem) / 2); column-count: 2; column-gap: 2.6rem; column-rule: 1px solid var(--rule); }
  .index-letter h2 { break-after: avoid; }
  .index-letter:first-child h2 { margin-top: 0; }
  .index-entry { break-inside: avoid; }
}
CSS
  )

;; Decorated initials belong to the posts and essays, not to About or
;; Writing, which share this renderer. A post is a page on the essay template
;; (named either "template-essay.html" or "template-essay.html.p") or any page
;; with a date: an imported post on the plain template is a post all the same.
(define (essay-template? metas)
  (define t (and metas (hash-ref metas 'template #f)))
  (and t
       (for/or ([name (in-list (if (list? t) t (list t)))])
         (string-prefix? (format "~a" name) "template-essay.html"))))

;; The books a page is also built as, from its own template list: an e-book
;; when it names template.epub, a PDF when it names template.pdf, in that
;; order. Asked of the list, not of the folder, so a link cannot point at a
;; file that is never built, nor a file be built that nothing links to.
(define (book-formats p)
  (define t (meta-of 'template p))
  (define names (map (lambda (x) (format "~a" x)) (cond [(list? t) t] [t (list t)] [else '()])))
  (for/list ([ext (in-list '("epub" "pdf"))]
             #:when (member (string-append "template." ext) names))
    ext))

(define (page-base p) (regexp-replace #rx"\\.html$" (format "~a" p) ""))

;; The download links in the View menu (template-essay.html.p).
(define (download-links p)
  (define labels (hash "epub" "E-book (EPUB)" "pdf" "Print (PDF)"))
  (define links
    (for/list ([ext (in-list (book-formats p))])
      `(a ((href ,(string-append (page-base p) "." ext)) (download "")) ,(hash-ref labels ext))))
  (if (null? links)
      ""
      `(div ((class "controls-downloads"))
            (span ((class "controls-label")) "Download")
            ,@links)))

;; Every book on the site, as (format . source): what tools/build.rkt asks
;; Pollen to make, one `raco pollen render -t <format>` per format. One
;; process per format because Pollen compiles a poly source once per process,
;; under whichever target first asks for it, and gives that one doc to every
;; target after: rendered in the same run as the web pages, a PDF would be
;; handed the HTML. (So a pagetree of the books, rendered by a directory
;; render with everything else, cannot work.)
(define (book-builds)
  (for*/list ([p (in-list (pagetree->list (site-pagetree)))]
              [ext (in-list (book-formats p))])
    (define source (string-append (page-base p) ".poly.pm"))
    (unless (file-exists? (build-path (current-project-root) source))
      (error 'book-builds "~a names template.~a, but only a poly source (~a) can have a second target"
             p ext source))
    (cons ext source)))

(define-component downloads #:css
#<<CSS
/* The e-book and PDF links in the essay's View menu. */
.controls-downloads { border-top: 1px solid var(--rule); margin-top: .35rem; padding-top: .45rem; display: flex; flex-direction: column; gap: .25rem; }
.controls-downloads a {
  font-size: .84rem;
  font-style: italic;
  color: var(--muted);
  text-decoration: none;
  padding: .1rem .7rem;
}
.controls-downloads a:hover { color: var(--accent); }
CSS
  )

(define (post-page? metas)
  (or (essay-template? metas)
      (and metas (hash-ref metas 'date #f) #t)))

;; ---------------------------------------------------------------------------
;; Addresses
;;
;; The site's own URL (config.rkt, site-url) is used by the feed, the sitemap
;; and each page's canonical link. The canonical form of a page is its .html
;; name, which is what every link on the site and in the feed already uses,
;; and the home page is the bare root.
;; ---------------------------------------------------------------------------

;; A link to a stylesheet or script, stamped with a hash of the file
;; ("styles.css?v=63223d0524"), so a browser that cached the old file fetches
;; the new one, and only when it has changed. A file Pollen makes (styles.css,
;; from styles.css.pp) is brought up to date first: a directory render does
;; not build the stylesheet before the pages, whatever its documentation says
;; (checked 14 Dec 2026), so without this a page could be stamped with the
;; stylesheet it replaces. The setup module's watchlist rebuilds every page
;; when the stylesheet or a script changes; tools/check.rkt checks every stamp.
(define (asset-url rel)
  (define f (build-path (current-project-root) rel))
  (define source (get-source f))
  (when source (render-to-file-if-needed source))
  (format "~a?v=~a" rel (substring (call-with-input-file f sha1) 0 10)))

(define (page-url p)
  (define name (format "~a" p))
  (if (equal? name "index.html")
      (string-append site-url "/")
      (string-append site-url "/" name)))

;; The <head> tags that describe a page to search engines and to link previews
;; (Mastodon, Bluesky, Slack, iMessage…): description, canonical address, and
;; Open Graph title/description/type, plus the publication date on a dated
;; page. Built as x-expressions and serialised with ->html, so a quotation
;; mark or ampersand in a title or summary is escaped instead of breaking the
;; attribute it sits in. Both templates call this, so they cannot drift.
(define (head-tags here #:site-name [site-name site-name])
  (define (meta-text key)
    (define v (select-from-metas key here))
    (and v (format "~a" v)))
  (define title (let ([t (page-title-plain here)]) (if (string=? t "") site-name t)))
  (define summary (meta-text 'summary))
  (define date (meta-text 'date))
  (define url (page-url here))
  (define tags
    `(,@(if summary `((meta ((name "description") (content ,summary)))) '())
      (link ((rel "canonical") (href ,url)))
      (meta ((property "og:site_name") (content ,site-name)))
      (meta ((property "og:title") (content ,title)))
      ,@(if summary `((meta ((property "og:description") (content ,summary)))) '())
      (meta ((property "og:url") (content ,url)))
      (meta ((property "og:type") (content ,(if date "article" "website"))))
      ,@(if date `((meta ((property "article:published_time") (content ,date)))) '())
      (meta ((name "twitter:card") (content "summary")))))
  (string-join (map ->html tags) "\n"))

(module+ test
  (require rackunit)
  (check-equal? (page-url 'index.html) (string-append site-url "/"))
  (check-equal? (page-url "labor.html") (string-append site-url "/labor.html"))
  (check-equal? (roman-numeral 1) "I")
  (check-equal? (roman-numeral 14) "XIV")
  (check-equal? (roman-numeral 1999) "MCMXCIX")
  ;; The author supplies the sentence's punctuation; citeproc's period goes.
  (check-equal? (retermate '("Harrison, " (em () "History") ", 4.") "" 'html)
                '("Harrison, " (em () "History") ", 4"))
  (check-equal? (retermate '("Harrison, " (em () "History") ", 4.") "." 'html)
                '("Harrison, " (em () "History") ", 4."))
  ;; A short form ending in a quoted title: the period sits inside the mark.
  (check-equal? (retermate '("Collins, “Marx.”") "" 'html) '("Collins, “Marx”"))
  (check-equal? (retermate '("Collins, “Marx.”") "." 'html) '("Collins, “Marx.”"))
  (check-equal? (retermate '("Collins, “Marx.”") ";" 'html) '("Collins, “Marx”;"))
  (check-equal? (retermate '("A, " (span () "“Title.”")) "" 'html)
                '("A, " (span () "“Title”")))
  (check-equal? (retermate "Harrison, \\emph{History}, 4." "" 'latex)
                '("Harrison, \\emph{History}, 4"))
  (check-equal? (essay-template? (hash 'template "template-essay.html.p")) #t)
  (check-equal? (essay-template? (hash 'template '("template-essay.html.p" "template.ltx.p"))) #t)
  (check-equal? (essay-template? (hash 'template '("template-essay.html" "template.ltx"))) #t)
  (check-equal? (essay-template? (hash 'template "template.html.p")) #f)
  (check-equal? (essay-template? (hash)) #f)
  (check-equal? (post-page? (hash 'date "2021-03-03")) #t)
  (check-equal? (post-page? (hash 'page-title "About")) #f)
  ;; Lines come from the source's newlines; blank lines vanish; spacing
  ;; between inline tags inside a line survives.
  (check-equal? (verse-lines '("one\ntwo " (emph () "three") "\n\nfour"))
                '((vline () "one") (vline () "two " (emph () "three")) (vline () "four")))
  ;; Dashes close up between words, and only there.
  (check-equal? (fix-em-dashes "records — but") "records—but")
  (check-equal? (fix-em-dashes "records—but") "records—but")
  (check-equal? (fix-em-dashes "— opening") "— opening")
  (check-equal? (fix-em-dashes "a – b") "a – b")
  (check-equal? (slugify '("The " (emph () "Capital") " of 1887")) "the-capital-of-1887")
  (check-equal? (index-sort-key "Élie, Jean") "elie, jean")
  (check-equal? (index-sort-key "“Das Kapital”") "das kapital”")
  (check-equal? (site-links '((article () (a ((href "labor.html#note-3")) "x")
                                       (a ((href "https://x.org/a.html")) "y")
                                       (a ((href "#here")) "z")
                                       (xref-slot ((label "l") (in "defenders-of-the-text.html")))
                                       (a ((href "labor.html")) "again"))))
                '("defenders-of-the-text.html" "labor.html")))
