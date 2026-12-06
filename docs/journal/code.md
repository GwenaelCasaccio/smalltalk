# Outils du code : miroirs, modèles, différences, bootstrap, déploiement, catégories, changesets

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

- **Catégories de classes** (`st/kernel/82-categories.st`) : objets `ClassCategory` (`name comment classNames classes size isEmpty includesClassNamed: rename:`, noms gardés en Symbols) tenus par un `SystemOrganizer` (`categories` triées, `categoryNames`, `categoryNamed:(ifAbsent:)`, `includesCategory:`, `addCategory:` (rend l'existante), `removeCategory:` (vide seulement), `renameCategory:to:` (même objet), `classify:under:` (classe, miroir ou nom ; catégorie créée si besoin ; une classe dans une catégorie au plus), `categoryOf:` / `categoryOfClassNamed:` (ClassCategory ou nil), `forgetClassNamed:`, `classNamesIn:`, `classesIn:` (classes du système vivant, ou miroirs si `environment:`), `version` ; erreurs `CategoryError`). Système vivant : `SystemOrganizer live` = globale `SystemOrganization` ; `Behavior>>category` (nom ou nil ; le côté classe a celle de sa classe), `classCategory`, `category:` (journalisé : `ChangeLog`, `CodeChanges`), `basicCategory:` (sans journal) ; `subclass:instanceVariableNames:classVariableNames:poolDictionaries:category:` range la classe. **Origine** : pragma `<category: 'Nom'>` dans le corps d'une définition GNU (le premier ; ignoré dans un `extend` ; parser Lisp : champ `e` du nœud `n-class`, `pc-category` ; `StClassNode>>categoryPragma` ; prim 181 et `StSourceItems` rendent la catégorie en 8e élément, nil sinon), sinon la catégorie du fichier du noyau qui définit ou étend la classe la première (`SystemOrganizer categoryForUnit:`, table `kernelUnits` par préfixe du nom de fichier : « Noyau-Objets », « Bureau-Composants », « Compilateur »… ; hors table : le nom sans numéro). Le chargeur du runtime note chaque classe chargée (`cat-note!` : nom, pragma, unité = `load-unit` posée par `st-load-kernel!`) dans `cat-loaded` (mémoire Lisp) ; l'organisateur vivant les reprend au premier usage (`absorbLoaded`, prim 299 `SystemOrganizer class>>primTakeLoaded`) et les pilotes (CLI, `tests/common`) le font à la fin du noyau (`st-kernel-loaded!`, avant l'image : la reprise de ≈ 1 500 notes coûte du temps) ; `StLoader` range lui-même (pragma seulement ; aussi par le cache compilé : 8e élément de l'enregistrement de classe). Toutes les classes du noyau sont rangées. **Persistance** : `definitionString`, `fileOutString` (et ceux des modèles, du Browser, `ChangeList definitionOf:`) écrivent le pragma ; commandes `Changes classify: 'Foo' under: 'C'`, `addCategory:`, `removeCategory:`, `renameCategory:to:` (`classifyCommand:under:`…, relues par `ChangeList fromCommands:` : genres `#classify` et `#category`, `Change>>categoryName`) ; `defineCommandFor:` ajoute le `classify` d'une classe rangée (journal rejoué au démarrage). **Miroirs** : `Environment>>organization` (par défaut refait d'après `ClassMirror>>category`, lecture seule), `categories`, `categoryNamed:`, `classesInCategory:`, `uncategorizedClasses`, `canOrganize`, `classify:under:`, `addCategory:`, `removeCategory:`, `renameCategory:to:` (journal de l'environnement) ; `ClassMirror>>category`, `classCategory`, `category:` ; `LiveEnvironment` = SystemOrganization ; `ModelEnvironment` a son organisateur (`fromLive` copie les catégories, un chargement de fichiers prend le pragma, sinon la catégorie de la base, sinon celle d'un fichier du noyau ; `classify:under:` touche l'unité, `writeTo:` écrit le pragma s'il diffère de celui du fichier) ; `WorldEnvironment` lit celles du conteneur en une requête (lecture seule). **Différences** : `ChangeList` donne `#classify` quand la catégorie diffère (seulement si le nouvel environnement en donne une) et la catégorie d'une classe ajoutée ; `applyToLive` les applique ; le `Deployer` oublie la catégorie d'une classe supprimée. **Browser** (`94-browser.st`) : volet des catégories à gauche des classes (`catList` : « — toutes — », les catégories avec leur nombre de classes, « — non classées — » s'il y en a ; `categoryFilter`, `filteredClasses`, hiérarchie restreinte à la catégorie, `refreshClasses`, `showCategoryOf:` : aller à une classe d'une autre catégorie la choisit, `selectCategoryNamed:`), menu Catégories (nouvelle, renommer, supprimer vide, changer la catégorie de la classe : invites ; toutes les classes), définition avec `<category:>` (Ctrl-S range la classe), « Nouvelle classe » dans la catégorie choisie, volet Modifications : une opération sur une catégorie y mène ; `ListView>>selectSilently:`. Test : `tests/stl/82-categories.st` (aussi sous `STL_COMPILER=smalltalk`, `ST_JIT_THRESHOLD=1`). Au passage : `tests/image.rs` prend un tas de 16 Mo pour son réglage `--heap` (le noyau vivant remplit presque 8 Mo) ; `82-chat-db` regroupe la présence sur 1 s (la fenêtre de 100 ms dépendait du rythme).
- Miroirs (`st/kernel/93-mirror.st`, étape 1 du plan miroirs / modèle statique) : protocole `Environment` (`name isLive classes classNamed: implementorsOf: sendersOf:`), `ClassMirror` (`name isMeta instanceSide classSide superclass subclasses instVarNames allInstVarNames classVarNames selectors includesSelector: methodAt: sourceAt: compile:ifFail: removeSelector: fileOutString fileOut`), `MethodMirror` (`selector methodClass source sourceString numArgs sendsSelector:`) ; implémentation sur le système vivant `LiveEnvironment default` / `LiveClassMirror` / `LiveMethodMirror` (`reflectee`, délègue à la réflexion existante, modifications immédiates ; `mirrorOn:`, `mirrorOnMethod:`, `CompiledMethod>>asMethodMirror`). Un miroir s'affiche comme ce qu'il reflète ; égalité = même objet reflété dans le même environnement. Le Browser (`openIn:` = système vivant, `openIn:on: env` : titre « Navigateur : nom » si l'environnement n'est pas vivant ; `current`/`target` sont des miroirs ; `selectClass:` accepte une classe ou un miroir) et MethodList (miroirs de méthodes, une CompiledMethod est convertie) passent par les miroirs. Test : `tests/stl/92-mirror.st`.
- Modèle statique (`st/kernel/93-model.st`, étape 2) : `ModelEnvironment` (`named:`, `fromLive` = copie du système vivant (tables de méthodes copiées à l'instantané, `ModelMethod` créées au premier accès ; valeurs des variables de classe non copiées ; unité = `Nom.st`), `fromFiles: chemins` (base = système vivant), `load: texte unit: nom`, `loadFile:`, `base:` (environnement d'où un `extend` importe une classe absente avec ses superclasses : `isImported`), `defineClass:superclass:instVarNames:classVarNames:unit:` (ModelError : superclasse inconnue, boucle), `units` (Associations unité -> éléments `#(#define nom)` `#(#extend nom côtéClasse)` `#(#eval texte)` `#(#doit texte)`, dans l'ordre), `modelClassNamed:`, `ModelError`). Données : `ModelClass` (nom, superclasse par nom, variables d'instance propres, variables de classe = Associations nom -> texte initial, `methodsFor: côtéClasse`, unité), `ModelMethod` (sélecteur, source, côté, unité). Miroirs : `ModelClassMirror` (`compile:ifFail:` vérifie la méthode contre le modèle (étape 3, ci-dessous) ; la méthode garde l'unité de celle qu'elle remplace ; `fileOutString` même forme que `Behavior>>fileOutString`), `ModelMethodMirror` (`unit`, `sendsSelector:` = approximation sur le texte). Prims 181 `ModelEnvironment class>>primParse:` (éléments de premier niveau en objets, sans rien exécuter ; le parser garde alors le texte des `Eval`/instructions et des valeurs initiales des variables de classe : `parse-keep-source`) et 182 `primParseMethod:` (`#(sélecteur source)` ou `#(#error ligne message)`). Browser : Ctrl-S sur une définition (`Super subclass: Nom [ … ]`, sans méthodes) la crée ou la modifie dans un modèle (`acceptDefinition:` → `defineInModel:` ; valeur initiale seulement pour les nouvelles variables de classe) ou dans le système vivant (`defineLive:`, Deployer, étape 6) ; menu « Nouvelle méthode », « Nouvelle classe » (modèle), « Copie du système (modèle) » (vivant). Test : `tests/stl/93-model.st`.
- Vérification contre un modèle (étape 3) : mode `cg-check` du générateur (`check-method! m ivars cvars globals`, `70-codegen.lisp`) : les noms sont résolus par des tableaux de String (variables d'instance héritées comprises, variables de classe visibles = classe et superclasses (les deux côtés), globales connues) au lieu des classes et globales vivantes ; le code est jeté, rien n'est créé ni installé ; une majuscule inconnue → `cg-warnings` (le système vivant la déclarerait globale nil), une minuscule inconnue → erreur « undefined variable nom » (le nom figure aussi dans le message du système vivant). Prim 183 `ModelClassMirror class>>primCheck:ivars:classVars:globals:` → `#(#ok sélecteur source avertissements)` ou `#(#error ligne message)`. `ModelClassMirror>>check:` / `check:ivars:classVars:globals:`, `visibleClassVarNames` ; `ModelEnvironment>>globalNames` (classes du modèle + `nonClassGlobalNames` de la base, calculées une fois ; `fromLive` a le système vivant pour base) ; `MethodMirror>>warnings` (vide pour le vivant, gardés par `ModelMethod`). `ModelEnvironment>>verify` : toutes les méthodes des classes non importées → Associations miroir -> 'erreur ligne N : …' / 'attention : Foo inconnu', triées (copie complète du système : ≈ 3 s, aucun problème). Browser : message « Compilé : … (attention : X inconnu) », menu « Vérifier le modèle » (calcul par ToolJob ; `problemList` = MethodList avec notes : `MethodList openIn:title:methods:notes:`). Test : `tests/stl/94-check.st`.
- Différences (`st/kernel/93-modeldiff.st`, étape 4) : `ChangeList from: ancien to: nouveau` (par le protocole des miroirs : `methodSourcesDo:`, `sourceOf:ifAbsent:`, `includesSelector:` ; côté vivant `Behavior>>ownMethodAt:` = prim 184, recherche hachée) → `Change` (`kind` `#addClass #removeClass #changeDefinition #addMethod #changeMethod #removeMethod`, `label` `+ classe Foo`, `~ Foo>>bar`, `- Foo class>>x`…, `gnuText`, `displayText` = différence ligne à ligne `LineDiff old:new:` (retraits avant ajouts, plus longue sous-suite commune, au-delà de 40 000 cases tout l'ancien puis tout le nouveau)). Retraits seulement si `nouveau isComplete` (`Environment>>isComplete` : vrai pour le vivant et `fromLive`, faux pour un modèle de fichiers) ; définitions des classes importées ignorées ; définition comparée : superclasse, variables d'instance propres (ordre), variables de classe (ensemble). Ordre applicable : nouvelles classes et définitions (hiérarchie), méthodes (classe, côté, sélecteur), retraits de méthodes, retraits de classes (sous-classes d'abord). `ChangeList>>gnuText` = uniquement des commandes `Changes` (`Change>>command` ; l'affichage reste du code : source, différence, classe complète ; `codeText` = ancienne forme). `ChangesTool openIn:changes:title:` (liste | texte ; menu « Tout le changeset », « Enregistrer le changeset… » ; `saveTo:`). Browser sur un modèle : menu « Différences avec le système vivant » (ToolJob ; `changesTool`). Copie complète comparée : ≈ 1,7 s (2,6 s la première fois : méthodes du modèle construites). Test : `tests/stl/95-diff.st`.
- Bootstrap (`st/kernel/93-modelboot.st`, étape 5) : `ModelEnvironment>>writeTo: répertoire` (un fichier par unité, dans l'ordre ; unité non modifiée = texte d'origine recopié tel quel (commentaires gardés) ; unité modifiée (`touchUnit:` par compile/remove/defineClass/removeClassNamed:, jamais pendant le chargement ; `isUnitDirty:`) régénérée : définitions avec les méthodes de l'unité, `Foo extend [ ]` (avec ses `Foo class >> sel`), Eval et instructions dans l'ordre, méthodes dans l'ordre de chargement (`ModelMethod>>order`), commentaires hors méthodes perdus ; nouvelles classes (ordre de la hiérarchie) et méthodes sans place → `zz-model.st`). `ModelEnvironment fromDirectory:` (fichiers *.st triés), `ModelEnvironment kernel` (répertoire `KernelDirectory`). `Bootstrap on: modèle` : `directory:`, `tests:`, `run` (écrit le modèle et `tests/bootstrap-smoke.st`, lance `StExecutable --kernel répertoire smoke tests…` par `run command:args:`, processus séparé : le système courant n'est pas touché) → `ProcessResult` ; `succeeded`, `status`, `output`, `report`. CLI `st --kernel DIR` (noyau DIR/*.st) ; après le noyau, globales `StExecutable` (chemin du programme) et `KernelDirectory`. Browser sur un modèle : « Bootstrap (écrire et essayer)… » (invite du répertoire, ToolJob, compte rendu dans une fenêtre ; `lastBootstrap`). Noyau réel : modèle ≈ 2 s, écriture + démarrage ≈ 4,5 s ; un modèle non modifié redonne les fichiers à l'octet près. Tests : `tests/stl/96-bootstrap.st` (MemFs, `echo` à la place de `st`), `tests/bootstrap.rs` (binaire `st`, vrai système de fichiers dans un répertoire temporaire : aller-retour du noyau, noyau cassé signalé sans toucher au système appelant).
- Déploiement à chaud (`st/kernel/93-modelpush.st`, étape 6) : `Deployer new` — `defineClass: nom superclass: nomSuper instVarNames: noms classVars: {nom -> texteInitial…}` (crée la classe ; ou variables de classe seules : vérification puis recompilation de la hiérarchie ; ou changement de forme : `reshape:…`), `removeClass:` (pas de sous-classes, pas du runtime : globale retirée par la prim 188 `Smalltalk primRemoveKey:` / `removeKey:` / `removeClassNamed:` ; instances et méthodes qui la nomment gardent la classe), `compile:in:`, `applyChangeList:` (= `ChangeList>>applyToLive` : chaque méthode ajoutée/modifiée vérifiée d'abord contre la forme cible de sa classe (`checkMethodsOf:`), puis application dans l'ordre sous `withoutInterrupts:` ; en cas d'échec, méthodes et classes créées sont défaites ; le changement de forme n'est pas réversible, d'où les vérifications), `log`. Vérifications d'un changement de forme ou de variables de classe : `runtimeClassNames` (classes créées par l'amorçage Lisp + Process Semaphore Message Screen Rect : forme refusée, bootstrap), boucle de superclasses, format (pointeurs), toutes les méthodes des deux côtés de la hiérarchie vérifiées contre la nouvelle forme (`check:newNames:changed:classVars:super:` ; une variable de classe retirée encore utilisée est une erreur, pas un avertissement ; les méthodes que le changeset remplace sont vérifiées avec leur nouvelle source : `pending`), méthodes actives dans un processus (`activeFramesIn:`, contextes de tous les processus : prim 190 `Process allProcesses`, `frameContext`), mémoire. Migration : prim 186 `Behavior class>>primReshape: specs` (`#(classe noms carte superclasse-ou-nil)` ; collecte, instances recopiées dans la nouvelle forme, champs par nom, partie indexable, même identité de hachage (oid), anciens objets marqués remplacés (bit 5 de la méta, `mark-replaced!`, `gc-forward` suit le remplaçant), nouvelles formes installées (`cls-ivars`, `cls-fixed`, superclasse de la classe et de sa métaclasse), collecte ; -1 si la mémoire manque, rien n'est changé) puis recompilation (`primCompile:`, sans journal). `becomeForward:` : prim 187 `Array>>primBecomeForward:` / `Object>>becomeForward:` (`become-forward!` ; pas de SmallInteger, nil, booléen ni classe ; le remplaçant reprend le hachage d'identité de l'objet remplacé). Autres prims : 185 `primClassVariables:`, 189 `allInstances`, 190 `primAllProcesses`. Bibliothèque standard : `hash-remove!` ; Lisp : `global-remove!` (la dernière globale prend la place). Journal (`ChangeLog`) : commandes `Changes` (voir Changesets en commandes). Bureau : ChangesTool « Appliquer au système vivant… » (confirmation ; journal ou refus dans le panneau), Browser « Nouvelle classe » et « Supprimer la classe… » (vivant et modèle). Limites : un BlockClosure déjà créé par une ancienne méthode garde les anciens indices ; les classes du runtime passent par un bootstrap. Tests : `tests/stl/97-deploy.st`, `98-deploy-ui.st`, `tests/st/97-reshape.lisp` (heap-verify après migration et becomeForward).

- Changesets en commandes (`st/kernel/93-modeltext.st`) : un changeset (`ChangeList>>gnuText`) et le journal (`ChangeLog`, `Deployer`) ne contiennent que des commandes `Eval [ Changes … ]` à arguments littéraux : `Changes defineClass: 'Foo' superclass: 'Object' instVarNames: #('a') classVars: {'N' -> '0'}` (texte de la valeur initiale, nil = nil ; une variable existante garde sa valeur), `compile: 'source' in: 'Foo'` (côté classe : `'Foo class'`), `removeSelector: #m from: 'Foo'`, `removeClass: 'Foo'`. Classes nommées par des chaînes, résolues à l'application. Cible : système vivant (chaque commande passe par le `Deployer` : vérifications, changement de forme, suppression) ou modèle (`Changes target:` / `on:do:`). Texte : `literal:` (apostrophes doublées), `symbolLiteral:`, `namesLiteral:`, `classVarsLiteral:`, `defineCommand:…`, `compileCommand:in:`, `removeSelectorCommand:from:`, `removeClassCommand:`, `defineCommandFor:` (classe vivante). Relecture sans exécution : prim 200 `Changes class>>primParseCommands:` (chaque élément doit être un `Eval` d'un seul envoi à `Changes` dont les arguments sont des littéraux, des tableaux `{a -> b. …}` de littéraux ou nil/true/false ; sinon `#(#error ligne message)`) → `ChangeList fromCommands: texte` (liste de commandes : `isCommandList`, `Change fromCommand:`, genres `#defineClass #compile #removeMethod #removeClass`, `commandArray`) ; `applyCommands` (dans l'ordre, arrêt à la première erreur : `DeployError` avec le nombre de commandes appliquées avant ; `Change>>applyCommand` aiguille sur les quatre sélecteurs). `ChangesTool openIn:file:` (changeset enregistré ; « Appliquer au système vivant… » vaut aussi pour une liste relue), Browser vivant : « Ouvrir un changeset… ». Un ancien journal en code GNU direct reste rejouable (le chargeur le comprend). Test : `tests/stl/94-commands.st`.

### Historique des classes et migrations entre formes (plan du 2026-12-06)
Plan en 8 étapes : (0) modèle ; (1) enregistrement dans une base objet (`~/.st_history`, partagée
entre processus `st`) et branchement sur les compilations ; (2) migrations déclarées
(`ShapeMigration`, formes désignées par leurs champs) ; (3) base objet : chaîne de migrations au
décodage d'une forme dépassée ; (4) registre, Wire, vats, conteneurs : migrer au lieu de refuser
(« shape mismatch »), description de la forme demandée sur le lien ; (5) versions du code, différences,
retour arrière par le Deployer ; (6) outils (volet « Versions » du Browser, commande shell) ; (7) docs.
Décisions : versions adressées par leur contenu (pas de numéro), lignée **par session** (un lancement
de la VM = une session ; l'image n'est qu'un cache du démarrage, l'état de l'utilisateur vient du
journal des changements rejoué), le décodage des données ne dépend jamais de l'historique global
(chaque base objet garde ses formes ; les migrations sont dans le code de l'image qui lit), pas de
classes anciennes vivantes dans l'image, aucune primitive.
- Étape 0, modèle (`st/kernel/89-classhistory.st`, catégorie Code-Changements) : `ImageSession`
  (identifiant de 128 bits par `Crypto randomHex:`, repli horloge et hachages sans Crypto ; créée à
  la première demande, `ImageSession current`, jamais par le chargement du noyau, sinon l'image
  l'emporterait ; `parentId`/`parentSeq` : session dont elle reprend l'histoire jusqu'à un point ;
  nom d'après la date, renommable). `ClassVersion of: aClass session:` (clé = `classHash`, plus
  `shapeHash`, `behaviorHash`, format, tous les champs, superclasse, définition, source complet).
  `ClassHistory` : versions par clé, journal d'événements « dans la session S, la classe N est passée
  à la version K » (`seq` croissant) ; `record:` (`record:session:`) n'ajoute un événement que si la
  version diffère de la dernière de la lignée ; `lineageOf:in:` = lignée de la parente jusqu'à
  `parentSeq` puis les événements de la session (deux sessions = deux branches ; une version reprise
  réapparaît : retour arrière) ; `headOf:in:`, `previousOf:in:`, `versionsOf:` (toutes sessions),
  `childOf:` (session fille). Test `tests/stl/89-classhistory.st` (session absente après le noyau,
  identifiant, versions et retour arrière, changement de forme, branches, deux classes sans rapport
  sous le même nom).
- Étape 1, rangement et crochets (`89-classhistory.st`) : `ClassHistory` passe par quelques accès
  (`versionAt:`, `storeVersion:`, `eventsNamed:` — événements par nom de classe —, `storeEvent:…`,
  `sessionAt:`, `storeSession:`, `lastSeq`) ; `PersistentClassHistory` les range dans une base objet
  (racine `#classVersions`, `#classEvents` : nom → `PersistentList`, `#classSessions`,
  `#classLastSession` : journal des changements → dernière session, `#classNextSeq`), tout ce qui
  sort est recopié ; `registerSession:changes:` rattache la session d'un lancement à la dernière qui a
  écrit le même journal des changements, jusqu'au dernier événement d'alors (un second lancement
  pendant que le premier tourne en hérite jusque-là : c'est ce que rejoue son journal).
  `ClassHistoryStore` (`~/.st/history`, partagé entre processus `st`) : processus propriétaire comme
  `EvalHistory`, chaque travail dans une transaction, la session du lancement rangée une fois la
  première transaction validée ; coupé par défaut, activé par le REPL et le bureau après le rejeu du
  journal (`st-replay-changes!`, comme `ChangeLog`) ; une panne n'atteint jamais une compilation.
  Crochets dans `83-changes.st` (`compile:`, `compile:ifFail:`, `removeSelector:`, `subclass:` d'une
  classe existante, `instanceVariableNames:`) : `willChange:` note la version d'avant si la classe
  n'a rien dans la lignée (synchrone), `changed:` calcule la nouvelle version tout de suite (un
  changement suivant ne doit pas la cacher : premier essai calculé par le magasin, l'étape
  intermédiaire se perdait quand un fichier était chargé juste après) et la confie au magasin sans
  attendre. Ce que les crochets ne voient pas (fichier chargé, Deployer, Lisp) : `lineageOf:`,
  `headOf:`, `previousOf:` notent d'abord la version actuelle si elle a changé (`recordIfChanged:`).
  `session:` (tests) : les événements d'un autre lancement. Test `tests/stl/89-classhistorystore.st`
  (crochets, contenu identique sans événement, retrait, fichier chargé rattrapé, session et nom, un
  second processus rattaché à la session précédente avec sa propre branche).
- Étape 2, migrations déclarées (`st/kernel/89-classmigrate.st`) : `Foo class >> shapeMigrations`
  (défaut `#()`) rend des `ShapeMigration from: formeDeDépart to: noms do: [:old :new | …]` ; une
  forme = la liste de tous les champs des instances, hérités compris, dans l'ordre (lisible, et ce
  que gardent déjà les sérialiseurs) ; le départ peut aussi être une empreinte (32 chiffres
  hexadécimaux : celle notée par le sérialiseur) ; bloc à deux arguments ou nil. `apply:` recopie les
  champs de même nom puis appelle le bloc avec deux `ShapeRecord` (`at:`, `at:ifAbsent:`, `at:put:` —
  un champ absent de la forme est une erreur —, `includes:`, `fieldNames`). `ShapeMigrator for:
  aClass` : `pathFrom:hash:` (en largeur : le chemin le plus court ; les formes intermédiaires sont
  celles des déclarations, sans recours à l'historique ; `#()` pour la forme actuelle, nil sans
  chemin), `migrate:names:hash:` (valeurs dans l'ordre des champs actuels, nil sans chemin : le
  sérialiseur garde son rapprochement par nom), une erreur d'un bloc devient une `MigrationError`
  (`targetClass`, `migration`). Test `tests/stl/89-classmigrate.st` (forme actuelle, deux étapes sans
  le détour, symboles comme noms, départ par empreinte, pas de chemin, erreur d'un bloc, champ absent,
  déclarations refusées).
- Étape 3, base objet (`89-db.st`, `89-dbbase.st`) : une forme dépassée, une fois le lot chargé (les
  références ne sont plus des stubs), passe par `Object>>dbMigrateLoaded:migrators:` : s'il y a un
  chemin de migrations déclarées de la forme enregistrée (noms des champs gardés par la base,
  empreinte `DbClassInfo shapeHash`, désormais portée par `DbOldFields shapeHash`, avec `values`) à
  l'actuelle, ses valeurs remplacent celles rapprochées par nom (renommages de `dbRenamedFields`
  compris ; les champs transitoires restent nil), puis `dbMigrateFrom:` comme avant ; un
  `ShapeMigrator` par classe et par lot ; une `MigrationError` devient une `DbError`. L'objet n'est
  pas réécrit tant qu'on ne le modifie pas (l'état enregistré est pris après la migration) :
  une base partagée par deux images ne bascule pas d'elle-même vers la forme de l'une ; `upgrade`
  (existant, étape 12 de la base objet) réécrit tout. Pour un départ par empreinte, celle d'une forme
  de la base est `Foo dbShapeHash` du temps de cette forme. Test `tests/stl/89-classmigrate-db.st`
  (trois formes, deux étapes, départ par empreinte et `dbMigrateFrom:` ensuite, lu sans être
  réécrit, réécrit quand on le modifie, une autre image sans migration, erreur, `upgrade`).
- Étape 4, registre de données (et donc Wire, vats, conteneurs, qui passent par lui ;
  `82-datareg.st`) : le graphe a un cinquième élément, les descriptions `{'Classe'. {noms des champs
  déclarés}. …}`, pour les mêmes classes que les formes (une fois par canal ordonné, comme elles).
  Quand l'empreinte d'une classe diffère, le décodeur cherche un chemin de migrations
  (`ShapeMigrator for: classe target: champsDéclarés`, nouveau constructeur : la forme du registre
  est la liste des champs déclarés) de la liste décrite par le producteur vers sa déclaration ; s'il
  y en a un (non vide : mêmes champs et types différents restent refusés, sinon un changement de type
  passerait en silence), les valeurs sont décodées sans type (`decodeGeneric:` : valeurs simples,
  références aux objets du graphe, tableaux ; mêmes plafonds), migrées, puis vérifiées par les types
  du consommateur (`DataType>>checkValue:with:` : la vérification du décodage pour les types simples,
  `DataObject` : classe acceptée, `DataArray` élément par élément, `DataUnion`, `DataOptional`) ; une
  `MigrationError` devient une `DataError`. Sans chemin, ou sans descriptions (graphe à quatre
  éléments), le refus « shape mismatch » reste. Sur un canal, la migration vaut pour les graphes
  suivants (`verified` garde `{empreinte. noms}`). Descriptions bornées (1024 champs, 256 octets par
  nom). Coût : les noms des champs une fois par classe et par graphe (un instantané de la discussion
  passe de 130 à 213 octets) ; attendus mis à jour (`60-datareg`, `60-datareg-shapes`,
  `82-chat-snapshot`). Test `tests/stl/89-classmigrate-reg.st` (descriptions, annonce unique sur un
  canal, refus sans migration, migration avec références croisées, bornes des types du
  consommateur, erreur de migration, graphe sans descriptions, canal, descriptions forgées, valeur
  forgée, 400 graphes altérés au hasard : jamais d'autre erreur qu'une `DataError`).
- Étape 5, versions du code (`94-classversions.st`) : `ClassVersion>>diffFrom:` (ligne à ligne,
  `LineDiff`, sur le texte complet), `diffFromLive`, `isLive` (empreinte de la classe vivante =
  clé), `changesToRestore` (ChangeList du système vivant vers un modèle chargé du source de la
  version, plus le retrait des méthodes que la version n'a pas, des deux côtés : un modèle partiel ne
  donne pas les retraits), `restore` (le Deployer : vérifié avant, tout ou rien, instances migrées
  par nom ; DeployError sinon, rien n'a changé). `ClassHistoryStore>>restore:to:` (clé d'une version
  de la classe), `restorePrevious:`, `lastDiffOf:` ; le retour est noté comme **un** événement (la
  version d'avant, puis celle obtenue) : les crochets sont muets pendant le retour
  (`ClassHistoryStore muteDuring:`, par processus), sinon les étapes du Deployer (définition puis
  méthodes) entraient dans la lignée et « revenir à la précédente » ramenait à un état
  intermédiaire. Deux défauts trouvés en chemin : le Deployer échouait (« no method bar ») sur le
  retrait d'une méthode qu'un changement de forme du même changeset avait déjà laissée tomber (elle
  est sautée par `recompile:sources:` puisque le changeset la retire) : le retrait d'une méthode
  absente ne fait plus rien ; et les deux parseurs (`source-slice`, `StParser>>sliceFrom:to:`)
  ramenaient une méthode `Foo class >> sel [` à la colonne du sélecteur, si bien que son source
  relu d'un texte complet perdait toute son indentation (empreinte du code différente après un
  aller-retour fileOut / chargement, donc aussi pour `syncClasses:`) : la marge est maintenant
  l'indentation de la ligne. Test `tests/stl/94-classversions.st` (différences, changeset du retour,
  retour avec changement de forme et méthodes des deux côtés, instance migrée, lignée, retour à la
  précédente, déjà à jour, refus, source des méthodes de classe) ; deux compilateurs, JIT, GC
  vérifié.
- Étape 6, outils (`94-classversions.st`, `94-browser.st`) : volet **Versions** du Browser (menu
  Affichage, Alt-V ; pas de bouton dans la barre, déjà pleine à 80 colonnes) : lignée de la classe
  choisie, la plus récente d'abord, `▸` = la classe vivante, `F` / `C` = forme / code changés par
  rapport à la version d'avant (`ClassVersion>>changeFrom:` : la clé compte pour le code des deux
  côtés, `behaviorHash` ne couvrant que les instances), puis les migrations que la classe déclare ;
  relu au dessin quand la classe ou son empreinte change ; Entrée ou « Différence avec la classe » :
  ce qu'un retour changerait ; « Revenir à cette version… » (confirmation, Deployer, refus affiché).
  Système vivant seulement ; « historique des classes coupé » sinon. Commande des shells `history`
  (`HistoryCommand`, résultat `ClassHistoryReport`) : `class:`, `diff:`, `diff:to:` et
  `restore:to:` (préfixe de clé d'au moins 4 caractères, sans ambiguïté :
  `ClassHistoryStore>>versionOf:prefix:`), `previous:`, `migrations:`, `sessions`.
  Tests `tests/stl/94-classversions-tools.st` (volet, différence, retour, commande, refus) ;
  attendu du menu Affichage mis à jour (`69-browser-nav`). Deux tests rendus robustes, sans défaut
  du code : `81-weak` (l'objet enregistré pouvait rester dans une case d'un cadre réutilisé de la
  traduction du JIT selon le moment où une méthode du noyau devient chaude ; le même chemin repassé
  avec un autre objet l'écrase, vérifié : sans JIT ou avec une génération jeune plus petite le test
  passait) ; `tui.rs workspace_defines_a_class_and_a_method` (sans marge depuis l'étape 1 : le
  premier Entrée n'est traité qu'à 28,9 s virtuelles même sans l'historique, qui ajoute ≈ 2 s ;
  Ctrl-Q à 45 s pour ce test, `desktop_quit_at`).
- Étape 7, documentation : guide `docs/history.md` (empreintes et versions, sessions et lignée,
  historique de l'utilisateur, différences et retour, migrations et leur emploi par la base objet
  et le registre, outils) ; page du tutoriel du système `#classHistory` (« Class history and shape
  migrations », `99-ztutorials5-system.st`, classe d'exemple `TutorialPerson` à deux anciennes
  formes ; exemples sans effet de bord : migration, historique en mémoire ; exécutés par
  `tests/sunit/tutorial.st`) ; AGENTS.md : ligne du tableau, guide, règle des crochets
  (`muteDuring:`). Plan terminé (0-7).
