//! Signaux POSIX → interruptions de la VM.
//!
//! Numérotation portable : le vecteur d'un signal est son numéro **Linux** (`HUP` 1, `INT` 2,
//! `USR1` 10, `CHLD` 17, `WINCH` 28…), quelle que soit la plateforme ; `os_signal` fait la
//! correspondance. Les signaux synchrones (`SEGV`, `BUS`, `FPE`, `ILL`, `TRAP`, `ABRT`, `SYS`) et
//! ceux qu'on ne peut pas intercepter (`KILL`, `STOP`) n'ont pas de correspondance : leur vecteur
//! n'est utilisable qu'en interruption logicielle (`Raise`).
//!
//! Le handler POSIX ne fait que des opérations autorisées dans un handler de signal : il pose
//! le bit du vecteur dans `PENDING` puis écrit un octet dans un tube non bloquant (self-pipe), qui
//! réveille l'attente des touches (`StdIo`). Une seule VM à la fois reçoit les signaux
//! (`Vm::attach_signals`) ; les autres (tests en parallèle) n'utilisent que `Vm::raise`.

pub const SIGHUP: u64 = 1;
pub const SIGINT: u64 = 2;
pub const SIGQUIT: u64 = 3;
pub const SIGUSR1: u64 = 10;
pub const SIGUSR2: u64 = 12;
pub const SIGPIPE: u64 = 13;
pub const SIGALRM: u64 = 14;
pub const SIGTERM: u64 = 15;
pub const SIGCHLD: u64 = 17;
pub const SIGCONT: u64 = 18;
pub const SIGTSTP: u64 = 20;
pub const SIGTTIN: u64 = 21;
pub const SIGTTOU: u64 = 22;
pub const SIGURG: u64 = 23;
pub const SIGXCPU: u64 = 24;
pub const SIGXFSZ: u64 = 25;
pub const SIGVTALRM: u64 = 26;
pub const SIGPROF: u64 = 27;
pub const SIGWINCH: u64 = 28;
pub const SIGIO: u64 = 29;

#[cfg(feature = "native")]
#[path = "signal_posix.rs"]
mod imp;
#[cfg(not(feature = "native"))]
#[path = "signal_none.rs"]
mod imp;
pub use imp::*;

#[cfg(all(test, feature = "native"))]
mod tests {
    use super::*;

    #[test]
    fn vectors_round_trip_and_unsafe_signals_are_unmapped() {
        for v in 0..crate::vm::VECTORS {
            if let Some(sig) = os_signal(v) {
                assert_eq!(vector_of(sig), Some(v));
            }
        }
        // KILL, STOP, SEGV, BUS, FPE, ILL, ABRT, TRAP, SYS
        for v in [0, 4, 5, 6, 7, 8, 9, 11, 19, 31] {
            assert_eq!(os_signal(v), None, "vecteur {v}");
        }
        assert_eq!(os_signal(SIGINT), Some(libc::SIGINT));
        assert_eq!(os_signal(SIGWINCH), Some(libc::SIGWINCH));
    }
}
