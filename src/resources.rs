//! Ressources embarquées à la compilation (`build.rs`) : polices de `st/fonts/` et leurs licences.
//! Lues depuis la VM par l'op `Sys` `fs::RESOURCE` (même contenu en natif, dans la page web et dans
//! les harnais de test).

use crate::sys::prelude::*;

include!(concat!(env!("OUT_DIR"), "/resources.rs"));

/// Octets de la ressource `name` (`fonts/x.ttf`).
pub fn get(name: &str) -> Option<&'static [u8]> {
    RESOURCES.iter().find(|(n, _)| *n == name).map(|(_, b)| *b)
}

/// Noms des ressources, chacun suivi de `\n`.
pub fn names() -> String {
    RESOURCES.iter().map(|(n, _)| format!("{n}\n")).collect()
}

#[cfg(test)]
mod tests {
    #[test]
    fn fonts_are_embedded() {
        assert!(super::names().contains("fonts/texgyreheros-regular.otf\n"));
        assert_eq!(&super::get("fonts/IBMPlexMono-Regular.ttf").unwrap()[..4], &[0, 1, 0, 0]);
        assert_eq!(&super::get("fonts/texgyreheros-regular.otf").unwrap()[..4], b"OTTO");
        assert!(super::get("fonts/absente.ttf").is_none());
    }
}
