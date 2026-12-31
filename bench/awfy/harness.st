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
  AwfyRun class >> run: aSymbol iterations: n inner: inner [ | bench t0 t1 i0 i1 |
    bench := (Smalltalk at: aSymbol) new.
    (bench respondsTo: #ops) ifTrue: [Transcript showCr: 'awfy-ops ', aSymbol, ' ', bench ops printString].
    1 to: n do: [:k |
      i0 := self instructions. t0 := Delay clock.
      (bench innerBenchmarkLoop: inner) ifFalse: [
        Transcript showCr: 'awfy-failed ', aSymbol. ^false].
      t1 := Delay clock. i1 := self instructions.
      Transcript showCr: 'awfy-iteration ', aSymbol, ' ', k printString, ' ', (t1 - t0) printString, ' ', (i1 - i0) printString].
    Transcript showCr: 'awfy-done ', aSymbol.
    ^true ]
]
