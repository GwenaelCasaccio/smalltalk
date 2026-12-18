//! Entrées de départ des cibles cargo-fuzz (`fuzz/`, plan du fuzz partie B) : de vrais fichiers
//! produits par le vrai code, écrits dans `fuzz/corpus/<cible>/` (ignorés par git). À lancer une
//! fois : `cargo test --release --test fuzz_seeds -- --ignored`.
use std::fs;
use std::path::Path;

use vm::lang::{CompileOptions, compile_with};
use vm::vm::Status;

fn put(target: &str, name: &str, data: &[u8]) {
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("fuzz/corpus").join(target);
    fs::create_dir_all(&dir).unwrap();
    fs::write(dir.join(name), data).unwrap();
}

const PROGRAM: &str = "
(struct pt x y)
(define (f x) (* x 2))
(define v (malloc 64))
(define p (malloc (sizeof pt)))
(set-pt-x! p 3)
(print (f 21))
(store v 7)
(print (+ (load v) (pt-x p)))
(let ((b (sb-new))) (sb-int! b heap-ptr) (sys 59 (sb-str b) (sb-len b) 0 0))
(print 99)
";

#[test]
#[ignore]
fn write_fuzz_seeds() {
    let opts = CompileOptions {
        heap_cells: 4096,
        prelude: true,
        spare_globals: 16,
    };
    let c = compile_with(PROGRAM, &opts).unwrap();
    // métadonnées LDBG1
    put("ldbg", "programme", &c.debug.encode());
    let small = compile_with("(define (g a b) (let ((t (+ a b))) t)) (print (g 1 2))", &opts).unwrap();
    put("ldbg", "petit", &small.debug.encode());
    // image : écrite par le programme lui-même (op IMAGE_SAVE, en mémoire)
    let mut vm = c.vm(1 << 10).unwrap();
    vm.set_image_memory([7; 32], None);
    vm.run().unwrap();
    let img = vm.take_saved_image().expect("image");
    put("image", "programme", &img);
    // instantanés à plusieurs points de l'exécution (le programme de la cible snapshot)
    let s = vm::lang::compile("(define (f x) (* x 2)) (define v (malloc 64)) (print (f 21)) (store v 7) (print (load v))").unwrap();
    let mut vm = s.vm(1 << 10).unwrap();
    for k in 0..4 {
        put("snapshot", &format!("point-{k}"), &vm.snapshot().unwrap());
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
    // terminal : touches, séquences, souris, collage, UTF-8
    put(
        "term",
        "touches",
        b"ab\x1b[A\x1b[1;5C\x1bOP\x1b[<0;10;5M\x1b[200~coll\xc3\xa9\x1b[201~\x1b[97;5u\xe2\x82\xac",
    );
    // sources Lisp : les programmes golden
    for e in fs::read_dir(Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/lang")).unwrap() {
        let p = e.unwrap().path();
        if p.extension().is_some_and(|x| x == "lisp") {
            put("lisp", &p.file_name().unwrap().to_string_lossy(), &fs::read(&p).unwrap());
        }
    }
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
