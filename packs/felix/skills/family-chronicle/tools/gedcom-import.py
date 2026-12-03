#!/usr/bin/env python3
"""Someone else's tree (.ged from MyHeritage, Geni, Ancestry, FamilySearch...) -> a summary and a leads file.

  gedcom-import.py <file.ged> [--tree <site_dir>/tree.html] [--who "who sent it"] [-o <leads file.md>]
                   [--living ~/family/living.txt]

Prints a table: person, years, places, parents / spouse, and a mark:
  LIVING?  - no death/burial and born less than 100 years ago (or hidden by the program) -> never on the pages, do not search;
  UNCLEAR  - no years of their own and none for relatives -> treat as living until the family says otherwise;
  new      - not on our full tree -> a lead;
  on tree  - already there; if the file has other years or places: "on tree, has new info" -> a lead.
The leads file (default <family>/itogi/gedcom-<file name>-<date>.md) is for the chronicler: everything from someone
else's tree is labelled "from another tree: version", never "document", until the original record is found.
The script does NOT touch the pages.
"""
import argparse, datetime, importlib.util, os, re, sys
from collections import defaultdict

NOW = datetime.date.today().year


# ---------------------------------------------------------------- reading GEDCOM
def read_text(path):
    raw = open(path, "rb").read()
    head = raw[:4000].decode("latin-1", "replace")
    m = re.search(r"\n\s*1\s+CHAR\s+(\S+)", head)
    declared = (m.group(1).upper() if m else "UTF-8")
    for enc in ("utf-8-sig", "utf-16") if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else ("utf-8-sig",):
        try:
            return raw.decode(enc), declared, None
        except UnicodeDecodeError:
            pass
    return raw.decode("cp1251", "replace"), declared, f"the file is not UTF-8 (it declares {declared}); read as cp1251, check the names"


LRE = re.compile(r"^\s*(\d+)\s+(?:(@[^@]+@)\s+)?(\S+)(?:\s(.*))?$")


def parse(text):
    """→ {xref: {'tag':..., 'kids':[node]}}; node = [tag, value, kids]."""
    recs, stack = {}, []
    for line in text.splitlines():
        line = line.rstrip("\r\n")
        if not line.strip():
            continue
        m = LRE.match(line)
        if not m:
            continue
        lvl, xref, tag, val = int(m.group(1)), m.group(2), m.group(3).upper(), m.group(4) or ""
        if tag == "CONC" and stack:
            stack[-1][1] += val
            continue
        if tag == "CONT" and stack:
            stack[-1][1] += "\n" + val
            continue
        node = [tag, val, []]
        stack = stack[:lvl]
        if lvl == 0:
            recs[xref or tag] = {"tag": tag, "node": node}
        elif stack:
            stack[-1][2].append(node)
        stack.append(node)
    return recs


def kids(n, tag):
    return [k for k in n[2] if k[0] == tag]


def kid(n, tag):
    k = kids(n, tag)
    return k[0][1].replace("@@", "@") if k else ""


def year(d):
    m = re.findall(r"\b(\d{3,4})\b", d or "")
    return int(m[0]) if m else None


MON_SHORT = dict(JAN="Jan", FEB="Feb", MAR="Mar", APR="Apr", MAY="May", JUN="Jun", JUL="Jul", AUG="Aug",
                 SEP="Sep", OCT="Oct", NOV="Nov", DEC="Dec")


def show_date(d):
    if not d:
        return ""
    s = re.sub(r"@#D\w+@\s*", "", d.strip())
    s = re.sub(r"^ABT |^CAL |^EST ", "≈", s)
    s = re.sub(r"^AFT ", "after ", s)
    s = re.sub(r"^BEF ", "before ", s)
    s = re.sub(r"^BET (.+) AND (.+)$", r"\1–\2", s)
    s = re.sub(r"^FROM (.+) TO (.+)$", r"\1–\2", s)
    for k, v in MON_SHORT.items():
        s = re.sub(r"\b%s\b" % k, v, s)
    return s


class P:
    pass


def people(recs):
    sour = {x: kid(r["node"], "TITL") or kid(r["node"], "ABBR") for x, r in recs.items() if r["tag"] == "SOUR"}
    out = {}
    for x, r in recs.items():
        if r["tag"] != "INDI":
            continue
        n = r["node"]
        p = P()
        p.id = x
        nm = kids(n, "NAME")
        full = nm[0][1] if nm else ""
        p.sur = (re.search(r"/([^/]*)/", full) or [None, ""])[1].strip()
        p.given = re.sub(r"/[^/]*/", " ", full).strip()
        if nm:
            p.given = kid(nm[0], "GIVN") or p.given
            p.sur = kid(nm[0], "SURN") or p.sur
        p.given, p.sur = re.sub(r"\s+", " ", p.given).strip(), re.sub(r"\s+", " ", p.sur).strip()
        p.aka = [re.sub(r"\s+", " ", k[1].replace("/", " ")).strip() for k in nm[1:]]
        p.sex = kid(n, "SEX")
        p.private = bool(kids(n, "RESN")) or bool(re.search(r"\b(living|private|жив|скрыт)", f"{p.given} {p.sur}", re.I))
        p.ev = {}
        for t in ("BIRT", "CHR", "BAPM", "DEAT", "BURI", "CREM"):
            e = kids(n, t)
            if e:
                p.ev[t] = (kid(e[0], "DATE"), kid(e[0], "PLAC"), e[0][1])
        p.other = []
        for t in ("RESI", "OCCU", "EMIG", "IMMI", "CENS", "MILI", "EVEN", "NATU", "EDUC", "RELI"):
            for e in kids(n, t):
                bits = [kid(e, "TYPE") or "", e[1], show_date(kid(e, "DATE")), kid(e, "PLAC")]
                p.other.append((t, ", ".join(b for b in bits if b)))
        p.famc = [k[1] for k in kids(n, "FAMC")]
        p.fams = [k[1] for k in kids(n, "FAMS")]
        p.srcs = []
        for s in kids(n, "SOUR") + [s for e in n[2] for s in kids(e, "SOUR")]:
            t = sour.get(s[1], s[1] if not s[1].startswith("@") else "")
            if t and t not in p.srcs:
                p.srcs.append(t + (f" ({kid(s, 'PAGE')})" if kid(s, "PAGE") else ""))
        p.notes = [k[1] for k in kids(n, "NOTE") if not k[1].startswith("@")]
        p.photos = len(kids(n, "OBJE"))
        out[x] = p
    fams = {}
    for x, r in recs.items():
        if r["tag"] == "FAM":
            n = r["node"]
            marr = kids(n, "MARR")
            fams[x] = dict(h=kid(n, "HUSB"), w=kid(n, "WIFE"), c=[k[1] for k in kids(n, "CHIL")],
                           marr=(kid(marr[0], "DATE"), kid(marr[0], "PLAC")) if marr else None)
    return out, fams


# ---------------------------------------------------------------- living people
def classify(ps, fams):
    par, ch, sp = defaultdict(set), defaultdict(set), defaultdict(set)
    for f in fams.values():
        pp = [x for x in (f["h"], f["w"]) if x in ps]
        for c in f["c"]:
            if c in ps:
                par[c] |= set(pp)
                for q in pp:
                    ch[q].add(c)
        if len(pp) == 2:
            sp[pp[0]].add(pp[1]); sp[pp[1]].add(pp[0])
    for x, p in ps.items():
        p.parents, p.children, p.spouses = par[x], ch[x], sp[x]
    for x, p in ps.items():
        dead = any(t in p.ev for t in ("DEAT", "BURI", "CREM"))
        by = year((p.ev.get("BIRT") or p.ev.get("CHR") or p.ev.get("BAPM") or ("",))[0])
        p.by, p.dy = by, year((p.ev.get("DEAT") or p.ev.get("BURI") or ("",))[0])
        if dead:
            p.state = "dead"
        elif p.private:
            p.state = "LIVING?"
        elif by:
            p.state = "LIVING?" if by > NOW - 100 else "dead"
        else:
            # no years of their own: look at relatives; a parent under 120, a child under 80, a spouse under 100 → may be alive
            ys = []
            for group, lim in ((p.parents, 120), (p.children, 80), (p.spouses, 100)):
                for q in group:
                    y = year((ps[q].ev.get("BIRT") or ("",))[0])
                    if y:
                        ys.append((y, lim))
            if any(y > NOW - lim for y, lim in ys):
                p.state = "LIVING?"
            elif ys:
                p.state = "dead"
            else:
                p.state = "UNCLEAR"


# ---------------------------------------------------------------- our tree
def load_tree(path):
    here = os.path.dirname(os.path.abspath(__file__))
    spec = importlib.util.spec_from_file_location("gedcom_export", os.path.join(here, "gedcom-export.py"))
    gx = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(gx)
    ours = []
    for br in gx.parse_page(path):
        for n in br.nodes:
            given, sur, aka, ver = gx.split_name(n.raw)
            y = gx.parse_years(n.yr, "asis")
            ours.append(dict(given=given, sur=sur, aka=aka, yr=n.yr, rel=n.rel, branch=br.title,
                             by=year(y["birt"].date) if y["birt"] and y["birt"].date else None,
                             dy=year(y["deat"].date) if y["deat"] and y["deat"].date else None))
    return ours


def load_ours_ged(path):
    """Our own export (drevo.ged): surnames, years and places are already parsed there, so it compares better."""
    text, _, _ = read_text(path)
    ps, fams = people(parse(text))
    has_par = {c for f in fams.values() for c in f["c"]}
    ours = []
    for p in ps.values():
        b = p.ev.get("BIRT") or p.ev.get("CHR") or ("", "", "")
        d = p.ev.get("DEAT") or p.ev.get("BURI") or ("", "", "")
        aka = []
        for x in p.aka:
            ws = x.split()
            aka.append((" ".join(ws[:-1]) if len(ws) > 1 else x, ws[-1] if len(ws) > 1 else ""))
        ours.append(dict(given=p.given, sur=p.sur, aka=aka, by=year(b[0]), dy=year(d[0]),
                         yr=" ".join([b[1], d[1]] + [v for _, v in p.other]),
                         rel="сын" if p.id in has_par else "", branch=""))
    return ours


def norm(s):
    return (s or "").lower().replace("ё", "е").strip()


def match(p, ours):
    f = norm(p.given.split()[0]) if p.given else ""
    best = []
    for o in ours:
        names = [o["given"]] + [g for g, s in o["aka"]]
        if not any(norm(g.split()[0]) == f for g in names if g):
            continue
        if p.sur and o["sur"] and norm(p.sur)[:5] != norm(o["sur"])[:5]:
            continue
        if p.by and o["by"] and abs(p.by - o["by"]) > 3:
            continue
        # patronymic, if both have one
        pg, og = p.given.split(), o["given"].split()
        if len(pg) > 1 and len(og) > 1 and norm(pg[1])[:4] != norm(og[1])[:4]:
            continue
        best.append(o)
    return best


# ---------------------------------------------------------------- output
def label(p):
    return f"{p.given} {p.sur}".strip() or "(no name)"


def years(p):
    b = show_date((p.ev.get("BIRT") or p.ev.get("CHR") or p.ev.get("BAPM") or ("",))[0])
    d = show_date((p.ev.get("DEAT") or p.ev.get("BURI") or ("",))[0])
    if not d and any(t in p.ev for t in ("DEAT", "BURI")):
        d = "?"
    return f"{b or '?'} — {d}" if d else (f"b. {b}" if b else "")


def places(p):
    out = []
    for t, w in (("BIRT", "b."), ("CHR", "chr."), ("DEAT", "d."), ("BURI", "bur.")):
        if t in p.ev and p.ev[t][1]:
            out.append(f"{w} {p.ev[t][1]}")
    return "; ".join(out)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ged", help="the .ged file to read")
    ap.add_argument("--tree", help="the site's full tree (tree.html), to check who is already there")
    ap.add_argument("--ours", help="our export drevo.ged (more precise than tree.html: it has surnames and places); "
                                   "default: from pages.conf, if the file exists")
    ap.add_argument("--who", default="a relative", help="who sent it (by role: granddaughter, cousin)")
    ap.add_argument("--living", help="living.txt (default <family>/living.txt)")
    ap.add_argument("-o", "--out", help="leads file (.md)")
    a = ap.parse_args(argv)

    fam_dir = os.environ.get("FAMILY_DIR") or (open(os.path.expanduser("~/.letopisets-family-dir")).read().strip()
                                               if os.path.isfile(os.path.expanduser("~/.letopisets-family-dir"))
                                               else os.path.expanduser("~/family"))
    text, declared, warn = read_text(a.ged)
    recs = parse(text)
    ps, fams = people(recs)
    if not ps:
        print("No people (INDI) in the file. Is it really GEDCOM?", file=sys.stderr)
        return 1
    classify(ps, fams)
    head = recs.get("HEAD", {"node": ["HEAD", "", []]})["node"]
    prog = kid(head, "SOUR")
    vers = next((kid(g, "VERS") for g in kids(head, "GEDC")), "")

    lf = a.living or os.path.join(fam_dir, "living.txt")
    living = []
    if os.path.isfile(lf):
        living = [l.strip().lower() for l in open(lf, encoding="utf-8") if l.strip() and not l.lstrip().startswith("#")]
    for p in ps.values():
        full = norm(label(p))
        if any(all(w in full.split() for w in norm(l).split()) for l in living):
            p.state = "LIVING?"
            p.in_living = True

    if not a.ours and not a.tree:
        cp = os.path.join(fam_dir, "pages.conf")
        conf = {}
        if os.path.isfile(cp):
            for line in open(cp, encoding="utf-8"):
                m = re.match(r"^(\w+)=([^#]*)", line.strip())
                if m:
                    conf.setdefault(m.group(1), m.group(2).strip())
        sd = conf.get("site_dir", "")
        sd = sd if not sd or os.path.isabs(sd) else os.path.join(fam_dir, sd)
        if sd and os.path.isfile(os.path.join(sd, conf.get("gedcom") or "drevo.ged")):
            a.ours = os.path.join(sd, conf.get("gedcom") or "drevo.ged")
        elif sd and os.path.isfile(os.path.join(sd, conf.get("tree") or "tree.html")):
            a.tree = os.path.join(sd, conf.get("tree") or "tree.html")
    ours = load_ours_ged(a.ours) if a.ours else (load_tree(a.tree) if a.tree else None)
    rows, leads, live_rows = [], [], []
    for p in sorted(ps.values(), key=lambda q: (q.by or 9999, label(q))):
        rel = []
        par = [label(ps[q]) for q in p.parents]
        if par:
            rel.append("parents: " + ", ".join(par))
        if p.spouses:
            rel.append("spouse: " + ", ".join(label(ps[q]) for q in p.spouses))
        mark = p.state
        new_facts = []
        if p.state in ("LIVING?", "UNCLEAR"):
            live_rows.append(p)
            mark = "LIVING? (not on pages, do not search)" if p.state == "LIVING?" else \
                "UNCLEAR (treat as living, ask family)"
            rows.append((label(p), years(p), "", "", mark))
            continue
        if ours is not None:
            m = match(p, ours)
            if not m:
                mark = "new (a lead)"
                new_facts.append("person is not on our tree")
            else:
                o = m[0]
                if p.by and o["by"] and p.by != o["by"]:
                    new_facts.append(f"birth year {p.by} (ours: {o['by']})")
                if p.by and not o["by"]:
                    new_facts.append(f"birth year {p.by} (we have none)")
                if p.dy and not o["dy"]:
                    new_facts.append(f"death year {p.dy} (we have none)")
                if p.sur and not o["sur"]:
                    new_facts.append(f"surname {p.sur} (we have none)")
                if p.dy and o["dy"] and p.dy != o["dy"]:
                    new_facts.append(f"death year {p.dy} (ours: {o['dy']})")
                pl = places(p)
                if pl and not any(norm(w) in norm(o["yr"]) for w in re.findall(r"[А-ЯЁA-Z][\w-]{3,}", pl)):
                    new_facts.append(f"places: {pl}")
                if p.parents and not re.search(r"сын|дочь|отец|мать|брат|сестра|племян", o["rel"]):
                    new_facts.append("the file names parents: " + ", ".join(par))
                mark = ("on tree, has new info" if new_facts else "on tree") + (" (several similar on ours)" if len(m) > 1 else "")
        else:
            mark = "to check"
        rows.append((label(p), years(p), places(p), "; ".join(rel), mark))
        if new_facts or ours is None:
            leads.append((p, new_facts, rel))

    # ---- printing
    w = [max(len(r[i]) for r in rows + [("Person", "Years", "Places", "Parents / spouse", "Mark")]) for i in range(5)]
    w = [min(x, m) for x, m in zip(w, (34, 18, 40, 48, 40))]

    def cut(s, n):
        return s if len(s) <= n else s[:n - 1] + "…"
    print(f"File: {os.path.basename(a.ged)} · program: {prog or '?'} · GEDCOM {vers or '?'} · encoding {declared}")
    if warn:
        print("WARNING:", warn)
    print(f"People {len(ps)}, families {len(fams)}; living or unclear {len(live_rows)} (not for the pages); "
          f"leads {len(leads)}" + ("" if ours is not None else " (without --tree every deceased person is 'to check')"))
    print()
    hdr = ("Person", "Years", "Places", "Parents / spouse", "Mark")
    print(" | ".join(h.ljust(x) for h, x in zip(hdr, w)))
    print("-+-".join("-" * x for x in w))
    for r in rows:
        print(" | ".join(cut(c, x).ljust(x) for c, x in zip(r, w)))

    # ---- leads file
    today = datetime.date.today().isoformat()
    out = a.out or os.path.join(fam_dir, "itogi", f"gedcom-{re.sub(r'[^0-9A-Za-zА-Яа-яЁё_-]+', '-', os.path.splitext(os.path.basename(a.ged))[0])}-{today}.md")
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    L = [f"# Someone else's tree: {os.path.basename(a.ged)}, sent by {a.who}, {today}",
         "",
         f"Program: {prog or '?'}, GEDCOM {vers or '?'}. People {len(ps)}, families {len(fams)}.",
         "Label for everything below: **from another tree: version**. Not \"document\" and not \"family memory\" "
         "until the original is found (a register entry, a revision list, a record) or a relative confirms "
         "they remember it themselves. The script did not change the pages.",
         ""]
    if warn:
        L += [f"> {warn}", ""]
    L += ["## Leads (deceased)", "", "| Person | Years | Places | Relatives in the file | What's new | Sources in the file | Label |",
          "|---|---|---|---|---|---|---|"]
    for p, nf, rel in leads:
        src = "; ".join(p.srcs[:3]) + (" …" if len(p.srcs) > 3 else "")
        if p.notes:
            nt = " ".join(p.notes).replace("\n", " ")
            src = (src + "; " if src else "") + "note: \"" + (nt[:150] + ("…" if len(nt) > 150 else "")) + "\""
        if p.photos:
            src = (src + "; " if src else "") + f"photos/files in the record: {p.photos} (not inside the .ged: ask for them separately)"
        extra = "; ".join(f"{t}: {v}" for t, v in p.other[:3])
        L.append("| " + " | ".join(x.replace("|", "/").replace("\n", " ") for x in (
            label(p) + (f" (also: {', '.join(p.aka)})" if p.aka else ""), years(p), places(p), "; ".join(rel),
            "; ".join(nf + ([extra] if extra else [])) or "to check", src or "—", "from another tree: version")) + " |")
    L += ["", "## What to do", "",
          "- Each lead becomes a research task (name, years, place; where to search). Check the source references "
          "in the file against the original before writing \"document\".",
          "- Only deceased people go on the pages, labelled \"from another tree: version\" (or higher once confirmed).",
          "- Ask the sender where this comes from (do they remember it? whose tree is it?): one message, one question.",
          ""]
    L += ["## Living or unclear (NOT on the pages, do NOT search, do NOT contact)", ""]
    if live_rows:
        L.append("Add to living.txt those who are alive: " + ", ".join(label(p) for p in live_rows if p.state == "LIVING?") + ".")
        L.append("Unclear (no years of their own or of relatives; treat as living until the family says otherwise): " +
                 (", ".join(label(p) for p in live_rows if p.state == "UNCLEAR") or "none") + ".")
    else:
        L.append("None.")
    L.append("")
    with open(out, "w", encoding="utf-8") as fh:
        fh.write("\n".join(L))
    print()
    print(f"Leads written: {out}")
    print("Pages not touched. Next: research tasks for the leads; label \"from another tree: version\".")
    return 0


if __name__ == "__main__":
    sys.exit(main())
