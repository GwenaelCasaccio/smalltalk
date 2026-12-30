//! Sans signaux POSIX (cible sans la feature `native` : wasm32). Aucun signal n'est reçu ; les
//! vecteurs restent utilisables en interruptions logicielles (`Raise`, `Vm::raise`).

/// Signal du système correspondant au vecteur : aucun ici.
pub fn os_signal(_vector: u64) -> Option<i32> {
    None
}
pub(crate) fn ensure_pipe() {}
pub(crate) fn wake() {}
pub(crate) fn attach() -> bool {
    false
}
pub(crate) fn detach() {}
/// Descripteur du tube de réveil : aucun.
pub fn wake_fd() -> i32 {
    -1
}
/// Pas de tube : rien ne peut réveiller l'attente ; elle n'attend pas (la VM n'est jamais bloquée
/// sans la feature `native` : `run_slice` gare la VM).
pub(crate) fn wait(_timeout: Option<core::time::Duration>) -> bool {
    false
}
pub(crate) fn drain() {}
pub(crate) fn any() -> bool {
    false
}
pub(crate) fn take() -> u64 {
    0
}
pub(crate) struct Saved;
pub(crate) fn install(_vector: u64) -> Option<Saved> {
    None
}
pub(crate) fn uninstall(_vector: u64, _saved: Saved) {}
