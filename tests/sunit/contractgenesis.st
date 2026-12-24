"Genèse et contrat runtime ↔ image (épique #203, étape 6, #210) : une seule liste des classes du
 runtime (le contrat), la genèse qui ne crée que des classes du contrat, et l'import d'une image
 d'une recette réduite (classes absentes)."
TestCase subclass: ContractGenesisTest [
  ContractGenesisTest class >> defaultTimeoutMs [ ^120000 ]

  testDeployerListIsTheContract [
    (self expect: Deployer runtimeClassNames) to equal: ImageContract current runtimeClassNames asArray.
    (self expect: (Deployer runtimeClassNames includes: 'Context')) to beTrue
  ]
  "classes créées par la genèse (makeClass:… du runtime) : toutes au contrat ; et toute classe du
   contrat est créée par la genèse ou définie par une unité du noyau"
  testGenesisMakesOnlyContractClasses [
    | src made names i missing |
    src := (KernelUnit named: '99-xsystemzruntime.st') source.
    made := OrderedCollection new.
    i := 1.
    [(i := src indexOfSubstring: 'makeClass: ''''' startingAt: i) > 0] whileTrue: [| j |
      j := src indexOf: $' startingAt: i + 13.
      made add: (src copyFrom: i + 13 to: j - 1).
      i := j].
    (self expect: made size) to beAtLeast: 25.
    names := ImageContract current runtimeClassNames.
    (self expect: (made reject: [:n | names includes: n]) asArray) to equal: #().
    missing := names reject: [:n | (made includes: n) or: [
      World kernelFileNames anySatisfy: [:f | ((KernelUnit named: f) source indexOfSubstring: ' subclass: ' , n , ' [') > 0]]].
    (self expect: missing asArray) to equal: #()
  ]
  "formes du contrat : celles des classes vivantes (format, champs fixes, noms des champs)"
  testContractLayoutsAreTheLiveClasses [
    | c |
    c := ImageContract current.
    c runtimeClassNames do: [:n | | k l |
      k := Smalltalk at: n asSymbol.
      l := c layoutOf: n.
      (self expect: (k instVarAt: 3)) to equal: (l at: 1).
      (self expect: ((k allInstVarNames first: (l at: 3) size) asArray)) to equal: (l at: 3) asArray]
  ]
  "une image d'une recette réduite (classes du contrat absentes) s'importe ; rien d'autre ne diffère"
  testContractAcceptsAbsentClasses [
    | c other |
    c := ImageContract current.
    (self expect: (c accepts: c)) to beTrue.
    other := ImageContract fromText: (self text: c text replacing: 'class Rect ' with: 'class Rect absent').
    (self expect: (c accepts: other)) to beTrue.
    "l'inverse : l'image a une classe que le runtime n'a pas"
    (self expect: (other accepts: c)) to beFalse.
    other := ImageContract fromText: (self text: c text replacing: 'class Rect ' with: 'class Rect 0 5 x y width height z').
    (self expect: (c accepts: other)) to beFalse
  ]
  "aText dont la ligne qui commence par aPrefix est remplacée par aLine"
  text: aText replacing: aPrefix with: aLine [
    | s |
    s := WriteStream on: String new.
    aText splitLines do: [:l | s nextPutAll: ((l startsWith: aPrefix) ifTrue: [aLine] ifFalse: [l]); nl].
    ^s contents
  ]
]
