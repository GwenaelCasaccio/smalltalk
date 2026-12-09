# Primitives first class, primitives distantes, FFI distant

Plan du 2026-12-09 (branche `prims-distantes`). Une primitive devient un objet qu'on tient et qu'on
applique ; chaque processus peut avoir un **port** à qui le runtime confie ses primitives
d'autorité (crochet de `run-prim-dispatch!`, ports écrits en Smalltalk) ; un port peut faire
exécuter une primitive par une autre VM ou un autre processus (RPC sur Wire) ; le FFI distant est
un assistant en C qui tient les objets d'une bibliothèque native (GTK 4 par GObject Introspection)
et que la VM manipule par des handles.

Choix : interposition par le runtime (pas d'enveloppes famille par famille : rien ne peut échapper
au port) ; codec Wire (sous-ensemble de base pour l'assistant) ; assistant en C, construit hors de
cargo ; FFI par objets seulement (appels de fonctions C déclarées plus tard) ; local seulement
(tubes, sockets Unix) ; aucune primitive d'accélération nouvelle.

Étapes : 0 inventaire et mesures ; 1 primitives first class ; 2 ports par processus ; 3 RPC sur
Wire ; 4 primitives distantes ; 5 usages (conteneurs scellés, autre `st`) ; 6 protocole du FFI et
assistant simulé ; 7 assistant en C ; 8 GTK 4 ; 9 guide.

## Étape 0 : inventaire et mesures

### Inventaire des primitives d'autorité

65 primitives ont un genre > 0 dans `st/21-primtable.lisp`. Pour chacune : ce qu'elle touche (ce
processus de la VM, ou le monde extérieur), si ses arguments et son résultat se copient par Wire,
si elle tient des descripteurs, et donc si elle peut s'exécuter ailleurs.

| Genre | Primitives | Ce qu'elles touchent | Arguments, résultat | Ailleurs ? |
|---|---|---|---|---|
| 1 sortie | `objectPutChar`, `objectPrintInt`, `objectPutString` | sortie du processus Unix | entier, chaîne ; rien rendu (receveur ignoré) | **oui**, sans réponse : à grouper |
| 2 globales | `systemDictionaryAt`, `AtPut`, `IncludesKey`, `GlobalNames`, `AllClasses`, `ClassGeneration` | globales de cette VM | objets quelconques, classes | non (le tas local) |
| 3 compilation, structure | `behavior…Mirror` (7), `systemDictionaryRemoveKeyMirror`, `LoadSourceMirror`, `stCompilerLispCompileIn`, `compiledMethodRunWithReceiver`, `structureMirrorAllows` | classes et méthodes de cette VM | classes, méthodes, miroirs | non |
| 4 processus | `processInject`, `contextRestart`, `processAllProcesses` | processus de cette VM | processus, contextes, blocs | non |
| 5 tas | `arrayBecome`, `arrayBecomeForward`, `heapWalkerWalkLimit`, `dbCodecFillBytesAt` | tout le tas | objets quelconques | non |
| 6 appels système | `fsSys`, `fsSysDir`, `fsSysDirEnv` | fichiers, programmes, réseau | entiers, chaînes, octets (et la capacité, retirée par le runtime) | **oui** ; descripteurs (fichiers, jobs, sockets) du serveur |
| 7 terminal | `terminalReadEvent`, `Flush`, `SizeCode`, `terminalWakeInput` | terminal réel | entiers, chaînes | **oui** |
| 7 terminal | `terminalWaitInput` | terminal, sémaphore local | un `Semaphore` | **oui, traduite** : le serveur signale une notification, le client signale son sémaphore |
| 7 interruptions, ordonnanceur | `systemDictionaryInterruptEnable`, `InterruptKey`, `Raise`, `userInterruptInterrupted`, `systemExitQuit`, `processSchedulerTimeSlice`, `Idle` | vecteurs et ordonnanceur de cette VM | entiers | non (`systemExitQuit` : quitter ce processus, jamais l'autre) |
| 8 Lisp, profileur | `lispEnvironmentQueryWith`, `CompileNameLine`, `profiler…` (4) | runtime de cette VM | chaînes, entiers | non |
| 8 sessions Lisp | `lispLocalDebuggeeOpenNameHeap`, `CommandText`, `Close` | VM imbriquée | entiers, chaînes ; numéro de session | possible (descripteur du serveur), pas prévu |
| 9 conteneurs | `vmWorldSpawn`, `Seal`, `CompileRequest`, `Die`, `BootSourcesSize`, `LinkWith`, `VmOpArgs` | VM enfants de cette VM | chaînes, entiers ; numéros de conteneurs | possible pour `Spawn`, `VmOpArgs` (conteneur créé chez le serveur), pas prévu |
| 10 administration | `structureMirror…` (5), `vatRetained` | miroirs, vats | miroirs | **jamais par un port** (servent l'hôte seul) |

Conclusions :

- Les primitives qui ont un sens ailleurs sont celles qui touchent le **monde extérieur** : sortie,
  appels système, terminal (genres 1, 6, 7 pour la part terminal). Toutes les autres agissent sur
  le tas, les classes, les processus ou l'ordonnanceur de cette VM : un port peut les refuser,
  les enregistrer ou les remplacer, mais pas les envoyer ailleurs. Un port distant (étape 4)
  sert donc les genres 1, 6 et 7-terminal, et refuse le reste (la primitive échoue, son repli
  s'exécute).
- Toutes les primitives qu'on peut envoyer ailleurs ont un receveur sans état : une classe (`Fs`,
  `Terminal`) ou un objet ignoré (sortie). Un appel distant se nomme par le nom de la primitive et
  la classe du receveur.
- Leurs arguments et résultats sont des entiers, des chaînes et des octets : le Wire de base suffit.
  Seule exception, `terminalWaitInput` prend un sémaphore : à traduire en notification.
- Les descripteurs (fichier, job, socket) rendus par `fsSys` sont des numéros **du serveur** : un
  port distant garde ses descripteurs, et une opération sur l'un d'eux doit retourner au même
  serveur.
- Le genre 10 ne passe jamais par un port : ce sont les droits de l'hôte sur ses vats et ses miroirs.
  Le genre 1 (sortie) passe par le port, pour pouvoir l'enregistrer et l'envoyer ailleurs.

### Mesures d'aller-retour

`bench/realtime/roundtrip.st` (temps réel, CLI `--compiler lisp`, trois lancements, écart < 5 %) :

| Chemin | Temps |
|---|---|
| primitive d'autorité appelée directement (`Smalltalk classGeneration`) | 2,9 µs |
| Wire : appel (53 octets) codé puis décodé / réponse | 7,5 µs / 3,8 µs |
| deux processus de la VM, sémaphores | 9 µs |
| VM enfant, `at:` (demande, copie, réponse) | 1,13 ms |
| VM enfant, `evaluate: '1'` (avec compilation) | 1,8 ms |
| tubes d'un `Job` (`cat`), une ligne | 0,50 ms |
| socket TCP locale, une ligne | 1,0 ms |

Le codage d'un appel est négligeable (≈ 11 µs aller et retour) ; le temps est dans le **réveil**
de la VM quand l'événement arrive d'un autre fil. Le journal des conteneurs donne 9 µs pour un
aller-retour de messages Lisp entre une VM et son enfant : entre ces 9 µs et la milliseconde
mesurée ici, il y a le chemin qui réveille un processus Smalltalk garé (vecteur, sémaphore, attente
de l'exécuteur). Les premiers tours sont aussi bien plus lents (3 à 4 ms sur 20 tours : JIT pas
encore chaud).

Conséquences pour le plan :

- Une primitive distante coûtera au moins un aller-retour : ≈ 0,5 à 1 ms aujourd'hui, 300 fois
  l'appel direct. Les appels **sans réponse** (sortie, écritures du terminal) se groupent et
  partent sans attendre ; ceux qui en ont une attendent.
- L'étape 3 commence par chercher d'où vient la milliseconde du réveil (attente de l'exécuteur,
  granularité d'un minuteur) : la réduire profite à tous les transports, conteneurs compris.
- Les sockets Unix n'existent pas encore (`NET_LISTEN` et `NET_CONNECT` ne prennent que TCP) :
  l'étape 3 les ajoute comme options de ces ops (`RealFs` et `MemFs`).

## Étape 1 : primitives first class

`Primitive` (`st/kernel/82-inventory.st`) n'était qu'un protocole de classe sur la table
(`numberOf:`, `nameOf:`, `genreOf:`…, gardé tel quel). Elle a maintenant des instances `[number
name genre]`, créées seulement depuis la table : `Primitive named: #fsSys`, `Primitive number:
134` (`PrimitiveError` pour un nom ou un numéro inconnu, et pour `Primitive new`), `Primitive
declared` (toutes), `Primitive authority` (genre > 0). Égales par numéro.

- **Appliquer** : `p value: receveur withArguments: args` cherche, en remontant les classes du
  receveur, la méthode qui porte la primitive avec ce nombre d'arguments, puis **envoie son
  message**. Pas de primitive réflexive nouvelle (règle : pas de nouvelle primitive) : le chemin
  est exactement celui de l'appel direct — refus dans un vat, capacité en dernier argument,
  conteneur scellé, repli de la méthode quand la primitive échoue (`add value: 3 value: 1/2` rend
  `7/2` par le repli de `SmallInteger>>+`). Si une sous-classe du receveur redéfinit le sélecteur
  sans la primitive, `methodFor:arguments:` rend nil et l'application est refusée
  (`PrimitiveError`) : envoyer le message exécuterait autre chose que la primitive.
- **`p methods`** : les méthodes qui la portent, dans toutes les classes et métaclasses, triées
  par `Classe>>sélecteur`. `Vat class>>methodsWithPrimitive:` (journal des refus des vats) délègue
  maintenant à elle : le nombre de méthodes qui nomment un service (cliquet `#serviceMethods`,
  770) ne bouge pas. Premier essai par `Object allSubclasses` : 2 s pour 781 classes, parce que
  `Behavior>>subclasses` parcourt toutes les classes à chaque appel (quadratique ; laissé tel
  quel, noté ici).
- **`BoundPrimitive`** (`p boundTo: aCapability`) : une primitive et une capacité, le droit
  d'appeler cette primitive-là et rien d'autre. Chaque appel vérifie que la capacité permet
  encore le genre (genre k = k-ième nom de `Capability kindNames` ; révoquée : `PrimitiveError`),
  puis applique la primitive sous `capability grant: […]`, ce qui la rend dans un vat léger. Le
  genre 10 (administration) n'est jamais lié. Une primitive sans autorité se lie à toute capacité.

Tests : `tests/sunit/primitives.st` (12 tests) — nom et numéro, inconnus refusés, `declared` et
`authority`, méthodes qui la portent, application, repli (fraction, `SmallInteger maxVal + 1`),
receveur qui ne la porte pas, sélecteur redéfini dans une sous-classe, `BoundPrimitive` (genre
permis ou non, révocation, genre 10), dans un vat léger (l'objet seul ne donne rien de plus que
l'appel direct ; la `BoundPrimitive` rend le droit).
