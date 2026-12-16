<script>
  // A drawn face for each kind of pet. No images: plain SVG, a blinking eye and a little bob.
  let { category = '', name = '', accent = '#f06595', accent2 = '#c2255c' } = $props();
  const kind = $derived.by(() => {
    const k = (category || '').toLowerCase();
    if (/dog|puppy|hound|retriever|terrier/.test(k)) return 'dog';
    if (/cat|kitten|feline/.test(k)) return 'cat';
    if (/bird|parrot|canary|budgie|finch|cockatiel/.test(k)) return 'bird';
    if (/fish|goldfish|betta|guppy/.test(k)) return 'fish';
    if (/rabbit|bunny/.test(k)) return 'rabbit';
    if (/hamster|mouse|mice|gerbil|guinea/.test(k)) return 'hamster';
    return 'other';
  });
  const initial = $derived((name || '?').trim().charAt(0).toUpperCase());
</script>

<svg viewBox="0 0 120 120" class="face" aria-hidden="true">
  {#if kind === 'dog'}
    <ellipse cx="24" cy="62" rx="13" ry="27" fill={accent2} transform="rotate(14 24 62)" />
    <ellipse cx="96" cy="62" rx="13" ry="27" fill={accent2} transform="rotate(-14 96 62)" />
    <circle cx="60" cy="62" r="35" fill="#fff" />
    <circle cx="45" cy="54" r="13" fill={accent} opacity=".4" />
    <ellipse cx="60" cy="78" rx="19" ry="14" fill="#ffeedd" />
    <g class="eyes"><circle cx="46" cy="54" r="5.5" fill="#1b1326" /><circle cx="74" cy="54" r="5.5" fill="#1b1326" /><circle cx="47.8" cy="52" r="1.8" fill="#fff" /><circle cx="75.8" cy="52" r="1.8" fill="#fff" /></g>
    <ellipse cx="60" cy="71" rx="7" ry="5" fill="#1b1326" />
    <path d="M60 76v6M50 83c4 4 16 4 20 0" stroke="#1b1326" stroke-width="2.6" fill="none" stroke-linecap="round" />
    <path d="M55 85c0 9 10 9 10 0z" fill="#ff7a93" class="tongue" />
  {:else if kind === 'cat'}
    <path d="M24 54L28 14 58 38z" fill="#fff" /><path d="M96 54L92 14 62 38z" fill="#fff" />
    <path d="M32 44l2-18 14 11zM88 44l-2-18-14 11z" fill="#ffb3c7" />
    <circle cx="60" cy="68" r="36" fill="#fff" />
    <path d="M60 32v10M52 33l3 9M68 33l-3 9" stroke={accent} stroke-width="3.5" stroke-linecap="round" opacity=".6" />
    <g class="eyes"><ellipse cx="45" cy="65" rx="6" ry="7" fill="#1b1326" /><ellipse cx="75" cy="65" rx="6" ry="7" fill="#1b1326" /><circle cx="47" cy="62" r="2" fill="#fff" /><circle cx="77" cy="62" r="2" fill="#fff" /></g>
    <path d="M56 76h8l-4 5z" fill="#ff7a93" /><path d="M60 81c-1 5-8 6-10 2M60 81c1 5 8 6 10 2" stroke="#1b1326" stroke-width="2.4" fill="none" stroke-linecap="round" />
    <path d="M30 74l-18-3M30 80l-17 5M90 74l18-3M90 80l17 5" stroke="#1b1326" stroke-width="1.8" stroke-linecap="round" opacity=".55" />
  {:else if kind === 'bird'}
    <path d="M52 24c-2-10 4-14 8-14s10 4 8 14c-2-4-5-5-8-5s-6 1-8 5z" fill={accent2} />
    <ellipse cx="60" cy="68" rx="38" ry="36" fill="#fff" />
    <ellipse cx="30" cy="74" rx="13" ry="22" fill={accent} transform="rotate(14 30 74)" />
    <ellipse cx="90" cy="74" rx="13" ry="22" fill={accent} transform="rotate(-14 90 74)" />
    <g class="eyes"><circle cx="46" cy="58" r="6" fill="#1b1326" /><circle cx="74" cy="58" r="6" fill="#1b1326" /><circle cx="48" cy="56" r="2" fill="#fff" /><circle cx="76" cy="56" r="2" fill="#fff" /></g>
    <path d="M50 68h20l-10 16z" fill="#ffb703" /><path d="M50 68h20l-10 5z" fill="#fb8500" />
    <circle cx="36" cy="70" r="5" fill="#ffb3c7" opacity=".8" /><circle cx="84" cy="70" r="5" fill="#ffb3c7" opacity=".8" />
  {:else if kind === 'fish'}
    <path d="M86 62l26-24v48z" fill={accent2} /><path d="M52 40c6-14 20-14 26-2z" fill={accent} />
    <ellipse cx="56" cy="62" rx="36" ry="26" fill="#fff" />
    <path d="M70 40c10 8 10 36 0 44" stroke={accent} stroke-width="5" fill="none" opacity=".45" stroke-linecap="round" />
    <path d="M44 52c8 4 8 16 0 20" stroke={accent} stroke-width="3" fill="none" opacity=".6" stroke-linecap="round" />
    <g class="eyes"><circle cx="38" cy="56" r="6" fill="#1b1326" /><circle cx="40" cy="54" r="2" fill="#fff" /></g>
    <path d="M28 68c4 3 8 3 11 0" stroke="#1b1326" stroke-width="2.4" fill="none" stroke-linecap="round" />
    <g class="bubbles"><circle cx="20" cy="38" r="4" fill="#fff" opacity=".8" /><circle cx="12" cy="26" r="2.6" fill="#fff" opacity=".7" /><circle cx="22" cy="16" r="3.4" fill="#fff" opacity=".6" /></g>
  {:else if kind === 'rabbit'}
    <ellipse cx="42" cy="28" rx="10" ry="27" fill="#fff" transform="rotate(-8 42 28)" /><ellipse cx="78" cy="28" rx="10" ry="27" fill="#fff" transform="rotate(8 78 28)" />
    <ellipse cx="42" cy="30" rx="5" ry="19" fill="#ffb3c7" transform="rotate(-8 42 30)" /><ellipse cx="78" cy="30" rx="5" ry="19" fill="#ffb3c7" transform="rotate(8 78 30)" />
    <circle cx="60" cy="76" r="34" fill="#fff" />
    <circle cx="38" cy="82" r="7" fill="#ffb3c7" opacity=".55" /><circle cx="82" cy="82" r="7" fill="#ffb3c7" opacity=".55" />
    <g class="eyes"><circle cx="47" cy="70" r="5.5" fill="#1b1326" /><circle cx="73" cy="70" r="5.5" fill="#1b1326" /><circle cx="48.8" cy="68" r="1.8" fill="#fff" /><circle cx="74.8" cy="68" r="1.8" fill="#fff" /></g>
    <path d="M55 80h10l-5 5z" fill="#ff7a93" /><path d="M60 85v4M52 91c4 3 12 3 16 0" stroke="#1b1326" stroke-width="2.4" fill="none" stroke-linecap="round" />
    <rect x="56" y="91" width="8" height="8" rx="2" fill="#fff" stroke="#1b1326" stroke-width="1.6" />
  {:else if kind === 'hamster'}
    <circle cx="34" cy="38" r="12" fill="#ffe0c2" /><circle cx="86" cy="38" r="12" fill="#ffe0c2" />
    <circle cx="34" cy="38" r="6.5" fill="#ffb3c7" /><circle cx="86" cy="38" r="6.5" fill="#ffb3c7" />
    <circle cx="60" cy="68" r="40" fill="#ffeedd" />
    <path d="M30 52c8-18 52-18 60 0 -12-6-48-6-60 0z" fill={accent} opacity=".55" />
    <circle cx="34" cy="78" r="11" fill="#ffb3c7" opacity=".6" /><circle cx="86" cy="78" r="11" fill="#ffb3c7" opacity=".6" />
    <g class="eyes"><circle cx="46" cy="64" r="5.5" fill="#1b1326" /><circle cx="74" cy="64" r="5.5" fill="#1b1326" /><circle cx="47.8" cy="62" r="1.8" fill="#fff" /><circle cx="75.8" cy="62" r="1.8" fill="#fff" /></g>
    <ellipse cx="60" cy="74" rx="4.5" ry="3.4" fill="#ff7a93" /><path d="M60 77v4M53 84c4 3 10 3 14 0" stroke="#1b1326" stroke-width="2.4" fill="none" stroke-linecap="round" />
    <rect x="57" y="84" width="6" height="7" rx="1.6" fill="#fff" stroke="#1b1326" stroke-width="1.4" />
  {:else}
    <circle cx="60" cy="62" r="40" fill="#fff" />
    <circle cx="94" cy="28" r="9" fill={accent2} opacity=".7" /><circle cx="24" cy="30" r="6" fill={accent} opacity=".7" />
    <text x="60" y="76" text-anchor="middle" font-size="46" font-weight="800" fill={accent2} font-family="ui-rounded, system-ui, sans-serif">{initial}</text>
  {/if}
</svg>

<style>
  .face { width: 100%; height: 100%; overflow: visible; filter: drop-shadow(0 8px 14px rgb(0 0 0 / 0.22)); }
  .eyes { transform-box: fill-box; transform-origin: center; animation: blink 4.5s infinite; }
  .tongue { transform-box: fill-box; transform-origin: top; animation: pant 1.4s ease-in-out infinite; }
  .bubbles { animation: rise 3s ease-in infinite; }
  @keyframes blink { 0%, 90%, 100% { transform: scaleY(1); } 94% { transform: scaleY(0.08); } }
  @keyframes pant { 0%, 100% { transform: scaleY(1); } 50% { transform: scaleY(1.25); } }
  @keyframes rise { 0% { transform: translateY(8px); opacity: 0; } 40% { opacity: 1; } 100% { transform: translateY(-10px); opacity: 0; } }
</style>
