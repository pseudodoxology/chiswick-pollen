@(local-require pollen/template pollen/core racket/file)
@(define page-name (format "~a" here))
@(define page (let ([t (page-title-plain here)]) (if (string=? t "") site-name t)))
@(define title (if (equal? page site-name) site-name (format "~a — ~a" page site-name)))
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
@(->html `(title () ,title))
@(head-tags here)
@(->html `(link ((rel "alternate") (type "application/rss+xml") (title ,feed-title) (href "feed.xml"))))
<link rel="icon" href="favicon.svg" type="image/svg+xml">
<link rel="icon" href="favicon-32.png" type="image/png" sizes="32x32">
<link rel="apple-touch-icon" href="apple-touch-icon.png">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=IM+Fell+Double+Pica:ital@"@"0;1&family=Libre+Caslon+Display&family=Libre+Caslon+Text:ital,wght@"@"0,400;0,700;1,400&display=swap" rel="stylesheet">
<link rel="stylesheet" href="@(asset-url "styles.css")">
</head>
<body class="@(ornament-classes here)">

<div class="leaf">
  @(->html (site-nav page-name))

  <header class="folio">
    <span class="folio-num"></span>
    <span class="folio-title">@(->html `(a ((href "index.html")) ,site-name))</span>
    <span class="folio-section"><button type="button" id="themeToggle">Light &amp; dark</button></span>
  </header>

  @(->html doc)
</div>

<script src="@(asset-url "js/theme.js")"></script>
</body>
</html>
