//! Cliquet du plan « sans globales, primitives explicites » (docs/journal/explicite.md) : les
//! contrôles d'autorité ambiants du runtime (« qui suis-je » : processus d'un vat, table des
//! primitives refusées, remontée des cadres de `grant:`, liste d'un conteneur scellé) et les
//! primitives désignées par leur numéro dans le noyau ne peuvent que se raréfier. Quand une étape en
//! retire, resserrer la borne ici ; ne jamais l'élargir sans une raison écrite dans le journal.

use std::fs;
use std::path::{Path, PathBuf};

fn root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
}

fn files(dir: &Path, ext: &str) -> Vec<PathBuf> {
    let mut v: Vec<_> = fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .filter(|p| p.extension().is_some_and(|e| e == ext))
        .collect();
    v.sort();
    v
}

fn count(dir: &str, ext: &str, needle: &str) -> usize {
    files(&root().join(dir), ext)
        .iter()
        .map(|p| fs::read_to_string(p).unwrap().matches(needle).count())
        .sum()
}

/// `<primitive: 123>` (un numéro, pas un nom)
fn numbered_primitives(dir: &str) -> usize {
    files(&root().join(dir), "st")
        .iter()
        .map(|p| {
            let text = fs::read_to_string(p).unwrap();
            text.match_indices("<primitive: ")
                .filter(|(i, m)| text[i + m.len()..].starts_with(|c: char| c.is_ascii_digit()))
                .count()
        })
        .sum()
}

fn check(what: &str, got: usize, ceiling: usize) {
    assert!(
        got <= ceiling,
        "{what} : {got} > {ceiling} (le cliquet ne peut que baisser ; voir docs/journal/explicite.md)"
    );
    if got < ceiling {
        eprintln!("{what} : {got} < {ceiling} : resserrer la borne dans tests/explicit_ratchet.rs");
    }
}

#[test]
fn ambient_authority_checks_only_decrease() {
    check("st-in-vat", count("st", "lisp", "st-in-vat"), 10);
    check("vat-denied?", count("st", "lisp", "vat-denied?"), 3);
    check("cap-granted?", count("st", "lisp", "cap-granted?"), 6);
    check("vmw-sealed-denied?", count("st", "lisp", "vmw-sealed-denied?"), 3);
}

#[test]
fn numbered_primitives_only_decrease() {
    check("<primitive: N> du noyau", numbered_primitives("st/kernel"), 310);
}
