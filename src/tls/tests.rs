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
    TlsSession::server(&id, seed(2)).unwrap()
}

fn client(kind: ProviderKind, pin: Option<String>) -> TlsSession {
    let opts = ClientOptions {
        server_name: "localhost".into(),
        pin,
    };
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
                let opts = ClientOptions {
                    server_name: "localhost".into(),
                    pin: None,
                };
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
                let mut s = TlsSession::server(&id, seed(4)).unwrap();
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
