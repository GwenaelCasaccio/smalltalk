"Constructeur d'images (épique #203, étape 3, #207) : une recette (ImageRecipe) construite dans une
 VM enfant neuve, sans toucher au système hôte. L'enfant démarre depuis la genèse avec les seules
 unités de la recette (World bootFrom:size:, objet du noyau), note la recette, fait ses étapes
 d'initialisation et ses fichiers, puis écrit son image préservée en mémoire (ImageWriter, l'enfant
 est calme : rien ne change pendant l'écriture) ; l'hôte en reçoit les octets, les vérifie
 (ImageVerifier) et les écrit dans un fichier ou un snapshot. Chaque étape est notée (temps, tas de
 l'enfant, erreur) ; la première erreur arrête la construction, l'enfant est arrêté, l'hôte continue."
Error subclass: RecipeBuildError [ ]

Object subclass: RecipeBuildStep [
  | name milliseconds heapBytes error |
  RecipeBuildStep class >> name: aString [ ^self new setName: aString ]
  setName: aString [ name := aString ]
  name [ ^name ]
  milliseconds [ ^milliseconds ]
  milliseconds: n [ milliseconds := n ]
  "tas de l'enfant après l'étape (octets), nil s'il n'a pas pu être lu"
  heapBytes [ ^heapBytes ]
  heapBytes: n [ heapBytes := n ]
  "message de l'erreur qui a arrêté la construction, ou nil"
  error [ ^error ]
  error: aString [ error := aString ]
  isOk [ ^error isNil ]
  printOn: aStream [
    aStream nextPutAll: name; nextPutAll: ' : '.
    error isNil ifFalse: [^aStream nextPutAll: 'échec : '; nextPutAll: error].
    aStream print: milliseconds; nextPutAll: ' ms'.
    heapBytes isNil ifFalse: [aStream nextPutAll: ', tas '; print: heapBytes // 1024; nextPutAll: ' Ko']
  ]
]

Object subclass: RecipeBuilder [
  | recipe base files world steps bytes problems heapSize |
  "instructions de la VM par évaluation dans l'enfant avant de reprendre (une étape longue reprend
   autant de fois qu'il faut)"
  RecipeBuilder class >> slice [ ^100000000 ]
  RecipeBuilder class >> on: aRecipe [ ^self new setRecipe: aRecipe base: nil ]
  "recette dont les fichiers sont relatifs au répertoire aDir"
  RecipeBuilder class >> on: aRecipe base: aDir [ ^self new setRecipe: aRecipe base: aDir ]
  setRecipe: aRecipe base: aDir [ recipe := aRecipe. base := aDir. steps := OrderedCollection new ]
  recipe [ ^recipe ]
  "étapes faites (RecipeBuildStep), dans l'ordre"
  steps [ ^steps ]
  "octets de l'image construite, ou nil"
  bytes [ ^bytes ]
  "problèmes trouvés par le vérificateur dans l'image construite"
  problems [ ^problems ]
  isOk [ ^bytes notNil and: [(steps allSatisfy: [:s | s isOk]) and: [problems isEmpty]] ]
  report [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'recette ' , recipe name; nl.
    steps do: [:st | s nextPutAll: '  '; print: st; nl].
    bytes isNil ifFalse: [s nextPutAll: '  image : '; print: bytes size // 1024; nextPutAll: ' Ko'; nl].
    (problems ifNil: [#()]) do: [:p | s nextPutAll: '  problème : ' , p; nl].
    ^s contents
  ]

  "construit l'image ; rend le constructeur (isOk, report, bytes) ; ne lève rien pour une recette
   cassée : l'étape en échec porte l'erreur"
  build [
    | units |
    problems := #().
    units := self run: 'paquets' do: [self units].
    units isNil ifTrue: [^self].
    files := self run: 'fichiers' do: [recipe files collect: [:f | f -> (ImageFile files read: (self pathOf: f))]].
    files isNil ifTrue: [^self].
    (self run: 'extensions (contrat)' do: [| p |
      p := self class extensionProblemsOf: recipe.
      p isEmpty ifFalse: [RecipeBuildError signal: p first].
      true]) isNil ifTrue: [^self finish].
    (self run: 'genèse' do: [world := World bootFrom: units size: self childHeapSize. true] heap: true) isNil ifTrue: [^self finish].
    (self run: 'recette' eval: '(ImageRecipe noteBootText: ' , recipe recipeLine quotedLiteral , ') printString') isNil
      ifTrue: [^self finish].
    recipe extensions do: [:e | | names c |
      names := (e copyFrom: 2 to: e size) inject: '' into: [:x :n | x isEmpty ifTrue: [n] ifFalse: [x , ' ' , n]].
      c := '(Smalltalk at: ' , e first printString , ')'.
      (self run: 'extension ' , e first
        eval: '[' , c , ' instanceVariableNames: ' , names quotedLiteral , '. (' , c , ' allInstVarNames includes: '
          , e last quotedLiteral , ') ifFalse: [self error: ''extension non faite'']. Smalltalk gcAtOnce. true] value printString') isNil
        ifTrue: [^self finish]].
    (recipe includesStep: #recompileKernel) ifTrue: [
      (self run: 'recompileKernel' eval: 'StCompiler recompileKernel. true printString') isNil ifTrue: [^self finish]].
    (recipe includesStep: #warmUp) ifTrue: [
      (self run: 'warmUp' eval: 'Platform warmUpBinaryImage. true printString') isNil ifTrue: [^self finish]].
    files do: [:a |
      (self run: 'fichier ' , a key do: [world load: a value. true] heap: true) isNil ifTrue: [^self finish]].
    bytes := self run: 'écriture' eval: 'ImageWriter snapshot contents'.
    bytes isNil ifTrue: [^self finish].
    self finish.
    problems := (self run: 'vérification' do: [(ImageVerifier on: (ImageHeap on: (ImageFile fromBytes: bytes))) verify asArray])
      ifNil: [#('vérification impossible')].
    ^self
  ]
  "unités construites : celles de la recette, plus le paquet qui écrit les images (ImageWriter) s'il
   n'y est pas (noté dans le nom de l'étape)"
  units [
    | r |
    r := self class unitsFor: recipe in: KernelPackages current.
    (r at: 2) isNil ifFalse: [steps last setName: 'paquets (+ ' , (r at: 2) , ' pour écrire l''image)'].
    ^r at: 1
  ]
  "#(unités paquetAjouté) : les unités que le constructeur charge pour aRecipe (paquetAjouté : nil, ou
   le paquet qui écrit les images s'il manquait) ; aussi celles que vérifie RecipeCheck"
  "raisons de refuser les extensions de aRecipe (vide : acceptées), avant toute construction, comme
   le runtime les refuserait (class-add-ivars!) : classe absente des unités de la recette ; classe du
   contrat ou au-dessus d'une classe du contrat (forme fixée par le runtime : shape-fixed?) ; classe
   qui a des sous-classes (le runtime ne fait grandir les instances que d'une feuille) ; format
   d'octets ou de mots ; variable déjà là"
  RecipeBuilder class >> extensionProblemsOf: aRecipe [
    | names r units |
    aRecipe extensions isEmpty ifTrue: [^#()].
    names := ImageContract current runtimeClassNames.
    r := OrderedCollection new.
    units := (self unitsFor: aRecipe in: KernelPackages current) at: 1.
    aRecipe extensions do: [:e | | c fixed p key |
      p := 'extension de ' , e first , ' : '.
      c := Smalltalk at: e first ifAbsent: [nil].
      (c notNil and: [c isClass]) ifFalse: [c := nil].
      fixed := c isNil ifTrue: [#()] ifFalse: [
        (({c} , c allSubclasses asArray) select: [:x | names includes: x name asString]) collect: [:x | x name asString]].
      "définie par une unité de la recette (recherche du texte, sans analyse)"
      key := ' subclass: ' , e first , ' ['.
      (c notNil and: [fixed isEmpty and: [(units anySatisfy: [:f | ((KernelUnit named: f) source indexOfSubstring: key) > 0]) not]])
        ifTrue: [c := nil].
      c isNil ifTrue: [r add: p , 'classe absente de la recette'] ifFalse: [
        fixed isEmpty
          ifFalse: [r add: p , 'refusée par le contrat : forme fixée par le runtime ('
            , (fixed asArray inject: '' into: [:a :n | a isEmpty ifTrue: [n] ifFalse: [a , ' ' , n]]) , ')']
          ifTrue: [
            c subclasses isEmpty ifFalse: [r add: p , 'classe qui a des sous-classes'].
            (c instVarAt: 3) = 0 ifFalse: [r add: p , 'format d''octets ou de mots']].
        (e copyFrom: 2 to: e size) do: [:n |
          (c allInstVarNames includes: n) ifTrue: [r add: p , 'variable ' , n , ' déjà là']]]].
    ^r
  ]
  RecipeBuilder class >> unitsFor: aRecipe in: ps [
    | need u r |
    "écrire l'image : ImageWriter ; recompileKernel : les sources du noyau (World kernelFileNames)"
    need := OrderedCollection new.
    r := aRecipe.
    u := r unitNamesIn: ps.
    ((r includesStep: #recompileKernel) and: [(u includes: '99-world.st') not]) ifTrue: [need add: (ps packageOf: '99-world.st') name].
    (u includes: '88-imageheap.st') ifFalse: [need add: (ps packageOf: '88-imageheap.st') name].
    need isEmpty ifTrue: [^{u. nil}].
    need := need asSet asSortedCollection asArray.
    ^{(r withPackages: need) unitNamesIn: ps. need inject: '' into: [:a :n | a isEmpty ifTrue: [n] ifFalse: [a , ', ' , n]]}
  ]
  "tas de l'enfant : au moins 256 Mo (l'image écrite y est gardée en entier, en une chaîne, avant
   d'être copiée vers l'hôte : ≈ 45 Mo pour bureau), sans dépasser le tas maximal de la recette"
  childHeapSize [ ^heapSize ifNil: [(recipe heap max: 268435456) min: (recipe heapMax max: recipe heap)] ]
  "autre tas de construction (octets ; harnais de test : plus petit)"
  heapSize: n [ heapSize := n ]
  "l'enfant est arrêté à la fin, construite ou non"
  finish [
    world isNil ifFalse: [[world kill] on: Error do: [:e | nil]. world := nil].
    ^self
  ]
  pathOf: aName [
    (base isNil or: [aName notEmpty and: [aName first = $/]]) ifTrue: [^aName].
    ^base , '/' , aName
  ]
  run: aName do: aBlock [ ^self run: aName do: aBlock heap: false ]
  run: aName do: aBlock heap: aBoolean [
    | step t0 r |
    step := RecipeBuildStep name: aName.
    steps add: step.
    t0 := Delay millisecondClock.
    r := [aBlock value] on: Error do: [:e |
      step error: (e messageText ifNil: [e class name]) asString.
      nil].
    step milliseconds: Delay millisecondClock - t0.
    (aBoolean and: [r notNil]) ifTrue: [step heapBytes: self childHeap].
    ^r
  ]
  "évaluation dans l'enfant, reprise tant qu'il est suspendu (budget épuisé) ; une erreur de
   l'enfant est l'erreur de l'étape"
  run: aName eval: aString [
    ^self run: aName do: [| v |
      v := world evaluate: aString budget: self class slice.
      [world state == #suspended] whileTrue: [v := world resume: self class slice].
      world isDead ifTrue: [RecipeBuildError signal: 'VM enfant arrêtée'].
      v] heap: true
  ]
  childHeap [
    ^[| v | v := world evaluate: '(Smalltalk gcStats at: #heapBytes) printString' budget: self class slice.
      v isString ifTrue: [v asNumber] ifFalse: [nil]] on: Error do: [:e | nil]
  ]

  "écrit l'image construite (jamais par-dessus une image préservée)"
  writeTo: aPath [
    self isOk ifFalse: [^RecipeBuildError signal: 'image non construite : ' , recipe name].
    (ImageFile fromBytes: bytes) writeTo: aPath.
    ^aPath
  ]
  "ajoute l'image construite au magasin de snapshots (méta-informations : recette, étapes)"
  snapshotIn: aStore message: aText [ ^self snapshotIn: aStore parent: nil message: aText meta: #() ]
  snapshotIn: aStore parent: anId message: aText meta: pairs [
    | tmp id |
    self isOk ifFalse: [^RecipeBuildError signal: 'image non construite : ' , recipe name].
    tmp := aStore dir , '/build-' , recipe name , '.stimage'.
    (ImageFile files exists: tmp) ifTrue: [ImageFile files unlink: tmp].
    self writeTo: tmp.
    id := [aStore addFile: tmp parent: anId name: recipe name description: (aText ifNil: [recipe description])
        meta: {'recipe' -> recipe recipeLine. 'build' -> (steps collect: [:s | s printString]) asArray printString} , pairs]
      ensure: [ImageFile files unlink: tmp].
    ^id
  ]
]

"Vérification d'une recette sans rien construire ni exécuter (épique #203, étape 4, #208) : unités
 que le constructeur chargerait (RecipeBuilder class >> unitsFor:in:),
 analysées (KernelUnit, ModelEnvironment primParse:), en quelques secondes. Erreurs : ce que le
 constructeur (RecipeBuilder) n'aurait pas pu faire (paquet inconnu, fichier illisible ou absent,
 fichier dont une superclasse, une classe étendue ou un nom chargé manque, fichiers sans compilateur).
 Avertissements : noms que des méthodes des unités demandent (requires:) et que la recette n'a pas
 (liaisons à nil dans l'image), noms attendus par le runtime absents. Notes : paquets demandés déjà
 requis par un autre, estimations de la taille de l'image et du temps de construction."
Object subclass: RecipeCheck [
  | recipe base errors warnings notes units |
  "noms que le runtime cherche par leur nom (inventaire de l'étape 0, journal bootstrap.md)"
  RecipeCheck class >> runtimeNames [
    ^#('StLoader' 'StCompiler' 'SystemOrganization' 'Optimizer' 'ImageLoader' 'Composite' 'Platform')
  ]
  "mesures de l'étape 3 (recette bureau) : octets de l'image et millisecondes de construction par
   octet de source des unités"
  RecipeCheck class >> imageBytesPerSourceByte [ ^25669632 / 5900000 ]
  RecipeCheck class >> buildMsPerSourceByte [ ^118000 / 5900000 ]
  RecipeCheck class >> on: aRecipe [ ^self on: aRecipe base: nil ]
  RecipeCheck class >> on: aRecipe base: aDir [ ^self new setRecipe: aRecipe base: aDir ]
  setRecipe: aRecipe base: aDir [
    recipe := aRecipe. base := aDir.
    errors := OrderedCollection new. warnings := OrderedCollection new. notes := OrderedCollection new
  ]
  errors [ ^errors asArray ]
  warnings [ ^warnings asArray ]
  notes [ ^notes asArray ]
  isOk [ ^errors isEmpty ]
  "noms de fichiers des unités de la recette (après check)"
  units [ ^units ]

  check [
    | ps provided outside sourceBytes all requires |
    ps := KernelPackages current.
    units := [RecipeBuilder unitsFor: recipe in: ps] on: ImageRecipeError do: [:e | errors add: e messageText. ^self].
    errors addAll: (RecipeBuilder extensionProblemsOf: recipe).
    (units at: 2) isNil ifFalse: [notes add: 'paquet ' , (units at: 2) , ' ajouté pour écrire l''image'].
    units := units at: 1.
    self checkRedundantIn: ps.
    "noms hors des unités (genèse, CLI : Smalltalk, Transcript…) : demandés par une unité du noyau,
     fournis par aucune"
    provided := Set new.
    sourceBytes := 0.
    outside := Set new.
    all := Set new.
    requires := Dictionary new.
    KernelUnit allDo: [:u | | p |
      p := u quickProvides.
      all addAll: p.
      requires at: u name put: (u declaredRequires ifNil: [#()]).
      outside addAll: (requires at: u name).
      (units includes: u name) ifTrue: [
        provided addAll: p; addAll: (self globalsSetIn: u source).
        sourceBytes := sourceBytes + u source size]].
    outside := outside reject: [:n | all includes: n].
    units do: [:f | | missing |
      missing := (requires at: f) reject: [:n | (provided includes: n) or: [outside includes: n]].
      missing isEmpty ifFalse: [
        warnings add: f , ' : des méthodes nomment ' , (self joined: missing) , ' (absent de la recette, liaison à nil)']].
    self class runtimeNames do: [:n |
      (provided includes: n) ifFalse: [warnings add: 'le runtime cherche ' , n , ' : absent de la recette']].
    self checkFilesProvided: provided outside: outside.
    notes add: 'unités : ' , units size printString , ', sources : ' , (sourceBytes // 1024) printString , ' Ko'.
    notes add: 'image estimée : ' , ((sourceBytes * self class imageBytesPerSourceByte) // 1048576) rounded printString , ' Mo'.
    notes add: 'construction estimée : ' , ((sourceBytes * self class buildMsPerSourceByte) // 1000) rounded printString , ' s'.
    ^self
  ]
  "globales posées par un Eval du texte (« Smalltalk at: #Nom put: »), lues sans l'analyser"
  globalsSetIn: aString [
    | r i |
    r := OrderedCollection new.
    i := 1.
    [(i := aString indexOfSubstring: 'Smalltalk at: #' startingAt: i) > 0] whileTrue: [| j |
      i := i + 15.
      j := i.
      [j <= aString size and: [(aString at: j) isLetter or: [(aString at: j) isDigit]]] whileTrue: [j := j + 1].
      ((j > i) and: [(aString indexOfSubstring: ' put:' startingAt: j) = j]) ifTrue: [r add: (aString copyFrom: i to: j - 1)]].
    ^r
  ]
  "un paquet demandé qu'un autre paquet demandé requiert déjà"
  checkRedundantIn: ps [
    recipe packages == #all ifTrue: [^self].
    recipe packages do: [:n | | by |
      by := recipe packages detect: [:m | m ~= n and: [(ps closureOf: (ps named: m)) includes: n]] ifNone: [nil].
      by isNil ifFalse: [notes add: 'paquet ' , n , ' déjà requis par ' , by]]
  ]
  "fichiers de la recette : lus, analysés, leurs noms chargés présents ; un compilateur pour eux"
  checkFilesProvided: provided outside: outside [
    | known |
    recipe files isEmpty ifTrue: [^self].
    (units includes: '84-stcompiler.st') ifFalse: [
      errors add: 'fichiers sans compilateur Smalltalk : ajouter le paquet Compilateur'].
    known := Set new.
    known addAll: provided; addAll: outside.
    recipe files do: [:f | | text u r |
      text := [ImageFile files read: (self pathOf: f)] on: Error do: [:e | errors add: f , ' : ' , e messageText. nil].
      text isNil ifFalse: [
        u := (KernelUnit named: f) setSource: text; yourself.
        r := u items.
        (r size = 3 and: [(r at: 1) == #error])
          ifTrue: [errors add: f , ' ligne ' , (r at: 2) printString , ' : ' , (r at: 3)]
          ifFalse: [
            (u loadNames reject: [:n | known includes: n]) do: [:n |
              errors add: f , ' : ' , n , ' manque au chargement'].
            u problems do: [:p | errors add: f , ' : ' , p].
            known addAll: u provides]]]
  ]
  pathOf: aName [
    (base isNil or: [aName notEmpty and: [aName first = $/]]) ifTrue: [^aName].
    ^base , '/' , aName
  ]
  joined: names [ ^names inject: '' into: [:a :n | a isEmpty ifTrue: [n] ifFalse: [a , ' ' , n]] ]
  report [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'recette ' , recipe name , ' : ' , (self isOk ifTrue: ['ok'] ifFalse: ['erreurs']); nl.
    errors do: [:e | s nextPutAll: '  erreur : ' , e; nl].
    warnings do: [:e | s nextPutAll: '  attention : ' , e; nl].
    notes do: [:e | s nextPutAll: '  ' , e; nl].
    ^s contents
  ]
]

"Images dérivées (épique #203, étape 5, #209) : la recette d'une image (ou d'un snapshot, ou une
 recette livrée) modifiée (paquets ajoutés, retirés, élagage), puis construite dans une VM enfant
 (RecipeBuilder) ; un changelog (ImageChangelog) peut être appliqué au résultat. Un retrait est
 refusé, avec la liste, tant qu'une unité qui reste nomme une classe d'un paquet retiré (requis de
 ses méthodes ; force : noté, pas refusé) ou qu'un paquet qui reste le requiert au chargement. L'élagage retire les paquets
 d'outils du bureau (« X-outils ») d'une image dont le point d'entrée n'est pas le bureau. L'image
 dérivée est refaite depuis les sources : l'état de l'image parente (objets créés à l'usage) ne
 passe pas."
Object subclass: RecipeDerivation [
  | parent adds removes shake result problems removed force dangling |
  RecipeDerivation class >> from: aRecipe [ ^self new setParent: aRecipe ]
  setParent: aRecipe [
    parent := aRecipe. adds := OrderedCollection new. removes := OrderedCollection new. shake := false. force := false.
    dangling := OrderedCollection new
  ]
  "retrait voulu malgré les références des unités gardées (notées dans dangling)"
  force [ force := true ]
  "références des unités gardées vers les classes retirées (liaisons à nil dans l'image dérivée)"
  dangling [ ^dangling ]
  add: aName [ adds add: aName ]
  remove: aName [ removes add: aName ]
  shake [ shake := true ]
  "recette dérivée (après derive), nil si refusée"
  result [ ^result ]
  "raisons du refus (références restantes, paquets inconnus)"
  problems [ ^problems ]
  "paquets retirés, élagage compris"
  removed [ ^removed ]
  isOk [ ^result notNil ]
  derive [
    | ps names closure units gone provided |
    ps := KernelPackages current.
    problems := OrderedCollection new.
    (adds , removes) do: [:n | (ps named: n) isNil ifTrue: [problems add: 'paquet inconnu : ' , n]].
    problems isEmpty ifFalse: [^self].
    names := parent packages == #all
      ifTrue: [(ps packages collect: [:p | p name]) asOrderedCollection]
      ifFalse: [parent packages asOrderedCollection].
    "packages : les noms demandés ; un retrait enlève aussi ceux qui ne sont là que par lui"
    names := (names reject: [:n | removes includes: n]) , (adds reject: [:n | names includes: n]).
    removed := removes copy asOrderedCollection.
    shake ifTrue: [
      parent entry == #desktop ifFalse: [
        (names select: [:n | n endsWith: '-outils']) do: [:n | names remove: n. removed add: n]]].
    closure := Set new.
    names do: [:n | closure addAll: (ps closureOf: (ps named: n))].
    removed do: [:n | (closure includes: n) ifTrue: [| by |
      by := names detect: [:m | (ps closureOf: (ps named: m)) includes: n] ifNone: ['?'].
      problems add: n , ' est requis au chargement par ' , by]].
    problems isEmpty ifFalse: [^self].
    units := (parent setPackagesTo: names asArray) unitNamesIn: ps.
    gone := (parent unitNamesIn: ps) reject: [:f | units includes: f].
    provided := Set new.
    gone do: [:f | provided addAll: (KernelUnit named: f) quickProvides].
    units do: [:f | | refs |
      refs := ((KernelUnit named: f) declaredRequires ifNil: [#()]) select: [:n | provided includes: n].
      refs isEmpty ifFalse: [
        dangling add: f , ' (gardé) nomme ' , (refs inject: '' into: [:a :n | a isEmpty ifTrue: [n] ifFalse: [a , ' ' , n]])]].
    force ifFalse: [problems addAll: dangling].
    problems isEmpty ifFalse: [^self].
    result := (parent setPackagesTo: names asArray) describedAs: 'dérivée de ' , parent name , ' ' , parent version.
    ^self
  ]
]

ImageCommand extend [
  "build RECETTE (nom d'une recette livrée ou fichier) -o SORTIE | --snapshot [-m TEXTE] [--store DIR]
   [--heap OCTETS]"
  build: args [
    | r b dir out |
    args isEmpty ifTrue: [^self fail: self class usage].
    r := self recipeArgument: args first.
    dir := (args first includes: $/) ifTrue: [ImageFile files dirname: (ImageFile files absolute: args first)] ifFalse: [nil].
    b := RecipeBuilder on: r base: dir.
    (self option: '--heap' in: args) ifNotNil: [:h | b heapSize: h asNumber].
    b build.
    b report splitLines do: [:l | self say: l].
    b isOk ifFalse: [^status := 1].
    (args includes: '--snapshot') ifTrue: [| res |
      res := b snapshotIn: (self store: args) message: (self option: '-m' in: args).
      ^self say: 'snapshot ' , (res at: 1) id].
    out := self option: '-o' in: args.
    out isNil ifTrue: [^self fail: self class usage].
    b writeTo: out.
    self say: 'écrite ' , out
  ]
  "check RECETTE : vérification sans construire (RecipeCheck) ; code 1 s'il y a une erreur"
  check: args [
    | r c dir |
    args isEmpty ifTrue: [^self fail: self class usage].
    r := self recipeArgument: args first.
    dir := (args first includes: $/) ifTrue: [ImageFile files dirname: (ImageFile files absolute: args first)] ifFalse: [nil].
    c := (RecipeCheck on: r base: dir) check.
    c report splitLines do: [:l | self say: l].
    c isOk ifFalse: [status := 1]
  ]
  "derive SOURCE [--add P]… [--remove P]… [--shake] [--force] [--changelog F] (-o SORTIE | --snapshot [-m TEXTE])
   [--heap OCTETS] : SOURCE est un snapshot (recette dans ses méta-informations), une image préservée
   (.stimage : recette de son en-tête), une recette livrée ou un fichier de recette"
  "recipes : les recettes livrées, avec leurs paquets et leur nombre d'unités"
  recipes: args [
    | ps |
    ps := KernelPackages current.
    ImageRecipe shippedNames do: [:n | | r |
      r := ImageRecipe named: n.
      self say: n , ' : ' , r description.
      self say: '  paquets : ' , (r packages == #all ifTrue: ['tous'] ifFalse: [r packages inject: '' into: [:a :x | a isEmpty ifTrue: [x] ifFalse: [a , ', ' , x]]])
        , ' ; ' , (r unitNamesIn: ps) size printString , ' unités ; entrée ' , r entry]
  ]
  derive: args [
    | src parent parentId d b cl res |
    args isEmpty ifTrue: [^self fail: self class usage].
    src := args first.
    (src endsWith: '.stimage')
      ifTrue: [parent := ImageRecipe fromString: ((ImageFile read: src) header at: ImageHeader recipeKey
        ifAbsent: [^self fail: src , ' : image sans recette'])]
      ifFalse: [
        parent := [self recipeArgument: src] on: ImageRecipeError do: [:e | nil].
        parent isNil ifTrue: [| st snap text |
          st := self store: args.
          parentId := st resolve: src.
          snap := st snapshotAt: parentId.
          text := (snap metaAt: 'recipe') ifNil: [snap metaAt: 'image.recipe'].
          text isNil ifTrue: [^self fail: src , ' : snapshot sans recette'].
          parent := ImageRecipe fromString: text]].
    d := RecipeDerivation from: parent.
    args doWithIndex: [:a :i | i < args size ifTrue: [
      a = '--add' ifTrue: [d add: (args at: i + 1)].
      a = '--remove' ifTrue: [d remove: (args at: i + 1)]]].
    (args includes: '--shake') ifTrue: [d shake].
    (args includes: '--force') ifTrue: [d force].
    d derive.
    d isOk ifFalse: [d problems do: [:p | self say: 'refusé : ' , p]. ^status := 1].
    d dangling do: [:p | self say: 'attention : ' , p].
    d removed isEmpty ifFalse: [self say: 'retirés : ' , (d removed inject: '' into: [:x :n | x isEmpty ifTrue: [n] ifFalse: [x , ', ' , n]])].
    b := RecipeBuilder on: d result.
    (self option: '--heap' in: args) ifNotNil: [:h | b heapSize: h asNumber].
    b build.
    b report splitLines do: [:l | self say: l].
    b isOk ifFalse: [^status := 1].
    cl := (self option: '--changelog' in: args) ifNotNil: [:f | ImageChangelog fromText: (ImageFile files read: f)].
    (args includes: '--snapshot') ifTrue: [| st |
      st := self store: args.
      res := b snapshotIn: st parent: parentId message: (self option: '-m' in: args)
        meta: (parentId isNil ifTrue: [#()] ifFalse: [{'derived-from' -> parentId}]).
      cl isNil ifFalse: [res := st migrate: (res at: 1) id changelog: cl description: 'changelog de la dérivation'].
      ^self say: 'snapshot ' , (res at: 1) id].
    (self option: '-o' in: args) ifNil: [^self fail: self class usage] ifNotNil: [:out |
      cl isNil
        ifTrue: [b writeTo: out]
        ifFalse: [| tmp |
          tmp := out , '.derive'.
          b writeTo: tmp.
          [(ImageMigrationChain new changelog: cl; migrate: tmp to: out) do: [:l | self say: l]]
            ensure: [ImageFile files unlink: tmp]].
      self say: 'écrite ' , out]
  ]
  "recette nommée (livrée) ou lue dans un fichier (chemin avec / ou en .st)"
  recipeArgument: aString [
    ((aString includes: $/) or: [aString endsWith: '.st']) ifTrue: [^ImageRecipe fromString: (ImageFile files read: aString)].
    ^ImageRecipe named: aString
  ]
]

"requires: Array Delay Error ImageChangelog ImageCommand ImageContract ImageHeader ImageMigrationChain ImageFile ImageHeap ImageRecipe ImageRecipeError Dictionary ImageVerifier KernelPackages KernelUnit Object OrderedCollection
  Set Smalltalk String World WriteStream"
