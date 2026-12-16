<script>
  // Circular progress with a gradient stroke that animates to the new value. value is 0 to 1.
  let { value = 0, size = 96, stroke = 9, label = '' } = $props();
  const r = $derived((size - stroke) / 2);
  const c = $derived(2 * Math.PI * r);
  const id = 'ring' + Math.random().toString(36).slice(2, 7);
</script>

<div class="relative grid place-items-center" style="width:{size}px;height:{size}px" role="img" aria-label="{label || Math.round(value * 100) + ' percent done'}">
  <svg width={size} height={size} viewBox="0 0 {size} {size}" class="-rotate-90">
    <defs>
      <linearGradient id={id} x1="0" y1="0" x2="1" y2="1">
        <stop offset="0%" stop-color="#7c5cff" /><stop offset="100%" stop-color="#2ee6a6" />
      </linearGradient>
    </defs>
    <circle cx={size / 2} cy={size / 2} {r} fill="none" stroke="var(--line)" stroke-width={stroke} />
    <circle cx={size / 2} cy={size / 2} {r} fill="none" stroke="url(#{id})" stroke-width={stroke} stroke-linecap="round"
            stroke-dasharray={c} stroke-dashoffset={c * (1 - value)}
            style="transition: stroke-dashoffset 0.9s cubic-bezier(.34,1.2,.5,1)" />
  </svg>
  <span class="absolute text-xl font-bold tabular-nums">{Math.round(value * 100)}<small class="text-xs font-semibold text-[var(--muted)]">%</small></span>
</div>
