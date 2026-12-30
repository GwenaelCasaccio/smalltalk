//! The native code cache in memory (#585: `native_memory_open`, `native_memory_take`, what the
//! bare-metal kernel uses), with the code of the bare-metal system made on this host
//! (`set_bare_metal_target`). The interpreter is the oracle: programs served from the cache, from a
//! damaged cache, or after a refused one give the same outputs, errors, instruction counts, `sp`
//! and `ip` as without the JIT. One test only: the target and the cache are the process's.
#![cfg(all(feature = "native", target_arch = "x86_64"))]

mod vmprog;

use vm::lang::Compiled;
use vm::vm::jit;

#[derive(Debug, PartialEq)]
struct Run {
    log: Vec<vm::vm::Out>,
    result: Result<(), String>,
    instructions: u64,
    sp: u64,
    ip: u64,
}

fn run(c: &Compiled, jit_on: bool) -> (Run, Option<jit::JitStats>) {
    let mut m = c.vm(1 << 16).unwrap();
    // compiled in this thread at the first entry: deterministic coverage
    assert!(m.set_jit_options(jit_on, 1, false) || !jit_on, "JIT unavailable");
    let result = m.run().map_err(|e| format!("{e:?} at {}", m.ip()));
    let stats = m.jit_stats();
    (
        Run {
            log: m.log().to_vec(),
            result,
            instructions: m.instructions(),
            sp: m.sp(),
            ip: m.ip(),
        },
        stats,
    )
}

/// Runs every program with the JIT against the interpreter: regions in all, regions taken from
/// the cache.
fn check_all(progs: &[(String, Compiled, Run)], what: &str) -> (u64, u64) {
    let (mut regions, mut disk) = (0, 0);
    for (name, c, interp) in progs {
        let (native, stats) = run(c, true);
        assert_eq!(*interp, native, "{name} ({what})");
        let s = stats.unwrap();
        regions += s.regions;
        disk += s.disk;
    }
    (regions, disk)
}

#[test]
fn code_served_from_a_cache_in_memory_runs_like_the_interpreter() {
    assert!(jit::set_bare_metal_target(), "bare-metal target refused");
    assert!(jit::bare_metal());
    // SAFETY: the only test of this binary, before any thread of its own: the process cache of
    // compiled regions is bypassed, so every region comes from the cache in memory or Cranelift
    unsafe { std::env::set_var("VM_JIT_NOCACHE", "1") };
    let progs: Vec<(String, Compiled, Run)> = vmprog::alone()
        .into_iter()
        .map(|n| {
            let c = vmprog::program(&n);
            let (interp, _) = run(&c, false);
            (n, c, interp)
        })
        .collect();
    let salt = b"jitcache test";

    // 1. empty cache, collecting: every region compiled, then taken back
    let notes = jit::native_memory_open(salt, None, None, true);
    assert!(notes.is_empty(), "{notes:?}");
    // (a region compiled for one program serves the next ones that have it)
    let (regions, disk) = check_all(&progs, "compiled");
    assert!(regions > 50 && disk * 10 < regions, "{regions} {disk}");
    let (bytes, note) = jit::native_memory_take(64 << 20).expect("regions to keep");
    assert!(note.contains("regions"), "{note}");

    // 2. the same bytes as the shipped, read-only cache: regions served without compiling
    let notes = jit::native_memory_open(salt, Some(bytes.clone()), None, false);
    assert!(notes[0].starts_with("shipped native code:"), "{notes:?}");
    // each served region also compiled again and compared: the cache holds this compiler's code
    jit::set_cache_check(true);
    let (regions2, disk2) = check_all(&progs, "shipped");
    jit::set_cache_check(false);
    let (compared, different) = jit::cache_check_stats();
    assert!(compared == disk2 && different == 0, "{compared} compared, {different} different");
    assert_eq!(regions2, regions);
    assert!(disk2 * 10 >= regions2 * 9, "{disk2} of {regions2} from the cache");
    // nothing collected: nothing to take
    assert!(jit::native_memory_take(64 << 20).is_none());

    // 3. as the own cache, collecting: nothing new compiled, nothing to write
    jit::native_memory_open(salt, None, Some(bytes.clone()), true);
    let (_, disk3) = check_all(&progs, "own");
    assert_eq!(disk3, disk2);
    assert!(jit::native_memory_take(64 << 20).is_none(), "nothing new");

    // 4. the code of the last region damaged (its checksum no longer matches): refused when it
    //    would serve, compiled instead
    let mut damaged = bytes.clone();
    *damaged.last_mut().unwrap() ^= 0xff;
    let notes = jit::native_memory_open(salt, Some(damaged), None, false);
    assert!(notes[0].starts_with("shipped native code:"), "{notes:?}");
    let (_, disk4) = check_all(&progs, "damaged region");
    assert!(disk4 < disk2, "{disk4} {disk2}");

    // 5. refused whole: another program (or processor, level, target), a damaged index, not a cache
    for (what, b, why) in [
        ("other salt", None, "made for another program or processor"),
        ("index", Some(60), "invalid"),
        ("magic", Some(0), "not a cache"),
    ] {
        let mut b2 = bytes.clone();
        let s: &[u8] = match b {
            None => b"another program",
            Some(at) => {
                b2[at] ^= 1;
                salt
            }
        };
        let notes = jit::native_memory_open(s, Some(b2), None, false);
        assert_eq!(notes, vec![format!("shipped native code ignored: {why}")], "{what}");
        let (_, d) = check_all(&progs[..3], what);
        assert_eq!(d, 0, "{what}");
    }

    // 6. untrusted bytes: cut anywhere or with a byte changed, never a panic
    for at in (0..bytes.len()).step_by(bytes.len() / 97 + 1) {
        jit::native_memory_open(salt, Some(bytes[..at].to_vec()), None, false);
        let mut b = bytes.clone();
        b[at] = b[at].wrapping_add(0x5a);
        jit::native_memory_open(salt, None, Some(b), true);
    }
    check_all(&progs[..3], "after mutations");
}
