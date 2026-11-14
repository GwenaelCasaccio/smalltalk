//! Compilateur Lisp écrit en Lisp (`src/lang/lc/`, plan du Lisp vivant, étape 8) : chaque morceau
//! est comparé au compilateur Rust, qui sert d'oracle, sur le prélude, le runtime Smalltalk
//! (`st/*.lisp`), les programmes de `tests/lang`, le compilateur Lisp lui-même et des cas limites.

use std::path::{Path, PathBuf};

use vm::lang::{CompileOptions, Compiled, LISP_COMPILER, compile_named};

fn root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
}

fn lisp_files(dir: &Path) -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = std::fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "lisp"))
        .collect();
    v.sort();
    v
}

/// Textes à comparer : (nom, texte).
fn corpus() -> Vec<(String, String)> {
    let mut files = vec![root().join("src/lang/stdlib.lisp"), root().join("src/lang/debug.lisp")];
    files.extend(lisp_files(&root().join("st")));
    files.extend(lisp_files(&root().join("tests/lang")));
    files.extend(lisp_files(&root().join("tests/st")));
    files.extend(lisp_files(&root().join("src/lang/lc")));
    files
        .into_iter()
        .map(|p| (p.display().to_string(), std::fs::read_to_string(&p).unwrap()))
        .collect()
}

/// Programme : prélude, compilateur Lisp, puis `driver` (le texte à traiter est l'élément de
/// démarrage 0 : `(lc-boot-item 0)`, longueur `lc-boot-len`).
fn program(driver: &str) -> Compiled {
    let mut srcs: Vec<(&str, &str)> = LISP_COMPILER.to_vec();
    srcs.push(("driver.lisp", driver));
    let opts = CompileOptions {
        heap_cells: 1 << 23,
        prelude: true,
        spare_globals: 0,
    };
    compile_named(&srcs, &opts).unwrap_or_else(|e| panic!("{e}"))
}

/// Sortie texte (octets) du programme sur l'entrée `input`.
fn run(c: &Compiled, input: &str) -> Vec<u8> {
    let mut vm = c.vm(1 << 20).unwrap();
    vm.set_boot_items(vec![input.as_bytes().to_vec()]);
    vm.run().unwrap_or_else(|e| panic!("{e}: {:?}", c.detailed_backtrace(&vm)));
    vm.text()
}

const PUT_BYTES: &str = "(define (put-bytes p n) (let ((i 0)) (while (< i n) (putchar (load u8 (+ p i))) (set! i (+ i 1)))))\n";

#[test]
fn the_reader_matches_the_rust_reader() {
    let c = program(&format!(
        "{PUT_BYTES}(let ((src (lc-boot-item 0)) (b (sb-new))) (lc-dump-source! b src lc-boot-len) (put-bytes (sb-str b) (sb-len b)))"
    ));
    let mut cases: Vec<(String, String)> = corpus();
    let edge = [
        "(a (b c) \"d\\n\\t\\r\\\\\\\"\\0e\" #\\a #\\newline #\\space #\\tab #\\nul #\\return #\\( #\\) 12 -7 +5 0x1F -0xff)",
        "9223372036854775807 -9223372036854775808 0x7fffffffffffffff -0x8000000000000000",
        "9223372036854775808",
        "-9223372036854775809",
        "0x8000000000000000",
        "- + 0x -0x a-b x0x1 1+ 12a ->x #\\é #\\a1",
        "(é \"漢字\" 😀 x)\u{a0}y\u{2003}z ; commentaire é\n(fin)",
        "(a\n  (b\n    c)) ; fin",
        "",
        "   ; seulement un commentaire",
        "\"pas fini",
        "\"\\q\"",
        "\"\\",
        "#a",
        "#\\",
        "#\\zork",
        ")",
        "(a (b)",
        "(a)) \"x",
        "(f 99999999999999999999)",
        "#\\Newline",
    ];
    cases.extend(edge.iter().enumerate().map(|(i, s)| (format!("cas {i}"), s.to_string())));
    let mut failures = Vec::new();
    for (name, text) in &cases {
        let lisp = String::from_utf8_lossy(&run(&c, text)).into_owned();
        let rust = vm::lang::reader::dump_source(text);
        if lisp != rust {
            let at = lisp.lines().zip(rust.lines()).position(|(a, b)| a != b).unwrap_or(0);
            failures.push(format!(
                "{name}: ligne {at}\n  lisp: {}\n  rust: {}",
                lisp.lines().nth(at).unwrap_or("<fin>"),
                rust.lines().nth(at).unwrap_or("<fin>")
            ));
        }
    }
    assert!(failures.is_empty(), "{} différences :\n{}", failures.len(), failures.join("\n"));
    assert!(cases.len() >= 70, "{}", cases.len());
}
