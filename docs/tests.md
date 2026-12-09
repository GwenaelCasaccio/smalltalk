# Écrire des tests en Smalltalk

Le framework de tests fait partie du noyau : il est disponible partout (CLI, shell, bureau).
Un test est une méthode `test…` d'une sous-classe de `TestCase`. Les tests Lisp (`lisp --test`,
runtime Smalltalk, depuis le bureau) : voir [Tests Lisp](#tests-lisp).

```smalltalk
TestCase subclass: StackTest [
  | stack |
  setUp [ stack := OrderedCollection new ]
  testPush [ stack addLast: 3. self assert: stack size equals: 1 ]
  testEmptyPop [ self should: [stack removeLast] raise: Error ]
]

Eval [ StackTest run report displayNl ]
```

## Lancer les tests

```sh
st --test stack-test.st                        # rapport ; code de sortie 0 si tout passe, 1 sinon
st --test --test-filter 'Stack*>>testPush*' stack-test.st
st --test --junit rapport.xml stack-test.st    # JUnit XML (CI)
st --test                                      # tous les tests du système
```

`--test` lance les classes de test définies par les fichiers donnés. Depuis un shell (REPL ou
bureau) :

| Commande | Effet |
|---|---|
| `test class: StackTest` | les tests d'une classe (ou de son nom) |
| `test all` | tous les tests du système |
| `test matching: 'Stack*>>testP*'` | tests dont `Classe>>sélecteur` correspond au motif |
| `test tagged: #slow` | tests portant ce tag |
| `test failed` | relance ce qui n'est pas passé la dernière fois |
| `test last` | le dernier résultat |

Dans le dépôt, les fichiers `tests/sunit/*.st` sont lancés par `cargo test --test smalltalk
smalltalk_suites` (`SUNIT_ONLY=nom` : quelques fichiers ; `SUNIT_VERBOSE=1` : rapport de chacun).

### Dans le bureau

L'application « Recette (tests) » (F10, Applications, `R`) montre les tests dans un arbre, les lance
en arrière-plan (`r` la sélection, Ctrl-R tout, `f` les échecs), affiche l'issue de chacun, va au
code (`b`), relance un test sous le débogueur (`d`) et peut surveiller le code (`w` : tout
changement relance). Voir [`bureau.md`](bureau.md#recette-tests).

## Cycle d'un test

- Chaque test a sa propre instance : `setUp`, la méthode, puis `tearDown` (toujours, même après un
  échec, une erreur ou un délai dépassé).
- Chaque test tourne dans son propre processus, avec un délai (`defaultTimeoutMs` de la classe,
  5000 ms ; `<timeout: 200>` sur une méthode). Au-delà, le processus est terminé et le test a le
  statut « délai dépassé ».
- La sortie du Transcript est capturée par test (`outcome output`) : elle n'encombre pas le rapport.

## Vérifications fluentes

```smalltalk
(self expect: total) to equal: 42.
(self expect: name) not to beNil.
(self expect: list) to include: 3; haveSize: 4.
(self expect: 'bonjour') to startWith: 'bon'; matchRegex: 'j.*r$'.
(self expect: [1 / 0]) to raise: ZeroDivide withMessage: 'division by zero'.
(self expect: [stack push: 1]) to change: [stack size] by: 1.
(self expect: x) to match: (Is greaterThan: 3) & (Is lessThan: 10).
```

`to` et `be` ne font que lier la phrase ; `not` inverse la vérification. Une cascade porte sur la
vérification : `(self expect: x) to beAtLeast: 1; beAtMost: 5` (pas `; to beAtMost: 5`, qui n'est
pas une cascade valide).

Critères : `equal:`, `beIdenticalTo:`, `beNil`, `beTrue`, `beFalse`, `beKindOf:`, `beMemberOf:`,
`respondTo:`, `beGreaterThan:`, `beLessThan:`, `beAtLeast:`, `beAtMost:`, `beBetween:and:`,
`include:`, `includeAll:`, `haveSize:`, `beEmpty`, `startWith:`, `endWith:`, `containText:`,
`matchRegex:`, `allSatisfy:`, `satisfy:` (`satisfy:description:`), `match:`. Pour un bloc :
`raise:`, `raise:withMessage:`, `raise:satisfying:`, `change:`, `change:by:`, `change:from:to:`.

Un échec dit ce qui était attendu et ce qui a été obtenu :

```
attendu : égal à (1 3 4 5 )
obtenu : (1 2 3 4 )
différence (- attendu, + obtenu) :
  1
+ 2
  3
  4
- 5
```

Les textes de plusieurs lignes et les collections sont comparés ligne à ligne.

### Critères composables

`Is` fabrique les critères (`Matcher`) : `Is equalTo:`, `identicalTo:`, `anything`, `nilValue`,
`notNilValue`, `kindOf:`, `greaterThan:`, `between:and:`, `including:`, `withSize:`, `empty`,
`startingWith:`, `containingText:`, `matchingRegex:`, `everyElement:`, `satisfying:description:`,
`allOf:`, `anyOf:`, `not:` ; ils se combinent par `&`, `|` et `not`. Un critère à soi : une
sous-classe de `Matcher` (`matches:`, `description`, au besoin `mismatchOf:`) ou
`Is satisfying: [:v | …] description: 'pair'`.

### Vérifications simples

`assert:`, `assert:description:`, `deny:`, `assert:equals:`, `assert:matches:`, `should:raise:`,
`shouldnt:raise:`, `fail:`, `skip:` (test ignoré).

## Issues

`TestCase run` (ou `TestSuite run`) rend un `TestResult` : `report` (les tests qui ne passent
pas, puis le résumé), `summary`, `isSuccess`, `failures`, `errors`, `skipped`, `problemSuite`
(suite des tests à relancer). Chaque issue (`TestOutcome`) donne son statut, son message, l'endroit
(`StackTest>>testPush ligne 2`, lignes comptées depuis l'en-tête de la méthode) et la pile.

Statuts : réussi, échec (vérification fausse), erreur (exception), ignoré, échec attendu,
réussi alors qu'il devait échouer, délai dépassé.

## Choisir les tests

- `TestSuite all` : tous les tests du système (classes non abstraites).
- `aClass suite`, `TestSuite forClasses: {A. B} named: 'nom'`.
- `suite matching: 'Stack*>>testPush*'` (motif sur `Classe>>sélecteur`), `tagged: #slow`,
  `withoutTag: #slow`, `select: [:test | …]`.

Tags : `<tag: #slow>` sur une méthode, `tags` côté classe pour tous ses tests.

## Classes abstraites

Une classe dont `isAbstract` (côté classe) est vrai n'a pas de tests à elle ; ses sous-classes en
héritent :

```smalltalk
TestCase subclass: CollectionContract [
  CollectionContract class >> isAbstract [ ^self == CollectionContract ]
  testNotEmpty [ self deny: self subject isEmpty ]
]
CollectionContract subclass: ArrayContract [ subject [ ^#(1 2) ] ]
```

## Tests paramétrés

Une méthode `test…:` à un argument avec `<data: #sélecteur>` est lancée une fois par donnée :

```smalltalk
squares [ ^#(#(2 4) #(3 9)) ]
testSquare: pair [ <data: #squares> self assert: pair first squared equals: pair last ]
```

## Échecs attendus

`expectedFailures` (côté classe) liste les sélecteurs de tests qui doivent échouer ; s'ils
réussissent, c'est un échec.

## Mocks

Un mock remplace un collaborateur : il note les messages reçus et répond ce qu'on lui a préparé.
Les blocs de `when:` et `verify:` contiennent un envoi ordinaire au mock (il y est seulement noté) :

```smalltalk
testRename [
  | repo log user |
  repo := self mock: 'repo'.
  log := self mock: 'log'.
  user := Dictionary new.
  self when: [repo find: 3] answer: user.
  (UserService on: repo log: log) rename: 3 to: 'Bob'.
  self verify: [repo save: user] times: 1.
  self verify: [log info: Any].
  self verifyNever: [log warn: Any].
  self verifyInOrder: [repo find: 3. repo save: user]
]
```

| Créer | |
|---|---|
| `self mock: 'nom'` | répond nil à un message non préparé |
| `self strictMock: 'nom'` | un message non préparé fait échouer le test |
| `self mock: 'nom' of: UneClasse` | refuse les messages que la classe ne comprend pas |

| Préparer (la réponse la plus récente qui correspond l'emporte) | |
|---|---|
| `self when: [m find: 3] answer: x` | rend `x` |
| `self when: [m at: Any put: Any] do: [:k :v \| …]` | exécute le bloc (0 argument ou ceux du message) |
| `self when: [m delete: Any] raise: ZeroDivide` | signale l'exception |
| `self when: [m next] answerInSequence: #(1 2 3)` | 1, 2, 3, 3… |

| Vérifier | |
|---|---|
| `self verify: [m save: x]` | reçu au moins une fois |
| `self verify: […] times: 2`, `atLeast: 2`, `atMost: 2` | nombre de fois |
| `self verifyNever: [m delete: Any]` | jamais reçu |
| `self verifyInOrder: [a open. b write: Any. a close]` | dans cet ordre (d'autres messages peuvent s'intercaler) |
| `self verifyNoMoreInteractions: m` | tout ce que `m` a reçu a été vérifié |

Arguments attendus : une valeur (comparée par `=`, un mock par identité), `Any`, un critère
(`Is greaterThan: 3`, `Arg kindOf: String`, `Arg that: [:x | x even]`), ou une capture
(`c := Arg capture` puis `c value`, `c values`).

Un mock répond seul aux messages de base qu'on ne lui a pas préparés (`=`, `hash`, `isNil`,
`notNil`, `yourself`, `printString`) : il peut aller dans un `Set` ou être affiché.

## Remplacer une méthode le temps d'un test

```smalltalk
self stubToday: (Date year: 2030 month: 1 day: 2).
self stub: Fs class selector: #read: answer: 'contenu'.
self stub: Repository selector: #find: do: [:id | Dictionary new].
self stub: aConnection selector: #send: raise: SocketError.      "seulement cet objet"
spy := self spy: Mailer selector: #deliver:.                      "l'original répond"
… code testé …
(self expect: spy callCount) to equal: 1.
(self expect: spy lastArguments) to equal: {message}.
self replaceGlobal: #Config with: testConfig.
```

La cible est une classe (toutes ses instances ; `Date class` pour une méthode de classe) ou un
objet (lui seul). Le bloc de `stub:selector:do:` reçoit rien, les arguments du message, ou le
receveur puis les arguments. Tout est rétabli après le test, même après un échec ou un délai
dépassé. Rien n'est compilé ni noté dans le journal des modifications.

Limites : les messages compilés en ligne (`ifTrue:`, `whileTrue:`, `and:`, `==`…) et les
opérations arithmétiques entre petits entiers (`+ - * < > <= >= = ~=`) ne passent pas par les
méthodes ; ne remplacez pas ce dont le framework a besoin (`perform:withArguments:`,
`Transcript`…).

## Nettoyages et processus

`self addCleanup: [ … ]` : exécuté après `tearDown` (le dernier ajouté d'abord), même après un
échec. Les processus créés par un test et encore vivants à sa fin sont terminés (signalé dans la
sortie du test) ; `checksProcesses` (côté classe) → `true` en fait un échec.

## Scénarios Gherkin

Un fichier `.feature` décrit le comportement attendu en phrases (mots-clés anglais) :

```gherkin
Feature: Shopping cart
  Background:
    Given an empty cart

  Scenario: Add items
    When I add 2 "apple"
    Then the cart has 2 items

  Scenario Outline: Several fruits
    When I add <n> "<fruit>"
    Then the cart has <n> items
    Examples:
      | n | fruit  |
      | 1 | apple  |
      | 3 | banana |
```

Les phrases sont reliées à du code par des **définitions d'étapes** : des méthodes d'une sous-classe
de `StepDefinitions`, marquées par un pragma qui donne l'expression :

```smalltalk
StepDefinitions subclass: CartSteps [
  | cart |
  emptyCart [ <given: 'an empty cart'> cart := OrderedCollection new ]
  add: n of: fruit [ <when: 'I add {int} {string}'> n timesRepeat: [cart add: fruit] ]
  check: n [ <then: 'the cart has {int} item(s)'> (self expect: cart) to haveSize: n ]
]
```

```sh
st --test cart-steps.st cart.feature
```

Expressions : `{int}`, `{string}` (entre guillemets, rendue sans eux), `{word}` (sans blanc), `{}`
(n'importe quoi), `(s)` (texte optionnel), `a/an` (alternatives), `\{` (accolade littérale). Un type
à soi : `StepParameterType register: (StepParameterType name: 'color' regex: 'red|green'
transformer: [:s | s asSymbol])` puis `{color}`.

- Une table ou une doc string qui suit une étape arrive en dernier argument (table :
  `GhDataTable`, avec `hashes`, `rows`, `rowsHash` ; doc string : son texte).
- Une instance de chaque classe d'étapes par scénario : ses variables d'instance durent le temps du
  scénario. Entre classes : `self context at: #cart put: …`, ou `self stepsOf: AutreSteps`.
- `setUp`/`tearDown`, `beforeScenario: aPickle` / `afterScenario: aPickle` (nom, tags), et tout ce
  qu'a un `TestCase` : `expect:`, mocks, stubs, `addCleanup:`.
- Une étape non définie fait échouer le scénario avec un squelette de méthode à compléter ; une étape
  qui correspond à deux définitions est ambiguë ; `self pending` marque une étape à écrire.
- `@isolated` sur un scénario : il tourne dans un conteneur.
- Sans méthode : `CartSteps given: 'a cart with {int} apples' do: [:steps :n | …]`.

En Smalltalk : `FeatureRunner new runFile: 'cart.feature'`, `runDirectory: 'features'`,
`(FeatureRunner new tags: '@smoke and not @slow'; yourself) runSource: texte uri: 'x.feature'`.
Chaque scénario est un test : même rapport, même JUnit. Dans le dépôt : `tests/features/*.feature`
avec les étapes de `tests/features/*.st` (`cargo test --test smalltalk smalltalk_features`).

## Étapes prêtes à l'emploi

Ces phrases marchent dans tout scénario, sans définition à écrire :

| Bureau (écran en mémoire) | |
|---|---|
| `Given a desktop` / `Given a desktop of 110x34` | un bureau neuf |
| `When I open the application "Workspace"` | par son nom dans le lanceur |
| `When I type "3 + 4"` | caractères tapés |
| `When I press "Ctrl-P"` / `"Enter"` / `"Ctrl-X Ctrl-S"` | touches nommées comme dans les menus |
| `When I press "Down" 3 times`, `When I click at 10,5`, `When I wait 500 ms` | |
| `Then the screen shows "3 + 4 7"` / `does not show "…"` | à l'échec : l'écran entier |
| `Then the active window is "…"`, `title contains "…"`, `there are 2 windows` | |

| Fichiers (répertoire temporaire du scénario, retiré à la fin) | |
|---|---|
| `Given a file "a.txt" containing:` + doc string, ou `containing "x"` | |
| `Given an empty file "a.txt"`, `Given a directory "src"` | |
| `Then the file "a.txt" exists` / `does not exist` / `contains "x"` / `contains exactly:` | |

| Code et commandes | |
|---|---|
| `When I evaluate:` + doc string, `When I evaluate "3 + 4"` | code Smalltalk |
| `When I run the command "ls"` | commande des shells |
| `Then the result is "7"`, `the result prints as:`, `the result displays as "…"` | |
| `Then an error "division by zero" is signaled` | |
| `Then the output contains "…"`, `the output is:` | Transcript et texte de la commande |

| Conteneurs | |
|---|---|
| `Given a container` | conteneur remis à zéro depuis le système courant |
| `When I evaluate in the container "…"` | |
| `Then the container answers "4"`, `reports "division by zero"`, `the host has no global "X"` | |

## Isolation

Un test marqué isolé tourne dans un conteneur remis à zéro depuis le système courant : rien de ce
qu'il fait (globales, classes, méthodes, objets) ne reste après lui. Toute une classe :
`isolated` côté classe → `true` ; une méthode : `<isolated>` (ou `<tag: #isolated>`) ; un scénario : `@isolated`. Coût : environ 0,1 s par test.
Dans un conteneur, pas de `Delay` ni de tranches de temps : le délai est la limite de temps du
conteneur.

## Tests Lisp

Les programmes Lisp (`src/lang`, le runtime Smalltalk `st/*.lisp`) ont leur propre lanceur,
`lisp --test` (`src/lang/test.lisp`). Un test est une fonction sans paramètre dont le nom commence
par `test-` :

```lisp
(define (sq x) (* x x))

(define (test-squares)
  (expect-eq (sq 3) 9)
  (expect (> (sq 2) 3)))
```

```
$ lisp --test carres.lisp
1 tests, 2 expectations: ok
```

Un échec donne `source:ligne`, la forme et les valeurs ; toutes les vérifications d'un test sont
faites, même après un échec. Avec `(expect-eq (sq 3) 10)` à la ligne 5 :

```
FAIL test-squares
  carres.lisp:5: (expect-eq (sq 3) 10)
    got 9, expected 10
1 tests, 2 expectations: 1 failed
```

Code de sortie : 0 si tout passe, 4 s'il y a un échec.

### Vérifications

| Forme | Vérifie |
|---|---|
| `(expect c)` | `c` non nul |
| `(expect-eq obtenu attendu)` / `(expect-ne a b)` | égalité (ou différence) de mots |
| `(expect-in v bas haut)` | `bas <= v <= haut` |
| `(expect-str obtenu attendu)` | chaînes (les deux sont montrées) |
| `(expect-bytes p q n)` | `n` octets en mémoire (en hexadécimal, 16 au plus) |
| `(expect-error "motif" f)` | appeler `f` lève une erreur de la VM qui contient `motif` (`"division"`, `"trap 2"`…) |

### Isolation

Chaque test tourne dans une **copie de la VM** prise après le niveau principal du programme. Une
erreur de la VM (division par zéro, dépassement, `trap`, adresse hors limites) ne fait échouer que
son test, avec l'erreur et la pile d'appels ; ce qu'un test change (globales, mémoire) ne touche pas
les suivants. Un budget d'instructions par test (`--test-budget N`, 2 milliards par défaut) arrête une
boucle sans fin. Ce qu'un test écrit ne sort pas ; `--no-isolate` lance tout dans la même VM
(sorties visibles, mais une erreur arrête la suite).

### Organisation

- `test-setup` et `test-teardown` (sans paramètre) : appelées autour de chaque test de la même source.
- `(test-skip "raison")` : le test s'arrête, compté comme ignoré (`SKIP test-x: raison`).
- `--only TEXTE` : seulement les tests dont le nom contient `TEXTE`.
- `--junit fichier.xml` : rapport JUnit (une suite par source).
- Les noms du lanceur sont `test-run!`, `test-skip`, `test-setup`, `test-teardown`, `expect…` et
  `tr-…` : ne pas en définir d'autres sous ces noms.

### Doublures

Elles remplacent une fonction le temps d'un test, par compilation à chaud (les fonctions qui
l'avaient inlinée sont recompilées) ; elles disparaissent avec la copie du test.

```lisp
(define (test-out-of-memory)
  (stub-value! "malloc" 0)              ; malloc rend toujours 0
  (expect-error "trap 2" make-big-table))

(define (test-counts-calls)
  (spy! "helper")                       ; compte et garde les arguments
  (run-something)
  (expect-eq (spy-count "helper") 2)
  (expect-eq (spy-arg "helper" -1 0) 42)) ; premier argument du dernier appel
```

`(stub! "f" "g")` fait appeler `g` à la place de `f` ; `unstub!`, `unstub-all!` les retirent (utile
seulement avec `--no-isolate`). `lisp --test` compile **sans inlining** pour qu'une doublure atteigne
aussi les appels écrits dans le test lui-même ; `--inline` compile comme sans `--test`.

### Propriétés

Une propriété est une fonction d'un argument qui rend non nul si elle tient ; `expect-property` la
vérifie sur 100 valeurs tirées d'un générateur, des plus petites aux plus grandes, puis **réduit** le
premier contre-exemple (la valeur la plus simple qui la met encore en défaut) :

```lisp
(define (sum-small v) (< (sum v) 100))
(define (test-sums)
  (expect-property (gen-vec (gen-int 0 50) 20) sum-small))
```

```
  props.lisp:3: (expect-property (gen-vec (gen-int 0 50) 20) sum-small))
    falsified by [43 7 50] (case 17 of 100, 3 shrinks, seed 1)
```

| Générateur | Valeurs | Réduites vers |
|---|---|---|
| `(gen-int lo hi)` | entiers de `[lo, hi]`, les bornes et 0 plus souvent | 0 (ou la borne la plus proche), par moitiés |
| `(gen-vec g max)` | `vec` de 0 à `max` valeurs de `g` | moins d'éléments, éléments réduits |
| `(gen-string max)` | chaînes de 0 à `max` lettres minuscules | plus courtes, lettres vers `a` |

Les tirages sont déterministes : la graine (`--seed N`, 1 par défaut) est mêlée au nom du test,
chaque test a sa suite de valeurs, la même à chaque lancement ; `--cases N` change le nombre de
valeurs. Les valeurs tirées vivent dans une arène le temps de leur cas : une propriété ne doit pas en
garder une, et doit rendre ce qu'elle alloue (elle tourne des centaines de fois). Une erreur de la VM
dans la propriété fait échouer le test sans réduction. La réduction est gloutonne : elle s'arrête sur
un minimum local (`[43 7 50]` plutôt que `[50 50]`).

Exemples : `tests/lisptest/properties.lisp` (vec, table de hachage comparée à un modèle, tampons,
écriture des entiers : elle a trouvé que `sb-int!` débordait pour le plus petit entier),
`tests/st/12-floattag.lisp` (étiquettes des flottants et des entiers du runtime).

### Couverture

`lisp --test --coverage` ajoute les lignes exécutées de chaque source, prélude compris (sans le
lanceur), copies des tests comprises :

```
coverage: 417/858 lines (48.6%)
  stdlib.lisp: 203/280 lines (72.5%), not run: 64-65 98 109-137 …
  tests/lisptest/stdlib.lisp: 54/54 lines (100.0%)
```

Une ligne compte si l'une de ses instructions a tourné ; les plages « not run » sont des lignes de
code consécutives. `--coverage-lcov fichier` écrit le détail au format LCOV (éditeurs, `genhtml`).
La couverture coupe le JIT : l'interpréteur note chaque instruction (environ 1,4 fois le temps de
l'interpréteur seul, 10 fois celui du JIT) ; sans l'option, rien ne change. Elle vaut pour tout le
lancement, pas test par test.

### Tests du runtime Smalltalk

`tests/st/*.lisp` sont des suites lancées **dans le runtime** (`st/*.lisp` chargé) par le harnais
`runtime_programs` (`cargo test --release --test smalltalk runtime_programs`). Le niveau principal
(`(om-init! …)`, classes, objets de départ) tourne une fois, puis chaque test dans une copie : il part
de cet état. Un test qui dépend de ce qu'un autre a fait (un même graphe suivi à travers plusieurs
collectes) doit les réunir en un seul test. Le runtime y est compilé avec l'inlining, comme `st`. Un
`.txt` à côté donne le début attendu du texte écrit par le niveau principal. Lancer aussi sous les
variantes du GC et du JIT (`ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_GC_STEP=200 ST_GC_YOUNG=65536`,
`ST_JIT_THRESHOLD=1`).

Les doublures y servent à atteindre les chemins d'erreur : `tests/st/55-gc-doubles.lisp` empêche
l'ancien tas de grandir (`stub-value! "heap-grow!" 0`) et attend le tas plein (`trap 2`).

### Depuis Smalltalk et le bureau

```smalltalk
(Lisp runTests: 'tests/lisptest/stdlib.lisp') summary.
Lisp runTests: '(define (test-a) (expect-eq 1 1))' named: 'essai.lisp'.
```

Chaque test devient un `LispTest` (un test du framework) qui tourne dans une VM imbriquée ; son issue
vient du rapport : passé, échec (endroit `fichier:ligne`, détails), erreur de la VM (message, pile
Lisp), ignoré. Dans **Recette (tests)**, « Lisp : fichier de tests… » ajoute un fichier `.lisp` à
l'arbre ; « Aller au code » ouvre l'éditeur à la ligne de l'échec ; « Déboguer » ouvre la session Lisp
du test, lancé sans copie et arrêté sur son erreur (Mise au point Lisp).

## Tests golden ou framework ?

Les programmes `tests/stl/*.st` comparent leur sortie à un `.txt` : ils restent la bonne forme pour
vérifier le framework lui-même, ou une sortie exacte (affichage, rapport). Pour le reste, préférer
le framework : un échec dit quel test, à quelle ligne, et ce qui était attendu.

Migrer un programme golden (`47-date` → `tests/sunit/date.st`, `22-sorted` → `tests/sunit/sorted.st`) :
1. une classe de test, une méthode par groupe de vérifications du programme ;
2. chaque `x printNl` dont la ligne attendue est `v` devient `(self expect: x) to equal: v`
   (`printString` pour comparer un affichage) ;
3. les boucles qui calculaient un drapeau `ok` vérifient chaque élément (l'échec dit lequel) ;
4. les listes de cas deviennent des tests paramétrés (`<data: #cas>`) ;
5. retirer le `.st` et le `.txt` de `tests/stl`.

## Pièges

- Une cascade porte sur le receveur du dernier message : `(self expect: x) to beAtLeast: 1;
  beAtMost: 5` (pas `; to beAtMost: 5`).
- Un pragma unaire (`<isolated>`, `<lent>`) vaut l'étiquette de ce nom, comme `<tag: #isolated>`.
- `nil`, `true` et `false` sont des mots réservés : `Is nilValue`, `Is trueValue`, `Is falseValue`.
- Un guillemet double dans un commentaire Smalltalk le ferme (commentaires des étapes Gherkin).
- Un test qui lance une suite contenant sa propre classe se relance sans fin (délai dépassé).
- Les durées (et ce qui en dépend : un affichage avec des millisecondes) varient : ne pas les
  comparer.
- La CLI compile les fichiers par le compilateur écrit en Smalltalk (≈ 100 fois plus lent que celui
  du runtime) : `st --compiler lisp --test …` pour de gros fichiers de tests.
- Dans un bloc capturé par une boucle `1 to: n do:`, la variable est partagée entre les tours :
  `(1 to: n) do:` pour des tests ou des étapes générés.

