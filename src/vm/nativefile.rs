//! Format du fichier du code machine des régions (`<empreinte>.native`, cache du JIT de la VM :
//! `jit::native_cache_open` ; épique #137). À part du JIT : le fuzz du décodeur (cible cargo-fuzz
//! `native`) tourne sans la feature `native`. Fichier : somme SHA-256 du reste en tête, `DISK_MAGIC`,
//! nombre d'entrées, puis pour chacune clé (deux mots), alignement, âge (lancements écrits depuis son
//! dernier usage), instructions de la région (nombre puis mots), code (taille puis octets). Chaque
//! taille est bornée par ce qui reste ; le format n'a qu'une écriture.
// sans le JIT Cranelift, seuls le décodeur et l'encodeur servent (fuzz)
#![cfg_attr(not(feature = "native"), allow(dead_code))]

pub(crate) struct DiskEntry {
    pub(crate) key: (u64, u64),
    pub(crate) sig: Vec<u64>,
    pub(crate) align: u64,
    pub(crate) code: Vec<u8>,
    /// reprise ou compilée pendant ce lancement (gardée en premier à l'écriture)
    pub(crate) used: bool,
    /// lancements écrits depuis son dernier usage
    pub(crate) age: u64,
}

const DISK_MAGIC: &[u8] = b"VMNAT2\n";
/// Lancements sans usage après lesquels une région est retirée du fichier.
pub(crate) const DISK_MAX_AGE: u64 = 16;

/// Lecteur des octets d'un fichier du cache : chaque taille est bornée par ce qui reste.
struct DiskReader<'a> {
    data: &'a [u8],
    pos: usize,
}

impl<'a> DiskReader<'a> {
    fn take(&mut self, n: usize) -> Option<&'a [u8]> {
        let b = self.data.get(self.pos..self.pos.checked_add(n)?)?;
        self.pos += n;
        Some(b)
    }
    fn word(&mut self) -> Option<u64> {
        Some(u64::from_le_bytes(self.take(8)?.try_into().ok()?))
    }
    fn len(&mut self) -> Option<usize> {
        usize::try_from(self.word()?).ok()
    }
}

pub(crate) fn disk_decode(data: &[u8]) -> Option<Vec<DiskEntry>> {
    let body = data.get(32..)?;
    if crate::image::fingerprint(&[body])[..] != data[..32] {
        return None;
    }
    let mut r = DiskReader { data: body, pos: 0 };
    if r.take(DISK_MAGIC.len())? != DISK_MAGIC {
        return None;
    }
    let n = r.word()?;
    let mut v = Vec::new();
    for _ in 0..n {
        let key = (r.word()?, r.word()?);
        let align = r.word()?;
        let age = r.word()?;
        let ns = r.len()?;
        let sig = r
            .take(ns.checked_mul(8)?)?
            .as_chunks::<8>()
            .0
            .iter()
            .map(|c| u64::from_le_bytes(*c))
            .collect();
        let nc = r.len()?;
        let code = r.take(nc)?.to_vec();
        if !align.is_power_of_two() || align > 4096 || age > DISK_MAX_AGE {
            return None;
        }
        v.push(DiskEntry {
            key,
            sig,
            align,
            code,
            used: false,
            age,
        });
    }
    if r.pos != body.len() {
        return None;
    }
    Some(v)
}

/// Octets du fichier (somme en tête) pour ces entrées, dans cet ordre, avec ces âges.
pub(crate) fn disk_encode(entries: &[(&DiskEntry, u64)]) -> Vec<u8> {
    let mut body = DISK_MAGIC.to_vec();
    body.extend((entries.len() as u64).to_le_bytes());
    for (e, age) in entries {
        for w in [e.key.0, e.key.1, e.align, *age, e.sig.len() as u64] {
            body.extend(w.to_le_bytes());
        }
        e.sig.iter().for_each(|w| body.extend(w.to_le_bytes()));
        body.extend((e.code.len() as u64).to_le_bytes());
        body.extend(&e.code);
    }
    let mut data = crate::image::fingerprint(&[&body]).to_vec();
    data.extend(body);
    data
}

/// Fuzz du décodeur (cible cargo-fuzz `native`) : le nombre de régions d'un fichier valide, et ses
/// octets réécrits par l'encodeur (le format n'a qu'une écriture : ils doivent être les mêmes).
pub fn native_file_roundtrip(data: &[u8]) -> Option<(usize, Vec<u8>)> {
    let v = disk_decode(data)?;
    let order: Vec<(&DiskEntry, u64)> = v.iter().map(|e| (e, e.age)).collect();
    Some((v.len(), disk_encode(&order)))
}

/// Un fichier de deux régions pour les graines du fuzz (`tests/fuzz_seeds.rs`).
pub fn native_file_sample() -> Vec<u8> {
    let a = DiskEntry {
        key: (1, 2),
        sig: vec![7, 8, 9],
        align: 16,
        code: vec![0xc3; 5],
        used: false,
        age: 0,
    };
    let b = DiskEntry {
        key: (3, 4),
        sig: vec![],
        align: 1,
        code: vec![],
        used: false,
        age: DISK_MAX_AGE,
    };
    disk_encode(&[(&a, 0), (&b, DISK_MAX_AGE)])
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Décodeur : jamais de panique ; ce qui se décode se réécrit aux mêmes octets (fichier modifié,
    /// coupé, allongé, somme recalculée pour atteindre le décodage).
    #[test]
    fn the_decoder_survives_mutations() {
        let sample = native_file_sample();
        assert_eq!(native_file_roundtrip(&sample).map(|(n, b)| (n, b == sample)), Some((2, true)));
        let mut seed = 0x9e37_79b9_7f4a_7c15u64;
        let mut rnd = |n: usize| {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            (seed % n.max(1) as u64) as usize
        };
        let mut decoded = 0;
        for i in 0..20_000 {
            let mut d = sample.clone();
            match i % 4 {
                0 => {
                    let p = rnd(d.len());
                    d[p] = rnd(256) as u8;
                }
                1 => d.truncate(rnd(d.len())),
                2 => {
                    let p = 32 + rnd(d.len() - 32);
                    for _ in 0..rnd(4) + 1 {
                        d.insert(p, rnd(256) as u8);
                    }
                }
                _ => {
                    let p = 32 + rnd(d.len() - 32);
                    d[p] = rnd(256) as u8;
                }
            }
            // somme recalculée : le décodeur lui-même est éprouvé
            if i % 2 == 0 && d.len() >= 32 {
                let s = crate::image::fingerprint(&[&d[32..]]);
                d[..32].copy_from_slice(&s);
            }
            if let Some((_, back)) = native_file_roundtrip(&d) {
                assert_eq!(back, d);
                decoded += 1;
            }
        }
        assert!(decoded > 0);
    }
}
