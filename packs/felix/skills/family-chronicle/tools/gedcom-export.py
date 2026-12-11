#!/usr/bin/env python3
"""Full site tree (tree.html) -> GEDCOM 5.5.1, UTF-8, for Geni, MyHeritage, FamilySearch.

  gedcom-export.py                      (everything from pages.conf: tree.html -> <site_dir>/drevo.ged)
  gedcom-export.py <tree.html> -o <file>.ged [--overrides fix.json] [--surname <branch>=<Surname>]
                   [--living ~/family/living.txt] [--report]

Sites with tree-data.js (the full tree as data, drawn by tree-chart.js; tree.html loads it or it sits next to it):
the GEDCOM is built from that file, not from boxes. Parents are explicit (f / m) → FAM records (each tree's root
couple is a FAM too, its "wed" line the NOTE); sex from s; years from y, read as below; the label from src
(document / family memory / version, in the words of the data's ui.src); note, the brothers and sisters (sib) and
"the link to the parents is a version" (link: "ver") go into NOTE. A file with "demo": true (the template's
invented example) is never exported. Overrides for it are keyed by the person's id: {"persons": {"<id>": {"dead":
true, "skip": true, "name": "Given /Surname/", "sex": "F", "label": "...", "note": "...", "source": [...]}}}.
The rest of this text is about the older HTML tree (boxes in tree.html).

What it takes: only people already shown on the full tree (it holds no living people), and only what is written there.
  * nodes: chronicler template (.node/.rel/.nm/.yr, .pair, .row, .node.version, .node.ds = dashed);
          anything with the data-demo attribute (the template's invented example family) is skipped
          or compact tree (.kt-n/.kt-rel/.kt-nm/.kt-yr, lines .kt-c/.kt-hl by column);
  * links: from the relation caption ("сын Петра", "жена Ивана", "отец Петра и Павла"; other languages too:
    "son of Peter", "syn Piotra", "Sohn von Peter"; your own words: pages.conf kin=son:...|daughter:...),
    cross-checked against the tree lines (where there are any); mismatches go to the report;
  * years: ≈1850 -> ABT, "после 1864" (after) -> AFT, "до 1900" (before) -> BEF, "ок. 1885–1910" -> BET ... AND ...,
    "примерно" / "по возрасту" (estimated / from age) -> EST, "?" instead of the death year -> DEAT Y;
    exact dates before 14.02.1918 are Old Style by default (Orthodox registers): DATE holds the Gregorian
    conversion, the original date and the reason go in a NOTE (--old-style=julian: @#DJULIAN@, =asis: as is);
  * the label (документ / со слов семьи / версия / догадка / неточно: document / family memory / version /
    guess / uncertain) and the caption go into the person's NOTE;
    "?" in a name -> version, name written without "?"; name variants in brackets -> a second NAME (TYPE aka);
  * everyone shown is deceased (the pages hold no living people) -> without a death date "1 DEAT Y" is written;
    but someone born less than 100 years ago with no death on the page is NOT exported (may be alive)
    unless the overrides say "dead";
  * a clan node ("Ивановы из Заречья", the Ivanovs of Zarechye, no relation caption) is not a person:
    it becomes a note on the children.
With no arguments: the tree, the file name (gedcom=, default drevo.ged) and the address come from the family's
pages.conf, overrides from <family>/itogi/gedcom-popravki.json, living people from <family>/living.txt.

Overrides (JSON) add what the node caption does not say; key "branch:name as on the tree" or "branch:name|caption":
  {"surnames": {"<branch>": "Surname"},
   "persons": {"ivanovy:Пётр Иванович": {
       "label": "документ", "source": ["register 1850", "family memory"],
       "name": "Пётр Иванович /Иванов/", "aka": ["Петро /Иванов/"], "sex": "M",
       "birt": {"date": "ABT 1850", "plac": "village, district, province", "note": "..."}, "deat": {...}, "chr": {...},
       "resi": [{"date": "1926", "plac": "..."}], "buri": {"plac": "..."}, "emig": {...}, "occu": {"value": "peasant"},
       "events": [{"tag": "EVEN", "type": "missing in action", "date": "1941"}],
       "note": "...", "drop_rest": ["caption fragment already parsed into fields"],
       "mother_of": ["child's name as on the tree"],   (for a wife from a "жена ..." caption: she is these children's mother)
       "inherit_alt": true,                            (children get the surname in brackets: "Иванов (Иванчук)")
       "dead": true, "skip": true}},
   "family_notes": {"Пётр Иванович+Мария": "married in 1875"}}
Changes nothing on the site. Exit code 2: a name from living.txt was found (no file is written).
"""
import argparse, datetime, html.parser, json, os, re, sys
from collections import OrderedDict, defaultdict

# ---------------------------------------------------------------- HTML → lightweight tree
VOID = {"br", "img", "hr", "meta", "link", "input", "wbr", "source", "area", "col", "base", "embed", "param", "track"}


class El:
    __slots__ = ("tag", "attrs", "kids", "parent")

    def __init__(self, tag, attrs, parent):
        self.tag, self.attrs, self.kids, self.parent = tag, dict(attrs), [], parent

    @property
    def cls(self):
        return set((self.attrs.get("class") or "").split())

    def text(self):
        out = []
        for k in self.kids:
            out.append(k if isinstance(k, str) else k.text())
        return "".join(out)

    def els(self):
        return [k for k in self.kids if isinstance(k, El)]

    def walk(self):
        for k in self.els():
            yield k
            yield from k.walk()

    def find(self, c):
        for e in self.walk():
            if c in e.cls:
                return e
        return None


class P(html.parser.HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.root = El("root", {}, None)
        self.cur = self.root

    def handle_starttag(self, tag, attrs):
        e = El(tag, attrs, self.cur)
        self.cur.kids.append(e)
        if tag not in VOID:
            self.cur = e

    def handle_startendtag(self, tag, attrs):
        self.cur.kids.append(El(tag, attrs, self.cur))

    def handle_endtag(self, tag):
        e = self.cur
        while e is not None and e.tag != tag:
            e = e.parent
        if e is not None and e.parent is not None:
            self.cur = e.parent

    def handle_data(self, d):
        self.cur.kids.append(d)


def clean(s):
    s = (s or "").replace("\u00ad", "").replace("\u00a0", " ")
    return re.sub(r"\s+", " ", s).strip()


# ---------------------------------------------------------------- names and grammatical cases
MALE_A = {"никита", "илья", "фома", "кузьма", "савва", "лука", "фока", "мина", "сила", "иона", "кирилла",
          "юра", "вася", "ваня", "петя", "коля", "миша", "саша", "женя", "сеня", "федя", "гриша", "лёша", "алёша"}
REL_M = {"отец", "сын", "муж", "брат", "племянник", "внук", "дед", "дядя", "прадед", "свёкор", "тесть", "зять"}
REL_F = {"мать", "дочь", "жена", "сестра", "племянница", "внучка", "бабушка", "тётя", "прабабушка", "невестка"}
REL_RE = re.compile(r"^(отец|мать|сын|дочь|жена|муж|брат|сестра|племянник|племянница)\s+(.+)$", re.I)
# Relation words in other languages: word → Russian key (inside the script, links are worked out in Russian).
# Custom words: pages.conf kin=son:fils,hijo|daughter:fille  (keys are English, see KIN_EN)
KIN_EN = {"father": "отец", "mother": "мать", "son": "сын", "daughter": "дочь", "wife": "жена", "husband": "муж",
          "brother": "брат", "sister": "сестра", "nephew": "племянник", "niece": "племянница"}
KIN = {k: v for k, v in KIN_EN.items()}
KIN.update({w: w for w in ("отец", "мать", "сын", "дочь", "жена", "муж", "брат", "сестра", "племянник", "племянница")})
for _words, _ru in [
        ("ojciec", "отец"), ("matka", "мать"), ("syn", "сын"), ("córka corka", "дочь"), ("żona zona", "жена"),
        ("mąż maz", "муж"), ("brat", "брат"), ("siostra", "сестра"), ("bratanek siostrzeniec", "племянник"),
        ("bratanica siostrzenica", "племянница"),                                                   # pl
        ("батько тато", "отец"), ("мати", "мать"), ("донька дочка", "дочь"), ("дружина", "жена"),
        ("чоловік", "муж"), ("сестра", "сестра"), ("небіж", "племянник"), ("небога", "племянница"),  # uk
        ("бацька", "отец"), ("маці", "мать"), ("дачка", "дочь"), ("жонка", "жена"),                   # be
        ("vater", "отец"), ("mutter", "мать"), ("sohn", "сын"), ("tochter", "дочь"), ("ehefrau frau", "жена"),
        ("ehemann mann", "муж"), ("bruder", "брат"), ("schwester", "сестра"), ("neffe", "племянник"),
        ("nichte", "племянница"),                                                                    # de
        ("père pere", "отец"), ("mère mere", "мать"), ("fils", "сын"), ("fille", "дочь"), ("épouse epouse femme", "жена"),
        ("époux epoux mari", "муж"), ("frère frere", "брат"), ("sœur soeur", "сестра"), ("neveu", "племянник"),
        ("nièce niece", "племянница"),                                                               # fr
        ("padre", "отец"), ("madre", "мать"), ("hijo figlio", "сын"), ("hija figlia", "дочь"), ("esposa moglie", "жена"),
        ("esposo marido", "муж"), ("hermano fratello", "брат"), ("hermana sorella", "сестра"),
        ("sobrino nipote", "племянник"), ("sobrina", "племянница"),                                  # es / it
        ("tėvas tevas", "отец"), ("motina", "мать"), ("sūnus sunus", "сын"), ("duktė dukte", "дочь"),
        ("žmona zmona", "жена"), ("vyras", "муж"), ("brolis", "брат"), ("sesuo", "сестра"),            # lt
        ("isä", "отец"), ("äiti", "мать"), ("poika", "сын"), ("tytär", "дочь"), ("vaimo", "жена"),
        ("aviomies", "муж"), ("veli", "брат"), ("sisar", "сестра")]:                                  # fi
    for _w in _words.split():
        KIN.setdefault(_w, _ru)
RU = True          # export language: Russian if the tree has Cyrillic (decided in main)


def tr(ru, en):
    return ru if RU else en


LABEL_WORDS = []   # pages.conf labels= (labels in the site's language)
OF_WORDS = r"(?:of|von|vom|des|der|de|del|du|di|da|van|d'|z)"
AND_RE = re.compile(r"\s+(?:и|і|i|and|und|et|y|e|ir|ja|та|en|og|och|és|ve|a|&)\s+|,\s*", re.I)


def kin_load(spec):
    """pages.conf kin=son:fils,hijo|daughter:fille → custom words in the site's language."""
    for part in (spec or "").split("|"):
        if ":" in part:
            k, ws = part.split(":", 1)
            ru = KIN_EN.get(k.strip().lower()) or KIN.get(k.strip().lower())
            for w in ws.split(","):
                if ru and w.strip():
                    KIN[w.strip().lower()] = ru


def rel_match(first):
    """Relation caption → (Russian key, whom) or None. «сын Петра», «son of Peter», «Sohn von Peter», «syn Piotra»."""
    m = re.match(r"^(\S+)\s+(?:%s\s+)?(.+)$" % OF_WORDS, first.strip(), re.I)
    if not m:
        return None
    w = KIN.get(m.group(1).lower())
    return (w, m.group(2)) if w else None
LABELS = [("документ", "документ"), ("метрик", "документ"), ("со слов", "со слов семьи"),
          ("версия", "версия"), ("догадка", "догадка"), ("неточно", "неточно")]


def genitives(first):
    """Genitive case of a Russian first name (for «сын Петра», «дочь Марьи»): several variants."""
    f = first.lower().replace("ё", "е")
    out = {f}
    if re.search(r"ий$", f):
        out |= {f[:-1] + "я"}
    elif re.search(r"ия$", f):
        out |= {f[:-1] + "и"}
    elif f.endswith("й"):
        out |= {f[:-1] + "я"}
    elif f.endswith("я"):
        out |= {f[:-1] + "и"}
    elif f.endswith("а"):
        out |= {f[:-1] + ("и" if f[-2:-1] in "гкхжшщч" else "ы"), f[:-1] + "и"}
    elif f.endswith("ь"):
        out |= {f[:-1] + "я", f[:-1] + "и"}
    elif f.endswith("ел"):  # e.g. Павел → Павла
        out |= {f[:-2] + "ла", f + "а"}
    elif f.endswith("ер"):  # e.g. Пётр/Петер
        out |= {f + "а"}
    else:
        out |= {f + "а"}
    if f.endswith("ён"):
        out |= {f[:-2] + "ёна", f[:-2] + "ена"}
    return out


def is_patronymic(w):
    return bool(re.search(r"(вич|вна|ична|инична|ич)$", w.lower()))


def split_name(raw):
    """«Пётр (Пьетро) Иванович» → given, surname, aka[(given, surname)], version."""
    s = clean(raw)
    version = "?" in re.sub(r"\([^)]*\)", "", s)
    alt = []
    # variants in brackets inside a word: Алекс(ей) → Алекс / Алексей
    m = re.search(r"(\w+)\((\w+)\)", s)
    if m:
        alt.append(s.replace(m.group(0), m.group(1) + m.group(2)))
        s = s.replace(m.group(0), m.group(1))
    words, alts = [], {}
    for tok in re.findall(r"\([^)]*\)|[^\s()]+", s):
        if tok.startswith("("):
            if words:
                alts[len(words) - 1] = tok[1:-1].replace("?", "").strip()
        else:
            words.append(tok.replace("?", ""))
    words = [w for w in words if w]

    def gs(ws):
        # 3+ words: «Given Patronymic Surname» (a surname can end in -вич too: Петрович)
        if len(ws) >= 3 and (is_patronymic(ws[-2]) or not is_patronymic(ws[-1])):
            return " ".join(ws[:-1]), ws[-1]
        # 2 words ending in -вич/-ич: patronymic or surname? decided later from the father's name (resolve_patronymics)
        if len(ws) == 2 and not is_patronymic(ws[1]):
            return ws[0], ws[1]
        return " ".join(ws), ""

    given, sur = gs(words)
    aka = []
    for i, a in alts.items():
        w2 = list(words)
        w2[i] = a
        aka.append(gs(w2))
    for a in alt:
        aka.append(gs([w.replace("?", "") for w in a.split()]))
    return given, sur, aka, version



def drop_sur_in_given(p):
    """«Пётр Павел Иванович» (3 words, the last ends in -вич) stays whole as the given name, and the surname
    comes later from the family line: then the surname would be written twice. Drop it from the given part."""
    g = (p.given or "").split()
    if p.sur and len(g) > 1 and g[-1].lower() == p.sur.lower():
        p.given = " ".join(g[:-1])
COMMON_M = ("иван", "пётр", "петр", "павел", "андрей", "алексей", "александр", "василий", "григорий", "дмитрий",
            "фёдор", "федор", "михаил", "николай", "сергей", "степан", "семён", "семен", "яков", "владимир",
            "матвей", "фома", "антон", "константин", "кирилл", "тимофей", "осип", "леонид", "евгений", "борис",
            "максим", "илья", "лука", "макар", "денис", "игорь", "олег", "виктор", "аркадий", "филипп", "тарас",
            "гавриил", "харитон", "кузьма", "емельян", "архип", "карп", "лаврентий", "савелий", "мирон", "назар",
            "наум", "демьян", "прохор", "афанасий", "герасим", "игнатий", "людвиг", "станислав", "иосиф")


def stem_of(name):
    n = name.lower().replace("ё", "е")
    return re.sub(r"(ий|ей|ай|ия|ья|ь|й|а|я)$", "", n)


def patronymic_matches(word, father_first):
    """Does the patronymic fit the father's name: «Петрович» ← «Пётр», «Данилович» ← «Даниил», «Андреевич» ← «Андрей»."""
    w = word.lower().replace("ё", "е")
    w = re.sub(r"(ович|евич|ьич|ич|овна|евна|ична|инична)$", "", w)
    f = stem_of(father_first)
    return bool(w) and (f.startswith(w[:4]) or w.startswith(f[:4])) and len(w) >= 2


def resolve_patronymics(persons, parents):
    for p in persons:
        ws = p.given.split()
        if p.sur or len(ws) != 2 or not re.search(r"(вич|ич)$", ws[1].lower()):
            continue
        dads = [q for q in parents.get(p, ()) if q.sex == "M" and q.given]
        if dads:
            is_patr = any(patronymic_matches(ws[1], d.first()) for d in dads)
        else:
            is_patr = any(patronymic_matches(ws[1], n) for n in COMMON_M)
        if not is_patr:
            p.given, p.sur = ws[0], ws[1]
            p.aka = [(g, s) if s or len(g.split()) != 2 else (g.split()[0], g.split()[1]) for g, s in p.aka]


def feminine(sur, sex):
    """Father's surname → daughter's surname: Петров → Петрова, Невский → Невская; -ич, -ко, -ук stay unchanged."""
    if sex != "F" or not sur:
        return sur
    for a_, b_ in (("ский", "ская"), ("цкий", "цкая"), ("ой", "ая")):
        if sur.endswith(a_):
            return sur[:-len(a_)] + b_
    return sur + "а" if re.search(r"(ов|ев|ёв|ин|ын)$", sur) else sur


def masculine(sur):
    for a_, b_ in (("ская", "ский"), ("цкая", "цкий")):
        if sur.endswith(a_):
            return sur[:-len(a_)] + b_
    return sur[:-1] if re.search(r"(ова|ева|ёва|ина|ына)$", sur) else sur


def guess_sex(rel_word, given, sur=""):
    if rel_word in REL_M:
        return "M"
    if rel_word in REL_F:
        return "F"
    ws = given.split()
    if len(ws) > 1:
        if re.search(r"(вна|чна)$", ws[1]):
            return "F"
        if re.search(r"(вич|ич)$", ws[1]):
            return "M"
    f = ws[0].lower() if ws else ""
    if f in MALE_A:
        return "M"
    if f[-1:] in ("а", "я") or (f[-1:] == "a" and not re.search("[а-яё]", f)):
        return "F"
    return "M" if f else "U"


# ---------------------------------------------------------------- dates
MON = {"январ": "JAN", "феврал": "FEB", "март": "MAR", "апрел": "APR", "ма": "MAY", "июн": "JUN", "июл": "JUL",
       "август": "AUG", "сентябр": "SEP", "октябр": "OCT", "ноябр": "NOV", "декабр": "DEC"}
MONN = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]


def julian_to_greg(d, m, y):
    """Julian date → Gregorian (exact conversion via JDN)."""
    a = (14 - m) // 12
    yy = y + 4800 - a
    mm = m + 12 * a - 3
    jdn = d + (153 * mm + 2) // 5 + 365 * yy + yy // 4 - 32083
    a = jdn + 32044
    b = (4 * a + 3) // 146097
    c = a - 146097 * b // 4
    d2 = (4 * c + 3) // 1461
    e = c - 1461 * d2 // 4
    m2 = (5 * e + 2) // 153
    day = e - (153 * m2 + 2) // 5 + 1
    month = m2 + 3 - 12 * (m2 // 10)
    year = 100 * b + d2 - 4800 + m2 // 10
    return day, month, year


class DateRes:
    def __init__(self, date=None, note=None):
        self.date, self.note = date, note


def parse_date(s, old_style="convert"):
    """Text fragment → DateRes(GEDCOM DATE, note), or None if there is no date."""
    t = clean(s).lower().rstrip(".,; ")
    t = t.replace("–", "-").replace("—", "-").replace("г.", "").strip()
    if not t:
        return None
    if t in ("?", "-?", "неизвестно", "неизвестен", "unknown"):
        return DateRes(None)
    est = bool(re.search(r"примерно|по возрасту|расч[её]т", t))
    m = re.search(r"(?:ок\.?|около|≈|~)?\s*(\d{3,4})\s*-\s*(\d{3,4})", t)
    if m and not re.search(r"\d{1,2}\.\d{1,2}\.\d{4}", t):
        return DateRes(f"BET {m.group(1)} AND {m.group(2)}")
    m = re.search(r"(?:конец|кон\.)\s*(\d{3})0-х", t)
    if m:
        return DateRes(f"BET {m.group(1)}5 AND {m.group(1)}9", tr("«конец %s0-х»" % m.group(1), '"late %s0s"' % m.group(1)))
    m = re.search(r"(?:начало|нач\.)\s*(\d{3})0-х", t)
    if m:
        return DateRes(f"BET {m.group(1)}0 AND {m.group(1)}4", tr("«начало %s0-х»" % m.group(1), '"early %s0s"' % m.group(1)))
    m = re.search(r"(\d{3})0-[еx]", t)
    if m:
        return DateRes(f"BET {m.group(1)}0 AND {m.group(1)}9")
    m = re.search(r"(\d{1,2})\.(\d{1,2})\.(\d{4})", t)
    if m:
        d, mo, y = int(m.group(1)), int(m.group(2)), int(m.group(3))
        if (y, mo, d) < (1918, 2, 14) and old_style != "asis":
            if old_style == "julian":
                return DateRes(f"@#DJULIAN@ {d} {MONN[mo - 1]} {y}", tr(f"{d:02d}.{mo:02d}.{y} — старый стиль, как в записи",
                                                                         f"{d:02d}.{mo:02d}.{y}: Old Style, as in the record"))
            gd, gm, gy = julian_to_greg(d, mo, y)
            return DateRes(f"{gd} {MONN[gm - 1]} {gy}",
                           tr(f"в записи {d:02d}.{mo:02d}.{y} (старый стиль); в поле даты — новый стиль, пересчёт +{days_diff(y, mo)} дн.",
                              f"the record has {d:02d}.{mo:02d}.{y} (Old Style); the date field holds New Style, "
                              f"converted +{days_diff(y, mo)} days"))
        return DateRes(f"{d} {MONN[mo - 1]} {y}")
    for k, v in MON.items():
        m = re.search(k + r"\w*\s+(\d{4})", t)
        if m and (k != "ма" or re.search(r"\bма[йя]", t)):
            return DateRes(f"{v} {m.group(1)}")
    m = re.search(r"(после|позже|не ранее|after)\s*(\d{3,4})", t)
    if m:
        return DateRes(f"AFT {m.group(2)}")
    m = re.search(r"(до|ранее|не позже|before)\s*(\d{3,4})", t)
    if m:
        return DateRes(f"BEF {m.group(2)}")
    m = re.search(r"(≈|~|ок\.?|около|прибл\.?|примерно|about|abt\.?|circa|\bca?\.)\s*(\d{3,4})", t)
    if m:
        return DateRes(f"{'EST' if est else 'ABT'} {m.group(2)}")
    m = re.search(r"(\d{3,4})\s*\?", t)
    if m:
        return DateRes(f"ABT {m.group(1)}")
    m = re.search(r"(?<![\d.])(\d{3,4})(?![\d.])", t)
    if m:
        return DateRes(f"{'EST ' if est else ''}{m.group(1)}")
    return None


def days_diff(y, m):
    c = y // 100 - (1 if m <= 2 and y % 100 == 0 else 0)
    return c - c // 4 - 2


YEARISH = re.compile(r"\d{3,4}|^\?$|^-\s*\?$")


def parse_years(yr, old_style):
    """Node's years string → (birt DateRes|None, deat DateRes|None, dead_flag, other fragments, spouses, maiden name,
    married name, baptism)."""
    out = dict(birt=None, deat=None, chr=None, rest=[], spouses=[], maiden=None, married=None, dead=False)
    if not yr:
        return out
    for seg in [clean(x) for x in re.split(r"\s+·\s+|\s*·\s*", yr) if clean(x)]:
        low = seg.lower()
        if not re.match(r"^(жена|муж)\s", low):
            par = re.findall(r"\(([^)]*)\)", seg)
            if par and re.search(r"\d", re.sub(r"\([^)]*\)", "", seg)):
                est = any(re.search(r"примерно|по возрасту|расч[её]т", x) for x in par)
                seg = clean(re.sub(r"\s*\([^)]*\)", "", seg))
                out["rest"] += [x for x in par if x]
                if est:
                    seg = re.sub(r"(≈|~|ок\.?\s*)(\d{3,4})", r"примерно \2", seg, count=1)
                low = seg.lower()
        m = re.match(r"^(жена|муж)\s+(.+)$", seg, re.I)
        if m:
            out["spouses"].append((m.group(1).lower(), m.group(2)))
            continue
        m = re.match(r"^урожд\.?\s+(\S+)", seg, re.I)
        if m:
            out["maiden"] = m.group(1)
            continue
        m = re.match(r"^в замужестве\s+(\S+)", seg, re.I)
        if m:
            out["married"] = m.group(1)
            continue
        m = re.match(r"^(крещ[её]н|крещена)\s+(.+)$", seg, re.I)
        if m:
            parts = m.group(2).split(",", 1)
            d = parse_date(parts[0], old_style)
            if d:
                out["chr"] = (d, clean(parts[1]) if len(parts) > 1 else None)
                continue
        if re.search(r"годы неизвестны|(?:years|dates) unknown", low):
            continue
        if re.search(r"год смерти неизвест|смерть неизвест|death unknown", low):
            out["dead"] = True
            seg = clean(re.sub(r",?\s*((год смерти|смерть) неизвест\w*|(year of )?death unknown)", "", seg))
            low = seg.lower()
            if not seg:
                continue
        m = re.match(r"^(?:р\.|род\.)\s*(\d{1,2}\.\d{1,2}\.\d{4}|\S+\s+\d{4})$", seg)
        if m and out["birt"] and out["birt"].date and re.search(r"\d{4}", out["birt"].date):
            d = parse_date(m.group(1), old_style)
            if d and d.date and re.search(r"\d{4}", d.date) and \
                    re.search(r"\d{4}", d.date).group(0) == re.search(r"\d{4}", out["birt"].date).group(0):
                out["birt"] = d  # refinement: «1826 – … · р. 16.01.1826»
                continue
        if not YEARISH.search(seg) or out["birt"] or out["deat"]:
            m = re.match(r"^\(?†\s*(.+?)\)?$", seg)
            if m and not out["deat"]:
                out["deat"] = parse_date(m.group(1), old_style)
                continue
            if out["birt"] or out["deat"] or not YEARISH.search(seg):
                out["rest"].append(seg)
                continue
        # forms: «р. X, ум. Y» (b. X, d. Y), «X — Y», «р. X», «ум. Y», «родился ок. A–B» (born c. A–B), «1890»
        s2 = re.sub(r"\([^)]*\)", lambda mm: " " if re.search(r"\d", mm.group(0)) and not re.search(r"примерно", mm.group(0)) else mm.group(0), seg)
        m = re.match(r"^(?:р\.|род\.|родился|родилась|b\.|born)\s*(.+?)(?:,\s*(?:ум\.|умер|умерла|†|d\.|died)\s*(.+))?$", s2, re.I)
        if m and not re.search(r"\s[—–-]\s", s2):
            out["birt"] = parse_date(m.group(1), old_style)
            if m.group(2):
                out["deat"] = parse_date(m.group(2), old_style)
            extra = re.findall(r"\(([^)]*)\)", seg)
            out["rest"] += [e for e in extra if e and not re.search(r"примерно", e)]
            continue
        m = re.match(r"^(?:ум\.|умер|умерла|†|d\.|died)\s*(.+)$", s2, re.I)
        if m:
            out["deat"] = parse_date(m.group(1), old_style)
            continue
        m = re.match(r"^(?:р\.\s*)?(.+?)\s+[—–-]\s+(.+)$", s2) or re.match(r"^(\d{4})[—–-](\d{4})$", s2)
        if m:
            out["birt"] = parse_date(m.group(1), old_style) if m.group(1).strip() not in ("?",) else None
            dpart = m.group(2).strip()
            out["deat"] = parse_date(dpart, old_style) or DateRes(None)
            extra = re.findall(r"\(([^)]*)\)", seg)
            out["rest"] += extra
            continue
        d = parse_date(s2, old_style) if re.match(r"^(≈|~|ок\.?\s*|около\s*|примерно\s*)?\d{3,4}\??$", s2) else None
        if d:
            out["birt"] = d
            extra = re.findall(r"\(([^)]*)\)", seg)
            out["rest"] += extra
        else:
            out["rest"].append(seg)
    return out


# ---------------------------------------------------------------- page parsing
class Node:
    def __init__(self, **kw):
        self.__dict__.update(kw)


def label_from(rel, box):
    lab = None
    for part in [p.strip() for p in rel.split("·")]:
        for key, val in LABELS:
            if key in part.lower():
                lab = part if val in ("версия", "неточно", "догадка") or key != "метрик" else tr("документ (%s)", "document (%s)") % part
                break
        if lab:
            break
    if not lab:
        lab = {"ver": tr("версия", "version"), "ds": tr("со слов семьи, без документа", "family memory, no document"),
               "solid": tr("по документам или точно со слов семьи",
                           "documented, or firmly remembered by the family")}.get(box, "")
    return lab


def style_col(st):
    m = re.search(r"grid-column:\s*(\d+)\s*/\s*span\s*(\d+)", st or "") or re.search(r"grid-column:\s*(\d+)", st or "")
    if not m:
        return None
    c = int(m.group(1))
    span = int(m.group(2)) if m.lastindex and m.lastindex >= 2 else 1
    return (c - 2) + span / 2.0


def css_var(st, v):
    m = re.search(r"--%s:\s*([\d.]+)" % v, st or "")
    return float(m.group(1)) if m else None


def parse_page(path):
    p = P()
    with open(path, encoding="utf-8") as fh:
        p.feed(re.sub(r"<template\b.*?</template>", "", fh.read(), flags=re.S))   # <template>: branch-add.sh pattern, not people

    def prune(el):   # data-demo: the template's invented example family, never exported
        el.kids = [k for k in el.kids if isinstance(k, str) or "data-demo" not in k.attrs]
        for k in el.els():
            prune(k)
    prune(p.root)
    branches = []
    for sec in p.root.walk():
        if sec.tag != "section":
            continue
        is_kt = any("kt-n" in e.cls for e in sec.walk())
        is_tpl = any("node" in e.cls for e in sec.walk())
        if not (is_kt or is_tpl):
            continue
        h2 = next((e for e in sec.walk() if e.tag == "h2"), None)
        br = Node(id=sec.attrs.get("id") or "branch%d" % (len(branches) + 1),
                  title=clean(h2.text()) if h2 else "", surname=sec.attrs.get("data-surname"),
                  nodes=[], couples=[], links=[], kt=is_kt)
        if is_kt:
            parse_kt(sec, br)
        else:
            parse_tpl(sec, br)
        branches.append(br)
    return branches


def mknode(br, el, rel, nm, yr, row, x, cls):
    box = "ver" if ({"ver", "version"} & cls) else ("ds" if {"ds", "dashed"} & cls else "solid")
    n = Node(branch=br.id, rel=clean(rel), raw=clean(nm), yr=clean(yr), row=row, x=x, box=box,
             main="main" in cls, idx=len(br.nodes))
    br.nodes.append(n)
    return n


def parse_kt(sec, br):
    row = -1
    conns = []  # (row_above, [segments])
    for e in sec.walk():
        if "kt-r" in e.cls:
            row += 1
            for k in e.els():
                if "kt-n" in k.cls:
                    rel, nm, yr = (k.find(c) for c in ("kt-rel", "kt-nm", "kt-yr"))
                    mknode(br, k, rel.text() if rel else "", nm.text() if nm else "", yr.text() if yr else "",
                           row, style_col(k.attrs.get("style")), k.cls)
                elif "kt-hl" in k.cls:
                    st = k.attrs.get("style")
                    br.couples.append((row, css_var(st, "a"), css_var(st, "b")))
        elif "kt-c" in e.cls:
            segs = []
            for k in e.els():
                if "kt-l" in k.cls:
                    st = k.attrs.get("style")
                    kind = next((c for c in ("vt", "vb", "v", "h") if c in k.cls), None)
                    segs.append((kind, css_var(st, "x"), css_var(st, "a"), css_var(st, "b")))
            conns.append((row, segs))
    br.geo_links = []  # (row_above, parent_x_list, child_x)
    for r, segs in conns:
        hs = [(a, b) for k, x, a, b in segs if k == "h"]

        def hof(x):
            for i, (a, b) in enumerate(hs):
                if a - 0.01 <= x <= b + 0.01:
                    return i
            return None
        tops = defaultdict(list)
        for k, x, a, b in segs:
            if k == "vt":
                tops[hof(x)].append(x)
        for k, x, a, b in segs:
            if k == "v":
                br.geo_links.append((r, x, x))
            elif k == "vb":
                h = hof(x)
                for t in tops.get(h, []):
                    br.geo_links.append((r, t, x))


def parse_tpl(sec, br):
    row = -1
    tree = next((e for e in sec.walk() if "tree" in e.cls), sec)
    for e in tree.walk():
        if "row" in e.cls:
            row += 1
            for k in e.walk():
                if "pair" in k.cls:
                    ns = [n for n in k.els() if "node" in n.cls]
                    if len(ns) == 2:
                        br.couples.append((row, ns[0], ns[1]))
            for k in e.walk():
                if "node" in k.cls:
                    rel, nm, yr = (k.find(c) for c in ("rel", "nm", "yr"))
                    n = mknode(br, k, rel.text() if rel else "", nm.text() if nm else "", yr.text() if yr else "",
                               row, None, k.cls)
                    n.el = k
    # template pairs: elements → nodes
    m = {id(n.el): n for n in br.nodes if hasattr(n, "el")}
    br.couples = [(r, m.get(id(a)), m.get(id(b))) for r, a, b in br.couples]
    br.geo_links = []


# ---------------------------------------------------------------- people and links
class Person:
    def __init__(self, node):
        self.nodes = [node]
        self.key = f"{node.branch}:{node.raw}"
        self.given, self.sur, self.aka, self.version = split_name(node.raw)
        self.group = bool(re.search(r"\sиз\s", node.raw)) and not rel_match(node.rel.split("·")[0].strip())
        self.sex = "U"
        self.maiden = self.married = None
        self.birt = self.deat = self.chr = None
        self.dead = True
        self.notes, self.rest = [], []
        self.events = []
        self.sources = []
        self.label = ""
        self.inline = False

    @property
    def node(self):
        return self.nodes[0]

    def first(self):
        return (self.given.split() or [""])[0]


def build(branches, ov, old_style, default_dead=True):
    persons, by_node = [], {}
    report = []
    for br in branches:
        for n in br.nodes:
            p = Person(n)
            by_node[(br.id, n.idx)] = p
            persons.append(p)
    # merge one person shown in two branches (same name and same years)
    seen = {}
    for p in list(persons):
        k = (p.node.raw.replace("?", ""), p.node.yr)
        if k in seen and p.node.branch != seen[k].node.branch and p.node.yr:
            q = seen[k]
            q.nodes.append(p.node)
            by_node[(p.node.branch, p.node.idx)] = q
            persons.remove(p)
        else:
            seen.setdefault(k, p)
    parents = defaultdict(set)   # child → {parent}
    spouses = set()               # frozenset
    sibs = []                     # sibling groups without parents
    uncertain = set()             # (a,b) links that are only a version
    rel_word = {}
    brmap = {b.id: b for b in branches}

    def same_sex(a_, b_):
        sa, sb = guess_sex(rel_word.get(a_, ""), a_.given), guess_sex(rel_word.get(b_, ""), b_.given)
        return sa == sb and sa in "MF"

    def cands(br, target, row, want):
        t = target.lower().replace("?", "").replace("ё", "е")
        out = []
        for n in br.nodes:
            q = by_node[(br.id, n.idx)]
            if q.group or n.raw == "":
                continue
            qf = q.first().lower().replace("ё", "е")
            st = re.sub(r"[aeiouyąęáéíóúäöü]+$", "", qf)
            if t in genitives(q.first()) or (q.given and t == q.given.split()[0].lower().replace("ё", "е")) or \
                    (not re.search("[а-яё]", qf) and len(st) >= 3 and t.startswith(st) and len(t) - len(qf) <= 2):
                out.append((n, q))
        if want is not None:
            exact = [c for c in out if c[0].row == row + want]
            if exact:
                return exact
        return out

    def geo_parent(br, child_n, cand_n):
        for r, px, cx in br.geo_links:
            if r == cand_n.row and child_n.row == r + 1 and abs(cx - (child_n.x or -99)) < 0.01 \
                    and abs(px - (cand_n.x or -99)) <= 0.51:
                return True
        return False

    def pick(br, n, target, want, geo_check=None):
        cs = cands(br, target, n.row, want)
        if not cs:
            return None
        if len(cs) > 1 and geo_check:
            g = [c for c in cs if geo_check(c[0])]
            if g:
                cs = g
        if len(cs) > 1 and n.x is not None:
            cs.sort(key=lambda c: abs((c[0].x or 0) - n.x))
        return cs[0][1]

    # 1) relation captions
    for br in branches:
        for n in br.nodes:
            me = by_node[(br.id, n.idx)]
            if me.group:
                continue
            first = n.rel.split("·")[0].strip()
            m = rel_match(first)
            if not m:
                if first and not re.search(r"версия|документ|со слов|неточно|догадка|version|document|memory|guess" +
                                           "".join("|" + re.escape(x) for x in LABEL_WORDS), first.lower()):
                    report.append(f'caption without a relation: {me.key}: "{n.rel}"')
                continue
            w, whom = m
            rel_word.setdefault(me, w)
            unsure = "?" in whom
            targets = [t.strip(" ?") for t in AND_RE.split(whom) if t.strip(" ?")]
            for t in targets:
                t = t.split()[0]
                if w in ("сын", "дочь"):
                    q = pick(br, n, t, -1, lambda cn: geo_parent(br, n, cn))
                    if q:
                        parents[me].add(q)
                elif w in ("отец", "мать"):
                    q = pick(br, n, t, +1, lambda cn: geo_parent(br, cn, n))
                    if q:
                        parents[q].add(me)
                elif w in ("жена", "муж"):
                    q = pick(br, n, t, 0)
                    if q:
                        spouses.add(frozenset((me, q)))
                elif w in ("брат", "сестра"):
                    q = pick(br, n, t, 0)
                    if q:
                        sibs.append((me, q))
                elif w in ("племянник", "племянница"):
                    q = pick(br, n, t, -1)
                    if q:
                        me.notes.append(tr(f"по подписи на древе — {w} ({q.given})", f"tree caption: {first}"))
                else:
                    q = None
                if q is None:
                    report.append(f'not found: "{t}" from caption "{first}" ({me.key})')
                elif unsure:
                    uncertain.add((me, q))
    # 2) tree lines (kt): cross-check and add what is missing
    for br in branches:
        if not br.kt:
            continue
        rows = defaultdict(list)
        for n in br.nodes:
            rows[n.row].append(n)

        def at(row, x):
            return [n for n in rows[row] if n.x is not None and abs(n.x - x) < 0.01]
        for r, a, b in br.couples:
            A, B = at(r, a), at(r, b)
            if A and B:
                pa, pb = by_node[(br.id, A[0].idx)], by_node[(br.id, B[0].idx)]
                if not (pa.group or pb.group) and not same_sex(pa, pb):
                    spouses.add(frozenset((pa, pb)))
        for r, px, cx in br.geo_links:
            ch = at(r + 1, cx)
            if not ch:
                continue
            c = by_node[(br.id, ch[0].idx)]
            ps = at(r, px)
            if not ps:  # middle of a couple
                ps = at(r, px - 0.5) + at(r, px + 0.5)
            pp = [by_node[(br.id, n.idx)] for n in ps]
            groups = [q for q in pp if q.group]
            pp = [q for q in pp if not q.group]
            for g in groups:
                c.notes.append(f"{g.node.rel}: {g.node.raw}" + (f" ({g.node.yr})" if g.node.yr else ""))
                c.clan = g
            for q in pp:
                if q not in parents[c]:
                    report.append(f"parent added from the tree lines: {q.key} → {c.key}")
                    parents[c].add(q)
                    if q.node.box == "ver" or c.node.box == "ver":
                        uncertain.add((c, q))
    # chronicler template: a pair (.pair) is a couple; a child of one of them is a child of both (that is how the page draws it)
    for br in branches:
        if br.kt:
            continue
        for r, na, nb in br.couples:
            if not (na and nb):
                continue
            pa, pb = by_node[(br.id, na.idx)], by_node[(br.id, nb.idx)]
            if pa.group or pb.group or same_sex(pa, pb):
                continue
            spouses.add(frozenset((pa, pb)))
            for c in list(parents):
                ps_ = parents[c]
                if len(ps_) == 1 and (pa in ps_ or pb in ps_):
                    other = pb if pa in ps_ else pa
                    ps_.add(other)
                    if other.version or other.node.box == "ver":
                        uncertain.add((c, other))
                    report.append(f"second parent added from a couple on the tree: {other.key} → {c.key}")
    # clan group with one child: only a note; with several children: they are siblings
    clans = defaultdict(list)
    for p in persons:
        if getattr(p, "clan", None):
            clans[p.clan].append(p)
    for g, kids in clans.items():
        for k in kids[1:]:
            sibs.append((k, kids[0]))
    # 3) siblings: shared parents, otherwise a family without parents
    sib_groups = []
    for a, b in sibs:
        if parents[b]:
            for q in parents[b]:
                if q not in parents[a]:
                    parents[a].add(q)
                    if a.version or b.version or a.node.box == "ver":
                        uncertain.add((a, q))
        elif parents[a]:
            for q in parents[a]:
                parents[b].add(q)
        else:
            for g in sib_groups:
                if a in g or b in g:
                    g.update((a, b))
                    break
            else:
                sib_groups.append({a, b})
    return persons, parents, spouses, sib_groups, uncertain, rel_word, report


# ---------------------------------------------------------------- GEDCOM
def esc(s):
    return s.replace("@", "@@")


class W:
    def __init__(self):
        self.lines = []

    def add(self, lvl, tag, val=None, xref=None):
        head = f"{lvl} " + (f"{xref} " if xref else "") + tag
        if val is None or val == "":
            self.lines.append(head)
            return
        val = str(val)
        parts = val.split("\n")
        self._long(lvl, head, parts[0])
        for p in parts[1:]:
            self._long(lvl, f"{lvl + 1} CONT", p)   # CONC after a CONT stays at lvl+1

    def _long(self, lvl, head, text, lim=240):
        """Line of ≤ lim UTF-8 bytes (some programs count bytes, not characters); the rest goes into CONC."""
        first = True
        while True:
            pre = head + " " if first else f"{lvl + 1} CONC "
            room = lim - len(pre.encode("utf-8"))
            cut, size = 0, 0
            while cut < len(text) and size + len(text[cut].encode("utf-8")) <= room:
                size += len(text[cut].encode("utf-8"))
                cut += 1
            if cut < len(text):
                # do not split at a space: many programs lose the space at a CONC join
                c2 = cut
                while c2 > cut - 30 and c2 > 1 and (text[c2 - 1] == " " or text[c2] == " "):
                    c2 -= 1
                cut = c2
            chunk = text[:cut]
            self.lines.append((pre + chunk) if chunk else pre.rstrip())
            text = text[cut:]
            first = False
            if not text:
                break

    def out(self):
        return "\n".join(self.lines) + "\n"


def date_note(w, lvl, d, src_note=None):
    if d and d.date:
        w.add(lvl, "DATE", d.date)
    if d and d.note:
        w.add(lvl, "NOTE", d.note)


# ---------------------------------------------------------------- tree-data.js (the full tree as data)
MAIDEN_RE = re.compile(r",?\s*\b(?:урожд\.?|урождённая|урожденная|née|nee|geb\.?|z domu|de domo|роджаная|народж\.?)\s+(.+)$", re.I)


def data_path_for(tree):
    """tree-data.js for this tree page: the page itself if it is a .js, else the file next to the page when the page
    loads it or it exists there. None: an older site, boxes in the HTML."""
    if tree.endswith(".js"):
        return tree
    dp = os.path.join(os.path.dirname(os.path.abspath(tree)), "tree-data.js")
    page = open(tree, encoding="utf-8").read() if os.path.isfile(tree) else ""
    return dp if os.path.isfile(dp) or re.search(r'<script[^>]+src="[^"]*tree-data\.js', page) else None


def load_tree_data(path):
    """window.FAMILY = {strict JSON}; → dict. The documentation comment before it is skipped."""
    txt = open(path, encoding="utf-8").read()
    m = re.search(r"^\s*window\.FAMILY\s*=\s*", txt, re.M)
    if not m:
        raise ValueError(f"{path}: no line starting with window.FAMILY =")
    d, _ = json.JSONDecoder().raw_decode(txt, m.end())
    return d


def export_data(a, data_path, fam, ov):
    """GEDCOM from tree-data.js: explicit parents (f/m), sex (s), label (src), years (y), note, sib, link."""
    global RU
    try:
        d = load_tree_data(data_path)
    except (ValueError, OSError) as e:
        print(f"{data_path}: not readable as tree data ({e}); fix it (strict JSON after window.FAMILY =)", file=sys.stderr)
        return 1
    if d.get("demo") is True:
        print(f"{data_path} is the template's invented example (\"demo\": true): nothing exported. "
              "branch-add.sh replaces it with the family's own skeleton.")
        return 0
    P_, trees, ui = d.get("people") or {}, d.get("trees") or [], d.get("ui") or {}
    if not P_:
        print(f"{data_path}: no people yet: nothing exported.")
        return 0
    pov = ov.get("persons", {})
    RU = bool(re.search("[а-яёіў]", (" ".join(str(p.get("n", "")) for p in P_.values()) + " " +
                                    " ".join(str(t.get("title", "")) for t in trees) + " " + (a.title or "")).lower()))
    words = ui.get("src") or {}
    LAB = {"doc": words.get("doc") or tr("документ", "document"), "mem": words.get("mem") or tr("со слов семьи", "family memory"),
           "ver": words.get("ver") or tr("версия", "version")}
    SIBS = ui.get("sibs") or tr("Братья и сёстры", "Brothers and sisters")
    SIBVER = ui.get("sibVer") or tr("(версия)", "(version)")
    report, nodoc = [], []
    site = (a.site_url or "").rsplit("/", 1)[0] + "/" if a.site_url else ""

    def absurl(u):
        return u if re.match(r"^[a-z][a-z0-9+.-]*:", u, re.I) or not site else site + u.lstrip("./")

    # order: each tree's root, then its ancestors generation by generation; then anyone not on a chart
    order_ids, where = [], defaultdict(list)
    for t in trees:
        q = [x for x in (t.get("root") or []) if x in P_]
        seen_t = set()
        while q:
            x = q.pop(0)
            if x in seen_t:
                continue
            seen_t.add(x)
            where[x].append(t.get("title") or t.get("id") or "")
            if x not in order_ids:
                order_ids.append(x)
            q += [y for y in (P_[x].get("f"), P_[x].get("m")) if y and y in P_]
    for x in P_:
        if x not in order_ids:
            order_ids.append(x)
            report.append(f"check: {x}: on no chart (no tree root leads to them); exported anyway")
    for x in P_:
        for k in ("f", "m"):
            y = P_[x].get(k)
            if y and y not in P_:
                report.append(f"check: {x}: {k} = \"{y}\" is not in people; link skipped")

    persons, byid = [], {}
    for x in order_ids:
        r = P_[x]
        o = pov.get(x, {})
        raw = clean(str(r.get("n", "")))
        maiden = None
        mm = MAIDEN_RE.search(raw)
        if mm:
            maiden, raw = mm.group(1).strip(), clean(raw[:mm.start()])
        p = Person(Node(branch="tree", rel="", raw=raw, yr=str(r.get("y", "")), row=0, x=None,
                        box={"ver": "ver", "mem": "ds"}.get(r.get("src"), "solid"), main=bool(r.get("main")), idx=len(persons)))
        p.key, p.id, p.group = x, x, False
        if o.get("skip"):
            continue
        if "name" in o:
            m = re.match(r"^(.*?)\s*/(.*)/\s*$", o["name"])
            p.given, p.sur = (m.group(1), m.group(2)) if m else (o["name"], "")
        y = parse_years(p.node.yr, a.old_style)
        p.birt, p.deat, p.chr, p.rest = y["birt"], y["deat"], y["chr"], y["rest"]
        p.known_dead = bool(y["dead"] or p.deat is not None or o.get("dead"))
        p.maiden = maiden or y["maiden"]
        if p.maiden:
            if p.sur and p.sur != p.maiden.split()[0]:
                p.married = p.sur          # "Clara Hollin, née Marrow": Marrow is the surname, Hollin the married name
            p.sur = p.maiden.split()[0]
        s = str(r.get("s", "")).lower()
        p.sex = o.get("sex") or ({"m": "M", "f": "F"}.get(s) or guess_sex("", p.given, p.sur))
        src = r.get("src") or "doc"
        p.label = o.get("label") or LAB.get(src, src)
        if p.version and src != "ver":
            p.label = LAB["ver"] + f" ({p.label})"
        p.link_ver = r.get("link") == "ver"
        # documents: [[what, link], …] → SOUR records (the link absolute when the site address is known)
        p.docs = [(clean(str(z[0] or z[1])), absurl(str(z[1]))) for z in (r.get("docs") or [])
                  if isinstance(z, (list, tuple)) and len(z) > 1 and z[1]]
        if src == "doc" and not p.docs:
            nodoc.append(f"{x}: {raw}")
        if r.get("o"):                 # the name as the original record writes it → a second NAME (aka) + note
            og, osur, _, _ = split_name(str(r["o"]))
            p.aka.append((og, osur))
            p.notes.append(tr("В документах: ", "In the records: ") + str(r["o"]) + ".")
        if r.get("note"):
            p.notes.append(str(r["note"]))
        sib = [str(z) for z in (r.get("sib") or [])]
        if sib:
            p.notes.append(SIBS + (f" ({r['sibNote']})" if r.get("sibNote") else "") + ": " +
                           "; ".join(f"{z[1:].strip()} {SIBVER}" if z.startswith("?") else z for z in sib) + ".")
        if p.link_ver:
            p.notes.append(tr("Связь с родителями — версия.", "The link to the parents is a version."))
        if "note" in o:
            p.notes.append(o["note"])
        if "source" in o:
            p.sources += o["source"] if isinstance(o["source"], list) else [o["source"]]
        p.trees = where.get(x, [])
        persons.append(p)
        byid[x] = p
    parents = {p: {byid[y] for y in (P_[p.id].get("f"), P_[p.id].get("m")) if y in byid} for p in persons}

    # the living rule, as on the HTML path: born < 100 years ago and no death on the page → not exported
    thisyear = datetime.date.today().year
    for p in persons:
        by = re.search(r"(\d{4})", p.birt.date) if p.birt and p.birt.date else None
        if by and int(by.group(1)) > thisyear - 100 and not p.known_dead:
            p.skip = True
            report.append(f"NOT EXPORTED (born {by.group(1)}, no death on the page: may be alive): {p.key}. "
                          "If surely dead, add {\"dead\": true} to the overrides (key = the person's id)")
        elif not by and not p.known_dead:
            report.append(f"check: {p.key}: no birth or death year; exported as deceased (the tree must hold no living people)")
    persons = [p for p in persons if not getattr(p, "skip", False)]
    live = set(persons)
    parents = {c: {q for q in ps if q in live} for c, ps in parents.items() if c in live}

    resolve_patronymics([p for p in persons if "name" not in pov.get(p.id, {})], parents)
    # surnames: down from the father, up from a child (a wife keeps her maiden name)
    changed = True
    while changed:
        changed = False
        for p in persons:
            dads = [q for q in parents[p] if q.sex == "M"]
            if not p.sur and dads and dads[0].sur:
                p.sur = feminine(dads[0].sur, p.sex)
                changed = True
            for f in dads:
                if not f.sur and p.sur and not p.maiden:
                    f.sur = masculine(p.sur) if p.sex == "F" else p.sur
                    changed = True

    # living.txt: refuse, as on the HTML path
    lf = a.living or os.path.join(fam, "living.txt")
    living = []
    if os.path.isfile(lf):
        with open(lf, encoding="utf-8") as fh:
            living = [l.strip() for l in fh if l.strip() and not l.lstrip().startswith("#")]
    bad = []
    for p in persons:
        full = f"{p.given} {p.sur}".strip().lower().split()
        for l in living:
            ws = l.lower().split()
            if ws and all(w_ in full for w_ in ws):
                bad.append(f'{p.key} matches living.txt "{l}"')
    if bad:
        print("STOP: the tree data has a name from living.txt; file not written:\n  " + "\n  ".join(bad), file=sys.stderr)
        return 2

    # families: every (father, mother) pair of a child, plus each tree's root couple
    ids = {p: f"@I{i}@" for i, p in enumerate(persons, 1)}
    fams = OrderedDict()
    for t in trees:
        rt = [byid[x] for x in (t.get("root") or []) if x in byid and byid[x] in live]
        if len(rt) == 2:
            k = tuple(sorted(rt, key=lambda q: 0 if q.sex == "M" else 1))
            fams.setdefault(k, {"kids": [], "note": t.get("wed")})
    for c in persons:
        ps = sorted(parents[c], key=lambda q: 0 if q.sex == "M" else 1)
        if ps:
            fams.setdefault(tuple(ps), {"kids": [], "note": None})["kids"].append(c)
    fid = {k: f"@F{i}@" for i, k in enumerate(fams, 1)}
    famc, fams_of = defaultdict(list), defaultdict(list)
    for k, v in fams.items():
        for q in k:
            fams_of[q].append(fid[k])
        for c in v["kids"]:
            famc[c].append(fid[k])

    srcs = OrderedDict([("__site__", "@S1@")])
    for p in persons:
        for s_ in p.sources:
            srcs.setdefault(s_, f"@S{len(srcs) + 1}@")
        for dt, u in p.docs:
            srcs.setdefault(("doc", dt, u), f"@S{len(srcs) + 1}@")
    if not a.title:
        idx = os.path.join(os.path.dirname(os.path.abspath(data_path)), "index.html")
        mt = re.search(r"<title>([^<]+)</title>", open(idx, encoding="utf-8").read()) if os.path.isfile(idx) else None
        a.title = clean(mt.group(1)) if mt else ("Семейная летопись" if RU else "Family chronicle")

    w = W()
    today = datetime.date.today()
    w.add(0, "HEAD")
    w.add(1, "SOUR", "LETOPISETS")
    w.add(2, "VERS", "1.0")
    w.add(2, "NAME", tr("Семейная летопись — выгрузка древа", "Family chronicle: tree export"))
    w.add(1, "DATE", f"{today.day} {MONN[today.month - 1]} {today.year}")
    w.add(1, "SUBM", "@SUBM1@")
    w.add(1, "FILE", os.path.basename(a.out))
    w.add(1, "GEDC")
    w.add(2, "VERS", "5.5.1")
    w.add(2, "FORM", "LINEAGE-LINKED")
    w.add(1, "CHAR", "UTF-8")
    w.add(1, "LANG", "Russian" if RU else "English")
    w.add(1, "NOTE", tr("Выгрузка полного древа семейного сайта. Только умершие и только то, что показано на сайте. "
                        "У каждого человека в NOTE — метка (документ / со слов семьи / версия) и заметки. «Версия» — не доказано.",
                        "Export of the family site's full tree. Deceased people only, and only what the site shows. "
                        "Each person's NOTE carries the label (document / family memory / version) and the notes. "
                        "\"Version\" means not proven."))
    w.add(0, "SUBM", xref="@SUBM1@")
    w.add(1, "NAME", a.title)

    def ev(tag, dr, plac=None):
        w.add(1, tag, None if (dr and (dr.date or plac)) else ("Y" if tag == "DEAT" else None))
        if dr and dr.date:
            w.add(2, "DATE", dr.date)
        if plac:
            w.add(2, "PLAC", plac)
        if dr and dr.note:
            w.add(2, "NOTE", dr.note)
    for p in persons:
        w.add(0, "INDI", xref=ids[p])
        drop_sur_in_given(p)
        w.add(1, "NAME", f"{esc(p.given)} /{esc(p.sur)}/".strip())
        if p.given:
            w.add(2, "GIVN", esc(p.given))
        if p.sur:
            w.add(2, "SURN", esc(p.sur))
        for g, s_ in p.aka:
            if g and (g, s_) != (p.given, p.sur):
                w.add(1, "NAME", f"{esc(g)} /{esc(s_ or p.sur)}/")
                w.add(2, "TYPE", "aka")
        if p.married:
            w.add(1, "NAME", f"{esc(p.given)} /{esc(p.married)}/")
            w.add(2, "TYPE", "married")
        w.add(1, "SEX", p.sex if p.sex in ("M", "F") else "U")
        if p.birt and p.birt.date:
            ev("BIRT", p.birt)
        if p.chr:
            ev("CHR", p.chr[0], plac=p.chr[1])
        if p.deat and (p.deat.date or p.deat.note):
            ev("DEAT", p.deat)
        else:
            w.add(1, "DEAT", "Y")
        for f in fams_of[p]:
            w.add(1, "FAMS", f)
        for f in famc[p]:
            w.add(1, "FAMC", f)
        w.add(1, "SOUR", "@S1@")
        if p.trees:
            w.add(2, "PAGE", "; ".join(dict.fromkeys(p.trees)))
        for s_ in p.sources:
            w.add(1, "SOUR", srcs[s_])
        for dt, u in p.docs:
            w.add(1, "SOUR", srcs[("doc", dt, u)])
        lines = [tr(f"Метка на сайте: {p.label}.", f"Label on the site: {p.label}.") if p.label else None,
                 (tr("Источник: ", "Source: ") + "; ".join(p.sources) + ".") if p.sources else None,
                 (tr("На древе: ", "On the tree: ") + "; ".join(p.rest) + ".") if p.rest else None] + p.notes
        txt = "\n".join(esc(x) for x in lines if x)
        if txt:
            w.add(1, "NOTE", txt)
    for k, v in fams.items():
        w.add(0, "FAM", xref=fid[k])
        h = k[0] if k[0].sex == "M" else None
        for q in k:
            w.add(1, "HUSB" if q is h else "WIFE", ids[q])
        for c in v["kids"]:
            w.add(1, "CHIL", ids[c])
        if v["note"]:
            w.add(1, "NOTE", esc(str(v["note"])))
        vv = [c for c in v["kids"] if c.link_ver]
        if vv:
            w.add(1, "NOTE", tr("Связь с родителями — версия для: ", "Link to parents is a version for: ") +
                  ", ".join(esc(c.given or c.key) for c in vv) + ".")
        names = {q.node.raw for q in k}
        for fk, fn in ov.get("family_notes", {}).items():
            if set(x.strip() for x in fk.split("+")) <= names or set(x.strip() for x in fk.split("+")) <= {q.id for q in k}:
                w.add(1, "NOTE", esc(fn))
    for s_, x in srcs.items():
        w.add(0, "SOUR", xref=x)
        if s_ == "__site__":
            w.add(1, "TITL", tr("Семейный сайт: полное древо", "Family site: full tree") + (f" — {a.site_url}" if a.site_url else ""))
            w.add(1, "NOTE", tr("Имена, годы, метки и заметки — как в данных древа в день выгрузки.",
                                "Names, years, labels and notes as in the tree data on the day of export."))
        elif isinstance(s_, tuple):
            w.add(1, "TITL", esc(s_[1]))
            w.add(1, "NOTE", esc(s_[2]))
        else:
            w.add(1, "TITL", esc(s_))
    w.add(0, "TRLR")
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(w.out())
    try:
        os.chmod(a.out, 0o644)
    except OSError:
        pass
    for x in nodoc:
        report.append(f'NO LINK: {x} is labelled "document" but has no docs: add [["what the record is", "link"]] '
                      '(scan, archive viewer, index search, or the branch page Source line #src-…), or relabel mem / ver')
    alone = [p for p in persons if not fams_of[p] and not famc[p]]
    print(f"Done: {a.out}: {len(persons)} people, {len(fams)} families (from {os.path.basename(data_path)})")
    for p in alone:
        report.append(f"NOT LINKED to anyone: {p.key}")
    if a.report or alone or nodoc or any(r.startswith("NOT EXPORTED") for r in report):
        for r in report:
            print("  " + r)
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("tree", nargs="?", help="full tree; with no arguments everything comes from the family's pages.conf")
    ap.add_argument("-o", "--out", help="output .ged file")
    ap.add_argument("--overrides", help="overrides JSON (format above)")
    ap.add_argument("--surname", action="append", default=[], help="<branch>=<Surname> for the eldest of the male line who have no surname")
    ap.add_argument("--living", help="living.txt (default <family>/living.txt, if it exists)")
    ap.add_argument("--old-style", choices=["convert", "julian", "asis"], default="convert")
    ap.add_argument("--title", default=None, help="name in the file header; default: the <title> of the site's main page")
    ap.add_argument("--site-url", default="")
    ap.add_argument("--report", action="store_true", help="print the breakdown: who was placed where, what failed")
    a = ap.parse_args(argv)
    fam = os.environ.get("FAMILY_DIR") or (open(os.path.expanduser("~/.letopisets-family-dir")).read().strip()
                                           if os.path.isfile(os.path.expanduser("~/.letopisets-family-dir"))
                                           else os.path.expanduser("~/family"))
    kconf = os.path.join(fam, "pages.conf")
    if os.path.isfile(kconf):
        for line in open(kconf, encoding="utf-8"):
            m = re.match(r"^(kin|labels)=([^#]*)", line.strip())
            if m and m.group(1) == "kin":
                kin_load(m.group(2))
            elif m:
                LABEL_WORDS.extend(x.strip().lower() for x in m.group(2).split("|") if x.strip())
    if not a.tree or not a.out:
        conf = {}
        cp = os.path.join(fam, "pages.conf")
        if os.path.isfile(cp):
            for line in open(cp, encoding="utf-8"):
                m = re.match(r"^(\w+)=([^#]*)", line.strip())
                if m:
                    conf.setdefault(m.group(1), m.group(2).strip())
        sd = conf.get("site_dir", "")
        sd = sd if os.path.isabs(sd) else os.path.join(fam, sd)
        if not a.tree:
            if not sd or not conf:
                ap.error(f"no {cp}: give the tree and -o explicitly")
            a.tree = os.path.join(sd, conf.get("tree") or "tree.html")
        if not a.out:
            a.out = os.path.join(sd or os.path.dirname(a.tree), conf.get("gedcom") or "drevo.ged")
        if not a.site_url and conf.get("site_url"):
            a.site_url = conf["site_url"].rstrip("/") + "/" + (conf.get("tree") or "tree.html")
    if not a.overrides and os.path.isfile(os.path.join(fam, "itogi", "gedcom-popravki.json")):
        a.overrides = os.path.join(fam, "itogi", "gedcom-popravki.json")
    if a.overrides and not os.path.isfile(a.overrides):
        print(f"(overrides file {a.overrides} not found: running without overrides)", file=sys.stderr)
        a.overrides = None

    ov = {}
    if a.overrides:
        with open(a.overrides, encoding="utf-8") as fh:
            ov = json.load(fh)
    pov = ov.get("persons", {})
    sur_def = dict(s.split("=", 1) for s in a.surname)
    sur_def.update(ov.get("surnames", {}))

    dp = data_path_for(a.tree)
    if dp:                       # the full tree is data (tree-data.js): no boxes to parse
        return export_data(a, dp, fam, ov)
    branches = parse_page(a.tree)
    global RU
    _idx = os.path.join(os.path.dirname(a.tree), "index.html")
    _t = re.search(r"<title>([^<]+)</title>", open(_idx, encoding="utf-8").read()) if os.path.isfile(_idx) else None
    RU = bool(re.search("[а-яёіў]", ((a.title or "") + " " + (_t.group(1) if _t else "") + " " +
                                       " ".join(n.raw + " " + n.rel for br in branches for n in br.nodes)).lower()))
    if not branches:
        print("No tree on the page (no .node or .kt-n inside a <section>)", file=sys.stderr)
        return 1
    persons, parents, spouses, sib_groups, uncertain, rel_word, report = build(branches, ov, a.old_style)
    brt = {b.id: b for b in branches}

    def okey(p):
        for n in p.nodes:
            for k in (f"{n.branch}:{n.raw}|{n.rel}", f"{n.branch}:{n.raw}"):
                if k in pov:
                    return pov[k]
        return {}

    # years, sex, labels
    inline_new = []
    for p in persons:
        if p.group:
            continue
        n = p.node
        y = parse_years(n.yr, a.old_style)
        p.birt, p.deat, p.chr = y["birt"], y["deat"], y["chr"]
        p.known_dead = bool(y["dead"] or p.deat is not None)
        p.rest = y["rest"]
        p.maiden, p.married = y["maiden"], y["married"]
        if p.maiden and not p.sur:
            p.sur = p.maiden
        p.sex = guess_sex(rel_word.get(p, ""), p.given, p.sur)
        p.label = label_from(n.rel, n.box)
        if p.version and tr("версия", "version") not in p.label:
            p.label = tr("версия", "version") + (f" ({p.label})" if p.label else "")
        for kind, sp in y["spouses"]:
            spn = re.sub(r"\(([^)]*)\)", "", sp).strip()
            yrs = " · ".join(re.findall(r"\(([^)]*)\)", sp))
            q = Person(Node(branch=n.branch, rel=f"{kind} {p.first()}", raw=spn, yr=yrs, row=n.row, x=None,
                            box=n.box, main=False, idx=-1))
            q.inline = True
            yy = parse_years(yrs, a.old_style)
            q.birt, q.deat, q.rest = yy["birt"], yy["deat"], yy["rest"]
            q.known_dead = bool(yy["dead"] or q.deat is not None)
            q.sex = "F" if kind == "жена" else "M"
            q.label = p.label
            q.spouse_of = p
            q.notes.append(tr(f"на древе — в подписи к «{p.node.raw}»: «{kind} {sp}»",
                               f'on the tree, in the caption of "{p.node.raw}": "{kind} {sp}"'))
            inline_new.append(q)
            spouses.add(frozenset((p, q)))
    persons += inline_new

    # manual overrides
    for p in persons:
        o = okey(p)
        if not o:
            continue
        if o.get("skip"):
            p.skip = True
        if "name" in o:
            m = re.match(r"^(.*?)\s*/(.*)/\s*$", o["name"])
            p.given, p.sur = (m.group(1), m.group(2)) if m else (o["name"], "")
        if "aka" in o:
            p.aka = [tuple((re.match(r"^(.*?)\s*/(.*)/\s*$", x) or re.match(r"^(.*)()$", x)).groups()) for x in o["aka"]]
        for k in ("sex", "label"):
            if k in o:
                setattr(p, k, o[k])
        for ev in ("birt", "deat", "chr"):
            if ev in o:
                e = o[ev]
                old = getattr(p, ev)
                if ev == "chr":
                    old = old[0] if old else None
                d = DateRes(e.get("date", old.date if old else None), e.get("date_note", old.note if old else None))
                if "date" in e and e["date"] is None:
                    d.date = None
                d.plac = e.get("plac")
                d.extra = e.get("note")
                setattr(p, ev, (d, e.get("plac")) if ev == "chr" else d)
        for k in ("resi", "emig", "buri", "occu", "events"):
            for e in (o.get(k) if isinstance(o.get(k), list) else ([o[k]] if k in o else [])):
                p.events.append((k.upper() if k != "events" else e.pop("tag"), e))
        if "note" in o:
            p.notes.append(o["note"])
        if "source" in o:
            p.sources += o["source"] if isinstance(o["source"], list) else [o["source"]]
        if "drop_rest" in o:
            p.rest = [r for r in p.rest if r not in o["drop_rest"]] if isinstance(o["drop_rest"], list) else []
        p.mother_of = o.get("mother_of", [])
        if o.get("dead"):
            p.known_dead = True
        p.inherit_alt = o.get("inherit_alt", False)
    thisyear = datetime.date.today().year

    def byear(q):
        for d in (q.birt, q.chr[0] if q.chr else None):
            m = re.search(r"(\d{4})", d.date) if d and d.date else None
            if m:
                return int(m.group(1))
        return None
    kids_of = defaultdict(set)
    for c, ps in parents.items():
        for q in ps:
            kids_of[q].add(c)

    def surely_old(q):
        """No years of their own, but relatives show the person was born more than a century ago."""
        ys = [(byear(x), lim) for x, lim in
              [(x, 135) for x in parents.get(q, ())] +
              [(x, 100) for x in kids_of.get(q, ())] +
              [(x, 110) for s_ in spouses if q in s_ for x in s_ if x is not q] +
              [(x, 110) for x in persons if x is not q and parents.get(x) and parents.get(x) == parents.get(q)]]
        return any(y and y <= thisyear - lim for y, lim in ys)
    for p in persons:
        if p.group or getattr(p, "skip", False):
            continue
        by = re.search(r"(\d{4})", p.birt.date) if p.birt and p.birt.date else None
        if by and int(by.group(1)) > thisyear - 100 and not p.known_dead:
            p.skip = True
            report.append(f"NOT EXPORTED (born {by.group(1)}, no death on the page: may be alive): {p.key}. "
                          "If surely dead, add {\"dead\": true} to the overrides")
        elif not by and not p.known_dead and not (p.deat and p.deat.date) and not byear(p) and not surely_old(p):
            report.append(f"check: {p.key}: no birth or death year; exported as deceased (the tree must hold no living people)")
    persons = [p for p in persons if not getattr(p, "skip", False)]
    live = set(persons)
    for c in list(parents):
        parents[c] = {q for q in parents[c] if q in live}
    spouses = {s for s in spouses if all(x in live for x in s)}

    resolve_patronymics([p for p in persons if not okey(p).get("name")], parents)
    # surnames: the eldest of the male line get the branch surname; then down from the father; up to the father
    def fathers(c):
        return [q for q in parents[c] if q.sex == "M"]
    for p in persons:
        if p.group or p.sur or p.inline:
            continue
        if not parents[p] and rel_word.get(p) not in ("жена", "муж") and sur_def.get(p.node.branch):
            if not any(p in s for s in spouses) or p.sex == "M":
                p.sur = sur_def[p.node.branch]
                p.sur_src = "branch surname"
    changed = True
    while changed:
        changed = False
        for p in persons:
            if p.group or p.sur or p.inline:
                continue
            fs = [f for f in fathers(p) if f.sur]
            if fs:
                f = fs[0]
                p.sur = feminine(f.aka[0][1] if getattr(f, "inherit_alt", False) and f.aka else f.sur, p.sex)
                changed = True
        for c in persons:
            for f in fathers(c):
                if not f.sur and c.sur and not c.inline and c.maiden is None:
                    f.sur = masculine(c.sur) if c.sex == "F" else c.sur
                    changed = True

    # living.txt and suspected living people
    lf = a.living or os.path.join(fam, "living.txt")
    living = []
    if os.path.isfile(lf):
        with open(lf, encoding="utf-8") as fh:
            living = [l.strip() for l in fh if l.strip() and not l.lstrip().startswith("#")]
    bad = []
    for p in persons:
        full = f"{p.given} {p.sur}".strip().lower()
        for l in living:
            ws = l.lower().split()
            if ws and all(w in full.split() for w in ws):
                bad.append(f'{p.key} matches living.txt "{l}"')
    if bad:
        print("STOP: the tree has a name from living.txt; file not written:\n  " + "\n  ".join(bad), file=sys.stderr)
        return 2

    # ---------------- writing
    people = [p for p in persons if not p.group]
    ids = {p: f"@I{i}@" for i, p in enumerate(people, 1)}
    fams = OrderedDict()   # (husb, wife) → set(children)

    def fam_key(ps):
        ps = sorted(ps, key=lambda q: 0 if q.sex == "M" else 1)
        h = next((q for q in ps if q.sex == "M"), None)
        w_ = next((q for q in ps if q is not h), None)
        return (h, w_)
    order = {p: i for i, p in enumerate(people)}
    for s in sorted(spouses, key=lambda s_: sorted(order.get(x, 0) for x in s_)):
        fams.setdefault(fam_key(sorted(s, key=lambda x: order.get(x, 0))), set())
    for c in people:
        ps = [q for q in parents[c] if q in ids]
        if not ps:
            continue
        if len(ps) == 1:
            q = ps[0]
            # mother confirmed: the child goes into the couple's family
            sp = sorted([s for s in spouses if q in s], key=lambda s_: sorted(order.get(x, 0) for x in s_))
            joined = False
            for s in sp:
                other = next(x for x in s if x is not q)
                if other.inline and c.node.raw in getattr(other, "mother_of", []):
                    fams.setdefault(fam_key([q, other]), set()).add(c)
                    joined = True
            if not joined:
                fams.setdefault(fam_key([q]), set()).add(c)
        else:
            for i in range(0, len(ps), 2):
                fams.setdefault(fam_key(ps[i:i + 2]), set()).add(c)
    for g in sib_groups:
        fams[("sib", frozenset(g))] = set(g)
    fid = {k: f"@F{i}@" for i, k in enumerate(fams, 1)}
    famc, fams_of = defaultdict(list), defaultdict(list)
    for k, kids in fams.items():
        if k[0] != "sib":
            for q in k:
                if q:
                    fams_of[q].append(fid[k])
        for c in kids:
            famc[c].append(fid[k])

    srcs = OrderedDict()
    srcs["__site__"] = "@S1@"
    for p in people:
        for s in p.sources:
            if s not in srcs:
                srcs[s] = f"@S{len(srcs) + 1}@"

    if not a.title:
        idx = os.path.join(os.path.dirname(a.tree), "index.html")
        mt = re.search(r"<title>([^<]+)</title>", open(idx, encoding="utf-8").read()) if os.path.isfile(idx) else None
        a.title = clean(mt.group(1)) if mt else ("Семейная летопись" if RU else "Family chronicle")
    w = W()
    today = datetime.date.today()
    w.add(0, "HEAD")
    w.add(1, "SOUR", "LETOPISETS")
    w.add(2, "VERS", "1.0")
    w.add(2, "NAME", tr("Семейная летопись — выгрузка древа", "Family chronicle: tree export"))
    w.add(1, "DATE", f"{today.day} {MONN[today.month - 1]} {today.year}")
    w.add(1, "SUBM", "@SUBM1@")
    w.add(1, "FILE", os.path.basename(a.out))
    w.add(1, "GEDC")
    w.add(2, "VERS", "5.5.1")
    w.add(2, "FORM", "LINEAGE-LINKED")
    w.add(1, "CHAR", "UTF-8")
    w.add(1, "LANG", "Russian" if RU else "English")
    w.add(1, "NOTE", tr("Выгрузка полного древа семейного сайта. Только умершие и только то, что показано на сайте. "
                        "У каждого человека в NOTE — метка (документ / со слов семьи / версия / догадка / неточно) и источник. "
                        "«Версия» — не доказано. Даты до 1918 из православных метрик: в поле даты — новый стиль, "
                        "исходная дата — в заметке к событию.",
                        "Export of the family site's full tree. Deceased people only, and only what the site shows. "
                        "Each person's NOTE carries the label (document / family memory / version / guess) and the source. "
                        "\"Version\" means not proven. Pre-1918 dates from Orthodox registers: new style in the date field, "
                        "the original date in the event note."))
    w.add(0, "SUBM", xref="@SUBM1@")
    w.add(1, "NAME", a.title)

    def ev(tag, d, lvl=1, plac=None):
        w.add(lvl, tag, None if (d and (d.date or getattr(d, "plac", None) or plac)) else ("Y" if tag == "DEAT" else None))
        if d and d.date:
            w.add(lvl + 1, "DATE", d.date)
        pl = plac or (getattr(d, "plac", None) if d else None)
        if pl:
            w.add(lvl + 1, "PLAC", pl)
        if d and d.note:
            w.add(lvl + 1, "NOTE", d.note)
        if d and getattr(d, "extra", None):
            w.add(lvl + 1, "NOTE", d.extra)

    for p in people:
        w.add(0, "INDI", xref=ids[p])
        drop_sur_in_given(p)
        w.add(1, "NAME", f"{esc(p.given)} /{esc(p.sur)}/".strip())
        if p.given:
            w.add(2, "GIVN", esc(p.given))
        if p.sur:
            w.add(2, "SURN", esc(p.sur))
        for g, s in p.aka:
            if (g, s) == (p.given, p.sur) or not g:
                continue
            w.add(1, "NAME", f"{esc(g)} /{esc(s or p.sur)}/")
            w.add(2, "TYPE", "aka")
        if p.married:
            w.add(1, "NAME", f"{esc(p.given)} /{esc(p.married)}/")
            w.add(2, "TYPE", "married")
        w.add(1, "SEX", p.sex if p.sex in "MF" else "U")
        if p.birt and (p.birt.date or getattr(p.birt, "plac", None) or getattr(p.birt, "extra", None)):
            ev("BIRT", p.birt)
        if p.chr:
            d, pl = p.chr
            ev("CHR", d, plac=pl)
        if p.deat and (p.deat.date or getattr(p.deat, "plac", None) or p.deat.note or getattr(p.deat, "extra", None)):
            ev("DEAT", p.deat)
        else:
            w.add(1, "DEAT", "Y")
        for tag, e in p.events:
            if tag == "OCCU":
                w.add(1, "OCCU", e.get("value"))
                continue
            w.add(1, tag, e.get("value"))
            if e.get("type"):
                w.add(2, "TYPE", e["type"])
            if e.get("date"):
                w.add(2, "DATE", e["date"])
            if e.get("plac"):
                w.add(2, "PLAC", e["plac"])
            if e.get("note"):
                w.add(2, "NOTE", e["note"])
        for f in fams_of[p]:
            w.add(1, "FAMS", f)
        for f in famc[p]:
            w.add(1, "FAMC", f)
        w.add(1, "SOUR", "@S1@")
        w.add(2, "PAGE", "; ".join(dict.fromkeys(f"{brt[n.branch].title}" for n in p.nodes if n.branch in brt)))
        for s in p.sources:
            w.add(1, "SOUR", srcs[s])
        lines = [tr(f"Метка на сайте: {p.label}.", f"Label on the site: {p.label}.") if p.label else None,
                 (tr("Источник: ", "Source: ") + "; ".join(p.sources) + ".") if p.sources else None,
                 tr(f"Подпись на древе: «{p.node.rel}».", f'Tree caption: "{p.node.rel}".')
                 if p.node.rel and not p.inline else None,
                 (tr("На древе: ", "On the tree: ") + "; ".join(p.rest) + ".") if p.rest else None]
        lines += p.notes
        unsure = sorted({q for (a_, q) in uncertain if a_ is p}, key=lambda x: order.get(x, 0))
        if unsure:
            lines.append(tr("Связь — версия: ", "Link is a version: ") + ", ".join(q.given for q in unsure) + ".")
        txt = "\n".join(esc(x) for x in lines if x)
        if txt:
            w.add(1, "NOTE", txt)
    for k, kids in fams.items():
        w.add(0, "FAM", xref=fid[k])
        if k[0] == "sib":
            w.add(1, "NOTE", tr("Братья и сёстры; родители на древе не названы", "Siblings; parents not named on the tree") +
                  ("" if not any(getattr(c, "clan", None) for c in kids) else
                   tr(" (версия рода — в заметках у детей)", " (family version in the children's notes)")) + ".")
        else:
            h, wf = k
            if h:
                w.add(1, "HUSB" if h.sex == "M" else "WIFE", ids[h])
            if wf:
                w.add(1, "WIFE" if wf.sex != "M" or (h and h.sex == "M") else "HUSB", ids[wf])
        for c in sorted(kids, key=lambda q: (q.node.row, q.node.x if q.node.x is not None else 0, q.node.idx)):
            w.add(1, "CHIL", ids[c])
        if k[0] != "sib":
            names = {q.node.raw for q in k if q}
            for fk, fn in ov.get("family_notes", {}).items():
                if set(x.strip() for x in fk.split("+")) <= names:
                    w.add(1, "NOTE", esc(fn))
        vv = [c for c in kids if any((c, q) in uncertain for q in k if q and q != "sib")]
        if vv:
            w.add(1, "NOTE", tr("Связь с родителями — версия для: ", "Link to parents is a version for: ") + ", ".join(c.given for c in vv) + ".")
    for s, x in srcs.items():
        w.add(0, "SOUR", xref=x)
        if s == "__site__":
            w.add(1, "TITL", tr("Семейный сайт: полное древо", "Family site: full tree") + (f" — {a.site_url}" if a.site_url else ""))
            w.add(1, "NOTE", tr("Подписи «кто кому», метки и годы — как на странице в день выгрузки.", "Captions, labels and years as on the page on the day of export."))
        else:
            w.add(1, "TITL", esc(s))
    w.add(0, "TRLR")
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(w.out())
    try:
        os.chmod(a.out, 0o644)
    except OSError:
        pass

    nf = sum(1 for k in fams if k[0] != "sib")
    alone = [p for p in people if not fams_of[p] and not famc[p]]
    print(f"Done: {a.out}: {len(people)} people, {nf} families" +
          (f", {len(fams) - nf} sibling groups without parents" if len(fams) - nf else ""))
    for p in alone:
        report.append(f'NOT LINKED to anyone: {p.key}: "{p.node.rel}"')
    groups = [p for p in persons if p.group]
    for g in groups:
        report.append(f"clan group, not a person (goes into the children's notes): {g.key}")
    if a.report or alone:
        for r in report:
            print("  " + r)
    return 0


if __name__ == "__main__":
    sys.exit(main())
