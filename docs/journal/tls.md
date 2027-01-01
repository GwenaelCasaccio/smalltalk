# TLS everywhere (epic #587)

One TLS engine (`rustls`, unbuffered sans-I/O API) in the VM core for every target: hosts, the
bare-metal OS, the browser build and the deterministic harness. Rules are in
[`AGENTS.md`](../../AGENTS.md); index: [README.md](README.md).

## Step 0 (#588): inventory and decisions (2026-12-30)

### Decisions
The open questions of the epic were answered with the defaults below; **the user agreed with these
choices** (2026-12-30), so they are decisions, not provisional defaults.

- **Option A3**: `rustls` everywhere, with `ring` on hosts and **our own small `CryptoProvider`**
  (`src/tls/rustcrypto.rs`, about 560 lines) over RustCrypto crates elsewhere, rather than the alpha
  `rustls-rustcrypto` glue. It is also selectable on hosts (`ST_TLS_PROVIDER=rust`) and differential
  tests run it against `ring` (`src/tls/tests.rs`). Option B (TLS in Smalltalk) is not needed: A works
  on all three targets.
- **Crate generation.** The RustCrypto crates of the previous generation (`p256` 0.13, `rsa` 0.9) are
  flagged by `cargo deny` (RUSTSEC-2026-0387 crypto-bigint 0.5, RUSTSEC-2023-0071 Marvin). We use the
  new generation: `sha2` 0.11, `hmac` 0.13, `aead` 0.6, `aes-gcm` 0.11, `chacha20poly1305` 0.11,
  `x25519-dalek` 3, `p256`/`p384` 0.14, `ed25519-dalek` 3, `signature` 3, `rsa` 0.10 (verification
  only, 2048 to 8192 bits). `deny.toml` allows `Unicode-3.0` (`unicode-ident`, a build-time
  dependency of `curve25519-dalek-derive`).
- **Provider per target.** Hosts: `ring` by default for the host's threaded sockets (`NET_*` `tls`
  options), ours with `ST_TLS_PROVIDER=rust`. The session ops (step 2) use ours by default because
  their randomness comes from the `Fs` (deterministic in the harness; `ring` draws from the system);
  `provider=ring` selects `ring` on hosts. `MemNet` always uses ours. wasm32 and bare metal: ours
  (`ring` builds for `wasm32-wasip1` with clang and is smaller, see below: revisit in step 7).
- **Bare metal** uses the software back ends through cfgs in `.cargo/config.toml` and
  `os/kernel/.cargo/config.toml` (`aes_backend`, `polyval_backend`, `poly1305_backend`,
  `chacha20_backend`, `sha2_backend` = `"soft"`, `curve25519_dalek_backend="serial"`): the kernel is
  soft-float, and without them the crates' SSE code triggers the target-ABI future-incompatibility
  warning.
- **Engine placement.** `src/tls.rs` (`TlsSession`: client or server, `feed`/`take_outgoing`/
  `write`/`read`/`close`/`transport_eof`, bounded buffers), `src/tls/cert.rs` (deterministic
  self-signed certificates without `rcgen`), `src/tls/rustcrypto.rs`. The host's network threads
  (`net_real.rs`) drive a `TlsSession`; `MemNet` drives two; the VM's session ops drive one per
  Smalltalk stream. rustls is `no_std` everywhere; `native` adds `std`, `ring` and `tls12`.
- **Randomness and time.** Each session has its own DRBG (SHA-256 counter mode) seeded at creation
  (`CRYPTO random 32` of the `Fs` for the session ops, the system on host threads, a counter in
  `MemNet`), installed for the duration of each rustls call. The time is fixed at creation (`TIME` of
  the `Fs`; `MemFs` gives the virtual wall clock).
- **Versions and suites.** TLS 1.3 only for our protocols and in our provider (AES-128-GCM,
  AES-256-GCM, ChaCha20-Poly1305; ChaCha first on bare metal and wasm32 where AES is software; X25519
  then P-256; ECDSA P-256 or Ed25519 server keys; verification of ECDSA P-256/P-384, Ed25519,
  RSA PKCS#1 and PSS). TLS 1.2 stays on the host client with `ring` (`tls12`, ECDHE + AEAD only) for
  public servers; TLS 1.2 in our provider is left to step 4 if a target needs it (cheap: the same
  primitives plus the TLS 1.2 PRF).
- **Trust model (step 3).** CA chain + host name through webpki, certificate pin, SPKI pin, known
  hosts (TOFU); no silent "accept anything". **No bundled `webpki-roots` by default**: on hosts the
  system store (through `Platform`), elsewhere a file on disk (bare metal) or a bundle given by the
  page; a bundled set can be an optional package later.
- **Certificate generation outside hosts**: `src/tls/cert.rs` (ECDSA P-256, deterministic from a
  seed, about 180 lines); `rcgen` stays on hosts for `TLS_CERT` on `RealFs`.
- **Authority.** The session ops are pure computation over bytes the caller already holds, like
  `CRYPTO`: they go through `Fs primSys:` (so a process port and `Fs capability` see them) but are not
  a new authority kind for now. A server session reads its key file through the `Fs`, i.e. with the
  caller's file authority. Step 3 turns keys into handles (`TlsIdentity`) and step 5 can make
  identity use an authority kind: nothing in the op numbering or the options forecloses it.
- **ALPN names (step 4)**: `st-captp/1` (nodes), `st-chat/1`, `st-odb/1`, `st-rpc/1`.
- **Host threaded path** kept: the `tls`, `pin=`, `cert=`/`key=` options and `fingerprint` behave
  as before (same messages), now on the shared engine.

### Measurements (host x86_64, release, load average about 12, best of 3)
Handshake = client + server in one thread, configuration included, certificate generation excluded.
"Bulk" = encrypt + decrypt of 16 KiB records.

| | ring | ours (hardware back ends) | ours (software back ends, as bare metal) |
|---|---|---|---|
| handshake X25519 + ECDSA P-256 | 478 µs | 1673 µs | 1471 µs |
| handshake P-256 ECDHE | 510 µs | 2640 µs | 2132 µs |
| AES-128-GCM | 280 MB/s | 193 MB/s | 41 MB/s |
| AES-256-GCM | 270 MB/s | 216 MB/s | 34 MB/s |
| ChaCha20-Poly1305 | 196 MB/s | 152 MB/s | 108 MB/s |

(The software and hardware runs of our provider are separate runs on a loaded machine; the
handshake difference between them is noise: it is dominated by elliptic-curve arithmetic, which has
no hardware back end.) Hence ChaCha20 first where AES is software.

Size of a `wasm32-wasip1` cdylib (LTO) that makes the whole engine reachable: `rustls-rustcrypto`
0.0.2-alpha 892,506 B (gzip 256,287), **ours 652,337 B (gzip 206,799)**, `ring` 381,445 B (gzip
125,272). Baseline before the epic: `st` text 31,810,995 B, bare-metal kernel text 28,164,050 B,
`vm_web.wasm` 24,539,392 B (measured on the epic's starting commit); after step 2: see below.

Not measured: the bare-metal handshake under QEMU (the host software back ends stand in for it),
Ed25519 handshakes.

## Step 1 (#589): one sans-I/O engine in the VM core (2026-12-30)
- `src/tls.rs`: `TlsSession` over rustls' unbuffered connections. The incoming buffer is always given
  whole to `process_tls_records` (rustls keeps positions into it between calls), and drained of what
  it discarded. Bounds: `feed` takes at most `INCOMING_LIMIT` (4 records) of pending ciphertext and
  nothing while `READ_LIMIT` (1 MiB) of plaintext waits to be read; `write` holds at most
  `OUTGOING_LIMIT` (1 MiB). Errors flush the alert, then every later call fails with the same
  message. A transport end without `close_notify` is a truncation error.
- `src/tls/rustcrypto.rs`: our provider (see step 0); X25519 rejects the all-zero shared secret, P-256
  accepts only uncompressed points, Ed25519 verification is strict, RSA keys are bounded.
- `src/tls/cert.rs`: DER writer for self-signed certificates (names as DNS or IP alternative names,
  UTCTime before 2050 then GeneralizedTime).
- `net_real.rs` drives a `TlsSession` in its socket threads (the `PinVerifier` moved to `tls.rs`).
- Builds: host, `wasm32-unknown-unknown --no-default-features` (no `getrandom`, no `wasm-bindgen`),
  `x86_64-unknown-none --no-default-features`.
- Tests (`src/tls/tests.rs`, 15): every provider pair handshakes and exchanges data; every suite and
  group of our provider against `ring`; determinism for a seed; one-byte feeds and multi-megabyte
  transfers with back pressure; write before the handshake; clean close and truncation; wrong pin
  (alert on both sides); corrupted, truncated and oversized records; bounded `feed`; bad keys and
  certificates; certificate dates; RFC 7748 X25519 vectors; RFC 5869 HKDF and hash vectors; record
  protection identical to `ring`'s for every suite; signatures verified across providers (and RFC
  8032 Ed25519 test 1). A full RFC 8448 trace is not replayable: our provider has no RSA signing.

## Step 2 (#590): session ops, `TlsStream`, the real engine in `MemNet` (2026-12-30)
- **Sys ops 97–104** (`TLS_NEW FEED PULL WRITE READ STATE INFO CLOSE`, `src/fs.rs`), handled by the
  VM for every `Fs` (`src/vm/tlsops.rs`): a table of at most 1024 sessions per VM, numbered from a
  random start, forgotten by an image load. Inputs billed at the `CRYPTO` rate (also in replay).
  Unknown session `-ENOENT`, bad arguments `-EINVAL` with a message, sizes clamped to 1 MiB.
- **Smalltalk** (`st/kernel/88-tls.st`, package Réseau): `TlsConfig` (client name + optional pin, or
  server certificate and key files; `provider:`), `TlsStream on:config:` with the protocol of
  `Socket` over any stream with `send:`, `receiveAvailable`, `ended`, `atEnd`, `waitUntil:[timeoutMs:]`
  and `close`; `TlsError` (a `NetError`); `BytePipe pair` (an in-image byte stream).
- **`MemNet`** runs the real engine: each simulated TLS connection is a client and a server session
  pumped synchronously, with seeds from a counter of its own (it does not move `CRYPTO random`) and
  `MemFs`'s wall clock. A server without `cert=` presents a deterministic certificate of its address
  (`MemNet::identity_of`); with `cert=`/`key=`, `MemFs` reads its own files. `TLS_CERT` on `MemFs`
  writes a real certificate, deterministic from the directory and the names (valid 1975 to 4096). A
  failed handshake is never queued for `accept`. `NET_INFO` gains `tls-version`, `tls-suite`,
  `tls-provider`.
- **Fingerprints changed once**: the `MemFs` fingerprints were hashes of fake strings, they are now
  hashes of real certificates. No expected output printed one (the programs compare them), so
  `tests/stl/81-net`, `82-chat-*`, `83-chat-*` and `89-node` pass unchanged: nothing was blessed.
- `tests/stl/99-recipetool.txt` blessed: one more kernel unit (`88-tls`) in the `bureau` (282 after
  the window manager) and `serveur` (109) recipes. Inventory ceiling `serviceMethods` +4 (859 after
  the window manager): the file system is named by
  three class methods of `TlsStream` (`sys:a:b:`, `fetch`, `absolute:`) and the clock by
  `BytePipe>>waitUntil:timeoutMs:`.
- **Sizes** (release, against `origin/master` ce7816a9 built the same way): `st` text 31,862,927 →
  32,580,275 B (+717 KB, +2.3 %); `vm_web.wasm` (`wasm32-wasip1`) 24,562,181 → 25,930,737 B
  (+1.37 MB, +5.6 %); bare-metal kernel `st-os` text 28,242,338 → 29,438,306 B (+1.20 MB, +4.2 %).
- The real desktop tests `chat_from_a_desktop_shell` and `ctrl_click_on_a_channel_reference_in_the_chat`
  (`tests/tui.rs`) pinned the old fake fingerprint (`sha256("memfs-cert-file:/srv/cert.pem")`), so the
  chat client refused the server ("unexpected fingerprint") and never got its channels. They now pin
  `MemFs::certificate_fingerprint(dir, hosts)`, the fingerprint of the certificate `TLS_CERT` writes
  (one function makes it for both). All of `tests/tui.rs` passes (69 tests).
- Fuzzing found that flushing the alert of a failed session with more than one call re-deframes the
  faulty input and queues a second fatal alert (a rustls debug assertion): one call now, and the
  regression test `an_undeframable_record_fails_once_with_one_alert`.
- Fuzz: cargo-fuzz target `tls` (`fuzz/fuzz_targets/tls.rs`): a client or a server fed hostile
  records in pieces of varying sizes, and the PEM loaders.
- Tests: `tests/sunit/tls.st` (TlsStream over a pipe, simulated TCP and Unix sockets; sizes 1 B to
  1.1 MB in both directions; clean close; truncation; wrong pin; corrupted handshake and record;
  plain peer; bad configurations; the ops with bad arguments; billing linear in the size),
  `fs::tests::memfs_network_and_crypto` (real handshake, data, close, certificates from files).
  The billing test fails without `Vm::bill` in the ops (checked). The suite passes under
  `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` and `ST_GC_STEP=200 ST_GC_YOUNG=65536`; `tests/chat.rs`
  (two `st` processes over real TLS) passes with both providers; a 150 s `tls` fuzz campaign after
  the fix found nothing more (15,137 runs: each run builds a session, and a server one a certificate).
- Not done here: TLS through `NET_*` on bare metal (step 6) and in the browser (step 7) — the session
  ops are there, untested under QEMU and in the page.
- After the rebase on the file manager steps 4-5, `tests/tui.rs`
  `workspace_defines_a_class_and_a_method` failed: it typed `Ctrl-P` and the next `Enter` together.
  The `Enter` is held while the evaluation runs (about 2.4 G instructions), then replaces the
  selected result about 1 ms (100 k instructions) after it is drawn; the harness samples the screen
  every 2 M instructions, so seeing the `… Zork` frame depended on the rhythm. When it was missed,
  the desktop went idle with no timer, the virtual clock jumped to the far "keep input open" key, and
  the end of input quit the desktop. The test now sends each `Enter` with the next evaluation (same
  checks); it passes under six timing perturbations that made the old one fail or pass.

## Steps 3 and 4 (#591, #592): identities, trust, SNI, ALPN, client certificates (2026-12-31)
Done together: they touch the same code (the session's configuration) and their tests are the
same scenarios.

- **Engine** (`src/tls/trust.rs`, `src/tls.rs`):
  - `Identity`: a certificate chain and its private key; the key must be usable by a provider and
    match the certificate (our provider's signing keys now give their public key, so rustls'
    `keys_match` checks it instead of answering "unknown").
  - `Trust`: anchors (a `RootCertStore`: webpki chain, host name, time of the session), certificate
    pins, SPKI pins (SHA-256 of the `SubjectPublicKeyInfo`, hexadecimal: they survive a renewal with
    the same key), first use. Anchors and pins together must both hold. A client without a trust
    is refused at creation: there is no silent "accept anything" (first use is explicit and
    reports the certificate).
  - Server: `ServerOptions` (identities by name for SNI, a default; ALPN; `ClientAuth` none,
    optional or required with a `Trust` for clients; policy) made once into a `ServerIdentity`, a
    rustls configuration per session (with the session's time and an observation slot).
  - Client: `ClientOptions` (name, trust, ALPN, client identity, policy, `no_sni`). An address is
    never sent as SNI (rustls).
  - `Policy::Strict` (TLS 1.3) and `Compatible` (also TLS 1.2 with `ring`; our provider is TLS 1.3
    only, so it stays strict: no target needed TLS 1.2 in ours). The host sockets keep
    `Compatible` as before.
  - **Reasons**: every failure has a word (`trust::REASONS`, `TLS_INFO reason`): `badCertificate
    unknownCa expired notYetValid hostMismatch wrongUsage pinMismatch noCertificate
    unknownServerName handshakeFailure protocolVersion noApplicationProtocol badRecord truncated
    peerAlert protocolError`. The verifiers record the peer's certificate even when they refuse it
    (`fingerprint`, `spki`: the known-hosts "key changed" message needs the new key).
  - **Info**: `spki`, `peer-fingerprint`, `peer-spki`, `peer-chain` (PEM), `alpn`, `server-name`,
    `reason`, besides step 2's keys.
  - `cert::issue`: a small certificate authority (basic constraints, key usage, extended key usage
    server/client/both/any, alternative names, ECDSA P-256 signed by the issuer's key, checked to
    match its certificate); `cert::spki_of`, `subject_of`, `issuer_of` read certificates with
    every length checked. `self_signed` is unchanged (the `MemFs` fingerprints did not move).
- **Fix found by the ALPN test**: a server failing after it had made its ServerHello sent only
  the ServerHello, never the alert (rustls queues both; we took one record). The session now takes
  every queued record after an error, and stops as soon as the queue is empty
  (`CommonState::wants_write`): a call with an empty queue would deframe the faulty input again
  (the double alert of step 2), and a call with an emptied input panics inside rustls (tried).
- **Sys ops** 105 `TLS_IDENTITY` (`load`, `generate` with `ca`, `usage=`, `issuer=`, `from=`,
  `to=`, `days=`, `save` with the key file in mode 0600, `info fingerprint|spki|chain`, `drop`) and
  106 `TLS_ANCHORS` (`add` a PEM bundle, at most 8 MiB, `info count`, `drop`); `TLS_NEW` options
  for every mode (`fs::TLS_NEW`). Sessions, identities and anchor sets share the numbers (random
  start); an image load forgets them all. At most 1024 identities and 64 anchor sets per VM. A
  generated identity's chain carries its issuers but not the root.
- **Smalltalk** (`88-tls.st`): `TlsIdentity` (number, fingerprint, files; `handle` reloads from
  the files when the VM no longer holds the same fingerprint, so an image restart is transparent;
  generated and never saved: `#identityLost`; not `dbStorable`, refused by Wire),
  `TlsAnchorSet` (a value: its PEM; `system` reads the first file of `Platform current
  tlsAnchorPaths`), `TlsKnownHosts` (file of `host:port pin` lines; `onNew:` default yes,
  `onChanged:` default no; a changed key is always refused as `#keyChanged`, the callback only
  decides whether the next connection accepts it), `TlsTrust`, `TlsConfig` (`client:trust:`,
  `server:`, `identity:forName:`, `alpn:`, `requireClientCertificate:`,
  `acceptClientCertificate:`, `policy:`, `withoutSni`; `client:pin:` kept), `TlsServer` (one
  listener, handlers by ALPN), `TlsError reason`. A client whose host is not known yet holds its
  writes until the host is accepted (`send:` waits for the handshake and the check).
- Inventory ceiling `serviceMethods` 886 → 887 (`TlsAnchorSet class >> system` names `Platform`).
- Tests: `src/tls/tests.rs` (+9: PKI chains; the trust matrix good / expired / not yet valid /
  wrong host / client-only usage / self-signed / other CA with both providers and the exact
  reason on the client and `peerAlert` on the server; certificate and SPKI pins with a renewal;
  SNI by name, address, without SNI, unknown name; ALPN match, no overlap on both sides, absent on
  either side; client certificates required, optional, absent, expired, unknown CA, by key, first
  use; policies and reason mapping; anchor bundles, mismatched keys, truncated certificates);
  `tests/sunit/tlstrust.st` (18: the same matrix through `TlsStream`, known hosts first use /
  same key / changed key refused and accepted / new host refused with nothing sent, identities
  reloaded from files and lost when unsaved, bad PEM files, anchor sets, SNI, ALPN, client
  certificates, policy and configuration errors, `TlsServer` dispatching two protocols on one
  simulated TCP listener). `tests/sunit/tls.st` updated: a raw `client` session now names its
  trust (`first-use`).

## Step 5 (#593): authority (2026-12-31)
- **Decision**: no new authority kind. The TLS ops stay computation over what the caller holds,
  and they reach the VM through `Fs primSys:` like every system call, so a process port (or a
  test double under `Fs useCapability:during:`) sees each of them (op and options) and can refuse
  (`-1`: `TlsError #refused`) or simulate them.
- **The VM's numbers are capabilities**: sessions, identities and anchor sets are now numbered by
  a keyed hash (48 bits above 2^32, the key drawn once per VM from the `Fs`), not by a counter: a
  light vat that was given no identity cannot name the host's by guessing a nearby number (all
  three share one VM table).
- **Light vats** (`FileAccess`, `85-files.st`): ops 97-106 are allowed, except that every
  `cert=`/`key=` of `TLS_NEW` and `TLS_IDENTITY load` must be under a root (readable), and those of
  `TLS_IDENTITY save` under a writable root. Before this step a light vat could not use TLS at all
  (unknown ops were refused). A refusal is `TlsError #refused` with the text `tls: refused`: no
  path leaks into the vat. Opening the socket still needs `allowNetwork:`.
- **Attenuation**: `TlsIdentity restrictedTo: #client|#server [alpn: list]` gives a
  `TlsIdentityFacet`, usable only for that role and only in sessions whose ALPN list is within the
  given protocols; it answers the fingerprint, SPKI pin and chain but neither the identity nor its
  number. `TlsConfig` asks every identity `handleFor:alpn:`.
- Anchor sets stay values (their PEM): a vat gets the anchors it is given; reading the system's
  file needs read access to it.
- Not done: a sealed container is not tested specifically (its file access is its own `Fs`, the
  ops are not in the primitive tables of `vmw-sealed-denied?`).
- Tests: `tests/sunit/tlsauthority.st` (7: a vat wraps a stream it was given; loads keys under its
  roots only, by both option forms, cannot save a key outside them, may generate one; serves with
  a given identity; numbers near a valid one name nothing; facets refuse the wrong role and wider
  ALPN lists; a port refuses the TLS ops; a port records the handshake's ops and options).

## Steps 6 and 7 (#594, #595): TLS on bare metal and in the web page (2026-12-31)
- **One mechanism for both**: a network without TLS of its own refuses `tls` in `NET_CONNECT` and
  `NET_LISTEN` with `EOPNOTSUPP` (95, new in `src/fs.rs`), and `Socket class>>connectAddress:options:`
  / `ServerSocket class>>listenAddress:options:` then answer a `TlsStream` / `TlsServer` over a
  clear connection, with the same options (`pin=`, `cert=`, `key=`). Every caller of
  `Socket tlsTo:…` and `ServerSocket tlsOn:…` (chat, nodes, tools) works unchanged. `TlsServer`
  gained the `ServerSocket` protocol it lacked (`acceptNow`, `hasPending`, `port`, `localAddress`,
  `isClosed`, `fingerprint`), `TlsStream` `isConnecting` and `localAddress`.
- **Bare metal** (`os/kernel/src/net.rs`): the only kernel change is the refusal; the session runs
  in the VM with our RustCrypto provider (no `ring` there), randomness from `RDRAND`/`RDSEED`
  through `CRYPTO random`. `BareMetalPlatform>>tlsAnchorPaths` is `/etc/st/tls/anchors.pem` (none
  shipped: the decision of step 0). The network stack is not touched (it moves to Smalltalk on
  another branch: TLS only needs a byte stream).
- **Web page** (`web/src/net.rs`, `web/www/net.js`, `wasm/relay.mjs`): `tls` is refused the same
  way, so the relay carries ciphertext only. The relay's own TLS (`&tls=1`, where it saw the
  plaintext) is reachable only by the deprecated socket option `relay-tls`.
- Tests:
  - `tests/sunit/tlsauthority.st`, `TlsFallbackTest` (3): a process port double answering
    `EOPNOTSUPP` like these networks; the legacy calls give a `TlsServer` and `TlsStream`s, the
    same fingerprint and pin, and no plaintext crosses the clear connection; a wrong pin is
    refused ("fingerprint mismatch", as before); without a pin the fingerprint is answered.
  - `tests/os/net/tls-client.st` (QEMU, `tests/os/run.sh net/`): the machine connects over the
    e1000 card to a Python `ssl` TLS 1.3 server of the host presenting `tests/tls/server-chain.pem`
    (OpenSSL's TLS), pinned by SPKI; it answers in capitals; a wrong pin is refused. Passed
    locally (`TLSv1.3`, 56.9 s with the JIT compiling, virtual clock).
  - `node wasm/net-smoke.mjs` (unchanged): the page's chat client reaches a real `st
    --chat-server` through the relay, now with TLS in the page (pinned, message posted and read
    by a native client, wrong pin refused): passed locally.
- **Fix found by the smoke test**: a `TlsStream` over a transport still connecting (the relay's
  socket until the relay answers) lost its ClientHello (the socket refused the send, the records
  were already taken from the session). `flush` now leaves the records in the session while the
  transport `isConnecting`. Regression test `testATransportStillConnecting` (`TlsSlowPipe`),
  which fails without the fix.
- Measurements: `vm_web.wasm` 27,050,234 bytes (no new code in the page; the engine came in step
  2). Bare-metal handshake not measured separately (the script's 56.9 s are mostly JIT
  compilation at its first boot without a native cache).
- Not verified: `os/build.sh`'s native code cache step (`st-os-mkimage --native`) stopped with a
  trap 9 while the boot objects were not remade (the image recompiled changed kernel files); the
  QEMU tests ran without the shipped cache. The `wire`/`node` pairs of `tests/os/run.sh net/`
  timed out locally while other sessions ran QEMU on the same ports; they do not use TLS.

## Step 8 (#596): the users (2026-12-31)
- **Nodes**: `Node>>listenOn:host:config:` and `connect:config:[timeoutMs:]` run CapTP over a
  `TlsStream` with ALPN `st-captp/1`; with `requireClientCertificate:` both ends are
  authenticated, `NodePeer>>peerSpki` names the other end's key, a TLS refusal counts in
  `NodeServer>>refusedCount`. The old `options:` forms stay.
- **Database web server**: `DbWebServer>>listenOn:host:config:` serves HTTPS (`http/1.1`); a
  failed handshake (no or untrusted client certificate) is closed before any request is read.
- **RPC**: `RpcStreamTransport on: aTlsStream` already worked (any byte stream); tested.
- **Chat**: unchanged; it keeps the socket options and its `KnownServers` pins, which now also
  work on bare metal and in the page through the fallback of step 6. Moving it to
  `TlsKnownHosts` and identities is left (the TUI tests pin its current flow).
- `TlsKnownHosts` file parsing moved to `TlsKnownHosts class>>parse:` / `textOf:` (strict pins:
  64 lowercase hex digits), for the fuzzer.
- Tests: `tests/sunit/tlsusers.st` (5): nodes over mutual TLS (peer keys both ways, ALPN, TLS
  1.3), a node without a client certificate refused, a node presenting an unknown key refused,
  HTTPS for a certified client only, RPC frames over TLS. Programs 81-net, 82-chat, 83-chat,
  89-node, 66-db-web unchanged and passing.
- `inventory.st`: service methods 887 -> 888 (`Node>>connect:config:timeoutMs:` opens its socket).

## Step 9 (#597): fuzzing (2026-12-31)
- cargo-fuzz target `tls_pki`: anchor bundles, identities in PEM, pins, the DER walkers of
  `src/tls/cert.rs`, `cert::issue` with a hostile issuer certificate. `tls` and `tls_pki` join
  the weekly matrix (`fuzz.yml`); `tls` was missing from it.
- Our fuzzer's target `knownhosts` (`tests/fuzz.rs`, weekly matrix): `TlsKnownHosts parse:`
  never raises, keeps only real pins, and what it keeps reads back the same.
- Not run locally: the cargo-fuzz campaigns (nightly); the targets build (`cargo check`).

## Step 10 (#598): interoperability with OpenSSL (2026-12-31)
- `tests/tls/make-pki.sh` (OpenSSL 3.4+) made the checked-in test PKI in `tests/tls/`: root,
  intermediate, server (chain), second server name, client, expired, not yet valid, wrong host,
  client-only usage, self-signed, another root; ECDSA P-256.
- `tests/tls/interop.sh [st]` with `tests/tls/interop.st`: 14 cases per provider (ring, ours):
  our client against `openssl s_server` (TLS 1.3 chain, mutual TLS, ALPN, TLS 1.2 by the
  `compatible` policy with ring and refused by ours, strict refuses 1.2, expired, not yet valid,
  wrong host, self-signed, missing intermediate, client-only certificate, missing client
  certificate) and `openssl s_client` against our server (verified chain and name, mutual TLS).
  All 28 pass locally with OpenSSL 3.5.5. CI: a step of the existing Linux `Tests (autres)` job
  (macOS has LibreSSL: skipped there).
- **Fix found**: a TLS 1.3 client refused for a missing certificate got `#peerAlert`; the
  `certificate_required` alert now maps to `#noCertificate` (also asserted in
  `client_certificates_required_optional_or_absent`).

## Step 11 (#599): documentation (2026-12-31)
- `docs/tls.md` completed (where it runs, users, interoperability, authority), `docs/web.md`,
  `docs/distribution.md`, `docs/odb-serveur.md`, `docs/vats.md`, `docs/fuzz.md`, the AGENTS.md
  repository row.
- Not done: a TLS bench (handshake, 1 MB) in `bench/`; type declarations of the new classes
  beyond what the type baseline accepts (not run: `bench/types.sh`).

## Follow-up: `relay-tls` removed (2026-12-31)
- **What**: the relay mode where `wasm/relay.mjs` made the TLS connection itself (`&tls=1`, socket
  option `relay-tls`, deprecated since step 7) is gone. The relay only opens TCP connections and
  carries ciphertext; a request with `tls=` is refused ("the relay does not make TLS connections:
  TLS runs in the page"). `web/src/net.rs` lost the option, the pin check against the relay's
  fingerprint and the socket's `fingerprint` (a relayed connection answers none: the certificate
  is the `TlsStream`'s); the `vmnet.connect` import lost its `tls` argument (`web/www/net.js`).
  The relay still answers `{"fingerprint": ""}` when connected, the reply every page and the
  reflector test already read.
- **Why**: a relay that sees the plaintext defeats end-to-end TLS, and since step 7 the page runs
  TLS itself with the same trust as a host; nothing in the tree used the option.
- Tests: `node --check wasm/relay.mjs`; a `tls=1` request answered by the refusal (by hand);
  `node wasm/net-smoke.mjs` and `node wasm/display-smoke.mjs` after `./wasm/build-web.sh`
  (`vm_web.wasm` 27,087,813 bytes): passed (smoke run with the chat change below).

## Follow-up: the chat on `TlsKnownHosts` and `TlsServer` (2026-12-31)
- The chat left the socket options: client over `TlsStream` with `TlsTrust knownHosts:` and ALPN
  `st-chat/1`, server `TlsServer` with its `TlsIdentity` (details in
  [discussion.md](discussion.md)). On hosts the chat's TLS now runs on the VM thread (billed as
  `CRYPTO`) instead of the network threads.
- `TlsKnownHosts` gained certificate entries (`host:port cert:<sha256>`, `importCertificatePins:`,
  `certificatePinFor:`, `TlsKnownHosts class >> isKeyPin:` / `certificatePinOf:`): an entry
  imported from an older store of certificate fingerprints pins that certificate (`pin=`) until
  the next verified connection replaces it by the key, without asking `onNew:`. `isPin:` accepts
  both forms, so the `knownhosts` fuzz target's invariant (kept entries are pins and read back
  the same) covers them; a seed was added.
- `MemFs::certificate_spki(dir, hosts)`: the SPKI pin of the harness's certificate, for tests.
- Note: the simulated network (`MemNet`) refuses a socket-TLS client (`Socket tlsTo:`) to a clear
  listener ("server is not tls"), so harness clients of the chat server now use `TlsStream
  connectTo:port:pin:`; on a real network an old socket-TLS client still talks to the new server.
- Tests: chat programs `82-chat*`, `83-chat*` (also under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`
  and `ST_GC_STEP=200 ST_GC_YOUNG=65536`), `tests/chat.rs`, the four chat tests of `tests/tui.rs`,
  suites `tls*` (both variants too), the `knownhosts` fuzz smoke campaign, `node
  wasm/net-smoke.mjs`; ratchets `kernelunits`, `kernelpackages`, `inventory`, `38-typesprims`,
  `99-recipetool`; `bench/types.sh`: no new problem.

## Follow-up: known hosts files bounded (2026-12-31)
- `TlsKnownHosts>>load` read its file whatever its size. It now checks the size first (op 4):
  over `TlsKnownHosts maxBytes` (1 MB, about 10,000 hosts) it raises `TlsError
  #badConfiguration` ("tls: known hosts file too large") without reading; malformed lines stay
  ignored by `parse:` (the fuzz target's invariant). For the chat, such a file makes each
  connection fail with that message (retried), nothing is trusted.
- Tests: `TlsTrustTest>>testKnownHostsFileBounds` (corrupted lines ignored) and
  `testKnownHostsFileTooLarge` (a file one byte over the limit, made by `Fs truncate:to:`,
  refused before it is read; without the check it times out reading and parsing 1 MB, which is
  the cost the bound avoids). `tls*` suites also under both variants, chat programs,
  `99-recipetool`: passed. No fuzz seed: the bound is in `load`, not in `parse:`.

## Follow-up: a TlsStream shared by a reader and a writer process (2026-12-31)
- Cause of `82-chat-client.st` failing (trap 9) under `ST_JIT_THRESHOLD=1` on x86_64 and
  aarch64: the chat client reads in its reader process and posts from the caller's process, both
  on one `TlsStream`. `pump` was not exclusive: a process preempted between `stream
  receiveAvailable` (kept in `pendingIn`) and op 98 let the other process feed the same
  ciphertext, which the session then got twice (`badRecord`). The session failed, the reader saw
  the end of the stream, and bob was disconnected without an error, so a direct message to him
  never arrived. The flush (op 99, then the stream's `send:`) could also reorder records between
  two processes. With the socket TLS of the VM this could not happen: each op was atomic.
- Fix: `TlsStream>>exclusive:`, a reentrant mutual exclusion (a semaphore and its owner process)
  around what moves the session's records: `pump` (feed and flush), the plaintext loop of
  `pull:`, each op 100 of `send:` with its pump, and `close`. It is never held while waiting (the
  waits are in the wrapped stream's `waitUntil:`, whose block takes it for each pump) and the
  wrapped streams' `send:` do not block.
- Test: `TlsStreamTest>>testReaderAndWriterInTwoProcesses`: a reader process and a writer
  process on one client over simulated TCP, the server echoing, under time slices of 2,003 to
  15,013 instructions; without the fix it fails with `send: badRecord`. Note: with slices of 997
  instructions such an exchange did not end within two minutes, with or without the fix.
- Typing: the chat's new methods (`ChatClient` known hosts, migration, `tlsConnect`,
  `tlsRefused:`, `spkiPin`; `ChatServer>>spkiPin`) are declared in `DiscussionTypes`, which brings
  the Discussion package back over its 40 % floor (41 %, 253/614).
- Then `82-chat-server.st` failed on the aarch64 JIT job (bob's first `SPresence` was not his full
  list). That was an order assumption in the test, not a server bug. Alice's arrival is broadcast
  `presenceDelay` ms after her login to every session registered by then, and bob's session is
  registered before his full list is sent, so bob can get her arrival first. Clients take both
  orders, because a repeated arrival changes nothing. The test now skips presence deltas until
  bob's full list.
- In the same change, `TlsStream>>send:` now writes the whole string under `exclusive:`, not each
  op 100 on its own. Two processes writing on one stream, such as the server's presence broadcast
  and a session's replies to the same client, can therefore never interleave the bytes of their
  frames when a string is taken in several parts.
