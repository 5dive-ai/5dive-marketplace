# Family knowledge base (wiki) — format

One folder, `~/family/wiki/`. Markdown files linked with `[[slug]]`; opens in Obsidian as a vault.
It is the ONLY source the pages are written from. Example names below are invented.

```
wiki/
  index.md                    three lines: one per branch → index-<branch>.md, voprosy-<branch>.md
  index-<branch>.md           People / Places / Documents / Questions / Unattached images: one line per file
  voprosy-<branch>.md         open questions, each with "Working version: … (version, ~N%)"; namesakes ruled out; living people (role only)
  lyudi/<translit>-<year|nd>.md   one per ancestor or named dead relative
  mesta/<translit>.md         village, parish, district, with year-by-year admin history
  dokumenty/<translit>.md     one per record or source: what it is, reference/URL, what it says, whom it names, read in original or index only
```
(Folder names stay as they are; the tools use them. File contents are in the family's language.)

## Person file
```markdown
---
name: john-peter-example-1890
description: John Peter Example, 1890, Exampleton; 1914 wounded; 1926 back in Exampleton; 1937 deported
branch: exampleton
status: dead | unknown
---
# John Peter Example (1890 – ?)
**Who:** the storyteller's grandfather's brother → chain to a known person.
**Names in documents:** every spelling (Example, Exampleski, Jan Examplewicz).

## Timeline
| Year | Event | Label | Source |
|---|---|---|---|
| 1890 | Born, Exampleton | document (birth record) | report § 3; dokumenty/births-exampleton |
| 1914 | Wounded | document (card) | … |
| 1926 | Recorded in Exampleton again | document (index) | … |
| ≈1930–33 | Deported | version (owner's correction DD.MM) | … |

## Family
- parents: [[peter-example-1860]] · brothers: … · spouse: … · children: …
## Not known
## Contradictions and corrections
(sources that disagree, both wordings with refs; owner's corrections with date)
## Images
![Birth record 1890, no. 12: what it shows, where from](../../reports/evidence/birth-1890.jpg)
```

## Place file (standard for every ancestral village)
```markdown
---
name: exampleton
description: Exampleton (Examplów), Riverside district; parish of St Nicholas; home of the Examples
branch: exampleton
---
# Exampleton (every spelling: Examplów, Eksamplton)
**Where:** river, coordinates, km to the district town and to the family's other villages.
**Who lived here:** [[john-peter-example-1890]], …

## Timeline
| Year | Event | Label | Source |
|---|---|---|---|
| 1536 | First mention, estate of … | document (published charter) | … |
| 1796 | Owner …, 196 serfs | document (gazetteer) | … |
| 1879 | Parish: 13 villages, registers from 1799 | document (diocese description) | … |
| 1897 / 1917 / 1926 | Households and people | document (census, map) | … |
| 1921 / 1939 / 1944 | Border moved: state, province, district | document | … |
| 1941–44 | Occupation; burned / deported / killed (numbers) | document | … |
| 1930s / 2009 | Collective farm / today | … | … |

## Story of the place
Five short parts, each sentence with its label and source: **who owned the land** · **church and parish** (where the family's registers are) · **borders and rulers, year by year** · **the war years** · **what is left today**. Only what the sources say; a gap is written as a gap.
## Archives
(funds that hold this place's registers, censuses, land and farm records — each one also in the letters list)
## Contradictions and corrections
## Images
(old maps, church photo, gazetteer page — linked, with source)
```

Rules
- Labels as on the pages: document · family memory · version (~N%) · descendant's guess · unchecked. A fact seen only on a page and nowhere in a source = "unchecked (page only)".
- Living people get NO file: role only, marked LIVING, and their name in `living.txt` (wiki-export.py drops every line marked LIVING or, on a Russian site, ЖИВОЙ/ЖИВАЯ).
- Images are linked, never copied; caption = what it shows, date, source.
- Every event in the person's life goes in the Timeline in order, including the ones a page sentence skips (returned home, moved, sentence served where). Before writing any sentence about a person, read their Timeline top to bottom: what came before and after, who else was involved, do the article/years match.
- New finding → the person/document file first, then the pages, same turn.
- Building a branch from scratch: one subagent per branch reads the report, the page and the memories IN FULL ("read N of M"), writes the files, and returns the list of contradictions between page and report. Fix every contradiction on the pages the same turn.
