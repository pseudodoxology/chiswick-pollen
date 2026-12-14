#lang pollen

@; Fixture for tools/test-bibnote.ps1. Not part of the site — pollen.rkt's
@; omitted-path? skips anything beginning "test-".
@;
@; It exercises the three things @bibnote has to get right:
@;   1. the note prints before the bibliography entries, not where it is written
@;   2. its citations sort to the END of the citation order, so the body keeps
@;      the full first reference and the note gets the short form
@;   3. #:print #f drops the note AND its citations, so a work cited only there
@;      leaves the bibliography entirely

@define-meta[page-title]{Bibnote fixture}
@define-meta[nav-hide]{yes}

@page-title{Bibnote fixture}

@bibnote{
@i{A note on sources.} This note cites @cite["Grafton1994-cb"], which the body
also cites, and @cite["Clanchy1979-gy"], which the body does not.
}

The body cites Grafton first.@note{See @cite["Grafton1994-cb" #:terminal "."]}

And cites him again.@note{See @cite["Grafton1994-cb" #:terminal "."]}
