//! Compression LZ77 sans dépendance, pour les instantanés des répliques (plan Croquet, étape 5) :
//! un instantané fait toute la mémoire écrite d'une copie du système (≈ 26 Mo), envoyé à chaque
//! arrivant d'une session. Format (le décodeur lit des octets non fiables : chaque taille est bornée
//! par ce qui reste et par la taille annoncée, elle-même bornée par l'appelant) :
//!
//! `taille d'origine` (u64 petit-boutiste), puis des séquences : un octet de tête (4 bits forts :
//! nombre de littéraux, 4 bits faibles : longueur de la copie moins `MIN_MATCH`, 15 = suite en
//! octets 255… comme LZ4), les littéraux, puis la distance de la copie sur 3 octets (au plus 4 Mio en arrière)
//! et la suite de sa longueur. La dernière séquence n'a que des littéraux : le flot finit quand la
//! taille d'origine est atteinte. Une copie peut chevaucher ce qu'elle produit (répétition).

use crate::sys::prelude::*;

const MIN_MATCH: usize = 4;
const HASH_BITS: u32 = 18;
const WINDOW: usize = 1 << 22;
const DEPTH: usize = 8;

fn read4(b: &[u8], i: usize) -> u32 {
    u32::from_le_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]])
}

fn hash(v: u32, bits: u32) -> usize {
    (v.wrapping_mul(2_654_435_761) >> (32 - bits)) as usize
}

fn put_len(out: &mut Vec<u8>, mut n: usize) {
    while n >= 255 {
        out.push(255);
        n -= 255;
    }
    out.push(n as u8);
}

fn sequence(out: &mut Vec<u8>, lits: &[u8], dist: usize, mlen: usize) {
    let l = lits.len();
    let m = mlen.saturating_sub(MIN_MATCH);
    out.push(((l.min(15) as u8) << 4) | if mlen == 0 { 0 } else { m.min(15) as u8 });
    if l >= 15 {
        put_len(out, l - 15);
    }
    out.extend_from_slice(lits);
    if mlen > 0 {
        out.extend_from_slice(&(dist as u32).to_le_bytes()[..3]);
        if m >= 15 {
            put_len(out, m - 15);
        }
    }
}

/// Compresse `src` (déterministe : même entrée, mêmes octets). Chaîne de candidats par empreinte
/// de 4 octets (les `DEPTH` derniers), la plus longue copie gardée.
pub fn compress(src: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(src.len() / 3 + 16);
    out.extend_from_slice(&(src.len() as u64).to_le_bytes());
    // tables à la taille de l'entrée (une petite entrée n'alloue pas 17 Mo)
    let win = src.len().next_power_of_two().clamp(64, WINDOW);
    let bits = (win.trailing_zeros()).clamp(6, HASH_BITS);
    let mut head = vec![u32::MAX; 1 << bits];
    // prev[i % win] : position précédente de même empreinte
    let mut prev = vec![u32::MAX; win];
    let mask = win - 1;
    let (mut i, mut anchor) = (0usize, 0usize);
    // les derniers octets restent des littéraux (la lecture de 4 octets ne dépasse jamais)
    let limit = src.len().saturating_sub(MIN_MATCH);
    let insert = |head: &mut [u32], prev: &mut [u32], j: usize| {
        let h = hash(read4(src, j), bits);
        prev[j & mask] = head[h];
        head[h] = j as u32;
    };
    while i < limit {
        let v = read4(src, i);
        let mut cand = head[hash(v, bits)];
        let (mut best, mut best_len) = (0usize, 0usize);
        let mut depth = DEPTH;
        while cand != u32::MAX && depth > 0 {
            let c = cand as usize;
            if c >= i || i - c >= win {
                break;
            }
            if read4(src, c) == v && src.get(c + best_len) == src.get(i + best_len) {
                let mut len = MIN_MATCH;
                while i + len < src.len() && src[c + len] == src[i + len] {
                    len += 1;
                }
                if len > best_len {
                    best = c;
                    best_len = len;
                }
            }
            let p = prev[c & mask];
            if p == u32::MAX || p as usize >= c {
                break;
            }
            cand = p;
            depth -= 1;
        }
        insert(&mut head, &mut prev, i);
        if best_len >= MIN_MATCH {
            sequence(&mut out, &src[anchor..i], i - best, best_len);
            let end = i + best_len;
            let mut j = i + 1;
            while j < end.min(limit) {
                insert(&mut head, &mut prev, j);
                j += if best_len > 64 { 8 } else { 1 };
            }
            i = end;
            anchor = i;
        } else {
            i += 1;
        }
    }
    if anchor < src.len() {
        sequence(&mut out, &src[anchor..], 0, 0);
    }
    out
}

/// Taille d'origine annoncée par un flot compressé (`None` s'il est trop court).
pub fn original_len(src: &[u8]) -> Option<u64> {
    Some(u64::from_le_bytes(src.get(..8)?.try_into().ok()?))
}

/// Décompresse ; `None` pour un flot invalide ou annonçant plus de `max` octets.
pub fn decompress(src: &[u8], max: usize) -> Option<Vec<u8>> {
    let n = usize::try_from(original_len(src)?).ok()?;
    if n > max {
        return None;
    }
    // la capacité ne se fie pas à la taille annoncée (une copie ajoute au plus ≈ 255 octets par octet lu)
    let mut out = Vec::with_capacity(n.min(src.len().saturating_mul(64)));
    let mut i = 8;
    let len = |i: &mut usize, base: usize| -> Option<usize> {
        let mut n = base;
        if base == 15 {
            loop {
                let b = *src.get(*i)?;
                *i += 1;
                n = n.checked_add(b as usize)?;
                if b != 255 {
                    break;
                }
            }
        }
        Some(n)
    };
    while out.len() < n {
        let tok = *src.get(i)?;
        i += 1;
        let l = len(&mut i, (tok >> 4) as usize)?;
        let lits = src.get(i..i.checked_add(l)?)?;
        if out.len() + l > n {
            return None;
        }
        out.extend_from_slice(lits);
        i += l;
        if out.len() == n {
            break;
        }
        let d = src.get(i..i + 3)?;
        let dist = u32::from_le_bytes([d[0], d[1], d[2], 0]) as usize;
        i += 3;
        let m = len(&mut i, (tok & 15) as usize)?.checked_add(MIN_MATCH)?;
        if dist == 0 || dist > out.len() || out.len() + m > n {
            return None;
        }
        let start = out.len() - dist;
        if dist >= m {
            out.extend_from_within(start..start + m);
        } else {
            for k in 0..m {
                out.push(out[start + k]);
            }
        }
    }
    // tout lu, rien de plus
    (i == src.len()).then_some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn round(b: &[u8]) {
        let c = compress(b);
        assert_eq!(decompress(&c, b.len()).as_deref(), Some(b), "aller-retour de {} octets", b.len());
        assert_eq!(compress(b), c, "déterministe");
    }

    #[test]
    fn round_trips() {
        round(b"");
        round(b"a");
        round(b"abcd");
        round(b"abcde");
        round(&[0u8; 100_000]);
        round(&b"abcabcabcabcabcabcabcabcabcabcabcabc".repeat(50));
        let mut x = 0x9E37_79B9_7F4A_7C15u64;
        let rnd: Vec<u8> = (0..70_000)
            .map(|_| {
                x ^= x << 13;
                x ^= x >> 7;
                x ^= x << 17;
                x as u8
            })
            .collect();
        round(&rnd);
        // mots de 64 bits comme une mémoire : entiers marqués, pointeurs voisins, zéros
        let words: Vec<u8> = (0..200_000u64)
            .flat_map(|k| ((k % 97) * 2 + 1 + if k % 5 == 0 { 0x1000 * k } else { 0 }).to_le_bytes())
            .collect();
        let c = compress(&words);
        assert!(c.len() < words.len() / 2, "{} → {}", words.len(), c.len());
        round(&words);
        round(&[rnd.as_slice(), &words, &rnd].concat());
    }

    #[test]
    fn refuses_forged_input() {
        let c = compress(&b"abcabcabcabcabcabcabcabcabc".repeat(20));
        assert!(decompress(&c, 10).is_none(), "plus grand que permis");
        for cut in 0..c.len() {
            assert!(decompress(&c[..cut], 1 << 20).is_none(), "coupé à {cut}");
        }
        let mut longer = c.clone();
        longer.push(0);
        assert!(decompress(&longer, 1 << 20).is_none(), "octets en trop");
        // chaque octet changé : jamais de panique, une taille toujours bornée
        for k in 0..c.len() {
            for v in [0u8, 1, 15, 16, 255] {
                let mut f = c.clone();
                f[k] = v;
                if let Some(o) = decompress(&f, 1 << 20) {
                    assert!(o.len() <= 1 << 20);
                }
            }
        }
        // distance au-delà du début
        let mut bad = 3u64.to_le_bytes().to_vec();
        bad.extend_from_slice(&[0x10, b'a', 9, 0, 0]);
        assert!(decompress(&bad, 100).is_none());
        assert!(decompress(&u64::MAX.to_le_bytes(), usize::MAX).is_none());
    }

    /// `SNAP=fichier cargo test --release --lib lz::tests::measure -- --ignored --nocapture`
    #[test]
    #[ignore]
    fn measure() {
        let Ok(p) = std::env::var("SNAP") else { return };
        let b = std::fs::read(p).unwrap();
        let t = crate::sys::Instant::now();
        let c = compress(&b);
        let tc = t.elapsed();
        let t = crate::sys::Instant::now();
        let d = decompress(&c, b.len()).unwrap();
        println!(
            "{} → {} ({:.2}×) compression {:?} décompression {:?}",
            b.len(),
            c.len(),
            b.len() as f64 / c.len() as f64,
            tc,
            t.elapsed()
        );
        assert_eq!(d, b);
    }
}
