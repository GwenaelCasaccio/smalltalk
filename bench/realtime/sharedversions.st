"Research track #103 (epic #93): upper bound of what an instance would save by receiving another
 instance's optimized versions instead of making them. For each workload (the loops of
 bench/realtime/optimizer.st), in one fresh VM: VM instructions of each of the first SvRounds rounds
 (cold: method JIT, profiles and optimizer at work), then the versions are remembered as for an image
 (Optimizer rememberForImage), unlinked, and linked back as received ones (reoptimizeRemembered:
 judge and link, no optimization): the cost of that, then the cost of SvRounds more rounds. Compare
 with the optimizer off:
   ./target/release/st bench/realtime/sharedversions.st
   ./target/release/st --st-opt 0 bench/realtime/sharedversions.st
 Writes no file. Results: docs/journal/recherche/piste-103-jit-collectif.md."
Object subclass: SvPoint [
  | x y |
  x [ ^x ] y [ ^y ]
  setX: ax y: ay [ x := ax. y := ay ]
  + p [ ^SvPoint new setX: x + p x y: y + p y ]
  dot: p [ ^(x * p x) + (y * p y) ]
]
Object subclass: SvBench [
  | points oc dict src |
  setUp [
    points := (1 to: 200) collect: [:i | SvPoint new setX: i y: i * 2].
    oc := OrderedCollection new. 1 to: 500 do: [:i | oc add: i].
    dict := Dictionary new. 1 to: 300 do: [:i | dict at: i put: i * i].
    src := 'addAll: aCollection [ | n | n := 0. aCollection do: [:e | self add: e. n := n + 1]. n > 10 ifTrue: [^self grow: n * 2]. ^aCollection ]'
  ]
  collections [ | s |
    s := oc inject: 0 into: [:a :b | a + b].
    s := s + (oc select: [:e | e odd]) size + (oc collect: [:e | e * 2]) size.
    oc do: [:e | s := s + e].
    (oc detect: [:e | e > 400] ifNone: [0]).
    dict keysAndValuesDo: [:k :v | s := s + v].
    ^s ]
  points [ | s acc |
    s := 0. acc := SvPoint new setX: 0 y: 0.
    points do: [:p | s := s + (p dot: p). acc := acc + p].
    ^s + acc x ]
  parser [ ^(StParser new parseMethod: src) selector ]
  strings [ | ws |
    ws := WriteStream on: String new.
    1 to: 200 do: [:i | ws nextPutAll: i printString; nextPut: $ ].
    ^ws contents size ]
  "instructions of each of n rounds"
  rounds: n of: aSelector [
    | r c |
    r := Array new: n.
    1 to: n do: [:k | c := Lisp call: 'instr-count'. self perform: aSelector. r at: k put: (Lisp call: 'instr-count') - c].
    ^r
  ]
]
Eval [
  | b n sum line |
  n := Smalltalk at: #SvRounds ifAbsent: [400].
  sum := [:a :from :to | | s | s := 0. from to: to do: [:i | s := s + (a at: i)]. s].
  b := SvBench new setUp; yourself.
  Transcript showCr: 'optimizer running: ' , Optimizer isRunning printString , ', rounds ' , n printString.
  #(#collections #points #parser #strings) do: [:sel | | cold warm c relink remembered relinked v0 |
    cold := b rounds: n of: sel.
    remembered := Optimizer rememberForImage.
    Optimizer remembered do: [:m | Optimizer mirror linkOptimized: nil for: m dependencies: #()].
    v0 := Optimizer stats at: #relinked.
    c := Lisp call: 'instr-count'.
    Optimizer reoptimizeRemembered.
    relink := (Lisp call: 'instr-count') - c.
    relinked := (Optimizer stats at: #relinked) - v0.
    warm := b rounds: n of: sel.
    "a second time: the versions made from the profiles above are lowered by the IR, so all can be
     linked as received ones"
    remembered := remembered printString , '/' , Optimizer rememberForImage printString.
    Optimizer remembered do: [:m | Optimizer mirror linkOptimized: nil for: m dependencies: #()].
    v0 := Optimizer stats at: #relinked.
    c := Lisp call: 'instr-count'.
    Optimizer reoptimizeRemembered.
    relink := relink printString , '/' , ((Lisp call: 'instr-count') - c) printString.
    relinked := relinked printString , '/' , ((Optimizer stats at: #relinked) - v0) printString.
    line := sel asString , ': first ' , n printString , ' rounds ' , (sum value: cold value: 1 value: n) printString
      , ', last 50 per round ' , ((sum value: cold value: n - 49 value: n) // 50) printString
      , '; remembered ' , remembered , ', relinked ' , relinked , ' for ' , relink
      , '; then ' , n printString , ' rounds ' , (sum value: warm value: 1 value: n) printString
      , ', last 50 per round ' , ((sum value: warm value: n - 49 value: n) // 50) printString
      , '; after a second relink, one round ' , (b rounds: 1 of: sel) first printString.
    Transcript showCr: line].
  Transcript showCr: 'optimizer: ' , Optimizer stats printString
]
