"Are We Fast Yet harness (Marr, Daloze, Mössenböck, DLS 2016), ported from its SOM version.
 Copyright (c) 2001-2016 the Are We Fast Yet authors, MIT licence: see bench/awfy/LICENSE.

 Each benchmark is a subclass of AwfyBenchmark with #benchmark and #verifyResult:. The driver
 bench/compare.py loads this file, the benchmark file and a one-line Eval that calls
 AwfyRun class >> run:iterations:inner:. Every iteration prints one line

   awfy-iteration NAME I MICROSECONDS VM-INSTRUCTIONS

 (wall-clock microseconds from Delay clock, which is real time outside the test harnesses, and
 the deterministic VM instruction count: the Cranelift JIT of the VM does not change it, the
 method JIT and the optimizer do, and their own translation work is counted), then
 awfy-done NAME, or awfy-failed NAME when a result does not verify. A benchmark that answers
 #ops (the mechanism micro-benchmarks of bench/micro) first prints awfy-ops NAME N, its operations
 per inner iteration. Class names carry the Awfy
 prefix so that no kernel class is replaced."

Object subclass: AwfyBenchmark [
  innerBenchmarkLoop: innerIterations [
    1 to: innerIterations do: [:i | (self verifyResult: self benchmark) ifFalse: [^false]].
    ^true ]
  benchmark [ ^self subclassResponsibility ]
  verifyResult: result [ ^self subclassResponsibility ]
]

Object subclass: AwfyRandom [
  | seed |
  AwfyRandom class >> new [ ^super new initialize ]
  initialize [ seed := 74755 ]
  next [ seed := ((seed * 1309) + 13849) bitAnd: 65535. ^seed ]
]

Object subclass: AwfyRun [
  AwfyRun class >> instructions [ ^Fs sys: 74 a: '' b: nil ]
  "One line of cumulative counters of this system (method JIT translations and refusals, optimized
   versions made and refused or failed, VM code added in instructions, minor collections and old-space marking cycles),
   printed before the first iteration and after each, outside the timed region; nothing where the
   system has no such counters."
  AwfyRun class >> printStats: aSymbol iteration: k [ | rt opt line |
    (Smalltalk includesKey: #LispEnvironment) ifFalse: [^self].
    rt := LispEnvironment runtime.
    opt := (Smalltalk at: #Optimizer) stats.
    line := WriteStream on: String new.
    line nextPutAll: 'awfy-stats '; nextPutAll: aSymbol; nextPutAll: ' '; print: k.
    {(rt globalNamed: 'stjit-compiled') value. (rt globalNamed: 'stjit-failures') value.
     opt at: #optimized. (opt at: #refused) + (opt at: #failed). Fs sys: 63 a: '' b: nil.
     (rt globalNamed: 'gc-minor-count') value. (rt globalNamed: 'gc-cycles') value}
      do: [:n | line nextPutAll: ' '; print: n].
    Transcript showCr: line contents ]
  AwfyRun class >> run: aSymbol iterations: n inner: inner [ | bench t0 t1 i0 i1 |
    bench := (Smalltalk at: aSymbol) new.
    (bench respondsTo: #ops) ifTrue: [Transcript showCr: 'awfy-ops ', aSymbol, ' ', bench ops printString].
    self printStats: aSymbol iteration: 0.
    1 to: n do: [:k |
      i0 := self instructions. t0 := Delay clock.
      (bench innerBenchmarkLoop: inner) ifFalse: [
        Transcript showCr: 'awfy-failed ', aSymbol. ^false].
      t1 := Delay clock. i1 := self instructions.
      Transcript showCr: 'awfy-iteration ', aSymbol, ' ', k printString, ' ', (t1 - t0) printString, ' ', (i1 - i0) printString.
      self printStats: aSymbol iteration: k].
    Transcript showCr: 'awfy-done ', aSymbol.
    ^true ]
]
