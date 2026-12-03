// "Write to the chronicler / Invite a relative". The chronicler's Telegram bot link lives in data-bot on each .invite
// block (setup: data-bot="https://t.me/<bot_name>?start=family"); data-text and data-copy hold the words, so the page
// language is yours. Every link with class "bot-link" on the page (the chronicler card in the header too) and every
// link inside an invite's .btns gets that address; the button shares it (phone) or copies it (computer).
(function () {
  var cards = document.querySelectorAll('.invite[data-bot]');
  if (!cards.length) return;
  var first = cards[0].getAttribute('data-bot');
  document.querySelectorAll('a.bot-link').forEach(function (a) { a.href = first; });
  cards.forEach(function (c) {
    var bot = c.getAttribute('data-bot'), b = c.querySelector('button'), ok = c.querySelector('.ok');
    c.querySelectorAll('.btns a').forEach(function (a) { a.href = bot; });
    if (!b) return;
    b.addEventListener('click', function () {
      var d = { title: document.title, text: c.getAttribute('data-text') || '', url: bot };
      if (navigator.share) { navigator.share(d).catch(function () {}); return; }
      try { navigator.clipboard.writeText((d.text ? d.text + ' ' : '') + bot).then(function () { if (ok) ok.classList.add('show'); }); }
      catch (e) { prompt(c.getAttribute('data-copy') || 'Copy this link:', bot); }
    });
  });
})();
