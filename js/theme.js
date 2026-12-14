// The light/dark toggle on the ordinary pages (template.html.p). A file of
// its own, not an inline <script>, so the content security policy in
// _headers can allow scripts from this site only.
(function () {
  var root = document.documentElement;
  var toggle = document.getElementById('themeToggle');
  var saved = null;
  try { saved = localStorage.getItem('theme'); } catch (e) {}
  if (saved) root.setAttribute('data-theme', saved);

  toggle.addEventListener('click', function () {
    var current = root.getAttribute('data-theme');
    if (!current) {
      current = window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
    }
    var next = current === 'dark' ? 'light' : 'dark';
    root.setAttribute('data-theme', next);
    try { localStorage.setItem('theme', next); } catch (e) {}
  });
})();

// The contact form: note when the page was opened. contact-server.mjs takes a
// message with no time, or one sent within a few seconds of opening the page,
// for a bot's (scripts post the form without running this, or at once), and
// sets it aside unsent. Nothing for a person to do.
(function () {
  var form = document.querySelector('form.contact-form');
  if (!form || !form.elements.opened) return;
  form.elements.opened.value = String(Date.now());
})();
