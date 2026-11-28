//! Vrais signaux POSIX : un seul test (les signaux sont globaux au processus et une seule VM
//! peut les recevoir), dans son propre binaire de test.
#![cfg(feature = "native")]

use vm::Instr::*;
use vm::signal::{SIGUSR1, SIGUSR2};
use vm::term::KEY_SIGNAL;
use vm::vm::NO_HANDLER;
use vm::{Instr, Vm};

fn handler_of(sig: libc::c_int) -> libc::sighandler_t {
    // SAFETY: lecture de l'action courante dans une structure locale.
    unsafe {
        let mut old: libc::sigaction = std::mem::zeroed();
        libc::sigaction(sig, std::ptr::null(), &mut old);
        old.sa_sigaction
    }
}

fn steps(v: &mut Vm, n: usize) {
    for _ in 0..n {
        v.step().unwrap();
    }
}

#[test]
fn posix_signals_become_interrupts() {
    // 0-2 handler USR1 | 3 sti | 4 jump 4 | 5 handler : push 99, print, halt
    let code: Vec<Instr> = vec![Push(SIGUSR1), Push(5), SetHandler, Sti, Jump(4), Push(99), Print, Halt];
    let mut v = Vm::with_memory(code, 64).unwrap();
    assert!(v.attach_signals());
    assert!(!Vm::with_memory(vec![Halt], 8).unwrap().attach_signals(), "une seule VM attachée");

    // le handler POSIX n'est installé qu'au `SetHandler`
    assert_eq!(handler_of(libc::SIGUSR1), libc::SIG_DFL);
    steps(&mut v, 3);
    assert_ne!(handler_of(libc::SIGUSR1), libc::SIG_DFL);

    // boucle infinie interrompue par un vrai signal
    steps(&mut v, 100);
    // SAFETY: le signal est intercepté par la VM.
    unsafe { libc::raise(libc::SIGUSR1) };
    v.run().unwrap();
    assert_eq!(v.output(), &[99]);

    // détruire la VM rétablit l'action d'origine et libère les signaux
    drop(v);
    assert_eq!(handler_of(libc::SIGUSR1), libc::SIG_DFL);

    // readkey est réveillé par un signal ; retirer le handler rétablit l'action d'origine
    // 0-2 handler USR2 | 3 readkey | 4 push USR2 | 5 push -1 | 6 set_handler | 7 halt | 8 handler
    let code = vec![
        Push(SIGUSR2),
        Push(8),
        SetHandler,
        ReadKey,
        Push(SIGUSR2),
        Push(NO_HANDLER),
        SetHandler,
        Halt,
        LoadLocal(-1),
        Print,
        Ret(0),
    ];
    let mut v = Vm::with_memory(code, 64).unwrap();
    assert!(v.attach_signals());
    steps(&mut v, 3);
    // SAFETY: le signal est intercepté par la VM.
    unsafe { libc::raise(libc::SIGUSR2) };
    v.run().unwrap();
    assert_eq!(v.stack(), vec![KEY_SIGNAL]);
    assert_eq!(v.pending_interrupts(), 1 << SIGUSR2, "IF jamais ouvert : toujours en attente");
    assert_eq!(handler_of(libc::SIGUSR2), libc::SIG_DFL);
}
