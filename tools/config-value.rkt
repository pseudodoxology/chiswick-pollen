#lang racket/base
;; racket tools/config-value.rkt NAME — print one setting, so the build script
;; reads the site's settings from config.rkt instead of keeping its own copy.
;;   publish-directory   where the site is published (config.rkt's
;;                       publish-folder, made complete; POLLEN_PUBLISH wins)
;;   site-url            the site's address
(require racket/runtime-path)
(define-runtime-path pollen-rkt "../pollen.rkt")
(define name (vector-ref (current-command-line-arguments) 0))
(define value
  (case name
    [("publish-directory") (dynamic-require `(submod ,pollen-rkt setup) 'publish-directory)]
    [("site-url") (dynamic-require (build-path pollen-rkt 'up "config.rkt") 'site-url)]
    [else (error 'config-value "unknown setting ~a" name)]))
(display value)
