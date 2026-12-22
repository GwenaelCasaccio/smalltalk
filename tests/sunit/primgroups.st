"Groupes des primitives (épique #299, étape 8f) : le groupe déclaré de chaque primitive dans
 st/21-primtable.lisp est la fonction run-primK! qui la fait, lue dans les sources Lisp (clés des case
 sur n, et fonctions auxquelles le groupe passe n argc) ; une primitive qu'aucun groupe ne fait est
 déclarée au groupe 0 (elle échoue toujours, ou do-prim! l'active)"
TestCase subclass: PrimGroupsTest [
  env [ ^LispEnvironment runtime ]
  "source Lisp d'origine d'une fonction (celle que remplace un module de l'objet de l'amorçage comprise)"
  sourceOf: aName [
    | f |
    f := (self env functionNamed: '(lisp) ' , aName) ifNil: [self env functionNamed: aName].
    ^f isNil ifTrue: [nil] ifFalse: [f source]
  ]
  "la source sans commentaires ni chaînes"
  strip: aString [
    | out in c |
    out := WriteStream on: String new. in := ReadStream on: aString.
    [in atEnd] whileFalse: [
      c := in next.
      c = $; ifTrue: [[in atEnd or: [in peek = Character lf]] whileFalse: [in next]. c := $ ].
      c = $" ifTrue: [
        [in atEnd or: [in peek = $"]] whileFalse: [in next = $\ ifTrue: [in atEnd ifFalse: [in next]]].
        in atEnd ifFalse: [in next]. c := $ ].
      out nextPut: c].
    ^out contents
  ]
  "numéros que fait la fonction : clés des clauses de ses (case n …), puis les fonctions appelées
   par (f n argc) qui ne sont pas des groupes"
  keysOf: aName seen: seen [
    | t r |
    r := Set new.
    (seen includes: aName) ifTrue: [^r].
    seen add: aName.
    t := (self sourceOf: aName) ifNil: [^r].
    t := self strip: t.
    (self positionsOf: '(case n' in: t) do: [:p | r addAll: (self caseKeysIn: t from: p + 7)].
    (self calleesWithN: t) do: [:g |
      (self groupNames includes: g) ifFalse: [
        r addAll: (self keysOf: g seen: seen)]].
    ^r
  ]
  positionsOf: aPattern in: t [
    | r i |
    r := OrderedCollection new. i := 1.
    [i := t indexOfSubstring: aPattern startingAt: i. i > 0] whileTrue: [
      ((t at: i + aPattern size ifAbsent: [$ ]) isLetter or: [(t at: i + aPattern size ifAbsent: [$ ]) = $-]) ifFalse: [r add: i].
      i := i + 1].
    ^r
  ]
  "clés des clauses ((k …) …) au premier niveau du case qui commence à p"
  caseKeysIn: t from: p [
    | r d i |
    r := Set new. d := 1. i := p.
    [d > 0 and: [i <= t size]] whileTrue: [| c |
      c := t at: i.
      c = $( ifTrue: [
        d := d + 1.
        (d = 2 and: [(t at: i + 1 ifAbsent: [$ ]) = $(]) ifTrue: [| j ks |
          j := t indexOf: $) startingAt: i + 2.
          ks := (t copyFrom: i + 2 to: j - 1) substrings.
          (ks notEmpty and: [ks allSatisfy: [:k | k notEmpty and: [k allSatisfy: [:ch | ch isDigit]]]])
            ifTrue: [ks do: [:k | r add: k asNumber]]]].
      c = $) ifTrue: [d := d - 1].
      i := i + 1].
    ^r
  ]
  "noms f des appels (f n argc)"
  calleesWithN: t [
    | r |
    r := Set new.
    (self positionsOf: ' n argc)' in: t) do: [:p | | j |
      j := p.
      [j > 1 and: [(t at: j - 1) ~= $( and: [(t at: j - 1) ~= $ ]]] whileTrue: [j := j - 1].
      (j > 1 and: [(t at: j - 1) = $(]) ifTrue: [r add: (t copyFrom: j to: p - 1)]].
    ^r
  ]
  groupNames [ ^#('run-prim!' 'run-prim2!' 'run-prim3!' 'run-prim4!' 'run-prim5!' 'run-prim6!' 'run-prim7!' 'run-prim8!' 'run-prim9!' 'run-prim10!' 'run-prim11!') ]
  declaredGroupOf: n [ ^(Lisp read: (Lisp globalNamed: 'prim-group') value + n) bitAnd: 255 ]

  testEachPrimitiveHasTheGroupThatDoesIt [
    <timeout: 120000>
    | owner wrong |
    owner := Dictionary new.
    self groupNames doWithIndex: [:g :k |
      (self keysOf: g seen: Set new) do: [:n | (owner at: n ifAbsentPut: [OrderedCollection new]) add: k]].
    (self expect: (owner select: [:ks | ks size > 1]) isEmpty) to beTrue.
    wrong := OrderedCollection new.
    Primitive all do: [:a | | n expected |
      n := a first.
      expected := (owner at: n ifAbsent: [#(0)]) first.
      (self declaredGroupOf: n) = expected ifFalse: [wrong add: n -> expected]].
    (self expect: wrong asArray) to equal: #()
  ]
  "sans groupe : les valeurs des blocs (activées par do-prim!) et les marques des exceptions"
  testPrimitivesWithoutGroupAreKnown [
    | none |
    none := ((Primitive all select: [:a | (self declaredGroupOf: a first) = 0]) collect: [:a | a first]) asArray.
    (self expect: none) to equal: #(100 101 102 103 104 120 123 124)
  ]
  "une primitive sans groupe échoue : son repli répond (ensure: s'exécute)"
  testAPrimitiveWithoutGroupFails [
    | r |
    r := OrderedCollection new.
    [r add: 1] ensure: [r add: 2].
    (self expect: r asArray) to equal: #(1 2)
  ]
]
