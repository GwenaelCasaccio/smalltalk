//! The PKI readers of TLS (epic #587, steps 3, 4 and 9) fed hostile bytes: anchor bundles, an
//! identity's certificate chain and key in PEM, pins, the DER walkers of `cert.rs` and an issuer
//! certificate given to `issue`. Never a panic; a bundle of at most `ANCHORS_LIMIT` bytes either
//! gives at least one anchor or an error; a pin is 64 lowercase hex digits or nothing; the DER
//! walkers never read outside their input.
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::tls::trust::{Identity, anchors_from_pem};
use vm::tls::{cert, normalize_pin, spki_pin};

fuzz_target!(|data: &[u8]| {
    let Some((&mode, rest)) = data.split_first() else { return };
    match mode % 5 {
        0 => {
            if let Ok((store, ignored)) = anchors_from_pem(rest) {
                assert!(!store.is_empty());
                let _ = ignored;
            }
        }
        1 => {
            let cut = rest.len() / 2;
            if let Ok(id) = Identity::from_pem(&rest[..cut], &rest[cut..]) {
                assert_eq!(id.fingerprint.len(), 64);
                let _ = id.chain_pem();
            }
        }
        2 => {
            if let Some(p) = normalize_pin(&String::from_utf8_lossy(rest)) {
                assert!(p.len() == 64 && p.bytes().all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b)));
            }
            let _ = spki_pin(rest);
        }
        3 => {
            let mut b = rest;
            while let Some((_, _, content, next)) = cert::der_next(b) {
                assert!(content.len() <= b.len() && next.len() < b.len());
                b = next;
            }
            let _ = (cert::subject_of(rest), cert::issuer_of(rest), cert::spki_of(rest), cert::is_self_issued(rest));
        }
        _ => {
            // an issuer certificate from the input, with a real key: refused unless they match
            let (_, key) = cert::self_signed(&["ca"], &[7; 32], 0, 1 << 40).unwrap();
            let spec = cert::Spec {
                names: &["leaf"],
                seed: [9; 32],
                not_before: 0,
                not_after: 1 << 40,
                ca: false,
                usage: cert::Usage::Server,
                issuer: Some((rest, &key)),
            };
            let _ = cert::issue(&spec);
        }
    }
});
