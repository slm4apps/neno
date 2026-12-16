// A small burst of confetti from a point, drawn with plain elements and the Web Animations API. No canvas, no library.
// Colours come from the page's own palette, so each app throws its own confetti.
function palette() {
  const cs = getComputedStyle(document.documentElement);
  const v = (n) => cs.getPropertyValue(n).trim();
  return [v('--color-brand-500'), v('--color-mint'), v('--color-peach'), v('--color-sky'), v('--color-brand-300'), '#ffd166'].filter(Boolean);
}

export function burst(x, y, count = 22) {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  const COLOURS = palette();
  for (let i = 0; i < count; i++) {
    const p = document.createElement('i');
    const size = 5 + Math.random() * 6;
    Object.assign(p.style, {
      position: 'fixed', left: x + 'px', top: y + 'px', width: size + 'px', height: size * (Math.random() > 0.5 ? 1 : 0.45) + 'px',
      background: COLOURS[i % COLOURS.length], borderRadius: Math.random() > 0.6 ? '50%' : '2px', pointerEvents: 'none', zIndex: 60,
    });
    document.body.appendChild(p);
    const angle = Math.random() * Math.PI * 2;
    const dist = 40 + Math.random() * 90;
    const dx = Math.cos(angle) * dist;
    const dy = Math.sin(angle) * dist - 40;
    p.animate(
      [
        { transform: 'translate(0,0) rotate(0deg) scale(1)', opacity: 1 },
        { transform: `translate(${dx}px, ${dy}px) rotate(${Math.random() * 540}deg) scale(1)`, opacity: 1, offset: 0.55 },
        { transform: `translate(${dx * 1.1}px, ${dy + 90}px) rotate(${Math.random() * 720}deg) scale(0.6)`, opacity: 0 },
      ],
      { duration: 900 + Math.random() * 400, easing: 'cubic-bezier(.2,.7,.3,1)' },
    ).onfinish = () => p.remove();
  }
}
