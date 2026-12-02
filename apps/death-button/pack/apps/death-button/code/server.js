'use strict';
// Death button — private check-in app + public "is X alive?" page.
// Code lives here; everything the owner types lives in ../data.

const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { sendMail } = require('./mailer');

const ROOT = path.resolve(__dirname, '..');
const DATA = path.join(ROOT, 'data');
const ICON = path.join(__dirname, 'icon.png');
const PORT_PRIVATE = Number(process.env.PORT || 4180);
const PORT_PUBLIC = Number(process.env.PUBLIC_PORT || 4181);
// The name on the public page and in the reminder: Settings, else this env, else neutral.
function ownerName() {
  return String(state.ownerName || process.env.DEATH_BUTTON_NAME || 'the owner').replace(/[<>&"']/g, '');
}

fs.mkdirSync(DATA, { recursive: true });

const STATE_FILE = path.join(DATA, 'state.json');
const LETTERS_FILE = path.join(DATA, 'letters.json');

const DAY = 24 * 60 * 60 * 1000;

function readJson(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return fallback; }
}
function writeJson(file, obj) {
  const tmp = file + '.tmp';
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 2), { mode: 0o600 });
  fs.renameSync(tmp, file);
}

let state = Object.assign({
  createdAt: new Date().toISOString(),
  lastTap: null,
  windowDays: 60,
  graceDays: 3,
  ownerEmail: '',
  ownerName: '',
  privateUrl: '',
  reminderSentAt: null,
  lettersSentAt: null,
  lastCheckAt: null,
  log: [],
}, readJson(STATE_FILE, {}));
let letters = readJson(LETTERS_FILE, []);

function saveState() { writeJson(STATE_FILE, state); }
function saveLetters() { writeJson(LETTERS_FILE, letters); }

function logEvent(kind, detail) {
  const top = state.log[0];
  if (top && top.kind === kind && top.detail === detail) { top.at = new Date().toISOString(); return; }
  state.log.unshift({ at: new Date().toISOString(), kind, detail });
  state.log = state.log.slice(0, 100);
}

// ── check loop ──────────────────────────────────────────────────────────────

function cycleStart() {
  return Date.parse(state.lastTap || state.createdAt);
}

function windowMs() { return Math.max(1e-5, Number(state.windowDays) || 60) * DAY; }
function graceMs() { return Math.max(0, Number(state.graceDays) || 0) * DAY; }

async function check(now = Date.now()) {
  state.lastCheckAt = new Date(now).toISOString();
  const start = cycleStart();
  const warnAt = start + windowMs();
  const fireAt = warnAt + graceMs();
  let changed = false;

  if (!state.reminderSentAt && now >= warnAt) {
    const to = String(state.ownerEmail || '').trim();
    if (!to) {
      logEvent('reminder-skipped', 'no owner email set');
    } else {
      try {
        await sendMail({
          to,
          subject: `Still there, ${ownerName()}?`,
          text: `No tap on the button yet.\n\nIf you are fine, tap "I'm alive" here:\n${process.env.PRIVATE_URL || state.privateUrl || ''}\n\nIf it stays untouched, the letters you left will go out in ${state.graceDays} day(s).`,
        });
        state.reminderSentAt = new Date(now).toISOString();
        logEvent('reminder-sent', to);
      } catch (e) {
        logEvent('reminder-error', String(e && e.message || e));
      }
    }
    changed = true;
  }

  if (!state.lettersSentAt && now >= fireAt) {
    let sent = 0, failed = 0;
    for (const l of letters) {
      try {
        await sendMail({ toName: l.to_name, to: l.to_email, subject: l.subject, text: l.text });
        sent++;
      } catch (e) {
        failed++;
        logEvent('letter-error', `${l.to_email}: ${e && e.message || e}`);
      }
    }
    if (sent > 0) {
      state.lettersSentAt = new Date(now).toISOString();
      logEvent('letters-sent', `${sent} handed to the mail server, ${failed} failed`);
      changed = true;
    } else if (letters.length === 0) {
      logEvent('letters-skipped', 'no letters');
      state.lettersSentAt = new Date(now).toISOString();
      changed = true;
    }
  }

  state.lastCheckAt = new Date(now).toISOString();
  saveState();
  return changed;
}

async function tick() {
  try { await check(); } catch (e) { logEvent('check-error', String(e && e.message || e)); saveState(); }
}

// ── helpers ─────────────────────────────────────────────────────────────────

function humanAgo(ms) {
  const s = Math.max(0, Math.floor(ms / 1000));
  if (s < 60) return 'just now';
  const m = Math.floor(s / 60);
  if (m < 60) return `${m} min ago`;
  const h = Math.floor(m / 60);
  if (h < 48) return `${h} h ago`;
  const d = Math.floor(h / 24);
  if (d < 60) return `${d} day${d === 1 ? '' : 's'} ago`;
  const wk = Math.floor(d / 7);
  if (wk < 52) return `${wk} week${wk === 1 ? '' : 's'} ago`;
  return `${Math.floor(d / 365)} year${Math.floor(d / 365) === 1 ? '' : 's'} ago`;
}

function statusData(now = Date.now()) {
  const start = cycleStart();
  const tapped = !!state.lastTap;
  const elapsed = now - start;
  const alive = tapped && elapsed <= windowMs();
  const lastText = tapped ? humanAgo(now - Date.parse(state.lastTap)) : 'never';
  const nextWarnIn = Math.max(0, start + windowMs() - now);
  return { alive, tapped, lastText, elapsed, windowDays: state.windowDays, graceDays: state.graceDays, nextWarnIn };
}

function send(res, code, type, body) {
  res.writeHead(code, {
    'Content-Type': type,
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  });
  res.end(body);
}
function json(res, code, obj) { send(res, code, 'application/json; charset=utf-8', JSON.stringify(obj)); }

function readBody(req) {
  return new Promise((resolve, reject) => {
    let b = '';
    req.on('data', (c) => { b += c; if (b.length > 200000) { reject(new Error('too large')); req.destroy(); } });
    req.on('end', () => resolve(b));
    req.on('error', reject);
  });
}

function validEmail(s) {
  return typeof s === 'string' && /^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$/.test(s.trim());
}

// ── private app ─────────────────────────────────────────────────────────────

function privatePage() {
  return `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Death button</title>
<link rel="icon" href="icon.png">
<style>
  :root { --bg:#111214; --panel:#1b1d21; --line:#2b2e34; --text:#eceef1; --dim:#9aa0a8; --red:#c4342b; --green:#2ea36c; }
  * { box-sizing: border-box; }
  body { margin:0; background:var(--bg); color:var(--text); font:16px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif; }
  main { max-width:560px; margin:0 auto; padding:22px 16px 96px; }
  h1 { font-size:19px; margin:0 0 18px; letter-spacing:.2px; }
  #status { color:var(--dim); margin:-10px 0 22px; font-size:15px; }
  #alive { display:block; width:100%; border:0; border-radius:22px; background:var(--red); color:#fff;
           font-size:26px; font-weight:700; padding:44px 10px; cursor:pointer; letter-spacing:.3px;
           box-shadow:0 10px 30px rgba(196,52,43,.28); transition:transform .06s; }
  #alive:active { transform:scale(.985); }
  #alive.done { background:var(--green); box-shadow:0 10px 30px rgba(46,163,108,.25); }
  h2 { font-size:14px; text-transform:uppercase; letter-spacing:.8px; color:var(--dim); margin:34px 0 10px; font-weight:600; }
  .card { background:var(--panel); border:1px solid var(--line); border-radius:14px; padding:14px; margin-bottom:12px; }
  .card .to { font-weight:600; }
  .card .sub { color:var(--dim); font-size:14px; margin:2px 0 8px; }
  .card pre { white-space:pre-wrap; font:14px/1.45 inherit; margin:0 0 10px; color:#d7dae0; }
  .row { display:flex; gap:10px; }
  .row > * { flex:1; }
  label { display:block; font-size:13px; color:var(--dim); margin:10px 0 4px; }
  input, textarea { width:100%; background:#0e0f11; color:var(--text); border:1px solid var(--line);
                    border-radius:10px; padding:11px; font:inherit; }
  textarea { min-height:120px; resize:vertical; }
  button.small { background:#2c3037; color:var(--text); border:1px solid var(--line); border-radius:10px;
                 padding:10px 14px; font:inherit; cursor:pointer; }
  button.small.primary { background:var(--red); border-color:var(--red); color:#fff; font-weight:600; }
  button.link { background:none; border:0; color:#e05b50; cursor:pointer; padding:2px 0; font:inherit; }
  .muted { color:var(--dim); font-size:14px; }
  .ok { color:var(--green); font-size:14px; min-height:18px; }
  details summary { cursor:pointer; color:var(--dim); font-size:14px; }
  #log { font-size:13px; color:var(--dim); }
  #log div { padding:3px 0; border-bottom:1px solid #22252a; }
  .pub { margin-top:26px; font-size:14px; color:var(--dim); }
  .pub a { color:#8ab4f8; text-decoration:none; }
</style></head>
<body><main>
  <h1>Death button</h1>
  <p id="status">loading…</p>
  <button id="alive" type="button">I'm alive</button>

  <h2>Letters</h2>
  <div id="letters"></div>
  <details class="card" id="newLetter">
    <summary>Write a letter</summary>
    <div class="row"><div><label>To (name)</label><input id="l_name" placeholder="Name"></div>
    <div><label>Email</label><input id="l_email" type="email" placeholder="name@example.com"></div></div>
    <label>Subject</label><input id="l_subject" placeholder="Subject">
    <label>Text</label><textarea id="l_text" placeholder="What you want them to read"></textarea>
    <p class="muted">No passwords or secrets. Sent as written if the button goes untouched.</p>
    <div class="row" style="margin-top:10px"><button class="small primary" onclick="addLetter()">Save letter</button>
    <button class="small" onclick="document.getElementById('newLetter').open=false">Cancel</button></div>
  </details>

  <h2>Settings</h2>
  <div class="card">
    <label>Your name (on the public page)</label><input id="s_name" type="text" maxlength="40" placeholder="Alex">
    <label>Reminder email (you)</label><input id="s_owner" type="email" placeholder="you@example.com">
    <div class="row">
      <div><label>Miss window (days)</label><input id="s_window" type="number" min="1" step="1"></div>
      <div><label>Grace after reminder (days)</label><input id="s_grace" type="number" min="0" step="1"></div>
    </div>
    <div class="row" style="margin-top:12px"><button class="small primary" onclick="saveSettings()">Save settings</button></div>
    <p class="ok" id="saved"></p>
    <p class="muted">No tap for the whole window: one reminder email to you. Grace runs out with still no tap: every letter goes out.</p>
  </div>

  <h2>Activity</h2>
  <div class="card" id="log"></div>

  <p class="pub"><span id="pubstatus"></span></p>
</main>
<script>
let S = null;
async function load() {
  const r = await fetch('api/state'); S = await r.json();
  const st = document.getElementById('status');
  st.textContent = S.tapped
    ? 'Last tap: ' + S.lastText + '. Reminder after ' + S.windowDays + ' day(s) without a tap.'
    : 'Never tapped. Reminder goes out ' + S.windowDays + ' day(s) after your first tap.';
  document.getElementById('s_owner').value = S.ownerEmail || '';
  document.getElementById('s_name').value = S.ownerName || '';
  document.getElementById('s_window').value = S.windowDays;
  document.getElementById('s_grace').value = S.graceDays;
  const box = document.getElementById('letters');
  box.innerHTML = '';
  if (!S.letters.length) box.innerHTML = '<p class="muted">No letters yet. Nothing is sent to anyone unless you write one.</p>';
  for (const l of S.letters) {
    const d = document.createElement('div'); d.className = 'card';
    const safe = (s) => String(s).replace(/[&<>]/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]));
    d.innerHTML = '<div class="to">' + safe(l.to_name) + '</div><div class="sub">' + safe(l.to_email) + '</div>' +
      '<div class="sub">' + safe(l.subject) + '</div><pre>' + safe(l.text) + '</pre>' +
      '<button class="link" data-id="' + l.id + '" onclick="rmLetter(this.dataset.id)">Delete</button>';
    box.appendChild(d);
  }
  const lg = document.getElementById('log');
  lg.innerHTML = S.log.length ? '' : '<span class="muted">Nothing yet.</span>';
  for (const e of S.log.slice(0, 20)) {
    const div = document.createElement('div');
    div.textContent = new Date(e.at).toLocaleString() + ' · ' + e.kind + (e.detail ? ' · ' + e.detail : '');
    lg.appendChild(div);
  }
  if (S.publicUrl) document.getElementById('pubstatus').innerHTML =
    'Public page: <a href="' + S.publicUrl + '" target="_blank" rel="noopener">share it</a> — it shows only the last tap.';
}
async function post(u, body) {
  const r = await fetch(u, { method:'POST', headers:{'content-type':'application/json'}, body: JSON.stringify(body||{}) });
  return r.json();
}
async function tap() {
  const b = document.getElementById('alive');
  b.classList.add('done'); b.textContent = 'Saved';
  await post('api/tap');
  setTimeout(() => { b.classList.remove('done'); b.textContent = "I'm alive"; load(); }, 900);
}
async function addLetter() {
  const body = {
    to_name: document.getElementById('l_name').value,
    to_email: document.getElementById('l_email').value,
    subject: document.getElementById('l_subject').value,
    text: document.getElementById('l_text').value,
  };
  const r = await post('api/letters', body);
  if (r.ok) {
    for (const id of ['l_name','l_email','l_subject','l_text']) document.getElementById(id).value = '';
    document.getElementById('newLetter').open = false;
    load();
  } else alert(r.error || 'could not save');
}
async function rmLetter(id) { if (!confirm('Delete this letter?')) return; await post('api/letters/delete', { id }); load(); }
async function saveSettings() {
  const r = await post('api/settings', {
    ownerEmail: document.getElementById('s_owner').value,
    ownerName: document.getElementById('s_name').value,
    windowDays: Number(document.getElementById('s_window').value),
    graceDays: Number(document.getElementById('s_grace').value),
  });
  const p = document.getElementById('saved');
  p.textContent = r.ok ? 'Saved.' : (r.error || 'could not save');
  setTimeout(() => p.textContent = '', 2500);
  if (r.ok) load();
}
document.getElementById('alive').addEventListener('click', tap);
load();
setInterval(load, 30000);
</script>
</body></html>`;
}

function publicPage() {
  return `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Is ${ownerName()} alive?</title>
<style>
  :root { --bg:#111214; --text:#eceef1; --dim:#9aa0a8; --green:#2ea36c; --red:#c4342b; }
  * { box-sizing:border-box; }
  body { margin:0; min-height:100vh; display:flex; align-items:center; justify-content:center;
         background:var(--bg); color:var(--text); font:18px/1.4 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif; }
  main { text-align:center; padding:24px; }
  h1 { font-size:17px; font-weight:500; color:var(--dim); margin:0 0 26px; letter-spacing:.2px; }
  .dot { width:14px; height:14px; border-radius:50%; display:inline-block; margin-right:10px; vertical-align:middle; }
  #line { font-size:30px; font-weight:650; }
  #line.no { color:var(--red); }
  #sub { color:var(--dim); font-size:15px; margin-top:18px; }
</style></head>
<body><main>
  <h1>Is ${ownerName()} alive?</h1>
  <div id="line"><span class="dot"></span><span id="text">checking…</span></div>
  <div id="sub"></div>
</main>
<script>
async function load() {
  try {
    const r = await fetch('api/status');
    const d = await r.json();
    const line = document.getElementById('line');
    const dot = line.querySelector('.dot');
    if (d.alive) {
      line.className = ''; dot.style.background = 'var(--green)';
      document.getElementById('text').textContent = 'Yes. Checked in ' + d.lastText + '.';
      document.getElementById('sub').textContent = '';
    } else {
      line.className = 'no'; dot.style.background = 'var(--red)';
      document.getElementById('text').textContent = d.tapped ? 'No.' : 'Not yet.';
      document.getElementById('sub').textContent = d.tapped ? 'Last check-in ' + d.lastText + '.' : 'No check-in yet.';
    }
  } catch { document.getElementById('text').textContent = 'unreachable'; }
}
load(); setInterval(load, 60000);
</script>
</body></html>`;
}

async function handlePrivate(req, res) {
  const u = new URL(req.url, 'http://x');
  const p = u.pathname;
  // The reminder's "tap here" link: the address the owner opened the app at.
  const host = String(req.headers['x-forwarded-host'] || req.headers.host || '').split(',')[0].trim().toLowerCase();
  if (/^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(host) && !/^(localhost|127\.)/.test(host) && state.privateUrl !== `https://${host}/`) {
    state.privateUrl = `https://${host}/`;
    saveState();
  }

  if (req.method === 'GET' && (p === '/' || p === '/index.html')) return send(res, 200, 'text/html; charset=utf-8', privatePage());
  if (req.method === 'GET' && p === '/icon.png') {
    try { return send(res, 200, 'image/png', fs.readFileSync(ICON)); } catch { return send(res, 404, 'text/plain', 'no icon'); }
  }
  if (req.method === 'GET' && p === '/api/state') {
    return json(res, 200, {
      tapped: !!state.lastTap,
      lastTap: state.lastTap,
      lastText: humanAgo(Date.now() - cycleStart()),
      windowDays: state.windowDays,
      graceDays: state.graceDays,
      ownerEmail: state.ownerEmail,
      ownerName: state.ownerName,
      letters: letters.map((l) => ({ id: l.id, to_name: l.to_name, to_email: l.to_email, subject: l.subject, text: l.text })),
      log: state.log,
      publicUrl: process.env.PUBLIC_URL || '',
    });
  }
  if (req.method === 'POST' && p === '/api/tap') {
    const now = new Date().toISOString();
    state.lastTap = now;
    state.reminderSentAt = null;
    state.lettersSentAt = null;
    logEvent('tap', '');
    saveState();
    return json(res, 200, { ok: true, lastTap: now });
  }
  if (req.method === 'POST' && p === '/api/letters') {
    let b;
    try { b = JSON.parse(await readBody(req) || '{}'); } catch { return json(res, 400, { ok: false, error: 'bad json' }); }
    if (!validEmail(b.to_email)) return json(res, 400, { ok: false, error: 'that email looks wrong' });
    const subject = String(b.subject || '').trim();
    const text = String(b.text || '').trim();
    if (!subject) return json(res, 400, { ok: false, error: 'subject is empty' });
    if (!text) return json(res, 400, { ok: false, error: 'letter text is empty' });
    if (/password|passwd|api[_ -]?key|secret|pin code/i.test(text)) {
      return json(res, 400, { ok: false, error: 'no passwords or secrets in letters' });
    }
    const l = {
      id: crypto.randomBytes(6).toString('hex'),
      to_name: String(b.to_name || '').trim(),
      to_email: b.to_email.trim(),
      subject, text,
      created_at: new Date().toISOString(),
    };
    letters.push(l);
    saveLetters();
    logEvent('letter-added', l.to_email);
    saveState();
    return json(res, 200, { ok: true, id: l.id });
  }
  if (req.method === 'POST' && p === '/api/letters/delete') {
    let b;
    try { b = JSON.parse(await readBody(req) || '{}'); } catch { return json(res, 400, { ok: false, error: 'bad json' }); }
    const before = letters.length;
    letters = letters.filter((l) => l.id !== b.id);
    saveLetters();
    if (letters.length !== before) { logEvent('letter-deleted', String(b.id)); saveState(); }
    return json(res, 200, { ok: true });
  }
  if (req.method === 'POST' && p === '/api/settings') {
    let b;
    try { b = JSON.parse(await readBody(req) || '{}'); } catch { return json(res, 400, { ok: false, error: 'bad json' }); }
    if (b.ownerEmail !== undefined && String(b.ownerEmail).trim() && !validEmail(b.ownerEmail)) {
      return json(res, 400, { ok: false, error: 'that email looks wrong' });
    }
    if (b.ownerEmail !== undefined) state.ownerEmail = String(b.ownerEmail).trim();
    if (b.ownerName !== undefined) state.ownerName = String(b.ownerName).replace(/[<>&"'\r\n]/g, '').trim().slice(0, 40);
    if (b.windowDays !== undefined) {
      const n = Number(b.windowDays);
      if (!(n > 0)) return json(res, 400, { ok: false, error: 'window must be more than 0 days' });
      state.windowDays = n;
    }
    if (b.graceDays !== undefined) {
      const n = Number(b.graceDays);
      if (!(n >= 0)) return json(res, 400, { ok: false, error: 'grace must be 0 or more days' });
      state.graceDays = n;
    }
    logEvent('settings', `window=${state.windowDays}d grace=${state.graceDays}d`);
    saveState();
    await check();
    return json(res, 200, { ok: true });
  }
  return send(res, 404, 'text/plain; charset=utf-8', 'not found');
}

function handlePublic(req, res) {
  const u = new URL(req.url, 'http://x');
  if (req.method === 'GET' && (u.pathname === '/' || u.pathname === '/index.html')) {
    return send(res, 200, 'text/html; charset=utf-8', publicPage());
  }
  if (req.method === 'GET' && u.pathname === '/api/status') {
    const d = statusData();
    return json(res, 200, { alive: d.alive, tapped: d.tapped, lastText: d.lastText });
  }
  return send(res, 404, 'text/plain; charset=utf-8', 'not found');
}

const priv = http.createServer((req, res) => {
  handlePrivate(req, res).catch((e) => send(res, 500, 'text/plain', 'error'));
});
const pub = http.createServer(handlePublic);

priv.listen(PORT_PRIVATE, '127.0.0.1', () => console.log('private on', PORT_PRIVATE));
// The public page is optional: a busy port leaves it off and the private app running.
pub.on('error', (e) => console.log('public page off:', e.code || e.message));
pub.listen(PORT_PUBLIC, '127.0.0.1', () => console.log('public on', PORT_PUBLIC));

tick();
setInterval(tick, 15000);
process.on('SIGTERM', () => { priv.close(); pub.close(); saveState(); process.exit(0); });
