# Typer du Smalltalk

Le système a un typage **structurel et graduel**, dans l'esprit de TypeScript. On écrit des types dans des pragmas, et un vérificateur les contrôle. Les types n'ont **aucun effet à l'exécution** :
- une méthode mal typée compile et s'exécute comme avant ;
- le vérificateur signale seulement des problèmes ;
- le code non annoté reste valide, car il est implicitement `any`.

Sommaire :

- [Écrire des types](#écrire-des-types)
- [Les types](#les-types)
- [Ce que le vérificateur contrôle](#ce-que-le-vérificateur-contrôle)
- [Génériques](#génériques)
- [Déclarations à part](#déclarations-à-part)
- [Vérifier](#vérifier)
- [Limites](#limites)

## Écrire des types

Les types s'écrivent dans des **chaînes**, à l'intérieur de **pragmas** :

```smalltalk
Object subclass: Account [
  | owner balance |
  "types des variables d'instance : dans la méthode de classe classTypes"
  Account class >> classTypes [ <ivar: #owner type: 'String | nil'> <ivar: #balance type: 'Integer'> ]

  Account class >> owner: s [ <args: #('String') returns: 'Account'> ^self new setOwner: s ]
  setOwner: s [ <args: #('String') returns: 'self'> owner := s. balance := 0 ]
  deposit: n [ <arg: #n type: 'Integer'> <returns: 'Integer'> balance := balance + n. ^balance ]
  ownerSize [
    <returns: 'Integer'>
    owner isNil ifTrue: [^0].
    ^owner size
  ]
  report [
    | lines |
    <var: #lines type: 'OrderedCollection<String>'>
    lines := OrderedCollection new.
    lines add: owner printString.
    ^lines
  ]
]
```

| Pragma | Où | Sens |
|---|---|---|
| `<args: #('T1' 'T2') returns: 'R'>` | méthode | types des arguments (dans l'ordre) et du résultat |
| `<return: 'R' args: #(…)>` | méthode | même chose, autre ordre |
| `<arg: #x type: 'T'>` | méthode, bloc | type d'un argument, par son nom |
| `<returns: 'R'>` | méthode, bloc | type du résultat |
| `<var: #t type: 'T'>` | méthode, bloc, `Eval` | type d'un temporaire |
| `<typeParams: 'T, U: Magnitude'>` | méthode, `classTypes` | paramètres de type (génériques), avec une borne éventuelle |
| `<ivar: #a type: 'T'>` | `classTypes`, corps de la classe | type d'une variable d'instance |

Les pragmas sont acceptés partout où il y a des temporaires : méthodes, blocs (`[:x | <arg: #x type: 'Integer'> x + 1]`), `Eval`, do-its. On peut aussi les écrire dans le corps d'une classe, mais le chargeur ne les garde pas. Pour une classe chargée, les types des variables d'instance se mettent donc dans la méthode de classe `classTypes`, qui n'a besoin que de ses pragmas.

## Les types

| Écriture | Sens |
|---|---|
| `Integer`, `Account` | une instance de la classe, ou d'une sous-classe |
| `Array<Integer>`, `Dictionary<Symbol, String>` | classe générique avec ses arguments (un argument manquant vaut `any`) |
| `Integer class` | la classe elle-même |
| `String \| nil` | union |
| `[:Integer :String \| Boolean]`, `[Integer]` | bloc : types des arguments, type du résultat |
| `{ size -> Integer; at: Integer -> T }` | protocole anonyme (signatures de messages) |
| `Comparable<T>` | protocole nommé |
| `any` | n'importe quoi, sans vérification (le défaut) |
| `unknown` | n'importe quoi, mais il faut rétrécir avant d'envoyer un message |
| `never` | ne rend pas la main (`error:`) |
| `nil` | la valeur nil |
| `self` | le receveur |
| `instance` | une instance de la classe du receveur (méthodes de classe : `new -> instance`) |

Une signature de message s'écrit `size -> Integer`, `+ Number -> Number` ou `at: Integer put: T -> T`. Une méthode générique s'écrit `<R> collect: [:T | R] -> Array<R>`.

**Structurel** : un protocole est satisfait par toute classe dont les instances comprennent ses messages avec des signatures compatibles, sans qu'elle ait rien à déclarer. Une classe sert aussi de type : `Integer` accepte un `SmallInteger` (héritage). Elle accepte aussi toute autre classe qui fournit les signatures qu'elle déclare.

**`nil` strict** : `String` n'accepte pas `nil`, il faut écrire `String | nil`. Sur une valeur peut-être nil, seuls les messages déclarés pour nil passent (`isNil`, `ifNil:`, `printString`…). Les autres sont signalés : « #size envoyé à une valeur peut-être nil (String | nil) ».

## Ce que le vérificateur contrôle

- **Messages** : chaque type possible du receveur doit comprendre le message. Une erreur est signalée par exemple ainsi : « Integer ne comprend pas #, ».
- **Arguments** : leur type doit être assignable au type attendu.
- **Résultats** : les `^` sont comparés au type du résultat ; une fin de méthode sans `^` rend `self`.
- **Affectations** : à une variable typée, la valeur doit être assignable à son type.
- **Blocs** : le nombre d'arguments est vérifié. Un bloc littéral passé là où un type de bloc est attendu prend les types de ses arguments, et son résultat est vérifié. `value:` est vérifié sur un type de bloc.
- **Formes inlinées** :
  - `ifTrue:` & co : la condition doit être un `Boolean` ; le résultat est l'union des branches, plus `nil` s'il n'y a qu'une branche ;
  - `and:`/`or:`, `whileTrue:` ;
  - `to:do:` : la variable de boucle est un `Integer` ;
  - `ifNil:`/`ifNotNil:` : l'argument du bloc n'est plus nil.
- **Rétrécissement**, comme en TypeScript : `isNil`, `notNil`, `== nil`, `~~ nil`, `isKindOf: Classe`, `isString`… Il vaut dans les branches, à travers `and:`/`or:`/`not`, et pour la suite de la méthode après une branche qui sort toujours :

  ```smalltalk
  owner isNil ifTrue: [^0].
  ^owner size          "owner : String ici"
  ```

  Dans la branche fausse de `isKindOf:`, la classe est retirée de l'union : avec `x : Date | Integer`, `(x isKindOf: Date) ifFalse: [x + 1]` voit `x : Integer`.
- **Code non annoté** : un temporaire sans type prend l'**union de ses affectations**, élargies (`SmallInteger` → `Integer`, `True`/`False` → `Boolean`), comme un `let` TypeScript sans valeur initiale : changer de type n'est pas signalé. Entre deux affectations, le temporaire vaut la dernière, et l'union après une branche. **En mode strict** (plus bas), la première affectation non nil fixe le type, comme une déclaration avec valeur initiale : une affectation suivante d'un autre type est signalée, « t := String : Integer attendu (type fixé par la première affectation, ligne N) » ; affecter `nil` reste permis (remise à zéro), une valeur `any` (envoi non déclaré, argument non typé) ne fixe ni ne contredit rien. Un argument non typé est `any`. Du vieux code ne donne ainsi que les erreurs sûres, comme un message non compris par un littéral ou par un `self` connu. En mode strict, pour un temporaire qui doit vraiment changer de type, `<var: #t type: 'Integer | String'>`.
- **Résultats inférés** : un message compris mais sans signature déclarée n'est plus forcément `any`. Le vérificateur lit les bytecodes de la méthode trouvée (pile de types, union des affectations de chaque temporaire, union des `^`). Sur un receveur dont la classe a des sous-classes, il fait l'union des redéfinitions, par exemple `Integer | String` si une sous-classe rend une chaîne. Au-delà de 4 implémentations, le résultat est `any` (message mégamorphe), ainsi que pour une récursion de plus de 8 niveaux. Une primitive n'est pas lue : son résultat est celui de sa déclaration (`PrimitiveTypes`, voir plus bas). Les résultats sont gardés tant que la méthode compilée ne change pas. `TypeEnvironment standard inferEnabled: false` coupe l'inférence.
- **Messages reçus** : quand un argument ou une variable `any` reçoit un message, le vérificateur cherche les classes qui comprennent **tous** les messages que cette variable reçoit dans la méthode (au plus 64). Si le message n'a pas plus de 4 définisseurs parmi elles et que leurs résultats inférés concordent, ce résultat est retenu. Par exemple, si la seule classe qui définit `foo` le fait rendre une chaîne, `^x foo + 1` est signalé. Si les résultats diffèrent, la valeur reste `any` et rien n'est signalé.
- **Branches et boucles** : les deux branches d'un `ifTrue:ifFalse:` ou d'un `ifNil:ifNotNil:` partent de l'état d'avant ; après, une variable vaut l'union de ses valeurs à la fin des branches qui ne sortent pas (`^`, `error:`). Le corps d'une boucle en ligne (`whileTrue:`, `to:do:`) voit aussi ce que le tour précédent a affecté. Un nil exclu par un invariant que le vérificateur ne voit pas s'écrit dans le code : `x := (self locate: i) ifNil: [^self error: '…']`.
- **Rétrécissements** : `isKindOf:` (vrai : la classe ; faux : elle est retirée de l'union), `isInteger`, `isString`… (de même), `inheritsFrom:` / `includesBehavior:` / `superclass ==` d'une classe nommée (vrai : sa métaclasse), `respondsTo: #sel` (vrai : `any`). `==` est compris de tout objet (envoi jamais cherché). Dans `v := [… v …]`, le bloc voit `v` comme `any` (bloc récursif).
- **Affectation en condition** : `[(v := stream next) notNil] whileTrue: [v …]` rétrécit `v` comme `v notNil`.
- **Noms de types** : un nom inconnu ou une syntaxe invalide dans un pragma est signalé.

## Génériques

```smalltalk
Object subclass: Stack [
  | items |
  Stack class >> classTypes [ <typeParams: 'T'> <ivar: #items type: 'OrderedCollection<T>'> ]
  Stack class >> new [ <returns: 'instance'> ^super new init ]
  init [ items := OrderedCollection new ]
  push: x [ <args: #('T') returns: 'T'> ^items add: x ]
  pop [ <returns: 'T'> ^items removeLast ]
  map: aBlock [ <typeParams: 'R'> <args: #('[:T | R]') returns: 'Array<R>'> ^items asArray collect: aBlock ]
]

use [
  | s |
  <var: #s type: 'Stack<Integer>'>
  s := Stack new.
  s push: 'x'.                                 "argument 1 de #push: : String au lieu de Integer"
  ^(s map: [:e | e printString]) first + 1     "String ne comprend pas #+"
]
```

- **Paramètres de classe** : `<typeParams: 'T'>`. Dans la classe, `self` a le type `Stack<T>`.
- **Paramètres de méthode** : `<typeParams: 'R'>`. Dans le corps de la méthode, ses paramètres sont **opaques** : seuls les messages d'`Object` passent, et un paramètre n'est assignable qu'à lui-même.
- **Bornes** : `<typeParams: 'T: Magnitude'>`. Le paramètre comprend alors les messages de sa borne (`a < b`).
- **Inférence à l'appel** : les paramètres d'une méthode générique sont liés d'après les arguments. Les arguments qui ne sont pas des blocs passent d'abord, puis les blocs littéraux, dont le résultat lie le reste. Un paramètre qui reste libre vaut `any`.

  ```smalltalk
  #(1 2) collect: [:e | e printString]        "Array<String>"
  #(1 2) detect: [:e | e > 1] ifNone: [nil]    "Integer | nil"
  #(1 2) inject: 0 into: [:acc :e | acc + e]   "Integer"
  ```

- **Variance** : les arguments des génériques sont **covariants**, comme en TypeScript (`Array<SmallInteger>` est un `Array<Integer>`). C'est simple, mais ce n'est pas sûr à l'écriture.

## Déclarations à part

Le noyau n'est pas annoté dans son code, à part quelques classes (`Date`, `AtomicValue<T>`, `String>>splitOn:`). Ses types sont **déclarés à part**, comme les fichiers `.d.ts`, dans `st/kernel/84-typeskernel.st`. Une déclaration est une sous-classe de `TypeDeclarations` :

```smalltalk
TypeDeclarations subclass: MyTypes [
  declareIn: env [
    env class: 'Point' sigs: #('x -> Integer' 'y -> Integer' '+ Point -> Point').
    env class: 'Box<T>' super: 'Object' sigs: #('value -> T' 'value: T -> self').
    env classSide: 'Box' sigs: #('new -> instance').
    env protocol: 'Shape' sigs: #('area -> Integer')
  ]
]
```

Les **méthodes à primitive** du noyau sont toutes déclarées dans `st/kernel/84-typesprims.st` (`PrimitiveTypes`) : le type couvre le succès de la primitive et son code de repli, `any` quand le résultat dépend de l'appel (`perform:`, valeur d'une globale, réponse d'un autre monde). Sans cela, une primitive rendait `any`, et toute méthode qui l'enveloppe (`codePoints [ ^self primCodePoints ]`) aussi. `tests/stl/38-typesprims.st` vérifie que toute méthode à primitive a une signature sur sa propre classe : une nouvelle primitive doit y être déclarée.

Toutes les sous-classes de `TypeDeclarations` sont appliquées à `TypeEnvironment standard`, qui est gardé en mémoire ; `TypeEnvironment resetStandard` le recalcule. Les pragmas du code l'emportent sur les déclarations à part. Ils sont lus à la première rencontre d'une classe, et servent ainsi à tous ses appelants.

## Vérifier

- **Dans le Browser** : à chaque Ctrl-S, la méthode compilée est vérifiée. Le premier problème s'affiche dans la barre d'état, par exemple « Compilé : Foo>>bar — types : ligne 2 : Integer ne comprend pas #, (+1) ». La compilation n'est jamais refusée.
  - Le menu propose « Vérifier les types de la classe », et « Vérifier les types du modèle » sur un modèle ou un conteneur. Le résultat est une liste des méthodes, avec leurs problèmes en notes.
  - `typecheck off` coupe la vérification au Ctrl-S, `typecheck on` la rétablit.
- **Inspecteur** : chaque variable d'instance est affichée avec son type déclaré, et ⚠ marque une valeur non conforme. La touche t ajoute le type inféré des variables non annotées (union des écritures par la classe et ses superclasses : `TypeEnvironment standard inferredIvarTypesOf: Classe`, et `declaredIvarType:in:` pour le type écrit).
- **Débogueur** : la ligne du haut dit si le vérificateur avait prévu l'erreur ; les variables du cadre sont affichées avec leur type statique, et ⚠ marque une valeur qui ne respecte pas le type déclaré.
- **Annoter dans le navigateur** : les pragmas de typage sont cachés du source et gérés par le volet Types (Alt-Y). On y voit le type écrit ou le type inféré proposé ; Entrée type une ligne et « Accepter les types inférés » les pose tous. Les pragmas sont réécrits à la compilation. Les classes `TypeAnnotations` (`strip:`, `insertInto:`, `pragmaLines`) et `TypeTextShift` font ce travail ; on peut s'en servir hors du bureau.
- **À la sauvegarde** (bureau) : chaque problème est marqué ⚠ sur sa ligne. C'est le cas dans le navigateur et la liste de méthodes (Ctrl-S), dans l'éditeur de texte pour un fichier `.st` (vérifié sans être chargé, en arrière-plan), et dans les changesets (« Appliquer au système vivant… » montre d'abord les problèmes des méthodes ajoutées ou modifiées).
- **Complétion** (bureau) : Tab après un début de nom propose les messages compris par le type du receveur, ou les noms visibles (`TypeMap>>completionsAt:prefix:`, `TypeEnvironment>>selectorsFor:`).
- **Type sous le curseur** (bureau) : Alt-T, ou le pointeur posé sur un nom, ouvre une bulle dans le source du navigateur, d'une liste de méthodes et du Workspace. Elle montre le type, son origine et les problèmes de la ligne. Dans le Workspace, les variables de la session ont le type de leur valeur.
- **Dans un shell** (REPL ou bureau) :

  ```smalltalk
  typecheck class: Account
  typecheck method: 'Account>>deposit:'
  typecheck file: 'account.st'          "vérifié sans être chargé"
  typecheck source: 'Object subclass: Q [ f [ ^3 foo ] ]'
  typecheck                             "aide"
  typecheck stats                       "mesures sur tout le système (≈ 6 min)"
  typecheck baseline                    "problèmes de tout le système, une ligne chacun"
  ```

- **Depuis la ligne de commande** : `st typecheck --all` vérifie tout le système, réparti dans des VM enfants (`--jobs N`, 4 par défaut ; mêmes problèmes quel que soit leur nombre). `--class C` et `--package P` (catégorie `P` ou `P-…`) restreignent ; `--baseline F` compare à une ligne de base (lignes `+` nouvelles, `-` corrigées ; code de sortie 1 s'il y a des problèmes nouveaux) et `--update` la réécrit ; `--stats` ajoute les mesures.
- **Cache** : `checkClass:` garde les problèmes de chaque méthode tant qu'elle, les méthodes dont elle a utilisé le résultat inféré et la structure qui la concerne (sélecteurs qu'elle envoie, sa classe) ne changent pas. Revérifier un système inchangé est alors presque immédiat ; une méthode remplacée ne fait revérifier que ses appelants. `TypeEnvironment standard cacheEnabled: false` le coupe.
- **Mesures** : `./bench/types.sh` vérifie tout le système et donne la part de `any` par genre (receveurs, envois, arguments, variables d'instance, temporaires, résultats, éléments) et par paquet, les problèmes par genre, le temps de chaque phase (analyse, vérification, inférence des résultats, annotations, index), les classes et méthodes les plus lentes. Il compare ensuite les problèmes à la ligne de base `tests/types/baseline.txt` (une ligne `Classe>>sélecteur⇥genre⇥message` par problème, triées) ; `--update` la réécrit. Par le code : `TypeStats system`, `TypeStats classes: #(…)`, puis `report`, `baseline`, `percent: #argument`, `problemsOfKind: #maybeNil`.

- **Par le code** : `TypeChecker checkClass: Account`, `checkMethod: source in: Account`, `checkSource: texte` et `checkClasses: miroirs in: environnement` rendent des `TypeProblem` (`line`, `message`, `method`).
- **Carte des types** : `TypeChecker typeMapOf: source in: Account` rend une `TypeMap`, base des outils du bureau. Elle contient les plages du source (`TypeSpan` : début, fin, nom, genre, type, origine) et les problèmes.
  - `describeAt: position` rend par exemple « t : Integer — inféré : union des affectations » (en mode strict : « inféré : fixé par la première affectation (ligne 1) »). La position est celle d'un octet à partir de 0 ; un curseur juste après un nom compte aussi.
  - `typeAt:` rend le type seul, `declarations` les arguments et temporaires.
  - `typeMapOfDoIt: texte receiver: objet values: dictionnaire` traite un do-it : les variables de la session ont le type de leur valeur, et une variable affectée sans déclaration est suivie comme un temporaire.
  - `TyType ofValue: v` donne le type d'une valeur.

## Faits entre les méthodes

Le vérificateur ne voit qu'une méthode à la fois. La **base de faits** (`TypeFacts`) suit les valeurs d'une méthode à l'autre, sur un ensemble de classes, en interprétant les bytecodes :

- les **arguments** d'une méthode sans déclaration ont l'union des types passés à ses sites d'appel ;
- les **variables d'instance** sans déclaration ont l'union de leurs écritures (et nil). Une collection créée par `X new` dans la variable a pour contenu ce qu'on y ajoute (`add:`, `at:put:`, `addAll:`…), tant que la variable ne s'échappe pas de ses méthodes ; un bloc qu'on y garde reçoit les arguments des `value…` qu'on lui envoie ;
- le **résultat** de chaque méthode est calculé avec ces arguments, et même pour les types d'arguments d'un site d'appel (spécialisation bornée) ;
- à chaque **site d'envoi**, les classes possibles du receveur ; d'où le graphe d'appels.

Le monde est clos : les appelants d'une méthode sont les envois du code installé. Un sélecteur qui peut venir d'ailleurs (nommé comme donnée pour `perform:` ou un menu, envoyé hors de l'ensemble, par le runtime, ou à un receveur inconnu) a des arguments `any`. Ne sont pas vus : les sélecteurs construits (`asSymbol`), les do-its, les écritures réflexives (`instVarAt:put:`, base objet). Dans le doute, le fait vaut `any`, jamais un faux type.

```smalltalk
f := TypeFacts system.               "ou TypeFacts on: {Account. Bank}, TypeFacts package: 'Agenda'"
f run.
f argTypesOf: (Account >> #deposit:).        "#(Integer)"
f ivarTypeNamed: 'history' in: Account.      "OrderedCollection<Transaction> | nil"
f originOfArg: 1 of: (Account >> #deposit:). "'appels de (…)'"
f suggestionsFor: Account.                   "pragmas à écrire"
f deadMethods. f possibleDnus. f possibleNils. f callersOf: (Account >> #deposit:).
f verifyLive.                                "faits comparés aux objets vivants et aux profils du JIT"
TypeEnvironment standard typeFacts: f.       "le vérificateur, le Browser, la complétion s'en servent"
f refresh.                                   "après des changements : seulement ce qui en dépend"
f isStale.                                   "une méthode compilée, ajoutée ou retirée depuis le calcul ?"
f summary.                                   "faits en lignes triées, pour comparer deux calculs"
```

La base donnée à l'environnement se tient à jour : à la lecture, s'il y a eu un changement (une copie de la table des méthodes de chaque classe, comparée case à case, le dit en quelques millisecondes), elle refait les faits des méthodes changées et de ce qui en dépend avant de répondre (quelques secondes pour une méthode sur tout le système) ; une base de tout le système (`TypeFacts system`) prend aussi les classes nouvelles. Le calcul à froid reste long (plus de vingt minutes sur tout le système) : on le fait une fois, et l'image sauvée garde la base.

Au shell : `typecheck facts` (tout le système), `typecheck factsOf: 'Agenda'`, `typecheck suggest: Account`, `typecheck noFacts` ; à la ligne de commande : `st typecheck --all --facts`. Avec la base, le vérificateur ne prend pas le nil initial des variables d'instance ni celui des arguments (`possibleNils` les donne à part). Une classe abstraite (une de ses méthodes envoie `subclassResponsibility`) comprend un message que toutes ses sous-classes comprennent.

Les déclarations proposées s'écrivent aussi : `(TypeDeclarer facts: f) declareClass: Account` (ou `declareMethod:`, `declareIvarsOf:`) ajoute les pragmas des arguments et du résultat qui manquent et les `<ivar:type:>` de `classTypes`, puis recompile ; au Browser, « Déclarer depuis les faits » (menu Types) le fait pour la méthode choisie, ou pour toute la classe sans méthode choisie. Ce sont des faits du monde clos : à relire.

## Extraire des types (propositions)

Pour remplacer des `any` par des déclarations écrites, la base de faits sert de source de propositions, jamais de faits :

```smalltalk
f := TypeFacts package: 'Agenda'. f run. f anyOriginReport.   "pourquoi chaque argument ou variable vaut any"
f := TypeFacts package: 'Agenda'. f beOptimistic; run.        "mode proposition : ce qui n'est pas vu ne compte pas"
obs := TypeObserver observeClasses: (TypecheckCommand classesOfPackage: 'Agenda') during: [CalendarTest suite run].
f := TypeFacts package: 'Agenda'. f beOptimistic; observed: obs; run.   "avec les types vus à l'exécution"
TypeFacts proposalsFor: classes                                  "base étendue aux classes appelantes (long)"
```

`anyOriginReport` classe les `any` par cause : envoyé hors de l'ensemble, nommé comme donnée (`perform:`, menus), envoyé à un receveur inconnu, appelant qui passe `any` (remonté jusqu'à sa cause), setter, valeur calculée. En mode proposition, ces causes ne rendent plus `any` : il ne reste que ce qui est vu, et un argument dont aucun appel n'est vu reste « non vu » plutôt que faux. `TypeObserver` recompile les méthodes le temps d'un bloc pour noter les classes des arguments, relève les variables des objets vivants, puis remet les originales (rien ne coûte quand c'est coupé). En mode proposition, les messages envoyés à un argument ou à une variable (et, pour un argument rangé tel quel dans une variable, ceux envoyés à la variable) sont le protocole requis : une classe proposée qui n'en comprend pas un est retirée, et plusieurs classes deviennent leur superclasse commune si elle comprend tout (`Fraction | Integer | SmallFloat64` → `Number`) ; une variable dont la classe est testée dans la méthode (`isString`, `isKindOf:`…) n'impose rien (`withoutUsage` : sans cette étape, pour mesurer). `TypeProposals facts: f` valide les propositions une à une dans une copie de l'environnement (`validate`, `accepted`, `rejected`, `report`) : une proposition est retenue si les classes qu'elle touche (la sienne, les expéditeurs de son sélecteur) n'ont aucun problème nouveau ; sinon le rapport donne le site qui la contredit. `TypeExtraction` enchaîne le tout : `(TypeExtraction package: 'Agenda') run` puis `report`, `declarationsSourceNamed: 'AgendaTypes'` (texte d'une sous-classe de `TypeDeclarations`, à relire et charger) ou `writeToCode` (pragmas des méthodes, `classTypes`). Mêmes déclarations depuis la CLI (`st typecheck --extract --package Agenda [--output agenda-types.st]` : rien n'est changé dans le code), le shell (`typecheck extract: 'Agenda'`) et le Browser (« Extraire les types… » sur la catégorie choisie : aperçu, puis écriture dans le code après confirmation). Les paquets Agenda, Tableur, Bureau-Composants, Discussion et Données-Registre ont ainsi leurs déclarations à part dans `st/kernel/99-xtypesextracted.st` (avec les types observés pendant leur suite de tests : `EXTRACT=1 ./bench/observe.sh Agenda calendar`) ; pour régénérer un paquet, retirer d'abord sa classe de ce fichier. Le vérificateur refuse une base en mode proposition (`TypeEnvironment>>typeFacts:`). Bancs : `bench/realtime/anyorigins.st` (`OPTIMISTIC=1`, `CALLERS=1`), `./bench/observe.sh Agenda calendar` (une suite de tests dans le harnais, sous observation).

## Mode strict et couverture

Une classe se passe en **mode strict** par `<typeStrict>` dans sa méthode `classTypes` (avec ses `<ivar:type:>`), un paquet entier par une déclaration (`env strictPackage: 'Noyau-Dates'` dans le `declareIn:` d'une sous-classe de `TypeDeclarations`, ou `env strict: 'Foo'`). Le code strict n'a pas de `any` implicite : chaque argument a un type déclaré, chaque variable d'instance lue ou écrite aussi, et le résultat est déclaré ou inféré autre que `any`. `any` écrit reste permis. Les manques sont des problèmes du genre `#strict` :

```
Foo>>bump: : strict : argument n sans type (any implicite)
Foo>>label : strict : variable d'instance name sans type (any implicite)
```

La **couverture** est la part des méthodes dont la signature est déclarée (pragmas ou déclarations à part ; une signature héritée compte, c'est celle que voient les appelants) et des variables d'instance déclarées, par paquet : `typecheck coverage`, `typecheck coverageOf: 'Agenda'`, `st typecheck --all --coverage`, `TypeCoverage classes: …`. Elle se calcule sans vérifier (quelques secondes). Les paquets de base ont un plancher (`tests/sunit/typecoverage.st`) : une couverture ne fait que monter.

Pour annoter un paquet à partir de la base de faits : `typecheck declarationsOf: 'Noyau-Nombres'` écrit des déclarations à relire (`env class: 'Float' sigs: #('cos -> Float' …)`, `env class: 'Dictionary' ivars: #('keys' 'Array | nil' …)`). Seules les méthodes sans signature (en remontant) et sans primitive y sont ; le résultat vient d'une base où tous les arguments sont `any` (il vaut pour tout appelant), les arguments du monde clos (à relire) ; une méthode dont une redéfinition a un résultat qui ne s'y range pas est laissée (la signature cacherait la redéfinition) ; une variable d'instance n'a un type que si toute sa hiérarchie est dans le paquet. Les déclarations des paquets de base ainsi obtenues sont dans `st/kernel/84-typeskernelfacts.st`.

## Le nil des variables d'instance

Une variable d'instance vaut nil tant qu'on ne l'a pas affectée, ce que son type déclaré ne dit pas : `<ivar: #balance type: 'Integer'>` promet un entier, mais `Account new balance` rend nil. TypeScript résout ce cas par `strictPropertyInitialization` : chaque champ est affecté dans le constructeur, ou déclaré `T | undefined`, ou `x!: T`. Ici, c'est la même chose avec les constructeurs du Smalltalk.

- **Constructeurs** : une méthode de classe qui crée l'instance (`new`, `basicNew`, `new:`, `basicNew:` envoyés à `self` ou `super`) et la rend, directement ou par un autre constructeur (`^self new setX: a`, `^(self new) setX: a; yourself`, `| o | o := self new. … ^o`). `<constructor>` en désigne un que l'analyse ne reconnaît pas. Côté classe, seul le retour de l'objet construit compte : `^nil` et `^self error: …` ne construisent pas l'objet. Son résultat est l'instance de la classe qui le reçoit (`Point3 x: 1` est un `Point3`, même si le constructeur est hérité), sans signature à écrire.
- **Affectation définie** : une variable est prouvée si chaque constructeur propre de la classe l'affecte sur tous les chemins, en suivant les envois à `self` ou à l'objet créé (`setX:`, `initialize`, `super new init`) et les appels à un autre constructeur. Une affectation dans un bloc qui n'est pas en ligne ne compte pas.
- **`<initStrict>`** dans `classTypes` (ou `env initStrict: 'Foo'`, un paquet entier par `env initStrictPackage: 'P'` ; `<typeStrict>` l'implique) demande deux choses :
  - que chaque constructeur affecte les variables déclarées sans nil, sinon « initialisation : balance n'est pas affecté par Account class>>owner: » (problèmes du genre `#init`) ;
  - qu'une lecture d'une variable non prouvée ait le type `T | nil`. Le nil se rétrécit comme ailleurs : `balance isNil ifTrue: […]`, une affectation plus haut dans la méthode, `ifNil:`.
- **Exemptions** :
  - `T | nil` : optionnelle explicite ;
  - `<lateInit: #conn>` : affectée plus tard, et c'est voulu (`x!: T` de TypeScript), lue comme `T` ;
  - une variable **paresseuse** : son accesseur `^cache ifNil: [cache := …]` la donne non nil, alors qu'une lecture directe peut être nil.
- Les **paquets du noyau** sont en `<initStrict>` (`KernelInitTypes`, `st/kernel/84-typeszinit.st`), sauf Tableur, Discussion, Bureau-Composants, Données-Registre, Agenda et Plans, dont l'état est posé après la construction. Une classe nouvelle d'un de ces paquets passe donc les vérifications de l'initialisation, et le job CI `types` refuse un problème nouveau.
- **Décodage** : un objet d'une classe `<initStrict>` reçu du registre de données (donc par Wire, d'un conteneur ou d'un nœud) ou chargé de la base objet n'a été fait par aucun constructeur. Une variable requise trouvée nil est refusée par l'erreur du format : `DataError` « invalid data: field x of C is nil », ou `DbError` « db: field x of C is nil ». Les champs transitoires de la base sont exemptés, et un objet à migrer est vérifié après sa migration. `InitRequirement new requiredOf: C` donne les indices vérifiés.
- **Recensement** : `st typecheck --all --init` (ou `--package P --init`, `--class C --init`, avec le détail par variable ; `*` : classe vérifiée) et `InitCensus system report` classent les variables par paquet :
  - construite : affectée par tous les constructeurs ;
  - en partie : par certains ;
  - paresseuse ;
  - optionnelle : ailleurs seulement ;
  - jamais écrite.
  
  Le Browser l'écrit en commentaire dans la définition de la classe : `"initialisation (vérifiée) : owner construite, cache paresseuse, label optionnelle"`. La base de faits donne les envois à une variable qui peut être nil après la construction (`TypeFacts>>possibleIvarNils`).

```smalltalk
Object subclass: Account [
  | owner balance cache |
  Account class >> classTypes [
    <initStrict> <ivar: #owner type: 'String'> <ivar: #balance type: 'Integer'> <ivar: #cache type: 'Array'>
  ]
  Account class >> owner: s [ ^self new setOwner: s ]
  setOwner: s [ owner := s. balance := 0 ]
  cache [ ^cache ifNil: [cache := #()] ]
]
```

## Tuples et classes en argument

Un tableau littéral aux éléments de types différents est un tuple : `#('Left' -1 0)` a le type `(String, Integer, Integer)`, et `t at: 1` est une `String` (indice littéral ; aussi `first`, `last`). Pour le reste, c'est un `Array<String | Integer>` ; une variable qui reçoit un tuple est un `Array`.

Une signature générique peut lier un paramètre à une classe passée en argument : `<E: Exception> on: E class | ExceptionSet do: [:E | any] -> any` donne au bloc de `on: ZeroDivide do: [:e | …]` un argument `ZeroDivide`.

## Types aux frontières

Le typage n'est pas sûr : là où des valeurs arrivent d'ailleurs, on peut les comparer aux types déclarés (seulement aux signatures déclarées, jamais aux inférées). Coupé par défaut ; une violation est une `BoundaryTypeError` qui dit la frontière, le type attendu, la valeur reçue et le responsable (l'envoyeur pour un argument, le receveur pour un résultat).

```smalltalk
aVat checkTypes.                                   "messages reçus par le vat : promesse cassée"
anEdge checkTypes.                                 "messages qui traversent un bord"
channel signature: 'add' args: #('Integer' 'Integer') result: 'Integer'.     "RPC"
ffi signature: 'Gtk.Window.set_default_size' args: #('gint' 'gint') result: 'none'.
db checkTypes: true.                               "variables d'instance déclarées, au commit"
(TypedBoundary named: 'essai') check: #deposit: arguments: {x} receiver: anAccount.
```

## Champs du registre tirés des types

Une classe dont toutes les variables d'instance sont déclarées (`classTypes`, `<ivar: #x type: 'T'>`, superclasses comprises) s'enregistre sans redéclarer ses champs : `aRegistry registerTyped: TaskWorkflow` (ou `registerTyped:validate:`). Les champs viennent des types, dans l'ordre des variables : `String`, `Symbol`, `Integer`, `Boolean`, `Float`, `Number`, `T | nil` (optionnel), `Array<T>`, `OrderedCollection<T>`, une classe (la classe elle-même, une superclasse ou une classe déjà enregistrée), une union. Mêmes types et même ordre que `register:fields:` écrit à la main : même empreinte de forme, donc les deux bouts d'un registre peuvent l'un s'en servir, l'autre pas. Une variable sans type ou d'un type qui ne se représente pas (bloc…) : `DataError`. La base objet n'a pas de schéma déclaré (elle range les variables d'instance) : rien à changer pour elle.

## Contrats à l'exécution

En test ou en débogage, `TypeContracts` recompile les méthodes typées d'une classe ou d'un paquet avec des gardes ; coupés (par défaut), rien ne change. Une violation est une `TypeContractError` qui désigne le responsable : l'appelant (sa méthode) pour un argument, la méthode elle-même pour un résultat.

```smalltalk
TypeContracts forClasses: {Account} during: [AccountTest suite run].
TypeContracts enablePackage: 'Banque'.   TypeContracts mode: #log.   TypeContracts violations.
TypeContracts disableAll.
```

Au débogueur, « Vérifier les contrats et redémarrer » active les contrats de la classe de la méthode du cadre choisi et redémarre son appelant : l'appel refait passe par la méthode gardée, et une violation désigne le responsable. Dans Recette, « Couverture des types » (menu Affichage) montre la couverture des paquets des tests choisis (ou de tous) ; un paquet de tests « X-Tests » couvre aussi « X ».

Au shell : `typecheck contracts: Account`, `typecheck contractsOff`. Les primitives ne sont pas gardées ; une méthode gardée garde sa source et ses lignes.

## Types et optimiseur

`TypeSpeculation install: (TypeFacts package: 'Banque') run; yourself` donne à l'optimiseur adaptatif les types des receveurs des sites que son profil n'a pas vus (branches froides pendant la chauffe) : ils sont inlinés derrière des gardes de classe, comme ceux du profil. `TypeSpeculation uninstall` revient au profil seul (par défaut).

Les sites vers un retour rapide ou un accesseur ne sont pas proposés (l'envoi coûte moins que l'appelée derrière ses gardes). Mesurée sur les bancs, la spéculation n'ajoute aucun site (le profil voit tous les sites chauds) : elle n'est pas active par défaut. Indépendamment des types, l'optimiseur retire la garde d'un site dont la classe du receveur est **prouvée** (`OptProof` : `self` d'une classe sans sous-classe, littéraux, temporaires qui ne tiennent qu'eux ; jamais un argument ni une variable d'instance, qu'aucune déclaration ne garantit à l'exécution).

## Envois lointains

Un mandataire se type par ce qu'il désigne : `eventual` rend `EventualRef<self>`, et `FarRef<T>`, `LightRef<T>`, `Promise<T>` s'écrivent dans les déclarations. Un message hors du protocole du mandataire (celui-ci le transmet) est vérifié contre `T` et rend une promesse de son résultat ; une promesse de promesse est une promesse :

```smalltalk
transfer: acct [
  <arg: #acct type: 'FarRef<Account>'>
  ^acct deposit: 10                       "Promise<Integer> ; #depositt: ou deposit: 'dix' : signalés"
]
(anAccount eventual balance) wait           "Integer"
```

Les messages du mandataire lui-même (`then:`, `wait`, `printString`…) gardent leurs signatures (`Promise<T> wait -> T`) ; un mandataire sans type désigné (`FarRef`) n'est pas vérifié.

## Refactorings guidés par les types et CI

`TypeRefactoring new usesOf: #deposit: for: Account` classe les envois de `deposit:` d'après le type de leur receveur : sûrs (le receveur ne peut être qu'un `Account` ou une sous-classe), à revoir (receveur `any`, union avec une autre classe, superclasse) ; les envois à un homonyme d'une autre classe ne sont pas rendus, les symboles littéraux (`perform:`, actions) sont à revoir. `renameSelector: #deposit: to: #credit: in: Account` renomme les définitions de `Account` et de ses sous-classes et les envois sûrs, et rend le reste. Au Browser (menu Types) : « Usages par type », « Renommer le sélecteur (types)… », « Faits de la méthode », « Problèmes de la catégorie… » (filtre par genre).

En CI, le job `types` vérifie tout le système contre `tests/types/baseline.txt` : un problème nouveau le fait échouer. Corriger le problème, ou, s'il est voulu (faux positif accepté), réécrire la ligne de base (`./bench/types.sh --update`) ; sur une PR, la ligne de base ne peut pas grandir. Pour un paquet : `st typecheck --package P --baseline tests/types/baseline.txt` (seulement les lignes de ses classes).

## Les types comme valeurs

| Usage | Section | Point d'entrée |
|---|---|---|
| appartenance, sous-typage | ci-dessous | `'T' asType includes: v`, `<=` |
| valeurs générées, propriétés, fuzz | Générer des valeurs… | `Arbitrary for:`, `forAll:check:`, `MethodFuzzer` |
| autorité par un protocole | Facettes | `restrictedTo:`, `Edge on:type:`, `offer:as:` |
| formes et compatibilité | (section des formes) | `TypeShape`, `TypeCompatibility`, `Deployer` |
| filtrage, multi-méthodes | Filtrage par type… | `match:`, `MultiMethod` |
| types raffinés | Types raffinés | `T where [:x \| …]` |
| formulaires, DSL, tableur, inspecteur | Formulaires… | `TypedForm`, `TypedReader`, `Sheet>>column:type:` |
| fournisseurs, synthèse | Fournisseurs de types… | `TypeProvider`, `TypeSynthesis` |
| représentation | Représentation choisie… | `Array ofType:new:` |
| décodage, encodage | Décoder et encoder… | `decode:`, `fromJson:`, `fromCsv:`, `toJson:` |
| constructeurs | Constructeurs… | `build:`, `with:` |

Chaque usage a un exemple exécuté par `tests/sunit/typevaluesguide.st`.

Un type n'est pas seulement lu par le vérificateur. C'est aussi une valeur qu'on interroge à
l'exécution, dans le même langage (épique #236, `st/kernel/84-typesvalues.st`) :

```smalltalk
('Array<Integer | nil>' asType) includes: #(1 nil 3)     "true"
('{ size -> Integer }' asType) includes: 'abc'            "true : structurel"
('[:Integer | any]' asType) includes: [:x :y | x]         "false : deux arguments"
('self' asType) includes: 3 self: Integer                 "true"
'SmallInteger' asType <= 'Integer | nil'                  "true : sous-typage"
('Dictionary<Symbol, Integer>' asType) typeArguments      "(Symbol Integer)"
```

**Appartenance** (`includes:`) :
- **nil strict** : nil n'est que dans `nil`, `UndefinedObject`, `any` et `unknown` (`Object` l'exclut, comme pour le vérificateur).
- **Génériques** :
  - `Collection<T>` : chaque élément ;
  - `Dictionary<K, V>` : clés et valeurs ;
  - `Association<K, V>` : clé et valeur ;
  - une autre classe générique : la classe seule.
- **Tuples** : un `Array` de cette taille, élément par élément.
- **Blocs** : un `BlockClosure` qui a ce nombre d'arguments.
- **Côté classe** : `Integer class` contient `Integer` et ses sous-classes.
- **Protocoles anonymes ou nommés** : chaque sélecteur doit être compris par la classe. Les types des signatures ne sont pas regardés.
- **Profondeur** : elle suit celle du type, qui est finie. Une valeur qui se contient ne fait donc pas boucler.
- **Nom inconnu** : `TypeNameError`, que ce soit une faute de frappe ou un paramètre libre. Ce n'est jamais une acceptation.
- **self et instance** : ils demandent `includes:self:`.
- **Mandataires** (`Proxy`, `DbStub`) : acceptés sans message, comme aux frontières.

**Sous-typage** (`<=`, `>=`) : l'assignabilité du vérificateur, avec ses règles :
- `any` est compatible dans les deux sens ;
- `unknown` est le plus large ;
- le repli structurel vers les classes s'applique.

Par exemple, `Integer <= SmallInteger` est vrai, car `SmallInteger` ne déclare rien que `Integer` n'ait.

**Navigation** : `members`, `typeArguments`, `baseName`, `elementTypes`, `argumentTypes`,
`resultType`, `signatures`, `instanceType` (côté classe seulement), `components` (un niveau) et `referencedNames` (à toute
profondeur).

**Résolution** : `includes:` résout les noms dans les classes du domaine qui exécute (l'hôte ou un vat).
L'environnement standard ne se construit que pour un nom qui n'est pas une classe, c'est-à-dire un
protocole nommé comme `Comparable<T>`. Il coûte environ une seconde la première fois. `<=` en a
toujours besoin.

`aType resolved`, ou `resolvedIn: unEnvironnement`, rend un `ResolvedType`. Il garde les classes
trouvées et, par classe, la réponse des protocoles. C'est l'objet à garder pour tester beaucoup de
valeurs. C'est aussi une photographie : un code changé ensuite n'y est pas vu.

**Coût mesuré** (CLI, sans JIT des méthodes) :
- `includes:` sur `Integer` : environ 1,7 fois un `isKindOf:` ;
- 10 000 éléments d'un `Array<Integer | nil>` résolu : 0,2 s.

**Partage** : un type ne change plus une fois construit. Il se partage entre processus et vats. Entre
VM, il passe par son écriture canonique (`typeString`, relue par `asType`).

### Générer des valeurs, propriétés, fuzz des méthodes typées

`st/kernel/84-typesvaluesgen.st` :

```smalltalk
(Arbitrary for: 'Array<Integer | nil>') seed: 7; sample: 100.
Property forAll: 'String' check: [:s | s reverse reverse = s].
Property forAll: #('Integer' 'Integer') check: [:a :b | a + b = (b + a)].
self forAll: 'GenAccount' check: [:a | a balance >= 0].          "dans un TestCase"
MethodFuzzer new fuzz: GenBuggy selector: #half: receiver: [GenBuggy new].
```

**Générateurs.**
- Ils sont reproductibles par graine (`TypeRandom`).
- La taille croît d'une exécution à l'autre ; les éléments prennent une taille moindre.
- Des cas limites sont tirés de temps en temps : 0, -1, `SmallInteger maxVal` et au-delà, `''`, collections vides.
- Une classe aux champs typés est construite par `build:` ; un invariant refusé fait recommencer.
- Une autre classe peut répondre à `arbitrary: uneGénération`.
- Un protocole est servi par une valeur courante qui le fournit.

**Réduction** (`shrink:`). Elle est guidée par le type et ne propose que des candidats du type :
- les entiers vont vers 0, par moitiés puis par petits pas ;
- les suites raccourcissent et leurs éléments sont réduits ;
- nil d'abord dans une union ;
- les champs d'une instance sont réduits par `with:`.

**Propriétés.** Une propriété fausse ou qui lève une erreur signale `PropertyFailure`. Elle donne la graine, l'exécution, la valeur d'origine, le contre-exemple réduit (`counterexample`) et l'erreur. `TestCase>>forAll:check:` en fait un échec du test, avec la graine ; `forAll:seed:check:` rejoue.

**`MethodFuzzer`.**
- Il génère les arguments selon la signature déclarée de la méthode.
- Les paramètres de type libres valent `any`.
- Il signale les messages non compris et un résultat hors du type déclaré (toute erreur avec `reportErrors: true`), avec les arguments réduits.
- Il appelle vraiment la méthode : à réserver aux méthodes sans effet au-dehors.

### Facettes : un protocole comme autorité

`st/kernel/84-typesvaluesfacet.st`. Un protocole dit exactement quels messages on a le droit d'envoyer :

```smalltalk
lecture := compte restrictedTo: '{ balance -> Integer; owner -> String }'.
lecture balance.                 "l'entier, vérifié"
lecture deposit: 10.             "FacetViolation : #deposit: hors du protocole …"
guichet := compte restrictedTo: '{ deposit: Integer -> any; history -> { size -> Integer } }'.
guichet deposit: 'dix'.          "FacetViolation : argument 1 de #deposit: : String au lieu de Integer"
guichet history size.            "l'historique sort en facette { size -> Integer }"
Edge on: compte type: '{ balance -> Integer }'.        "membrane transitive par-dessus"
unVat offer: compte as: '{ balance -> Integer }'.      "interface d'un vat, vérifiée à l'arrivée"
TypedFacet stubOn: uneRef type: '{ deposit: Integer -> any }'.   "souche : refus au départ"
```

Une facette est un `Proxy` à gestionnaire `TypedFacetHandler`. Elle se comporte ainsi :
- **Messages du protocole** : les arguments sont vérifiés à l'entrée et le résultat à la sortie (`includes:`, nil strict).
  - Un résultat dont le type est un protocole, anonyme ou nommé (`Comparable<Integer>`), sort lui-même en facette de ce protocole.
  - La cible rendue sort en facette, jamais en clair.
- **`perform:` et ses variantes** sont le message qu'ils nomment, vérifié comme lui.
- **Réponses de la facette elle-même**, sans rien demander à la cible : `respondsTo:` (le protocole seulement), `class` (`TypedFacet`), `printString`, `isNil`, `facetType`, `identityHash`, `~~`.
- **Tout autre message**, réflexion comprise (`instVarAt:`, `instVarNamed:put:`, `basicAt:`, `becomeForward:`, `yourself`, `copy`…), lève `FacetViolation` (une `ProxyAccessDenied`), qui nomme le sélecteur ; la cible ne reçoit rien.
- **Frontières** : aucun déballage pour les primitives ; Wire refuse de copier une facette ; un miroir ne lit pas les champs d'un mandataire.
- **Résolution des noms** : tous les noms du type sont résolus à la création. Une facette faite par l'hôte puis servie par un vat léger (`vat run: [facette]`) vérifie donc là-bas sans rien chercher (le `Smalltalk` d'un vat léger ne voit pas les classes du noyau).

**Coût** : un envoi à travers une facette `{ balance -> Integer }` coûte environ 37 000 instructions de la VM, contre 3 000 en direct, 6 000 par `Proxy on:` et 15 000 par `Proxy on:allowing:` (vérifications précalculées par sélecteur ; un nom simple se vérifie par la classe de la valeur, lue sans message).

### Schémas, migrations et compatibilité

`st/kernel/84-typesvaluesschema.st` :

```smalltalk
ancien := TypeShape className: 'Person' fields: {'nom' -> 'String'. 'age' -> 'String'}.
nouveau := TypeShape ofClass: Person.          "champs (hérités compris) et types déclarés"
d := ancien diff: nouveau renames: {'nom' -> 'name'}.
d changes.                       "renommer nom en name, convertir age de String à Integer, ajouter …"
d changelogStepFrom: 3 to: 4.    "étape du changelog des images"
d shapeMigration.                "ShapeMigration : renommages et conversions"
TypeCompatibility sig: 'f: Number -> Integer' replaces: 'f: Integer -> Number'.     "#() : compatible"
TypeCompatibility protocol: nouvelleInterface replaces: ancienneInterface.
TypeShape ofDbInfo: info.        "forme notée par une base objet, typée par la classe vivante"
(TypeShape ofClass: Person) problemsOf: unePersonne.
```

**Différence de deux formes.**
- Chaque champ gardé dont le type change est **élargi** (l'ancien type est assignable au nouveau : rien à faire) ou **converti**.
- `TypeConversion` propose chaîne ↔ symbole, chaîne → nombre, nombre → chaîne, entier → flottant. Une valeur qui ne se convertit pas lève `MigrationError`.
- Un renommage se donne par `renames:`. Il est aussi deviné quand un seul champ est retiré et un seul ajouté, de même type déclaré (pas `any`).

**Changelog.** L'étape produite a des préconditions (`require class C ivars …`) et des opérations structurelles (`rename ivar`, `remove ivar`, `add ivar C n at k`). Une conversion ou un nouvel ordre des champs demande `migrate class C` : la classe de l'hôte déclare alors la différence dans `shapeMigrations` (`{(ancienne diff: (TypeShape ofClass: self)) shapeMigration}`).

**Compatibilité.** Une nouvelle signature remplace l'ancienne si :
- l'ancien type de chaque argument est assignable au nouveau ;
- le nouveau résultat est assignable à l'ancien ;
- un résultat `any` à la place d'un type précis n'est pas compatible.

Un protocole remplace l'ancien s'il comprend encore chacun de ses messages, avec une signature compatible ; cela vaut pour l'interface d'un vat d'une autre version. Le `Deployer` refuse un changeset dont une méthode modifiée ne remplace plus l'ancienne signature déclarée, quand des appelants en dépendent. Le refus donne les problèmes et les appelants (`TypeRefactoring>>usesOf:for:`). `Deployer new allowIncompatibleSignatures` passe outre.

### Filtrage par type et multi-méthodes

`st/kernel/84-typesvaluesmatch.st` :

```smalltalk
x match: {
  'Integer' -> [:n | n + 1].
  'String'  -> [:s | s size].
  'nil'     -> [0] }.
x match: {Integer -> [:n | n + 1]. String -> [:s | s size]. nil -> [0]}.   "classes : le plus rapide"
x match: {'Integer' -> [:n | n]} otherwise: [:v | 0].
m := MultiMethod named: 'collide'.
m on: #('Ship' 'Asteroid') do: [:a :b | …].
m on: #('Ship' 'Ship') do: [:a :b | …].
m value: x value: y.
m install: #collideWith: on: Ship.
```

**Filtrage.**
- La première branche dont le type contient la valeur est évaluée, avec la valeur si son bloc a un argument. Aucune : `TypeMatchError`, ou `otherwise:`.
- Une clé est un texte de type, un `TyType`, une classe ou `nil`.
- Les vérifications des clés en texte se résolvent une fois par site de filtrage (cache par domaine).
- Une classe se teste par `isKindOf:`, `nil` par identité (nil strict).

**Vérificateur.**
- Dans chaque branche, l'argument du bloc a le type du receveur restreint à la branche : `s + 1` dans la branche `'String'` est signalé.
- Le résultat est l'union des branches.
- Un receveur de type connu dont un membre n'est couvert par aucune branche, sans `otherwise:`, donne « filtrage non exhaustif : String | nil sans branche ».

**Multi-méthodes.**
- Le dispatch porte sur les types de tous les arguments, classes ou protocoles structurels ; le cas le plus spécifique gagne.
- Les cas sont rangés à la définition, les plus spécifiques d'abord, et le premier applicable est pris.
- Deux cas qui se recouvrent sans que l'un soit plus spécifique sont refusés à la définition (`MultiMethodAmbiguity`), sauf si leur intersection est déjà définie.
- `install:on:` compile une méthode de renvoi : le receveur est le premier argument.

**Coût** (instructions de la VM par appel, trois branches) :

| | instructions |
|---|---|
| `isKindOf:` écrits à la main | 8 400 |
| `match:` à clés classes | 30 000 (dont 15 000 pour construire les branches à chaque appel) |
| `match:` à clés en texte | 45 000 |
| multi-méthode à quatre cas | 40 000 |

### Types raffinés

`st/kernel/84-typesvaluesrefined.st`. Un type raffiné est un type de base plus un prédicat :

```smalltalk
Positif := 'Integer where [:n | n > 0]' asType.
Positif includes: 3.                    "true"
Positif decode: 0.                      "TypeDecodeError : prédicat faux"
(Arbitrary for: Positif) sample: 10.    "des entiers > 0"
'Array<String where [:s | s notEmpty]>' asType.
<ivar: #balance type: 'Integer where [:n | n >= 0]'>
```

**Lecture.**
- `where` s'applique à tout le type qui le précède, une union comprise.
- Il se lit partout où un type se lit : arguments d'un générique, résultat d'une signature.
- Le bloc est lu jusqu'à son crochet fermant ; les crochets dans une chaîne, un commentaire ou un caractère ne comptent pas.

**Prédicat.** C'est un bloc clos et sans effet visible, vérifié à la lecture (sinon `TypeSyntaxError`) :
- il a un argument ;
- ses noms libres sont des classes (ou `nil`, `true`, `false`) ;
- il n'a ni `self`, `super`, `thisContext`, ni `^`, ni affectation hors de ses propres variables ;
- il n'envoie aucun message qui modifie ou écrit au-dehors : `at:put:`, `add:`, `remove…`, `become…`, `perform…`, `show:`, `printNl`…

Une erreur pendant le prédicat vaut faux.

**Usages.**
- `includes:` vérifie la base, puis le prédicat.
- Le décodage, les constructeurs et les facettes en profitent par `includes:`.
- Les générateurs filtrent les valeurs de la base, au plus 200 essais (`ArbitraryError` au-delà : écrire un générateur, `arbitrary:`).
- La réduction ne propose que des valeurs qui satisfont le prédicat.
- Le vérificateur traite un type raffiné comme son type de base, sans preuve.

### Formulaires, DSL et saisies typés

`st/kernel/84-typesvaluesform.st`. Une classe dont les champs sont déclarés (`<ivar: #x type: 'T'>`) s'édite sans code écrit à la main :

```smalltalk
f := TypedForm for: Account.           "nouveau ; TypedForm for: unCompte : copie modifiée"
f text: '120' for: 'balance'.
f errorOf: 'balance'.                  "nil, 'nombre attendu', 'prédicat faux : …', '… au lieu de T'"
f apply.                               "Account build: / with: ; BuildError qui nomme le champ"
f dialog.                              "dialogue (console et IHM native) ; OK rend l'objet"
```

**Genre de chaque saisie, tiré du type :**
- texte (`String`, `Symbol`) ;
- nombre ;
- case à cocher (`Boolean`) ;
- liste (`Array<Symbol>`…, éléments séparés par des blancs ou des virgules) ;
- sous-formulaire (une classe aux champs déclarés, en ligne dans le dialogue : `owner.name`) ;
- JSON décodé par le type pour le reste.

Un champ `| nil` a une case « vide ». Un sous-formulaire `| nil` laissé tel quel vaut nil.

**Le même contrôle ailleurs :**
- **DSL relu sans exécution** : `TypedReader read: 'Account build: [:b | b label: #c; balance: 9]' as: Account` n'accepte que les messages des champs sur des littéraux. `TypedReader dslStringOf: a` écrit la forme canonique.
- **Tableur** : `sheet column: 'B' type: 'Integer where [:n | n > 0]'` refuse une valeur saisie hors du type (`enter:at:`, message de l'outil). Les formules ne sont pas vérifiées.
- **Inspecteur** : écrire dans un champ déclaré une valeur hors de son type est refusé avec le message (`TypedForm errorOf:field:of:`).

### Fournisseurs de types et synthèse

`st/kernel/84-typesvaluesprovider.st`.

**Fournisseurs** (l'idée de F#). Un exemple de données donne un type, déclaré en protocole nommé dans l'environnement standard (Workspace, décodeurs) :

```smalltalk
TypeProvider declare: 'Ville' csv: 'nom,habitants
Brest,139000'.                          "{ habitants -> Integer; nom -> String }"
villes := 'Ville' asType fromCsv: texte.
villes first habitants                  "le vérificateur et la complétion connaissent le champ"
TypeProvider declare: 'Commande' json: exemple.    "un objet, ou un tableau d'objets"
TypeProvider declare: 'Client' sql: 'CREATE TABLE client (id INTEGER PRIMARY KEY, nom TEXT NOT NULL)'.
TypeProvider typeOfJson: exemple.       "le type, sans le nommer"
```

**Inférence :**
- que des entiers donnent `Integer` ;
- des nombres, `Float` ou `Float | Integer` ;
- `true`/`false` donnent `Boolean`, et le reste `String` ;
- une case vide, un `null` ou une clé absente d'un des objets ajoute `| nil` ;
- les objets imbriqués deviennent des protocoles imbriqués.

**Noms et limites :**
- Un en-tête qui n'est pas un identificateur devient un identificateur (`Code postal` → `code_postal`).
- `TypeProvider csvRows: texte as: 'Ville'` relit le CSV avec ces noms.
- Les textes sont bornés et rien n'est évalué.

**Accès typé.** Le vérificateur type `'T' asType decode:` (`fromJson:`, `fromWire:`) en `T`, et `'T' asType fromCsv:` en `Array<T>`. La complétion propose les messages d'un protocole, nommé ou écrit.

**Synthèse guidée par les types.** Le type sert de spécification :

```smalltalk
((TypeSynthesis from: 'String' to: 'Integer') examples: {'abc' -> 3}) candidates.
                                        "x size, …"
```

Ce que fait `TypeSynthesis` :
- **Recherche** : les compositions d'une méthode unaire, ou de deux avec `maxDepth: 2`, dont les signatures déclarées mènent du type de départ au type d'arrivée.
- **Vérification** : chaque candidat, écrit en méthode avec ses `<arg:>` et `<returns:>`, passe par le vérificateur.
- **Essais** : il est appelé sur des valeurs générées du type de départ (résultat dans le type d'arrivée) et sur les exemples donnés.
- **Sûreté** : les sélecteurs qui écrivent, affichent, arrêtent ou évaluent ne sont jamais essayés (`TypeSynthesis forbiddenWords`).

### Représentation choisie par le type

`st/kernel/84-typesvaluesstorage.st`. `Array ofType: 'Character' new: n` rend un `TypedArray`, dont la représentation vient du type des éléments (les *storage strategies* de PyPy) :

| Représentation | Stockage | Éléments | Départ |
|---|---|---|---|
| `#string` | `String` | `Character` de code < 256 | `Character value: 0` |
| `#bytes` | `ByteArray` | entiers de 0 à 255 | `0` |
| `#general` | `Array` | tout | `nil` |

**Choix de la représentation.**
- `Character` donne `#string`.
- `Integer`, `SmallInteger`, ou un type raffiné de base entière donnent `#bytes`.
- Un type qui admet nil, ou tout autre type, donne `#general`.

**Bascule.** À la première valeur qui ne tient pas, le contenu passe en `#general`, sans retour : le comportement reste celui d'un `Array` (`at:`, `at:put:`, bornes, `collect:`, `=`, `copy`, `become:`).

**Ce qui ne change pas.** Entiers courts et flottants courts sont déjà des valeurs immédiates dans cette VM : un tableau de nombres n'a rien à gagner d'une représentation en mots. Rien ne change dans la disposition des objets ni dans le contrat de l'image.

### Décoder et encoder par un type (JSON, CSV, Wire)

Le type sert de schéma (`st/kernel/84-typesvaluesdecode.st`) :

```smalltalk
t := '{ name -> String; age -> Integer | nil; tags -> Array<Symbol> }' asType.
r := t fromJson: '{"name": "Alice", "tags": ["a", "b"]}'.   "un TypedRecord : r name, r tags"
t toJson: r.                                                 "texte canonique, clés triées"
t fromJson: '{"name": 3, "tags": ["a", 4]}'.                 "TypeDecodeError : name : String attendu, reçu 3"
t decode: data ifInvalid: [:errors | …].                     "toutes les fautes, chacune avec son path"
'Person' asType fromJson: '{"name": "Bob"}'.                 "une instance, construite par build:"
'Person' asType fromCsv: texteAvecEnTête.                    "une instance par ligne"
```

**Données.** Elles forment un arbre neutre :
- nil, booléens, nombres, chaînes ;
- `Array` ;
- `Dictionary` à clés chaînes, ou tableau de paires, la forme de Wire qui n'a pas de tables.

**Correspondance avec le type** :
- **Scalaires** : la donnée telle quelle. `Float` accepte un entier ; `Symbol` et `Character` se lisent d'une chaîne.
- **Unions** : le premier membre qui décode.
- **Collections** : élément par élément.
- **`Dictionary<K, V>`** : les clés sont lues de leur chaîne.
- **Tuples** : un tableau de la bonne taille.
- **Protocoles unaires** : un `TypedRecord`. Un champ absent n'est permis que si son type admet nil ; un champ en trop est refusé.
- **Classes aux champs typés** : construites par `build:`, avec champs obligatoires, défauts et `validate`.
- **Autres classes** : seulement une instance déjà faite.

**CSV.** Une case se lit selon le type, et une case vide est un champ absent.

**Erreurs.** `TypeDecodeError` donne `path` (clés et indices), `problem` et `messageText` (`tags/2 : Symbol attendu, reçu 4`).

**Bornes.**
- Profondeur 64 et 100 000 éléments, au décodage comme dans `Json parse:` et `Csv parse:`.
- Un nombre JSON a au plus 4096 chiffres.
- Au-delà, l'erreur est celle du format (`JsonError`, `CsvError`, `TypeDecodeError`).

**Limite.** Sous `any`, Wire relit une table en tableau de paires, faute de tables dans le format.

**Fuzz.** Cibles `json` et `typedecode`.

### Constructeurs et copies modifiées (`build:`, `with:`)

Les types des variables d'instance (`classTypes`) donnent un constructeur, sans setter dans la classe
(`st/kernel/84-typesvaluesbuild.st`) :

```smalltalk
Object subclass: Person [
  | name email age |
  Person class >> classTypes [
    <ivar: #name type: 'String'>
    <ivar: #email type: 'String | nil'>
    <ivar: #age type: 'Integer' default: 0>
  ]
  validate [ ^age >= 0 or: ['age : négatif'] ]
]
p := Person build: [:b | b name: 'Alice'; age: 30].
p2 := p with: [:b | b age: 31].        "p inchangé"
```

**Le constructeur.**
- Il accepte `nom:` pour chaque variable déclarée, superclasses comprises.
- Un nom que tout objet comprend déjà se donne par `b set: #value to: 4`.
- Tout autre message est un champ inconnu.

**Validation par `build`.** C'est le seul point de validation :
- un champ dont le type exclut nil et qui n'a pas de valeur par défaut est obligatoire ;
- chaque valeur doit être dans son type (`includes:`, avec self la classe construite) ;
- valeur par défaut : `<ivar: #x default: littéral>`, ou `<ivar: #x type: 'T' default: l>`. true et false ne s'écrivent pas dans un pragma ;
- crochet `validate` : il rend true ou nil si l'objet est valide, false ou un texte qui nomme le champ sinon.

Toute erreur est une `BuildError` (`buildClass`, `field`).

**`with:`.**
- Il recopie les variables non déclarées.
- Il valide la copie.
- Il ne modifie jamais le receveur.

**Création par `build:` seulement** : une classe qui l'exige écrit `C class >> new [ ^self buildOnly ]`.

**Forme d'une classe.** Elle est gardée par domaine, et relue quand une méthode `classTypes` de la
chaîne ou les variables d'instance changent. Un `build:` coûte environ 0,3 ms dans la CLI.

**Pas encore fait** :
- le gel des instances (`<frozen>`), qui demande une primitive de gel ;
- la vérification statique des messages du constructeur ;
- les raccourcis `withAge:`.

## Limites

- Le typage n'est **pas sûr**, comme celui de TypeScript : `any`, la covariance des génériques, la bivariance des arguments de messages, le rétrécissement des variables d'instance et l'absence de contrôle d'« utilisation avant affectation » laissent passer des erreurs. Le but est d'attraper les erreurs courantes, pas de prouver un programme.
- Sans base de faits, l'inférence du vérificateur ne porte que sur les résultats des méthodes : les arguments et les variables d'instance non annotés y restent `any`. La base les infère, sous l'hypothèse du monde clos (voir plus haut) ; son calcul sur tout le système prend plusieurs minutes.
- Il n'y a pas de surcharge : une signature par sélecteur et par classe.
- Il n'y a pas non plus de types littéraux (`#foo`), ni d'intersections, ni d'alias de types.
- Un pragma `<ivar:…>` écrit dans le corps d'une classe n'est vu que quand on vérifie le texte source (`typecheck file:`). Pour une classe chargée, il faut passer par `classTypes`.
- La vérification passe par le parser écrit en Smalltalk : compter environ 0,3 s par classe du noyau la première fois (tout le système : environ 2 minutes avec 4 VM enfants), presque rien ensuite grâce au cache. Elle reste rapide pour une méthode au Ctrl-S.
- Les pragmas de typage sont ignorés par les deux compilateurs : le code produit est identique, octet pour octet.
