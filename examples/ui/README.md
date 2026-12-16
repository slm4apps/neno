# Showcase pages

One Svelte 5 + Vite + Tailwind 4 project that builds the page of every example app. Each page is served by the Neno
program of that example (`serve the files in "public"`), next to its API. The built files are committed in the
example's `public` folder, so running an example needs no Node.

| App | Source | Output | Backend |
|---|---|---|---|
| Todo (Daily) | `src/apps/todo` | `../todo-ui/public` | `../todo-ui/todo.neno` |
| Notes (Jot) | `src/apps/notes` | `../notes-ui/public` | `../notes-ui/notes.neno` |
| Link shortener (Snip) | `src/apps/shortener` | `../shortener-ui/public` | `../shortener-ui/shortener.neno` |
| Pet store (Paws) | `src/apps/petstore` | `../petstore-ui/public` | `../petstore-ui/petstore.neno` |

Shared parts are in `src/kit` (theme tokens, animated background, theme toggle, progress ring, confetti).

Build one page: `APP=todo node build.mjs todo` (or `node build.mjs` for all). Develop with the Neno program running on
port 8090: `APP=todo npx vite` (the dev server proxies `/api`). Then open the matching `-ui` example in a browser to check the built page.
