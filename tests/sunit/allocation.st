"Allocation (#662): Class>>new and Class>>new: are the allocation primitives themselves (classBasicNew,
 classBasicNewSized), their former bodies (^self basicNew, ^self basicNew: size) being the fallbacks: same
 results and same errors as before. runtime-made-class? keeps its answer in the class (slot clsThis, nil
 before the first allocation, then true or false)."
Object subclass: AllocPoint [
  | x y |
  x [ ^x ]
]

AllocPoint subclass: AllocCounted [
  Count := nil.
  AllocCounted class >> sharedVariables [ ^#(#Count) ]
  AllocCounted class >> basicNew [ Count := (Count ifNil: [0]) + 1. ^super basicNew ]
  AllocCounted class >> new [ ^self basicNew ]
  AllocCounted class >> count [ ^Count ifNil: [0] ]
  AllocCounted class >> reset [ Count := 0 ]
]

AllocPoint subclass: AllocOnlyBasic [
  AllocOnlyBasic class >> basicNew [ ^self error: 'not by basicNew' ]
]

Object subclass: AllocBench [
  points: n [ | s | s := 0. 1 to: n do: [:i | s := s + (AllocPoint new x ifNil: [1])]. ^s ]
  arrays: n [ | s | s := 0. 1 to: n do: [:i | s := s + (Array new: i \\ 7) size]. ^s ]
]

TestCase subclass: AllocationTest [
  errorOf: aBlock [ ^[aBlock value. nil] on: Error do: [:e | e return: e messageText] ]

  testNewAndNewSizedCarryTheAllocationPrimitives [
    (self expect: (Class >> #new) primitive) to equal: (Class >> #basicNew) primitive.
    (self expect: (Class >> #new:) primitive) to equal: (Class >> #basicNew:) primitive.
    (self expect: (Class >> #new) primitive) to equal: (Primitive numberOf: #classBasicNew).
    (self expect: (Class >> #new:) primitive) to equal: (Primitive numberOf: #classBasicNewSized)
  ]
  testNominal [
    | a |
    (self expect: AllocPoint new class) to beIdenticalTo: AllocPoint.
    (self expect: AllocPoint new x) to beNil.
    a := Array new: 10.
    (self expect: a size) to equal: 10.
    (self expect: (a allSatisfy: [:e | e isNil])) to beTrue.
    (self expect: (Array new: 0) size) to equal: 0.
    (self expect: (String new: 3) size) to equal: 3.
    (self expect: (ByteArray new: 2) asArray) to equal: #(0 0).
    (self expect: Array new size) to equal: 0
  ]
  testBadSizesGiveTheFallbackError [
    #(-1 'x' 1.5 nil) do: [:k |
      (self expect: (self errorOf: [Array new: k])) to equal: 'cannot instantiate with this size'].
    (self expect: (self errorOf: [Array new: SmallInteger maxVal])) to equal: 'cannot instantiate with this size'.
    (self expect: (self errorOf: [ByteArray new: SmallInteger maxVal])) to equal: 'cannot instantiate with this size'
  ]
  testRuntimeMadeClassesAreRefusedEveryTime [
    2 timesRepeat: [
      (self expect: (self errorOf: [Context new])) to equal: 'cannot instantiate'.
      (self expect: (self errorOf: [Context basicNew])) to equal: 'cannot instantiate'.
      (self expect: (self errorOf: [Symbol new: 3])) to equal: 'cannot instantiate with this size'.
      (self expect: (self errorOf: [Symbol basicNew: 3])) to equal: 'cannot instantiate with this size']
  ]
  testTheAnswerIsKeptInTheClass [
    AllocPoint new.
    (self expect: (AllocPoint instVarAt: 6)) to beIdenticalTo: false.
    (self expect: (self errorOf: [Context new])) to equal: 'cannot instantiate'.
    (self expect: (Context instVarAt: 6)) to beIdenticalTo: true.
    (self expect: (Object class instVarAt: 6)) to beIdenticalTo: Object
  ]
  testARedefinedBasicNewIsUsedByItsOwnNew [
    AllocCounted reset.
    AllocCounted new; new.
    (self expect: AllocCounted count) to equal: 2.
    (self expect: AllocCounted new class) to beIdenticalTo: AllocCounted
  ]
  "accepted change of #662: new no longer sends basicNew"
  testNewDoesNotSendARedefinedBasicNew [
    (self expect: AllocOnlyBasic new class) to beIdenticalTo: AllocOnlyBasic.
    (self expect: (self errorOf: [AllocOnlyBasic basicNew])) to equal: 'not by basicNew'
  ]
  testTranslatedSendsGiveTheSameResults [
    | b |
    b := AllocBench new.
    (self expect: (b points: 500)) to equal: 500.
    (self expect: (b arrays: 700)) to equal: 2100
  ]
]
