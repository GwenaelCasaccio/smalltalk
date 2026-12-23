//! Programmes de test de la VM en Smalltalk système (`tests/vm`, étape 10i-3a) : chaque programme
//! tourne dans l'interpréteur ; ses sorties sont celles de `NOM.out` ; avec `NOM.err`, il échoue et
//! son erreur contient ce texte. `VM_BLESS=1` écrit les sorties obtenues (relire le diff).

mod vmprog;

use std::fs;

#[test]
fn every_vm_program_gives_its_expected_output() {
    let bless = std::env::var_os("VM_BLESS").is_some();
    let names = vmprog::names();
    assert!(names.len() >= 14, "{names:?}");
    for name in names.into_iter().filter(|n| !vmprog::WITH_ITEMS.contains(&n.as_str())) {
        let c = vmprog::program(&name);
        let mut m = c.vm(1 << 16).unwrap();
        let r = m.run();
        let out = vmprog::text(m.log());
        let dir = vmprog::dir();
        let err = dir.join(format!("{name}.err"));
        if err.exists() {
            let want = fs::read_to_string(&err).unwrap();
            let e = r.expect_err(&name).to_string();
            assert!(e.contains(want.trim()), "{name} : « {e} » ne contient pas « {} »", want.trim());
        } else {
            r.unwrap_or_else(|e| panic!("{name} : {e}\n{out}"));
        }
        let path = dir.join(format!("{name}.out"));
        if bless {
            fs::write(&path, &out).unwrap();
        } else {
            let want = fs::read_to_string(&path).unwrap_or_else(|_| panic!("{name}.out absent (VM_BLESS=1)"));
            assert_eq!(out, want, "{name}");
        }
    }
}

/// Un objet malformé ou sans `main!` est refusé par le lieur.
#[test]
fn a_program_without_entry_is_refused() {
    let opts = vm::lang::CompileOptions::default();
    assert!(vm::lang::link::program("pas un objet", &opts).is_err());
    let text = fs::read_to_string(vmprog::dir().join("heap.sysobj")).unwrap();
    assert!(vm::lang::link::program(&text.replace("main!", "autre!"), &opts).is_err());
}
