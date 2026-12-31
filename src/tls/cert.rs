//! Self-signed certificates without `rcgen` (which needs `std` and `ring`): a small DER writer for
//! one shape of X.509 v3 certificate, an ECDSA P-256 key, its names as subject alternative names,
//! signed with ECDSA-SHA256 (deterministic nonces, RFC 6979). Everything comes from a 32-byte
//! seed and the validity dates, so the same inputs give the same certificate: `MemFs` writes real
//! certificates with stable fingerprints this way; targets without `rcgen` (bare metal, the
//! browser) will generate theirs the same way (step 3).

use crate::sys::prelude::*;

/// A DER element: tag, length, content.
fn tlv(tag: u8, content: &[u8]) -> Vec<u8> {
    let mut out = vec![tag];
    let n = content.len();
    if n < 0x80 {
        out.push(n as u8);
    } else {
        let bytes = (usize::BITS / 8 - n.leading_zeros() / 8) as usize;
        out.push(0x80 | bytes as u8);
        for i in (0..bytes).rev() {
            out.push((n >> (8 * i)) as u8);
        }
    }
    out.extend_from_slice(content);
    out
}

fn seq(parts: &[&[u8]]) -> Vec<u8> {
    tlv(0x30, &parts.concat())
}

/// A positive INTEGER from big-endian bytes (leading zeros removed, a zero added before a high bit).
fn integer(be: &[u8]) -> Vec<u8> {
    let mut b: Vec<u8> = be.iter().copied().skip_while(|&x| x == 0).collect();
    if b.is_empty() || b[0] & 0x80 != 0 {
        b.insert(0, 0);
    }
    tlv(0x02, &b)
}

fn bit_string(b: &[u8]) -> Vec<u8> {
    let mut c = vec![0u8];
    c.extend_from_slice(b);
    tlv(0x03, &c)
}

const OID_EC_PUBLIC_KEY: &[u8] = &[0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01];
const OID_PRIME256V1: &[u8] = &[0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07];
const OID_ECDSA_SHA256: &[u8] = &[0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02];
const OID_COMMON_NAME: &[u8] = &[0x06, 0x03, 0x55, 0x04, 0x03];
const OID_SUBJECT_ALT_NAME: &[u8] = &[0x06, 0x03, 0x55, 0x1d, 0x11];

/// Civil date of a day count since 1970-01-01 (Howard Hinnant's algorithm).
fn civil(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (yoe + era * 400 + i64::from(m <= 2), m, d)
}

/// UTCTime up to 2049, GeneralizedTime after (RFC 5280 section 4.1.2.5); `secs` since 1970.
fn time(secs: u64) -> Vec<u8> {
    let (y, mo, d) = civil((secs / 86_400) as i64);
    let s = secs % 86_400;
    let (h, mi, se) = (s / 3600, s % 3600 / 60, s % 60);
    if (1950..2050).contains(&y) {
        tlv(0x17, format!("{:02}{mo:02}{d:02}{h:02}{mi:02}{se:02}Z", y % 100).as_bytes())
    } else {
        tlv(0x18, format!("{y:04}{mo:02}{d:02}{h:02}{mi:02}{se:02}Z").as_bytes())
    }
}

/// A name: one common name.
fn name(cn: &str) -> Vec<u8> {
    let atv = seq(&[OID_COMMON_NAME, &tlv(0x0c, cn.as_bytes())]);
    seq(&[&tlv(0x31, &atv)])
}

/// Subject alternative names: IP addresses (v4 and v6) as such, everything else as DNS names.
fn alt_names(names: &[&str]) -> Vec<u8> {
    let mut gn = Vec::new();
    for n in names {
        match n.parse::<core::net::IpAddr>() {
            Ok(core::net::IpAddr::V4(a)) => gn.extend(tlv(0x87, &a.octets())),
            Ok(core::net::IpAddr::V6(a)) => gn.extend(tlv(0x87, &a.octets())),
            Err(_) => gn.extend(tlv(0x82, n.as_bytes())),
        }
    }
    let ext = seq(&[OID_SUBJECT_ALT_NAME, &tlv(0x04, &tlv(0x30, &gn))]);
    tlv(0xa3, &seq(&[&ext]))
}

/// The P-256 key of a seed (the first valid scalar of a counter-mode SHA-256 stream).
fn key_of(seed: &[u8; 32]) -> p256::ecdsa::SigningKey {
    use sha2::Digest;
    for i in 0u32.. {
        let mut h = sha2::Sha256::new();
        h.update(b"st-tls-cert-key");
        h.update(seed);
        h.update(i.to_le_bytes());
        if let Ok(k) = p256::ecdsa::SigningKey::from_bytes(&h.finalize()) {
            return k;
        }
    }
    unreachable!("a valid scalar comes after a few tries")
}

/// A self-signed certificate for `names` (at least one; the first is also the common name),
/// valid from `not_before` to `not_after` (seconds since 1970); rend (certificate DER, private
/// key PKCS#8 DER).
pub fn self_signed(names: &[&str], seed: &[u8; 32], not_before: u64, not_after: u64) -> Result<(Vec<u8>, Vec<u8>), String> {
    let Some(first) = names.first() else {
        return Err("certificate: no name".into());
    };
    if names.iter().any(|n| n.is_empty() || n.len() > 253) {
        return Err("certificate: bad name".into());
    }
    let key = key_of(seed);
    let point = key.verifying_key().to_sec1_point(false);
    let spki = seq(&[&seq(&[OID_EC_PUBLIC_KEY, OID_PRIME256V1]), &bit_string(point.as_bytes())]);
    let serial = {
        use sha2::Digest;
        let mut h = sha2::Sha256::new();
        h.update(b"st-tls-cert-serial");
        h.update(seed);
        let d = h.finalize();
        let mut s = [0u8; 16];
        s.copy_from_slice(&d[..16]);
        s[0] &= 0x7f;
        s[0] |= 0x40;
        s
    };
    let alg = seq(&[OID_ECDSA_SHA256]);
    let tbs = seq(&[
        &tlv(0xa0, &integer(&[2])),
        &integer(&serial),
        &alg,
        &name(first),
        &seq(&[&time(not_before), &time(not_after)]),
        &name(first),
        &spki,
        &alt_names(names),
    ]);
    let sig: p256::ecdsa::DerSignature = signature::Signer::try_sign(&key, &tbs).map_err(|_| "certificate: signing failed".to_string())?;
    let cert = seq(&[&tbs, &alg, &bit_string(sig.as_bytes())]);
    // PKCS#8: ECPrivateKey (RFC 5915) with its public key, the curve in the algorithm
    let ec = seq(&[
        &integer(&[1]),
        &tlv(0x04, &key.to_bytes()),
        &tlv(0xa1, &bit_string(point.as_bytes())),
    ]);
    let pkcs8 = seq(&[&integer(&[0]), &seq(&[OID_EC_PUBLIC_KEY, OID_PRIME256V1]), &tlv(0x04, &ec)]);
    Ok((cert, pkcs8))
}

/// PEM of DER `der` with `label` (`CERTIFICATE`, `PRIVATE KEY`).
pub fn pem(label: &str, der: &[u8]) -> String {
    const B64: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut b64 = String::new();
    for c in der.chunks(3) {
        let n = (u32::from(c[0]) << 16) | (u32::from(*c.get(1).unwrap_or(&0)) << 8) | u32::from(*c.get(2).unwrap_or(&0));
        for i in 0..4 {
            if i <= c.len() {
                b64.push(B64[((n >> (18 - 6 * i)) & 63) as usize] as char);
            } else {
                b64.push('=');
            }
        }
    }
    let mut out = format!("-----BEGIN {label}-----\n");
    for line in b64.as_bytes().chunks(64) {
        out.push_str(core::str::from_utf8(line).unwrap_or(""));
        out.push('\n');
    }
    out.push_str(&format!("-----END {label}-----\n"));
    out
}
