#!/usr/bin/env node
// DIVE-9724: a pack's or a team's demo page («See it work» on its listing).
//
// A demo lives in one folder:
//   packs/<id>/demo/        an agent's own demo; build-index.mjs names it in index.json
//                           (`demo`), and `5dive agent export` / `import` carry it.
//   teams/demos/<slug>/     a team's demo. It belongs to the TEAM, not to any member's
//                           pack; teams/index.json names it (`demo`) by hand.
// The folder holds demo.json and exactly the files it names. DEMO.md is the schema.
//
// Dependency-free (node:fs/path only), like check-jobs, so CI needs no install.
//   node scripts/check-demos.mjs [--root <dir>]
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const ROOT = args[0] === "--root" && args[1] ? args[1] : process.cwd();

export const LIMITS = {
  seconds: 90, // lodar 12-01: a short video, about 90 s at most
  examplesMin: 3,
  examplesMax: 6,
  chaptersMax: 8,
  limitsMax: 3,
  askChars: 140,
  resultChars: 240,
  whoChars: 32,
  labelChars: 24,
  limitChars: 120,
  sourceChars: 300,
  videoBytes: 8 * 1024 * 1024,
  imageBytes: 400 * 1024,
};
const FILE_RE = /^[a-z0-9][a-z0-9._-]{0,63}$/;
const IMAGE_EXT = /\.(jpg|jpeg|png|webp)$/;
const KEYS = new Set(["demoVersion", "title", "source", "video", "examples", "limits"]);

// Exported so check-apps.mjs runs the same rules on an app listing's demo/ (DIVE-9816).
export const problems = [];
const bad = (where, what) => problems.push(`${where}: ${what}`);
const str = (v, max) => typeof v === "string" && v.trim().length > 0 && v.length <= max;

// An mp4 whose index (moov) comes after its data (mdat) cannot start playing until it
// has all downloaded, which on a phone is a blank box (wiki: a story video ships faststart).
function faststart(buf) {
  const moov = buf.indexOf("moov");
  const mdat = buf.indexOf("mdat");
  return moov !== -1 && (mdat === -1 || moov < mdat);
}

function checkFile(where, dir, name, kind, used) {
  if (typeof name !== "string" || !FILE_RE.test(name)) return bad(where, `${kind} must be a plain file name in the folder, got ${JSON.stringify(name)}`);
  const p = join(dir, name);
  if (!existsSync(p) || !statSync(p).isFile()) return bad(where, `${kind} ${name} is missing`);
  used.add(name);
  const size = statSync(p).size;
  if (kind === "video") {
    if (!name.endsWith(".mp4")) return bad(where, `video ${name} must be an .mp4`);
    if (size > LIMITS.videoBytes) bad(where, `video ${name} is ${size} bytes, over ${LIMITS.videoBytes}`);
    const head = readFileSync(p);
    if (head.subarray(4, 8).toString("latin1") !== "ftyp") bad(where, `video ${name} is not an mp4 (no ftyp box)`);
    else if (!faststart(head)) bad(where, `video ${name} is not faststart (moov after mdat): re-encode with -movflags +faststart`);
  } else {
    if (!IMAGE_EXT.test(name)) return bad(where, `${kind} ${name} must be a .jpg, .png or .webp`);
    if (size > LIMITS.imageBytes) bad(where, `${kind} ${name} is ${size} bytes, over ${LIMITS.imageBytes}`);
  }
}

export function checkDemoDir(where, dir) {
  const jsonPath = join(dir, "demo.json");
  if (!existsSync(jsonPath)) return bad(where, "demo.json is missing");
  let d;
  try {
    d = JSON.parse(readFileSync(jsonPath, "utf8"));
  } catch (e) {
    return bad(where, `demo.json is not JSON (${e.message})`);
  }
  if (!d || typeof d !== "object" || Array.isArray(d)) return bad(where, "demo.json must be an object");
  for (const k of Object.keys(d)) if (!KEYS.has(k)) bad(where, `unknown key ${k}`);
  if (d.demoVersion !== 1) bad(where, "demoVersion must be 1");
  if (d.title !== undefined && !str(d.title, 40)) bad(where, "title: one short line, at most 40 characters");
  if (d.source !== undefined && !str(d.source, LIMITS.sourceChars)) bad(where, `source: at most ${LIMITS.sourceChars} characters`);
  const used = new Set(["demo.json"]);

  const v = d.video;
  if (!v || typeof v !== "object") bad(where, "video is required: { src, poster, seconds }");
  else {
    checkFile(where, dir, v.src, "video", used);
    checkFile(where, dir, v.poster, "poster", used);
    if (typeof v.seconds !== "number" || v.seconds <= 0 || v.seconds > LIMITS.seconds) bad(where, `video.seconds must be 1-${LIMITS.seconds}`);
    if (v.chapters !== undefined) {
      if (!Array.isArray(v.chapters) || v.chapters.length > LIMITS.chaptersMax) bad(where, `video.chapters: at most ${LIMITS.chaptersMax}`);
      else {
        let last = -1;
        v.chapters.forEach((c, i) => {
          if (!c || typeof c.at !== "number" || c.at < 0 || c.at >= (v.seconds ?? 0) || c.at <= last) bad(where, `video.chapters[${i}].at must rise and stay inside the video`);
          else last = c.at;
          if (!str(c?.label, LIMITS.labelChars)) bad(where, `video.chapters[${i}].label: 1-${LIMITS.labelChars} characters`);
        });
      }
    }
  }

  const ex = d.examples;
  if (!Array.isArray(ex) || ex.length < LIMITS.examplesMin || ex.length > LIMITS.examplesMax) {
    bad(where, `examples: ${LIMITS.examplesMin}-${LIMITS.examplesMax} asks, each with its real result`);
  } else {
    ex.forEach((e, i) => {
      if (!str(e?.ask, LIMITS.askChars)) bad(where, `examples[${i}].ask: 1-${LIMITS.askChars} characters`);
      if (!str(e?.result, LIMITS.resultChars)) bad(where, `examples[${i}].result: 1-${LIMITS.resultChars} characters`);
      if (e?.who !== undefined && !str(e.who, LIMITS.whoChars)) bad(where, `examples[${i}].who: 1-${LIMITS.whoChars} characters`);
      if (e?.screen !== undefined) checkFile(where, dir, e.screen, `examples[${i}].screen`, used);
      for (const k of Object.keys(e ?? {})) if (!["ask", "who", "result", "screen"].includes(k)) bad(where, `examples[${i}] unknown key ${k}`);
    });
  }
  if (d.limits !== undefined) {
    if (!Array.isArray(d.limits) || d.limits.length > LIMITS.limitsMax || !d.limits.every((l) => str(l, LIMITS.limitChars))) {
      bad(where, `limits: at most ${LIMITS.limitsMax} lines of ${LIMITS.limitChars} characters`);
    }
  }
  // Only what the page shows ships: an unnamed file is dead weight in every export.
  for (const f of readdirSync(dir)) if (!used.has(f)) bad(where, `${f} is not named by demo.json`);
}

function dirs(p) {
  return existsSync(p) ? readdirSync(p).filter((n) => statSync(join(p, n)).isDirectory()) : [];
}

// Imported by check-apps.mjs for checkDemoDir only; the repo sweep runs when called directly.
function main() {
  // Agent packs: packs/<id>/demo/.
  let n = 0;
  for (const id of dirs(join(ROOT, "packs"))) {
    const dir = join(ROOT, "packs", id, "demo");
    if (!existsSync(dir)) continue;
    n++;
    checkDemoDir(`packs/${id}/demo`, dir);
  }

  // Teams: teams/demos/<slug>/, and teams/index.json names each one and only those.
  const teamsIndexPath = join(ROOT, "teams", "index.json");
  const companies = existsSync(teamsIndexPath) ? JSON.parse(readFileSync(teamsIndexPath, "utf8")).companies ?? [] : [];
  const named = new Map();
  for (const c of companies) {
    if (c.demo === undefined) continue;
    const want = `teams/demos/${c.slug}/demo.json`;
    if (c.demo !== want) bad(`teams/index.json ${c.slug}`, `demo must be ${want}, got ${JSON.stringify(c.demo)}`);
    named.set(c.slug, c.demo);
  }
  for (const slug of dirs(join(ROOT, "teams", "demos"))) {
    n++;
    if (!named.has(slug)) bad(`teams/demos/${slug}`, "no team in teams/index.json names this demo (its slug or its demo field is wrong)");
    checkDemoDir(`teams/demos/${slug}`, join(ROOT, "teams", "demos", slug));
  }
  for (const [slug, p] of named) if (!existsSync(join(ROOT, p))) bad(`teams/index.json ${slug}`, `demo ${p} does not exist`);

  if (problems.length) {
    console.error(`check-demos: ${problems.length} problem(s)`);
    for (const p of problems) console.error(`  - ${p}`);
    process.exit(1);
  }
  console.log(`check-demos: ${n} demo(s) ok`);
}

// realpath both: a symlinked checkout makes import.meta.url the real path.
if (process.argv[1] && realpathSync(fileURLToPath(import.meta.url)) === realpathSync(process.argv[1])) main();
