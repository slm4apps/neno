(function () {
  // Replay of a real build. Everything shown comes from /neno/replay.json, recorded from a real
  // `neno build --show` and a real run of the built program. The animation is a pure function of time,
  // so pause, restart and the final still frame (reduced motion) all use the same drawing code.
  var root = document.getElementById('replay');
  if (!root || !window.fetch) return;
  var reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  var $ = function (id) { return document.getElementById(id); };

  fetch('/neno/replay.json').then(function (r) { return r.json(); }).then(init).catch(function () { /* hero stays as plain text */ });

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }
  function num(n) { return String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ','); }
  function clamp(x) { return x < 0 ? 0 : x > 1 ? 1 : x; }

  function init(d) {
    var rowsEl = $('rp-rows'), hexEl = $('rp-hex'), netEl = $('rp-net');
    var lines = d.source.replace(/\n+$/, '').split('\n');
    var T = 150, rows = [], hexParts = [], opCount = 0, total = 0;

    // Source rows, one per non-blank line. Units are what the shell sent to the model for that line.
    lines.forEach(function (text, i) {
      if (!text.trim()) return;
      var row = { text: text, units: d.units.filter(function (u) { return u.line === i + 1; }), li: el('li', 'rp-row') };
      row.a = el('span', 'a'); row.b = el('span', 'b', text);
      var t = el('span', 't'); t.appendChild(row.a); t.appendChild(row.b);
      row.chip = el('span', 'rp-b');
      row.li.appendChild(t); row.li.appendChild(row.chip);
      rowsEl.appendChild(row.li);
      rows.push(row);
      row.t0 = T;
      row.typeMs = Math.min(700, 120 + text.trim().length * 11);
      T += row.typeMs + 90;
      row.units.forEach(function (u, k) {
        u.t0 = T;
        u.head = el('div', 'hl hd',
          'line ' + (i + 1) + (row.units.length > 1 ? ', clause ' + (k + 1) + ' of ' + row.units.length : '') + ' · ' + u.bytes + ' bytes');
        hexEl.appendChild(u.head);
        u.ops.forEach(function (op) {
          var bytes = op.hex.split(' ');
          op.n = bytes.length;
          op.t0 = T; op.dur = 100; T += op.dur;
          op.before = total; total += op.n;
          op.line = el('div', 'hl');
          var h = el('span', 'h');
          h.appendChild(el('span', null, bytes.slice(0, 8).join(' ')));
          if (bytes.length > 8) h.appendChild(el('span', 'x', ' ' + bytes.slice(8, 12).join(' ')));
          if (bytes.length > 12) h.appendChild(el('span', null, ' …'));
          else if (bytes.length > 8) h.appendChild(el('span', 'm', ' …'));
          op.line.appendChild(h);
          op.line.appendChild(el('span', 'o', op.op));
          hexEl.appendChild(op.line);
          opCount++;
        });
        u.t1 = T; T += 50;
      });
      row.tEnd = T;
      T += 40;
    });
    var tBuilt = T + 250;
    var tNet = tBuilt + 900;
    var reqs = d.requests.map(function (q, k) {
      var card = el('div', 'rq'), c = el('div', 'cmd'), st = el('div', 'st', q.status.replace('HTTP/1.1 ', '')), b = el('div', 'bd', q.body);
      var pr = el('span', 'pr', '$ '), ct = el('span');
      c.appendChild(pr); c.appendChild(ct);
      st.className += /^[45]/.test(q.status.split(' ')[1]) ? ' bad' : ' ok';
      card.appendChild(c); card.appendChild(st); card.appendChild(b);
      netEl.appendChild(card);
      return { card: card, cmd: q.cmd, ct: ct, st: st, bd: b, t0: tNet + k * 1500, typeMs: 700 };
    });
    var END = tNet + (reqs.length - 1) * 1500 + 700 + 900;

    $('rp-f-bytes').textContent = num(d.total_bytes);
    $('rp-f-ms').textContent = num(d.build_ms);
    $('rp-sr').textContent = 'A real build, replayed. ' + rows.length + ' lines of English became ' + num(d.total_bytes) +
      ' bytes of machine code written by the model. The shell built the server in ' + d.build_ms +
      ' milliseconds, and the server answered ' + reqs.length + ' requests.';

    var cache = new Map();
    function setText(e, s) { if (cache.get(e) !== s) { cache.set(e, s); e.textContent = s; } }
    function setOn(e, on) { if (on !== e.classList.contains('on')) e.classList.toggle('on', on); }

    var countEl = $('rp-count'), progEl = $('rp-prog'), builtEl = $('rp-built');
    function render(t) {
      var shown = 0;
      rows.forEach(function (row) {
        var started = t >= row.t0;
        var n = started ? Math.min(row.text.length, Math.round(clamp((t - row.t0) / row.typeMs) * row.text.length)) : 0;
        var typing = started && n < row.text.length;
        setOn(row.li, started);
        row.li.classList.toggle('typing', typing);
        setText(row.a, row.text.slice(0, n));
        setText(row.b, row.text.slice(n));
        var sum = 0;
        row.units.forEach(function (u) {
          setOn(u.head, t >= u.t0);
          u.ops.forEach(function (op) {
            var p = clamp((t - op.t0) / op.dur);
            setOn(op.line, t >= op.t0);
            if (t >= op.t0) { shown += Math.floor(p * op.n + 0.0001); sum += Math.floor(p * op.n + 0.0001); }
          });
        });
        row.chip.classList.toggle('has', !typing && started && sum > 0);
        setText(row.chip, sum + ' B');
      });
      setText(countEl, String(shown));
      setOn(builtEl, t >= tBuilt);
      reqs.forEach(function (r) {
        var k = t >= r.t0 ? Math.round(clamp((t - r.t0) / r.typeMs) * r.cmd.length) : 0;
        setOn(r.card, t >= r.t0);
        setText(r.ct, r.cmd.slice(0, k));
        r.card.classList.toggle('rep', t >= r.t0 + r.typeMs + 120);
      });
      progEl.style.width = (clamp(t / END) * 100).toFixed(1) + '%';
    }

    // Playback.
    var t = 0, playing = false, last = 0, raf = 0, tm = 0;
    var playBtn = $('rp-play'), playTxt = $('rp-play-t'), ico = $('rp-ico');
    function label() {
      playTxt.textContent = playing ? 'Pause' : (t >= END ? 'Play again' : 'Play');
      ico.setAttribute('d', playing ? 'M2 1h3v10H2zM7 1h3v10H7z' : 'M2.5 1l8 5-8 5z');
      root.classList.toggle('paused', !playing);
    }
    function next() { cancelAnimationFrame(raf); clearTimeout(tm); raf = requestAnimationFrame(frame); tm = setTimeout(frame, 60); }
    function frame() {
      if (!playing) return;
      var now = performance.now();
      t += Math.min(now - last, 250); last = now;
      if (t >= END) { t = END; playing = false; render(t); label(); return; }
      render(t);
      next();
    }
    function play() {
      if (t >= END) t = 0;
      playing = true; last = performance.now(); label();
      next();
    }
    function pause() { playing = false; cancelAnimationFrame(raf); clearTimeout(tm); label(); }
    playBtn.addEventListener('click', function () { playing ? pause() : play(); });
    $('rp-restart').addEventListener('click', function () { t = 0; render(0); play(); });

    root.hidden = false;
    if (reduce) {
      // Final state, no motion. Play and Restart still work if the reader asks for the replay.
      t = END; render(END); label();
    } else {
      render(0); label(); pause();
      var started = false;
      var go = function () { if (!started) { started = true; play(); } };
      var r0 = root.getBoundingClientRect();
      if (r0.top < innerHeight * 0.75 && r0.bottom > 0) go();
      else if ('IntersectionObserver' in window) {
        var io = new IntersectionObserver(function (es) {
          if (es.some(function (e) { return e.isIntersecting; })) { io.disconnect(); go(); }
        }, { threshold: 0.25 });
        io.observe(root);
      } else go();
    }
  }
})();
