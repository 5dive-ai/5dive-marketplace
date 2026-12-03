---
name: family-archive-search
description: Search for ancestors in the archives and databases of the former USSR, Poland, the Baltics, Finland, Central Europe (Germany, Austria, Czechia, Slovakia, Hungary, Romania), the Nordics, Israel and Jewish/Holocaust records, and the emigration countries (USA, Canada, UK, Ireland, Australia, Argentina, Brazil) — the full source catalogue, how to get every login with as few owner taps as possible, and a "searched / not searched" coverage table for every person. Use for any family research job, to answer "what have we already searched", and to check that no database was missed. RU — поиск предков по архивам бывшего СССР, Польши, Балтии, Финляндии и эмиграции: каталог источников и таблица покрытия.
---

# Archive search: source catalogue and rules

This skill sits next to `ex-ussr-kinship-research` (how to prove a link) and `family-chronicle` (recording memories). This one is WHAT to search and how not to forget a database.
Full catalogue: `references/istochniki.md` (core: Russia, war, repression, Belarus/Ukraine, Poland, Finland; checked 30.11.2026, addresses 02.12.2026; in Russian, the archives' own language) and `references/sources-world.md` (every other country, plus the archives that answer only letters, per country; checked 02.12.2026, in English). Each file ends with "Could not verify": never present those rows to the family as certain.

## Order of work on a case

1. **Coverage map before searching.** For each person in the case, list every source in both catalogue files that fits the place and years (country, province/district, period, religion if known). Mark the rest "not relevant" with the reason (e.g. "Finland: none of ours lived there").
2. **Logins: make them yourself first.** From the map, list the sources that need a login (the "Вход" column in the catalogue). A free sign-up you do yourself, now, without asking: register in the 5dive browser in the owner's name with your own email (no email yet: ask the owner for one first, see CLAUDE.md Start here), confirm through the site's mail (the browser reads it), save the password (`printf %s "$PW" | 5dive secret write <SITE>_PASSWORD --connector=tools`). Only what you cannot do yourself (a captcha or security check the browser stops on, payment, a government ID login, the owner's own existing account) goes to the owner, all in ONE message with Connect buttons (`5dive browser connect-request`), not one button at a time. If the 5dive button itself fails, that is a 5dive bug: tell the owner, report it only on their yes, and park a retry (`--park-wake`). Sessions then last for weeks. Never bypass a captcha.
3. **Search.** Every spelling (Cyrillic, Latin, the Polish form, pre-1918 orthography, maiden names, patronymic used as a surname), neighbouring villages, historical place names. Read ALL results; the report says "read N of M".
   **The neighbouring parish, before concluding "not there".** The surname is not in the home parish books → check the neighbouring parishes (a separate church with its own registers within ~10 km) before writing "they did not live here". Which villages belonged to which parish, and from which year the books exist, is in the printed 1870s "Descriptions of the churches and parishes of the … diocese" (often online).
   **Place of birth wider than the village.** Clerks often wrote the township or district centre as the place of birth, not the village itself (e.g. village Zarechye → "born in the town of Sosnovka", the township centre). Search people both by the village and by the township/district centre (and its later names).
4. **Coverage table in the report: always.** At the end of every section: source × person → "searched: found / nothing (N of M)", "not searched: why", "not relevant". This answers "what haven't we searched?" without digging through old reports.
5. **Check.** A namesake is a candidate, not an ancestor. Labels: document / family memory / version. Never search for or name living people.

## Never without the owner's yes
The chronicler never sends letters or requests to archives, civil registry offices, military or security archives (ZAGS, TsAMO, FSB, MVD): only the "where to write" list and drafts (below). Also never: payments, ordering scans, contacting people outside the team, publishing. Never open Google in the box browser (it gives the owner captchas); web search only through WebSearch, or Yandex one query at a time.

## Archive letters: only the "where to write" list
The chronicler does not send letters and does not ask "shall I send it?". The family sends them. Templates and order: `references/pisma-v-arhivy.md` (in Russian, for archives that answer in Russian; translate for others).
- **Which archive:** the "By letter" tables in `references/sources-world.md` give each country's archives and their official "how to request" page; read that page again before drafting (fees and rules change).
- **The list `pisma-kuda-pisat.md`** in the family folder: archive · exact reference (fond / opis / delo, folios, years) · what we ask · why · "online checked: read N of M" · draft.
- **Every new reference** from a report or an AI answer (after a ✔ check) goes on the list in the same turn. A reference not checked against the inventory is marked "unchecked".
- **Online first:** onto the list only when no scan is online ("read N of M"). Check the archive's CURRENT viewer, not only the old portal: archives move scans (Lithuania: epaveldas.lt → EAIS Digital Reading Room, 2022). Read the archive's own FAQ for where scans live now.
- **Cheapest route first, never rank by the fee alone.** A useful file with a high search fee is not a dead end. For every line give the routes in this order and offer the cheapest one that works: (1) scan online, free; (2) a relative reads it in the reading room (order the file by email ahead; ask if own-phone photos are allowed); (3) copies by the exact reference (per-page price); (4) the archive's paid search. Tell the family what the document would show them (e.g. a parish census: who lived in the house, ages → birth years → the next record), so they can judge it. Lesson: a 1926 parish census sat on the list for days as "€300 search, low priority" before anyone mentioned the online check or a visit.
- **One letter per archive:** gather every request to that archive into one line.
- **The applicant is the most direct living descendant**; their full name and address live only in private notes, never on the pages.
- **An answer arrives** (the family forwards it): scans into `docs/`, findings with labels, pages and the feed in the same turn.

## Technical notes
- **gwar.mil.ru (Heroes of the Great War):** the box browser does not trust the Russian root certificate; use curl with `--cacert` (Russian Trusted Root CA + Sub CA 2024). Details in `references/istochniki.md`.
- **pamyat-naroda.ru:** an "I'm not a robot" captcha → a Connect button to the owner; afterwards check with a real record card, not `5dive browser status`.
- **JewishGen:** needs a free login: register it yourself; `5dive browser status` may wrongly say "session expired": look at the "Logged in" line.
- **FamilySearch:** a free account: register it yourself unless the owner already has one they want used; many films can be viewed only at FamilySearch centres. Mass automated collection is against their rules: targeted searches only. How to read (put this in the research job):
  - record search: `https://www.familysearch.org/en/search/record/results?count=100&f.collectionId=<id>&q.surname=<Surname*>&q.givenName=<Name*>`; Cyrillic works, `*` catches endings;
  - from a record → "View Original Document"; close the "Image Attribution" and "Names" pop-ups by clicking at coordinates;
  - Download → "JPG Only" gives the full-resolution frame (the download button in the old viewer `/search/film/<DGS>?i=N` does nothing);
  - read handwriting from a cropped strip of the entry line, not from the shrunken double page;
  - a book without an index: page through it with the "Image N of M" field + Enter, frame by frame, "read N of M".

## Good practice
- **An access mark on every source:** no login (the agent alone) / free login (the agent registers it) / owner's login / captcha / paid / letter. Always start with "no login".
- **Read the whole book.** Once the parish and years are known, read the register or revision list leaf by leaf (400–500 leaves), copying ALL entries for the surname and its variants with the leaf number; unclear → [?], illegible → [illeg.]. This replaces sampling.
- **The loop.** Every newly found person goes straight through every fitting source in the catalogue; new people go back into the loop until the sources or the budget run out.
- **A possible relative** gets a separate card with a checking plan (which document would confirm or rule them out).
- **A timeline with gaps.** Every event from stories and documents on one line, labelled document / family memory / gap; a gap is the next search target.
- **Questions for the family** are collected during the search (the great-grandfather's parents, where they married, whether letters and photos survive) and asked one at a time.
- **"Waiting for you".** One list of everything ONLY the owner can do: their own existing login, a captcha the browser stopped on, a payment, approving a letter, confirming a relationship. Never one button at a time.
- **Where an office does not accept ordinary mail** (Russia's MVD information centres, military enlistment offices): a Russian Post electronic registered letter, zakaznoe.pochta.ru. The family signs in through Gosuslugi and pays; the chronicler prepares the text and attachments.
