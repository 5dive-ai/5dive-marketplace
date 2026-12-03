/* "What's new": one feed (news.json) for the home page and every branch page.
   <div id="news-box" class="news" data-branch="all|<branch-id>" data-title="What's new" data-more="More news"></div>
   Home (data-branch="all") shows every line, a branch page only its own. The newest line is open, older ones
   sit under "More news": the only fold on the site. Words come from the data-* attributes, so the page language is yours. */
(function () {
  var box = document.getElementById('news-box');
  if (!box) return;
  var branch = box.getAttribute('data-branch') || 'all';
  var feed = box.getAttribute('data-feed') || 'news.json';
  var H = box.getAttribute('data-title') || "What's new";
  var MORE = box.getAttribute('data-more') || 'More news';
  var lang = document.documentElement.lang || undefined;
  function esc(t) { var d = document.createElement('div'); d.textContent = t == null ? '' : String(t); return d.innerHTML; }
  function fmt(iso) { try { return new Date(iso + 'T12:00:00').toLocaleDateString(lang, { day: 'numeric', month: 'long', year: 'numeric' }); } catch (e) { return iso; } }
  function li(n) {
    return '<li><a href="' + esc(n.href) + '">' + esc(n.title) + ':</a> ' + esc(n.text) +
      (n.tag ? ' <span class="tg">' + esc(n.tag) + '</span>' : '') + '</li>';
  }
  fetch(feed, { cache: 'no-cache' }).then(function (r) { return r.json(); }).then(function (all) {
    var list = all.filter(function (n) { return branch === 'all' || n.branch === branch; });
    if (!list.length) { box.style.display = 'none'; return; }
    var rest = list.slice(1);
    var html = '<div class="news-h"><b>' + esc(H) + '</b><span>' + fmt(list[0].date) + '</span></div><ul>' + li(list[0]) + '</ul>';
    if (rest.length) html += '<details class="news-more"><summary>' + esc(MORE) + ' (' + rest.length + ')</summary><ul>' + rest.map(li).join('') + '</ul></details>';
    box.innerHTML = html;
  }).catch(function () { box.style.display = 'none'; });
})();
