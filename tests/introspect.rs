//! Introspection du Lisp par lui-même (prélude `debug.lisp`) : le compilateur Rust sert d'oracle
//! (désassembleur, mnémoniques, piles d'appels, métadonnées).

use vm::instr::{Instr, OPCODES};
use vm::lang::{CompileOptions, Compiled, compile_named};

fn compiled(src: &str) -> Compiled {
    let opts = CompileOptions {
        heap_cells: 1 << 17,
        prelude: true,
        spare_globals: 64,
    };
    compile_named(&[("prog.lisp", src)], &opts).unwrap_or_else(|e| panic!("compile error: {e}"))
}

/// Texte écrit par le programme, et la VM (pour comparer à ce que voit Rust).
fn run(c: &Compiled) -> (String, vm::Vm) {
    let mut vm = c.vm(1 << 14).unwrap();
    let r = vm.run();
    let text = String::from_utf8(vm.text()).unwrap();
    assert!(r.is_ok() || matches!(r, Err(vm::VmError::Trap(_))), "{r:?} {text}");
    (text, vm)
}

fn text(src: &str) -> String {
    run(&compiled(src)).0
}

#[test]
fn the_lisp_disassembler_matches_the_vm_disassembler() {
    // tout le programme, prélude compris : même texte à l'octet près
    let src = "(define (f x) (if (< x 0) (- x) (let ((i 0)) (while (< i x) (set! i (+ i 1))) i)))
               (define (g) (call f 3))
               (print (g))
               (dbg-disasm-range-into! (dbg-out-reset!) 0 (dbg-code-size))
               (put-str (sb-str dbg-out))";
    let c = compiled(src);
    let (text, _) = run(&c);
    assert_eq!(text, c.disasm());
    // une seule fonction : sa section du listing
    let c = compiled("(define (f x) (while (> x 0) (set! x (- x 1))) x) (dbg-disasm \"f\") (print (dbg-disasm \"absente\"))");
    let (text, vm) = run(&c);
    let full = c.disasm();
    let start = full.find("\nf:\n").unwrap() + 1;
    let section: String = full[start..]
        .lines()
        .take_while(|l| !l.ends_with(':') || l.starts_with("f:") || l.starts_with('L'))
        .map(|l| format!("{l}\n"))
        .collect();
    assert_eq!(text, section);
    assert_eq!(vm.output(), [0]);
}

#[test]
fn every_opcode_has_the_vm_mnemonic_and_operands() {
    // chaque opcode, opérandes 5 et 2 quand il en a : même texte que Display de Instr
    let c = compiled(
        "(let ((op 0) (b (sb-new)))
           (while (< op (dbg-opcode-count))
             (dbg-instr-into! b op 5 2 0)
             (sb-putc! b 10)
             (set! op (+ op 1)))
           (put-str (sb-str b)))",
    );
    let (text, _) = run(&c);
    let want: String = (0..OPCODES)
        .map(|op| {
            let i = [[op, 5, 2], [op, 5, 0], [op, 0, 0]].into_iter().find_map(Instr::decode).unwrap();
            format!("{i}\n")
        })
        .collect();
    assert_eq!(text, want);
    assert_eq!(text.lines().count() as u64, OPCODES);
}

#[test]
fn the_lisp_backtrace_matches_the_rust_backtrace() {
    let src = "(define (leaf a b)
  (let ((q (+ a b)) (r 0))
    (dbg-backtrace)
    (trap 3)
    (return q)))
(define (node n)
  (let ((m (* n 3)))
    (return (leaf n m))))
(define (top) (return (node -4)))
(top)
";
    let c = compiled(src);
    let (text, vm) = run(&c);
    let rust = c.detailed_backtrace(&vm);
    let lisp: Vec<&str> = text.lines().collect();
    assert_eq!(lisp.len(), rust.len());
    // le cadre le plus interne : à l'appel de dbg-backtrace dans Lisp, au trap pour Rust
    let strip = |s: &str| s.split_once(' ').map(|(_, rest)| rest.to_string()).unwrap();
    assert!(lisp[0].starts_with("#0 leaf+"), "{}", lisp[0]);
    assert!(lisp[0].ends_with("(prog.lisp:3) a=-4 b=-12 q=-16 r=0"), "{}", lisp[0]);
    assert!(rust[0].ends_with("(prog.lisp:4) a=-4 b=-12 q=-16 r=0"), "{}", rust[0]);
    for (i, (l, r)) in lisp.iter().zip(&rust).enumerate().skip(1) {
        assert_eq!(*l, format!("#{i} {r}"), "cadre {i}");
    }
    assert_eq!(strip(lisp[1]), strip(&format!("#1 {}", rust[1])));
    assert!(lisp[3].starts_with("#3 main+"), "{}", lisp[3]);
}

#[test]
fn metadata_queries_from_lisp() {
    let src = "(struct pt x (y i16))
(struct box (lo pt) (hi pt) (tag u8) (s i8) (w u16) (z u32) (n i32))
(define counter 41)
(let ((hidden 3)) (print hidden))
(define (twice v)
  (return (* 2 v)))
(define (show)
  (let ((f (dbg-function-named \"twice\")) (b (sb-new)))
    (print (= (dbg-function-at (dbg-fn-entry f)) f))
    (print (= (dbg-function-at (- (dbg-fn-end f) 1)) f))
    (print (dbg-line-at (dbg-fn-entry f)))
    (put-str (dbg-source-at (dbg-fn-entry f))) (putchar 10)
    (put-str (sb-str (dbg-source-into! b f))) (putchar 10)
    (print (vec-len (dbg-fn-params f)))
    (print (dbg-global-value (dbg-global-named \"counter\")))
    (print (dbg-global-flags (dbg-global-named \"hidden\")))
    (print (dbg-global-named \"absente\"))
    (print (dbg-function-named \"absente\"))
    (print (dbg-function-at 1000000000))
    (print (dbg-struct-size (dbg-struct-named \"box\")))
    (return 0)))
(show)
(let ((p (malloc (sizeof box))))
  (set-pt-x! (box-lo p) -9) (set-pt-y! (box-lo p) -2) (set-pt-x! (box-hi p) 7) (set-pt-y! (box-hi p) 300)
  (set-box-tag! p 255) (set-box-s! p -1) (set-box-w! p 65535) (set-box-z! p 4294967295) (set-box-n! p -5)
  (dbg-describe p \"box\") (putchar 10)
  (dbg-describe p \"inconnue\") (putchar 10))
(print (twice counter))
";
    let c = compiled(src);
    let (text, vm) = run(&c);
    assert_eq!(
        text,
        "prog.lisp\n(define (twice v)\n  (return (* 2 v)))\n\
         box{lo=pt{x=-9 y=-2} hi=pt{x=7 y=300} tag=255 s=-1 w=65535 z=4294967295 n=-5}\ninconnue?\n"
    );
    let size = c.debug.structs.iter().find(|s| s.name == "box").unwrap().size as i64;
    // entrée de twice (sans locaux, donc sans alloc) : sa première instruction, ligne 6
    assert_eq!(vm.output(), [3, 1, 1, 6, 1, 41, 1, 0, 0, 0, size, 82]);
}

#[test]
fn programs_without_metadata_get_nothing() {
    // une VM créée sans les métadonnées : les recherches rendent 0, rien ne plante
    let c = compiled(
        "(print (dbg-load!)) (print (dbg-function-count)) (print (dbg-function-at 3)) (print (dbg-line-at 3)) (print (dbg-source-at 3)) (print (dbg-global-named \"x\"))",
    );
    let mut vm = vm::Vm::with_memory(c.code.clone(), c.memory_cells as usize + 4096).unwrap();
    vm.run().unwrap();
    assert_eq!(vm.output(), [0, 0, 0, 0, 0, 0]);
}

#[test]
fn frame_pointer_form() {
    // 0 au niveau principal ; dans une fonction (non inlinée : return), son propre cadre, dont
    // l'ancien fp est celui de l'appelant (lu tant que le cadre existe)
    let out = text(
        "(define (caller-of-me) (return (dbg-caller-fp (frame-pointer))))
         (define (inner outer-fp) (return (= (dbg-caller-fp (frame-pointer)) outer-fp)))
         (define (outer) (return (inner (frame-pointer))))
         (put-str (if (= (frame-pointer) 0) \"main0 \" \"?\"))
         (put-str (if (= (caller-of-me) 0) \"caller0 \" \"?\"))
         (put-str (if (outer) \"nested\" \"?\"))",
    );
    assert_eq!(out, "main0 caller0 nested");
}

#[test]
fn code_appended_and_patched_from_lisp() {
    let src = "
(define (old x) (return (+ x 1)))
(define (use-old y) (return (* 2 (old y))))
(define (op name) (dbg-opcode name))
; nouvelle fonction (x -> x * 10 + 1) construite instruction par instruction
(define (build-new)
  (let ((b (dbg-code-new)))
    (dbg-code-emit! b (op \"load_local\") -1 0)
    (dbg-code-emit! b (op \"push\") 10 0)
    (dbg-code-emit! b (op \"mul\") 0 0)
    (dbg-code-emit! b (op \"push\") 1 0)
    (dbg-code-emit! b (op \"add\") 0 0)
    (dbg-code-emit! b (op \"ret\") 1 0)
    (return b)))
(let ((size (dbg-code-size)) (b (build-new)) (at 0))
  (print (dbg-code-count b))
  (set! at (dbg-code-append! b))
  (print (= at size))
  (print (= (dbg-code-size) (+ size 6)))
  (print (call at 4))
  (print (use-old 3))
  ; redéfinition : un saut à l'entrée de old mène au nouveau code, appels déjà compilés compris
  (print (dbg-code-patch! (dbg-fn-entry (dbg-function-named \"old\")) (op \"jump\") at 0))
  (print (use-old 3))
  ; refus : cible hors du code, adresse hors du code, opcode inconnu
  (print (dbg-code-patch! 0 (op \"jump\") 1000000 0))
  (print (dbg-code-patch! 1000000 (op \"nop\") 0 0))
  (let ((bad (dbg-code-new)))
    (dbg-code-emit! bad 9999 0 0)
    (print (dbg-code-append! bad)))
  (print (= (dbg-code-size) (+ size 6)))
  (print (dbg-opcode \"absente\")))
; désassemblage du code ajouté (hors des fonctions connues : adresses brutes)
(let ((b (dbg-out-reset!)) (start (- (dbg-code-size) 6)))
  (dbg-disasm-range-into! b start (dbg-code-size))
  (put-str (sb-str b)))
";
    let c = compiled(src);
    let (text, vm) = run(&c);
    assert_eq!(vm.output(), [6, 1, 1, 41, 8, 0, 62, -22, -22, -22, 1, -1]);
    let base = c.code.len();
    let want: String = ["load_local -1", "push 10", "mul", "push 1", "add", "ret 1"]
        .iter()
        .enumerate()
        .map(|(i, t)| format!("  {:04}  {t}\n", base + i))
        .collect();
    assert_eq!(text, want);
}

#[test]
fn spare_globals_are_inside_the_globals_zone() {
    let opts = CompileOptions {
        heap_cells: 1 << 12,
        prelude: false,
        spare_globals: 16,
    };
    let src = "(define a 1) (define b 2)
               (print (- (spare-end) (spare-base)))
               (print (= (spare-end) (globals-end)))
               (print (= (spare-base) 16))
               (store (+ (spare-base) 8) 77)
               (print (load (+ (spare-base) 8)))
               (print (<= (globals-end) (heap-base)))";
    let c = compile_named(&[("p.lisp", src)], &opts).unwrap();
    let mut vm = c.vm(1024).unwrap();
    vm.run().unwrap();
    assert_eq!(vm.output(), [128, 1, 1, 77, 1]);
    // sans réserve : vide
    let opts = CompileOptions { spare_globals: 0, ..opts };
    let c = compile_named(
        &[(
            "p.lisp",
            "(print (- (spare-end) (spare-base))) (print (= (spare-end) (globals-end)))",
        )],
        &opts,
    )
    .unwrap();
    let mut vm = c.vm(1024).unwrap();
    vm.run().unwrap();
    assert_eq!(vm.output(), [0, 1]);
}

/// Programme qui compile des unités à l'exécution ; rend (texte, sorties, VM).
fn run_units(src: &str) -> (String, Vec<i64>, vm::Vm, Compiled) {
    let c = compiled(src);
    let (text, vm) = run(&c);
    let out = vm.output().to_vec();
    (text, out, vm, c)
}

#[test]
fn units_compiled_at_run_time() {
    let src = r#"
(struct pt x (y i16))
(define (ok r) (if dbg-eval-ok r -999))
(define (show-error) (put-str dbg-compile-message) (putchar 10) (return 0))
; valeur de la dernière forme ; fonctions, globales, chaînes, structures, récursion
(print (ok (dbg-eval "u1" "(define (fact n) (if (< n 2) 1 (* n (fact (- n 1))))) (fact 10)")))
(print (ok (dbg-eval "u2" "(define total 5) (set! total (+ total (fact 3))) total")))
(print (ok (dbg-eval "u3" "(strlen \"bonjour\")")))
(print (ok (dbg-eval "u4" "(let ((p (malloc (sizeof pt)))) (set-pt-y! p -3) (pt-y p))")))
(print (ok (dbg-eval "u5" "(struct seg (a pt) (b pt)) (sizeof seg)")))
(print (ok (dbg-eval "u6" "(+ total (fact 4))")))
; erreurs : position dans l'unité, structure ou fonction déjà définie dans la même unité
(dbg-eval "u7" "(define (f x) x)
(+ 1 nope)") (show-error)
(dbg-eval "u8" "(struct pt a)") (show-error)
(dbg-eval "u9" "(define (h) 1) (define (h) 2)") (show-error)
(print dbg-eval-ok)
"#;
    let (text, out, _, _) = run_units(src);
    assert_eq!(out, [3628800, 11, 7, -3, 32, 35, 0]);
    let lines: Vec<&str> = text.lines().collect();
    assert_eq!(lines[0], "u7:2:6: unknown variable `nope`");
    assert!(lines[1].starts_with("u8:1:9: struct `pt` is already defined"), "{}", lines[1]);
    assert!(lines[2].starts_with("u9:1:25: `h` is already defined"), "{}", lines[2]);
}

#[test]
fn redefinitions_follow_calls_inlining_folding_and_arity() {
    let src = r#"
(define (sq x) (* x x))
(define (use-sq y) (+ (sq y) 1))
(define (callee a) (return (+ a 100)))
(define (caller z) (return (callee z)))
(define (via-pointer) (return (call callee 1)))
(define k 10)
(define (uses-k) (+ k 1))
(define (show-error) (put-str dbg-compile-message) (putchar 10) (return 0))
(print (use-sq 3))
; sq était inlinée dans use-sq : use-sq est recompilée
(dbg-eval "a" "(define (sq x) (+ x x))")
(print (use-sq 3))
; k était pliée dans uses-k : uses-k est recompilée
(print (uses-k))
(dbg-eval "b" "(set! k 20)")
(print (uses-k))
; appel direct, adresse prise : le saut à l'ancienne entrée mène au nouveau code
(dbg-eval "c" "(define (callee a) (return (+ a 1000)))")
(print (caller 1))
(print (via-pointer))
; deux redéfinitions : toutes les anciennes entrées mènent à la dernière
(dbg-eval "d" "(define (callee a) (return (+ a 5000)))")
(print (caller 1))
(print (via-pointer))
; arité changée : refusée sans ses appelants (le message nomme l'appelant), acceptée avec eux
(dbg-eval "e" "(define (callee a b) (return (+ a b)))")
(show-error)
(dbg-eval "f" "(define (callee a b) (return (+ a b))) (define (caller z) (return (callee z 7))) (define (via-pointer) (return 0))")
(print dbg-eval-ok)
(print (caller 1))
; métadonnées : la dernière définition, sa source et sa ligne
(print (= (dbg-function-named "callee") (dbg-function-at (dbg-fn-entry (dbg-function-named "callee")))))
(put-str (dbg-source-at (dbg-fn-entry (dbg-function-named "callee")))) (putchar 10)
(put-str (sb-str (dbg-source-into! (dbg-out-reset!) (dbg-function-named "use-sq")))) (putchar 10)
"#;
    let (text, out, _, _) = run_units(src);
    assert_eq!(out, [10, 7, 11, 21, 1001, 1001, 5001, 5001, 1, 8, 1]);
    let lines: Vec<&str> = text.lines().collect();
    assert!(lines[0].contains("function `callee` expects 2 argument(s), got 1"), "{}", lines[0]);
    assert!(lines[0].starts_with("prog.lisp:5:"), "{}", lines[0]);
    assert_eq!(lines[1], "f");
    // la source d'un dépendant recompilé reste celle de son fichier
    assert_eq!(lines[2], "(define (use-sq y) (+ (sq y) 1))");
}

#[test]
fn backtraces_and_metadata_cover_compiled_units() {
    let src = r#"
(dbg-eval "unité" "(define (inner v)
  (let ((w (* v 2)))
    (dbg-backtrace)
    (trap 4)
    (return w)))
(define (outer) (return (inner 21)))
(outer)")
"#;
    let c = compiled(src);
    let mut vm = c.vm(1 << 14).unwrap();
    assert_eq!(vm.run(), Err(vm::VmError::Trap(4)));
    let text = String::from_utf8(vm.text()).unwrap();
    let lisp: Vec<&str> = text.lines().collect();
    assert!(
        lisp[0].starts_with("#0 inner+") && lisp[0].ends_with("(unité:3) v=21 w=42"),
        "{}",
        lisp[0]
    );
    assert!(lisp[1].starts_with("#1 outer+") && lisp[1].ends_with("(unité:6)"), "{}", lisp[1]);
    assert!(lisp[2].starts_with("#2 (init) unité+"), "{}", lisp[2]);
    // puis dbg-eval (et dbg-eval-at selon l'inlining du prélude), et main en dernier
    assert!(lisp[3].starts_with("#3 dbg-eval"), "{}", lisp[3]);
    assert!(lisp.last().unwrap().contains(" main+"), "{text}");
    // côté Rust : les métadonnées de la VM (code ajouté compris)
    let rust = c.detailed_backtrace(&vm);
    assert!(
        rust[0].starts_with("inner+") && rust[0].ends_with("(unité:4) v=21 w=42"),
        "{}",
        rust[0]
    );
    assert!(rust[1].starts_with("outer+"), "{}", rust[1]);
    let info = vm::lang::debug::DebugInfo::decode(&vm.current_debug_info()).unwrap();
    assert_eq!(info.files.last().unwrap().name, "unité");
    assert!(info.functions.iter().any(|f| f.name == "(init) unité"));
}

#[test]
fn spare_globals_run_out() {
    let opts = CompileOptions {
        heap_cells: 1 << 17,
        prelude: true,
        spare_globals: 2,
    };
    let src = r#"(print (dbg-eval "a" "(define x 1) (define y 2) (+ x y)"))
(dbg-eval "b" "(define z 3)") (put-str dbg-compile-message)"#;
    let c = compile_named(&[("p.lisp", src)], &opts).unwrap();
    let (text, vm) = run(&c);
    assert_eq!(vm.output(), [3]);
    assert_eq!(text, "b: no room for 1 more globals (spare globals exhausted)");
}

#[test]
fn traces_count_calls_through_inlined_copies() {
    let src = r#"(define (sq x) (* x x))
(define (sum-sq n) (let ((s 0) (i 0)) (while (< i n) (set! s (+ s (sq i))) (set! i (+ i 1))) s))
(print (dbg-trace-count-of "sq"))
(print (sum-sq 4))
; sq était inlinée dans sum-sq : sum-sq est recompilée, ses appels sont comptés
(print (dbg-trace! "sq" 0))
(print (sum-sq 4))
(print (dbg-trace-count-of "sq"))
(print (dbg-trace-reset! "sq"))
(print (dbg-trace-count-of "sq"))
; bavard : chaque appel, avec ses paramètres ; la fonction garde sa source et ses lignes
(print (dbg-trace! "sq" 1))
(print (sum-sq 2))
(put-str (dbg-source-at (dbg-fn-entry (dbg-function-named "sq")))) (putchar 10)
(print (dbg-line-at (dbg-fn-entry (dbg-function-named "sq"))))
(print (dbg-untrace! "sq"))
(print (sum-sq 4))
(print (dbg-trace-count-of "sq"))
(print (dbg-untrace! "sq"))
(print (dbg-trace! "absente" 0))
; la source d'origine est rétablie à l'identique
(put-str (sb-str (dbg-source-into! (dbg-out-reset!) (dbg-function-named "sq"))))
"#;
    let (text, out, _, _) = run_units(src);
    assert_eq!(out, [-1, 14, 1, 14, 4, 1, 0, 1, 1, 1, 1, 14, -1, 0, 0]);
    let lines: Vec<&str> = text.lines().collect();
    assert_eq!(lines[0], "→ sq+0 (prog.lisp:1) x=0");
    assert_eq!(lines[1], "→ sq+0 (prog.lisp:1) x=1");
    assert_eq!(lines[2], "prog.lisp");
    assert_eq!(lines[3], "(define (sq x) (* x x))");
}
