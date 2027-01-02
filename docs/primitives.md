# Primitives first class, primitives distantes, FFI distant

Ce guide montre comment tenir une primitive comme un objet, comment intercepter les primitives d'un
processus par un **port**, comment les faire exécuter ailleurs (autre VM, VM enfant, autre `st`),
et comment manipuler les objets d'une bibliothèque native (GTK 4) par l'**assistant du FFI**.
L'historique, les choix et les mesures sont dans [journal/primitives.md](journal/primitives.md).

## Primitives : des objets

Chaque primitive est déclarée une seule fois, dans `st/21-primtable.lisp` (numéro, nom, genre
d'autorité ; voir [explicite.md](explicite.md)). Côté Smalltalk :

```smalltalk
p := Primitive named: #fsSys.
p number. p name. p genre. p genreName. p isAuthority.
p methods.                                   "les méthodes qui la portent"
p value: Fs withArguments: {…}.              "l'appliquer"
p boundTo: aCapability.                      "BoundPrimitive : le droit d'appeler celle-ci seulement"
Primitive authority.                         "les primitives d'autorité (genre > 0)"
```

Appliquer une primitive envoie le message de la méthode qui la porte : mêmes contrôles (refus dans
un vat léger, capacité, conteneur scellé), même repli si elle échoue. Il n'y a aucune primitive de
plus.

## Ports : intercepter les primitives d'un processus

Un processus peut avoir un port. Le runtime lui confie alors chaque primitive d'autorité (genres 1
à 9 : sortie, globales, compilation, processus, tas, appels système, terminal, Lisp, conteneurs),
**même quand le code appelle directement la méthode qui la porte** : rien n'y échappe. Le port
reçoit

```smalltalk
primitiveCall: aPrimitive receiver: r arguments: args
```

et sa réponse devient celle de la primitive. Il peut l'exécuter (`forward:receiver:arguments:`), la
refuser, l'enregistrer, la simuler ou l'envoyer ailleurs. Un port n'ajoute jamais de droits : ce
qu'il fait exécuter passe par les contrôles habituels. Le genre 10 (miroirs de structure, vats) ne
passe jamais par un port.

```smalltalk
Primitive usePort: aPort during: [ … ].      "ce processus et ceux qu'il crée pendant le bloc"
aProcess imposePrimitivePort: aPort.         "un processus neuf : il ne pourra pas le retirer"
Primitive currentPort.                       "nil : aucun"

"doubles pour les tests"
Primitive stub: #fsSys with: [:r :args | -2] during: [ … ].
calls := Primitive record: [ … ].            "#(nom receveur arguments) de chaque appel"
```

Ports prêts à l'emploi : `PrimitivePort` (exécute tout ; à sous-classer), `RecordingPort`,
`StubPort` (`stub:with:`), `FilterPort` (`allowNames:`, `allowGenres:`, `onRefusal:` ; un refus
lève `PrimitiveError` par défaut), `FileAccessPort on: aFileAccess` (les appels système selon une
politique `FileAccess`, refus = -1).

Deux règles à retenir :

- Pendant qu'il répond, le code d'un port n'est pas renvoyé à lui-même : ses propres primitives
  vont au port d'en dessous (ou s'exécutent directement s'il n'y en a pas).
- Un port ne doit donc pas rappeler du code auquel il ne fait pas confiance pendant qu'il répond,
  car ce code aurait les droits du port d'en dessous.

## Appels à distance : RpcChannel

Un canal RPC relie deux bouts sur un transport qui porte des messages entiers. Les messages ont la
forme msgpack-RPC, codés en Wire de base : nil, booléens, entiers, flottants, fractions, chaînes,
symboles, `ByteArray`, `Array`.

```smalltalk
ch := RpcChannel on: aTransport handler: anObject.
ch call: 'méthode' arguments: #(1 2).                  "RpcError si l'autre bout lève"
ch call: 'méthode' arguments: #() timeoutMs: 500.      "RpcTimeout"
ch notify: 'méthode' arguments: #('x').                "sans réponse"
ch close.                                              "appels en attente : RpcDied"
```

Le gestionnaire répond à `rpcRequest:arguments:` (sa réponse est le résultat) et à
`rpcNotification:arguments:`. Chaque requête reçue est traitée dans un processus à elle, ce qui
permet les appels emboîtés dans les deux sens. Les notifications sont traitées dans l'ordre
d'arrivée.

Transports :

| Transport | Construction |
|---|---|
| Deux bouts dans la même VM (tests) | `RpcMemoryTransport pair` |
| Socket TCP ou Unix | `RpcStreamTransport on: (Socket connectToUnix: '/chemin')` |
| Tubes d'un programme | `RpcStreamTransport on: (JobByteStream on: (Job open: argv))` |
| Lien d'une VM enfant (côté enfant) | `RpcVmTransport toParent` |

Les trames de `Framing` font au plus 256 Kio.

The text of `RpcDied` tells how the channel ended: end of stream, invalid frame or message (with the
text of the `WireError`), failed read or write. For a program it adds its state or exit status and the
end of its stderr (at most 1,000 characters, printable ASCII on one line). `summary` is the text without
that report: it is the only part sent to another peer. A channel closed on this side reports nothing.

## Primitives distantes

`RemotePort` est un port qui envoie à l'autre bout d'un canal les primitives qui touchent le monde
extérieur :

- la sortie, par notification, sans attendre ;
- les appels système des fichiers et de l'environnement (`RemotePort fileOps`) ;
- le terminal.

Tout le reste (réseau, horloge, et tout ce qui agit sur cette VM) s'exécute ici. La capacité passée
en dernier argument reste ici : si elle ne permet plus les appels système, l'appel est refusé
localement. Les numéros rendus par le serveur (fichiers ouverts…) sont les siens, et les opérations
qui les utilisent y retournent.

```smalltalk
"client"
port := RemotePort on: (RpcStreamTransport on: (Socket connectToUnix: '/run/prims.sock')).
Primitive usePort: port during: [Fs write: '/box/a.txt' with: 'bonjour'].

"serveur : exécute sous une politique, qui est un port"
PrimitiveServer on: aTransport policy: (FileAccessPort on: aFileAccess).
PrimitiveServer acceptOn: aServerSocket policy: aPort.   "un serveur par connexion"
```

### Conteneurs confinés

`VmWorld>>confineFiles: aPort` sert les fichiers d'un conteneur depuis son parent, sous la
politique `aPort`. Dans l'enfant, un `RemotePort` est imposé à un processus neuf, qui reprend le
service : tout ce qui tourne ensuite en hérite, et rien ne peut le retirer. Dans l'enfant :

- les appels système non servis sont refusés, sauf ceux qui sont propres à la VM ;
- un conteneur imbriqué est impossible.

Le confinement est gardé par `reset` et par les copies du conteneur.

Le lien avec l'enfant ne porte qu'un canal RPC. Pour y faire passer un autre protocole, donner un
pair au serveur des fichiers (`w fileServer peer: unObjet`) et au port de l'enfant
(`Primitive currentPort peer: unObjet`) : chacun passe à son pair les requêtes, les notifications
et la fermeture du canal qui ne sont pas les siennes. C'est ainsi que parle une application dans
sa VM (`93-remoteapp.st`). `FileAccessPort>>outputTo: aBlock` envoie la sortie de l'enfant au bloc
au lieu de l'écrire ici.

```smalltalk
acc := FileAccess new.
acc addRoot: '/box' writable: true.
w := VmWorld new.
w confineFiles: (FileAccessPort on: acc).
w isConfined.                                          "true"
w evaluate: 'Fs read: ''/box/a.txt'''.                 "servi par le parent"
w evaluate: 'Fs read: ''/secret.txt'''.                "refusé"
```

## FFI distant

Les objets d'une bibliothèque native vivent dans un autre processus Unix, l'assistant `st-ffi`
(C, GObject Introspection). La VM les manipule par des handles. Une erreur, un plantage ou une fuite
de l'assistant ne touche pas la VM : ses appels lèvent `FfiError`, ou `RpcDied` s'il est mort.

### Construire l'assistant

`ffi/` est hors de cargo. Il faut GLib 2.80 ou plus récent, avec `girepository-2.0` ; sous Debian
et Ubuntu, `libgirepository-2.0-dev`, plus `gir1.2-gtk-4.0` pour GTK.

```sh
make -C ffi                     # ffi/st-ffi
ffi/test.sh                     # codec contre la VM, protocole sur Gio et GObject
FFI_GTK=1 ffi/test.sh           # aussi GTK 4 (un écran ; xvfb-run -a sinon)
FFI_FUZZ_SECONDS=60 ffi/test.sh # aussi le fuzz du décodeur (clang, libFuzzer)
```

Sans les paquets de développement, passer `make GI_CFLAGS='-I…' GI_LIBS='…'`. L'assistant ne sert
qu'un client, par ses tubes. Sa sortie standard ne porte que des trames ; les messages vont sur
l'erreur standard.

### Utilisation

```smalltalk
ffi := FfiSession on: (RpcStreamTransport on: (JobByteStream on: (Job open: #('ffi/st-ffi')))).
ffi require: 'Gtk' version: '4.0'.
ffi call: 'Gtk' method: 'init' arguments: #().

win := (ffi type: 'Gtk.Window') new.               "constructeur gtk_window_new"
win := ffi new: 'Gtk.Window' props: {'title' -> 'Bonjour'}.
win setTitle: 'Bonjour'.                           "set_title : premier mot-clé, en snake_case"
win setDefaultSize: 400 height: 300.               "les mots-clés suivants ne servent qu'à lire"
win call: 'set_default_size' with: 400 with: 300.  "nom explicite"
win get: 'title'.   win set: 'title' to: 'x'.      "propriétés"
c := button on: 'clicked' do: [:b | …].            "le bloc reçoit l'émetteur puis les arguments"
button disconnect: c.
button emit: 'clicked'.                            "signal émis par l'assistant"
(ffi type: 'Gtk.Window') describe.                 "{parent. méthodes. propriétés. signaux}"
ffi release: win.                                  "facultatif : rendu quand le mandataire meurt"
ffi close.
```

Valeurs échangées :

- Un objet natif devient un `FfiObject` ; le même objet rend toujours le même mandataire.
- Les entiers, les flottants, les booléens, les chaînes, les énumérations (des entiers) et les
  listes d'objets se convertissent selon le type déclaré par l'introspection.
- Avec des arguments de sortie, le résultat est `{retour. sortie…}`.
- Un argument `nil` vaut NULL là où l'introspection le permet.

Signaux :

- La réponse du bloc est la valeur du signal pour la bibliothèque : `close-request` qui rend `true`
  garde la fenêtre.
- Un bloc peut appeler l'assistant pendant le signal.

Une fenêtre présentée (`present`) vit dans la boucle de GLib de l'assistant et répond aux clics
pendant que la VM fait autre chose. Exemple complet : `ffi/examples/compteur.st`.

Pas encore faits :

- rappels en argument (passer par un signal) ;
- tableaux en argument ;
- arguments entrée-sortie ;
- structures (elles valent `nil`) ;
- appels de fonctions C sans introspection.

### Tests sans l'assistant

`tests/sunit/ffi.st` contient un assistant simulé en Smalltalk, `FfiSimulator`, qui parle le même
protocole sur un `RpcMemoryTransport`. Il est déterministe et sert dans le harnais. Le protocole est
documenté en tête de `st/kernel/88-ffi.st` (version 1).
