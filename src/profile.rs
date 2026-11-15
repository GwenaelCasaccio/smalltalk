//! Profileur : exécute la VM pas à pas et attribue chaque instruction à la fonction (symbole) qui
//! la contient. Le comptage commence au premier appel de la fonction `start` si elle est donnée
//! et existe (la CLI `st` appelle `profile-start!` après le chargement du noyau), sinon dès le
//! début.

use std::fmt;

use crate::{Instr, Status, Vm, VmError};

/// Résultat d'un profil.
#[derive(Debug, Default, Clone)]
pub struct Profile {
    /// Instructions comptées.
    pub total: u64,
    /// Par fonction : (nom, instructions propres, appels reçus), triées par instructions.
    pub functions: Vec<(String, u64, u64)>,
    /// Par mnémonique : (nom, nombre), triées.
    pub instructions: Vec<(String, u64)>,
}

fn mnemonic(i: &Instr) -> String {
    i.to_string().split_whitespace().next().unwrap_or("?").to_string()
}

/// Exécute `vm` jusqu'à l'arrêt (ou l'erreur) en profilant ; `symbols` = (nom, adresse d'entrée).
pub fn run_profiled(vm: &mut Vm, symbols: &[(String, u64)], start: Option<&str>) -> (Result<(), VmError>, Profile) {
    let mut syms: Vec<(String, u64)> = symbols.to_vec();
    syms.sort_by_key(|s| s.1);
    let n = vm.code().len();
    // fonction et mnémonique de chaque adresse, calculées une fois
    let mut owner = vec![0usize; n];
    let mut j = 0;
    for (addr, o) in owner.iter_mut().enumerate() {
        while j + 1 < syms.len() && syms[j + 1].1 <= addr as u64 {
            j += 1;
        }
        *o = j;
    }
    let mut names: Vec<String> = Vec::new();
    let kind: Vec<usize> = vm
        .code()
        .iter()
        .map(|i| {
            let m = mnemonic(i);
            names.iter().position(|x| *x == m).unwrap_or_else(|| {
                names.push(m);
                names.len() - 1
            })
        })
        .collect();
    let start_addr = start.and_then(|s| syms.iter().find(|x| x.0 == s)).map(|x| x.1);
    let mut counting = start_addr.is_none();
    let mut own = vec![0u64; syms.len().max(1)];
    let mut calls = vec![0u64; syms.len().max(1)];
    let mut kinds = vec![0u64; names.len()];
    let mut total = 0u64;
    let mut added = 0u64;
    let result = loop {
        let ip = vm.ip();
        if !counting && Some(ip) == start_addr {
            counting = true;
        }
        if counting && (ip as usize) < n {
            let f = owner[ip as usize];
            own[f] += 1;
            kinds[kind[ip as usize]] += 1;
            total += 1;
            if let Instr::Call { addr, .. } = vm.code()[ip as usize]
                && (addr as usize) < n
            {
                calls[owner[addr as usize]] += 1;
            }
        } else if counting && let Some(&i) = vm.code().get(ip as usize) {
            // code ajouté à l'exécution (unités compilées, méthodes Smalltalk traduites)
            added += 1;
            total += 1;
            let m = mnemonic(&i);
            match names.iter().position(|x| *x == m) {
                Some(k) => kinds[k] += 1,
                None => {
                    names.push(m);
                    kinds.push(1);
                }
            }
        }
        match vm.step() {
            Ok(Status::Halted) => break Ok(()),
            Ok(Status::Running) => {}
            Err(e) => break Err(e),
        }
    };
    let mut functions: Vec<(String, u64, u64)> = syms
        .iter()
        .enumerate()
        .filter(|(i, _)| own[*i] > 0 || calls[*i] > 0)
        .map(|(i, s)| (s.0.clone(), own[i], calls[i]))
        .collect();
    if added > 0 {
        functions.push(("(code ajouté)".to_string(), added, 0));
    }
    functions.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    let mut instructions: Vec<(String, u64)> = names.into_iter().zip(kinds).filter(|x| x.1 > 0).collect();
    instructions.sort_by(|a, b| b.1.cmp(&a.1).then(a.0.cmp(&b.0)));
    (
        result,
        Profile {
            total,
            functions,
            instructions,
        },
    )
}

impl fmt::Display for Profile {
    /// Rapport : total, 30 premières fonctions, 12 premières instructions.
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let pct = |k: u64| {
            if self.total == 0 {
                0.0
            } else {
                100.0 * k as f64 / self.total as f64
            }
        };
        writeln!(f, "profil : {} instructions", self.total)?;
        writeln!(f, "  %       instructions      appels  fonction")?;
        for (name, own, calls) in self.functions.iter().take(30) {
            writeln!(f, "{:>5.1}  {:>16}  {:>10}  {name}", pct(*own), own, calls)?;
        }
        writeln!(f, "  %       instructions  mnémonique")?;
        for (name, k) in self.instructions.iter().take(12) {
            writeln!(f, "{:>5.1}  {:>16}  {name}", pct(*k), k)?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lang::{CompileOptions, compile_many};

    #[test]
    fn counts_own_instructions_and_calls_from_the_start_marker() {
        let src = "(define (f x) (+ x 1))
                   (define (profile-start!) 0)
                   (f 1)
                   (profile-start!)
                   (f 2) (f 3)";
        let c = compile_many(
            &[src],
            &CompileOptions {
                heap_cells: 64,
                prelude: false,
                spare_globals: 0,
            },
        )
        .unwrap();
        let mut vm = c.vm(256).unwrap();
        let (r, p) = run_profiled(&mut vm, &c.symbols, Some("profile-start!"));
        r.unwrap();
        let f = p.functions.iter().find(|x| x.0 == "f").unwrap();
        // f : 2 appels comptés (le premier précède le repère)
        assert_eq!(f.2, 2);
        assert!(f.1 > 0 && f.1 % 2 == 0, "{p}");
        assert_eq!(p.functions.iter().map(|x| x.1).sum::<u64>(), p.total);
        assert_eq!(p.instructions.iter().map(|x| x.1).sum::<u64>(), p.total);
        assert!(p.instructions.iter().any(|x| x.0 == "call"), "{p}");
        assert!(p.to_string().starts_with("profil : "));
        // sans repère : tout est compté
        let mut vm = c.vm(256).unwrap();
        let (_, all) = run_profiled(&mut vm, &c.symbols, None);
        assert!(all.total > p.total);
        assert_eq!(all.functions.iter().find(|x| x.0 == "f").unwrap().2, 3);
    }
}
