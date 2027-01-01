# Mandataires

Un mandataire (`Proxy`) se tient à la place d'un objet, sa **cible**, et confie chaque message qu'il reçoit à son **gestionnaire** (`ProxyHandler`). Il sert à faire une membrane, un objet chargé à la demande (base objet), une référence vers un autre vat ou un autre nœud, un espion pour les tests, ou une vue en lecture seule.

L'historique et les mesures sont dans [journal/proxys.md](journal/proxys.md) ; le corpus qui vérifie chaque ligne du tableau ci-dessous est `tests/sunit/proxytransparency.st`.

## Créer un mandataire

```smalltalk
p := Proxy on: anObject.                          "transmet tout à anObject"
p := Proxy target: anObject handler: MyHandler new.
```

Un `Proxy` n'a ni superclasse ni méthode : il n'a **aucun nom réservé**. Il ne se crée que par `Proxy target:handler:` (`basicNew` est refusé), et le gestionnaire doit être un `ProxyHandler`.

## Écrire un gestionnaire

Le runtime active directement une méthode du gestionnaire, selon le nombre d'arguments :

```smalltalk
proxy: p target: t send: sel
proxy: p target: t send: sel with: a                   "1 à 3 arguments : with:with:…"
proxy: p target: t send: sel withArguments: args       "4 et plus"
```

Le receveur de cet appel est le gestionnaire lui-même : il n'est jamais intercepté. `ProxyHandler` transmet tout à la cible avec la politique par défaut décrite plus bas. Un gestionnaire spécialisé redéfinit ce qu'il veut, et appelle `super` pour le reste :

```smalltalk
ProxyHandler subclass: ReadOnlyHandler [
  proxy: p target: t send: s with: a [
    (s endsWith: ':') ifTrue: [^self error: 'lecture seule'].
    ^super proxy: p target: t send: s with: a
  ]
]
```

`targetOf: p` donne la cible d'un mandataire **à son gestionnaire seulement** (nil pour un autre gestionnaire ou un autre objet). Un autre code n'a que le mandataire.

## Mandataire à cœur

Quand une référence a un protocole propre de plusieurs messages (promesse, référence d'un vat, membrane), on écrit un **cœur** plutôt qu'un gestionnaire.

Le cœur est une sous-classe de `ProxyCore`, une classe racine sans superclasse dont le seul champ est `proxy`. Il définit `forward:arguments:` pour les messages qui ne sont pas les siens. On le crée par `ProxyCore class >> proxyFor:`, qui rend le mandataire.

```smalltalk
ProxyCore subclass: Ticket [
  | numero |
  Ticket class >> numero: n [ ^self proxyFor: (self basicNew setNumero: n) ]
  setNumero: n [ numero := n ]
  numero [ ^numero ]
  forward: aSelector arguments: args [ ^Vat current send: aSelector arguments: args to: proxy ]
]
```

`CoreHandler default`, le gestionnaire de tous les cœurs, traite un message ainsi :
- `identityHash` et `~~` regardent le mandataire ;
- `perform:` et ses variantes sont déballés : c'est le message lui-même ;
- une méthode du cœur est exécutée par lui ; s'il rend `self`, l'appelant reçoit le mandataire ;
- `class` et `basicClass` rendent la vraie classe du cœur, sauf si le cœur redéfinit `class` ;
- tout autre message arrive au `doesNotUnderstand:` du cœur, qui le passe à `forward:arguments:`.

Le cœur n'hérite pas d'`Object` : ses méthodes n'envoient à `self` que ses propres messages.

Le cœur ne sort jamais : là où l'identité compte (argument, réponse, rappel), ses méthodes nomment `proxy` et non `self`. Le cœur n'est jamais déballé pour une primitive.

## Blocs, méthodes, chargement paresseux

**Un bloc** se met sous un mandataire comme tout objet : `value`, `value:`… et `numArgs` passent par le gestionnaire partout où le bloc est reçu par un envoi (`collect:`, tri, `on:do:`, `ensure:`, `and:`). Les formes inlinées (`ifTrue:`, `whileTrue:`, `to:do:`, `ifNil:`, `timesRepeat:` avec un bloc littéral) ne sont pas des envois et n'acceptent qu'un bloc littéral : rien n'a changé pour elles.

**Une méthode** s'enveloppe par un `MethodProxy`. Une sous-classe redéfinit `run: sélecteur with: arguments in: receveur`, et `super` exécute la méthode d'origine sans la chercher (`CompiledMethod>>valueWithReceiver:arguments:`) :

```smalltalk
MethodProxy subclass: Trace [
  run: s with: args in: r [ Transcript showCr: s , ' ' , args printString. ^super run: s with: args in: r ]
]
(Trace on: Integer selector: #factorial) during: [10 factorial]
```

- `install` remplace la méthode dans sa classe par un relais d'une ligne, qui désigne le mandataire par un littéral ; la méthode d'origine n'est pas recompilée.
- `uninstall` remet l'originale, le même objet. `during:` fait les deux autour d'un bloc.
- L'historique des classes ne note ni l'un ni l'autre.
- Le relais est une méthode ordinaire : le JIT et l'optimiseur le traitent comme tel, et l'installation invalide les caches comme toute installation.
- Les méthodes scellées (`SmallInteger>>+` & co) restent refusées.

**Chargement paresseux.** `Proxy lazy: [chargement]` tient la place d'un objet pas encore chargé :
- le premier message évalue le bloc, et tous les messages vont ensuite à l'objet obtenu ;
- `identityHash` et `~~` ne chargent pas ;
- `Proxy lazyAt: #Nom in: Smalltalk loading: [...]` pose le mandataire sous un nom, puis relie le nom à l'objet chargé, une classe le plus souvent. Le code qui nomme la classe ne passe alors plus par le mandataire.

Le gestionnaire ne déballe pas : une primitive qui reçoit le mandataire en argument échoue.

Une classe dont les instances seraient elles-mêmes cherchées par un gestionnaire (les instances d'une classe mandataire) n'est pas proposée : la recherche des méthodes reste celle du runtime.

## Frontières : Wire, images, `become:`

**Wire.** Wire ne copie pas un mandataire tel quel : il demande à son gestionnaire ce qui passe la frontière, par `wireFormOf: unMandataire target: cible`.
- Par défaut, c'est la cible. Une erreur refuse la copie, et une autre valeur prend la place du mandataire.
- Les références (promesse, référence lointaine, bord, `EventualRef`) et les mocks refusent par une `WireError`.
- Un `DbStub` donne l'objet chargé.

Un gestionnaire qui accepte le déballage (`allowsUnwrapping`) laisse la primitive d'encodage refaire son travail avec la cible quand le mandataire lui est passé directement. Celui qui veut décider dans tous les cas répond `false`.

**Images.** Un mandataire s'écrit dans une image préservée avec sa cible, son gestionnaire et le drapeau de déballage, et reprend après l'import avec l'état de son gestionnaire.
- L'écrivain (`88-imageheap.st`) n'envoie aucun message aux objets qu'il parcourt. Il lit leur classe, leurs tailles, leurs champs, leur hachage et leur gel par les primitives du miroir.
- Il lit les champs d'un mandataire par `Proxy field:of:`, avec l'autorité d'administration de `handlerOf:`.
- Un `DbStub` reste refusé : il faut fermer la base d'abord.
- Le format et le contrat ne changent pas.

**`become:` et remplacement.**
- `gestionnaire replaceByTarget: unMandataire` remplace partout l'un de ses mandataires par sa cible (`becomeForward:`). Plus rien ne désigne le mandataire ensuite.
- `Proxy lazyReplacing: [chargement]` le fait de lui-même au premier message, comme un `DbStub` chargé.
- `unMandataire becomeForward: x` est un message comme un autre, donc décidé par son gestionnaire. `(Array with: unMandataire) becomeForward: …` agit sans lui demander, comme pour tout objet.

## Motifs prêts à l'emploi

Le fichier `st/kernel/81-proxypatterns.st` fournit quatre motifs, chacun avec son exemple dans `tests/sunit/proxypatterns.st`. Ils héritent de `ProxyPolicyHandler`, où il n'y a qu'une méthode à redéfinir, `deliver:arguments:proxy:target:` : l'identité, le saut en ligne et la forme Wire y sont déjà traités.

| Motif | Création | Effet |
|---|---|---|
| contrôle d'accès | `Proxy on: x allowing: #(#balance)` | les autres sélecteurs lèvent `ProxyAccessDenied` ; Wire refuse ; pas de déballage |
| trace et mesure | `Proxy target: x handler: TraceHandler new` | journal (`log`), `countOf:`, `timeOf:` par sélecteur |
| lecture seule | `Proxy readOnly: x` | le message s'exécute sur une copie du graphe : s'il l'a changée, `ModificationForbidden` et `x` reste intact |
| versions | `Proxy target: x handler: VersionHandler new` | `x` n'est jamais changé ; chaque modification fait une version (`versions`, `revertTo:`) |

La lecture seule et les versions copient le graphe de l'objet à chaque message (`ProxyGraph` : 10 000 objets et 64 niveaux au plus). Les valeurs partagées ne sont pas copiées : nombres, symboles, classes, objets gelés, mandataires, blocs. Ces deux motifs conviennent donc aux petits objets.

Les autres motifs sont ailleurs dans le noyau :

| Motif | Où |
|---|---|
| chargement paresseux | `Proxy lazy:`, `lazyReplacing:`, `lazyAt:in:loading:` |
| référence lointaine | `FarRef` |
| bord | `MembraneRef` |
| mock | `Mock` |
| méthode enveloppée | `MethodProxy` |

**Outil.** `Proxy liveReport` compte les mandataires vivants par classe de gestionnaire. Le tas est parcouru sans message aux mandataires, avec l'autorité de `handlerOf:`.

## Mandataires du noyau

| Mandataire | Forme | Protocole propre | Tout autre message |
|---|---|---|---|
| `Mock` | gestionnaire `MockHandler default`, cible : son `MockState` | `identityHash`, `class`, `basicClass`, `~~`, `mustBeBoolean` ; réponses par défaut (`=`, `hash`, `printString`…) si rien n'est préparé | noté, puis réponse préparée (strict : échec) |
| `DbStub` | gestionnaire `DbStubHandler default`, cible : session et oid | `identityHash`, `~~`, `dbIsStub`, `dbStubOid`, `dbStubDb`, `dbPutOn:` | l'objet est chargé et le reçoit |
| `EventualRef` | gestionnaire `EventualHandler default`, cible : l'objet | `class`, `isKindOf:`, `isNumber`, `isString`, impression, `mustBeBoolean` | envoi différé |
| `Promise`, `LightRef`, `FarRef` | cœurs | les méthodes de leur classe | envoi différé, file du vat, lien |
| `MembraneRef` | cœur, ou sous-classe compilée par classe de cible (une méthode de renvoi par sélecteur permis) | les méthodes de `MembraneRef` | le bord |

On reconnaît chacun sans lui envoyer de message :
- `Mock isMock: x` et `Mock stateOf: x` passent par le gestionnaire des mocks ;
- `LiveObjectMirror isProxy: x` dit si `x` est un mandataire.

`x class == Promise` (ou `FarRef`, `MembraneRef`…) reste la façon de classer une référence : la classe est une réponse du gestionnaire. Un stub, lui, est chargé par `class` : demander d'abord `dbIsStub`.

## Sémantique de chaque opération

| Opération | Sur un mandataire | Test (`ProxyTransparencyTest`) |
|---|---|---|
| tout message, y compris ceux d'`Object` (`printString`, `respondsTo:`, `isKindOf:`, `perform:`…) | confié au gestionnaire ; par défaut transmis à la cible | `testObjectMessagesAreForwarded`, `testOwnNamesAreForwarded` |
| messages de 0 à 5 arguments | un appel du gestionnaire par arité ; au-delà de 3, un tableau | `testEveryArity` |
| `class` | un message comme un autre : par défaut la classe de la cible. Les gardes de classe du JIT et de l'optimiseur voient la classe réelle (`Proxy`) | `testClassIsIntercepted` |
| `==` | identité : le mandataire est un objet distinct de sa cible | `testIdentityIsDistinct` |
| `~~` | par défaut, l'inverse de `==` sur le mandataire lui-même | `testNotIdenticalAndSelfAnswers` |
| `identityHash` | par défaut, celui du mandataire (cohérent avec `==` : une `IdentitySet` qui contient la cible ne contient pas le mandataire) | `testIdentityHashAgreesWithIdentity` |
| `=` et `hash` | transmis : `p = t` vaut `t = t` ; `t = p` aussi quand `=` de la cible est une primitive (déballage) | `testEqualityBothWays` |
| mandataire en argument d'une primitive (`4 + p`, `#(…) at: p`, `Array new: p`, `'ab' , p`, `'cd' = p`) | la primitive échoue ; si le gestionnaire l'accepte (`allowsUnwrapping`, vrai par défaut), elle est refaite avec la cible à la place du mandataire ; sinon, ou si elle échoue encore, son repli tourne | `testArithmeticWithProxyArgument`, `testPrimitiveArguments`, `testStringPrimitives` |
| collections (`includes:`, `indexOf:`, `Set`, `Dictionary`, tri) | `=`, `hash` et les comparaisons : envois transmis ou primitives déballées | `testCollections` |
| primitive à travers une membrane (`allowsUnwrapping` faux) | jamais la cible : le repli voit le mandataire, et ce qu'il en lit passe par le gestionnaire | `testMembraneRefusesUnwrapping` |
| réponse de la cible identique à elle-même (`^self`, `yourself`, cascade) | par défaut, le mandataire est rendu à la place : la cible ne s'échappe pas | `testNotIdenticalAndSelfAnswers` |
| `ifTrue:`, `and:`, `whileTrue:`… inlinés | le saut envoie `mustBeBoolean` au mandataire et se refait avec la réponse ; par défaut celle de la cible (`Boolean>>mustBeBoolean` rend le booléen) | `testIfTrue`, `testAndOr`, `testWhileTrue`, `testHotInlinedForms` |
| saut sur un mandataire d'autre chose qu'un booléen | `NonBooleanReceiver` (reprenable : `resume: true` ou `resume: false`) ; un gestionnaire peut répondre lui-même à `mustBeBoolean` | `testHandlerDecidesTheJump` |
| `to:do:` dont une borne est un mandataire | les comparaisons sont des envois : transmis | `testToDoWithProxyBound` |
| arithmétique, mandataire receveur | transmise | `testArithmeticWithProxyReceiver` |
| `isNil`, `notNil`, `ifNil:`, `ifNotNil:`, `ifNil:ifNotNil:`, `ifNotNil:ifNil:` | compiled inline with literal blocks since #659 (as in Pharo): an identity comparison with `nil`, so a proxy is never nil, even a proxy of `nil`, and the handler sees nothing; `perform: #isNil` and non-literal block arguments are still forwarded | `testNilTestsAreIdentity` |
| égalité d'un objet comparé par identité (`$a = p`, symbole, `nil`, booléen, `Object>>=`) | faux : `=` y est `==`, qui ne voit pas la cible (différence déclarée, comme l'identité) | fuzz `proxy` |

| miroirs (`ObjectMirror on: p`) | rien n'est envoyé : classe `Proxy`, noms de champs `target handler unwrap`, pas de partie indexée ; les valeurs des champs ne se lisent pas (`MirrorError`), ni ne s'écrivent | `testMirrorDoesNotTrigger`, `testMirrorClassIsTheProxyClass` |
| réflexion ordinaire envoyée au mandataire (`instVarAt:`, `basicAt:`, `instVarNamed:`) | un message comme un autre : le gestionnaire la transmet ou la refuse | `testObjectMessagesAreForwarded` |
| outils (`ToolEval print:`, inspecteur) | lus par le miroir : « a Proxy (Gestionnaire) », lignes « gestionnaire » et « cible » à la demande (autorité d'administration : absentes dans un vat) | `testToolsDoNotTrigger` |
| type pour les outils (`TyType ofValue:`, complétion) | `any` : le connaître demanderait de lui envoyer des messages | `testToolsDoNotTrigger` |
| débogueur, profileur | le gestionnaire est un cadre ordinaire : le pas à pas entre dans `proxy:target:send:`, son temps lui est attribué | — |

Le corpus n'a plus de fuite attendue.

## Voir un mandataire tel qu'il est

Le niveau méta n'est jamais intercepté. `LiveObjectMirror` lit la classe, la taille et les champs par les primitives de `basicClass`, `basicSize`, `basicAt:` et `instVarAt:`, appelées avec l'objet en argument (`primClassOf:`, `primBasicSizeOf:`, `primBasicAt:of:`, `primInstVarAt:of:`) : aucun message n'est envoyé au réfléchi, quel qu'il soit.

- `LiveObjectMirror isProxy: x` dit si `x` est un mandataire.
- `(ObjectMirror on: p) proxyHandler` et `proxyTarget` le déballent, avec l'autorité d'administration seulement (`Proxy handlerOf:`, genre 10). Sans elle, ils rendent nil.

Un miroir ordinaire ne lit pas les champs d'un mandataire : sinon n'importe quel code qui tient un `ObjectMirror` (le registre de données en tient dans les conteneurs) déballerait une membrane.

## Identité transparente : non proposée

Un mandataire dont `==` répondrait comme sa cible demanderait au runtime de comparer les cibles dans `==`. Or `==` est un chemin rapide qui ne fait qu'une comparaison de mots : on y ajouterait un test pour toute comparaison fausse du système. Les transférés de `become:` ne conviennent pas non plus : un objet transféré n'est plus jamais reçu, l'envoi part directement vers son remplaçant, ce qui supprime l'interception. Comme en JavaScript (`Proxy`), l'identité est donc celle du mandataire. Un gestionnaire qui veut une égalité transparente transmet `=` et `hash` (c'est le défaut).
