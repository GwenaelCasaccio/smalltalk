"Profil des envois du JIT des méthodes (épique du JIT adaptatif, étape 1) : classes vues par
 chaque site d'envoi d'une méthode traduite, notées par le chemin lent du cache en ligne ; le profil
 survit aux collectes, une méthode redéfinie en a un neuf."
"profils des envois tenus pour les traductions qui suivent (sinon : seulement l'optimiseur actif)"
Eval [ Optimizer profileSends ]
Object subclass: SendProfileSample [
  | x |
  x [ ^x ]
  setX: v [ x := v ]
]

TestCase subclass: SendProfileTest [
  | added |
  SendProfileTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [ added := OrderedCollection new ]
  tearDown [ added asSet do: [:s | SendProfileSample removeSelector: s] ]
  "méthode neuve de SendProfileSample (chaque test a la sienne : un profil ne se vide pas)"
  fresh: aSource [
    | sel |
    sel := aSource lines first asSymbol.
    SendProfileSample compile: aSource.
    added add: sel.
    ^SendProfileSample >> sel
  ]
  "appelle aBlock jusqu'à ce que la méthode m soit traduite (au plus 30 000 fois) ; saute le test
   si le JIT des méthodes est coupé"
  heat: m with: aBlock [
    | n |
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'JIT des méthodes coupé'].
    ^m
  ]
  "classes de chaque site (dans l'ordre du code), en tableaux"
  allClasses: m [ ^m sendProfile collect: [:s | (s at: 2) asArray] ]
  firstSite: m [ ^m sendProfile at: 1 ]
  testUntranslatedMethodHasNoProfile [
    (self expect: (SendProfileSample >> #x) sendProfile) to beNil.
    (self expect: (self fresh: 'cold: v [ ^v printString ]') sendProfile) to beNil
  ]
  testMonomorphicSite [
    | m s |
    m := self fresh: 'mono: v [ ^v printString size ]'.
    self heat: m with: [SendProfileSample new mono: 3].
    s := m sendProfile.
    (self expect: s isEmpty) to beFalse.
    (self expect: (s allSatisfy: [:e | (e at: 1) isInteger and: [(e at: 3) == false]])) to beTrue.
    (self expect: (self firstSite: m) first > 0) to beTrue.
    (self expect: ((self firstSite: m) at: 2) asArray) to equal: {SmallInteger}
  ]
  testPolymorphicSiteKeepsEachClassOnce [
    | m first |
    m := self fresh: 'poly: v [ ^v printString ]'.
    self heat: m with: [SendProfileSample new poly: 3; poly: 'a'].
    1 to: 50 do: [:i | SendProfileSample new poly: i; poly: 'b'; poly: #c].
    first := self firstSite: m.
    (self expect: ((first at: 2) collect: [:c | c name asString]) asSortedCollection asArray) to equal: #('SmallInteger' 'String' 'Symbol').
    (self expect: (first at: 2) size) to equal: 3.
    (self expect: (first at: 3)) to beFalse
  ]
  testMegamorphicSite [
    | m first |
    m := self fresh: 'mega: v [ ^v printString ]'.
    self heat: m with: [SendProfileSample new mega: 1].
    {'a'. #b. 3/4. 2.5. nil. true. $c} do: [:v | SendProfileSample new mega: v].
    first := self firstSite: m.
    (self expect: (first at: 3)) to beTrue.
    (self expect: (first at: 2) size) to equal: 4
  ]
  testProfileSurvivesCollections [
    | m before |
    m := self fresh: 'poke: v [ self setX: v. ^v printString ]'.
    self heat: m with: [SendProfileSample new poke: 1].
    before := self allClasses: m.
    Smalltalk gcAtOnce. Smalltalk gcAtOnce.
    (self expect: (self allClasses: m)) to equal: before.
    "après la collecte (cache en ligne vidé), une classe déjà vue n'est pas notée deux fois"
    1 to: 100 do: [:i | SendProfileSample new poke: i].
    (self expect: (self allClasses: m)) to equal: before
  ]
  testRedefinedMethodStartsAFreshProfile [
    | old new |
    old := self fresh: 'twice: v [ ^v printString , v printString ]'.
    self heat: old with: [SendProfileSample new twice: 7].
    new := self fresh: 'twice: v [ ^v printString , v printString ]'.
    (self expect: new == old) to beFalse.
    (self expect: new sendProfile) to beNil.
    (self expect: old sendProfile notNil) to beTrue
  ]
  "le profil rendu est une copie : la changer ne change pas celui du runtime"
  testProfileIsACopy [
    | m s |
    m := self fresh: 'copy: v [ ^v printString ]'.
    self heat: m with: [SendProfileSample new copy: 1].
    s := m sendProfile.
    (s at: 1) at: 2 put: #().
    (self expect: ((self firstSite: m) at: 2) isEmpty) to beFalse
  ]
]
