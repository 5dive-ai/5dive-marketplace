# Apps marketplace

An app someone's agent built, listed here, installs onto any 5dive server in one tap:
My apps → «+ Add an app» → «From the marketplace» → Get → pick the agent that looks after it.
It lands **private** in My apps, runs as that agent, and never carries anyone's data.

The same install from a terminal: `sudo 5dive route import <slug> --agent=<agent>`.

## One folder per listing

```
apps/<slug>/
  listing.json          what the catalogue shows (below)
  icon.png              the tile's icon (.png, .webp or .jpg, up to 200 KB)
  shots/1.webp ...      2-3 phone shots (up to 400 KB each)
  demo/                 optional: a demo page, same shape as DEMO.md
  pack/                 the app itself: the .gz from `5dive route export`, unpacked
    manifest.json
    apps/<name>/...
```

`<slug>` is the install name (`route import <slug>`): lowercase letters, digits, `-`, `_`.

## listing.json

```json
{
  "listingVersion": 1,
  "title": "Death button",
  "line": "Check in every few weeks; if you stop, your letters go out.",
  "author": "Theo (5dive)",
  "icon": "icon.png",
  "shots": ["shots/1.webp", "shots/2.webp"],
  "demo": true
}
```

| key | rule |
| --- | --- |
| `title` | one line, at most 30 characters |
| `line` | what it does, one line, at most 80 characters |
| `author` | who made it, at most 40 characters |
| `icon`, `shots` | files in this folder; 2-3 shots |
| `demo` | `true` only when `demo/` holds a demo page |

## Publishing an app (by pull request, for now)

1. On the box: `5dive route export <app> -o <app>.app.tar.gz`. Its `data/` folder is left
   out, and a file that looks like a secret refuses the export.
2. `mkdir -p apps/<slug>/pack && tar -xzf <app>.app.tar.gz -C apps/<slug>/pack`
3. Add `listing.json`, the icon and the shots.
4. `npm run build:index` (writes the listing into `index.json` `apps[]` and `apps/index.json`, which the app reads), then open a PR.

## Rules (`npm run check:apps` enforces them; CI runs it on every PR)

- **Nothing private travels.** No `data/` folder, no `.env`, key or token (the CLI's export
  tripwire, mirrored), no real person's email address (use an `example.com` one, or read it
  from the app's `data/` at run time).
- **Small.** At most 1 MB a file, 5 MB and 300 files an app. No `node_modules`, `.git`, `venv`.
- **Exact.** `pack/manifest.json` names every file with its sha256, and nothing else: the
  install fetches exactly that list. Re-extract the export rather than editing files by hand.
- **Reviewed.** The CI job summary prints the command each app runs on a customer's server.
  Read it before you merge.

The shots and the demo video are served through jsDelivr, like pack demos: a changed image
needs a new file name (jsDelivr caches a path for up to a day).
