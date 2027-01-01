"Nil tests compiled inline (#659, as in Pharo): isNil, notNil, ifNil:, ifNotNil:, ifNil:ifNotNil:,
 ifNotNil:ifNil: and timesRepeat: with literal blocks send no message. Values answered (ifNil: answers
 the receiver when it is not nil, ifNotNil: answers nil when it is nil, timesRepeat: the receiver),
 the argument of the not-nil block bound to the receiver, nesting, captures by real blocks,
 conditions (notNil ifTrue:, isNil and:), non-literal block arguments still sent, and the semantic
 change: a class redefining these selectors is no longer called by inlined code (perform: still
 reaches it)."
Object subclass: InNilProbe [
  | log |
  log [ ^log ifNil: [log := OrderedCollection new] ]
  isNil [ self log add: #isNil. ^true ]
  notNil [ self log add: #notNil. ^false ]
  ifNil: aBlock [ self log add: #ifNil:. ^aBlock value ]
  ifNotNil: aBlock [ self log add: #ifNotNil:. ^nil ]
  ifNil: a ifNotNil: b [ self log add: #ifNil:ifNotNil:. ^a value ]
  ifNotNil: b ifNil: a [ self log add: #ifNotNil:ifNil:. ^a value ]
]
Object subclass: InNil [
  InNil class >> isNil: x [ ^x isNil ]
  InNil class >> notNil: x [ ^x notNil ]
  InNil class >> ifNil: x [ ^x ifNil: [#was] ]
  InNil class >> ifNotNil0: x [ ^x ifNotNil: [#some] ]
  InNil class >> ifNotNil1: x [ ^x ifNotNil: [:v | v -> v] ]
  InNil class >> both: x [ ^x ifNil: [#none] ifNotNil: [:v | {v} ] ]
  InNil class >> both0: x [ ^x ifNil: [#none] ifNotNil: [#some] ]
  InNil class >> rboth: x [ ^x ifNotNil: [:v | v + 1] ifNil: [0] ]
  InNil class >> rboth0: x [ ^x ifNotNil: [#some] ifNil: [#none] ]
  "the receiver is evaluated once"
  InNil class >> once: aStream [ ^aStream next ifNil: [#end] ifNotNil: [:v | v * 10] ]
  InNil class >> onceIfNil: aStream [ ^aStream next ifNil: [#end] ]
  "nested, same argument name twice, captured by a real block"
  InNil class >> nested: x with: y [ ^x ifNil: [y ifNil: [0] ifNotNil: [:v | v]] ifNotNil: [:v | y ifNil: [v] ifNotNil: [:w | v + w]] ]
  InNil class >> twice: x and: y [ | r | r := OrderedCollection new. x ifNotNil: [:v | r add: v]. y ifNotNil: [:v | r add: v]. ^r asArray ]
  InNil class >> capture: x [ ^x ifNotNil: [:v | [v * 2]] ifNil: [[#nil]] ]
  InNil class >> captureMany: xs [ | bs | bs := OrderedCollection new. xs do: [:x | x ifNotNil: [:v | bs add: [v]]]. ^(bs collect: [:b | b value]) asArray ]
  "non-local return from an inlined block"
  InNil class >> early: x [ x ifNil: [^#early]. ^#late ]
  "as conditions"
  InNil class >> cond: x [ ^{x notNil ifTrue: [1] ifFalse: [2]. x isNil ifTrue: [3] ifFalse: [4]. x notNil and: [x > 0]. x isNil or: [x > 0]. x notNil ifFalse: [5]} ]
  "the value of an inlined form used inside an expression"
  InNil class >> sum: x [ ^1 + (x ifNil: [10]) + (x ifNotNil: [:v | v] ifNil: [100]) ]
  "non-literal blocks: still sent"
  InNil class >> sent: x block: b [ ^{x ifNil: b. x ifNotNil: b. x ifNil: b ifNotNil: b} ]
  InNil class >> times: n [ | k | k := 0. ^{n timesRepeat: [k := k + 1]. k} ]
  InNil class >> timesExit: n [ | k | k := 0. n timesRepeat: [k := k + 1. k = 3 ifTrue: [^k]]. ^k ]
  InNil class >> sendsOf: sel [ ^(InNil class compiledMethodAt: sel) sendsSelector: #ifNil:ifNotNil: ]
  InNil class >> sends: sel in: m [ ^(InNil class compiledMethodAt: m) sendsSelector: sel ]
]
Eval [
  | p s b |
  {InNil isNil: nil. InNil isNil: 3. InNil notNil: nil. InNil notNil: false} printNl.
  {InNil ifNil: nil. InNil ifNil: 3. InNil ifNil: false} printNl.
  {InNil ifNotNil0: nil. InNil ifNotNil0: 3. InNil ifNotNil1: nil. InNil ifNotNil1: 4} printNl.
  {InNil both: nil. InNil both: 5. InNil both0: nil. InNil both0: 5} printNl.
  {InNil rboth: nil. InNil rboth: 5. InNil rboth0: nil. InNil rboth0: 5} printNl.
  s := ReadStream on: #(1 nil 3).
  {InNil once: s. InNil once: s. InNil onceIfNil: s. InNil onceIfNil: s} printNl.
  {InNil nested: nil with: nil. InNil nested: nil with: 2. InNil nested: 1 with: nil. InNil nested: 1 with: 2} printNl.
  {InNil twice: 1 and: 2. InNil twice: nil and: 2. InNil twice: 1 and: nil} printNl.
  {(InNil capture: 21) value. (InNil capture: nil) value} printNl.
  (InNil captureMany: #(1 nil 2 3)) printNl.
  {InNil early: nil. InNil early: 0} printNl.
  (InNil cond: nil) printNl.
  (InNil cond: 7) printNl.
  {InNil sum: nil. InNil sum: 1} printNl.
  b := [:v | #block].
  (InNil sent: nil block: [#nilBlock]) printNl.
  (InNil sent: 1 block: [#block0]) printNl.
  ([InNil sent: 1 block: b] on: Error do: [:e | e return: #error]) printNl.
  {InNil times: 0. InNil times: 3. InNil times: -2. InNil timesExit: 10} printNl.
  "a redefinition is not called by inlined code, but by a real send"
  p := InNilProbe new.
  {p isNil. p notNil. p ifNil: [#nilBranch]. (p ifNotNil: [:v | #notNilBranch]). p ifNil: [#a] ifNotNil: [:v | #b]} printNl.
  p log printNl.
  {p perform: #isNil. p perform: #ifNil: with: [#nilBranch]} printNl.
  p log printNl.
  "inlined selectors are no longer literals of the method"
  {InNil sendsOf: #both:. InNil sendsOf: #sent:block:. InNil sends: #isNil in: #isNil:. InNil sends: #notNil in: #notNil:.
   InNil sends: #ifNil: in: #ifNil:. InNil sends: #timesRepeat: in: #times:. InNil sends: #== in: #isNil:} printNl.
  "timesRepeat: on a non-integer: an error from <= (nil), or turns (a Float), where it was doesNotUnderstand:"
  ([nil timesRepeat: [1]] on: Error do: [:e | e return: #error]) printNl.
  ([3.0 timesRepeat: [1]] on: Error do: [:e | e return: #error]) printNl
]
Eval [
  "nil, true and false are unique: their copies are themselves (an inlined isNil is == nil)"
  {nil copy == nil. nil shallowCopy isNil. true copy == true. false shallowCopy == false. #(nil) copy first isNil} printNl
]
