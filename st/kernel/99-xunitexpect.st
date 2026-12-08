"Vérifications fluentes (plan des tests, étape 2) : (self expect: x) to equal: 3,
 (self expect: x) not to beNil, (self expect: [ … ]) to raise: ZeroDivide ; matchers composables
 (Matcher : & | not ; fabrique Is : Is greaterThan: 3) ; messages d'échec « attendu : … / obtenu : … »,
 différence ligne à ligne (LineDiff) pour les textes et les collections."

"un critère sur une valeur : matches:, description (« égal à 3 »), mismatchOf: (ce qu'on a obtenu)"
Object subclass: Matcher [
  Matcher class >> print: v [ ^ToolEval print: v max: 300 ]
  Matcher class >> join: strings with: sep [
    | s |
    s := WriteStream on: (String new: 64).
    strings do: [:t | s nextPutAll: t] separatedBy: [s nextPutAll: sep].
    ^s contents
  ]
  matches: aValue [ ^self subclassResponsibility ]
  description [ ^self subclassResponsibility ]
  mismatchOf: aValue [ ^Matcher print: aValue ]
  "texte d'échec d'une vérification négative (la valeur vérifie le critère)"
  negatedMismatchOf: aValue [ ^Matcher print: aValue ]
  & other [ ^AllOfMatcher of: {self. other} ]
  | other [ ^AnyOfMatcher of: {self. other} ]
  not [ ^NotMatcher on: self ]
  printOn: aStream [ aStream nextPutAll: 'a Matcher('; nextPutAll: self description; nextPutAll: ')' ]
]

"critère donné par un bloc, sa description et, au besoin, le texte de ce qu'on a obtenu"
Matcher subclass: BlockMatcher [
  | block text mismatch |
  BlockMatcher class >> description: aString block: aBlock [ ^self new setText: aString block: aBlock mismatch: nil ]
  BlockMatcher class >> description: aString block: aBlock mismatch: mBlock [ ^self new setText: aString block: aBlock mismatch: mBlock ]
  setText: aString block: aBlock mismatch: mBlock [ text := aString. block := aBlock. mismatch := mBlock ]
  matches: aValue [ ^(block value: aValue) == true ]
  description [ ^text ]
  mismatchOf: aValue [ ^mismatch isNil ifTrue: [super mismatchOf: aValue] ifFalse: [mismatch value: aValue] ]
]

"égalité (=) ; textes de plusieurs lignes et collections : différence ligne à ligne"
Matcher subclass: EqualMatcher [
  | expected |
  EqualMatcher class >> to: anObject [ ^self new setExpected: anObject ]
  setExpected: anObject [ expected := anObject ]
  expected [ ^expected ]
  matches: aValue [ ^[aValue = expected] on: Error do: [:e | false] ]
  description [ ^'égal à ' , (Matcher print: expected) ]
  mismatchOf: aValue [
    | a b |
    a := self linesOf: expected. b := self linesOf: aValue.
    (a isNil or: [b isNil]) ifTrue: [^super mismatchOf: aValue].
    ^(Matcher print: aValue) , (String with: (Character value: 10)) , 'différence (- attendu, + obtenu) :' , (String with: (Character value: 10)) ,
      (LineDiff old: a new: b)
  ]
  "texte ligne à ligne pour la différence (nil : rien à comparer ligne à ligne)"
  linesOf: v [
    (v isString and: [v isSymbol not]) ifTrue: [^(v includes: (Character value: 10)) ifTrue: [v] ifFalse: [nil]].
    ((v isKindOf: Collection) and: [v size > 1 and: [v size <= 2000]]) ifFalse: [^nil].
    ^Matcher join: (v asArray collect: [:e | Matcher print: e]) with: (String with: (Character value: 10))
  ]
]

"tous les critères"
Matcher subclass: AllOfMatcher [
  | matchers |
  AllOfMatcher class >> of: aCollection [ ^self new setMatchers: aCollection ]
  setMatchers: aCollection [ matchers := aCollection asArray ]
  matches: aValue [ ^matchers allSatisfy: [:m | m matches: aValue] ]
  description [ ^Matcher join: (matchers collect: [:m | m description]) with: ' et ' ]
  mismatchOf: aValue [ ^(matchers detect: [:m | (m matches: aValue) not] ifNone: [^super mismatchOf: aValue]) mismatchOf: aValue ]
]

"un des critères"
Matcher subclass: AnyOfMatcher [
  | matchers |
  AnyOfMatcher class >> of: aCollection [ ^self new setMatchers: aCollection ]
  setMatchers: aCollection [ matchers := aCollection asArray ]
  matches: aValue [ ^matchers anySatisfy: [:m | m matches: aValue] ]
  description [ ^Matcher join: (matchers collect: [:m | m description]) with: ' ou ' ]
]

"le contraire d'un critère"
Matcher subclass: NotMatcher [
  | matcher |
  NotMatcher class >> on: aMatcher [ ^self new setMatcher: aMatcher ]
  setMatcher: aMatcher [ matcher := aMatcher ]
  matches: aValue [ ^(matcher matches: aValue) not ]
  description [ ^'pas ' , matcher description ]
  not [ ^matcher ]
]

"bloc qui doit signaler une exception (classe, message exact, critère sur l'exception)"
Matcher subclass: RaiseMatcher [
  | exceptionClass text check signaled |
  RaiseMatcher class >> class: aClass [ ^self new setClass: aClass ]
  setClass: aClass [ exceptionClass := aClass ]
  withMessage: aString [ text := aString ]
  satisfying: aBlock [ check := aBlock ]
  signaled [ ^signaled ]
  matches: aBlock [
    signaled := nil.
    aBlock on: exceptionClass do: [:e | signaled := e. e return: nil].
    signaled isNil ifTrue: [^false].
    (text notNil and: [signaled messageText ~= text]) ifTrue: [^false].
    (check notNil and: [(check value: signaled) ~~ true]) ifTrue: [^false].
    ^true
  ]
  description [
    ^exceptionClass name , ' signalée' , (text isNil ifTrue: [''] ifFalse: [' avec le message ' , text printString]) ,
      (check isNil ifTrue: [''] ifFalse: [' (vérifiant le critère)'])
  ]
  mismatchOf: aBlock [
    ^signaled isNil
      ifTrue: ['rien n''a été signalé']
      ifFalse: [signaled class name , ' signalée : ' , signaled messageText printString ,
        (check isNil ifTrue: [''] ifFalse: [' (critère non vérifié)'])]
  ]
  negatedMismatchOf: aBlock [ ^signaled class name , ' signalée : ' , signaled messageText printString ]
]

"bloc qui doit changer une valeur (de n, de a à b, ou seulement la changer)"
Matcher subclass: ChangeMatcher [
  | probe delta from to before after |
  ChangeMatcher class >> probe: aBlock [ ^self new setProbe: aBlock ]
  setProbe: aBlock [ probe := aBlock ]
  by: n [ delta := n ]
  from: a to: b [ from := a. to := b ]
  matches: aBlock [
    before := probe value.
    aBlock value.
    after := probe value.
    delta notNil ifTrue: [^[after - before = delta] on: Error do: [:e | false]].
    from notNil ifTrue: [^before = from and: [after = to]].
    ^before ~= after
  ]
  description [
    delta notNil ifTrue: [^'changer la valeur de ' , delta printString].
    from notNil ifTrue: [^'changer la valeur de ' , (Matcher print: from) , ' à ' , (Matcher print: to)].
    ^'changer la valeur'
  ]
  mismatchOf: aBlock [ ^'avant ' , (Matcher print: before) , ', après ' , (Matcher print: after) ]
  negatedMismatchOf: aBlock [ ^self mismatchOf: aBlock ]
]

"fabrique des critères : (self expect: x) to match: (Is greaterThan: 3) & (Is lessThan: 10)"
Object subclass: Is [
  Is class >> equalTo: x [ ^EqualMatcher to: x ]
  Is class >> identicalTo: x [ ^BlockMatcher description: 'identique à ' , (Matcher print: x) block: [:v | v == x] ]
  Is class >> anything [ ^BlockMatcher description: 'n''importe quoi' block: [:v | true] ]
  Is class >> nilValue [ ^BlockMatcher description: 'nil' block: [:v | v isNil] ]
  Is class >> notNilValue [ ^BlockMatcher description: 'pas nil' block: [:v | v notNil] ]
  Is class >> trueValue [ ^BlockMatcher description: 'vrai' block: [:v | v == true] ]
  Is class >> falseValue [ ^BlockMatcher description: 'faux' block: [:v | v == false] ]
  Is class >> kindOf: aClass [
    ^BlockMatcher description: 'une instance de ' , aClass name , ' (ou d''une sous-classe)' block: [:v | v isKindOf: aClass]
      mismatch: [:v | (Matcher print: v) , ' (' , v class name , ')']
  ]
  Is class >> memberOf: aClass [
    ^BlockMatcher description: 'une instance de ' , aClass name block: [:v | v class == aClass]
      mismatch: [:v | (Matcher print: v) , ' (' , v class name , ')']
  ]
  Is class >> respondingTo: aSymbol [ ^BlockMatcher description: 'comprenant ' , aSymbol printString block: [:v | v respondsTo: aSymbol] ]
  Is class >> greaterThan: x [ ^self compare: [:v | v > x] text: 'plus grand que ' , (Matcher print: x) ]
  Is class >> lessThan: x [ ^self compare: [:v | v < x] text: 'plus petit que ' , (Matcher print: x) ]
  Is class >> atLeast: x [ ^self compare: [:v | v >= x] text: 'au moins ' , (Matcher print: x) ]
  Is class >> atMost: x [ ^self compare: [:v | v <= x] text: 'au plus ' , (Matcher print: x) ]
  Is class >> between: a and: b [ ^self compare: [:v | v >= a and: [v <= b]] text: 'entre ' , (Matcher print: a) , ' et ' , (Matcher print: b) ]
  Is class >> compare: aBlock text: aString [ ^BlockMatcher description: aString block: [:v | [aBlock value: v] on: Error do: [:e | false]] ]
  Is class >> including: x [
    ^BlockMatcher description: 'contenant ' , (Matcher print: x) block: [:v | [v includes: x] on: Error do: [:e | false]]
  ]
  Is class >> includingAll: aCollection [
    ^BlockMatcher description: 'contenant tous les éléments de ' , (Matcher print: aCollection)
      block: [:v | [aCollection allSatisfy: [:x | v includes: x]] on: Error do: [:e | false]]
      mismatch: [:v | (Matcher print: v) , ' (il manque ' , (Matcher print: ([(aCollection reject: [:x | v includes: x]) asArray] on: Error do: [:e | aCollection])) , ')']
  ]
  Is class >> withSize: n [
    ^BlockMatcher description: 'de taille ' , n printString block: [:v | [v size = n] on: Error do: [:e | false]]
      mismatch: [:v | 'de taille ' , ([v size printString] on: Error do: [:e | '?']) , ' : ' , (Matcher print: v)]
  ]
  Is class >> empty [ ^BlockMatcher description: 'vide' block: [:v | [v isEmpty] on: Error do: [:e | false]] ]
  Is class >> startingWith: s [
    ^BlockMatcher description: 'commençant par ' , (Matcher print: s)
      block: [:v | [v size >= s size and: [(v copyFrom: 1 to: s size) = s]] on: Error do: [:e | false]]
  ]
  Is class >> endingWith: s [
    ^BlockMatcher description: 'finissant par ' , (Matcher print: s)
      block: [:v | [v size >= s size and: [(v copyFrom: v size - s size + 1 to: v size) = s]] on: Error do: [:e | false]]
  ]
  Is class >> containingText: s [
    ^BlockMatcher description: 'contenant le texte ' , s printString block: [:v | v isString and: [(v indexOfSubstring: s) > 0]]
  ]
  Is class >> matchingRegex: aPattern [
    | re |
    re := Regex on: aPattern.
    ^BlockMatcher description: 'correspondant à /' , aPattern , '/' block: [:v | v isString and: [re matches: v]]
  ]
  Is class >> everyElement: aMatcher [
    ^BlockMatcher description: 'chaque élément ' , aMatcher description
      block: [:v | [v allSatisfy: [:e | aMatcher matches: e]] on: Error do: [:e | false]]
      mismatch: [:v | (Matcher print: v) , ' (pas ' , aMatcher description , ' : ' ,
        (Matcher print: ([v detect: [:e | (aMatcher matches: e) not] ifNone: [nil]] on: Error do: [:e | nil])) , ')']
  ]
  Is class >> satisfying: aBlock [ ^self satisfying: aBlock description: 'vérifiant le critère' ]
  Is class >> satisfying: aBlock description: aString [ ^BlockMatcher description: aString block: aBlock ]
  Is class >> allOf: matchers [ ^AllOfMatcher of: matchers ]
  Is class >> anyOf: matchers [ ^AnyOfMatcher of: matchers ]
  Is class >> not: aMatcher [ ^NotMatcher on: aMatcher ]
  Is class >> raising: anExceptionClass [ ^RaiseMatcher class: anExceptionClass ]
]

"une vérification en cours : (self expect: x) [not] to <critère>"
Object subclass: Expectation [
  | subject test negated |
  Expectation class >> on: aValue for: aTestCase [ ^self new setSubject: aValue test: aTestCase ]
  setSubject: aValue test: aTestCase [ subject := aValue. test := aTestCase. negated := false ]
  subject [ ^subject ]
  isNegated [ ^negated ]
  "liaisons de la phrase (sans effet) et négation"
  to [ ^self ]
  be [ ^self ]
  not [ negated := negated not ]
  "vérification par un critère quelconque"
  match: aMatcher [
    | ok |
    ok := aMatcher matches: subject.
    negated ifTrue: [ok := ok not].
    ok ifTrue: [^subject].
    ^self failWith: 'attendu : ' , (negated ifTrue: ['pas '] ifFalse: ['']) , aMatcher description , (String with: (Character value: 10)) ,
      'obtenu : ' , (negated ifTrue: [aMatcher negatedMismatchOf: subject] ifFalse: [aMatcher mismatchOf: subject])
  ]
  failWith: aString [ ^test isNil ifTrue: [TestFailure new signal: aString] ifFalse: [test fail: aString] ]
  "--- critères usuels"
  equal: x [ ^self match: (Is equalTo: x) ]
  beIdenticalTo: x [ ^self match: (Is identicalTo: x) ]
  beNil [ ^self match: Is nilValue ]
  beTrue [ ^self match: Is trueValue ]
  beFalse [ ^self match: Is falseValue ]
  beKindOf: aClass [ ^self match: (Is kindOf: aClass) ]
  beMemberOf: aClass [ ^self match: (Is memberOf: aClass) ]
  respondTo: aSymbol [ ^self match: (Is respondingTo: aSymbol) ]
  beGreaterThan: x [ ^self match: (Is greaterThan: x) ]
  beLessThan: x [ ^self match: (Is lessThan: x) ]
  beAtLeast: x [ ^self match: (Is atLeast: x) ]
  beAtMost: x [ ^self match: (Is atMost: x) ]
  beBetween: a and: b [ ^self match: (Is between: a and: b) ]
  include: x [ ^self match: (Is including: x) ]
  includeAll: aCollection [ ^self match: (Is includingAll: aCollection) ]
  haveSize: n [ ^self match: (Is withSize: n) ]
  beEmpty [ ^self match: Is empty ]
  startWith: s [ ^self match: (Is startingWith: s) ]
  endWith: s [ ^self match: (Is endingWith: s) ]
  containText: s [ ^self match: (Is containingText: s) ]
  matchRegex: aPattern [ ^self match: (Is matchingRegex: aPattern) ]
  allSatisfy: aMatcherOrBlock [
    ^self match: (Is everyElement: ((aMatcherOrBlock isKindOf: Matcher) ifTrue: [aMatcherOrBlock] ifFalse: [Is satisfying: aMatcherOrBlock]))
  ]
  satisfy: aBlock [ ^self match: (Is satisfying: aBlock) ]
  satisfy: aBlock description: aString [ ^self match: (Is satisfying: aBlock description: aString) ]
  "--- le sujet est un bloc"
  raise: anExceptionClass [ ^self match: (RaiseMatcher class: anExceptionClass) ]
  raise: anExceptionClass withMessage: aString [ ^self match: ((RaiseMatcher class: anExceptionClass) withMessage: aString; yourself) ]
  raise: anExceptionClass satisfying: aBlock [ ^self match: ((RaiseMatcher class: anExceptionClass) satisfying: aBlock; yourself) ]
  change: aBlock [ ^self match: (ChangeMatcher probe: aBlock) ]
  change: aBlock by: n [ ^self match: ((ChangeMatcher probe: aBlock) by: n; yourself) ]
  change: aBlock from: a to: b [ ^self match: ((ChangeMatcher probe: aBlock) from: a to: b; yourself) ]
]

Matcher class extend [ isTestFramework [ ^true ] ]
Expectation class extend [ isTestFramework [ ^true ] ]

TestCase extend [
  "vérification fluente : (self expect: x) to equal: 3"
  expect: aValue [ ^Expectation on: aValue for: self ]
  assert: aValue matches: aMatcher [ ^(self expect: aValue) to match: aMatcher ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Collection Error LineDiff Object Regex String TestCase TestFailure ToolEval
  WriteStream"
