//! VM enfants (plan des conteneurs en VM, étape 2) : `fs::VM_SPAWN` copie la VM (comme `fork`),
//! l'enfant tourne par tranches avec son parent sans le bloquer, ils s'envoient des messages
//! (`VM_SEND` / `VM_RECV`, vecteur 19 levé chez le destinataire), l'enfant peut avoir ses propres
//! enfants ; état (`VM_STATE`) et destruction (`VM_KILL`). L'interpréteur reste l'oracle du JIT.
//! Programmes : `tests/vm/kids_*.st` (Smalltalk système, bibliothèque `tests/vm/lib/kids.st` ;
//! épique #299, étape 10i-3c) ; les options de chaque fork (placement, limites) sont des éléments de
//! démarrage (`vmprog::kids_items`).

mod vmprog;

use vm::Vm;
use vmprog::kids_items;

struct Ran {
    out: Vec<i64>,
    result: Result<(), String>,
    instructions: u64,
}

fn machine(name: &str, items: Vec<Vec<u8>>, jit: bool, virtual_clock: bool) -> Vm {
    let mut m = vmprog::program(name).vm(1 << 16).unwrap();
    m.set_boot_items(items);
    m.set_jit_options(jit, 1, false);
    if virtual_clock {
        m.set_virtual_clock();
    }
    m
}

fn ran(name: &str, items: Vec<Vec<u8>>, jit: bool, virtual_clock: bool) -> Ran {
    let mut m = machine(name, items, jit, virtual_clock);
    let r = m.run();
    Ran {
        out: m.output().to_vec(),
        result: r.map_err(|e| e.to_string()),
        instructions: m.instructions(),
    }
}

/// Tous les sites au même placement.
fn all(place: &str) -> Vec<Vec<u8>> {
    kids_items(&[place; 3], &[])
}

/// Même programme interprété et sous le JIT : mêmes sorties et même compte d'instructions ; puis
/// les enfants dans la file déterministe de l'arbre (`det`) : mêmes sorties qu'en green, et
/// interprété = JIT.
fn check_with(name: &str, params: &[i64], virtual_clock: bool) -> Vec<i64> {
    let green = kids_items(&[], params);
    let a = ran(name, green.clone(), false, virtual_clock);
    let b = ran(name, green, true, virtual_clock);
    assert_eq!(a.result, Ok(()), "{name} interprété");
    assert_eq!(b.result, Ok(()), "{name} JIT");
    assert_eq!(a.out, b.out, "{name} sorties : interprété / JIT");
    assert_eq!(a.instructions, b.instructions, "{name} instructions : interprété / JIT");
    let det = kids_items(&["det"; 3], params);
    let c = ran(name, det.clone(), false, virtual_clock);
    let d = ran(name, det, true, virtual_clock);
    assert_eq!(c.result, Ok(()), "{name} det, interprété");
    assert_eq!(d.result, Ok(()), "{name} det, JIT");
    assert_eq!(c.out, a.out, "{name} sorties : det / green");
    assert_eq!(c.out, d.out, "{name} sorties det : interprété / JIT");
    assert_eq!(c.instructions, d.instructions, "{name} instructions det : interprété / JIT");
    a.out
}

fn check(name: &str, virtual_clock: bool) -> Vec<i64> {
    check_with(name, &[], virtual_clock)
}

#[test]
fn a_child_is_a_copy_with_its_own_memory() {
    // numéro 1, message 42, X du parent 1, enfant fini (VMS_HALTED)
    assert_eq!(check("kids_copy", false), vec![1, 42, 1, 4]);
}

#[test]
fn parent_and_child_exchange_messages_both_ways() {
    assert_eq!(check("kids_pingpong", false), vec![9900]);
}

#[test]
fn a_child_can_have_its_own_children() {
    // (le print de l'enfant reste dans sa VM)
    assert_eq!(check("kids_nested", false), vec![43]);
}

#[test]
fn the_parent_keeps_running_while_its_child_computes() {
    assert_eq!(check("kids_busy", false), vec![b'4' as i64, 1]);
}

#[test]
fn a_child_can_be_killed_and_its_errors_are_seen() {
    // a vivant (1), tué (0), inconnu (-ESRCH = -3) ; b mort en erreur (8), envoi refusé (-3)
    assert_eq!(check("kids_kill", false), vec![1, 0, -3, 8, -3]);
}

#[test]
fn the_error_of_a_dead_child_can_be_read() {
    let mut m = machine("kids_dead", Vec::new(), false, false);
    assert_eq!(m.run(), Ok(()));
    assert_eq!(m.output(), &[8]);
    assert_eq!(m.child_count(), 1);
}

#[test]
fn virtual_time_is_shared_by_the_tree_of_vms() {
    // horloge virtuelle : l'enfant attend 50 ms ; tout l'arbre attend, le temps saute (déterministe)
    for _ in 0..2 {
        assert_eq!(check("kids_clock", true), vec![1, 1]);
    }
    let a = ran("kids_clock", kids_items(&[], &[1]), false, true);
    let b = ran("kids_clock", kids_items(&[], &[1]), false, true);
    assert_eq!(a.out, b.out, "horloge virtuelle : même temps à chaque fois");
}

#[test]
fn a_parent_alone_after_its_children_does_not_wait_forever() {
    assert_eq!(check("kids_alone", false), vec![2, 3]);
}

#[test]
fn spawn_refuses_bad_zones() {
    // vide, une zone, hors de la mémoire, limite illisible, deux placements (pool et det)
    assert_eq!(check("kids_badzones", false), vec![-22, -22, -22, -22, -22]);
}

/// Placements natif (l'enfant tourne dans son fil) et groupe de fils : les sorties sont celles du
/// placement green ; les comptes d'instructions dépendent du temps réel (attentes), ils ne sont
/// pas comparés.
fn check_native(name: &str) -> Vec<i64> {
    let green = check(name, false);
    for place in ["native", "pool", "det"] {
        for jit in [false, true] {
            let r = ran(name, all(place), jit, false);
            assert_eq!(r.result, Ok(()), "{name} {place} (JIT {jit})");
            assert_eq!(r.out, green, "{name} {place} (JIT {jit}) / green");
        }
    }
    green
}

#[test]
fn native_children_behave_like_green_ones() {
    assert_eq!(check_native("kids_copy"), vec![1, 42, 1, 4]);
    assert_eq!(check_native("kids_pingpong"), vec![9900]);
}

#[test]
fn placements_can_be_mixed_in_a_tree() {
    for sites in [
        ["native", "green", "native"],
        ["green", "native", "green"],
        ["pool", "green", "pool"],
        ["green", "pool", "native"],
        ["pool", "pool", "pool"],
        ["native", "pool", "green"],
        ["det", "det", "det"],
        ["det", "green", "det"],
        ["det", "native", "det"],
        ["pool", "det", "green"],
    ] {
        for jit in [false, true] {
            let r = ran("kids_chain3", kids_items(&sites, &[]), jit, false);
            assert_eq!(r.result, Ok(()), "{sites:?}");
            assert_eq!(r.out, vec![42], "{sites:?}");
        }
    }
}

#[test]
fn a_native_child_that_loops_forever_can_be_killed() {
    for place in ["native", "pool", "det"] {
        let r = ran("kids_loopkill", kids_items(&[place], &[]), true, false);
        assert_eq!(r.result, Ok(()), "{place}");
        assert_eq!(r.out, vec![1, 0, -3], "{place}");
    }
}

#[test]
fn a_native_child_runs_without_its_parent() {
    // le parent crée l'enfant puis ne tourne plus (la tranche s'arrête au fork) ; pendant ce
    // temps l'enfant natif calcule et finit : le parent le trouve fini, son message en attente
    for place in ["native", "pool"] {
        let mut m = machine("kids_solo", kids_items(&[place], &[]), true, false);
        assert_eq!(m.run_slice(1_000_000), Ok(vm::Status::Yielded));
        assert_eq!(m.child_count(), 1);
        // le parent ne tourne pas pendant ce temps
        std::thread::sleep(std::time::Duration::from_millis(300));
        assert_eq!(m.run(), Ok(()));
        // fini (4) avec des messages (16), puis la somme
        assert_eq!(m.output(), &[20, 19_999_900_000], "{place}");
    }
}

/// Sorties seulement (interprété et JIT), sans exiger les mêmes comptes d'instructions.
fn check_outputs(name: &str, items: Vec<Vec<u8>>) -> Vec<i64> {
    let a = ran(name, items.clone(), false, false);
    let b = ran(name, items, true, false);
    assert_eq!(a.result, Ok(()), "{name}");
    assert_eq!(b.result, Ok(()), "{name}");
    assert_eq!(a.out, b.out, "{name}");
    a.out
}

#[test]
fn spawn_options_limit_and_withhold_capabilities() {
    // budget d'instructions : l'enfant qui boucle meurt
    for place in ["", "native ", "pool ", "det "] {
        let opts = format!("{place}limit=100000");
        assert_eq!(check_outputs("kids_limit", kids_items(&[&opts], &[])), vec![8], "{place}");
    }
    // les instructions retirées du temps virtuel (CLOCK_HIDE, 89 : contrôles de mise au point comme
    // ST_GC_VERIFY) ne comptent pas non plus dans la limite : une boucle cachée bien plus longue que
    // la limite, puis une réponse ; la même boucle visible fait mourir l'enfant
    for place in ["", "native ", "pool ", "det "] {
        for (hide, expected) in [(1, vec![7]), (0, vec![8])] {
            let opts = format!("{place}limit=100000");
            assert_eq!(
                check_outputs("kids_hidden", kids_items(&[&opts], &[hide])),
                expected,
                "{place}, caché = {hide}"
            );
        }
    }
    // nospawn : ni l'enfant ni ses descendants ne créent d'enfant ; nonative : pas d'enfant natif,
    // ni dans le groupe de fils
    assert_eq!(check_outputs("kids_nospawn", kids_items(&["nospawn"], &[])), vec![-1]);
    assert_eq!(
        check_outputs("kids_nonative", kids_items(&["nonative", "green", "native"], &[])),
        vec![-1]
    );
    assert_eq!(check_outputs("kids_nospawn", kids_items(&["nonative", "pool"], &[])), vec![-1]);
}

#[test]
fn killing_a_middle_node_destroys_its_whole_subtree() {
    // A crée B qui boucle sans fin ; A prévient le parent puis attend ; le parent tue A : le fil
    // de A, puis celui de B, s'arrêtent (sinon le test ne finit pas)
    for sites in [
        ["native", "native"],
        ["green", "native"],
        ["native", "green"],
        ["pool", "pool"],
        ["pool", "native"],
        ["native", "pool"],
        ["green", "pool"],
        ["det", "det"],
        ["det", "native"],
        ["pool", "det"],
    ] {
        let r = ran("kids_middle", kids_items(&sites, &[]), true, false);
        assert_eq!(r.result, Ok(()), "{sites:?}");
        assert_eq!(r.out, vec![1, 0, -3], "{sites:?}");
    }
}

#[test]
fn twenty_levels_of_nesting() {
    // chaque niveau crée le suivant (placements alternés) et ajoute 1 à ce qu'il reçoit
    for jit in [false, true] {
        let r = ran("kids_levels", kids_items(&["green", "native", "det", "pool"], &[]), jit, false);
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
    for place in ["green", "native", "pool", "det"] {
        for jit in [false, true] {
            let r = ran("kids_budget", kids_items(&[place], &[]), jit, false);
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
    assert_eq!(check_outputs("kids_template", Vec::new()), vec![1001, 1002, -3]);
    // source dans une file (groupe de fils, file déterministe) : copiée pendant qu'elle attend,
    // copies dans la même file ou ailleurs
    for (place, copies) in [
        ("det", "from="),
        ("pool", "from="),
        ("det", "det from="),
        ("pool", "pool from="),
        ("green", "det from="),
    ] {
        assert_eq!(
            check_outputs("kids_template", kids_items(&[place, copies], &[])),
            vec![1001, 1002, -3],
            "{place} {copies}"
        );
    }
}

#[test]
fn siblings_linked_by_their_parent_talk_directly() {
    for place in ["green", "pool"] {
        // lien posé, numéros de canal ≥ PEER_BASE, réponse de b par le lien direct, b voit a fini (4)
        assert_eq!(
            check_outputs("kids_siblings", kids_items(&[place], &[])),
            vec![0, 1, 22, 4, -22],
            "{place}"
        );
    }
}
