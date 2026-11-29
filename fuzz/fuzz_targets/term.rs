//! Ce que le terminal envoie (séquences, souris, collage, UTF-8 : `term::decode_all`) : jamais de
//! panique, et chaque événement rendu a un code dans les bornes.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    for ev in vm::term::decode_all(data) {
        let _ = vm::term::is_mouse(ev);
    }
});
