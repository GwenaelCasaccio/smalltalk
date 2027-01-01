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

## Étape 3 (#74) : vérificateur, réécriture, journal, import par le runtime (2026-12-14)

Outils en Smalltalk (`st/kernel/88-imageverify.st`) ; seul l'import est dans le runtime (`st/88-image.lisp`, prim 360).

- **Vérificateur** (`ImageVerifier on: heap`, `verify` : la liste des problèmes, au plus 20 ; `check` : `ImageFormatError` avec le premier). Chaque objet tient dans la section et a une méta possible (pas de bloc libre, ni marque, remplacé ou surveillé) ; chaque pointeur désigne le début d'un objet (un octet par mot de la section) ; chaque instance a la forme de sa classe (format, champs fixes ; la classe est une classe ou une métaclasse) ; en-têtes des méthodes avec les règles de leur installation par le runtime (`method-verify!` : arguments et temporaires de 0 à 255, pile jusqu'à 1000, primitive entière, bytecodes de 1 à 65 535 octets, littéraux, sélecteur, classe) ; contextes (méthode, envoyeur, pile dans ses bornes) ; processus ; symboles et globales uniques, globales contiguës (le runtime refait sa table jusqu'au premier nil) ; table des caractères ; racines indispensables présentes (marquées `required` dans le contrat), racines transitoires vides, racines de classes de même nom que celles du runtime qui lit ; cellules faibles. Messages précis : `image: object at 12345 (oid 678, an instance of Array): field 3 does not designate an object`.
- **Réécriture** (`ImageRewriter`) : nouvelle image au format courant. Sans réordonner, la section est recopiée par blocs de 1 Mio ; avec `order:` (une permutation, vérifiée), chaque objet reçoit une nouvelle adresse et chaque pointeur (classes, champs, racines, cellules faibles) passe par la **table des emplacements**, des plages d'objets contigus qui bougent ensemble (`#(ancienDébut ancienneFin nouveauDébut)`, dichotomie) : quelques plages quand peu d'objets bougent, au lieu d'une table par objet (190 000 entrées : le tas du harnais n'y suffisait pas). Les oids (hash d'identité) sont recopiés. Écriture dans un temporaire puis renommage ; jamais à la place de l'image lue ni d'une image existante ; les sections inconnues sont recopiées.
- **Journal de migration** (`ImageJournal`) : une entrée par écriture (`migration n`, `from` empreinte de l'image lue, `format` et `contract` avant et après, chaque `step`, `objects n moved m`), gardé dans l'image (section `journal`, avec les entrées des écritures précédentes) et à côté (`….journal`, plus `digest` de l'image écrite).
- **Comparaison** (`ImageComparison of:with:`) : objet par objet par oid ; même classe (par son oid), même méta, mêmes champs (pointeurs par l'oid de l'objet désigné) ; objets changés, absents d'un côté ou de l'autre.
- **Cellules faibles** : l'écrivain ajoute la section `weak` (paires rang de la cellule, cible ; une cible tenue seulement par des `WeakRef` est morte) ; l'import refait la table de la VM : une `WeakRef` garde sa cible (limite de l'étape 2 levée).
- **Import par le runtime** (`ImageLoader install: chemin thenEvaluate: texte`) : le Smalltalk lit l'image, exige le contrat du runtime (une autre version se migre d'abord), la vérifie, puis passe ses sections à la prim 360 (genre 10, `ImageLoader >> primInstall:roots:weak:source:`). Le runtime refait les seuls contrôles qui gardent sa mémoire (objets entiers, pointeurs vers des débuts d'objets, racines indispensables, cellules faibles) avant de rien changer ; sans texte (`source: nil`), il ne fait que ces contrôles (`ImageLoader checkFile:`, fuzz). Sinon, après une collecte complète (l'objet d'octets lu est dans l'ancien tas, qui ne bouge pas), les objets sont **installés là où sont leurs octets** : l'objet d'octets devient une chaîne vide suivie des objets de l'image, chaque pointeur décalé ; racines posées par leur nom (adresses des globales Lisp, `dbg-globals`) ; tables du Lisp refaites (symboles, globales, processus prêts, cellules faibles, `next-oid`), processus terminés retirés (celui qui a écrit), `jitState` des méthodes remis, liens de l'optimiseur défaits, caches vidés, contextes de l'ancien tas mémorisés. L'exécution continue dans un processus principal neuf qui envoie `installed: texte` à la globale `ImageLoader` de l'image ; la valeur finit l'évaluation qui a demandé l'import (le chargeur d'un fichier continue alors dans le nouveau monde, avec le compilateur Lisp ; avec celui en Smalltalk, le chargement est fini). Le monde d'avant n'est plus désigné que par l'exécution interrompue : la collecte le rend. Le chargeur en Smalltalk exécute chaque `Eval` dans un `run!` imbriqué (prim 242), qui reprenait ensuite le chargeur du monde d'avant (blocage trouvé sous `STL_COMPILER=smalltalk`) : l'import change l'époque des `run!` (`run-epoch`, `st/30-interp.lisp`), et un `run!` pendant lequel elle a changé arrête aussi ceux qui l'englobent en leur rendant sa valeur. La valeur du texte évalué devient celle de l'évaluation interrompue : pour le chargeur d'un fichier en Smalltalk, le résultat du chargement (`true` : réussi).
- **Coût** (noyau du harnais, 190 792 objets, temps virtuel) : vérification 237 s → 134 s (lecture par fenêtres de 1 Mio converties en `ByteArray` : `at:` y rend un entier ; travail par objet dans une méthode à part, que le JIT des méthodes traduit — la boucle, une seule activation, resterait interprétée ; tests des champs en ligne) ; recopie 105 s → 5 s (le nombre d'objets vient de l'en-tête au lieu de l'index) ; analyse du contrat 1,4 s, faite une fois (`ImageContract Current`, partagée ; lignes rangées par premier mot). Réécriture qui déplace tous les objets : 354 s, comparaison : 743 s (≈ 75 s réelles ensemble) : les tests les font sur une petite image (`ImageBuilder minimal`, ≈ 400 objets, la plus petite image saine du contrat : classes des racines indispensables, métaclasses, noms, nil, true, false, caractères, globales).
- Tests : `tests/sunit/imageverify.st` (image minimale saine ; champ hors des objets, classe qui n'en est pas une, forme de la classe, immédiat invalide, bloc libre, racines indispensables et objets spéciaux, symboles et globales en double, en-tête de méthode : chacun avec son message ; contrôles du runtime d'accord ; recopie avec journal (deux écritures), original jamais remplacé ; objets réordonnés : image saine, comparaison identique ; changements trouvés ; autre contrat refusé) ; `tests/stl/88-imageinstall.st` (système entier écrit, recopié, vérifié et importé : globale changée après l'écriture revenue, `WeakRef` gardée, objets, compilation, symboles, collecte, une suite de tests écrite avant l'image passe dans le monde importé ; ≈ 30 s réelles) ; cible de fuzz `imageverify` (section forgée à partir de l'image minimale : le vérificateur ne rend que des problèmes, et ce qu'il accepte, le runtime l'accepte).
- Inventaire : `#serviceMethods` 772 → 773 (`ImageLoader class >> installed:`, qui nomme `Compiler`), `#writtenClassVariables` 200 → 201 (`ImageContract Current`), `#primitiveMethods` 315 → 316 (prim 360). Contrat : racines `required`, primitive 360 (version 1, pas encore publiée).
- Pas encore : processus repris là où ils étaient (le processus qui écrit est terminé : étape 6), objets surveillés par la base objet ; une image d'un autre contrat (étapes 4 à 8).

## Étape 4 (#75) : changelog et opérations structurelles (2026-12-14)

Tout en Smalltalk (`st/kernel/88-imagezmigrate.st`, chargé après `88-imageverify.st` dont il étend la réécriture), sur les octets d'une image lue : rien de la cible n'est chargé ni exécuté.

- **Éditeur** (`ImageEditor`, sous-classe d'`ImageRewriter` : même journal, mêmes sections, jamais à la place de l'original). Les objets gardent leur adresse ; les champs changés sont des retouches (mots, octets de même taille) appliquées à l'écriture. Un objet qui change de taille (instance d'une classe dont les variables changent) est **recopié à la fin**, avec son oid et ses bits (gelé, utilisé, échappé) ; sa place devient un `ByteArray` de même taille que plus rien ne désigne, rendu par la première collecte après l'import. Chaque pointeur vers un objet recopié est réécrit à l'écriture (table des objets déplacés, bornée par la plus petite et la plus grande adresse : la plupart des mots sont écartés par deux comparaisons). Les objets nouveaux (symboles, tableaux des variables, tables de méthodes, chaînes) sont ajoutés à la fin, avec des oids neufs (après le plus grand de l'image). Les adresses de l'image ne bougent donc pas : une comparaison (`ImageComparison`) ne voit que ce qui a changé.
- **Opérations**, chacune refaisant le travail que des envois de messages feraient dans le système vivant :
  - `renameClass:to:` : le nom de la classe, la clé de sa liaison dans les globales (la même association : le code qui la désigne suit), un symbole ajouté s'il n'existe pas (la table des symboles du runtime est refaite à l'import, depuis les symboles du tas) ;
  - `addInstanceVariable:to:at:`, `removeInstanceVariable:from:`, `migrateClass:using:` passent par `reshape:names:values:` : la classe et ses sous-classes (variables, `fixed`), toutes les instances (champs de même nom gardés, les autres à nil ; partie indexée recopiée), et le code de ces classes, blocs compris : indices de `PUSH_IVAR`/`STORE_IVAR` réécrits, et le champ `primitive` des **méthodes rapides** (`^x`, `x := a` : lecteur ou écrivain de la variable i, codé −2 − i ou −1000 − i ; codage ajouté au contrat, ligne `quick`, trouvé par le test du système entier : un lecteur gardait l'ancien indice). Refus : une méthode qui se sert d'une variable retirée (message avec la méthode), une version optimisée (`PUSH_IVAR_OF`), une variable héritée déplacée, un nom en double, une classe dont le runtime fixe la forme (lignes `class` du contrat), une classe qui ne contient pas de pointeurs. Toutes les vérifications sont faites avant le premier changement ;
  - `renameInstanceVariable:to:in:` : les noms seulement ;
  - `replaceLiteral:with:in:` (méthode et ses blocs ; valeurs : entier, `#symbole`, `'chaîne'`, nil, true, false, `@Globale` = sa liaison), `moveMethod:to:` (tables refaites, classe de la méthode et de ses blocs ; les variables lues doivent être les mêmes aux mêmes places), `removeMethod:`, `root:put:` (objet spécial ; une racine transitoire est refusée).
- **Migrations déclarées** (`shapeMigrations`, `docs/history.md`) réutilisées : `migrateClass: 'Personne' using: Personne` cherche le chemin de la forme de l'image à celle de la classe de l'hôte et applique les blocs à chaque instance ; un champ qui désigne un objet de la cible y est un `ImageValueRef` opaque (seuls les immédiats, nil, true et false sont des valeurs) : un bloc qui ne fait que déplacer ou calculer sur des entiers marche hors ligne, un bloc qui envoie un message à un objet de la cible échoue (`MigrationError`) : c'est une migration sémantique (étape 7).
- **Étapes** (`ImageMigrationStep`, à la Liquibase) : un texte, `step a b nom` puis une instruction par ligne (`require class X ivars …`, `require absent class X`, `require method X>>m`, `require root r`, puis les opérations ; `--` commente). Préconditions toutes vérifiées avant la première opération (version de l'image comprise : clé `schema` de l'en-tête, 0 sans elle) ; empreinte = SHA-256 du texte canonique (il se relit en lui-même), notée au journal avec les versions (`changelog a b empreinte nom`) ; la version produite va dans l'en-tête. **Changelog** (`ImageChangelog`) : les étapes à la suite (chacune part de la version où finit la précédente) ; `migrate: source to: cible` vérifie l'image de départ, applique les étapes qui manquent, écrit et **vérifie** (`ImageVerifier check`) l'image de chaque étape, efface les intermédiaires ; jamais une image existante. Les classes de l'hôte dont les migrations déclarées servent (`migrate class X`) sont données par celui qui applique (`hostClasses:`) : le noyau ne les cherche pas dans `Smalltalk`.
- **Coût** (noyau du harnais, temps virtuel) : inventaire (oid le plus grand, métaclasses, symboles) 39 s ; renommage 5 s ; variable ajoutée à une classe (passage sur les en-têtes pour trouver les instances) 31 s ; écriture de l'image modifiée (fenêtres de 1 Mio réécrites sur place, travail par objet dans une méthode traduite par le JIT) 70 s ; vérification 136 s ; écriture du système 321 s.
- Tests : `tests/sunit/imagemigrate.st` (16 tests sur l'image minimale plus Point et Point3D, méthodes normales et rapides, instances : chaque opération, ses refus et ses messages, deux changements de forme dans une même édition, migrations déclarées, migration sémantique refusée, texte des étapes, préconditions, changelog de deux étapes appliqué et vérifié) ; `tests/stl/88-imagemigrate.st` (système entier : trois étapes — classe renommée et littéral remplacé, variable ajoutée à une classe qui a une sous-classe, méthode déplacée et variable renommée — puis import : instances et code suivent, ancien nom absent, compilation avec la variable nouvelle, collecte ; ≈ 80 s réelles) ; cible de fuzz `changelog` (lecture qui ne lève que `ImageMigrationError`, texte canonique qui se relit en lui-même).
- Pas encore : la recompilation des méthodes par le compilateur de l'hôte et la traduction des bytecodes (étape 5), les migrations sémantiques (étape 7), la commande (étape 8). Les registres du Smalltalk qui nomment une classe par son nom (catégories, historique des classes) gardent l'ancien nom après un renommage.

## Étape 5 (#76) : méthodes et runtime (2026-12-14)

En Smalltalk (`st/kernel/88-imagezrecompile.st`, après `88-imagezmigrate.st` dont il étend l'éditeur) ; le runtime ne change pas : l'image ne désigne aucune fonction du Lisp (primitives par numéro, traduites par leur nom ; `jitState` remis à l'import, étape 3).

- **Recompilation croisée** : la source d'une méthode de l'image est compilée par le compilateur de l'hôte (`ImageCrossCompiler`, sous-classe de `StCompiler`) contre la classe de l'image : ses variables d'instance (côté classe : celles de la métaclasse), ses variables de classe (chaîne des superclasses), les globales de l'image ; un nom inconnu de l'image est une erreur (`strict`, rien n'est créé). Une liaison de l'image est vue par le compilateur comme un `ImageBinding` (son adresse ; dédoublonné comme les littéraux de l'hôte, par identité). La CompiledMethod obtenue est recopiée en objets de la cible (`exportMethod:in:seen:` : entiers, flottants immédiats et en boîte, grands entiers, caractères par la table de l'image, symboles internés dans l'image, chaînes, tableaux, `ByteArray`, blocs, liaisons ; la liaison `Array` des accolades devient celle de l'image), gelée comme le runtime gèle une méthode installée (méthode, bytecodes, littéraux, lignes, noms) ; elle remplace l'ancienne dans la table de la classe (`recompile:`, `recompileClass:translator:`) ou s'y ajoute (`compile:in:`, la table refaite si le sélecteur est nouveau).
- **Comparaison** (`differenceBetween:and:`) : en-tête, bytecodes, primitive, littéraux par valeur (blocs comparés de même, symboles et liaisons par identité), lignes et noms des temporaires ; ni `jitState` ni source. Des classes du noyau compilées par le compilateur Lisp (amorce) et recompilées par celui en Smalltalk donnent les mêmes méthodes : les deux compilateurs s'accordent aussi hors ligne.
- **Traduction des bytecodes** (`ImageBytecodeTranslator from: ancienContrat to: nouveau`, `ImageEditor >> translateCodeTo:` et `translateCode`) pour les méthodes sans source : opcodes et primitives renumérotés par leur nom (lignes `opcode` et `primitive` des deux contrats ; un opcode disparu, un changement d'opérandes ou une primitive disparue : refus avec la méthode), tableaux indexés par l'opcode (une table de hachage par octet coûtait trop sur tout le code du système), bytecodes retouchés seulement s'ils changent. Changements du code produit : le champ `primitive` des méthodes rapides est calculé (comme `quick-kind` du générateur) quand le contrat de départ n'a pas la ligne `quick`, remis à 0 dans l'autre sens ; un `SEND_SPECIAL` devient un `SEND` vers un contrat qui ne l'a pas (même effet : la primitive est atteinte par la recherche). L'inverse ne se déduit pas des bytecodes : le compilateur garde `SEND` dans les cascades et les accolades même pour `at:put:` ; un `SEND` traduit reste un `SEND`, et la recompilation depuis les sources redonne le code du compilateur courant. L'image écrite porte le contrat d'arrivée (`contract-description` dans l'en-tête quand ce n'est pas celui du runtime) ; une image d'un autre contrat ne s'écrit qu'après la traduction de son code.
- **Instructions du changelog** : `add method Classe 'source'`, `recompile method Classe>>sel`, `recompile class Classe`, `translate code`.
- Tests : `tests/sunit/imagerecompile.st` (8 tests sur l'image minimale plus `Point`, méthodes compilées dans l'image depuis leurs sources : même code que le compilateur de l'hôte, noms inconnus de l'image, recompilation qui redonne les mêmes méthodes, différences trouvées, aller-retour par un contrat plus ancien — sans `SEND_SPECIAL`, opcodes suivants renumérotés, sans méthodes rapides —, primitive renumérotée par son nom, opcode et primitive disparus refusés, instructions du changelog) ; `tests/stl/88-imagerecompile.st` (système entier : six classes, dont `OrderedCollection`, `Dictionary`, `Interval`, `Fraction`, recompilées sans aucune différence ; tout le code traduit vers le contrat ancien puis revenu, plus aucun `SEND_SPECIAL` hors de la classe recompilée, une méthode ajoutée ; l'image vérifiée, importée, passe la suite de tests écrite avant elle ; ≈ 60 s réelles, de même sous `STL_COMPILER=smalltalk`) ; cible de fuzz `changelog` étendue aux instructions nouvelles.
- Pas encore : un contrat ancien réel (la version 1 est la première : le test fabrique son prédécesseur) ; les versions optimisées (`PUSH_IVAR_OF`) sont traduites comme les autres opcodes, jamais recompilées (l'import défait leurs liens, l'optimiseur les refait).

## Étape 6 (#77) : contextes et processus suspendus (2026-12-14)

En Smalltalk, dans l'éditeur (`st/kernel/88-imagezrecompile.st`) ; le runtime reprend déjà les processus d'une image importée (étape 3 : processus prêts refaits, ceux qui attendent restent dans leurs sémaphores).

- **Traduction** (étape 5) : elle ne change ni la longueur des instructions ni la place des temporaires, et retouche les méthodes sur place ; un contexte arrêté dans du code traduit reprend tel quel.
- **Méthode remplacée** (`recompile:`, `recompileClass:translator:`, `compile:in:`, instruction du changelog) : ses activations, contextes et fermetures de la méthode et de ses blocs, sont recensées par un parcours du tas au premier besoin (`activationsOf:`). L'ancien code et le nouveau sont **alignés** instruction par instruction (`align:with:into:`). Ils sont équivalents quand :
  - les opérations sont les mêmes (`SEND` et `SEND_SPECIAL` comptent pour une seule) ;
  - les littéraux, sélecteurs et liaisons ont la même valeur ;
  - les temporaires correspondent par leur nom ;
  - les sauts vont vers la même instruction ;
  - les blocs sont équivalents, alignés de même.

  L'alignement donne, par méthode et par bloc, la **table des pc** (début de chaque instruction et fin) et la **table des emplacements** (temporaire par son nom ; une méthode qui a des blocs garde ses places, car leurs `PUSH_OUTER` les désignent). Chaque contexte passe alors au nouveau code : méthode, pc par la table, temporaires replacés, pile décalée. Un contexte qui change de taille est recopié à la fin, comme une instance (étape 4). Chaque fermeture passe au nouveau bloc.

  Sans équivalence, les activations **gardent l'ancienne version**, hors de la table de la classe : elle vit jusqu'à la fin de la dernière activation et la collecte la rend. Un contexte arrêté entre deux débuts d'instruction est refusé. Le journal note `moved n activations of X>>m` ou `kept X>>m for n activations`.
- La table des pc est l'identité tant que deux instructions équivalentes ont la même longueur, ce qui est le cas de toutes celles du contrat 1. Elle est générale pour un contrat futur qui changerait une longueur ; le traducteur, lui, refuse aujourd'hui un changement d'opérandes.
- **Écriture**, piège trouvé : les blocs forkés depuis le `Eval` qui écrit l'image ont pour contexte extérieur ce contexte, dont la pile change pendant l'écriture (« the system changed during the snapshot »). Les processus à préserver se lancent depuis une méthode. L'écrivain n'exclut que le processus qui écrit, pas ce qu'il partage avec les autres.
- **Tests**
  - `tests/sunit/imagerecompile.st` : 13 tests, dont 5 sur les activations, sur des contextes et fermetures construits dans l'image minimale :
    - contexte qui suit le même code ;
    - code changé qui garde l'ancienne version ;
    - temporaires déclarés dans un autre ordre, puis un de plus (contexte agrandi, pile décalée) ;
    - fermeture et contexte d'un bloc imbriqué ;
    - contexte au milieu d'une instruction refusé.
  - `tests/stl/88-imageresume.st` : cinq processus suspendus au milieu de calculs connus :
    - au milieu d'une expression, dans un bloc d'`inject:into:` ;
    - dans un bloc de `do:` à retour non local ;
    - sous `ensure:` ;
    - sous `on:do:` (l'erreur levée après la reprise est prise par le gestionnaire d'avant) ;
    - dans une méthode remplacée par un autre code.

    Le système entier est écrit, puis migré : leurs classes et `Collection`, `SequenceableCollection`, `BlockClosure`, `Semaphore` recompilées, tout le code traduit vers le contrat ancien et revenu. L'image est importée et chaque processus reprend avec le résultat attendu ; celui dont la méthode a changé finit l'ancien code, les nouveaux appels prennent le nouveau. Durée ≈ 60 s réelles, de même sous `STL_COMPILER=smalltalk`.
- **Pas encore** : les images du corpus prises au milieu de calculs, avec la commande (étape 8).

## Étape 7 (#78) : migrations qui demandent la sémantique (2026-12-14)

En Smalltalk (`st/kernel/88-imagezsemantic.st`). Trois mécanismes, du plus pur au plus pragmatique, enchaînés par `ImageEditor >> rehashCollections:` et par les instructions du changelog.

**Règle** :
- une structure du noyau connue de l'outil → **réimplémentation** ;
- du code de l'image sans effet hors de ses objets (hachage d'une clé, recalcul d'un cache) → **simulation** ;
- ce qui demande le runtime entier (fichiers, réseau, processus, primitives non simulées) → **différé**.

- **Réimplémentation** (`ImageRehasher`). Les tables `Dictionary` et `IdentityDictionary` du noyau, et `Set` par son dictionnaire, sont rangées à nouveau comme `Dictionary>>at:put:` le ferait : case d'origine `(h & (2^30 − 1)) × 40503 \\ n + 1`, sondage linéaire, marque `Empty` lue dans la variable de classe de l'image, même capacité, cases retouchées en place.
  - La fonction de hachage des chaînes est un bloc. Par défaut c'est celle du runtime (`djb2`, `mem-hash` de la VM sur 32 bits, masquée sur 30 bits ; le test la compare à `String>>hash`).
  - L'outil connaît les hachages suivants :
    - identité : oid, valeur d'un entier, mot >> 3 d'un flottant immédiat ;
    - entiers ;
    - chaînes et symboles (méthode `hash` à primitive `stringHash`) ;
    - grands entiers ;
    - `Object>>hash`.
  - Restent à part : une sous-classe qui redéfinit `hashOf:`, `key:matches:`, `slotFor:` ou `homeOf:`, et une clé dont la classe a son propre `hash`. `lookup:in:` cherche une clé comme `slotFor:` (vérification hors ligne).
- **Exécution isolée** (`ImageSimulator`) : un interpréteur en Smalltalk des bytecodes de l'image, sur son tas en cours de migration, sans la démarrer.
  - Recherche dans les tables de méthodes de l'image, `super` compris.
  - Opcodes courants. Les blocs sont des fermetures de la simulation, et une fermeture qui irait dans un objet de l'image est refusée. Le retour non local passe par une exception de l'hôte arrêtée à la trame maison.
  - Primitives simulées par leur nom : arithmétique des petits entiers (débordement → échec), `==`, `class`, `basicSize`/`basicAt:`/`basicAt:put:` (objets gelés refusés), `instVarAt:`, `identityHash`, `stringHash` (la fonction choisie), `stringEq`, `basicNew`/`basicNew:`, `value…` des blocs. Une primitive qui échoue exécute son code de repli, comme le runtime.
  - Tout le reste est un refus (`ImageMigrationError`) : une autre primitive (aucune entrée ni sortie), un opcode d'une version optimisée, un message non compris, une condition non booléenne, le budget de bytecodes épuisé.
  - Le code de l'image doit être au contrat du runtime (traduit d'abord).
- **Choix pour une table** : simuler tout `rehash` laisserait une table à moitié refaite si la simulation échoue en route. La simulation ne sert donc qu'au `hash` des clés qui ont le leur (en lecture seule) ; l'outil fait le rangement. Une table que ni l'outil ni la simulation ne savent faire passe en différé, par sa méthode `rehash` (ajoutée à `Dictionary` dans le noyau).
- **Migrations différées** (`ImageDeferred`, variable de classe partagée `Actions`). L'éditeur ajoute des entrées `#(nom receveurs sélecteur état tentatives erreur)` :
  - `defer: sel onInstancesOf:` : chaque instance de la classe et de ses sous-classes ;
  - `defer: sel onClass:` : la classe elle-même.

  `ImageLoader class >> installed:` les fait au premier démarrage de l'image importée (`runPending`), avant le texte, chacune dans son processus :
  - `#running` pendant l'exécution ; il reste tel quand l'action est interrompue (processus terminé, image écrite pendant) ;
  - `#done` ;
  - `#failed`, avec le message de l'erreur.

  Tout ce qui n'est pas `#done` est refait au démarrage suivant, et les tentatives sont comptées. Une action doit donc pouvoir être refaite.
- **Changelog** : instructions `rehash collections`, `simulate instances C sel`, `simulate class C sel`, `defer instances C sel nom`, `defer class C sel nom`.
- **Tests**
  - `tests/sunit/imagesemantic.st` : 8 tests sur l'image minimale.
    - Simulation : arithmétique, boucles, blocs, retour non local, allocation, écriture, refus (message non compris, budget, primitive en échec dont le repli échoue).
    - Hachage des chaînes égal à celui du runtime.
    - Table rangée par FNV, introuvable avec la fonction du runtime, puis recalculée.
    - Clés par identité et entiers.
    - Clés à hachage propre simulé, clé dont le hachage échoue différée.
    - Actions différées ajoutées.
  - `tests/stl/88-imagesemantic.st` : le système entier.
    - Il est rangé pour FNV : une table de 300 chaînes n'est plus trouvée avec la fonction du runtime.
    - Le changelog de l'étape suit : tables recalculées, clés `ImgKey` par leur `hash` simulé, cache recalculé par le code de l'image simulé, deux actions différées.
    - Après l'import, toutes les `Dictionary` et `IdentityDictionary` du système retrouvent toutes leurs clés. Au premier démarrage, l'action interrompue est `#running` et l'action en échec `#failed`. L'image est écrite à nouveau puis importée : les deux sont `#done`, à la deuxième tentative.
    - ≈ 100 s réelles, de même sous `STL_COMPILER=smalltalk`.
  - Cible de fuzz `changelog` étendue.
- **Inventaire** : `#writtenClassVariables` 201 → 202 (`ImageDeferred Actions`).
- **Pas encore** :
  - les collections persistantes (`PMap`, `PSet` : arbres rangés par le hachage) se migrent par une action différée ;
  - la simulation n'a pas `perform:`, les exceptions ni les processus.

## Étape 8 (#79) : commande, politique de compatibilité, corpus en CI, guide (2026-12-15)

- **Commande** `st [FICHIERS.st] image info|verify|migrate|start|save …`. Le binaire ne fait que passer
  les arguments qui suivent `image` à `ImageCommand cliRun:`, après les fichiers. Le code de sortie
  passe par l'op `Sys` 75, comme `--test`. `ImageCommand capture:` rend le rapport au lieu de l'écrire
  (tests). Guide : `docs/migration-image.md`.
- **Chaîne complète** (`ImageMigrationChain`, `st/kernel/88-imagezcommand.st`) :
  - vérification de la source ;
  - si le contrat diffère : code traduit par les noms, et tables rangées à nouveau quand la ligne
    `hash` diffère. Cette ligne est nouvelle dans le contrat (`hash string djb2 30`, version 1 pas
    encore publiée) : un changement de la fonction de hachage des chaînes se voit dans l'image ;
  - étapes du changelog ;
  - vérification de chaque écriture.

  Le rapport tient en lignes : provenance, code traduit, tables, `objects n moved m`, étapes,
  avertissements (activations gardées sur une ancienne version, actions différées). La disposition des
  objets (toutes les autres lignes du contrat) ne se traduit pas : une différence demande un changelog
  du noyau pour la version (`kernelChangelogFor:`, aucun pour l'instant), sinon refus.
- **Politique** (`ImageMigrationChain class >> policyFor:current:`) :
  - contrat N : direct ;
  - N-1 : migrée à la volée par `ImageLoader class >> install:thenEvaluate:`, vers `IMAGE.contractN` à
    côté ; un fichier plutôt qu'une seconde copie en mémoire, car le système entier fait 14,8 Mo ;
  - plus ancien : refus, avec la commande à lancer.

  Le lecteur (`ImageHeap`) accepte tout contrat jusqu'à celui du runtime, puisque la disposition est
  décrite par le contrat de l'image.
- **Corpus en CI** (job `image-corpus`, `tests/image-corpus/run.sh REF`).
  - Le `st` de REF est construit dans un worktree, à part ; il charge `make.st` de REF (application,
    tables de hachage, tests, processus suspendu sous `ensure:`) et écrit l'image (`image save`).
  - Le `st` de la révision testée l'inspecte, la vérifie, la démarre telle quelle (N, ou N-1 migrée à
    la volée), la migre par la chaîne, puis démarre l'image migrée. `check.st` réveille le processus,
    attend le résultat (42, `ensure:` fait) et passe les tests de l'application.
  - REF : la révision elle-même, la base (`git merge-base HEAD origin/master`), la dernière version
    publiée (`v*`). Une REF qui n'a pas encore la commande est sautée.
  - Pas de binaires dans le dépôt : une image du système entier fait 14,8 Mo, et le corpus vient
    toujours des révisions d'avant.
- **Ce que le corpus a trouvé au premier lancement avec le vrai binaire** (les harnais ne le voyaient
  pas) :
  - `ImageWriter snapshot` parcourait à la priorité la plus haute, mais l'image s'écrivait plus tard.
    Entre les deux, l'optimiseur adaptatif (qui ne tourne pas dans les harnais) créait sa table
    `stats`, et un chemin relatif notait `#cwd` dans l'environnement du processus : « the system
    changed during the snapshot ». Correction : `ImageWriter class >> snapshotTo:` (`snapshotDuring:`)
    fait parcours et écriture sous la même priorité, et le répertoire courant est noté avant le
    parcours.
  - `READ_AT` lit au plus 16 Mo par appel. Le système entier sous le binaire (18,4 Mo, plus d'objets
    que dans les harnais) était tronqué à la lecture : `verify` passait (lecture par pages), le
    runtime refusait l'import. Correction : `ImageFileSource>>bigBytesAt:size:` lit par morceaux de
    16 Mo, et ne change rien en dessous (le tas des harnais n'a pas la place d'une copie de plus).
- **Fuzz de bout en bout** : cible `migrate`.
  - Image avec du code, section des objets forgée. Ce que le vérificateur accepte est traduit vers un
    contrat plus ancien, écrit, relu, ramené au contrat du runtime, puis `Point` est recompilée.
  - Seules `ImageFormatError` et `ImageMigrationError` sont permises, et l'image écrite doit être saine.
  - 598 exécutions en 3 minutes, aucun constat ; `migrate_smoke` : 30 exécutions dans la CI.
- **Tests** : `tests/stl/88-imagecommand.st` (≈ 3 min réelles), sur le système entier.
  - `save`, `verify`, commande inconnue, politique.
  - Une image de contrat N-1 fabriquée (code sans `SEND_SPECIAL` ni méthodes rapides, tables rangées
    pour FNV) migrée avec un changelog d'application : rapport, méthode ajoutée.
  - Refus d'une sortie existante, et d'une commande sans sortie.
  - La même image N-1 démarrée directement, migrée à la volée : elle passe ses tests.
- **Pas fait** : l'outil du bureau (inspecter une image, lancer une migration), qui reste facultatif.
  La commande `st image …` et l'inspecteur (`ImageInspector`) en sont la base.

## Étape 9 (#80) : snapshots, arbre, stockage adressé par contenu (2026-12-15)

Tout est en Smalltalk, dans `st/kernel/88-imagezsnapshot.st` (guide : `docs/migration-image.md`,
« Snapshots »).

- **Magasin** (`ImageSnapshotStore`, un répertoire) :
  - `pages/xx/HASH` : pages de 4 Kio et blobs, rangés une fois sous leur SHA-256 (natif par `Crypto`) ;
  - `snapshots/ID` : manifestes ;
  - `tags/NOM`, `work/` (passage).
- **Découpage**. L'image est coupée aux limites de ses sections, et chaque morceau commence une page :
  la section des objets reste alignée quel que soit l'en-tête.
- **Index**. Un blob texte `stindex 1` liste les morceaux (longueur, hashes des pages). Les empreintes
  des classes sont un autre blob (`stclasses 1`).
- **Manifeste** (`ImageSnapshot`) : texte canonique, valeurs échappées. On y trouve la filiation, le
  nom, la description, la date, la session, la somme de l'image, l'index, les classes, la taille et
  les méta-informations. L'ID est le début de son SHA-256, vérifié à chaque lecture.
- **Méta-informations** lues sans démarrer l'image : champs de l'en-tête, `heap-bytes`, classes,
  processus, migrations. `list` et `info` ne lisent que les manifestes (test : 300 snapshots, toutes
  les pages retirées).
- **Partage des pages**. L'écrivain place les objets dans l'ordre de leur découverte : un objet ajouté
  tôt décalerait toutes les adresses suivantes, donc tous les pointeurs vers elles, et il n'y aurait
  plus de partage. `ImageWriter snapshotTo:like:` place donc chaque objet comme dans le snapshot
  parent (`ImageLayout`, lue dans les pages du parent) :
  - même oid et même taille : même adresse ;
  - sinon à la fin ;
  - la place d'un objet disparu devient un ByteArray que rien ne désigne. Il garde l'oid de l'objet
    mort, pour des pages stables, ou prend un oid neuf si l'objet vit encore ailleurs, pour qu'il n'y
    ait jamais deux fois le même oid.

  Le compactage du GC est sans effet sur le partage, puisque la place vient des oid et non des
  adresses en mémoire.

  Mesures sur le système entier, avec le binaire (≈ 4 550 pages) :

  | Cas | Pages neuves |
  |---|---|
  | 1er snapshot | 4 538 sur 4 547 |
  | après une méthode et des globales ajoutées | 242 sur 4 554 (94,7 % partagées) |
  | migration par la chaîne | 3 sur 4 549 |
  | branche faite après `open` (import, changement) | 434 sur 4 548 |

  Trois snapshots d'une image de 18,6 Mo tiennent en 21 Mo.

  Cliquet : `tests/stl/88-imagesnapshot.st` exige au moins 85 % de pages partagées.
- **Mémoire**. Le parent du système entier a 217 000 objets. Une table `oid → rang` en `Dictionary`
  ne tenait pas dans le tas des harnais (64 Mo) : deux tableaux bien plus grands que demandé. Elle est
  remplacée par un seul tableau à adressage ouvert (2^19 cases), et les tableaux des oid et des
  adresses sont alloués une fois, d'après le nombre d'objets de l'en-tête.
- **Ouvrir** (`open`). L'image est rendue dans `work/`, puis importée. Le texte évalué dans le monde
  importé (`ImageSnapshotStore opened:in:file:then:`) note le snapshot ouvert comme parent du suivant
  (`Current`, partagée : cliquet `#writtenClassVariables` 202 → 203), retire le fichier, puis évalue
  le texte de l'utilisateur.
- **Export et import**. L'export est l'image avec, à la fin de son en-tête, `snapshot-manifest` et
  `snapshot-classes`. L'import retire ces deux champs, et l'image retrouve ses octets (copie section
  par section, pas `ImageRewriter`, qui réécrit l'en-tête et le journal) : même somme, même manifeste,
  même ID. Le parent peut manquer, et le snapshot paraît alors comme une racine.
- **Intégrité**. Chaque page est vérifiée par son hash à la lecture, et une image rendue doit
  retrouver sa somme ; sinon le fichier n'est pas laissé.
- **Suppression** : une feuille seulement, ses étiquettes avec elle ; `prune` retire les pages
  orphelines et vide `work/`. Aucune suppression automatique.
- **Commandes** : `st image list|info|snapshot|open|diff|tag|migrate|export|import|delete|prune`. Un
  argument qui nomme un fichier est une image (`info`, `migrate` gardent leur sens de l'étape 8). Une
  référence est une étiquette, un ID ou un début d'ID, ou un nom, sans ambiguïté.
- **Tests**
  - `tests/sunit/imagesnapshot.st` (13 tests, petites images) :
    - manifestes et refus, index ;
    - image rendue octet pour octet, pages partagées, page abîmée refusée ;
    - résolution ;
    - 300 snapshots sans pages ;
    - export puis import identiques, différences, enfant migré ;
    - propriété du ramasse-miettes : tirages, suppressions de feuilles, `prune`, puis chaque snapshot
      restant rend son image.
  - `tests/stl/88-imagesnapshot.st` (système entier, ≈ 2 min 20) : deux snapshots et le cliquet de
    partage, différences, arbre, puis `open` du premier, changement et branche ; le premier rend
    toujours son image (somme recalculée sur tout le fichier).
- **Fuzz** : cible `snapshot` (manifestes et index), 8 893 exécutions en 2 min, aucun constat.
- **Pas fait** :
  - snapshot à chaud (clonage du monde, écriture en arrière-plan) : le snapshot se prend à un point
    fixe, sous la priorité la plus haute ;
  - signature des images partagées ;
  - position dans `~/.st_changes` ;
  - outil du bureau qui montre l'arbre.

  Le format laisse la place de tout cela (méta-informations libres du manifeste).

## Ancien monde rendu au démarrage d'une image importée (2026-12-15)

- **Constat** : `88-imagesnapshot` échouait sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` (variantes, sur
  master depuis l'épique) avec 275 « barrières manquantes » (`BlockClosure`, `Context`, `Process`),
  quelques collectes mineures après l'import.
- **Cause** :
  - Après `image-install-prim!`, `prim-method` désignait encore la méthode de la primitive
    d'installation. Par ses littéraux, elle gardait vivant tout l'ancien monde : ses classes, son
    `SystemDictionary`, ses processus et leurs piles (404 692 objets atteints au lieu de 202 552).
    C'était vrai jusqu'à l'appel de primitive suivant, assez pour qu'un cycle en cours le garde
    comme déchet flottant.
  - Les contextes de cet ancien monde ont une classe `Context` qui n'est plus `cls-context`. Ceux
    qui étaient échappés (bit 128) passaient donc pour des gros objets jeunes (`by?`), et les
    anciens objets qui les désignaient pour des objets non mémorisés.
  - Aucun objet vivant n'était en cause : c'était le vérificateur qui se trompait. En revanche,
    l'ancien monde occupait le tas jusqu'à la fin du cycle suivant.
- **Correction** : `image-start!` oublie le contexte actif, le processus et `prim-method`, puis fait
  une collecte complète avant de démarrer l'image. Plus aucun contexte étranger n'est atteint.
- **Tests** : `88-image*` et les suites `image*` passent ; `88-imagesnapshot` sous
  `ST_GC_VERIFY=1 ST_GC_YOUNG=65536` : job « GC vérifié » des variantes.

## Écriture et lecture des images plus rapides (snapshots du système)

Mesures sur un snapshot du système du harnais, en temps virtuel : 264 000 objets, 21,8 Mo. Ce sont presque tous du code : 30 740 méthodes avec leurs octets, sources et tableaux.

| Étape | Avant | Après |
|---|---|---|
| Écriture (`ImageWriter snapshotTo:like:`) | 450 s | 243 s |
| Liste des classes (`ImageHeap>>classes`, index compris) | 119 s | 52 s |
| Empreintes des classes (`classesTextOf:`) | 332 s | 118 s |

Le temps réel de `88-imagesnapshot` passe de 114 à 86 s, celui de `88-imagesnapshotopen` de 135 à 114 s.

Changements :
- **Mots sans grand entier.**
  - `ImageWords wordIn:at:` et `ImageWordBuffer>>putWord:` passaient par un grand entier par mot (`2^64 + w`, une copie d'octets). Ils lisent et écrivent maintenant les octets par `basicAt:` et `basicAt:put:`.
  - Rien n'est alloué par mot, sauf pour un mot ≥ 2^62 (rare). C'est l'essentiel du gain sous `ST_GC_VERIFY` avec un petit eden : beaucoup moins de collectes mineures vérifiées.
  - Le tampon d'écriture est neuf à chaque vidage, donc déjà à zéro. Un mot n'y écrit que ses octets non nuls (deux ou trois pour une adresse, un méta, un petit entier), et le bourrage ne coûte rien.
- **`ImageAddressTable`.**
  - `at:` fait la recherche en ligne.
  - `add:ifAbsent:` cherche une seule fois (`enqueue:` faisait `at:` puis `at:put:`).
  - `grow` agrandit par 4 et ne compare pas les clés. Une méthode appelée quatre fois n'est jamais compilée par le JIT, et sa boucle sur des centaines de milliers de cases est interprétée.
- **`ImageWriter`.**
  - Le format est lu dans la classe à chaque fois, au lieu d'une table de hachage par classe.
  - Classe et format sont calculés une fois par objet dans `write:on:`.
  - Les enfants d'un objet sont dans une méthode à part (`enqueueChildrenOf:`), que le JIT compile.
- **`ImageFileSource`.** Le cache des pages est à accès direct (64 cases, indexées par `k \\ 64`) au lieu d'un `Dictionary`, et `wordAt:` le consulte en ligne.
- **`ImageHeap` et ses miroirs.**
  - `index` lit le méta une fois par objet, au lieu de quatre.
  - `classes` met les métaclasses dans une table : une recherche par objet au lieu d'une dichotomie parmi tous les objets.
  - Les trois racines des miroirs sont cherchées une fois par leur nom.
  - Chaque miroir garde son méta (le tas lu est immuable).

Une piste essayée et abandonnée : mettre en blocs les boucles de `classes`, appelées une fois, pour que le JIT les compile. C'était plus lent : 58 s au lieu de 52.

Le reste du coût, ce sont les envois, quelques centaines d'instructions de la VM chacun. Seules deux voies iraient plus loin :
- une primitive de lecture et d'écriture d'un mot de 64 bits dans des octets ;
- un système plus petit pour ces tests. Les fichiers d'images tirent la moitié du noyau par leurs `requires:`.

Tests : les suites `image*`, les programmes `88-image*` et `kernel_object_is_a_fixed_point` passent ; `st/boot/kernel.stobj` est refait.

### Primitive des mots de 64 bits (contrat 4)

Deux primitives sans autorité, demandées explicitement (exception à la règle « pas de nouvelle primitive d'accélération »), dans `run-prim2!` (`st/45-prims2.lisp`, et le module `SysRtPrims` de `runtime.sysobj`) :
- `bytesWord64At` (364) : `ArrayedCollection>>word64At:` lit le mot petit-boutiste des octets i à i+7 d'un objet d'octets.
- `bytesWord64AtPut` (365) : `word64At:put:` l'écrit.

Chacune échoue au-delà d'un `SmallInteger` positif. Le repli fait le même calcul octet par octet : il rend un grand entier pour un mot ≥ 2^62, ou signale une erreur (indice hors des bornes, valeur négative ou ≥ 2^64, objet gelé).

Elles servent à `ImageWords wordIn:at:`, `ImageWordBuffer>>putWord:`, au vérificateur (`88-imageverify.st`) et à l'éditeur de migration (`put:at:`). La table des primitives fait partie du contrat : il passe à 4 (`st/contract/4.txt`, qui n'ajoute que ces deux lignes). La migration d'une image de contrat 3 traduit par les noms, et ses méthodes ne portent pas ces primitives.

Mesures, en temps virtuel :

| Étape | Sans la primitive | Avec |
|---|---|---|
| Écriture | 243 s | 217 s |
| `classes` | 52 s | 46 s |
| Empreintes des classes | 118 s | 110 s |

Le gain n'est que d'environ 10 % : depuis la version octet par octet, les octets ne pesaient plus beaucoup. Le reste, ce sont les envois autour de chaque mot, une dizaine : classe, table des adresses, tampon.

Tests : `tests/sunit/word64.st` couvre le cas nominal, les positions non alignées, les mots ≥ 2^62 par le repli, 2^64 − 1, les bornes, les refus, un symbole gelé, et l'écriture puis la relecture par `ImageWordBuffer` et `ImageWords`. Passent aussi `primgroups`, `primitivetable`, `38-typesprims`, `kernelunits`, le lint, `explicit_ratchet`, les deux points fixes et le contrat.

### Snapshots du système : mémoire, placement et empreintes

Objectif demandé : rapprocher de la minute les programmes `88-imagesnapshot` et `88-imagesnapshotopen`, qui font chacun deux snapshots du système entier (264 000 objets, 22 Mo). Mesures en temps virtuel, sauf mention contraire.

**Collectes complètes près du maximum du tas.** Dans les harnais, le tas est plafonné à 64 Mo, et l'écrivain s'en approchait. Écrire une image laissait plusieurs Mo de déchets par Mo écrit : `ImageSink` copiait dans un flux qui doublait de 4 Ko à 1 Mo, puis appelait `contents` et des `copyFrom:`, et `ImageWordBuffer` allouait une chaîne neuve de 64 Ko à chaque vidage.
- Résultat : jusqu'à 65 collectes complètes par écriture, et 255 s de GC sur 370.
- Maintenant, les deux gardent un seul tampon réutilisé. Le bourrage des objets d'octets écrit ses zéros, puisque le tampon n'est plus neuf.
- `ImageAddressTable` grandit par 2 et se remplit aux trois quarts : le système tient dans 2^19 cases (8 Mo de moins).
- L'écriture des objets passe de 235 à 117 s, et son GC de 121 à 3 s.

**Placement de l'enfant.** Il coûtait 131 s.
- `isHash:` vérifiait chaque caractère par un bloc et deux envois : 3,7 ms par hash, deux fois par page de 4 Ko (environ 5 400 pages). C'est maintenant une boucle en ligne sur `basicAt:`, à 0,4 ms.
- `ImageLayout` lit les en-têtes dans des blocs d'1 Mio avec `word64At:`, et son corps de boucle est une méthode appelée pour chaque objet.
- Résultat : 56 s.
- Après un snapshot du système fait dans la session, le placement est donné par l'écrivain (`ImageWriter>>writtenLayout`) et gardé en troisième élément de `ImageSnapshotStore current`. L'enfant ne relit donc pas l'image du parent.
- Ce placement n'est jamais écrit dans une image : `ImageWriter>>snapshotDuring:` appelle `ImageSnapshotStore forgetSystemLayout`.

**Empreintes des classes et nombre de processus.** Ils se calculent sur le système vivant, dans le bloc de `snapshotDuring:`, à la priorité la plus haute juste après l'écriture.
- L'écrivain note les classes écrites (instances d'une métaclasse) et compte les processus.
- `ImageLiveClasses` lit leurs champs comme les miroirs, sans message aux objets lus, et donne le même texte que `classesTextOf:`. Ce dernier est factorisé en `classLineOf:` et `classesTextOfLines:`.
- On évite ainsi la relecture de l'image : 46 s pour la liste des classes, 110 s pour les empreintes.
- `88-imagesnapshot.st` vérifie l'accord sur un échantillon de 51 classes, à l'adresse donnée par le placement : même oid, même ligne que les miroirs. Il vérifie aussi que le placement a le même nombre d'objets et la même fin que l'image.

**Résultats.**

| | Avant | Après |
|---|---|---|
| Premier snapshot (virtuel) | 274 s | 251 s |
| Second snapshot (virtuel) | 678 s | environ 300 s |
| `88-imagesnapshot` (réel, seul) | 136 s | 92 s |
| `88-imagesnapshotopen` (réel, seul) | 190 s | 121 s |

La minute n'est pas atteinte. Le reste, c'est le parcours (environ 85 s) et l'écriture des mots (environ 117 s) de chaque snapshot : de l'ordre de six envois par mot écrit, pour 2,7 millions de mots.

**Système réduit, évalué puis écarté.** La fermeture des `requires:` des fichiers des snapshots compte 120 fichiers du noyau sur 237, bureau, outils et base objet compris. Il y manque en plus les fichiers qui n'ajoutent que des méthodes d'extension. Une VM réduite ne gagnerait qu'environ 40 % des objets, et le test ne photographierait plus le système réel.

### Moins d'envois par mot écrit

Un envoi coûte de l'ordre de 5 à 10 µs virtuelles. Coût par appel, mesuré : recherche dans la table des adresses 28 µs, `putWord:` 20 µs (dont 4,7 pour la primitive), `smallInteger:` 10 µs.
- **Table des adresses :** capacité en puissance de 2 avec un masque, et le multiplicateur d'`ImageLayout` à la place de trois divisions.
- **`putWord:` :** la taille du tampon est une constante, ce qui retire un envoi à la classe par mot.
- **Écriture d'un objet de pointeurs** (`write:on:`), hors processus qui écrit et mandataires :
  - champs nommés et indexés en une seule boucle ;
  - le mot de chaque champ est calculé en ligne : `nil` (mot gardé), petit entier, ou adresse cherchée directement dans les tableaux de la table, qui ne change plus après le placement ;
  - il est rangé dans le tampon d'`ImageWordBuffer` sans envoi (`buffer`, `pos:`).
- **Parcours :** `nil` (racine 0, déjà rangé) et les immédiats ne passent plus par `enqueue:`, et un objet déjà rangé non plus. Seul un objet neuf passe par `enqueued:class:`.
  - La recherche en ligne dans le parcours a été essayée, puis retirée : la méthode, plus longue, était plus lente (71 → 85 s).
- **Placement de l'enfant :** l'écriture note l'oid et l'adresse de chaque objet, puisqu'elle les parcourt déjà dans l'ordre des adresses (`writtenLayout`). On évite ainsi un second parcours de 26 s. Le placement est pris avant de ranger l'image, et l'écrivain est lâché : `addFile:` passait 65 s sur 73 en collectes complètes.

| Étape (virtuel) | Avant | Après |
|---|---|---|
| Parcours | 84 s | 71 s |
| Écriture des objets | 120 s | 82 s |
| Premier snapshot | 251 s | 216 s |
| Second snapshot | 394 s | 296 s |

En temps réel, mesurés seuls : `88-imagesnapshot` passe de 92 à 80 s, `88-imagesnapshotopen` de 121 à 115 s.

### Vérification à l'import d'une image

Sur `88-imagesnapshotopen`, l'import (213 s virtuelles) est surtout la vérification Smalltalk de l'image (`ImageVerifier`), dont 87 % dans le contrôle des champs de chaque objet (`checkObjects`, 157 s).
- La classe de l'objet précédent est gardée avec ses informations : il n'y a plus de recherche quand elle revient.
- Les en-têtes et le mot de classe sont lus par `word64At:`.
- Le contrôle des champs est dans une méthode à part, `checkFieldsOf:at:size:`.

`checkObjects` passe de 157 à 137 s virtuelles. Essais non gardés :
- lire l'étiquette dans le mot entier plutôt que dans son octet : plus lent ;
- `ST_JIT_THRESHOLD=1` (tout traduit dès le premier appel, une approximation d'une compilation d'avance) : 118 s virtuelles, mais `88-imagesnapshot` passe de 80 à 149 s réelles, à cause de la traduction de toutes les méthodes.

### Snapshot dans une image ouverte

Dans `88-imagesnapshotopen`, le snapshot fait dans l'image importée prenait 294 s virtuelles, export compris.

| Étape | Avant | Après | Changement |
|---|---|---|---|
| Relecture du placement du parent | 56 s | 31 s | voir ci-dessous |
| Placement | 41 s | 28 s | `slotOf:` et `place:bytes:slot:resized:` |
| Export | 32 s | 10 s | lecture des pages (voir ci-dessous) |

- **Relecture du placement :**
  - `String>>substrings` coûtait 60 µs par caractère (bloc, `Character`, flot), soit 21 s pour la ligne de 350 Ko de l'index. Il lit maintenant les octets et copie chaque mot d'un coup (2 s). Testé contre l'ancienne écriture par `tests/sunit/substrings.st`, sur des textes choisis et pseudo-aléatoires.
  - Une page d'un index déjà validé se lit en une seule lecture (`validPageAt:`) : plus de second contrôle du hash, plus de `exists:` avant `read:`. Coût par page : 1,7 → environ 0,9 ms.
  - `ImageStoreSource>>bytesAt:size:` copie chaque page directement dans le résultat.
- **Placement :** la taille d'un objet est l'écart entre son adresse provisoire et celle du suivant. Le hash passe par le hasher, et l'adresse est rangée directement dans la case de la table.
  - Une liste des tailles notées au parcours, essayée d'abord, coûtait autant au parcours (72 → 81 s) qu'elle faisait gagner au placement.

### Image synthétique à la place du second programme du système entier

`88-imagesnapshotopen` faisait deux snapshots du système entier et un import : environ 2 minutes réelles, refaites 3 fois par push sur une PR, et 36 min sous GC vérifié. Ce qu'il vérifiait en propre ne demande pas le système entier :
- le snapshot ouvert (`ImageSnapshotStore opened:in:file:then:`) devient le snapshot courant, et le suivant est son enfant ;
- le placement est relu depuis les pages du magasin (`layoutOf:`, pris par `systemLayoutOf:` quand le placement de la session n'est pas là) ;
- l'original rend toujours son image, et le répertoire de travail reste vide.

Ces vérifications passent maintenant sur une image synthétique de quelques objets (`ImageSnapshotTest>>graphImage:`, construite par `ImageBuilder`). Elle couvre :
- le graphe : cycle, boucle sur soi, objet partagé, champs à `nil` ;
- chaque format : pointeurs à champs nommés et indexés, octets (toutes les valeurs), mots (flottant en boîte) ;
- les immédiats : entier négatif, plus grand entier, flottant ;
- un objet de 10 000 octets à cheval sur plusieurs pages.

Trois tests dans `tests/sunit/imagesnapshot.st`, quelques secondes en tout :
- `testGraphImageKeepsEveryFormat` : l'image se vérifie, chaque objet se relit tel qu'il a été construit ;
- `testLayoutReadBackFromTheStore` : image rendue octet pour octet, placement relu (oid et adresse de chaque objet, fin, recherche par oid) ;
- `testOpenedSnapshotIsTheParentOfTheNext`.

L'écrivain sur le système vivant (placement comme le parent, texte des classes calculé sur le système vivant, pages partagées) garde un seul programme, `88-imagesnapshot`. L'import d'une image complète reste couvert par `88-imageinstall`.

## Changelog step names that are not words (fuzz, 2026-12-31)

The `changelog` fuzz target found `step 1 8 8`: the tokenizer reads the name `8` as an integer, and `ImageMigrationStep>>text` wrote it with `nextPutAll:` (`doesNotUnderstand: do:`); a quoted name with a space was written bare and read back as another name. `ImageChangelog class>>fromText:` now keeps the name as the canonical text of its word (`tokenText:`), so a plain word is unchanged (same digests) and a number, symbol, constant or quoted name reads back to itself. Regression test `FuzzRegressionTest>>testChangelogStepNameThatIsNotAWord`.

## Importing a full image next to the live heap (2026-12-31)

PRs #633 and #640 failed in CI on `88-imageproxies`, `88-imageresume` and `88-imagerecompile` with trap 9 "cannot instantiate with this size" in `ImageFileSource>>bigBytesAt:size:`, called by `ImageLoader>>install:thenEvaluate:`; #682 hit trap 2 (heap full) in `88-imagemigrate` on aarch64.

**Cause.** These programs write the whole system, then import it. The objects section is read into one string, and prim 360 (`image-install-prim!`) relocates the objects inside that string: the string *is* the new world, and it must be in the old space next to the old world, which dies only after the switch. On the kernel of #633, in the 64 MiB heap of the harnesses:
- live heap 28.3 MB, objects section 28.0 MB;
- while the section was allocated, the loader also kept two 4 MiB page caches alive (the `ImageFileSource` of the image, filled by the verification, and the verifier and heap above the stack pointer of `install:thenEvaluate:`): live 36.7 MB, so 28 MB did not fit, even after compaction.

**The section cannot be streamed.** It is not a transient copy: it becomes the new world in place. A chunked read would still end in the same 28 MB string. `bigBytesAt:size:` already reads a section above 16 MB in 1 MiB pieces straight into its final string, so the only transient is one 1 MiB chunk.

**Fix.** The loader keeps nothing but the section while it allocates it:
- `ImageLoader>>verify:` runs the verifier in its own method, so the verifier and the heap it reads die with that context;
- `ImageLoader>>objectsOf:` drops the page cache of the source (`ImageSource>>release`) before reading the section and again after it;
- `install:thenEvaluate:` and `check:` use both.

The same margin explains #682 (`inline-nil`): `88-imagemigrate` under `ST_JIT_THRESHOLD=1` stopped with trap 2 in `st-sys-capture!` (a 1 MiB chunk read while the 28 MB section was being filled): "listes 10242440, plus grand bloc 65520, tas 67108864", the heap at its maximum and too fragmented for the minor collection to promote. With the fix it passes, deterministically.

Measured on the kernel of #633, right after reading the section of a full snapshot: live 57.4 MB in a heap of 64 MiB (67.1 MB with the eden), 1.7 MB free. Before the fix the same allocation failed.

**What is left.** An import of the whole system needs the live heap plus the objects section, about twice the live heap. With 28 MB live, the 64 MiB heap of the harnesses has about 2 MB of margin plus the 2 MB low-space reserve: roughly 1 MB more of kernel breaks these programs again. The durable options are:
- give the harnesses a heap that holds two worlds (`stt-main!` sets 64 MiB): this is a legitimate need of these programs, not a leak;
- or let the runtime stage the section outside the heap, drop the old world, then place the new one: a new primitive and a contract bump.

**Tests.** `ImageVerifyTest>>testObjectsReadWithoutCachedPages` (`tests/sunit/imageverify.st`): after `objectsOf:` the source caches nothing, and the section and `check:` are unchanged. Without the fix it fails on the cache. The `88-image*` programs and `85-optimizerwarm` pass on master. With the fix they also pass on #633 (`88-imageproxies`, `88-imageresume`, `88-imagerecompile`) and on #682 (`88-imagemigrate` under `ST_JIT_THRESHOLD=1`), which all failed without it.
