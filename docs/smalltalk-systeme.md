# Smalltalk système

Le dialecte dans lequel le runtime sera écrit à la place du Lisp bas niveau (épique #299). C'est la syntaxe de Smalltalk, sans objets ni envois dynamiques. Il sera compilé directement en instructions de la VM (étape 3, #303), avec la convention d'appel du Lisp pour que les deux coexistent pendant la migration (étape 4, #304), et typé par des types machine (étape 2, #302).

Cette page décrit le dialecte et son analyse (étape 1, #301). L'inventaire du Lisp du runtime, dont chaque trait a ici son équivalent, est dans [journal/runtime-smalltalk.md](journal/runtime-smalltalk.md).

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
| `Memory at: p compareAndSwap: old with: new`, `at:atomicSwap:`, `at:atomicAdd:` | `atomic-cas!`, `atomic-swap!`, `atomic-add!` |
| `Memory heapBase`, `heapEnd`, `framePointer` | `heap-base`, `heap-end`, `frame-pointer` |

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
| `Sys clock`, `idle`, `idleQuiet`, `inputReady` | `clock`, `idle`, `idle-quiet`, `input-ready` |
| `Sys enableInterrupts`, `disableInterrupts`, `raise: v`, `handler: f at: v`, `interruptKey: k`, `quantum: n` | `sti`, `cli`, `raise`, `set-handler`, `set-irq-key`, `set-quantum` |
| `Sys print: x`, `putChar: c`, `readKey`, `flush`, `terminalSize` | `print`, `putchar`, `readkey`, `flush`, `termsize` |
| `Float add: a to: b`… `fromInteger:`, `truncated:`, `math:of:`, `binary:of:and:`, `print:into:`, `read:` | `f+`…, `int->float`, `float->int`, `fmath`, `fbin`, `float->text`, `text->float` |
| `f value: a value: b` (`f` local qui tient une fonction) | `(call f a b)` |

Un message que l'opération ne connaît pas est refusé (`Memory ne connaît pas foo:`).

## Coexistence avec le Lisp

Pendant la migration, une fonction du Smalltalk système appelle le Lisp par son nom, et en lit les globales :

```smalltalk
Lisp call: 'rs-add!' with: o
Lisp at: 'gc-stack'
Lisp at: 'ip-sp' put: sp
```

Le nom est une chaîne littérale. L'étape 4 les résout à la compilation, sans coût à l'exécution. Elle fait aussi l'inverse : une fonction du Smalltalk système appelée depuis le Lisp.

## Pragmas des fonctions

| Pragma | Sens | Lisp |
|---|---|---|
| `<inline>`, `<noinline>` | inliner toujours, jamais | décision de l'optimiseur ; `(return …)` pour l'empêcher |
| `<expand>` | corps recopié à l'appel ; ses noms libres sont les locaux de l'appelant | `define-syntax` (`run-slow` et ses voisines dans `run-fast!`) |
| `<constant>` | `^littéral`, remplacé par sa valeur | globale jamais écrite, pliée |
| `<safepoint>` | peut collecter | `(declare (gc-safe-point …))` |
| `<noCollect>`, `<oopResult>`, `<barrier>`, `<staleOk>`, `<indirectSafe>` | déclarations des points sûrs, des racines et de la barrière | `gc-no-collect`, `oop-result`, `gc-barrier`, `gc-stale-ok`, `gc-indirect-safe` |

L'étape 2 remplace ces déclarations par des effets vérifiés par les types : un objet gardé à travers un point sûr y devient une erreur de type.

## Trois fonctions traduites

Les trois exemples complets, analysés par les tests, sont dans `tests/sunit/sysdialect.st` (`SysDialectTest class >> unicodeSource`, `barrierSource`, `interpreterSource`).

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
  i := (cls bitXor: sel) >> 4 bitAnd: McSize - 1.
  e := McData + (i << 5).
  ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
    ifTrue: [^Memory at: e + 16].
  e := McData + ((i bitXor: 1) << 5).
  ((Memory at: e) = cls and: [(Memory at: e + 8) = sel and: [(Memory at: e + 24) = McEpoch]])
    ifTrue: [^Memory at: e + 16].
  ^0
]
```
