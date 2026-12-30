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
`vm_web.wasm` 24,539,392 B; after step 2: see below.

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
