---
name: post-quantum
description: >-
  Check how ready a business's encryption is for the post-quantum era, and prepare the
  upgrades. Inventories where RSA, elliptic-curve and Diffie-Hellman crypto is used (TLS on
  every public name and every origin behind a CDN, SSH key exchange and host keys, app-level
  encryption, code-signing and package-signing keys, certificates, libraries), ranks it by
  what a "harvest now, decrypt later" recorder could read first, and prepares hybrid ML-KEM
  key exchange and ML-DSA signing changes where the software supports them, for the owner's
  approval. Use for "are we ready for quantum computers?", "post-quantum audit",
  "quantum-readiness report", "do we need ML-KEM", "is our TLS / SSH / signing quantum-safe",
  or a news item about post-quantum migration.
compatibility: >-
  A Linux shell. Node 22.20+ or 24+ (built on OpenSSL 3.5+) for the TLS probe; the system ssh
  client for the SSH probe. Probes are read-only: one handshake each, no login, nothing sent
  after the handshake. Only systems the owner owns or is authorised to test.
metadata:
  author: 5dive
  version: "1.0"
  license: company-agnostic
---

# post-quantum

Nobody can break RSA or elliptic-curve crypto with a quantum computer today. The risk that
is real today is recording: traffic and stored ciphertext captured now can be decrypted
later, once such a machine exists. So the order is: what is recorded today and still
secret in ten years goes first. Signatures and certificates go later: a forger needs the
quantum computer at the moment of the attack, not before.

## Rules

- **Never fearmonger.** Say what is exposed, to whom, and from when. No "quantum
  apocalypse", no dates for when a quantum computer arrives.
- **Never claim compliance.** Government directives (NSA CNSA 2.0 and similar) bind their
  own national security systems, not a private business. Quote one as "the bar a buyer's
  security review may use", never as "compliant" or "certified".
- **Every probe has a control.** A client without ML-KEM fails every PQ handshake, and
  that reads exactly like "the server does not support it". The probe script refuses to
  run on an old OpenSSL and always runs a classic handshake beside the PQ one. Run it once
  against a host you know supports PQ (`cloudflare.com`) and one you know does not before
  you trust a "no".
- **Prepare, never apply.** Every change is a written diff or config for the owner to
  approve, shipped through their normal review. Signing-root changes are the owner's own
  call, always.
- **No invented specifics.** Versions, defaults and support dates come from the software
  on the box or the vendor's own page, checked this run. Say which.

## Procedure

1. **Scope.** List every public name (site, app, API, mail, status page) and every
   server you may probe. For a site behind a CDN, also list the origin address: the CDN can
   speak PQ to visitors and classic to your server, and that hop is easy to miss.
2. **Probe the wire** (read-only, `pqc-probe.mjs` in this folder):
   ```
   node pqc-probe.mjs tls cloudflare.com github.com          # controls: yes, no
   node pqc-probe.mjs tls example.com app.example.com api.example.com@203.0.113.7
   node pqc-probe.mjs ssh github.com                         # control
   node pqc-probe.mjs ssh 203.0.113.7:22
   ```
   `name@ip` reaches one origin behind a CDN with the right SNI (IPv6: `name@[2001:db8::1]:443`).
   Verdicts: `PQ-HYBRID`; `CLASSIC-ONLY` (ML-KEM refused, or `TLS 1.2 max, no PQ possible`);
   `NO-HANDSHAKE` (the server answered but no TLS was agreed); `UNREACHABLE` (no TCP connect or
   a timeout). Certificate trust is a separate field: an origin with a self-signed or CDN-origin
   certificate is still measured, and `cert=untrusted` is a finding of its own only on a name
   visitors reach directly. UNREACHABLE is "not checked from here", never "closed" or "safe":
   say where it could be checked from.
3. **Read the box** (on servers you can log in to, read-only):
   - `openssl version`, `ssh -V`, `nginx -V`, `caddy version`, `haproxy -v`, the distro
     release. Which ones can speak ML-KEM is the upgrade path.
   - `sshd -T | grep -iE 'kexalgorithms|hostkeyalgorithms'` and the host key types in
     `/etc/ssh/*.pub`. An explicit `KexAlgorithms` line that drops the PQ entry is a finding.
   - Web server TLS settings: `ssl_ecdh_curves` / `ssl_conf_command Groups` (nginx),
     `curves` (Caddy), any hard-coded group list.
4. **Read the code** for app-level crypto: `grep -rnE` for `ECDH|X25519|P-256|secp256|
   RSA-OAEP|RSA_|ECDSA|Ed25519|generateKey|deriveBits|pkeyutl|gpg|age |sealed|nacl`. For each
   hit record: what it protects, who stores the ciphertext and for how long, and whether the
   algorithm is a constant or carried in a version field.
5. **Read the signing chain:** release signing, package repository keys (apt/yum GPG),
   update manifests, plugin or app signing, SSH deploy keys, container signing. Note the
   algorithm and where the public half is pinned (that pin is what a migration must
   reach).
6. **Rank** with the table below, then write the report.
7. **Prepare the upgrades** that the installed software already supports (next section).
   For the rest, write the dependency: what version or vendor support unblocks it.

## Ranking

| Priority | What | Why |
|---|---|---|
| 1 | Stored ciphertext under a public-key exchange: end-to-end chat, encrypted files or backups wrapped to RSA/ECDH keys, with the ciphertext kept by a third party or by you | Recorded already. One future private key opens every past message |
| 2 | Classic TLS or SSH key exchange on any hop that carries secrets: an origin behind a CDN, internal APIs, database links, VPNs | A recorder on that link reads it later |
| 3 | Long-lived signing roots: release, update and package keys whose public half is pinned in shipped software | Not readable later, but the slowest to replace: start the plan now |
| 4 | Web certificates (RSA/ECDSA) and SSH host keys | Authentication only; waits on CAs, browsers and OpenSSH |
| - | Symmetric crypto (AES-256, ChaCha20) and hashes (SHA-256+) | Not the problem. AES-128 is the only one to flag, low |

Password-based encryption (restic, scrypt + AES-256) is symmetric: not exposed.

## What to prepare, where supported

- **TLS, hybrid X25519MLKEM768.** On by default in Caddy built with Go 1.24+, Cloudflare's
  edge, Chrome, Firefox and Node built on OpenSSL 3.5. nginx, HAProxy and Apache get it only
  when linked against OpenSSL 3.5+ (Ubuntu 26.04 ships it; Ubuntu 24.04's 3.0 does not).
  Prepared change: the exact group setting for the server in use, keeping X25519 as the
  fallback, or a PQ-capable terminator in front of the old server. Verify with the probe
  after.
- **SSH, hybrid key exchange.** OpenSSH 9.0+ offers `sntrup761x25519-sha512` by default;
  9.9+ adds `mlkem768x25519-sha256`. Usually nothing to change: the finding is a config line
  that removed it, or a client too old to offer it.
- **App-level encryption.** A versioned envelope with a hybrid wrap: classic ECDH and
  ML-KEM-768 both feed the key derivation, so it holds if either holds. Browsers' WebCrypto
  has no ML-KEM yet, so this means an audited library (name it, pin its version) and a
  reader that accepts both the old and the new version during the switch.
- **Signing, ML-DSA.** A hybrid signature (classic + ML-DSA, and accept a file only when
  BOTH verify) needs ML-DSA in every verifier that ships the pinned key: OpenSSL 3.5+, or a
  bundled audited library. Prepare the plan and the verifier change; the new root ceremony
  is the owner's.

## Crypto-agility

For every hit, note whether swapping the algorithm is a config change, a version bump in
a format that already carries a version, or a code change with hard-coded algorithm names.
Name the file and line of each hard-coded one. A format with a version field and an
algorithm field is the cheap migration; everything else goes on the list.

## Weekly check

Fold into the weekly security report (one line each, only if something changed):
- re-run the TLS and SSH probes on the scoped names; a hop that turned classic is a finding;
- installed versions of OpenSSL, OpenSSH, the web server and the distro against what
  unblocks each prepared change;
- new advisories or vendor support for ML-KEM / ML-DSA in what the owner runs (the vendor's
  own release notes, linked).

## Report

Write it to a file and attach it; the chat line is the top finding in plain words.

```
TOP FINDING   <one sentence a non-engineer understands>
ALREADY SAFE  <each hop / system that negotiated PQ, with the probe line>
RANKED        <priority, system, algorithm found, what a recorder could read, the fix,
               prepared / blocked on <what>>
AGILITY       <hard-coded algorithm locations>
NOT CHECKED   <what could not be reached, and from where it could be>
APPROVALS     <each prepared change, waiting on whom>
```
