# Migration hors ligne des images (épique #70)

Ouvrir une ancienne image et la faire passer à la dernière version **sans l'exécuter**, comme le disque d'une machine virtuelle. Étapes #71 à #80.

## Étape 0 (#71) : inventaire, périmètre, décisions (2026-12-14)

### Ce que contient une image aujourd'hui
`src/image.rs` (format `STIMAGE2`), écrite par `st/90-boot.lisp` juste après le chargement du noyau, jamais pendant l'exécution :

| Partie | Contenu | Dépend de |
|---|---|---|
| en-tête | marque, **empreinte du programme** (code compilé du runtime, réglages, noms des sources) | tout le programme `st` |
| état de la VM hors mémoire | vecteurs d'interruption, tranche, touche d'interruption, horloge | VM |
| code modifié depuis la compilation | instructions remplacées (`CODE_PATCH`) et ajoutées (`CODE_APPEND` : unités Lisp compilées à chaud, traductions du JIT des méthodes), état du service de compilation | runtime Lisp compilé |
| mémoire | pages non nulles de `[0, fin)` hors zones sautées (demi-espace inactif, fin libre du tas) | **disposition de la mémoire du runtime Lisp** (adresses des globales, des fonctions, du tas Lisp) |

Mesures sur l'image du binaire `st` (noyau chargé ; `bench/image-inventory.sh`) :
- sans les caches de l'écran natif (`ST_NO_WARMUP=1`) : image **25,4 Mo**, objets Smalltalk vivants **13,9 Mo** ; avec eux (image par défaut) : 31,5 Mo et 19,8 Mo ;
- 915 classes, 15 197 méthodes dans les dictionnaires, 22 638 `CompiledMethod` avec les blocs, ≈ 11 400 symboles, 2 processus ;
- le reste de l'image (≈ 11,5 Mo) est de la mémoire du runtime Lisp : tables, chaînes, unités compilées à chaud, caches.
- runtime : 739 globales Lisp et 1 141 fonctions ; le GC en connaît **63 racines** (`roots-map!`, `st/15-gc.lisp`), plus `st-roots` et la table des symboles.

Ce qui relie les objets Smalltalk au runtime Lisp :
- les **racines** : 63 globales Lisp qui désignent des objets (`nil`, classes amorcées, globales, processus, sémaphores…) ;
- des **tables Lisp qui désignent des objets** : table des symboles (`sym-table`, chaîne → symbole), index des globales (`glob-index`, `glob-names`), cellules faibles (`weak-cells` : les `WeakRef` n'en gardent que le numéro), cache de méthodes (vidé à chaque collecte complète) ;
- des **entiers que le runtime interprète** : `jitState` d'une `CompiledMethod` (entrée de la traduction dans le code de la VM), numéros de primitive (`st/21-primtable.lisp`), numéros des bytecodes (`st/20-bytecode.lisp`) ;
- les champs que le runtime lit **à place fixe** : classes (`[super][méthodes][format][champs fixes][nom][classe désignée][ivars][cvars][nombre de méthodes]`), `CompiledMethod`, `Context`, `BlockClosure`, `Process`, `Association`, `Character`.

Les objets eux-mêmes se décrivent : en-tête `[classe][oid][méta]` (méta = taille << 8 | format, bits gelé, utilisé, surveillé…), entiers et flottants immédiats étiquetés, dictionnaires de méthodes hachés par l'**oid** des sélecteurs (recopié tel quel, donc valide après un déplacement).

### Ce qui change d'une version à l'autre (historique : 586 commits depuis le 2026-11-08)
| Couche | Commits qui la touchent | Effet sur une image |
|---|---|---|
| runtime Lisp (`st/*.lisp`) | 203 (134 sur les 30 derniers jours) | toute modification change l'empreinte : l'image est refaite |
| noyau Smalltalk (`st/kernel`) | 404 | idem (sources dans l'empreinte) ; contenu des classes |
| variables d'instance du noyau | ≈ 344 commits touchent une ligne `\| a b \|` | forme des instances |
| modèle objet (`st/10-object.lisp`) | 46 ; dont classes amorcées et ordre de leurs champs : ≈ 11 | contrat des objets |
| racines du GC | 16 | contrat runtime ↔ objets |
| bytecodes (`st/20-bytecode.lisp`) | 17, dont 7 ajouts d'opcodes (toujours à la fin : 34 opcodes) | méthodes |
| primitives (`st/21-primtable.lisp`) | 4 (table déclarée récente) | méthodes à primitive |
| compilateurs Smalltalk | 51 | code produit |
| instructions de la VM (`src/instr.rs`) | 20 (encodage stable, ajouts à la fin) | code ajouté seulement |
| format d'image (`src/image.rs`) | 7 | format |

Conclusion : la **mémoire du runtime Lisp change presque à chaque commit** (une fonction ajoutée déplace toutes les adresses), alors que le **contrat entre runtime et objets** (disposition des objets, champs à place fixe, racines, opcodes, primitives) change rarement et toujours par ajout. Migrer la mémoire Lisp est hors de portée (mots sans type : rien ne dit qu'un mot est une adresse) ; migrer les objets est faisable, ils se décrivent.

### Décisions
1. **Deux sortes d'images.** L'**image cache** reste ce qu'elle est (vidage de la mémoire, lié à l'empreinte du programme, jetable, refaite en silence). L'**image préservée** est un format nouveau : le **graphe des objets Smalltalk** et ses racines nommées, indépendant de la disposition du runtime Lisp. Jamais supprimée automatiquement, jamais refaite en silence.
2. **Le contrat runtime ↔ image est une donnée versionnée** (étape 1) : en-tête des objets, étiquettes des immédiats, formats, champs à place fixe des classes connues du runtime, liste ordonnée des racines, opcodes, table des primitives, hachage des dictionnaires de méthodes. Une description par version dans le dépôt ; un test cliquet échoue si le runtime ne correspond plus à la description de sa version.
3. **Le runtime n'est jamais migré, il est reconstruit.** Charger une image préservée = démarrer le runtime du programme courant, puis **importer** le graphe d'objets : recopie avec relocalisation, racines posées par leur nom, tables Lisp dérivées reconstruites (symboles, index des globales, cellules faibles), caches vidés, traductions du JIT oubliées (`jitState`), oid suivant au-delà du plus grand importé. C'est le code de l'**hôte** qui fait ce travail : rien du code de l'image n'est exécuté avant la fin de l'import. Ensuite une image cache est écrite comme aujourd'hui.
4. **Les outils sont en Smalltalk** (choix de l'utilisateur), dans une image hôte qui manipule l'image cible comme une donnée : lecteur, miroirs, vérificateur, écrivain, opérations structurelles, commandes `st image …` et outil du bureau. Les objets de la cible ne sont jamais des objets de l'hôte : tout passe par les miroirs, sur les octets du fichier. Le lecteur traite ces octets comme une donnée non fiable (tailles bornées, erreurs du format seulement, fuzz). Restent hors du Smalltalk : le conteneur de fichier que la VM écrit déjà (`src/image.rs`, son en-tête) et l'import du graphe par le runtime (code de l'hôte, en Lisp). Ce qui demande de la sémantique (étape 7) passe par une étape explicite : réimplémentation dans l'outil, exécution isolée dans une VM à part, ou migration différée au premier démarrage.
5. **Périmètre** : sont préservées les images que l'utilisateur nomme (`st image snapshot`, `Smalltalk snapshot:`), avec leurs processus suspendus (étape 6). Les images caches de l'empreinte restent jetables : une ancienne image cache (`STIMAGE2`) n'est pas migrable (elle ne décrit pas la disposition de son runtime) et n'a pas à l'être, c'est un cache.
6. **Mémoire Lisp attachée à des objets** (cellules faibles, tampons hors du tas) : l'export la traduit quand elle a un sens (cellules faibles : numéro → objet), sinon le contrat la déclare perdue au démarrage (ressources de l'hôte : fichiers, sockets, VM enfants, comme après tout redémarrage).

### Questions de l'épique, réponses
- *Runtime Lisp compilé dans l'image* : on ne relocalise pas ses adresses, on ne les garde pas : l'image préservée n'en contient aucune (décision 3). Les seuls entiers du tas qui désignent du code (`jitState`) sont remis à zéro à l'import.
- *Image préservée et journal des changements* : l'image préservée porte sa position dans le journal (`~/.st_changes`) ; au démarrage, seul ce qui suit est rejoué (étape 9).
- *Binaire Rust ou Smalltalk* : en Smalltalk, dans l'image hôte, par des miroirs sur les octets de la cible (lecteur, vérificateur, écrivain, opérations structurelles, recompilation par le compilateur de l'hôte) ; exécution isolée dans une VM enfant (étape 7).

### Corpus
Aucune image d'une version passée n'est lisible hors ligne (décision 5). Le corpus commence donc avec le format préservé : une image par version du contrat, produite par le programme de cette version et gardée dans le dépôt (petite : noyau réduit), plus une image du noyau entier produite à chaque build en CI (étape 8). Script de l'inventaire : `bench/image-inventory.sh` (mesures ci-dessus).

### Ordre des étapes
1. Contrat versionné et en-tête extensible (#72).
2. Export du graphe d'objets par le runtime, lecteur hors ligne et miroirs (#73).
3. Vérificateur, écrivain, import par le runtime, journal de migration (#74) : aller-retour complet.
4. Changelog et opérations structurelles (#75).
5. Méthodes : recompilation par l'hôte, traducteur de bytecodes, références au runtime (#76).
6. Processus suspendus : instantané pris pendant l'exécution, tables de pc et d'emplacements (#77).
7. Migrations sémantiques (#78).
8. Commande, politique de compatibilité, corpus en CI, guide (#79).
9. Instantanés : arbre, méta-informations, stockage adressé par contenu (#80).

## Étape 1 (#72) : format versionné, contrat décrit comme une donnée (2026-12-14)

**Lecture et écriture en Smalltalk** (demande de l'utilisateur) : le format des images préservées est lu et écrit par le noyau (`st/kernel/88-image.st`), pas par la VM. La VM ne connaît que son image cache (`STIMAGE2`, inchangée : c'est elle qui démarre le Smalltalk, elle ne peut pas venir de lui).

- **Fichier** (`ImageFile`, extension `.stimage`) : marque `STPRESV1`, en-tête de champs (`ImageHeader` : clé u16 + octets, valeur u32 + octets), sections nommées (u64 de longueur), somme : SHA-256 des SHA-256 de chaque bloc de 1 Mio de ce qui précède. Une image du noyau fait ≈ 20 Mo et le tas des harnais en a 64 : l'image s'écrit par blocs (`ImageSink`, une section peut être produite à l'écriture : `ImageSectionWriter`, taille connue d'avance), se relit par pages de 64 Kio gardées (`ImageFileSource`, op `READ_AT`) et se vérifie bloc par bloc ; une image lue laisse ses sections dans le fichier (`extentOf:`, `source`), jamais chargée en entière. Un lecteur ignore les clés et sections inconnues. `ImageFile headerOf:` lit l'en-tête seul, par morceaux (4 Ko, puis ×4), sans lire le reste : comme `qemu-img info`. Toute taille lue est bornée par ce qui reste (un nombre de champs forgé ne fait rien allouer) ; toute erreur est une `ImageFormatError`.
- **Clés** : `format`, `kind` (`preserved` ; l'image cache est l'autre sorte), `contract` (version), `contract-description` (texte complet), `platform` ; les suivantes (programme, noyau, tas, filiation des instantanés) s'ajoutent sans changer de format.
- **Jamais remplacée en silence** : `writeTo:` refuse un fichier existant ; `writeTo:replacing: true` est l'opération explicite d'un outil ; écriture dans `…tmp` puis renommage. Les images caches (`.img`) restent seules à être élaguées par la CLI.
- **Contrat** : le runtime le décrit lui-même (`st/88-image.lisp`, `image-contract-into!`), lu depuis le Smalltalk par le miroir du Lisp existant (prim 245, requête 24 : aucune primitive nouvelle) : `ImageContract current`. Contenu : mot, en-tête des objets, bits de `meta`, étiquettes des immédiats, formats, hachage des dictionnaires de méthodes, champs à place fixe des classes de `shape-fixed?` (format, champs fixes, noms), les 63 racines dans l'ordre, les 34 opcodes et leurs opérandes, sélecteurs de `SEND_ARITH` et `SEND_SPECIAL`, 282 primitives (numéro, nom, genre, scellée). La version 1 est `st/contract/1.txt` (449 lignes).
- **Cliquet** : `image_contract_matches_its_version` (`tests/smalltalk.rs`, image partagée du binaire) compare la description à `st/contract/N.txt` et les racines décrites à celles de `roots-map!` (lu dans `st/15-gc.lisp`) ; en cas d'écart, il écrit le texte obtenu dans `N.txt.new`.
- Tests : `tests/sunit/imagefile.st` (en-tête du runtime courant, aller-retour, image de plusieurs blocs relue depuis le fichier et octet changé dans le deuxième bloc, clé inconnue gardée et ignorée, en-tête lu d'un fichier tronqué alors que l'image entière est refusée, en-tête plus long que le premier morceau, somme vérifiée, longueurs forgées, jamais remplacée, contrat) ; cible de fuzz `image` (`tests/fuzz.rs`).
- Inventaire : `#serviceMethods` 769 → 771 (`ImageFile class >> files`, seul accès aux fichiers ; `currentHeader`, qui nomme `Platform`).

## Étape 2 (#73) : export du graphe, lecteur hors ligne et miroirs (2026-12-14)

Tout en Smalltalk (`st/kernel/88-imageheap.st`).

- **Export** (`ImageWriter snapshot`) : parcours en largeur depuis les racines nommées par le contrat (valeurs lues par le miroir du Lisp, `LispEnvironment runtime globalNamed:`), objets lus par réflexion (`instVarAt:`, `basicAt:`, `identityHash`, `isReadOnlyObject`) : rien du système vivant n'est modifié. Section `objects` : les objets à la suite, dans la disposition du contrat (`[classe][oid][méta][champs]`), à partir de l'adresse `base` (4096) de l'en-tête ; section `roots` : un mot par racine (0 : vide ou transitoire). Le contrat marque les **racines transitoires** (contexte et processus actifs, pas à pas, profileur, JIT, optimiseur…) : écrites 0, posées par le runtime qui importe. Bits de méta : gelé (`isReadOnlyObject`), utilisé (classes), échappé (contextes), code d'un vat (méthodes) ; marque, remplacé et surveillé ne sont pas gardés.
- **Cohérence** : le parcours et l'écriture se font à la priorité la plus haute (aucun autre processus ne change le système entre les deux passes) ; le processus qui écrit est écrit terminé (`ctx` nil, état 5), sans sa pile qui change pendant l'écriture. Un objet apparu entre les passes : `ImageFormatError` (jamais une image fausse). Mandataires refusés (stub de la base objet, `MembraneRef`).
- **Immédiats** : SmallInteger `2n + 1` ; SmallFloat64 et BoxedFloat64 par leurs bits IEEE, calculés sans primitive (puissances de deux exactes, sous-normaux, ±0, infinis, NaN) puis codage Spur 64 bits (`ImageWords`).
- **Lecteur** (`ImageHeap`) : guidé par le contrat gardé dans l'image (version 1 seulement ; une autre est refusée), mots lus à la demande par pages de 64 Kio (`ImageFileSource wordAt:`), index des objets fait une fois (adresses et classes), dichotomie pour retrouver un objet. Miroirs : `ImageObjectMirror` (classe, oid, format, taille, gelé, champs décodés, octets), `ImageClassMirror` (nom, superclasse, variables, méthodes), `ImageMethodMirror` (sélecteur, arguments, littéraux, bytecodes, source), `ImageContextMirror`, `ImageProcessMirror` (priorité, état, nom, pile). Seuls les immédiats, `nil`, `true` et `false` sortent comme valeurs : jamais un objet de la cible mêlé à ceux de l'hôte. Inspection : `ImageInspector` (`classNames`, `instanceCountOf:`, `processes`, `methodSource: 'Classe>>sel'`, `report`).
- **Coût** : un envoi de message coûte ≈ 800 instructions de la VM. Deux mécanismes génériques existants évitent de traiter les octets un à un : la copie d'octets entre objets d'octets (prim 96, `primReplaceFrom:to:with:startingAt:`) — un mot passe par les octets du grand entier `2^64 + w`, un objet d'octets est copié d'un coup — et une table d'adresses à adressage ouvert sur l'oid (`ImageAddressTable`, oid dispersé par multiplication : un `IdentityDictionary` coûtait ≈ 5 000 instructions par recherche, une suite d'oids consécutifs faisait de longues grappes). Mesures (noyau du harnais, 190 792 objets, ≈ 20 Mo) en temps virtuel (100 instructions par µs) : parcours 1 038 s → 128 s, écriture 624 s → 209 s, index 250 s → 94 s, classes 488 s → 24 s ; ≈ 35 s réelles pour le test. Pistes : moins d'envois par mot (écriture en ligne), image de l'hôte écrite par un processus à part.
- Pas encore : cellules faibles (une `WeakRef` ne garde qu'un numéro de la table Lisp : sa cible n'est pas écrite), objets surveillés par la base objet.
- Tests : `tests/sunit/imageheap.st` (immédiats aux bornes, mêmes classes que le système vivant, mêmes sélecteurs, variables, superclasse et sources, mêmes processus (sauf celui qui écrit) avec leur pile, nombre de métaclasses, rapport, octets forgés) ; cible de fuzz `imageheap`. Inventaire : `#serviceMethods` 771 → 772 (`ImageWriter >> processor`).
