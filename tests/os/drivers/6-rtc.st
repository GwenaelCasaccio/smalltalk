"Drivers in Smalltalk: the CMOS real-time clock (#619). QEMU's clock starts at 2020-02-03
 04:05:06 and follows the machine (tests/os/run.sh gives -rtc base=...,clock=vm); the kernel read
 it at boot and left it to Smalltalk (a second run with rustdrv=rtc: refused). The driver reads
 the date, sets another and reads it back, counts the periodic interrupt; then the same driver
 against a clock simulated in Smalltalk (BCD and binary, 12 and 24 hours, an update in progress)."
Eval [
  | hw clock d sim c n |
  hw := Hardware system.
  Transcript showCr: 'rtc left to Smalltalk: ', (hw leavesToSmalltalk: 'rtc') printString.
  (hw leavesToSmalltalk: 'rtc')
    ifFalse: [
      Transcript showCr: ([((hw ports: 16r70 size: 2) at: 1) printString] on: HardwareError do: [:e | e messageText]).
      Transcript showCr: ([(hw irq: 8) count printString] on: HardwareError do: [:e | e messageText])]
    ifTrue: [
      clock := CmosClock on: hw.
      d := clock date.
      Transcript showCr: 'date: ', (d first: 5) asArray printString.
      clock setDate: #(2031 12 30 23 58 0).
      d := clock date.
      Transcript showCr: 'after setting: ', (d first: 5) asArray printString.
      clock startPeriodic: 6.
      n := 0.
      1 to: 20 do: [:i | n := n + (clock waitTickMs: 1000)].
      clock release.
      Transcript showCr: 'periodic interrupts: ', (n >= 20) printString].
  "simulated"
  sim := SimulatedCmos new.
  sim register: 0 put: 16r59; register: 2 put: 16r07; register: 4 put: 16r23; register: 7 put: 16r31; register: 8 put: 16r12; register: 9 put: 16r99; register: 16r32 put: 16r19.
  c := CmosClock ports: sim irq: sim line.
  Transcript showCr: 'simulated, BCD 24 h: ', c date printString.
  sim register: 16r0B put: 6.
  sim register: 0 put: 59; register: 2 put: 7; register: 4 put: 23; register: 7 put: 31; register: 8 put: 12; register: 9 put: 99; register: 16r32 put: 0.
  Transcript showCr: 'binary 24 h, no century: ', c date printString.
  sim register: 16r0B put: 0.
  sim register: 0 put: 16r59; register: 2 put: 16r07; register: 4 put: 16r91; register: 7 put: 16r31; register: 8 put: 16r12; register: 9 put: 16r99.
  Transcript showCr: 'BCD 12 h, 11 pm: ', c date printString.
  c setDate: #(2024 2 29 12 30 15).
  Transcript showCr: 'set at noon (12 h): hour register ', ((sim register: 4) printString: 16), ', read back ', c date printString.
  c startPeriodic: 15.
  sim tick; tick.
  Transcript showCr: 'ticks: ', (c waitTickMs: 10) printString, ', held until register C: ', (c waitTickMs: 10) printString.
  sim tick.
  Transcript showCr: 'after acknowledging: ', (c waitTickMs: 10) printString.
  c stopPeriodic. sim tick.
  Transcript showCr: 'stopped: ', (c waitTickMs: 10) printString.
  Transcript showCr: ([sim at: 2] on: HardwareError do: [:e | e messageText])
]
