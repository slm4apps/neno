(function () {
  // Draws the "Built with Neno" cards from showcase.json. Without JavaScript the page shows a link to the file instead.
  var grid = document.getElementById('showcase');
  var nojs = document.getElementById('showcase-nojs');
  if (!grid) return;
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text) e.textContent = text;
    return e;
  }
  function link(href, text, cls) {
    var a = el('a', cls, text);
    a.href = href;
    return a;
  }
  fetch('/neno/showcase.json').then(function (r) {
    if (!r.ok) throw new Error('showcase');
    return r.json();
  }).then(function (list) {
    if (!Array.isArray(list) || !list.length) return;
    list.forEach(function (it) {
      var card = el('div', 'card');
      card.appendChild(el('span', 'kind', it.by === 'slm4apps' ? 'by slm4apps' : 'community'));
      card.appendChild(el('h3', '', it.name));
      card.appendChild(el('p', '', it.line));
      if (it.platforms && it.platforms.length) card.appendChild(el('span', 'pill', it.platforms.join(', ')));
      var go = el('div', 'go');
      if (it.repo) go.appendChild(link(it.repo, 'Source', 'btn ghost'));
      if (it.demo) go.appendChild(link(it.demo, 'Try it', 'btn'));
      card.appendChild(go);
      grid.appendChild(card);
    });
    if (nojs) nojs.hidden = true;
  }).catch(function () {});
})();
