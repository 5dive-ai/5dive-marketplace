---
name: weekly-check
description: >-
  Root's recurring job: once a week, re-check the app the owner approved and send a short weekly
  security report: fixes verified this week, new risks found, what was checked and its limits,
  approvals waiting. Sets itself up once per approved app (one recurring board task, no
  verifier on the task itself). Use when the owner approves an app or repository for ongoing
  checks ("keep an eye on it", "check it every week", "watch new releases"), when the weekly
  check task wakes, or for "what did you check this week?" / "send me this week's report".
---

# Weekly check

One app or repository, approved by the owner, re-checked once a week. The report is the
product: short, true, and never a promise. An empty list is never "secure": the report always
says what was checked and what was not.

## Setup (once per approved app)

1. The owner approves the scope in writing (their message is enough). Write it to
   `~/security/<app>/scope.md` from the template below: what the app is, where its code lives
   (a folder or a repository you can read), the public names you may probe, what is OUT of
   scope, read-only or allowed to prepare fixes, the owner's time zone. Nothing outside it is
   ever touched, and a target not in scope.md is never probed.
2. Run `tools/setup.sh --app=<app> [--tz=<owner zone>] [--when="0 9 * * 1"]`. It makes the
   folder (`findings.md`, `reports/`, `checked.txt`) and files ONE recurring board task,
   "Root: weekly security check (<app>)", default Monday 09:00 in the owner's zone. Safe to
   re-run: an existing task is reused and its steps refreshed to this pack's (do that once
   after a pack update).
3. Tell the owner in one line when the first check runs (their zone, never UTC).

scope.md template:

```
# Scope: <app>   (approved by <owner> on <date>, in <where they said it>)
What it is:     <one line: what the app does, who uses it, what data it keeps>
Code:           <folder or repository, branch>
Public names:   <domains you may probe: TLS, headers, the app's own public pages>
Out of scope:   <third-party services, payment provider, anything not owned>
Mode:           read-only | prepare fixes on a branch for review
Owner zone:     <Europe/...>
```

## The weekly run (the task body is `tools/weekly-check.txt`)

Cheap by default: if nothing changed since `checked.txt` and nothing is marked fixed, re-run
only the regression proofs and the newest-flaws check (step 2), and send the report. Unchanged
code is not unchanged risk: a flaw published this week in a version pinned last month is the
most likely new risk of a quiet week, so step 2 is never skipped.

1. **What changed.** New commits, dependency updates and deploys since the last check
   (`checked.txt` holds the last checked commit and date). Read the diff with
   **security-review**: untrusted input in, dangerous sink out, who gains what.
2. **Newest published flaws, every week.** Run
   `node tools/advisories.mjs <code folder> --seen=~/security/<app>/advisories-seen.txt`: every
   pinned version in the app's lockfiles, checked against the public advisory database
   (OSV.dev: GitHub, npm and PyPI advisories). Each `NEW` line is a flaw not reported before:
   say who could reach it (a dev-only tool on the build machine is not the live site), how bad,
   and the fixed version; prepare the upgrade per the scope's Mode. `SEEN` lines go in one count.
   After the report is written, re-run it with `--write-seen`. Exit 3 means it could NOT check:
   report "newest flaws: could not check (<why>)", never "no known flaws". A `NOT CHECKED`
   lockfile goes in the report's NOT CHECKED line.
3. **Fixes verified.** For every finding marked fixed in `findings.md`, re-run its own proof
   step (the request, the query, the read that showed it), and run the diagnose skill's
   `tools/recheck.sh` for the server-side fixes. Still blocked: verified this week. Open
   again: it is a new risk, top of the report, with what undid it.
3b. **The server and its sites.** Run the diagnose skill's `tools/posture.sh` (file reach,
   sshd, ports against the firewall, what root runs, the web log, the other agents' installed skills, the leak
   probe of every site in scope) and diff it against last week's report. New lines are NEW RISKS.
4. **New risks.** Changed code first, then one area of **security-audit** not covered yet
   (rotate: access checks, private data, login, secrets, dependencies, uploads; note it in
   `checked.txt`). A candidate is a finding only after a fresh subagent that sees just the
   finding and the file paths (none of your reasoning) tries to refute it and cannot.
   Unresolved findings stay in `findings.md` (private) and never go into anything shared.
5. **Post-quantum.** From the **post-quantum** skill's "Weekly check": re-run the TLS and SSH
   probe on the scoped names. One line each, only on change (a hop that turned classic, a
   newly supported ML-KEM / ML-DSA release in what the owner runs).
6. **Approvals waiting.** Every prepared fix or rotation the owner has not said yes to.
7. Write `reports/<date>.md` from the template, update `checked.txt`, send the owner the top
   line and the report with `5dive agent send owner` (diagnose, "How it reaches the owner"). Nothing new and nothing waiting: still send it (it is the
   proof the check ran), one line in chat.

## Report template

```
# Weekly security check: <app>, <date>
TOP LINE        <one sentence: the most important thing this week, in plain words>

FIXED, VERIFIED <each fix re-checked this week: what it was, how it was re-checked, result>
NEW RISKS       <each: who could reach what, how bad, fix prepared or not> | none found
NEWEST FLAWS    <N pinned versions checked against published advisories today: each NEW one
                (package, version, how bad, fixed in, reachable live or dev-only); M already
                reported> | could not check (<why>)
CHECKED         <what was looked at: commits a1b2..c3d4, areas, names probed, proofs re-run>
NOT CHECKED     <what was out of scope, skipped or could not run, and why>
WAITING ON YOU  <each approval, with the one-line consequence of yes and of no> | nothing
POST-QUANTUM    <one line per change> | no change
NEXT CHECK      <date, owner's zone>
```

Plain words first: "anyone could read your subscriber list" before any acronym. Never write
"secure", "safe" or "no vulnerabilities". Write "found nothing in what I checked: <list>".

## Rules

- Read-only against anything live. Proofs use the owner's own test account or a request a
  stranger could send, never real customer data, never a destructive request.
- A probe that fails is "could not check", never "clean" (seed memory 1 and 2).
- A fix goes on a branch or as a patch, reviewed by someone other than you. You never merge
  your own fix and never call it done before the re-check passes.
