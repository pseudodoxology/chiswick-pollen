# Regression test for the @bibnote tag. Run from the project root:
#     powershell -File tests\test-bibnote.ps1
#
# Renders tests\test-bibnote.poly.pm with the note printing and suppressed, and
# checks the three behaviours the tag exists to provide.

# Not 'Stop': raco writes progress to stderr, which PowerShell 5.1 turns into
# ErrorRecords even on a clean exit, and 'Stop' would abort on the first render.
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$src = Join-Path $root 'tests\test-bibnote.poly.pm'
$out = Join-Path $root 'tests\test-bibnote.html'
$cache = Join-Path $root 'tests\compiled'
$original = [System.IO.File]::ReadAllText($src)
$utf8 = New-Object System.Text.UTF8Encoding $false
$cmd = '@'   # the project's command character (pollen.rkt setup)

function Render {
    Remove-Item $cache -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $out -Force -ErrorAction SilentlyContinue
    raco pollen render -t html tests\test-bibnote.poly.pm | Out-Null
    if (-not (Test-Path $out)) { throw "render produced no output" }
    [System.IO.File]::ReadAllText($out)
}

$failures = @()
function Check($name, $condition) {
    if ($condition) { "  PASS  $name" }
    else { $script:failures += $name; "  FAIL  $name" }
}

try {
    "with the note printing:"
    $h = Render
    $notePos = $h.IndexOf('class="bibnote"')
    $entryPos = $h.IndexOf('class="bib-entry"')
    $bodyPos = $h.IndexOf('The body cites Grafton first')

    Check "note is rendered"                    ($notePos -ge 0)
    Check "note comes after the body"           ($notePos -gt $bodyPos)
    Check "note comes before the entries"       ($notePos -lt $entryPos)
    Check "both works are in the bibliography"  (([regex]::Matches($h, 'class="bib-entry"')).Count -eq 2)
    Check "body's first reference is full"      ([regex]::IsMatch($h, 'See Anthony Grafton, <em>Defenders of the Text'))
    Check "note's reference is a short form"    ([regex]::IsMatch($h, '(?s)class="bibnote".{0,400}?Grafton, <em>Defenders of the Text</em>'))
    Check "note's reference is NOT full"        (-not [regex]::IsMatch($h, '(?s)class="bibnote".{0,400}?Anthony Grafton'))

    ""
    "with #:print #f:"
    $off = $original.Replace("$cmd" + "bibnote{", "$cmd" + "bibnote[#:print #f]{")
    [System.IO.File]::WriteAllText($src, $off, $utf8)
    $h = Render

    Check "note is not rendered"                (-not $h.Contains('class="bibnote"'))
    Check "its unique work leaves the bib"      (-not $h.Contains('From Memory to Written Record'))
    Check "only the body's work remains"        (([regex]::Matches($h, 'class="bib-entry"')).Count -eq 1)
    Check "body's reference is still full"      ([regex]::IsMatch($h, 'See Anthony Grafton, <em>Defenders of the Text'))
}
finally {
    [System.IO.File]::WriteAllText($src, $original, $utf8)
    Remove-Item $out -Force -ErrorAction SilentlyContinue
    Remove-Item $cache -Recurse -Force -ErrorAction SilentlyContinue
}

""
if ($failures.Count -eq 0) { "all checks passed" }
else { "FAILED: " + ($failures -join '; '); exit 1 }
