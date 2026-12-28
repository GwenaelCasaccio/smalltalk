# Distribution : nœuds à la Erlang

Journal des travaux (historique, détails, mesures) ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md). Guide : [`docs/distribution.md`](../distribution.md).

## Plan des nœuds (2026-12-12)

But : plusieurs `st` (et plus tard des pages) qui se lancent et se contrôlent des VM les uns chez les autres, comme les nœuds d'Erlang, avant les VM répliquées à la Croquet (qui reprendront le transport, l'identité des nœuds, l'envoi d'instantanés et la détection des pannes). Étapes : 0 correspondance avec Erlang ; 1 CapTP par un transport de flux (socket) ; 2 nœuds (écoute, connexion, identité, battements de cœur) ; 3 VM lancées à distance ; 4 liens et moniteurs entre nœuds ; 5 superviseurs ; 6 noms ; 7 réseau simulé (pannes déterministes) ; 8 la page comme nœud (par le relais) ; 9 outil et guide.

### Étape 0 : ce qui existe, ce qui manque

Une VM est déjà un petit Erlang à l'échelle d'une machine : seule manque la machine d'à côté.

| Erlang | Ici, avant le plan | Manque |
|---|---|---|
| nœud (`node()`, `net_kernel`) | une VM `st` ; ses enfants (`VmWorld`) | un nœud joignable par le réseau, son nom, son identité |
| processus, `self()` | `Process`, vats (`Vat local`, vats légers) | — |
| `spawn/1` | `VmWorld new`, `bootFrom:`, `fromTemplate`, placements green / groupe / natif / déterministe | — |
| `spawn/4` (sur un autre nœud) | — | étape 3 |
| `Pid ! Msg`, `receive` | `VM_SEND` / `VM_RECV`, `VmChannel` ; envois lointains par `FarRef` (CapTP, `89-vatlink.st`) : promesses, pipelining, références comptées, erreurs lointaines | CapTP ne passe que par le lien parent / enfant (et frères par `VM_LINK`) : étape 1 |
| `rpc:call/4` | `VmWorld>>evaluate:`, envois à `w root` / `Vat parent` | à distance : étape 3 |
| `exit(Pid, kill)` | `VM_KILL` (avec le sous-arbre) | à distance : étapes 3-4 |
| `monitor/2`, `'DOWN'` | `VM_STATE`, `deathReason` ; `VatGone` et `FarRef>>whenBroken:` quand un lien meurt | raison (VM, nœud, réseau), à distance : étape 4 |
| `link/1`, `trap_exit` | — (un enfant meurt avec son parent seulement) | étape 4 |
| `monitor_node/2`, `nodedown` | — | battements de cœur : étape 2 |
| `register/2`, `whereis/1` | `Vat named:` (présentations du parent), `Smalltalk at:` | registre par nœud, noms globaux : étape 6 |
| superviseurs (OTP) | — | étape 5 |
| cookie (secret partagé, accès total) | TLS avec épingle du certificat du serveur (`88-net.st`) | authentification mutuelle ; **accès par capacités** (un pair n'a que l'objet qu'on lui offre) : étape 2 |
| chargement du code à distance | sources, `behaviorHash` des classes, historique des classes | code envoyé en sources, vérifié par empreinte : étape 3 |
| distribution testée (`ct_slave`, `peer`) | harnais déterministe : `MemNet` (réseau simulé de `MemFs`), horloge virtuelle | pannes simulées : étape 7 |

Points d'appui :
- **`VatConnection`** (`89-vatlink.st`) ne dépend de son canal que par `id`, `send:`, `drain` (la pompe) et la vie du conteneur (`checkAlive` : `VmWorld primState:`) ; le reste (exportations, imports faibles, questions, pipelining, comptes de libération, relais d'une `FarRef` d'un autre lien) ne sait rien du transport.
- **Transports de messages entiers** (`88-rpc.st`) : `send:`, `receive` (nil à la fin, ne bloque que le lecteur), `close` ; `RpcStreamTransport` sur une socket ou les tubes d'un programme (trames de `Framing`, longueur bornée), `RpcMemoryTransport pair` pour les tests.
- **Sockets** (`88-net.st`) : TCP en clair ou TLS, jamais bloquantes pour la VM ; sous le harnais, `MemNet` (déterministe) : deux nœuds se parlent dans une même VM.
- **E strict** : un tour d'un vat ne bloque jamais ; un service d'un nœud qui doit attendre (évaluation dans une VM enfant) rend une promesse et fait le travail dans un processus à lui.
- **Sécurité** : CapTP ne donne que ce qui est offert ou exporté, un numéro forgé ne désigne rien ; une VM lancée pour un pair peut être scellée et bornée (instructions, mémoire Lisp, nombre de VM).

Différence voulue avec Erlang : pas de pid global ni d'accès total au nœud d'en face. Un nœud offre à chaque pair un objet (son service), et tout le reste passe par les références obtenues de lui.

### Étape 1 : CapTP par un transport de flux

- **`VatTransportChannel`** (`st/kernel/89-vatnode.st`, nouvelle catégorie Distribution) : le canal d'une `VatConnection` sur un transport de messages entiers de `88-rpc.st` (`RpcStreamTransport` sur une socket : trames de `Framing` ; `RpcMemoryTransport pair` pour les tests). `offer:` (l'objet d'amorce donné à l'autre bout, rien par défaut), `remoteRoot` (`FarRef` vers celui de l'autre bout), `close`. Numéro négatif : ni le parent (0) ni un enfant de la VM, donc pas de passage direct entre frères (`#h`) : une `FarRef` d'un autre lien passe par relais. Un seul processus (`vat transport N`) lit le transport et remet chaque message dans l'ordre d'arrivée (la pompe de `VatConnection` n'est pas lancée) ; premier octet `$V` : CapTP, les autres sont réservés au canal (nœuds, étape 2 : `controlHandler:`). Fin du transport (pair fermé, trame invalide ou trop grande, `close`) : questions et références rompues (`VatGone`).
- **`VatConnection`** : `checkAlive` demande au canal (`isGone` : conteneur fini, transport fermé) au lieu de l'état de la VM enfant ; un envoi refusé par le transport (message plus grand que `Framing limit`) rompt la promesse de la question et la retire (avant : l'erreur remontait à l'appelant et la question restait en attente pour toujours).
- Test : `tests/stl/89-vatnode.st` (en mémoire et par une socket de `MemNet` : envois, valeurs copiées, objet local qui revient identique, objet exporté par l'autre bout, pipelining, appel en retour, erreur lointaine, rien d'offert, messages illisibles ignorés, fermeture qui rompt questions et références ; trame de longueur invalide qui ferme le canal ; message trop grand refusé sans couper le lien). Les tests des vats (`88-vat`, `89-vat*`) passent tels quels. Le décodage des messages est celui de Wire (cible de fuzz `wire`), les trames celles du RPC.

### Étape 2 : nœuds

- **`Node`** (`89-vatnode.st`) : `Node named:`, `service:` (l'objet offert à chaque pair, ou un bloc `[:peer | objet]` : un objet par pair, qui peut dépendre de son nom ; rien par défaut), `secret:`, `listenOn:` / `listenOn:host:options:` (TLS : `'tls cert=… key=…'`) → `NodeServer` (un processus accepte, chaque connexion fait sa poignée de main dans un processus à elle ; `refusedCount`), `connect:` / `connect:options:` (`'tls pin=…'`) → `NodePeer` une fois la poignée de main faite, `NodeError` sinon ; `peers`, `peerNamed:`, `close`. Réglages : `heartbeatMs` (1 000), `timeoutMs` (5 000), `handshakeMs` (10 000).
- **Poignée de main** (messages du canal, premier octet `$H` puis Wire, avant tout message des vats) : `{#hello. 1. nom. aléa. secret?}` ; avec un secret (les deux côtés, sinon refus « secret d'un seul côté »), chacun prouve qu'il le connaît par `{#auth. preuve}` = HMAC-SHA-256 du secret sur les deux aléas et l'empreinte de son nom (`Crypto pbkdf2:salt:iterations: 1`, qui vaut HMAC(secret, sel ‖ 0001) : aucune primitive nouvelle), comparée en temps constant ; le secret ne circule jamais ; puis `{#ready}`. Forme inconnue, version, secret faux : `{#refused}` et fermeture ; client muet : coupé après `handshakeMs`.
- **`NodePeer`** : `root` (FarRef vers le service du pair), `remoteName`, `isAlive`, `downReason` (`#closed` : le pair a fermé ou envoyé `{#bye}` ; `#timeout` ; `#local`), `whenDown:` (dans un tour du vat ; tout de suite si c'est déjà fait), `close` (`{#bye}` puis fermeture). **Battements de cœur** : `{#ping}` toutes les `heartbeatMs` ; rien reçu depuis `timeoutMs` (n'importe quel message compte : `VatTransportChannel>>lastHeard`) → le pair est perdu, ses références rompues. `VatTransportChannel` gagne `endHandler:` (fin du transport) et `lastHeard`.
- **Capacités plutôt que cookie** : un pair n'obtient que le service offert et ce qu'il en reçoit ; le secret ne sert qu'à refuser les inconnus. Cliquet `#serviceMethods` 767 → 768 : `Node>>connect:options:` (la connexion réseau d'un nœud, par `Socket`).
- Test : `tests/stl/89-node.st` (sous `MemNet` et l'horloge virtuelle : connexion et service, rien d'offert d'un côté, fermeture vue des deux côtés et rappels, service par pair, secret juste / faux / d'un seul côté, connexion refusée, client muet coupé et client qui envoie n'importe quoi refusé sans arrêter le serveur, pair muet tenu pour mort par les battements de cœur, TLS).

### Étape 3 : VM lancées à distance

- **`NodeService`** (`89-vatnode.st`) : le service qu'un nœud offre pour qu'un pair y lance des VM (`node service: [:peer | NodeService forPeer: peer]` : un service par pair, dont les VM sont tuées quand il est perdu). `spawn` / `spawnWithCode:` rendent une promesse (copie et chargement dans un processus à part : un tour ne bloque jamais) d'un **`RemoteVm`**, que le pair ne voit que par une FarRef : `evaluate:` (promesse ; erreur de la VM → `RemoteError`), `root` (FarRef vers l'objet d'amorce de la VM, jointe par relais à travers le nœud : `vm root ping`), `kill`, `state`, `isAlive`, `deathReason`, `output`, `codeReport`.
- **Chaque VM est une copie du modèle des conteneurs** (`VmWorld makeTemplate`, à faire au démarrage du nœud, avant toute donnée de la session : une copie de l'hôte emporterait ses secrets et ses objets), **scellée**, sans conteneur à l'intérieur (`maxVms: 0` : le scellé ne retire pas `VM_SPAWN`), bornée (`timeLimitMs` 10 s par évaluation, `lispQuota` 64 Mo, `maxVms` 4 par service). `factory:` pour une autre fabrique.
- **Code** : `aPeer spawnWith: {classes}` envoie `{nom. classHash. localHash. source}` (superclasses d'abord, `fileOutString`) ; le service compare avec les empreintes de la VM (`VmWorld>>codeHashesOf:`), ne charge que les classes dont la définition propre diffère, puis vérifie (`#same`, `#sameCode`, `#sent`, `#failed`), avant de sceller.
- Test : `tests/stl/89-node-spawn.st` (évaluation, valeurs copiées, scellée sans conteneur, amorce par relais, erreurs d'exécution et de compilation, source qui n'est pas une chaîne, code `#sent` / `#same` puis exécuté, VM lancée avant le changement qui garde l'ancienne méthode, borne du nombre de VM, VM tuée, VM tuées quand le pair se ferme).

### Étape 4 : moniteurs et liens

- **`VmMonitor on: vm do: [:raison | …]`** (`89-vatnode.st`) : une VM locale (`VmWorld`) ou lancée chez un pair (FarRef vers un `RemoteVm`) ; le bloc est appelé une fois, dans un tour du vat ; `cancel`. Raison : celle de la VM (`deathReason` : `'tas plein'`, `'temps dépassé'`…, `'détruit'` quand elle a été tuée) ou `#nodedown` quand le lien avec le nœud qui la porte est perdu (ce nœud la tue de son côté). Une VM déjà morte : tout de suite. Côté nœud, `RemoteVm>>monitor:` reçoit un rappel exporté (`VmDownCallback`) et lui envoie `vmDown:` ; la mort d'une VM locale se voit par la rupture de son lien CapTP (`VmWorld>>root whenBroken:` : le vecteur des jobs réveille la pompe à la fin d'un enfant).
- **`VmLink link: a with: b`** : la mort de l'un tue l'autre (Erlang `link`) ; `trapExit: [:morte :raison | …]` prévient au lieu de tuer ; `unlink`. Un lien ne sert qu'une fois (après une mort, les deux moniteurs sont annulés).
- Pas de lien de processus à processus : l'unité qu'on lance et contrôle d'un nœud à l'autre est la VM (un processus Smalltalk qui doit mourir avec elle y vit).
- Test : `tests/stl/89-node-links.st` (VM distante tuée, morte par erreur fatale, déjà morte, VM locale, lien dans les deux sens, `trapExit`, lien annulé, nœud perdu : `#nodedown` et VM locale liée tuée).

### Étape 5 : superviseurs

- **`Supervisor strategy: #oneForOne | #oneForAll | #restForOne maxRestarts: n inMs: ms`** (`89-vatnode.st`) : `child:start:` (`#permanent`) / `child:start:restart:` (`#transient` : relancé sauf fin `#normal` ; `#temporary` : jamais), `start`, `childAt:`, `children`, `restartCount`, `stop` (enfants arrêtés dans l'ordre inverse, fin `#normal`), `kill`, `whenDead:`, `state`, `deathReason`. Le bloc de lancement rend une VM (`VmWorld`, FarRef vers un `RemoteVm`, `Supervisor`) ou une promesse d'une VM (`p root spawn`) ; une erreur ou une promesse rompue au lancement compte comme une mort. Plus de `maxRestarts` relances dans la fenêtre : le superviseur arrête ses enfants et meurt (`#shutdown`), ce que voit son propre superviseur (arbres de supervision : un `Supervisor` répond à `whenDead:` et `kill`, `VmMonitor` le surveille comme une VM).
- Chaque enfant a un numéro de génération : un événement d'une génération passée (mort d'une VM qu'on vient d'arrêter, promesse de lancement arrivée après un arrêt) est ignoré, et une VM arrivée trop tard est tuée. Tout se passe dans des tours du vat (rappels des moniteurs et des promesses).
- `VmMonitor` surveille aussi tout objet local qui répond à `whenDead:` (sans nommer `VmWorld` : cliquet `#serviceMethods` inchangé).
- Test : `tests/stl/89-node-supervisor.st` (un pour un sur des VM distantes, tous pour un et le reste pour un sur des VM locales, temporaire et transitoire, échec au lancement et intensité dépassée, sous-superviseur relancé par son parent, arrêt).

### Étape 6 : noms

- **`NodeRegistry`** (`89-vatnode.st`, `Node>>registry`) : `register:as:` (nom déjà pris : `NodeError`), `unregister:`, `whereis:` (chaîne ou symbole), `names`. Comme en Erlang, une VM nommée (ou une FarRef, ou un superviseur : tout ce que `VmMonitor` sait surveiller) perd son nom à sa mort ou quand le lien avec son nœud est perdu ; un objet ordinaire garde le sien jusqu'à `unregister:`.
- **Publication** : les noms d'un nœud sont visibles des pairs à qui il offre un `NodeService` (`whereis:`, `names` ; `forPeer:` lui donne le nœud, `node:` sinon). Un pair à qui on offre autre chose ne les voit pas : le registre reste une capacité.
- **Recherche globale simple** : `Node>>globalWhereis:` (promesse) cherche d'abord ici, puis chez chaque pair dans l'ordre ; un pair dont le service ne répond pas à `whereis:` est passé ; nil si personne ne connaît le nom. Pas de registre global partagé ni de résolution de conflits (`global` d'Erlang) : à reprendre si le besoin vient.
- Test : `tests/stl/89-node-names.st`.

### Étape 7 : réseau simulé

- **`SimNetwork`** (`89-vatnode.st`) : des liaisons entre nœuds d'une même VM, sans socket, pour tester les pannes de façon reproductible sous l'horloge virtuelle des harnais. `connect: a to: b` (poignée de main des deux côtés, le `NodePeer` de `a`), `delay:between:and:` (ms, chaque sens), `partition:from:` / `heal:with:`, `reset:with:`, `log` (`{#send. de. vers. sorte}` — `#hello`, `#ready`, `#ping`, `#bye` pour le canal, `#d`, `#r`, `#f`, `#rel`… pour CapTP — et `#close`, `#partition`, `#heal`, `#reset`).
- **Modèle de pannes de TCP** : un seul facteur par sens (`SimTransport`) livre dans l'ordre, à l'heure ; une coupure **retient** les messages (comme des retransmissions) et les livre à la réparation, et si elle dure plus que `timeoutMs` les battements de cœur tiennent le pair pour mort **des deux côtés** (`#timeout`) ; la fermeture d'un côté (FIN) suit la même file, donc attend aussi la fin d'une coupure ; `reset:with:` (RST) termine les deux côtés tout de suite et perd ce qui était en route. Ni perte ni désordre de messages : TCP les masque, et CapTP compte sur un flux ordonné et fiable.
- **Reproductibilité** : un même scénario donne la même suite d'envois, sauf les libérations (`#rel`), qui partent quand le GC finalise une FarRef. La fermeture de l'autre côté dépend d'une course (son lecteur traite `{#bye}` avant ou après l'arrivée de la fin) : elle n'est pas toujours journalisée, et les tests comparent les envois et attendent l'événement (pair perdu) au lieu d'une durée fixe. Vérifié aussi sous `STL_COMPILER=smalltalk`, `ST_JIT_THRESHOLD=1` et les variantes du GC.
- Test : `tests/stl/89-node-sim.st` (retard : aller-retour d'au moins 400 ms et ordre gardé ; coupure courte : message retenu puis livré, pair vivant ; coupure longue : `#timeout` des deux côtés en 1 000 à 1 600 ms ; réinitialisation : `#closed` des deux côtés ; scénario rejoué : même suite de messages).

### Étape 8 : la page comme nœud

- **Rendez-vous** : une page ne peut pas écouter ; deux pages se rejoignent par une salle. Adresse `rendezvous:SALLE` (1 à 128 octets) de `NET_CONNECT` : dans la page, la WebSocket du relais (`wasm/relay.mjs`, `to=rendezvous:SALLE` : la première WebSocket d'une salle attend, la deuxième la rejoint, chacune reçoit `{"fingerprint": ""}` puis les octets de l'autre ; la salle est ensuite libre ; au plus 1 000 salles en attente ; une salle vide ou trop longue est refusée ; la fin de l'une ferme l'autre) ; dans `MemNet` (harnais), la même chose en mémoire (`connect_rendezvous`, salle libérée quand celle qui attend se ferme) ; dans le vrai réseau natif, refusée (« only through the relay of a web page »). Pas d'op nouvelle : une forme d'adresse.
- **`Node>>rendezvous:`** / `rendezvous:timeoutMs:` (60 s par défaut) : la poignée de main des nœuds est symétrique, rien d'autre à faire ; une salle se devine, d'où le secret conseillé. `Node>>connect:options:timeoutMs:`.
- `relay.mjs` : lecture des trames du client sortie dans `readFrames` (commune au relais TCP et au rendez-vous) ; journal : attente, appariement (avec le numéro de l'autre WebSocket et la durée), fermeture.
- Tests : `src/fs.rs` `memfs_rendezvous` (appariement, salles séparées, salle libérée, fin vue de l'autre côté, salles invalides) ; `tests/stl/89-node.st` (rendez-vous avec secret, personne dans la salle : `NodeError` après le délai) ; **`wasm/node-smoke.mjs`** (CI, job `wasm`) : deux VM de la page sous Node, un relais, rendez-vous avec secret (≈ 1,3 s), envois dans les deux sens, fermeture vue de l'autre côté, secret faux refusé des deux côtés ; `net-smoke` passe toujours.
- Le rendez-vous est le premier morceau du futur réflecteur de Croquet (une salle, des participants) ; il ne fait encore que relier deux pages.

### Étape 9 : outil et guide

- **Application « Nœuds »** (`st/kernel/99-nodetool.st`, `NodeTool`, catégorie Conteneurs, une seule instance) : les nœuds de la VM (d'après le tas) | description du nœud choisi (`NodeReport` : secret, battements et délai, écoutes et poignées de main refusées, pairs vivants ou perdus avec la raison et l'adresse, noms publiés) ; `c` connecter à une adresse, `r` rendez-vous dans une salle, `e` écouter sur un port (la connexion et la poignée de main se font dans un calcul : `ToolJob`, le bureau ne bloque pas), `f` fermer un pair par son nom, `x` tout fermer (confirmation), `g` relire, `?` aide. Test `tests/stl/99-nodetool.st`.
- Guide **`docs/distribution.md`** ; `AGENTS.md` : la ligne du thème et la règle des nœuds (service offert seulement, promesses dans un service, modèle des conteneurs avant toute donnée) ; `docs/web.md` : le rendez-vous.

**Le plan des nœuds est terminé** (étapes 0 à 9). Suite prévue : les VM répliquées à la Croquet (déterminisme mesuré, mathématiques identiques bit à bit, conteneur répliqué, réflecteur qui ordonne les entrées d'une salle), qui reprendront le transport, les salles du relais, l'envoi d'instantanés et la détection des pannes.

## Outils réseau (épique #149)

### Étape 0 (#140) : notifications, compteurs, inventaire (2026-12-28)
- **Inventaire de l'existant.** Avant cette étape, les outils pouvaient déjà lire :
  - `Node` (`peers`, `servers`, `registry`, battements) et `NodePeer` (`isAlive`, `downReason`, `channel lastHeard`) ;
  - `Supervisor` (`state`, `restartCount`, `children`, `childAt:`) ;
  - `ReplicatedSession` (`digests`, `divergences`, `lastError`, `state`) ;
  - `Reflector` (`rooms`, `roomNamed:`, `refusedCount`) ;
  - `SimNetwork` (`log`).
- **Notifications.** `NetWatch` (`st/kernel/89-netwatch.st`) garde un tableau de `WeakRef` vers les abonnés, remplacé en entier à chaque changement et lu sans verrou. `notify:source:detail:` rend la main tout de suite quand il n'y a aucun abonné. Les erreurs d'un abonné sont avalées.
  - Événements : `#peerUp` et `#peerDown` (`NodePeer>>start` et `down:`), `#childRestarted`, `#childDied` et `#supervisorDied` (`Supervisor`), `#divergence` (`ReplicatedSession>>compare:at:from:`).
- **Compteurs.**
  - `VatTransportChannel` compte les messages et les octets dans chaque sens, lus par `NodePeer>>stats`, avec les questions CapTP en attente (`pendingQuestions`).
  - `Supervisor>>history` garde les 32 derniers événements datés avec leur cause : relancé, non relancé, arrêté, lancé, intensité dépassée.
  - `ReflectorRoom` compte ses entrées, leurs octets et ses envois directs, jamais leur contenu.
  - `ReplicatedSession>>replicaAgeMs` donne l'âge de la réplique.
- **Pilotage des superviseurs.** `restartChild:` relance un enfant à la main, hors de l'intensité. `terminateChild:` l'arrête sans relance. `addChild:start:restart:` ajoute un enfant et le lance si le superviseur tourne. `childSpecs`, `strategy`, `maxRestarts` et `periodMs` exposent la configuration.
- **Réseau simulé.** `SimNetwork>>links` donne les liaisons et leur état.
- **Coût.** Les bancs ne passent pas par le réseau. Sur les chemins des nœuds, il ne s'ajoute que deux additions par message et un test sur `nil` par changement.
- **Test.** `tests/stl/89-netwatch.st` couvre :
  - l'abonnement, oublié une fois l'abonné collecté ;
  - `#peerUp` et `#peerDown` sur le réseau simulé, et les compteurs d'un envoi lointain ;
  - l'historique et les actions d'un superviseur jusqu'au dépassement d'intensité ;
  - les compteurs d'une salle du réflecteur.

### Étape 1 (#141) : arbres de supervision (2026-12-28)
- **Application « Superviseurs ».** `st/kernel/99-supervisortool.st` définit `SupervisorTool` et `SupervisorItem` (catégorie Distribution, une seule instance).
  - Racines : les superviseurs du tas qui ne sont l'enfant d'aucun autre. Un enfant superviseur porte les siens.
  - Volet de détail : stratégie, intensité, état, cause de la fin, relances comptées et 32 derniers événements datés.
  - Actions `r t n s i l ?`. Un nouvel enfant s'évalue par `ToolEval evaluate:for:live:` : une erreur devient un message, pas le débogueur, et l'outil ne nomme pas `Compiler`, qui est un service compté par le cliquet `#serviceMethods`.
  - Abonnement à `NetWatch` : `#childRestarted`, `#childDied` et `#supervisorDied` font relire l'arbre par `post:`, dans le processus de l'application. Il est retiré à la fermeture de la fenêtre.
  - Les superviseurs d'un pair ne sont pas montrés. Ils ne se lisent que par des envois lointains, ce qui relève de l'outil des pairs (#144).
- **`Tree` pour des données vivantes** (demande de l'utilisateur : « un composant arbre générique »). Le `Tree` des composants avancés existait déjà, mais perdait son état dès que les nœuds étaient recréés. Je l'ai étendu plutôt que d'en écrire un second :
  - `keyBlock:` : dépliage et nœud courant suivent une clé comparée par `=`. Sans `keyBlock:`, une `IdentityKey` garde le comportement d'avant, par identité.
  - `roots:` : nouvelles racines, avec l'état gardé et sans émettre `#highlighted`.
  - `attrBlock:` : attribut d'un nœud ; la sélection reste prioritaire.
  - `selectNode:` / `selectKey:`, `expandAll`, `expandToDepth:`, `expandedKeys`.
  - Police de l'interface à l'écran natif (`c ui:`).
- **`SupervisorChild>>starts`.** La génération ne sert pas à compter les lancements : elle avance aussi à chaque arrêt, pour ignorer les morts périmées. Un compteur à part sert donc à « relancé n fois ».
- **`NetWatch`.** Les abonnés et leur verrou sont rangés dans un seul objet, `NetWatchHub`, partagé et jamais réaffecté. Le cliquet `#stateClassVariables` passe de 21 à 22 au lieu de relever deux plafonds.
- **Tests.**
  - `tests/stl/92-treelive.st` : nœuds recréés à chaque relecture, état suivi par clé, nœud courant disparu, attributs, dépliage en profondeur, identité sans clé.
  - `tests/stl/99-supervisortool.st` : arbre imbriqué ; un enfant tué apparaît relancé par la notification ; touches `r` et `t` ; enfant ajouté, et source invalide refusée par un message ; intensité dépassée ; rendu de l'arbre en cellules ; désabonnement à la fermeture.

### Étape 4 (#142) : carte des nœuds et pannes à la main (2026-12-28)
- **Application « Carte des nœuds ».** `st/kernel/99-nodemap.st` définit `NodeMapTool`, `NodeMapView` et `NodeMapLink`.
  - Carte en cellules : nœuds sur une ellipse, trait tracé pas à pas avec le caractère de sa pente.
  - Un lien rassemble les pairs vus des deux côtés (gardés après leur perte) et la liaison du réseau simulé.
  - Les actions `c r d f n` appellent `SimNetwork` quand les deux nœuds sont dans la VM.
  - Journal : pannes (`#fault`), pairs vus et perdus, enfants relancés, superviseurs arrêtés, tous reçus par `NetWatch` et notés dans le processus de l'application.
  - Les traits sous l'IHM native (décorations) ne sont pas faits : la carte reste en cellules, comme au terminal.
- **`SimNetwork>>faults`.** Journal daté et borné des pannes injectées, notifié. Le `log` existant garde sa forme : `89-node-sim` compare deux scénarios par lui.
- **Inventaire sans parcours du tas.** Le premier essai relisait `Node allInstances` à chaque relecture de l'outil, chaque seconde et en priorité d'application. Dans le test, le lien `beta — gamma`, jamais coupé, se perdait sur un délai : les battements (100 ms, perte à 500 ms) n'avaient plus le temps de passer.
  - `NetWatch register:` est maintenant appelé à la création (`Node named:`, `Supervisor strategy:…`, `SimNetwork new`, `Reflector new`, `ReplicatedSession>>setClient:`). Il tient l'objet par une `WeakRef`, dont la cellule est rendue quand l'objet est mort.
  - L'inventaire suit donc l'ordre de création : deux tests désignent maintenant leurs objets par identité.
- **Test.** `tests/stl/99-nodemap.st`, avec trois nœuds sur un réseau simulé :
  - liens et carte en cellules ;
  - `c`, puis le pair perdu après `timeoutMs` (`#timeout`), vu par l'outil et noté au journal ;
  - `r` puis `n` : de nouveau vivant ;
  - `d` refuse un retard invalide puis pose 40 ms ;
  - `f` : perdu (`closed`) ;
  - second lien coupé sur la carte (`┄`, le premier `·`) ;
  - désabonnement à la fermeture.

### Étape 5 (#143) : traceur CapTP (2026-12-28)
- **Sonde.** `VatConnection` a une variable de classe `Tracer`, partagée et lue sans envoi de message (cliquet `#writtenClassVariables` de 209 à 210). Les points de sonde :
  - `ask:resolver:`, après l'envoi réussi : `#send`, ou `#pipe` quand la cible est une réponse `{#q. n}` ;
  - `handleDeliver:` : `#recv`. Le traitement du message (`typedPerform:`) se fait sous la cause, dans l'environnement du processus du vat ;
  - `answer:with:` : `#answer` ;
  - `handleResolve:` : `#resolve`.
- **Coût.** Coupée, la sonde coûte un test de `nil` par message ; le seul ajout du chemin chaud est un local `cause` nul. Aucun banc ne passe par CapTP : le job bench de la CI vérifie le reste.
- **`CapTracer`** (`st/kernel/89-captrace.st`).
  - Anneau borné ; entrées `{n. ms. genre. connexion. q. sélecteur. résumé. cause}`.
  - Causes : celle d'un envoi est l'entrée reçue en cours dans le processus (`Process active environment`, pour ne pas nommer `Processor`, un service compté) ; celle d'une réponse est la question correspondante, retrouvée par `(connexion, q)` dans une table bornée.
  - Arguments résumés depuis leur forme déjà codée pour le lien (`String(10)`, `<ref>`…), donc sans aucun message à un objet lointain. Les valeurs ne sont montrées que sur demande.
  - `#up` et `#down` viennent de `NetWatch`. Le nom du pair d'une connexion est retrouvé parmi les pairs des nœuds.
  - Filtres et chaîne de causalité : un message et, de proche en proche, ce dont il est la cause.
- **Application** (`st/kernel/99-captracetool.st`) : diagramme texte, actions `s e p m q c t v r l ?`, relu chaque seconde si de nouvelles entrées sont arrivées (`postQuiet:`). La sonde est retirée à la suspension et à la fermeture.
- **Test.** `tests/stl/99-captrace.st` couvre :
  - un envoi et sa réponse ;
  - un relais `alpha → beta → gamma`, où l'envoi `ping` de beta a pour cause le `forward` reçu, et la chaîne `recv, send, resolve, answer` ;
  - les filtres par sélecteur et par pair, puis l'envoi à une promesse (`#pipe`) ;
  - l'argument montré `String(10)`, puis sa valeur sur demande ;
  - la suspension, sans plus rien noter ; l'anneau de 8 entrées après 20 ajouts ;
  - la sonde retirée à la fermeture.

### Étape 6 (#144) : inspecteur des références lointaines, Workspace sur un pair (2026-12-28)
- **Champs d'inspection.** Ceux de `FarRef` disent le pair (`VatConnection>>peerName`, retrouvé parmi les pairs des nœuds de `NetWatch`), l'état vivant ou perdu, et les questions en attente sur le lien. Ceux de `Promise` disent le pair et le nombre d'attentes (`PromiseState>>waitingCount` : rappels et processus). L'inspecteur les lit sur le cœur, sans envoi lointain.
- **`PeerWorkspace`.** Une ligne est compilée en bloc `[:service | …]` par `ToolEval`, et appliquée à `peer root`. Une promesse est suivie par `then:catch:`, et le résultat passe par `post:`. Avec un pair perdu, rien n'est envoyé. Le Workspace s'ouvre depuis l'outil Nœuds (touche `w`).
- **Superviseurs d'un pair.** Pas d'outil à distance : un pair n'a que le service qu'on lui offre. Un service qui veut les montrer offre ses `Supervisor` dans son protocole, et l'outil Superviseurs (#141) les lit localement.
- **Test.** `tests/stl/99-peerworkspace.st` couvre :
  - une valeur lointaine et du code local ;
  - une promesse rompue chez le pair, et une erreur de syntaxe gardée ici ;
  - l'inspecteur d'une `FarRef` (pair, vivant, aucun envoi : compteur du service inchangé), et celui d'une promesse en attente (pair, question, une attente) puis tenue ;
  - un pair perdu.
