/* Family trees from window.FAMILY (tree-data.js), one rule set for every person.
   Full tree:  <div id="dt-host"></div> on tree.html: every entry of FAMILY.trees, one section each.
   Short tree: <div class="dt-mini" data-root="<id>" data-depth="2"></div> on the home and branch pages
               (data-root: one id or "<husband id>,<wife id>"; data-depth: generations above the root, 2–3).
   The root (a couple side by side, or one person) sits at the bottom; above every person are their parents; one row
   per generation, named in the sticky left column (names are absolute: a short tree's rows have the same names as on
   the full tree); the colour of a card's top stripe is the family line the person was born into. Tap a card: details,
   documents, brothers and sisters (#dt-panel, made here when the page has none).
   A "document" label is always a link: one record → opens it; several → the "Documents" list in the panel.
   Every visible word comes from FAMILY.ui, so translating the site = translating ui and the names.
   The full tree also has a fan view: tree-fan.js, loaded from here (needs FAMILY.ui.fan, its words).
   No libraries, plain ES5. Shared code: site-refresh.sh copies the template's copy over the site's. */
(function () {
  var self = document.currentScript, F = window.FAMILY, host = document.getElementById('dt-host'), minis = document.querySelectorAll('.dt-mini');
  if (!F || (!host && !minis.length)) return;
  var P = F.people || {}, COL = F.colors || {}, U = F.ui || {}, TREES = F.trees || [], GREY = '#9a8a72';
  function esc(t) { return String(t == null ? '' : t).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  function w(k, d) { return U[k] != null ? U[k] : d; }
  var SRC = w('src', { doc: 'document', mem: 'family memory', ver: 'version' });

  // family line: a father inherits his child's line; wives carry their own (r in the data)
  var changed = true;
  while (changed) {
    changed = false;
    Object.keys(P).forEach(function (id) {
      var p = P[id];
      if (p.r && p.f && P[p.f] && !P[p.f].r) { P[p.f].r = p.r; changed = true; }
    });
  }
  function colorOf(p) { return COL[p.r] || GREY; }
  function nth(list, more, k) { return list && k < list.length ? list[k] : String(more || '').replace('{n}', k - 1); }
  function genName(k) { return nth(w('gen', []), w('genMore', '{n}× great-grandparents'), k); }
  function genOne(k, s) { return s === 'f' ? nth(w('oneF', []), w('oneMoreF', '{n}× great-grandmother'), k) : nth(w('oneM', []), w('oneMoreM', '{n}× great-grandfather'), k); }
  function parents(id) { var p = P[id]; return p ? [p.f, p.m].filter(function (x) { return x && P[x]; }) : []; }
  function countSib(list) { return list.filter(function (x) { return String(x).charAt(0) !== '?'; }).length || list.length; }
  function roots(t) { return (t.root || []).filter(function (x) { return P[x]; }).slice(0, 2); }
  function base(t) { return t.rootGen == null ? 1 : +t.rootGen; }
  // absolute generation of every person: from the first full tree that reaches them
  var GEN = {};
  function genWalk(id, g) { if (!P[id] || GEN[id] != null) return; GEN[id] = g; parents(id).forEach(function (x) { genWalk(x, g + 1); }); }
  TREES.forEach(function (t) { roots(t).forEach(function (r) { genWalk(r, base(t)); }); });
  function lim(t) { return t.depth == null ? 99 : +t.depth; }

  function layout(t, S) {
    var CW = S.cw, CH = S.ch, GX = S.gx, GY = S.gy, W = {}, pos = {}, maxD = 0, seen = {}, L = lim(t);
    function ups(id, d) { return d >= L ? [] : parents(id); }
    function measure(id, d) {
      if (seen[id]) return (W[id] = CW);          // the same ancestor twice (cousins married): drawn once
      seen[id] = 1;
      var ps = ups(id, d), sum = 0;
      ps.forEach(function (x, i) { sum += measure(x, d + 1) + (i ? GX : 0); });
      return (W[id] = Math.max(CW, sum));
    }
    function place(id, x0, d) {
      if (pos[id]) return;
      maxD = Math.max(maxD, d);
      var ps = ups(id, d), cx;
      pos[id] = { x: 0, d: d };
      if (ps.length) {
        var tot = 0; ps.forEach(function (x, i) { tot += W[x] + (i ? GX : 0); });
        var x = x0 + (W[id] - tot) / 2, cs = [];
        ps.forEach(function (q) { place(q, x, d + 1); cs.push(pos[q].x + CW / 2); x += W[q] + GX; });
        cx = (cs[0] + cs[cs.length - 1]) / 2;
      } else cx = x0 + W[id] / 2;
      pos[id].x = cx - CW / 2;
    }
    var R = roots(t), a = R[0], b = R[1], width;
    measure(a, 0);
    if (b) {
      measure(b, 0);
      var gap = GX * 3, wed = 26;
      place(a, 0, 0); place(b, W[a] + gap, 0);
      // the couple side by side, at the seam between their two trees
      var seam = W[a] + gap / 2;
      pos[a].x = seam - wed / 2 - CW; pos[b].x = seam + wed / 2;
      var shift = Math.max(0, -pos[a].x);
      if (shift) Object.keys(pos).forEach(function (id) { pos[id].x += shift; });
      width = Math.max(W[a] + gap + W[b] + shift, pos[b].x + CW);
    } else { place(a, 0, 0); width = W[a]; }
    Object.keys(pos).forEach(function (id) { pos[id].y = (maxD - pos[id].d) * (CH + GY); });
    return { pos: pos, w: width, h: (maxD + 1) * CH + maxD * GY, maxD: maxD, a: a, b: b };
  }

  function draw(t, S) {
    var L = layout(t, S), pos = L.pos, CW = S.cw, CH = S.ch, GY = S.gy, g0 = base(t), svg = [], cards = [], bands = [], labels = [];
    for (var d = 0; d <= L.maxD; d++) {
      var y = (L.maxD - d) * (CH + GY);
      if (d % 2 === 0) bands.push('<div class="dt-band" style="top:' + Math.max(0, y - GY / 2) + 'px;height:' + (CH + GY) + 'px"></div>');
      labels.push('<div class="dt-gl" style="top:' + y + 'px;height:' + CH + 'px"><span>' + esc(genName(g0 + d)) + '</span></div>');
    }
    Object.keys(pos).forEach(function (id) {
      var p = P[id], q = pos[id], ps = parents(id).filter(function (x) { return pos[x] && pos[x].d === q.d + 1; });
      var sib = p.sib && p.sib.length ? '<span class="dt-sib" title="' + esc(w('sibs', '')) + '">+' + countSib(p.sib) + '</span>' : '';
      // the stripe already names the family: the card shows the name only up to the first comma ("…, née X" on tap)
      var nm = p.r ? String(p.n || '').split(',')[0] : p.n;
      cards.push('<button type="button" class="dt-c ' + esc(p.src || 'doc') + (p.main ? ' main' : '') + '" data-id="' + esc(id) + '" data-g="' + (g0 + q.d) + '" style="left:' + q.x + 'px;top:' + q.y + 'px;--rc:' + esc(colorOf(p)) + '">'
        + '<span class="dt-r">' + esc(p.r || '') + '</span><span class="dt-n' + (p.o ? ' two' : '') + '">' + esc(nm) + '</span>'
        + (p.o ? '<span class="dt-o">' + esc(p.o) + '</span>' : '') + '<span class="dt-y">' + esc(p.y) + '</span>' + sib + '</button>');
      if (!ps.length) return;
      var cx = q.x + CW / 2, top = q.y, bar = top - GY / 2, dash = p.link === 'ver' ? ' class="v"' : '';
      var xs = ps.map(function (x) { return pos[x].x + CW / 2; });
      var mid = (xs[0] + xs[xs.length - 1]) / 2, pb = pos[ps[0]].y + CH;
      xs.forEach(function (x) { svg.push('<path' + dash + ' d="M' + x + ' ' + pb + 'V' + bar + '"/>'); });
      if (xs.length > 1) svg.push('<path' + dash + ' d="M' + xs[0] + ' ' + bar + 'H' + xs[1] + '"/>');
      svg.push('<path' + dash + ' d="M' + mid + ' ' + bar + 'H' + cx + 'V' + top + '"/>');
    });
    if (L.b) {
      var ya = pos[L.a].y + CH / 2, xa = pos[L.a].x + CW, xb = pos[L.b].x;
      svg.push('<path class="w" d="M' + xa + ' ' + (ya - 2) + 'H' + xb + 'M' + xa + ' ' + (ya + 2) + 'H' + xb + '"/>');
    }
    var gw = S.gw;
    return '<div class="dt-canvas" style="width:' + (L.w + gw + 8) + 'px;height:' + L.h + 'px">'
      + '<div class="dt-gut" style="width:' + gw + 'px;height:' + L.h + 'px">' + labels.join('') + '</div>'
      + '<div class="dt-chart" style="left:' + gw + 'px;width:' + L.w + 'px;height:' + L.h + 'px">' + bands.join('')
      + '<svg class="dt-lines" width="' + L.w + '" height="' + L.h + '" viewBox="0 0 ' + L.w + ' ' + L.h + '">' + svg.join('') + '</svg>'
      + cards.join('') + '</div></div>';
  }

  function linesLegend(t) {
    var seen = {}, out = [], grey = false, done = {}, L = lim(t);
    function walk(id, d) {
      var p = P[id]; if (!p || done[id]) return; done[id] = 1;
      if (p.r && COL[p.r]) { if (!seen[p.r]) { seen[p.r] = 1; out.push(p.r); } } else grey = true;
      if (d < L) parents(id).forEach(function (x) { walk(x, d + 1); });
    }
    roots(t).forEach(function (x) { walk(x, 0); });
    return out.map(function (r) { return '<span><i style="background:' + esc(COL[r]) + '"></i>' + esc(r) + '</span>'; }).join('')
      + (grey ? '<span><i style="background:' + GREY + '"></i>' + esc(w('other', 'other lines')) + '</span>' : '');
  }

  var S, list = TREES.filter(function (t) { return roots(t).length; });
  function sizes() {
    var small = window.matchMedia && window.matchMedia('(max-width:560px)').matches;
    // gw = the generation-name column (style.css .dt-gl: words wrap on a computer, run upwards on a phone)
    return small ? { cw: 112, ch: 94, gx: 8, gy: 28, gw: 30 } : { cw: 136, ch: 96, gx: 12, gy: 32, gw: 100 };
  }
  // start on the root: the couple's seam (or the one person) in the middle, the bottom row in view
  function centre(sc, t) {
    var R = roots(t), c = sc.querySelector('.dt-c[data-id="' + R[0] + '"]');
    if (c) sc.scrollLeft = Math.max(0, c.offsetLeft + S.gw + (R.length > 1 ? S.cw + 13 : S.cw / 2) - sc.clientWidth / 2);
    sc.scrollTop = sc.scrollHeight;
  }
  function miniTree(m) {
    var R = (m.getAttribute('data-root') || '').split(',').map(function (x) { return x.trim(); }).filter(function (x) { return P[x]; });
    var g = m.getAttribute('data-gen');
    return { root: R, depth: +(m.getAttribute('data-depth') || 2), rootGen: g != null ? +g : (R.length && GEN[R[0]] != null ? GEN[R[0]] : 1) };
  }
  function render() {
    S = sizes();
    Array.prototype.forEach.call(minis, function (m) {
      var t = miniTree(m);
      if (!t.root.length) { m.innerHTML = ''; return; }   // its people are not in tree-data.js yet
      m.innerHTML = '<p class="dt-lg">' + linesLegend(t) + '</p>'
        + '<div class="dt-tools"><button type="button" class="dt-fit">' + esc(w('fit', 'Fit to screen')) + '</button></div>'
        + '<div class="dt-scroll"><div class="dt-zoom">' + draw(t, S) + '</div></div>'
        + '<p class="dt-hint">' + esc(w('hintMini', '')) + '</p>';
      var sc = m.querySelector('.dt-scroll'), cv = m.querySelector('.dt-canvas'), fb = m.querySelector('.dt-fit');
      centre(sc, t);
      // owner 11.12: a deep short tree did not fit the phone. Wider than the screen: show it whole at first, the button brings full size back
      if (cv && cv.offsetWidth > sc.clientWidth + 8) fit(fb); else fb.parentNode.hidden = true;
    });
    if (!host) return;
    host.innerHTML = list.map(function (t) {
      var links = (t.links || []).map(function (l) { return '<a class="tree-more" href="' + esc(l[1]) + '">' + esc(l[0]) + ' →</a>'; }).join('');
      return '<section class="tbranch dt-box" id="' + esc(t.id) + '"' + (F.demo ? ' data-demo' : '') + '>'
        + (t.alias || []).map(function (x) { return '<span class="dt-anchor" id="' + esc(x) + '"></span>'; }).join('')
        + '<h2>' + esc(t.title) + '</h2>' + (t.sub ? '<p class="pl">' + esc(t.sub) + '</p>' : '')
        + '<p class="dt-lg">' + linesLegend(t) + '</p>'
        + '<div class="dt-tools"><button type="button" class="dt-fit">' + esc(w('fit', 'Fit to screen')) + '</button></div>'
        + '<div class="dt-scroll"><div class="dt-zoom">' + draw(t, S) + '</div></div>'
        + (t.wed ? '<p class="dt-wed">' + esc(t.wed) + '</p>' : '')
        + '<p class="dt-hint">' + esc(w('hint', '')) + '</p>' + links + '</section>';
    }).join('');
    Array.prototype.forEach.call(host.querySelectorAll('.dt-scroll'), function (sc, i) { centre(sc, list[i]); });
  }
  render();
  var lastW = window.innerWidth;
  window.addEventListener('resize', function () { if (Math.abs(window.innerWidth - lastW) > 80) { lastW = window.innerWidth; render(); } });

  function fit(btn) {
    var box = btn.closest('.dt-box, .dt-mini'), sc = box.querySelector('.dt-scroll'), z = box.querySelector('.dt-zoom'), c = box.querySelector('.dt-canvas');
    if (z.style.transform) {
      z.style.transform = ''; z.style.height = ''; z.style.width = ''; sc.classList.remove('fitted');
      sc.scrollTop = sc.scrollHeight; btn.textContent = w('fit', 'Fit to screen'); return;
    }
    var k = Math.min(1, (sc.clientWidth - 4) / c.offsetWidth);
    z.style.transformOrigin = '0 0'; z.style.transform = 'scale(' + k + ')';
    z.style.height = (c.offsetHeight * k) + 'px'; z.style.width = (c.offsetWidth * k) + 'px';
    sc.classList.add('fitted'); sc.scrollLeft = 0; btn.textContent = w('zoom', 'Zoom in');
  }

  var panel = document.getElementById('dt-panel');
  if (!panel) { panel = document.createElement('div'); panel.id = 'dt-panel'; panel.hidden = true; document.body.appendChild(panel); }
  // a "document" label is always a link: to the record itself (one) or to the list of records (several)
  function docs(p) { return (p.docs || []).filter(function (d) { return d && d[1]; }); }
  function srcBadge(p) {
    var k = p.src || 'doc', ds = docs(p), t = esc(SRC[k] || k);
    if (ds.length === 1) return '<a class="dt-src ' + esc(k) + '" href="' + esc(ds[0][1]) + '" target="_blank" rel="noopener">' + t + ' ↗</a>';
    if (ds.length > 1) return '<a class="dt-src ' + esc(k) + ' dt-go" href="#dt-docs">' + t + ' ↓</a>';
    return '<span class="dt-src ' + esc(k) + '">' + t + '</span>';
  }
  function docList(p) {
    var ds = docs(p); if (!ds.length) return '';
    return '<p id="dt-docs"><b>' + esc(w('docs', 'Documents:')) + '</b></p><ol class="dt-docs">' + ds.map(function (d) {
      return '<li><a href="' + esc(d[1]) + '" target="_blank" rel="noopener">' + esc(d[0] || d[1]) + '</a></li>'; }).join('') + '</ol>';
  }
  function open(id, g) {
    var p = P[id]; if (!p) return;
    var par = parents(id).map(function (x) { return P[x].n; });
    var h = '<button type="button" class="dt-x" aria-label="' + esc(w('close', 'Close')) + '">×</button>'
      + '<div class="dt-pg">' + esc(genOne(+g, p.s)) + (p.r ? ' · ' + esc(p.r) : '') + ' · ' + srcBadge(p) + '</div>'
      + '<h3>' + esc(p.n) + '</h3>' + (p.o ? '<div class="dt-po">' + esc(w('inRecords', 'in the records:')) + ' <i>' + esc(p.o) + '</i></div>' : '')
      + '<div class="dt-py">' + esc(p.y) + '</div>'
      + (par.length ? '<p><b>' + esc(w('parents', 'Parents:')) + '</b> ' + esc(par.join(' ' + w('and', 'and') + ' ')) + (p.link === 'ver' ? ' <i>' + esc(w('linkVer', '')) + '</i>' : '') + '</p>' : '')
      + (p.sib && p.sib.length ? '<p><b>' + esc(w('sibs', '')) + (p.sibNote ? ' — ' + esc(p.sibNote) : '') + '</b></p><ul>'
        + p.sib.map(function (s) { s = String(s); return s.charAt(0) === '?' ? '<li>' + esc(s.slice(1).trim()) + ' <i>' + esc(w('sibVer', '')) + '</i></li>' : '<li>' + esc(s) + '</li>'; }).join('') + '</ul>' : '')
      + (p.note ? '<p>' + esc(p.note) + '</p>' : '')
      + docList(p);
    panel.innerHTML = '<div class="dt-pin" role="dialog" aria-modal="true">' + h + '</div>';
    panel.hidden = false;
    panel.querySelector('.dt-x').onclick = function () { panel.hidden = true; };
  }
  document.addEventListener('click', function (e) {
    if (!e.target.closest) return;
    var f = e.target.closest('.dt-fit'); if (f) { fit(f); return; }
    var go = e.target.closest('.dt-go'); if (go) { e.preventDefault(); var l = document.getElementById('dt-docs'); if (l) l.scrollIntoView({ behavior: 'smooth', block: 'start' }); return; }
    var c = e.target.closest('.dt-c'); if (c) open(c.getAttribute('data-id'), c.getAttribute('data-g'));
  });
  panel.addEventListener('click', function (e) { if (e.target === panel) panel.hidden = true; });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape') panel.hidden = true; });

  // the fan view of the full tree draws from the same data, colours and details panel
  if (host && U.fan) {
    window.FAMILY_TREE = { open: open, parents: parents, roots: roots, base: base, colorOf: colorOf, legend: linesLegend, list: list, esc: esc, panel: panel };
    // a full tree drawn while hidden has no width to centre in: centre it when the cards come back
    window.addEventListener('tree-cards', function () { Array.prototype.forEach.call(host.querySelectorAll('.dt-scroll:not(.fitted)'), function (sc, i) { if (!sc.scrollLeft) centre(sc, list[i]); }); });
    var s = document.createElement('script');
    s.src = self && self.src ? self.src.replace('tree-chart.js', 'tree-fan.js') : 'tree-fan.js';
    document.body.appendChild(s);
  }
})();
