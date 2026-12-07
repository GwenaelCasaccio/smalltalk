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

## Étape 1 : bibliothèque, aplatissement, état privé

- **Portée dans les deux compilateurs** : `cg-scope` (`st/70-codegen.lisp`, posé par la prim 143 à trois arguments `Behavior>>primCompile:scope:mirror:`, remis à 0 après) et `StCompiler compile:in:scope:` (ivar `scope`, repli de la prim, `STL_COMPILER=smalltalk`). Les champs de la portée remplacent la liste des variables d'instance de la classe pour la résolution des noms ; un rang à nil ne correspond à aucun nom (`ivar-index`, `ivarIndex:`) ; le sélecteur de la portée remplace celui du texte (CompiledMethod et installation). Validation identique des deux côtés (`scope-ok?` dans `47-reflect.lisp`, `Compiler class>>isScope:for:`) : une portée mal formée fait échouer la primitive et le repli signale la même erreur. `refs` et `sansSuper` sont validés mais ne servent qu'à l'étape 2.
- **`83-composite.st`** : `Component` (`new` refusé, `isComponentClass`, `fieldNames`, `provides` = ses sélecteurs sauf `initialize`, `requires` vide), `CompositeLayout` (emplacements, champs aplatis `emplacement.champ`, `visibleFieldsFor:`, sélecteurs privés `sel@emplacement`, exports par défaut, provenance `originOf:`), `Composite` (`named:components:`, `named:fields:components:`, `layout`, `isComposite` ; `primCompile:` redéfini côté classe : une méthode écrite dans le composite, par `compile:` ou le Browser, ne voit que les champs du composite), `CompositeError` (`problems`).
- **Montage** : `problems` (nom, champs et emplacements : identifiants, doublons ; chaque composant est une sous-classe directe de `Component` ; au moins un composant ; conflit = sélecteur offert par deux emplacements) vérifie tout avant de toucher au système ; ensuite la classe est créée (`primSubclass:mirror:`, sans globale existante, sinon il faut un composite déjà monté) ou remontée : champs ajoutés par la prim 77 la première fois, sinon changement de forme par la prim 186 avec une carte **par nom** (les instances gardent les valeurs des champs de même nom ; un emplacement retiré perd ses champs) ; méthodes aplaties de l'ancienne description qui ne le sont plus retirées ; chaque méthode de composant recompilée depuis son texte sous `sel@emplacement`, et sous `sel` si l'emplacement l'exporte ; méthodes propres au composite recompilées si les champs ont bougé. Le montage passe par les primitives (pas par `subclass:`/`compile:` de `83-changes.st`) : les méthodes aplaties sont dérivées, elles n'entrent pas dans l'historique des classes (à revoir à l'étape 7).
- **Défaut trouvé au passage** (prim 41, `basicNew:`) : la taille d'un objet d'octets était comptée en mots (`24 + 8 × n`) pour la garde « ne tiendrait pas dans le tas » et le budget d'allocation des vats : une chaîne de 512 Ko comptait 4 Mo et était refusée avec 2 Mo libres d'un seul tenant. Apparu dans `81-wire-prims` (`Wire slowEncode:` d'un gros message, tas des harnais occupé à 11 Mo par le noyau) dès que le noyau a un peu grossi. `new-size-bytes` compte les octets ; test `tests/stl/23-bigstring.st` (chaîne et ByteArray de 1,5 Mo ; échouait avant).
- Test (étape 1) : `tests/stl/83-composite.st` (composants, champs aplatis, chaque composant son propre `count`, sélecteurs privés, provenance, méthodes du composite sans accès aux champs des composants, refus, portées mal formées refusées par la primitive et le repli, remontage qui retire puis remet un emplacement et ajoute un champ, instances migrées par nom) ; même sortie sous `STL_COMPILER=smalltalk` et `ST_JIT_THRESHOLD=1`.

## Étape 2 : self global et local, exports, conflits, repli

(Commitée avec l'étape 1 : les deux ont été faites dans la même passe sur les compilateurs.)

- **Références de composant dans les deux compilateurs** : les `refs` de la portée (Array plat nom/suffixe) sont des noms qui ne sont que des receveurs d'envois : `PUSH_SELF` puis envoi de `sélecteur , suffixe` (cascade comprise : chaque message renommé) ; employés comme valeur (« component reference X is only a message receiver ») ou affectés (« cannot assign to a component reference »), erreur de compilation ; un temporaire ou un argument de même nom l'emporte. Le sélecteur renommé contient `@` : jamais `SEND_ARITH` ni `SEND_SPECIAL`. `sansSuper` : « super is not allowed in a component ». Un envoi inliné (`ifTrue:` & co) sur une référence l'évalue comme valeur : erreur. Lisp : `ref-index`, `ref-selector` (chaîne de l'arène), `scope-no-super?` ; Smalltalk : `refIndex:`, `refSelector:for:`, `noSuper`.
- **Portée implicite** : une classe qui hérite de la globale `Component`, compilée sans portée (chargeur, Browser, `compile:`), reçoit `local` comme référence de suffixe nil (`local foo` = `self foo`, le composant ne s'exécute jamais) et le refus de `super` (`component-class?` / `isComponentClass:`, recalculés à chaque compilation : `cg-comp-implicit`, `implicitComponent`).
- **Aplatissement** : méthodes d'un emplacement compilées avec `refs` = `#('local' '@emplacement')` et `sansSuper` ; méthodes du composite avec `refs` = chaque emplacement et son suffixe (`store add: x` = `add:@store`), `super` permis (il mène à `Composite`).
- **Construction** : `Composite build: #Nom` rend la description, complétée par `field:`, `slot:is:`, `resolve:with:` (conflit : le sélecteur public vient de cet emplacement), `exclude:from:` (l'emplacement garde sa méthode privée mais ne l'exporte pas), `alias:for:from:` (exporte la méthode d'un emplacement sous un autre nom, même nombre d'arguments ; offert ou non), `hide:` (retire un export), `method:` (méthode du composite compilée au montage), puis `mount`. `named:fields:components:` en est le raccourci.
- **Exports** : sélecteurs offerts (`provides`) moins les exclusions ; offert par plusieurs : celui de `resolve:`, sinon conflit ; puis les alias (un alias qui reprend un export : problème) ; moins `hide:` ; une **méthode du composite** (de `method:`, ou déjà dans la classe au remontage) l'emporte : ni export, ni conflit. Les méthodes du composite sont recompilées à chaque remontage (champs et emplacements ont pu changer).
- **Vérifications du montage** (avant toute modification ; `CompositeError problems` les liste toutes) : règles qui nomment un emplacement absent ou un sélecteur que l'emplacement n'a pas ; `requires` de chaque composant compris par le composite (exporté, écrit dans le composite, ou compris par `Composite`) ; chaque envoi à `local` dans un composant et chaque envoi à un emplacement dans une méthode du composite vise une méthode du composant (lu dans l'arbre de `StParser` ; un argument ou un temporaire du même nom fait sauter la vérification de la méthode) ; noms d'emplacements réservés (`local`, pseudo-variables).
- **Repli `doesNotUnderstand:`** : rien de particulier — un composant qui offre `doesNotUnderstand:` le voit exporté comme celui du composite (y compris pour un sélecteur privé `sel@emplacement` absent).
- Test : `tests/stl/83-composite-self.st` (conflits listés ; résolution, alias, exclusion ; méthode patron de `Walk` qui appelle `size` et `at:` du composite ; `local` qui va à `size@store` même quand `describe` public vient d'un autre emplacement ; emplacements par leur nom dans les méthodes du composite, cascade comprise ; argument qui masque un emplacement ; méthode du composite qui l'emporte, gardée au remontage ; `super`, `local` comme valeur ou affecté refusés ; `local` masqué par un temporaire ; requires manquant après `hide:`, envoi local inconnu, envoi à un emplacement inconnu, règles mal formées, alias en double, nom d'emplacement réservé ; repli `doesNotUnderstand:`).

## Étape 3 : initialisation synchronisée

- `Composite class>>new` = `basicNew initialize` ; `Composite>>initialize` = `self initializeComponents`.
- Au montage, `computeInitOrder:` range les emplacements dans l'ordre des dépendances : A requiert un sélecteur exporté par l'emplacement B → B d'abord (parcours en profondeur dans l'ordre des emplacements ; une dépendance satisfaite par une méthode du composite ne compte pas) ; un cycle est un problème du montage (« initialization cycle: a, b, a »). `layout initOrder` le rend.
- La méthode **`initializeComponents` est engendrée** dans le composite, comme texte compilé avec la portée du composite : `initializeComponents [ config initialize. cache initialize. front initialize. ]` — chaque envoi à un emplacement va à `initialize@emplacement` ; seulement les composants qui ont un `initialize` (jamais exporté). Elle compte comme méthode aplatie (refaite à chaque montage). Aucun `perform:`, aucune table lue à la création d'une instance.
- Un composite qui écrit son propre `initialize` doit envoyer `initializeComponents` (vérifié dans l'arbre de la méthode au montage) : c'est lui qui décide de ce qui se fait avant et après, les composants sont toujours initialisés ensemble et dans l'ordre.
- Un composant initialisé peut déjà s'appuyer sur ceux dont il dépend (`Cache>>initialize` lit `self setting: #size` de `Config`).
- Remontage : les instances existantes ne passent pas par `initialize` (un emplacement ajouté a ses champs à nil) — c'est la migration de l'étape 4.
- Test : `tests/stl/83-composite-init.st` (ordre des dépendances avec des emplacements donnés à l'envers, texte de `initializeComponents`, `initialize` du composite refusé sans `initializeComponents` puis accepté avec un avant et un après, composite sans `initialize` de composant, cycle refusé) ; `83-composite.txt` montre la méthode engendrée parmi les sélecteurs.

**Défaut trouvé au passage** (course antérieure) : `TutorialAssistant>>isRunning`, `VatTool>>isRunning` et l'`isRunning` de `94-tools.st` lisaient deux fois `job` (`^job notNil and: [job isRunning]`) ; le calcul qui finit entre les deux remet `job` à nil depuis le processus de l'application : `nil isRunning`. Visible dans `assistant.st` (`testRunPageAndReferenceLinks`) dès que le rythme des instructions a changé ; corrigé en lisant `job` une fois.

