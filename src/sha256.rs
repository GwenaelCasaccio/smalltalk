//! SHA-256, HMAC-SHA-256 et PBKDF2-HMAC-SHA-256 en Rust pur (FIPS 180-4, RFC 2104, RFC 8018).
//! Avec la feature `native`, `digest` et `pbkdf2` passent par ring (plus rapide) ; sans elle
//! (wasm32), par ce code. Les deux donnent les mêmes octets (test).

const K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be,
    0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa,
    0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85,
    0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
    0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f,
    0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

const H0: [u32; 8] = [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
];

/// État d'un calcul incrémental.
#[derive(Clone)]
pub struct Sha256 {
    h: [u32; 8],
    buf: [u8; 64],
    n: usize,
    len: u64,
}

impl Default for Sha256 {
    fn default() -> Self {
        Sha256 {
            h: H0,
            buf: [0; 64],
            n: 0,
            len: 0,
        }
    }
}

impl Sha256 {
    fn block(&mut self, b: &[u8; 64]) {
        let mut w = [0u32; 64];
        for i in 0..16 {
            w[i] = u32::from_be_bytes([b[4 * i], b[4 * i + 1], b[4 * i + 2], b[4 * i + 3]]);
        }
        for i in 16..64 {
            let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
            let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16].wrapping_add(s0).wrapping_add(w[i - 7]).wrapping_add(s1);
        }
        let [mut a, mut bb, mut c, mut d, mut e, mut f, mut g, mut h] = self.h;
        for i in 0..64 {
            let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let ch = (e & f) ^ (!e & g);
            let t1 = h.wrapping_add(s1).wrapping_add(ch).wrapping_add(K[i]).wrapping_add(w[i]);
            let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let maj = (a & bb) ^ (a & c) ^ (bb & c);
            let t2 = s0.wrapping_add(maj);
            h = g;
            g = f;
            f = e;
            e = d.wrapping_add(t1);
            d = c;
            c = bb;
            bb = a;
            a = t1.wrapping_add(t2);
        }
        for (x, y) in self.h.iter_mut().zip([a, bb, c, d, e, f, g, h]) {
            *x = x.wrapping_add(y);
        }
    }

    pub fn update(&mut self, mut data: &[u8]) {
        self.len += data.len() as u64;
        if self.n > 0 {
            let k = (64 - self.n).min(data.len());
            self.buf[self.n..self.n + k].copy_from_slice(&data[..k]);
            self.n += k;
            data = &data[k..];
            if self.n < 64 {
                return;
            }
            let b = self.buf;
            self.block(&b);
            self.n = 0;
        }
        while data.len() >= 64 {
            let mut b = [0u8; 64];
            b.copy_from_slice(&data[..64]);
            self.block(&b);
            data = &data[64..];
        }
        self.buf[..data.len()].copy_from_slice(data);
        self.n = data.len();
    }

    pub fn finish(mut self) -> [u8; 32] {
        let bits = self.len.wrapping_mul(8);
        self.update(&[0x80]);
        while self.n != 56 {
            self.update(&[0]);
        }
        let b = self.buf;
        let mut last = b;
        last[56..].copy_from_slice(&bits.to_be_bytes());
        self.block(&last);
        let mut out = [0u8; 32];
        for (i, x) in self.h.iter().enumerate() {
            out[4 * i..4 * i + 4].copy_from_slice(&x.to_be_bytes());
        }
        out
    }
}

/// SHA-256 de `data` (Rust pur).
pub fn digest_pure(data: &[u8]) -> [u8; 32] {
    let mut s = Sha256::default();
    s.update(data);
    s.finish()
}

/// HMAC-SHA-256, clés préparées : états après le bloc intérieur et le bloc extérieur.
fn hmac_states(key: &[u8]) -> (Sha256, Sha256) {
    let mut k = [0u8; 64];
    if key.len() > 64 {
        k[..32].copy_from_slice(&digest_pure(key));
    } else {
        k[..key.len()].copy_from_slice(key);
    }
    let mut inner = Sha256::default();
    let mut outer = Sha256::default();
    inner.update(&k.map(|b| b ^ 0x36));
    outer.update(&k.map(|b| b ^ 0x5c));
    (inner, outer)
}

fn hmac_with(states: &(Sha256, Sha256), data: &[u8]) -> [u8; 32] {
    let mut i = states.0.clone();
    i.update(data);
    let mut o = states.1.clone();
    o.update(&i.finish());
    o.finish()
}

/// PBKDF2-HMAC-SHA-256 (Rust pur), une clé de 32 octets.
pub fn pbkdf2_pure(password: &[u8], salt: &[u8], iterations: u32) -> [u8; 32] {
    let st = hmac_states(password);
    let mut s = salt.to_vec();
    s.extend_from_slice(&1u32.to_be_bytes());
    let mut u = hmac_with(&st, &s);
    let mut t = u;
    for _ in 1..iterations {
        u = hmac_with(&st, &u);
        for (x, y) in t.iter_mut().zip(u) {
            *x ^= y;
        }
    }
    t
}

/// Calcul incrémental (ring avec la feature `native`, sinon Rust pur).
#[cfg_attr(not(feature = "native"), derive(Default))]
pub struct Hasher {
    #[cfg(feature = "native")]
    ctx: ring::digest::Context,
    #[cfg(not(feature = "native"))]
    ctx: Sha256,
}

#[cfg(feature = "native")]
impl Default for Hasher {
    fn default() -> Self {
        Hasher {
            ctx: ring::digest::Context::new(&ring::digest::SHA256),
        }
    }
}

impl Hasher {
    pub fn update(&mut self, data: &[u8]) {
        self.ctx.update(data);
    }
    pub fn finish(self) -> [u8; 32] {
        #[cfg(feature = "native")]
        {
            let mut out = [0u8; 32];
            out.copy_from_slice(self.ctx.finish().as_ref());
            out
        }
        #[cfg(not(feature = "native"))]
        self.ctx.finish()
    }
}

/// SHA-256 de `data`.
pub fn digest(data: &[u8]) -> [u8; 32] {
    #[cfg(feature = "native")]
    {
        let d = ring::digest::digest(&ring::digest::SHA256, data);
        let mut out = [0u8; 32];
        out.copy_from_slice(d.as_ref());
        out
    }
    #[cfg(not(feature = "native"))]
    digest_pure(data)
}

/// PBKDF2-HMAC-SHA-256 (`iterations` > 0), une clé de 32 octets.
pub fn pbkdf2(password: &[u8], salt: &[u8], iterations: u32) -> [u8; 32] {
    #[cfg(feature = "native")]
    {
        let mut out = [0u8; 32];
        let n = core::num::NonZeroU32::new(iterations.max(1)).unwrap();
        ring::pbkdf2::derive(ring::pbkdf2::PBKDF2_HMAC_SHA256, n, salt, password, &mut out);
        out
    }
    #[cfg(not(feature = "native"))]
    pbkdf2_pure(password, salt, iterations.max(1))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(b: &[u8]) -> String {
        b.iter().map(|x| format!("{x:02x}")).collect()
    }

    #[test]
    fn known_vectors() {
        assert_eq!(
            hex(&digest_pure(b"")),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        );
        assert_eq!(
            hex(&digest_pure(b"abc")),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
        let long = b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq";
        assert_eq!(
            hex(&digest_pure(long)),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        );
        // RFC 7914 §11 (PBKDF2-HMAC-SHA-256, P = "passwd", S = "salt", c = 1)
        assert_eq!(
            hex(&pbkdf2_pure(b"passwd", b"salt", 1)),
            "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc"
        );
    }

    #[test]
    fn pure_code_matches_the_native_one() {
        let mut data = Vec::new();
        for n in 0..300usize {
            assert_eq!(digest_pure(&data), digest(&data), "{n} octets");
            data.push((n * 7 + 3) as u8);
        }
        for iters in [1, 2, 17, 1000] {
            let key: Vec<u8> = (0..(iters % 90) as u8).collect();
            assert_eq!(pbkdf2_pure(&key, b"un sel", iters), pbkdf2(&key, b"un sel", iters));
        }
    }
}
