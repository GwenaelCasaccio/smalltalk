# Bords et vues

Plan du 2026-12-10 (étapes 0 à 8). Il reprend ce qui restait de l'idée « facettes, membranes et talents » du 2026-11-17 : les talents et les recettes sont devenus les composites ([composites.md](composites.md)), les facettes et les membranes existent depuis les vats et les domaines (`Edge`, `89-vatmembrane.st`).

**Décision (avec l'utilisateur) : une seule approche.** La facette à un seul niveau est soit trop faible (l'état interne rendu, `self` dans une structure et les blocs la contournent sans la percer), soit superflue (pour ne montrer que certaines méthodes à du code qui coopère, il y a déjà les exports des composites et les noms privés des modules, statiques et gratuits). Il ne reste qu'un mécanisme, le **bord** (la membrane), toujours transitif. Ce qu'on appelait facette devient une **vue déclarée par pragma** (`<view: #lecteur>` sur les méthodes) : un protocole nommé d'une classe. À chaque traversée, le bord laisse passer ou copie une **valeur** (classes déclarées immuables), enveloppe un objet avec la vue que sa classe déclare pour ce bord, enveloppe les blocs, refuse le reste.

Étapes :

0. mesures, inventaire des usages, catalogue des perçages ;
1. vues déclarées (pragma, composites, protocoles de types) et classes valeurs ;
2. le bord unique : vue par classe à chaque traversée, blocs enveloppés, plus de `transitive:` ;
3. mandataires compilés (performance, sans primitive nouvelle) ;
4. identité et mémoire (tables faibles) ;
5. perçages corrigés, sécurité réelle dans les vats et les modules (miroirs) ;
6. migration de `DesktopFacet`, des vats et des domaines ; retrait de `facet:` ;
7. traversées (base objet, Wire, vats, VM), outils et types ;
8. démonstration, guide, bancs.

## Étape 0 : mesures, inventaire, catalogue

### Coût d'un envoi

Instructions de la VM par envoi (`st --profile`, 10 000 envois, boucle vide retirée ; `BenchBox` : `bump` incrémente un champ, `same` rend `self`, `fresh` rend un objet neuf, `pass:` rend son argument) :

| Envoi | Instructions | × direct |
|---|---:|---:|
| direct (`b bump`) | 1 307 | 1 |
| facette, `bump` | 25 820 | 20 |
| membrane, `bump` (entier rendu) | 28 263 | 22 |
| membrane, `same` (le mandataire rendu) | 39 024 | 30 |
| membrane, `pass:` d'un objet (enveloppé à l'aller, rendu au retour) | 55 091 | 42 |
| membrane, `fresh` (objet neuf enveloppé) | 64 412 | 49 |
| création d'une membrane et de son mandataire | 53 697 | — |

Le prix d'un passage : `doesNotUnderstand:` (un `Message` alloué), `perform:withArguments:`, un gestionnaire `on:do:` posé à chaque envoi (traduction des erreurs en `MembraneError`), `collect:` des arguments, la recherche dans la table par identité pour chaque objet qui traverse. Nouveau banc `bench/edge.st` (8 000 unités : 2 000 directs, 2 000 `bump`, 2 000 `same`, 2 000 `fresh` à travers une membrane restreinte) : 40 523 instructions par unité ; pas encore dans `bench/baseline.txt` (référence posée à la fin du plan, après les mandataires compilés).

### Inventaire des usages

| Où | Quoi |
|---|---|
| `89-vatmembrane.st` | `Edge` (réglages : sélecteurs permis, `transitive:`, `check:`, `revoke`), `Membrane` (alias), `MembraneRef` (mandataire sans superclasse), `DirectoryCapability` (capacité d'exemple), `Edge kindOf:` / `describe:` |
| `93-desktopvat.st` | `DesktopFacet` : facette (non transitive) sur `DesktopService`, deux sélecteurs (`message:`, `show:title:`), arguments vérifiés (chaînes bornées) ; `VatExtensions facet` la donne au vat des extensions |
| `82-domainlocal.st` | `BindingTable wrap:as:allowing:transitive:` : liaison `#wrapped` d'un domaine (le bord est rendu pour être révoqué) |
| `94-tools.st` | inspecteur : ligne « bord » (`Edge describe:`) |
| `84-typesprims.st`, `88-vat.st` | `MembraneRef` parmi les mandataires sans superclasse (types, références des vats) |
| `Edge>>protocol` | ce que le bord laisse passer comme `TyProtocol` (vérificateur de types) |
| tests | `89-edge`, `89-vatmembrane`, `82-bindings`, `99-moduletools`, `89-vattools`, `37-numbers-io` |
| guides | `docs/domaines.md` (bords), `docs/vats.md` (membranes) |

Aucune membrane n'est posée implicitement : les vats légers échangent des `LightRef` (références à terme), les conteneurs copient ; un bord n'existe que là où le code en crée un.

### Catalogue des perçages

`tests/stl/89-edge-catalog.st` essaie chaque cas sous trois bords : facette, membrane restreinte au protocole de l'objet, membrane qui permet tout. Les étapes suivantes font passer les « perce » à « tient » ; ce fichier en garde la trace.

| Cas | Facette | Membrane (protocole) | Membrane (tout) |
|---|---|---|---|
| état interne rendu (`items`), modifié | perce | refusé | perce |
| objet rendu dans une structure (`{self. 1}`) | perce | tient | tient |
| bloc gardé par l'objet, appelé après révocation | perce | tient | tient |
| receveur d'un bloc reçu (le détenteur) | perce | tient | tient |
| exception qui porte l'objet | tient | tient | tient |
| champ lu par `instVarAt:` | refusé | refusé | perce |
| `becomeForward:` sur le mandataire | refusé | refusé | perce |
| `perform:` d'un sélecteur non déclaré | refusé | refusé | perce |
| **cible lue par `membraneTarget`** | perce | perce | perce |
| **bord lu par `membraneOf`** (révocable par le détenteur) | perce | perce | perce |
| `class`, `printString` | tient | tient | tient |

Identité et mémoire : un même objet rendu deux fois donne le même mandataire (table par identité) ; le mandataire n'est pas `==` à l'objet ; après 1 000 objets neufs rendus puis collectés, la membrane garde **1 002** mandataires (tables fortes : rien n'est jamais rendu tant que la membrane vit).

Ce qui ressort :

- **Le trou le plus grave** : `membraneTarget` et `membraneOf` sont des méthodes du mandataire lui-même (pour le bord et l'inspecteur) ; tout détenteur obtient la cible, ou le bord et donc `revoke`. À fermer en premier (étape 5, mais le correctif est simple : le bord lit les champs du mandataire par la réflexion, le mandataire ne les expose plus).
- **La membrane qui permet tout** n'atténue rien : réflexion (`instVarAt:`, `becomeForward:`), `perform:`. Les vues règlent ça : un objet n'est jamais enveloppé sans vue, la vue par défaut d'un bord n'est pas « tout ».
- **Même restreinte, la liste de sélecteurs s'applique à tout ce qui sort** : la collection rendue par `items` ne répond qu'au protocole de la boîte (d'où « refusé » pour `add:`, mais aussi pour `size` ou `do:`). C'est pourquoi `DesktopFacet` est une facette : une membrane rendrait inutilisable ce que le bureau rend. Les vues par classe (étape 2) règlent ça.
- **Mémoire** : tables par identité fortes. Étape 4.

Le cas « réflexion depuis un vat léger » (miroirs) sera ajouté à l'étape 5.

## Étape 1 : vues déclarées et traversée

- **Vues** (`st/kernel/89-views.st`) : pragma `<view: #nom>` ou `<view: #(#a #b)>` sur une méthode ; `Behavior>>viewNames`, `viewSelectors:`, `hasView:`, `viewNamed:` (une `View` : `owner`, `name`, `selectors` triés, `includes:`, `protocol` en `TyProtocol`, écrite `Compte@lecteur`), `ViewError` pour une vue inconnue. Les pragmas sont lus dans le source des méthodes (`StParser`, comme les pragmas des tests ; seulement les méthodes dont le source contient `<view:`), pas de cache : une vue se calcule quand un bord la demande (le cache viendra avec les mandataires compilés, étape 3).
- **Héritage** : la vue suit la recherche ; une sous-classe qui redéfinit une méthode sans pragma la retire de la vue ; les sélecteurs privés des composites (`sel@emplacement`) n'y entrent jamais ; un composite a les vues de ses composants sur ses sélecteurs exportés (le source recompilé garde le pragma).
- **Traversée déclarée** : `Behavior>>edgeCrossing` (`#wrap` par défaut ; `#value` pour nil, booléens, `SmallInteger`, `Character`, `Symbol`, flottants, grands entiers ; `#copy` pour `String`, `ByteArray`, `Array`, `Fraction`). `Edge>>wrap:side:depth:` lit la déclaration au lieu de sa liste de classes : une copie d'octets est une `shallowCopy`, une copie à pointeurs fait traverser chaque champ (`Edge>>copy:side:depth:`, au-delà de 32 niveaux l'objet est enveloppé, comme les tableaux avant). Même résultat qu'avant pour les classes de la liste ; une sous-classe d'une classe copiée est maintenant copiée elle aussi (ses champs traversent : rien ne fuit), et une classe de l'utilisateur peut se déclarer copiée (`VuPoint` dans le test).
- Tests : `tests/stl/89-views.st` (vues, héritage et redéfinition, plusieurs vues, vue inconnue, protocole, composite, traversée déclarée, copie champ par champ dans les deux sens) ; `89-edge`, `89-vatmembrane`, `89-edge-catalog`, `82-bindings` inchangés.

## Étape 2 : le bord par vues

- `Edge on: obj view: #v` / `views: #(…)` : chaque objet qui sort (côté de celui qui tient le mandataire) est enveloppé avec les sélecteurs des vues nommées que **sa** classe déclare ; plus une liste unique appliquée à tout ce qui sort (c'est ce qui rendait la membrane restreinte inutilisable : la collection rendue ne répondait qu'au protocole de la boîte). L'objet de départ doit avoir une de ces vues (`ViewError`).
- **Objet sans vue** : `otherwise:` `#opaque` (défaut : rendu, comparé, repassé de l'autre côté où il redevient l'objet, aucun message), `#refuse` (il ne sort pas : `NotAllowed` à la traversée), `#all`. `allowing: sélecteurs for: classe` pour une classe du noyau sans pragma.
- **Blocs** qui sortent : appelables (`value`…, `valueWithArguments:`, `numArgs`) tant que le bord vit ; rien d'autre (`method` refusé). Ce qui entre (arguments, blocs du détenteur) reste enveloppé sans restriction dans l'autre sens, comme avant.
- Permis calculés par classe à la première traversée (cache du bord : les vues d'une classe modifiée ensuite ne sont pas relues ; ce sera le cache des mandataires compilés à l'étape 3). `Edge describe:` donne les vues (`wrapped, membrane, vues : lecteur guichet`), `protocol` le protocole de l'objet de départ.
- `facet:` et `transitive:` restent jusqu'à la migration de leurs usages (étape 6).
- Catalogue : colonne « bord par vues » ; tout tient sauf `membraneTarget` et `membraneOf` (étape 5). La membrane ouverte (`Edge on:` sans rien) perce toujours (réflexion, `perform:`) : c'est le réglage « tout permis ».
- Tests : `tests/stl/89-edge-views.st` (objet de départ, vue d'un objet rendu, opaque, refus, tout permis, sélecteurs explicites, valeurs et copies, blocs dans les deux sens, révocation, describe, protocole).

## Étape 3 : mandataires compilés

- Un bord par vues crée, pour une classe et les noms de vues du bord, une **sous-classe privée de `MembraneRef`** (`MembraneRef[EvCompte]`, `primPrivateSubclass:mirror:` comme les composites, aucune primitive nouvelle) dont chaque sélecteur permis est une vraie méthode : révocation vérifiée, arguments enveloppés vers l'objet, erreur traduite (`Edge>>failed:` : `MembraneError` avec le texte seulement, une révocation ressort telle quelle), résultat enveloppé vers le détenteur. Un sélecteur non permis tombe dans `doesNotUnderstand:` du générique (`NotAllowed`). La classe répond `class` → `MembraneRef` (`Edge kindOf:`, retour d'un mandataire de l'autre côté) ; `basicClass` donne la vraie.
- Seulement côté `#out`, bord par vues, sans vérification d'arguments, transitif, ensemble fini et non vide, sans sélecteurs explicites pour la classe (`allowing:for:` : générique) ; un sélecteur que `MembraneRef` définit lui-même n'est pas compilé. Sans miroir de structure (processus d'un vat léger) ou si la compilation échoue : le générique (`#none` gardé).
- **Cache des vues par classe** (`View`, variable de classe partagée `Cache`) : vues déclarées (lire les pragmas analyse les sources : la création d'un bord par vues coûtait 500 000 instructions, toutes passées à relire les sources), sélecteurs triés de chaque vue, et par liste de noms de vues d'un bord : les sélecteurs permis et la classe compilée. Jeté pour la classe et ses sous-classes à `ClassHistoryStore changed:` (compile:, removeSelector:…) et au montage d'un composite ; `View flush` après une installation brute. Un bord déjà créé garde ses permis (comme à l'étape 2) ; les bords suivants voient la vue nouvelle. Le cliquet `#writtenClassVariables` (200) tient : un seul cache, celui de `View`.
- Mesures (instructions de la VM par envoi, à chaud, `--compiler lisp`) :

| Envoi | membrane (`Edge on:`) | bord par vues, étape 2 | bord par vues, compilé |
|---|---:|---:|---:|
| `bump` (rend un entier) | 29 047 | 22 750 | 12 280 |
| `same` (rend l'objet : son mandataire) | 36 808 | 30 219 | 20 040 |
| `pass: o` (argument enveloppé puis rendu) | 48 596 | 36 591 | 27 704 |
| `fresh` (objet neuf sans vue : opaque) | 68 573 | 79 617 | 84 481 |

  Un envoi direct coûte 1 307. Le reste du coût compilé : `on:do:` (≈ 6 500, la traduction des erreurs) et `wrap:side:` du résultat (≈ 3 000 pour un entier). Un objet neuf paie la table de l'identité (`IdentityDictionary`, qui grandit sans fin : étape 4) et, pour un bord par vues, une recherche de plus (permis de sa classe). Créer un bord par vues : ≈ 190 000 (contre 58 000 pour une membrane : `ViewError` sur l'objet de départ, tables).
- Tests : `tests/stl/89-edge-views.st` (classe privée par classe et vues, `class`, mots-clés et binaires, erreur traduite, sélecteur refusé, objet rendu compilé ou générique, sélecteurs explicites, vue changée puis relue, révocation) ; `tests/stl/89-views.st` (méthode compilée ensuite : la vue se relit).

## Étape 4 : identité et mémoire

- Les tables d'identité du bord (objet → mandataire, un côté chacune) retenaient tout : chaque objet qui avait traversé et son mandataire, jusqu'à la révocation (catalogue : 1 002 mandataires gardés après 1 000 objets neufs rendus). Elles sont maintenant des `EdgeTable` qui ne retiennent rien : clé = `identityHash` de l'objet (l'oid, stable quand l'objet bouge), valeur = `WeakRef` du mandataire (un tableau de `WeakRef` quand deux objets ont la même clé : seulement si une classe redéfinit `identityHash`). Une entrée vaut tant que le mandataire vit, et le mandataire tient l'objet : tant que quelqu'un tient le mandataire, le même objet rendu donne le même mandataire (après des collectes aussi) ; quand plus personne ne le tient, il est collecté et l'objet en aura un neuf, ce que personne ne peut distinguer. Pas besoin d'éphémérons.
- Les `WeakRef` mortes sont rendues (`release`, cellule réutilisée) par un balayage quand la table a doublé depuis le précédent, **et** qu'une cellule faible a été vidée depuis (`WeakRef clearedCount`) : sans cela, la table qui grandit sans mort se balayait à chaque doublement (un objet neuf coûtait 151 000 instructions). `revoke` rend toutes les cellules. `Edge>>proxyCount` : mandataires vivants connus (balaie).
- Coût (instructions par envoi, mêmes conditions qu'à l'étape 3) : un envoi qui rend une valeur ne change pas (membrane 29 051, vues 12 288) ; un objet déjà vu : 36 808 → 40 203 (membrane), 20 040 → 23 429 (vues) ; un objet neuf : 68 573 → 95 271 (membrane), 84 481 → 110 089 (vues). L'insertion dans un dictionnaire qui grandit coûte à elle seule 15 000 à 22 000 instructions (`Dictionary` ou `IdentityDictionary`, clés entières ou objets) ; s'y ajoutent la `WeakRef` (2 400) et la part du balayage. Les cellules faibles sont parcourues à chaque collecte mineure (`weak-minor!`) : un bord qui garde des centaines de milliers de mandataires vivants le paierait à chaque collecte.
- Catalogue : 2 mandataires gardés au lieu de 1 002 (le cas « mandataires gardés à jamais » ne perce plus) ; il lit `e proxyCount` au lieu du champ.
- Tests : `tests/stl/89-edge-identity.st` (même mandataire des deux côtés, après deux collectes ; mandataires lâchés collectés puis oubliés, gardés qui restent ; collision d'`identityHash` ; révocation).

## Étape 5 : perçages et sécurité

- Le mandataire ne rend plus ni son objet ni son bord : `membraneTarget`, `membraneOf` et `membraneSide` sont retirés de `MembraneRef` (un tel message part vers l'objet, comme tout autre : refusé, ou incompris par l'objet). Le bord lit l'objet par `membraneTargetFor: lui-même` (et `membraneSideFor:`, `membraneIsOf:`), comparé par identité : seul celui qui tient le bord le peut, et le bord ne sort jamais (`Edge describe:` passe par `membraneDescription`, qui ne rend que du texte ; la table d'identité connaît son bord : `EdgeTable on:`). Un autre bord présenté : `NotAllowed` (« not this edge »).
- Catalogue : `membraneTarget` et `membraneOf` tiennent dans les quatre colonnes ; deux cas ajoutés, qui tiennent : la cible demandée avec un autre bord, une méthode d'`Object` appliquée au mandataire (`valueWithReceiver:` refuse un receveur qui n'est pas de la classe de la méthode). La membrane ouverte perce toujours par `instVarAt:`, `becomeForward:`, `perform:` : c'est le réglage « tout permis » (ces messages vont à l'objet).
- **Sécurité réelle dans un vat léger** (`tests/stl/89-edge-vat.st`, code compilé pour le vat et exécuté dans un de ses processus) : les sélecteurs permis passent (importés par la vue du vat : sinon le vat envoie ses propres symboles, que rien ne comprend), le reste est refusé ; ni `thisContext` ni `MembraneRef` ne se lient, `signalerContext` n'est pas compris (vue standard), `compile:` non plus. **Limite** : un vat à qui l'hôte importe `signalerContext`, `sender` et `receiver` voit la pile depuis un gestionnaire d'exception, bord et objet compris : ces sélecteurs valent `thisContext`. Ce n'est pas propre aux erreurs traduites par le bord (un bloc du détenteur rappelé par l'objet a les cadres de l'objet sous lui) : ne pas les importer dans un vat qu'on enferme.
- **Dans l'hôte**, la réflexion perce tout (miroir racine, contextes : un gestionnaire remonte de `signalerContext` jusqu'au bord et à l'objet) : le bord y est une discipline d'autorité, pas une frontière contre du code malveillant ; la frontière est le vat ou le module sans miroir.
- Tests : `tests/stl/89-edge-catalog.st` (réenregistré), `tests/stl/89-edge-vat.st`.

## Étape 6 : un seul bord

- `Edge facet:allowing:`, `Edge on:allowing:transitive:`, `isTransitive` et `allowed` sont retirés. Tout bord passe par le chemin des vues : `Edge on: x views:` (ou `view:`), `Edge on: x allowing: sélecteurs` (vues vides, sélecteurs explicites pour la classe de x, le reste opaque), `Edge on: x` (tout permis : `otherwise: #all`, un bloc qui sort permet tout). `forward:` n'a plus de branche non transitive. Le bord retient la classe de l'objet de départ (`rootClass` : `protocol`, `describe`) au lieu de la relire dans le mandataire.
- Les mandataires compilés servent aussi aux sélecteurs explicites : la clé du cache de la classe devient les noms des vues, `|`, puis les sélecteurs explicites triés (`View edgeEntryOf:views:extra:`).
- **Défaut corrigé** : un mandataire compilé créé avant `check:` (c'est le cas du mandataire de départ : `DesktopFacet` pose sa vérification après la création) transmettait sans vérifier. Le mandataire compilé teste maintenant `membraneOf isPlain` (ni révoqué ni vérification) au lieu de `isRevoked`, et passe sinon par le chemin générique (`forward:arguments:target:side:`, qui vérifie et lève la révocation) : même coût. Trouvé par `tests/stl/88-vatextensions.st` (« a desktop facet takes strings »).
- Migrations : `DesktopFacet` (`on:allowing:` + vérification), `BindingTable wrap:as:allowing:` (le bord ; `wrap:as:views:` ajouté, `wrap:as:allowing:transitive:` retiré). Sémantique changée là où une liste unique valait pour tout ce qui sortait : `tests/stl/89-vatmembrane.st` déclare `size` pour `OrderedCollection` (`allowing:for:`).
- Catalogue : la colonne facette disparaît ; elle perçait par l'état interne rendu, l'objet rendu dans une structure, le bloc gardé après révocation et le receveur d'un bloc reçu (tout ce qu'un bord transitif enveloppe). Colonnes : sélecteurs explicites, tout permis, vues.
- Tests : `tests/stl/89-edge.st` réécrit (sélecteurs explicites : arguments enveloppés, collection rendue opaque, bloc qui reçoit le mandataire, vérification sur un objet rendu aussi) ; `89-edge-catalog`, `89-edge-views`, `99-moduletools`, `82-bindings`, `89-vatmembrane` mis à jour.

## Étape 7 : traversées, outils, types

- **Un mandataire traverse par référence, jamais par copie.** Par référence, il marche tel quel : dans un vat léger (même tas : le mandataire lui-même, `tests/stl/89-edge-vat.st`), vers un conteneur (`w offer: p` : une `FarRef` sur le mandataire ; sélecteur permis, refus, révocation vus de l'autre VM). Par copie, une vue ne serait qu'une promesse : la copie emporterait l'objet entier, que la VM d'arrivée (racine, miroir) lit comme elle veut. La décision du plan (« une vue voyage par son nom, refaite à l'arrivée ») est donc abandonnée pour les copies : Wire (`WireError` : « a membrane reference does not copy », primitive et code Smalltalk d'accord), le registre de données (`DataError`, déjà) et la base objet (`DbError` au commit : « a membrane reference is not stored ») refusent un mandataire par leur propre erreur ; avant, Wire et la base objet lui envoyaient `isFraction` ou `dbIsStub`, refusés par le bord (`NotAllowed`, pas l'erreur du format). Ces refus n'envoient au mandataire que `class`.
- **Outils** : la définition d'une classe dans le Browser montre ses vues en commentaire (`"vues : gerant (depose: retire:) ; guichet (depose:) ; lecteur (historique solde)"`, `Behavior>>viewsComment`, par les miroirs de classe : vide pour une classe d'un autre monde) ; l'inspecteur montrait déjà le bord d'une référence (ligne « bord », `Edge describe:`).
- **Types** : une vue est un protocole structurel (`View>>protocol`, étape 1), ce qu'un bord laisse passer aussi (`Edge>>protocol`) ; rien de plus à cette étape.
- Tests : `tests/stl/89-edge-crossing.st` (Wire, registre, base objet, conteneur), `tests/stl/89-views.st` (commentaire des vues, définition du Browser).

## Étape 8 : démonstration, banc, bilan

- **Démonstration** (`tests/stl/89-edge-demo.st`) : un compte déclare `#guichet` et `#lecteur` ; un guichet (vat léger) dépose mais ne lit pas l'historique, un auditeur (autre vat) lit mais ne dépose pas ; l'opération que rend le compte n'a que la vue de sa propre classe (montant lisible, `annuler` refusé) ; l'hôte révoque le guichet, l'auditeur continue.
- **Défaut trouvé par la démonstration** : la première lecture des vues d'une classe peut avoir lieu dans un processus d'un vat (l'objet rendu traverse là). Le parseur y fabrique les symboles du vat : `#view:` ne correspondait plus et le cache partagé gardait « aucune vue » pour tout le monde. `viewsOfMethod:` compare le texte du pragma et rend des symboles globaux (`Symbol globalNamed:`). De même, un vat ne peut pas créer de sous-classe de `MembraneRef` : le mandataire compilé est sauté **sans rien garder** (`m allows: MembraneRef`), pour que l'hôte le compile ensuite.
- **Coût fixe de la lecture des vues** : relire les sources de toutes les méthodes héritées coûtait 87 millions d'instructions à la première traversée de chaque classe (`includesSubstring:` de `97-pipe.st`, une boucle qui copiait une sous-chaîne à chaque position : 600 000 instructions par méthode). Une classe part maintenant des vues de sa superclasse (en cache) et ne relit que ses propres méthodes, et `includesSubstring:` passe par la recherche primitive (`indexOfSubstring:`) : 82 → 2 millions pour les 135 méthodes d'`Object`. Tout le noyau en profite (banc `compile` −30,7 %, `stcompile` −6,8 % : références non mises à jour, sans accord).
- **Banc** `bench/edge.st` : 32 180 instructions par unité (40 523 à l'étape 0, pour un bord moins sûr), ligne ajoutée à `bench/baseline.txt`. `./bench/check.sh` signale `gcpause` à +3,70 % : même compte sur master (1 680 507 662 contre 1 680 579 454 instructions), donc antérieur à cette branche ; les autres bancs prennent environ +1 % depuis la référence, déjà sur master.
- **Bilan** : un seul bord, toujours transitif ; les vues déclarées par pragma décident, classe par classe, de ce qui passe ; un envoi coûte 12 288 instructions par un mandataire compilé (29 051 par le générique, 1 307 en direct) ; le bord ne retient rien ; le mandataire ne rend ni son objet ni son bord ; il traverse par référence, jamais par copie. Limites : dans l'hôte, la réflexion passe outre ; un vat à qui l'on importe les sélecteurs des contextes voit la pile ; un objet neuf qui sort coûte environ 95 000 instructions (insertion dans un dictionnaire qui grandit, `WeakRef`).
