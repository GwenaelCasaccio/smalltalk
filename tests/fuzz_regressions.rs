//! Entrées trouvées par cargo-fuzz (`fuzz/`, plan du fuzz partie B), une par défaut corrigé :
//! rejouées ici sur stable, par les mêmes appels que les cibles. Les entrées des cibles exécutées
//! dans la VM sont dans `tests/sunit/fuzzregressions.st`.
mod vmprog;

use std::path::Path;

fn crash(name: &str) -> Vec<u8> {
    std::fs::read(Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/fuzz_crashes").join(name)).unwrap()
}

/// Image : la longueur d'un segment faisait déborder `at + len` (panique avec les contrôles de
/// débordement : `cargo test`, cargo-fuzz) ; refusée.
#[test]
fn image_with_a_huge_segment_length_is_refused() {
    let data = crash("image-segment-length.bin");
    let fp: [u8; 32] = data[8..40].try_into().unwrap();
    assert!(vm::image::decode_with(&data, &fp, false).is_err());
}

/// LDBG1 : une fonction dont la ligne de fin précède celle du début faisait déborder
/// `source_of` (métadonnées forgées, par exemple dans une image).
#[test]
fn debug_info_with_an_end_line_before_the_start_does_not_panic() {
    let c = vmprog::program("arith");
    let mut info = c.debug.clone();
    let k = info
        .functions
        .iter()
        .position(|f| f.loc.line > 0 && f.end_line > f.loc.line)
        .expect("une fonction de plusieurs lignes");
    let first = info.source_of(k).unwrap().lines().next().unwrap().to_string();
    info.functions[k].end_line = 0;
    let back = vm::lang::debug::DebugInfo::decode(&info.encode()).unwrap();
    // une seule ligne (sans la correction : débordement, ou tout le reste du fichier en --release)
    assert_eq!(back.source_of(k), Some(first));
}

/// MemFs (fichiers de la page gardés dans l'OPFS, #19) : écrire sur un lien créait un fichier à
/// côté du lien de même chemin au lieu d'écrire sa cible ; `save_files` écrivait les deux, et la
/// relecture (fichiers avant liens) perdait le lien : la réécriture n'était plus identique.
#[test]
fn memfs_files_written_through_a_link_save_and_load_identically() {
    let data = crash("memfs-write-through-link.bin");
    let mut fs = vm::fs::MemFs::new();
    assert!(fs.load_files(&data));
    let saved = fs.save_files();
    let mut again = vm::fs::MemFs::new();
    assert!(again.load_files(&saved));
    assert_eq!(again.save_files(), saved);
}

/// Disk file system of the bare-metal system (`vm::diskfs`): a superblock of the last possible
/// generation was accepted, and the next commit overflowed computing the one after it; refused.
#[test]
fn diskfs_superblock_of_the_last_generation_is_refused() {
    vm::diskfs::fuzz_check(&crash("diskfs-last-generation.bin"));
}

/// Disk file system: a file dated `u64::MAX` became the clock of `MemFs`, and the next change
/// overflowed it (`touch`); dates above `i64::MAX` are refused.
#[test]
fn diskfs_file_of_the_last_date_is_refused() {
    vm::diskfs::fuzz_check(&crash("diskfs-last-date.bin"));
}
