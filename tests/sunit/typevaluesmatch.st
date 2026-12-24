"Les types comme valeurs, étape 5 (#242) : filtrage par type et multi-méthodes (84-typesvaluesmatch.st),
 rétrécissement et exhaustivité dans le vérificateur (84-typesverify.st, typeOfMatch:)."

Object subclass: MatchShip [ ]
MatchShip subclass: MatchBigShip [ ]
Object subclass: MatchRock [ ]
Object subclass: MatchAny [ ]

TestCase subclass: TypeValuesMatchTest [
  TypeValuesMatchTest class >> defaultTimeoutMs [ ^120000 ]
  classify: x [ ^x match: {'Integer' -> [:n | n + 1]. 'String' -> [:s | s size]. 'nil' -> [0]} ]
  classifyFast: x [ ^x match: {Integer -> [:n | n + 1]. String -> [:s | s size]. nil -> [0]} ]
  problems: src [ ^((TypeChecker checkMethod: src in: Object) collect: [:p | p message]) asArray ]
  ships [
    | m |
    m := MultiMethod named: 'collide'.
    m on: #('MatchShip' 'MatchRock') do: [:a :b | #shipRock].
    m on: #('MatchRock' 'MatchShip') do: [:a :b | #rockShip].
    m on: #('MatchShip' 'MatchShip') do: [:a :b | #shipShip].
    m on: #('MatchBigShip' 'MatchShip') do: [:a :b | #bigShip].
    ^m
  ]

  testFirstMatchingBranchInOrder [
    (self expect: (self classify: 41)) to equal: 42.
    (self expect: (self classify: 'abc')) to equal: 3.
    (self expect: (self classify: nil)) to equal: 0.
    (self expect: (5 match: {'Number' -> [#number]. 'Integer' -> [#integer]})) to equal: #number.
    (self expect: (#(1 2) match: {'Array<Integer>' -> [:a | a size]. 'any' -> [-1]})) to equal: 2.
    (self expect: (#(1 $a) match: {'Array<Integer>' -> [:a | a size]. 'any' -> [-1]})) to equal: -1.
    (self expect: (#a match: {'{ size -> Integer }' -> [:s | s size]})) to equal: 1
  ]

  testClassKeys [
    (self expect: (self classifyFast: 41)) to equal: 42.
    (self expect: (self classifyFast: 'abc')) to equal: 3.
    (self expect: (self classifyFast: nil)) to equal: 0.
    (self expect: (MatchBigShip new match: {MatchRock -> [1]. MatchShip -> [2]})) to equal: 2
  ]

  testNoBranch [
    | e |
    e := [self classify: 3.5. nil] on: TypeMatchError do: [:x | x return: x].
    (self expect: e messageText) to equal: 'aucune branche pour SmallFloat64'.
    (self expect: e value) to equal: 3.5.
    (self expect: (3.5 match: {'Integer' -> [1]} otherwise: [:v | v * 2])) to equal: 7.0.
    "nil strict : nil n'est pas un Object"
    (self expect: [nil match: {'Object' -> [1]}]) to raise: TypeMatchError
  ]

  testCheckerNarrowsEachBranch [
    (self expect: (self problems: 'f: x [ <arg: #x type: ''Integer | String''> ^x match: {''Integer'' -> [:n | n + 1]. ''String'' -> [:s | s size]} ]')) to equal: #().
    (self expect: (self problems: 'f: x [ <arg: #x type: ''Integer | String''> ^x match: {''Integer'' -> [:n | n size]. ''String'' -> [:s | s + 1]} ]')) to equal: #('String ne comprend pas #+').
    (self expect: (self problems: 'f: x [ <arg: #x type: ''Integer | String''> ^x match: {Integer -> [:n | n + 1]. String -> [:s | s , ''!'']} ]')) to equal: #().
    "le résultat est l'union des branches"
    (self expect: (self problems: 'f: x [ <arg: #x type: ''Integer | String''> <returns: ''Integer''> ^x match: {''Integer'' -> [:n | n]. ''String'' -> [:s | s]} ]')) to equal: #('résultat Integer | String : Integer attendu')
  ]

  testNonExhaustiveMatchIsReported [
    (self expect: (self problems: 'f: x [ <arg: #x type: ''Integer | String | nil''> ^x match: {''Integer'' -> [:n | n]} ]'))
      to equal: #('filtrage non exhaustif : String | nil sans branche (Integer | String | nil)').
    (self expect: (self problems: 'f: x [ <arg: #x type: ''Integer | String | nil''> ^x match: {Integer -> [:n | n]. String -> [:s | s]. nil -> [0]} ]')) to equal: #().
    "otherwise: couvre le reste ; any n'est pas un type connu"
    (self expect: (self problems: 'f: x [ <arg: #x type: ''Integer | String''> ^x match: {''Integer'' -> [:n | n]} otherwise: [:v | 0] ]')) to equal: #().
    (self expect: (self problems: 'f: x [ ^x match: {''Integer'' -> [:n | n]} ]')) to equal: #()
  ]

  testMultiMethodChoosesTheMostSpecific [
    | m |
    m := self ships.
    (self expect: (m value: MatchShip new value: MatchRock new)) to equal: #shipRock.
    (self expect: (m value: MatchRock new value: MatchBigShip new)) to equal: #rockShip.
    (self expect: (m value: MatchBigShip new value: MatchShip new)) to equal: #bigShip.
    (self expect: (m value: MatchShip new value: MatchBigShip new)) to equal: #shipShip.
    (self expect: [m value: MatchRock new value: MatchRock new]) to raise: TypeMatchError.
    "définie plus tard, plus spécifique : elle passe devant"
    m on: #('MatchBigShip' 'MatchBigShip') do: [:a :b | #bigBig].
    (self expect: (m value: MatchBigShip new value: MatchBigShip new)) to equal: #bigBig.
    "même types : remplacé"
    m on: #('MatchShip' 'MatchRock') do: [:a :b | #autre].
    (self expect: (m value: MatchShip new value: MatchRock new)) to equal: #autre
  ]

  testAmbiguousMultiMethodsAreRefused [
    | m e |
    m := self ships.
    e := [m on: #('MatchShip' 'MatchBigShip') do: [:a :b | 0]. nil] on: MultiMethodAmbiguity do: [:x | x return: x messageText].
    (self expect: (e includesSubstring: 'ambigus')) to equal: true.
    (self expect: m cases size) to equal: 4.
    "avec leur intersection d'abord, accepté"
    m on: #('MatchBigShip' 'MatchBigShip') do: [:a :b | #bigBig].
    m on: #('MatchShip' 'MatchBigShip') do: [:a :b | #shipBig].
    (self expect: (m value: MatchShip new value: MatchBigShip new)) to equal: #shipBig.
    (self expect: (m value: MatchBigShip new value: MatchBigShip new)) to equal: #bigBig.
    (self expect: [m on: #('MatchShip') do: [:a | 0]]) to raise: MultiMethodAmbiguity.
    (self expect: [m on: #('MatchShip' 'MatchRock') do: [:a | 0]]) to raise: MultiMethodAmbiguity
  ]

  testStructuralProtocols [
    | m |
    m := MultiMethod named: 'taille'.
    m on: #('{ asUppercase -> String }') do: [:x | x asUppercase].
    m on: #('Integer') do: [:x | x].
    (self expect: (m value: 'abc')) to equal: 'ABC'.
    (self expect: (m value: 7)) to equal: 7.
    (self expect: [m value: MatchAny new]) to raise: TypeMatchError
  ]

  testInstalledAsAMethod [
    | m |
    m := self ships.
    m install: #collideWith: on: MatchShip.
    (self expect: (MatchShip new collideWith: MatchRock new)) to equal: #shipRock.
    (self expect: (MatchBigShip new collideWith: MatchShip new)) to equal: #bigShip.
    (self expect: [m install: #collide on: MatchShip]) to raise: MultiMethodAmbiguity.
    MatchShip removeSelector: #collideWith:
  ]
]
