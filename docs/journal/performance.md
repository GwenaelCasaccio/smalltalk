# Performance : profileur, bancs, optimiseur, interpréteur Smalltalk

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

## Performance
- Profileur : `src/profile.rs` (`run_profiled(vm, symboles, Some("profile-start!"))` → `Profile` : total, instructions propres et appels reçus par fonction, instructions par mnémonique ; exécution pas à pas). CLI : `lisp --profile` (comptage à partir du premier appel de `profile-start!` si le programme la définit) et `st --profile` (le pilote appelle `profile-start!` après le chargement du noyau) ; rapport sur stderr.
- Taille des fonctions chaudes du runtime (gestionnaires de bytecodes, envoi, activation, retour), en instructions de la VM : `./bench/handlers.sh [fonction…]` (désassemblage de st/*.lisp).
- Bancs d'essai : `bench/*.st` (commentaire de tête `unités: N`), `./bench/run.sh [nom...]` → instructions de la VM par unité (déterministe, ≈ 100 millions d'instructions par seconde ; `compile` varie de ≈ 0,03 %) ; `./bench/check.sh` compare à `bench/baseline.txt` (CI).
- Optimiseur Lisp (`src/lang/opt.rs`, toujours actif, entre `analyze` et `codegen`) : globales constantes (une seule affectation, par un `define` du niveau principal qui se plie en entier, et aucun code exécuté avant ne peut la lire, même par les fonctions atteintes ou dont l'adresse est prise), pliage des constantes (seulement si le calcul réussit : dépassement et division par zéro restent des erreurs d'exécution ; éléments neutres ; `(x + a) + b` si a et b de même signe), inlining des petites fonctions (sans `return`, ≤ 6 paramètres, ≤ 40 nœuds ; appelés traités avant les appelants ; arguments évalués dans l'ordre dans des locaux de l'appelant, sauf littéraux et variables qui ne peuvent pas changer avant leur lecture). Une fonction inlinée n'apparaît plus dans les piles d'appels (le code compte pour l'appelant) ; un `return` empêche l'inlining.
- Mesures (instructions par unité) :

| banc | départ | 1 (Lisp) | 2 (interpréteur) |
|---|---|---|---|
| loop | 4 590 | 3 012 | 1 280 |
| fib | 8 723 | 5 632 | 3 022 |
| accessors | 11 558 | 7 496 | 3 646 |
| collection | 23 277 | 15 556 | 8 564 |
| blocks | 9 765 | 6 344 | 3 591 |
| strings | 152 270 | 102 770 | 53 408 |
| compile | 3 095 656 | 2 137 112 | 1 083 080 |

  Chargement du noyau : 228 → 137 millions d'instructions (≈ 1,4 → 0,9 s) ; mesuré en comptant tout (profileur sans repère) : 181 → 92 millions (≈ 1,2 → 0,7 s) avec les instructions de mémoire par blocs.
- Instructions de mémoire par blocs (étape 3) : `memcpy`, `strlen`, `strcmp`, `hash-of` (chaînes), `sb-puts!`/`sb-putn!`, `hash-init!` de la stdlib ; dans le runtime `copy-words` (GC), `fill-words!` (allocation), `st-string`, `st-str=`, `oop-cstr`, `bytes-hash` (prim 30 : djb2 32 bits masqué sur 30 bits, mêmes valeurs), `bytes-equal?`, `copy-elements!`, prims 157 et 178, `source-slice` (une ligne par `mem-find`/`mem-copy!`), lexer (table `lx-class` des octets : 1 alnum, 2 binaire, 4 blanc ; `lx-span`, `lx-take!`, `lx-jump!` = avancer en comptant les lignes ; commentaires et chaînes par `mem-find` ; `lx-end` = longueur du texte). Table de chaînes : case d'origine = `hv & masque` (plus de `>>> 3`, qui jetait les bits du dernier octet). Une instruction par blocs compte pour une seule instruction de la VM (tranches de temps, horloge virtuelle) quelle que soit sa longueur. Bancs (instructions par unité, avant → après) : accessors 3 646 → 3 479, blocks 3 592 → 3 395, collection 8 855 → 8 378, compile 1 296 790 → 1 156 406, dictionary 71 141 → 65 683, fib 3 022 → 2 832, identity 38 303 → 36 123, strings 53 610 → 50 609, loop inchangé (1 280).
- Codegen Lisp : `and`/`or`/`not` et littéraux en position de condition (`if`, `while`) deviennent des sauts (`jump_if_false`/`jump_if_true`), sans calculer leur valeur.
- Interpréteur Smalltalk (étape 2 du plan d'optimisation) :
  - registres `ip-code` (adresse du premier octet du code de la méthode active) et `ip-lits` (littéraux), recalculés par `ctx-cache!` : `ctx-load!` l'appelle, et **tout code qui affecte `ip-ctx` autrement doit l'appeler** ; `gc!` l'appelle après le balayage. `fetch!` = `load u8`, `fetch16!` = `load u16`, `cur-lit`.
  - aiguillage par table : un gestionnaire `op-h-*` par opcode dans `op-table` (256 entrées, `op-h-bad` par défaut, `op-table-init!`), appelé par `call` ; `run!` ne teste que `run-done` (sauvé/restauré pour un `run!` imbriqué) ; arrêter `run!` : `(st-abort! 1|2)` (jamais `set! st-abort` directement, sauf remise à 0).
  - opcode `SEND_ARITH` (26, opérandes : littéral du sélecteur, n° de l'opération dans `arith-ops` : `+ - < > <= >= = ~= * ==`) émis par `emit-send!` du générateur pour ces envois binaires (pas `super`), boucles `to:do:` comprises : chemin rapide si les deux opérandes sont des SmallIntegers (mêmes conditions que les primitives 1-11 : `fits-int?`, `int-mul` pour `*`) ou pour `==` (identité), sinon envoi normal. Redéfinir `SmallInteger>>+` & co n'a pas d'effet sur le chemin rapide.
  - méthodes rapides (`quick-kind` à la compilation, méthodes sans primitive) : corps vide ou `^self` (champ primitive -1), `^ivar` (-2 - i), `ivar := argument` seul (-1000 - i) : exécutées par `quick!` sans contexte (absentes des piles d'appels et du débogueur).
  - primitives : chaque groupe `run-prim!`…`run-prim6!` rend `prim-unknown` pour un numéro qui n'est pas le sien ; `run-prim-dispatch!` essaie les groupes dans l'ordre à la première exécution d'un numéro puis retient le groupe (`prim-group`, numéros < 512). Un nouveau groupe s'ajoute à `prim-groups`.
  - cache de méthodes : entrées de 32 octets avec génération ; `mc-flush!` = incrémenter `mc-epoch` (O(1)).
  - allocation : `fill-words!` (déroulé par 4).
- Tas Smalltalk par défaut de la CLI `st` : **64 Mo** par demi-espace (`--heap` ; 16 Mo dans les harnais) : mémoire prise à l'usage, la collecte ne copie que le vivant, l'image saute la place libre ; avec 16 Mo, un `find` du dépôt (40 000 entrées gardées, ≈ 300 octets chacune) remplissait le tas. Le noyau vivant occupe ≈ 1,4 Mo ; avec 4 Mo, les GC (copie du noyau entier) prenaient ≈ 20 % du temps d'un calcul. **Collecte sans emballement** (`gc!`, hôte) : si le vivant entame déjà la réserve, la collecte suivante attend que la moitié de la place restante soit prise (avant : une collecte complète à chaque point sûr, programme figé sans jamais échouer) ; au bout, l'allocation échoue (tas plein).

- Bibliothèque standard : `htab` garde le hachage de chaque clé chaîne (`hashes`, comparaison des chaînes seulement si les hachages sont égaux), `intern` ne calcule l'emplacement qu'une fois.
- Test : `tests/stl/90-fastpaths.st`.
