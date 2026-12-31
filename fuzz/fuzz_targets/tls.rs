//! The TLS engine fed by a hostile peer (`tls.rs`, epic #587 step 2): the bytes are records sent
//! to a client (after its ClientHello) or to a server, in pieces whose sizes come from the input,
//! also a certificate and key in PEM. Never a panic; `feed` takes at most what it may hold; a
//! session never becomes ready (nobody can answer the handshake without its secrets) and every
//! failure is an error message, the state staying consistent; nothing is read before the end of
//! the handshake.
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::tls::{ClientOptions, ERROR, ProviderKind, READY, TlsSession, cert, parse_pem, server_identity};

const NOW: u64 = 1_794_384_000;

fuzz_target!(|data: &[u8]| {
    let Some((&mode, rest)) = data.split_first() else { return };
    if mode & 3 == 3 {
        // PEM loaders: arbitrary certificate and key text
        let cut = rest.len() / 2;
        if let Ok((c, k)) = parse_pem(&rest[..cut], &rest[cut..]) {
            let _ = server_identity(ProviderKind::Rust, c, k, NOW);
        }
        return;
    }
    let mut s = if mode & 1 == 0 {
        let o = ClientOptions {
            server_name: "localhost".into(),
            pin: None,
        };
        TlsSession::client(ProviderKind::Rust, &o, [1; 32], NOW).unwrap()
    } else {
        let (c, k) = cert::self_signed(&["localhost"], &[2; 32], 0, u64::from(u32::MAX)).unwrap();
        let (c, k) = parse_pem(cert::pem("CERTIFICATE", &c).as_bytes(), cert::pem("PRIVATE KEY", &k).as_bytes()).unwrap();
        TlsSession::server(&server_identity(ProviderKind::Rust, c, k, NOW).unwrap(), [3; 32]).unwrap()
    };
    let _ = s.take_outgoing(usize::MAX);
    let mut chunk = 1 + (mode as usize >> 2);
    let mut off = 0;
    while off < rest.len() {
        let end = (off + chunk).min(rest.len());
        let k = s.feed(&rest[off..end]);
        assert!(k <= end - off);
        assert!(s.read(usize::MAX).is_empty(), "plaintext before a handshake");
        let _ = s.take_outgoing(usize::MAX);
        if k == 0 {
            break;
        }
        off += k;
        chunk = chunk * 3 % 997 + 1;
    }
    if mode & 2 != 0 {
        s.transport_eof();
    }
    let st = s.state();
    assert_eq!(st & READY, 0, "ready without the peer's secrets");
    assert_eq!(st & ERROR != 0, s.error().is_some());
    let _ = s.take_outgoing(usize::MAX);
    let _ = s.write(b"x");
    s.close();
    let _ = s.take_outgoing(usize::MAX);
});
