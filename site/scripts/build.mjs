#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Builds the Neno site: site/public/ copied as it is, plus the docs rendered from the repository's own docs/ (same commit).
// The output is the folder GitHub Pages serves at https://slm4apps.github.io/neno/, so every absolute path in it starts with /neno/.
//
//   node site/scripts/build.mjs [--out DIR]     # default: site/dist
//   node site/scripts/check.mjs [DIR]           # then: every link, image, script and #fragment of every page resolves
//
// No dependencies: plain Node 18+.
import { cp, readFile, readdir, rm, writeFile } from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const outArg = process.argv.indexOf('--out')
const OUT = path.resolve(outArg > 0 ? process.argv[outArg + 1] : path.join(ROOT, 'dist'))

await rm(OUT, { recursive: true, force: true })
await cp(path.join(ROOT, 'public'), OUT, { recursive: true })
if (outArg < 0) process.argv.push('--out', OUT)
await import('./build-docs.mjs')

// The shared footer: one plain HTML copy (site/footer.html) goes in at <!--s4a-footer--> in every page (the docs pages get it in build-docs.mjs).
const FOOTER = (await readFile(path.join(ROOT, 'footer.html'), 'utf8')).trim()
for (const e of await readdir(OUT)) {
  if (!e.endsWith('.html')) continue
  const f = path.join(OUT, e), html = await readFile(f, 'utf8')
  if (!html.includes('<!--s4a-footer-->')) throw new Error(`${e}: no <!--s4a-footer--> marker`)
  await writeFile(f, html.replace('<!--s4a-footer-->', FOOTER))
}
console.log(`neno site: built into ${path.relative(process.cwd(), OUT) || '.'} (serve it at /neno/)`)
