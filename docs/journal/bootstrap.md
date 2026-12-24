# Bootstrap souple et images pilotées en Smalltalk (épique #203)

Plan et suivi de l'épique #203 : choisir ce qu'une image contient, la décrire par une recette, la construire dans une VM enfant, la dériver d'une autre, à l'octet près. Étapes #204 à #212.

L'énoncé de l'épique date d'avant l'épique #299. Depuis, la genèse n'est plus du Lisp : elle est dans les modules du runtime en Smalltalk système (`SysRtKernel`, `st/kernel/99-xsystemzruntime.st`). Le noyau est chargé depuis son objet compilé (`st/boot/kernel.stobj`), et seuls les fichiers changés sont recompilés au démarrage (`StLoader`).

## Étape 0 : mesures et inventaire (#204)

Mesures sur master (d87c3ba), machine chargée (charge moyenne 3 à 5) : les temps absolus varient de ±30 % d'un lancement à l'autre, les rapports sont stables. Inventaire calculé dans le système par les unités du noyau (`KernelUnit`, éléments lus par `ModelEnvironment primParse:` sans rien exécuter), puis réduit hors du système.

### Phases du démarrage

| phase | temps | mesure |
|---|---:|---|
| démarrage sur l'image | 0,23 s | `st` avec l'image en place |
| genèse, lien du runtime, objet du noyau | ≈ 2 s | `st --kernel` d'un seul fichier (l'objet entier est chargé, voir plus bas) |
| démarrage sans image | 3,9 à 5,3 s | `st --no-image` : objet du noyau, `Eval` du noyau, recompilation des fichiers changés (aucun ici) |
| préchauffage de l'image du binaire | ≈ 2,8 s | premier lancement avec et sans `ST_NO_WARMUP=1` (`Platform class>>warmUpBinaryImage` : caches du rendu natif) |
| écriture de l'image | ≈ 0,2 s | premier lancement sans préchauffage moins `--no-image` ; image de 53,5 Mo |

Le préchauffage coûte plus que tout le reste du démarrage sans image. Une recette sans IHM native en ferait l'économie.

### Taille

234 unités, 19 555 méthodes, 5,9 Mo de sources. Les plus grosses : `99-xsystemzruntime.st` (942 Ko, les modules du runtime en texte), `84-typesverify.st` (109 Ko), `92-widgets.st` (107 Ko), `84-typeszfacts.st` (91 Ko), `93-desktop.st` (85 Ko), `85-optimizer.st` (84 Ko).

### Graphe des dépendances

- **Au chargement** : superclasse d'une classe définie, classe étendue (`Foo extend [ ]`), noms des `Eval [ ]`, des instructions isolées et des valeurs initiales des variables de classe. Il y a 387 arêtes entre unités, **aucune vers une unité chargée après**, et **aucun cycle**. Un ordre topologique existe donc, et l'ordre des numéros en est un.
- **Requis déclarés** (`"requires: …"`, noms libres des méthodes compris) : 1 782 arêtes, 10 composantes cycliques. La plus grande compte 89 unités : le noyau réflexif, le compilateur, les types, le code, les conteneurs et le bureau s'appellent les uns les autres par leurs méthodes. Les autres cycles sont petits : le noyau de base (`30-number` à `90-terminal`, 6 unités), les plans et l'agenda (6), et des paires. Ces cycles ne gênent pas le chargement, car une méthode ne cherche un nom qu'à l'exécution. Ils gênent le **choix** : retirer une unité d'un cycle casse les autres à l'exécution.
- **Noms hors des unités** (créés par la genèse ou par la CLI) : les 29 classes faites par `om-init!` (`Object`, `Behavior`, `SmallInteger`, `Context`…), `Smalltalk`, `Transcript`, `Processor`, `DelayQueue`, `InputSemaphore`, `InterruptHandlers`, `RetryToken`, et `StExecutable` et `KernelDirectory` (posés par `st` après le noyau).
- **Extensions** : 373 `extend` d'une classe d'une autre unité, dans 133 unités. C'est la forme la plus fréquente de dépendance au chargement.
- **Unités que rien ne requiert** (50, candidates optionnelles) : tutoriels, galerie, assistant, outils (`95-profiletool`, `99-nodetool`, `99-domaintool`, `99-multicoretool`, `99-optimizertool`, `99-xunittool`), exports (`99-deckexport`, `99-outlinexport`), serveur et outil de discussion, base objet en serveur (`89-dbstoneha`, `89-dbweb`, `89-dbquery`, `89-dbgc`, `89-dbcode`), `88-ffi`, `88-open`, `86-trash`, `87-alias`, `97-textcmds`, `99-zfuzz`, `99-zzwarmup`, les déclarations de types (`84-typesprims`, `84-typeskernelfacts`, `99-xtypesextracted`). `50-string.st` n'y est que parce qu'elle n'ajoute que des extensions.

### Dépendances cachées

Recherches par un nom écrit dans le source, invisibles aux `requires:` :

| unité | nom | genre |
|---|---|---|
| `80-exception.st` | `VmWorld`, `Debugger` | facultatif (`ifAbsent:`) : sans débogueur, erreur au Transcript |
| `82-classhash.st` | `Crypto` | facultatif : `Sha256` en Smalltalk sinon |
| `88-open.st` | `NativeOpener` | facultatif |
| `88-platform.st`, `93-model.st`, `93-modelboot.st` | `StExecutable`, `KernelDirectory` | posés par la CLI |
| `89-db.st` | `Composite` | facultatif |
| `94-tools.st` | `Debugger`, `ProfileViewer` | **obligatoire** pour `Debugger` (`Smalltalk at: #Debugger`) |
| `94-shelltool.st` | `FileText`, `FileTextViewer` | **obligatoire** pour `FileTextViewer` |
| `95-profiletool.st` | `ProfileViewerProgram` | facultatif |
| `96-shellactions.st` | `FileHyperlinks`, `UriSafeBytes` | facultatif |
| `99-outlinesandbox.st` | `ExtensionFiles` | facultatif |
| `99-worldtool.st` | `WorldToolValues`, `SystemOrganization` | dans une VM enfant |

Les autres `Smalltalk at:` (une soixantaine) cherchent un nom calculé (classes d'une base objet, d'un changement, d'une requête) : ce ne sont pas des dépendances du noyau. Les `Smalltalk at: 'ls' put:` des commandes du shell (`85-files`, `86-files2`, `88-jobs`, `89-grep`…) sont des définitions.

### Noms que le runtime cherche lui-même

Par `global-find` dans les modules du runtime :

| nom | où | s'il manque |
|---|---|---|
| `StLoader` | `SysRtWorld`, `SysRtCli` (chargement des fichiers, `evaluate:`, rechargement du noyau, VM enfants) | « no Smalltalk compiler in this kernel: the file cannot be compiled » ; une VM enfant n'a pas de compilateur |
| `StCompiler` | `SysRtWorld` (évaluation dans une VM enfant : `compileDoItOrError:in:`), `SysRtCli class >> stCliMain` (`recompileKernel` sous `--bootstrap smalltalk`) | évaluation refusée faute de compilateur ; sous `--bootstrap smalltalk`, même défaut que `Platform` |
| `StScanner` | `SysRtReflect class >> smalltalkCompilerReady` | compilateur Smalltalk réputé absent |
| `SystemOrganization` | `SysRtWorld class >> stKernelLoaded` (classes notées pendant le chargement) | rien n'est noté |
| `Processor` | `SysRtSched class >> schedIdleProc` | pas de processus d'attente |
| `Optimizer` | `SysRtInterp class >> optStart:` | optimiseur adaptatif coupé |
| `ImageLoader` | `SysRtImage class >> imageStart:` | une image préservée ne démarre pas |
| `Composite` | `SysRtKernel class >> composite` | aplatissement des composites au chargement |
| `Platform` | `SysRtCli class >> stCliMain` : `warmUpBinaryImage` quand une image est écrite | non vérifié : `global-find` rend 0 et l'envoi part de la case lue à l'adresse 0 |

Il cherche aussi des sélecteurs par leur nom : `recompileKernel`, `warmUpBinaryImage`, `startFromRuntime:`, `load:`, `evaluate:`.

### Noyau réduit : l'objet du noyau est tout ou rien

`st --kernel DIR` avec un seul fichier échoue (« field days of Date has no declared type »). `SysRtKernel class >> load:` (`kernel-object-load!`) charge **tous** les éléments de `kernel.stobj`, puis fait recompiler les sources données qui diffèrent. Il ne retire rien de ce que l'objet contient en plus. Un noyau réduit reçoit donc des classes dont les déclarations (types, registre) sont dans des fichiers absents. **À corriger à l'étape 1** : charger de l'objet seulement les unités choisies, dans l'ordre calculé.

### Premier découpage en paquets

En prenant la première partie de la catégorie de chaque unité (`SystemOrganizer class >> kernelUnits`) : 26 groupes. Les plus gros sont Bureau (34 unités), Noyau (24), Base objet (16), Compilateur (15), Système (14). 18 unités n'ont pas d'entrée dans la table : `82-ports`, `88-ffi`, `88-rpc*`, `89-views`, `93-remoteapp`, `93-shared*`, `94-types{contracts,refactor,speculation}`, `97-textcmds`, `99-multicoretool`, `99-runtime{invariants,update}`, `99-sharedsession`, `99-vattool`, `99-xkernelobject`. La table nomme encore `99-lisp` (`99-lisp.st` et `99-lispprobes.st`, groupe « Lisp »).

Découpé ainsi, le graphe des paquets au chargement a un cycle. Presque toutes ses arêtes viennent des **outils** rangés avec leur fonctionnalité :
- `99-optimizertool`, `99-xsystemztools` (Compilateur), `93-modeldiff` (Code), `99-worldtool`, `99-domaintool` (Conteneurs), `99-dbtool` (Base objet), `96-filetext` (Texte) et `99-xunittool` (Tests) sous-classent `Application` (`93-desktopapps`) ;
- `94-typestools` étend `Browser`, `Inspector`, `Workspace` et `MethodList`, et `94-classversions` étend `Browser`.

Découpage proposé pour l'étape 1 : chaque fonctionnalité en deux paquets, son cœur et ses outils (`…-outils`, qui requiert `Bureau`). Le Noyau ne dépend d'aucun autre paquet au chargement. Les paquets de base (Noyau, Données, Réseau, Terminal, Langages) n'ont d'arêtes que vers le Noyau, ou vers Texte pour Langages.

### Pour l'étape 1

- Ordre : le tri topologique des dépendances au chargement suffit (aucun cycle). Les numéros départagent.
- Choix : un paquet doit apporter avec lui les unités de sa composante cyclique des requis, ou les cycles doivent être cassés. La composante de 89 unités est le gros du travail.
- Dépendances cachées obligatoires à déclarer : `Debugger` (`94-tools`), `FileTextViewer` (`94-shelltool`).
- Table des catégories : y mettre les 18 unités sans entrée et retirer `99-lisp`.
- Objet du noyau chargé par unité choisie.

## Étape 1a : paquets du noyau et ordre calculé (#205)

- **Manifeste** `st/packages.st`, embarqué comme ressource (`packages.st`, op `RESOURCE` ; `build.rs`). C'est un tableau littéral `#(nom description #(requis…) #(unités…))` par paquet, lu par `KernelPackages fromSource:` (`st/kernel/82-unitspackages.st`). Le parser l'analyse, et seul un tableau littéral de la forme attendue est accepté : aucun code n'est évalué. Le texte est limité à 1 Mo ; un paquet en double ou mal formé lève `KernelPackageError`.
- **42 paquets**. Le découpage de l'étape 0 a été repris : chaque fonctionnalité a son cœur et ses outils (`X-outils`). Deux déplacements cassent les deux derniers cycles : `84-regex` va dans Langages (la grammaire des expressions régulières est une grammaire), et les tutoriels, l'assistant et la galerie ont leur paquet `Tutoriels` (ils emploient `Workspace` et `Profiler`). Les requis d'un paquet sont ceux du chargement, et leur graphe est sans cycle.
- **Ordre calculé** (`KernelPackages loadOrderOf:`) : tri topologique des dépendances au chargement de chaque unité (`KernelUnit>>loadNames` : superclasses, classes étendues, noms des `Eval`, des instructions isolées et des valeurs initiales), en prenant d'abord la plus petite par son nom. Il redonne exactement l'ordre des fichiers, donc la même image. Il n'est pas encore employé par le chargeur (étape 1b).
- **Dépendance cachée** : `ToolEval class >> debug:` nomme `Debugger` directement, au lieu de `Smalltalk at: #Debugger` (même paquet Outils ; une méthode ne cherche un nom qu'à l'exécution). `FileTextViewer` reste cherché par son nom, et seulement quand `FileText` existe : le paquet `Texte-outils` est facultatif pour Outils.
- La table des catégories (`SystemOrganizer class >> kernelUnits`) n'est pas changée : y mettre les 18 unités sans entrée changerait la catégorie de leurs classes, et avec elle les planchers de couverture des types.

Tests (`tests/sunit/kernelpackages.st`, 9) : chaque unité dans exactement un paquet ; requis connus et sans cycle ; ce que chaque unité demande au chargement vient de son paquet ou d'un paquet qu'il requiert ; ordre calculé égal à l'ordre des fichiers ; ordre d'unités d'essai inversé par une superclasse ; lecture d'un manifeste ; refus du code, des formes fausses, d'un texte trop grand ; cycle trouvé.

## Étape 1b : noyau réduit par `--kernel` (#205)

L'objet du noyau était tout ou rien (étape 0) : `st --kernel DIR` chargeait tous ses éléments, puis faisait recompiler les fichiers donnés qui différaient. Les VM enfants neuves avaient déjà le bon mode, `kernel-object-only` (un fichier de l'objet absent des sources notées est sauté : ni classes, ni méthodes, ni `Eval`). La CLI le pose maintenant aussi pour `--kernel`, par un 13ᵉ réglage de l'élément de démarrage 0 (`src/bin/st.rs`, lu par `SysRtCli class >> stCliMain`). Un répertoire complet ne change pas : rien n'y manque. Un répertoire réduit ne reçoit que ses unités.

Mesure : la clôture du paquet Compilateur (Compilateur, Langages, Noyau) compte 47 unités sur 235, et démarre en 2,15 s.

Test : `tests/bootstrap.rs`, `a_reduced_kernel_from_a_package_boots`. Le système donne la liste des unités du paquet Compilateur et de ses requis (`KernelPackages`), le test les copie dans un répertoire, puis `st --kernel` y exécute un programme (arithmétique, collections, et `Desktop` absent). Le paquet Noyau seul se charge, mais ne peut pas compiler un fichier (« no Smalltalk compiler in this kernel ») : pour exécuter du code, une recette doit comprendre Compilateur.

## Étape 2 : recettes d'image (#206)

- **`ImageRecipe`** (`st/kernel/82-unitsrecipe.st`) : un tableau littéral de paires clé valeur, lu par le parser sans rien exécuter, avec des clés connues et des valeurs bornées ; sinon `ImageRecipeError`. Les clés : `name`, `version`, `description`, `author`, `packages` (noms de paquets, ou `#(#all)`), `files` (chargés après le noyau, relatifs à la recette), `heap`, `heapMax`, `jitThreshold`, `optThreshold`, `steps` et `entry` (`#repl`, `#desktop`, `#script`, `#service`).
  - `steps` réunit les étapes facultatives `#recompileKernel`, `#worldTemplate` et `#warmUp`, toujours remises dans l'ordre du démarrage. Les sources sont toujours notées dans les classes (`absorbLoaded`) : ce n'est pas une étape.
  - Le choix du compilateur annoncé par l'issue n'a plus lieu d'être : il n'y a plus de compilateur Lisp. La clé du modèle des conteneurs est devenue l'étape `#worldTemplate`.
  - L'écriture canonique (`recipeString`, `recipeLine` sur une ligne) se relit en une recette égale.
- **Trois recettes livrées**, ressources embarquées `recipes/NOM.st` (`st/recipes/`) :
  - `bureau` : tout le noyau, modèle des conteneurs et caches de l'écran ; c'est l'image d'aujourd'hui ;
  - `serveur` : Distribution, Base objet, Vats, Réseau et Shell, avec leurs requis (10 paquets), et le modèle des conteneurs ;
  - `minimale` : Compilateur et ses requis, soit 47 unités, avec un tas de 16 Mo.
- **`st --recipe NOM|FICHIER`**. La CLI demande d'abord à `st` lui-même, démarré sur l'image d'aujourd'hui, le plan de la recette (`ImageRecipe>>bootPlan` : une ligne par réglage et par unité). La lecture et le calcul des unités restent ainsi en Smalltalk. Ensuite :
  - le noyau embarqué est réduit aux unités du plan (`kernel-object-only`, comme à l'étape 1b) ;
  - les réglages et les étapes prennent la place des options ; le point d'entrée décide de ce qui démarre sans fichier ;
  - les fichiers de la recette passent avant ceux de la ligne de commande.
- **Une image par recette.** L'empreinte comprend les unités et le texte de la recette, sauf pour `bureau`, dont l'image est le même fichier que sans recette (vérifié par le test).
- **La recette reste dans l'image.** La CLI passe son texte en dernier élément de démarrage, et `SysRtCli class >> noteRecipe:` le donne à `ImageRecipe noteBootText:` juste avant l'écriture de l'image (`ImageRecipe current`, variable partagée ; plafond `writtenClassVariables` porté à 209). Sans recette, c'est `bureau`. La recette va dans l'en-tête des images préservées (clé `recipe`, `ImageRecipe current recipeLine`), donc dans `st image info` et dans les méta-informations des snapshots (`image.recipe`).
- **Mesures** : `--recipe minimale` démarre en 0,57 s avec son image, dont ≈ 0,3 s pour le plan, et l'image se construit en 3,0 s ; `serveur` se construit en 3,9 s ; `bureau` démarre en 1,06 s avec le plan, contre 0,23 s sans recette.
- **Liaisons à nil.** Dans un noyau réduit, une méthode d'un paquet présent peut nommer une classe d'un paquet absent : sa liaison existe, à nil (`Desktop` dans `serveur`, nommé par le shell). La validation par les modèles (étape 4) les signalera.

Tests :
- `tests/sunit/imagerecipe.st` (14) : lecture, recettes livrées, unités dans l'ordre de chargement, défauts, refus, plan, ligne canonique, recette notée, en-tête ;
- `tests/bootstrap.rs`, `shipped_recipes_boot_their_images` : les trois recettes démarrent, chacune avec sa propre image (deux lancements chacune) ; `bureau` donne l'image de la commande sans option ; une recette d'un fichier charge ses fichiers ; une recette refusée est une erreur ;
- fuzz `recipe` : 90 s, 6 037 exécutions, aucun constat.

## Étape 3 : constructeur d'images dans une VM enfant (#207)

- **`RecipeBuilder on: recette [base: répertoire]`** (`st/kernel/88-imagezzbuild.st`). Le nom `ImageBuilder` était déjà pris par le constructeur d'images minimales du vérificateur. Les étapes, chacune notée dans un `RecipeBuildStep` (temps, tas de l'enfant, erreur) :
  1. paquets ;
  2. lecture des fichiers de la recette ;
  3. genèse d'une VM enfant neuve avec les seules unités de la recette (`World bootFrom:size:`, objet du noyau) ;
  4. recette notée dans l'enfant (`ImageRecipe noteBootText:`) ;
  5. étapes `recompileKernel` et `warmUp` ;
  6. fichiers de la recette (`VmWorld>>load:`) ;
  7. écriture de l'image préservée dans l'enfant (`ImageWriter snapshot contents`) ; l'évaluation est reprise tant que l'enfant est suspendu, par tranches de 10⁸ instructions ;
  8. vérification dans l'hôte (`ImageVerifier`).
  La première erreur arrête la construction et l'enfant est tué ; l'hôte continue. `writeTo:` écrit le `.stimage`, `snapshotIn:message:` l'ajoute au magasin de snapshots avec les méta-informations `recipe` et `build`.
- **Pourquoi dans l'enfant.** Dans l'hôte, `ImageWriter snapshot` échoue (« the system changed during the snapshot ») : d'autres processus travaillent. L'enfant est calme.
- **Écriture de l'image.** Le constructeur ajoute à la recette le paquet qui écrit les images, Système (`ImageWriter`), s'il y manque, et l'étape le dit (« paquets (+ Système pour écrire l'image) »). Le tas de l'enfant est d'au moins 256 Mo, sans dépasser le `heapMax` de la recette : l'image écrite y est gardée en une chaîne avant d'être copiée vers l'hôte (≈ 25 Mo pour `bureau`). `heapSize:` le réduit dans le harnais (32 Mo).
- **Ce que la construction a fait trouver** :
  - `88-image` et le compilateur système emploient `LispEnvironment`, défini dans `99-lisp`, alors rangé dans Compilateur-outils parce que son outil (`LispBrowser`) hérite d'`Application`. L'outil passe dans `99-lispbrowser.st`, et `99-lisp` va dans Compilateur ;
  - `Desktop>>statusItems` (barre du thème Monolithe, dessinée par `warmUp`) demandait l'heure murale, refusée dans une VM enfant. Repli : le 1ᵉʳ janvier 1970.
- **CLI** : `st image build RECETTE -o SORTIE`, ou `--snapshot [-m TEXTE]`, avec `[--heap OCTETS]`.
- **Mesures** (binaire réel) :
  - `bureau` : 118 s, dont 3,4 s de genèse, 1,5 s de `warmUp`, 97,5 s d'écriture dans l'enfant et 7,7 s de vérification. L'image fait 25 Mo et a les mêmes 1 154 classes que le système démarré par `st`, aucune de plus ni de moins. Pour comparer, l'image du binaire se construit en ≈ 9 s : l'écriture préservée dans l'enfant domine ;
  - `minimale` (plus Système) : 39 s, image de 7 Mo ;
  - `serveur` : image de 10 Mo, sans problème au vérificateur.
- `Bootstrap on:` reste le repli par processus (`st --kernel`).

## Étape 4 : vérification d'une recette sans construire (#208)

- **`RecipeCheck on: recette`** (`88-imagezzbuild.st`), sur les unités que le constructeur chargerait (`RecipeBuilder class >> unitsFor:in:`).
  - **Erreurs** : paquet inconnu ; fichier absent ou illisible ; fichier dont une superclasse, une classe étendue ou un nom chargé manque (`KernelUnit>>loadNames`, sur les unités et les fichiers précédents) ; erreur de compilation d'un `Eval`.
  - **Avertissements** : noms que des méthodes des unités demandent (commentaire `requires:`) et que la recette n'a pas, soit des liaisons à nil dans l'image (`Desktop` dans `serveur`) ; noms cherchés par le runtime (inventaire de l'étape 0) absents, en comptant les globales posées par un `Eval` (`Smalltalk at: #SystemOrganization put:`).
  - **Notes** : paquet demandé déjà requis par un autre ; paquet ajouté pour écrire l'image ; estimations de la taille de l'image et du temps de construction, proportionnelles aux sources d'après les mesures de `bureau`.
- **Rapidité.** Les requis des paquets du noyau suffisent au chargement (vérifié par `kernelpackages.st`) : seuls les fichiers de la recette sont analysés en entier. Les classes des unités se lisent sans analyse (`KernelUnit>>quickProvides`, lignes de premier niveau `X subclass: Y [` hors chaînes et commentaires), et le test vérifie qu'elles sont égales à `provides` pour tout le noyau. Verdict : `minimale` 1,6 s, `serveur` 2,0 s, `bureau` 9,3 s, contre 22 s avec l'analyse complète. L'estimation de `bureau` (24 Mo, 119 s) suit la mesure (25 Mo, 118 s).
- **CLI** : `st image check RECETTE`, code 1 s'il y a une erreur.

Tests (`tests/sunit/recipebuilder.st`, 11, construites dans des VM enfants du harnais) :
- image construite, vérifiée, avec sa recette dans l'en-tête et sans `Desktop` ;
- fichiers de la recette chargés dans l'image, pas dans l'hôte ;
- paquet inconnu arrêté à la première étape ; fichier cassé signalé sans arrêter l'hôte ; fichier absent ;
- commandes `build` et `check` ;
- recettes livrées sans erreur à la vérification ; avertissements et notes ;
- corpus de six recettes cassées, chacune trouvée par la vérification, et deux construites pour de bon, dont le constructeur échoue aussi.

## Étape 5 : images dérivées (#209)

- **`RecipeDerivation from: recette`** (`88-imagezzbuild.st`) : `add:`, `remove:`, `shake`, `force`, puis `derive`. La recette parente vient de l'en-tête d'une image préservée, des méta-informations d'un snapshot (`recipe`, ou `image.recipe`), d'une recette livrée ou d'un fichier.
- **Refus d'un retrait**, avec la liste :
  - un paquet qui reste requiert au chargement le paquet retiré (« Bureau est requis au chargement par Outils ») ;
  - une unité gardée nomme, dans ses méthodes, une classe d'une unité retirée (« 81-proxy.st (gardé) nomme WireError »).
  Avec `force`, ces références sont notées (`dangling`, « attention : » à la commande) et ne bloquent pas : dans l'image dérivée, ce sont des liaisons à nil.
- **Élagage (`shake`)** : les paquets d'outils du bureau (`X-outils`) sont retirés d'une image dont le point d'entrée n'est pas le bureau. Sur `#all` avec une entrée `#service`, 17 unités du cœur nomment encore des classes d'outils (`83-changes` → `Changes`, `85-files` → `FileText`…) ; il faut `force`, et la commande les liste.
- **Construction** de la recette dérivée par `RecipeBuilder`, avec la description « dérivée de NOM VERSION ». Un changelog (`--changelog`) est appliqué au résultat : `ImageMigrationChain` pour un fichier, `ImageSnapshotStore>>migrate:changelog:description:` pour un snapshot. Le snapshot obtenu est enfant du parent, noté `derived-from`, avec la recette dérivée dans ses méta-informations.
- **CLI** : `st image derive SOURCE [--add P]… [--remove P]… [--shake] [--force] [--changelog F] (-o SORTIE | --snapshot [-m TEXTE]) [--heap OCTETS]`.
- **Limite voulue.** L'image dérivée est refaite depuis les sources de sa recette ; l'état de la parente (objets créés à l'usage) ne passe pas. Ajouter puis retirer un paquet redonne donc exactement les unités, et la même construction. Retirer dans l'image vivante demanderait l'inventaire des instances (`allInstances`) dans une VM enfant qui a importé l'image parente : c'est la suite.
- **Vérification** : chaque image dérivée passe par `ImageVerifier` (étape de vérification du constructeur).

Tests (`tests/sunit/recipebuilder.st`, 6 de plus, 17 en tout) : retrait requis au chargement refusé ; retrait avec références refusé, puis accepté avec `force` ; ajout puis retrait qui redonne les mêmes unités ; paquet inconnu ; élagage des outils hors du bureau, et rien retiré pour `bureau` ; `st image build --snapshot` puis `st image derive SNAP --add Données --snapshot`, qui donne un snapshot enfant noté `derived-from` dont la recette contient le paquet ajouté.

## Étape 6 : genèse décrite par le contrat, classes étendues par une recette (#210)

- **Une seule liste des classes du runtime.** `Deployer runtimeClassNames` était recopiée à la main (29 classes) ; c'est maintenant `ImageContract current runtimeClassNames`, les lignes `class` du contrat qui ne sont pas `absent` (34 classes : les flottants et les grands entiers manquaient, et le `Deployer` laissait changer leur forme). La genèse reste dans le runtime (`SysRtObject`, `makeClass:…`), car la produire depuis le contrat changerait le runtime sans rien gagner. `tests/sunit/contractgenesis.st` vérifie la concordance :
  - toute classe créée par la genèse est au contrat ;
  - toute classe du contrat est créée par la genèse ou définie par une unité du noyau ;
  - les formes du contrat (format, noms des champs fixes) sont celles des classes vivantes.
- **Extensions dans une recette** : `#extensions #(#(#Classe 'variable'…)…)`. La forme est vérifiée à la lecture (identifiants, doublons, 32 au plus, rien d'écrit sans extension, donc les écritures canoniques des recettes livrées ne changent pas). Les limites, vérifiées avant toute construction par `RecipeBuilder class >> extensionProblemsOf:` (étape « extensions (contrat) » du constructeur, erreurs de `RecipeCheck`), sont celles du runtime (`class-add-ivars!`) :
  - refus pour toute classe du contrat ou au-dessus d'une classe du contrat : le runtime fixe leur forme (`shape-fixed?`) ;
  - refus pour une classe qui a des sous-classes : le runtime ne fait grandir les instances que d'une feuille ;
  - refus pour un format d'octets ou de mots, une variable déjà là, une classe absente des unités de la recette.
  Le constructeur ajoute les variables dans la VM enfant après la genèse, puis fait une collecte complète : sans elle, les instances transférées par la croissance (`fwd-live`) faisaient passer l'écriture de l'image de 29 s à 120 s. `st --recipe` refuse une recette à extensions (« seulement par st image build »).
- **Classes du runtime elles-mêmes.** Les ouvrir en fin de forme (Rect, Screen, Message, que le runtime n'alloue qu'à la taille de leur classe ou pas du tout) demanderait de changer `shape-fixed?` dans le runtime. Ce n'est pas fait : la vérification refuse ce que le runtime refuserait.
- **Défaut de l'étape 3 trouvé ici.** Une image d'une recette réduite ne démarrait pas dans le binaire complet (« its contract description differs from the runtime ») : son contrat marque `absent` les classes qu'elle n'a pas (Screen, Rect…). `ImageContract>>accepts:` admet ces seules différences ; ses classes à elle doivent avoir exactement la forme du runtime. Il sert à l'import (`ImageLoader`), à l'éditeur (`writeHeaderOf:`) et à la recompilation (`codeIsCurrent`).
- **Genèse en Smalltalk dans l'espace d'objets d'un enfant (point 3, recherche).** Ce n'est pas commencé. Critères écrits avant de commencer :
  1. la genèse produit, dans une VM enfant vide, les mêmes 34 classes que `makeClass:` (formes, ordre des champs, superclasses), vérifiées par `contractgenesis.st` ;
  2. le Lisp ne fournit plus que l'allocation d'un objet et la pose d'un mot ;
  3. l'image obtenue est identique à l'octet à celle de la genèse actuelle (étape 7).

Mesures : vérification des extensions 75 ms ; `minimale` + `Interval label` construite en 46 s (écriture 29,5 s), image de 7,1 Mo, démarrée par `st image start`.

Tests :
- `contractgenesis.st` (4) ;
- `imagerecipe.st` (+2 : lecture, écriture relue, refus des formes fausses) ;
- `recipebuilder.st` (+2 : refus avant la genèse, avec les cinq raisons ; image étendue construite) ;
- `tests/bootstrap.rs` `an_extended_recipe_image_is_built_and_starts` : construite, démarrée dans le binaire complet (variable présente, recette notée, pas de `Desktop`), extension de `Context` refusée sans écrire d'image.

## Étape 7 : reproductibilité (#211)

- **Images identiques à l'octet.** Même recette et mêmes sources donnent la même image. `minimale` et `serveur` l'étaient déjà. `bureau` différait d'un octet (et de la somme du fichier) : le champ `gcWork` du processus qui écrit, compteur du travail du GC qui suit le rythme des collectes. L'écrivain (`ImageWriter>>field:of:`) écrit à 0 les compteurs d'une exécution de tous les processus (`allocated`, `gcWork`) ; les processus passent donc par le chemin lent des champs, ce qui coûte peu (quelques processus).
- **Deux compilateurs.** `minimale` + Conteneurs construite avec et sans `recompileKernel` (tout le noyau recompilé par `StCompiler` dans l'enfant) : `st image diff` ne montre que des méta-informations (recette, temps, nombre d'objets), donc aucune classe ni méthode ne diffère. `recompileKernel` lit les sources du noyau par `World` : le constructeur ajoute le paquet Conteneurs à une recette qui demande cette étape sans l'avoir, comme Système pour écrire l'image.
- **CI** : job `recettes` (`tests/recipes/reproducible.sh`). `minimale`, `serveur` et `bureau` sont construites deux fois et comparées à l'octet, puis démarrées (`st image start`) ; la comparaison des deux compilateurs suit. Temps, tailles et empreintes vont dans le résumé du job. En local : `minimale` 45 s, 7,5 Mo ; `bureau` 112 s, 25,7 Mo.
- **Fuzz** : cible `packages` (manifeste des paquets lu par `KernelPackages fromSource:`, fermetures, cycles, paquet d'une unité, unités d'une recette), à côté de `recipe` (étape 2). Elle a fait trouver, à l'écriture, un envoi à nil dans `ImageRecipe>>unitNamesIn:` pour un paquet qui en requiert un inconnu : c'est maintenant `ImageRecipeError` (test de non-régression dans `imagerecipe.st`). Campagne de 90 s : 3 775 exécutions, 0 constat.
- **Effet de chaque étape sur l'image** :
  - 0, 1a : rien (inventaire, manifeste) ;
  - 1b : l'image par défaut ne change pas (13ᵉ réglage à 0) ;
  - 2 : l'en-tête des images préservées porte la recette ; l'image du binaire ne change pas (empreinte de `bureau` = celle d'aujourd'hui) ;
  - 3 : `99-lisp` séparé de son outil et heure de repli de la barre du bureau : le contenu de l'image du binaire change (classes déplacées entre unités), pas sa forme ;
  - 4 : `quickProvides` ajouté ;
  - 5 : `RecipeDerivation` ;
  - 6 : `ImageRecipe` a un champ de plus ; une image d'une recette réduite s'importe ;
  - 7 : compteurs des processus à 0 dans les images préservées.

## Étape 8 : outils et documentation (#212)

- **Constructeur d'images au bureau** (`st/kernel/99-recipetool.st`, application `RecipeTool`, catégorie Système, paquet Conteneurs-outils qui requiert maintenant Système). On choisit une recette livrée, ou une recette faite de paquets choisis (`p`, noms séparés par des virgules). L'outil montre :
  - la recette ;
  - son nombre d'unités ;
  - le graphe de ses paquets, en arbre (un paquet déjà montré est marqué « … »).
  Actions :
  - `v` vérifie (`RecipeCheck`, dans un calcul) ;
  - `b` construit dans une VM enfant et range l'image dans le magasin de snapshots, avec le rapport de chaque étape ;
  - `o` ouvre le snapshot produit : informations, vérification de l'image, classes.
  Démarrer une image remplacerait tout le système : c'est `st image open`, pas un bouton du bureau.
- **Shell** : `:recipes`, `:check RECETTE`, `:build RECETTE …`, `:derive SOURCE …` (mêmes arguments que `st image`, rapport au Transcript, sans quitter comme `cliRun:`). La CLI gagne `st image recipes` (recettes livrées, paquets, nombre d'unités, point d'entrée).
- **Guide** `docs/bootstrap.md` : genèse, paquets, recettes et extensions, vérification, construction, dérivation, bureau et shell, reproductibilité. Liens depuis `docs/migration-image.md` et le README.
- **Correctif de l'étape 6** : le `Deployer` sert aussi dans un vat (Browser sur la vue d'un vat, `tests/stl/88-browservat.st`), où la requête qui lit la description du runtime est refusée. `ImageContract class >> current` y rend la dernière description lue par l'hôte (variable partagée `Current`), et l'hôte la lit une fois à la fin du chargement de `99-lisp.st`. Une constante de classe initialisée au chargement de `93-modelpush.st` ne marchait pas : `LispEnvironment` est défini plus loin, et le noyau ne démarrait plus.

Test : `tests/stl/99-recipetool.st`. Il ouvre l'outil sur un bureau, puis :
- liste les recettes et montre le graphe de `minimale` ;
- fait une recette des paquets choisis (et refuse un paquet inconnu) ;
- vérifie ;
- construit une image `Noyau` dans une VM enfant, rangée en snapshot ;
- ouvre le snapshot par `o` (image saine, avec `OrderedCollection` et sans `Desktop`) ;
- passe par `:recipes` et `:check` au shell.
C'est le critère de l'épique : une image construite et ouverte depuis le bureau, sans passer par la CLI.
