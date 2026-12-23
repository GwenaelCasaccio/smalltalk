//! Programmes de test de la VM écrits en Smalltalk système (épique #299, étape 10i-3a) :
//! `tests/vm/NOM.st`, compilés dans `tests/vm/NOM.sysobj` (`tests/vm/regen.sh`), liés par
//! `vm::lang::link::program` avec leur fonction d'entrée `main!`.
#![allow(dead_code)]

use std::fs;
use std::path::{Path, PathBuf};

use vm::lang::{CompileOptions, Compiled};

pub fn dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/vm")
}

/// Programmes qui ne se lancent pas seuls : ils lisent des éléments de démarrage faits par leur test,
/// ou écrivent l'heure réelle.
pub const NOT_ALONE: [&str; 5] = ["exec_scaled", "exec_sleeper", "exec_summer", "jit_append", "jit_redefine"];

/// Préfixes des programmes des VM enfants (`kids_`, `pool_`, `prio_` : bibliothèque
/// `tests/vm/lib/kids.st`) : menés par leurs tests (placements, temps réel), pas lancés seuls.
pub const CHILDREN: [&str; 3] = ["kids_", "pool_", "prio_"];

/// Programmes qui se lancent seuls, dans l'ordre.
pub fn alone() -> Vec<String> {
    names()
        .into_iter()
        .filter(|n| !NOT_ALONE.contains(&n.as_str()) && !CHILDREN.iter().any(|p| n.starts_with(p)))
        .collect()
}

/// Éléments de démarrage d'un programme des VM enfants : options d'un fork par site (0 à 7 ;
/// `green` pour un site sans valeur avant le dernier donné), puis les paramètres entiers (8 à 11).
pub fn kids_items(sites: &[&str], params: &[i64]) -> Vec<Vec<u8>> {
    let mut v: Vec<Vec<u8>> = sites.iter().map(|s| s.as_bytes().to_vec()).collect();
    if !params.is_empty() {
        v.resize(8, b"green".to_vec());
        v.extend(params.iter().map(|p| p.to_string().into_bytes()));
    }
    v
}

/// Noms des programmes, dans l'ordre.
pub fn names() -> Vec<String> {
    let mut v: Vec<String> = fs::read_dir(dir())
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == "sysobj"))
        .map(|p| p.file_stem().unwrap().to_string_lossy().into_owned())
        .collect();
    v.sort();
    v
}

/// Le programme `name` lié (tas de `CompileOptions::default`).
pub fn program(name: &str) -> Compiled {
    program_with(name, &CompileOptions::default())
}

pub fn program_with(name: &str, opts: &CompileOptions) -> Compiled {
    let text = fs::read_to_string(dir().join(format!("{name}.sysobj"))).unwrap_or_else(|e| panic!("{name}.sysobj : {e}"));
    vm::lang::link::program(&text, opts).unwrap_or_else(|e| panic!("{name} : {e}"))
}

/// Sorties d'une VM en texte : un entier par ligne, les caractères tels quels.
pub fn text(log: &[vm::vm::Out]) -> String {
    let mut b = Vec::new();
    for o in log {
        match o {
            vm::vm::Out::Int(v) => b.extend_from_slice(format!("{v}\n").as_bytes()),
            vm::vm::Out::Char(c) => b.push(*c),
        }
    }
    String::from_utf8_lossy(&b).into_owned()
}
