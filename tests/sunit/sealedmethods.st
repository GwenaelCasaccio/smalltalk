"Méthodes scellées (plan « sans globales, primitives explicites », étape 4) : le chemin rapide
 SEND_ARITH exécute SmallInteger + - * < > <= >= = ~= et Object == sans chercher la méthode ; les
 remplacer ou les redéfinir dans une sous-classe sans leur primitive est refusé (avant : accepté et
 ignoré en silence)."
Object subclass: SealedHost [
]

TestCase subclass: SealedMethodsTest [
  refusal: aBlock [ ^[aBlock value. #accepted] on: Error do: [:e | (e messageText includesSubstring: 'sealed') ifTrue: [#refused] ifFalse: [e messageText]] ]
  testKernelMethodsAreSealed [
    (self expect: (SmallInteger compiledMethodAt: #+) isSealed) to beTrue.
    (self expect: (SmallInteger compiledMethodAt: #~=) isSealed) to beTrue.
    (self expect: (Object compiledMethodAt: #==) isSealed) to beTrue.
    (self expect: (SmallInteger compiledMethodAt: #bitAnd:) isSealed) to beFalse.
    (self expect: (SmallInteger compiledMethodAt: #//) isSealed) to beFalse.
    (self expect: (Object compiledMethodAt: #yourself) isSealed) to beFalse.
    (self expect: (Primitive isFastPath: (Primitive numberOf: #smallIntegerAdd))) to beTrue.
    (self expect: (Primitive isFastPath: (Primitive numberOf: #fsSys))) to beFalse
  ]
  testRedefiningAnArithmeticMethodIsRefused [
    | before |
    before := SmallInteger compiledMethodAt: #+.
    (self expect: (self refusal: [SmallInteger compile: '+ other [ ^42 ]'])) to equal: #refused.
    (self expect: (SmallInteger compiledMethodAt: #+)) to beIdenticalTo: before.
    (self expect: 3 + 4) to equal: 7
  ]
  "recompiler en gardant la primitive reste permis (le Browser qui réenregistre la méthode)"
  testRecompilingWithThePrimitiveIsAllowed [
    | before |
    before := SmallInteger compiledMethodAt: #*.
    (self expect: (self refusal: [SmallInteger compile: before source])) to equal: #accepted.
    (self expect: (SmallInteger compiledMethodAt: #*) primitive) to equal: before primitive.
    (self expect: 6 * 7) to equal: 42
  ]
  "Float + - * < > <= >= = ~= (epic #654): SEND_ARITH runs them inline on a SmallFloat64 receiver"
  testFloatMethodsAreSealed [
    (self expect: (Float compiledMethodAt: #+) isSealed) to beTrue.
    (self expect: (Float compiledMethodAt: #*) isSealed) to beTrue.
    (self expect: (Float compiledMethodAt: #<=) isSealed) to beTrue.
    (self expect: (Float compiledMethodAt: #~=) isSealed) to beTrue.
    (self expect: (Float compiledMethodAt: #/) isSealed) to beFalse.
    (self expect: (Float compiledMethodAt: #sqrt) isSealed) to beFalse.
    (self expect: (Primitive isFastPath: (Primitive numberOf: #floatAdd))) to beTrue.
    (self expect: (Primitive isFastPath: (Primitive numberOf: #floatDiv))) to beFalse
  ]
  testRedefiningAFloatArithmeticMethodIsRefused [
    (self expect: (self refusal: [SmallFloat64 compile: '+ other [ ^42 ]'])) to equal: #refused.
    (self expect: (self refusal: [Float compile: '< other [ ^true ]'])) to equal: #refused.
    (self expect: (SmallFloat64 includesSelector: #+)) to beFalse.
    (self expect: 1.5 + 2.25) to equal: 3.75.
    (self expect: 2.5 < 1.5) to beFalse
  ]
  "recompiling Float>>* with its primitive stays allowed; / is not sealed"
  testRecompilingAFloatMethodWithThePrimitiveIsAllowed [
    | before |
    before := Float compiledMethodAt: #*.
    (self expect: (self refusal: [Float compile: before source])) to equal: #accepted.
    (self expect: (Float compiledMethodAt: #*) primitive) to equal: before primitive.
    (self expect: 1.5 * 4) to equal: 6.0
  ]
  "== dans n'importe quelle classe : SEND_ARITH ne le chercherait pas"
  testRedefiningIdentityIsRefused [
    (self expect: (self refusal: [SealedHost compile: '== other [ ^true ]'])) to equal: #refused.
    (self expect: (SealedHost includesSelector: #==)) to beFalse.
    (self expect: SealedHost new == SealedHost new) to beFalse
  ]
  "les autres sélecteurs, et les mêmes hors de la chaîne de SmallInteger, restent libres"
  testOtherSelectorsStayFree [
    (self expect: (self refusal: [SealedHost compile: '+ other [ ^#plus ]'])) to equal: #accepted.
    (self expect: SealedHost new + 1) to equal: #plus.
    (self expect: (self refusal: [SealedHost compile: '= other [ ^true ]'])) to equal: #accepted
  ]
]
