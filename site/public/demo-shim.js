// Shared by the Neno page and by the demo copies. Reads config.js.
// Every demo runs in the browser (the real Neno program runs inside this page, see /neno/run/neno-run.js and /neno/sw.js) unless the demo page was
// opened with ?run=server (the "Play with server" button). Then, and only then, the demo server is asked (waits up to 70 s, shows a note); any error
// or timeout falls back to the browser. Nothing is requested from any server on load otherwise.
// window.nenoResolve(app) -> Promise of 'server' | 'browser' | 'offline'; window.NENO_API[app] then holds the address to use.
(function () {
  var hosts = window.NENO_HOSTS || {}, apps = window.NENO_APPS || {};
  var fellBack = window.NENO_FELLBACK = window.NENO_FELLBACK || {};
  var cfg = window.NENO_API = window.NENO_API || {};
  var mode = window.NENO_MODE = window.NENO_MODE || {};
  var BROWSER_PATH = '/neno/_run/';
  function clean(b) { return String(b || '').replace(/\/+$/, ''); }
  function placeholder(b) { return !b || /BACKUP_HOST/.test(b); }

  // Resolves true when the server answers at all within 3 seconds, false otherwise.
  // Asks for <base>/health. 'no-cors' lets us tell "server reachable" from "nothing there" without CORS headers.
  window.nenoProbe = function (base) {
    base = clean(base);
    if (!base) return Promise.resolve(false);
    var ctl = new AbortController();
    var t = setTimeout(function () { ctl.abort(); }, 3000);
    return fetch(base + '/health', { mode: 'no-cors', cache: 'no-store', signal: ctl.signal })
      .then(function () { clearTimeout(t); return true; })
      .catch(function () { clearTimeout(t); return false; });
  };

  // The server scales to zero: the first request after a quiet time takes about 45 seconds. Wait up to 70 seconds, and say so on the page.
  function wakeServer(base) {
    var ctl = new AbortController();
    var t = setTimeout(function () { ctl.abort(); }, 70000);
    var showNote = function () {
      if (document.getElementById('neno-waking')) return;
      var d = document.createElement('div');
      d.id = 'neno-waking'; d.setAttribute('role', 'status');
      d.style.cssText = 'position:fixed;left:12px;bottom:12px;z-index:99999;max-width:calc(100vw - 24px);padding:.45rem .8rem;border-radius:999px;background:#15130F;color:#F6F1E7;font:600 12px/1.4 system-ui,sans-serif;box-shadow:0 2px 10px rgba(0,0,0,.3)';
      d.textContent = 'Starting the server\u2026 this can take up to a minute. It runs in your browser if it does not answer.';
      document.body.appendChild(d);
    };
    if (document.body) showNote(); else document.addEventListener('DOMContentLoaded', showNote);
    var hide = function () { var d = document.getElementById('neno-waking'); if (d) d.remove(); document.removeEventListener('DOMContentLoaded', showNote); };
    return fetch(base + '/health', { mode: 'no-cors', cache: 'no-store', signal: ctl.signal })
      .then(function () { clearTimeout(t); hide(); return true; })
      .catch(function () { clearTimeout(t); hide(); return false; });
  }
  // For the switch on the Neno page: one request to the server, with the waking note. Resolves true when it answered.
  window.nenoWakeServer = function () { return hosts.server ? wakeServer(clean(hosts.server)) : Promise.resolve(false); };
  function browserOk() { return typeof BigInt === 'function' && typeof Uint32Array === 'function' && typeof fetch === 'function'; }
  function use(app, m, base) { mode[app] = m; cfg[app] = base; return m; }
  var resolved = {};
  var me0 = document.currentScript, page0 = me0 && me0.getAttribute('data-app');
  var wantServer = /[?&]run=server(&|$)/.test(location.search);
  window.nenoResolve = function (app) {
    if (resolved[app]) return resolved[app];
    var viaBrowser = function () { return browserOk() ? use(app, 'browser', BROWSER_PATH + app) : use(app, 'offline', ''); };
    var viaServer = function () {
      var path = apps[app];
      if (!hosts.server || path === undefined) { fellBack[app] = true; return viaBrowser(); }
      var base = clean(hosts.server) + path;
      return wakeServer(base).then(function (ok) { if (ok) return use(app, 'server', base); fellBack[app] = true; return viaBrowser(); });
    };
    // Only the demo page opened with ?run=server contacts the server. The Neno page and every other page stay in the browser.
    resolved[app] = Promise.resolve(wantServer && page0 === app ? viaServer() : viaBrowser());
    return resolved[app];
  };
  // all demos of the page that lists them
  window.nenoHostReady = Promise.resolve('none');
  var me = document.currentScript;
  var app = me && me.getAttribute('data-app');
  window.nenoHostReady = app ? window.nenoResolve(app) : Promise.resolve('none');
  if (!app) return;

  // ---- the program inside the page --------------------------------------------------------------------------------------------------------
  // Transport 1: the service worker answers /neno/_run/<app>/... . Transport 2 (no service worker, a private window): the page runs the program itself.
  var transport = null;
  function loadScript(src) {
    return new Promise(function (ok, bad) { var s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = bad; document.head.appendChild(s); });
  }
  function transportReady() {
    if (transport) return transport;
    transport = new Promise(function (resolve) {
      var sw = navigator.serviceWorker;
      if (!sw || !window.isSecureContext) return resolve('page');
      var done = false;
      function finish(v) { if (!done) { done = true; resolve(v); } }
      setTimeout(function () { finish(sw.controller ? 'sw' : 'page'); }, 4000);
      sw.register('/neno/sw.js', { scope: '/neno/' }).then(function () { return sw.ready; }).then(function () {
        if (sw.controller) return finish('sw');
        sw.addEventListener('controllerchange', function () { finish('sw'); });
        setTimeout(function () { finish(sw.controller ? 'sw' : 'page'); }, 1500);
      }).catch(function () { finish('page'); });
    }).then(function (t) {
      if (t === 'sw') return t;
      return loadScript('/neno/run/neno-run.js').then(function () { return loadScript('/neno/run/neno-host.js'); }).then(function () { return 'page'; });
    });
    return transport;
  }
  var PROGRAMS = { split: '/neno/run/split.elf', poll: '/neno/run/poll.elf', chess: '/neno/run/chess.elf', shortener: '/neno/run/snip.elf', todo: '/neno/run/daily.elf', petstore: '/neno/run/paws.elf', guestbook: '/neno/run/guestbook.elf', notes: '/neno/run/jot.elf' };
  function viaPage(path, init) {
    init = init || {};
    var headers = [], h = new Headers(init.headers || {});
    h.forEach(function (v, k) { headers.push([k, v]); });
    var body = init.body == null ? null : (typeof init.body === 'string' ? new TextEncoder().encode(init.body) : init.body);
    return NenoHost.serve(app, PROGRAMS[app], (init.method || 'GET').toUpperCase(), path, headers, body).then(function (res) {
      var hh = new Headers();
      res.headers.forEach(function (kv) { var k = kv[0].toLowerCase(); if (k !== 'connection' && k !== 'content-length') hh.append(kv[0], kv[1]); });
      hh.set('x-neno-insns', String(res.insns)); hh.set('x-neno-ms', String(res.ms)); hh.set('x-neno-host', 'browser');
      var nobody = res.status === 204 || res.status === 205 || res.status === 304;
      return new Response(nobody ? null : res.body, { status: res.status, statusText: res.statusText, headers: hh });
    });
  }
  var realFetch = window.fetch.bind(window);
  function browserFetch(path, init) {
    return transportReady().then(function (t) {
      var p = t === 'sw' ? realFetch(BROWSER_PATH + app + path, init) : viaPage(path, init);
      return p.then(function (r) { window.NENO_LAST = { insns: +r.headers.get('x-neno-insns') || 0, ms: +r.headers.get('x-neno-ms') || 0, transport: t }; window.dispatchEvent(new Event('neno-served')); return r; });
    });
  }
  window.nenoReset = function () {
    return transportReady().then(function (t) { return t === 'sw' ? realFetch(BROWSER_PATH + app + '/_reset', { method: 'POST' }) : NenoHost.reset(app); });
  };

  // Demo copies call /api/... and /go/... with relative paths; send them to the chosen server.
  window.fetch = function (input, init) {
    if (typeof input === 'string' && (input.indexOf('/api') === 0 || input.indexOf('/go/') === 0)) {
      return window.nenoHostReady.then(function () {
        if (mode[app] === 'browser') return browserFetch(input, init);
        if (mode[app] !== 'server') return realFetch(cfg[app] ? clean(cfg[app]) + input : input, init);
        // The server was chosen but fails: carry on in the browser.
        var toBrowser = function () { use(app, 'browser', BROWSER_PATH + app); fellBack[app] = true; if (document.body) note(); return browserFetch(input, init); };
        return realFetch(clean(cfg[app]) + input, init).then(function (r) { return r.status >= 502 && r.status <= 504 ? toBrowser() : r; }, toBrowser);
      });
    }
    return realFetch(input, init);
  };
  function banner(text) {
    if (document.getElementById('neno-offline')) return;
    var d = document.createElement('div');
    d.id = 'neno-offline';
    d.setAttribute('role', 'status');
    d.style.cssText = 'position:fixed;left:12px;bottom:12px;z-index:99999;max-width:calc(100vw - 24px);padding:.45rem .8rem;border-radius:999px;background:#15130F;color:#F6F1E7;font:600 12px/1.4 system-ui,sans-serif;box-shadow:0 2px 10px rgba(0,0,0,.3)';
    d.innerHTML = text || 'The live demo is offline right now. This page needs its Neno server. <a style="color:#FF5A1F" href="/neno/#demos">Read the walkthrough</a>';
    document.body.appendChild(d);
  }
  // A small note, bottom left, when the server runs in this browser.
  function note() {
    if (document.querySelector('[data-neno-own-notice]') || document.getElementById('neno-here')) return;
    var d = document.createElement('div');
    d.id = 'neno-here';
    d.style.cssText = 'position:fixed;left:12px;bottom:12px;z-index:99998;max-width:calc(100vw - 24px);padding:.45rem .8rem;border-radius:999px;background:#15130F;color:#F6F1E7;font:600 12px/1.4 system-ui,sans-serif;box-shadow:0 2px 10px rgba(0,0,0,.3)';
    d.innerHTML = (fellBack[app] ? 'The server did not answer, so this demo runs in your browser. Data stays on this device. ' : 'This demo\u2019s Neno server runs in your browser. Data stays on this device. ') + '<a href="#" id="neno-reset" style="color:#FF5A1F">Reset</a> \u00b7 <a style="color:#FF5A1F" href="/neno/#demos">How</a>';
    document.body.appendChild(d);
    document.body.style.paddingBottom = 'calc(' + (getComputedStyle(document.body).paddingBottom || '0px') + ' + 3.5rem)';   // keep the last lines of the page clear of the note
    document.getElementById('neno-reset').addEventListener('click', function (e) { e.preventDefault(); window.nenoReset().then(function () { location.reload(); }); });
  }
  // The demo copies build their short links from location.origin when the address is not known yet at start (it is only known once the host
  // has answered). Point those links at the host that really serves /go/<code>: the visible text, the href and the Copy button.
  function fixGoLinks(base) {
    var origin = location.origin, fromText = origin + '/go/', toText = clean(base) + '/go/';
    if (!base || toText.indexOf(fromText) === 0) return;
    function fix(s) { return String(s).split(fromText).join(toText); }
    function scan() {
      var as = document.querySelectorAll('a[href^="/go/"]');
      for (var i = 0; i < as.length; i++) as[i].setAttribute('href', clean(base) + as[i].getAttribute('href'));
      var w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT), n;
      while ((n = w.nextNode())) if (n.nodeValue.indexOf(fromText) >= 0) n.nodeValue = fix(n.nodeValue);
    }
    try {
      var cb = navigator.clipboard;
      if (cb && cb.writeText) { var write = cb.writeText.bind(cb); Object.defineProperty(cb, 'writeText', { configurable: true, value: function (t) { return write(fix(t)); } }); }
    } catch (e) {}
    new MutationObserver(scan).observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ['href'] });
    scan();
  }
  function check() {
    window.nenoHostReady.then(function (m) {
      if (m === 'server' && cfg[app]) fixGoLinks(cfg[app]);
      if (m === 'offline') return banner();
      if (m === 'browser') return note();
    });
  }
  if (document.body) check(); else document.addEventListener('DOMContentLoaded', check);
})();
