# VM : organisation, modèle, instructions, convention d'appel

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

## Organisation
| Fichier | Rôle |
|---|---|
| `src/memory.rs` | Mémoire linéaire de cellules `u64` (little-endian, accès par octets via `load`/`store`), mmap anonyme 1 Go par défaut (`DEFAULT_CELLS`), accès vérifiés ; `unsafe` only for an access whose bound was just checked (see « Memory-access checks ») |
| `src/instr.rs` | `enum Instr` (opérandes immédiats) |
| `src/vm.rs` | `Vm` : `step()` / `run()`, état `sp`, `fp`, `ip`, `output` |
| `src/vm/tests.rs` | Tests unitaires de la VM (code brut `Vec<Instr>`, mémoire de 64 cellules) |
| `src/vm/jit.rs` | JIT des instructions (Cranelift), utilisé par `Vm::run` : voir « JIT » |
| `src/asm.rs` | Assembleur programmatique (builder chaîné, labels résolus par `build()`) |
| `src/error.rs` | `VmError` |
| `src/profile.rs` | Profileur (instructions par fonction) |
| `tests/programs.rs` | Tests d'intégration via le builder |

## Modèle
- Cellule = `u64`. Adresses et sauts en `u64`, arithmétique et comparaisons en `i64` (cast bit à bit).
- Mémoire unifiée : la pile grandit depuis l'adresse 0, `sp` = prochaine cellule libre (en cellules). **Les adresses de `Load`/`Store` sont en octets** (cellule c = adresse 8*c). Le code est séparé (`Vec<Instr>`), `ip` = index d'instruction.
- Opérandes binaires : `a` empilé en premier, `b` au sommet, résultat `a op b`.
- Comparaisons et `Not` : résultat 0/1. Conditions de saut : 0 = faux, sinon vrai.
- `print` écrit en `i64` dans un buffer (`Vm::output()`), jamais sur stdout.

## Instructions
- Contrôle : `Nop`, `Halt`, `Jump`, `JmpIfTrue`, `JmpIfFalse` (cible < `code.len()` sinon `BadJump`), `Call{addr,nargs}`, `Ret(nret)`, `Fp` (`-> fp`, en cellules, 0 dans le cadre principal).
- Encodage stable des instructions (`Instr::encode`/`decode`, `OPCODES`) : trois mots `[opcode, a, b]`, opcode = ordre de déclaration (ne jamais réordonner ; une nouvelle instruction s'ajoute à la fin). Introspection par `Sys` (traitée par la VM, sans `Fs`) : `DEBUG_INFO` 61 (métadonnées encodées, posées par `Vm::set_debug_info` ; `Compiled::vm` le fait), `CODE_READ` 62 (`p1` = `début nombre` → nombre lu, 24 octets par instruction), `CODE_SIZE` 63. Code ajouté à l'exécution (plan du Lisp vivant, étape 4) : `CODE_APPEND` 64 (`p1` = instructions encodées → adresse de la première = fin du code avant l'ajout), `CODE_PATCH` 65 (`p1` = adresse en texte, `p2` = une instruction ; une redéfinition = `Jump` vers le nouveau code à l'entrée de l'ancienne fonction) ; `-EINVAL` si une instruction est inconnue, la taille fausse, ou une cible de saut / d'appel hors du code (tout ou rien). L'image (`STIMAGE2`) garde le code changé : longueur d'origine, instructions d'origine remplacées (`Vm::patched`), instructions ajoutées ; au chargement, une image dont le code d'origine n'a pas la même longueur, ou dont une instruction ou une cible est invalide, est ignorée. Réserve de globales : `CompileOptions::spare_globals` (cellules), à la fin de la zone des globales (`[spare-base, spare-end)`, formes `(spare-base)` / `(spare-end)` ; `spare-end` = `globals-end`) : propre à chaque monde ; 1024 cellules pour le runtime Smalltalk (CLI `st` et harnais), 0 par défaut (CLI `lisp` : 256, `--spare N`).
- **Compilation à l'exécution** (plan du Lisp vivant, étape 5, `src/lang/incremental.rs`) : op `LISP_COMPILE` 66 (`p1` = source de l'unité, `p2` = `tampon capacité nom`) traitée par le service de la VM (`vm::CodeService`, posé par `Compiled::vm` : `lang::incremental::Service`) → entrée de la fonction d'initialisation (niveau principal de l'unité, sans argument, rend la valeur de la dernière forme), résultat = métadonnées ajoutées (LDBG1) ; ou `-EINVAL` et le message `nom:ligne:colonne: message`. L'unité est analysée contre le programme en cours (`analyze_unit`, `UnitEnv` : fonctions déjà présentes = `Function::ext` (entrée), globales, structures), optimisée sans globales constantes ni inlining des fonctions déjà présentes (`optimize_unit`), produite à la fin du code (`generate_unit`, `Asm::build_at` : origine et labels externes) ; chaînes écrites dans le tampon du programme, nouvelles globales dans la réserve. Redéfinition d'une fonction : chacune de ses anciennes entrées reçoit un `Jump` vers le nouveau code (historique des entrées) ; **dépendants recompilés depuis leur source dans la même unité** : fonctions qui l'avaient inlinée (`inlined`), qui avaient plié une globale que l'unité écrit (`define`/`set!`, `folded`), appelants d'une fonction dont l'arité change (une erreur refuse toute l'unité) ; une source de plusieurs formes sur les mêmes lignes : seul le `define` de la fonction est relu (`read_at` : ligne de départ). Une structure déjà déclarée ne peut pas être redéfinie. Le service ne change pas avant `accept` (la VM valide tout le changement d'abord) ; son état (métadonnées complètes, prochaine cellule, entrées) est gardé par l'image. `Vm::current_debug_info` (`DEBUG_INFO` aussi) = métadonnées à jour ; `Compiled::detailed_backtrace` s'en sert quand le code a grandi. Lisp (`debug.lisp`) : `(dbg-compile! nom source)` (entrée ou -1, `dbg-compile-message`), `(dbg-eval nom source)` (valeur, `dbg-eval-ok`), `dbg-merge!` (métadonnées déjà lues complétées) ; `dbg-function-named`/`dbg-global-named` rendent la définition la plus récente. Smalltalk : prim 246 `LispEnvironment class>>primCompile:name:` (refusée dans un monde : le code est partagé), `Lisp evaluate: source` / `load: source named: nom` (valeur de la dernière forme, ou `LispError`), `LispFunctionMirror>>compile:` (nouvelle définition, rend son miroir), `isCurrent`. Les fonctions d'initialisation s'appellent `(init) nom`. Tests : `src/lang/incremental.rs`, `tests/introspect.rs` (unités, redéfinitions suivies par les appels directs, les adresses prises, l'inlining, le pliage et l'arité, piles d'appels dans une unité, réserve épuisée), `tests/stl/44-lisp-compile.st` (dont `floor-div` du runtime redéfinie à chaud avec un compteur : `//` et `\\` passent par la nouvelle version, puis rétablie).
- Pile/mémoire : `Push(u64)`, `Pop`, `Dup`, `Alloc(n)` (zéro-initialise), `Free(n)`, `LoadLocal(k)`, `StoreLocal(k)`, `Load`, `Store` (mot 64 bits), `Load8/16/32` (zéro-extension), `Load8S/16S/32S` (extension du signe), `Store8/16/32` (poids faible), mémoire par blocs (une seule instruction de la VM, adresses et longueurs en octets, chaque zone doit tenir sous `sp` sinon `BadAddress`) : `MemCopy` (`dst src n ->`, chevauchement permis), `MemFill` (`dst mots v ->`, mots de 64 bits), `MemCmp` (`a b n -> d` : 0 ou `a[i] - b[i]` au premier octet différent, non signés), `StrLen` (`a -> n`, `BadAddress` sans 0 sous `sp`), `MemFind` (`a n b m -> i`, -1 si absent, 0 si `m = 0`), `MemHash` (`a n -> h`, djb2 sur 32 bits, départ 5381), opérations atomiques (une seule instruction de la VM, donc jamais coupées par une interruption ; mot de 64 bits, adresse en octets **alignée sur 8** sinon `Misaligned`, sous `sp` sinon `BadAddress` ; rendent l'ancien mot) : `Cas` (`adr attendu nouveau -> ancien`, écrit si le mot vaut `attendu`), `Xchg` (`adr v -> ancien`), `FetchAdd` (`adr d -> ancien`, dépassement : `Overflow`, mot inchangé), `FetchAnd`/`FetchOr`/`FetchXor` (`adr masque -> ancien`), `Print` (entier → `Vm::output()`), `PutChar` (octet de poids faible ; `Vm::text()`), `Trap(code)` (→ `VmError::Trap`). `Vm::log()` donne toutes les sorties dans l'ordre (`Out::Int`/`Out::Char`). Accès non alignés autorisés.
- Interruptions (modèle matériel) : drapeau IF (`Sti`/`Cli`, 0 au démarrage), 32 vecteurs (`vm::VECTORS`). `SetHandler` (`vecteur addr ->`, `addr = -1` retire), `Raise` (`vecteur ->`, met en attente), `Vm::raise(n)` depuis Rust (`BadVector` si n >= 32). Livraison au début d'une instruction si IF = 1 et un vecteur en attente a un handler (plus petit numéro d'abord) : la VM empile le n° puis `Call{addr, nargs: 1}`, IF = 0 ; le `Ret(n)` qui dépile ce cadre rétablit IF = 1 et **jette ses valeurs de retour** (une fonction Lisp ordinaire peut servir de handler). Sans handler, l'interruption reste en attente. `ReadKey` rend `term::KEY_SIGNAL` sans attendre tant qu'une interruption livrable est en attente (le programme doit alors ouvrir IF). `SetIrqKey` (`événement ->`, 0 = aucune) : à chaque `Sti` (sondage tous les 512), la touche est cherchée dans les touches en attente, consommée, et lève `SIGINT`. Lisp : `(sti)`, `(cli)`, `(raise n)`, `(set-handler n f)`, `(set-irq-key ev)` (valent 0).
- Tranches de temps, horloge, attente : `SetQuantum` (`n ->`) lève le vecteur `vm::TICK` (30, sans signal POSIX) toutes les `n` **instructions de la VM** (primitives Lisp comprises : déterministe et proche du temps CPU ; 0 = désactivé). Un seul test par instruction : le compte à rebours `countdown` déclenche `slow_path` (fin de tranche, livraison). `arm` : reste de la tranche ; 1 si une interruption est livrable (vérifié à `Sti`, `Raise`, `Vm::raise`, retour d'interruption, `SetHandler` via `resync`) ; au plus `SIGNAL_POLL` (1024) si IF reste ouvert avec un handler (sondage des signaux asynchrones). Tranches actives : coût non mesurable. `Clock` (`-> µs`, monotone depuis la création ; `Vm::set_virtual_clock()` : horloge virtuelle déterministe, 1 µs toutes les `VIRTUAL_IPS` = 100 instructions, et `Idle` saute à l'échéance ; `Vm::instructions()` = instructions exécutées ; le harnais `smalltalk_programs` l'active). `Idle` (`µs -> raison`, -1 = sans délai) : 0 délai écoulé, 1 entrée disponible, 2 interruption livrable, 3 rien ne peut arriver (pas de terminal, plus de touches, ni délai ni signal) ; horloge virtuelle sans terminal : saute directement à l'échéance. `Io::wait_event(timeout) -> Wake` (`StdIo` : `poll` sur stdin et la self-pipe). Lisp : `(set-quantum n)` (vaut 0), `(clock)`, `(idle µs)`.
- Entrée sans blocage de la VM : `InputReady` (`-> 0|1` : `ReadKey` rendrait un événement sans attendre ; sans terminal, vrai aussi en fin d'entrée), `IdleQuiet` (comme `Idle` sans surveiller l'entrée). Touches programmées pour les tests : `Vm::feed_keys_at(µs, touches)` (arrivent à cet instant de `Clock` ; `ReadKey`/`Idle` attendent leur arrivée, avec l'horloge virtuelle le temps saute), `clear_scheduled_keys`. Lisp : `(input-ready)`, `(idle-quiet µs)`.
- Signaux POSIX (`src/signal.rs`) : vecteur = numéro **Linux** du signal sur toutes les plateformes (`signal::SIGINT` 2, `SIGUSR1` 10, `SIGCHLD` 17, `SIGWINCH` 28…, correspondance `os_signal`) ; `SEGV BUS FPE ILL TRAP ABRT SYS KILL STOP` non interceptés (vecteur logiciel seulement). `Vm::attach_signals()` (une seule VM par processus, appelé par les CLI `lisp` et `st`) : `SetHandler` installe le `sigaction` (`SA_RESTART`), le retrait ou la destruction de la VM rétablit l'action d'origine. Handler POSIX = bit dans un `AtomicU64` + octet dans une self-pipe qui réveille `StdIo::read_key` (→ `KEY_SIGNAL`). Tests de vrais signaux : `tests/signals.rs` (binaire à part, un seul test).
- Arithmétique : `Add Sub Mul Div Mod Neg` (erreur `Overflow`, `DivByZero`) ; `AddOvf SubOvf MulOvf` empilent `résultat_wrapping` puis `flag` (0/1, au sommet).
- Flottants IEEE 754 (bits du double dans un mot, opcodes 78-91, plan des nombres étape 1) : `FAdd FSub FMul FDiv FNeg` (jamais d'erreur : infinis, NaN), `FLt FLte FEq` (0/1, fausses avec NaN), `IToF`, `FToI` (tronqué ; NaN ou hors de i64 : `Overflow`), `FMath` (`k x` : 0 sqrt 1 sin 2 cos 3 tan 4 asin 5 acos 6 atan 7 exp 8 ln 9 log10 10 floor 11 ceil 12 round 13 trunc), `FBin` (`k a b` : 0 pow 1 atan2 2 reste), `FToText` (`f adr -> n` : écriture la plus courte qui se relit à l'identique, ≤ 32 octets), `TextToF` (`adr n -> f`, `u64::MAX` si invalide) ; JIT natif pour les opérations, comparaisons et `IToF` (les autres par `jit_step`). Lisp : `f+ f- f* f/ fneg f< f<= f= int->float float->int (fmath k x) (fbin k a b) (float->text f tampon) (text->float adr n)` (`MemOp`, deux compilateurs). Tests : tests de la VM `float_*`, `tests/lang/float.lisp`.
- Bits : `And Or Xor Not` (non logique), `Shl`, `Shr` (arithmétique), `Shru` (logique) ; décalage >= 64 → `InvalidShift`.
- Comparaisons : `Eq Neq Gt Gte Lt Lte`.

## Convention d'appel
- L'appelant empile les arguments puis `Call`. `Call` empile `[ret_ip, ancien_fp, nargs]` puis `fp = sp`.
- Cadre : `[args][ret_ip][old_fp][nargs]` ← `fp` ; locaux/temporaires à `fp + k` (k >= 0).
- Arguments : `LoadLocal(-1)` = dernier argument empilé, `-nargs` = premier. Borné par `nargs`.
- `Ret(n)` : conserve les `n` valeurs du sommet, restaure `sp`/`fp`/`ip`, retire cadre et arguments, réempile les valeurs. `NoFrame` dans le cadre principal (`fp == 0`).
- `pop`, `Free` et `Dup` ne descendent jamais sous `fp` (`StackUnderflow`).
- `StoreLocal` dépile la valeur puis valide l'adresse. Les accès indirects (`Load*`/`Store*`) exigent `adresse + taille <= 8*sp` (`BadAddress`).
- Fin du code sans `Halt` : `IpOutOfRange`.

## Conventions de travail
- Chaque fonctionnalité est testée (cas nominal, bornes `i64::MIN/MAX`, underflow/overflow de pile, erreurs).
- Tests unitaires de la VM avec `Vm::with_memory(code, 64)` ; ne pas allouer 1 Go sauf test dédié.
- Les noms de méthodes de `Asm` suivent les mnémoniques (`rem` pour `Mod`).

## Idées futures (non faites)
Assembleur/désassembleur texte, `swap`/`over` (refusés pour l'instant), I/O réelle.
- **Travail facturé : l'horloge virtuelle suit les gros blocs** (décembre 2026, chantier « primitives longues », étape 2). Avant, une instruction par blocs (`MemCopy`, `MemFill`, `MemCmp`, `StrLen`, `MemFind`, `MemHash`) et une op `Sys` comptaient pour une seule instruction, quelle que soit la taille traitée : copier 4 Mo coûtait 9 µs virtuelles, et un processus qui ne faisait que de grosses copies n'était presque jamais préempté.
  - `Vm::bill(octets, par)` ajoute `octets / par` **instructions de temps** au compteur `billed` : 64 octets par instruction (`BULK_BYTES_PER_INSTR`) pour les blocs, `FETCH` et les entrées des ops du système de fichiers et du réseau ; 8 (`CRYPTO_BYTES_PER_INSTR`) pour `CRYPTO`. Moins de 64 octets : rien.
  - `timed()` (horloge virtuelle, budgets, limites et partage des conteneurs, file déterministe) compte `billed` ; la tranche en cours (`SetQuantum`) en est entamée (`resync`, puis `quantum_left` réduit, au moins 1) : le `TICK` arrive à l'instruction suivante si elle est épuisée. Rien pendant `CLOCK_HIDE`. Copié avec l'état d'un enfant cloné.
  - Le **compte d'instructions ne change pas** : le JIT garde l'interpréteur pour oracle, et les bancs (instructions par unité) ne bougent pas. Déterministe : le coût dépend de la taille, pas de la durée réelle.
  - `INSTR_COUNT` avec `l1 = 1` ajoute le travail facturé : le profileur (`instr-count`) mesure ainsi le temps, y compris le plus long appel d'une primitive. `(String new: 4000000) copy` : `Object>>shallowCopy` passe de 906 à 126 055.
  - Restent comptées pour une instruction : les ops traitées par la VM elle-même (compilation Lisp, messages des VM enfants, image).

  Trouvé en chemin :
  - `88-vatquota` sous `STL_COMPILER=smalltalk` était au bord du tas de 16 Mo (14,4 Mo vivants avant la dernière section) ; le rythme changé l'a fait déborder. Cause de fond, antérieure : ce qu'un tour de vat arrêté par son budget d'allocation a alloué reste vivant après `v stop` (37 tableaux, 3 Mo, tenus par une pile de contexte : aucun objet ordinaire ne les désigne). Le test prend un budget de 1,5 Mo au lieu de 3 Mo ; la fuite reste à corriger.
  - `81-wire-prims` échoue déjà sur `master` sous `STL_COMPILER=smalltalk` (tas plein), sans lien avec ce changement.
  - 25 allocations de 400 Ko dans le tas de 16 Mo du harnais coûtent 1,28 milliard d'instructions, dont 73 % en collectes complètes, avec ou sans facturation (étape 5 du chantier).

  Tests : `src/vm/tests.rs` (`bulk_instructions_bill_virtual_time_without_changing_the_instruction_count`, `billed_work_shortens_the_current_slice`, `clock_hide_also_hides_billed_work`), `tests/stl/72-billed.st` (50 copies de 400 Ko = plus de 3 ms ; un processus plus prioritaire en attente d'un Delay de 3 ms se réveille au milieu de 200 copies, et non après), aussi sous les variantes GC, JIT et compilateur Smalltalk.
- **Bilan du chantier « primitives longues »** (décembre 2026, étapes 1 à 7). Avant, une primitive pouvait bloquer la VM des secondes : pas de préemption, pas de Delay, pas de compositeur. Plus long appel d'une seule primitive (instructions de la VM, CLI, tas de 64 Mo ; 100 instructions = 1 µs virtuelle) :

  | Opération | Avant | Après |
  |---|---|---|
  | 2^100000 // 2^50000 | 1,88 G | 1,17 M |
  | `3000 factorial printString` | 44 M | 0,88 M |
  | `10000 factorial` (total) | 7,1 G | 2,24 G (plus long appel 0,45 M) |
  | 16 Ko × 16 Ko (multiplication) | un appel | 0,51 M (Karatsuba) |
  | `Smalltalk gc` | 68 M | 2,9 M (la remarque) |
  | `Vat retainedBytesOf:` (harnais) | 83 M | 66 M (garde à 10 % du temps) |

  1) mesure (profileur, « Primitives les plus longues », [profileur](profileur.md)) ; 2) travail des instructions par blocs et des ops `Sys` facturé au temps virtuel ; 3-4) grands entiers ([smalltalk](smalltalk.md), `docs/numbers.md`) ; 5-6) collecte complète par tranches et autres parcours du tas ([gc](gc.md)) ; 7) test du bureau réel `the_desktop_stays_responsive_during_long_primitives` (`tests/tui.rs`) : pendant un calcul de collectes, divisions et écritures de grands entiers, un second Workspace aboutit et un Delay de 10 ms réveille son processus en moins de 100 ms (sur `master` : l'évaluation n'aboutit pas en 8 s), guide `docs/applications.md`.

  Reste d'un bloc :
  - les collectes complètes de l'allocateur quand la place manque (`gc-check-slow-run!` : 25 allocations de 400 Ko dans le tas de 16 Mo du harnais coûtent 1,28 G instructions) ;
  - la remarque du GC incrémental ;
  - la mesure mémoire des vats ;
  - le compactage (`Smalltalk compact`, image, clonage d'un monde) ;
  - les changements de forme.

  Défauts antérieurs trouvés en chemin : un tour de vat arrêté par son budget d'allocation laisse ses allocations vivantes (tenues par une pile de contextes) ; `81-wire-prims` déborde du tas sous `STL_COMPILER=smalltalk` (déjà sur `master`).
- **Table de sauts `JumpTable(n)`** (opcode 92, épique #105 étape 6, 2026-12-14) : dépile `i` ; `0 <= i < n` (signé) : saut à `ip + 1 + i`, sinon (négatif, trop grand, `i64::MIN/MAX`) à `ip + 1 + n`, l'instruction qui suit la table ; cible hors du code : `BadJump`. Le code qui suit la table est fait de `n` sauts (`jump` vers chaque clause) puis du défaut. JIT Cranelift : `br_table` (bloc par cible ; une cible hors du code : l'interpréteur) ; JIT WASM : `k + 1` blocs emboîtés et `br_table`, chaque cas pose le numéro du bloc visé (jusqu’à 256 entrées, au-delà par `jit_step` : Node 24 manquait de mémoire pour compiler 4096 blocs emboîtés). Lisp : forme `case` ([lisp](lisp.md)). Tests : `jump_table_*` (`src/vm/tests.rs`), `tests/lang/case.lisp` (interprète, JIT natif et WASM, compilateur Lisp).
- **`Alloc` d'une grande plage sans lire ses pages** (2026-12-12). `Alloc(n)` met la plage à zéro (`Memory::zero_cells`) en ne réécrivant que les pages qui ne le sont pas, mais il les lisait toutes. Au démarrage, la réservation du tas en lit des centaines de Mo de pages neuves : 57 % du temps du fil principal de `st` (profil `perf`).
  - Une plage d'au moins 1 Mo de pages entières est maintenant remplacée par un `mmap` anonyme `MAP_FIXED`, au même endroit et avec les mêmes droits : les pages repartent à zéro, allouées paresseusement, sans être lues. Les bords sont parcourus comme avant. Sans la feature `native`, ou si `mmap` refuse, tout est parcouru.
  - L'adresse de base ne change pas, donc le code du JIT garde un pointeur valable. La taille de page vient de `sysconf` (16 Ko sous macOS arm64).
  - Mesures (CLI, image déjà écrite) : démarrage de `st` sur un script vide de 0,94 s à 0,30 s ; `--no-image` (noyau rechargé) de 10,3 s à 3,9 s.
  - Test : `zero_cells_large_range_remaps_pages` (`src/memory.rs`).
- **Copy-on-write fork of the running VM, opt-in** (2026-12-30, research track #96). `VM_SPAWN` takes the word `cow` for a fork of the VM itself: the memory `[0, 8 sp)` is shared in copy-on-write (`Memory::cow_copy_with`) instead of the live zones being copied, and the base is refreshed in place (pages written since put into it) when no copy maps it any more. The pages written since the base are found by the `PAGEMAP_SCAN` ioctl (Linux 6.7+; `pagemap` read whole otherwise), whose cost follows the mapped pages, not the reserved range. A fork of the host drops from 0.4–3 s (it read the whole reserved old space) to 2–11 ms. `zero_cells` no longer remaps anonymous the pages a copy-on-write base covers (the next copies saw the base there). Measurements and next steps: [piste-96](recherche/piste-96-execution-speculative.md). Tests: `cow_copy_refreshes_the_base_in_place_only_when_no_copy_maps_it`, `zero_cells_of_a_large_range_after_a_cow_copy_reaches_the_next_copies`, `pagemap_scan_finds_the_pages_pagemap_finds` (`src/memory.rs`), `tests/sunit/speculation.st`.
- **Journal of the VM's inputs, opt-in** (2026-12-30, research track #97). `Vm::trace_inputs` writes one line per value entering the VM from outside, with the instruction count: `Sys` results (op, status, digest of the result), `Clock`, `Idle`, `ReadKey`, interrupts merged from outside, deliveries. `st` writes it with `VM_TRACE_INPUTS=FILE` and runs on the virtual clock with `VM_VIRTUAL_CLOCK=1`. Results (JIT on and off give the same counts; virtual-clock runs are identical): [piste-97](recherche/piste-97-debogage-omniscient.md). Tests: `the_input_journal_*` (`src/vm/tests.rs`).
- **Replay of the input journal, opt-in** (2026-12-30, research track #97, step 2). `Vm::replay_inputs` feeds a journal back in place of the host (`src/vm/replay.rs`): `Clock`, `Idle`, `ReadKey`, `InputReady` and host `Sys` ops take the recorded value; the ops the VM answers itself are re-executed and checked; external interrupts are merged at the recorded instruction count (the slow path is armed to stop there); the first mismatch is reported and the VM goes on live. The journal's `sys` lines now carry the status and the result in hex; `InputReady`, waits finished after a park and the interrupt key are journaled too. `st` knobs: `VM_REPLAY_INPUTS=FILE`, `VM_SNAPSHOT_AT=N` + `VM_SNAPSHOT_FILE=F` (snapshot and journal marker), `VM_RESUME_SNAPSHOT=F`, `VM_STATE_DIGEST=1`, `VM_STATE_CHUNKS=F`. Tests: `a_replayed_journal_*`, `a_replay_that_reaches_*`, `journal_lines_parse_back_*`.
- **Fix: instructions counted twice after `IMAGE_LOAD`** (2026-12-30, found by the replay of track #97). `image_load` added the current arming's instructions to `retired`, then `set_if` resynced them again: every instruction run since the last slow path before the load was counted twice (237 588 → 475 176 at the start of `st`), and how many depended on the slicing, so a run in slices (`run_slice`) and a whole run (`run`) parted at the first `TICK` after the load. The load now re-arms before resyncing. Regression: `images_keep_appended_and_patched_code` checks the count, whole and in slices of 2.

## Memory-access checks: what they cost, and cheaper equivalents (2027-01-02, branch `mem-check-bench`)

A measurement study: how much do the VM's safety checks cost, counted in native instructions? Three parts: a focused bench, experimental builds with one family of checks removed, and a semantics-preserving prototype that keeps every check but does it in fewer instructions.

**Bench.** `bench/memcheck/memcheck.rs` (`cargo run --release --example memcheck -- WORKLOAD N [interp|jit]`, `Vm::with_memory` of 64 K cells) runs three loops of raw VM instructions. `mem` does two array `Load`s and one `Store` per iteration, with locals and `Dup` (35 VM instructions). `stack` is locals, `Dup` and `Pop` (22). `call` is one `Call`/`Ret` with two arguments read by `LoadLocal(-k)` (16). The cost of one iteration is `(cost(N2) - cost(N1)) / (N2 - N1)`, which cancels startup and Cranelift compilation. The primary metric is Valgrind's `Ir` (`valgrind --tool=cachegrind --cache-sim=no --branch-sim=yes`): exact and deterministic. `perf stat` (`cpu_core` events, pinned to one P-core, 3 runs) gave the same instruction counts to the unit and adds cycles. The realistic workloads run `st` with `VM_VIRTUAL_CLOCK=1 VM_JIT_SYNC=1`, which makes native instruction counts reproducible to about 10 instructions in 3 G (without them, runs differ by ±5 %). The workloads are `fib` (`25 benchFib`, sends and returns) and AWFY `Bounce` (inner 5), each minus a run that loads the same files with `Eval [ nil ]`, with `--st-jit 0 --st-opt 0` and with default settings. Each variant has its own `ST_IMAGE_DIR`, so the `.native` region cache is never shared between builds with different checks. The first measured run is dropped because caches are still converging.

**Experimental features.** These were for measurement only and were removed before merge. The numbers below were measured with them at commit `298f6f67` of PR #757; to measure again, re-create the features from that commit.

| Feature | Interpreter | Cranelift JIT | Removal is |
|---|---|---|---|
| `unchecked-sp` | `check_below_sp` passes (the memory bound stays) | no `check_below_sp_minus`, no constant-address guard | interpreter: semantic only (an access above `sp` reads or writes VM memory). **JIT: unsafe**, nothing else bounds `mem + a`, so any address reads or writes host memory |
| `unchecked-bounds` | `Memory::read/write/load/store` without the index or slice checks | no `room` (stack overflow) | **unsafe in both**: `sp <= cells` is not an invariant. `Ret` sets `sp = fp - 3 - nargs` with `nargs` read from memory, so a forged frame wraps `sp`, and `LoadLocal(-k)` with a forged `nargs` wraps its address. The JIT can push past the end of the mapping |
| `unchecked-fp` | `pop`/`peek`/`Free` do not test `fp`, `local_addr` does not bound | no `need`, no argument-count guard | interpreter: semantic only (wrapped addresses still fail the memory bound). **JIT: unsafe** (pops below cell 0 read host memory below the mapping) |
| `unchecked-arith` | `Add`/`Sub`/`Mul` wrap | no overflow exit for them | semantic only (wrong value instead of `Overflow`) |

A guard region cannot replace the JIT's bound: addresses are 64-bit values from the program, so only a clamp or a mask (a semantic change) would keep wild addresses inside the VM memory.

**Prototype (semantics-preserving; merged), `proto2` below:**
- Interpreter. Before, a `Load` popped (fp floor, then index and slice bounds of the cell), checked `sp` (`checked_add`, saturating `8 sp`), then `byte_range` and a slice bound again, and copied through a `memcpy` call (the width is a run-time argument). `push`, `Memory::read` and `Memory::write` were out-of-line calls with two bounds each.
- Now one compare `addr + w <= 8 min(sp, cells)` (`Memory::load_below`/`store_below`) replaces `check_below_sp` and the memory bound. Both raised `BadAddress(addr)`, so the error is the same, and `min(sp, cells) * 8` never saturates. `Vm::load`/`store` are inlined, so each `Load*` copies a constant width with one `mov`. A cell access whose index is already bounded (`read`/`write` after `index`, `push` after its `StackOverflow` test) no longer repeats the slice bound. `LoadLocal`/`StoreLocal` with `k >= 0` test `fp + k < min(sp, cells)` once (same `BadAddress(fp + k)`). Negative `k` keeps the old path.
- JIT. The block's constant-address guard (`const_guard`) now also covers the widest access of the block (`w`, or `c + w` for a fused `Push c; Add; Load/Store`): `8 sp0 >= 8 need + widest`. Within the block every access limit is then at least its width, so `a + w > limit` (overflow included) is exactly `a > limit - w`: `lea; cmp; ja` instead of `mov; add; setb; cmp; seta; or; test; jnz`, and the `lea` is shared by accesses with the same limit. A block where the guard fails runs in the interpreter, as with the other block guards. `Shl`/`Shr`/`Shru` by a constant below 64 emit no guard (before, they tested a constant: `xor; test; jnz`).
- Oracle tests: `cargo test --release --test jit --test vmprograms` and the lib tests `vm::`/`memory::` (179) pass.

**Native instruction sequences** (x86-64, release).

Interpreter `Load` (8 bytes), before. `step` calls `Vm::load` (6 pushes of callee-saved registers), which does the following:
```
cmp sp,fp; jbe            ; pop: fp floor
cmp sp-1,cells; jae       ; Memory::read: index
lea 7(,i,8); cmp len; jae ; slice bound
mov (base,i,8),addr
add w,end; jb             ; check_below_sp: checked_add
cmp $2^61,sp; ja          ;   saturating 8 sp
cmp 8sp,end; ja           ;   the bound
shl $3,cells; cmp; jbe    ; byte_range
cmp len,end; ja           ; slice bound
call memcpy               ; variable width (about 19 Ir inside)
... sign extension, then call push (15 Ir: StackOverflow test, slice bound)
```
Cachegrind: 75 Ir in `Vm::load` itself, plus 19.5 in `memcpy`, plus 15 in `push`, per `Load`.

Interpreter `Load`, prototype (inlined in `step`, 24 instructions, 12 of them checks):
```
mov sp,%rdx; cmp fp,%rdx; jbe      ; fp floor
lea -1(%rdx),%rcx; mov %rcx,sp
mov cells,%rdi; cmp %rdi,%rcx; jae ; index of the popped cell
mov base,%r8; mov -8(%r8,%rdx,8),%rsi
cmp $-9,%rsi; ja                   ; addr + 8 overflows
lea 8(%rsi),%r9
cmp %rdi,%rcx; cmovb %rcx,%rdi     ; min(sp, cells)
shl $3,%rdi; cmp %rdi,%r9; jbe     ; the one bound
mov (%r8,%rsi),%rax                ; the load
mov %rax,-8(%r8,%rdx,8); mov %rdx,sp  ; push into the popped cell: no check left
jmp dispatch
```
Without any check (`all`), what remains is the pop, the load and the push's `StackOverflow` test.

Cranelift `Load`, fused `Push 24; Add; Load` (from the `VM_JIT_DUMP` listing, which now also prints the machine code):
```
before: mov %rax,%r12; add $8,%r12; setb %sil; cmp %rbx,%r12; seta %r12b; or %r12d,%esi; test %sil,%sil; jnz  ; 8
        mov (%r15,%rax),%r12
proto:  lea -8(%rbx),%rsi; cmp %rsi,%rax; ja      ; 3 (the Store to the same address: cmp; ja, 2)
        mov (%r15,%rax),%r12
all:    mov 0x18(%rcx,%rax,8),%rsi                ; the address add folds into the operand
```
Before, a `Store` had the same 8-instruction check plus the store.

**Microbench, per iteration** (`Ir` from Valgrind = `perf` instructions. Cycles: median of 9 differences of 3 runs each, pinned to P-core 6, machine load about 20):

| workload | mode | variant | instr/iter | save % | cycles/iter (min-max) | save % | IPC |
|---|---|---|---|---|---|---|---|
| mem | interp | base | 3589.0 | 0.0 | 1247.0 (1217.1-1278.6) | 0.0 | 2.88 |
| mem | interp | proto2 | 2462.0 | 31.4 | 832.0 (822.8-847.8) | 33.3 | 2.96 |
| mem | interp | sp | 3529.0 | 1.7 | 1274.9 (1257.8-1297.4) | -2.2 | 2.77 |
| mem | interp | bounds | 2511.0 | 30.0 | 844.2 (824.2-850.9) | 32.3 | 2.97 |
| mem | interp | fp | 3081.0 | 14.2 | 1060.2 (1038.9-1066.6) | 15.0 | 2.91 |
| mem | interp | arith | 3593.0 | -0.1 | 1278.2 (1272.9-1294.6) | -2.5 | 2.81 |
| mem | interp | all | 2178.0 | 39.3 | 749.3 (701.4-764.2) | 39.9 | 2.91 |
| mem | jit | base | 74.0 | 0.0 | 24.2 (24.1-24.7) | 0.0 | 3.06 |
| mem | jit | proto2 | 56.0 | 24.3 | 18.4 (18.3-18.7) | 24.0 | 3.05 |
| mem | jit | sp | 48.0 | 35.1 | 18.6 (18.0-18.7) | 23.0 | 2.57 |
| mem | jit | bounds | 70.0 | 5.4 | 23.0 (22.3-23.2) | 5.1 | 3.05 |
| mem | jit | fp | 70.0 | 5.4 | 22.0 (19.0-22.4) | 8.9 | 3.18 |
| mem | jit | arith | 63.0 | 14.9 | 22.4 (21.5-23.3) | 7.4 | 2.81 |
| mem | jit | all | 26.0 | 64.9 | 15.7 (15.6-16.2) | 35.1 | 1.65 |
| stack | interp | base | 2160.0 | 0.0 | 747.5 (674.5-757.7) | 0.0 | 2.89 |
| stack | interp | proto2 | 1509.0 | 30.1 | 490.6 (487.3-494.6) | 34.4 | 3.08 |
| stack | interp | sp | 2160.0 | 0.0 | 757.4 (747.2-763.2) | -1.3 | 2.85 |
| stack | interp | bounds | 1432.0 | 33.7 | 480.8 (459.5-483.5) | 35.7 | 2.98 |
| stack | interp | fp | 1918.0 | 11.2 | 659.3 (654.8-671.3) | 11.8 | 2.91 |
| stack | interp | arith | 2162.0 | -0.1 | 750.5 (745.8-755.4) | -0.4 | 2.88 |
| stack | interp | all | 1341.0 | 37.9 | 460.9 (452.8-463.0) | 38.3 | 2.91 |
| stack | jit | base | 30.0 | 0.0 | 9.5 (9.2-9.9) | 0.0 | 3.16 |
| stack | jit | proto2 | 30.0 | 0.0 | 9.8 (9.3-10.4) | -3.0 | 3.06 |
| stack | jit | sp | 30.0 | 0.0 | 10.2 (9.8-10.8) | -7.5 | 2.94 |
| stack | jit | bounds | 26.0 | 13.3 | 8.8 (8.7-8.8) | 7.9 | 2.97 |
| stack | jit | fp | 26.0 | 13.3 | 8.3 (8.3-8.4) | 12.4 | 3.12 |
| stack | jit | arith | 22.0 | 26.7 | 8.4 (8.1-8.5) | 11.4 | 2.61 |
| stack | jit | all | 14.0 | 53.3 | 8.2 (8.1-8.2) | 14.2 | 1.72 |
| call | interp | base | 1892.0 | 0.0 | 680.0 (670.5-688.3) | 0.0 | 2.78 |
| call | interp | proto2 | 1346.0 | 28.9 | 452.4 (446.4-461.6) | 33.5 | 2.98 |
| call | interp | sp | 1892.0 | -0.0 | 692.3 (684.1-697.3) | -1.8 | 2.73 |
| call | interp | bounds | 1278.0 | 32.5 | 447.7 (444.2-450.2) | 34.2 | 2.85 |
| call | interp | fp | 1698.0 | 10.3 | 614.8 (600.4-625.8) | 9.6 | 2.76 |
| call | interp | arith | 1893.0 | -0.1 | 656.6 (643.6-664.9) | 3.4 | 2.88 |
| call | interp | all | 1214.0 | 35.8 | 428.3 (424.4-432.9) | 37.0 | 2.83 |
| call | jit | base | 146.0 | 0.0 | 42.0 (40.9-43.4) | 0.0 | 3.48 |
| call | jit | proto2 | 146.0 | -0.0 | 42.5 (42.2-43.0) | -1.4 | 3.43 |
| call | jit | sp | 146.0 | -0.0 | 42.5 (41.3-44.8) | -1.3 | 3.43 |
| call | jit | bounds | 133.0 | 8.9 | 39.3 (38.6-40.4) | 6.4 | 3.39 |
| call | jit | fp | 128.0 | 12.3 | 38.5 (37.4-39.7) | 8.3 | 3.33 |
| call | jit | arith | 142.0 | 2.7 | 41.7 (40.5-43.2) | 0.7 | 3.41 |
| call | jit | all | 109.0 | 25.3 | 33.2 (32.8-33.9) | 20.8 | 3.28 |

**`st` workloads, native instructions and cycles net of the load-only run** (P-cores 2,4; instructions: the last two of three runs, identical to ±0.1 M; cycles: their min and max):

| workload | mode | variant | net Minstr | save % | net Mcycles (min-max) | save % | IPC | net Mbranch | net br-miss K |
|---|---|---|---|---|---|---|---|---|---|
| fib | --st-jit 0 --st-opt 0 | base | 1214.5 (±0.01) | 0.0 | 608 (606-609) | 0.0 | 2.00 | 203.9 | 453 |
| fib | --st-jit 0 --st-opt 0 | proto2 | 1102.8 (±0.00) | 9.2 | 524 (512-536) | 13.8 | 2.11 | 204.5 | 408 |
| fib | --st-jit 0 --st-opt 0 | sp | 1000.3 (±0.00) | 17.6 | 451 (440-463) | 25.8 | 2.22 | 177.4 | 407 |
| fib | --st-jit 0 --st-opt 0 | bounds | 1011.7 (±0.00) | 16.7 | 500 (495-504) | 17.7 | 2.02 | 172.8 | 460 |
| fib | --st-jit 0 --st-opt 0 | fp | 1099.4 (±0.00) | 9.5 | 536 (532-540) | 11.7 | 2.05 | 183.5 | 293 |
| fib | --st-jit 0 --st-opt 0 | arith | 1072.7 (±0.00) | 11.7 | 511 (507-516) | 15.9 | 2.10 | 186.9 | 288 |
| fib | --st-jit 0 --st-opt 0 | all | 578.1 (±0.01) | 52.4 | 243 (239-246) | 60.1 | 2.38 | 109.6 | 167 |
| fib | default | base | 1644.5 (±0.00) | 0.0 | 917 (868-966) | 0.0 | 1.79 | 302.8 | 1811 |
| fib | default | proto2 | 1420.2 (±0.01) | 13.6 | 778 (768-787) | 15.2 | 1.83 | 269.5 | 1314 |
| fib | default | sp | 1422.4 (±0.01) | 13.5 | 737 (678-795) | 19.6 | 1.93 | 269.7 | 1455 |
| fib | default | bounds | 1392.0 (±0.01) | 15.4 | 736 (718-753) | 19.8 | 1.89 | 246.6 | 1247 |
| fib | default | fp | 1472.8 (±0.00) | 10.4 | 824 (824-824) | 10.1 | 1.79 | 261.7 | 1511 |
| fib | default | arith | 1545.1 (±0.01) | 6.0 | 780 (712-849) | 14.9 | 1.98 | 285.9 | 1030 |
| fib | default | all | 898.7 (±0.01) | 45.4 | 445 (438-452) | 51.4 | 2.02 | 162.1 | 960 |
| bounce | --st-jit 0 --st-opt 0 | base | 777.2 (±0.02) | 0.0 | 431 (407-455) | 0.0 | 1.80 | 133.5 | 670 |
| bounce | --st-jit 0 --st-opt 0 | proto2 | 713.7 (±0.00) | 8.2 | 400 (386-414) | 7.3 | 1.79 | 132.1 | 219 |
| bounce | --st-jit 0 --st-opt 0 | sp | 663.6 (±0.00) | 14.6 | 334 (320-347) | 22.6 | 1.99 | 118.9 | 98 |
| bounce | --st-jit 0 --st-opt 0 | bounds | 651.6 (±0.00) | 16.2 | 363 (356-370) | 15.8 | 1.80 | 111.0 | 422 |
| bounce | --st-jit 0 --st-opt 0 | fp | 703.1 (±0.00) | 9.5 | 362 (334-390) | 16.0 | 1.94 | 117.5 | 68 |
| bounce | --st-jit 0 --st-opt 0 | arith | 699.4 (±0.00) | 10.0 | 398 (392-404) | 7.6 | 1.76 | 122.7 | 455 |
| bounce | --st-jit 0 --st-opt 0 | all | 391.3 (±0.01) | 49.6 | 217 (193-241) | 49.7 | 1.80 | 70.7 | 456 |
| bounce | default | base | 802.2 (±0.02) | 0.0 | 405 (350-460) | 0.0 | 1.98 | 150.6 | 134 |
| bounce | default | proto2 | 691.5 (±0.01) | 13.8 | 384 (377-391) | 5.3 | 1.80 | 131.7 | 840 |
| bounce | default | sp | 715.6 (±0.00) | 10.8 | 384 (368-401) | 5.1 | 1.86 | 137.6 | 1278 |
| bounce | default | bounds | 666.7 (±0.01) | 16.9 | 338 (322-355) | 16.6 | 1.97 | 120.8 | 430 |
| bounce | default | fp | 724.3 (±0.00) | 9.7 | 372 (366-379) | 8.1 | 1.94 | 131.6 | 458 |
| bounce | default | arith | 757.6 (±0.01) | 5.6 | 371 (368-374) | 8.5 | 2.04 | 143.8 | 689 |
| bounce | default | all | 466.1 (±0.01) | 41.9 | 236 (225-247) | 41.7 | 1.97 | 86.6 | 331 |

**Reading.**
- Interpreter. The checks themselves are a dozen instructions per memory operation. What cost was the duplicated checks and what they prevented: a `memcpy` call per access and out-of-line `push`/`read`/`write`, each with a panic path. `unchecked-bounds` saves 30-34 % of the interpreter's instructions, but it is unsafe. The prototype gets 29-31 % without any semantic change. Removing everything else (`all`) adds 6-8 points on top: the `fp` floor (10-14 % alone, about 2 instructions per pop) and the `sp` bound (under 2 %). The arithmetic checks cost nothing in the interpreter (`checked_add` is an `add; jo`). What remains is the dispatch (`step` about 54 Ir and `run_any` 9 per VM instruction).
- JIT. The `sp` bound of `Load`/`Store` was the expensive check: 8 instructions per access, a third of the `mem` loop and 11-18 % of the `st` workloads. The one-compare form removes about two thirds of it (3 instructions, 2 when the limit is shared). `need`/`room` are once per block (about 4 instructions a block). The overflow exits of `Add`/`Sub`/`Mul` cost 4 instructions each (`add; seto; test; jnz`, because Cranelift materializes the flag). In cycles the gains are smaller than in instructions (the `mem` loop is bound by its memory dependences: `all` runs at IPC 1.65).

- `st`. Most VM instructions run as Cranelift code with short blocks, so all four families count. Removing one family saves: `sp` 11-18 %, `bounds` (`room` in the JIT, the cell bounds in the interpreter paths) 15-17 %, `fp` (`need`) 9-10 %, overflow 6-12 %. All four together save 42-52 %, but that build is unsafe. The safe prototype saves 8-14 % of the native instructions (cycles 5-15 %, noisy).

**Proposals not prototyped** (each keeps the semantics):
- Merge the per-block `need`/`room` guards along a run of blocks (a loop body's blocks all check the same `sp - fp` and `sp + peak`).
- Hoist the bound of several accesses off the same base in a block (object header and fields). Check `a + max_off + w` once at the first access, whose ip is the exit (the interpreter redoes everything from there).
- Keep `sp`'s limit in a register across blocks (it is recomputed per block from the `sp` variable).
- An overflow exit as `add; jo`. Cranelift 0.131 lowers `sadd_overflow` + `brif` as `seto; test; jnz`. For `+ c`, `cmp a, MAX - c; jg` would also be shorter.
- Make `sp <= cells` an invariant (bound `Ret`'s new `sp`). The pop's index check would then go too, but `Ret` would raise its error at a different point: a semantic change, to be decided.
