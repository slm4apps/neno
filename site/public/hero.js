(function () {
  // Hero background: lines of English are typed, then each letter turns into a hex nibble and falls.
  // Everything lands and stacks up into one solid block of bytes at the foot of the hero.
  // Decoration only: no text of the page depends on it.
  'use strict';
  var stage = document.querySelector('.hero .stage');
  var cv = stage && stage.querySelector('canvas.fx');
  var ctx = cv && cv.getContext && cv.getContext('2d');
  if (!ctx) return;

  var LINES = ['serve on port 8080', 'serve the files in public', 'there is a table todos', 'when someone GETs /api/todos',
    'find all the todos in todos', 'reply with the todos as JSON', 'when someone POSTs /api/todos', 'the body must have a title',
    'add it to todos', 'reply 201 with the new todo as JSON'];
  var HEX = '0123456789abcdef', ORANGE = '#FF8A5C', CREAM = '#F6F1E7';
  var FONT = 'ui-monospace,"SF Mono","Cascadia Mono",Menlo,Consolas,monospace';
  var mq = matchMedia('(prefers-reduced-motion: reduce)');
  var W = 0, H = 0, cw = 12, rh = 18, cols = 0, fr = 5, floor, hgt, heat, drops = [], lines = [], grad, gy0;
  var px = -999, py = -999, running = false, onscreen = true, raf = 0, last = 0, amb = 0, nextLine = 0, still = false;

  function rnd(n) { return Math.random() * n; }
  function pick(n) { return (Math.random() * n) | 0; }

  function size() {
    var r = stage.getBoundingClientRect();
    var w = Math.round(r.width), h = Math.round(r.height);
    if (!w || !h || (w === W && h === H)) return false;
    var dpr = Math.min(2, window.devicePixelRatio || 1);
    W = w; H = h;
    cv.width = Math.round(W * dpr); cv.height = Math.round(H * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    cw = W < 600 ? 10 : 12; rh = cw + 6;
    ctx.font = (cw + 3) + 'px ' + FONT;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    cols = Math.ceil(W / cw);
    fr = Math.max(4, Math.min(9, Math.round(H * 0.19 / rh)));
    gy0 = H - fr * rh - 40;
    grad = ctx.createLinearGradient(0, gy0, 0, H);
    grad.addColorStop(0, 'rgba(255,90,31,0)'); grad.addColorStop(1, 'rgba(255,90,31,.16)');
    floor = new Uint8Array(cols * fr); hgt = new Uint8Array(cols); heat = new Float32Array(cols);
    drops = []; lines = []; nextLine = 0;
    return true;
  }

  function fillFloor(lo, hi) {
    for (var c = 0; c < cols; c++) {
      hgt[c] = Math.round(fr * (lo + rnd(hi - lo)));
      for (var r = 0; r < hgt[c]; r++) floor[c * fr + r] = 1 + pick(16);
    }
  }

  function addDrop(c, y, bright, v) {
    drops.push({ c: c, y: y, v: v, len: bright ? 4 + pick(4) : 6 + pick(10), s: pick(16), b: bright });
  }

  function addLine(row) {
    var fit = LINES.filter(function (t) { return t.length < cols - 2; });
    if (!fit.length) return;
    var t = fit[pick(fit.length)];
    var rows = Math.max(3, Math.floor((H - fr * rh) / rh) - 5);
    lines.push({ t: t, c: pick(cols - t.length - 1), row: row == null ? 1 + pick(rows) : row, ms: 0, n: 0, rel: 0, st: 0 });
  }

  function seed() {
    var i, n = Math.round(cols * 0.22);
    fillFloor(0.6, 0.95);
    for (i = 0; i < n; i++) addDrop(pick(cols), rnd(H - fr * rh), false, 60 + rnd(260));
    if (!still) addLine();
  }

  function land(d) {
    var c = d.c, v = 1 + pick(16);
    if (hgt[c] < fr) floor[c * fr + hgt[c]++] = v; else floor[c * fr + pick(fr)] = v;
    heat[c] = 1;
  }

  function update(dt) {
    var i, c, L, want, d, max = Math.max(3, Math.round(cols / 28));
    for (i = lines.length - 1; i >= 0; i--) {
      L = lines[i]; L.ms += dt * 1000;
      if (L.st === 0) { L.n = Math.min(L.t.length, (L.ms / 55) | 0); if (L.n === L.t.length) { L.st = 1; L.ms = 0; } }
      else if (L.st === 1) { if (L.ms > 800) { L.st = 2; L.ms = 0; } }
      else {
        want = Math.min(L.t.length, (L.ms / 65) | 0);
        while (L.rel < want) {
          if (L.t.charAt(L.rel) !== ' ') addDrop(L.c + L.rel, (L.row + 0.5) * rh, true, 30);
          L.rel++;
        }
        if (L.rel >= L.t.length) lines.splice(i, 1);
      }
    }
    nextLine -= dt;
    if (lines.length < max && nextLine <= 0) { addLine(); nextLine = 0.5 + rnd(1.3); }
    amb += dt * cols * 0.1;
    while (amb >= 1) { amb -= 1; if (drops.length < 260) addDrop(pick(cols), -rnd(rh * 6), false, 50 + rnd(120)); }
    for (i = drops.length - 1; i >= 0; i--) {
      d = drops[i];
      d.v = Math.min(d.b ? 340 : 420, d.v + 240 * dt);
      d.y += d.v * dt;
      if (d.y + rh * 0.5 >= H - hgt[d.c] * rh) { land(d); drops.splice(i, 1); }
    }
    for (c = 0; c < cols; c++) if (heat[c] > 0) heat[c] = Math.max(0, heat[c] - dt * 1.6);
    if (hgt[0] !== undefined) for (i = 0; i < 4; i++) { c = pick(cols); if (hgt[c]) floor[c * fr + pick(hgt[c])] = 1 + pick(16); }
  }

  function boost(x, y) {
    var dx = x - px, dy = y - py, q = dx * dx + dy * dy;
    return q < 22500 ? 1 + 1.4 * (1 - q / 22500) : 1;
  }

  function draw(t) {
    var c, r, i, k, d, L, a, x, y, v, ri, top, n, h;
    ctx.clearRect(0, 0, W, H);
    ctx.fillStyle = grad; ctx.globalAlpha = 1; ctx.fillRect(0, gy0, W, H - gy0);
    // the block of bytes
    ctx.fillStyle = ORANGE;
    for (c = 0; c < cols; c++) {
      h = hgt[c]; x = (c + 0.5) * cw;
      for (r = 0; r < h; r++) {
        v = floor[c * fr + r]; y = H - (r + 0.5) * rh;
        a = r === h - 1 ? 0.5 + 0.5 * heat[c] : r === h - 2 ? 0.3 : 0.13 + ((v * 5 + c) & 3) * 0.04;
        if (px > 0) a *= boost(x, y);
        ctx.globalAlpha = a > 1 ? 1 : a;
        ctx.fillText(HEX.charAt(v - 1), x, y);
      }
      if (h) { ctx.globalAlpha = 0.35 + 0.5 * heat[c]; ctx.fillRect(c * cw, H - h * rh - 1, cw - 1, 1); }
    }
    // falling nibbles, newest line of English in cream
    for (i = 0; i < drops.length; i++) {
      d = drops[i]; x = (d.c + 0.5) * cw; top = H - hgt[d.c] * rh;
      for (k = 0; k < d.len; k++) {
        y = d.y - k * rh;
        if (y < -rh) break;
        if (y + rh * 0.5 > top) continue;
        ri = Math.floor(y / rh);
        a = (d.b ? 0.9 : 0.42) * Math.pow(1 - k / d.len, 1.4);
        if (px > 0) a *= boost(x, y);
        ctx.globalAlpha = a > 1 ? 1 : a;
        ctx.fillStyle = k === 0 && d.b ? CREAM : ORANGE;
        ctx.fillText(HEX.charAt((d.s + ri * 5 + k) & 15), x, y);
      }
    }
    // the English lines being typed, then dissolving into bytes
    ctx.fillStyle = CREAM;
    for (i = 0; i < lines.length; i++) {
      L = lines[i]; y = (L.row + 0.5) * rh;
      for (k = L.rel; k < L.n; k++) {
        ctx.globalAlpha = k === L.n - 1 && L.st === 0 ? 1 : 0.62;
        ctx.fillText(L.t.charAt(k), (L.c + k + 0.5) * cw, y);
      }
      if (!still && L.st < 2 && ((t / 450) | 0) % 2 === 0) {
        ctx.fillStyle = ORANGE; ctx.globalAlpha = 0.9;
        ctx.fillRect((L.c + L.n) * cw + 1, y - rh * 0.4, cw - 3, rh * 0.8);
        ctx.fillStyle = CREAM;
      }
    }
    ctx.globalAlpha = 1;
  }

  function frame(t) {
    if (!running) return;
    raf = requestAnimationFrame(frame);
    var d = t - last;
    if (d < 30) return; // about 30 frames a second is plenty for this
    last = t;
    update(Math.min(0.05, d / 1000));
    draw(t);
  }
  function start() {
    if (running || still || !onscreen || document.hidden || !W) return;
    running = true; last = performance.now(); raf = requestAnimationFrame(frame);
  }
  function stop() { running = false; cancelAnimationFrame(raf); }

  function paintStill() {
    var i, row;
    fillFloor(1, 1);
    for (i = 0; i < Math.round(cols * 0.4); i++) addDrop(pick(cols), rnd(H - fr * rh), false, 0);
    for (i = 0; i < 3; i++) {
      row = 2 + i * Math.max(2, Math.floor((H - fr * rh) / rh / 4));
      addLine(row);
      if (lines[i]) { lines[i].n = lines[i].t.length; lines[i].st = 1; }
    }
    draw(0);
  }

  function build() {
    still = mq.matches;
    if (!size()) { start(); return; }
    if (still) paintStill(); else { seed(); draw(0); }
    start();
  }

  var pend = 0;
  function onResize() { if (pend) return; pend = requestAnimationFrame(function () { pend = 0; stop(); build(); }); }
  if ('ResizeObserver' in window) new ResizeObserver(onResize).observe(stage); else addEventListener('resize', onResize);
  if ('IntersectionObserver' in window) {
    new IntersectionObserver(function (es) { onscreen = es[0].isIntersecting; if (onscreen) start(); else stop(); }).observe(stage);
  }
  document.addEventListener('visibilitychange', function () { if (document.hidden) stop(); else start(); });
  var onMq = function () { W = 0; stop(); build(); };
  if (mq.addEventListener) mq.addEventListener('change', onMq); else if (mq.addListener) mq.addListener(onMq);
  stage.addEventListener('pointermove', function (e) {
    var r = stage.getBoundingClientRect(); px = e.clientX - r.left; py = e.clientY - r.top;
  }, { passive: true });
  stage.addEventListener('pointerleave', function () { px = py = -999; });
  build();
})();
