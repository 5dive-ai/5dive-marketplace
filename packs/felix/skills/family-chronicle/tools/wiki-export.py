#!/usr/bin/env python3
"""Public archive of the family wiki for the "Download the archive" button.

  wiki-export.py [<out.zip>] [--family ~/family] [--branch <id>]

Without <out.zip>: writes <site_dir>/family-archive-<random>.zip (semya-baza-… for a Russian site) (site_dir from pages.conf)
and remembers the name in <family>/wiki/.export-name so later runs overwrite it.
--branch <id>: one branch only — index-<id>.md, voprosy-<id>.md and the files that index links to
(name kept in wiki/.export-name-<id>; a "Download this branch archive" button at the bottom of that branch page).
Drops: every line marked "not for the pages" / «на страницы не выносить» (our working notes),
       every line naming a person from living.txt or marked ЖИВОЙ/ЖИВАЯ/ЖИВЫЕ or LIVING,
       links to memories/ (file names often carry a relative's name),
       every image that is not already published under site_dir.
Copies kept images into img/ (big ones shrunk with ImageMagick if present)
and rewrites the links, so the archive opens offline (Obsidian etc.).
Run with: python3 -I wiki-export.py
"""
import os, re, shutil, subprocess, sys, tempfile, zipfile, hashlib, secrets

args = sys.argv[1:]
fam = os.path.expanduser('~/family')
if '--family' in args:
    i = args.index('--family'); fam = os.path.expanduser(args[i + 1]); del args[i:i + 2]
branch = None
if '--branch' in args:
    i = args.index('--branch'); branch = args[i + 1]; del args[i:i + 2]
wiki = os.path.join(fam, 'wiki')

conf = {}
for line in open(os.path.join(fam, 'pages.conf'), encoding='utf-8'):
    line = line.split('#', 1)[0].strip()
    if '=' in line:
        k, v = line.split('=', 1); conf.setdefault(k.strip(), v.strip())
site_dir = os.path.realpath(os.path.join(fam, conf['site_dir']))

living = []
lp = os.path.join(fam, 'living.txt')
if os.path.exists(lp):
    for l in open(lp, encoding='utf-8'):
        l = l.strip()
        if l and not l.startswith('#'):
            living += [w for w in re.split(r'\s+', l) if len(w) > 2]
# working notes to ourselves never leave the house either: mark such a line "not for the pages" / «на страницы не выносить»
LIVE = r'ЖИВ(ОЙ|АЯ|ЫЕ|ЫХ)|\bLIVING\b|not for the pages|на страницы не выносить'
drop = re.compile(LIVE + '|' + '|'.join(re.escape(w) for w in sorted(set(living))) if living else LIVE, re.I)
ru = conf.get('lang', '').lower().startswith('ru') or (not conf.get('lang') and os.path.exists(os.path.join(wiki, 'index.md')) and re.search('[А-Яа-я]', open(os.path.join(wiki, 'index.md'), encoding='utf-8').read()))
mem_ref = re.compile(r'memories/[^\s|;,)]*')
IMG = re.compile(r'!\[([^\]]*)\]\(([^)]+)\)')
LINK = re.compile(r'(?<!!)\[([^\]]*)\]\(([^)]+)\)')

keep = None
if branch:
    idx = os.path.join(wiki, f'index-{branch}.md')
    if not os.path.isfile(idx):
        sys.exit(f'no {idx}')
    keep = {f'index-{branch}.md'} | ({f'voprosy-{branch}.md'} if os.path.isfile(os.path.join(wiki, f'voprosy-{branch}.md')) else set())
    for m in LINK.finditer(open(idx, encoding='utf-8').read()):
        r = os.path.normpath(m.group(2).split('#')[0])
        if r.endswith('.md') and os.path.isfile(os.path.join(wiki, r)):
            keep.add(r)
start = f'index-{branch}.md' if branch else 'index.md'

if args:
    out = args[0]
    if os.path.dirname(os.path.realpath(out)) == site_dir:   # remember it, so pages-check.sh sees when it falls behind
        open(os.path.join(wiki, '.export-name' + (f'-{branch}' if branch else '')), 'w').write(os.path.basename(out))
else:
    np = os.path.join(wiki, '.export-name' + (f'-{branch}' if branch else ''))
    name = open(np).read().strip() if os.path.exists(np) else f'{"semya-baza" if ru else "family-archive"}-{branch + "-" if branch else ""}{secrets.token_hex(4)}.zip'
    open(np, 'w').write(name); out = os.path.join(site_dir, name)

tmp = tempfile.mkdtemp(); root = os.path.join(tmp, 'semya-baza' if ru else 'family-archive'); os.makedirs(os.path.join(root, 'img'))
copied, dropped = {}, 0
for dp, _, fs in os.walk(wiki):
    for f in fs:
        if not f.endswith('.md'):
            continue
        src = os.path.join(dp, f); rel = os.path.relpath(src, wiki); depth = rel.count('/')
        if keep is not None and rel not in keep:
            continue
        lines = []
        for line in open(src, encoding='utf-8'):
            if drop.search(line):
                dropped += 1; continue
            line = mem_ref.sub('воспоминания родни' if ru else "relatives' memories", line)
            def img(m):
                p = os.path.realpath(os.path.join(dp, m.group(2)))
                if not p.startswith(site_dir + os.sep) or not os.access(p, os.R_OK):
                    return ''
                if p not in copied:
                    name = hashlib.md5(p.encode()).hexdigest()[:6] + '-' + os.path.basename(p)
                    dst = os.path.join(root, 'img', name)
                    if os.path.getsize(p) > 1_500_000 and shutil.which('convert'):
                        name = os.path.splitext(name)[0] + '.jpg'; dst = os.path.join(root, 'img', name)
                        subprocess.run(['convert', p, '-resize', '2000x2000>', '-quality', '80', dst], check=True)
                    else:
                        shutil.copy2(p, dst)
                    copied[p] = name
                return f'![{m.group(1)}]({"../" * depth}img/{copied[p]})'
            line = IMG.sub(img, line)
            line = LINK.sub(lambda m: m.group(0) if m.group(2).startswith('http') or
                            (m.group(2).endswith('.md') and os.path.isfile(os.path.join(dp, m.group(2))) and (keep is None or
                             os.path.relpath(os.path.normpath(os.path.join(dp, m.group(2).split('#')[0])), wiki) in keep)) else m.group(1), line)
            lines.append(line)
        dst = os.path.join(root, rel); os.makedirs(os.path.dirname(dst), exist_ok=True)
        open(dst, 'w', encoding='utf-8').write(''.join(lines))
# readme in the site's language: pages.conf readme=<file> overrides (write your own text there; {start} is filled in)
rp = conf.get('readme') and os.path.join(fam, conf['readme'])
if rp and os.path.isfile(rp):
    rname, rtext = os.path.basename(rp), open(rp, encoding='utf-8').read().replace('{start}', start)
elif ru:
    rname, rtext = 'ПРОЧТИ.txt', ('База знаний семьи: по файлу на каждого предка, места, документы, вопросы.\n'
        'Начните с ' + start + '. Удобно открывать в Obsidian. Живые родные в архив не включены.\n\n'
        'Спрашивать о семье у ИИ-помощника: дайте ему эту папку и скажите:\n'
        '«Отвечай только по этим файлам, начни с ' + start + ', сохраняй метки документ / со слов семьи / версия».\n')
else:
    rname, rtext = 'README.txt', ('The family knowledge base: one file per ancestor, places, documents, questions.\n'
        'Start with ' + start + '. Opens nicely in Obsidian. Living relatives are not included.\n\n'
        'To ask an AI assistant about the family, give it this folder and say:\n'
        '"Answer only from these files, start with ' + start + ', keep the labels document / family memory / version."\n')
open(os.path.join(root, rname), 'w', encoding='utf-8').write(rtext)
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for dp, _, fs in os.walk(root):
        for f in fs:
            p = os.path.join(dp, f); z.write(p, os.path.relpath(p, tmp))
shutil.rmtree(tmp); os.chmod(out, 0o644)
print(f'{out}: {len(copied)} images, {dropped} lines dropped')
