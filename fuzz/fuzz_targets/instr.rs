//! `Instr::decode` : une instruction décodée se réencode à l'identique (opcode connu, opérandes
//! inutilisés à 0 ; `encode` ∘ `decode` = identité sur ce qui est accepté).
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::instr::Instr;

fuzz_target!(|data: &[u8]| {
    for c in data.chunks_exact(24) {
        let w = |k: usize| u64::from_le_bytes(c[8 * k..8 * k + 8].try_into().unwrap());
        let words = [w(0), w(1), w(2)];
        if let Some(i) = Instr::decode(words) {
            assert_eq!(i.encode(), words, "{i:?}");
            assert_eq!(Instr::decode(i.encode()), Some(i));
        }
    }
});
