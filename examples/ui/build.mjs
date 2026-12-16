// Builds every page that has a source folder (src/apps/<app>) into examples/<app>-ui/public.
// Usage: node build.mjs [app ...]     (no argument: all apps that exist)
import { existsSync, readdirSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const here = fileURLToPath(new URL('.', import.meta.url));
const wanted = process.argv.slice(2);
const apps = wanted.length ? wanted : readdirSync(`${here}src/apps`).filter((a) => existsSync(`${here}src/apps/${a}/index.html`));
let failed = 0;
for (const app of apps) {
  console.log(`== build ${app}`);
  const r = spawnSync('npx', ['vite', 'build', '--logLevel', 'warn'], { cwd: here, stdio: 'inherit', env: { ...process.env, APP: app } });
  if (r.status !== 0) { failed++; console.log(`!! ${app} failed`); }
}
process.exit(failed ? 1 : 0);
