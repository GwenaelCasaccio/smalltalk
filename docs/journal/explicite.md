# Sans globales, primitives explicites

Plan du 2026-12-08, validé (décisions ci-dessous), pas commencé. Il pousse jusqu'au bout les étapes 2b (liaisons), 4 (les requis sont des capacités) et 6 (modules) du [plan des domaines](domaines.md), et reprend le plan des miroirs des primitives. Différence avec le plan des domaines : la règle s'applique **au noyau lui-même**, pas seulement aux domaines autres que `host`.

## Constat (grep du noyau, 141 fichiers, 2026-12-08)

**Globales**
- `Smalltalk` : 346 occurrences, dont ≈ 136 `Smalltalk at:` et 10 `Smalltalk at:put:` ; `Processor` 130, `Transcript` 111, `StructureMirror` 82, `Platform` 15.
- ≈ 307 variables de classe : de l'état partagé caché (un vat léger partage celles des classes de l'hôte qu'il emploie).
- Un nom inconnu crée une globale `nil` sans le dire (`global-lookup`, `st/10-object.lisp`).

**Primitives**
- 273 numéros employés ; une même primitive décrite à trois endroits : le numéro dans `<primitive: N>`, le groupe Lisp (`run-prim…!`), la signature dans `84-typesprims.st`.
- Autorité **implicite** : écrire `<primitive: 134>` suffit dans l'hôte ; le refus se fait par un test ambiant « qui suis-je » (`vat-deny` par genre, `st-in-vat`, `vmw-sealed-denied?`, `Capability grant:`).
- Chemins rapides implicites : `SEND_ARITH` et `==` ignorent sans le dire une redéfinition de `SmallInteger>>+` & co ; le JIT met des primitives en ligne.
- Seul cas déjà explicite : `StructureMirror`, passé en dernier argument des primitives de structure et vérifié par elles. C'est le modèle à généraliser.

## Principe

> Un code n'atteint que ce que son unité a déclaré requérir, et ce que le domaine où on la lie lui a donné. Une primitive d'autorité ne marche que si on lui présente la capacité.

| Genre de nom libre | Exemples | Devient |
|---|---|---|
| constante | classes | import, résolu au lien |
| service | `Fs`, `Processor`, `Transcript`, `StructureMirror` | capacité requise |
| état | `Smalltalk at:put:`, variables de classe | supprimé, ou déclaré (`<shared:>`, `DomainLocal`) |
| dynamique | `#cwd`, `#fileAccess`, redirection du Transcript | par processus (déjà), valeurs = capacités |

Rien à l'exécution : le lien met les bonnes Associations dans les littéraux (comme `ModuleLinker`) ; une primitive d'autorité vérifie son opérande (quelques instructions, primitives rares).

## Étapes

Chaque étape garde la suite verte (y compris sous `ST_JIT_THRESHOLD=1`, `ST_GC_VERIFY=1`, `ST_GC_STEP=200 ST_GC_YOUNG=65536`, `STL_COMPILER=smalltalk`), les bancs inchangés, et ajoute son entrée ici.

**0. Inventaire et cliquets.** Outil qui liste les noms libres de chaque classe et fichier du noyau, rangés par genre. Table des primitives : genre (calcul, structure, autorité, runtime), méthodes qui les portent, contrôles ambiants, chemins implicites qui les contournent (`SEND_ARITH`, `SEND_SPECIAL`, JIT). Tests à cliquet (comme `lispmemory.st`) : le nombre de références globales et de contrôles ambiants ne peut que baisser.

**1. Déclaration unique des primitives.** Une table : nom, numéro, genre, arité, signature, capacité exigée. `<primitive: #fsSys>` dans les deux compilateurs ; le numéro reste dans la CompiledMethod (encodage, images et JIT inchangés). `84-typesprims` dérivé de la table ; désassembleur et Browser affichent le nom.

**2. Qui peut écrire `<primitive:>`.** Seulement les unités du runtime, vérifié à l'installation (`method-verify!`), comme déjà dans les vats.

**3. Autorité par capacité tenue.** Généralisation de `StructureMirror` : une classe de capacité infalsifiable par genre de `vat-deny` (fichiers et programmes, réseau, terminal et interruptions, processus, tas entier, conteneurs, Lisp et profileur). La primitive vérifie son opérande : genre, révocation, atténuation (répertoire, lecture seule, hôtes). L'hôte reçoit les capacités racines au démarrage ; une capacité écrite en Smalltalk sert de double dans les tests (absorbe les miroirs des primitives). `vat-deny` reste en seconde défense jusqu'à l'étape 9. Découpage : 3a fichiers, programmes, réseau ; 3b terminal, processus ; 3c réflexion globale, conteneurs, Lisp.

**4. Chemins rapides explicites.** Les méthodes contournées par `SEND_ARITH`, `==` ou le JIT sont marquées `<sealed>` : les redéfinir est une erreur claire au lieu d'être ignoré ; le Browser les montre.

**5. Le noyau en unités canoniques.** Après l'extraction d'`UnitLinker` (étape 2 des domaines). Chaque fichier du noyau déclare ses requis et ce qu'il fournit ; listes générées une fois par l'outil de l'étape 0, puis maintenues dans le fichier ; un test vérifie noms libres ⊆ requis. L'instanciation canonique se lie aux mêmes Associations qu'aujourd'hui : image identique, coût nul.

**6. Plus d'état caché.** Chaque variable de classe classée : constante (gelée), cache (`DomainLocal` : une case par domaine, payée seulement là où on s'en sert), registre (service requis : `ClassHistoryStore`, `Platform current`…). Une classe partagée n'a aucune variable de classe modifiable sauf déclarée par `<shared: #Var>` (canal entre domaines visible dans les outils).

**7. `Smalltalk` n'est plus un espace de noms.** Nom libre = erreur de compilation ou `LinkError`, sauf dans un domaine interactif. Les `Smalltalk at:` du noyau deviennent des imports ou passent par `ClassRegistry`, capacité réservée à ce qui cherche vraiment par nom (Browser, base objet, Wire, registre). `Smalltalk` = la table du domaine interactif ; primitives du genre 2 gardées par cette capacité ou retirées.

**8. Persistance et échanges.** Noms canoniques inchangés (bases et images existantes) ; noms qualifiés (unité + classe) hors canonique dans la base objet, Wire, le registre, les changesets, le cache compilé.

**9. Retrait de l'autorité ambiante et bilan.** Retrait de `vat-deny`, `Capability grant:`, `vmw-sealed-denied?`, des tests `st-in-vat` (une vérification de mise au point reste, variable `ST_…`). Outils : requis d'une unité, capacités d'un domaine. Guides, `AGENTS.md`, bancs.

**Ordre** : 0-4 sans dépendance, tout de suite ; puis les étapes 0-2 du plan des domaines (`UnitLinker`) ; puis 5-9. Les étapes 3-5 des composites se branchent sur le même lieur.

## Décisions (validées le 2026-12-08)

1. **Services** : les deux. Statiques au lien (`Fs`, `Processor`…), dynamiques par l'environnement du processus (`Transcript`, `#cwd`, `#fileAccess`) ; dans les deux cas les valeurs sont des capacités.
2. **Numéros** : `<primitive: N>` accepté pendant la migration, refusé ensuite hors de la table du runtime.
3. **Requis du noyau** : générés une fois par l'outil d'inventaire, puis écrits dans les fichiers et maintenus comme du code ; un test vérifie que tout nom employé est déclaré (un nouvel accès au réseau ou aux fichiers se voit dans le diff).
4. **Code GNU venu d'ailleurs** (globales, `Smalltalk at:put:`) : chargé dans un domaine interactif, comme le REPL et le Workspace (noms libres résolus dans les exports de l'hôte, `at:put:` local à ce domaine, autorité de ce domaine seulement) ; on en fait une unité en y ajoutant ses requis générés.

## Étape 0 : inventaire et cliquets (faite le 2026-12-08)

`BindingInventory` (`st/kernel/82-inventory.st`, catégorie Noyau-Réflexion) parcourt les méthodes des classes du noyau (blocs compris) : Associations littérales qui sont des globales (identité avec `StCompiler primGlobalAt:create: false`), variables de classe et leurs affectations (décodage des `STORE_GLOBAL`, tailles d'instructions de `20-bytecode.lisp`), numéros de primitive (les méthodes rapides, numéros négatifs, ne comptent pas). Genre d'une globale : `#service` (liste `serviceNames` : `Smalltalk`, `Processor`, `Transcript`, `StructureMirror`, `Capability`, `Fs`, `Platform`, `SystemOrganizer`, `ClassHistoryStore`, `StCompiler`, `Compiler`, `Socket`, `Job`, `VmWorld`, `HeapWalker`, `Lisp`), `#constant` (classe ou valeur immuable), `#state` (le reste) ; variable de classe `#written` (affectée par une méthode), `#constant`, `#state`.

Mesures du noyau (image de la CLI, 755 classes) :

| Compte | Valeur |
|---|---|
| globales nommées | 678 : 653 constantes, 16 services, 9 états |
| globales d'état | `DelayQueue`, `InputSemaphore`, `InterruptFallback`, `InterruptHandlers`, `LispExecutable`, `RetryToken`, et `mkdir`, `rm`, `run` (minuscules : créées par un do-it) |
| méthodes qui nomment un service | 751 |
| méthodes qui nomment une globale d'état | 18 |
| variables de classe | 277 : 199 écrites par une méthode, 19 modifiables non écrites, 59 constantes |
| primitives | 272 numéros, portés par 309 méthodes |

Contrôles ambiants du runtime (occurrences dans `st/*.lisp`) : `st-in-vat` 10, `vat-denied?` 3, `cap-granted?` 6, `vmw-sealed-denied?` 3 ; `<primitive: N>` numérotées dans le noyau : 310.

Cliquets : `tests/sunit/inventory.st` (comptes de l'inventaire, bornes = mesures) et `tests/explicit_ratchet.rs` (contrôles ambiants, primitives numérotées) ; une borne se resserre quand une étape fait baisser un compte.

Piège vu en écrivant le test : une variable de classe déclarée **après** une méthode qui la nomme (`Foo class >> x [ ^X ] X := nil.`) n'est pas encore connue quand la méthode est compilée ; le nom devient une globale `nil` créée en silence (et la méthode garde cette globale). C'est le défaut que l'étape 7 ferme (nom libre = erreur).

## Étape 1 : déclaration unique des primitives (faite le 2026-12-08)

`st/21-primtable.lisp` : une ligne par primitive, `(prim-def! numéro "nom" genre)`, 273 primitives (les 272 du noyau et `primitiveInfo`, 350). Les noms ont été tirés une fois de la méthode qui porte la primitive (classe en minuscule + mots du sélecteur sans `prim`, trois mots au plus, opérateurs binaires en mots : `smallIntegerAdd`, `fsSys`, `behaviorCompileMirror`), puis corrigés à la main pour les homonymes (`smallIntegerFloorDiv` / `smallIntegerQuo`, `classBasicNew` / `classBasicNewSized`, `blockValue0` … `blockValue4`). Le genre est celui des anciennes plages de `vat-deny` : `vat-denied?` lit désormais la colonne de la table (plus de table à part) ; la liste des conteneurs scellés reste à part (étape 9).

- Les deux compilateurs acceptent `<primitive: #nom>` : le parser du runtime cherche le nom dans la table (`prim-number-of`), `StParser` par `Primitive numberOf:` ; un nom inconnu est la même erreur, `unknown primitive name`, à la même ligne. La CompiledMethod garde le numéro : encodage, images, JIT et cache compilé inchangés.
- Les 310 `<primitive: N>` du noyau sont réécrites par nom (script) ; le cliquet `tests/explicit_ratchet.rs` exige maintenant **zéro** primitive numérotée dans `st/kernel`. Les tests gardent des numéros (encore acceptés : décision 2, refusés après la migration hors de la table du runtime).
- `Primitive` (`82-inventory.st`) lit la table par une primitive (350, `primInfo:` : `#(numéro nom genre)` ou nil) : `numberOf:`, `nameOf:`, `genreOf:`, `genreNameOf:`, `all` ; `CompiledMethod>>primitiveName`. L'imprimeur de l'arbre (`StPrinter`) écrit le nom.
- Ce qui reste à part : les signatures de types (84-typesprims) sont propres à chaque méthode (une même primitive sert plusieurs sélecteurs : `perform:with:…`, `class`/`basicClass` des mandataires) ; elles ne se tirent pas de la table. Le cliquet des méthodes à primitive passe de 309 à 310 (la primitive de lecture de la table, voulue).

Tests : `tests/sunit/primitivetable.st` (lecture, bornes, genres = anciennes plages, noms uniques, toute primitive du noyau déclarée, mêmes méthodes et mêmes erreurs des deux compilateurs), aussi sous `STL_COMPILER=smalltalk` ; `37-stast.txt` mis à jour (nom écrit par l'imprimeur).

## Étape 2 : qui peut écrire `<primitive:>` (faite le 2026-12-08)

Deux règles, vérifiées à l'installation par le vérificateur des méthodes (`vf-prim-ok?`, `st/22-verify.lisp`) et, pour la première, dès la compilation par les deux parsers :

- **une primitive non déclarée dans la table est refusée** : `<primitive: 499>` est une erreur de compilation, `undeclared primitive` (même message, même ligne pour les deux compilateurs), et une CompiledMethod construite à la main avec un numéro hors de la table n'est pas installée (`InvalidMethod`) ;
- **une primitive d'autorité (genre non nul) ne s'installe qu'avec le miroir de structure racine** : les primitives d'installation (143 `primCompile:…mirror:`, 238 `primInstall:selector:mirror:`) posent `install-authority` d'après le miroir qu'on leur passe ; sous un miroir atténué (`StructureMirror system attenuateTo: {Foo}`), `Foo` peut recevoir des méthodes, mais pas `<primitive: #fsSys>` (« authority primitive needs the root structure mirror » ; par le compilateur Smalltalk : `InvalidMethod`). Les primitives sans autorité (calcul, collections, chaînes) restent permises sous un miroir atténué ; le code compilé pour un vat n'a toujours aucune primitive.

Écrire une primitive d'autorité devient donc un acte qui demande lui-même de l'autorité, visible dans le miroir passé. Dans l'hôte, la racine reste ambiante (`StructureMirror system`) : c'est l'étape 9 qui la retire du chemin par défaut.

Le test `90-fastpaths` qui appelait une primitive inexistante (499) pour vérifier le repli vérifie maintenant le refus à la compilation.

Tests : `tests/sunit/primitiverights.st` (numéro non déclaré refusé par les deux compilateurs, CompiledMethod forgée refusée à l'installation, primitive d'autorité refusée sous un miroir atténué et permise sous la racine, primitive de calcul permise sous un miroir atténué).

## Étape 3 : autorité par capacité tenue (faite le 2026-12-08, appels système)

**Le mécanisme, générique** (`run-prim-dispatch!`, `st/49-irq.lisp`) : une primitive d'autorité (genre non nul dans la table) appelée avec une `Capability` du runtime en **dernier argument** ne dépend que d'elle : le runtime vérifie que la capacité permet le genre et n'est pas révoquée (`capa-allows?`), la retire de la pile, exécute la primitive avec un argument de moins, et la remet si la primitive échoue (le repli de la méthode la retrouve). Ce chemin passe avant le refus ambiant des vats : tenir la capacité est le droit, sans test « qui suis-je ». Une capacité qui ne permet pas le genre fait échouer la primitive. C'est la généralisation du miroir de structure (dernier argument vérifié), sans toucher au code des primitives : toute primitive d'autorité l'accepte.

**Appliqué aux appels système** (genre 6, `fsSys`, `fsSysDir`, `fsSysDirEnv`) : `Fs class>>primSys:…` (le point par où passent tous les appels système, `Socket`, `Job`, journal de la base objet compris) prend la capacité du processus, `Fs capability` : celle que pose `Fs useCapability: c during: [ … ]` dans l'environnement du processus (héritée par les processus qu'il crée), sinon la racine de l'hôte (`Capability system`, nil dans un vat léger). Avec une `Capability`, l'appel va à `capSys:…cap:` (la primitive avec la capacité en dernier argument) ; avec tout autre objet, c'est un **double** qui reçoit `sys:a:b:dir:env:` (rien n'atteint le système : simulation des échecs, des délais, des réponses ; absorbe les miroirs des primitives) ; sans capacité (vat léger), le chemin ambiant d'avant (`ambientSys:…` : refus du vat, puis `FileAccess` du processus). Un processus qui entre dans un vat léger (`Vat>>startProcess`, `newProcess:`) perd la clé `#capability` de l'environnement hérité : la capacité de l'hôte ne le suit pas.

Atténuation et révocation se voient tout de suite : sous `Capability system attenuateTo: #output`, un appel système rend -1 (EPERM, `FileError` pour les opérations de haut niveau) ; une capacité `#system` révoquée aussi.

Limites (pour les étapes suivantes) : dans l'hôte, la racine reste ambiante (`Capability system` par défaut) ; `capSys:` appelée directement avec autre chose qu'une capacité passe par le refus ambiant (rien dans l'hôte) ; les autres genres (sortie, terminal, processus, conteneurs, Lisp) gardent le chemin ambiant, le mécanisme leur est ouvert sans changement du runtime. Le cliquet des méthodes à primitive passe de 310 à 313 (les trois `capSys:` ; les trois `ambientSys:` et les trois `grantedSys:` partiront avec le chemin ambiant).

Tests : `tests/sunit/explicitcapability.st` (racine de l'hôte, capacité atténuée qui permet ou non `#system`, révocation, double, héritage par `fork`, vérification du genre par le runtime sur la primitive directe, processus d'un vat léger sans la capacité de l'hôte), aussi sous `STL_COMPILER=smalltalk`.

Deux bornes bougent, et c'est voulu : `#serviceMethods` passe de 751 à 756 (les nouvelles méthodes de `Fs` nomment `Capability` et `Processor` pour trouver la capacité du processus ; elles partiront avec la racine ambiante) et les méthodes à primitive de 310 à 313. Le test `95-profile-viewer` comptait les fenêtres juste après « Profile it » sans attendre la fin de l'évaluation, qui tourne dans un processus à part : il dépendait du rythme, et le léger surcoût des appels système l'a fait échouer. Il attend maintenant que l'évaluation soit finie (`ws isRunning`).

Sous `ST_JIT_THRESHOLD=1`, `81-weak-nepotism` échouait : la finalisation n'avait pas lieu après une seule collecte. Aucune primitive n'y reçoit de capacité ; c'est le rythme qui change (quelques instructions de plus par primitive d'autorité déplacent un point de préemption), et une case restée au-dessus de sp retenait l'objet jeune. Le test réexécute maintenant le même chemin avec un autre registre, comme `81-weak.st` : une seule collecte, sans dépendre du rythme.

## Étape 4 : chemins rapides explicites, méthodes scellées (faite le 2026-12-08)

Le chemin rapide `SEND_ARITH` (interpréteur, `30-interp`, et JIT des méthodes) exécute `==` pour tout receveur et `+ - * < > <= >= = ~=` pour deux SmallIntegers sans faire de recherche : une redéfinition de ces méthodes était **ignorée sans rien dire** (le piège noté dans AGENTS.md). C'était une dépendance implicite. La table la dit maintenant : `prim-fast!` (bit 7 de la case du genre, `prim-genre-of` le masque) marque les primitives 1 2 3 6 7 8 9 10 11 20, `Primitive isFastPath:` le lit, et le source l'écrit (`<sealed>` à côté de la primitive, `SmallInteger` et `Object>>==`).

**Refus à l'installation** : `method-install!` (22-verify, `sealed-conflict?`) refuse une méthode qui remplacerait, pour une classe, une méthode trouvée par la recherche qui porte une primitive d'un chemin rapide, si la nouvelle ne garde pas la même primitive : « sealed method (fast path): a redefinition must keep its primitive ». Le repli Smalltalk de `primInstall:selector:mirror:` fait le même contrôle. Recompiler la méthode avec sa primitive (le Browser qui réenregistre) reste permis. Les classes sans superclasse (mandataires) ne trouvent pas `Object>>==` et restent libres. `CompiledMethod>>isSealed`.

Ce que ça ne fait pas : `SEND_SPECIAL` (`at:`, `size`…) respecte déjà les redéfinitions (il cherche la méthode) ; il n'est pas concerné.

Tests : `tests/sunit/sealedmethods.st` (la table, `isSealed`, redéfinition refusée dans la classe et dans une sous-classe, recompilation avec la primitive permise, méthodes sans chemin rapide libres), aussi sous `STL_COMPILER=smalltalk`.

## Étape 5 : le noyau en unités qui déclarent leurs requis (faite le 2026-12-08)

Chaque fichier du noyau (143) est une unité : `KernelUnit` (`st/kernel/82-units.st`) lit son texte (`World kernelSource:`), ses éléments (`ModelEnvironment primParse:`, sans rien exécuter), ce qu'il fournit (les classes qu'il définit) et ses **noms libres** : les globales désignées par ses méthodes (la méthode installée si son source est bien celui du fichier, sinon le texte compilé sans l'installer : une unité suivante a pu la redéfinir), par ses `Eval [ ]` et par les valeurs initiales de ses variables de classe, plus la superclasse de chaque classe définie et chaque classe étendue, sans ses propres noms. Les recherches par nom (`Smalltalk at: #Foo`) ne sont pas des noms libres : étape 7.

Décision 3 appliquée : les requis ont été **générés une fois** (`KernelUnit requiresComment`) et écrits à la fin de chaque fichier, dans un commentaire `"requires: …"` (à la fin pour ne décaler aucun numéro de ligne des méthodes). Ils se maintiennent comme du code : `tests/sunit/kernelunits.st` vérifie que les requis déclarés sont **exactement** les noms libres (un nom employé sans être déclaré, ou déclaré sans servir, fait échouer le test avec la ligne à corriger). Un nouvel usage de `Fs`, `Socket`, `Capability`… dans un fichier se voit dans son diff.

Ce que l'étape ne fait pas : le lien reste celui d'aujourd'hui (mêmes Associations de `Smalltalk`, image identique, coût nul au démarrage) ; le lieur d'unités (`UnitLinker`, étape 2 du plan des domaines) n'est pas extrait, l'unité est la déclaration qu'il prendra. Les noms que plus d'une unité définit ne sont pas encore signalés.

Au passage : une valeur initiale de variable de classe négative (`QuickSelf := -1.`) n'est pas acceptée comme première instruction d'un corps de méthode (« expression expected ») ; `KernelUnit` compile donc les valeurs initiales sous la forme `^(…)`.

Mesure : le calcul sur tout le noyau prend environ 6 s du harnais avec le compilateur Lisp, 30 s avec celui en Smalltalk (le parse des 143 textes y est en Smalltalk).

**Un bug de l'ordonnanceur trouvé en route** (pas du plan ; même commit). En ajoutant `KernelUnit`, le test du bureau `the_desktop_stays_responsive_during_long_primitives` s'est mis à échouer. En le décortiquant : le handler du timer (`Delay handleTimer`, signal 31) est injecté dans le processus qui tourne, souvent **idle**. Quand `Delay>>expired` réveillait un processus plus prioritaire, `sched-preempt!` basculait aussitôt, **au milieu du handler**. Idle (priorité 0) ne repassait plus tant que des processus de priorité 4 tournaient, si bien que `handleTimer` restait à moitié fait : il n'expirait pas les autres échéances dues et ne reprogrammait pas la suivante (`st-next-deadline` à 0). Plus aucun `Delay` ne se réveillait. Correctif (`46-sched`, `49-irq`) : tant que le masque est posé (handler, `withoutInterrupts:`), `sched-preempt!` ne bascule pas et le note (`st-preempt-due`) ; la bascule a lieu au démasquage par le processus lui-même (IRQ_RETURN, `primInterruptMask: false` : `st-irq-unmask-preempt!`), pas dans `sched-switch!`. Test déterministe `tests/stl/83-delay-handler.st` : un processus de priorité 4 qui tourne, un autre de priorité 5 qui attend un `Delay` de 60 ms ; avant le correctif, ce `Delay` ne se réveillait jamais (`nil false`).

Ce correctif ne suffit pas au test du bureau, qui bascule entre réussite et échec au moindre changement de disposition du tas (une classe de plus, une sonde de diagnostic, un texte évalué plus long). Le second Workspace n'y reçoit pas son Ctrl-P avant la fin de la fenêtre de test. Suivi à la fin du plan.

## Étape 6 : plus d'état caché (faite le 2026-12-08)

Une variable de classe d'une classe du noyau est vue par tous les domaines : l'hôte et chaque vat léger (ses processus ont leur vat, `Process>>vat`). L'étape rend ce partage **explicite**.

- **`DomainLocal`** (`st/kernel/82-domainlocal.st`) : une case par domaine (hôte, chaque vat léger), créée au premier usage dans ce domaine, jamais vue des autres, celle d'un vat retenue faiblement (`WeakRef` sur le vat, retirée quand il meurt). `value`, `value:`, `ifAbsentPut:`.
- **Déclaration des variables partagées** : `Foo class >> sharedVariables [ ^#(#Var …) ]` (défaut `#()` dans `Behavior`), commentée par la raison du partage. Le plan prévoyait un pragma `<shared: #Var>` ; une méthode fait la même déclaration sans toucher aux deux parseurs, et se lit par un envoi. Déclarées : les registres du système qui sont par nature communs (bureau, vats et leur surveillance, conteneur parent, table des programmes externes, historiques des classes et des évaluations, journal des changements, finalisation, organisation du système, capacité racine, journal des refus des vats) : 43 variables dans 11 classes.
- **Classement** (`BindingInventory>>declarationOfClassVariable:`) : `#domainLocal`, `#shared`, `#constant` (valeur immuable jamais affectée par une méthode), `#undeclared` (état modifiable commun sans le dire). **Cliquet** : `#undeclaredClassVariables` borné par `tests/sunit/inventory.st` (218 → 174 ; il ne peut que baisser). La liste est donnée par `undeclaredClassVariableNames` ('Classe.Var').
- **Un état converti** : `I18n` note les clés demandées sans traduction dans un `DomainLocal` ; le code d'un vat ne remplit plus la liste de l'hôte (et inversement).

Limites : le runtime n'empêche pas un vat d'écrire une variable de classe non déclarée (ce serait la vérification à l'exécution du plan des domaines) ; les 174 restantes sont surtout des caches paresseux de constantes (tables, noms) et des réglages des outils, à classer au fil de l'eau (une constante qu'on gèle sort du compte, un cache devient un `DomainLocal`). `#stateClassVariables` passe de 19 à 20 : la valeur de `Missing` (un `DomainLocal`) est un objet modifiable, compté ainsi par l'ancien classement.

Tests : `tests/sunit/domainlocal.st` (hôte, `ifAbsentPut:`, case propre à un vat et invisible de l'hôte, deux vats, `I18n missingKeys` par domaine, déclarations du bureau), aussi sous `STL_COMPILER=smalltalk`.

## Étape 7 : plus de globale créée en silence (faite le 2026-12-08, en partie)

Avant, un nom inconnu en majuscule dans une méthode devenait une globale à nil, sans rien dire (`global-assoc-live`, `StCompiler>>globalAssociation:`) : une faute de frappe dans le Browser compilait, et l'erreur venait à l'exécution (`nil doesNotUnderstand:`).

- **Domaine interactif** (décision 4) : un do-it (REPL, Workspace, shell, `Eval [ ]`, chargement d'un fichier) garde la souplesse d'avant ; `Compiler evaluate:for:` marque la clé `#interactive` de l'environnement du processus pendant l'évaluation (`Compiler interactive:during:`, `Compiler isInteractive`, vrai par défaut). Les processus des **applications du bureau** et des **vats légers** ne sont pas interactifs (`#interactive` à false à leur création).
- **Hors domaine interactif**, `Behavior>>compile:` (et `compile:ifFail:`) refuse une méthode qui nomme une variable inconnue : `UndeclaredNameError` (sous-classe de `CompileError`), « line N: undeclared variable Foo », rien d'installé ni de créé. La vérification passe par `StCompiler undeclaredNameIn:for:` (mode `strict:` du compilateur Smalltalk, sans installer) avant la compilation habituelle : le code produit pour une méthode acceptée est le même dans les deux compilateurs. Les modules des vats avaient déjà leur erreur de lien (`LinkError`, vue) : c'est le même principe pour l'hôte.
- **Le noyau ne nomme plus aucune globale sans valeur** (`BindingInventory>>unboundGlobalNames`, vérifié à vide par `tests/sunit/undeclarednames.st`). Il y en avait deux : `InterruptFallback`, un état caché dans une globale, est devenu la variable de classe `UserInterrupt.Fallback` (déclarée partagée) ; `LispExecutable`, un réglage posé par la CLI, est maintenant cherché par nom (`Smalltalk at: #LispExecutable`), comme ses voisins `StExecutable` et `KernelDirectory`.

Pas fait : `Smalltalk` reste l'espace de noms des globales (les `Smalltalk at:` du noyau ne sont pas encore des imports ni un `ClassRegistry`, et les primitives du genre 2 ne sont pas gardées par une telle capacité). Ce reste est l'objet du lieur d'unités du plan des domaines.

Tests : `tests/sunit/undeclarednames.st` (refus et message, `compile:ifFail:`, noms connus, variables de classe et d'instance acceptés, do-it interactif, défaut, vat non interactif, noyau sans globale sans valeur), aussi sous `STL_COMPILER=smalltalk`.

`#serviceMethods` passe de 760 à 764 et `#writtenClassVariables` de 198 à 199 (`UserInterrupt.Fallback`, ancienne globale, déclarée partagée) : les méthodes de `Compiler` qui lisent l'environnement du processus nomment `Processor`, et `LispExecutable` se cherche par `Smalltalk`. C'est le prix d'un domaine interactif lu dans le processus ; il disparaîtra quand l'environnement sera passé comme capacité.

## Étape 8 : persistance et noms qualifiés (faite le 2026-12-08, minimale)

**Noms canoniques inchangés** : les bases objet, images et messages existants gardent le nom simple d'une classe (`'Fs'`) ; rien de ce qui s'écrit ne change.

**Un seul point où un nom devient une classe** pour la persistance : `ClassRegistry classNamed:` (`st/kernel/82-units.st`), employé par la base objet (`DbClassInfo>>liveClassOrNil`, décodage d'une valeur classe ou métaclasse) au lieu de `Smalltalk at:`. Il lit les deux formes :
- le nom canonique, `'Fs'` ;
- le nom **qualifié** par l'unité qui définit la classe, `'85-files.st::Fs'`. Il ne désigne la classe que si elle vient bien de cette unité (`'10-object.st::Fs'` ne désigne rien). C'est la forme qui servira hors de l'instance canonique du noyau, quand deux domaines pourront avoir des classes de même nom.

L'unité d'une classe vient du chargeur (`SystemOrganizer>>unitOf:`, noté depuis les triplets nom-catégorie-fichier que le chargeur donnait déjà pour les catégories) : la première unité qui a chargé la classe, celle qui la définit. `ClassRegistry qualifiedNameOf:` écrit le nom qualifié.

Pas fait (faute de domaines non canoniques pour l'exiger) : l'écriture des noms qualifiés dans la base objet, Wire, le registre de données, les changesets et le cache du compilateur ; Wire et le registre résolvent toujours les classes par leur propre chemin.

Tests : `tests/sunit/classregistry.st` (nom canonique, globale qui n'est pas une classe, nom qualifié, mauvaise unité, base objet qui lit un nom qualifié), aussi sous `STL_COMPILER=smalltalk`.

`#serviceMethods` passe de 764 à 765 : `ClassRegistry` nomme `Smalltalk` et `SystemOrganizer` (les deux `Smalltalk at:` de la base objet qu'il remplace sont dans la même méthode) ; c'est le point unique voulu pour la recherche par nom.

## Étape 9 : retrait de l'autorité ambiante, outils, guides (faite le 2026-12-08, en partie)

- **`FileAccess` passe sa capacité en argument** de la primitive (`Fs capSys:…cap:`) au lieu d'ouvrir un `grant:` autour d'un appel sans capacité ; les trois méthodes `Fs class>>grantedSys:…` disparaissent (`#primitiveMethods` 313 → 310). L'accès d'un vat ou d'une application à ses répertoires est ainsi le même chemin que celui de l'hôte : une capacité tenue et vérifiée par `run-prim-dispatch!`.
- **Guide** : `docs/explicite.md` (primitives déclarées, capacités, unités du noyau, état par domaine, noms inconnus, noms persistants, inventaire) ; ligne dans la table de `AGENTS.md`.
- **Restent ambiants** (à retirer avec le lieur d'unités du plan des domaines) : le refus par genre dans un vat léger (`vat-denied?`) et ses `grant:` pour les autres genres que `#system` (bureau : réveil du compositeur, évaluation des outils), la liste des primitives refusées d'un conteneur scellé.

### Tests rendus indépendants du rythme

Sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, deux tests échouaient **dès l'étape 0** (un fichier de plus dans le noyau, sans code exécuté au chargement) et passaient sur master : ils dépendent de la disposition du tas, et changer un seul caractère de leur source les fait repasser.
- `82-chat-server` supposait que la première présence partielle reçue par alice annonce bob ; selon le rythme, elle reçoit d'abord sa propre arrivée seule. Le test attend maintenant la présence qui contient bob.
- `99-vmworld-priority` : la mesure 6/5 tombait une fois hors de la fourchette (17-23) ; elle se refait jusqu'à trois fois (la mesure suivante donne 20).

### Défaut préexistant du GC (pas corrigé ici)

Sous `ST_GC_VERIFY=1 ST_GC_YOUNG=65536`, quand les quatre harnais de `tests/smalltalk.rs` tournent ensemble (comme dans `variantes.yml`), la vérification trouve des contextes de l'ancien tas non mémorisés (« GC : contexte ancien non mémorisé », trap 9). **Master le montre aussi** (336 messages, `15-gcsteps` en échec ; sur la branche, la suite `assistant.st`). Chaque harnais lancé seul passe. Les chemins relus (allocation d'un contexte dans l'ancien tas, promotion, débordement de l'ensemble mémorisé, compactage) mémorisent bien les contextes : la cause reste à trouver.

### Bancs

Référence mise à jour (`./bench/check.sh --update`). Par rapport à master compilé à part : `gc` 2050 → 2070 (+1 %, plus de fichiers dans le noyau à marquer ; la référence d'avant était déjà dépassée de 2,35 % par master), `dictionary` 24448 → 21870, `identity` 18905 → 18062, le reste à moins de 1 %.

Sous `ST_GC_STEP=200 ST_GC_YOUNG=65536`, `37-largeint-steps` et `37-karatsuba` finissent en tas plein (trap 2), **sur master aussi** (préexistant). `TutorialTest>>testWorkspaceUsesTheOriginalSourceAndOwnReceiver` dépassait son délai de 20 s : son do-it prend à lui seul ≈ 13,6 s virtuelles dans cette variante, sur master comme sur la branche ; délai porté à 60 s.
