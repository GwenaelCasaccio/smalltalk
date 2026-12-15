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
    // 128 Mo : le runtime Smalltalk entier, compilé dans un seul tampon de sortie
    let opts = CompileOptions {
        heap_cells: 1 << 24,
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
    // comme la CLI `st` : runtime, compilateur Lisp, pilote
    let mut rt: Vec<(String, String)> = lisp_files(&root().join("st")).iter().map(|p| read(p)).collect();
    rt.extend(LISP_COMPILER.iter().map(|(n, t)| (n.to_string(), t.to_string())));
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
        // case : forme, clés (entières de [0, 4096), une fois), else en dernier
        "(case)",
        "(case 1)",
        "(case 1 2)",
        "(case 1 (1))",
        "(case 1 (() 2))",
        "(case 1 ((x) 2))",
        "(case 1 ((-1) 2))",
        "(case 1 ((4096) 2))",
        "(case 1 ((1 2) 3) ((2) 4))",
        "(case 1 (else 1) ((2) 3))",
        "(case nope ((1) 2))",
        "(case 1 ((1) nope))",
        "(call)",
        "()",
        "((f) 1)",
        "(f",
        "print",
        "(define (g) (let ((sys 1)) 1))",
        "(atomic-cas! 1 2)",
        "(mem-copy! 1 2)",
        "(aset! u8 1 2)",
        "(declare x)",
        "(declare ())",
        "(declare (oop-result f 1))",
        "(declare (a b) c)",
        "(define (f) (declare (a b)))",
        "(define (f declare) 1)",
        "(declare (a b)) (+ 1 nope)",
        // macros : forme, motif, modèle, appel qui ne correspond pas, profondeur, noms
        "(define-syntax m)",
        "(define-syntax (m) 1 2)",
        "(define-syntax (1 a) a)",
        "(define-syntax () 1)",
        "(+ 1 2) (define-syntax (m a) a)",
        "(define-syntax (m ... a) a)",
        "(define-syntax (m a ... b) a)",
        "(define-syntax (m (a ...) ...) a)",
        "(define-syntax (m a a) a)",
        "(define-syntax (m 1) 1)",
        "(define-syntax (m a ...) (a))",
        "(define-syntax (m a) (a ...))",
        "(define-syntax (m a) ...)",
        "(define-syntax (m a b) a)\n(m 1)",
        "(define-syntax (m (a b)) a)\n(m 1)",
        "(define-syntax (m (a b)) a)\n(m (1 2 3))",
        "(define-syntax (m a) (m a))\n(m 1)",
        "(define (m) 1)\n(define-syntax (m) 1)",
        "(define-syntax (m) 1)\n(define m 2)",
        "(define-syntax (if a) a)",
        "(define (f) (define-syntax (m) 1))",
        "(define-syntax (m x) (+ x nope))\n(define (f) (m 1))",
        "(define-syntax (m) 1)\n(print m)",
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
        // pliage : réussi ou laissé (dépassement, division par 0, décalage), éléments neutres, regroupement
        "(define (f x) (+ (+ 1 (* 2 3)) (/ 7 0) (mod 7 0) (/ -9223372036854775808 -1) (mod -9223372036854775808 -1) (+ 9223372036854775807 1) (- -9223372036854775808 1) (* 4611686018427387904 2) (<< 1 64) (<< 1 -1) (>> -8 1) (>>> -8 60) (- 3) (- -9223372036854775808) (not 0) (not 5) (< 1 2) (= 2 2) (!= 1 1) (& 12 10) (| 12 3) (^ 5 1) (>= 1 1) (<= 2 1) (> 3 4) (* x 1) (/ x 1) (+ x 0) (- x 0) (| x 0) (^ x 0) (<< x 0) (>> x 0) (>>> x 0) (+ 0 x) (| 0 x) (^ 0 x) (* 1 x) (+ 5 x) (- x 3) (- x -9223372036854775808) (+ (+ x 3) 4) (+ (+ x -3) -4) (+ (+ x 3) -4) (+ (+ x 9223372036854775807) 1)))",
        "(define (f x) (+? 1 2 x) (+? 9223372036854775807 1 x) (-? -9223372036854775808 1 7) (*? 3 4 0) (*? x 2 0) (if 0 1 2) (if 3 1 2) (if 0 1) (while 0 (print 1)) (if x (if 1 2 3) 4))",
        // globales constantes : lues avant leur define (directement, par une fonction, par une adresse), modifiées
        "(define a 3) (define b 4) (set! b 5) (define (get-c) c) (print (get-c)) (define c 6) (define (k) d) (define p k) (print (call p)) (define d 2) (define e (+ 1 2)) (define g (get-c)) (define (f) (+ a b c d e g))",
        // inlining : arguments évalués dans l'ordre, paramètre affecté, globales et appels, locaux de l'appelé, cycle, return, trop gros
        "(define (sq x) (* x x)) (define (f y) (sq (+ y 1))) (define n 0) (define (tick) (set! n (+ n 1)) n) (define (sub a b) (- a b)) (define (g) (sub (tick) (tick))) (define (pair a b) (+ (* a 10) b)) (define (h x) (pair x (begin (set! x 5) x))) (define gl 1) (define (bump) (set! gl 7) 0) (define (hh a) (+ (bump) a)) (define (i) (hh gl)) (define (acc a) (let ((t (* a 2))) (set! a (+ a t)) a)) (define (j) (let ((s 0) (i 0)) (while (< i 4) (set! s (+ s (acc i))) (set! i (+ i 1))) s))",
        "(define (r n) (if (= n 0) 0 (r (- n 1)))) (define (q n) (return n)) (define (a1 n) (b1 n)) (define (b1 n) (if n (a1 (- n 1)) 0)) (define (big x) (+ x 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39)) (define (seven a b c d e f g) (+ a b c d e f g)) (define (u) (+ (r 3) (q 1) (a1 2) (big 1) (seven 1 2 3 4 5 6 7)))",
        "(declare) (declare (gc-safe-point f g) (oop-result h)) (define (f) 1) (declare (x))",
        // macros : utilisée avant sa définition, variables répétées (aucune, plusieurs), motifs
        // imbriqués, modèle qui se développe en macro, introduit un local, position de l'appel
        "(define (f x) (my-when (> x 1) (print x) (* x 2)) (my-when x))\n(define-syntax (my-when c body ...) (if c (begin body ...) 0))\n(define-syntax (rep-times (i n) body ...) (let ((i 0)) (while (< i n) body ... (set! i (+ i 1)))))\n(define-syntax (twice (a) b) (begin (my-when a b) (my-when a b)))\n(define-syntax (swap! a b) (let ((tmp a)) (set! a b) (set! b tmp)))\n(define (g) (let ((s 0) (p 1) (q 2)) (rep-times (k 4) (set! s (+ s k))) (twice (s) (print \"x\")) (swap! p q) (+ s p)))\n(rep-times (j 2) (print j))",
        "(define (inner x) (* x 3)) (define (mid x) (inner (+ x 1))) (define (outer x) (mid (mid x))) (define k 4) (define (uses-k) (+ k (mid k))) (define (wr) (set! k 5))",
        // argument d'adresse qui contient une lecture typée : (store (+ s (load u8 p)) v) ; aref, aset!
        "(define (f p s) (store (+ s (* 8 (load u8 (+ p 1)))) 1) (store u16 (+ s (load u8 p)) (load u16 s)) (aset! u8 (+ s (load u8 p)) (load u8 p) 7) (aref u32 (+ s (load u8 p)) (load u8 (+ p 1))))",
        // case : valeur et effet, sans défaut, clés caractères, clauses qui inlinent (locaux), clé 4095
        "(define (sq x) (let ((t (* x x))) t)) (define (f c) (case c ((0) (sq c)) ((1 #\\a) (sq (+ c 1)) 2) ((7) (let ((u 3)) (+ u c))) (else (sq 9)))) (define (g c) (case (+ c 1) ((2) 1)) (case c ((0) (print 1)) ((4095) (print 2))) 0) (define (h c) (case c ((3) 1) (else (case c ((4) 2) (else 3)))))",
    ];
    for (i, e) in ok.iter().enumerate() {
        v.push((format!("forme {i}"), vec![("p.lisp".into(), e.to_string())]));
    }
    v
}

/// Analyse (et optimisation si `optimize`) de chaque programme par le Lisp et par Rust.
fn compare_programs(optimize: bool) {
    let c = program(&format!(
        "{PUT_BYTES}(let ((b (sb-new))) (lc-analyze-boot-items! b {}) (put-bytes (sb-str b) (sb-len b)))",
        optimize as u8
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
        let rust = vm::lang::astdump::analyze_sources(&named, &opts, optimize);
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
                lisp.lines().nth(at).unwrap_or("<fin>").chars().take(400).collect::<String>(),
                rust.lines().nth(at).unwrap_or("<fin>").chars().take(400).collect::<String>()
            ));
        }
    }
    assert!(failures.is_empty(), "{} différences :\n{}", failures.len(), failures.join("\n"));
}

#[test]
fn the_analyzer_matches_the_rust_analyzer() {
    compare_programs(false);
}

#[test]
fn the_optimizer_matches_the_rust_optimizer() {
    compare_programs(true);
}

#[test]
fn the_code_generator_matches_the_rust_compiler() {
    let c = program(&format!(
        "{PUT_BYTES}(let ((b (sb-new))) (lc-compile-boot-items! b) (put-bytes (sb-str b) (sb-len b)))"
    ));
    let mut failures = Vec::new();
    let mut compared = 0;
    for (name, srcs) in &programs() {
        let expect_error = name.starts_with("erreur") || name.contains("/err_unclosed") || name.contains("/err_unknown_var");
        if expect_error {
            continue;
        }
        let (heap, spare) = (4096u64, 16u64);
        let opts = CompileOptions {
            heap_cells: heap,
            prelude: true,
            spare_globals: spare,
        };
        let named: Vec<(&str, &str)> = srcs.iter().map(|(n, t)| (n.as_str(), t.as_str())).collect();
        let rust = compile_named(&named, &opts).unwrap_or_else(|e| panic!("{name}: {e}"));
        let mut items: Vec<Vec<u8>> = Vec::new();
        let prelude = vm::lang::prelude_sources();
        items.push(format!("{} {heap} {spare}", prelude.len() + srcs.len()).into_bytes());
        for (n, t) in prelude.iter() {
            items.push(n.as_bytes().to_vec());
            items.push(t.as_bytes().to_vec());
        }
        for (n, t) in srcs {
            items.push(n.as_bytes().to_vec());
            items.push(t.as_bytes().to_vec());
        }
        let mut vm = c.vm(1 << 20).unwrap();
        vm.set_boot_items(items);
        vm.run().unwrap_or_else(|e| panic!("{name}: {e}: {:?}", c.detailed_backtrace(&vm)));
        let out = vm.text();
        let nl = out.iter().position(|&b| b == b'\n').unwrap();
        let header = String::from_utf8_lossy(&out[..nl]).into_owned();
        let nums: Vec<usize> = header
            .split(' ')
            .map(|x| x.parse().unwrap_or_else(|_| panic!("{name}: {header}")))
            .collect();
        let code = &out[nl + 1..nl + 1 + nums[0]];
        let dbg = &out[nl + 1 + nums[0]..nl + 1 + nums[0] + nums[1]];
        let rust_code: Vec<u8> = rust.code.iter().flat_map(|i| i.encode()).flat_map(|w| w.to_le_bytes()).collect();
        if code != rust_code.as_slice() {
            let at = (0..code.len().min(rust_code.len()))
                .find(|&i| code[i] != rust_code[i])
                .unwrap_or(code.len().min(rust_code.len()))
                / 24;
            let show = |b: &[u8]| {
                b.get(at * 24..at * 24 + 24).map_or("<fin>".to_string(), |w| {
                    let w = |k: usize| u64::from_le_bytes(w[8 * k..8 * k + 8].try_into().unwrap());
                    vm::Instr::decode([w(0), w(1), w(2)]).map_or("?".to_string(), |i| i.to_string())
                })
            };
            failures.push(format!(
                "{name}: code, instruction {at} ({}) : lisp {} / rust {} ; tailles {} / {}",
                rust.debug
                    .function_at(at as u64)
                    .map_or("?".to_string(), |f| rust.debug.functions[f].name.clone()),
                show(code),
                show(&rust_code),
                code.len() / 24,
                rust_code.len() / 24
            ));
        } else if dbg != rust.debug.encode().as_slice() {
            let lisp = vm::lang::debug::DebugInfo::decode(dbg);
            failures.push(format!(
                "{name}: métadonnées différentes ({})",
                match lisp {
                    Err(e) => e,
                    Ok(l) => {
                        let r = &rust.debug;
                        if l.files != r.files {
                            "sources".into()
                        } else if l.functions != r.functions {
                            let i = l.functions.iter().zip(&r.functions).position(|(a, b)| a != b).unwrap_or(0);
                            format!("fonction {i} : {:?} / {:?}", l.functions.get(i), r.functions.get(i))
                        } else if l.lines != r.lines {
                            "lignes".into()
                        } else if l.globals != r.globals {
                            "globales".into()
                        } else {
                            "structures".into()
                        }
                    }
                }
            ));
        } else if nums[2] as u64 != rust.memory_cells {
            failures.push(format!("{name}: cellules {} / {}", nums[2], rust.memory_cells));
        }
        compared += 1;
    }
    assert!(failures.is_empty(), "{} différences :\n{}", failures.len(), failures.join("\n"));
    assert!(compared > 30, "{compared}");
}

/// Unités compilées à l'exécution, l'une après l'autre : le changement calculé par le compilateur
/// Lisp (`lc-unit-compile`) doit être celui qu'applique le service Rust (code ajouté, instructions
/// remplacées, octets écrits, entrée, métadonnées ajoutées ; ou le même message d'erreur).
const UNIT_DRIVER: &str = r#"
(define (sq x) (* x x))
(define (use-sq y) (+ (sq y) 1))
(define (callee a) (return (+ a 100)))
(define (caller z) (return (callee z)))
(define (via-pointer) (return (call callee 1)))
(define k 10)
(define (uses-k) (+ k 1))
(define (two-a x) (sq x)) (define (two-b x) (* 2 x))
(struct pt x (y i16))
(define lim 7) (define (use-lim0 y) (+ y lim))
(define (bigp x) (return x)) (define (bigp-user y) (bigp y))
(define (hello) (put-str "salut"))

(define (say s) (put-str s) (putchar 10))
(define (num n) (let ((b (sb-new))) (dbg-sb-int! b n) (sb-str b)))

; compare le changement du compilateur Lisp à ce qu'a fait le service Rust ; rend 1 si identique
(define (check-unit name line src)
  (let ((size0 (dbg-code-size)) (n0 0) (snap 0) (cap (+ 64 (* 2 (strlen src)))) (buf 0) (ch 0) (args (sb-new))
        (r 0) (len 0) (res 0) (i 0) (j 0) (n 0) (pmap (hash-new 0)) (changed 0) (s 0) (a 0) (ok 1) (used 0))
    (set! n0 (dbg-read-code! 0 size0))
    (set! snap (xmalloc (* 24 n0)))
    (mem-copy! snap dbg-code (* 24 n0))
    (set! buf (xmalloc cap))
    (set! ch (lc-unit-compile name line src buf cap))
    ; tampon trop petit (chaînes des dépendants) : la place demandée, pour les deux compilateurs
    (if (and (= ch 0) (> (dbg-strings-needed lc-u-message) 0))
        (begin
          (set! cap (dbg-strings-needed lc-u-message))
          (set! buf (xmalloc cap))
          (set! ch (lc-unit-compile name line src buf cap))))
    (dbg-sb-int! args buf) (sb-putc! args 32) (dbg-sb-int! args cap) (sb-putc! args 32)
    (dbg-sb-int! args line) (sb-putc! args 32) (sb-puts! args name)
    (set! r (sys 66 src (strlen src) (sb-str args) (sb-len args)))
    (set! len (sys 20 0 0 0 0))
    (set! res (xmalloc (+ len 1)))
    (sys 21 res len 0 0)
    (store u8 (+ res len) 0)
    (cond ((and (< r 0) (= ch 0))
           (if (= (strcmp res lc-u-message) 0)
               (begin (put-str "(") (put-str res) (put-str ") ") (say "ok erreur"))
               (begin (say (lc-m (lc-m "diff message lisp « " lc-u-message " »") " rust « " (lc-m res " »" ""))) (set! ok 0))))
          ((< r 0) (say (lc-m "diff rust en erreur : " res "")) (set! ok 0))
          ((= ch 0) (say (lc-m "diff lisp en erreur : " lc-u-message "")) (set! ok 0))
          (else
           (if (!= r (lc-change-entry ch)) (begin (say "diff entrée") (set! ok 0)))
           ; code ajouté
           (set! n (vec-len (lc-change-code-op ch)))
           (if (!= (dbg-code-size) (+ size0 n)) (begin (say (lc-m "diff taille du code, lisp " (num n) "")) (set! ok 0)))
           (if ok
               (begin
                 (dbg-read-code! size0 n)
                 (while (< i n)
                   (if (or (!= (dbg-code-op i) (vec-get (lc-change-code-op ch) i)) (!= (dbg-code-a i) (vec-get (lc-change-code-a ch) i))
                           (!= (dbg-code-b i) (vec-get (lc-change-code-b ch) i)))
                       (begin (if ok (say (lc-m "diff code à " (num (+ size0 i)) ""))) (set! ok 0)))
                   (set! i (+ i 1)))))
           ; instructions remplacées : exactement les patchs du Lisp (sauts aux nouvelles entrées)
           (set! i 0)
           (while (< i (vec-len (lc-change-patch-addr ch)))
             (hash-put! pmap (+ (vec-get (lc-change-patch-addr ch) i) 1) (vec-get (lc-change-patch-target ch) i))
             (set! i (+ i 1)))
           (dbg-read-code! 0 n0)
           (set! i 0)
           (while (< i n0)
             (if (!= (mem-cmp (+ snap (* 24 i)) (+ dbg-code (* 24 i)) 24) 0)
                 (begin
                   (set! changed (+ changed 1))
                   (if (or (not (hash-has pmap (+ i 1))) (!= (dbg-code-op i) lc-i-jump) (!= (dbg-code-a i) (hash-get pmap (+ i 1))))
                       (begin (say (lc-m "diff patch à " (num i) "")) (set! ok 0)))))
             (set! i (+ i 1)))
           (if (!= changed (hash-count pmap)) (begin (say (lc-m "diff nombre de patchs, rust " (num changed) "")) (set! ok 0)))
           ; octets écrits : les chaînes complétées de zéros, rien d'autre
           (set! i 0)
           (while (< i (vec-len (lc-change-writes ch)))
             (set! a (vec-get (lc-change-writes ch) i))
             (set! s (vec-get (lc-change-writes ch) (+ i 1)))
             (if (!= (mem-cmp a (lc-str-text s) (lc-str-len s)) 0) (begin (say "diff chaîne") (set! ok 0)))
             (set! j (lc-str-len s))
             (while (< j (* 8 (/ (+ (lc-str-len s) 8) 8)))
               (if (load u8 (+ a j)) (begin (say "diff fin de chaîne") (set! ok 0)))
               (set! j (+ j 1)))
             (set! used (+ (- a buf) (* 8 (/ (+ (lc-str-len s) 8) 8))))
             (set! i (+ i 2)))
           (set! j used)
           (while (< j cap)
             (if (load u8 (+ buf j)) (begin (say "diff tampon") (set! ok 0) (set! j cap)))
             (set! j (+ j 1)))
           ; métadonnées ajoutées
           (if (or (!= len (sb-len (lc-change-delta ch))) (!= (mem-cmp res (sb-str (lc-change-delta ch)) len) 0))
               (begin (say (lc-m "diff métadonnées, longueurs rust " (num len) (lc-m " lisp " (num (sb-len (lc-change-delta ch))) ""))) (set! ok 0)))
           (if ok (begin (lc-unit-accept! ch) (say "ok")))))
    ok))

(let ((cfg (lc-boot-item 0)) (n 0) (i 0) (name 0) (line 0) (src 0))
  (set! n (lc-dec-value cfg))
  (while (< i n)
    (set! name (lc-boot-item (+ 1 (* 3 i))))
    (set! line (lc-dec-value (lc-boot-item (+ 2 (* 3 i)))))
    (set! src (lc-boot-item (+ 3 (* 3 i))))
    (put-str name) (put-str ": ")
    (check-unit name line src)
    (set! i (+ i 1))))
"#;

#[test]
fn units_compile_like_the_rust_service() {
    let mut srcs: Vec<(&str, &str)> = LISP_COMPILER.to_vec();
    srcs.push(("driver.lisp", UNIT_DRIVER));
    // 256 Mo : chaque unité copie tout le code (comparaison des patchs) et la mémoire Lisp
    // n'est jamais rendue
    let opts = CompileOptions {
        heap_cells: 1 << 25,
        prelude: true,
        spare_globals: 12,
    };
    let c = compile_named(&srcs, &opts).unwrap_or_else(|e| panic!("{e}"));
    let units: &[(&str, u32, &str)] = &[
        ("u1", 1, "(define (fact n) (if (< n 2) 1 (* n (fact (- n 1))))) (fact 10)"),
        ("u2", 1, "(define total 5) (set! total (+ total (fact 3))) total"),
        ("u3", 1, "(strlen \"bonjour\") \"\" \"abcdefgh\" \"a\\0b\""),
        ("u4", 1, "(let ((p (malloc (sizeof pt)))) (set-pt-y! p -3) (pt-y p))"),
        (
            "u5",
            1,
            "(struct seg (a pt) (b pt)) (define (seg-sum s) (+ (pt-x (seg-a s)) (pt-y (seg-b s)))) (sizeof seg)",
        ),
        // erreurs : position, structure déjà déclarée, deux définitions, arité sans les appelants
        ("e1", 1, "(define (f x) x)\n(+ 1 nope)"),
        ("e2", 1, "(struct pt a)"),
        ("e3", 1, "(define (h) 1) (define (h) 2)"),
        ("e4", 1, "(define (callee a b) (return (+ a b)))"),
        // redéfinitions : inlining (use-sq, two-a sur la même ligne que two-b), globale pliée,
        // appels directs et adresse prise, deux fois de suite, arité avec ses appelants
        ("r1", 1, "(define (sq x) (+ x x))"),
        ("r2", 1, "(set! k 20)"),
        ("r3", 1, "(define (callee a) (return (+ a 1000)))"),
        ("r4", 1, "(define (callee a) (return (+ a 5000)))"),
        (
            "r5",
            1,
            "(define (callee a b) (return (+ a b))) (define (caller z) (return (callee z 7))) (define (via-pointer) (return 0))",
        ),
        ("r6", 1, "(define (sq x) (* x x x))"),
        // une fonction de l'unité inlinée dans une autre de l'unité, puis redéfinie
        ("i1", 1, "(define (tiny a) (+ a 1)) (define (user b) (tiny (tiny b)))"),
        ("i2", 1, "(define (tiny a) (+ a 2))"),
        // fonction recompilée depuis son fichier (ligne de départ)
        ("driver.lisp", 9, "(define (two-b x) (* 3 x))"),
        // une fonction du prélude très inlinée (vec-get) : dépendants partout, compilateur compris
        ("v1", 1, "(define (vec-get v i) (aref (vec-data v) i))"),
        // macros : définie par une unité, employée par une autre (retrouvée dans les sources),
        // redéfinie, nom déjà pris
        (
            "m1",
            1,
            "(define-syntax (add3 a b c) (+ a (+ b c)))\n(define (m-use) (add3 1 2 3)) (m-use)",
        ),
        ("m2", 1, "(define (m-use2 x) (add3 x x x)) (m-use2 4)"),
        ("m3", 1, "(define-syntax (add3 a b c) (* a (* b c)))\n(add3 2 3 4)"),
        ("m4", 1, "(define-syntax (fact n) n)"),
        // qualité du code du démarrage : fonction déjà présente inlinée (sq, redéfinie par r6),
        // globale pliée (lim), puis sq redéfinie et lim écrite (use-lim recompilée) ; fonction
        // grossie (un `return`) puis redevenue petite : use-lim l'inline de nouveau ; fonction
        // jamais inlinée redéfinie petite (appelants gardés) ; corps avec chaîne
        ("x1", 1, "(define (use-lim y) (+ (sq y) lim)) (use-lim 2)"),
        ("x2", 1, "(define (sq x) (- x 1))"),
        ("x3", 1, "(set! lim 9)"),
        ("x4", 1, "(define (sq x) (return (* x 4)))"),
        ("x6", 1, "(define (sq x) (+ x 3))"),
        ("x7", 1, "(define (bigp x) x)"),
        ("x5", 1, "(define (greet) (hello)) (define (greet2) (use-lim0 (bigp 1)))"),
        // réserve de globales épuisée
        (
            "g1",
            1,
            "(define a1 1) (define a2 2) (define a3 3) (define a4 4) (define a5 5) (define a6 6) (define a7 7) (define a8 8) (define a9 9) (define a10 10) (define a11 11) (define a12 12) (define a13 13) (define a14 14) (define a15 15)",
        ),
    ];
    let mut items: Vec<Vec<u8>> = vec![units.len().to_string().into_bytes()];
    for (n, l, s) in units {
        items.push(n.as_bytes().to_vec());
        items.push(l.to_string().into_bytes());
        items.push(s.as_bytes().to_vec());
    }
    let mut vm = c.vm(1 << 20).unwrap();
    vm.set_boot_items(items);
    vm.run().unwrap_or_else(|e| panic!("{e}: {:?}", c.detailed_backtrace(&vm)));
    let out = String::from_utf8_lossy(&vm.text()).into_owned();
    let bad: Vec<&str> = out.lines().filter(|l| !l.ends_with(": ok") && !l.ends_with(" ok erreur")).collect();
    assert!(bad.is_empty(), "{out}");
    assert_eq!(out.lines().count(), units.len(), "{out}");
    // les erreurs attendues en sont vraiment
    for name in ["e1", "e2", "e3", "e4", "g1", "m4"] {
        assert!(
            out.lines()
                .any(|l| l.starts_with(&format!("{name}: (")) && l.ends_with(" ok erreur")),
            "{name}: {out}"
        );
    }
}

#[test]
fn the_lisp_compiler_applies_units_and_keeps_the_vm_in_sync() {
    let driver = r#"
(define (sq x) (* x x))
(define (use-sq y) (+ (sq y) 1))
(define (callee a) (return (+ a 100)))
(define (caller z) (return (callee z)))
(define k 10)
(define (uses-k) (+ k 1))
(define (show-error) (put-str dbg-compile-message) (putchar 10) (return 0))
(lc-use!)
(print (dbg-eval "a" "(define (twice x) (* 2 x)) (twice 21)"))
(print (dbg-eval "b" "(define g 5) (+ g (twice 1))"))
(print (dbg-eval "c" "(strlen \"bonjour\")"))
(print (use-sq 3))
(dbg-eval "d" "(define (sq x) (+ x x))")
(print (use-sq 3))
(dbg-eval "e" "(set! k 20)")
(print (uses-k))
(dbg-eval "f" "(define (callee a b) (return (+ a b)))")
(show-error)
; le service de la VM prend le relais, puis le compilateur Lisp : ils voient le même état
(lc-unuse!)
(print (dbg-eval "g" "(define (callee a) (return (+ a 1000)))"))
(print (caller 1))
(lc-use!)
(print (dbg-eval "h" "(define (callee a) (return (+ a 5000))) (+ g (twice 3))"))
(print (caller 1))
(print (dbg-eval "i" "(+ 1 nope)"))
(show-error)
(dbg-eval "j" "(define (inner v)\n  (let ((w (* v 2)))\n    (trap 4)\n    (return w)))\n(inner 21)")
"#;
    let mut srcs: Vec<(&str, &str)> = LISP_COMPILER.to_vec();
    srcs.push(("driver.lisp", driver));
    // 128 Mo : le runtime Smalltalk entier, compilé dans un seul tampon de sortie
    let opts = CompileOptions {
        heap_cells: 1 << 24,
        prelude: true,
        spare_globals: 16,
    };
    let c = compile_named(&srcs, &opts).unwrap_or_else(|e| panic!("{e}"));
    let mut vm = c.vm(1 << 20).unwrap();
    assert_eq!(vm.run(), Err(vm::VmError::Trap(4)));
    assert_eq!(vm.output(), [42, 7, 7, 10, 7, 21, 0, 1001, 11, 5001, 0]);
    let text = String::from_utf8_lossy(&vm.text()).into_owned();
    let lines: Vec<&str> = text.lines().collect();
    assert!(lines[0].contains("function `callee` expects 2 argument(s), got 1"), "{text}");
    assert_eq!(lines[1], "i:1:6: unknown variable `nope`");
    // le service de la VM connaît les unités compilées par le Lisp : piles d'appels de Rust
    let bt = c.detailed_backtrace(&vm);
    assert!(bt[0].starts_with("inner+") && bt[0].ends_with("(j:3) v=21 w=42"), "{bt:?}");
    assert!(bt[1].starts_with("(init) j+"), "{bt:?}");
    let info = vm::lang::debug::DebugInfo::decode(&vm.current_debug_info()).unwrap();
    let units: Vec<&str> = info.files.iter().map(|f| f.name.as_str()).filter(|n| n.len() == 1).collect();
    assert_eq!(units, ["a", "b", "c", "d", "e", "g", "h", "j"]);
}

/// Exécute un compilateur Lisp (code et métadonnées, `cells` cellules) sur `items` : rend le code
/// encodé, les métadonnées et les cellules qu'il produit.
fn self_compile(code: Vec<vm::Instr>, debug: Vec<u8>, cells: usize, items: &[Vec<u8>]) -> (Vec<u8>, Vec<u8>, u64) {
    let mut vm = vm::Vm::with_memory(code, cells + (1 << 20)).unwrap();
    vm.set_debug_info(debug);
    vm.set_boot_items(items.to_vec());
    vm.run().unwrap_or_else(|e| panic!("{e}"));
    let out = vm.text();
    let nl = out.iter().position(|&b| b == b'\n').unwrap();
    let header = String::from_utf8_lossy(&out[..nl]).into_owned();
    let nums: Vec<usize> = header
        .split(' ')
        .map(|x| x.parse().unwrap_or_else(|_| panic!("{header}")))
        .collect();
    let code = out[nl + 1..nl + 1 + nums[0]].to_vec();
    let dbg = out[nl + 1 + nums[0]..nl + 1 + nums[0] + nums[1]].to_vec();
    (code, dbg, nums[2] as u64)
}

fn decode_code(bytes: &[u8]) -> Vec<vm::Instr> {
    bytes
        .chunks(24)
        .map(|c| {
            let w = |k: usize| u64::from_le_bytes(c[8 * k..8 * k + 8].try_into().unwrap());
            vm::Instr::decode([w(0), w(1), w(2)]).unwrap()
        })
        .collect()
}

#[test]
fn the_lisp_compiler_reaches_a_fixed_point() {
    // le programme : prélude, compilateur Lisp, pilote qui compile les sources reçues
    let driver = format!("{PUT_BYTES}(let ((b (sb-new))) (lc-compile-boot-items! b) (put-bytes (sb-str b) (sb-len b)))\n");
    let mut srcs: Vec<(&str, &str)> = LISP_COMPILER.to_vec();
    srcs.push(("driver.lisp", &driver));
    let (heap, spare) = (1u64 << 23, 0u64);
    let opts = CompileOptions {
        heap_cells: heap,
        prelude: true,
        spare_globals: spare,
    };
    // C1 : compilé par le compilateur Rust
    let c1 = compile_named(&srcs, &opts).unwrap();
    let prelude = vm::lang::prelude_sources();
    let mut items: Vec<Vec<u8>> = vec![format!("{} {heap} {spare}", prelude.len() + srcs.len()).into_bytes()];
    for (n, t) in prelude.iter().chain(srcs.iter()) {
        items.push(n.as_bytes().to_vec());
        items.push(t.as_bytes().to_vec());
    }
    let c1_code: Vec<u8> = c1.code.iter().flat_map(|i| i.encode()).flat_map(|w| w.to_le_bytes()).collect();
    // L1 : le programme compilé par lui-même (C1 en marche) = C1
    let (l1_code, l1_dbg, l1_cells) = self_compile(c1.code.clone(), c1.debug.encode(), c1.memory_cells as usize, &items);
    assert_eq!(l1_cells, c1.memory_cells);
    assert!(l1_code == c1_code, "L1 diffère de C1 (code)");
    assert!(l1_dbg == c1.debug.encode(), "L1 diffère de C1 (métadonnées)");
    // L2 : le code produit par le compilateur Lisp, exécuté, se recompile à l'identique
    let (l2_code, l2_dbg, l2_cells) = self_compile(decode_code(&l1_code), l1_dbg.clone(), l1_cells as usize, &items);
    assert_eq!(l2_cells, l1_cells);
    assert!(l2_code == l1_code, "L2 diffère de L1 (code)");
    assert!(l2_dbg == l1_dbg, "L2 diffère de L1 (métadonnées)");
    assert!(l1_code.len() / 24 > 10_000, "{}", l1_code.len() / 24);
}
