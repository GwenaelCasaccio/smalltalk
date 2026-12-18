//! Fichier du code machine des régions (`<empreinte>.native`, épique #137, #134) : il est exécuté tel
//! quel, son décodeur ne doit jamais paniquer ni allouer au-delà de l'entrée ; ce qui se décode se
//! réécrit aux mêmes octets (le format n'a qu'une écriture). La somme en tête est recalculée pour
//! qu'une entrée quelconque atteigne le décodeur.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    let mut d = vec![0u8; 32];
    d.extend_from_slice(data);
    let sum = vm::image::fingerprint(&[data]);
    d[..32].copy_from_slice(&sum);
    if let Some((_, back)) = vm::vm::nativefile::native_file_roundtrip(&d) {
        assert_eq!(back, d);
    }
    assert!(vm::vm::nativefile::native_file_roundtrip(data).is_none_or(|(_, b)| b == data));
});
