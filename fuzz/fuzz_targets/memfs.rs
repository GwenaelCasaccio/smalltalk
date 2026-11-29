//! Fichiers de la page gardés dans l'OPFS (`MemFs::load_files`, modifiables à la main) : des
//! octets acceptés se réécrivent en un texte qui se relit et se réécrit à l'identique.
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::fs::MemFs;

fuzz_target!(|data: &[u8]| {
    let mut fs = MemFs::new();
    if !fs.load_files(data) {
        return;
    }
    let saved = fs.save_files();
    let mut again = MemFs::new();
    assert!(again.load_files(&saved), "réécriture refusée");
    assert_eq!(again.save_files(), saved);
});
