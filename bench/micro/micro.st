"Mechanism micro-benchmarks (epic #654, step 4): each isolates one mechanism of the language
 implementation, to explain the gaps of the Are We Fast Yet benchmarks. Guide docs/benchmarks.md.

 Form: AWFY's harness (bench/awfy/harness.st). Each benchmark is a subclass of MicroBenchmark,
 whose #benchmark runs #ops operations of its mechanism in a loop of #ops / #unroll turns and
 answers a checksum that #verifyResult: checks, so that no work can be dropped. The driver
 bench/compare.py divides the time and the VM instructions of an iteration by the number of
 operations. The loop itself costs something: MicroLoop measures an empty loop of the same shape
 (one operation per turn), to subtract by eye.

 Portable Smalltalk on purpose (no pragmas, no kernel-specific selectors beyond ANSI and common
 Squeak/Pharo protocol) so that the same source can run in Pharo (step 3)."

AwfyBenchmark subclass: MicroBenchmark [
  ops [ ^10000 ]
  expected [ ^self subclassResponsibility ]
  verifyResult: result [
    result = self expected ifTrue: [^true].
    Transcript showCr: self class name, ': result ', result printString, ', expected ', self expected printString.
    ^false ]
]

"Receivers of the send benchmarks: classes that answer #value1 with a distinct constant."
Object subclass: MicroR0 [ value1 [ ^0 ] value2 [ ^self value1 + 1 ] ]
MicroR0 subclass: MicroR1 [ value1 [ ^1 ] ]
MicroR0 subclass: MicroR2 [ value1 [ ^2 ] ]
MicroR0 subclass: MicroR3 [ value1 [ ^3 ] ]
MicroR0 subclass: MicroR4 [ value1 [ ^4 ] ]
MicroR0 subclass: MicroR5 [ value1 [ ^5 ] ]
MicroR0 subclass: MicroR6 [ value1 [ ^6 ] ]
MicroR0 subclass: MicroR7 [ value1 [ ^7 ] ]
MicroR0 subclass: MicroR8 [ value1 [ ^8 ] ]
MicroR0 subclass: MicroR9 [ value1 [ ^9 ] ]
MicroR0 subclass: MicroR10 [ value1 [ ^10 ] ]
MicroR0 subclass: MicroR11 [ value1 [ ^11 ] ]
MicroR0 subclass: MicroR12 [ value1 [ ^12 ] ]
MicroR0 subclass: MicroR13 [ value1 [ ^13 ] ]
MicroR0 subclass: MicroR14 [ value1 [ ^14 ] ]
MicroR0 subclass: MicroR15 [ value1 [ ^15 ] ]
MicroR1 subclass: MicroSuper [ value1 [ ^super value1 + 1 ] ]
Object subclass: MicroDnu [ doesNotUnderstand: aMessage [ ^1 ] ]
Object subclass: MicroPoint [
  | x y |
  x: anX y: aY [ x := anX. y := aY ]
  x [ ^x ]
]
Error subclass: MicroError [ ]

Object subclass: MicroReceivers [
  MicroReceivers class >> first: n [ | all |
    "n receivers of distinct classes, repeated to fill 16 slots (index 1 + (i \\ 16))"
    all := Array new: 16.
    all at: 1 put: MicroR0 new; at: 2 put: MicroR1 new; at: 3 put: MicroR2 new; at: 4 put: MicroR3 new;
      at: 5 put: MicroR4 new; at: 6 put: MicroR5 new; at: 7 put: MicroR6 new; at: 8 put: MicroR7 new;
      at: 9 put: MicroR8 new; at: 10 put: MicroR9 new; at: 11 put: MicroR10 new; at: 12 put: MicroR11 new;
      at: 13 put: MicroR12 new; at: 14 put: MicroR13 new; at: 15 put: MicroR14 new; at: 16 put: MicroR15 new.
    ^(1 to: 16) collect: [:i | all at: (i - 1 \\ n) + 1] ]
  MicroReceivers class >> sumOf: n [ | s | s := 0. 0 to: 15 do: [:i | s := s + (i \\ n)]. ^s ]
]

"--- loop ---"

MicroBenchmark subclass: MicroLoop [
  benchmark [ | sum | sum := 0. 1 to: self ops do: [:i | sum := sum + 1]. ^sum ]
  expected [ ^self ops ]
]

"--- sends ---"

MicroBenchmark subclass: MicroSendMono [
  benchmark [ | r sum |
    r := MicroR1 new.
    sum := 0.
    1 to: self ops do: [:i | sum := sum + r value1].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroSendPoly [
  | receivers |
  degree [ ^self subclassResponsibility ]
  benchmark [ | sum rs |
    rs := MicroReceivers first: self degree.
    sum := 0.
    1 to: self ops by: 16 do: [:i |
      1 to: 16 do: [:j | sum := sum + (rs at: j) value1]].
    ^sum ]
  expected [ ^(MicroReceivers sumOf: self degree) * (self ops // 16) ]
]

MicroSendPoly subclass: MicroSendPoly2 [ degree [ ^2 ] ]
MicroSendPoly subclass: MicroSendPoly4 [ degree [ ^4 ] ]
MicroSendPoly subclass: MicroSendMega16 [ degree [ ^16 ] ]

MicroBenchmark subclass: MicroSendSelf [
  "a send to self from a method of a superclass (value2 sends value1)"
  benchmark [ | r sum |
    r := MicroR1 new.
    sum := 0.
    1 to: self ops do: [:i | sum := sum + r value2].
    ^sum ]
  expected [ ^self ops * 2 ]
]

MicroBenchmark subclass: MicroSendSuper [
  benchmark [ | r sum |
    r := MicroSuper new.
    sum := 0.
    1 to: self ops do: [:i | sum := sum + r value1].
    ^sum ]
  expected [ ^self ops * 2 ]
]

MicroBenchmark subclass: MicroPerform [
  benchmark [ | r sum |
    r := MicroR1 new.
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (r perform: #value1)].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroDoesNotUnderstand [
  ops [ ^1000 ]
  benchmark [ | r sum |
    r := MicroDnu new.
    sum := 0.
    1 to: self ops do: [:i | sum := sum + r value1].
    ^sum ]
  expected [ ^self ops ]
]

"--- blocks ---"

MicroBenchmark subclass: MicroBlockValue [
  benchmark [ | b sum |
    b := [1].
    sum := 0.
    1 to: self ops do: [:i | sum := sum + b value].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroBlockValue2 [
  benchmark [ | b sum |
    b := [:x :y | x + y].
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (b value: 1 value: 0)].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroBlockCreate [
  "a closure over a loop temporary created and evaluated once per turn"
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | | k | k := 1. sum := sum + [k] value].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroBlockOuterWrite [
  "a block that writes a temporary of its home method"
  benchmark [ | b sum |
    sum := 0.
    b := [sum := sum + 1].
    1 to: self ops do: [:i | b value].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroNonLocalReturn [
  callBlock: aBlock [ aBlock value. ^0 ]
  answerOne [ self callBlock: [^1]. ^2 ]
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + self answerOne].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroEnsure [
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | [sum := sum + 1] ensure: [sum := sum + 1]].
    ^sum ]
  expected [ ^self ops * 2 ]
]

MicroBenchmark subclass: MicroOnDo [
  "a handler installed, nothing signalled"
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + ([1] on: MicroError do: [:e | 2])].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroSignal [
  "an exception signalled and handled one frame up (return: value of the handler)"
  ops [ ^1000 ]
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + ([MicroError new signal. 2] on: MicroError do: [:e | 1])].
    ^sum ]
  expected [ ^self ops ]
]

"--- allocation ---"

MicroBenchmark subclass: MicroAllocSmall [
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (MicroPoint new x: 1 y: 2) x].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroAllocArray [
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (Array new: 10) size].
    ^sum ]
  expected [ ^self ops * 10 ]
]

MicroBenchmark subclass: MicroShallowCopy [
  benchmark [ | a sum |
    a := Array new: 10 withAll: 1.
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (a shallowCopy at: 10)].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroAllocSurvivor [
  "small objects kept in a ring of 5000 slots: each survives several young collections"
  benchmark [ | ring sum |
    ring := Array new: 5000.
    sum := 0.
    1 to: self ops do: [:i | | p |
      p := MicroPoint new x: 1 y: 2.
      ring at: i \\ 5000 + 1 put: p.
      sum := sum + p x].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroAllocLarge [
  "arrays of 4096 slots (32 KB)"
  ops [ ^500 ]
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (Array new: 4096) size].
    ^sum ]
  expected [ ^self ops * 4096 ]
]

"--- arithmetic ---"

MicroBenchmark subclass: MicroIntArith [
  "SmallInteger + - * and comparison"
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (i * 3) - i - i].
    ^sum ]
  expected [ ^self ops * (self ops + 1) // 2 ]
]

MicroBenchmark subclass: MicroBitOps [
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (((i bitShift: 3) bitAnd: 1023) bitXor: 5)].
    ^sum ]
  expected [ | sum | sum := 0. 1 to: self ops do: [:i | sum := sum + (((i * 8) \\ 1024) bitXor: 5)]. ^sum ]
]

MicroBenchmark subclass: MicroLargeInt [
  "SmallInteger + 2^64 overflows to a LargePositiveInteger, the difference comes back"
  benchmark [ | big sum |
    big := 18446744073709551616.
    sum := 0.
    1 to: self ops do: [:i | sum := sum + ((i + big) - big)].
    ^sum ]
  expected [ ^self ops * (self ops + 1) // 2 ]
]

MicroBenchmark subclass: MicroFloatArith [
  "SmallFloat64 * and + (the float fast path changes this one)"
  benchmark [ | f |
    f := 0.0.
    1 to: self ops do: [:i | f := f * 0.5 + 1.0].
    ^f ]
  expected [ ^2.0 ]
]

MicroBenchmark subclass: MicroFloatCompare [
  benchmark [ | f n |
    f := 0.5.
    n := 0.
    1 to: self ops do: [:i | f < 1.0 ifTrue: [n := n + 1]].
    ^n ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroFloatMixed [
  "SmallInteger * Float and Float + SmallInteger"
  benchmark [ | f |
    f := 0.0.
    1 to: self ops do: [:i | f := 2 * f * 0.25 + 1].
    ^f ]
  expected [ ^2.0 ]
]

"--- collections ---"

MicroBenchmark subclass: MicroArrayAtPut [
  benchmark [ | a sum |
    a := Array new: 100 withAll: 0.
    1 to: self ops do: [:i | | k | k := i \\ 100 + 1. a at: k put: (a at: k) + 1].
    sum := 0.
    a do: [:e | sum := sum + e].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroOrderedCollection [
  "add: then removeFirst, a queue of 10 elements"
  benchmark [ | q sum |
    q := OrderedCollection new.
    1 to: 10 do: [:i | q add: 1].
    sum := 0.
    1 to: self ops do: [:i | q add: 1. sum := sum + q removeFirst].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroDictSymbol [
  benchmark [ | d keys sum |
    keys := #(#alpha #beta #gamma #delta #epsilon #zeta #eta #theta).
    d := Dictionary new.
    sum := 0.
    1 to: self ops do: [:i | | k |
      k := keys at: i \\ 8 + 1.
      d at: k put: i.
      sum := sum + ((d at: k) - i + 1)].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroDictInt [
  benchmark [ | d sum |
    d := Dictionary new.
    sum := 0.
    1 to: self ops do: [:i | | k |
      k := i \\ 100.
      d at: k put: i.
      sum := sum + ((d at: k) - i + 1)].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroDictString [
  benchmark [ | d keys sum |
    keys := #('alpha' 'beta' 'gamma' 'delta' 'epsilon' 'zeta' 'eta' 'theta').
    d := Dictionary new.
    sum := 0.
    1 to: self ops do: [:i | | k |
      k := keys at: i \\ 8 + 1.
      d at: k put: i.
      sum := sum + ((d at: k) - i + 1)].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroSet [
  benchmark [ | s n |
    s := Set new.
    n := 0.
    1 to: self ops do: [:i | s add: i \\ 100. (s includes: i \\ 50) ifTrue: [n := n + 1]].
    ^n ]
  expected [ ^self ops - 1 ]
]

MicroBenchmark subclass: MicroInject [
  "inject:into: over an Array of 100: one operation per element"
  benchmark [ | a sum |
    a := Array new: 100 withAll: 1.
    sum := 0.
    1 to: self ops // 100 do: [:i | sum := sum + (a inject: 0 into: [:acc :e | acc + e])].
    ^sum ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroDoCollectSelect [
  "do:, collect: and select: over an Array of 100: one operation per element and per iterator"
  ops [ ^9900 ]
  benchmark [ | a sum |
    a := (1 to: 100) asArray.
    sum := 0.
    1 to: self ops // 300 do: [:i |
      a do: [:e | sum := sum + 1].
      sum := sum + (a collect: [:e | e]) size.
      sum := sum + (a select: [:e | e > 50]) size].
    ^sum ]
  expected [ ^self ops // 300 * 250 ]
]

"--- strings ---"

MicroBenchmark subclass: MicroStringConcat [
  benchmark [ | s sum |
    sum := 0.
    1 to: self ops do: [:i | s := 'abcdefgh', 'ijklmnop'. sum := sum + s size].
    ^sum ]
  expected [ ^self ops * 16 ]
]

MicroBenchmark subclass: MicroWriteStream [
  "nextPutAll: of 8 characters; contents every 100 operations"
  benchmark [ | ws sum |
    sum := 0.
    ws := WriteStream on: String new.
    1 to: self ops do: [:i |
      ws nextPutAll: 'abcdefgh'.
      i \\ 100 = 0 ifTrue: [sum := sum + ws contents size. ws := WriteStream on: String new]].
    ^sum ]
  expected [ ^self ops * 8 ]
]

MicroBenchmark subclass: MicroPrintString [
  benchmark [ | sum |
    sum := 0.
    1 to: self ops do: [:i | sum := sum + (i + 100000) printString size].
    ^sum ]
  expected [ ^self ops * 6 ]
]

MicroBenchmark subclass: MicroAsSymbol [
  "interning an existing symbol from a fresh string"
  benchmark [ | s n |
    n := 0.
    s := 'value1'.
    1 to: self ops do: [:i | s copy asSymbol == #value1 ifTrue: [n := n + 1]].
    ^n ]
  expected [ ^self ops ]
]

MicroBenchmark subclass: MicroStringCompare [
  benchmark [ | a b n |
    a := 'abcdefghijklmnop' copy.
    b := 'abcdefghijklmnop' copy.
    n := 0.
    1 to: self ops do: [:i | a = b ifTrue: [n := n + 1]].
    ^n ]
  expected [ ^self ops ]
]

"--- control ---"

MicroBenchmark subclass: MicroIfNil [
  "ifNil:ifNotNil: (a real send in our compiler, inlined by Pharo's)"
  benchmark [ | x y sum |
    x := nil.
    y := 1.
    sum := 0.
    1 to: self ops do: [:i |
      sum := sum + (x ifNil: [1] ifNotNil: [:v | v]).
      sum := sum + (y ifNil: [0] ifNotNil: [:v | v])].
    ^sum ]
  expected [ ^self ops * 2 ]
]

MicroBenchmark subclass: MicroIsNilIfTrue [
  "the same test written isNil ifTrue:ifFalse:"
  benchmark [ | x y sum |
    x := nil.
    y := 1.
    sum := 0.
    1 to: self ops do: [:i |
      sum := sum + (x isNil ifTrue: [1] ifFalse: [x]).
      sum := sum + (y isNil ifTrue: [0] ifFalse: [y])].
    ^sum ]
  expected [ ^self ops * 2 ]
]

MicroBenchmark subclass: MicroEqNilIfTrue [
  "the same test written == nil ifTrue:ifFalse: (inlined: no send)"
  benchmark [ | x y sum |
    x := nil.
    y := 1.
    sum := 0.
    1 to: self ops do: [:i |
      sum := sum + (x == nil ifTrue: [1] ifFalse: [x]).
      sum := sum + (y == nil ifTrue: [0] ifFalse: [y])].
    ^sum ]
  expected [ ^self ops * 2 ]
]
