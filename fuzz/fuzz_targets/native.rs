//! Fichier du code machine des régions (`<empreinte>.native`, épique #137, #134, #132) : il est exécuté
//! tel quel, son décodeur ne doit jamais paniquer ni allouer au-delà de l'entrée ; ce qui se décode et
//! se vérifie se réécrit aux mêmes octets (le format n'a qu'une écriture). La somme de l'en-tête est
//! recalculée (si le nombre d'entrées lu tient dans l'entrée) pour atteindre le décodeur.
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    let mut d = vec![0u8; 32];
    d.extend_from_slice(data);
    if d.len() >= 47 {
        let n = u64::from_le_bytes(d[39..47].try_into().unwrap()) as usize;
        let end = 47usize.saturating_add(n.saturating_mul(80));
        if end <= d.len() {
            let sum = vm::image::fingerprint(&[&d[32..end]]);
            d[..32].copy_from_slice(&sum);
        }
    }
    if let Some((_, back)) = vm::vm::nativefile::native_file_roundtrip(&d) {
        assert_eq!(back, d);
    }
    assert!(vm::vm::nativefile::native_file_roundtrip(data).is_none_or(|(_, b)| b == data));
});
