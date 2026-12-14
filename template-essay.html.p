@(local-require pollen/template pollen/core racket/file)
@(define page-name (format "~a" here))
@(define title (let ([t (page-title-plain here)]) (if (string=? t "") "An Essay" t)))
@; The stylesheet is a separate file, so a browser will happily keep serving a
@; cached copy of it after a rebuild — a CSS change can look like it did nothing.
@; Stamping the link with the file's mtime makes every edit a new URL.
<!doctype html>
<html lang="en" data-notes="pane">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
@(->html `(title () ,(format "~a — ~a" title site-name)))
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

@; The site's own navigation is the first thing on the page, above the frame,
@; in the band the reading options used to occupy. Those have gone into the
@; running head as a dropdown, so this row carries nothing but wayfinding.
@(->html (site-nav page-name))

<div class="leaf">
  @; folio-reading gives the head a fourth cell for the view menu. The class is
  @; only on the essay: the ordinary pages keep the three-column head, where the
  @; outer cell already carries their theme toggle.
  <header class="folio folio-reading">
    <span class="folio-num" id="folioNum"></span>
    <span class="folio-title">@(->html `(a ((href "index.html")) ,site-name))</span>
    @(->html `(span ((class "folio-section") (id "folioSection") (data-fallback ,title))))

    @; <details> is the whole dropdown: it opens, closes and takes focus with no
    @; script at all. The script only closes it once a mode has been chosen, and
    @; dismisses it on Escape or a click outside, which <details> does not do.
    <details class="viewmenu" id="viewMenu">
      <summary>View</summary>
      <div class="controls" role="group" aria-label="Reading options">
        <span class="controls-label">Notes</span>
        <button type="button" data-mode="footnote">As endnotes</button>
        <button type="button" data-mode="inline">In the text</button>
        <button type="button" data-mode="tooltip">As tooltips</button>
        <button type="button" data-mode="pane" class="on">In a pane</button>
        <button type="button" data-mode="hidden">Hidden</button>
        <button type="button" id="themeToggle" class="theme">Light &amp; dark</button>
        @(let ([d (download-links here)]) (if (string? d) d (->html d)))
      </div>
    </details>
  </header>

  @; The panes exist in the markup for every mode and only become panes under
  @; [data-notes="pane"]; in the others .main-pane and .spread are plain blocks
  @; and the notes pane is display:none, so the essay lays out exactly as before.
  <div class="spread">
    <div class="main-pane" id="mainPane">
      @(->html doc)
      @; A post's previous/next links, from the pagetree and its neighbours'
      @; metas — here rather than in the page's root, which must not read
      @; other posts (see pollen.rkt).
      @(post-nav-html here)
    </div>

    <aside class="notes-pane" id="notesPane" aria-label="Notes">
      <div class="notes-header">
        <div class="notes-bar">
          <span class="notes-title">Notes</span>
          <span class="notes-count" id="notesCount"></span>
          @; The search field starts folded away behind this button, so the
          @; header is one line until someone actually wants to search.
          <button type="button" class="notes-search-toggle" id="notesSearchToggle"
                  aria-controls="notesSearch" aria-expanded="false" title="Search the notes">Search</button>
        </div>
        <input type="search" id="notesSearch" class="notes-search" hidden
               placeholder="Search the notes" autocomplete="off" spellcheck="false">
      </div>
      <div class="notes-inner" id="notesInner">
        <p class="notes-empty">No notes match your search.</p>
      </div>
    </aside>
  </div>
</div>

<script src="@(asset-url "js/essay.js")"></script>
</body>
</html>
