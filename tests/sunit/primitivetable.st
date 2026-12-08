"Table des primitives (plan « sans globales, primitives explicites », étape 1) : une primitive est
 déclarée une seule fois (21-primtable.lisp : numéro, nom, genre) ; le source la désigne par son nom
 (<primitive: #nom>), résolu de la même façon par les deux compilateurs."
TestCase subclass: PrimitiveTableTest [
  testLookup [
    (self expect: (Primitive numberOf: #fsSys)) to equal: 134.
    (self expect: (Primitive nameOf: 134)) to equal: #fsSys.
    (self expect: (Primitive genreOf: 134)) to equal: 6.
    (self expect: (Primitive genreNameOf: 134)) to equal: #system.
    (self expect: (Primitive genreOf: 1)) to equal: 0.
    (self expect: (Primitive numberOf: #noSuchPrimitive)) to beNil.
    (self expect: (Primitive nameOf: 0)) to beNil.
    (self expect: (Primitive nameOf: 511)) to beNil.
    (self expect: (Primitive nameOf: -3)) to beNil.
    (self expect: (Primitive nameOf: SmallInteger maxVal)) to beNil.
    (self expect: (Primitive primInfo: 'x' , (String new: 300 withAll: $y))) to beNil
  ]
  "les genres sont ceux des refus dans un vat léger (anciennes plages de vat-deny)"
  testGenres [
    #(#(50 1) #(80 2) #(74 3) #(176 4) #(187 5) #(169 6) #(130 7) #(245 8) #(272 9) #(303 10) #(306 3) #(349 0))
      do: [:p | (self expect: (Primitive genreOf: (p at: 1))) to equal: (p at: 2)]
  ]
  testNamesAreUnique [
    | all names |
    all := Primitive all.
    names := all collect: [:a | a at: 2].
    (self expect: names asSet size) to equal: names size.
    (self expect: all size > 250) to beTrue.
    (self expect: (all allSatisfy: [:a | (Primitive numberOf: (a at: 2)) = (a at: 1)])) to beTrue
  ]
  "toute méthode à primitive du noyau désigne une primitive déclarée"
  testKernelPrimitivesAreDeclared [
    <timeout: 120000>
    | inv undeclared |
    inv := BindingInventory kernel.
    undeclared := inv primitiveNumbers reject: [:n | (Primitive nameOf: n) notNil].
    (self expect: undeclared asArray) to equal: #().
    (self expect: (Object compiledMethodAt: #==) primitiveName) to equal: #objectIdentical.
    (self expect: (Object compiledMethodAt: #yourself) primitiveName) to beNil
  ]
  "même méthode, nom ou numéro, avec le compilateur du runtime et le compilateur Smalltalk"
  testBothCompilersResolveNames [
    | a b c |
    a := StCompiler primLispCompile: 'zzPrimByName [ <primitive: #objectIdentical> ^false ]' in: PrimitiveTableTest.
    b := StCompiler compile: 'zzPrimByName [ <primitive: #objectIdentical> ^false ]' in: PrimitiveTableTest install: false.
    c := StCompiler compile: 'zzPrimByName [ <primitive: 20> ^false ]' in: PrimitiveTableTest install: false.
    (self expect: a primitive) to equal: 20.
    (self expect: b primitive) to equal: 20.
    (self expect: c primitive) to equal: 20.
    (self expect: (a instVarAt: 5)) to equal: (b instVarAt: 5)
  ]
  "même erreur (ligne et message) des deux compilateurs"
  testUnknownNameIsACompileError [
    | src l s |
    src := 'zzBad [', (String with: (Character value: 10)), ' <primitive: #noSuchPrimitive> ^1 ]'.
    l := StCompiler primLispCompile: src in: PrimitiveTableTest.
    s := StCompiler compile: src in: PrimitiveTableTest install: false.
    (self expect: l) to equal: #(2 'unknown primitive name').
    (self expect: s isCompileError) to beTrue.
    (self expect: {s line. s messageText}) to equal: #(2 'unknown primitive name')
  ]
]
