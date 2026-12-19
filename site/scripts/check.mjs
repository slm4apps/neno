#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Checks the built Neno site (default site/dist, served at /neno/): in every .html page each href, src and stylesheet resolves to a
// file, every #fragment exists in its target page, an absolute path stays under /neno/, the rendered docs have no Markdown leftovers,
// and the service worker's files exist. Addresses on the main site are counted, not fetched (check them with the combined crawl).
//   node site/scripts/check.mjs [dist-dir]
import { readdir, readFile, stat } from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const dist = path.resolve(process.argv[2] || path.join(root, 'dist'))
const PREFIX = '/neno/'
const SITE = 'https://slm4apps.github.io'
const exists = async (p) => { try { return await stat(p) } catch { return null } }

async function walk(dir) {
  const out = []
  for (const e of await readdir(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name)
    if (e.isDirectory()) out.push(...await walk(p)); else if (p.endsWith('.html')) out.push(p)
  }
  return out
}
const idsCache = new Map()
async function idsOf(file) {
  if (!idsCache.has(file)) idsCache.set(file, new Set([...(await readFile(file, 'utf8')).matchAll(/\bid="([^"]+)"/g)].map((m) => m[1])))
  return idsCache.get(file)
}
async function resolve(urlPath) {            // urlPath: absolute, under /neno/
  let p = path.join(dist, decodeURIComponent(urlPath.slice(PREFIX.length)))
  const st = await exists(p)
  if (st?.isDirectory()) p = path.join(p, 'index.html')
  else if (!st) return null
  return (await exists(p)) ? p : null
}

const pages = await walk(dist)
let links = 0, ext = 0, main = 0
const bad = []
for (const file of pages) {
  const html = await readFile(file, 'utf8')
  const rel = path.relative(dist, file).split(path.sep).join('/')
  if (rel.startsWith('docs/')) {
    const body = html.slice(html.indexOf('<main'), html.indexOf('</main>'))
    const text = body.replace(/<pre[\s\S]*?<\/pre>/g, '').replace(/<code>[\s\S]*?<\/code>/g, '').replace(/<[^>]+>/g, ' ')
    if (/\u0000/.test(html)) bad.push(`${rel}: placeholder left over`)
    if (/\]\(/.test(text)) bad.push(`${rel}: raw Markdown link left in the text`)
    if (/\*\*\S/.test(text)) bad.push(`${rel}: raw ** left in the text`)
  }
  for (const m of html.matchAll(/\b(?:href|src)="([^"]*)"/g)) {
    let u = m[1].replace(/&amp;/g, '&')
    if (/^(mailto:|data:)/.test(u)) { ext++; continue }
    if (u.includes('${')) continue // built in a script at run time, not a file name
    if (u.startsWith(SITE + '/') || u === SITE) {
      const onNeno = u.startsWith(SITE + PREFIX)
      if (!onNeno) { main++; continue }
      u = u.slice(SITE.length)
    } else if (/^https?:/.test(u)) { ext++; continue }
    links++
    const [target, frag] = u.split('#')
    let f
    if (target === '') f = file
    else if (target.startsWith('/')) {
      if (!target.startsWith(PREFIX)) { bad.push(`${rel}: ${u} -> absolute path outside ${PREFIX}`); continue }
      f = await resolve(target)
    } else f = await resolve(path.posix.join(path.posix.dirname(PREFIX + rel), target))
    if (!f) { bad.push(`${rel}: ${u} -> no such file`); continue }
    if (frag && f.endsWith('.html') && !(await idsOf(f)).has(frag)) bad.push(`${rel}: ${u} -> no id "${frag}"`)
  }
}
// the service worker: its scope is /neno/ and every file it loads is there
const sw = await readFile(path.join(dist, 'sw.js'), 'utf8')
for (const m of sw.matchAll(/['"](\/neno\/[^'"]+)['"]/g)) {
  if (m[1].includes('_run/')) continue
  if (!(await resolve(m[1].split('?')[0]))) bad.push(`sw.js: ${m[1]} -> no such file`)
}
for (const need of ['index.html', '404.html', 'sw.js', 'config.js', 'docs/index.html', 'sitemap.xml']) if (!(await exists(path.join(dist, need)))) bad.push(`${need}: missing from the build`)
console.log(`neno site check: ${pages.length} pages, ${links} internal links/assets, ${main} main-site links, ${ext} external (not fetched), ${bad.length} problems`)
for (const b of bad) console.log('  ' + b)
process.exit(bad.length ? 1 : 0)
