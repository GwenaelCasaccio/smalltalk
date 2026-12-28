"Le nil, étape 2 (#497) : affectation définie dans les constructeurs (InitCensus>>definiteIn:for:,
 problèmes « initialisation : … » du vérificateur pour une classe <initStrict>)."

Object subclass: IdBranches [
  | a b c |
  IdBranches class >> classTypes [
    <initStrict>
    <ivar: #a type: 'Integer'> <ivar: #b type: 'Integer'> <ivar: #c type: 'Integer | nil'>
  ]
  "toutes les branches affectent a ; b seulement dans une"
  IdBranches class >> on: x [ ^self new setOn: x ]
  setOn: x [ x > 0 ifTrue: [a := 1. b := 2] ifFalse: [a := 0] ]
  "retour anticipé avant b"
  IdBranches class >> early: x [ ^self new setEarly: x ]
  setEarly: x [ a := 1. x > 0 ifTrue: [^self]. b := 2 ]
  "initialisation faite par une méthode envoyée à self"
  IdBranches class >> both [ ^self new setBoth ]
  setBoth [ self setA. b := 3 ]
  setA [ a := 4 ]
  "affectation dans un bloc non en ligne : ne compte pas"
  IdBranches class >> block [ ^self new setBlock ]
  setBlock [ a := 1. #(1) do: [:e | b := e] ]
]
Object subclass: IdLate [
  | conn cache n |
  IdLate class >> classTypes [
    <initStrict> <lateInit: #conn>
    <ivar: #conn type: 'Integer'> <ivar: #cache type: 'Array'> <ivar: #n type: 'Integer'>
  ]
  IdLate class >> new [ ^super new init ]
  init [ n := 0 ]
  cache [ ^cache ifNil: [cache := #()] ]
  open [ conn := 3 ]
]
Object subclass: IdLoose [
  | a |
  IdLoose class >> classTypes [ <ivar: #a type: 'Integer'> ]
  IdLoose class >> make [ ^self new ]
]

TestCase subclass: InitDefiniteTest [
  census [ ^InitCensus classes: #() ]
  unassigned: s of: aClass [ ^(self census unassignedBy: (aClass class compiledMethodAt: s) for: aClass) asSortedCollection asArray ]
  initProblemsOf: aClass [
    ^(((TypeChecker checkClass: aClass env: TypeEnvironment standard fork) select: [:p | p kind == #init])
      collect: [:p | p message]) asArray
  ]
  testAllBranches [ (self expect: (self unassigned: #on: of: IdBranches)) to equal: #('b' 'c') ]
  testEarlyReturn [ (self expect: (self unassigned: #early: of: IdBranches)) to equal: #('b' 'c') ]
  testSelfSend [ (self expect: (self unassigned: #both of: IdBranches)) to equal: #('c') ]
  testNonInlinedBlock [ (self expect: (self unassigned: #block of: IdBranches)) to equal: #('b' 'c') ]
  testSuperChain [ (self expect: (self unassigned: #new of: IdLate)) to equal: #('cache' 'conn') ]
  testProven [ (self expect: (self census provenOf: IdLate) asSortedCollection asArray) to equal: #('n') ]
  testProblems [
    <timeout: 120000>
    | ps |
    ps := self initProblemsOf: IdBranches.
    (self expect: ps asSortedCollection asArray) to equal: #(
      'initialisation : b n''est pas affecté par IdBranches class>>block'
      'initialisation : b n''est pas affecté par IdBranches class>>early:'
      'initialisation : b n''est pas affecté par IdBranches class>>on:')
  ]
  testLateInitAndLazyAreExempt [
    <timeout: 120000>
    (self expect: (self initProblemsOf: IdLate)) to equal: #()
  ]
  testNotStrictNoProblem [
    <timeout: 120000>
    (self expect: (self initProblemsOf: IdLoose)) to equal: #()
  ]
]
