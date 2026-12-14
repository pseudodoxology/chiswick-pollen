# Regression test for the tags added on 24 Nov 2026: labelled sections and the
# contents list, @fig, @idx (web and printed index), @xref to a note, a
# section, a figure and into another page, "Referred to in", and the e-book.
# Run from the project root:
#     powershell -File tests\test-features.ps1
#
# Renders tests\test-other.html.pm and tests\test-features.poly.pm (html, pdf,
# epub) from a clean cache and checks the output. The fixtures' records go to
# tests\xref\, never the site's xref\.

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$site = racket tools\config-value.rkt site-url
Remove-Item (Join-Path $root 'tests\compiled') -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $root 'tests\xref') -Recurse -Force -ErrorAction SilentlyContinue

# Twice, so each page can resolve the other's record (as deploy.ps1 does).
# The second pass is forced: the cache watches the site's xref\ folder, not
# tests\xref\, so it would not know the fixtures' records had changed.
raco pollen render tests\test-other.html.pm 2>$null | Out-Null
raco pollen render -t html tests\test-features.poly.pm 2>$null | Out-Null
raco pollen render -f tests\test-other.html.pm 2>$null | Out-Null
raco pollen render -f -t html tests\test-features.poly.pm 2>$null | Out-Null
raco pollen render -t pdf tests\test-features.poly.pm 2>$null | Out-Null
raco pollen render -t epub tests\test-features.poly.pm 2>$null | Out-Null

$html = [System.IO.File]::ReadAllText((Join-Path $root 'tests\test-features.html'))
$other = [System.IO.File]::ReadAllText((Join-Path $root 'tests\test-other.html'))
$pdf = (pdftotext -layout tests\test-features.pdf - 2>$null) -join "`n"

Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead((Join-Path $root 'tests\test-features.epub'))
$entry = $zip.Entries | Where-Object { $_.FullName -like 'EPUB/text/*.xhtml' } | Select-Object -First 1
$reader = New-Object System.IO.StreamReader($entry.Open())
$book = $reader.ReadToEnd(); $reader.Close(); $zip.Dispose()

$failures = @()
function Check($name, $condition) {
    if ($condition) { "  PASS  $name" } else { "  FAIL  $name"; $script:failures += $name }
}

Check 'contents list, three sections' ($html -match '<nav class="contents"' -and ([regex]::Matches($html, 'class="contents-num"')).Count -eq 3)
Check 'section anchors from their text' ($html -match 'id="the-second-part"')
Check 'xref to a section' ($html -match '<a class="xref" href="#the-second-part">section II</a>')
Check 'xref to a note' ($html -match '<a class="xref" href="#note-1">note 1</a>')
Check 'xref to a figure' ($html -match '<a class="xref" href="#fig-1">figure 1</a>')
Check 'xref into another page' ($html -match '<a class="xref" href="test-other.html#note-2">note 2</a>')
Check 'no unresolved xref' ($html -notmatch 'xref-unresolved')
Check 'figure numbered' ($html -match '<span class="fig-num">Figure 1.</span>')
Check 'index anchors' ($html -match '<span class="idx" id="idx-3">she</span>')
# The dash as a code point: PowerShell 5.1 reads this file as ANSI.
Check 'em dash closed up' ($html -match ('edited it' + [char]0x2014 + 'closely'))
Check 'referred to in, both ways' ($html -match 'class="referrers"' -and $other -match 'class="referrers"')
# pdftotext prints the "fi" of "fixture" as one ligature character, which
# reaches PowerShell through the console code page as up to three bytes.
Check 'PDF: running head is the page title' ($pdf -match 'Features .{1,4}xture\s+1')
Check 'PDF: printed index with sub-entry' ($pdf -match 'Index' -and $pdf -match 'Marx, Eleanor, 1' -and $pdf -match 'Capital, 1')
Check 'PDF: figure caption' ($pdf -match 'Figure 1\.')
Check 'e-book: real footnote' ($book -match 'epub:type="footnote"' -and $book -match 'epub:type="noteref"')
Check 'e-book: numbered heads' ($book -match '<h2>II\. The Second Part</h2>')
Check 'e-book: note xref follows to the footnote' ($book -match 'href="#fn1"')
Check 'e-book: link to another page goes to the site' ($book -match [regex]::Escape("$site/test-other.html#note-2"))

if ($failures.Count) { "$($failures.Count) failed"; exit 1 } else { "all passed" }
