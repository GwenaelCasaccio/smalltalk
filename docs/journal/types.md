# Typage structurel graduel et types dans les outils

Journal des travaux (historique, détails, mesures), tiré de l'ancien `AGENTS.md` ; les règles à garder en tête sont dans [`AGENTS.md`](../../AGENTS.md). Index : [README.md](README.md).

### Typage structurel graduel (plan des types)
Typage à la TypeScript, vérifié par un outil, **sans effet à l'exécution** : types dans des chaînes, dans des pragmas ; graduel (`any` implicite pour le code non annoté, `unknown`, `never`) ; `nil` strict dans le code typé (`T | nil`) ; déclarations du noyau dans des fichiers séparés ; erreurs signalées sans empêcher de compiler.
- Étape 1, pragmas partout (`st/62-parser.lisp`, `st/47-reflect.lisp`, `84-stparser.st`, `84-stast.st`) : en plus des méthodes, pragmas acceptés parmi les temporaires d'un **bloc**, d'un **`Eval`**, d'un **do-it** (`parse-temps-pragmas` / `parseTemporariesAndPragmas` ; `<primitive:>` y est refusé : « primitive pragma outside a method », même message et même ligne dans les deux parsers), et dans le **corps d'une classe** (déjà sautés par le runtime ; `<primitive: …>` y reste sauté jusqu'au `>` comme avant). Le runtime les ignore (code compilé identique, octet pour octet, avec ou sans pragmas, par les deux compilateurs) ; `StParser` les garde : `StSequenceNode>>pragmas` (blocs, Eval, do-its ; ceux d'une méthode restent dans `StMethodNode>>pragmas`), `StClassNode>>pragmas` (à part des `items`), enfants des nœuds, égalité structurelle, `formattedCode`. **Pragmas unaires** `<nom>` acceptés partout (méthode, bloc, Eval, do-it, corps de classe : `<nom>` y est un pragma, `< x [ … ]` reste la méthode binaire `<`), sélecteur unaire sans argument dans l'arbre. Arguments d'un pragma : littéraux, **tableaux littéraux gardés entiers** (`StLiteralArrayNode>>literalArrayValue`, imbriqués compris ; avant : aplatis). Formes prévues : `<arg: #x type: 'T'>`, `<args: #('T' …) returns: 'R'>`, `<returns: 'R'>`, `<var: #t type: 'T'>`, `<ivar: #a type: 'T'>`, `<typeParams: 'K V'>`. Test : `tests/stl/38-pragmas.st`.
- Étape 2, langage des types (`st/kernel/84-types.st`) : `TypeParser parse:` (ou `'…' asType`, `TyType fromString:`, `parseOrNil:`) → `TyType` ; `TypeSyntaxError` (`position`, message « … (position N in '…') »). Syntaxe : `any unknown never nil self instance` (réservés, minuscules ; `instance` = une instance de la classe du receveur, pour les méthodes de classe : `new -> instance`) ; côté classe `Integer class` (`TyMeta instanceType`) ; noms en majuscule avec arguments `Array<T>`, `Dictionary<K, V>` (`TyRef` : `name args`, résolu plus tard : classe, protocole ou paramètre de type) ; union `A | B` (`TyType union:` : aplatie, sans doublon, triée par écriture, `nil` à la fin, `any`/`unknown` absorbants, `never` neutre, vide = `never`, un membre = lui-même ; `includesNil`, `withoutNil`, `TyType>>|`) ; bloc `[:A :B | R]`, sans argument `[R]` (`TyBlock args result numArgs` ; une union en argument s'écrit entre parenthèses) ; protocole anonyme `{ size -> Integer; at: Integer -> T }` (`TyProtocol sigs sigFor:`, triées, sélecteur en double refusé) ; parenthèses. Signature (`TypeParser parseSignature:` → `TySig selector args result keywords`) : `size -> Integer`, `+ Number -> Number`, `at: Integer put: T -> T` (`-> R` omis : `any` ; union d'un argument arrêtée au mot-clé suivant). Écriture canonique = `printString` (relue à l'identique) ; égalité et hachage par elle. Test : `tests/stl/38-types.st`.
- Étape 3, environnement et sous-typage (`st/kernel/84-typesenv.st`) : `TypeEnvironment new` (déclarations seules) / `live` (plus la hiérarchie et les messages compris des classes du système : `useLiveClasses:`) ; déclarations `declareClass:superclass:params:` (superclasse écrite comme un type : `'Collection<T>'`), `declare: 'sig' in: 'Classe'` (`meta: true` : côté classe), `declareSig:in:meta:`, `declareIvar:type:in:`, `declareProtocol:params:type:` (`'{ … }'`) ; `TyClassInfo` (`superRef params ivars sigs: liveClass`), `TyProtocolInfo`, `TyContext` (`selfType`, paramètres de type visibles, opaques ; `withParams:`). Noms : paramètre de la portée, puis protocole, puis classe (`unknownNamesIn:in:`). `subst:with:selfType:` (paramètres liés, `self` et `instance` remplacés), `sigFor:on:in:` (signature déclarée, cherchée en remontant les superclasses avec leurs arguments ; message compris mais non déclaré : `any` ; non compris : nil ; `any`/`never` : any ; `unknown` : nil ; nil → UndefinedObject, bloc → BlockClosure, paramètre de type → Object), `declaredProtocolOf:`. **Assignable** (`isAssignable:to:in:`) : `any` des deux côtés, `never` à gauche, `unknown` à droite passent ; `unknown` à gauche seulement vers unknown/any ; **nil strict** (vers nil, une union qui le contient, UndefinedObject ; pas Object) ; union à gauche = chaque membre, à droite = un membre ; `self` seulement vers `self`, et vers sa classe ; paramètre opaque (vers lui-même, Object) ; blocs (même arité, arguments contravariants, résultat covariant ; vers BlockClosure/Object) ; classe vers classe : héritage, arguments des génériques covariants (manquants = any), sinon **repli structurel** si la classe cible déclare des signatures (hors Object et hors les classes qui sont déjà des ancêtres de la source : `declaredProtocolOf:excluding:`, `ancestorNamesOf:`) ; protocoles **structurels** (signatures : même arité, arguments bivariants, résultat covariant) ; côté classe : héritage, et vers Class/Behavior/Object ; comparaison récursive en cours supposée vraie (`assuming`). Au passage : `Set>>remove:ifAbsent:`. Test : `tests/stl/38-typesenv.st`.
- Étape 4, déclarations du noyau (`st/kernel/84-typeskernel.st`, **séparées du code**, comme les `.d.ts`) : une déclaration = sous-classe de `TypeDeclarations` dont `declareIn: env` applique des signatures écrites (tableaux littéraux, rien n'est analysé à part les chaînes de types) : `env class: 'Array<T>' super: 'ArrayedCollection<T>' sigs: #('at: Integer -> T' …)`, `class:sigs:` (superclasse vivante), `classSide:sigs:`, `protocol: 'Comparable<T>' sigs: #(…)` ; `load:`. `TypeDeclarations all` (sous-classes, par nom ; une déclaration de l'utilisateur s'ajoute ainsi). `TypeEnvironment standard` = `live` + toutes les déclarations, gardé (`resetStandard`). `KernelTypes` : Object (et côté classe : `new -> instance`, `new: Integer -> instance`…), UndefinedObject, Boolean, Magnitude, Number, Integer, SmallInteger, Character, String (`ArrayedCollection<Character>`), Symbol, Collection<T>, SequenceableCollection<T>, ArrayedCollection<T>, Array<T>, OrderedCollection<T>, Interval (`SequenceableCollection<Integer>`), Dictionary<K, V> (`Collection<V>`), Set<T>, Association<K, V>, BlockClosure, Stream, WriteStream, ReadStream, TextCollector, Exception, Date, protocole `Comparable<T>` ; `nil` strict : `asNumber -> Integer | nil`, `Date fromString: -> Date | nil` ; les génériques de méthode (`detect:ifNone:`) restent `any` jusqu'à l'étape 6. Test : `tests/stl/38-typeskernel.st` (chaque message déclaré est compris par la classe vivante — ou par chacune des sous-classes d'une classe abstraite — et chaque nom écrit est connu).
- Étape 5, vérificateur (`st/kernel/84-typesverify.st`) : `TypeChecker checkMethod: source in: classe` (ou sa métaclasse), `checkClass:` (les deux côtés, `TypeProblem method`), `checkSource:` (texte GNU vérifié **sans être chargé** : ses classes et leurs annotations — corps de la classe et méthode `classTypes` — déclarées dans une copie de l'environnement, `TypeEnvironment>>fork` ; Eval vérifiés) ; variantes `…env:`. Problèmes `TypeProblem` (`line message method`, affichage `Foo>>bar ligne N : …`), jamais d'erreur de compilation. Signature d'une méthode : ses pragmas (`<args: #('T' …) returns: 'R'>`, `<return: 'R' args: …>`, `<arg: #x type: 'T'>`, `<returns: 'R'>`), sinon la déclaration de l'environnement (le corps reste du code non annoté : paramètres de type de la classe = any) ; méthode sans types : `self` et les paramètres de la classe en any. Variables d'instance : `<ivar: #a type: 'T'>` du corps de la classe (`checkSource:`) ou de la méthode de classe **`classTypes`** (classes vivantes : les pragmas de classe ne sont pas gardés par le chargeur) ; `TypeEnvironment>>loadAnnotationsOf:` lit une fois par classe les signatures des méthodes qui ont des pragmas de typage (`mayHaveTypes:`), `forgetAnnotationsOf:`. Temporaires : `<var: #t type: 'T'>` = affectations vérifiées ; sans type (code non annoté) = **suivi des affectations** (la dernière vaut jusqu'à la suivante, union après une branche, élargie : SmallInteger → Integer, True/False → Boolean ; any avant la première) et **type fixé par la première affectation non nil** (`TyBinding fixed`, `checkFixed:with:at:` : une affectation suivante d'un autre type est signalée, nil permis, any ne fixe ni ne contredit ; passe sur tout le système : 413 classes, 6 565 méthodes, 3 836 affectations de temporaires sans type dont 893 de type connu, 324 affectations suivantes vérifiées, 2 réutilisations corrigées : `OutlineNode>>detailPaneIn:`, `StCompiler>>literalOf:` ; test `tests/stl/38-typesfixed.st`). Envois : chaque membre du receveur doit comprendre (**nil strict** : pour nil, seuls les messages *déclarés* — isNil, ifNil:, printString… — passent : « #m envoyé à une valeur peut-être nil (T | nil) ») ; `self` d'une classe abstraite comprend ce que comprennent toutes ses sous-classes ; receveur de type paramètre : messages d'Object, `self` = le paramètre ; arguments assignables ; un bloc littéral passé où un type de bloc est attendu en prend les types d'arguments et voit son résultat vérifié ; `value…` sur un type de bloc (arité, arguments). Formes inlinées : `ifTrue:`… (condition Boolean, union des branches, `| nil` pour une seule), `and:`/`or:`, `whileTrue:`…, `to:do:` (Integer), `ifNil:`/`ifNotNil:` (argument sans nil). Rétrécissement (temporaires, arguments, variables d'instance) : `isNil notNil == nil ~~ nil isKindOf: isString isSymbol isInteger isNumber isCharacter isArray`, `and: or: not`, dans les branches, et pour la suite après une branche qui sort toujours (`^`, `error:`, `ifTrue:ifFalse:` dont les deux sortent) ; une variable affectée dans une branche vaut ensuite l'union. Retours vérifiés ; fin sans `^` = self (sauf si la dernière instruction sort toujours). Littéraux typés (Integer, String, Symbol, Character, `Array<…>`, accolades). Classes connues de l'environnement (aussi celles du texte vérifié) : `TyMeta`. Le noyau (200 premières classes) se vérifie sans problème hormis de vrais défauts : **corrigés au passage** `Job>>shellLine` (précédence : `to: (x indexOf: $]) max: 1` envoyait `text:object:from:to:max:`) et `Collection>>shellString` (`doWithIndex:` sur une collection quelconque : `asArray doWithIndex:`) ; puis `SequenceableCollection>>atAllPut:`, `sort:`, `primReplaceFrom:…` (`at:put:`, qu'Interval ne comprenait pas) : **Interval est immuable**, `Interval>>at:put:` répond `shouldNotImplement` (remonté d'ArrayedCollection dans Object, comme en Smalltalk-80 ; erreur claire au lieu d'un doesNotUnderstand ; test dans `tests/stl/22-collections.st`), `SequenceableCollection>>at:put:` déclaré. Déclarations du noyau précisées : Behavior (`name`…), `Object>>->`, `Association>>value: -> self`, `keys`/`values` (OrderedCollection), `SequenceableCollection>>at:`, `Exception>>return:`… (any). Coût : ≈ 0,8 s par classe (analyse par StParser). Test : `tests/stl/38-typescheck.st`.
- Étape 6, génériques : **paramètres de type des méthodes** dans les signatures (`'<R> collect: [:T | R] -> Array<R>'`, `TySig params paramNames isGeneric`, `TySig params:selector:args:result:` ; `<` d'un sélecteur binaire distingué par retour en arrière : `< T -> Boolean`) et dans le code (`<typeParams: 'R'>` d'une méthode : opaques dans son corps) ; **bornes** `T: Magnitude` (`TyParam name bound`, `TypeParser parseParams:` : virgules ou blancs ; `TyContext boundOf:`, `TyClassInfo paramParams` ; un paramètre borné comprend les messages de sa borne et s'assigne à ce que sa borne accepte) ; classes génériques écrites : `<typeParams: 'T'>` (corps de la classe ou `classTypes`), self = `Stack<T>`. **Inférence à l'appel** (`TypeEnvironment>>infer:against:params:into:` : paramètre nu → union des types réels ; union `T | R` : ce qui n'entre pas dans les autres membres ; blocs ; classes génériques en remontant les superclasses du type réel ; `instantiate:with:` : paramètres non liés = any ; `partial:params:with:`) : `TypeChecker>>genericArgs:sig:` tape d'abord les arguments qui ne sont pas des blocs littéraux, puis les blocs avec les types attendus en partie liés (un résultat encore libre n'est pas vérifié), leur résultat liant le reste. `substSig:with:selfType:` garde les paramètres de méthode, qui masquent ceux de la classe. Corps d'une méthode typée seulement par les déclarations : ses paramètres de méthode valent aussi any. Déclarations génériques du noyau : `collect:` (`Collection<R>`, `Array<R>`, `OrderedCollection<R>`), `detect:ifNone: -> T | R`, `inject:into: -> A`, `at:ifAbsent:` (`V | R`, `T | R`), `remove:ifAbsent:`, `removeKey:ifAbsent:`, `with:do:`, `Association key:value:`, `Object>>-> -> Association<self, R>`, `ifTrue:ifFalse: -> R | S`. Au passage : affectation d'une variable typée = son type écrit (une union écrite se réduit aux membres qui acceptent la valeur : `d := Dictionary new` garde `Dictionary<Symbol, Integer>`), envoi à `super` (cherché dans la superclasse, `self`/`instance` = la classe en cours), méthodes sans types d'un texte vérifié comprises (`any`). Test : `tests/stl/38-typesgeneric.st`.
- Étape 7, intégration (`st/kernel/94-typestools.st`, après le Browser et les commandes) : `TypeReport` (`title problems size isOk summary shellString`) ; **commande des shells `typecheck`** : `class: Foo` (ou son nom), `method: 'Foo>>bar'` / `'Foo class>>bar'`, `file: 'x.st'` (vérifié sans être chargé), `source: '…'`, `on` / `off` (`TypeChecker enabled:`), seule = aide. **Browser** : au Ctrl-S dans le système vivant, la méthode compilée est vérifiée (`TypeChecker problemsAfterCompiling:in:` : annotations de la classe relues, jamais d'erreur) et le premier problème s'ajoute au message « Compilé : … — types : ligne N : … (+k) » (la compilation n'est jamais refusée ; `typeText:`, défaut vide dans `94-browser.st`) ; menu « Vérifier les types de la classe » (`typeCheckClass`) et, sur un modèle ou un conteneur, « Vérifier les types du modèle » (`typeCheckModel`) : calcul par ToolJob, `MethodList` des méthodes avec leurs problèmes en notes (`showTypeProblems:title:`). `TypeChecker checkClasses: miroirs in: environnement` : vivant = `checkClass:` ; modèle / conteneur = classes et annotations déclarées dans une copie de l'environnement standard (`declareMirror:env:`), problèmes avec `methodClass`/`selector` (`TypeProblem>>methodMirror`). Annotations : `forgetAnnotationsOf:` retire les signatures relevées dans les pragmas (`annotationSigs`) puis, pour l'environnement standard, rejoue les déclarations de la classe (`TypeDeclarations>>redeclare:in:`). Test : `tests/stl/94-typestools.st`.
- Étape 8, noyau en partie typé dans son code : `Date` (pragmas sur chaque méthode, `Date class>>classTypes` pour `days`), `String>>splitOn:`, `asSignedInteger` (`86-date.st`), `AtomicValue<T>` (`81-atomic.st`, `classTypes` : `<typeParams: 'T'> <ivar: #value type: 'T | nil'>`) ; `TypeChecker checkClass:` n'y signale rien. **Les pragmas servent à tous les appelants** : `TypeEnvironment>>ensureClass:` lit les annotations d'une classe vivante à sa première rencontre (`loadAnnotationsOf:`), et une déclaration à part ne remplace pas une signature venue du code (`declare:in:meta:` / `isAnnotated:in:meta:`) ; Date retirée de `KernelTypes`. Rétrécissement **par exclusion** : branche fausse de `isKindOf: C` = l'union sans ses membres de la classe C. Guide : `docs/types.md` (pragmas, types, contrôles, génériques, déclarations, outils, limites) ; README (section « Typer du Smalltalk ») et `docs/bureau.md` (Browser, shell) à jour. Test : `tests/stl/38-typesdate.st`. **Le plan des types est terminé** (8 étapes). Bancs : le noyau plus gros (≈ 2 000 lignes de typage) fait franchir une fois de plus le seuil de collecte à `compile` (2 GC au lieu d'1 : +8 %) et `dbcodec` (1 au lieu de 0 : +14 %), chaque collecte recopiant tout le noyau ; aucun changement du code mesuré : référence mise à jour (`bench/check.sh --update`).
- **Inférence des résultats** (après le plan, `84-typesverify.st`, `84-typesenv.st`) : un message compris mais non déclaré n'est plus `any` : `TypeEnvironment>>inferredSigFor:onClass:subclasses:selfAs:` → `inferredResultOf:class:subclasses:` = union des résultats des implémentations (méthode trouvée par la recherche + redéfinitions des sous-classes si le receveur en admet : `implementationsOf:class:subclasses:`, index des définisseurs par sélecteur `definersOf:`) ; plus de 4 implémentations, primitive, récursion de plus de 8 niveaux : any ; chaque méthode par **`TyBytecodeInferrer`** (pile de types abstraite sur ses bytecodes, fusion aux cibles de sauts, temporaires = union de leurs écritures, envois typés par `sigFor:on:in:`, union des retours, élargie ; l'inférence par l'arbre de StParser coûtait 10 à 20 fois plus) ; cache par `Classe>>sel` valide tant que la CompiledMethod est la même, vidé par `forgetAnnotationsOf:` et `inferEnabled:` (`TypeEnvironment standard inferEnabled: false` la coupe). **Messages reçus** (à la RoelTyper) : pour un envoi à une variable `any`, classes (des deux côtés) qui comprennent tous les sélecteurs envoyés à cette variable dans la méthode (`noteReceived:`, `classesUnderstandingAll:`, au plus 64) ; au plus 4 définisseurs du sélecteur parmi elles, **résultats concordants** exigés (sinon any : `OutlineQuery` définit `not & |`) ; `self` du résultat = union des candidates racines. Rétrécissement d'une affectation en condition (`[(v := e) notNil] whileTrue:`), et une affectation à une variable d'instance non annotée efface son rétrécissement (`x isNil ifTrue: [x := … x at: …]` signalait « nil ne comprend pas »). Déclarations précisées : `select:`/`reject:` → `OrderedCollection<T>` (vrai résultat de `Collection>>select:`), `,` `copyFrom:to:` `reverse` → `self` pour ArrayedCollection, `OrderedCollection<T>` pour OrderedCollection, `splitLines -> OrderedCollection<String>`. Mesure (tout le système) : `any` parmi les affectations de temporaires sans type 65 % → 57 % ; problèmes signalés 36 → 33, passe complète 3 min 42 → 4 min ; code corrigé au passage : `DbSession>>commitLocked` et `TextView>>toggleCaretAt:` (réaffectations Array/OrderedCollection), `ShellBlocksView>>handleMouse:` (test de `h`), `Agenda>>byDate:`. Variables d'instance non inférées (union de toutes les écritures de la hiérarchie). Test : `tests/stl/38-typesinfer.st`. **Primitives typées** (`st/kernel/84-typesprims.st`, `PrimitiveTypes`) : chaque méthode à primitive du noyau (261) a une signature sur sa propre classe (déclarée là ou dans `KernelTypes`) ; le type est celui du **succès de la primitive** (`any` quand il dépend de l'appel ; nil seulement si la primitive le rend vraiment : `ownMethodAt:`, `primVerifyIn:`, `primSpawn:` refusé…) et le vérificateur ne contrôle plus le code de repli d'une méthode à primitive contre son type déclaré (c'est le chemin d'une primitive refusée : mauvais receveur ou arguments) ; mandataires sans superclasse : `class -> any`, `identityHash -> Integer`. L'inférence d'une méthode à primitive rend le résultat déclaré sur sa classe (`TypeEnvironment>>declaredResultOf:in:`, `self` remplacé) au lieu de any : les enveloppes (`^self primXxx`) et l'union des implémentations en profitent. **Une nouvelle primitive doit y être déclarée** : `tests/stl/38-typesprims.st` le vérifie (aucune méthode à primitive sans signature propre, aucun nom inconnu). Au passage, l'arithmétique et les comparaisons d'`Integer` et de `SmallInteger` prennent un argument `Number` (pas de flottants ni de grands entiers : le résultat reste entier). Mesure (vérification de toutes les classes, 640) : 78 → 82 problèmes — deux anciens disparus, six nouveaux, tous dus à des types devenus précis : `Number>>to:do:` et `to:by:do:` (déclarés avec un bloc d'entiers, le code part de `self`, un `Number`) et `ObjectDB class>>distributeDirty` (le rétrécissement de `primTakeDirty`, `Array | Integer`, n'entre pas dans la boucle) ; corrigés au passage : `StCache class>>decodeLiteral:…` (temporaire réutilisé pour un ByteArray), `StCompiler class>>recompileKernel` (Association absente).
- **Types dans les outils du bureau** (plan `plan-types-gui`, 8 étapes). Étape 1, **carte des types** (`84-typesverify.st`) : `TypeChecker typeMapOf: source in: classe` (ou `typeMapOf:in:env:`) → `TypeMap` (`spans` triées, `problems`, `spanAt:` = plage la plus étroite qui contient la position (une variable l'emporte sur un envoi de même taille), `spanNear:` (aussi la position d'avant : curseur juste après un nom), `typeAt:`, `describeAt:`, `describeAtLine:byte:`, `positionOfLine:byte:`, `declarations`, `problemsOnLine:`) ; `TypeSpan` (`start stop` en octets à partir de 0, fin exclue, `name kind` (#variable #arg #temp #blockArg #assign #send #expr) `type origin line describe`). Relevé seulement si demandé (`startMap` : `typeOf:` → `typeOfNode:` puis `note:type:` ; déclarations relues à la fin : type final de la liaison) ; origines : argument (non typé), déclaré (<var:>), inféré (fixé par la première affectation, ligne N / union des affectations), variable d'instance déclarée / non typée, rétréci ici, valeur affectée, valeur de la session, classe, résultat. Do-it : `typeMapOfDoIt:receiver:values:` (variables de `values` et globales en minuscules de la session : type de leur valeur, `TyType ofValue:` ; une variable affectée sans déclaration est suivie comme un temporaire sans type, sa valeur actuelle valant jusqu'à la première affectation ; `checkSequence:className:meta:`). Test : `tests/stl/38-typesmap.st`. Étape 2, **type sous le curseur** : `TextView typeSource: [:vue | TypeMap ou nil]` (`typeMap` gardée par version du texte, `hasTypes`, `wantsHover`) ; bulle `tip` (`#(lignes ligne colonne)`, `tipText`, `showTip:row:column:` / `hideTip` → vrai si l'affichage change, `drawTipOn:` : cadre arrondi aux couleurs du menu, sous la ligne ou au-dessus en bas de la vue) ; lignes = `describeAtLine:byte:` puis « ⚠ » + problèmes de la ligne ; **Alt-T** = `toggleTypeTip` (« (pas de type ici) »), toute autre touche ou un clic la ferme. Survol : `Ansi mouseOn` active le mode **1003** (tout mouvement ; `MouseEvent>>isMove` = bouton 3, action 2) ; `Desktop>>hoverMouse:` (dommage `#none` : `drawDamaged` ne redessine rien), `Window>>viewAtWindowX:y:`, `View>>hoverX:y:` (local ; `TextView` : point → ligne et octet), anti-rebond par un processus (`hoverLoop`, à la priorité de l'interface, terminé à la sortie du bureau) : la bulle n'est calculée qu'après `Desktop hoverDelay` ms (300 ; 0 ou bureau sans `run` = tout de suite) sans mouvement, par `defer:` ; quitter la vue, une touche ou un clic la retirent (`hideHoverTip`, `tipView`). Sources : Browser (méthode choisie, système vivant : `typeMapFor:`), MethodList (classe de la méthode choisie), Workspace (`typeMapOfDoIt:`) ; défauts `typeMapFor: → nil` dans 94-browser/94-tools, redéfinis par 94-typestools. Tests : `tests/stl/69-typetips.st`, `tests/tui.rs` (`hovering_a_variable_shows_its_type`). Étape 4, **avertissements à la sauvegarde** : `TextView showProblems:` / `showProblems:version:` (objets `line message`, valables pour cette version du texte : `problems`, `problemRows`, `clearProblems`), ⚠ au bord droit de chaque ligne en cause (`drawProblemMarksOn:`), détail par Alt-T / survol même sans carte des types (`wantsHover` vrai s'il y a des marques). `TypeChecker summaryOf:` (« — types : ligne N : … (+k) ⚠ Alt-T »). Browser et MethodList : Ctrl-S marque tous les problèmes (`typeText:`, défaut vide de MethodList dans 94-tools). Éditeur : `TextEditor>>checkTypesOf:` après `writeTo:` d'un `.st` (pas un plan : texte commençant par `Outline title:`) : `checkSource:` par ToolJob, marques posées pour la version enregistrée (lignes du fichier). ChangesTool : `typeNote` (défaut vide dans 93-modeldiff) ajouté à la confirmation de « Appliquer au système vivant… », problèmes listés dans le texte ; `TypeChecker problemsOfChanges:` (méthodes ajoutées/modifiées ou commandes `compile:in:` des classes vivantes : `Change>>methodSource`, `liveOwnerOrNil`). Test : `tests/stl/69-typesave.st`. Étape 3, **annotations dans le Browser sans voir les pragmas** (système vivant ; `Browser showTypePragmas:` / menu « Montrer les pragmas de types » : affichés comme avant) : `TypeAnnotations strip: source` → `#(annotations texte)` (pragmas de typage de la méthode — `args: returns: return: arg:type: var:type: typeParams:`, `isTypePragma:` — retirés : toute la ligne s'ils l'occupent seuls, sinon le pragma et un blanc ; les autres pragmas et ceux des blocs restent), `restrictedTo: aMethodNode` (arguments et temporaires présents), `pragmaLines` (canoniques : `<typeParams:>`, `<arg: #x type:>` par argument, `<returns:>`, `<var: #t type:>`), `insertInto: texte` → `#(texte compilé TypeTextShift)` (lignes indentées comme la 2e après la ligne d'en-tête ; méthode sur une ligne : juste après le `[`) ; `TypeTextShift` (`none`, `linesAfter:count:`, `inlineAtLine:byte:size:` : `fullLine:`, `fullByte:line:`, `displayLine:`) ; `ShiftedTypeMap` (carte du texte compilé vue du texte affiché : bulles, problèmes). Browser (crochets de 94-browser, défauts sans effet : `displayedSource:selector:`, `sourceToCompile:`, `noteCompiled`, `refreshTypes`, `checkTypesPane`, `typeRowOpened:`, `acceptInferredTypes`, ivar `typeEdit` = `BrowserTypeEdit` (sélecteur, annotations, texte de référence, compteur de changements)) : `fullSourceOf:` (annotations seulement si le texte est la même méthode), bulles et marques ⚠ ramenées aux lignes affichées (`typeText:` vérifie le texte compilé régénéré). Volet **Types** (`#types`, Alt-Y, bouton de la barre, menu Affichage) : lignes `BrowserTypeRow` (résultat : `inferredResultOf:in:` ; arguments et temporaires : déclarations de la carte des types ; `proposal` = type inféré sauf any/never, `label` « | t : —   (inféré : Integer) »), relu au dessin quand l'édition change ; Entrée → invite préremplie (`setType:for:`, type invalide refusé, vide = retiré) puis `applyTypeEdit` (compilé tout de suite si le texte n'a pas changé, sinon « Types notés : Ctrl-S pour compiler ») ; menu « Accepter les types inférés » (résultat et temporaires sans type). Test : `tests/stl/69-typesbrowser.st`. Étape 5, **Workspace** : `checkBeforeEvaluating:from:` (crochet de 94-tools, appelé par `evaluate:` avec la ligne de départ de la sélection ou de la ligne) : `typeMapOfDoIt:` du texte évalué (variables de la session : type de leur valeur), problèmes (sauf syntaxe) marqués ⚠ sur les lignes du texte complet et recopiés dans la sortie (« ⚠ ligne N : … »), résumé dans la barre d'état ; jamais d'empêchement ; `TypeChecker enabled: false` coupe. `noteVariablesOf:` retient les variables affectées sans déclaration (`variables`) ; menu « Variables (types) » (`showVariables` : nom, `TyType ofValue:`, valeur). Test : `tests/stl/69-typesworkspace.st`. **Volet des variables** (`94-tools.st`) : à droite de l'éditeur et de la sortie (`WorkspaceVariablesPane` : titre « Variables (n) » + `NavList`, dans un `WorkspaceFrame` à corps remplaçable), une ligne par variable retenue par `noteVariablesOf:` (déplacée dans `94-tools.st`, appelée par `evaluate:transform:` avant l'évaluation), libellé `variableLabel:` (`nom = valeur` ; `nom : Type = valeur` avec 94-typestools), relu après chaque évaluation (`refreshVariables`) ; Entrée / clic = inspecter la valeur ; Alt-V / menu Affichage « Volet des variables » (`toggleVariablesPane`, coché). Test : `tests/stl/69-workspace-vars.st`. Étape 6, **erreurs et débogueur** (`99-debugger.st`) : `Debugger>>typeMapFor: cadre` (source de la méthode englobante dans sa classe ; do-it : `typeMapOfDoIt:` avec son receveur ; gardée par méthode), `typeAnalysis` (ligne `analysis` en haut de la fenêtre, `Label` couleur accent : doesNotUnderstand prévu par le vérificateur = un problème de la ligne courante du premier cadre qui cite `#sélecteur`, sinon « non prévu — receveur » + plage la plus large qui commence avec l'envoi ; autre erreur : premier problème de la ligne), variables (`variableLabel:` : valeur, type statique des déclarations de la carte, « ⚠ valeur T » si `isAssignable:` refuse le type de la valeur ; `noteFrameTypes:` à chaque cadre choisi), bulles dans le source (`typeSource:`). Test : `tests/stl/82-debugger-types.st`. Étape 7, **inspecteur** : `TyBytecodeInferrer class>>ivarWritesOf:in:env:into:` (`STORE_IVAR` (opcode 10) : rang → union des types écrits ; blocs analysés aussi, littéraux de `PUSH_BLOCK`), `TypeEnvironment>>inferredIvarTypesOf: classe` (méthodes de la classe et de ses superclasses : seules à pouvoir écrire dans une de ses instances ; nom → type élargi, absente = jamais affectée), `declaredIvarType:in:` (annotations lues, superclasses remontées), `TypeEnvironment class>>classNamed:` ; Inspector (crochets de 94-tools : `fieldLabel:`, `fieldText:`, `toggleInferredTypes`, ivar `inferredIvars`) : libellé `nom : T` (+ ⚠ si la valeur ne respecte pas le type), avec t ou le menu « (inféré : U | jamais affectée) » pour les variables non annotées ; vue de la valeur : « valeur : V — déclaré : T ⚠ … — écritures : U » puis le printString. Test : `tests/stl/69-typesinspector.st`. Étape 8, **complétion par type** : `TextView>>completeAtCaret` (Tab sans modificateur dans une vue qui a une source de types, après un nom commencé ; sinon Tab indente) : préfixe = lettres, chiffres et `_` avant le curseur ; receveur = ce qui finit juste avant (blancs sautés) si c'est un nom, un littéral, `)`, `]`, `}` ; sinon noms ; `TypeMap>>completionsAtLine:byte:prefix:` / `completionsAt:prefix:` (receveur : plus grande plage qui finit à sa position → `TypeEnvironment>>selectorsFor:` : sélecteurs de la classe vivante et de ses superclasses (`allSelectorsOf:`), côté classe pour un `TyMeta`, intersection pour une union (nil seul compté seulement s'il est seul), nil pour any → aucune complétion ; sans receveur : `namesWithPrefix:` = pseudo-variables, noms des plages (déclarations, variables de la session), classes si majuscule) ; `ShiftedTypeMap` ramène les positions (Browser) ; un candidat : inséré jusqu'au premier mot-clé + blanc ; plusieurs : préfixe commun (arrêté au premier `:`) et bulle (12 au plus, « … (+n) ») ; aucun : bulle « (aucune complétion) ». Test : `tests/stl/69-typescomplete.st`. **Le plan des types dans les outils est terminé** (8 étapes).

### Index des sélecteurs tenu à jour à chaque changement de classe
L'index de `TypeEnvironment` (`definersOf:` : sélecteur → classes et métaclasses qui le définissent ;
`subclassesOf:` ; base de `implementationsOf:…` et `classesUnderstandingAll:`) était construit en
entier (toutes les classes, ≈ 0,6 s réelles, ≈ 10 s virtuelles) et jeté à chaque compilation dans le
Browser (`forgetAnnotationsOf:`) ; il n'était en revanche pas invalidé par un fichier chargé, le
Deployer ou le Lisp (index faux jusqu'à la compilation suivante dans le Browser).
- Runtime : compteur `class-gen` (`st/10-object.lisp`, entier brut, pas une racine), incrémenté
  quand un sélecteur est ajouté à une classe (`class-add-method!` ; le remplacement d'une méthode ne
  compte pas) ou retiré (`class-remove-method!`), à la création d'une classe (`make-class`), quand
  une globale de classe est posée ou retirée (`global-define!`, `global-remove!`) et quand une
  superclasse change (changement de forme). Lu par `SystemDictionary>>classGeneration`
  (primitive 149, déclarée dans `84-typesprims.st` ; refusée dans un vat léger comme
  `primAllClasses`, repli `nil`). Ce n'est pas une primitive d'accélération : le seul moyen de savoir,
  sans tout relire, que la structure du code a changé, d'où que vienne le changement.
- `TypeEnvironment>>syncIndex` (appelé par `definersOf:`, `subclassesOf:`, `subtreeSize:`) : rien si
  la génération n'a pas bougé (ou est refusée : l'index reste tel quel) ; sinon `updateIndex` passe
  les classes (`primAllClasses`, sans tri) et ne relit que les côtés dont l'empreinte a changé
  (`indexStamps` : table des méthodes, remplacée quand un sélecteur est retiré ou qu'elle grandit ;
  nombre de méthodes, qui change à chaque ajout ; superclasse). Un côté est retiré de l'index d'après
  son ancienne table (les sélecteurs d'alors, plus ceux ajoutés depuis, absents des listes), puis
  réinséré à sa place dans l'ordre des classes (`rankOf:before:` : par nom, la classe avant sa
  métaclasse, l'ordre de `Smalltalk allClasses` qui remplace `classRank`) ; les côtés indexés non
  revus (classe retirée ou remplacée sous son nom) sont retirés. Un changement oublie les résultats
  qui en dépendent (`implementors`, `inferred`, `subtreeSizes`). `forgetAnnotationsOf:` et
  `inferEnabled:` ne jettent plus l'index.
- Mesures (CLI, temps réel) : construction ≈ 0,5 s (≈ 15 % de plus qu'avant, les empreintes de
  ≈ 1 400 côtés), mise à jour après l'ajout d'une méthode ≈ 30 ms (au lieu d'une reconstruction). Le
  test TUI `the_process_tool_shows_the_processes_of_another_vat`, qui construit l'index dans sa mise
  en place, a 5 s virtuelles de marge en plus.
- Test `tests/stl/38-typesindex.st` : ajout de sélecteurs des deux côtés, sous-classes,
  `classesUnderstandingAll:`, remplacement sans changement de génération, retrait de sélecteur,
  source chargé (`Smalltalk loadSource:`), classe retirée, et même résultat (ordre compris) qu'un
  index reconstruit de zéro.

### Épique #214, étape 0 : mesures (#215)
Avant d'ajouter de l'analyse, savoir où le typage est aveugle, ce qu'il coûte et combien il se trompe.
- Points de mesure dans le vérificateur (`84-typesverify.st`) : `TypeEnvironment>>stats` (nil hors
  d'une mesure : un test de nil seulement) reçoit chaque type rencontré, par genre : receveur et
  résultat de chaque envoi (`typeOfMessage:`), arguments de la méthode, lectures de variables
  d'instance (seulement celles de la classe vérifiée, sans type déclaré : `isUntypedIvar:`),
  affectations de temporaires sans type, résultats des méthodes, éléments des collections. Chaque
  `TypeProblem` a un genre (`kind`, d'après son message) : `syntax maybeNil notUnderstood argument
  result condition annotation assignment other`. Temps : `TypeStats>>time:during:` (les temps
  emboîtés sont retirés de celui qui les contient : l'inférence des résultats n'est pas comptée deux
  fois).
- `TypeStats` (`94-typestoolstats.st`, chargé après `94-typestools.st`) : `system`, `classes:`,
  `report`, `baseline` ; commandes `typecheck stats` et `typecheck baseline` ; `bench/types.sh`
  (rapport, puis comparaison à `tests/types/baseline.txt`, `--update`). Test :
  `tests/stl/94-typestats.st`.
- Mesures sur tout le système (1 013 classes, 17 016 méthodes, CLI, temps réel, une passe de
  6 min) :

  | genre | part de `any` |
  |---|---|
  | receveurs des envois | 56 % (58 575 / 104 414) |
  | résultats des envois | 68 % |
  | arguments des méthodes | 97 % (13 371 / 13 833) |
  | lectures de variables d'instance | 100 % (22 274 / 22 288) |
  | temporaires sans type | 62 % (7 752 / 12 542) |
  | résultats des méthodes | 53 % |
  | éléments des collections | 60 % |

  Temps : analyse (parser en Smalltalk) 60 s, vérification 211 s, inférence des résultats 83 s,
  annotations et index moins d'une seconde ; 354 s en tout (≈ 0,35 s par classe). Les plus lentes :
  `TextView` 12 s, `Sheet` 11,5 s, `Desktop` 11 s ; méthodes : `ObjectDB class>>compactLocked:`
  2,7 s, `Optimizer>>emit:in:depth:` 2,3 s. Une méthode revérifiée aussitôt prend 20 ms au lieu de
  170 ms la première fois (caches de l'inférence et des signatures). Profil d'une passe : le temps
  va aux tables (`Dictionary>>slotFor:`, `at:put:`, `grow`), à `classesUnderstandingAll:` (un parcours
  par receveur `any` qui reçoit plusieurs messages), à `inferredResultOf:in:` et au parser.
- Ligne de base : 229 problèmes (affectation 104, message non compris 80, nil possible 24, argument
  17, résultat 3, condition 1). **Tous classés à la main** (contexte de chaque ligne relu) :

  | cause | nombre |
  |---|---|
  | variable `pegR` du code généré des grammaires (une valeur de chaque genre dans la même variable) | 82 |
  | `nil` exclu par un invariant ou un test que l'analyse ne suit pas | 27 |
  | argument d'un gestionnaire `on:do:` typé `Exception`, pas la classe attrapée (`e line`, `e position`) | 22 |
  | `Number` sans ses opérations (abstraites, définies dans les sous-classes) | 16 |
  | `self`, `self new` d'une méthode héritée : la classe qui définit au lieu de la classe effective | 15 |
  | pas de rétrécissement par `isKindOf:`, `inheritsFrom:`, `respondsTo:` | 13 |
  | règle « type fixé par la première affectation » contre une conversion voulue (`asArray`, `abs`) | 11 |
  | tableau littéral hétérogène (`#('Left' -1 0)`) : un type par position manque | 11 |
  | `==` envoyé par une classe sans superclasse (mandataires : `FarRef`, `Promise`, `Mock`…) | 10 |
  | déclaration simplifiée que seule la surcharge rendrait juste (`Interval` d'entiers, `raisedTo:`) | 9 |
  | code réflexif (`numArgs`, `value:` sur `Object`, `super to:`) | 5 |
  | flot : test (`= -1`), bloc récursif non suivis | 3 |
  | méthode définie dans les sous-classes seulement (abstraite non déclarée) | 3 |
  | **vrais problèmes** | **2** |

  Les deux vrais : `WidgetGallery>>controlsPage` envoyait `selectedOption` à un `Select` (qui ne le
  comprend pas : `doesNotUnderstand:` au changement de la liste de la galerie ; corrigé en `value`),
  et `String>>substrings` déclaré `Array<String>` alors qu'il rend une `OrderedCollection` (déclaration
  corrigée). Ligne de base après correction : 227. Le vérificateur est donc **bruyant** (99 % de
  faux positifs sur le système entier) mais **aveugle** surtout : presque tous les arguments et toutes
  les variables d'instance sont `any`, d'où si peu de problèmes signalés. Ce qui en découle pour les
  étapes suivantes : le code généré des grammaires et les gestionnaires d'exception sont à traiter
  d'abord (près de la moitié du bruit) ; `self` côté classe, `Number`, les mandataires, le
  rétrécissement par `isKindOf:` sont des corrections locales ; les tableaux littéraux et la
  surcharge relèvent du langage des types (étape 5) ; les invariants de nil restent.
- Sur master avec l'agenda (b4ed852 : 1 032 classes, 17 507 méthodes ; mêmes parts de `any`) : 238
  problèmes. Les 12 nouveaux, tous de l'agenda, sont des faux positifs (8 nils exclus par un test des
  chiffres avant `asInteger`, 2 surcharges : `Date - Date` rend un entier, 1 `self new` d'une méthode
  de classe héritée, 1 gestionnaire `on:do:`, 1 première affectation) ; 3 ont disparu (`Number` mieux
  déclaré par l'agenda). C'est la ligne de base gardée.
- Commande reproductible : `./bench/types.sh` (≈ 6 min). Classement à la main refait par un script
  de règles (une règle par cause, appliquée à la ligne de base), relu ligne à ligne.

### Épique #214, étape 1 : vérification incrémentale et répartie (#216)
- **Cache des vérifications** (`84-typesverify.st`, `TypeEnvironment`) : `TypeChecker
  checkCompiled:selector:in:env:` (utilisé par `checkClass:`) garde les problèmes de chaque méthode
  compilée (classe → sélecteur → `{problèmes. dépendances. numéro. méthode}`). Une entrée vaut tant
  que sa méthode est la même, que chaque **dépendance** est toujours en place (méthodes dont un
  résultat inféré a servi, transitives : chaque résultat inféré garde les siennes, relevées par
  `recordDuring:` ; une dépendance remplacée oublie aussi les résultats inférés) et qu'aucun
  **changement noté** depuis son numéro ne touche ses **clés** ou celles de ses dépendances
  (sélecteurs et symboles des littéraux, blocs compris ; noms de la classe et des superclasses ;
  calculées à la demande et gardées par méthode, seulement quand il y a eu un changement). Changements
  notés (`noteChange:`, journal de 256 entrées, au-delà tout est refait) : structure (`updateIndex` :
  sélecteurs ajoutés, absents de l'index pour ce côté, et retirés, table remplacée ; classe créée,
  retirée ou déplacée : tout), annotations oubliées (`forgetAnnotationsOf:` : sélecteurs et nom de la
  classe ; tout si elle a `classTypes`), déclaration écrite hors de la lecture des annotations, et
  `inferEnabled:` (tout). La lecture des annotations à la première rencontre d'une classe ne note
  rien : son résultat ne dépend pas de l'ordre. Le remplacement d'une méthode ne change pas
  `classGeneration` : c'est la vérification des dépendances par identité qui le voit, d'où qu'il
  vienne (Browser, fichier chargé, grammaire, Lisp). `cacheEnabled:` coupe le cache ; `TypeStats`
  (mesures) ne s'en sert pas.
- Coût du relevé : 1,7 % d'instructions de la VM en plus sur 42 classes (9,13 G au lieu de 8,97 G ;
  une première version qui gardait aussi les clés de chaque dépendance coûtait 15 %). Résultats
  inférés rangés par classe puis sélecteur (plus de chaîne `Classe>>sélecteur` construite à chaque
  appel) ; résultat des messages reçus par une variable `any` gardé par variable et sélecteur dans la
  méthode (`receivedMemo`) ; sélecteurs en ligne testés seulement pour une initiale `i a o w t`.
- Mesures (CLI, temps réel, machine chargée : à ±20 %) sur 42 classes : 10 à 13 s la première
  fois, 6,5 s avec les résultats inférés déjà calculés, **0,15 s** avec le cache plein (rien n'a
  changé). Une méthode remplacée ne fait revérifier que ses appelants (dépendance) ; une méthode
  ajoutée, que les méthodes qui envoient son sélecteur.
- **Répartition** (`94-typestoolstats.st`, `TypeCheckRun`) : les classes en parts de travail voisin
  (nombre de méthodes, la plus grosse dans la part la moins chargée), chaque part vérifiée dans une
  VM enfant (`VmWorld new` : copie du système, index compris ; toutes les copies faites avant de
  lancer les évaluations), lignes fusionnées et triées : **mêmes problèmes** quel que soit le nombre
  de VM (test). `TypeStats classes:jobs:` fusionne les mesures (`exportData`, `merge:` : comptes,
  problèmes, temps additionnés, `wall` = temps écoulé). Tout le système (1 033 classes) : 110 s avec
  4 VM, 90 s avec 8 sur la machine de développement (16 fils, chargée) ; parts équilibrées (83 à
  92 s chacune). L'objectif d'une minute n'est pas atteint à froid : chaque VM refait l'inférence des
  résultats dont elle a besoin (172 s additionnées au lieu de 83 s dans une seule VM) ; la suite est
  le cache plein (une revérification de tout le système sans changement prend quelques secondes) et
  les faits partagés de l'étape 2.
- **Commande `st typecheck`** (`src/bin/st.rs`, `TypecheckCommand class>>cliRun:`, après les FILE) :
  `--all`, `--class C`, `--package P` (catégorie `P` ou `P-…`), `--jobs N` (4 par défaut), `--stats`,
  `--baseline F` (lignes `+` nouvelles, `-` corrigées, en comptant les répétitions ; code de sortie 1
  s'il y a des nouvelles), `--update` (réécrit `F`) ; erreur d'usage : code 2. `bench/types.sh` passe
  par elle (`TYPES_JOBS`). Shell : `typecheck stats` et `typecheck baseline` répartis aussi.
- Test `tests/stl/94-typescache.st` : entrée gardée, méthode appelée remplacée (revérifiée), méthode
  sans rapport gardée, sélecteur ajouté (seules ses envoyeuses), annotations oubliées, méthode
  elle-même remplacée, mêmes problèmes sans cache (avec `Date` et `Interval`), une, deux ou trois VM,
  mesures réparties, commande (ligne de base écrite puis comparée, nouveau et corrigé, erreurs
  d'usage). Cliquet `#serviceMethods` 786 → 789 (`cliRun:` : Transcript, `fs` : Fs,
  `evaluateParts:with:` : VmWorld).

### Épique #214, étape 2 : faits de type entre les méthodes (#217)
- **Base de faits** (`st/kernel/84-typeszfacts.st`, `TypeFacts`) : interprétation abstraite des
  bytecodes de chaque méthode et de ses blocs (`TyFlowInferrer`, sous-classe de `TyBytecodeInferrer`)
  sur un ensemble de classes (`TypeFacts on:`, `package:`, `system`). Faits : arguments de chaque
  méthode (union des types aux sites d'appel), résultat (avec ces arguments), variables d'instance
  (union des écritures et nil ; contenu d'une collection neuve d'après `add:`, `addFirst:`,
  `addLast:`, `at:put:`, `addAll:` ; blocs gardés), receveur possible à chaque site, appelées ; et
  l'origine de chaque fait (`originOfArg:of:`, `originOfIvar:in:`).
- **Monde clos, prudent** : un sélecteur est ouvert (arguments any) s'il est poussé comme donnée
  (`PUSH_LIT` d'un symbole, tableau littéral : `perform:`, actions, menus), envoyé par une méthode hors
  de l'ensemble (tous ses symboles littéraux, sans lire son code) ou par le runtime (liste prise dans
  `st/*.lisp`) ; un envoi à un receveur inconnu ou à plus de 8 classes met any aux arguments de
  toutes les implémentations du sélecteur (`sentToAny:`, sans contributions une à une : c'était le
  coût principal). Variables d'instance : any si aucune méthode de l'ensemble ne l'écrit (relevé
  des `STORE_IVAR` au départ) ou si sa classe a une forme fixée par le runtime. Une collection n'a un
  contenu que si toutes les écritures de la variable sont des `X new`/`new:` d'une même classe
  générique et que la variable ne s'échappe pas : étiquettes sur la pile abstraite ; une lecture
  consommée autrement que comme receveur d'une lecture ou d'un ajout connus (affectée, passée,
  rendue, à travers une jonction) s'échappe ; un message qui peut rendre la collection elle-même
  (`do:`, `yourself`, `copy`…) garde l'étiquette. Un bloc gardé dans une variable qui ne s'échappe
  pas a pour arguments ceux des `value…` envoyés à cette variable.
- **Dans une méthode** : temporaires suivies jusqu'à stabilité (passes, au plus 4, puis any : une
  écriture dans une boucle revient à la lecture d'avant), affectation sûre (ensemble des
  temporaires affectées sur tous les chemins, intersection aux jonctions ; sinon `| nil`),
  temporaire écrite par un bloc (`STORE_OUTER`) any, `self` remplacé par la classe aux frontières
  (écrit, passé) et par le receveur dans le résultat d'un envoi. Message non compris : never (l'envoi
  lève), sauf si la classe redéfinit `doesNotUnderstand:`. Primitive : son résultat déclaré en plus
  du code de repli. Deux défauts de l'inférence par méthode existante (affectation dans une boucle,
  écriture par un bloc) ne sont pas repris ici.
- **Spécialisation** (à la CPA d'Agesen, bornée) : à un site dont les types d'arguments sont plus
  étroits que l'union des appels (ou dont le sélecteur est ouvert), le résultat est celui de
  l'implémentation analysée avec eux ; un niveau, au plus 4 implémentations de 200 octets ; ses
  lectures comptent pour l'appelant.
- **Point fixe** sur une liste de travail : chaque analyse remplace les contributions de sa
  méthode (arguments de ses appelées, écritures, ajouts, échappées), un fait changé remet en file
  ses lecteurs. Budgets : unions de plus de 6 membres et types de plus de 3 niveaux élargis,
  12 analyses par méthode (au-delà : une analyse en lisant any partout, puis figée), temps
  (`timeLimitMs:` : base incomplète, refusée par l'environnement).
- **Incrémental** (`refresh`) : méthodes remplacées, ajoutées ou retirées depuis le calcul ; leurs
  faits et contributions retirés, les nouvelles lues et analysées, ceux qui lisaient les faits
  changés refaits (test : une méthode remplacée, moins de 8 analyses).
- **Usages** : `env typeFacts: f` (le vérificateur prend les arguments non déclarés, les variables
  d'instance non déclarées et les résultats dans la base ; sans nil pour les deux premiers : le nil
  initial d'une variable est partout et reste dans la base, `possibleNils` ; le nil d'un résultat
  seulement si l'inférence par méthode en voit un) ; `suggestionsFor:` (annotations), `callersOf:`,
  `calleesOf:`, `deadMethods`, `possibleDnus`, `possibleNils`, `anyShares` ; commandes du shell
  `typecheck facts`, `factsOf: 'P'`, `noFacts`, `suggest: Foo` ; `st typecheck … --facts`. La
  complétion et les bulles de type du Browser passent par le vérificateur : elles profitent de la
  base installée.
- **Contre l'exécution** (`verifyLive`) : valeurs des variables d'instance des objets vivants de
  l'ensemble (un parcours du tas par classe, `HeapWalker`), contenu des collections (200 éléments),
  classes vues à chaque site d'envoi (`CompiledMethod>>sendProfile` des méthodes traduites) ; les
  mandataires passent partout. Le test écrit une variable par réflexion depuis un do-it (hors du
  monde clos) : l'écart est signalé.
- **Classes abstraites** (vérificateur) : un message non compris par une classe abstraite (une de
  ses méthodes envoie `subclassResponsibility`) l'est si toutes ses sous-classes le comprennent ;
  `Number + …` n'est plus signalé (les faits en produisent souvent).
- **Performance** : `TyType>>printString` gardé (un type ne change plus : `=`, `hash`, `union:`
  s'en servent), mémos par passe (implémentations par classe et sélecteur, faits par sélecteur,
  signatures déclarées pour self, une classe, sa métaclasse, nil ; noms connus), `Set>>copy`
  remplacé (il partage son stockage, comme `Dictionary>>copy` : l'état des jonctions changeait).
- **Mesures sur tout le système** (`TypeFacts system`, 1037 classes, 17 762 méthodes) : 41 725
  analyses (2,3 par méthode), 19 min sur une machine chargée (≈ 27 ms par analyse, ouverture 6 s),
  aucune méthode figée ; arguments any 89,5 % (12 933 / 14 447 ; 97 % à l'étape 0), variables
  d'instance any 57 % (2 051 / 3 618 ; 100 %) ; 1 423 méthodes jamais appelées en monde clos (des
  points d'entrée : actions, tests, commandes), 244 DNU possibles, 543 nil possibles (à trier :
  étape 3). Trop long pour la CI ; par paquet, la base se calcule en secondes.
- **Mesures** : paquet Agenda (16 classes, 320 méthodes) : 630 analyses, environ 10 s (de 20 s
  avant les mémos ; les passes ne se répètent plus que pour une temporaire lue avant d'être
  réécrite) ; `st typecheck --package Agenda --facts` : les mêmes 9 problèmes que sans la base (un
  nil copié, `nil copy` de type `UndefinedObject`, en donnait 4 de plus : normalisé en nil).
- Tests : `tests/stl/94-typesfacts.st` (arguments, variables, contenu, blocs gardés, résultats,
  spécialisation, ouverts, receveur inconnu, mortes, DNU, nil possibles, origines, suggestions,
  vérificateur avec la base, `verifyLive` avec un écart provoqué, `refresh`, budget de temps) ; aussi
  sous `ST_JIT_THRESHOLD=1`. Cliquet `#serviceMethods` 789 → 790 (`verifyLive` : `Smalltalk gc`).

### Épique #214, étape 3 : couverture du noyau, mode strict (#218)
- **Mode strict** : `<typeStrict>` dans `classTypes` (`TyClassInfo>>strict`), ou un paquet par une
  déclaration (`env strictPackage: 'P'`, `env strict: 'Foo'`, copiés par `fork`). Le vérificateur y
  signale tout `any` implicite : argument sans type, variable d'instance lue ou écrite sans type
  (une fois par méthode), résultat ni déclaré ni inféré (autre que any). Genre de problème `#strict`
  (`TypeProblem>>kind`, `TypeStats problemKinds`). Pas pendant l'inférence d'un résultat.
- **Couverture** (`TypeCoverage`, `94-typestoolstats.st`) : par paquet, part des méthodes dont la
  signature est déclarée (pragmas ou déclarations à part, en remontant : celle que voient les
  appelants) et des variables d'instance déclarées ; sans vérifier (10 s pour tout le système).
  `typecheck coverage`, `coverageOf:`, `st typecheck --all --coverage`. Suivie en CI par le cliquet
  `tests/sunit/typecoverage.st` (planchers des paquets de base).
- **Déclarations tirées des faits** (`TypeFacts class>>declarationsFor:`, `typecheck declarationsOf:`) :
  deux bases sur le paquet, l'une en monde clos (arguments), l'autre aux arguments ouverts
  (`argsOpen` : résultats valables pour tout appelant) ; méthodes sans signature (en remontant), sans
  primitive ; une signature posée sur une classe vaut pour ses sous-classes (la recherche remonte) :
  laissée si une redéfinition non déclarée a un résultat qui ne s'y range pas (`Collection>>sum`,
  `Object>>size`, `Collection class>>with:` l'étaient) ; un argument qui peut être nil est déclaré
  any (le nil vu est souvent le nil initial d'une variable lue puis passée) ; variables d'instance :
  type des écritures, sans le nil initial (convention des déclarations écrites à la main), nil
  seulement s'il est écrit tel quel, et seulement si toute la hiérarchie est dans le paquet.
  Relues : 371 signatures et 19 variables d'instance (13 classes) pour les sept paquets de base
  (`st/kernel/84-typeskernelfacts.st`, `KernelFactTypes`) ; retiré : `String>>copyReplacing:with:`.
  Générer un paquet prend de 12 s (Nombres) à 68 s (Collections).
- Corrections trouvées en chemin : `inject: 0 into: [...]` liait `A` à Integer par la valeur
  initiale seule (le bloc passé n'a pas de type dans la base) : un paramètre qui est aussi le
  résultat d'un bloc attendu vaut any quand l'argument n'est pas un bloc typé ; l'inférence par les
  bytecodes (`TyBytecodeInferrer`) prend maintenant le type déclaré des variables d'instance
  (`classTypes`) ; une sous-classe hors de l'ensemble peut écrire une variable héritée (base de
  faits : hiérarchie fermée exigée) ; `self` rangé dans une temporaire fixe le type de la classe
  (`l := self. … l := l rest` n'est plus signalé) ; `inferredSigFor:` en mode « déclaré seulement »
  rend une `TySig` sentinelle au lieu d'un symbole (l'inférence voyait `Symbol` parmi les résultats).
- **Mesures** : couverture des méthodes des paquets de base, avant → après : Collections 41 → 69 %,
  Dates 43 → 75 %, Exceptions 36 → 53 %, Flux 47 → 82 %, Nombres 57 → 81 %, Objets 44 → 55 %,
  Texte 66 → 88 % ; variables : Collections 0 → 52 %, Exceptions 0 → 13 %, Nombres 0 → 17 % ; tout le
  système 8 → 10 %. Problèmes de tout le système : 238 → 216 (24 corrigés : les faux positifs de
  `Number` abstrait et de `self` dans une temporaire ; 2 renommés : `self` → `Number` dans
  `Number>>to:do:`), aucun nouveau ; ligne de base mise à jour.
- Tests : `tests/stl/94-typesstrict.st` (strict par la classe et par le paquet dans une copie de
  l'environnement, classe stricte entièrement typée sans problème, couverture, déclarations tirées
  des faits) ; `tests/sunit/typecoverage.st` ; le survol du Browser (`tests/tui.rs`) montre
  maintenant le type déclaré de `Set>>dict`.

### Épique #214, étape 4 : porte en CI et outils (#219)
- **Porte en CI** : job `types` de `ci.yml` : `./bench/types.sh` (tout le système, comparé à
  `tests/types/baseline.txt` : un problème nouveau fait échouer, code 1) ; sur une PR, la ligne de
  base ne peut pas avoir plus de lignes que celle de la branche visée. `--class` / `--package` avec
  `--baseline` ne comparent que les lignes des classes vérifiées (`classNameOfLine:`) : un paquet se
  compare à la ligne de base de tout le système sans que les autres paquets comptent comme corrigés.
- **Refactorings guidés par les types** (`st/kernel/94-typesrefactor.st`, `TypeRefactoring`) : les
  sites d'envoi d'un sélecteur sont classés par le type du receveur que donne la carte des types du
  vérificateur (`TypeChecker>>spanTypes`) : `#yes` (toutes les classes possibles sont la classe visée
  ou une sous-classe), `#maybe` (any, inconnu, protocole, union mêlée, superclasse de la classe
  visée), `#no` (homonyme d'une autre classe). `usesOf:for:` (usages par type, plus les symboles
  littéraux à revoir) ; `renameSelector:to:in:` renomme la famille (la classe et ses sous-classes qui
  le définissent) et les sites `#yes`, rend les sites `#maybe` et les littéraux ; le source est
  réécrit mot-clé par mot-clé (chaque mot-clé cherché entre la fin de la partie qui le précède et le
  début de son argument, hors commentaires et chaînes, comme mot entier ; cascades : après le
  message précédent). Renommer une variable d'instance n'a pas besoin des types (pas d'homonyme
  hors de la hiérarchie) et change une forme (migration des données) : pas fait ici.
- **Browser**, menu Types (système vivant) : « Problèmes de la catégorie… » (genre demandé : tous ou
  un genre, liste de méthodes avec leurs notes `ligne N [genre] : message`), « Usages par type »,
  « Renommer le sélecteur (types)… », « Faits de la méthode » (base installée, sinon celle de la
  catégorie de la classe : arguments, résultat, receveur de chaque envoi, appelants, appelées).
- Tests : `tests/stl/94-typesrefactor.st` (usages pour deux classes homonymes, renommage d'un
  sélecteur à un et à deux mots-clés, cascade, commentaire, homonyme et receveurs incertains
  laissés, erreurs ; menu du Browser par un bureau sans écran) ; `94-typescache.st` (comparaison
  d'une classe à la ligne de base d'un paquet).

### Épique #214, étape 6 : types aux frontières (#221)
- `st/kernel/84-typesboundary.st` : `TypeConformance` (une valeur vivante comparée à un type sans
  lui envoyer de message, contenu des collections suivies jusqu'à 200 éléments, mandataires
  acceptés ; tirée de `TypeFacts`, qui s'en sert), `TypedBoundary` (frontière nommée : arguments et
  résultats comparés aux **signatures déclarées** de la classe du receveur, jamais aux inférées ;
  variables d'instance déclarées ; appels par nom à des signatures données ; types C de GObject
  Introspection en types Smalltalk, `typeForC:`), `BoundaryTypeError` (frontière, sélecteur, quoi,
  type attendu, valeur, **responsable** : `#sender` pour un argument, `#receiver` pour un résultat).
- Frontières, coupées par défaut (aucun coût mesurable : `edge`, `dbtree`, `dbcodec` inchangés) :
  vat (`aVat checkTypes` : message du vat local et d'un lien CapTP vérifié dans le tour qui le
  traite, promesse cassée ; vat léger : vérifié à l'entrée **du côté de l'envoyeur**, parce que les
  noms de classes ne se résolvent pas dans un vat qui a sa table de symboles, résultat vérifié à son
  retour dans le vat appelant), bord (`anEdge checkTypes` : le mandataire compilé passe alors par le
  chemin générique, `isPlain`), RPC (`aChannel signature:args:result:` : avant l'envoi, à
  l'arrivée — l'erreur revient en `RpcError` à l'appelant — et au retour), FFI
  (`aSession signature: 'Gtk.Window.set_title' args: #('utf8') result: 'none'`), base objet
  (`aDb checkTypes: true` : un objet mal typé fait échouer le commit, rien n'est écrit).
- Pas fait : vérification statique des envois lointains (`x eventual sel: …` : le receveur est une
  promesse pour le vérificateur), schémas et migrations tirés des types des variables d'instance,
  paquets et recettes (#205, #208) et code proposé (#99), qui n'existent pas encore : ils se
  brancheront sur `TypedBoundary`.
- Test : `tests/stl/94-typesboundary.st` (chaque frontière, coupée puis active ; responsables).

### Épique #214, étape 7 : contrats à l'exécution (#222)
- `st/kernel/94-typescontracts.st` : `TypeContracts` (activé par classe, `enableClass:`, par
  paquet, `enablePackage:`, pour plusieurs à la fois, `enableClasses:`, le temps d'un bloc,
  `forClasses:during:`, puis `disableClass:`, `disableAll` ; shell : `typecheck contracts: Foo`,
  `typecheck contractsOff`). **Activation par recompilation**, comme les sondes : coupés, les
  méthodes sont les mêmes objets (coût nul, comptes d'instructions identiques). Activés, les
  méthodes qui ont une signature déclarée (en remontant ; jamais une inférée ; pas les primitives)
  sont recompilées par `StCompiler` depuis leur source réécrite : garde des arguments avant la
  première instruction, chaque `^` (dans les blocs aussi : la valeur prise avec ses parenthèses,
  les retours imbriqués réécrits dedans) et la fin de méthode (self rendu) ; installées par
  `primInstall:selector:` sans historique ni journal, avec la source de l'originale (les gardes
  sont sur les lignes existantes : lignes et débogueur inchangés). Toutes les versions sont
  compilées avant d'en installer une (le compilateur ne passe pas par les gardes : 171 s → 10 s
  pour les collections du noyau). La désactivation remet l'originale, sauf une méthode recompilée
  entre-temps.
- **Désignation du responsable** : `TypeContractError` (une `BoundaryTypeError`) avec `blame` :
  « l'appelant TcClient>>pay: » pour un argument (méthode du contexte appelant, celle qui contient
  le bloc pour un bloc), « la méthode TcAccount>>liar » pour un résultat. Mode `#log` : les
  violations notées (`violations`) au lieu d'être signalées. Une garde ne se vérifie pas pendant
  une autre (drapeau posé avant tout envoi) : les classes du noyau peuvent être gardées ; le
  contenu d'une collection : 8 éléments regardés par garde.
- Les sept paquets de base gardés d'un coup (1 000 méthodes environ) pendant un travail ordinaire :
  une violation, une vraie : `Behavior>>primInstall:selector:` déclarée `-> self` (déclaration de
  la primitive et de la base de faits) alors qu'elle rend la méthode, corrigée ; ensuite aucune.
- Tests : `tests/stl/94-typescontracts.st` (arguments, retours dans un bloc et en fin de méthode,
  self, primitive laissée, responsables, mode #log, remise, méthode recompilée entre-temps,
  forClasses:during:), `94-typescontractskernel.st` (paquets de base, aucune violation, 15 s).

### Épique #214, étape 5 : langage des types (#220)
Ajouts choisis d'après la ligne de base (216 problèmes après l'étape 4, tous des faux positifs
sauf ceux corrigés) ; les autres candidats ne retiraient rien de mesuré :
- **Paramètre de type tiré d'une classe passée en argument** : `E class` dans une signature
  générique lie `E` à la classe passée (`infer:against:` sur les métatypes, et dans une union).
  `on:do:` déclarée `<E: Exception> on: E class | ExceptionSet do: [:E | any] -> any` : dans
  `[…] on: StParseError do: [:e | e line]`, `e` est un `StParseError` ; un `ExceptionSet` ou une
  classe inconnue laissent `any`. **23 faux positifs retirés** (« Exception ne comprend pas #line »,
  `#position`, `#code`…), aucun nouveau ; `on: Error do: [:e | e line]` reste signalé (vrai).
- **Tuples** : un tableau littéral aux éléments de types différents est un tuple,
  `#('Left' -1 0)` : `(String, Integer, Integer)` (syntaxe nouvelle, relue à l'identique :
  `(A, B)` ; `(A)` reste un groupement) ; pour tout le reste un `Array` de l'union ; `at:` d'un
  indice littéral, `first`, `last` rendent le type de l'élément ; une variable qui le reçoit garde
  l'`Array` (`widen:` : une autre affectation pourrait changer la taille, jamais de faux type).
  **8 faux positifs retirés** (`Desktop class>>defaultActions`).
- Ligne de base : 216 → 185 problèmes. Non retenus : types littéraux de symboles, alias,
  intersections, surcharge, variance, utilisation avant affectation (aucun problème ni `any` de la
  mesure ne s'en va ; la plus grosse part restante, `pegR` des grammaires générées, 60 lignes, vient
  de la règle « type fixé par la première affectation », pas du langage).
- Test : `tests/stl/38-typeslanguage.st`.

### Épique #214, étape 8 : types et optimiseur adaptatif (#223)
- Le profil des envois ne voit que les sites déjà exécutés : un site d'une branche froide pendant
  la chauffe reste un envoi dans la version optimisée, qui n'est pas refaite quand la branche
  chauffe (une garde qui ne passe pas retombe sur l'envoi, sans désoptimisation). `Optimizer
  typeHints:` (variable partagée `TypeHints`, nil par défaut : rien ne change) donne à
  `chooseSites` les sites que le profil n'a pas vus (absents, ou vus sans classe : jamais
  exécutés) avec les classes de leur receveur ; ils sont inlinés comme ceux du profil, derrière
  leurs gardes de classe (le typage n'est pas sûr). Compte `#typedSites` dans `Optimizer stats`.
- `st/kernel/94-typesspeculation.st` : `TypeSpeculation` (`install:` une base de faits,
  `uninstall`) : les sites de la base de faits (mêmes pc que le profil), un type en classes
  concrètes (une classe sans sous-classe, ou la classe et ses feuilles, 4 au plus ; `Boolean` :
  `True`, `False` ; nil ignoré ; any, protocole, nom inconnu : rien).
- Mesure (`tests/sunit/optimizertypes.st`) : une méthode chauffée branche froide, puis la branche
  chauffe : sans types la méthode est refusée (rien à inliner), avec la base de faits le site est
  inliné (deux classes, gardes) : 1 095 038 → 494 075 instructions pour 1 000 tours (−55 %), mêmes
  résultats, garde qui ne passe pas correcte. Mais pour un retour rapide (`x [ ^x ]`) l'inlining
  derrière deux gardes coûte plus que l'envoi (380 851 → 441 944) : l'optimiseur fait déjà ce choix
  pour les sites du profil ; les types ne changent pas ses critères.
- Non fait : la chauffe des bancs longs n'est pas mesurée avec les types (base de faits de tout le
  système : 19 min ; les bancs tournent sans `TypeHints`, inchangés) ; aucune garde retirée (la
  base de faits n'est pas prouvée sûre : #98). Désoptimisations : aucune de plus par construction
  (sites typés derrière des gardes qui retombent sur l'envoi).

## Épique #258 : typage précis et rentable

### Étape 0 : temporaires typés par l'union de leurs affectations (#249)
- La règle « type fixé par la première affectation » (un temporaire sans type prend le type de sa
  première affectation non nil, une affectation d'un autre type est signalée) ne s'applique plus
  qu'en mode strict. Hors mode strict, le temporaire vaut l'union de ses affectations (élargies),
  comme un `let` TypeScript **sans valeur initiale** : un temporaire Smalltalk n'en a jamais.
- Pourquoi : les 104 signalements de la règle classés à la main à l'étape 0 de #214 étaient tous des
  faux positifs (variable `pegR` du code généré des grammaires, conversions voulues `asArray`,
  `abs`) ; la ligne de base en gardait 93.
- Le type inféré ne change pas (c'était déjà l'union, `TyBinding declared`) : seul le signalement est
  conditionné (`strict == true`), et la bulle dit « inféré : union des affectations ». Part de `any`
  des temporaires inchangée (61 %).
- Ligne de base : 185 → **92** (93 affectations retirées, aucun problème nouveau) : 43 messages non
  compris, 35 nil possibles, 11 arguments, 2 résultats, 1 condition.
- Tests : `tests/stl/38-typesfixed.st` (hors mode strict : rien ; classe `<typeStrict>` : la règle,
  avec nil, any et `<var:>`), sorties de la carte des types, des bulles, du débogueur et des faits.

### Étape 1 : flot des branches et des boucles, invariants écrits (#250)
- Mesure d'abord : les 35 `maybeNil` de la ligne de base ne venaient **pas** d'un « nil initial puis
  affecté sur tous les chemins » (l'analyse prévue dans #250 n'en aurait retiré aucun) ; un venait
  d'un défaut du flot, les autres d'un nil exclu par un invariant que rien d'automatique ne voit
  (`asInteger` d'une chaîne déjà vérifiée chiffre par chiffre, `locate:` dans les bornes, adresse de
  plan déjà résolue, glyphe de la plage tracée).
- **Défaut du flot** (`84-typesverify.st`) : les deux branches d'un `ifTrue:ifFalse:` étaient
  vérifiées l'une après l'autre, et la seconde partait de la fin de la première (fusionnée avec
  l'état d'avant) : dans `s isEmpty ifTrue: [s := nil] ifFalse: [s asSymbol]`, la branche fausse
  voyait le nil de la vraie. `branches:do:` : chaque branche (aussi `ifNil:ifNotNil:`) part de
  l'état d'avant et garde sa fin **exacte** (`restoreScope:exact:` : affectations et
  rétrécissements, sans ses propres variables) ; après, l'union des fins des branches qui ne sortent
  pas toujours.
- Ce défaut cachait le suivant : le corps d'une boucle en ligne (`whileTrue:`, `to:do:`) n'était vu
  qu'une fois, avec les faits de l'entrée, donc sans ce que le tour précédent avait affecté
  (`cur := nil. [… c = $| ifTrue: [cur := WriteStream …] ifFalse: [cur nextPut: c]]` : seul le nil
  était vu). `loop:over:` : si la boucle affecte une variable d'avant elle, un passage silencieux
  (problèmes, déclarations relevées et statistiques remis) donne l'entrée du vrai passage (l'entrée
  unie à la fin d'un tour) ; une boucle imbriquée dans un passage silencieux n'est vue qu'une fois.
- Déclaration : `Number>>to:do:`, `to:by:do:` donnent un `Number` au bloc (`1.5 to: 3 by: 0.5 do:`),
  `Integer` (pas entier) un `Integer`.
- Invariants écrits dans le code, sans changer le résultat d'une entrée valide : `ifNil:` avec l'erreur
  ou le retour que la méthode a déjà (`Time`, `Duration`, `ICalendar` : `^nil` ou `fail:` ;
  `PieceTable>>insert:at:`, `Integer>>asFloat`, `DesktopSteps>>press:` : erreur nommée au lieu d'un
  `doesNotUnderstand:` sur nil ; `BoxGlyphs` : rien de tracé), `OutlineTool>>followPlanLink:` (lien
  invalide : message), `GherkinGrammar>>cellsOf:at:` (une rangée commence par `|` : vérifié, la
  première cellule s'ouvre après lui), `AgendaTool>>applyForm:to:` (`start` posé dans les deux
  branches), `FontFace>>quadContour:into:` (point en attente à 0 tant qu'il n'est pas lu).
- Ligne de base : 92 → **55** (aucun problème nouveau) : 43 messages non compris, 9 arguments,
  2 résultats, 1 condition ; plus aucun nil possible.
- Coût : tout le système, 4 VM : 125 s → 171 s écoulées (vérification 221 → 322 s additionnées ;
  sans les passages des boucles : 263 s). Gardé : sans eux un corps de boucle lit les valeurs du
  premier tour seulement (faux positifs comme omissions).
- Tests : `tests/stl/38-typesflow.st` (branches séparées, union des fins, branche qui sort,
  rétrécissement gardé, tour précédent, un seul passage relevé), `tests/sunit/calendar.st`
  (événement d'un jour neuf créé par le formulaire).

### Étape 2 : ligne de base sous 50 (#251)
- Les 55 lignes restantes classées à la main ; causes communes devenues des règles
  (`84-typesverify.st`) :
  - `==` est un envoi spécial jamais cherché : compris de tout objet, même d'un mandataire sans
    superclasse (`FarRef`, `LightRef`, `MembraneRef`, `Promise`, `Mock` : 10 lignes) ;
  - rétrécissements dans la branche vraie : `x inheritsFrom: C` / `includesBehavior:` et
    `x superclass == C` (C classe nommée) donnent `C class` ; `x respondsTo: #sel` donne `any` ;
    dans la branche fausse de `isInteger`, `isString`… la classe est retirée de l'union (comme
    `isKindOf:`) ;
  - bloc récursif : dans `v := [… v …]`, le bloc voit `v` comme `any` (il sera le bloc), pas son nil
    d'avant.
- Déclarations : `Interval class >> from:to:by:` prend des `Number` (`1.5 to: 3`) ;
  `Integer>>raisedTo:` est `<N: Number> raisedTo: N -> N` (entier pour un exposant entier, flottant
  pour un flottant ; seul un exposant entier négatif donne une fraction).
- **Vrais défauts corrigés** : `SheetRange>>to:` d'autre chose qu'une colonne envoyait `super to:`,
  que `SequenceableCollection` ne comprend pas (`doesNotUnderstand:`) : erreur nommée de la formule ;
  `DataColumn>>valueIn:at:` envoyait `at:ifAbsent:` à toute `SequenceableCollection` (seuls `Array`
  et `OrderedCollection` le comprenaient : une rangée `Interval` ou chaîne échouait) :
  `SequenceableCollection>>at:ifAbsent:` ; `Desktop>>launch:` d'une classe qui n'est pas une
  application : message au lieu d'un `doesNotUnderstand:`.
- Code écrit sans ambiguïté de type : différences de dates par `days` (`Date - Date` et
  `Date - Integer` partagent un sélecteur), `aDateTime + (duration - 1 second)`, tables du scanner
  en paires `#(#(39 #scanString) …)` (un tableau plat alterné mêle entiers et symboles), test du
  débordement de `distributeDirty` par `isInteger`, chiffres hexadécimaux invalides d'une empreinte :
  `ImageFormatError`, bords de `BigText` vérifiés ensemble.
- Ligne de base : 55 → **11**. Restent, par cause :
  - constructeur de classe hérité (`X class >> c [ ^self new … ]` appelé sur une sous-classe) typé
    par la classe qui le définit (5 : `TextUndoBatch`, `RemoteWindow`, `ImageEditor on:` ×3) :
    l'inférence par bytecodes résout `self new` dans la classe qui définit ; garder `instance`
    symbolique jusqu'à l'appelant demande de reprendre la résolution des envois de
    `TyBytecodeInferrer` ;
  - message des seules sous-classes, gardé par `respondsTo:` ou `isTextual` sur `self`
    (`OutlineNode>>rename:`, `detailPaneIn:` : 3) : le rétrécissement ne porte que sur une variable ;
  - `ifNotNil:` d'`Object` accepte un bloc sans argument, que sa déclaration `[:self | any]` exclut
    (2) : il faudrait une union de types de blocs ;
  - `Object>>applyTo:` (étage d'un tube : tout ce qui comprend `value:`) : protocole implicite voulu.
- Tests : `tests/stl/38-typesrules.st` (chaque règle et les défauts corrigés).

### Étape 3 : base de faits tenue à jour (#252)

- Mesure d'abord (tout le système, 17 958 méthodes) : **20 à 22 min à froid** (45 000 analyses,
  2,5 par méthode : les arguments descendent des appelants, les résultats montent des appelées),
  8 à 13 s de préparation (index, sélecteurs ouverts). Le coût est réparti dans tout l'interpréteur
  de l'analyse (`pass:`, `step:x:y:`, envois, fusions) : aucun point chaud à retirer. Banc court
  pour profiler : `bench/realtime/typefacts.st` (un paquet de 200 méthodes, 20 s, préparation hors
  mesure ; `FACTS_PROFILE=1` : profil).
- Ce qui a payé, mêmes faits (lignes de `summary` identiques, vérifié sur deux paquets) :
  - spécialisations gardées par la base d'une analyse à l'autre (avant : par analyse, refaites à
    chaque visite de l'appelant ; elles faisaient 25 % du calcul) ; une entrée garde les faits
    qu'elle a lus (résultats, variables d'instance) et reste bonne tant qu'aucun n'a changé depuis
    (date de changement en analyses sur chaque fait) : −20 à −27 % de temps ;
  - longueur des bytecodes par table littérale (une suite de comparaisons à chaque bytecode) : −3 %
    d'instructions ;
  - ordre des analyses ascendant (appelées avant appelants, d'après les envois du code) : 876 → 867
    analyses seulement (les arguments redescendent de toute façon) ; gardé, il ne coûte rien ;
  - chemins rapides de `TyType union:` (un type, deux dont never, deux égaux).
- Tenue à jour : la base garde une copie de la table des méthodes de chaque classe (une compilation
  écrit dans la table en place tant qu'il y a de la place : comparer l'identité de la table ne
  suffit pas ; une table absente vaut un tableau vide, car un dictionnaire ne garde pas nil) ;
  `isStale` les compare case à case (0,36 s sur tout le système), `refresh` ne relit que les
  classes changées (et les classes nouvelles pour `TypeFacts system`), fait oublier à
  l'environnement de la base ses implémentations et résultats gardés (une méthode retirée y restait
  sinon) et vide les spécialisations gardées. `TypeEnvironment>>typeFacts` refait la base à la
  lecture si elle est périmée (garde contre la réentrance : pendant le calcul, la base telle
  qu'elle est). Tout le système : 2,6 à 5,4 s après une méthode ajoutée ou changée, 0,15 s sans
  changement.
- Pas fait, et pourquoi : la répartition dans des VM enfants (le point fixe est global : des bases
  par paquet fusionnées ne donnent pas les faits d'un calcul complet, et le dernier passage sur tout
  le système coûte autant qu'un calcul) ; la mise à jour en tâche de fond à chaque compilation (la
  lecture paresseuse suffit, et un processus de plus rendrait les tests moins déterministes) ; le
  critère « 3 min à froid » n'est pas atteint : il demande de réduire le nombre d'analyses ou le
  coût d'une analyse (des millions d'instructions), un autre chantier. L'image sauvée garde la base
  de l'environnement : le calcul à froid se fait une fois.
- Tests : `tests/stl/94-typesfacts.st` (base pas périmée sans changement ; méthode changée, ajoutée,
  retirée : périmée ; refaite à la lecture par l'environnement ; mêmes faits qu'un calcul complet).

### Étape 4 : spéculation par les types mesurée sur les bancs (#253)

- `Optimizer>>quickSite:classes:` : un site typé dont chaque appelée est un retour rapide
  (primitive négative) ou une valeur poussée puis rendue (`isPushReturn:`) n'est plus proposé :
  derrière ses gardes, il coûte plus que l'envoi (mesuré à l'étape 8 de #214). Les sites du profil
  ne changent pas. Test : `tests/sunit/optimizertypes.st` (`testQuickSiteNotProposed`).
- Mesure : dix bancs (collection, ocollection, dictionary, blocks, strings, numbers, sheet,
  grammar, stcompile, dbcodec), chacun dans son processus, deux fois : base de faits des paquets
  du banc calculée puis installée (`TypeSpeculation install:`), ou calculée seulement (même code
  chauffé) ; instructions du seul travail du banc (`instr-count`), sites typés, désoptimisations.
  **Aucun site typé sur aucun banc** (`#typedSites` = 0), aucune désoptimisation, instructions
  identiques à l'unité près (collection 2 870, strings 6 754 par unité, dans les deux cas) : un
  banc exécute toutes ses branches pendant la chauffe, le profil voit donc tous les sites chauds,
  et les types ne servent qu'aux sites jamais exécutés. (Lancés quatre à la fois, les comptes
  variaient d'un facteur jusqu'à 15 entre deux lancements pareils : le processus de l'optimiseur
  suit le temps réel ; mesurer un banc à la fois.)
- Décision : **pas activée par défaut**. Elle ne gagne rien sur les bancs, et l'activer demanderait
  la base de faits de tout le système (20 min à froid, étape 3). Elle reste utile, à la main, pour
  du code dont des branches chauffent après l'optimisation (−55 % dans `optimizertypes.st`).

### Étape 5 : gardes retirées là où la classe du receveur est prouvée (#254)

- Ce qui est **prouvé**, et pourquoi pas plus : `OptProof` (`85-optimizer.st`) interprète les
  bytecodes d'une méthode sur un seul fait, la classe exacte d'une valeur. Sources sûres quels que
  soient les appelants : `self` dans une classe sans sous-classe, les littéraux (`nil`, `true`,
  `false`, un bloc compris), les temporaires qui ne tiennent qu'eux (suivis le long du flot, avec le
  nil du début, point fixe sur les sauts ; une temporaire écrite par un bloc ne compte pas ;
  `PUSH_CONTEXT` : rien). Les arguments, variables d'instance et globales ne le sont jamais : les
  types déclarés ne sont pas des garanties à l'exécution (les contrats de l'étape 7 de #214 laissent
  passer en mode `#log` et ne se vérifient pas pendant une autre garde ; une variable d'instance
  s'écrit aussi par `instVarAt:put:` ou du code non strict). La preuve ne dépend donc ni du mode
  strict ni de la base de faits : elle est faite pour chaque méthode optimisée, et active par
  défaut.
- `Optimizer>>emitSite:depth:` : un site du profil dont la classe vue est la classe prouvée est
  inliné sans `TEST_CLASS`, sans saut ni envoi de repli (compte `#provenSites`). Les sites des
  appelées inlinées gardent leurs gardes (la preuve est relative à la méthode qu'on optimise).
- Hypothèses et ce qui les rompt : une sous-classe nouvelle qui redéfinit un sélecteur inliné
  installe une méthode d'un sélecteur des dépendances (le lien est défait) ; un changement de forme
  ou un become de classe défait tous les liens ; une sous-classe qui ne redéfinit rien d'inliné se
  comporte comme sa superclasse (mêmes variables d'instance en tête) ; une activation en cours garde
  son `self`, donc la preuve tient pour elle jusqu'à la fin.
- Tests : `tests/sunit/optimizerproof.st` (sites prouvés : self d'une feuille, self rangé dans une
  temporaire, littéral ; pas prouvés : argument, classe qui a une sous-classe, temporaire écrite par
  un bloc ; inliné sans garde : mêmes résultats, moins d'instructions que la même méthode gardée ;
  sous-classe qui redéfinit l'appelée créée pendant une boucle : l'activation en cours finit avec
  la méthode de la feuille, le lien est défait, la sous-classe voit sa méthode). Suites de
  l'optimiseur aussi sous `ST_JIT_THRESHOLD=1 ST_OPT_THRESHOLD=1`.
- Bancs (`bench/check.sh`, preuve active par défaut) : aucune régression ; dictionary −12 %,
  collection −10 %, identity −10 %, loop −3 %, les autres entre −3 % et +1 % ; référence mise à jour.

### Étape 6 : envois lointains vérifiés (#255)

- `EventualRef`, `FarRef`, `LightRef`, `Promise` deviennent génériques (`84-typesprims.st` :
  `Promise<T> wait -> T`, `Object eventual -> EventualRef<self>`). `TypeChecker>>farTargetOf:selector:`
  : un envoi à l'un d'eux, d'un sélecteur que sa classe ne comprend pas (il le transmet), est vérifié
  comme s'il était envoyé à `T` (sélecteur inconnu, argument contraire, mêmes messages que pour un
  envoi proche) ; le résultat est `Promise<R>` (`promisedTypeOf:` : une promesse de promesse est
  une promesse, ce qui type le chaînage). Sans type désigné (`FarRef` seul, `any`) : rien de
  vérifié, `Promise<any>`. Les signatures sont celles de l'environnement, les mêmes que celles de
  `TypedBoundary` (étape 6 de #214), connues des deux côtés.
- Ligne de base : 11 problèmes, aucun nouveau (aucune déclaration du noyau ne donne encore un type
  désigné à ses références lointaines : les vats du noyau restent `any`).
- Test : `tests/stl/38-typesfar.st` (sélecteur inconnu et argument contraire par `eventual`,
  `FarRef<T>`, `LightRef<T>` ; protocole du mandataire ; `FarRef` sans type ; types rendus :
  `Promise<Integer>`, chaînage, `wait`).

### Étape 7 : champs du registre tirés des types (#256)

- `DataRegistry>>registerTyped:` (`82-datareg.st`) : les champs viennent des déclarations
  `<ivar:type:>` de `classTypes` (classe et superclasses), lues par des miroirs en lecture seule
  (`LiveObjectMirror` : table des méthodes de la métaclasse, texte de la méthode), sans le compilateur ni `82-reflect.st` : le noyau réduit des
  conteneurs des plans (`OutlineSandbox kernelFiles`) s'en sert. Les noms de classes se résolvent
  par la classe, ses superclasses ou les classes déjà enregistrées (pas de `Smalltalk at:` : cliquet
  `#serviceMethods`).
- `OutlineSandbox defaultRegistry` : `Date` et `TaskWorkflow` (déclarations ajoutées :
  `Array<Symbol>`) passent par `registerTyped:` ; les nœuds gardent leurs champs à la main (types
  `String | nil` en commun, déclarés par le registre, pas par leurs classes).
- La base objet n'a pas de schéma déclaré (elle range les variables d'instance) : rien à tirer.
- Test : `tests/stl/38-typesdata.st` (même empreinte de forme que la déclaration à la main pour
  `Date` et `TaskWorkflow`, types représentables, superclasse, aller-retour, refus).

### Étape 8 : outils (#257)

- `TypeDeclarer` (`94-typestools.st`) : déclarations tirées de la base de faits, écrites dans le
  code (pragmas des arguments et du résultat manquants, `<ivar:type:>` ajoutés à `classTypes`),
  seulement les types utiles (ni `any` ni `never`) et seulement ce qui n'est pas déjà écrit ; après
  la compilation, les environnements oublient les annotations lues de la classe
  (`forgetAnnotationsOf:`), sinon la couverture et le vérificateur restaient sur l'ancien texte.
  Browser : « Déclarer depuis les faits » (menu Types, système vivant) pour la méthode choisie ou
  toute la classe ; base de l'environnement, ou calculée sur la catégorie de la classe.
- Recette : « Couverture des types » (menu Affichage) : `TypeCoverage` des paquets des tests choisis
  (ou de tous), un paquet « X-Tests » couvrant aussi « X » (`TestRunnerTool class >> packagesOfTests:`),
  dans un Workspace.
- Débogueur : « Vérifier les contrats et redémarrer » : `TypeContracts enableClass:` sur la classe de
  la méthode du cadre choisi, puis redémarrage de son appelant (`Debugger class >>
  contractsTargetOf:`), pour que l'appel refait passe par la méthode gardée ; le cadre lui-même si
  l'appelant est un do-it.
- Les initiales des nouvelles entrées sont uniques dans leur menu (D dans Types, C dans Affichage,
  V dans Exécution), vérifié par le test.
- Test : `tests/stl/38-typestools.st` (déclarations écrites et relues, rien de plus au second
  passage, vérification sans problème, couverture après déclaration, paquets des tests, cible des
  contrats, initiales, bureau : Browser méthode puis classe, Recette).

### Étape 5, suite : coût de la preuve (CI de la PR #271)

- La variante « marquage incrémental à petits pas » dépassait le cliquet de coût de l'optimiseur
  (`testOptimizationCostRatchet` : 15,9 millions d'instructions pour 15 au plus ; 14,1 en normal,
  8,0 sans `OptProof`). La preuve coûtait 6 millions, dont 3,3 pour `Behavior>>subclasses` (la classe
  de self est-elle une feuille ?), qui balayait toutes les classes par `Smalltalk primAllClasses` à
  chaque appel.
- `SubclassIndex` (`82-reflect.st`) : classes et superclasses en deux tableaux parallèles, refaits
  quand `Smalltalk classGeneration` change, gardés pour l'hôte seulement (un vat léger, qui ne voit
  que ses classes, recalcule sans rien garder). Un premier essai avec un `DomainLocal` cassait les
  sessions de conteneur : leur noyau réduit (`WorldSession class >> sandboxFiles`) a `82-reflect.st`
  sans `82-domainlocal.st` (CI : `99-worldtool.st`, conteneur mort sur un message non compris).
  Construction 2,3 millions une fois par génération ; une requête 0,4 à 1 million
  (avant : 3,2). Un dictionnaire coûtait plus cher à remplir (12,7 millions) que les balayages qu'il
  évitait. Tous les appelants de `subclasses` et `allSubclasses` en profitent.
- Cliquet : 11,0 millions en normal, 12,8 dans la variante. Plafond `#writtenClassVariables` 205 → 206
  (le cache, déclaré partagé), justifié dans `tests/sunit/inventory.st`.

## Épique #279 : types extraits par inférence

### Étape 0 : mesure de départ des any par origine (#272)

- `TypeFacts>>anyOrigins` / `anyOriginReport` (`84-typeszfacts.st`) : pour chaque argument (méthode
  sans primitive réelle ni signature déclarée ; les setters et retours rapides, à primitive négative,
  comptent) et chaque variable d'instance sans type écrit, pourquoi la base de faits donne `any`.
  Arguments : `analyseFigee`, `envoyeParLeRuntime`, `nommeCommeDonnee` (symbole poussé ou dans un
  tableau littéral, calculé à part : `computeOpen` met tous les littéraux des méthodes hors de
  l'ensemble, sélecteurs envoyés compris), `envoyeHorsEnsemble`, `argumentsOuverts`,
  `receveurInconnu`, `appelantPasseAny`, `elargi`. Variables : `nonEcriteDansEnsemble`,
  `sousClasseHorsEnsemble`, `valeurCalculee` (résultat d'un envoi), ou le genre de l'écrivain
  (`setter`, `initialisation` : appelée par une méthode de classe, `autre méthode`) suivi de
  l'origine de l'argument écrit (`argStoredBy:index:` : PUSH_TEMP suivi de STORE_IVAR).
  `appelantPasseAny` remonte la chaîne des appelants sur quatre niveaux jusqu'à une cause racine
  (approximation : les sites ne disent pas quelle expression est passée).
- Banc `bench/realtime/anyorigins.st` (12 à 35 s par paquet ; `PKGS`, `ANY_DETAIL`). Référence sur
  Agenda, Discussion, Tableur, Bureau-Composants : 1381 arguments `any` sur 1559 (89 %), 410
  variables sur 583 (70 %). Par cause racine, sur les 1791 :

  | Cause | Nombre | Part |
  |---|---|---|
  | envoyé hors du paquet | 990 | 55 % |
  | receveur inconnu | 311 | 17 % |
  | nommé comme donnée | 213 | 12 % |
  | valeur calculée (résultat d'un envoi) | 110 | 6 % |
  | appelant qui passe any, cause non trouvée | 109 | 6 % |
  | sous-classe hors de l'ensemble | 45 | 3 % |
  | runtime, non écrite | 13 | 1 % |

- Lecture : plus de la moitié vient du monde clos limité au paquet (l'API d'un paquet est appelée
  par les autres) ; les variables à setter héritent de la même cause. Pour l'inférence optimiste
  (#273) : un site hors de l'ensemble doit apporter ses types (base plus large, ou types statiques
  du site) au lieu de rendre l'argument `any` ; un receveur inconnu ne doit plus ouvrir son
  sélecteur pour toutes les classes. « Nommé comme donnée » mêle de vrais `perform:` et des
  homonymes (`#count:` nommé ailleurs) : à restreindre aux classes qui peuvent recevoir le symbole.
- Test : `tests/stl/38-typesanyorigins.st` (chaque origine sur un petit ensemble, cause racine
  d'une chaîne, rapport).

### Étape 1 : inférence optimiste pour proposer (#273)

- `TypeFacts>>beOptimistic` (mode proposition) : ce qui n'est pas vu ne compte pas. Un sélecteur
  envoyé hors de l'ensemble ou nommé comme donnée n'est plus ouvert (`opensSelector:` : seul le
  runtime ouvre encore), un envoi à un receveur inconnu n'élargit plus les arguments, une
  contribution `any` (appel, écriture) est laissée de côté s'il y en a d'autres (`unionSeen:`), une
  sous-classe hors de l'ensemble n'empêche plus de typer une variable. Un argument sans appel vu reste
  `never` (« non vu ») : pas de proposition plutôt qu'un faux type. Les drapeaux des sélecteurs
  ouverts, relevés à la création de la base, sont reposés par `beOptimistic`.
- Une base en mode proposition n'est jamais un fait : `TypeEnvironment>>typeFacts:` la refuse ; le
  mode normal est inchangé (mêmes chiffres qu'à l'étape 0, test).
- `TypeFacts class >> proposalsFor:` : la même base étendue aux classes qui appellent l'ensemble
  (méthodes qui envoient un de ses sélecteurs défini par au plus trois classes du système),
  rapport limité aux classes données (`reportOn:`). Agenda : 59 classes appelantes, arguments
  typés 41 → 72, variables 41 → 50, mais 238 s au lieu de 10 : outil hors ligne, pas le banc par
  défaut (`CALLERS=1`).
- Banc (`OPTIMISTIC=1`), quatre paquets, normal → proposition :

  | | Normal | Proposition |
  |---|---|---|
  | arguments typés | 104 | 436 |
  | arguments any | 1381 | 497 |
  | arguments non vus | 74 | 626 |
  | variables typées | 168 | 365 |
  | variables any | 410 | 117 |

  Les `any` restants viennent surtout d'appelants qui passent `any` sans cause trouvée et de
  receveurs inconnus des appelants ; les non vus, d'appels hors du paquet (base étendue, ou types
  observés à l'exécution : étape 2).
- Test : `tests/stl/38-typesanyorigins.st` (propositions sur un petit ensemble, refus par
  l'environnement, base avec les appelants).

### Étape 2 : types observés à l'exécution (#274)

- `TypeObserver` (`94-typescontracts.st`, à côté des contrats dont il reprend la recompilation) :
  le temps d'un bloc, les méthodes à arguments des classes données sont recompilées avec un
  prologue `TypeObserver note: id args: {…}` (source et lignes de l'originale gardées), puis les
  originales reviennent (sauf une méthode recompilée entre-temps) ; à la fin, les variables des
  objets vivants (`allInstances`, 1000 au plus par classe). Huit classes au plus par argument ou
  variable (au-delà : `any`) ; pas de note pendant une note. Coupé : aucune méthode ne change.
- `TypeFacts>>observed:` : en mode proposition seulement, le type observé est réuni au type vu
  (arguments par `argType:of:`, variables par `writtenTypeOfIvar:`, sans le nil observé d'une
  variable) ; ce qui ne vient que de l'exécution (rien de vu, ou `any`) est compté à part dans le
  rapport, recalculé au moment du rapport (le point fixe marquait des types encore incomplets).
- Banc `bench/observe.sh PAQUET SUITE` : la suite tourne dans le harnais (MemFs : les suites
  écrivent des fichiers, jamais la CLI), par un programme temporaire de `tests/stl` retiré ensuite.

  | Paquet (suite) | Arguments typés : normal → proposition → avec l'observation | Variables typées | Arguments non vus |
  |---|---|---|---|
  | Agenda (calendar) | 7 → 41 → 202 | 19 → 41 → 55 | 141 → 27 |
  | Tableur (sheet) | 30 → 172 → 244 | 33 → 81 → 85 | 73 → 41 |

  Arguments typés par l'exécution seule : 119 (Agenda), 59 (Tableur). Discussion et
  Bureau-Composants n'ont pas de suite à eux : pas mesurés.
- Test : `tests/stl/38-typesobserved.st` (classes notées, originales remises, plafond, variables des
  objets vivants, union en mode proposition seulement).

### Étape 3 : usages (#275)

- En mode proposition, `TypeFacts>>byUsage:required:key:` réduit chaque type proposé au protocole
  requis : les sélecteurs envoyés directement à l'argument ou à la variable dans le source
  (`sentByName:`, par l'AST, mémo par méthode) ; pour une variable, dans les méthodes de sa classe
  et de ses sous-classes de l'ensemble ; un argument rangé tel quel dans une variable (setter,
  initialisation) prend aussi le protocole de la variable. Une classe qui ne comprend pas un
  sélecteur requis est retirée (« réduite ») ; plus rien : `any` (« abandonnée », origine
  `incompatibleAvecUsage`) ; plusieurs classes : leur superclasse commune si elle comprend tout,
  sauf `Object` (« généralisée », marquée seulement si le type final change).
- Deux pièges trouvés sur Agenda et Tableur, qui abandonnaient des propositions justes :
  - un envoi gardé par un test de type (`aNode isCascade ifTrue: [aNode messages …]`,
    `x isString ifTrue: […]`) : une variable testée dans la méthode (`isX`, `isKindOf:`,
    `isMemberOf:`, `respondsTo:`, `class`) n'impose aucun protocole dans cette méthode ;
  - une classe abstraite (`Boolean` n'a pas `ifTrue:`) : comprendre, c'est le comprendre soi-même
    ou par toutes ses sous-classes (`TypeFacts class >> does:understand:`).
- Mesures (`bench/observe.sh`, mode proposition avec l'observation, avant → après les usages) :

  | Paquet | Unions de deux classes ou plus | Membres | Réduites | Généralisées | Abandonnées | Arguments typés |
  |---|---|---|---|---|---|---|
  | Agenda | 22 → 14 | 47 → 31 | 2 | 3 | 0 | 202 → 203 |
  | Tableur | 19 → 13 | 44 → 30 | 0 | 6 | 0 | 244 → 245 |

  Exemples : `ListView | PlannerView` → `View`, `SheetCellEdit | SheetGroupEdit | SheetStructEdit`
  → `SheetEdit`, `Fraction | Integer | SmallFloat64` → `Number`, `Integer | String` → `String`
  (l'entier ne venait que d'un test d'erreur). Le banc affiche chaque changement.
- Test : `tests/stl/38-typesusage.st` (réduction, abandon, généralisation, classe abstraite, classe
  testée, setter, mode normal inchangé).

### Étape 4 : validation des propositions (#276)

- `TypeProposals` (`94-typestools.st`) : les propositions d'une base en mode proposition (variables
  par `ivarDeclarationsOf:`, méthodes par `TypeDeclarer>>declaredSourceOf:`, c'est-à-dire la
  signature que donnera le code écrit, lue par `TypeChecker sigOf:`) sont posées une à une dans une
  copie de l'environnement (`TypeEnvironment standard fork`), en écrivant la signature ou le type de
  la variable et en notant seulement les clés touchées (`noteChange:` : le cache des vérifications
  ne refait que ce qui en dépend). Une proposition est retenue si les classes qu'elle touche n'ont
  aucun problème nouveau (clés sans les lignes, comptées) : la classe de la méthode (la méthode
  elle-même vérifiée avec ses pragmas) et les classes qui envoient son sélecteur ; pour une
  variable, sa classe, ses sous-classes et les expéditeurs de son accesseur. Retenue, elle reste
  posée (la suivante est validée avec elle) ; rejetée, l'environnement revient comme avant et le
  rapport donne le premier problème nouveau, avec son site.
- Coût : un premier essai revérifiait tous les expéditeurs (98 s pour cinq propositions : `run`,
  `count` sont envoyés par des centaines de classes) ; un sélecteur défini par plus de trois classes
  n'est revérifié que chez les expéditeurs de la base. Parcours du système une seule fois (index des
  expéditeurs des sélecteurs en jeu).
- Agenda (`bench/observe.sh Agenda calendar`, propositions avec l'observation et les usages) :
  223 retenues, 21 rejetées, ≈ 5 min dans un seul processus. Les rejets : surtout un nil possible
  (variable initialisée paresseusement, argument nil d'un test, `title -> String | nil` :
  l'épique #280), des classes de nœuds testées (`statement:` : `StMessageNode ne comprend pas
  #messages`, que les usages laissaient passer), `OrderedCollection<Character>` au lieu de `String`
  (résultat d'un `WriteStream` mal inféré), une durée prise pour une date (`alarmsFrom:to:`).
- Pas fait : la répartition dans des VM enfants (`st typecheck --jobs`) ; la validation dépend des
  déclarations retenues avant elle (ordre), ce qui la rend séquentielle par paquet. À reprendre si
  elle devient trop longue sur un gros paquet.
- Test : `tests/stl/38-typesproposals.st` (proposition contredite par un site hors de la base,
  rejetée avec ce site ; rien d'écrit dans le code ni dans l'environnement standard).

### Étape 5 : écrire les déclarations (#277)

- `TypeExtraction` (`94-typestools.st`) : base en mode proposition (avec un `TypeObserver` si on le
  donne), `TypeProposals` pour valider, puis les déclarations retenues écrites au choix :
  - dans le code (`writeToCode`) : chaque méthode recompilée avec ses pragmas (le texte que
    `TypeDeclarer>>declaredSourceOf:` a validé ; une méthode changée depuis n'est pas écrasée),
    `classTypes` avec les variables retenues seulement (`TypeDeclarer>>classTypesSourceOf:ivars:`) ;
  - dans une déclaration à part (`declarationsSourceNamed:`) : texte d'une sous-classe de
    `TypeDeclarations` (`env class: 'C' ivars: #(…)`, `sigs:`, `classSide:`), la signature
    imprimée relue par `TypeParser`.
- Outils : `st typecheck --extract (--package P | --class C) [--output F]` (aperçu et déclaration,
  rien de changé dans le code ; nom de la déclaration tiré du paquet : `Bureau-Composants` →
  `BureauComposantsTypes`), `typecheck extract: 'P'` au shell, « Extraire les types… » dans le
  menu Types du Browser (catégorie choisie ; calcul par `ToolJob`, aperçu dans un éditeur en
  lecture seule, puis l'invite du bureau « Écrire n déclaration(s) dans le code ? (o/n) ») ;
  initiale E unique dans le menu.
- Test : `tests/stl/38-typesextract.st` (déclaration à part relue, chargée et appliquée à un
  environnement neuf ; écriture dans le code et mêmes octets par `StCompiler` et par le compilateur
  actif ; commande de la CLI vers la sortie et vers un fichier ; shell ; Browser jusqu'à la
  confirmation).

### Étape 6 : conversion des paquets à setters (#278)

- Déclarations extraites, validées puis relues pour Agenda, Tableur, Bureau-Composants (avec les
  types observés pendant `calendar`, `sheet`, `widgetlook` : `EXTRACT=1 ./bench/observe.sh`),
  Discussion et Données-Registre (sans suite à eux : `st typecheck --extract --package`), dans
  `st/kernel/99-xtypesextracted.st` (une sous-classe de `TypeDeclarations` par paquet, une
  déclaration par ligne ; catégorie Types par le préfixe `99-xtypes`).
- Deux défauts de la validation (étape 4) trouvés par la ligne de base de tout le système, qui
  signalait 26 problèmes nouveaux au premier essai :
  - la copie de l'environnement gardait les résultats inférés des méthodes : déclarer une variable
    (`MarkdownViewer.rendered : Array<any> | nil`) changeait le résultat de son accesseur
    (`renderedFor:`), mais l'appelant était revérifié avec l'ancien. `forgetDerived` après chaque
    proposition posée ou retirée ;
  - les paquets étaient validés un à un et chaque proposition seule : vérification d'ensemble à la
    fin (`TypeProposals>>settle`, `togetherProblems` : toutes les retenues posées dans une copie
    neuve ; la retenue en cause d'un problème nouveau est rejetée, jusqu'à ce qu'il n'y en ait
    plus).
  Après régénération : Agenda 220 retenues / 24 rejetées, Tableur 303 / 42, Bureau-Composants
  554 / 37, Discussion 343 / 20, Données-Registre 66 / 0 ; un seul problème nouveau restait
  (`Object>>spill`, extension du Tableur sur `Object`, appelle `SheetSpill on: self` : `on:` est
  défini par beaucoup de classes, ses expéditeurs hors de la base ne sont pas revérifiés).
- Relecture : `SheetSpill class>>on:` élargi à `any` (ci-dessus), `DataType class>>oneOf:` à
  `Collection` (une seule collection vue dans le système, mais l'API prend toute collection). Le
  reste gardé : 124 signatures ont un résultat `any` (seul l'argument est utile : la signature
  écrite dans le code ou à part déclare aussi le résultat, comme un pragma `<args:>` seul).
- Mesures (`./bench/types.sh`, part de `any` par paquet : envois, temporaires, arguments,
  variables ; puis la couverture `st typecheck --coverage`) :

  | Paquet | any avant | any après | Méthodes déclarées | Variables déclarées |
  |---|---|---|---|---|
  | Agenda | 57 54 100 100 | 34 43 33 33 | 4 → 58 % | 0 → 66 % |
  | Tableur | 59 58 100 100 | 36 46 56 14 | 5 → 57 % | 0 → 81 % |
  | Bureau-Composants | 59 69 100 100 | 46 58 79 38 | 1 → 57 % | 0 → 56 % |
  | Discussion | 53 62 100 100 | 41 55 87 53 | 1 → 40 % | 0 → 52 % |
  | Données-Registre | 51 53 100 100 | 43 48 93 43 | 1 → 32 % | 0 → 51 % |

  Tout le système : arguments any 97 → 93 %, variables 99 → 91 %, receveurs 57 → 54 %. Ligne de
  base inchangée (11 problèmes, aucun nouveau). Planchers des cinq paquets ajoutés à
  `tests/sunit/typecoverage.st`.
- Ce qui reste `any` dans ces paquets : les méthodes appelées seulement par le runtime, nommées
  comme donnée (actions, menus) ou par des receveurs inconnus, et les rejets (surtout un nil
  possible : épique #280).
- CI de la PR #282 : `99-world-limits` démarrait un modèle de conteneur depuis toutes les sources du
  noyau dans un tas de 16 Mo (`World makeTemplate: 16777216`) ; avec les déclarations extraites
  (`99-xtypesextracted.st`, chargé aussi par un modèle refait depuis les sources) le noyau n'y tient
  plus (« conteneur mort : tas plein »). Le test prend 24 Mo, comme le modèle par défaut
  (`World template`, déjà à 24 Mo depuis l'agenda).

## Les types comme valeurs, étape 0 (#237, épique #236)

**Ce qui a été fait.** Un protocole d'exécution des types, hors du vérificateur, dans
`st/kernel/84-typesvalues.st` (paquet Types) :
- `TyType>>includes:` et `includes:self:` ;
- `<=` et `>=`, qui exposent `isAssignable:to:` de l'environnement standard ;
- la navigation : `typeArguments`, `baseName`, `elementTypes`, `argumentTypes`, `resultType`,
  `signatures`, `instanceType`, `components`, `referencedNames` ;
- `ResolvedType` (`resolved`, `resolvedIn:`) ;
- `TypeNameError`.

**Choix.**
- **Proche du vérificateur, pas de la conformité des frontières.** `TypeConformance`
  (`84-typesboundary.st`) est volontairement large : elle accepte les noms inconnus et les
  protocoles, et regarde au plus 200 éléments. `includes:` est stricte :
  - nil strict (`Object` exclut nil, comme `isAssignable:`) ;
  - erreur sur un nom inconnu ;
  - tous les éléments sont regardés ;
  - les protocoles sont vérifiés par sélecteur.
  Les mandataires restent acceptés sans message, faute de pouvoir les juger.
- **La classe d'une valeur est lue par `primClassOf:`** d'un miroir gardé, sans message à la valeur.
- **Le nom d'un `TyRef` est résolu une fois par nœud du type** (`IdentityDictionary`). Avant, une
  chaîne était hachée par élément : 18 µs par élément d'un `Array<Integer | nil>`, contre 6,5 µs
  maintenant pour `Integer`.
- **L'environnement standard n'est construit que pour un protocole nommé ou `<=`** (environ 1 s la
  première fois dans la CLI). Les classes se résolvent par les globales du domaine.
- **Aucun cache dans le type lui-même.** Il reste une valeur partageable ; le test
  `testIncludesLeavesTheTypeUnchanged` le vérifie. Le cache par classe des protocoles est dans
  `ResolvedType`.
- **Pas de gel par le runtime.** Il n'y a pas de primitive de gel pour un objet quelconque, et pas
  de nouvelle primitive. Les types sont immuables par construction.

**Mesures** (CLI, `bench`) :

| Cas | Temps |
|---|---|
| `isKindOf:` | 3,9 µs |
| `includes:` sur `Integer` | 6,5 µs |
| 10 000 chaînes, `Array<{ size -> Integer }>` | 157 ms |
| 10 000 entiers, `Array<Integer | nil>` | 196 ms |

Les bancs `collection`, `dictionary` et `gc` sont à leur ligne de base ou en dessous.

**Tests.** `tests/sunit/typevalues.st` (11 tests) :
- 60 cas d'appartenance sur tout le langage de types ;
- les types donnés en objets ou résolus ;
- self ;
- les noms inconnus ;
- une valeur qui se contient ;
- les mandataires ;
- le sous-typage, et son accord avec l'appartenance ;
- la navigation ;
- l'aller-retour par l'écriture canonique.

## Les types comme valeurs, étape 11 (#281) : `build:` et `with:`

**Ce qui a été fait.** `st/kernel/84-typesvaluesbuild.st` :
- `Object class >> build:` ;
- `Object >> with:` ;
- `Object class >> buildOnly` ;
- `ObjectBuilder`, qui refuse par `doesNotUnderstand:` tout ce qui n'est pas `champ: valeur` ; `set:to:` sert pour un nom pris par Object ;
- `BuildShape` : la forme lue des pragmas de `classTypes`, superclasses d'abord, avec types, défauts, obligatoires et types résolus par champ ;
- `BuildError`, qui nomme la classe et le champ.

**Choix.**
- **Remplissage par `LiveObjectMirror`**, sans setter.
- **Champs non déclarés** : nil à `build:`, recopiés tels quels par `with:`.
- **`validate` peut rendre un texte**, pour que le message d'un invariant nomme le champ, comme le demande l'issue.
- **Cache des formes** :
  - un `DomainLocal`, qui contient une table remplacée entière à chaque ajout et jamais modifiée en place, pour les processus concurrents ;
  - sans symbole dans les clés ;
  - l'empreinte de validité est la liste des méthodes `classTypes` de la chaîne (une méthode recompilée est un autre objet) et les noms des variables d'instance.

  Sans ce cache, un `build:` relisait `classTypes` par le parseur : 14 ms. Avec le cache et les types résolus gardés par champ : 0,28 ms.
- **Conflits de sélecteurs** : `build:` est déjà une méthode de classe de `Composite` et d'`OutlineSandbox`, dont les sous-classes gardent leur sens. `with:` d'instance est redéfini par `ClassHistory`.

**Non fait**, et dit dans le guide :
- `<frozen>` : il n'y a pas de primitive de gel d'un objet quelconque. En ajouter une change le contrat runtime ↔ image.
- La vérification statique des messages du constructeur.
- Les raccourcis générés (`withAge:`).

**Tests.** `tests/sunit/typevaluesbuild.st` (10 tests) :
- défauts et champs facultatifs ;
- champ obligatoire, champ inconnu ou non déclaré, valeur hors type ;
- invariants (texte et false) ;
- `with:` sans toucher l'original (aller-retour, champ non déclaré recopié, copie refusée) ;
- héritage ;
- `set:to:` ;
- `buildOnly` ;
- forme relue après une recompilation de `classTypes`.

## Les types comme valeurs, étape 1 (#238) : décodage et encodage par un type

**Ce qui a été fait.** `st/kernel/84-typesvaluesdecode.st` :
- **Lecteur JSON borné** (`Json parse:`, `Json print:` canonique, `JsonReader`). Il travaille sur les octets UTF-8 ; `\u` et les paires de substitution sont écrits en UTF-8. Le noyau n'avait pas de JSON.
- **CSV** (`Csv parse:`, `Csv print:`), selon la RFC 4180.
- **`TypeCodec`** : décodage et encodage selon le type, avec chemin, première faute ou toutes (`decode:ifInvalid:`), et bornes.
- **`TypedRecord`** pour les protocoles. `includes:` le reconnaît par ses champs, ce qui garantit que `t includes: (t decode: d)`.
- **Raccourcis** sur `TyType` : `fromJson:`, `toJson:`, `fromWire:`, `toWire:` (tables en paires triées), `fromCsv:`, `toCsv:`.
- **Instances des classes aux champs typés**, par `BuildShape` (#281). `BuildError` porte maintenant `problem`, la faute sans la classe ni le champ, pour un chemin lisible.

**Non fait** : `dbcodec` et les messages RPC. La base objet et le RPC ont leurs propres formats ; les y brancher est une suite possible. L'aller-retour sur des valeurs générées viendra avec l'étape 2.

**Fuzz.** Deux nouvelles cibles :
- `json` : `JsonError` seule ; l'écriture canonique se relit en elle-même.
- `typedecode` : neuf types, de l'enregistrement à `any`. Seules `JsonError` et `TypeDecodeError` sont permises ; la valeur décodée est dans le type ; l'encodage se relit au même encodage par JSON et par Wire.

Le premier tour a trouvé deux choses :
- `encodeAny:` écrivait les clés chaînes par `printString`, donc entourées de guillemets. C'est corrigé, avec un test.
- Sous `any`, Wire relit une table en paires. C'est une limite écrite.

Ensuite, 60 s de `json` et 90 s de `typedecode` n'ont rien trouvé.

**Corrigé au passage** (CI de la PR #412) :
- Le cliquet `serviceMethods` (828 > 827) : `ResolvedType` nommait `Smalltalk` ; il passe maintenant par `TypeEnvironment live`.
- La sortie de `99-recipetool` (242 unités).

**Tests.** `tests/sunit/typevaluesdecode.st` (11 tests) :
- l'exemple de l'issue ;
- le chemin de la première faute ;
- toutes les fautes ;
- champs absents et facultatifs ;
- instances (`build:`, invariant) ;
- scalaires, collections, tables et tuples ;
- allers-retours JSON et Wire ;
- encodage refusé hors du type ;
- CSV ;
- le lecteur JSON (échappements, refus) ;
- la profondeur bornée.

## Les types comme valeurs, étape 2 (#239) : générateurs, propriétés, fuzz des méthodes typées

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesgen.st` :
  - `TypeRandom` (xorshift128). `ReplicaRandom` est dans un paquet chargé après les types.
  - `Arbitrary` : génération et réduction selon le type.
  - `Property` et `PropertyFailure`.
  - `MethodFuzzer`.
- `TestCase>>forAll:check:` et `forAll:seed:check:` dans `99-xunit.st`.

**Choix.**
- **Symboles** : tirés d'un alphabet de cinq lettres, trois au plus, pour ne pas faire grandir la table des symboles.
- **Fractions** : `k + r/d` avec 0 < r < d. Le premier tirage, `n/d`, rendait parfois un entier, ce qu'a montré le test d'appartenance des valeurs générées.
- **Réduction des entiers** : moitiés, puis pas de 1 à 4, puis pas décroissants. Avec moitiés et pas de 1 seulement, `half:` (une fraction pour un impair > 10) s'arrêtait à 15, un minimum local ; il donne maintenant 11. Un négatif essaie son opposé, donc -1 et 1 se réduisent vers 1.
- **Réduction gloutonne** : premier candidat qui échoue encore, au plus 1000 pas.
- **`MethodFuzzer`** ne compte que les messages non compris et les résultats hors du type déclaré. Les autres erreurs sont souvent voulues (indice hors bornes) ; `reportErrors: true` les compte aussi.

**Critère de l'étape 1.** L'aller-retour encodage puis décodage tient sur des valeurs générées, par JSON et par Wire, pour 14 types : `testEncodingRoundTripsOnGeneratedValues`.

**Tests.** `tests/sunit/typevaluesgen.st` (11 tests) :
- valeurs générées dans leur type, pour 26 types ;
- même graine, même exécution ;
- tailles croissantes ;
- propriétés vraies ;
- contre-exemples minimaux pour des défauts volontaires (17, `'q'`, `#(-1)` pour un maximum faux, `#(1)`, un compte de solde 5) ;
- erreurs ;
- réduction dans le type ;
- `MethodFuzzer` : 11 et nil trouvés et réduits, rien pour une méthode juste ;
- intégration à `TestCase` ;
- absence de générateur ;
- allers-retours.

## Les types comme valeurs, étape 3 (#240) : facettes décrites par un protocole

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesfacet.st` : `Object>>restrictedTo:`, `TypedFacet` (`on:type:`, `stubOn:type:`), `TypedFacetHandler` (sur `ProxyPolicyHandler`) et `FacetViolation` (sous-classe de `ProxyAccessDenied`).
- `Edge on:type:`, qui pose la membrane transitive par-dessus la facette.
- `offer:as:` sur le lien d'un conteneur et sur le canal d'un nœud.

**Choix.**
- **La facette répond seule à `respondsTo:`**, avec les sélecteurs du protocole ; transmis à la cible, il dirait ce que la cible comprend. Pour `class` elle rend `TypedFacet` : la vraie classe désignerait l'objet caché.
- **`perform:`** se déballe et se vérifie comme le message nommé, y compris `perform:with:` imbriqué.
- **Résultats.** La cible rendue (`^self`) sort en facette du protocole du résultat s'il en a un, sinon en la facette elle-même. Un résultat de type protocole sort en facette.
- **Vérifications précalculées** par sélecteur à la création : `nil` pour `any`, la classe pour un nom simple (classe de la valeur lue par `primClassOf:`, `inheritsFrom:`), le type sinon (`ResolvedType>>value:in:`). Mesure de 45 000 à 37 000 instructions par envoi.
- **Vats légers.** Le `Smalltalk` d'un vat léger ne contient pas les classes du noyau, et `asSymbol` y rend le symbole du vat :
  - `ResolvedType>>resolveAll` résout tout le type à la création ;
  - `TypeEnvironment>>liveClassNamed:` cherche d'abord par `Symbol globalNamed:`.
  - Une facette faite par l'hôte et servie par le vat vérifie chaque message à l'arrivée, dans le processus du vat.
  - La souche (`stubOn:type:`) vérifie les arguments avant l'envoi et ne regarde pas les résultats (des promesses).

**Mesures** (`st --profile-evals`, 10 000 envois de `balance`) :

| | instructions par envoi |
|---|---|
| direct | 3 000 |
| `Proxy on:` | 6 000 |
| `Proxy on:allowing:` | 15 000 |
| facette | 37 000 |

**Tests.** `tests/sunit/typevaluesfacet.st` (14 tests) :
- aucun message hors du protocole ne passe, y compris par `perform:` (et `perform:` imbriqué), par `respondsTo:` ou par la réflexion (`instVarAt:`, `instVarNamed:put:`, `basicAt:`, `becomeForward:`, miroir) ;
- arguments et résultats vérifiés ;
- atténuation ;
- la cible ne s'échappe pas ;
- protocoles nommés ;
- refus d'un type qui n'est pas un protocole ;
- Wire ;
- composition avec un bord (révocation) ;
- interface d'un vat léger et souche.

## Les types comme valeurs, étape 4 (#241) : schémas, migrations et compatibilité tirés des types

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesschema.st` :
  - `TypeShape` : forme typée d'une classe, d'une déclaration ou d'une forme de base objet (`ofDbInfo:`) ; `problemsOf:` ;
  - `TypeShapeDiff` et `TypeShapeChange` : renommer, ajouter à sa place, retirer, élargir, convertir ;
  - le changelog et la `ShapeMigration` qui en découlent ;
  - `TypeConversion` ;
  - `TypeCompatibility` : signatures, protocoles, nouveau source d'une méthode avec ses appelants.
- `Deployer>>checkMethodsOf:` refuse une signature incompatible dont des appelants dépendent ; `allowIncompatibleSignatures` passe outre.

**Choix.**
- **Changelog.** Ses opérations structurelles (`add ivar … at k`) ne savent pas réordonner les champs gardés. La chaîne des images ne fabrique pas de valeurs hors des entiers et des constantes : une conversion d'une chaîne y serait une migration sémantique (`simulate`, `defer`). Une conversion ou un nouvel ordre passe donc par `migrate class`, avec la `ShapeMigration` de la différence déclarée par la classe de l'hôte.
- **Renommage deviné** seulement dans le cas sans ambiguïté : un champ retiré, un champ ajouté, même type déclaré, pas `any`.
- **Appelants.** Ils viennent de `TypeRefactoring>>usesOf:for:` : sites où le receveur est de la classe ou peut l'être. Une signature incompatible sans appelant passe : rien ne casse.
- **`RuntimeUpdate`** valide des fonctions du runtime en Lisp, qui n'ont pas de signatures typées : la compatibilité ne s'y applique pas.
- **`TypeEnvironment>>liveClassNamed:`** (correctif de l'étape 3) ne fait la seconde recherche, par le symbole du vat, que s'il diffère du symbole global. La double recherche doublait les `includesKey:` comptés par `99-appvat-probe` dans un vat.

**Tests.** `tests/sunit/typevaluesschema.st` (11 tests) :
- forme d'une classe ;
- opérations de la différence ;
- migration avec conversions ;
- conversions ;
- corpus de six changements de forme : le changelog produit est appliqué par la chaîne de migration sur une image construite (`ImageBuilder`), qui passe le vérificateur, avec les valeurs à leur place ;
- conversion par `migrate class` ;
- compatibilité des signatures et des protocoles ;
- refus d'un nouveau source avec ses appelants, et refus du `Deployer` ;
- forme d'une base objet typée par la classe vivante.

## Les types comme valeurs, étape 5 (#242) : filtrage par type et multi-méthodes

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesmatch.st` : `Object>>match:` et `match:otherwise:`, `TypeMatcher` (vérificateurs compilés, cache par site), `MultiMethod`, `TypeMatchError` et `MultiMethodAmbiguity`.
- Vérificateur (`84-typesverify.st`) : `typeOfMatch:`, pour le rétrécissement de chaque branche, l'union des résultats et l'exhaustivité ; `matchKeyType:` lit les clés (texte, `nil`, nom de classe).

**Choix.**
- **Vérificateurs compilés** : `#any`, une classe (nom simple), `UndefinedObject` (nil), ou le `ResolvedType` du type.
- **Cache.** Les clés en texte se cherchent une fois par site : sous le premier texte, avec tous les textes comparés par identité (un littéral garde la sienne). Le cache est un `DomainLocal`, plafond de `#stateClassVariables` 20 → 21. Le chercher à chaque branche (`DomainLocal`, verrou, dictionnaire) coûtait environ 9 000 instructions par branche.
- **Clés classes** (`Integer -> […]`), sans recherche : c'est la « compilation des cas simples en tests de classe ».
- **Tests.** Une classe se teste par `isKindOf:` (un mandataire répond pour ce qu'il désigne) ; nil par identité, et nil n'est d'aucune autre classe. La lecture sans message (`primClassOf:` d'un miroir gardé) demandait une variable de classe de plus.
- **Ordre des multi-méthodes.** Les cas sont rangés en ordre topologique à la définition : le premier applicable est le plus spécifique, puisque deux cas applicables qui se recouvrent sans que l'un domine ont leur intersection rangée avant eux. Comparer les spécificités à chaque appel coûtait 515 000 instructions ; c'est 40 000.
- **Méthode de renvoi installée** : elle désigne sa multi-méthode par un littéral patché, comme `MethodProxy`, sans registre.

**Mesures** (instructions par appel, trois branches) :

| | instructions |
|---|---|
| `isKindOf:` écrits à la main | 8 400 |
| `match:`, clés classes | 30 000 |
| `match:`, clés en texte | 45 000 |
| multi-méthode à quatre cas | 40 000 |

Le tableau des branches, avec leurs blocs, est reconstruit à chaque appel : environ 15 000 instructions.

**Tests.** `tests/sunit/typevaluesmatch.st` (9 tests) :
- ordre des branches et clés classes ;
- aucune branche et `otherwise:` ;
- rétrécissement et résultat dans le vérificateur ;
- filtrage non exhaustif signalé ;
- multi-méthode la plus spécifique ;
- ambiguïtés refusées à la définition, puis acceptées avec l'intersection ;
- protocoles structurels ;
- méthode installée.

## Les types comme valeurs, étape 6 (#243) : types raffinés

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesrefined.st` : `TyRefined` (base, texte du prédicat, bloc compilé au premier usage) et `TypePredicateError`.
- Grammaire des types (`84-types.st`) : la règle `type` accepte `union where [bloc]`. Le bloc est lu par une action équilibrée (`TypeGrammar>>predicate`) qui saute chaînes, commentaires et caractères.
- `includes:` (`ResolvedType>>value:in:`), le décodage, les générateurs et la réduction regardent d'abord `isRefined`.

**Choix.**
- **Délégation.** `TyRefined` répond aux questions de classification du vérificateur (`isRef`, `isUnion`, `members`, `name`…) par celles de sa base. Le vérificateur le traite donc comme la base sans rien changer de son côté.
- **Prédicat vérifié à la lecture**, sur l'arbre (`StParser parseDoIt:`) : noms libres, `^`, affectations, liste des sélecteurs qui modifient ou écrivent. Il est compilé par `Compiler evaluate:for:` au premier usage, donc plafond de `#serviceMethods` 827 → 828. `StLoader evaluate:` prend le verrou du chargeur, que tient le chargement d'un fichier pendant que le harnais lance ses tests : les tests attendaient sans fin.
- **Générateurs** : filtrage borné, 200 essais avec des tailles qui varient. Au-delà, `ArbitraryError`.

**Correctifs de l'étape 5** (CI) :
- `Expectation>>match:` (critère du framework de tests) héritait de la signature déclarée pour `Object>>match:` : 30 problèmes de typage. Il a maintenant sa propre déclaration, et `BlockClosure` remplace `Block` dans la signature de `match:otherwise:`.
- La complétion du shell `ls mat` n'est plus unique (`match:`, `matching:`) : le test complète `ls matchi`.

**Tests.** `tests/sunit/typevaluesrefined.st` (7 tests) :
- syntaxe et écriture canonique, y compris des crochets dans une chaîne ou un caractère ;
- appartenance ;
- prédicats non clos ou à effets refusés ;
- décodage, avec le chemin de l'élément fautif ;
- générateurs qui respectent le prédicat, budget borné ;
- réduction dans le type raffiné ;
- le vérificateur voit la base.

## Les types comme valeurs, étape 7 (#244) : interfaces générées

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesform.st` :
  - `TypedForm`, `TypedFormField` : un champ par variable déclarée (`BuildShape`), son genre de saisie tiré du type ;
  - `TypedReader` : DSL typé relu sans exécution.
- `TypedFormDialog` (`93-dialogs.st`) : sous-classe de `FormDialog`, une saisie validée au fil de la frappe (`Input validator:`), des cases à cocher. OK passe par `apply` ; un refus garde le dialogue ouvert avec le message.
- Tableur :
  - `Sheet>>column:type:`, `errorOf:column:` ;
  - nouvelle variable `columnTypes`, paresseuse : les feuilles existantes restent valides ;
  - `SheetTool` montre le refus par `desktop message:`.
- Inspecteur : `setField:to:` refuse une valeur hors du type déclaré.

**Choix.**
- **La validation reste celle des constructeurs.** Le formulaire ne fait que lire les textes (`read:`, puis `includes:`) et renvoie la construction à `build:` / `with:`. Champs obligatoires, valeurs par défaut et invariant `validate` restent à un seul endroit.
- **Un message par cause** : « nombre attendu », « true ou false attendu », « prédicat faux : … », « Classe au lieu de T ».
- **Le DSL** reprend le principe des lecteurs de l'agenda et des présentations : arbre de `StParser`, messages autorisés, valeurs littérales, budget. Il n'accepte que les noms des champs, donc vaut pour toute classe déclarée.
- **Non fait** : les champs typés propres aux DSL de l'agenda, des plans et des présentations, qui ont déjà leurs vérifications. `TypedReader` couvre les classes déclarées.

**Tests.** `tests/sunit/typevaluesform.st` (8 tests) :
- genres tirés des types ;
- nouvelle instance éditée sans code, sous-formulaire compris ;
- messages de refus ;
- copie modifiée ;
- dialogue (refus puis OK) ;
- DSL : aller-retour et six textes refusés ;
- colonnes typées du tableur ;
- refus de l'inspecteur.

## Les types comme valeurs, étape 8 (#245) : fournisseurs de types et synthèse

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesprovider.st` :
  - `TypeProvider` : CSV, JSON, SQL vers un protocole, déclaré par `declareProtocol:` dans `TypeEnvironment standard` ;
  - `TypeSynthesis` et `TypeSynthesisCandidate`.
- Vérificateur (`84-typesverify.st`) :
  - `decodedTypeOf:ifNone:` donne au décodage par un type écrit (`'T' asType fromCsv:`…) le type `T` (`Array<T>` pour un CSV) ;
  - `selectorsOfMember:` complète par les messages d'un protocole, écrit ou nommé. Avant, un protocole nommé retombait sur les sélecteurs d'`Object`.

**Choix.**
- **Un type fourni est un protocole nommé**, pas une classe engendrée. Les décodeurs rendent déjà des `TypedRecord` qui le respectent, et rien n'est ajouté au système de classes.
- **Inférence par descriptions fusionnées** (genres, objet, tableau). Une clé absente d'un des objets d'un tableau rend le champ `| nil`. Un tableau vide n'apprend rien (`any` s'il n'y a rien d'autre).
- **SQL** : seulement `CREATE TABLE`. `NOT NULL` ou `PRIMARY KEY` excluent nil ; les contraintes de table sont ignorées.
- **Synthèse** :
  - les signatures déclarées servent d'index ; la recherche par signature de #235 n'est pas faite, son index la remplacera ;
  - profondeur 1 par défaut, 2 sur demande, avec les étapes intermédiaires regroupées par type ;
  - un candidat n'est montré qu'après le vérificateur et les générateurs ;
  - les sélecteurs dangereux sont écartés par mots, faute d'un effet déclaré.
- **Non fait** : le fournisseur d'un fichier de l'agenda (le DSL de l'agenda a déjà ses classes) ; les propositions de code de #99.

**Tests.** `tests/sunit/typevaluesprovider.st` (8 tests) :
- type d'un CSV ;
- type déclaré : décodage, accès typé vu par le vérificateur, complétion au Workspace ;
- en-têtes renommés ;
- exemple JSON (fusion, imbrication, décodage refusé) ;
- schéma SQL ;
- textes non fiables bornés ;
- synthèse `String -> Integer` avec exemples ;
- candidats vérifiés et testés.

## Les types comme valeurs, étape 9 (#246) : représentation choisie par le type

**Ce qui a été fait.**
- `st/kernel/84-typesvaluesstorage.st` : `TypedArray`, une sous-classe d'`ArrayedCollection` aux représentations `#string`, `#bytes` et `#general`, avec une bascule à sens unique.
- `Array class >> ofType:new:` et `ofType:withAll:`.

**Choix.**
- **En Smalltalk**, sans primitive nouvelle (préférence de l'utilisateur), sans changement de la disposition des objets : le contrat de l'image et la migration hors ligne ne changent pas.
- **Pas de représentation en mots** pour les entiers ou les flottants. Les entiers courts et les flottants courts sont immédiats dans cette VM : un `Array` les garde déjà sans les emballer, et des mots de 64 bits ne prendraient pas moins de place. Le gain n'existe que pour les éléments plus étroits qu'un mot : caractères et octets, 8 fois moins de mémoire.
- **La représentation n'est jamais inférée** des faits de #217, et l'optimiseur (#223) ne la spécialise pas. Sans gain en temps, ce serait prématuré.

**Mesures** (instructions de la VM par tour d'une boucle `at:put:` puis `at:` sur 100 éléments).

| Configuration | `Array` | `String` | `TypedArray` (`#string`) |
|---|---|---|---|
| JIT et optimiseur coupés | 2 536 | 4 900 | 12 000 |
| Régime par défaut | 940 | ≈ 0, boucle optimisée | 8 400 |

- La mémoire est 8 fois moindre pour `#string` et `#bytes`.
- Le temps est plus long : un envoi de plus par accès, et l'optimiseur ne met pas en ligne les accès au stockage d'un `TypedArray` comme ceux d'un `String`.
- Le critère de l'issue (« gain en temps ») n'est donc pas atteint. Il demanderait que l'optimiseur spécialise les accès d'un `TypedArray` selon sa représentation (gardes sur `kind`), ou une représentation tenue par la VM, c'est-à-dire une primitive : cela reste à décider.

**Banc `composite`** (+3,4 % en CI depuis l'étape 7, référence 1 957, CI 2 024).
- Analyse :
  - le montage du composite coûte pareil (environ 8 700 instructions) dans les deux constructions ;
  - avec un cache vide, l'étape 6 et l'étape 8 comptent pareil (713,7 M contre 711,2 M instructions) ;
  - dans l'enchaînement de `check.sh`, l'étape 6 tombait sur des choix plus favorables de l'optimiseur adaptatif : 22 000 envois mis en ligne de plus. Ses échantillons tombent à des comptes d'instructions précis, et tout changement du noyau les décale.
- Le code du banc et ce qu'il appelle n'ont pas changé.
- La ligne de la référence est mise à 2 024, si l'utilisateur l'accepte.

**Tests.** `tests/sunit/typevaluesstorage.st` (6 tests) :
- représentation choisie par le type ;
- bascule à la première valeur hors représentation, avec le même contenu ;
- protocole d'`Array` (bornes, `collect:`, `inject:into:`, `copy`, `=`, `hash`, écriture) ;
- `become:` ;
- gain de mémoire ;
- passage par les types (`includes:`, `encode:`).

## Les types comme valeurs, étape 10 (#247) : guide

**Ce qui a été fait.**
- Le guide est le chapitre « Les types comme valeurs » de `docs/types.md`, écrit au fil des étapes : une section par usage, et un sommaire en tête (usage, section, point d'entrée).
- `tests/sunit/typevaluesguide.st` (10 tests) exécute un exemple de chaque usage, avec une classe aux champs déclarés : appartenance, générateurs, facette, formes, filtrage, types raffinés, formulaires et DSL, fournisseurs et synthèse, représentation, décodage et constructeurs.

**Non fait** (à reprendre dans une épique d'outils) :
- les commandes du shell et les entrées du bureau propres à chaque usage. Les formulaires ont leur dialogue, le tableur ses colonnes typées, l'inspecteur son refus ; il n'y a pas de menu dédié ;
- le tutoriel dans l'image.

## Le nil, étape 0 (#495, épique #280) : recensement de l'initialisation

**Ce qui a été fait.**
- `InitCensus` (`st/kernel/84-typeszinit.st`) classe chaque variable d'instance du système d'après les bytecodes, sans inférence :
  - `#constructed` : écrite par l'initialisation de tous les constructeurs de la classe ;
  - `#partly` : par certains constructeurs seulement ;
  - `#lazy` : par son accesseur sans argument, qui la lit aussi (`^x ifNil: [x := …]`) ;
  - `#optional` : par d'autres méthodes seulement, donc nil après la construction ;
  - `#neverWritten` : par aucune méthode (runtime, réflexion, décodage).
- Un constructeur est une méthode de classe qui envoie `new`, `basicNew`, `new:` ou `basicNew:` à `self` ou à `super`, puis envoie des messages à l'objet neuf ou le rend. Le parcours suit la pile et les temporaires, donc il voit `^self new setX: x`, la cascade `self new a: x; b: y; yourself` et `| o | o := self new. o a: x. ^o`. Une création qui atteint un autre constructeur (`new` redéfini, `super new` d'une superclasse) en reprend les entrées. L'initialisation est faite des méthodes d'entrée et, en remontant, de leurs envois à `self` et à `super`.
- Une classe qui définit ses propres constructeurs n'est jugée que sur eux. Sinon, `Collection class>>with:` rendait `Interval` « partiellement initialisée ».
- Le banc `bench/realtime/initcensus.st` donne le rapport par paquet (`INIT_DETAIL=Paquet` : les variables nil après construction de ce paquet). La suite `tests/sunit/initcensus.st` a une petite classe par catégorie et par forme de constructeur.

**Mesure** (master d66103f2, environ 17 s en temps réel). Sur 4557 variables d'instance :

| Catégorie | Nombre | Part |
|---|---:|---:|
| `#constructed` | 2614 | 57 % |
| `#partly` | 443 | 10 % |
| `#lazy` | 91 | 2 % |
| `#optional` | 1340 | 29 % |
| `#neverWritten` | 69 | 1,5 % |

- 387 variables sont dans des classes sans constructeur reconnu : `Process` et les classes du runtime, ou des objets décodés et créés par `basicNew` ailleurs.
- Le constat de l'épique (1074 variables sur 3654, 29 %, « écrites mais ni à l'initialisation ni paresseusement ») correspond à `#optional` : 1340 sur 4557, encore 29 %.
- Nil après la construction (`#optional` + `#partly`) : 1783 variables, 39 %. Les paquets les plus touchés : Discussion 129 sur 205, Compilateur-Optimiseur 116 sur 235, Base objet 114 sur 336, Bureau-Composants 104 sur 225, Plans 101 sur 156, Système-Images 95 sur 291.

**Limites, pour les étapes suivantes.**
- Le classement ne regarde pas les chemins : une variable écrite dans une seule branche de l'initialisation compte comme écrite. C'est l'affectation définie de l'étape 2 (#497).
- `#partly` mélange deux cas : un constructeur commode qui laisse une variable à nil, et un état vraiment optionnel.
- Une écriture de nil compte comme une écriture.

## Le nil, étape 1 (#496) : constructeurs reconnus et typés

**Ce qui a été fait.**
- La reconnaissance des constructeurs (`InitCensus`) suit :
  - l'atteignabilité : le code après un retour ou un saut n'est atteint que par un saut, et la pile y est reprise à la cible. Sans elle, le `RETURN_SELF` que le compilateur laisse après un `^…` final comptait comme un retour de la classe ;
  - les appels d'un autre constructeur de la classe : `with: e [ ^self withAll: {e} ]` reprend les entrées de `withAll:` et y ajoute les messages envoyés à son résultat ;
  - le pragma `<constructor>`, lu dans le source, pour les formes qu'elle ne voit pas : sous lui, une création envoyée à n'importe quel receveur (`IcWith basicNew`) donne l'objet neuf.
- Ce que rend chaque retour est noté : l'objet neuf, `self`, le résultat d'un message à l'objet neuf, ou celui d'un appel. `returnsInstance:for:` dit si un constructeur rend toujours l'objet construit. C'est le cas quand chaque retour rend :
  - l'objet créé ;
  - ou le résultat d'un message dont la méthode rend toujours `self` (`setX:y:` sans `^`, `yourself`) ;
  - ou celui d'un constructeur de la classe qui l'est aussi.
- **Type du résultat** : un constructeur reconnu dont le résultat n'est pas écrit (`any`, même quand ses arguments sont déclarés) rend `instance` (`TypeEnvironment>>constructorSig:onClass:`), comme `InstanceType` en TypeScript. `instance` est substitué par la classe receveuse, donc aussi par une classe passée en argument et typée `Foo class` (le `typeof Foo` de TypeScript, qui existait déjà).
  - Avant, `(FbPoint x: 3) x zork` n'était pas vérifié dès que `x:` avait `<args: #('Integer')>` sans `returns:`.
  - Seules les classes vivantes sont concernées. Les méthodes lues sont des dépendances de la vérification (cache), et le recensement de l'environnement est refait à chaque changement de code (`changeSerial`).
- **Arguments des constructeurs vers les variables** : `argumentFlowOf:` relève qu'un constructeur passe son argument tel quel à une méthode d'entrée qui le range dans une variable. `constructorTypesOf:env:` en tire des types proposés, d'après les signatures déclarées des constructeurs.

**Mesure.** Tout le système (`st typecheck --all --jobs 8`, environ 2 min) : 11 problèmes, comme la ligne de base, aucun nouveau.
- Un premier essai en avait cinq nouveaux, tous sur `LiveObjectMirror class>>isProxy:` (`^(self on: x) isProxy`). Le résultat d'un message au résultat d'un constructeur était pris pour l'objet construit. Il est maintenant étiqueté à part (`#callSent`), et compte comme l'objet seulement si la méthode du message rend `self`.

**Tests** : `tests/sunit/initcensus.st` couvre les formes de constructeurs, le résultat instance, le type vu par le vérificateur et le flot des arguments.

## Le nil, étape 2 (#497) : affectation définie dans les constructeurs

**Ce qui a été fait.**
- `InitCensus>>definiteIn:for:` : les variables affectées sur tous les chemins qui finissent normalement une méthode, comme le *definite assignment* de Java. C'est une analyse en avant sur les bytecodes :
  - à une jonction, l'intersection des chemins ; un saut arrière ne retire rien ;
  - un envoi à `self` (côté instance), ou à l'objet construit (côté classe), ajoute ce qu'affecte la méthode trouvée ;
  - une création qui atteint un `new` redéfini, ou un appel d'un autre constructeur, ajoute ce qu'affecte ce constructeur ;
  - une affectation dans un bloc qui n'est pas en ligne ne compte pas ;
  - une méthode qui ne finit jamais normalement affecte tout.
  
  Le résultat est gardé par méthode et par classe. Les méthodes lues sont des dépendances du cache des vérifications. TypeScript (`strictPropertyInitialization`) ne regarde que le corps du constructeur ; ici, l'initialisation passe presque toujours par des méthodes (`^super new init`, `setX:y:`).
- **Pragmas de classe**, dans `classTypes` :
  - `<initStrict>` : vérifications de l'initialisation pour la classe. Le mode strict (`<typeStrict>`, `env strict:`) les comprend aussi.
  - `<lateInit: #x>` : `x` est affectée ailleurs que par les constructeurs, l'équivalent de `x!: T` en TypeScript ou de `lateinit` en Kotlin.
- **Problème du genre `#init`** : chaque constructeur de la classe (méthode de classe reconnue) doit affecter chaque variable déclarée sans `| nil`. Sont exemptées les variables `<lateInit:>`, les variables paresseuses (lues et écrites par leur accesseur) et `any`. Le message est « initialisation : b n'est pas affecté par IdBranches class>>on: », sur le constructeur.
- **Résultat des constructeurs (suite de l'étape 1)** : un constructeur reconnu rend `instance` même quand l'inférence voit la classe qui le définit. Avant, `Window class>>on:title:` envoyé à `RemoteWindow`, et `ImageRewriter class>>on:` envoyé à `ImageEditor`, rendaient la superclasse, et l'inférence rendait selon l'ordre `any` ou la classe qui définit. Quatre faux positifs de la ligne de base disparaissent : elle passe de 11 à 7 problèmes.
- Piège rencontré : `Set>>copy` partage son stockage (piège connu). Les états gardés aux sauts se copient par `Set withAll:`.

**Tests** : `tests/sunit/initdefinite.st` (9 tests) couvre les branches, le retour anticipé, l'envoi à `self`, le bloc non en ligne, la chaîne `super new init`, les variables prouvées, les problèmes, l'exemption de `<lateInit:>` et des paresseuses, et une classe non stricte.

## Le nil, étapes 3 et 4 (#498, #499) : optionnel, paresseux, nil initial des variables lues

Les deux étapes partagent leur code (`TypeChecker>>ivarReadType:`), d'où un seul commit.

**Ce qui a été fait.**
- **Lecture d'une variable d'instance déclarée** dans une classe `<initStrict>`, ou stricte (`<typeStrict>`) :
  - elle vaut `T` si tous les constructeurs l'affectent (`InitCensus>>provenOf:`, affectation définie de l'étape 2) ou si elle est `<lateInit:>` ;
  - sinon elle vaut `T | nil` : classe sans constructeur reconnu, variable affectée par certains constructeurs seulement, ou variable paresseuse lue directement plutôt que par son accesseur ;
  - une affectation ou un test plus haut dans la méthode la rétrécit, comme un temporaire ;
  - `T | nil` déclaré est l'optionnel explicite, et `any` reste `any`.
  
  Avant, une variable déclarée `T` valait `T` partout et son nil initial était ignoré. Les classes qui ne demandent rien ne changent pas.
- **Initialisation paresseuse** : l'accesseur (même nom, sans argument, qui lit et écrit la variable) est reconnu (`InitCensus>>isLazy:in:`). Par lui, la variable vaut son type déclaré ou inféré ; ailleurs, une lecture directe peut être nil.
- **Rétrécissement après un `ifTrue:` à une branche** (vaut pour tout le vérificateur) : l'autre branche est vide et part des faits de la condition inverse ; après, c'est l'union des deux fins.
  - `x isNil ifTrue: [x := #()]. ^x` vaut maintenant `Array`, au lieu de `Array | nil`. C'est la forme paresseuse la plus courante après `ifNil:`, et la cause des rejets « résultat Array | nil » des propositions de types (#279).
  - Tout le système : aucun problème nouveau ni corrigé.
- **Base de faits** : `TypeFacts>>possibleIvarNils` (`InitCensus>>possibleNilReceivers`) relève les envois unaires à une variable d'instance qui peut être nil après la construction, quand nil ne comprend pas le message : `{méthode. pc. sélecteur. variable}`. `possibleNils` garde son sens, et écarte toujours les variables d'instance.
- **Mode strict** : il comprend les vérifications de l'initialisation. `94-typesstrict` réécrit : `SxLoose`, sans constructeur, signale `count` peut-être nil ; `SxTight` gagne un constructeur et reste sans problème. Un constructeur reconnu ne compte plus pour « résultat sans type » en mode strict, puisqu'il rend `instance`.

**Tests** : `tests/sunit/initnil.st` (4 tests, une classe stricte par cas de lecture : prouvée, jamais affectée, rétrécie par une affectation ou un test, `<lateInit:>`, paresseuse par l'accesseur ou directe, optionnelle ; une classe non stricte inchangée ; `possibleIvarNils`). Familles `38-types*`, `69-type*`, `94-types*` passées, tout le système à 7 problèmes.

## Le nil, étape 5 (#500) : objets créés sans constructeur, validés au décodage

**Ce qui a été fait.**
- `InitRequirement` (`82-datareg.st`) donne, pour une classe qui demande les vérifications de l'initialisation (`<initStrict>` ou `<typeStrict>` dans son `classTypes`), les variables requises. Ce sont celles déclarées sans nil, hors :
  - `<lateInit:>` ;
  - les variables paresseuses ;
  - les champs exclus par l'appelant.
  
  Elle est lue dans le texte de `classTypes`, comme `registerTyped:`, sans le vérificateur : elle marche donc aussi dans le noyau réduit des conteneurs. Le nil admis se lit au premier niveau seulement (`String | nil`, `any`, `unknown`), pas dans les arguments de type (`Array<Integer | nil>`). Le résultat est gardé par classe.
- **Registre de données** (et donc Wire, les conteneurs, les nœuds) : après les validateurs, un objet décodé dont une variable requise est nil est refusé par l'erreur du format, `DataError` « invalid data: field x of IvPoint is nil ». `registerTyped:` refusait déjà nil à l'encodage pour un champ `Integer` ; le contrôle sert aux champs qui l'admettent (`DataType optional:`) et aux registres écrits à la main. La table est gardée par le registre.
- **Base objet** : un objet chargé d'une telle classe est vérifié, hors champs transitoires (`dbTransientFieldNames`), et refusé par `DbError` « db: field x of IvPoint is nil ».
  - L'objet demandé est refusé.
  - Un voisin invalide du lot reste un stub et n'est refusé que quand on l'atteint, comme un voisin illisible. Le premier essai refusait le chargement d'un objet valide à cause d'un voisin.
  - Un objet à migrer est vérifié après sa migration, et un objet relu (`reload:from:`) aussi.
  - Une classe qui ne demande rien ne coûte qu'une recherche dans la table, sans allocation.
- **Non fait** : les images préservées. Leurs objets sont repris tels quels, et leur migration est faite par l'outil hors ligne, pas par un décodeur d'octets non fiables reçus. À reprendre si un import d'objets d'une autre image le demande.
- Types déclarés d'`InitRequirement` : le paquet Données-Registre restait sous ses planchers de couverture. Les commentaires `requires:` des fichiers touchés par les étapes 1 à 5 sont refaits ; le cliquet `kernelunits` échouait depuis l'étape 1 (`InitCensus` employé par `84-typesenv` et `84-typeszfacts`).

**Tests** : `tests/sunit/initdecode.st` (6 tests : variables requises, `<lateInit:>` et paresseuses exemptées, nil admis au premier niveau seulement, objet manquant, registre qui accepte un objet construit et refuse un objet sans constructeur, base objet qui charge le valide et refuse le voisin invalide). Familles `60-datareg*`, `64-db*`, `65-db*`, `66-db*`, `81-wire*` et la suite `fuzzregressions` passées.

## Le nil, étape 6 (#501) : le noyau en initStrict

**Ce qui a été fait.**
- `env initStrictPackage: 'P'` met en `<initStrict>` toutes les classes d'un paquet (catégorie), comme `strictPackage:` pour le mode strict. Il est copié par `fork`.
- `KernelInitTypes` (`84-typeszinit.st`) le déclare pour les 54 paquets du noyau (catégories de `BindingInventory kernelClasses`), sauf six :
  - Tableur ;
  - Discussion ;
  - Bureau-Composants ;
  - Données-Registre ;
  - Agenda ;
  - Plans.
  
  Une classe nouvelle d'un de ces 54 paquets passe donc les vérifications de l'initialisation, et le job CI `types` refuse un problème nouveau. Le premier essai nommait `SystemOrganizer`, un service : cela faisait monter le cliquet `#serviceMethods` d'`inventory`.
- **Mesure** : tout le système en `initStrict` donnait 492 problèmes nouveaux, tous dans ces six paquets :

  | Paquet | Problèmes |
  |---|---|
  | Tableur | 262 |
  | Discussion | 69 |
  | Bureau-Composants | 63 |
  | Données-Registre | 41 |
  | Agenda | 41 |
  | Plans | 16 |

  Leur état de travail est posé après la construction : encodeur et décodeur du registre, cellules, vues. Ils restent à reprendre, en constructeurs ou en `| nil` explicite. Les dix paquets `Noyau-*` seuls donnaient 51 problèmes, dans `Date`, `ExceptionSet` et `PMapNode` ; il y a eu deux corrections :
  - `ExceptionSet` créait `items` au premier `add:`, donc `ExceptionSet new handles: e` envoyait `anySatisfy:` à nil. Elle a maintenant un constructeur.
  - Le recensement comptait comme sortie d'un constructeur côté classe tout retour, `^nil` ou `^self error:` compris : `Date class >> fromString:` et `year:month:day:`, ainsi que `PMapNode class >> merge:…` qui rend une collision, passaient pour ne pas affecter leurs variables. Côté classe, seul le retour de l'objet construit compte maintenant.
- **Recensement** (`bench/realtime/initcensus.st`), avant et après les étapes 1 à 6 :

  | | Avant | Après |
  |---|---|---|
  | Variables | 4557 | 4570 |
  | Construites | 2614 | 2724 |
  | En partie | 443 | 260 |
  | Paresseuses | 91 | 96 |
  | Optionnelles | 1340 | 1421 |
  | Nil après la construction | 1783 (39 %) | 1681 (37 %) |

  L'essentiel de l'écart vient de la règle des retours côté classe : des variables passent de « en partie » à « construites », et d'autres de « en partie » à « optionnelles » quand le seul constructeur rend une erreur.
- Ligne de base des types inchangée : 7 problèmes, aucun nouveau.

**Tests** : `tests/sunit/initnil.st` (constructeur qui peut rendre nil ou une erreur, paquet entier, paquets du noyau et exemptions, `ExceptionSet` sans `add:`) ; suites `initcensus`, `initdefinite`, `exception`, `kernelunits`, `inventory`, `typecoverage` ; programmes `94-types*`, `38-types*`, `69-type*`, `80-exc*`, `13-exc*` ; vérification de tout le système contre la ligne de base.

## Le nil, étape 7 (#502) : outils, guide et bilan de l'épique #280

**Ce qui a été fait.**
- **Browser** : la définition d'une classe porte un commentaire d'initialisation, `"initialisation (vérifiée) : owner construite, cache paresseuse, label optionnelle"`, sous celui des vues.
  - Il vient de `InitCensus class >> commentFor:`, par `ClassMirror>>initComment`. Il est vide pour une classe sans variable propre, et pour une classe d'un autre monde.
  - « (vérifiée) » : la classe est en `<initStrict>`, directement ou par son paquet. Le test passe par l'environnement standard seulement s'il est déjà construit (`TypeEnvironment standardIfBuilt`), sinon par les pragmas et le paquet. Le premier essai construisait l'environnement à l'ouverture d'un Browser, et le test de l'assistant (qui en ouvre un) dépassait son délai de 20 s.
  - Les textes attendus de `69-tools` et `89-views` ont gagné cette ligne.
- **`st typecheck --init`** (`TypecheckCommand class >> initReportOf:detail:`) donne le rapport du recensement par paquet, sans vérifier. Avec `--class` ou `--package`, il ajoute une ligne par variable : classe, variable, catégorie, `*` si la classe est vérifiée. L'aide de `st` est mise à jour.
- **Guide** : section « Le nil des variables d'instance » de `docs/types.md` (constructeurs, affectation définie, `<initStrict>`, exemptions, paquets du noyau, décodage, recensement et outils).

**Bilan de l'épique** :

| Étape | Résultat |
|---|---|
| 0 | Recensement : 4557 variables, 39 % nil après la construction. |
| 1 | Constructeurs reconnus, résultat instance : la ligne de base passe de 11 à 7 problèmes (4 faux positifs retirés). |
| 2 | Affectation définie, `<initStrict>`. |
| 3 et 4 | Lectures `T \| nil`, `<lateInit:>`, paresseuses. |
| 5 | Objets décodés validés (registre, Wire, base objet). |
| 6 | 54 paquets du noyau en `initStrict` sans problème nouveau ; 492 problèmes restent dans les six paquets exemptés. Nil après la construction : 37 % (1681 variables sur 4570). |
| 7 | Outils. |

La vérification de tout le système prend toujours environ 2 min (8 VM enfants). Le recensement de tout le système prend 9 s.

**Restes** :
- reprendre les six paquets exemptés (`KernelInitTypes exempt`), en constructeurs ou en `| nil` explicite ;
- les images préservées, dont les objets ne sont pas validés à l'import.

**Tests** : `tests/sunit/initnil.st` (commentaire du Browser, définition, `typecheck --init`) ; programmes `69-tools`, `89-views`, `69-browser-nav`, `93-model`, `82-categories`, `83-composite-syntax`, `81-fileout`, `95-diff` ; cliquets `kernelunits`, `typecoverage`, `inventory`.
