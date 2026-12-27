// Usage: node round30-dev.mjs [--force]   in a Vite project: start the dev server, fetch every module the page imports.
import { spawn } from 'node:child_process'
const t0 = performance.now(), base = 'http://127.0.0.1:5199'
const vite = spawn(process.execPath, ['node_modules/vite/bin/vite.js', '--host', '127.0.0.1', '--port', '5199', '--strictPort', ...process.argv.slice(2)], { stdio: 'ignore' })
let up = false
while (!up) {
  if (vite.exitCode !== null || performance.now() - t0 > 60000) { console.error('dev server did not start'); process.exit(1) }
  try { up = (await fetch(base + '/')).ok } catch { await new Promise(r => setTimeout(r, 10)) }
}
const seen = new Set(['/src/main.tsx']), queue = [...seen]
let active = 0
await new Promise((done, fail) => {
  const next = () => {
    if (!queue.length && !active) return done()
    while (queue.length && active < 6) { // a browser opens 6 connections per host
      active++
      load(queue.shift()).then(() => { active--; next() }, fail)
    }
  }
  const load = async (path) => {
    const r = await fetch(base + path, { headers: { accept: '*/*' } })
    if (!r.ok) throw new Error(`${r.status} ${path}`)
    for (const m of (await r.text()).matchAll(/(?:from|import)\s*\(?["'](\/[^"']+)["']/g))
      if (!seen.has(m[1])) { seen.add(m[1]); queue.push(m[1]) }
  }
  next()
}).catch(e => { console.error(e); vite.kill(); process.exit(1) })
console.log(((performance.now() - t0) / 1000).toFixed(3))
console.error(`# ${seen.size} modules`)
vite.kill(); process.exit(0)
