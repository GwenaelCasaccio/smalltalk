//! Groupe de fils des VM enfants (`vm::vm::pool`, placement `pool` de `fs::VM_SPAWN`) : binaire à
//! part, un seul test (la taille du groupe est celle du processus). Beaucoup d'enfants garés
//! n'occupent pas de fil ; un fil coincé dans une instruction longue est relevé par un autre.

//! Programmes : `tests/vm/pool_*.st` (Smalltalk système, épique #299, étape 10i-3c).

mod vmprog;

use vm::lang::CompileOptions;
use vm::vm::pool;
use vmprog::kids_items;

fn run(name: &str, items: Vec<Vec<u8>>, heap_cells: u64) -> Vec<i64> {
    let opts = CompileOptions {
        heap_cells,
        ..CompileOptions::default()
    };
    let mut m = vmprog::program_with(name, &opts).vm(1 << 16).unwrap();
    m.set_boot_items(items);
    m.set_jit_options(true, 1, false);
    assert_eq!(m.run(), Ok(()));
    m.output().to_vec()
}

#[test]
fn the_pool_runs_many_children_on_few_threads_and_relieves_a_stuck_one() {
    // 200 enfants, chacun garé jusqu'à sa demande, sur 2 fils
    pool::set_threads(2);
    let out = run("pool_many", kids_items(&["pool"], &[]), 1 << 16);
    let expected: i64 = (0..200i64).map(|j| (1000 + j) * (999 + j) / 2).sum();
    assert_eq!(out, vec![expected]);
    let st = pool::stats();
    assert_eq!(st.tasks, 200);
    // un fil par enfant aurait fait 200 fils ; seuls 2, plus d'éventuels fils de relève (une
    // tranche ralentie par une machine chargée)
    assert!(st.spawned as usize <= 2 + st.relief as usize, "{st:?}");
    assert!(st.threads <= 2 + st.stuck, "{st:?}");

    // un seul fil : A reste dans une tranche sans fin (chaque instruction compare deux zones de
    // 64 Mo jamais écrites, dans la moitié haute du tas : le début porte les tampons du programme,
    // la comparaison s'y arrêterait au premier octet) ; B ne répond que si un fil de relève vient
    // prendre le relais
    pool::set_threads(1);
    let before = pool::stats().relief;
    let (from, n) = (1u64 << 27, 1u64 << 26);
    let out = run("pool_stuck", kids_items(&["pool"], &[from as i64, n as i64]), 1 << 25);
    assert_eq!(out, vec![42, 1], "B répond, A tourne encore");
    let st = pool::stats();
    assert!(st.relief > before, "aucun fil de relève : {st:?}");
}
