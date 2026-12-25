"Optimiseur adaptatif (épique #413, étape 0) : boucles typiques (collections, analyse d'une méthode,
 composite) jouées jusqu'au régime établi, puis mesurées : temps, instructions de la VM par tour,
 optimisations faites et raisons des sites restés des envois (Optimizer reasons : un compte par site
 et par optimisation essayée). Comparer à l'optimiseur coupé :
   ./target/release/st --st-jit 1 bench/realtime/optimizer.st
   ./target/release/st --st-jit 1 --st-opt 0 bench/realtime/optimizer.st
 (temps réel ; n'écrit aucun fichier). OPT_ROUNDS=n : tours mesurés (20 par défaut)."
Object subclass: OptRtPoint [
  | x y |
  x [ ^x ] y [ ^y ]
  setX: ax y: ay [ x := ax. y := ay ]
  + p [ ^OptRtPoint new setX: x + p x y: y + p y ]
  dot: p [ ^(x * p x) + (y * p y) ]
]
Object subclass: OptRtBench [
  | points oc dict src |
  setUp [
    points := (1 to: 200) collect: [:i | OptRtPoint new setX: i y: i * 2].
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
    s := 0. acc := OptRtPoint new setX: 0 y: 0.
    points do: [:p | s := s + (p dot: p). acc := acc + p].
    ^s + acc x ]
  parser [ ^(StParser new parseMethod: src) selector ]
  strings [ | ws |
    ws := WriteStream on: String new.
    1 to: 200 do: [:i | ws nextPutAll: i printString; nextPut: $ ].
    ^ws contents size ]
  run: aSelector rounds: n [
    | t0 c0 ms ins |
    1 to: 300 do: [:k | self perform: aSelector].
    Smalltalk gcAtOnce.
    c0 := Lisp call: 'instr-count'. t0 := Delay clock.
    1 to: n do: [:k | self perform: aSelector].
    ms := (Delay clock - t0) // 1000. ins := (Lisp call: 'instr-count') - c0.
    Transcript showCr: aSelector asString , ' : ' , ms printString , ' ms, ' , (ins // n) printString , ' instructions par tour'
  ]
]
Eval [
  | b n e |
  e := Fs getenv: 'OPT_ROUNDS'.
  n := (e isNil or: [e isEmpty]) ifTrue: [20] ifFalse: [e asNumber].
  b := OptRtBench new setUp; yourself.
  Optimizer resetReasons.
  #(#collections #points #parser #strings) do: [:s | b run: s rounds: n].
  Transcript showCr: 'optimiseur : ' , Optimizer stats printString.
  Optimizer reasons do: [:a | Transcript showCr: '  ' , a key , ' ' , a value printString]
]
