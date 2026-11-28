# VM à pile en Rust, Lisp bas niveau et Smalltalk — contexte projet

Crate `vm` (edition 2024, `publish = false`) ; dépendances : `memmap2`, `libc`, TLS `rustls` (ring), `ring`, `rcgen`, JIT `cranelift-*` 0.131 (dernière version pour Rust 1.92). Langue de travail : **français** (code, commentaires, messages, commits). Ce fichier garde les règles ; l'historique des plans, les détails et les mesures sont dans [`docs/journal/`](docs/journal/README.md), les guides d'utilisation dans `docs/`.

## Commandes
- `cargo test` (tout) ; `cargo test --release --test smalltalk` (suite Smalltalk, ≈ 1 min 30) ; `[profile.test] opt-level = 3` : pas de vérification des débordements en test.
- `cargo clippy --all-targets` : sans warning (CI : `-D warnings`). `cargo fmt` (140 colonnes), vérifié par la CI.
- `./bench/check.sh` : bancs (instructions de la VM par unité, déterministes) comparés à `bench/baseline.txt`, échec au-delà de `BENCH_THRESHOLD` % (3) ; `--update` seulement après un changement voulu et accepté. `./bench/run.sh [nom…]`, `bench/realtime/*.st` (temps réel, pas dans la CI).
- `cargo deny check` ; `cargo check --target wasm32-unknown-unknown --no-default-features` (et clippy) : la bibliothèque sans la feature `native` (job `wasm`).
- Binaires : `vm` (démo), `lisp`, `st` (`cargo run --release --bin st -- [-i] [--gui] fichiers.st`, `st --help`). **`st` embarque le runtime et le noyau à la compilation** (`build.rs`) : recompiler après un changement d'un `.st` ou d'un `.lisp` du runtime.
- Page web : `./wasm/build-web.sh`, `node wasm/relay.mjs` ; tests sous Node : voir [journal/wasm.md](docs/journal/wasm.md) et `docs/web.md`.

## Où trouver quoi
| Sujet | Code | Journal / guide |
|---|---|---|
| VM, instructions, mémoire, interruptions, `Sys` | `src/vm.rs`, `src/instr.rs`, `src/memory.rs`, `src/fs.rs` (ops `Sys`, `RealFs`, `MemFs`), `src/term.rs`, `src/signal*.rs` | [vm](docs/journal/vm.md) |
| JIT Cranelift / WASM | `src/vm/jit.rs`, `src/vm/wasmjit.rs`, `src/vm/nojit.rs` | [jit](docs/journal/jit.md), `docs/jit.md` |
| VM enfants, groupe de fils, files déterministes | `src/vm/children.rs`, `src/vm/pool.rs`, `src/executor.rs` | [conteneurs](docs/journal/conteneurs.md) |
| Lisp : compilateur, débogueur, compilation à chaud | `src/lang/*.rs`, `src/lang/stdlib.lisp`, `debug.lisp`, `src/lang/lc/*.lisp` | [lisp](docs/journal/lisp.md) |
| Runtime Smalltalk (en Lisp) | `st/NN-*.lisp` (ordre alphabétique) | [smalltalk](docs/journal/smalltalk.md), [performance](docs/journal/performance.md) |
| GC, become, changement de forme | `st/15-gc.lisp`, `st/47-reflect.lisp` | [gc](docs/journal/gc.md) |
| JIT des méthodes Smalltalk | `st/31-stjit.lisp` | [jit](docs/journal/jit.md) |
| Sûreté de la structure (vérification, gel) | `st/22-verify.lisp`, `st/23-structure.lisp`, `st/24-vatsym.lisp` | [vats](docs/journal/vats.md) |
| Noyau Smalltalk | `st/kernel/NN-*.st` | par thème : [compilateur](docs/journal/compilateur.md), [types](docs/journal/types.md), [shell](docs/journal/shell.md), [bureau](docs/journal/bureau.md), [code](docs/journal/code.md), [odb](docs/journal/odb.md), [vats](docs/journal/vats.md), [plans](docs/journal/plans.md), [discussion](docs/journal/discussion.md), [registre](docs/journal/registre.md), [profileur](docs/journal/profileur.md), [tests-framework](docs/journal/tests-framework.md) |
| Image, éléments de démarrage | `src/image.rs`, `st/90-boot.lisp` | [compilateur](docs/journal/compilateur.md) |
| Page web | `web/`, `wasm/` | [wasm](docs/journal/wasm.md), `docs/web.md` |
| Outillage, CI, publication | `.github/`, `bench/`, `deny.toml` | [outillage](docs/journal/outillage.md) |

Guides : `docs/bureau.md`, `docs/applications.md`, `docs/types.md`, `docs/tests.md`, `docs/vats.md`, `docs/numbers.md`, `docs/jit.md`, `docs/web.md`. **Quand on ajoute ou change une fonctionnalité** : une entrée dans le fichier du journal du thème (ce qui a été fait, pourquoi, mesures, tests), le guide concerné s'il y en a un ; ici seulement une règle, un piège ou une commande nouvelle.

## Feature `native` et wasm32
Tout ce qui dépend de l'hôte est derrière la feature `native` (par défaut) : mmap, signaux POSIX, terminal réel, `RealFs`/réseau réel, JIT Cranelift, binaires. Sans elle : mémoire `Vec`, `signal_none.rs`, `MemFs`, JIT WASM (`wasmjit.rs`) ou aucun (`nojit.rs`). Garder la bibliothèque compilable pour `wasm32-unknown-unknown` et `wasm32-wasip1` (sous WASI : pas de fils, une panique arrête tout).

## Modèle de la VM
- Cellule = `u64` ; arithmétique et comparaisons en `i64` (bit à bit). Mémoire unifiée : la pile grandit depuis 0, `sp` = prochaine cellule libre (en cellules) ; **les adresses de `Load`/`Store` et du Lisp sont en octets** (cellule c = 8c). Code à part (`Vec<Instr>`), `ip` = indice d'instruction.
- Binaires : `a` empilé d'abord, `b` au sommet, résultat `a op b`. Comparaisons et `Not` : 0/1 ; saut : 0 = faux. `Add Sub Mul Div Mod Neg` : `Overflow`/`DivByZero` ; `AddOvf…` empilent résultat puis drapeau. Décalage ≥ 64 : `InvalidShift`.
- Appel : arguments puis `Call{addr,nargs}` qui empile `[ret_ip][old_fp][nargs]`, `fp = sp` ; `LoadLocal(-1)` = dernier argument, `-nargs` = premier, `k >= 0` = locaux ; `Ret(n)` garde les n valeurs du sommet. `Pop`/`Free`/`Dup` jamais sous `fp` ; `Load*`/`Store*` exigent `adresse + taille <= 8 sp`. Fin du code sans `Halt` : `IpOutOfRange`.
- **Encodage stable** (`Instr::encode`/`decode`, `OPCODES`, trois mots `[opcode a b]`) : opcode = ordre de déclaration, **ne jamais réordonner** ; une instruction nouvelle s'ajoute à la fin (images, code ajouté, JIT, désassembleur Lisp `dbg-mnemonics-text` vérifié contre Rust).
- **Ops `Sys`** (`p1 l1 p2 l2 op` → statut `-errno`, résultat par `FETCH`) : numéros dans `src/fs.rs` ; une op nouvelle prend le numéro suivant libre, s'implémente pour `RealFs` **et** `MemFs` (déterministe, pour les tests), et passe par `Fs sys:a:b:` côté Smalltalk (chemins rendus absolus par rapport au répertoire du processus). Certaines ops sont traitées par la VM elle-même (introspection, code ajouté, VM enfants).
- Interruptions : IF (`Sti`/`Cli`), 32 vecteurs, livraison au début d'une instruction ; tranches `SetQuantum` comptées en **instructions de la VM** (une instruction par blocs = une instruction) ; horloge virtuelle déterministe dans les harnais (1 µs pour 100 instructions). `run_slice` ne bloque jamais (VM garée).
- Le JIT a l'interpréteur pour **oracle** : mêmes sorties, mêmes erreurs, même compte d'instructions, même `sp`/`ip` (`tests/jit.rs`, `tests/wasmjit.rs`). Code natif jeté à tout `CODE_PATCH`.
- Tests unitaires de la VM : `Vm::with_memory(code, 64)` (jamais 1 Go sauf test dédié) ; méthodes de `Asm` nommées comme les mnémoniques (`rem` pour `Mod`).

## Lisp (`src/lang/`)
- Seul type : mot i64 (0 = faux) ; chaînes UTF-8 terminées par 0 ; **aucun check dynamique** ; chaque expression laisse une valeur (`set!`, `while`, `store`… valent 0). Pas de `+`/`*` modulaires : tout dépassement est une erreur VM (hachages masqués sur 30/32 bits) ; pour tester un dépassement : `(+? a b repli)`.
- `trap` exige un littéral ; un nom de `struct` réserve ses accesseurs (`vec`, `htab`…) ; une fonction qui lit son propre cadre ne doit pas être inlinée (y mettre un `return`) ; une fonction inlinée disparaît des piles d'appels.
- `xmalloc` (trap 2 si la mémoire manque) pour toute structure ; `malloc` rend 0. `free p` rend un bloc de `malloc` (listes par taille ; `heap-ptr` ne recule jamais) ; **la mémoire rendue par `malloc` est toujours à zéro**. Ne rendre qu'un bloc que plus rien ne désigne (un `sb-str` gardé, un texte de métadonnées fusionné pointent dedans).
- Deux compilateurs d'unités à chaud, même code octet pour octet : le service Rust (`lang::incremental`, par défaut) et le compilateur Lisp (`src/lang/lc`) ; le compilateur Rust reste l'amorce et l'oracle (`tests/lc.rs`).
- Tests : `tests/lang/NAME.lisp` + `.out` (stdout exact) ou `.err` (sous-chaîne) ; **un programme golden ne doit jamais boucler**.

## Runtime Smalltalk (en Lisp, `st/`)
- **Valeurs** : SmallInteger tagué (bit 0 = 1, 63 bits : `st-int`/`int-val`), SmallFloat64 immédiat (bits bas 010), sinon adresse alignée sur 8. **Tester `ptr?` avant de lire un en-tête** (`int?`, `imm?`, `float?`). Objet = `[classe][méta][champs]`, méta = `taille << 8 | format` (0 pointeurs, 1 octets, 2 mots, 3 bloc libre ; bits : 3 gelé, 4 marqué/recopié, 5 remplacé, 6 surveillé (base objet), 7 échappé (contextes) ; `meta-used` sur une classe : elle a eu une instance ou une sous-classe).
- **CompiledMethod** `[nargs][ntemps][pile][littéraux][octets][sélecteur][classe][primitive][source][lines][tempNames][jitState]` ; blocs = CompiledMethod à part (littéral de `PUSH_BLOCK`). **Context** `[sender][pc][sp][méthode][receveur][outer][temps][pile]`. **BlockClosure** `[outerContext][method][receiver][selector]`. **Process** : `[ctx][priority][state][name][seq][sem][main][mask][env][sysResult][onTerminated][vat][allocated][allocBudget]`. L'ordre des ivars des classes créées par l'amorçage (`om-init!`) est fixé : ne pas le changer côté Smalltalk.
- **Méthodes vérifiées et gelées** : toute installation passe par `method-install!` (`method-verify!` : indices, sauts, littéraux, profondeur, champs structurels) ; `class-add-method!` est l'écriture brute (tests seulement). Les champs que le runtime lit à place fixe sont en lecture seule pour le Smalltalk (`runtime-field?`), les symboles et les tables des classes sont gelés.
- **Primitives** : groupes `run-prim!`…`run-prim11!` dans `prim-groups` ; chaque groupe rend `prim-unknown` pour un numéro qui n'est pas le sien. Dans une primitive, **relire receveur et arguments (`arg!`) après `gc-ensure!`**. Une primitive qui échoue exécute le code de repli de la méthode (qui doit donner le même résultat ou la même erreur). **Toute nouvelle méthode à primitive doit être déclarée dans `st/kernel/84-typesprims.st`** (vérifié par `tests/stl/38-typesprims.st`). Préférence de l'utilisateur : **pas de nouvelle primitive d'accélération** ; chercher d'abord un mécanisme générique. Primitives refusées dans un vat léger : table `vat-deny` (`24-vatsym.lisp`) ; dans un conteneur scellé : `vmw-sealed-denied?`.
- **Interpréteur** : `ip-code`/`ip-lits` recalculés par `ctx-cache!` — **tout code qui affecte `ip-ctx` autrement que par `ctx-load!` doit l'appeler** ; arrêter `run!` par `(st-abort! 1|2)` (jamais `set! st-abort` sauf remise à 0). Le chemin rapide `SEND_ARITH` (et `==`) ignore une redéfinition de `SmallInteger>>+` & co.
- Noms des classes = symboles créés avant `Symbol` (`fix-symbol-classes!`). Débogage : `st-disasm`, `st-backtrace`, `heap-verify` (0 = tas cohérent) ; traps : 2 tas plein, 3 doesNotUnderstand fatal, 4 quota, 5 temps, 9 erreur fatale du runtime.

## GC et racines (à respecter dans tout code Lisp du runtime)
- Générationnel : eden + survivants (copie, Cheney), ancien tas non mobile (mark & sweep **incrémental**), cartes pour les gros objets ; compactage seulement pour le clonage d'un monde, l'image, la fragmentation. Détails : [journal/gc.md](docs/journal/gc.md).
- **Collecte seulement aux points sûrs** : `gc-check!` (avant send, super-send, push-block), `gc-ensure! n` (primitives d'allocation). Jamais de collecte hors d'un point sûr.
- **Ne jamais garder un objet dans une variable Lisp à travers un point sûr** : un objet jeune bouge à chaque collecte mineure. Le relire depuis la pile ou le contexte, ou passer par `root-add!`/`root-get`.
- **Toute nouvelle globale Lisp qui désigne un objet est une racine** : l'ajouter à `roots-map!` (`15-gc.lisp`, utilisé par le GC, le clonage, le compactage). Une globale Lisp d'objet survit à `gc!` mais pas au compactage si elle n'est pas une racine. Un entier brut ne doit jamais être relogé (seules les racines le sont).
- **Barrière d'écriture** : toute écriture d'un pointeur dans un objet passe par `oop-at-put!` (`wb-at!` : case et carte) ou `wb!` (mot de classe, petit objet) ; `ctx-at-put!` = sans barrière, **seulement** pour les contextes, les objets qu'on vient d'allouer, les entiers. Un contexte ancien reste toujours mémorisé. Pendant le marquage, la barrière grise la valeur écrite (`gc-shade!`) ; une copie de pointeurs par blocs appelle `remember-range!` / `gc-regray!`. Vérification : `ST_GC_VERIFY=1` (« barrière manquante »).
- Objets transférés (`becomeForward:` paresseux, `fwd-live`) : tout code qui compare des identités ou lit un objet reçu doit suivre le remplaçant (`fwd`, `fwd-same?`) là où le runtime le fait déjà (recherche, primitives, `==`).
- Les contextes sont parcourus en entier (pile au-dessus de `sp` comprise) : une valeur restée sur une pile reste vivante ; `ctx-alloc` remet à nil un contexte recyclé ; un contexte échappé (`meta-escaped`) n'est jamais recyclé.
- Le parcours du tas passe par `(heap-first)`/`(heap-after o)` (jamais `om-base`/`om-free` hors du GC) ; un objet alloué pendant un parcours peut être vu ou non.
- Après toute modification du GC : suite entière aussi sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536` et `ST_JIT_THRESHOLD=1`.

## Noyau Smalltalk (`st/kernel/*.st`)
- Chargé par ordre alphabétique après le runtime ; syntaxe de classes GNU (`Object subclass: Foo [ | a | m [ ] Foo class >> n [ ] Var := expr. ]`, `Foo extend [ ]`, `Eval [ ]`). Une méthode n'est cherchée qu'à l'exécution : un fichier peut se servir de classes chargées après lui, pas un `Eval` ou une valeur initiale de variable de classe.
- Un nouveau fichier du noyau : sa catégorie par défaut vient de la table `SystemOrganizer class >> kernelUnits` (`82-categories.st`, par préfixe du nom) ; le noyau réduit des conteneurs (`OutlineSandbox kernelFiles`) ne contient que certains fichiers ; les fichiers `99-x*` / `99-z*` sont chargés après les conteneurs (absents de leur modèle).
- Deux compilateurs Smalltalk qui produisent les mêmes CompiledMethod octet pour octet : celui du runtime (Lisp, `st/60-80`, amorce et oracle) et `84-st*.st` (par défaut dans la CLI après le démarrage). Tout changement de la syntaxe ou du code produit se fait **dans les deux**, et se vérifie avec `STL_COMPILER=smalltalk`.
- Processus : priorités strictes, tranches de 10 ms par défaut, préemption jamais dans une primitive. Chaque processus a son environnement (`#cwd`, variables d'environnement, redirection du Transcript), hérité par copie. Le bureau : un compositeur (priorité 6) + **un processus par application** (5) + calculs (4) ; seul le processus d'une application touche à ses vues (`post:`/`sync:` ; `desktop defer:`/`sync:`), le compositeur n'attend jamais une application. Voir `docs/applications.md`.
- Base objet : un objet persistant ne s'écrit que dans une transaction de la session **de son processus** ; dans le code qui manipule des `DbStub`, ne leur envoyer que `==`, `dbIsStub`, `identityHash`, `dbStubOid`, `dbStubDb` (tout autre message les charge). Fermer une vue `ObjectDB read:` (`close`) : sinon elle garde tout ce qu'elle a chargé.
- Vats : E strict (`wait` interdit pendant un tour) ; dans le code des vats, n'envoyer à une `FarRef`/`Promise`/`LightRef` que son protocole (`aFarRef -> x` est un envoi lointain ; `Association key:value:`) ; `ifTrue:` (en ligne) sur une promesse est une erreur fatale du runtime.

## Tests
- Harnais : `tests/smalltalk.rs` — `runtime_programs` (`tests/st/*.lisp`, `check-eq`), `smalltalk_programs` (`tests/stl/*.st` + `.txt` texte exact ou `.err`), `smalltalk_suites` (`tests/sunit/*.st`, framework `TestCase`), `smalltalk_features` (`tests/features/*.feature`) ; `tests/shell.rs` (REPL), `tests/tui.rs` (bureau réel, émulateur VT) ; `tests/common` = image du noyau partagée par les tests d'un binaire.
- Variables : `STL_ONLY=nom`, `STL_BLESS=1` (écrit le `.txt` obtenu : relire le diff), `STL_TIMES=1`, `SUNIT_ONLY=nom`, `SUNIT_VERBOSE=1`, `FEATURE_ONLY`, `STL_COMPILER=smalltalk`, `ST_JIT_THRESHOLD=1`, `ST_GC_VERIFY=1`, `ST_GC_YOUNG=octets`, `ST_GC_STEP=n`, `VM_JIT=0`, `TUI_DEBUG=1`.
- Les harnais utilisent **`MemFs`** et l'**horloge virtuelle** (déterministe ; tas de 16 Mo, conteneurs dans la file déterministe). **Ne jamais lancer avec la CLI `st` un test qui touche aux fichiers** (elle prend le vrai système de fichiers) : passer par le harnais.
- Chaque fonctionnalité est testée : cas nominal, bornes (`i64::MIN/MAX`, `SmallInteger maxVal`), pile, erreurs ; pour le JIT, le GC, les deux compilateurs : sous les variantes ci-dessus. Un test du framework a 5 s (virtuelles) par défaut (`defaultTimeoutMs`, `<timeout: ms>`).
- Ordre exact des processus : commencer par `Processor timeSlice: 0`. Attendre un processus par un sémaphore ou un drapeau posé à la fin, jamais par un seul `Processor yield` (les décalages d'instructions changent le rythme). Bureau réel : touches d'avance traitées avant qu'un calcul reprenne ; programmer la suite avec `feed_keys_at` ; les tests règlent `unresponsiveMicros` très haut ; chercher dans le texte de l'écran, pas dans la sortie brute (rendu différentiel).

## Pièges connus
- `1 to: n do: [:i | … [ … i … ] …]` (inliné) : tous les blocs partagent la même variable `i` ; `(1 to: n) do:` pour capturer une valeur par tour.
- Un guillemet double dans un commentaire Smalltalk le ferme. `nil`, `true`, `false` sont réservés (d'où `Is nilValue`). Le parseur ne garde pas `true` comme argument d'un pragma.
- Cascade : `(self expect: x) to beAtLeast: 1; beAtMost: 5` — `; to …` n'est pas valide. `sortBy:` des pipes prend un bloc. `String>>lines` = mots (utiliser `splitLines`). `Dictionary>>copy` partage son stockage. `Dictionary =` est l'identité.
- Menu ≡ et menus du bureau : **une entrée est choisie par la première lettre de son libellé** ; un nouveau libellé ne doit pas reprendre l'initiale d'un autre.
- `ShellTool`, `Debugger`… héritent d'`Application` : ne pas réutiliser ses noms de variables (`process`, `desktop`, `state`…).
- Un test qui lance une suite contenant sa propre classe se relance sans fin. Un objet capturé par un bloc vivant reste vivant (références faibles : créer objets et actions dans des méthodes à part).
- Une valeur gardée dans une globale Lisp n'est pas propre à un conteneur : un conteneur est une VM à part (mémoire copiée), les échanges passent par des messages copiés (Wire).
- Mémoire Lisp (`malloc`) jamais rendue : le compilateur du runtime (≈ 1 Ko par évaluation), les unités Lisp et les tampons la consomment ; le code ajouté à la VM (traductions du JIT, unités) ne fait que grandir. Mesurer par `Smalltalk memoryReport` et `bench/realtime/session.st` ; `tests/sunit/lispmemory.st` échoue si une opération se met à consommer. Les harnais en donnent 128 à 256 Mo. Voir [journal/memoire.md](docs/journal/memoire.md).

## CI et publication
`.github/workflows/ci.yml` (fmt, clippy, builds et tests Linux x86_64 / aarch64 / macOS, job `jit` bloquant, job `wasm`, bancs), `audit.yml` (cargo-deny), `release.yml` (étiquette `v*` → archives par cible + page web, `SHA256SUMS`) ; rien n'est poussé automatiquement. Commit ou push seulement à la demande ; message de commit en français, une ligne longue qui résume, puis l'attribution demandée par l'environnement. Détails : [journal/outillage.md](docs/journal/outillage.md).
