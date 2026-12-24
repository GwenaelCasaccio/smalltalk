"Paquets du noyau (82-unitspackages.st, manifeste st/packages.st ; épique #203, étape 1) : chaque
 unité dans un paquet, requis des paquets sans cycle et suffisants pour le chargement, ordre calculé
 égal à l'ordre actuel des fichiers, manifeste lu sans exécution."
TestCase subclass: KernelPackagesTest [
  KernelPackagesTest class >> defaultTimeoutMs [ ^120000 ]

  testEveryUnitIsInExactlyOnePackage [
    | ps names report |
    ps := KernelPackages current.
    names := World kernelFileNames asArray collect: [:f | SystemOrganizer unitStem: f].
    report := WriteStream on: String new.
    names do: [:n | | owners |
      owners := ps packages select: [:p | p unitNames includes: n].
      owners size = 1 ifFalse: [report nextPutAll: n , ' : ' , (owners collect: [:p | p name]) asArray printString; nl]].
    ps packages do: [:p | p unitNames do: [:n |
      (names includes: n) ifFalse: [report nextPutAll: p name , ' : unité inconnue ' , n; nl]]].
    (self expect: report contents) to equal: ''
  ]
  testRequiresAreKnownAndAcyclic [
    | ps |
    ps := KernelPackages current.
    ps packages do: [:p | p requires do: [:n |
      (self expect: (ps named: n) notNil) to beTrue]].
    (self expect: ps requiresCycle) to beNil
  ]
  "ce que chaque unité demande au chargement vient de son paquet ou d'un paquet qu'il requiert
   (transitivement), ou n'est pas une unité (genèse, CLI) ; le message dit quoi requérir"
  testRequiresCoverLoading [
    <timeout: 3600000>
    | ps provider report |
    ps := KernelPackages current.
    provider := Dictionary new.
    KernelUnit allDo: [:u | u provides do: [:n | provider at: n put: u name]].
    report := WriteStream on: String new.
    KernelUnit allDo: [:u | | own closure |
      own := ps packageOf: u name.
      closure := ps closureOf: own.
      u loadNames do: [:n | | from |
        from := provider at: n ifAbsent: [nil].
        from isNil ifFalse: [| q |
          q := ps packageOf: from.
          (closure includes: q name) ifFalse: [
            report nextPutAll: u name , ' (' , own name , ') demande ' , n , ' de ' , from , ' (' , q name , ')'; nl]]]].
    (self expect: report contents) to equal: ''
  ]
  "l'ordre calculé redonne l'ordre des fichiers : même image"
  testLoadOrderIsTheFileOrder [
    <timeout: 3600000>
    (self expect: KernelPackages current loadOrder) to equal: World kernelFileNames asArray
  ]
  testLoadOrderPutsDependenciesFirst [
    | units order |
    units := #('99-zz-b.st' '10-aa-a.st') collect: [:n | KernelUnit named: n].
    (units at: 1) setSource: 'Object subclass: PkgOrderA [ ]'.
    (units at: 2) setSource: 'PkgOrderA subclass: PkgOrderB [ ]'.
    order := KernelPackages loadOrderOf: units.
    (self expect: order) to equal: #('99-zz-b.st' '10-aa-a.st')
  ]

  "--- lecture sans exécution"
  testReadsALiteralManifest [
    | ps |
    ps := KernelPackages fromSource: '#( #(''A'' ''un'' #() #(''10-x'')) #(''B'' ''deux'' #(''A'') #(''20-y'' ''21-z'')) )'.
    (self expect: (ps packages collect: [:p | p name])) to equal: #('A' 'B').
    (self expect: (ps named: 'B') requires) to equal: #('A').
    (self expect: (ps packageOf: '21-z.st') name) to equal: 'B'.
    (self expect: (ps closureOf: (ps named: 'B'))) to equal: #('B' 'A')
  ]
  testRefusesCode [
    #('Smalltalk at: #X put: 1' '#() , #()' '| t | #()' '#(1) . #(2)' '#( #(''A'' ''a'' #() #(1)) )'
      '#( #(''A'' ''a'' #()) )' '#( #(''A'' ''a'' #() #()) #(''A'' ''b'' #() #()) )' '#( #(' 42) do: [:s |
      (self expect: [KernelPackages fromSource: s]) to raise: KernelPackageError]
  ]
  testRefusesHugeText [
    (self expect: [KernelPackages fromSource: (String new: KernelPackages maxSource + 1 withAll: $ )]) to raise: KernelPackageError
  ]
  testFindsACycle [
    | ps |
    ps := KernelPackages fromSource: '#( #(''A'' '''' #(''B'') #()) #(''B'' '''' #(''A'') #()) )'.
    (self expect: ps requiresCycle) to equal: #('A' 'B')
  ]
  "lecture rapide des classes définies (vérification des recettes) : égale à l'analyse"
  testQuickProvidesIsProvides [
    <timeout: 3600000>
    | report |
    report := WriteStream on: String new.
    KernelUnit allDo: [:u |
      u quickProvides asSortedCollection asArray = u provides asSortedCollection asArray ifFalse: [
        report nextPutAll: u name , ' : ' , u quickProvides printString , ' / ' , u provides printString; nl]].
    (self expect: report contents) to equal: ''
  ]
]
