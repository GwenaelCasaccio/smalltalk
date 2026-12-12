//! Messages scellés des sessions chiffrées (`aead::open`, plan Croquet, étape 9) : les octets
//! viennent du réflecteur, donc de n'importe qui. Jamais de panique ; un message forgé sans la clé
//! n'est pas accepté ; ce qui est scellé se rouvre à l'identique, et plus du tout après une
//! altération d'un octet.
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::aead::{open, seal};

const KEY: [u8; 32] = [7; 32];

fuzz_target!(|data: &[u8]| {
    let nonce: [u8; 12] = std::array::from_fn(|i| data.get(i).copied().unwrap_or(0));
    let rest = data.get(12..).unwrap_or(&[]);
    // forgé sans la clé : l'étiquette ne correspond pas (2^-128 près)
    assert_eq!(open(&KEY, &nonce, b"", rest), None);
    let sealed = seal(&KEY, &nonce, b"", rest);
    assert_eq!(open(&KEY, &nonce, b"", &sealed).as_deref(), Some(rest));
    let mut bad = sealed.clone();
    let i = data.len() % bad.len();
    bad[i] ^= 1;
    assert_eq!(open(&KEY, &nonce, b"", &bad), None);
});
