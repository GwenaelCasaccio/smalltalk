# Base objet serveur

La base objet (`ObjectDB`, guide de base dans [journal/odb.md](journal/odb.md)) s'utilise de
deux façons :
- **en fichiers** : chaque processus `st` ouvre le répertoire (`ObjectDB open:`), les écritures
  passent par un verrou de fichier ;
- **en serveur**, à la façon de GemStone :
  - un **coordinateur des commits** (`DbStone`, la « stone ») est seul à écrire le journal ;
  - des **gems** (`DbGem`) font tourner le code à côté des données, chacune dans une VM enfant ;
  - des **clients** légers se connectent par une facette, dans la même VM ou par un nœud.

Ce guide décrit le mode serveur, de l'architecture à la haute disponibilité. Les exemples sont des
programmes testés : `tests/stl/66-db-*.st`.

## Architecture

```
  clients (ObjectDB connect:)          gems (DbGemPool : VM enfants)
           \                                  /
            facettes DbStoneAccess ── DbStone ── journal, points de reprise (répertoire)
                                         │
                                  secours (DbStandby) ── son répertoire
```

- `DbStone on: 'rép'` ouvre la base du répertoire. `stone access` donne une facette pour cette VM.
  `stone serviceFor: pair` sert un pair d'un nœud (`docs/distribution.md`).
- Côté client, `ObjectDB connect: facette` donne une base comme les autres : sessions,
  transactions, stubs, requêtes. Aucun fichier n'est lu ou écrit côté client.
- Un commit se passe en deux temps :
  - le client encode sa trame et l'envoie sans bail, en un aller-retour ;
  - s'il était en retard, il prend le bail, rattrape les commits manquants et renvoie la trame.

  Le coordinateur revérifie chaque version précédente et chaque forme : il ne croit pas le client
  sur parole.
- Une facette ne donne que le protocole, jamais le coordinateur lui-même. Il est décrit en tête
  de `st/kernel/89-dbstone.st`.

## Gems

```smalltalk
VmWorld makeTemplate.                       "avant toute donnée de la session"
pool := DbGemPool on: stone size: 4 warm: '[:db | (db at: #catalogue) size]'.
pool run: '[:db | (db at: #compteur) increment]'.   "dans une transaction, recommencée en cas de conflit"
pool read: '[:db | (db at: #catalogue) size]'.      "sans rien écrire"
```

- Chaque gem est une copie d'un **modèle** déjà connecté et préchauffé (`warm:`), dont le tas
  devient un segment commun. Les objets préchauffés sont décodés une seule fois et partagés sans
  copie.
- Chaque gem a sa session, qui persiste d'une requête à l'autre : ce qu'elle a chargé le reste.
- `timeoutMs:` fixe un délai par requête ; une gem qui le dépasse est remplacée.
- `pool access` est la facette des clients légers. Elle rend des promesses.

## Transactions et concurrence

Les transactions sont celles de la base en fichiers : instantané au début, conflit au commit si un
objet lu-modifié a changé, `transactionRetrying:` pour recommencer.

En plus (`st/kernel/89-dbconcur.st`) :
- **Verrous** : `db readLock:`, `writeLock:`, `exclusiveLock:` et `lockAll:mode:`.
  - Ils sont rendus à la fin de la transaction.
  - Une attente trop longue lève `DbLockTimeout` ; une attente qui fermerait un cycle lève
    `DbDeadlock`.
  - En mode serveur, la table des verrous est tenue par le coordinateur.
- **Objets à conflits réduits** : `DbCounter`, `DbQueue`, `DbBag`, `DbDictionary`.
  - Leurs opérations sont rejouées sur la dernière version quand il y a conflit.
  - Une opération dont la condition ne tient plus laisse le conflit.
- **Notifications et signaux** :
  - `db notifyOn: objet` puis `db nextNotification` (une promesse) ;
  - `db signal: valeur to: idDeSession` puis `db nextSignal`.

## Requêtes et index

```smalltalk
gens := DbIndexedSet of: Person.
gens index: #(address city); index: #(age).
gens select: [:p | p address city = 'Paris'].
gens select: [:p | (p age >= 30) & (p age < 40)].
gens explain: [:p | p age between: 30 and: 39].
```

- Le bloc d'une requête est d'abord évalué une fois sur un témoin, qui relève les chemins et les
  comparaisons.
- Une égalité ou un intervalle sur un chemin indexé est servi par l'index. Sinon, toute la
  collection est parcourue.
- Le bloc réel refiltre toujours ce que l'index a trouvé. Ce bloc ne doit pas avoir d'effet.
- Les index sont des B-arbres de la base, lus à l'instantané de la session.
- `db rebuildIndexes` reconstruit les index ; `ObjectDB verify:` les contrôle.

## GC, rétention, étiquettes

- `stone collectGarbage` rend les objets inatteignables sans bloquer les écrivains.
  - Le marquage se fait sans verrou, à un instantané.
  - Le balayage se fait par lots courts sous le verrou.
- Le même appel nettoie le journal par segments : les dernières versions encore vivantes sont
  relogées, puis le segment est remplacé par une marque.
- Ce qui est gardé :
  - `db retention commits: n` garde les n derniers commits ;
  - `db retention seconds: s` garde les commits plus récents que s secondes ;
  - `db tag: 'nom'` garde la version nommée (fichier `tags`).

## Code dans la base

```smalltalk
db deploy: Facture.          "une version nouvelle par classe changée, par un commit"
db loadCode.                 "classes de la base installées dans cette VM"
stone upgrade.               "instances de formes dépassées réécrites"
```

- Les gems chargent le code changé avant chaque requête : une requête peut nommer une classe qui
  n'existe que dans la base.
- Sans `upgrade`, une instance est migrée quand on la lit (`shapeMigrations`, `docs/history.md`).

## Utilisateurs, droits, audit

```smalltalk
sec := stone enableSecurity.
sec addUser: 'alice' password: '…' groups: #('compta').
sec addPolicy: 'factures' owner: 'alice' readers: #('audit') writers: #('compta') world: #none.
sec user: 'alice' defaultPolicy: 'factures'.
db := ObjectDB connect: (stone accessFor: 'alice' password: '…').
stone auditOf: oid.          "{commit. heure. auteur} de chaque version"
```

- Les mots de passe sont stockés en PBKDF2 salé.
- **Objets et politiques** :
  - un objet sans politique est public ;
  - les objets créés par un utilisateur prennent sa politique par défaut.
- **Vérifications** : le coordinateur vérifie tout ce qu'un client envoie.
  - Une lecture (`record:at:`, `fetch:at:`) est refusée si l'objet n'est pas lisible.
  - `bytesAt:` exige l'oid de la version qu'il lit.
  - Une trame qui écrit un objet sans en avoir le droit est refusée.
  - L'auteur de chaque commit est noté par le coordinateur ; ce que le client écrit dans la méta
    de la trame est remplacé.
- **Connexion** :
  - quand les droits sont actifs, un pair d'un nœud ne reçoit que `DbStoneLogin`, puis se
    connecte par `login:password:` ;
  - `stone access` est l'administrateur.
- **Limites** :
  - en mode fichiers, rien n'est vérifié : qui a les fichiers a tout ;
  - les résumés des commits (oids, emplacements) restent servis à tous les clients.

## Haute disponibilité

```smalltalk
standby := DbStandby on: '/secours' following: stone access.   "ou un pair du groupe replication"
standby start.                   "suit en continu ; standby pull : une fois"
standby db transaction: [ … ].   "lectures à chaud"
stone2 := standby promote.       "le coordinateur est tombé"
client reconnect: stone2 access. "les clients se rattachent"
```

**Le secours** :
- Il copie les trames du coordinateur octet pour octet, au même emplacement : même segment, même
  position.
- À chaque trame, il vérifie la marque, la somme, le numéro de commit qui suit et la position.
- Comme les emplacements sont les mêmes, un client qui a des versions en cache se rattache au
  secours promu sans rien relire.
- Un coordinateur à qui manquent des commits que le client a déjà vus est refusé.
- Il ne doit recevoir aucun commit à lui avant `promote`.
- Il doit repartir d'une copie (`ObjectDB backup:to:` ou un répertoire vide) après :
  - un compactage hors ligne (`compact:`) ;
  - le retrait par le GC d'un segment qu'il n'a pas encore lu.

**Restauration à un instant** :

```smalltalk
ObjectDB restore: '/base' to: '/hier' commit: 1200.
ObjectDB restore: '/base' to: '/v1' tag: 'v1'.
ObjectDB restore: '/base' to: '/midi' time: secondes.
```

- La copie restaurée est une base ordinaire.
- Elle est refusée avant `restorableFrom`, le dernier commit au moment où le GC a rendu un segment.

## Outils

- `stone monitor`, `pool monitor`, `server monitor` rendent un `DbReport` :
  - coordinateur : clients, bail, commits, conflits, verrous ;
  - gems : gems, requêtes ;
  - serveur web : réponses, erreurs.
- Au shell ou au bureau, `odb monitor` montre tout cela pour cette VM.
- Autres commandes : `odb stats:`, `verify:`, `backup:to:`, `browse:` (outil Base du bureau).
- Bancs (temps réel, vrais fichiers) : `bench/realtime/odbgems.st`, `odbquery.st`, `odbgc.st`.

## Applications web servies par les gems

```smalltalk
db deploy: Notes.                      "Notes class >> respond: db method: m path: p body: b"
web := DbWebServer on: pool app: 'Notes'.
web listenOn: 8080.
```

- Chaque requête HTTP est faite par une gem libre.
- La méthode `respond:` de l'application rend `{statut. type. corps}`.
- GET et HEAD sont faits en lecture ; les autres méthodes dans une transaction.
- La requête vient du réseau, donc n'est pas fiable. Les limites suivantes sont imposées avant de
  déranger une gem :
  - en-tête : 16 Ko au plus, 100 lignes au plus ;
  - corps : 1 Mo au plus, par `Content-Length` seulement (pas de chunked) ;
  - délai de lecture (`timeoutMs:`).
- Une erreur de l'application, ou une réponse mal formée, donne 500.
- Le serveur écoute sur 127.0.0.1 : pour l'exposer, passer par un mandataire TLS, or serve HTTPS
  itself: `web listenOn: port host: h config: ((TlsConfig server: id) requireClientCertificate:
  trust)` (TLS in the image, `docs/tls.md`; a client without a trusted certificate is not served).

## Pas encore fait

- **Transparence complète** : `DbStub` deviendra une classe interceptante quand l'épique #259 sera
  là. D'ici là, n'envoyer à un stub que `==`, `dbIsStub`, `identityHash`, `dbStubOid` et
  `dbStubDb`.
- **Bascule automatique** : `promote` est appelé par l'exploitant ou un superviseur.
