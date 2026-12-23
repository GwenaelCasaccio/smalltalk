# Smalltalk système

Le dialecte dans lequel le runtime sera écrit à la place du Lisp bas niveau (épique #299). C'est la syntaxe de Smalltalk, sans objets ni envois dynamiques. Il sera compilé directement en instructions de la VM (étape 3, #303), avec la convention d'appel du Lisp pour que les deux coexistent pendant la migration (étape 4, #304), et typé par des types machine (étape 2, #302).

Cette page décrit le dialecte et son analyse (étape 1, #301), ses types (étape 2), son compilateur (étape 3, #303, section « Compilation ») et la coexistence avec le Lisp (étape 4, #304). L'inventaire du Lisp du runtime, dont chaque trait a ici son équivalent, est dans [journal/runtime-smalltalk.md](journal/runtime-smalltalk.md).

## Analyse

```smalltalk
SysAnalyzer analyze: aString    "un SysProgram, ou une SysDialectError"
```

Elle se fait en trois passages (`st/kernel/99-xsystem.st`) :
1. **Lecture** par `StParser` (syntaxe des classes GNU), puis déclaration des modules, des structures, des globales et des fonctions.
2. **Conversion** de chaque fonction en tableaux étiquetés. Les noms sont résolus à ce moment : local, globale du module, module, structure, opération de la VM. Les constantes sont remplacées par leur valeur.
3. **Vérification** de la forme par la grammaire d'arbres `SysDialect` ([grammars.md](grammars.md)). Chaque construction permise est une règle. La grammaire est **totale** : ce qu'aucune règle ne lit est refusé par l'analyseur, avec la raison propre à sa sorte.

Une construction refusée lève une `SysDialectError` qui porte la raison, la ligne et la colonne (`description` : `5:6: envoi dynamique hors du dialecte : foo …`). C'est la première construction refusée dans l'ordre du texte.

Le résultat, un `SysProgram`, donne :
- les modules (`SysModuleInfo`) : fonctions, globales, constantes, racines, transitoires ;
- les structures (`SysStructInfo`) : champs, taille, décalages ;
- pour chaque fonction (`SysFunction`) : arguments, temporaires, pragmas et arbre vérifié.

Tests : `tests/sunit/sysdialect.st`.

## Modules et fonctions

Un module est une sous-classe de `SysModule`. Ses fonctions sont des méthodes de classe, et ses globales des variables de classe.

```smalltalk
SysModule subclass: SysUnicode [
  "u8-next"
  Next := 0.
  SysUnicode class >> size: c [
    c < 128 ifTrue: [^1].
    c < 2048 ifTrue: [^2].
    c < 65536 ifTrue: [^3].
    ^4
  ]
]
```

- Un **appel** est résolu statiquement :
  - `SysUnicode size: c` appelle une fonction d'un autre module, `self size: c` une fonction du même module ;
  - une fonction inconnue est refusée ; le sélecteur donne le nombre d'arguments.
- **Globales** :
  - `Nom := valeur.` : un entier, un caractère, `true` ou `false` ;
  - elles se lisent et s'écrivent par leur nom dans les fonctions du module.
- **Constantes** : une fonction `<constant>` sans argument dont le corps est `^littéral`. Son appel est remplacé par la valeur.
- **Racines et transitoires** : pragmas du corps du module, `<roots: #(#Nil #True)>` et `<transients: #(#Tmp)>`. Une globale qui reçoit un objet doit être l'une ou l'autre ; c'est vérifié à l'étape 2.
- Sont refusés :
  - variables d'instance ;
  - méthodes d'instance ;
  - primitives ;
  - `extend` ;
  - `Eval` ;
  - un nom défini deux fois ;
  - un nom réservé (`Memory`, `Sys`, `Float`, `Lisp`).

Noms : `gc-check!` devient `gcCheck`, `cp-valid?` devient `isValidCodePoint:`. Les arguments prennent des mots-clés. Chaque fonction traduite garde en commentaire le nom de la fonction Lisp qu'elle remplace.

## Valeurs

Une seule sorte de valeur, le mot de 64 bits. Les types machine (étape 2) en distingueront les usages : entiers, pointeurs, objets, booléens.

| Écriture | Valeur |
|---|---|
| `42`, `-1`, `16rFF` | entier de 64 bits ; au-delà, refusé |
| `$a` | le code du caractère |
| `true`, `false` | 1, 0 ; une condition est vraie quand elle ne vaut pas 0 |
| `'abc'` | l'adresse des octets UTF-8 de la chaîne, terminés par 0 (comme en Lisp) |
| `#nom:` | l'adresse de la fonction `nom:` du module (valeur d'une fonction) |
| `nil` | refusé : 0, ou une constante du module |

Les flottants littéraux, les tableaux littéraux (sauf clé de `caseOf:`), `{…}` (sauf dans `caseOf:`), les cascades, `super` et `thisContext` sont refusés.

## Contrôle

Les blocs ne sont qu'en ligne. Un bloc ailleurs qu'en argument de ces messages est refusé.

| Smalltalk système | Lisp |
|---|---|
| `c ifTrue: [a] ifFalse: [b]` (et `ifTrue:`, `ifFalse:`, `ifFalse:ifTrue:`) | `if`, `cond` (une valeur, comme en Lisp) |
| `a and: [b]`, `a or: [b]` | `and`, `or` |
| `[c] whileTrue: [corps]`, `whileFalse:`, `[corps. c] whileTrue` | `while` |
| `1 to: n do: [:i \| …]`, `to:by:do:` (pas entier littéral non nul) | `while` avec un compteur |
| `n timesRepeat: […]` | `dotimes` |
| `e caseOf: {[0] -> […]. [#(1 2)] -> […]} otherwise: […]` | `case` : table de sauts, clés entières littérales de 0 à 4095 |
| `^e` (aussi dans un bloc : retour de la fonction) | valeur de la fonction, `return` |
| `\| a b \|` (aussi dans un bloc) | `let` |
| instructions successives | `begin` |
| `x := e` (local, argument ou globale du module) | `set!` |

Une variable de bloc ne peut pas masquer une autre variable. Les variables de tous les blocs sont des temporaires de la fonction (`SysFunction>>temporaryNames`).

## Opérateurs

| Smalltalk système | Lisp |
|---|---|
| `+ - *` | `+ - *` (dépassement : erreur de la VM) |
| `(a + b) ifOverflow: [repli]` (aussi `-` et `*`) | `+? -? *?` |
| `quo:`, `rem:` | `/`, `mod` (division tronquée de la VM) ; `//` et `\\`, qui arrondissent vers −∞, sont refusés |
| `bitAnd: bitOr: bitXor:` | `& \| ^` |
| `<<`, `>>`, `>>>` | `<<`, `>>` (arithmétique), `>>>` (logique) |
| `< <= > >= = ~=`, `== ~~` | comparaisons (0 ou 1) |
| `not`, `negated`, `isZero` | `not`, `(- 0 x)`, `(= x 0)` |

Comme en Smalltalk, les binaires se lisent de gauche à droite sans priorité : `p - base >> 9` vaut `(p - base) >> 9`.

## Mémoire

Les adresses sont en octets, comme en Lisp.

| Smalltalk système | Lisp |
|---|---|
| `Memory at: a`, `Memory at: a put: v` | `(load a)`, `(store a v)` |
| `Memory u8At: a`, `u8At:put:` ; `i8 u16 i16 u32 i32 u64 i64` | `(load u8 a)`… ; les lectures signées par `Load8S`… |
| `Memory u8At: p + i` | `(aref u8 p i)` ; pour des mots : `Memory at: p + (8 * i)` |
| `Memory copyTo: d from: s count: n` | `(mem-copy! d s n)` |
| `Memory fill: d words: k with: v` | `(mem-fill! d k v)` |
| `Memory compare: a with: b count: n` | `(mem-cmp a b n)` |
| `Memory in: a count: n find: b count: m` | `(mem-find a n b m)` |
| `Memory hash: a count: n`, `Memory stringLength: a` | `mem-hash`, `str-len` |
| `Memory at: p compareAndSwap: old with: new`, `at:atomicSwap:`, `at:atomicAdd:`, `at:atomicAnd:`, `at:atomicOr:`, `at:atomicXor:` | `atomic-cas!`, `atomic-swap!`, `atomic-add!`, `atomic-and!`… |
| `Memory heapBase`, `heapEnd`, `spareBase`, `spareEnd`, `framePointer` | `heap-base`, `heap-end`, `spare-base`, `spare-end` (réserve des globales), `frame-pointer` |

## Structures

Une structure est une sous-classe de `SysStruct` qui ne déclare que ses champs, d'un mot chacun, dans l'ordre (comme `struct` en Lisp).

```smalltalk
SysStruct subclass: Asm [ | code len cap | ]

a := Asm new.               "bloc à zéro (xmalloc)"
Asm code: a put: buf.       "(set-asm-code! a buf)"
Asm len: a.                 "(asm-len a)"
Asm size.                   "(sizeof asm) : 24"
```

Le runtime n'en a que dans son compilateur, qui sera remplacé par `84-st*` (étape 7). Le cœur lit les objets par décalages.

## Opérations de la VM

| Smalltalk système | Lisp |
|---|---|
| `Sys op: n p1: a l1: b p2: c l2: d` | `(sys a b c d n)` |
| `Sys trap: 9` (entier littéral) | `(trap 9)` |
| `Sys clock`, `idle: µs`, `idleQuiet: µs`, `inputReady` | `clock`, `idle`, `idle-quiet`, `input-ready` |
| `Sys enableInterrupts`, `disableInterrupts`, `raise: v`, `handler: f at: v`, `interruptKey: k`, `quantum: n` | `sti`, `cli`, `raise`, `set-handler`, `set-irq-key`, `set-quantum` |
| `Sys print: x`, `putChar: c`, `readKey`, `flush`, `terminalSize` | `print`, `putchar`, `readkey`, `flush`, `termsize` |
| `Float add: a to: b`… `fromInteger:`, `truncated:`, `math:of:`, `binary:of:and:`, `print:into:`, `read:count:` | `f+`…, `int->float`, `float->int`, `fmath`, `fbin`, `float->text`, `text->float` |
| `f value: a value: b` (`f` local qui tient une fonction) | `(call f a b)` |

Un message que l'opération ne connaît pas est refusé (`Memory ne connaît pas foo:`).

## Coexistence avec le Lisp

Pendant la migration, une fonction du Smalltalk système appelle le Lisp par son nom, et en lit les globales :

```smalltalk
Lisp call: 'rs-add!' with: o
Lisp at: 'gc-stack'
Lisp at: 'ip-sp' put: sp
```

Le nom est une chaîne littérale, résolu à la compilation (étape 3) : un appel du Lisp coûte un `Call`, une globale un accès mémoire. Dans l'autre sens, le Lisp appelle une fonction compilée par son nom, `Module>>sélecteur`.

### Traduction assistée

`SysLispTranslator` (`st/kernel/99-xsystemlisp.st`) traduit des fonctions du runtime en un module :

```smalltalk
t := SysLispTranslator translateFunctions: #('u8-size' 'u8-decode-raw') module: #SysUnicode.
t source.                          "le source du module, à relire et à typer"
t selectorOf: 'u8-decode-raw'.     "'u8DecodeRaw:n:i:'"
SysLispTranslator translateSource: '(define (f x) …)' module: #M.
```

- Lecture par une grammaire de texte (`SysLispReader`), résolution des noms, puis réécriture par une grammaire d'arbres (`SysLispWriter`, une règle par forme et par contexte : instruction, valeur, valeur d'un bloc, retour).
- Noms : `u8-decode-raw p n i` devient `u8DecodeRaw: p n: n i: i`, `cp-valid?` devient `isCpValid:`, `gc-check!` devient `gcCheck`. Les locaux sont rendus uniques (un `let` qui masque un nom prend `x2`) ; un paramètre que le Lisp affecte passe par un temporaire.
- Les macros du prélude sont développées comme le Lisp les développe (`dotimes` relit sa borne à chaque tour). Les globales du Lisp restent les siennes (`Lisp at:`), une globale pliée par le compilateur Lisp devient une fonction `<constant>`, une fonction hors du module un `Lisp call:`.
- Chaque fonction porte `<lisp: 'nom'>` : la fonction Lisp qu'elle remplace.
- Une forme que la traduction ne sait pas écrire est refusée (`SysLispError`, avec la forme) : macro du runtime, accesseur de structure, instruction en position de valeur (`(+ (begin …) 1)`), adresse d'une fonction hors du module, plus de 4 arguments pour `Lisp call:`.

### Réglage par module et oracle

```smalltalk
c := SysCompiler new.
c load: t source named: 'unicode'.
c use: #smalltalk for: #SysUnicode.   "le runtime appelle les traductions"
c use: #lisp for: #SysUnicode.        "retour au Lisp d'origine"
```

En mode `#smalltalk`, chaque fonction Lisp nommée par `<lisp:>` est redéfinie à chaud en un renvoi, `(define (u8-size c) (SysUnicode>>u8Size: c))` : le Lisp recompile aussi les fonctions qui l'avaient inlinée, qui inlinent le renvoi et appellent donc la traduction directement. En mode `#lisp`, le source d'origine est recompilé. Une fonction n'existe donc qu'en une version active à la fois.

Les définitions d'un module forment une seule unité par fichier, chacune à la ligne de celle qu'elle remplace : le module se règle en une compilation. Le Lisp recompile toute fonction dont une version, actuelle ou ancienne, a inliné une fonction redéfinie ; avec une unité par fonction, une fonction qui en inlinait plusieurs était recompilée une fois par fonction (`cp-lower` trois fois), et `47-unicode` mettait 1,5 s à se régler au lieu de 76 ms.

Le mode se lit dans le runtime, pas dans le compilateur : un module est `#smalltalk` quand chacune de ses fonctions Lisp est le renvoi. Un autre `SysCompiler` peut donc défaire un réglage posé au chargement du noyau ; la source d'origine est alors la plus ancienne définition qui n'est pas le renvoi.

`x as: 'Word'` (conversion vue par les types) ne produit aucun code : le compilateur passe la valeur telle quelle.

### Modules du runtime migrés

`st/kernel/99-xsystemzruntime.st` contient le source des modules du runtime migrés (`SysRuntime moduleNames`, `sourceOf:`). `SysRuntime compiler` les compile et les installe ; `SysRuntime install` les active aussi, et rend le compilateur qui les défait (`c use: #lisp for: m`).

| Module | Fichiers Lisp | Fonctions |
|---|---|---|
| `SysRtUnicode` | `47-unicode.lisp` | les 27 (UTF-8, classes et largeurs des points de code) |
| `SysRtNumbers` | `50-float.lisp`, `51-largeint.lisp` | 43 sur 44 (flottants, primitives du groupe 11, grands entiers) ; `lg-prim!` reste en Lisp (5 arguments à ses appels, `Lisp call:` en prend 4) |
| `SysRtDbCodec` | `47-dbcodec.lisp` | 17 sur 18 (primitives du codec de la base objet) ; `db-encode!` reste en Lisp |
| `SysRtVerify` | `21-primtable.lisp` à `26-ports.lisp` | table des primitives, vérification des méthodes, structure, symboles des vats, capacités, ports ; `rt-measure!` reste en Lisp (adresse de `rt-root`, hors du module) |
| `SysRtPrims` | `40-prims.lisp`, `45-prims2.lisp` | primitives de base (arithmétique, chaînes, tableaux, objets) ; `run-prim2!` reste en Lisp (un appel à 5 arguments) |
| `SysRtScreen` | `48-screen.lisp` | écran texte : texte, remplissage, lignes, rendu, coloration, colonnes |
| `SysRtStats` | `57-opstats.lisp`, `57-profile.lisp` | statistiques des opcodes et profileur ; restent en Lisp `opst-start!` (adresse de `opst-op-h`), `prof-counting?` et `run-prim9!` (ils lisent l'invariant `inv-no-profiler`) |
| `SysRtFuzz` | `59-fuzz.lisp` | couverture du fuzz (`fuzz-op-h`) ; `fuzz-st-cov-on!` reste en Lisp (adresse de `fuzz-op-h`) |
| `SysRtImage` | `88-image.lisp` | import des images préservées : vérification, relocation, racines, tables refaites |

Une fonction qui lit un invariant du runtime (`inv-…`, `17-invariants.lisp`) n'est pas traduite. Le Lisp plie l'invariant tant qu'il tient, et `RuntimeInvariant>>break:` recompile les fonctions qui l'ont plié ; une traduction le garderait plié pour toujours.

Chaque module vient d'une traduction (`SysLispTranslator translateFunctions:module:helpers:`), relue et typée à la main :
- les paramètres et résultats qui sont des objets prennent `<arg: #s type: 'Oop'>` et `<returns: 'Oop'>` ;
- une adresse de champ devient une adresse d'octets par `(s + 24 as: 'Word')`, un entier étiqueté un objet par `as: 'Oop'` ;
- les accesseurs des structures du Lisp (`(vec-len v)`, `(set-vec-len! v n)`), que le Lisp compile en accès à la mémoire, deviennent `Memory at: v + 8` au décalage du champ (lu dans le miroir des structures) ;
- les accesseurs de la disposition des objets et les petites fonctions des primitives qu'il emploie (`oop-size`, `oop-byte-at`, `arg!`, `prim-return!`…, option `helpers:`) sont recopiés dans le module, sans `<lisp:>`. Le Lisp garde les siens pour ses autres appelants. Les plus courantes ont un corps typé une fois pour toutes (`SysLispTranslator typedHelpers` : `oop-at`, `st-int`, `arg!`, `prim-return!`…). Une autre fonction recopiée est `<inline>` quand son seul `^` est à la fin (le compilateur l'exige). Une fonction du fichier traduit qui est aussi recopiée (`prim-return!` dans `40-prims`) l'est seulement.

**Rien n'est activé au chargement du noyau.** Une redéfinition à chaud garde l'ancien code, et le Lisp recompile en entier chaque fonction qui inlinait une fonction du module. Activer `47-unicode` et les nombres :
- laisse 39 528 instructions mortes dans 80 fonctions (`run-prim4-in!` seule : 23 865) ;
- ajoute 91 000 instructions au code de la VM (393 651 → 484 542), soit environ 2 Mo de plus dans chaque image et chaque instantané. Les instantanés des répliques dépassaient le tas de 16 Mo des harnais.

C'est l'amorçage (ci-dessous) qui les met en place, à la construction, sans double. Les tests compilent aussi les modules, les comparent à la source Lisp d'origine (oracle) et font tourner le runtime sur l'une ou l'autre version le temps d'un test.

### Amorçage

Les modules du runtime sont compilés une fois pour toutes en un **objet de l'amorçage**, versionné avec les sources : `st/boot/runtime.sysobj`.
- **Production** : `SysRuntime objectText` (`SysCompiler>>writeObjectOf:named:on:`). Les modules sont compilés sans rien installer, en instructions symboliques : les appels, les globales Lisp, les cellules des modules, les chaînes et les bornes du tas y sont désignés par leur nom. L'objet ne dépend donc pas des adresses du runtime qui l'a produit. Une fonction y prend son nom Lisp (`<lisp:>`) ; les autres gardent `Module>>sélecteur`.
- **Format** : texte (`src/lang/bootobj.rs`), une ligne par instruction, le source de chaque module en tête (métadonnées de débogage : fichier `boot/Module`).
- **Lien depuis l'objet seul** (étape 10h-6, le défaut de `lang::compile_runtime` pour `st`, les harnais et la page web : `lang::link_object`) : le programme est fait des formes de l'en-tête (`BootObject::runtime_forms` : structures, globales avec leur valeur, appel des fonctions `init@` dans l'ordre) et du pilote. Toutes les fonctions viennent de l'objet ; ni le prélude ni `st/*.lisp` ne sont lus. Le seul appel hors de l'objet, `st-eval-lisp!` (compilateur Smalltalk écrit en Lisp, retiré en 10h-7), arrête le programme (trap 9). Les métadonnées ne gardent que le source des modules : aucune globale n'est pliée par du code Lisp, et les outils qui lisent une source Lisp du runtime (traducteur) ne s'appliquent plus (`SysLispTranslator hasRuntimeSources`).
- **Lien depuis le Lisp** (`ST_BOOT_LINK=lisp`, `lang::compile_runtime_from_lisp`, jusqu'à l'étape 10i ; programmes Lisp ajoutés au runtime, comparaison `object_link_matches_lisp_link`) : chaque fonction de l'objet remplace la définition Lisp de même nom. Celle-ci n'est ni compilée ni inlinée ; ses appelants appellent le code de l'objet.
  - Les fonctions des modules sans nom Lisp s'ajoutent ; leurs globales prennent une cellule et leur valeur en tête du niveau principal.
  - Les globales Lisp que l'objet écrit ne sont jamais pliées en constantes.
  - Une définition remplacée reste dans les métadonnées sous le nom `(lisp) NOM`, sans code : sa source sert d'oracle et de retour au Lisp (`use: #lisp for:`).
- **Les petites fonctions restent en Lisp** : quand le Lisp inlinerait la définition (prédicats et accesseurs : `bytes-obj?`, `frozen?`, `instr-count`…), elle est gardée. Un appel coûterait ce que l'inlining épargnait. Le code de l'objet l'appelle par son nom. Ces fonctions changeront de langage avec leurs appelants.
- **Plus d'étage 0** (étape 10h-7) : jusque-là, le runtime tout en Lisp (`ST_BOOT_LISP=1`) reproduisait aussi l'objet et servait de recours. Le runtime est maintenant toujours construit avec l'objet, et le **point fixe** est celui du système démarré sur lui (test `boot_object_is_a_fixed_point` de `tests/smalltalk.rs`).
- **Mise à jour** : un module changé fait échouer ce test, qui écrit l'objet obtenu à côté (`runtime.sysobj.new`). On le met à la place, on reconstruit, et le test doit repasser.
  - `st/boot/regen.sh` refait l'objet du noyau par le système démarré sur les objets en place (étape 10h-1) : le chargeur recompile les fichiers du noyau changés depuis l'objet, compilateur compris, puis `KernelObject text` recompile chaque fichier (20 s).
  - Quand le runtime en place ne démarre pas sur le nouvel objet du noyau (le noyau compte sur un changement du runtime), l'objet du runtime de transition est fait par le runtime en place démarré sur l'ancien objet du noyau, dont le chargeur recompile les fichiers changés ; puis l'objet définitif par le système reconstruit avec lui.
  - Un objet abîmé (le système ne démarre plus du tout sur lui : bytecodes, disposition) se reprend dans git (`git checkout <rév> -- st/boot`), ou une image préservée se recompile vers le nouveau runtime (recompilation croisée, `docs/migration-image.md`).
  - Une fonction Lisp remplacée se change dans son module, plus dans le Lisp.

Avec les neuf modules, l'objet compte 468 fonctions :
- 112 remplacent leur définition Lisp ;
- 164 sont propres aux modules ;
- 192 petites restent en Lisp.

Le code du runtime passe de 393 651 à 377 844 instructions.

### Objet du noyau compilé

Le noyau Smalltalk n'est plus compilé à chaque démarrage. Il est chargé depuis un **objet du noyau compilé**, versionné : `st/boot/kernel.stobj` (épique #299, étape 7).
- **Production** : `KernelObject text` (`st/kernel/99-xkernelobject.st`). Chaque fichier du noyau est analysé ; chacun de ses éléments est recompilé par le compilateur Smalltalk (`84-st*`), sans rien installer ni exécuter. Les méthodes sont compilées dans les classes du système en cours.
- **Contenu** (texte, une ligne par élément, dans l'ordre du chargement) : pour chaque fichier, sa taille et son hachage (`String>>hash`), puis :
  - classes, variables d'instance, méthodes ;
  - variables de classe, avec la méthode de leur valeur initiale ;
  - do-its et `Eval` ;
  - composites.
- **Méthodes** : champs, lignes, noms des temporaires, bytecodes en hexadécimal, un littéral par ligne :
  - entier, grand entier, flottant (bits), caractère ;
  - chaîne, symbole, tableau, octets ;
  - liaison d'une globale ou d'une variable de classe ;
  - bloc imbriqué.
- **Sources des méthodes** : un intervalle du fichier embarqué, ramené à la marge comme le fait `StParser>>sliceFrom:to:`.
- **Chargement** : un module du runtime, `SysRtKernel`, lié par l'objet de l'amorçage. Il remplace la compilation des sources au démarrage de `st`, des harnais et de la page web (`st-load-kernel-items!`).
  - L'objet arrive dans la VM comme l'élément de démarrage nommé `k` (`Vm::set_kernel_object`), que les VM enfants reprennent.
  - Une méthode est construite avec ses objets gardés dans les racines du runtime, puis installée par `method-install!` (vérifiée et gelée) ; un do-it est vérifié puis exécuté.
  - Un fichier changé depuis l'objet (taille, hachage), ou nouveau, est recompilé après le chargement par le compilateur Smalltalk du noyau chargé (`StLoader class >> reloadKernelFile:` : les variables de classe existantes gardent leur valeur). Les méthodes des fichiers inchangés qui le suivent sont ensuite réinstallées depuis l'objet, pour que leurs redéfinitions restent. L'objet est alors à refaire.
  - Avec `--kernel DIR` aussi (étape 10h-6) : les fichiers inchangés viennent de l'objet, les autres sont recompilés.
- **Point fixe** : le noyau chargé depuis l'objet redonne le même objet (`kernel_object_is_a_fixed_point`). Un fichier du noyau changé fait réécrire l'objet à côté (`kernel.stobj.new`).
- **Génération répartie** : `KernelObject text` partage les fichiers en 4 parts de taille de source voisine (`names:parts:`). Chaque part est faite dans une copie du système (`VmWorld new`), puis les sections sont remises dans l'ordre du chargement : le texte est le même qu'en un seul tenant (`textOfFiles:jobs:`, `99-kernelobject-jobs`). Cela fait 36 s au lieu de 96 sur une machine de 16 cœurs ; avec 8 parts, c'est 41 s, car les copies coûtent.
- **Dans git, sans fusion** : les deux objets sont les graines du démarrage quand le compilateur Lisp n'existe plus, donc ils restent versionnés. Le pilote `boot-object` (`.gitattributes`, déclaré par `st/boot/regen.sh --git`) garde notre côté à une fusion. `st/boot/regen.sh` refait ensuite les deux objets, et les points fixes de la CI signalent un objet oublié.

Le noyau compte 235 fichiers. L'objet fait 8,2 Mo (1,8 Mo compressé). Sa production prend 68 à 76 s, et le démarrage sans image passe de 3,9 à 2,75 s.

## Pragmas des fonctions

| Pragma | Sens | Lisp |
|---|---|---|
| `<inline>`, `<noinline>` | inliner toujours, jamais | décision de l'optimiseur ; `(return …)` pour l'empêcher |
| `<expand>` | corps recopié à l'appel ; ses noms libres sont les locaux de l'appelant | `define-syntax` (`run-slow` et ses voisines dans `run-fast!`) |
| `<constant>` | `^littéral`, remplacé par sa valeur | globale jamais écrite, pliée |
| `<safepoint>` | peut collecter | `(declare (gc-safe-point …))` |
| `<noCollect>`, `<oopResult>` (rend un `Oop`), `<barrier>`, `<staleOk>`, `<indirectSafe>` | déclarations des points sûrs, des racines et de la barrière | `gc-no-collect`, `oop-result`, `gc-barrier`, `gc-stale-ok`, `gc-indirect-safe` |
| `<args:returns:>`, `<arg:type:>`, `<returns:>`, `<var:type:>` | types (voir plus bas) | aucun : le Lisp n'a qu'un type |
| `<lisp: 'nom'>` | la fonction Lisp que celle-ci remplace (réglage par module) | |

Ces déclarations sont vérifiées comme des effets par les types (section suivante).

## Types machine et effets

Vérifiés par `SysTypeChecker check: aProgram` ou `SysTypeChecker problemsOf: source` (`st/kernel/99-xsystemtypes.st`, étape 2, #302). Le résultat est la liste des problèmes (`SysTypeProblem` : fonction, ligne, colonne, message), triés par position.

La vérification est **stricte et sans `any`** :
- un argument, une globale, un champ de structure ou un résultat sans type déclaré est un `Word` ;
- un temporaire non déclaré prend le type de ce qu'il reçoit ; s'il reçoit un objet sur un chemin et un mot sur l'autre, il faut le déclarer.

| Type | Sens |
|---|---|
| `Word` (= `Int64`), `Int8`… `UInt64` | entiers de taille fixe ; ils se mélangent librement, la VM calcule sur des mots |
| `Bool` | 0 ou 1 (comparaisons, `not`, `and:`) ; une condition accepte tout entier |
| `SmallInt` | entier étiqueté : un objet immédiat, qui ne bouge pas |
| `Oop` | objet du tas : il bouge à une collecte |
| `Fn` | adresse d'une fonction (`#nom`), pour `value:` |
| `Ptr<T>` | adresse d'un `T` hors du tas (`'abc'` est un `Ptr<UInt8>`) |
| nom d'une structure | adresse d'une structure (`Asm new`) |

Les déclarations reprennent les pragmas du typage du Smalltalk ([types.md](types.md)) :

| Pragma | Où |
|---|---|
| `<args: #('Oop' 'Word') returns: 'Oop'>`, `<args: #(…)>`, `<arg: #x type: 'Oop'>`, `<returns: 'Oop'>` | fonction |
| `<var: #t type: 'Ptr<UInt8>'>` | fonction (temporaires, de ses blocs compris) |
| `<global: #G type: 'Oop'>` | corps du module |
| `<field: #code type: 'Ptr<UInt8>'>` | corps de la structure |

**Conversions explicites** : `x as: 'Oop'`, `o as: 'Word'`, `w as: 'Ptr<UInt32>'`. Un objet ne passe pas dans un mot, ni l'inverse, sans conversion. Exceptions :
- un `Word` reçoit une adresse (pointeur, structure, fonction) ;
- les arguments d'un appel au Lisp, qui n'est pas typé, reçoivent tout.

**Arithmétique** :
- `objet + entier` est encore un objet (adresse d'un champ, qui bouge avec lui) ; `objet - objet` est un mot ;
- les opérations sur les bits et les comparaisons acceptent les objets (étiquettes, adresses) ;
- `*`, `quo:`, `rem:` ne prennent que des entiers ;
- `pointeur + entier` garde le type du pointeur ;
- un accès par un `Ptr<T>` doit avoir la largeur de `T` (`Memory u8At:` par un `Ptr<UInt32>` est refusé).

**Effets** : ils remplacent, pour le code du Smalltalk système, le lint des points sûrs du Lisp (`src/lang/lint/safepoints.rs`).
- **Peut collecter** :
  - une fonction `<safepoint>` ;
  - par propagation, toute fonction qui appelle une fonction qui collecte ;
  - un appel indirect, sauf dans une fonction `<indirectSafe>` ;
  - un `Lisp call:` d'une fonction qui collecte. Les faits du Lisp viennent de l'analyse du lint, écrits dans `st/kernel/99-xsystemfacts.st` (`SysLispFacts`) : fonctions qui collectent, qui rendent un objet, qui acceptent une valeur périmée, globales racines et transitoires.

  `<noCollect>` arrête la propagation.
- **Objet gardé à travers un point sûr** : après un appel qui peut collecter, un local qui tenait un objet est périmé ; le relire est un problème qui donne la ligne et la cause du point sûr. C'est aussi le cas d'un objet déjà évalué qui attend sur la pile pendant qu'un opérande suivant collecte (`Lisp call: 'f' with: o with: (Lisp call: 'gc-check!')`). Une nouvelle affectation rend le local frais.
  - L'analyse suit les chemins : branches réunies, retours et `Sys trap:` qui terminent un chemin, boucles refaites jusqu'au point fixe.
  - Une fonction `<staleOk>` (ou `int?`, `ptr?`… côté Lisp) accepte une valeur périmée en argument.
- **Racines** : une globale de type `Oop` doit être déclarée racine ou transitoire. Une transitoire relue après un point sûr est un problème, comme pour les globales Lisp (`Lisp at:`). Une globale Lisp qui reçoit un objet doit être une racine ou une transitoire du runtime.
- **Barrière** : un objet écrit en mémoire (`Memory at:put:`…) hors d'une fonction `<barrier>` est un problème. Passer par la barrière, comme `oop-at-put!` en Lisp.

Une fonction `<safepoint>`, `<constant>` ou `<expand>` n'est pas vérifiée elle-même. Une fonction `<expand>` l'est à son expansion (étape 3).

## Compilation

`SysCompiler` (`st/kernel/99-xsystemcompile.st`) compile un programme vers les instructions de la VM et l'installe comme une unité du compilateur Lisp :

```smalltalk
SysCompiler load: source named: 'unicode'.        "analyse, vérifie les types, compile, installe"
Lisp call: 'SysUnicode>>size:' with: 70000.       "4"
```

- **Noms vus du Lisp** : une fonction s'appelle `Module>>sélecteur`, une globale `Module.Nom`. Le Lisp les appelle et les lit comme les siennes, le débogueur Lisp les montre avec leurs lignes.
- **Depuis le Smalltalk, sans compiler de Lisp** (étape 10g) : `Lisp call: 'nom' with: args` appelle une fonction du runtime avec 0 à 4 `SmallInteger` et rend son mot ; `Lisp swapGlobal: 'nom' with: n` écrit une globale et rend l'ancienne valeur (refusé pour une globale pliée) ; `SysCompiler evaluate: '^Lisp call: ''heap-verify'''` compile le corps d'une méthode du dialecte en une unité courte, l'exécute et rend sa valeur. Une évaluation coûte une compilation, environ 13 millions d'instructions : pour un simple appel, `call:with:`.
- **Convention d'appel** du Lisp : arguments empilés, `Call`, locaux par `Alloc`, `Ret 1`. Une fonction sans `^` final rend 0. `and:` et `or:` rendent les valeurs du Lisp : 0 ou la valeur du bloc, la première valeur non nulle.
- **Installation** : le code est ajouté à la fin de celui de la VM, l'ancienne entrée d'une fonction redéfinie devient un saut vers la nouvelle (comme une unité Lisp), les métadonnées de débogage sont fusionnées. Les globales reçoivent des cases libres ; rechargé, un module garde la valeur de ses globales.
- **Compilation incrémentale** : un compilateur garde l'empreinte de chaque fonction installée (son source et ceux des fonctions qu'elle inline) ; un nouveau `load:named:` ne recompile que celles qui ont changé.
- **Optimisations** : constantes pliées (y compris `x + k1 + k2`), petites fonctions et `<inline>` inlinées (arguments constants ou locaux substitués), `<expand>` recopiées, compilation pour effet, `caseOf:` en table de sauts, `ifOverflow:` par les instructions à drapeau, lucarne sur la liste d'instructions.
- **Lisp** : `Lisp call:` est résolu à la compilation (nombre d'arguments vérifié) ; une globale Lisp pliée en constante par le compilateur Lisp ne peut pas être écrite (sa traduction fidèle est une fonction `<constant>`).
- Une erreur de type ou de dialecte lève `SysCompileError` avec la ligne et la colonne.

## Trois fonctions traduites

Les trois exemples complets, avec leurs types, sont dans `SysExamples` (`st/kernel/99-xsystem.st` : `unicodeSource`, `barrierSource`, `interpreterSource`). Ils sont analysés et vérifiés sans problème par `tests/sunit/sysdialect.st` et `tests/sunit/systypes.st`.

**Une feuille** (`47-unicode.lisp`, `u8-decode-raw`) :

```smalltalk
SysUnicode class >> decode: p size: n at: i [
  | b k c j ok d |
  b := Memory u8At: p + i.
  k := b < 128 ifTrue: [0] ifFalse: [b < 194 ifTrue: [-1] ifFalse: [b < 224 ifTrue: [1] ifFalse: [
         b < 240 ifTrue: [2] ifFalse: [b < 245 ifTrue: [3] ifFalse: [-1]]]]].
  Next := i + 1.
  (k <= 0 or: [i + k >= n]) ifTrue: [^b].
  c := b bitAnd: (k = 1 ifTrue: [31] ifFalse: [k = 2 ifTrue: [15] ifFalse: [7]]).
  j := 1. ok := true.
  [ok and: [j <= k]] whileTrue: [
    d := Memory u8At: p + i + j.
    (d >= 128 and: [d < 192]) ifTrue: [c := (c << 6) bitOr: (d bitAnd: 63)] ifFalse: [ok := false].
    j := j + 1].
  (ok and: [(k = 2 and: [c < 2048]) or: [(k = 3 and: [c < 65536])
    or: [(c >= 55296 and: [c < 57344]) or: [c > 1114111]]]]) ifTrue: [ok := false].
  ok ifFalse: [^b].
  Next := i + k + 1.
  ^c
]
```

**Le GC** (`10-object.lisp`, `wb-at!` : la barrière d'écriture) :

```smalltalk
SysBarrier class >> barrier: o slot: p value: v [
  <barrier>
  <args: #('Oop' 'Oop' 'Oop')>
  (v >= NurLo and: [v < NurHi and: [o < SthEnd and: [o >= SthBase]]]) ifTrue: [self remember: o slot: p].
  (ByN ~= 0 and: [(Lisp call: 'by?' with: v) ~= 0 and: [o < SthEnd and: [o >= SthBase]]])
    ifTrue: [self remember: o slot: p].
  o < PermHi ifTrue: [Lisp call: 'perm-note!' with: o with: v].
  GcMarking ~= 0 ifTrue: [Lisp call: 'gc-shade-at!' with: o with: p with: v]
]
```

**L'interpréteur** (`10-object.lisp`, `mc-probe` : le cache global des méthodes) :

```smalltalk
SysInterp class >> probe: cls selector: sel [
  | i e |
  i := (cls bitXor: sel) >> 4 bitAnd: self mcSize - 1.
  e := McData + (i << 5).
  ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
    ifTrue: [^Memory at: e + 16].
  e := McData + ((i bitXor: 1) << 5).
  ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
    ifTrue: [^Memory at: e + 16].
  ^0
]
```

## Outils sur le runtime

**Changer une fonction à chaud.** `RuntimeUpdate module: #SysRtGc method: 'flLargest [ … ]'` remplace une méthode d'un module du runtime (`SysRuntimePatch`, `99-xsystemzupdate.st`).
- Le module est réduit à la méthode, aux fonctions qu'elle atteint et à ses constantes, puis vérifié par les types : un problème refuse tout.
- Il est compilé par `SysCompiler`, et l'entrée du nom Lisp de la fonction devient un saut vers la nouvelle version (`LispEnvironment instructionAt:put:`, aucun Lisp compilé). Une fonction encore servie par son Lisp et inlinée par d'autres fonctions Lisp est refusée.
- `validate`, `apply` et `validateAndApply` passent par des VM enfants.
- Les autres formes : `RuntimeUpdate named: 'nom' transfer: 'corps'` (transfert de l'état d'un service, corps d'une méthode du dialecte exécuté par `SysCompiler evaluate:`) et `RuntimeUpdate breaking: #(#noProfiler)` (invariants rompus). La forme Lisp (`named:lisp:`) n'existe plus.
- Le nouveau texte garde son pragma `<lisp:>`. Une aide sans nom Lisp (inlinée) se change par ses appelantes.
- L'entrée de l'objet de l'amorçage ne reprend pas son code : remettre le texte d'origine laisse un renvoi vers une unité qui le compile.

**Miroirs.** `RuntimeModuleMirror named: #SysRtGc` et `RuntimeFunctionMirror named: 'fl-largest'` (ou `'SysRtGc>>flHead:'`) sont définis dans `99-xsystemztools.st`. Une fonction donne :
- `source`, `signature` (types des pragmas) et `lispName` ;
- `state` : `#boot` (code de l'objet de l'amorçage), `#patched` (renvoi d'une mise à jour), `#lisp` (Lisp d'origine) ou `#inlined` (aide sans nom Lisp) ;
- `callers` et `callees` : fonctions des modules et fonctions Lisp ;
- `originalLisp` ;
- `updateTo:` : la `RuntimeUpdate` qui la remplace.

**Navigateur.** L'application « Fonctions du runtime » (`RuntimeBrowser`, catégorie Développement) affiche les modules, les fonctions et le source.
- `l` : Lisp d'origine ; `c` : appelantes ; `e` : appelées ; `/` : chercher une fonction.
- Ctrl-S vérifie le texte modifié par les types, le valide dans des VM enfants, puis l'applique.
- `b` : point d'arrêt sur la fonction ; `h` : ses passages.

**Points d'arrêt.** `RuntimeBreakpoint on: 'send-dnu-message!'` (ou un miroir) ; `install` et `remove`, ou `during: [ … ]` qui rend les passages.
- Le runtime ne s'arrête pas dans la VM où tourne l'outil : chaque passage est noté sans arrêter, dans le tampon des sondes, puis lu par `RuntimeProbe drain`.
- Un passage (`RuntimeBreakpointHit`) donne :
  - `arguments` : les trois premiers ; un objet est retrouvé par son oid parmi les classes, les sélecteurs et les méthodes ;
  - `caller` : un miroir du runtime ou un miroir Lisp ;
  - `line` et `sourceLine` : pour une appelante servie par un module, la ligne de son source Smalltalk système.
- Posé, l'entrée du nom Lisp saute à une enveloppe, un module du dialecte (`SysBreakpointN`) qui note puis appelle la version compilée de la fonction (une mise à jour du texte actuel) ; retiré, elle saute de nouveau à cette version.
- Un appel inliné, par le Lisp ou par l'objet de l'amorçage (`old-skip`, petites fonctions), ne passe pas par le point.

**Profil du runtime.** `st --profile-callgrind FICHIER` attribue chaque instruction de la VM à sa fonction.
- Une fonction d'un module du runtime y est nommée `SysRtInterp>>runFast (run-fast!)`.
- Le source Smalltalk système de chaque module est écrit dans `FICHIER.sources/boot/Module.st`, avec un chemin absolu dans le profil : `callgrind_annotate` et KCachegrind montrent le coût par ligne du source Smalltalk système.
