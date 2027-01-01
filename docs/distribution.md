# Distribution : nœuds, VM à distance, supervision

Plusieurs `st` (ou pages web) se lancent et se contrôlent des VM les uns chez les autres, comme
les nœuds d'Erlang. Les messages sont ceux des vats (CapTP : `FarRef`, promesses, pipelining,
erreurs lointaines, voir `docs/vats.md`), transportés par TCP, TLS ou le relais de la page. Le
code est dans `st/kernel/89-vatnode.st` (et `99-nodetool.st` pour l'outil) ; l'historique et
les détails sont dans [journal/distribution.md](journal/distribution.md).

**Différence avec Erlang** : pas d'accès total au nœud d'en face. Un nœud offre à chaque pair un
objet (son *service*) ; un pair n'a que cet objet et ce qu'il en obtient. Le secret partagé ne
sert qu'à refuser les inconnus.

## Nœuds

```smalltalk
"au démarrage d'un nœud qui lancera des VM pour ses pairs : le modèle, avant toute donnée"
VmWorld makeTemplate.

beta := Node named: 'beta'.
beta secret: 'sésame'.                                  "facultatif, les deux côtés ou aucun"
beta service: [:peer | NodeService forPeer: peer].      "ou un objet, le même pour tous"
beta listenOn: 7000.                                    "listenOn:host:options: 'tls cert=… key=…'"

alpha := (Node named: 'alpha') secret: 'sésame'; yourself.
p := alpha connect: 'machine:7000'.                     "connect:options: 'tls pin=EMPREINTE'"
p remoteName.                                           "'beta'"
(p root names) wait.                                    "envoi lointain : une promesse"
p whenDown: [:raison | Transcript showCr: raison printString].
p close.
```

- `Node` : `named:`, `service:` (objet, ou bloc `[:peer | objet]`), `secret:`, `listenOn:`,
  `connect:`, `rendezvous:` (page web), `peers`, `peerNamed:`, `close` ; réglages
  `heartbeatMs:` (1 000), `timeoutMs:` (5 000), `handshakeMs:` (10 000).
- `NodePeer` : `root` (FarRef vers le service du pair), `remoteName`, `isAlive`, `downReason`
  (`#closed`, `#timeout`, `#local`), `whenDown:`, `close`, `spawnWith:`.
- Poignée de main : version, nom, preuve du secret (HMAC-SHA-256 sur deux aléas : le secret ne
  circule pas). Puis battements de cœur : rien reçu pendant `timeoutMs`, le pair est tenu pour
  mort et ses références sont rompues (`VatGone`).
- En TLS, le client épingle l'empreinte du certificat du serveur (`Crypto newCertificateIn:hosts:`
  pour en faire un, `Socket` pour l'empreinte). (The chat now trusts the server's key on first use
  through `TlsKnownHosts`, see `docs/tls.md`.)
- Mutual TLS with identities (`docs/tls.md`): `beta listenOn: 7000 host: h config: ((TlsConfig
  server: idB) requireClientCertificate: trust)` and `alpha connect: 'machine:7000' config:
  ((TlsConfig client: 'machine' trust: trust) identity: idA)`; both agree on `st-captp/1`, and
  `peer peerSpki` names the other end's key. A peer refused by TLS counts in `refusedCount`.

## VM lancées à distance

Avec un `NodeService`, un pair lance des VM chez le nœud :

```smalltalk
vm := p root spawn wait.                       "FarRef vers un RemoteVm"
(vm evaluate: '3 + 4') wait.                   "7"
vm root ping wait.                             "objet d'amorce de la VM, joint à travers le nœud"
vm := (p spawnWith: {MaClasse}) wait.          "le code part en sources s'il diffère"
vm codeReport wait.                            "(('MaClasse' #sent ))"
vm kill.
```

Chaque VM est une copie du **modèle** des conteneurs, **scellée** (ni fichiers, ni réseau, ni
conteneurs) et bornée : `NodeService new maxVms: 4; timeLimitMs: 10000; lispQuota: 64 * 1024 *
1024`. Faire le modèle (`VmWorld makeTemplate`) au démarrage, avant de poser le secret ou de charger
des données : une copie de l'hôte les emporterait. Le code envoyé n'est chargé que si sa définition
diffère (`localHash`), puis vérifié (`#same`, `#sameCode`, `#sent`, `#failed`). Avec `forPeer:`,
les VM d'un pair meurent avec lui.

## Moniteurs, liens, superviseurs

```smalltalk
VmMonitor on: vm do: [:raison | …].            "une fois ; 'détruit', 'tas plein'… ou #nodedown"
VmLink link: vm with: autre.                   "la mort de l'une tue l'autre"
VmLink link: vm with: autre trapExit: [:morte :raison | …].

sup := Supervisor strategy: #oneForOne maxRestarts: 3 inMs: 5000.
sup child: #calcul start: [p root spawn].                      "#permanent"
sup child: #cache start: [VmWorld fromTemplate] restart: #transient.
sup start.
sup childAt: #calcul.
sup whenDead: [:raison | …].                   "#shutdown : intensité dépassée ; #normal : stop"
```

Stratégies `#oneForOne`, `#oneForAll`, `#restForOne` ; un `Supervisor` peut être l'enfant d'un
autre (arbres). Tout se passe dans des tours du vat : un rappel ne doit pas attendre (`wait`).

## Noms

```smalltalk
beta register: unObjet as: 'compteur'.         "une VM nommée perd son nom à sa mort"
(p root whereis: 'compteur') wait.             "publié aux pairs qui ont un NodeService"
(alpha globalWhereis: 'compteur') wait.        "ici, puis chez chaque pair"
```

## Pages web

Une page ne peut pas écouter : deux pages se rejoignent dans une **salle** du relais
(`wasm/relay.mjs`) :

```smalltalk
n := (Node named: 'page-a') secret: 'sésame'; yourself.
p := n rendezvous: 'salle'.                    "attend l'autre page (60 s)"
```

Le relais voit les octets et une salle se devine : poser un secret. Une page peut aussi se
connecter à un nœud natif (`connect: 'hôte:port'`, destination permise par le relais).

## Tester sans réseau

Sous le harnais (`MemFs` : réseau simulé, horloge virtuelle), deux nœuds d'une même VM se parlent
par des sockets simulées. Pour les pannes, `SimNetwork` :

```smalltalk
net := SimNetwork new.
p := net connect: alpha to: beta.
net delay: 200 between: alpha and: beta.       "ms, chaque sens"
net partition: alpha from: beta.               "les messages attendent ; au-delà de timeoutMs : #timeout"
net heal: alpha with: beta.
net reset: alpha with: beta.                   "fin immédiate des deux côtés"
net log.                                       "{#send. de. vers. sorte}…"
```

Pas de perte ni de désordre de messages : TCP les masque, et CapTP compte sur un flux ordonné.

## Outil

Application « Nœuds » (catégorie Conteneurs) : nœuds de la VM, et pour chacun ses écoutes, ses
pairs (vivants ou perdus, et pourquoi) et ses noms ; `c` connecter, `r` rendez-vous, `e` écouter,
`f` fermer un pair, `x` tout fermer, `g` relire, `?` aide.

Application « Superviseurs » (catégorie Conteneurs, `st/kernel/99-supervisortool.st`) :
- **L'arbre.** Il montre les superviseurs de la VM et leurs enfants. Un enfant qui est lui-même un superviseur porte ses propres enfants. Ce qui est mort ou arrêté est en rouge. L'arbre suit les relances et les morts, sans relecture.
- **Le détail.** Pour un superviseur : stratégie, intensité, état, cause de sa fin et derniers événements datés. Pour un enfant : mode de relance, état, nombre de lancements, dernière fin et sa VM.
- **Les touches.**
  - `r` relancer l'enfant, hors de l'intensité ;
  - `t` le terminer sans relance ;
  - `n` lui ajouter un frère (nom, puis expression qui lance sa VM, évaluée à chaque lancement) ;
  - `s` stopper le superviseur ;
  - `i` inspecter la VM de l'enfant ;
  - `l` relire ;
  - `?` aide.
- **Ce qu'il ne montre pas encore.** Les superviseurs d'un pair ne se lisent que par des envois lointains : ils relèvent de l'outil des pairs.

Application « Carte des nœuds » (`st/kernel/99-nodemap.st`) :
- **La carte.** Elle est en cellules : les nœuds de la VM et les pairs qu'ils connaissent, sur une ellipse, avec un trait par lien (`─ │ ╱ ╲` vivant, `┄` coupé, `·` perdu).
- **Le détail du lien choisi.** Son état (perdu, et pourquoi), le dernier message reçu, les messages et octets dans chaque sens, les questions en attente et le retard. Suit un journal : les pannes injectées, et ce qu'elles provoquent (pairs perdus, enfants relancés).
- **Les pannes à la main**, sur le réseau simulé, quand les deux nœuds sont dans la VM :
  - `c` couper (`partition:from:`) ;
  - `r` rétablir ;
  - `d` délai ;
  - `f` fermer (RST) ;
  - `n` nouvelle connexion.

Application « Workspace sur un pair » (`st/kernel/99-peerworkspace.st`, touche `w` de l'outil Nœuds) :
- **Évaluation.** Chaque ligne est évaluée ici comme le corps de `[:service | …]`, appliqué à la `FarRef` du service offert par le pair. Les messages à `service` sont des envois lointains, le reste est du code local. Le pair ne reçoit que des messages à son service.
- **Promesses.** Une promesse est montrée en attente, puis sa valeur ou sa raison, sans que le bureau attende.
- **Inspection.** Ctrl-I inspecte le dernier résultat. L'inspecteur d'une `FarRef` montre le pair, son état (vivant ou perdu) et les questions en attente sur le lien. Celui d'une promesse montre son état, sa question lointaine, le pair et le nombre de rappels et de processus qui l'attendent. Ces champs sont lus sur le cœur du mandataire : rien n'est envoyé par le lien.

Application « Traceur CapTP » (`st/kernel/99-captracetool.st`, traceur `CapTracer` dans `89-captrace.st`) :
- **Le diagramme.** Un diagramme de séquence : une colonne par participant (ici, puis les pairs), une ligne par message.
  - `─▶` envoi lointain, `┄▶` envoi à une promesse avant sa résolution, `◀─` message reçu ;
  - réponse résolue ou rompue ;
  - `●` pair vu, `✕` pair perdu ;
  - `← #n` : la cause, c'est-à-dire le message reçu dont le traitement a fait cet envoi.
- **Les touches.**
  - Filtres : `p` pair, `m` sélecteur, `q` question, `c` chaîne de causalité, `t` tout montrer.
  - `s` suspendre ou reprendre la trace ;
  - `v` montrer les valeurs des arguments : par défaut, seulement leur forme et leur taille, car ils peuvent porter des secrets ;
  - `r` repartir de zéro ;
  - `e` exporter le texte.
- **Le coût.** La trace est un anneau de 512 entrées. La sonde de `VatConnection` (variable de classe `Tracer`) n'est posée que tant que l'outil trace : coupée, elle coûte un test par message.

Composant réutilisable : `Tree` (`st/kernel/92-wxdata.st`) suit des données relues. Avec `keyBlock:`, l'état (dépliage, nœud courant) suit une clé et non l'identité des objets recréés. `roots:` remplace les racines, `attrBlock:` colore un nœud, et `selectNode:`, `expandAll` et `expandToDepth:` complètent l'interface.

## Ce que lisent les outils

Pour écrire un outil ou un script d'observation (`st/kernel/89-netwatch.st`) :

- **Notifications.** `NetWatch subscribe: unObjet` : l'objet reçoit `netEvent:` (un `NetEvent` : `kind`, `source`, `detail`, `time`) pour :
  - `#peerUp`, `#peerDown` (détail : la raison) ;
  - `#childRestarted`, `#childDied` (enfant non relancé), `#supervisorDied` ;
  - `#divergence` (session répliquée : numéro du flot).

  L'abonnement est faible : un outil fermé et collecté est oublié. Sans abonné, la notification ne coûte qu'un test. `netEvent:` est appelé dans le processus qui a vu le changement, parfois sous un verrou : il note, ou poste vers son propre processus, et n'attend jamais.
- **Compteurs.**
  - `NodePeer>>stats` : messages et octets envoyés et reçus, questions CapTP en attente, dernier message reçu.
  - `Supervisor>>history` : `{ms. id. raison. action}`, 32 au plus.
  - `ReflectorRoom>>messageCount`, `byteCount`, `directCount`.
  - `ReplicatedSession>>replicaAgeMs`.
- **Superviseurs pilotés.** `restartChild:` (hors de l'intensité), `terminateChild:`, `addChild:start:restart:` (lancé tout de suite si le superviseur tourne) ; `SupervisorChild>>starts` donne le nombre de lancements.
- **Inventaire.** `NetWatch nodes`, `supervisors`, `sessions`, `reflectors`, `simNetworks` : les objets de la VM, inscrits à leur création et tenus faiblement, sans parcours du tas.
- **Pannes injectées.** `SimNetwork>>faults` : `{ms. #partition|#heal|#delay|#reset. nom. nom. retard}`, 64 au plus, chacune notifiée (`#fault`).
