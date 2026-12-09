"Primitives en objets (plan des primitives distantes, étape 1) : Primitive named: / number: rendent un
 objet de la table ; l'appliquer envoie le message de la méthode qui la porte (même résultat, même
 repli, mêmes refus que l'appel direct) ; BoundPrimitive : le droit d'appeler une primitive, sous une
 capacité qui doit en permettre le genre."
Object subclass: PrimHost [
  "porte la primitive de l'addition, comme SmallInteger>>+ (repli : 0)"
  twice: n [ ^n + n ]
]

PrimHost subclass: PrimHostChild [
]

TestCase subclass: PrimitiveObjectTest [
  testNamedAndNumberAreTheSamePrimitive [
    | p |
    p := Primitive named: #fsSys.
    (self expect: p number) to equal: (Primitive numberOf: #fsSys).
    (self expect: p name) to equal: #fsSys.
    (self expect: p genre) to equal: 6.
    (self expect: p genreName) to equal: #system.
    (self expect: p isAuthority) to beTrue.
    (self expect: p) to equal: (Primitive number: p number).
    (self expect: p hash) to equal: (Primitive number: p number) hash.
    (self expect: p printString) to equal: 'a Primitive(#fsSys ' , p number printString , ', system)'.
    (self expect: (Primitive named: 'smallIntegerAdd') isAuthority) to beFalse.
    (self expect: (Primitive named: #smallIntegerAdd) isFastPath) to beTrue
  ]
  testUnknownPrimitivesAreRefused [
    (self expect: [Primitive named: #noSuchPrimitive] ) to raise: PrimitiveError.
    (self expect: [Primitive number: 0]) to raise: PrimitiveError.
    (self expect: [Primitive number: 511]) to raise: PrimitiveError.
    (self expect: [Primitive number: 'x']) to raise: PrimitiveError.
    (self expect: [Primitive new]) to raise: PrimitiveError
  ]
  testDeclaredAndAuthority [
    | all auth |
    all := Primitive declared.
    auth := Primitive authority.
    (self expect: all size) to equal: Primitive all size.
    (self expect: (auth allSatisfy: [:p | p genre > 0])) to beTrue.
    (self expect: (auth includes: (Primitive named: #fsSys))) to beTrue.
    (self expect: (auth includes: (Primitive named: #smallIntegerAdd))) to beFalse
  ]
  testMethodsCarryingIt [
    | ms |
    ms := (Primitive named: #fsSys) methods.
    (self expect: ms notEmpty) to beTrue.
    (self expect: (ms allSatisfy: [:m | m primitive = (Primitive numberOf: #fsSys)])) to beTrue.
    (self expect: (ms collect: [:m | m selector])) to include: #capSys:a:b:cap:
  ]
  "appliquer = envoyer le message de la méthode qui la porte"
  testValueSendsTheCarryingMethod [
    | add |
    add := Primitive named: #smallIntegerAdd.
    (self expect: (add value: 3 value: 4)) to equal: 7.
    (self expect: (add value: 3 withArguments: #(4))) to equal: 7.
    (self expect: ((Primitive named: #systemDictionaryClassGeneration) value: Smalltalk))
      to equal: Smalltalk classGeneration
  ]
  "la primitive échoue : le repli de la méthode s'exécute, comme pour l'appel direct"
  testFailureRunsTheFallback [
    | add |
    add := Primitive named: #smallIntegerAdd.
    (self expect: (add value: 3 value: 1/2)) to equal: 3 + (1/2).
    (self expect: (add value: SmallInteger maxVal value: 1)) to equal: SmallInteger maxVal + 1
  ]
  testReceiverThatDoesNotCarryItIsRefused [
    (self expect: [(Primitive named: #smallIntegerAdd) value: 'abc' value: 1]) to raise: PrimitiveError.
    (self expect: [(Primitive named: #smallIntegerAdd) value: 3 withArguments: #()]) to raise: PrimitiveError
  ]
  "une sous-classe qui redéfinit le sélecteur sans la primitive : refus (on n'appelle pas autre chose)"
  testOverriddenSelectorIsRefused [
    | p m |
    PrimHostChild compile: 'capSys: op a: a b: b cap: c [ ^#overridden ]'.
    p := Primitive named: #fsSys.
    m := p methodFor: Fs arguments: 4.
    (self expect: m selector) to equal: #capSys:a:b:cap:.
    (self expect: (p methodFor: PrimHostChild new arguments: 4)) to beNil
  ]
  testBoundPrimitive [
    | b sys out |
    sys := Capability system attenuateTo: #system.
    out := Capability system attenuateTo: #output.
    b := (Primitive named: #fsSysDir) boundTo: sys.
    (self expect: b isAllowed) to beTrue.
    (self expect: ((Primitive named: #fsSysDir) boundTo: out) isAllowed) to beFalse.
    (self expect: [((Primitive named: #fsSysDir) boundTo: out) value: Fs withArguments: {1. nil. nil. nil}])
      to raise: PrimitiveError.
    (self expect: ((Primitive named: #smallIntegerAdd) boundTo: out) isAllowed) to beTrue.
    (self expect: (((Primitive named: #smallIntegerAdd) boundTo: out) value: 3 value: 4)) to equal: 7.
    (self expect: b printString) to equal: 'a BoundPrimitive(#fsSysDir)'
  ]
  testRevokedBoundPrimitiveIsRefused [
    | c b |
    c := Capability system attenuateTo: #globals.
    b := (Primitive named: #systemDictionaryClassGeneration) boundTo: c.
    (self expect: (b value: Smalltalk)) to equal: Smalltalk classGeneration.
    c revoke.
    (self expect: b isAllowed) to beFalse.
    (self expect: [b value: Smalltalk]) to raise: PrimitiveError
  ]
  testAdministrationIsNeverBound [
    (self expect: [(Primitive named: #structureMirrorRevoke) boundTo: Capability system]) to raise: PrimitiveError
  ]
  "dans un vat léger : l'objet ne donne aucun droit (refus du runtime, comme l'appel direct) ; une
   BoundPrimitive les rend, comme grant:"
  testInALightVat [
    | v done r inVat gen bound |
    v := Vat light: 'prims'.
    done := Semaphore new.
    inVat := [:aBlock | | p |
      r := nil.
      p := v newProcess: [r := [aBlock value] on: Error do: [:e | #refused]. done signal].
      p resume. done wait. r].
    gen := Primitive named: #systemDictionaryClassGeneration.
    bound := gen boundTo: (Capability system attenuateTo: #globals).
    (self expect: (inVat value: [Smalltalk classGeneration])) to equal: (inVat value: [gen value: Smalltalk]).
    (self expect: (inVat value: [bound value: Smalltalk])) to equal: Smalltalk classGeneration
  ]
]
