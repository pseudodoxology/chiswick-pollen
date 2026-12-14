#lang racket/base

;; config.rkt — everything that makes your site your site, in one place.
;;
;; The engine (pollen.rkt, lib/, the templates, the feed, the sitemap and the
;; tools) reads these values and never keeps its own copy of them: an address
;; typed in two places is two addresses the first time the site moves. The
;; build scripts ask Racket for the values they need (tools/config-value.rkt).
;;
;; Plain racket/base, no Pollen: pollen.rkt's setup submodule reads it too.

(provide (all-defined-out))

;; The site's address, without a trailing slash: canonical links, the feed,
;; the sitemap, the e-books' identifiers, and the link checker.
(define site-url "https://example.com")

;; The name in the running head, in each page's <title> and in link previews;
;; and the e-books' author.
(define site-name "A. N. Author")
(define site-author "A. N. Author")

;; The feed's title (feed.xml.pp) and the RSS link in every page's <head>.
(define feed-title "A. N. Author — Writing")

;; Links in the navigation bar to other sites, after the site's own pages:
;; (label url).
(define nav-external '())

;; The biblatex or BibTeX file every citation is formatted from, relative to
;; the project folder. It may live outside it (say, beside a book's LaTeX).
(define bibliography-file "bibliography.bib")

;; The first line of the public BibTeX download (works.bib.pp).
(define bibtex-header "% Works cited on this site, as BibTeX.")

;; Where `raco pollen publish .` and the build scripts put the finished site.
;; A relative path is taken from the project folder. It must be outside the
;; project (Pollen refuses to publish into its own sources), so the default is
;; a folder beside it. The environment variable POLLEN_PUBLISH overrides it.
(define publish-folder "../site-publish")

;; How many headpieces and tailpieces the stylesheet has (styles.css.pp,
;; .head-N and .tail-N; images/ornaments/willoughby-*.png). Posts take them
;; in turn, oldest first, so a new post never changes an old one's.
(define headpiece-count 9)
(define tailpiece-count 13)
