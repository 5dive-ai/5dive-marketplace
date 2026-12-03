#!/usr/bin/env node
// scan-secrets.mjs — the CLI export tripwire's rules, over whole folders or files.
//
// One home for the rules: check-apps imports them from here, and pack-sync runs
// this over every file of a candidate pack (and its PR body) before anything is
// pushed to this PUBLIC repo (DIVE-9871: a push is publication, an unmerged
// branch does not take it back).
//
//   node scripts/scan-secrets.mjs <dir|file>...
//
// Prints one "<path>:<line>: <rule>" per hit ("<path>: credential-file" for a
// file whose NAME is a credential), path relative to the working directory.
// NEVER prints the matched text: a refusal must not become its own leak.
// Exit: 0 clean; 1 one or more hits; 2 usage, or a path it could not read
// (fail closed: a scan that did not run is not a clean scan).
//
// Dependency-free (node:fs/path only).
import { readdirSync, readFileSync, realpathSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

// cmd_pack.sh's _PACK_SECRET_FILE_RE / _PACK_SECRET_*_RULES, mirrored. Keep in step.
export const SECRET_FILE_RE = /(^|\/)(\.env(\.[A-Za-z0-9_-]+)?|credentials(\.(json|ya?ml))?|id_(rsa|ed25519|ecdsa)|.*\.(pem|p12|pfx|keystore)|vault\.key|saved\.(env|hosts|usage))$/;
export const SECRET_RULES = [
  ["private-key-block", /-----BEGIN[A-Z ]*PRIVATE KEY[A-Z ]*-----/],
  ["openai-style-key", /(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}/],
  ["github-token", /(^|[^A-Za-z0-9])gh[pousr]_[A-Za-z0-9]{30,}/],
  ["slack-token", /(^|[^A-Za-z0-9])xox[abposr]-[A-Za-z0-9-]{10,}/],
  ["aws-access-key-id", /(^|[^A-Za-z0-9])AKIA[0-9A-Z]{16}([^0-9A-Z]|$)/],
  ["telegram-bot-token", /(^|[^A-Za-z0-9])[0-9]{8,}:[A-Za-z0-9_-]{30,}/],
  ["assigned-credential", /(BOT_TOKEN|API_?KEY|ACCESS_TOKEN|AUTH_TOKEN|SECRET_KEY|CLIENT_SECRET|PASSWORD|CREDENTIALS?)\s*[:=]\s*['"]?[A-Za-z0-9_./+-]{16,}/],
];

export const isBinary = (buf) => buf.subarray(0, 8000).includes(0);

/** The hits in one file's bytes, as "<label>:<line>: <rule>" (never the match). */
export function scanBuffer(label, buf) {
  const hits = [];
  if (SECRET_FILE_RE.test(label)) hits.push(`${label}: credential-file`);
  if (isBinary(buf)) return hits;
  buf
    .toString("utf8")
    .split("\n")
    .forEach((line, i) => {
      for (const [cls, re] of SECRET_RULES) if (re.test(line)) hits.push(`${label}:${i + 1}: ${cls}`);
    });
  return hits;
}

/** Every file under each path (links and specials are reported, not followed). */
export function scanPaths(paths, cwd = process.cwd()) {
  const hits = [];
  const visit = (p) => {
    const label = relative(cwd, p) || p;
    const st = statSync(p, { throwIfNoEntry: true });
    if (st.isDirectory()) {
      for (const e of readdirSync(p, { withFileTypes: true })) {
        const c = join(p, e.name);
        if (e.isDirectory()) visit(c);
        else if (e.isFile()) hits.push(...scanBuffer(relative(cwd, c), readFileSync(c)));
        else hits.push(`${relative(cwd, c)}: not-a-plain-file`);
      }
    } else if (st.isFile()) hits.push(...scanBuffer(label, readFileSync(p)));
    else hits.push(`${label}: not-a-plain-file`);
  };
  for (const p of paths) visit(p);
  return hits;
}

// realpath both: a symlinked checkout makes import.meta.url the real path.
if (process.argv[1] && realpathSync(fileURLToPath(import.meta.url)) === realpathSync(process.argv[1])) {
  const args = process.argv.slice(2);
  if (!args.length) {
    console.error("usage: scan-secrets.mjs <dir|file>...");
    process.exit(2);
  }
  let hits;
  try {
    hits = scanPaths(args);
  } catch (e) {
    // The code and path only: never a message that could quote file content.
    console.error(`scan-secrets: could not scan (${e.code ?? "error"}${e.path ? ` ${relative(process.cwd(), e.path)}` : ""})`);
    process.exit(2);
  }
  if (hits.length) {
    console.log(hits.join("\n"));
    console.error(`scan-secrets: ${hits.length} hit(s)`);
    process.exit(1);
  }
  console.error(`scan-secrets: clean (${args.join(" ")})`);
}
