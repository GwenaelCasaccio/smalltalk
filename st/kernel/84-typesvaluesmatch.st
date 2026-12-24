"Les types comme valeurs, étape 5 (#242) : filtrage par type et multi-méthodes.

   x match: {
     'Integer' -> [:n | n + 1].
     'String'  -> [:s | s size].
     'nil'     -> [0] }.
   x match: {'Integer' -> [:n | n]} otherwise: [:v | …].
   x match: {Integer -> [:n | n + 1]. String -> [:s | s size]. nil -> [0]}.   classes : sans recherche

 Filtrage : la première branche dont le type contient la valeur (includes:, nil strict) est évaluée,
 avec la valeur si son bloc a un argument ; aucune : TypeMatchError. Le vérificateur des types donne
 à l'argument du bloc le type de la branche (rétrécissement : le type du receveur restreint à la
 branche) et signale un filtrage non exhaustif quand le receveur a un type connu dont un membre
 n'est couvert par aucune branche (84-typesverify.st, typeOfMatch:). Le type d'une branche se résout
 une fois (cache par site, par domaine) ; une clé qui est une classe (ou un nom de classe simple)
 se teste par isKindOf:, nil par identité.

   m := MultiMethod named: 'collide'.
   m on: #('Ship' 'Asteroid') do: [:a :b | …].
   m on: #('Asteroid' 'Ship') do: [:a :b | …].
   m on: #('Ship' 'Ship') do: [:a :b | …].
   m value: x value: y.
   m install: #collideWith: on: Ship.        Ship>>collideWith: x  →  m value: self value: x

 Multi-méthode : dispatch sur les types de tous les arguments (classes ou protocoles structurels) ;
 parmi les cas applicables, le plus spécifique (chacun de ses types assignable à celui de l'autre).
 Deux cas qui se recouvrent sans que l'un soit plus spécifique sont refusés à la définition
 (MultiMethodAmbiguity), sauf si le cas de leur intersection existe déjà ; aucun cas applicable :
 TypeMatchError."

Error subclass: TypeMatchError [
  | value |
  value [ ^value ]
  value: v [ value := v ]
]
Error subclass: MultiMethodAmbiguity [ ]

"vérification compilée d'un type de branche : nil (tout), une classe (nom simple), sinon le type résolu"
Object subclass: TypeMatcher [
  Cache := DomainLocal new.
  "le cache du domaine (lu une fois par filtrage)"
  TypeMatcher class >> cache [
    | cache |
    cache := Cache value.
    cache isNil ifTrue: [Cache value: (cache := IdentityDictionary new)].
    ^cache
  ]
  "le vérificateur d'un type (sans cache : définition d'une multi-méthode, test isolé)"
  TypeMatcher class >> checkerFor: aType [ ^self compile: (TyType coerce: aType) ]
  "vérificateurs des branches d'un filtrage, rangés par site : sous le premier texte (un littéral
   garde son identité d'un appel à l'autre), avec les textes de toutes les branches, comparés par
   identité ; une seule recherche par filtrage"
  TypeMatcher class >> checkersOf: cases [
    | cache n e keys |
    n := cases size.
    n = 0 ifTrue: [^#()].
    cache := self cache.
    e := cache at: (cases at: 1) key ifAbsent: [nil].
    e isNil ifFalse: [
      keys := e at: 1.
      keys size = n ifTrue: [| i |
        i := 1.
        [i <= n and: [(keys at: i) == (cases at: i) key]] whileTrue: [i := i + 1].
        i > n ifTrue: [^e at: 2]]].
    keys := cases collect: [:a | a key].
    e := {keys. keys collect: [:t | t isNil ifTrue: [UndefinedObject] ifFalse: [t isClass ifTrue: [t] ifFalse: [self compile: (TyType coerce: t)]]]}.
    cache size > 1000 ifTrue: [Cache value: (cache := IdentityDictionary new)].
    cache at: (keys at: 1) put: e.
    ^e at: 2
  ]
  TypeMatcher class >> compile: t [
    | r k |
    (t isAny or: [t isUnknown]) ifTrue: [^#any].
    t isNilType ifTrue: [^UndefinedObject].
    r := t resolved.
    (t isRef and: [t isTuple not and: [t typeArguments isEmpty]]) ifTrue: [
      k := r classOfRef: t.
      (k notNil and: [k ~~ Object]) ifTrue: [^k]].
    ^r
  ]
  "la valeur v passe-t-elle le vérificateur c ?"
  "nil par identité (nil strict : nil n'est d'aucune autre classe) ; une classe par isKindOf: (un
   mandataire répond pour ce qu'il désigne) ; un type par includes:"
  TypeMatcher class >> value: v passes: c [
    c == #any ifTrue: [^true].
    c == UndefinedObject ifTrue: [^v == nil].
    v == nil ifTrue: [^c class == ResolvedType and: [c includes: v]].
    c class == ResolvedType ifTrue: [^c includes: v].
    ^v isKindOf: c
  ]
  TypeMatcher class >> value: v includes: aType [ ^self value: v passes: (self checkerFor: aType) ]
]

Object extend [
  "filtrage par type : cases, Associations type (texte ou TyType) -> bloc (zéro ou un argument)"
  match: cases [ ^self match: cases otherwise: [:v | (TypeMatchError new) value: v; signal: 'aucune branche pour ' , (TypeConformance describeValue: v)] ]
  match: cases otherwise: aBlock [
    | checkers |
    checkers := nil.
    1 to: cases size do: [:i | | key c |
      "une classe ou nil : testée directement ; un texte ou un type : vérificateur rangé par site"
      key := (cases at: i) key.
      c := key isNil
        ifTrue: [UndefinedObject]
        ifFalse: [key isClass
          ifTrue: [key]
          ifFalse: [checkers isNil ifTrue: [checkers := TypeMatcher checkersOf: cases]. checkers at: i]].
      (TypeMatcher value: self passes: c) ifTrue: [| b |
        b := (cases at: i) value.
        ^b numArgs = 0 ifTrue: [b value] ifFalse: [b value: self]]].
    ^aBlock numArgs = 0 ifTrue: [aBlock value] ifFalse: [aBlock value: self]
  ]
]

Object subclass: MultiMethod [
  | name cases |
  MultiMethod class >> named: aString [ ^self new setName: aString ]
  setName: aString [ name := aString. cases := OrderedCollection new ]
  name [ ^name ]
  "les cas : {types. vérificateurs. bloc}"
  cases [ ^cases asArray ]
  arity [ ^cases isEmpty ifTrue: [nil] ifFalse: [(cases first at: 1) size] ]
  "définit (ou remplace, pour les mêmes types) le cas des types donnés (textes ou TyType)"
  on: typeTexts do: aBlock [
    | types existing |
    types := (typeTexts collect: [:t | TyType coerce: t]) asArray.
    aBlock numArgs = types size ifFalse: [^MultiMethodAmbiguity new signal: name , ' : le bloc prend ' , aBlock numArgs printString , ' argument(s), ' , types size printString , ' types'].
    (self arity notNil and: [self arity ~= types size]) ifTrue: [^MultiMethodAmbiguity new signal: name , ' : ' , self arity printString , ' argument(s) attendus'].
    existing := cases detect: [:c | self same: (c at: 1) as: types] ifNone: [nil].
    existing isNil ifFalse: [cases remove: existing].
    cases do: [:c | (self ambiguous: (c at: 1) with: types) ifTrue: [
      existing isNil ifFalse: [self insert: existing].
      ^MultiMethodAmbiguity new signal: name , ' : ' , (self describe: types) , ' et ' , (self describe: (c at: 1)) , ' sont ambigus (aucun n''est plus spécifique ; définir leur intersection d''abord)']].
    self insert: {types. types collect: [:t | TypeMatcher checkerFor: t]. aBlock}
  ]
  "rangé avant le premier cas moins spécifique : les cas restent dans un ordre topologique (un cas
   avant ceux dont il est plus spécifique), et le premier applicable est le plus spécifique (deux cas
   applicables qui se recouvrent sans que l'un domine ont leur intersection, rangée avant eux)"
  insert: aCase [
    | i |
    i := (1 to: cases size) detect: [:j | self moreSpecific: (aCase at: 1) than: ((cases at: j) at: 1)] ifNone: [cases size + 1].
    cases add: aCase beforeIndex: i
  ]
  describe: types [ ^'(' , (types inject: '' into: [:a :t | a isEmpty ifTrue: [t printString] ifFalse: [a , ', ' , t printString]]) , ')' ]
  same: a as: b [ ^(1 to: a size) allSatisfy: [:i | (a at: i) printString = (b at: i) printString] ]
  assignable: a to: b [ ^TypeCompatibility is: a assignableTo: b ]
  "chacun des types de a est-il assignable à celui de b ?"
  moreSpecific: a than: b [ ^(1 to: a size) allSatisfy: [:i | self assignable: (a at: i) to: (b at: i)] ]
  "a et b se recouvrent-ils (à chaque place, l'un assignable à l'autre, ou un protocole) ?"
  overlap: a with: b [
    ^(1 to: a size) allSatisfy: [:i | | x y |
      x := a at: i. y := b at: i.
      x isProtocol or: [y isProtocol or: [(self assignable: x to: y) or: [self assignable: y to: x]]]]
  ]
  "intersection de deux cas qui se recouvrent : à chaque place, le plus spécifique (le premier si
   aucun ne l'est : protocole)"
  meet: a with: b [ ^(1 to: a size) collect: [:i | (self assignable: (b at: i) to: (a at: i)) ifTrue: [b at: i] ifFalse: [a at: i]] ]
  ambiguous: a with: b [
    | m |
    (self overlap: a with: b) ifFalse: [^false].
    ((self moreSpecific: a than: b) or: [self moreSpecific: b than: a]) ifTrue: [^false].
    m := self meet: a with: b.
    ^(cases anySatisfy: [:c | self same: (c at: 1) as: m]) not
  ]
  "--- dispatch"
  valueWithArguments: args [
    | n |
    n := args size.
    1 to: cases size do: [:j | | c ks i |
      c := cases at: j.
      ks := c at: 2.
      i := 1.
      [i <= n and: [TypeMatcher value: (args at: i) passes: (ks at: i)]] whileTrue: [i := i + 1].
      i > n ifTrue: [^(c at: 3) valueWithArguments: args]].
    ^(TypeMatchError new) value: args; signal: name , ' : aucun cas pour ' , (self describe: (args collect: [:v | TypeConformance describeValue: v]))
  ]
  value: a [ ^self valueWithArguments: {a} ]
  value: a value: b [ ^self valueWithArguments: {a. b} ]
  value: a value: b value: c [ ^self valueWithArguments: {a. b. c} ]
  "installe aSelector dans aClass : le receveur est le premier argument de la multi-méthode ; la
   méthode de renvoi désigne celle-ci par un littéral (comme MethodProxy)"
  install: aSelector on: aClass [
    | src parts m |
    aSelector numArgs + 1 = self arity ifFalse: [^MultiMethodAmbiguity new signal: name , ' : ' , aSelector , ' prend ' , aSelector numArgs printString , ' argument(s)'].
    parts := ((aSelector splitOn: $:) reject: [:p | p isEmpty]) asArray.
    src := WriteStream on: (String new: 64).
    aSelector numArgs = 0
      ifTrue: [src nextPutAll: aSelector]
      ifFalse: [parts doWithIndex: [:p :i | src nextPutAll: p; nextPutAll: ': a'; print: i; space]].
    src nextPutAll: ' [ ^(#(nil) at: 1) valueWithArguments: {self'.
    1 to: aSelector numArgs do: [:i | src nextPutAll: '. a'; print: i].
    src nextPutAll: '} ]'.
    aClass compile: src contents.
    m := aClass compiledMethodAt: aSelector.
    m literals do: [:l | (l class == Array and: [l size = 1]) ifTrue: [l at: 1 put: self]].
    ^m
  ]
  printOn: aStream [ aStream nextPutAll: 'MultiMethod('; nextPutAll: name; nextPutAll: ', '; print: cases size; nextPutAll: ' cas)' ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array DomainLocal Error IdentityDictionary Object OrderedCollection ResolvedType String TyType
  TypeCompatibility TypeConformance UndefinedObject WriteStream"
