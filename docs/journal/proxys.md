# Mandataires transparents (épique #259)

Le but de l'épique : des mandataires qui interceptent **tous** les messages, sans nom réservé, sans fuite par les formes inlinées, les primitives ou les outils, et sans coût pour les objets ordinaires. On y arrive par une classe interceptante dans la VM, comme `cannotInterpret:` en Squeak.

## Étape 0 : inventaire, fuites et état de l'art (#260, 2026-12-17)

### Inventaire

Les mandataires du noyau sont tous construits de la même façon : une classe dont la superclasse est retirée après le chargement (`Eval [ C instVarAt: 1 put: nil ]`), avec un `doesNotUnderstand:` qui transmet le message. Les noms réservés d'une classe sont ses méthodes propres : ils ne sont jamais transmis.

| Mandataire | Fichier | Noms réservés (non transmis) |
|---|---|---|
| `FarRef` | `89-vatlink.st` | 36 : accès à la connexion (`farConnection`, `farId`, `farRoute`…), `class`, `basicClass`, `identityHash`, `mustBeBoolean`, `~~`, `=`, `hash`, `isNil`, `notNil`, `yourself`, `eventual`, tests `isX`, `isKindOf:`, `isMemberOf:`, `respondsTo:`, `release`, `whenBroken:`, impression (`printOn:`, `printString`, `displayString`, `printNl`, `displayNl`), `inspectorFields` |
| `LightRef` | `88-vat.st` | 33 : comme `FarRef`, avec `lightTarget`, `lightOwner` et `edgeKind` |
| `Promise` | `88-vat.st` | 37 : comme `FarRef`, avec les états de la promesse, `then:`, `catch:`, `whenResolved:`, `wait`, `waitMs:`, `value`, `reason` |
| `EventualRef` | `88-vat.st` | 9 : `class`, `basicClass`, `identityHash`, `mustBeBoolean`, `isKindOf:`, `isNumber`, `isString`, impression |
| `MembraneRef` | `89-vatmembrane.st` | Une sous-classe compilée par classe de cible, qui porte des méthodes de renvoi pour les sélecteurs de la vue. Ce sont ses accès (`membraneOf`…) et le protocole de la vue. |
| `DbStub` | `89-dbbase.st` | 6 : `dbStubDb`, `dbStubOid`, `dbIsStub`, `identityHash`, `dbPutOn:`, `doesNotUnderstand:`. Règle d'AGENTS.md : n'envoyer à un stub que ce qui ne le charge pas. |
| `Mock` | `99-xunitmock.st` | 10 : son état, `class`, `basicClass`, `identityHash`, `mustBeBoolean`, `~~`, `mockDefault:`, `mockCheckUnderstood:` |

Chacun refait donc à la main une partie du protocole d'`Object`, et chacun le fait différemment : `FarRef` garde `=` et `hash` pour lui, alors que `DbStub` les transmet. Tous redéfinissent `mustBeBoolean` pour donner une erreur qui dit quoi faire.

### Corpus de transparence

Le corpus est dans `tests/sunit/proxytransparency.st`.

- **Le mandataire de test** : `PtProxy`, neutre, sans superclasse. Son `doesNotUnderstand:` transmet le message à la cible et compte les transmissions dans un gestionnaire `PtHandler`.
- **Les tests** : un par fuite. Ceux qui échouent aujourd'hui sont rangés dans `knownLeaks`, que `expectedFailures` rend. Chaque étape de l'épique en retire.
  - Un test attendu en échec qui passe fait échouer la suite : une fuite ne peut pas être corrigée sans que la liste change.
  - Une erreur pendant un test compte comme un échec (`runCase`) : une fuite qui lève une erreur est une fuite, pas un plantage du test.

État au départ, identique sous `STL_COMPILER=smalltalk`, `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, `VM_JIT=0` et `ST_GC_VERIFY=1` :

| Test | Résultat aujourd'hui | Fuite |
|---|---|---|
| `testObjectMessagesAreForwarded` | passe | — (sans superclasse, les messages d'`Object` arrivent bien à `doesNotUnderstand:`) |
| `testOwnNamesAreForwarded` | **échoue** | noms réservés : `p ptTarget` rend le champ du mandataire, pas la réponse de la cible |
| `testEqualityBothWays` | passe | `p = t` est vrai, `t = p` est faux (asymétrie attendue : écrite dans le test) |
| `testIdentityIsDistinct` | passe | `==` juge sans envoi (`SEND_ARITH`) : le mandataire est distinct |
| `testIdentityHashAgreesWithIdentity` | **échoue** | `identityHash` est transmis : `p identityHash = t identityHash` alors que `p ~~ t`, et une table par identité qui contient la cible trouve le mandataire |
| `testIfTrue`, `testAndOr`, `testWhileTrue` | **échouent** | saut en ligne sur un mandataire de `true` : `mustBeBoolean` est transmis, `true mustBeBoolean` lève « non-boolean receiver: True » |
| `testHotInlinedForms` | **échoue** | même fuite dans le code traduit par le JIT des méthodes |
| `testToDoWithProxyBound` | passe | `i <= borne` est un envoi (le repli de `SEND_ARITH`) |
| `testClassIsIntercepted` | passe | `class` est un envoi, transmis ; garde de non-régression pour #262 |
| `testArithmeticWithProxyReceiver` | passe | |
| `testArithmeticWithProxyArgument` | **échoue** | `4 + p` : la primitive échoue, le repli coerce le mandataire et rend « integer too large » |
| `testPrimitiveArguments` | **échoue** | `#(10 20 30) at: p` dit « Index value 2 out of range: only 3 elements » : le repli voit le mandataire comme un index invalide et l'imprime comme sa cible |
| `testMirrorDoesNotTrigger` | **échoue** | `ObjectMirror` envoie des messages au réfléchi : un miroir déclenche le mandataire |
| `testMirrorClassIsTheProxyClass` | **échoue** | `ObjectMirror objectClass` rend `Array`, la classe de la cible, pas `PtProxy` |
| `testWireCopiesTheTarget` | passe | Wire copie la cible, par les envois transmis ; garde pour #269 |

Vérifié à part, sans test dans le corpus, faute d'une différence observable :
- `p doesNotUnderstand: m` envoyé explicitement va au `doesNotUnderstand:` du mandataire, qui transmet `m` : le résultat est le même que si la cible le recevait directement.
- Le cache des verdicts de `SEND_SPECIAL` (`sp-cache`) n'est pas une fuite : la recherche ne trouve rien dans la classe sans superclasse, et l'envoi passe par `doesNotUnderstand:`.
- Les gardes de classe du JIT et de l'optimiseur (`TEST_CLASS`) testent la classe réelle, `PtProxy` ; c'est la bonne sémantique pour #262.

Pas encore couvert, et à ajouter aux étapes concernées :
- les outils (inspecteur, débogueur, complétion, carte des types) : #264 ;
- `become:` d'un mandataire, et les images : #269.

### Coût

Banc `bench/realtime/proxies.st` (CLI, binaire de release, après chauffe). Coût par tour d'une boucle qui envoie `size` ou `at: 2` à `#(1 2 3)`, directement ou à travers un mandataire neutre :

| Envoi | Instructions de la VM | Temps réel |
|---|---|---|
| `size` direct | 309 | 75 ns |
| `size` par le mandataire | 4 943 | 3 915 ns |
| `at:` direct | 341 | 90 ns |
| `at:` par le mandataire | 5 345 | 4 275 ns |

Un message transmis coûte donc environ 16 fois plus d'instructions et 50 fois plus de temps qu'un envoi direct. La part qui dépend du mécanisme :
- l'échec de la recherche dans la classe et ses superclasses ;
- l'allocation d'un `Message` et de son tableau d'arguments ;
- l'envoi de `doesNotUnderstand:` ;
- `perform:withArguments:`.

Une classe interceptante (#261) supprime les deux premiers points : rien n'est cherché, et le gestionnaire reçoit le sélecteur et les arguments sans `Message`.

### État de l'art

- **Squeak, `cannotInterpret:`** : quand la classe d'un objet n'a pas de dictionnaire de méthodes (`nil`), la VM envoie `cannotInterpret: aMessage` à la superclasse. Le receveur n'a alors aucune méthode, même pas celles d'`Object`.
- **Ghost** : Martinez Peck, Bouraqadi, Ducasse, Fabresse et Denker. Le travail a d'abord été présenté sous le titre « Efficient Proxies in Smalltalk » (IWST 2011), puis publié sous le titre « Ghost: A uniform and general-purpose proxy implementation » (*Science of Computer Programming*, 2015). Leur design s'appuie sur `cannotInterpret:` :
  - l'interception (le mandataire) est séparée du traitement (le gestionnaire) ;
  - on choisit les messages que le mandataire comprend lui-même ;
  - le mandataire prend peu de mémoire ;
  - on peut faire des mandataires de classes et de méthodes.
- **Handles** : Arnaud, Ducasse, Denker et Teruel, « Handles: Behavior-Propagating First Class References for Dynamically-Typed Languages » (*Science of Computer Programming* 98, 2015). Ce sont des références dont le comportement modifié se propage au sous-graphe atteint par elles : lecture seule, révocation. Elles sont faites dans la VM. Un travail précédent, « Read-Only Execution for Dynamic Languages » (TOOLS 2010), en est l'origine.
- **ECMAScript, `Proxy` et `Reflect`** : Van Cutsem et Miller, « Trustworthy Proxies: Virtualizing Objects with Invariants » (ECOOP 2013, LNCS 7920).
  - Le mandataire est le couple cible / gestionnaire, avec un piège par opération.
  - Le langage vérifie des **invariants** contre la cible : une propriété non configurable ne peut pas être présentée autrement.
  - L'identité est celle du mandataire.
  - `Reflect` donne l'opération par défaut à chaque piège.
- **Java, `java.lang.reflect.Proxy`** : un mandataire n'existe que pour des interfaces, et un `InvocationHandler` reçoit la méthode et ses arguments. Il n'intercepte ni les champs, ni `==`, ni les méthodes finales d'`Object`.
- **Membranes de E** (Miller), et leur reprise en JavaScript :
  - tout ce qui traverse la membrane est enveloppé, dans les deux sens ;
  - révoquer la membrane coupe tout le graphe.

  C'est ce que fait déjà notre `Edge` / `MembraneRef` (`89-vatmembrane.st`), au prix de sous-classes compilées.
- **Marea** (Martinez Peck, Pharo) : mémoire virtuelle à la charge de l'application. Les sous-graphes déchargés sont remplacés par des mandataires Ghost, et rechargés au premier message. C'est le cas de notre `DbStub`.

Ce qu'on en retient pour les étapes suivantes :
- le gestionnaire est à part, et n'est jamais intercepté lui-même ;
- la sémantique de chaque opération est écrite (comme les pièges et les invariants de JavaScript), avec un test pour chacune ;
- l'identité est celle du mandataire par défaut, et la transparence d'identité est une option (#262) ;
- les miroirs voient le mandataire tel qu'il est ;
- le chemin des objets ordinaires ne coûte rien de plus.

Sources :
- [Ghost (arXiv 1310.7774)](https://arxiv.org/pdf/1310.7774.pdf), [Efficient Proxies in Smalltalk (HAL)](https://hal.archives-ouvertes.fr/inria-00614720) ;
- [Handles (Springer)](https://rd.springer.com/chapter/10.1007/978-3-662-46734-3_2) ;
- [Trustworthy Proxies (Google Research)](https://research.google/pubs/trustworthy-proxies-virtualizing-objects-with-invariants/).
