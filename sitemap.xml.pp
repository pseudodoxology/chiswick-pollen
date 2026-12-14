#lang pollen
@(let ()
  ;; sitemap.xml for search engines: every page in index.ptree, at its
  ;; canonical address (page-url in pollen.rkt), with <lastmod> where the page
  ;; carries a date meta. robots.txt points crawlers here. One expression, so
  ;; that no stray newline lands before the XML declaration.
  ;; Read as HTML, for the reason given in feed.xml.pp: the first touch of a
  ;; poly source in a build fixes the target it is loaded under.
  (local-require pollen/core pollen/pagetree pollen/setup racket/list xml)
  (parameterize ([current-poly-target 'html])
  (define (meta key p) (let ([v (select-from-metas key p)]) (and v (format "~a" v))))
  (define pages
    (filter (λ (p) (and (regexp-match? #rx"[.]html$" (symbol->string p)) (listed? p)))
            (pagetree->list (get-pagetree "index.ptree"))))
  (define (entry p)
    `(url (loc ,(page-url p))
          ,@(let ([d (meta 'date p)]) (if d `((lastmod ,d)) '()))))
  (define doc
    `(urlset ((xmlns "http://www.sitemaps.org/schemas/sitemap/0.9"))
             ,@(map entry pages)))
  (string-append "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" (xexpr->string doc) "\n")))
