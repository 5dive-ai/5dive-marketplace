/* Fan view of the full tree: the couple (or one person) in the middle, every ring one generation further back.
   Same people, colours and details panel as the cards: data from tree-data.js, the rest from tree-chart.js, which loads
   this file by itself on the page that has #dt-host. Nothing to add to the page.
   Shown only when FAMILY.ui has a "fan" block (its words), so a translated site never gets English buttons.
   Father on the left, mother on the right. A sector is as wide as the known ancestors behind it, so one deep line stays
   readable; an unknown parent beside a known one is an empty dashed sector. Tap a name: the details panel, with a button
   that draws the fan from that person. Link straight to it: tree.html?view=fan. No libraries. */
(function () {
  var X = window.FAMILY_TREE, F = window.FAMILY, cards = document.getElementById('dt-host');
  if (!X || !cards || !F || !F.ui || !F.ui.fan || !X.list.length || document.getElementById('ft-host')) return;
  var P = F.people, U = F.ui.fan, SRC = F.ui.src || {}, esc = X.esc, R = 500, C0 = 74, HALF = 0.45;
  function w(k, d) { return U[k] != null ? U[k] : d; }
  function each(l, f) { Array.prototype.forEach.call(l, f); }
  function dist(a, b) { return Math.sqrt((a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1])); }
  // a loop in the data (someone their own ancestor) cannot be drawn: leave the cards alone
  var state = {};
  function loops(id) {
    if (state[id]) return state[id] === 1;
    state[id] = 1; var bad = X.parents(id).some(loops); state[id] = 2; return bad;
  }
  if (Object.keys(P).some(loops)) return;

  function depthBelow(id) { var m = 0; X.parents(id).forEach(function (x) { m = Math.max(m, 1 + depthBelow(x)); }); return m; }
  function leaves(id) { var n = 0; X.parents(id).forEach(function (x) { n += leaves(x); }); return n || 1; }
  function genOf(t, id) {
    var found = X.base(t);
    (function walk(l, g) { l.forEach(function (x) { if (x === id) found = g; walk(X.parents(x), g + 1); }); })(X.roots(t), X.base(t));
    return found;
  }
  function weight(id, d, D) {
    var p = P[id], leaf = 1 + Math.max(0, 4 - d) * 0.2;      // inner rings are shorter: their last people get a little more
    if (d >= D) return leaf;
    var f = p.f && P[p.f], m = p.m && P[p.m];
    if (!f && !m) return leaf;
    return Math.max(leaf, (f ? weight(p.f, d + 1, D) : HALF) + (m ? weight(p.m, d + 1, D) : HALF));
  }

  // geometry: angles in degrees, 0 = straight up, clockwise
  function pt(r, a) { a = a * Math.PI / 180; return (r * Math.sin(a)).toFixed(2) + ' ' + (-r * Math.cos(a)).toFixed(2); }
  function sector(r0, r1, a, b) {
    var big = b - a > 180 ? 1 : 0;
    return 'M' + pt(r1, a) + 'A' + r1 + ' ' + r1 + ' 0 ' + big + ' 1 ' + pt(r1, b) + 'L' + pt(r0, b)
      + (r0 ? 'A' + r0 + ' ' + r0 + ' 0 ' + big + ' 0 ' + pt(r0, a) : '') + 'Z';
  }
  function inset(r0, r1, a, b, k) {
    var g = Math.min((k / Math.max(r0, 20) + k / r1) * 57.3 / 2, (b - a) / 4);
    return sector(r0 + k, r1 - k, a + g, b - g);
  }
  function grow(e, r, a, b) {      // the picture is cropped to what is really drawn
    [a, b, -270, -180, -90, 0, 90, 180, 270].forEach(function (t) {
      if (t < a - 0.01 || t > b + 0.01) return;
      var x = r * Math.sin(t * Math.PI / 180), y = -r * Math.cos(t * Math.PI / 180);
      e[0] = Math.min(e[0], x); e[1] = Math.min(e[1], y); e[2] = Math.max(e[2], x); e[3] = Math.max(e[3], y);
    });
  }

  // names: as on the cards (up to the first comma when the colour names the family), without brackets
  function label(p) { var n = String(p.n || '').replace(/\s*\([^)]*\)/g, ''); return (p.r ? n.split(',')[0] : n).trim() || '?'; }
  function years(p) { var y = String(p.y || ''); return /\d/.test(y) ? y.replace(/(\d{1,2}\.)?\d{1,2}\.(?=\d{4})/g, '') : ''; }
  var cx = document.createElement('canvas').getContext('2d'), WID = {};
  function tw(s, size, year) {
    var k = (year ? 'y' : 'n') + s;
    if (WID[k] == null) { cx.font = (year ? '400 100px "PT Sans",system-ui,sans-serif' : '700 100px "PT Serif",Georgia,serif'); WID[k] = cx.measureText(s).width; }
    return WID[k] * size / 100;
  }
  function wraps(words) {          // every way to break a short name into lines
    var out = [];
    for (var m = 0; m < (1 << (words.length - 1)); m++) {
      var l = [words[0]];
      for (var i = 1; i < words.length; i++) { if (m >> (i - 1) & 1) l.push(words[i]); else l[l.length - 1] += ' ' + words[i]; }
      out.push(l);
    }
    return out;
  }
  // the largest type that fits the sector, along the ring ('t') or along the radius ('r'); the years go when there is no room
  function fitText(p, r0, r1, span, max) {
    var W = wraps(label(p).split(/\s+/).slice(0, 5)), best = null, tan = Math.tan(Math.min(span / 2, 80) * Math.PI / 180), mid = (r0 + r1) / 2, pad = 5;
    [years(p), ''].forEach(function (yy) {
      if (best && best.s >= 9) return;
      W.forEach(function (l) {
        for (var s = max; s >= 5; s -= 0.5) {
          if (best && s <= best.s) break;
          var L = l.map(function (t) { return { t: t, w: tw(t, s), s: s, h: s * 1.16 }; });
          if (yy) L.push({ t: yy, w: tw(yy, s * 0.78, 1), s: s * 0.78, h: s * 0.99, y: 1 });
          var H = 0, wide = 0; L.forEach(function (q) { H += q.h; wide = Math.max(wide, q.w); });
          var r = mid + H / 2, ok = H <= r1 - r0 - 2 * pad;
          if (ok) L.forEach(function (q) { var lo = r - q.h; if (q.w / 2 > lo * tan - pad || Math.sqrt(r * r + q.w * q.w / 4) > r1 - 1) ok = false; r = lo; });
          if (ok) { best = { s: s, L: L, H: H, dir: 't' }; break; }
          if (wide <= r1 - r0 - 2 * pad && H / 2 <= (mid - wide / 2) * tan - 3) { best = { s: s, L: L, H: H, dir: 'r' }; break; }
        }
      });
    });
    return best;
  }
  function text(p, r0, r1, a, b, max) {
    var f = fitText(p, r0, r1, b - a, max); if (!f) return '';   // no room: the sector still opens on tap
    var mid = (a + b) / 2, y = -f.H / 2, rot = f.dir === 't' ? (Math.abs(mid) > 100 ? mid + 180 : mid) : (mid < 0 ? mid + 90 : mid - 90);
    return '<text transform="translate(' + pt((r0 + r1) / 2, mid) + ') rotate(' + rot.toFixed(2) + ')">' + f.L.map(function (q) {
      y += q.h;
      return '<tspan x="0" y="' + (y - q.h * 0.24).toFixed(2) + '" font-size="' + q.s.toFixed(1) + '"' + (q.y ? ' class="y"' : '') + '>' + esc(q.t) + '</tspan>';
    }).join('') + '</text>';
  }
  function group(id, inner) {
    var p = P[id];
    return '<g class="ft-c ' + esc(p.src || 'doc') + '" tabindex="0" role="button" data-id="' + esc(id) + '" aria-label="' + esc(p.n + (p.y ? ', ' + p.y : '')) + '" style="--rc:' + esc(X.colorOf(p)) + '">' + inner + '</g>';
  }
  function fill(p, k) { return ' style="fill:color-mix(in srgb,' + esc(X.colorOf(p)) + ' ' + k + '%,var(--card))"'; }

  function draw(v) {
    var full = Math.max.apply(0, v.root.map(depthBelow)), D = v.near ? Math.min(3, full) : full, two = v.root.length > 1;
    v.full = full; C0 = D <= 4 ? 112 : 74;                    // few rings: a bigger middle
    var K = C0 / 74, ws = v.root.map(function (x) { return weight(x, 0, D); }), sum = 0;
    ws.forEach(function (x) { sum += x; });
    var span = Math.max(190, Math.min(300, sum * 24)), rw = (R - C0) / Math.max(D, 1), max = Math.min(27, rw * 0.36 + 4);
    var ext = [-C0, -C0, C0, C0], cells = [], links = [];
    if (two) { var lo = sum * 0.3; ws = ws.map(function (x) { return Math.max(x, lo); }); sum = ws[0] + ws[1]; }

    function blank(d, a, b) {
      var r0 = C0 + (d - 1) * rw, r1 = r0 + rw; grow(ext, r1, a, b);
      cells.push('<g class="ft-q" aria-hidden="true"><path d="' + inset(r0, r1, a, b, 4) + '"/><text transform="translate(' + pt((r0 + r1) / 2, (a + b) / 2) + ')" y="4">?</text></g>');
    }
    function cell(id, d, a, b) {
      var p = P[id], r0 = C0 + (d - 1) * rw, r1 = C0 + d * rw;
      if (d) {
        grow(ext, r1, a, b);
        cells.push(group(id, '<path d="' + sector(r0, r1, a, b) + '"' + fill(p, p.src === 'ver' ? 10 : p.src === 'mem' ? 20 : 34) + '/><path class="in" d="' + inset(r0, r1, a, b, 4) + '"/>' + text(p, r0, r1, a, b, max)));
      }
      var f = p.f && P[p.f], m = p.m && P[p.m]; if (!f && !m) return;
      if (d >= D) { var c = pt(r1 - 7, (a + b) / 2).split(' '); links.push('<circle class="ft-dots" cx="' + c[0] + '" cy="' + c[1] + '" r="4.5"/>'); return; }
      if (p.link === 'ver') links.push('<path class="ft-lk" d="M' + pt(r1, a + 1) + 'A' + r1 + ' ' + r1 + ' 0 ' + (b - a > 180 ? 1 : 0) + ' 1 ' + pt(r1, b - 1) + '"/>');
      var wf = f ? weight(p.f, d + 1, D) : HALF, wm = m ? weight(p.m, d + 1, D) : HALF, k = a + (b - a) * wf / (wf + wm);
      if (f) cell(p.f, d + 1, a, k); else blank(d + 1, a, k);
      if (m) cell(p.m, d + 1, k, b); else blank(d + 1, k, b);
    }
    var at = -span / 2;
    v.root.forEach(function (id, i) { var b = at + span * ws[i] / sum; cell(id, 0, at, b); at = b; });

    // the middle: a full disc, split upright between the couple
    var mid = v.root.map(function (id, i) {
      var p = P[id], words = label(p).split(/\s+/), l = two ? [words[0]] : words.slice(0, 3), x = two ? (i ? C0 * 0.48 : -C0 * 0.48) : 0, y = years(p), sz = (two ? 17 : 15) * K, ys = (11.5 * K).toFixed(1);
      l.forEach(function (t) { sz = Math.min(sz, sz * (two ? C0 * 0.84 : C0 * 1.6) / tw(t, sz)); });
      var disc = two ? 'M0 ' + (-C0) + 'A' + C0 + ' ' + C0 + ' 0 0 ' + (i ? 1 : 0) + ' 0 ' + C0 + 'Z' : 'M0 ' + (-C0) + 'A' + C0 + ' ' + C0 + ' 0 1 1 -.01 ' + (-C0) + 'Z';
      var t = l.map(function (s, j) { return '<tspan x="' + x + '" y="' + ((j - (l.length - 1) / 2) * sz * 1.15 + (y ? -1 : 5) * K).toFixed(1) + '" font-size="' + sz.toFixed(1) + '">' + esc(s) + '</tspan>'; }).join('');
      if (y && two) t += y.split(/\s*–\s*/).slice(0, 2).map(function (s, j) { return '<tspan class="y" x="' + x + '" y="' + ((17 + j * 13) * K).toFixed(1) + '" font-size="' + ys + '">' + esc(j ? '– ' + s : s) + '</tspan>'; }).join('');
      else if (y) t += '<tspan class="y" x="0" y="' + (l.length / 2 * sz * 1.15 + 12 * K).toFixed(1) + '" font-size="' + ys + '">' + esc(y) + '</tspan>';
      return group(id, '<path d="' + disc + '"' + fill(p, 46) + '/><text>' + t + '</text>');
    }).join('');
    v.vb = [ext[0] - 7, ext[1] - 7, ext[2] - ext[0] + 14, ext[3] - ext[1] + 14]; v.z = null;
    return '<svg class="ft-svg" style="max-width:' + Math.round(Math.min(860, 820 * v.vb[2] / v.vb[3])) + 'px" viewBox="' + v.vb.join(' ') + '" role="group" aria-label="' + esc(v.t.title) + '">' + cells.join('') + links.join('') + mid + '</svg>';
  }

  // the switch, the host, one box per tree
  var small = window.matchMedia && window.matchMedia('(max-width:560px)').matches;
  var views = X.list.map(function (t) {
    var r = X.roots(t), n = 0; r.forEach(function (x) { n += leaves(x); });
    return { t: t, home: r, root: r, near: small || n > 40 };       // a phone or a very wide tree starts with the near generations
  });
  function btn(a, t) { return '<button type="button" data-a="' + a + '">' + esc(t) + '</button>'; }
  var sw = document.createElement('div'), host = document.createElement('div');
  sw.className = 'ft-switch'; sw.setAttribute('role', 'group');
  sw.innerHTML = '<button type="button" data-v="cards">' + esc(w('cards', 'Cards')) + '</button><button type="button" data-v="fan">' + esc(w('fan', 'Fan')) + '</button>';
  host.id = 'ft-host'; host.hidden = true;
  host.innerHTML = views.map(function (v) {
    return '<section class="tbranch ft-box"><div class="ft-h" role="heading" aria-level="2"></div>' + (v.t.sub ? '<p class="pl">' + esc(v.t.sub) + '</p>' : '') + '<p class="dt-lg">' + X.legend(v.t) + '</p>'
      + '<div class="ft-tools">' + btn('back', w('back', '← Whole family')) + btn('near', '') + btn('plus', w('plus', 'Closer')) + btn('minus', w('minus', 'Further')) + btn('whole', w('whole', 'Show all of it')) + '</div>'
      + '<div class="ft-draw"></div><p class="dt-hint">' + esc(w('hint', '')) + '</p></section>';
  }).join('') + '<p class="dt-legend"><span><i></i>' + esc(SRC.doc || 'document') + '</span><span><i class="mem"></i>' + esc(SRC.mem || 'family memory') + '</span><span><i class="ver"></i>' + esc(SRC.ver || 'version') + '</span>'
    + '<span><i class="ln"></i>' + esc(w('link', 'the link is a version')) + '</span><span>? ' + esc(w('unknown', 'name not known')) + '</span><span>● ' + esc(w('deeper', 'more ancestors further back')) + '</span><span>' + esc(w('colour', 'colour: family line')) + '</span></p>';
  cards.parentNode.insertBefore(sw, cards); cards.parentNode.insertBefore(host, cards.nextSibling);
  var boxes = host.querySelectorAll('.ft-box');

  function tool(box, a) { return box.querySelector('[data-a="' + a + '"]'); }
  function svgOf(box) { return box.querySelector('.ft-svg'); }
  function show(i) {
    var v = views[i], box = boxes[i], one = v.root !== v.home;
    box.querySelector('.ft-draw').innerHTML = draw(v);
    box.querySelector('.ft-h').textContent = one ? w('anc', 'Ancestors: {name}').replace('{name}', P[v.root[0]].n) : v.t.title;
    tool(box, 'back').hidden = !one; tool(box, 'near').hidden = v.full <= 3;
    tool(box, 'near').textContent = v.near ? w('all', 'All generations') : w('near', 'Near generations');
    apply(box, v);
  }
  function apply(box, v) {
    var s = svgOf(box), on = !!v.z;
    s.setAttribute('class', 'ft-svg' + (on ? ' zoomed' : '')); s.setAttribute('viewBox', (v.z || v.vb).join(' '));
    tool(box, 'minus').hidden = !on; tool(box, 'whole').hidden = !on;
  }
  function clamp(v, z) {
    z[0] = Math.max(v.vb[0], Math.min(v.vb[0] + v.vb[2] - z[2], z[0])); z[1] = Math.max(v.vb[1], Math.min(v.vb[1] + v.vb[3] - z[3], z[1])); return z;
  }
  function zoom(box, v, k, px, py) {     // k > 1: closer; px, py (0..1): the point that stays put
    var o = v.z || v.vb, wd = Math.max(v.vb[2] / 8, o[2] / k), h = wd * v.vb[3] / v.vb[2];
    if (px == null) { px = py = 0.5; if (!v.z) { px = -v.vb[0] / v.vb[2]; py = -v.vb[1] / v.vb[3]; } }
    v.z = wd >= v.vb[2] * 0.99 ? null : clamp(v, [o[0] + (o[2] - wd) * px, o[1] + (o[3] - h) * py, wd, h]);
    apply(box, v);
  }
  function person(i, id) {
    var v = views[i]; X.open(id, genOf(v.t, id));
    if (!X.parents(id).length || (v.root.length === 1 && v.root[0] === id)) return;
    var b = document.createElement('button'); b.type = 'button'; b.className = 'ft-more'; b.textContent = w('more', 'Show these ancestors as a fan');
    b.onclick = function () { X.panel.hidden = true; v.root = [id]; show(i); boxes[i].scrollIntoView({ block: 'start' }); };
    X.panel.querySelector('.dt-pin').appendChild(b);
  }

  each(boxes, function (box, i) {
    var v = views[i], area = box.querySelector('.ft-draw'), pts = {}, moved = false, start = null;
    box.querySelector('.ft-tools').addEventListener('click', function (e) {
      var a = e.target.getAttribute('data-a'); if (!a) return;
      if (a === 'back') { v.root = v.home; show(i); } else if (a === 'near') { v.near = !v.near; show(i); }
      else if (a === 'plus') zoom(box, v, 1.6); else if (a === 'minus') zoom(box, v, 1 / 1.6); else { v.z = null; apply(box, v); }
    });
    // drag when zoomed in, pinch with two fingers; an ordinary swipe still scrolls the page
    function now() {
      var p = Object.keys(pts).map(function (k) { return pts[k]; });
      return p.length > 1 ? { c: [(p[0][0] + p[1][0]) / 2, (p[0][1] + p[1][1]) / 2], d: dist(p[0], p[1]) } : { c: p[0].slice(), d: 0 };
    }
    function snap() { var q = now(); start = { z: (v.z || v.vb).slice(), r: svgOf(box).getBoundingClientRect(), c: q.c, d: q.d }; }
    area.addEventListener('pointerdown', function (e) { if (!Object.keys(pts).length) moved = false; pts[e.pointerId] = [e.clientX, e.clientY]; snap(); });
    window.addEventListener('pointermove', function (e) {
      if (!pts[e.pointerId] || !start) return;
      pts[e.pointerId] = [e.clientX, e.clientY];
      var q = now(); if (q.d || dist(q.c, start.c) > 7) moved = true;
      if (!moved || (!q.d && !v.z)) return;
      var u = start.z[2] / start.r.width, wd = q.d && start.d ? Math.max(v.vb[2] / 8, Math.min(v.vb[2], start.z[2] * start.d / Math.max(20, q.d))) : start.z[2], n = wd / start.r.width;
      var gx = start.z[0] + (start.c[0] - start.r.left) * u, gy = start.z[1] + (start.c[1] - start.r.top) * u;
      v.z = wd >= v.vb[2] * 0.99 ? null : clamp(v, [gx - (q.c[0] - start.r.left) * n, gy - (q.c[1] - start.r.top) * n, wd, wd * v.vb[3] / v.vb[2]]);
      apply(box, v);
    });
    ['pointerup', 'pointercancel'].forEach(function (t) { window.addEventListener(t, function (e) { if (!pts[e.pointerId]) return; delete pts[e.pointerId]; if (Object.keys(pts).length) snap(); else start = null; }); });
    area.addEventListener('touchmove', function (e) { if (e.touches.length > 1 && e.cancelable) e.preventDefault(); }, { passive: false });
    area.addEventListener('wheel', function (e) {
      if (!e.ctrlKey && !e.metaKey) return;
      e.preventDefault(); var r = svgOf(box).getBoundingClientRect(); zoom(box, v, Math.exp(-e.deltaY * 0.01), (e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height);
    }, { passive: false });
    area.addEventListener('click', function (e) { var c = e.target.closest('.ft-c'); if (c && !moved) person(i, c.getAttribute('data-id')); });
    area.addEventListener('keydown', function (e) {
      if (e.key !== 'Enter' && e.key !== ' ') return;
      var c = e.target.closest('.ft-c'); if (c) { e.preventDefault(); person(i, c.getAttribute('data-id')); }
    });
  });

  var lede = document.querySelector('.lede'), lede0 = lede && lede.textContent, legend = null, drawn = false;
  each(document.querySelectorAll('.dt-legend'), function (l) { if (!host.contains(l)) legend = l; });
  function all() { WID = {}; views.forEach(function (_, i) { show(i); }); }
  function view(k, save) {
    var fan = k === 'fan'; host.hidden = !fan; cards.hidden = fan;
    if (legend) legend.style.display = fan ? 'none' : '';
    if (lede && U.lede) lede.textContent = fan ? U.lede : lede0;
    each(sw.children, function (b) { b.setAttribute('aria-pressed', String(b.getAttribute('data-v') === k)); });
    if (fan && !drawn) { drawn = true; all(); if (document.fonts && document.fonts.ready) document.fonts.ready.then(all); }   // measured again with the page's own type
    if (save) try { localStorage.setItem('treeView', k); } catch (e) {}
    if (!fan) window.dispatchEvent(new Event('tree-cards'));
  }
  sw.addEventListener('click', function (e) { var k = e.target.getAttribute('data-v'); if (k) view(k, true); });
  // a link to a tree on this page (#branch) means its cards
  document.addEventListener('click', function (e) {
    var a = e.target.closest && e.target.closest('a[href^="#"]'), t = a && document.getElementById(a.getAttribute('href').slice(1));
    if (t && cards.contains(t) && !host.hidden) view('cards');
  }, true);
  var q = /[?&]view=(fan|cards)/.exec(location.search), saved = null;
  try { saved = localStorage.getItem('treeView'); } catch (e) {}
  view(q ? q[1] : location.hash ? 'cards' : saved === 'fan' ? 'fan' : 'cards');
})();
