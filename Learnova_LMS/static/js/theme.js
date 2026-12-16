/* Learnova appearance controller.
   The very first paint is handled by the inline snippet in base.html (it sets
   data-theme before CSS loads, so there is never a flash of the wrong theme).
   This file wires up the switch, persistence, cross-tab sync and the
   circular-reveal transition. */
(function () {
  'use strict';
  var KEY = 'learnova-theme';
  var root = document.documentElement;
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)');
  var dark = window.matchMedia('(prefers-color-scheme: dark)');
  var COLORS = { light: '#f5f5f7', dark: '#0b0c0d' };

  function stored() {
    try { var v = localStorage.getItem(KEY); return v === 'light' || v === 'dark' ? v : null; } catch (e) { return null; }
  }
  function current() { return root.getAttribute('data-theme') === 'dark' ? 'dark' : 'light'; }

  function paint(theme) {
    root.setAttribute('data-theme', theme);
    document.querySelectorAll('[data-theme-toggle]').forEach(function (btn) {
      btn.setAttribute('aria-checked', theme === 'dark' ? 'true' : 'false');
      btn.setAttribute('title', theme === 'dark' ? 'Switch to light mode' : 'Switch to dark mode');
    });
    var meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute('content', COLORS[theme]);
    document.dispatchEvent(new CustomEvent('learnova:theme', { detail: { theme: theme } }));
  }

  function setTheme(theme, origin) {
    if (theme === current()) return;
    try { localStorage.setItem(KEY, theme); } catch (e) { /* private mode: still works for this page */ }

    if (reduce.matches) { paint(theme); return; }

    if (document.startViewTransition && origin) {
      var x = origin.x, y = origin.y;
      var radius = Math.hypot(Math.max(x, innerWidth - x), Math.max(y, innerHeight - y));
      root.classList.add('theme-vt');
      var vt = document.startViewTransition(function () { paint(theme); });
      vt.ready.then(function () {
        root.animate(
          { clipPath: ['circle(0px at ' + x + 'px ' + y + 'px)', 'circle(' + radius + 'px at ' + x + 'px ' + y + 'px)'] },
          { duration: 700, easing: 'cubic-bezier(.22,1,.36,1)', pseudoElement: '::view-transition-new(root)' }
        );
      }).catch(function () {});
      vt.finished.finally(function () { root.classList.remove('theme-vt'); });
      return;
    }

    root.classList.add('theme-fade');
    paint(theme);
    window.setTimeout(function () { root.classList.remove('theme-fade'); }, 450);
  }

  document.addEventListener('click', function (event) {
    var btn = event.target.closest('[data-theme-toggle]');
    if (!btn) return;
    var rect = btn.getBoundingClientRect();
    setTheme(current() === 'dark' ? 'light' : 'dark', { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 });
  });

  // Same account, another tab: follow the choice.
  window.addEventListener('storage', function (event) {
    if (event.key === KEY && (event.newValue === 'light' || event.newValue === 'dark')) paint(event.newValue);
  });

  // Until the person makes a choice, follow the operating system.
  var follow = function (event) { if (!stored()) paint(event.matches ? 'dark' : 'light'); };
  if (dark.addEventListener) dark.addEventListener('change', follow); else if (dark.addListener) dark.addListener(follow);

  // Browser back/forward cache can restore a page rendered with an older choice.
  window.addEventListener('pageshow', function (event) {
    if (event.persisted) { var t = stored() || (dark.matches ? 'dark' : 'light'); if (t !== current()) paint(t); }
  });

  paint(current());
  window.LearnovaTheme = { get: current, set: function (t) { setTheme(t, null); } };
})();
