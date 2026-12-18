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

## Étape 1 : classe interceptante dans la VM (#261, 2026-12-17)

Un `Proxy` (`st/kernel/81-proxy.st`) est un objet de deux champs, `[cible][gestionnaire]`. Sa classe n'a ni superclasse ni méthode d'instance. Seul le runtime le fabrique :
- par `Proxy target: t handler: h`, avec la primitive `proxyNew` (361), qui exige un `ProxyHandler` ;
- `basicNew` est refusé : la classe est dans `runtime-made-class?`, et sa forme est fixée (`shape-fixed?`).

**L'envoi.** Tout message envoyé à un mandataire échoue à la recherche, puisqu'il n'y a rien à trouver. `send-dnu!` (`30-interp.lisp`, également atteint depuis le code du JIT des méthodes) le confie alors à `proxy-send!` (`st/33-proxy.lisp`). Celui-ci active directement la méthode du gestionnaire, comme `activate!`, avec ces arguments :

- `proxy: p target: t send: sel` pour un envoi sans argument ;
- `proxy: p target: t send: sel with: a [with: b [with: c]]` pour 1 à 3 arguments ;
- `proxy: p target: t send: sel withArguments: args` au-delà, seul cas qui alloue.

Ce choix a plusieurs effets :
- **Aucun nom réservé.** Même `targetOf:`, `proxy:target:send:` ou `doesNotUnderstand:` vont au gestionnaire, puis à la cible (`testOwnNamesAreForwarded` passe, il sort de `knownLeaks`).
- **Aucun `Message` alloué.**
- **Aucune case de pile de plus pour l'appelant.** Les arguments sont écrits dans le contexte neuf, pas sur la pile de l'appelant, qui n'a que la place de son envoi le plus profond. C'est pourquoi la cible et le sélecteur peuvent être passés en plus.
- **Le gestionnaire n'est jamais intercepté pour cet appel** : c'est le receveur du nouveau contexte.

**Les gestionnaires.** `ProxyHandler` transmet tout à la cible par `perform:`. Les gestionnaires spécialisés en héritent.
- `ProxyHandler>>targetOf: p` (362, genre 0) ne rend la cible qu'au gestionnaire du mandataire. Un autre code n'a que le mandataire, ce qui est la condition d'une membrane : la cible ne fuit pas.
- `Proxy class >> handlerOf:` (363) est de genre 10 (administration), pour les outils et les miroirs des étapes suivantes.

**Les racines.** Les sélecteurs du gestionnaire sont gardés dans un tableau racine (`proxy-sels`, transitoire dans une image). `cls-proxy` est aussi une racine, posée à la fin du chargement du noyau. Les deux racines sont ajoutées à la fin de `roots-map!`, pour ne pas renuméroter les autres.

**Le contrat.** Il passe à la version 2 (`st/contract/2.txt`). Il ne change que par des noms : les deux racines et les trois primitives. Jusqu'ici, la chaîne de migration comptait les lignes `root` dans la disposition des objets, et refusait donc ce contrat. Or le runtime pose les racines par leur nom à l'import. Elles sont donc désormais traduites par la chaîne (`translatableWords`) :
- `ImageEditor` écrit les racines dans l'ordre du contrat cible (`rootNamesToWrite`) ;
- une racine nouvelle est écrite vide ;
- une racine exigée (`required`) absente fait échouer l'éditeur.

Les tests des images ne supposent plus que le contrat courant est le 1 : l'ancien contrat simulé est « le courant moins 1 », et il n'a pas les racines des mandataires (`imagerecompile.st` vérifie qu'elles sont écrites vides). Le job `image-corpus` passe en local contre master : une image du contrat 1 est démarrée telle quelle, migrée à la volée, puis migrée par la chaîne complète.

**Le coût** (`bench/realtime/proxies.st`, instructions de la VM par tour) :

| Envoi | Direct | `doesNotUnderstand:` | `Proxy` |
|---|---|---|---|
| `size` | 309 | 5 009 | 2 909 |
| `at: 2` | 341 | 5 389 | 3 068 |

Environ 42 % de moins qu'avec `doesNotUnderstand:`. Ce qui reste se répartit ainsi :
- `perform:` dans le gestionnaire : environ 1 000 instructions de plus qu'un envoi direct. Ce coût est générique (vérification des ports, des capacités et du groupe de primitives, puis un `send!` interprété) ; il relève de l'optimiseur, pas des mandataires ;
- l'activation du gestionnaire ;
- l'échec de la recherche sur `Proxy`, qui n'a pas de cache négatif. En ajouter un aurait coûté une comparaison à chaque envoi ordinaire.

Deux mesures ont guidé le protocole :
- `targetOf:`, une primitive, coûtait environ 700 instructions à chaque envoi. La cible est donc passée en argument.
- `st-symbol` coûtait environ 270 instructions à chaque envoi. Les sélecteurs sont donc gardés dans `proxy-sels`.

**Les tests.** Le corpus utilise maintenant `Proxy` avec un gestionnaire qui compte (`PtHandler`). Il gagne trois tests :
- `testEveryArity` : de 0 à 5 arguments ;
- `testOnlyTheHandlerUnwraps` : `targetOf:` pour un autre gestionnaire, création refusée sans `ProxyHandler`, `basicNew` refusé ;
- `testOwnNamesAreForwarded`, réécrit.

Le corpus passe, avec 9 fuites encore attendues, sous les cinq variantes (compilateur Smalltalk, JIT et optimiseur à 1, `ST_GC_VERIFY`, `ST_GC_STEP`). `tests/stl/27-dnu-override.st` nommait sa classe `Proxy` : elle devient `DnuProxy`. Le plafond `#primitiveMethods` de l'inventaire passe de 319 à 322.

Les mandataires existants (`FarRef`, `DbStub`…) ne changent pas encore : leur migration est l'étape #267.

**Banc `compile` (+3,2 % par rapport à la référence).** La hausse ne vient pas des mandataires. Après le chargement du noyau, la table d'internement du Lisp (`symtab`) a 16 300 noms pour une capacité de 32 768, et elle double au-delà de 16 384. Les 100 méthodes que le banc compile y ajoutent assez de noms pour franchir ce seuil : `hash-grow!` réinsère alors les 16 601 entrées une fois, ce qui coûte 3,4 millions d'instructions sur 120 millions.

Avec le noyau de master, la table reste juste sous le seuil. Aucun fichier pris seul n'explique l'écart, et les profils comparés montrent que toute la différence se trouve dans `hash-slot`, `hash-put!` et `hash-grow!`. N'importe quel ajout au noyau l'aurait fait apparaître. La seule ligne `compile` de `bench/baseline.txt` est relevée, de 1 165 540 à 1 203 340.

## Étape 2 : formes inlinées et opérations sans envoi (#262, 2026-12-17)

Aucun changement de l'interpréteur ni du JIT n'a été nécessaire.

**Les sauts.** Un saut en ligne sur une valeur qui n'est pas un booléen envoie déjà `mustBeBoolean`, puis se refait avec la réponse (`must-be-boolean!`, `30-interp.lisp` et `31-stjit.lisp`). Pour un mandataire, ce n'est qu'un message de plus, confié au gestionnaire. Deux ajouts suffisent :
- `Boolean>>mustBeBoolean` rend le booléen lui-même. Un vrai booléen n'arrive jamais là : le saut le traite directement.
- La politique par défaut de `ProxyHandler` transmet `mustBeBoolean` sans substituer la réponse. Sinon, un mandataire de `true` rendrait le mandataire, et le saut se referait sans fin.

Un gestionnaire peut décider lui-même de la valeur du saut, et une cible qui n'est pas un booléen lève `NonBooleanReceiver`, qui reste reprenable (`testHandlerDecidesTheJump`). Les formes chaudes traduites par le JIT passent par le même chemin (`testHotInlinedForms`, aussi sous `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`).

**L'identité.** Le mandataire est un objet distinct de sa cible, comme en JavaScript. Pour que le défaut reste cohérent avec `==` :
- `identityHash` rend le hachage du mandataire. On l'obtient par `ProxyHandler>>identityHashOf:`, c'est-à-dire la primitive existante `objectIdentityHash` appelée avec un argument, sans en ajouter une. `valueWithReceiver:` ne convenait pas : il refuse un receveur qui n'hérite pas d'`Object`.
- `~~` compare le mandataire lui-même.
- Une réponse de la cible identique à elle-même (`^self`, `yourself`, cascade) rend le mandataire, ce qui empêche la cible de s'échapper par un setter.

L'identité transparente n'est pas proposée. Elle coûterait un test à chaque `==` faux du système. Le transfert paresseux de `become:` ne convient pas non plus, car il supprime l'interception. Le raisonnement est écrit dans le guide.

**`class`.** C'est un message comme un autre : par défaut, la classe de la cible. Les gardes de classe du JIT et de l'optimiseur lisent la classe réelle.

**Le guide.** `docs/proxys.md` donne le tableau de sémantique : chaque opération, son comportement, le test qui le vérifie, et les fuites restantes avec l'étape qui les traitera.

**Les tests.** Le corpus a maintenant 4 fuites attendues : les primitives (#263) et les miroirs (#264). Il gagne `testHandlerDecidesTheJump` et `testNotIdenticalAndSelfAnswers`. `PtHandler` appelle désormais `super`, la politique par défaut. Le corpus est vert sous les cinq variantes et sans JIT. Le plafond `#primitiveMethods` de l'inventaire passe de 322 à 323.

## Étape 3 : mandataires en argument des primitives (#263, 2026-12-17)

**Le déballage.** Quand une primitive échoue, `prim-failed!` (`33-proxy.lisp`) prend la place de l'activation du repli, dans `send!` comme dans `stjit-send!`. `SEND_SPECIAL` et `SEND_ARITH` retombent tous deux sur `send!`, il n'y a donc que ces deux chemins.
- Les arguments qui sont des mandataires déballables sont remplacés sur la pile par leur cible, en suivant les mandataires de mandataires.
- La primitive est alors refaite une fois.
- Si rien n'est déballé, ou si elle échoue encore, le repli tourne avec ce qui est sur la pile.

Le coût ne porte que sur le chemin d'échec, et il est nul sans la classe `Proxy` : `proxy?` lit maintenant `cls-proxy` directement, sans `find-class`.

**L'accord du gestionnaire.** Il est lu à la création du mandataire. `Proxy target:handler:` demande `allowsUnwrapping` au gestionnaire (vrai par défaut), et la réponse est gardée dans un troisième champ du mandataire (`proxy-unwrap`). La décision est donc synchrone : le runtime n'a pas besoin d'appeler du Smalltalk au milieu d'un échec, ni de reprendre l'envoi ensuite.

Une membrane ou une capacité répond non. Aucune primitive ne reçoit alors sa cible : le repli voit le mandataire, et ce qu'il en lit passe par des envois, donc par le gestionnaire (`testMembraneRefusesUnwrapping`). Une décision au cas par cas, selon le sélecteur, n'est pas offerte ; le gestionnaire peut en revanche répondre non et traiter les messages du repli.

**L'audit des primitives.** Une primitive qui range n'importe quel objet (`at:put:`, `instVarAt:put:`) range le mandataire, ce qui est correct. Une primitive qui teste l'argument échoue en général, et elle est donc déballée : arithmétique, flottants, grands entiers, `at:`, `new:`, concaténation, comparaison d'octets. Une seule répondait au lieu d'échouer : `stringEq`, qui rendait `false` pour tout argument qui n'est pas une chaîne. Elle échoue maintenant devant un mandataire, ce qui donne `'cd' = (Proxy on: 'cd')` vrai (`testEqualityBothWays`, `testStringPrimitives`).

**Les collections.** `includes:`, `indexOf:`, `Set`, `Dictionary` et le tri fonctionnent avec des mandataires, par des envois transmis ou des primitives déballées (`testCollections`).

**Les tests.** Le corpus n'a plus que 2 fuites attendues, celles des miroirs (#264). Il est vert sous les cinq variantes et sans JIT. Les programmes des nombres (`35-smallint`, `36-float`, `37-largeint`, `37-fraction`) et les suites `primitives`, `ports`, `sealedmethods`, `optimizer`, `pcollections` et `sorted` passent. Les bancs restent sous le seuil, le pire étant `deck` à +1,1 %.

## Étape 4 : réflexion, miroirs et outils (#264, 2026-12-17)

**Les miroirs.** `LiveObjectMirror` n'envoie plus rien au réfléchi. Il lit la classe, la taille indexée, les éléments et les champs par les primitives existantes `objectClass`, `objectBasicSize`, `objectBasicAt` et `objectInstVarAt`, appelées avec l'objet en argument : c'est le même procédé que pour `identityHashOf:`. Le chemin rapide de ces primitives (21 à 23) n'y gagne qu'une comparaison du nombre d'arguments.

`objectInstVarAt` refuse un mandataire : un miroir ordinaire ne lit pas sa cible. Un miroir n'écrit pas non plus dans un mandataire (`checkNotProxy`). Le déballage pour les outils passe par `proxyHandler` et `proxyTarget`, avec l'autorité d'administration.

**L'inspecteur.** `fieldsOf:` lit désormais tout par son miroir : classe, nombre de champs (`fieldCount`, lu dans la classe), champs et partie indexée. Il ne fait plus `o instSize`, `o isString` ni `o isKindOf:`, et les tests de genre portent sur la classe rendue par le miroir. Un mandataire y apparaît avec ses lignes « gestionnaire » et « cible ». `ToolEval print:` le décrit (« a Proxy (PtHandler) ») sans lui envoyer `printString`.

**Le typage des outils.** `TyType ofValue:` rend `any` pour un mandataire.

**Le débogueur et le profileur.** Rien de propre aux mandataires : le gestionnaire est un cadre ordinaire, le pas à pas y entre, et le profileur lui attribue son temps (`proxy-activate!` compte l'appel). Replier ses cadres dans le débogueur est laissé aux outils de #270.

**Les tests.** Le corpus n'a plus aucune fuite attendue (`knownLeaks` vide). Il gagne `testToolsDoNotTrigger` : affichage, inspecteur et type, sans aucun message reçu par le gestionnaire. Les programmes qui utilisent les miroirs passent : registre de données, base objet, migrations des classes, inspecteur, outils (`69-tools`, `88-inspectormirror`, `81-mirror-proxies`…). Le plafond `#primitiveMethods` de l'inventaire passe de 323 à 327, pour les quatre méthodes de lecture du miroir.
Les bancs restent sous le seuil (pire : `editor` et `windowmove` à +1,4 %).

## Étape 7 : les mandataires du noyau passent à `Proxy` (#267, 2026-12-17)

### Mocks

Un mock est maintenant un `Proxy` dont la cible est son `MockState` et dont le gestionnaire est `MockHandler default`. Ce gestionnaire est unique et sans état, déclaré partagé entre les domaines.

- `Mock` ne garde que son protocole de classe : création, enregistrement, description des arguments.
- `Mock isMock:` et `Mock stateOf:` passent par `MockHandler default targetOf:`. Seul ce gestionnaire déballe un mock, sans primitive nouvelle ni autorité d'administration. Tester si c'est un mock ne lui envoie aucun message.
- Les messages qui ne sont jamais notés (`identityHash`, `class`, `basicClass`, `~~`, `mustBeBoolean`) étaient des méthodes réservées. Ils sont maintenant des cas de la politique du gestionnaire.
- `allowsUnwrapping` est faux : l'état d'un mock ne passe jamais par une primitive.

Les suites `mock`, `mustbeboolean` et le programme `99-xunit-mock` passent sans changement. Dans `81-mirror-proxies`, la classe vue par le miroir d'un mock est `Proxy`.

### Stubs de la base objet

Un `DbStub` est maintenant un `Proxy` dont la cible est un `DbStub` ordinaire (session et oid), et dont le gestionnaire est `DbStubHandler default`.

Le gestionnaire répond sans charger l'objet à `identityHash`, `~~`, `dbIsStub`, `dbStubOid`, `dbStubDb` et `dbPutOn:` ; tout autre message charge l'objet et lui est transmis. Ces messages sont donc le protocole du stub, décidé par son gestionnaire, et non plus des méthodes d'une classe sans superclasse. Le code de la base et ses tests n'ont pas changé : `fault:` remplace le mandataire par l'objet chargé (`primBecomeForward:`), comme il remplaçait l'ancien stub.

Ce que le stub gagne :
- les formes inlinées, l'identité et les miroirs ne le chargent plus par accident ;
- l'inspecteur le montre sans le charger (étape 4) ;
- `allowsUnwrapping` est faux : une primitive qui le reçoit en argument échoue, et son repli le charge par un envoi.

Tous les programmes de la base (`-db`, `odb`, migrations, plans, composites persistants, bords) et la suite `pcollections` passent sans changement.

### Envois différés

Une `EventualRef` (`obj eventual`) est maintenant un `Proxy` de l'objet, de gestionnaire `EventualHandler default`. Tout message devient un envoi différé (`Vat current send:arguments:to:`).

Les anciennes méthodes réservées sont devenues des cas de la politique du gestionnaire, avec les mêmes réponses : `class`, `basicClass`, `isKindOf:`, `isNumber`, `isString`, `printOn:`, `printString`, `mustBeBoolean`. S'y ajoutent les cas communs `identityHash` et `~~`.

Tous les programmes des vats (`88-vat*`, `89-vat*`, `38-typesfar`) et la suite `mustbeboolean` passent sans changement.

### Promesses et références des vats : des cœurs

`Promise`, `LightRef` et `FarRef` ont chacune plus de trente messages propres : leur écrire une politique selon le sélecteur aurait recopié leur protocole dans un gestionnaire. On ajoute plutôt un mécanisme générique (`81-proxy.st`).

- Le mandataire a pour cible un **cœur**, instance d'une sous-classe de `ProxyCore`.
- Son gestionnaire unique, `CoreHandler default`, remet chaque message au cœur (`proxyReceive:arguments:`).
- Un message est propre s'il est une méthode des sous-classes de `ProxyCore`. Le cœur l'exécute, et sa réponse `self` devient le mandataire.
- `identityHash` et `~~` sont communs ; `class` et `basicClass` rendent la classe du cœur.
- Tout autre message va à `forward:arguments:` du cœur : envoi différé à la résolution pour une promesse, dépôt dans la file du vat pour une `LightRef`, livraison par le lien pour une `FarRef`.
- Le cœur garde son mandataire dans son dernier champ. Le runtime, qui lit le propriétaire d'une `LightRef` au champ 1 (`24-vatsym.lisp`), n'a pas changé : le parcours de mesure s'arrête au cœur, qui a toujours la classe `LightRef`.
- Les méthodes du cœur nomment `proxy` là où l'identité compte : `=`, `hash`, `yourself`, `eventual`, `release`, `whenBroken:`, les rappels de `whenResolved:`, l'état d'une promesse.

Les classes `Promise`, `LightRef` et `FarRef` restent les classes que l'on teste (`x class == Promise`). Elles sont maintenant celles des cœurs, qui ne sortent jamais : seul le gestionnaire les atteint.

L'inspecteur montre une référence à cœur comme avant : son bord et ses champs propres (`inspectorFields`), lus sur le cœur sans envoi au mandataire.

Tous les programmes `88-`, `89-` et `odb`, ainsi que les applications en vat, les applications partagées, les composites et les bords typés, passent sans changement.

### Membranes, et des cœurs sans superclasse

`MembraneRef` devient un cœur à son tour. Ses sous-classes compilées (une méthode de renvoi par sélecteur permis) sont des cœurs, et le `perform:` redéfini à la main est retiré : `perform:` envoyé à un mandataire est déballé par le gestionnaire, c'est le message lui-même. Une méthode de renvoi ne prend jamais le nom d'une méthode de `ProxyCore`.

**Le coût.** La première version cherchait les méthodes propres classe par classe à chaque message, et le banc `edge` passait de 23 437 à 41 830 instructions par unité (+78 %). Deux changements l'ont réduit :
- **`ProxyCore` devient une classe racine, sans superclasse, dont le mandataire est le premier champ.** Un message propre est exécuté directement par `perform:` (primitive). Un message que le cœur ne définit pas arrive à son `doesNotUnderstand:` et va à `forward:arguments:`. Cela donne 27 638 instructions par unité.
- **`CoreHandler` appelle `perform:` du cœur sans méthode intermédiaire, jusqu'à deux arguments.** Cela donne 26 706.

Le cœur, lui, ne sort jamais : la règle « pas de classe sans superclasse » vaut pour les mandataires, pas pour leurs cœurs internes. Le propriétaire d'une `LightRef`, lu par la mesure de la mémoire des vats (`24-vatsym.lisp`), passe du champ 1 au champ 2.

Le reste, environ +14 % sur `edge`, est le passage par l'échec de la recherche, le runtime et le gestionnaire. La référence de `edge` est relevée à 26 706, et l'étape #268 (performance) doit le reprendre, par exemple avec un chemin du runtime qui va droit au cœur. `dbcodec` et `dbtree` sont inchangés (+0,7 %, +0,4 %).

### Cliquet des variables de classe

Un objet sans aucun champ est désormais rangé comme constant par l'inventaire (`BindingInventory>>isStateless:`). C'est le cas des gestionnaires uniques `MockHandler` et `DbStubHandler`, et de deux sentinelles qui existaient déjà (`Dictionary Empty`, `DbOidTable Absent`). Le plafond `#stateClassVariables` passe de 22 à 20.

## Étape 6 : sécurité et fuzz (#266, 2026-12-17)

**Les attaques de structure.** `tests/stl/56-structure-holes.st` gagne une section P. Le gestionnaire `AtkGuard` garde un objet qui porte un secret : il ne laisse passer que `size` et refuse le déballage. Chaque attaque tourne dans un conteneur neuf, et aucune ne rend le secret :
- `perform:`, `instVarAt:` et `becomeForward:` sont envoyés au mandataire, donc refusés par le gestionnaire ;
- le miroir refuse de lire les champs d'un mandataire ;
- une primitive qui reçoit le mandataire en argument n'est pas refaite avec la cible (`(Array new: 4) at: p`), et son repli passe par des envois refusés ;
- `become:` échange les deux objets sans exposer la cible ;
- `targetOf:` d'un autre gestionnaire de la même classe rend nil ;
- `Wire encode:` passe par des envois refusés.

Le tas reste cohérent après chaque attaque. `Proxy handlerOf:` donne le gestionnaire, mais seulement avec l'autorité d'administration (genre 10), par construction.

**Le fuzz différentiel.** La nouvelle cible `proxy` (`tests/fuzz.rs`) décode chaque entrée en une suite d'au plus 40 envois. Le receveur, le sélecteur (une cinquantaine : collections, nombres, chaînes, mutations) et les arguments sont pris dans une réserve qui grandit des résultats. La suite est jouée sur les valeurs, puis sur des mandataires neutres de ces valeurs (receveur et arguments), et chaque pas doit donner la même écriture du résultat ou la même classe d'erreur.

La première campagne a trouvé une divergence : `$a = (Proxy on: $a)` est faux. L'égalité d'un caractère, d'un symbole, de `nil` ou d'un booléen est l'identité, qui ne voit pas la cible. C'est la différence déclarée (l'identité n'est pas transparente), maintenant écrite dans le guide. Le pilote note ces pas sans leur résultat. `hash` n'est pas tiré, car il dépend de l'identité des objets nouveaux.

Avec cela, une campagne de 2 minutes (548 exécutions) n'a aucun constat. `proxy_smoke` tourne dans la CI avec les autres courtes campagnes.

**Reste à faire.** Les tentatives d'évasion d'une membrane par le fuzz, et le test différentiel sur les suites existantes (objets enveloppés).

## Étape 8 : performance (#268, 2026-12-17)

**Le chemin des cœurs dans le runtime.** Quand le gestionnaire d'un mandataire est un `CoreHandler` et que le sélecteur n'est pas l'un de ceux qu'il traite lui-même (`identityHash`, `~~`, la famille de `perform:`), `proxy-send!` met le cœur à la place du mandataire sur la pile et refait l'envoi (`send!`). Le message va donc droit à la méthode du cœur, ou à son `doesNotUnderstand:` qui le passe à `forward:arguments:`.
- Il n'y a ni cadre du gestionnaire, ni `perform:`, ni comparaison de la réponse.
- La classe `CoreHandler` et les sélecteurs spéciaux sont rangés dans `proxy-sels`, une racine passagère qui existait déjà. Pas de racine nouvelle, donc pas de changement du contrat image.

**La règle qui le permet.** Sans gestionnaire, la réponse `self` n'est plus remplacée par le mandataire. Les méthodes des cœurs ne rendent donc jamais `self` : la vingtaine de méthodes qui le faisaient implicitement (impression, setters, `release`, `whenBroken:`…) rendent `proxy`. Les constructeurs posent les champs puis créent le mandataire (`proxyFor:`). `testCoresNeverAnswerSelf` vérifie la règle, et il a été vu en échec sur une méthode remise exprès.

**Le coût.** Le banc `edge` (membranes) est passé par ces étapes :

| Version | Instructions par unité |
|---|---|
| mandataires écrits à la main | 23 437 |
| premier passage aux cœurs | 41 830 |
| cœur sans superclasse | 27 638 |
| gestionnaire sans intermédiaire | 26 706 |
| chemin du runtime | 25 147 |

Le reste, environ +7 %, est l'échec de la recherche sur la classe `Proxy`. Il n'est payé que sur le chemin lent : un objet ordinaire ne fait aucun test de plus. La référence de `edge` est relevée à 25 147.

**Ce qui n'est pas fait.** Les caches en ligne du JIT et les profils de l'optimiseur adaptatif ne reconnaissent pas encore les mandataires : un envoi à un mandataire y passe par le chemin lent ci-dessus.

## Étape 5 : blocs, méthodes, chargement paresseux (#265, 2026-12-17)

**Les blocs.** Il n'y avait rien à faire : un mandataire de bloc reçoit `value…` et `numArgs` par la règle commune. `testBlockProxies` le vérifie pour `collect:`, le tri, `on:do:`, `ensure:`, `and:` et les gestionnaires d'exceptions. Les formes inlinées n'ont pas changé.

**Les méthodes.** Une méthode s'enveloppe par un `MethodProxy` (`81-proxy.st`). Il installe dans la classe un relais d'une ligne, généré d'après le sélecteur (`at: a1 put: a2 [ ^#(nil) first run: #at:put: with: {a1. a2} in: self ]`), dont le littéral est rempli par le mandataire après la compilation (`primCompile:`, donc sans l'historique des classes). `uninstall` remet la méthode d'origine par `primInstall:selector:`.

Ranger un objet quelconque dans la table des méthodes aurait demandé de changer la recherche, le JIT, l'optimiseur et le vérificateur : le relais est une méthode ordinaire pour tous. La méthode d'origine s'exécute sans être cherchée grâce à `CompiledMethod>>valueWithReceiver:arguments:`. C'est la primitive 141 (`compiledMethodValueWithReceiver`) étendue à deux arguments, sans primitive nouvelle ni changement du contrat :
- `activate-from-array!` (`47-reflect.lisp`) copie les éléments du tableau dans le nouveau contexte ;
- le tableau doit avoir autant d'éléments que la méthode a d'arguments, et le receveur hériter de la classe de la méthode (`runnable-doit?`) ;
- sinon le repli lève une `Error`.

`testMethodProxyTraces` couvre `fact:` récursive (5 appels tracés, 120), un sélecteur à deux mots-clés, un binaire et un unaire, et le retour de la même méthode. `testValueWithReceiverArguments` couvre les refus.

**Le chargement paresseux.** `LazyHandler` (`Proxy lazy:`, `Proxy lazyAt:in:loading:`) évalue son bloc au premier message, puis relie le nom à l'objet chargé. C'est l'espace de noms passé par l'appelant, et non `Smalltalk` nommé dans le noyau : le cliquet `#serviceMethods` reste inchangé. `testLazyClassLoadsOnFirstSend` vérifie qu'une classe est chargée une seule fois, au premier `new`, que `identityHash` ne charge pas, et que la globale est reliée.

**Pas fait.** Les classes dont les instances seraient cherchées par un gestionnaire (« classe mandataire » au sens de Ghost) demanderaient que la recherche des méthodes du runtime connaisse les mandataires. C'est laissé de côté.

## Étape 9 : images, Wire, `become:` (#269, 2026-12-17)

**Le premier défaut : l'écrivain d'image envoyait des messages.** Le nouveau programme `tests/stl/88-imageproxies.st` a échoué dès l'écriture. `ImageWriter` (`88-imageheap.st`) envoyait `class`, `dbIsStub`, `instSize`, `instVarAt:`, `basicSize`, `basicAt:`, `identityHash`, `isReadOnlyObject` et `isClass` à chaque objet parcouru :
- un mandataire répondait par son gestionnaire, donc pour sa cible ;
- un cœur sans superclasse (`Promise`) passait `instSize` à `doesNotUnderstand:`.

Tout passe maintenant par les primitives du miroir (`LiveObjectMirror`, qui reçoit l'objet en argument) :
- `primInstSizeOf:` et `primIsReadOnly:` sont nouvelles, sur les primitives 146 et 302 étendues comme 21-23 et 97 ;
- les champs d'un mandataire se lisent par `Proxy field:of:`, la primitive 363 avec deux arguments, même autorité que `handlerOf:` ;
- `isClass` se lit par la classe de la classe (une métaclasse) ;
- le hachage passe par `identityHashOf:` ;
- le `DbStub` se reconnaît par son gestionnaire.

Un instantané du système coûte 5,7 % de plus en temps virtuel (405 contre 383 millions), parce que `class`, `basicSize` et `basicAt:` étaient des envois spéciaux. Le format et le contrat ne changent pas.

**Le second défaut : les caches de l'ancien monde.** Une fois l'image importée, les mandataires n'interceptaient plus rien (`doesNotUnderstand: Proxy>>size`). `proxy-sels`, la racine passagère des sélecteurs d'interception et de `CoreHandler`, gardait les symboles du monde qui importait. Elle est maintenant remise par `image-install-prim!`, comme `opt-map-class`.

**Ce que vérifie le programme.** Il pose quatre genres de mandataires : un compteur, un chargement paresseux qui se remplace, une promesse et un mock. L'image est écrite, réécrite (`ImageRewriter`), vérifiée (0 problème) et importée. Dans le monde importé :
- l'interception marche, et le compteur du gestionnaire a gardé son état ;
- `handlerOf:` rend le même gestionnaire ;
- Wire copie la cible du mandataire neutre et refuse la promesse et le mock ;
- `replaceByTarget:` ne laisse aucune référence au mandataire ;
- le chargement paresseux se remplace ;
- `heap-verify` rend 0 après deux collectes.

**Wire et `become:`.** Les deux mécanismes sont décrits dans le guide :
- Wire demande au gestionnaire ce qui se copie (`wireFormOf:target:`, envoyé comme `#proxyWireForm`), et les gestionnaires du noyau y répondent ;
- `replaceByTarget:` et `Proxy lazyReplacing:` remplacent le mandataire par `becomeForward:`.

**Pas fait.** Les mandataires faibles (cible collectable).

## Étape 10 : motifs, outil, guide (#270, 2026-12-17)

**Les motifs.** `81-proxypatterns.st` ajoute une base, `ProxyPolicyHandler`, dont les cinq formes d'interception arrivent à une seule méthode, et quatre gestionnaires : accès (`AccessHandler`), trace et mesure (`TraceHandler`), lecture seule (`ReadOnlyHandler`) et versions (`VersionHandler`).

**Pourquoi une copie du graphe.** Le noyau n'expose pas le gel, et une liste de sélecteurs « qui écrivent » ne voit pas une méthode de la cible qui modifie l'objet par `self`. Le message s'exécute donc sur une copie bornée du graphe (`ProxyGraph`), comparée ensuite à l'original :
- pour la lecture seule, un changement lève `ModificationForbidden` ;
- pour les versions, il devient la version suivante ;
- la réponse est ramenée au graphe d'origine (`originalOf:`), pour que la lecture rende les vrais objets.

Ce que la copie ne voit pas : un effet hors du graphe, comme une globale ou le Transcript.

**Wire.** Il testait `v class == MembraneRef` avant tout, ce qui envoyait `class` au mandataire : un gestionnaire d'accès le refusait. Wire teste maintenant `LiveObjectMirror isProxy:` avant tout message, et le cœur `MembraneRef` répond lui-même au refus (même message qu'avant, `89-edge-crossing` est inchangé).

**L'outil.** `Proxy liveReport` compte les mandataires vivants par gestionnaire. Les tests sont dans `tests/sunit/proxypatterns.st`, un par motif, plus la copie du graphe et le compte.

**Pas fait.**
- Une application du bureau pour la liste des mandataires.
- Le repli des cadres des gestionnaires dans le débogueur.
- Le contrôle d'accès par les facettes typées de #240, encore ouvert.
