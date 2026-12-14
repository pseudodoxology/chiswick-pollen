#lang racket/base

;; The LaTeX preamble lives here, in one place, because both the .ltx target
;; (which you read) and the .pdf target (which you print) need it. Two copies
;; would be two places to change the margins, and one of them would get missed.
;;
;; Typographically this follows *The Diary of Lady Willoughby* (Chiswick Press)
;; as far as print reasonably can: an old-style face with old-style figures,
;; a ruled running head, and small caps for the section numerals. Print keeps
;; its notes at the foot rather than in the margin — the diary's marginal
;; column holds dates, not notes, and long notes crowd a printed margin.

(require racket/string)
(provide latex-preamble latex-postamble wrap-latex)

(define latex-preamble #<<END
\documentclass[11pt]{article}
\usepackage[T1]{fontenc}
\usepackage[utf8]{inputenc}

% Cochineal: a warm old-style face with real small caps and old-style figures,
% the closest free stand-in for the diary's Caslon. If it is unavailable,
% swapping this one line back to \usepackage{lmodern} is the whole fallback.
\usepackage[proportional,oldstyle]{cochineal}
\usepackage[cochineal]{newtxmath}
\usepackage{pifont}

\usepackage[a5paper,margin=0.9in,twoside]{geometry}
\usepackage{microtype}
\usepackage{fancyhdr}
\usepackage{verse}
\usepackage{titlesec}
% Figures (@fig): the caption's "Figure 1." is written by render.rkt from
% pollen.rkt's count, so \caption* — LaTeX's own figure counter is not used.
\usepackage{graphicx}
\usepackage{caption}
% @rubric: the site's light-scheme accent red.
\usepackage{xcolor}
\definecolor{rubric}{HTML}{B0241B}

% Section heads centred and unbolded — the diary sets its headings in roman,
% not in the heavy bold \section gives by default.
\titleformat{\section}[block]{\centering\normalfont\large}{}{0pt}{}
\titlespacing*{\section}{0pt}{2.2\baselineskip}{1\baselineskip}

% No biblatex, and no biber pass. Citation text arrives already formatted by
% the project's single citation processor, so LaTeX is only typesetting it.
% That also means the PDF builds in one pdflatex run rather than four.

\pagestyle{fancy}
\fancyhf{}
\fancyhead[LE,RO]{\small\oldstylenums{\thepage}}
\fancyhead[CE]{\small\itshape From the Essay}
\fancyhead[CO]{\small\itshape @@TITLE@@}
\renewcommand{\headrulewidth}{0.4pt}

% Loaded last, as hyperref asks. Citation URLs are suppressed upstream in
% citeproc.rkt, so this is here for internal links and as a safety net: a URL
% that slipped through would otherwise be an undefined \url and stop the build.
\usepackage[hidelinks]{hyperref}

\frenchspacing
\setlength{\parindent}{1.4em}
\setlength{\parskip}{0pt}
\linespread{1.06}

\begin{document}

END
  )

(define latex-postamble "\n\\end{document}\n")

;; An essay with @idx entries gets a printed index at the back: imakeidx
;; collects the \index{} entries render.rkt writes, and template.pdf.p runs
;; makeindex between two pdflatex passes. The page numbers are LaTeX's — the
;; one thing only the typesetter can know — but the terms and their grouping
;; are pollen.rkt's, the same ones the web Index uses.
;; noautomatic: imakeidx would otherwise try to run makeindex itself through
;; shell escape, which depends on the TeX installation's settings; the
;; template runs it explicitly instead.
(define index-setup "\\usepackage[noautomatic]{imakeidx}\n\\makeindex[title=Index,columns=2]\n")

;; #:title is the page's title for the running head on odd pages, already
;; LaTeX-escaped (the templates pass pollen.rkt's latex-title).
(define (wrap-latex body #:title [title "An Essay"])
  (define indexed? (regexp-match? #rx"\\\\index{" body))
  (define preamble (string-replace latex-preamble "@@TITLE@@" title))
  (string-append
   (if indexed?
       (string-replace preamble "\\begin{document}" (string-append index-setup "\n\\begin{document}"))
       preamble)
   body
   (if indexed? "\n\\printindex\n" "")
   latex-postamble))
