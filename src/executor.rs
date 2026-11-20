//! Exécuteur de VM (plan des conteneurs en VM) : plusieurs VM complètes sur un même fil
//! système, par tranches d'instructions (placement « green »). Une VM ne bloque jamais le fil :
//! elle rend la main en fin de tranche (`Status::Yielded`) ou quand elle attend
//! (`Status::Parked` : échéance, entrée, événement) ; quand toutes attendent, l'exécuteur attend
//! pour elles (au plus jusqu'au premier réveil prévu) puis les relance.
//!
//! Déterministe tant que les VM ne dépendent pas du temps réel : les tranches sont comptées en
//! instructions et ne changent rien à l'exécution de chaque VM (mêmes effets, même compte
//! d'instructions qu'avec `Vm::run`).

use crate::error::VmError;
use crate::vm::{Status, Vm};
use std::time::Duration;

/// Tranche par défaut (instructions de la VM ; ≈ 1 ms interprété, bien moins sous le JIT).
pub const DEFAULT_SLICE: u64 = 100_000;

/// Exécute toutes les VM jusqu'à leur fin (`Halt` ou erreur), par tranches de `slice`
/// instructions, sur le fil appelant ; rend le résultat de chacune, dans l'ordre. Une VM seule
/// tourne par `Vm::run` (exactement comme sans exécuteur) ; quand il n'en reste qu'une, elle
/// finit de même.
pub fn run_green(vms: &mut [&mut Vm], slice: u64) -> Vec<Result<(), VmError>> {
    let mut done: Vec<Option<Result<(), VmError>>> = vms.iter().map(|_| None).collect();
    loop {
        let live: Vec<usize> = (0..vms.len()).filter(|&i| done[i].is_none()).collect();
        match live.len() {
            0 => break,
            1 => {
                let i = live[0];
                done[i] = Some(vms[i].run());
                break;
            }
            _ => {}
        }
        let mut progressed = false;
        for &i in &live {
            match vms[i].run_slice(slice) {
                Ok(Status::Halted) => {
                    done[i] = Some(Ok(()));
                    progressed = true;
                }
                Err(e) => {
                    done[i] = Some(Err(e));
                    progressed = true;
                }
                Ok(Status::Parked) => {}
                Ok(_) => progressed = true,
            }
        }
        if !progressed {
            wait_all(vms, &live);
        }
    }
    done.into_iter().map(|r| r.unwrap_or(Ok(()))).collect()
}

/// Toutes les VM vivantes sont garées : attente jusqu'au premier réveil prévu, sur le terminal
/// de celle qui l'attend s'il y en a une, sinon sur le tube de réveil (signaux, jobs).
fn wait_all(vms: &mut [&mut Vm], live: &[usize]) {
    let timeout: Option<Duration> = live.iter().filter_map(|&i| vms[i].park_timeout()).min();
    let waiter = live.iter().copied().find(|&i| vms[i].parked_on_input()).unwrap_or(live[0]);
    vms[waiter].wait_parked(timeout);
}
