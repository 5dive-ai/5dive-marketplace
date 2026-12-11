#!/usr/bin/env python3
"""Page hygiene check for the family site (run: python3 -I pages-lint.py ...). Stdlib only.

pages-lint.py [--junk=<pages-junk.txt>] [--conf=<pages.conf>] [--labels="document|family memory|version|guess"] <site dir|page.html>...

A site dir means every top-level *.html in it (dot files skipped). Prints "file:line: rule: snippet" per problem,
nothing when clean; exit 0 always. pages-check.sh blocks the turn on any line, pages-ack.sh refuses.
Rules (owner 11.12: "it must be in the pack through loops, not instructions nobody follows"):
  junk       a phrase from pages-junk.txt (research chatter, dropped versions, "descendant's guess", "to avoid confusion")
  memo-date  a date stamp on a family-memory label: "(family memory, 3 March)", "<b>Family remembers (3.03):</b>"
  over-100   mutually exclusive version cards in one block add up to more than 100%
  weak       a version at ~5% or less: a leftover
  scan-copy  a document badge opens a scan in an archive viewer (FamilySearch, EAIS, szukajwarchiwach, Yandex Archive…)
             but the same card/paragraph has no saved copy on the site (a link or <img> to a local .jpg/.png/.webp):
             owner 11.12 "show the screenshot when the link goes to a document". Index searches (Geneteka…) are not scans.
Skipped: HTML comments, <template>, <script>, <style>, and any element carrying data-keep="<reason>" (with all inside it):
the escape hatch for an intentional exception. Dates in the news box, <header>, <time> and the "updated" line never trip memo-date.
"""
import glob, os, re, sys
from html.parser import HTMLParser

INLINE = set("a abbr b bdi bdo cite code data dfn em font i kbd label mark q s samp small span strong sub sup time u var".split())
VOID = set("area base br col embed hr img input link meta source track wbr".split())
OPTEND = {"p", "li", "dt", "dd", "tr", "td", "th", "option"}
SKIPTAGS = {"template", "script", "style"}
DOC_CLASSES = {"b-conf", "b-doc"}          # badge classes that mean "document"
MEM_CLASSES = {"b-fam", "b-mem"}           # badge classes that mean "family memory"
VER_CLASSES = {"b-weak", "b-likely", "b-ver"}
SCAN_HOSTS = re.compile(r"familysearch\.org/ark:|familysearch\.org/search/film|eais\.archyvai\.lt|epaveldas\.lt|szukajwarchiwach|"
                        r"metryki\.genealodzy\.pl|raduraksti|ya\.ru/archive|yandex\.ru/archive|obd-memorial\.ru|pamyat-naroda\.ru|"
                        r"podvignaroda\.ru|gwar\.mil\.ru|polona\.pl|archive\.org/details|matricula-online|digitalarkivet|"
                        r"sok\.riksarkivet|arolsen-archives|collections\.arolsen|ais\.ra\.ee|e-archiv|archion\.de|ancestry\.|myheritage\.", re.I)
LOCAL_IMG = re.compile(r"^(?!https?:|//|#|mailto:).*\.(?:jpe?g|png|webp|gif)(?:[?#].*)?$", re.I)
SCAN_BLOCKS = {"p", "li", "td", "figure", "blockquote"}
PCT = re.compile(r"(?:[~≈]\s*)?(\d{1,3})\s*%")
MONTHS = (r"(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|"                       # en (de shares most)
          r"январ|феврал|март|апрел|ма[яй]|июн|июл|август|сентябр|октябр|ноябр|декабр|"  # ru
          r"styczni|lut|marc|kwietni|maj|czerwc|lipc|sierpni|wrze[sś]ni|pa[zź]dziernik|listopad|grudni|"  # pl
          r"січн|лют|берез|квітн|травн|червн|липн|серпн|вересн|жовтн|листопад|грудн|"   # uk
          r"студзен|лютаг|сакавік|красавік|чэрвен|ліпен|жніў|верас|кастрычнік|лістапад|снеж|"  # be
          r"januar|februar|märz|mai|juni|juli|oktober|dezember)\w*")
DATE = (r"(?:\d{1,2}\s+" + MONTHS + r"(?:\s+(\d{4}))?"
        r"|" + MONTHS + r"\s+\d{1,2}(?:,?\s+(\d{4}))?"
        r"|\d{1,2}\.\d{1,2}(?:\.(\d{2,4}))?(?!\d)"
        r"|(\d{4})-\d{2}-\d{2})")
MEM_BUILTIN = ["family memory", "family remembers", "the family remembered", "the family remembers",
               "семья помнит", "со слов семьи", "помнит семья"]


def labels_from(args):
    if args.get("labels"):
        return args["labels"].split("|")
    conf = args.get("conf")
    if conf and os.path.isfile(conf):
        for ln in open(conf, encoding="utf-8", errors="replace"):
            if ln.startswith("labels="):
                return re.sub(r"\s+#.*", "", ln[7:]).strip().split("|")
    return ["document", "family memory", "version", "guess"]


def load_junk(path, out):
    pats = []
    if not path or not os.path.isfile(path):
        return pats
    for n, ln in enumerate(open(path, encoding="utf-8", errors="replace"), 1):
        ln = ln.rstrip("\n").rstrip("\r")
        if not ln.strip() or ln.lstrip().startswith("#"):
            continue
        try:
            pats.append(re.compile(ln, re.I))
        except re.error as e:
            out.append((path, n, "junk-file", "bad regex (%s): %s" % (e, ln[:60])))
    return pats


def year_old(groups):
    for g in groups:
        if g:
            y = int(g)
            if len(g) == 2:
                y += 2000 if y <= 50 else 1900
            return y < 2000            # a historical date with a year, not a stamp
    return False


class Lint(HTMLParser):
    def __init__(self, fn, cfg, out):
        super().__init__(convert_charrefs=True)
        self.fn, self.cfg, self.out = fn, cfg, out
        self.stack = []        # open elements: dict(tag, cls, line, skip, card, badge, text, cards, exempt)
        self.skip = 0          # >0: inside template/script/style/data-keep
        self.seg = []          # current text run: [start, line, text, exempt]
        self.segline = 0

    # --- text runs -----------------------------------------------------
    def flush(self):
        if not self.seg:
            return
        text = "".join(c[2] for c in self.seg)
        def where(off):
            for st, line, t, ex in reversed(self.seg):
                if off >= st:
                    return line + t[:off - st].count("\n"), ex
            return self.seg[0][1], self.seg[0][3]
        def snip(m):
            s = text[max(0, m.start() - 35):m.end() + 35]
            return re.sub(r"\s+", " ", s).strip()
        for p in self.cfg["junk"]:
            for m in p.finditer(text):
                ln, _ = where(m.start())
                self.out.append((self.fn, ln, 'junk "%s"' % re.sub(r"\s+", " ", m.group(0))[:40], snip(m)))
        for p in self.cfg["memo"]:
            for m in p.finditer(text):
                ln, ex = where(m.start())
                if ex or year_old(m.groups()):
                    continue
                self.out.append((self.fn, ln, "memo-date: a family-memory label carries a date stamp, drop the date", snip(m)))
        self.seg = []

    def handle_data(self, d):
        if self.skip:
            return
        for e in self.stack:
            if e["card"] or e["badge"]:
                e["text"].append(d)
            if e["card"] and e.get("h3") is not None and e["h3open"]:
                e["h3"].append(d)
        start = sum(len(c[2]) for c in self.seg)
        ex = any(e["exempt"] for e in self.stack)
        self.seg.append((start, self.getpos()[0], d, ex))

    # --- elements ------------------------------------------------------
    def close_to(self, i):
        while len(self.stack) > i:
            self.pop()

    def pop(self):
        e = self.stack.pop()
        if e["skip"]:
            self.skip -= 1
            return
        if e["tag"] not in INLINE:
            self.flush()
        if e.get("scans") and not e.get("locimg"):
            for ln, href in e["scans"]:
                self.out.append((self.fn, ln, "scan-copy: a document link opens an archive viewer, but no saved copy of the scan is shown here: save it as img/<what>.jpg and link it (keep the archive link beside it)", href[:110]))
        if e["badge"]:
            self.end_badge(e)
        if e["card"]:
            self.end_card(e)
        if e["cards"]:
            self.end_container(e)
        if e["tag"] == "h3":
            for c in self.stack:
                if c["card"]:
                    c["h3open"] = False

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        line = self.getpos()[0]
        if self.skip:
            if tag not in VOID:
                self.stack.append(dict(tag=tag, skip=True))
                self.skip += 1
            return
        # optional end tags
        if tag not in INLINE and tag not in VOID:
            for i in range(len(self.stack) - 1, -1, -1):
                t = self.stack[i]["tag"]
                if t == tag and tag in OPTEND:          # <li> after <li>, <p> after <p>
                    self.close_to(i); break
                if t == "p":                            # any block closes an open <p>
                    self.close_to(i); continue
                break
        if tag not in INLINE:
            self.flush()
        if tag in VOID:
            if tag == "img" and LOCAL_IMG.match(a.get("src") or ""):
                for c in self.stack:
                    c["locimg"] = True
            return
        keep = "data-keep" in a
        if tag in SKIPTAGS or keep:
            self.stack.append(dict(tag=tag, skip=True))
            self.skip += 1
            return
        cls = set((a.get("class") or "").split())
        idc = (a.get("id") or "") + " " + (a.get("class") or "")
        exempt = tag in ("header", "time") or bool(re.search(r"news|upd", idc, re.I))
        e = dict(tag=tag, cls=cls, line=line, skip=False, card="card" in cls, badge="badge" in cls,
                 text=[], cards=[], exempt=exempt, h3=None, h3open=False, pct=None, data_doc="data-doc" in a,
                 locimg=False, scans=[])
        href = a.get("href") or ""
        if (tag == "a" and LOCAL_IMG.match(href)) or (tag == "img" and LOCAL_IMG.match(a.get("src") or "")):
            for c in self.stack:
                c["locimg"] = True
        if tag == "a" and e["badge"] and (cls & DOC_CLASSES or "data-doc" in a) and SCAN_HOSTS.search(href):
            host = next((c for c in reversed(self.stack) if c.get("card")), None) \
                or next((c for c in reversed(self.stack) if c.get("tag") in SCAN_BLOCKS and not c.get("skip")), None)
            if host is not None:
                host["scans"].append((line, href))
        if tag == "h3":
            for c in self.stack:
                if c["card"] and c["h3"] is None:
                    c["h3"] = []; c["h3open"] = True
        self.stack.append(e)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        if tag not in VOID and self.stack and self.stack[-1]["tag"] == tag:
            self.pop()

    def handle_endtag(self, tag):
        for i in range(len(self.stack) - 1, -1, -1):
            if self.stack[i]["tag"] == tag:
                self.close_to(i)
                return
        if tag not in INLINE:
            self.flush()

    # --- versions ------------------------------------------------------
    def is_version(self, e, text):
        if e["cls"] & (DOC_CLASSES | MEM_CLASSES):
            return False
        t = text.lower()
        if e["cls"] & VER_CLASSES:
            return True
        return any(l and l.lower() in t for l in self.cfg["verlabels"])

    def end_badge(self, e):
        text = re.sub(r"\s+", " ", "".join(e["text"])).strip()
        m = PCT.search(text)
        if not m or not self.is_version(e, text):
            return
        n = int(m.group(1))
        card = next((c for c in reversed(self.stack) if c.get("card")), None)
        if card is not None:
            if card["pct"] is None:
                card["pct"] = (n, e["line"])
        elif n <= 5:
            self.out.append((self.fn, e["line"], "weak: a version at ~%d%%: drop it, or mark data-keep=\"<reason>\"" % n, text[:80]))

    def end_card(self, e):
        if e["pct"] is None:
            return
        n, bl = e["pct"]
        title = re.sub(r"\s+", " ", "".join(e["h3"] or [])).strip() or re.sub(r"\s+", " ", "".join(e["text"])).strip()
        title = title[:70]
        if n <= 5:
            self.out.append((self.fn, bl, "weak: a version at ~%d%%: drop it, or mark data-keep=\"<reason>\"" % n, title))
        parent = next((c for c in reversed(self.stack) if not c.get("skip")), None)
        if parent is not None:
            parent["cards"].append((n, bl, title))

    def end_container(self, e):
        cs = e["cards"]
        tot = sum(c[0] for c in cs)
        if len(cs) > 1 and tot > 100:
            parts = " + ".join("~%d%% %s" % (c[0], c[2][:28]) for c in cs)
            self.out.append((self.fn, cs[0][1], "over-100: versions in one block add up to %d%% (each is one answer to the same question: re-weigh to 100%% or less)" % tot, parts[:160]))

    def close(self):
        super().close()
        self.close_to(0)
        self.flush()


def main(argv):
    args, paths = {}, []
    for x in argv:
        if x.startswith("--") and "=" in x:
            k, v = x[2:].split("=", 1); args[k] = v
        elif x in ("-h", "--help"):
            print(__doc__); return
        else:
            paths.append(x)
    out = []
    labels = labels_from(args)
    mem = [l for l in labels[1:2] if l] + MEM_BUILTIN
    memre = "(?:" + "|".join(re.escape(m) for m in sorted(set(mem), key=len, reverse=True)) + ")"
    cfg = dict(junk=load_junk(args.get("junk"), out),
               verlabels=[l for l in labels[2:4] if l] + ["version", "guess", "версия", "догадка"],
               memo=[re.compile(memre + r"\s*(?:[,:;–—]\s*\(?|\()\s*" + DATE, re.I),
                     re.compile(r"\(\s*" + DATE + r"\s*[,:;–—]\s*" + memre, re.I)])
    files = []
    for p in paths:
        if os.path.isdir(p):
            files += sorted(f for f in glob.glob(os.path.join(p, "*.html")) if not os.path.basename(f).startswith("."))
        elif os.path.isfile(p):
            files.append(p)
    for f in files:
        try:
            src = open(f, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        lint = Lint(f, cfg, out)
        lint.feed(src)
        lint.close()
    seen = set()
    for fn, ln, rule, snip in sorted(out, key=lambda r: (r[0], r[1])):
        k = (fn, ln, rule, snip)
        if k in seen:
            continue
        seen.add(k)
        print("%s:%d: %s: %s" % (fn, ln, rule, snip[:160]))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Exception as e:          # never break the hook
        print("pages-lint.py: internal error: %s" % e, file=sys.stderr)
    sys.exit(0)
