"Research track #98: cost of the checks around an indexed read (IAT) of an optimized version, on two
 Array loops. The method is warmed (translated, profiled), optimized, then timed: VM instructions of
 the timed part, and its wall time in ms (7 runs). Globals: AlSel (#sum: or #sumIdx:), AlReps (7).
   st bench/realtime/arraychecks.st"
Object subclass: AlBench [
  AlBench class >> sum: a [ | s | s := 0. a do: [:x | s := s + x]. ^s ]
  AlBench class >> sumIdx: a [ | s | s := 0. 1 to: a size do: [:i | s := s + (self at: a i: i)]. ^s ]
  AlBench class >> at: a i: i [ ^a at: i ]
]
Eval [
  | a small times r sel vm0 |
  sel := Smalltalk at: #AlSel ifAbsent: [#sum:].
  a := (1 to: 1000) asArray. small := (1 to: 4) asArray.
  1 to: 10050 do: [:k | AlBench perform: sel with: small].
  1 to: 200 do: [:k | AlBench perform: sel with: a].
  Transcript showCr: (Optimizer optimize: (AlBench class >> sel)) printString.
  times := OrderedCollection new. vm0 := Fs sys: 74 a: '..' b: nil.
  1 to: (Smalltalk at: #AlReps ifAbsent: [7]) do: [:j | | t0 |
    t0 := Delay millisecondClock. r := 0.
    1 to: 3000 do: [:k | r := r + (AlBench perform: sel with: a)].
    times add: Delay millisecondClock - t0].
  Transcript showCr: 'vm ' , ((Fs sys: 74 a: '..' b: nil) - vm0) printString. Transcript showCr: r printString , ' ms ' , times asSortedCollection asArray printString
]
