<script>
  import { flip } from 'svelte/animate';
  import { fly, fade, scale, slide } from 'svelte/transition';
  import { cubicOut, backOut } from 'svelte/easing';
  import Background from '$kit/Background.svelte';
  import ThemeToggle from '$kit/ThemeToggle.svelte';
  import demo from './demo.json';

  // Backend: a Neno program. POST /api/signup, POST /api/login (answers with a token), GET/POST /api/notes, DELETE /api/notes/:id.
  let token = $state(null);
  try { token = sessionStorage.getItem('token'); } catch (_) { /* private mode */ }

  let mode = $state('login');
  let email = $state('');
  let password = $state('');
  let authError = $state('');
  let authBusy = $state(false);

  let notes = $state([]);
  let loading = $state(false);
  let title = $state('');
  let text = $state('');
  let open = $state(false);
  let saving = $state(false);
  let toast = $state('');

  const colours = ['#7c5cff', '#2ee6a6', '#ff8a65', '#4cc9ff', '#ffd166', '#ff5d8f'];
  const tint = (n) => colours[n.id % colours.length];

  async function api(method, path, data) {
    const headers = {};
    if (data) headers['Content-Type'] = 'application/json';
    if (token) headers.Authorization = 'Bearer ' + token;
    const res = await fetch('/api' + path, { method, headers, body: data ? JSON.stringify(data) : undefined });
    if (res.status === 401 && token) { logout(); throw new Error('Please log in again.'); }
    if (!res.ok) {
      const raw = (await res.text()).trim();
      let err = raw;
      try { err = JSON.parse(raw); } catch (_) { /* plain text answer */ }
      if (typeof err === 'string' && err) throw new Error(err);
      if (err && err.errors) throw new Error(Object.keys(err.errors).map((k) => `${k} ${err.errors[k]}`).join(', '));
      throw new Error('The server answered ' + res.status + '.');
    }
    if (res.status === 204) return null;
    return (res.headers.get('Content-Type') || '').includes('json') ? res.json() : (await res.text()).trim();
  }

  function logout() {
    token = null;
    notes = [];
    try { sessionStorage.removeItem('token'); } catch (_) { /* private mode */ }
  }

  async function submitAuth(e) {
    e.preventDefault();
    authError = '';
    if (!email.includes('@')) { authError = 'Enter a valid email address.'; return; }
    if (password.length < 3) { authError = 'Choose a longer password.'; return; }
    authBusy = true;
    try {
      if (mode === 'signup') {
        await api('POST', '/signup', { email, password });
      }
      const t = await api('POST', '/login', { email, password });
      token = typeof t === 'string' ? t.replace(/^"|"$/g, '') : String(t);
      try { sessionStorage.setItem('token', token); } catch (_) { /* private mode */ }
      password = '';
    } catch (err) {
      authError = err.message || 'Something went wrong.';
    }
    authBusy = false;
  }

  // The demo account is made on first use, with a few real looking notes.
  async function tryDemo() {
    authError = ''; authBusy = true;
    try {
      let fresh = false;
      try { await api('POST', '/signup', { email: demo.email, password: demo.password }); fresh = true; } catch (_) { /* already exists */ }
      const t = await api('POST', '/login', { email: demo.email, password: demo.password });
      token = typeof t === 'string' ? t.replace(/^"|"$/g, '') : String(t);
      try { sessionStorage.setItem('token', token); } catch (_) { /* private mode */ }
      if (fresh) for (const n of [...demo.notes].reverse()) await api('POST', '/notes', n);
    } catch (err) { authError = err.message || 'Something went wrong.'; }
    authBusy = false;
  }

  async function load() {
    loading = true;
    try { notes = await api('GET', '/notes'); } catch (err) { toast = err.message; }
    loading = false;
  }

  async function add(e) {
    e.preventDefault();
    if (!title.trim() || saving) return;
    saving = true;
    try {
      const n = await api('POST', '/notes', { title: title.trim(), text: text.trim() });
      notes = [n, ...notes];
      title = ''; text = ''; open = false;
    } catch (err) { toast = err.message; }
    saving = false;
  }

  async function remove(n) {
    try { await api('DELETE', '/notes/' + n.id); notes = notes.filter((x) => x.id !== n.id); } catch (err) { toast = err.message; }
  }

  $effect(() => { if (token) load(); });
  $effect(() => {
    if (!toast) return;
    const t = setTimeout(() => (toast = ''), 4500);
    return () => clearTimeout(t);
  });
</script>

<Background />

<main class="mx-auto flex min-h-screen w-full max-w-3xl flex-col px-4 pb-16 pt-8 sm:pt-14">
  <header class="mb-8 flex items-center justify-between" in:fly={{ y: -16, duration: 600, easing: cubicOut }}>
    <div class="flex items-center gap-3">
      <span class="grid h-11 w-11 place-items-center rounded-2xl bg-brand-500 text-white shadow-glow">
        <svg viewBox="0 0 24 24" class="h-6 w-6" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 4h11l3 3v13H5zM9 11h6M9 15h6" /></svg>
      </span>
      <span class="font-display text-2xl font-bold tracking-tight">Jot</span>
    </div>
    <div class="flex items-center gap-2">
      {#if token}
        <button type="button" onclick={logout} data-testid="logout"
                class="rounded-xl border border-[var(--line)] bg-[var(--surface)] px-4 py-2.5 text-sm font-semibold backdrop-blur transition hover:-translate-y-0.5 active:scale-95" transition:fade={{ duration: 200 }}>Log out</button>
      {/if}
      <ThemeToggle />
    </div>
  </header>

  {#if !token}
    <section class="mx-auto w-full max-w-md" in:fly={{ y: 28, duration: 700, delay: 100, easing: cubicOut }}>
      <div class="mb-6 text-center">
        <h1 class="font-display text-4xl font-bold leading-tight sm:text-5xl">Your notes,<br /><span class="bg-gradient-to-r from-brand-500 to-sky bg-clip-text text-transparent">only yours</span>.</h1>
        <p class="mt-3 text-[var(--muted)]">Sign in to write notes. Each account sees its own and nobody else's.</p>
      </div>

      <div class="rounded-[var(--radius-card)] border border-[var(--line)] bg-[var(--surface)] p-5 shadow-glow backdrop-blur-xl">
        <div class="relative mb-5 grid grid-cols-2 rounded-2xl border border-[var(--line)] bg-[var(--surface)] p-1" role="tablist">
          <span class="absolute inset-y-1 left-1 w-[calc(50%-0.25rem)] rounded-xl bg-[var(--surface-strong)] shadow transition-transform duration-500 ease-spring"
                style="transform: translateX({mode === 'login' ? 0 : 100}%)"></span>
          {#each [['login', 'Log in'], ['signup', 'Sign up']] as [id, label]}
            <button type="button" role="tab" aria-selected={mode === id} onclick={() => { mode = id; authError = ''; }}
                    class="relative z-10 rounded-xl py-2 text-sm font-semibold transition {mode === id ? 'text-brand-600 dark:text-brand-300' : 'text-[var(--muted)]'}">{label}</button>
          {/each}
        </div>

        <form onsubmit={submitAuth} novalidate class="space-y-4">
          <label class="block">
            <span class="mb-1 block text-sm font-medium">Email</span>
            <input id="email" type="email" bind:value={email} autocomplete="email" placeholder="you@example.com"
                   class="w-full rounded-xl border border-[var(--line)] bg-[var(--surface-strong)] px-4 py-3 outline-none transition focus:border-brand-300 focus:shadow-glow" />
          </label>
          <label class="block">
            <span class="mb-1 block text-sm font-medium">Password</span>
            <input id="password" type="password" bind:value={password} autocomplete={mode === 'login' ? 'current-password' : 'new-password'} placeholder="At least 3 characters"
                   class="w-full rounded-xl border border-[var(--line)] bg-[var(--surface-strong)] px-4 py-3 outline-none transition focus:border-brand-300 focus:shadow-glow" />
          </label>
          <p class="min-h-5 text-sm text-peach" role="alert" aria-live="assertive" data-testid="auth-error">{authError}</p>
          {#key mode}
            <button type="submit" data-testid={mode} disabled={authBusy}
                    class="w-full rounded-xl bg-brand-600 py-3 font-semibold text-white shadow-md transition enabled:hover:-translate-y-0.5 enabled:hover:bg-brand-500 enabled:active:scale-[0.98] disabled:opacity-60" in:fade={{ duration: 200 }}>
              {authBusy ? 'One moment…' : mode === 'login' ? 'Log in' : 'Create account'}
            </button>
          {/key}
          <button type="button" data-testid="demo" onclick={tryDemo} disabled={authBusy}
                  class="w-full rounded-xl border border-[var(--line)] py-3 text-sm font-semibold text-[var(--muted)] transition hover:bg-[var(--surface-strong)] hover:text-[var(--text)] disabled:opacity-50">Or look around with a demo account</button>
        </form>
      </div>
    </section>
  {:else}
    <section in:fly={{ y: 24, duration: 600, easing: cubicOut }}>
      <form onsubmit={add} class="mb-8 overflow-hidden rounded-[var(--radius-card)] border border-[var(--line)] bg-[var(--surface-strong)] shadow-glow transition focus-within:border-brand-300">
        <input data-testid="note-title" bind:value={title} onfocus={() => (open = true)} placeholder="Take a note…" aria-label="Note title" maxlength="80" autocomplete="off"
               class="w-full bg-transparent px-5 py-4 text-lg font-semibold outline-none placeholder:font-normal placeholder:text-[var(--muted)]" />
        {#if open}
          <div transition:slide={{ duration: 300, easing: cubicOut }}>
            <textarea data-testid="note-text" bind:value={text} rows="3" placeholder="Write the details here" aria-label="Note text"
                      class="w-full resize-none bg-transparent px-5 pb-2 outline-none placeholder:text-[var(--muted)]"></textarea>
            <div class="flex justify-end gap-2 px-3 pb-3">
              <button type="button" onclick={() => { open = false; title = ''; text = ''; }} class="rounded-xl px-4 py-2 text-sm font-semibold text-[var(--muted)] transition hover:bg-[var(--surface)]">Cancel</button>
              <button type="submit" data-testid="note-add" disabled={!title.trim() || saving}
                      class="rounded-xl bg-brand-600 px-5 py-2 text-sm font-semibold text-white shadow-md transition enabled:hover:-translate-y-0.5 enabled:hover:bg-brand-500 enabled:active:scale-95 disabled:opacity-40">{saving ? 'Saving' : 'Save note'}</button>
            </div>
          </div>
        {/if}
      </form>

      {#if loading}
        <div class="grid gap-4 sm:grid-cols-2" aria-busy="true">
          {#each [0, 1, 2, 3] as i}
            <div class="h-36 rounded-3xl border border-[var(--line)] bg-[linear-gradient(90deg,var(--surface),var(--surface-strong),var(--surface))] bg-[length:200%_100%] animate-shimmer"></div>
          {/each}
        </div>
      {:else if notes.length === 0}
        <div class="grid place-items-center rounded-[var(--radius-card)] border border-dashed border-[var(--line)] px-6 py-14 text-center" in:fade={{ duration: 400 }}>
          <svg viewBox="0 0 120 100" class="mb-4 h-24 w-28" fill="none" aria-hidden="true">
            <rect x="26" y="16" width="62" height="74" rx="10" fill="var(--surface-strong)" stroke="var(--line)" stroke-width="2" transform="rotate(-6 57 53)" />
            <rect x="34" y="12" width="62" height="74" rx="10" fill="var(--surface-strong)" stroke="var(--line)" stroke-width="2" />
            <path d="M46 34h38M46 46h30M46 58h34" stroke="var(--color-brand-300)" stroke-width="5" stroke-linecap="round" />
            <circle cx="94" cy="80" r="13" fill="var(--color-peach)" /><path d="M94 74v12M88 80h12" stroke="#fff" stroke-width="3.2" stroke-linecap="round" />
          </svg>
          <h2 class="font-display text-xl font-bold">A blank page</h2>
          <p class="mt-1 max-w-xs text-sm text-[var(--muted)]">Click the box above and write your first note. It is stored by the Neno program behind this page.</p>
        </div>
      {:else}
        <ul class="grid gap-4 sm:grid-cols-2" aria-live="polite">
          {#each notes as n (n.id)}
            <li data-testid="note" animate:flip={{ duration: 350, easing: cubicOut }}
                in:scale={{ start: 0.9, duration: 420, easing: backOut }} out:scale={{ start: 0.85, duration: 240 }}
                class="group relative overflow-hidden rounded-3xl border border-[var(--line)] bg-[var(--surface)] p-5 pl-6 backdrop-blur transition hover:-translate-y-1 hover:bg-[var(--surface-strong)] hover:shadow-xl">
              <span class="absolute inset-y-4 left-0 w-1.5 rounded-r-full" style="background:{tint(n)}"></span>
              <h3 class="pr-9 font-display text-lg font-bold leading-snug">{n.title}</h3>
              {#if n.text}<p class="mt-2 whitespace-pre-line text-sm text-[var(--muted)]">{n.text}</p>{/if}
              <button type="button" data-testid="note-delete" onclick={() => remove(n)} aria-label="Delete note: {n.title}"
                      class="absolute right-3 top-3 grid h-9 w-9 place-items-center rounded-xl text-[var(--muted)] transition hover:bg-peach/20 hover:text-peach sm:opacity-0 sm:group-hover:opacity-100 focus-visible:opacity-100">
                <svg viewBox="0 0 24 24" class="h-5 w-5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3" /></svg>
              </button>
            </li>
          {/each}
        </ul>
      {/if}
    </section>
  {/if}

  {#if toast}
    <div class="fixed inset-x-4 bottom-6 z-50 mx-auto max-w-sm rounded-2xl border border-peach/50 bg-[var(--surface-strong)] px-4 py-3 text-sm shadow-xl" role="alert" transition:fly={{ y: 20, duration: 250 }}>{toast}</div>
  {/if}

  <footer class="mt-auto pt-10 text-center text-sm text-[var(--text)]/65">
    This page and its API are served by one program, written in plain English and compiled by Neno.
  </footer>
</main>
