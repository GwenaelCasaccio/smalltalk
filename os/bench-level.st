"Level-triggered lines measured (#620): run with os/qemu.sh --script os/bench-level.st -- -device
 edu (KVM, no virtual clock; nocache for the column without the native code cache; -smp 4 for the
 I/O APIC). Microseconds per operation, mean and longest: edu's factorial of 5 polled and ended by
 its interrupt, and the interrupt round trip: the device raises its line (register 16r60), the
 driver waits for it, lowers it (16r64) and acknowledges the line (the kernel unmasks it); the
 same with a computing process one priority below the driver; then the acknowledgement alone."
Object subclass: LevelBench [
  LevelBench class >> run: aBlock times: n [
    | total max |
    aBlock value.
    total := 0. max := 0.
    1 to: n do: [:i | | t d |
      t := Delay clock.
      aBlock value.
      d := Delay clock - t.
      total := total + d. max := max max: d].
    ^(total // n) printString , ' us (max ' , max printString , ')'
  ]
]
Eval [
  | hw polled edu line bg count |
  hw := Hardware system.
  polled := EduDevice findIn: hw.
  Transcript showCr: 'factorial polled: ' , (LevelBench run: [polled factorial: 5] times: 200).
  edu := EduDevice withInterruptsIn: hw.
  line := edu line.
  Transcript showCr: 'factorial by interrupt: ' , (LevelBench run: [edu factorial: 5] times: 200).
  Transcript showCr: 'interrupt round trip: ' , (LevelBench run: [edu raiseInterrupt: 16r1000. edu waitInterrupt] times: 200).
  count := 0.
  bg := [[true] whileTrue: [count := count + 1]] forkAt: Processor activePriority - 1.
  Transcript showCr: 'round trip, VM computing: ' , (LevelBench run: [edu raiseInterrupt: 16r1000. edu waitInterrupt] times: 200).
  bg terminate.
  Transcript showCr: 'acknowledge alone: ' , (LevelBench run: [line acknowledge] times: 1000).
  Transcript showCr: 'count alone: ' , (LevelBench run: [line count] times: 1000).
  line release
]
