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

/// Programmes complets (sources sans le prélude) : chaque programme de tests/lang, le runtime
/// Smalltalk, le compilateur Lisp, et des programmes en erreur.
fn programs() -> Vec<(String, Vec<(String, String)>)> {
    let read = |p: &Path| (p.display().to_string(), std::fs::read_to_string(p).unwrap());
    let mut v: Vec<(String, Vec<(String, String)>)> = Vec::new();
    v.push(("prélude seul".into(), Vec::new()));
    for p in lisp_files(&root().join("tests/lang")) {
        v.push((p.display().to_string(), vec![read(&p)]));
    }
    let mut rt: Vec<(String, String)> = lisp_files(&root().join("st")).iter().map(|p| read(p)).collect();
    rt.push(("(pilote)".into(), "(st-cli-main!)\n".into()));
    v.push(("runtime Smalltalk".into(), rt));
    v.push((
        "compilateur Lisp".into(),
        lisp_files(&root().join("src/lang/lc")).iter().map(|p| read(p)).collect(),
    ));
    let errors = [
        "(define)",
        "(define ())",
        "(define (1 x) x)",
        "(define (f x x) x)",
        "(define (f if) 1)",
        "(define (f) 1) (define (f) 2)",
        "(define x 1) (define x 2)",
        "(define x 1 2)",
        "(define (f) (define (g) 1))",
        "(+ 1 nope)",
        "(set! nope 1)",
        "(define (f) 1) (set! f 2)",
        "(if 1)",
        "(if 1 2 3 4)",
        "(while)",
        "(return 1)",
        "(define (f) (return 1 2))",
        "(load i9 1)",
        "(load 1 2 3)",
        "(trap -1)",
        "(trap x)",
        "(print)",
        "(sizeof nope)",
        "(struct pt x) (offset pt y)",
        "(struct pt x) (struct pt y)",
        "(struct u8 x)",
        "(struct s (x zork))",
        "(struct s (x u8 1))",
        "(struct s x x)",
        "(struct)",
        "(struct s x) (define s-x 1)",
        "(define (f) (struct s x))",
        "(else 1)",
        "(-)",
        "(+? 1 2)",
        "(< 1)",
        "(nope 1)",
        "(define (f a) a) (f 1 2)",
        "(struct pt x) (pt-x 1 2)",
        "(let x 1)",
        "(let ((x)) x)",
        "(let ((if 1)) 1)",
        "(cond)",
        "(cond (1))",
        "(cond (else 1) (2 3))",
        "(call)",
        "()",
        "((f) 1)",
        "(f",
        "print",
        "(define (g) (let ((sys 1)) 1))",
        "(atomic-cas! 1 2)",
        "(mem-copy! 1 2)",
        "(aset! u8 1 2)",
    ];
    for (i, e) in errors.iter().enumerate() {
        v.push((format!("erreur {i}: {e}"), vec![("e.lisp".into(), e.to_string())]));
    }
    let ok = [
        "(struct pt x (y i16)) (struct seg (a pt) (b pt) (t u8)) (define (f p) (+ (pt-y (seg-b p)) (offset seg t) (sizeof seg) (sizeof u16)))",
        "(define g 1) (let ((a 1)) (let ((b (+ a 2))) (set! g (* a b)))) (define (h x) (let ((y x)) (let ((y 2)) (set! x y)) y))",
        "(define (f p) (atomic-cas! p 1 2)) (atomic-cas! 8 1 2) (define (k) (cond ((= 1 2) 3) ((< 1 2) 4 5) (else 6)))",
        "(+) (*) (&) (|) (^) (- 5) (+ 1) (+ 1 2 3 4) (& 1 2 3) (- 1 2 3) (+? 1 2 3) (-? 1 2 3) (*? 1 2 3)",
        "(define (f a) (aref u16 a 3)) (define (g a) (aset! a 2 7)) (define (h a) (aref a 1)) (assert (= 1 1)) (trap 5)",
        "\"abc\" \"abc\" \"a\\0b\" \"\" (define (f) \"abc\")",
        "(define (f) (call f)) (set-handler 3 f) (define x f) (define (g) (return)) (define (h) (if 1 (return 2)) 3)",
    ];
    for (i, e) in ok.iter().enumerate() {
        v.push((format!("forme {i}"), vec![("p.lisp".into(), e.to_string())]));
    }
    v
}

#[test]
fn the_analyzer_matches_the_rust_analyzer() {
    let c = program(&format!(
        "{PUT_BYTES}(let ((b (sb-new))) (lc-analyze-boot-items! b) (put-bytes (sb-str b) (sb-len b)))"
    ));
    let opts = CompileOptions {
        heap_cells: 0,
        prelude: true,
        spare_globals: 0,
    };
    let mut failures = Vec::new();
    let progs = programs();
    for (name, srcs) in &progs {
        let mut items: Vec<Vec<u8>> = Vec::new();
        let prelude = vm::lang::prelude_sources();
        items.push((prelude.len() + srcs.len()).to_string().into_bytes());
        for (_, t) in prelude.iter() {
            items.push(t.as_bytes().to_vec());
        }
        for (_, t) in srcs {
            items.push(t.as_bytes().to_vec());
        }
        let mut vm = c.vm(1 << 20).unwrap();
        vm.set_boot_items(items);
        vm.run().unwrap_or_else(|e| panic!("{name}: {e}: {:?}", c.detailed_backtrace(&vm)));
        let lisp = String::from_utf8_lossy(&vm.text()).into_owned();
        let named: Vec<(&str, &str)> = srcs.iter().map(|(n, t)| (n.as_str(), t.as_str())).collect();
        let rust = vm::lang::astdump::analyze_sources(&named, &opts, false);
        // un programme d'erreur échoue vraiment, les autres s'analysent vraiment
        let expect_error = name.starts_with("erreur") || name.contains("/err_unclosed") || name.contains("/err_unknown_var");
        assert_eq!(
            rust.starts_with("error"),
            expect_error,
            "{name}: {}",
            rust.lines().next().unwrap_or("")
        );
        if name == "runtime Smalltalk" {
            assert!(rust.lines().count() > 5000, "{}", rust.lines().count());
        }
        if lisp != rust {
            let at = lisp
                .lines()
                .zip(rust.lines())
                .position(|(a, b)| a != b)
                .unwrap_or(lisp.lines().count().min(rust.lines().count()));
            failures.push(format!(
                "{name}: ligne {at}\n  lisp: {}\n  rust: {}",
                lisp.lines().nth(at).unwrap_or("<fin>").chars().take(300).collect::<String>(),
                rust.lines().nth(at).unwrap_or("<fin>").chars().take(300).collect::<String>()
            ));
        }
    }
    assert!(failures.is_empty(), "{} différences :\n{}", failures.len(), failures.join("\n"));
}
