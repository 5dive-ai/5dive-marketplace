'use strict';
// Minimal SMTP sender, no dependencies. Credentials are read at runtime from
// the agent's own mailbox config (~/.claude/channels/email/config.json) and are
// never copied into data/ or logged.

const net = require('net');
const fs = require('fs');
const os = require('os');
const path = require('path');

function loadSmtp() {
  const p = process.env.DEATH_BUTTON_SMTP_CONFIG ||
    path.join(os.homedir(), '.claude', 'channels', 'email', 'config.json');
  const cfg = JSON.parse(fs.readFileSync(p, 'utf8'));
  const s = cfg.smtp;
  if (!s || !s.host || !s.port) throw new Error('no smtp settings in ' + p);
  return {
    host: s.host,
    port: Number(s.port),
    user: s.user,
    pass: s.pass,
    from: cfg.address,
    fromName: cfg.name || '',
  };
}

function encodeHeader(s) {
  return String(s).replace(/[\r\n]+/g, ' ').slice(0, 900);
}

function b64(s) { return Buffer.from(s, 'utf8').toString('base64'); }

function buildMessage(smtp, { toName, to, subject, text, messageId, date }) {
  const from = smtp.fromName ? `"${smtp.fromName.replace(/"/g, '')}" <${smtp.from}>` : `<${smtp.from}>`;
  const toHdr = toName ? `"${toName.replace(/"/g, '')}" <${to}>` : `<${to}>`;
  const body = String(text).replace(/\r?\n/g, '\r\n');
  const head = [
    `From: ${from}`,
    `To: ${toHdr}`,
    `Subject: =?UTF-8?B?${b64(encodeHeader(subject))}?=`,
    `Date: ${date.toUTCString()}`,
    `Message-ID: <${messageId}>`,
    'MIME-Version: 1.0',
    'Content-Type: text/plain; charset=utf-8',
    'Content-Transfer-Encoding: 8bit',
  ].join('\r\n');
  return head + '\r\n\r\n' + body + '\r\n';
}

// One message per connection: connect, greet, AUTH, MAIL, RCPT, DATA, QUIT.
function sendMail({ toName, to, subject, text }) {
  const smtp = loadSmtp();
  const message = buildMessage(smtp, {
    toName, to, subject, text,
    messageId: `${Date.now()}.${Math.random().toString(36).slice(2)}@${smtp.from.split('@')[1] || 'localhost'}`,
    date: new Date(),
  });
  const dotStuffed = message.replace(/(^|\r\n)\./g, '$1..');

  const queue = [];
  if (smtp.user && smtp.pass) queue.push(['EHLO death-button', 250]);
  else queue.push(['EHLO death-button', 250]);
  if (smtp.user && smtp.pass) queue.push([`AUTH PLAIN ${b64('\0' + smtp.user + '\0' + smtp.pass)}`, 235]);
  queue.push([`MAIL FROM:<${smtp.from}>`, 250]);
  queue.push([`RCPT TO:<${to}>`, 250]);
  queue.push(['DATA', 354]);
  queue.push([dotStuffed + '\r\n.', 250]);
  queue.push(['QUIT', 221]);

  return new Promise((resolve, reject) => {
    const sock = net.connect({ host: smtp.host, port: smtp.port });
    sock.setTimeout(20000);
    let buf = '';
    let i = 0;
    let greeted = false;
    let done = false;
    const finish = (err) => {
      if (done) return;
      done = true;
      sock.destroy();
      err ? reject(err) : resolve();
    };
    const next = () => {
      if (i >= queue.length) return finish(null);
      sock.write(queue[i][0] + '\r\n');
    };
    sock.on('timeout', () => finish(new Error('smtp timeout')));
    sock.on('error', (e) => finish(e));
    sock.on('close', () => { if (!done) finish(new Error('smtp closed early')); });
    sock.on('data', (chunk) => {
      buf += chunk;
      let idx;
      while ((idx = buf.indexOf('\r\n')) !== -1) {
        const line = buf.slice(0, idx);
        buf = buf.slice(idx + 2);
        if (/^\d{3}-/.test(line)) continue;   // continuation of a multi-line reply
        const code = Number(line.slice(0, 3));
        if (!greeted) {
          if (code !== 220) return finish(new Error('smtp greeting: ' + line));
          greeted = true;
          return next();
        }
        const expected = queue[i][1];
        if (code !== expected) return finish(new Error(`smtp ${queue[i][0].slice(0, 10)} -> ${line}`));
        i++;
        if (i >= queue.length) return finish(null);
        return next();
      }
    });
  });
}

module.exports = { sendMail, loadSmtp };
