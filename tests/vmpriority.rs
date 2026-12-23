//! Priorités des VM enfants (plan des priorités des conteneurs) : deux enfants qui comptent
//! pendant que leur parent attend ; la part de chacun = son compte / la somme. Binaire à part : la
//! taille du groupe de fils est celle du processus.

//! Programmes : `tests/vm/prio_*.st` (Smalltalk système, épique #299, étape 10i-3c) ; le travail
//! de chaque enfant de `prio_counts` est un code (élément de démarrage) :
//! 0 compter jusqu'à la demande, 1 jusqu'à une échéance, 2 rien, 3 dormir puis compter,
//! 4 compter avec un enfant, 5 compter avec 20 enfants.

mod vmprog;

use vm::vm::pool;
use vmprog::kids_items;

const COUNT: i64 = 0;
const TIMED: i64 = 1;
const SLEEPER: i64 = 2;
const LATE: i64 = 3;
const FAMILY: i64 = 4;
const FAMILY20: i64 = 5;

fn output_with(name: &str, items: Vec<Vec<u8>>) -> Vec<i64> {
    let mut m = vmprog::program(name).vm(1 << 16).unwrap();
    m.set_boot_items(items);
    assert_eq!(m.run(), Ok(()));
    m.output().to_vec()
}

fn output(name: &str) -> Vec<i64> {
    output_with(name, Vec::new())
}

#[test]
fn a_priority_is_given_at_spawn_and_changed_by_the_parent_only() {
    // EINVAL 22, ESRCH 3, EPERM 1
    let out = output("prio_spawn");
    // l'enfant lit 7 et ne peut pas changer la sienne ; le parent passe de 7 à 2 ; erreurs ;
    // la racine a 5 ; enfant sans option : 5
    assert_eq!(out, vec![7, -1, 7, 7, 2, -22, -22, -22, -3, -22, 5, -22, -22, 5]);
}

#[test]
fn a_copy_keeps_the_priority_of_its_source() {
    let out = output("prio_copy");
    assert_eq!(out, vec![7, 3, -22]);
}

/// Comptes de deux enfants créés avec les options `a` et `b`, après `wait_us` d'attente du
/// parent (temps virtuel si `virtual_clock`).
fn counts(a: &str, b: &str, wait_us: u64, virtual_clock: bool, jit: bool) -> (i64, i64) {
    counts_with(a, b, COUNT, wait_us, virtual_clock, jit)
}

fn counts_with(a: &str, b: &str, b_work: i64, wait_us: u64, virtual_clock: bool, jit: bool) -> (i64, i64) {
    counts_both(a, COUNT, b, b_work, wait_us, virtual_clock, jit)
}

/// Comme `counts`, les enfants faisant les travaux `a_work` et `b_work` (chacun répond au parent
/// par un entier) ; les enfants d'un travail en famille ont les options `""`.
fn counts_both(a: &str, a_work: i64, b: &str, b_work: i64, wait_us: u64, virtual_clock: bool, jit: bool) -> (i64, i64) {
    counts_family(a, a_work, b, b_work, "", wait_us, virtual_clock, jit)
}

#[allow(clippy::too_many_arguments)]
fn counts_family(a: &str, a_work: i64, b: &str, b_work: i64, family: &str, wait_us: u64, virtual_clock: bool, jit: bool) -> (i64, i64) {
    let mut m = vmprog::program("prio_counts").vm(1 << 16).unwrap();
    m.set_boot_items(kids_items(&[a, b, family], &[a_work, b_work, wait_us as i64]));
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
    let t = counts_both("priority=9", TIMED, "", TIMED, 300_000, true, false);
    let r = t.0 as f64 / t.1.max(1) as f64;
    eprintln!("green 9/5 jusqu'à une échéance : {t:?} rapport {r:.2}");
    assert!((r / 16.0 - 1.0).abs() < 0.25, "échéance : {t:?}");
    // travail conservé : seul prêt, un enfant de priorité 1 va aussi vite qu'un de priorité 9
    let lo = counts_with("priority=1", "priority=9", SLEEPER, 100_000, true, false);
    let hi = counts_with("priority=9", "priority=1", SLEEPER, 100_000, true, false);
    eprintln!("seul prêt : priorité 1 {lo:?}, priorité 9 {hi:?}");
    assert_eq!(lo.0, hi.0, "seul prêt");
    // un dormeur n'accumule pas d'avance : B dort la première moitié puis partage à égalité
    // (A ≈ 3 B ; sans plancher au réveil, B prendrait toute la seconde moitié : A ≈ B)
    let late = counts_with("", "", LATE, 400_000, true, false);
    let r = late.0 as f64 / late.1 as f64;
    eprintln!("dormeur : {late:?} rapport {r:.2}");
    assert!((r / 3.0 - 1.0).abs() < 0.1, "dormeur : {late:?}");
    // hiérarchique : A et son propre enfant se partagent la part de A (A + petit-enfant ≈ B)
    let h = counts_family("", FAMILY, "", COUNT, "", 400_000, true, false);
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
    let h = counts_family("pool", FAMILY20, "pool", COUNT, "pool", 400_000, false, true);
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
}

/// Mesure (sans seuil) : 2 000 allers-retours de messages entre un parent et son enfant, selon le
/// placement de l'enfant (plan des conteneurs unifiés, étape 0).
#[test]
fn message_round_trips_by_placement() {
    for opts in ["", "native", "pool"] {
        let t = std::time::Instant::now();
        let out = output_with("prio_roundtrip", kids_items(&[opts], &[]));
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
    let t = counts_both("det priority=9", TIMED, "det", TIMED, 300_000, true, false);
    let r = t.0 as f64 / t.1.max(1) as f64;
    eprintln!("det 9/5 jusqu'à une échéance : {t:?} rapport {r:.2}");
    assert!((r / 16.0 - 1.0).abs() < 0.25, "det, échéance : {t:?}");
    let lo = counts_with("det priority=1", "det priority=9", SLEEPER, 100_000, true, false);
    let hi = counts_with("det priority=9", "det priority=1", SLEEPER, 100_000, true, false);
    eprintln!("det seul prêt : priorité 1 {lo:?}, priorité 9 {hi:?}");
    assert_eq!(lo.0, hi.0, "det, seul prêt");
    let late = counts_with("det", "det", LATE, 400_000, true, false);
    let r = late.0 as f64 / late.1 as f64;
    eprintln!("det dormeur : {late:?} rapport {r:.2}");
    assert!((r / 3.0 - 1.0).abs() < 0.1, "det, dormeur : {late:?}");
    // sous-arbre : 20 petits-enfants dans la même file que leur grand-parent
    let h = counts_family("det", FAMILY20, "det", COUNT, "det", 400_000, true, false);
    assert_eq!(
        h,
        counts_family("det", FAMILY20, "det", COUNT, "det", 400_000, true, true),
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
    let out = output("prio_quota");
    // 3 créés puis EAGAIN ; vus de l'enfant : 3 descendants, pas le droit de changer sa limite ;
    // le parent lit 3, change la limite (anciennes : 3, 5, aucune), erreurs ; la racine a 4
    // descendants (A et ses 3 enfants)
    assert_eq!(out, vec![3, -11, 3, -1, 3, 3, 5, -1, -3, -22, 4, -22]);

    // petits-enfants comptés ; une place rendue quand une VM est détruite
    let out = output("prio_quota2");
    // le petit-enfant ne peut pas créer une troisième VM ; B non plus ; g détruit (avec h) : 0
    // descendant, B recrée
    assert_eq!(out, vec![-11, -11, 0, 1]);
}
