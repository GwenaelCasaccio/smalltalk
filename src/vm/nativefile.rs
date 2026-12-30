//! Format du fichier du code machine des régions (`<empreinte>.native`, cache du JIT de la VM :
//! `jit::native_cache_open` ; épique #137). À part du JIT : le fuzz du décodeur (cible cargo-fuzz
//! `native`) tourne sans la feature `native`.
//!
//! Fichier (`VMNAT3`, #132) : un en-tête vérifié à l'ouverture, puis les données des régions, lues à la
//! demande (le fichier est projeté en mémoire) et vérifiées chacune au moment de servir. Ouvrir un
//! fichier de 60 Mo ne coûte que son en-tête.
//! - somme SHA-256 de l'en-tête (de `DISK_MAGIC` à la fin de l'index) ;
//! - `DISK_MAGIC`, nombre d'entrées ;
//! - index : pour chaque entrée, clé (deux mots), alignement, âge (lancements écrits depuis son
//!   dernier usage), nombre de mots des instructions, taille du code, somme SHA-256 de ses données ;
//! - données, dans l'ordre de l'index : instructions de la région (mots), puis code.
//!
//! Chaque taille est bornée par ce qui reste ; les données sont exactement à la suite les unes des
//! autres (le format n'a qu'une écriture).

// sans le JIT Cranelift, seuls le décodeur et l'encodeur servent (fuzz)
#![cfg_attr(not(feature = "native"), allow(dead_code))]

use crate::sys::prelude::*;

const DISK_MAGIC: &[u8] = b"VMNAT3\n";
/// Lancements sans usage après lesquels une région est retirée du fichier.
pub(crate) const DISK_MAX_AGE: u64 = 16;
/// Octets d'une entrée de l'index.
const SLOT_BYTES: usize = 6 * 8 + 32;

/// Une région du fichier : sa place dans les octets du fichier (`off` : début de ses instructions).
#[derive(Clone)]
pub(crate) struct Slot {
    pub(crate) key: (u64, u64),
    pub(crate) align: u64,
    pub(crate) age: u64,
    pub(crate) nsig: usize,
    pub(crate) ncode: usize,
    pub(crate) hash: [u8; 32],
    pub(crate) off: usize,
}

impl Slot {
    /// Instructions de la région (octets : mots en petit-boutiste).
    pub(crate) fn sig<'a>(&self, data: &'a [u8]) -> &'a [u8] {
        &data[self.off..self.off + 8 * self.nsig]
    }
    pub(crate) fn code<'a>(&self, data: &'a [u8]) -> &'a [u8] {
        let c = self.off + 8 * self.nsig;
        &data[c..c + self.ncode]
    }
    /// Ses données sont celles que l'index annonce (somme comparée).
    pub(crate) fn verify(&self, data: &[u8]) -> bool {
        crate::image::fingerprint(&[self.sig(data), self.code(data)]) == self.hash
    }
}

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

/// Index d'un fichier : l'en-tête est vérifié, chaque région tient dans le fichier et elles se
/// suivent exactement jusqu'à sa fin ; leurs données ne sont pas lues (voir `Slot::verify`).
pub(crate) fn disk_index(data: &[u8]) -> Option<Vec<Slot>> {
    let mut r = DiskReader { data, pos: 32 };
    if r.take(DISK_MAGIC.len())? != DISK_MAGIC {
        return None;
    }
    let n = r.len()?;
    // l'index entier doit tenir dans ce qui reste
    if n.checked_mul(SLOT_BYTES)? > data.len() - r.pos {
        return None;
    }
    let mut v = Vec::with_capacity(n);
    for _ in 0..n {
        let key = (r.word()?, r.word()?);
        let align = r.word()?;
        let age = r.word()?;
        let nsig = r.len()?;
        let ncode = r.len()?;
        let hash: [u8; 32] = r.take(32)?.try_into().ok()?;
        if !align.is_power_of_two() || align > 4096 || age > DISK_MAX_AGE {
            return None;
        }
        v.push(Slot {
            key,
            align,
            age,
            nsig,
            ncode,
            hash,
            off: 0,
        });
    }
    if crate::image::fingerprint(&[&data[32..r.pos]])[..] != data[..32] {
        return None;
    }
    let mut off = r.pos;
    for s in &mut v {
        s.off = off;
        off = off.checked_add(s.nsig.checked_mul(8)?)?.checked_add(s.ncode)?;
        if off > data.len() {
            return None;
        }
    }
    (off == data.len()).then_some(v)
}

/// Une région à écrire : instructions (octets) et code.
pub(crate) struct Out<'a> {
    pub(crate) key: (u64, u64),
    pub(crate) align: u64,
    pub(crate) age: u64,
    pub(crate) sig: &'a [u8],
    pub(crate) code: &'a [u8],
    /// somme de ses données si elle vient d'un fichier (gardée telle quelle : une région abîmée le
    /// reste) ; calculée sinon
    pub(crate) hash: Option<[u8; 32]>,
}

/// Octets du fichier pour ces régions, dans cet ordre.
pub(crate) fn disk_encode(entries: &[Out]) -> Vec<u8> {
    let mut head = DISK_MAGIC.to_vec();
    head.extend((entries.len() as u64).to_le_bytes());
    for e in entries {
        for w in [e.key.0, e.key.1, e.align, e.age, (e.sig.len() / 8) as u64, e.code.len() as u64] {
            head.extend(w.to_le_bytes());
        }
        head.extend(e.hash.unwrap_or_else(|| crate::image::fingerprint(&[e.sig, e.code])));
    }
    let mut data = crate::image::fingerprint(&[&head]).to_vec();
    data.extend(head);
    for e in entries {
        data.extend(e.sig);
        data.extend(e.code);
    }
    data
}

/// Instructions d'une région en octets (mots en petit-boutiste).
pub(crate) fn sig_bytes(sig: &[u64]) -> Vec<u8> {
    sig.iter().flat_map(|w| w.to_le_bytes()).collect()
}

/// Les octets `b` (mots en petit-boutiste) sont ces instructions.
pub(crate) fn sig_eq(b: &[u8], sig: &[u64]) -> bool {
    b.len() == 8 * sig.len() && b.as_chunks::<8>().0.iter().zip(sig).all(|(c, w)| u64::from_le_bytes(*c) == *w)
}

/// Fuzz du décodeur (cible cargo-fuzz `native`) : pour un fichier dont l'index et toutes les régions
/// se vérifient, le nombre de régions et ses octets réécrits par l'encodeur (le format n'a qu'une
/// écriture : ils doivent être les mêmes).
pub fn native_file_roundtrip(data: &[u8]) -> Option<(usize, Vec<u8>)> {
    let v = disk_index(data)?;
    if !v.iter().all(|s| s.verify(data)) {
        return None;
    }
    let out: Vec<Out> = v
        .iter()
        .map(|s| Out {
            key: s.key,
            align: s.align,
            age: s.age,
            sig: s.sig(data),
            code: s.code(data),
            hash: Some(s.hash),
        })
        .collect();
    Some((v.len(), disk_encode(&out)))
}

/// Un fichier de deux régions pour les graines du fuzz (`tests/fuzz_seeds.rs`).
pub fn native_file_sample() -> Vec<u8> {
    let sig = sig_bytes(&[7, 8, 9]);
    disk_encode(&[
        Out {
            key: (1, 2),
            align: 16,
            age: 0,
            sig: &sig,
            code: &[0xc3; 5],
            hash: None,
        },
        Out {
            key: (3, 4),
            align: 1,
            age: DISK_MAX_AGE,
            sig: &[],
            code: &[],
            hash: None,
        },
    ])
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Décodeur : jamais de panique ; ce qui se décode se réécrit aux mêmes octets (fichier modifié,
    /// coupé, allongé ; somme de l'en-tête recalculée pour atteindre le décodage, et somme d'une
    /// région pour atteindre sa vérification).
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
        let mut indexed = 0;
        for i in 0..20_000 {
            let mut d = sample.clone();
            match i % 3 {
                0 => {
                    let p = 32 + rnd(d.len() - 32);
                    d[p] = rnd(256) as u8;
                }
                1 => d.truncate(rnd(d.len())),
                _ => {
                    let p = 32 + rnd(d.len() - 32);
                    for _ in 0..rnd(4) + 1 {
                        d.insert(p, rnd(256) as u8);
                    }
                }
            }
            // somme de l'en-tête recalculée (sur la partie qui serait l'en-tête si le nombre
            // d'entrées lu est le bon) : le décodeur lui-même est éprouvé
            if i % 2 == 0 && d.len() >= 32 + 15 {
                let n = u64::from_le_bytes(d[39..47].try_into().unwrap()) as usize;
                let end = 47usize.saturating_add(n.saturating_mul(SLOT_BYTES));
                if end <= d.len() {
                    let s = crate::image::fingerprint(&[&d[32..end]]);
                    d[..32].copy_from_slice(&s);
                }
            }
            if let Some(v) = disk_index(&d) {
                indexed += 1;
                for s in &v {
                    let _ = s.verify(&d);
                }
            }
            if let Some((_, back)) = native_file_roundtrip(&d) {
                assert_eq!(back, d);
                decoded += 1;
            }
        }
        assert!(decoded > 0 && indexed > decoded, "{decoded} {indexed}");
    }
}
