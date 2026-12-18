# Base objet transactionnelle

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

- **Durabilité et verrous** (base objet, étape 1, `src/fs.rs`, `st/kernel/85-files.st`) : op `FSYNC` 55 (`p1` = fichier : son contenu ; répertoire : ses entrées (créations, renommages, suppressions)), op `FLOCK` 56 (`flock` consultatif **sans attente** : `p1` = fichier (créé s'il manque), `p2` = `ex`/`sh` → n° de verrou ou `-EAGAIN`, `un N` libère ; chaque prise est une ouverture distincte : deux prises dans la même VM se gênent comme deux processus ; `RealFs` garde le fichier ouvert). `MemFs` : modèle d'inodes durables (`ino`, `dnames` = noms fixés par le fsync du répertoire, `dcontent` = contenu fixé par le fsync du fichier ; répertoires durables dès leur création) ; `MemFs::crash(keep)` / programme simulé `memfs-crash N` : ne restent que les noms et contenus synchronisés, plus les `keep` premiers octets d'une suite écrite après (écriture partielle), les verrous tombent, ce qui a survécu devient le contenu sur disque. Smalltalk : `Fs fsync:`, `Fs tryLock:exclusive:` (→ `FileLock` (`release isHeld isExclusive path`) ou nil), `lock:exclusive:timeoutMs:` (essais espacés par `Delay`, FileError 11), `withLock:exclusive:do:`, `Fs simulateCrash: n` (MemFs). Tests : Rust `memfs_crash_keeps_only_synced_data`, `memfs_locks_exclude_like_processes`, `realfs_fsync_and_flock`, `tests/stl/79-fsync-lock.st`.
- **Base objet, schéma et codec** (étape 2, `st/kernel/89-db.st`, entièrement en Smalltalk : version de référence) : `DbSchema` (formes par numéro, tableau dense ; `infoFor: classe` (créée si besoin, nouvelle forme — nouveau numéro, même nom — si les variables ont changé ; vérification rapide par identité du tableau des variables de la classe, `cls-ivars`), `infoAt:`, `add:` (DbError : numéro en double ou invalide), `pending`/`clearPending` (formes à écrire), `asData`/`fromData:` (données simples, transportables par `Wire`)), `DbClassInfo` (numéro, nom, champs enregistrés = variables d'instance moins `Behavior>>dbTransientFieldNames` (relus à nil), format `dbFormat` 0/1/2 ; au décodage, champs rapprochés **par nom** de la classe vivante : disparu ignoré, nouveau = nil ; classe absente ou format changé → DbError). `DbCodec on: schéma` : `encode: objet refs: [:o | oid]` → octets, `decode: octets resolve: [:oid | objet]`, `refresh: objet from: octets resolve:` (sur place ; faux si la classe ou la taille indexée diffère), `classIdOf:`, `refsIn:`. Enregistrement : varint n° de forme, varint taille indexée, valeurs des champs, partie indexée (pointeurs : valeurs ; octets : bruts, copiés par `primReplaceFrom:` ; mots : entiers). Valeurs (double aiguillage `dbPutOn:`, un envoi par valeur) : 0 nil 1 true 2 false 3 entier ≥ 0 4 entier < 0 (varint de -1 - n) 5 caractère 6 symbole 7 référence (oid) 8 classe 9 métaclasse (par nom) 16+k entier 0-239 ; tout autre objet (chaînes comprises) est une référence. `Behavior>>dbStorable` faux pour blocs, contextes, processus, sémaphores, méthodes, `FileLock`, sockets (DbError). Varints : 7 bits, au plus 9 octets (borné à `SmallInteger maxVal`). Banc `bench/dbcodec.st` : ≈ 246 000 instructions (≈ 2,5 ms) par aller-retour d'un objet à 6 champs ou d'un tableau de 8 éléments. Test : `tests/stl/62-db-codec.st`.
- **Base objet, journal** (étape 3, `st/kernel/89-dblog.st`, en Smalltalk ; op `TRUNCATE` 57 (`p2` = taille), `Fs truncate:to:`) : une base = un répertoire, journal en segments `log-000001`… (en-tête `ODBLOG1\n`). Trame : `ODBC`, longueur (4 octets gros-boutiste), contenu, SHA-256 brut du contenu (32 octets) ; contenu : varint n° de commit (1, 2… sans trou), heure (s UTC), formes nouvelles (n°, nom, champs, format), versions (varint oid, commit précédent (0 = nouvel objet), taille, octets du `DbCodec`), méta (chaîne libre). `DbLog open: répertoire` (créé si besoin, puis reprise) ; `append: aDbFrame` (sous le verrou exclusif `lock` ; numéro et heure attribués ; nouveau segment au-delà de `segmentLimit:` (64 Mo) : en-tête + fsync du segment et du répertoire avant la première trame ; fsync du segment : durable au retour ; DbError si le journal a été allongé par un autre processus depuis l'ouverture, ou si le commit dépasse 8 Mo), `framesDo:`, `framesFrom: segment do:`, `bytesOf: aDbLogRecord` (relecture par `READ_AT` : `segment`, `offset` à partir de 0, `size`), `lastCommit`, `segments`, `endSize`, `sync: false` (tests). Reprise : une trame incomplète ou de somme fausse **à la fin du dernier segment** (sans trame valide de numéro supérieur après elle) est une écriture interrompue : segment coupé (TRUNCATE + fsync) ; en-tête déchiré du dernier segment : refait ; ailleurs (segment manquant ou intermédiaire faux, trame valide après une trame fausse, numéros qui se suivent mal, en-tête faux) : DbError « corrupt log », rien n'est modifié. `DbFrame` (`infos records meta commit time segment position size`, `addOid:prev:bytes:`), `DbLogRecord`, `DbWriter`/`DbReader` (varints, chaînes, uint32). Test : `tests/stl/63-db-log.st` (coupure simulée à chaque octet d'une trame non synchronisée : 90 points, reprise puis nouveau commit relu intact ; corruption, segments, en-têtes, deux journaux ouverts). Un `flock` peut échouer un instant pendant qu'un programme est lancé ailleurs dans le processus (copie du descripteur entre fork et exec) : toujours réessayer (`lock:exclusive:timeoutMs:`).
- **Base objet, une session** (étape 4, `st/kernel/89-dbbase.st`, en Smalltalk) : `ObjectDB open: répertoire` relit le journal (formes, dernière version de chaque oid : `DbLogRecord` avec `commit`) puis charge **tout** le graphe atteignable depuis l'oid 1 (objets vides d'abord pour les cycles : `DbCodec>>instantiate:` par un second codec, puis `fill:from:resolve:` ; paresseux à l'étape 6), appelle `dbAfterLoad` (les `Dictionary` se rehachent sur place : hachages d'identité propres à la session), et prend pour état de référence l'**encodage après chargement**. Oid 1 = `DbRoot` (`root`, `root:`) ; `at: at:put: at:ifAbsent: includesKey: removeKey: keys` sur une racine `Dictionary` (créée au premier besoin ; autre racine → DbError). `commit` : tout objet connu est réencodé et comparé à son état de référence (pas de barrière avant l'étape 5) ; les objets nouveaux atteints reçoivent un oid (parcours en largeur, dans l'ordre des oids) ; une trame pour toutes les versions changées (`prev` = commit de la version précédente) ; rend le numéro ou nil (rien de changé, racine vide jamais écrite comprise) ; une erreur (objet non enregistrable, journal) n'écrit ni n'attribue rien (`ifCurtailed:`). `abort` : chaque objet changé reprend son état (`refresh:from:resolve:`, sinon `becomeForward:` d'un objet décodé si la taille a changé), les nouveaux redeviennent ordinaires. `changedObjects`, `isPersistent:`, `oidOf:`, `objectAt:`, `size`, `close`. Le marqueur des cases vides des dictionnaires est une instance d'`EmptySlot` (`40-collection.st`), encodée par la valeur 10. Objets devenus inatteignables : gardés (compactage, étape 11). Test : `tests/stl/64-db-base.st`.
- **Base objet, barrière d'écriture** (étape 5) : bit 6 de la méta (`meta-watched`, `10-object.lisp` ; 4 = copié, 5 = remplacé ; recopié par le GC) = objet surveillé. `barrier!` (inliné) dans `op-h-store-ivar`, le setter rapide (`quick!`) et les primitives 24 `basicAt:put:`, 96 `primReplaceFrom:…`, 145 `instVarAt:put:`, 150 `primFrom:to:put:` : la première écriture efface le bit et note l'objet dans `st-dirty` (Array du tas, racine du GC, `st-dirty-count`) ; liste pleine ou absente → `st-dirty-overflow`. Le déroulement n'est jamais changé (pas d'envoi depuis l'opcode : une primitive appelée par `perform:` ou par une autre ne se rejoue pas proprement) ; tout le reste est en Smalltalk. Prims 213 `Object>>primDbWatch: bool` (rend l'ancien état), 214 `dbIsWatched`, 215 `ObjectDB class>>primTakeDirty` (Array, ou -1 si débordée ; liste vidée), 216 `primDirtyCapacity: n` (rend l'ancienne). `ObjectDB` : objets surveillés après chargement et après chaque commit/abort ; `ObjectDB distributeDirty` répartit la liste entre les bases ouvertes (`openDatabases`, `close` retire) ; `candidates` = objets écrits (tous si débordement : `noteOverflow`) ; commit et abort n'examinent qu'eux (`encodedCount`) ; une écriture de la même valeur est examinée mais rien n'est écrit ; `dirtyCapacity:` (65536 par défaut, posée au premier `open:`). Coût mesuré : < 1 % sur tous les bancs. Les écritures des autres primitives (écran, processus, contextes) ne sont pas vues : objets du runtime, non enregistrables. Test : `tests/stl/65-db-barrier.st`.
- **Base objet, chargement paresseux** (étape 6, `st/kernel/89-dbbase.st`, aucune modification Lisp) : `ObjectDB open:` ne charge que la racine ; une référence vers un objet pas encore chargé est un `DbStub` (`dbStubDb`, `dbStubOid` ; classe **sans superclasse** (`Eval [ DbStub instVarAt: 1 put: nil ]`) : tout message passe par son `doesNotUnderstand:`, sauf `dbIsStub`, `identityHash` (prim 97), `dbPutOn:` (l'encodage ne charge pas) et `==` (identité directe) ; `DbStub class>>dbStorable` faux). Premier message : `ObjectDB>>fault:` charge l'objet et ceux qu'il atteint en largeur (au plus `ObjectDB faultBatch` objets pas encore chargés, 64 par défaut ; les références directes d'un objet dont la classe répond vrai à `dbLoadsReferences` (`Dictionary` : son `dbAfterLoad` écrit dans ses tableaux) viennent avec lui, au-delà de la limite), remplit les objets (leurs références vers des objets non chargés deviennent des stubs : `stubFor:`), puis **un seul** `primBecomeForward:` remplace tous les stubs du lot (collecte complète : elle garantit qu'un oid n'est jamais représenté que par un seul objet, stub avant, objet après ; le remplaçant garde le hachage d'identité), puis `dbAfterLoad`, état de référence et surveillance ; le message est renvoyé à l'objet (`perform:withArguments:`). `objectAt: oid` rend un stub pour un oid enregistré pas encore rencontré (nil s'il n'existe pas) ; `loadedCount` ; débordement de la liste des écritures : seuls les objets chargés sont comparés. Un stub d'une autre base rangé dans celle-ci est chargé puis copié comme objet nouveau. Revue des primitives : une primitive ne lit les champs d'un argument qu'après avoir vérifié sa classe ou son format ; un stub (pointeurs, deux champs nommés, rien d'indexé) les fait échouer vers leur code de repli, qui lui envoie des messages. **Dans le code qui manipule des stubs, ne leur envoyer que `==`, `dbIsStub`, `identityHash`, `dbStubOid`, `dbStubDb`** (un `isNil`, un `~~` chargent l'objet : `Dictionary>>includesKey:` compare maintenant au marqueur par `==` — avec `~~`, une recherche dans la table des oids chargeait chaque clé stub). Le Browser met `Object` en tête de la hiérarchie, puis les autres racines (`DbStub`). Prim 216 : `n = -1` lit la capacité sans rien changer (le lecteur la ramenait à 0, ce qui faisait déborder la liste à chaque `open:`). Test : `tests/stl/66-db-lazy.st`. Conteneurs : `WorldSpec clone` a un tas de 8 Mo par défaut (avec 4 Mo, le noyau complet laissait le conteneur presque plein : collectes incessantes, 10 s pour charger un plan ; 6 Mo, la taille du modèle depuis les types dans les outils, ne suffit plus non plus) ; le conteneur du bac à sable prend la taille de sa recette et est recréé si elle change.
- **Base objet, sessions et transactions (MVCC)** (étape 7, `st/kernel/89-dbbase.st`) : `ObjectDB open: rép` rend **la** base du répertoire (registre `ObjectDB registry`, partagée par tous les processus) ; `ObjectDB read: rép` = vue privée en lecture seule (journal relu ; tests, inspection ; `begin` refusé). La base garde journal, schéma, `versions` (oid → versions par commit croissant : `latestRecord:`, `recordFor:at:`), `commitOids` (oids de chaque commit : `oidsChangedFrom:to:`), le compteur d'oids et un verrou (`critical:`) pour les commits. **Session** (`DbSession`) par processus (`db session`, créée au premier usage, **non héritée** ; sessions des processus terminés oubliées ; `closeSession`) : copies des objets, `snapshot` (n° de commit), `versionOf` (commit de chaque objet chargé), stubs de la session (`DbStub>>dbStubDb` = la session). Hors transaction : lecture à l'instantané (chargement paresseux compris : `recordOf:`), **écriture refusée** (DbError « write outside a transaction », l'objet reprend son état) ; `refresh` avance l'instantané hors transaction ; `begin` = `refresh` (objets chargés modifiés depuis relus sur place (`reload:from:`), dictionnaires dont l'objet ou un tableau a été relu rehachés : `hooked`) puis transaction ; `commit` (sous le verrou) : **isolation par instantané**, un objet écrit dont la dernière version est plus récente que l'instantané (et pas la sienne) → `CommitConflict` (`oids` ; la transaction reste ouverte : `abort`) ; l'instantané avance si personne n'a validé entre-temps ; `touch: objet` = compté comme écrit (nouvelle version même inchangée : contre le write skew) ; `transaction: [ ]` (abort si le bloc ou le commit échoue), `transactionRetrying: [ ]` (recommence sur conflit, au plus `ObjectDB retries` = 10). Écrire dans un objet de la session d'un autre processus → DbError « object of another session » (restauré) ; le ranger dans sa base → refusé au commit ; le lire n'est pas détecté. **Refus** : la barrière note `(objet, processus)` (`st-dirty` en paires ; `ip-proc`) et lève le **vecteur logiciel 9** (`db-vector` : SIGKILL, jamais intercepté) si `st-dirty-raise` (prim 217 `primDirtyRaise:`, posée par `ObjectDB prepareBarrier` avec le gestionnaire `Smalltalk onSignal: 9 do: [ObjectDB distributeDirty]`) ; `distributeDirty` répartit entre les sessions (`noteWrite:by:` : nil ou le message du refus), restaure, puis signale au processus fautif (tout de suite s'il est actif, sinon `Process>>signal:`). Interruptions masquées : refus au démasquage ; liste débordée (pas de processus connu) : pas de refus, comparaison complète. Phase de chargement (`loading:` : chargement d'un lot, rafraîchissement) : les écritures de la session par son processus (rehachage `dbAfterLoad`) ne comptent pas, leur état de référence est repris. Schéma partagé : création d'une forme sous `withoutInterrupts:` (pas de verrou : le gestionnaire du vecteur 9 peut tomber au milieu). Tests : `tests/stl/66-db-mvcc.st` (processus « ouvriers » durables, file de blocs : sessions, instantané, refresh, conflit, nouvel essai, objets différents, write skew et `touch:`, écritures d'une autre session, lecture paresseuse à l'instantané, dictionnaire par identité relu, sessions non héritées), et 64-66 réécrits avec des transactions. Conteneurs des tests qui copient le noyau complet : 8 Mo (le noyau vivant dépasse 3,5 Mo : un tas de 4 Mo est refusé).
- **Base objet, plusieurs processus `st`** (étape 8, tout en Smalltalk) : chaque processus Unix a sa propre `ObjectDB` sur le répertoire. `DbLog>>catchUp` (sans verrou) lit les trames ajoutées par les autres depuis `endSize` et suit les nouveaux segments (`nextSegmentReady` : fichier présent avec son en-tête) ; s'arrête sans rien couper à une trame incomplète (en cours d'écriture, ou déchirée par un auteur mort) ; chaque trame lue passe au `listener:` (`ObjectDB>>noteFrame:` : versions, oids, schéma). `writeLocked: aBlock` = verrou exclusif `lock` (flock), rattrapage, puis `cutTornTail` (fin au-delà de `endSize` : écriture d'un processus mort, coupée ; une trame valide après elle = corruption), puis le bloc ; `append:` = `writeLocked: [appendLocked:]` (plus de refus « log changed by another process »). La **reprise à l'ouverture** (`recover` → `recoverLocked`) se fait aussi sous le verrou exclusif (sinon elle couperait la trame qu'un autre écrit) ; création concurrente du répertoire tolérée. `ObjectDB>>catchUp` (sous le verrou de la session Smalltalk : deux processus Smalltalk ne rattrapent pas en même temps) est appelé par `refresh` (donc `begin`) ; le commit = `db critical: [db log writeLocked: [commitLocked]]` : conflits vérifiés et oids attribués après rattrapage (`nextOid` = plus grand oid vu + 1). Schéma : `DbSchema>>merge:` (forme lue : ajoutée ; même numéro qu'une forme locale pas encore écrite → même forme : devient écrite, autre forme : la locale prend un nouveau numéro (`DbClassInfo>>id:`) ; conflit avec une forme écrite → DbError) ; une collision ne naît que d'une forme créée hors commit (classe modifiée…), l'encodage du commit se faisant après rattrapage. `noteFrame:` oublie les octets des versions. `ObjectDB openUnshared: rép` = instance privée en écriture (hors registre : comme un autre processus, pour les tests). Tests : `tests/stl/63-db-log.st` (rattrapage, ajout qui rattrape, trame incomplète puis coupée par l'écrivain suivant, nouveau segment suivi), `tests/stl/66-db-multi.st` (deux instances : visibilité au `begin`, conflit, nouvel essai, oids sans collision, renumérotation d'une forme, auteur mort, reprise refusée tant que le verrou est pris), `tests/odb.rs` (vrais binaires `st` : trois processus incrémentent le même compteur et ajoutent des objets (45 commits, aucun oid en double), puis un processus tué par `kill -9` en plein travail : compteur et liste restent cohérents, un autre processus continue).
- **Base objet, éviction** (étape 9, `DbSession`) : des objets chargés redeviennent des stubs par **un seul** `primBecomeForward:` dans l'autre sens (`evictOids:` ; le stub reprend le hachage d'identité de l'objet et le rendra à l'objet rechargé : tables par identité valides ; état de référence et ordre de chargement oubliés, `versionOf` gardé). **Jamais évincés** (`pinned`) : objets écrits ou touchés dans la transaction (liste de la VM relevée d'abord), tenue de la racine, références directes d'un objet `hooked` (tableaux d'un dictionnaire chargé : sinon il faudrait le rehacher), **receveurs de toute méthode en cours** dans tous les processus (`activeReceiversInto:` : `primContext` et `Process allProcesses`/`frameContext` ; leurs variables d'instance seraient lues dans le stub). `db evict` (tout l'évinçable, rend le nombre), `db evictKeeping: n` (garde les n chargés le plus récemment : `loadSeq`), `db maxLoaded: n` (par session ; après chaque lot chargé, au-delà de n : éviction des plus anciens jusqu'à 3n/4, l'objet demandé gardé ; le pic vaut donc n + un lot + les tableaux d'un dictionnaire ; nil = pas de limite). Test : `tests/stl/66-db-evict.st` (300 nœuds chargés puis évincés, mémoire rendue (`allInstances` après collecte), identité et dictionnaire par identité à travers éviction et rechargement, objet modifié gardé et écrit, receveur en cours gardé, limite, `evictKeeping:`).
- **Base objet, B-arbres** (étape 10, `st/kernel/89-dbtree.st`, en Smalltalk) : collections ordinaires (marchent aussi en mémoire) dont chaque nœud et ses tableaux sont, dans une base, des objets de la base : chargées et évincées par morceaux, une modification ne réécrit que les nœuds touchés. `PersistentDictionary new` / `new: ordre` (32 par défaut, au moins 4) : B+arbre ordonné par `<` et `=` (clés d'un même genre : entiers, chaînes, symboles), feuilles chaînées (`BTreeLeaf` : `count keys values next` ; `BTreeInner` : `count keys children`, `keys[i]` = plus petite clé de l'enfant i+1) ; `at: at:ifAbsent: at:put: at:ifAbsentPut: includesKey: removeKey:(ifAbsent:) size isEmpty depth keysAndValuesDo: do: keysDo: associationsDo: keys values firstKey`, `from:to:keysAndValuesDo:` / `from:to:do:` (bornes comprises, dans l'ordre). `PersistentSet` (sur un `PersistentDictionary` : `add: addAll: remove:(ifAbsent:) includes: do: from:to:do: asArray`). `PersistentList` : B-arbre compté (`CListLeaf` : `count items` ; `CListInner` : `count children sizes`) : `at: at:put: insert:before: add: addFirst: addLast: addAll: removeIndex: removeFirst removeLast first last from:to:do: do: doWithIndex: asArray withAll:`, O(log n), IndexOutOfRange hors bornes. Rééquilibrage aux retraits : un nœud (sauf la racine) garde au moins `order // 2` éléments (2 enfants au moins pour un nœud interne), sinon il emprunte au voisin qui en a plus (séparateurs mis à jour) ou fusionne avec lui (`fixChild:order:`, `popFirst`/`popLast`/`pushFirst:`/`pushLast:`/`absorb:`, `popFirstChild`/`pushLastChild:sep:`/`absorb:sep:`/`removeChildAt:` ; feuilles du dictionnaire rechaînées) ; une racine interne à un seul enfant est remplacée par lui. `verify` (dictionnaire et liste) contrôle les invariants : remplissage, ordre des clés et bornes des séparateurs, feuilles à la même profondeur, chaîne des feuilles, tailles des sous-arbres, taille totale. Décalages dans un nœud par `primReplaceFrom:to:with:startingAt:` (chevauchement permis). `Object>>perform:with:with:with:` … jusqu'à 6 arguments (prim 29, générique) et `perform:withArguments:` jusqu'à 6 : un stub transmet les messages à 4 arguments et plus (`at:put:order:added:`). Mesure : dans un `PersistentDictionary` de 3000 entrées, une recherche dans une nouvelle session charge 24 objets ; modifier une entrée et en ajouter une réécrit 5 objets. Test : `tests/stl/66-db-tree.st` (comparé à `Dictionary` et `OrderedCollection` sur 2000 opérations pseudo-aléatoires, ordre 4 : plusieurs niveaux).
- **Base objet, points de reprise et compactage** (étape 11, en Smalltalk) : **générations** — le fichier `CURRENT` de la base désigne le sous-répertoire du journal actif (`gen-NNNNNN`) ; sans lui, le journal est dans la base elle-même (bases d'avant) ; `lock` et `users` restent à la racine (`DbLog open:lockPath:after:`). **Points de reprise** `index-NNNNNNNNNN` dans la génération : `ODBIDX1\n`, varints commit, segment, position (fin du journal), prochain oid, formes écrites, dernière version de chaque oid (oid commit prev segment position taille), SHA-256 de ce qui précède ; écrit sous le verrou d'écriture (temporaire, fsync, renommage, fsync du répertoire ; deux gardés) par `db checkpoint` et automatiquement tous les `ObjectDB checkpointEvery` commits (100 ; nil = jamais) dans `afterCommit`. À l'ouverture : le plus récent valide (somme et format ; sinon le précédent, sinon tout le journal) ; `DbLog` tient pour bon ce qui précède sa position et ne reprend (coupe d'une fin déchirée comprise) qu'à partir d'elle (`usedStart`, nil = tout relu), `installCheckpoint:` puis `framesFrom:position:after:do:` ; seule la dernière version de chaque oid est connue (une session ouverte ensuite a un instantané plus récent). Mesure : ouvrir une base de 1001 commits = 35,8 s en relisant tout (≈ 36 ms par trame), 35 ms avec un point de reprise. **Verrou `users`** : toute instance (`open:`, `read:`, `openUnshared:`) le tient partagé jusqu'à `close` (attente au plus 10 s pendant un compactage). **Compactage** `ObjectDB compact: rép` : ferme les instances de la session Smalltalk sur la base (`closeAllOn:`), exige `users` exclusif (sinon DbError « database in use »), garde la dernière version des objets atteignables depuis la racine (parcours en largeur par `refsIn:`), dans `gen-(N+1)` (commits renumérotés à partir de 1, trames d'au plus 4 Mo, oids gardés), écrit son point de reprise, bascule `CURRENT` (temporaire, fsync, renommage, fsync), supprime l'ancienne génération (ou les `log-*`/`index-*` de la racine) ; restes d'un compactage interrompu supprimés au suivant ; rend `{objets gardés. octets avant. octets après}`. Test : `tests/stl/66-db-compact.st`.
- **Base objet, évolution du schéma** (étape 12, `89-db.st`, `89-dbbase.st`) : déclarée par la classe vivante. `Behavior>>dbRenamedFields` (`{'ancien' -> 'nouveau'}` : la valeur enregistrée sous l'ancien nom va dans le champ renommé), `dbFormerNames` (`#('AncienNom')` : `DbClassInfo class>>classFormerlyNamed:` cherche parmi `Smalltalk allClasses`), `Object>>dbMigrateFrom: oldFields` (appelé après le chargement d'un objet dont la forme enregistrée n'est plus celle de sa classe : `DbOldFields` = toutes les valeurs enregistrées sous leurs anciens noms (`at:`, `at:ifAbsent:`, `includes:`, `fieldNames`, `className`), les champs vivants déjà remplis par nom ; avant `dbAfterLoad`, et au rafraîchissement). `DbClassInfo` : `liveClassOrNil` (nil si la classe a disparu), `isMissing`, `isOutdated`, `boundOutdated`, `slotsOrNil` (une seule résolution par décodage : la vérification rapide du cache est dans `liveClass`, `slots`, `slotsOrNil`) ; `matches:` ne prend plus une forme dépassée liée à la classe pour la forme actuelle (sinon `upgrade` réécrivait sous l'ancienne forme). **Classe disparue** : l'objet est un `DbUnknown` (`className`, `fields` (DbOldFields), `fieldNamed:`, `indexed`) ; non enregistrable (DbError au commit), son état de référence = les octets lus. `db upgrade` (`DbSession>>upgrade:` par lots de 200, une transaction chacun) : réécrit dans la forme actuelle tout objet dont la dernière version a une forme dépassée (`db classIdOf:` lit le début de chaque version) ; rend `{réécrits. laissés (classe disparue)}` ; après lui, les crochets d'évolution ne servent plus. Test : `tests/stl/66-db-schema.st`.
- **Base objet, outils** (étape 13, `st/kernel/89-dbtools.st`, `99-dbtool.st`) : `DbReport` (titre, `stat:put:`/`statAt:`, `problem:`, `note:`, `isOk`, `shellString`). `ObjectDB stats: rép` (génération, segments, octets du journal, commits, oids, formes, point de reprise). `ObjectDB verify: rép` : vue relue **sans** point de reprise (`skipCheckpoint:` avant `setDir:`) — un journal illisible est un problème ; le point de reprise est comparé à cette relecture complète (`compareVersionsOf:with:into:` : commit et position de la dernière version de chaque oid) ; parcours depuis la racine de la dernière version de chaque objet atteignable (`refsIn:` lit l'enregistrement jusqu'au bout ; référence vers un oid absent = problème) ; remarques : objets inatteignables (compactage), classes disparues, formes dépassées (upgrade). `ObjectDB backup: rép to: dest` : sous le verrou d'écriture (`log writeLocked:`), copie de la génération courante (`log-*`, `index-*`, et `CURRENT` + sous-répertoire si génération), par morceaux de 4 Mo, fsync des fichiers et répertoires ; destination existante → DbError. Commande des shells **`odb`** (pas `db` : une variable du REPL l'écraserait) : `open: stats: verify: compact: backup:to: upgrade: browse:` (rapports `DbReport`), `odb` seule = aide. Outil du bureau `DbTool openIn:dir:` : vue `ObjectDB read:` (fermée à la fermeture de la fenêtre), liste des clés de la racine (Entrée = inspecter), ligne d'état (commits, objets, clés), touches r recharger / v vérifier / i inspecter la racine, menu (recharger, vérifier, statistiques, compacter… avec confirmation, sauvegarder… avec invite, inspecter la racine) ; comptes rendus dans une fenêtre (`ResultViewer`) ; outil « Objets (base) » du menu principal (initiale O : **le menu choisit une entrée par son initiale, une entrée nouvelle ne doit pas reprendre celle d'une autre** — « Base objet » volait le B de « Bloc-notes » et bloquait `69-tools`). Test : `tests/stl/66-db-tools.st`.
- **Base objet, primitives des points chauds** (étape 14 ; la version Smalltalk reste la référence et le repli, une primitive échoue dans tout cas inhabituel) : mesuré d'abord (chronométrage des morceaux : le profileur Lisp ne nomme pas les méthodes Smalltalk). **Ouverture d'une base** de 201 commits 5,2 s → 1,1 s (26 → 5,5 ms par trame) : une seule lecture du journal (`DbLog open:lockPath:after:listener:` : la reprise passe chaque trame à `ObjectDB>>noteFrame:` ; point de reprise installé avant, `checkpointFits:`, `installCheckpointData:start:` ; plus de `readLog`), SHA-256 brut par la prim 218 `String>>hexToBytes` (repli `hexToBytesSlow` ; 5 → 0,14 ms par trame), lectures du journal sans normalisation de chemin (`Fs readAbs:at:size:`, `sizeAbs:` : chemins déjà absolus), et surtout **prim 223 `Integer>>printString:`** (base 2 à 36 ; repli Smalltalk ; `minVal` correct, le repli débordait) : les deux `printString` de l'argument de `READ_AT` coûtaient 1,2 ms — effet sur tout le système (bancs `strings` −79 %, `dictionary` −18 %). **Codec** (`st/47-dbcodec.lisp`, prims 219-222, groupe de `47-reflect.lisp`) : 219 `DbCodec>>primFill:bytes:at:size:slots:format:empty:` (remplit l'objet : valeurs immédiates écrites, références rendues en paires (case, oid), case < 0 = rang indexé ; formes à jour seulement), 220 `primRefsOf:slots:format:empty:` (objets référencés dans l'ordre : le bloc `refs:` est appelé comme avant, doublons compris), 221 `primEncode:id:slots:format:oids:empty:` (octets), 222 `primRefsIn:at:fields:size:format:` ; tampons Lisp réutilisés (`db-sym`, `db-out`, `db-refs` : la mémoire Lisp n'est jamais rendue) ; classes par nom (valeurs 8/9) : lecture laissée au Smalltalk ; `DbCodec>>slowOnly:` force le code Smalltalk (tests) ; aller-retour 250 000 → 65 000 instructions. Borne du 9e octet d'un varint = **63** des deux côtés (`SmallInteger maxVal` du noyau vaut 2^30 − 1, les SmallIntegers de la VM vont jusqu'à 2^62 − 1 : l'ancienne borne `maxVal bitShift: -56` = 0 refusait tout entier ≥ 2^56). **B-arbres** : prim 224 `Array>>primBSearch:count:inner:` (rang dans un nœud ; clés SmallInteger ou String/Symbol de ces classes exactes, ordre des octets comme `String>><` ; sinon échec et `findSlow:`/`childIndexSlow:`) : recherche dans 3000 entrées 0,37 → 0,14 ms (entiers), 0,62 → 0,16 ms (chaînes). Bancs `bench/dbtree.st` (nouveau), `dbcodec`. Test d'équivalence : `tests/stl/66-db-prims.st` (mêmes octets, même ordre d'appel des références, même remplissage, mêmes oids, primitives appelées directement pour vérifier qu'elles réussissent, octets invalides, recherche dans les nœuds, hexadécimal).

- **Base objet, isolation sérialisable et discussion en base** (étape 15, dernière du plan, en Smalltalk) : `db serializable: true` (réglage de la session du processus) ou `db serializableTransaction: [ ]` (une transaction, le réglage est rétabli) : au commit, en plus des objets écrits, tout objet **chargé** (pas un stub) qu'un commit d'un autre a modifié depuis l'instantané est un conflit (`DbSession>>readConflicts` : `oidsChangedFrom:to:` ∩ objets chargés, sauf sa propre version) — validation optimiste d'un sur-ensemble des lectures : prudente (un objet chargé mais pas lu dans la transaction compte), sérialisable, sans fantôme (une insertion modifie la collection lue) ; le write skew est refusé sans `touch:` ; `transactionRetrying:` recommence. Discussion : `ChatServer database: true` (exemple : `ST_CHAT_DB=1`) — `ChatStore` (`99-chat.st`) : un processus magasin seul propriétaire de la session (`do:` = file + attente, erreur → ChatError ; un commit par opération, sauf les messages : `write:`, écritures regroupées), rien de persistant n'en sort ni n'y entre (copies, messages en octets Wire) ; racine `#accounts` `#channels` (PersistentDictionary, canal réécrit seulement s'il change) `#messages` (n° → octets ; réactions, modification, suppression = message réécrit) `#convs` (clé → PersistentList des n°) `#nextId` ; au démarrage seuls les `keep` derniers messages de chaque conversation sont relus. Tests : `tests/stl/66-db-serial.st`, `82-chat-db.st` (scénario de `82-chat-server` à l'identique, puis base vérifiée, `keep:` et redémarrages).

## Tables de la session et chargement (2026-12-03)
- **Pourquoi** : le chargement d'un objet coûtait ≈ 900 000 instructions, la moitié dans les tables de hachage (≈ 37 recherches de `Dictionary` par objet chargé, chacune 10 à 14 000 instructions : `homeOf:`, `hashOf:`, `key:matches:` étaient chacun un envoi avec contexte ; tables du lot qui grossissaient depuis 8 ; `DbLog>>pathOf:` recalculé à chaque lecture). Sans primitive nouvelle (préférence de l'utilisateur), seulement en Smalltalk.
- **Fait** :
  - `Dictionary>>slotFor:` écrit en ligne (`hash`, `=` ; `IdentityDictionary>>slotFor:` avec `identityHash`, `==`), **même case d'origine** qu'avant (les dictionnaires rangés dans une base restent valides) ; `at:` et `includesKey:` sans bloc. Une sous-classe qui change `hashOf:`/`key:matches:` redéfinit aussi `slotFor:`. Bancs : dictionary -21 %, collection -13 %, identity -8 %.
  - `DbOidTable` (`89-db.st`) : table oid → valeur par pages de 256 cases (tableau de pages, page créée au premier oid), sans hachage ; clés hors des pages (négatives, au-delà de `MaxPaged` = 2^24, grands entiers, autres objets) dans un `Dictionary` à part : un oid forgé n'alloue jamais de tableau démesuré (au plus 65 536 pages). Protocole utilisé par la base (`at:`, `at:ifAbsent:`, `at:put:`, `at:ifAbsentPut:`, `includesKey:`, `removeKey:`…, `keysAndValuesDo:` par oid croissant, `keys`, `size`). Remplace les `Dictionary` des tables de la session (`objects`, `saved`, `versionOf`, `loadSeq`) et l'index des versions de la base (`versions`). Les tables d'un lot de `loadBatchFrom:` restent des `Dictionary`, préalloués à la taille du lot (une page coûte plus à créer pour un lot de 64).
  - `DbLog>>pathOf:` garde les chemins des 256 premiers segments.
- **Mesures** (`bench/realtime/odb.st`, instructions par unité, JIT actif des deux côtés) : parcours à froid -30 % (1 090 000 → 764 000 par élément de la chaîne), après éviction -23 %, éviction -43 %, `PersistentDictionary` recherche à froid -21 % et parcours à froid -33 %, `PersistentList at:` à froid -36 %, ouverture -17 à -22 %, transactions -10 à -37 %, entretien (stats, verify, compact, backup) -20 à -28 %. Reste réparti (encodage de l'état de référence de chaque objet chargé, remplissage, lecture du journal, `becomeForward:`).
- **Piège trouvé en mesurant** : la première mesure avait été faite avec une image de la CLI écrite par `st --st-jit 0` (JIT des méthodes coupé dans tous les lancements suivants) — corrigé dans `src/bin/st.rs` (seuil dans l'empreinte, voir journal/performance.md).
- Test : `tests/stl/66-db-oidtable.st` (bornes 0, 255, 256, 2^24 - 1, 2^24, négatifs, `SmallInteger maxVal`/`minVal`, grand entier, symbole, chaîne, nil ; valeur nil ; retraits ; erreurs ; ordre de parcours ; accord avec un `Dictionary` sur 3000 opérations ; `Dictionary` avec nil et chaînes égales, `IdentityDictionary` ; chemins des segments).
- Deux tests dépendaient du rythme, révélés par ce gain : `83-chat-refs` — **défaut corrigé** dans `ChatClient` (`99-chatclient.st`) : la liste `online` (SortedCollection) était modifiée sur place par le processus du client pendant qu'un autre processus la copiait (`online asArray` : « Index value 3 out of range ») ; elle est maintenant modifiée sur une copie puis remplacée d'un coup ; `88-vatquota` attendait 100 ms fixes le dépassement du budget d'un processus du vat : attente bornée de l'événement.
- Hash des classes, étape 2 (plan du hash des classes, voir [registre.md](registre.md)) : **empreinte des formes de la base**. `DbClassInfo>>shape` = `ClassShape` « à plat » (nom, format, tous les champs enregistrés, sans parent : la base les liste elle-même ; transitoires exclus), `shapeHash` (calculé une fois par forme) ; `Behavior>>dbShape` / `dbShapeHash` (forme enregistrée actuelle d'une classe) ; `DbClassInfo>>hasShapeOf:` ; `DbSchema>>infoWithHash:`. Les numéros de forme sont propres à une base, l'empreinte est la même dans toutes les bases et tous les processus (comparer deux bases, ou une base et le code d'une autre version). **Pas écrite sur disque** : elle se recalcule à partir de ce que le journal et les points de reprise gardent déjà (le format ne change pas, les anciennes bases restent lisibles telles quelles ; les trames ont déjà leur SHA-256) ; `sameShapeAs:` / `matches:` restent des comparaisons directes (calculer une empreinte coûte ≈ 1 ms par forme : pas à l'ouverture). `asData` porte l'empreinte (5e élément) et `fromData:` la vérifie (« db: shape hash mismatch for … » : schéma altéré ou d'une autre version ; 4 éléments acceptés ; autre taille : « db: bad class info »). Rapport `ObjectDB shapes: dir` (commande `odb shapes:`, entrée « Empreintes des formes » de l'outil Objets) : numéro, classe, empreinte, état (à jour, dépassée → `upgrade`, disparue, format changé). Test : `tests/stl/66-db-shapehash.st` (forme à plat sans transitoire, deux bases aux numéros différents et même empreinte, recherche, `asData`/`fromData:` altérés, champ transitoire ajouté sans effet, champ enregistré ajouté → dépassée, classe retirée → disparue, après `upgrade`) ; `66-db-tools` (entrée du menu).
- Migrations déclarées entre formes (plan de l'historique des classes, étape 3, voir
  [code.md](code.md)) : au chargement d'une forme dépassée, `Foo class >> shapeMigrations`
  (`ShapeMigration`) est appliqué avant `dbMigrateFrom:` (`dbMigrateLoaded:migrators:`) ; test
  `tests/stl/89-classmigrate-db.st`.

## Base objet serveur, étape 0 : mesures des limites (#284, épique #283, 2026-12-17)
- **Bancs** (temps réel, hors de la CI, vrais fichiers ; machine de 16 cœurs) :
  - `./bench/odbscale.sh 10000 100000 1000000` (`bench/realtime/odbscale.st`, une taille par
    processus : une base refermée reste retenue en mémoire) : écriture par transactions de 10 000
    objets (`ODB_BATCH`), journal, ouverture, mémoire de la base ouverte, table des oids,
    chargement à froid, après éviction, sauvegarde, compactage. **`--heap-max` est en octets** (le
    script passe 8 Gio ; `4096` bloquait le tas à sa taille de départ : « tas plein » à 64 Mo).
  - `./bench/odbwriters.sh 1 2 4 8` (`bench/realtime/odbwriter.st`) : plusieurs processus `st`
    écrivent la même base, 200 transactions de 10 objets chacun ; `ODB_MODE=disjoint` (chaque
    écrivain change sa boîte) ou `shared` (tous rangent dans la racine : conflits, transaction
    recommencée).
  - `./bench/odblatency.sh 0 10` (`bench/realtime/odblatency.st`) : un écrivain range l'heure
    murale toutes les 20 ms, un lecteur rattrape le journal (`catchUp`) en boucle ou toutes les
    10 ms ; écart entre les heures murales.
- **Taille** (objets de 2 champs, une chaîne par transaction) :

  | Objets | Écriture | Journal | Ouverture (sans / avec point de reprise) | Mémoire ouverte | Sauvegarde | Compactage |
  |---|---|---|---|---|---|---|
  | 10⁴ | 5 900 obj/s | 120 Ko | 0,4 s / 0,4 s | 3,4 Mo (353 o/objet) | 0,4 s | 3,3 s |
  | 10⁵ | 7 000 obj/s | 1,4 Mo | 2,6 s / 2,8 s | 24 Mo (245 o/objet) | 4,0 s | 28 s |
  | 10⁶ | 8 000 obj/s | 25 Mo | 24 s / 23 s | 228 Mo (233 o/objet) | 43 s | 273 s |

  Chargement à froid 400 à 460 µs par objet quelle que soit la taille (≈ 590 000 instructions :
  tables de la session, une lecture de fichier par objet, encodage de l'état de référence,
  `becomeForward:`) ; après éviction 380 à 620 µs ; à chaud 1 µs.
- **Ce qui borne la base** :
  - **Mémoire** : ≈ 230 octets par objet pour la seule base ouverte (index des versions :
    `DbOidTable` de listes de `DbLogRecord`, oids des commits), sans rien charger : 10⁷ objets
    demanderaient ≈ 2,3 Go, 10⁸ ≈ 23 Go. 10⁷ et le passage de 2^24 oids (`DbOidTable` →
    `Dictionary`, ≈ 3,9 Go à ce compte) ne sont pas mesurés : à ce rythme, plus d'une heure
    d'écriture et des points de reprise de plusieurs minutes (ci-dessous). C'est l'étape 1 (#285).
  - **Point de reprise dans le commit** : `afterCommit` écrit tous les `checkpointEvery` (100)
    commits un point de reprise **complet** (une entrée par oid, plus le SHA-256) sous le verrou
    d'écriture : à 10⁶ objets la 100ᵉ transaction prend 22,7 s au lieu de 1 s (le tas passe de
    541 Mo à 1,8 Go pendant l'écriture), et tous les écrivains attendent. L'ouverture avec point de
    reprise n'est **pas** plus rapide qu'en relisant le journal (23 contre 24 s) : relire le point
    de reprise est aussi linéaire, en Smalltalk. (Mesure de 2026-11 : 35,8 s → 35 ms, mais pour
    1001 commits de peu d'objets : le gain vient du nombre de trames, pas du nombre d'objets.)
  - **Sauvegarde** : verrou d'écriture tenu pendant toute la copie (43 s à 25 Mo de journal) ;
    **compactage** : accès exclusif (aucun processus ne peut ouvrir la base, 4,5 min à 10⁶).
- **Plusieurs écrivains** (débit total ; plus longue transaction d'un écrivain) :

  | Écrivains | Disjoints | Racine partagée |
  |---|---|---|
  | 1 | 247 tx/s (37 ms) | 165 tx/s (73 ms) |
  | 2 | 238 tx/s (131 ms) | 146 tx/s (0,9 s ; 3 conflits) |
  | 4 | 138 tx/s (2,4 s) | 55 tx/s (9,7 s ; 16 conflits) |
  | 8 | 62 tx/s (5,9 s) | 25 tx/s (40 s ; 261 conflits) |

  Le débit **baisse** dès 4 écrivains, sur 16 cœurs : `Fs withLock:` attend le `flock` par essais
  espacés (pause doublée jusqu'à 50 ms, sans ordre d'arrivée), donc un écrivain peut attendre des
  secondes pendant que d'autres reprennent le verrou ; chaque commit rattrape aussi sous le verrou
  les trames des autres. En mode partagé chaque conflit refait la transaction. Les quelques
  conflits du mode disjoint viennent de la mise en place (chaque écrivain range sa boîte dans la
  racine). C'est ce que remplace le coordinateur (#286 : file des commits, ordre d'arrivée).
- **Latence de visibilité** : médiane 3 à 7 ms, 90 % sous 13 ms, maximum 42 ms quand le lecteur
  rattrape en boucle ; + la période d'attente sinon (médiane 11 ms à 10 ms d'attente). Pas de
  notification : un lecteur ne voit un commit qu'au prochain `begin`/`catchUp` (#288).
- **Coût d'une transaction de 10 000 objets neufs** (profil, hors point de reprise, ≈ 1 s, 3,2
  milliards d'instructions) : `DbOidTable>>at:put:` et `at:ifAbsent:` 23 %, `DbWriter>>room:` 9 %,
  `OrderedCollection>>add:` 9 %, encodage 3 %.
- Pistes notées pour les étapes suivantes : index des versions sur disque et points de reprise
  incrémentaux (#285) ; point de reprise hors du commit et du verrou ; sauvegarde par copie des
  segments scellés sans verrou (seul le dernier sous le verrou) ; lecture d'objets par lots de
  trames ; coordinateur à file (#286).

## Base objet serveur, étape 1 : index des versions sur disque (#285, 2026-12-17)
- **Pourquoi** (étape 0) : l'index des versions (oid → versions) et les oids de chaque commit
  étaient en mémoire dans chaque processus (≈ 230 octets par objet, 228 Mo à 10⁶ objets) ; ouvrir
  relisait le journal ou un point de reprise complet (24 s à 10⁶) ; un point de reprise réécrivait
  tout l'index pendant un commit (22 s).
- **Fait** (`st/kernel/89-dbindex.st`, `DbPageStore`, en Smalltalk) : arbre de pages à **copie sur
  écriture** dans les fichiers `pages-NNNNNN` de la génération, écrits seulement à la fin (jamais
  réécrits : le point de reprise précédent et les processus qui lisent encore une ancienne racine
  restent valides). Feuille : 256 entrées de 26 octets (commit, commit précédent, segment,
  position, taille ; commit 0 = pas d'objet) ; nœud intérieur : 256 références de 16 octets
  (fichier, position, 8 octets du SHA-256 du nœud, **vérifiés à chaque lecture** : une page abîmée
  est une `DbError`, jamais une version fausse). La hauteur grandit quand un oid dépasse (ancienne
  racine = premier enfant de la nouvelle) : oids sur 64 bits (jusqu'à 256^8 - 1). Cache borné
  (`cacheLimit`, 512 nœuds et autant de feuilles décodées).
- **`ObjectDB`** : `delta` (versions écrites depuis le point de reprise, avec en tête la version du
  point de reprise quand l'oid y était : une session plus ancienne la lit encore), `unfolded` (oids
  à ranger), `pagesNextOid` ; `latestRecord:`, `recordFor:at:`, `includesOid:` passent par le delta
  puis les pages. **Point de reprise incrémental** `ODBIDX2` (en-tête, formes, puis la racine :
  nombre d'oids, hauteur, référence) : seuls les oids changés sont rangés (une feuille et le chemin
  par feuille touchée), puis `prune` oublie du delta ce qu'aucune session vivante ne peut plus lire
  (`oldestSnapshot`) et les oids des commits déjà vus par toutes. Écrit tous les `checkpointEvery`
  (100) commits **ou** dès que `FoldLimit` (100 000) oids ont changé. L'ancien format `ODBIDX1` est
  encore lu (ses versions vont dans le delta, le point de reprise suivant les range : migration
  sans `upgrade`). Une session qui garde un vieil instantané retient en mémoire les versions
  écrites depuis (comme le « commit record backlog » de GemStone).
- Protocole des outils : `oidCount`, `latestRecordsDo:`, `pageStore`, `deltaSize`,
  `commitsInMemory` (remplacent `versionsIndex`) ; `verify:` lit chaque page de l'index (sommes,
  nombre d'oids annoncé) et signale une page abîmée ; `stats:` donne les octets de l'index ;
  sauvegarde et compactage emportent ou retirent les `pages-*`.
- **`DbOidTable` sans falaise à 2^24** : au-delà, pages rangées dans un `Dictionary` par numéro de
  page (même coût par clé), plus un `Dictionary` par clé.
- **Coût d'une recherche dans l'index** (instructions de la VM) : 39 000 au premier essai (deux
  nœuds, leurs clés, la feuille redécodée), dont la moitié dans `Dictionary>>slotFor:` : les clés
  (fichier × 2^48 + position, positions multiples de 64) collisionnaient en masse dans une table en
  puissance de deux. Cache des nœuds dans une `DbOidTable` (clé = position / 64) et table des
  feuilles décodées par numéro de feuille : **7 000** (≈ un `DbOidTable at:ifAbsent:`, 5 000).
  Encodage des entrées par `basicAt:put:` d'entiers, nœuds vides par `String new:`, pas de tri des
  oids déjà en ordre.
- **Défauts trouvés par la nouvelle cible de fuzz `dbindex`** (corps d'un point de reprise, somme
  recalculée), anciens mais inatteignables sans point de reprise valide : tenue de la racine d'une
  forme forgée → `doesNotUnderstand: #value` (`DbSession>>holder` exige un `DbRoot`) ; objets d'une
  classe disparue : chaque objet relançait `classFormerlyNamed:`, qui triait toutes les classes du
  système (≈ 75 millions d'instructions par objet ; l'échec est gardé tant que le nombre de classes
  ne change pas, recherche sans tri) ; numéro de forme démesuré → tableau démesuré
  (`DbSchema>>add:` refuse un numéro bien au-delà des formes connues) ; `allOids` préallouait
  d'après le nombre d'oids lu sur disque. Tests de non-régression dans `tests/stl/66-db-index.st`.
- **Mesures** (`./bench/odbscale.sh`, une base écrite par un processus, mesurée par un autre) :

  | Objets | Mémoire de la base ouverte (avant → après) | Ouverture | Index sur disque |
  |---|---|---|---|
  | 10⁵ | 24 Mo → 1 Mo | 2,6 s → 2 ms | 2,5 Mo |
  | 10⁶ | 228 Mo → 1 Mo | 24 s → 2 ms | 25 Mo (26 octets par oid) |
  | 10⁷ | (≈ 2,3 Go) → 1 Mo | 3 ms | 252 Mo |

  À 10⁷ (`ODB_NO_COMPACT=1`) : 27 min d'écriture à 6 100 objets/s, sans dérive (première
  transaction 4,1 s, dernière 5,5 s), journal 422 Mo, sauvegarde 0,6 s, chargement à froid
  ≈ 800 µs par objet. 10⁸ n'est pas mesuré (≈ 4,5 h d'écriture à ce débit, 4,3 Go de disque) :
  rien en mémoire ne dépend plus du nombre d'objets.

  Sauvegarde 43 s → 48 ms à 10⁶ (elle ouvrait la base : relecture complète). Chargement à froid
  inchangé (300 à 450 µs par objet). Écriture de 10 000 objets neufs par transaction : 8 000 →
  ≈ 6 000 objets/s (rangement de 100 000 oids tous les 10 commits, ≈ 5 s, au lieu d'un point de
  reprise complet tous les 100). Compactage plus lent (10⁶ : 273 → 350 s : la nouvelle génération
  range tout l'index) ; il redevient un sujet à l'étape 6 (GC en ligne).
- Test : `tests/stl/66-db-index.st` (pages seules : bornes 0, 255, 256, 2^24 ± 1, 2^40, 2^62 - 1,
  oid démesuré ou négatif et valeur trop large refusés sans rien changer, parcours, vérification,
  cache borné, page abîmée ; base : point de reprise incrémental (une feuille et le chemin), ouverture
  sans relire l'index, session d'avant un point de reprise qui lit encore son instantané puis
  oubli, ancien format lu et réécrit, `verify` d'un index abîmé ; défauts du fuzz).

## Base objet serveur, étape 2 : coordinateur des commits (#286, 2026-12-17)
- **Fait** (`st/kernel/89-dbstone.st`) : `DbStone`, la « stone » de GemStone. C'est un `ObjectDB`
  du répertoire, seul à écrire le journal et les points de reprise, qui sert ses clients par un
  protocole de données simples (entiers, chaînes, tableaux : copiés tels quels par les vats et
  CapTP). Côté client, `ObjectDB connect: facette` : journal `DbStoneLog` et index `DbStonePages`
  par le coordinateur, sans aucun fichier ; sessions, transactions, stubs et conflits restent ceux
  de toujours. Un client n'a qu'une facette (`DbStoneAccess`, le protocole à son numéro), jamais le
  coordinateur : `stone access` dans la VM, `stone serviceFor: pair` comme service d'un `Node`
  (la facette est rendue quand le lien du pair tombe).
- **Commit** : le client encode sa trame sur ce qu'il connaît et l'envoie sans bail
  (`append:after:`). Le coordinateur l'écrit si personne ne tient le bail et si rien n'a été validé
  depuis, sous son verrou de fichier. Sinon il répond `#stale` ; la tentative est alors défaite
  (`ifCurtailed:` de `commitLocked`) et refaite sous un **bail**. Les baux sont accordés dans
  l'ordre des demandes (le verrou `flock` était attendu sans ordre : étape 0) et portent les
  commits que le client n'a pas vus. Le déroulement est celui du mode fichiers (rattrapage puis
  encodage sous exclusion), donc mêmes oids, mêmes formes, mêmes conflits. Le coordinateur revérifie
  quand même chaque trame (pair non fiable) :
  - décodage par `DbFrame` (déjà fuzzé) ;
  - version précédente de chaque oid (sinon `#conflict`) ;
  - formes connues identiques, formes nouvelles numérotées à la suite ;
  - oid unique et borné.

  Pendant un bail, il tient le verrou du journal : des processus en mode fichiers peuvent écrire la
  même base en même temps. Un bail non rendu expire (`leaseMs`, 30 s).
- **Lectures** : le coordinateur garde les résumés des commits récents (sans les octets ; avec, pour
  chaque version, celle qu'elle remplace : un client n'a pas à la redemander), ceux d'après son
  point de reprise relus à l'ouverture. Les versions d'avant, l'index et les octets se demandent à
  la volée. Il garde les versions dont un client a encore besoin (`snapshotFloor:` : plus ancien
  instantané des sessions de chaque client, envoyé à chaque rattrapage) ; un client oublie, tous
  les `checkpointEvery` commits, ce qu'aucune de ses sessions ne lit plus.
- **Panne** : chaque commit est durable (`fsync`) avant sa réponse. Un coordinateur tué rompt les
  demandes en attente (`DbError`, la transaction est défaite) ; le suivant, ouvert sur le même
  répertoire, coupe une fin déchirée, et les clients s'y rattachent par `reconnect:` (refusé s'il a
  perdu des commits vus). Abonnement aux commits validés : `subscribe:` (`dbCommitted: n`).
- **Défauts trouvés en route** : sur un client, l'oubli retirait du delta des oids que l'index du
  coordinateur ne servait pas encore (`pagesNextOid` relevé avant l'oubli) ; sans point de reprise,
  un coordinateur relancé ne gardait aucun résumé (tout le journal est relu) ; formes renumérotées
  par un client en rattrapant, envoyées dans le désordre ; **`TCP_NODELAY`** jamais posé sur les
  sockets (`src/net_real.rs`) : l'algorithme de Nagle et l'acquittement retardé ajoutaient ≈ 40 ms
  à chaque aller-retour de CapTP (43 → 9 ms entre deux nœuds en local, pour toute la distribution).
- **Mesures** (TCP local, `ODB_SERVER=1 ./bench/odbwriters.sh`, `odblatency.sh`, 10 objets par
  transaction) :

  | | Fichiers (étape 0) | Coordinateur |
  |---|---|---|
  | 1 écrivain | 125 tx/s | 18 tx/s |
  | 4 écrivains | 105 tx/s | 13 tx/s |
  | latence de visibilité, médiane / max | 12 / 77 ms | 23 / 36 ms |

  Le coordinateur est plus lent en local : un commit coûte deux allers-retours de CapTP (rattrapage
  au `begin`, écriture), quatre en cas de concurrence, et un message CapTP coûte ≈ 2 ms
  d'interprétation de chaque côté (mesuré par `strace` : 2,2 à 2,5 ms entre réception et réponse
  dans le serveur). Il rend la base joignable par le réseau, et ses délais sont plus réguliers
  (ordre des baux). Pistes pour l'étape 3 (#287) : encodage de CapTP, lectures groupées
  (`bytesAt:` par lot pour les défauts de stubs), rattrapage poussé par l'abonnement plutôt que
  demandé au `begin`.
- Test : `tests/stl/66-db-stone.st` :
  - le scénario de `66-db-multi` avec deux clients, même sortie ligne pour ligne ;
  - un processus en mode fichiers sur la même base ;
  - les avis de commit ;
  - l'ordre et l'expiration des baux ;
  - des requêtes forgées (trame illisible, version précédente fausse, oid démesuré, forme
    contraire, bail faux, octets hors du journal, client en avance ou inconnu) ;
  - le coordinateur tué en plein commit (transaction en attente défaite, fin déchirée coupée,
    sessions rattachées, commits acquittés tous là, coordinateur qui a perdu des commits refusé) ;
  - un client par le réseau (nœuds sur MemNet), dont le bail revient au suivant quand son lien
    tombe ;
  - quatre clients avec points de reprise et oubli fréquents.

## Base objet serveur, étape 3 : gems (#287, 2026-12-17)

Une **gem** est une VM enfant qui sert des requêtes sur la base partagée : client du coordinateur
(`ObjectDB connect: Vat parent`, la facette offerte par le parent), une session par gem, un
processus de travail qui exécute les requêtes l'une après l'autre (`89-dbgem.st`).
- `DbGem` (dans la gem, une par VM : `DbGem current`) : `run: '[:db | …]'` (transaction,
  recommencée en cas de conflit après une attente qui grandit et diffère d'une gem à l'autre —
  sans elle, des gems qui se disputent un objet dans un ordre déterministe perdaient chaque fois
  face à la même), `read:` (begin, bloc, abort). La requête est la source d'un bloc à un argument
  (compilée dans la gem ; sinon `DbError`).
- `DbGemPool on: stone size: n [warm: source]` (dans l'hôte) : un **modèle de gem** (VM du modèle
  des conteneurs, connectée, éventuellement préchauffée par une lecture, puis `Smalltalk
  shareHeap` : tas compacté et posé en segment commun, code -6 de `primGcStep:`, `gc-share!` de
  #226), puis n copies (`cloneOf:`, copie à l'écriture) qui se reconnectent chacune par leur
  propre facette (`DbGem reconnect: n`, `ObjectDB reconnect:`). `run:`/`read:` prennent une gem
  libre (file), `timeoutMs:` : une gem qui dépasse est tuée et remplacée par une copie du modèle.
- Clients légers : `pool access` (`DbGemAccess`) ne donne que `run:`/`read:`, en promesses
  (travail dans un processus à part) ; `serviceFor:` pour un nœud (`Node service:`) : un pair
  obtient la facette, jamais le groupe, le modèle ni le coordinateur.

**Lecture groupée** (`DbStone >> fetch:at:`, `DbStoneLog >> fetch:`, `DbStonePages`) : une gem
lisait chaque objet par deux allers-retours CapTP (`record:at:` puis `bytesAt:`, ≈ 2,6 ms
chacun). Une demande d'un oid inconnu envoie maintenant l'oid et jusqu'à 63 de ses voisins (les
oids qui le suivaient dans l'objet qui le désignait, notés quand cet objet a été lu) ; le
coordinateur rend leurs versions, leurs octets et ceux des objets qu'ils désignent directement
(au plus 256 entrées, 1 Mo). Les octets reçus sont gardés côté client (par segment et position :
une version est immuable, 8 Mo au plus) et servent `bytesOf:`. Parcours de 50 objets : 112
appels → 8 (7 `fetch:` + le rattrapage) ; 100 objets : 6,6 → 1,8 ms par objet, 400 : 8,9 → 2,7 ms.
Il reste surtout le travail local (chargement à froid depuis les fichiers dans l'hôte :
1,7 ms par objet ; temps passé chez le coordinateur : 56 ms sur 990).

**Mesures** (`bench/realtime/odbgems.st`, `ODB_DIR`, 2 000 objets, 3 gems ; mémoire privée :
`Anonymous` de `/proc/self/smaps_rollup`) :

| | modèle préchauffé et partagé | sans préchauffage (chaque gem charge) |
|---|---|---|
| première lecture de tout, par gem | 39 ms | 9,7 s (113 s avant la lecture groupée) |
| mémoire privée des 3 gems, après | 64 Mo | 134 Mo (254 Mo avant) |
| petites requêtes (6 clients) | 151 /s | 64 /s |

Le critère du ticket (mémoire de N gems nettement inférieure à N sessions isolées) tient : ce que
le modèle a chargé est partagé en copie à l'écriture. Le débit des petites requêtes est borné par
le coût fixe d'un `evaluate:` (évaluation dans une VM enfant, CapTP, Wire : quelques ms, déjà
noté à l'étape 2 du multicœur).

Tests : `tests/stl/66-db-gem.st` (préchauffage, lectures et écritures, commits de l'hôte vus par
les gems, une session par gem, 4 × 10 incréments concurrents sans perte, erreurs, délai dépassé
puis gem remplacée, facette locale et par un nœud), aussi sous `STL_COMPILER=smalltalk`,
`ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` ; `66-db-stone`
inchangé. Cliquets : `#serviceMethods` 792 → 795, `#writtenClassVariables` 206 → 207 (justifiés
dans `tests/sunit/inventory.st`).

## Base objet serveur, étape 4 : concurrence (#288, 2026-12-17)

Nouveau fichier `89-dbconcur.st` ; accroches dans `89-dbbase.st` (commit, abandon, `noteFrame:by:`)
et `89-dbstone.st` (table des verrous, contrôle au commit, signaux).
- **Verrous** (`DbLockTable`) : `#read` (partagé), `#write` (un seul, compatible avec des lectures),
  `#exclusive` (seul). `db readLock: o`, `writeLock:`, `exclusiveLock:`, `lockAll:mode:` dans une
  transaction, rendus au commit réussi ou à l'abandon. Un verrou tenu par une autre session refuse
  le commit d'une écriture de l'objet (conflit). Attente par promesse, délai `lockTimeoutMs:` (10 s ;
  `DbLockTimeout`), interblocage détecté à la demande et à chaque réattribution (cycle dans le
  graphe des attentes : `DbDeadlock` pour la session qui fermerait le cycle). Base cliente : la table
  est chez le coordinateur (propriétaire `{client. n° de session}`, verrous rendus quand le client
  part) ; base locale : une table dans la base, pour les sessions de ce processus st.
- **Conflits réduits** (`DbRcObject` : `DbCounter`, `DbQueue`, `DbBag`, `DbDictionary`) : opérations
  notées dans un champ transitoire (avant la mutation : la première écriture d'un objet surveillé
  lui retire sa surveillance) ; au commit, un tel objet en conflit est relu à la dernière version
  (`reload:from:`) et ses opérations rejouées, sous le verrou d'écriture ou le bail du
  coordinateur. Chaque opération porte sa condition (premier élément de la file, valeur vue d'une
  clé, élément encore dans le sac) : si elle ne tient plus, le conflit reste. Commit défait (bail
  à reprendre, conflit) : les versions vues reviennent à celles d'avant la fusion (`unmerge`).
  L'état est dans des tableaux remplacés à chaque opération : une opération coûte la taille de
  l'objet (tailles modestes).
- **Notifications et signaux** : `db notifyOn: o`, `db nextNotification` (promesse d'une
  `DbNotification` : commit, objets touchés ; pas pour les commits de la session elle-même) ;
  `db sessionId` (`{client. n° de session}`, 0 en base locale), `db signal: v to: id`,
  `db nextSignal` (promesse d'un `DbSignal`). File gardée par une `DbMailbox` (1000 valeurs au plus).
  Base cliente : abonnement `DbStoneListener` au coordinateur, qui rattrape les commits dans un
  processus à part et reçoit les signaux (`dbSignal:to:from:`, par CapTP pour une gem).

Tests : `tests/stl/66-db-concur.st` — base locale (compteur, file, dictionnaire, sac fusionnés ou en
conflit selon la condition, objet ordinaire toujours en conflit, abandon qui oublie les opérations,
délai, lecture compatible avec une écriture, commit refusé par un verrou, attente accordée au
commit, interblocage, notification après chaque commit concerné, signaux, erreurs), puis par le
coordinateur : **8 gems × 5 incréments d'un `DbCounter` sans recommencer, 40, aucun conflit**,
verrou de l'hôte qui refuse le commit d'une gem et fait échouer sa demande au délai, notification
d'une gem après un commit de l'hôte, signal hôte → gem → hôte. Aussi sous `STL_COMPILER=smalltalk`,
`ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`,
`ST_GC_STEP=200 ST_GC_YOUNG=65536` ; programmes 4x, 6x, 8x inchangés.

## Base objet serveur, étape 5 : index et requêtes (#289, 2026-12-17)

`89-dbquery.st` ; accroches dans `89-dbbase.st` (commit, abandon, `oidForCommit:`, `upgrade:`,
`keys`), `89-dbtools.st` (`verify:`), `89-dbtree.st` (parcours à bornes ouvertes).
- `DbIndexedSet` : index d'identité (oid → élément, B-arbre) et index de chemins (`index: #(address
  city)`, `DbPathIndex` : clé → oids, plus pour chaque élément sa clé et les objets traversés, et
  pour chaque objet traversé les éléments qui en dépendent). Tous des B-arbres de la base : lus à
  l'instantané (MVCC), chargés par morceaux.
- Tenue au commit, avant le contrôle des conflits (`maintainIndexes:assigned:`) : ajouts et retraits
  notés (champ transitoire), éléments modifiés, éléments dont un objet traversé est modifié. Les
  collections indexées sont inscrites dans la racine (clé cachée `'db: indexes'`) : un commit qui
  modifie un élément d'une collection jamais chargée par la session la met à jour. Une collection
  nouvelle est remplie quand l'encodage la rencontre (seulement si elle est enregistrée), puis
  inscrite ; la passe d'encodage est alors recommencée (la racine et son tableau étaient peut-être
  déjà encodés : une seconde passe sur la seule racine perdait l'inscription, trouvé par le test
  d'un abandon puis d'une réouverture).
- Requêtes : le bloc est évalué une fois sur un témoin (`DbQueryPath`, sans superclasse) qui note
  chemins et comparaisons ; témoins et termes reconnus par identité (aucun message envoyé à une
  valeur rendue par le bloc). Conjonction `&` : égalité servie d'abord, puis intervalle ; `and:` en
  ligne, `ifTrue:`, calcul sur le témoin, disjonction : parcours. Le bloc réel refiltre toujours ;
  ajouts, retraits et modifications de la transaction en cours sont pris en compte. `explain:`.
- Types : `DbIndexedSet of: Classe` vérifie le chemin (sélecteur compris, type déclaré
  `<ivar:type:>` de la variable de même nom) et fixe le genre des clés ; sinon le genre vient de la
  première clé ; genre mélangé, clé non ordonnée : `DbError`. Les chemins dont un pas n'a pas de
  type déclaré ne sont pas vérifiés au-delà (pas encore l'inférence de #235).
- `db rebuildIndexes`, `db verifyIndexes` ; `upgrade` reconstruit, `ObjectDB verify:` contrôle.

Mesures (`bench/realtime/odbquery.st`, `ODB_DIR`, objets chargés un par un, session neuve) :

| éléments | requête | résultats | objets lus | ms |
|---|---|---|---|---|
| 1 000 | index | 2 | 37 | 128 |
| 1 000 | parcours | 2 | 1 196 | 5 599 |
| 10 000 | index | 20 | 169 | 811 |
| 10 000 | parcours | 20 | 11 884 | 255 642 |

Par l'index, ≈ 8 objets lus par résultat (l'élément et les nœuds du B-arbre d'identité sur son
chemin), indépendamment de la taille ; le parcours lit tout.

Tests : `tests/stl/66-db-query.st` — plan, différentiel indexé / parcours sur dix requêtes (égalité,
intervalles, chemin de deux pas, valeur absente, genre différent, `and:` en ligne), objets lus,
tenue au commit (âge, ville d'une adresse traversée, retrait, ajout), transaction en cours, index
ajouté à une collection remplie, types, genre mélangé, index abîmé exprès trouvé par
`verifyIndexes` puis réparé par `rebuildIndexes`, différentiel sur 89 âges, `ObjectDB verify:` ;
aussi sous les quatre variantes ; programmes 6x inchangés. Cliquet `#serviceMethods` 795 → 797.

## Base objet serveur, étape 6 : GC en ligne et rétention (#290, 2026-12-17)

`89-dbgc.st` ; journal (`89-dblog.st` : segment rendu, lecture d'un segment sans l'état partagé),
base (`89-dbbase.st` : versions vides, relogements, `recordFor:at:` d'un seul tenant), coordinateur
(`89-dbstone.st`), `verify:` (`89-dbtools.st`).
- **Objets rendus** (`db collectGarbage`) : marquage sans verrou à l'instantané S (dernier commit au
  départ ; S gardé pour l'élagage, oids écrits depuis notés par `noteFrame:`), puis candidats (non
  atteints, dernière version d'avant S, relevés hors du verrou), puis versions vides (taille 0,
  méta `'gc'`) par lots de 256 sous le verrou des commits. Chaque lot regarde d'abord les versions
  écrites depuis (incrémental : un oid n'est relu qu'au-delà du dernier commit vu) : un candidat
  qu'elles désignent, et ce qu'il désigne, est gardé. Une session plus ancienne que S : rien n'est
  rendu (`waited`). Un objet rendu encore tenu en mémoire et rangé de nouveau est réécrit à son
  commit (`resurrect:`), un stub d'un objet rendu donne `DbError` ; une session qui rafraîchit ne
  relit pas un objet rendu. `includesOid:`, `latestRecordsDo:` n'ont plus les objets rendus, lire
  une version vide est un `DbError`.
- **Nettoyage du journal** : les segments se rendent du plus ancien, jamais le dernier, quand aucune
  de leurs versions n'est plus visible à l'horizon (plus ancien instantané, rétention en commits,
  étiquettes ; rétention en secondes sur l'heure des trames). Les dernières versions encore
  vivantes sont d'abord relogées (commit `'gc-move'`, même contenu ; pas un conflit : `isMoved`,
  `movedSince:record:`, aussi au coordinateur) et le segment est repris aussitôt. Avant de rendre :
  formes du segment déclarées de nouveau (une relecture complète doit les trouver ; trouvé par
  `verify:` : « unknown class id 1 »), point de reprise, puis le segment remplacé par sa marque
  `ODBGONE` + premier et dernier commit (relue à la reprise, ses commits sautés). Seulement avec
  l'accès exclusif aux fichiers (`exclusiveDo:` : verrou `users`), sinon sauté (`skipped`).
- Rétention : `db retention commits: n`, `seconds: s` ; étiquettes `db tag: 'nom'`, `untag:`, `tags`
  (fichier `tags`, écrit à côté puis renommé).
- Coordinateur : `stone collectGarbage`, chaque passage sous le verrou du journal hors d'un bail,
  commits du GC servis aux clients ; une version vide venue d'un client est refusée. Un client
  apprend les objets rendus par les résumés (taille 0) ; il ne sait pas qu'une version est relogée
  (le résumé ne le dit pas) : son contrôle local peut voir un conflit que le coordinateur n'aurait
  pas vu (rare : seules les versions froides du plus ancien segment sont relogées).
- Défauts trouvés par le banc, en temps réel : `framesIn:do:` changeait `lastCommit` du journal
  pendant que l'écrivain faisait ses commits (numérotation cassée) ; `recordFor:at:` parcourait la
  liste des versions pendant que l'élagage d'un commit d'un autre processus la raccourcissait
  (défaut d'avant, possible pour toute session : parcours d'un seul tenant).

Mesures (`bench/realtime/odbgc.st`, vrais fichiers, 20 000 objets gardés, 20 000 rendus, segments
de 1 Mo, un écrivain qui fait des commits sans arrêt) : marquage 5,4 s (sans verrou), GC 25 s,
verrou tenu au plus 118 ms (lots de 256 ; 1 496 ms avec des lots de 4 096 et la lecture de l'index
sous le verrou) ; commits de l'écrivain : médiane 3 ms. Le plus long, 3 s, est le point de reprise
automatique qui suit (il inscrit les 20 000 versions vides dans les pages) : sans point de reprise
automatique, 0,5 s au plus (l'écrivain seul : 0,27 s). Second passage : 20 003 versions relogées,
segment rendu ; journal 532 → 922 Ko (les 4 500 commits de l'écrivain y sont), 659 → 255 Ko
au passage sans point de reprise automatique (deux segments rendus). `verify:` : aucun problème.

Tests : `tests/stl/66-db-gc.st` — objets rendus, second GC sans rien, objet rangé de nouveau pendant
le marquage gardé, session plus ancienne (attente), objet rendu tenu réécrit, stub refusé,
segments rendus et place, relogement sans conflit pour une session qui avait lu avant, rétention
en commits et étiquette, relecture et `verify:`, test aléatoire différentiel (120 opérations, GC
tous les 15, relecture), coordinateur ; aussi sous les quatre variantes ; programmes 6x inchangés.
Cliquet `#serviceMethods` 797 → 806.

## Base objet serveur, étape 7 : code versionné dans la base (#291, 2026-12-17)

`89-dbcode.st` ; gems (`89-dbgem.st`), coordinateur (`DbStone >> upgrade`), clés cachées
(`89-dbbase.st`).
- `db deploy: classes` : une version nouvelle de chaque classe changée (`DbCodeVersion` : `classHash`,
  formes, sélecteurs des deux côtés, source au format de `fileOutString`), dans `DbCodeStore` sous la
  clé cachée `'db: code'` (ordre des premiers déploiements : superclasses d'abord ; numéro de série
  augmenté à chaque déploiement). Visible des transactions qui commencent après le commit. Le code
  compilé n'est pas gardé : chaque VM recompile la source (le contrat runtime ↔ image n'entre pas
  dans la base).
- `db loadCode` : les classes de la base dont l'empreinte diffère sont chargées (`StLoader`), les
  méthodes retirées dans la version enlevées ; entre deux transactions, et seulement quand aucune
  autre session de la VM n'est dans la sienne (`whenQuiet:`, au plus 10 s) : l'ancienne version sert
  jusqu'à la fin des transactions en cours. `loadCodeIfChanged` : une lecture du numéro de série.
- Gems : le code changé est chargé avant chaque requête, puis la requête est compilée (elle peut
  nommer une classe qui n'existe que dans la base). Défaut trouvé : le groupe citait la requête par
  `printString`, qui ne double pas les apostrophes (toute requête avec une chaîne était cassée) :
  `quotedLiteral`.
- Instances d'une forme dépassée : migrées à la lecture (étape 12 du plan d'avant) ou par lot,
  `stone upgrade` au coordinateur (la liste des oids n'est pas servie aux clients).
- Piège trouvé : lire le magasin de code charge par lots les voisins de la racine, décodés avant que
  leurs classes existent (`DbUnknown`). Le code est lu dans une session à part (`codeReading:`), et
  après une installation chaque session de la VM rend ses `DbUnknown` en stubs (`evictUnknown`),
  rechargés avec la classe.
- Pas fait : liens avec les snapshots (#80), les recettes d'image (#206) et le `Deployer` ; classes
  privées d'un module (`unité::Classe`) ; retrait d'une classe de la base.

Tests : `tests/stl/66-db-code.st` — deux gems d'un modèle fait avant la classe la chargent avant leur
requête (même version), version 2 (méthode changée, méthode retirée, champ ajouté) vue des deux,
instances d'avant lues sans perte puis réécrites par `stone upgrade`, chargement local qui attend la
fin d'une transaction d'un autre processus, `loadCodeIfChanged` sans rien à faire, clé cachée,
source qui ne définit pas sa classe ; aussi sous les quatre variantes. Cliquet `#serviceMethods`
806 → 810.

## Base objet serveur, étape 8 : utilisateurs, droits par objet et audit (#292, 2026-12-17)

`89-dbstonesec.st` ; contrôles dans `89-dbstone.st`, chargeur de session (`89-dbbase.st`).
- `stone enableSecurity` : utilisateurs (`DbUser`, mot de passe en PBKDF2 salé, groupes, politique
  par défaut), politiques (`DbPolicy` : propriétaire, lecteurs, écrivains, `world` #none/#read/#write),
  objets rangés (`assign:policy:`). Fichier `security` (Wire, écrit à côté puis renommé) et
  `policies.log` (« oid politique » par ligne, ajouté et synchronisé avant la trame du commit qui
  crée les objets : une coupure entre les deux laisse au pis une ligne d'un oid jamais utilisé).
  Un objet sans politique est public.
- Connexion : `stone accessFor: nom password: mdp` (refus : DbError), et pour un pair d'un nœud
  une facette de connexion seulement (`DbStoneLogin`). La facette de la VM du coordinateur
  (`stone access`) est l'administrateur.
- Contrôles au coordinateur, quoi que le client envoie : `record:at:` refusé, `fetch:at:` sans les
  objets illisibles (le client redemande alors l'objet voulu, refusé), `bytesAt:` exige l'oid et
  qu'une de ses versions connues soit à cet emplacement (sinon une lecture par emplacement lisait
  tout le journal), trame refusée si elle écrit un objet existant sans le droit ; objets nouveaux
  rangés dans la politique par défaut de l'auteur. Le client passe désormais son identité à
  chaque lecture (`record:at:for:`, `fetch:at:for:`, `bytesAt:for:`).
- Audit : la méta de chaque trame d'un client est posée par le coordinateur (`user=nom`, ou
  `client=n` sans droits) ; une méta envoyée par le client est remplacée (avant, un client pouvait
  marquer sa trame `gc-move`). `stone auditOf: oid` : {commit. heure. auteur} de chaque version
  encore dans le journal (`DbLog >> readFramesDo:`, sans l'état du journal).
- Chargeur d'une session : un voisin illisible du lot reste un stub (refusé seulement quand on
  l'atteint) ; avant, toute erreur sur un voisin faisait échouer le chargement de l'objet voulu.
- Pas fait : capacités atténuées par politique côté client, facettes typées (#240) ; droits en mode
  fichiers (qui a les fichiers a tout) ; les résumés des commits (oids, emplacements) restent servis
  à tous.

Tests : `tests/stl/66-db-security.st` — mauvais mot de passe et utilisateur inconnu, politique par
défaut des objets créés, lectures et écritures selon les politiques, client hostile (trame forgée
sur un objet secret, `record:at:`, `fetch:at:`, `bytesAt:` sans oid, avec l'oid secret, avec un
autre oid), audit, droits relus après un redémarrage, connexion par un nœud ; aussi sous les quatre
variantes. Cliquet `#serviceMethods` 810 → 814.

## Base objet serveur, étape 9 : réplication, secours à chaud, restauration à un instant (#293, 2026-12-17)

`89-dbstoneha.st` ; `DbLog >> rawFramesFrom:position:after:limit:` et `appendRaw:segment:position:`
(`89-dblog.st`) ; horizon de restauration noté par le GC (`89-dbgc.st`).
- Secours (`DbStandby on: rép following: facette`) : il demande au coordinateur les trames brutes
  qui suivent sa position {segment. position. commit} (`replicateFrom:`, au plus 4 Mo par appel)
  et les ajoute au même emplacement, octet pour octet, après vérification (marque, somme, contenu,
  numéro qui suit, position attendue). Les emplacements des versions sont donc les mêmes des deux
  côtés : les clients qui en ont en cache se rattachent au secours promu sans rien relire
  (`db reconnect:` ; `DbStoneLog access:` refuse un coordinateur à qui manquent des commits vus).
  Un répertoire vide part du premier commit ; après un segment rendu par le GC que le secours n'a
  pas lu, ou un compactage hors ligne, il repart d'une copie.
- Lectures à chaud : la base du répertoire du secours (`standby db`) relit les trames ajoutées au
  début de chaque transaction, comme pour un autre processus. Suivi continu (`start`/`stop`,
  panne notée dans `lastError` et réessayée), `promote` lit ce qui reste si le coordinateur
  répond encore puis ouvre un `DbStone` sur le répertoire.
- Droits : seuls l'administrateur et le groupe `replication` lisent les trames brutes.
- Restauration : `ObjectDB restore: rép to: dest commit: | tag: | time:` copie les segments
  jusqu'à la fin du commit voulu (le dernier coupé là), sans les points de reprise, avec les
  étiquettes d'avant lui, les utilisateurs et les droits ; la copie est une base ordinaire.
  Refusée avant `restorableFrom` : le GC note le dernier commit au moment où il rend un segment
  (les versions relogées depuis ce segment sont dans des trames d'avant lui ; une restauration
  plus ancienne les perdrait), fichier `restorable`.
- Pas fait : bascule automatique (élection, témoin) : `promote` est appelé par l'exploitant ou
  un superviseur ; les segments rendus par le GC du coordinateur ne sont pas rendus chez le secours.

Tests : `tests/stl/66-db-standby.st` — secours d'un répertoire vide sur plusieurs segments,
position identique, lectures à chaud, trame altérée refusée sans rien écrire, suivi continu,
droits de la réplication, position fausse, bascule avec un client rattaché qui lit et écrit,
restauration à un commit, une étiquette, une heure, copie restaurée modifiable et vérifiée,
refus (commit inconnu, avant l'horizon, étiquette inconnue, destination existante) ; aussi sous
les quatre variantes. Cliquet `#serviceMethods` 814 → 823.

## Base objet serveur, étape 10 : moniteur, guide, application web servie par les gems (#294, 2026-12-17)

`89-dbweb.st`, guide `docs/odb-serveur.md`.
- Moniteur : `stone monitor` (dernier commit, commits servis, conflits, clients, bail, file,
  abonnés, résumés gardés, objets verrouillés et attentes, droits), `pool monitor` (gems, libres,
  requêtes, remplacées), `server monitor` ; `odb monitor` au shell ou au bureau rend ceux de la VM.
  Compteurs du coordinateur notés dans `appendFrame:for:`.
- `DbWebServer on: pool app: 'Classe'` : HTTP/1.1, une requête par connexion, chacune faite par une
  gem libre (`Classe respond: db method: path: body:` → {statut. type. corps}) ; GET/HEAD en
  lecture, le reste dans une transaction ; la classe est du code de la base (`db deploy:`), que les
  gems chargent avant la requête. Requête non fiable : en-tête ≤ 16 Ko et 100 lignes, corps
  ≤ 1 Mo par Content-Length seul, délai de lecture (408), méthode, chemin et en-têtes vérifiés ;
  refusée sans déranger de gem. Réponse de l'application vérifiée (500 sinon).
- Piège retrouvé : `[… s := srv accept. [self serve: s] fork …] whileTrue` : `s` est la même
  variable à chaque tour (boucle en ligne), les processus lisaient la connexion suivante ; lancer
  par une méthode (`spawn:`). Ajouté à AGENTS.md avec `quotedLiteral` (le préchauffage des gems
  citait encore sa source par `printString`, corrigé).
- Transparence (`DbStub` en classe interceptante) : attend l'épique #259, noté dans le guide.

Tests : `tests/stl/66-db-web.st` — POST et GET servis par deux gems, base à jour, HEAD (longueur de
GET), 404, erreurs de l'application (500), requêtes refusées sans gem (méthode, chemin, ligne,
longueurs, chunked, en-tête trop grand, corps incomplet, en-tête mal formé, rien d'envoyé : 408),
moniteurs et `odb monitor` ; aussi sous les quatre variantes.
