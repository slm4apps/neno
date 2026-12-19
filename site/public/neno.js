(function () {
  var reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  // Reveal on scroll. Without IntersectionObserver or with reduced motion everything is shown at once.
  var els = [].slice.call(document.querySelectorAll('.reveal, pre.code'));
  if (!reduce && 'IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (es) {
      es.forEach(function (e) {
        if (!e.isIntersecting) return;
        var el = e.target;
        el.classList.add('in');
        if (el.matches('pre.code')) [].forEach.call(el.querySelectorAll('.ln'), function (l, i) { l.style.transitionDelay = (i * 90) + 'ms'; });
        io.unobserve(el);
      });
    }, { threshold: 0.15 });
    els.forEach(function (el) { io.observe(el); });
  } else {
    document.documentElement.classList.remove('js');
  }

  // The demo cards. Nothing is asked from any server on load. Every card has a "Browser" button (the Neno program runs inside the page).
  // The switch above the list ("Use the server", off by default) sends one request to the demo server when turned on, shows the waking note and waits
  // (up to 70 s). When the server answers, each card gets a second, darker "Server" button. The demo page follows the button through ?run=browser|server.
  var cards = [].slice.call(document.querySelectorAll('[data-app]'));
  var note = document.getElementById('offline-note');
  cards.forEach(function (card) {
    var app = card.getAttribute('data-app');
    [].slice.call(card.querySelectorAll('[data-run]')).forEach(function (btn) {
      btn.href = (btn.getAttribute('data-site') || '/neno/demos/' + app + '/') + '?run=' + btn.getAttribute('data-run');
      btn.removeAttribute('aria-disabled');
    });
  });
  if (note) note.hidden = true;
  var sw = document.getElementById('use-server'), swNote = document.getElementById('server-note');
  function say(t) { if (swNote) swNote.textContent = t; }
  function showServer(on) { [].slice.call(document.querySelectorAll('[data-run="server"]')).forEach(function (b) { b.hidden = !on; }); }
  if (sw) {
    sw.checked = false;
    sw.addEventListener('change', function () {
      if (!sw.checked) { showServer(false); say('Off: every demo runs in your browser and nothing is sent to a server.'); return; }
      sw.disabled = true;
      say('Starting the server\u2026 this can take up to a minute.');
      (window.nenoWakeServer ? window.nenoWakeServer() : Promise.resolve(false)).then(function (ok) {
        sw.disabled = false;
        if (ok) { showServer(true); say('On: pick Server on a card to use it. Browser still works.'); }
        else { sw.checked = false; showServer(false); say('The server did not answer, so the demos keep running in your browser.'); }
      });
    });
  }
})();

// Theme toggle: one icon button. It shows the other theme's icon and switches between Night and Day; the choice is kept in this browser.
(function () {
  var root = document.documentElement, btn = document.querySelector('[data-theme-toggle]');
  if (!btn) return;
  var mq = window.matchMedia ? window.matchMedia('(prefers-color-scheme: light)') : null;
  function current() { return root.dataset.theme || (mq && mq.matches ? 'light' : 'dark'); }
  function show() {
    var dark = current() === 'dark';
    btn.setAttribute('aria-pressed', dark ? 'true' : 'false');
    btn.setAttribute('aria-label', dark ? 'Night theme, switch to Day' : 'Day theme, switch to Night');
    btn.title = dark ? 'Switch to Day' : 'Switch to Night';
  }
  btn.addEventListener('click', function () {
    var t = current() === 'dark' ? 'light' : 'dark';
    root.dataset.theme = t;
    try { localStorage.setItem('neno-theme', t); } catch (e) {}
    show();
  });
  if (mq && mq.addEventListener) mq.addEventListener('change', show);
  show();
})();
