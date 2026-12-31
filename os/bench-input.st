"Keyboard and mouse measured (#618), run by os/bench-input.sh in QEMU without the virtual clock:
 once the script says ready, the host types 40 keys at 20 per second, then 100 keys as fast as
 its monitor sends them, then 100 mouse moves, each phase ended by Return. Each phase prints the
 events decoded, the time from its first event to its last, and how many times a background loop
 (one priority below the input process) went round meanwhile: the CPU left to other work. With
 BUSY the background loop runs throughout (the VM never waits: interrupts reach the driver while
 it computes); otherwise only in phase idle, and the VM waits between events."
Eval [
  | s ev count bg t0 t1 n busy |
  busy := (Smalltalk at: #BenchInputBusy ifAbsent: [false]).
  s := DisplaySession open.
  s openTitle: 'bench' width: 100 height: 100.
  [(ev := s nextEvent) first == #size] whileFalse.
  count := 0.
  bg := [[true] whileTrue: [count := count + 1]] forkAt: Processor activePriority - 1.
  "idle: no event, 2 s"
  (Delay forMilliseconds: 2000) wait.
  Transcript showCr: 'idle: background ', (count // 2) printString, ' loops/s'.
  busy ifFalse: [bg suspend].
  Transcript showCr: 'ready'.
  #('typing' 'flood' 'mouse') do: [:name |
    n := 0. t0 := nil.
    [ev := s nextEvent.
     (ev isInteger and: [(Key isMouse: ev) not and: [(Key describe: ev) = 'enter']])] whileFalse: [
      ev isInteger ifTrue: [
        t0 isNil ifTrue: [t0 := Delay millisecondClock. count := 0].
        t1 := Delay millisecondClock.
        n := n + 1]].
    t0 isNil ifTrue: [t0 := t1 := Delay millisecondClock].
    Transcript showCr: name, ': ', n printString, ' events in ', (t1 - t0) printString, ' ms (first to last), background ', (count * 1000 // (t1 - t0 max: 1)) printString, ' loops/s'].
  bg terminate.
  s close
]
