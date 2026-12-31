# Vats : objets qui se parlent entre conteneurs

> Pour faire travailler plusieurs cœurs (parallélisme de données, tampons partagés, rejeu), voir [`parallelisme.md`](parallelisme.md).

Un **vat** (le mot vient du langage E) est un ensemble d'objets servi par une file de messages et
un seul processus, qui les traite **un par un, jusqu'au bout** : un *tour*. Ici, chaque VM a son
vat (`Vat local`) ; un conteneur (`VmWorld`) est une VM à part, donc un vat à part. Les vats ne
partagent aucun objet : ils échangent des messages copiés et des **références lointaines**.

Vocabulaire commun : un vat léger, un vat dans une VM enfant, un conteneur et un module sont des
**domaines** de préréglages différents (`Domain spawn: DomainSpec lightVat`, `vat`, `container`,
`module`), avec un même protocole (`evaluate:`, `run:`, `link:`, `state`, `stop`, `supports:`) ;
une membrane est un **bord** transitif, une facette un bord non transitif ; voir
[domaines.md](domaines.md). Les classes décrites ici restent celles d'en dessous.

Ce guide suit le plan des vats (étapes 0 à 10) ; les détails d'implémentation sont dans
[`docs/journal/vats.md`](journal/vats.md).

## Promesses et envois différés (dans une VM)

```smalltalk
p := obj eventual foo: x.        "rend tout de suite une Promise ; foo: x est fait dans un tour"
p then: [:v | …] catch: [:e | …] "rappels, chacun dans un nouveau tour"
p bar                            "un message à une promesse attend sa résolution, puis va à la valeur"
(Promise all: {p. q}) then: [:vs | …]
r := PromiseResolver new.        "une promesse à résoudre soi-même : r promise, r resolve: v, r break: e"
```

Une `Promise` n'a pas de superclasse : elle ne comprend que son protocole (`then:`, `catch:`,
`wait`, `isPending`, `value`, `reason`, `printString`…) et quelques prédicats (`isNil`, `isNumber`,
`isKindOf:`…) ; tout autre message lui est envoyé « pour plus tard ». Pour savoir si un objet est
une promesse sans lui envoyer de message : `Promise isPromise: x`.

**E strict** : `p wait` (la valeur, ou `BrokenPromise`) est interdit **pendant un tour**
(`VatError`) : un tour ne bloque jamais. Il est permis ailleurs : REPL, tests, autres processus.

Les rappels d'une promesse déjà résolue passent quand même par un nouveau tour. Les messages
envoyés par une même référence arrivent dans l'ordre d'envoi.

## Parler à un conteneur

```smalltalk
w := VmWorld new.                "tâche du groupe de fils (file déterministe sous horloge virtuelle)"
r := w root.                     "référence lointaine vers l'objet d'amorce de l'enfant"
(r evaluate: '3 + 4') wait.      "→ 7"
c := (r evaluate: 'OrderedCollection new') wait.   "une FarRef : l'objet reste dans l'enfant"
c add: 5.                        "envoi lointain : rend une promesse"
(r evaluate: '[:x | x foo]' with: obj).            "obj passe par référence : l'enfant reçoit une FarRef"
```

`VmWorld cloneOf:` met la source en pause et attend la fin de sa tranche en cours avant de la
copier. Cette attente suspend seulement le processus Smalltalk appelant, pas le fil hôte.

- **Copie ou référence** : nil, booléens, petits entiers, caractères, symboles, chaînes, ByteArray
  et tableaux sont copiés ; les objets d'une classe déclarée dans le registre de copie
  (`Vat local copyRegistry: aDataRegistry`) aussi ; tout le reste passe **par référence** et devient
  chez l'autre une `FarRef` (une seule par objet). Une `FarRef` qui revient chez son exportateur
  redevient l'objet lui-même.
- **Erreurs** : une erreur lointaine rompt la promesse avec une `RemoteError` (`remoteClass`,
  `messageText`, `remoteFrames` : la pile de l'autre côté en texte).
- **Autorité** : l'enfant n'obtient rien de l'hôte sans qu'on le lui donne : `w offer: obj` (puis
  `Vat parent` dans l'enfant). Un numéro de référence forgé ne désigne rien.
- **Pipelining** : un message envoyé à une réponse pas encore arrivée part vers elle sans attendre :
  `((r evaluate: 'OrderedCollection new') add: 3; yourself) size` ne coûte qu'un aller-retour.
- **Lien mort** (conteneur tué, fini) : les promesses en attente sont rompues avec `VatGone` ;
  `aFarRef whenBroken: [:ref | …]`.

## Mémoire

- `aFarRef release` : l'autre vat pourra oublier l'objet (les envois en vol sont comptés).
- Sans `release` : une `FarRef` que plus personne ne tient est collectée, et sa finalisation rend
  la référence toute seule (références faibles : `WeakRef`, `WeakRegistry`).
- Limite : un cycle d'objets qui traverse deux vats n'est jamais collecté.

## Membranes et capacités

```smalltalk
m := Membrane on: capacité allowing: #(#read: #names).
w sealed: true.
w offer: m proxy.                "l'enfant scellé ne peut que lire ces fichiers"
m revoke.                        "plus rien ne passe"
```

Une membrane enveloppe tout ce qui la traverse, dans les deux sens (résultats, arguments, blocs) ;
`revoke` coupe tous ses mandataires d'un coup ; `allowing:` restreint les messages. Une erreur de
l'autre côté ressort en `MembraneError` (son texte seulement). Exemple de capacité :
`DirectoryCapability on: 'rép'` (`read: nom`, `names`).

## Frères

```smalltalk
w1 introduce: (w2 root evaluate: 'Smalltalk at: #Coll put: OrderedCollection new') wait as: #coll.
(w1 root evaluate: '(Vat named: #coll) add: 5')    "w1 parle à un objet de w2"
```

Les messages passent d'abord par le parent (relais). Le parent relie aussi les deux frères
(`VM_LINK`) et leur fait échanger un « cadeau » : la référence prend alors une **route directe**,
sans que le code le voie (même identité ; ordre des messages gardé ; repli par le relais :
`VatConnection handoffs: false`).

## Pièges

- **Ne rien envoyer à une `FarRef` ou une `Promise` qu'on croit locale** : `ref -> x`, `ref printOn:`
  hors de son protocole partent vers l'objet lointain. Dans le code qui manipule des références,
  tester par `FarRef isFarRef:` / `Promise isPromise:`.
- **`ifTrue:`, `and:`, `whileTrue:`… sur une promesse ou une référence** (compilés en ligne : ce
  n'est pas un envoi) : erreur ordinaire `NonBooleanReceiver` signalée sur place, avec un message
  qui dit quoi faire (« non-boolean receiver: a Promise (use then:, …) ») ; dans un tour, elle rompt
  la promesse de la réponse, le vat continue. Écrire `p then: [:b | b ifTrue: […]]`.
- **Calculer avec des promesses** : les résultats d'envois lointains sont des promesses ; `0 + p`
  est une erreur (« argument is not a number »). Écrire `p then: [:v | 0 + v]`, ou
  `(Promise all: ps) then: [:vs | …]`.
- **`World`** (la façade des anciens mondes, utilisée par l'outil des conteneurs) laisse l'enfant
  **en pause** entre deux demandes : ses vats ne tournent pas entre-temps. Utiliser `VmWorld`.
- **Tests** : le processus des tours et le processus principal ont la même priorité ; un test qui
  vérifie l'ordre exact coupe les tranches (`Processor timeSlice: 0`), et `Vat local waitIdle`
  attend que les tours soient faits.

## Outils

- L'inspecteur montre les champs d'une promesse (état, valeur, question lointaine), d'une
  `FarRef` (canal, numéro, route, libérée, rompue) ou d'un mandataire de membrane, sans rien leur
  transmettre.
- L'outil des conteneurs indique ce que porte le lien (exportés, importés, questions en attente,
  réponses gardées, relayés, erreur) et, pour un conteneur mort, ce qu'il a écrit avant de mourir
  (`VmWorld>>deathDetail`).

# Vats légers : des vats dans une même VM

Un `VmWorld` coûte une VM (≈ 30 ms à créer, des dizaines de Mo, une copie Wire à chaque message).
Pour structurer du code **de confiance** en vats sans payer ce prix, `Vat light` crée un vat dans
le même tas : sa file de tours, son processus, la même API (promesses, pipelining, E strict,
`whenBroken:`). Le code **non fiable** reste dans un `VmWorld` : un tas partagé n'a ni quota de
mémoire ni quota de temps par vat.

```smalltalk
| v |
v := Vat light: 'calc'.
(v evaluate: '(1 to: 10) inject: 0 into: [:a :b | a + b]') wait printNl.   "55"
(v run: [OrderedCollection new]) wait                                       "une LightRef"
```

Entre vats légers, rien n'est copié par Wire : un objet modifiable passe en **référence**
(`LightRef`), les chaînes et tableaux sont copiés à la frontière (comme entre VM), les immuables
(entiers, symboles, objets gelés, classes) passent tels quels ; une `LightRef` qui revient chez son
propriétaire redevient l'objet.

## La sûreté de la structure

Dans un tas partagé, une corruption du runtime tue tous les vats. Le runtime refuse donc
lui-même ce qui le casserait, pour tout le monde (hôte compris) :

- une méthode est **vérifiée puis gelée** à son installation (indices, sauts, littéraux, pile) ;
- les champs qu'il lit sans contrôle (classes, contextes, méthodes, blocs, processus, caractères)
  sont **en lecture seule** pour le Smalltalk ; les symboles sont gelés ; la forme des classes du
  runtime est fixée ;
- les tables d'une classe (méthodes, noms des variables, variables de classe) sont gelées ;
- écrire la structure (créer une classe, compiler, changer une forme…) demande un **miroir de
  structure** (`StructureMirror`, une capacité : atténuable, révocable) ; l'hôte a la racine.

## La vue : ce qu'un vat peut nommer

Un vat léger ne voit que ce que sa **vue** (`VatView`) lui donne ; elle se lie une fois, comme un
module, et un nom absent est une **erreur de link** (`LinkError`, avant toute exécution) :

```smalltalk
| view v |
view := VatView standard.          "classes de base sans autorité : ni Smalltalk, ni Transcript, ni fichiers"
view share: #Date.                 "l'Association même de la globale : à jour, non affectable"
view at: #limit put: 10.           "liaison privée au vat"
view far: logger as: #Logger.      "toujours une LightRef"
view allow: #at:ifAbsent:.         "un sélecteur de plus"
v := Vat light: 'app' view: view.
```

- **Sélecteurs** : chaque vat a sa **table de symboles** (`VatSymbols`). Il n'envoie que les
  sélecteurs que sa vue importe (`allow:`, `VatView standardSelectors`) ; tout autre symbole — et
  tout ce qu'il fabrique par `asSymbol` — est un symbole **privé** : même texte, autre objet, que
  rien du système ne comprend. Un symbole qui passe d'un vat à l'autre est traduit par son nom ;
  le sélecteur d'un message ne l'est pas.
- **Primitives** : dans un processus d'un vat léger (son code, le code de l'hôte qu'il exécute,
  ses processus), le runtime refuse la sortie, les globales du système, la compilation libre, la
  structure, `become`, tout le tas, les appels système, le Lisp du runtime… ; ni `<primitive:>` ni
  `thisContext` dans son code.
- **Vats emboîtés** : un vat crée des vats enfants qui ne voient qu'une partie de sa vue et
  n'importent que ses sélecteurs. `run:` est réservé à l'hôte.

## Capacités : rendre des primitives à un vat

Un processus d'un vat léger n'a pas les primitives d'autorité. Une **capacité** (`Capability`) les
lui rend, par genre — `#output #globals #compile #processes #heap #system #terminal #runtime
#worlds` — pour le code de l'hôte qui s'exécute sous `grant:` :

```smalltalk
| files |
files := Capability system attenuateTo: #system.   "appels système seulement"
files grant: [Fs read: '/notes/a.txt']               "permis même dans un processus d'un vat"
files revoke                                         "plus rien, ni pour ce qui en vient"
```

- seul le runtime crée une capacité ; la racine est prise par le noyau (`Capability system`, nil
  dans un processus d'un vat) ; `attenuateTo:` ne fait que restreindre ; la posséder, c'est avoir
  le droit : une **facette** (les fichiers d'un répertoire…) la garde pour elle ;
- le **code d'un vat** (compilé contre sa table de symboles : `CompiledMethod>>isVatCode`) n'en
  reçoit jamais rien : un rappel du vat (bloc, méthode d'un de ses objets, gestionnaire
  d'exception) exécuté pendant un `grant:` de l'hôte reste refusé ;
- un processus créé pendant un `grant:` n'en hérite pas ;
- l'administration des vats (miroirs de structure, mémoire retenue) n'est jamais rendue.

Un vat **pour du code de l'hôte** (`Vat forHostCode: 'nom'`) a les refus, les quotas et l'arrêt d'un
vat léger, mais ni vue ni table de symboles : le code qu'on y fait tourner est compilé pour l'hôte
(une application du bureau), et `asSymbol` doit y rendre les symboles de l'hôte (dans un vat qui a
sa table, `'meta' asSymbol ~~ #meta` pour du code de l'hôte). Il n'évalue pas de texte.

Les outils voient le système vivant par un environnement (`LiveEnvironment`) ; donné à un vat, il
garde une capacité : `LiveEnvironment full` (genres `#globals #compile #heap #output #system`) ou
`LiveEnvironment readOnly` (`#globals #heap` : liste des classes, sources, senders, catégories ;
modifications refusées par `MirrorError`), créés par l'hôte ; `LiveEnvironment granted: aCapability`
pour d'autres genres. Ses lectures s'exécutent sous `run:`, ses modifications sous `modify:`.

Processus et cadres par miroirs : `ProcessMirror on: p` (hôte : nom, état, cadres, `suspend`,
`resume`, `terminate`, `interrupt`), `ContextMirror on: ctx` (libellé, source, ligne, variables ;
`restartFrom:` vérifie le droit avant de dérouler la pile). `aVat processMirrors` : miroirs bornés
aux processus du vat, dont les opérations sont servies par une capacité `#processes` que l'hôte a
donnée au vat à sa création — depuis le vat, `Vat current processMirrors` ne montre que les siens.
`Capability isGranted: #genre` demande si une primitive de ce genre serait permise ici.
L'application « Processus d'un vat » (`VatProcessTool openIn: desktop on: aVat`, depuis l'hôte ;
touche `p` de l'outil des vats) montre ces miroirs dans un autre vat.

Extensions de l'utilisateur dans un vat : `~/.st/extensions/vat/*.st`, modules chargés dans le vat
`VatExtensions vat` (`VatExtensions load: texte named: nom`, `loaded`, `reset`) ; leur vue donne
`Bureau`, une `DesktopFacet` (voir `docs/applications.md`).

Pour les fichiers, les programmes et le réseau, une facette plus fine : **`FileAccess`** (racines en
lecture ou en écriture, `allowExec:`, `allowNetwork:`), posée dans l'environnement d'un processus
(`#fileAccess`, héritée par ceux qu'il crée) ; un appel système refusé dans un vat passe par elle
(repli de `Fs class>>primSys:…`). TLS in a vat (`docs/tls.md`, "Authority"): the session ops are
allowed, keys and certificates are files under the vat's roots, and a refusal is `TlsError
#refused` :

```smalltalk
| acc p |
acc := FileAccess new.                       "hôte seulement"
acc addRoot: '/notes' writable: true.
p := vat newProcess: [Fs read: '/notes/a.txt'].
p environment at: #fileAccess put: acc.
p resume.
acc revoke
```

## Modules instanciés

Un module est un texte de classes (syntaxe GNU), analysé sans rien exécuter ; l'instancier dans
un vat crée de **vraies classes neuves, sans globale**, compilées contre sa vue et sa table de
symboles :

```smalltalk
| m inst |
m := VatModule named: 'Geo' source: 'Object subclass: Point [
  | x y |
  Point class >> x: ax y: ay [ ^self new setX: ax y: ay ]
  setX: ax y: ay [ x := ax. y := ay ]
  + p [ ^Point x: x + p x y: y + p y ]
]
Integer extend [ double [ ^self * 2 ] ]'.
inst := v instantiate: m.
(v evaluate: '3 double') wait                  "6 — invisible hors du vat"
```

- une méthode dont le sélecteur n'est pas importé est **privée au vat** ;
- chaque instanciation a ses variables de classe (valeurs initiales évaluées dans un tour du vat) ;
- une classe partagée ne s'étend que sous un **sélecteur privé** (retiré quand le vat s'arrête) ;
- link **tout ou rien** ; ces classes ne sont **pas persistantes** (la base objet, le registre de
  données et Wire les refusent ; entre vats, leurs instances passent en référence) ;
- `Vat local instantiate: m` : instanciation **canonique** (classes globales de l'hôte, persistantes) ;
- `inst reload: m2` : **rechargement** — tout est compilé à blanc d'abord, puis les classes
  changent de forme sur place (même identité, instances migrées par nom, variables de classe
  gardées, méthodes disparues retirées). Refusé sans effet : erreur, sous-classe hors du module,
  méthode en cours qui dépend de l'ancienne forme.

## Publier

Ce qu'un vat écrit reste à lui. Pour le rendre au système, l'hôte lui donne la facette d'une
capacité `SystemChanges` :

```smalltalk
| cap view v |
cap := SystemChanges mirror: (StructureMirror system attenuateTo: {Object}).
view := VatView standard. view allow: #publish:; allow: #preview:.
view far: (cap publisherFor: view) as: #Publisher.
v := Vat light: 'dev' view: view.
(v evaluate: 'Publisher publish: ''Object subclass: Counter [ | n | next [ n := (n ifNil: [0]) + 1. ^n ] ]''') wait
    "#(#published '+ class Counter' '+ Counter>>next')"
```

Le texte est examiné, relu (`cap reviewer: [:libellés | vrai pour accepter]`), puis appliqué par
le `Deployer` dans un tour de l'hôte, et journalisé (`cap log`). Par défaut : ajouts permis,
redéfinitions (`allowRedefinitions:`) et changements de définition (`allowShapeChanges:`) refusés,
et le code publié par un vat **n'en peut pas plus que lui** (noms partagés par sa vue, sélecteurs
qu'il importe ou que la publication définit, ni primitive, ni `thisContext`, ni affectation d'une
globale). `cap attenuateTo: classes` restreint, `cap revoke` retire tout. Ne pas publier = abandonner :
ce qui est privé disparaît avec le vat.

## Outils des vats légers

- Application **« Vats légers »** (menu Applications, V) : `n` crée un vat léger (son nom, les
  globales à partager et les sélecteurs à importer en plus de la vue standard) ; `m` y instancie un
  module depuis un fichier `.st` (rechargé si un module du même nom y est déjà) ; les vats légers vivants, leur vue (noms
  par mode : partagé, privé, lointain, module), leurs symboles, leurs modules et extensions ;
  Entrée évalue dans le vat (contre sa vue), `b` ouvre le Browser sur sa vue, `i` inspecte, `d`
  arrête.
- `VatEnvironment on: vat` (Browser sur la vue) : une classe partagée y est en lecture seule (la
  changer = la publier) ; une classe d'un module du vat se compile contre sa vue (méthodes privées
  au vat).
- `VatReport of: vat` : la même description en texte.
- `Vat denialsDuring: [ … ]` (hôte) : les primitives refusées aux processus des vats pendant le bloc
  (numéro → nombre ; `Vat methodsWithPrimitive: n` dit quelles méthodes la portent) — pour savoir
  pourquoi du code échoue dans un vat.
- `vat newProcess: [ … ]` (hôte) : un processus du vat hors de ses tours (il peut attendre ; refus,
  quotas et `stop` du vat).

## Pièges des vats légers

- **Une `LightRef` relaie tout** (sauf son protocole) : `ref describe` envoie `describe` avec le
  symbole global — si la méthode du vat a un sélecteur privé, c'est un `doesNotUnderstand:`.
  Faire calculer le vat lui-même (`v evaluate: '…'`).
- **Quotas** (posés par l'hôte). Without them, an endless allocation or recursion fills the shared
  heap down to the room the runtime keeps for the host, and the vat is then stopped ("heap exhausted",
  docs/memoire.md): the VM survives, but the vat may take most of the heap first, and other vats with
  it. A flood of messages is bounded only by `maxPending:`.

  ```smalltalk
  vat maxProcesses: 10.         "processus vivants créés par son code"
  vat maxPending: 1000.         "messages en attente : au-delà, la promesse est rompue"
  vat maxTurnBytes: 4000000.    "octets qu'un tour peut allouer : au-delà, le tour échoue"
  vat maxMemory: 20000000.      "octets que lui seul retient : au-delà, il est arrêté (stopReason)"
  ```

  Le dépassement est une `VatQuotaError`. Le budget par tour est compté par le runtime (sans coût
  sur le chemin rapide de l'allocation) et refuse d'avance un gros objet ; la mémoire retenue est
  mesurée par un marquage à part (`vat retainedBytes`), par une garde de l'hôte toutes les
  `Vat memoryCheckMs` ms au plus souvent (la mesure est d'un bloc, la garde ne prend pas plus de
  `Vat memoryCheckShare` % du temps, 10 par défaut : pour un gros tas, une mesure toutes les
  quelques secondes) : elle réagit avec retard, d'où le budget par tour contre une croissance
  rapide. Un quota borne une attaque sans isoler : le code vraiment non fiable va dans un
  `VmWorld`, où il meurt seul (« conteneur mort : tas plein »).
- **`stop`** termine le processus des tours, **les processus que le code du vat a créés** et ses
  vats enfants ; un processus d'un vat arrêté ne peut plus en créer (une fork bomb s'éteint).
- **Une erreur non rattrapée dans un processus d'un vat** (hors de ses tours) va au gestionnaire du
  vat (`onError:`) et ne termine que ce processus : elle n'arrête pas la VM.
- `tests/stl/88-vathostile.st` rejoue ces attaques (boucle, inondation, fork bomb, vats enfants,
  symboles ; mémoire, récursion et inondation exponentielle dans un conteneur).
  `tests/stl/88-vatmemory.st` fills the shared heap from light vats (small live objects, endless
  recursion, objects too big): each vat is stopped or refused, the host and another vat go on.
- **Rechargement** : une valeur initiale qui échoue après le changement de forme laisse le
  rechargement appliqué ; une classe retirée du module reste liée.
