<script>
  // Light / dark switch. Remembers the choice; starts from the system setting.
  let dark = $state(false);

  function apply(value) {
    dark = value;
    document.documentElement.dataset.theme = value ? 'dark' : 'light';
    try { localStorage.setItem('neno-theme', value ? 'dark' : 'light'); } catch (e) { /* private mode */ }
  }

  $effect(() => {
    let saved = null;
    try { saved = localStorage.getItem('neno-theme'); } catch (e) { /* private mode */ }
    apply(saved ? saved === 'dark' : matchMedia('(prefers-color-scheme: dark)').matches);
  });
</script>

<button type="button" onclick={() => apply(!dark)} aria-label={dark ? 'Switch to light theme' : 'Switch to dark theme'}
        class="group relative grid h-11 w-11 place-items-center rounded-full border border-[var(--line)] bg-[var(--surface)] backdrop-blur transition hover:scale-105 hover:shadow-glow active:scale-95">
  <svg viewBox="0 0 24 24" class="absolute h-5 w-5 transition duration-500 {dark ? 'rotate-90 scale-0 opacity-0' : 'rotate-0 scale-100 opacity-100'}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round">
    <circle cx="12" cy="12" r="4" /><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" />
  </svg>
  <svg viewBox="0 0 24 24" class="absolute h-5 w-5 transition duration-500 {dark ? 'rotate-0 scale-100 opacity-100' : '-rotate-90 scale-0 opacity-0'}" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
    <path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z" />
  </svg>
</button>
