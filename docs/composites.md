# Classes par composition

Un **composite** est une classe faite de **composants** rangés dans des emplacements nommés, au lieu d'hériter. Chaque composant garde son état pour lui ; le composite choisit ce qu'il expose et fait parler ses composants. Conception et historique : [journal/composites.md](journal/composites.md).

Ses exports, ses requis, ses conflits et son ordre d'initialisation sont vérifiés par `Assembly`, la même vérification que celle des **unités** liées ensemble (`Unit linkAll:`) : voir [domaines.md](domaines.md).

## Composants

Un composant est une sous-classe **directe** de `Component`, écrite comme une classe ordinaire : ses variables d'instance sont son état privé, ses méthodes son code.

```smalltalk
Component subclass: Counter [
  | count |
  increment [ count := self current + 1 ]
  current [ ^count ifNil: [0] ]
]
Component subclass: Log [
  | items count |
  note: aString [ items isNil ifTrue: [items := OrderedCollection new]. items add: aString. count := items size ]
  noted [ ^count ifNil: [0] ]
]
```

Un composant ne s'instancie pas (`Counter new` signale une `CompositeError`). `Counter provides` donne les sélecteurs qu'il offre (toutes ses méthodes sauf `initialize`), `Counter requires` ceux que le composite doit comprendre (aucun par défaut) ; les deux se redéfinissent côté classe.

## Composites

```smalltalk
Composite named: #Tally fields: #(label) components: {#counter -> Counter. #log -> Log}.
t := Tally new.
t increment; note: 'a'.
t current.                 "1"
Tally compile: 'label: s [ label := s ]'.
```

- Le composite est une **classe ordinaire** (`Tally superclass == Composite`) : mêmes performances, mêmes outils. Ses champs sont les siens puis ceux de chaque emplacement, nommés `emplacement.champ` (`counter.count`, `log.items`, `log.count`) : les deux `count` ne se confondent pas.
- Chaque méthode d'un composant ne voit que les champs de son composant ; une méthode écrite dans le composite ne voit que les champs du composite (`Tally compile: 'peek [ ^items ]'` : « undefined variable items »).
- Chaque méthode de composant est installée sous un **sélecteur privé** `sélecteur@emplacement` (`increment@counter`) et, si le composite l'exporte, sous son sélecteur public. Par défaut tout ce que les composants offrent est exporté ; un sélecteur offert par deux emplacements est un conflit, refusé au montage. Les sélecteurs privés sont des symboles ordinaires : c'est de l'encapsulation, pas de la sécurité.
- `Tally layout` rend la description (`CompositeLayout`) : `slots`, `fieldNames`, `exports`, `originOf: #sel` (emplacement, composant, sélecteur d'origine).
- Un composite ne se sous-classe pas : on réutilise en composant.

## `self` global, `local`, emplacements

- Dans une méthode de composant, **`self`** est le composite : les envois y sont tardifs, par le sélecteur public. Un composant écrit ainsi des méthodes patrons qui s'appuient sur les autres (`Walk>>do:` appelle `self size` et `self at:`, fournis par un autre composant ou par le composite).
- **`local`** désigne le composant lui-même : `local size` appelle toujours sa propre méthode (`size@store`), même si le composite exporte un autre `size`. `local` n'est qu'un receveur d'envoi (cascade comprise) : ni valeur à rendre ou à passer, ni affectation. Un temporaire ou un argument nommé `local` le masque.
- Dans une méthode du composite, **le nom d'un emplacement** est un receveur de même nature : `store add: x` appelle `add:@store`, que `add:` soit exporté ou non. C'est ainsi que le composite fait travailler ses composants sans tout exposer.
- `super` est refusé dans un composant ; dans le composite, il mène à `Composite`.

```smalltalk
Component subclass: Store [
  | items |
  add: x [ items isNil ifTrue: [local initItems]. items add: x. ^x ]
  initItems [ items := OrderedCollection new ]
  size [ ^items isNil ifTrue: [0] ifFalse: [items size] ]
  at: i [ ^items at: i ]
]
Component subclass: Walk [
  do: aBlock [ 1 to: self size do: [:i | aBlock value: (self at: i)] ]
  size [ ^0 ]
  Walk class >> requires [ ^#(#size #at:) ]
]
```

## Exports et conflits

Pour régler ce que le composite expose, on passe par `Composite build:` :

```smalltalk
(Composite build: #Bag)
  field: #label;
  slot: #store is: Store; slot: #walk is: Walk;
  resolve: #size with: #store;                   "deux emplacements offrent size : celui de store"
  alias: #storeSize for: #size from: #store;     "exporté aussi sous un autre nom"
  exclude: #at: from: #walk;                      "walk garde at:@walk mais ne l'exporte pas"
  hide: #initItems;                               "plus exporté du tout"
  method: 'count [ ^store size ]';                "méthode du composite"
  mount.
```

- Un sélecteur offert par deux emplacements doit être résolu (`resolve:with:` ou `exclude:from:`) ; sinon le montage le refuse.
- Une méthode écrite dans le composite (par `method:`, `compile:` ou le Browser) l'emporte sur les composants, sans conflit, et reste au remontage.
- Le montage vérifie aussi que chaque sélecteur de `requires` est compris par le composite, et que chaque envoi à `local` ou à un emplacement vise une méthode qui existe. `CompositeError>>problems` donne tous les problèmes à la fois.
- Un composant qui offre `doesNotUnderstand:` donne au composite son repli.

## Initialisation

`Tally new` = `basicNew initialize`. L'`initialize` d'un composite appelle `initializeComponents`, une méthode engendrée au montage qui appelle l'`initialize` de chaque composant (s'il en a un) **dans l'ordre des dépendances** : un composant qui requiert un sélecteur exporté par un autre est initialisé après lui, et peut donc déjà s'en servir. Un cycle de dépendances est refusé au montage.

```smalltalk
Component subclass: Config [ | settings | initialize [ settings := Dictionary new. settings at: #size put: 3 ] setting: k [ ^settings at: k ] ]
Component subclass: Cache [ | slots | initialize [ slots := Array new: (self setting: #size) ] Cache class >> requires [ ^#(#setting:) ] ]
```

Un composite qui écrit son propre `initialize` doit y envoyer `self initializeComponents` (vérifié au montage) : il choisit ce qui se fait avant et après.

## Remonter un composite

Rappeler `Composite named:…` avec le même nom remonte le composite : sa forme change **par nom** (les instances existantes gardent les valeurs des champs qui restent, les champs d'un emplacement retiré disparaissent), les méthodes aplaties sont refaites, les méthodes propres au composite recompilées. Le montage est vérifié en entier avant de toucher au système : en cas de problème, une `CompositeError` (`problems` : la liste) et rien n'a changé.

## Remplacer ou retirer un composant

```smalltalk
Pile replace: #store with: ListStore.     "toutes les instances passent au nouveau composant"
Pile removeSlot: #tag.                     "l'emplacement et ses champs disparaissent"
```

Les champs de même nom gardent leur valeur. Si le nouveau composant définit `migrateFrom: anciens` (un Dictionary nom du champ → valeur, pour l'ancien composant de l'emplacement), chaque instance existante le reçoit :

```smalltalk
Component subclass: ListStore [
  | list |
  migrateFrom: old [ list := OrderedCollection new. 1 to: (old at: #top) do: [:i | list add: ((old at: #array) at: i)] ]
  ...
]
```

C'est tout ou rien : si une migration échoue, le composite et toutes ses instances reviennent à l'état d'avant, et une `CompositeError` le signale.

## Changer un composant pour une seule instance

```smalltalk
a replaceComponent: #look with: Loud.   "a seule ; les autres instances de Badge ne changent pas"
a class.                                  "Badge"
a realClass.                              "Badge[look=Loud,count=Counted], classe cachée"
```

L'instance garde son identité (`becomeForward:`) et son hachage ; ses champs sont recopiés par nom, et `migrateFrom:` du nouveau composant est appelé s'il existe. Une classe cachée est créée par combinaison, puis réutilisée ; elle reçoit les méthodes ajoutées ensuite au composite. Remettre le composant d'origine rend l'instance à la classe du composite.

## Syntaxe

```smalltalk
Composite subclass: Basket [
  | label |
  <slot: #store is: #Store>
  <slot: #walk is: #Walk>
  <resolve: #describe with: #walk>
  <alias: #storeDescription for: #describe from: #store>
  <category: 'Exemples'>
  Basket class >> labelled: s [ ^self new setLabel: s ]
  setLabel: s [ label := s ]
  total [ ^walk inject: 0 into: [:a :b | a + b] ]
]
```

Les deux chargeurs (et le Browser) montent ou remontent le composite ; recharger la définition retire les méthodes et emplacements qu'elle n'a plus. `definitionString` et `fileOutString` rendent ce texte. Le Browser montre la provenance des méthodes aplaties (`size  <- store`).

Pour les types, `local` a le type du composant, et un nom d'emplacement celui de son composant.

## Modifier un composant

`compile:`, `removeSelector:` et `instanceVariableNames:` sur un composant remontent tous les composites qui l'utilisent, variantes comprises. Si l'un d'eux refuse le changement (conflit, envoi local inconnu), la méthode n'est pas changée et une `CompositeError` le signale.

## Persistance et échanges

- `anObject basicClass` rend la vraie classe (la variante cachée), là où `class` rend le composite visible.
- Base objet : les instances des variantes s'enregistrent et se relisent ; une variante absente du cache est recréée d'après son nom.
- Registre de données : enregistrer le composite visible. Une instance d'une variante s'encode par noms de champs et se décode en instance du composite visible.
- Empreintes (`shapeHash`, `behaviorHash`) : celles d'une classe ordinaire. Elles suivent les composants.
- Vats légers : on y emploie les composites de l'hôte, mais on n'y monte pas de composite et on n'y change pas de composant.

## Exemple complet et coût

`bench/composite.st` contient `Rows`, une file à deux bouts composée de `Ring` (stockage), `Walking` (parcours) et `Showing` (affichage). Une fois montée, elle coûte autant qu'une `OrderedCollection` (+0,5 % d'instructions sur le banc), parce que tout est aplati : un envoi à un composant est un envoi ordinaire, et un champ de composant est un champ de l'objet. Le montage compile chaque méthode de composant, et se paie une seule fois.

