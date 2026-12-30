//! Entrées de départ des cibles cargo-fuzz (`fuzz/`, plan du fuzz partie B) : de vrais fichiers
//! produits par le vrai code, écrits dans `fuzz/corpus/<cible>/` (ignorés par git). À lancer une
//! fois : `cargo test --release --test fuzz_seeds -- --ignored`. Programmes : ceux de la VM en
//! Smalltalk système (`tests/vm`).
mod vmprog;

use std::fs;
use std::path::Path;

use vm::vm::Status;

fn put(target: &str, name: &str, data: &[u8]) {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("fuzz/corpus").join(target);
    fs::create_dir_all(&dir).unwrap();
    fs::write(dir.join(name), data).unwrap();
}

#[test]
#[ignore]
fn write_fuzz_seeds() {
    let c = vmprog::program("seed_image");
    // métadonnées LDBG1
    put("ldbg", "programme", &c.debug.encode());
    put("ldbg", "petit", &vmprog::program("exec_wait").debug.encode());
    // image : écrite par le programme lui-même (op IMAGE_SAVE, en mémoire)
    let mut vm = c.vm(1 << 10).unwrap();
    vm.set_image_memory([7; 32], None);
    vm.run().unwrap();
    let img = vm.take_saved_image().expect("image");
    put("image", "programme", &img);
    // instantanés à plusieurs points de l'exécution (le programme de la cible snapshot)
    let mut vm = c.vm(1 << 10).unwrap();
    // (en delta : par rapport à une VM neuve du même programme, la base de la cible)
    let base = c.vm(1 << 10).unwrap();
    let fp = base.base_fingerprint().unwrap();
    for k in 0..4 {
        put("snapshot", &format!("point-{k}"), &vm.snapshot().unwrap());
        put("snapshot", &format!("delta-{k}"), &vm.snapshot_delta(&base, &fp).unwrap().unwrap());
        match vm.run_slice(40) {
            Ok(Status::Yielded) => {}
            _ => break,
        }
    }
    // instantanés compressés (cible lz)
    let snap = vm.snapshot().unwrap();
    put("lz", "instantane", &vm::lz::compress(&snap));
    put("lz", "repetitions", &vm::lz::compress(&b"abcabcabcabc".repeat(40)));
    // fichier du code machine des régions (cible native : la somme de l'en-tête est recalculée par la cible)
    put("native", "deux-regions", &vm::vm::nativefile::native_file_sample()[32..]);
    // messages scellés (cible aead : nonce de 12 octets, puis le reste)
    put("aead", "court", b"nonce-douze!message");
    put("aead", "vide", &[0u8; 12]);
    // fichiers de la page
    let mut m = vm::fs::MemFs::new();
    {
        use vm::fs::{Fs, MKDIR, SYMLINK, WRITE_FILE};
        m.call(MKDIR, b"/home", b"");
        m.call(WRITE_FILE, b"/home/notes.txt", b"bonjour\n");
        m.call(WRITE_FILE, b"/home/vide", b"");
        m.call(SYMLINK, b"notes.txt", b"/home/lien");
    }
    put("memfs", "fichiers", &m.save_files());
    // disk file system of the bare-metal system: the same files committed to a small disk
    let (mut d, _) = vm::diskfs::DiskFs::mount(vm::diskfs::MemDisk::new(64), m, (1, 2), 1 << 20).unwrap();
    d.sync().unwrap();
    put("diskfs", "files", &vm::diskfs::fuzz_input_of(&d.into_device()).unwrap());
    // terminal : touches, séquences, souris, collage, UTF-8
    put(
        "term",
        "touches",
        b"ab\x1b[A\x1b[1;5C\x1bOP\x1b[<0;10;5M\x1b[200~coll\xc3\xa9\x1b[201~\x1b[97;5u\xe2\x82\xac",
    );
    // instructions : le code du programme encodé
    let code: Vec<u8> = c
        .code
        .iter()
        .flat_map(|i| i.encode())
        .flat_map(u64::to_le_bytes)
        .take(24 * 64)
        .collect();
    put("instr", "programme", &code);
    put("interp", "programme", &code);
}
