"Corpus de transparence des mandataires (épique #259, étape 0 : #260). Un mandataire neutre
 (PtProxy : sans superclasse, doesNotUnderstand: qui transmet à sa cible et compte) doit se
 comporter comme sa cible pour tout ce que la sémantique écrite des étapes suivantes déclare
 transparent, et rester lui-même pour la réflexion (miroirs : rien n'est transmis). Un test par
 fuite ; ceux qui échouent aujourd'hui sont dans expectedFailures, et chaque étape de l'épique en
 retire (un test qui passe alors qu'il est attendu en échec fait échouer la suite)."
Object subclass: PtHandler [
  | count |
  count [ ^count ifNil: [0] ]
  note [ count := self count + 1 ]
]
"cible qui définit les noms propres du mandataire : ils doivent lui être transmis"
Object subclass: PtThing [
  ptTarget [ ^#cible ]
  ptSetTarget: t handler: h [ ^#cible ]
]
Object subclass: PtProxy [
  | ptTarget ptHandler |
  PtProxy class >> on: t [ ^self on: t handler: PtHandler new ]
  PtProxy class >> on: t handler: h [ ^self basicNew ptSetTarget: t handler: h ]
  ptSetTarget: t handler: h [ ptTarget := t. ptHandler := h ]
  ptTarget [ ^ptTarget ]
  doesNotUnderstand: aMessage [
    ptHandler note.
    ^ptTarget perform: aMessage selector withArguments: aMessage arguments
  ]
]
Eval [ PtProxy instVarAt: 1 put: nil ]

TestCase subclass: ProxyTransparencyTest [
  ProxyTransparencyTest class >> defaultTimeoutMs [ ^60000 ]
  ProxyTransparencyTest class >> expectedFailures [ ^self knownLeaks ]
  "fuites connues (#260) ; chaque étape de #259 retire celles qu'elle corrige"
  ProxyTransparencyTest class >> knownLeaks [
    ^#(#testOwnNamesAreForwarded #testIdentityHashAgreesWithIdentity
      #testIfTrue #testAndOr #testWhileTrue #testHotInlinedForms
      #testPrimitiveArguments #testArithmeticWithProxyArgument #testMirrorDoesNotTrigger #testMirrorClassIsTheProxyClass)
  ]
  proxy: t [ ^PtProxy on: t ]
  "une erreur pendant un test du corpus est une fuite : un échec (attendu ou non), pas une erreur"
  runCase [ [super runCase] on: Error do: [:e | e return: (self fail: 'fuite : ' , e messageText)] ]
  choose: x [ ^x ifTrue: [#oui] ifFalse: [#non] ]

  "--- envois"
  testObjectMessagesAreForwarded [
    | p |
    p := self proxy: #(1 2 3).
    (self expect: p printString) to equal: '(1 2 3 )'.
    (self expect: p size) to equal: 3.
    (self expect: (p at: 2)) to equal: 2.
    (self expect: (p respondsTo: #do:)) to equal: true.
    (self expect: (p isKindOf: Array)) to equal: true.
    (self expect: (p perform: #first)) to equal: 1.
    (self expect: (p collect: [:x | x * 2])) to equal: #(2 4 6)
  ]
  "noms réservés : les méthodes du mandataire lui-même ne sont pas transmises"
  testOwnNamesAreForwarded [
    | p |
    p := self proxy: PtThing new.
    (self expect: p ptTarget) to equal: #cible.
    (self expect: (p ptSetTarget: 1 handler: 2)) to equal: #cible
  ]
  testEqualityBothWays [
    | t p |
    t := 'abc' copy.
    p := self proxy: t.
    (self expect: p = t) to equal: true.
    (self expect: t = p) to equal: false.
    (self expect: p hash) to equal: t hash
  ]

  "--- identité (sémantique par défaut, #262 : le mandataire est un objet distinct)"
  testIdentityIsDistinct [
    | t p |
    t := Object new.
    p := self proxy: t.
    (self expect: p == t) to equal: false.
    (self expect: p == p) to equal: true
  ]
  "identityHash cohérent avec == : sinon une table par identité range le mandataire à la place
   de sa cible"
  testIdentityHashAgreesWithIdentity [
    | t p s |
    t := Object new.
    p := self proxy: t.
    (self expect: p identityHash = t identityHash) to equal: false.
    s := IdentitySet new. s add: t.
    (self expect: (s includes: p)) to equal: false
  ]

  "--- formes inlinées"
  testIfTrue [
    (self expect: (self choose: (self proxy: true))) to equal: #oui.
    (self expect: ((self proxy: false) ifFalse: [1] ifTrue: [2])) to equal: 1
  ]
  testAndOr [
    (self expect: ((self proxy: true) and: [7])) to equal: 7.
    (self expect: ((self proxy: false) or: [8])) to equal: 8
  ]
  testWhileTrue [
    | n p |
    n := 0.
    p := self proxy: true.
    [n < 3 and: [p]] whileTrue: [n := n + 1].
    (self expect: n) to equal: 3
  ]
  testToDoWithProxyBound [
    | s |
    s := 0.
    1 to: (self proxy: 4) do: [:i | s := s + i].
    (self expect: s) to equal: 10
  ]
  testHotInlinedForms [
    | p r |
    p := self proxy: true.
    1 to: 20000 do: [:i | self choose: i odd].
    r := (1 to: 50) collect: [:i | self choose: p].
    (self expect: r asSet asArray) to equal: #(#oui)
  ]

  "--- class : transmise (le gestionnaire neutre rend celle de la cible) ; garde de non-régression
   pour #262, où class devient intercepté"
  testClassIsIntercepted [
    (self expect: (self proxy: #(1 2)) class) to equal: Array.
    (self expect: (self proxy: 3) class) to equal: SmallInteger
  ]

  "--- primitives"
  testArithmeticWithProxyReceiver [
    (self expect: (self proxy: 3) + 4) to equal: 7.
    (self expect: (self proxy: 3) < 4) to equal: true
  ]
  testArithmeticWithProxyArgument [
    (self expect: 4 + (self proxy: 3)) to equal: 7.
    (self expect: 4 < (self proxy: 3)) to equal: false.
    (self expect: 2.5 * (self proxy: 2)) to equal: 5.0
  ]
  testPrimitiveArguments [
    (self expect: 'ab' , (self proxy: 'cd')) to equal: 'abcd'.
    (self expect: (#(10 20 30) at: (self proxy: 2))) to equal: 20.
    (self expect: (Array new: (self proxy: 2)) size) to equal: 2
  ]

  "--- réflexion : un miroir voit le mandataire sans rien lui transmettre"
  testMirrorDoesNotTrigger [
    | h p m |
    h := PtHandler new.
    p := PtProxy on: #(1 2) handler: h.
    m := ObjectMirror on: p.
    m objectClass. m fieldNames. m indexedSize. (m indexedAt: 1).
    (self expect: h count) to equal: 0
  ]
  testMirrorClassIsTheProxyClass [
    (self expect: (ObjectMirror on: (self proxy: #(1 2))) objectClass) to equal: PtProxy
  ]

  "--- sérialisation : aujourd'hui la cible est copiée par les envois transmis ; garde pour #269"
  testWireCopiesTheTarget [
    (self expect: (Wire decode: (Wire encode: (self proxy: #(1 2))))) to equal: #(1 2)
  ]
]
