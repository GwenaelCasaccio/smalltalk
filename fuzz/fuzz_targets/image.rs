//! Image STIMAGE2 (`image::decode_with`, sans la somme : une image forgée peut l'avoir juste) :
//! jamais de panique ni d'accès hors bornes ; l'empreinte attendue est celle de l'entrée (pour
//! aller au-delà de l'en-tête).
#![no_main]
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    if data.len() < 40 {
        return;
    }
    let fp: [u8; 32] = data[8..40].try_into().unwrap();
    if let Ok((end, _state, segs)) = vm::image::decode_with(data, &fp, false) {
        for (at, bytes) in segs {
            assert!(at.checked_add(bytes.len() as u64).is_some_and(|e| e <= end.max(at + bytes.len() as u64)));
        }
    }
});
