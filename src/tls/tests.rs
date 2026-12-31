//! Tests of the TLS engine: sessions connected in memory with both providers and every cross
//! combination, known-answer vectors of the pure-Rust provider's primitives, bounds and failures.

use super::*;

const NOW: u64 = 1_794_384_000;

fn kinds() -> Vec<ProviderKind> {
    let mut v = vec![ProviderKind::Rust];
    if cfg!(feature = "native") {
        v.push(ProviderKind::Ring);
    }
    v
}

fn seed(n: u8) -> [u8; 32] {
    [n; 32]
}

/// A deterministic certificate and its key for `localhost`.
fn identity_pem(n: u8) -> (Vec<CertificateDer<'static>>, PrivateKeyDer<'static>) {
    let (cert, key) = cert::self_signed(&["localhost", "127.0.0.1"], &seed(n), 946_684_800, 4_102_444_800).unwrap();
    let pem_text = cert::pem("CERTIFICATE", &cert) + &cert::pem("PRIVATE KEY", &key);
    parse_pem(pem_text.as_bytes(), pem_text.as_bytes()).unwrap()
}

fn server(kind: ProviderKind) -> TlsSession {
    let (c, k) = identity_pem(7);
    let id = server_identity(kind, c, k, NOW).unwrap();
    TlsSession::server(&id, seed(2), NOW).unwrap()
}

fn client(kind: ProviderKind, pin: Option<String>) -> TlsSession {
    let opts = ClientOptions::pinned("localhost", pin.as_deref());
    TlsSession::client(kind, &opts, seed(1), NOW).unwrap()
}

/// Moves ciphertext both ways, `chunk` bytes at a time, until nothing moves; rend the transcript
/// (client to server, server to client). What a side does not take yet is dropped: callers that
/// fill a side use `Link`.
fn shuttle(a: &mut TlsSession, b: &mut TlsSession, chunk: usize) -> (Vec<u8>, Vec<u8>) {
    let mut l = Link::default();
    l.run(a, b, chunk);
    (l.ab_all, l.ba_all)
}

/// Two directions of a transport with what the receiver did not take yet.
#[derive(Default)]
struct Link {
    ab: Vec<u8>,
    ba: Vec<u8>,
    ab_all: Vec<u8>,
    ba_all: Vec<u8>,
}

impl Link {
    fn run(&mut self, a: &mut TlsSession, b: &mut TlsSession, chunk: usize) {
        loop {
            let x = a.take_outgoing(chunk);
            let y = b.take_outgoing(chunk);
            self.ab_all.extend_from_slice(&x);
            self.ba_all.extend_from_slice(&y);
            self.ab.extend(x);
            self.ba.extend(y);
            let kb = b.feed(&self.ab[..self.ab.len().min(chunk)]);
            self.ab.drain(..kb);
            let ka = a.feed(&self.ba[..self.ba.len().min(chunk)]);
            self.ba.drain(..ka);
            if ka == 0 && kb == 0 && a.io.outgoing.is_empty() && b.io.outgoing.is_empty() {
                return;
            }
        }
    }
}

fn pair(ck: ProviderKind, sk: ProviderKind) -> (TlsSession, TlsSession) {
    let mut c = client(ck, None);
    let mut s = server(sk);
    shuttle(&mut c, &mut s, usize::MAX);
    assert!(c.is_ready(), "{ck:?} -> {sk:?}: client {:?}", c.error());
    assert!(s.is_ready(), "{ck:?} -> {sk:?}: server {:?}", s.error());
    (c, s)
}

#[test]
fn every_provider_pair_handshakes_and_exchanges_data() {
    for ck in kinds() {
        for sk in kinds() {
            let (mut c, mut s) = pair(ck, sk);
            assert_eq!(c.info("version").as_deref(), Some("TLSv1.3"));
            assert_eq!(c.info("suite"), s.info("suite"), "{ck:?} -> {sk:?}");
            assert_eq!(c.info("fingerprint"), s.info("fingerprint"));
            assert_eq!(c.info("provider").as_deref(), Some(ck.name()));
            assert_eq!(c.write(b"hello server").unwrap(), 12);
            assert_eq!(s.write(b"hello client").unwrap(), 12);
            shuttle(&mut c, &mut s, usize::MAX);
            assert_eq!(s.read(100), b"hello server");
            assert_eq!(c.read(100), b"hello client");
            assert_eq!(c.state() & (READY | ERROR | DATA), READY);
        }
    }
}

#[test]
fn every_suite_and_group_of_the_pure_provider_interoperates() {
    let pure = rustcrypto::provider();
    for suite in pure.cipher_suites.iter() {
        for kx in pure.kx_groups.iter() {
            for other in kinds() {
                let mut p = rustcrypto::provider();
                p.cipher_suites = vec![*suite];
                p.kx_groups = vec![*kx];
                let opts = ClientOptions::pinned("localhost", None);
                // ours as client, then as server, against each provider
                let mut c = TlsSession::client_with(ProviderKind::Rust, Arc::new(p.clone()), &opts, seed(3), NOW).unwrap();
                let mut s = server(other);
                shuttle(&mut c, &mut s, usize::MAX);
                assert!(
                    c.is_ready() && s.is_ready(),
                    "{:?} {:?}: {:?} {:?}",
                    suite.suite(),
                    kx.name(),
                    c.error(),
                    s.error()
                );
                assert_eq!(c.info("suite").as_deref(), suite.suite().as_str());
                let (certs, key) = identity_pem(5);
                let id = server_identity_with(ProviderKind::Rust, Arc::new(p), certs, key, NOW).unwrap();
                let mut s = TlsSession::server(&id, seed(4), NOW).unwrap();
                let mut c = client(other, None);
                shuttle(&mut c, &mut s, usize::MAX);
                assert!(
                    c.is_ready() && s.is_ready(),
                    "{:?} {:?}: {:?} {:?}",
                    suite.suite(),
                    kx.name(),
                    c.error(),
                    s.error()
                );
                c.write(&[42; 40_000]).unwrap();
                shuttle(&mut c, &mut s, usize::MAX);
                assert_eq!(s.read(usize::MAX), vec![42; 40_000]);
            }
        }
    }
}

#[test]
fn the_pure_provider_is_deterministic_for_a_seed() {
    let run = || {
        let mut c = client(ProviderKind::Rust, None);
        let mut s = server(ProviderKind::Rust);
        let t = shuttle(&mut c, &mut s, usize::MAX);
        c.write(b"same bytes").unwrap();
        let u = shuttle(&mut c, &mut s, usize::MAX);
        (t, u)
    };
    assert_eq!(run(), run());
}

#[test]
fn one_byte_feeds_and_large_transfers_with_backpressure() {
    for k in kinds() {
        let mut c = client(k, None);
        let mut s = server(ProviderKind::Rust);
        shuttle(&mut c, &mut s, 1);
        assert!(c.is_ready() && s.is_ready());
        // 3 MiB from the client: the server's unread plaintext stays bounded
        let data: Vec<u8> = (0..3 << 20).map(|i: u32| (i % 251) as u8).collect();
        let mut sent = 0;
        let mut got = Vec::new();
        let mut link = Link::default();
        while got.len() < data.len() {
            if sent < data.len() {
                sent += c.write(&data[sent..]).unwrap();
            }
            link.run(&mut c, &mut s, 70_000);
            assert!(
                s.io.plain_in.len() <= READ_LIMIT + INCOMING_LIMIT,
                "unread plaintext {}",
                s.io.plain_in.len()
            );
            assert!(c.io.outgoing.len() + c.io.plain_out.len() <= OUTGOING_LIMIT + WRITE_CHUNK + 4096);
            got.extend(s.read(200_000));
        }
        assert_eq!(got, data);
    }
}

#[test]
fn write_before_the_handshake_waits_then_flows() {
    let mut c = client(ProviderKind::Rust, None);
    let mut s = server(ProviderKind::Rust);
    assert_eq!(c.write(b"early").unwrap(), 5);
    assert!(c.state() & HANDSHAKING != 0);
    shuttle(&mut c, &mut s, usize::MAX);
    assert_eq!(s.read(10), b"early");
}

#[test]
fn clean_close_and_truncation() {
    let (mut c, mut s) = pair(ProviderKind::Rust, ProviderKind::Rust);
    c.write(b"bye").unwrap();
    c.close();
    assert!(c.state() & CLOSED != 0);
    assert!(c.write(b"more").is_err());
    shuttle(&mut c, &mut s, usize::MAX);
    assert_eq!(s.state() & PEER_CLOSED, 0, "data first");
    assert_eq!(s.read(10), b"bye");
    assert!(s.state() & PEER_CLOSED != 0);
    s.transport_eof();
    assert!(s.error().is_none(), "eof after close_notify is not a truncation");
    // truncation: the transport ends without close_notify
    let (_c, mut s) = pair(ProviderKind::Rust, ProviderKind::Rust);
    s.transport_eof();
    assert!(s.error().unwrap().contains("truncated"));
    assert!(s.state() & ERROR != 0);
    let mut c = client(ProviderKind::Rust, None);
    c.transport_eof();
    assert!(c.error().unwrap().contains("handshake"));
}

#[test]
fn a_wrong_pin_fails_on_both_sides_with_an_alert() {
    for k in kinds() {
        let mut c = client(k, Some("00".repeat(32)));
        let mut s = server(ProviderKind::Rust);
        shuttle(&mut c, &mut s, usize::MAX);
        let e = c.error().expect("client error");
        assert!(e.contains("certificate fingerprint mismatch (got "), "{e}");
        assert!(s.error().is_some(), "the server received the alert");
        assert!(!c.is_ready());
        assert_eq!(c.feed(b"x"), 0, "no input after an error");
        assert!(c.write(b"x").is_err());
    }
    // the right pin (case-insensitive) works
    let fp = server(ProviderKind::Rust).info("fingerprint").unwrap();
    let mut c = client(ProviderKind::Rust, Some(fp.to_uppercase()));
    let mut s = server(ProviderKind::Rust);
    shuttle(&mut c, &mut s, usize::MAX);
    assert!(c.is_ready(), "{:?}", c.error());
}

#[test]
fn corrupted_truncated_and_oversized_records_are_errors() {
    for k in kinds() {
        // a flipped bit in an application record: bad MAC
        let (mut c, mut s) = pair(ProviderKind::Rust, k);
        c.write(b"payload").unwrap();
        let mut rec = c.take_outgoing(usize::MAX);
        let last = rec.len() - 1;
        rec[last] ^= 1;
        s.feed(&rec);
        assert!(s.error().is_some(), "{k:?}");
        assert!(s.read(100).is_empty());
        // a record longer than TLS allows
        let (_c, mut s) = pair(ProviderKind::Rust, k);
        s.feed(&[23, 3, 3, 0x48, 0x01]);
        assert!(s.error().is_some(), "{k:?} oversized");
        // garbage instead of a ClientHello
        let mut s = server(k);
        s.feed(b"GET / HTTP/1.1\r\n\r\n");
        assert!(s.error().is_some());
        assert!(!s.take_outgoing(usize::MAX).is_empty(), "an alert goes back");
        // half a record: the session waits for the rest, without error
        let (mut c, mut s) = pair(ProviderKind::Rust, k);
        c.write(b"0123456789").unwrap();
        let rec = c.take_outgoing(usize::MAX);
        s.feed(&rec[..rec.len() / 2]);
        assert!(s.error().is_none() && s.read(100).is_empty());
        s.feed(&rec[rec.len() / 2..]);
        assert_eq!(s.read(100), b"0123456789");
    }
}

#[test]
fn feed_is_bounded() {
    let mut s = server(ProviderKind::Rust);
    // a record header announcing the maximum size, then its body arriving slowly: the session
    // never holds more than INCOMING_LIMIT
    let mut taken = 0;
    for _ in 0..100 {
        taken += s.feed(&[22u8; 10_000]);
    }
    assert!(taken <= INCOMING_LIMIT);
    assert!(s.incoming.len() <= INCOMING_LIMIT);
}

#[test]
fn bad_keys_and_certificates_are_errors() {
    assert!(parse_pem(b"", b"").is_err());
    assert!(parse_pem(b"-----BEGIN CERTIFICATE-----\n!!!\n-----END CERTIFICATE-----\n", b"").is_err());
    let (c, _) = identity_pem(1);
    let rsa_like = PrivateKeyDer::Pkcs1(vec![0x30, 0x03, 0x02, 0x01, 0x00].into());
    assert!(server_identity(ProviderKind::Rust, c.clone(), rsa_like, NOW).is_err());
    let junk = PrivateKeyDer::Pkcs8(vec![1, 2, 3].into());
    assert!(server_identity(ProviderKind::Rust, c, junk, NOW).is_err());
    assert!(cert::self_signed(&[], &seed(1), 0, 1).is_err());
    assert!(cert::self_signed(&[""], &seed(1), 0, 1).is_err());
    assert!(
        TlsSession::client(ProviderKind::Rust, &ClientOptions::default(), seed(1), NOW).is_err(),
        "empty server name"
    );
}

#[test]
fn certificates_are_deterministic_and_carry_their_dates() {
    let a = cert::self_signed(&["a.example", "::1"], &seed(9), 0, 2_000_000_000).unwrap();
    let b = cert::self_signed(&["a.example", "::1"], &seed(9), 0, 2_000_000_000).unwrap();
    assert_eq!(a, b);
    assert_ne!(a.0, cert::self_signed(&["a.example"], &seed(8), 0, 2_000_000_000).unwrap().0);
    // UTCTime before 2050, GeneralizedTime after
    let c = cert::self_signed(&["x"], &seed(1), 1_794_384_000, 4_102_444_800).unwrap().0;
    let has = |n: &[u8]| c.windows(n.len()).any(|w| w == n);
    assert!(has(b"261111080000Z"), "notBefore 2026-11-11 08:00");
    assert!(has(b"21000101000000Z"), "notAfter 2100-01-01");
}

// --- known answers of the provider's primitives (through rustls's interfaces)
fn unhex(s: &str) -> Vec<u8> {
    let s: String = s.split_whitespace().collect();
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}

#[test]
fn x25519_rfc7748_vectors() {
    let k: [u8; 32] = unhex("a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4")
        .try_into()
        .unwrap();
    let u: [u8; 32] = unhex("e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c")
        .try_into()
        .unwrap();
    assert_eq!(
        x25519_dalek::x25519(k, u).to_vec(),
        unhex("c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552")
    );
    // a low-order point gives zero: refused
    let kx = rustcrypto::provider().kx_groups[0];
    assert_eq!(kx.name(), rustls::NamedGroup::X25519);
    let mut rng = Some(Drbg::new(seed(1)));
    let active = with_rng(&mut rng, || kx.start().unwrap());
    assert!(active.complete(&[0u8; 32]).is_err());
    let active = with_rng(&mut rng, || kx.start().unwrap());
    assert!(active.complete(&[1u8; 31]).is_err());
    let p256 = rustcrypto::provider().kx_groups[1];
    let active = with_rng(&mut rng, || p256.start().unwrap());
    assert_eq!(active.pub_key().len(), 65);
    assert!(active.complete(&[4u8; 65]).is_err(), "not a point");
}

#[test]
fn hkdf_rfc5869_and_hashes() {
    let p = rustcrypto::provider();
    let suite = p
        .cipher_suites
        .iter()
        .find_map(|s| match s {
            rustls::SupportedCipherSuite::Tls13(t) if t.common.suite == rustls::CipherSuite::TLS13_AES_128_GCM_SHA256 => Some(*t),
            _ => None,
        })
        .unwrap();
    // RFC 5869 test case 1
    let ikm = unhex("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b");
    let salt = unhex("000102030405060708090a0b0c");
    let info = unhex("f0f1f2f3f4f5f6f7f8f9");
    let exp = suite.hkdf_provider.extract_from_secret(Some(&salt), &ikm);
    let mut okm = [0u8; 42];
    exp.expand_slice(&[&info], &mut okm).unwrap();
    assert_eq!(
        okm.to_vec(),
        unhex("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865")
    );
    let sha256 = suite.common.hash_provider.hash(b"abc");
    assert_eq!(
        sha256.as_ref().to_vec(),
        unhex("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    );
}

#[test]
fn record_protection_matches_ring() {
    #[cfg(feature = "native")]
    {
        use rustls::crypto::cipher::{AeadKey, Iv, OutboundChunks, OutboundPlainMessage};
        let ours = rustcrypto::provider();
        let ring = rustls::crypto::ring::default_provider();
        for name in [
            rustls::CipherSuite::TLS13_AES_256_GCM_SHA384,
            rustls::CipherSuite::TLS13_CHACHA20_POLY1305_SHA256,
        ] {
            let find = |p: &rustls::crypto::CryptoProvider| {
                p.cipher_suites
                    .iter()
                    .find_map(|s| match s {
                        rustls::SupportedCipherSuite::Tls13(t) if t.common.suite == name => Some(*t),
                        _ => None,
                    })
                    .unwrap()
            };
            let (a, b) = (find(&ours), find(&ring));
            for seq in [0u64, 1, 1 << 40] {
                let msg = OutboundPlainMessage {
                    typ: rustls::ContentType::ApplicationData,
                    version: rustls::ProtocolVersion::TLSv1_2,
                    payload: OutboundChunks::Single(b"the quick brown fox"),
                };
                let ea = a
                    .aead_alg
                    .encrypter(AeadKey::from([7u8; 32]), Iv::new([9u8; 12]))
                    .encrypt(msg, seq)
                    .unwrap();
                let msg = OutboundPlainMessage {
                    typ: rustls::ContentType::ApplicationData,
                    version: rustls::ProtocolVersion::TLSv1_2,
                    payload: OutboundChunks::Single(b"the quick brown fox"),
                };
                let eb = b
                    .aead_alg
                    .encrypter(AeadKey::from([7u8; 32]), Iv::new([9u8; 12]))
                    .encrypt(msg, seq)
                    .unwrap();
                assert_eq!(ea.encode(), eb.encode(), "{name:?} seq {seq}");
            }
        }
    }
}

#[test]
fn signatures_verify_across_providers() {
    #[cfg(feature = "native")]
    {
        // our deterministic ECDSA P-256 signature, checked by ring's verification
        let (certs, key) = identity_pem(3);
        let signer = rustcrypto::signing_key(&key)
            .unwrap()
            .choose_scheme(&[rustls::SignatureScheme::ECDSA_NISTP256_SHA256])
            .unwrap();
        let sig = signer.sign(b"message").unwrap();
        assert_eq!(sig, signer.sign(b"message").unwrap(), "RFC 6979: deterministic");
        let ring = rustls::crypto::ring::default_provider();
        let ours = rustcrypto::provider();
        // the certificate's public key: the 65-byte point after `BIT STRING 0x42, 0 unused bits, 4`
        let der = certs[0].as_ref();
        let at = der.windows(4).position(|w| w == [0x03, 0x42, 0x00, 0x04]).unwrap() + 3;
        let pk = &der[at..at + 65];
        let p256_sha256 = |p: &rustls::crypto::CryptoProvider| {
            *p.signature_verification_algorithms
                .all
                .iter()
                .find(|a| {
                    a.public_key_alg_id() == rustls::pki_types::alg_id::ECDSA_P256
                        && a.signature_alg_id() == rustls::pki_types::alg_id::ECDSA_SHA256
                })
                .unwrap()
        };
        p256_sha256(&ring).verify_signature(pk, b"message", &sig).unwrap();
        p256_sha256(&ours).verify_signature(pk, b"message", &sig).unwrap();
        assert!(p256_sha256(&ours).verify_signature(pk, b"massage", &sig).is_err());
        // ring's signature (randomized nonces) checked by ours
        let rk = ring.key_provider.load_private_key(key.clone_key()).unwrap();
        let rs = rk
            .choose_scheme(&[rustls::SignatureScheme::ECDSA_NISTP256_SHA256])
            .unwrap()
            .sign(b"message")
            .unwrap();
        p256_sha256(&ours).verify_signature(pk, b"message", &rs).unwrap();
        // Ed25519: RFC 8032 test 1 through our verifier
        let pk = unhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
        let sig = unhex(
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
        );
        let ed = ours
            .signature_verification_algorithms
            .all
            .iter()
            .find(|a| a.public_key_alg_id() == rustls::pki_types::alg_id::ED25519)
            .unwrap();
        ed.verify_signature(&pk, b"", &sig).unwrap();
        assert!(ed.verify_signature(&pk, b"x", &sig).is_err());
    }
}

/// Fuzz finding: a record header that cannot be deframed (`\n` as content type) fails once, with
/// one alert, and later calls never process the faulty bytes again (rustls asserts, in debug
/// builds, that a second fatal alert is never queued).
#[test]
fn an_undeframable_record_fails_once_with_one_alert() {
    for kind in kinds() {
        let mut c = client(kind, None);
        let hello = c.take_outgoing(usize::MAX);
        assert!(!hello.is_empty());
        c.feed(b"\n");
        c.transport_eof();
        let err = c.error().unwrap().to_string();
        let alert = c.take_outgoing(usize::MAX);
        assert_eq!((alert.len(), alert[0]), (7, 21), "{kind:?}: one plain alert record");
        assert_eq!(c.feed(b"\n\n"), 0);
        assert!(c.write(b"x").is_err());
        c.close();
        assert!(c.take_outgoing(usize::MAX).is_empty());
        assert_eq!(c.error(), Some(err.as_str()));
    }
}

// --- step 3 and 4: identities, trust, SNI, ALPN, client certificates, reasons
/// A test PKI made with `cert::issue`, deterministic: a root, an intermediate, and leaves.
struct Pki {
    root: Arc<Identity>,
    inter: Arc<Identity>,
}

const DAY: u64 = 86_400;

fn ident(spec: &cert::Spec<'_>, chain_of: Option<&Identity>) -> Arc<Identity> {
    let (c, k) = cert::issue(spec).unwrap();
    let mut certs = vec![CertificateDer::from(c)];
    if let Some(i) = chain_of {
        certs.extend(i.certs.iter().cloned());
    }
    Arc::new(Identity::new(certs, PrivateKeyDer::Pkcs8(k.into())).unwrap())
}

fn spec<'a>(names: &'a [&'a str], n: u8, issuer: Option<&'a Identity>) -> cert::Spec<'a> {
    cert::Spec {
        names,
        seed: seed(n),
        not_before: NOW - 30 * DAY,
        not_after: NOW + 365 * DAY,
        ca: false,
        usage: cert::Usage::Both,
        issuer: issuer.map(|i| (i.certs[0].as_ref(), i.key_der())),
    }
}

impl Pki {
    fn new(n: u8) -> Pki {
        let (rn, iname) = (format!("Test Root {n}"), format!("Test Intermediate {n}"));
        let root = ident(
            &cert::Spec {
                ca: true,
                usage: cert::Usage::Any,
                ..spec(&[rn.as_str()], n, None)
            },
            None,
        );
        let inter = ident(
            &cert::Spec {
                ca: true,
                usage: cert::Usage::Any,
                ..spec(&[iname.as_str()], n + 1, Some(&root))
            },
            None,
        );
        Pki { root, inter }
    }
    /// A leaf issued by the intermediate, its chain including the intermediate.
    fn leaf(&self, names: &[&str], n: u8, f: impl FnOnce(&mut cert::Spec<'_>)) -> Arc<Identity> {
        let mut s = spec(names, n, Some(&self.inter));
        f(&mut s);
        ident(&s, Some(&self.inter))
    }
    fn anchors(&self) -> Arc<rustls::RootCertStore> {
        let (store, ignored) = trust::anchors_from_pem(self.root.chain_pem().as_bytes()).unwrap();
        assert_eq!((store.len(), ignored), (1, 0));
        Arc::new(store)
    }
}

fn server_of(kind: ProviderKind, opts: ServerOptions) -> TlsSession {
    TlsSession::server(&ServerIdentity::new(kind, &opts).unwrap(), seed(2), NOW).unwrap()
}

fn one(id: &Arc<Identity>) -> ServerOptions {
    ServerOptions {
        identities: vec![(None, id.clone())],
        ..ServerOptions::default()
    }
}

/// Connects; rend (client, server) after the handshake (or its failure).
fn run(kind: ProviderKind, copts: &ClientOptions, sopts: ServerOptions) -> (TlsSession, TlsSession) {
    let mut c = TlsSession::client(kind, copts, seed(1), NOW).unwrap();
    let mut s = server_of(kind, sopts);
    shuttle(&mut c, &mut s, usize::MAX);
    (c, s)
}

fn anchored(name: &str, anchors: Arc<rustls::RootCertStore>) -> ClientOptions {
    ClientOptions {
        server_name: name.into(),
        trust: Trust {
            anchors: Some(anchors),
            ..Trust::default()
        },
        ..ClientOptions::default()
    }
}

#[test]
fn issued_certificates_chain_to_their_root() {
    let pki = Pki::new(10);
    let leaf = pki.leaf(&["localhost", "127.0.0.1"], 12, |_| {});
    assert_eq!(leaf.certs.len(), 2, "leaf and intermediate");
    assert_eq!(
        cert::subject_of(pki.inter.certs[0].as_ref()),
        cert::subject_of(pki.inter.certs[0].as_ref())
    );
    assert_eq!(leaf.spki.len(), 64);
    assert_ne!(leaf.spki, leaf.fingerprint);
    // deterministic
    assert_eq!(pki.leaf(&["localhost", "127.0.0.1"], 12, |_| {}).fingerprint, leaf.fingerprint);
    // an issuer whose key does not match its certificate is refused
    let wrong = cert::Spec {
        issuer: Some((pki.root.certs[0].as_ref(), pki.inter.key_der())),
        ..spec(&["x"], 13, None)
    };
    assert!(cert::issue(&wrong).unwrap_err().contains("does not match"));
    assert!(cert::issue(&spec(&[], 13, None)).is_err());
    assert!(
        cert::issue(&cert::Spec {
            not_after: 0,
            ..spec(&["x"], 13, None)
        })
        .is_err()
    );
}

#[test]
fn every_trust_mode_accepts_or_names_its_failure() {
    let pki = Pki::new(20);
    let other = Pki::new(30);
    let good = pki.leaf(&["localhost", "127.0.0.1"], 22, |_| {});
    let cases: Vec<(&str, Arc<Identity>, Option<&str>)> = vec![
        ("good", good.clone(), None),
        (
            "expired",
            pki.leaf(&["localhost"], 23, |s| {
                s.not_before = NOW - 400 * DAY;
                s.not_after = NOW - DAY
            }),
            Some("expired"),
        ),
        (
            "not yet valid",
            pki.leaf(&["localhost"], 24, |s| {
                s.not_before = NOW + DAY;
                s.not_after = NOW + 400 * DAY
            }),
            Some("notYetValid"),
        ),
        ("wrong host", pki.leaf(&["other.test"], 25, |_| {}), Some("hostMismatch")),
        (
            "client usage",
            pki.leaf(&["localhost"], 26, |s| s.usage = cert::Usage::Client),
            Some("wrongUsage"),
        ),
        ("self-signed", ident(&spec(&["localhost"], 27, None), None), Some("unknownCa")),
        ("other CA", other.leaf(&["localhost"], 28, |_| {}), Some("unknownCa")),
    ];
    for kind in kinds() {
        for (what, id, want) in &cases {
            let (c, s) = run(kind, &anchored("localhost", pki.anchors()), one(id));
            match want {
                None => {
                    assert!(c.is_ready(), "{kind:?} {what}: {:?}", c.error());
                    assert_eq!(c.info("peer-fingerprint"), Some(id.fingerprint.clone()));
                    assert_eq!(c.info("spki"), Some(id.spki.clone()));
                    assert_eq!(s.info("spki"), Some(id.spki.clone()));
                    assert!(c.info("peer-chain").unwrap().matches("BEGIN CERTIFICATE").count() == 2);
                }
                Some(r) => {
                    assert_eq!(c.reason(), Some(*r), "{kind:?} {what}: {:?}", c.error());
                    assert_eq!(c.info("reason").as_deref(), Some(*r));
                    assert_eq!(s.reason(), Some("peerAlert"), "{kind:?} {what}: the server is told");
                    // the refused certificate is still reported
                    assert_eq!(c.info("fingerprint"), Some(id.fingerprint.clone()));
                }
            }
        }
        // by address: the certificate names 127.0.0.1
        let (c, _) = run(kind, &anchored("127.0.0.1", pki.anchors()), one(&good));
        assert!(c.is_ready(), "{:?}", c.error());
    }
}

#[test]
fn pins_of_certificates_and_public_keys() {
    let pki = Pki::new(40);
    let id = pki.leaf(&["localhost"], 42, |_| {});
    // the same key renewed: another certificate
    let renewed = pki.leaf(&["localhost"], 42, |s| s.not_after = NOW + 700 * DAY);
    assert_eq!(renewed.spki, id.spki);
    assert_ne!(renewed.fingerprint, id.fingerprint);
    let with = |t: Trust| ClientOptions {
        server_name: "localhost".into(),
        trust: t,
        ..ClientOptions::default()
    };
    let spki = Trust {
        spki_pins: vec![id.spki.clone()],
        ..Trust::default()
    };
    let pin = Trust {
        cert_pins: vec![id.fingerprint.to_uppercase().chars().collect::<String>()],
        ..Trust::default()
    };
    for kind in kinds() {
        assert!(
            run(kind, &with(spki.clone()), one(&renewed)).0.is_ready(),
            "SPKI pin survives renewal"
        );
        let (c, s) = run(kind, &with(pin.clone()), one(&renewed));
        assert_eq!((c.reason(), s.reason()), (Some("pinMismatch"), Some("peerAlert")));
        assert!(c.error().unwrap().contains("fingerprint mismatch"));
        assert!(run(kind, &with(pin.clone()), one(&id)).0.is_ready());
        // anchors and a pin: both must hold
        let mut both = anchored("localhost", Pki::new(50).anchors());
        both.trust.spki_pins = vec![id.spki.clone()];
        assert_eq!(run(kind, &both, one(&id)).0.reason(), Some("unknownCa"));
        let mut both = anchored("localhost", pki.anchors());
        both.trust.spki_pins = vec!["00".repeat(32)];
        let (c, _) = run(kind, &both, one(&id));
        assert_eq!(c.reason(), Some("pinMismatch"));
        assert!(c.error().unwrap().contains("public key pin mismatch"));
        // no trust at all: refused before anything is sent
        assert!(TlsSession::client(kind, &with(Trust::default()), seed(1), NOW).is_err());
    }
    assert_eq!(normalize_pin(&"AB:".repeat(32)), Some("ab".repeat(32)));
    assert_eq!(normalize_pin("abc"), None);
}

#[test]
fn the_server_picks_its_certificate_by_name() {
    let pki = Pki::new(60);
    let default = pki.leaf(&["localhost", "127.0.0.1"], 61, |_| {});
    let a = pki.leaf(&["a.test"], 62, |_| {});
    let b = pki.leaf(&["b.test"], 63, |_| {});
    let opts = ServerOptions {
        identities: vec![
            (None, default.clone()),
            (Some("a.test".into()), a.clone()),
            (Some("B.test".into()), b.clone()),
        ],
        ..ServerOptions::default()
    };
    for kind in kinds() {
        for (name, want, sni) in [
            ("a.test", &a, Some("a.test")),
            ("b.test", &b, Some("b.test")),
            ("localhost", &default, Some("localhost")),
            ("127.0.0.1", &default, None),
        ] {
            let (c, s) = run(kind, &anchored(name, pki.anchors()), opts.clone());
            assert!(c.is_ready(), "{kind:?} {name}: {:?}", c.error());
            assert_eq!(c.info("fingerprint"), Some(want.fingerprint.clone()), "{name}");
            assert_eq!(s.info("fingerprint"), Some(want.fingerprint.clone()));
            assert_eq!(s.info("server-name").as_deref(), sni, "{name}: an address is not sent");
            assert_eq!(c.info("server-name").as_deref(), Some(name));
        }
        // no default: an unknown name has no certificate
        let only_a = ServerOptions {
            identities: vec![(Some("a.test".into()), a.clone())],
            ..ServerOptions::default()
        };
        let (c, s) = run(kind, &anchored("other.test", pki.anchors()), only_a);
        assert!(!c.is_ready());
        assert_eq!(s.reason(), Some("unknownServerName"));
        // without SNI: the default
        let mut no_sni = anchored("localhost", pki.anchors());
        no_sni.no_sni = true;
        let (c, s) = run(kind, &no_sni, opts.clone());
        assert!(c.is_ready());
        assert_eq!(s.info("server-name"), None);
    }
}

#[test]
fn application_protocols_are_negotiated() {
    let id = Arc::new(identity_of(70));
    let alpn = |l: &str| parse_alpn(l).unwrap();
    for kind in kinds() {
        let client = |l: Option<&str>| ClientOptions {
            alpn: l.map(alpn).unwrap_or_default(),
            ..ClientOptions::pinned("localhost", None)
        };
        let server = |l: Option<&str>| ServerOptions {
            alpn: l.map(alpn).unwrap_or_default(),
            ..one(&id)
        };
        let (c, s) = run(kind, &client(Some("st-chat/1,st-captp/1")), server(Some("st-captp/1,st-odb/1")));
        assert_eq!(
            (c.info("alpn"), s.info("alpn")),
            (Some("st-captp/1".into()), Some("st-captp/1".into()))
        );
        let (c, s) = run(kind, &client(Some("st-chat/1")), server(Some("st-odb/1")));
        assert_eq!(s.reason(), Some("noApplicationProtocol"), "{:?}", s.error());
        assert_eq!(c.reason(), Some("noApplicationProtocol"), "{:?}", c.error());
        let (c, s) = run(kind, &client(None), server(Some("st-odb/1")));
        assert!(c.is_ready() && s.is_ready());
        assert_eq!(s.info("alpn"), None);
        let (c, _) = run(kind, &client(Some("st-odb/1")), server(None));
        assert!(c.is_ready());
        assert_eq!(c.info("alpn"), None);
    }
    assert!(parse_alpn("").is_err());
    assert!(parse_alpn(&"x".repeat(256)).is_err());
    assert!(parse_alpn(&vec!["a"; 17].join(",")).is_err());
}

fn identity_of(n: u8) -> Identity {
    let (c, k) = identity_pem(n);
    Identity::new(c, k).unwrap()
}

#[test]
fn client_certificates_required_optional_or_absent() {
    let pki = Pki::new(80);
    let server_id = pki.leaf(&["localhost"], 81, |_| {});
    let known = pki.leaf(&["alice"], 82, |s| s.usage = cert::Usage::Client);
    let expired = pki.leaf(&["bob"], 83, |s| {
        s.usage = cert::Usage::Client;
        s.not_before = NOW - 400 * DAY;
        s.not_after = NOW - DAY;
    });
    let stranger = Pki::new(90).leaf(&["eve"], 84, |s| s.usage = cert::Usage::Client);
    let by_ca = Trust {
        anchors: Some(pki.anchors()),
        ..Trust::default()
    };
    for kind in kinds() {
        let client = |id: Option<&Arc<Identity>>| ClientOptions {
            identity: id.cloned(),
            ..anchored("localhost", pki.anchors())
        };
        let server = |auth: ClientAuth| ServerOptions {
            client_auth: auth,
            ..one(&server_id)
        };
        let (c, s) = run(kind, &client(Some(&known)), server(ClientAuth::Required(by_ca.clone())));
        assert!(c.is_ready() && s.is_ready(), "{kind:?}: {:?} {:?}", c.error(), s.error());
        assert_eq!(s.info("peer-fingerprint"), Some(known.fingerprint.clone()));
        assert_eq!(s.info("peer-spki"), Some(known.spki.clone()));
        assert_eq!(
            s.info("fingerprint"),
            Some(server_id.fingerprint.clone()),
            "fingerprint is still ours"
        );
        let (c, s) = run(kind, &client(None), server(ClientAuth::Required(by_ca.clone())));
        assert_eq!(s.reason(), Some("noCertificate"), "{:?}", s.error());
        // told by the certificate_required alert (after the client's handshake in TLS 1.3)
        assert_eq!(c.reason(), Some("noCertificate"), "{:?}", c.error());
        let (c, s) = run(kind, &client(None), server(ClientAuth::Optional(by_ca.clone())));
        assert!(c.is_ready() && s.is_ready());
        assert_eq!(s.info("peer-fingerprint"), None);
        let (_, s) = run(kind, &client(Some(&expired)), server(ClientAuth::Optional(by_ca.clone())));
        assert_eq!(s.reason(), Some("expired"));
        let (_, s) = run(kind, &client(Some(&stranger)), server(ClientAuth::Required(by_ca.clone())));
        assert_eq!(s.reason(), Some("unknownCa"));
        // known clients by key
        let by_key = Trust {
            spki_pins: vec![known.spki.clone()],
            ..Trust::default()
        };
        assert!(
            run(kind, &client(Some(&known)), server(ClientAuth::Required(by_key.clone())))
                .1
                .is_ready()
        );
        assert_eq!(
            run(kind, &client(Some(&stranger)), server(ClientAuth::Required(by_key))).1.reason(),
            Some("pinMismatch")
        );
        // first use: any client certificate, reported
        let any = Trust {
            first_use: true,
            ..Trust::default()
        };
        let (_, s) = run(kind, &client(Some(&stranger)), server(ClientAuth::Required(any)));
        assert!(s.is_ready());
        assert_eq!(s.info("peer-spki"), Some(stranger.spki.clone()));
    }
}

#[test]
fn versions_follow_the_policy() {
    let id = Arc::new(identity_of(100));
    for kind in kinds() {
        for policy in [Policy::Strict, Policy::Compatible] {
            let c = ClientOptions {
                policy,
                ..ClientOptions::pinned("localhost", None)
            };
            let s = ServerOptions { policy, ..one(&id) };
            let (c, _) = run(kind, &c, s);
            assert_eq!(c.info("version").as_deref(), Some("TLSv1.3"), "{kind:?} {policy:?}");
        }
    }
    use rustls::{AlertDescription, CertificateError, Error, PeerIncompatible};
    assert_eq!(
        reason_of(
            &Error::PeerIncompatible(PeerIncompatible::SupportedVersionsExtensionRequired),
            false
        ),
        "protocolVersion"
    );
    assert_eq!(
        reason_of(&Error::AlertReceived(AlertDescription::ProtocolVersion), false),
        "protocolVersion"
    );
    assert_eq!(
        reason_of(&Error::AlertReceived(AlertDescription::HandshakeFailure), false),
        "peerAlert"
    );
    assert_eq!(
        reason_of(&Error::InvalidCertificate(CertificateError::BadSignature), false),
        "badCertificate"
    );
    assert_eq!(reason_of(&Error::DecryptError, true), "badRecord");
    assert_eq!(reason_of(&Error::General("x".into()), true), "protocolError");
    assert_eq!(reason_of(&Error::General("x".into()), false), "handshakeFailure");
    for r in [
        "expired",
        "notYetValid",
        "unknownCa",
        "hostMismatch",
        "wrongUsage",
        "pinMismatch",
        "noCertificate",
        "noApplicationProtocol",
        "truncated",
    ] {
        assert!(trust::REASONS.contains(&r));
    }
}

#[test]
fn anchor_bundles_and_identities_are_checked() {
    let pki = Pki::new(110);
    let bundle = format!("junk before\n{}{}", pki.root.chain_pem(), pki.inter.chain_pem());
    let (store, ignored) = trust::anchors_from_pem(bundle.as_bytes()).unwrap();
    assert_eq!((store.len(), ignored), (2, 0));
    assert!(trust::anchors_from_pem(b"").is_err());
    assert!(trust::anchors_from_pem(b"-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n").is_err());
    assert!(trust::anchors_from_pem(b"-----BEGIN CERTIFICATE-----\n!!\n-----END CERTIFICATE-----\n").is_err());
    assert!(trust::anchors_from_pem(&vec![b'a'; trust::ANCHORS_LIMIT + 1]).is_err());
    // a key that does not match the certificate
    let other = pki.leaf(&["x"], 111, |_| {});
    let mismatched = Identity::new(pki.root.certs.clone(), other.key_clone());
    assert!(mismatched.is_err());
    // truncated certificates: never a panic
    let der = pki.root.certs[0].as_ref();
    for n in 0..der.len() {
        assert!(cert::spki_of(&der[..n]).is_none() || n == der.len());
        let _ = cert::subject_of(&der[..n]);
    }
}
