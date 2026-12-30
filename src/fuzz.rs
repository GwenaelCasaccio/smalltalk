//! Fuzzer guidé par la couverture (plan du fuzz, partie A) : pour le code exécuté dans la VM (Wire,
//! base objet, parser Smalltalk, plans), la couverture est celle du code Lisp parcouru par
//! l'interpréteur (`ip`, feature `fuzz` : `Vm::set_fuzz`) et des bytecodes Smalltalk exécutés (table
//! d'aiguillage relayée, `st/59-fuzz.lisp`) ; libFuzzer ne verrait que les branches de
//! l'interpréteur Rust, les mêmes pour tout le code Lisp.
//!
//! Le moteur est indépendant de la VM : une file d'entrées qui ont apporté une couverture neuve
//! (transitions `(précédent, courant)` dans une table de 64 Ko, comptes rangés par classes comme AFL),
//! des mutations (bits, octets, valeurs limites, blocs, collage de deux entrées, dictionnaire du
//! format, varints LEB128), une graine fixe (campagne rejouable), la minimisation d'une entrée qui
//! fait échouer.

use crate::sys::prelude::*;

/// Ce que l'hôte fait d'un `Event` (`Vm::set_fuzz`) : l'entrée suivante, ou None.
pub type Hook = Box<dyn FnMut(Event) -> Option<Vec<u8>> + Send>;

/// Ce que la VM signale à l'hôte par l'op `FUZZ_NEXT` (`Vm::set_fuzz`).
pub enum Event<'a> {
    /// une entrée de départ fournie par le programme (encodée par le vrai code)
    Seed(&'a [u8]),
    /// l'entrée en cours est finie : constat (vide = rien) et couverture
    Done { verdict: &'a [u8], map: &'a [u8] },
}

/// Taille de la table de couverture (transitions).
pub const MAP_SIZE: usize = 1 << 16;

/// Générateur pseudo-aléatoire (xorshift64*) : déterministe pour une graine donnée.
#[derive(Clone)]
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Rng {
        Rng(seed.max(1))
    }
    pub fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }
    /// Entier dans `0..n` (n > 0).
    pub fn below(&mut self, n: usize) -> usize {
        (self.next_u64() % n as u64) as usize
    }
    pub fn chance(&mut self, k: usize) -> bool {
        self.below(k) == 0
    }
}

/// Couverture d'une exécution : transitions entre adresses (`ip` du Lisp, adresses des bytecodes),
/// restreintes à des plages (vide : tout).
pub struct Coverage {
    pub map: Vec<u8>,
    prev: u64,
    ranges: Vec<(u64, u64)>,
}

impl Default for Coverage {
    fn default() -> Self {
        Coverage::new(Vec::new())
    }
}

impl Coverage {
    /// `ranges` : plages `[début, fin)` comptées (triées ici) ; vide = toutes les adresses.
    pub fn new(mut ranges: Vec<(u64, u64)>) -> Coverage {
        ranges.sort_unstable();
        Coverage {
            map: vec![0; MAP_SIZE],
            prev: 0,
            ranges,
        }
    }
    #[inline]
    pub fn hit(&mut self, at: u64) {
        if !self.ranges.is_empty() {
            let i = self.ranges.partition_point(|r| r.0 <= at);
            if i == 0 || at >= self.ranges[i - 1].1 {
                return;
            }
        }
        let k = ((self.prev << 1) ^ at) as usize & (MAP_SIZE - 1);
        self.map[k] = self.map[k].saturating_add(1);
        self.prev = at;
    }
    /// Table de l'exécution finie, remise à zéro pour la suivante.
    pub fn take(&mut self) -> Vec<u8> {
        self.prev = 0;
        core::mem::replace(&mut self.map, vec![0; MAP_SIZE])
    }
}

/// Classe d'un compte (AFL) : 1, 2, 3, 4-7, 8-15, 16-31, 32-127, 128+ → un bit.
fn bucket(n: u8) -> u8 {
    match n {
        0 => 0,
        1 => 1,
        2 => 2,
        3 => 4,
        4..=7 => 8,
        8..=15 => 16,
        16..=31 => 32,
        32..=127 => 64,
        _ => 128,
    }
}

/// Une entrée qui fait échouer : le texte du constat (oracle, erreur de la VM, boucle sans fin) et
/// l'entrée (minimisée si possible).
#[derive(Clone, Debug)]
pub struct Finding {
    pub kind: String,
    pub message: String,
    pub input: Vec<u8>,
}

/// Réglages d'une campagne.
#[derive(Clone)]
pub struct Config {
    pub seed: u64,
    /// au plus autant d'octets par entrée
    pub max_len: usize,
    /// mots du format (magies, opcodes, mots-clés) : insérés ou écrits par les mutations
    pub dictionary: Vec<Vec<u8>>,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            seed: 1,
            max_len: 4096,
            dictionary: Vec::new(),
        }
    }
}

const INTERESTING: [i64; 14] = [
    0,
    1,
    -1,
    2,
    127,
    128,
    255,
    256,
    32767,
    65535,
    0x7fff_ffff,
    -0x8000_0000,
    (1 << 62) - 1,
    i64::MIN,
];

/// Moteur : file d'entrées, couverture vue, constats.
pub struct Engine {
    pub cfg: Config,
    rng: Rng,
    pub corpus: Vec<Vec<u8>>,
    seen: Vec<u8>,
    pub findings: Vec<Finding>,
    pub execs: u64,
    /// entrées de départ pas encore exécutées
    pending: Vec<Vec<u8>>,
}

impl Engine {
    pub fn new(cfg: Config, seeds: Vec<Vec<u8>>) -> Engine {
        let rng = Rng::new(cfg.seed);
        let mut pending = seeds;
        pending.reverse();
        if pending.is_empty() {
            pending.push(Vec::new());
        }
        Engine {
            cfg,
            rng,
            corpus: Vec::new(),
            seen: vec![0; MAP_SIZE],
            findings: Vec::new(),
            execs: 0,
            pending,
        }
    }

    /// Tient compte de l'exécution de `input` (sa couverture) ; vrai si elle apporte du neuf (elle
    /// rejoint alors la file).
    pub fn observe(&mut self, input: &[u8], map: &[u8]) -> bool {
        self.execs += 1;
        let mut new = false;
        for (i, &n) in map.iter().enumerate() {
            let b = bucket(n);
            if b & !self.seen[i] != 0 {
                self.seen[i] |= b;
                new = true;
            }
        }
        if new {
            self.corpus.push(input.to_vec());
        }
        new
    }

    /// Transitions vues (statistiques).
    pub fn coverage(&self) -> usize {
        self.seen.iter().filter(|&&b| b != 0).count()
    }

    pub fn note(&mut self, kind: &str, message: &str, input: &[u8]) {
        self.findings.push(Finding {
            kind: kind.to_string(),
            message: message.to_string(),
            input: input.to_vec(),
        });
    }

    /// Entrée de départ supplémentaire (exécutée avant les mutations).
    pub fn add_seed(&mut self, s: &[u8]) {
        self.pending.insert(0, s.to_vec());
    }

    /// Entrée suivante : d'abord les entrées de départ, puis une entrée de la file mutée.
    pub fn next_input(&mut self) -> Vec<u8> {
        if let Some(s) = self.pending.pop() {
            return s;
        }
        let base = if self.corpus.is_empty() {
            Vec::new()
        } else {
            // les plus récentes un peu plus souvent
            let n = self.corpus.len();
            let i = if self.rng.chance(2) {
                n - 1 - self.rng.below(n.min(16))
            } else {
                self.rng.below(n)
            };
            self.corpus[i].clone()
        };
        let mut d = base;
        let k = 1 << self.rng.below(4);
        for _ in 0..k {
            self.mutate(&mut d);
        }
        d.truncate(self.cfg.max_len);
        d
    }

    fn mutate(&mut self, d: &mut Vec<u8>) {
        let r = &mut self.rng;
        let len = d.len();
        match r.below(12) {
            0 if len > 0 => {
                let i = r.below(len);
                d[i] ^= 1 << r.below(8);
            }
            1 if len > 0 => {
                let i = r.below(len);
                d[i] = r.next_u64() as u8;
            }
            2 if len > 0 => {
                let i = r.below(len);
                d[i] = d[i].wrapping_add((r.below(35) as u8).wrapping_sub(17));
            }
            3 if len > 0 => {
                // valeur limite sur 1, 2, 4 ou 8 octets (petit-boutiste)
                let v = INTERESTING[r.below(INTERESTING.len())].to_le_bytes();
                let w = 1 << r.below(4);
                let i = r.below(len);
                let n = w.min(len - i);
                d[i..i + n].copy_from_slice(&v[..n]);
            }
            4 if len > 1 => {
                // retirer un bloc
                let i = r.below(len);
                let n = 1 + r.below((len - i).min(32));
                d.drain(i..i + n);
            }
            5 if len > 0 => {
                // recopier un bloc ailleurs
                let i = r.below(len);
                let n = 1 + r.below((len - i).min(32));
                let blk: Vec<u8> = d[i..i + n].to_vec();
                let at = r.below(len + 1);
                d.splice(at..at, blk);
            }
            6 => {
                let at = r.below(len + 1);
                let n = 1 + r.below(8);
                let blk: Vec<u8> = (0..n).map(|_| r.next_u64() as u8).collect();
                d.splice(at..at, blk);
            }
            7 if !self.corpus.is_empty() => {
                // collage : début de celle-ci, fin d'une autre
                let other = &self.corpus[r.below(self.corpus.len())];
                let a = r.below(len + 1);
                let b = r.below(other.len() + 1);
                d.truncate(a);
                d.extend_from_slice(&other[b..]);
            }
            8 | 9 if !self.cfg.dictionary.is_empty() => {
                let w = self.cfg.dictionary[r.below(self.cfg.dictionary.len())].clone();
                let at = r.below(len + 1);
                if r.chance(2) || at + w.len() > len {
                    d.splice(at..at, w);
                } else {
                    d[at..at + w.len()].copy_from_slice(&w);
                }
            }
            10 if len > 0 => {
                // varint LEB128 : remplacer celui qui commence ici par une autre valeur
                let i = r.below(len);
                let mut j = i;
                while j < len && d[j] & 0x80 != 0 {
                    j += 1;
                }
                let end = (j + 1).min(len);
                let v: u64 = match r.below(4) {
                    0 => r.below(130) as u64,
                    1 => r.next_u64() >> r.below(64),
                    2 => u64::MAX,
                    _ => (1 << (7 * (1 + r.below(9)))) - 1,
                };
                d.splice(i..end, leb128(v));
            }
            _ => {
                let at = r.below(len + 1);
                d.insert(at, r.next_u64() as u8);
            }
        }
    }
}

/// Écriture LEB128 non signée.
pub fn leb128(mut v: u64) -> Vec<u8> {
    let mut out = Vec::new();
    loop {
        let b = (v & 0x7f) as u8;
        v >>= 7;
        if v == 0 {
            out.push(b);
            return out;
        }
        out.push(b | 0x80);
    }
}

/// Minimise `input` tant que `fails` reste vrai : retire des blocs de plus en plus petits, puis
/// simplifie les octets (vers 0). `fails` est appelé au plus `budget` fois.
pub fn minimize(input: &[u8], budget: usize, mut fails: impl FnMut(&[u8]) -> bool) -> Vec<u8> {
    let mut cur = input.to_vec();
    let mut calls = 0;
    let mut chunk = cur.len().max(1) / 2;
    while chunk >= 1 && calls < budget {
        let mut i = 0;
        let mut removed = false;
        while i < cur.len() && calls < budget {
            let end = (i + chunk).min(cur.len());
            let mut cand = cur[..i].to_vec();
            cand.extend_from_slice(&cur[end..]);
            calls += 1;
            if fails(&cand) {
                cur = cand;
                removed = true;
            } else {
                i += chunk;
            }
        }
        if !removed {
            chunk /= 2;
        }
    }
    let mut i = 0;
    while i < cur.len() && calls < budget {
        if cur[i] != 0 {
            let mut cand = cur.clone();
            cand[i] = 0;
            calls += 1;
            if fails(&cand) {
                cur = cand;
            }
        }
        i += 1;
    }
    cur
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_rng_is_deterministic() {
        let mut a = Rng::new(7);
        let mut b = Rng::new(7);
        assert!((0..100).all(|_| a.next_u64() == b.next_u64()));
    }

    #[test]
    fn coverage_counts_transitions_in_ranges() {
        let mut c = Coverage::new(vec![(10, 20)]);
        c.hit(5);
        c.hit(12);
        c.hit(13);
        c.hit(25);
        let m = c.take();
        assert_eq!(m.iter().filter(|&&n| n > 0).count(), 2);
        assert!(c.take().iter().all(|&n| n == 0));
    }

    #[test]
    fn new_coverage_and_buckets_are_kept() {
        let mut e = Engine::new(Config::default(), vec![]);
        let mut m = vec![0u8; MAP_SIZE];
        m[3] = 1;
        assert!(e.observe(b"a", &m));
        assert!(!e.observe(b"b", &m));
        m[3] = 5;
        assert!(e.observe(b"c", &m));
        assert_eq!(e.corpus, vec![b"a".to_vec(), b"c".to_vec()]);
    }

    #[test]
    fn mutations_stay_within_the_size_and_are_reproducible() {
        let cfg = Config {
            seed: 42,
            max_len: 64,
            dictionary: vec![b"STIMAGE2".to_vec()],
        };
        let run = || {
            let mut e = Engine::new(cfg.clone(), vec![b"hello world".to_vec()]);
            let mut out = Vec::new();
            for _ in 0..200 {
                let d = e.next_input();
                assert!(d.len() <= 64);
                let mut m = vec![0u8; MAP_SIZE];
                m[d.len() % MAP_SIZE] = 1;
                e.observe(&d, &m);
                out.push(d);
            }
            out
        };
        assert_eq!(run(), run());
    }

    #[test]
    fn minimize_keeps_what_makes_it_fail() {
        let input = b"xxxxBUGyyyyyyyyy".to_vec();
        let m = minimize(&input, 10_000, |d| d.windows(3).any(|w| w == b"BUG"));
        assert_eq!(m, b"BUG");
    }

    #[test]
    fn leb128_round_numbers() {
        assert_eq!(leb128(0), vec![0]);
        assert_eq!(leb128(127), vec![127]);
        assert_eq!(leb128(128), vec![0x80, 1]);
    }
}
