# TLS

One TLS engine for every target the system runs on: Linux and macOS hosts, the bare-metal OS,
the browser build and the deterministic test harness. History, decisions and measurements are in
[journal/tls.md](journal/tls.md).

## The model
- **One engine** (`src/tls.rs`): `rustls`'s unbuffered, sans-I/O API. A session only transforms
  bytes; any transport moves them. TLS 1.3 for our protocols; TLS 1.2 (ECDHE + AEAD only) only on
  hosts with the `ring` provider and the `compatible` policy, for public servers.
- **Two providers**: `ring` on hosts (fast, audited), and our own small pure-Rust provider
  (`src/tls/rustcrypto.rs`) everywhere. `ST_TLS_PROVIDER=ring|rust` chooses on hosts; the session
  ops use ours by default (their randomness then comes from the `Fs`: deterministic in the harness).
- **Two ways in**, on the same engine:
  - the `tls` options of the sockets (`Socket tlsTo:port:pin:`, `ServerSocket
    tlsOn:host:cert:key:`): on hosts the network threads do the crypto, off the VM thread. Where
    the network has no TLS of its own (bare metal, the web page) it refuses them with
    `EOPNOTSUPP` and the same calls answer a `TlsStream` / `TlsServer` over a clear connection;
  - `TlsStream`, TLS over **any** byte stream (a `Socket`, a Unix socket, a `BytePipe`, a
    transport of the browser relay, a pipe to a child VM): the full API below.
- Keys never live in the Smalltalk heap: a `TlsIdentity` is a number of the VM's.

## Clients
```smalltalk
"CA chain and host name, with the system's anchors"
t := TlsStream connectTo: 'example.org' port: 443
       config: (TlsConfig client: 'example.org' trust: TlsTrust system).
t waitConnected.
t sendLine: 'hello'.
t nextLine.
t close.
```

Trust modes (`TlsTrust`), chosen by the caller; there is no "accept anything" without saying so:

| Mode | Checks | Survives a renewal | Depends on the clock |
|---|---|---|---|
| `TlsTrust anchors: aTlsAnchorSet` | chain to an anchor, host name, validity dates, usage | yes | yes |
| `TlsTrust system` | the same, with the system's anchors (`Platform current tlsAnchorPaths`) | yes | yes |
| `TlsTrust pinCertificate: sha256` | the certificate itself | no | no |
| `TlsTrust pinSpki: sha256` | the public key (SHA-256 of its `SubjectPublicKeyInfo`) | if the key is kept | no |
| `TlsTrust knownHosts: aTlsKnownHosts` | first use remembered, then the same key (like SSH) | if the key is kept | no |
| `TlsTrust firstUse` | nothing: the certificate is reported (`fingerprint`, `spkiPin`) for the caller to decide | — | no |

Anchors and pins can be combined (`(TlsTrust anchors: a) addSpkiPin: p; yourself`): both must
hold. Pins are hexadecimal SHA-256 (any case, `:` allowed). An SPKI pin can be computed with
`openssl x509 -in cert.pem -pubkey -noout | openssl pkey -pubin -outform der | sha256sum`.

`TlsKnownHosts file: '~/.st/known_hosts'` keeps `host:port pin` lines (a line that is not one is
ignored; a file over `TlsKnownHosts maxBytes`, 1 MB, is refused before it is read with `TlsError
#badConfiguration`). A new host is accepted by
`onNew: [:host :pin | …]` (default: yes) and remembered; nothing is sent to it before. A changed key
is refused with the reason `#keyChanged`; `onChanged: [:host :old :new | …]` decides whether the
new key is remembered for the next connection.

Other client options: `alpn: #('st-chat/1')`, `identity: aTlsIdentity` (a client certificate),
`policy: #compatible`, `withoutSni`.

## Servers
```smalltalk
id := TlsIdentity certificate: 'cert.pem' key: 'key.pem'.
cfg := (TlsConfig server: id) alpn: #('st-chat/1' 'st-odb/1'); yourself.
cfg identity: (TlsIdentity certificate: 'b.pem' key: 'b-key.pem') forName: 'b.example'.
cfg requireClientCertificate: (TlsTrust anchors: (TlsAnchorSet fromFile: 'clients-ca.pem')).
server := TlsServer on: (ServerSocket listenOn: 8443) config: cfg.
server at: 'st-chat/1' handle: [:t | …].
server at: 'st-odb/1' handle: [:t | …].
server serve.
```
- **SNI**: `identity:forName:` adds a certificate for a name; others get the default one.
- **ALPN**: names of our protocols: `st-captp/1` (nodes), `st-chat/1`, `st-odb/1`, `st-rpc/1`,
  `st-reflector/1`. `TlsServer` dispatches by the agreed protocol.
- **Client certificates**: `requireClientCertificate:` or `acceptClientCertificate:` (optional)
  with a trust for clients (anchors, pins, or `firstUse` to take any and map its key yourself).
  The server sees `peerFingerprint`, `peerSpki`, `peerCertificateChain`.

## Identities and anchors
- `TlsIdentity certificate: c key: k` loads PEM files (PKCS#8, SEC 1 or PKCS#1 keys; our provider
  signs with ECDSA P-256 and Ed25519, `ring` also RSA).
- `TlsIdentity generateFor: 'host,127.0.0.1'` makes a self-signed ECDSA P-256 certificate;
  `TlsIdentity authorityNamed: 'My CA'`, `ca issueFor: names usage: #server|#client|#both|#any`
  and `ca issueAuthorityNamed:` make a small PKI. `saveCertificate: c key: k` writes the files (the
  key with mode 0600).
- The key stays in the VM. After an image restart the identity is reloaded from its files at its
  next use; one generated and never saved is lost (`#identityLost`). It is never stored in the
  object database and Wire refuses it.
- `TlsAnchorSet fromFile:`, `fromPem:`, `of: identities`, `system`. No anchors are bundled.

## Authority
- The TLS ops are computation: a light vat may put TLS on a stream it holds. Opening the socket
  still needs network access (`FileAccess allowNetwork:`).
- Loading or saving a key names files: a light vat needs them under its roots (readable, or
  writable to save). A refusal is `TlsError #refused`, without the path.
- Holding a `TlsIdentity` is the authority to sign with its key. Give a facet to restrict it:
  `id restrictedTo: #server alpn: #('st-chat/1')`. The VM's numbers of sessions and identities are
  sparse: they cannot be guessed.
- A process port sees every TLS op (op numbers 97–106 and their options) and can refuse or record
  it.

## Where it runs
- **Hosts**: both ways in; the socket options use the network threads.
- **Bare metal**: TLS runs in the VM over the e1000 card's TCP (our provider; randomness from the
  processor). Put trust anchors in `/etc/st/tls/anchors.pem` (none are shipped), or pin.
- **Web page**: TLS runs in the page's VM, over the relay (`wasm/relay.mjs`), which carries only
  ciphertext. The relay never terminates TLS: the former `relay-tls` socket option (`&tls=1`), where
  it saw the plaintext, is removed and the relay refuses `tls=1`.
- **Harness**: `MemNet` and `MemFs`, deterministic (fixed clock, randomness from the seed).

## Users
| User | How | ALPN |
|---|---|---|
| Nodes (CapTP) | `node listenOn: p host: h config: (TlsConfig server: id) requireClientCertificate: t`, `node connect: 'h:p' config: ((TlsConfig client: 'h' trust: t) identity: id2)`; `peer peerSpki` | `st-captp/1` |
| Chat | `ChatClient` trusts the server's key on first use (`trust: [:spkiPin | …]`, the desktop asks) and remembers it in `TlsKnownHosts` (`~/.st/chat/known_hosts`, `ChatClient knownHosts`); a changed key is refused (`#refused`, "server key changed…"). `ChatServer` is a `TlsServer` with its `TlsIdentity` (`cert.pem`, `key.pem`); `spkiPin` is what clients are asked to trust | `st-chat/1` |
| Database web server | `web listenOn: p host: h config: (TlsConfig server: id) requireClientCertificate: t` (HTTPS) | `http/1.1` |
| RPC | `RpcStreamTransport on: aTlsStream` | `st-rpc/1` (the caller's config) |

### The chat's former pin store
Before, the chat kept certificate fingerprints in `~/.st/chat/known_servers` (`host:port
fingerprint` lines). When `known_hosts` does not exist yet, `ChatClient knownHosts` migrates it
once: each entry becomes `host:port cert:fingerprint` in `known_hosts`, which still pins that
certificate; the next connection to that server needs no question and replaces the entry by the
server's key. The old file is left as it was (an older system still reads it) and is not read
again. An old file over 64 KB or with a line that is not `host:port` and 64 hexadecimal digits
is not imported at all (`ChatError`, reported on the Transcript): the servers are asked about
again. `TlsKnownHosts` keeps such certificate entries for any user (`importCertificatePins:`).

## Connection information
`fingerprint`, `spkiPin` (the server's certificate: the peer's for a client, ours for a server),
`peerFingerprint`, `peerSpki`, `peerCertificateChain`, `protocolVersion`, `cipherSuite`, `alpn`,
`serverName`, `info: 'provider'`.

## Errors
Every failure is a `TlsError` (a `NetError`) with a `reason`:

| Reason | Meaning |
|---|---|
| `#unknownCa` | the chain does not lead to an anchor (self-signed, another CA) |
| `#expired`, `#notYetValid` | outside the certificate's dates (check the clock) |
| `#hostMismatch` | the certificate does not name the host asked for |
| `#wrongUsage` | the certificate is not for this use (a client certificate as a server's) |
| `#badCertificate` | unreadable or badly signed certificate |
| `#pinMismatch` | neither the certificate nor its key is pinned |
| `#keyChanged` | a known host presented another key |
| `#unknownHost` | a new host refused by `onNew:` |
| `#noCertificate` | the server requires a client certificate and got none |
| `#unknownServerName` | the server has no certificate for the name asked (and no default) |
| `#noApplicationProtocol` | no common ALPN protocol |
| `#protocolVersion` | no common TLS version |
| `#peerAlert` | the peer refused the connection (the reason is on its side) |
| `#badRecord` | a corrupted record (an attacker on the path, or not TLS) |
| `#truncated` | the connection ended without a TLS close |
| `#handshakeFailure`, `#protocolError` | other failures, before or after the handshake |
| `#badConfiguration`, `#identityLost`, `#timeout`, `#closed` | local errors |

## Interoperability
`tests/tls/interop.sh [st]` runs our client against `openssl s_server` and `openssl s_client`
against our server, with both providers, on the checked-in test PKI (`tests/tls/make-pki.sh`):
TLS 1.3, chains, mutual TLS, ALPN, TLS 1.2 by the `compatible` policy, and every refusal (expired,
not yet valid, wrong host, unknown CA, self-signed, client-only certificate, no client
certificate, TLS 1.2 under `strict`).

## The session ops (for the curious)
`TLS_NEW … TLS_CLOSE` (97–104), `TLS_IDENTITY` (105), `TLS_ANCHORS` (106) in `src/fs.rs`; handled
by the VM for every `Fs`, billed as `CRYPTO` (8 bytes per instruction).
