#!/usr/bin/env node
// pqc-probe: read-only check of what a server negotiates today.
//
//   node pqc-probe.mjs tls <host>[:port] [...]    hybrid post-quantum key exchange in TLS?
//                    <name>@<ip>[:port]           reach one origin behind a CDN, with SNI <name>
//   node pqc-probe.mjs ssh <host>[:port] [...]    post-quantum key exchange in SSH?
//
// TLS: one handshake that offers ONLY X25519MLKEM768; if refused, one that
// offers only classic groups (the positive control); if TLS 1.3 itself is
// refused, one TLS 1.2 try (a 1.2-only server is a classic finding, not a
// dead host). Only a failed TCP connect or a timeout reads UNREACHABLE.
// Certificates are not verified (trust is printed as its own field): the key
// exchange is the measurement and nothing is sent after the handshake. Needs Node built on OpenSSL 3.5 or newer (Node 22.20+, 24+); the
// script checks that first, because an older library fails EVERY PQ handshake
// and that reads exactly like "the server does not support it".
//
// SSH: runs the system ssh client up to key exchange only (BatchMode, no
// key offered, a throwaway known_hosts), reads the negotiated "kex: algorithm"
// line, then asks for each PQ algorithm on its own. No login is attempted.
// The client's own list (ssh -Q kex) is printed: a client without mlkem768
// cannot see a server that offers it.

import tls from 'node:tls'
import net from 'node:net'
import { spawnSync } from 'node:child_process'

const PQ_GROUP = 'X25519MLKEM768'
const SSH_PQ = ['mlkem768x25519-sha256', 'sntrup761x25519-sha512@openssh.com', 'sntrup761x25519-sha512']

// Target: [name@]addr[:port]. addr may be a host, an IPv4, a bare IPv6
// (2001:db8::1, no port possible) or a bracketed IPv6 ([::1]:443).
function parseTarget(arg, defPort) {
  const at = arg.indexOf('@')
  const name = at >= 0 ? arg.slice(0, at) : null
  const rest = at >= 0 ? arg.slice(at + 1) : arg
  let addr = rest
  let port = defPort
  const br = rest.match(/^\[([^\]]+)\](?::(\d+))?$/)
  if (br) { addr = br[1]; if (br[2]) port = Number(br[2]) }
  else if ((rest.match(/:/g) || []).length === 1) {
    const i = rest.indexOf(':')
    addr = rest.slice(0, i); port = Number(rest.slice(i + 1))
  }
  const sni = name || (net.isIP(addr) ? undefined : addr)
  const show = `${name ? `${name}@` : ''}${net.isIP(addr) === 6 ? `[${addr}]` : addr}:${port}`
  return { addr, port, sni, show }
}

// One handshake. Certificate trust is NOT a gate: the key exchange is the
// measurement and nothing is sent after it, so an origin with a self-signed
// or Cloudflare Origin CA cert is still measured; trust is reported apart.
function tlsTry(t, { groups, minVersion = 'TLSv1.3', maxVersion }) {
  return new Promise((resolve) => {
    let tcp = false
    const opts = { host: t.addr, port: t.port, minVersion, rejectUnauthorized: false, timeout: 8000 }
    if (t.sni) opts.servername = t.sni
    if (groups) opts.ecdhCurve = groups
    if (maxVersion) opts.maxVersion = maxVersion
    const s = tls.connect(opts)
    s.once('connect', () => { tcp = true })
    const done = (r) => { s.destroy(); resolve({ tcp, ...r }) }
    s.once('secureConnect', () => {
      const c = s.getPeerCertificate()
      done({
        ok: true,
        proto: s.getProtocol(),
        trusted: s.authorized,
        trustErr: s.authorizationError ? String(s.authorizationError) : '',
        cert: c && { alg: c.asn1Curve ? `ECDSA ${c.asn1Curve}` : c.bits ? `RSA ${c.bits}` : (c.pubkey ? 'other' : ''), issuer: c.issuer?.O || c.issuer?.CN, valid_to: c.valid_to },
      })
    })
    s.once('timeout', () => done({ ok: false, err: 'timeout' }))
    s.once('error', (e) => done({ ok: false, err: e.code || e.message }))
  })
}

function opensslAtLeast35() {
  const [maj, min] = (process.versions.openssl || '0.0').split('.').map(Number)
  return maj > 3 || (maj === 3 && min >= 5)
}

const CLASSIC_GROUPS = 'X25519:P-256:P-384'

async function tlsProbe(targets) {
  if (!opensslAtLeast35()) {
    console.log(`REFUSED: this Node uses OpenSSL ${process.versions.openssl}; ${PQ_GROUP} needs 3.5+. Every PQ result would read "no". Use Node 22.20+ or 24+.`)
    process.exit(2)
  }
  console.log(`client: node ${process.version}, OpenSSL ${process.versions.openssl}`)
  for (const arg of targets) {
    const t = parseTarget(arg, 443)
    const pq = await tlsTry(t, { groups: PQ_GROUP })
    let classic = pq.ok ? null : await tlsTry(t, { groups: CLASSIC_GROUPS })
    let verdict
    if (pq.ok) verdict = 'PQ-HYBRID: X25519MLKEM768 accepted'
    else if (classic.ok) verdict = `CLASSIC-ONLY: X25519MLKEM768 refused (${pq.err})`
    else if (!classic.tcp || classic.err === 'timeout') verdict = `UNREACHABLE (${classic.err}): no result`
    else {
      // TCP connected, TLS 1.3 refused: a TLS 1.2-only server cannot do PQ at all.
      const old = await tlsTry(t, { minVersion: 'TLSv1.2', maxVersion: 'TLSv1.2' })
      if (old.ok) { classic = old; verdict = 'CLASSIC-ONLY: TLS 1.2 max, no PQ possible' }
      else verdict = `NO-HANDSHAKE (TLS 1.3: ${classic.err}; TLS 1.2: ${old.err}): server answered, no TLS agreed, no result`
    }
    const ok = pq.ok ? pq : classic.ok ? classic : null
    const cert = ok?.cert
    const trust = ok ? (ok.trusted ? 'cert=trusted' : `cert=untrusted (${ok.trustErr || 'unknown'})`) : ''
    console.log(`${t.show}  ${verdict}${ok ? `  | ${ok.proto} ${trust} | cert: ${cert?.alg || 'see openssl'} issuer=${cert?.issuer || '?'} until ${cert?.valid_to}` : ''}`)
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
  for (const arg of targets) {
    const { addr: host, port } = parseTarget(arg, 22)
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
