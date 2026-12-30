"Research track #96 (epic #93): cost of a throwaway copy of the running host. For each amount of live
 data added to the host (LIVE=0,16,64,256: collections of 8192 strings each), REPEAT (3) forks of the
 host in a row, the host allocating between them: time of the spawn primitive (µs, real time), then of the
 first evaluation in the copy. FORK=cow (default) forks in copy-on-write (opt-in VM_SPAWN word cow);
 FORK=zones copies the live zones (VmWorld new). COUNT_PAGES=1: after each kind of action (small
 evaluation, loop, full GC), run with VM_COW_DEBUG=1 to see on stderr the pages each copy wrote.
 Run: ./target/release/st [--heap-max BYTES] bench/realtime/speculation.st (real time; writes no file).
 Results: docs/journal/recherche/piste-96-execution-speculative.md."
Eval [
  | fork keep opts live t0 t1 r w junk repeat |
  fork := Fs getenv: 'FORK'.
  opts := fork = 'zones' ifTrue: [''] ifFalse: ['cow'].
  live := Fs getenv: 'LIVE'.
  live := (live isNil or: [live isEmpty]) ifTrue: [#(0 16 64 256)] ifFalse: [((live splitOn: $,) collect: [:s | s asNumber]) asArray].
  repeat := (Fs getenv: 'REPEAT') ifNil: [3] ifNotNil: [:s | s isEmpty ifTrue: [3] ifFalse: [s asNumber]].
  keep := OrderedCollection new.
  live do: [:n |
    [keep size < n] whileTrue: [keep add: ((1 to: 8192) collect: [:i | i printString])].
    repeat timesRepeat: [
      junk := (1 to: 20000) collect: [:i | i printString].
      t0 := Delay clock.
      r := VmWorld primSpawn: opts.
      r = 0 ifTrue: [VmWorld serveParent].
      t1 := Delay clock.
      w := VmWorld basicNew setId: r options: opts source: nil.
      t0 := t1 - t0.
      t1 := Delay clock.
      (w evaluate: '3 + 4') = 7 ifFalse: [^self error: 'wrong answer'].
      Transcript showCr: opts , ' live +' , n printString , ' x 8192 strings: spawn ' , t0 printString , ' us, first evaluation ' , (Delay clock - t1) printString , ' us'.
      w kill]].
  (Fs getenv: 'COUNT_PAGES') = '1' ifTrue: [
    #('3 + 4' '(1 to: 100000) inject: 0 into: [:a :b | a + b]' 'Smalltalk gcAtOnce. 0') do: [:src |
      r := VmWorld primSpawn: opts.
      r = 0 ifTrue: [VmWorld serveParent].
      w := VmWorld basicNew setId: r options: opts source: nil.
      Transcript showCr: 'action: ' , src , ' -> ' , (w evaluate: src) printString.
      w kill.
      (Delay forMilliseconds: 300) wait]]
]
