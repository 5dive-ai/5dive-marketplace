# Demo pages («See it work»)

A pack or a team can carry a demo: a short video of real runs and 3-6 example asks,
each with its real result. The 5dive app shows a «See it work» line on that listing
(a team's reads «Learn more: how this team works»). The demo page opens with the
video and ends with the listing's own Hire button. A listing with no demo shows
nothing new.

## Where it lives

| what | folder | who names it |
| --- | --- | --- |
| an agent's demo | `packs/<id>/demo/` | `scripts/build-index.mjs` writes `demo` into `index.json` |
| a team's demo | `teams/demos/<slug>/` | you add `"demo": "teams/demos/<slug>/demo.json"` to the team's `teams/index.json` entry |

A team's demo belongs to the team, never to a member's pack. An agent's demo is part
of the pack: `5dive agent export` carries `demo/` and `5dive agent import` keeps it,
so an author who packs their own agent keeps its demo through export and import.

## demo.json

```json
{
  "demoVersion": 1,
  "source": "Where the run happened, in one line (optional)",
  "video": {
    "src": "video.mp4",
    "poster": "poster.jpg",
    "seconds": 59,
    "chapters": [{ "at": 0, "label": "The ask" }, { "at": 13, "label": "Photos" }]
  },
  "examples": [
    { "ask": "What the owner says", "who": "Who does it (optional)", "result": "What really came back", "screen": "shot.jpg" }
  ],
  "limits": ["What the agent does not do, said plainly (optional, at most 3)"]
}
```

## Rules (`npm run check:demos` enforces them)

- **Real only.** The video and every screen come from a real run: no mockups, no
  made-up numbers. Say where the run happened in `source`.
- **Short.** Video at most 90 s, an `.mp4` with `-movflags +faststart` (otherwise a
  phone shows a blank box until it has the whole file), at most 8 MB. Pictures
  `.jpg`, `.png` or `.webp`, at most 400 KB each.
- **3-6 examples**, each an ask in the owner's words and its real result. Asks of at
  most 140 characters, results of at most 240.
- **Only what the page shows.** The folder holds `demo.json` and the files it names,
  nothing else. Every file name is plain (no folders, no `..`).
- Crop browser address bars out of screens: they carry account and store ids.

The app reads media through jsDelivr (`cdn.jsdelivr.net/gh/5dive-ai/5dive-marketplace@main/...`),
which sends `video/mp4`; raw GitHub sends `application/octet-stream`, which some
phones refuse to play. jsDelivr caches a path for up to a day, so a changed video
gets a NEW file name rather than an overwrite.
