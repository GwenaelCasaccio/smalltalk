"Bytecodes des méthodes optimisées (épique du JIT adaptatif, étape 3 ; st/20-bytecode.lisp) :
 TEST_CLASS, PUSH_IVAR_OF, STORE_IVAR_OF, PUSH_CONTEXT. Refusés hors d'une méthode optimisée ;
 mêmes résultats interprétés et traduits par le JIT des méthodes (boucles de plus de 10 000 tours)."
"profils des envois tenus pour les traductions qui suivent (sinon : seulement l'optimiseur actif)"
Eval [ Optimizer profileSends ]
Object subclass: OptBSample [
  | a b |
  a [ ^a ]
  setA: v [ a := v ]
  kind: v [ | k | k := v class. ^k == SmallInteger ifTrue: [#small] ifFalse: [#other] ]
  getA: o [ | r | r := o a. ^r ]
  set: o to: v [ o setA: v. ^v ]
  here [ | c | c := nil. ^c ]
]

TestCase subclass: OptimizedBytecodesTest [
  | links |
  OptimizedBytecodesTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [ links := OrderedCollection new ]
  tearDown [ links do: [:m | StructureMirror system linkOptimized: nil for: m dependencies: #()] ]
  asm: nargs [ ^StAssembler nargs: nargs ]
  link: anAssembler as: aSelector [
    | m opt |
    m := OptBSample >> aSelector.
    "cadre au moins aussi grand que celui de l'originale (désoptimisation en place)"
    anAssembler ntemps: m numTemps.
    opt := anAssembler finishSelector: aSelector class: OptBSample.
    opt instVarAt: 3 put: (opt stackSize max: m stackSize).
    links add: m.
    StructureMirror system linkOptimized: opt for: m dependencies: #().
    ^m
  ]
  "kind: v optimisé : TEST_CLASS SmallInteger sur l'argument, puis un saut"
  kindAsm [
    | s p |
    s := self asm: 1.
    s op: 5 x: 0 y: 0.
    s op: 29 x: (s literal: SmallInteger) y: 0.
    p := s jumpForward: 21.
    s op: 13 x: 0 y: 0.
    s op: 4 x: (s literal: #small) y: 0.
    s op: 17 x: 0 y: 0.
    s depth: 1.
    s patch: p.
    s op: 13 x: 0 y: 0.
    s op: 4 x: (s literal: #other) y: 0.
    s op: 17 x: 0 y: 0.
    ^s
  ]
  testOptimizedOpcodesAreRefusedInOrdinaryMethods [
    | m r |
    m := self kindAsm finishSelector: #kindRaw: class: OptBSample.
    r := [OptBSample primInstall: m selector: #kindRaw: mirror: StructureMirror system. #installed]
      on: Error do: [:e | e messageText].
    (self expect: (r includesSubstring: 'optimized-method opcode')) to beTrue.
    (self expect: (OptBSample includesSelector: #kindRaw:)) to beFalse
  ]
  testTestClass [
    | o small other m |
    m := self link: self kindAsm as: #kind:.
    o := OptBSample new.
    small := 0. other := 0.
    1 to: 11000 do: [:i |
      (o kind: i) == #small ifTrue: [small := small + 1].
      (o kind: i printString) == #other ifTrue: [other := other + 1]].
    (self expect: {small. other}) to equal: #(11000 11000).
    (self expect: (o kind: nil)) to equal: #other.
    (self expect: (o kind: 3/4)) to equal: #other.
    "traduite par le JIT des méthodes (un profil, même sans site d'envoi)"
    (self expect: m optimizedVersion sendProfile notNil) to beTrue
  ]
  testPushIvarOf [
    | s o sum |
    s := self asm: 1.
    s op: 30 x: 0 y: 0.
    s op: 17 x: 0 y: 0.
    o := self link: s as: #getA:.
    (self expect: o optimizedVersion sendProfile) to beNil.
    o := OptBSample new setA: 7; yourself.
    sum := 0.
    1 to: 11000 do: [:i | sum := sum + (OptBSample new getA: o)].
    (self expect: sum) to equal: 77000.
    (self expect: (OptBSample >> #getA:) optimizedVersion sendProfile notNil) to beTrue
  ]
  testStoreIvarOf [
    | s o p |
    s := self asm: 2.
    s op: 5 x: 1 y: 0.
    s op: 31 x: 0 y: 0.
    s op: 17 x: 0 y: 0.
    self link: s as: #set:to:.
    o := OptBSample new.
    p := OptBSample new.
    1 to: 11000 do: [:i | p set: o to: i].
    (self expect: o a) to equal: 11000.
    "une valeur jeune dans un objet vieux : la barrière d'écriture la retient"
    Smalltalk gcAtOnce.
    p set: o to: (Array with: 1 with: 2).
    Smalltalk gcAtOnce.
    (self expect: o a) to equal: #(1 2)
  ]
  testPushContext [
    | s m c |
    s := self asm: 0.
    s op: 32 x: 0 y: 0.
    s op: 17 x: 0 y: 0.
    m := self link: s as: #here.
    c := OptBSample new here.
    (self expect: c class) to beIdenticalTo: Context.
    (self expect: c method) to beIdenticalTo: m optimizedVersion.
    (self expect: c receiver class) to beIdenticalTo: OptBSample
  ]
  "octets au hasard (générateur déterministe) : une méthode qui contient un opcode réservé n'est jamais
   installée ; au liage (opcodes permis), le vérificateur répond toujours (refus ou acceptation), sans
   erreur du runtime"
  testRandomCodeIsVerifiedSafely [
    | seed next refusedOrdinary linkOutcomes m |
    seed := 12345.
    next := [:n | seed := (seed * 1103515245 + 12345) \\ 2147483648. seed // 65536 \\ n].
    refusedOrdinary := 0. linkOutcomes := 0.
    m := OptBSample >> #here.
    1 to: 300 do: [:i | | bytes asm cm hasOpt r |
      bytes := (1 to: 3 + (next value: 12)) collect: [:k | (next value: 3) = 0 ifTrue: [29 + (next value: 4)] ifFalse: [next value: 34]].
      hasOpt := bytes anySatisfy: [:b | b between: 29 and: 32].
      asm := self asm: 0.
      asm literal: SmallInteger; literal: #foo.
      cm := asm finishSelector: #here class: OptBSample.
      cm instVarAt: 2 put: 2.
      cm instVarAt: 3 put: 8.
      cm instVarAt: 5 put: (ByteArray withAll: bytes).
      r := [OptBSample primInstall: cm copy selector: #zzRandom mirror: StructureMirror system. #installed] on: Error do: [:e | #refused].
      (hasOpt and: [r == #installed]) ifTrue: [self fail: 'opcode réservé installé : ' , bytes printString].
      (hasOpt and: [r == #refused]) ifTrue: [refusedOrdinary := refusedOrdinary + 1].
      r := [StructureMirror system linkOptimized: cm for: m dependencies: #(). #linked] on: StructureError do: [:e | #refused].
      linkOutcomes := linkOutcomes + 1.
      StructureMirror system linkOptimized: nil for: m dependencies: #()].
    (OptBSample includesSelector: #zzRandom) ifTrue: [OptBSample removeSelector: #zzRandom].
    (self expect: refusedOrdinary > 50) to beTrue.
    (self expect: linkOutcomes) to equal: 300
  ]
]
