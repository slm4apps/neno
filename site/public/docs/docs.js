/* Theme buttons of the Neno docs (same storage key as the Neno page). */
(function () {
  var root = document.documentElement, btns = [].slice.call(document.querySelectorAll('[data-theme-set]'));
  function show() { btns.forEach(function (b) { var on = root.dataset.theme === b.getAttribute('data-theme-set'); b.classList.toggle('on', on); b.setAttribute('aria-pressed', on ? 'true' : 'false'); }); }
  btns.forEach(function (b) {
    b.addEventListener('click', function () {
      var t = b.getAttribute('data-theme-set');
      if (root.dataset.theme === t) { delete root.dataset.theme; try { localStorage.removeItem('neno-theme'); } catch (e) {} }
      else { root.dataset.theme = t; try { localStorage.setItem('neno-theme', t); } catch (e) {} }
      show();
    });
  });
  show();
})();
