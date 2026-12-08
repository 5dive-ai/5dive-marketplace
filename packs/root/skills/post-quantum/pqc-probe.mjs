#!/usr/bin/env node
// pqc-probe: read-only check of what a server negotiates today.
//
//   node pqc-probe.mjs tls <host>[:port] [...]    hybrid post-quantum key exchange in TLS?
//                    <name>@<ip>[:port]           reach one origin behind a CDN, with SNI <name>
//   node pqc-probe.mjs ssh <host>[:port] [...]    post-quantum key exchange in SSH?
//
// TLS: one handshake that offers ONLY X25519MLKEM768, one that offers only
// classic X25519. The classic one is the positive control: if it fails too, the
// host is unreachable and the PQ result means nothing. Nothing is sent after the
// handshake. Needs Node built on OpenSSL 3.5 or newer (Node 22.20+, 24+); the
// script checks that first, because an older library fails EVERY PQ handshake
// and that reads exactly like "the server does not support it".
//
// SSH: runs the system ssh client up to key exchange only (BatchMode, no
// key offered, a throwaway known_hosts), reads the negotiated "kex: algorithm"
// line, then asks for each PQ algorithm on its own. No login is attempted.
// The client's own list (ssh -Q kex) is printed: a client without mlkem768
// cannot see a server that offers it.

import tls from 'node:tls'
import { spawnSync } from 'node:child_process'

const PQ_GROUP = 'X25519MLKEM768'
const SSH_PQ = ['mlkem768x25519-sha256', 'sntrup761x25519-sha512@openssh.com', 'sntrup761x25519-sha512']

function hp(arg, port) {
  const i = arg.lastIndexOf(':')
  return i > 0 ? [arg.slice(0, i), Number(arg.slice(i + 1))] : [arg, port]
}

function tlsTry(host, port, group) {
  return new Promise((resolve) => {
    const [name, ip] = host.split('@')
    const s = tls.connect({ host: ip || name, port, servername: name, ecdhCurve: group, minVersion: 'TLSv1.3', timeout: 8000 })
    const done = (r) => { s.destroy(); resolve(r) }
    s.once('secureConnect', () => {
      const c = s.getPeerCertificate()
      done({ ok: true, cert: c && { alg: c.asn1Curve ? `ECDSA ${c.asn1Curve}` : c.bits ? `RSA ${c.bits}` : (c.pubkey ? 'other' : ''), issuer: c.issuer?.O, valid_to: c.valid_to } })
    })
    s.once('timeout', () => done({ ok: false, err: 'timeout' }))
    s.once('error', (e) => done({ ok: false, err: e.code || e.message }))
  })
}

function opensslAtLeast35() {
  const [maj, min] = (process.versions.openssl || '0.0').split('.').map(Number)
  return maj > 3 || (maj === 3 && min >= 5)
}

async function tlsProbe(targets) {
  if (!opensslAtLeast35()) {
    console.log(`REFUSED: this Node uses OpenSSL ${process.versions.openssl}; ${PQ_GROUP} needs 3.5+. Every PQ result would read "no". Use Node 22.20+ or 24+.`)
    process.exit(2)
  }
  console.log(`client: node ${process.version}, OpenSSL ${process.versions.openssl}`)
  for (const t of targets) {
    const [host, port] = hp(t, 443)
    const classic = await tlsTry(host, port, 'X25519')
    const pq = await tlsTry(host, port, PQ_GROUP)
    let verdict
    if (!classic.ok && !pq.ok) verdict = `UNREACHABLE (${classic.err}): no result`
    else if (pq.ok) verdict = 'PQ-HYBRID: X25519MLKEM768 accepted'
    else verdict = `CLASSIC-ONLY: X25519MLKEM768 refused (${pq.err})`
    const cert = classic.cert || pq.cert
    console.log(`${host}:${port}  ${verdict}${cert ? `  | cert: ${cert.alg || 'see openssl'} issuer=${cert.issuer || '?'} until ${cert.valid_to}` : ''}`)
  }
}

function sshKex(host, port, kex) {
  const args = ['-vv', '-p', String(port), '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8',
    '-o', 'StrictHostKeyChecking=no', '-o', 'UserKnownHostsFile=/dev/null', '-o', 'PreferredAuthentications=none',
    '-o', 'IdentitiesOnly=yes', '-o', 'IdentityFile=/dev/null']
  if (kex) args.push('-o', `KexAlgorithms=${kex}`)
  args.push(`probe@${host}`, 'true')
  const r = spawnSync('ssh', args, { encoding: 'utf8', timeout: 20000 })
  const out = `${r.stdout || ''}${r.stderr || ''}`
  const m = out.match(/kex: algorithm: (\S+)/)
  const hk = out.match(/kex: host key algorithm: (\S+)/)
  const ver = out.match(/remote software version (\S+)/)
  return { kex: m?.[1], hostkey: hk?.[1], server: ver?.[1], noMatch: /no matching key exchange method/.test(out), raw: out }
}

function sshProbe(targets) {
  const q = spawnSync('ssh', ['-Q', 'kex'], { encoding: 'utf8' })
  const clientKex = (q.stdout || '').split('\n').filter(Boolean)
  const clientPq = SSH_PQ.filter((k) => clientKex.includes(k))
  const v = spawnSync('ssh', ['-V'], { encoding: 'utf8' })
  console.log(`client: ${(v.stderr || v.stdout).trim()}; PQ kex this client can offer: ${clientPq.join(', ') || 'NONE (results below cannot show PQ)'}`)
  for (const t of targets) {
    const [host, port] = hp(t, 22)
    const def = sshKex(host, port)
    if (!def.kex) { console.log(`${host}:${port}  UNREACHABLE or no kex line: no result`); continue }
    const per = clientPq.map((k) => `${k}=${sshKex(host, port, k).kex ? 'yes' : 'no'}`).join(' ')
    const pqDefault = SSH_PQ.includes(def.kex)
    console.log(`${host}:${port}  ${pqDefault ? 'PQ-HYBRID' : 'CLASSIC'} negotiated ${def.kex}; host key ${def.hostkey}; server ${def.server || '?'}; offers: ${per}`)
  }
}

const [mode, ...targets] = process.argv.slice(2)
if (!['tls', 'ssh'].includes(mode) || targets.length === 0) {
  console.log('usage: node pqc-probe.mjs tls|ssh <host>[:port] [...]')
  process.exit(64)
}
if (mode === 'tls') await tlsProbe(targets)
else sshProbe(targets)
