//! Priorités des VM enfants (plan des priorités des conteneurs) : deux enfants qui comptent
//! pendant que leur parent attend ; la part de chacun = son compte / la somme. Binaire à part : la
//! taille du groupe de fils est celle du processus.

use vm::lang::{CompileOptions, compile_named};
use vm::vm::pool;

const LIB: &str = r#"
(define num-b (sb-new))
(define (num-str n) (set-sbuf-len! num-b 0) (sb-uint! num-b n) num-b)
(define int-b (sb-new))
; fork avec des options (« native », « pool », …) devant les zones copiées
(define (vm-spawn-with opts)
  (let ((b (sb-new)))
    (sb-puts! b opts) (sb-putc! b 32) (sb-uint! b (heap-end)) (sb-putc! b 32) (sb-uint! b (heap-end))
    (sys 76 (sb-str b) (sb-len b) 0 0)))
(define (vm-send id s n) (let ((b (num-str id))) (sys 77 (sb-str b) (sb-len b) s n)))
(define vm-buf (malloc 4096))
(define (vm-recv id)
  (let ((b (num-str id)) (n 0))
    (set! n (sys 78 (sb-str b) (sb-len b) 0 0))
    (if (>= n 0) (sys 21 vm-buf 4096 0 0))
    n))
(define (on-msg n) 0)
(set-handler 19 on-msg)
(define (parse-int n)
  (let ((i 0) (v 0) (neg 0))
    (if (= (load u8 vm-buf) 45) (begin (set! neg 1) (set! i 1)))
    (while (< i n) (set! v (+ (* v 10) (- (load u8 (+ vm-buf i)) 48))) (set! i (+ i 1)))
    (if neg (- v) v)))
(define (send-int id v) (set-sbuf-len! int-b 0) (sb-int! int-b v) (vm-send id (sb-str int-b) (sb-len int-b)))
(define (recv-int id)
  (let ((n (vm-recv id)))
    (while (< n 0) (idle -1) (sti) (cli) (set! n (vm-recv id)))
    (parse-int n)))
(define (vm-priority id) (let ((b (num-str id))) (sys 86 (sb-str b) (sb-len b) 0 0)))
(define (vm-op-text op s) (sys op s (str-len s) 0 0))
(define (num-str-text n) (let ((b (num-str n))) (sb-putc! b 0) (sb-str b)))
; enfant : compte jusqu'au premier message du parent, puis rend son compte
(define (count-until-asked)
  (let ((c 0))
    (while (< (vm-recv 0) 0) (set! c (+ c 1)))
    (send-int 0 c)))
"#;

fn output(src: &str) -> Vec<i64> {
    let src = format!("{LIB}\n{src}");
    let compiled = compile_named(&[("prog", &src)], &CompileOptions::default()).unwrap_or_else(|e| panic!("{e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
    assert_eq!(m.run(), Ok(()));
    m.output().to_vec()
}

#[test]
fn a_priority_is_given_at_spawn_and_changed_by_the_parent_only() {
    // EINVAL 22, ESRCH 3, EPERM 1
    let out = output(
        "(define a (vm-spawn-with \"priority=7\"))
(if (= a 0)
    (begin (send-int 0 (vm-priority 0)) (send-int 0 (vm-op-text 86 \"0 3\")))
    (begin
      (print (recv-int a)) (print (recv-int a))
      (print (vm-priority a))
      (print (vm-op-text 86 \"1 2\"))
      (print (vm-priority a))
      (print (vm-op-text 86 \"1 0\")) (print (vm-op-text 86 \"1 10\")) (print (vm-op-text 86 \"1 x\"))
      (print (vm-op-text 86 \"9 5\")) (print (vm-op-text 86 \"1099511627776\"))
      (print (vm-priority 0))
      (print (vm-spawn-with \"priority=0\")) (print (vm-spawn-with \"priority=12\"))
      (let ((d (vm-spawn-with \"\")))
        (if (= d 0) (send-int 0 0) (begin (print (vm-priority d)) (recv-int d))))))",
    );
    // l'enfant lit 7 et ne peut pas changer la sienne ; le parent passe de 7 à 2 ; erreurs ;
    // la racine a 5 ; enfant sans option : 5
    assert_eq!(out, vec![7, -1, 7, 7, 2, -22, -22, -22, -3, -22, 5, -22, -22, 5]);
}

#[test]
fn a_copy_keeps_the_priority_of_its_source() {
    let out = output(
        "(define a (vm-spawn-with \"priority=7\"))
(if (= a 0)
    (recv-int 0)
    (begin
      (while (= (& (vm-op-text 79 \"1\") 2) 0) (idle 1000))
      (let ((c (vm-spawn-with \"from=1\")) (d (vm-spawn-with \"from=1 priority=3\")))
        (print (vm-priority c)) (print (vm-priority d)) (print (vm-spawn-with \"from=1 priority=10\"))
        (vm-op-text 80 \"1\") (vm-op-text 80 \"2\") (vm-op-text 80 \"3\"))))",
    );
    assert_eq!(out, vec![7, 3, -22]);
}

/// Comptes de deux enfants créés avec les options `a` et `b`, après `wait_us` d'attente du
/// parent (temps virtuel si `virtual_clock`).
fn counts(a: &str, b: &str, wait_us: u64, virtual_clock: bool, jit: bool) -> (i64, i64) {
    counts_with(a, b, "(count-until-asked)", wait_us, virtual_clock, jit)
}

fn counts_with(a: &str, b: &str, b_body: &str, wait_us: u64, virtual_clock: bool, jit: bool) -> (i64, i64) {
    counts_both(a, "(count-until-asked)", b, b_body, wait_us, virtual_clock, jit)
}

/// Comme `counts`, les enfants exécutant `a_body` et `b_body` (chacun répond au parent par un
/// entier).
fn counts_both(a: &str, a_body: &str, b: &str, b_body: &str, wait_us: u64, virtual_clock: bool, jit: bool) -> (i64, i64) {
    let src = format!(
        "{LIB}
(define a (vm-spawn-with \"{a}\"))
(if (= a 0)
    {a_body}
    (let ((b (vm-spawn-with \"{b}\")))
      (if (= b 0)
          {b_body}
          (begin
            (idle {wait_us})
            (send-int a 0) (send-int b 0)
            (print (recv-int a)) (print (recv-int b))))))"
    );
    let compiled = compile_named(&[("prog", &src)], &CompileOptions::default()).unwrap_or_else(|e| panic!("{e}"));
    let mut m = compiled.vm(1 << 16).unwrap();
    m.set_jit_options(jit, 1, false);
    if virtual_clock {
        m.set_virtual_clock();
    }
    assert_eq!(m.run(), Ok(()));
    let out = m.output().to_vec();
    (out[0], out[1])
}

fn share(c: (i64, i64)) -> f64 {
    c.0 as f64 / (c.0 + c.1) as f64
}

#[test]
fn children_share_the_processor() {
    // green : déterministe (horloge virtuelle), interprété = JIT
    let g = counts("", "", 20_000, true, false);
    assert_eq!(g, counts("", "", 20_000, true, true), "green : interprété / JIT");
    eprintln!("green : {g:?} part de A {:.3}", share(g));
    assert!((share(g) - 0.5).abs() < 0.02, "green : {g:?}");

    // green, priorités : parts proportionnelles aux poids (2^(p-1)), à quelques % près
    for (pa, pb, ratio) in [(9, 5, 16.0), (6, 5, 2.0), (5, 1, 16.0), (9, 1, 256.0), (5, 5, 1.0)] {
        let (a, b) = (format!("priority={pa}"), format!("priority={pb}"));
        let c = counts(&a, &b, 400_000, true, false);
        assert_eq!(c, counts(&a, &b, 400_000, true, true), "{pa}/{pb} : interprété / JIT");
        let r = c.0 as f64 / c.1.max(1) as f64;
        eprintln!("green {pa}/{pb} : {c:?} rapport {r:.2} (attendu {ratio})");
        // 9/1 : B ne fait que quelques tranches, à une près
        let tol = if ratio > 100.0 { 0.3 } else { 0.1 };
        assert!((r / ratio - 1.0).abs() < tol, "green {pa}/{pb} : {c:?} rapport {r:.2}");
    }
    // compter jusqu'à une échéance de sa propre horloge : l'horloge virtuelle d'un enfant qui
    // laisse passer son tour avance aussi (sinon les deux comptent autant)
    let timed = "(let ((c 0) (end (+ (clock) 100000))) (while (< (clock) end) (set! c (+ c 1))) (recv-int 0) (send-int 0 c))";
    let t = counts_both("priority=9", timed, "", timed, 300_000, true, false);
    let r = t.0 as f64 / t.1.max(1) as f64;
    eprintln!("green 9/5 jusqu'à une échéance : {t:?} rapport {r:.2}");
    assert!((r / 16.0 - 1.0).abs() < 0.25, "échéance : {t:?}");
    // travail conservé : seul prêt, un enfant de priorité 1 va aussi vite qu'un de priorité 9
    let sleeper = "(begin (recv-int 0) (send-int 0 0))";
    let lo = counts_with("priority=1", "priority=9", sleeper, 100_000, true, false);
    let hi = counts_with("priority=9", "priority=1", sleeper, 100_000, true, false);
    eprintln!("seul prêt : priorité 1 {lo:?}, priorité 9 {hi:?}");
    assert_eq!(lo.0, hi.0, "seul prêt");
    // un dormeur n'accumule pas d'avance : B dort la première moitié puis partage à égalité
    // (A ≈ 3 B ; sans plancher au réveil, B prendrait toute la seconde moitié : A ≈ B)
    let late = counts_with("", "", "(begin (idle 200000) (count-until-asked))", 400_000, true, false);
    let r = late.0 as f64 / late.1 as f64;
    eprintln!("dormeur : {late:?} rapport {r:.2}");
    assert!((r / 3.0 - 1.0).abs() < 0.1, "dormeur : {late:?}");
    // hiérarchique : A et son propre enfant se partagent la part de A (A + petit-enfant ≈ B)
    let family = "(let ((g (vm-spawn-with \"\")))
  (if (= g 0) (count-until-asked)
      (let ((c 0)) (while (< (vm-recv 0) 0) (set! c (+ c 1))) (send-int g 0) (send-int 0 (+ c (recv-int g))))))";
    let h = counts_both("", family, "", "(count-until-asked)", 400_000, true, false);
    let r = h.0 as f64 / h.1 as f64;
    eprintln!("sous-arbre : {h:?} rapport {r:.2}");
    assert!((r - 1.0).abs() < 0.1, "sous-arbre : {h:?}");

    // groupe de fils, un seul fil : les deux se partagent le fil selon leurs poids (temps réel :
    // à 25 % près)
    pool::set_threads(1);
    let p = counts("pool", "pool", 200_000, false, true);
    eprintln!("groupe (1 fil) : {p:?} part de A {:.3}", share(p));
    assert!((share(p) - 0.5).abs() < 0.05, "groupe : {p:?}");
    for (pa, pb, ratio) in [(9, 5, 16.0), (6, 5, 2.0), (5, 1, 16.0)] {
        let c = counts(&format!("pool priority={pa}"), &format!("pool priority={pb}"), 300_000, false, true);
        let r = c.0 as f64 / c.1.max(1) as f64;
        eprintln!("groupe (1 fil) {pa}/{pb} : {c:?} rapport {r:.2} (attendu {ratio})");
        assert!((r / ratio - 1.0).abs() < 0.25, "groupe {pa}/{pb} : {c:?} rapport {r:.2}");
    }
    // hiérarchique : A et ses 20 enfants du groupe se partagent la part de A (A + enfants ≈ B ;
    // une file plate donnerait 21 parts à A)
    let family = "(let ((ids (malloc 160)) (i 0) (child 0))
  (while (< i 20)
    (let ((k (vm-spawn-with \"pool\")))
      (if (= k 0) (begin (set! child 1) (set! i 20)) (begin (store (+ ids (* 8 i)) k) (set! i (+ i 1))))))
  (if child (count-until-asked)
      (let ((c 0) (j 0) (t 0))
        (while (< (vm-recv 0) 0) (set! c (+ c 1)))
        (while (< j 20) (send-int (load (+ ids (* 8 j))) 0) (set! j (+ j 1)))
        (set! j 0)
        (while (< j 20) (set! t (+ t (recv-int (load (+ ids (* 8 j)))))) (set! j (+ j 1)))
        (send-int 0 (+ c t)))))";
    let h = counts_both("pool", family, "pool", "(count-until-asked)", 400_000, false, true);
    let r = h.0 as f64 / h.1.max(1) as f64;
    eprintln!("groupe (1 fil) sous-arbre de 21 VM / 1 : {h:?} rapport {r:.2}");
    assert!((r - 1.0).abs() < 0.25, "groupe, sous-arbre : {h:?}");

    // deux fils pour deux VM : chacune a le sien, la priorité ne retire rien à la plus basse
    pool::set_threads(2);
    let solo = counts("pool priority=9", "pool priority=1", 200_000, false, true);
    eprintln!("groupe (2 fils) 9/1 : {solo:?} part de A {:.3}", share(solo));
    assert!(share(solo) < 0.75, "groupe (2 fils) : {solo:?}");

    // natif : un fil système chacun
    let n = counts("native", "native", 200_000, false, true);
    eprintln!("natif : {n:?} part de A {:.3}", share(n));
    assert!(n.0 > 0 && n.1 > 0, "natif : {n:?}");

    // natif, priorité 1 : nice du fil = celui du processus + 12 (vu dans /proc)
    #[cfg(target_os = "linux")]
    {
        let done = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let d = done.clone();
        let watcher = std::thread::spawn(move || {
            let mut seen = Vec::new();
            while !d.load(std::sync::atomic::Ordering::SeqCst) {
                seen.extend(child_nices());
                std::thread::sleep(std::time::Duration::from_millis(5));
            }
            seen
        });
        let c = counts("native priority=1", "native", 200_000, false, true);
        done.store(true, std::sync::atomic::Ordering::SeqCst);
        let seen = watcher.join().unwrap();
        let base = own_nice();
        eprintln!("natif 1/5 : {c:?} nices vus {:?} (processus {base})", {
            let mut v = seen.clone();
            v.sort();
            v.dedup();
            v
        });
        assert!(seen.contains(&(base + 12).min(19)), "nice 1 : {seen:?}");
        assert!(seen.contains(&base), "nice 5 : {seen:?}");
    }
}

/// Nice des fils `vm-child-*` de ce processus.
#[cfg(target_os = "linux")]
fn child_nices() -> Vec<i32> {
    let mut v = Vec::new();
    let Ok(dir) = std::fs::read_dir("/proc/self/task") else { return v };
    for e in dir.flatten() {
        let p = e.path();
        let comm = std::fs::read_to_string(p.join("comm")).unwrap_or_default();
        if !comm.starts_with("vm-child-") {
            continue;
        }
        if let Some(n) = std::fs::read_to_string(p.join("stat")).ok().and_then(|st| nice_of(&st)) {
            v.push(n);
        }
    }
    v
}

#[cfg(target_os = "linux")]
fn own_nice() -> i32 {
    std::fs::read_to_string("/proc/self/stat").ok().and_then(|st| nice_of(&st)).unwrap()
}

/// 19e champ de `stat` (le nom entre parenthèses peut contenir des blancs).
#[cfg(target_os = "linux")]
fn nice_of(stat: &str) -> Option<i32> {
    let rest = &stat[stat.rfind(')')? + 1..];
    rest.split_whitespace().nth(16)?.parse().ok()
}

/// Mesure (sans seuil) : 2 000 allers-retours de messages entre un parent et son enfant, selon le
/// placement de l'enfant (plan des conteneurs unifiés, étape 0).
#[test]
fn message_round_trips_by_placement() {
    for opts in ["", "native", "pool"] {
        let src = format!(
            "(define a (vm-spawn-with \"{opts}\"))
(if (= a 0)
    (let ((v 0)) (set! v (recv-int 0)) (while (>= v 0) (send-int 0 (+ v 1)) (set! v (recv-int 0))))
    (let ((i 0) (s 0))
      (while (< i 2000) (send-int a i) (set! s (+ s (recv-int a))) (set! i (+ i 1)))
      (send-int a -1)
      (print s)))"
        );
        let t = std::time::Instant::now();
        let out = output(&src);
        let us = t.elapsed().as_micros() as f64 / 2000.0;
        assert_eq!(out, vec![2001000]);
        eprintln!("[{opts}] aller-retour : {us:.1} µs");
    }
}

/// File déterministe (plan des conteneurs unifiés, étape 2) : mêmes parts que les enfants green,
/// déterministe (interprété = JIT), horloge virtuelle de l'arbre.
#[test]
fn the_deterministic_queue_shares_like_green() {
    let g = counts("det", "det", 20_000, true, false);
    assert_eq!(g, counts("det", "det", 20_000, true, true), "det : interprété / JIT");
    eprintln!("det : {g:?} part de A {:.3}", share(g));
    assert!((share(g) - 0.5).abs() < 0.02, "det : {g:?}");
    for (pa, pb, ratio) in [(9, 5, 16.0), (6, 5, 2.0), (5, 1, 16.0), (5, 5, 1.0)] {
        let (a, b) = (format!("det priority={pa}"), format!("det priority={pb}"));
        let c = counts(&a, &b, 400_000, true, false);
        assert_eq!(c, counts(&a, &b, 400_000, true, true), "det {pa}/{pb} : interprété / JIT");
        let r = c.0 as f64 / c.1.max(1) as f64;
        eprintln!("det {pa}/{pb} : {c:?} rapport {r:.2} (attendu {ratio})");
        assert!((r / ratio - 1.0).abs() < 0.1, "det {pa}/{pb} : {c:?} rapport {r:.2}");
    }
    let timed = "(let ((c 0) (end (+ (clock) 100000))) (while (< (clock) end) (set! c (+ c 1))) (recv-int 0) (send-int 0 c))";
    let t = counts_both("det priority=9", timed, "det", timed, 300_000, true, false);
    let r = t.0 as f64 / t.1.max(1) as f64;
    eprintln!("det 9/5 jusqu'à une échéance : {t:?} rapport {r:.2}");
    assert!((r / 16.0 - 1.0).abs() < 0.25, "det, échéance : {t:?}");
    let sleeper = "(begin (recv-int 0) (send-int 0 0))";
    let lo = counts_with("det priority=1", "det priority=9", sleeper, 100_000, true, false);
    let hi = counts_with("det priority=9", "det priority=1", sleeper, 100_000, true, false);
    eprintln!("det seul prêt : priorité 1 {lo:?}, priorité 9 {hi:?}");
    assert_eq!(lo.0, hi.0, "det, seul prêt");
    let late = counts_with("det", "det", "(begin (idle 200000) (count-until-asked))", 400_000, true, false);
    let r = late.0 as f64 / late.1 as f64;
    eprintln!("det dormeur : {late:?} rapport {r:.2}");
    assert!((r / 3.0 - 1.0).abs() < 0.1, "det, dormeur : {late:?}");
    // sous-arbre : 20 petits-enfants dans la même file que leur grand-parent
    let family = "(let ((ids (malloc 160)) (i 0) (child 0))
  (while (< i 20)
    (let ((k (vm-spawn-with \"det\")))
      (if (= k 0) (begin (set! child 1) (set! i 20)) (begin (store (+ ids (* 8 i)) k) (set! i (+ i 1))))))
  (if child (count-until-asked)
      (let ((c 0) (j 0) (t 0))
        (while (< (vm-recv 0) 0) (set! c (+ c 1)))
        (while (< j 20) (send-int (load (+ ids (* 8 j))) 0) (set! j (+ j 1)))
        (set! j 0)
        (while (< j 20) (set! t (+ t (recv-int (load (+ ids (* 8 j)))))) (set! j (+ j 1)))
        (send-int 0 (+ c t)))))";
    let h = counts_both("det", family, "det", "(count-until-asked)", 400_000, true, false);
    assert_eq!(
        h,
        counts_both("det", family, "det", "(count-until-asked)", 400_000, true, true),
        "det sous-arbre : interprété / JIT"
    );
    let r = h.0 as f64 / h.1.max(1) as f64;
    eprintln!("det sous-arbre de 21 VM / 1 : {h:?} rapport {r:.2}");
    assert!((r - 1.0).abs() < 0.15, "det, sous-arbre : {h:?}");
}

/// Quota de VM d'un sous-arbre (plan des conteneurs unifiés, étape 5) : `maxvms=N` à la création,
/// `VM_MAXVMS` (87) pour lire et changer ; toute la descendance compte ; une place est rendue à la
/// destruction d'une VM ; EAGAIN 11, EPERM 1.
#[test]
fn a_subtree_has_a_vm_quota() {
    let out = output(
        "(define a (vm-spawn-with \"maxvms=3\"))
(if (= a 0)
    (let ((i 0) (r 0) (ok 0) (fail 0))
      (while (< i 5)
        (set! r (vm-spawn-with \"det\"))
        (if (= r 0)
            (begin (recv-int 0) (set! i 99))
            (begin (if (> r 0) (set! ok (+ ok 1)) (set! fail r)) (set! i (+ i 1)))))
      (if (< i 99)
          (begin
            (send-int 0 ok) (send-int 0 fail)
            (send-int 0 (vm-op-text 87 \"0\")) (send-int 0 (vm-op-text 87 \"0 9\"))
            (recv-int 0))))
    (begin
      (print (recv-int a)) (print (recv-int a)) (print (recv-int a)) (print (recv-int a))
      (print (vm-op-text 87 \"1\"))
      (print (vm-op-text 87 \"1 5\")) (print (vm-op-text 87 \"1 -\")) (print (vm-op-text 87 \"1 4\"))
      (print (vm-op-text 87 \"9\")) (print (vm-op-text 87 \"1 x\"))
      (print (vm-op-text 87 \"0\"))
      (print (vm-spawn-with \"maxvms=x\"))))",
    );
    // 3 créés puis EAGAIN ; vus de l'enfant : 3 descendants, pas le droit de changer sa limite ;
    // le parent lit 3, change la limite (anciennes : 3, 5, aucune), erreurs ; la racine a 4
    // descendants (A et ses 3 enfants)
    assert_eq!(out, vec![3, -11, 3, -1, 3, 3, 5, -1, -3, -22, 4, -22]);

    // petits-enfants comptés ; une place rendue quand une VM est détruite
    let out = output(
        "(define b (vm-spawn-with \"maxvms=2\"))
(if (= b 0)
    (let ((g (vm-spawn-with \"det\")))
      (if (= g 0)
          (let ((h (vm-spawn-with \"det\")))
            (if (= h 0) (recv-int 0)
                (begin (send-int 0 (vm-spawn-with \"det\")) (recv-int 0))))
          (begin
            (send-int 0 (recv-int g))
            (send-int 0 (vm-spawn-with \"det\"))
            (vm-op-text 80 (num-str-text g))
            (send-int 0 (vm-op-text 87 \"0\"))
            (let ((k (vm-spawn-with \"det\")))
              (if (= k 0) 0 (begin (send-int 0 (> k 0)) (recv-int 0)))))))
    (begin (print (recv-int b)) (print (recv-int b)) (print (recv-int b)) (print (recv-int b))))",
    );
    // le petit-enfant ne peut pas créer une troisième VM ; B non plus ; g détruit (avec h) : 0
    // descendant, B recrée
    assert_eq!(out, vec![-11, -11, 0, 1]);
}
