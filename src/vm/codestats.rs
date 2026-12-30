//! `VM_CODE_STATS=1` (#393) : compteurs des changements du code de chaque VM, pour voir sans rien
//! changer au rythme du programme (aucune instruction de la VM, aucun temps virtuel) une VM qui
//! remplace son code en boucle : remplacements (`CODE_PATCH`), ajouts (`CODE_APPEND` : traductions
//! du JIT des méthodes), changements du service de compilation (`LISP_COMPILE`), code natif jeté, et
//! régions compilées par le JIT de la VM. Une ligne sur la sortie d'erreur à chaque puissance de deux
//! du nombre de changements (à partir de 16 : sortie bornée même en boucle) et à la destruction de la
//! VM. Chaque VM a un numéro (ordre de création dans le processus) et celui de son parent (0 : racine).

use crate::sys::prelude::*;

use crate::sys::OnceLock;
use core::sync::atomic::{AtomicU64, Ordering};

/// Changement du code noté.
#[derive(Clone, Copy)]
pub(crate) enum CodeEvent {
    /// `CODE_PATCH` : une instruction remplacée (le code natif est jeté).
    Patch,
    /// `CODE_APPEND` : tant d'instructions ajoutées à la fin (le code natif est gardé).
    Append(u64),
    /// `LISP_COMPILE` appliqué : instructions ajoutées, instructions remplacées.
    Change(u64, u64),
    /// Code d'une image ou d'un instantané repris (le code natif est jeté).
    Restore,
}

#[derive(Default)]
pub(crate) struct CodeStats {
    pub(crate) id: u64,
    pub(crate) parent: u64,
    patches: u64,
    appends: u64,
    appended: u64,
    changes: u64,
    flushes: u64,
    next_report: u64,
}

fn enabled() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| crate::sys::env_var("VM_CODE_STATS").is_some_and(|v| v == "1"))
}

static NEXT_ID: AtomicU64 = AtomicU64::new(1);

/// Compteurs d'une VM neuve, seulement sous `VM_CODE_STATS=1`.
pub(crate) fn new() -> Option<Box<CodeStats>> {
    enabled().then(|| {
        Box::new(CodeStats {
            id: NEXT_ID.fetch_add(1, Ordering::Relaxed),
            next_report: 16,
            ..Default::default()
        })
    })
}

impl CodeStats {
    /// Note un changement ; vrai si une ligne est due.
    pub(crate) fn note(&mut self, e: CodeEvent) -> bool {
        match e {
            CodeEvent::Patch => {
                self.patches += 1;
                self.flushes += 1;
            }
            CodeEvent::Append(n) => {
                self.appends += 1;
                self.appended += n;
            }
            CodeEvent::Change(n, p) => {
                self.changes += 1;
                self.appended += n;
                self.patches += p;
                self.flushes += u64::from(p > 0);
            }
            CodeEvent::Restore => self.flushes += 1,
        }
        let total = self.patches + self.appends + self.changes;
        if total >= self.next_report {
            self.next_report = total.saturating_mul(2);
            return true;
        }
        false
    }

    /// Ligne du rapport : `instructions` de la VM, régions installées par le JIT de la VM et leurs
    /// instructions (`jit`), réplique ou non.
    pub(crate) fn line(&self, why: &str, instructions: u64, jit: Option<(u64, u64)>, replica: bool) -> String {
        let jit = jit.map_or(String::from("sans JIT"), |(r, n)| {
            format!("{r} régions installées ({n} instructions)")
        });
        format!(
            "code[vm {}{}, parent {}] {why} après {instructions} instructions : {} remplacements, {} ajouts ({} instructions), {} changements du service, {} fois le code natif jeté ; {jit}",
            self.id,
            if replica { " réplique" } else { "" },
            self.parent,
            self.patches,
            self.appends,
            self.appended,
            self.changes,
            self.flushes,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lines_at_powers_of_two_and_counts() {
        let mut s = CodeStats {
            id: 7,
            parent: 3,
            next_report: 16,
            ..Default::default()
        };
        let due = (1..=100).filter(|_| s.note(CodeEvent::Patch)).count();
        assert_eq!(due, 3); // 16, 32, 64
        assert!(!s.note(CodeEvent::Change(10, 0)));
        s.note(CodeEvent::Append(5));
        s.note(CodeEvent::Restore);
        let l = s.line("à la fin", 42, Some((2, 9)), true);
        assert!(l.contains("vm 7 réplique, parent 3"), "{l}");
        assert!(
            l.contains("100 remplacements, 1 ajouts (15 instructions), 1 changements du service, 101 fois le code natif jeté"),
            "{l}"
        );
        assert!(l.contains("2 régions installées (9 instructions)"), "{l}");
        assert!(s.line("x", 0, None, false).ends_with("sans JIT"));
    }
}
