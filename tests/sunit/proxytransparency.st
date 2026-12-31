"Corpus de transparence des mandataires (épique #259, docs/journal/proxys.md). Un mandataire
 neutre (Proxy, 81-proxy.st, avec un gestionnaire PtHandler qui transmet à la cible et compte) doit
 se comporter comme sa cible pour tout ce que la sémantique écrite déclare transparent, et rester
 lui-même pour la réflexion (miroirs : rien n'est transmis). Un test par fuite ; celles qui restent
 sont dans knownLeaks (expectedFailures), et chaque étape de l'épique en retire (un test qui passe
 alors qu'il est attendu en échec fait échouer la suite)."
ProxyHandler subclass: PtHandler [
  | count |
  count [ ^count ifNil: [0] ]
  note [ count := self count + 1 ]
  proxy: p target: t send: s [ self note. ^super proxy: p target: t send: s ]
  proxy: p target: t send: s with: a [ self note. ^super proxy: p target: t send: s with: a ]
  proxy: p target: t send: s with: a with: b [ self note. ^super proxy: p target: t send: s with: a with: b ]
  proxy: p target: t send: s with: a with: b with: c [ self note. ^super proxy: p target: t send: s with: a with: b with: c ]
  proxy: p target: t send: s withArguments: args [ self note. ^super proxy: p target: t send: s withArguments: args ]
]
"membrane : sa cible ne passe jamais par une primitive (le repli travaille par des envois)"
PtHandler subclass: PtMembraneHandler [
  allowsUnwrapping [ ^false ]
]
"gestionnaire qui décide lui-même de la valeur d'un saut en ligne"
ProxyHandler subclass: PtFalseHandler [
  proxy: p target: t send: s [ s == #mustBeBoolean ifTrue: [^false]. ^super proxy: p target: t send: s ]
]
"cible qui définit les noms du protocole des mandataires et de leurs gestionnaires : ils doivent
 lui être transmis"
Object subclass: PtThing [
  targetOf: x [ ^#cible ]
  proxy: p target: t send: s [ ^#cible ]
  doesNotUnderstand: aMessage [ ^#cible ]
  a: a b: b c: c d: d e: e [ ^a + b + c + d + e ]
  a: a b: b c: c d: d [ ^a + b + c + d ]
]

"compte les value… d'un bloc enveloppé (#265)"
ProxyHandler subclass: PtBlockCounter [
  | n |
  n [ ^n ifNil: [0] ]
  proxy: p target: t send: s [ s == #value ifTrue: [n := self n + 1]. ^super proxy: p target: t send: s ]
  proxy: p target: t send: s with: a [ s == #value: ifTrue: [n := self n + 1]. ^super proxy: p target: t send: s with: a ]
  proxy: p target: t send: s with: a with: b [ s == #value:value: ifTrue: [n := self n + 1]. ^super proxy: p target: t send: s with: a with: b ]
]

"méthodes enveloppées par un mandataire de méthode (#265)"
Object subclass: PtWrapped [
  foo [ ^1 ]
  at: a put: b [ ^a * b ]
  + y [ ^y - 1 ]
  fact: n [ ^n <= 1 ifTrue: [1] ifFalse: [n * (self fact: n - 1)] ]
]

MethodProxy subclass: PtTrace [
  | log |
  log [ ^log ifNil: [log := OrderedCollection new] ]
  run: aSelector with: args in: aReceiver [ self log add: aSelector -> args. ^super run: aSelector with: args in: aReceiver ]
]

TestCase subclass: ProxyTransparencyTest [
  ProxyTransparencyTest class >> defaultTimeoutMs [ ^60000 ]
  ProxyTransparencyTest class >> expectedFailures [ ^self knownLeaks ]
  "fuites connues (#260) ; chaque étape de #259 retire celles qu'elle corrige"
  ProxyTransparencyTest class >> knownLeaks [
    ^#()
  ]
  proxy: t [ ^Proxy target: t handler: PtHandler new ]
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
  "aucun nom réservé : même ceux du protocole des mandataires vont à la cible"
  testOwnNamesAreForwarded [
    | p |
    p := self proxy: PtThing new.
    (self expect: (p targetOf: p)) to equal: #cible.
    (self expect: (p proxy: p target: 1 send: #size)) to equal: #cible.
    (self expect: p unknownSelector) to equal: #cible
  ]
  "chaque nombre d'arguments, au-delà de trois par un tableau"
  testEveryArity [
    | h p |
    h := PtHandler new.
    p := Proxy target: PtThing new handler: h.
    (self expect: (p a: 1 b: 2 c: 3 d: 4 e: 5)) to equal: 15.
    (self expect: (p a: 1 b: 2 c: 3 d: 4)) to equal: 10.
    p := Proxy target: 'abcdef' copy handler: h.
    (self expect: p size) to equal: 6.
    (self expect: (p at: 1)) to equal: $a.
    (self expect: (p at: 1 put: $z)) to equal: $z.
    (self expect: (p copyFrom: 2 to: 3)) to equal: 'bc'.
    (self expect: h count) to equal: 6
  ]
  "le gestionnaire seul obtient la cible ; la création exige un ProxyHandler, basicNew est refusé"
  testOnlyTheHandlerUnwraps [
    | h p |
    h := PtHandler new.
    p := Proxy target: 42 handler: h.
    (self expect: (h targetOf: p)) to equal: 42.
    (self expect: (PtHandler new targetOf: p)) to equal: nil.
    (self expect: (h targetOf: 42)) to equal: nil.
    (self expect: (Proxy handlerOf: p) == h) to equal: true.
    (self expect: [Proxy target: 1 handler: Object new]) to raise: Error.
    (self expect: [Proxy basicNew]) to raise: Error
  ]
  testEqualityBothWays [
    | t p |
    t := 'abc' copy.
    p := self proxy: t.
    (self expect: p = t) to equal: true.
    "primitive de la cible en échec avec le mandataire : refaite avec la cible (#263)"
    (self expect: t = p) to equal: true.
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

  "~~ cohérent avec == ; une réponse identique à la cible rend le mandataire"
  testNotIdenticalAndSelfAnswers [
    | t p |
    t := OrderedCollection new.
    p := self proxy: t.
    (self expect: p ~~ t) to equal: true.
    (self expect: p ~~ p) to equal: false.
    (self expect: p yourself == p) to equal: true.
    (self expect: (p add: 3; yourself) == p) to equal: true.
    (self expect: t size) to equal: 1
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
  "le gestionnaire choisit la valeur du saut ; une cible qui n'est pas un booléen : erreur reprenable"
  testHandlerDecidesTheJump [
    (self expect: ((Proxy target: true handler: PtFalseHandler new) ifTrue: [1] ifFalse: [2])) to equal: 2.
    (self expect: [(self proxy: 3) ifTrue: [1]]) to raise: NonBooleanReceiver.
    (self expect: ([(self proxy: 3) ifTrue: [1] ifFalse: [2]] on: NonBooleanReceiver do: [:e | e resume: false])) to equal: 2
  ]
  "nil tests compiled inline (#659, as in Pharo): an identity comparison with nil, so a proxy is
   never nil, even of nil, and its handler sees nothing; the real sends are still forwarded"
  testNilTestsAreIdentity [
    | p h |
    h := PtHandler new.
    p := Proxy target: nil handler: h.
    (self expect: p isNil) to equal: false.
    (self expect: p notNil) to equal: true.
    (self expect: (p ifNil: [#nil]) == p) to equal: true.
    (self expect: (p ifNotNil: [:x | x == p])) to equal: true.
    (self expect: (p ifNil: [#nil] ifNotNil: [:x | #notNil])) to equal: #notNil.
    (self expect: h count) to equal: 0.
    (self expect: (p perform: #isNil)) to equal: true.
    (self expect: (p perform: #ifNil: with: [#nil])) to equal: #nil.
    (self expect: h count) to equal: 2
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

  "chaînes : = des deux côtés, concaténation, comparaison"
  testStringPrimitives [
    | p |
    p := self proxy: 'cd'.
    (self expect: 'cd' = p) to equal: true.
    (self expect: ('ab' , p) size) to equal: 4.
    (self expect: 'ab' < p) to equal: true
  ]
  "collections : =, hash et les comparaisons sont des envois ou des primitives déballées"
  testCollections [
    | p d |
    p := self proxy: 2.
    (self expect: ((Set withAll: #(1 2 3)) includes: p)) to equal: true.
    (self expect: (#(1 2 3) includes: p)) to equal: true.
    (self expect: (#(1 2 3) indexOf: p)) to equal: 2.
    d := Dictionary new. d at: 2 put: #deux.
    (self expect: (d at: p ifAbsent: [nil])) to equal: #deux.
    (self expect: ({self proxy: 3. 1. p} asSortedCollection: [:a :b | a <= b]) asArray) to equal: #(1 2 3)
  ]
  "à travers une membrane, aucune primitive ne reçoit la cible : le repli voit le mandataire, et ce
   qu'il en lit passe par le gestionnaire"
  testMembraneRefusesUnwrapping [
    | h p |
    h := PtMembraneHandler new.
    p := Proxy target: 2 handler: h.
    (self expect: [#(10 20 30) at: p]) to raise: Error.
    (self expect: [4 + p]) to raise: Error.
    p := Proxy target: 'cd' handler: h.
    (self expect: 'ab' , p) to equal: 'abcd'.
    (self expect: h count > 0) to equal: true
  ]

  "--- réflexion : un miroir voit le mandataire sans rien lui transmettre"
  testMirrorDoesNotTrigger [
    | h p m |
    h := PtHandler new.
    p := Proxy target: #(1 2) handler: h.
    m := ObjectMirror on: p.
    (self expect: m fieldNames) to equal: #('target' 'handler' 'unwrap').
    (self expect: m indexedSize) to equal: 0.
    (self expect: [m fieldAt: 1]) to raise: MirrorError.
    (self expect: [m fieldNamed: 'target' put: 3]) to raise: MirrorError.
    (self expect: m printString) to equal: 'a mirror on a Proxy'.
    (self expect: h count) to equal: 0
  ]
  testMirrorClassIsTheProxyClass [
    (self expect: (ObjectMirror on: (self proxy: #(1 2))) objectClass) to equal: Proxy
  ]

  "un cœur (ProxyCore) ne sort jamais : le runtime lui envoie le message directement (33-proxy.lisp,
   proxy-core-direct?), sans substituer self ; ses méthodes rendent donc proxy, jamais self"
  testCoresNeverAnswerSelf [
    | bad |
    bad := OrderedCollection new.
    ProxyCore allSubclasses do: [:c |
      (c name asString includes: $[) ifFalse: [
        c selectors do: [:s | | m src |
          m := c >> s.
          src := m sourceString ifNil: [''].
          (m primitive <= 0 and: [(src includesSubstring: '^') not or: [(src includesSubstring: '^self ]') or: [src includesSubstring: '^self.']]])
            ifTrue: [bad add: c name , '>>' , s]]]].
    (self expect: bad asArray) to equal: #()
  ]

  "mandataire d'un bloc (#265) : value… et numArgs passent par le gestionnaire, partout où un bloc
   est attendu par un envoi (collections, tri, exceptions, ensure:)"
  testBlockProxies [
    | h b |
    h := PtBlockCounter new.
    b := Proxy target: [:x | x * 2] handler: h.
    (self expect: (b value: 3)) to equal: 6.
    (self expect: b numArgs) to equal: 1.
    (self expect: (#(1 2 3) collect: b) asArray) to equal: #(2 4 6).
    (self expect: h n) to equal: 4.
    b := Proxy target: [:x :y | x > y] handler: h.
    (self expect: (#(3 1 2) asSortedCollection: b) asArray) to equal: #(3 2 1).
    b := Proxy target: [42] handler: h.
    (self expect: ([b value] ensure: [nil])) to equal: 42.
    (self expect: (b on: Error do: [:e | 0])) to equal: 42.
    (self expect: ([1 / 0] on: ZeroDivide do: (Proxy target: [:e | -1] handler: h))) to equal: -1.
    (self expect: (true and: b)) to equal: 42
  ]

  "mandataire de méthode (#265) : il trace les appels sans changer les résultats, récursion comprise,
   puis la méthode d'origine revient, la même"
  testMethodProxyTraces [
    | w p orig |
    w := PtWrapped new.
    orig := PtWrapped >> #fact:.
    p := PtTrace on: PtWrapped selector: #fact:.
    p during: [(self expect: (w fact: 5)) to equal: 120. (self expect: p isInstalled) to beTrue].
    (self expect: (p log collect: [:a | a value first]) asArray) to equal: #(5 4 3 2 1).
    (self expect: (PtWrapped >> #fact:) == orig) to beTrue.
    (self expect: (w fact: 5)) to equal: 120.
    (self expect: p log size) to equal: 5.
    p := PtTrace on: PtWrapped selector: #at:put:.
    p during: [(self expect: (w at: 3 put: 4)) to equal: 12].
    p := PtTrace on: PtWrapped selector: #+.
    p during: [(self expect: w + 5) to equal: 4].
    p := PtTrace on: PtWrapped selector: #foo.
    p during: [(self expect: w foo) to equal: 1].
    (self expect: p log first) to equal: #foo -> #()
  ]

  "la méthode d'origine s'exécute sans être cherchée, avec ses arguments vérifiés"
  testValueWithReceiverArguments [
    (self expect: ((PtWrapped >> #at:put:) valueWithReceiver: PtWrapped new arguments: #(6 7))) to equal: 42.
    (self expect: [(PtWrapped >> #at:put:) valueWithReceiver: PtWrapped new arguments: #(6)]) to raise: Error.
    (self expect: [(PtWrapped >> #at:put:) valueWithReceiver: 3 arguments: #(6 7)]) to raise: Error
  ]

  "chargement paresseux (#265) : une classe chargée au premier envoi, puis le nom relié à elle"
  testLazyClassLoadsOnFirstSend [
    | n p |
    n := 0.
    p := Proxy lazyAt: #PtLazyClass in: Smalltalk loading: [n := n + 1. PtWrapped].
    [(self expect: n) to equal: 0.
     p identityHash.
     (self expect: n) to equal: 0.
     (self expect: p new foo) to equal: 1.
     (self expect: p name) to equal: #PtWrapped.
     (self expect: n) to equal: 1.
     (self expect: (Smalltalk at: #PtLazyClass)) to beIdenticalTo: PtWrapped.
     (self expect: (p new at: 2 put: 3)) to equal: 6.
     (self expect: n) to equal: 1]
      ensure: [(Smalltalk includesKey: #PtLazyClass) ifTrue: [Smalltalk removeKey: #PtLazyClass]]
  ]

  "outils : afficher et inspecter ne déclenchent pas le mandataire ; la cible à la demande"
  testToolsDoNotTrigger [
    | h p f |
    h := PtHandler new.
    p := Proxy target: #(1 2) handler: h.
    (self expect: (ToolEval print: p)) to equal: 'a Proxy (PtHandler)'.
    f := Inspector new fieldsOf: p.
    (self expect: (f collect: [:a | a key]) asArray) to equal: #('self' 'gestionnaire' 'cible').
    (self expect: (f at: 3) value) to equal: #(1 2).
    (self expect: (TyType ofValue: p) = TyType any) to equal: true.
    (self expect: h count) to equal: 0
  ]

  "--- sérialisation : aujourd'hui la cible est copiée par les envois transmis ; garde pour #269"
  testWireCopiesTheTarget [
    (self expect: (Wire decode: (Wire encode: (self proxy: #(1 2))))) to equal: #(1 2)
  ]
]
