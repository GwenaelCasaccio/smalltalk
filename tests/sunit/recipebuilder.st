"Constructeur d'images (88-imagezzbuild.st ; épique #203, étape 3) : une recette construite dans
 une VM enfant neuve, image vérifiée et gardant sa recette ; une recette cassée est signalée par
 l'étape en échec, sans arrêter l'hôte."
TestCase subclass: RecipeBuilderTest [
  RecipeBuilderTest class >> defaultTimeoutMs [ ^3600000 ]
  setUp [ (Fs exists: '/recette') ifFalse: [Fs mkdir: '/recette'] ]
  recipe: extra [
    ^ImageRecipe fromString: '#(#name ''essai'' #packages #(''Noyau'') #heap 16777216 #heapMax 268435456 #entry #script' , extra , ')'
  ]
  testBuildsAVerifiedImageWithItsRecipe [
    <timeout: 3600000>
    | b f |
    b := (RecipeBuilder on: (self recipe: '')) heapSize: 33554432; build.
    (self expect: (b isOk ifTrue: ['ok'] ifFalse: [b report])) to equal: 'ok'.
    (self expect: b problems) to equal: #().
    (self expect: (b steps collect: [:s | s name]) asArray first) to equal: 'paquets (+ Système pour écrire l''image)'.
    f := ImageFile fromBytes: b bytes.
    (self expect: (f header at: ImageHeader recipeKey)) to equal: (self recipe: '') recipeLine.
    (self expect: ((ImageHeap on: f) classes anySatisfy: [:c | c name = 'Desktop'])) to beFalse.
    (self expect: ((ImageHeap on: f) classes anySatisfy: [:c | c name = 'OrderedCollection'])) to beTrue.
    b writeTo: '/essai.stimage'.
    (self expect: (Fs exists: '/essai.stimage')) to beTrue.
    (self expect: [b writeTo: '/essai.stimage']) to raise: ImageFormatError
  ]
  testFilesOfTheRecipeAreLoaded [
    <timeout: 3600000>
    | b |
    Fs write: '/recette/extra.st' with: 'Object subclass: RecipeBuilderExtra [ ]'.
    b := (RecipeBuilder on: (self recipe: ' #files #(''extra.st'')') base: '/recette') heapSize: 33554432; build.
    (self expect: (b isOk ifTrue: ['ok'] ifFalse: [b report])) to equal: 'ok'.
    (self expect: ((ImageHeap on: (ImageFile fromBytes: b bytes)) classes anySatisfy: [:c | c name = 'RecipeBuilderExtra'])) to beTrue.
    (self expect: (Smalltalk includesKey: #RecipeBuilderExtra)) to beFalse
  ]
  testUnknownPackageStopsAtTheFirstStep [
    | b |
    b := (RecipeBuilder on: (ImageRecipe fromString: '#(#name ''x'' #packages #(''Nulle part'') #entry #repl)')) build.
    (self expect: b isOk) to beFalse.
    (self expect: b steps size) to equal: 1.
    (self expect: (b steps first error includesSubstring: 'Nulle part')) to beTrue.
    (self expect: b bytes) to beNil
  ]
  testBrokenFileIsReportedWithoutStoppingTheHost [
    <timeout: 3600000>
    | b last |
    Fs write: '/recette/cassé.st' with: 'Object subclass: [ ]'.
    b := (RecipeBuilder on: (self recipe: ' #files #(''cassé.st'')') base: '/recette') heapSize: 33554432; build.
    (self expect: b isOk) to beFalse.
    last := b steps last.
    (self expect: last name) to equal: 'fichier cassé.st'.
    (self expect: last isOk) to beFalse.
    (self expect: b bytes) to beNil.
    (self expect: (b report includesSubstring: 'échec')) to beTrue
  ]
  testMissingFileIsReported [
    | b |
    b := (RecipeBuilder on: (self recipe: ' #files #(''absent.st'')') base: '/recette') build.
    (self expect: b isOk) to beFalse.
    (self expect: b steps last name) to equal: 'fichiers'
  ]
  testCommand [
    <timeout: 3600000>
    | r |
    Fs write: '/recette/r.st' with: (self recipe: '') recipeString.
    r := ImageCommand capture: #('build' '/recette/r.st' '-o' '/r.stimage' '--heap' '33554432').
    (self expect: (r at: 1)) to equal: 0.
    (self expect: (r at: 2) last) to equal: 'écrite /r.stimage'.
    r := ImageCommand capture: #('info' '/r.stimage').
    (self expect: ((r at: 2) anySatisfy: [:l | l startsWith: 'recipe: #(#name ''essai'''])) to beTrue
  ]

  "--- vérification sans construire (RecipeCheck)"
  testShippedRecipesCheckWithoutErrors [
    <timeout: 3600000>
    ImageRecipe shippedNames do: [:n | | c |
      c := (RecipeCheck on: (ImageRecipe named: n)) check.
      (self expect: c errors) to equal: #().
      (self expect: (c warnings anySatisfy: [:w | w includesSubstring: 'SystemOrganization'])) to beFalse]
  ]
  testCheckEstimatesAndWarnings [
    <timeout: 3600000>
    | c |
    c := (RecipeCheck on: (ImageRecipe named: 'serveur')) check.
    (self expect: (c warnings anySatisfy: [:w | w includesSubstring: 'Desktop'])) to beTrue.
    (self expect: (c notes anySatisfy: [:w | w startsWith: 'image estimée'])) to beTrue.
    (self expect: (c notes includes: 'paquet Réseau déjà requis par Base objet')) to beTrue
  ]
  "corpus de recettes cassées : chaque erreur que le constructeur aurait trouvée est trouvée ici"
  brokenCorpus [
    Fs write: '/recette/syntaxe.st' with: 'Object subclass: RecipeCheckZ [ foo [ ^( ] ]'.
    Fs write: '/recette/superclasse.st' with: 'Desktop subclass: RecipeCheckX [ ]'.
    Fs write: '/recette/etend.st' with: 'Desktop extend [ foo [ ^1 ] ]'.
    Fs write: '/recette/ok.st' with: 'Object subclass: RecipeCheckY [ ]'.
    ^{'#(#name ''a'' #packages #(''Nulle part'') #entry #repl)' -> 'Nulle part'.
      (self packages: '''Compilateur''' files: '''syntaxe.st''') -> 'syntaxe.st ligne'.
      (self packages: '''Compilateur''' files: '''superclasse.st''') -> 'Desktop manque au chargement'.
      (self packages: '''Compilateur''' files: '''etend.st''') -> 'Desktop manque au chargement'.
      (self packages: '''Compilateur''' files: '''absent.st''') -> 'absent.st'.
      (self packages: '''Compilateur''' files: '''ok.st'' ''absent2.st''') -> 'absent2.st'}
  ]
  packages: p files: f [
    ^'#(#name ''c'' #packages #(' , p , ') #files #(' , f , ') #heap 16777216 #heapMax 268435456 #entry #script)'
  ]
  testCheckFindsBrokenRecipes [
    <timeout: 3600000>
    self brokenCorpus do: [:a | | c |
      c := (RecipeCheck on: (ImageRecipe fromString: a key) base: '/recette') check.
      (self expect: c isOk) to beFalse.
      (self expect: (c errors anySatisfy: [:e | e includesSubstring: a value])) to beTrue]
  ]
  "le constructeur échoue aussi sur ceux que la vérification refuse (deux cas, construits pour de bon)"
  testBuilderAgreesOnBrokenRecipes [
    <timeout: 3600000>
    | corpus |
    corpus := self brokenCorpus.
    {corpus at: 3. corpus at: 6} do: [:a | | b |
      b := (RecipeBuilder on: (ImageRecipe fromString: a key) base: '/recette') heapSize: 33554432; build.
      (self expect: b isOk) to beFalse]
  ]
  testCheckCommand [
    <timeout: 3600000>
    | r |
    r := ImageCommand capture: #('check' 'minimale').
    (self expect: (r at: 1)) to equal: 0.
    (self expect: (r at: 2) first) to equal: 'recette minimale : ok'
  ]
]
