//! JIT des instructions de la VM (src/vm/jit.rs) : l'interpréteur est l'oracle. Chaque programme
//! tourne deux fois (interpréteur, puis JIT à seuil 1 : presque tout est compilé) ; sorties, erreur,
//! compte d'instructions, `sp`, `ip` et pile d'appels doivent être identiques. Programmes : ceux de
//! la VM en Smalltalk système (`tests/vm`, étape 10i-3a de l'épique #299).
#![cfg(feature = "native")]

mod vmprog;

use vm::instr::Instr;
use vm::lang::Compiled;

/// Résultat observable d'une exécution.
#[derive(Debug, PartialEq)]
struct Run {
    log: Vec<vm::vm::Out>,
    result: Result<(), String>,
    instructions: u64,
    sp: u64,
    ip: u64,
}

fn run(c: &Compiled, jit: Option<u32>) -> (Run, Option<vm::vm::jit::JitStats>) {
    run_items(c, jit, 2000, Vec::new())
}

/// `limit` : taille des régions (petite : beaucoup de sorties de région, juste après une
/// instruction faite par l'interpréteur, un appel, un saut…) ; `items` : éléments de démarrage.
fn run_items(c: &Compiled, jit: Option<u32>, limit: usize, items: Vec<Vec<u8>>) -> (Run, Option<vm::vm::jit::JitStats>) {
    let mut m = c.vm(1 << 16).unwrap();
    m.set_boot_items(items);
    match jit {
        // compilation dans ce fil : le code natif sert dès le seuil (couverture déterministe)
        Some(t) => {
            assert!(m.set_jit_options(true, t, false), "JIT indisponible");
            m.set_jit_region_limit(limit);
        }
        None => {
            m.set_jit_options(false, 1, false);
        }
    }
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

/// Programmes lancés seuls (sans éléments de démarrage).
fn programs() -> Vec<(String, Compiled)> {
    vmprog::alone()
        .into_iter()
        .map(|n| {
            let c = vmprog::program(&n);
            (n, c)
        })
        .collect()
}

#[test]
fn the_jit_runs_every_vm_program_exactly_like_the_interpreter() {
    let mut compiled = 0;
    let mut checked = 0;
    for (name, c) in programs() {
        let (interp, _) = run(&c, None);
        for t in [1, 3] {
            let (native, stats) = run(&c, Some(t));
            assert_eq!(interp, native, "{name} (seuil {t})");
            compiled += stats.unwrap().regions;
        }
        // petites régions : sorties partout (après une instruction faite par l'interpréteur,
        // un appel natif, un saut hors de la région)
        for limit in [1, 2, 5, 13] {
            let (native, _) = run_items(&c, Some(1), limit, Vec::new());
            assert_eq!(interp, native, "{name} (régions de {limit})");
        }
        checked += 1;
    }
    assert!(checked >= 20, "{checked} programmes");
    assert!(compiled > 50, "{compiled} régions compilées");
}

/// Erreurs (dépassement, division par zéro, décalage, trap) et comptes exacts au milieu du code
/// natif, récursion profonde, plus de 16 locaux, mémoire en largeurs mêlées.
#[test]
fn the_jit_keeps_errors_and_instruction_counts_exact() {
    for name in [
        "jit_overflow",
        "jit_div0",
        "jit_deep",
        "jit_shift",
        "jit_trap",
        "jit_locals",
        "arith",
    ] {
        let c = vmprog::program(name);
        let (interp, _) = run(&c, None);
        let (native, stats) = run(&c, Some(1));
        assert_eq!(interp, native, "{name}");
        assert!(stats.unwrap().regions > 0, "{name}: rien de compilé");
    }
}

#[test]
fn the_jit_preserves_state_when_branching_out_of_a_region() {
    use vm::instr::Instr::*;

    let cases = [
        ("saut", vec![Push(42), Jump(3), Halt, Print, Halt]),
        (
            "branche prise",
            vec![Push(42), Push(1), JmpIfTrue(5), Push(7), Jump(6), Push(9), Print, Print, Halt],
        ),
        (
            "branche non prise",
            vec![Push(42), Push(0), JmpIfTrue(5), Push(7), Jump(6), Push(9), Print, Print, Halt],
        ),
        ("branche en fin de code", vec![Push(42), Push(0), JmpIfTrue(0)]),
        ("aide en fin de code", vec![Push(42), Print]),
        // valeurs empilées gardées en registre (écritures de pile différées, #114) : accès mémoire
        // à une cellule pas encore écrite, locaux qui désignent une cellule empilée dans le bloc,
        // sortie par une garde avec des valeurs en registre
        (
            "lecture d'une cellule en registre",
            vec![Push(7), Fp, Push(8), Mul, Load, Print, Print, Halt],
        ),
        (
            "écriture dans une cellule en registre",
            vec![Push(7), Fp, Push(8), Mul, Push(9), Store, Print, Halt],
        ),
        ("local empilé dans le bloc", vec![Push(5), LoadLocal(0), Add, Print, Halt]),
        ("local écrit dans le bloc", vec![Push(5), Push(6), StoreLocal(0), Print, Halt]),
        (
            "garde avec valeurs en registre",
            vec![Push(1), Push(2), Push(i64::MAX as u64), Push(1), Add, Halt],
        ),
        // copies et remplissages courts : faits sans l'interpréteur (jit_bulk) ; longs (facturés) ou
        // invalides : par l'interpréteur, mêmes erreurs
        (
            "copie courte",
            vec![
                Push(10),
                Push(20),
                Push(30),
                Push(40),
                Push(24),
                Push(40),
                Push(16),
                MemCopy,
                Print,
                Print,
                Print,
                Print,
                Halt,
            ],
        ),
        (
            "copie courte hors de la pile",
            vec![Push(10), Push(8), Push(800), Push(8), MemCopy, Halt],
        ),
        (
            "copie longue",
            [vec![Push(5); 16], vec![Push(24), Push(88), Push(64), MemCopy, Print, Halt]].concat(),
        ),
        (
            "remplissage court",
            vec![
                Push(1),
                Push(2),
                Push(3),
                Push(24),
                Push(2),
                Push(9),
                MemFill,
                Print,
                Print,
                Print,
                Halt,
            ],
        ),
        ("remplissage hors de la pile", vec![Push(24), Push(5), Push(9), MemFill, Halt]),
        // accès fusionnés (#427) : `Push c; Add; Load|Store` sous une seule garde, adresses
        // constantes vérifiées à l'entrée du bloc ; mêmes valeurs et mêmes erreurs
        (
            "lecture fusionnée",
            vec![Push(11), Push(22), Push(0), Push(8), Add, Load, Print, Print, Print, Halt],
        ),
        (
            "lecture fusionnée d'une cellule en registre",
            vec![Push(7), Fp, Push(8), Mul, Push(0), Add, Load, Print, Print, Halt],
        ),
        (
            "lecture fusionnée hors de la pile",
            vec![Push(5), Push(0), Push(400), Add, Load, Halt],
        ),
        (
            "addition fusionnée qui déborde",
            vec![Push(5), Push(i64::MAX as u64), Push(8), Add, Load, Halt],
        ),
        (
            "base négative fusionnée",
            vec![Push(5), Push(6), Push(-8i64 as u64), Push(16), Add, Load, Print, Halt],
        ),
        (
            "écriture fusionnée",
            vec![Push(1), Push(2), Push(0), Push(8), Add, Push(99), Store, Print, Print, Halt],
        ),
        (
            "écriture fusionnée d'un local",
            vec![Push(5), Push(6), Push(0), Push(8), Add, LoadLocal(0), Store, Print, Print, Halt],
        ),
        (
            "écriture fusionnée hors de la pile",
            vec![Push(5), Push(0), Push(400), Add, Push(1), Store, Halt],
        ),
        (
            "adresse constante",
            vec![Push(5), Push(6), Push(7), Push(8), Push(8), Load, Print, Print, Halt],
        ),
        ("adresse constante hors de la pile", vec![Push(5), Push(400), Load, Halt]),
        // valeurs locales reprises en registre (#427) : oubliées après une écriture en mémoire
        (
            "local relu après une écriture par adresse",
            vec![
                Push(5),
                Push(6),
                LoadLocal(0),
                Pop,
                Fp,
                Push(8),
                Mul,
                Push(42),
                Store,
                LoadLocal(0),
                Print,
                Print,
                Halt,
            ],
        ),
        (
            "local relu deux fois",
            vec![
                Push(5),
                Push(6),
                Push(7),
                StoreLocal(0),
                LoadLocal(0),
                LoadLocal(0),
                Add,
                Print,
                Print,
                Halt,
            ],
        ),
        (
            "adresse constante, écriture",
            vec![
                Push(5),
                Push(6),
                Push(7),
                Push(8),
                Push(8),
                Push(77),
                Store,
                Print,
                Print,
                Print,
                Halt,
            ],
        ),
        (
            "remplissage long",
            [vec![Push(5); 9], vec![Push(32), Push(8), Push(9), MemFill, Print, Print, Halt]].concat(),
        ),
        // interrupt poll in line (#761): `pending & handled` read from the VM, the helper only when
        // an interrupt key is armed; handler addresses are written shifted by the leading call
        (
            "poll with nothing pending",
            vec![IrqWanted, Print, Push(1), IrqWanted, Print, Print, Halt],
        ),
        (
            "poll of a pending handled interrupt, then after its delivery",
            vec![
                Push(3),
                Push(13),
                SetHandler,
                Push(3),
                Raise,
                IrqWanted,
                Print,
                Sti,
                Cli,
                IrqWanted,
                Print,
                Halt,
                LoadLocal(-1),
                Print,
                Ret(0),
            ],
        ),
        (
            "poll of a pending interrupt without a handler",
            vec![Push(5), Raise, IrqWanted, Print, Halt],
        ),
        (
            "poll with an interrupt key armed",
            vec![
                Push(3),
                SetIrqKey,
                IrqWanted,
                Print,
                Push(3),
                Push(13),
                SetHandler,
                Push(3),
                Raise,
                IrqWanted,
                Print,
                Halt,
                LoadLocal(-1),
                Print,
                Ret(0),
            ],
        ),
    ];
    for (name, code) in cases {
        // L'appel rend l'entrée chaude avant sa première exécution.
        let code: Vec<_> = std::iter::once(Call { addr: 1, nargs: 0 })
            .chain(code.into_iter().map(|i| match i {
                Jump(t) => Jump(t + 1),
                JmpIfTrue(t) => JmpIfTrue(t + 1),
                i => i,
            }))
            .collect();
        let execute = |jit: bool, limit| {
            let mut m = vm::vm::Vm::with_memory(code.clone(), 64).unwrap();
            if jit {
                assert!(m.set_jit_options(true, 1, false), "JIT indisponible");
                m.set_jit_region_limit(limit);
            }
            let result = m.run().map_err(|e| format!("{e:?} at {}", m.ip()));
            let run = Run {
                log: m.log().to_vec(),
                result,
                instructions: m.instructions(),
                sp: m.sp(),
                ip: m.ip(),
            };
            (run, m.stack(), m.jit_stats())
        };
        let (interp, stack, _) = execute(false, 2000);
        for limit in [1, 2000] {
            let (native, native_stack, stats) = execute(true, limit);
            assert_eq!(interp, native, "{name} (régions de {limit})");
            assert_eq!(stack, native_stack, "{name} (régions de {limit})");
            assert!(stats.unwrap().regions > 0, "{name} : rien de compilé");
        }
    }
}

#[test]
fn the_jit_respects_time_slices_and_interrupts() {
    // tranche de 1000 instructions : le handler compte les ticks ; le compte est le même
    let c = vmprog::program("jit_ticks");
    let (interp, _) = run(&c, None);
    let (native, stats) = run(&c, Some(1));
    assert_eq!(interp, native);
    assert!(stats.unwrap().regions > 0);
}

/// Instructions encodées (24 octets chacune), comme `CODE_APPEND` et `CODE_PATCH` les lisent.
fn encoded(code: &[Instr]) -> Vec<u8> {
    code.iter().flat_map(|i| i.encode()).flat_map(u64::to_le_bytes).collect()
}

#[test]
fn hot_code_redefined_at_run_time_is_recompiled() {
    // `sq:` est chaude (compilée), puis son entrée est redirigée à chaud vers du code ajouté
    // (CODE_APPEND, CODE_PATCH : le code natif est jeté) : mêmes résultats que l'interpréteur
    let c = vmprog::program("jit_redefine");
    let sq = c.symbols.iter().find(|s| s.0 == "VmJitRedefine>>sq:").unwrap().1;
    let end = c.code.len() as u64;
    let plus1 = [Instr::LoadLocal(-1), Instr::Push(1), Instr::Add, Instr::Ret(1)];
    let neg = [Instr::LoadLocal(-1), Instr::Neg, Instr::Ret(1)];
    let items = vec![
        encoded(&plus1),
        encoded(&[Instr::Jump(end)]),
        encoded(&neg),
        encoded(&[Instr::Jump(end + plus1.len() as u64)]),
    ];
    let run = |jit: bool| {
        let mut m = c.vm(1 << 16).unwrap();
        m.set_boot_items(items.clone());
        m.set_jit_options(jit, 1, false);
        let r = m.run().map_err(|e| format!("{e:?}"));
        (m.output().to_vec(), r, m.instructions(), m.jit_stats())
    };
    let (out_i, r_i, n_i, _) = run(false);
    let (out_j, r_j, n_j, stats) = run(true);
    assert_eq!((out_i.clone(), r_i, n_i), (out_j, r_j, n_j));
    assert_eq!(out_i, vec![8995500500, 0, 4501500, 0, -45]);
    let stats = stats.unwrap();
    assert!(sq > 0 && stats.flushes >= 2 && stats.regions > 0, "{stats:?}");
}

#[test]
fn the_jit_is_on_by_default_for_compiled_programs() {
    let m = vmprog::program("heap").vm(1 << 10).unwrap();
    // VM_JIT=0 dans l'environnement le coupe (les tests sans JIT)
    assert_eq!(m.jit_enabled(), std::env::var("VM_JIT").map_or(true, |v| v != "0"));
}

/// Unité ajoutée : `run n` = somme des carrés de 0 à n - 1, par un appel de `sq` ; placée à `origin`.
fn unit_at(origin: u64) -> Vec<u8> {
    use vm::asm::Asm;
    let a = Asm::new()
        // run (n) : locaux s, i
        .label("run")
        .alloc(2)
        .label("loop")
        .load_local(1)
        .load_local(-1)
        .lt()
        .jmp_if_false("end")
        .load_local(0)
        .load_local(1)
        .call("sq", 1)
        .add()
        .store_local(0)
        .load_local(1)
        .push(1)
        .add()
        .store_local(1)
        .jump("loop")
        .label("end")
        .load_local(0)
        .ret(1)
        .label("sq")
        .load_local(-1)
        .load_local(-1)
        .mul()
        .ret(1);
    let (code, _) = a.build_at(origin, &std::collections::HashMap::new()).unwrap();
    encoded(&code)
}

#[test]
fn appended_code_is_shared_between_vms_at_different_addresses() {
    // même unité ajoutée à deux adresses (la seconde VM ajoute d'abord une autre unité) : ses
    // régions sont compilées relogeables, la seconde VM les reprend du cache ; résultats identiques
    // à l'interpréteur (journal, instructions)
    let c = vmprog::program("jit_append");
    let end = c.code.len() as u64;
    let pad = encoded(&[Instr::LoadLocal(-1), Instr::Push(1), Instr::Add, Instr::Ret(1)]);
    let items = |with_pad: bool| {
        if with_pad {
            vec![pad.clone(), unit_at(end + 4)]
        } else {
            vec![Vec::new(), unit_at(end)]
        }
    };
    // une région de l'unité nouvelle pour le cache (le cache est commun au processus de test)
    let (l1, _) = run_items(&c, None, 2000, items(false));
    let (l2, s2) = run_items(&c, Some(1), 2000, items(false));
    assert_eq!(l1, l2);
    assert_eq!(l1.log, vec![vm::vm::Out::Int(2666466670000)]);
    assert!(s2.unwrap().regions > 0);
    let (l3, _) = run_items(&c, None, 2000, items(true));
    let (l4, s4) = run_items(&c, Some(1), 2000, items(true));
    assert_eq!(l3, l4);
    assert_eq!(l3.log, vec![vm::vm::Out::Int(42), vm::vm::Out::Int(2666466670000)]);
    assert!(s4.unwrap().relocated > 0, "aucune région de l'unité reprise du cache");
}

/// Racines des régions : l'entrée du programme et celle de chaque fonction (le JIT en forme
/// d'autres, depuis des sauts arrière et des retours d'appel : mêmes instructions, découpées
/// autrement).
fn region_roots(compiled: &vm::lang::Compiled) -> Vec<u64> {
    let mut r: Vec<u64> = compiled.debug.functions.iter().map(|f| f.entry).collect();
    r.push(0);
    r.sort();
    r.dedup();
    r
}

/// Portabilité (étape 6 du JIT) : chaque région de chaque programme de la VM est traduite et
/// compilée en code machine aarch64 (macOS arm64, Linux aarch64) et x86_64, sans être exécutée :
/// une instruction d'IR qu'un backend ne sait pas abaisser, ou une IR invalide (vérificateur actif),
/// échoue ici, sur n'importe quelle machine. L'exécution sur aarch64 est vérifiée par la CI.
#[test]
fn every_region_compiles_for_aarch64_and_x86_64() {
    let mut total = 0;
    for name in vmprog::names() {
        let compiled = vmprog::program(&name);
        let roots = region_roots(&compiled);
        for isa in ["aarch64", "x86_64"] {
            let n = vm::vm::jit::cross_compile(&compiled.code, &roots, isa).unwrap_or_else(|e| panic!("{name} : {e}"));
            assert!(n > 0, "{name} : aucune région pour {isa}");
            total += n;
        }
    }
    assert!(total > 100, "{total}");
    // une ISA que cette compilation de Cranelift ne contient pas est refusée (pas de faux succès)
    assert!(vm::vm::jit::cross_compile(&[vm::instr::Instr::Halt], &[0], "riscv64").is_err());
}

/// Même chose pour le runtime Smalltalk entier (lié depuis son objet : interpréteur, GC,
/// primitives, JIT des méthodes) depuis l'entrée de chaque fonction : le code que le JIT compile le
/// plus.
#[test]
fn the_smalltalk_runtime_compiles_for_aarch64() {
    let compiled = vm::lang::link::link(
        vm::lang::bootobj::runtime_object(),
        &("(pilote)", "(st-cli-main!)"),
        &vm::lang::CompileOptions::default(),
    )
    .unwrap_or_else(|e| panic!("runtime : {e}"));
    let roots = region_roots(&compiled);
    let n = vm::vm::jit::cross_compile(&compiled.code, &roots, "aarch64").unwrap_or_else(|e| panic!("runtime : {e}"));
    assert!(n > 500, "{n}");
}

#[test]
fn native_code_reads_only_structs_of_fixed_layout() {
    // #761: the native code cache shipped with the bare-metal kernel is made by a host build. An offset
    // of a struct with the Rust layout (`Vm`) differs between the two, and the kernel refuses the
    // whole cache (or reads the wrong field): every struct whose offsets are in `jit.rs` is `repr(C)`.
    let root = concat!(env!("CARGO_MANIFEST_DIR"), "/src/");
    let jit = std::fs::read_to_string(format!("{root}vm/jit.rs")).unwrap();
    let all = std::fs::read_to_string(format!("{root}vm.rs")).unwrap() + &jit;
    let names: std::collections::BTreeSet<&str> = jit.split("offset_of!(").skip(1).map(|s| s.split(',').next().unwrap()).collect();
    assert!(names.contains("JitCtx"), "{names:?}");
    for name in names {
        let end = all
            .find(&format!("struct {name} {{"))
            .unwrap_or_else(|| panic!("{name}: not found"));
        let attributes = all[..end].rsplit("\n\n").next().unwrap();
        assert!(
            attributes.contains("#[repr(C)]"),
            "{name} is not repr(C): its offsets depend on the build"
        );
    }
}

/// Interpreter against native code on raw instructions (regions of 1 and 2,000 instructions, JIT
/// threshold 1): output, result, instruction count, `sp`, `ip` and stack.
fn same_as_interpreter(name: &str, code: &[Instr], memory: usize) {
    let execute = |jit: bool, limit| {
        let mut m = vm::vm::Vm::with_memory(code.to_vec(), memory).unwrap();
        if jit {
            assert!(m.set_jit_options(true, 1, false), "JIT indisponible");
            m.set_jit_region_limit(limit);
        }
        let result = m.run().map_err(|e| format!("{e:?} at {}", m.ip()));
        let run = Run {
            log: m.log().to_vec(),
            result,
            instructions: m.instructions(),
            sp: m.sp(),
            ip: m.ip(),
        };
        (run, m.stack(), m.jit_stats())
    };
    let (interp, stack, _) = execute(false, 2000);
    for limit in [1, 2000] {
        let (native, native_stack, stats) = execute(true, limit);
        assert_eq!(interp, native, "{name} (regions of {limit})");
        assert_eq!(stack, native_stack, "{name} (regions of {limit})");
        assert!(stats.unwrap().regions > 0, "{name}: nothing compiled");
    }
}

#[test]
fn a_loop_checked_once_per_iteration_stops_where_the_interpreter_does() {
    use vm::instr::Instr::*;
    // #759: the entry of a loop's head checks the countdown, depth and room of the whole forward
    // path of an iteration; the blocks after it are entered without checks. A slice that ends at
    // any instruction of the iteration, and a stack that overflows or underflows in a later block,
    // must give the interpreter's output, count, sp and ip.
    let tick = vm::vm::TICK;
    // (a slice shorter than the 4 instructions of the handler would starve the loop forever)
    for q in (6..=45).chain([97, 1000]) {
        // 0-2 TICK handler at 24 | 3-5 slice of q, IF open | 6 counter in cell 0
        // 7-14 i += 1; odd? -> 17 | 15-16 even: push 5, pop | 17-20 i < 300 -> 7 | 21-23 print i
        // 24-27 handler: print the counter (cell 0), return
        let code = vec![
            Push(tick),
            Push(24),
            SetHandler,
            Push(q),
            SetQuantum,
            Sti,
            Push(0),
            LoadLocal(0),
            Push(1),
            Add,
            StoreLocal(0),
            LoadLocal(0),
            Push(2),
            Mod,
            JmpIfTrue(17),
            Push(5),
            Pop,
            LoadLocal(0),
            Push(300),
            Lt,
            JmpIfTrue(7),
            LoadLocal(0),
            Print,
            Halt,
            Push(0),
            Load,
            Print,
            Ret(0),
        ];
        same_as_interpreter(&format!("slice of {q}"), &code, 64);
    }
    // one cell more per iteration, pushed in the head, then two more blocks: overflow
    same_as_interpreter(
        "stack overflow in a loop",
        &[Push(1), Push(0), JmpIfTrue(4), Nop, Dup, Pop, Jump(0)],
        64,
    );
    // the same with the growing push in the last block of the iteration (checked at the head)
    same_as_interpreter(
        "stack overflow in a later block",
        &[Push(1), JmpIfTrue(3), Nop, Push(7), Push(7), Pop, Jump(0)],
        64,
    );
    // one cell less per iteration, popped in a later block: underflow
    let mut pops: Vec<Instr> = vec![Push(9); 20];
    pops.extend([Push(1), JmpIfTrue(23), Nop, Pop, Pop, Push(1), Pop, Jump(20)]);
    same_as_interpreter("stack underflow in a later block", &pops, 64);
}
