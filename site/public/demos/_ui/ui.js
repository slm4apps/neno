/* Shared by the Neno demos Chess, Poll, Split and Jot: theme (same key as Snip, Daily and Paws) and the page background. */
(function () {
  var root = document.documentElement, KEY = 'neno-theme';
  function pref() {
    try { var s = localStorage.getItem(KEY); if (s === 'dark' || s === 'light') return s; } catch (e) {}
    return window.matchMedia && matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
  }
  function apply(t) {
    root.setAttribute('data-theme', t);
    var btns = document.querySelectorAll('[data-ui-theme]');
    for (var i = 0; i < btns.length; i++) btns[i].setAttribute('aria-label', 'Switch to ' + (t === 'dark' ? 'light' : 'dark') + ' theme');
    var m = document.querySelector('meta[name="color-scheme"]'); if (m) m.content = t;
  }
  apply(pref());
  var ICON = '<svg class="sun" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>' +
    '<svg class="moon" viewBox="0 0 24 24" aria-hidden="true"><path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z"/></svg>';
  document.addEventListener('DOMContentLoaded', function () {
    var bg = document.createElement('div');
    bg.className = 'ui-bg'; bg.setAttribute('aria-hidden', 'true'); bg.innerHTML = '<i></i><i></i><i></i><b></b>';
    document.body.insertBefore(bg, document.body.firstChild);
    var btns = document.querySelectorAll('[data-ui-theme]');
    for (var i = 0; i < btns.length; i++) {
      btns[i].innerHTML = ICON; btns[i].type = 'button';
      btns[i].addEventListener('click', function () {
        var t = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
        try { localStorage.setItem(KEY, t); } catch (e) {}
        apply(t);
      });
    }
    apply(root.getAttribute('data-theme'));
  });
})();
