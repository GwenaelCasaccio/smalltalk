//! Métadonnées de débogage LDBG1 (`DebugInfo::decode`) : des octets acceptés se réécrivent en un
//! texte qui se relit à l'identique ; les recherches (fonction, ligne, description, source) ne
//! paniquent pas.
#![no_main]
use libfuzzer_sys::fuzz_target;
use vm::lang::debug::DebugInfo;

fuzz_target!(|data: &[u8]| {
    let Ok(info) = DebugInfo::decode(data) else { return };
    let e = info.encode();
    let again = DebugInfo::decode(&e).expect("réécriture refusée");
    assert_eq!(again.encode(), e);
    for ip in [0u64, 1, 7, 100, 1000, u64::MAX] {
        let _ = info.function_at(ip);
        if let Some(l) = info.loc_at(ip) {
            let _ = info.describe(l);
        }
    }
    for f in 0..info.functions.len().min(8) {
        let _ = info.source_of(f);
    }
});
