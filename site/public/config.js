// Where the Neno demo server runs. demo-shim.js looks at this, once per page.
//   server: the demo server (one container host, one path per demo). It scales to zero and the first request after idle takes about 45 s.
//           It is only contacted when the visitor clicks "Play with server" (the demo page is then opened with ?run=server). Nothing is asked
//           from it on load. The shim waits up to 70 s, shows a note, and falls back to the browser on any error.
//   browser: the demo's own Neno program (a Linux file in /neno/run/) runs inside the page, through the service worker /neno/sw.js. No server, data stays in the browser.
// Use full addresses without a trailing slash. Nothing else needs editing.
window.NENO_HOSTS = {
  server: 'https://neno-demos.agreeabledesert-b2caaf68.norwayeast.azurecontainerapps.io'
};
// Per demo: the path under the server (Caddy handle_path per demo). /chess, /split and /poll are the Chess, Split and Poll demos.
window.NENO_APPS = { shortener: '/snip', todo: '/daily', petstore: '/paws', guestbook: '/guestbook', notes: '/jot', chess: '/chess', split: '/split', poll: '/poll' };
window.NENO_API = {};
