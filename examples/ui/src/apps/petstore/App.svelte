<script>
  import { flip } from 'svelte/animate';
  import { fly, fade, scale } from 'svelte/transition';
  import { cubicOut, backOut } from 'svelte/easing';
  import Background from '$kit/Background.svelte';
  import ThemeToggle from '$kit/ThemeToggle.svelte';
  import { burst } from '$kit/confetti.js';
  import PetFace from './PetFace.svelte';
  import sample from './sample.json';

  // Backend: a Neno program. /api/pets (GET with ?status=, POST), /api/pets/:id (GET, PUT {status}, DELETE), POST /api/orders {pet, quantity}.
  let pets = $state([]);
  let loading = $state(true);
  let filter = $state('all');
  let toast = $state('');

  let adding = $state(false);
  let form = $state({ name: '', category: '', price: '', status: 'available' });
  let formErrors = $state({});
  let saving = $state(false);

  let ordering = $state(null);
  let quantity = $state(1);
  let ordered = $state(false);
  let orderBusy = $state(false);

  const chips = [
    { id: 'all', label: 'All' },
    { id: 'available', label: 'Available' },
    { id: 'pending', label: 'Pending' },
    { id: 'sold', label: 'Sold' },
  ];
  const chipIndex = $derived(chips.findIndex((c) => c.id === filter));
  const shown = $derived(pets.filter((p) => filter === 'all' || p.status === filter));
  const palette = {
    dog: ['#ffb36b', '#ff7a45'], cat: ['#b3a0ff', '#7c5cff'], bird: ['#7be7ff', '#2aa9e0'], fish: ['#6af2c2', '#14b88a'],
    rabbit: ['#ffc2d9', '#ff6fa3'], hamster: ['#ffe08a', '#f2a900'],
  };
  const fallback = [['#c3b5ff', '#7c5cff'], ['#8fe9c8', '#14b88a'], ['#ffc09f', '#ff7a45'], ['#9ad9ff', '#2aa9e0']];
  function colours(p) {
    const key = (p.category || '').toLowerCase().trim();
    return palette[key] || fallback[(p.id || 0) % fallback.length];
  }
  const statusStyle = {
    available: 'bg-mint/20 text-emerald-700 dark:text-mint',
    pending: 'bg-[#ffd166]/25 text-amber-700 dark:text-[#ffd166]',
    sold: 'bg-peach/20 text-orange-700 dark:text-peach',
  };

  const dot = { available: 'bg-emerald-500', pending: 'bg-amber-500', sold: 'bg-rose-500' };

  // Favourites are kept in this browser only.
  let favs = $state({});
  try { favs = JSON.parse(localStorage.getItem('paws-favs') || '{}'); } catch (_) { /* private mode */ }
  function toggleFav(p, e) {
    favs[p.id] = !favs[p.id];
    try { localStorage.setItem('paws-favs', JSON.stringify(favs)); } catch (_) { /* private mode */ }
    if (favs[p.id]) { const r = e.currentTarget.getBoundingClientRect(); burst(r.left + r.width / 2, r.top + r.height / 2, 16); }
  }

  // Cards lean toward the pointer. Skipped for touch screens and reduced motion.
  function tilt(node) {
    if (matchMedia('(prefers-reduced-motion: reduce), (pointer: coarse)').matches) return;
    const move = (e) => {
      const r = node.getBoundingClientRect();
      const x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.height;
      node.style.setProperty('--ry', (x - 0.5) * 12 + 'deg');
      node.style.setProperty('--rx', (0.5 - y) * 12 + 'deg');
      node.style.setProperty('--mx', x * 100 + '%');
      node.style.setProperty('--my', y * 100 + '%');
    };
    const leave = () => { node.style.setProperty('--rx', '0deg'); node.style.setProperty('--ry', '0deg'); };
    node.addEventListener('pointermove', move);
    node.addEventListener('pointerleave', leave);
    return { destroy() { node.removeEventListener('pointermove', move); node.removeEventListener('pointerleave', leave); } };
  }
  const money = (n) => new Intl.NumberFormat(undefined, { style: 'currency', currency: 'USD', maximumFractionDigits: 0 }).format(n || 0);

  async function api(method, path, data) {
    const res = await fetch('/api' + path, { method, headers: data ? { 'Content-Type': 'application/json' } : {}, body: data ? JSON.stringify(data) : undefined });
    if (res.status === 422) {
      const j = await res.json().catch(() => ({}));
      const e = new Error('invalid'); e.fields = j.errors || {}; throw e;
    }
    if (!res.ok) throw new Error(`${method} ${path} answered ${res.status}`);
    return res.status === 204 ? null : res.json();
  }

  async function load() {
    try { pets = await api('GET', '/pets'); } catch (e) { toast = e.message; }
    loading = false;
  }

  let seeding = $state(false);
  async function loadSample() {
    seeding = true;
    try { for (const item of sample) { const pet = await api('POST', '/pets', item); pets = [...pets, pet]; } } catch (e) { toast = e.message; }
    seeding = false;
  }

  function openAdd() { form = { name: '', category: '', price: '', status: 'available' }; formErrors = {}; adding = true; }

  async function save(e) {
    e.preventDefault();
    formErrors = {};
    if (!form.name.trim()) { formErrors = { name: 'Give the pet a name.' }; return; }
    saving = true;
    try {
      const pet = await api('POST', '/pets', { name: form.name.trim(), category: form.category.trim(), status: form.status, price: Number(form.price) || 0 });
      pets = [...pets, pet];
      adding = false;
    } catch (err) {
      if (err.fields) formErrors = Object.fromEntries(Object.entries(err.fields).map(([k, v]) => [k, v]));
      else toast = err.message;
    }
    saving = false;
  }

  async function remove(p) {
    try { await api('DELETE', '/pets/' + p.id); pets = pets.filter((x) => x.id !== p.id); } catch (e) { toast = e.message; }
  }

  function startOrder(p) { ordering = p; quantity = 1; ordered = false; }

  async function confirmOrder(e) {
    orderBusy = true;
    try {
      await api('POST', '/orders', { pet: ordering.id, quantity });
      const updated = await api('PUT', '/pets/' + ordering.id, { status: 'pending' });
      pets = pets.map((x) => (x.id === ordering.id ? { ...x, ...updated } : x));
      ordered = true;
      const r = e.currentTarget.getBoundingClientRect();
      burst(r.left + r.width / 2, r.top, 34);
    } catch (err) { toast = err.message; }
    orderBusy = false;
  }

  function onKey(e) { if (e.key === 'Escape') { adding = false; ordering = null; } }

  $effect(() => { load(); });
  $effect(() => {
    if (!toast) return;
    const t = setTimeout(() => (toast = ''), 4500);
    return () => clearTimeout(t);
  });
</script>

<svelte:window onkeydown={onKey} />
<Background />

<main class="mx-auto flex min-h-screen w-full max-w-5xl flex-col px-4 pb-16 pt-8 sm:pt-14">
  <header class="mb-8 flex items-center justify-between" in:fly={{ y: -16, duration: 600, easing: cubicOut }}>
    <div class="flex items-center gap-3">
      <span class="grid h-11 w-11 place-items-center rounded-2xl bg-brand-500 text-white shadow-glow">
        <svg viewBox="0 0 24 24" class="h-6 w-6" fill="currentColor"><ellipse cx="12" cy="16.5" rx="5" ry="4" /><circle cx="5.5" cy="11" r="2" /><circle cx="9.5" cy="6.5" r="2" /><circle cx="14.5" cy="6.5" r="2" /><circle cx="18.5" cy="11" r="2" /></svg>
      </span>
      <span class="font-display text-2xl font-bold tracking-tight">Paws</span>
    </div>
    <div class="flex items-center gap-2">
      <button type="button" data-testid="add-pet" onclick={openAdd}
              class="rounded-xl bg-brand-600 px-5 py-2.5 text-sm font-semibold text-white shadow-md transition hover:-translate-y-0.5 hover:bg-brand-500 active:scale-95">Add a pet</button>
      <ThemeToggle />
    </div>
  </header>

  <section class="mb-8 overflow-hidden rounded-[var(--radius-card)] border border-[var(--line)] bg-gradient-to-br from-brand-500/20 via-sky/15 to-mint/20 p-7 backdrop-blur-xl sm:p-10" in:fly={{ y: 24, duration: 700, delay: 100, easing: cubicOut }}>
    <h1 class="font-display text-4xl font-bold leading-[1.05] sm:text-5xl">Find a friend<br />for <span class="bg-gradient-to-r from-brand-500 to-peach bg-clip-text text-transparent">life</span>.</h1>
    <p class="mt-3 max-w-md text-[var(--muted)]">Browse the pets, order one, or list your own. The shop, its stock and its orders live in one small program written in English.</p>
  </section>

  <div class="relative mb-6 grid w-full max-w-md grid-cols-4 rounded-2xl border border-[var(--line)] bg-[var(--surface)] p-1 backdrop-blur" role="tablist" aria-label="Filter pets" in:fly={{ y: 24, duration: 700, delay: 180, easing: cubicOut }}>
    <span class="absolute inset-y-1 left-1 w-[calc((100%-0.5rem)/4)] rounded-xl bg-[var(--surface-strong)] shadow transition-transform duration-500 ease-spring" style="transform: translateX({chipIndex * 100}%)"></span>
    {#each chips as c}
      <button type="button" role="tab" data-testid="filter-{c.id}" aria-selected={filter === c.id} onclick={() => (filter = c.id)}
              class="relative z-10 rounded-xl py-2 text-sm font-semibold transition {filter === c.id ? 'text-brand-600 dark:text-brand-300' : 'text-[var(--muted)] hover:text-[var(--text)]'}">{c.label}</button>
    {/each}
  </div>

  {#if loading}
    <div class="grid gap-5 sm:grid-cols-2 lg:grid-cols-3" aria-busy="true">
      {#each [0, 1, 2] as i}
        <div class="h-72 rounded-3xl border border-[var(--line)] bg-[linear-gradient(90deg,var(--surface),var(--surface-strong),var(--surface))] bg-[length:200%_100%] animate-shimmer"></div>
      {/each}
    </div>
  {:else if shown.length === 0}
    <div class="grid place-items-center rounded-[var(--radius-card)] border border-dashed border-[var(--line)] px-6 py-16 text-center" in:fade={{ duration: 400 }}>
      <svg viewBox="0 0 120 100" class="mb-4 h-24 w-28" fill="none" aria-hidden="true">
        <ellipse cx="60" cy="66" rx="28" ry="22" fill="var(--surface-strong)" stroke="var(--line)" stroke-width="2" />
        <circle cx="26" cy="42" r="10" fill="var(--color-brand-300)" /><circle cx="46" cy="22" r="10" fill="var(--color-mint)" />
        <circle cx="74" cy="22" r="10" fill="var(--color-peach)" /><circle cx="94" cy="42" r="10" fill="var(--color-sky)" />
      </svg>
      <h2 class="font-display text-xl font-bold">{filter === 'all' ? 'The shop is empty' : 'No ' + filter + ' pets'}</h2>
      <p class="mt-1 max-w-xs text-sm text-[var(--muted)]">{filter === 'all' ? 'Add the first pet with the button at the top.' : 'Try another filter.'}</p>
      {#if filter === 'all'}<button type="button" data-testid="load-sample" onclick={loadSample} disabled={seeding} class="mt-5 rounded-xl border border-[var(--line)] bg-[var(--surface-strong)] px-5 py-2.5 text-sm font-semibold shadow transition hover:-translate-y-0.5 active:scale-95 disabled:opacity-50">{seeding ? 'Adding…' : 'Meet the sample pets'}</button>{/if}
    </div>
  {:else}
    <ul class="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
      {#each shown as p (p.id)}
        {@const c = colours(p)}
        <li data-testid="pet" animate:flip={{ duration: 350, easing: cubicOut }} in:scale={{ start: 0.9, duration: 420, easing: backOut }} out:scale={{ start: 0.85, duration: 240 }}>
          <div use:tilt class="card group relative rounded-3xl border border-[var(--line)] bg-[var(--surface-strong)] shadow-lg transition-shadow duration-300 hover:shadow-2xl">
            <span class="shine pointer-events-none absolute inset-0 z-20 rounded-3xl opacity-0 transition-opacity duration-300 group-hover:opacity-100"></span>
            <div class="relative h-48 overflow-hidden rounded-t-3xl" style="background: radial-gradient(circle at 30% 20%, {c[0]}, {c[1]})">
              <span class="absolute -right-8 -top-10 h-36 w-36 rounded-full bg-white/20"></span>
              <span class="absolute -bottom-12 -left-10 h-40 w-40 rounded-full bg-white/15"></span>
              <svg viewBox="0 0 24 24" class="absolute left-6 top-14 h-5 w-5 animate-float-slow text-white/70" fill="currentColor" aria-hidden="true"><path d="M12 21s-7-4.5-9.5-9A5.5 5.5 0 0 1 12 6a5.5 5.5 0 0 1 9.5 6c-2.5 4.5-9.5 9-9.5 9z" /></svg>
              <svg viewBox="0 0 24 24" class="absolute right-10 top-20 h-4 w-4 animate-float text-white/80" fill="currentColor" aria-hidden="true"><path d="M12 2l2.2 6.8L21 11l-6.8 2.2L12 20l-2.2-6.8L3 11l6.8-2.2z" /></svg>
              <svg viewBox="0 0 24 24" class="absolute bottom-6 left-1/4 h-6 w-6 animate-float text-white/50" fill="currentColor" aria-hidden="true"><ellipse cx="12" cy="16" rx="5" ry="4" /><circle cx="5.5" cy="11" r="2" /><circle cx="9.5" cy="6.5" r="2" /><circle cx="14.5" cy="6.5" r="2" /><circle cx="18.5" cy="11" r="2" /></svg>
              <div class="absolute inset-x-0 bottom-3 mx-auto h-36 w-36 transition duration-500 group-hover:scale-110 group-hover:-rotate-3">
                <div class="bob h-full w-full"><PetFace category={p.category} name={p.name} accent={c[0]} accent2={c[1]} /></div>
              </div>
              <span class="absolute left-4 top-4 z-10 flex items-center gap-1.5 rounded-full bg-white/85 px-3 py-1 text-xs font-extrabold uppercase tracking-wider text-[#2a1020] shadow backdrop-blur-md">
                <span class="relative flex h-2 w-2"><span class="absolute inline-flex h-full w-full rounded-full {dot[p.status] || 'bg-slate-400'} {p.status === 'available' ? 'animate-ping' : ''} opacity-70"></span><span class="relative inline-flex h-2 w-2 rounded-full {dot[p.status] || 'bg-slate-400'}"></span></span>
                {p.status}
              </span>
              <button type="button" onclick={(e) => toggleFav(p, e)} aria-pressed={!!favs[p.id]} aria-label="{favs[p.id] ? 'Remove from' : 'Add to'} favourites: {p.name}"
                      class="absolute right-4 top-4 z-10 grid h-10 w-10 place-items-center rounded-full bg-white/85 shadow backdrop-blur-md transition hover:scale-110 active:scale-90">
                <svg viewBox="0 0 24 24" class="h-5 w-5 transition duration-300 {favs[p.id] ? 'scale-110 text-[#ff3b6b]' : 'text-[#8a5a73]'}" fill={favs[p.id] ? 'currentColor' : 'none'} stroke="currentColor" stroke-width="2.2" stroke-linejoin="round"><path d="M12 21s-7-4.5-9.5-9A5.5 5.5 0 0 1 12 6a5.5 5.5 0 0 1 9.5 6c-2.5 4.5-9.5 9-9.5 9z" /></svg>
              </button>
            </div>
            <span class="sticker absolute right-4 top-[10.9rem] z-10 rounded-2xl bg-gradient-to-br from-brand-500 to-peach px-3.5 py-1.5 font-display text-xl font-extrabold text-white shadow-lg ring-4 ring-[var(--surface-strong)]">{money(p.price)}</span>
            <div class="p-5 pt-6">
              <h3 data-testid="pet-name" class="truncate pr-24 font-display text-2xl font-extrabold leading-tight">{p.name}</h3>
              <div class="mt-1.5 flex items-center gap-2 text-sm">
                <span class="rounded-full bg-brand-500/15 px-3 py-0.5 font-semibold capitalize text-brand-600 dark:text-brand-300">{p.category || 'pet'}</span>
                <span class="text-[var(--muted)]">No. {String(p.id).padStart(3, '0')}</span>
              </div>
              <div class="mt-4 flex gap-2">
                <button type="button" data-testid="order" disabled={p.status !== 'available'} onclick={() => startOrder(p)}
                        class="order relative flex-1 overflow-hidden rounded-2xl bg-gradient-to-r from-brand-600 to-brand-500 py-3 text-sm font-extrabold text-white shadow-md transition enabled:hover:-translate-y-0.5 enabled:hover:shadow-glow enabled:active:scale-95 disabled:bg-none disabled:bg-[var(--line)] disabled:text-[var(--muted)]">
                  {p.status === 'available' ? 'Take me home' : p.status === 'pending' ? 'Reserved for someone' : 'Found a home'}
                </button>
                <button type="button" data-testid="pet-delete" onclick={() => remove(p)} aria-label="Remove {p.name}"
                        class="grid h-12 w-12 place-items-center rounded-2xl text-[var(--muted)] transition hover:bg-peach/20 hover:text-peach">
                  <svg viewBox="0 0 24 24" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3" /></svg>
                </button>
              </div>
            </div>
          </div>
        </li>
      {/each}
    </ul>
  {/if}

  <footer class="mt-auto pt-12 text-center text-sm text-[var(--text)]/65">
    This page and its API are served by one program, written in plain English and compiled by Neno.
  </footer>
</main>

{#if adding}
  <div class="fixed inset-0 z-40 grid place-items-center bg-black/45 p-4 backdrop-blur-sm" role="presentation" onclick={(e) => e.target === e.currentTarget && (adding = false)} transition:fade={{ duration: 200 }}>
    <form role="dialog" aria-modal="true" aria-label="Add a pet" onsubmit={save} novalidate
          class="w-full max-w-md space-y-4 rounded-[var(--radius-card)] border border-[var(--line)] bg-[var(--surface-strong)] p-6 shadow-2xl" transition:fly={{ y: 40, duration: 350, easing: backOut }}>
      <h2 class="font-display text-2xl font-bold">Add a pet</h2>
      <label class="block"><span class="mb-1 block text-sm font-medium">Name</span>
        <input id="pet-name" bind:value={form.name} autocomplete="off" class="w-full rounded-xl border border-[var(--line)] bg-transparent px-4 py-3 outline-none focus:border-brand-300" />
        {#if formErrors.name}<span class="mt-1 block text-sm text-peach" role="alert">{formErrors.name}</span>{/if}</label>
      <div class="grid grid-cols-2 gap-3">
        <label class="block"><span class="mb-1 block text-sm font-medium">Category</span>
          <input id="pet-category" bind:value={form.category} placeholder="dog, cat, bird…" autocomplete="off" class="w-full rounded-xl border border-[var(--line)] bg-transparent px-4 py-3 outline-none focus:border-brand-300" /></label>
        <label class="block"><span class="mb-1 block text-sm font-medium">Price (USD)</span>
          <input id="pet-price" type="number" min="0" bind:value={form.price} class="w-full rounded-xl border border-[var(--line)] bg-transparent px-4 py-3 outline-none focus:border-brand-300" /></label>
      </div>
      <label class="block"><span class="mb-1 block text-sm font-medium">Status</span>
        <select id="pet-status" bind:value={form.status} class="w-full rounded-xl border border-[var(--line)] bg-[var(--surface-strong)] px-4 py-3 outline-none focus:border-brand-300">
          <option value="available">Available</option><option value="pending">Pending</option><option value="sold">Sold</option>
        </select>
        {#if formErrors.status}<span class="mt-1 block text-sm text-peach" role="alert">Status {formErrors.status}</span>{/if}</label>
      <div class="flex justify-end gap-2 pt-2">
        <button type="button" onclick={() => (adding = false)} class="rounded-xl px-4 py-2.5 text-sm font-semibold text-[var(--muted)] hover:bg-[var(--surface)]">Cancel</button>
        <button type="submit" data-testid="pet-save" disabled={saving} class="rounded-xl bg-brand-600 px-6 py-2.5 text-sm font-semibold text-white shadow-md transition hover:bg-brand-500 active:scale-95 disabled:opacity-60">{saving ? 'Saving' : 'Add pet'}</button>
      </div>
    </form>
  </div>
{/if}

{#if ordering}
  <div class="fixed inset-0 z-40 grid place-items-end bg-black/45 backdrop-blur-sm sm:place-items-center sm:p-4" role="presentation" onclick={(e) => e.target === e.currentTarget && (ordering = null)} transition:fade={{ duration: 200 }}>
    <div role="dialog" aria-modal="true" aria-label="Order {ordering.name}"
         class="w-full max-w-sm space-y-5 rounded-t-[var(--radius-card)] border border-[var(--line)] bg-[var(--surface-strong)] p-6 shadow-2xl sm:rounded-[var(--radius-card)]" transition:fly={{ y: 80, duration: 350, easing: cubicOut }}>
      {#if !ordered}
        <div>
          <h2 class="font-display text-2xl font-bold">Order {ordering.name}</h2>
          <p class="text-sm text-[var(--muted)]">{money(ordering.price)} each. The pet is reserved for you as soon as you confirm.</p>
        </div>
        <div class="flex items-center justify-between rounded-2xl border border-[var(--line)] p-3">
          <span class="pl-2 text-sm font-medium">Quantity</span>
          <div class="flex items-center gap-3">
            <button type="button" aria-label="Fewer" onclick={() => (quantity = Math.max(1, quantity - 1))} class="grid h-9 w-9 place-items-center rounded-xl bg-[var(--surface)] text-lg font-bold transition active:scale-90">−</button>
            <span class="w-6 text-center text-lg font-bold tabular-nums" aria-live="polite">{quantity}</span>
            <button type="button" aria-label="More" onclick={() => (quantity = Math.min(9, quantity + 1))} class="grid h-9 w-9 place-items-center rounded-xl bg-[var(--surface)] text-lg font-bold transition active:scale-90">+</button>
          </div>
        </div>
        <div class="flex items-center justify-between text-lg font-bold"><span>Total</span><span class="font-display">{money(ordering.price * quantity)}</span></div>
        <div class="flex gap-2">
          <button type="button" onclick={() => (ordering = null)} class="rounded-xl px-4 py-3 text-sm font-semibold text-[var(--muted)] hover:bg-[var(--surface)]">Cancel</button>
          <button type="button" data-testid="order-confirm" disabled={orderBusy} onclick={confirmOrder}
                  class="flex-1 rounded-xl bg-brand-600 py-3 font-semibold text-white shadow-md transition hover:-translate-y-0.5 hover:bg-brand-500 active:scale-95 disabled:opacity-60">{orderBusy ? 'Ordering…' : 'Confirm order'}</button>
        </div>
      {:else}
        <div class="py-4 text-center" in:scale={{ start: 0.8, duration: 450, easing: backOut }}>
          <span class="mx-auto mb-4 grid h-16 w-16 place-items-center rounded-full bg-gradient-to-br from-brand-500 to-mint text-white shadow-glow">
            <svg viewBox="0 0 24 24" class="h-8 w-8" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7" /></svg>
          </span>
          <h2 data-testid="order-done" class="font-display text-2xl font-bold">{ordering.name} is yours</h2>
          <p class="mt-1 text-sm text-[var(--muted)]">Your order is placed and the pet is reserved.</p>
          <button type="button" onclick={() => (ordering = null)} class="mt-5 rounded-xl bg-brand-600 px-8 py-3 font-semibold text-white shadow-md transition hover:bg-brand-500 active:scale-95">Done</button>
        </div>
      {/if}
    </div>
  </div>
{/if}

{#if toast}
  <div class="fixed inset-x-4 bottom-6 z-50 mx-auto max-w-sm rounded-2xl border border-peach/50 bg-[var(--surface-strong)] px-4 py-3 text-sm shadow-xl" role="alert" transition:fly={{ y: 20, duration: 250 }}>{toast}</div>
{/if}

<style>
  .card { transform: perspective(900px) rotateX(var(--rx, 0deg)) rotateY(var(--ry, 0deg)); transition: transform 0.18s ease-out, box-shadow 0.3s; transform-style: preserve-3d; }
  .shine { background: radial-gradient(circle at var(--mx, 50%) var(--my, 0%), rgb(255 255 255 / 0.28), transparent 55%); }
  .bob { animation: bob 3.2s ease-in-out infinite; }
  .sticker { transform: rotate(-6deg); transition: transform 0.4s cubic-bezier(0.34, 1.56, 0.64, 1); }
  .card:hover .sticker { transform: rotate(4deg) scale(1.1); }
  .order::after { content: ''; position: absolute; inset: 0; background: linear-gradient(110deg, transparent 30%, rgb(255 255 255 / 0.35) 50%, transparent 70%); transform: translateX(-120%); }
  .order:enabled:hover::after { transform: translateX(120%); transition: transform 0.7s ease; }
  @keyframes bob { 0%, 100% { transform: translateY(0); } 50% { transform: translateY(-6px); } }
</style>
