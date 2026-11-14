"Typage, étape 3 : environnement de types et relation « assignable à » (graduelle, nil strict,
 unions, self, paramètres opaques, blocs, héritage et génériques covariants, protocoles
 structurels et récursifs, repli structurel vers une classe qui déclare des signatures, côté
 classe), recherche des signatures (déclarées, héritées et substituées, comprises non déclarées =
 any, non comprises = nil), noms inconnus"
Object subclass: TeAnimal [ name [ ^'?' ] speak [ ^'...' ] ]
TeAnimal subclass: TeDog [ speak [ ^'wouf' ] fetch [ ^self ] ]
Object subclass: TeRobot [ name [ ^'r2' ] speak [ ^'bip' ] ]
Object subclass: TeBox [ | v | value [ ^v ] value: x [ v := x ] ]
TeBox subclass: TeIntBox [ ]
Object subclass: TeNode [ next [ ^nil ] ]
Eval [
  | env ok ctx t s |
  env := TypeEnvironment live.
  env declareClass: 'TeAnimal' superclass: 'Object' params: #().
  env declare: 'name -> String' in: 'TeAnimal'.
  env declare: 'speak -> String' in: 'TeAnimal'.
  env declare: 'fetch -> self' in: 'TeDog'.
  env declare: 'name -> String' in: 'TeRobot'.
  env declare: 'speak -> String' in: 'TeRobot'.
  env declareClass: 'TeBox' superclass: 'Object' params: #('T').
  env declare: 'value -> T' in: 'TeBox'.
  env declare: 'value: T -> self' in: 'TeBox'.
  env declare: 'new -> instance' in: 'TeBox' meta: true.
  env declare: 'itself -> self' in: 'TeBox' meta: true.
  env declareClass: 'TeIntBox' superclass: 'TeBox<Integer>' params: #().
  env declareProtocol: 'Speaker' params: #() type: '{ speak -> String }'.
  env declareProtocol: 'Named' params: #() type: '{ name -> String; speak -> String }'.
  env declareProtocol: 'Holder' params: #('T') type: '{ value -> T }'.
  env declareProtocol: 'Chain' params: #() type: '{ next -> Chain | nil }'.
  env declare: 'next -> TeNode | nil' in: 'TeNode'.
  ok := [:a :b | env isAssignable: a asType to: b asType].
  "--- graduel, nil strict, unions"
  #(#('Integer' 'any') #('any' 'Integer') #('never' 'Integer') #('Integer' 'unknown') #('unknown' 'Integer') #('unknown' 'any')
    #('nil' 'Integer') #('nil' 'Integer | nil') #('nil' 'UndefinedObject') #('nil' 'Object') #('Integer | nil' 'Integer')
    #('Integer | nil' 'Integer | nil') #('Integer' 'Integer | String') #('Integer | String' 'Integer') #('SmallInteger | Integer' 'Number')
    #('Integer' 'never') #('Integer' 'nil'))
    do: [:p | {p first. p last. ok value: p first value: p last} printNl].
  "--- héritage"
  #(#('TeDog' 'TeAnimal') #('TeAnimal' 'TeDog') #('SmallInteger' 'Integer') #('SmallInteger' 'Object') #('String' 'Integer') #('Symbol' 'String'))
    do: [:p | {p first. p last. ok value: p first value: p last} printNl].
  "--- structurel : protocoles, repli vers une classe qui déclare des signatures"
  #(#('TeDog' 'Speaker') #('TeRobot' 'Speaker') #('Integer' 'Speaker') #('TeRobot' 'Named') #('TeRobot' 'TeAnimal')
    #('TeAnimal' 'TeRobot') #('String' 'TeAnimal') #('{ speak -> String }' 'Speaker') #('{ speak -> Integer }' 'Speaker')
    #('{ speak -> String; name -> String }' 'TeAnimal') #('Speaker' '{ speak -> String }') #('TeDog' '{ fetch -> TeDog }')
    #('TeNode' 'Chain') #('Chain' 'Chain') #('TeNode | nil' 'Chain | nil'))
    do: [:p | {p first. p last. ok value: p first value: p last} printNl].
  "--- génériques (covariants), protocoles génériques"
  #(#('TeBox<Integer>' 'TeBox<Integer>') #('TeBox<SmallInteger>' 'TeBox<Integer>') #('TeBox<String>' 'TeBox<Integer>') #('TeBox' 'TeBox<Integer>')
    #('TeBox<Integer>' 'TeBox') #('TeIntBox' 'TeBox<Integer>') #('TeIntBox' 'TeBox<String>') #('TeBox<Integer>' 'Holder<Integer>')
    #('TeBox<Integer>' 'Holder<String>') #('TeIntBox' 'Holder<Number>') #('TeBox<TeDog>' 'Holder<Speaker>'))
    do: [:p | {p first. p last. ok value: p first value: p last} printNl].
  "--- blocs"
  #(#('[:Integer | String]' '[:Integer | String]') #('[:Number | String]' '[:Integer | String]') #('[:Integer | String]' '[:Number | String]')
    #('[:Integer | Symbol]' '[:Integer | String]') #('[:Integer | String]' '[:Integer | Symbol]') #('[Integer]' '[:Integer | Integer]')
    #('[Integer]' 'BlockClosure') #('[Integer]' 'Object') #('BlockClosure' '[Integer]') #('[:Integer | nil]' '[:Integer | any]'))
    do: [:p | {p first. p last. ok value: p first value: p last} printNl].
  "--- côté classe"
  #(#('TeDog class' 'TeAnimal class') #('TeAnimal class' 'TeDog class') #('TeDog class' 'Class') #('TeDog class' 'Object') #('TeDog class' 'TeDog'))
    do: [:p | {p first. p last. ok value: p first value: p last} printNl].
  "--- self et paramètres de type"
  ctx := TyContext selfType: 'TeDog' asType params: #('T').
  (env isAssignable: 'self' asType to: 'TeAnimal' asType in: ctx) printNl.
  (env isAssignable: 'self' asType to: 'self' asType in: ctx) printNl.
  (env isAssignable: 'TeDog' asType to: 'self' asType in: ctx) printNl.
  (env isAssignable: 'T' asType to: 'T' asType in: ctx) printNl.
  (env isAssignable: 'T' asType to: 'Object' asType in: ctx) printNl.
  (env isAssignable: 'T' asType to: 'Integer' asType in: ctx) printNl.
  (env isAssignable: 'Integer' asType to: 'T' asType in: ctx) printNl.
  (env isAssignable: 'T | nil' asType to: 'T | nil' asType in: ctx) printNl.
  "--- signatures"
  t := 'TeIntBox' asType.
  (env sigFor: #value on: t in: TyContext new) printNl.
  (env sigFor: #value: on: t in: TyContext new) printNl.
  (env sigFor: #value on: 'TeBox<String>' asType in: TyContext new) printNl.
  (env sigFor: #value on: 'TeBox' asType in: TyContext new) printNl.
  (env sigFor: #fetch on: 'TeDog' asType in: TyContext new) printNl.
  (env sigFor: #speak on: 'TeDog' asType in: TyContext new) printNl.
  (env sigFor: #printString on: 'TeDog' asType in: TyContext new) printNl.
  (env sigFor: #at:put: on: 'TeDog' asType in: TyContext new) printNl.
  (env sigFor: #nope on: 'TeDog' asType in: TyContext new) printNl.
  (env sigFor: #new on: 'TeBox class' asType in: TyContext new) printNl.
  (env sigFor: #new on: 'TeIntBox class' asType in: TyContext new) printNl.
  (env sigFor: #itself on: 'TeBox class' asType in: TyContext new) printNl.
  (env sigFor: #nope on: 'any' asType in: TyContext new) printNl.
  (env sigFor: #speak on: 'unknown' asType in: TyContext new) printNl.
  (env sigFor: #speak on: 'Speaker' asType in: TyContext new) printNl.
  (env sigFor: #value on: 'Holder<Integer>' asType in: TyContext new) printNl.
  (env sigFor: #isNil on: 'nil' asType in: TyContext new) printNl.
  (env sigFor: #value: on: '[:Integer | String]' asType in: TyContext new) printNl.
  (env sigFor: #speak on: 'self' asType in: ctx) printNl.
  "--- noms inconnus"
  (env unknownNamesIn: 'TeBox<Zork> | Integer | [:Quux | T] | Speaker' asType in: ctx) printNl.
  (env unknownNamesIn: 'Array<Integer>' asType in: TyContext new) printNl.
  "--- environnement sans le système vivant"
  s := TypeEnvironment new.
  s declareClass: 'A' superclass: nil params: #().
  s declareClass: 'B' superclass: 'A' params: #().
  (s isAssignable: 'B' asType to: 'A' asType) printNl.
  (s isAssignable: 'A' asType to: 'B' asType) printNl.
  (s unknownNamesIn: 'Integer' asType in: TyContext new) printNl.
  (s sigFor: #foo on: 'A' asType in: TyContext new) printNl.
  "Set>>remove:ifAbsent: (ajouté pour l'environnement)"
  t := Set new add: 1; yourself.
  (t remove: 1 ifAbsent: [#absent]) printNl.
  (t remove: 1 ifAbsent: [#absent]) printNl.
  t size printNl
]
