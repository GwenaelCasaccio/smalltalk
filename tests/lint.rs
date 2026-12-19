//! Vérifications statiques du Lisp (`vm::lang::lint`) : le prélude, le runtime Smalltalk et le
//! compilateur Lisp n'ont aucun avertissement ; chaque avertissement sur un exemple.

mod common;

use vm::lang::lint::{Warning, lint_named};
use vm::lang::{CompileOptions, LISP_COMPILER};

/// Prélude, `st/*.lisp` puis le compilateur Lisp, comme la CLI `st`.
fn runtime_warnings() -> Vec<Warning> {
    let files = common::files("st", "lisp");
    let texts: Vec<(String, String)> = files
        .iter()
        .map(|p| {
            let name = format!("st/{}", p.file_name().unwrap().to_string_lossy());
            (name, std::fs::read_to_string(p).unwrap())
        })
        .collect();
    let mut srcs: Vec<(&str, &str)> = texts.iter().map(|(n, t)| (n.as_str(), t.as_str())).collect();
    srcs.extend(LISP_COMPILER);
    srcs.push(vm::lang::TESTLIB);
    lint_named(&srcs, &CompileOptions::default()).unwrap()
}

fn lint(src: &str) -> Vec<String> {
    let opts = CompileOptions {
        prelude: false,
        ..CompileOptions::default()
    };
    lint_named(&[("t.lisp", src)], &opts)
        .unwrap()
        .iter()
        .map(|w| w.to_string())
        .collect()
}

#[test]
fn the_runtime_has_no_warnings() {
    let ws = runtime_warnings();
    let text: Vec<String> = ws.iter().map(|w| w.to_string()).collect();
    assert!(ws.is_empty(), "{} avertissements :\n{}", ws.len(), text.join("\n"));
}

#[test]
fn unread_locals() {
    assert_eq!(
        lint("(define (f a) (let ((x 1) (_y 2) (z 3)) (set! x 4) z))\n(f 1)"),
        ["t.lisp:1:22: warning: local `x` is never read"]
    );
    // un define dans une fonction est un local ; les paramètres ne sont pas vérifiés
    assert_eq!(
        lint("(define (f a) (define k 2) 0)"),
        ["t.lisp:1:23: warning: local `k` is never read"]
    );
    // atomic-cas! garde l'attendu dans une liaison cachée, lue
    assert!(lint("(define c 0)\n(define (f) (atomic-cas! c 0 1))").is_empty());
}

#[test]
fn shadowed_locals() {
    assert_eq!(
        lint("(define (f n) (let ((n 1)) (let ((m n)) (let ((m 2)) (+ n m)))))"),
        [
            "t.lisp:1:22: warning: `n` shadows an enclosing local",
            "t.lisp:1:35: warning: local `m` is never read",
            "t.lisp:1:48: warning: `m` shadows an enclosing local"
        ]
    );
    // une nouvelle liaison dont la valeur lit l'ancienne est voulue : `(let ((n (f n))) …)`
    assert!(lint("(define (f n) (let ((n (+ n 1))) (let ((m n)) (let ((m (* m 2))) m))))").is_empty());
    // une globale du même nom n'est pas signalée
    assert!(lint("(define n 1)\n(define (f) (let ((n 2)) n))").is_empty());
}

#[test]
fn the_lisp_cli_lints_without_running() {
    let dir = std::env::temp_dir().join(format!("vm-lint-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let run = |name: &str, src: &str| {
        let f = dir.join(name);
        std::fs::write(&f, src).unwrap();
        let out = std::process::Command::new(env!("CARGO_BIN_EXE_lisp"))
            .arg("--lint")
            .arg(&f)
            .output()
            .unwrap();
        (
            out.status.code(),
            String::from_utf8(out.stdout).unwrap(),
            String::from_utf8(out.stderr).unwrap(),
        )
    };
    let (code, stdout, stderr) = run("w.lisp", "(define (f a)\n  (let ((x 1)) a))\n(print (f 2))\n");
    assert_eq!((code, stdout.as_str()), (Some(3), ""));
    assert!(stderr.ends_with("w.lisp:2:10: warning: local `x` is never read\n"), "{stderr}");
    assert_eq!(run("ok.lisp", "(print 1)\n").0, Some(0));
    let (code, _, stderr) = run("bad.lisp", "(print y)\n");
    assert_eq!(code, Some(1));
    assert!(stderr.ends_with("bad.lisp:1:8: unknown variable `y`\n"), "{stderr}");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn unreachable_code() {
    assert_eq!(
        lint("(define (f x) (if x (begin (return 1) (print 2))) (trap 3) 0)"),
        ["t.lisp:1:39: warning: unreachable code", "t.lisp:1:60: warning: unreachable code"]
    );
}

#[test]
fn void_conditions() {
    assert_eq!(
        lint("(define x 0)\n(if (set! x 1) 1 2)\n(while (store 8 x) 0)\n(cond ((print 1) 2) (else 3))"),
        [
            "t.lisp:2:5: warning: this condition is always false",
            "t.lisp:3:8: warning: this condition is always false",
            "t.lisp:4:8: warning: this condition is always false"
        ]
    );
}

/// Programme de base des points sûrs : `move!` déplace des objets, `get` en rend un.
const SP: &str = "(declare (gc-safe-point move!) (oop-result get) (gc-stale-ok int?))
(define (move!) 0)
(define (get i) i)
(define (int? x) (& x 1))
(define (alloc!) (move!) 0)
";

fn lint_sp(src: &str) -> Vec<String> {
    lint(&format!("{SP}{src}"))
}

#[test]
fn objects_kept_in_locals_across_a_safe_point() {
    assert_eq!(
        lint_sp("(define (f) (let ((o (get 1)))\n (alloc!)\n o))"),
        ["t.lisp:8: warning: `o` holds an object across the safe point of line 7 (alloc! → move!): reread it"]
    );
    // relu après le point sûr, entier sans objet : rien
    assert!(lint_sp("(define (f) (let ((o (get 1)) (n 3)) (alloc!) (set! o (get 1)) (+ o n)))").is_empty());
    // test d'entier tagué : accepte une valeur peut-être déplacée
    assert!(lint_sp("(define (f) (let ((o (get 1))) (alloc!) (int? o)))").is_empty());
    // une seule branche collecte : la lecture qui suit est signalée ; boucle : le tour suivant aussi
    assert_eq!(lint_sp("(define (f x) (let ((o (get 1)))\n (if x (alloc!))\n o))").len(), 1);
    assert_eq!(
        lint_sp("(define (f) (let ((o (get 1)) (i 0))\n (while (< i 3)\n (print o)\n (alloc!)\n (set! i (+ i 1)))))"),
        ["t.lisp:8: warning: `o` holds an object across the safe point of line 9 (alloc! → move!): reread it"]
    );
    // chemin terminé par return : pas de lecture après
    assert!(lint_sp("(define (f x) (let ((o (get 1))) (if x (begin (alloc!) (return 0))) o))").is_empty());
}

#[test]
fn inferred_results_and_parameters() {
    // `wrap` rend un objet (inféré), `keep` reçoit un objet par son paramètre
    assert_eq!(
        lint_sp("(define (wrap) (get 2))\n(define (keep a)\n (alloc!)\n a)\n(keep (wrap))"),
        ["t.lisp:9: warning: `a` holds an object across the safe point of line 8 (alloc! → move!): reread it"]
    );
    // un appel indirect peut collecter, sauf déclaré ; un appel de fonction qui ne collecte pas : rien
    assert_eq!(lint_sp("(define (f g) (let ((o (get 1)))\n (call g)\n o))").len(), 1);
    assert!(lint_sp("(declare (gc-indirect-safe f)) (define (f g) (let ((o (get 1))) (call g) o))").is_empty());
    assert!(lint_sp("(define (pure) 1) (define (f) (let ((o (get 1))) (pure) o))").is_empty());
    assert!(lint_sp("(declare (gc-no-collect alloc!)) (define (f) (let ((o (get 1))) (alloc!) o))").is_empty());
}

#[test]
fn objects_on_the_vm_stack_across_a_safe_point() {
    assert_eq!(
        lint_sp("(define (put o v) 0)\n(define (f)\n (put (get 1) (begin (alloc!) 2)))"),
        ["t.lisp:8: warning: an object stays on the VM stack across a safe point"]
    );
    // l'objet évalué après le point sûr : rien
    assert!(lint_sp("(define (put v o) 0) (define (f) (put (begin (alloc!) 2) (get 1)))").is_empty());
}

#[test]
fn roots_and_guards() {
    // globale affectée dans une fonction de racines : un objet, relu sans risque
    assert!(lint_sp("(define r 0) (declare (gc-roots roots!)) (define (roots!) (set! r (get 0))) (define (f) (alloc!) r)").is_empty());
    let guarded = "(define moves 0) (define (f) (let ((c (get 1)) (m moves)) (alloc!) (and (= m moves) (= c 3))))";
    assert_eq!(lint_sp(guarded).len(), 1);
    assert!(lint_sp(&format!("(declare (gc-guarded f c)) {guarded}")).is_empty());
}

#[test]
fn globals_that_hold_objects_are_roots() {
    assert_eq!(
        lint_sp("(define g 0)\n(define (f) (set! g (get 1)))"),
        ["t.lisp:7: warning: global `g` receives an object but is not a root (roots function)"]
    );
    // racine (affectée par la fonction des racines), entier : rien
    assert!(
        lint_sp(
            "(define g 0) (define n 0) (declare (gc-roots roots!)) (define (roots!) (set! g g)) (define (f) (set! g (get 1)) (set! n 3))"
        )
        .is_empty()
    );
    // transitoire : pas une racine, mais relue après un point sûr dans une même fonction
    let t = "(define g 0) (declare (gc-transient g))";
    assert!(lint_sp(&format!("{t} (define (f) (set! g (get 1)) g)")).is_empty());
    assert_eq!(
        lint_sp(&format!("{t}\n(define (f) (set! g (get 1))\n (alloc!)\n g)")),
        ["t.lisp:9: warning: `g` holds an object across the safe point of line 8 (alloc! → move!): reread it"]
    );
    // à l'entrée d'une fonction, une transitoire peut désigner un objet
    assert_eq!(lint_sp(&format!("{t}\n(define (f) (alloc!)\n g)")).len(), 1);
    assert_eq!(
        lint_sp("(declare (gc-transient nope))"),
        ["t.lisp:6:10: warning: `nope` is not a global (declaration `gc-transient`)"]
    );
}

#[test]
fn objects_stored_without_the_write_barrier() {
    assert_eq!(
        lint_sp("(define (f o)\n (store (+ o 24) (get 2)))\n(f (get 1))"),
        ["t.lisp:7: warning: an object is stored without the write barrier (oop-at-put!, wb!)"]
    );
    assert_eq!(lint_sp("(define (f o) (aset! o 3 (get 2))) (f (get 1))").len(), 1);
    // fonction de barrière, entier écrit, mémoire Lisp (adresse qui ne vient pas d'un objet) : rien
    assert!(lint_sp("(declare (gc-barrier f)) (define (f o) (store (+ o 24) (get 2))) (f (get 1))").is_empty());
    assert!(lint_sp("(define (f o) (store (+ o 24) 7)) (f (get 1))").is_empty());
    assert!(lint_sp("(define (f p) (store p (get 2)))").is_empty());
}

#[test]
fn bad_declarations() {
    assert_eq!(
        lint_sp("(declare (gc-frob f) (oop-result nope) (gc-guarded alloc! zz))"),
        [
            "t.lisp:6:10: warning: unknown declaration `gc-frob`",
            "t.lisp:6:22: warning: `nope` is not a function (declaration `oop-result`)",
            "t.lisp:6:40: warning: `zz` is not a local of `alloc!` (declaration `gc-guarded`)"
        ]
    );
    // sans gc-safe-point, rien n'est vérifié
    assert!(lint("(define (get) 1) (define (f) (let ((o (get))) (f) o))").is_empty());
}

/// Faits des points sûrs du runtime (fonctions qui collectent, qui rendent un objet…) pour le
/// vérificateur du Smalltalk système (`st/kernel/99-xsystemfacts.st`, épique #299 étape 2), écrits
/// par ce test : s'ils ont changé, le fichier obtenu est écrit à côté (`.new`) ; le recopier.
#[test]
fn the_gc_facts_of_the_runtime_are_up_to_date() {
    let files = common::files("st", "lisp");
    let texts: Vec<(String, String)> = files
        .iter()
        .map(|p| {
            (
                format!("st/{}", p.file_name().unwrap().to_string_lossy()),
                std::fs::read_to_string(p).unwrap(),
            )
        })
        .collect();
    let mut srcs: Vec<(&str, &str)> = texts.iter().map(|(n, t)| (n.as_str(), t.as_str())).collect();
    srcs.extend(LISP_COMPILER);
    srcs.push(vm::lang::TESTLIB);
    let f = vm::lang::lint::gc_facts_named(&srcs, &CompileOptions::default()).unwrap();
    assert!(f.collects.iter().any(|n| n == "gc-check!"), "gc-check! collecte");
    let list = |v: &[String]| -> String {
        let mut out = String::new();
        let mut line = String::from("     ");
        for n in v {
            let item = format!(" '{n}'");
            if line.len() + item.len() > 130 {
                out.push_str(&line);
                out.push('\n');
                line = String::from("     ");
            }
            line.push_str(&item);
        }
        out.push_str(&line);
        out
    };
    let params: Vec<String> = f
        .oop_params
        .iter()
        .map(|(n, ks)| format!("#('{n}' {})", ks.iter().map(|k| (k + 1).to_string()).collect::<Vec<_>>().join(" ")))
        .collect();
    let text = format!(
        "\"Faits des points sûrs du Lisp du runtime (épique #299, étape 2), écrits par le test
 the_gc_facts_of_the_runtime_are_up_to_date (tests/lint.rs) à partir de l'analyse du lint
 (src/lang/lint/safepoints.rs) : le vérificateur du Smalltalk système (SysTypeChecker) en tire les
 effets de ses appels au Lisp (Lisp call:) sans les redéclarer. Ne pas modifier à la main.\"
Object subclass: SysLispFacts [
  \"fonctions dont un appel peut collecter\"
  SysLispFacts class >> collects [ ^#(
{}) ]
  \"fonctions qui rendent un objet\"
  SysLispFacts class >> oopResults [ ^#(
{}) ]
  \"fonctions qui acceptent une valeur peut-être déplacée\"
  SysLispFacts class >> staleOk [ ^#(
{}) ]
  \"paramètres objets : fonction, rangs (à partir de 1)\"
  SysLispFacts class >> oopParameters [ ^#(
     {}) ]
  \"globales racines et transitoires\"
  SysLispFacts class >> roots [ ^#(
{}) ]
  SysLispFacts class >> transients [ ^#(
{}) ]
]

\"requires: Object\"
",
        list(&f.collects),
        list(&f.oop_result),
        list(&f.stale_ok),
        params.join("\n     "),
        list(&f.roots),
        list(&f.transients)
    );
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("st/kernel/99-xsystemfacts.st");
    let old = std::fs::read_to_string(&path).unwrap_or_default();
    if old != text {
        std::fs::write(path.with_extension("st.new"), &text).unwrap();
        panic!("faits des points sûrs changés : recopier st/kernel/99-xsystemfacts.st.new sur st/kernel/99-xsystemfacts.st");
    }
}
