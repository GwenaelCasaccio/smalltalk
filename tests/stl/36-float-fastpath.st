"Float fast path of SEND_ARITH (epic #654): + - * < > <= >= = ~= on a SmallFloat64 receiver run
 inline in the interpreter and the method JIT, with an argument that is a SmallFloat64 or a
 SmallInteger. The oracle is the ordinary send (perform:, lookup then the primitive): same class and
 same printed value (shortest round trip, so the same bits; -0.0 and NaN included) for every pair of
 a value table holding -0.0, denormals, values just outside the immediate range, infinities, NaN,
 SmallInteger bounds, a fraction; results that are not immediate (boxed) go through the send. Also
 through comparisons fused with a conditional jump, and a loop. / is an ordinary send."
"(send profiles and lowering through the SSA IR on, as in 85-optimizerwarm: kernel:with: gets an optimized version)"
Eval [ Optimizer profileSends. Optimizer lowersThroughIr: true ]
Object subclass: FloatFast [
  FloatFast class >> values [
    | f |
    f := [:s | Float readFrom: s].
    ^{0.0. f value: '-0.0'. 1.5. -2.25. 0.1. 0.2. 3. -7. 0. 1. SmallInteger maxVal. SmallInteger minVal.
      9007199254740993. 1.0e20. 3.0e38. 3.5e38. 1.0e-38. 1.5e-39. 1.0e300. f value: '5e-324'.
      f value: '2.2250738585072014e-308'. Float infinity. Float negativeInfinity. Float nan. 1 / 3}
  ]
  FloatFast class >> selectors [ ^#(#+ #- #* #< #> #<= #>= #= #~=) ]
  FloatFast class >> inline: a with: b [ ^{a + b. a - b. a * b. a < b. a > b. a <= b. a >= b. a = b. a ~= b} ]
  FloatFast class >> fused: a with: b [
    ^{a < b ifTrue: [true] ifFalse: [false]. a > b ifTrue: [true] ifFalse: [false].
      a <= b ifTrue: [true] ifFalse: [false]. a >= b ifTrue: [true] ifFalse: [false].
      a = b ifTrue: [true] ifFalse: [false]. a ~= b ifTrue: [true] ifFalse: [false].
      (a < b) not ifFalse: [true] ifTrue: [false]}
  ]
  FloatFast class >> sent: a with: b [ ^self selectors collect: [:s | a perform: s with: b] ]
  FloatFast class >> sentFused: a with: b [ ^(#(#< #> #<= #>= #= #~= #<) collect: [:s | a perform: s with: b]) ]
  FloatFast class >> key: x [ ^x class name , ' ' , x printString ]
  "pairs whose inline results differ from the sent ones"
  FloatFast class >> mismatches [
    | bad vs |
    bad := OrderedCollection new.
    vs := self values.
    vs do: [:a | vs do: [:b | | i s |
      i := (self inline: a with: b) collect: [:x | self key: x].
      s := (self sent: a with: b) collect: [:x | self key: x].
      i = s ifFalse: [bad add: {a. b. i. s}].
      i := self fused: a with: b.
      s := self sentFused: a with: b.
      i = s ifFalse: [bad add: {a. b. #fused. i. s}]]].
    ^bad
  ]
  "the same operations in one method that the optimizer lowers through the SSA IR"
  FloatFast class >> kernel: a with: b [
    | r |
    r := {(self id: a) + b. a - b. a * b. a < b. a > b. a <= b. a >= b. a = b. a ~= b}.
    ^r , {a < b ifTrue: [true] ifFalse: [false]. a >= b ifTrue: [true] ifFalse: [false]. a = b ifTrue: [true] ifFalse: [false]}
  ]
  FloatFast class >> id: x [ ^x ]
  FloatFast class >> sentKernel: a with: b [ ^(self sent: a with: b) , ((#(#< #>= #=) collect: [:s | a perform: s with: b])) ]
  FloatFast class >> kernelMismatches [
    | bad vs |
    bad := 0.
    vs := self values.
    vs do: [:a | vs do: [:b |
      ((self kernel: a with: b) collect: [:x | self key: x]) = ((self sentKernel: a with: b) collect: [:x | self key: x]) ifFalse: [bad := bad + 1]]].
    ^bad
  ]
  FloatFast class >> mandel: n [
    | count |
    count := 0.
    0 to: n - 1 do: [:y |
      0 to: n - 1 do: [:x | | cr ci zr zi tr ti i |
        cr := 2.0 * x / n - 1.5. ci := 2.0 * y / n - 1.0.
        zr := 0.0. zi := 0.0. tr := 0.0. ti := 0.0. i := 0.
        [i < 50 and: [tr + ti <= 4.0]] whileTrue: [
          zi := 2.0 * zr * zi + ci. zr := tr - ti + cr. tr := zr * zr. ti := zi * zi. i := i + 1].
        i = 50 ifTrue: [count := count + 1]]].
    ^count
  ]
]

Eval [
  | nz bad x m n |
  nz := Float readFrom: '-0.0'.
  '--- results' displayNl.
  {1.5 + 2.25. 0.1 + 0.2. 1.5 - 4. 2.5 * -3. 0.5 * 0.5. 1.0e20 * 1.0e20. 3.0e38 * 2. 1.0e-38 * 1.0e-10} printNl.
  {(1.0e20 * 1.0e20) class. (3.0e38 * 2) class. (1.0e-38 * 1.0e-10) class. (0.5 * 0.5) class} printNl.
  {nz + 0.0. nz + nz. nz * 1.0. 0.0 * -1. nz - 0.0. 0.0 - 0.0} printNl.
  {nz = 0.0. nz < 0.0. 0.0 <= nz. nz ~= 0.0} printNl.
  {1.5 < 2. 2.5 > 2. 2.0 = 2. 2.0 ~= 2. 2.0 <= 2. 2.0 >= 3} printNl.
  {Float nan = Float nan. Float nan ~= Float nan. 1.0 < Float nan. 1.0 >= Float nan. Float nan < 1} printNl.
  {1.0e300 * 10. 1.0e300 * 1.0e300. Float infinity - Float infinity. 1.0 / 0.0} printNl.
  {(SmallInteger maxVal * 1.0) printString. 0.5 * SmallInteger minVal. 9007199254740993 + 0.0} printNl.
  {1.5 + (1 / 2). 1.5 < (1 / 2). 3 + 1.5. 3 < 1.5} printNl.
  {1.5 == 1.5. [1.5 + 'x'] on: Error do: [:e | e class name]} printNl.
  '--- inline = sent' displayNl.
  bad := FloatFast mismatches.
  bad size printNl.
  bad do: [:m | m printNl].
  '--- optimized version' displayNl.
  m := FloatFast class >> #kernel:with:.
  n := 0.
  [m sendProfile isNil and: [n < 30000]] whileTrue: [FloatFast kernel: 1.5 with: 2. n := n + 1].
  5 timesRepeat: [FloatFast kernel: 2.5 with: 0.5].
  Optimizer optimize: m.
  m optimizedVersion notNil printNl.
  FloatFast kernelMismatches printNl.
  '--- loops' displayNl.
  (FloatFast mandel: 16) printNl.
  x := 0.0.
  [x < 10.0] whileTrue: [x := x + 0.25].
  x printNl.
  x := 1.0.
  1 to: 2000 do: [:i | x := x * 1.5. x > 1.0e30 ifTrue: [x := x * 1.0e-30]].
  x printNl
]
