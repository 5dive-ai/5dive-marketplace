#!/usr/bin/env node
// Root's weekly "newest published flaws" check: every pinned package version in the app's
// lockfiles, checked against the public advisory database OSV.dev (it carries the GitHub, npm
// and PyPI advisories). Runs EVERY week, code changed or not: a flaw published this week in a
// version pinned last month is exactly what an unchanged-code week would otherwise miss.
//
// node advisories.mjs <code dir> [--seen=<file>] [--write-seen] [--json]
//   --seen=<file>   advisory ids already reported (one per line); the rest print as NEW
//   --write-seen    add this run's ids to that file (only after a complete run)
// Exit 0: checked (findings or not). Exit 3: could NOT check (no lockfile read, or the
// database did not answer): never report that as "no known flaws".
import fs from 'node:fs';
import path from 'node:path';

const args = process.argv.slice(2);
const dir = args.find((a) => !a.startsWith('--'));
const opt = (k) => { const a = args.find((x) => x.startsWith(`--${k}=`)); return a ? a.slice(k.length + 3) : undefined; };
const flag = (k) => args.includes(`--${k}`);
if (!dir) { console.error('usage: advisories.mjs <code dir> [--seen=<file>] [--write-seen] [--json]'); process.exit(2); }
const API = process.env.OSV_API || 'https://api.osv.dev/v1';

const SKIP = new Set(['node_modules', '.git', '.next', 'dist', 'build', 'vendor', '.venv', 'venv']);
function findFiles(root, depth = 0, out = []) {
  let ents = [];
  try { ents = fs.readdirSync(root, { withFileTypes: true }); } catch { return out; }
  for (const e of ents) {
    const p = path.join(root, e.name);
    if (e.isDirectory()) { if (!SKIP.has(e.name) && depth < 4) findFiles(p, depth + 1, out); }
    else out.push(p);
  }
  return out;
}

// --- lockfile readers: each returns [{eco, name, version, dev}] ---
function readPackageLock(file) {
  const j = JSON.parse(fs.readFileSync(file, 'utf8'));
  const out = [];
  if (j.packages) {
    for (const [k, v] of Object.entries(j.packages)) {
      if (!k || !v || !v.version || v.link) continue;
      const name = v.name || k.slice(k.lastIndexOf('node_modules/') + 'node_modules/'.length);
      out.push({ eco: 'npm', name, version: v.version, dev: !!v.dev });
    }
  } else if (j.dependencies) {
    const walk = (deps) => { for (const [name, v] of Object.entries(deps || {})) {
      if (v.version && !/^(file|link|git)/.test(v.version)) out.push({ eco: 'npm', name, version: v.version, dev: !!v.dev });
      walk(v.dependencies);
    } };
    walk(j.dependencies);
  }
  return out;
}
function readBunLock(file) {
  // bun.lock is JSON with trailing commas.
  const j = JSON.parse(fs.readFileSync(file, 'utf8').replace(/,(\s*[}\]])/g, '$1'));
  const out = [];
  for (const v of Object.values(j.packages || {})) {
    const id = Array.isArray(v) ? v[0] : null;
    const at = id ? id.lastIndexOf('@') : -1;
    if (at > 0 && /^\d/.test(id.slice(at + 1))) out.push({ eco: 'npm', name: id.slice(0, at), version: id.slice(at + 1), dev: false });
  }
  return out;
}
function readRequirements(file) {
  const out = [];
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const m = line.replace(/#.*/, '').trim().match(/^([A-Za-z0-9._-]+)(?:\[[^\]]*\])?\s*==\s*([A-Za-z0-9._+-]+)/);
    if (m) out.push({ eco: 'PyPI', name: m[1], version: m[2], dev: false });
  }
  return out;
}
const READERS = { 'package-lock.json': readPackageLock, 'npm-shrinkwrap.json': readPackageLock, 'bun.lock': readBunLock };
const UNREAD = new Set(['yarn.lock', 'pnpm-lock.yaml', 'bun.lockb', 'Cargo.lock', 'go.sum', 'poetry.lock', 'Pipfile.lock', 'uv.lock', 'composer.lock', 'Gemfile.lock']);

const read = [], notRead = [], pkgs = new Map();
for (const f of findFiles(path.resolve(dir))) {
  const b = path.basename(f), rel = path.relative(dir, f);
  const reader = READERS[b] || (/^requirements.*\.txt$/.test(b) ? readRequirements : null);
  if (reader) {
    try {
      const list = reader(f);
      read.push(`${rel} (${list.length} pinned)`);
      for (const p of list) {
        const key = `${p.eco}\0${p.name}\0${p.version}`;
        const prev = pkgs.get(key);
        pkgs.set(key, prev ? { ...prev, dev: prev.dev && p.dev } : p);
      }
    } catch (e) { notRead.push(`${rel} (could not parse: ${e.message.slice(0, 80)})`); }
  } else if (UNREAD.has(b)) notRead.push(`${rel} (format not read by this tool: check it by hand)`);
}

async function post(url, body) {
  for (let i = 0; i < 3; i++) {
    try {
      const r = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(30000) });
      if (r.ok) return r.json();
    } catch {}
    await new Promise((s) => setTimeout(s, 1500 * (i + 1)));
  }
  throw new Error(`no answer from ${url}`);
}
async function get(url) {
  for (let i = 0; i < 3; i++) {
    try { const r = await fetch(url, { signal: AbortSignal.timeout(30000) }); if (r.ok) return r.json(); } catch {}
    await new Promise((s) => setTimeout(s, 1000 * (i + 1)));
  }
  return null;
}

function fail(why) {
  console.log(`COULD NOT CHECK  ${why}`);
  if (read.length) console.log(`lockfiles read   ${read.join('; ')}`);
  for (const n of notRead) console.log(`NOT CHECKED      ${n}`);
  process.exit(3);
}

if (!pkgs.size) fail('no lockfile with pinned versions found (package-lock.json, bun.lock, requirements*.txt)');
const list = [...pkgs.values()];
const hits = new Map(); // vuln id -> [{pkg}]
try {
  for (let i = 0; i < list.length; i += 1000) {
    const chunk = list.slice(i, i + 1000);
    const res = await post(`${API}/querybatch`, { queries: chunk.map((p) => ({ package: { ecosystem: p.eco, name: p.name }, version: p.version })) });
    if (!res || !Array.isArray(res.results) || res.results.length !== chunk.length) throw new Error('the database answered with a malformed batch');
    res.results.forEach((r, j) => { for (const v of r.vulns || []) { if (!hits.has(v.id)) hits.set(v.id, []); hits.get(v.id).push(chunk[j]); } });
  }
} catch (e) { fail(`${e.message}; checked 0 of ${list.length} pinned versions`); }

const seenFile = opt('seen');
const seen = new Set(seenFile && fs.existsSync(seenFile) ? fs.readFileSync(seenFile, 'utf8').split('\n').map((s) => s.trim()).filter(Boolean) : []);
const ids = [...hits.keys()];
const details = new Map();
for (let i = 0; i < ids.length; i += 8) {
  await Promise.all(ids.slice(i, i + 8).map(async (id) => details.set(id, await get(`${API}/vulns/${encodeURIComponent(id)}`))));
}
const rows = ids.map((id) => {
  const d = details.get(id) || {};
  const aliases = new Set([id, ...(d.aliases || [])]);
  const affected = hits.get(id);
  const fixed = [];
  for (const a of d.affected || []) {
    if (!affected.some((p) => a.package && a.package.name === p.name)) continue;
    for (const r of a.ranges || []) for (const ev of r.events || []) if (ev.fixed) fixed.push(ev.fixed);
  }
  return {
    id, new: ![...aliases].some((x) => seen.has(x)),
    severity: ((d.database_specific && d.database_specific.severity) || 'unrated').toLowerCase(),
    published: (d.published || '').slice(0, 10), summary: (d.summary || (d.details || '').split('\n')[0] || '(no summary: open the advisory)').slice(0, 140),
    packages: affected.map((p) => `${p.name} ${p.version}${p.dev ? ' (dev only)' : ''}`), fixed: [...new Set(fixed)],
    cve: [...aliases].filter((x) => x.startsWith('CVE-')),
  };
});
const rank = { critical: 0, high: 1, moderate: 2, medium: 2, low: 3, unrated: 4 };
rows.sort((a, b) => (b.new - a.new) || (rank[a.severity] ?? 4) - (rank[b.severity] ?? 4) || b.published.localeCompare(a.published));

if (flag('json')) console.log(JSON.stringify({ checked: list.length, lockfiles: read, notRead, advisories: rows }, null, 1));
else {
  console.log(`ADVISORIES       ${new Date().toISOString().slice(0, 10)}, source OSV.dev (GitHub, npm, PyPI advisories)`);
  console.log(`lockfiles read   ${read.join('; ')}`);
  console.log(`checked          ${list.length} pinned package versions: ${rows.length} advisories affect them, ${rows.filter((r) => r.new).length} not reported before`);
  for (const n of notRead) console.log(`NOT CHECKED      ${n}`);
  for (const r of rows) console.log(`${r.new ? 'NEW ' : 'SEEN'} ${r.severity.padEnd(8)} ${r.id}${r.cve.length ? ` (${r.cve.join(', ')})` : ''}  ${r.packages.join(', ')}  published ${r.published || '?'}  fixed in ${r.fixed.join(' / ') || 'no fixed version yet'}  ${r.summary}`);
  if (!rows.length) console.log('none             no published advisory matches a pinned version (only what the database knows today)');
}
if (seenFile && flag('write-seen')) {
  for (const r of rows) seen.add(r.id);
  fs.writeFileSync(seenFile, [...seen].sort().join('\n') + '\n');
}
process.exit(0);
