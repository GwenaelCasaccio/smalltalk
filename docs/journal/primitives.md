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

## Étape 2 : ports par processus, imposés par le runtime

Runtime : `st/26-ports.lisp` ; noyau : `st/kernel/82-ports.st` ; champ `port` (15) ajouté à la fin
de `Process` (en lecture seule pour le Smalltalk, comme les champs à partir de 11).

- **Le crochet.** Dans `run-prim-dispatch!` (`49-irq.lisp`), après le refus d'un conteneur scellé
  et avant les capacités et le refus d'un vat : une primitive d'autorité (genres 1 à 9) d'un
  processus qui a un port n'est pas exécutée. Le runtime remplace la pile `[rcv a1 … ak]` par
  `[cellule #(n méthode rcv #(a1 … ak))]` et envoie `dispatch:` à la cellule du port, comme
  `perform:` réécrit sa pile (une case de plus au plus, quand k = 0, comme pour
  `doesNotUnderstand:`). Interpréteur, JIT des méthodes et profileur passent tous par `do-prim!`.
  La réponse du port devient le résultat de la primitive. Coût sans port : la lecture du champ du
  processus, pour les seules primitives d'autorité (bancs ci-dessous).
- **Les cellules.** Le champ `port` tient une chaîne de `PortCell [port outer imposed]`, créées par
  le runtime seul et gardées comme `Capability` : `basicNew` et sous-classe refusés, champs en
  lecture seule, racine du GC (`cls-pcell`), forme fixée. `PortCell class>>primPush: aPort on: nil`
  empile un port pour le processus actif (`Primitive usePort:during:`) ; `on: aProcess` l'impose à
  un processus neuf (`imposePrimitivePort:`), qui ne peut plus le retirer ; `primPop: aPort` ne
  dépile que le port du haut, s'il est celui qu'on nomme et qu'il n'est pas imposé. Un processus créé
  hérite de la chaîne de son créateur (primitive de création, `46-sched.lisp`, comme le vat et le
  budget).
- **Pas de boucle.** `PortCell>>dispatch:` porte la primitive 351, qui échoue toujours : son repli
  demande au port de répondre, et son cadre reste sur la pile pendant ce temps. Pour choisir le port
  en vigueur, le runtime remonte les cadres (comme pour `grant:`) à la recherche d'un cadre de
  `dispatch:` dont le receveur est une cellule de la chaîne du processus : sous un tel cadre, c'est la
  cellule d'en dessous qui compte (`outer`, ou l'exécution directe). Le code du port (son
  `Transcript`, son `forward:` qui renvoie le message de la méthode) ne lui revient donc jamais. Une
  cellule forgée ne sert à rien : il faudrait qu'elle soit dans la chaîne du processus, que seul le
  runtime construit.
- **Refus.** Un port qui refuse répond *à la place* de la primitive : une valeur (ce que la primitive
  rendrait en refusant, comme -1 pour un appel système) ou une erreur. Le plan prévoyait d'exécuter
  le repli de la méthode : l'activer depuis le cadre de `dispatch:` empilerait les arguments de la
  méthode sur un contexte dimensionné pour `dispatch:` (débordement), et le repli tournerait sous le
  port d'en dessous. Laissé de côté : le port connaît le sens de ce qu'il remplace.
- **Droits.** Un port n'ajoute aucun droit : ce qu'il fait exécuter passe par les contrôles
  habituels (refus d'un vat, capacité, conteneur scellé), comme un appel direct. D'où l'avertissement
  du code : un port ne doit pas rappeler, pendant qu'il répond, du code auquel il ne fait pas
  confiance (ce code aurait les droits du port d'en dessous).
- **Ports du noyau** : `PrimitivePort` (fait suivre : `forward:receiver:arguments:` = exécution
  directe ou par le port d'en dessous), `RecordingPort` (`Primitive record: [ … ]` rend les
  `#(nom receveur arguments)`), `StubPort` (`Primitive stub: #nom with: [:r :args | …] during: [ … ]`,
  nom inconnu refusé), `FilterPort` (noms ou genres permis, bloc de refus).
- **Primitives nouvelles** : 351-354 (`portCellDispatch`, `portCellPush`, `portCellPop`,
  `portCellCurrent`), genre 0. C'est le mécanisme, pas une accélération. Empiler et imposer passent
  par la même primitive (`primPush:on:`) pour que le cliquet `#primitiveMethods` (310) ne bouge pas ;
  `on: nil` (le processus actif) évite de nommer `Processor` : le cliquet `#serviceMethods` reste à
  770.
- **Pas fait à cette étape** : réécrire `FileAccess` et `Fs useCapability:during:` sur un port. Les
  deux marchent par le chemin existant (capacité en dernier argument, double, repli dans un vat) et
  leurs tests passent ; les déplacer changerait le code des vats sans rien apporter aux étapes
  suivantes, qui ne s'appuient que sur le port.

Tests : `tests/sunit/ports.st` (15 tests) — seulement les primitives d'autorité, appel direct (sans
`Fs`) confié au port, résultat transmis, doublures, code du port qui ne lui revient pas, ports
emboîtés (celui du haut répond, ce qu'il fait exécuter va à celui d'en dessous), port retiré à une
sortie non locale, seul le dernier port dépilé, héritage par les processus créés, port imposé qu'on
ne peut pas retirer, refus sur un processus déjà lancé, `FilterPort`, cellules créées par le runtime
seul, aucun droit ajouté dans un vat léger.

Mesures (bancs `bench/run.sh`, instructions de la VM par unité, contre le commit de l'étape 0, qui
est master) : `gc` +1,1 %, `gcpause` +0,6 %, `dbcodec` +0,5 %, `desktop` +0,4 %, `compile` +0,2 %,
`fib` inchangé. Premier essai sans garde : `gc` +3,5 %, `gcpause` +4,2 % (le genre de la primitive
était lu à chaque primitive, allocations comprises) ; depuis, une globale `ports-used`, posée à la
création de la première cellule, est le seul test fait tant qu'aucun port n'a servi. La référence
des bancs (`bench/baseline.txt`) est en retard sur master (`compile` −30 %, `stcompile` −6,5 %, `gc`
et `gcpause` au-dessus du seuil) : pas mise à jour ici.

Au passage : `tests/stl/88-vatsymbols.st` attendait un processus par un seul `Processor yield`
(interdit par les règles des tests) et échouait sous `ST_JIT_THRESHOLD=1` avec le rythme changé ;
il attend maintenant que la valeur soit posée. `tests/sunit/lispmemory.st`
(`testDesktopWorkDoesNotGrow`) échoue sous `STL_COMPILER=smalltalk` déjà sur master (512/5 octets
par opération) : pas traité ici.

## Étape 3a : canal RPC sur Wire

`st/kernel/88-rpc.st` : `RpcChannel on: aTransport handler: anObject`, la forme du msgpack-RPC de
Neovim codée par Wire — requête `{0 id méthode arguments}`, réponse `{1 id erreur résultat}`,
notification `{2 méthode arguments}` ; méthode en chaîne, valeurs du « Wire de base » (nil,
booléens, entiers, flottants, fractions, chaînes, symboles, `ByteArray`, `Array`). Pas de type
« handle » à cette étape : il viendra avec le FFI (étape 6), seul à en avoir besoin.

- Un processus lecteur par canal ; chaque requête et chaque notification reçue est traitée dans un
  processus à elle : un gestionnaire peut rappeler l'autre bout pendant qu'il répond (appels
  emboîtés dans les deux sens), et les réponses arrivent dans n'importe quel ordre.
- `call:arguments:` attend sa réponse (`RpcPending`, un sémaphore) ; `timeoutMs:` lève
  `RpcTimeout` ; une erreur du gestionnaire de l'autre bout revient en `RpcError` (son texte) ; un
  résultat que Wire ne sait pas coder devient une erreur ; l'autre bout fermé ou mort : `RpcDied`
  pour les appels en attente et les suivants. (Noms en `Rpc…` : `RemoteError` est déjà celle des
  vats, 89-vatlink.)
- Octets non fiables : un message illisible ou d'une forme inconnue ferme le canal (comme une trame
  invalide de `Framing`) ; une réponse à un appel inconnu est ignorée.
- Transport : `send:`, `receive` (nil à la fin, ne bloque que le lecteur), `close`.
  `RpcMemoryTransport pair` : deux bouts dans la même VM, pour les tests.

Tests : `tests/sunit/rpc.st` (11 tests, aussi sous `ST_JIT_THRESHOLD=1`, `ST_GC_VERIFY=1` et
`STL_COMPILER=smalltalk`) — appel, valeurs du Wire de base, erreur distante, résultat non codable,
notification, appels emboîtés, réponses dans le désordre, fermeture pendant un appel, délai,
messages invalides, octets au hasard (graine fixe), réponse inconnue ignorée.

## Étape 3b : transports, sockets Unix

- **`RpcStreamTransport on: aByteStream`** : trames de `Framing` (longueur sur 4 octets, au plus
  `Framing limit`) sur tout objet qui répond à `send:`, `receive: n` et `close` — une `Socket`, ou
  **`JobByteStream on: aJob`** (les tubes d'un programme : `send:` écrit sur son entrée,
  `receive: n` attend n octets de sa sortie ou la fin du programme). Une trame invalide = la fin.
- **`RpcVmTransport`** (`toWorld: aVmWorld` côté parent, `toParent` dans l'enfant) : le lien d'une
  VM enfant. Les messages du canal RPC portent le premier octet `$R` ; `VmChannel>>receiveOne` les
  range à part (`rpcQueue`) comme ceux des vats (`$V`), si bien qu'ils ne se mêlent jamais aux
  réponses des demandes (`evaluate:`, `at:`), quel que soit le processus qui lit le lien
  (`serveParent` dans l'enfant, une attente de réponse chez le parent, le lecteur RPC lui-même) ;
  le canal réveille le lecteur RPC (`rpcWaiter`, `rpcArrived`), qui attend aussi les événements
  des VM enfants (`Job addWaiter:`). Fin : le conteneur est fini (`isGone`), ou tué (`VmWorld>>kill`
  réveille le lecteur).
- Le canal : une erreur du transport à l'envoi (programme fini, socket fermée) ferme le canal et lève
  `RpcDied` ; une valeur que Wire ne code pas lève `WireError` sans fermer.
- **Sockets Unix** (adresses `unix:CHEMIN` des ops `NET_LISTEN` et `NET_CONNECT`) : `RealFs` —
  le fil d'une connexion (`run`) et celui d'un serveur (`serve`) sont génériques sur le flot (trait
  `Conn` : `TcpStream`, `UnixStream`) et le serveur (trait `Accept` : `TcpListener`,
  `UnixListener`) ; le fichier de la socket est retiré à la fermeture du serveur ; `info local`
  rend `unix:CHEMIN`. `MemFs` — un point d'écoute a une clé (le port, ou `unix:CHEMIN`).
  Smalltalk : `ServerSocket listenOnUnix: chemin`, `Socket connectToUnix: chemin` (chemins rendus
  absolus par rapport au répertoire du processus). Mesure (`bench/realtime/roundtrip.st`) : une ligne
  aller-retour par socket Unix ≈ 1,0 ms, comme TCP : le temps est dans le réveil (étape 3d).

Tests : `tests/sunit/rpctransports.st` (tubes de `cat` : le canal se parle à lui-même ; fin du
programme ; sockets ; socket Unix ; VM enfant : appels dans les deux sens, demandes ordinaires qui
passent toujours, mort de l'enfant pendant un appel), Rust `realfs_unix_sockets` (vraie socket Unix :
dialogue, fichier retiré, chemin occupé, sans serveur, chemin vide) et `memfs_unix_sockets`.

## Étape 3d : le temps d'un aller-retour

Question de l'étape 0 : une ligne aller-retour coûtait ≈ 1 ms quel que soit le transport (tubes,
TCP, VM enfant), alors qu'un aller-retour entre deux processus de la VM coûte 9 µs. Ce n'était
**pas le réveil** : le fil de la VM est à 100 % du processeur pendant les allers-retours, et les
instructions de la VM par aller-retour (op `INSTR_COUNT`, sans le profileur, qui fausse les coûts
sous le JIT) variaient d'un lancement à l'autre (1,2 à 1,8 million) avec le temps mesuré.

Cause, trouvée en comptant (événements, tours d'attente, opérations système par aller-retour) :
2 événements et 2 réveils par aller-retour, comme attendu, mais **8 tours d'attente et 30 opérations
système** au lieu de 3 et 8. Un **signal en trop** sur le sémaphore d'une socket (un réveil arrivé
pendant que la condition était évaluée, sans processus en attente) faisait faire à
`Socket>>waitUntil:` un tour de plus, qui **réinscrivait la socket une deuxième fois** dans les
attentes ciblées (`Job addWaiter:key:`) ; au prochain événement, le gestionnaire la réveillait deux
fois, d'où un nouveau signal en trop : le défaut s'entretenait lui-même, à un rythme qui dépendait
de l'ordre d'arrivée des événements (d'où les variations). Les attentes de `Job` (`waitUntil:`,
`wait:`) et le transport de VM enfant (`RpcVmTransport>>receive`) avaient la même forme.

Correction : à chaque tour, les signaux restés sont oubliés (`sem setSignals: 0`) **avant**
l'inscription et la condition — un événement arrivé entre la condition et l'attente n'est pas
perdu, son signal vient après l'oubli. Une même socket attendue par deux processus est toujours
inscrite deux fois (deux signaux, deux réveils). Au passage : `Socket>>waitUntil:` ne retire plus
son inscription après un réveil (le gestionnaire l'a retirée) ; une attente ciblée seule est rangée
telle quelle dans `Keyed` (sans `OrderedCollection` créée à chaque attente ; une collection dès
qu'il y en a deux : `Job class>>wakeKeyed:`) ; `readyEvents` ne découpe plus une liste d'une seule
socket ; `ended` ne lit l'état qu'une fois, `pull` s'arrête sur une lecture incomplète (au lieu d'une
lecture de plus pour apprendre qu'il n'y a plus rien) ; numéro en texte et clé d'attente calculés
une fois par socket.

Mesures (`bench/realtime/roundtrip.st`, CLI, ns par aller-retour) : socket TCP locale 1 200 000 →
524 000, socket Unix 1 018 000 → 458 000, tubes d'un Job 609 000 → 513 000 ; instructions de la VM
par aller-retour d'une ligne sur socket Unix 1,2-1,8 million → 427 000, stables ; opérations système
30 → 7,5. Restent, sans tour perdu : une demande à une VM enfant (`at:`) 1,3 ms ; un appel du canal
RPC 1,47 ms sur socket Unix et 1,15 ms vers une VM enfant (10 opérations système et 2 réveils par
appel, comme prévu ; le reste est le travail du Smalltalk : codage Wire, trames de `Framing` octet
par octet, un processus par requête — 1,2 million d'instructions par appel). Bancs (`bench/check.sh`)
identiques à ceux de l'étape 3b (`gc`, `gcpause` au-dessus du seuil depuis master, voir l'étape 2).

Tests (`tests/sunit/rpctransports.st`) : `testStaleSignalIsForgotten` (un réveil sans attente, puis
une attente réveillée par un événement : plus aucun signal en trop sur le sémaphore — échoue sans la
correction ; sous l'horloge virtuelle, les événements arrivent à des points exacts et le défaut ne se
produit pas de lui-même, d'où le signal provoqué), `testSocketWaitsDoNotSpin` (50 allers-retours :
au plus 6 primitives d'autorité par aller-retour côté client, comptées par un port d'enregistrement
de l'étape 2).

## Étape 4 : primitives distantes

`st/kernel/88-rpcprims.st` : `RemotePort` (un port de l'étape 2 dont les réponses viennent d'un
canal RPC de l'étape 3) et `PrimitiveServer` (l'autre bout, qui exécute sous une politique qui est
elle-même un port).

```smalltalk
port := RemotePort on: aTransport.          "créé hors du port : son lecteur n'en hérite pas"
Primitive usePort: port during: [Fs read: '/etc/hostname'].
server := PrimitiveServer on: aTransport policy: (FilterPort new allowGenres: #(#system); yourself).
```

- **Ce qui part** (l'inventaire de l'étape 0) : la sortie (genre 1) par une notification, sans
  attendre ; les appels système (`fsSys`, `fsSysDir`, `fsSysDirEnv`) dont l'opération est dans
  `remoteOps` (par défaut `RemotePort fileOps` : fichiers et environnement ; `execOps` pour lancer
  des programmes chez le serveur) ; le terminal (genre 7 : lire, vider, taille, réveil, attente).
  Tout le reste s'exécute ici, par le port d'en dessous : les opérations qui ne sont pas dans
  `remoteOps` (événements du réseau — le gestionnaire du vecteur 19 tourne dans le processus
  interrompu, qui a le port —, horloge, compte d'instructions) et tout ce qui agit sur cette VM.
- **Le résultat de longueur variable.** `Fs primFetch` (genre 0) lit le résultat du dernier appel
  système dans le processus (`sysResult`). Le serveur le lit dans le processus qui a fait l'appel et
  le renvoie avec le statut ; le port le pose dans le processus appelant (`Process>>sysResult:`,
  champ que le noyau écrit déjà). Pas de genre changé, pas de primitive nouvelle.
- **La capacité.** Le crochet du runtime passe avant la vérification de la capacité en dernier
  argument (`capSys:…`) : le port la trouve dans les arguments (un de plus que l'arité de l'appel
  système). Elle ne se copie pas et ne part pas ; si elle ne permet plus les appels système
  (révoquée, atténuée), l'appel est refusé ici (-1, comme le repli) et rien ne part. Sinon l'appel
  s'exécute chez le serveur avec ses droits à lui (`Fs primSys:…` du serveur : sa capacité, ou son
  accès dans un vat léger). Tenir un canal vers un serveur est le droit ; un port ne donne rien
  qu'il n'ait.
- **Le terminal.** L'attente de l'entrée prend un sémaphore, qui ne se copie pas : le port envoie un
  jeton, le serveur attend sur un sémaphore à lui et renvoie la notification `signal` avec le jeton ;
  le port signale alors celui du processus.
- **Le serveur** ne sert que ces primitives, sur leurs receveurs (`Fs`, `Terminal` ; nil pour la
  sortie) ; nom, receveur, nombre et forme des arguments venus du canal sont vérifiés (octets non
  fiables) et une erreur revient au client en `RpcError`. La politique répond comme pour un appel
  local : `FilterPort` avec un bloc de refus qui rend -1 donne au client un refus ordinaire, sans
  bloc une `RpcError`.
- **Ordre de la sortie.** Le canal traitait chaque notification dans un processus à elle : rien ne
  garantissait l'ordre de caractères envoyés un par un. Les notifications sont maintenant traitées
  dans l'ordre d'arrivée par un seul processus du canal (une erreur du gestionnaire n'arrête pas les
  suivantes) ; les requêtes gardent un processus chacune.
- **Pas fait** : attendre un programme ou une socket du serveur (ses événements arrivent chez lui) ;
  les numéros rendus par le serveur (fichiers ouverts, programmes) sont les siens et ne valent que
  pour lui.

Cliquet : nommer `Processor`, `Fs` ou `Capability` dans une méthode nouvelle augmente
`#serviceMethods`. Le port n'en nomme aucun (arité au lieu de `Capability`, `Process active` au lieu
de `Processor activeProcess`) ; le serveur nomme `Fs` (une méthode). `Process class>>active` est
nouveau, et les méthodes de `Fs` qui ne nommaient `Processor` que pour le processus actif passent par
lui : le compte baisse de 770 à **759** (borne resserrée).

Mesures (instructions de la VM, CLI ; la machine était chargée pendant ces essais, les temps sont
donc pessimistes) : `Fs exists:` direct 42 600 instructions ; distant sur socket Unix, les deux bouts
dans la même VM, 1,32 million — le coût d'un appel du canal RPC (étape 3d), rien de plus. En temps :
≈ 50 µs direct, ≈ 4,5 ms distant sous charge (l'appel RPC seul : ≈ 3,5 ms dans le même essai, 1,47
ms sur machine calme à l'étape 3d).

Tests (`tests/sunit/rpcprims.st`, 11) : fichiers écrits et lus chez le serveur, résultat rendu par
`primFetch`, refus de la politique (valeur ou `RpcError`), primitives qui restent ici (port local en
dessous), capacité révoquée refusée ici sans envoi, sortie dans l'ordre, terminal (taille, vider,
attente traduite), le serveur ne sert que le monde extérieur (nom, receveur, arité, type refusés),
serveur parti (`RpcDied`), héritage par les processus créés, VM enfant dont les fichiers sont servis
par le parent. Suite entière ; `rpcprims`, `rpc`, `ports` sous `ST_JIT_THRESHOLD=1`,
`STL_COMPILER=smalltalk` et `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`.

## Étape 5 : usages — conteneurs confinés, autre `st`

**Conteneur confiné** (`VmWorld>>confineFiles: aPort`, `st/kernel/88-vmworld.st`) : les appels
système de la VM enfant sont servis par le parent, sous la politique `aPort`.

```smalltalk
acc := FileAccess new.  acc addRoot: '/data/projet' writable: true.
w := VmWorld new.
w confineFiles: (FileAccessPort on: acc).
w evaluate: 'Fs read: ''/data/projet/notes.txt'''.   "servi par le parent"
w evaluate: 'Fs read: ''/etc/passwd'''.              "FileError : refusé (-1)"
```

- Côté parent : un `PrimitiveServer` sur le lien de l'enfant (`RpcVmTransport toWorld:`), gardé
  par le `VmWorld` (`fileServer`). Côté enfant, la demande `#confine` (une fois, pour toujours) :
  l'enfant crée un `RemotePort` sans canal, l'**impose** à un processus neuf qui crée lui-même le
  canal vers le parent (le lecteur du canal hérite du port), répond, et reprend la boucle de
  service ; l'ancien processus de service attend pour toujours. Tout ce qui tourne ensuite dans
  l'enfant (évaluations, chargements, leurs processus, les réglages) hérite du port imposé et ne
  peut pas le retirer (`PortCell primPop:` refuse un port imposé). Il fallait confiner le
  processus de service lui-même : dans un conteneur non scellé, le code chargé peut redéfinir des
  méthodes que la boucle de service exécute.
- `RemotePort>>confine` (`localOps:`) : les appels système qui ne partent pas ne sont permis ici que
  s'ils sont propres à la VM (`containerLocalOps` : résultat, heure, empreintes, code, compte
  d'instructions, lien avec le parent et les frères, événements) ; les autres (réseau, programmes,
  image…) sont refusés par -1, comme le refus d'une capacité. Pas de conteneur dans un conteneur
  confiné (`vmWorldSpawn` rend nil, copie 76 refusée) : ses enfants, copies de lui, n'auraient
  personne pour servir leurs fichiers.
- `FileAccessPort on: aFileAccess` : politique qui reprend la décision de `FileAccess` (plan des
  applications en vats légers) — chemins sous ses racines, écriture sous une racine inscriptible,
  programmes et réseau si permis — et exécute avec la capacité de l'accès ; refus : -1, noté dans
  `FileAccess refusalsDuring:`. La sortie passe ; le terminal est refusé.
- Remise à neuf (`reset`) : un nouveau serveur, même politique, et `#confine` de nouveau. Copie
  d'un conteneur confiné (`cloneOf:`, modèle) : la copie l'est déjà (mémoire copiée), le parent lui
  sert ses fichiers sous la même politique ; un `#confine` de plus est sans effet.
- Scellé et confiné se combinent ; un conteneur démarré depuis des sources ne se confine pas.

**Autre `st`** : `PrimitiveServer acceptOn: aServerSocket policy: aPort` sert chaque connexion
acceptée (un serveur par client, même politique) ; le client :
`RemotePort on: (RpcStreamTransport on: (Socket connectToUnix: chemin))`. Essayé avec deux
processus `st` réels sur une socket Unix d'un répertoire de travail : écriture et lecture sous la
racine permise, lecture et écriture hors d'elle refusées, socket retirée à la fermeture. Pas
d'option de la CLI : un script de quelques lignes suffit (guide, étape 9).

Bancs : `dbcodec` +0,5 % à l'étape 4 et +0,7 % ici (62 855 → 63 181 → 63 606 par unité, en
recompilant le noyau de chaque étape), au-dessus du seuil contre la référence en retard. Le banc
est un calcul pur (codage de la base objet) : la hausse suit la taille du noyau chargé (classes et
méthodes de plus), pas un chemin changé. Référence pas mise à jour.

Tests (`tests/sunit/rpcprims.st`, `ConfinedWorldTest`, 6) : fichiers permis et refusés dans
l'enfant, port impossible à retirer et hérité par les processus de l'enfant, réseau et programmes
refusés, compte d'instructions permis, pas de conteneur imbriqué, remise à neuf qui garde le
confinement, scellé et confiné, serveur sur socket Unix. Suite entière, `shell`, `tui` ; `rpcprims`
sous les quatre variantes (JIT, compilateur Smalltalk, deux variantes du GC).

## Étape 6 : FFI distant, protocole et assistant simulé

`st/kernel/88-ffi.st` : `FfiSession` (un canal RPC vers l'assistant), `FfiObject` (mandataire d'un
objet de l'assistant), `FfiType` (un type : constructeurs, fonctions), `FfiError`.

```smalltalk
ffi := FfiSession on: (RpcStreamTransport on: (JobByteStream on: (Job open: #('ffi/st-ffi')))).
ffi require: 'Gtk' version: '4.0'.
win := ffi new: 'Gtk.Window' props: {'title' -> 'Bonjour'}.
win setDefaultSize: 400 height: 300.        "méthode set_default_size"
win on: 'close-request' do: [:w | false].
```

- **Protocole** (en tête de `88-ffi.st`, version 1) : requêtes `hello`, `require`, `new`, `call`,
  `get`, `set`, `connect`, `disconnect`, `describe`, `typeOf` ; notification `release` ; requête
  `signal` de l'assistant vers la VM (la réponse du bloc est celle du signal : `close-request` qui
  rend true garde la fenêtre). Les valeurs sont celles du Wire de base ; un objet est `{#obj. id.
  'Type'}` dans une réponse, `{#obj. id}` dans un argument ; un type est son nom `'Espace.Type'`
  (cible d'un `call` : fonction du type ou constructeur). Une erreur de l'assistant revient en
  `FfiError` ; l'assistant mort, en `RpcDied`.
- **Noms** : un message inconnu d'un mandataire devient l'appel de la méthode nommée par son premier
  mot-clé en snake_case (`setTitle:` → `set_title`, `attach:left:top:width:height:` → `attach`) ;
  `call:with:…`, `get:`, `set:to:`, `on:do:` pour le reste (et pour les noms qu'`Object` comprend).
- **Handles comptés** (comme les références d'un vat) : l'assistant garde un objet tant que la VM
  n'a pas rendu tous les envois de son handle ; `release {id. n}` rend les n réceptions comptées ici.
  Un handle reçu de nouveau pendant qu'un `release` voyage reste donc bon. Un mandataire par handle
  (le même tant qu'il vit : identité gardée) ; mort, son handle est rendu par `WeakRegistry`, sauf si
  un nouveau mandataire a été fait entre-temps pour le même handle (la cellule faible est comparée).
- **Bloc de fin** : il est créé dans une méthode qui ne reçoit pas le mandataire. Premier essai : le
  bloc créé dans `watch:id:` tenait le contexte de cette méthode, donc le mandataire en argument, et
  rien n'était jamais rendu.
- **`WeakRegistry`** : le processus de finalisation, créé à la première inscription, était terminé
  par le framework de tests (qui termine les processus créés pendant un test) et jamais refait ; plus
  rien n'était finalisé dans les tests suivants. `ensureProcess` le refait s'il est terminé.
- **Assistant simulé** (`FfiSimulator`, dans `tests/sunit/ffi.st`) : le même protocole en Smalltalk,
  espace `Sim` (`Widget`, `Button`, `Window` : propriétés, méthodes, constructeur `new_with_label`,
  signaux `clicked` et `close-request` émis par des requêtes emboîtées, handles comptés). Il sert de
  référence à l'assistant en C (étape 7) et permet d'écrire le côté Smalltalk sans bibliothèque
  native.

`tests/sunit/lispmemory.st` (`testDesktopWorkDoesNotGrow`) échouait avec le noyau de cette étape
(102,4 octets par tour = 2 048 octets une fois dans la fenêtre de 20 tours ; la même valeur que
l'échec connu sous `STL_COMPILER=smalltalk` sur master). Ce n'était pas une fuite : en CLI, 400 tours
ne prennent rien après le premier. Un coût ponctuel (une traduction du JIT quand une méthode devient
chaude, à un moment qui dépend des comptes d'exécution, donc de la taille du noyau) tombait dans la
fenêtre ; la mise en route ne passait aussi que par la branche paire du travail. `perRound:do:` fait
maintenant deux tours de mise en route (pair et impair) et rend la plus petite moyenne de deux
fenêtres : un coût ponctuel ne tombe que dans une, une fuite dans les deux. Le test passe dans la
configuration normale et sous les quatre variantes, `STL_COMPILER=smalltalk` compris.

Tests (`tests/sunit/ffi.st`, 11) : noms des méthodes, `hello` et `require` (espace inconnu refusé),
objets, méthodes et propriétés, objets passés puis rendus (même mandataire), signaux (émetteur,
rappel de l'assistant pendant le signal, déconnexion), réponse d'un signal, erreurs (méthode, type,
propriété, signal inconnus), `describe`, handles rendus quand les mandataires meurent, rendu
explicite, assistant parti. Suite entière ; `ffi` et `lispmemory` sous les quatre variantes.

## Étape 7 : l'assistant en C

`ffi/` (hors de cargo) : `st-ffi`, l'assistant ; `wire.c` / `wire.h`, le Wire de base en C (sans
GLib) ; `fuzz-wire.c`, cible libFuzzer ; `Makefile` ; `test.sh` ; `tests/assistant.st`.

- **Un seul fil.** La boucle de GLib (`g_main_context_iteration`) surveille l'entrée standard ; une
  trame lue est servie aussitôt. Un signal (émis pendant un appel ou par la boucle) appelle la VM
  par une requête `signal` et attend sa réponse en servant, pendant ce temps, ce qu'elle demande :
  appels emboîtés dans les deux sens sans fil ni verrou. La sortie standard ne porte que des trames
  (messages de GTK et de l'assistant sur l'erreur standard, gardée à part par `Job`).
- **Appels** par GObject Introspection (`girepository-2.0`, GLib ≥ 2.80) : méthode cherchée dans
  la classe, ses interfaces puis ses parents ; fonction d'un type (constructeurs) ou d'un espace
  (cible `'GLib'`) ; arguments d'entrée convertis selon leur type (booléens, entiers bornés,
  flottants, chaînes, GType, objets vérifiés par `g_type_is_a`, énumérations, pointeur facultatif
  à nil), arguments de sortie rendus avec le résultat (`{résultat. sortie…}`), propriété des
  valeurs selon le transfert (chaînes libérées, objets pris en compte, structures rendues).
  Pas faits : rappels en argument (un signal à la place), tableaux en argument, arguments
  entrée-sortie, structures (une valeur nil).
- **Handles.** Un objet reçu est pris (`g_object_ref_sink` s'il est flottant, sinon une référence
  sauf s'il nous est donné) et compté à chaque envoi ; `release {id. n}` décompte et rend la
  référence à zéro. Un même objet a toujours le même numéro.
- **Signaux** : une `GClosure` par connexion, dont le marshal envoie `signal {connexion. émetteur.
  arguments}` ; la réponse devient la valeur de retour du signal (convertie au type attendu).
- **Codec** : lecture bornée comme celle de la VM (profondeur 64, 100 000 valeurs, toute taille au
  plus ce qui reste), grands entiers et fractions seulement sur 64 bits (au-delà : erreur de
  l'assistant), flottants lus comme la VM (ni hexadécimal, ni `nan(…)`), écrits par l'écriture la
  plus courte qui se relit à l'identique. `st-ffi --echo` relit chaque trame et la renvoie
  réencodée : le test le compare à la VM, valeur pour valeur, et sur des octets abîmés (l'assistant
  refuse exactement ce que la VM refuse).
- **Fuzz** : `make -C ffi fuzz` (clang, libFuzzer, ASan, UBSan) ; un texte lu se réencode et se
  relit à l'identique. 6,5 millions d'entrées en 2 minutes, rien trouvé. Les tests passent aussi avec
  l'assistant compilé sous ASan et UBSan.
- **CI** : job `ffi` (Ubuntu 24.04 : `libgirepository-2.0-dev`, `gir1.2-glib-2.0`, clang) :
  `FFI_FUZZ_SECONDS=60 ffi/test.sh`. Localement, sans les paquets de développement de GLib :
  `make GI_CFLAGS=… GI_LIBS=…` (en-têtes extraits des paquets `libglib2.0-dev`,
  `libgio-2.0-dev`, `libgirepository-2.0-dev` de la même version que la bibliothèque installée).

Tests (`ffi/tests/assistant.st`, `st --test`, 14) : codec (valeurs aux bornes, `SmallInteger
maxVal + 1`, entiers 64 bits, UTF-8, flottants dont infinis et NaN, fractions, caractères,
imbrication ; 300 valeurs au hasard ; 400 textes abîmés comparés à la VM) ; protocole sur Gio et
GObject, sans écran : objets et propriétés, constructeur d'un type, fonction d'un espace,
arguments de sortie, identité d'un objet rendu, signaux (émetteur, argument, rappel pendant le
signal, déconnexion, `notify::enabled`), erreurs (méthode, type d'argument, nombre d'arguments,
type, propriété, signal, objet d'un mauvais type — l'assistant sert encore ensuite), `describe`,
références rendues quand les mandataires meurent, assistant tué (`RpcDied`).

## Étape 8 : GTK 4

GTK 4 passe par le même assistant, sans code propre à GTK : `require: 'Gtk' version: '4.0'`, puis
`ffi call: 'Gtk' method: 'init' arguments: #()`. La boucle de GTK est celle de GLib que l'assistant
fait déjà tourner : une fenêtre présentée (`present`) vit et répond aux clics pendant que la VM
attend ; chaque clic est un signal qui appelle le bloc dans la VM.

- **`emit`** (requête nouvelle, protocole inchangé en version) : `{objet. signal. arguments}`, émis
  par l'assistant (`g_signal_emitv`, arguments vérifiés en nombre et convertis à leur type), la
  valeur rendue par les gestionnaires. Côté Smalltalk : `obj emit: 'clicked'`, `emit:with:`,
  `emit:withArguments:`. Sert à piloter une interface sans écran réel et dans les tests :
  `gtk_widget_activate` d'un bouton ne fait qu'armer une minuterie de GTK, le signal vient plus tard.
  Aussi dans `FfiSimulator` (`tests/sunit/ffi.st`, `testEmit` ; le simulateur appelait les
  connexions par un `select:` de `Dictionary` qui perd les clés : corrigé, par ordre de connexion).
- **Pointeur facultatif à nil** dans l'assistant (objet, structure ou rappel `nullable` : NULL),
  et requête `stats` (handles et connexions tenus, pour les tests).
- `ffi/examples/compteur.st` : une fenêtre, un libellé, deux boutons ; fermer la fenêtre rend la
  main (le bloc de `close-request` signale un sémaphore et rend false).

Tests (`ffi/tests/gtk.st`, 7, `FFI_GTK=1 ffi/test.sh`, un écran ; CI sous `xvfb-run`) : arbre de
widgets (identité des objets rendus : enfant, parent, frère), `clicked` émis qui rappelle
l'assistant pendant le signal, `close-request` dont la valeur est celle du bloc, nombre
d'arguments vérifié, `Gtk.Entry` (méthode d'interface `Gtk.Editable`, signal `changed`),
propriétés à la construction (énumération, booléen, objet), erreurs (objet d'un mauvais type,
type abstrait).

## Étape 9 : guide

`docs/primitives.md` : primitives objets, ports (prêts à l'emploi, doubles, règles), canal RPC et
transports, primitives distantes et conteneurs confinés, FFI distant (construire l'assistant,
utilisation, valeurs, signaux, limites, simulateur). `AGENTS.md` : ligne de la table « où trouver
quoi », guide dans la liste, règle des ports pour une primitive nouvelle de genre 1 à 9, commandes
de `ffi/`.

Restes du plan, non faits : rappels, tableaux, arguments entrée-sortie et structures dans
l'assistant ; appels de fonctions C sans introspection ; sessions Lisp et conteneurs servis à
distance (genres 8 et 9, possibles d'après l'inventaire, pas prévus) ; `dbcodec` à +3,2 % de
`bench/baseline.txt` (le coût par unité suit la taille du noyau : 62 855 → 63 606 sur la branche),
base non mise à jour.

## Fix: `doesNotUnderstand: wake` when a confined container is killed (#690)

`ProposalTest>>testEachCandidateConfined` (`tests/sunit/proposals.st`) failed now and then under
the threshold-1 optimizer variant with `doesNotUnderstand: wake` at `t run`. Not an optimizer bug:
a race between two processes of the host. `ProposalTrial>>run` ends with `world kill`, which sends
`VmChannel>>rpcArrived` so that the RPC transport of a confined child (the `PrimitiveServer`'s
`RpcVmTransport`) learns the end. `rpcArrived` was `rpcWaiter isNil ifFalse: [rpcWaiter wake]`: it
read the field twice. The child's death also wakes the transport's reader (vector 19), which sees the
channel gone, closes the `RpcChannel` and, through `RpcVmTransport>>close`, sets `rpcWaiter` to nil.
When that reader ran between the test and the send (a process switch at the `isNil` send), the
killing process sent `wake` to nil. The rhythm of the variant (shared JIT cache, more instructions)
only changes how often the switch lands there.

Fix: `rpcArrived` reads the waiter once (waking a closed transport only signals its semaphore).
Regression test `RpcTransportTest>>testRpcArrivedWhileTheWaiterCloses` (`tests/sunit/rpctransports.st`):
a waiter whose `isNil` clears the channel's waiter plays the reader's preemption deterministically;
without the fix it fails with the same `doesNotUnderstand: wake`.

## `RpcDied` tells how the channel ended (2027-01-02)

A CI run failed once in `FfiGtkTest>>setUp` with only "rpc: the other end is gone (call)": nothing in the
log told whether the helper had exited or had sent a damaged frame. `RpcStreamTransport>>receive` dropped
the text of the `WireError`, and the helper's stderr and exit status stayed in its `Job`.

`RpcChannel` now keeps the first reason noted for its end (`endReason`), and the text of `RpcDied` adds it,
with the status and the end of the stderr of a helper program (`JobByteStream>>endReport`). Every FFI and
display suite gets it, as does any user of the channel. Sizes are bounded (200 and 1,000 characters) and
other characters than printable ASCII are replaced. The report is not sent to peers: a handler that fails
because its own channel died answers `summary`. Nothing is retried and the class raised is unchanged.

Tests: `RpcTransportTest` (`tests/sunit/rpctransports.st`): a program that fails with a message, a killed
one, an invalid frame, the bounds, what a peer receives; `testAssistantKilled` (`ffi/tests/assistant.st`)
on the real helper.
