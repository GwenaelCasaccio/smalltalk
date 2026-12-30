//! Machine code of the regions kept on disk from one run to the next (`st`: `native_cache_open`,
//! `native_cache_save`): part of the JIT that needs files, so only with the `native` feature.

use super::*;
use crate::vm::nativefile::{DISK_MAX_AGE, Out, Slot, disk_encode, disk_index, sig_bytes, sig_eq};

// --- code machine des régions gardé sur disque d'un lancement à l'autre (CLI `st` : cache ouvert par
// `native_cache_open`, écrit par `native_cache_save`). Une région déjà compilée par un lancement
// précédent sert dès sa sonde (PROBE_AT entrées) sans compilation. Clé du fichier : ce que le
// programme donne (le programme lui-même), l'ISA et ses options (dont les extensions du processeur
// détectées : du code pour un autre processeur n'est jamais repris), les variables VM_JIT_* (certaines
// changent le code produit sans changer la région). Entrée : clé de la région, ses instructions
// (comparées en entier, comme le cache du processus), alignement et octets du code. Format
// (`nativefile`) : en-tête vérifié à l'ouverture, données projetées en mémoire et vérifiées région par
// région au moment de servir (ouvrir un gros fichier ne coûte que son index). Écrit sous un nom
// temporaire puis renommé (jamais modifié en place : une projection garde l'ancien fichier). Sûreté
// (#134) : le répertoire appartient à l'utilisateur et n'est ouvert qu'à lui (`cache_dir_prepare`), un
// fichier n'est lu que s'il lui appartient et que personne d'autre ne peut l'écrire
// (`cache_file_trusted`), il est écrit en 0600 (`cache_file_write`). Deux lancements qui écrivent
// ensemble : chacun relit le fichier avant d'écrire et garde les régions de l'autre (fusion). Une
// région qui n'a servi à aucun des `DISK_MAX_AGE` derniers lancements est retirée.

/// Un fichier lu : ses octets projetés en mémoire et son index.
struct Mapped {
    map: memmap2::Mmap,
    slots: Vec<Slot>,
}

enum Src {
    /// compilée pendant ce lancement
    Own { sig: Vec<u64>, code: Vec<u8> },
    /// région `n` du fichier ouvert
    File(usize),
}

struct DiskEntry {
    key: (u64, u64),
    align: u64,
    age: u64,
    /// reprise ou compilée pendant ce lancement (gardée en premier à l'écriture)
    used: bool,
    /// données qui ne correspondent pas à leur somme : jamais servie ni réécrite
    bad: bool,
    src: Src,
}

/// Fichier livré à côté du programme (#135), en lecture seule : jamais réécrit ; ses régions servent
/// quand le cache de l'utilisateur ne les a pas.
struct Shipped {
    file: Mapped,
    index: HashMap<(u64, u64), Vec<usize>>,
    /// régions aux données abîmées
    bad: std::collections::HashSet<usize>,
}

struct Disk {
    path: std::path::PathBuf,
    file: Option<Mapped>,
    shipped: Option<Shipped>,
    entries: Vec<DiskEntry>,
    index: HashMap<(u64, u64), Vec<usize>>,
}

impl Disk {
    /// L'entrée `i` a ces instructions.
    fn same(&self, i: usize, sig: &[u64]) -> bool {
        match &self.entries[i].src {
            Src::Own { sig: s, .. } => s == sig,
            Src::File(n) => self.file.as_ref().is_some_and(|f| sig_eq(f.slots[*n].sig(&f.map), sig)),
        }
    }
    /// L'entrée `i` a ces instructions (octets).
    fn same_bytes(&self, i: usize, b: &[u8]) -> bool {
        match &self.entries[i].src {
            Src::Own { sig, .. } => sig_eq(b, sig),
            Src::File(n) => self.file.as_ref().is_some_and(|f| f.slots[*n].sig(&f.map) == b),
        }
    }
}

/// Taille du fichier au plus (octets de code) : les régions de ce lancement d'abord, puis les plus
/// récemment utilisées. Ouvrir le fichier ne coûte que son index (quelques dizaines de Ko).
const DISK_MAX: usize = 64 << 20;
fn disk() -> &'static Mutex<Option<Disk>> {
    static D: OnceLock<Mutex<Option<Disk>>> = OnceLock::new();
    D.get_or_init(|| Mutex::new(None))
}

pub(super) fn disk_open() -> bool {
    disk().lock().map(|d| d.is_some()).unwrap_or(false)
}

pub(super) fn disk_lookup(key: (u64, u64), sig: &[u64]) -> Option<(Vec<u8>, u64)> {
    let mut d = disk().lock().ok()?;
    let d = d.as_mut()?;
    let Some(found) = d
        .index
        .get(&key)
        .and_then(|v| v.iter().copied().find(|&i| !d.entries[i].bad && d.same(i, sig)))
    else {
        return shipped_lookup(d.shipped.as_mut()?, key, sig);
    };
    let code = match &d.entries[found].src {
        Src::Own { code, .. } => code.clone(),
        Src::File(n) => {
            let f = d.file.as_ref()?;
            let slot = &f.slots[*n];
            // données vérifiées au moment de servir : une région abîmée n'est jamais installée
            if !slot.verify(&f.map) {
                d.entries[found].bad = true;
                return None;
            }
            slot.code(&f.map).to_vec()
        }
    };
    let e = &mut d.entries[found];
    e.used = true;
    Some((code, e.align))
}

/// Une région du fichier livré (données vérifiées au moment de servir).
fn shipped_lookup(s: &mut Shipped, key: (u64, u64), sig: &[u64]) -> Option<(Vec<u8>, u64)> {
    let f = &s.file;
    let n = *s
        .index
        .get(&key)?
        .iter()
        .find(|&&n| !s.bad.contains(&n) && sig_eq(f.slots[n].sig(&f.map), sig))?;
    let slot = &f.slots[n];
    if !slot.verify(&f.map) {
        s.bad.insert(n);
        return None;
    }
    Some((slot.code(&f.map).to_vec(), slot.align))
}

pub(super) fn disk_add(key: (u64, u64), sig: &[u64], code: Vec<u8>, align: u64) {
    let Ok(mut d) = disk().lock() else { return };
    let Some(d) = d.as_mut() else { return };
    if d.index.get(&key).is_some_and(|v| v.iter().any(|&i| d.same(i, sig))) {
        return;
    }
    d.index.entry(key).or_default().push(d.entries.len());
    d.entries.push(DiskEntry {
        key,
        align,
        age: 0,
        used: true,
        bad: false,
        src: Src::Own { sig: sig.to_vec(), code },
    });
}

/// Utilisateur effectif du processus.
#[cfg(unix)]
fn current_uid() -> u32 {
    // SAFETY: geteuid n'a pas de précondition et ne peut pas échouer
    unsafe { libc::geteuid() }
}

/// Prépare le répertoire des caches de code (runtime compilé, code machine) : le crée en 0700 s'il
/// manque ; refuse un répertoire qui n'appartient pas à l'utilisateur ; ramène à 0700 un répertoire
/// à lui ouvert au groupe ou aux autres (note). Ce qu'on y lit est exécuté.
pub fn cache_dir_prepare(dir: &std::path::Path) -> Result<Option<String>, String> {
    #[cfg(unix)]
    {
        use std::os::unix::fs::{DirBuilderExt, MetadataExt, PermissionsExt};
        if !dir.exists() {
            std::fs::DirBuilder::new()
                .recursive(true)
                .mode(0o700)
                .create(dir)
                .map_err(|e| format!("{}: {e}", dir.display()))?;
        }
        let m = std::fs::metadata(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
        if !m.is_dir() || m.uid() != current_uid() {
            return Err(format!("{}: not a directory owned by the user", dir.display()));
        }
        if m.mode() & 0o077 != 0 {
            std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700)).map_err(|e| format!("{}: {e}", dir.display()))?;
            return Ok(Some(format!("cache directory made private (0700): {}", dir.display())));
        }
        Ok(None)
    }
    #[cfg(not(unix))]
    {
        std::fs::create_dir_all(dir).map_err(|e| format!("{}: {e}", dir.display()))?;
        Ok(None)
    }
}

/// Un fichier de cache n'est lu que s'il est un fichier ordinaire (pas un lien) de l'utilisateur
/// que ni le groupe ni les autres ne peuvent écrire.
pub fn cache_file_trusted(path: &std::path::Path) -> bool {
    let Ok(m) = std::fs::symlink_metadata(path) else { return false };
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        m.is_file() && m.uid() == current_uid() && m.mode() & 0o022 == 0
    }
    #[cfg(not(unix))]
    {
        m.is_file()
    }
}

/// Écrit un fichier de cache : nom temporaire neuf (jamais un fichier ou un lien existant), mode
/// 0600, puis renommé à sa place.
pub fn cache_file_write(path: &std::path::Path, data: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
    let mut o = std::fs::OpenOptions::new();
    o.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut o, 0o600);
    let r = o
        .open(&tmp)
        .and_then(|mut f| f.write_all(data))
        .and_then(|_| std::fs::rename(&tmp, path));
    if r.is_err() {
        let _ = std::fs::remove_file(&tmp);
    }
    r
}

/// Un fichier du cache lisible et digne de confiance, projeté en mémoire et indexé (None sinon), et
/// une note.
fn disk_read(path: &std::path::Path) -> (Option<Mapped>, String) {
    disk_read_with(path, cache_file_trusted)
}

/// `disk_read` avec ce test de confiance.
fn disk_read_with(path: &std::path::Path, trusted: impl Fn(&std::path::Path) -> bool) -> (Option<Mapped>, String) {
    let t0 = std::time::Instant::now();
    if !path.exists() {
        return (None, format!("native code absent: {}", path.display()));
    }
    if !trusted(path) {
        return (None, format!("native code ignored ({}): not private to the user", path.display()));
    }
    let map = match std::fs::File::open(path) {
        // SAFETY: le fichier n'est jamais modifié en place (écrit sous un autre nom puis renommé) ; il
        // n'est lisible et modifiable que par l'utilisateur (cache_file_trusted). Les octets lus sont
        // vérifiés : l'en-tête ici, chaque région avant de servir.
        Ok(f) => unsafe { memmap2::Mmap::map(&f) },
        Err(e) => return (None, format!("native code ignored ({}): {e}", path.display())),
    };
    match map {
        Ok(map) => match disk_index(&map) {
            Some(slots) => {
                let note = format!(
                    "native code loaded: {} ({} regions, {} bytes, {} µs)",
                    path.display(),
                    slots.len(),
                    map.len(),
                    t0.elapsed().as_micros()
                );
                (Some(Mapped { map, slots }), note)
            }
            None => (None, format!("native code ignored ({}): invalid", path.display())),
        },
        Err(e) => (None, format!("native code ignored ({}): {e}", path.display())),
    }
}

/// Nom du fichier `.native` pour un programme d'empreinte `salt` : celui du code de ce processus
/// (`level` absent : extensions détectées ou `VM_JIT_CPU`), ou d'un niveau nommé (fichier livré, #135).
/// Clé : le programme, l'ISA et ses options, les variables `VM_JIT_*` qui changent le code.
fn native_file_name(salt: &[u8], level: Option<&str>) -> Option<String> {
    let mut flags = settings::builder();
    flags.set("use_colocated_libcalls", "false").ok()?;
    let builder = match level {
        None => host_isa_builder().ok()?,
        Some(l) => level_isa_builder(CPU_LEVELS.iter().find(|(n, _)| *n == l)?.1).ok()?,
    };
    let isa = builder.finish(settings::Flags::new(flags)).ok()?;
    let cpu = level
        .map(str::to_string)
        .or_else(|| std::env::var("VM_JIT_CPU").ok())
        .filter(|l| !l.is_empty() && l != "native");
    let mut env: Vec<String> = std::env::vars()
        // celles qui ne changent pas le code produit n'en sont pas (statistiques, affichages) ; le
        // niveau est celui du fichier
        .filter(|(k, _)| {
            k.starts_with("VM_JIT") && !matches!(k.as_str(), "VM_JIT_STATS" | "VM_JIT_DUMP" | "VM_JIT_SHOWREGION" | "VM_JIT_CPU")
        })
        .map(|(k, v)| format!("{k}={v}"))
        .chain(cpu.map(|l| format!("VM_JIT_CPU={l}")))
        .collect();
    env.sort();
    let isa_flags: Vec<String> = isa.isa_flags().iter().map(|f| f.to_string()).collect();
    let desc = format!("{} | {} | {} | {}", isa.triple(), isa.flags(), isa_flags.join(" "), env.join(" "));
    let fp = crate::image::fingerprint(&[b"vm-native 1", salt, desc.as_bytes()]);
    Some(format!("{}.native", &crate::image::hex(&fp)[..24]))
}

/// Ouvre en plus, en lecture seule, le fichier livré dans `dir` (à côté du programme, #135) : celui du
/// niveau de processeur le plus haut que la machine a (ou de `VM_JIT_CPU` s'il est posé). Ses régions
/// servent quand le cache de l'utilisateur ne les a pas ; il n'est jamais réécrit (les régions
/// compilées sur place vont dans le cache de l'utilisateur). Un fichier digne de confiance appartient
/// à l'utilisateur ou à root, et personne d'autre ne peut l'écrire. Après `native_cache_open`.
pub fn native_shipped_open(dir: &std::path::Path, salt: &[u8]) -> Option<String> {
    let mut d = disk().lock().ok()?;
    let d = d.as_mut()?;
    let wanted: Vec<String> = match std::env::var("VM_JIT_CPU").ok().filter(|l| !l.is_empty() && l != "native") {
        Some(l) => vec![l],
        None => cpu_levels().into_iter().rev().map(str::to_string).collect(),
    };
    for level in wanted {
        let path = dir.join(native_file_name(salt, Some(&level))?);
        if !path.exists() {
            continue;
        }
        if !shipped_file_trusted(&path) {
            return Some(format!("shipped native code ignored ({}): not trusted", path.display()));
        }
        let (file, note) = disk_read_with(&path, |_| true);
        let file = file?;
        let mut index: HashMap<(u64, u64), Vec<usize>> = HashMap::new();
        for (n, s) in file.slots.iter().enumerate() {
            index.entry(s.key).or_default().push(n);
        }
        d.shipped = Some(Shipped {
            file,
            index,
            bad: Default::default(),
        });
        return Some(format!("shipped {note} [{level}]"));
    }
    None
}

/// Le fichier livré : ordinaire, à l'utilisateur ou à root, que personne d'autre ne peut écrire.
fn shipped_file_trusted(path: &std::path::Path) -> bool {
    let Ok(m) = std::fs::symlink_metadata(path) else { return false };
    #[cfg(unix)]
    {
        use std::os::unix::fs::MetadataExt;
        m.is_file() && (m.uid() == current_uid() || m.uid() == 0) && m.mode() & 0o022 == 0
    }
    #[cfg(not(unix))]
    {
        m.is_file()
    }
}

/// Ouvre le cache du code machine des régions dans `dir`, pour un programme d'empreinte `salt` ;
/// rend une note (fichier lu, ignoré, absent). Sans effet si le JIT n'est pas disponible.
pub fn native_cache_open(dir: &std::path::Path, salt: &[u8]) -> Option<String> {
    let path = dir.join(native_file_name(salt, None)?);
    let (file, note) = disk_read(&path);
    let entries: Vec<DiskEntry> = file
        .iter()
        .flat_map(|f| f.slots.iter().enumerate())
        .map(|(n, s)| DiskEntry {
            key: s.key,
            align: s.align,
            age: s.age,
            used: false,
            bad: false,
            src: Src::File(n),
        })
        .collect();
    let mut index: HashMap<(u64, u64), Vec<usize>> = HashMap::new();
    for (i, e) in entries.iter().enumerate() {
        index.entry(e.key).or_default().push(i);
    }
    *disk().lock().ok()? = Some(Disk {
        path,
        file,
        shipped: None,
        entries,
        index,
    });
    Some(note)
}

/// Écrit le cache ouvert par `native_cache_open` ; rend une note. Le fichier est d'abord relu : les
/// régions qu'un autre lancement y a écrites depuis l'ouverture sont gardées (fusion). Ordre : les
/// régions de ce lancement, puis les autres de la plus récemment utilisée à la plus ancienne, tant
/// que le total reste sous `DISK_MAX` ; une région sans usage depuis `DISK_MAX_AGE` lancements est
/// retirée. Les compilations encore en cours ne sont pas attendues.
pub fn native_cache_save() -> Option<String> {
    let d = disk().lock().ok()?;
    let d = d.as_ref()?;
    if !d.entries.iter().any(|e| e.used) {
        return None;
    }
    let (other, _) = disk_read(&d.path);
    // instructions des régions compilées ici, en octets (le format les garde ainsi)
    let own: Vec<Vec<u8>> = d
        .entries
        .iter()
        .map(|e| match &e.src {
            Src::Own { sig, .. } => sig_bytes(sig),
            Src::File(_) => Vec::new(),
        })
        .collect();
    // une région reprise garde sa somme (vérifiée seulement quand elle sert) : rien d'abîmé n'est
    // jamais « béni » par une réécriture
    let out_of = |i: usize, age: u64| -> Out {
        let e = &d.entries[i];
        match &e.src {
            Src::Own { code, .. } => Out {
                key: e.key,
                align: e.align,
                age,
                sig: &own[i],
                code,
                hash: None,
            },
            Src::File(n) => {
                let f = d.file.as_ref().expect("région d'un fichier ouvert");
                let s = &f.slots[*n];
                Out {
                    key: e.key,
                    align: e.align,
                    age,
                    sig: s.sig(&f.map),
                    code: s.code(&f.map),
                    hash: Some(s.hash),
                }
            }
        }
    };
    let mut order: Vec<Out> = (0..d.entries.len())
        .filter(|&i| d.entries[i].used && !d.entries[i].bad)
        .map(|i| out_of(i, 0))
        .collect();
    let mut rest: Vec<Out> = (0..d.entries.len())
        .filter(|&i| !d.entries[i].used && !d.entries[i].bad && d.entries[i].age + 1 < DISK_MAX_AGE)
        .map(|i| out_of(i, d.entries[i].age + 1))
        .collect();
    // régions écrites par un autre lancement depuis l'ouverture
    let mut merged = 0;
    if let Some(f) = &other {
        for s in &f.slots {
            let sig = s.sig(&f.map);
            if s.age < DISK_MAX_AGE && !d.index.get(&s.key).is_some_and(|v| v.iter().any(|&i| d.same_bytes(i, sig))) {
                merged += 1;
                rest.push(Out {
                    key: s.key,
                    align: s.align,
                    age: s.age,
                    sig,
                    code: s.code(&f.map),
                    hash: Some(s.hash),
                });
            }
        }
    }
    rest.sort_by_key(|o| o.age);
    order.extend(rest);
    let mut kept = Vec::new();
    let mut size = 0;
    for o in order {
        if size + o.code.len() > DISK_MAX {
            break;
        }
        size += o.code.len();
        kept.push(o);
    }
    let data = disk_encode(&kept);
    let n = kept.len();
    cache_file_write(&d.path, &data)
        .ok()
        .map(|_| format!("native code saved: {} ({n} regions, {merged} merged)", d.path.display()))
}

#[cfg(test)]
mod disk_tests {
    use super::*;

    fn keys(path: &std::path::Path) -> Vec<(u64, u64)> {
        let data = std::fs::read(path).unwrap();
        let mut k: Vec<(u64, u64)> = disk_index(&data).unwrap().into_iter().map(|e| (e.key.0, e.age)).collect();
        k.sort();
        k
    }

    /// Un seul test touche au cache du processus (état global) : fusion, âge, droits.
    #[test]
    fn the_file_is_merged_aged_and_private() {
        let dir = std::env::temp_dir().join(format!("vm-native-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        assert_eq!(cache_dir_prepare(&dir), Ok(None));
        native_cache_open(&dir, b"test").unwrap();
        let path = disk().lock().unwrap().as_ref().unwrap().path.clone();
        disk_add((1, 1), &[1, 2], vec![1; 40], 16);
        assert!(native_cache_save().unwrap().contains("0 merged"));
        assert_eq!(keys(&path), vec![(1, 0)]);
        // un autre lancement écrit entre-temps une région 2 : gardée par la fusion
        let sig2 = sig_bytes(&[2, 3]);
        std::fs::write(
            &path,
            disk_encode(&[Out {
                key: (2, 2),
                align: 16,
                age: 3,
                sig: &sig2,
                code: &[2; 40],
                hash: None,
            }]),
        )
        .unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600)).unwrap();
        }
        disk_add((5, 5), &[5, 6], vec![5; 40], 16);
        assert!(native_cache_save().unwrap().contains("1 merged"));
        assert_eq!(keys(&path), vec![(1, 0), (2, 3), (5, 0)]);
        // une région aux données abîmées sous un en-tête valide : refusée au moment de servir
        let (sig9, sig8) = (sig_bytes(&[9, 10]), sig_bytes(&[8]));
        let mut bytes = disk_encode(&[
            Out {
                key: (8, 8),
                align: 16,
                age: 0,
                sig: &sig8,
                code: &[8; 40],
                hash: None,
            },
            Out {
                key: (9, 9),
                align: 16,
                age: 0,
                sig: &sig9,
                code: &[9; 40],
                hash: None,
            },
        ]);
        *bytes.last_mut().unwrap() ^= 1;
        cache_file_write(&path, &bytes).unwrap();
        native_cache_open(&dir, b"test").unwrap();
        assert_eq!(disk_lookup((8, 8), &[8]).map(|c| c.0), Some(vec![8; 40]));
        assert_eq!(disk_lookup((9, 9), &[9, 10]), None);
        assert_eq!(disk_lookup((8, 8), &[7]), None);
        native_cache_save().unwrap();
        assert_eq!(keys(&path), vec![(8, 0)]);
        // relu : les régions non servies vieillissent d'un lancement par écriture, puis sont retirées
        for k in 0..DISK_MAX_AGE {
            native_cache_open(&dir, b"test").unwrap();
            disk_add((100 + k, 100 + k), &[k], vec![9; 8], 1);
            native_cache_save().unwrap();
        }
        let left = keys(&path);
        assert!(!left.iter().any(|&(k, _)| k == 1 || k == 2 || k == 5 || k == 8), "{left:?}");
        assert!(left.iter().all(|&(_, age)| age < DISK_MAX_AGE), "{left:?}");
        #[cfg(unix)]
        {
            use std::os::unix::fs::{MetadataExt, PermissionsExt};
            assert_eq!(std::fs::metadata(&path).unwrap().mode() & 0o777, 0o600);
            assert_eq!(std::fs::metadata(&dir).unwrap().mode() & 0o777, 0o700);
            // fichier que d'autres peuvent écrire : jamais lu
            std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o666)).unwrap();
            assert!(!cache_file_trusted(&path));
            assert!(disk_read(&path).1.contains("not private"), "{}", disk_read(&path).1);
            // lien vers un fichier : jamais lu
            let link = dir.join("lien.native");
            std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600)).unwrap();
            std::os::unix::fs::symlink(&path, &link).unwrap();
            assert!(cache_file_trusted(&path) && !cache_file_trusted(&link));
            // répertoire ouvert à d'autres : ramené à 0700
            std::fs::set_permissions(&dir, std::fs::Permissions::from_mode(0o777)).unwrap();
            assert!(cache_dir_prepare(&dir).unwrap().unwrap().contains("0700"));
            assert_eq!(std::fs::metadata(&dir).unwrap().mode() & 0o777, 0o700);
            // un fichier temporaire déjà là (lien posé d'avance) : l'écriture échoue sans le suivre
            let tmp = path.with_extension(format!("{}.tmp", std::process::id()));
            std::os::unix::fs::symlink(dir.join("ailleurs"), &tmp).unwrap();
            assert!(cache_file_write(&path, b"x").is_err());
            assert!(!dir.join("ailleurs").exists());
        }
        *disk().lock().unwrap() = None;
        let _ = std::fs::remove_dir_all(&dir);
    }
}
