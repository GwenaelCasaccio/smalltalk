//! VM enfants (plan des conteneurs en VM, étape 2) : `fs::VM_SPAWN` copie la VM (comme `fork`),
//! l'enfant tourne par tranches avec son parent sans le bloquer, ils s'envoient des messages
//! (`VM_SEND` / `VM_RECV`, vecteur 19 levé chez le destinataire), l'enfant peut avoir ses propres
//! enfants ; état (`VM_STATE`) et destruction (`VM_KILL`). L'interpréteur reste l'oracle du JIT.

use vm::Vm;
use vm::lang::{CompileOptions, compile_named};

/// Outils Lisp : opérations des VM enfants.
const LIB: &str = r#"
; tampons réutilisés : les boucles d'attente n'allouent rien
(define num-b (sb-new))
(define (num-str n) (set-sbuf-len! num-b 0) (sb-uint! num-b n) num-b)
(define int-b (sb-new))
; fork : copie de [0, heap-end) (zones nulles sautées) et de la pile
(define (vm-spawn)
  (let ((b (sb-new)))
    (sb-puts! b "green ") (sb-uint! b (heap-end)) (sb-putc! b 32) (sb-uint! b (heap-end))
    (sys 76 (sb-str b) (sb-len b) 0 0)))
(define (vm-spawn-native)
  (let ((b (sb-new)))
    (sb-puts! b "native ") (sb-uint! b (heap-end)) (sb-putc! b 32) (sb-uint! b (heap-end))
    (sys 76 (sb-str b) (sb-len b) 0 0)))
(define (vm-spawn-det)
  (let ((b (sb-new)))
    (sb-puts! b "det ") (sb-uint! b (heap-end)) (sb-putc! b 32) (sb-uint! b (heap-end))
    (sys 76 (sb-str b) (sb-len b) 0 0)))
(define (vm-spawn-pool)
  (let ((b (sb-new)))
    (sb-puts! b "pool ") (sb-uint! b (heap-end)) (sb-putc! b 32) (sb-uint! b (heap-end))
    (sys 76 (sb-str b) (sb-len b) 0 0)))
(define (vm-send id s n) (let ((b (num-str id))) (sys 77 (sb-str b) (sb-len b) s n)))
(define vm-buf (malloc 4096))
; message reçu dans vm-buf, sa longueur, ou < 0
(define (vm-recv id)
  (let ((b (num-str id)) (n 0))
    (set! n (sys 78 (sb-str b) (sb-len b) 0 0))
    (if (>= n 0) (sys 21 vm-buf 4096 0 0))
    n))
(define (vm-state id) (let ((b (num-str id))) (sys 79 (sb-str b) (sb-len b) 0 0)))
(define (vm-kill id) (let ((b (num-str id))) (sys 80 (sb-str b) (sb-len b) 0 0)))
; un message levé sur le vecteur 19 réveille l'attente
(define (on-msg n) 0)
(set-handler 19 on-msg)
; attend un message de id (sans échéance : la VM est garée)
(define (vm-wait id)
  (let ((n (vm-recv id)))
    (while (< n 0)
      (idle -1) (sti) (cli)
      (set! n (vm-recv id)))
    n))
; envoi d'un entier en texte, réception d'un entier
(define (send-int id v) (set-sbuf-len! int-b 0) (sb-int! int-b v) (vm-send id (sb-str int-b) (sb-len int-b)))
(define (recv-int id)
  (let ((n (vm-wait id)) (i 0) (v 0) (neg 0))
    (if (= (load u8 vm-buf) 45) (begin (set! neg 1) (set! i 1)))
    (while (< i n) (set! v (+ (* v 10) (- (load u8 (+ vm-buf i)) 48))) (set! i (+ i 1)))
    (if neg (- v) v)))
"#;

struct Ran {
    out: Vec<i64>,
    result: Result<(), String>,
    instructions: u64,
}

fn machine(src: &str, jit: bool, virtual_clock: bool) -> Vm {
    let full = format!("{LIB}\n{src}");
    let compiled = compile_named(&[("prog", &full)], &CompileOptions::default()).unwrap_or_else(|e| panic!("{e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
    m.set_jit_options(jit, 1, false);
    if virtual_clock {
        m.set_virtual_clock();
    }
    m
}

fn ran(src: &str, jit: bool, virtual_clock: bool) -> Ran {
    let mut m = machine(src, jit, virtual_clock);
    let r = m.run();
    Ran {
        out: m.output().to_vec(),
        result: r.map_err(|e| e.to_string()),
        instructions: m.instructions(),
    }
}

/// Même programme interprété et sous le JIT : mêmes sorties et même compte d'instructions ; puis
/// les enfants dans la file déterministe de l'arbre (`det`) : mêmes sorties qu'en green, et
/// interprété = JIT.
fn check(src: &str, virtual_clock: bool) -> Vec<i64> {
    let a = ran(src, false, virtual_clock);
    let b = ran(src, true, virtual_clock);
    assert_eq!(a.result, Ok(()), "interprété");
    assert_eq!(b.result, Ok(()), "JIT");
    assert_eq!(a.out, b.out, "sorties : interprété / JIT");
    assert_eq!(a.instructions, b.instructions, "instructions : interprété / JIT");
    let det = src.replace("(vm-spawn)", "(vm-spawn-det)");
    let c = ran(&det, false, virtual_clock);
    let d = ran(&det, true, virtual_clock);
    assert_eq!(c.result, Ok(()), "det, interprété");
    assert_eq!(d.result, Ok(()), "det, JIT");
    assert_eq!(c.out, a.out, "sorties : det / green");
    assert_eq!(c.out, d.out, "sorties det : interprété / JIT");
    assert_eq!(c.instructions, d.instructions, "instructions det : interprété / JIT");
    a.out
}

#[test]
fn a_child_is_a_copy_with_its_own_memory() {
    // x vaut 1 avant le fork ; l'enfant le change et l'envoie ; celui du parent ne change pas
    let out = check(
        "(define x 1)
(define id (vm-spawn))
(if (= id 0)
    (begin (set! x (+ x 41)) (send-int 0 x))
    (begin
      (print id)
      (print (recv-int id))
      (print x)
      (idle -1) (sti) (cli)
      (print (vm-state id))))",
        false,
    );
    // numéro 1, message 42, x du parent 1, enfant fini (VMS_HALTED)
    assert_eq!(out, vec![1, 42, 1, 4]);
}

#[test]
fn parent_and_child_exchange_messages_both_ways() {
    let out = check(
        "(define id (vm-spawn))
(if (= id 0)
    (let ((v 0))
      (set! v (recv-int 0))
      (while (>= v 0) (send-int 0 (* 2 v)) (set! v (recv-int 0))))
    (let ((i 0) (s 0))
      (while (< i 100) (send-int id i) (set! s (+ s (recv-int id))) (set! i (+ i 1)))
      (send-int id -1)
      (print s)))",
        false,
    );
    assert_eq!(out, vec![9900]);
}

#[test]
fn a_child_can_have_its_own_children() {
    // parent → enfant → petit-enfant : le petit-enfant calcule, l'enfant ajoute 1 et transmet
    let out = check(
        "(define id (vm-spawn))
(if (= id 0)
    (let ((g (vm-spawn)))
      (if (= g 0)
          (send-int 0 (* 6 7))
          (begin (print g) (send-int 0 (+ 1 (recv-int g))))))
    (print (recv-int id)))",
        false,
    );
    // (le print de l'enfant reste dans sa VM)
    assert_eq!(out, vec![43]);
}

#[test]
fn the_parent_keeps_running_while_its_child_computes() {
    // l'enfant calcule longtemps ; le parent ne l'attend pas : il compte ses propres tours
    let out = check(
        "(define id (vm-spawn))
(if (= id 0)
    (let ((s 0) (i 0))
      (while (< i 300000) (set! s (+ s i)) (set! i (+ i 1)))
      (send-int 0 s))
    (let ((n 0))
      (while (< (vm-recv id) 0) (set! n (+ n 1)))
      (print (load u8 vm-buf))
      (print (> n 1000))))",
        false,
    );
    assert_eq!(out, vec![b'4' as i64, 1]);
}

#[test]
fn a_child_can_be_killed_and_its_errors_are_seen() {
    let out = check(
        "(define a (vm-spawn))
(if (= a 0)
    (while 1 0)
    (let ((b (vm-spawn)))
      (if (= b 0)
          (print (/ 1 0))
          (begin
            (idle 1000)
            (print (vm-state a))
            (print (vm-kill a))
            (print (vm-state a))
            (while (= (& (vm-state b) 1) 1) (idle 1000))
            (print (vm-state b))
            (print (vm-send b 0 0))))))",
        false,
    );
    // a vivant (1), tué (0), inconnu (-ESRCH = -3) ; b mort en erreur (8), envoi refusé (-3)
    assert_eq!(out, vec![1, 0, -3, 8, -3]);
}

#[test]
fn the_error_of_a_dead_child_can_be_read() {
    let mut m = machine(
        "(define b (vm-spawn))
(if (= b 0) (print (/ 1 0)) (begin (while (= (& (vm-state b) 1) 1) (idle 1000)) (print (vm-state b)) (sys 21 vm-buf 4096 0 0)))",
        false,
        false,
    );
    assert_eq!(m.run(), Ok(()));
    assert_eq!(m.output(), &[8]);
    assert_eq!(m.child_count(), 1);
}

#[test]
fn virtual_time_is_shared_by_the_tree_of_vms() {
    // horloge virtuelle : l'enfant attend 50 ms ; tout l'arbre attend, le temps saute (déterministe)
    for _ in 0..2 {
        let out = check(
            "(define id (vm-spawn))
(if (= id 0)
    (begin (idle 50000) (send-int 0 (clock)))
    (let ((t (recv-int id)))
      (print (>= t 50000))
      (print (< (- (clock) t) 1000))))",
            true,
        );
        assert_eq!(out, vec![1, 1]);
    }
    let a = ran(
        "(define id (vm-spawn)) (if (= id 0) (begin (idle 50000) (send-int 0 (clock))) (print (recv-int id)))",
        false,
        true,
    );
    let b = ran(
        "(define id (vm-spawn)) (if (= id 0) (begin (idle 50000) (send-int 0 (clock))) (print (recv-int id)))",
        false,
        true,
    );
    assert_eq!(a.out, b.out, "horloge virtuelle : même temps à chaque fois");
}

#[test]
fn a_parent_alone_after_its_children_does_not_wait_forever() {
    // enfant fini sans rien envoyer ; le parent attend sans échéance : 2 (vecteur 19, fin de
    // l'enfant), puis 3 (rien ne peut plus arriver)
    let out = check(
        "(define id (vm-spawn))
(if (= id 0)
    0
    (begin (print (idle -1)) (sti) (cli) (print (idle -1))))",
        false,
    );
    assert_eq!(out, vec![2, 3]);
}

#[test]
fn spawn_refuses_bad_zones() {
    let out = check(
        "(define (spawn-with s) (sys 76 s (str-len s) 0 0))
(print (spawn-with \"\"))
(print (spawn-with \"10\"))
(print (spawn-with \"999999999999 0\"))",
        false,
    );
    assert_eq!(out, vec![-22, -22, -22]);
}

/// Placements natif (l'enfant tourne dans son fil) et groupe de fils : les sorties sont celles du
/// placement green ; les comptes d'instructions dépendent du temps réel (attentes), ils ne sont
/// pas comparés.
fn check_native(src: &str) -> Vec<i64> {
    let green = check(src, false);
    for place in ["(vm-spawn-native)", "(vm-spawn-pool)", "(vm-spawn-det)"] {
        let other = src.replace("(vm-spawn)", place);
        for jit in [false, true] {
            let r = ran(&other, jit, false);
            assert_eq!(r.result, Ok(()), "{place} (JIT {jit})");
            assert_eq!(r.out, green, "{place} (JIT {jit}) / green");
        }
    }
    green
}

#[test]
fn native_children_behave_like_green_ones() {
    assert_eq!(
        check_native(
            "(define x 1)
(define id (vm-spawn))
(if (= id 0)
    (begin (set! x (+ x 41)) (send-int 0 x))
    (begin (print (recv-int id)) (print x) (idle -1) (sti) (cli) (print (vm-state id))))"
        ),
        vec![42, 1, 4]
    );
    assert_eq!(
        check_native(
            "(define id (vm-spawn))
(if (= id 0)
    (let ((v 0))
      (set! v (recv-int 0))
      (while (>= v 0) (send-int 0 (* 2 v)) (set! v (recv-int 0))))
    (let ((i 0) (s 0))
      (while (< i 100) (send-int id i) (set! s (+ s (recv-int id))) (set! i (+ i 1)))
      (send-int id -1)
      (print s)))"
        ),
        vec![9900]
    );
}

#[test]
fn placements_can_be_mixed_in_a_tree() {
    // natif → green → natif, et green → natif → green : le petit-petit-enfant calcule, chacun
    // ajoute 1 en transmettant
    for (a, b, c) in [
        ("(vm-spawn-native)", "(vm-spawn)", "(vm-spawn-native)"),
        ("(vm-spawn)", "(vm-spawn-native)", "(vm-spawn)"),
        ("(vm-spawn-pool)", "(vm-spawn)", "(vm-spawn-pool)"),
        ("(vm-spawn)", "(vm-spawn-pool)", "(vm-spawn-native)"),
        ("(vm-spawn-pool)", "(vm-spawn-pool)", "(vm-spawn-pool)"),
        ("(vm-spawn-native)", "(vm-spawn-pool)", "(vm-spawn)"),
        ("(vm-spawn-det)", "(vm-spawn-det)", "(vm-spawn-det)"),
        ("(vm-spawn-det)", "(vm-spawn)", "(vm-spawn-det)"),
        ("(vm-spawn-det)", "(vm-spawn-native)", "(vm-spawn-det)"),
        ("(vm-spawn-pool)", "(vm-spawn-det)", "(vm-spawn)"),
    ] {
        let src = format!(
            "(define id {a})
(if (= id 0)
    (let ((g {b}))
      (if (= g 0)
          (let ((h {c}))
            (if (= h 0) (send-int 0 40) (send-int 0 (+ 1 (recv-int h)))))
          (send-int 0 (+ 1 (recv-int g)))))
    (print (recv-int id)))"
        );
        for jit in [false, true] {
            let r = ran(&src, jit, false);
            assert_eq!(r.result, Ok(()), "{a} {b} {c}");
            assert_eq!(r.out, vec![42], "{a} {b} {c}");
        }
    }
}

#[test]
fn a_native_child_that_loops_forever_can_be_killed() {
    for place in ["(vm-spawn-native)", "(vm-spawn-pool)", "(vm-spawn-det)"] {
        a_child_that_loops_forever_can_be_killed(place);
    }
}

fn a_child_that_loops_forever_can_be_killed(place: &str) {
    let out = ran(
        &format!(
            "(define a {place})
(if (= a 0)
    (while 1 0)
    (begin
      (idle 20000)
      (print (& (vm-state a) 1))
      (print (vm-kill a))
      (print (vm-state a))))"
        ),
        true,
        false,
    );
    assert_eq!(out.result, Ok(()), "{place}");
    assert_eq!(out.out, vec![1, 0, -3], "{place}");
}

#[test]
fn a_native_child_runs_without_its_parent() {
    for place in ["(vm-spawn-native)", "(vm-spawn-pool)"] {
        a_child_runs_without_its_parent(place);
    }
}

fn a_child_runs_without_its_parent(place: &str) {
    // le parent crée l'enfant puis ne tourne plus (la tranche s'arrête au fork) ; pendant ce
    // temps l'enfant natif calcule et finit : le parent le trouve fini, son message en attente
    let mut m = machine(
        &format!(
            "(define id {place})
(if (= id 0)
    (let ((s 0) (i 0)) (while (< i 200000) (set! s (+ s i)) (set! i (+ i 1))) (send-int 0 s))
    (begin (print (vm-state id)) (print (recv-int id))))"
        ),
        true,
        false,
    );
    assert_eq!(m.run_slice(1_000_000), Ok(vm::Status::Yielded));
    assert_eq!(m.child_count(), 1);
    // le parent ne tourne pas pendant ce temps
    std::thread::sleep(std::time::Duration::from_millis(300));
    assert_eq!(m.run(), Ok(()));
    // fini (4) avec des messages (16), puis la somme
    assert_eq!(m.output(), &[20, 19_999_900_000]);
}

#[test]
fn spawn_options_limit_and_withhold_capabilities() {
    let spawn_with = |opts: &str| {
        format!(
            "(define (spawn-opts o) (let ((b (sb-new))) (sb-puts! b o) (sb-putc! b 32) (sb-uint! b (heap-end)) (sb-putc! b 32) (sb-uint! b (heap-end)) (sys 76 (sb-str b) (sb-len b) 0 0)))
(define id (spawn-opts \"{opts}\"))"
        )
    };
    // budget d'instructions : l'enfant qui boucle meurt
    for place in ["", "native ", "pool ", "det "] {
        let out = check_outputs(&format!(
            "{}
(if (= id 0) (while 1 0) (begin (while (= (& (vm-state id) 1) 1) (idle 1000)) (print (vm-state id))))",
            spawn_with(&format!("{place}limit=100000"))
        ));
        assert_eq!(out, vec![8], "{place}");
    }
    // les instructions retirées du temps virtuel (CLOCK_HIDE, 89 : contrôles de mise au point comme
    // ST_GC_VERIFY) ne comptent pas non plus dans la limite : une boucle cachée bien plus longue que
    // la limite, puis une réponse ; la même boucle visible fait mourir l'enfant
    for place in ["", "native ", "pool ", "det "] {
        for (hide, expected) in [(1, vec![7]), (0, vec![8])] {
            let out = check_outputs(&format!(
                "{}
(if (= id 0)
    (begin
      (sys 89 0 {hide} 0 0)
      (let ((i 0)) (while (< i 100000) (set! i (+ i 1))))
      (sys 89 0 0 0 0)
      (send-int 0 7))
    (begin
      (while (and (= (& (vm-state id) 1) 1) (= (& (vm-state id) 16) 0)) (idle 1000))
      (if (= (& (vm-state id) 16) 16) (print (recv-int id)) (print (vm-state id)))))",
                spawn_with(&format!("{place}limit=100000"))
            ));
            assert_eq!(out, expected, "{place}, caché = {hide}");
        }
    }
    // nospawn : ni l'enfant ni ses descendants ne créent d'enfant ; nonative : pas d'enfant natif
    let out = check_outputs(&format!(
        "{}
(if (= id 0) (send-int 0 (vm-spawn)) (print (recv-int id)))",
        spawn_with("nospawn")
    ));
    assert_eq!(out, vec![-1]);
    let out = check_outputs(&format!(
        "{}
(if (= id 0)
    (let ((g (vm-spawn)))
      (if (= g 0) (send-int 0 (vm-spawn-native)) (send-int 0 (recv-int g))))
    (print (recv-int id)))",
        spawn_with("nonative")
    ));
    assert_eq!(out, vec![-1]);
    // nonative refuse aussi le groupe de fils
    let out = check_outputs(&format!(
        "{}
(if (= id 0) (send-int 0 (vm-spawn-pool)) (print (recv-int id)))",
        spawn_with("nonative")
    ));
    assert_eq!(out, vec![-1]);
    assert_eq!(
        check_outputs("(print (let ((b (sb-new))) (sb-puts! b \"limit=x 0 0\") (sys 76 (sb-str b) (sb-len b) 0 0)))"),
        vec![-22]
    );
    // deux placements à la fois (groupe de fils et file déterministe) : refusé
    assert_eq!(
        check_outputs("(print (let ((b (sb-new))) (sb-puts! b \"pool det 0 0\") (sys 76 (sb-str b) (sb-len b) 0 0)))"),
        vec![-22]
    );
}

/// Sorties seulement (interprété et JIT), sans exiger les mêmes comptes d'instructions.
fn check_outputs(src: &str) -> Vec<i64> {
    let a = ran(src, false, false);
    let b = ran(src, true, false);
    assert_eq!(a.result, Ok(()));
    assert_eq!(b.result, Ok(()));
    assert_eq!(a.out, b.out);
    a.out
}

#[test]
fn killing_a_middle_node_destroys_its_whole_subtree() {
    // A (natif) crée B (natif) qui boucle sans fin ; A prévient le parent puis attend ; le parent
    // tue A : le fil de A, puis celui de B, s'arrêtent (sinon le test ne finit pas)
    for (a, b) in [
        ("(vm-spawn-native)", "(vm-spawn-native)"),
        ("(vm-spawn)", "(vm-spawn-native)"),
        ("(vm-spawn-native)", "(vm-spawn)"),
        ("(vm-spawn-pool)", "(vm-spawn-pool)"),
        ("(vm-spawn-pool)", "(vm-spawn-native)"),
        ("(vm-spawn-native)", "(vm-spawn-pool)"),
        ("(vm-spawn)", "(vm-spawn-pool)"),
        ("(vm-spawn-det)", "(vm-spawn-det)"),
        ("(vm-spawn-det)", "(vm-spawn-native)"),
        ("(vm-spawn-pool)", "(vm-spawn-det)"),
    ] {
        let r = ran(
            &format!(
                "(define id {a})
(if (= id 0)
    (let ((g {b}))
      (if (= g 0) (while 1 0) (begin (send-int 0 g) (while 1 (idle -1) (sti) (cli)))))
    (begin (print (recv-int id)) (print (vm-kill id)) (print (vm-state id))))"
            ),
            true,
            false,
        );
        assert_eq!(r.result, Ok(()), "{a} {b}");
        assert_eq!(r.out, vec![1, 0, -3], "{a} {b}");
    }
}

#[test]
fn twenty_levels_of_nesting() {
    // chaque niveau crée le suivant (placements alternés) et ajoute 1 à ce qu'il reçoit
    let src = "(define (level n)
  (if (= n 0)
      0
      (let ((id (cond ((= (mod n 4) 0) (vm-spawn)) ((= (mod n 4) 1) (vm-spawn-native)) ((= (mod n 4) 2) (vm-spawn-det)) (1 (vm-spawn-pool)))))
        (if (= id 0)
            (begin (send-int 0 (level (- n 1))) 0)
            (+ 1 (recv-int id))))))
(define r (level 20))
(if (not (= r 0)) (print r))";
    for jit in [false, true] {
        let r = ran(src, jit, false);
        assert_eq!(r.result, Ok(()));
        assert_eq!(r.out, vec![20]);
    }
}

#[test]
fn a_budget_pauses_a_child_exactly_and_it_resumes() {
    // L'enfant attend le feu vert : même si le parent tarde, le calcul ne peut pas finir avant
    // l'attribution du budget. En pause entre deux budgets, il reprend et rend la même somme.
    // Sa réponse est retardée : une notification non traitée ne doit pas épuiser les essais du
    // parent en faisant revenir immédiatement chaque idle.
    let src =
        "(define (budget id n) (let ((b (sb-new))) (sb-uint! b id) (sb-putc! b 32) (sb-puts! b n) (sys 81 (sb-str b) (sb-len b) 0 0)))
(define id (vm-spawn))
(if (= id 0)
    (begin
      (recv-int 0)
      (let ((s 0) (i 0))
        (while (< i 100000) (set! s (+ s i)) (set! i (+ i 1)))
        (sti) (cli) (idle 100000)
        (send-int 0 s)))
    (begin
      (idle 100000)
      (print (budget id \"5000\"))
      (send-int id 1)
      (let ((tries 0))
        (while (and (= (& (vm-state id) 33) 1) (< tries 30000))
          (idle 1000) (sti) (cli) (set! tries (+ tries 1))))
      (print (& (vm-state id) 33))
      (if (= (& (vm-state id) 33) 33)
          (begin
            (print (vm-recv id))
            (budget id \"-\")
            (let ((tries 0))
              (while (and (= (& (vm-state id) 17) 1) (< tries 30000))
                (idle 1000) (sti) (cli) (set! tries (+ tries 1))))
            (if (= (& (vm-state id) 16) 16)
                (print (recv-int id))
                (print (vm-state id)))))))";
    for place in ["(vm-spawn)", "(vm-spawn-native)", "(vm-spawn-pool)", "(vm-spawn-det)"] {
        for jit in [false, true] {
            let r = ran(&src.replace("(vm-spawn)", place), jit, false);
            assert_eq!(r.result, Ok(()), "{place}, JIT={jit}");
            // budget accepté, en pause (32) et vivant (1), rien reçu (-11), puis la somme
            assert_eq!(r.out, vec![0, 33, -11, 4999950000], "{place}, JIT={jit}");
        }
    }
}

#[test]
fn a_waiting_child_can_be_copied() {
    // un modèle : l'enfant prépare une valeur puis attend une demande ; deux copies reçoivent
    // chacune une demande différente et répondent depuis le même état
    let src = "(define base 0)
(define id (vm-spawn))
(define (spawn-from n) (let ((b (sb-new))) (sb-puts! b \"from=\") (sb-uint! b n) (sys 76 (sb-str b) (sb-len b) 0 0)))
(if (= id 0)
    (begin (set! base 1000) (send-int 0 1) (send-int 0 (+ base (recv-int 0))))
    (begin
      (recv-int id)
      (while (= (& (vm-state id) 2) 0) (idle 1000))
      (let ((a (spawn-from id)) (b (spawn-from id)))
        (send-int a 1) (send-int b 2)
        (print (recv-int a)) (print (recv-int b))
        (print (spawn-from 99)))))";
    let out = check_outputs(src);
    assert_eq!(out, vec![1001, 1002, -3]);
    // source dans une file (groupe de fils, file déterministe) : copiée pendant qu'elle attend,
    // copies dans la même file ou ailleurs
    for (place, copies) in [
        ("(vm-spawn-det)", "from="),
        ("(vm-spawn-pool)", "from="),
        ("(vm-spawn-det)", "det from="),
        ("(vm-spawn-pool)", "pool from="),
        ("(vm-spawn)", "det from="),
    ] {
        let other = src.replace("(vm-spawn)", place).replace("\"from=\"", &format!("\"{copies}\""));
        assert_eq!(check_outputs(&other), vec![1001, 1002, -3], "{place} {copies}");
    }
}

#[test]
fn siblings_linked_by_their_parent_talk_directly() {
    // le parent crée a et b, les relie (VM_LINK 84 : chacun reçoit le numéro du canal vers
    // l'autre), leur donne ce numéro ; a envoie 20 à b par le lien direct, b répond 22 ; puis a
    // finit et b le voit (état de l'autre côté)
    let src = "(define (link a b) (let ((s (sb-new))) (sb-uint! s a) (sb-putc! s 32) (sb-uint! s b) (sys 84 (sb-str s) (sb-len s) 0 0)))
(define a (vm-spawn))
(if (= a 0)
    (let ((p (recv-int 0)))
      (send-int p 20)
      (send-int 0 (recv-int p)))
    (let ((b (vm-spawn)))
      (if (= b 0)
          (let ((p (recv-int 0)))
            (send-int p (+ 2 (recv-int p)))
            (while (= (& (vm-state p) 1) 1) (idle 1000))
            (send-int 0 (vm-state p)))
          (begin
            (print (link a b))
            (let ((pa 0) (pb 0) (n (sys 20 0 0 0 0)) (i 0))
              (sys 21 vm-buf n 0 0)
              (while (!= (load u8 (+ vm-buf i)) 32) (set! pa (+ (* pa 10) (- (load u8 (+ vm-buf i)) 48))) (set! i (+ i 1)))
              (set! i (+ i 1))
              (while (< i n) (set! pb (+ (* pb 10) (- (load u8 (+ vm-buf i)) 48))) (set! i (+ i 1)))
              (print (>= pa 1099511627776))
              (send-int a pa)
              (send-int b pb)
              (print (recv-int a))
              (print (recv-int b))
              (print (link a a)))))))";
    for place in ["(vm-spawn)", "(vm-spawn-pool)"] {
        let out = check_outputs(&src.replace("(vm-spawn)", place));
        // lien posé, numéros de canal ≥ PEER_BASE, réponse de b par le lien direct, b voit a fini (4)
        assert_eq!(out, vec![0, 1, 22, 4, -22], "{place}");
    }
}
