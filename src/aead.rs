//! ChaCha20-Poly1305 (RFC 8439), sans dépendance : chiffrement authentifié des sessions répliquées
//! (le réflecteur ne voit que des octets opaques). Disponible avec ou sans la feature `native`
//! (page web comprise), comme `crate::sha256`. Utilisé par l'op `CRYPTO` (`seal`, `open`).

use crate::sys::prelude::*;

/// Taille de la clé, du nonce et de l'étiquette (octets).
pub const KEY: usize = 32;
pub const NONCE: usize = 12;
pub const TAG: usize = 16;

fn quarter(s: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
    s[a] = s[a].wrapping_add(s[b]);
    s[d] = (s[d] ^ s[a]).rotate_left(16);
    s[c] = s[c].wrapping_add(s[d]);
    s[b] = (s[b] ^ s[c]).rotate_left(12);
    s[a] = s[a].wrapping_add(s[b]);
    s[d] = (s[d] ^ s[a]).rotate_left(8);
    s[c] = s[c].wrapping_add(s[d]);
    s[b] = (s[b] ^ s[c]).rotate_left(7);
}

fn le32(b: &[u8]) -> u32 {
    u32::from_le_bytes([b[0], b[1], b[2], b[3]])
}

/// Un bloc de 64 octets du flot de ChaCha20 (RFC 8439, 2.3).
fn block(key: &[u8; KEY], counter: u32, nonce: &[u8; NONCE]) -> [u8; 64] {
    let mut init = [0u32; 16];
    init[0] = 0x6170_7865;
    init[1] = 0x3320_646e;
    init[2] = 0x7962_2d32;
    init[3] = 0x6b20_6574;
    for i in 0..8 {
        init[4 + i] = le32(&key[4 * i..]);
    }
    init[12] = counter;
    for i in 0..3 {
        init[13 + i] = le32(&nonce[4 * i..]);
    }
    let mut s = init;
    for _ in 0..10 {
        quarter(&mut s, 0, 4, 8, 12);
        quarter(&mut s, 1, 5, 9, 13);
        quarter(&mut s, 2, 6, 10, 14);
        quarter(&mut s, 3, 7, 11, 15);
        quarter(&mut s, 0, 5, 10, 15);
        quarter(&mut s, 1, 6, 11, 12);
        quarter(&mut s, 2, 7, 8, 13);
        quarter(&mut s, 3, 4, 9, 14);
    }
    let mut out = [0u8; 64];
    for i in 0..16 {
        out[4 * i..4 * i + 4].copy_from_slice(&s[i].wrapping_add(init[i]).to_le_bytes());
    }
    out
}

/// `data` chiffré (ou déchiffré) sur place par le flot qui commence au compteur `counter`.
fn xor_stream(key: &[u8; KEY], counter: u32, nonce: &[u8; NONCE], data: &mut [u8]) {
    for (i, chunk) in data.chunks_mut(64).enumerate() {
        let ks = block(key, counter.wrapping_add(i as u32), nonce);
        for (b, k) in chunk.iter_mut().zip(ks.iter()) {
            *b ^= k;
        }
    }
}

/// Poly1305 (RFC 8439, 2.5), en limbes de 26 bits.
fn poly1305(key: &[u8; 32], msg: &[u8]) -> [u8; TAG] {
    let r0 = le32(&key[0..]) & 0x3ff_ffff;
    let r1 = (le32(&key[3..]) >> 2) & 0x3ff_ff03;
    let r2 = (le32(&key[6..]) >> 4) & 0x3ff_c0ff;
    let r3 = (le32(&key[9..]) >> 6) & 0x3f0_3fff;
    let r4 = (le32(&key[12..]) >> 8) & 0x00f_ffff;
    let (s1, s2, s3, s4) = (r1 * 5, r2 * 5, r3 * 5, r4 * 5);
    let (mut h0, mut h1, mut h2, mut h3, mut h4) = (0u32, 0u32, 0u32, 0u32, 0u32);
    for chunk in msg.chunks(16) {
        let mut b = [0u8; 17];
        b[..chunk.len()].copy_from_slice(chunk);
        b[chunk.len()] = 1;
        let hibit = u32::from(b[16]) << 24;
        h0 += le32(&b[0..]) & 0x3ff_ffff;
        h1 += (le32(&b[3..]) >> 2) & 0x3ff_ffff;
        h2 += (le32(&b[6..]) >> 4) & 0x3ff_ffff;
        h3 += (le32(&b[9..]) >> 6) & 0x3ff_ffff;
        h4 += (le32(&b[12..]) >> 8) | hibit;
        let m = |a: u32, b: u32| u64::from(a) * u64::from(b);
        let d0 = m(h0, r0) + m(h1, s4) + m(h2, s3) + m(h3, s2) + m(h4, s1);
        let mut d1 = m(h0, r1) + m(h1, r0) + m(h2, s4) + m(h3, s3) + m(h4, s2);
        let mut d2 = m(h0, r2) + m(h1, r1) + m(h2, r0) + m(h3, s4) + m(h4, s3);
        let mut d3 = m(h0, r3) + m(h1, r2) + m(h2, r1) + m(h3, r0) + m(h4, s4);
        let mut d4 = m(h0, r4) + m(h1, r3) + m(h2, r2) + m(h3, r1) + m(h4, r0);
        let mut c = (d0 >> 26) as u32;
        h0 = d0 as u32 & 0x3ff_ffff;
        d1 += u64::from(c);
        c = (d1 >> 26) as u32;
        h1 = d1 as u32 & 0x3ff_ffff;
        d2 += u64::from(c);
        c = (d2 >> 26) as u32;
        h2 = d2 as u32 & 0x3ff_ffff;
        d3 += u64::from(c);
        c = (d3 >> 26) as u32;
        h3 = d3 as u32 & 0x3ff_ffff;
        d4 += u64::from(c);
        c = (d4 >> 26) as u32;
        h4 = d4 as u32 & 0x3ff_ffff;
        h0 += c * 5;
        c = h0 >> 26;
        h0 &= 0x3ff_ffff;
        h1 += c;
    }
    // réduction complète modulo 2^130 - 5
    let mut c = h1 >> 26;
    h1 &= 0x3ff_ffff;
    h2 += c;
    c = h2 >> 26;
    h2 &= 0x3ff_ffff;
    h3 += c;
    c = h3 >> 26;
    h3 &= 0x3ff_ffff;
    h4 += c;
    c = h4 >> 26;
    h4 &= 0x3ff_ffff;
    h0 += c * 5;
    c = h0 >> 26;
    h0 &= 0x3ff_ffff;
    h1 += c;
    let mut g0 = h0.wrapping_add(5);
    c = g0 >> 26;
    g0 &= 0x3ff_ffff;
    let mut g1 = h1.wrapping_add(c);
    c = g1 >> 26;
    g1 &= 0x3ff_ffff;
    let mut g2 = h2.wrapping_add(c);
    c = g2 >> 26;
    g2 &= 0x3ff_ffff;
    let mut g3 = h3.wrapping_add(c);
    c = g3 >> 26;
    g3 &= 0x3ff_ffff;
    let g4 = h4.wrapping_add(c).wrapping_sub(1 << 26);
    // g4 négatif (bit de poids fort) : h < p, garder h ; sinon g = h - p
    let mask = (g4 >> 31).wrapping_sub(1);
    let (h0, h1, h2, h3, h4) = (
        (h0 & !mask) | (g0 & mask),
        (h1 & !mask) | (g1 & mask),
        (h2 & !mask) | (g2 & mask),
        (h3 & !mask) | (g3 & mask),
        (h4 & !mask) | (g4 & mask),
    );
    let f0 = h0 | (h1 << 26);
    let f1 = (h1 >> 6) | (h2 << 20);
    let f2 = (h2 >> 12) | (h3 << 14);
    let f3 = (h3 >> 18) | (h4 << 8);
    let mut out = [0u8; TAG];
    let mut carry = 0u64;
    for (i, f) in [f0, f1, f2, f3].into_iter().enumerate() {
        let v = u64::from(f) + u64::from(le32(&key[16 + 4 * i..])) + carry;
        out[4 * i..4 * i + 4].copy_from_slice(&(v as u32).to_le_bytes());
        carry = v >> 32;
    }
    out
}

fn tag(key: &[u8; KEY], nonce: &[u8; NONCE], aad: &[u8], ct: &[u8]) -> [u8; TAG] {
    let otk = block(key, 0, nonce);
    let mut mac = Vec::with_capacity(aad.len() + ct.len() + 48);
    let pad = |v: &mut Vec<u8>| v.resize(v.len().div_ceil(16) * 16, 0);
    mac.extend_from_slice(aad);
    pad(&mut mac);
    mac.extend_from_slice(ct);
    pad(&mut mac);
    mac.extend_from_slice(&(aad.len() as u64).to_le_bytes());
    mac.extend_from_slice(&(ct.len() as u64).to_le_bytes());
    let mut k = [0u8; 32];
    k.copy_from_slice(&otk[..32]);
    poly1305(&k, &mac)
}

/// Chiffré suivi de l'étiquette.
pub fn seal(key: &[u8; KEY], nonce: &[u8; NONCE], aad: &[u8], plain: &[u8]) -> Vec<u8> {
    let mut out = plain.to_vec();
    xor_stream(key, 1, nonce, &mut out);
    let t = tag(key, nonce, aad, &out);
    out.extend_from_slice(&t);
    out
}

/// Le clair, ou `None` si l'étiquette ne correspond pas (comparaison en temps constant).
pub fn open(key: &[u8; KEY], nonce: &[u8; NONCE], aad: &[u8], sealed: &[u8]) -> Option<Vec<u8>> {
    let n = sealed.len().checked_sub(TAG)?;
    let (ct, t) = sealed.split_at(n);
    let expect = tag(key, nonce, aad, ct);
    let diff = expect.iter().zip(t).fold(0u8, |d, (a, b)| d | (a ^ b));
    if diff != 0 {
        return None;
    }
    let mut out = ct.to_vec();
    xor_stream(key, 1, nonce, &mut out);
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn unhex(s: &str) -> Vec<u8> {
        let s: String = s.chars().filter(|c| c.is_ascii_hexdigit()).collect();
        (0..s.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
            .collect()
    }

    #[test]
    fn chacha20_block_rfc8439() {
        // RFC 8439, 2.3.2
        let key: [u8; 32] = core::array::from_fn(|i| i as u8);
        let nonce = [0, 0, 0, 9, 0, 0, 0, 0x4a, 0, 0, 0, 0];
        let b = block(&key, 1, &nonce);
        assert_eq!(&b[..16], &unhex("10f1e7e4d13b5915500fdd1fa32071c4")[..]);
    }

    #[test]
    fn poly1305_rfc8439() {
        // RFC 8439, 2.5.2
        let k = unhex("85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b");
        let mut key = [0u8; 32];
        key.copy_from_slice(&k);
        assert_eq!(
            poly1305(&key, b"Cryptographic Forum Research Group").to_vec(),
            unhex("a8061dc1305136c6c22b8baf0c0127a9")
        );
    }

    #[test]
    fn aead_rfc8439() {
        // RFC 8439, 2.8.2
        let plain = b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
        let aad = unhex("50515253c0c1c2c3c4c5c6c7");
        let key: [u8; 32] = core::array::from_fn(|i| 0x80 + i as u8);
        let mut nonce = [0u8; 12];
        nonce.copy_from_slice(&unhex("070000004041424344454647"));
        let s = seal(&key, &nonce, &aad, plain);
        assert_eq!(&s[..16], &unhex("d31a8d34648e60db7b86afbc53ef7ec2")[..]);
        assert_eq!(&s[s.len() - 16..], &unhex("1ae10b594f09e26a7e902ecbd0600691")[..]);
        assert_eq!(open(&key, &nonce, &aad, &s).as_deref(), Some(&plain[..]));
        // un bit changé, une autre donnée associée, trop court : refusé
        let mut bad = s.clone();
        bad[3] ^= 1;
        assert_eq!(open(&key, &nonce, &aad, &bad), None);
        assert_eq!(open(&key, &nonce, b"", &s), None);
        assert_eq!(open(&key, &nonce, &aad, &s[..10]), None);
        // vide
        let e = seal(&key, &nonce, b"", b"");
        assert_eq!(e.len(), TAG);
        assert_eq!(open(&key, &nonce, b"", &e), Some(Vec::new()));
    }
}
