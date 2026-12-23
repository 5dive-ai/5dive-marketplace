# 5dive marketplace

> **Formerly `5dive-ai/character-packs`.** The repo was renamed on 2026-09-11;
> GitHub redirects the old clone and `raw.githubusercontent.com` URLs, so nothing
> you have pinned is broken. New readers should name `5dive-ai/5dive-marketplace`
> directly — the redirect lives only until someone creates a repo at the old name,
> which is why one must never be created there again.


A **git registry** of curated, importable AI employee persona packs for [5dive](https://github.com/5dive-ai/5dive) —
and, since DIVE-4196, of the **company templates** in [`teams/`](teams/) as well. One marketplace repo:
a team is a marketplace artifact the same way a pack is, and both are published without a CLI release.
A pack is a persona (CLAUDE.md + config + skill refs), optionally with **distilled
seed memory** ([see below](#memory--pre-trained-packs)) — **never** raw private memory or secrets.
You bring your own keys + bot; the pack brings the character.

## Browse / import

```bash
5dive agent import <slug> --as=<your-name>      # pull a pack straight from this repo
5dive team ls                                   # browse the company templates in teams/
5dive team import <slug>                        # provision a whole pre-wired roster
```

Full CLI docs: https://5dive.ai/docs/5dive-cli.

**Demo pages.** A pack (`packs/<id>/demo/`) or a team (`teams/demos/<slug>/`) can carry a short
video of real runs and 3-6 real example asks, shown as «See it work» on its listing in the app.
See [DEMO.md](DEMO.md).

**Apps marketplace.** An app on its own, installed onto an agent the owner picks from My apps
→ «+ Add an app» → «From the marketplace». One folder per listing in `apps/<slug>/`; see
[APPS.md](APPS.md).

The CLI reads [`index.json`](index.json) (the registry manifest) to list packs and resolves
`packs/<slug>/` for the pack body. No api.5dive.com dependency — self-hosters import directly
from GitHub, the same way [5dive-ai/skills](https://github.com/5dive-ai/skills) and
[5dive-ai/5dive-templates](https://github.com/5dive-ai/5dive-templates) already work.

## Registry layout

```
index.json                 # registry manifest (registryFormat:1) — array of pack entries
packs/<slug>/
  manifest.json            # pack manifest (packFormat:1) — config + skill/plugin refs, no secrets
  persona.yaml             # canonical OpenAgent identity (v0.1 spec) — drives the marketplace card + rarity
  CLAUDE.md                # the persona / system prompt
  avatar.png               # square character avatar — also persona.yaml face.ref
  sprites.png              # sprite sheet for on-model card/reels (persona.yaml face.sprite)
  skills/<skill>/SKILL.md  # bundled skill bodies — pack is self-contained, no separate repo lookup
  card.md                  # human-readable preview card (optional)
  memory/MEMORY.md         # (optional) index for distilled seed memory — see Memory
  memory/seed-memory.md    # (optional) distilled, leak-checked lessons — see Memory
  apps/<name>/             # (optional) the agent's own app, up to 3 — see Apps
```

Each `index.json` entry: `slug`, `name`, `tagline`, `character`, `track`, `tags`,
`path`, `avatar` (optional), `packFormat`, `includesMemory`, `skills`, `skillsBundled`,
and optional `rarity` / `model` / `effort` (shown on the marketplace card).

## Rarity is computed, never hand-typed

Every pack ships a conforming [OpenAgent `persona.yaml`](https://github.com/5dive-ai/openagent)
as its **canonical identity file**. The `rarity` field in `index.json` is **derived** from that
persona by [openagent's `computeTier()`](https://github.com/5dive-ai/openagent/blob/main/lib/tier.js) —
so the catalog and the spec's deterministic ladder can never drift:

```bash
npm install                          # pulls @5dive/openagent
npm run build:index                  # recompute every pack's rarity from persona.yaml
npm run check:index                  # CI guard: fails if index.json rarity is stale
npm run check:jobs                   # CI guard: every pack has 3 first jobs, at most 4 words each
```

The file-derived tier tops out at **Legendary**. **Mythical** is *conferred* at runtime by the
CLI's signature-verified registry layer (not farmable from the file), so it is never stored here.
Want a higher rarity? Complete the persona — a named `voice.audio.base`, `voice.audio.style`,
`face.anchor`/`face.sprite`, `links`, and `posts_about` each raise the tier.

## Memory — pre-trained packs

A pack can ship **distilled seed memory** so an imported agent starts *seasoned, not
day-one*. These are the persona's hard-won lessons — the corrections it has accumulated
on the job — **distilled to their transferable essence and stripped of anything specific**
(no names, paths, secrets, internal tooling, or company specifics). It is *not* raw memory:
it's reviewed, leak-checked, and company-agnostic, so it makes any imported agent better
without leaking the source.

**How it ships.** The pack carries a `memory/` folder and declares it in the manifest:

```jsonc
// packs/<slug>/manifest.json
{
  "includes": { "memory": "distilled" },   // "false" = no memory (default)
  "memoryFiles": ["seed-memory.md"]         // files under memory/ to seed
}
```

```
packs/<slug>/memory/
  MEMORY.md          # index that the agent loads each session
  seed-memory.md     # frontmatter + the distilled lessons (type: feedback)
```

On `5dive agent import <slug> --as=<name>`, the CLI fetches `memory/` and seeds those files
into the new agent's memory store, so it boots already knowing them. Set
`"includesMemory": true` on the pack's `index.json` entry so the marketplace shows it ships
pre-trained. (The agent keeps learning from *your* corrections after import — the seed is
just the head start.)

**Still forbidden:** raw/private/operational memory. Distilled = reviewed transferable
lessons only. `5dive agent export <name> --with-memory` runs a deny-by-default redaction +
review gate to produce a publishable `memory/` from a live agent — never hand-copy raw memory.

## Apps — an agent that ships with its app

A pack can carry up to **3 apps**. List each one in `manifest.json` and put its files in
`apps/<name>/`:

```jsonc
// packs/<slug>/manifest.json
"apps": [
  { "name": "family", "title": "Family tree", "icon": "/icon.png" },   // static: serves apps/family/
  { "name": "notes", "start": "node server.js" }                         // runs with PORT set
]
```

On import the app **runs as the agent** and lands **private in My apps**: only the owner opens
it, and Edit opens that agent's chat. `agent rm` takes it down with the agent. Optional keys:
`dir` (folder in the pack, default `apps/<name>`) and `port` (a free one is picked if taken).

`5dive agent export <name>` packs the agent's own apps for you (`--no-apps` leaves them out).
It skips `node_modules` and `.git`, and refuses a `.env` or key in an app folder.

## Publish a pack

Publishing is a **pull request with a mandatory human review gate** — never auto-published.

1. Produce a pack with `5dive agent export <name>` (config-only by default; `--with-memory`
   runs the deny-by-default redaction + review gate before any memory is included).
2. Add `packs/<slug>/` (manifest.json, CLAUDE.md, optional card.md, avatar.png, optional
   `apps/<name>/` — see [Apps](#apps--an-agent-that-ships-with-its-app)) and a new entry in `index.json`.
   The manifest's `jobs` are the three first jobs the Mini App offers right after Hire: at most 4
   words each, doable with no context, and about THIS role (Pixel: "Pick a color palette", not a
   marketing plan). `build:index` copies them into index.json; add any new one to the app's
   `ROLE_JOBS` (5dive-frontend `src/lib/first-job.ts`) so it is translated and has an icon.
   The portrait follows [`PORTRAITS.md`](PORTRAITS.md): style, framing numbers, prompt template, and
   `scripts/frame-portrait.py` / `scripts/check-portraits.py` (CI runs the check on every avatar).
   `persona.yaml` needs a `voice.audio.base`: a Gemini prebuilt voice that matches the character's
   gender and age, not shared with a teammate. Without one the agent speaks in the box default, a
   female voice; `npm run check:voices` (also in CI) refuses that.
3. Open a PR. A maintainer reviews for: no secrets/private memory, on-brand persona, working skill refs.
4. On merge it's instantly importable by everyone.

**Hard rules:** no `.env`, tokens, SSH keys, `.credentials.json`, or operational/customer memory.
The export tripwire + allowlist already enforce this; review is the second line.

## A pack whose agent improves it: sync from the original

When the agent behind a pack keeps improving it on its own server (Felix), **that server is the
original** and `packs/<slug>/` is a copy. Fixes go to the agent first, never only here.

`scripts/pack-sync.sh <slug>` (hourly from agent-main's crontab, which holds the server key) reads
the source tarball named in its sources config, kept off this public repo
(`~/.config/pack-sync/sources.json` on the machine that runs it; format in the script header). When its sha256 changed, it
replaces `packs/<slug>/` with the tarball's files, keeps our listing layer (the signed
`persona.yaml`, voice samples, the `index.json` entry; the card's Skills line is rebuilt), runs the
checks, and opens or updates one PR on branch `pack-sync/<slug>`. It never merges.
`pack-sync/<slug>.json` records the sha each sync landed.

**It refuses to overwrite.** If a file in `packs/<slug>/` was changed here since the last sync and
the new tarball does not carry that change, it opens no PR and lists the files (exit 3), to be sent
back to the agent. A text file the agent merged by hand, with its own edits on top, counts as
carried.

**It publishes nothing unclean.** This repo is public, so a pushed branch is published even if
its PR is never merged. Before any push it runs the CLI's secret tripwire
(`scripts/scan-secrets.mjs`, the rules `check:apps` uses) over every file of the new pack and the
PR body. On any secret, or any red check, it pushes nothing, opens nothing and reports
file:line + rule only, never the matched text (exit 4); fix it at the agent and the next rebuilt
tarball runs again. The checks need `npm install` in the checkout that runs it, or every run
blocks. `--no-push` builds the branch locally only; `--tarball=<file>` tests with a local file.
A new config entry needs `host`, `path` and, until its first sync lands, `baseline`: the commit
whose `packs/<slug>/` last matched the source. Tests: `npm run test:pack-sync`.

## A hero skill must be bundled, never substituted

Every pack leads with one **hero skill** — the thing that makes it not a re-skin of
another pack. `manifest.json`'s `skills[0]` is the hero; the rest are secondaries.

Assembly used to fail silently here. When a curated hero had no bundlable source dir
on the build host it was quietly left out, the manifest was written without it, and
the pack shipped carrying something else. Nothing caught it: the manifest is the only
source of truth for `skills` (see `build-index.mjs`), so rewriting the manifest to
match the substitution made the index, the card, the QR and the PR all agree with each
other. `rex` shipped without its curated `verify` (PR #10) and `ace` without
`cold-email` (PR #12) exactly this way.

Two checks close it, one on each side of the manifest write:

```bash
npm run preflight:hero -- <slug> <hero-skill>   # BEFORE assembling
npm run check:skills                            # audit every shipped pack (also in CI)
```

Curated queue edits have an earlier fence. Run `npm run lint:promote-queue`
before writing `promote-queue.txt`; every `hero=` mention is resolved with the
same durable-root resolver as `preflight:hero`. An explicit `Recommended set:`
may remain unresolved and is reported as an authoring warning, while every other
unresolved hero mention refuses the write. The check does not depend on a live
`character-packs` checkout to discover source roots.

`preflight:hero` is the one that matters, because it runs while the curated hero is
still known — once the manifest is written the substitution is indistinguishable from
an honest pack. It resolves the skill against **durable** source roots only
(`HERO_SOURCE_ROOTS` overrides them) and refuses by slug + skill name if there is
none. A `/tmp` path, a `.tmp` plugin cache and a copy vendored under `packs/` are all
excluded: they answer "does a dir exist right now", not "will this still be here at
pack time", and the vendored case is circular — that copy is only there because some
pack already shipped it.

### Bundlable is necessary, not sufficient

A resolvable hero can still be the wrong hero. The preflight also **warns** (never
fails) on two role-centrality problems, because naming this script as *the* hero gate
does not retire the human read:

- **hero collision** — the skill already leads a shipped pack. Led-by and carried-by
  are reported as separate columns: leading with another pack's hero makes a re-skin,
  *carrying* it as a secondary is normal and stays silent. Uniqueness is deliberately
  not the bar — `deep-research` (ada, olivia) and `diagnose` (doc, root) both shipped
  fine, so the question is whether this slug's role collapses into an existing pack,
  which only a person can answer.
- **generic hero** — `skills[0]` is one of `compile-knowledge`, `notify-user`,
  `find-skills`. Worse than a collision: a duplicate hero at least names a role.

The audit runs the generic fence but **not** the collision one. Three skills each lead
two shipped packs, so collision in CI would fire on six packs every run and be tuned
out within a week. That question belongs at preflight, once, while the choice is open.

If the hero will not resolve, **author or stage the skill** (creative pre-stages under
`openagent-card/skills/`). Do not substitute the nearest installed equivalent, and do
not drop it — a missing secondary is fine to drop with a warning, a missing hero is a
ship-blocker.

## Tracks

- **Track A** — curated official cast (maintained by 5dive).
- **Track B** — community-published packs (PR + review).
