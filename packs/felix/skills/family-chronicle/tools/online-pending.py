#!/usr/bin/env python3
"""Archive references whose online status nobody has checked yet.

Owner-tested 12.2026: a report listed seven archive file numbers as "status unknown / digitised?"
and the line sat for two days while the family was told to photograph them in person; one of them
was online, free, all along. Rules in prose did not stop it, so this check does.

A line counts when it carries an "unknown online status" phrase (PATTERNS, any language added via
--pattern) AND at least one shelfmark like 100/2/345 or 2000/1/678. Each shelfmark is pending until
it appears in the checked file (result of an online check: "100/2/345 | online, the archive's online viewer ... | 11.12")
or in the filed file (an open research task: "100/5/901 | TASK-12 | 11.12").

Usage: online-pending.py --checked=<file> --filed=<file> [--pattern=<regex>]... <file or dir>...
Prints "shelfmark  <- file:line: snippet" per pending shelfmark; nothing when all are handled.
"""
import os, re, sys

PATTERNS = [
    r"status unknown", r"online status unknown", r"pending online check", r"not checked online",
    r"is it digiti[sz]ed", r"digiti[sz]ed\?", r"digitisation unknown",
    r"статус неизвест", r"оцифрован[оаы]? ли", r"не проверено онлайн", r"онлайн не проверен",
    r"czy zdigitalizowan", r"status nieznany",
]
SHELF = re.compile(r"(?<![\d/.])\d{1,4}/\d{1,3}/\d{1,5}(?![\d/])")
SHORT = re.compile(r"(?<![\d/.])(\d{1,3}/\d{1,5})(?![\d/])")  # "4/567" after a full "100/4/..." on the same line


def load(path):
    out = set()
    try:
        for ln in open(path, encoding="utf-8"):
            ln = ln.split("#", 1)[0].strip()
            if ln:
                out.add(ln.split("|", 1)[0].strip())
    except FileNotFoundError:
        pass
    return out


def files(args):
    for a in args:
        if os.path.isdir(a):
            for root, _, names in os.walk(a):
                for n in sorted(names):
                    if n.endswith(".md"):
                        yield os.path.join(root, n)
        elif os.path.isfile(a):
            yield a


def main(argv):
    checked = filed = None
    pats, paths = list(PATTERNS), []
    for a in argv:
        if a.startswith("--checked="): checked = a.split("=", 1)[1]
        elif a.startswith("--filed="): filed = a.split("=", 1)[1]
        elif a.startswith("--pattern="): pats.append(a.split("=", 1)[1])
        else: paths.append(a)
    done = (load(checked) if checked else set()) | (load(filed) if filed else set())
    rx = re.compile("|".join(pats), re.I)
    seen = {}
    for f in files(paths):
        try:
            lines = open(f, encoding="utf-8", errors="replace").read().splitlines()
        except OSError:
            continue
        for i, ln in enumerate(lines, 1):
            if not rx.search(ln):
                continue
            full = SHELF.findall(ln)
            marks = list(full)
            if full:  # expand "100/4/567, 4/890" style lists on the same line
                fond = full[0].split("/")[0]
                for m in SHORT.findall(ln):
                    cand = fond + "/" + m
                    if cand not in marks and not any(x.endswith("/" + m) for x in full):
                        marks.append(cand)
            for m in marks:
                if m not in done and m not in seen:
                    seen[m] = "%s:%d: %s" % (f, i, ln.strip()[:120])
    for m, where in seen.items():
        print("%-14s <- %s" % (m, where))


if __name__ == "__main__":
    main(sys.argv[1:])
