#lang pollen
@(let ()
  ;; RSS 2.0 feed for the Writing section. Items are the pages in index.ptree
  ;; that carry a `date` meta (YYYY-MM-DD), newest first; title from
  ;; page-title, description from summary, and the whole text, notes and all,
  ;; in content:encoded (pollen.rkt's feed-html), so the essay can be read in
  ;; the feed reader. To add a post to the feed, give it a date meta.
  ;; Everything is one expression so that no stray newline lands before the
  ;; XML declaration. tools/checksite.py parses the result as XML and checks
  ;; every item before a deploy.
  ;; Every page is read as HTML. Pollen loads a source once per build, under
  ;; whatever target is current at the first touch; rendering feed.xml makes
  ;; that 'xml, and the poly essay, loaded under 'xml to read its title, would
  ;; then hand back its LaTeX when asked for its text — and Pollen would cache
  ;; that LaTeX as its HTML.
  (local-require pollen/core pollen/pagetree pollen/setup racket/list racket/string
                 racket/date xml)
  (parameterize ([current-poly-target 'html])
  (define (meta key p) (let ([v (select-from-metas key p)]) (and v (format "~a" v))))
  (define pages
    (sort (filter (λ (p) (and (meta 'date p) (listed? p)))
                  (pagetree->list (get-pagetree "index.ptree")))
          string>? #:key (λ (p) (meta 'date p))))
  (define days '#("Sun" "Mon" "Tue" "Wed" "Thu" "Fri" "Sat"))
  (define months '#("Jan" "Feb" "Mar" "Apr" "May" "Jun" "Jul" "Aug" "Sep" "Oct" "Nov" "Dec"))
  (define (rfc822 ymd)
    (define parts (map string->number (string-split ymd "-")))
    (define secs (find-seconds 0 0 12 (third parts) (second parts) (first parts) #f))
    (define d (seconds->date secs #f))
    (format "~a, ~a ~a ~a 12:00:00 +0000"
            (vector-ref days (date-week-day d))
            (~r2 (date-day d)) (vector-ref months (sub1 (date-month d))) (date-year d)))
  (define (~r2 n) (if (< n 10) (format "0~a" n) (format "~a" n)))
  ;; page-url (pollen.rkt) is the one place the site's address is written.
  (define (url p) (page-url p))
  (define (item p)
    `(item (title ,(let ([t (page-title-plain p)]) (if (string=? t "") (format "~a" p) t)))
           (link ,(url p))
           (guid ((isPermaLink "true")) ,(url p))
           (pubDate ,(rfc822 (meta 'date p)))
           ,@(let ([s (meta 'summary p)]) (if s `((description ,s)) '()))
           (content:encoded ,(feed-html p))))
  (define feed
    `(rss ((version "2.0") (xmlns:atom "http://www.w3.org/2005/Atom")
           (xmlns:content "http://purl.org/rss/1.0/modules/content/"))
          (channel
           (title ,feed-title)
           (link ,(url "writing.html"))
           (atom:link ((href ,(url "feed.xml")) (rel "self") (type "application/rss+xml")))
           (description ,(or (meta 'summary "writing.html") ""))
           (language "en")
           ,@(if (null? pages) '() `((lastBuildDate ,(rfc822 (meta 'date (first pages))))))
           ,@(map item pages))))
  (string-append "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" (xexpr->string feed) "\n")))
