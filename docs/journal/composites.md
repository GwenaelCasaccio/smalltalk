# Classes par composition

Plan du 2026-12-04 (9 étapes, 0 à 8), chantier lancé le 2026-12-07 dans la branche `composites`. Il reprend et remplace les talents et les recettes de l'idée « facettes et talents ». But (idée de l'utilisateur) : des classes sans héritage, faites de **composants** rangés dans des variables, pour contrôler ce qui est exposé et ce que les composants se disent, et pouvoir remplacer ou retirer un composant. Guide : [`docs/composites.md`](../composites.md).

## Étape 0 : conception et nomenclature

Choix de l'utilisateur (2026-12-04) : un composant est un **groupe cohérent** de méthodes autour d'un état (pas un composant par sélecteur) ; **état privé** par composant ; **`self` global** (le composite : liaison tardive, méthodes patrons) distinct du **`self` local** (le composant) ; initialisation menée par le composite, qui synchronise les composants ; remplacement par classe et par instance.

### Les objets

- **`Component`** : classe abstraite. Un composant est une sous-classe **directe** de `Component`, écrite avec la syntaxe ordinaire des classes (`Component subclass: ArrayStore [ | array first last | … ]`) : ses variables d'instance sont son état privé, ses méthodes d'instance son code. Il ne s'instancie jamais (`new` refusé) ; ses méthodes, compilées dans sa propre classe, servent à vérifier le texte, aux outils (Browser, historique, fileOut) et de source à l'aplatissement. Déclarations côté classe : `provides` (sélecteurs offerts au composite, par défaut toutes ses méthodes sauf `initialize`), `requires` (sélecteurs que `self` doit comprendre). Pas de `super` dans un composant, pas de sous-classe d'un composant.
- **`Composite`** : classe abstraite. Un composite est une sous-classe directe de `Composite`, décrite par un **`CompositeLayout`** : ses emplacements (nom → composant, dans l'ordre), ses variables propres, ses résolutions de conflits. Le composite est une **classe ordinaire aplatie** : le runtime n'en sait rien (`send!`, caches, JIT, `SEND_SPECIAL`, GC, base objet inchangés).
- **Emplacement** (slot) : le nom sous lequel un composite range un composant (`store`, `items`…). Deux emplacements peuvent avoir le même composant.

### Aplatissement

- **Champs** : ceux du composite, puis ceux de chaque emplacement, renommés `emplacement.champ` (`store.array`). Le point rend ces noms inaccessibles au parseur : ni les méthodes du composite ni celles d'un autre composant ne les voient.
- **Méthodes** : le texte de chaque méthode d'un composant est recompilé dans le composite avec une **portée de composant** (voir ci-dessous) : elle ne voit que les champs de son emplacement. Chaque méthode est installée sous un **sélecteur privé** `sélecteur@emplacement` (`at:put:@store`, `size@store`, `+@store`) et, si le composite l'exporte, aussi sous son sélecteur public (compilée deux fois : une CompiledMethod a un seul sélecteur). Le suffixe garde le nombre d'arguments que `Symbol>>numArgs` calcule (deux-points comptés, première lettre). Ces symboles sont internés : c'est de l'encapsulation, pas de la sécurité (`perform:` les atteint) ; le plan des modules en fera des symboles privés.
- **Exports** : par défaut, le composite exporte tous les sélecteurs `provides` de ses composants. Un sélecteur offert par deux emplacements est un **conflit**, refusé au montage sauf résolution explicite : `resolve: #sel with: #emplacement`, `exclude: #sel from: #emplacement`, `alias: #nouveau for: #sel from: #emplacement`. Une méthode écrite dans le composite lui-même l'emporte sur les composants (comme une classe sur ses traits) ; `hide: #sel` retire un export.
- **Montage** (mount) : tout ou rien. Vérifie les composants (sous-classe directe, pas de `super`), les conflits, les `requires` (chaque sélecteur requis doit être compris par le composite : exporté, ou écrit dans le composite), les envois locaux (chaque `sel@emplacement` utilisé existe). Tout est compilé avant que rien ne soit installé.
- **Où vit la description** : variable de classe `Layouts` de `Composite` (IdentityDictionary classe → `CompositeLayout`) ; une `CompiledMethod` ne porte pas sa provenance : `layout originOf: #sel` la donne (emplacement, composant).

### `self` global, `self` local

- Dans une méthode de composant, **`self`** est le composite : envois tardifs par le sélecteur public (méthodes patrons, redéfinition par le composite ou par un autre composant).
- **`local`** (pseudo-variable, seulement dans un composant) : le composant lui-même. `local foo` envoie `foo@emplacement` : toujours la méthode du composant, même si le composite exporte autre chose sous `foo`. `local` n'est qu'un receveur d'envoi (cascade comprise) : ni valeur, ni affectation.
- Dans une méthode du composite, **le nom d'un emplacement** est un receveur de même nature : `store add: x` envoie `add:@store`, que `add:` soit exporté ou non. C'est par là que le composite fait parler ses composants sans tout exposer.
- Un composant compilé seul (dans sa propre classe) : `local foo` = `self foo` (il ne s'exécute jamais).

### Portée de composant (les deux compilateurs)

Une seule extension des compilateurs, en entrée : la **portée**, un Array de quatre éléments, passée par la prim 143 à trois arguments `primCompile:scope:mirror:` (et `StCompiler compile:in:scope:` à l'identique, `STL_COMPILER=smalltalk`) :

1. `fields` : Array de la taille des variables d'instance de la classe ; à chaque rang, le nom visible ou nil (remplace la liste de la classe pour la résolution des noms) ;
2. `refs` : Array plat `nom suffixe nom suffixe…` — noms qui ne sont que des receveurs d'envois, compilés en `PUSH_SELF` + envoi de `sélecteur , suffixe` (suffixe nil : sélecteur inchangé) ;
3. `selector` : Symbol sous lequel installer la méthode (nil : celui du texte) ;
4. `noSuper` : `super` refusé (« super is not allowed in a component »).

Une classe qui hérite de `Component` compilée sans portée (chargeur, Browser) reçoit la portée implicite `fields` = les siens, `refs` = `#('local' nil)`, `noSuper`. Aucune nouvelle instruction, aucun nouveau format : les méthodes produites sont ordinaires (vérifiées par `method-verify!`).

### Initialisation (étape 3)

`Composite class>>new` = `basicNew initialize` ; `Composite>>initialize` appelle `initializeComponents` : l'`initialize` de chaque composant (installé sous `initialize@emplacement`, jamais exporté) dans l'ordre des dépendances (A requiert un sélecteur offert par B → B d'abord ; cycle refusé au montage), puis le composite fait le reste. Un composite qui écrit son propre `initialize` appelle `self initializeComponents`.

### Remplacement (étapes 4 et 5)

- **Par classe** : `Stack replace: #store with: ListStore` remonte la description et change la forme des instances par la prim 186 (champs gardés par nom, `emplacement.champ`), puis le nouveau composant reçoit pour chaque instance `migrateFrom: anciensChamps` (Dictionary nom → valeur) ; tout ou rien.
- **Par instance** : `anObject replaceComponent: #store with: ListStore` : classe cachée par combinaison (prim 314, sans globale, mise en cache dans la description), instance recopiée puis `becomeForward:` ; `class` (envoi spécial, redéfinition respectée) rend le composite visible.

### Ce qui ne change pas

Le composite cohabite avec l'héritage : le noyau n'est pas converti. Une classe ordinaire peut avoir des variables qui contiennent des composites ; un composite n'est pas sous-classé (refusé : la réutilisation passe par les composants).

### Étapes

0 conception (cette entrée) ; 1 bibliothèque, aplatissement, état privé (portée `fields` dans les deux compilateurs) ; 2 `self` global et local, exports, conflits, repli `doesNotUnderstand:` ; 3 initialisation synchronisée ; 4 remplacement par classe ; 5 remplacement par instance ; 6 syntaxe des composites dans les deux compilateurs, outils, types ; 7 hash des classes, base objet, registre et Wire, vats légers ; 8 démonstration, `OrderedCollection` composite hors du noyau mesurée aux bancs.

Fichier : `st/kernel/83-composite.st` (catégorie Code-Composition).
