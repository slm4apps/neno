<script>
  import { flip } from 'svelte/animate';
  import { fly, fade, scale } from 'svelte/transition';
  import { cubicOut, backOut } from 'svelte/easing';
  import Background from '$kit/Background.svelte';
  import ThemeToggle from '$kit/ThemeToggle.svelte';
  import ProgressRing from '$kit/ProgressRing.svelte';
  import { burst } from '$kit/confetti.js';
  import sample from './sample.json';

  // The backend is a Neno program: GET/POST /api/todos, PUT/DELETE /api/todos/:id. Fields: id, title, done, created.
  async function api(method, path = '', body) {
    const res = await fetch('/api/todos' + path, {
      method,
      headers: { 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
    if (!res.ok) throw new Error(`${method} ${path || '/'} answered ${res.status}`);
    return res.status === 204 ? null : res.json();
  }

  let todos = $state([]);
  let loading = $state(true);
  let error = $state('');
  let draft = $state('');
  let filter = $state('all');
  let adding = $state(false);

  const filters = [
    { id: 'all', label: 'All' },
    { id: 'active', label: 'To do' },
    { id: 'done', label: 'Done' },
  ];
  const total = $derived(todos.length);
  const doneCount = $derived(todos.filter((t) => t.done).length);
  const ratio = $derived(total ? doneCount / total : 0);
  const shown = $derived(
    [...todos]
      .filter((t) => filter === 'all' || (filter === 'done') === !!t.done)
      .sort((a, b) => Number(!!a.done) - Number(!!b.done) || b.id - a.id),
  );
  const filterIndex = $derived(filters.findIndex((f) => f.id === filter));

  const hour = new Date().getHours();
  const greeting = hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening';
  const today = new Date().toLocaleDateString(undefined, { weekday: 'long', day: 'numeric', month: 'long' });

  function ago(iso) {
    const s = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
    if (!isFinite(s)) return '';
    if (s < 60) return 'just now';
    if (s < 3600) return Math.floor(s / 60) + ' min ago';
    if (s < 86400) return Math.floor(s / 3600) + ' h ago';
    return Math.floor(s / 86400) + ' d ago';
  }

  async function run(fn) {
    error = '';
    try { return await fn(); } catch (e) { error = e.message; }
  }

  async function load() {
    loading = true;
    await run(async () => { todos = await api('GET'); });
    loading = false;
  }

  async function add(e) {
    e.preventDefault();
    const title = draft.trim();
    if (!title || adding) return;
    adding = true;
    await run(async () => {
      const t = await api('POST', '', { title });
      todos = [t, ...todos];
      draft = '';
      filter = filter === 'done' ? 'all' : filter;
    });
    adding = false;
  }

  async function toggle(t, ev) {
    const makeDone = !t.done;
    await run(async () => {
      const updated = await api('PUT', '/' + t.id, { done: makeDone });
      todos = todos.map((x) => (x.id === t.id ? { ...x, ...updated } : x));
      if (makeDone) {
        const r = ev.currentTarget.getBoundingClientRect();
        burst(r.left + r.width / 2, r.top + r.height / 2);
      }
    });
  }

  async function remove(t) {
    await run(async () => {
      await api('DELETE', '/' + t.id);
      todos = todos.filter((x) => x.id !== t.id);
    });
  }

  let seeding = $state(false);
  async function loadSample() {
    seeding = true;
    await run(async () => {
      for (const item of [...sample].reverse()) {
        const t = await api('POST', '', { title: item.title });
        todos = [{ ...t, done: false }, ...todos];
        if (item.done) { const u = await api('PUT', '/' + t.id, { done: true }); todos = todos.map((x) => (x.id === t.id ? { ...x, ...u } : x)); }
      }
    });
    seeding = false;
  }

  async function clearDone() {
    for (const t of todos.filter((x) => x.done)) await remove(t);
  }

  $effect(() => { load(); });

  const empty = {
    all: ['Nothing here yet', 'Add your first task above. It is saved by the Neno program behind this page.'],
    active: ['All clear', 'Every task is done. Enjoy the quiet.'],
    done: ['Nothing finished yet', 'Tick a task and it lands here, with a little confetti.'],
  };
</script>

<Background />

<main class="mx-auto flex min-h-screen w-full max-w-xl flex-col px-4 pb-16 pt-8 sm:pt-14">
  <header class="mb-6 flex items-center justify-between" in:fly={{ y: -16, duration: 600, easing: cubicOut }}>
    <div class="flex items-center gap-3">
      <span class="grid h-11 w-11 place-items-center rounded-2xl bg-brand-500 text-white shadow-glow">
        <svg viewBox="0 0 24 24" class="h-6 w-6" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7" /></svg>
      </span>
      <span class="font-display text-2xl font-bold tracking-tight">Daily</span>
    </div>
    <ThemeToggle />
  </header>

  <section class="mb-5 flex items-center gap-5 rounded-[var(--radius-card)] border border-[var(--line)] bg-[var(--surface)] p-5 shadow-glow backdrop-blur-xl"
           in:fly={{ y: 24, duration: 700, delay: 100, easing: cubicOut }}>
    <ProgressRing value={ratio} />
    <div class="min-w-0">
      <p class="text-sm font-medium text-[var(--muted)]">{today}</p>
      <h1 class="font-display text-2xl font-bold leading-tight sm:text-3xl">{greeting}.</h1>
      <p class="mt-1 text-sm text-[var(--muted)]" aria-live="polite">
        {#if total === 0}Start with one small thing.{:else if doneCount === total}Everything is done. Well played.{:else}{doneCount} of {total} done, {total - doneCount} to go.{/if}
      </p>
    </div>
  </section>

  <form onsubmit={add} class="group mb-4 flex items-center gap-2 rounded-2xl border border-[var(--line)] bg-[var(--surface-strong)] p-2 pl-4 shadow-sm transition focus-within:border-brand-300 focus-within:shadow-glow"
        in:fly={{ y: 24, duration: 700, delay: 180, easing: cubicOut }}>
    <input bind:value={draft} placeholder="What needs doing?" aria-label="New task" maxlength="140" autocomplete="off"
           class="min-w-0 flex-1 bg-transparent py-2 text-base outline-none placeholder:text-[var(--muted)]" />
    <button type="submit" disabled={!draft.trim() || adding}
            class="rounded-xl bg-brand-600 px-5 py-2.5 text-sm font-semibold text-white shadow-md transition enabled:hover:-translate-y-0.5 enabled:hover:bg-brand-500 enabled:active:scale-95 disabled:opacity-40">
      {adding ? 'Adding' : 'Add'}
    </button>
  </form>

  <div class="relative mb-4 grid grid-cols-3 rounded-2xl border border-[var(--line)] bg-[var(--surface)] p-1 backdrop-blur"
       role="tablist" aria-label="Filter tasks" in:fly={{ y: 24, duration: 700, delay: 240, easing: cubicOut }}>
    <span class="absolute inset-y-1 left-1 w-[calc((100%-0.5rem)/3)] rounded-xl bg-[var(--surface-strong)] shadow transition-transform duration-500 ease-spring"
          style="transform: translateX({filterIndex * 100}%)"></span>
    {#each filters as f}
      <button type="button" role="tab" aria-selected={filter === f.id} onclick={() => (filter = f.id)}
              class="relative z-10 rounded-xl py-2 text-sm font-semibold transition {filter === f.id ? 'text-brand-600 dark:text-brand-300' : 'text-[var(--muted)] hover:text-[var(--text)]'}">
        {f.label}
        <span class="ml-1 text-xs tabular-nums opacity-70">{f.id === 'all' ? total : f.id === 'done' ? doneCount : total - doneCount}</span>
      </button>
    {/each}
  </div>

  {#if error}
    <div class="mb-3 flex items-center justify-between gap-3 rounded-2xl border border-peach/50 bg-peach/15 px-4 py-3 text-sm" role="alert" transition:fly={{ y: -8, duration: 250 }}>
      <span>Something went wrong: {error}</span>
      <button type="button" onclick={load} class="rounded-lg px-3 py-1 font-semibold underline underline-offset-4 hover:bg-peach/20">Retry</button>
    </div>
  {/if}

  {#if loading}
    <ul class="space-y-3" aria-busy="true">
      {#each [0, 1, 2] as i}
        <li class="h-[4.25rem] rounded-2xl border border-[var(--line)] bg-[linear-gradient(90deg,var(--surface),var(--surface-strong),var(--surface))] bg-[length:200%_100%] animate-shimmer"></li>
      {/each}
    </ul>
  {:else if shown.length === 0}
    <div class="grid place-items-center rounded-[var(--radius-card)] border border-dashed border-[var(--line)] px-6 py-12 text-center" in:fade={{ duration: 400 }}>
      <svg viewBox="0 0 120 100" class="mb-4 h-24 w-28" fill="none" aria-hidden="true">
        <rect x="22" y="14" width="76" height="72" rx="14" fill="var(--surface-strong)" stroke="var(--line)" stroke-width="2" />
        <path d="M38 38h44M38 52h30M38 66h38" stroke="var(--color-brand-300)" stroke-width="5" stroke-linecap="round" />
        <circle cx="92" cy="22" r="13" fill="var(--color-mint)" /><path d="M86 22l4.5 4.5L99 17" stroke="#fff" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round" />
      </svg>
      <h2 class="font-display text-xl font-bold">{empty[filter][0]}</h2>
      <p class="mt-1 max-w-xs text-sm text-[var(--muted)]">{empty[filter][1]}</p>
      {#if filter === 'all'}<button type="button" data-testid="load-sample" onclick={loadSample} disabled={seeding} class="mt-5 rounded-xl border border-[var(--line)] bg-[var(--surface-strong)] px-5 py-2.5 text-sm font-semibold shadow transition hover:-translate-y-0.5 active:scale-95 disabled:opacity-50">{seeding ? 'Adding…' : 'Fill with sample tasks'}</button>{/if}
    </div>
  {:else}
    <ul class="space-y-3">
      {#each shown as t (t.id)}
        <li animate:flip={{ duration: 350, easing: cubicOut }}
            in:fly={{ y: 18, duration: 380, easing: backOut }} out:fly={{ x: 80, duration: 260, easing: cubicOut }}
            class="group flex items-center gap-4 rounded-2xl border border-[var(--line)] bg-[var(--surface)] px-4 py-3.5 backdrop-blur transition hover:-translate-y-0.5 hover:bg-[var(--surface-strong)] hover:shadow-lg">
          <button type="button" role="checkbox" aria-checked={!!t.done} aria-label="{t.done ? 'Mark as not done' : 'Mark as done'}: {t.title}" onclick={(e) => toggle(t, e)}
                  class="grid h-7 w-7 shrink-0 place-items-center rounded-full border-2 transition duration-300 active:scale-90 {t.done ? 'border-transparent bg-gradient-to-br from-brand-500 to-mint shadow-glow' : 'border-brand-300 hover:border-brand-500'}">
            <svg viewBox="0 0 24 24" class="h-4 w-4 text-white" fill="none" stroke="currentColor" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"
                 style="stroke-dasharray: 24; stroke-dashoffset: {t.done ? 0 : 24}; transition: stroke-dashoffset 0.35s ease 0.08s">
              <path d="M5 12.5l4.5 4.5L19 7" />
            </svg>
          </button>
          <div class="min-w-0 flex-1">
            <p class="truncate text-[0.95rem] font-medium transition {t.done ? 'text-[var(--muted)] line-through decoration-brand-300 decoration-2' : ''}">{t.title}</p>
            <p class="text-xs text-[var(--muted)]">{ago(t.created)}</p>
          </div>
          <button type="button" onclick={() => remove(t)} aria-label="Delete: {t.title}"
                  class="grid h-9 w-9 place-items-center rounded-xl text-[var(--muted)] opacity-100 transition hover:bg-peach/20 hover:text-peach focus-visible:opacity-100 sm:opacity-0 sm:group-hover:opacity-100">
            <svg viewBox="0 0 24 24" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3" /></svg>
          </button>
        </li>
      {/each}
    </ul>

    {#if doneCount > 0 && filter !== 'active'}
      <div class="mt-4 text-center" transition:fade={{ duration: 200 }}>
        <button type="button" onclick={clearDone} class="rounded-xl px-4 py-2 text-sm font-semibold text-[var(--muted)] transition hover:bg-[var(--surface)] hover:text-[var(--text)]">
          Clear {doneCount} done
        </button>
      </div>
    {/if}
  {/if}

  <footer class="mt-auto pt-10 text-center text-sm text-[var(--text)]/65">
    This page and its API are served by one program, written in plain English and compiled by Neno.
  </footer>
</main>
