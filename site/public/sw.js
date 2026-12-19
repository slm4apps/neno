/* Service worker of the Neno demos that run in the browser.
 * It answers /neno/_run/<demo>/... by handing the request to the real Neno program (a Linux file) running in JavaScript, see run/neno-run.js.
 * Everything else is left to the network. Scope: /neno/ (the file has to live in /neno/ on a static host).
 */
importScripts('/neno/run/neno-run.js', '/neno/run/neno-host.js');

var PROGRAMS = { split: '/neno/run/split.elf', poll: '/neno/run/poll.elf', chess: '/neno/run/chess.elf', shortener: '/neno/run/snip.elf', todo: '/neno/run/daily.elf', petstore: '/neno/run/paws.elf', guestbook: '/neno/run/guestbook.elf', notes: '/neno/run/jot.elf' };
var PREFIX = /^\/neno\/_run\/([a-z0-9-]+)(\/.*)?$/;

self.addEventListener('install', function () { self.skipWaiting(); });
self.addEventListener('activate', function (e) { e.waitUntil(self.clients.claim()); });

self.addEventListener('fetch', function (event) {
  var url = new URL(event.request.url), m = PREFIX.exec(url.pathname);
  if (url.origin !== self.location.origin || !m || !PROGRAMS[m[1]]) return;
  event.respondWith(answer(event.request, url, m[1], m[2] || '/'));
});

function answer(request, url, app, path) {
  if (path === '/_reset' && request.method === 'POST') return NenoHost.reset(app).then(function () { return new Response('{"reset":true}', { headers: { 'Content-Type': 'application/json' } }); });
  var hs = [];
  request.headers.forEach(function (v, k) { if (k === 'content-type' || k === 'accept' || k === 'authorization') hs.push([k, v]); });
  return request.arrayBuffer().then(function (buf) {
    return NenoHost.serve(app, PROGRAMS[app], request.method, path + url.search, hs, buf.byteLength ? new Uint8Array(buf) : null);
  }).then(function (res) {
    var h = new Headers();
    res.headers.forEach(function (kv) { var k = kv[0].toLowerCase(); if (k !== 'connection' && k !== 'content-length' && k !== 'transfer-encoding') h.append(kv[0], kv[1]); });
    h.set('x-neno-insns', String(res.insns)); h.set('x-neno-ms', String(res.ms)); h.set('x-neno-host', 'browser');
    var nobody = res.status === 204 || res.status === 205 || res.status === 304;
    return new Response(nobody ? null : res.body, { status: res.status, statusText: res.statusText, headers: h });
  }).catch(function (e) { return Response.error(); });
}
