# Build, test and publish the site (Windows PowerShell). Run from anywhere:
#
#     powershell -ExecutionPolicy Bypass -File tools\build.ps1
#
# tools/build.sh does the same on macOS and Linux. The finished site goes to
# config.rkt's publish-folder (or $env:POLLEN_PUBLISH): Pollen leaves out the
# sources, templates, lib\, tests\, tools\ and the docs (pollen.rkt's
# omitted-path?), so the folder can be uploaded to any static host as it is.

# Not 'Stop': raco writes progress to stderr, which PowerShell 5.1 turns into
# ErrorRecords even on a clean exit. Exit codes are checked instead.
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Step($name, [scriptblock]$block) {
    "== $name"
    & $block
    if ($LASTEXITCODE -ne 0) { "FAILED: $name"; exit 1 }
}

Step 'unit tests' { raco test pollen.rkt lib\render.rkt lib\citeproc.rkt lib\xrefdb.rkt lib\components.rkt lib\bibtex.rkt }

# From config.rkt, through Racket, so this script keeps no copy of them.
$publish = racket tools\config-value.rkt publish-directory
$site = racket tools\config-value.rkt site-url
if (-not $publish -or -not $site) { "FAILED: could not read config.rkt"; exit 1 }

# Serial on purpose: parallel renders (-j, -p) can corrupt Pollen's cache on
# synced folders (OneDrive, Dropbox) and still exit 0.
#
# Twice, as LaTeX runs twice: each page records its labels, links and index
# entries in xref\ as it renders (lib\xrefdb.rkt), and a page that refers to
# one rendered after it, the Index, and every "Referred to in" list read those
# records. The second pass picks up what the first wrote; when nothing
# changed it renders nothing. checksite.py fails the build if a reference is
# still unresolved after it.
Step 'render (1 of 2)' { raco pollen render -r . | Out-Null }
Step 'render (2 of 2)' { raco pollen render -r . | Out-Null }

# `render -r` builds only the first target (html) of a poly source, so the
# e-books and PDFs are asked for by name, for each target its template list
# names.
foreach ($src in Get-ChildItem -Filter *.poly.pm) {
    $text = [System.IO.File]::ReadAllText($src.FullName)
    foreach ($t in 'epub', 'pdf') {
        if ($text -match "`"template\.$t`"") {
            Step "render $t $($src.Name)" { raco pollen render -t $t $src.Name | Out-Null }
        }
    }
}

# The feed carries each post's full text and the sitemap each page's date, but
# Pollen keys their cache on their own source, not on the posts they read: they
# are rebuilt every time, so an edited post cannot leave a stale feed.
Step 'feed, sitemap and bibtex' { raco pollen render -f feed.xml sitemap.xml works.bib | Out-Null }
Step 'publish' { raco pollen publish . $publish | Select-Object -Last 1 }
Step 'stamp assets' { python tools\stampassets.py $publish }

# Anything that should never reach the live site.
$stray = Get-ChildItem $publish -Recurse -File |
    Where-Object { $_.Extension -in '.pm', '.pp', '.p', '.rkt', '.rktd', '.csl', '.ltx', '.py', '.ps1', '.sh', '.md' }
if ($stray) { "FAILED: source files in the publish folder:"; $stray.FullName; exit 1 }

Step 'check site' { python tools\checksite.py $publish $site }
Step 'check bibtex' { python tools\checkbib.py $publish }
"done: $publish"
