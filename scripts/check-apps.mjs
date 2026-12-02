#!/usr/bin/env node
// DIVE-9816: the apps marketplace. One folder per listing:
//
//   apps/<slug>/listing.json     what the catalogue shows (APPS.md is the schema)
//   apps/<slug>/icon.png         the tile's icon (.png/.webp/.jpg)
//   apps/<slug>/shots/           2-3 phone shots, named in listing.json
//   apps/<slug>/demo/            optional, a demo page in DEMO.md's shape
//   apps/<slug>/pack/            the app .gz from `5dive route export`, unpacked:
//                                manifest.json (appFormat 1, one app) + apps/<name>/
//
// `5dive route import <slug>` reads index.json apps[] {slug, path} and fetches
// <path>/manifest.json and every file its `files` map names (cmd_route_app.sh,
// _route_app_fetch_slug). So the map must name exactly the files on disk, with
// their sha256, or an install half-fails.
//
// Refused here, before a stranger installs it: a file that looks like a secret
// (the CLI's export tripwire, mirrored), a personal email address, an app data/
// folder (the owner's own data never travels), and a pack over the size cap.
// The start command each app runs is printed (and written to the job summary) so
// a reviewer reads it before merging.
//
// Dependency-free (node:fs/path/crypto only), like check-demos, so CI needs no install.
//   node scripts/check-apps.mjs [--root <dir>]
import { createHash } from "node:crypto";
import { appendFileSync, existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";
import { checkDemoDir, problems as demoProblems } from "./check-demos.mjs";

export const LIMITS = {
  titleChars: 30,
  lineChars: 80,
  authorChars: 40,
  shotsMin: 2,
  shotsMax: 3,
  iconBytes: 200 * 1024,
  shotBytes: 400 * 1024,
  fileBytes: 1024 * 1024, // one file of the app
  packBytes: 5 * 1024 * 1024, // the whole app: an app is code, usually kilobytes
  packFiles: 300,
};
const SLUG_RE = /^[a-z0-9][a-z0-9_-]{0,63}$/; // the CLI's slug rule (_route_app_open)
const NAME_RE = /^[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?$/; // _route_name_ok
const FILE_RE = /^[a-z0-9][a-z0-9._-]{0,63}$/;
const IMAGE_EXT = /\.(jpg|jpeg|png|webp)$/;
const KEYS = new Set(["listingVersion", "title", "line", "author", "icon", "shots", "demo"]);

// cmd_pack.sh's _PACK_SECRET_FILE_RE / _PACK_SECRET_*_RULES, mirrored. Keep in step.
const SECRET_FILE_RE = /(^|\/)(\.env(\.[A-Za-z0-9_-]+)?|credentials(\.(json|ya?ml))?|id_(rsa|ed25519|ecdsa)|.*\.(pem|p12|pfx|keystore)|vault\.key|saved\.(env|hosts|usage))$/;
const SECRET_RULES = [
  ["private-key-block", /-----BEGIN[A-Z ]*PRIVATE KEY[A-Z ]*-----/],
  ["openai-style-key", /(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}/],
  ["github-token", /(^|[^A-Za-z0-9])gh[pousr]_[A-Za-z0-9]{30,}/],
  ["slack-token", /(^|[^A-Za-z0-9])xox[abposr]-[A-Za-z0-9-]{10,}/],
  ["aws-access-key-id", /(^|[^A-Za-z0-9])AKIA[0-9A-Z]{16}([^0-9A-Z]|$)/],
  ["telegram-bot-token", /(^|[^A-Za-z0-9])[0-9]{8,}:[A-Za-z0-9_-]{30,}/],
  ["assigned-credential", /(BOT_TOKEN|API_?KEY|ACCESS_TOKEN|AUTH_TOKEN|SECRET_KEY|CLIENT_SECRET|PASSWORD|CREDENTIALS?)\s*[:=]\s*['"]?[A-Za-z0-9_./+-]{16,}/],
];
// A listed app is public: a real person's address in its code is their data. The
// reserved example domains (RFC 2606) are fine.
const EMAIL_RE = /[A-Za-z0-9._%+-]+@([A-Za-z0-9-]+\.)+[A-Za-z]{2,}/g;
const EXAMPLE_DOMAIN = /@(([A-Za-z0-9-]+\.)*example\.(com|org|net)|example)$/i;
// What `route export` never packs (PACK_APP_EXPORT_SKIP); in a listing it is a mistake.
const NEVER_DIRS = new Set([".git", "node_modules", ".venv", "venv", "__pycache__", ".cache", ".npm", ".pnpm-store"]);

export const problems = [];
const bad = (where, what) => problems.push(`${where}: ${what}`);
const str = (v, max) => typeof v === "string" && v.trim().length > 0 && v.length <= max && !/[\r\n]/.test(v);

function walk(dir, out = []) {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const p = join(dir, e.name);
    if (e.isSymbolicLink()) out.push({ path: p, link: true });
    else if (e.isDirectory()) walk(p, out);
    else if (e.isFile()) out.push({ path: p, link: false });
  }
  return out;
}

function isBinary(buf) {
  return buf.subarray(0, 8000).includes(0);
}

function checkImage(where, dir, name, kind, maxBytes) {
  if (typeof name !== "string" || !name.split("/").every((s) => FILE_RE.test(s)) || name.split("/").length > 2)
    return bad(where, `${kind} must be a file in the listing folder, got ${JSON.stringify(name)}`);
  if (!IMAGE_EXT.test(name)) return bad(where, `${kind} ${name} must be a .jpg, .png or .webp`);
  const p = join(dir, name);
  if (!existsSync(p) || !statSync(p).isFile()) return bad(where, `${kind} ${name} is missing`);
  const size = statSync(p).size;
  if (size > maxBytes) bad(where, `${kind} ${name} is ${size} bytes, over ${maxBytes}`);
}

// The app itself: what route import will fetch and run.
function checkPack(where, packDir) {
  const mfPath = join(packDir, "manifest.json");
  if (!existsSync(mfPath)) return bad(where, "pack/manifest.json is missing (unpack the .gz from `5dive route export` into pack/)"), null;
  let mf;
  try {
    mf = JSON.parse(readFileSync(mfPath, "utf8"));
  } catch (e) {
    return bad(where, `pack/manifest.json is not JSON (${e.message})`), null;
  }
  if (mf.appFormat !== 1) bad(where, "pack/manifest.json: appFormat must be 1 (an app .gz, not an agent pack)");
  if (!Array.isArray(mf.apps) || mf.apps.length !== 1 || typeof mf.apps[0] !== "object" || !mf.apps[0])
    return bad(where, "pack/manifest.json: apps must hold exactly one app"), null;
  const app = mf.apps[0];
  if (!NAME_RE.test(String(app.name ?? ""))) bad(where, "pack app name must be lowercase letters, digits and dashes");
  const rel = String(app.dir ?? `apps/${app.name}`).replace(/\/$/, "");
  if (!/^apps\/[a-z0-9][a-z0-9_-]*$/.test(rel)) bad(where, `pack app dir must be apps/<name>, got ${JSON.stringify(rel)}`);
  if (app.start !== undefined && !(typeof app.start === "string" && app.start.length > 0 && app.start.length <= 300 && !/[\x00-\x1f]/.test(app.start)))
    bad(where, "pack app start: one command line, up to 300 characters");
  if (app.port !== undefined && !(Number.isInteger(app.port) && app.port >= 1024 && app.port <= 65535)) bad(where, "pack app port: 1024-65535");
  if (mf.note !== undefined && !(typeof mf.note === "string" && Buffer.byteLength(mf.note) <= 2048)) bad(where, "pack note: markdown text, at most 2 KB");
  if (!mf.files || typeof mf.files !== "object" || Array.isArray(mf.files)) return bad(where, "pack/manifest.json: files must map each file to its sha256"), null;

  const onDisk = new Map();
  let bytes = 0;
  for (const f of walk(packDir)) {
    const r = relative(packDir, f.path);
    if (r === "manifest.json") continue;
    if (f.link) {
      bad(where, `pack/${r} is a link; an app carries plain files only`);
      continue;
    }
    onDisk.set(r, f.path);
  }
  for (const [r, p] of onDisk) {
    const segs = r.split("/");
    if (!r.startsWith(`${rel}/`)) bad(where, `pack/${r} is outside the app's folder ${rel}/`);
    if (segs[2] === "data") bad(where, `pack/${r}: the app's data/ folder is the owner's own data and never travels (route export leaves it out)`);
    const skip = segs.find((s) => NEVER_DIRS.has(s));
    if (skip) bad(where, `pack/${r}: ${skip}/ is never packed`);
    // _route_app_fetch_slug fetches only plain names: anything else is a half install.
    if (!segs.every((s) => /^[A-Za-z0-9_.][A-Za-z0-9._-]{0,127}$/.test(s)) || r.includes(".."))
      bad(where, `pack/${r}: a file name route import cannot fetch (letters, digits, . _ - only)`);
    if (SECRET_FILE_RE.test(r)) bad(where, `pack/${r}: credential-file`);
    const buf = readFileSync(p);
    bytes += buf.length;
    if (buf.length > LIMITS.fileBytes) bad(where, `pack/${r} is ${buf.length} bytes, over ${LIMITS.fileBytes}`);
    const want = mf.files[r];
    if (want === undefined) bad(where, `pack/${r} is not in the manifest's files (route import would not fetch it)`);
    else if (createHash("sha256").update(buf).digest("hex") !== want) bad(where, `pack/${r} does not match its sha256 in the manifest`);
    if (!isBinary(buf)) {
      // Never print the match: the report is file:line and the rule, so a refusal
      // does not become its own leak (the CLI tripwire's rule).
      const lines = buf.toString("utf8").split("\n");
      lines.forEach((line, i) => {
        for (const [cls, re] of SECRET_RULES) if (re.test(line)) bad(where, `pack/${r}:${i + 1}: ${cls}`);
        for (const m of line.match(EMAIL_RE) ?? []) if (!EXAMPLE_DOMAIN.test(m)) bad(where, `pack/${r}:${i + 1}: email-address (a listed app is public; use an example.com address or read it from data/)`);
      });
    }
  }
  for (const r of Object.keys(mf.files)) if (!onDisk.has(r)) bad(where, `the manifest names pack/${r}, which is missing`);
  if (onDisk.size > LIMITS.packFiles) bad(where, `pack holds ${onDisk.size} files, over ${LIMITS.packFiles}`);
  if (bytes > LIMITS.packBytes) bad(where, `pack is ${bytes} bytes, over ${LIMITS.packBytes}`);
  if (!onDisk.size) bad(where, "pack holds no app files");
  return { app, files: onDisk.size, bytes };
}

/** One listing folder → its index.json apps[] entry (null when it cannot be read). Records problems. */
export function checkAppDir(root, slug) {
  const where = `apps/${slug}`;
  const dir = join(root, "apps", slug);
  if (!SLUG_RE.test(slug)) bad(where, "the folder name is the install name: lowercase letters, digits, - and _");
  const lp = join(dir, "listing.json");
  if (!existsSync(lp)) return bad(where, "listing.json is missing"), null;
  let l;
  try {
    l = JSON.parse(readFileSync(lp, "utf8"));
  } catch (e) {
    return bad(where, `listing.json is not JSON (${e.message})`), null;
  }
  if (!l || typeof l !== "object" || Array.isArray(l)) return bad(where, "listing.json must be an object"), null;
  for (const k of Object.keys(l)) if (!KEYS.has(k)) bad(where, `listing.json: unknown key ${k}`);
  if (l.listingVersion !== 1) bad(where, "listing.json: listingVersion must be 1");
  if (!str(l.title, LIMITS.titleChars)) bad(where, `title: one line, at most ${LIMITS.titleChars} characters`);
  if (!str(l.line, LIMITS.lineChars)) bad(where, `line: what it does, one line, at most ${LIMITS.lineChars} characters`);
  if (!str(l.author, LIMITS.authorChars)) bad(where, `author: who made it, at most ${LIMITS.authorChars} characters`);
  checkImage(where, dir, l.icon, "icon", LIMITS.iconBytes);
  if (!Array.isArray(l.shots) || l.shots.length < LIMITS.shotsMin || l.shots.length > LIMITS.shotsMax)
    bad(where, `shots: ${LIMITS.shotsMin}-${LIMITS.shotsMax} phone shots`);
  else l.shots.forEach((s, i) => checkImage(where, dir, s, `shots[${i}]`, LIMITS.shotBytes));
  let demo = null;
  if (l.demo !== undefined) {
    if (l.demo !== true) bad(where, "demo: true when demo/ holds a demo page, else leave it out");
    else {
      const before = demoProblems.length;
      checkDemoDir(`${where}/demo`, join(dir, "demo"));
      for (const p of demoProblems.splice(before)) problems.push(p);
      demo = `${where}/demo/demo.json`;
    }
  } else if (existsSync(join(dir, "demo"))) bad(where, "demo/ is here but listing.json does not say demo: true");
  const pack = checkPack(where, join(dir, "pack"));
  if (!pack) return null;
  const entry = {
    slug,
    path: `${where}/pack`,
    name: pack.app.name,
    title: l.title,
    line: l.line,
    author: l.author,
    icon: `${where}/${l.icon}`,
    shots: Array.isArray(l.shots) ? l.shots.map((s) => `${where}/${s}`) : [],
    start: typeof pack.app.start === "string" ? pack.app.start : null,
    files: pack.files,
    bytes: pack.bytes,
  };
  if (demo) entry.demo = demo;
  return entry;
}

/** Every listing, sorted by slug. */
export function appEntries(root) {
  const appsDir = join(root, "apps");
  if (!existsSync(appsDir)) return [];
  return readdirSync(appsDir, { withFileTypes: true })
    .filter((d) => d.isDirectory())
    .map((d) => d.name)
    .sort()
    .map((slug) => checkAppDir(root, slug))
    .filter(Boolean);
}

// realpath both: a symlinked checkout makes import.meta.url the real path.
if (process.argv[1] && realpathSync(fileURLToPath(import.meta.url)) === realpathSync(process.argv[1])) {
  const args = process.argv.slice(2);
  const root = args[0] === "--root" && args[1] ? args[1] : process.cwd();
  const entries = appEntries(root);
  // For the reviewer: what each listed app runs on a customer's box.
  const review = entries.map((e) => `- ${e.slug}: ${e.start ? `runs \`${e.start}\`` : "static files (served as they are)"} · ${e.files} file(s), ${e.bytes} bytes`);
  if (review.length) {
    console.log(`apps and what they run:\n${review.join("\n")}`);
    if (process.env.GITHUB_STEP_SUMMARY) {
      try {
        appendFileSync(process.env.GITHUB_STEP_SUMMARY, `### Apps and what they run on a customer's server\n\n${review.join("\n")}\n`);
      } catch {
        /* the log line above is enough */
      }
    }
  }
  if (problems.length) {
    console.error(`apps: ${problems.length} problem(s):\n  ${problems.join("\n  ")}`);
    process.exit(1);
  }
  console.log(`apps: ${entries.length} listing(s) ok`);
}
