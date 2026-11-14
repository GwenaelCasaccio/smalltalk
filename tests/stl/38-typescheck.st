"Typage, étape 5 : le vérificateur (TypeChecker) : arguments et résultats écrits, nil strict,
 messages non compris, affectations et inférence des temporaires, blocs (pragmas, types attendus,
 value:), formes inlinées, rétrécissement (isNil, notNil, isKindOf:, and:, sortie anticipée),
 cascade, super, côté classe, types inconnus ou invalides, code non annoté (any), classes vivantes
 (pragmas des méthodes, classTypes), Eval"
Object subclass: TcAccount [
  | owner balance |
  TcAccount class >> classTypes [ <ivar: #balance type: 'Integer'> <ivar: #owner type: 'String | nil'> ]
  TcAccount class >> owner: s [ <args: #('String') returns: 'TcAccount'> ^self new setOwner: s ]
  setOwner: s [ <args: #('String') returns: 'self'> owner := s. balance := 0 ]
  balance [ <returns: 'Integer'> ^balance ]
  deposit: n [ <args: #('Integer') returns: 'Integer'> balance := balance + n. ^balance ]
  ownerSize [ <returns: 'Integer'> ^owner size ]
  ownerSizeChecked [ <returns: 'Integer'> owner isNil ifTrue: [^0]. ^owner size ]
  bad [ <returns: 'Integer'> ^owner ]
  untyped [ ^owner foo ]
]
Eval [
  | show src r |
  show := [:problems | problems isEmpty ifTrue: ['(aucun)' displayNl] ifFalse: [problems do: [:p | p printString displayNl]]].
  TypeEnvironment resetStandard.
  src := 'Object subclass: Pt [
  <ivar: #x type: ''Integer''>
  <ivar: #y type: ''Integer''>
  | x y |
  Pt class >> x: ax y: ay [ <args: #(''Integer'' ''Integer'') returns: ''Pt''> ^self new setX: ax y: ay ]
  setX: ax y: ay [ <args: #(''Integer'' ''Integer'')> x := ax. y := ay ]
  x [ <returns: ''Integer''> ^x ]
  y [ <returns: ''Integer''> ^y ]
  + other [ <args: #(''Pt'') returns: ''Pt''> ^Pt x: x + other x y: y + other y ]
  norm1 [ <returns: ''Integer''> ^x abs + y abs ]
  wrongReturn [ <returns: ''String''> ^x ]
  implicitSelf [ <returns: ''Integer''> x := 1 ]
  badArg [ ^self + 3 ]
  badMessage [ ^x foo ]
  badAssign [ x := ''trois'' ]
  nilArg [ ^Pt x: nil y: 2 ]
  label: s [ <arg: #s type: ''String | nil''> ^s size ]
  labelChecked: s [ <arg: #s type: ''String | nil''> s isNil ifTrue: [^0]. ^s size ]
  labelBranch: s [ <arg: #s type: ''String | nil''> <returns: ''Integer''> ^s notNil ifTrue: [s size] ifFalse: [0] ]
  labelIfNil: s [ <arg: #s type: ''String | nil''> <returns: ''Integer''> ^(s ifNil: [''?'']) size ]
  labelIfNotNil: s [ <arg: #s type: ''String | nil''> ^s ifNotNil: [:t | t size] ]
  labelAnd: s [ <arg: #s type: ''String | nil''> <returns: ''Boolean''> ^s notNil and: [s isEmpty] ]
  kind: o [ <arg: #o type: ''Object''> (o isKindOf: String) ifTrue: [^o size]. ^o size ]
  infer [ | a b | a := 3. a := ''x''. b := a + 1. ^b ]
  inferNil [ | a | a := nil. a := 3. a := ''y'' ]
  declared [ | a | <var: #a type: ''Integer | nil''> a := nil. a := 4. ^a + 1 ]
  declaredNil [ | a | <var: #a type: ''Integer | nil''> ^a + 1 ]
  blocks [ ^#(1 2 3) inject: 0 into: [:acc :e | acc + e] ]
  blockTyped [ ^[:n | <arg: #n type: ''Integer''> n * 2] value: ''a'' ]
  blockArity [ ^[:a :b | a] value: 1 ]
  blockExpected [ ^#(1 2) collect: [:e | e foo] ]
  collections [ | d | d := Dictionary new. d at: #a put: 3. ^(d at: #a) + 1 ]
  generics: a [ <arg: #a type: ''Array<String>''> ^(a at: 1) , ''!'' ]
  genericsBad: a [ <arg: #a type: ''Array<String>''> ^(a at: 1) + 1 ]
  condition [ ^3 ifTrue: [1] ]
  loops [ | i | i := 0. [i < 10] whileTrue: [i := i + 1]. 1 to: 3 do: [:k | i := i + k]. 1 to: ''x'' do: [:k | k]. ^i ]
  cascade [ ^OrderedCollection new add: 3; add: 4; yourself ]
  unknownType: a [ <arg: #a type: ''Zork''> ^a ]
  invalidType: a [ <arg: #a type: ''Array<''> ^a ]
  sup [ ^super printString size ]
  supBad [ ^super nope ]
  classNew [ ^Pt new x + 1 ]
  untyped: a [ ^a foo bar ]
]
Pt class extend [ origin [ <returns: ''Pt''> ^self x: 0 y: 0 ] ]
Eval [ | p | p := Pt origin. p x printNl. p z ]'.
  show value: (TypeChecker checkSource: src).
  "--- classes vivantes : pragmas des méthodes, classTypes pour les variables d'instance"
  '--- TcAccount' displayNl.
  show value: (TypeChecker checkClass: TcAccount).
  "une méthode seule (navigateur)"
  '--- méthode' displayNl.
  show value: (TypeChecker checkMethod: 'withdraw: n [ <args: #(''Integer'')> balance := balance - n. ^owner , n ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'ok [ ^(TcAccount owner: ''Ana'') deposit: 3 ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'ko [ ^(TcAccount owner: 3) deposit: ''x'' ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'syntaxe [ ^ ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'cls [ ^self owner: ''x'' ]' in: TcAccount class).
  "le code chargé n'est pas changé"
  ((TcAccount owner: 'Bo') deposit: 5) printNl.
  "--- self dans une classe abstraite, receveur de type paramètre, sortie dans les deux branches"
  show value: (TypeChecker checkMethod: 'foo [ ^self at: 1 put: 2 ]' in: Interval).
  show value: (TypeChecker checkMethod: 'foo [ ^self nope ]' in: Collection).
  show value: (TypeChecker checkMethod: 'foo [ ^self name size ]' in: Behavior).
  show value: (TypeChecker checkMethod: 'foo: x [ <args: #(''Integer'') returns: ''Integer''> x > 0 ifTrue: [^1] ifFalse: [^2] ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'foo: x [ <args: #(''Integer'') returns: ''Integer''> x > 0 ifTrue: [^1] ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'foo [ <returns: ''TcAccount''> ^self yourself ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'foo [ <returns: ''self''> ^self yourself ]' in: TcAccount).
  show value: (TypeChecker checkMethod: 'foo [ <returns: ''TcAccount''> ^self new ]' in: TcAccount class).
  show value: (TypeChecker checkMethod: 'foo [ <returns: ''TcAccount''> ^self ]' in: TcAccount class).
  "un vrai défaut trouvé dans le noyau (Job>>shellLine : précédence de max:), corrigé"
  show value: (TypeChecker checkMethod: 'shellLine [ | t | t := self shellRow. ^ShellLine text: t object: self from: 1 to: (t indexOf: $]) max: 1 ]' in: Job).
  "--- pas de faux positif sur un échantillon du noyau (code non annoté, déclarations du noyau)"
  ({Behavior. Collection. SequenceableCollection. OrderedCollection. Dictionary. Association. Date. Interval. Boolean. True}
    collect: [:c | c name -> (TypeChecker checkClass: c) size]) printNl
]
