/* neno-host.js: keeps one running Neno program per demo and answers requests with it (used by /neno/sw.js and, without a service worker, by the page itself).
 * Needs neno-run.js first. The store of the program (its store.log) is kept in IndexedDB, so the data of a demo stays on this device and is read
 * back by the program itself the next time it starts.
 *
 *   NenoHost.serve(app, programUrl, method, path, headers, bodyBytes) -> Promise<{status, statusText, headers, body, insns, ms}>
 *   NenoHost.reset(app)                                               -> Promise (forgets the stored data and the running program)
 *   NenoHost.info(app)                                                -> { running, insns, requests }
 */
(function (root) {
  'use strict';
  var DB = 'neno-run', STORE = 'files', machines = {}, chains = {}, counts = {};
  // Settings of a demo program (see docs/settings.md). Jot: 10,000 password hashing rounds take about 4 billion machine instructions, about 40 seconds
  // in a browser, so the in-browser Jot uses 100 rounds (a real deployment keeps the default).
  var ENV = { notes: { NENO_PBKDF_ITERATIONS: '100' } };

  function openDb() {
    return new Promise(function (resolve, reject) {
      if (!root.indexedDB) return reject(new Error('no IndexedDB'));
      var r = root.indexedDB.open(DB, 1);
      r.onupgradeneeded = function () { r.result.createObjectStore(STORE); };
      r.onsuccess = function () { resolve(r.result); };
      r.onerror = function () { reject(r.error); };
    });
  }
  function tx(mode, fn) {
    return openDb().then(function (db) {
      return new Promise(function (resolve, reject) {
        var t = db.transaction(STORE, mode), out = fn(t.objectStore(STORE));
        t.oncomplete = function () { db.close(); resolve(out && out.result); };
        t.onerror = t.onabort = function () { db.close(); reject(t.error); };
      });
    });
  }
  function loadStored(app) {
    return tx('readonly', function (s) { return s.get(app + '/store.log'); }).then(function (v) { return v ? new Uint8Array(v) : null; }, function () { return null; });
  }
  function saveStored(app, name, bytes) { return tx('readwrite', function (s) { return s.put(bytes.slice().buffer, app + '/' + name); }).catch(function () {}); }
  function clearStored(app) { return tx('readwrite', function (s) { return s.delete(app + '/store.log'); }).catch(function () {}); }

  function boot(app, programUrl) {
    var pending = [];
    return Promise.all([fetch(programUrl).then(function (r) { if (!r.ok) throw new Error('program ' + r.status); return r.arrayBuffer(); }), loadStored(app)]).then(function (x) {
      var elf = new Uint8Array(x[0]), stored = x[1];
      function make(files) {
        var m = new NenoRun.Machine(elf, {
          files: files, fixedClock: false, env: ENV[app] || {},
          onSync: function (name, bytes) { pending.push(saveStored(app, name, bytes)); }
        });
        m.start();
        if (m.state === 'exited') throw new Error('the program stopped at start: ' + m.stderrText());
        return m;
      }
      var m;
      try { m = make(stored ? { 'store.log': stored } : {}); }
      catch (e) { if (!stored) throw e; m = make({}); pending.push(clearStored(app)); }      // an unreadable stored file: start empty
      m.pendingSaves = pending;
      return m;
    });
  }
  function machine(app, programUrl) {
    if (!machines[app]) machines[app] = boot(app, programUrl).catch(function (e) { delete machines[app]; throw e; });
    return machines[app];
  }
  function serve(app, programUrl, method, path, headers, body) {
    var run = function () {
      return machine(app, programUrl).then(function (m) {
        var t0 = Date.now(), i0 = m.insns, req = NenoRun.request(method, path, headers, body);
        var out = m.handle(req), res = NenoRun.parseResponse(out);
        res.insns = m.insns - i0; res.ms = Date.now() - t0; counts[app] = (counts[app] || 0) + 1;
        var saves = m.pendingSaves.splice(0);
        return Promise.all(saves).then(function () { return res; });
      });
    };
    var p = (chains[app] || Promise.resolve()).then(run, run);
    chains[app] = p.catch(function () {});       // one request at a time per program
    return p;
  }
  function reset(app) {
    var p = (chains[app] || Promise.resolve()).then(function () { delete machines[app]; return clearStored(app); });
    chains[app] = p.catch(function () {});
    return p;
  }
  function info(app) { return { running: !!machines[app], requests: counts[app] || 0 }; }

  root.NenoHost = { serve: serve, reset: reset, info: info };
})(typeof self !== 'undefined' ? self : this);
