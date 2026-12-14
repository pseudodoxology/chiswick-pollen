// The essay reader (template-essay.html.p): note modes, the two-pane sync,
// the notes search, tooltips, the theme toggle and the running head. A file
// of its own, not an inline <script>, so the content security policy in
// _headers can allow scripts from this site only. The one value it needs
// from the page, the title for the running head, is in #folioSection's
// data-fallback attribute.
(function () {
  var root = document.documentElement;
  var endnotes = document.getElementById('endnotes');
  var buttons = [].slice.call(document.querySelectorAll('.controls button[data-mode]'));
  var toggles = [].slice.call(document.querySelectorAll('.note-toggle'));
  var bodies = [].slice.call(document.querySelectorAll('.note-body'));

  /* ---- note placement ------------------------------------------------
     Note bodies are authored inline, at the reference. Foot-of-page mode
     MOVES them into the endnote list rather than copying them, so the
     page never holds two copies of a note that could fall out of step. */

  var mainPane = document.getElementById('mainPane');
  var notesPane = document.getElementById('notesPane');
  var notesInner = document.getElementById('notesInner');
  var searchBox = document.getElementById('notesSearch');
  var countEl = document.getElementById('notesCount');
  var marks = [].slice.call(document.querySelectorAll('.noteref'));
  var ordered = bodies.slice().sort(function (a, b) { return +a.dataset.note - +b.dataset.note; });

  function place(mode) {
    ordered.forEach(function (body) {
      var home = document.querySelector('.noteref[data-for="' + body.dataset.note + '"]');
      if (mode === 'footnote') {
        if (body.parentNode !== endnotes) {
          var li = document.createElement('li');
          li.appendChild(body);
          endnotes.appendChild(li);
        }
      } else if (mode === 'pane') {
        if (body.parentNode !== notesInner) notesInner.appendChild(body);
      } else if (home && body.parentNode !== home) {
        home.appendChild(body);
      }
    });
    endnotes.hidden = (mode !== 'footnote');
  }

  function setMode(mode, remember) {
    closeAllTips();
    clearFilter();
    root.setAttribute('data-notes', mode);
    buttons.forEach(function (x) { x.classList.toggle('on', x.dataset.mode === mode); });
    place(mode);
    setupSync();
    if (heads) remeasureHeads();
    if (remember) { try { localStorage.setItem('note-mode', mode); } catch (e) {} }
  }

  var viewMenu = document.getElementById('viewMenu');

  buttons.forEach(function (b) {
    b.addEventListener('click', function () {
      setMode(b.dataset.mode, true);
      // Choosing a mode is a decision, so the menu closes on it. The theme
      // toggle is deliberately not in this list: it is a switch you may want to
      // flip twice to compare, and it leaves the menu open.
      if (viewMenu) viewMenu.open = false;
    });
  });

  // <details> opens and closes itself but has no notion of dismissal, so
  // Escape and a click outside are wired up here. Without them the panel sits
  // open over the text until the summary is clicked again.
  if (viewMenu) {
    document.addEventListener('click', function (e) {
      if (viewMenu.open && !viewMenu.contains(e.target)) viewMenu.open = false;
    });
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && viewMenu.open) {
        viewMenu.open = false;
        var s = viewMenu.querySelector('summary');
        if (s) s.focus();
      }
    });
  }

  // The mode is restored at the very bottom of this function, once the filter
  // and sync state setMode touches actually exists.

  /* ---- the two-pane reader -------------------------------------------
     Each pane keeps its own scrollbar. They are kept in step by mapping one
     pane's scroll position through the pair of coordinate lists MT (where each
     mark sits in the essay) and NT (where its note sits in the pane): the same
     piecewise-linear map the earlier reader used. Scrolling either pane drives
     the other, with a short deaf period after each programmatic scroll so the
     two do not chase each other. */

  var MT = [], NT = [], syncOn = false, deafMain = 0, deafNotes = 0, raf = 0, filtering = false;

  function offsetIn(el, box) {
    return el.getBoundingClientRect().top - box.getBoundingClientRect().top + box.scrollTop;
  }

  function measure() {
    MT = [0];
    NT = [0];
    for (var i = 0; i < marks.length; i++) {
      MT.push(offsetIn(marks[i], mainPane));
      NT.push(offsetIn(ordered[i], notesPane));
    }
    MT.push(mainPane.scrollHeight);
    NT.push(notesPane.scrollHeight);
  }

  function mapVal(x, from, to) {
    if (x <= from[0]) return to[0];
    for (var i = 0; i < from.length - 1; i++) {
      if (x <= from[i + 1]) {
        var span = from[i + 1] - from[i];
        var t = span > 0 ? (x - from[i]) / span : 0;
        return to[i] + t * (to[i + 1] - to[i]);
      }
    }
    return to[to.length - 1];
  }

  function clamp(v, max) { return v < 0 ? 0 : (v > max ? max : v); }
  function focusLine(box) { return box.clientHeight * 0.32; }

  // Only when the note being read changes: toggling every note's class on every
  // frame restyled the whole notes column while scrolling.
  var activeNow = -1;
  function setActive(best) {
    if (best === activeNow) return;
    activeNow = best;
    for (var j = 0; j < ordered.length; j++) {
      ordered[j].classList.toggle('active', j === best);
      marks[j].classList.toggle('active', j === best);
    }
  }

  function highlight() {
    var f = mainPane.scrollTop + focusLine(mainPane);
    var best = 0, bestDist = Infinity;
    for (var i = 0; i < marks.length; i++) {
      var d = Math.abs(MT[i + 1] - f);
      if (d < bestDist) { bestDist = d; best = i; }
    }
    setActive(best);
  }

  function syncFromMain() {
    var f = focusLine(mainPane);
    var y = mapVal(mainPane.scrollTop + f, MT, NT) - f;
    deafNotes = Date.now() + 160;
    notesPane.scrollTop = clamp(y, notesPane.scrollHeight - notesPane.clientHeight);
    highlight();
  }

  function syncFromNotes() {
    var f = focusLine(notesPane);
    var y = mapVal(notesPane.scrollTop + f, NT, MT) - f;
    deafMain = Date.now() + 160;
    mainPane.scrollTop = clamp(y, mainPane.scrollHeight - mainPane.clientHeight);
    highlight();
  }

  function onMainScroll() {
    if (!syncOn || filtering || Date.now() < deafMain) return;
    if (raf) cancelAnimationFrame(raf);
    raf = requestAnimationFrame(syncFromMain);
  }

  function onNotesScroll() {
    if (!syncOn || filtering || Date.now() < deafNotes) return;
    if (raf) cancelAnimationFrame(raf);
    raf = requestAnimationFrame(syncFromNotes);
  }

  // Whether the panes are live is asked of the layout, not of a breakpoint
  // copied out of the stylesheet. A second copy of that number is a second
  // decision, and the two drift the moment either is tuned.
  function paneScrolls() {
    return getComputedStyle(mainPane).overflowY === 'auto';
  }

  function setupSync() {
    syncOn = root.getAttribute('data-notes') === 'pane' && paneScrolls();
    if (!syncOn) return;
    // Wait for layout to settle after the bodies have been moved, then bring
    // the notes to wherever the essay already is. Without this the panes open
    // mismatched — the essay where it was left, the notes at the top — and only
    // converge once something is scrolled.
    requestAnimationFrame(function () {
      measure();
      syncFromMain();
    });
  }

  mainPane.addEventListener('scroll', onMainScroll, { passive: true });
  notesPane.addEventListener('scroll', onNotesScroll, { passive: true });
  window.addEventListener('resize', function () { setupSync(); });

  /* MT and NT are a photograph of the layout, and the layout goes on changing
     after the first one is taken — the Caslon webfonts are loaded with
     display=swap, so every line reflows once they arrive. A map measured
     against the fallback face is wrong by more and more the further down the
     essay you go, which is felt as a jump landing near the right note instead
     of on it. Re-measure whenever the type or the content actually moves. */
  if (document.fonts && document.fonts.ready) {
    document.fonts.ready.then(function () { setupSync(); });
  }

  // A ResizeObserver over the two columns was considered here and left out on
  // purpose. measure() reads 160 bounding rects, every one forcing layout on a
  // fifty-thousand-pixel document, so it is not something to re-run on every
  // content change — and there is nothing to catch. The essay is pure text:
  // no images, iframes, video or SVG, nothing that arrives later and resizes.
  // The webfont swap is the only reflow the page has, and fonts.ready above
  // covers it; the notes filter, the other thing that moves notes about,
  // already stops sync while it is on. Add an observer here only if content
  // that sizes itself after load is ever introduced.

  function maxScroll(box) { return box.scrollHeight - box.clientHeight; }

  function deafFor(ms) {
    var t = Date.now() + ms;
    deafMain = t;
    deafNotes = t;
  }

  /* Jumping to a note is not a scroll that the other pane happens to overhear.
     It is one decision about where BOTH panes belong, so it moves both itself.
     The earlier version scrolled the essay and left the sync listener to carry
     the notes along, which does not work: a programmatic scroll fires no scroll
     event here, measured at zero against one for the same movement by wheel. So
     the notes pane never heard about the jump and the two came apart at exactly
     the moment the reader had asked to be shown something. */
  function jumpToPair(i) {
    if (!syncOn || i < 0 || i >= marks.length) return false;
    // setupSync measures inside requestAnimationFrame, which has not necessarily
    // run yet — a click before the first frame, or in a tab the browser is not
    // painting, would otherwise read an empty MT, compute NaN, and scroll
    // nowhere without saying so. measure() is only reads, so it is safe here.
    if (MT.length < marks.length + 2) measure();
    var mTarget = clamp(MT[i + 1] - focusLine(mainPane), maxScroll(mainPane));
    var nTarget = clamp(NT[i + 1] - focusLine(notesPane), maxScroll(notesPane));
    // A long jump is scrolled outright. Smooth-scrolling thirty thousand pixels
    // takes several seconds, during which nothing appears to be happening.
    var far = Math.abs(mTarget - mainPane.scrollTop) > mainPane.clientHeight * 3;
    var how = far ? 'auto' : 'smooth';
    deafFor(far ? 120 : 900);
    mainPane.scrollTo({ top: mTarget, behavior: how });
    notesPane.scrollTo({ top: nTarget, behavior: how });
    setActive(i);
    return true;
  }

  // Going deaf keeps the two panes from chasing each other; it is not meant to
  // ignore the reader. Real input on a pane ends that pane's deaf period at once.
  ['wheel', 'touchstart', 'keydown'].forEach(function (ev) {
    mainPane.addEventListener(ev, function () { deafMain = 0; }, { passive: true });
    notesPane.addEventListener(ev, function () { deafNotes = 0; }, { passive: true });
  });

  /* ---- the notes filter ----------------------------------------------- */

  var originals = ordered.map(function (b) { return b.querySelector('.note-text').innerHTML; });
  var filterTimer = 0;

  function wrapMatches(node, query) {
    var lower = query.toLowerCase();
    var walker = document.createTreeWalker(node, NodeFilter.SHOW_TEXT, null);
    var texts = [];
    while (walker.nextNode()) texts.push(walker.currentNode);
    texts.forEach(function (textNode) {
      var text = textNode.nodeValue;
      var hay = text.toLowerCase();
      var at = hay.indexOf(lower);
      if (at < 0) return;
      var frag = document.createDocumentFragment();
      var pos = 0;
      while (at >= 0) {
        if (at > pos) frag.appendChild(document.createTextNode(text.slice(pos, at)));
        var m = document.createElement('mark');
        m.textContent = text.slice(at, at + query.length);
        frag.appendChild(m);
        pos = at + query.length;
        at = hay.indexOf(lower, pos);
      }
      if (pos < text.length) frag.appendChild(document.createTextNode(text.slice(pos)));
      textNode.parentNode.replaceChild(frag, textNode);
    });
  }

  function runFilter() {
    var q = searchBox.value.trim();
    var lower = q.toLowerCase();
    var shown = 0;
    ordered.forEach(function (body, i) {
      var text = body.querySelector('.note-text');
      text.innerHTML = originals[i];
      var hit = (q === '') || text.textContent.toLowerCase().indexOf(lower) >= 0;
      body.classList.toggle('filtered-out', !hit);
      if (hit) {
        shown++;
        if (q) wrapMatches(text, q);
      }
    });
    // Hiding notes invalidates the coordinate map, so the panes stop tracking
    // while a filter is on rather than scrolling to positions that moved.
    filtering = q !== '';
    countEl.textContent = q ? (shown + ' / ' + ordered.length) : '';
    notesInner.classList.toggle('filtering', filtering);
    notesInner.classList.toggle('no-results', q !== '' && shown === 0);
    if (filtering) notesPane.scrollTop = 0;
    else if (syncOn) { measure(); highlight(); }
  }

  function clearFilter() {
    if (!searchBox) return;
    searchBox.value = '';
    ordered.forEach(function (body, i) {
      body.classList.remove('filtered-out');
      body.querySelector('.note-text').innerHTML = originals[i];
    });
    filtering = false;
    countEl.textContent = '';
    notesInner.classList.remove('filtering');
    notesInner.classList.remove('no-results');
  }

  searchBox.addEventListener('input', function () {
    clearTimeout(filterTimer);
    filterTimer = setTimeout(runFilter, 90);
  });
  searchBox.addEventListener('search', runFilter);
  searchBox.addEventListener('keydown', function (e) {
    if (e.key === 'Escape') { clearFilter(); setSearchOpen(false); }
  });

  /* The search field is folded away by default. Opening or closing it changes
     the header's height, which moves every note in the pane, so the coordinate
     map is re-measured afterwards. */
  var searchToggle = document.getElementById('notesSearchToggle');

  function setSearchOpen(open) {
    searchBox.hidden = !open;
    searchToggle.setAttribute('aria-expanded', open ? 'true' : 'false');
    searchToggle.classList.toggle('on', open);
    if (open) searchBox.focus();
    else {
      if (searchBox.value) clearFilter();
      searchToggle.focus();
      if (syncOn) { measure(); highlight(); }
    }
    if (open && syncOn && !filtering) { measure(); highlight(); }
  }

  searchToggle.addEventListener('click', function () { setSearchOpen(searchBox.hidden); });

  /* ---- tooltips -------------------------------------------------------
     The card is shown by CSS off the toggle, so it still opens with
     scripting off. What the script adds: only one open at a time, Escape
     and click-away to dismiss, and pulling the card back inside the frame
     instead of letting it run off the edge of the page. */

  // Unchecking is unconditional: a note left open in "in the text" mode would
  // otherwise reappear as an unpositioned card the moment tooltips are chosen.
  function closeAllTips(keep) {
    toggles.forEach(function (t) { if (t !== keep) t.checked = false; });
    bodies.forEach(function (b) {
      if (!keep || b !== keep.parentNode.querySelector('.note-body')) {
        b.style.left = '';
        b.style.top = '';
        b.style.bottom = '';
      }
    });
  }

  function positionTip(body) {
    var leaf = document.querySelector('.leaf').getBoundingClientRect();
    body.style.left = '0px';
    body.style.top = '';
    body.style.bottom = '';

    var box = body.getBoundingClientRect();
    var shift = 0;
    if (box.right > leaf.right - 10) shift = (leaf.right - 10) - box.right;
    if (box.left + shift < leaf.left + 10) shift = (leaf.left + 10) - box.left;
    body.style.left = Math.round(shift) + 'px';

    // Flip above the line if the card would hang below the viewport and
    // there is actually room for it up there.
    var after = body.getBoundingClientRect();
    var markTop = body.closest('.noteref').getBoundingClientRect().top;
    if (after.bottom > window.innerHeight - 10 && after.height + 10 < markTop) {
      body.style.top = 'auto';
      body.style.bottom = '1.4em';
    }
  }

  toggles.forEach(function (t) {
    t.addEventListener('change', function () {
      if (root.getAttribute('data-notes') !== 'tooltip') return;
      if (t.checked) {
        closeAllTips(t);
        positionTip(t.parentNode.querySelector('.note-body'));
      }
    });
  });

  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape') closeAllTips();
  });

  document.addEventListener('click', function (e) {
    if (root.getAttribute('data-notes') !== 'tooltip') return;
    if (!e.target.closest('.noteref')) closeAllTips();
  });

  window.addEventListener('resize', function () { closeAllTips(); });

  /* ---- jumping to an endnote ------------------------------------------
     In endnote mode the mark is the only way to reach the note, so clicking
     the number has to go there. The note bodies only move under script, so
     this mode is scripted anyway. */

  function land(el) {
    el.classList.remove('landed');
    void el.offsetWidth;
    el.classList.add('landed');
    setTimeout(function () { el.classList.remove('landed'); }, 2400);
  }

  /* The mark is an <a href="#note-N">, so with scripting off, or in any case
     not handled here, the browser simply follows it to the note. Every mode
     is handled, though, so none is left where a tap does nothing. */
  document.addEventListener('click', function (e) {
    var mark = e.target.closest('.note-number');
    if (!mark) return;
    var mode = root.getAttribute('data-notes');
    var ref = mark.closest('.noteref');
    var n = +ref.dataset.for;
    var body = document.getElementById('note-' + n);
    if (!body) return;
    e.preventDefault();

    if (mode === 'inline' || mode === 'tooltip') {
      // Open or close the note in place. The change event runs the tooltip
      // code above (one card at a time, kept inside the frame).
      var t = ref.querySelector('.note-toggle');
      t.checked = !t.checked;
      t.dispatchEvent(new Event('change'));
    } else if (mode === 'pane' && syncOn) {
      // Both panes are moved together, to the same line in each.
      jumpToPair(n - 1);
      land(body);
    } else if (mode === 'footnote' || mode === 'pane') {
      // Endnotes, or the pane when it is not a pane: on a narrow screen the
      // notes stack below the essay, so the mark has to take you down to them.
      body.scrollIntoView({ behavior: 'smooth', block: 'center' });
      land(body);
    }
    // 'hidden': the reader has asked not to see notes, so the mark is inert.
  });

  document.addEventListener('click', function (e) {
    var back = e.target.closest('.note-backlink');
    if (!back) return;
    var ref = document.querySelector(back.getAttribute('href'));
    if (!ref) return;
    e.preventDefault();
    if (root.getAttribute('data-notes') === 'pane' && syncOn) {
      jumpToPair(marks.indexOf(ref));
    } else {
      ref.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }
    land(ref);
  });

  /* ---- light & dark ------------------------------------------------- */

  var toggle = document.getElementById('themeToggle');
  var savedTheme = null;
  try { savedTheme = localStorage.getItem('theme'); } catch (e) {}
  if (savedTheme) root.setAttribute('data-theme', savedTheme);

  toggle.addEventListener('click', function () {
    var current = root.getAttribute('data-theme');
    if (!current) {
      current = window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
    }
    var next = current === 'dark' ? 'light' : 'dark';
    root.setAttribute('data-theme', next);
    try { localStorage.setItem('theme', next); } catch (e) {}
  });

  /* ---- the running head ----------------------------------------------
     A scrolling page has no folio, so the outer slot carries the numeral
     of the section being read — the nearest honest equivalent of the
     diary's page number — and the inner slot its title. */

  var heads = [].slice.call(document.querySelectorAll('.section-head'));
  var folioNum = document.getElementById('folioNum');
  var folioSection = document.getElementById('folioSection');

  // In pane mode the essay scrolls inside .main-pane, not the window, so the
  // running head reads whichever of the two is actually the scroller.
  //
  // The heads' positions are measured once and kept (headTops), not read on
  // every scroll event: reading them forced a layout of the whole essay per
  // event, and writing the head's text each time forced another. They are
  // re-measured when the layout can have moved (resize, fonts, note mode).
  var headTops = null, headInPane = false, headRaf = 0, headShown;
  function measureHeads() {
    headInPane = paneScrolls();
    headTops = heads.map(function (h) {
      return headInPane ? offsetIn(h, mainPane) : h.getBoundingClientRect().top + window.scrollY;
    });
  }
  function updateHead() {
    headRaf = 0;
    if (!headTops) measureHeads();
    var y = (headInPane ? mainPane.scrollTop : window.scrollY) + 90;
    var current = null;
    for (var i = 0; i < heads.length && headTops[i] <= y; i++) current = heads[i];
    if (current === headShown) return;
    headShown = current;
    folioNum.textContent = current ? current.querySelector('.num').textContent : '';
    // In margin mode the running head IS this element, so it falls back to the
    // essay's title above the first section rather than leaving the head bare.
    folioSection.textContent = current
      ? current.querySelector('h2').textContent
      : (folioSection.dataset.fallback || '');
  }
  function onHeadScroll() { if (!headRaf) headRaf = requestAnimationFrame(updateHead); }
  function remeasureHeads() { headTops = null; headShown = undefined; onHeadScroll(); }

  window.addEventListener('scroll', onHeadScroll, { passive: true });
  mainPane.addEventListener('scroll', onHeadScroll, { passive: true });
  window.addEventListener('resize', remeasureHeads);
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(remeasureHeads);


  /* ---- start ---------------------------------------------------------- */

  var saved = null;
  try { saved = localStorage.getItem('note-mode'); } catch (e) {}
  if (saved && buttons.some(function (b) { return b.dataset.mode === saved; })) {
    setMode(saved, false);
  } else {
    place('pane');
    setupSync();
  }
  updateHead();
})();
