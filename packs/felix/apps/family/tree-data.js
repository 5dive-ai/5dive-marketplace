/* Full tree data: the ONE place tree.html draws the full tree from (tree-chart.js), and the one place
   gedcom-export.py builds the GEDCOM download from. After "window.FAMILY = " it is STRICT JSON: double quotes,
   no comments, no trailing commas, one ";" at the end. Check it after every edit (see SKILL.md, Trees).

   ui      every word the charts show (full tree and the short trees): translate these and the names.
           gen = generation rows, index 0 = parents, 1 = grandparents, 2 = great-grandparents, …;
           deeper rows use genMore, where {n} = how many "great-" (3 → "3× great-grandparents").
           fan = the words of the fan view (tree-fan.js); without this block the page has no fan.
           oneM / oneF = the same for one man / one woman (details panel), oneMoreM / oneMoreF past the arrays.
   colors  family line → colour of the stripe on top of each card (a line not listed: grey, "other lines").
   trees   one chart per couple (or per single person) at the bottom; their ancestors above them. Short trees on the
           home and branch pages draw from the same people: <div class="dt-mini" data-root="id" data-depth="2">.
           id     = the anchor (tree.html#id); alias = more anchors (e.g. each branch id in pages.conf);
           root   = ["husband id", "wife id"] or ["person id"]; rootGen = which ui.gen row the root stands in
                    (default 1: grandparents); title, sub = heading and one line under it;
           wed    = one line under the chart (the marriage); links = [["text", "page.html"], …].
   people  id → person. n = name; y = years ("1868 – 1931", "≈1840 – ?", "after 1864"); s = "m" | "f";
           src = "doc" (documents, or firmly remembered) | "mem" (family memory, no document) | "ver" (a version);
           f / m = father / mother id; link = "ver" when the link to the parents is only a version;
           sib = brothers and sisters, one line each, shown on tap (a leading "?" marks a version);
           sibNote = a short remark after "Brothers and sisters"; note = details shown on tap;
           docs = [["what the record is", "link"], …]: EVERY src "doc" person needs at least one: a scan (img/…),
                  an archive viewer URL, an index search URL, or the branch page's Source line (smiths.html#src-…);
                  no link → src "mem" or "ver". The "document" label in the details panel opens it (several: a list);
           o = the name as the original record writes it, when its language or spelling differs from the site's
               (a Latin or Polish form, an old spelling): a small italic line on the card, "in the records:" on tap;
           r = the family line a person was born into: a father inherits his child's line, so set it only on
               the youngest of a line and on each wife (her own line); main = 1 for the people the tree is about.
   demo    true only for the template's invented example: branch-add.sh replaces it with an empty skeleton
           (ui kept), gedcom-export.py never exports it, pages-ack.sh refuses while it is there.
   Living people are never listed here. */
window.FAMILY = {
 "demo": true,
 "ui": {
  "gen": [
   "Parents",
   "Grandparents",
   "Great-grandparents",
   "Great-great-grandparents"
  ],
  "genMore": "{n}× great-grandparents",
  "oneM": [
   "father",
   "grandfather",
   "great-grandfather",
   "great-great-grandfather"
  ],
  "oneF": [
   "mother",
   "grandmother",
   "great-grandmother",
   "great-great-grandmother"
  ],
  "oneMoreM": "{n}× great-grandfather",
  "oneMoreF": "{n}× great-grandmother",
  "src": {
   "doc": "document",
   "mem": "family memory",
   "ver": "version"
  },
  "parents": "Parents:",
  "and": "and",
  "sibs": "Brothers and sisters",
  "sibVer": "(version)",
  "linkVer": "(the link is a version)",
  "fit": "Fit to screen",
  "zoom": "Zoom in",
  "hint": "Swipe sideways · tap a person for details, brothers and sisters",
  "other": "other lines",
  "close": "Close",
  "docs": "Documents:",
  "inRecords": "in the records:",
  "hintMini": "Tap a person for details, documents, brothers and sisters",
  "fan": {
   "cards": "Cards",
   "fan": "Fan",
   "lede": "The couple in the middle, each ring one generation further back: father on the left, mother on the right. Tap a name to see the records. Living people are not shown.",
   "hint": "Tap a name for details, documents, brothers and sisters. Closer: two fingers or the button.",
   "all": "All generations",
   "near": "Near generations",
   "back": "← Whole family",
   "plus": "Closer",
   "minus": "Further",
   "whole": "Show all of it",
   "more": "Show these ancestors as a fan",
   "anc": "Ancestors: {name}",
   "link": "the link is a version",
   "unknown": "name not known",
   "deeper": "more ancestors further back",
   "colour": "colour: family line"
  }
 },
 "colors": {"Hollins": "#3f6b45", "Marrows": "#2f7a8a", "Pikes": "#6b4a9b", "Fennicks": "#a5691b"},
 "trees": [
  {"id": "demo", "alias": [], "root": ["walter", "clara"], "rootGen": 1, "title": "Walter and Clara", "sub": "Left: Walter's forebears (the Hollins of Fernhollow); right: Clara's (the Marrows of Saltmere). An invented example family.", "wed": "Walter and Clara married in 1923 in Port Ellery (document)", "links": [["Stories and documents of this line", "index.html"]]}
 ],
 "people": {
  "walter": {"r": "Hollins", "n": "Walter Hollin", "y": "1897 – 1966", "s": "m", "src": "doc", "f": "thomas", "m": "ellen", "main": 1,
   "sib": ["Ada Hollin, 1899 – 1918", "? Frederick, born about 1902"],
   "note": "Left Fernhollow for Port Ellery after the First World War. His son Henry (1925 – 2009) is not on this chart: his children are alive.",
   "docs": [["Baptism, Fernhollow parish register, 1897 (example scan)", "img/demo-record.svg"]]},
  "clara": {"r": "Marrows", "n": "Clara Hollin, née Marrow", "y": "1901 – 1979", "s": "f", "src": "doc", "f": "samuel", "m": "mary", "main": 1,
   "sib": ["Edith Marrow, 1898 – 1970"],
   "note": "Born in Saltmere; the marriage record of 1923 names her father, the ferryman Samuel Marrow.",
   "docs": [["Marriage record, Port Ellery, 1923 (example scan)", "img/demo-record.svg"], ["Baptism index, Saltmere, 1901 (example search)", "https://example.org/saltmere-baptisms-1901"]]},
  "thomas": {"n": "Thomas Hollin", "y": "1868 – 1931", "s": "m", "src": "doc", "f": "joseph", "m": "ann", "o": "Thomas Hollyn",
   "sib": ["Martha Hollin, 1866 – 1940", "William Hollin, 1871 – 1872"],
   "note": "Carter and smallholder in Fernhollow. His baptism in 1868 names his parents, Joseph and Ann.",
   "docs": [["Baptism, Fernhollow parish register, 1868, No. 41 (example scan)", "img/demo-record.svg"], ["Carter's licence, 1890 (example scan)", "img/demo-record.svg"]]},
  "ellen": {"r": "Pikes", "n": "Ellen, née Pike", "y": "≈1870 – ≈1940", "s": "f", "src": "mem",
   "note": "The family remembers her maiden name; no record found yet."},
  "joseph": {"n": "Joseph Hollin", "y": "≈1840 – ?", "s": "m", "src": "doc", "o": "Josephus Hollin",
   "note": "Carter in Fernhollow: so his son's baptism calls him in 1868; the register, kept in Latin, writes him Josephus. His year of birth comes from his age in a later record: a version, about 60%.",
   "docs": [["Baptism of his son Thomas, Fernhollow, 1868, No. 41 (example scan)", "img/demo-record.svg"]]},
  "ann": {"n": "Ann", "y": "? – ?", "s": "f", "src": "doc",
   "note": "Named as the mother in Thomas's baptism, 1868. Her maiden name is not known; her marriage record would tell it.",
   "docs": [["Baptism of her son Thomas, Fernhollow, 1868, No. 41 (example scan)", "img/demo-record.svg"]]},
  "samuel": {"n": "Samuel Marrow", "y": "≈1865 – 1929", "s": "m", "src": "doc", "f": "john_m", "link": "ver",
   "sib": ["? Robert Marrow, ferryman's boy in 1881"],
   "sibNote": "from the 1881 census",
   "note": "Ferryman at Saltmere; burial record 1929.",
   "docs": [["Burial register, Saltmere, 1929 (example scan)", "img/demo-record.svg"]]},
  "mary": {"r": "Fennicks", "n": "Mary, née Fennick", "y": "1868 – 1935", "s": "f", "src": "doc",
   "note": "Marriage record of 1895, Saltmere.",
   "docs": [["Marriage record, Saltmere, 1895 (example scan)", "img/demo-record.svg"]]},
  "john_m": {"n": "John Marrow?", "y": "≈1830 – ?", "s": "m", "src": "ver",
   "note": "A ferryman named Marrow is in the 1851 census; that he is Samuel's father is a guess."}
 }
};
