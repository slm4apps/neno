import { defineConfig } from 'vite';
import { svelte } from '@sveltejs/vite-plugin-svelte';
import tailwindcss from '@tailwindcss/vite';
import { fileURLToPath } from 'node:url';

// APP picks the page to build: src/apps/<APP> -> examples/<folder>/public (the folder the Neno program serves).
const folders = { todo: 'todo-ui', notes: 'notes-ui', shortener: 'shortener-ui', petstore: 'petstore-ui', conduit: 'conduit-ui' };
const app = process.env.APP || 'todo';
if (!folders[app]) throw new Error('unknown APP ' + app);
const here = (p) => fileURLToPath(new URL(p, import.meta.url));

export default defineConfig({
  root: here(`./src/apps/${app}`),
  base: './',
  plugins: [tailwindcss(), svelte()],
  resolve: { alias: { $kit: here('./src/kit') } },
  build: {
    outDir: here(`../${folders[app]}/public`),
    emptyOutDir: true,
    target: 'es2020',
    cssMinify: true,
    assetsInlineLimit: 100000,
  },
  server: {
    // dev: the Neno program runs on 8090 (see README); the page talks to it through this proxy
    proxy: { '/api': 'http://127.0.0.1:8090' },
  },
});
