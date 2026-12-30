//! Image sur disque : instantané de la mémoire d'un programme et de l'état de la VM qui vit hors
//! de la mémoire (vecteurs d'interruption, tranche, touche d'interruption, horloge). Le programme
//! doit être le même (empreinte : code compilé, réglages, sources chargées) : les adresses des
//! fonctions sont rangées dans la mémoire.
//!
//! Format : `STIMAGE2`, empreinte (32 octets), état (`STATE_WORDS` mots), code modifié depuis la
//! compilation (longueur du code d'origine, nombre puis `(adresse, instruction)` des instructions
//! remplacées, nombre puis instructions ajoutées ; instruction = trois mots `Instr::encode`),
//! limite de la mémoire sauvée (`end`, en octets), nombre de segments, puis chaque segment
//! (adresse, longueur, octets : les pages non nulles de `[0, end)` hors des zones sautées), et la
//! somme SHA-256 de tout ce qui précède. Écrite dans un fichier temporaire puis renommée : jamais d'image à moitié écrite.

use crate::sys::prelude::*;

use crate::sys::Path;

use crate::memory::Memory;

const MAGIC: &[u8; 8] = b"STIMAGE2";
const PAGE: u64 = 4096;
/// Nombre de vecteurs d'interruption (`vm::VECTORS`).
pub const VECTOR_COUNT: usize = 32;

/// État de la VM hors de la mémoire, rétabli au chargement.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VmState {
    pub handled: u64,
    pub handlers: [u64; VECTOR_COUNT],
    pub quantum: u64,
    pub irq_key: u64,
    /// Horloge (`Clock`, µs) au moment de l'instantané : elle reprend de là.
    pub clock_us: u64,
    /// Code : longueur d'origine, instructions d'origine remplacées, instructions ajoutées
    /// (`fs::CODE_PATCH`, `fs::CODE_APPEND`).
    pub code_base: u64,
    pub patches: Vec<(u64, [u64; 3])>,
    pub appended: Vec<[u64; 3]>,
    /// État du service de compilation (`vm::CodeService::save`), vide sans service.
    pub service: Vec<u8>,
}

const STATE_WORDS: usize = 4 + VECTOR_COUNT;

impl VmState {
    fn words(&self) -> Vec<u64> {
        let mut w = vec![self.handled, self.quantum, self.irq_key, self.clock_us];
        w.extend_from_slice(&self.handlers);
        w
    }

    fn from_words(w: &[u64]) -> VmState {
        let mut handlers = [0u64; VECTOR_COUNT];
        handlers.copy_from_slice(&w[4..4 + VECTOR_COUNT]);
        VmState {
            handled: w[0],
            quantum: w[1],
            irq_key: w[2],
            clock_us: w[3],
            handlers,
            code_base: 0,
            patches: Vec::new(),
            appended: Vec::new(),
            service: Vec::new(),
        }
    }

    fn code_words(&self) -> Vec<u64> {
        let mut w = vec![self.code_base, self.patches.len() as u64];
        for (a, i) in &self.patches {
            w.push(*a);
            w.extend_from_slice(i);
        }
        w.push(self.appended.len() as u64);
        self.appended.iter().for_each(|i| w.extend_from_slice(i));
        // état du service : longueur en octets puis les octets par mots (complétés de zéros)
        w.push(self.service.len() as u64);
        for c in self.service.chunks(8) {
            let mut b = [0u8; 8];
            b[..c.len()].copy_from_slice(c);
            w.push(u64::from_le_bytes(b));
        }
        w
    }
}

/// Identifiant du fichier temporaire d'une écriture : le processus (sans `native`, sous WASI, il
/// n'y en a pas : l'heure).
#[cfg(not(target_os = "none"))]
fn unique_id() -> u128 {
    #[cfg(feature = "native")]
    {
        u128::from(crate::sys::process_id())
    }
    #[cfg(not(feature = "native"))]
    {
        crate::sys::SystemTime::now()
            .duration_since(crate::sys::UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos())
    }
}

fn sha256(data: &[u8]) -> [u8; 32] {
    crate::sha256::digest(data)
}

/// Empreinte d'un ensemble de parties (code, réglages, sources…).
pub fn fingerprint(parts: &[&[u8]]) -> [u8; 32] {
    let mut ctx = crate::sha256::Hasher::default();
    for p in parts {
        ctx.update(&(p.len() as u64).to_le_bytes());
        ctx.update(p);
    }
    ctx.finish()
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn in_skips(page: u64, skips: &[(u64, u64)]) -> bool {
    skips.iter().any(|&(a, b)| page >= a && page + PAGE <= b)
}

/// Page nulle ? (par mots de 64 bits : bien plus rapide qu'octet par octet, surtout sous wasm)
fn is_zero(b: &[u8]) -> bool {
    let (words, tail) = b.as_chunks::<8>();
    words.iter().fold(0u64, |acc, c| acc | u64::from_ne_bytes(*c)) == 0 && tail.iter().all(|&x| x == 0)
}

/// Contenu de l'image : la mémoire `[0, end)` (pages non nulles, sauf les pages entièrement dans
/// une zone de `skips`), l'état de la VM.
pub fn encode(mem: &Memory, end: u64, skips: &[(u64, u64)], fp: &[u8; 32], state: &VmState) -> Result<Vec<u8>, String> {
    encode_with(mem, end, skips, fp, state, true)
}

/// Comme `encode` ; sans somme (`checked` faux : instantané passé en mémoire d'un module à un
/// autre, `Vm::snapshot`), les 32 derniers octets sont nuls.
pub(crate) fn encode_with(
    mem: &Memory,
    end: u64,
    skips: &[(u64, u64)],
    fp: &[u8; 32],
    state: &VmState,
    checked: bool,
) -> Result<Vec<u8>, String> {
    let end = end.min(mem.len() as u64 * 8);
    let all = mem.bytes(0, end).map_err(|e| e.to_string())?;
    let mut out = Vec::with_capacity(end as usize / 2);
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(fp);
    for w in state.words().into_iter().chain(state.code_words()) {
        out.extend_from_slice(&w.to_le_bytes());
    }
    out.extend_from_slice(&end.to_le_bytes());
    let count_at = out.len();
    out.extend_from_slice(&0u64.to_le_bytes());
    let mut count = 0u64;
    let mut page = 0u64;
    while page < end {
        let stop = (page + PAGE).min(end);
        let chunk = &all[page as usize..stop as usize];
        if in_skips(page, skips) || is_zero(chunk) {
            page += PAGE;
            continue;
        }
        // pages consécutives non nulles : un seul segment
        let start = page;
        let mut last = stop;
        page += PAGE;
        while page < end {
            let stop = (page + PAGE).min(end);
            let c = &all[page as usize..stop as usize];
            if in_skips(page, skips) || is_zero(c) {
                break;
            }
            last = stop;
            page += PAGE;
        }
        out.extend_from_slice(&start.to_le_bytes());
        out.extend_from_slice(&(last - start).to_le_bytes());
        out.extend_from_slice(&all[start as usize..last as usize]);
        count += 1;
    }
    out[count_at..count_at + 8].copy_from_slice(&count.to_le_bytes());
    let digest = if checked { sha256(&out) } else { [0; 32] };
    out.extend_from_slice(&digest);
    Ok(out)
}

/// Reads an image file (`None` when it cannot be read; always without an operating system).
pub fn read(path: &Path) -> Option<Vec<u8>> {
    #[cfg(not(target_os = "none"))]
    return std::fs::read(path).ok();
    #[cfg(target_os = "none")]
    {
        let _ = path;
        None
    }
}

/// Without an operating system there is no file to write: images stay in memory
/// (`Vm::set_image_memory`).
#[cfg(target_os = "none")]
pub fn save(path: &Path, _data: &[u8]) -> Result<(), String> {
    Err(format!("{}: no file system", path.display()))
}

/// Écrit l'image (fichier temporaire puis renommage).
#[cfg(not(target_os = "none"))]
pub fn save(path: &Path, data: &[u8]) -> Result<(), String> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
    }
    let tmp = path.with_extension(format!("tmp{}", unique_id()));
    std::fs::write(&tmp, data).map_err(|e| format!("{}: {e}", tmp.display()))?;
    std::fs::rename(&tmp, path).map_err(|e| {
        let _ = std::fs::remove_file(&tmp);
        format!("{}: {e}", path.display())
    })
}

fn word(data: &[u8], at: usize) -> Option<u64> {
    data.get(at..at + 8).map(|b| u64::from_le_bytes(b.try_into().unwrap()))
}

/// Vérifie l'image (marque, empreinte, somme) ; rend `(end, état, segments)` ou la raison du refus.
#[allow(clippy::type_complexity)]
pub fn decode<'a>(data: &'a [u8], fp: &[u8; 32]) -> Result<(u64, VmState, Vec<(u64, &'a [u8])>), String> {
    decode_with(data, fp, true)
}

/// Comme `decode` ; sans vérifier la somme si `checked` est faux (`encode_with` ; fuzz : la somme
/// n'est pas une signature, une image forgée peut l'avoir juste).
#[allow(clippy::type_complexity)]
pub fn decode_with<'a>(data: &'a [u8], fp: &[u8; 32], checked: bool) -> Result<(u64, VmState, Vec<(u64, &'a [u8])>), String> {
    if data.len() < 8 + 32 + 32 || &data[..8] != MAGIC {
        return Err("not an image".into());
    }
    let (body, digest) = data.split_at(data.len() - 32);
    if checked && sha256(body) != digest {
        return Err("bad checksum (truncated or corrupt image)".into());
    }
    if &body[8..40] != fp {
        return Err("image of another program".into());
    }
    let mut at = 40;
    let mut words = Vec::with_capacity(STATE_WORDS);
    for _ in 0..STATE_WORDS {
        words.push(word(body, at).ok_or("truncated image")?);
        at += 8;
    }
    let mut state = VmState::from_words(&words);
    let mut next = || {
        let w = word(body, at).ok_or("truncated image");
        at += 8;
        w
    };
    state.code_base = next()?;
    let np = next()?;
    for _ in 0..np {
        let a = next()?;
        let i = [next()?, next()?, next()?];
        state.patches.push((a, i));
    }
    let na = next()?;
    for _ in 0..na {
        state.appended.push([next()?, next()?, next()?]);
    }
    let ns = next()? as usize;
    if ns > body.len() {
        return Err("truncated image".into());
    }
    for _ in 0..ns.div_ceil(8) {
        state.service.extend_from_slice(&next()?.to_le_bytes());
    }
    state.service.truncate(ns);
    let end = word(body, at).ok_or("truncated image")?;
    at += 8;
    let count = word(body, at).ok_or("truncated image")?;
    at += 8;
    let mut segs = Vec::new();
    for _ in 0..count {
        let addr = word(body, at).ok_or("truncated image")?;
        let len = word(body, at + 8).ok_or("truncated image")? as usize;
        at += 16;
        // longueur forgée : pas de débordement de at + len
        let bytes = at.checked_add(len).and_then(|e| body.get(at..e)).ok_or("truncated image")?;
        if addr.checked_add(len as u64).is_none_or(|e| e > end) {
            return Err("bad segment".into());
        }
        segs.push((addr, bytes));
        at += len;
    }
    if at != body.len() {
        return Err("trailing bytes".into());
    }
    Ok((end, state, segs))
}

/// Recopie l'image dans la mémoire : `[0, clear)` remis à zéro d'abord (ce que le programme a
/// écrit avant le chargement), puis chaque segment.
pub fn restore(mem: &mut Memory, clear: u64, segs: &[(u64, &[u8])]) -> Result<(), String> {
    let clear = clear.min(mem.len() as u64 * 8);
    let zeros = vec![0u8; 1 << 16];
    let mut a = 0u64;
    while a < clear {
        let n = (clear - a).min(zeros.len() as u64);
        mem.write_bytes(a, &zeros[..n as usize]).map_err(|e| e.to_string())?;
        a += n;
    }
    for (addr, bytes) in segs {
        mem.write_bytes(*addr, bytes).map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn state() -> VmState {
        let mut handlers = [0u64; VECTOR_COUNT];
        handlers[2] = 77;
        handlers[30] = 99;
        VmState {
            handled: (1 << 2) | (1 << 30),
            handlers,
            quantum: 1000,
            irq_key: 3,
            clock_us: 123456,
            code_base: 40,
            patches: vec![(3, [44, 39, 0])],
            appended: vec![[2, 7, 0], [75, 1, 0]],
            service: b"service state, 30 bytes long.".to_vec(),
        }
    }

    #[test]
    fn round_trip_keeps_memory_and_state() {
        let mut m = Memory::new(1 << 16).unwrap();
        m.write_bytes(8, b"hello").unwrap();
        m.write_bytes(70_000, &[1, 2, 3]).unwrap();
        m.write_bytes(200_000, &[9; 10]).unwrap();
        let fp = fingerprint(&[b"code", b"kernel"]);
        // la page de 200 000 est sautée
        let data = encode(&m, 300_000, &[(196_608, 204_800)], &fp, &state()).unwrap();
        let (end, st, segs) = decode(&data, &fp).unwrap();
        assert_eq!((end, st), (300_000, state()));
        let mut n = Memory::new(1 << 16).unwrap();
        n.write_bytes(100, b"junk").unwrap();
        restore(&mut n, 1000, &segs).unwrap();
        assert_eq!(n.bytes(8, 5).unwrap(), b"hello");
        assert_eq!(n.bytes(100, 4).unwrap(), &[0; 4]);
        assert_eq!(n.bytes(70_000, 3).unwrap(), &[1, 2, 3]);
        assert_eq!(n.bytes(200_000, 10).unwrap(), &[0; 10]);
        // deux pages non nulles séparées : deux segments ; zéros non écrits
        assert_eq!(segs.len(), 2);
        assert!(data.len() < 3 * 4096 + 512);
    }

    #[test]
    fn bad_images_are_refused() {
        let m = Memory::new(1024).unwrap();
        let fp = fingerprint(&[b"a"]);
        let data = encode(&m, 8192, &[], &fp, &state()).unwrap();
        assert!(decode(&data, &fp).is_ok());
        assert_eq!(decode(&data, &fingerprint(&[b"b"])).unwrap_err(), "image of another program");
        assert!(decode(&data[..data.len() - 1], &fp).unwrap_err().contains("checksum"));
        let mut bad = data.clone();
        bad[50] ^= 1;
        assert!(decode(&bad, &fp).unwrap_err().contains("checksum"));
        assert_eq!(decode(b"nope", &fp).unwrap_err(), "not an image");
    }
}
