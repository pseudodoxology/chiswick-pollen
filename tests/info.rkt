#lang info

;; `raco test tests` runs the test modules, not the fixture pages they render.
(define test-omit-paths (list #rx"[.]pm$"))
