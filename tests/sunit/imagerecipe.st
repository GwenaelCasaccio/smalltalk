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
    r := ImageRecipe fromString: '#(#name ''x'' #packages #(''Noyau'') #entry #repl #steps #(#warmUp #absorbLoaded))'.
    (self expect: r steps) to equal: #(#absorbLoaded #warmUp).
    (self expect: r compiler) to equal: #smalltalk.
    (self expect: r files) to equal: #().
    (self expect: r worldTemplate) to beFalse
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
      '#(#name ''x'' #packages #() #entry #repl #steps #(#ici))' '#(#name ''x'' #packages #() #entry #repl #worldTemplate 1)'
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
]
