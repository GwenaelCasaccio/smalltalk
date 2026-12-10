# Domaines, unités et bords

> Ébauche (plan des domaines, étape 0). Chaque section dit ce qui marche déjà et ce qui vient à
> quelle étape ; le plan et son avancement sont dans [journal/domaines.md](journal/domaines.md).

Le système a plusieurs façons d'isoler du code : vats légers, vats pour du code de l'hôte, VM
enfants (conteneurs), membranes, facettes, modules, composites. Elles se ramènent à quatre notions :

- une **unité** est ce qu'on assemble : elle dit ce qu'elle fournit et ce qu'elle requiert ;
- un **domaine** est l'endroit où vivent des objets : ses réglages disent s'il partage le tas,
  comment ses références sortent, quels noms il voit, quelle autorité il a ;
- un **bord** est la règle qu'une référence subit en sortant d'un domaine ou d'un objet ;
- une **liaison** est ce qu'un nom désigne dans un domaine.

L'idée qui les relie : **tout ce qu'une unité peut atteindre lui vient de ses requis, et c'est le
domaine où on la lie qui les satisfait.**

## Domaines

Un domaine se décrit par des réglages :

| Réglage | Valeurs | Ce que ça change |
|---|---|---|
| `memory` | `#shared` / `#separate` | même tas (envoi sans copie, panne commune) ou VM enfant (copie, panne isolée) |
| `edge` | `#direct` / `#wrapped` / `#eventual` / `#copy` | référence directe, enveloppée (révocable), lointaine (promesses), ou copie |
| `names` | `#host` / `#own` | symboles et globales de l'hôte, ou table propre |
| `authority` | capacités | rien par défaut hors de l'hôte |
| `failure` | `#shared` / `#isolated` | quotas, budgets, arrêt séparé |
| `turns` | `#sync` / `#strict` | E strict : `wait` interdit pendant un tour |
| `priority` | 1-9 | part du processeur (VM enfants) |

Et des préréglages, qui sont les façons de faire d'aujourd'hui :

| Préréglage | Aujourd'hui | memory | edge | names |
|---|---|---|---|---|
| `host` | le système (`Vat local`) | shared | direct | host |
| `module` | `ModuleUnitLinker` (unités dans l'hôte, table de symboles) | shared | direct | own |
| `hostCode` | `Vat forHostCode:` | shared | eventual | host |
| `lightVat` | `Vat light:view:` | shared | eventual | own |
| `vat` | `VmWorld` + `root` / `offer:` | separate | eventual | own |
| `container` | `VmWorld`, `World`, `WorldSession`, `OutlineSandbox` | separate | copy | own |

**Ce qui ne s'unifie pas** : un tas partagé ou séparé n'a ni le même coût ni la même sûreté. Un
domaine répond à `supports:` pour ce qui n'existe que d'un côté (`#suspend`, `#blocks`,
`#exactMemory`, `#seal`).

```smalltalk
d := Domain spawn: (DomainSpec lightVat name: 'calc'; maxMemory: 1000000; yourself).
(d evaluate: '3 + 4') wait.        "une promesse, quel que soit le préréglage"
d run: [ … ].                      "un bloc de l'appelant : mémoire partagée seulement"
d link: aUnit.                     "module du vat, lien dans l'hôte, ou texte chargé dans la VM enfant"
d state.  d stopReason.  d report.  d stop.
d supports: #blocks.               "#blocks #suspend #seal #exactMemory #priority #evaluate #offer #symbols #stop #reload"
Domain host.  Domain current.
```

Les limites ont un seul jeu de noms (`maxMemory:`, `maxGcInstructions:`, `maxProcesses:`,
`maxPending:`, `maxTurnBytes:` en mémoire partagée ; `maxMs:`, `maxOutput:`, `maxResult:`,
`lispQuota:`, `priority:` dans une VM enfant) ; une limite ou un réglage qui n'a pas de sens pour le
préréglage est refusé (`DomainError`, dont `VatError`, `VatGone` et `WorldError` sont des
sous-classes). Une application se place par préréglage : `MyApp placement: #hostCode`.

L'état par domaine reste `DomainLocal` (une case pour l'hôte et pour chaque vat léger).

`Domain all` rend tous les domaines vivants : l'hôte, les modules liés, les vats légers, les VM
enfants. `Domain on: aVatOrWorld` donne le domaine d'un vat ou d'une VM qui existe déjà. Deux
domaines sur le même vat sont égaux. L'application **Domaines** (lanceur, catégorie Conteneurs) les
liste par préréglage, avec leur état, leurs réglages, leurs limites, leur rapport et ce qu'ils savent
faire. Elle évalue du texte dans le domaine choisi (Entrée), l'arrête (`d`), et ouvre l'outil propre à
sa sorte (`o` : Vats légers, Conteneurs, Navigateur).

## Unités

Une unité déclare ce qu'elle fournit et ce qu'elle requiert. On l'instancie par un **lien** : les
requis sont résolus dans le domaine, les conflits détectés, tout est lié ou rien (`LinkError`).
Remplacer une unité, c'est refaire le lien depuis l'instance précédente et migrer les instances.

*Déjà là* : chaque fichier du noyau déclare ses noms libres (`"requires: …"`, `KernelUnit`) ; les
modules d'un vat (`VatModule`, `ModuleLinker`) se lient tout ou rien et se rechargent.
Le lien se fait aussi sans vat, dans l'hôte :

```smalltalk
u := Unit named: 'geo' source: 'Object subclass: Pt [ … ]  Integer extend [ … ]
"requires: Object Integer"'.
u provides.  u requires.         "ce qu'elle définit ; requis déclarés, sinon superclasses et classes étendues"
u dryLink.                       "#() si le lien passerait, sinon les problèmes ; rien n'est lié"
inst := u link.                  "UnitInstance ; LinkError énumère tous les requis absents"
inst reload: u2.                 "même identité des classes, instances migrées, méthodes retirées"
inst unlink.                     "extensions rétablies, classes retirées des globales"
```

Un module de vat (`VatModule`, `aVat instantiate:`) est une unité liée par `ModuleLinker`, la
même mécanique avec la table de symboles et la vue du vat.

### Modules dans l'hôte

Le préréglage `module` lie des unités dans l'hôte, chacune avec sa table de symboles, sans vat :

```smalltalk
d := Domain spawn: (DomainSpec module name: 'net'; yourself).
inst := d link: (Unit named: 'net' source: '…').
d reload: (Unit named: 'net' source: '…').   "nouvelle version (inst reload: … aussi)"
d stop.                            "unités retirées, la dernière liée d'abord"
```

Recharger un module garde l'instance et ses classes (exportées et privées) : les formes changent
sur place et les instances sont migrées, les méthodes et les extensions retirées du texte
disparaissent, une classe nouvelle est exportée ou privée selon `private:`. La table de symboles
est refaite : un sélecteur privé est un autre objet qu'avant (un processus qui tourne encore dans
l'ancien code ne le trouve plus). Tout est compilé à blanc avant de changer une forme : un refus
laisse le module tel qu'il était. Refusés : un autre nom d'unité, une classe qui passe d'exportée à
privée ou l'inverse (retirer le module puis le lier), une extension qui remplace une méthode qui
n'était pas déjà au module, sans `overrides:`.

Dans le texte de l'unité, trois commentaires :

- `requires:` (obligatoire) : les noms de l'hôte que le module voit, et seulement eux ;
- `private:` : classes et sélecteurs propres au module. Une classe privée n'est pas une globale.
  Un sélecteur privé est un symbole de la table du module : l'hôte ne peut ni l'envoyer ni le
  définir par mégarde, et deux modules ont chacun le leur ;
- `overrides:` : les sélecteurs d'extensions qui remplacent volontairement une méthode existante.
  Sans cette déclaration, le lien est refusé.

Les autres classes sont exportées (globales de l'hôte ; une globale encore nil, nommée d'avance par
du code de l'hôte, prend leur valeur). `inst symbolFor: 'sel'` donne le symbole d'un sélecteur pour
le module. C'est de l'encapsulation, pas une frontière de sûreté : le code du module tourne dans
l'hôte avec l'autorité de l'hôte, et `asSymbol` reste global.

Persistance : une classe privée d'un module s'écrit `unité::Classe` dans la base objet
(`ClassRegistry persistentNameOf:`) et se relit tant que le module est lié (ensuite :
`DbUnknown`, comme une classe retirée) ; deux modules aux mêmes noms privés restent distincts. Un
sélecteur privé n'a pas de nom hors du module : la base objet le refuse (`DbError`). Deux modules
liés ne portent pas le même nom d'unité.

Une méthode compilée plus tard dans une classe d'un module (Browser, `compile:`) est ajoutée à son
texte (une extension de sa propre classe) et le module est rechargé : un module est son texte, et
la méthode suit les mêmes règles qu'au lien (sa vue, global par défaut, privé déclaré).

Journal des changements (`ChangeLog`) : les liens et rechargements de modules y sont notés avec
leur texte (`Changes linkModule:named:domain:`), l'arrêt d'un domaine module aussi
(`Changes unlinkModules:`) ; une classe privée y est nommée `unité::Classe`. Le journal rejoue
donc les modules dans l'ordre, et `ChangeList fromCommands:` les relit (changements `#module`).
Les empreintes des classes (`ClassShape`, `ClassCode`) hachent le nom persistant : une classe
privée et son homonyme exportée n'ont pas la même. Le cache compilé (`StCache`) et l'image ne
sont pas concernés : le lien d'une unité ne passe pas par `StLoader`, et l'image est prise après
le noyau, avant tout module.

Outils : le Browser montre les classes privées des modules sous `unité::Classe`, à côté de leur
homonyme exportée (catégories et journaux par ce nom), et la provenance d'une méthode venue d'un
module (`<- module net`, `(extension)`, `(remplace)`, `privé de net` pour un sélecteur privé).
`inst exports` donne les classes exportées, `inst protocolOf: #Classe` le protocole public d'une
classe du module (ses sélecteurs moins les privés), pour les types.

Échanges : de même, Wire refuse un sélecteur privé d'un module lié (`WireError`), et le registre de
données aussi (type `symbol` : `DataError`). Une classe privée s'y déclare et s'y écrit sous son
nom persistant (`unité::Classe`, `DataClassEntry key`) : elle ne se confond pas avec une homonyme
exportée ou d'un autre module, et les deux bouts d'un registre doivent l'avoir sous le même nom.

Plusieurs unités se lient ensemble, dans l'ordre de leurs dépendances, tout ou rien :
`Unit linkAll: {u1. u2. u3}` (`Unit assemble:` pour seulement vérifier). La vérification,
`Assembly` (exports, conflits, requis, ordre, cycle), est la même que celle des composites, dont
les parties sont les emplacements et les éléments des sélecteurs.

### Capacités requises

Une unité déclare aussi les genres de primitives d'autorité que son code exerce, par un commentaire
`capabilities:` à côté de `requires:` (par exemple `capabilities: system`). Le lien les vérifie
avant tout le reste et énumère ceux qui manquent : dans l'hôte tout est accordé ; du code de l'hôte
qui tourne dans un vat ne les a que sous un `grant:` qui les permet (avec `#compile` et `#globals`,
que le lien exerce lui-même) ; un module d'un vat léger n'en a jamais : qu'on lui donne un objet de
sa vue à la place. `u authority` dit ce qu'une unité peut atteindre (genres, services nommés) ;
`inst capability` est une capacité atténuée à ses genres, révoquée par `unlink`.

## Bords

| Bord | Transitif | Révocable | Mode |
|---|---|---|---|
| bord (`Edge on:`, `Membrane on:`, `DesktopFacet`) | oui | oui | wrapped |
| référence légère (`LightRef`) | — | — | eventual |
| référence lointaine (`FarRef`) | — | lien coupé | eventual |
| Wire | — | — | copy |

Une seule classe construit les bords enveloppés, et un seul genre : toujours transitif (ce qui
traverse est enveloppé à son tour, dans les deux sens). Ce qui change d'un bord à l'autre, c'est ce
qu'il permet, classe par classe :

```smalltalk
e := Edge on: obj view: #lecteur.               "les vues déclarées (voir plus bas) : le réglage ordinaire"
e := Edge on: obj allowing: #(#read: #names).   "ces sélecteurs pour la classe de obj ; le reste : opaque"
e := Edge on: obj.                              "tout permis"
e allowing: #(#size) for: OrderedCollection.    "sélecteurs pour une classe sans pragma"
e check: [:sel :args | args].     "vérifie ou corrige les arguments (côté de celui qui tient le mandataire)"
p := e proxy.  e revoke.
Edge kindOf: x                    "#direct, #wrapped ou #eventual, sans envoyer à x autre chose que class"
```

L'ancienne facette (non transitive : arguments et résultats passaient tels quels) et
`transitive:` n'existent plus : `Edge on: obj allowing: sélecteurs` en tient lieu, en enveloppant
ce qui sort (une collection rendue est opaque, sauf sélecteurs déclarés pour sa classe) et ce qui
entre (un bloc passé à l'objet reçoit le mandataire, pas l'objet). Dans une table de liaisons :
`wrap: obj as: #Nom allowing: sélecteurs` ou `wrap: obj as: #Nom views: #(#lecteur)`.

`Edge describe: x` dit le bord d'une référence en clair (`'wrapped, membrane, permis : w'`,
`'eventual (Promise)'`, `'direct'`) ; l'inspecteur le montre (ligne « bord ») pour tout ce qui
n'est pas direct. `e protocol` voit ce qu'un bord laisse passer comme un protocole structurel
(`{ add: any -> any; size -> any }`, signatures déclarées de la classe de l'objet quand elle en a ;
nil : tout passe), à vérifier par les types (`TypeEnvironment live isAssignable: … to: e protocol`).

### Vues et traversée

Une **vue** est un protocole nommé d'une classe, déclaré par un pragma sur ses méthodes
(`st/kernel/89-views.st`) :

```smalltalk
Object subclass: Compte [
  solde [ <view: #lecteur> ^solde ]
  depose: n [ <view: #(#guichet #gerant)> solde := solde + n ]
]
Compte viewNames                 "#(#gerant #guichet #lecteur)"
Compte viewNamed: #lecteur       "Compte@lecteur : selectors, includes:, protocol (TyProtocol)"
```

Les vues s'héritent : un sélecteur est dans une vue si la méthode que la recherche trouve porte le
pragma (une sous-classe qui redéfinit sans pragma retire le sélecteur de la vue). Un composite a les
vues de ses composants, sur ses sélecteurs exportés. Une vue inconnue lève `ViewError`.

Un **bord par vues** n'enveloppe un objet qu'avec les vues que sa classe déclare parmi celles du
bord :

```smalltalk
e := Edge on: compte view: #lecteur.          "ou views: #(#lecteur #guichet) ; ViewError si compte n'en a aucune"
e proxy solde.                                 "permis"
e proxy agence nom.                            "l'agence rendue, enveloppée avec sa propre vue #lecteur"
e proxy ops                                    "une OrderedCollection, sans vue : opaque (aucun message)"
e otherwise: #refuse.                          "un objet sans vue ne sort pas (NotAllowed) ; #all : tout permis"
e allowing: #(#size #isEmpty) for: OrderedCollection.   "pour une classe sans pragma"
```

Un objet opaque peut être rendu, comparé et repassé de l'autre côté (il redevient l'objet). Un bloc
qui sort reste appelable (`value`…) tant que le bord vit. Ce qui entre (arguments, blocs de celui
qui tient le mandataire) est enveloppé dans l'autre sens, sans restriction : l'objet peut appeler
ce qu'on lui donne, jusqu'à la révocation. Les vues d'une classe sont lues à la première traversée
d'une de ses instances et gardées jusqu'au prochain changement de la classe par les outils (un bord
déjà créé garde ce qu'il a lu). Le mandataire d'une classe à vues est compilé : une classe privée
(`p basicClass` → `MembraneRef[Compte]`, `p class` → `MembraneRef`) dont chaque sélecteur permis
est une méthode, deux fois plus rapide que la membrane générique. Un même objet rendu deux fois
donne le même mandataire tant que celui qui le reçoit le garde ; le bord ne retient ni les objets
qui ont traversé ni leurs mandataires (`proxyCount` : ceux qui vivent encore).

Le mandataire ne rend ni son objet ni son bord à qui le tient : seul le bord lit l'objet
(`membraneTargetFor: unBord`, comparé par identité). C'est une frontière contre le code d'un vat
léger ou d'un module sans miroir de structure ; dans l'hôte, la réflexion (miroir racine,
contextes) passe outre. Ne pas importer dans un vat les sélecteurs des contextes
(`signalerContext`, `sender`, `receiver`) : ils lui donnent la pile, comme `thisContext`.

Un mandataire traverse par référence (vat léger, conteneur : `w offer: p`), jamais par copie :
Wire, le registre de données et la base objet le refusent (une copie emporterait l'objet entier).
Le Browser montre les vues d'une classe dans sa définition (`Compte viewsComment`). Le mieux, pour un état interne : le rendre comme valeur
(`^ops asArray`, copié) plutôt que l'objet.

Ce que devient une instance qui traverse un bord, la classe le déclare
(`Behavior>>edgeCrossing`) : `#value` (passe telle quelle : nil, booléens, entiers, caractères,
symboles, flottants, grands entiers), `#copy` (une copie dont chaque champ traverse à son tour :
`String`, `ByteArray`, `Array`, `Fraction`), `#wrap` (enveloppée, par défaut). Une classe
immuable sans autorité peut se déclarer `#copy` (`MonPoint class >> edgeCrossing [ ^#copy ]`).

## Liaisons

| Genre | Exemples | Règle |
|---|---|---|
| constante | classes, symboles | partagée en lecture seule |
| service | `Smalltalk`, `Fs`, `Processor`, `Transcript` | une capacité : un requis, accordé ou non |
| état du domaine | globales écrites, variables de classe | une case par domaine (`DomainLocal`), partage déclaré (`sharedVariables`) |
| dynamique | environnement du processus | par processus, hérité par copie |

*Déjà là* : l'inventaire par genre (`BindingInventory`), la vue d'un vat (`VatView`), le refus
d'un nom inconnu hors d'un domaine interactif.
Une table de liaisons est le manifeste d'un domaine, liée une fois :

```smalltalk
t := BindingTable new.
t share: #OrderedCollection.               "la globale de l'hôte (même Association)"
t define: #Compteur.                       "une case propre, nil au départ"
t at: #Limite put: 10.                     "un objet donné"
e := t wrap: dir as: #Docs allowing: #(#read: #names).   "le mandataire d'un bord (révocable)"
t modeOf: #Docs.  t kindOf: #Docs.         "#wrapped  #service"
t services.                                "les noms qui donnent de l'autorité"
t link.  t bindings.                       "une Association par nom ; ensuite la table ne change plus"
```

La vue d'un vat léger (`VatView`) est une table de liaisons, avec en plus les sélecteurs importés
et la frontière du vat : `v wrap: obj as: #Docs allowing: …` donne au vat un objet atténué.
