"Recettes d'image (82-unitsrecipe.st, st/recipes/*.st ; épique #203, étape 2) : lecture sans
 exécution et bornée, recettes livrées, paquets traduits en unités, écriture relue à l'identique."
TestCase subclass: ImageRecipeTest [
  ImageRecipeTest class >> defaultTimeoutMs [ ^120000 ]

  testShippedRecipesAreRead [
    ImageRecipe shippedNames do: [:n | | r |
      r := ImageRecipe named: n.
      (self expect: r name) to equal: n.
      (self expect: (ImageRecipe fromString: r recipeString)) to equal: r]
  ]
  "bureau : tout le noyau, l'image d'aujourd'hui"
  testDesktopRecipeIsTheWholeKernel [
    | r |
    r := ImageRecipe named: 'bureau'.
    (self expect: r unitNames) to equal: World kernelFileNames asArray.
    (self expect: r entry) to equal: #desktop.
    (self expect: (r includesStep: #warmUp)) to beTrue
  ]
  testMinimalRecipeHasNoDesktop [
    | r ps |
    r := ImageRecipe named: 'minimale'.
    ps := KernelPackages current.
    (self expect: ((r packageNamesIn: ps) includes: 'Bureau')) to beFalse.
    (self expect: ((r packageNamesIn: ps) includes: 'Noyau')) to beTrue.
    (self expect: (r unitNames includes: '84-stcompiler.st')) to beTrue.
    (self expect: r unitNames size < (World kernelFileNames size // 3)) to beTrue
  ]
  testServerRecipeHasNetworkAndDatabaseButNoDesktop [
    | names |
    names := (ImageRecipe named: 'serveur') packageNamesIn: KernelPackages current.
    #('Réseau' 'Base objet' 'Vats' 'Distribution') do: [:p | (self expect: (names includes: p)) to beTrue].
    (self expect: (names includes: 'Bureau')) to beFalse
  ]
  testUnitsFollowTheLoadOrder [
    | order units |
    order := World kernelFileNames asArray.
    units := (ImageRecipe named: 'serveur') unitNames.
    (self expect: units) to equal: (order select: [:f | units includes: f])
  ]
  testDefaultsAndStepOrder [
    | r |
    r := ImageRecipe fromString: '#(#name ''x'' #packages #(''Noyau'') #entry #repl #steps #(#warmUp #worldTemplate))'.
    (self expect: r steps) to equal: #(#worldTemplate #warmUp).
    (self expect: r files) to equal: #().
    (self expect: r heap) to equal: 67108864
  ]
  testUnknownPackageIsAnError [
    | r |
    r := ImageRecipe fromString: '#(#name ''x'' #packages #(''Nulle part'') #entry #repl)'.
    (self expect: [r unitNames]) to raise: ImageRecipeError
  ]
  testRefusesBadRecipes [
    #('Smalltalk at: #X put: 1' '#(1 2) , #()' '#(#name)' '#(#name ''x'' #entry #repl)'
      '#(#name ''x'' #packages #() #entry #nulle)' '#(#nom ''x'' #packages #() #entry #repl)'
      '#(#name ''x'' #name ''y'' #packages #() #entry #repl)' '#(#name ''a b'' #packages #() #entry #repl)'
      '#(#name ''x'' #packages #() #entry #repl #heap 12)' '#(#name ''x'' #packages #() #entry #repl #heap 67108864 #heapMax 16777216)'
      '#(#name ''x'' #packages #(1) #entry #repl)' '#(#name ''x'' #packages #(''a'' ''a'') #entry #repl)'
      '#(#name ''x'' #packages #() #entry #repl #steps #(#ici))' '#(#name ''x'' #packages #() #entry #repl #compiler #smalltalk)'
      '#(#name #x #packages #() #entry #repl)' '#( #(' 42 'nil') do: [:s |
      (self expect: [ImageRecipe fromString: s]) to raise: ImageRecipeError]
  ]
  testRefusesHugeText [
    (self expect: [ImageRecipe fromString: (String new: ImageRecipe maxSource + 1 withAll: $ )]) to raise: ImageRecipeError.
    (self expect: [ImageRecipe named: '../packages']) to raise: ImageRecipeError
  ]
  testSummary [
    | s |
    s := (ImageRecipe named: 'minimale') summary.
    (self expect: (s includesSubstring: 'recette : minimale 1')) to beTrue.
    (self expect: (s includesSubstring: 'Compilateur')) to beTrue
  ]
  testBootPlan [
    | plan |
    plan := (ImageRecipe named: 'minimale') bootPlan splitLines.
    (self expect: plan first) to equal: 'heap 16777216'.
    (self expect: (plan includes: 'step warmUp 0')) to beTrue.
    (self expect: (plan includes: 'entry script')) to beTrue.
    (self expect: (plan includes: 'unit 10-object.st')) to beTrue.
    (self expect: (plan anySatisfy: [:l | l = 'unit 93-desktop.st'])) to beFalse
  ]
  testRecipeLineIsReadBack [
    | r |
    r := ImageRecipe named: 'serveur'.
    (self expect: (r recipeLine includes: Character nl)) to beFalse.
    (self expect: (ImageRecipe fromString: r recipeLine)) to equal: r
  ]
  testBootTextIsNoted [
    | old |
    old := ImageRecipe current.
    [ImageRecipe noteBootText: '#(#name ''essai'' #packages #(#all) #entry #repl)'.
     (self expect: ImageRecipe current name) to equal: 'essai'.
     ImageRecipe noteBootText: 'pas une recette'.
     (self expect: ImageRecipe current) to beNil] ensure: [ImageRecipe current: old]
  ]
  "la recette de l'image en cours va dans l'en-tête des images préservées (st image info)"
  testRecipeInPreservedImageHeader [
    | old r |
    old := ImageRecipe current.
    r := ImageRecipe named: 'minimale'.
    [ImageRecipe current: nil.
     (self expect: (ImageFile currentHeader at: ImageHeader recipeKey)) to beNil.
     ImageRecipe current: r.
     (self expect: (ImageFile currentHeader at: ImageHeader recipeKey)) to equal: r recipeLine] ensure: [ImageRecipe current: old]
  ]

  "--- extensions (#extensions, étape 6) : forme vérifiée à la lecture, relue à l'identique"
  testExtensionsAreRead [
    | r |
    r := ImageRecipe fromString: '#(#name ''x'' #packages #(''Compilateur'') #entry #script #extensions #(#(#Interval ''label'' ''color'')))'.
    (self expect: r extensions) to equal: #(#(#Interval 'label' 'color')).
    (self expect: (ImageRecipe fromString: r recipeString)) to equal: r.
    (self expect: (r bootPlan includesSubstring: 'extension Interval label color')) to beTrue.
    "sans extension : rien d'écrit (formes canoniques des recettes livrées inchangées)"
    (self expect: ((ImageRecipe named: 'bureau') recipeString includesSubstring: 'extensions')) to beFalse
  ]
  testRefusesBadExtensions [
    #('#(#Interval)' '#(#interval ''x'')' '#(#Interval ''X'')' '#(#Interval ''x'' ''x'')' '#(#Interval #x)' '#(''Interval'' ''x'')')
      do: [:e |
        (self expect: [ImageRecipe fromString: '#(#name ''x'' #packages #(''Compilateur'') #entry #script #extensions #(' , e , '))'])
          to raise: ImageRecipeError].
    (self expect: [ImageRecipe fromString: '#(#name ''x'' #packages #(''Compilateur'') #entry #script #extensions #(#(#A ''x'') #(#A ''y'')))'])
      to raise: ImageRecipeError
  ]

  "un paquet qui requiert un paquet inconnu (manifeste non fiable) : ImageRecipeError, pas une autre erreur"
  testUnknownRequiredPackageIsAnError [
    | ps r |
    ps := KernelPackages fromSource: '#(#(''A'' '''' #(''Z'') #(''10-object'')))'.
    r := ImageRecipe fromString: '#(#name ''x'' #packages #(''A'') #entry #script)'.
    (self expect: [r unitNamesIn: ps]) to raise: ImageRecipeError
  ]
]
