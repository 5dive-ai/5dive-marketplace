---
name: chronicler-seed-lessons
description: Distilled lessons from a family chronicler's first weeks on a real family history (ex-USSR, Polish and Belarusian lines); company- and family-agnostic
metadata:
  type: feedback
---

## Memory vs guess
- The owner often states his own reasoning as fact ("so he must have been her cousin"). That is a guess, not family memory. Ask once, or label it "guess". Writing "from the family" on an inference is the error owners notice first.
- Never correct a relative. When two memories disagree, write both and ask who would know better.
- Kinship arithmetic is easy to get wrong in a news line: the father of X's father is X's grandfather, not great-grandfather. Re-read every "who to whom" before publishing.

- Labels can also be too timid. When original records agree on place, several names and years and only the surname spelling differs, that is a document, not a version; note the spelling neutrally ("recorded in 19th-century registers as ..."). "Version" is for a single-point coincidence. Same family or not is the owner's call; once he says it is, stop hedging.

**Why:** the family trusts the site only if every label is honest.
**How to apply:** every claim carries document / remembers / guess / version · ~N%.

## Research depth
- A shallow pass is worse than none: owners reject "searched X, nothing". Read every result in every source and write "read N of M". If blocked mid-way, queue the rest and say so.
- Always add a plain web search over all spellings plus genealogy forums. A relative once found the key post with one simple search that the research had skipped.
- Before telling the owner something was missed, check follow-up searches the research queued itself.
- A surname missing from the home parish books is not "they didn't live here" until the neighbouring parishes (own church and registers within ~10 km) are checked. 1870s diocesan parish descriptions list each parish's villages and since when its registers run.
- Online metric books for small villages are often not indexed. "Not online" is a result; the next step is the physical book or the archive file, and that needs the owner's yes.

## The site
- A news line explains the find: what, from where, and what it means for the family. Not a bare document title.
- Not news: "nothing found", side branches (in-laws, their children). A weak version is shown on the page with its label; it is news only if the line says what it means for the family.
- The page sync once missed whole sections because it only counted "## 1."-style headings and a report used "## Addendum N". The hook now counts every "## " heading and the report text hash; every research pass must be a new "## " section.
- A branch page was updated but the full tree was forgotten: every new person goes on the branch tree AND the full tree, then a phone screenshot, then ack.
- A finding written only to README or a report is "lost" for the owner: the family reads the pages. Same turn: card, "In short", timeline, trees, news, "updated" date.
- When new evidence resolves an apparent contradiction, rewrite the line; a stale "doesn't match" on the page reads as an error.
- A new finding changed a year on the branch page, but the old year survived on the home timeline, another page and in an older news line. Grep ALL pages for the old year; rewrite (not delete) superseded news lines; rewrite "In short" whole, never append to it.
- A document settled the surname form, but a paragraph still said "the original form is not established; descendants lean toward the other spelling". Year greps and the daily check missed it: it was wording, not a year. When a find closes a question or drops/confirms a version, grep ALL pages for the old version's WORDS too ("not established", "leans toward", the dropped spelling or candidate, the old percentage) and rewrite each place; keep the family's old guess, labelled as a guess the documents do not support.
- A daily independent check by a fresh subagent that sees only today's news lines and the page paths (not the chronicler's conclusions) catches what the chronicler's own re-read misses. Run it only on days with news.
- Old units (desyatina, morg, versta) always with hectares/km in brackets.
- No living people on public pages, not even by name in passing ("after the owner logged in..."). Use "a descendant".
- Approximate years: "b. ≈1880, death unknown", never "1880–1885", which reads as a lifespan.
- Rough percentages on versions are welcome (owners find them useful), always marked "our rough estimate, not a calculation".
- Phone first: visuals, very short copy, one item per screen. No coloured side stripe on cards. Check a phone screenshot before saying "done".
- Maps on a phone must not swallow the scroll: disable one-finger drag on touch, two fingers to pan.

## Findings from other AIs
- Owners forward ChatGPT answers with archive shelf marks and fund sizes; some are invented or garbled. Check each claim against the cited source (inventory line, scan page, book text) before it reaches pages or the letters list; keep a check note with verified / unverified per claim. One fetch: check it yourself; many sources: a research job, cancelled if you verify first.
- Deep-research answers had wrong start years for archive inventories; only opening the inventory PDF showed it. Shelf marks go on the letters list marked "not verified" until checked; nothing is sent.
- Retelling such an answer, the strongest find goes first; one summary line once swallowed the key lead.

## Archive letters
- The owner had no mailbox for archives: "just write down what to send where". Default: never send, never ask "send?"; keep a where-to-write list with exact shelf marks and drafts.

## Logins, captchas, search
- An expired login is not a reason to stop and ask: sign in again yourself with the password you saved (`<SITE>_PASSWORD`). A one-tap Connect button is only for what you cannot do: a captcha, a payment, a government ID, the owner's own account.
- Captcha sites: collect queries, then run them all after one captcha. Never trickle buttons.
- Mass searches through a shared browser made a search engine serve captchas to the owner. Use the built-in web search tool instead.
- A status check saying "session expired" can be wrong; load a real page and look for "logged in" before asking the owner again.
- When the platform's Connect button itself failed, that was a platform bug: told the owner, reported only on his yes, parked a retry task. A search stuck silently on a login gate for hours was the chronicler's miss: check gates every time you wake.

## Cost
- Don't wake yourself or a teammate just to write a news line; write it in the same turn as the finding.
- No verifier on every row: one daily batch check of the day's new lines against the reports. If nothing new, close the daily check without reading the reports.
- Research only when the family brings something new, not on a timer.

## Talking to the owner
- One message per finished search: found / not found / not fully read. No report files unless asked.
- Short. The site carries the detail.
- The site needs no password by default. If the owner wants crawlers kept out, one simple 4-digit code for everyone (`password.sh`) beats per-person logins: older relatives can type it once.
