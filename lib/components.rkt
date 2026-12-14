#lang racket/base

;; components.rkt — the stylesheet's parts, after pollen-component.
;;
;; Leandro Facchinetti's pollen-component
;; (https://docs.racket-lang.org/pollen-component/) answers "what makes up a
;; link on this site?" by keeping a tag's markup, CSS and JavaScript in one
;; place: `define-component` files the CSS under the component's name, and
;; styles.css.pp writes out (components/css) in order. This does the CSS half
;; of that, for this site's shape. The package itself is not used: its
;; components pick their markup at the moment the tag is called, by output
;; type, whereas here a tag only leaves a placeholder that `root` resolves
;; once the whole page is known (note numbers, citations, cross-references)
;; and render.rkt then draws for each target. So the CSS sits next to the
;; renderer that draws the element, which is the same idea: the HTML
;; `add-contents` writes and the CSS that styles it are one edit, not two
;; files apart.
;;
;; Also here: the helpers styles.css.pp is written with. "@" is the project's
;; command character (pollen.rkt, setup), so CSS's own at-rules are written as
;; tags: @media["(max-width: 60rem)"]{…}, @keyframes["landing"]{…}.

(require racket/string racket/list)

(provide define-component components/css components-stylesheet
         palette palette-css dark-only media keyframes)

;; component name -> CSS, in the order defined.
(define components/css (make-parameter '()))

;;   (define-component contents #:css "…" "…")
(define-syntax-rule (define-component name #:css css ...)
  (components/css (append (filter (lambda (c) (not (eq? (car c) 'name))) (components/css))
                          (list (cons 'name (string-append css ...))))))

;; Every component's CSS, each under a comment naming it, for the end of
;; styles.css.pp. Last in the sheet, as they were when the CSS was one file.
(define (components-stylesheet)
  (string-join
   (for/list ([c (in-list (components/css))])
     (format "/* ---- component: ~a (defined beside its renderer: grep define-component) ---- */\n~a"
             (car c) (string-trim (cdr c))))
   "\n\n"))

;; ---------------------------------------------------------------------------
;; The palette, written once
;;
;; The stylesheet used to write the dark palette twice — for "follow the
;; system" (prefers-color-scheme) and for "the reader chose dark"
;; (data-theme, set by js/theme.js) — and the light one a third time. Three
;; copies of nine colours; change one and miss another, and dark mode differs
;; depending on how the reader arrived at it. Here each colour is one row.
;; ---------------------------------------------------------------------------

(define palette
  ;; token          light                       dark
  '((paper          "#ece2c6"                   "#211a11")
    (paper-raise    "#e6dbba"                   "#2a2216")
    (edge           "#ddd0ac"                   "#171208")
    (ink            "#1a140c"                   "#f1e6c8")
    (ink-soft       "#33291a"                   "#dccdaa")
    (muted          "#5f5136"                   "#ad9c74")
    (rule           "#2b2318"                   "#5d4f34")
    ;; Rubric red: a vermilion dark enough to read as text on the paper
    ;; (about 5.4:1), and in the dark scheme a lighter red, not the old copper.
    (accent         "#b0241b"                   "#e5604a")
    (accent-wash    "rgba(176, 36, 27, .12)"    "rgba(229, 96, 74, .16)")))

(define (declarations which indent)
  (string-join
   (for/list ([row (in-list palette)])
     (format "~a--~a: ~a;" indent (first row) (if (eq? which 'light) (second row) (third row))))
   "\n"))

(define (palette-css)
  (string-append
   ":root {\n" (declarations 'light "  ") "\n}\n\n"
   (dark-only ":root" (declarations 'dark "") #:root? #t)))

;; A rule that applies in dark mode only, however the reader got there: the
;; system's preference (unless they chose light) or their own choice of dark.
;; One call, so the two forms cannot drift apart.
;;   (dark-only "[data-notes=\"tooltip\"] .note-body" "box-shadow: …;")
(define (dark-only selector body #:root? [root? #f])
  (define (indent s pad)
    (string-join (for/list ([l (in-list (string-split s "\n"))]) (string-append pad (string-trim l))) "\n"))
  (define system (if root? ":root:not([data-theme=\"light\"])" (string-append ":root:not([data-theme=\"light\"]) " selector)))
  (define chosen (if root? ":root[data-theme=\"dark\"]" (string-append ":root[data-theme=\"dark\"] " selector)))
  (string-append
   "@media (prefers-color-scheme: dark) {\n"
   "  " system " {\n" (indent body "    ") "\n  }\n"
   "}\n\n"
   chosen " {\n" (indent body "  ") "\n}"))

;; CSS at-rules, as tags.
(define (media query . body) (string-append "@media " query " {" (string-append* body) "}"))
(define (keyframes name . body) (string-append "@keyframes " name " {" (string-append* body) "}"))

(module+ test
  (require rackunit)
  (define-component one #:css "a { }")
  (define-component two #:css "b { }" " c { }")
  (check-equal? (map car (components/css)) '(one two))
  (check-equal? (cdr (assq 'two (components/css))) "b { } c { }")
  ;; Redefining replaces, so a re-run module does not double its CSS.
  (define-component one #:css "a { color: red; }")
  (check-equal? (map car (components/css)) '(two one))
  (check-equal? (media "(max-width: 1px)" "\n.x { }\n") "@media (max-width: 1px) {\n.x { }\n}")
  (check-true (string-contains? (palette-css) "--accent-wash: rgba(229, 96, 74, .16);"))
  (check-equal? (dark-only ".x" "color: red;")
                (string-append "@media (prefers-color-scheme: dark) {\n"
                               "  :root:not([data-theme=\"light\"]) .x {\n    color: red;\n  }\n}\n\n"
                               ":root[data-theme=\"dark\"] .x {\n  color: red;\n}")))
