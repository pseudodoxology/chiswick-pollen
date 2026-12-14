#lang pollen

@; Fixture for tests/test-features.rkt: the page test-features cites into,
@; and which links back, so test-features gets a "Referred to in" entry.

@define-meta[page-title]{Other fixture}
@define-meta[nav-hide]{yes}
@define-meta[date]{2026-11-24}
@define-meta[template]{template-essay.html.p}

First.@note{One.} Second.@note[#:label "fn:other"]{Two, @idx["Marx, Eleanor"]{Eleanor}.}
Back to @link[#:href "test-features.html"]{the features page}.
