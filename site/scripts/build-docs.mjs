#!/usr/bin/env node
// SPDX-License-Identifier: Apache-2.0
// Renders the Neno docs section (/neno/docs/) from this repository's own docs/*.md: same commit, no pinned tag.
// The Markdown stays the only source: nothing of the docs text is kept in site/.
//
//   node site/scripts/build-docs.mjs [--out DIR]   # writes DIR/docs/ (default: site/dist), for the base path /neno/
//   NENO_REF=<sha or tag> sets the ref the "View on GitHub" links point at (GITHUB_SHA when set, else main)
//
// No dependencies: plain Node 18+. build.mjs calls this after copying site/public/.

import { cp, mkdir, readFile, writeFile } from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const REF = process.env.NENO_REF || process.env.GITHUB_SHA || 'main'
const GH = 'https://github.com/slm4apps/neno'
const RAW = 'https://raw.githubusercontent.com/slm4apps/neno'
const SITE = 'https://slm4apps.github.io'
const BASE = '/neno/docs/'
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')      // site/
const REPO_ROOT = path.resolve(ROOT, '..')
const outArg = process.argv.indexOf('--out')
const OUT = path.resolve(outArg > 0 ? process.argv[outArg + 1] : path.join(ROOT, 'dist'), 'docs')

// slug (file name without .md), required. The first page is the entry and lives at /neno/docs/ itself.
const PAGES = [
  ['language-guide', true], ['reference', true], ['errors', true], ['settings', true], ['terminal', true], ['testing', true],
  ['safety', true], ['production', true], ['docker', true], ['faq', true], ['support', false], ['compatibility', true],
]
const ENTRY = PAGES[0][0]

const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
const pageUrl = (slug) => (slug === ENTRY ? BASE : `${BASE}${slug}/`)
const ghBlob = (p) => `${GH}/${/\.[a-z0-9]+$/i.test(p) ? 'blob' : 'tree'}/${REF}/${p}`
const ghRaw = (p) => `${RAW}/${REF}/${p}`

async function fetchDoc(slug) {
  try { return await readFile(path.join(REPO_ROOT, 'docs', `${slug}.md`), 'utf8') } catch { return null }
}

// ---- links and images --------------------------------------------------------------------------------------------------
const docSlugs = new Set(PAGES.map(([s]) => s))
let present = new Set()

function rewriteHref(href) {
  if (/^([a-z][a-z0-9+.-]*:|\/\/)/i.test(href) || href.startsWith('#')) return href
  const m = /^([^#?]*)([#?].*)?$/.exec(href)
  const rel = m[1], tail = m[2] || ''
  const repoPath = path.posix.normalize(path.posix.join('docs', rel))
  const dm = /^docs\/([^/]+)\.md$/.exec(repoPath)
  if (dm && docSlugs.has(dm[1]) && present.has(dm[1])) return pageUrl(dm[1]) + tail
  return ghBlob(repoPath.replace(/\/$/, '')) + tail
}
function rewriteSrc(src) {
  if (/^([a-z][a-z0-9+.-]*:|\/\/)/i.test(src)) return src
  const repoPath = path.posix.normalize(path.posix.join('docs', src))
  return repoPath.startsWith('docs/img/') ? BASE + repoPath.slice('docs/'.length) : ghRaw(repoPath)    // pictures are copied next to the pages
}

// ---- inline Markdown ---------------------------------------------------------------------------------------------------
function inline(text) {
  const keep = []
  const hold = (html) => `\u0000${keep.push(html) - 1}\u0000`
  // code spans first, so nothing inside them is touched
  text = text.replace(/(`+)([\s\S]*?[^`])\1(?!`)/g, (_, __, c) => {
    const code = `<code>${esc(c.trim())}</code>`
    const dm = /^docs\/([a-z-]+)\.md$/.exec(c.trim())   // `docs/reference.md` in running text links to the site page
    return hold(dm && present.has(dm[1]) ? `<a href="${pageUrl(dm[1])}">${code}</a>` : code)
  })
  // raw <img ...> tags (the docs use them for sized pictures)
  text = text.replace(/<img\s+([^>]*?)\/?>/g, (_, attrs) => {
    const a = attrs.replace(/\bsrc="([^"]*)"/, (__, s) => `src="${esc(rewriteSrc(s))}"`)
    return hold(`<img ${a} loading="lazy">`)
  })
  text = text.replace(/<(https?:\/\/[^>\s]+)>/g, (_, u) => hold(`<a href="${esc(u)}">${esc(u)}</a>`))
  text = esc(text)
  text = text.replace(/!\[([^\]]*)\]\(([^)\s]+)\)/g, (_, alt, src) => hold(`<img src="${esc(rewriteSrc(src))}" alt="${alt}" loading="lazy">`))
  text = text.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_, label, href) => hold(`<a href="${esc(rewriteHref(href.replace(/&amp;/g, '&')))}">${label}</a>`))
  text = text.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
  text = text.replace(/(^|[\s(])\*([^*\s][^*]*?)\*(?=[\s).,;:!?]|$)/g, '$1<em>$2</em>')
  text = text.replace(/(^|[\s(])_([^_\s][^_]*?)_(?=[\s).,;:!?]|$)/g, '$1<em>$2</em>')
  // links inside held pieces can carry bold/code in their label: expand held pieces, repeating for nesting
  for (let i = 0; i < 3; i++) text = text.replace(/\u0000(\d+)\u0000/g, (_, n) => keep[+n])
  return text
}

// ---- block Markdown ----------------------------------------------------------------------------------------------------
function slugify(raw, used) {
  let s = raw.toLowerCase().replace(/`/g, '').replace(/[^\p{L}\p{N}\s_-]/gu, '').trim().replace(/\s/g, '-')
  if (!s) s = 'section'
  const n = used.get(s) || 0
  used.set(s, n + 1)
  return n ? `${s}-${n}` : s
}
const plain = (s) => s.replace(/!?\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/[*_`]/g, '')

function render(md) {
  const lines = md.replace(/\r\n/g, '\n').split('\n')
  const out = [], used = new Map()
  let title = '', i = 0
  const isBlank = (l) => /^\s*$/.test(l)
  const listRe = /^(\s*)([-*]|\d+[.)])\s+(.*)$/
  while (i < lines.length) {
    const l = lines[i]
    if (isBlank(l)) { i++; continue }
    let m
    if ((m = /^(`{3,}|~{3,})\s*([\w+-]*)/.exec(l))) {
      const fence = m[1], body = []
      i++
      while (i < lines.length && !lines[i].startsWith(fence)) body.push(lines[i++])
      i++
      out.push(`<pre class="doc"><code${m[2] ? ` class="lang-${esc(m[2])}"` : ''}>${esc(body.join('\n'))}\n</code></pre>`)
    } else if ((m = /^(#{1,6})\s+(.*?)\s*#*\s*$/.exec(l))) {
      const level = m[1].length, id = slugify(plain(m[2]), used)
      if (level === 1 && !title) title = plain(m[2])
      out.push(`<h${level} id="${id}">${inline(m[2])}</h${level}>`)
      i++
    } else if (/^\|.*\|\s*$/.test(l) && i + 1 < lines.length && /^\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$/.test(lines[i + 1])) {
      const cells = (row) => row.trim().replace(/^\|/, '').replace(/\|$/, '').split(/(?<!\\)\|/).map((c) => c.trim().replace(/\\\|/g, '|'))
      const head = cells(l)
      i += 2
      const rows = []
      while (i < lines.length && /^\|.*\|\s*$/.test(lines[i])) rows.push(cells(lines[i++]))
      out.push(`<div class="tbl"><table><thead><tr>${head.map((c) => `<th>${inline(c)}</th>`).join('')}</tr></thead><tbody>${rows
        .map((r) => `<tr>${r.map((c) => `<td>${inline(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`)
    } else if ((m = listRe.exec(l))) {
      const ordered = /\d/.test(m[2][0]), items = []
      while (i < lines.length && !isBlank(lines[i]) && (listRe.test(lines[i]) || /^\s+\S/.test(lines[i]))) {
        const lm = listRe.exec(lines[i])
        if (lm && lm[1].length < 2) items.push(lm[3])
        else items[items.length - 1] += ' ' + lines[i].trim()
        i++
        // a blank line between items of the same list
        if (i + 1 < lines.length && isBlank(lines[i]) && listRe.test(lines[i + 1]) && listRe.exec(lines[i + 1])[1].length < 2) i++
      }
      const tag = ordered ? 'ol' : 'ul'
      out.push(`<${tag}>${items.map((t) => `<li>${inline(t)}</li>`).join('')}</${tag}>`)
    } else if (/^<img\s/.test(l.trim())) {
      out.push(`<p class="fig">${inline(l.trim())}</p>`)
      i++
    } else if (/^\s*>/.test(l)) {
      const q = []
      while (i < lines.length && /^\s*>/.test(lines[i])) q.push(lines[i++].replace(/^\s*>\s?/, ''))
      out.push(`<blockquote><p>${inline(q.join(' '))}</p></blockquote>`)
    } else if (/^(-{3,}|\*{3,})\s*$/.test(l)) {
      out.push('<hr>'); i++
    } else {
      const para = []
      while (i < lines.length && !isBlank(lines[i]) && !/^(```|~~~|#{1,6}\s)/.test(lines[i]) && !(para.length && listRe.test(lines[i])) && !(para.length && /^\|.*\|\s*$/.test(lines[i]))) para.push(lines[i++].trim())
      out.push(`<p>${inline(para.join(' '))}</p>`)
    }
  }
  return { html: out.join('\n'), title }
}

const FOOTER = (await readFile(path.join(ROOT, 'footer.html'), 'utf8')).trim()      // plain HTML copy of the shared footer

// ---- page shell (same look as /neno/: reuses /neno/neno.css, plus /neno/docs/docs.css for the prose) -------------------
function shell({ slug, title, html, nav }) {
  const url = SITE + pageUrl(slug)
  const sideNav = nav.map(([s, t]) => `<a href="${pageUrl(s)}"${s === slug ? ' aria-current="page"' : ''}>${esc(t)}</a>`).join('\n          ')
  const desc = `${title}: part of the Neno documentation, English in, native binary out.`
  return `<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>${esc(title)} | Neno docs</title>
    <meta name="description" content="${esc(desc)}" />
    <link rel="canonical" href="${url}" />
    <link rel="icon" type="image/svg+xml" href="/neno/images/neno-icon.svg" />
    <meta name="theme-color" content="#15130F" />
    <meta name="color-scheme" content="dark light" />
    <meta property="og:title" content="${esc(title)} | Neno docs" />
    <meta property="og:description" content="${esc(desc)}" />
    <meta property="og:url" content="${url}" />
    <meta property="og:type" content="article" />
    <meta property="og:image" content="https://slm4apps.github.io/brand/slm4apps-og-1200x630.png" />
    <link rel="stylesheet" href="/neno/neno.css" />
    <link rel="stylesheet" href="/neno/docs/docs.css" />
    <link rel="stylesheet" href="https://slm4apps.github.io/brand/footer.css" />
    <script>try{var t=localStorage.getItem('neno-theme');if(t==='light'||t==='dark')document.documentElement.dataset.theme=t}catch(e){}</script>
    <script src="/neno/docs/docs.js" defer></script>
    <script src="https://slm4apps.github.io/brand/footer.js" defer></script>
  </head>
  <body class="docs">
    <a class="skip" href="#main">Skip to content</a>
    <div class="topbar"><div class="wrap">
      <nav class="top" aria-label="Neno docs">
        <a class="back" href="https://slm4apps.github.io/"><span aria-hidden="true">←</span> slm4apps</a>
        <a class="doc-only" href="/neno/">Neno</a>
        <span class="here"><img src="/neno/images/neno-icon.svg" width="22" height="22" alt="" />Docs</span>
        <a class="doc-only" href="${BASE}">Language guide</a>
        <a class="doc-only" href="/neno/#install">Install</a>
        <a href="${GH}">GitHub</a>
        <div class="themes" role="group" aria-label="Theme">
          <button type="button" data-theme-set="dark" aria-pressed="false" title="Night"><i style="background:#15130F"></i>Night</button>
          <button type="button" data-theme-set="light" aria-pressed="false" title="Day"><i style="background:#F6F1E7"></i>Day</button>
        </div>
      </nav>
    </div></div>

    <div class="wrap docgrid">
      <aside class="side">
        <details class="menu">
          <summary>Docs menu</summary>
          <nav aria-label="Neno docs">
          ${sideNav}
          </nav>
        </details>
        <nav class="sidelist" aria-label="Neno docs">
          <p class="eyebrow">NENO DOCS</p>
          ${sideNav}
        </nav>
      </aside>
      <main id="main" class="article">
${html}
        <p class="srcline"><a href="${GH}/blob/${REF}/docs/${slug}.md">View on GitHub</a> <span aria-hidden="true">&middot;</span> rendered from <code>docs/${slug}.md</code> at <code>${REF.slice(0, 12)}</code> of <a href="${GH}">this repository</a>. To change this page, change the file there.</p>
      </main>
    </div>

    <footer class="foot">
      <div class="wrap">
        ${FOOTER}
        <p>Open. Local. Yours.</p>
        <p class="small">This page uses no trackers and no cookies.</p>
      </div>
    </footer>
  </body>
</html>
`
}

// ---- main --------------------------------------------------------------------------------------------------------------
const sources = new Map()
for (const [slug, required] of PAGES) {
  const md = await fetchDoc(slug)
  if (md == null) {
    if (required) throw new Error(`docs/${slug}.md is missing`)
    console.log(`skip ${slug}: not present in docs/`)
    continue
  }
  sources.set(slug, md)
}
present = new Set(sources.keys())

const rendered = new Map()
for (const [slug, md] of sources) rendered.set(slug, render(md))
const nav = [...rendered].map(([s, r]) => [s, r.title || s])

for (const [slug, r] of rendered) {
  const dir = slug === ENTRY ? OUT : path.join(OUT, slug)
  await mkdir(dir, { recursive: true })
  await writeFile(path.join(dir, 'index.html'), shell({ slug, title: r.title || slug, html: r.html, nav }))
}

// pictures the pages show
await cp(path.join(REPO_ROOT, 'docs/img'), path.join(OUT, 'img'), { recursive: true })

// sitemap of the whole site (the page and the docs)
const urls = [`${SITE}/neno/`, ...[...rendered.keys()].map((s) => SITE + pageUrl(s))]
await writeFile(path.join(OUT, '../sitemap.xml'), `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls.map((u) => `  <url><loc>${u}</loc></url>\n`).join('')}</urlset>\n`)

console.log(`neno docs: ${rendered.size} pages from docs/ -> ${path.relative(process.cwd(), OUT)}`)
