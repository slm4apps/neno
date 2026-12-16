<script>
  import { flip } from 'svelte/animate';
  import { fly, fade, scale } from 'svelte/transition';
  import { cubicOut, backOut } from 'svelte/easing';
  import { Tween } from 'svelte/motion';
  import Background from '$kit/Background.svelte';
  import ThemeToggle from '$kit/ThemeToggle.svelte';
  import { burst } from '$kit/confetti.js';
  import sample from './sample.json';

  // Backend: a Neno program. GET/POST /api/links, GET /go/:code (redirect and count). Fields: id, code, url, hits, created.
  let links = $state([]);
  let loading = $state(true);
  let url = $state('');
  let error = $state('');
  let shake = $state(0);
  let busy = $state(false);
  let result = $state(null);
  let copied = $state('');
  let toast = $state('');

  const totalHits = $derived(links.reduce((n, l) => n + (l.hits || 0), 0));
  const origin = location.origin;
  const short = (code) => `${origin}/go/${code}`;

  const links_t = new Tween(0, { duration: 700, easing: cubicOut });
  const hits_t = new Tween(0, { duration: 900, easing: cubicOut });
  $effect(() => { links_t.target = links.length; });
  $effect(() => { hits_t.target = totalHits; });

  function ago(iso) {
    const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
    if (!isFinite(s)) return '';
    if (s < 60) return 'just now';
    if (s < 3600) return Math.floor(s / 60) + ' min ago';
    if (s < 86400) return Math.floor(s / 3600) + ' h ago';
    return Math.floor(s / 86400) + ' d ago';
  }

  async function load(quiet = false) {
    try {
      const res = await fetch('/api/links');
      if (!res.ok) throw new Error('could not load links (' + res.status + ')');
      links = await res.json();
    } catch (e) {
      if (!quiet) toast = e.message;
    }
    loading = false;
  }

  async function create(e) {
    e.preventDefault();
    error = '';
    const value = url.trim();
    if (!value) { error = 'Paste a link first.'; shake++; return; }
    busy = true;
    try {
      const res = await fetch('/api/links', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ url: value }) });
      if (res.status === 422 || res.status === 400) {
        let msg = 'That does not look like a link.';
        try { const j = await res.json(); if (j.errors && j.errors.url) msg = 'The link ' + j.errors.url + '. Try adding https:// in front.'; } catch (_) { /* plain answer */ }
        error = msg; shake++;
      } else if (!res.ok) {
        throw new Error('the server answered ' + res.status);
      } else {
        const link = await res.json();
        result = link;
        links = [link, ...links];
        url = '';
        const box = document.getElementById('result-card');
        if (box) { const r = box.getBoundingClientRect(); burst(r.left + r.width / 2, r.top + 20, 30); }
      }
    } catch (err) {
      toast = 'Something went wrong: ' + err.message;
    }
    busy = false;
  }

  let seeding = $state(false);
  async function loadSample() {
    seeding = true;
    try {
      for (const item of [...sample].reverse()) {
        const res = await fetch('/api/links', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ url: item.url }) });
        if (!res.ok) continue;
        const link = await res.json();
        const visits = Math.min(item.hits, 20);   // a few real visits here; seed.py makes the full counts
        await Promise.all(Array.from({ length: visits }, () => fetch('/go/' + link.code, { redirect: 'manual' }).catch(() => {})));
      }
      await load(true);
    } catch (e) { toast = e.message; }
    seeding = false;
  }

  async function copy(code) {
    try { await navigator.clipboard.writeText(short(code)); } catch (_) { /* clipboard blocked: still show feedback */ }
    copied = code;
    setTimeout(() => { if (copied === code) copied = ''; }, 1600);
  }

  $effect(() => {
    load();
    const t = setInterval(() => load(true), 10000);
    return () => clearInterval(t);
  });
  $effect(() => {
    if (!toast) return;
    const t = setTimeout(() => (toast = ''), 4500);
    return () => clearTimeout(t);
  });

  const host = (u) => { try { return new URL(u).host; } catch (_) { return u; } };
</script>

<Background />

<main class="mx-auto flex min-h-screen w-full max-w-2xl flex-col px-4 pb-16 pt-8 sm:pt-14">
  <header class="mb-10 flex items-center justify-between" in:fly={{ y: -16, duration: 600, easing: cubicOut }}>
    <div class="flex items-center gap-3">
      <span class="grid h-11 w-11 place-items-center rounded-2xl bg-brand-500 text-white shadow-glow">
        <svg viewBox="0 0 24 24" class="h-6 w-6" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1" /></svg>
      </span>
      <span class="font-display text-2xl font-bold tracking-tight">Snip</span>
    </div>
    <ThemeToggle />
  </header>

  <section class="mb-8 text-center" in:fly={{ y: 24, duration: 700, delay: 100, easing: cubicOut }}>
    <h1 class="font-display text-4xl font-bold leading-[1.1] sm:text-5xl">Make long links <span class="bg-gradient-to-r from-brand-500 to-mint bg-clip-text text-transparent">short</span>.</h1>
    <p class="mx-auto mt-3 max-w-md text-[var(--muted)]">Paste an address, get a short one. Every visit is counted by the program behind this page.</p>
  </section>

  {#key shake}
    <form onsubmit={create} novalidate
          class="mb-1 flex flex-col gap-2 rounded-3xl border bg-[var(--surface-strong)] p-2 shadow-glow transition focus-within:border-brand-300 sm:flex-row sm:items-center {error ? 'border-peach animate-[shake_.45s]' : 'border-[var(--line)]'}"
          in:fly={{ y: 24, duration: 700, delay: 180, easing: cubicOut }}>
      <input id="url" bind:value={url} placeholder="Paste a long link here" aria-label="Link to shorten" autocomplete="off" inputmode="url"
             aria-invalid={!!error} aria-describedby="err"
             class="min-w-0 flex-1 bg-transparent px-4 py-3 text-base outline-none placeholder:text-[var(--muted)]" />
      <button type="submit" data-testid="shorten" disabled={busy}
              class="rounded-2xl bg-brand-600 px-7 py-3 text-base font-semibold text-white shadow-md transition enabled:hover:-translate-y-0.5 enabled:hover:bg-brand-500 enabled:active:scale-95 disabled:opacity-60">
        {busy ? 'Snipping…' : 'Shorten'}
      </button>
    </form>
  {/key}
  <p id="err" class="mb-5 min-h-5 px-3 text-sm text-peach" role="alert" aria-live="assertive" data-testid="error">{error}</p>

  {#if result}
    {#key result.id}
      <section id="result-card" data-testid="result"
               class="mb-8 overflow-hidden rounded-[var(--radius-card)] border border-brand-300/60 bg-gradient-to-br from-brand-500/15 to-mint/15 p-5 backdrop-blur"
               in:scale={{ start: 0.92, duration: 500, easing: backOut }}>
        <p class="mb-2 text-xs font-semibold uppercase tracking-widest text-brand-600 dark:text-brand-300">Your short link</p>
        <div class="flex flex-wrap items-center gap-3">
          <a href={'/go/' + result.code} target="_blank" rel="noopener" class="min-w-0 flex-1 truncate font-display text-xl font-bold hover:underline sm:text-2xl">{short(result.code)}</a>
          <button type="button" onclick={() => copy(result.code)}
                  class="rounded-xl bg-[var(--surface-strong)] px-4 py-2 text-sm font-semibold shadow transition hover:-translate-y-0.5 active:scale-95">
            {copied === result.code ? 'Copied ✓' : 'Copy'}
          </button>
        </div>
        <p class="mt-2 truncate text-sm text-[var(--muted)]">{result.url}</p>
      </section>
    {/key}
  {/if}

  <section class="mb-6 grid grid-cols-2 gap-3" in:fly={{ y: 24, duration: 700, delay: 260, easing: cubicOut }}>
    <div class="rounded-2xl border border-[var(--line)] bg-[var(--surface)] p-4 backdrop-blur">
      <p class="text-xs font-semibold uppercase tracking-widest text-[var(--muted)]">Links</p>
      <p class="font-display text-3xl font-bold tabular-nums">{Math.round(links_t.current)}</p>
    </div>
    <div class="rounded-2xl border border-[var(--line)] bg-[var(--surface)] p-4 backdrop-blur">
      <p class="text-xs font-semibold uppercase tracking-widest text-[var(--muted)]">Visits</p>
      <p class="font-display text-3xl font-bold tabular-nums">{Math.round(hits_t.current)}</p>
    </div>
  </section>

  {#if loading}
    <ul class="space-y-3" aria-busy="true">
      {#each [0, 1, 2] as i}
        <li class="h-[4.5rem] rounded-2xl border border-[var(--line)] bg-[linear-gradient(90deg,var(--surface),var(--surface-strong),var(--surface))] bg-[length:200%_100%] animate-shimmer"></li>
      {/each}
    </ul>
  {:else if links.length === 0}
    <div class="grid place-items-center rounded-[var(--radius-card)] border border-dashed border-[var(--line)] px-6 py-12 text-center" in:fade={{ duration: 400 }}>
      <svg viewBox="0 0 120 80" class="mb-4 h-20 w-28" fill="none" aria-hidden="true">
        <rect x="6" y="28" width="108" height="24" rx="12" fill="var(--surface-strong)" stroke="var(--line)" stroke-width="2" />
        <rect x="16" y="36" width="54" height="8" rx="4" fill="var(--color-brand-300)" />
        <path d="M84 40h18M96 33l7 7-7 7" stroke="var(--color-mint)" stroke-width="4" stroke-linecap="round" stroke-linejoin="round" />
      </svg>
      <h2 class="font-display text-xl font-bold">No links yet</h2>
      <p class="mt-1 max-w-xs text-sm text-[var(--muted)]">Paste your first long address above and it shows up here, with a visit counter.</p>
      <button type="button" data-testid="load-sample" onclick={loadSample} disabled={seeding} class="mt-5 rounded-xl border border-[var(--line)] bg-[var(--surface-strong)] px-5 py-2.5 text-sm font-semibold shadow transition hover:-translate-y-0.5 active:scale-95 disabled:opacity-50">{seeding ? 'Adding…' : 'Fill with sample links'}</button>
    </div>
  {:else}
    <ul id="links" class="space-y-3">
      {#each links as l (l.id)}
        <li data-testid="link" animate:flip={{ duration: 350, easing: cubicOut }} in:fly={{ y: 18, duration: 380, easing: backOut }}
            class="flex items-center gap-3 rounded-2xl border border-[var(--line)] bg-[var(--surface)] px-4 py-3.5 backdrop-blur transition hover:-translate-y-0.5 hover:bg-[var(--surface-strong)] hover:shadow-lg">
          <div class="min-w-0 flex-1">
            <div class="flex items-center gap-2">
              <a data-testid="short" href={'/go/' + l.code} target="_blank" rel="noopener"
                 class="rounded-lg bg-brand-500/15 px-2 py-0.5 font-mono text-sm font-semibold text-brand-600 hover:bg-brand-500/25 dark:text-brand-300">/go/{l.code}</a>
              <span class="text-xs text-[var(--muted)]">{ago(l.created)}</span>
            </div>
            <p class="mt-1 truncate text-sm text-[var(--muted)]" title={l.url}>{host(l.url)}<span class="opacity-60">{l.url.slice(l.url.indexOf(host(l.url)) + host(l.url).length)}</span></p>
          </div>
          <div class="text-right" aria-label="{l.hits} visits">
            <p class="font-display text-xl font-bold tabular-nums leading-none">{l.hits}</p>
            <p class="text-[0.65rem] font-semibold uppercase tracking-widest text-[var(--muted)]">visits</p>
          </div>
          <button type="button" onclick={() => copy(l.code)} aria-label="Copy short link"
                  class="grid h-10 w-10 shrink-0 place-items-center rounded-xl text-[var(--muted)] transition hover:bg-brand-500/15 hover:text-brand-600 active:scale-90">
            {#if copied === l.code}
              <svg viewBox="0 0 24 24" class="h-5 w-5 text-mint" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" in:scale={{ duration: 250 }}><path d="M5 12.5l4.5 4.5L19 7" /></svg>
            {:else}
              <svg viewBox="0 0 24 24" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="9" width="11" height="11" rx="2" /><path d="M5 15V6a2 2 0 0 1 2-2h9" /></svg>
            {/if}
          </button>
        </li>
      {/each}
    </ul>
  {/if}

  {#if toast}
    <div class="fixed inset-x-4 bottom-6 z-50 mx-auto max-w-sm rounded-2xl border border-peach/50 bg-[var(--surface-strong)] px-4 py-3 text-sm shadow-xl" role="alert" transition:fly={{ y: 20, duration: 250 }}>{toast}</div>
  {/if}

  <footer class="mt-auto pt-10 text-center text-sm text-[var(--text)]/65">
    This page and its API are served by one program, written in plain English and compiled by Neno.
  </footer>
</main>

<style>
  @keyframes shake {
    10%, 90% { transform: translateX(-2px); }
    20%, 80% { transform: translateX(4px); }
    30%, 50%, 70% { transform: translateX(-8px); }
    40%, 60% { transform: translateX(8px); }
  }
</style>
