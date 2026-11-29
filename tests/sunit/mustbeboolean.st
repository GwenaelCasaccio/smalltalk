"Saut conditionnel compilé en ligne sur une valeur qui n'est pas un booléen : le runtime envoie
 mustBeBoolean (interpréteur et code traduit par le JIT) ; Object>>mustBeBoolean signale
 NonBooleanReceiver, une erreur ordinaire et reprenable ; les mandataires (Promise, FarRef,
 LightRef, MembraneRef, EventualRef, Mock) répondent eux-mêmes. Avant : erreur fatale du runtime
 (toute la VM, ou le conteneur)."
TestCase subclass: MustBeBooleanTest [
  MustBeBooleanTest class >> defaultTimeoutMs [ ^60000 ]
  choose: x [ ^x ifTrue: [#oui] ifFalse: [#non] ]
  both: x [ ^x and: [true] ]
  loop: x [ | n | n := 0. [x] whileTrue: [n := n + 1. ^n]. ^n ]

  testOrdinaryErrorWithTheValue [
    | e |
    e := [3 ifTrue: [4]] on: Error do: [:x | x].
    (self expect: e class) to equal: NonBooleanReceiver.
    (self expect: e object) to equal: 3.
    (self expect: e messageText) to equal: 'non-boolean receiver: SmallInteger'.
    (self expect: [nil ifFalse: [1]]) to raise: NonBooleanReceiver
  ]
  testResumeWithABoolean [
    (self expect: ([self choose: 7] on: NonBooleanReceiver do: [:x | x resume: true])) to equal: #oui.
    (self expect: ([self choose: 7] on: NonBooleanReceiver do: [:x | x resume: false])) to equal: #non.
    (self expect: ([self both: 'a'] on: NonBooleanReceiver do: [:x | x resume: false])) to equal: false.
    (self expect: ([self loop: 0] on: NonBooleanReceiver do: [:x | x resume: true])) to equal: 1
  ]
  "méthodes chaudes (traduites par le JIT des méthodes) : même comportement"
  testHotMethods [
    | r |
    1 to: 20000 do: [:i | self choose: i odd. self both: i even. self loop: false].
    r := OrderedCollection new.
    #(1 nil 'x') do: [:v |
      r add: ([self choose: v] on: NonBooleanReceiver do: [:x | x resume: false]).
      r add: ([self both: v] on: NonBooleanReceiver do: [:x | x object])].
    (self expect: r asArray) to equal: {#non. 1. #non. nil. #non. 'x'}.
    (self expect: (self choose: true)) to equal: #oui
  ]
  "un mandataire ne transmet pas le message : erreur sur place, qui dit quoi faire"
  testProxies [
    | p |
    p := Promise fulfilled: 3.
    (self expect: [p ifTrue: [1]]) to raise: NonBooleanReceiver withMessage: 'non-boolean receiver: a Promise (use then:, or wait outside a turn)'.
    (self expect: [(3 eventual + 1) ifTrue: [1]]) to raise: NonBooleanReceiver.
    (self expect: [(self mock: 'm') ifTrue: [1]]) to raise: NonBooleanReceiver
  ]
  "dans un vat léger : la promesse est rompue, le vat et l'hôte continuent"
  testLightVat [
    | v p e |
    v := Vat light: 'mustbeboolean'.
    [p := v evaluate: '3 ifTrue: [4]'.
     e := [p wait. nil] on: BrokenPromise do: [:x | x reason].
     (self expect: e class) to equal: NonBooleanReceiver.
     (self expect: (v evaluate: '1 + 1') wait) to equal: 2] ensure: [v stop]
  ]
  "dans un conteneur : erreur ordinaire (le conteneur reste vivant) ; une FarRef en condition"
  testContainer [
    | w |
    w := VmWorld new.
    [(self expect: [w evaluate: '3 ifTrue: [4]']) to raise: WorldError.
     (self expect: w isAlive) to beTrue.
     (self expect: (w evaluate: '6 * 7')) to equal: 42.
     (self expect: [w root ifTrue: [1]]) to raise: NonBooleanReceiver withMessage: 'non-boolean receiver: a FarRef (a remote object: use then:)'] ensure: [w kill]
  ]
]
