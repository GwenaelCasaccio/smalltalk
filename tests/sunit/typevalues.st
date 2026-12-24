"Les types comme valeurs, étape 0 (#237, st/kernel/84-typesvalues.st) : appartenance d'une valeur
 à un type (includes:) sur tout le langage de types, sous-typage (<=), navigation, types résolus,
 noms inconnus, mandataires."
TestCase subclass: TypeValuesTest [
  "(type valeur attendu) : la valeur est évaluée par un bloc pour les cas qui ne s'écrivent pas en littéral"
  membershipCases [
    ^{
      {'Integer'. 3. true}. {'Integer'. SmallInteger maxVal + 1. true}. {'Integer'. 3.5. false}. {'Integer'. nil. false}.
      {'Number'. 3.5. true}. {'Number'. 1/2. true}. {'Float'. 3. false}.
      {'String'. 'a'. true}. {'String'. #a. true}. {'Symbol'. 'a'. false}. {'String'. nil. false}.
      {'Boolean'. true. true}. {'Boolean'. false. true}. {'Boolean'. nil. false}. {'Boolean'. 0. false}.
      {'Object'. 3. true}. {'Object'. nil. false}. {'UndefinedObject'. nil. true}.
      {'nil'. nil. true}. {'nil'. 0. false}.
      {'any'. nil. true}. {'any'. 3. true}. {'unknown'. nil. true}. {'never'. nil. false}. {'never'. 3. false}.
      {'Integer | nil'. nil. true}. {'Integer | nil'. 4. true}. {'Integer | String'. 'x'. true}. {'Integer | String'. $x. false}.
      {'Array<Integer>'. #(1 2 3). true}. {'Array<Integer>'. #(). true}. {'Array<Integer>'. #(1 $a). false}.
      {'Array<Integer>'. #(1 nil). false}. {'Array<Integer | nil>'. #(1 nil). true}.
      {'Array<Array<Integer>>'. #(#(1) #(2 3)). true}. {'Array<Array<Integer>>'. #(#(1) #($a)). false}.
      {'OrderedCollection<String>'. (OrderedCollection with: 'a' with: 'b'). true}.
      {'OrderedCollection<String>'. #('a'). false}.
      {'Collection<Integer>'. (Set withAll: #(1 2)). true}. {'Collection<Integer>'. (1 to: 5). true}.
      {'Dictionary<Symbol, Integer>'. (Dictionary new at: #a put: 1; yourself). true}.
      {'Dictionary<Symbol, Integer>'. (Dictionary new at: #a put: 'x'; yourself). false}.
      {'Dictionary<Symbol, Integer>'. (Dictionary new at: 'a' put: 1; yourself). false}.
      {'Association<Symbol, Integer>'. #a -> 1. true}. {'Association<Symbol, Integer>'. #a -> nil. false}.
      {'(Integer, String)'. #(1 'a'). true}. {'(Integer, String)'. #(1 2). false}. {'(Integer, String)'. #(1 'a' 3). false}.
      {'(Integer, String)'. (OrderedCollection with: 1 with: 'a'). false}.
      {'[Integer]'. [3]. true}. {'[:Integer | any]'. [:x | x]. true}. {'[:Integer | any]'. [:x :y | x]. false}.
      {'[:Integer | any]'. 3. false}.
      {'Integer class'. Integer. true}. {'Integer class'. SmallInteger. true}. {'Integer class'. 3. false}.
      {'Integer class'. String. false}. {'Integer class'. Integer class. false}.
      {'{ size -> Integer }'. 'abc'. true}. {'{ size -> Integer; at: Integer -> any }'. #(1). true}.
      {'{ fooTypeValues -> any }'. 3. false}. {'{ isNil -> Boolean }'. nil. true}.
      {'Comparable<Integer>'. 3. true}. {'Comparable<Integer>'. #(1). false}
    }
  ]
  testMembershipOverTheTypeLanguage [
    "l'environnement standard se construit au premier usage (protocoles nommés, <=)"
    <timeout: 120000>
    | wrong |
    wrong := OrderedCollection new.
    self membershipCases do: [:c |
      ((c at: 1) asType includes: (c at: 2)) = (c at: 3) ifFalse: [wrong add: (c at: 1) , ' ∋ ' , (c at: 2) printString]].
    (self expect: wrong asArray) to equal: #()
  ]
  testTypesGivenAsObjectsOrResolved [
    | t r |
    t := TyType union: {TyType named: 'Integer'. TyType nilType}.
    (self expect: (t includes: nil)) to equal: true.
    r := 'Array<Integer | nil>' asType resolved.
    (self expect: (r includes: #(1 nil))) to equal: true.
    (self expect: (r includes: #($a))) to equal: false.
    (self expect: r classes keys asSortedCollection asArray) to equal: #('Array' 'Integer').
    (self expect: (r classes at: 'Array') == Array) to equal: true
  ]
  testSelfNeedsAReceiverClass [
    (self expect: ['self' asType includes: 3]) to raise: TypeNameError.
    (self expect: ('self' asType includes: 3 self: Integer)) to equal: true.
    (self expect: ('self | nil' asType includes: nil self: Integer)) to equal: true.
    (self expect: ('instance' asType includes: 'a' self: Integer)) to equal: false
  ]
  testUnknownNameIsAnError [
    | e |
    e := [('Array<Fooo>' asType includes: #(1)). nil] on: TypeNameError do: [:x | x].
    (self expect: e typeName) to equal: 'Fooo'.
    (self expect: e messageText) to equal: 'nom de type inconnu : Fooo'.
    "un élément vide ne regarde pas le type de ses éléments : pas d'erreur"
    (self expect: ('Array<Fooo>' asType includes: #())) to equal: true.
    "un membre de l'union déjà vrai suffit (les membres sont triés : Integer avant Zzzz)"
    (self expect: ('Integer | Zzzz' asType includes: 3)) to equal: true
  ]
  testSelfContainingValueTerminates [
    | a |
    a := Array new: 1.
    a at: 1 put: a.
    (self expect: ('Array<Array<Array<any>>>' asType includes: a)) to equal: true.
    (self expect: ('Array<Array<Integer>>' asType includes: a)) to equal: false
  ]
  testProxiesAreAcceptedWithoutMessages [
    | p |
    p := Proxy on: 3.
    (self expect: ('String' asType includes: p)) to equal: true.
    (self expect: ('nil' asType includes: p)) to equal: false.
    (self expect: ('never' asType includes: p)) to equal: false
  ]
  testSubtyping [
    "l'environnement standard se construit au premier usage (protocoles nommés, <=)"
    <timeout: 120000>
    (self expect: 'SmallInteger' asType <= 'Integer') to equal: true.
    (self expect: 'Integer' asType <= 'String') to equal: false.
    "repli structurel du vérificateur : une classe qui ne déclare rien de plus que Integer l'accepte
     (SmallInteger), une qui déclare des messages que Integer n'a pas, non"
    (self expect: 'Integer' asType <= 'Symbol') to equal: false.
    (self expect: 'Integer' asType <= 'Integer | nil') to equal: true.
    (self expect: 'Integer | nil' asType <= 'Integer') to equal: false.
    (self expect: 'nil' asType <= 'String') to equal: false.
    (self expect: 'Array<SmallInteger>' asType <= 'Array<Integer>') to equal: true.
    (self expect: 'Array<String>' asType <= 'Collection<String>') to equal: true.
    (self expect: '[:Integer | SmallInteger]' asType <= '[:SmallInteger | Integer]') to equal: true.
    (self expect: '[:String | Integer]' asType <= '[:Object | Integer]') to equal: false.
    (self expect: 'String' asType <= '{ size -> Integer }') to equal: true.
    (self expect: 'never' asType <= 'Integer') to equal: true.
    (self expect: 'Integer' asType <= 'unknown') to equal: true.
    (self expect: 'unknown' asType <= 'Integer') to equal: false.
    (self expect: 'Integer | nil' asType >= 'SmallInteger') to equal: true
  ]
  "sous-typage et appartenance d'accord : une valeur d'un sous-type est dans le super-type"
  testSubtypingAgreesWithMembership [
    "l'environnement standard se construit au premier usage (protocoles nommés, <=)"
    <timeout: 120000>
    | pairs |
    pairs := #(#('SmallInteger' 'Integer' 3) #('Array<SmallInteger>' 'Array<Integer | nil>' #(1 2))
      #('String' '{ size -> Integer }' 'ab') #('Symbol' 'String | nil' #a) #('nil' 'Integer | nil' nil)).
    pairs do: [:p | | sub sup |
      sub := (p at: 1) asType. sup := (p at: 2) asType.
      (self expect: sub <= sup) to equal: true.
      (self expect: (sub includes: (p at: 3))) to equal: true.
      (self expect: (sup includes: (p at: 3))) to equal: true]
  ]
  testNavigation [
    | t b p |
    t := 'Dictionary<Symbol, Array<Integer>>' asType.
    (self expect: t baseName) to equal: 'Dictionary'.
    (self expect: (t typeArguments collect: [:x | x printString])) to equal: #('Symbol' 'Array<Integer>').
    (self expect: ('Integer | String | nil' asType members collect: [:x | x printString])) to equal: #('Integer' 'String' 'nil').
    (self expect: ('(Integer, String)' asType elementTypes collect: [:x | x printString])) to equal: #('Integer' 'String').
    b := '[:Integer :String | Boolean]' asType.
    (self expect: (b argumentTypes collect: [:x | x printString])) to equal: #('Integer' 'String').
    (self expect: b resultType printString) to equal: 'Boolean'.
    p := '{ size -> Integer; at: Integer -> String }' asType.
    (self expect: (p signatures collect: [:s | s selector])) to equal: #(#at: #size).
    (self expect: 'Integer class' asType instanceType printString) to equal: 'Integer'.
    (self expect: 'Integer class' asType baseName) to equal: 'Integer'.
    (self expect: 'Integer' asType typeArguments) to equal: #().
    (self expect: 'Integer' asType resultType) to equal: nil.
    (self expect: ('Array<{ at: Integer -> Foo }> | [:Bar | Baz] | nil' asType referencedNames) asSortedCollection asArray)
      to equal: #('Array' 'Bar' 'Baz' 'Foo' 'Integer')
  ]
  "égalité, hachage et écriture canonique : un type relu de son écriture est le même"
  testCanonicalRoundTrip [
    #('Integer | nil' 'Array<String | Integer>' '[:Integer | Boolean]' '{ size -> Integer; at: Integer -> any }'
      '(Integer, String)' 'Integer class' 'Dictionary<Symbol, Array<Integer>>') do: [:s | | t u |
      t := s asType. u := t typeString asType.
      (self expect: u) to equal: t.
      (self expect: u hash) to equal: t hash]
  ]
  "pas de cache gardé dans le type lui-même : il reste une valeur partageable"
  testIncludesLeavesTheTypeUnchanged [
    | t before |
    t := 'Array<Integer | nil>' asType.
    t printString.
    before := (1 to: t class allInstVarNames size) collect: [:i | t instVarAt: i].
    t includes: #(1 2).
    (self expect: ((1 to: t class allInstVarNames size) collect: [:i | t instVarAt: i])) to equal: before
  ]
]
