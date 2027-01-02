# JIT : instructions de la VM et méthodes Smalltalk (étapes 1 à 6)

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

## Long loops translated sooner by the method JIT, and where a translation spends (#763, January 2027)

**What.** A back jump of an interpreted method now counts for four activations in the countdown to its translation (`stjitLoopWeight`, in `run-fast!` and `stjit-loop!`): a loop is translated, and continued in its translation, after 2,500 turns instead of 10,000. Activations still count for one, and the thresholds (`--st-jit n`, 0 = off, 1 = at once) keep their meaning.

**Why.** An interpreted turn of the empty `to:do:` costs about 395 VM instructions against 41 translated, and its translation about 135,000: it pays for itself after about 400 turns. A loop in a method called once used to run 10,000 turns interpreted first.

**Measurements** (VM instructions, `st --profile-evals`, default tiers, against the same code with a weight of 1). One call of `1 to: 10000 do: [:i | ]`: 4,104,000 → 1,449,000.

| bench | weight 4 | weight 10 | | bench | weight 4 | weight 10 |
|---|---|---|---|---|---|---|
| `accessors` | -10.5 % | -19.0 % | | `fonts` | -6.7 % | -11.1 % |
| `blocks` | +1.0 % | -4.3 % | | `gc` | -2.4 % | -2.9 % |
| `cells` | -6.0 % | -7.0 % | | `grammar` | -0.0 % | +0.6 % |
| `collection` | -6.8 % | -13.2 % | | `icons` | -5.0 % | -7.2 % |
| `compile` | +0.2 % | +0.6 % | | `identity` | +0.0 % | +0.7 % |
| `dbcodec` | +1.2 % | +4.7 % | | `loop` | -56.0 % | -67.2 % |
| `dbtree` | +1.9 % | +1.9 % | | `numbers` | -8.8 % | -10.8 % |
| `decorations` | -0.9 % | -4.0 % | | `ocollection` | -0.7 % | -0.8 % |
| `desktop` | -0.0 % | +0.1 % | | `pixels` | -16.3 % | -20.8 % |
| `dictionary` | +2.5 % | +4.0 % | | `raster` | -0.3 % | -6.9 % |
| `edge` | -2.1 % | -2.2 % | | `sheet` | -1.4 % | +0.3 % |
| `editor` | +0.3 % | +1.5 % | | `stcompile` | -0.1 % | -0.1 % |
| `fib` | +0.0 % | +0.0 % | | `strings` | +0.3 % | -0.8 % |
| `floats` | -14.8 % | -17.9 % | |  | |  |

Weight 10 gains more on long loops but makes `dbcodec` and `dictionary` lose 4 to 5 % (short loops in methods that do not run long enough to repay their translation), above the 3 % threshold of the benches; with 4, no measured bench loses more than 2.5 %. Not measured locally (too long under the profiler on a loaded machine): `archive`, `calendar`, `composite`, `deck`, `gcpause`, `typing`, `windowmove`.

**Profile of one translation** (`st --profile-callgrind` at 9,990 and 10,010 turns, difference less the interpreted turns; 135,000 VM instructions for a method of one empty loop): code generation from the LIR `SysRtLir` about 71 %, of which `takeUses:from:to:` alone 20 % (28,400), `genInstr:` 9 %, `lir-opnd!` 8 %, `genPass` 8 %, `lir-op!` 7 %; final encoding `slEmit:len:` 5 %; block analysis (`sj-analyze!` and its helpers) about 6 %. No single function dominates, so nothing was changed here. The generator repeats its whole pass each time it must move a value from the VM stack to a local, which is why `takeUses:` and `genInstr:` weigh so much: fewer passes is the lead, in code that #756 and #760 are rewriting.

**Tests.** `tests/stl/43-stjit-loop.st`: with a threshold of 1,000, a loop of 245 turns leaves its method interpreted, one of 260 turns translates it, 900 activations do not and 1,100 do, and a threshold of 0 never does. It fails without the change.

## Entry checks once per loop iteration in the Cranelift VM JIT (#759, January 2027)

**What.** Each translated VM block used to check, at its entry, the slice countdown, the stack depth (`sp - fp >= need`) and the stack room (`sp + peak <= cells`). A block now has an entry, with these checks, and a body. `Gen::plan_checks` walks the region's blocks from the last to the first: for a forward jump or fall-through to a block of the region, the source's entry also checks what the target's body needs (countdown of both blocks; depth and room shifted by the source's stack effect; the maximum over the successors), and the edge goes straight to the target's body. Back jumps, entries of the region, call returns and helper continuations still reach the entry, so a loop checks once per iteration, at its head. The countdown is still lowered by each body, by its own length, so the instruction count stays exact on every exit. A target that needs more than 256 instructions of countdown or 65,536 cells keeps its own checks.

**Why it is exact.** A failed check leaves at the start of the source block with nothing executed or counted, and the interpreter runs on from there: it ends the slice or raises the error at its own instruction. Checking for the longest path can only hand over earlier, never later. The WASM JIT shares no code with this change and is unchanged.

**Measurements** (this branch against #761; native instructions per iteration, method of #761): `1 to: n do: [:i | ]` 182 → 81, `[i < n] whileTrue: [i := i + 1]` 182 → 79. VM instruction counts are unchanged (the same with `VM_JIT=0`). Whole processes with the native code cache filled, native instructions: `ocollection` -15.5 %, `dictionary` -3.1 %, `blocks` -2.2 %, `fib`, `loop` and `collection` -1.8 to -1.9 %, `strings` -1.4 %.

**Tests.** `tests/jit.rs`, `a_loop_checked_once_per_iteration_stops_where_the_interpreter_does` (interpreter against native code, regions of 1 and 2,000 instructions): slices of 6 to 45, 97 and 1,000 instructions ending anywhere in a loop of several blocks, a stack overflow and an underflow raised in a later block of an iteration. It fails when any one of the three hoisted checks (countdown, depth, room) is dropped. Also run: the whole `tests/jit.rs`, `tests/vmprograms.rs`, the programs `4*` and `7*` with `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, and the `deopt`, `optimizer`, `tls` and `process` suites.

## Interrupt poll in line in the Cranelift VM JIT (#761, January 2027)

**What.** `IrqWanted` in Cranelift-translated VM code no longer calls `jit_irq_wanted` on every poll. The native code reads the key through `JitCtx::irq` and, when no interrupt key is armed, computes `pending & handled != 0` in line. The three words (`pending`, `handled`, `key`) are one `repr(C)` struct of the VM, `IrqWords`. The helper (`Vm::irq_wanted`, which also polls the key every 512 calls) is called only on a cold path when a key is armed (`SetIrqKey`, the terminal's Ctrl-C). The answer is the helper's: `irq_wanted` reads only VM state (signals and notifications from other threads reach `pending` by the slow path), so delivery points and instruction counts are unchanged. Native code may only read structs of fixed layout, because it is kept in caches: a first version read the fields of `Vm` itself, at offsets that differ between the host build that makes the cache shipped with the bare-metal kernel and the kernel, so the kernel refused the whole shipped cache and compiled every region again (caught by `tests/os/run.sh`, `cache/damaged-shipped`). `native_code_reads_only_structs_of_fixed_layout` (`tests/jit.rs`) now checks that every struct whose offsets `jit.rs` uses is `repr(C)`, and the size of `JitCtx` is part of `code_desc`, the key of that cache. The WASM JIT is unchanged.

**Why.** The empty-loop study measured about 16 native instructions per poll: 10 in the helper's body and about 6 at the call site. Translated loops and the sends of translated code poll at every iteration.

**Measurements** (master a0f5cae1 against this branch; native instructions per iteration, `perf stat -e instructions:u` with `ST_NO_WARMUP=1 VM_VIRTUAL_CLOCK=1 VM_JIT_SYNC=1`, `--st-jit 1`, median of 7 runs at n = 1,000 and 10,000 after a first run that fills the native code cache, ±2): `1 to: n do: [:i | ]` 189 → 182, `[i < n] whileTrue: [i := i + 1]` 187 → 182. VM instruction counts are unchanged (the same with `VM_JIT=0`).

**Tests.** `tests/jit.rs`, `the_jit_preserves_state_when_branching_out_of_a_region`: new oracle cases (interpreter against native code, regions of 1 and 2,000 instructions): a poll with nothing pending, a pending handled interrupt polled and then polled again after its delivery by `Sti`, a pending interrupt without a handler, and a poll with an interrupt key armed (cold path). The cases fail if the in-line test is wrong (checked with `bor` in place of `band`). Also run: the whole `tests/jit.rs` and the `tls` suite. `TlsStreamTest>>testReaderAndWriterInTwoProcesses` times out locally under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` on master as well as on this branch, so it is not caused by this change.

## Correction des sorties de région (décembre 2026)

`Gen::target_block` construisait immédiatement un bloc de sortie alors que le bloc appelant
n'avait pas encore son saut terminal : Cranelift paniquait (`you have to fill your block before
switching`), notamment pour une branche dont une cible est hors région. Les sorties sont désormais
réservées puis générées après tous les blocs ; elles utilisent les variables SSA des prédécesseurs,
sans réécrire `sp` à partir de l'état statique d'un autre bloc. Les adresses passent toujours par
`ipv`, y compris pour le code relogeable. Non-régression dans `tests/jit.rs` : sauts hors des petites
régions, branches prises ou non, branche et aide en fin de code ; comparaison avec l'interpréteur
des sorties, erreurs, instructions, `sp`, `ip` et contenu de la pile, vérificateur Cranelift actif.

## JIT (plan du JIT : étage 1 = instructions de la VM, étage 2 = méthodes Smalltalk)
Objectif : enlever la double interprétation du Smalltalk (bytecodes interprétés par du Lisp lui-même interprété). Étage 1 : compiler en natif les **instructions de la VM** (le code du Lisp, donc aussi l'interpréteur Smalltalk) ; étage 2 : traduire les méthodes Smalltalk chaudes en code de la VM, compilé à son tour. **L'interpréteur est l'oracle** : même sorties, mêmes erreurs, même compte d'instructions.
- Étape 1 (`src/vm/jit.rs`, sous-module de `vm`) : `Vm::run` passe par le JIT s'il est actif (`Vm::set_jit`, `set_jit_threshold`, `jit_enabled`, `jit_stats` ; **désactivé par défaut**, `VM_JIT=1` l'active pour toute VM créée par `Compiled::vm` (`apply_jit_env`), `VM_JIT_THRESHOLD` (500 par défaut), `VM_JIT_OPT` (`speed`/`none`), `VM_JIT_STATS=1` (statistiques à la fin), `VM_JIT_DUMP=1` (IR Cranelift)) ; `Vm::step` reste l'interpréteur (débogueur, trace, profileur, bancs `--profile`). **Régions** : depuis une entrée chaude (cible d'appel, point de retour, cible d'un saut arrière, sortie vers une adresse non compilée : `jit_note`, compilation au seuil), les instructions atteintes sans suivre les appels (au plus `MAX_REGION` = 2 000 parcourues ; au-delà, sorties vers le trampoline) ; une fonction native par région, **une entrée par début de bloc** (`br_table` sur le numéro de bloc), `JitCtx` (`mem`, taille, `sp`, `fp`, `ip`, `countdown`, `irq_fp`) partagé avec le code. **Exactitude** : pile écrite au fil de l'eau dans la mémoire de la VM (valeurs connues gardées dans le bloc : `cache`), `sp`/`fp`/`countdown` en variables SSA ; **compte d'instructions exact** : à l'entrée d'un bloc de `n` instructions, `countdown <= n` → interpréteur, sinon `countdown -= n` (tranches, horloge virtuelle, livraison des interruptions et sondage des signaux inchangés) ; profondeur et place de pile vérifiées une fois par bloc (`stack_needs`) ; toute autre garde (débordement de `+ - *`, `/` par 0 et `MIN / -1`, `Neg`, décalage ≥ 64, adresse de `Load`/`Store` (`addr + w <= 8 sp`), `LoadLocal`/`StoreLocal`, cible invalide, cadre d'interruption au `Ret`) et toute instruction non compilée (appels système, terminal, interruptions, mémoire par blocs, atomiques, `Print`, `Halt`, `Trap`, `CallIndirect`…) rendent la main à l'interpréteur **avant** l'instruction, état exact, compte à rebours rendu (`EXIT_INTERP`) ; il l'exécute lui-même (même erreur, même pile d'appels). `Call`/`Ret` : cadre construit/défait en natif puis **trampoline** (`run_jit`, `EXIT_DISPATCH`) : pas de récursion native. Sortie commune par fonction (paramètres ip, compte, code). Code natif jeté à tout changement du code (`CODE_APPEND`, `CODE_PATCH`, image : `jit_flush`). `Memory::base_ptr` (sans `unsafe` dans `memory.rs`) ; `unsafe` limité à `jit.rs` (appel du code produit, libération du module). Mesures (temps réel, seuil 500) : `compile` 2,09 → 1,30 s, `dbtree` 1,52 → 0,99 s, `stcompile` 0,93 → 0,69 s ; bancs courts plus lents (compilation ≈ 30 µs par instruction de la VM) ; la suite Smalltalk entière passe sous `VM_JIT=1` (seuil 2 : 214 s au lieu de ≈ 330 s). Le trampoline de chaque appel domine : appels natifs directs à l'étape suivante. Tests : `tests/jit.rs` (chaque programme de `tests/lang` à seuil 1 et 3 identique à l'interpréteur : journal des sorties, erreur, instructions, `sp`, `ip` ; erreurs et comptes (dépassement, division par 0, récursion profonde, mémoire, décalages, trap, `+?`) ; tranches de temps et handler) ; toute la suite avec `VM_JIT=1`.
- Étape 2, appels directs, aides, pile statique, compilation en arrière-plan : **appels natifs directs** (`Call`, et `CallIndirect` maintenant compilé : cible vérifiée) : le cadre construit, l'appelé est cherché dans une table d'entrées native (`NativeEntry {f, block}`, une par instruction, `JitCtx::table`) et appelé directement si la profondeur des appels natifs (`JitCtx::depth`) est sous `MAX_DEPTH` (200 : la pile Rust), sinon trampoline ; au retour, l'appelé revenu juste après l'appel (`EXIT_DISPATCH`, `ip` = suite) : on continue en natif, sinon sa sortie remonte telle quelle. **Instructions non compilées sans quitter le code natif** : `jit_step` (aide en Rust, `JitCtx::vm`, `step_fn`) exécute l'instruction par `Vm::step` (compte, livraison d'interruption, erreurs : les siens ; `EXIT_STOP` + `Vm::jit_stop` pour `Halt`/erreur), puis le code natif continue si l'exécution est à l'instruction suivante ; sauf `Sys` (peut changer le code : sortie vers le trampoline, le code natif n'est jamais libéré pendant qu'il tourne) — `Sti`/`Cli` de la boucle `run!` (une paire par bytecode Smalltalk) ne font plus d'aller-retour. **Pile statique dans un bloc** : `sp` = `sp0 + d` (d connu à la compilation), empilements = un `store` à décalage immédiat depuis la base du bloc, `sp` matérialisé aux sorties (`sync`) ; variables locales et arguments par la base de `fp` (constant dans un bloc), leurs bornes vérifiées une fois par bloc (`stack_needs` : `fp + k < sp`, et cadre + nombre d'arguments pour les rangs négatifs : `local_offset`) ; gardes d'une instruction fusionnées. **Compilation dans un fil à part** (`vm-jit`, `Compiler` : un module Cranelift par génération de code, instantané partagé du code `Arc<Vec<Instr>>`, demandes `Req::Compile`/`Req::Free`, résultats `Done` installés par `poll` dans la boucle du JIT ; changement du code = nouvelle génération, ancien module libéré par le fil ; `Drop` attend le fil) : la VM interprète en attendant ; `Vm::set_jit_options(on, seuil, background)`, `VM_JIT_SYNC=1` = compilation dans le fil de la VM (tests : code natif tout de suite). Disposition de `JitCtx` vérifiée à la compilation (`offset_of!`). Mesures (temps réel, seuil 500, arrière-plan) : `compile` 2,26 → 0,97 s, `dbtree` 1,65 → 0,81 s, `stcompile` 1,00 → 0,59 s, `collection` 0,49 → 0,32 s, `loop` 0,32 → 0,19 s ; bancs très courts à peu près égaux (`strings` 0,31 → 0,39 s) ; suite Smalltalk : 117 s en synchrone au seuil 2 (≈ 330 s interprétée), 230 s en arrière-plan au seuil 500 ; compilation ≈ 26 µs par instruction de la VM (≈ 12 instructions d'IR chacune). Statistiques `VM_JIT_STATS=1` : régions, instructions compilées, appels natifs, pas interprétés et leurs instructions, pas faits par `jit_step`, temps de compilation, plus grande région ; `VM_JIT_REGION` (taille des régions). Tests : `tests/jit.rs` (synchrone), toute la suite sous `VM_JIT=1` (arrière-plan) et `VM_JIT=1 VM_JIT_SYNC=1 VM_JIT_THRESHOLD=2`.
- Étape 3, **JIT actif par défaut** : toute VM créée par `Compiled::vm` (CLI `lisp` et `st`, harnais) a le JIT (`apply_jit_env` : `VM_JIT=0` le coupe ; `--no-jit` des deux CLI) ; `Vm::new`/`with_memory` (VM brutes, tests de la VM) et les sessions du débogueur Lisp (pas à pas) restent sans JIT. Seuil 1 000 (mesuré : plus bas, le fil de compilation est saturé de régions tièdes). **Service de compilation du processus** (fils `vm-jit-N` pour toutes les VM, au plus `MAX_WORKERS` = 8, une file commune ; `service()`) et **cache partagé** des régions compilées entre VM (clé : signature de la région `region_sig` — débuts, longueurs et suites des blocs, instructions encodées, cibles et retours dans ou hors du code —, vérifiée en entier ; instantanés du code partagés par contenu : `intern` ; borne de `CallIndirect` lue dans `JitCtx::code_len` : le code natif ne dépend pas de la longueur du code) ; en arrière-plan, une entrée vue `PROBE_AT` = 2 fois est cherchée dans le cache seulement (sans compiler) ; un module Cranelift par région, compté (`held` par VM, `Req::Release` au changement de code et à la destruction), modules sans utilisateur gardés (`KEEP_IDLE` = 500, les plus anciens libérés) : les nombreuses VM courtes des tests ne recompilent plus (`tests/lc.rs` 116 → 56 s). **Correction** (trouvée par le cache : `tests/lc.rs` en arrière-plan) : après `jit_step` ou un appel natif, l'état statique du bloc (`sp0`, `d`) n'était pas remis à la valeur relue : une sortie de région créée juste après réécrivait l'ancien `sp` (ici après `mem_cmp`, 3 dépilés pour 1 empilé). Isolée par dichotomie sur les racines puis sur la taille de la région ; l'oracle tourne maintenant aussi avec de **petites régions** (1, 2, 5, 13 : sorties partout ; `Vm::set_jit_region_limit`). Invalidation : test d'une fonction chaude redéfinie à chaud (`dbg-eval` : `CODE_APPEND`/`CODE_PATCH`). Mise au point : `VM_JIT_ROOTS=lo-hi` (seules ces racines), `VM_JIT_REGION`, `VM_JIT_SHOWREGION`, `VM_JIT_NOCALL` (pas d'appels natifs directs), `VM_JIT_NOHELPER` (pas de `jit_step`), `VM_JIT_NOCACHE`, `VM_JIT_DUMP`, `VM_JIT_STATS` (à la destruction du JIT ; `cached` = régions reprises du cache). CI : tests aussi avec `VM_JIT=0` (VM, Lisp, oracle). Bancs (`bench/check.sh`, `--profile`) inchangés : instructions comptées par l'interpréteur pas à pas. Mesures (temps réel, `st --compiler lisp`) : `compile` 2,26 → 0,77 s, `dbtree` 1,65 → 0,65 s, `stcompile` 1,00 → 0,44 s, `collection` 0,49 → 0,34 s, `strings` 0,31 → 0,27 s ; tests de bootstrap (vrai binaire `st`) 240 → 24 s. **Une seule stratégie** (comme Cog) : arrière-plan, seuil 1 000, pour la CLI comme pour les harnais (seul `tests/jit.rs` compile en synchrone, pour une couverture déterministe). La lenteur de la suite venait des harnais, pas du JIT : chaque programme compilait son propre pilote (noyau et programme en littéraux : code différent, donc cache du JIT inutile) et rechargeait le noyau ; maintenant `tests/common` (voir Smalltalk). Suite complète `cargo test --release` : plus de 6 min → ≈ 2 min ; `smalltalk_programs` 340 → 28 s (225 s sans JIT), `shell.rs` 3 s, `tui.rs` 4 s. Le reste est du vrai travail (≈ 330 s de CPU sur 16 cœurs, 2 870 s sans JIT) ; les pas faits par `jit_step` (≈ 1 milliard, surtout `Sti`/`Cli` de `run!`) n'en coûtent que ≈ 7 s (≈ 13 ns la paire).

- Étape 4, **JIT des méthodes Smalltalk** (`st/31-stjit.lisp`, contextes gardés) : une méthode chaude est traduite en une fonction Lisp, compilée à chaud par le service (`LISP_COMPILE`, **ligne 0 = code seulement**, rien dans les métadonnées : les outils du Lisp ne voient pas changer la liste des fonctions), puis en natif par l'étage 1 (op Sys `JIT_HINT` 71 : `p1` = adresse, compilation demandée sans attendre le seuil). **Compte** : `jitState` (12e champ des CompiledMethod) = compte à rebours tagué décrémenté en ligne par `activate!` et par les sauts arrière (`op-h-jump` → `stjit-loop!`) ; nil = jamais activée ; 0 = non compilable (opcodes 24/25, plus de `stjit-max-bytes` = 1 500 octets, profondeur incohérente) ; `-(e + 2)` = compilée. Seuil `stjit-default-threshold` = 10 000 (50 000 à l'étape 5, avant le partage des traductions : étape 5 bis ; `st --st-jit N`, 0 = coupé ; harnais `ST_JIT_THRESHOLD` ; `stjit-configure!` le repose après une image, qui garde celui du lancement qui l'a écrite) ; mesuré : 200 → suite Smalltalk 89 s, 2 000 → 47 s, 10 000 → 35 s (29 s sans), exécution longue (fib 27, boucles, Dictionary, inject:) 15,8 → 9,5 s ; bancs courts neutres en temps réel. La méthode utilise son code **dès sa traduction** (jamais selon l'avancement du fil de compilation : compte d'instructions et horloge virtuelle déterministes). **Aiguillage sans test par bytecode** : `ctx-cache!` fait pointer `ip-code` vers `stjit-trap` (64 Ko de l'opcode réservé 255, `stjit-op`) quand la méthode active est compilée (pas dans un monde) ; son gestionnaire `op-h-jit` appelle le code compilé (`ip-jit`), qui rend 0 hors d'une de ses entrées (contexte arrêté entre deux bytecodes avant la compilation : un bytecode est alors interprété depuis le vrai code). **Code produit** : machine à états sur `ip-pc`, une clause par bloc de base (cibles de sauts, suites de sauts et de retours), découpée en segments aux points de reprise (après chaque envoi, `SEND_ARITH` compris : un contexte activé y revient) ; profondeur de pile connue à chaque bytecode (`sj-analyze!`) : cases du contexte à décalages constants ; **pile symbolique** (self, constantes, SmallIntegers littéraux, littéraux, temporaires, variables d'instance, globales : écrits dans le contexte seulement avant un envoi, une écriture, un saut, une fin de bloc) ; contexte, littéraux et receveur dans des locaux (`c l s`, relus après chaque appel du runtime) ; `SEND_ARITH` en ligne (`+?`/`-?`/`*?` sur les entiers tagués, comparaisons des mots tagués), **fusionné avec le saut conditionnel qui suit** ; envoi par `stjit-send!` (ip-pc/ip-sp exacts, `gc-check!` puis sélecteur relu : une collecte le déplace) ; fenêtre d'interruption `(sti) (cli)` par tour de la machine (par bloc, pas par bytecode) ; ip-pc et ip-sp exacts à chaque appel du runtime et à chaque fenêtre ; on rend la main à `run!` dès que le contexte actif change ou que `run!` doit s'arrêter. Coût du chemin interprété ≈ +4 % d'instructions (`ctx-cache!` n'est plus inliné, compte dans `activate!`). **Coût de compilation réduit au passage** : service sans clonage de son état (compilation sur place, journal d'annulation `Undo`, `reject` du trait `CodeService` quand la VM refuse le changement ; `debug_info`/`save` sans la compilation en attente), recherche des appelants seulement si une arité change (avant : tout le code parcouru à chaque unité), instantané du code du JIT par morceaux de 4 096 instructions partagés (`CodeView` : un ajout ne recopie que la fin ; avant : tout le code copié et haché), code natif gardé quand du code est seulement ajouté (`Jit::appended` ; `CODE_PATCH` vide toujours), vérificateur de Cranelift coupé (`VM_JIT_VERIFY=1` le remet ; ≈ −30 % de temps de compilation) ; `regalloc_algorithm = single_pass` essayé : code qui plante, abandonné. Le profileur compte le code ajouté à l'exécution (« (code ajouté) » ; avant : ignoré). Mise au point : `stjit-dump` (chemin d'un fichier où ajouter le texte de chaque méthode traduite et les messages d'erreur), `stjit-compiled`, `stjit-failures` (`Lisp globalNamed:`). Limites (étape 5) : la mécanique d'envoi et d'activation (recherche, contexte alloué, `ctx-load!`) domine maintenant (fib : 88 → 35 M d'instructions, dont 30 M d'envois) ; chaque VM traduit et compile ses propres méthodes (code ajouté à des adresses différentes : pas de partage du cache natif entre les tests). Tests : `tests/stl/43-stjit.st` (seuil 1 : mêmes sorties que l'interpréteur ; pile d'appels et lignes du débogueur depuis le code compilé, collectes, processus préempté, redéfinition), toute la suite Smalltalk sous `ST_JIT_THRESHOLD=1` (183 s ; `74-terminate` attend désormais que le processus soit dans sa boucle : la traduction consomme du temps virtuel). Correction au passage : `60-datareg` clone le noyau complet dans 8 Mo (6 Mo ne suffisaient plus avec un champ de plus par méthode).

- Étape 5, **envois du code compilé** (`st/31-stjit.lisp`) : **cache en ligne** par site d'envoi (3 mots de la mémoire Lisp alloués à la traduction : classe, méthode, `mc-epoch` — vidé avec le cache global par toute modification de méthode et par la collecte ; `super` passe par `send!`) ; **activation directe** `stjit-activate!` (méthode sans primitive : contexte alloué en ligne comme `oop-alloc` dans l'hôte, arguments copiés d'un bloc, compte du JIT, registres de l'interpréteur posés pour la méthode connue, sans `ctx-cache!`) ; **appel direct** du code compilé de l'appelé : si un envoi a activé une méthode ou un bloc compilés dont nous sommes l'appelant, `stjit-send!` l'appelle aussitôt (sans repasser par `run!`) et, s'il revient dans notre contexte au point de reprise, le code de l'appelant continue (profondeur `stjit-max-nest` = 100 ; tout autre cas — processus, interruption, déroulement, collecte qui a déplacé le contexte — remonte les niveaux puis `run!` reprend). Mesures (meilleur de 3, temps réel) : fib 27 + Dictionary de 100 000 entrées 8,1 → 5,8 s, exécution longue 14,9 → 9,0 s (étape 4 : 7,1 et 9,5 s). **Seuil relevé à 50 000** : chaque VM traduit et compile en natif ses propres méthodes (code ajouté à des adresses différentes : pas de partage du cache natif), et sur une machine saturée (suite des tests en parallèle) ce CPU de compilation s'ajoute au temps : compile_us total de la suite 35 → 229 s au seuil 10 000 (suite 33 → 47 s) ; au seuil 50 000 la suite prend le même temps que sans JIT des méthodes (31 s) et le gain des calculs longs reste. `stjit-hint` (0 : pas de `JIT_HINT`) sans effet mesurable. Des régions natives plus petites compilent moins cher mais ralentissent l'exécution (94-typestools seul : régions de 2 000 → 4,2 s, 200 → 5,4 s). Pistes : code natif indépendant de l'adresse pour partager les traductions entre VM, contextes hors du tas (le reste du coût d'un envoi : allocation et remplissage du contexte). Validation : suite entière sous `ST_JIT_THRESHOLD=1` (210 s), `43-stjit`.

- Étape 5 bis, **traductions partagées entre VM** : le code natif d'une région d'une **unité de code ajouté** (`Jit::units` : chaque `CODE_APPEND`, `LISP_COMPILE` et le code ajouté d'une image) est **relogeable** : ses adresses dans l'unité sont relatives à son début dans la signature du cache (`canon`, bit `REL`) et calculées à l'exécution (`base + décalage`, `Gen::ipv`) ; la base est le troisième paramètre des fonctions natives (`NativeFn`), gardée dans l'entrée native (`NativeEntry::base`, 24 octets) pour les appels directs et le trampoline. Côté Lisp, le code traduit ne contient plus aucune adresse propre à la VM : caches en ligne dans une zone de 1 Mo (`stjit-arena`, prise sur la mémoire Lisp : 4 Mo empêchaient `World fromTemplate:` avec `st --heap 8388608`, allouée au chargement : même adresse dans toutes les VM d'un programme) à `4 (e - stjit-orig)` modulo 1 Mo pour la fonction d'entrée e (`ip-jit` à l'entrée, local `ib`), 32 octets par site `[classe][sélecteur][méthode][mc-epoch]` (le sélecteur : deux sites peuvent partager une cellule). Statistique `relocated` (régions relogées reprises du cache). Mesures : suite Smalltalk au seuil 10 000 47 → 33,6 s (compilation native totale 229 → 92 s, 25 717 régions reprises du cache sur 26 598), au seuil 1 210 → 81 s ; seuil par défaut ramené à **10 000** (1 000 : 35 s, 3 000 : 32 s, coupé : 30 s ; dans une seule VM, les seuils bas ralentissent un peu les bancs courts : collection 0,29 → 0,37 s au seuil 1 000). CLI `st` : mémoire Lisp = `--heap` + 3 M cellules (marge de 24 Mo depuis la boîte de dialogue des fichiers : 16 Mo ne suffisaient plus ; avant : avec 8 Mo, `World fromTemplate: 8388608` sous `--heap 8388608` manquait de place une fois la zone des caches prise). Test : `tests/jit.rs` (`appended_code_is_shared_between_vms_at_different_addresses` : même unité à deux adresses, `relocated > 0`, résultats de l'interpréteur ; échoue sans relocation).

- Étape 5 ter, **recyclage des contextes** (`st/30-interp.lisp`, `ctx-alloc`, `ctx-recycle!` ; forme légère de « contextes hors du tas ») : un contexte qui revient par `do-return!` sans s'être échappé va dans une liste libre par taille (`ctx-free`, tailles < 64 champs, chaînée par `c-sender`, fin = nil) ; l'activation suivante de même taille le reprend (`new-context`, `stjit-activate!` : temporaires remis à nil, champs fixes reposés ; la pile au-dessus de sp n'est jamais lue). **Échappé** = bit `meta-escaped` (128) de la méta : `PUSH_BLOCK` (interpréteur et code traduit : outer d'une closure), `primContext` (prim 125 : toute la chaîne des appelants, `ctx-escape-chain!`), changement de processus (`sched-switch!`, préemption : chaîne du processus suspendu, lisible par `frameContext`). Listes vidées au début de chaque collecte (les contextes libres sont des objets morts) ; rien dans un monde (mémoire Lisp partagée). Un contexte revenu perd toujours son sender (inchangé). Mesures (temps réel) : compile 0,61 → 0,46 s, dbtree 0,54 → 0,41 s, collection 0,29 → 0,24 s, fib 0,22 → 0,18 s, fib 27 + Dictionary 6,3 → 4,8 s, exécution longue 10 → 7,6 s ; suite Smalltalk 33,6 → 27,6 s. Bancs (instructions) : identity −20 %, dbcodec −10 %, dbtree −8 %, quelques bancs sans collecte +3 à 4,5 % (tenue des listes) : référence mise à jour. Correction au passage : `82-chat-client` attendait la déconnexion d'alice seulement avant d'afficher les connectés (course révélée par le nouveau rythme). Test : `tests/stl/43-ctx-recycle.st` (contexte revenu relu après 10 000 activations : échoue sans le marquage de `primContext` ; closures après le retour de leur méthode ; exceptions ; processus suspendu ; `heap-verify` ; avec et sans JIT des méthodes).

- Étape 6, **aarch64 / macOS, CI, documentation** : le JIT n'a rien de propre à x86 (`cranelift-native` : ISA de l'hôte ; convention d'appel de l'ISA ; `cranelift-jit` : W^X par `mprotect`, cohérence du cache d'instructions entre cœurs (`pipeline_flush_mt` : la compilation se fait dans un autre fil) ; accès à la mémoire de la VM sans hypothèse d'alignement, cellules alignées seulement pour la pile et `JitCtx`). **Portabilité vérifiée sur toute machine** : `vm::vm::jit::cross_compile(code, racines, isa)` (IR de chaque région construite comme par le JIT — `build_ir`, partagé avec `emit` —, vérificateur actif, compilée pour l'ISA nommée sans être exécutée) ; tests `every_region_compiles_for_aarch64_and_x86_64` (programmes de `tests/lang`) et `the_smalltalk_runtime_compiles_for_aarch64` (tout `st/*.lisp` + compilateur Lisp, racines = entrées des fonctions) ; backends `arm64` et `x86` de `cranelift-codegen` en **dépendance de développement** seulement (résolveur 2 : les binaires n'ont que celui de leur hôte). **Exécuté sur aarch64** : en local sous `qemu-aarch64` (paquets `qemu-user gcc-aarch64-linux-gnu libc6-dev-arm64-cross`, cible `aarch64-unknown-linux-gnu`, lanceur `qemu-aarch64 -L /usr/aarch64-linux-gnu` : voir `docs/jit.md`) — `tests/jit.rs` (oracle complet), `executor`, `vmchildren`, `vmpool`, `lang`/`programs`/`introspect` sous `VM_JIT=1 VM_JIT_SYNC=1 VM_JIT_THRESHOLD=2`, la bibliothèque, et toute la suite Smalltalk sous `ST_JIT_THRESHOLD=1` (≈ 2 h sous émulation ; `88-vatquota` y remplissait le tas de 16 Mo du harnais avant la mesure de la garde mémoire : cas allégé) passent ; échecs propres à l'émulation : tests qui lancent un binaire du projet (pas de binfmt) et deux tests de `src/fs.rs` (un programme absent y rend 127 au lieu de `ENOENT`). **CI** (`.github/workflows/ci.yml`) : constructions et tests complets aussi sur `ubuntu-24.04-arm` ; job **`jit` bloquant** sur Linux x86_64, Linux aarch64 et macOS arm64 (oracle `tests/jit.rs`, exécuteurs, VM enfants ; programmes Lisp sous JIT synchrone à seuil 2 ; Smalltalk à `ST_JIT_THRESHOLD=1`) ; suite complète en `continue-on-error` hors Linux x86_64 tant qu'elle n'y a pas été vue passer. Publication (`release.yml`) : chaque archive vérifie qu'une boucle chaude passe en code natif (`VM_JIT_STATS=1` : régions compilées, aucun échec). Guide `docs/jit.md` (deux étages, réglages, plateformes, émulation, tests, limites), README. **Le plan du JIT est terminé** (étapes 1 à 6).

## JIT adaptatif (épique #60 : optimiseur à la Sista pour retirer les primitives d'accélération)

But : rendre le code de repli des primitives assez rapide pour retirer les primitives
d'accélération. Un optimiseur écrit en Smalltalk lit le profil des envois et produit des
CompiledMethod optimisées (inlining avec garde, bytecodes nouveaux), traduites ensuite par le JIT
de base ; désoptimisation en Smalltalk. Étapes : issues #59 et #50 à #58.

- Étape 0 (#59), **mesure, décision : on continue** (2026-12-13). Profil par fonction du runtime
  (`st --profile`) des bancs au seuil 1 du JIT des méthodes (`--st-jit 1` : presque tout traduit,
  approximation du régime établi ; nouveau `BENCH_ST_JIT=n ./bench/run.sh`, la référence reste au
  seuil par défaut), fonctions regroupées par famille, en % des instructions :

  | banc | code traduit | activation et retour | envoi | appel de primitive | total des trois derniers |
  |---|---|---|---|---|---|
  | windowmove | 41 | 25 | 19 | 10 | 54 |
  | decorations | 47 | 25 | 15 | 8 | 47 |
  | cells | 50 | 20 | 14 | 8 | 42 |
  | desktop | 27 | 29 | 16 | 6 | 52 |
  | compile | 25 | 33 | 24 | 11 | 68 |
  | ocollection | 51 | 33 | 13 | 1 | 48 |

  (envoi : `stjit-send!`, `send!`, `lookup`, chemins des sélecteurs spéciaux ; activation et
  retour : `activate!`, `stjit-activate!`, `ctx-alloc`, `ctx-recycle!`, `ctx-cache!`,
  `do-return!` ; appel de primitive : `run-prim*`, `do-prim!`, `quick!`.) Le seuil 1 fait déjà
  passer windowmove de 3,44 à 2,62 milliards d'instructions.

  **Forme des sites d'envoi**, par une sonde temporaire dans `stjit-send!` (non versionnée : par
  site, classes du receveur vues, taille et primitive de la méthode appelée), en % des envois
  exécutés ; « ≤ 2 classes » se décompose selon l'appelé :

  | banc | 1 classe | 2 classes | 3-4 | plus | retour rapide | méthode ≤ 40 octets | 41-100 octets | `value…` d'un bloc | primitive |
  |---|---|---|---|---|---|---|---|---|---|
  | windowmove | 78 | 14 | 5 | 2 | 33 | 20 | 8 | 8 | 19 |
  | decorations | 60 | 28 | 9 | 4 | 18 | 24 | 10 | 4 | 25 |
  | cells | 65 | 16 | 13 | 6 | 27 | 27 | 8 | 2 | 15 |
  | desktop | 51 | 34 | 11 | 4 | 16 | 24 | 10 | 1 | 30 |
  | ocollection | 58 | 31 | 9 | 3 | 10 | 20 | 24 | 7 | 23 |

  Lecture : 85 à 92 % des envois ont au plus deux classes ; les retours rapides et les petites
  méthodes, inlinables dès l'étape 5, font 40 à 54 % des envois ; les méthodes moyennes et les blocs
  (étape 6) 10 à 31 % de plus. Estimation grossière (part supprimée des envois et des activations,
  sans compter le corps inliné ni les gardes) : 20 à 25 % d'instructions en moins sur les bancs du
  bureau à l'étape 5, 30 à 35 % avec l'étape 6, avant les gains de l'étape 7. C'est l'ordre du gain
  obtenu à la main sur `Rect` (windowmove −21 %, PR #49). Les envois vers une primitive (15 à 30 %)
  ne disparaissent pas mais peuvent sauter la recherche après une garde.

- Étape 1 (#50), **profil des envois** (`st/31-stjit.lisp`) : chaque traduction a un profil, Array du
  tas rangé dans `stjit-profiles` (racine du GC, `roots-map!`) et retrouvé par l'entrée de son code
  (`stjit-prof-index`, table de la mémoire Lisp, clé = entrée e comme dans `jitState`) : `[e][n]`
  puis 6 cases par site de cache en ligne (pc de reprise, nombre de classes distinctes, 5 =
  mégamorphe, 4 classes). Alloué à la traduction (`oop-alloc` ne collecte jamais), rempli par le
  **chemin lent** du cache en ligne : les classes sont des objets du tas, le profil survit donc aux
  collectes, qui vident les caches ; une classe déjà vue n'est pas notée deux fois. **Le code produit
  reste le même d'une VM à l'autre** (cache natif partagé, étape 5 bis) : il ne contient pas de rang,
  il passe à `stjit-send!` l'entrée `ej` qu'il lit déjà à son début pour placer sa zone de caches ;
  le chemin lent en tire le site (`(ic - zone(ej)) / 32`) et le profil. La cellule du cache garde
  `ej` au lieu du sélecteur : une cellule et une entrée désignent un seul site, donc un seul
  sélecteur (succès toujours juste, même coût), et un succès dit que ce site a déjà noté la classe —
  avec le sélecteur, une cellule partagée par deux traductions pouvait répondre pour un site qui ne
  l'avait jamais notée (vu : `SmallInteger` absent d'un site). Pas noté : les sélecteurs spéciaux
  servis par leur chemin rapide (`size`, `at:`… sans envoi) et les envois `super` (pas de cache).
  Lecture : `CompiledMethod>>sendProfile` (prim 355 `compiledMethodSendProfile`, genre 8 : le profil
  désigne des classes vues par le code d'autres domaines), une copie `#(pcDeReprise classes
  mégamorphe)` par site, nil pour une méthode non traduite ; cliquet `primitiveMethods` 310 → 311.
  Coût : 0 à 0,6 % d'instructions sur les bancs (argument de plus par envoi). Tests :
  `tests/sunit/sendprofile.st` (non traduite, une classe, trois, plus de quatre, après deux
  collectes, méthode redéfinie, copie), aussi sous `ST_JIT_THRESHOLD=1`, `ST_GC_VERIFY=1
  ST_GC_YOUNG=65536`, `ST_GC_STEP=200` et `STL_COMPILER=smalltalk`.

- Étape 2 (#51), **méthodes optimisées liées** (`st/32-optimized.lisp`) : une méthode optimisée est
  une CompiledMethod ordinaire, vérifiée pour la classe de l'originale et gelée, qui n'est dans aucun
  dictionnaire de méthodes (le Browser, l'historique des classes, le hash du code, la réflexion
  voient l'originale). **Redirection dans `lookup`**, seulement quand la recherche manque le cache
  global : les caches (global et en ligne) gardent la version optimisée, le chemin chaud ne coûte
  rien de plus ; un envoi qui ne passe pas par la recherche (méthode tenue et exécutée directement)
  garde l'originale. Table `opt-entries` (Array du tas, racine du GC) d'entrées `#(originale optimisée
  dépendances)`, index par l'oid de l'originale (stable, `oop-oid` : les objets bougent). **Liens
  défaits** (caches vidés) : installation (`method-install!`) ou retrait (`class-remove-method!`)
  d'une méthode d'un sélecteur de ses dépendances ou du sien, dans n'importe quelle classe
  (conservateur : pas de test de la classe) ; tous par un changement de forme (`reshape`) et par le
  transfert d'une classe ou d'une méthode (`mark-replaced!` : become) ; aucun n'est gardé dans
  l'image (`boot-image-save!`). Pas d'invalidation dans `class-add-method!` (l'écriture brute, que
  `class-remove-method!` utilise pour réinsérer les autres). Les activations en cours d'une méthode
  défaite continuent (désoptimisation : étape 4). Un retour rapide (constante, variable d'instance :
  primitive négative) ne se lie pas. Primitives : `StructureMirror>>linkOptimized:for:dependencies:`
  (356, genre 10, miroir racine seulement ; nil défait le lien) et `CompiledMethod>>optimizedVersion`
  (357, genre 3) ; cliquet `primitiveMethods` 311 → 313. Coût : aucun sur les bancs (windowmove
  +0,56 % depuis l'étape 0, venu de l'étape 1). Tests : `tests/sunit/optimizedmethods.st` (envois
  et sous-classes, caches déjà remplis, dépendance installée ailleurs, installation sans rapport,
  originale redéfinie, dépendance retirée, changement de forme, collectes, refus : autre sélecteur,
  dépendances qui ne sont pas des symboles, miroir atténué), aussi sous les variantes du GC, du JIT et
  du compilateur Smalltalk.

- Étape 3 (#52), **bytecodes des méthodes optimisées** (opcodes 29-32, ajoutés à la fin :
  `20-bytecode.lisp`, `StBytecodes` de `84-stcompiler.st`) : `TEST_CLASS lit` (garde de classe :
  true si la classe réelle du sommet est le littéral, suivi d'un saut conditionnel ; pas de garde qui
  saute elle-même, pour ne pas toucher au calcul des sauts du vérificateur et du JIT),
  `PUSH_IVAR_OF t i` / `STORE_IVAR_OF t i` (variable d'instance d'un autre objet que le receveur,
  tenu dans un temporaire : corps inliné d'une méthode d'une autre classe), `PUSH_CONTEXT` (contexte
  actif, échappé avec ses appelants). La désoptimisation sera un envoi ordinaire (`PUSH_CONTEXT` puis
  `deoptimize:`, étape 4) plutôt qu'un opcode `DEOPT` à sémantique propre : le cas rare n'a pas besoin
  d'un chemin dans l'interpréteur et le JIT. Le vérificateur ne les accepte que pendant
  `linkOptimized:` (`vf-allow-optimized`, posé par `opt-verify!`) : une méthode ordinaire qui en
  contient est refusée (« optimized-method opcode outside an optimized method »). Comme le
  vérificateur ne connaît pas la classe de l'objet tenu par le temporaire, `PUSH_IVAR_OF` et
  `STORE_IVAR_OF` vérifient à l'exécution (objet de pointeurs, champ nommé de sa classe, champ du
  runtime non écrit, objet gelé, barrière) : un écart est un défaut de l'optimiseur, erreur fatale.
  Interprétés (`op-h-…`) et traduits par le JIT des méthodes (`sj-op!`). Tests :
  `tests/sunit/optimizedbytecodes.st` (chaque bytecode interprété puis traduit, barrière d'écriture
  d'une valeur jeune dans un objet vieux, refus hors d'une méthode optimisée, 300 méthodes d'octets
  au hasard : jamais installées si elles contiennent un opcode réservé, toujours une réponse du
  vérificateur au liage) sous les variantes du GC, du JIT et du compilateur Smalltalk. Bancs
  inchangés.

- Étape 4 (#53), **désoptimisation** : la logique en Smalltalk (`st/kernel/85-optimizer.st`,
  catégorie Compilateur-Optimiseur), la matérialisation des contextes par une primitive de contrôle
  (`StructureMirror>>deoptimize:above:frames:`, 358, genre 10, miroir racine ; pas une primitive
  d'accélération : le Smalltalk ne peut pas créer de contexte). Le code optimisé désoptimise par un
  envoi ordinaire, `PUSH_CONTEXT`, `PUSH_LIT point`, `SEND #deoptimize:` (`Context>>deoptimize:` →
  `Deoptimizer class>>resume:at:`, ne revient pas). Un `DeoptPoint` donne les cadres d'origine
  (`DeoptFrame` : méthode, pc, receveur, cases, pile ; chaque valeur par une source `#self`,
  `#(#slot k)`, `#(#stack k)`, `#(#const v)` lue dans l'activation optimisée). **Le cadre le plus
  extérieur reprend le contexte optimisé en place** (même identité : les closures déjà créées,
  dont il est le contexte englobant, voient la suite ; les retours non locaux arrivent à la bonne
  maison) : d'où la règle au liage, cadre de la version optimisée au moins aussi grand que celui de
  l'originale (temporaires + pile). Les cadres inlinés sont des contextes nouveaux, chaînés. La
  primitive vérifie chaque cadre avant de toucher à quoi que ce soit : méthode vérifiée et gelée
  (revérifiée : une méthode à bytecodes réservés est refusée), receveur instance de sa classe, pc au
  début d'une instruction atteinte, pile de la profondeur que le vérificateur y calcule ; un cadre
  « dans un envoi » (les extérieurs, et le plus intérieur sous un contexte au-dessus) a son pc juste
  après une instruction d'envoi et une valeur de moins (la valeur de retour à venir) ; contexte dans
  la chaîne active quand on reprend. Une activation arrêtée dans un envoi se désoptimise par le
  parcours de la pile (`Deoptimizer class>>deoptimizeChainFrom:`, `deoptimizeActiveStack`) d'après
  la carte (`DeoptMap`, littéral de la méthode optimisée : pc de reprise → point) ; une activation
  optimisée au sommet d'un processus suspendu reste (pas de contexte au-dessus, elle se désoptimisera
  à son point suivant ; le débogueur viendra à l'étape 8). Lecteur de bytecodes
  (`StBytecodeReader` : instructions, profondeur à chaque pc comme le vérificateur, pc atteints) ;
  `delta:y:` remonté de `StAssembler` à `StBytecodes`. Cliquets : `primitiveMethods` 313 → 314,
  `serviceMethods` 768 → 769 (`Deoptimizer class>>deoptimize:above:at:`, seul endroit qui nomme le
  miroir racine). Tests (`tests/sunit/deoptimization.st`) : **oracle** sur onze méthodes (boucles,
  conditions, valeurs en attente sur la pile entre deux envois, cascade, closures, retour non local,
  `on:do:`, `ensure:`, variables d'instance, `Processor yield` dans deux processus qui se cèdent la
  main) : pour chaque instruction atteinte, une version qui désoptimise juste avant (cadre identique)
  rend le même résultat que l'originale ; deux cadres reconstruits depuis une méthode à corps inliné
  (l'appelé voit l'appelant reconstruit, arrêté dans son envoi) ; activation arrêtée dans un envoi
  désoptimisée par le parcours de la pile ; refus (pc au milieu d'une instruction, mauvaise
  profondeur, cases au mauvais nombre, autre méthode, receveur d'une autre classe, méthode non
  vérifiée, contexte mort, miroir atténué) ; sous les variantes du GC, du JIT et du compilateur
  Smalltalk. Bancs inchangés.

- Étape 5 (#54), **optimiseur** (`Optimizer`, `85-optimizer.st`) et son déclenchement.
  *Déclenchement* : `activate!` et `stjit-activate!` échantillonnent une activation de méthode
  traduite sur `opt-threshold` (`st --st-opt n`, `ST_OPT_THRESHOLD=n` des harnais ; 0 = coupé, le
  défaut partout : le seul coût est un test) ; une traduction échantillonnée 4 fois (1 au seuil 1)
  entre une fois dans la file (`opt-queue`, racine) et le sémaphore de l'optimiseur est signalé ;
  `StructureMirror>>optimizerControl:` (359) règle le sémaphore ou le seuil et rend la méthode
  suivante. Le processus de l'optimiseur est à la priorité 7 : à une priorité basse, un calcul qui
  ne rend jamais la main n'était jamais optimisé (un seul fil, pas de compilation à côté). *Inlining*
  sur un niveau, guidé par le profil (sites vers 1 ou 2 classes, méthode trouvée courte : 40 octets,
  sans bloc, sans primitive autre qu'un retour rapide, sans `super` ni `thisContext`) : receveur et
  arguments dans des temporaires neufs, une garde `TEST_CLASS` par classe, corps recopié (self et
  variables d'instance par `PUSH_IVAR_OF`/`STORE_IVAR_OF`, temporaires remis à nil, retours = sauts),
  l'envoi normal si aucune garde ne passe ; la méthode optimisée garde les cases et la pile de
  l'originale aux positions de l'originale (désoptimisation par cadre identique). *Invalidation*,
  trois chemins : (1) au retour d'un envoi — la version défaite reçoit le jitState -1 ; `ctx-cache!`
  piège son activation qui redevient active (`opt-dead-trap`) ; si sa carte (`DeoptMap`, dernier
  littéral, pc dans un Array lu par le runtime) a un point à ce pc, `Context>>deoptimize` ; un point
  par envoi de l'originale (cadre identique) et par envoi d'un corps inliné (deux cadres : l'originale
  arrêtée dans l'envoi du site, et l'appelée) ; (2) aux sauts arrière, un contrôle `PUSH_GLOBAL
  cellule / JUMP_TRUE` (cellule Association de clé l'originale, mise à false par le runtime quand le
  lien est défait) pour une boucle sans envoi qui reste ; (3) le parcours de la pile. Les contrôles
  après chaque envoi de la première version (un par envoi) rendaient la traduction plus lente que
  l'originale : remplacés par le piège (1), qui ne coûte rien tant que la version vit. *JIT des
  méthodes* : les blocs de la traduction étaient un `cond` qui repartait du début à chaque passage
  d'un bloc au suivant (coût proportionnel au rang du bloc) ; ils se suivent maintenant dans l'ordre,
  chacun gardé par un test du pc, et seuls les sauts arrière repassent par le début : bancs au seuil
  par défaut −1 à −18 % (icons −18 %, cells −5,7 %, dictionary −5,5 %, decorations −4,2 %, windowmove
  −4 %), référence mise à jour ; `stjit-send!` rend la main au retour dans une méthode qui n'est plus
  traduite (version défaite). *Mesures* : une boucle `s + (p dot: p) + p x` (dot: inliné) passe de
  1 899 à 1 276 instructions par tour (−33 %) ; mais une optimisation coûte ≈ 4 millions
  d'instructions (lecteur de bytecodes, émission, vérification : le Smalltalk de cette VM coûte des
  centaines d'instructions par opération ; tableaux plutôt que dictionnaires, cadres identiques sans
  tableau de sources, borne de la pile sans relecture : 15,6 → 4,1 millions), et sur les bancs (courts,
  le code chaud est surtout dans des blocs, que l'étape 6 traitera) l'optimiseur au seuil 1000 coûte
  plus qu'il ne rapporte (cells +3 %, windowmove +4 %, ocollection −3 %) : il reste **coupé par
  défaut**. Pas de réoptimisation d'une méthode défaite (sa traduction ne revient pas dans la file).
  Tests : `tests/sunit/optimizer.st` (sites monomorphes, deux classes et garde qui retombe sur
  l'envoi, `SEND_SPECIAL`, temporaires et écritures de l'appelée, redéfinition par un envoi qui
  reste, par un envoi d'un corps inliné, par un autre processus pendant une boucle, parcours de la
  pile, refus, file du runtime) sous les variantes ; variante de la CI `ST_OPT_THRESHOLD=1
  ST_JIT_THRESHOLD=1` (`variantes.yml`) ; `bench/run.sh` : `BENCH_ST_OPT=n`. Cliquets :
  `primitiveMethods` 314 → 315, `stateClassVariables` 21 → 22 (`Optimizer State`).

- Étape 6 (#55), **blocs et itérateurs inlinés**. L'émetteur de l'optimiseur travaille par
  **portées** (`OptScope` : la méthode optimisée, une appelée inlinée ou un bloc inliné ; parent et
  site, base de pile physique, portée créatrice d'un bloc, case de self et sa classe exacte, case
  physique de chaque case d'origine) et suit des **marques de pile** : un bloc littéral inliné
  (`OptClosure`) garde une case à nil à sa place (pile physique identique à celle des méthodes
  d'origine : profondeur = base de la portée + profondeur dans sa méthode), self d'une appelée porte
  sa classe exacte. Un site du profil dont les derniers arguments sont des `PUSH_BLOCK` juste avant
  l'envoi inline l'appelée avec ses blocs (l'envoi de repli recrée les fermetures) ; dans une portée
  inlinée, `value…` à un bloc marqué devient son corps (arguments et temporaires dans des cases
  neuves remises à nil, `self` et variables extérieures ceux de la portée créatrice, `PUSH_OUTER d`
  résolu sur la chaîne des portées), un envoi à self d'une appelée qui passe un bloc marqué est
  inliné sans garde (classe exacte). Retours : `^` d'un bloc de la méthode = `RETURN_TOP` ; vers une
  appelée (`^e` du bloc de `detect:ifNone:`) = saut à sa fin, la valeur descendue à la place du
  receveur (case de passage). Un bloc marqué qui serait lu par autre chose (envoi qui reste, rangé,
  rendu, dupliqué, chemins qui ne s'accordent pas à une jonction) **s'échappe** : `OptimizerBail`,
  le site est retiré et l'émission recommence sans lui. *Désoptimisation* : un point par envoi de
  chaque portée décrit un cadre par portée de la chaîne (chacun arrêté dans l'envoi du site de la
  suivante) ; un cadre de bloc porte l'indice du cadre de son contexte englobant, une case ou une
  valeur de pile qui tenait un bloc inliné devient `#(#closure méthode indice)` → `DeoptClosure` ; la
  primitive 358 accepte ces cadres (méthode de bloc littérale de la méthode du cadre englobant, même
  receveur, profondeur calculée avec la chaîne des cases des englobants comme `vf-blocks-ok?`) et
  recrée les `BlockClosure` une fois tous les contextes faits. Les contrôles aux sauts arrière des
  boucles inlinées (`do:`) désoptimisent de même. *Mesures* (instructions par appel, collection de
  10 éléments, `--st-jit 1`) : `do:` 16 930 → 7 178, `inject:into:` 27 258 → 7 611, `select:`
  48 201 → 28 620, `collect:` 19 664 → 10 101, `detect:ifNone:` 24 320 → 6 860, `keysAndValuesDo:`
  16 995 → 6 870. Sur les bancs (courts), le coût de l'optimiseur (≈ 4 millions d'instructions par
  méthode) domine toujours (windowmove +10 % au seuil 1000) : coupé par défaut ; référence des bancs
  inchangée. Tests : `tests/sunit/optimizerblocks.st` (six itérateurs, temporaires de bloc neufs à
  chaque tour, `^` depuis la boucle, variable partagée de `to:do:`, bloc qui s'échappe, itérateur
  qui garde le bloc, désoptimisation au retour d'un envoi du bloc dans `do:`, `inject:into:`,
  `detect:ifNone:`, `select:`, parcours de la pile depuis un bloc de `do:` et d'`inject:into:` (cadres
  bloc, `do:`, bloc, `inject:into:`)) sous les variantes, et la variante de l'optimiseur au seuil 1
  sur un ensemble ciblé de programmes et de suites.

- Étape 7 (#56), **arithmétique et accès après les gardes**. Un `+` sans contrôle d'étiquette sur
  une valeur qui ne serait pas un SmallInteger forgerait un pointeur : le vérificateur ne peut pas
  prouver les intervalles d'un optimiseur, donc rien n'est retiré qui garde la mémoire. Ce qui coûte
  dans la traduction, ce sont les **points de reprise** : chaque `SEND_ARITH` peut envoyer, la
  traduction est coupée après lui (pile écrite, `ip-pc`, entrée testée). Opcode `INT_ARITH` (33, `lit
  k` comme `SEND_ARITH`, méthodes optimisées seulement) : même effet, chemin rapide en ligne et repli
  exact, mais traduit **sans point de reprise** — le repli écrit la pile et envoie par
  l'interpréteur (`stjit-int-slow!`), la traduction rend la main et `op-h-jit` interprète jusqu'à
  l'entrée suivante ; une comparaison suivie d'un saut conditionnel garde la fusion (reprise au
  saut). L'optimiseur émet `INT_ARITH` (+, -, comparaisons) quand les deux opérandes sont des
  **entiers attendus** (marque `#int` de la pile) : littéral SmallInteger, temporaire « entier » de
  la portée (analyse insensible au flot, point fixe : temporaires qui ne reçoivent qu'un littéral
  entier, un temporaire entier, + ou - de deux entiers, le résultat de `size`, jamais écrits par un
  bloc), résultat de `size`. Une erreur d'analyse ne coûte que le repli. `PUSH_IVAR_OF` traduit en
  ligne (objet de pointeurs assez grand, sinon `opt-ivar-at`) au lieu d'un appel. Pas fait : `at:`
  borné une seule fois (le JIT des méthodes garde son chemin en ligne avec verdict `sp-cache`).
  *Mesures* (instructions par appel, après l'étape 6) : `do:` sur Array 6 294 → 6 238, sur
  OrderedCollection 7 178 → 7 067, `inject:into:` 7 611 → 7 500, `detect:ifNone:` 6 860 → 6 764,
  `keysAndValuesDo:` 6 870 → 6 814 (1 à 2 % : les activations et les envois restants dominent).
  Fuzz : `tests/sunit/optimizerfuzz.st`, 36 méthodes tirées au hasard (graine fixe : itérateurs et
  blocs, compteurs, `at:` aux index limites, arithmétique aux bornes de SmallInteger, `^` depuis un
  bloc, variables d'instance d'un autre objet) sur 13 entrées aux bornes (collections vides,
  `SmallInteger maxVal`/`minVal`, nil, chaîne…), résultat ou classe de l'erreur identiques avant et
  après optimisation ; six autres graines à 60 méthodes essayées sans écart. Test d'`INT_ARITH` dont
  le repli donne les grands entiers (doublement au-delà de `maxVal`). `deoptimization.st` : la liste
  des liens du test aux processus préemptés est protégée (deux processus y ajoutaient en même temps).

- Étape 8 (#57), **outils et mémoire du code bornée**. Rapport `Smalltalk optimizer`
  (`OptimizerReport`, d'après `StructureMirror>>optimizerControl: #report` : liens faits, défaits,
  vivants, désoptimisations, mises en file, seuil, originales liées ; plus les comptes de
  l'optimiseur, dont `#exhausted`). Débogueur : `Exception>>debugFrames` et `Debugger>>framesFrom:`
  désoptimisent la chaîne (`Deoptimizer deoptimizeChainFrom:`) avant de la montrer ; une activation
  optimisée au sommet d'un processus suspendu reste (elle se désoptimise à son prochain point).
  Profileur : la carte (`DeoptMap`) porte une table `origins` (triplets pc optimisé, portée, pc
  d'origine, notés à l'émission de chaque instruction d'origine) et `scopes` (méthode, portée parente
  dynamique, pc du site) ; `prof-push-frames!` remplace le cadre d'une version optimisée par la chaîne
  des méthodes d'origine (`opt-prof-frames!`, classe de la carte notée au premier lien, racine du GC).
  Réoptimisation : un lien défait remet l'originale en état d'entrer dans la file (compteur
  d'échantillons remis à zéro) ; l'optimiseur compte les optimisations par classe et sélecteur et
  s'arrête à 4 (`MaxOptimizations` : chaque version traduite laisse ≈ 1 700 instructions de code et sa
  mémoire Lisp, jamais rendues). Pas de variable `ST_OPT=0` à part : le seuil 0 coupe déjà (défaut).
  *Correction de l'étape 5* : les blocs enchaînés du JIT des méthodes n'avaient plus de fenêtre
  d'interruption qu'aux sauts arrière, les échantillons du profileur ne tombaient plus sur les lignes
  d'une méthode sans boucle (`95-profile-viewer` sous `ST_JIT_THRESHOLD=1`, job `jit` bloquant) ; une
  fenêtre entre deux blocs, seulement quand `prof-on` (pile écrite, caches relus, changement de
  processus → rend la main). Tests : rapport et borne (`optimizer.st`), profileur et débogueur sur un
  itérateur inliné (`optimizerblocks.st`), boucle de réoptimisations qui ne consomme plus après la
  borne (`lispmemory.st` : ≤ 256 octets Lisp et ≤ 256 instructions de code par tour, contre ≈ 1 700
  sans la borne) ; les assistants des tests oublient les comptes (`Optimizer forget:`).

- Étape 9 (#58), **primitives d'accélération : mesurées, aucune retirée**. Banc
  `bench/realtime/fallbacks.st` : pour chaque primitive sans autorité dont le repli fait le même
  calcul, une copie de la méthode sans la primitive (compilée en mémoire), chauffée puis optimisée,
  comparée à la primitive. Résultats au JIT des méthodes de seuil 1 (instructions par appel par
  `perform:withArguments:`, ≈ 2 500 d'appel compris ; primitive / repli / repli optimisé) :
  `primCommonSuffix:` (200 octets) 8 277 / 235 713 / refusé ; `primCommonPrefix:` 6 643 / 189 290 /
  refusé ; `primCount:from:to:` 5 955 / 80 391 / refusé ; `primSpan:mask:from:to:` 6 860 / 140 243 /
  refusé ; `primSymbolFrom:to:` 2 812 / 8 558 / refusé ; `indexOfSubstringIgnoringCase:` 12 236 /
  18 588 / 17 562 ; `hexToBytes` (64) 4 713 / 251 095 / refusé ; `printString:` 12345 2 555 / 63 354 /
  58 049, 2^62 5 142 / 10 611 / 10 793, 100! 29 522 / 34 979 / 38 786 ; `readFrom:radix:` (9
  chiffres) 3 017 / 47 900 / 38 317, (158) 33 868 / 2 323 121 / 2 197 023 ; `primAllStringsMax:` (20)
  2 922 / 58 381 / 19 741 ; `primReplaceFrom:to:with:startingAt:` (100) 3 214 / 56 469 / refusé ;
  `primDigitDivide:negative:` 100!/30! 17 114 / 63 765 / 59 787 ; `primDigitMultiply:negative:`
  9 860 / 58 321 / 31 391. *Pourquoi* : les replis sont des boucles d'accès aux octets
  (`basicAt:`, comparaisons, arithmétique) ; l'optimiseur inline des envois et des blocs, il ne retire
  ni les contrôles d'étiquette ni les bornes (étape 7 : la mémoire reste gardée), donc le coût par
  octet reste celui de l'étage 2. Les microsecondes (même banc, binaire `st`) sont dominées par le
  compteur (`Lisp evaluate:`) et la traduction des versions optimisées pendant la mesure : pas
  utilisables à cette échelle. *Décision* : aucune primitive retirée (le plus proche,
  `printString:` d'un grand entier, coûte +20 %, et la même primitive sert les petits entiers, ×25) ;
  l'optimiseur reste coupé par défaut (son coût, ≈ 4 M d'instructions par méthode, et les bancs de
  l'étape 5). Ce qui manquerait pour en retirer : des boucles sur des octets dont les bornes sont
  prouvées une fois (accès sans contrôle par élément, vérifiable par le vérificateur), ce que le
  vérificateur ne sait pas prouver aujourd'hui.

- Correctif de la PR #61 : les **profils des envois** (étape 1) étaient tenus pour chaque traduction,
  optimiseur coupé ou non. Chaque traduction allouait un Array du tas jamais rendu, ce qui changeait
  le rythme et la mémoire :
  - `tests/tui.rs` `code_navigation_from_an_editor_placed_in_a_vat` : la fenêtre des senders arrivait
    après Ctrl-Q ;
  - `88-vatquota` sous `ST_JIT_THRESHOLD=1` : la garde mémoire, qui parcourt le tas, n'arrêtait plus
    le vat à temps ;
  - `89-replica` : empreintes de deux conteneurs différentes.

  Désormais, les profils ne sont tenus que si l'optimiseur peut s'en servir (`stjit-profiling` :
  seuil non nul, ou `Optimizer profileSends`, appelé en tête des suites qui lisent
  `sendProfile`). Un conteneur repart sans optimiseur ni profils (`vmw-child-reset!`) : les versions
  liées par l'hôte continuent de servir, mais la mémoire d'un conteneur ne dépend plus du rythme du
  JIT. Trouvé par bisection : les trois échecs viennent de cd947c5.

## Optimiseur rentable (épique #69 : actif par défaut, puis moins de primitives)

Suite de l'épique #60. Étapes : issues #62 à #68.

- Étape 0 (#62), **mesure** (2026-12-13). Instructions de la VM, binaire `st`, image sans les caches
  de l'écran natif (`ST_NO_WARMUP=1`), compteur `(instr-count)` hors profileur (le profileur en mode
  comptage triple le coût de l'optimiseur et remplit la file avec ses propres méthodes).

  *Bancs selon le seuil de l'optimiseur* (`BENCH_ST_OPT=n ./bench/run.sh`, JIT des méthodes au seuil
  par défaut ; écart par unité au seuil 0, identique à la référence) :

  | banc | seuil 1 | 100 | 1000 |
  |---|---|---|---|
  | compile | +23,0 % | +19,2 % | +16,1 % |
  | windowmove | +27,9 % | +13,2 % | +2,7 % |
  | ocollection | +13,8 % | +3,3 % | +3,4 % |
  | dbtree | +3,2 % | +2,8 % | +2,1 % |
  | numbers | +31,2 % | +25,1 % | 0 |
  | cells | +17,8 % | +15,4 % | +0,4 % |
  | pixels | +92,6 % | +0,6 % | +0,2 % |
  | composite | +0,6 % | −6,8 % | −6,5 % |
  | edge | +23,1 % | −0,2 % | −2,2 % |

  Les autres bancs restent sous +1 % au seuil 1000 (jusqu'à +50 % au seuil 1). Le seuil 10000 n'a pas
  été mesuré (balayage de tous les bancs trop long : ≈ 10 minutes par seuil ; les balayages suivants
  se feront sur un sous-ensemble).

  *Coût de l'optimiseur* (méthodes de la file après un banc, phase par phase) : au seuil 1000 la file
  est courte (windowmove 23 méthodes, decorations et cells 7, ocollection 4, compile 3) et presque
  toutes sont **refusées faute de site inlinable** (`chooseSites` vide) après une analyse de 0,3 à
  0,7 million d'instructions ; windowmove : 21 sur 23, une seule optimisée (`Rect>>intersect:`). Une
  méthode optimisée coûte, au JIT des méthodes de seuil 1, de 1,6 à 36 millions d'instructions
  (`Form>>bounds`, 15 octets : 2,3 M ; `Rect>>intersect:`, 166 octets : 15 M ;
  `Rasterizer class>>row:base:w:xa:xb:d:`, 399 octets : 36 M), soit ≈ 25 000 instructions par octet de
  bytecode pour le choix des sites et ≈ 60 000 pour l'émission ; le lien (vérification comprise) est
  négligeable. Au seuil par défaut du JIT des méthodes, le double : le code de l'optimiseur, rarement
  chaud, est surtout interprété (13 à 27 M). Profil échantillonné de `Rect>>intersect:` : émission
  68 % (portées 43 %, analyse des entiers `intSlotsOf:` 23 % dont `removeOuterStoresOf:` 12 %), choix
  des sites 30 % (`blockArgumentsAt:count:` 14 % : parcourt toutes les instructions pour chaque site) ;
  `StBytecodeReader on:` refait pour la même méthode par plusieurs analyses : ≈ 25 % en tout ; les
  dictionnaires indexés par pc (`Dictionary>>at:put:` d'un entier ≈ 9 000 instructions, `at:` ≈ 3 400)
  et `OrderedCollection>>add:` (≈ 1 100, surtout l'envoi) pèsent dans tout.

  *Code traduit* (instructions par tour de boucle, JIT des méthodes au seuil 1 ; histogramme des
  opcodes de la VM, essai non gardé) : boucle `to:do:` vide 150 ; une affectation de temporaire ou de
  variable d'instance +8 ; `s := s + i` +49 ; `at:` +157 ; envoi vers un retour rapide +249 ; envoi
  vers une méthode courte (activation et retour) +845 ; `value:` d'un bloc +1 000. Dans la boucle vide,
  ≈ la moitié est la machine à états : chaque saut arrière repasse par le début de la fonction, relit
  `c`/`l`/`s`, compare `ip-pc` à chaque bloc qui précède (8 comparaisons et sauts, ≈ 40 instructions),
  ouvre la fenêtre d'interruption et teste `prof-on` deux fois ; le reste est le travail (comparaison,
  incrément, écritures du contexte). Les accès au contexte (temporaires, pile) ne coûtent que ≈ 8
  instructions chacun.

  *Décision* : ordre revu.
  1. **Étape 1 (#63) d'abord** : la cause principale. Refuser tôt et pour pas cher (pas de site à
     1-2 classes dans le profil : refus avant tout lecteur de bytecodes), un lecteur par méthode gardé,
     `blockArgumentsAt:count:` linéaire, tableaux indexés par pc au lieu de dictionnaires, puis le
     choix des méthodes (gain estimé) et un seuil par défaut.
  2. **Étape 2 (#64) réorientée** : garder les temporaires dans des locaux ne rapporterait que
     quelques instructions par accès ; ce qui coûte dans le code traduit, c'est le retour au début de
     la machine à états à chaque saut arrière (≈ 70 des 150 instructions d'un tour de boucle) et le
     coût d'un envoi avec activation (≈ 850). L'étape devient : sauts arrière directs vers leur bloc,
     écritures d'`ip-pc`/`ip-sp` seulement aux points où le runtime les lit, puis le chemin
     d'activation des méthodes traduites.
  3. Étape 5 (#67, inlining plus large) avant l'étape 4 (#66) : les envois restants dominent.
  4. Étape 3 (#65) pour les primitives, inchangée.

- Étape 1 (#63), **coût de l'optimiseur, actif par défaut** (2026-12-13).
  *Coût* (banc de mise au point : les 35 méthodes d'une file de windowmove, versions construites sans
  lien au JIT des méthodes de seuil 1, sorties comparées par empreinte : identiques à chaque étape) :
  120 → 80 millions d'instructions (−33 %) : un lecteur de bytecodes par méthode et par optimisation
  (`readerFor:`, gardé pour les essais repris après `OptimizerBail`, les appelées, les blocs et les
  analyses), cases entières mémorisées par méthode (`intSlotsFor:`), cibles de sauts et rang par pc
  dans le lecteur (`isTarget:`, `indexAt:` : `blockArgumentsAt:count:` devient linéaire), effet sur la
  pile et valeurs lues calculés une fois par instruction (cases 5 et 6 des instructions du lecteur ;
  `consumes:y:` passe à `StBytecodes`), sites et blocs passés en tableaux indexés par pc, jonctions
  d'une portée en tableau, table des origines du profileur sans trois `add:` par instruction. **Refus
  pour pas cher** : sans site à une ou deux classes dans le profil, refus avant tout lecteur (0,7 →
  0,2 million d'instructions au seuil par défaut du JIT, 0,01 au seuil 1) ; c'est le cas de la plupart
  des méthodes de la file.
  *Version traduite tout de suite* : une version liée était une méthode neuve, interprétée jusqu'au
  seuil du JIT (10 000 entrées) alors que l'originale, chaude, était traduite : ocollection perdait
  3,8 % au lien (`OrderedCollection>>removeFirst` optimisée : 2 678 instructions par appel contre 3 276,
  mais interprétée). `opt-link!` met le compte du JIT de la version à 1 : traduite à sa première
  entrée. ocollection : +4,7 % → +1,4 % au seuil 10000, +1,2 % → −1,3 % au seuil 1000.
  *Essai non gardé* : traduire d'avance le code de l'optimiseur (compte du JIT à 1 pour ses méthodes,
  par la primitive de contrôle) : ocollection −1,4 point mais dbtree +4 et compile +1, les traductions
  coûtent plus que quelques passages interprétés sur des bancs courts.
  *Seuil par défaut* : 10000 (bancs sauf gc et gcpause, écart par unité à l'optimiseur coupé) : tous
  sous +1,4 % (ocollection), composite −9,2 %, edge −2,3 % ; au seuil 1000, compile +5,2 % (+16 %
  avant l'étape) et windowmove +3,5 %. **Actif par défaut dans le binaire `st`** (`--st-opt 10000`) ;
  coupé dans les harnais (rythme des tests inchangé ; la variante de la CI reste au seuil 1) et dans la
  page (pas de JIT des méthodes) ; référence des bancs refaite avec l'optimiseur (`BENCH_ST_OPT=0` le
  coupe). Ce qui reste cher : une optimisation coûte encore ≈ 130 000 instructions par octet de bytecode
  au seuil par défaut du JIT (`removeFirst`, 77 octets : 8,5 M ; lecture des bytecodes ≈ 25 %, émission
  ≈ 50 %) : le coût par opération du Smalltalk, plus des pertes algorithmiques. Le choix par gain estimé
  n'a pas été fait : le seuil suffit sur les bancs, à revoir avec l'inlining plus large (étape 5).
  Tests : `optimizer.st`, cliquets `testOptimizationCostRatchet` (version de `loop:n:` ≤ 15 M ; 11,2 M
  mesurés, 17 avant) et `testRefusalWithoutSiteIsCheap` (≤ 0,4 M) ; suites de l'optimiseur, de la
  désoptimisation et `lispmemory.st` sous `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` et `ST_GC_STEP` ;
  tests qui lancent le binaire (`bootstrap`, `chat`, `extensions`, `image`, `lispdebug`, `odb`,
  `profiler`).

- Étape 2 (#64), **boucles et envois moins chers dans le code traduit** (2026-12-13). Mesures au JIT
  de seuil 1 (`ops.st` de l'étape 0, instructions par tour) : boucle vide 150 → 127, accès à une
  temporaire 158 → 135, envoi vers un accesseur 399 → 231, envoi avec activation 1 003 → 1 001 (le
  gain du pc local et de `m-jit`, −37, est repris par la garde de l'accesseur, voir plus bas). Bancs au seuil par
  défaut, contre la référence de l'étape 1 : tous plus rapides, de −0,7 % (dbcodec) à −6,9 %
  (ocollection), windowmove −6,7 %, composite −6,3 %, pixels −6,1 %, icons −6,1 %, cells −3,7 %.
  *Régions des boucles* : un saut arrière qui finit un bloc devient une boucle Lisp autour des blocs de
  sa cible à lui (régions disjointes ou emboîtées, sinon le saut repasse par le début comme avant) ;
  il y revient directement, après la fenêtre d'interruption. Seul : −3 instructions par tour (le retour
  au début coûtait peu) ; le gain vient du reste.
  *pc local* : les blocs testent un local `pc` au lieu de la globale `ip-pc` (lecture d'un local :
  une instruction de moins) ; `ip-pc` est écrit aux fenêtres (fin de tour, fin de région, profil), aux
  sorties, aux envois (passé en argument, comme avant) et sur les chemins d'échec fatals ; `ip-sp`
  seulement par les sauts arrière (un saut en avant reste dans le tour : le bloc visé suit ; les deux
  cibles d'un saut conditionnel ont la même profondeur) ; `p` (un bloc a tourné) posé une fois par tour
  au lieu d'à chaque bloc ; pas de second test du pc pour un bloc sans point de reprise ; à la fin
  d'une région, les caches `c`, `l`, `s` ne sont plus relus : une collecte pendant la fenêtre fait
  rendre la main (`gc-moves` comparé à celui du début du tour, `g`).
  *`m-jit` plié* : défini dans `31-stjit.lisp`, il était lu comme une variable (du code exécuté au
  niveau principal plus tôt pouvait le lire avant son `define`) : chaque `(oop-at m m-jit)` faisait
  lecture, addition et multiplication, à chaque activation et dans `ctx-cache!`. Défini avec les
  autres champs dans `20-bytecode.lisp` : −20 instructions par envoi avec activation.
  *Accesseurs sur place* : un envoi sans argument dont le cache en ligne (cellule valable, même classe,
  même entrée) désigne une méthode rapide `^ivar` lit le champ dans le code traduit, sans `stjit-send!`
  ni `quick!` ; gardes de SEND_SPECIAL (`prof-counting`, `step-proc`, `fwd-live`). Les gardes sont
  dans l'ordre qui fait échouer vite un envoi ordinaire (époque, puis genre de la méthode) : il paie
  encore ≈ 35 instructions, contre ≈ 145 gagnées par accesseur ; les bancs tranchent (tous plus
  rapides).
  *Pas fait* : l'activation et le retour restent ceux du runtime (`stjit-activate!` ≈ 230 instructions,
  `stjit-send!` ≈ 185, `ctx-alloc`, `ctx-recycle!`, `do-return!`, `ctx-cache!` ≈ 70 chacun) : chaque
  part est petite et nécessaire tant que les contextes sont ceux de l'interpréteur ; moins cher
  demanderait des cadres non matérialisés, hors de cette étape. La boucle vide reste au-dessus de 90 :
  les gardes de blocs (tests du pc) coûtent tant que les blocs sont enchaînés par une machine à états.
  Tests : `43-stjit.st` (accesseur sur un site polymorphe avec méthode ordinaire et SmallInteger,
  accesseur redéfini, objet transféré ; aussi sous `ST_GC_VERIFY`, `ST_GC_STEP`,
  `STL_COMPILER=smalltalk`), programmes Smalltalk et du runtime au JIT de seuil 1 (avant les
  accesseurs), suites de l'optimiseur, de la désoptimisation et `lispmemory.st` sous
  `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`.
  *Aussi* : `rpc.st` dépassait parfois son délai sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` (variantes de
  la PR #92) : le sémaphore du gestionnaire de test était créé paresseusement par deux processus ;
  préempté entre le test de nil et l'affectation, le traitement de `'slow'` installait un second
  sémaphore et l'attendait sans fin (reproduit en forçant un `Processor yield` à cet endroit). Créé
  dans `new`.

- Étape 5 (#67), première partie : **sites à quatre classes, inlining sur plusieurs niveaux**
  (2026-12-13). *Quatre classes* : un site du profil est inliné jusqu'à `MaxSiteClasses` (4, ce que
  le profil garde ; au-delà, mégamorphe) au lieu de deux. *Plusieurs niveaux* : dans une appelée ou un
  bloc inlinés, un envoi sans bloc inliné en argument est inliné (`emitNested:in:depth:`) : à `self`
  (classe exacte), l'appelée sans garde ; sinon d'après le profil de la traduction de la méthode de la
  portée (`profiledClassesOf:at:`, lu une fois par méthode), une garde par classe comme à la racine
  (`emitNestedSite:in:depth:callees:`). Bornes : profondeur des portées (`MaxScopeDepth`, envoi
  ordinaire au-delà, plus d'abandon du site), octets des appelées ainsi inlinées
  (`MaxNestedBytes`, 300 par optimisation) ; un site de la racine dont le code dépasse
  `MaxCodeBytes` est retiré (essai repris sans lui) au lieu de faire échouer toute l'optimisation.
  Une appelée qui n'est pas encore traduite n'a pas de profil : ses envois (sauf à `self`) restent
  ordinaires.
  *Mesures déterministes* (version construite à la main, JIT de seuil 1, instructions pour 1 000 tours,
  avant → après) : site d'une appelée (`dists:to:n:`, `q x` dans `dist:`) 3 295 → 1 134 (−66 %), envois
  à `self` d'une appelée (`norm2` : `self x abs + self y abs`) 3 147 → 812 (−74 %), site à quatre
  classes 5 239 → 3 086 (−41 %). Coût de l'optimiseur : cliquet `testOptimizationCostRatchet` tenu.
  *Bancs* : au seuil par défaut, aucun effet (±0,15 % ; référence inchangée) : sur ces bancs courts,
  l'optimiseur au seuil 10000 optimise presque rien. **Mesure trompeuse** : au régime établi
  (`--st-jit 1 --st-opt 1000`), les écarts semblaient mêlés (edge −8,7 %, composite +4,4 %, desktop
  +3,5 %) ; un témoin, l'optimiseur de l'étape 2 avec une méthode inutilisée en plus, donne composite
  +4,1 %, dbtree +2,4 %, edge −6,9 % : les méthodes optimisées dépendent de l'échantillonnage (une
  activation sur n), qui dépend du compte exact d'instructions ; tout changement du noyau les déplace.
  Ces bancs ne jugent donc pas un changement de l'optimiseur : mesurer des versions construites à la
  main (méthodes fixes).
  Tests (`optimizer.st`) : quatre classes et cinquième qui retombe sur l'envoi ; envois à `self` et
  site guidé par le profil d'une appelée (profondeur ≥ 3), redéfinition, garde de l'appelée qui
  retombe ; désoptimisation à travers quatre niveaux (`deep:` → `deeper:` → `tick` → `value:`, une
  méthode inlinée active redéfinie : son activation finit l'ancien code) ; sous les variantes du GC, du
  compilateur Smalltalk et `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`. Restent pour l'étape 5 :
  `ensure:` et `ifCurtailed:` inlinés, `^` dans un bloc inliné à plus d'un niveau.
- Étape 4 (#66) : **objets temporaires remplacés par des cases** (2026-12-13). Un `basicNew` inliné
  (appelée `Class>>basicNew` d'un receveur dont la métaclasse est exacte : `self` d'une appelée de
  classe, ou garde) d'une classe que `basicNew` instancie sans erreur (essayé une fois par classe)
  devient des cases remises à nil et une marque `OptObject` sur la pile de l'émetteur (classe, cases,
  site de la racine, numéro). La marque suit l'objet : `DUP` (cascades), arguments d'une appelée, `self`
  d'une appelée inlinée (`PUSH_IVAR`/`STORE_IVAR` deviennent `PUSH_TEMP`/`STORE_TEMP` de ses cases,
  `^self` rend la marque), retour d'une portée (`returnTo:depth:` descend la marque ; tous les retours
  d'une portée doivent rendre le même objet, `returnedMarkOf:`). Un envoi à l'objet inline l'appelée
  de sa classe sans garde (`emitObjectSend:in:depth:`), sinon il s'échappe. Tout autre usage (gardé dans
  une variable, passé à un envoi qui reste, rendu par la racine, jointure de flots) lève un abandon
  `escape:` qui porte le site : `build:` recommence sans remplacement pour ce site (`noVirtual`) avant
  d'en venir à retirer le site. *Gardes* : la suite d'un site gardé ne peut pas rejoindre l'envoi
  ordinaire avec un objet remplacé (`emitTrapIfVirtual:…`) : à une seule classe, la garde qui échoue
  est un piège (`Context>>deoptimizeUncommon` : désoptimisation à l'envoi, arguments relus dans leurs
  cases, version déliée ; la méthode d'origine voit l'autre classe, le profil la retient et la
  réoptimisation ne refait pas le même choix) ; à plusieurs, l'objet s'échappe. *Désoptimisation* :
  source `#(#object id classe sources)` dans `DeoptFrame`, recréée en Smalltalk (`basicNew`,
  `instVarAt:put:` ; pas de primitive nouvelle, le cadre reste vérifié par la primitive de
  désoptimisation), mémorisée par numéro pour la désoptimisation entière (même objet dans plusieurs
  cadres). *Interval* : `Number>>to:` est traduit avant que les profils ne soient tenus (noyau), donc
  sans profil ; une classe lue dans une globale (`Interval`) marque la pile et sert de profil à
  l'envoi qui la reçoit, sous une garde de sa métaclasse (une globale peut changer).
  *Mesures* (version construite à la main, JIT de seuil 1, instructions par tour) : constructeur
  `(P x: i y: 1) x` 2 476 → 429 (à l'étape 5 l'optimisation le ralentissait : 3 473), cascade
  `(P new x: i; y: 2; yourself) y` 2 657 → 467, `(i to: i + 2) do: [...]` 8 034 → 1 445 (4 058 sans
  remplacement). *Bancs* au seuil par défaut : inchangés à ±0,2 % sauf composite +3,2 %, dbcodec
  +1,5 %, ocollection +0,6 %. Cause cherchée : composite optimise une méthode de plus
  (`Rows>>removeFirst`, refusée faute d'avoir été échantillonnée avec l'étape 5) ; la version est
  la même et plus rapide (2 308 → 1 656 par appel), mais elle vient tard dans un banc court et son
  optimisation coûte plus qu'elle ne rend. L'échantillonnage s'est déplacé parce que le coût mesuré
  d'une construction a changé (4,57 → 4,72 M d'instructions) : ce n'est pas le code de l'étape 4 (mêmes
  appels à 30 près ; recompiler n'importe quelle méthode de l'optimiseur, ce qui jette leurs
  traductions, ramène 4,57 M), mais l'état des traductions venu de l'image. Même phénomène que le
  témoin de l'étape 5. En local, le banc isolé et les bancs en parallèle diffèrent pour une même
  version (composite 2 335 contre 2 250) : l'horloge réelle du binaire déplace aussi l'échantillonnage.
  Tests (`optimizerobjects.st`, 8) : constructeur, cascade et `Interval` remplacés (résultats égaux) ;
  objets qui s'échappent (gardé, passé à un bloc) : allocation gardée ; désoptimisation par
  redéfinition dans une appelée dont `self` est l'objet (objet recréé, suite exacte, version déliée) ;
  objet recréé une fois pour deux cadres (cascade de `bump:`) ; garde qui échoue (piège, version
  déliée, résultat juste) ; désoptimisation par le parcours de la pile pendant que l'`Interval` est des
  cases (le cadre de `do:` reprend avec `1 to: 3`) ; sous les variantes du GC, du compilateur
  Smalltalk et `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`. *Cliquets du coût de l'optimiseur*
  (`optimizer.st`) : une collecte finie avant la mesure (sous `ST_GC_STEP=200`, un marquage laissé par
  les tests d'avant faisait compter ses pas).

### #65 réorienté : boucles traduites sans machine à états (2026-12-18)

*Constat.* Retirer des primitives (but d'origine de #65) supposait des replis proches d'elles ; or un
tour de boucle traduite vide coûtait 138 instructions de la VM et `basicAt:` 160, dont le test de borne
n'est qu'une petite part : sortir les tests de borne des boucles n'aurait permis de retirer aucune
primitive. Le désassemblage de la boucle vide montrait où partait le temps : la machine à états (test
du pc par bloc, `q`, `prof-on`), les relectures du contexte (quatre instructions chacune), les copies
des opérandes dans des `let` (le compilateur Lisp ne propage pas les copies) et la fenêtre
d'interruption (18 instructions par tour : `ip-pc`, `ip-sp`, `sti`, `cli`, deux comparaisons).

*Fait* (`st/31-stjit.lisp`) :
- **Temporaires dans des locaux** (`tv<i>`) dans les méthodes à boucles (au plus 64 temporaires, ni
  bloc ni `thisContext`) : une temporaire est gardée dans une région quand elle y est lue plus que les
  envois ne coûtent à la relire (`3 × lectures > 4 × envois`) ; écrite aussi dans le contexte (la pile
  reste celle de l'interpréteur), relue après chaque appel du runtime (`sj-refresh!`).
- **Boucles structurées** : une région (saut arrière) dont le code est fait de séquences, de tests
  `ifTrue:`/`ifFalse:`, de `whileTrue:` emboîtés et de sorties devient
  `(let ((w<k> 1)) (while w<k> …))`, sans test du pc ; la machine à états reste pour l'entrée au
  milieu (reprise), les formes qu'elle ne reconnaît pas (texte rendu, sites rendus) et le profil
  (`prof-on` : boucle structurée laissée). Comparaison et saut conditionnel fusionnés (`v` vaut 0 ou 1),
  résultat arithmétique dans des registres `y<i>` (16), opérandes écrits sans `let` quand ce sont déjà
  des locaux ou des constantes (`b - 1` calculé à la traduction), sites des envois notés une fois par
  pc.
- **Sondage des interruptions à la HotSpot/V8** : instruction nouvelle de la VM `IrqWanted` (opcode 93,
  `(irq-wanted)` dans les deux compilateurs Lisp) : 1 si un vecteur géré est en attente, 0 sinon
  (seulement l'état de la VM : regarder aussi les signaux et notifications d'autres fils, comme
  `sti_cli_quiet`, rendait le compte d'instructions dépendant de leur rythme, ce que
  `88-parallel.st` voit au seuil 1 ; le chemin lent les met en attente à l'instruction suivante) ; elle sonde la touche d'interruption comme `Sti`. Les
  fenêtres des traductions (saut arrière structuré, région de la machine à états, fin de tour) ne
  font `ip-pc`, `ip-sp`, `sti`, `cli` et les comparaisons que si elle rend 1 : trois instructions par
  tour au lieu de 18. Les points de livraison ne changent pas de nature : une fin de tranche met
  `TICK` en attente au même compte d'instructions, la livraison se fait au sondage suivant. Le JIT
  natif la compile en un appel direct (`jit_irq_wanted`, `OFF_IRQ_WANTED`), sans l'interpréteur.

*Mesures* (instructions de la VM par tour, `--st-jit 1 --st-opt 0`) :

| Boucle | master | temporaires + structurées | + opérandes sans copie | + `irq-wanted` |
|---|---|---|---|---|
| vide `1 to: n do: [:k \| ]` | 138 | 83 | 68 | 52 |
| `basicAt:` | 298 | 232 | 217 | 201 |
| `basicAt:` + comparaison + compte | 367 | 270 | 254 | 238 |
| compte seul | 199 | 107 | 89 | 73 |

Replis des primitives (`bench/realtime/fallbacks.st`, `--st-jit 1`, instructions) : commonSuffix
233 132 → 190 778, count nl 72 927 → 46 618, replaceFrom 56 145 → 43 604, hexToBytes 220 949 →
218 146 ; les primitives : 7 869, 5 892, 3 134, 4 635. *Décision* : aucune primitive retirée, les
replis restent 8 à 47 fois plus chers.

*Cache global des méthodes à deux voies* (`mc-probe`, `mc-store!`, `st/10-object.lisp`) : le banc
strings ralentissait de 3,5 % sans rapport avec le code traduit ; le profil montrait 6 000 recherches
de méthode de plus (`lookup`, `class-own-method`, `mc-store!`), et une sonde, une case du cache réécrite
2 992 fois en une passe : deux couples (classe, sélecteur) envoyés tour à tour y tombaient et se
chassaient. Le cache était à correspondance directe ; les adresses viennent de ce que le noyau alloue
en se chargeant, et ce changement les a déplacées. Désormais un couple a deux cases (i et i ^ 1, même
taille) ; à l'écriture, l'entrée encore valable de la case i passe dans la voisine. strings revient
à +0,8 %.

*Bancs* (instructions par unité, contre `bench/baseline.txt`) : loop −14 %, composite −6,5 %,
ocollection −5,2 %, icons −4,8 %, gc −3,1 % ; aucun au-delà de +1,5 % (accessors +1,4 %, dbcodec,
desktop +1,5 %).

*Tests* : `irq_wanted_tells_whether_a_handled_interrupt_is_pending` (VM), encodage de tous les
opcodes, `tests/lc.rs` (même code octet pour octet), `tests/jit.rs`, lint ; programmes `43-stjit`
(dont le processus préempté dans une boucle traduite), `32`, `44`, `86`, `83-composite` et quatre
huitièmes des programmes sous `ST_JIT_THRESHOLD=1` (un aussi avec `ST_OPT_THRESHOLD=1`), `88-parallel` (déterminisme entre VM), suites
`optimizer`, `lispmemory` ; avec le cache à deux voies, `runtime_programs`, un huitième des programmes et
un autre sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`.

### #68 : démarrage à chaud et outil « Optimiseur » (2026-12-18)

*Démarrage à chaud* (`st/kernel/85-optimizer.st`) : l'image ne garde ni les liens ni les
traductions (`opt-before-image!`), donc ni les profils d'envois, tenus par les traductions dans la
mémoire Lisp. Avant l'écriture d'une image (`ImageWriter>>snapshotDuring:`, et pour l'image du
binaire `Platform class>>warmUpBinaryImage`), `Optimizer rememberForImage` note dans l'état de
l'optimiseur (objets du tas) chaque méthode optimisée avec les profils de l'originale et des
méthodes inlinées (portées de sa carte). Au démarrage (`Optimizer startAt:`, `ImageLoader
class>>installed:` quand l'optimiseur tourne), `warmStart` les réoptimise en tâche de fond
(priorité 3) : `optimize:profiles:` lit le profil gardé d'une méthode qui n'a pas encore de
traduction (`profileOf:`). Une méthode redéfinie depuis, ou déjà liée, est laissée ; la note est
consommée une fois.

*Événements et raisons* : `OptimizerEvent` (`Optimizer events`, les 200 derniers) pour chaque
version (`#optimized`, `#warm` : gardes de la racine, dépendances, version), refus (`#refused`, avec
la raison : méthode non acceptée, aucun site à inliner, rien d'inliné ou version trop grande,
chaque site abandonné), méthode épuisée et erreur. Une version défaite donne sa cause à
l'affichage (`undoneCause` : originale redéfinie ou retirée, sinon dépendance changée).

*Outil* (`st/kernel/99-optimizertool.st`, catégorie Développement) : rapport, méthodes notées pour
le démarrage à chaud, versions liées avec leurs gardes et l'arbre des portées inlinées (carte de la
version, `DeoptMap>>scopes`), versions défaites et leur cause, refus, épuisées, erreurs ; relu toutes
les 2 s. Le Browser suffixe « (optimisée) » une méthode qui a une version liée (`optimizedMark:`, par
la classe vivante du miroir ; aussi dans la liste de l'outil des tests, qui redéfinit
`selectorLabel:`).

*Tests* : `tests/stl/85-optimizerwarm.st` (version et gardes, refus et sa raison, texte de l'outil,
marque du Browser, image préservée écrite puis importée : méthode notée, réoptimisée d'après son
profil gardé alors qu'elle n'a plus de traduction, même résultat, puis redéfinie et sa cause, outil
ouvert dans un bureau), aussi sous `STL_COMPILER=smalltalk` ; cliquets `kernelunits`, `inventory`,
`typecoverage` ; suites de l'optimiseur, des images, `lispmemory`.

Corrections après la CI :

- **Initiale de l'outil.** L'outil prend l'initiale Q : K, Y et Z sont celles des outils que les tests du bureau enregistrent (`tests/tui.rs`).
- **Import d'une image préservée.** Il oublie maintenant la table des liens de l'optimiseur et les profils d'envois des traductions (`opt-after-import!`, `stjit-profiles-forget!`). Ces racines, « transitoires », n'étaient pas remplacées par l'import. Leurs Array, d'une classe Array de l'ancien monde, et les classes notées dans les profils gardaient tout l'ancien monde vivant, en usage normal aussi puisque l'optimiseur est actif par défaut. Sous `ST_GC_VERIFY=1`, ses contextes échappés passaient pour des gros objets jeunes : 277 « barrières manquantes » dans `85-optimizerwarm.st` après la réoptimisation.
- **`81-lowspacerunaway.st`.** Le programme vise 90 % du tas en octets vivants exacts (au lieu d'un pourcentage entier arrondi vers le bas). Sous un GC à petits pas (`ST_GC_STEP=200`, `ST_GC_VERIFY`), selon les programmes lancés avant, un cycle lent rend tous les déchets accumulés pendant lui : plus de 10 %, donc pas d'emballement compté. L'ancien tas se remplit alors entre deux cycles et une collecte mineure prend la réserve de secours (`gc-minor-room!`, niveau 4) avant le niveau 3 (instrumenté : compteur d'emballement à 0 pendant les 1 600 tours). Viser 85 ou 80 % aggravait le cas (plus de place, donc plus de déchets rendus par cycle). Une collecte explicite à chaque tour ne compte pas : seul le GC fait par l'allocation (et son repli) est du travail d'emballement. Le programme accepte donc l'une ou l'autre alerte, niveau 3 ou 4 : le GC ne collecte plus sans fin sans rien dire.
- **`99-sharedcalendar.st`.** Le programme attend que le second agenda ait rejoint la salle avant de le modifier. Les deux agendas partagent un répertoire, et le second lisait l'événement dans le fichier écrit par le premier avant d'avoir la version de la salle. Sa modification n'était alors pas envoyée. Le rythme changé par l'aiguillage des primitives l'a révélé.

## Code machine des régions gardé sur disque (épique #105, mise en route, 2026-12-14)
Suite du cache du runtime compilé (#129). Après lui, la mise en route des bancs courts reste la compilation des régions par Cranelift (fils `vm-jit-N` : allocation de registres ≈ 46 %, optimiseur ≈ 25 %, sélection et émission ≈ 15 %, construction de l'IR ≈ 2 % : garder l'IR ne servirait à rien). Garder le code machine évite tout ce travail.

Faisabilité vérifiée avant : recensement des relocations du code de chaque région que le JIT formerait depuis les fonctions du runtime Smalltalk (1 489 régions, 11 Mo) : **aucune**. Les aides (`jit_step`, `jit_sti_cli`, `jit_bulk`) sont appelées par des adresses lues dans `JitCtx`, les autres régions par la table des entrées, la mémoire de la VM par le contexte : le code ne dépend pas des adresses du processus (ASLR). `emit` ne garde de toute façon qu'un code sans relocation.

Fait (`src/vm/jit.rs`) : après le cache du processus, `compile_region` cherche la région dans le cache disque (même clé `(sig_hash, canon)`, instructions comparées en entier) et l'installe par `define_function_bytes` (le module gère la mémoire exécutable et la cohérence du cache d'instructions) ; une sonde (`PROBE_AT`) la prend aussi : la région sert dès ses premières entrées. Une région compilée est ajoutée au cache disque. `native_cache_open(dir, sel)` (empreinte : programme `st`, triple, options de Cranelift et de l'ISA, dont les extensions détectées du processeur, variables `VM_JIT_*`) et `native_cache_save()` (régions du lancement d'abord, 32 Mo de code au plus ; somme SHA-256 en tête ; fichier temporaire renommé ; compilations en cours non attendues : elles servent au lancement suivant). La CLI `st` l'ouvre avec le cache du runtime (pas avec `--no-image`, `ST_NO_NATIVE_CACHE=1` : sans), l'écrit en fin de lancement, garde les 3 fichiers les plus récents. Les harnais ne l'ouvrent pas (rien ne change pour eux ni pour la page web).

Mesures (même programme `st`, `perf stat`, cœurs fixés, médiane de 3, avec le cache rempli contre `ST_NO_NATIVE_CACHE=1`, JIT des méthodes coupé) :

| banc | cycles | instructions du processeur |
|---|---|---|
| fib | 774 M → 455 M (−41,2 %) | −62,5 % |
| grammar | 2 686 M → 1 101 M (−59,0 %) | −61,7 % |
| composite | 4 402 M → 2 233 M (−49,3 %) | −47,0 % |
| windowmove | 9 736 M → 6 312 M (−35,2 %) | −31,8 % |

Fichier pour `grammar` : 62 régions, 1,1 Mo. Sorties identiques avec et sans le cache (bancs ci-dessus, aussi avec le JIT des méthodes).

`bench/cycles.sh` fait un lancement non compté avant chaque mesure (cache rempli : il mesure le régime établi, sans la compilation des régions) ; `ST_NO_NATIVE_CACHE=1` pour la mesurer.

Tests : `tests/image.rs` (`the_native_code_of_regions_is_cached_across_launches` : écrit puis repris par d'autres processus, même sortie ; fichier tronqué, étranger ou un octet changé : ignoré, régions recompilées, réécrit ; `ST_NO_NATIVE_CACHE=1` : ni lu ni écrit), `tests/jit.rs`.

## Code natif ahead-of-time (épique #137)

### Étape 0 : mesures (#131, 2026-12-18)

**Outillage.**
- `VM_JIT_STATS=1` compte maintenant `disk` (régions reprises du fichier du code machine) et `disk_us` (temps de leur installation).
- La note `native code loaded` (`ST_IMAGE_VERBOSE=1`) donne la taille du fichier et le temps de sa lecture.

**Méthode.** Même programme `st`, deux cœurs fixés, `ST_NO_WARMUP=1`, réglages par défaut de `st` (JIT des méthodes et optimiseur actifs). Chaque banc a son répertoire d'images. Le cache du runtime compilé (`.code`) est d'abord rempli ; seul le fichier `.native` est retiré pour la mesure « à froid ». Le temps est le temps réel d'un lancement complet. « Interprétées » : instructions de la VM exécutées par l'interpréteur dans la boucle du JIT (`interp_steps`), surtout avant les sondes.

| programme | à froid | cache rempli | régions (reprises) | interprétées à froid → rempli | fichier |
|---|---|---|---|---|---|
| démarrage seul (`Eval [3 + 4]`) | 441 ms | 218 ms | 22 (21) | 3,5 M → 0,98 M | 33 régions, 0,85 Mo, lu en 1,0 ms |
| REPL (`st -i`, une ligne) | 505 ms | 326 ms | | | |
| fib | 517 ms | 232 ms | 26 (24) | 3,7 M → 1,0 M | 38 régions, 0,9 Mo |
| stcompile | 954 ms | 392 ms | 55 (54) | 7,6 M → 1,9 M | 85 régions, 2,4 Mo |
| desktop | 1 501 ms | 557 ms | 94 (91) | 11,4 M → 2,4 M | 141 régions, 4,0 Mo |
| grammar | 1 545 ms | 500 ms | 75 (72) | 11,4 M → 1,9 M | 134 régions, 5,2 Mo, 6,9 ms |
| composite | 2 495 ms | 928 ms | 108 (101) | 15,9 M → 4,3 M | 169 régions, 7,6 Mo, 9,8 ms |
| windowmove | 8 141 ms | 2 194 ms | 365 (345) | 38,2 M → 4,6 M | 487 régions, 45,5 Mo, 63 ms |

**Couverture.** Avec le cache rempli, il reste de 1 à 4,6 millions d'instructions interprétées, au lieu de 3,5 à 38 millions. Le reste se fait avant les sondes (`PROBE_AT`, deux entrées, plus l'aller-retour avec le fil du service) et sur les régions qui n'étaient pas dans le fichier.

**Coûts du fichier.**
- Installer une région reprise prend environ 40 à 200 µs (`emit_bytes` : module, mémoire exécutable).
- La lecture (SHA-256 et décodage) prend environ 1,4 ms par Mo : 63 ms pour 45 Mo.
- Le fichier compte les instructions des signatures en plus du code. `windowmove` fait 26 Mo de code machine pour 45 Mo de fichier, près de la borne de 32 Mo de code.

**Premier lancement.** Le gain du cache vient presque entièrement de la compilation évitée : de 2 à 3,7 fois moins de temps réel. Un `st` neuf paie tout cela à son premier lancement de chaque programme. Le démarrage seul coûte 441 ms au lieu de 218 ms ; le premier lancement absolu (cache `.code` du runtime vide aussi) dépasse 9 s, mais cela relève de #129 (runtime compilé).

**Recouvrement** (part des régions du programme en ligne qui sont dans le fichier de celui en colonne) :

| | démarrage | fib | grammar | composite | stcompile | desktop | windowmove |
|---|---|---|---|---|---|---|---|
| démarrage (33) | 100 % | 100 % | 97 % | 100 % | 100 % | 94 % | 100 % |
| grammar (134) | 24 % | 28 % | 100 % | 70 % | 57 % | 69 % | 81 % |
| composite (170) | 19 % | 23 % | 55 % | 100 % | 47 % | 56 % | 70 % |
| stcompile (85) | 39 % | 46 % | 89 % | 94 % | 100 % | 95 % | 98 % |
| desktop (141) | 22 % | 26 % | 66 % | 67 % | 57 % | 100 % | 89 % |
| windowmove (501) | 7 % | 8 % | 22 % | 24 % | 17 % | 25 % | 100 % |

Les sept programmes réunis font 594 régions et 30 Mo de code, et 31 régions leur sont communes à tous (le démarrage). Un cache rempli par quelques programmes représentatifs (bureau, compilateur, rendu) couvre donc l'essentiel des autres : c'est la piste `st --warm` de #132.

**Tout compiler.** Toutes les régions formées depuis les entrées des fonctions du runtime (environ 1 500) se compilent en environ 5 s sur un fil (test `the_smalltalk_runtime_compiles_for_aarch64`, vérificateur actif). Mais ce ne sont pas les régions du cache : celles-ci partent des entrées chaudes (points de retour, cibles des sauts arrière), et la clé d'une région dépend de sa racine. Préremplir par des programmes donne exactement les régions qui serviront.

**Étages 2 et 3** (pour #138). Cache rempli, meilleur de trois lancements :

| banc | défaut | `--st-opt 0` | `--st-jit 0 --st-opt 0` |
|---|---|---|---|
| composite | 537 ms | 533 ms | 595 ms |
| windowmove | 1 715 ms | 1 618 ms | 1 553 ms |
| stcompile | 207 ms | 203 ms | 192 ms |

Sur ces lancements courts, le JIT des méthodes et l'optimiseur pèsent à ±10 % près, dans un sens ou dans l'autre. Garder leurs résultats rapporterait peu ici. Le gain viendrait des programmes longs, où ils se remettent déjà en route une fois pour toutes.

**Écritures concurrentes.** Chaque lancement réécrit le fichier avec ce qu'il a lu à l'ouverture et ce qu'il a compilé. Deux lancements en même temps (le shell et le bureau) perdent donc les régions de celui qui écrit en premier. #134 les fusionnera.

**Ordre retenu.**
- #134 d'abord (sûreté, fusion des écritures, borne de taille).
- Puis #132 : préremplissage par des programmes représentatifs.
- Puis #133 (fichier portable) et #135 (livraison).
- Puis #138, réduit à ce que la mesure justifie.
- Enfin #136 (page web), après sa propre mesure.

### Étape 3 : sûreté du fichier (#134, 2026-12-18)

**Fait.**
- **Format à part** (`src/vm/nativefile.rs`, `VMNAT2`), compilé sans la feature `native` pour le fuzz. Chaque entrée porte maintenant son âge : le nombre de lancements écrits depuis son dernier usage, borné à `DISK_MAX_AGE` (16). Le décodeur refuse un âge au-delà.
- **Droits** (Unix ; ailleurs, seulement « fichier ordinaire ») :
  - `cache_dir_prepare` crée le répertoire en 0700. Un répertoire à l'utilisateur mais ouvert au groupe ou aux autres est ramené à 0700, avec une note ; sinon `st` n'utilise plus aucun cache.
  - `cache_file_trusted` exige un fichier ordinaire (pas un lien), à l'utilisateur, que personne d'autre ne peut écrire.
  - `cache_file_write` écrit dans un nom temporaire neuf (`create_new`, donc jamais un lien posé d'avance), en 0600, puis renomme.

  Le cache `.code` du runtime compilé suit les mêmes règles : c'est aussi du code exécuté.
- **Fusion.** `native_cache_save` relit le fichier avant d'écrire, et garde les régions qu'un autre lancement y a mises depuis l'ouverture (la note dit combien). Ordre d'écriture : régions du lancement, puis par âge croissant, sous la borne de 32 Mo de code.
- **Taille.** Une région sans usage depuis 16 lancements est retirée.

**Fuzz.**
- Cible cargo-fuzz `native` : la somme en tête est recalculée, puis on vérifie l'aller-retour octet pour octet. Elle est ajoutée au workflow hebdomadaire, avec une graine. 30 s en local : 1,09 million d'exécutions, aucun constat.
- Test `the_decoder_survives_mutations` : 20 000 fichiers modifiés, coupés ou allongés, la moitié avec leur somme recalculée.

**Tests** (`src/vm/jit.rs`, `the_file_is_merged_aged_and_private`) :
- une région écrite par un autre lancement entre l'ouverture et l'écriture est gardée ;
- les régions non servies sont retirées après 16 lancements ;
- droits 0600 et 0700 ;
- un fichier ouvert aux autres n'est pas lu, un lien non plus ;
- un répertoire ouvert est ramené à 0700 ;
- un lien posé à la place du fichier temporaire n'est pas suivi.

`tests/image.rs` (cache entre processus) passe toujours.

**Laissé à l'étape 4 (#135).** Le fichier livré à côté du programme, en lecture seule, vérifié par les sommes de la publication.

### Étape 1 : cache prérempli (#132, 2026-12-18)

**`st --warm`** (`src/bin/st.rs`, `warm`) :
- une préparation (`--warm-program boot`, sans le cache natif) écrit le runtime compilé et l'image ;
- puis chaque programme de `WARM_PROGRAMS` (bancs embarqués : `stcompile`, `grammar`, `composite`, `desktop`, `windowmove`) tourne dans un lancement de `st` (option cachée `--warm-program NOM`), sur `MemFs` et sans extensions ;
- chacun reprend le fichier du précédent et y ajoute ses régions ;
- `ST_WARM_ONLY=a,b` limite la liste (tests).

La préparation à part compte : la première version prenait le premier lancement, qui construit le noyau et l'image, comme un programme. Ses 328 régions de construction, jamais servies ensuite, remplissaient la borne.

**Format `VMNAT3`** (`src/vm/nativefile.rs`). Mesuré à l'étape 0, le fichier se lisait et se hachait en entier à chaque lancement : 51 ms pour 43 Mo, sur un démarrage de 218 ms. Désormais :
- seul l'en-tête est vérifié à l'ouverture ; il contient l'index, avec la clé, l'alignement, l'âge, les tailles et la somme SHA-256 des données de chaque région ;
- les données sont projetées en mémoire (`memmap2`) et vérifiées région par région au moment de servir ;
- une région abîmée est refusée et recompilée ; une région reprise est réécrite avec sa somme d'origine, sans être relue, donc rien d'abîmé n'est « béni » par une réécriture.

Ouvrir le fichier prérempli (585 régions, 45 Mo) prend **51 µs**. La borne passe à 64 Mo de code.

**Clé.** `VM_JIT_STATS`, `VM_JIT_DUMP` et `VM_JIT_SHOWREGION` n'en font plus partie : ils ne changent pas le code. La mesure elle-même ouvrait sinon un autre fichier que les lancements ordinaires.

**Mesures.** Temps réel, deux cœurs fixés, réglages par défaut. Les trois colonnes partent de la même base (`.code` et image) :
- à froid : sans `.native` ;
- après `--warm` : sur une copie du fichier prérempli ;
- rempli : avec un fichier rempli par un lancement précédent du même programme.

| programme | dans `--warm` | à froid | après `--warm` | rempli par lui-même |
|---|---|---|---|---|
| démarrage seul | oui | 236 ms | 181 ms | 181 ms |
| fib | non | 636 ms | 270 ms | 351 ms |
| dbtree | non | 1 141 ms | 363 ms | 430 ms |
| pixels | non | 1 748 ms | 453 ms | 857 ms |
| ocollection | non | 1 787 ms | 586 ms | 675 ms |
| sheet | non | 2 238 ms | 877 ms | 1 158 ms |
| composite | oui | 3 632 ms | 874 ms | 1 058 ms |
| calendar | non | 8 341 ms | 3 939 ms | 2 410 ms |
| windowmove | oui | 8 012 ms | 3 508 ms | 3 519 ms |
| deck | non | 9 569 ms | 6 832 ms | 2 594 ms |

Après `--warm`, la plupart des programmes vont **plus vite qu'avec leur propre cache**, même ceux qui ne sont pas dans la liste : 120 à 325 régions sont prêtes dès leurs sondes, contre 25 à 300. Font exception `deck` et `calendar`, dont les programmes passent par du code (plans, agenda) que la liste ne couvre pas : 220 et 185 régions reprises, le reste compilé sur place puis gardé.

**Tests.**
- `tests/image.rs` :
  - `warm_fills_the_native_code_ahead_of_time` : `--warm` avec `ST_WARM_ONLY`, rien d'autre que les caches et l'image dans le répertoire, puis un programme qui n'est pas dans la liste reprend des régions du fichier (`disk > 0`) et donne la même sortie ;
  - le test du cache entre processus distingue un en-tête abîmé (fichier ignoré) de données abîmées (région refusée), et ajoute le fichier modifiable par le groupe (ignoré, réécrit en 0600).
- `src/vm/jit.rs` : une région aux données abîmées n'est jamais servie et n'est pas réécrite.
- `src/vm/nativefile.rs` : mutations, y compris avec la somme de l'en-tête recalculée.

**Pas fait.** `st --warm` n'est pas lancé de lui-même. Le cache se remplit au fil des lancements comme avant, et l'étape 4 (#135) livrera un fichier prérempli avec les archives.

### Étape 2 : niveau de processeur nommé (#133, 2026-12-18)

**`VM_JIT_CPU`** (`host_isa_builder`, `src/vm/jit.rs`). Les régions se compilent pour un niveau nommé (`x86-64`, `x86-64-v2`, `x86-64-v3` ; `aarch64`) au lieu des extensions que `cranelift_native` détecte :
- l'ISA part de `builder_with_options(false)`, sans détection, et n'active que les extensions du niveau ;
- un niveau que la machine n'a pas (extensions testées par `is_x86_feature_detected!`) ou inconnu coupe le JIT. Le message est dit une fois et donne les niveaux de la machine : jamais de code qui ne tournerait pas ;
- la clé du fichier `.native` porte déjà les options de l'ISA et les variables `VM_JIT_*`, donc chaque niveau a son fichier ;
- `cpu_levels()` donne les niveaux de la machine, pour #135 (choisir le fichier livré du niveau le plus haut).

**Mesures** (`bench/cycles.sh`, JIT des méthodes coupé, cache rempli, médiane de 5 lancements, deux séries alternées) :

| banc | code de la machine (AVX2, BMI2) : Mcycles / Minstr | `x86-64` de base : Mcycles / Minstr |
|---|---|---|
| composite | 1 715 / 6 655 et 1 696 / 6 604 | 1 694 / 6 587 et 1 715 / 6 650 |
| windowmove | 5 146 / 18 950 et 5 156 / 18 999 | 5 142 / 18 873 et 5 135 / 18 904 |

Aucune différence au-delà du bruit. Le code des régions est fait d'entiers, de chargements et de sauts : Cranelift n'y place presque jamais d'extension. Une première série à trois lancements, machine chargée, variait du simple au double sur les petits bancs, pour tous les niveaux (IPC de 1,6 à 4) : bruit.

**Vérifié sous qemu.** `qemu-x86_64 -cpu qemu64,-sse4.1,-sse4.2,-popcnt,-ssse3` avec `VM_JIT_CPU=x86-64` : `bench/fib.st` compile 35 régions et les exécute, sans échec, sur un processeur émulé qui n'a pas ces extensions. Sur aarch64, un seul niveau (sans LSE ni PAuth), compilé par le test croisé déjà présent (`the_smalltalk_runtime_compiles_for_aarch64`).

**Test.** `tests/image.rs` `regions_compile_for_a_named_processor_level` :
- même sortie avec le code de la machine et avec le niveau de base ;
- un fichier `.native` par niveau, repris par le lancement suivant ;
- un niveau inconnu coupe le JIT, avec un seul message, sans changer la sortie.

### Étape 4 : code machine livré avec les archives (#135, 2026-12-18)

**Lecture** (`native_shipped_open`, `src/vm/jit.rs` ; appelé par `compile_cached`, `src/bin/st.rs`) :
- le répertoire `native/` à côté du programme est ouvert en lecture seule, en plus du cache de l'utilisateur ;
- on y prend le fichier du niveau le plus haut que la machine a (`cpu_levels()`, #133), ou celui de `VM_JIT_CPU` ;
- le nom du fichier d'un niveau se calcule sans compiler (`native_file_name(salt, Some(level))`). La clé est la même que celle d'un lancement sous `VM_JIT_CPU=niveau` : `VM_JIT_CPU` y est remplacé par le niveau.

**Usage.** Une région est cherchée d'abord dans le cache de l'utilisateur, puis dans le fichier livré, avec ses données vérifiées au moment de servir. Le fichier livré n'est jamais réécrit : les régions compilées sur place vont dans le cache de l'utilisateur.

**Confiance.** Le fichier est accepté s'il est ordinaire, appartient à l'utilisateur ou à root (installation système) et que personne d'autre ne peut l'écrire. Sinon, note `shipped native code ignored … not trusted`.

**Publication** (`release.yml`, étape « code machine livré ») :
- `VM_JIT_CPU=<niveau de base> st --warm` dans un répertoire temporaire, puis copie dans `native/` de l'archive ;
- avant l'archive, le `st` de l'archive est lancé hors du dépôt, avec un cache vide : sortie juste, `shipped native code loaded` et des régions reprises (`disk: [1-9]`).

L'archive couvre le fichier (`SHA256SUMS`, attestation).

**Mesures** (x86_64, installation simulée : programme copié et `native/` prérempli au niveau `x86-64`).

Taille :

| archive Linux x86_64 | sans | avec `native/` |
|---|---|---|
| tar.gz de `st` | 5,5 Mo | 13,8 Mo (fichier : 43 Mo, 561 régions) |

Premier lancement avec l'image déjà construite (cache du runtime et image présents, aucun `.native` de l'utilisateur) :

| programme | sans fichier livré | avec |
|---|---|---|
| démarrage seul | 482 ms | 191 ms |
| fib | 507 ms | 203 ms |
| composite | 3 063 ms | 758 ms |
| windowmove | 7 975 ms | 2 993 ms |
| deck | 7 398 ms | 5 324 ms |

Le code de base livré rend autant que le cache de la machine (#133).

**Installation neuve.** Le tout premier lancement construit le runtime compilé et l'image du noyau : 14,9 s, et 13,8 s avec le fichier livré, qui ne couvre que les programmes. Y ajouter les régions de cette construction (1 366 régions, 108 Mo) le ramène à 7,5 s, mais l'archive passe à 26 Mo : pas retenu. Livrer plutôt l'image (40 Mo, 8,6 Mo compressée) et le runtime compilé (0,7 Mo compressé) supprimerait cette construction : suite possible, hors de cette étape.

**Test.** `tests/image.rs` `shipped_native_code_serves_a_fresh_install` :
- `--warm` au niveau de base, puis le programme copié avec `native/`, cache de l'utilisateur vide ;
- le fichier livré est lu, avec son niveau dans la note ; des régions sont reprises ; il n'est pas réécrit ; les régions compilées vont dans le cache de l'utilisateur ;
- rendu modifiable par tous, il est ignoré.

### Étape 6 : JIT des méthodes et optimiseur gardés d'un lancement à l'autre (#138, 2026-12-18) : reporté

**Mesuré d'abord, comme l'issue le demande.** Temps de chaque tour dans un même lancement, cache `.native` rempli, pour voir ce que coûte la remise en route des étages 2 et 3 et ce qu'ils rendent ensuite. Le détail est dans #315.

- **composite** (douze tours de 10 itérations du banc) : sans l'optimiseur, le premier tour coûte environ 110 ms de plus que l'état stable (215 contre 105 ms) : c'est tout ce que la reprise des traductions ferait gagner. Avec l'optimiseur, l'état stable est **plus lent** (175 à 182 ms contre 105) ; l'interpréteur seul fait 145 à 152 ms.
- **grammar** (douze tours de `MetaGrammar parse:`) : à partir de la traduction des méthodes récursives des règles (tour 9), les tours passent de 130-330 ms à 0,7-2,2 s, quand l'interpréteur seul reste à 130 ms. Ce n'est ni le GC, ni une attente de Cranelift, ni des traductions refaites : 78 traductions, aucun échec, le fil principal dans le code natif.

**Verdict.** Garder les traductions et les versions optimisées d'un lancement à l'autre gagnerait au mieux une centaine de millisecondes par lancement, sur des programmes où ces étages coûtent aujourd'hui plus qu'ils ne rendent. Reporté jusqu'à ce que les étages 2 et 3 soient rentables sur ces programmes : #315, et l'épique #69 (#68 « démarrage chaud » y reprendra la reprise des profils).

**Essayé et retiré.** Attendre, à la sortie, les compilations Cranelift en cours (un quart du lancement, 2 s au plus, toutes pour `--warm-program`) pour que les régions longues à compiler soient gardées : aucun effet mesurable (`--warm` : 581 régions contre 585 ; grammar : aucune compilation en cours à la sortie). Les régions des traductions déjà sur disque sont reprises (environ 710 par lancement de grammar).

### Étape 5 : modules du JIT WASM gardés par la page (#136, 2026-12-18) : abandonné

**Mesuré d'abord.** Sous Node, avec la page construite (`./wasm/build-web.sh`), `loadVm` de `web/www/wasi.js` et l'image de la page. Un script hors du dépôt remplace `WebAssembly.Module` et `WebAssembly.Instance` pour compter le temps des modules du JIT (`vmjitImports.compile`). On mesure le démarrage jusqu'à l'invite, puis tous les exemples des tutoriels (le travail de `web-smoke.mjs`).

| | démarrage | dont modules du JIT | tutoriels | dont modules du JIT |
|---|---|---|---|---|
| sans rien garder | 512 ms | 3 ms + 0 ms d'instances (33 modules, 695 Ko) | 4 089 ms | 37 + 7 ms (536 modules) |
| modules gardés (second tour du même processus, 534 sur 536 repris) | 434 ms | 1 ms | 3 880 ms | 13 + 4 ms |

V8 compile les modules paresseusement : leur construction ne coûte presque rien, et la compilation optimisée se fait à l'usage. L'écart du second tour (de l'ordre de 5 %) vient pour l'essentiel du module principal déjà chaud dans le même processus. Les modules repris n'en expliquent que quelques dizaines de millisecondes sur 4 s.

**Verdict.** Garder les modules (IndexedDB, clé, partage entre les workers des conteneurs) rendrait au mieux 1 % du démarrage de la page. Pas fait.

## Régions parcourues dans l'ordre des adresses (#315, 2026-12-18)

Le parseur récursif de #315 (`MetaGrammar parse:`, douze tours) ralentissait de tour en tour sous le JIT des méthodes : de 110 ms à plus de 2 s, contre 107 ms par tour pour l'interpréteur seul. Le fil principal n'avait que 11 % des cycles ; les fils du JIT de la VM compilaient sans arrêt. `VM_JIT_STATS` comptait 2 128 régions et 3,8 millions d'instructions compilées en 104 s de Cranelift, pour 226 000 instructions de code ajouté.

**Cause.** Une méthode traduite est une seule fonction Lisp : une boucle `while` qui choisit son bloc par une chaîne de tests sur `pc`. Une région partait de sa racine (un retour d'appel au milieu de la fonction) en profondeur : le bloc de la racine, puis le saut vers le haut de la boucle, puis toute la chaîne depuis le début. Pour une traduction plus grande qu'une région (2 000 instructions), chaque nouvelle région refaisait donc le début, déjà couvert, et les blocs plus loin restaient sans code natif : chaque point de retour finissait par demander sa propre région. Pendant ce temps, le code tournait dans l'interpréteur de la VM, d'où les tours proches de ceux de `VM_JIT=0`.

**Correction.** `Region::discover` prend les débuts de blocs dans l'ordre des adresses à partir de la racine, puis ceux d'avant elle. Quand la limite n'est pas atteinte, la région est la même qu'avant ; sinon elle couvre le code qui suit sa racine. Test : `region_tests` dans `src/vm/jit.rs`.

| parseur, `--st-opt 0` | régions | instructions compilées | compilation | tours 13 à 20 |
|---|---|---|---|---|
| avant | 2 128 | 3,8 M | 104 s | 1 000 à 2 800 ms |
| après | 295 | 257 000 | 6,5 s | 200 à 220 ms |

**Reste.** À l'état stable, avec le cache rempli, le parseur fait 200 ms par tour avec les traductions et 107 ms sans elles. Sous `VM_JIT=0`, les traductions sont un peu plus rapides que l'interpréteur (1 800 à 2 100 ms contre 2 000) : l'écart vient du code natif des traductions (envois par `stjit-send!` et trampoline à chaque appel), pas du nombre d'instructions. Le cas composite de #315 (optimiseur plus lent que les traductions simples) ne se reproduit pas sur cette machine, ni avant ni après : 2 100 ms par tour avec l'optimiseur, 2 750 à 3 600 ms sans, 4 100 à 5 300 ms avec l'interpréteur seul (dix fois le travail de `bench/composite.st` par tour, mesures bruitées).

## Optimisations de l'optimiseur (épique #413)

### Étape 0 : mesurer et expliquer les refus (#414, 2026-12-24)

**Fait.** L'optimiseur compte la raison de chaque site du profil à chaque optimisation essayée
(`Optimizer reasons`, `resetReasons`, `OptimizerState reasons`) : `#inlined`, ou ce qui l'a laissé
en envoi. La raison vient du choix des sites (`#megamorphic`, `#tooManyClasses`, `#coldSite`,
`#noMethod`), des refus d'appelée qui rendaient `false` sans dire pourquoi (`calleeRefusalOf:…`,
`codeRefusalOf:…` : `#calleePrimitive`, `#calleeTooBig`, `#iteratorTooBig`, `#calleeHasBlocks`,
`#calleeSuper`, `#calleeSpecialBytecode`, `#blockTooBig`, `#recursive`, `#arity`…) et des abandons
pendant l'émission (`bail:` avec une raison, `OptimizerBail reason` : `#codeTooBig`, `#tooDeep`,
`#objectEscapes`, `#closureEscapes`, `#closureToRefused`, `#tooManyTemps`…). Une méthode refusée
entière : `#method…` (`methodRefusalOf:`), `#noProfile`, `#noSends`. Banc temps réel des boucles
typiques : `bench/realtime/optimizer.st` (collections, points avec un objet temporaire, analyse
d'une méthode, flux de chaînes). Test : `OptimizerTest>>testReasonsAreCounted`.

**Pondération.** Le compte est par site et par essai, pas pondéré par les instructions perdues : le
profil des envois d'une traduction ne garde que les classes vues, pas le nombre d'envois. Une
pondération demande un compteur par site dans le code profilé, donc un coût de plus là où cette
mesure montre que le profil coûte déjà trop (ci-dessous) ; laissée.

**Mesures** (instructions de l'Eval, `--profile-evals`, JIT des méthodes au seuil 1, sans
préchauffage ; optimiseur coupé, au seuil par défaut du binaire 10 000, au seuil bas 1 000) :

| banc | coupé | seuil 10 000 | seuil 1 000 |
|---|---|---|---|
| loop | 1,7 M | 1,7 M (+0,0 %) | 1,7 M (+0,0 %) |
| blocks | 9,6 M | 9,8 M (+1,7 %) | 9,8 M (+1,7 %) |
| collection | 13,2 M | 13,8 M (+4,0 %) | 13,8 M (+4,0 %) |
| strings | 10,7 M | 10,9 M (+1,9 %) | 10,9 M (+1,9 %) |
| dictionary | 37,5 M | 39,4 M (+5,1 %) | 53,4 M (+42,5 %) |
| numbers | 36,3 M | 37,1 M (+2,1 %) | 37,1 M (+2,1 %) |
| pixels | 90,3 M | 92,0 M (+1,9 %) | 127,8 M (+41,5 %) |
| grammar | 240,6 M | 265,3 M (+10,3 %) | 266,4 M (+10,7 %) |
| editor | 194,3 M | 200,7 M (+3,3 %) | 234,3 M (+20,6 %) |
| compile | 404,2 M | 427,1 M (+5,7 %) | 448,6 M (+11,0 %) |
| desktop | 480,1 M | 491,5 M (+2,4 %) | 653,3 M (+36,1 %) |
| cells | 529,0 M | 542,2 M (+2,5 %) | 684,4 M (+29,4 %) |
| ocollection | 478,5 M | 619,5 M (+29,5 %) | 603,9 M (+26,2 %) |
| composite | 651,9 M | 770,3 M (+18,2 %) | 663,7 M (+1,8 %) |

**Constats.**
1. Sur ces bancs, l'optimiseur ne fait jamais gagner : il fait de 0 à 2 optimisations par banc, et
   son coût dépasse leur gain partout.
2. Le coût ne vient pas de la construction des versions. Il vient de ce qui tient l'optimiseur
   informé :
   - Profil des envois : une traduction profilée coûte bien plus à émettre. Sur dictionary,
     l'assembleur passe de 4 304 à 15 701 fragments pour 906 traductions au lieu de 871.
     Sur ocollection, de 3 271 à 97 860 fragments, soit environ 45 M d'instructions.
   - Notes du profil (`stjit-prof-note!`) : 10 M sur ocollection.
   - Échantillonnage des méthodes chaudes : `opt-sample!` et la table `opt-hits` (`hash-slot`)
     coûtent 23 M sur ocollection, 1 M sur dictionary. Au seuil 1 000, l'échantillonnage est dix
     fois plus fréquent : c'est l'écart de dictionary, pixels, desktop et cells.
3. Les refus viennent surtout d'avant l'inlining. Dans `bench/realtime/optimizer.st` (seuil 1 000,
   51 refus) :
   - `#noProfile` 33 : la méthode chaude n'a pas de traduction profilée ;
   - `#methodNoSelector` 14 : un do-it ;
   - `#coldSite` 7 ;
   - `#objectEscapes` 1.

   Sur composite : `#coldSite` 16 et `#noProfile` 6. Sur editor, pixels et desktop :
   `#calleeTooBig` et `#calleePrimitive`.
4. Une version liée peut coûter plus que la traduction simple, même en régime établi : `points`
   (`dot:` et `+` inlinés, objet qui s'échappe) passe de 1,07 M à 1,33 M d'instructions par tour.
   Rien ne vérifie qu'une version paie.

**Conséquence pour l'ordre des étapes.** La partie « coût » de l'étape 7 (#421) passe avant les
étapes 2 à 6 : rendre le profil et l'échantillonnage bon marché, et défaire une version qui ne paie
pas. Sans cela, chaque inlining de plus se paie d'abord en profil. La nouvelle suite est 1
(décisions stables, avec une mesure avant/après par version), 7, puis 2 et 4, 3, 5, 6, et 8 au fil
de l'eau. `#noProfile` demande aussi que la méthode retenue ait une traduction profilée : la
retraduire profilée plutôt que la refuser, à voir à l'étape 1.

### Étape 1 : décisions stables (#415, 2026-12-25)

**Fait.** Le runtime ne prend plus d'échantillons. Avant, toutes les n activations de n'importe
quelle méthode traduite, la méthode du moment notait un échantillon, et entrait dans la file au
quatrième (table de hachage `opt-hits`). Maintenant, chaque traduction a son compteur
d'activations, dans une table à accès direct de 2^16 cases `[état du JIT][compte]`, indexée par les
bits bas de l'état du JIT de la méthode (`opt-sample!`). Une traduction qui prend la case d'une
autre repart de zéro.
- La traduction entre dans la file à sa 4 n-ième activation : la moyenne de l'ancien
  échantillonnage, quel que soit le poids de la méthode. Au seuil 1, à sa première activation.
- Le seuil voulu est calculé une fois par `opt-configure!` (`opt-countdown`), qui fait aussi la
  table ; la comparaison à chaque activation est une égalité, donc vraie une seule fois par
  traduction.
- Le compteur repart de zéro quand une version est déliée (`opt-count-reset!`), comme le faisait
  l'ancienne table.
- La file est lue dans l'ordre d'entrée, comme avant.

Le compilateur du runtime résout les globales dans le runtime en place : une globale nouvelle ne
se compile pas. La table reprend donc `opt-hits`, et le seuil `opt-countdown`. Les faits du runtime
perdent `opt-hit!`.

**Mesures** (instructions de l'Eval, JIT au seuil 1). `composite` est lancé seul, puis précédé d'un
Eval sans rapport (n fois `printString`). Le compte du banc est le total moins celui de l'Eval
ajouté seul :

| | seul | après 3 333 | après 7 777 | après 12 345 |
|---|---|---|---|---|
| échantillons (avant) | 749,3 M | 815,1 M (+8,8 %) | 685,5 M (−8,5 %) | 761,0 M (+1,6 %) |
| compteurs | 766,3 M | 772,6 M (+0,81 %) | 772,9 M (+0,85 %) | 772,6 M (+0,82 %) |

Les mêmes versions sont faites dans les quatre cas (`Rows>>at:`, `Rows>>removeFirst`).
- Les trois Evals ajoutés donnent le même compte à 0,04 % près. Le critère, « 0,5 % entre deux
  noyaux qui ne diffèrent que par du code jamais exécuté », n'a pas été mesuré tel quel ; l'essai
  fait ici est plus fort, puisque le code ajouté s'exécute.
- Le décalage commun, +0,8 % par rapport au banc seul, se décompose ainsi :
  - optimiseur coupé, l'Eval ajouté décale déjà le banc de −0,5 % (tas, caches) ;
  - le reste vient de l'optimiseur, qui traite les méthodes de l'Eval ajouté pendant l'Eval du banc.

Bancs dans les conditions de la CI (`bench/run.sh`), par rapport à `bench/baseline.txt` : composite
−0,2 %, ocollection −0,6 %, cells −1,6 %, grammar −0,7 %, desktop −3,0 %, dictionary −0,1 %,
pixels −2,2 %, editor −5,3 %, compile −11 %. Aucun ne régresse.

**Coût du compteur.** 37 instructions par activation, contre 13 pour l'ancien décompte global
(composite au seuil 1 : 17,8 M contre 6,2 M). À reprendre à l'étape 7.

**Où part le reste du coût de l'optimiseur.** Profil de `composite`, optimiseur coupé (653 M) puis
actif (767 M).

Ce que l'inlining fait gagner, environ −100 M :
- `stjit-activate!` −25 M, `stjit-send!` −23 M, `do-return!` −19 M ;
- moins de recherches, de sondages du cache des méthodes et de sauvegardes de contexte.

Ce que l'optimiseur coûte, environ +213 M :
- émission des traductions (`SysRtAsm`, `stjit-asm-frag` : 124 030 fragments au lieu de 5 756),
  environ +80 M. Il y a 193 traductions de plus (1 167 contre 974), dont au moins 150 pour le code de
  l'optimiseur lui-même (`Optimizer`, `Opt…`, `Deopt…`) : au seuil 1, le JIT traduit ses grosses
  méthodes, qui ne servent qu'à une dizaine d'optimisations. Le profil ne change pas le texte émis ;
  il n'agit qu'en fin de traduction (`stjit-prof-new!`) ;
- `hash-slot` et `hash-of`, +23 M : à chaque manque d'un cache d'envoi, `stjit-prof-note!` retrouve
  le profil de sa traduction par une table de hachage (`stjit-profile-at`) ;
- `opt-sample!`, +18 M, et `stjit-prof-note!`, +13 M.

Pour l'étape 7 : laisser le code de l'optimiseur à l'interpréteur (ou le traduire à un seuil
propre), donner au profil un accès direct depuis la traduction, alléger le compteur.

**Autre.** `TypeValuesGenTest>>testEncodingRoundTripsOnGeneratedValues` dépassait ses 120 s sous la
variante du GC vérifié (CI de l'étape 0). Il est devenu un test paramétré, un par type, chacun avec
son délai.

### Étape 7, première partie : ce que coûte l'optimiseur actif (#421, 2026-12-25)

**Fait.**
- **Code de l'optimiseur laissé à l'interpréteur.** `optimizerControl:` accepte une
  `CompiledMethod` : il lui pose l'état 0 du JIT, celui d'une traduction refusée, si elle n'est pas
  déjà traduite. Ce n'est pas une primitive nouvelle, mais une forme de plus d'une primitive
  existante. `Optimizer class>>interpretOwnCode`, appelé par `startAt:`, le fait pour toutes les
  méthodes de `ownClasses`. La liste comprend maintenant les métaclasses, `OptProof` et `OptObject`,
  mais pas `StBytecodes`, qui sert au compilateur. Un runtime plus ancien refuse la nouvelle forme, et
  rien n'est alors marqué : c'est le cas des objets d'amorçage de transition.
- **Une seule recherche par profil.** `stjit-profile-at` faisait `hashHas` puis `hashGet`. La table
  rend maintenant l'indice plus un (0 : absent), et une seule recherche suffit.
- **Cliquet du coût d'un refus** (`testRefusalWithoutSiteIsCheap`) : 400 000 → 500 000
  instructions. Un refus interprété en coûte 431 000 au lieu d'environ 240 000, contre des dizaines
  de millions d'instructions de traduction évitées par banc.

**Mesures.** `composite`, optimiseur coupé (653 M), puis actif (JIT au seuil 1) :

| état | actif | écart avec coupé |
|---|---|---|
| après l'étape 1 | 767 M | +17 % |
| code de l'optimiseur interprété | 673 M | +3 % |
| et une seule recherche par profil | 657 M | +0,7 % |

Ce qui reste du coût : `opt-sample!` 17,7 M, `stjit-prof-note!` 14,5 M, `hash-slot` 9,7 M.

Les 14 bancs de l'étape 0 (JIT au seuil 1), avant et après :

| banc | coupé | seuil 10 000, étape 0 | seuil 10 000, maintenant | seuil 1 000, étape 0 | seuil 1 000, maintenant |
|---|---|---|---|---|---|
| loop | 1,7 M | +0,0 % | +0,0 % | +0,0 % | +0,0 % |
| blocks | 9,6 M | +1,7 % | +3,7 % | +1,7 % | +3,7 % |
| collection | 13,4 M | +4,0 % | +4,2 % | +4,0 % | +4,2 % |
| strings | 10,7 M | +1,9 % | +3,3 % | +1,9 % | +3,3 % |
| dictionary | 38,1 M | +5,1 % | +5,5 % | +42,5 % | +13,6 % |
| numbers | 36,4 M | +2,1 % | +3,2 % | +2,1 % | +3,2 % |
| pixels | 91,4 M | +1,9 % | +2,2 % | +41,5 % | +6,6 % |
| grammar | 242,8 M | +10,3 % | +7,7 % | +10,7 % | +8,3 % |
| editor | 197,3 M | +3,3 % | +3,9 % | +20,6 % | +9,8 % |
| compile | 408,7 M | +5,7 % | +7,6 % | +11,0 % | +9,8 % |
| desktop | 482,7 M | +2,4 % | +3,2 % | +36,1 % | +17,1 % |
| cells | 531,1 M | +2,5 % | +3,7 % | +29,4 % | +13,7 % |
| ocollection | 478,7 M | +29,5 % | +14,4 % | +26,2 % | +9,8 % |
| composite | 652,3 M | +18,2 % | +0,7 % | +1,8 % | -13,0 % |

- Au seuil bas, les gros bancs gagnent nettement, et `composite` passe sous l'optimiseur coupé
  (−13 %).
- Au seuil par défaut, les petits bancs perdent un à deux points (blocks +1,7 % → +3,7 %). C'est
  le compteur de l'étape 1 : 37 instructions par activation contre 13. Le reste de l'étape est
  d'alléger le compteur et les notes du profil, puis de défaire une version qui ne paie pas.

### Étape 7, deuxième partie : compteur, profil, champs protégés, #315 (#421, 2026-12-25)

**Fait.**
- **Compteur d'un mot par case.** Deux traductions de même case additionnent leurs comptes, de
  façon déterministe. Le compteur passe de 37 à 25 instructions par activation.
- **Notes du profil.**
  - Un site déjà mégamorphe sort tout de suite, sans parcourir ses quatre classes.
  - Le profil d'une traduction se retrouve par un cache direct `[e][indice]` de 2^15 cases,
    placé après la table des compteurs (`stjit-prof-slot`). La table de hachage ne sert plus qu'en
    cas d'absence, et son résultat entre dans le cache. La case est réécrite à la création d'un
    profil et vidée quand les profils sont oubliés.
- **`vf-ro-kind` en un seul parcours.** Ce test dit si un champ est en lecture seule pour le
  runtime. Il remontait la chaîne des superclasses jusqu'à neuf fois, une fois par classe spéciale
  du runtime (`vf-inherits?`). Il la remonte maintenant une fois (`vf-own-kind` pour chaque
  maillon) et garde le plus petit genre trouvé, ce qui est le résultat de l'ordre des anciens
  tests. Chaque écriture d'un champ d'un autre objet dans une version optimisée
  (`opt-ivar-at-put!`) le payait : près de 900 instructions par écriture. C'était la vraie cause de
  la lenteur de `points` constatée à l'étape 0. Le vérificateur des méthodes s'en sert aussi.
- **Filtre des accesseurs essayé, puis retiré.** J'ai essayé de ne pas inliner les sites du profil
  dont chaque appelée est un accesseur, comme le fait déjà `quickSite:` pour les sites tirés des
  types. Le gain sur `points` n'était que de 3 % une fois `vf-ro-kind` corrigé. Les tests de
  l'optimiseur et le remplacement des objets temporaires par des cases supposent des accesseurs
  inlinés. La question revient à l'étape 2.

**Mesures.**

`composite` au seuil 1 du JIT : 640,7 M d'instructions optimiseur actif, contre 652,8 M coupé
(−1,9 %).

Boucle `points` de `bench/realtime/optimizer.st`, en instructions par tour :

| réglage | avant | après |
|---|---|---|
| optimiseur coupé | 1 067 412 | 1 067 412 |
| optimiseur actif | 1 332 348 | 1 061 121 |

Bancs dans les conditions de la CI, par rapport à `bench/baseline.txt` :

| banc | écart | banc | écart |
|---|---|---|---|
| compile | −11,1 % | blocks | −2,9 % |
| editor | −5,6 % | pixels | −2,4 % |
| composite | −4,9 % | cells | −1,6 % |
| ocollection | −4,2 % | grammar | −1,0 % |
| collection | −3,6 % | loop | −0,8 % |
| desktop | −3,2 % | dictionary | −0,6 % |
| strings | −0,2 % | numbers | −0,1 % |

**Les deux programmes de #315.** Temps réel, en ms par tour, cache du code machine rempli. La
machine était chargée (charge moyenne de 6) : une même mesure peut varier du simple au triple.

`composite`, douze tours de 10 itérations :

| réglage | état stable |
|---|---|
| défaut | 59 à 67 |
| `--st-opt 0` | 138 à 167 |
| interpréteur seul | 191 à 206 |

L'optimiseur rend maintenant l'état stable plus de deux fois plus rapide que les traductions
seules, et trois fois plus que l'interpréteur. En décembre, il le ralentissait de 70 %. Ce
point de #315 est réglé.

Parseur récursif (`MetaGrammar parse:`), douze tours :

| réglage | tours 1 à 8 | tours 9 à 12 |
|---|---|---|
| défaut | 126 à 153 | 207 à 224 |
| `--st-opt 0` | 124 à 150 | 202 à 220 |
| interpréteur seul | 122 à 129 | 123 à 125 |

Ce point de #315 tient toujours, et ne vient pas de l'optimiseur. Avec les traductions, chaque
tour exécute moins d'instructions de la VM qu'avec l'interpréteur (180 M contre 241 M aux tours 9 à
12), mais prend plus de temps : c'est l'instruction qui coûte plus cher. Ce code ajouté à
l'exécution n'est sans doute pas compilé en code natif par la VM (Cranelift), contrairement à la
boucle de l'interpréteur, compilée dès le démarrage. À reprendre dans le JIT de la VM, hors de
cette épique.

### Étape 2, première partie, et suite de l'étape 7 (#416, #421, 2026-12-25)

**Méthodes sans profil retraduites (étape 2).** `#noProfile` était la première raison de refus :
33 refus sur 51 dans `bench/realtime/optimizer.st`. Il s'agit de méthodes traduites dans l'image du
binaire, qui ne garde pas les profils : le compilateur Smalltalk, les collections. L'optimiseur ne
pouvait donc jamais les optimiser.

`optimizerControl:` accepte maintenant un tableau d'une méthode : si elle est traduite sans profil
alors que le profil est actif, elle est retraduite à sa prochaine activation, avec un profil.
L'ancien code reste pour les activations en cours. L'optimiseur le demande quand il refuse pour
`#noProfile`, sauf au démarrage à chaud, qui a ses profils gardés. La méthode rentre ensuite dans
la file à son seuil.

Une première version remettait la méthode au seuil complet du JIT, soit 10 000 activations
interprétées avant d'être retraduite. Dans les conditions de la CI, `ocollection` passait alors de
−4,2 % à +0,5 % sur la référence, pour trois méthodes retraduites sans aucune version faite. Avec la
retraduction immédiate, il est à −3,7 %.

Résultat dans `bench/realtime/optimizer.st`, au seuil 1 000 de l'optimiseur : 8 versions au lieu
de 2, et 17 sites inlinés au lieu de 6.

| boucle | optimiseur coupé | optimiseur actif |
|---|---|---|
| strings | 1,30 M | 1,10 M (−15 %) |
| points | 1,07 M | 1,03 M (−4 %) |
| collections | 6,01 M | 6,18 M (+3 %) |
| parser | 1,21 M | 1,35 M (+12 %) |

`parser` n'est pas encore en régime établi au bout de 300 tours.

**Boucle `parser` seule** (`MetaGrammar` mise à part), en instructions par tour :

| fenêtre de mesure | optimiseur coupé | optimiseur actif (seuil 1 000) |
|---|---|---|
| après 2 000 tours | 1,21 M | 1,71 M, puis 1,61 M avec le seuil propre ci-dessous |
| après 6 000 tours | 1,21 M | 1,03 M (−15 %) |

Après 6 000 tours, les 50 versions paient. Le surcoût de la fenêtre précoce est le travail de
l'optimiseur lui-même : 50 versions et 178 refus.

**Seuil propre du JIT pour le code de l'optimiseur (étape 7).** Jamais traduit, il coûtait trop
quand l'optimiseur travaille beaucoup. `optimizerControl:` avec une méthode lui donne maintenant un
seuil d'au moins 1 000 activations, au lieu de la laisser toujours à l'interpréteur. Ses méthodes
chaudes (lecture des bytecodes, émission) sont traduites, les froides restent interprétées. Au
seuil par défaut du JIT (10 000), rien ne change.

**`vf-ro-kind` (étape 7).** Les classes du runtime sont lues une fois en tête du parcours, au lieu
de passer par six fonctions à chaque maillon : environ 250 instructions par appel au lieu de 550.
Le test reste dans chaque `opt-ivar-at-put!` (avec `class-obj?` et `runtime-field?`), soit environ
400 instructions par écriture. Pour le supprimer, il faudrait garder le genre dans la classe : un
champ de plus, donc un nouveau contrat d'image, ou un cache dont une entrée périmée ouvrirait un
trou dans la sûreté de la structure. Laissé.

**Mesures.**
- `composite` au seuil 1 du JIT : 641,1 M optimiseur actif, contre 652,8 M coupé (−1,8 %).
- Bancs dans les conditions de la CI, par rapport à la référence : composite −4,8 %, ocollection
  −3,7 %, collection −4,1 %, blocks −2,9 %, cells −1,4 %, grammar −0,9 %, desktop −2,9 %, compile
  −11,1 %, pixels −2,4 %, editor −5,7 %.

### Étape 4 : gardes d'entrée (#418, 2026-12-25)

Dans une boucle `s := s + (p dot: p) + p x`, la version gardait quatre fois `p` à chaque tour :
au site `dot:`, à `p x` de la racine, et aux deux `p x` du corps inliné de `dot:`, où `p` passe en
argument. Self et les arguments ne sont jamais réaffectés : leur classe ne change pas pendant
l'activation.

**Fait.**
- `chooseEntryGuards` retient self ou un argument receveur de sites de la racine (poussé juste
  avant l'envoi, sans saut entre les deux) qui n'ont vu qu'une seule et même classe, sur au moins
  deux sites ou un site dans une boucle. Un site déjà prouvé par `OptProof` ne compte pas.
- `emitEntryGuards` émet une garde par valeur en tête de la version. Si elle échoue, le piège
  `#deoptimizeUncommon` au pc 0 délie la version et reprend l'originale au début ; elle profile
  alors la classe nouvelle, et la version suivante garde chaque site.
- La valeur porte la marque `classe -> case`, déjà utilisée pour le self des appelées. Elle suit
  la valeur dans les cases d'arguments des sites (`noteKnownSlot:mark:`, écrites seulement au site)
  et les lectures `PUSH_TEMP` / `PUSH_OUTER` des portées inlinées. Un site dont le receveur la porte
  est inliné sans garde, à la racine (`emitSite:depth:`) comme dans une portée (`emitNested:`).
- Sûreté : `PUSH_IVAR_OF` et `STORE_IVAR_OF` vérifient toujours bornes et genre à l'exécution. Un
  `become:` qui changerait la classe d'un argument en pleine boucle ne lit ni n'écrit hors de
  l'objet. Aucun contrôle de bornes n'est retiré.

**Mesures.**
- Boucle d'exemple : 1 294 instructions par tour sans optimiseur ; version sans gardes d'entrée
  993 (4 gardes) ; avec, 655 (1 garde, −34 %).
- `bench/realtime/optimizer.st` au seuil 1 000 : `points` 1,031 M → 0,996 M (optimiseur coupé :
  1,070 M) ; les autres boucles inchangées.
- Bancs dans les conditions de la CI, par rapport à la référence : composite −4,8 %, ocollection
  −3,8 %, grammar −0,9 %, compile −11,1 % (inchangés par rapport à l'étape précédente).

**Tests.** `testLoopInvariantReceiverIsGuardedOnceAtEntry` (une garde en tout),
`testEntryGuardFailureFinishesInTheOriginal` (sous-classe qui redéfinit `x` : même résultat que
l'originale, version déliée). L'invalidation au milieu d'une boucle est celle de
`testRedefinitionDuringALoopIsSeenAfterTheSend` (`hooked:n:`), dont `p x` passe maintenant par une garde d'entrée.
Chacun a sa propre méthode : les profils restent d'un test à l'autre, et une désoptimisation fait
profiler une classe nouvelle par l'originale (elle faisait passer le cliquet du coût d'une
optimisation de 11,8 à 15,8 millions en ajoutant `OptzPoint3` au profil de `loop:n:`).
`testColdSiteInlinedFromTypes` attend maintenant que l'appel avec `OtOther` délie la version, et
refait la version avant de mesurer.

### Étape 3 : corps par classe de self (#417, 2026-12-25)

**Fait.** Une version peut contenir plusieurs corps. Si les envois à self de la méthode ont vu de
deux à `MaxCustomBodies` (3) classes, et qu'au moins un est dans une boucle (`chooseCustomClasses`),
la version commence par une garde par classe qui saute à un corps propre à cette classe ; sinon, le
corps ordinaire. Chaque corps a sa portée racine (ses étiquettes), et self y porte la marque
`classe -> case` de l'étape 4 : ses envois sont inlinés sans garde. Un envoi à `super`, dont la
recherche part de la superclasse (le cache des méthodes ne le distingue pas d'un envoi ordinaire),
et toute classe hors du profil passent par le corps ordinaire, sans désoptimisation. Aucun
changement du runtime : une seule version liée par méthode. Taille : au plus 1 500 octets en tout
(au-delà, la version est refaite sans les corps par classe, `#customTooBig`), au plus quatre
optimisations par méthode, comme avant.

**Mesures** (script de quelques secondes, version sans corps par classe par une sous-classe
d'`Optimizer`) :
- `total` héritée par trois classes, `self itemAt: i` dans la boucle : 100 076 instructions par
  appel sans version, 59 895 avec la version ordinaire (207 octets), 44 870 avec les corps par
  classe (522 octets), soit −25 %.
- Itérateurs du noyau sur `Array`, `OrderedCollection`, `String` : aucun gain. Dans
  `inject:into:` et `includes:` (`Collection`), l'envoi à self (`self do:`) n'a lieu qu'une fois par
  appel ; le coût par élément est `aBlock value:…`, un bloc de l'appelant que la méthode ne peut pas
  inliner. Les corps par classe y doublaient la version sans rien gagner (340 → 703 octets, coût
  identique) : d'où la condition d'un envoi à self dans une boucle. Dans `indexOf:` et `reverseDo:`
  (`SequenceableCollection`), `self at:` d'un `Array` ou d'une `OrderedCollection` passe par le
  chemin rapide de `SEND_SPECIAL`, qui ne profile pas : seule `String` est au profil. Le gain des
  itérateurs vient de leur inlining dans l'appelant, où la garde du site fixe déjà la classe de
  self dans l'itérateur inliné.
- Bancs de la CI et `bench/realtime/optimizer.st` : inchangés (aucune de leurs méthodes n'a de corps
  par classe).

**Tests.** `testCustomBodiesPerReceiverClass` : trois corps, résultats des trois classes, une
quatrième classe hors du profil et un envoi à `super` (recherche depuis `OptzA`, receveur
`OptzSuper`) par le corps ordinaire.

### Étape 5 : garde sur une valeur (#419, 2026-12-25)

**Point de départ.** Avec l'optimiseur, une boucle de lecture et une d'écriture sur un `TypedArray`
`#string` coûtaient 2 fois une `String` (349 691 instructions contre 176 300 pour cent éléments ;
environ 9 fois sans optimiseur, le chiffre de l'issue). Dans la version, `TypedArray>>at:` était
déjà inliné, et `String>>at:` dans `storage at: i`. `TypedArray>>at:put:` (117 octets, plus que
les 40 d'une appelée) restait un envoi complet. Relever seulement la limite (essai par une
sous-classe d'`Optimizer`) la menait à 1,4 fois : restaient les tests de `kind` recopiés.

**Fait.**
- `valueSpecOf:` reconnaît une appelée qui compare par `==` une seule variable d'instance de self
  à des symboles littéraux (au plus trois), sans boucle ni bloc ; elle est acceptée jusqu'à 120
  octets (`MaxValueCalleeBytes`).
- Au site, après la garde de classe : pour chaque valeur, `PUSH_IVAR_OF`, `PUSH_LIT`, `==`, saut,
  puis la copie de l'appelée ; aucune : l'envoi ordinaire (`emitValueCallee:…`).
- Dans la copie (portée pliée), la lecture de la variable est poussée comme constante (`OptConst`),
  `==` de deux constantes reprend les deux poussées et laisse `true` ou `false`, un saut
  conditionnel sur une constante devient un saut ou rien, et les instructions mortes jusqu'à la
  prochaine cible d'un saut émis ne sont pas émises (`emitFolded:in:depth:`, `emitScope:`). La
  connaissance tombe au premier envoi ou à la première écriture (`killsKnown:y:`), dans l'ordre
  d'émission ; sans boucle dans l'appelée, aucun chemin ne revient avant.
- Pas d'invalidation : la garde est faite à chaque passage, une bascule (`generalize`) est vue au
  tour suivant. L'issue prévoyait une garde sortie de la boucle, défaite par l'écriture de la
  variable ; la garde par passage coûte une comparaison et n'a besoin d'aucun mécanisme.
- Un littéral poussé porte une marque `OptConst` ; la case d'argument d'un site qui le reçoit est
  de sa classe (`noteKnownSlot:mark:`) : `v isCharacter`, `v value` dans l'appelée, sans garde.

**Mesures** (`count:` puis `fill:` sur cent éléments, script de quelques secondes) :

| | String | TypedArray `#string` | rapport |
|---|---|---|---|
| sans garde sur une valeur | 167 618 | 498 506 | 2,97 |
| avec | 177 206 | 241 793 | 1,36 (1,44 de la meilleure String) |

Bancs de la CI (composite, ocollection, grammar, compile, collection, editor) et
`bench/realtime/optimizer.st` : inchangés.

**Tests.** `testValueGuardSpecializesTheRepresentation` (spécification de `TypedArray>>at:put:`,
version, résultat), `testRepresentationSwitchDuringAnOptimizedLoop` (300 au cinquième tour : la
copie `#string` appelle `generalize`, les tours suivants passent par la garde `#general`, contenu
exact).

### Étape 6 : les types comme preuves (#420, 2026-12-25)

**Point de départ.** Depuis l'épique #214 (étape 8), `TypeSpeculation` donne à l'optimiseur les
classes possibles des sites que le profil n'a pas vus, inlinés derrière leurs gardes : les types
servaient d'indices, jamais de preuves, parce qu'ils supposent un monde clos qu'une installation
de méthode peut démentir.

**Fait.**
- `TypeSpeculation>>exactClassAt:in:` : la classe exacte du receveur d'un site d'après les faits
  (un seul membre, référence à une classe sans sous-classe ; ni nil, ni protocole, ni métaclasse
  : une globale qui nomme une classe change sans installation de méthode ; ni self).
- Dans `emitSite:`, un site sans preuve (ni marque, ni `OptProof`) dont les faits donnent la
  classe exacte est inliné sans garde (`#factSite`) ; la version dépend de `#'*facts*'`.
- Runtime (`opt-invalidate-selector!`) : une dépendance `#'*facts*'` défait la version à toute
  installation ou tout retrait d'une méthode, quel que soit le sélecteur. Un seul test de plus par
  dépendance, seulement quand des versions sont liées.
- Faits périmés : `TypeSpeculation install:` lie une version témoin (`TypeSpeculation>>sentinel`)
  avec la même dépendance ; déliée, `isFresh` rend false et `exactClassAt:in:` ne prouve plus rien.
  Le mécanisme d'invalidation existant suffit, sans compteur nouveau dans le runtime.

**Portée mesurée** (sites d'envoi des paquets du noyau, faits du paquet seul) : Collections 220
sites prouvés sur 1 957 (108 méthodes), Texte 35 sur 507, Flux 23 sur 274, Dates 55 sur 674
(surtout `Character`, `WriteStream`, `Array` rendus par des constructeurs). Exemple de l'issue
(`self make x` dans une boucle, `make` trop grande pour l'inlining) : la garde du site `x`
disparaît. Pas d'effet sur les bancs, qui n'installent pas de faits.

**Test.** `testFactProvenSiteDropsItsGuard` (`optimizertypes.st`) : version sans garde, résultat,
installation d'une méthode qui dément le fait (version défaite, faits périmés, nouveau résultat),
puis réoptimisation avec la garde revenue.

### Étape 7, fin : les programmes de #315 (#421, 2026-12-25)

Les deux programmes de #315 ont été remesurés sur la branche, cache `.native` rempli, en régime
établi :

| programme | défaut | `--st-opt 0` | `--st-jit 0 --st-opt 0` |
|---|---|---|---|
| composite (douze tours de 10 itérations) | 2,97 s | 3,54 s | 5,1 s |
| parseur `MetaGrammar` (tours 9 à 12) | 245 à 265 ms | 223 à 266 ms | 141 à 156 ms |

Le composite remplit le critère : l'optimiseur fait gagner 16 % au lieu de ralentir de 70 %. Le
parseur reste plus lent que l'interpréteur, avec ou sans l'optimiseur. La cause est le code natif
des traductions de l'étage 2 : 25 % d'instructions de la VM en moins, mais 2,43 instructions par
cycle contre 3,46 et 3,6 fois plus d'erreurs de prédiction des branches. Ce point est sorti de
l'épique, en #427, avec les mesures.

Délier une version qui ne paie pas n'a pas été construit : aucune version mesurée ne coûte plus
que l'original, ni en instructions de la VM (bancs de la CI, étapes 3 à 6), ni en temps réel
(composite). Un mécanisme de mesure avant et après coûterait sur chaque version pour un cas qu'on
n'a pas trouvé.

### Étape 8 : l'outil et le guide (#422, 2026-12-25)

- `Optimizer>>shape` décrit, pour chaque version construite, ce qu'elle doit à l'épique : corps
  par classe de self, gardes d'entrée (valeur gardée et classe), nombre de gardes sur une valeur,
  nombre de sites prouvés par les types. Ces textes sont gardés dans l'`OptimizerEvent` (`shape`)
  et affichés par l'outil « Optimiseur » sous chaque version liée. L'outil affiche aussi le
  décompte des raisons (`Optimizer reasons`).
- En écrivant le test de la note, un défaut de l'étape 5 est apparu : un site dont la classe est
  sûre (garde d'entrée, classe prouvée) prenait le chemin sans garde et n'était pas spécialisé par
  valeur. Ce chemin passe maintenant par `emitValueCallee:…` sans garde de classe. Mesure de
  l'étape 5 inchangée (son programme n'avait pas de garde d'entrée), bancs inchangés.
- Guide `docs/jit.md` : un paragraphe par optimisation, avec un exemple mesuré (gardes d'entrée,
  corps par classe, garde sur une valeur, types prouvés), et l'outil.
- Tests : `shapeOf:` dans `optimizer.st` (gardes d'entrée, corps par classe, garde sur une
  valeur) ; le programme `85-optimizerwarm` vérifie que le texte de l'outil contient les raisons.
### Code natif des traductions : accès mémoire fusionnés (#427, 2026-12-25)

**Constat.** Les traductions du JIT des méthodes rendaient le parseur `MetaGrammar` deux fois plus
lent que l'interpréteur seul, avec 25 % d'instructions de la VM en moins. La cause est la taille du
code machine : `r_primary_MetaGrammar_2` (1 052 octets de bytecodes) donne 13 330 instructions de
la VM et 1,7 Mo de code machine (19 régions de 90 à 100 Ko qui se recouvrent) ; toutes les
traductions ensemble font 22,5 Mo, contre 4,4 Mo pour le runtime. Le temps est étalé, sans point
chaud : 2,43 instructions par cycle contre 3,46, 3,6 fois plus d'erreurs de prédiction des branches,
6,5 fois plus de défauts d'iTLB. Dans l'IR d'une région de 2 000 instructions de la VM : 2 584 blocs,
dont 452 sorties froides. Chaque `Load`/`Store` vérifie sa borne (`adresse + w <= 8 sp`) et chaque
`Add` son débordement, avec chacun sa sortie. Dans cette méthode, 533 des 1 433 `Load` suivent
`Push c; Add`, et 855 lisent une adresse constante (`Push K`, globales du runtime).

**Fait** (`src/vm/jit.rs`, sans changer la sémantique de la VM ni le compte d'instructions) :
- `Push c; Add; Load*` et `Push c; Add; (Push | LoadLocal); Store*` dans un même bloc : une seule
  garde à l'ip du `Push`, `a + c + w` en non signé avec la limite que l'accès aurait. Un `a + c` qui
  déborde en signé passe 2^63 en non signé, donc au-dessus de toute limite. `c` passe dans le mode
  d'adressage. En cas d'échec, l'interpréteur refait les instructions et rend la même erreur
  (`fused_access`).
- Les accès à adresse constante d'un bloc sont vérifiés une fois, à l'entrée du bloc, pour le plus
  grand `K + w`, contre `8 (sp0 - need)` : les cellules sous la profondeur `-need` ne sont jamais
  touchées par la pile du bloc. La garde est plus stricte que l'interpréteur ; si elle échoue,
  l'interpréteur fait le bloc (`const_guard`).
- `VM_JIT_NOFUSE` coupe les deux, pour comparer.

**Mesure** (IR de la région de `r_primary_MetaGrammar_2`) :

| | sans | avec |
|---|---|---|
| lignes d'IR | 24 703 | 21 109 |
| blocs | 2 584 | 2 201 |
| sorties froides | 452 | 208 |
| `sadd_overflow` | 119 | 30 |
| `uadd_overflow` | 263 | 108 |

Le temps réel n'a pas pu être mesuré : la machine était chargée par d'autres programmes.

**Reste.** La frontière de chaque bloc de la VM (vérification du compte et sortie associée : 714
sauts et 630 branches dans la région), les locaux écrits puis relus aussitôt, et le recouvrement des
régions.

**Tests.** Cas des accès fusionnés dans `the_jit_preserves_state_when_branching_out_of_a_region`
(`tests/jit.rs`) : lecture et écriture, cellule encore gardée en registre, hors de la pile, addition
qui déborde, base négative, adresses constantes dans et hors de la pile, régions de 1 et de 2 000
instructions ; même journal, même erreur, même compte, même `sp`, même `ip`, même pile.

**Suite (même jour).** La sortie de la vérification du compte à l'entrée de chaque bloc est
marquée froide. Dans un bloc, un `LoadLocal k` qui suit un accès à la même cellule reprend la
valeur en registre ; la liste blanche des instructions sans écriture en mémoire (`may_write`)
borne cette reprise. Cela fait peu de chargements en moins (1 092 → 1 066 dans la région), parce
que les blocs sont courts (un saut toutes les 10 instructions environ). Tests : local relu après
une écriture par adresse qui le désigne, local relu deux fois.

**Mesures en temps réel** (parseur, 30 tours, même binaire, `VM_JIT_NOFUSE` pour comparer) :
276-280 ms avec la fusion, 274-279 ms sans ; l'interpréteur seul fait 136 ms. Aucun gain mesurable.
L'analyse « topdown » (12 tours) explique pourquoi :

| | traductions | interpréteur seul |
|---|---|---|
| micro-opérations retirées | 16,06 G | 15,85 G |
| cycles | 7,13 G | 5,09 G |
| latence d'approvisionnement | 27 % | 7,8 % |
| attente du cache d'instructions (données) | 963 M | 138 M |
| attente de la traduction d'adresses (tag) | 633 M | 46 M |
| parcours de l'iTLB | 219 M | 4 M |

Le travail utile est le même ; l'écart vient presque tout entier de l'approvisionnement en
instructions. Il faudrait diviser l'empreinte du code (plus de 10 Mo) par 10, pas la réduire de 15 %.

**Essais écartés.**
- Régions plus petites (`VM_JIT_REGION` à 500, 200, 100) : plus lent, à cause des passages d'une
  région à l'autre.
- Code des régions copié dans une seule arène contiguë avec `MADV_HUGEPAGE` : aucune grande page
  obtenue (mémoire à la fois inscriptible et exécutable, réglages du noyau), pas de gain.
- Un fournisseur de mémoire propre pour Cranelift n'est pas possible : `JITMemoryKind` n'est pas
  exporté par cranelift-jit 0.131.

**Taille maximale des traductions : 1 500 → 400 octets de bytecode.** C'est ce qui divise
l'empreinte du code natif. Mesures en temps réel, mêmes sources, trois binaires (`taskset`, tours
21 à 30 du parseur) :

| réglage | parseur | composite (#315) |
|---|---|---|
| 1 500 octets (avant) | 262-263 ms | 1,26-1,44 s |
| 400 octets, sauf les méthodes à boucle | 175-184 ms | 1,29-1,31 s |
| 400 octets | 134-156 ms | 1,26-1,31 s |
| interpréteur seul | 114 ms | 1,39 s |

L'exception pour les méthodes à boucle (un saut arrière) n'aide pas : les grandes règles du parseur
bouclent toutes (répétitions de la grammaire), sans que leur code natif soit réexécuté assez pour
payer. Sur dix bancs en temps réel (collection, compile, editor, ocollection, dictionary, strings,
numbers, loop, grammar, pixels), 400 octets est égal ou meilleur, au bruit près (environ 10 %).
En instructions de la VM, grammar, compile, collection, ocollection, editor, composite, dictionary
et strings restent sous leur ligne de base. Le découpage des grandes règles des grammaires est
gardé (méthodes de 1 500 octets au plus) ; `43-stjit` et `43-stjit-asm` relèvent la limite le temps
du test, pour couvrir encore la traduction des grandes méthodes, et ne comptent que les refus
survenus pendant le test.

**Correction après la CI : les méthodes à boucle restent traduites jusqu'à 1 500 octets.** Avec 400 octets pour toutes les méthodes, deux bancs régressaient en instructions de la VM (icons +22 %, windowmove +8 %). `RecipeBuilderTest>>testDeriveCommandMakesAChildSnapshot` dépassait son heure de temps virtuel. Les méthodes en cause bouclent serré et sont réexécutées sans cesse : `Sha256 class>>block:at:schedule:state:` (951 octets), `ImageWriter>>write:on:` (833), `IconPath>>command:` (600), le rastériseur. Règle retenue :
- une méthode avec un saut arrière est traduite jusqu'à `stjit-max-bytes` (1 500) ;
- une méthode sans boucle l'est jusqu'à `stjitMaxStraight` (400, constante).

En temps réel, le parseur fait alors 175-184 ms (262 avant, 114 pour l'interpréteur seul) ; icons et windowmove sont égaux.

La taille du corps de boucle ne sépare pas les deux familles : 39 à 410 octets dans le rendu, 33 à 664 dans le parseur. Le reste de l'écart du parseur relève de l'épique #437 (IR SSA).

### IR SSA, étape 0 : format, vérificateur, interpréteur de référence (#429, épique #437, 2026-12-25)

**Pourquoi.** #427 a montré que le code natif des traductions perd son temps à aller chercher les
instructions. Il y a environ 13 instructions de la VM par octet de bytecode et plus de 10 Mo de code,
parce que chaque étape (texte Lisp, machine à pile, régions Cranelift) efface ce que savait la
précédente. L'épique #437 donne au JIT des méthodes une IR SSA en Smalltalk, vérifiée par la VM,
abaissée en une étape et gardée dans l'image.

**Fait** (`st/kernel/85-optimizerssa.st`) :
- **Format, version 1.** Blocs de base à paramètres (SSA sans phi), une valeur typée par instruction
  (objet, entier brut, booléen brut), 25 opérations au niveau objet. Les états de désoptimisation sont
  des cadres d'origine dont les cases désignent des valeurs SSA.
- **Vérificateur.** Lecture bornée par ce qui reste à lire, dominance par ensembles (point fixe), et
  gardes qui dominent chaque champ lu et chaque entier déballé. Les états sont confrontés au
  vérificateur des bytecodes : pc d'une instruction, nombre de cases, profondeur de pile.
- **Interpréteur de référence.** Il s'exécute dans l'activation d'une méthode tremplin liée à la
  place de l'originale (`linkOptimized:for:dependencies:`). Le miroir de désoptimisation exige que le
  premier cadre remplace en place une activation de même sélecteur, même classe et même receveur,
  d'où le tremplin, qui a autant de temporaires que la méthode d'origine plus sa pile.
- **Constructeur et désassembleur.**

**Tests** (`tests/sunit/optimizerssa.st`, 15). Une boucle `to:do:` écrite à la main donne les
résultats de la méthode. Une garde d'entier qui échoue reprend au début (limite flottante). Un
débordement de `factorial:` au 21e tour reprend à la tête de boucle avec les valeurs de l'IR, et la
méthode d'origine finit en grands entiers. Les champs sont lus sous garde de classe, et une garde qui
échoue passe par l'envoi d'origine ; les erreurs sont celles de l'origine. Neuf refus du vérificateur.
300 mutations d'octets sont acceptées ou refusées par une `SsaError` seulement. Cible de fuzz `ir`.

**Pas encore** :
- l'IR n'est connue que du Smalltalk : le format entrera dans le contrat runtime ↔ image quand la VM
  le lira (étapes 3 et 5) ;
- pas de blocs ni de retour non local : ils viendront avec l'optimiseur (étape 1), qui les met en
  ligne.

### IR SSA, étape 2 (première partie) : traduction générale des bytecodes (#431, épique #437, 2026-12-25)

**Ordre changé.** L'optimiseur produit des bytecodes optimisés qui reprennent tout le jeu de
bytecodes : blocs créés, variables partagées avec des blocs, retour non local, globales, envois à
`super`. L'IR devait donc d'abord couvrir tout ce jeu, ce que fait la traduction générale.
L'optimiseur produira ensuite la même IR (étape 1).

**Fait** :
- **IR étendue** : cases de l'activation (cases partagées), variables d'instance, globales, envoi à
  `super`, fermetures, cases d'un contexte englobant (seulement les accès que la méthode d'origine
  fait), retour non local. Une case `nil` d'un état garde la case de l'activation ; -1 au sommet de
  la pile d'un état d'envoi désigne la valeur rendue.
- **`SsaTranslator`.** Les temporaires deviennent des valeurs SSA passées d'un bloc à l'autre en
  paramètres. Les cases partagées sont calculées d'après les accès des blocs littéraux, imbriqués
  compris. Envois avec leur état « pendant l'envoi » ; sauts conditionnels par `TOBOOL`, qui
  désoptimise au saut sur une valeur qui n'est pas un booléen.
- **Constructeur.** Il renumérote les valeurs à l'écriture : il les numérote à leur création, le
  format dans l'ordre des blocs. Ce défaut faisait refuser 8 700 méthodes.
- **Vérificateur.** Dominateurs immédiats (Cooper, Harvey et Kennedy) au lieu d'ensembles : la
  traduction et la vérification de tout le noyau passent de 607 à 114 s, par le code Smalltalk seul.
- **Tremplin.** Il crée les fermetures des blocs littéraux avec l'activation pour contexte englobant
  (un `^` dans un bloc rend depuis la méthode). Il n'existe pas de primitive Smalltalk pour créer une
  fermeture sur une activation donnée, et je n'en ai pas ajouté.

**Mesure.** 20 556 méthodes du noyau : 20 536 traduites et acceptées par le vérificateur ; 20
refusées, toutes pour `thisContext` (l'interpréteur de référence y verrait sa propre activation).

**Tests.** Quinze méthodes traduites et liées donnent le résultat ou la classe d'erreur de leur
origine : boucle, limite flottante, retour non local depuis un bloc, case écrite par un bloc,
variable d'instance, globale, valeur qui n'est pas un booléen, `whileFalse:`, cascade, intervalle,
`super`, division par zéro. Toutes les méthodes de huit classes du noyau se traduisent et se
vérifient.

**Reste pour l'étape 2** : l'abaissement, partagé avec l'étape 1.

### IR SSA, étape 2 (deuxième partie) : abaissement en méthode optimisée (#431, 2026-12-25)

**Choix.** L'IR s'abaisse en bytecodes optimisés, le format que l'optimiseur produit déjà. La méthode
obtenue se lie à l'originale comme une version de l'optimiseur. L'interpréteur, le JIT de l'étage 2
et la page web l'exécutent sans changement, et la désoptimisation passe par les mêmes `DeoptPoint` et
la même `DeoptMap`. L'abaissement direct en code natif, qui doit régler l'empreinte de #427, reste
l'étape 3.

**Fait** (`SsaLowering`, `SsaCode>>lowered`, `linkLowered`) :
- **Valeurs.** Constantes, receveur et arguments sont repoussés à chaque usage. Les valeurs sans effet
  (déballage, emballage, booléen en objet) prennent la place de leur opérande. Les autres ont une
  case, attribuée par balayage linéaire sur des intervalles en enveloppe : vivacité par blocs,
  lectures des états de désoptimisation comprises.
  - Une valeur reprend la case de celle qui meurt à l'instruction où elle naît : les opérandes sont
    poussés, et un état est lu, avant que le résultat soit rangé.
  - Un paramètre et l'argument qui lui arrive préfèrent la même case.
  - Une valeur lue une seule fois, par la première poussée de l'instruction suivante, reste sur la
    pile.
- **Arithmétique entière.** Elle passe par `INT_ARITH` : un débordement y donne le grand entier que
  l'origine calcule, ce qui vaut la désoptimisation que l'IR prévoit.
- **`TOBOOL`.** Suivi du `BRANCH` qui le lit seul, il devient le saut conditionnel lui-même, avec le
  `mustBeBoolean` de l'origine.
- **Constructeur.** Il retire les paramètres triviaux, comme une construction SSA minimale (Braun et
  al.). La traduction passait toutes les cases d'un bloc à l'autre.

**Pièges** :
- `TEST_CLASS` laisse la valeur et empile le booléen par-dessus ; le vérificateur exige deux cases de
  pile de réserve (`stack - 2`).
- **Défaut latent du JIT de l'étage 2.** Il prend tout saut arrière pour une boucle. Le vérificateur
  accepte un saut arrière ordinaire, mais une méthode dont les blocs d'arête remontaient vers des
  blocs placés avant eux rendait un résultat faux une fois traduite (juste à l'interpréteur,
  `--st-jit 0`). Les blocs sont donc disposés en ordre postfixe inverse.
- **Tas des conteneurs.** Le noyau occupe 22,2 Mo des 24 Mo du modèle des conteneurs. Les classes de
  l'IR y prenaient 240 Ko, et `tests/stl/99-world-load.st` voyait le tas plein avant le quota de
  mémoire Lisp : les symboles prennent d'abord leur mémoire Lisp dans les blocs libres laissés par le
  démarrage du modèle. Elles sont donc hors du modèle de `World` (`World hostOnlyFileNames`).
  Renommer le fichier en `99-x…` n'y suffisait pas : `World fromTemplate:` démarre une VM enfant sur
  tous les fichiers du noyau.

**Mesures.** 16 178 méthodes du noyau sans primitive : 16 158 abaissées en versions que le runtime
accepte (vérification des versions optimisées), 20 refusées (`thisContext`). Code abaissé : 1 382 689
octets contre 1 010 098 pour l'origine (+37 %). Exemples :
- une boucle `to:do:` : 66 octets contre 59 (116 avant les réductions) ;
- `gcd:with:` : 55 octets, 7 cases (115 octets et 14 cases avant).

**Tests.** Les quinze méthodes d'exemple donnent le résultat ou la classe d'erreur de leur origine,
par l'interpréteur de référence et par la version abaissée liée. Toutes les méthodes de huit classes
du noyau s'abaissent en versions acceptées. Une garde d'une version abaissée reprend dans l'originale.

### IR SSA, étape 1 : l'optimiseur produit de l'IR (#430, épique #437, 2026-12-25)

**Choix.** L'optimiseur garde son émission de bytecodes optimisés, et sa version est traduite en IR.
Il ne la construit pas directement. Ses `DeoptPoint` disent déjà, à chaque endroit où la version peut
reprendre dans l'origine, d'où vient chaque case de chaque cadre : ce sont les états de l'IR. Réécrire
l'émission de l'optimiseur (2 000 lignes, marques, portées, objets remplacés par des cases) pour
produire l'IR directement ne changerait pas le résultat, et l'IR traduite sert déjà aux étapes 3 à 5
(abaissement natif, image).

**Fait** :
- `SsaTranslator translateVersionOf:` : la version de `Optimizer new build:`, traduite, avec les
  dépendances de l'optimiseur. Une redéfinition défait donc la version abaissée liée, et la lecture de
  validité aux sauts arrière désoptimise.
- `SsaCode>>layout` : la méthode dont l'IR a la disposition des cases (la version, plus de
  temporaires que l'origine, blocs littéraux réécrits). `method` reste l'origine (cadres, liaison).
  Le tremplin de l'interpréteur de référence a les cases de la plus grande des deux.
- Traduction des bytecodes optimisés, avec les états venus de la carte et des points :
  - `TEST_CLASS` suivi d'un saut donne `ISCLASS` puis `BRANCH` ;
  - `PUSH_IVAR_OF` et `STORE_IVAR_OF` donnent `FIELD` et `SETFIELD` ;
  - `INT_ARITH` donne un envoi, et `==` (scellé, sans point) donne `IDENT` ;
  - les trois désoptimisations (`#deoptimize:` et son point littéral, `#deoptimize` et
    `#deoptimizeUncommon` par la carte) donnent `DEOPT` ou `DEOPTUNCOMMON`.
- Ops nouvelles : `ISCLASS v l` (6, booléen) et `DEOPTUNCOMMON d` (35, fin de bloc).
- Références d'état (`SsaRef`) : `#(#aslot k)`, `#(#object id classe refs)`,
  `#(#closure méthodeDeBloc n)`, et l'indice du cadre englobant d'un bloc. Le vérificateur contrôle
  chacune (case dans l'activation, autant de variables que la classe, méthode de bloc, englobant plus
  extérieur), l'interpréteur et l'abaissement les rendent aux sources de `DeoptFrame`.
- Profondeur de pile des cadres extérieurs : `depthAt: pc` moins la valeur que rend l'envoi vers le
  cadre suivant.
- Garde d'arête : un `BRANCH` sur `ISCLASS` garde la valeur dans le bloc vrai, s'il n'a pas d'autre
  prédécesseur (la traduction passe par un bloc d'arête).
- Abaissement : `ISCLASS` fusionné à son `BRANCH` (`TEST_CLASS`, la valeur retirée sur chaque arête),
  `DEOPTUNCOMMON` par `PUSH_CONTEXT`, `SEND #deoptimizeUncommon` et son point dans la carte.

**Pièges** :
- **Saut conditionnel sans point.** Un saut sur une valeur qui ne sort pas d'un envoi (globale lue,
  validité) n'avait pas de point. L'optimiseur en note un désormais à chaque saut conditionnel de
  l'origine (`emitJumpInstruction:in:depth:`), sauf s'il y en a déjà un au même pc (suite d'un
  envoi). C'est aussi la reprise d'une activation arrêtée dans `mustBeBoolean`, que
  `deoptimizeChainFrom:` laissait optimisée faute de point. La validité aux sauts arrière prend
  l'état de la désoptimisation qui la suit.
- **Lecture de champ sans garde.** Un site prouvé (`provenSites`) lit par `PUSH_IVAR_OF` sans test :
  le runtime vérifie à l'exécution (erreur fatale sinon). L'IR exige une garde de classe qui domine,
  donc ces versions sont refusées pour l'instant.

**Mesures** (charge courte : compilation, dictionnaires, collections, chaînes, `--st-jit 1`) : 80
versions, 74 traduites, vérifiées et abaissées (une version abaissée que le runtime accepte), 6
refusées (lecture de champ sans garde). Les 66 IR des méthodes encore profilées liées toutes ensemble
donnent le résultat de l'origine, abaissées comme interprétées. Bancs `loop`, `collection`, `blocks` :
sous leur ligne de base (les points nouveaux ne coûtent qu'à l'optimisation).

**Tests** (`tests/sunit/optimizerssa.st`, 25 tests) :
- versions de cinq méthodes (inlining, gardes polymorphes, corps de l'appelée, écritures de variables
  d'instance, débordement d'entier) : traduites, vérifiées, abaissées en versions acceptées, mêmes
  résultats abaissées et interprétées ;
- garde d'entrée qui échoue : `DEOPTUNCOMMON` délie la version et l'activation finit dans l'originale ;
- redéfinition pendant une boucle : la version est défaite, la suite voit la nouvelle méthode ;
- vérificateur : garde d'arête (refusée quand le bloc vrai a deux prédécesseurs), références d'état
  et indice d'englobant mal formés.

### IR SSA, étape 3a : de l'IR au code de la VM (#432, épique #437, 2026-12-25)

Décisions (sur #432) :
- l'IR s'abaisse en Smalltalk directement vers les instructions de la VM, par l'assembleur du runtime
  (`SysRtAsm`) ;
- l'étage 1 (Cranelift) est inchangé, et aucun code Rust n'apprend le modèle objet ;
- installation sans primitive nouvelle : la version abaissée porte son texte (`DeoptMap>>vmText`), et
  la primitive de liaison (miroir racine) l'assemble en traduction de la version (`optVmText:`).

Fait :
- `SsaLowering>>vmText` : valeurs en locaux, envois rangés selon la vivacité, sorties vers la
  version, entrées aux blocs et aux reprises.
- Répartition par `while` imbriqués sur les boucles, blocs relais sautés.
- `LOOPCHECK d` : il porte l'état de la tête de boucle (méthode) ou de la lecture de validité
  (version).

**Pièges** :
- **Sortie sans progrès.** `return 1` garde le piège de la traduction : une sortie au pc d'une entrée,
  avant d'avoir rien fait, revenait là sans fin. Les sorties rendent donc 0 : l'interpréteur fait une
  instruction et rappelle la traduction, qui n'a pas d'entrée là.
- **Interruption.** Le runtime ne livre une interruption qu'entre `sti` et `cli`. Sortir à
  `LOOPCHECK` sans la livrer bouclait.
- **`opt-map-class`** est la classe du dernier littéral de la première version liée. Ce peut être un
  tremplin, dont le dernier littéral est un symbole. Seule une table de pointeurs à cinq champs est lue.
- **`super`** : `stjit-send!` avec un cache en ligne cherche par la classe du receveur. Un envoi à
  `super` passe donc 0, comme l'étage 2 (sinon, récursion sans fin).
- **`Set>>copy`** partage son stockage : les ensembles de vivants se copient par `Set withAll:`.

**Mesures** (instructions de la VM, la même version liée avec son texte IR ou avec la traduction
ordinaire de ses bytecodes) :

| méthode | texte IR | traduction ordinaire | écart |
|---|---|---|---|
| `loop:n:` (20 × 1000 tours) | 6,7 M | 13,9 M | −52 % |
| `bumps:n:` (20 × 1000) | 4,2 M | 13,8 M | −69 % |
| `doubling:n:` (2000 × 10) | 8,0 M | 10,3 M | −23 % |

Bancs `loop` et `blocks` : inchangés (342 et 2330, sous leur ligne de base ; le chemin de production
de l'optimiseur ne passe pas encore par l'IR).

**Tests** : `testVmTextIsAssembledAtLink` (texte présent, traduction posée par la liaison, mêmes
résultats, boucles longues). La suite `optimizerssa` passe toutes ses versions abaissées par le texte.

Le texte porté par la version a ensuite été remplacé (étape 3, ci-dessous) : la décision de
l'utilisateur est de porter des octets, pas du texte.

### IR SSA, étape 3 : SsaMethod traduite par le runtime, bascule de l'optimiseur (#432, 2026-12-26)

Décision (sur #432, après 3a) : `SsaCode` devient `SsaMethod`, objet de premier rang de l'IR comme une
`CompiledMethod`, porté par la version et plus tard par l'image. Le runtime traduit directement ses
octets en code de la VM, sans texte (le texte ne reste que pour la mise au point). La disposition des
cases et la vivacité sont rangées dans la SsaMethod et vérifiées.

Fait :
- `SsaPlacement` (dix-neuf tableaux d'entiers, calculés à l'abaissement) : cases, valeurs de base et
  expressions des valeurs ; pc, vivants d'entrée, segments, relais, boucles et paramètres des blocs ;
  pc, sommet de pile, reprise et vivants des instructions ; entrées ; chemins rapides des envois.
- `SysRtJit ssaTranslate:opt:` : vérification de tout ce qui sera lu (`isSsaOk:opt:`), puis émission
  des jetons (`ssaEmit:`), sans allocation ni texte. La table des points porte la SsaMethod
  (`DeoptMap>>ssaMethod`).
- `SsaVmText` écrit en Smalltalk le même texte que les jetons du runtime (vérifié jeton pour jeton sur
  six versions, dont une de 50 Ko) ; `stjit-dump` à 1 imprime le texte de chaque traduction.
- Bascule : `Optimizer class >> lowered:dependencies:` passe chaque version par l'IR (traduite,
  vérifiée, abaissée), avec la version ordinaire en repli (raison `#irRefused`) ;
  `Optimizer lowersThroughIr: false` la coupe.

**Pièges** (trouvés par la bascule ; les tests de 3a ne passaient pas par ces chemins) :
- **Collecte dans `stjit-send!`.** Il fait `gc-check!` avant de relever `gc-moves` : une collecte
  mineure à ce moment déplace le contexte, et l'envoi rend 0 quand même. La traduction gardait
  l'ancienne adresse de `c` (et de `s`, `l`) et rangeait ses valeurs ailleurs. La traduction ordinaire
  relit tout après chaque envoi. Après un envoi, la traduction rend donc la main quand `gc-moves` a
  changé (l'envoi est fait, la reprise relit les cases).
- **`TOBOOL` fusionné.** Il n'a pas d'usage pour la vivacité des bytecodes (le saut lit son opérande),
  mais la traduction teste son opérande et peut rendre la main là : l'opérande n'était pas rangé, et
  l'interpréteur lisait une case périmée (`nil`, `mustBeBoolean`).
- **Paramètres des blocs.** Une entrée au début d'un bloc ne relisait pas ses paramètres (la vivacité
  d'entrée des bytecodes les exclut). Les vivants d'entrée sont maintenant ceux d'avant la première
  instruction.
- **Mise au point.** Une sortie trompeuse vient vite d'un essai non déterministe : la CLI suit
  l'horloge réelle, et les collectes tombent à des moments différents. Reproduire en optimisant à la
  main après une chauffe (`Optimizer optimize:` après avoir délié la version).

**Vérification** : l'objet du runtime (`SysRuntime objectText`), construit avec l'optimiseur qui passe
tout par l'IR, est identique octet pour octet à celui de la référence. 72 versions sur 80 passent par
l'IR pendant cette construction.

**Carte des versions abaissées** : l'abaissement ne gardait qu'une portée et aucune origine. Le
profileur (`opt-prof-frames!`) n'y voyait plus les méthodes inlinées. Les tests mesurent la profondeur
d'inlining par elle. Les origines viennent maintenant des états de désoptimisation des instructions (une
entrée au début de chaque instruction qui en porte un, chaîne des cadres → portées). Les portées sont
celles de la version de l'optimiseur (`DeoptMap>>adoptScopes:` : elles gardent les inlinées sans état,
comme un accesseur).

**Coût** : au seuil 1 (`testRuntimeQueueTriggersTheOptimizer`), la chaîne de l'IR faisait 90 % du
travail de l'optimiseur : 13,7 milliards d'instructions au lieu de 1,3 pour le même travail (environ
150 millions par version). Le coût était superlinéaire : une version de 571 bytecodes coûtait 354
millions de traduction et 512 millions d'abaissement. Les passes travaillaient en `Dictionary` et `Set`
de numéros de valeurs (`includesKey:` ≈ 3 750 instructions de la VM). Corrigé :
- `simplifyParams` : tableaux indexés par numéro de valeur, liste de travail par paramètre au lieu du
  point fixe sur tous les blocs, chemins compressés ;
- `SsaValueSet` en mots de 60 bits : une union est une vingtaine de `bitOr:` ;
- vivacité de `allocate` par liste de travail (un bloc n'est revu que si l'entrée d'un successeur a
  grandi) ;
- `valueOperands:size:` et `deoptOperand:size:` par table d'opcode.
- traduction : un bloc qu'atteint une seule arête, venue d'avant lui, n'a pas de paramètres (il reprend
  les valeurs de son prédécesseur, qui le domine). Avant, chaque bloc recevait un paramètre par case et
  par valeur de pile, et `simplifyParams` en retirait presque tous ; toute la chaîne payait ce volume.
  La traduction d'une grande version passe de 232 à 104 millions d'instructions.

Traduction et abaissement d'une version de 389 bytecodes : de 569 à environ 300 millions
d'instructions. Le test repasse au seuil 1. Les classes de l'IR (`Optimizer irClasses`) ne sont
jamais optimisées (`isOwnClass:`, qui ne reconstruit plus de liste à chaque appelée). Au contraire
des classes de l'optimiseur (`ownClasses`, seuil propre du JIT d'au moins 1 000 activations), le JIT
les traduit au seuil ordinaire : avec le seuil propre, la chaîne coûtait 13,4 milliards d'instructions
dans le test de la file au seuil 1, au lieu de 9,2.

**Heisenbug de la construction** : une construction par la CLI (horloge réelle) bouclait dans
`class-own-method` sur un sélecteur faux, ou y débordait. L'interpréteur lisait à un mauvais pc après
la sortie d'une traduction. Le défaut allait et venait avec la disposition du code (un fichier chargé
avant, une ligne de `Transcript`). Pour la mise au point, chaque envoi a été forcé à rendre 1, et des
assertions posées dans `op-h-jit` et aux sorties. Ces contrôles n'ont rien trouvé de plus. Le défaut ne
se reproduit plus depuis que les classes de l'IR ne sont plus optimisées (la machinerie de l'IR ne
passe plus par elle-même).

**Tests** :
- `testSsaMethodIsTranslatedAtLink` (traduction posée, mêmes résultats, boucles longues) ;
- `testForgedSsaMethodIsRefusedAtLink` (case hors du cadre, octets coupés, littéral absent, valeur
  hors de la numérotation, placement remplacé : refusés, traduction ordinaire, même résultat).

### IR SSA, étape 2c : les méthodes que l'étage 2 ne traduit pas (#431, 2026-12-26)

**Choix.** L'issue demandait que l'étage 2 traduise par l'IR. Ce n'est pas faisable au seuil du JIT :
la chaîne de l'IR, écrite en Smalltalk, coûte de 100 à 300 millions d'instructions de la VM pour une
grande méthode. L'étage 2 en traduit des milliers, au moment où la méthode devient chaude. La
traduction des bytecodes reste donc le chemin de l'étage 2. L'IR prend les méthodes que l'étage 2
refuse pour leur empreinte, dans le processus de l'optimiseur, hors du chemin chaud.

**Fait** :
- Une méthode sans boucle de plus de `stjitMaxStraight` octets (400, #427) restait à l'interpréteur,
  sans compte : l'optimiseur ne la voyait jamais. Le runtime la met maintenant dans la file de
  l'optimiseur, une seule fois, au refus (elle garde l'état « refusée »). Seulement si l'optimiseur
  tourne et que sa file existe, donc sans allocation pendant la compilation.
- `Optimizer class >> plainLowered:` : quand l'optimiseur la refuse (pas de profil), elle est traduite
  par l'IR sans profil, vérifiée, abaissée et liée comme une version. Le runtime traduit sa
  `SsaMethod`, dont le code est plus compact que la traduction des bytecodes (étape 3a : de 23 à 69 %
  d'instructions de moins). Jusqu'à 600 octets, la taille que l'optimiseur accepte.
- `chooseSites` ne demande plus de retraduction avec profil pour une telle méthode : la retraduction
  remettait son état à « à compter », et elle revenait dans la file à chaque refus.

**Test** : `testStraightMethodTooBigForTheJitGoesThroughIr` (méthode de plus de 420 octets sans
boucle ; liée à une version qui porte sa `SsaMethod`, même résultat, débordement vers les grands
entiers compris).

### IR SSA, étape 4 : la page (#433, 2026-12-26)

**Choix.** Pas d'abaissement de l'IR vers WebAssembly. Depuis l'étape 3, le runtime traduit la
`SsaMethod` en code de la VM, que compile le JIT de la cible : Cranelift en natif, `wasmjit.rs` dans la
page et sous Node. Un abaissement direct demanderait au Rust de connaître le modèle objet (cases,
étiquettes, cadres), ce que la décision de l'étape 3 écarte. C'est le « repli sur l'abaissement » de
l'issue, et il suffit : le JIT WASM a l'interpréteur pour oracle, comme Cranelift.

**Fait** :
- La suite de l'IR (`optimizerssa`, 28 tests) passe sous Node, en wasm32-wasip1 (165 s). Elle entre
  dans le job `wasm` de la CI.
- Temps de la page, sous Node avec le harnais (parseur de MetaGrammar trois fois, temps réel, trois
  lancements en parallèle) : 1,95 s sans JIT des méthodes, 2,26 s avec, 2,17 s avec l'optimiseur et
  l'IR. L'IR rattrape une partie de l'écart, mais le JIT des méthodes ne paie toujours pas dans la page
  (`docs/web.md`). La page garde donc ses réglages : JIT des méthodes et optimiseur coupés.

### IR SSA, étape 5 : l'IR gardée dans l'image (#434, reprend #138, 2026-12-26)

**Choix.** L'image gardait déjà, pour le démarrage à chaud, les méthodes optimisées et leurs profils.
Au démarrage, elles étaient réoptimisées en tâche de fond. Elle garde maintenant aussi la version
abaissée par l'IR : sa table des points porte la `SsaMethod`, et la version est un objet du tas comme
les profils. Au démarrage, la version est liée telle quelle et le runtime traduit sa `SsaMethod`. Il
n'y a ni profilage ni optimisation, et rien de nouveau dans le format de l'image.

**Fait** (`Optimizer class >> remember:`, `relinkRemembered:`) :
- Entrée gardée : `#(méthode profils version contrat)`. La version est nil si elle ne porte pas d'IR.
  Une version de l'étape 2c, sans profil, est gardée aussi.
- Au démarrage, la version n'est liée que si :
  - sa `SsaMethod` est celle de la méthode ;
  - elle vient du contrat de l'image en cours (une IR d'un autre contrat est jetée, jamais
    traduite) ;
  - toutes les méthodes de ses portées sont encore installées (une méthode inlinée redéfinie ou
    recompilée par un changement de forme la rend périmée) ;
  - le juge l'accepte.
- Sinon, la méthode est réoptimisée d'après ses profils, comme avant. Raisons : `#imageIrStale`
  (contrat, méthode inlinée) et `#imageIrRefused` (forme, juge, liaison).
- Le runtime vérifie encore la `SsaMethod` à la liaison (`isSsaOk:opt:`) avant de la traduire.

**Mesure** (trois méthodes, une boucle, un `do:` et des envois) : 125 millions d'instructions pour les
lier depuis l'image, 329 pour les réoptimiser d'après leurs profils (−62 %). Le reste est surtout le
juge, qu'on garde parce que l'IR de l'image n'est pas fiable.

**Tests** :
- `testImageIrIsRelinkedWithoutReoptimizing` : la même version est liée, `#relinked`, même résultat ;
- `testForgedImageIrIsRefusedAndReoptimized` : octets coupés, `SsaMethod` d'une autre méthode ;
  refusées, réoptimisées, même résultat.

Le fuzz de l'IR dans l'image vient avec l'étape 7.

### IR SSA, étape 6 : plus de texte dans le JIT des méthodes (#435, 2026-12-26)

**État trouvé.** Le JIT des méthodes n'appelait déjà plus le compilateur Lisp : la voie 2 (service
de compilation de la VM, op 66) a été retirée à l'étape 10i-1 de #299. Ses traductions sont des flots
de jetons pour `SysRtAsm`. Les fragments qu'écrit `SysRtJit` (`sj:`, environ 250 sites) sont en
notation S-expression, mais `stjit-asm-frag` ne les lit qu'une fois : il range leurs jetons dans une
table par adresse et les recopie ensuite. Ce sont des gabarits de jetons, pas du texte produit. Les
réécrire en constantes de jetons ne changerait rien à l'exécution. Leur texte n'est gardé que sous
`stjit-dump` (mise au point) et pour la voie 3 (job `jit` de la CI, qui écrit le texte refusé).

**Fait** :
- Le texte VM écrit en Smalltalk depuis l'IR (`SsaVmText`, étapes 3a et 3) est retiré : 16 méthodes
  d'écriture (`text`, `vmEmit:segs:`, `vmSend:`, `vmFast:x:y:`…). Il servait à la mise au point, et à
  vérifier jeton pour jeton que le runtime émettait la même chose. Il n'en reste que le calcul de la
  forme de la traduction, renommé `SsaPlan` : expressions, segments, boucles, entrées, rangés dans le
  placement à l'abaissement.
- Pour mettre au point une traduction de l'IR, il reste `stjit-dump`, qui écrit le texte des jetons du
  runtime, et le désassembleur de l'IR (étape 7).

**Critère de l'issue** (« plus aucun appel au compilateur Lisp pour le JIT des méthodes ») : il était
déjà tenu. Il reste ce que vise #310 : les autres usages du compilateur Lisp (unités du runtime,
`Lisp evaluate:`) et le retrait du langage.

**Noms des classes de l'IR dans les conteneurs.** `85-optimizerssa.st` n'est pas dans le noyau des
conteneurs (`World hostOnlyFileNames`). Les étapes 3 et 5 avaient fait nommer à `85-optimizer.st` des
classes de l'IR (`SsaTranslator`, `SsaMethod`). Dans un domaine non interactif, un nom inconnu est
refusé à la compilation : trap 9 dans les conteneurs (programmes `99-world-*`, `58-sandbox-extensions`).
L'optimiseur les trouve maintenant par `Optimizer ir: #Nom` (nil sans l'IR). Corrigé ici, avec les
objets du noyau et du runtime refaits : ceux des commits des étapes 3 à 5 étaient décalés (point fixe).

### IR SSA, étape 7 : outils, fuzz, et un défaut du réarmement des traductions (#436, 2026-12-26)

**Fait** :
- Browser, menu Optimiseur, « Version abaissée (IR) » (`irOfMethod`, par `ToolJob`) :
  `Optimizer irTextOf:` rend le désassemblage de l'IR de la version liée si elle a été abaissée par
  l'IR, sinon celui de la traduction de la méthode (non liée), ou la raison du refus.
- Outil Optimiseur : les versions `#plain` (étape 2c) et `#image` (étape 5) sont rangées avec les
  versions liées (`isOptimization`), avec leur note et la taille de leur IR (blocs, octets abaissés).
- Cible de fuzz `irlink` : la version abaissée d'une méthode, dont les octets de l'IR sont forgés, est
  reconstruite autour de la table forgée et liée. Le runtime la vérifie encore (`isSsaOk:opt:`) : ou il
  la refuse et la version reste aux bytecodes, ou sa traduction donne le résultat de la méthode. Le
  tas reste cohérent. Test court `irlink_smoke`.
- `Optimizer class >> isOwnClass:` cherchait les classes de l'IR par leur nom à chaque appelée (douze
  recherches dans `Smalltalk`) : filtré d'abord par le préfixe `Ssa`.

**Le défaut intermittent de l'étape 3, reproduit par l'étape 2c.** Avec l'étape 2c, la construction
de l'objet du runtime par la CLI (`SysRuntime objectText`, optimiseur actif) échouait à chaque fois,
par « arithmetic overflow » dans `lookup` ou par un `doesNotUnderstand:` absurde (`Array>>mul`), ou
bouclait. Elle passait sans optimiseur, sans le JIT des méthodes (`--st-jit 0`), ou avec la seule voie
2c coupée. Restreinte à une seule méthode (`SysDialect>>r_control`, règle de grammaire récursive), elle
échouait encore. Liée à la main, avec l'optimiseur coupé, à n'importe quel moment de la charge, la même
version donnait le même objet. Toute sonde (journal, assertion dans le runtime) faisait disparaître le
défaut. `ST_GC_VERIFY=1` ne trouvait rien.

La pile désignait `op-h-jit`. Quand une traduction rend 0, il fait faire une instruction à
l'interpréteur, puis remet `ip-code` sur `stjit-trap` si le contexte est le même et qu'il n'y a pas eu
de collecte. Il suppose que `ip-jit` est encore la traduction de la méthode du contexte. Ce n'est pas
vrai si l'instruction est l'envoi d'une primitive qui fait tourner du code jusqu'au bout
(`st-run-method`, 242) et que l'optimiseur (priorité 7) défait la version entre-temps. Le contexte est
rendu par `ctx-load!`, qui pose le piège des versions défaites sans toucher `ip-jit` : celui-ci désigne
encore la dernière traduction du code imbriqué. `op-h-jit` écrasait le piège, et la traduction d'une
autre méthode tournait sur ce contexte, avec ses propres pc. Les traductions ordinaires ne rendent 0
que sans avoir rien fait. Les sorties de l'IR rendent 0 en cours de méthode : le défaut était surtout
atteint par elles, et d'autant plus que la voie 2c en lie davantage, et des méthodes récursives.
Corrigé : `op-h-jit` ne réarme que si l'état du JIT de la méthode du contexte désigne `ip-jit`.

**Sites des caches en ligne.** La traduction des bytecodes n'a de cache en ligne que pour 256 sites
(`sjSite:`) : la zone d'une traduction dans `stjit-arena` ne déborde que de 8192 octets après le
masque, soit 256 caches de 32 octets. La traduction de l'IR numérotait ses sites sans limite. Au-delà de
256, un cache écrivait hors de l'arène, dans la mémoire Lisp qui la suit. Elle s'arrête aussi à 256
(les envois suivants passent par `stjit-send!` sans cache). Test `testIrTranslationWithMoreThan256Sends`
(270 envois).

**`BrowserPane` et la variable `name` héritée.** `92-widgets.st` redéfinit une classe `View` qui
existait déjà (`89-views.st`, vues déclarées) : la `View` du bureau garde les variables de l'autre
(`owner name selectors set`). `BrowserPane` redéclarait `name`. Compilée depuis zéro, elle partageait
la case héritée (`title` à 8). Quand le chargeur recompilait `94-browser.st` au démarrage (fichier changé
depuis l'objet du noyau : ici le menu de l'étape 7), `name` comptait deux fois (`title` à 9,
`refresher` à 11, hors de l'objet). L'objet du noyau écrit ensuite ne démarrait plus (« quick setter:
instance variable out of range »). `BrowserPane` nomme sa variable `key` (son accesseur reste `name`).

**Modèle des conteneurs à 28 Mo.** Le modèle des conteneurs démarre ses fichiers du noyau depuis les
sources dans un tas de 24 Mo. Sur master, il y tenait déjà juste : 22,16 Mo vivants après une collecte
complète, alerte de mémoire basse de niveau 1 au démarrage. L'épique ajoute 0,11 Mo (22,27 Mo ; l'IR
elle-même n'est pas dans les conteneurs) : le démarrage du modèle mourait, tas plein (programmes
`99-world-*` et `58-sandbox-extensions` en trap 9 à la CI, attribués d'abord aux noms de l'IR). Le modèle
par défaut passe à 28 Mo (`World template`, et `99-world-limits` qui fait le même). Dans `99-world-load`,
le conteneur qui crée 100 000 symboles sous un quota de 100 Ko de mémoire Lisp atteint de nouveau le
quota avant le tas plein.

**`85-optimizerwarm`.** Depuis l'étape 5, la version gardée par l'image porte son IR et est liée sans
réoptimiser : l'événement est `#image`, plus `#warm`. Test mis à jour.

**Abaissement par l'IR coupé par défaut.** Le défaut intermittent n'est pas fermé par la correction
d'`op-h-jit`. La construction de l'objet du runtime par la CLI, avec les traductions de l'IR des
méthodes sans profil (voie 2c), a encore échoué deux fois par « arithmetic overflow », après deux
passages réussis. Ce que l'on sait :
- il faut le JIT des méthodes (`--st-jit 0` passe) et des traductions de l'IR liées en cours de route
  par l'optimiseur ;
- liée à la main au même moment, la même version ne le reproduit pas ;
- toute sonde le fait disparaître, `ST_GC_VERIFY=1` ne trouve rien ;
- les tables de placement de 163 versions sont cohérentes avec leurs bytecodes (pc, profondeurs).

Décision : `Optimizer lowersThroughIr` est faux par défaut. L'IR reste entière : traduction, juge,
abaissement, traduction par le runtime, image, outils, fuzz. Ses tests l'ouvrent. La recherche du
défaut et la remise par défaut : #440. La cible de fuzz `irlink` y mène aussi (trap 2 après une
centaine de liaisons dans la même campagne) : son test court est ignoré tant que #440 est ouvert.

### Le défaut intermittent des traductions de l'IR : le piège réarmé par une collecte (#440, 2026-12-26)

**Cause.** Une traduction de l'IR rend 0 au milieu de la méthode (garde, sortie vers l'interpréteur,
fermeture que l'IR ne fait pas). `op-h-jit` remet alors `ip-code` sur les octets de la méthode et fait
une instruction. Si c'est un envoi (ou un `PUSH_BLOCK`), son `gc-check!` peut faire une collecte
mineure, qui finit par `ctx-cache!`. Or `ctx-cache!` réarme le piège du JIT (`ip-code` = `stjit-trap`)
pour une version liée. Les opérandes de l'envoi sont lus après le `gc-check!` : ils viennent alors du
piège, 255 255. Il en sort un sélecteur et un nombre d'arguments absurdes : « bad bytecode », « bad
address » dans `send!`, `doesNotUnderstand:` absurde (`SmallInteger>>do:`, `Array>>mul`), ou une pile
écrasée qui fait tourner `malloc`. Les traductions ordinaires ne rendent 0 qu'avant d'avoir rien fait,
au début d'une instruction sans collecte : seules celles de l'IR y mènent. Il faut une collecte à cet
instant précis : d'où un défaut intermittent, que toute sonde déplace.

**Correction** (`gc-minor-inner!`, `gc-after!`). Si `ip-code` désignait les octets de la méthode avant
la collecte, il les désigne encore après : le piège du JIT ou celui du pas à pas posé par `ctx-cache!`
est remplacé par les octets de la méthode du contexte. Le piège des versions défaites
(`opt-dead-trap`) est gardé. Le piège est réarmé au retour d'`op-h-jit` comme avant.

**Reproduction.** `ProfileNode>>do:` seule abaissée par l'IR, au seuil 1, sous `ST_GC_YOUNG=65536` :
échec vers le 60ᵉ tour de 400 avant, passe après. Le test
`testIrTranslationSurvivesMinorCollectionsAfterItsExits` (`tests/sunit/optimizerssa.st`) lie à la main
une version dont la boucle alloue et crée une fermeture. Le même programme en CLI finit en trap 9 sur
master, même sans `ST_GC_YOUNG`. Avec la correction, la construction de l'objet du runtime par la CLI,
`lowersThroughIr` à vrai, passe dix fois de suite. Les dix objets sont identiques à celui construit
sans l'IR.

**La cible `irlink` : une fuite de `heap-verify`.** Son trap 2 n'était pas l'IR. `SysRtGc heapVerify`
(`Fuzz heapCheck` après chaque entrée) allouait sa table des débuts d'objets, une case par objet, soit
environ 16 Mo pour le tas des harnais, et ne la rendait jamais. Après une centaine d'entrées, la
mémoire Lisp était pleine. La table est maintenant rendue. Le test court `irlink_smoke` n'est plus
ignoré.

### Abaissement par l'IR en deux temps ; encore coupé par défaut (#440, 2026-12-26)

**Où allait le coût.** Au seuil 1, l'écart (accessors 1 613 → 62 050 instructions par unité) n'est pas
une boucle de retraductions : chaque version traduite par l'IR coûte de l'ordre de 0,2 s. Sur
20 méthodes du compilateur, on mesure 100 ms d'abaissement, 61 ms de traduction et 28 ms de juge par
méthode. Le coût est réparti dans tout le traducteur : opérations de collections, états de
désoptimisation parcourus quatre fois par instruction. Aucun point chaud ne vaut plus de quelques
pour cent. Sur `accessors` au seuil 1, les 45 traductions font passer le lancement de 17 s à 28,5 s.

**Deux temps.** Une méthode de la file du runtime (`Optimizer class >> optimizeFromQueue:`) reçoit
d'abord la version de l'optimiseur, liée telle quelle, sans l'IR. Elle est notée en attente dans
`OptimizerState pending` : version -> méthode et dépendances. La liaison passe par la recherche, donc
c'est la version qui est activée. Le compteur de sa traduction (`opt-sample!`, épique #413) part de
zéro : après `opt-countdown` activations de la version, soit environ 40 000 aux seuils du binaire, le
runtime la met dans la file. Avant, l'optimiseur la refusait (`#methodIsVersion`). Maintenant, une
version en attente est abaissée par l'IR et liée à sa place (`relowered:`, compte `#relowered`,
événement `#lowered`, « abaissée par l'IR, restée chaude » dans l'outil). Aucun changement du
runtime. Un appel direct d'`Optimizer optimize:` et le démarrage à chaud abaissent tout de suite,
comme avant. Au seuil 1 (mise au point), le second temps vient presque aussitôt, et la variante de la
CI exerce toujours l'IR.

**Mémoire.** Une version abaissée gardait environ 28 Ko pour une méthode de 100 octets : blocs
décodés 15 Ko, disposition 10 Ko, états 7 Ko. Le runtime ne lit que le code, les littéraux et la
disposition (cases 1, 2 et 8 de la SsaMethod). `SsaMethod>>lowered` rend désormais les blocs et les
types décodés, que `verify` refait à la demande : il reste environ 21 Ko par version.

**Mesures** (`bench/run.sh`, abaissement ouvert ; base / avec l'IR) :

| Banc | Base | Avec l'IR |
|---|---:|---:|
| composite | 2 024 | 2 000 |
| accessors | 2 106 | 2 092 |
| blocks | 2 405 | 2 330 |
| numbers | 42 692 | 42 375 |
| grammar | 340 668 | 333 464 |

Au seuil 1, `composite` (49 s) et `stcompile` (29 s) passent : leurs « échecs » n'étaient que le délai
de `--profile-evals`, qui fait avancer la VM pas à pas.

**Remarque.** Le juge refuse une version qui lit un champ de `self` après l'inlining d'un accesseur
sur `self`, faute de garde de classe qui domine la lecture (« champ 0 sans garde de classe qui le
domine »). Or toute instance de la classe de la méthode a ce champ. Cette version reste donc celle
de l'optimiseur (`#irRefused`).

**Pourquoi l'abaissement reste coupé.** Ouvert par défaut, `optimizer.st` finit en tas plein dans
`testRuntimeQueueTriggersTheOptimizer`, qui lance l'optimiseur au seuil 1. Une réplique de ce test en
programme `tests/stl` et une bissection sur le numéro de la traduction (le harnais est déterministe)
mettent en cause une seule version : celle de `SequenceableCollection>>collect:`, abaissée par l'IR
en second temps. Son profil est monomorphe (`Array new:`, `BlockClosure value:`). Liée seule, elle
s'emballe dès son premier appel, même sur `#(1 2 3) collect: [:x | x + 1]`. Liée puis déliée sans
appel, rien ne se passe. Le texte de sa traduction relu (envois, garde de la boucle, compteur,
sorties) paraît juste. Le défaut ne se reproduit pas en CLI : l'optimiseur n'y obtient pas la même
version. Sans le JIT Cranelift, le programme dépasse le temps permis. L'alerte de mémoire basse et un
processus veilleur n'interviennent pas avant le tas plein. Le défaut et sa reproduction sont repris
dans une issue de suivi.

**Tests.** `testQueueLowersThroughIrOnlyAVersionThatStaysHot` (`optimizerssa.st`) : version sans IR
à la première entrée dans la file, abaissée et liée quand elle reste chaude, même résultat.

### Abaissement par l'IR ouvert par défaut : la validité partagée (#441, 2026-12-27)

**Cause.** La version abaissée en second temps (`relowered:`) partageait son association de
validité (`méthode d'origine -> true`) avec la version qu'elle remplace : la traduction de l'IR
reprend les littéraux de la version de l'optimiseur. Or lier la version abaissée délie l'ancienne,
et `opt-unlink-at!` passe à false l'association de l'ancienne (trouvée par `opt-validity`). La
nouvelle version était donc invalide dès sa liaison. Au premier saut arrière de sa boucle, son
contrôle de validité l'envoyait à `deoptimize:`, et ainsi de suite à chaque appel, tant qu'elle
restait liée. Ces désoptimisations répétées remplissaient le tas. `collect:` le montrait la
première, car l'optimiseur s'en sert lui-même juste après la liaison. L'optimisation directe
(`Optimizer optimize:`) n'avait pas le défaut : elle lie la version abaissée sans version précédente.

**Comment on l'a trouvé.** Les étapes :
- un programme du harnais de 60 s : `collect:` recompilé (traduction neuve, avec profil), optimiseur
  au seuil 1, la boucle s'arrête quand la version porte une SsaMethod ;
- `relowered:` surchargé pour écrire les octets de la version et de la version abaissée, puis un
  bloc qui écrit chaque élément : le bloc n'est appelé qu'une fois ;
- la version abaissée liée sans SsaMethod, ou laissée à l'interpréteur, s'emballe aussi. Ce n'est
  donc ni la traduction de l'IR en code de la VM, ni le texte relu pendant #440 ;
- `deoptimize:` tracé, et la valeur de l'association écrite après la liaison :
  `collect:->false`, le même objet dans les deux versions.

**Correction.** `Optimizer class >> renewValidityIn:` remplace, dans les littéraux de la SsaMethod
juste traduite, chaque association de validité (clé : une `CompiledMethod`) par une copie. Les
contrôles de la version abaissée et `opt-validity` du runtime lisent alors la sienne. Rien ne change
dans le runtime.

**Abaissement remis par défaut** : `OptimizerState >> lowersThroughIr` rend vrai sauf après
`Optimizer lowersThroughIr: false`.

**Tests.** `optimizer.st` passe avec l'IR ouverte par défaut (18 s ; tas plein avant).
`testQueueLowersThroughIrOnlyAVersionThatStaysHot` (`optimizerssa.st`) vérifie de plus que la version
abaissée a une validité vraie et celle qu'elle remplace une validité fausse. Sans la correction, ce
test échoue sur cette assertion. `optimizerssa` et `85-optimizer*` passent. Les variantes et les
bancs sont pour la CI.

### Saut arrière qui ne ferme pas une boucle (#439, 2026-12-27)
Le JIT des méthodes (`SysRtJit sjAnalyze:`) calculait les profondeurs de pile en une seule passe vers l'avant. Le code atteint seulement par un saut arrière, et placé avant ce saut, était vu sans profondeur connue. Il restait à -1, et son `RETURN_TOP` lisait une case hors de la pile : `nil`, ou l'argument dans l'exemple de l'issue. Les régions n'y étaient pour rien, car la répartition par `pc` retrouve un bloc déjà dépassé. L'analyse recommence maintenant ses passes jusqu'à un point fixe, comme le vérificateur des méthodes : une nouvelle passe dès qu'un saut arrière pose une profondeur nouvelle. Le nombre de passes reste borné, car chaque profondeur n'est posée qu'une fois. Test : `tests/stl/43-stjit-backjump.st`, une méthode construite octet par octet et lancée aussi sous `ST_JIT_THRESHOLD=1`. L'abaissement de l'IR garde son ordre postfixe inverse, qui produit du code plus proche de celui du compilateur.

## IR de bas niveau du JIT, LIR (épique #455)

Le JIT des méthodes (étage 2) et l'abaissement natif de l'IR SSA écrivaient leurs traductions en
expressions parenthésées, héritées du compilateur Lisp retiré. L'émetteur direct (`SysRtAsm`) les
découpait en jetons, refaisait un arbre, pliait les constantes et générait les instructions de la
VM. Ce format n'a ni types ni points sûrs explicites. L'épique le remplace par une IR de bas niveau,
la LIR, construite directement par les deux traductions.

### Étape 0 : inventaire et mesures de référence (#447, 2026-12-27)
**Inventaire du format en expressions.**
- **Qui l'écrit** :
  - l'étage 2 (`SysRtJit`, méthodes `sj*`, environ 1 200 lignes) ;
  - l'abaissement natif de l'IR (`ssa*`, environ 500 lignes).

  Ils l'écrivent par 286 appels `sj:` (fragment de texte) et `sjn:` (nombre). Les fragments sont
  découpés en jetons au fil de l'écriture (`SysRtAsm frag:`). Le texte n'est gardé que pour
  `stjit-dump` et la voie stricte (`ST_JIT_EMIT=3`).
- **Les formes** : `define` (une seule fonction sans paramètre), `let`, `set!` (local ou globale),
  `if`, `cond`, `while`, `begin`, `and`, `or`, `not`, `return`, `load`/`store` (mot ou `u8`),
  `sti`, `cli`, `irq-wanted`. S'y ajoutent 17 opérations binaires (`+ - * / mod & | ^ << >> >>>
  = != > >= < <=`) et 3 opérations avec repli au dépassement (`+? -? *?`, troisième argument : la
  valeur de repli).
- **Les noms connus de l'émetteur** :
  - 19 fonctions du runtime : `stjit-send!`, `stjit-special!`, `stjit-nonbool!`, `stjit-int-slow!`,
    `stjit-zone`, `finish-return!`, `attempt-to-assign!`, `gc-check!`, `oop-alloc`, `oop-class`,
    `wb-at!`, `fwd-same?`, `barrier-hit!`, `ctx-touch!`, `ctx-escape-chain!`,
    `op-h-return-home`, `opt-ivar-at`, `opt-ivar-at-put!`, `prim-int` ;
  - une vingtaine de globales : `ip-ctx`, `ip-pc`, `ip-sp`, `ip-lits`, `ip-jit`, `gc-moves`,
    `mc-epoch`, `prof-counting`, `step-proc`, `fwd-live`, `st-nil`, `st-true`, `st-false`,
    `cls-smallint`…

  Les locaux de la traduction sont `c` (contexte), `l` (littéraux), `s` (receveur), `pc`, `p`,
  `q`, `g`, `ej`, `ib`, ainsi que `tv<k>` (temporaires en locaux) et `y<k>` (valeurs gardées des
  régions). `c`, `l` et `s` désignent des objets : ils sont relus après chaque appel qui peut
  collecter (`sj-refresh!`), ce que rien ne vérifie.
- **La génération** suit les règles de l'ancien compilateur Lisp : un local de la VM par liaison,
  réservé à l'entrée, et des expressions évaluées sur la pile de la VM.

**Décisions pour la LIR.**
- **Registres virtuels mutables, pas SSA.** L'IR SSA reste le niveau objet, celui de l'optimiseur.
  La LIR est le niveau machine, comme le code d'une machine avant l'allocation de ses registres. Un
  registre peut être écrit plusieurs fois (`pc`, `tv<k>`, les locaux des boucles). Ses points de
  jonction ne demandent donc ni paramètres de blocs ni copie parallèle : une traduction de l'étage 2
  se fait en un seul passage.
- **Types des registres** :
  - **mot** : entier brut, entier étiqueté ou adresse hors du tas, jamais déplacé ;
  - **objet** : un pointeur que la collecte peut déplacer.

  Le vérificateur refuse un registre objet vivant à travers un appel qui peut collecter. La règle des
  racines devient vérifiée au lieu d'être tenue à la main.
- **Opérandes** : un registre, un immédiat ou une globale du runtime, lue au moment où l'instruction
  la pousse.
- **Ordre d'évaluation** : celui de l'arbre d'origine. Une instruction et ses opérandes s'écrivent
  en ordre postfixe.
- **Générateur** : une valeur écrite une fois, lue une fois et consommée dans l'ordre de la pile
  reste sur la pile de la VM. On obtient ainsi le même code que la génération par arbre. Une valeur
  qui ne l'est pas prend un local. Les autres registres prennent un local de la VM.
- **Chemin de migration** :
  - à l'étape 2, l'émetteur traduit son arbre en LIR puis génère depuis la LIR : toutes les
    traductions existantes passent par la LIR et la suite entière la vérifie ;
  - les étapes 3 et 4 remplacent l'écriture de texte par la construction directe de la LIR ;
  - l'étape 5 retire le découpage, l'analyse et l'arbre.

**Mesures de référence** (sur `correctifs`, cf42cc0).
- **Coût des traductions** : `bench/realtime/jitcost.st`, nouveau programme. Il compile 250 méthodes
  neuves de cinq formes (boucle arithmétique, envois et cascade, blocs et itérateurs, variables
  d'instance et comparaisons, retour non local), puis active chacune deux fois au seuil 1.

  | | seuil 1 (`--st-jit 1 --st-opt 0`) | seuil 0 (`--st-jit 0`) |
  |---|---|---|
  | traductions | 449 (méthodes et blocs), aucun refus | 0 |
  | instructions de la VM | 119 à 123 millions | 14,4 millions |
  | code ajouté | 232 176 instructions (517 par traduction) | 0 |
  | temps réel | 125 à 143 ms | 7 ms |

  Soit environ 235 000 instructions de la VM, et 0,3 ms, par traduction.
- **Exécution** : meilleur de 5 essais après chauffe, en ms (programme du 2026-12-27 : `fib 27`,
  boucle de 3 millions de tours, `inject:into:` sur 1 000 éléments 300 fois, 300 000 additions de
  points).

  | | interpréteur | JIT seul | JIT adaptatif |
  |---|---|---|---|
  | `fib 27` | 228 | 230 | 230 |
  | boucle | 862 | 104 | 107 |
  | `inject:into:` | 372 | 274 | 251 |
  | points | 1 053 | 1 069 | 776 |

- Les bancs de la CI (`bench/check.sh`, `bench/baseline.txt`) restent la référence pour les
  instructions par unité : ils ne doivent pas bouger de plus de 3 %.

### Étape 1 : format, vérificateur et désassembleur (#448, 2026-12-27)
Nouveau module du runtime, `SysRtLir` (`st/kernel/99-xsystemzruntime.st`, `lirSource`).
- **Construction** : `begin`, `newReg:`, `newLabel`, `emit:d:a:b:…`, `place:`. La LIR est rangée
  dans l'arène de la traduction, sans point sûr.
- **Format** : des mots.
  - Une instruction est `[op + 256 n][destination ou -1][n opérandes]`.
  - Un opérande est un registre (`r << 2`), un immédiat (`(v << 2) + 1`, sur 62 bits ; au-delà,
    `konst`), une globale du runtime (`(adresse << 2) + 2`) ou une étiquette (`(k << 2) + 3`).
  - 38 opcodes : `mov`, `load`/`loadb`, `store`/`storeb`, `setg`, `call`, `ret`, `jump`,
    `brt`/`brf`, étiquette, `sti`, `cli`, `irq`, 17 opérations binaires, `neg`, `not`,
    `addo`/`subo`/`mulo` (saut à une étiquette au dépassement) et `konst`.
- **Noms connus** : une table des 19 fonctions (arité, appel qui peut collecter, d'après
  `SysLispFacts collects`) et des 19 globales que l'émetteur nommait (objet ou mot, d'après
  `SysLispFacts roots`).
- **Types des registres** : inconnu, mot ou objet. Le type inconnu sert aux traductions encore écrites
  en texte : aucune règle ne s'y applique.

**Vérificateur** (`SysRtLir verify`, en passes linéaires sur des ensembles de bits) :
1. **Forme** : opcode, nombre d'opérandes (pour un appel : l'arité de la fonction), destination
   exigée ou interdite, genre de chaque opérande, registres dans les bornes, globales et fonctions
   connues. Une étiquette est placée une seule fois, les sauts visent une étiquette placée, et le
   code finit par un retour ou un saut.
2. **Types** : un registre mot ne reçoit ni un objet ni une adresse dérivée d'un objet. Exception :
   le masque des bits bas, `and` avec un immédiat de 0 à 4095. Les comparaisons rendent un mot.
3. **Blocs de base**, puis **écriture avant lecture** : analyse en avant par intersection. Chaque
   registre lu est écrit sur tous les chemins qui y mènent. La destination d'un `addo` n'est écrite
   que sur le chemin sans dépassement.
4. **Points sûrs** : vivacité en arrière. Aucun registre objet n'est vivant après un appel qui peut
   collecter ou une fenêtre d'interruption (`sti`), sauf la destination de l'appel. La règle des
   racines (aucun objet gardé à travers un point sûr) est ainsi vérifiée pour chaque traduction typée.
   Les cartes des points sûrs ne sont pas rangées dans la LIR : elles sont calculées par cette
   vivacité.

**Désassembleur** : `lir 2 registres r0:m r1:o`, puis une ligne par instruction
(`r1 = add r0, 2`, `call gc-check!`, `L0:`, `brf r1, L1`, `setg @ip-pc, r1`).

**Depuis le Smalltalk** : `LispEnvironment runtime lir: octets mode: k`, requête 32 de `lm-query`
(primitive 245, la même confiance que les autres miroirs du runtime). Mode 0 : `nil` si la LIR est
acceptée, sinon le refus avec le mot fautif (`'registre lu avant d''être écrit (mot 10)'`). Mode 1 :
le texte. Octets : mots petit-boutistes `[registres][étiquettes][mots du code]`, un octet de type par
registre complété à 8, puis le code. Ils sont copiés dans l'arène et bornés (4 096 registres,
8 192 étiquettes, 65 536 mots ; ensembles de bits limités à un million de mots).

**Piège de la régénération.** Un appel `Lisp call: 'f'`, ou un appel direct d'un module, vers une
fonction qui n'existe pas encore dans le runtime en place est refusé par la régénération : son objet
de transition est compilé par l'ancien runtime. Il faut régénérer une première fois avec le module
seul, puis ajouter l'appel et régénérer de nouveau. Pour essayer un module sans tout régénérer :
`SysRuntime moduleObjectOf: #SysRtLir` dans un `st --no-image` reconstruit (12 s), qui compile et
vérifie les types du module.

**Tests.**
- `tests/sunit/lir.st` (18 tests) : programmes acceptés (suite d'instructions, deux chemins, boucle,
  globales, appels, constantes), refus avec leur raison (lecture avant écriture, chemin unique,
  étiquette absente ou placée deux fois, fin sans retour, formes, globale ou fonction inconnue,
  autre arité, objet dans un registre mot, objet vivant à travers un appel qui collecte ou une
  fenêtre d'interruption, destination d'un `addo` sur le chemin du dépassement), octets forgés et
  300 entrées tirées au hasard.
- Cible de fuzz `lir` : `tests/fuzz.rs`, `lir_smoke`, trois graines.

### Étape 2 : générateur LIR → instructions de la VM (#449, 2026-12-27)

**Ce qui change.** Toutes les traductions du JIT des méthodes passent maintenant par la LIR.
`SysRtAsm` lit et plie toujours le texte de l'étage 2 et de l'abaissement de l'IR, mais n'en tire
plus le code : son arbre est abaissé en LIR (`SysRtLir fromTree:fix:`, `lir-from-tree!`), puis le
générateur de `SysRtLir` (`generateAt:`, `lir-generate!`) en tire les instructions de la VM.
L'ancien générateur de l'arbre (`genExpr:`, `genEffect:`, `jumpIfFalse:to:`… : 224 lignes) est
retiré. En voie 3 (`stjit-emit` à 3, job `jit` de la CI), chaque LIR passe aussi par le
vérificateur, et un refus s'arrête sur le trap 9 avec son texte.

**Abaissement.** Il suit l'ordre des évaluations de l'ancien `genExpr:`. Les locaux des `let` sont les
registres 0 à `nfix - 1`, toujours en local ; chaque autre valeur est un registre temporaire. Une
feuille (entier sur 62 bits, local, globale) reste un opérande direct, sauf si une expression
suivante n'est pas une feuille : elle est alors copiée d'abord dans un temporaire, ce qui garde
l'ordre des évaluations et celui de la pile. `if`, `and`, `or` en valeur écrivent un même registre
sur chaque chemin ; `+?` devient `addo r, a, b, Ldép ; jump Lfin ; Ldép: r = repli ; Lfin:`. Une
valeur laissée de côté est copiée dans un temporaire jamais lu, que le générateur retire.
`entry:` (renvoi d'une fonction redéfinie) passe de la lecture au générateur.

**Générateur.**
- Un temporaire lu dans l'ordre de la pile y reste entre son écriture et sa lecture : les
  opérandes qui sont sur la pile viennent en tête et en sont le sommet, les autres sont poussés
  après eux (`Push`, `Push` + `Load` pour une globale, `LoadLocal`).
- Une valeur traverse une étiquette sur la pile quand tous les chemins qui y mènent l'y ont mise :
  la pile notée au premier chemin est comparée aux suivants.
- Deux formes de l'arbre sont reconnues. Un saut sur un registre lu deux fois ou plus le garde
  (`Dup`, saut, `Pop` : `and` et `or` en valeur). Un `addo` suivi d'un saut vers la jonction et de
  son étiquette de dépassement donne `AddOvf ; JmpIfFalse fin ; Pop`, comme l'arbre. Ailleurs, un
  `addo` donne `AddOvf ; JmpIfFalse ok ; Pop ; Jump dép ; ok:`.
- Un registre qui rompt ces règles (lu deux fois, absent de la pile, pile différente à une
  jonction) est rangé dans un local, et le passage recommence. Au-delà de 8 passages, tous les
  registres sont des locaux, ce qui réussit toujours. Pour les traductions de l'arbre, aucun
  passage n'est recommencé (mesuré sur `jitcost`).
- Le code inatteignable (après un saut ou un retour, jusqu'à une étiquette visée) n'est plus écrit.
- Lectures par registre et sauts par étiquette sont comptés à la construction (`opnd:`). Le tampon
  de sortie est réservé au pire cas (moins de 3 CN + 16 instructions), sans test d'agrandissement.

**Correction du vérificateur de l'étape 1.** `dstRule:` testait l'intervalle 4 à 14, qui contient
`call` (7), avant le cas de `call` : un appel avec une destination était refusé. Le cas de `call`
passe maintenant en premier, et un test le vérifie.

**Mesures** (`bench/realtime/jitcost.st`, `--st-jit 1 --st-opt 0`, 450 traductions, toutes
acceptées, comparées au commit de l'étape 1 sur la même base) :

| | étape 1 | étape 2 |
|---|---|---|
| instructions | 122,65 M | 178,73 M |
| code ajouté | 232 176 | 224 246 (−3,4 %, code mort retiré) |

Ventilation mesurée en refaisant chaque partie deux fois : l'abaissement coûte environ 32 M et la
génération environ 45 M. Ces 45 M comprennent `entry:`, payé avant par la lecture. Les profils
(`st --profile-callgrind`) ont guidé trois allègements de la génération (195 M → 178,7 M) :
- aiguillage par `caseOf:` ;
- `gemit:a:b:`, `word:` et `pushOperand:` inlinés, la place réservée une fois par instruction ;
- lectures comptées à la construction au lieu d'une passe à part.

Le surcoût est en partie transitoire. La lecture du texte (`frag:`, `token`, `expr`, `form`,
`fold:`…, environ 45 M sur le profil réduit) et l'abaissement de l'arbre disparaissent quand
l'étage 2 et l'IR construisent la LIR directement (étapes 3 à 5).

Bancs courts (`bench/run.sh`, instructions), étape 1 → étape 2 :
- `fib`, `blocks`, `accessors`, `dictionary`, `strings` : identiques à 0,005 % près ;
- `identity` +0,26 %, `ocollection` +0,47 %, `composite` +0,44 %, `gc` +0,06 %, `gcpause` +0,24 % ;
- `collection` +1,9 %, `loop` +3,4 % : ses 233 000 instructions de plus sont le coût de deux
  traductions, pas du code exécuté ;
- `numbers` −1,3 %, `edge` −1,2 %.

**Tests.**
- `tests/sunit/lir.st` : nouvelle classe `LirGeneratorTest` (9 tests) : temporaires sur la pile,
  registre lu deux fois en local, valeur à travers une jonction, `Dup` d'un saut, les deux formes
  du dépassement, code mort, appels et boucles, LIR refusée non générée. Mode 2 de
  `LispEnvironment lir:mode:` : les instructions de la VM tirées par le générateur (origine 0).
- La cible de fuzz `lir` génère aussi chaque LIR acceptée : le générateur ne la refuse jamais.
  Campagne de 60 s sans constat.
- Programmes `tests/stl/43-stjit*`, et familles `stl/1` à `stl/5` au seuil 1
  (`ST_JIT_THRESHOLD=1`) ; voie 3 sur `jitcost` (450 LIR vérifiées).

### Étape 3 : abaissement natif de l'IR SSA vers la LIR (#450, 2026-12-27)

**Ce qui change.** La traduction native d'une version abaissée (`SysRtJit ssaTranslate:opt:`,
appelée par la liaison d'une version de l'optimiseur) n'écrit plus de texte : `ssaEmit:` construit
directement la LIR avec le constructeur de `SysRtLir`. Ses fonctions sont nommées pour le Lisp
(`lir-reg!`, `lir-local!`, `lir-label!`, `lir-place!`, `lir-e0!` à `lir-e3!`, `lir-op!`, `lir-opnd!`),
car un module n'appelle pas directement un autre. Ensuite `lir-run!` vérifie la LIR en voie 3, la
génère et l'ajoute au code de la VM (CODE_APPEND). Ni texte, ni jetons, ni lecture, ni arbre.

**Forme de la LIR.**
- Registres locaux, rangés d'office dans un local par le générateur (`newLocal:`, marque `Loc`) :
  - c (contexte), l (littéraux), s (receveur), ej (entrée), g (`gc-moves`), ib (caches en ligne) ;
  - un registre par valeur calculée de l'IR ;
  - RU, RK (écriture d'un champ), RMul (multiplication) ;
  - les cases des paramètres des sauts.
- Tout autre registre est un temporaire, écrit puis lu une fois dans l'ordre de la pile. Un opérande
  qui n'en est pas un est copié dans un temporaire quand un opérande suivant en est un (`lpre:`,
  `ssaTwo:x:y:`). Les arguments immédiats de `stjit-send!` donnent ainsi les mêmes `Push` que le texte.
- **Les blocs sont des étiquettes.** Le texte simulait le flot par une variable `b`, une boucle
  `while` par boucle de l'IR et un `if (= b n)` par bloc. Chaque numéro de bloc du placement (blocs
  et points de coupure) a maintenant son étiquette, et `(set! b n)` devient un `jump`. Un bloc visé
  mais pas traduit mène à `ret 0`, comme la fin de la boucle d'aiguillage.
- Les entrées comparent `ip-pc`, relisent leurs valeurs et sautent au bloc ; sinon `ret 0`.
- Le pliage des constantes que faisait la lecture du texte est refait pour deux immédiats (`lbin:`) :
  `+`, `-`, `&`, `|`, `=`, `!=`, `<`.

**Bornes du générateur.** Une méthode de 270 envois (`testIrTranslationWithMoreThan256Sends`)
dépasse 4 096 registres : il y a des temporaires par envoi. Les bornes du vérificateur et des
octets chargés restent les mêmes, mais le générateur accepte jusqu'à 16 fois plus (65 536 registres,
un million de mots).

**Mise au point.** `stjit-dump` écrit maintenant la LIR désassemblée (`lir-text`) pour ces
traductions. Exemple, la fin d'une boucle `1 to: n do:` :

```
L38:
  r14 = mov r9
  r15 = mov r10
  r6 = mov r14
  r7 = mov r15
  jump L3
```

**Mesures.** Deux méthodes sont liées à leur version abaissée, et l'on compte les instructions de
la liaison (traduction comprise) et le code ajouté. Comparaison avec l'étape 1 (chemin texte),
mêmes résultats :

| | instructions, étape 1 | étape 3 | code, étape 1 | étape 3 |
|---|---|---|---|---|
| `sum:` (boucle `to:do:`) | 409 693 | 228 242 (−44 %) | 497 | 434 (−13 %) |
| `poly:` (envois, `ifNil:`) | 542 710 | 334 745 (−38 %) | 824 | 663 (−20 %) |

Le gain de code vient des sauts directs entre blocs, qui remplacent l'aiguillage par `b`. Le gain de
temps vient de ce qui n'est plus fait : écriture et lecture du texte, arbre, abaissement de l'arbre.
Les bancs courts (`bench/run.sh`) restent à ±0,25 % de l'étape 2 : l'optimiseur y lie peu de
versions.

**Tests.**
- `tests/sunit/optimizerssa.st` : `testIrTranslationsAreVerifiedLir`. Trois versions de l'optimiseur
  (boucle, champs gardés, envois, débordement) sont traduites en voie 3, chaque LIR vérifiée, avec
  les mêmes résultats. La méthode de 270 envois est de nouveau traduite.
- Suites de l'optimiseur (`optimizer*`, `optimized*`, `deoptimization`) ; `optimizerssa` aussi à la CLI
  en voie 3 (33 tests, toutes les LIR vérifiées).
- Programmes `stl/85`, `stl/43`, `stl/1`, `stl/3` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1` ;
  fuzz `ir` 60 s, sans constat.

### Étape 4 : l'étage 2 écrit la LIR (#451, 2026-12-27)
L'étage 2 (bytecodes → code de la VM) ne produit plus de texte Lisp : `SysRtJit slEmit:len:` appelle directement le constructeur de `SysRtLir`. L'analyse ne change pas : profondeurs, blocs, points de reprise, sites des caches en ligne, et cache de la pile par genres (`sk-*`). Ce qui change :
- **une étiquette par bloc et par point de reprise**. Un saut avant devient un `jump`, un saut conditionnel un `brt`/`brf` direct. Seul un saut arrière range `ip-sp` et ouvre la fenêtre d'interruption (`irq`, `sti`/`cli`, contexte changé → `ret 1`). La boucle de répartition sur `pc` de l'ancien texte disparaît, avec les régions structurées (`sjSseq`, `sjSloop`, `sjSfuse`…) qui servaient à l'éviter ;
- **entrée** : `ip-pc` est comparé aux étiquettes ; un autre pc donne `ret 0`, et l'interpréteur fait l'instruction ;
- **temporaires en registres** : dans une méthode à boucle sans bloc ni `thisContext`, avec au plus 64 temporaires, un temporaire est gardé dans un registre local quand il est lu plus de 4/3 fois le nombre d'envois ordinaires. Chaque écriture va aussi en mémoire, et le registre est relu après chaque envoi. Cela remplace `stjit-tlocal` ;
- **générateur** : un `jump` vers l'étiquette qui le suit n'émet rien ; `add x, 0` est plié ; un chargement à décalage nul n'additionne pas.

Les 52 émetteurs de texte `sj*` sont retirés. Le texte reste lisible par `stjit-dump`, qui écrit maintenant le désassemblage de la LIR. La voie 3 (`stjit-emit` = 3, job jit) vérifie chaque LIR : en cas de refus, elle l'écrit et s'arrête (trap 9).

Mesures (`bench/realtime/jitcost.st`, `--st-jit 1 --st-opt 0`) :

| | étape 3 | étape 4 |
|---|---|---|
| traductions / refus | 450 / 0 | 450 / 0 |
| instructions du lancement | 179 575 925 | 58 581 775 (−67 %) |
| code ajouté (instructions) | 224 246 | 142 342 (−37 %) |

L'essentiel du gain vient de la traduction elle-même : il n'y a plus de texte à écrire, découper, lire, plier et assembler. En voie 3 (avec vérification), le lancement coûte 141 400 399 instructions.

Tests en local : stl/1 à 7 au seuil 1 du JIT, stl/43, jitcost en voies 1 et 3. Le reste est confié à la CI.

### Étape 5 : retrait de l'émetteur par texte (#452, 2026-12-27)
Les deux étages du JIT écrivent la LIR directement : le texte n'a plus de lecteur. Ce qui est retiré :
- le module `SysRtAsm` en entier : flot de jetons, lecteur, pliage, arbre de formes, texte gardé, amorces `stjit-asm-*` ;
- l'abaissement de son arbre dans `SysRtLir` (`lir-from-tree!`, étape 2) ;
- 22 globales de l'étage 2 que plus rien ne lit : `stjit-text`, `stjit-args`, `stjit-strs`, `stjit-tlocal`, `stjit-nregs`, `stjit-nregions`, `stjit-structured`, `sk-reg`, entre autres ;
- leurs tampons (`stjit-rb`, `stjit-rs`, `stjit-re`, `stjit-rh`, `stjit-rend`, `stjit-tc`, `stjit-treads`).

`stjit-dump` écrit le désassemblage de la LIR (`lir-text`). `stjit-asm-refused` garde son nom : il compte les LIR que le générateur refuse. Le contrat de l'image ne change pas, car aucune de ces globales n'est une racine.

Mesure (jitcost, `--st-jit 1 --st-opt 0`) : 450 traductions, 0 refus, 58 541 092 instructions, code ajouté 142 342 (inchangé). Tests en local : stl/43 au seuil 1, suite `lir`.

### Étape 6 : valeurs en registre à travers les points sûrs (#453, 2026-12-27)
Point de départ. Depuis l'étape 3, les valeurs SSA d'une version abaissée sont dans des registres de la LIR (cases de la pile de la VM). Elles ne sont écrites dans le contexte qu'aux sorties et avant un point sûr. Une interruption n'écrit les registres que si elle est vraiment livrée (`irq` vrai). Les sorties de désoptimisation écrivent les valeurs d'après les cartes (`ssaFlush:live:`), puis l'interpréteur reprend.

Défaut corrigé. Après un envoi ou une interruption livrée, une collecte qui avait déplacé des objets (`gc-moves` changé) faisait quitter la traduction : `ret 1`, puis reprise par l'interpréteur jusqu'à la prochaine entrée. Désormais `ssaReload:live:` relit sur place le contexte, les littéraux, le receveur et `gc-moves`, ainsi que chaque valeur vivante depuis sa case, rangée avant le point sûr. La traduction continue. Tant que rien n'a bougé, rien n'est relu, ni les entiers, ni les pointeurs. Seul un contexte changé (autre processus) rend encore la main.

Test : `optimizerssa` `testIrTranslationSurvivesMovingCollections`. Dans une version liée en voie 3, la boucle alloue ; les collectes déplacent le tableau tenu en registre ; le résultat reste celui de l'interpréteur. Vérifié aussi en local, par un script `st` au seuil 1 de l'optimiseur, sous `ST_GC_YOUNG=65536`, `ST_GC_VERIFY=1` et `ST_GC_STEP=200`. Les variantes complètes sont confiées à la CI.

Pas fait : des entiers *détagués* en registre. Toutes les valeurs restent des oops (SmallInteger tagué). Détaguer demanderait de retaguer à chaque sortie d'après le type de chaque valeur, et les opérations rapides gardent déjà leurs opérandes tagués (`addo` sur `b - 1`).

### Étape 7 : guides et bilan (#454, 2026-12-27)
`docs/jit.md` gagne une section LIR : format, registres, vérification, les deux étages, mise au point, mesures. `AGENTS.md` décrit `ST_JIT_EMIT=3` comme la vérification de chaque LIR, nomme `SysRtLir` et ajoute la cible de fuzz `lir`.

Les variantes de la CI ne changent pas :
- le job `jit` (`ST_JIT_EMIT=3`, seuil 1) vérifie maintenant chaque LIR des deux étages ;
- les variantes GC et `ST_OPT_THRESHOLD=1` couvrent la relecture après une collecte (étape 6).

Bilan de l'épique, jitcost (`--st-jit 1 --st-opt 0`), avant et après :

| | avant (texte) | après (LIR) |
|---|---|---|
| instructions du lancement | 178 729 399 | 58 541 092 (−67 %) |
| code ajouté | 224 246 | 142 342 (−37 %) |
| refus | 0 | 0 |

Les bancs (`bench/check.sh`) sont confiés à la CI.

### Suite de l'étape 4 : résultats en registre, fenêtres des blocs (2026-12-27)
**Régression mesurée.** Le minibench du début de session (`s := s + (i bitAnd: 7)` sur 3 millions de tours) exécutait 13 % d'instructions de plus que le JIT par texte : 492 millions au lieu de 435. Dans la LIR, chaque résultat d'une opération arithmétique ou d'un sélecteur spécial était rangé dans sa case. Au point de reprise qui suit, toute la pile était rangée, puis la valeur relue en mémoire. Le receveur et l'argument de `bitAnd:` étaient aussi rangés sur le chemin rapide.

**Correction.**
- Un tel résultat va dans le registre propre de sa case (genre `slReg`, un registre par profondeur, au plus 16) et traverse le point de reprise.
- L'entrée de l'interpréteur à ce point le relit de sa case. Le point de reprise note les cases gardées (`KeepAt`), et chaque entrée a un petit bout de code qui les relit.
- Le receveur et les arguments ne sont rangés que pour l'envoi. Après l'envoi lent, le résultat est relu dans le registre.
- Avant tout appel qui peut collecter (`opt-ivar-at`, `opt-ivar-at-put!`, `barrier-hit!`, `ctx-touch!`, `ctx-escape-chain!`), les registres sont rangés (`slFlushRegs:`).

**Échecs de la CI (PR #457).**
- `95-profile-viewer` (job `jit`) : le nouvel étage 2 n'ouvrait la fenêtre d'interruption qu'aux sauts arrière. Les ticks du profileur ne tombaient donc qu'aux envois et aux entrées, et la ligne `n < 2 ifTrue:` de `fib:` n'avait plus d'échantillon. Chaque bloc hors des boucles ouvre maintenant une fenêtre (`slWindow:d:` : `irq`, et `ip-pc`/`ip-sp` rangés seulement si une interruption attend). Les blocs dans une boucle n'en ont pas : le saut arrière les couvre.
- `99-world-lispmem` (deux jobs) : le module `SysRtLir` (étape 1) grossit le noyau de 60 Ko. Dans l'enfant de 16 Mo, le tas se trouve plein dans le repli de `basicNew:`, qui lève une `Error` que l'enfant ne rattrape pas (« erreur fatale »), au lieu d'une primitive qui arrête la VM (trap 2, « tas plein »). Le programme ne dépend plus de l'allocation qui trouve le tas plein. Il vérifie que l'hôte est intact, que l'enfant meurt de la mémoire ou rend l'erreur, et qu'il repart après la remise à zéro.

Mesures, en instructions de la VM (premier passage du minibench après chauffe, JIT seul) :

| | JIT par texte (master) | LIR avant | LIR après |
|---|---|---|---|
| fib 27 | 522 M | 484 M | 484 M |
| boucle 3M | 435 M | 492 M | 402 M (−8 % / master) |
| inject ×300 | 570 M | 553 M | 547 M |
| points 300k | 1 643 M | 1 595 M | 1 595 M |

jitcost : 64,4 millions d'instructions de traduction (58,5 avant), 158 237 instructions ajoutées (142 342). C'est le coût des bouts d'entrée et des fenêtres.

**Correctif (2026-12-27) : fenêtre d'interruption à une reprise.**
- **Symptôme** : `tui::workspace_defines_a_class_and_a_method` échouait. Le premier do-it du Workspace ne démarrait pas, le bureau devenait inactif, et l'attente sautait jusqu'à la touche programmée à `u64::MAX / 2` (débordement de la VM).
- **Cause** : la fenêtre d'interruption ouverte en début de bloc hors des boucles supposait la pile en mémoire. Or un début de bloc est aussi la reprise qui suit un envoi, où des valeurs restent gardées en registre (`KeepAt`). Une interruption qui changeait de processus ou collectait les perdait.
- **Correctif** : après la fenêtre, les valeurs gardées sont relues de leurs cases (`slReloadKept:`, comme à l'entrée depuis l'interpréteur). Une première version supprimait ces fenêtres ; elle a été abandonnée.
- **Test ajusté** : `stl/88-imageresume` frôlait le maximum du tas de 64 Mo du harnais, avec l'éditeur d'image encore vivant pendant que le vérificateur relisait l'image. Le moindre changement du code produit le faisait tomber en tas plein. L'éditeur est maintenant rendu avant la vérification.
- **Correctif** : pas de fenêtre à une reprise qui garde des valeurs en registre. `95-profile-viewer` passe toujours, avec et sans `ST_JIT_EMIT=3 ST_JIT_THRESHOLD=1`.
## Optimisation de l'IR SSA (épique #467)

### Étape 0 : cadre des passes et mesures de départ (#458, 2026-12-27)
Une IR vérifiée est rechargée dans un `SsaBuilder` (`loadFrom:`). Ses littéraux gardent leur identité, en particulier les associations de validité. Chaque passe de `SsaOptimizer` transforme les blocs. Le constructeur réécrit ensuite l'IR (paramètres triviaux retirés, renumérotation), et le juge la revérifie. Une passe qui échoue, ou une IR refusée par le juge, rend l'IR d'entrée (raison `#irOptRefused`).

Le point d'insertion est `Optimizer class >> lowered:dependencies:`, entre la vérification et l'abaissement. Les passes se coupent par `Optimizer optimizesIr: false`. Test : `optimizerssa testIrOptimizerRoundTripIsIdentity`. Sans passe, l'aller-retour rend les mêmes octets, les mêmes littéraux (identité) et les mêmes états.

Ce que montre l'IR d'une boucle optimisée (`s := s + (p dot: p) + p x`, `dot:` inliné) :
- l'arithmétique reste un `send` avec chemin rapide (pas de `guardint`/`iadd`) ;
- `field 1 0` et `field 1 1` sont lus deux fois ;
- la validité de la version (`loadglobal`, `tobool`) est testée à chaque tour ;
- beaucoup de blocs ne contiennent qu'un saut.

Mesures de départ, en instructions de la VM. Troisième passage du minibench (/tmp/claude-1000/s/849291599284/scratchpad/m/mbi.st), pour que le travail de l'optimiseur ne soit pas compté :

| | JIT seul | JIT + optimiseur |
|---|---|---|
| fib 27 | 484 M | 503 M |
| boucle 3M | 402 M | 402 M |
| inject ×300 | 547 M | 286 M |
| points 300k | 1 596 M | 735 M |

### Étape 1 : pliage, propagation, code mort (#459, 2026-12-27)
Passe `SsaOptimizer>>fold`, jusqu'à un point fixe (au plus 4 tours) :
- **pliage** : opérations entières et comparaisons sur des `intk`, `box`/`unbox` d'une constante, `unbox (box x)` → `x`, `box (unbox x)` → `x`, `tobool (boolobj b)` → `b`, `==` sur des immédiats, `boolobj` d'une condition connue ;
- **envois** de `+ - * < > <= >= = ~= bitAnd: bitOr: bitXor:` sur deux constantes SmallInteger, pliés seulement si le résultat est un SmallInteger ou un booléen. Leurs méthodes sont scellées : le chemin rapide de `SEND_ARITH` ne les cherche pas ;
- **gardes** : un `guardint` sur une constante entière est retiré, une fois ses `unbox` pliés ;
- **branches** : un `branch` à condition connue devient un `jump`. Un bloc atteint par un seul saut est ajouté à celui du saut, ses paramètres remplacés par les arguments. Les blocs inatteignables sont retirés ;
- **code mort** : retrait des valeurs pures sans usage. Les états de désoptimisation nommés par une instruction comptent comme des usages. Une désoptimisation au débordement n'est pas un effet, puisque l'interpréteur ferait le même calcul sans usage ;
- **états** : la table de désoptimisation est compactée, car le juge refuse un état qui nommerait une valeur retirée.

Sur la boucle de l'étape 0 : 19 blocs → 8, 301 → 221 octets. Le minibench ne bouge pas (à 0,02 % près) : l'abaissement retirait déjà les sauts triviaux et les constantes mortes. Cette étape prépare les suivantes, qui ont besoin de blocs fusionnés.

Tests dans `optimizerssa` :
- `testIrFoldsConstants` : `2 + 3 < 10` se plie en un seul bloc qui rend 5, y compris le saut avec argument ;
- `testIrPassesKeepHandWrittenResults` : sommes, factorielle avec débordement, garde qui échoue, autre classe ;
- `testIrPassesKeepVersionResults` : versions du banc abaissées et liées.

Aucun refus sur le minibench. Le premier refus (`at:put:at:`, une erreur de précédence dans la fusion) avait été absorbé par le repli. Le test appelle maintenant les passes sans repli.

### Étape 2 : valeurs communes (#460, 2026-12-27)
Passe `SsaOptimizer>>numberValues`, placée entre deux `fold` (`passes` = `#(#fold #numberValues #fold)`). Elle numérote les valeurs sur l'arbre des dominateurs (Cooper, Harvey et Kennedy). Une seconde occurrence d'une opération pure prend la valeur de la première, qui la domine. C'est aussi le cas de `guardint` et de `tobool` sur la même valeur.

Les lectures de la mémoire (champs, variables d'instance, cases, globales, variables englobantes) et les gardes de classe ne sont numérotées que dans un même bloc. Un envoi, une écriture ou un point d'interruption vide cette table, car un autre processus peut écrire. Une écriture y note sa valeur : la lecture qui suit rend la valeur écrite.

Piège rencontré : la table des valeurs était passée aux blocs dominés par `copy`, et `Dictionary>>copy` partage son stockage. Des frères prenaient alors les valeurs l'un de l'autre. Le juge refusait la plupart de ces IR (« valeur utilisée sans être définie avant »). Une IR qu'il acceptait faisait boucler une méthode du noyau : `st --st-opt 1` ne démarrait plus. La table est maintenant recopiée clé par clé. Test : `testIrNumberingKeepsSiblingsApart`.

Résultats :
- sur 383 méthodes du noyau traduites (OrderedCollection, Dictionary, String, …, Optimizer), aucun refus ;
- sur la boucle de l'étape 0, `p x` et `p y` ne sont plus lus qu'une fois avant les envois, et l'IR passe de 221 à 210 octets ;
- les instructions du minibench ne bougent pas. Les lectures retirées coûtaient peu, et après un envoi le champ est relu, ce qui est conservateur : un envoi lent peut tout écrire. Le gain attendu vient de l'abaissement (étape 3).

### Étape 3 : abaissement plus sobre (#461, 2026-12-27)
Ces changements portent sur la traduction directe de l'IR en LIR (`SysRtJit ssaTranslate:opt:`). C'est elle qui sert aux versions abaissées.
- **Chemins rapides sans valeur d'échec.** `ssaFast:f:x:y:d:else:` saute au chemin lent quand l'addition, la soustraction ou la multiplication déborde. Avant, elle rendait 0, retesté ensuite. Effet : sur un envoi arithmétique, l'échec d'étiquette et le débordement vont droit à l'envoi ; sur `iadd`/`isub`/`imul`, droit à la sortie.
- **Comparaisons et tobool fusionnés avec leur branch.** Le placement a un champ de plus, `fuses` (20 champs, vérifiés par `ssa-ok?`). Les valeurs possibles :
  - 1 : comparaison entière ou `tobool` dont la valeur ne sert qu'au `branch` qui la suit. Une comparaison saute alors directement, sans booléen. Un `tobool` donne `true` → vrai, `false` → faux, sinon la sortie, au lieu de tester deux fois `true` ;
  - 2 : le `branch` absorbé, qui n'est sauté que si la fusion a eu lieu (`FuseDone`) ;
  - 3 : envoi de comparaison à chemin rapide dont la valeur ne sert qu'au `tobool` fusionné qui le suit. Sur deux SmallInteger, il saute à la cible du `branch`, ce qui couvre la condition des boucles `to:do:`.

  Les usages sont comptés sur les opérandes et les états de désoptimisation (`SsaPlan>>fuses`). Le runtime revérifie que l'instruction suivante est bien un `branch` sur la valeur.
- **Arguments en registres.** Un argument n'est jamais écrit. Il est chargé dans un registre au prologue et relu après un point sûr où une collecte a déplacé des objets (`ssaLoadArgs:`). Avant, chaque usage le relisait dans le contexte.

Mesures. Le minibench ne convient plus pour comparer deux binaires : le rythme décide de ce que l'optimiseur fait et quand. Une variation de quelques instructions du noyau changeait inject de 280 M à 114 M. Nouveau banc contrôlé, `bench/realtime/irlowering.st` : l'optimiseur automatique est coupé (`opt-threshold` à 0, le profil des envois reste collecté), la version est construite, passée par `SsaOptimizer` ou non, liée explicitement, puis mesurée en instructions. Résultats, de l'étape 2 à l'étape 3 :

| | étape 2 | étape 3 | sans passes de l'IR (étape 3) |
|---|---|---|---|
| `sum:n:` (boucle, `dot:` inliné), 300 000 tours | 68,1 M | 46,5 M (−32 %) | 49,5 M |
| `pts:` (allocations), 200 000 tours | 789,7 M | 782,7 M (−0,9 %) | 783,0 M |
| `inj:` (`inject:into:`), ×300 | 274,5 M | 264,3 M (−3,7 %) | 264,3 M |

Tests :
- `optimizerssa testIrLoweringFusesBranchesAndKeepsArgs` : fusions 1 et 3 présentes, argument relu après des collectes, LIR vérifiée en voie 3 ;
- suite `optimizerssa` (dont `testIrTranslationsAreVerifiedLir`), `deoptimization`, `stl/85` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1`.

Reste à voir : `fib` n'a pas de version optimisée, et il est 4 % plus lent avec l'optimiseur qu'avec le JIT seul. Le coût vient d'ailleurs (profil des envois). Le prologue remet encore à 0 chaque registre de valeur.

**Optimisation de l'IR, entiers prouvés (2026-12-27, épique #467, prépare #462 à #464).**
- **Constat** : le traducteur ne produisait aucune opération entière. Toute l'arithmétique restait des envois avec chemin rapide, si bien que la sortie des invariants, les intervalles et les entiers détagués n'avaient presque rien à travailler.
- **Traducteur** : un `INT_ARITH` (op 33, entiers attendus par l'optimiseur) sur `+ - * < <= > >= =` devient garde d'entier × 2, opération entière et box, ou comparaison puis boolobj. L'état de désoptimisation refait l'envoi (`reexecAt:selector:slots:stack:` : pc de l'envoi, receveur et argument sur la pile).
- **Passe `promoteInts`** (`passes` = fold, promoteInts, fold, numberValues, fold) :
  - un paramètre de bloc dont toutes les valeurs entrantes sont des entiers prouvés devient entier ;
  - un envoi arithmétique dont un opérande est un entier prouvé, et l'autre aussi ou gardable (argument, valeur du bloc d'entrée), devient garde, opération entière et box ;
  - le pliage retire la garde d'un box et le tobool d'un boolobj.
- **Défaut trouvé en chemin** : une entrée de la version abaissée (début de bloc, reprise) relisait une valeur entière depuis sa case sans garde. Après une désoptimisation, l'interpréteur, qui continue la boucle avec un grand entier, y rentrait par la tête de boucle : résultat faux. Désormais aucune entrée n'est offerte quand une valeur entière ou booléenne doit être relue d'une case (`vmCanLoad:`).
- **Mesures** (banc contrôlé `bench/realtime/irlowering.st`) :

  | Banc | Avant la passe | Après | Sans les passes |
  |---|---|---|---|
  | sum:n: | 46,5 M | 44,1 M | 49,5 M |
  | pts: | 782,7 M | 782,5 M | |
  | inj: | 264,3 M | 264,3 M | |

  Dans la boucle de `sum:n:`, le compteur est un paramètre entier et la comparaison et l'incrément sont `ile` et `iadd`. Il reste la garde de `n` à chaque tour : c'est l'objet de #462.
- **Tests** : `testIrPromotesProvenIntegers` (iadd, paramètre entier, débordements successifs identiques en version abaissée et en IR). `argsAfterGc:n:` compare `s < 0` pour garder une comparaison par envoi rapide (fusion 3). Suites optimizerssa et deoptimization, `stl/85` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1`, 383 méthodes du noyau passées dans l'optimiseur de l'IR sans erreur.

**IR : envois des sélecteurs spéciaux en ligne dans la traduction native (2026-12-27, épique #467).**
- **Constat** : `Set>>add:` coûtait 11 700 instructions avec l'optimiseur lancé au démarrage, 8 400 sans.
  - La version liée de `Dictionary>>slotFor:`, abaissée par l'IR, coûtait 3 400 instructions par appel, contre 1 500 en bytecodes.
  - La traduction native de l'IR (`SysRtJit>>ssaSend:…`) n'avait de chemin rapide que pour `+ - * < <= > >= = ~=`. `size`, `at:`, `at:put:`, `\\`, `//`, `bitAnd:`, `bitOr:`, `bitXor:`, `bitShift:` et `class` passaient par `stjit-send!` : les valeurs vivantes étaient rangées dans le cadre et relues autour de l'appel.
  - La traduction des bytecodes les sert par leur primitive en ligne (`slSpecial:argc:next:d:`).
- **Changement** : `ssaSpecial:p:argc:d:done:site:` fait comme `slSpecial:` :
  - receveur et arguments dans `RR`, `RA`, `RB`, classe dans `RK` ;
  - contrôle du cache en ligne du site : classe, entrée, primitive, époque ;
  - primitive par `slSpecialValue:` ;
  - quand `RV` est nul, l'envoi, cette fois par `stjit-special!` (qui remplit le cache du site) au lieu de `stjit-send!`.
  - La traduction de l'IR alloue maintenant ses registres fixes `RA`…`RS1`. Elle n'allouait que `RU`, `RK` et `RMul`, et les autres numéros restaient ceux d'une traduction précédente.
- **Mesures** (instructions de la VM, CLI, `--st-jit 1 --st-opt 1`) :
  - `slotFor:` isolé : 3 400 → 1 450 (bytecodes : 1 500) ;
  - `Set>>add:` : 11 700 → 7 900 sur `ir-licm` (sans optimiseur : 8 400) ;
  - banc `irlowering` : `inj` ≈ 260 M → 55,8 M ; `sum` et `pts` inchangés ;
  - `Set>>add:` sur `ir-optim` : 11 800 → 8 070.
- **Échecs de la CI de la PR #469** (`testRuntimeQueueTriggersTheOptimizer`, délai dépassé sous GC vérifié et au seuil 1) :
  - Ce n'est pas une boucle. Une sentinelle de priorité 8 a relevé la pile de l'optimiseur : il est occupé, en priorité 7, par l'avalanche du seuil 1 (environ 270 méthodes du noyau, chacune passée par `SsaOptimizer`).
  - Le processus du test reste affamé de 40 à 60 s virtuelles au début. Les collections du noyau ralenties par leurs versions IR y comptaient pour beaucoup, l'optimiseur lui-même s'en servant partout.
- **Test** : `testIrSpecialSendsMatchOriginal`.
  - Receveurs qui passent par la primitive en ligne (SmallInteger, Array, String, ByteArray) et d'autres où elle échoue (grand entier, flottant, indice hors bornes, diviseur nul).
  - Il échoue quand le résultat du chemin rapide est faussé.
**Optimisation de l'IR 4 (#462, 2026-12-27) : sortie des invariants, première forme.**
- **Passe `hoistInvariants`** (entre `fold` et `numberValues`) :
  - les gardes d'entier sur une valeur du bloc d'entrée (argument, receveur, valeur calculée à l'entrée) sont posées une seule fois à la fin du bloc d'entrée, avec l'état d'entrée ;
  - les opérations pures sans désoptimisation (const, intk, unbox, box, comparaisons, ident, boolobj) dont tous les opérandes sont définis à l'entrée y sont déplacées, jusqu'à un point fixe.
- **État d'entrée** : la méthode d'origine au pc 0, pile vide. Il est réutilisé s'il existe (gardes d'entrée du traducteur), sinon construit (arguments, puis nil). La passe ne s'applique que si le bloc d'entrée n'a pas d'effet : opérations pures et gardes seulement.
- **Compromis** : une garde conditionnelle devient inconditionnelle. La version peut se désoptimiser plus tôt, mais ne calcule jamais autre chose.
- **Mesure** (banc contrôlé) : sum:n: 44,1 → 42,9 millions d'instructions, la garde de `n` sortie de la boucle ; pts: et inj: inchangés.
- **Tests** : `testIrHoistsEntryGuards` (plus aucune garde d'entier hors de l'entrée, `n` flottant désoptimisé dès l'entrée, version abaissée et IR identiques). Suites optimizerssa et deoptimization, `stl/85` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1`, 385 méthodes du noyau passées dans l'optimiseur de l'IR sans erreur.
- **Reste pour #462** : les invariants calculés dans la boucle (lectures de champs sans écriture dans la boucle, gardes de classe), qui demandent un état de désoptimisation à l'entrée de la boucle.

**Optimisation de l'IR : profil des sites arithmétiques (#471, 2026-12-27).**
- **Constat** : le profil existait déjà. Le JIT des méthodes tient une entrée par site `SEND_ARITH` (pc qui suit l'envoi). Le chemin rapide n'y note rien, le chemin lent y note la classe du receveur (flottant, grand entier, débordement). Un site resté vide n'a donc vu que deux SmallInteger sans débordement. L'optimiseur n'attendait un entier que de façon statique (littéral, temporaire entier, `size`).
- **Changement** :
  - `Optimizer>>profileTableOf:` garde aussi, sous `#quiet`, les pc des sites vides ;
  - un `SEND_ARITH` dont le site est vide devient `INT_ARITH`, `*` compris, aussi dans une méthode inlinée (profil de l'appelée).
  - Aucun relevé nouveau dans le runtime, aucune primitive.
- **Entrées de la version abaissée** : le refus d'une entrée qui relit une valeur entière faisait finir par l'interpréteur toute boucle contenant un vrai envoi, puisque ces envois reviennent par l'entrée de reprise (`pts:` 781 → 4 800 millions d'instructions). Les entrées portent maintenant le genre de chaque valeur relue (0 objet, 1 entier, 2 booléen ; cinquième élément, validé par `isSsaOk`). `ssaEntryCheck:v:else:` vérifie une valeur entière (SmallInteger) ou booléenne (`true` ou `false`), sinon l'entrée est sautée.
- **Défaut de `numberValues`** : une garde, qui ne produit pas de valeur, rangeait nil dans la table. Elle se croyait toujours la première : gardes d'entier et `tobool` identiques n'étaient jamais dédoublonnés.
- **Mesures** (banc contrôlé, `sum:n:`) : 42,9 → 34,8 millions d'instructions. Le corps de boucle n'a plus d'envoi : `x * p x`, `y * p y` et les additions sont `imul` et `iadd`, chaque champ lu et gardé une fois par tour. `pts:` (781 M) et `inj:` (264 M) inchangés. Sans les passes de l'IR (configuration hors défaut), `sum:n:` passe de 49,5 à 55,8 M : `INT_ARITH` traduit sans pliage coûte plus que l'envoi à chemin rapide.
- **Tests** :
  - nouveau `testQuietArithmeticSitesBecomeIntArith` (produit entier d'après le profil, site qui a vu un flottant resté un envoi, débordement vers un grand entier) ;
  - attentes ajustées : `guardsIn:` ne compte plus les gardes d'entier de l'IR abaissée ; `inlinesBlocks:` cherche un point dans un bloc inliné aussi parmi les littéraux (points des gardes) ; `testRedefinitionFromAnInlinedBodyIsSeenAfterItsSend` vérifie un point à deux cadres ; `argsAfterGc:n:` compare `s < 0.0`.
  - Suites de l'optimiseur (neuf) et deoptimization, `stl/85` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1`, 387 méthodes du noyau passées dans l'optimiseur de l'IR sans erreur.

**Optimisation de l'IR : copie parallèle des arguments de saut (2026-12-27, épique #467).**
- **Constat** : la LIR d'un tour de `sum:n:` copiait les arguments d'un saut en deux temps : tous dans des temporaires (`Scr`), puis chacun dans le registre de son paramètre. Cela faisait dix `mov` au saut arrière pour cinq paramètres, dont trois reçoivent `p`, qui ne change jamais.
- **Changement** : `SysRtJit ssaParallelMoves:` ordonne les copies.
  - Une copie dont la source est sa destination est omise.
  - Une copie est émise dès qu'aucune copie restante ne lit sa destination.
  - Un cycle est rompu par le registre `Scr[0]`, qui garde l'ancienne valeur d'une destination.
- **Mesures** (banc contrôlé) : sum:n: 34,8 → 31,8 millions d'instructions, pts: 780,7 → 779,3, inj: 263,7 → 260,7.
- **Test** : `testIrLoweringSwapsJumpArguments` (deux paramètres échangés à chaque tour : `r24 ← a`, `a ← b`, `b ← r24` ; version abaissée et IR interprétée identiques à l'originale). Suites optimizerssa, deoptimization et lir, `stl/85` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1`.

**Optimisation de l'IR : contrôle de validité laissé aux bytecodes dans une version sans envoi (2026-12-27, épique #467).**
- **Constat** : chaque tour d'une boucle abaissée relisait l'association de validité dans les littéraux, puis la comparait à `true` et à `false`. Cela faisait sept instructions de la LIR par tour de `sum:n:`.
- **Changement** :
  - Dans une version sans aucun envoi (ni op 5, ni op 40), `SsaPlan>>fuseValidityIn:uses:` marque 4 la lecture de la validité, son `tobool` et son `branch`, quand leurs valeurs ne servent qu'à eux.
  - Le runtime revérifie la forme (global, `tobool` sur sa valeur, `branch` sur celle du `tobool`) et n'émet rien. La `branch` devient un saut vers sa cible vraie. Une forme qui ne convient pas est émise normalement, et une valeur omise mais lue quand même fait refuser la traduction par le vérificateur de la LIR.
- **Pourquoi c'est sûr** : la validité ne change que dans un autre processus, donc pendant un point d'interruption. Quand le contexte change, le code natif rend alors la main à l'interpréteur. Une version déliée a son `jitState` mis à `optDeadJit` (`optUnlinkAt:`) : l'interpréteur exécute ses bytecodes, qui ont gardé le contrôle, et désoptimise.
- **Mesures** (banc contrôlé) : sum:n: 31,8 → 28,2 millions d'instructions, pts: 779,3 → 777,5, inj: inchangé.
- **Test** : `testIrValidityAfterReshapeInLoop`. Un processus plus prioritaire change la forme de la classe pendant une boucle de 400 000 tours. Le test vérifie que le changement survient pendant la boucle, que la version est déliée et que le résultat est exact.
- **Limite vue en chemin** : inliner un accesseur envoyé à `self` (`s := s + self v`) donne une IR refusée par le juge (« champ 0 sans garde de classe qui le domine »). Le receveur n'a pas de garde de classe dans la version.

**Optimisation de l'IR : paramètres de bloc morts (2026-12-27, épique #467).**
- **Constat** : la tête de boucle de `sum:n:` avait cinq paramètres. Trois (cases des envois inlinés, nil à l'entrée et `p` au saut arrière) n'étaient lus par aucune instruction ni par aucun état de désoptimisation. Ils coûtaient pourtant trois copies à chaque tour.
- **Changement** : la passe `pruneParams` (dans `fold`) retire ces paramètres et leurs arguments.
  - Un paramètre est vivant s'il est l'opérande d'une instruction autre qu'un saut, ou s'il est nommé par un état.
  - Un argument de saut ne rend sa valeur vivante que si le paramètre qui le reçoit l'est (point fixe).
  - Un paramètre qui ne fait que passer d'un tour à l'autre est donc mort.
- **Mesures** (banc contrôlé) : sum:n: 28,2 → 26,4 millions d'instructions, pts: 777,5 → 773,0, inj: 260,7 → 258,9.
- **Test** : `testIrPrunesDeadBlockParams` (la tête de `loop:n:` ne garde que s et i ; mêmes résultats, version abaissée et IR interprétée). Ont aussi passé : les suites de l'optimiseur, `deoptimization`, `stl/85` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1`, et 387 méthodes du noyau passées dans l'optimiseur.
- **Décompte d'un tour de `sum:n:` après ce changement** : environ 88 instructions de la VM pour environ 33 instructions de la LIR.
  - Le gros du reste est l'arithmétique étiquetée : détaguer et retaguer les opérandes d'une multiplication, ou corriger l'étiquette d'une addition (#464).
  - S'y ajoutent les lectures de champ (adresse puis lecture) et le code de pile du générateur.

**Optimisation de l'IR 6 (#464) : entiers bruts dans le code natif (2026-12-27).**
- **Constat** : un entier restait étiqueté (2n+1) dans son registre. Une somme coûtait un `sub` et un `addo`, un produit `shr`, `sub`, `mulo` et `or`, et un compteur de boucle se retaguait à chaque tour.
- **Représentation** : le registre d'une valeur de base calculée par `iadd`, `isub` ou `imul`, ou d'un paramètre de bloc de type entier, garde 2n (l'entier sans son étiquette).
  - `addo` et `subo` y détectent exactement le dépassement des SmallInteger.
  - Un produit se calcule par `(x >> 1) * 2m`. Le décalage vaut n pour les deux formes, et le dépassement de `mulo` est exact.
- **Conversions** : le runtime décide seul quelles valeurs sont brutes (`ssaNoteRaw:`), d'après l'opération qui les définit et l'octet de type des paramètres dans le code de la SsaMethod.
  - `ssaV:` (opérande objet) retague une valeur brute (`or 1`). `ssaI:` (opérande brut) détague une valeur étiquetée (`sub 1`), ou rend un immédiat pour un littéral.
  - Le rangement dans les cases (`ssaFlush:`, sorties, états) retague, et la relecture (`ssaReload:`, entrées) détague.
  - Une valeur brute n'atteint donc jamais le tas, quels que soient les types annoncés.
  - Les comparaisons gardent une même forme. Deux cas mixtes restent directs : 2a ≤ 2b+1 équivaut à a ≤ b, et 2a+1 < 2b à a < b. La tête d'une boucle `to:do:` compare ainsi un compteur brut à une borne étiquetée sans conversion.
- **Piège rencontré** : le tableau des types de la SsaMethod est plus court que les valeurs de l'abaissement, et il est remis à nil par `lowered`. Le type d'un paramètre se lit dans le code (`nparams types…`).
- **Mesures** (banc contrôlé) : sum:n: 26,4 → 22,8 millions d'instructions (−14 %) ; pts: 773,0 → 773,8 et inj: 258,9 → 259,5, à cause du retaguage d'entiers qui servent d'objets.
- **Test** : `testIrRawIntegersMatchOriginal`, avec valeurs négatives, égalités aux bornes des comparaisons mixtes, et débordement près de `SmallInteger maxVal` et de `minVal`. Le résultat est comparé à celui de la méthode d'origine, pour la version abaissée et pour l'IR interprétée.
  - Une erreur volontaire dans la multiplication fait échouer six tests de la suite : le code natif est bien exercé.
- **Vérifications** : suites de l'optimiseur, `deoptimization`, `lir` ; `optimizerssa` et `stl/85` sous `ST_GC_STEP=200 ST_GC_YOUNG=65536` ; `stl/85` sous `ST_OPT_THRESHOLD=1 ST_JIT_THRESHOLD=1` ; 387 méthodes du noyau passées dans l'optimiseur. `ST_GC_VERIFY` est laissé à la CI (plus de 3 minutes en local).

**IR : accesseur envoyé à self inliné sans garde (2026-12-27, épique #467).**
- **Constat** : une boucle comme `s := s + self v`, dans une classe sans sous-classe qui redéfinit `v`, n'avait pas d'IR. L'optimiseur inline alors l'accesseur sans garde : il s'appuie sur l'analyse de la hiérarchie, et la version dépend du sélecteur. Le juge refusait la lecture (« champ 0 sans garde de classe qui le domine »), et la version restait celle sans IR.
- **Changement** : le vérificateur admet `FIELD` sur la valeur `SELF` pour un champ de la classe de la méthode (`SsaVerifier>>isSelf:field:`).
  - Le receveur est une instance de cette classe ou d'une sous-classe, et une sous-classe ajoute ses champs après ceux de ses superclasses : l'indice reste valide.
  - Le sens reste garanti par l'optimiseur, comme pour la version sans IR.
  - Un changement de forme délie la version.
- **Limite** : l'écriture (`SETFIELD`) reste refusée sans garde, faute d'un test qui l'exerce. Le blocage de `testRuntimeQueueTriggersTheOptimizer`, d'abord attribué à son admission, était l'avalanche de l'optimiseur au seuil 1 : un témoin sans la règle bloquait aussi, selon le rythme (entrée des envois spéciaux ci-dessous).
- **Essai écarté** : généraliser la garde d'arête à un bloc vrai dont les autres prédécesseurs sont des sauts arrière. Les corps par classe de `self` gardent un bloc d'initialisation à prédécesseur unique, si bien que la forme ne s'est pas présentée.
- **Tests** :
  - `testIrInlinesUnguardedSelfAccessor` : pas de garde ; mêmes résultats ; une redéfinition dans une sous-classe créée ensuite délie la version. Il échoue sans la règle.
  - `testIrInlinesSelfAccessor` (avec garde : sous-classe qui ajoute un champ, sous-classe qui redéfinit).
  - `testIrCustomBodiesInlineSelfAccessor` (méthode héritée par deux sous-classes).
- **Correction de test sur `ir-optim`** : `testRuntimeQueueTriggersTheOptimizer` attend la version par une boucle bornée à 2 s, au lieu de 10 ms fixes, trop courts sous `ST_GC_VERIFY`.

**Optimisation de l'IR 5 (#463) : intervalles des entiers (2026-12-27).**
- **Passe `SsaOptimizer>>narrowRanges`**, suivie de `fold`. Elle borne chaque valeur entière : `intk`, `unbox`, `iadd`, `isub`, `imul` et paramètres entiers des blocs.
  - Les bornes sont affinées dans les blocs dominés par une arête conditionnelle `ilt`, `ile` ou `ieq`, quand cette arête est la seule entrée du bloc.
  - Ces arêtes donnent aussi des faits relationnels (`a < b`, `a <= b`), qui décident `i > n` dans une boucle `1 to: n do:`.
  - Point fixe sur les paramètres des boucles (au plus 8 tours), élargis aux bornes des SmallInteger à partir du troisième tour.
  - Un résultat d'opération est borné par les SmallInteger : au-delà, l'opération désoptimise.
  - Une branche dont la comparaison est décidée devient un saut. `fold` retire ensuite le bloc mort et la comparaison. Raison `#rangeBranch` comptée par branche.
- **Pièges** : les types des paramètres de blocs valent 1 objet, 2 entier, 3 booléen dans `SsaBuilder` (0, 1, 2 dans le code de l'IR). Une table de faits copiée d'un bloc à ses dominés doit être une vraie copie.
- **Portée mesurée** : faible pour l'instant.
  - Aucune branche décidée sur une charge réaliste : 123 versions abaissées, collections, compilation.
  - Les tests de bornes que visait l'issue sont dans `at:` et `at:put:`, qui restent des envois (`OrderedCollection>>at:` dépasse la taille des appelées inlinées, et l'IR n'a pas d'accès indexé).
  - Les résultats de `\\`, `//` et `bitAnd:` sont des envois, donc des objets : pas d'intervalle sans opération entière de plus.
  - Le retrait du test de débordement de `i + 1` demanderait une borne de `n` sous `SmallInteger maxVal`, qu'un argument n'a pas.
  - Banc `irlowering` inchangé.
- **Test** : `testIrRangesDecideLoopTests` (`i >= 1` et `i > n` dans `1 to: n do:` : deux branches de moins ; mêmes résultats pour n = 0, 1, 9 et 100). Les 387 méthodes de gvnhunt passent toutes les passes sans erreur.

**Optimisation de l'IR 7 (#465) : pliage élargi (2026-12-27).**
- **Changement** : `SsaOptimizer>>fold:…` plie aussi `\\`, `//`, `rem:`, `quo:`, `bitShift:`, `min:` et `max:` sur deux SmallInteger constants.
  - Pas de pli sur un diviseur nul (l'erreur reste à l'exécution), ni sur un décalage de plus de 64.
  - Le résultat doit être un SmallInteger ou un booléen.
- **Dépendances** : ces sélecteurs, comme `bitAnd:`, `bitOr:` et `bitXor:` déjà pliés, se redéfinissent, contrairement à ceux du chemin rapide de `SEND_ARITH` (`sealedSelectors`).
  - Un pli note donc le sélecteur dans les dépendances de la version (`depend:`), et une méthode installée sous ce sélecteur délie la version.
  - Les trois sélecteurs bit à bit étaient pliés sans dépendance : une redéfinition de `SmallInteger>>bitAnd:` laissait une version liée fausse.
- **Écarté** :
  - Les variables de classe constantes : seules les associations d'un conteneur scellé sont gelées (#337). Côté hôte, plier une liaison demanderait une surveillance de ses écritures (`STORE_GLOBAL`, `value:`, `at:put:`).
  - Le déroulement des petites boucles à bornes constantes : aucun cas mesuré ne le justifie, aucune boucle chaude de ce genre dans les bancs.
- **Test** : `testIrFoldsSpecialSelectorsWithDependencies`. Plus aucun envoi, dépendances notées sauf pour `+`, mêmes résultats ; une méthode `max:` installée dans une autre classe délie la version.

**Optimisation de l'IR 7b (#470) : version d'une méthode récursive à entiers (2026-12-27).**
- **Constat** : `fib` n'avait pas de version. L'optimiseur refuse (`#recursive`, `#coldSite`) : il n'inline pas une méthode dans elle-même et n'a rien d'autre à gagner.
- **Changement** : `Optimizer class>>intLowered:` est essayé après `plainLowered:` quand la construction échoue.
  - Il ne vise que les méthodes qui envoient leur propre sélecteur et ont un profil. Une traduction de plus pour chacune des centaines de méthodes refusées alourdirait l'optimiseur : c'est l'avalanche du seuil 1.
  - Il traduit la méthode elle-même par l'IR et lui applique les passes. `promoteInts` y met une garde d'entier sur le receveur (ou l'argument) à l'entrée, puis `ilt` et `isub` sans test d'étiquette.
  - Il lie le résultat comme une version (dépendances de l'IR) si les passes y ont mis une opération entière (`hasIntOps:`). Un receveur qui n'est pas un SmallInteger désoptimise, ce qui délie la version.
  - Compté par `#intLowered` (stats, événement, note de l'outil Optimiseur).
- **Mesure** (banc `irlowering`, fib 24) : JIT seul 114,4 M instructions, version 109,8 M (−4 %). L'issue attendait 10 à 20 %.
- **Écarté** :
  - L'appel récursif direct. Le contrôle du cache en ligne de `stjit-send!` ne pèse qu'une vingtaine d'instructions sur les quelque 760 d'un appel : l'activation (contexte, entrée du code natif) domine. Un appel direct ne gagnerait qu'environ 2 %, pour une nouvelle entrée du runtime.
  - Le niveau de récursion inliné.
  - Le profilage sans coût quand aucune version n'est possible.
- **Test** : `testIntLoweredRecursiveMethods`.
  - fib, somme et débordement par l'envoi vers les grands entiers (`SmallInteger maxVal + 2`).
  - Argument flottant : la garde échoue, le résultat 6.0 vient par la désoptimisation.
  - Méthode non récursive refusée.
- **Banc** : `bench/realtime/irlowering.st` mesure fib (`fib-0` puis `fib`).

**Bilan de l'épique #467 (2026-12-27).**
- **Étapes** : #458 à #465 et #470, plus des ajouts hors issues :
  - profil des sites arithmétiques (#471) ;
  - copie parallèle des arguments de saut ;
  - validité laissée aux bytecodes ;
  - paramètres de bloc morts ;
  - envois spéciaux en ligne ;
  - self sans garde.
- **Mesures** (`bench/realtime/irlowering.st`, millions d'instructions) :

  | | avant | après | sans passes |
  |---|---|---|---|
  | `sum:n:` | 46,5 | 22,8 | 51,6 |
  | `pts:` | 782,7 | 775,5 | 783,1 |
  | `inj:` | 264,3 | 50,4 | 55,2 |
  | fib 24 | pas de version | 109,8 | 114,4 avec le JIT seul |

- **Ce qui a porté** :
  - les entiers bruts dans les boucles ;
  - la sortie des invariants ;
  - surtout les envois spéciaux en ligne (`at:`, `size`…). Ces derniers profitent aussi aux versions sans passes.
- **Ce qui a peu porté** :
  - les intervalles (#463) : `at:` reste un envoi, donc les tests de bornes ne se décident pas ;
  - fib (#470) : l'activation domine le coût d'un appel.
- **Pistes** :
  - inliner `at:` d'un `Array` connu sous une garde de classe. Les tests de bornes deviendraient visibles des intervalles ;
  - une activation moins chère pour les appels natifs entre versions.
- **Guide** : section « Passes de l'IR SSA » de `docs/jit.md`.

### Régressions des bancs corrigées avant la fusion (2026-12-27)
La CI de la PR a signalé trois bancs en régression : `composite` +11 %, `gcpause` +22 %, `ocollection` +6 %. En local (instructions par unité) : 1868 → 2261, 4492 → 5694, 1426 → 1702. Une bisection donne deux causes. Dans les deux cas, c'est le coût de la traduction par l'IR, environ 150 millions d'instructions par méthode, compté dans le banc.
- **`intLowered:` (#470) prenait pour récursive toute méthode qui envoie son propre sélecteur**, par exemple `OrderedCollection>>at:`, qui envoie `at:` à son `Array`.
  - `Optimizer class >> isRecursive:` exige maintenant qu'un site du profil qui envoie ce sélecteur ait vu une classe où la recherche trouve la méthode elle-même (fib : `SmallInteger`).
  - Test : `testIntLoweredRecursiveMethods`, avec une méthode `max:` qui envoie `max:` à un entier.
- **Reprise par l'IR après `opt-countdown` activations de la version (environ 40 000)** : `Rows>>at:` (banc `composite`) y passait, ce qui est devenu possible depuis l'accesseur envoyé à self sans garde. Sa version de l'IR est plus rapide (1443 contre 1696 instructions par appel), mais le banc ne l'appelle que 100 000 fois, et l'équilibre est vers 600 000 appels.
  - Le runtime ne met plus une version dans la file qu'à 8 × `opt-countdown` activations (`optSample:j:`). Une version se reconnaît à sa carte de désoptimisation (`optIsVersion:`). Une méthode d'origine entre toujours à `opt-countdown`.
- **Après** : `composite` 1808, `gcpause` 4509, `ocollection` 1435 (master : 1868, 4492, 1426). Une boucle chaude assez longue est toujours reprise par l'IR (`#relowered`).

## Suite des optimisations du JIT adaptatif (épique #480)

### Étape 1 : accès indexés en ligne dans l'IR (#473, 2026-12-27)
- **Constat** : `a at: 5` coûtait environ 105 instructions par tour dans une version abaissée (boucle de 147 instructions, contre 42 sans l'accès), malgré le chemin en ligne des envois spéciaux. La LIR montre environ 45 opérations : classe, cache du site (classe, primitive, époque, entrée), format, bornes.
- **Changement** : trois opérations de l'IR, 45 ISIZE, 46 IAT, 47 IATPUT (sélecteur, receveur, indice entier, valeur, état de l'envoi d'origine).
  - **Passe `indexArrays`**, entre `promoteInts` et le premier `fold`. Les sites spéciaux n'ont pas de profil de classe : au lieu de parier, la passe coupe le bloc. `isclass Array` mène à l'accès, sinon à l'envoi d'origine. Un indice qui n'est pas déjà un entier est testé de même (`isclass SmallInteger`, garde d'arête admise par le juge pour un `unbox`). La suite du bloc reçoit le résultat en paramètre.
  - **Seulement si le sélecteur atteint la primitive pour un `Array`** (22, 23, 24), directement ou par des renvois `^self autre args` (`SsaOptimizer class>>indexedPrimitiveOf:in:`, revérifié par le juge). La version dépend du sélecteur et du sélecteur de base.
  - **En bytecodes, l'opération est l'envoi lui-même** : pas d'opcode nouveau, pas de changement du contrat. Le code natif lit ou écrit directement : pointeur, format pointeurs, gel et surveillance (écriture), bornes. Sinon il sort, et l'envoi est repris dans les bytecodes, donc avec la même erreur que l'originale. Une écriture passe par la barrière (`wb-at!`).
  - **`isclass` et `guardclass` en ligne** dans le code natif : étiquette pour `SmallInteger` et `SmallFloat64`, sinon mot de classe d'un pointeur, au lieu d'un appel à `oop-class`.
  - **`hoistInvariants`** : `isclass` est déplaçable. Les opérations pures montent aussi quand il n'y a pas de garde d'entier à remonter (la passe s'arrêtait). Un `unbox` ne monte que sur une valeur gardée à l'entrée : une garde d'arête ne domine pas le bloc d'entrée.
- **Mesures** (instructions de la VM) :
  - boucle `s := s + (a at: 5)` : 147 → 98 par tour ;
  - `inj:` (banc `irlowering`) : 50,4 → 47,1 M ;
  - `OrderedCollection>>do:` inliné : 184 → 173 par élément. `items` y est relu à chaque tour, car la boucle contient encore des envois (étape 2) ;
  - `sum:n:`, `pts:`, fib inchangés.
  - Il reste environ 16 opérations de LIR pour l'accès (format, deux bornes, adresse, lecture). La VM étant à pile, cela fait environ 50 instructions.
- **Tests** : `optimizerssa testIrIndexedAccessesMatchOriginal`.
  - `Array` lu, écrit, hors bornes (0, n + 1), indice flottant ou grand entier, `Array` gelé (les littéraux d'une méthode).
  - Autres receveurs : `String`, `OrderedCollection`, `ByteArray`, tableau vide.
  - Il échoue quand la lecture native est décalée d'un élément.
  - 387 méthodes du noyau passées dans les passes sans erreur ; suites de l'optimiseur, `lir`, `deoptimization` ; `stl/85` et `optimizerssa` au seuil 1.

### Étape 2 : sorties rares des accès indexés, validité par bloc (#474, 2026-12-28)
- **Constat** : dans `OrderedCollection>>do:` inliné (`oc do: [:e | s := s + e]`), le repli de l'accès indexé, `items at: i` pour un receveur qui n'est pas un `Array`, restait un envoi dans la boucle. Deux effets :
  - la lecture de la validité restait dans le code natif, car une version qui avait un envoi n'importe où la gardait partout ;
  - l'indice, gardé entier une ligne plus haut, était retesté par un bloc `isclass SmallInteger`.
- **Changements** :
  - **Sortie rare** : quand le profil de la méthode d'origine n'a vu que des `Array` à ce site (ou rien), le receveur d'une autre classe devient un `deoptuncommon` (`SsaOptimizer>>uncommonStateFor:selector:`). La version est déliée, et l'envoi est refait dans l'originale : l'état de l'envoi est ramené au pc de l'envoi, receveur et arguments sur la pile, comme la garde d'un envoi arithmétique.
  - **Indice déjà gardé** : un indice qu'une garde d'entier domine n'a plus de bloc de test. Une `guardint` avec l'état de la sortie rare, que les valeurs communes fondent dans celle qui domine, puis `unbox`. Un indice non entier garde son test et l'envoi de repli.
  - **Validité par bloc** : la lecture de la validité est laissée aux bytecodes dans tout bloc qu'aucun envoi (SEND, SUPERSEND, IATPUT) n'atteint (`SsaPlan>>blocksReachedBySends`). ISIZE et IAT sortent vers les bytecodes sans revenir : ils ne comptent pas.
  - **Runtime** : le sélecteur d'un accès indexé n'a plus à figurer dans les littéraux de la version. `SEND_SPECIAL` désigne le sélecteur par son rang, et sans envoi de repli la traduction native était refusée (`isSsaOperands:`).
  - **`fold`, défaut antérieur à l'étape** : la table des définitions est remplie avant le parcours. Un bloc ajouté après coup définissait un `box` lu plus haut. Son `unbox` n'était pas plié alors que la garde, plus bas, était retirée : l'IR était refusée, et l'optimisation de l'IR abandonnée en silence (`#irOptRefused`).
- **Non fait** : sortir de la boucle les lectures de champs (`items`, `lastIndex`). La boucle a toujours un point d'interruption, où un autre processus peut écrire. Les relire une fois changerait ce que voit la boucle, et la règle des valeurs communes les vide à ce point. Les envois sans effet connus (#474 dans sa première forme) ne restent presque jamais dans l'IR : les accesseurs et l'arithmétique scellée y sont déjà inlinés.
- **Mesures** (instructions de la VM) :
  - `oc do: [:e | s := s + e]` sur 100 éléments : 18 290 → 15 284 par appel (−16 %) ;
  - `1 to: a size do: [:k | s := s + (a at: k)]` : les tests de classe du receveur sortent de la boucle (`isclass` monte au bloc d'entrée).
- **Tests** : `optimizerssa testIrIndexedUncommonTrap`.
  - Sortie rare présente, lecture de la validité laissée aux bytecodes malgré un envoi après la boucle.
  - Mêmes résultats pour un tableau vide, un élément flottant (garde qui échoue), `SmallInteger maxVal`.
  - Une `OrderedCollection` délie la version et finit dans l'originale.
  - Suites de l'optimiseur, `lir`, `deoptimization` ; `optimizerssa` et `stl/85` au seuil 1.

### Étape 3 : budget de l'optimiseur (#475, 2026-12-28)
- **Constat** : au seuil 1, chaque traduction entre dans la file à sa première activation. L'optimiseur, de priorité 7, la vidait sans jamais rendre la main : les processus de priorité plus basse (applications 5, calculs 4) n'avançaient plus tant qu'il avait du travail.
- **Changement** : `Optimizer class >> budgeted:do:` mène la file.
  - Après `BurstMicros` (20 ms) de travail d'affilée, mesurés à l'horloge des `Delay` (virtuelle dans les harnais), il dort `PauseMicros` (5 ms). Les moins prioritaires ont au moins un cinquième du temps quand l'optimiseur travaille.
  - Les pauses sont comptées (`#paused` dans `Optimizer stats`).
- **Ordre de la file** : il reste celui du runtime. Une traduction y entre une seule fois, à `opt-countdown` activations, donc les plus chaudes atteignent la file d'abord. Le runtime ne garde pas d'autre mesure de chaleur que ce compte par case, et le trier coûterait une primitive.
- **Tests** : `optimizer testBudgetLetsLowerPrioritiesRun`. Pendant 36 ms de travail à la priorité 7, un processus de priorité 4 avance ; pendant 6 ms, non. `optimizer*` au seuil 1.

### Étape 4 : allocation en ligne (#476, 2026-12-28)
- **Constat** : dans `pts:` (`bench/realtime/irlowering.st`), chaque tour alloue par `CPt new`. Le code natif envoyait `basicNew` (inliné depuis `new`) : activation, primitive `classBasicNew`, retour, environ 500 instructions par objet.
- **Op IR `new` (48, `l k v d`)** :
  - `SsaOptimizer>>inlineAllocations` remplace un envoi sans argument (`new`, `basicNew`) dont le receveur `v` est fixé par une garde de sa métaclasse : un `guardclass`, ou la garde d'arête d'un bloc qui domine. Une métaclasse n'a qu'une instance, donc `v` est cette classe `k`.
  - Conditions : l'envoi atteint `Class>>basicNew` par la recherche (`indexedPrimitiveOf:in:` = 40), format pointeurs, au plus 16 champs.
  - La version dépend du sélecteur et de `basicNew`.
- **Code natif** :
  - Il relit la forme de la classe : marque « instances faites » de l'en-tête, format, nombre de champs de la traduction. Toute autre forme sort, ce qui couvre un changement de forme après la traduction.
  - Il vérifie qu'aucune reprise d'allocation n'est en cours (`gc-alloc-retries`), puis prend `om-free` si l'objet tient sous `om-limit` (au-dessus de `nur-lo`).
  - Il pose classe, oid (`next-oid`), méta, et des nil, comme `oop-alloc` pour un objet jeune.
  - Sinon il sort vers les bytecodes de la version, qui refont l'envoi : primitive, collecte.
  - Une classe que le runtime fait lui-même (`runtime-made-class?`) sort toujours ; c'est décidé à la traduction.
  - Le code natif ne collecte pas : il n'y a pas de point sûr dans l'op.
- **Sortie rare pour les autres classes** :
  - L'inlining de `new` par le traducteur laissait, pour une autre classe, un bloc qui refait l'envoi. `trapOtherReceivers:of:into:` en fait une sortie rare (`uncommonStateFor:selector:expect:`, généralisé de #474) si le profil du site n'a vu que cette classe.
  - La suite n'a alors plus qu'un prédécesseur, `mergeBlocks` la fond, et `fold` plie les tests de classe du résultat de `new`.
  - Le juge tient le résultat de `new` pour gardé par sa classe, ce qui couvre les `setfield` qui suivent.
- **Mesures** (`irlowering.st`, millions d'instructions) : `pts` passe de 775,5 à 672,7. Le reste est l'envoi de `+`, que le banc n'optimise pas.
- **Tests** :
  - `optimizerssa testIrInlineAllocation` : `new` et sortie rare présents, dépendance, mêmes résultats en ligne et par l'envoi ; 60 000 objets, donc l'eden se remplit et la version sort vers l'envoi ; une autre classe délie la version.
  - `optimizer*`, `deoptimization`, `lir`, `stl/85` ; `optimizerssa` au seuil 1.
  - Un programme à part sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` (30 000 objets chaînés) : aucune barrière manquante, tas vérifié.

### Étape 5 : écriture d'un champ de self sans garde (#478, 2026-12-28)
- **Constat** : depuis la fin de #467, le juge admet la lecture d'un champ de self sans garde (accesseur envoyé à self, inliné sans garde quand aucune sous-classe ne le redéfinit). Un setter envoyé à self, inliné de la même façon, donnait un `setfield` sans garde. Le juge le refusait, donc toute l'IR de la méthode était refusée et la version restait en bytecodes.
- **Changement** : `SsaVerifier>>isSelf:field:` sert aussi à SETFIELD.
  - Le champ est dans ceux de la classe de la méthode, donc au même endroit dans toute sous-classe.
  - Une redéfinition délie la version, puisqu'elle dépend du sélecteur.
  - Le code natif (`ssaStoreField:p:o:`) sort vers l'interpréteur pour un objet gelé ou surveillé, comme avec une garde.
- **Tests** : `optimizerssa testIrInlinesUnguardedSelfSetter`.
  - `setfield 0 0` sans `isclass 0`, mêmes résultats en ligne et par les bytecodes.
  - Une sous-classe créée ensuite qui redéfinit `v:` délie la version, et son résultat est exact.
  - Suite au seuil 1.

### Étape 6 : activations entre versions (#477, 2026-12-28)
- **Mesure** : fib 27 avec sa version liée (`Optimizer intLowered:`, optimiseur automatique coupé) coûte 465,0 M instructions, soit 731 par appel natif vers natif.
- **Répartition** : par `perf record -e instructions` sur fib 34 (fonctions Lisp nommées par `ST_FUNCTIONS`), en part du fil principal :
  - `stjit-send!` avec l'activation : 15 % ;
  - code natif des traductions : 13 % ;
  - `do-return!` et `finish-return!` : 11 % ;
  - remplissage et copie des contextes (opérations par blocs) : 3 %.
- **Faits** :
  - La zone des caches en ligne est calculée dans le prologue de chaque traduction (`slZoneInto:`, quatre opérations) au lieu d'appeler `stjit-zone` à chaque entrée.
  - Un retour natif appelle `do-return!` et pose lui-même les globales de fin (`slFinishReturn:`) au lieu de passer par `finish-return!`.
  - `stjit-orig`, `run-result`, `run-done` et `run-break` sont déclarées au vérificateur de la LIR, et `do-return!` (sans collecte) à sa table des fonctions.
  - fib 27 passe de 465,0 à 461,2 M (−0,8 %).
- **Essayé et retiré** :
  - Inliner `stjit-activate!` dans `stjit-send!` : +4,4 M, le cadre plus grand de `stjit-send!` coûte plus que l'appel évité.
  - Inliner `ctx-touch!` : aucun effet.
  - Inliner `stjit-enter!` : aucun effet, le retour vers une version ne passe pas par lui.
  - Un appel de fonction du runtime ne coûte qu'environ 3 instructions : les gains par appel retiré sont petits.
- **Reste** : l'activation elle-même (contexte recyclé rempli, cases, globales `ip-*`, compteur du JIT) et le retour (contexte rendu, état de l'appelant relu). Les réduire nettement demande un appel direct de natif à natif : contexte posé par le code natif de l'appelant quand le cache en ligne désigne une traduction, retour sans repasser par `stjit-send!`. C'est un changement du protocole entre le runtime et le code natif, laissé à une épique à part.
- **Tests** : `stl/43-stjit*`, `stl/85`, `lir`, `optimizer.st`, `deoptimization`, `optimizerssa`.

### Bilan de l'épique #480 (#479, 2026-12-28)

| Étape | Issue | Fait |
|---|---|---|
| 1 | #473 | accès indexés `isize`, `iat`, `iatput` dans l'IR et en natif |
| 2 | #474 | sorties rares des accès indexés, validité par bloc |
| 3 | #475 | budget de l'optimiseur (20 ms de travail, 5 ms de pause) |
| 4 | #476 | allocation en ligne (op `new`) |
| 5 | #478 | SETFIELD de self sans garde |
| 6 | #477 | activations : zone et retour en ligne, analyse |

- **Mesures** (`irlowering.st`, M instructions) : `sum:n:` 22,8 (inchangé), `pts:` 775,5 → 669,0, `inj:` 50,4 → 47,1, fib 24 109,8 → 108,9. `ocollection` do: (100 éléments) : 18 290 → 15 284 instructions par appel (#474).
- **Pas fait** :
  - Appel direct de natif à natif, qui demande un changement du protocole entre le runtime et le code natif.
  - Lectures de champs sorties des boucles qui gardent un point d'interruption.
  - Allocation en ligne d'un objet à partie indexée (`new:`).
- **Guide** : `docs/jit.md`, section « Passes de l'IR SSA » (`indexArrays`, `inlineAllocations`, budget de l'optimiseur, tableau des mesures).

### `testQueueLowersThroughIrOnlyAVersionThatStaysHot` : file du runtime vidée (2026-12-28, PR #481)
Ce test (#440) dépassait son délai, ou était ignoré faute de version, au seuil 1 de l'optimiseur et sous GC vérifié, après `testEntryGuardFailureUnlinksAndFinishesInTheOriginal`. Il passait seul.
- **Cause** : au seuil 1, la file du runtime garde les traductions chaudes des tests précédents. L'optimiseur les abaisse par l'IR une à une, de 1,6 à 6 s virtuelles chacune pour cette méthode, avant d'arriver à la méthode du test. Selon le rythme, la bissection donnait ok ou échec à des commits voisins : #475 échouait et #476, qui le suit, passait ; master passait.
- **Correction** : le test vide la file (`dropOptimizerQueue`) avant d'attendre sa méthode.

## Piège d'une garde : récursion sans fin dans la désoptimisation (2026-12-29)

**Signalé** : au bureau natif, avec deux ou trois Navigateurs ouverts et une navigation de classe en classe, le bureau ne reprend plus la main.

**Cause.** Le blocage est reproduit sur un écran simulé : bureau en marche, trois Navigateurs, clics et flèches. La VM reste à 100 % sans que plus aucun processus ne tourne, pas même un `Delay` de priorité 9. `perf` (`PERF_BUILDID_DIR`, `ST_FUNCTIONS`) place la boucle dans `ctx-escape-chain!`. Avec `--heap-max` réduit, la boucle finit en tas plein, avec une pile de trois appels qui se répètent :
- `Context>>deoptimizeUncommon` ;
- `Deoptimizer class>>mapOf:` ;
- une version optimisée de `SequenceableCollection>>do:` (receveur `Array`).

Les méthodes sont nommées en lisant leurs champs en mémoire (`SysCompiler evaluate: '^Memory at: …'`).

Le piège d'une garde cherche la carte de désoptimisation (`mapOf:`, qui parcourait les littéraux par `do:`) et le point (`pointAt:`, `at:ifAbsent:` d'un `Dictionary`) **avant** de délier la version. Quand la version qui tombe dans son piège est celle de `do:`, `mapOf:` la reprend : le bloc de `mapOf:` n'est pas celui du profil, la garde échoue de nouveau, et ainsi de suite, sans fin. Tout reste dans du code traduit par le JIT, sans point où une interruption est livrée.

Le bug date d'avant #539 et #540 (même blocage aux deux révisions). Le bureau plus fluide permet seulement de naviguer assez vite pour le rencontrer.

**Correctif** (`st/kernel/85-optimizer.st`) : jusqu'à la déliaison (une primitive), le piège n'envoie rien qu'une version optimisée puisse prendre.
- `Deoptimizer class>>mapOf:` parcourt les littéraux par une boucle en ligne (`to:by:do:`, `at:`, `class`, `==`).
- `DeoptMap` garde ses points dans un Array, dans l'ordre de `pcs` ; `pointAt:` et `at:put:` passent par `indexOfPc:`, une boucle en ligne. La forme de la classe ne change pas : `pcs` reste le champ 1 que lit le runtime (`opt-map-has?`), et les liens optimisés ne sont pas gardés dans les images.
- `deoptimizeUncommon` prend le cadre d'origine par `at: 1` au lieu de `first`.

**Tests** :
- `DeoptimizationTest>>testUncommonTrapPathPassesNoBlock` : aucune méthode du chemin du piège ne passe de bloc.
- `testDeoptMapPointsByPc` : la carte rend ses points par pc.
- Le scénario des trois Navigateurs passe 3 fois sur 3 ; avant, il bloquait à chaque fois.
- Suites de l'optimiseur et de la désoptimisation, point fixe de l'objet du noyau.

Correctif suivant (2026-12-29) : `mapOf:` parcourait d'abord les littéraux depuis la fin. Une méthode peut porter plus d'une carte : il prenait alors une autre carte que celle d'avant, et un conteneur du groupe de fils tombait sur « Index value 79 out of range » (trap 9 de `99-vmworld-nested.st` sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, 3 lancements sur 14). Il les parcourt maintenant dans l'ordre (16 lancements sur 16 passent).

## Float fast path of SEND_ARITH (epic #654, 2026-12-31)

The method JIT inlined `SEND_ARITH` on two SmallIntegers only; a float operand meant a full send (`stjit-send!`). Now, when the integer test fails on a `SEND_ARITH` (not `INT_ARITH`, which keeps its exit to the interpreter), the translation calls the runtime function `arith-float` (operands A and B, then the operation index; registered in the LIR table with 3 arguments and no collection) and uses its answer, or sends when it is 0 (receiver not a `SmallFloat64`, argument neither a `SmallFloat64` nor a `SmallInteger`, or a result that is not an immediate float). The call is placed out of line after the integer path, so integer code gains no jump. A comparison fused with a conditional jump branches on `st-false` directly. The translation of a version lowered through the SSA IR (`ssaSend`) makes the same call where its integer fast path fails (`ssaArithIndex:` maps the IR's fast-path numbers 1-9 to the `SEND_ARITH` index). The float methods are sealed (contract 8), which is what lets both translations skip the lookup. Details and measurements: [performance](performance.md), "Float fast path in SEND_ARITH". The first translation passed the arguments in the wrong order (the function took the index first): `2.5 < 2.0 ifTrue:` took the true branch under `--st-jit 1`; the function now takes `a`, `b`, `k` in call order. `ST_JIT_EMIT=3` checks every LIR of the new test.

Follow-up (2026-12-31, CI of PR #676): the optimizer turns a `SEND_ARITH` site whose profile has no class ("quiet": it never took its slow path) into an `INT_ARITH` (`isQuietArith:at:`). With the float path, a site that saw only floats, or SmallIntegers and floats, never sent and looked quiet: `OptimizerTest>>testQuietArithmeticSitesBecomeIntArith` got an integer multiply in a version warmed with floats. Results stayed right, but `INT_ARITH` has no float path in the method JIT (a full send per float), and in a version lowered through the SSA IR its integer guards deoptimize on every float. The float path of `slArith` is now gated by `slFloatGate:else:`: until a send of this translation has filled the site's inline cache (its word `ej` is this translation's), the operation takes the send, whose cache miss notes the receiver class in the site profile; after that the float path runs. Quiet is all the optimizer reads from the profile of a `SEND_ARITH` site (class lists matter only for `SEND` and `SEND_SPECIAL` sites), so any noted class will do, and the gate is one load and one compare. A first version also compared the cached class with `SmallFloat64` (two loads, two compares): about 17 VM instructions per float operation, `floats` +12.8 %. A site with no inline cache (over 255 sites) has no profile and no gate. New test `testFloatOnlyArithmeticSitesAreNotQuiet`; both tests fail without the gate.

## Deoptimization-map class latched from a trampoline (2027-01-01, master after #692)

The runtime recognizes a linked version by the class of its deoptimization map (`opt-map-class`: `opt-version?`, `opt-vm-text!`, the uncommon-trap map reader). The link primitive (356) took that class from the last literal of the **first** version linked in the VM, whatever it was. When an `SsaMethod` trampoline (`SsaMethod>>link`: its last literal is `#runIn:` or a block) was linked first, `opt-map-class` became `Symbol` or `CompiledMethod`. From then on, no lowered version was translated to native code at link (`opt-vm-text!` returns 0 and `jitState` stays 1), and optimized versions were no longer recognized as versions.

It showed up when #692 cut `optimizerssa.st` into three parts: in part 0, `testGuardedFieldsAndSend` (and three other tests that run hand-written IR) link a trampoline before `testIrTranslationWithMoreThan256Sends`. The same happened in part 2 for `testIrTranslationSurvivesMovingCollections`, and under `ST_OPT_THRESHOLD=1` for `testStraightMethodTooBigForTheJitGoesThroughIr`. (The timeout of `testQueueLowersThroughIrOnlyAVersionThatStaysHot` in part 2 is a separate rhythm problem: the optimizer at threshold 1 works through the kernel methods that earlier tests left translated.) In the whole suite, an optimizer version happened to be linked first.

Fix: the class is latched only from a last literal that is a table of five pointer fields, the shape the readers already required. Regression test: `tests/sunit/optimizermapclass.st`. It links a trampoline first in a fresh VM, then expects the lowered version to be translated at link. It fails without the fix.

## A full optimizer queue no longer loses a version that stays hot (2027-01-01, master after #711)

`testQueueLowersThroughIrOnlyAVersionThatStaysHot` (`optimizerssa.st`) failed its assertion under `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` (Variantes, "optimiseur adaptatif au seuil 1", part `#2/3`): the deferred version `v` stayed linked through all 400 000 iterations, never lowered through the IR.

Cause: `opt-sample!` offers a translation to the runtime queue only when its activation count equals its trigger (`opt-countdown`, or 8 × that for a version), and `opt-enqueue!` silently drops it when the queue holds `opt-queue-max` (64) entries. At threshold 1 every method the optimizer, the IR and the test framework run enters the queue, so it is often full: a diagnostic run read `opt-qn` = 64 when `v` was linked and when its count passed 8, then a count of 400 000 for `v` and no entry. The count never met its trigger again, so a hot method (or a version that stays hot) was never optimized or lowered. `dropOptimizerQueue` at the start of the test did not help: the queue refilled before `v` was linked.

Fix (`SysRtInterp class>>optSample:j:`): while the queue is full, the count of a **version** at its trigger is put back one step, so it offers itself again at its next activation, until the queue has room. The straight-method path of `stjitCompile:` (a method longer than `stjitMaxStraight` without a loop, handed to the optimizer then marked failed) had the same loss; it is fixed separately, by #710. Nothing changes while the queue has room.

A first version also retried a method entering the queue for the first time. At threshold 1 that made the optimizer take every method the system runs, instead of the ones that found room: `tests/stl/93-sharedscreen.st` then failed (the replicas no longer saw the keys typed within the 20 virtual seconds of the program, about 200 s of real time instead of 25). A method still offers itself once; a full queue drops it, as before.

Regression test: `tests/sunit/optimizerqueue.st`. With no optimizer process, it optimizes three methods (their versions linked at once), fills the queue with 70 fresh translations, runs the versions past their trigger (absent from the drained queue), then calls them once more and expects one of them in the queue. It fails without the fix on its last assertion.

## One-compare bound for `Load`/`Store`, no guard on constant shifts (2027-01-02, branch `mem-check-bench`)

Part of the memory-check study ([vm](vm.md), "Memory-access checks"). `check_below_sp_minus` tested `a + w > limit` with its overflow as two flags, which Cranelift lowers as `mov; add; setb; cmp; seta; or; test; jnz` (8 instructions per access). `const_guard` now also bounds the block's widest access, `8 sp0 >= 8 need + widest`, where `widest` is `w` or `c + w` for a fused `Push c; Add; ...`. Every access limit in the block is then at least its width, so the test becomes `a > limit - w`: `lea; cmp; ja`, and the `lea` is shared when the limit is the same. When the guard fails, the block runs in the interpreter, as with `need`/`room`. `Shl`/`Shr`/`Shru` by an `iconst` below 64 no longer emit a guard on a constant (before: `xor; test; jnz`). `Gen::iconst_of` reads the value's defining instruction. `VM_JIT_DUMP` now also prints the machine code (`set_disasm`).

Measured (Valgrind `Ir`, `bench/memcheck`): the `mem` loop drops from 74 to 56 instructions per iteration (-24 %, cycles -24 %). On `st` with default settings, the combined prototype saves 13.6 % of the native instructions on `fib` and 13.8 % on AWFY `Bounce`. Removing the bound altogether (unsafe, `unchecked-sp`) would save 35 % on `mem`. Oracle: `tests/jit.rs`, `tests/vmprograms.rs` pass.

## Send and return fast paths inline in the LIR (#756, 2027-01-02)

Translations test the inline cache of a send inline, answer `^self` and getters in place, hand the
other hits to the three-argument `stjit-send-hit!`, and return to a translated sender inline. Details,
measurements and the fully inline variant that was measured and not kept:
[contextes.md, step 3c](contextes.md).

## Fewer VM instructions in counted loops (#760, 2027-01-02)

An empty translated loop cost 41 VM instructions per turn. Two sources of waste are removed in `SysRtJit`:
- `slArith:`: an integer `+` or `-` wrote 0 in `RV`, then the result or 0 on overflow, tested `RV`, then copied it to the register of the cell. The result now goes straight to that register and the overflow branches straight to the send. The operands are intact on that path: the register is written only without overflow.
- `slGoto:from:d:`: a back jump stored `ip-sp` at every turn. `ip-pc` and `ip-sp` are now stored only when an interrupt is pending, as `slWindow:d:` already did.

Measured at `--st-jit 1`, base = #775, per turn (native: `perf stat`, median of 7, warm native cache, n = 1,000 and 10,000):

| | VM instructions | native instructions |
|---|---:|---:|
| `1 to: n do: [:i \| ]` | 41 → 31 | 189 → 156 |
| `[i < n] whileTrue: [i := i + 1]` | 41 → 31 | 192 → 153 |

`bench/realtime/jitcost.st`: translation 89.5 M → 88.6 M instructions, added code 264,658 → 262,678. Benches (VM instructions): loop -2.8 %, ocollection -2.0 %, gc -1.2 %, pixels -0.7 %, floats -0.7 %, strings and dictionary -0.5 %, collection -0.3 %, editor +0.5 %, dbcodec +0.65 %; accessors, blocks, dbtree, desktop, fib, numbers, stcompile within 0.1 %.

Not done, two other points of the ticket:
- **Storing `i` in the context only on exits** (5 VM instructions of the 31). The memory of a context is read by everything that can run in between: a send and what it calls (`thisContext`, debugger), the collector, a process switch, deoptimization, a return from an escaped context. Each of those exits would have to store the dirty temporaries, which needs a dataflow analysis and adds code to every slow path.
- **Checking the tag of `n` once and `i` once** (about 6 to 8 VM instructions). The integer path and the send path join after each operation, so the fact is lost there; keeping it means two copies of the loop.

Test: `tests/stl/43-stjit-addloop.st` (cost bound, which the base fails at 40 and 41; same results as the interpreter at the SmallInteger bounds, on floats, fractions and large integers, with operands that are results, on a stack deeper than 16 cells; another process served during a translated loop).
