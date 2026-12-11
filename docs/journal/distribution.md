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
