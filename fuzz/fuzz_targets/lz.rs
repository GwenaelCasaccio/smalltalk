//! Instantanés compressés des répliques (`lz::decompress`, plan Croquet, étape 5) : jamais de
//! panique ni de sortie au-delà de la borne ; ce qui se décompresse se recompresse et se relit à
//! l'identique ; toute entrée compressée se relit telle quelle.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    if let Some(out) = vm::lz::decompress(data, 1 << 20) {
        assert!(out.len() <= 1 << 20);
        assert_eq!(
            vm::lz::decompress(&vm::lz::compress(&out), out.len()).as_deref(),
            Some(out.as_slice())
        );
    }
    assert_eq!(vm::lz::decompress(&vm::lz::compress(data), data.len()).as_deref(), Some(data));
});
