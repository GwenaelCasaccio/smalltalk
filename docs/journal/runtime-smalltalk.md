# Runtime en Smalltalk typé (épique #299)

Écrire le runtime en « Smalltalk système » typé, compilé directement en instructions de la VM, à la place du Lisp bas niveau. Le plan et les étapes sont dans l'épique #299 (#300 à #311).

## Étape 0 (#300) : inventaire, mesures et critères (2026-12-19)

Mesuré sur `master` (78c73a8), avec les scripts d'inventaire lancés sur `st/*.lisp` (commentaires et chaînes retirés).

### Taille

39 fichiers, 17 267 lignes, 1 172 fonctions, 774 globales.

| Fichier | Lignes | Fonctions | Globales |
|---|---:|---:|---:|
| `15-gc` | 1 962 | 164 | 133 |
| `47-reflect` | 1 532 | 62 | 7 |
| `31-stjit` | 1 272 | 89 | 65 |
| `30-interp` | 878 | 89 | 30 |
| `62-parser` | 762 | 19 | 50 |
| `46-sched` | 725 | 45 | 28 |
| `70-codegen` | 722 | 68 | 35 |
| `58-vmworld` | 717 | 39 | 26 |
| `10-object` | 668 | 64 | 77 |
| `48-screen` | 602 | 6 | 9 |
| `32-optimized` | 587 | 46 | 21 |
| `56-lispmirror` | 542 | 39 | 7 |
| `22-verify` | 483 | 42 | 12 |
| `51-largeint` | 425 | 34 | 15 |
| `88-image` | 404 | 24 | 10 |
| les 24 autres | 3 986 | 342 | 299 |

### Formes du Lisp employées

Ce que le dialecte doit savoir exprimer (#301), par nombre d'occurrences :
- **Contrôle** :
  - `if` 1 892, `let` 1 447, `while` 525, `begin` 480, `cond` 230 ;
  - `case` 13 (tables de sauts : aiguillage des bytecodes, primitives) ;
  - `return` 19 (surtout pour empêcher l'inlining).
- **Affectations** : `set!` 2 279, la plupart sur des globales de l'interpréteur (`ip-ctx`, `ip-sp`…).
- **Mémoire** :
  - `load` / `store` : 290 / 146, dont `u8` 72 / 24, `u16` 12 / 6, `u32` 4 / 3, le reste sur des mots ;
  - `aref` / `aset!` (élément `i` d'un tableau, adresse calculée selon la largeur) : 168 / 149, dont `u8` 65 / 48, le reste sur des mots ;
  - aucun accès signé étroit, aucun `u64`/`i64` explicite.
- **Arithmétique et bits** : `/` 83, `mod` 12 (division tronquée de la VM), `&` 168, `|` 54, `^` 19, `<<` 50, `>>` 94 (arithmétique), `>>>` 11 (logique), `!=` 367.
- **Intrinsèques de la VM** :
  - blocs de mémoire : `mem-copy!` 20, `mem-fill!` 17, `mem-find` 11, `str-len` 8, `mem-cmp` 5, `mem-hash` 1 ;
  - interruptions et temps : `set-handler` 5, `raise` 6, `sti`/`cli` 2, `set-quantum` 2, `set-irq-key` 1, `clock` 3, `idle` 1, `idle-quiet` 2, `input-ready` 2 ;
  - terminal : `print` 23, `putchar` 3, `readkey` 1, `flush` 1, `termsize` 1 ;
  - flottants : `f+ f- f* f/ fneg f< f<= f=` 18, `int->float` 4, `float->int` 2, `fmath` 3, `fbin` 1, `float->text` 1, `text->float` 4 ;
  - atomiques : `atomic-cas!`, `atomic-swap!`, `atomic-add!`, 1 chacun (multicœur) ;
  - disposition : `sizeof` 4, `heap-base` 1, `heap-end` 6, `frame-pointer` 1.

  Jamais employés par le runtime : `-?`, `assert`, `offset`, `irq-wanted`, `atomic-cas`, `atomic-and!`/`or!`/`xor!`, `globals-end`, `spare-base`, `spare-end`.
- **Appels indirects** (`call`) : 86. Il y en a 67 dans `roots-map!` et les fonctions qui la parcourent (une fonction en argument), 15 dans les tables de fonctions (`op-table`, `prim-groups`), et quelques-uns dans le JIT (`ip-jit`).
- **Structures** (`struct`) : 4, toutes dans le compilateur du runtime (`asm`, `node`, `frame`, `bind`), qui sera remplacé par `84-st*` (étape 7) et non traduit. Le cœur n'en a aucune : il ne lit les objets que par décalages (`oop-at`, en-têtes).
- **Macros** : 3, toutes dans `30-interp` (`run-slow`, `ctx-alloc-into!`, `ctx-cache-young!`), pour la boucle `run-fast!` (locales partagées, pas d'appel).
- **Autres formes** :
  - `declare` : 11, sur les points sûrs de `15-gc`, lus par le lint ;
  - `+?` et `*?` (dépassement avec repli) : 6 ;
  - `trap` : 10.
- **Opérations `Sys`** : 25 distinctes, dans 6 fichiers seulement (`58-vmworld` 17 appels, `31-stjit` 7, `90-boot` 5, `46-sched` 5, `15-gc` 3, `57-profile` 1).
- **Chaînes** : environ 1 290, surtout des noms (primitives, sélecteurs de l'amorce) et des messages d'erreur.
- **Racines** : 65 globales d'objet dans `roots-map!` (`15-gc`).

### Dépendances entre fichiers

Une flèche indique qu'un fichier appelle une fonction ou lit une globale d'un autre. Tout dépend de `10-object` (34 fichiers), de `15-gc` (28), de `40-prims` (27) et de `30-interp` (25).

Les fichiers qui dépendent de peu de choses :
- `47-unicode` → `10-object` ;
- `60-lexer` → `47-unicode` ;
- `62-parser` → `60-lexer` ;
- `48-screen` → `10-object`, `40-prims`, `45-prims2`, `47-unicode` ;
- `50-float` → `10-object`, `15-gc`, `22-verify`, `40-prims`, `45-prims2`, `51-largeint` ;
- `51-largeint` → `10-object`, `15-gc`, `22-verify`, `40-prims`, `60-lexer` ;
- `47-dbcodec` → `10-object`, `24-vatsym`, `45-prims2`, `50-float`, `51-largeint`, `60-lexer` ;
- `21-primtable`, `17-invariants` : aucune dépendance (données et un invariant).

`10-object` et `15-gc` dépendent l'un de l'autre (allocation et collecte), et chacun de `30-interp` (contexte actif, piles). Le cœur est donc un seul bloc ; il ne se découpe qu'avec la coexistence de l'étape 4 (appels dans les deux sens).

Avec le Rust, le runtime ne passe que par les opérations `Sys` (25) et par le service de compilation (`LISP_COMPILE`, utilisé par le JIT des méthodes, les sondes, les mises à jour et le débogueur).

### Classement des modules

| Classe | Modules | Sort |
|---|---|---|
| Feuilles | `47-unicode`, `50-float`, `51-largeint`, `47-dbcodec`, `48-screen`, `21-primtable`, `17-invariants`, `59-fuzz`, `57-opstats` | traduites à l'étape 5 |
| Compilateur et chargeur | `60-lexer`, `62-parser`, `70-codegen`, `80-loader`, `85-repl` | remplacés par `84-st*` (étape 7), non traduits |
| Liés au Lisp lui-même | `16-probes`, `56-lispmirror` (sondes, miroirs des unités Lisp) | refaits sur le Smalltalk système (étape 9), retirés à l'étape 10 |
| Cœur | `10-object`, `20-bytecode`, `22-verify`, `23-structure`, `24-vatsym`, `25-capability`, `26-ports`, `30-interp`, `32-optimized`, `33-proxy`, `40-prims`, `45-prims2`, `46-sched`, `47-reflect`, `49-irq`, `55-world`, `57-profile`, `58-vmworld`, `59-step`, `88-image`, `90-boot` | étape 8 |
| JIT des méthodes | `31-stjit` (produit du texte Lisp) | étape 8 ; il devra produire du Smalltalk système ou des instructions de la VM |
| GC | `15-gc` | en dernier (étape 8) |

**Ordre de migration proposé** :
1. `47-unicode`, puis `51-largeint` et `50-float` ;
2. `47-dbcodec` et `48-screen` ;
3. `21-primtable` (les données), `57-opstats` et `59-fuzz` ;
4. les primitives (`40-prims`, `45-prims2`), groupe par groupe ;
5. le reste du cœur, du bord vers le centre : `55-world`, `58-vmworld`, `26-ports`, `25-capability`, `24-vatsym`, `23-structure`, `22-verify`, `33-proxy`, `47-reflect`, `46-sched`, `49-irq`, `57-profile`, `59-step`, `32-optimized` ;
6. puis `30-interp`, `20-bytecode`, `10-object`, `31-stjit` ;
7. `15-gc` en dernier.

### Mesures

Sur la machine de développement, binaire de version :
- **Compilateur Rust** (service de la VM, l'amorce) : le runtime entier compilé en 0,17 s, avec le compilateur Lisp et le prélude (`lisp --lisp-compiler --disasm st/*.lisp`). C'est 834 Ko de source, environ 5 Mo/s.
- **Compilateur Lisp en Lisp** (`src/lang/lc`) : environ 5 fois plus lent que le Rust par unité (journal du Lisp : 43 contre 9 ms pour une petite unité).
- **Compilateur Smalltalk** sur 1 000 méthodes d'une ligne (`compile:`, installation et historique compris) :
  - compilateur du runtime (Lisp) : 0,65 à 0,73 s ;
  - compilateur `84-st*` : 2,9 à 3,1 s, soit environ 4,4 fois plus lent par méthode. L'écart de 100 fois cité dans `st --help` porte sur des fichiers entiers (chargement compris).

  Le débit de `84-st*` est d'environ 33 Ko de source par seconde. À ce débit, un compilateur du Smalltalk système écrit de la même façon mettrait environ 25 s pour un volume égal au runtime : 150 fois le Rust.
- **Démarrage** de `st` sur son image : 0,20 s. Sans image (premier lancement, image écrite) : 3,95 s.
- **Image** : 35 à 42 Mo.
- **Abandon de l'étape 9 du plan du Lisp vivant** (compilateur Lisp écrit en Smalltalk) : ce n'était pas une limite technique. L'étape a été laissée à la demande de l'utilisateur, le compilateur Lisp en Lisp (étape 8) suffisant. La leçon à garder est la vitesse : le compilateur doit être mesuré dès sa première version.

### Critères de l'épique

- **Comportement** : les mêmes sorties sur toutes les suites et toutes les variantes de la CI. Le Lisp reste l'oracle tant qu'une fonction existe dans les deux langages : les tests de coexistence comparent les résultats sur les mêmes entrées.
- **Instructions de la VM** :
  - `bench/check.sh` dans son seuil (3 %) à chaque PR ;
  - un module traduit ne coûte pas plus de 1 % sur les bancs qui l'exercent, sauf écart expliqué dans le journal.
  - Le code produit doit valoir celui du Lisp : mêmes conventions d'appel, inlining des petites fonctions, constantes pliées.
- **Temps réel** : pas plus de 5 % sur `bench/cycles.sh` et `bench/realtime/` pour les modules touchés.
- **Compilation** :
  - le runtime entier compilé par le compilateur du Smalltalk système en moins de 5 s, soit 5 fois mieux que le débit actuel de `84-st*` : son analyse et sa génération doivent être pensées pour la vitesse, ce que l'étape 3 mesure dès sa première version ;
  - une redéfinition à chaud (une fonction et ses dépendants) en moins de 50 ms, comme le compilateur Lisp en Lisp aujourd'hui ;
  - le démarrage sur l'image inchangé, car l'image garde le code compilé.
- **Bootstrap** (étape 6) : le même code, octet pour octet, à chaque étage.
- **Sûreté** : les points sûrs, les racines et la barrière d'écriture sont vérifiés par le système de types (étape 2) au moins aussi bien que par le lint d'aujourd'hui (`tests/lint.rs`) : aucun faux négatif sur le corpus du lint.

## Étape 1 (#301) : le dialecte et son analyse (2026-12-19)

Spécification dans `docs/smalltalk-systeme.md`. Chaque trait du Lisp relevé à l'étape 0 y a son équivalent :
- les formes de contrôle (`ifTrue:` et voisins pour `if`/`cond`, `whileTrue:`, `to:do:`, `caseOf:` pour `case`) ;
- les accès mémoire de toutes les largeurs, et les intrinsèques de la VM (blocs de mémoire, atomiques, interruptions, terminal, flottants) ;
- les appels indirects (`value:` sur un local qui tient une fonction, `#nom` pour l'adresse d'une fonction) ;
- les structures, les macros (`<expand>`), les déclarations des points sûrs (pragmas) ;
- les dépassements avec repli (`ifOverflow:`), les opérations `Sys`.

L'analyse est dans `st/kernel/99-xsystem.st` (catégorie Compilateur-Système, chargée après les conteneurs). Elle se fait en trois passages : `StParser`, résolution des noms en tableaux étiquetés, puis la grammaire d'arbres totale `SysDialect`, comme le proposait l'issue.

La grammaire se limite à la forme. Ce qui dépend du contexte est réglé à la conversion, où l'on connaît les portées :
- noms inconnus, littéraux exigés par `Sys trap:` et `Lisp call:` : marqués `#bad` avec leur raison ;
- constantes : remplacées par leur valeur.

Ce que la grammaire ne lit pas est refusé par l'analyseur, avec une raison propre à sa sorte : envoi dynamique, bloc non inliné, fonction inconnue, `//`, `nil`… L'erreur donne la ligne et la colonne de la première construction refusée.

Dans un envoi, le sélecteur est placé avant le receveur : un motif de contrôle échoue sur le sélecteur avant de descendre dans le receveur. Un module en receveur, qui n'est pas une valeur, n'est donc refusé que là où il est vraiment employé comme valeur.

Exemples traduits à la main, analysés par les tests (`tests/sunit/sysdialect.st`, 112 tests) :
- `u8-decode-raw`, `u8-size`, `u8-store!` (feuille Unicode) ;
- `oop-at-put!`, `wb-at!`, `remember-at!`, `gc-shade!` (barrière d'écriture du GC) ;
- `mc-probe`, `outer-ctx`, `fwd-fix-stack!` (interpréteur).

Les tests couvrent aussi 47 constructions permises, 37 constructions refusées avec leur raison et leur ligne, 17 formes de module refusées, les structures, `<expand>`, les positions et les erreurs de syntaxe. Aucun problème de type (`st typecheck --package Compilateur-Système`).

## Étape 2 (#302) : types machine, vérification stricte et effets (2026-12-19)

Guide : section « Types machine et effets » de `docs/smalltalk-systeme.md`.

**Faits du Lisp.** Le vérificateur ne redéclare rien du Lisp : il reprend l'analyse du lint.
- `safepoints::check` remplit en option une structure `GcFacts` : fonctions qui collectent, qui rendent un objet, qui acceptent une valeur périmée, paramètres objets, globales racines et transitoires (`lint::gc_facts_named`).
- Le test `the_gc_facts_of_the_runtime_are_up_to_date` (`tests/lint.rs`) les écrit en Smalltalk dans `st/kernel/99-xsystemfacts.st` (`SysLispFacts`, 18 Ko) : 182 fonctions qui collectent, 163 qui rendent un objet, 68 racines, 13 transitoires.
- Comme pour le contrat de l'image, un changement du runtime qui les modifie fait échouer le test, qui écrit le fichier obtenu à côté. Un `Lisp call:` en hérite donc exactement ce que le lint sait.

**Types.** `SysType` (`99-xsystem.st`) : `Word`, `Int8`… `UInt64`, `Bool`, `SmallInt`, `Oop`, `Fn`, `Ptr<T>`, structures. Ils sont déclarés par les pragmas du typage du Smalltalk (`<args:returns:>`, `<arg:type:>`, `<returns:>`, `<var:type:>`, et `<global:type:>`, `<field:type:>`), lus quand tous les noms sont déclarés. La conversion explicite `x as: 'T'` est ajoutée au dialecte et à sa grammaire. Strict, sans `any` : ce qui n'est pas déclaré est un `Word`, sauf les temporaires, qui prennent le type de ce qu'ils reçoivent.

**Vérificateur** (`99-xsystemtypes.st`, `SysTypeChecker`).
- Effet « peut collecter » : point fixe sur les appels (modules, faits du Lisp, appels indirects).
- Puis une analyse des chemins par fonction, comme celle du lint :
  - un état par local, et par globale transitoire du module ou du Lisp, frais ou périmé avec la ligne et la cause ;
  - les opérandes suivis dans l'ordre d'évaluation, pour les objets qui attendent sur la pile ;
  - branches réunies, chemins terminés par `^` ou `Sys trap:` ignorés à la réunion, boucles refaites jusqu'au point fixe.
- Il vérifie aussi :
  - les racines et les transitoires ;
  - la barrière ;
  - les types des appels, des affectations et des retours ;
  - l'arithmétique sur les objets (adresse d'un champ permise, `*` refusé) ;
  - la largeur des accès par un pointeur typé.

**Tests** (`tests/sunit/systypes.st`, 32 tests).
- Chaque règle a son test.
- Les cinq défauts que le lint avait trouvés dans le runtime (`docs/journal/lisp.md`), traduits, sont détectés à la bonne ligne :
  - la méthode gardée à travers une primitive en échec ;
  - le receveur de `basicNew:` ;
  - la classe `Process` lue avant `gc-ensure!` ;
  - le résultat d'un `run!` englobant ;
  - le contexte comparé par adresse après un envoi.
- Les trois exemples de l'étape 1, désormais typés et rangés dans `SysExamples` (noyau : l'étape 3 les compilera), sont vérifiés sans problème.

**Reste.** La vérification de chaque module migré en CI viendra avec les premiers modules migrés (étape 5) : il n'y en a pas encore.

## Étape 3 (#303) : compilateur vers les instructions de la VM (2026-12-19)

**Compilateur** (`st/kernel/99-xsystemcompile.st`, `SysCompiler`). Le programme analysé et vérifié (étapes 1-2) est abaissé en instructions symboliques (étiquettes, appels par nom, cases de globales), passé à une lucarne, puis placé et encodé juste avant l'installation. Le placement est tardif parce que le JIT des méthodes Smalltalk ajoute du code pendant la compilation : l'installation le refait et réessaie (8 fois au plus) quand le code a changé entre-temps.

**Installation** par le service de code de la VM, comme `lc-compile-at!` : requêtes 26 (état : taille du code, cases libres, entrées, arités et adresses des noms cités) et 27 (installation : `CODE_APPEND`, `CODE_PATCH` des fonctions redéfinies, `DEBUG_APPEND` au format LDBG1, `dbg-merge!`, appel de l'initialisation) de `lm-query` (`st/56-lispmirror.lisp`). Les erreurs reviennent en texte.

**Lucarne** : écrite d'abord comme grammaire d'arbres (`SysPeephole`, gardée comme oracle : `testPeepholeAgreesWithItsGrammar`), elle coûtait le quart de la compilation ; la version écrite à la main fait le même passage. Les autres passes chaudes (parcours de l'arbre, positions, pile des listes du moteur des grammaires) ont été réécrites d'après le profil.

**Comportement.** Les trois exemples de l'étape 1 compilés donnent les mêmes résultats que le Lisp : différentiel sur les 1 114 112 points de code (`store`, `decode`, `size`), sonde du cache des méthodes sur toutes ses entrées et des paires absentes.

**Instructions de la VM** (100 000 appels) :

| Fonction | Smalltalk système | Lisp |
|---|---|---|
| `u8-store!` | 6 246 220 | 6 311 756 |
| `u8-decode-raw` | 13 700 012 | 13 800 012 |
| `u8-size` | 2 991 308 | 3 056 844 |
| `mc-probe` (présents) | 7 400 012 | 7 400 012 |
| `mc-probe` (absents) | 5 300 012 | 5 300 012 |
| `outer-ctx` (profondeur 3) | ≤ 67 012 | 67 012 |

L'exemple de l'interpréteur lit désormais `mc-size` par une fonction `<constant>` : le Lisp plie cette globale jamais écrite, la lire en mémoire coûtait 3 instructions de plus.

**Vitesse de compilation** (CLI, binaire de version, second tour) : 62,5 Ko (douze copies des trois exemples) en 2,46 s, soit 25 Ko/s : analyse 1,07 s, types 0,59 s, génération et installation 0,80 s. **Le critère de l'épique n'est pas atteint** : à ce débit le runtime (841 Ko) prendrait environ 33 s, pour une cible de 5 s (facteur 6,6). La première version faisait 5 Ko/s sur un petit module ; le profil n'a plus de point dominant : l'analyse (`StParser` puis la grammaire `SysDialect`) en fait 44 %. Une redéfinition à chaud dans un module de 2 Ko prend 115 à 186 ms (cible : 50 ms) : seules les fonctions changées sont recompilées, mais le module entier est encore analysé et vérifié. Suite : #325 (analyseur écrit pour la vitesse, sans les deux passages génériques ; analyse et vérification par fonction).

**Tests** (`tests/sunit/syscompile.st`, 15 tests) : différentiels et comptes des exemples, barrière, une table de constructions de contrôle et leurs valeurs, globales et leurs noms Lisp, constantes pliées, liste des opcodes comparée à celle de la VM, redéfinition, compilation incrémentale, fonctions vues du Lisp, erreurs, lucarne.


## Étape 4 (#304) : coexistence avec le Lisp et traduction assistée (2026-12-19)

**Traduction** (`st/kernel/99-xsystemlisp.st`), en trois temps comme le proposait l'issue :
- lecture par une grammaire de texte (`SysLispReader`, une vingtaine de lignes) : listes en `Array`, noms en `Symbol`, chaînes, caractères, entiers (décimaux, `0x`) ;
- résolution (`SysLispTranslator`) : locaux renommés et rendus uniques (`let` lu comme le Lisp, valeurs dans la portée d'avant), paramètre affecté recopié dans un temporaire, macros du prélude développées comme le Lisp les développe (`dotimes` relit sa borne), globales du Lisp gardées (`Lisp at:`), globale pliée par le Lisp en fonction `<constant>`, fonction hors du module en `Lisp call:` ;
- réécriture par une grammaire d'arbres (`SysLispWriter`), une règle par forme et par contexte (instruction, valeur, valeur d'un bloc, retour) ; une forme non traitée lève `SysLispError` avec la forme.

Les fonctions traduites portent `<lisp: 'nom'>`, nouveau pragma du dialecte.

**Réglage par module** (`SysCompiler >> use: #lisp | #smalltalk for: module`). En mode smalltalk, la fonction Lisp est redéfinie à chaud en un renvoi vers sa traduction ; le Lisp recompile les fonctions qui l'inlinaient, qui inlinent le renvoi et appellent la traduction sans détour. En mode lisp, le source d'origine est recompilé. Tout est vérifié avant de rien changer (fonction inconnue, nombre d'arguments, deux fonctions pour un même nom Lisp) : un réglage se fait en entier ou pas du tout.

**Oracle** (`SysLispOracle`) : une boucle Lisp appelle les deux versions pour chaque entrée générée (expressions Lisp de `i`), avec remise de l'état avant chaque appel, et compare résultats, globales et un effet sur la mémoire.

**Mesures.**
- Instructions pour 100 000 appels, traduction mécanique sans retouche contre le Lisp :

  | Fonction | Lisp | Traduite |
  |---|---|---|
  | `u8-size` | 3 205 174 | 3 199 216 |
  | `u8-store!` | 7 137 423 | 7 131 465 |
  | `u8-decode-raw` | 4 800 012 | 4 700 012 |
  | `cp-valid?` | 3 979 904 | 3 779 904 |

- Couverture, cinq fichiers du runtime (390 fonctions) traduits un par un en 12 s : 353 traduites (90 %), dont 300 analysées et typées sans problème (77 %). `47-unicode` : 27 sur 27. Les refus : macros du runtime et accesseurs de structure (`vec-len`…), adresse d'une fonction hors du module, `let` en argument, plus de 4 arguments pour `Lisp call:`. Les problèmes de types viennent des objets, qui demandent la relecture et le typage à la main prévus par l'issue.
- Piège trouvé en mesurant : `Dictionary>>copy` partage son stockage. Une portée sauvegardée par `copy` se corrompait au `let` suivant, et la recherche bouclait sans fin sur `run-prim3!`.
- `LispEnvironment>>globalNamed:` parcourait toutes les globales à chaque appel (66 % de la traduction). Elle passe par une table des noms, refaite quand le nombre de globales change. Les programmes `44-lisp-compile*.st`, qui comptent les appels de `floor-div` entre deux lectures d'un compteur, prennent maintenant le miroir de la globale une seule fois : la recherche dans la table hache par `\\`, qui appelle `floor-div`.

**Tests** (`tests/sunit/syslisp.st`, 12 tests) :
- un corpus Lisp de 30 fonctions qui emploie chaque forme traduite, défini dans le runtime, traduit, compilé et comparé par l'oracle ;
- la feuille Unicode du runtime sur toutes ses entrées, et ses comptes d'instructions ;
- le réglage par module (renvoi, fonctions qui l'inlinaient recompilées, chaînes UTF-8 justes pendant le mode smalltalk, retour au Lisp) et ses erreurs ;
- l'oracle qui voit un écart (résultat ou globale) ;
- les refus, le texte exact d'une traduction, la lecture et les noms.

## Étape 5 (#305) : premiers modules migrés, `47-unicode` et les nombres

**Fait.**
- `st/kernel/99-xsystemzruntime.st` : `SysRuntime` garde le source des modules du runtime migrés. `SysRuntime compiler` les compile, `SysRuntime install` les active aussi.
  - `SysRtUnicode` : les 27 fonctions de `47-unicode.lisp`.
  - `SysRtNumbers` : `50-float.lisp` et `51-largeint.lisp`, 43 fonctions sur 44. `lg-prim!` reste en Lisp, car ses appels passent 5 arguments et `Lisp call:` en prend 4.
- Traduction par `SysLispTranslator translateFunctions:module:helpers:` (option nouvelle). Les accesseurs des objets et les petites fonctions des primitives (`oop-size`, `oop-byte-at`, `arg!`, `prim-return!`, `push!`, `st-bool`, `float-imm`…) sont recopiés dans le module, qui n'appelle plus le Lisp que pour l'allocation et les tampons (`gc-ensure!`, `new-sized`, `xmalloc`). Une fonction recopiée n'est `<inline>` que si son seul `^` est à la fin.
- Retouches à la main :
  - Unicode : 19 types `Oop`, 3 conversions `(s + 24 as: 'Word')`, `min:` en une expression ;
  - nombres : une trentaine de déclarations (`Oop` sur les objets ; `stInt:`, `stFloat:`, `lgMake:n:neg:`, `lgResult:n:neg:`, `arg:i:` rendent des `Oop`), une dizaine de conversions `as: 'Oop'` (entier étiqueté, 0 d'échec, résultat d'une allocation), `<barrier>` sur `ctxAtPut:i:v:` (écriture sans barrière dans un contexte, comme `ctx-at-put!`).
- Le compilateur accepte `as:`, sans code (jusqu'ici, seuls l'analyse et les types le connaissaient).
- Réglage par module revu :
  - une unité Lisp par fichier pour tout le module, chaque définition à la ligne de celle qu'elle remplace ;
  - le mode se lit dans le runtime (la fonction est-elle le renvoi ?) ;
  - les modules de tous les programmes chargés par un compilateur sont retenus (`loadedModules`), plus seulement ceux du dernier.

**Pourquoi rien n'est activé au chargement du noyau.** La première version activait les modules à la fin du chargement. Les tests passaient en local, mais les jobs JIT de la CI tombaient : `89-replica-persist` et `44-lisp-mirror` sortaient du tas de 16 Mo (trap 2). Une redéfinition à chaud garde l'ancien code, et le Lisp recompile en entier chaque fonction qui inlinait une fonction du module :
- 80 fonctions recompilées, 39 528 instructions mortes (`run-prim4-in!` seule : 23 865) ;
- code de la VM : 393 651 → 484 542 instructions, soit environ 2 Mo de plus dans chaque image et dans chaque instantané (les répliques copient le code du modèle).

Les fonctions de ces fichiers servent dès le démarrage du runtime, avant le noyau, donc avant qu'on puisse compiler le Smalltalk système. Les modules ne peuvent donc remplacer la version Lisp qu'avec l'amorçage de l'étape 6, qui les compilera à la construction, sans double. D'ici là, ils restent dans le noyau comme sources typées, que les tests compilent et vérifient.

**Piège : une unité par fonction.** Le compilateur incrémental recompile toute fonction dont une version, actuelle ou ancienne, a inliné une fonction redéfinie (règle voulue pour les sondes). Changer l'ordre ne servait donc à rien. Redéfinie fonction par fonction, `cp-lower` l'était trois fois. Le réglage de `47-unicode` prenait 1,5 s, et le retour au Lisp 1,8 s. En une unité : 76 ms et 467 ms.

**Mesures.**
- Activation de `47-unicode`, en instructions par unité, sans → avec : strings 5 374 → 5 375, editor 83 202 → 78 459, collection 2 821 → 2 406, compile 1 062 879 → 1 054 001, stcompile 6 264 964 → 4 951 904, grammar 324 319 → 321 191. Les baisses viennent sans doute de la recompilation en unité des fonctions qui inlinaient le module (une unité gardée plie les globales constantes).
- Activation des nombres : numbers 41 428 → 41 725 (+0,7 %).

**Tests** (`tests/sunit/syslisp.st`, 16 tests) :
- `testRuntimeModulesSwitch` : le runtime passe sur les deux modules, chaque renvoi n'est compilé qu'une fois, une charge de chaînes et de nombres rend les mêmes valeurs qu'avec le Lisp, puis tout revient au Lisp ;
- l'oracle compare la source Lisp d'origine (renommée `tl-orig-…`) aux modules :
  - les 8 fonctions des points de code sur 1 116 112 entrées chacune, `u8-store!` sur tous les points de code, `u8-decode-raw` sur 300 000 entrées ;
  - les 13 fonctions des chaînes sur 200 000 chaînes chacune. Ce sont de faux objets d'octets hors du tas : caractères entiers (ASCII, latin, grec, cyrillique, kana, pleine chasse, emoji, marques de combinaison) et octets seuls, pour des suites invalides ;
  - 13 fonctions des nombres sur 100 000 entrées chacune : addition, soustraction, comparaison, produit, division (courte et algorithme D de Knuth) sur des magnitudes aléatoires de 1 à 24 octets, réduction, petits entiers, hachage et test entier des flottants sur des bits quelconques, coûts et chiffres par tranche.

### Étape 5, suite : codec, cœur, primitives

**Fait.**
- `SysRtDbCodec` : `47-dbcodec.lisp`, 17 fonctions sur 18. `db-encode!` reste en Lisp (accesseurs de la structure `sbuf`, avant leur traduction).
- `SysRtVerify` : `21-primtable.lisp` à `26-ports.lisp` (table des primitives, vérification des méthodes, structure, symboles des vats, capacités, ports). `rt-measure!` reste en Lisp : il prend l'adresse de `rt-root`, une fonction hors du module.
- `SysRtPrims` : `40-prims.lisp` et `45-prims2.lisp`. `run-prim2!` reste en Lisp : un de ses appels passe 5 arguments.
- Traducteur :
  - accesseurs des structures du Lisp traduits en accès à la mémoire au décalage du champ, lu dans le miroir des structures ;
  - fonctions recopiées les plus courantes typées une fois pour toutes (`typedHelpers`) ;
  - une fonction du fichier aussi recopiée l'est seulement.
- Typage : une première passe d'un script hors du dépôt lisait les problèmes du vérificateur et ajoutait les déclarations évidentes. Le reste s'est fait à la main, en relisant chaque conversion. Pièges :
  - une chaîne C (`oop-cstr`, `x + 24`) prise pour un objet ;
  - un entier brut (`fits-int?`, `floor-div`) pris pour un objet parce qu'un appelant lui passait une valeur étiquetée ;
  - une conversion d'argument sans parenthèses (`intMul: (a) as: 'Word' b: b`), qui change le message.

**Tests** (`tests/sunit/syslisp.st`, 20 tests ; chaque test ne compile que ses modules, quelques secondes de temps virtuel chacun) :
- codec actif : mêmes octets, même ordre des références et mêmes objets relus que le code Smalltalk de référence de `89-db.st` (`slowOnly:`), et les primitives réussissent sans repli ;
- cœur actif : installation de méthodes, changement de forme, refus d'une primitive inconnue, ports, vat léger et capacité donnent les mêmes résultats qu'avec le Lisp ;
- primitives :
  - oracle contre le Lisp d'origine pour `fits-int?`, `int-mul`, `floor-div`, `floor-mod`, et `prim-int` pour chacune de ses 19 opérations (400 000 entrées), aux bornes des SmallInteger et des puissances de 2 ;
  - une charge appelée par `perform:` identique avec le module actif.

### Étape 5, fin : écran, statistiques, fuzz, image

**Fait.**
- Modules :
  - `SysRtScreen` : `48-screen.lisp`, 26 fonctions ;
  - `SysRtStats` : `57-opstats.lisp` et `57-profile.lisp`, 36 fonctions. Restent en Lisp `opst-start!` (adresse de `opst-op-h`), `prof-counting?` et `run-prim9!`, qui lisent l'invariant `inv-no-profiler` ;
  - `SysRtFuzz` : `59-fuzz.lisp`, `fuzz-op-h`. `fuzz-st-cov-on!` reste en Lisp ;
  - `SysRtImage` : `88-image.lisp`, 24 fonctions.
- Avec ces quatre modules, tous les fichiers du runtime ciblés par l'étape sont traduits.
- Traducteur :
  - une fonction qui lit un invariant du runtime (`inv-…`) est refusée : le Lisp la recompile quand l'invariant est rompu, une traduction le garderait plié ;
  - une chaîne non ASCII du Lisp est relue en UTF-8 (le lecteur écrivait le point de code comme un octet : « interprétés » devenait illisible) ;
  - une apostrophe d'une chaîne est doublée dans le littéral (`quotedLiteral` au lieu de `printString` : « l'ancien » coupait la méthode).
- Typage : écritures brutes que le Lisp fait aussi, converties en mots explicitement :
  - remplissage des cellules de l'écran ;
  - relocation des champs d'une image en cours d'import, avant que le tas soit cohérent ;
  - classes notées par adresse dans la table des statistiques, hors du tas, pour comparaison seulement ;
  - adresse d'un bytecode calculée depuis `ip-code`.

**Tests** (`tests/sunit/syslisp.st`, 21 tests) :
- écran : une charge (texte avec caractères larges, emoji et combinaisons, coupé au bord, remplissage, cellules, coloration de trois lignes, colonnes et octets des colonnes) donne le même résultat avec les modules de l'écran et d'Unicode actifs ;
- statistiques, fuzz et image : compilés, typés (0 problème), activés puis rendus au Lisp par `testRuntimeModulesSwitch`.
  - Pas d'oracle pour eux : leurs effets passent par l'état du runtime (profileur, carte de couverture, import d'une image dans le tas).
  - Leur comparaison au Lisp viendra avec l'amorçage de l'étape 6, qui les fera tourner dans les harnais ;
- lecteur : une chaîne non ASCII ; traduction : une apostrophe dans une chaîne ; refus : un invariant du runtime.

## Étape 6 (#306) : amorçage autohébergé et reproductible

**Fait.**
- **Objet de l'amorçage**, `st/boot/runtime.sysobj` : les neuf modules du runtime compilés par `SysCompiler` en instructions symboliques (`SysRuntime objectText`). Il fait 580 Ko, le source des modules compris (métadonnées de débogage).
  - La génération émet maintenant des noms jusqu'au placement : appels du Lisp, globales Lisp, cellules des modules, bornes du tas. Rien n'y dépend plus des adresses du runtime qui compile, et l'installation à chaud reste la même (les suites du compilateur passent inchangées).
- **Lien dans le compilateur Lisp** (`src/lang/bootobj.rs`, `analyze_with_boot`, `compile_runtime` pour `st`, les harnais et la page web) :
  - chaque fonction de l'objet remplace la définition Lisp de même nom : ni compilée ni inlinée, ses appelants appellent le code de l'objet ;
  - les globales que l'objet écrit ne sont jamais pliées ;
  - ses références entrent dans le calcul des globales constantes (une fonction lancée par le niveau principal peut lire une globale avant sa définition) ;
  - la définition remplacée reste dans les métadonnées, sous `(lisp) NOM` et sans code (intervalle vide à la fin du code, l'ordre des entrées reste croissant).
- **Les petites fonctions restent en Lisp.** Une première version remplaçait tout ce que l'objet nommait. Elle coûtait de +0,5 à +2,2 % d'instructions sur les bancs, parce que les prédicats et accesseurs que le Lisp inlinait devenaient des appels (`bytes-obj?` inliné 29 fois, `instr-count` 20, `freeze!` 16, `ptr-array?` 15, `frozen?` 14…). Le lien garde donc la définition Lisp quand le Lisp l'inlinerait : 192 fonctions sur 468.
- **Coexistence** : un module dont la fonction est définie dans `boot/Module` est en mode Smalltalk dès le démarrage.
  - `use: #lisp for:` remet la définition `(lisp) NOM`, à sa position dans son fichier Lisp.
  - Une petite fonction restée en Lisp n'est dans aucun des deux modes : elle n'est pas réglée.
  - Le traducteur lit la source Lisp d'origine (`SysLispTranslator lispSourceOf:`).
- **Étages et point fixe** : l'étage 0 est le runtime tout en Lisp (`ST_BOOT_LISP=1`, une configuration de plus dans le cache du code de `st`), l'étage 1 le runtime lié à l'objet. Les deux produisent le même objet octet pour octet (`boot_object_is_a_fixed_point`). La CI le vérifie sous les deux étages : étape « amorçage, étage 0 » du job des tests Smalltalk.

- **Défaut trouvé par le lien** : le traducteur rangeait mal les arguments de `(sys op p1 l1 p2 l2)`. Il prenait l'opération pour le dernier argument, alors que le Lisp la met en tête. `instr-count` (module des statistiques) appelait donc l'opération 0 : sous l'objet, le profileur ne comptait plus rien (`tests/stl/37-largeint-steps.st`). Aucun oracle ne couvrait ce module. La table du traducteur, la seule traduction concernée et un test de traduction sont corrigés.
- **Second défaut, trouvé par le fuzz de la CI** : `(call f)` sans argument s'écrivait `fn` au lieu de `fn value`. La fonction rendait l'adresse du gestionnaire sans l'appeler. `fuzz-op-h` (couverture des bytecodes du fuzz : la cible bouclait) et `opst-op-h` (`--opstats`) ne faisaient plus rien sous l'objet. Le traducteur, les deux fonctions et un test sont corrigés. Ces deux défauts n'étaient visibles qu'une fois le code des modules réellement exécuté : les oracles de l'étape 5 comparent le code produit au Lisp traduit, pas la sémantique d'un appel indirect.

- **`89-replica-persist` sous le JIT à seuil 1** (CI) : trap 2, tas plein. Même avec le runtime tout en Lisp, le programme était à la limite : 51 Mo vivants pour 64 Mo au plus, et 16,8 Mo libres après collecte pour lire un instantané de 15,7 Mo. Deux instantanés morts restaient sur la pile du doit, au-dessus de `sp` (piège connu). Le rythme du GC change un peu avec le code de l'objet, et le programme passait de l'autre côté. Corrigé dans le programme : chaque instantané est lu ou écrit dans un bloc, dont la pile disparaît avec lui. Il tourne en 12 s au lieu de 20.

**Mesures** (machine de développement, binaire de version) :
- Code du runtime : 393 651 → 377 844 instructions.
  - 112 définitions Lisp remplacées ;
  - 164 fonctions propres aux modules (aides recopiées, fonctions sans nom Lisp).
- Production de l'objet : 17 à 23 s dans la CLI, 20 s dans le harnais. C'est la vitesse du compilateur (#325).
- Instructions par unité, étage 1 contre étage 0 :

| Banc | Objet | Lisp | Écart |
|---|---|---|---|
| strings | 5 393 | 5 374 | +0,35 % |
| numbers | 42 020 | 41 626 | +0,95 % |
| dbcodec | 45 257 | 44 875 | +0,85 % |
| editor | 84 233 | 83 202 | +1,24 % |
| compile | 1 065 732 | 1 059 829 | +0,56 % |
| accessors | 2 122 | 2 121 | +0,05 % |
| dictionary | 12 503 | 12 473 | +0,24 % |
| collection | 2 854 | 2 821 | +1,17 % |
| identity | 10 967 | 10 840 | +1,17 % |

  Tous restent sous la ligne de base de la CI. Trois bancs dépassent le critère de 1 % de l'épique. **Écart expliqué** : le code des modules appelle par `Lisp call:` de petites fonctions Lisp (prédicats de la disposition, `frozen?`…) que la version Lisp inlinait. L'écart disparaîtra quand ces fonctions passeront au Smalltalk système avec leurs appelants (cœur, étape 7), ou si les aides typées des modules s'étendent à elles.

**Tests** :
- `boot_object_is_a_fixed_point` (`tests/smalltalk.rs`) : point fixe et relecture de l'objet ;
- dans `src/lang/` : lien (remplacement, fonction propre au module, globale du module, chaîne, globale écrite non pliée, petite fonction gardée, arité et nom inconnus refusés, `(lisp) NOM` sans code), format de l'objet (lecture, refus des objets mal formés) et liste des opcodes comparée à celle de `SysCompiler` ;
- `tests/sunit/syslisp.st` réécrit pour les deux étages :
  - chaque oracle compare le Lisp d'origine et le module, puis rend au module son mode d'avant ;
  - le changement de mode va de l'étage du runtime à l'autre puis revient ;
  - le réglage par module porte sur `op-has-literal?`, une fonction restée en Lisp et inlinée par le désassembleur.

## Étape 7a (#307) : objet du noyau compilé

**Décision** (avec l'utilisateur) : compiler le noyau par `84-st*` à chaque démarrage prendrait environ 2 min 30 s (5,1 Mo à 33 Ko/s), dans chaque binaire de test. On ne commence pas par accélérer le compilateur (#325) : comme à l'étape 6, le noyau compilé devient un objet versionné.

**Fait.**
- **Écrivain** : `KernelObject` (`st/kernel/99-xkernelobject.st`). Il recompile chaque élément de chaque fichier sans l'installer ni l'exécuter. Les méthodes sont compilées dans les classes finales : une méthode redéfinie par un `extend` d'un fichier suivant garde ainsi sa première version à sa place dans l'ordre.
- **Format** :
  - texte d'une ligne par élément ;
  - sources des méthodes données par un intervalle du fichier, ramené à la marge comme le fait le parser. Écrites en hexadécimal, elles faisaient 38 % de l'objet ; avec les intervalles, il perd 32 % ;
  - littéraux par leur nom.

  Format décrit en tête du fichier.
- **Chargeur** : module du runtime `SysRtKernel`, en Smalltalk système, lié par `runtime.sysobj`. Le Lisp n'en garde qu'une ébauche (`kernel-object-load!` qui rend −1), pour l'étage 0.
  - Il remplace la boucle de compilation de `st-cli-main!` et de `stt-main!` (`st-load-kernel-items!`).
  - Les sources restent notées pour les conteneurs et les outils (`kernel-sources`).
- **Typage et effets** : le vérificateur des types a trouvé trois vrais défauts dans la première écriture du chargeur :
  - la superclasse gardée à travers le `gc-ensure!` d'un élément de classe ;
  - le tableau des littéraux sur la pile pendant la lecture d'un littéral, qui peut collecter (grand entier) ;
  - une adresse d'octets passée comme objet.

  Les objets en construction passent maintenant par les racines du runtime (`root-add!`, relus après chaque littéral).
- **Élément de démarrage nommé `k`** (`Vm::set_kernel_object`, `fs::BOOT_ITEM`) : posé par `st`, les harnais et la page, sauf à l'étage 0 et avec `--kernel DIR`. Les VM enfants le reprennent. Les conteneurs démarrés à vide compilent encore leurs sources (étape 7b).
- **Garde** : taille et hachage de chaque source (`String>>hash`, le `mem-hash` de la VM). Un fichier changé sans objet refait ne le fait pas prendre : le noyau est compilé depuis ses sources, et le test de point fixe échoue.
- **Défaut trouvé en comparant les méthodes** : `-` marquait à la fois « pas de sélecteur » (bloc) et le sélecteur `-`. Les blocs sont maintenant notés `.`.

**Mesures** :
- 235 fichiers ;
- objet de 8,2 Mo, 1,8 Mo compressé ;
- production en 76 s dans la CLI, 68 s dans le harnais ;
- démarrage de `st` sans image : 3,90 s → 2,75 s.

**Vérifications** :
- toutes les méthodes installées sont identiques sous les deux étages (90 558 méthodes : champs, bytecodes, littéraux, sources, lignes, noms ; seules les valeurs des variables de classe diffèrent, selon le rythme du lancement) ;
- point fixe dans le harnais (`kernel_object_is_a_fixed_point`) sous les deux étages.

## Étape 7b, première partie (#307) : le noyau sans le compilateur Lisp

**Fichier du noyau changé depuis l'objet.** Avant, il faisait compiler tout le noyau par le compilateur Lisp. Maintenant, l'objet est chargé fichier par fichier :
- un fichier inchangé (même nom, taille et hachage) est chargé depuis l'objet ;
- un fichier changé est chargé tel que l'objet le donne, sans les sources de ses méthodes ;
- un fichier nouveau n'est pas dans l'objet.

Chaque source notée que l'objet ne contient pas telle quelle est ensuite recompilée par le compilateur Smalltalk du noyau que l'objet vient de charger (`StLoader class >> reloadKernelFile:`) : **le noyau ancien compile le nouveau**. L'objet est alors à refaire : `kernel_object_is_a_fixed_point` échoue en CI et écrit `kernel.stobj.new`.

Deux défauts sont apparus en changeant `10-object.st` :
- **Les redéfinitions des fichiers suivants étaient écrasées.** Le noyau définit 64 méthodes dans plusieurs fichiers ; par exemple, `Object>>error:` de `10-object.st` est remplacée par celle de `80-exception.st`. Recompiler `10-object.st` remettait la première. Après la recompilation, les méthodes des fichiers inchangés qui suivent la première source changée sont donc réinstallées depuis l'objet (`SysRtKernel>>replay:after:`, rien d'autre n'est refait).
- **Les valeurs des variables de classe étaient perdues.** Le `System := nil` de `StructureMirror` effaçait la racine des miroirs de structure, que le runtime ne donne qu'une fois. `reloadKernelFile:` garde maintenant la valeur d'une variable de classe qui existe déjà, comme à une recompilation. Si l'objet est d'avant ce message, `load:` sert de repli.

Coût : environ 1,6 s de plus au démarrage pour un fichier de taille moyenne recompilé (`st --no-image` : 2,75 s → 4,4 s avec `10-object.st` changé).

Test : `kernel_object_with_a_changed_file`. `10-object.st` reçoit une méthode de plus ; on vérifie la méthode nouvelle, `Object>>error:` de `80-exception.st` et la racine des miroirs (`StructureMirror system`). Le harnais a pour cela `StImage::kernel_vm_with`, qui allonge des fichiers du noyau et charge un texte après lui.

**Harnais.** Les textes chargés après le noyau (programmes, lignes tapées) passent par le compilateur Smalltalk, comme dans `st`. `STL_COMPILER=lisp` garde l'autre jusqu'à son retrait. La variante « compilateur Smalltalk » de `variantes.yml` disparaît : elle passait sur master (dernier lancement du 19 décembre).

Le lint a trouvé un objet gardé à travers un envoi dans la première écriture de `kernel-reload!`.

**Défauts mis au jour par le passage au compilateur Smalltalk** (variantes du GC de la PR #333 : le rythme change) :
- *Contexte de base recyclé trop tôt* (`do-return!`, `st/30-interp.lisp`). Un processus qui finit remettait son contexte de base dans la liste libre avant `proc-finish-current!`. Si le changement de processus créait alors le processus idle, `new-context` reprenait ce contexte, et le `ctx-save!` de `sched-switch!` y écrivait le pc du processus fini. Résultat : `Object>>idle` à pc 17 pour une méthode de 8 octets, « bad bytecode » (`80-shell-links` sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`). Le défaut était là avant, et un contexte de base n'est plus recyclé.
- *Arrivée par instantané sans fin* (`89-replicasession.st`). Sans morceau en 10 s, la demande passait au candidat suivant, qui peut être un client sans la clé (l'espion de `89-replica-secret`). Les morceaux de l'envoyeur, lent sous la collecte à petits pas (16 Mo), étaient alors ignorés, et chaque tour lui redemandait un instantané : 18 envois en 120 s, aucun reçu. Désormais, le premier morceau d'un pair demandé est accepté tant que rien n'arrive d'un autre, et ce pair devient la source.
- *Course dans `92-wmsg`* : les minuteries partaient avant la remise à zéro du journal qu'elles remplissent.
- *Fuzz* : avant la première entrée, le compte d'instructions comprend le chargement du pilote, désormais compilé par le compilateur Smalltalk. Ce chargement a son propre budget, 20 fois celui d'une entrée (`LOAD_BUDGET_FACTOR`, `tests/fuzz.rs`).
- *Bornes de temps* : `syslisp` (`testRuntimeCoreAgreesWithTheLisp`, 300 s sous `ST_GC_VERIFY`) et `15-gcsteps`. La plus longue tranche de collecte vaut 4,7 millions d'instructions sous la variante à petits pas, au-dessus de la borne de 4 millions. Celle-ci passe à 6 millions ; le test rouge sur master depuis le lancement hebdomadaire du 19 décembre est ainsi corrigé.
- *Ancien monde gardé vivant après l'import d'une image* (`85-optimizerwarm`, `88-imagesnapshot`, `88-imagesemantic` sous `ST_GC_VERIFY`). Avec le compilateur Smalltalk, les `Eval` d'un programme passent par la prim 242 (`primRunWithReceiver:`). Celle-ci met le contexte de l'appelant dans `st-roots` avant le `run!` imbriqué. L'import (prim 360) ne revient pas : la racine gardait l'ancien monde, dont les contextes, d'une classe `Context` qui n'est plus `cls-context`, passaient pour de gros objets jeunes (`by?`), d'où des centaines de « barrières manquantes ». Le défaut était déjà sur master avec `STL_COMPILER=smalltalk`. `image-start!` (dans `SysRtImage class >> imageStart:`, la version en Smalltalk système qui sert depuis l'étape 5, et dans son jumeau Lisp) remet à nil les racines des `run!` en cours sans changer la forme de la pile. Les prims 242 et 205 ne rechargent plus un appelant de l'ancien monde.

### Étape 7c (#307) : les VM enfants neuves compilent elles-mêmes

Une VM enfant neuve (`World bootFrom:`, `OutlineSandbox`, conteneurs démarrés à vide) se charge désormais depuis l'objet du noyau compilé, comme l'hôte, et compile avec son propre compilateur Smalltalk.

**Démarrage.** La prim 283 fait précéder chaque source de son nom (nom du fichier du noyau, ou vide). `vmw-fresh-main!` note les paires (nom, texte) et pose `kernel-object-only`. Il charge ensuite par `st-load-noted-kernel!`, la même fonction que l'hôte. `SysRtKernel` saute les fichiers que l'enfant n'a pas reçus (`Skip` : doit, composite, classe), puisque le noyau réduit d'un conteneur n'en contient qu'une partie. Le rang chargé est rendu par `@rank` (`kernel-load-rank`).

**Évaluations.** Un enfant qui a le compilateur (`84-stcompiler.st` parmi ses sources) reçoit le texte (`e`) et le compile lui-même : `vmw-eval-by-smalltalk!`, `StCompiler class >> compileDoItOrError:in:`, puis `method-verify-top!` avant `st-run-method` (sans la vérification, la méthode non gelée faisait tomber l'enfant). Le compilateur résout les noms par la prim 237, refusée sous scellé. Elle est permise le temps de cette compilation (`vmw-runtime-compiling`), parce qu'aucun code de l'utilisateur ne tourne pendant ce temps. C'est l'équivalent de ce que faisait `global-ref` dans le compilateur du runtime.

Un enfant sans compilateur reçoit un objet compilé par le parent (`o` : `VmWorld>>objectRequest:`, `KernelObject class >> doItObjectOf:`, `KernelObjectCompiler` dont les globales sont des liaisons neuves nommées). L'enfant l'installe par `SysRtKernel>>runDoIt:` (`kernel-object-doit!`).

**Bac à sable des plans.** `OutlineSandbox kernelFiles` emporte le compilateur, pour que le texte non fiable soit compilé dans le conteneur et pas dans l'hôte. Le compilateur Smalltalk est plus lent que celui du runtime : un petit plan prend 326 ms virtuelles contre 77, et `3 + 4` 63 ms contre 6. Le test `54-outline-sandbox` passe donc ses limites de 300 à 1000 ms. La compilation d'un do-it enveloppé coûte 2,5 ms réelles, dont 1 ms d'analyse.

**Erreurs du chargeur.** La prim 240 (`StLoader class>>primLoadError:`) passe par `load-error!`. Le tampon des erreurs capturées (`load-capture`, conteneur démarré à vide) reçoit donc aussi celles du chargeur Smalltalk (`99-worldspec`). Un noyau sans compilateur qui doit compiler un fichier le dit : `no Smalltalk compiler in this kernel` (`99-world-boot`).

**Mémoire.** Le compilateur Smalltalk compile dans le tas, pas dans la mémoire Lisp. Un très gros source fait mourir l'enfant « tas plein » au lieu de « mémoire Lisp épuisée » (`99-world-lispmem`). Le quota Lisp pendant un chargement se vérifie désormais avec des symboles (`99-world-load`).

**Reste pour 7d.** Les enfants copiés de l'hôte (boucle Smalltalk) compilent encore par la prim 280 (compilateur du runtime). Sous scellé, la prim 237 rend les vraies associations des globales (`value:` les remplacerait). Passer au compilateur Smalltalk demande donc une résolution des noms sans autorité, à faire avec le retrait du compilateur du runtime.

### Étape 7d (#307), première partie : objet du noyau régénéré vite, gardé dans git sans fusion

L'utilisateur voulait d'abord sortir `st/boot/kernel.stobj` (7,8 Mo) de l'historique, à cause des conflits à chaque rebase. Deux faits ont changé la décision :
- sa génération prenait 96 s (le noyau entier recompilé par le compilateur Smalltalk, environ 33 Ko/s) ;
- après l'étape 10, il n'y a plus de compilateur Lisp, et l'objet est la seule graine du démarrage : un clone sans lui ne démarre pas.

Décision : il reste dans git, mais sans fusion. Sa génération est accélérée d'abord.

- **Génération répartie.** `KernelObject text` partage les fichiers en 4 parts de taille de source voisine. Chaque part est faite dans une copie du système (`VmWorld new`), comme `TypeCheckRun`, et les sections reviennent en tableau plat (nom, texte, …), que Wire copie (une `Association` revenait en texte). Le texte est identique octet pour octet. Mesures (`ST_BOOT_LISP=1 st --no-image`, 16 cœurs) : 96 s en un seul tenant, 36 s en 4 parts (900 Mo), 41 s en 8 parts (1,1 Go : les copies coûtent). Le plus gros fichier, `99-xsystemzruntime.st` (235 Ko), prend à lui seul environ 7 s. La suite passe par la vitesse du compilateur (#325).
- **Sans fusion.** `.gitattributes` marque les deux objets comme générés (`-diff`), avec le pilote `boot-object`, qui garde notre côté. `st/boot/regen.sh --git` le déclare dans un clone, et `st/boot/regen.sh` refait les deux objets. Les points fixes de la CI restent le garde-fou.
- **Tests.** `99-kernelobject-jobs` compare le texte réparti (3 parts) au texte d'un seul tenant sur 4 fichiers. Le point fixe du harnais reste d'un seul tenant (`textOfFiles:`), car les VM enfants y passent par la file déterministe.

### Vitesse du compilateur (#325), première passe

Mesure en instructions de la VM (`st --profile`, déterministe : le chronomètre varie de ±15 %), sur quatre gros fichiers du noyau (292 Ko). L'objet complet passe de 6,81 G à 4,49 G instructions (−34 %). La génération répartie de tout l'objet passe de 36 à 27 s.
- **Écriture de l'objet** (`KernelObject`) : `hex:` remplit une chaîne d'avance au lieu de passer par un `WriteStream`. `plainSymbol:` parcourt les octets en ligne, sans bloc. La source d'une méthode est vérifiée en place (`slice:to:equals:`), sans construire la tranche, et une seule fois (`rangeOf:near:` la vérifie, `method:source:` ne la refait plus).
- **Génération** (−5 %) :
  - `isSpecial:` et `arithIndexOf:` comparent par identité (`Symbol>>=` est l'identité), sans le bloc de `includes:`/`indexOf:` ;
  - `findBind:` parcourt un tableau des noms (`bindNames`) au lieu de `OrderedCollection>>at:` puis `at: 1` (environ 600 000 envois sur ces fichiers) ;
  - `genVariable:`/`genStore:` ne cherchent la liaison qu'une fois, et pas pour les pseudo-variables ;
  - `refIndex:` ne cherche rien sans portée de composant ;
  - `ivarIndex:` part de la fin et s'arrête au premier nom trouvé ;
  - le code est copié par une boucle en ligne.
- **Piège de l'amorçage** : le compilateur se recompile lui-même méthode par méthode quand son fichier a changé depuis l'objet. Une méthode nouvelle doit donc précéder dans le fichier celles qui l'appellent (`unboundRefIndex:` avant `genVariable:`). `st/boot/regen.sh` refait maintenant l'objet du noyau d'abord, à l'étage 0, qui ne dépend pas des objets en place : un changement de forme d'une classe du compilateur ne casse plus la régénération.
- **Reste** : l'analyse (1,72 G sur 4,49 G) est intacte. Le profil n'y a pas de point chaud : environ 32 envois par jeton, dont le coût d'appel et de retour domine (`activate!`, `do-return!`). Le gain demande l'analyseur dédié prévu par #325, ou un envoi moins cher (#105).

### Étape 7d (#307), deuxième partie : les enfants copiés compilent eux-mêmes

Les évaluations envoyées à une copie de l'hôte (`VmWorld new`, `VatBootstrap evaluate:`) passaient par la prim 280, c'est-à-dire par le compilateur Lisp. Elles passent maintenant par `StCompiler class >> compileRequest:`, qui appelle le `StCompiler` de l'enfant. La prim 280 et le repli Lisp de `vmw-eval-in!` (noyau sans compilateur) ne servent plus : ils partiront avec le compilateur Lisp.

- **Scellé**. Le compilateur Smalltalk lit les liaisons des globales par la prim 237, que le scellé refusait. Les enfants neufs (7c) contournaient ce refus par un drapeau `vmw-runtime-compiling`. Ce drapeau avait un défaut : un autre processus de l'enfant pouvait se servir de la fenêtre. Mesure faite avant de choisir : le scellé ne protégeait de toute façon pas les globales existantes. Une évaluation scellée les affecte (`SealProbe := 7`), ou passe par `value:` sur une association prise dans les littéraux d'un bloc. Avec le compilateur Lisp, elle en créait aussi de nouvelles. Décision : sous scellé, la prim 237 lit les liaisons existantes, ce que tient déjà tout code compilé qui lit la globale, mais refuse d'en créer (`new global refused: X`). Le drapeau disparaît. C'est plus strict qu'avant pour la création. L'écriture des globales existantes reste possible : issue #337, qui propose de geler les associations au scellé.
- **Piège**. Tester les arguments de la primitive dans `vmw-sealed-denied?` (avant la primitive) ne marchait pas dans les enfants neufs : la lecture refusait aussi `create: false`. La règle est donc dans la primitive elle-même.
- **Tests**.
  - `99-vmworld-limits` : sous scellé, `Array name` se lit et `VmwNew := 1` est refusé.
  - `54-outline-sandbox` : le message du plan qui nomme `sh` devient `new global refused: sh` au lieu de `doesNotUnderstand: run:`.
  - `99-vmworld-priority` : la compilation dans l'enfant (environ 4,4 M instructions à froid) peut dépasser une tranche, donc l'évaluation reprend après un budget épuisé.

### Étape 7e (#307) : le compilateur Lisp n'est plus choisi

Inventaire avant le retrait. Le compilateur Lisp (`st/60-lexer`, `62-parser`, `70-codegen`, `80-loader` : environ 2 100 lignes, 170 fonctions) ne sert plus qu'à trois choses :
- **l'étage 0** (`ST_BOOT_LISP=1`, ou un objet du noyau illisible) : le noyau est alors compilé depuis ses sources ;
- **les oracles** : prims 232, 236 et 239, programmes `tests/st/60-*`, `62-*` et `70-*`, cibles de fuzz `parser` et `compiler`, `40-stswitch` ;
- **le mode `st-compiler` = 0** : `--compiler lisp`, `STL_COMPILER=lisp`, `Compiler useSmalltalk: false`. Les primitives de compilation (140, 143, 181 à 183, 200 et 205) échouent déjà quand `st-compiler` vaut 1, et leur repli appelle le compilateur Smalltalk.

Un fichier du noyau changé depuis l'objet est déjà recompilé par le compilateur Smalltalk (`kernel-reload!`).

Cette étape retire les choix du compilateur Lisp. La CLI perd `--compiler`, les harnais perdent `STL_COMPILER`, et les bancs perdent `--compiler lisp`.

**Bancs.** La compilation de leur fichier était comptée. Avec le compilateur Smalltalk, elle aurait dominé : accessors +199 %, blocks +172 %, stcompile +286 %. Décision de l'utilisateur : ne compter que l'exécution. Le profileur reçoit une fenêtre (`run_profiled_window`, `st --profile-evals`) entre deux fonctions vides du runtime, `profile-run-enter!` et `profile-run-leave!`. Elles encadrent `st-run-method`, qui exécute les `Eval` aussi bien pour `StLoader` (prim 242) que pour le chargeur Lisp. Les fenêtres s'imbriquent : une compilation faite par un `Eval` (`stcompile`) compte. Avec la fenêtre, les deux compilateurs donnent la même exécution : accessors 2 081 contre 2 088, blocks 2 387 contre 2 391. `stcompile` passe de 6,10 à 4,97 M, parce que le compilateur Smalltalk a déjà tourné au chargement. La ligne de base est réécrite d'après le job des bancs de la CI.

Reste pour l'étape suivante (7f) : supprimer les fichiers du compilateur Lisp, les prims d'oracle, les prims 140 à 205 et 280 et leurs branches, et l'étage 0 du noyau, avec une nouvelle version du contrat de l'image.

### Étape 7f (#307) : les oracles du compilateur Lisp retirés, primitives retirées dans le contrat 3

Le compilateur Lisp reste, mais seulement pour l'étage 0 (`ST_BOOT_LISP=1`), jusqu'à l'étape 10. Raison : le chargeur de `kernel.stobj` n'existe qu'en Smalltalk système (`SysRtKernel`). Un runtime tout en Lisp ne sait donc produire un noyau qu'en le compilant depuis ses sources. Pour s'en passer, il faudrait un chargeur de l'objet écrit en Lisp, c'est-à-dire du Lisp neuf dans une épique qui le retire. L'étape 10 retire le Lisp du runtime et le compilateur avec lui.

Ce qui est retiré :
- les trois oracles, prims 232 (jetons), 236 (arbre) et 239 (méthode compilée), et les méthodes `lispTokensOf:`, `lispDump:kind:flags:` et `primLispCompile:in:` ;
- le choix du compilateur, `Compiler useSmalltalk:`, `usesSmalltalk` et `40-stswitch` ;
- l'appel de la prim 280, que `StCompiler class >> compileRequest:` remplace depuis 7d.

Les prims 241 et 280 restent dans le runtime, sans méthode du noyau qui les appelle, jusqu'à l'étape 10. Elles servent encore aux images de contrat 2 : leurs replis ne sont pas équivalents. Le repli de 241 rend `false` : l'image migrée compilait alors ses do-its par la prim 140, refusée après le démarrage (« cannot compile », vu par le job du corpus d'images). Celui de 280 rend « compilation impossible » aux évaluations de ses conteneurs. Le noyau garde aussi la lecture de 241 (`Compiler class >> usesSmalltalk`). Dans un monde scellé, cette primitive est refusée, ce qui fait refuser `Compiler evaluate:` (`99-world-limits`) et `Smalltalk loadSource:` (« loader unavailable here », `99-worldspec`). Sans elle, le monde scellé compilait ses do-its par le compilateur Smalltalk. L'étape 10 la remplacera par une question sur le scellé.

Les tests qui comparaient les deux compilateurs (`36-stscanner`, `36-float-literal`, `37-largeint`, `38-stparser`, `38-pragmas`, `39-stcompiler`, `grammar`, `fuzzregressions`, `primitiverights`, `primitivetable`) écrivent maintenant les jetons, les arbres et les méthodes obtenus. Leurs attendus ont été relevés pendant que l'oracle était encore là : les deux compilateurs donnaient le même texte, ce que vérifiaient les anciennes comparaisons. Les cibles de fuzz `parser` et `compiler` deviennent des tests de robustesse. `parser` exige un arbre ou une `StParseError`, jamais une autre erreur. `compiler` exige une méthode que le vérificateur du runtime accepte (`primVerifyIn:`), ou une erreur de compilation.

**Primitives retirées (contrat 3).** Une image plus ancienne garde dans ses méthodes les numéros des primitives retirées : tout noyau contient `StScanner class >> primLispTokens:`. Avec la règle « un nom disparu : refus », aucune image d'avant n'aurait pu migrer. Le contrat gagne donc des lignes `retired N nom`, produites à partir des `(prim-retire! n "nom")` de `21-primtable.lisp`, en Lisp et dans le module Smalltalk système de 88-image. `ImageBytecodeTranslator` remet à 0 le champ primitive d'une méthode qui portait une primitive retirée : la méthode exécute son code de repli, comme si la primitive échouait toujours. Une primitive disparue sans être déclarée retirée fait toujours refuser l'image. Seule une primitive dont le repli donne le même résultat aux images d'avant peut être retirée ; pour les oracles, c'est le cas, puisque le repli signale l'erreur qu'un argument faux donnait déjà. Les lignes `retired` sont traduites par les noms : elles ne changent pas la disposition des objets et ne demandent pas de changelog du noyau. Tests : `ImageRecompileTest >> testRetiredPrimitiveFallsBack` et `testRetiredPrimitiveKeepsLayout`.

**Inventaire.** `VmWorld class >> compileRequest:` (7d) nommait `StCompiler` et faisait passer le cliquet `#serviceMethods` à 826 pour un plafond de 825. La méthode est passée dans `StCompiler class` : ses deux appelants nommaient déjà un service, ils ne comptent pas de plus.

**Bancs.** La ligne de base (`bench/baseline.txt`) a été réécrite d'après le job des bancs de #339, une fois la 7e fusionnée. Les bancs ne comptent plus la compilation de leur source (7e). Les écarts vont de −3 % à −26 % (`stcompile` −26 %, `loop` −16 %, `strings` −14 %, `composite` et `gc` −12 %).

**Reste pour l'étape 10.** Un conteneur démarré sur un noyau réduit qui n'a pas `84-st*` n'a pas de `StLoader`. Son `st-compiler` reste à 0 et ses primitives de compilation passent encore par le compilateur Lisp. Avant de retirer le compilateur, les noyaux réduits devront emporter le compilateur Smalltalk, ou ne plus compiler.

## Étape 8a (#308) : modèle objet, `10-object`

**Fait.**
- `SysRtObject` (`st/kernel/99-xsystemzruntime.st`) : les 64 fonctions de `10-object.lisp`, traduites par `SysLispTranslator` sans refus. Elles couvrent les étiquettes, les flottants immédiats, l'allocation, la barrière d'écriture, les classes, les globales, les symboles, la recherche des méthodes et son cache, et la création des classes de l'amorçage.
- Typage : 144 problèmes après la traduction. `autotype.py` en règle 128 (déclarations `Oop` des arguments, des variables et des résultats). Les 16 autres, réglés à la main :
  - `<barrier>` sur quatre fonctions, avec la raison écrite à côté : `set-oop-class!` et `oop-at-put!` (la barrière elle-même : l'écriture brute, puis `wb:v:` ou `wbAt:p:v:`), `oop-alloc` (en-tête d'un objet qu'on vient d'allouer), `mc-store!` (cache des méthodes hors du tas, vidé par la collecte mineure quand il désigne un objet jeune) ;
  - résultats `Oop` de `oop-alloc`, `st-symbol`, `st-symbol-n`, `st-string`, `array-new`, `new-instance`, `new-sized` et `float-obj` ;
  - conversions explicites : la classe 0 des trois premiers objets de l'amorçage (`nil`, `true`, `false`), `nil` écrit comme un mot par `fill-words!`, une entrée de la table des symboles.
  - Les conversions ajoutées par le script ont été relues une à une. Les seuls littéraux convertis en objet sont les marques « absent » (0) et « pas trouvé » (−1) du Lisp. L'adresse d'une case dans `wb-at!` est typée `Oop`, comme dans l'exemple `SysBarrier` de l'étape 2 et dans les faits du lint.
- Lien : 16 des 64 fonctions passent au code de l'objet (`wb!`, `wb-at!`, `barrier-watched!`, `oop-alloc`, `make-class`, `global-define!`, `global-remove!`, `mdict-grow!`, `class-add-method!`, `class-own-method`, `lookup`, `mc-probe`, `mc-store!`, `om-init!`, `register-classes!`, `name-ivars!`). Les 48 autres sont de petits accesseurs que le Lisp inline : ils restent en Lisp, d'après la règle de l'étape 6.

**Sonde `probe-lookup-miss!`.** En Lisp, ce point de sonde vide était inliné dans `lookup` : il ne coûtait rien tant qu'il n'était pas activé (#121). `lookup` est maintenant dans l'objet de l'amorçage, qui appelle la fonction vide à chaque échec du cache. La sonde marche toujours quand on l'active (`testLookupMiss`), mais le chemin d'échec du cache paie un appel. `testEmptyPointsLeaveNoCode` ne vérifie plus que les deux autres points de sonde.

**Tests adaptés.** `44-lisp-mirror` vérifie que le dernier fichier du runtime est un module de l'objet, au lieu de le nommer : il change avec chaque module migré. `testAFatalLookupOnlyKillsTheChild` compare la source de `lookup` avant et après la mise à jour refusée : c'est maintenant celle du module, sans `mc-probe`.

**Mesures** (instructions par unité, contre la ligne de base de la CI) : accessors 2 100 (+0,96 %), blocks 2 396 (+0,46 %), collection 2 840 (+0,96 %), dictionary 12 624 (+0,68 %), gc 1 824 (+0,50 %), identity 11 077 (+0,61 %), strings 5 318 (+0,19 %), loop 322 (=). Tous restent sous le critère de 1 %. L'écart vient surtout de `wb-at!`, appelé par `oop-at-put!` que le Lisp inline : l'appel au code de l'objet coûte plus que l'appel Lisp d'avant. Il se résorbera quand les appelants passeront au Smalltalk système, comme pour l'étape 6.

**Tests** (`tests/sunit/syslisp.st`) :
- `testRuntimeObjectAgreesWithTheLisp` : une même charge, module actif puis Lisp d'origine. Elle porte sur les classes créées, la recherche par la chaîne des superclasses et par le cache (huit classes de receveurs, cinquante tours), `super`, la redéfinition d'une méthode héritée, `doesNotUnderstand:`, les globales créées puis retirées, les symboles, l'allocation de chaque format et les flottants en boîte. Les résultats sont identiques.
- `testRuntimeModulesSwitch` : le modèle objet passe au Lisp puis revient, avec les autres modules.
- Point fixe de l'objet de l'amorçage sous les deux étages, `runtime_programs` (dont les programmes du GC), `kernelunits`, `inventory`, `typecoverage`.

## Étape 8b (#308) : réflexion, `47-reflect`

**Fait.**
- `SysRtReflect` : 59 des 62 fonctions de `47-reflect.lisp`. Elles couvrent le changement de forme (immédiat et paresseux), `become:`/`becomeForward:`, le retrait des méthodes, les modèles de commandes, la vérification des portées, le parcours du tas par pas, les primitives atomiques et les clés de la base objet. Trois fonctions restent en Lisp : `become-copy` et `run-prim4-in!` (un appel à 5 arguments, alors que `Lisp call:` en prend 4) et `activate-from-array!` (`ctx-alloc-into!`, forme non traduite).
- `scope-ok?` réécrite à la main. Le Lisp y place un `let` au milieu d'un `and`, et le traducteur en faisait une suite d'instructions entre parenthèses, ce qui n'est pas du Smalltalk. Elle devient une suite de gardes à retour anticipé, avec les mêmes valeurs (0 en cas d'échec, sinon le dernier test).
- Typage : 192 problèmes, 186 réglés par `autotype.py`. Les autres, réglés à la main :
  - `atom-addr` rend l'adresse d'une case, c'est-à-dire un mot et non un objet (−1 si la case est refusée) ;
  - `atom-raw` rend le mot à écrire : l'entier brut pour un objet de mots, l'objet sinon. Le script l'avait typé `Oop`, ce qui convertissait un entier non étiqueté en objet ;
  - quatre valeurs « objet ou 0 » et une classe lue dans l'en-tête, converties explicitement.
- Lien : 26 fonctions passent au code de l'objet (`become-forward!`, `become-swap!`, `become-both!`, `reshape-one!`, `reshape-scan!`, `heap-walk-step!`, `atom-prim!`, `scope-ok?`, `class-remove-method!`…). Les autres sont de petites fonctions inlinées par le Lisp.

**Mesures** : les bancs ne bougent pas par rapport à 8a (collection 2 826, identity 11 067, dbcodec 45 687 : +0,7 % sur la ligne de base).

**Tests** :
- `testRuntimeReflectAgreesWithTheLisp` : même charge avec le module et avec le Lisp d'origine. Elle couvre un changement de forme sur 20 instances vivantes, le retrait d'une méthode suivi de `doesNotUnderstand:`, `allInstances`, `become:` et `becomeForward:` (références dans un tableau suivies), `instVarAt:fetchAdd:`, `swap:` et `compareAndSwap:with:`, les mêmes sur les cases d'un tableau, et un refus sur un objet gelé.
- Programmes : `24-heapwalks`, `34-atomic`, `47-become*`, `60-datareg-shapes`, `66-db*`, `89-classhistory*`, `89-classmigrate*`, `93-heapwalk`, `97-reshape-lazy`, `99-vmworld-heap`, plus le point fixe, `runtime_programs`, `kernelunits`, `inventory` et `typecoverage`.
- Piège vu en écrivant la charge : un littéral de tableau (`#(1 2)`) n'est pas gelé. Une primitive atomique le modifie, et le second passage de la charge ne voit plus la même valeur.

## Étape 8c (#308) : mondes et VM enfants, `55-world` et `58-vmworld`

**Fait.**
- `SysRtWorld` : 57 des 61 fonctions des deux fichiers. Elles couvrent le rechargement du noyau, les demandes et réponses des VM enfants, Wire en primitives, l'instantané, le scellé, les références faibles et les pas.
  - `vmw-serve-raw!` reste en Lisp : elle prend l'adresse de `vmw-on-msg`, une fonction hors du module.
  - `kernel-object-load!`, `kernel-object-replay!` et `kernel-object-doit!` restent servies par `SysRtKernel` (étape 7a). Le module les appelle par le Lisp.
- **Doublon trouvé au lien.** La première version traduisait aussi ces trois fonctions, déjà remplacées par `SysRtKernel`. Le lien refuse deux définitions de même nom, mais seulement au démarrage du runtime : `st` ne démarrait plus du tout, même pour regénérer l'objet. Il a fallu reprendre `runtime.sysobj` de git et reconstruire. Le test `testModulesReplaceEachFunctionOnce` refuse maintenant qu'une fonction du Lisp soit nommée par deux modules ; il voit plus de 300 noms.
- Typage : 79 problèmes après la traduction. Le script divergeait, de 14 à 20 problèmes entre le tour 1 et le tour 4 : il déclarait `Oop` des arguments qui sont des chaînes C ou des pointeurs de tampons (`vmw-send-error!`, `vmw-reply-begin!`, `vmw-wire-bytes!`, `vmw-wire-cstr!`, `vmw-sys-id`), parce que des appelants leur passaient `o + 24`. Déclarations retirées à la main, adresses des appelants converties en mots. Autres corrections à la main :
  - `detail` de la prim 275 est un drapeau (0/1), pas un objet ;
  - `wd-base` reçoit une adresse dans une chaîne, convertie en mot ;
  - le résultat de `weak-get` est un objet ;
  - prim 285 : `from` (un entier étiqueté, que la collecte ne déplace pas) est relu après `gc-ensure!`, comme le Lisp relit `s`, pour que la vérification des points sûrs l'accepte.
- Lien : 25 fonctions passent au code de l'objet (`run-prim7!`, `run-prim10-in!`, `vmw-spawn!`, `vmw-eval-in!`, `vmw-eval-by-smalltalk!`, `wire-prim!`, `wd-scan`, `wd-build`, `weak-prim!`, `vmw-sealed-denied?`…).

**Mesures** : les bancs ne bougent pas par rapport à 8a et 8b.

**Tests** :
- `testRuntimeWorldAgreesWithTheLisp` : Wire en primitives sur onze valeurs (octets produits et relecture), refus d'un texte forgé et d'un indice hors du texte, évaluations dans une VM enfant (dont une erreur), scellé (évaluation permise, création de classe refusée). Résultats identiques avec le module et avec le Lisp.
- `testModulesReplaceEachFunctionOnce`.
- Programmes `99-vmworld*`, `99-world*`, `88-wire`, `89-vat`, `54-outline`, `57-sandbox`, `44-lisp-mirror` ; suites `wire`, `lispprobes`, `runtimeupdate`, `kernelunits`, `inventory`, `typecoverage` ; point fixe et `runtime_programs`.

Avec 8c, le premier groupe de l'étape 8 (modèle objet, réflexion, mondes) est en Smalltalk système.

## Étape 8d (#308) : processus, interruptions, pas à pas (`46-sched`, `49-irq`, `59-step`)

**Fait.**
- `SysRtSched` : 90 des 98 fonctions des trois fichiers. Elles couvrent les processus, l'ordonnanceur, les sémaphores, les appels système (`st-sys-prim!`, `normalize-path!`), les interruptions et le pas à pas.
- Huit fonctions restent en Lisp. Toutes servent encore ; c'est le traducteur qui ne sait pas les écrire :
  - `st-retune!`, `run-prim6!` et `prim-dispatch-init!` prennent l'adresse d'une fonction Lisp (`set-handler`, table des groupes) ;
  - `run-prim3!`, `run-prim-group!` et `run-prim-dispatch!` appellent une fonction par son adresse dans une expression ;
  - `stepping?` et `step-prim!` tiennent à l'invariant `inv-no-stepping`. Ce mécanisme du compilateur Lisp plie le test en constante, et il faudra son équivalent en Smalltalk système avec l'interpréteur.
- Simplification prévue avec l'interpréteur : déclarer le groupe de chaque primitive dans `21-primtable.lisp`. Le groupe ne serait plus appris à l'exécution par `prim-group-learn!`, qui essaie les 11 groupes.
- Typage : 87 problèmes, 86 réglés par `autotype.py`. Le dernier est dans `op-h-step` : le contexte gardé n'y sert qu'à une comparaison, valable seulement si `gc-moves` n'a pas changé ; il est typé en mot.
- Lien : 17 fonctions passent au code de l'objet (`sched-pick`, `sched-switch!`, `sched-waiter`, `st-on-tick`, `st-sys-prim!`, `normalize-path!`, `step-decide`, `op-h-step`…).

**Mesures** : les bancs ne bougent pas par rapport à 8a (blocks 2 396, loop 322, collection 2 826, gc 1 824).

**Tests** :
- `testRuntimeSchedAgreesWithTheLisp` : même charge avec le module et avec le Lisp d'origine, résultats identiques. Elle couvre l'ordre strict des priorités, les sémaphores, la suspension et la reprise, la fin d'un processus avec `ensure:`, les délais virtuels, l'exclusion mutuelle et un appel système refusé.
- Programmes `30-process*`, `31-process-gc`, `50-fs*`, `59-step-runto`, `70-interrupt`, `71-err-interrupt`, `73-delay`, `75`/`76`/`83-process-*`, `77-signal-queue`, `79-fsync-lock`, `82-debugger*`, `83-delay-handler`, `88-vatprocess`, `99-vmworld*`, `89-vat*`.
- Suites `idleprocess`, `runtimeinvariants`, `debugger`, `lispprobes`, `runtimeupdate`, `kernelunits`, `inventory`, `typecoverage`.

## Étape 8e (#308) : interpréteur, `30-interp` et `32-optimized`

**Fait.**
- `SysRtInterp` : toutes les fonctions des deux fichiers sauf `finish-return!` et `run!`. Il couvre les envois, les retours, les activations, la boucle `run-fast!`, les chemins rapides des sélecteurs, les primitives rapides et les versions optimisées avec leur désoptimisation. `run!` et `finish-return!` restent en Lisp : ils gardent le cadre de la boucle et le relancent (`run-retune!`).
- Traducteur (`99-xsystemlisp.st`), ce qui manquait pour ces deux fichiers :
  - il développe les macros du fichier (`define-syntax`) avant de traduire ;
  - l'adresse d'une fonction Lisp s'écrit `Lisp addressOf: 'nom'`, et le compilateur la lie par son nom (`pushFn`) ;
  - une suite d'instructions en valeur (`let` dans un `and`, dans un test, dans une affectation) est sortie avant l'expression ;
  - `Lisp call:` accepte jusqu'à 6 arguments ;
  - les champs des méthodes, `fwd`, `young?`, `frozen?`, `fits-int?` et `oop-at-put!` sont des aides typées inlinées, aux places fixes du contrat. Un appel par `Lisp call:` coûtait l'appel que l'inlining du Lisp épargnait.
- Compilateur du Smalltalk système (`99-xsystemcompile.st`) :
  - **substitution des arguments** suivant la règle du compilateur Lisp (`src/lang/opt.rs`, `substitutable`). Un argument qui ne fait que lire est substitué tel quel, sans local, à quatre conditions : les arguments suivants ne font que lire aussi ; le paramètre est lu une fois, hors d'une boucle ; s'il lit la mémoire ou une globale, le corps inliné n'appelle rien ; et il n'écrit ni la mémoire ni ces globales. Avant, chaque argument d'une fonction inlinée passait par un local de l'appelant : 7 à 12 locaux de plus dans `activate!`.
  - **invariants pliés** : une fonction `<invariant: 'inv-…'>` donne la valeur pliée d'un invariant du runtime (`17-invariants.lisp`). Un `if` sur une condition constante ne compile que la branche prise. `stepping` et `profCounting` valent 0 dans le module, comme `stepping?` et `prof-counting?` dans le Lisp plié.
- Rupture d'un invariant :
  - `SysRuntime invariantDependents` nomme les fonctions du module qui emploient sa valeur pliée, directement ou par inlining : `activate!`, `send!`, `special-fast!`, `special-inline!` pour le profileur ; `activate!`, `ctx-cache!`, `do-return!`, `special-fast!`, `special-inline!` pour le pas à pas.
  - `RuntimeInvariant>>break:` remet ces fonctions sur leur Lisp d'origine (`SysRuntime restoreLispOf:`, compilé après l'écriture de la globale : il lit le drapeau), puis relance la boucle.
  - Un module ne revient pas en Smalltalk pour les dépendants d'un invariant rompu : `use: #smalltalk` les laisse en Lisp.
  - `dependents` et `whyDeoptimized:` les comptent comme les fonctions Lisp.
- Simplification prévue pour l'étape suivante : le groupe de chaque primitive déclaré dans `21-primtable.lisp`, à la place de `prim-group-learn!`.

**Mesures** (instructions par unité, ligne de base entre parenthèses) :

| banc | module seul | + aides typées | + substitution | + invariants pliés |
|---|---|---|---|---|
| accessors (2 080) | 2 268 | 2 250 | 2 160 | 2 129 (+2,4 %) |
| blocks (2 385) | 2 585 | 2 562 | 2 463 | 2 415 (+1,3 %) |
| collection (2 813) | 2 957 | 2 946 | 2 866 | 2 822 |
| dictionary (12 539) | 13 094 | 13 074 | 12 828 | 12 684 |
| identity (11 010) | 11 639 | 11 606 | 11 250 | 11 042 |
| strings (5 308) | 5 558 | 5 547 | 5 408 | 5 352 |
| gc (1 815) | 1 852 | 1 852 | 1 815 | 1 804 |
| loop (322) | 329 | 326 | 322 | 322 |

Le profil par fonction (`--profile-callgrind`, sans JIT des méthodes) mettait l'écart dans `activate!`, `do-return!`, `send!` et `run-fast!`. La cause : les arguments copiés dans des locaux et la lecture des drapeaux des invariants.

**Tests** :
- `testRuntimeInterpAgreesWithTheLisp` : même charge avec le module et avec le Lisp d'origine. Elle couvre les envois, `super`, `doesNotUnderstand:`, les retours non locaux, `ensure:`/`ifCurtailed:`, les exceptions reprises, les primitives qui échouent, la récursion profonde et `perform:`.
- `testInvariantDependentsAreDeclared` : la liste déclarée est celle que donne la compilation.
- `testFoldedGlobalBecomesAConstant` et `testRefusals` prennent `fl-nbins` : plus aucune fonction Lisp ne plie `mc-size`, puisque l'interpréteur est en Smalltalk.
- `44-lisp-mirror` prend `stjit-send!` (31-stjit) comme exemple de fonction Lisp, à la place de `send!` ; `testEmptyPointsLeaveNoCode` ne garde que `probe-gc-move!` : `do-return!` appelle maintenant `probe-context-refused!`, et les mesures ci-dessus comprennent cet appel ; `mutatedContextRecycling` mute le Lisp d'origine, `(lisp) do-return!` ; le test du profileur cherche `boot/SysRtInterp:run-fast!`.
- Programmes `27`, `30-process`, `43-ctx-recycle`, `44-*`, `59-step`, `7*`, `82-debugger`, `90-*` ; test `profiler`. Variante `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1` sur `90-*`, `43-ctx`, `27` et les suites `deoptimization`, `syslisp`, `runtimeinvariants`.
- Suites `runtimeinvariants` (rupture : `activate!` lit de nouveau le drapeau), `syslisp`, `kernelunits`, `lispprobes`, `runtimeupdate`, `deoptimization`, `optimiz*`, `sendprofile`, `lispmemory`, `idleprocess`.

## Étape 8f (#308) : groupe de chaque primitive déclaré dans `21-primtable`

**Fait.**
- `prim-def!` prend une quatrième colonne : le groupe `run-primK!` qui fait la primitive. Les groupes ont été lus dans les sources, d'après les clés des `case n` de chaque groupe et des fonctions auxquelles il passe `n argc`.
- `prim-group` et `prim-direct` sont remplis à la déclaration. Le groupe n'est plus appris à la première exécution : `prim-group-learn!` et les boucles qui essayaient les 11 groupes sont retirées de `run-prim-group!` et `run-prim-dispatch!`. Une primitive sans groupe échoue : les valeurs des blocs 100-104, activées par `do-prim!`, et les marques 120, 123, 124 (`on:do:`, `ensure:`, `ifCurtailed:`).
- Avant, ces marques n'étaient jamais apprises : chaque `ensure:` essayait les 11 groupes.
- Le JIT des méthodes (`stjit-prim!`) appelle le groupe d'une primitive sans autorité dès son premier appel.
- Le groupe reste hors du contrat runtime ↔ image (détail du runtime) : `st/contract/3.txt` est inchangé.
- Amorçage :
  - `prim-def!` est servie par `SysRtVerify`, avec trois arguments dans l'objet en place, qui ne se liait donc plus aux sources. `st/boot/regen.sh` fait alors un objet de transition, où ces fonctions restent en Lisp (`ST_BOOT_RELINK=1`, lu par `lang::analyze`), puis l'objet définitif par le système démarré sur lui. L'étage 0 ne convient pas : l'objet dépend de la disposition du runtime qui le fait.
  - Les deux tables s'allouent au niveau principal de `21-primtable.lisp`. Dans `prim-table-init!`, servie par l'ancien objet, elles restaient à 0, et `prim-def!` écrivait à l'adresse 0.

**Mesures** : accessors 2 126 (8e : 2 129), blocks 2 407 (2 415), strings 5 328 (5 352), identity 11 035 (11 042), les autres inchangés.

**Tests** :
- `tests/sunit/primgroups.st` : le groupe déclaré de chaque primitive est celui que donnent les sources Lisp (celles d'origine pour les fonctions servies par l'objet), et aucun numéro n'est fait par deux groupes ; les primitives sans groupe sont exactement 100-104, 120, 123, 124 ; `ensure:` marche.
- Suites `explicitcapability`, `inventory`, `kernelunits`, `ports`, `primitiverights`, `primitives`, `primitivetable`, `rpcprims`, `sealedmethods`, `syslisp` ; programmes `50-fs`, `89-vat`, `88-*`, `99-vmworld`, `38-typesprims` ; `explicit_ratchet`, `image_contract_matches_its_version`.

## Étape 8g (#308) : JIT des méthodes, `31-stjit`

**Fait.**
- `SysRtJit` : 88 des 89 fonctions de `31-stjit.lisp`, la partie exécution (envoi par le cache en ligne, activation, primitives directes, profils des envois) comme le générateur de texte.
  - Le texte produit reste du Lisp, compilé par le service (`sys 66`), jusqu'à l'étape 10.
  - `op-h-jit` reste en Lisp : il appelle la traduction par son adresse.
- Le traducteur refusait `stjit-special!` seulement à l'essai fonction par fonction, où son appel à `stjit-send!` (7 arguments) passait par `Lisp call:`. Dans le module, cet appel est direct.
- Typage, à la main : le typage automatique donnait plus de problèmes qu'il n'en réglait (68 → 116), parce qu'il type en Oop les indices du générateur.
  - L'état du JIT d'une méthode (`m-jit` : entier tagué ou nil) est lu comme un mot.
  - Le contexte gardé par `stjit-send!` est typé en mot : il ne sert qu'à une comparaison, valable tant que `gc-moves` n'a pas changé.
  - Le cache en ligne, en mémoire Lisp, est écrit sous `<barrier>` : un jeune écrit le note dans `mc-young`.
  - `stjit-compile!` est `<indirectSafe>` : son appel indirect est l'initialisation de l'unité, qui ne fait que poser ses globales.
- `prof-counting?` et `stepping?` sont pliés (`<invariant:>`) comme dans `SysRtInterp` ; `stjit-activate!`, `stjit-send!` et `stjit-special!` s'ajoutent à `SysRuntime invariantDependents`.

**Mesures** : les bancs ne bougent pas (accessors 2 126, blocks 2 408, loop 322) : ils traduisent peu de méthodes au seuil par défaut. Une même charge au seuil 1 coûte autant avec le module qu'avec le Lisp d'origine (1,6 et 1,8 million d'instructions au premier passage, 1,2 et 1,2 au second).

**Tests** :
- `testRuntimeJitAgreesWithTheLisp` : charge au seuil 1, avec le module et avec le Lisp d'origine, résultats identiques.
- `44-lisp-mirror` prend `proxy-send-handler!` (`33-proxy`), encore en Lisp, à la place de `stjit-send!`.
- `testRuntimeScreenAgreesWithTheLisp` reçoit le délai de 300 s des autres tests de comparaison. Chaque test compile ses modules (environ 9 milliards d'instructions pour `SysRtJit`, la lenteur du compilateur de #325), et les compilateurs restent en cache dans le test.
- Le reste est laissé à la CI de la PR.


**Page web.** Le tas de la page (32 Mo) a 24 Mo vivants au repos : chaque module ajouté y met son source (≈ 0,7 Mo en tout à la fin de l'étape 8). `wasm/session-smoke.mjs` voyait un GC emballé dans la page qui envoie l'instantané. Le préchauffage de la page (`99-zzwarmup.st`, sous `Platform current isWeb`) retire ces sources par `SysRuntime discardSources` (retrait brut, `primRemoveSelector:`) : le runtime n'en a pas besoin, car l'objet de l'amorçage est compilé et un invariant rompu passe par une table et le Lisp d'origine. Les outils qui les lisent disent qu'elles sont absentes (`SysRuntime hasSources`).

## Étape 8h (#308) : ramasse-miettes, `15-gc`

**Fait.**
- `SysRtGc` : les 162 fonctions de `15-gc.lisp` que traduit le traducteur. Les petites, que le Lisp inline (barrière, `wb!`, `gc-check!`…), restent en Lisp comme dans les autres modules.
- **Module typé en mots.** Le collecteur manipule des adresses d'objets qu'il déplace lui-même ; les effets que vérifie le typage (points sûrs, racines, barrière) n'y ont pas de sens, comme le lint du Lisp l'exemptait par les déclarations de `15-gc`.
  - Les aides inlinées du module (`oopAt:i:`, `stInt:`, `oopClass:`, `fwd:`, `stBool:`) rendent des mots.
  - Les racines qui y entrent (`ip-proc`, `ip-ctx`, `st-true`…) sont converties explicitement.
  - Le typage automatique, qui traitait les adresses en Oop, faisait passer les problèmes de 74 à 160 ; en mots il en reste 0.
- `probe-gc-move!` était inliné (sans code) dans la copie ; le module l'appelle maintenant par son nom, comme `lookup` et `do-return!` appellent leurs sondes. Une sonde posée le redéfinit toujours.

**Mesures** (instructions par unité, ligne de base entre parenthèses) : gc 1 839 (1 815, +1,3 %), dictionary 12 782 (12 539, +1,9 %), strings 5 381 (5 308, +1,4 %), identity 11 079 (11 010), collection 2 829 (2 813), blocks 2 408 (2 385), accessors 2 126 (2 080, +2,2 %).

**Tests** :
- `testRuntimeGcAgreesWithTheLisp` : la même charge, avec le module puis avec le Lisp d'origine, donne des résultats identiques. Elle couvre les collectes mineures, les survivants, les collectes complètes par étapes et d'un bloc, un gros objet, `become:` et les références des vieux vers les jeunes.
- `lispprobes` : `testEmptyPointsLeaveNoCode` devient `testProbePointsAreCalledByTheModules`, puisque les trois points sont appelés par les modules.
- `syslisp` :
  - le compilateur de chaque test de comparaison n'est plus gardé en cache : le code des modules vit hors du tas, et les arbres de compilation faisaient déborder le tas du harnais (64 Mo).
- Variantes du GC lancées sur la PR (`variantes.yml`) ; le reste est laissé à la CI.

## Étape 8i (#308) : sondes, mandataires et miroir du Lisp

**Fait.**
- `SysRtMisc` regroupe 58 fonctions de `16-probes.lisp`, `33-proxy.lisp` et `56-lispmirror.lisp` : journal des sondes, envois interceptés des mandataires, miroir du Lisp (fonctions, globales, structures, pile, traces, compilation à chaud, statistiques).
- **Restent en Lisp :**
  - les trois points de sonde (`probe-gc-move!`, `probe-lookup-miss!`, `probe-context-refused!`) : une sonde posée les redéfinit par leur nom, et les modules les appellent par ce nom ;
  - `lm-sys-env` et `lm-sys-install` : ils lisent une structure par ses accesseurs.
- **Typage.** Le typage automatique a réglé 176 des 178 problèmes.
  - Les deux derniers venaient de deux requêtes de `lm-query` qui collectent (`gc-ensure!`) puis rendent une valeur, alors que l'argument est encore lu par d'autres branches. Elles sont sorties dans `lmGlobalValue:` et `lmPeek:`, qui reçoivent un entier.
  - `stat-number` lit des octets à une adresse : son argument est un mot, pas un Oop comme le proposait le typage automatique.
- **Fin de l'étape 8.** Tout le runtime est servi par des modules, à trois exceptions près :
  - le compilateur Smalltalk écrit en Lisp (`60-lexer` à `80-loader`), le REPL et l'amorçage (`85-repl`, `90-boot`), qui partent à l'étape 10 ;
  - les tables de `20-bytecode` ;
  - les fonctions isolées notées dans le commentaire de chaque module (adresses de fonctions prises, appels à plus de 6 arguments, invariants).

**Mesures** : accessors 2 126, inchangé (les mandataires et le miroir ne sont pas sur les chemins des bancs).

**Tests** :
- `testRuntimeMiscAgreesWithTheLisp` : mandataires d'une collection et d'une chaîne, miroir du Lisp, un événement de sonde ; résultats identiques avec le module et avec le Lisp.
- `44-lisp-mirror` prend `gen-send-to!` (compilateur Lisp, en Lisp jusqu'à l'étape 10) à la place de `proxy-send-handler!`.
- Le reste est laissé à la CI.

## Étape 9a (#309) : mise à jour à chaud d'une fonction en Smalltalk système

**Fait.** `SysRuntimePatch` (`99-xsystemzupdate.st`) remplace une méthode d'un module du runtime par un nouveau texte.
- **Module réduit.** Le module est réduit à la méthode, aux fonctions qu'elle atteint par ses appels (`self`) et à ses constantes et expansions. L'analyse plie ces dernières en littéraux, mais le texte les nomme encore.
  - Un module n'appelle les autres fichiers que par `Lisp call:` : la réduction reste dans le module.
  - Le compilateur ne refait pas tout le module (#325) : pour `fl-largest` du GC, 1 950 caractères au lieu de 600 000. L'installation coûte 0,17 s virtuelle ; l'analyse qui réduit le module, 7 s.
- **Typage.** Le module réduit est vérifié par les types : un problème refuse tout, et rien n'est changé.
- **Installation.** Le module est compilé en une unité (`runtime-update SysRtGc>>flLargest`). Le nom Lisp de la fonction devient le renvoi vers la nouvelle version : l'ancienne entrée de l'objet de l'amorçage saute au renvoi, et les fonctions Lisp qui l'inlinaient sont recompilées. Les fonctions atteintes sont copiées dans l'unité.
- **`RuntimeUpdate module:method:`** passe par la même validation que les changements en Lisp : deux VM enfants, la même charge rejouée, un tas cohérent, puis l'application chez l'hôte et `run-retune!`. L'enfant refait le changement à partir du module et du texte (`creationExpression`).
- **Limites.**
  - Une fonction sans nom Lisp (aide inlinée) est refusée : il faut changer ses appelantes.
  - Le nouveau texte doit garder son pragma `<lisp:>`.

**Tests** (`tests/sunit/runtimepatch.st`) :
- Une fonction du GC, `fl-largest`, réécrite autrement (même résultat) est validée, appliquée et servie par sa nouvelle version, avec `gcStats` et `heap-verify` après une collecte complète. Le texte d'origine reprend ensuite sa place.
- Refus : un problème de types (`fl-largest` qui rendrait un objet), un texte sans `<lisp:>`, une fonction ou un module inconnus.

## Étape 9b (#309) : miroirs du runtime et navigateur

**Fait** (`99-xsystemztools.st`, guide : `docs/smalltalk-systeme.md`, « Outils sur le runtime ») :
- **`RuntimeModuleMirror`** : un module lu dans son source et analysé une fois (le miroir garde l'analyse), avec ses fonctions.
- **`RuntimeFunctionMirror`** :
  - source, signature (types des pragmas), nom Lisp, Lisp d'origine ;
  - état : `boot`, `patched`, `lisp` ou `inlined` ;
  - appelées : fonctions du module par l'arbre, fonctions Lisp par les appels ;
  - appelantes : appels dans le code. Une appelante servie par un module, dans l'objet de l'amorçage ou sous son nom d'unité, devient un miroir du runtime ; les autres restent des miroirs Lisp.
  - `named:` trouve le module d'un nom Lisp par le pragma dans le texte de chaque module, et n'analyse que celui-là : l'analyse de tous les modules coûtait 50 s.
- **`RuntimeBrowser`**, application « Fonctions du runtime » (le F est libre dans le menu Développement ; « Runtime » prenait le R de « Recette ») : modules | fonctions | source. Ctrl-S passe par `RuntimeUpdate module:method:` (types, VM enfants, application) ; une erreur est rapportée dans la ligne d'état du bureau.
- Un renvoi de mise à jour est chargé à la place de la définition, donc dans le fichier `boot/Module` : l'état `patched` se lit dans le source du renvoi, avant le fichier.

**Tests** (`tests/sunit/runtimebrowser.st`) :
- Miroirs : fonctions, état, signature, source, Lisp d'origine, appelées ; appelantes d'`old-skip` (`SysRtGc>>gcMinorInner:`, `SysRtReflect>>heapWalkStep:f:lim:`, `heap-first` en Lisp) ; recherche par nom Lisp ou nom d'unité ; refus.
- Navigateur au bureau : sélection, ligne d'état, Lisp d'origine, appelées, retour, recherche. Puis `fl-largest` est modifiée dans le texte et appliquée (Ctrl-S, sans les VM enfants, que couvre `runtimepatch`) : elle est servie par sa nouvelle version, puis rétablie. Une erreur de types ne change rien.

## Étape 9c (#309) : points d'arrêt sur le runtime

**Fait** (`RuntimeBreakpoint`, `RuntimeBreakpointHit` dans `99-xsystemztools.st` ; guide : `docs/smalltalk-systeme.md`).
- **Pas d'arrêt réel.** Le runtime ne peut pas s'arrêter dans la VM où tourne l'outil. Un point d'arrêt note donc chaque passage, comme une sonde et dans son tampon (`probe-record!`, lu par `RuntimeProbe drain`, où le point se range parmi les sondes) : trois arguments, et l'adresse de retour (`dbg-caller-ip (frame-pointer)`), rapportée à l'appelante et à sa ligne. Une fonction de l'objet de l'amorçage porte les lignes du source de son module : c'est la ligne du source Smalltalk système.
- **Pose.** Le nom Lisp devient une enveloppe (`return` : elle lit son cadre, elle ne doit pas être inlinée) qui note puis appelle la version de la fonction compilée par une mise à jour du texte actuel (9a). Retiré, il redevient le renvoi.
- **Navigateur** : `b` pose ou retire le point de la fonction choisie, `h` montre ses passages, et la ligne d'état les compte.
- **`SysUnit>>install` suspend le JIT des méthodes** pendant la disposition et l'installation. Une mise à jour de l'interpréteur (une fermeture de 101 fonctions) ne s'installait jamais : sa disposition dure assez pour que des traductions du JIT ajoutent du code et déplacent l'origine à chacun des 8 essais.
- **Limites.**
  - Un appel inliné ne passe pas par le point : `old-skip`, inlinée par les modules et le Lisp, n'a noté aucun passage pendant une collecte.
  - Un point sur une fonction très appelée (`mn-copy`, à chaque objet copié) coûte cher : essai abandonné en temps réel.

**Tests** (`RuntimeBreakpointTest`, dans `tests/sunit/runtimebrowser.st`) :
- Point posé et suivi dans l'interpréteur : `send-dnu-message!` (`SysRtInterp`), deux passages, leurs arguments (nombre d'arguments, receveur 3), l'appelante `send-dnu!` et sa ligne. Retiré, plus rien n'est noté, et le seuil du JIT est rétabli.
- Refus : fonction inconnue, aide inlinée.
- Navigateur : pose, compte dans la ligne d'état, passages, retrait.

## Étape 9d (#309) : profil du runtime par fonction Smalltalk système

**Fait.**
- `st --profile-callgrind` profile la VM instruction par instruction. Une fonction d'un module du runtime y est maintenant nommée par son sélecteur, `SysRtInterp>>runFast (run-fast!)`.
  - `profile::system_names` lit, dans le texte du fichier `boot/Module` de l'information de débogage (le source du module), chaque en-tête `Module class >> sélecteur [` suivi de son pragma `<lisp: 'nom'>`.
- La CLI écrit ce source dans `FICHIER.sources/boot/Module.st` et met son chemin absolu dans le profil (`profile::run_callgrind_with`). `callgrind_annotate` montre le coût par ligne du source Smalltalk système, comme pour les méthodes du profil Smalltalk (`--st-profile`).
- La bibliothèque n'écrit rien (wasm) : les fichiers sont écrits par la CLI.

**Tests** :
- `profile_callgrind_profiles_the_lisp_runtime` : `SysRtInterp>>runFast (run-fast!)` dans le profil et dans l'annotation, dont le texte `SysRtInterp class >> runFast [` ; source écrit à côté du profil.
- Test unitaire `system_names_come_from_the_lisp_pragmas_of_the_module_sources` (une aide sans pragma n'a pas de nom).

## Étape 10a (#310) : les dernières grosses fonctions du runtime dans leurs modules

**Fait.** L'inventaire du code Lisp encore actif après l'étape 9 montre environ 99 000 instructions, dont 40 % pour le compilateur Smalltalk en Lisp (60-80), qui reste l'amorce. Les trois plus grosses fonctions hors du compilateur passent dans leurs modules :
- `run-prim4-in!` (11 180 instructions) dans `SysRtReflect` ;
- `run-prim2!` (4 577) dans `SysRtPrims` ;
- `lg-prim!` dans `SysRtNumbers`.

Elles restaient en Lisp parce que `Lisp call:` ne prenait que 4 arguments, ou à cause d'une forme `let` dans une condition. Cette forme est réécrite en Lisp par une aide, `global-class-of`.

Typage :
- les arguments objets des aides appelées sont déclarés `Oop` ;
- les entiers étiquetés gardés à travers un `gc-ensure!` sont relus depuis la pile ;
- l'adresse `db-base` passe par `as: 'Word'`.

Faits des points sûrs (`99-xsystemfacts.st`) refaits pour la nouvelle aide.

**Mesures** : `strings` +1,6 %, `dictionary` +2,0 %, `collection` et `identity` stables.

**Tests** : points fixes, `kernelunits`, suites `become`, `heapwalk`, `largeint`, `numbers` et `reshape` en local ; le reste par la CI.

## Étape 10b (#310) : l'écran texte dans son module

**Fait.** `run-prim5!` (4 067 instructions), `screen-text!`, `screen-text-skip!`, `screen-lines!` et `screen-render!` sont servies par `SysRtScreen`. Elles avaient été refusées parce que l'outil de traduction essayait chaque fonction seule : ses appels à une autre fonction du fichier passaient alors par `Lisp call:`, qui prend 6 arguments au plus. Traduites ensemble, ces fonctions s'appellent par `self`.

Typage :
- les cellules de l'écran sont des entiers étiquetés, donc des mots, et non des objets ;
- dans les primitives 154 et 255, les entiers gardés à travers un `gc-ensure!` sont relus depuis la pile.

**Mesures** : `desktop` 1 726 670 instructions par unité, +1,4 % sur la ligne de base.

**Aussi dans 10b** : ces fonctions étaient gardées en Lisp parce qu'elles prenaient l'adresse d'une fonction ou lisaient une structure. Le traducteur rend maintenant ces formes : `#sélecteur` pour une fonction du module, `Lisp addressOf:` pour une fonction du Lisp.
- `opst-start!`, `prof-key-add!` et `prof-data-array` dans `SysRtStats`.
- `db-encode!` dans `SysRtDbCodec`.
- `rt-measure!` dans `SysRtVerify`.
- `fuzz-st-cov-on!` dans `SysRtFuzz`.
- `vmw-serve-raw!` dans `SysRtWorld`.

Restent en Lisp, hors du compilateur et du chargement :
- celles des invariants (`prof-counting?`, `run-prim9!`, `stepping?`, `step-prim!`) ;
- `finish-return!` et `run!` ;
- les tables de primitives et les fonctions qui rangent des gestionnaires (`run-prim3!`, `run-prim6!`, `run-prim-dispatch!`, `st-retune!`) ;
- `op-h-jit` (appel par une adresse rangée dans une globale).

**Tests** :
- écran : lint, programmes `66-screen`, `91-highlight`, `93-sharedscreen`, bureau réel (`tests/tui.rs`) ;
- `--opstats` et `tests/profiler.rs` ; programmes `87-prof*`, suite `profil` ;
- programmes `89-domain`, `88-vatquota`, `88-vatretained-gc`, `24-heapwalks`, `62-db-codec`, `63-db-log`, `99-vmworld*` ;
- fuzz court (`--features fuzz`), points fixes.

## Étape 10c (#310) : tables de primitives et gestionnaires dans leurs modules

**Fait.** Ces fonctions passent dans `SysRtSched` :
- `st-retune!` : gestionnaires de la table des bytecodes ;
- `prim-dispatch-init!` : table des groupes de primitives, rangée par adresses `#runPrim…` et `Lisp addressOf:` ;
- `run-prim-dispatch!` : chemin de chaque primitive ;
- `run-prim3!` (3 936 instructions) et `run-prim6!`.

`op-h-jit` passe dans `SysRtJit`.

Deux formes Lisp sont réécrites par des aides, parce que le traducteur introduisait un temporaire au milieu d'une expression :
- `proc-allocated` : un `let` dans un argument ;
- `op-h-jit-run` : l'appel indirect `(call ip-jit)`, qui devient `fn value` sur un local.

Dans `op-h-jit`, le contexte `c` n'est gardé que pour une comparaison valable tant que `gc-moves` n'a pas changé : il est déclaré comme un mot.

Les petites `run-prim-group!`, `op-h-jit-run` et `op-h-jit` restent inlinées par le Lisp ; l'étape 10e s'en occupe.

**Mesures** (instructions par unité, écart à la ligne de base, cumulé depuis 8f) :

| Banc | Écart |
|---|---|
| `dictionary` | +2,1 % (+0,2 % pour 10c) |
| `strings` | +1,8 % |
| `fib` | +0,9 % |
| `numbers` | +0,4 % |
| `desktop` | +1,5 % |

**Tests** :
- lint, programmes `31-process*`, `59-step*`, `82-ports*`, `88-rpc*`, `88-vat*`, `89-vat*` ;
- suites des processus, des sémaphores et des capacités ;
- `31-*` sous `ST_JIT_THRESHOLD=1` ;
- points fixes, `tests/shell.rs`.

## Étape 10d (#310) : les fonctions des invariants dans leurs modules

**Fait.** Le traducteur ne refuse plus une lecture d'invariant (`inv-no-profiler`, `inv-no-stepping`). Il génère dans le module une fonction `<inline> <invariant: 'inv-…'>` qui rend 1, pliée tant que l'invariant tient. `SysCompiler` en connaît les dépendants, que `RuntimeInvariant>>break:` remet sur leur Lisp d'origine à la rupture.

Fonctions concernées :
- `step-prim!` et `stepping?` dans `SysRtSched` ;
- `run-prim9!` et `prof-counting?` dans `SysRtStats`.

`SysRuntime invariantDependents` est complétée. `stepping?` rend le processus suivi comme un mot : il ne sert qu'à un test de vérité. Les deux prédicats restent inlinés par le Lisp (étape 10e).

**Tests** :
- `SysLispTest>>testInvariantBecomesAnInvariantFunction`, qui remplace le cas de refus de `testRefusals` ;
- suites `runtimeinvariants`, `syslisp` et `profil` ; programmes `87-prof*`, `59-step*`, `99-debug*` ;
- `tests/profiler.rs`, points fixes, lint.

**Délai d'un test.** Depuis 10a, `SysRtReflect` contient `run-prim4-in!`, et son chargement par `testRuntimeReflectAgreesWithTheLisp` prend ≈ 8 s en natif. Le délai du test passe à une heure virtuelle, comme `testRuntimeModulesSwitch` en 8f. La correction est faite dans 10a.

## Étape 10e, première partie (#310) : le prélude du langage Lisp dans un module

**Fait.** Nouveau module `SysRtBase`. Il traduit 56 des 58 fonctions de `src/lang/stdlib.lisp`, le prélude du langage Lisp : vecteurs, tampons de chaînes, tables de hachage, allocation dans l'arène. Il n'a aucun problème de types.

Le traducteur sait maintenant écrire `(sizeof structure)`, rendu comme un littéral : la taille de la structure du Lisp (`vec`, `sbuf`, `htab`).

Comme les autres fonctions inlinables, la plupart restent servies par le Lisp tant que des appelants Lisp les inlinent ; `vec-push!` est déjà servie par le module.

**Inclusion.** Un programme qui nomme `SysRtBase` l'inclut (`SysProgram>>include:`, `SysAnalyzer class >> analyze:`) :
- ses fonctions sont connues pour les appels, l'inlining et les types, mais ni réanalysées ni compilées avec lui ;
- une petite fonction est inlinée (`vecGet:i:` devient deux `load`), les autres sont appelées par leur nom Lisp (servies par l'objet de `SysRtBase`) ;
- un appel à une fonction incluse est typé comme le `Lisp call:` qu'il remplace (arguments non contrôlés, résultat `Oop` pour les noms de `lispOop`) : le prélude ne connaît que des mots, et les modules lui passent des objets ; affiner ses types reste à faire ;
- le compilateur garde l'analyse de `SysRtBase` (≈ 1,5 s, 580 Ko) pour tous les modules qu'il charge, et ne retient que ses propres modules (`ownModules`) ;
- le texte d'une fonction incluse se lit dans son propre source (empreintes : `SysProgram>>sourceOfFunction:`) ; les miroirs, les points d'arrêt et la mise à jour du runtime analysent le programme complet.

747 appels `Lisp call:` vers le prélude, dans 17 modules, sont devenus des appels directs `SysRtBase sélecteur…`. L'objet grandit de 25 Ko (code inliné). Les bancs ne bougent pas : leurs chemins chauds passent encore par le Lisp inliné.

**Tests** :
- `SysLispTest>>testSizeofIsALiteral`, `testBaseModuleIsIncluded` ; `testRuntimeModulesSwitch` avec le nouveau module ;
- suites `syslisp`, `kernelunits`, `lispmirror` et `runtimebrowser` ;
- programmes `44-lisp*`, `62-db-codec`, `66-screen`, `10-*` ;
- `tests/lisptest.rs`, points fixes, lint.

## Étape 10f-1 (#310) : émetteur direct du JIT des méthodes

**Ce que le JIT des méthodes rapporte.** Instructions de la VM par unité de banc, selon le seuil du JIT des méthodes (`--st-jit`). Sans JIT, chaque méthode est interprétée. Au seuil par défaut (10 000), le JIT traduit les méthodes chaudes. Au seuil 1, il traduit presque tout dès la première entrée (régime établi, optimiseur coupé).

| banc | sans JIT | défaut | régime établi |
|---|---|---|---|
| fib | 2 066 | 2 066 | 1 666 |
| strings | 6 546 | 5 407 | 4 840 |
| dictionary | 20 737 | 12 803 | 11 591 |
| collection | 3 533 | 2 830 | 1 863 |
| numbers | 44 101 | 42 178 | 30 522 |
| loop | 575 | 322 | 65 |
| blocks | 2 408 | 2 408 | 1 746 |

Le JIT compte : jusqu'à 9 fois moins d'instructions sur `loop`, de 1,2 à 1,9 fois moins ailleurs. Son dernier lien avec le compilateur Lisp de la VM (op 66, `lang::incremental`) est la traduction elle-même. C'est ce lien que cette étape commence à défaire.

**Fait.** Nouveau module `SysRtAsm` dans le runtime. Il prend le texte d'une traduction, tel que `SysRtJit` l'écrit :
- il le lit ;
- il le plie (pliage des constantes) ;
- il l'assemble, et l'ajoute au code de la VM par `CODE_APPEND` (op 64), sans passer par le service de compilation.

Ce texte est une seule fonction `stjit-fN`, écrite dans un petit sous-ensemble fixe : `let`, `set!`, `if`, `cond`, `while`, `begin`, `return`, `and`, `or`, `not`, opérations binaires, `+?`, `load` et `store`, `sti` et `cli`, `irq-wanted`, une vingtaine de globales et dix-huit fonctions du runtime.

Pour une unité de ligne 0, le service ne fait ni inlining ni pliage des globales, seulement le pliage des constantes. L'émetteur reprend les règles de `src/lang/lc` (`20-analyze`, `30-opt`, `40-codegen`) pour ce sous-ensemble. Il donne donc le même code, octet pour octet, que le service : c'est l'oracle.

**Le texte reste la forme intermédiaire du JIT.** Le générateur écrit ses formes par morceaux : une parenthèse ouverte par un émetteur est souvent fermée par un autre. Lire ce texte permet de changer la voie sans réécrire les 63 émetteurs du générateur.

**Détails de l'émetteur** :
- une table des symboles à adressage ouvert sert à la fois aux mots des formes, aux fonctions, aux globales et aux locaux ; une liaison locale masque l'entrée et la remet à la sortie de sa portée ;
- les nœuds, les listes et le code vont dans une arène à pointeur qui avance, prise dans l'arène ouverte (`region-enter!`) ;
- une forme ou un nom inconnus rendent -1, et la méthode passe alors par le service.

**Voies** (`stjit-emit`, `st/31-stjit.lisp` ; dans les harnais, `ST_JIT_EMIT`) :
- 0 : le service, comme avant (voie par défaut) ;
- 1 : l'émetteur direct ;
- 2 : les deux, et la traduction du service est relue (`CODE_READ`) et comparée à celle de l'émetteur (`stjit-asm-diffs`, `stjit-asm-refused`) ;
- 3 : comme 2, mais le premier écart arrête tout (texte écrit, trap 9). Le job `jit` de la CI tourne dans cette voie, au seuil 1.

La comparaison est cachée du temps virtuel et des budgets (`CLOCK_HIDE`).

**Écarts trouvés en chemin** :
- `Lisp addressOf:` rend maintenant aussi l'adresse de la cellule d'une globale, pour la table de l'émetteur. Ses noms sont relevés comme fonctions et comme globales par le parcours d'un module.
- Les deux points d'entrée sont appelés par leur nom Lisp (`stjit-asm-unit`, `stjit-asm-check`), parce que chaque module est compilé à part. Leurs amorces Lisp contiennent un `return` : sans lui, elles seraient inlinables, et le lien de l'objet de l'amorçage les garderait en Lisp au lieu de les remplacer.

**Mesures** :
- Au seuil 1, sur les bancs `collection`, `dictionary`, `strings`, `numbers`, `blocks`, `fib`, `loop`, `identity`, `accessors`, `ocollection`, `sheet` et `grammar`, puis avec l'optimiseur adaptatif à 1 : aucun écart, aucun texte refusé.
- Une traduction coûte environ 300 000 instructions de la VM à l'émetteur, dont les trois quarts pour la lecture du texte. Le générateur coûte bien moins, parce qu'il copie surtout des morceaux littéraux. Le service, lui, ne comptait qu'une instruction.
- En voie 1 au seuil par défaut, `loop` prend 1,6 million d'instructions de plus, et `numbers` 1,9 million (avant les optimisations de la lecture). La voie par défaut reste donc celle du service.

**Suite.** Le générateur construira les nœuds lui-même, sans passer par le texte. La voie directe deviendra alors la voie par défaut, et les bancs seront mis à jour.

**Tests** :
- programme `tests/stl/43-stjit-asm.st` (voie directe au seuil 1, aucun texte refusé) ;
- famille `43-` et programmes `85-` (optimiseur à 1) en voie 3 ;
- suites `kernelunits` et `inventory` ; lint ; `SysLispTest` avec le nouveau module.

## Étape 10f-2 (#310) : émetteur direct par défaut, flot de jetons

**Fait.** La voie directe est maintenant la voie par défaut (`stjit-emit` à 1 ; harnais : `ST_JIT_EMIT` à 1). Un texte refusé par l'émetteur passe encore par le service, mais aucun ne l'a été dans les mesures ni dans les programmes en voie 3.

**Flot de jetons.** L'émetteur ne relit plus le texte. Le générateur l'écrit toujours par fragments (`sj:`, `sjn:`), et `SysRtAsm` reçoit en même temps un flot de jetons : `(`, `)`, case de la table des symboles, entier, nom hors de la table.
- Chaque fragment littéral est découpé une seule fois. Le découpage est gardé en cache, à correspondance directe par l'adresse du fragment, et son texte est comparé à chaque usage.
- Un nombre (`sjn:`) et les bouts de nom collés de part et d'autre d'un fragment (`y` puis 3 donnent `y3`) se recollent dans un petit tampon, puis deviennent un jeton.
- Les noms des fragments et des locaux entrent dans la table et n'en sortent plus (texte copié). Leur nombre est borné : les fragments du générateur et les noms de locaux. Une liaison locale ne fait que changer la valeur de la case et la remettre.
- Le point de retour du générateur (boucle structurée abandonnée, `sjSloop`) note aussi la position du flot (`stjit-asm-mark` et `stjit-asm-rewind`).
- `sj!` et `sjn!` sont assez petites pour que le Lisp les inline : elles restent donc en Lisp au lien de l'objet, et le code du module les appelle par leur nom. Les crochets du flot sont dans les deux versions. Le JIT en mode Lisp ouvre le flot coupé (`stjit-asm-begin 0`).
- Les sauts sont notés à l'émission et résolus à la fin, sans reparcourir le code.

**Mesures.** Comparaison des deux voies au seuil 1, sur `w1`, `collection`, `dictionary`, `strings`, `blocks`, `numbers` et `loop`, puis avec l'optimiseur à 1 sur `numbers` et `ocollection` : aucun écart, aucun texte refusé.

Bancs (instructions par unité, `bench/run.sh`) :

| banc | service | voie directe |
|---|---|---|
| loop | 322 | 345 |
| numbers | 41 993 | 42 837 |
| ocollection | 1 556 | 1 614 |

Les autres bancs mesurés ne bougent pas : leurs méthodes n'atteignent pas le seuil du JIT pendant le banc.

L'écart n'est pas un ralentissement. C'est la traduction, désormais comptée : l'op 66 la faisait en une instruction, sans facturer le travail du compilateur Rust. Une traduction coûte environ 350 000 instructions, presque toutes dans le pliage, les nœuds et l'assemblage, car un banc court ne traduit qu'une ou deux méthodes et le cache est froid.

En cycles réels (`perf stat -r 5`, cœur fixé), les deux voies se valent :

| banc | écart |
|---|---|
| loop | −0,8 % |
| numbers | −7 % |
| ocollection | +0,2 % |

La ligne de base des bancs est réécrite pour cette raison, d'après les mesures de la CI. `pixels` y monte aussi (+7,4 %) pour la même raison.

**Programmes sensibles au rythme.** Une traduction compte maintenant des millisecondes virtuelles (environ 4 ms pour une méthode moyenne, davantage pour un grand do-it traduit au milieu d'une boucle). Cinq tests supposaient qu'elle ne coûtait rien et sont réécrits sans changer ce qu'ils vérifient :
- `72-billed` : les copies mesurées sont dans des méthodes appelées une fois à blanc, traduites avant la mesure ;
- `30-process-transcript` : le processus forké attend que la capture soit finie (sémaphore), au lieu de 5 ms ;
- `89-reflector` : tops du réflecteur à 500 ms (aucun ne tombe entre deux connexions), et seuls les tops postérieurs au dernier message sont comparés à son heure ;
- `73-delay` : échéances des trois processus espacées de 200 ms (10, 30 et 50 ms : les traductions des blocs au seuil 1 inversaient l'ordre) ;
- `optimizertypes` (`instructionsOf:`) : le coût de la mesure est pris au troisième tour ; au premier, sous la variante de l'optimiseur au seuil 1, les traductions du chemin de `Lisp evaluate:` le gonflaient (mesure « avant » négative).

**Traduction hors du temps virtuel.** Après le rebasage sur #379, trois autres tests de rythme ont échoué sous la variante de l'optimiseur (`date`, `88-vatextensions`, `88-vathostile`). Plutôt que de les réécrire un par un, l'appel de l'émetteur direct (voie 1) est encadré par `CLOCK_HIDE` (op 89) : comme le service, qui ne facturait rien, une traduction n'entame plus le temps virtuel, les tranches ni les budgets des conteneurs ; ses instructions restent comptées, donc les bancs ne changent pas (loop 345). Les réécritures précédentes restent : elles ne dépendent plus du coût d'une traduction.

**`syslisp` en parts.** Depuis #379, la suite est coupée en six parts ; la part 1 enchaîne les tests qui compilent beaucoup de modules (Corpus, RuntimeCore, RuntimeModulesSwitch, RuntimeScreen) et, avec le module de l'assembleur en plus, un grand objet ne trouvait plus de place dans le tas de 64 Mo. `SysLispTest>>tearDown` fait une collecte complète entre deux tests ; `testModulesReplaceEachFunctionOnce`, qui analyse les sources de tous les modules, a le délai des autres tests lourds (plus de 120 s virtuelles sous les petits pas du GC).

**Tests** :
- programmes `43-*`, `4*` et `6*` en voie 3 au seuil 1 (le tampon des noms hors de la table débordait à la première traduction d'une grande méthode dans un conteneur : il s'étend maintenant par morceaux) ;
- lint ;
- le reste passe à la CI.

## Étape 10f-3 (#310) : traduction sans texte ni service

**Fait.** Le JIT des méthodes ne passe plus par le service de compilation de la VM (op 66) ni par un texte :
- le générateur (`sj:`, `sjn:` et leur Lisp, qui sert encore les petites fonctions du générateur) ne nourrit que le flot de jetons de `SysRtAsm` ; `stjit-buf` n'est plus écrit par le module ;
- la traduction est toujours celle de l'émetteur direct (`stjit-asm-run`) ; un texte qu'il refuse laisse la méthode à l'interpréteur (`stjit-fail!`, compté dans `stjit-asm-refused`) au lieu de passer par le service ;
- le texte n'est gardé, par `SysRtAsm` lui-même (`Txt`, `stjit-asm-text`), que pour la vérification (voies 2 et 3) et la mise au point (`stjit-dump`) ; le point de retour du générateur (`stjit-asm-mark`) note alors aussi la longueur du texte ;
- en voie 2 ou 3, la traduction du service est faite en plus sur ce texte, sous `CLOCK_HIDE`, et comparée à celle de l'émetteur direct (`stjit-asm-verify`) : l'oracle du job `jit` de la CI reste entier. `stjit-unit!` (seul appel à l'op 66) ne sert plus qu'à cela et au `stjit-compile!` en Lisp de l'amorce ; ses tampons (`stjit-args`, `stjit-strs`) sont faits à son premier appel ;
- le `stjit-compile!` en Lisp de l'amorce garde son texte (`stjit-text`, posée le temps de son générateur) et le service.

**Écart avec le plan.** Le générateur ne construit pas les nœuds lui-même : il garde ses fragments, découpés une fois en jetons (10f-2). La lecture des jetons reste ; seuls le texte et le service disparaissent du chemin ordinaire.

**Piège.** Les petites fonctions du générateur (`sj!`, `sjn!`, `sj-flush1!`, `sj-flush!` et une cinquantaine d'autres) restent servies par leur Lisp au lien de l'objet, et `stjit-unit!` aussi : un tampon que le module ne fait plus doit l'être aussi dans le Lisp (sinon le Lisp écrit au tampon d'adresse 0 et abîme la mémoire basse, `mfree-heads` d'abord). Les nouvelles amorces ont des noms neufs (`stjit-asm-run`, `stjit-asm-verify`) : l'objet en place, qui appelle les anciennes avec d'autres arités, se relie encore pendant la régénération.

**Temps virtuel.** L'appel de l'émetteur direct (`stjit-asm-run`) reste sous `CLOCK_HIDE`, comme en 10f-2 : une traduction n'entame ni le temps virtuel, ni les tranches, ni les budgets ; ses instructions restent comptées.

**CI.** Deux échecs sans rapport avec le JIT. `88-vatprocess` attendait la fin d'un processus interrompu par un seul `Processor yield` : c'est maintenant une boucle bornée. Le fuzz `ics`, dont l'exploration dépend de la disposition du code, a trouvé un défaut ancien : l'UID d'un événement, échappé à l'écriture, n'était pas déséchappé à la lecture, et chaque réécriture doublait les `\`. Il est corrigé dans `ICalendar`, avec un test dans `fuzzregressions`. L'entrée de `dbindex` qui dépassait 200 millions d'instructions n'en coûte que 79 millions rejouée seule ; elle ne se reproduit plus.

**Bancs** (instructions par unité, `bench/run.sh`, 10f-2 à la CI → 10f-3) : loop 345 → 343, numbers 42 692 → 42 642, ocollection 1 611 → 1 648 (aucun texte refusé, aucun échec : l'optimiseur adaptatif du banc réagit à un rythme différent ; sous le seuil de 3 %).

**Tests** :
- programmes `43-stjit-asm`, `15-gcsteps`, `60-datareg`, `87-profiler`, `37-karatsuba`, `99-vmworld`, `89-replica`, `72-billed`, `30-process-transcript`, `89-reflector` en voie 3 au seuil 1 ;
- `43-stjit-asm` par défaut ;
- lint ;
- le reste passe à la CI.

## Étape 10g-1 : évaluer, appeler et écrire sans compiler de Lisp

Découpage de 10g sur #310 (commentaire 7956808385) : 10g-1 évaluation et appels du noyau, 10g-2 sondes, 10g-3 `RuntimeUpdate` sous sa forme Lisp, 10g-4 tests.

**Fait.**
- `SysCompiler evaluate: corps` : le corps d'une méthode du dialecte, compilé en une unité courte (module `SysDoIt`, redéfini à chaque fois) dont l'initialisation appelle `SysDoIt doIt` ; la requête 27 du miroir rend déjà la valeur de l'initialisation. Ni le Lisp ni le service de compilation de la VM.
- Requêtes 28 et 29 du miroir (`lm-query`, module `SysRtMisc`) : `Lisp swapGlobal: nom with: n` écrit une globale nommée et rend l'ancienne valeur (refusé pour une globale inconnue, pliée ou cachée) ; `Lisp call: nom with: args` appelle une fonction du runtime avec 0 à 4 `SmallInteger` (refusé pour une fonction inconnue ou d'une autre arité). Aucune primitive nouvelle : la primitive du miroir (245) fait déjà ces services.
- Noyau : `run-retune!` (sondes, mises à jour validées), `heap-verify` (fuzz, expression rejouée dans un enfant par `RuntimeUpdate`), `fuzz-st-cov-on!`, `dbg-line-at` (outils du runtime) passent par `call:with:` ; `SysUnit>>install` coupe le JIT par `swapGlobal:with:`.

**Mesures.** Une évaluation par `SysCompiler evaluate:` coûte environ 13 millions d'instructions : analyse 2,4 M, types 6,7 M, compilation 2,6 M, installation 1,4 M. Le service en coûtait 40 000. D'où `call:with:` pour les simples appels, qui ne compile rien. Une première version de `install` qui lisait la globale par `globalNamed:` refaisait la table des 1 085 globales à chaque installation (10,8 M) : la requête 28 cherche par le nom dans le runtime.

**Tests** : `SysCompileTest` (`testEvaluate`, `testCallByName`, `testSwapGlobal`), `kernelunits`, `inventory`, `lispprobes`, `runtimebrowser`, `fuzzregressions`.

## Étape 10g-2 : sondes dans le dialecte

**Fait.**
- Le code d'une sonde `RuntimeProbe` s'écrit dans le dialecte du runtime : champs et filtres sont des expressions du dialecte (`Memory at: obj + 8` pour un oid, `Lisp call: 'probe-refusal' with: ctx with: meta`…) au lieu de formes Lisp (`probeCode` remplace `lispCode`).
- Poser une sonde compile, par `SysCompiler`, un module par point (`SysProbeGcMove`, `SysProbeLookupMiss`, `SysProbeContextRefused`) : une fonction aux paramètres du point, avec le code de toutes les sondes posées sur lui. L'entrée du point (`probe-gc-move!`…) devient un saut vers cette fonction.
- Retirer la dernière sonde d'un point remet l'instruction d'origine de son entrée : même code, mêmes comptes d'instructions qu'avant la pose.
- Requêtes 30 et 31 du miroir (`SysRtMisc`) : `LispEnvironment instructionAt:` lit une instruction du code de la VM (`CODE_READ`), `instructionAt:put:` l'écrit (`CODE_PATCH`, qui jette le code natif). Aucune primitive nouvelle.

**Pourquoi un saut à l'entrée.** Une unité de `SysCompiler` nomme ses fonctions `Module>>sélecteur`. Le renvoi d'un nom Lisp vers elles (`forward:`, `RuntimeBreakpoint`) se fait encore par un texte Lisp compilé. Les trois points de sonde sont appelés, jamais inlinés : les modules de l'objet de l'amorçage les appellent par leur nom (`testProbePointsAreCalledByTheModules`). Changer leur première instruction suffit donc, comme le faisait déjà le service pour l'ancienne entrée d'une fonction redéfinie.

**Mesures** (une pose et un retrait d'une sonde sur `#lookupMiss`) : la pose coûte 50,5 millions d'instructions, contre 6,9 millions par le service Lisp. Le détail : analyse 14,5 M, types 10,5 M, le reste à la compilation et à l'installation. L'analyseur coûte 2,6 M pour un module vide et 1 à 4 M par expression : c'est le coût ordinaire de `SysCompiler`, pas celui des sondes. La pose prend environ 0,1 s de temps réel. Le retrait coûte 0,43 M, contre 0,29 M.

**Reste pour 10g-3.** `RuntimeBreakpoint` et `forward:` (mise à jour par module, `SysRuntimePatch`) posent encore un renvoi ou une enveloppe en texte Lisp sur le nom de la fonction. Ils passeront au même saut d'entrée.

**Tests** :
- `RuntimeProbeTest` : `testRemoveRestoresThePoint` compare l'instruction d'entrée ; nouveaux `testProbeCode` et `testInstructionAt` ;
- `kernelunits`, `inventory`, `runtimebrowser`, `syscompile`.

## Étape 10g-3 : mises à jour du runtime sans Lisp

**Fait.**
- `RuntimeUpdate` perd sa forme Lisp (`named:lisp:`, `unitSource`). Trois formes restent :
  - une méthode d'un module (`module:method:`, `SysRuntimePatch`) ;
  - un transfert de l'état d'un service, écrit dans le dialecte et exécuté une fois par `SysCompiler evaluate:` (`named:transfer:`) ;
  - des invariants rompus (`breaking:`, par `RuntimeInvariant break:`).
- `SysCompiler forward:entry:` : l'entrée du nom Lisp d'une fonction mise à jour devient un saut vers sa nouvelle version (`instructionAt:put:`). Il n'y a plus de renvoi en texte Lisp. Une fonction servie par l'objet de l'amorçage n'est inlinée par aucun Lisp ; une fonction encore servie par son Lisp et inlinée ailleurs est refusée, car ses copies garderaient l'ancien corps. `RuntimeFunctionMirror>>state` reconnaît ce saut (`#patched`).
- `RuntimeBreakpoint` : l'enveloppe est un module du dialecte (`SysBreakpointN`). Elle note les trois premiers arguments et l'appelante (`dbg-caller-ip` de `Memory framePointer` : le cadre reste celui de l'appel du nom Lisp, dont l'entrée saute à l'enveloppe), puis appelle la version compilée. Au retrait, l'entrée saute de nouveau à cette version.
- Changements préparés : `methodCacheSize:` et sa mutation deviennent des transferts dans le dialecte. `mutatedContextRecycling` et `fatalLookup` deviennent des méthodes de module (`do-return!` sans le test d'échappement, `lookup` qui rend 0). Le test des invariants valide `breaking: #(#noProfiler #noStepping)`.

**Retiré.** `contextFreeLists:` et son test. Depuis l'étape 8h, le nombre de listes libres est une constante du module `SysRtInterp` (`ctxFreeMax`), pliée dans `do-return!` et l'allocation des contextes. La globale `ctx-free-max` n'est plus lue que par du Lisp qui la plie (`ctx-free-clear!`, `main`). Le dialecte refuse de l'écrire, et l'écrire ne changeait déjà plus le code qui sert le runtime.

**Reste en Lisp jusqu'en 10i.** `RuntimeInvariant break:` écrit encore la globale de l'invariant par une unité Lisp : le service recompile les fonctions Lisp qui l'avaient pliée. `use: #lisp` / `#smalltalk` (coexistence par module) passe aussi par du Lisp. Les deux partent avec le langage.

**Tests** :
- `RuntimeUpdateTest` : `testACompileErrorIsRefused` (un transfert qui ne compile pas, refusé dans l'enfant) et `testTransferAndArguments` remplacent `testALispErrorIsRefused` et `testUnitSourceAndArguments` ;
- `runtimepatch`, `runtimebrowser` : l'entrée du nom Lisp saute à la nouvelle version (`state` vaut `#patched`), au lieu d'un texte de renvoi ;
- `runtimeinvariants` (`breaking:`), `kernelunits`, `inventory`, `lispprobes`.

**CI.** Le fuzz `dbindex` (campagne courte) a signalé une « boucle » au-delà de 200 millions d'instructions, que l'entrée minimisée ne refait ni seule ni répétée. Une entrée de cette cible coûte ≈ 137 millions d'instructions, autant sur master. Le budget laissait trop peu de marge pour une étape du GC de l'ancien tas comptée à l'entrée en cours : il passe à 400 millions pour cette cible.

## Étape 10g-4 : tests sans Lisp évalué

**Fait.**
- Les programmes et suites qui évaluaient du Lisp comme outil passent aux services du miroir :
  - `heap-verify`, `instr-count`, `mc-flush!`, `gc-start-cycle!`, `fl-largest` et `array-new` par `Lisp call:with:` ;
  - les globales lues (`opt-deopts`, `gc-phase`, `perm-hi`, `stjit-threshold`) par `globalNamed:` ;
  - les globales écrites (`stjit-threshold`, `stjit-emit`) par `swapGlobal:with:` ;
  - la table des groupes de primitives par `Lisp read:` ;
  - l'arrêt fatal voulu (`remoteapp`, `tui`) par `Lisp call: 'st-fatal!' with: 9`.
- `SysCompileTest` : les comparaisons avec les fonctions Lisp d'origine (Unicode, cache des méthodes, contextes, barrière) sont des corps du dialecte exécutés par `SysCompiler evaluate:`, qui appellent les deux versions par leur nom. Les comptes d'instructions sont mesurés dans le dialecte (op 74). Le test de redéfinition vérifie que l'ancienne entrée est un saut vers la nouvelle (`instructionAt:`).

**Écart avec le plan.** `syslisp.st` et `SysLispOracle` restent en Lisp. Tous leurs usages comparent une fonction Lisp d'origine, définie ou rappelée par `self lisp:`, à sa traduction dans le dialecte. Ils n'ont plus d'objet sans le Lisp et partiront avec lui en 10i, comme `44-lisp-*` et `tests/extensions.rs` (extensions Lisp).

**Tests** : les 15 programmes touchés, `syscompile`, `optimizer*`, `deoptimization`, `primgroups`, `remoteapp`, `runtimepatch`, `runtimebrowser`, et le test `tui` `an_application_whose_vm_dies_can_be_relaunched`.

## Étape 10h-1 : régénération auto-hébergée de l'objet du noyau

**Constat.** Le système démarré sur les objets en place, sans `ST_BOOT_LISP`, produit déjà le même `kernel.stobj` que l'étage 0, octet pour octet, en 20 s au lieu de 96 s. C'est vrai aussi quand un fichier du noyau change, compilateur compris : vérifié avec une méthode ajoutée à `StCompiler`, les deux textes sont identiques. Au démarrage, le chargeur prend l'objet et recompile par `StLoader` les fichiers changés. `KernelObject text` recompile ensuite chaque fichier contre ce noyau, avec le compilateur rechargé.

**Fait.**
- `st/boot/regen.sh` fait l'objet du noyau par ce système.
- L'étage 0 ne sert plus que de recours : `--stage0`, ou automatiquement quand le système ne démarre plus sur l'objet en place (bytecodes ou disposition changés). Il partira en 10h-5.
- L'objet du runtime était déjà fait par le système démarré sur le nouvel objet du noyau, sauf l'objet de transition (`ST_BOOT_RELINK`), qui partira avec le lieur Rust (10h-4).

**Tests** : `kernel_object_is_remade_by_the_system_on_its_objects` (`tests/smalltalk.rs`) ajoute une méthode à `84-stcompiler.st`. Au démarrage, la méthode est recompilée. Sa section dans l'objet porte la nouvelle source (taille) et la méthode. La section d'un autre fichier ne change pas. `st/boot/regen.sh` laisse les deux objets inchangés. `kernel_object_is_a_fixed_point` reste le point fixe.

## Étape 10h-2 : ce que l'objet appelle sans le définir

**Avant.** L'objet de l'amorçage appelait par leur nom 84 fonctions qu'il ne définissait pas. Un lieur sans Lisp ne pourrait pas les résoudre.

**Fait.**
- Nouveau module `SysRtDebug` : les 41 fonctions de `src/lang/debug.lisp` qui lisent les métadonnées de débogage du code de la VM. Il couvre les fonctions, les lignes, les sources, les globales, les structures, le désassemblage et les piles d'appels, dont se servent les miroirs du runtime (`lm-*`). Le traducteur les écrit sans refus ni problème de types.
- Petites fonctions placées dans le module de leurs appelants :
  - `SysRtVerify` : `meth-lit`, `op-delta`, `op-kind`, `op-length`, `op-name` ;
  - `SysRtObject` : `find-class`, `oop-class` (appelée par son adresse depuis la table du JIT des méthodes) ;
  - `SysRtBase` : `sb-reset!`, `digit-value`, `digit?`, `upper?`, `lower?` ;
  - `SysRtImage` : `sb-oop!` ; `SysRtWorld` : `boot-int`, `boot-item` ;
  - `SysRtKernel` : `cat-note!`, `load-error!`, `load-error-out!` ;
  - `SysRtInterp` : `run!`, `finish-return!`.
- Les trois points de sonde (`probe-gc-move!`, `probe-lookup-miss!`, `probe-context-refused!`) sont dans leurs modules, `<noinline>` : une sonde change leur entrée en saut.
- 48 appels `Lisp call:` vers une aide typée (`meth-code`, `meth-lits`, `oop-class`, `young?`, `fwd-replaced?`…) deviennent l'aide du module, que `SysCompiler` inline.
- `run!` relit le résultat de sa boucle par `takeRunResult` (`<noinline>`). `finish-return!` l'écrit juste avant d'arrêter la boucle, sans point sûr entre les deux ; en Lisp, c'est une déclaration `gc-transient`. Relu dans `run!`, le vérificateur des types le tiendrait pour périmé après `run-fast!`.

Comme avant, une petite fonction que le Lisp inlinerait reste servie par le Lisp tant que des appelants Lisp existent. L'objet en garde sa version, que prendra le lieur.

**Restent hors de l'objet** (40 noms) :
- le compilateur Smalltalk en Lisp, que seul l'étage 0 appelle (`parse-*`, `compile-method!`, `asm-*`, `class-define!`…) : 10h-3 ;
- les fonctions du langage Lisp lui-même (sessions et traces du débogueur Lisp, `dbg-compile-at!`, `lc-use!`) : avec lui ;
- `lm-sys-install` et `lm-sys-env`, qui installent les unités de `SysCompiler`. Elles lisent la disposition de la mémoire (`spare-base`), une intrinsèque du compilateur Lisp que le dialecte n'a pas encore : avec les globales (10h-4).

**Mesures** : `compile` et `stcompile` −2,2 % (aides inlinées dans `SysRtVerify`) ; `blocks`, `gc`, `collection`, `fib` inchangés.

**Tests** : points fixes des deux objets, lint, suites `syslisp` (bascule de chaque module, `SysRtDebug` compris), `syscompile`, `kernelunits`, `inventory`, `lispprobes`, `runtimebrowser`, `runtimeupdate`, `runtimeinvariants`, `runtimepatch`, `profil` ; programmes `44-lisp*`, `59-step*`, `87-prof*`, `82-debugger*`, `30-process*`, `43-stjit*`, `10-*`.

## Étape 10h-3 : le runtime sur ses objets sans le compilateur Smalltalk écrit en Lisp

**Avant.** Le compilateur écrit en Lisp (`60-lexer`, `62-parser`, `70-codegen`, `80-loader`) servait encore hors de l'étage 0, par trois chemins :
- au chargement de l'objet du noyau, tout ce qui se compilait avant la fin du chargement : les grammaires (`MetaGrammar`, `RegexGrammar`, `TypeGrammar`), parce que `st-compiler` ne passait à 1 qu'après le dernier fichier ;
- le chargement d'un source dans une VM enfant (`vmw-load!`, `st-load!`) et l'évaluation dans une VM enfant sans `StCompiler` ;
- les primitives du compilateur Lisp (140, 143, 181, 182, 183, 200, 205 et 280), en repli des méthodes du noyau.

**Fait.**
- `Compiler usesSmalltalk` (prim 241 en lecture), que vérifie le repli des primitives du compilateur, répond vrai dès que le compilateur Smalltalk est chargé en entier (`StScanner`, de `84-stscanner.st`, le dernier de ses fichiers), même pendant le chargement du noyau. `st-compiler` ne change pas : il dit seulement quel chargeur prend les fichiers.
  Passer `st-compiler` à 1 dès ce moment ne marche pas pour un noyau chargé par ses sources (`st --kernel`, page web) : `StLoader` se sert de méthodes des fichiers suivants. La liaison de `StScanner` existe à nil avant la classe (référence en avant) : seule sa valeur compte.
- Les grammaires de la méta-grammaire et des expressions régulières se compilent dans un nouveau fichier du noyau, `84-syntaxes.st` (catégorie `Langages-Grammaires`), après le compilateur Smalltalk. Jusqu'ici, elles se compilaient dans `83-grammarmeta.st` et `84-regex.st`, avant lui.
- Dans les modules :
  - les primitives du compilateur Lisp échouent toujours, et leur repli passe par `StCompiler` ;
  - `Compiler primUseSmalltalk: false` est refusé ;
  - `st-load!` ne passe plus que par `StLoader`, et refuse sans lui (« no Smalltalk compiler in this kernel ») ;
  - l'évaluation dans une VM enfant sans `StCompiler` est refusée.
- Traduits dans leurs modules :
  - l'assembleur des méthodes (`asm-new`, `asm-op!`, `asm-lit!`, `asm-finish!`, `asm-reserve!`, `asm-pc`) dans `SysRtVerify` ; il construit les trampolines et les méthodes des primitives ;
  - la création des classes (`class-define!`, `class-add-ivars!`, `class-add-cvar!`, `class-cvar-own`, `class-grow!`…) dans `SysRtObject` ;
  - `st-run-method` dans `SysRtInterp` ;
  - `st-load-by-smalltalk!` dans `SysRtWorld` ;
  - `lx-digit-fits?` dans `SysRtReflect`.
- Retirés des modules, faute d'appelant : les fonctions qui lisaient les arbres du parseur Lisp (`command-*`, `parse-doit-source`).
- `st/boot/regen.sh` : quand le système sur l'objet du runtime en place ne démarre plus sur le nouvel objet du noyau, l'objet de transition est fait par l'étage 0, puis l'objet définitif par le système démarré sur lui. Ici, l'objet de l'étage 0 était déjà le point fixe.

L'objet de l'amorçage n'appelle plus aucune fonction du compilateur Lisp. Restent hors de lui :
- les fonctions du langage Lisp (sessions et traces du débogueur Lisp, `dbg-compile-at!`, `lc-use!`) ;
- `lm-sys-install` et `lm-sys-env`.

L'étage 0 garde son Lisp, compilateur compris.

**Tests** : points fixes des deux objets, `kernel_object_*`, `tests/bootstrap.rs` (noyau démarré par ses sources), suites `kernelunits`, `inventory`, `grammar`, `types`, `shell`, programmes `9*`, `83-*`, `84-*`, `88-vat*`, `54-outline*`.

## Étape 10h-4a : invariants sans unité Lisp

**Avant.** `RuntimeInvariant>>break:` compilait deux unités Lisp :
- `(set! inv-… 0)`, qui écrivait le fait ;
- la remise des fonctions des modules qui l'avaient plié sur leur Lisp d'origine (`SysRuntime restoreLispOf:`).

Le Lisp pliait la globale, parce qu'il ne l'écrivait jamais.

**Fait.**
- **Écriture du fait.** `invariant-break!` (17-invariants, et `SysRtStats>>invariantBreak:` dans l'objet) est le seul écrivain du fait. Le Lisp ne plie donc plus ces globales ; aucun chemin chaud n'est plus servi par lui.
- **Pli conditionnel.** `SysCompiler` plie à 1 la lecture `Lisp at: 'inv-…'` d'un invariant déclaré dans le module (`<invariant:>`), tant qu'il tient (`invariantFolded:`). Une fois le fait rompu, la lecture est compilée : toute compilation qui suit la rupture lit le drapeau (correctif de module, sonde…).
- **Corps des fonctions d'invariant.** Ils sont écrits comme leur Lisp. Exemple : `^(Lisp at: 'inv-no-stepping') ifTrue: [0] ifFalse: [(Lisp at: 'step-proc') as: 'Word']`, au lieu de `^0`.
- **Pli à travers l'inlining.** `constantOf:` plie une conditionnelle dont la condition est constante et dont la branche prise est une seule expression constante. Sans cela, les appelants inlinés gardaient un `push 0 ; jt`. Le code compilé des 1 759 fonctions de l'objet est identique à celui d'avant ; seule `invariant-break!` est nouvelle.
- **Versions désoptimisées dans l'objet.** Pour chaque module qui déclare un invariant, `writeObjectOf:named:on:` compile une seconde fois le module sans aucun pli (`assumeInvariantsBroken`). Il écrit les versions de ses dépendants sous le nom `nom@deopt` : 13 fonctions.
- **Nouveau `break:`.** Il écrit le fait, renvoie l'entrée de chaque dépendant vers sa version `@deopt` (un saut, `CODE_PATCH`), puis relance la boucle (`run-retune!`) : rien n'est compilé (`SysRuntime breakInvariant:index:dependents:`).
- **Pourquoi d'avance.** Une première version recompilait les modules à la rupture. Elle échouait de deux façons :
  - sur la page web, qui n'emporte pas les sources des modules ;
  - sous `ST_JIT_EMIT=3` : l'émetteur direct suivait le renvoi vers la nouvelle version, que le service ne connaissait pas sous ce nom.
  La rupture coûtait aussi plusieurs secondes : un tutoriel du profileur dépassait son délai.
- **Émetteur direct du JIT.** `SysRtAsm entry:` suivait le saut posé à l'entrée d'une fonction, pour appeler la nouvelle définition d'une fonction redéfinie à chaud, comme le fait le service. Il ne le suit plus que si la cible porte le même nom. Une version `@deopt`, une mise à jour du runtime ou une sonde sont des renvois que le service ne connaît pas : il appelle l'entrée, et l'émetteur direct fait maintenant de même (sinon, écart sous `ST_JIT_EMIT=3`).
- **Retiré.** `SysRuntime restoreLispOf:`, `brokenInvariantDependents`, et le filtre des dépendants rompus dans `use:for:`. Ce dernier est inutile maintenant que le code compilé respecte un fait rompu.

**Mesures.** Bancs `fib`, `blocks`, `collection`, `accessors`, `strings`, `dictionary` : dans les 3 % de la ligne de base (`collection` −7 %).

**Tests.**
- `runtimeinvariants` : la version recompilée d'`activate!`, celle où mène son entrée, appelle le profileur.
- Programmes `87-prof*`, `59-step*`, `82-debugger*` (le profileur et le pas à pas rompent leur invariant).
- `syslisp`, `runtimeupdate`, `lispprobes`, cliquets, lint, points fixes.

## Étape 10h-4b-1 : débogueur de programmes Lisp et tests Lisp retirés (contrat 5)

Le langage Lisp part (décision du 2026-12-20). Ses outils côté système partent avec lui, sans remplaçant : ils déboguaient et testaient des programmes Lisp, pas le runtime.

**Retiré.**
- **Sessions du débogueur Lisp.** `LispDebuggee`, `LispLocalDebuggee` et `LispRemoteDebuggee` (`lisp --debug-server`), la fenêtre `LispDebugger`, `LispSession` et l'outil « Mise au point Lisp ». Fichiers `99-lispdebug.st` et `99-lispsessions.st`.
- **Entrée de l'éditeur.** « Déboguer ce fichier Lisp ».
- **Tests Lisp.** `LispTest` et `LispTestRunner` (`99-xunitlisp.st`, `Lisp runTests:`), et la partie Lisp de Recette : fichier `.lisp`, aller au code, déboguer.
- **Primitives 247-249.** `lm-debug` en Lisp et dans `SysRtMisc`, les fonctions `dbg-session-*` de `debug.lisp`, et la globale `LispExecutable` posée par `st` et la page.
- **Ce qui reste.** Les ops `Sys` `DBG_OPEN`/`DBG_COMMAND`/`DBG_CLOSE` de la VM restent jusqu'au retrait de `src/lang` (10i).

**Contrat 5.** Les trois primitives sont déclarées retirées (`prim-retire!`) : le repli des méthodes d'une image de contrat 4 signale une erreur.

**Tests.**
- Supprimés : `tests/lispdebug.rs`, `tests/sunit/lisptests.st`, `tests/stl/44-lisp-debug.st`.
- `99-worldtool-ui` et `99-xunit-tool` perdent leur partie Lisp. `69-tools`, `93-menubar` et `99-appvat-probe` perdent l'entrée du lanceur ; les initiales des autres entrées sont inchangées.

## Étape 10h-4b-2 : compilation Lisp à chaud retirée (contrat 6)

Le runtime ne compile plus de Lisp à chaud. Tout ce qui le faisait côté système est retiré.

**Retiré.**
- **Évaluation.** `LispEnvironment>>evaluate:`, `load:named:` et `load:named:line:`, avec la note dans le journal des changements. La prim 246 (`lm-compile`, en Lisp et dans `SysRtMisc`) est déclarée retirée : contrat 6.
- **Traces et choix du compilateur.** Requêtes 19 à 23 de `lm-query` : `trace:verbose:`, `untrace:`, `traceCountOf:`, `resetTrace:`, `useLispCompiler:`.
- **LispBrowser en lecture seule.** Plus de Ctrl-S ni de trace : le runtime se change par ses modules (outil « Fonctions du runtime », `RuntimeUpdate`, sondes).
- **`st` et la page.** Les extensions `$HOME/.st/extensions/*.lisp`, la globale `LispExtensionFiles` et l'option `--lisp-compiler` de `st` partent. Le compilateur Lisp écrit en Lisp (`src/lang/lc`) n'est plus embarqué dans le programme de `st` ni dans celui de la page ; `lm-sys-install` a son propre `lm-sb-word!`.
- **Coexistence.** `SysCompiler>>use:for:` (réglage par module), `modeOf:` et les renvois Lisp, `SysRuntime install`, l'oracle `SysLispOracle`. `checkForwarding:` passe dans `99-xsystemzupdate.st`, qui s'en sert pour `forward:entry:`.

**Tests.**
- Supprimés : `44-lisp-compile`, `44-lisp-compile-lc`, `44-lisp-live`, et le test des extensions Lisp (`tests/extensions.rs`).
- `syslisp.st` perd tous les tests qui comparaient un module à sa source Lisp recompilée à chaud (oracle, coexistence, charges `…AgreesWithTheLisp`). Restent 14 tests : lecture, traduction, compilation des modules, codec de la base objet, dépendants des invariants. Sa ligne de `tests/shard-times.txt` n'est plus coupée en six.
- Les tests du langage Lisp lui-même (`lc.rs`, `lisptest.rs`, `golden.rs`, `introspect.rs`, sous le binaire `lisp`) restent jusqu'à 10i.

## Étape 10h-5a : toutes les fonctions appelées par l'objet y sont définies

Première moitié de l'objet fermé. Toute fonction que le code de l'objet appelle, ou dont il prend l'adresse, y est maintenant définie. Le seul nom extérieur restant est `st-eval-lisp!`, qui part avec le compilateur Smalltalk écrit en Lisp à l'étape 10h-7.

**Ajouté à l'objet**
- **Petites fonctions inlinées par le Lisp.** `int?`, `st-int`, `oop-at`, `arg!`, `push!`, `fwd`, les accesseurs `meth-*`, `max`, etc. Ce sont de vraies fonctions de `SysRtBase`, sous des sélecteurs distincts des copies `<inline>` de chaque module. Le lieur garde la version Lisp pour l'inlining, donc le code du runtime ne change pas (bancs identiques).
- **Module `SysRtCli`.** Il regroupe :
  - le démarrage de la CLI (`st-cli-main!`, `boot-image-load!`, `boot-image-save!`) ;
  - le repère du profileur, `profile-start!`, déclaré `<noinline>` : le banc compte à partir de son premier appel, et l'inlining de son corps vide faisait compter 0 instruction ;
  - la boucle interactive (`st-repl!`, `st-gui!`, `st-eval!`, `st-replay-changes!`) ;
  - l'installation des unités du Smalltalk système (`lm-sys-env`, `lm-sys-install`, `dbg-merge!`).
- **Dialecte.** `Memory spareBase` et `Memory spareEnd` donnent les bornes de la réserve des globales (`spare-base`, `spare-end`). Dans l'objet, ils s'écrivent `pushHeap spareBase|spareEnd`, et le Rust les lit en `HeapWord`. Pour une unité installée à chaud, `lm-sys-env` rend aussi le début de la réserve (onzième élément).

**Test.** `runtime_object_defines_every_function_it_calls` (`src/lang/bootobj.rs`) lit l'objet et refuse un appel vers une fonction qu'il ne définit pas.

**Reste pour 10h-5b**
- Les globales du runtime avec leur valeur, et les structures : 545 globales lues par l'objet n'y sont pas déclarées.
- Le niveau principal, en une fonction d'initialisation par fichier (dont `def-op!`).
- Le format `sysobj 2` et le test de l'objet fermé en entier.

## Étape 10h-5b : objet fermé, globales et niveau principal (`sysobj 2`)

Seconde moitié de l'objet fermé : l'objet porte maintenant tout ce dont le lieur Rust aura besoin pour construire le runtime sans le Lisp (étape 10h-6).

**En tête de l'objet (`sysobj 2`)**
- **708 globales du runtime avec leur valeur initiale.** Elles viennent du prélude et des fichiers `st/*.lisp`, sauf le compilateur Smalltalk écrit en Lisp (`60`, `62`, `70`), dont seules sont gardées les constantes que l'objet lit. Une valeur faite d'arithmétique sur des constantes (`(+ 99 (<< 4 24))`) est calculée d'avance. Une valeur calculée (tampon alloué, chaîne, vecteur) vaut 0 dans la déclaration et est posée par la fonction d'initialisation de son fichier.
- **10 structures** (nom et champs) : prélude et assembleur.
- **15 fonctions d'initialisation, dans l'ordre** (`init init@fichier`).

**Module `SysRtInit`.** Une fonction par fichier, traduite par `SysLispTranslator` depuis ses formes du niveau principal : globales calculées, `prim-def!`, `def-op!`, `vec-push!` des tables, cases de `op-table`. `def-op!` y est aussi défini. Les formes `declare` (pour le lint seulement) ne sont pas reprises.

**Source de vérité.** `SysRuntime globalsSource` (texte, une ligne par élément ; retiré de l'image de la page avec les autres sources) et `initSource`. Elles ont été produites une fois depuis le Lisp. Jusqu'à 10i, un changement d'une globale ou du niveau principal se fait des deux côtés.

**Lieur.** `BootObject` lit l'en-tête (`runtime_globals`, `structs`, `inits`). Le lieur actuel l'ignore : le runtime se construit encore depuis le Lisp, et le code produit ne change pas (bancs identiques). Les fonctions `init@` sont ajoutées sans être appelées.

**Tests**
- `runtime_object_declares_every_global_it_uses` : toute globale que l'objet lit, écrit ou dont il prend l'adresse est déclarée, une seule fois.
- `runtime_object_defines_every_function_it_calls` vérifie aussi les fonctions d'initialisation.
- `SysLispTest>>testRuntimeGlobalsAgreeWithTheLisp` : chaque globale déclarée existe dans le runtime, et les 112 que le Lisp plie ont la valeur déclarée.

## Étape 10h-6 : runtime lié depuis l'objet seul

Le runtime se construit désormais depuis `st/boot/runtime.sysobj` seul, par défaut pour `st`, les harnais et la page web.

**Lien (`lang::link_object`).** Le programme compilé n'a plus que deux sources :
- les formes de l'en-tête de l'objet (`BootObject::runtime_forms`) : structures, globales avec leur valeur, et l'appel des 15 fonctions `init@` dans l'ordre ;
- le pilote (`st-cli-main!`, celui des harnais).

Le prélude et les fichiers `st/*.lisp` ne sont plus lus. Toutes les fonctions viennent de l'objet, y compris les petites que le Lisp inlinait (elles sont devenues des fonctions de `SysRtBase` en 10h-5a). Le seul appel encore hors de l'objet, `st-eval-lisp!` (chemin du compilateur Smalltalk écrit en Lisp, retiré en 10h-7), devient une fonction qui arrête le programme (trap 9).

**Ancien lien.** `ST_BOOT_LINK=lisp` (`lang::compile_runtime_from_lisp`) garde l'ancien lien : les fonctions de l'objet remplacent les définitions Lisp de même nom. Il sert encore jusqu'à 10i :
- aux programmes Lisp ajoutés au runtime (`tests/st/*.lisp` : ils emploient le prélude et ses macros) ;
- à la comparaison `object_link_matches_lisp_link`. Elle vérifie que les fonctions et globales du lien depuis l'objet existent toutes dans le lien depuis le Lisp, que chaque fonction de l'objet est liée, et qu'aucune source Lisp ne reste dans les métadonnées.

**Ce qui change pour les outils.**
- Les métadonnées ne portent que les sources des modules. Le miroir du Lisp et le `LispBrowser` montrent les fonctions des modules : fichier `boot/SysRt…`, source de la méthode, désassemblage, appelants. Le test `44-lisp-mirror` a pris `send!` pour exemple à la place d'une fonction du compilateur Lisp.
- Aucune globale n'est plus pliée par du code Lisp : `fl-nbins` s'écrit, et le refus « pliée » du traducteur et de `SysCompiler` ne se voit plus que sous l'ancien lien.
- Les tests du traducteur qui lisent une source Lisp du runtime se gardent par `SysLispTranslator hasRuntimeSources`.
- Le profileur du runtime (`--profile-callgrind`) n'a plus que les sources des modules.

**Noyaux construits depuis des sources.** Sans compilateur écrit en Lisp, un fichier du noyau ne se compile que par le chargeur Smalltalk (`StLoader`). Les noyaux construits depuis des sources passent donc par l'objet du noyau :
- **Noyau modifié** (`st --kernel`, bootstrap) : l'objet du noyau est donné aussi à `st --kernel`. Les fichiers inchangés en viennent, ceux qui diffèrent sont recompilés par le chargeur. Conséquence : les `Eval` des fichiers inchangés s'exécutent avec les anciennes définitions des fichiers changés. Le test du noyau cassé de `tests/bootstrap.rs` casse donc `allClasses`, qu'appelle le test de fumée, au lieu de `Application class>>register:`, qu'appelle un `Eval` du noyau.
- **Noyau réduit des conteneurs** (`OutlineSandbox kernelFiles`) : il gagne `84-stloader.st`, sans quoi un conteneur ne chargerait aucune classe. Le chargeur se passe de `StCache` et des interruptions quand elles manquent. Le bloc `Compiler class extend` passe dans `82-reflect.st`, à côté de la définition de `Compiler`.
- **Monde sans compilateur** : il refuse un fichier, « no Smalltalk compiler in this kernel » (`99-world-boot`).
- **Page web** : le compilateur après le démarrage est le compilateur Smalltalk, et les conteneurs des Web Workers reçoivent l'objet du noyau. Le démarrage depuis les sources ne change pas (22,8 s en local). Une erreur de la VM de la page affiche maintenant la pile d'appels du runtime.

**Tests des outils.** Les miroirs des fonctions du runtime répondent à `name`, comme ceux des fonctions Lisp, car l'appelant d'un passage par un point d'arrêt peut être l'un ou l'autre. `primgroups` lit les clés `[n] ->` des `caseOf:` des modules quand il n'y a pas de source Lisp. `87-profile-gc` compare le coût de `<GC mineure>` à la somme de ses appels depuis tous les appelants, car un petit eden fait aussi collecter la mesure.

**Coût et inlining.** Le premier lien depuis l'objet coûtait environ 1 % : fib 2081 au lieu de 2065, accessors 2128 au lieu de 2105. Sous l'ancien lien, les petits gestionnaires (`op-h-send`, `op-h-return-self`…) restaient en Lisp et inlinaient `gc-check!` et `finish-return!`. Depuis l'objet, ils les appelaient. Deux changements de `SysCompiler`, profitables aux deux liens :
- **`Lisp call:` d'une fonction `<inline>` d'un module du programme est inliné comme un envoi.** `gc-check!` passe dans `SysRtBase`, le module inclus partout, et `finish-return!` se déclare `<inline>`. Les appels Lisp d'une fonction `<inline>` d'un module inclus entrent dans l'environnement de la compilation.
- **Un temporaire d'une fonction inlinée n'est plus mis à zéro quand la première instruction du corps l'affecte sans le lire** (`fetch!` : deux instructions de moins par appel).

Le cache du code de `st` distingue maintenant les deux liens : avant, la clé ne contenait pas `ST_BOOT_LINK`, et les deux mesures lisaient le même code.

**Mesures** (instructions par unité) :

| Banc | master | objet, premier lien | objet, inlining | Lisp, inlining |
|---|---|---|---|---|
| fib | 2065 | 2081 | 2057 | 2057 |
| accessors | 2105 | 2128 | 2092 | 2093 |
| dictionary | 12754 | 12756 | 12683 | 12704 |

## Étape 10h-7 : plus d'étage 0

Le runtime tout en Lisp (`ST_BOOT_LISP=1`) n'existe plus. Il reproduisait aussi les deux objets et servait de recours quand le système ne démarrait plus. Depuis 10h-6, le runtime se construit depuis son objet seul, et les noyaux construits depuis des sources passent par l'objet du noyau et le chargeur Smalltalk. L'étage 0 était le dernier usage du compilateur Smalltalk écrit en Lisp (`st/60-80`) ; ses fichiers restent, pour l'ancien lien (`ST_BOOT_LINK=lisp`), et partent avec `st/*.lisp` en 10i.

**Code**
- `bootobj` : plus de `stage0()` ni de `relink()`. `kernel_object()` et `runtime_object()` rendent toujours l'objet.
- L'analyse ne garde plus en Lisp une fonction de l'objet dont la source Lisp a changé d'arité (`ST_BOOT_RELINK`) : sous l'ancien lien, c'est une erreur.
- Le cache du code de `st` ne distingue plus que les deux liens.
- Le job de la CI « amorçage, étage 0 » (`systeme.yml`) est retiré.

**`st/boot/regen.sh`**, entièrement auto-hébergé :
- **Objet du noyau** : refait par le système démarré sur les objets en place, qui recompile au démarrage les fichiers changés.
- **Objet du runtime de transition** : quand le runtime en place ne démarre pas sur le nouvel objet du noyau, il est fait par le runtime en place démarré sur l'**ancien** objet du noyau, où le chargeur recompile les fichiers changés, modules compris. L'objet définitif est fait ensuite par le système reconstruit avec lui. C'est l'équivalent auto-hébergé de l'ancien recours à l'étage 0.
- **Recours** quand le système ne démarre plus du tout sur les objets en place (bytecodes, disposition) : le script s'arrête et l'indique. On reprend alors les objets précédents (`git checkout <rév> -- st/boot`), ou on recompile une image préservée vers le nouveau runtime (recompilation croisée, `docs/migration-image.md`).

**Documentation** : AGENTS.md (amorçage ; un seul compilateur Smalltalk), `docs/smalltalk-systeme.md`.

## Étape 10i-1 : plus de compilation de Lisp à l'exécution

10i, qui retire le langage Lisp, se fait en trois temps :
1. retirer ce qui demande encore au compilateur Lisp de travailler à l'exécution ;
2. lier le runtime depuis l'objet sans le compilateur Lisp ;
3. retirer `st/*.lisp`, `src/lang`, le binaire `lisp` et les tests Lisp.

Voici le premier. Le runtime lié depuis l'objet ne demandait plus le compilateur Lisp qu'à deux endroits :

- **Vérification de l'émetteur direct du JIT des méthodes** (voies 2 et 3 de `stjit-emit`, `ST_JIT_EMIT=3` dans le job `jit` de la CI). Chaque traduction était aussi compilée par le service de la VM (op 66, `LISP_COMPILE`) et comparée octet pour octet.
  - Le service part avec `src/lang` : la comparaison est retirée (`SysRtJit>>stjitUnit:n:`, `SysRtAsm class>>check:`, `stjit-asm-diffs`).
  - La voie 3 garde l'arrêt au premier texte refusé (texte écrit, trap 9), ce que vérifie toujours le job `jit`.
  - L'émetteur reste vérifié par ses résultats, identiques à ceux de l'interpréteur (`tests/stl/43-stjit-asm.st`, programmes au seuil 1).
- **`st-eval!` sans compilateur Smalltalk** (noyau qui n'en a pas, avant la fin de l'amorçage). Il appelait `st-eval-lisp!`, le compilateur Smalltalk écrit en Lisp, déjà remplacé par un arrêt quand le runtime est lié depuis l'objet seul. L'arrêt est maintenant écrit dans le module (`Sys trap: 9`), et `OUTSIDE_FUNCTIONS` disparaît : l'objet est fermé.

**Refaire les objets** : l'objet en place appelait encore `st-eval-lisp!`. Les objets ont donc été refaits d'abord avec la fonction d'arrêt du lieur, puis sans elle (deux passages de `st/boot/regen.sh`).

L'op 66 n'a plus d'appelant dans le runtime. Le service de la VM sert encore aux métadonnées des unités du Smalltalk système (`DEBUG_APPEND`) et au débogueur Lisp (`DBG_*`, binaire `lisp`). C'est l'objet de 10i-2.

## Étape 10i-2 : runtime lié sans le compilateur Lisp

**Lieur** (`src/lang/link.rs`, `link::link`) : construit le programme de la VM depuis l'objet de l'amorçage seul, sans lecteur, analyse, optimiseur ni générateur du Lisp.
- Disposition : `[globales][réserve][chaînes][tas]`. Les cellules vont d'abord aux globales de l'en-tête, puis à celles des modules.
- Niveau principal : mémoire réservée, chaînes écrites, globales posées, fonctions d'initialisation appelées, puis l'appel du pilote.
- Fonctions : celles de l'objet dans l'ordre, leur code tel quel, étiquettes et appels résolus.
- Métadonnées : sources (formes de l'en-tête, pilote, modules), fonctions, lignes, globales, structures (des mots).
- `compile_runtime` passe par lui. Un test vérifie qu'il donne, **octet pour octet**, le programme que le compilateur Lisp construisait depuis l'objet (`link_object`, étape 10h-6) : code, disposition, symboles, métadonnées encodées. Le pilote doit être l'appel sans argument d'une fonction de l'objet.

**Service de la VM sans compilateur** (`src/lang/metadata.rs`, `Compiled::runtime_vm`, utilisé par `st`, les harnais et la page) : il ne tient que les métadonnées du code de la VM.
- Il garde les unités du Smalltalk système (`DEBUG_APPEND`), les lectures (`DEBUG_INFO`), l'état dans une image et la copie dans une VM enfant.
- Son état et son format (`LSVC1`) sont ceux du service du compilateur Lisp : une image écrite avec l'un se relit avec l'autre (testé).
- `LISP_COMPILE` et `DBG_OPEN` y échouent.
- Sous `ST_BOOT_LINK=lisp`, le service du compilateur reste.

**Pilote des harnais** : il était écrit en Lisp (`stt-main!`, `tests/common/mod.rs`). Il passe dans le runtime (`SysRtCli class >> testMain`, même nom Lisp), et le pilote devient `(stt-main!)`. Les objets sont refaits.

Après cette étape, le compilateur Lisp ne sert plus au runtime Smalltalk que sous l'ancien lien (`ST_BOOT_LINK=lisp` : `runtime_programs`, comparaisons).

## Étape 10i-3a : programmes de test de la VM en Smalltalk système

Décision de l'utilisateur (2026-12-23) : tout `src/lang` part, et les tests de la VM qui écrivaient leurs programmes en Lisp sont réécrits en Smalltalk système. Découpage sur #310 :
- **10i-3a** : l'oracle du JIT ;
- **10i-3b** : exécuteurs, introspection, fuzz, profileur, instantanés ;
- **10i-3c** : VM enfants ;
- **10i-3d** : retrait.

**Programmes** (`tests/vm/NOM.st`) : des modules du Smalltalk système autonomes. Ils n'appellent pas le runtime, et leur fonction d'entrée est `<lisp: 'main!'>`.
- Compilés par `SysCompiler class >> programObjectOf:named:` dans `tests/vm/NOM.sysobj`, versionnés.
- Refaits par `tests/vm/regen.sh`, en un seul lancement de `st` : les sources sont passées dans le texte évalué, les objets écrits sur la sortie standard.
- Le test `vm_programs_are_fixed_points` (`tests/smalltalk.rs`) vérifie qu'ils sont ceux de leurs sources.
- Liés par `link::program` (le lieur de 10i-2, avec l'entrée `main!`) : les tests Rust n'ont besoin ni du système Smalltalk ni d'un compilateur.

**Corpus** (25 programmes). Il reprend le sens des programmes de `tests/lang` qui touchent la VM :

| Programmes | Ce qu'ils couvrent |
|---|---|
| `arith` | récursion, division tronquée, décalages, bit à bit, dépassements rattrapés, bornes |
| `case` | table de sauts |
| `memory` | crible, tri, liste chaînée, champs typés et lectures signées, copie, remplissage, comparaison, recherche, empreinte |
| `atomic` | les sept opérations atomiques, ordre d'évaluation, handler et boucle sur le même compteur |
| `float` | sortie identique à celle de l'ancien programme Lisp |
| `strings`, `higher`, `heap` | chaînes et UTF-8 ; appels indirects ; disposition mémoire |
| `interrupts` | handlers, IF, tranches, horloge |
| `err_*` | division par zéro, dépassement, trap, atomique non alignée, atomique qui dépasse |
| `jit_*` | erreurs et comptes au milieu du code natif, récursion, plus de 16 locaux, tranches, code remplacé à chaud, code ajouté à deux adresses |

Les sorties de `case` et `float` sont identiques à celles des anciens programmes Lisp, et `atomic` ne diffère que par les formes de confort du Lisp, non reprises.

**Tests**
- `tests/vmprograms.rs` : sorties exactes (`NOM.out`) ou erreur attendue (`NOM.err`) ; `VM_BLESS=1` réécrit les sorties.
- `tests/jit.rs` et `wasmjit.rs` : l'oracle porte sur ce corpus.
- Le code remplacé à chaud ne passe plus par `dbg-eval` : le programme ajoute lui-même le code que le test lui donne, encodé, par les éléments de démarrage (`CODE_APPEND`, `CODE_PATCH`).
- L'unité ajoutée à deux adresses est assemblée par `Asm::build_at`.
- La portabilité aarch64 du runtime se vérifie sur le runtime lié depuis l'objet.

**Dialecte** : `Memory at:atomicAnd:`, `at:atomicOr:` et `at:atomicXor:` (instructions `FetchAnd`, `FetchOr`, `FetchXor`, déjà dans la VM).

**Piège** : `SysCompiler` inline les petites fonctions. Une fonction dont on redirige l'entrée à chaud se déclare `<noinline>` (`jit_redefine`).

**Mesures**
- `tests/jit.rs` : 9 tests en 10 s (contre environ 9 s avec les programmes Lisp).
- `tests/vmprograms.rs` : 0,05 s.

## Étape 10i-3b : exécuteurs, introspection, fuzz, profileur, instantanés

Suite de 10i-3a : les autres tests de la VM qui compilaient des programmes Lisp passent sur des programmes de `tests/vm`.

**Programmes ajoutés**

| Programme | Rôle |
|---|---|
| `exec_ticks` | tranches comptées par le handler 30 |
| `exec_wait` | attente qui gare la VM |
| `exec_sleeper`, `exec_summer` | deux VM sur un fil (ils écrivent l'heure réelle, donc ne tournent pas seuls) |
| `exec_scaled` | facteur lu dans un élément de démarrage |
| `exec_loop` | boucle chaude dont le code natif rend la main |
| `profile` | repère de début, fenêtre imbriquée, récursion |
| `snap_fib` | instantané au milieu d'un calcul |
| `seed_image` | le programme écrit son image (op 59) |

`vmprog::NOT_ALONE` nomme ceux qui ne se lancent pas seuls.

**Tests portés**
- `tests/executor.rs`.
- Les tests unitaires de `src/profile.rs` et `src/vm/snapshot.rs`, qui incluent les objets par `include_str!` et les lient par `link::program`.
- `tests/fuzz_seeds.rs` : entrées LDBG1, image, instantanés et instructions venues de ces programmes. Les sources Lisp ne sont plus semées : la cible `lisp` part en 10i-3d.
- `tests/fuzz_regressions.rs` : métadonnées d'un programme de `tests/vm`.

**Introspection** (`tests/introspect.rs` retiré). Ses tests portaient sur le prélude `debug.lisp`, et le runtime en a la version en Smalltalk système (`SysRtDebug`). Trois tests du harnais Smalltalk (`tests/smalltalk.rs`) la vérifient contre Rust, par des do-it du dialecte (`SysCompiler evaluate:`, aide `system_run`) :
- `the_runtime_disassembler_matches_the_vm_disassembler` : tout le code du démarrage désassemblé par le runtime, texte identique à celui de Rust ;
- `every_opcode_has_the_vm_mnemonic_and_operands_in_the_runtime` ;
- `metadata_queries_from_the_runtime` : fonction et ligne d'une adresse, structures.

Le code ajouté et remplacé à l'exécution est couvert par `jit_append` et `jit_redefine`. Les autres tests du fichier portaient sur le compilateur Lisp lui-même (unités compilées à l'exécution, redéfinitions, inlining, globales de réserve, traces) et partent avec lui.

## Étape 10i-3c : VM enfants

Les tests des VM enfants (`tests/vmchildren.rs`, `vmpool.rs`, `vmpriority.rs`) passent sur des programmes du Smalltalk système. Ces programmes partagent une bibliothèque, `tests/vm/lib/kids.st` (module `Kids`) :
- fork par op 76, messages par les ops 77 et 78, état, destruction, priorité ;
- attente garée (vecteur 19) ;
- entiers en texte ;
- `countUntilAsked`.

Un programme dont la première ligne est `"avec kids"` a cette bibliothèque devant lui. `tests/vm/regen.sh` et le test de point fixe l'ajoutent tous les deux.

**Options des forks.** Ce qui variait dans les sources Lisp (texte remplacé : placement `green`, `native`, `pool`, `det`, limites, `nospawn`, `from=`…) devient un élément de démarrage :
- l'élément k (0 à 7) donne les options du fork au site k (`Kids spawn: k`, `green` s'il manque) ;
- les éléments 8 à 11 sont des paramètres entiers (`vmprog::kids_items`) ;
- `Kids init` les lit avant le premier fork, donc chaque copie les a dans sa mémoire.

Un programme compilé une fois sert ainsi à tous ses placements. `kids_chain3`, par exemple, couvre les dix arbres de placements mêlés.

**Programmes**
- `kids_*` : 20 programmes.
- `pool_many`, `pool_stuck` : 200 enfants sur 2 fils ; tranche coincée relevée.
- `prio_*` : priorités, copie, quotas, allers-retours.
- `prio_counts` : les parts du processeur. Le travail de chaque enfant est un code : compter, compter jusqu'à une échéance, rien, dormir puis compter, en famille avec 1 ou 20 enfants.

Les programmes des VM enfants ne se lancent pas seuls dans le corpus (`vmprog::CHILDREN`) : leurs attentes sont en temps réel et leur placement vient du test.

**Vérification** : les 26 tests des trois fichiers passent en local, avec les mêmes sorties attendues que les tests Lisp, parts du processeur comprises.

Plus aucun test de la VM ne compile de Lisp. Restent les tests du langage lui-même (`tests/lang*.rs`, `lc.rs`, `lisptest`) et `runtime_programs` (`tests/st/*.lisp`), qui partent ou sont portés en 10i-3d.

## Étape 10i-3d : retrait du langage Lisp

Le langage Lisp quitte le dépôt (décision du 2026-12-20 ; « retire tout et réécris en smalltalk ») :
- `src/lang` perd le lecteur, les macros, l'analyse, l'optimiseur, le générateur, le compilateur incrémental, le lint, le débogueur Lisp, le prélude (`stdlib.lisp`, `debug.lisp`, `test.lisp`) et le compilateur Lisp écrit en Lisp (`lc/`) ;
- restent le lieur (`link.rs`), l'objet de l'amorçage (`bootobj.rs`), les métadonnées (`metadata.rs`, `debug.rs`) et `Compiled` ; les types partagés (`Ty`, `Loc`, `StructDef`…) passent dans `types.rs` ;
- le binaire `lisp` et sa cible de fuzz sont retirés, ainsi que `st/*.lisp` (39 fichiers : `build.rs` n'embarque plus que le noyau, le runtime vient de son objet) et `ST_BOOT_LINK` ;
- `CompileOptions` perd `prelude` ; `compile_runtime` ne prend plus que le pilote ; `Compiled::runtime_vm` devient `vm` ;
- la VM ne sert plus de débogué Lisp (`DBG_OPEN`, `DBG_COMMAND`, `DBG_CLOSE` rendent `ENOSYS`).

**Tests retirés** : `tests/lang` (programmes golden), `lang.rs`, `lang_golden.rs`, `golden.rs`, `lc.rs`, `lint.rs`, `lisptest/`, et dans `tests/smalltalk.rs` `runtime_programs` et `object_link_matches_lisp_link`. Ils testaient le langage, qui n'existe plus.

**Tests du runtime réécrits** : `tests/st/*.lisp` devient `tests/st/*.st`, 14 modules du Smalltalk système, 74 tests :
- modèle objet, flottants immédiats, bytecodes, interpréteur, primitives ;
- GC (mineure, complète, incrémentale, limites, aléatoire, doubles) ;
- statistiques des opcodes, changement de forme, caches.

Chaque test est une méthode de classe `test…`. La bibliothèque `tests/st/lib/rt.st` fournit les vérifications. `tests/st/regen.sh` compile contre le runtime ; `runtime_tests` lie et lance chaque test dans une VM neuve ; `runtime_tests_are_fixed_points` vérifie les objets. Un écart volontaire (38 contre 39) donne bien « trap 7, sortie [39, 38] ».

Ne sont pas portés :
- `60-lexer`, `62-parser`, `70-codegen` : le compilateur Smalltalk en Lisp n'est plus dans le runtime, et `84-st*.st` a ses suites ;
- `49-irq` : il compilait du Smalltalk par ce compilateur ; couvert par `tests/stl/70-interrupt.st` et `71-err-interrupt` ;
- `31-err-dnu` : programme à erreur attendue, couvert par les programmes `.err` de `tests/stl`.

**Autres tests** :
- les tests des métadonnées de débogage (`src/lang/debug.rs`) passent sur le programme `tests/vm/frames.st` et sur le runtime lié ;
- le test du lieur comparé au compilateur Lisp devient un test de déterminisme ;
- `image_contract_matches_its_version` lit les racines dans `SysRtGc class >> rootsMap:`.

**Faits des points sûrs** : `st/kernel/99-xsystemfacts.st` était écrit par l'analyse du lint (`the_gc_facts_of_the_runtime_are_up_to_date`, `tests/lint.rs`). Ce fichier devient la référence, tenue à jour avec les modules dans le même changement. Les dériver des modules eux-mêmes reste à faire.

**Outillage** :
- `bench/handlers.sh` compte les instructions de chaque fonction dans `st/boot/runtime.sysobj` ;
- `bench/image-inventory.sh` compte globales, fonctions et racines dans l'objet et les modules ;
- les workflows ne lancent plus les tests Lisp ni le binaire `lisp` ; le job du JIT synchrone et celui sans JIT passent sur `programs` et `vmprograms` ;
- `variantes.yml` se déclenche sur les modules du runtime et son objet.

## Étape 10i-3e : le noyau sans le Lisp

Le côté noyau du retrait :
- le traducteur Lisp → Smalltalk système (`st/kernel/99-xsystemlisp.st` : `SysLispReader`, `SysLispWriter`, `SysLispTranslator`, `SysTranslation`, `SysLispError`) est retiré. Il ne servait plus qu'à ses tests : les modules se changent dans leur source depuis l'étape 10h ;
- le « Lisp d'origine » quitte les miroirs et l'outil du runtime (`RuntimeFunctionMirror>>originalLisp`, touche `l` et action de `RuntimeBrowser`), ainsi que les branches `hasRuntimeSources` des suites.

La suite `tests/sunit/syslisp.st` devient `tests/sunit/sysruntime.st` (`SysRuntimeTest`). Elle garde les tests des modules :
- un module par nom de fonction ;
- dépendants des invariants, et une fonction `<invariant:>` qui a un dépendant, compilée directement au lieu d'être traduite ;
- en-tête de l'objet de l'amorçage ;
- inclusion de `SysRtBase` ;
- codec de la base objet.

**Piège** : une variable d'instance retirée d'une classe du noyau casse `st/boot/regen.sh`. Le système démarré sur l'ancien objet recompile le fichier changé, mais la classe vivante garde son ancienne variable (la syntaxe à crochets ajoute des variables, n'en retire pas). Les méthodes sont donc compilées avec les anciens indices, alors que l'objet écrit déclare la nouvelle forme ; au démarrage suivant : « instance variable index out of range ». `RuntimeBrowser` garde donc sa variable `showLisp`, inutilisée. Pour retirer une variable, il faudrait que l'objet du noyau écrive la forme de la classe vivante, ou que le chargeur change la forme d'une classe recompilée.

**Défauts latents révélés par la CI de 10i-3e** (le fichier retiré du noyau déplace les hachages et le rythme) :
- `ImageWriter>>write:on:` sondait sa table par `(tkeys at: i + 1) ~~ v`. `~~` est un envoi ordinaire : quand la clé est un mandataire (une `Promise`), il part vers le gestionnaire et rend une promesse, refusée par `whileTrue:`. Ce chemin ne sert qu'aux collisions, d'où `88-imageproxies` en échec. La comparaison passe maintenant par `==`, scellé.
- `ChatServer>>serve:` envoyait le refus au client avant de noter l'erreur. Sous le JIT, la connexion suivante pouvait être notée avant l'erreur (`82-chat-server`). L'erreur est maintenant notée avant le refus, une seule fois (`trace:error:nick:`).
## Variable d'instance retirée d'une classe du noyau

Cette PR corrige le piège noté à l'étape 10i-3e.

**Cause.** Au démarrage, un fichier changé du noyau est d'abord chargé tel que l'ancien objet le donne, puis rechargé depuis sa source (`StLoader reloadKernelFile:`). Le runtime sait ajouter des variables d'instance (`class-add-ivars!`), pas en retirer : une variable retirée de la source reste dans la classe vivante. `KernelObject` compilait les méthodes contre cette classe vivante, donc avec ses indices, alors que l'objet écrit (`ivars …`) déclarait la nouvelle forme. Au démarrage suivant, le système s'arrêtait sur « instance variable index out of range ».

**Correction, sans primitive nouvelle.**
- À un rechargement, `StLoader` note les variables propres que déclare chaque `define` (`noteReloaded:ivars:`, variable partagée `ReloadedShapes`), qu'il compile depuis la source ou qu'il relise du cache.
- `KernelObject>>ivarsOf:` calcule la forme que l'objet donnera à une classe : forme de la superclasse, puis variables propres (la déclaration notée si la classe a été rechargée, sinon celles de la classe vivante).
- Quand cette forme n'est pas celle de la classe vivante, `scopeFor:` passe une portée au compilateur (`StCompiler>>scope:`, celle des composants). Les indices des variables sont alors ceux du démarrage suivant, pour la classe et ses sous-classes, `extend` compris.

Seules les classes d'un fichier rechargé peuvent avoir une forme périmée : les autres viennent de l'objet, avec la forme qu'il déclare. Aucun `extend` du noyau n'ajoute de variable, donc la forme d'une classe est celle de son `define`.

**Vérification.**
- `RuntimeBrowser` perd la variable `showLisp`, gardée à l'étape 10i-3e. `st/boot/regen.sh` refait l'objet du noyau, le système démarre dessus sans la variable, et un second passage donne le même objet.
- Programme `tests/stl/99-kernelobject-shape.st` : sans rechargement noté, les indices sont ceux de la classe vivante ; avec, ceux de la déclaration, pour la classe et sa sous-classe ; une classe hors de la chaîne n'a pas de portée.

## Étape 11 : bilan des performances et de la validation (#311)

Comparaison de master avant l'épique (8e0a078, runtime en Lisp) et de master après 10i-3e et #405 (6846f60), sur la même machine. Mesures courtes, un lancement par mesure (les comptes d'instructions sont déterministes).

**Bancs (instructions de la VM).** Avant : `st --compiler lisp --profile`, qui compte aussi la compilation du fichier du banc par le compilateur du runtime (quelques millions d'instructions). Après : `st --profile-evals`, qui ne la compte plus (7e). Pour un petit banc, l'écart réel est donc un peu moins bon que celui du tableau.

| banc | avant | après | écart |
|---|---:|---:|---:|
| decorations | 839 732 517 | 267 137 826 | −68,2 % |
| stcompile | 62 638 340 | 43 575 199 | −30,4 % |
| pixels | 162 468 070 | 123 211 029 | −24,2 % |
| composite | 723 164 440 | 653 926 952 | −9,6 % |
| collection | 16 927 189 | 15 608 469 | −7,8 % |
| deck | 1 594 303 628 | 1 497 714 046 | −6,1 % |
| blocks, calendar, raster, editor | | | −2,3 à −3,4 % |
| accessors, cells, fib, fonts, icons, strings | | | −0,1 à −1,6 % |
| desktop, identity | | | +0,4 à +0,6 % |
| sheet, dictionary, numbers, dbcodec | | | +1,4 à +2,4 % |
| gc, grammar, gcpause, dbtree, loop, ocollection | | | +2,8 à +4,1 % |
| windowmove | 2 296 232 306 | 2 571 855 586 | +12,0 % |
| edge | 185 403 389 | 215 868 511 | +16,4 % |
| compile | 106 008 724 | 443 592 219 | +318,4 % |

Explication des écarts :
- **compile (+318 %)** : le banc mesure `Behavior>>compile:`. Avant, c'était le compilateur du runtime (en Lisp, compilé en code natif par le JIT de la VM) ; depuis 7f, c'est le compilateur Smalltalk du noyau, interprété puis traduit par le JIT des méthodes. C'est le coût accepté du retrait du compilateur Lisp (7e, 7f). Son propre banc, `stcompile`, gagne 30,6 % (#325). Compiler une méthode coûte maintenant environ 4,4 millions d'instructions.
- **edge (+16,4 %)** : la création du mandataire compile ses méthodes à l'exécution. Mesurée seule, elle passe de 7,3 à 17,2 millions d'instructions : c'est l'écart de compile, à la création. Le reste (+11 % sur les 6 000 envois par le bord) se répartit sur l'interpréteur (`stjit-send!`, `do-return!`) et le code traduit.
- **windowmove (+12,0 %)** : surtout l'épique des thèmes (#358, 505f495), pas celle-ci. La ligne de base de la CI était à 39,4 M par tour à 7f (b62a924). Les thèmes l'ont portée vers 71 M, puis d3edc45 l'a ramenée à 43,25 M. Le seul pas de cette épique est 10f-2 (émetteur direct du JIT des méthodes, 85b8662) : +2,3 %. À part, le marquage de l'ancien tas compte pour environ 60 M sur ce banc après, et pour rien avant. Le noyau est plus gros (modules du runtime en Smalltalk dans l'image), donc un cycle de marquage tombe pendant le banc.
- **gc, grammar, gcpause, dbtree, loop, ocollection (+3 à +4 %)** : l'interpréteur et les primitives sont du code compilé par le compilateur du runtime en Smalltalk système. Ce compilateur inline moins que celui du Lisp : une seule instruction `^e` de 12 nœuds au plus, ou `<inline>`, contre 40 nœuds et plusieurs instructions pour le Lisp. Essai : la règle du Lisp (40 nœuds, 6 paramètres, appels `Lisp call:` compris) fait grossir le runtime de 18 % (137 068 → 161 757 instructions) pour moins de 1 % de gain sur tous les bancs (−0,1 à −0,9 %, ocollection −0,9 %, gc −0,5 %), et en perd sur deux (composite +2,2 %, windowmove +0,7 %). Elle n'est pas gardée. Deux pièges notés pour un nouvel essai : les repères vides du profileur (`profile-run-enter!`, `profile-run-leave!`) doivent être `<noinline>` ; les invariants et les empreintes doivent suivre les corps recopiés par `Lisp call:`.

**Démarrage** (temps réel, `ST_IMAGE_DIR` neuf, programme d'une ligne) :

| | avant | après | écart |
|---|---:|---:|---:|
| avec l'image | 0,23 s | 0,27 s | +17 % |
| sans image (`--no-image`) | 4,67 s | 6,25 s | +34 % |
| sans image, sans JIT (`VM_JIT=0`) | 59,8 s | 63,1 s | +5 % |
| premier lancement (écrit l'image) | 7,44 s | 9,24 s | +24 % |
| image | 43,9 Mo | 53,5 Mo | +22 % |
| code du runtime (`.code`) | 2,44 Mo | 1,69 Mo | −31 % |
| code natif des régions (`.native`) | 35,0 Mo | 45,5 Mo | +30 % |

Sans JIT, l'écart du démarrage sans image n'est que de 5 %, et le travail grossit avec le noyau (l'image emporte les sources et les méthodes des modules `SysRt*`). Avec le JIT, il monte à 34 % : l'écart est dans le code natif. Le code du runtime produit par le compilateur en Smalltalk système est moins bien traduit par Cranelift, ou plus de régions sont compilées pendant le démarrage (le `.native` grossit de 30 %). L'écriture de l'image (premier lancement moins démarrage sans image) passe de 2,8 à 3,0 s. Le lien du runtime depuis l'objet a remplacé la compilation du Lisp, et son code (`.code`) est 31 % plus petit.

**Validation.**
- Variantes de la CI (`VM_JIT=0`, `ST_JIT_THRESHOLD=1`, `ST_OPT_THRESHOLD=1`, `ST_GC_VERIFY=1`, `ST_GC_STEP=200 ST_GC_YOUNG=65536`, compilateur Smalltalk, aarch64, wasm) : vertes sur chaque PR de 10i (#399 à #405), macOS compris quand il a tourné.
- Oracle du JIT (`tests/jit.rs`, `tests/wasmjit.rs`) : dans le job `jit` bloquant, vert.
- Fuzz : campagnes courtes (90 s) sur `dbcodec`, `wire`, `image` et `imageheap`, les formats non fiables lus par les modules migrés (codec, Wire, images) : aucun constat.

**Acceptés** : compile et la part d'edge qui en vient (retrait du compilateur Lisp), les +2 à +4 % de l'inlining plus court (essai fait, gain trop petit pour le code ajouté), le démarrage sans image (rare : l'image sert d'ordinaire). **Suite** : l'écart du démarrage sous JIT (code natif des fonctions du runtime compilées depuis le Smalltalk système) est suivi par #406.

## Régénération des objets plus rapide (#442)

`st/boot/regen.sh` passait pour prendre 10 à 25 minutes. Les mesures donnent autre chose (machine de développement, `target` déjà construit) :

| cas | avant | après |
|---|---:|---:|
| rien de changé | 2 min 17 | 1 min 19 |
| un fichier du noyau changé (commentaire de `85-optimizer.st`) | ≈ 2 min 30 | 1 min 24 |
| un module du runtime changé (`99-xsystemzruntime.st`) | 4 min 59 | 1 min 52 |

Où allait le temps (avant) :
- construction de `st` : 7 à 25 s chacune, jusqu'à trois par régénération (le noyau change, puis chaque objet changé) ;
- objet du noyau : 30 à 36 s (4 VM enfants). Quand un gros fichier a changé, le chargeur le recompile au démarrage : 100 s pour `99-xsystemzruntime.st` ;
- objet du runtime : 88 à 157 s, d'un seul tenant. C'était la phase la plus longue.

Les durées de #440 venaient de cas particuliers : chemin de transition, optimiseur en défaut pendant la construction de l'objet du runtime. Le cas courant n'a jamais pris 10 minutes.

Changements :
- **Objet du runtime réparti** : `SysRuntime objectTextJobs: n` compile les modules dans n VM enfants, avec le partage et les copies du système de `KernelObject` (`names:parts:weights:`, `evaluate:parts:`). Chaque module est compilé par son propre `SysCompiler`, qui analyse lui-même la base, donc les sections ne dépendent pas de l'ordre. `objectText` (une VM, utilisé par le point fixe `boot_object_is_a_fixed_point`) donne le même texte, octet pour octet : vérifié par une régénération à 4 VM qui a trouvé l'objet fait par `objectText` « inchangé ». 98 s → 43 s.
- **Objets lus sur disque** : `ST_BOOT_DIR=dossier` fait démarrer `st` sur `dossier/kernel.stobj` et `dossier/runtime.sysobj` au lieu des objets embarqués (`lang::bootobj::boot_dir`, feature `native`). L'empreinte de l'image et des caches est celle du programme et ne dit rien de ces objets, donc ils sont coupés. `regen.sh` fait toutes ses étapes sur les objets du dossier temporaire (en place, nouveau noyau avec l'ancien runtime, transition). Il construit `st` avant (sources du noyau embarquées) et une fois à la fin, si un objet a changé.

Pistes laissées : recompiler au démarrage un gros fichier changé coûte encore 30 à 60 s. L'objet du noyau pourrait aussi reprendre telles quelles les sections des fichiers inchangés, mais la compilation d'un fichier dépend des formes des classes définies ailleurs (indices des variables d'un `extend`) et des liaisons des variables de classe. Le gain (≈ 30 s) ne vaut pas ce risque.

**Validation** : deux régénérations de suite laissent les deux objets inchangés (point fixe). Les points fixes de la CI (`kernel_object_is_a_fixed_point`, `boot_object_is_a_fixed_point`) restent le garde-fou.

## Démarrage sans image sous JIT (#406)

Mesures (`st --no-image` d'un programme d'une ligne, `ST_IMAGE_DIR` neuf ; machine partagée et processeur hybride : le temps réel varie du simple au triple, les comptes déterministes font foi). Avant-épique : 8e0a078, construit à part.

| | 8e0a078 | master (23fe50b6) | après |
|---|---:|---:|---:|
| instructions de la VM (op `INSTR_COUNT`) | 4,24 G | 7,09 G | 3,94 G |
| cycles du fil principal (`perf record`, cœurs P) | 4,97 G | 6,36 G | 3,34 G |
| cycles par instruction de la VM | 1,17 | 0,90 | 0,85 |
| temps réel, moments calmes | 4,7 s | 5,3 s | 2,0 à 2,5 s |

**Diagnostic.** Le code du runtime produit par `SysCompiler` n'est pas moins bien traduit : le fil principal dépense moins de cycles par instruction de la VM qu'avant l'épique, et les fonctions chaudes (`run-fast!`, `do-return!`, `activate!`, `stjit-send!`) ont autant ou moins d'instructions qu'en Lisp. Les régions sont plus nombreuses (≈ 670 contre ≈ 460, pour le même nombre d'instructions compilées), parce que le compilateur inline moins, mais les appels natifs baissent (3,9 M contre 5,3 M). L'écart venait du travail : 67 % d'instructions de plus, et le fil principal passait 2,5 fois plus de cycles à exécuter du Smalltalk (interpréteur et traductions du JIT des méthodes).

Ce travail, c'était la compilation des grammaires au chargement du noyau : `Eval [ X compileGrammar ]` dans 84-syntaxes, 84-types, 95-shellcmd, 99-xsystem, 99-xsystemcompile, 99-xunitgherkin et 99-xunitsteps. Les neuf grammaires coûtaient 4,07 G instructions (SysDialect 1,33 G, MetaGrammar 0,73 G, ShellLineGrammar 0,51 G, TypeGrammar 0,44 G…), soit 57 % du démarrage. Pour SysDialect, l'analyse du texte et la génération des sources font 0,25 G ; la compilation des 80 Ko de méthodes générées par le compilateur Smalltalk fait le reste. Avant le retrait du compilateur Lisp, cette compilation passait par le compilateur du runtime, traduit en code natif par le JIT de la VM. Depuis 7f, elle passe par `84-st*`, interprété puis traduit par le JIT des méthodes. Sans JIT, les deux coûtaient à peu près pareil, d'où les +5 % seulement avec `VM_JIT=0`.

**Correctif.**
- `KernelObject` écrit, avant chaque do-it qui compile une grammaire (instruction `X compileGrammar`), les méthodes générées de X comme une extension de la classe, avec leur source (`src x`).
- `GrammarCompiler>>compile` ne recompile pas une méthode générée déjà en place avec la même source. `sources` rend des triplets {côté. source. sélecteur}. Au démarrage, le do-it ne paie plus que l'analyse et la génération des sources.
- Sûreté : un fichier changé est chargé sans les sources de ses méthodes, donc tout y est recompilé. Un générateur changé (83-grammar.st) produit d'autres sources. Le rejeu des fichiers inchangés après un fichier changé remet les méthodes de l'objet, comme avant le rejeu remettait l'ancien état ; une grammaire dont le texte a changé est recompilée à son premier usage (`ensureCompiledChain`).
- L'objet du noyau passe de 10,45 à 11,16 Mo. Ses sections des fichiers touchés sont un point fixe, vérifié en les refaisant avec le nouveau binaire.

Le critère de l'issue est atteint : le démarrage sans image est plus rapide qu'avant l'épique (−7 % d'instructions, −33 % de cycles du fil principal). Les harnais des tests, qui chargent le noyau depuis l'objet, gagnent autant à chaque binaire de test.

Tests : `grammar.st` (39, dont `testUnchangedGeneratedMethodsAreKept`), `grammarlangs.st`, `stgrammar.st`, `syscompile.st`, `kernelunits.st`, `inventory.st`, programmes `99-kernelobject-*` et `80-shell-*`.

### Vitesse du compilateur (#325), deuxième passe : rien d'analysé deux fois

Mesure en instructions de la VM (op `INSTR_COUNT`, déterministe), CLI démarrée sur l'image. Compiler `SysRtStats` (30 Ko de source) se répartit ainsi : analyse de `SysRtBase` 0,94 G, analyse du module 0,95 G, types 0,72 G, génération 0,94 G. Mais `SysRuntime moduleObjectOf:` coûtait 7,26 G, deux fois ce total :
- chaque module était compilé par un `SysCompiler` neuf, qui analysait `SysRtBase` (23,6 Ko) pour lui seul. Le runtime en compte 22 qui l'incluent ;
- les modules qui ont un `<invariant: >` (interp, jit, sched, stats, les plus gros) étaient recompilés en entier pour leurs versions désoptimisées : base, analyse et types refaits, alors que le pli des invariants ne touche que la génération.

Changements :
- `writeObjectOf:named:on:` resert le programme déjà analysé et vérifié au compilateur des versions désoptimisées (`compileProgram:named:`) ;
- `SysRuntime moduleObjectsOf:` (une part de `objectTextJobs:`, et `objectText` d'un seul tenant) passe la base analysée par le premier module aux compilateurs des suivants (`SysCompiler>>baseProgram:`). Un même compilateur le faisait déjà pour tous les modules qu'il charge.

Résultats, texte identique octet pour octet :
- `moduleObjectOf: #SysRtStats` : 7,26 G → 4,70 G (−35 %) ;
- `moduleObjectsOf: #(#SysRtStats #SysRtFuzz #SysRtScreen)` : 16,12 G → 10,05 G (−38 %) ;
- `st/boot/regen.sh` refait l'objet du runtime par ce chemin réparti et le trouve inchangé : c'est la vérification que rien n'écrit dans le programme partagé.

Reste pour le critère (runtime en 5 s, redéfinition à chaud en 50 ms) : par module, l'analyse, les types et la génération restent au même prix. Pistes, dans l'ordre du gain attendu : un analyseur du dialecte écrit pour la vitesse, sans `StParser` ni la grammaire `SysDialect` ; une analyse et une vérification par fonction pour la redéfinition à chaud ; des tableaux à la place des dictionnaires dans le vérificateur et le générateur.

Tests : `syscompile.st`, `sysdialect.st`, `runtimeinvariants.st`, `kernelunits.st`, régénération (objet du runtime inchangé, sections de l'objet du noyau des fichiers touchés refaites à l'identique).
