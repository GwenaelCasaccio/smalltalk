"Typage, étape 8 : noyau en partie typé dans son code (pragmas de Date, String>>splitOn:,
 asSignedInteger, AtomicValue<T> par classTypes) : chaque classe se vérifie sans problème, ses types
 servent à tous les appelants (annotations lues à la première rencontre d'une classe vivante, le
 code l'emporte sur les déclarations à part), rétrécissement par exclusion (isKindOf: faux)"
Eval [
  | show env |
  show := [:problems | problems isEmpty ifTrue: ['(aucun)' displayNl] ifFalse: [problems do: [:p | p printString displayNl]]].
  TypeEnvironment resetStandard.
  env := TypeEnvironment standard.
  "--- le code typé se vérifie"
  show value: (TypeChecker checkClass: Date).
  show value: (TypeChecker checkClass: AtomicValue).
  "--- ses types viennent du code"
  (env sigFor: #fromString: on: 'Date class' asType in: TyContext new) printNl.
  (env sigFor: #- on: 'Date' asType in: TyContext new) printNl.
  (env sigFor: #civil on: 'Date' asType in: TyContext new) printNl.
  (env sigFor: #splitOn: on: 'String' asType in: TyContext new) printNl.
  (env sigFor: #update: on: 'AtomicValue<Integer>' asType in: TyContext new) printNl.
  ((env classInfo: 'AtomicValue') params) printNl.
  ((env classInfo: 'Date') ivars at: 'days') printNl.
  "--- appelants"
  show value: (TypeChecker checkSource: 'Object subclass: Cal [
  a [ ^Date today year , ''x'' ]
  b [ ^(Date fromString: ''2026-01-01'') year ]
  c [ | d | d := Date fromString: ''2026-01-01''. d isNil ifTrue: [^0]. ^d year ]
  e [ ^(Date today - 3) foo ]
  f [ ^(Date today - Date today) + 1 ]
  g [ ^Date year: ''2026'' month: 1 day: 1 ]
  h [ ^(''a-b'' splitOn: $-) first size ]
  i [ ^(''a-b'' splitOn: ''-'') size ]
  j [ ^''-12'' asSignedInteger + 1 ]
  k [ | a | <var: #a type: ''AtomicValue<Integer>''> a := AtomicValue new. a value: 3. ^a value + 1 ]
  l [ | a | <var: #a type: ''AtomicValue<Integer>''> a := AtomicValue new. ^a update: [:x | (x ifNil: [0]) + 1] ]
  m [ | a | <var: #a type: ''AtomicValue<Integer>''> a := AtomicValue new. ^a value: ''x'' ]
  n [ | a | <var: #a type: ''AtomicValue<Integer>''> a := AtomicValue new. ^a incrementAndGet + 1 ]
  o: x [ <args: #(''Date | Integer'')> ^(x isKindOf: Date) ifTrue: [x year] ifFalse: [x + 1] ]
  p: x [ <args: #(''Date | Integer'')> ^x year ]
]').
  "classTypes dans un texte vérifié sans être chargé (exemple de docs/types.md)"
  show value: (TypeChecker checkSource: 'Object subclass: Stk [
  | items |
  Stk class >> classTypes [ <typeParams: ''T''> <ivar: #items type: ''OrderedCollection<T>''> ]
  Stk class >> new [ <returns: ''instance''> ^super new init ]
  init [ items := OrderedCollection new ]
  push: x [ <args: #(''T'') returns: ''T''> ^items add: x ]
  map: aBlock [ <typeParams: ''R''> <args: #(''[:T | R]'') returns: ''Array<R>''> ^items asArray collect: aBlock ]
  use [ | s | <var: #s type: ''Stk<Integer>''> s := Stk new. s push: ''x''. ^(s map: [:e | e printString]) first + 1 ]
]').
  "--- inchangé à l'exécution"
  (Date fromString: '2026-11-15') longString printNl.
  ((Date year: 2026 month: 11 day: 15) - (Date year: 2026 month: 1 day: 1)) printNl.
  ((AtomicValue value: 4) update: [:x | x * 2]) printNl
]
