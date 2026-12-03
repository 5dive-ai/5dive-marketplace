/* Family chronicle: shared page behaviour. Every page loads it at the end of <body>.
   Words come from data-* attributes on <body>, so the page language is yours:
     data-contents="Contents"  data-close="Close"  data-open-doc="Open the document"  data-demo-note="…"
   1. menu: hides while scrolling down, comes back when scrolling up;
   2. contents: a round button (bottom right) opens a bottom sheet with the page's chapters (Material 3 pattern);
   3. "Aa Larger" switch (.fontsw, data-big = the label while large type is on), remembered in localStorage;
   4. scans: a[data-scans="img/a.jpg::caption|img/b.jpg::caption"] previews on hover, opens full screen on tap;
   5. map: #map + .places li[data-ll="lat,lng"] (Leaflet + OpenStreetMap, no key); without Leaflet the list stays;
   6. example banner: while any invented example block (attribute data-demo) is on the page;
   7. tree boxes: a long name (one long word, such as a patronymic) shrinks to fit its box, down to 75%;
      past that it breaks inside the word (style.css .node), so it never spills out of the box;
   8. document labels: a.badge with an http(s) href (the online record) opens in a new tab; a scan label's
      full-screen view also offers that link. Paper-only records link to the Source line (#id) instead. */
(function () {
  var B = document.body, D = function (k, d) { return (B && B.getAttribute('data-' + k)) || d; };

  /* 1. menu */
  var nav = document.querySelector('.fnav');
  if (nav) {
    var last = window.pageYOffset, tick = false;
    window.addEventListener('scroll', function () {
      if (tick) return; tick = true;
      requestAnimationFrame(function () {
        var y = window.pageYOffset, d = y - last, h = nav.offsetHeight;
        if (y <= h) nav.classList.remove('fnav-hide');
        else if (d > 8) nav.classList.add('fnav-hide');
        else if (d < -8) nav.classList.remove('fnav-hide');
        if (Math.abs(d) > 8 || y <= h) last = y;
        tick = false;
      });
    }, { passive: true });
    window.addEventListener('hashchange', function () { nav.classList.add('fnav-hide'); });
  }

  /* 6. example banner */
  if (document.querySelector('[data-demo]')) {
    var dn = document.createElement('div'); dn.className = 'demo-note';
    dn.textContent = D('demo-note', 'Example: the people and places on this page are invented. The chronicler is replacing them with your family.');
    if (nav) nav.insertAdjacentElement('afterend', dn); else B.insertBefore(dn, B.firstChild);
  }

  /* 3. larger type */
  var fs = document.querySelector('.fontsw');
  if (fs) {
    var lbl = fs.lastChild, off = lbl ? lbl.textContent : '', on = fs.getAttribute('data-big') || off;
    var set = function (big) { document.documentElement.classList.toggle('big', big); fs.setAttribute('aria-pressed', big); if (lbl) lbl.textContent = big ? on : off; };
    set(document.documentElement.classList.contains('big'));
    fs.addEventListener('click', function () {
      var big = !document.documentElement.classList.contains('big'); set(big);
      try { localStorage.setItem('fontBig', big ? '1' : '0'); } catch (e) {}
    });
  }

  /* 8. document labels → the record itself, in a new tab (before the map: the map block may return early) */
  var isUrl = function (a) { return /^https?:/i.test(a.getAttribute('href') || ''); };
  document.querySelectorAll('a.badge').forEach(function (a) {
    if (!isUrl(a)) return;
    a.target = '_blank'; a.rel = 'noopener';
    if (!a.title) a.title = D('open-doc', 'Open the document');
  });

  /* full tree: the "swipe sideways" hint only where the tree really is wider than the screen */
  document.querySelectorAll('.tree-full').forEach(function (t) {
    var h = t.parentNode.querySelector('.hint');
    if (h && t.scrollWidth <= t.clientWidth + 2) h.style.display = 'none';
  });

  /* 2. contents sheet */
  var hs = [].slice.call(document.querySelectorAll('h2')).filter(function (h) {
    return h.offsetParent !== null && h.textContent.trim() && !h.closest('nav,footer,.news');
  });
  if (hs.length >= 3) {
    var T = D('contents', 'Contents');
    var chip = document.createElement('button'); chip.type = 'button'; chip.className = 'toc-chip'; chip.setAttribute('aria-label', T);
    chip.innerHTML = '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M3 6h2v2H3zm4 0h14v2H7zM3 11h2v2H3zm4 0h14v2H7zm-4 5h2v2H3zm4 0h14v2H7z"/></svg>';
    var scrim = document.createElement('div'); scrim.className = 'toc-scrim';
    var sh = document.createElement('nav'); sh.className = 'toc-sheet'; sh.setAttribute('aria-label', T);
    sh.innerHTML = '<div class="hd"></div><div class="tt"></div>'; sh.querySelector('.tt').textContent = T;
    var links = hs.map(function (h, i) {
      var t = h.closest('section[id]') || h; if (!t.id) t.id = 'part-' + (i + 1);
      var a = document.createElement('a'); a.href = '#' + t.id; a.textContent = h.textContent.trim(); sh.appendChild(a); return a;
    });
    var open = function (o) { sh.classList.toggle('open', o); scrim.classList.toggle('open', o); };
    chip.addEventListener('click', function () { open(true); });
    scrim.addEventListener('click', function () { open(false); });
    sh.addEventListener('click', function (e) { if (e.target.tagName === 'A') open(false); });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape') open(false); });
    var cur = -1, t2 = false;
    var upd = function () {
      t2 = false; var y = window.innerHeight * 0.3, c = 0;
      hs.forEach(function (h, i) { if (h.getBoundingClientRect().top < y) c = i; });
      if (c !== cur) { cur = c; links.forEach(function (a, i) { a.classList.toggle('cur', i === c); }); }
      chip.classList.toggle('show', hs[0].getBoundingClientRect().top < window.innerHeight * 0.6);
    };
    window.addEventListener('scroll', function () { if (!t2) { t2 = true; requestAnimationFrame(upd); } }, { passive: true });
    B.appendChild(scrim); B.appendChild(sh); B.appendChild(chip); upd();
  }

  /* 4. scans */
  var scans = document.querySelectorAll('a[data-scans]');
  if (scans.length) {
    var pop = document.createElement('div'); pop.className = 'scanpop'; B.appendChild(pop);
    var box = document.createElement('div'); box.className = 'scanbox';
    box.innerHTML = '<div class="in"><button type="button"></button><div class="c"></div></div>';
    box.querySelector('button').textContent = '✕ ' + D('close', 'Close'); B.appendChild(box);
    var esc = function (s) { var d = document.createElement('div'); d.textContent = s; return d.innerHTML; };
    var html = function (a) {
      return a.getAttribute('data-scans').split('|').map(function (x) {
        var p = x.split('::'); return '<img src="' + esc(p[0]) + '" alt=""><p>' + esc(p[1] || '') + '</p>';
      }).join('');
    };
    var hover = window.matchMedia && matchMedia('(hover:hover)').matches;
    scans.forEach(function (a) {
      if (hover) {
        a.addEventListener('mouseenter', function () {
          pop.innerHTML = html(a); pop.style.display = 'block';
          var r = a.getBoundingClientRect(), top = r.bottom + 8;
          pop.style.left = Math.max(8, Math.min(r.left, innerWidth - pop.offsetWidth - 8)) + 'px';
          if (top + pop.offsetHeight > innerHeight) top = Math.max(8, r.top - pop.offsetHeight - 8);
          pop.style.top = top + 'px';
        });
        a.addEventListener('mouseleave', function () { pop.style.display = 'none'; });
      }
      a.addEventListener('click', function (e) {
        e.preventDefault(); pop.style.display = 'none';
        var go = a.classList.contains('badge') && isUrl(a) ? '<p><a href="' + esc(a.getAttribute('href')) + '" target="_blank" rel="noopener" style="color:inherit">' + esc(D('open-doc', 'Open the document')) + ' →</a></p>' : '';
        box.querySelector('.c').innerHTML = html(a) + go; box.style.display = 'block';
      });
    });
    box.addEventListener('click', function (e) { if (e.target === box || e.target.tagName === 'BUTTON') box.style.display = 'none'; });
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape') box.style.display = 'none'; });
  }

  /* 5. map */
  var M = document.getElementById('map');
  if (M) {
    var pts = [].slice.call(document.querySelectorAll('.places li[data-ll]'));
    if (!window.L || !pts.length) { M.classList.add('off'); return; }
    var touch = L.Browser.touch && window.matchMedia('(pointer:coarse)').matches;
    var map = L.map(M, { scrollWheelZoom: false, tap: false, dragging: !touch, touchZoom: true });
    if (touch && M.getAttribute('data-hint')) { var hp = document.createElement('p'); hp.className = 'maphint'; hp.textContent = M.getAttribute('data-hint'); M.insertAdjacentElement('afterend', hp); }
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', { maxZoom: 12, attribution: '&copy; OpenStreetMap' }).addTo(map);
    var c = getComputedStyle(document.documentElement).getPropertyValue('--accent').trim() || '#8a2c1f';
    var small = window.innerWidth < 600, ll = {}, all = [];
    pts.forEach(function (li) {
      var p = li.getAttribute('data-ll').split(',').map(Number); if (p.length !== 2 || isNaN(p[0]) || isNaN(p[1])) return;
      var b = li.querySelector('b'), s = li.querySelector('span'), name = b ? b.textContent.trim() : '';
      var sub = s ? s.textContent.replace(/^\s*[—–-]\s*/, '').trim() : '';
      var dir = li.getAttribute('data-dir') || 'top', off = { top: [0, -8], bottom: [0, 8], left: [-8, 0], right: [8, 0] }[dir] || [0, -8];
      var tip = document.createElement('span'); tip.innerHTML = '<b></b>' + (small || !sub ? '' : '<br><span></span>');
      tip.querySelector('b').textContent = name; if (tip.querySelector('span')) tip.querySelector('span').textContent = sub;
      L.circleMarker(p, { radius: 8, color: c, weight: 2, fillColor: '#fffdf8', fillOpacity: 1 }).addTo(map)
        .bindTooltip(tip, { permanent: true, direction: dir, offset: off });
      if (li.id) ll[li.id] = p; all.push(p);
    });
    pts.forEach(function (li) {
      var to = li.getAttribute('data-to'), p = li.getAttribute('data-ll').split(',').map(Number);
      if (to && ll[to]) L.polyline([p, ll[to]], { color: c, weight: 2, opacity: .7, dashArray: '6 6' }).addTo(map);
    });
    if (all.length === 1) map.setView(all[0], 9); else map.fitBounds(all, { paddingTopLeft: [40, 60], paddingBottomRight: [60, 50] });
  }
  /* 7. tree boxes */
  function fit() {
    Array.prototype.forEach.call(document.querySelectorAll('.node .nm, .node .rel'), function (el) {
      el.style.fontSize = ''; el.style.overflowWrap = 'normal';
      var fs = parseFloat(getComputedStyle(el).fontSize), min = fs * 0.75;
      while (el.scrollWidth > el.clientWidth + 1 && fs > min) { fs -= 0.5; el.style.fontSize = fs + 'px'; }
      el.style.overflowWrap = '';
    });
  }
  if (document.querySelector('.node')) {
    var fitT; fit();
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(fit);
    window.addEventListener('resize', function () { clearTimeout(fitT); fitT = setTimeout(fit, 150); });
    document.addEventListener('click', function (e) { if (e.target.closest && e.target.closest('.fontsw')) setTimeout(fit, 0); });
  }
})();
