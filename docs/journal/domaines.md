# Domaines, unités et bords : une notion pour les frontières

Plan du 2026-12-07, commencé le 2026-12-09 (branche `domaines`, un commit par étape ; état par étape à la fin de ce fichier). But : arrêter la multiplication des notions voisines (conteneurs, mondes, `VmWorld`, vats, vats légers, membranes, facettes, talents, composites, modules, miroirs des primitives) et les ramener à **quatre notions** (unité, domaine, bord, liaison), dont les autres sont des réglages. On cherche une seule métaphore, au lieu d'une classe par cas.

## Constat

| Notion actuelle | Ce qu'elle règle en réalité |
|---|---|
| Conteneur / `VmWorld` / `World` | un espace d'objets à tas séparé, panne isolée, quotas ; échanges par copie (Wire) ou références lointaines |
| Vat (sur un lien) | un espace d'objets à tours E stricts, bord lointain (`FarRef`, promesses) |
| Vat léger | idem, mais dans le même tas (`LightRef`), avec table de symboles et autorité atténuée en option |
| Globales, `Smalltalk`, variables de classe, `VatView` | ce qu'un nom désigne, et donc l'autorité ambiante et l'état partagé |
| `VatModule` / `ModuleLinker` / `ModuleInstance` | une description de classes et d'extensions, liée dans un vat, tout ou rien, reliée à nouveau au rechargement |
| `Membrane` / `MembraneRef` | une règle de bord transitive et révocable |
| Facette, `DesktopFacet` | une règle de bord non transitive, autour d'un seul objet |
| Talents (remplacés), composites (en cours) | une description (état privé, fournit/requiert) assemblée à l'échelle d'un objet, remplaçable |
| Modules (plan) | une description (noms privés, exports/imports) assemblée à l'échelle du système, déchargeable |
| `Capability`, `vat-deny`, miroirs des primitives (plan) | ce qu'un code peut atteindre en dehors de ses objets |

Les composites et les modules ont presque la même structure : état ou noms privés, fournit/requiert, assemblage en ordre topologique tout ou rien, remplacement = nouveau lien + migration. Les vats, vats légers et conteneurs ne diffèrent que par quelques réglages. Une membrane et une facette ne diffèrent que par la transitivité.

## Les quatre notions

### 1. L'unité (ce qu'on assemble)

Une **unité** est une description qui déclare ce qu'elle **fournit** et ce qu'elle **requiert**, plus un contenu (classes, méthodes, extensions, état privé). On l'**instancie par un lien** (link) : résolution des requis, détection des conflits, vérification, tout ou rien. Le lien peut se faire à blanc. **Remplacer** une unité liée, c'est refaire le lien à partir de l'instance précédente et migrer les données (`migrateFrom:`). **Retirer** une unité, c'est rétablir ce qu'elle avait remplacé.

Échelles :
- **composant** : unité à l'échelle d'un objet. Ses requis sont satisfaits par les autres composants du composite ; le composite est le lien.
- **module** : unité à l'échelle du code. Ses requis sont satisfaits par d'autres modules et par la plateforme.
- **paquet** : un module qu'on peut décharger (pile des définitions écrasées).

### 2. Le domaine (où vivent les objets)

Un **domaine** est un espace d'objets avec ses noms, son autorité et ses bords. On le décrit par des **réglages** :

| Réglage | Valeurs |
|---|---|
| `memory` | `#shared` (même tas) / `#separate` (VM enfant) |
| `edge` | `#direct` / `#wrapped` (révocable) / `#eventual` (asynchrone, promesses) / `#copy` (Wire) |
| `names` | `#host` / `#own` (table de symboles propre) |
| `authority` | ce qui est accordé : ensemble de capacités, rien par défaut hors du préréglage `host` |
| `failure` | `#shared` / `#isolated` (budgets, quotas, `maxMemory:`) |
| `turns` | `#sync` / `#strict` (E : `wait` interdit pendant un tour) |
| `priority` | 1-9 (conteneurs, file déterministe) |

Préréglages, construits sur les classes actuelles (qui restent en dessous) :

| Préréglage | memory | edge | names | authority | failure | turns | Construit |
|---|---|---|---|---|---|---|---|
| `host` | shared | direct | host | toute | shared | sync | le système lui-même |
| `module` | shared | direct | own | accordée au lien | shared | sync | table de symboles sans vat |
| `lightVat` | shared | eventual | own ou host | accordée | isolated (mémoire) | strict | `Vat` |
| `vat` | separate | eventual | own | accordée | isolated | strict | `Vat` sur un lien |
| `container` | separate | copy | own | accordée, scellable | isolated | sync | `VmWorld` + `WorldSpec` |

**Ce qui ne s'unifie pas et reste visible** : tas partagé ou séparé (coût des échanges, mémoire recopiée, isolement des pannes). L'unification porte sur le modèle, le protocole et les outils, pas sur le code d'exécution : `Vat`, `VmWorld`, les primitives des VM enfants restent.

### 3. Le bord (comment une référence sort)

Un **bord** est la règle appliquée à une référence qui franchit la frontière d'un domaine ou d'un objet : sélecteurs permis, transitivité (les arguments et résultats sont enveloppés aussi), révocation, mode (`direct`, `wrapped`, `eventual`, `copy`). Membrane = bord transitif ; facette = bord non transitif sur un objet ; `LightRef`, `FarRef`, Wire = bords des préréglages de vats et conteneurs ; les exports d'un composite ou d'un module = bord statique (par symboles), alors que la membrane est un bord dynamique (par référence, révocable).

### 4. Les liaisons (ce qu'un nom désigne)

Une **globale** n'est pas une notion à part : c'est une **liaison** (nom → case) que le domaine donne au code qu'il lie. Les globales sont aujourd'hui l'endroit où se cachent l'**autorité ambiante** (nommer `Smalltalk`, `Fs`, `Processor`, `Transcript`, `StructureMirror` suffit pour s'en servir) et l'**état partagé** (globales écrites, variables de classe, caches). `VatView` en est déjà l'ébauche (modes `#share`, `#module`, `#private`, `#absent` ; liaisons figées au lien, littéraux d'Associations par instanciation dans `ModuleLinker`).

Genres de liaisons, chacun avec sa règle :

| Genre | Exemples | Règle |
|---|---|---|
| **constante** | classes, symboles, `nil`/`true`/`false` | partagée en lecture seule, sans risque (déjà : tables gelées, structure par miroir) |
| **service** | `Smalltalk`, `Fs`, `Processor`, `Transcript`, `Display`, `StructureMirror system` | c'est une **capacité** : un requis, accordé ou non, éventuellement atténué ou derrière un bord |
| **état du domaine** | globales écrites (`Smalltalk at:put:`), variables de classe | **une case par domaine** par défaut ; partagée seulement si déclarée (`share:`), et alors c'est un canal entre domaines, visible dans l'outil |
| **dynamique** | environnement du processus (`#cwd`, variables, redirection du Transcript, `#fileAccess`) | par processus, hérité par copie (déjà) ; le domaine en fixe les valeurs de départ |

Conséquences :
- **Variables de classe d'une classe partagée** : aujourd'hui un vat léger qui se sert d'une classe de l'hôte en partage les variables de classe (les caches déplacés de `Smalltalk` vers des variables de classe pour marcher dans un vat sont un état commun hôte/vat). Elles deviennent de l'état du domaine : une case par domaine, ou partage déclaré.
- **`Smalltalk`** cesse d'être un dictionnaire universel : c'est la vue des liaisons du domaine courant (`Smalltalk at: #Foo` = résolution dans le domaine ; `at:put:` = état du domaine). Le préréglage `host` garde le comportement actuel.
- **Le lien** résout chaque nom libre d'une unité en une liaison du domaine ; un nom absent est une `LinkError` (plus de globale `nil` créée en silence). Les services requis apparaissent dans la liste des requis : on voit l'autorité d'une unité en lisant ses liaisons.
- Côté runtime, rien de neuf pour l'exécution : `PUSH_GLOBAL`/`STORE_GLOBAL` lisent déjà une Association littérale ; ce qui change, c'est quelle Association le lien met dans les littéraux (comme `ModuleLinker` le fait déjà pour les vats). Coût nul après le lien.

### Le fil qui relie : les requis sont des capacités

> Tout ce qu'une unité peut atteindre lui vient de ses requis, et c'est le domaine où on la lie qui les satisfait.

Un requis peut être un **sélecteur** (fourni par une unité voisine), un **nom** (classe, globale importée) ou une **capacité** (genre de primitive de `vat-deny`, `DirectoryCapability`, facette du bureau, réseau). Le domaine les satisfait au lien ou refuse le lien (`LinkError`) ; il n'y a plus d'autorité implicite pour le code lié dans un domaine qui n'est pas `host`. Les miroirs des primitives (plan suspendu) deviennent un cas particulier : le requis est une primitive, satisfaite par un miroir.

## Étapes

Chaque étape garde le système entier vert (les classes actuelles restent, les nouvelles notions sont d'abord des façades) et ajoute ses tests, son entrée de journal, sa part du guide `docs/domaines.md`.

**0. Conception et nomenclature.** Noms définitifs (`Unit`, `UnitLinker`, `Domain`, `Edge`, `LinkError`, `requires`/`provides`), table des réglages et des préréglages, correspondance exacte avec l'existant (quelles classes deviennent des façades, lesquelles restent des implémentations), règles pour les deux compilateurs (aucun changement prévu de la syntaxe ici : les déclarations passent par des pragmas ou des descriptions). Coordination avec le chantier des composites (voir plus bas). Ébauche du guide.

**1. Le bord unifié.** `Edge` (ou `Membrane` généralisée) : `on:allowing:transitive:`, révocation, mode. `Membrane on:` = bord transitif ; facette = `transitive: false`. `DesktopFacet` réécrite comme bord non transitif plus sa vérification des arguments. `LightRef` et `FarRef` répondent à `edgeKind`. Tests de fuites (`self` rendu, blocs, exceptions, `==`, tables par identité), révocation, transitivité sur les arguments et les résultats.

**2. Unité et lieur génériques.** Extraire de `ModuleLinker` un `UnitLinker` indépendant du vat : description (fournit, requiert, classes, extensions, état), lien à blanc, tout ou rien, rétablissement en cas d'échec, lien à partir de l'instance précédente + migration, retrait (pile des définitions écrasées). `ModuleLinker` devient le lieur des unités dans un vat (spécialisation : symboles du vat, miroir). Non-régression : suites des vats légers, modules instanciés, rechargement, publication.

**2b. Liaisons.** `Binding` (genre, mode, case) et table de liaisons d'un domaine, généralisant `VatView` ; le lieur résout les noms libres d'une unité contre elle (`LinkError` pour un nom absent) ; inventaire des globales du noyau classées par genre (constante, service, état, dynamique) ; variables de classe d'une classe partagée = état du domaine (une case par domaine, `share:` explicite) ; `Smalltalk at:`/`at:put:` relus comme vue du domaine courant (`host` inchangé). Tests : un vat léger qui écrit une variable de classe d'une classe de l'hôte ne la change plus pour l'hôte ; partage déclaré ; nom absent au lien ; banc inchangé (rien à l'exécution).

**3. Composites sur le lieur générique.** Le montage d'un `CompositeLayout` devient le lien d'unités : composant = unité, requis satisfaits par les autres emplacements, initialisation dans l'ordre du lien (étape 3 des composites), remplacement par classe = nouveau lien + `migrateFrom:` (étape 4), par instance = lien dans une classe cachée (étape 5). Les étapes 0-2 des composites (portée de composant dans les deux compilateurs, aplatissement, `local`, exports, conflits) ne changent pas.

**4. Les requis sont des capacités.** Une unité déclare ses requis de capacité (liaisons de service de l'étape 2b, genres de primitives, répertoires, facettes, réseau). Le lien dans un domaine non `host` ne les satisfait que s'ils sont accordés ; sinon `LinkError` qui les énumère. Le `cap grant:` d'un vat se déduit des requis accordés (manifeste) ; `vat-deny` et `vmw-sealed-denied?` restent le mécanisme d'exécution, mais une autorité refusée se voit au lien plutôt qu'à la première primitive. Tests : requis manquant, accordé, atténué (répertoire restreint), révoqué en cours de route.

**5. Le domaine.** `Domain` : réglages, préréglages `host`, `module`, `lightVat`, `vat`, `container`, et un protocole commun : `link: anUnit`, `unlink:`, `eval:`, `grant:`, `edge`, `report` (mémoire, instructions, budgets, processus), `revoke`, `close`. Construit `Vat`, `VmWorld`/`WorldSpec` en dessous ; un réglage incohérent (`memory: #separate` avec `edge: #direct`) est refusé. `Application class>>placement` rend un préréglage de domaine au lieu d'un symbole ad hoc. Tests : chaque préréglage, mêmes résultats que les classes actuelles sur les suites existantes.

**6. Modules.** Le préréglage `module` : table de symboles sans vat (`VatSymbols` généralisée), symboles privés et exports (bord statique), imports = requis de noms, paquets déchargeables par le retrait de l'étape 2. Reprend les choix du plan des modules : global par défaut, privé déclaré, `asSymbol` global et `asSymbolIn:`, conflits d'extensions exportées refusés au lien (`<overrides>` pour les voulus). Les deux compilateurs : rien de neuf si la table est choisie au lien (comme pour les vats légers).

**7. Persistance et échanges.** Noms qualifiés (instance de domaine ou d'unité + nom) dans la base objet, Wire, le registre, les changesets, le cache compilé et l'image ; hash des classes pour les composites et les classes de module (étape 7 des composites) ; un bord `#copy` se décrit par le registre de données.

**8. Outils.** Un seul outil « Domaines » qui remplace l'entrée commune de `WorldTool`, `VatTool` et `VatProcessTool` (vues par préréglage, réglages affichés, autorité accordée, bords, mémoire) ; Browser : provenance d'une méthode (unité, emplacement, module) et homonymes ; inspecteur : bord d'une référence (révoquée, transitive, lointaine) ; types : un export ou une facette = protocole structurel (`TyProtocol`).

**9. Ménage et bilan.** Vocabulaire unique dans les guides (`docs/vats.md`, `docs/composites.md`, `docs/applications.md` renvoient à `docs/domaines.md`), règles d'`AGENTS.md` regroupées, alias gardés pour la compatibilité (`Membrane`, `DesktopFacet`) ou retirés, journaux reliés. Mesures : bancs inchangés (`./bench/check.sh`), mémoire (`Smalltalk memoryReport`).

## Coordination avec le chantier des composites

Le chantier des composites est en cours (worktree `composites`, étape 0 faite, étape 1 commencée). Ses étapes 0-2 sont indépendantes de ce plan et peuvent continuer. Ses étapes 3-5 (initialisation, remplacement par classe et par instance) gagnent à attendre les étapes 1-2 ici, pour ne pas écrire un second lieur qui divergera de `ModuleLinker`. Proposition d'ordre : composites 0-2, puis domaines 0-2, puis domaines 3 (= composites 3-5 sur le lieur commun), puis la suite des deux plans.

## Ce que ce plan absorbe

- plan des facettes et talents : facettes et membranes → étape 1 ; talents et recettes → composites (déjà) ;
- plan des modules → étapes 2, 6, 7 ;
- plan des miroirs des primitives → étape 4 (requis de primitive satisfait par un miroir) ;
- plan des applications en vats (en pause) → étape 5 (placement = préréglage) ;
- FFI distant (plan) → un futur préréglage `process` (memory `#separate`, edge `#eventual`, hors de la VM).

## Étape 0 : conception et nomenclature (faite le 2026-12-09)

### Ce qui existe déjà depuis le plan

Le plan « sans globales, primitives explicites » (`explicite.md`, PR #28) et les composites (PR #24) ont posé une partie des fondations. On s'appuie dessus au lieu de les refaire :

| Notion du plan | Déjà là | Où |
|---|---|---|
| Unité qui déclare ses requis | chaque fichier du noyau déclare ses noms libres (`"requires: …"`), vérifié par un test | `KernelUnit`, `82-units.st`, `tests/sunit/kernelunits.st` |
| Lien tout ou rien, à blanc, rechargement + migration | pour les modules d'un vat | `ModuleLinker`, `ModuleInstance`, `VatModule` (`88-vatmodule.st`) |
| Liaisons rangées par genre | inventaire constante / service / état, cliquet | `BindingInventory` (`82-inventory.st`), `tests/sunit/inventory.st` |
| État du domaine | une case par domaine (hôte, chaque vat léger) ; partage déclaré | `DomainLocal`, `sharedVariables` (`82-domainlocal.st`) |
| Table des liaisons d'un domaine | vue d'un vat léger, liée une fois | `VatView` (`88-vat.st`) |
| Nom absent | `UndeclaredNameError` hors d'un domaine interactif ; `LinkError` dans un module | `Behavior>>compile:`, `82-reflect.st` |
| Requis de capacité | primitives d'autorité par `Capability` tenue (dernier argument), `FileAccess` dans les vats | `10-object.st`, `25-capability.lisp` |
| Un nom devient une classe (persistance) | un seul point | `ClassRegistry classNamed:` |
| Assemblage d'objets | composites aplatis, exports, conflits | `CompositeLayout` (`83-composite.st`) |
| Bords | membrane transitive, facette du bureau, références légères et lointaines | `Membrane`/`MembraneRef`, `DesktopFacet`, `LightRef`, `FarRef` |

Ce qui manque : un **lieur indépendant du vat**, un **bord** commun, une **table de liaisons** qui ne soit pas propre aux vats, et surtout un **domaine** unique au-dessus de `Vat` et `VmWorld` (aujourd'hui quatre façons de créer, deux sortes de références, deux jeux de limites, deux outils).

### Nomenclature retenue

| Nom | Rôle | Remplace ou généralise |
|---|---|---|
| `Unit` | description : `provides`, `requires`, contenu (classes, extensions, état) | `VatModule` et `KernelUnit` en deviennent des sortes |
| `UnitLinker` | lien générique : résolution, conflits, à blanc, tout ou rien, rétablissement, lien depuis l'instance précédente + migration, retrait | extrait de `ModuleLinker`, qui en devient la spécialisation pour un vat (symboles du vat) |
| `UnitInstance` | une unité liée dans un domaine | `ModuleInstance` en devient la sorte des vats |
| `LinkError` | échec d'un lien (existe : `82-reflect.st`) | gardé ; énumère les requis non satisfaits |
| `Binding` | nom → case : genre (`#constant #service #state #dynamic`), mode (`#share #private #absent #far #wrapped`) | les entrées de `VatView`, les genres de `BindingInventory` |
| `BindingTable` | les liaisons d'un domaine, liées une fois | `VatView` en devient une sorte |
| `Edge` | bord : sélecteurs permis, transitivité, révocation, mode (`#direct #wrapped #eventual #copy`) | `Membrane` (transitive), facette (non transitive) |
| `Domain` | espace d'objets : réglages, liaisons, autorité, protocole commun | façade sur `Vat` (hôte, léger, code de l'hôte) et `VmWorld` (+ lien CapTP) |
| `DomainSpec` | réglages + préréglages, création unique (`Domain spawn: aSpec`) | `Vat light:view:`, `Vat forHostCode:`, `VmWorld spawn:`/`cloneOf:`/`fromTemplate`, `WorldSpec` |
| `DomainLocal` | état par domaine (existe) | gardé tel quel : `currentDomain` rendra le domaine plutôt que le vat |

Les classes actuelles restent l'implémentation ; les nouveaux noms sont d'abord des façades et des superclasses communes. Les anciens constructeurs restent comme raccourcis documentés (étape 9 : alias gardés ou retirés).

### Préréglages, précisés

Le préréglage `lightVat` du plan se dédouble, comme le code actuel (`Vat forHostCode:` n'a ni vue ni table de symboles) :

| Préréglage | memory | edge | names | turns | Construit sur |
|---|---|---|---|---|---|
| `host` | shared | direct | host | sync | le système (`Vat local`) |
| `module` | shared | direct | own | sync | table de symboles sans vat (étape 6) |
| `hostCode` | shared | eventual | host | strict | `Vat forHostCode:` (applications placées dans un vat) |
| `lightVat` | shared | eventual | own | strict | `Vat light:view:` |
| `vat` | separate | eventual | own | strict | `VmWorld` + `VatConnection` (`root`, `offer:`) |
| `container` | separate | copy | own | sync | `VmWorld` / `World` / `WorldSession` / `OutlineSandbox` |

Ce qui reste différent se demande au domaine plutôt qu'à sa classe : `aDomain supports: #suspend` (budget suspendable : VM séparée seulement), `#blocks` (un bloc ne passe qu'en mémoire partagée), `#exactMemory` (mémoire exacte d'une VM séparée, estimée pour un vat léger), `#seal`. Un réglage incohérent (`memory: #separate` avec `edge: #direct`) est refusé (`DomainError`, sous-classe de `VatError`).

### Protocole commun d'un domaine (étape 5)

`name`, `spec`, `state` (`#ready #running #suspended #done #dead`), `stopReason`, `stop` ; `root`, `offer:` ; `evaluate:` (texte), `run:` (bloc : mémoire partagée seulement) ; `link:`/`unlink:` (unités) ; `grant:`/`revoke:` (capacités) ; `edge` ; `report` (mémoire, instructions, travail du GC, processus, tours, messages en attente) ; limites sous un seul jeu de noms (`maxMemory:`, `maxGcInstructions:`, `maxInstructions:`, `maxMs:`, `maxProcesses:`, `maxPending:`, `maxOutput:`, `priority:`). Erreurs : `VatGone` et `WorldError` deviennent des sous-classes de `DomainError`.

### Règles

- **Aucun changement de la syntaxe ni du code produit** : les deux compilateurs ne bougent pas ; les déclarations passent par des descriptions (`Unit`, `DomainSpec`) et les commentaires `requires:` déjà en place.
- **Rien à l'exécution** : le lien choisit quelles Associations vont dans les littéraux (comme `ModuleLinker`) ; bancs inchangés à chaque étape.
- **Le système reste vert à chaque étape** : façades d'abord, suites existantes rejouées par préréglage (tests paramétrés `<data:>`).
- **Validation d'une étape** : tests touchés + une variante GC en local, suite entière une fois avant de pousser ; les variantes complètes dans la CI.

### Ordre révisé

Les composites sont terminés (PR #24) sans lieur commun : l'étape 3 se réduit à faire passer la vérification de `CompositeLayout` (fournit/requiert, conflits, tout ou rien) par le même vérificateur que `UnitLinker`, l'aplatissement restant le sien. Ordre : 1 (bord), 2 (unité et lieur), 2b (liaisons), 3 (composites, réduite), 4 (requis = capacités), 5 (domaine, qui unifie les vats), 6 (modules), 7 (persistance), 8 (outil unique), 9 (ménage).

Guide : ébauche de [`docs/domaines.md`](../domaines.md).

## Étape 1 : le bord unifié (faite le 2026-12-09)

- **`Edge`** (`89-vatmembrane.st`) : la membrane généralisée.
  - `Edge on:allowing:transitive:`, `Edge facet:allowing:` (non transitif), `check:` (bloc `[:sel :args | args]` qui vérifie ou corrige les arguments avant l'objet), `proxy`, `revoke`, `isTransitive`, `allowed`, `edgeKind` (`#wrapped`).
  - Non transitif : seuls les sélecteurs permis, vers l'objet seulement ; arguments et résultats passent tels quels, sauf l'objet lui-même rendu (le mandataire) ; une erreur de l'objet ressort en texte (`MembraneError`).
  - `Membrane` devient `Edge subclass: Membrane` (API inchangée) ; le mandataire reste `MembraneRef`.
- **Genre d'une référence.** `Edge kindOf: x` (`#direct`, `#wrapped`, `#eventual`) ne lui envoie que `class`, auquel les mandataires répondent eux-mêmes ; `MembraneRef`, `LightRef`, `FarRef` répondent à `edgeKind`.
- **Facette du bureau.** `DesktopFacet` devient un `Edge` non transitif sur un `DesktopService` (deux sélecteurs, `DesktopFacet selectors`) ; sa vérification des chaînes passe par `check:`. Le vat des extensions reçoit le mandataire (`facet proxy`), l'hôte garde la facette (`recent`, `revoke`).
  - **Changé dans `88-vatextensions`** : une facette révoquée lève `RevokedReference` (avant : `CapabilityError` propre à la facette) ; `Bureau desktop` depuis le vat est refusé par la facette (`not allowed: #desktop`) au lieu d'un `doesNotUnderstand:`.
- **Limite d'une facette** (montrée par le test) : un bloc passé à l'objet le reçoit tel quel ; c'est ce qui la distingue d'une membrane.
- **Tests.** `tests/stl/89-edge.st` : facette (passage tel quel, `self` rendu, bloc, `==`, table par identité, erreur en texte, sélecteur refusé, vérification des arguments, révocation), membrane par la même classe, genres des références de vats. Suite entière ; tests touchés sous `STL_COMPILER=smalltalk`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1`.

## Étape 2 : unité et lieur génériques (faite le 2026-12-09)

- **`Unit`** (`82-units.st`) : description `named:source:`, `items` (analyse sans exécution, `LinkError` pour un `Eval` ou une erreur de syntaxe), `classItems`, `extensionItems`, `provides`, `declaredRequires` (commentaire `"requires: …"`), `structuralRequires` (superclasses et classes étendues non définies), `requires`, `link` (dans l'hôte), `dryLink`.
  - `KernelUnit` en devient une sous-classe (son analyse accepte les `Eval` du noyau) ; `VatModule` aussi (sans rien de plus).
- **`UnitLinker`** : le lien de `ModuleLinker` sorti du vat, tel quel (à blanc dans des classes de brouillon, tout ou rien, rétablissement, rechargement depuis l'instance précédente avec changement de forme sur place et migration, méthodes périmées retirées). Ajouts :
  - **requis déclarés vérifiés d'abord** : tous les absents dans une seule `LinkError` (« missing requires: A B ») ;
  - **`dryRun`** : `#()` si le lien passerait, sinon les messages ;
  - **points d'accroche** (bindings, `outside:`, `isBound:`, `checkFree:`, `notePrivate:`, `noteBinding:class:`, `primCompile:in:`, `selectorFor:`, `ownsClass:`, `isSharedSelector:`, `compileInit:`, `outsideOf:`, `registerAdded`, `runInit:name:`, `publish`, `removeAdded`, `forgetAdded`, `newInstanceClasses:extensions:`) ; leur version par défaut est le lien canonique dans l'hôte.
  - Les deux services du lieur canonique (`Smalltalk`, `StructureMirror system`) ne sont nommés qu'en un endroit (`UnitLinker globals`, `mirror`) : le cliquet `#serviceMethods` de l'inventaire ne monte pas.
- **`UnitInstance`** : classes et extensions d'une unité liée, `reload:`, `removeExtensions`, **`unlink`** (extensions rétablies, classes canoniques retirées des globales ; leurs instances gardent leur classe).
- **`ModuleLinker`** devient `UnitLinker subclass:` qui ne redéfinit que les points d'accroche (table de symboles et vue du vat, classes privées, valeurs initiales dans un tour) ; `ModuleInstance` devient `UnitInstance subclass:` (`module` et `vat` = `unit` et `domain`). Rien ne change pour les vats : `88-vatmodule`, `88-vatreload`, `88-vatpublish`, `88-vatextensions` inchangés.
- **Tests.** `tests/stl/82-unit.st` : description, à blanc sans effet, requis manquants énumérés, erreur de syntaxe et `Eval` refusés, lien, double lien refusé, rechargement (variable ajoutée et instance migrée, méthode retirée, extension changée), rechargement qui échoue sans effet, retrait. Suite entière ; tests touchés sous `STL_COMPILER=smalltalk` et `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`.

## Étape 2b : liaisons (faite le 2026-12-09)

- **`Binding`** (`82-domainlocal.st`) : nom, mode (`#share #private #value #far #wrapped`), valeur ; `kind` rend le genre : une globale partagée selon `BindingInventory` (`#constant`, `#service`, `#state`), une case propre `#state`, un objet donné `#constant` s'il est immuable, `#service` sinon (il donne ce qu'il sait faire), une référence ou un bord `#service`.
- **`BindingTable`** : le manifeste d'un domaine, hors de tout vat.
  - Remplissage : `share:`, `define:`, `at:put:`, `far:as:`, **`wrap:as:allowing:`** et `wrap:as:allowing:transitive:` (mode nouveau : le mandataire d'un `Edge`, révocable par `revokeEdges`), `hide:`.
  - Lecture : `names`, `entries`, `modeOf:`, **`kindOf:`**, **`services`** (les noms qui donnent de l'autorité : ce qu'un code lié ici peut atteindre).
  - Lien une seule fois : `linkWith: [:binding | …]` (une Association par nom) ; `link` dans l'hôte (globale partagée absente : `LinkError`).
- **`VatView`** devient `BindingTable subclass:` : elle garde les sélecteurs importés, la frontière du vat (`bindingOf:for:`, vues emboîtées) et le mode `#module` ; ses erreurs restent des `VatError`. `#wrapped` passe la frontière comme une référence légère vers le mandataire.
- **Pas fait ici, et pourquoi.**
  - *Variables de classe d'une classe partagée, une case par domaine* : rendre chaque variable de classe propre à un domaine demande une indirection à l'exécution (le code de l'hôte est partagé), contraire à la règle « rien à l'exécution ». Le mécanisme reste celui du plan « explicite » : `DomainLocal`, `sharedVariables` déclarés, cliquet des variables non déclarées (`tests/sunit/inventory.st`).
  - *`Smalltalk` comme vue du domaine courant* : le code d'un vat ne nomme pas `Smalltalk` (absent de la vue standard) et l'hôte garde son comportement ; rien à changer tant qu'il n'y a pas de domaine `module` (étape 6).
- **Tests.** `tests/stl/82-bindings.st` : modes et genres, services, nom non symbole refusé, lien dans l'hôte (même Association pour une globale partagée, case propre, valeur, bord atténué), table figée, globale absente ; liaison `#wrapped` dans la vue d'un vat léger (sélecteur permis, refusé, révocation). Suite entière ; tests touchés sous `STL_COMPILER=smalltalk` et `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`.

## Étape 3 : composites et unités sur la même vérification (faite le 2026-12-09)

- **`Assembly`** (`82-units.st`) : la vérification de tout ce qui assemble des parties qui fournissent et requièrent, sans rien installer. `part:provides:requires:`, `resolve:to:` (choix pour un élément fourni par plusieurs), `ambient:` (requis satisfait hors de l'assemblage), `exports:` (exports donnés d'avance) ; `computeExports` (conflits), `checkRequires`, `computeOrder` (ordre des dépendances, cycle) ; `exports`, `problems`, `order`.
- **Composites.** `CompositeLayout` y passe pour ses exports (après exclusions et méthodes du composite ; alias et `hide:` restent les siens), ses requis (méthodes du composite et `Composite` comme `ambient:`) et son ordre d'initialisation. Messages identiques : les dix tests `83-composite*` passent sans changement. L'aplatissement et la portée de composant ne changent pas.
- **Unités.** `Unit assemble: units` (une classe définie par deux unités = conflit ; un requis fourni par une autre unité ou globale de l'hôte) et **`Unit linkAll: units`** : liées dans l'ordre des dépendances, quel que soit l'ordre donné, tout ou rien (celles déjà liées sont retirées à la première erreur).
- **Écart avec le plan.** Le plan prévoyait les étapes 3-5 des composites sur le lieur commun ; elles ont été faites dans la PR #24 avec leur propre montage. Ce qui est commun aux deux, la vérification fournit/requiert, est maintenant partagé ; le montage reste propre aux composites (classe aplatie, champs mis bout à bout), le lien propre aux unités.
- **Tests.** `tests/stl/82-assembly.st` : conflit, choix, requis manquant, ordre, cycle ; trois unités données dans le désordre et liées dans l'ordre, retirées ; conflit, requis absent, échec au milieu sans effet. Suite entière ; tests touchés sous `STL_COMPILER=smalltalk` et `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`.

## Étape 4 : les requis sont des capacités (faite le 2026-12-09)

- **Déclaration.** Une unité déclare les genres de primitives d'autorité que son code exerce par un commentaire `capabilities:` (comme `requires:`, par exemple `capabilities: system worlds`) : `Unit>>declaredCapabilities`. `requiredServices` (requis qui sont des services selon `BindingInventory serviceNames`) et `authority` (`{genres. services}`) disent ce qu'elle peut atteindre hors de ses objets.
- **Vérification au lien, avant tout le reste** (même l'analyse du texte, qui peut être refusée sans capacité ; vu sous `STL_COMPILER=smalltalk`) : genre inconnu → `LinkError` ; genres refusés → une seule `LinkError` qui les énumère (`capabilities not granted: compile globals system`).
  - Le lien canonique exerce lui-même `#compile` et `#globals` (`linkKinds`) : ils sont vérifiés avec les autres.
  - Dans l'hôte tout est accordé ; dans un processus d'un vat (code de l'hôte placé dans un vat), seulement sous un `grant:` qui le permet (`Capability isGranted:`, la question de la prim 348).
  - Module d'un vat léger : **aucun genre, jamais** (un `grant:` ne donne rien au code compilé pour un vat) ; la faute se voit au lien au lieu de la première primitive. Instancier depuis l'hôte n'exerce rien de plus (`linkKinds` vide).
- **Manifeste.** `UnitInstance grantedKinds` (les genres déclarés) et `capability` : une capacité atténuée à exactement ces genres, prise sur celle de l'hôte, à donner au code de confiance qui exécute l'unité hors de l'hôte (`cap grant: […]`) ; révoquée par `unlink`.
- **Pas fait ici.** Le retrait de `vat-deny`, `grant:` ambiant et de la liste scellée reste celui du plan « explicite » (étape 9, en partie) : le mécanisme d'exécution ne change pas, la vérification au lien s'y ajoute.
- **Inventaire.** Le lieur nomme `Capability` en un seul endroit (`UnitLinker capabilities`) : le cliquet `#serviceMethods` ne monte pas.
- **Tests.** `tests/stl/82-unitcaps.st` : déclaration, services, lien dans l'hôte et capacité atténuée puis révoquée, genre inconnu, code de l'hôte dans un vat sans `grant:` (refus énuméré) et sous `grant:` (lié), module d'un vat léger refusé. Suite entière ; tests touchés sous `STL_COMPILER=smalltalk` et `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`.

## Étape 5 : le domaine (faite le 2026-12-09)

Un seul concept au-dessus des vats et des conteneurs (`st/kernel/89-domain.st`), les classes d'en dessous inchangées.

- **`DomainSpec`** : préréglages `host`, `hostCode`, `lightVat`, `vat`, `container` (`DomainSpec presets`, table des réglages `memory edge names failure turns`) ; `module` refusé jusqu'à l'étape 6.
  - `at:put:` d'un réglage : refusé s'il devient incohérent (`memory #separate` avec un bord direct ou enveloppé, `#shared` avec la copie) ou si le préréglage ne sait pas le construire.
  - Limites sous un seul jeu de noms, chacune refusée là où elle n'a pas de sens : `maxMemory: maxGcInstructions: maxProcesses: maxPending: maxTurnBytes:` (mémoire partagée), `maxMs: maxOutput: maxResult: lispQuota: priority:` (VM enfant). `view:` (vat léger seulement), `options:` (VM enfant seulement).
- **`Domain`** : `spawn:` (construit `Vat forHostCode:`, `Vat light:view:` ou `VmWorld spawn:`), `host`, `current`.
  - Protocole commun : `evaluate:` (toujours une promesse ; conteneur : valeur copiée, déjà résolue), `run:` (bloc : mémoire partagée seulement), `root`, `offer:`, `link:` (hôte : `Unit link` ; vat léger : `instantiate:` ; VM enfant : texte chargé), `state` (`#ready #running #suspended #done #dead`, normalisé depuis les deux mondes), `isDead`, `stopReason`, `stop`, `priority`, `report`.
  - **`supports:`** dit ce qui n'existe que d'un côté : `#blocks` (mémoire partagée), `#suspend #seal #exactMemory #priority` (VM enfant), `#evaluate` (pas pour le code de l'hôte ni l'hôte), `#offer` (vat dans une VM enfant), `#symbols` (vat léger), `#stop` (pas l'hôte). Un appel non pris en charge lève `DomainError` au lieu d'une erreur propre à chaque classe.
- **Erreurs.** `DomainError` (`82-domainlocal.st`) ; `VatError`, `VatGone` et `WorldError` en deviennent des sous-classes (un gestionnaire d'`Error` les attrape toujours).
- **Applications.** `Application class>>placement:` accepte le préréglage (`#hostCode` = `#vat`) ou un `DomainSpec` de ces deux préréglages ; `domainPreset` rend `#host` ou `#hostCode`.
- **Pas fait ici.** Une application placée dans une VM enfant (préréglage `vat` pour `placement:`, plan des applications en vats, en pause) ; les façades `World`, `WorldSession`, `OutlineSandbox` restent sur `VmWorld` (leur API est la leur, elles pourront passer par `Domain` sans changer).
- **Tests.** `tests/stl/89-domain.st` : préréglages, réglages et limites refusés, le même protocole sur les quatre préréglages créables (évaluation, bloc, rapport, arrêt), vat arrêté (`VatGone`), hôte et domaine courant (dans un vat léger), unités liées dans un vat léger et dans un conteneur, placement des applications, hiérarchie des erreurs. Suite entière ; sous `STL_COMPILER=smalltalk`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1`.

## Étape 6 : les modules (faite le 2026-12-09)

Le préréglage `module` : des unités liées **dans l'hôte**, chacune avec sa table de symboles (`VatSymbols`, la même que celle des vats légers), sans vat ni tours.

- **`ModuleUnitLinker`** (`89-domain.st`) est une sous-classe de `UnitLinker` qui ne redéfinit que des points d'accroche : `bindings` (les requis déclarés, liés aux Associations de l'hôte), `checkFree:`, `primCompile:in:` et `compileInit:` (vue et table du module), `selectorFor:`, `registerAdded` (exports), `removeAdded`, `install:in:label:` (règle des extensions). Pas de nouvelle primitive : la compilation avec vue et table existait pour les vats légers.
- **Déclarations du texte** :
  - `requires:` est obligatoire : la vue du module est exactement ses requis.
  - `private:` donne les classes (pas de globale) et les sélecteurs (symboles de la table du module) privés.
  - `overrides:` déclare les extensions qui remplacent une méthode.
- **Table du module.** Elle importe exactement les sélecteurs du texte : définis, envoyés, symboles littéraux (`StParser` sur chaque méthode), plus `VatView baseSelectors`, pour les sélecteurs que le générateur compile en ligne. Les privés n'en font pas partie. Deux modules ont donc chacun leur `secret` et leur classe `Helper`, sans conflit. L'hôte ne peut pas envoyer un sélecteur privé (`doesNotUnderstand:`).
- **Extensions.**
  - Une extension sous un sélecteur global qui remplacerait une méthode existante est refusée au lien (`replaces an existing method (declare it in overrides:)`). Avec `overrides:`, elle est acceptée, et `unlink` rétablit la méthode d'avant.
  - Une extension sous un sélecteur privé n'est visible que du module.
- **Globale nil.** Une globale encore nil est libre pour un export, et l'export lui donne sa valeur. C'est le cas d'un nom écrit d'avance par du code de l'hôte, comme un do-it qui nomme la classe avant le lien. Le lien canonique (`UnitLinker`) garde son refus.
- **Domaine.**
  - `Domain spawn: DomainSpec module` ne construit rien en dessous.
  - `link:` rend l'`UnitInstance` et la garde : `units`, `report` (`#units`).
  - `stop` retire les unités, la dernière liée d'abord : exports retirés, extensions rétablies. `state` passe à `#dead`.
  - `supports:` : `#symbols #blocks #stop #unlink`, pas `#evaluate`.
  - `UnitInstance` gagne `moduleSymbols` et `symbolFor:`.
- **Inventaire.** `Compiler` est nommé par `UnitLinker compiler` (le cliquet `#serviceMethods` ne monte pas ; `ModuleLinker` y passe aussi).
- **Pas fait.**
  - Le rechargement d'un module (`reload:` reprend le lieur canonique) : retirer puis relier pour l'instant.
  - Les symboles privés qualifiés dans les formats persistants : c'est l'étape 7.
  - Les outils (homonymes dans le Browser, senders/implementors) : c'est l'étape 8.
- **Tests.** `tests/stl/89-module.st` :
  - exports et privés, et deux modules aux mêmes noms privés ;
  - extensions refusées, déclarées puis rétablies, et privées ;
  - requis absents, non déclarés, hors de la vue ;
  - nom déjà pris, rapport et arrêt.

  `89-domain` reblessé (préréglage `module`). Suite entière ; tests touchés sous `STL_COMPILER=smalltalk`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1`.

## Étape 7 : persistance des noms (faite le 2026-12-09)

- **Ce qui manquait.** Une classe privée d'un module (étape 6) n'est pas une globale. La base objet l'écrivait par son nom nu : relue, elle devenait inconnue, ou pire, la globale homonyme. Un sélecteur privé, écrit par son texte, revenait comme le symbole global du même texte, sans erreur.
- **`ClassRegistry`** (`82-units.st`) connaît les modules liés.
  - `registerModule:` et `unregisterModule:` (appelés par `Domain link:`/`stop`), `modules`, `moduleNamed:`, `moduleOf:`, `moduleOfSymbol:`.
  - La liste est par domaine : une propriété du vat courant (`#linkedModules`). Pas de variable de classe : les cliquets `#writtenClassVariables` et `#stateClassVariables` sont à leur plafond.
  - `persistentNameOf: aClass` : le nom canonique si la classe est la globale de son nom, `unité::Classe` si elle est privée à un module lié, sinon son nom comme avant (formats existants inchangés).
  - `classNamed:` lit aussi `unité::Classe` pour un module lié.
  - Deux modules liés ne portent pas le même nom d'unité (`DomainError`).
- **Base objet** (`89-db.st`).
  - `Behavior>>dbClassName` (= `persistentNameOf:`) remplace `name` partout où une classe s'écrit ou se compare : valeurs classe et métaclasse, `DbClassInfo` (création, `matches:`, `bindTo:`).
  - `Symbol>>dbPutOn:` refuse un sélecteur privé d'un module (`DbError … is a private selector of module …`).
  - Un symbole privé d'un vat léger s'écrit par son texte, comme avant.
- **Primitive du codec** (`47-dbcodec.lisp`).
  - `db-plain-value?` laisse au code Smalltalk (`dbPutOn:`) un symbole qui n'est pas global et une classe qui n'est pas la globale de son nom.
  - Mêmes octets qu'avant pour tout le reste, et pour ces deux cas quand ils ne viennent pas d'un module (fuzz `dbcodec` vert).
  - Le coût est une recherche dans la table des symboles par symbole écrit : pas d'écart aux bancs (seul `gcpause` dépasse, comme sur master).
- **Pas fait.**
  - Wire et le registre de données : un symbole privé y passe encore par son texte. La primitive `wireEncode` écrit les symboles et les sélecteurs de chaque envoi CapTP ; un test de globalité y coûterait sur le chemin chaud. À reprendre si des modules envoient leurs sélecteurs privés à un autre conteneur.
  - Changesets, cache compilé, image.
  - Hash des classes pour les classes de module.
- **Tests.** `tests/stl/89-modulepersist.st` :
  - noms persistants, dont deux modules aux mêmes noms privés ;
  - `classNamed:` qualifié, nom d'unité en double ;
  - instances et classes écrites puis relues, sélecteur privé refusé ;
  - module retiré : `DbUnknown`, et une valeur classe qui rend la racine illisible, comme pour une classe retirée.

  Suite entière, fuzz court, `lint`, bancs ; tests touchés et `66-db*` sous `STL_COMPILER=smalltalk`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1`.

## Étape 8 : l'outil Domaines (faite le 2026-12-09, en partie)

- **Découverte.**
  - `Domain class>>all` : l'hôte, les domaines des modules liés (`ClassRegistry modules`, par leur `UnitInstance domain`), les vats légers vivants, les VM enfants vivantes. Le parcours se fait d'après le tas, comme `VatTool lightVats`.
  - `Domain class>>on:` donne le domaine d'un vat ou d'une VM qui existe déjà. Préréglage : `hostCode` ou `lightVat` selon la table du vat ; `vat` si la VM a un lien CapTP, sinon `container`.
  - `target`, `=`, `hash` : deux domaines sur le même vat ou la même VM sont égaux.
  - `limits` : les limites en vigueur lues sur le vat (mémoire partagée), sinon celles du réglage.
- **Application « Domaines »** (`99-domaintool.st`, `DomainTool`, catégorie Conteneurs).
  - Liste : préréglage, nom, état. Description : réglages, limites, état et raison d'arrêt, `supports:`, rapport, unités avec leurs noms persistants (`unité::Classe` pour les privées), modules d'un vat léger.
  - Évaluation dans le domaine choisi (Entrée, par un `ToolJob`), refusée avec un message s'il n'évalue pas de texte.
  - `d` arrête le domaine (refusé pour l'hôte), `o` ouvre l'outil de sa sorte (`VatTool`, `WorldTool`, `Browser`), `i` l'inspecte, `g` relit.
  - Les outils propres restent : `WorldTool` (sessions, fichiers, Browser sur un monde), `VatTool` (vue, modules, processus), `VatProcessTool`. L'outil unique en est l'entrée commune ; il ne les remplace pas.
- **Inventaire.** `on:` teste `isKindOf: Vat` plutôt que de nommer `VmWorld` (un service) : le cliquet `#serviceMethods` ne monte pas.
- **Pas fait** (laissé pour plus tard, hors du cœur du plan) :
  - Browser : provenance d'une méthode (unité, module) et homonymes.
  - Inspecteur : bord d'une référence.
  - Types : un export ou une facette vus comme un protocole structurel.
- **Tests.**
  - `tests/stl/99-domaintool.st` : découverte, égalité, préréglage déduit ; puis dans l'application les libellés, la description d'un module et d'un vat léger (limites lues sur le vat), l'évaluation, les refus (module sans évaluation, hôte sans arrêt), l'outil propre et la liste relue après les arrêts.
  - Listes d'applications reblessées (`69-tools`, `93-menubar`, `99-appvat-probe` : `Domain all` parcourt le tas, refusé dans un vat).
  - `tests/tui.rs` : une ligne de plus dans l'outil d'isolation.
  - Suite entière, `tui`, `shell` ; tests touchés sous `STL_COMPILER=smalltalk`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1`.

## Étape 9 : ménage et bilan (faite le 2026-12-09)

- **Vocabulaire.** Les guides renvoient à `docs/domaines.md` :
  - `docs/vats.md` : vats, conteneurs et modules sont des domaines, membrane et facette des bords ;
  - `docs/composites.md` : `Assembly`, la vérification commune avec les unités ;
  - `docs/applications.md` : le placement est un préréglage, `#hostCode` et un `DomainSpec` sont acceptés.
- **`AGENTS.md`.** La ligne du tableau désigne les fichiers du plan terminé. Une règle regroupe ce qu'il faut savoir :
  - une sorte nouvelle est un préréglage ;
  - `supports:` dit ce qui n'existe que d'un côté ;
  - déclarations d'une unité : `requires:`, `capabilities:`, `private:`, `overrides:` ;
  - le lieur nomme chaque service en un seul endroit ;
  - noms persistants des modules.
- **Alias gardés.** `Membrane` (sous-classe d'`Edge`) et `DesktopFacet` (une facette), ainsi que `VatModule`, `ModuleLinker`, `ModuleInstance` et `KernelUnit` (sous-classes d'`Unit`, d'`UnitLinker`, d'`UnitInstance`). Les constructeurs d'avant (`Vat light:view:`, `Vat forHostCode:`, `VmWorld spawn:`) restent des raccourcis des préréglages. Rien n'est retiré : le code et les tests existants n'ont pas changé d'API.
- **Mesures.**
  - Bancs (`./bench/check.sh`) : tous sous le seuil sauf `gcpause` (+3 %), qui dépasse déjà sur master (+7,5 % mesuré au début du plan).
  - Plus forts écarts ailleurs : `composite` +1,8 %, `ocollection` +1,7 %, `compile` +1,6 %, `dbcodec` +1,6 % (le test de globalité des symboles de l'encodeur, étape 7).
  - Mémoire Lisp : `tests/sunit/lispmemory.st` vert, dans la suite entière.
- **Bilan du plan.** Quatre notions au lieu d'une classe par cas :
  - **unité** : `Unit`, `UnitLinker`, `Assembly`. Requis vérifiés et énumérés, capacités au lien, tout ou rien, plusieurs unités dans l'ordre de leurs dépendances. Les composites y passent pour leur vérification.
  - **domaine** : `Domain`, `DomainSpec`, avec six préréglages sur les classes d'avant. Un protocole commun et `supports:`. Le préréglage `module` donne des modules dans l'hôte avec leur table de symboles, et leurs noms persistants.
  - **bord** : `Edge`, membrane transitive, facette non transitive.
  - **liaison** : `Binding`, `BindingTable` (`VatView` en est une).
  - L'outil Domaines en est l'entrée commune.
- **Restes, notés à chaque étape :**
  - rechargement d'un module dans l'hôte ;
  - symboles privés sur Wire et dans le registre de données ;
  - changesets, cache compilé et image pour les classes de module ;
  - hash des classes de module ;
  - Browser (provenance, homonymes), inspecteur (bords), types (protocoles des exports) ;
  - retrait de `vat-deny` et du `grant:` ambiant (plan « explicite »).


## Suite : les restes (branche `domaines-suite`, 2026-12-09)

Les restes du bilan, un commit par étape : rechargement d'un module, symboles privés sur Wire et dans le registre, changesets, image et hash des classes de module, outils.

### Suite 1 : rechargement d'un module dans l'hôte

- **Ce qui a été fait.** `Domain>>reload: aUnit` retrouve dans le domaine l'unité du même nom et la relie depuis son instance. Pour une instance de module, `UnitInstance>>reload:` passe par son domaine (`reloadInstance:with:`). `supports: #reload` est vrai pour `host`, `module` et `lightVat`.
- **Comment.** `ModuleUnitLinker` part de l'instance d'avant, avec le mécanisme de rechargement du lieur générique : lien à blanc, formes changées sur place, instances migrées, méthodes retirées, extensions rendues. Trois points propres aux modules :
  - les classes déjà liées restent dans la vue du module (les privées ne sont pas des globales) ;
  - la table de symboles est refaite d'après le nouveau texte, et l'instance la reprend (`finish`). Une table ne peut pas importer après coup sans primitive nouvelle : un sélecteur privé change donc d'objet, ce qui est sans effet puisque tout le code du module est recompilé ;
  - le refus d'une extension sans `overrides:` se vérifie aussi à blanc. Avant, il n'arrivait qu'au lien réel, après le changement des formes : un refus laissait des instances amputées (trap 3 dans le test). Une extension que le module avait déjà se remplace sans déclaration.
- **Refus.** Un autre nom d'unité ; une classe qui passe d'exportée à privée ou l'inverse (retirer puis lier) ; un domaine arrêté ; le préréglage `host` renvoie à `inst reload:`.
- **Tests.** `tests/stl/89-modulereload.st` : instance et classes gardées, migration d'une instance (champ ajouté), méthode ajoutée puis retirée, classe nouvelle exportée, extension remplacée, retour à la première version par l'instance, refus sans changement, arrêt. Aussi sous `STL_COMPILER=smalltalk`, `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, `ST_JIT_THRESHOLD=1` ; `89-module`, `89-modulepersist`, `82-unit`, `88-vatreload`, `kernelunits`.

### Suite 2 : noms privés sur Wire et dans le registre de données

- **Ce qui a été fait.**
  - Wire refuse un sélecteur privé d'un module lié (`WireError`). Relu de l'autre côté, il deviendrait le symbole global du même texte, comme dans la base objet (étape 7).
  - La primitive d'encodage (`vmw-wire!`) n'écrit plus que les symboles globaux (`global-symbol?`) et laisse les autres au code Smalltalk (`Wire class>>checkSymbol:`). Pour un symbole global, les octets sont les mêmes ; un symbole privé d'un vat s'écrit comme avant, par le repli.
  - Registre de données :
    - le type `symbol` refuse un sélecteur privé (`DataError`) ;
    - une classe s'enregistre et s'écrit sous son nom persistant (`DataClassEntry key` : canonique, ou `unité::Classe` pour une classe privée d'un module), ce nom servant aussi au nom de la forme et aux signatures `object(…)` ;
    - `entryFor:` cherche par le nom (cas courant, même coût), puis par le nom persistant. Une classe privée et une homonyme exportée ont chacune leur entrée ;
    - les objets copiés entre vats (`#g`) portent le même nom.
- **Noyau réduit.** `82-datareg.st` fait partie du noyau des bacs à sable, sans `82-units.st` : il passe par `Behavior>>persistentName` et `Symbol>>privateModule` (définis dans `82-units.st`) seulement si on y répond. La base objet utilise aussi `privateModule`.
- **Coût.** La primitive teste la globalité de chaque symbole écrit : encoder 40 000 sélecteurs globaux passe de 24,3 à 34,7 millions d'instructions (≈ 260 par symbole, petit devant un envoi CapTP). `global-symbol?` ne fait plus qu'une recherche dans la table (`hash-get` rend 0 pour une clé absente), ce qui sert aussi au codec de la base objet. Commité avec l'étape suivante.
- **Limite.** Le refus ne vaut que tant que le module est lié. Après son retrait, le symbole n'est plus connu comme privé et s'écrit par son texte.
- **Tests.** `tests/stl/89-modulewire.st` : Wire (primitive et code Smalltalk, valeur imbriquée), registre (privée et homonyme exportée, décodage refusé de l'une pour l'autre, signature, empreintes différentes, `unregister:`), type `symbol`. Aussi sous les trois variantes ; `60-datareg*`, `81-wire*`, `89-vatlink`, `89-modulepersist`, les bacs à sable (`54`, `57`, `58`), `inventory`, `kernelunits`, fuzz court.

### Suite 3 : journaux, empreintes, cache et image des classes de module

- **Compiler dans une classe d'un module.** Avant, `compile:` (Browser) dans une classe privée la compilait comme une classe de l'hôte : les noms privés devenaient des globales inconnues. Compiler dans la vue et la table du module ne suffit pas : la table n'importe que les sélecteurs du texte au lien, et ne peut pas en importer d'autres sans primitive nouvelle. Un sélecteur nouveau (`go`) deviendrait donc privé, et l'hôte ne le trouverait plus.
  - Choix : un module est son texte. `Behavior>>primCompile:` d'une classe d'un module lié (`Behavior>>linkedModule`) ajoute la méthode au texte, comme extension de sa propre classe, et recharge le module (`UnitInstance>>primCompile:in:`). Les règles sont celles du lien : vue, global par défaut, privé déclaré, refus d'un nom hors de la vue (`CompileError … is not in the view`).
  - `compile:` ne vérifie pas les noms inconnus d'une classe de module (sa vue décide), et calcule le module une seule fois (`primCompile:module:`).
- **Journal des changements.**
  - Les classes s'y nomment par `changeLogName` (nom persistant, `unité::Classe`). `Changes liveBehavior:` résout par `ClassRegistry classNamed:`, et le journal des modifications (`CodeChanges`) note le nom persistant.
  - `Domain link:` et `reload:` d'un module notent `Changes linkModule:named:domain:`, avec le texte entier : au rejeu, le module déjà lié est rechargé, sinon il est lié dans le domaine module de ce nom (créé au besoin). L'arrêt note `Changes unlinkModules:`. Une méthode d'une classe de module n'est pas notée à part : le rechargement la porte.
  - `ChangeList fromCommands:` relit les deux commandes (changements `#module`) et les applique. Les modules ne se rejouent que dans le système vivant, pas dans un modèle.
  - `ChangeLog logMethod:` regarde d'abord si le journal est actif. Avant, il construisait toute la commande puis l'abandonnait dans `append:` : le banc `compile` passe de 1 919 644 à 1 308 075 instructions par unité (−32 %). La référence n'est pas mise à jour : `bench/check.sh` ne signale que les hausses.
- **Empreintes.** `ClassShape` et `ClassCode` hachent le nom persistant (`ClassShape hashNameOf:`, métaclasses comprises ; le noyau réduit garde le nom). Une classe privée n'a pas l'empreinte de son homonyme exportée ; les autres classes gardent leurs empreintes.
- **Coût.** `ClassRegistry persistentNameOf:` regarde d'abord les modules liés : sans module, il ne cherche plus dans les globales. Pendant le chargement du noyau, avant `88-vat.st`, il n'y a aucun module (`ClassRegistry modules`).
- **`tests/stl/15-gcpauses.st` rendu indépendant de la taille du noyau.** Avec ce code en plus, le scénario `big` mesurait une pause de 106 M d'instructions (plafond : 3 M). Ce n'est pas une fuite : `measure:` finissait le cycle en cours (`finishGcCycle`), qui pouvait avoir commencé avant que `mutate` lâche ses 40 000 tableaux. Leurs déchets passaient donc dans `big`, qui faisait grandir le tas jusqu'à son maximum utile, puis finissait le cycle d'un bloc (le comportement prévu au maximum). Chaque scénario part maintenant d'un tas collecté (`Smalltalk gcAtOnce` avant la remise à zéro des pauses) : `big` revient à 1,4 M, `mutate` reste à 45 M, comme sur master, sous toutes les variantes.
- **Cache compilé et image : sans objet.** Le lien d'une unité ne passe pas par `StLoader` (donc pas par `StCache`), et l'image est prise juste après le noyau, avant tout module. Un module d'une session revient par le journal.
- **Tests.** `tests/stl/89-modulechanges.st` :
  - compilation dans une classe privée et dans une exportée, sélecteur nouveau global, nom hors de la vue refusé, retrait ;
  - empreintes ;
  - texte du journal, puis rejeu (`loadSource:` et `ChangeList`) après l'arrêt, et classe inconnue une fois le module retiré.

  Aussi sous les trois variantes. Suite entière ; `81-fileout`, `82-classhash*`, `89-classhistory*`, `94-*`, `97-deploy`, `98-deploy-ui`, `41-stcache`, `inventory`, `kernelunits`.

### Suite 4 : outils (Browser, inspecteur, types)

- **Browser.**
  - `LiveEnvironment classes` et `uncategorizedClasses` comptent les classes privées des modules liés (`ClassRegistry privateModuleClasses`). `classNamed:` et `classify:under:` résolvent par `ClassRegistry classNamed:`.
  - `LiveClassMirror name` rend le nom persistant (`changeLogName`) : une classe privée s'affiche `unité::Classe`, à côté de son homonyme.
  - Les catégories se rangent sous ce nom (`Behavior>>categoryClassName`) : une classe privée n'a pas la catégorie de son homonyme. Pour cela, `Behavior>>persistentName` est défini dans `82-categories.st`, car les catégories servent pendant le chargement du noyau, avant `ClassRegistry` (qui ne rend alors que le nom).
  - Provenance d'une méthode (`moduleProvenanceOf:`, après celle des composites dans `withProvenance:of:`) :
    - `module m` pour une classe du module ;
    - `module m (extension)` ou `(remplace)` pour une extension ;
    - `privé de m` pour un sélecteur privé, qui a le même texte qu'un sélecteur global (homonymes dans la liste).
- **Inspecteur.** Une ligne « bord » pour une référence qui n'est pas directe : `Edge describe:` donne le genre, membrane ou facette, les sélecteurs permis et la révocation, sans rien envoyer à la référence que `class` et les messages propres du mandataire.
- **Types.**
  - `TyProtocol selectors:of:` donne le protocole d'un ensemble de sélecteurs, avec les signatures déclarées ou inférées de la classe dans le système vivant, et `any` sinon. Une classe qui n'est pas la globale de son nom n'est pas cherchée par ce nom (son homonyme aurait d'autres signatures).
  - `Edge>>protocol` : ce qu'un bord laisse passer (nil : tout).
  - `UnitInstance>>protocolOf:` : le protocole public d'une classe d'un module, sans ses sélecteurs privés ; `exports` donne les classes exportées.
  - Un objet se vérifie contre ce protocole par `isAssignable:to:`.
- **Effets de seuil.** `tests/stl/81-lowspacerunaway.st` remplissait le tas jusqu'à 90 % par blocs de 400 Ko, avec une base en pourcentage entier arrondie vers le bas. Avec le noyau un peu plus gros, il restait juste sous le seuil du niveau 2. L'arrondi se fait maintenant au bloc supérieur (0,6 % du tas, loin de la réserve vers 94 %).
- **Mesures.** Bancs : seul `gcpause` dépasse (+3,09 %), comme sur master. `compile` −31 % (étape 3) et `stcompile` −7 % ; la référence n'est pas mise à jour.
- **Tests.** `tests/stl/99-moduletools.st` : classes du Browser et homonymes, catégories, provenance (classe privée, exportée, extension, remplacement, sélecteur privé), exports, lignes « bord » de l'inspecteur (facette, révoquée, membrane, promesse, valeur directe), protocoles d'une facette, d'une membrane sans restriction et des classes de deux modules, vérification de types, retrait. `89-vattools` réenregistré (ligne « bord »).

  Suite entière, `tui` (66), `shell` (49), variantes sur les tests touchés ; `15-gcpauses` et `81-lowspacerunaway` sous les cinq variantes.

### Bilan de la suite

Les restes du plan sont faits, sauf le retrait de `vat-deny` et du `grant:` ambiant, qui relève du plan « explicite ». Restent aussi deux limites :
- un module retiré n'a plus de noms privés à défendre : ses symboles s'écrivent alors par leur texte ;
- un module qu'on modifie par le Browser grandit d'une extension par méthode compilée, puisque son texte est l'autorité.
