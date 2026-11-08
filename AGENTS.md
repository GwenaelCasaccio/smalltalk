# VM à pile en Rust — contexte projet

Crate `vm` (edition 2024), dépendance unique : `memmap2`. Langue de travail : français.

## Commandes
- `cargo test` : tout tester (unitaires, intégration, doctest)
- `cargo clippy --all-targets` : doit rester sans warning
- `cargo run` : démo (factorielle de 10)

## Organisation
| Fichier | Rôle |
|---|---|
| `src/memory.rs` | Mémoire linéaire de cellules `u64` (little-endian, accès par octets via `load`/`store`), mmap anonyme 1 Go par défaut (`DEFAULT_CELLS`), accès vérifiés, aucun `unsafe` |
| `src/instr.rs` | `enum Instr` (opérandes immédiats) |
| `src/vm.rs` | `Vm` : `step()` / `run()`, état `sp`, `fp`, `ip`, `output` |
| `src/vm/tests.rs` | Tests unitaires de la VM (code brut `Vec<Instr>`, mémoire de 64 cellules) |
| `src/asm.rs` | Assembleur programmatique (builder chaîné, labels résolus par `build()`) |
| `src/error.rs` | `VmError` |
| `tests/programs.rs` | Tests d'intégration via le builder |

## Modèle
- Cellule = `u64`. Adresses et sauts en `u64`, arithmétique et comparaisons en `i64` (cast bit à bit).
- Mémoire unifiée : la pile grandit depuis l'adresse 0, `sp` = prochaine cellule libre (en cellules). **Les adresses de `Load`/`Store` sont en octets** (cellule c = adresse 8*c). Le code est séparé (`Vec<Instr>`), `ip` = index d'instruction.
- Opérandes binaires : `a` empilé en premier, `b` au sommet, résultat `a op b`.
- Comparaisons et `Not` : résultat 0/1. Conditions de saut : 0 = faux, sinon vrai.
- `print` écrit en `i64` dans un buffer (`Vm::output()`), jamais sur stdout.

## Instructions
- Contrôle : `Nop`, `Halt`, `Jump`, `JmpIfTrue`, `JmpIfFalse` (cible < `code.len()` sinon `BadJump`), `Call{addr,nargs}`, `Ret(nret)`.
- Pile/mémoire : `Push(u64)`, `Pop`, `Dup`, `Alloc(n)` (zéro-initialise), `Free(n)`, `LoadLocal(k)`, `StoreLocal(k)`, `Load`, `Store` (mot 64 bits), `Load8/16/32` (zéro-extension), `Load8S/16S/32S` (extension du signe), `Store8/16/32` (poids faible), `Print` (entier → `Vm::output()`), `PutChar` (octet de poids faible ; `Vm::text()`), `Trap(code)` (→ `VmError::Trap`). `Vm::log()` donne toutes les sorties dans l'ordre (`Out::Int`/`Out::Char`). Accès non alignés autorisés.
- Arithmétique : `Add Sub Mul Div Mod Neg` (erreur `Overflow`, `DivByZero`) ; `AddOvf SubOvf MulOvf` empilent `résultat_wrapping` puis `flag` (0/1, au sommet).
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

## Lisp bas niveau (`src/lang/`)
Langage minimal à syntaxe Lisp compilé vers la VM ; cible d'un futur langage de haut niveau → **aucun check dynamique**, faible couplage avec la VM.
- Modules : `lexer`, `reader` (S-expr itératif), `ast`, `analyze` (portées, déclarations anticipées, arité statique, expansion des `struct`), `codegen` (via `Asm`), `mod.rs` (`compile`, `compile_with`, `CompileOptions{heap_cells, prelude}`, `Compiled::vm(stack_cells)`), `stdlib.lisp` (prélude : `malloc` (octets, arrondis à 8), `abs`, `min`, `max`, `memcpy` (octets), `strlen`, `strcmp`, `print-str` (octets en entiers), `put-str` (texte via `putchar`), `cons/car/cdr`, `list-length`).
- Seul type : mot i64 ; 0 = faux, non-nul = vrai. Chars = entiers (code point). Chaînes = octets UTF-8 terminés par 0 ; **toutes les adresses sont en octets**. Types d'accès mémoire : `u8 i8 u16 i16 u32 i32 u64 i64` (`u64` = `i64` = mot) ; les valeurs restent des mots de 64 bits (extension de zéro/signe au chargement, troncature au stockage).
- Chaque expression laisse 1 valeur ; `set!`, `while`, `print`, `store`, `aset!` valent 0.
- Formes : `define`, `set!`, `if`, `cond`, `while`, `begin`, `let`, `and`/`or` (court-circuit), `not`, `return`, `load`, `store`, `aref`, `aset!` (forme courte = mot, forme longue avec type en premier argument : `(load u8 p)`, `(store i16 p v)`, `(aref u8 a i)` = `a + i*taille`, `(aset! u32 a i v)`), `print`, `putchar`, `assert` (trap avec le n° de ligne si faux), `trap` (code littéral), `call` (appel indirect de fonction top-level), `sizeof`, `offset`, `heap-base`, `heap-end`, `struct` (champ `nom` = mot, `(nom u8)` = type primitif, `(nom autre-struct)` = imbriquée par valeur, struct déjà déclarée ; champs alignés naturellement, taille arrondie à l'alignement ; accesseurs `nom-champ`/`set-nom-champ!` inlinés en `Load*`/`Store*` ; pour une imbriquée `nom-champ` renvoie l'adresse du sous-bloc, pas de setter). `sizeof`/`offset` en octets ; `(sizeof u8)` marche aussi.
- Opérateurs variadiques : `+ * & | ^ -` ; binaires : `/ mod << >> >>> = != < <= > >=`.
- Mémoire : `[globaux][données des chaînes][tas]` ; `let` top-level = globaux cachés ; pas de réutilisation des slots locaux.
- Erreurs d'exécution (overflow, division par 0…) = `VmError`. Erreurs de compilation : `LangError` (`ligne:col: msg`).
- CLI : `cargo run --bin lisp -- [--heap N] [--stack N] fichier.lisp` (sortie : un `print` par ligne ; code 1 = usage/compilation, 2 = exécution). `cargo run` lance `vm` (`default-run`).
- Débogage : `src/disasm.rs` (`Display` d'`Instr`, `disasm`, `locate`) ; `Compiled::{symbols, disasm, locate, backtrace}` ; `Vm::{code, top(n), backtrace}` (lecture seule). CLI : `--disasm` (listing sans exécuter), `--trace` (stderr : ip symbolique, instruction, `sp`, haut de pile), `--no-prelude` ; toute erreur d'exécution affiche une pile d'appels `#0 fonction+décalage`.
- Tests : `tests/lang.rs` (API), `tests/golden.rs` : chaque `tests/lang/NAME.lisp` avec `NAME.out` (stdout exact) et/ou `NAME.err` (sous-chaîne de stderr, échec attendu). Attention : un programme golden ne doit jamais boucler indéfiniment.

## Idées futures (non faites)
Assembleur/désassembleur texte, `swap`/`over` (refusés pour l'instant), flottants (`f64`), I/O réelle.

## Smalltalk (runtime en Lisp)
Runtime d'une VM Smalltalk-80 écrite en Lisp : interpréteur de bytecodes, contextes dans le tas, GC copiant (Cheney), SmallIntegers tagués, primitives numérotées, compilateur Smalltalk **écrit en Lisp** (auto-hébergé), syntaxe de classes GNU. **Pas de retour non local** : `^` seulement au niveau méthode ou dans un bloc inliné (`ifTrue:`, `whileTrue:`, `and:`, `or:`, `to:do:`), sinon erreur de compilation ; exceptions (`on:do:`, `ensure:`) par déroulement géré par le runtime. La VM n'est pas modifiée.

### Organisation
- `st/NN-*.lisp` : sources du runtime, chargées par ordre alphabétique (`lisp st/*.lisp prog.lisp`). `10-object` (valeurs, tas, classes, symboles, lookup), `15-gc`, `20-bytecode` (opcodes, assembleur `asm-*`, désassembleur `disasm-method!`/`st-disasm`), `30-interp` (contextes, `run!`, `st-send*`, `st-backtrace`), `40-prims` (primitives).
- `tests/smalltalk.rs` : pour chaque `tests/st/*.lisp`, compile `st/*.lisp` + le test et l'exécute. `.out` = entiers imprimés ; `.txt` (optionnel) = texte `putchar` ; `.err` = l'exécution doit échouer et son texte contenir ce contenu.
- Les tests Lisp s'écrivent avec `check-eq` (affiche actuel/attendu puis `trap 1`).

### Conventions du runtime
- Valeur = entier tagué (bit 0 = 1, `st-int`/`int-val`) ou adresse alignée sur 8. Objet = `[classe][méta][champs]`, méta = `taille<<8 | format` (0 pointeurs, 1 octets, 2 mots bruts), bit 4 = copié (GC).
- Le Lisp n'a pas de `+`/`*` modulaires : tout dépassement est une erreur VM (d'où les hachages masqués sur 32 bits, `*` des SmallIntegers limité à 32 bits). `trap` exige un littéral. Un nom de struct (`vec`, `htab`…) réserve ses accesseurs.
- **GC** : seulement aux points sûrs (`gc-check!` avant send/super-send/push-block, `gc-ensure!` dans les primitives d'allocation). Ne jamais garder un objet dans une variable Lisp à travers un point sûr : le relire depuis la pile ou passer par `root-add!`/`root-get`. Tout nouveau global d'objet doit être ajouté à `gc-forward-roots!`. `heap-verify` vérifie la cohérence du tas (0 = OK).
- Les noms de classes sont des symboles créés avant `Symbol` : `fix-symbol-classes!` les corrige à l'amorçage.
- CompiledMethod `[nargs][ntemps][pile][littéraux][octets][sélecteur][classe][primitive]` ; les blocs sont des CompiledMethod séparés (littéral de `PUSH_BLOCK`). Context `[sender][pc][sp][méthode][receveur][outer][temps][pile]`. Primitive qui échoue = code de repli de la méthode.
- Débogage : `st-disasm`, `st-backtrace` (affichée par `dnu!`/`st-fail!`), `trap 9` = erreur fatale du runtime, `trap 2` = tas plein, `trap 3` = doesNotUnderstand.

### Étapes
Faites : 1 outillage Lisp, 2 modèle objet, 3 bytecodes, 4 interpréteur, 5 primitives, 6 GC. 7 parser Smalltalk, 8 génération de bytecodes, 9 syntaxe de classes GNU, 10 noyau/bootstrap, 11 processus/scheduler, 12 exceptions. Le plan Smalltalk est terminé.

- `st/60-lexer.lisp` : lexer Smalltalk (étape 7a) ; état global `tok-kind/tok-text/tok-val/tok-line`, `lx-init!`, `next-token!`. Les identifiants/symboles sont internés (`intern`, comparaison par adresse).
- `st/62-parser.lisp` : parser Smalltalk (étape 7b) → AST de `node` (kind a b c d e f line, constantes `n-*`) ; `parse-program src` renvoie un vecteur d'éléments de premier niveau (`n-doit`, `n-eval`, `n-class`) ou 0 (`pe-msg`/`pe-line`) ; `parse-dump` sérialise l'AST (tests). Syntaxe de classes GNU (`Object subclass: Foo [ | iv | m [ ] Foo class >> m [ ] Var := expr. ]`, `Foo extend [ ]`, `Foo class extend [ ]`, `Eval [ ]`, pragma `<primitive: N>`).
- `st/70-codegen.lisp` : générateur de bytecodes (étape 8). `frame` = vrai contexte (méthode/bloc), blocs inlinés (`ifTrue:` & co, `and:`/`or:`, `whileTrue:`/`whileFalse:` (+ unaires), `repeat`, `to:do:`, `to:by:do:` avec pas littéral) = cases du frame englobant (`cg-binds` = pile de liaisons) ; `^` interdit dans un vrai bloc ; `compile-method! class node`, `compile-doit! temps stmts`, `st-run-method m rcv` ; erreurs dans `cg-failed/cg-msg`. `{a. b}` utilise `basicNew:`/`basicAt:put:`. Les classes ont 2 slots de plus (`cls-ivars` = noms d'ivars héritées comprises, `cls-cvars` = Associations) ; variables globales : `global-find/global-define!/global-ref` (Array `st-globals` + `glob-index`, racine du GC) ; `st-char` (table `st-chartab`) pour les Character.
- `st/80-loader.lisp` : chargeur (étape 9) `st-load! src` (1 = OK ; erreurs imprimées `error line N: msg`) : instructions, `Eval [ ]`, classes GNU (`subclass:`, `extend`, `class extend`, ivars, méthodes de classe, variables de classe), valeur de la dernière instruction dans `st-result` (racine GC). Retrouver les classes par nom (`find-class`) après toute exécution. Tests `.st` : `tests/stl/*.st` (+ `.txt` texte exact, ou `.err`) chargés après le noyau `st/kernel/*.st` par `smalltalk_programs` (`tests/smalltalk.rs`).
- `st/45-prims2.lisp` : primitives du noyau 30 hash, 31 primEquals:, 34 asSymbol, 35 asString, 52 primPutString:, 60 Character value:, 71 superclass, 72 name, 73 soleInstance, 74 subclass:, 75 canUnderstand:, 77 instanceVariableNames:, 80-82 Smalltalk at:put:/at:/includesKey:, 90 primError: (imprime `Error: msg`, backtrace, trap 9), 91 primDnu: (trap 3), 92 backtrace, 95 shallowCopy, 96 primReplaceFrom:to:with:startingAt:. `send!` envoie `doesNotUnderstand:` (avec une instance de `Message`) si la classe le comprend.
- `st/kernel/*.st` (étape 10) : noyau en Smalltalk chargé avant chaque test `.st` : `10-object` (Object, Class, Metaclass, Boolean, nil, Association, BlockClosure), `30-number` (Magnitude, Number, Integer, SmallInteger avec erreurs de débordement, Character, Interval), `40-collection` (Array, OrderedCollection, Dictionary, Set), `50-string` (String, Symbol), `60-stream` (WriteStream, ReadStream, `Transcript`, `Smalltalk`). Pas de `^` dans un vrai bloc : utiliser un drapeau ou une boucle inlinée (`to:do:`, `whileTrue:`). Pas de grands entiers (100 factorial = erreur de débordement). La hiérarchie Magnitude/Number/Integer/Collection… est créée par `om-init!`.
- `st/46-sched.lisp` + `st/kernel/70-process.st` (étape 11) : `Process` `[ctx][priority][state][name][seq][sem][main]` (états 1 prêt, 2 actif, 3 attend un sémaphore, 4 suspendu, 5 terminé), `Semaphore` (`signals`), `Processor`. Racines GC : `st-procs` (tableau des processus vivants) et `ip-proc` (0 = processus principal pas encore créé, créé au premier usage). Priorité la plus haute d'abord, FIFO à priorité égale, préemption immédiate quand un processus plus prioritaire devient prêt, **pas de tranches de temps** (`Processor yield` coopératif), pas de `Delay`. Fin du processus principal = fin de l'exécution ; tous bloqués = erreur `deadlock`. Prims 110-119 ; `Smalltalk gc` (prim 93) force une collecte. Piège : `to:do:` inliné partage sa variable de boucle avec les blocs capturés ; utiliser `do:` pour capturer une valeur par processus.
- `st/kernel/80-exception.st` (étape 12) : `Exception`/`Error`/`Warning`/`ZeroDivide`/`MessageNotUnderstood`/`IndexOutOfRange`/`ExceptionSet`, `on:do:`, `ensure:`, `ifCurtailed:`, `signal`, `return:`, `retry`, `resume:`, `pass`, `outer`. Sans retour non local : `onDo:handler:` (prim 120), `ensure:` (123), `ifCurtailed:` (124) sont des cadres repérables ; `signal` remonte la chaîne `sender` des contextes (prim 125 `primContext`), lance le handler au-dessus de la pile (cadre marqué actif via son 3e temporaire), puis `unwindTo:value:` exécute les blocs ensure: et fait retourner le cadre cible (prim 122). `retry` = déroulement avec `RetryToken` (boucle dans `on:do:`). Exception non traitée : `defaultAction` → `primError:` (affiche `Error: …`, trap 9). `terminate` d'un processus n'exécute pas ses `ensure:`.
- CLI Smalltalk : `cargo run --bin st -- [--heap N] fichier.st...` charge `st/kernel/*.st` puis les fichiers (`Eval [ ... ]`, classes GNU) ; le texte (`printNl`, `Transcript`) va sur stdout ; code 1 = usage/lecture/compilation, 2 = erreur d'exécution (message + backtrace sur stdout). Les fichiers du runtime sont lus depuis `CARGO_MANIFEST_DIR`.
- Shell interactif : `cargo run --bin st -- -i [--no-kitty] [fichiers.st]` (la CLI charge les fichiers puis lance `(st-repl!)` de `st/85-repl.lisp`). Pile technique :
  - VM : instructions `ReadKey` (`-> événement`, `u64::MAX` = fin), `Flush`, `TermSize` (`-> cols*65536+lignes`) ; formes Lisp `(readkey)`, `(flush)`, `(termsize)` ; `Vm::{set_io, feed_keys, set_term_size}` (sans `Io`, `PutChar` écrit dans le log et `ReadKey` lit les touches injectées).
  - `src/term.rs` : événement = code (24 bits) + modificateurs (`SHIFT=1, ALT=2, CTRL=4, SUPER=8` << 24), touches spéciales ≥ 0x110000 ; `KeyDecoder` (CSI/SS3/`~`/kitty `CSI u`, Alt = préfixe ESC, UTF-8, collage entre balises) ; `StdIo` (mode brut via libc, restauré au `Drop`). ⌘ n'est visible qu'avec le protocole kitty (kitty, WezTerm, Ghostty, iTerm2 ; pas Terminal.app) ; Alt/Option exige « Option as Meta ».
  - Runtime : prims 130 `readEvent`, 131 `flush`, 132 `sizeCode`, 133 `Smalltalk globalNames` ; en `repl-mode`, `primError:`/DNU affichent en rouge puis posent `st-abort` (arrête `run!`) au lieu de `trap` ; les variables non déclarées sont des globales persistantes ; `_` = dernier résultat.
  - Noyau : `st/kernel/90-terminal.st` (`Terminal`, `Key`, `Utf8`, `Ansi`, `Highlighter`, `TextCollector>>red:` etc.), `95-shell.st` (`LineEditor` : curseur, mots, kill/yank, historique, Ctrl-R, Tab, collage ; `Shell` : multi-ligne si `[ ( {`, chaîne ou commentaire ouvert, commandes `:help :quit :clear :history :keys :load fichier.st` ; `:load` renvoie le texte du fichier au REPL via `Shell Pending`, sans afficher de résultat). Confort : historique persistant `$HOME/.st_history` (une entrée par ligne, `\\` et `\n` échappés, 1000 dernières entrées chargées, écrit via `Fs sys: 13`), fichier de démarrage `$HOME/.strc` évalué silencieusement au premier `readInput` (`Shell startup`), alias `alias name: 'll' is: [ls all]` / `alias remove:` / `alias` (`st/kernel/87-alias.st`, globale `Alias` par nom via `Smalltalk at:put:`). Ctrl-C pendant une évaluation : instruction VM `Interrupted` (Lisp `(interrupted)`, sondage tous les 512 appels, consomme un Ctrl-C en file sans toucher aux autres touches ; `Io::interrupted`), testée par `run!` (`check-interrupt!` aux envois et sauts, seulement quand `st-intr-on` est mis par `st-repl!` autour de l'évaluation) → `^C Interrupted` et retour au prompt. Le terminal reste en mode raw : pas de vrai SIGINT, et un `exec` bloquant n'est pas interruptible. La ligne est un `String` d'octets, le curseur compte des octets (UTF-8 géré par `Utf8`).
  - Tests : `tests/shell.rs` injecte des événements et analyse le texte sans ANSI (les couleurs sont testées sur le texte brut).
- Système de fichiers : instruction `Sys` (pile `p1 l1 p2 l2 op` → statut `-errno`), trait `Fs` dans `src/fs.rs` (`RealFs` pour la CLI, `MemFs` pour les tests ; sans fs : `-ENOSYS`). Forme Lisp `(sys op p1 l1 p2 l2)`, prims 134-136 (`Fs class>>primSys:a:b:`, `primFetch`, `Object>>primFail:`). Les tests Smalltalk/shell utilisent `MemFs` (jamais le vrai cwd).
  - Noyau : `st/kernel/85-files.st` (`Fs`, `FileError`, `FileEntry`, commandes globales minuscules `ls pwd cd cat mkdir rm cp mv touch find env sh run`, toutes en mots-clés : `cd to: p`, `cp from: a to: b`, `rm tree: p`, `sh run: cmd`…) et `96-display.st` (`shellString`, tableau de fichiers). Une commande seule s'évalue en son résultat ; les messages inconnus lui sont transmis (`ls select: [...]`). Chaque commande a `help` (`ls help`, via `helpText`) ; seule, elle affiche son aide si elle n'a pas de résultat par défaut. Variables d'environnement : `env` (`at: at:put: remove: expand: all`, ops `SETENV/UNSETENV/ENVLIST` ; `RealFs` garde une surcouche transmise aux processus, sans `set_var`). Programmes : op `EXEC` (argv terminés par `\\0`, sans shell, PATH, stdin, stderr fusionné) via `run command: p args: #(...)` ou `run line: 'p a "b c"'` (découpe `run split:`), `run which:`, résultat `ProcessResult` (`output status succeeded check`, `RunError`), étape de pipe `Pipe exec: 'cmd'`, redirections `Pipe writeTo: path` / `appendTo: path` (texte, ou un élément par ligne). `sh run:` garde le vrai shell. `MemFs` simule `echo cat printenv true false`. Fichiers (étape 1 des évolutions) : ops `STAT_MODE CHMOD TOUCH SYMLINK READLINK STAT_OWNER DISK` (23-29) ; `st/kernel/86-files2.st` : `Glob` (`* ? [abc] [a-z] [!abc]`, seulement dans le dernier élément du chemin, les noms cachés exigent un motif commençant par `.`), variantes `matching:` de `ls rm cp mv`, commandes `stat chmod` (nombre, octal `'755'` ou symbolique `'u+x,go-w'`) `ln du df` ; `FileEntry` porte mode, propriétaire, lien (`l` dans le tableau de `ls`). `MemFs` gère liens, droits et propriétaire fixe `user staff`. Prompt `st:cwd> ` quand un fs est branché.
  - Pipes : `st/kernel/97-pipe.st`. `x | étape` (`Object>>|`, `|` est aussi un sélecteur binaire valide pour le parseur) passe `x` entier à l'étape : symbole = message unaire, bloc à 1 argument, ou `Pipe` (`grep: where: each: sortBy: first: last: count lines text` ; sur un `String` ces étapes travaillent sur les lignes et rendent du texte). `Boolean>>|` reste la disjonction si l'argument est un booléen.
- Tests : `[profile.test] opt-level = 3` dans Cargo.toml (la suite Smalltalk passe de ~65 s à ~5 s) ; les tests tournent donc sans les vérifications de débordement du mode debug.
