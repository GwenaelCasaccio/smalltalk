//! Machine code of the regions kept on disk from one run to the next (`st`: `native_cache_open`,
//! `native_cache_save`): part of the JIT that needs files, so only with the `native` feature.

use super::cache::{Mapped, encode, open, set_shipped};
use super::*;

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

/// Taille du fichier au plus (octets de code) : les régions de ce lancement d'abord, puis les plus
/// récemment utilisées. Ouvrir le fichier ne coûte que son index (quelques dizaines de Ko).
const DISK_MAX: usize = 64 << 20;

/// The path of the open cache file (`native_cache_open`); its entries are in `nativecache.rs`.
fn disk_path() -> &'static Mutex<Option<std::path::PathBuf>> {
    static P: OnceLock<Mutex<Option<std::path::PathBuf>>> = OnceLock::new();
    P.get_or_init(|| Mutex::new(None))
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
        Ok(map) => {
            let len = map.len();
            match Mapped::new(Box::new(map)) {
                Some(m) => {
                    let note = format!(
                        "native code loaded: {} ({} regions, {len} bytes, {} µs)",
                        path.display(),
                        m.slots.len(),
                        t0.elapsed().as_micros()
                    );
                    (Some(m), note)
                }
                None => (None, format!("native code ignored ({}): invalid", path.display())),
            }
        }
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
    disk_path().lock().ok()?.as_ref()?;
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
        set_shipped(file?);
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
    open(file, true, None);
    *disk_path().lock().ok()? = Some(path);
    Some(note)
}

/// Écrit le cache ouvert par `native_cache_open` ; rend une note. Le fichier est d'abord relu : les
/// régions qu'un autre lancement y a écrites depuis l'ouverture sont gardées (fusion). Ordre : les
/// régions de ce lancement, puis les autres de la plus récemment utilisée à la plus ancienne, tant
/// que le total reste sous `DISK_MAX` ; une région sans usage depuis `DISK_MAX_AGE` lancements est
/// retirée. Les compilations encore en cours ne sont pas attendues.
pub fn native_cache_save() -> Option<String> {
    let path = disk_path().lock().ok()?.clone()?;
    let (other, _) = disk_read(&path);
    let e = encode(other.as_ref(), DISK_MAX, false)?;
    cache_file_write(&path, &e.data)
        .ok()
        .map(|_| format!("native code saved: {} ({} regions, {} merged)", path.display(), e.regions, e.merged))
}

#[cfg(test)]
mod disk_tests {
    use super::*;
    use crate::vm::nativefile::{DISK_MAX_AGE, Out, disk_encode, disk_index, sig_bytes};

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
        let path = disk_path().lock().unwrap().clone().unwrap();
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
        super::super::cache::close();
        *disk_path().lock().unwrap() = None;
        let _ = std::fs::remove_dir_all(&dir);
    }
}
