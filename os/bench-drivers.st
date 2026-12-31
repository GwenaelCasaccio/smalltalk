"Drivers in Smalltalk measured (#617, #618): run with os/qemu.sh --script os/bench-drivers.st
 (KVM, no virtual clock; nocache for the column without the native code cache, irq-lazy for
 interrupts delivered at device calls and waits only). Times in microseconds per operation:
 a port read through IoPorts, a read of the interrupt counts of both PS/2 lines, a drain of the
 controller with nothing waiting; then the interrupt round trip: the controller is told to put a
 byte in its output buffer as if the keyboard sent it (command 16rD2, as QEMU's i8042 and real
 ones do), the driver waits for line 1 and takes the byte; with the VM idle, then with a
 computing process one priority below the driver (the VM never waits). Needs the PS/2
 controller left to Smalltalk (not rustdrv=ps2); with it, only the Rust path's poll is timed."
Object subclass: DriverBench [
  DriverBench class >> us: aBlock times: n [
    | t |
    aBlock value.
    t := Delay clock.
    1 to: n do: [:i | aBlock value].
    ^(Delay clock - t) // n
  ]
  "n round trips: a byte injected, the line's interrupt waited for, the byte taken: the mean
   and the longest in microseconds, the bytes received, and the timeouts"
  DriverBench class >> roundTrips: n on: c [
    | ports lines total max got late |
    ports := c instVarNamed: 'ports'. lines := c instVarNamed: 'lines'.
    total := 0. max := 0. got := 0. late := 0.
    1 to: n do: [:i | | t0 d k |
      t0 := Delay clock.
      c command: 16rD2. c write: (i \\ 100) + 1.
      k := lines waitTimeoutMs: 200.
      k = 0 ifTrue: [late := late + 1].
      c drainKeyboard: [:b | got := got + 1] mouse: [:b | got := got + 1].
      d := Delay clock - t0.
      total := total + d. max := max max: d].
    ^{total // n. max. got. late}
  ]
]
Eval [
  | hw c ports r bg count |
  hw := Hardware system.
  (hw leavesToSmalltalk: 'ps2') ifFalse: [
    Transcript showCr: 'Rust driver: /dev/kbd and /dev/mouse read ', (DriverBench us: [Fs read: '/dev/kbd'. Fs read: '/dev/mouse'] times: 1000) printString, ' us'.
    ^nil].
  c := Ps2Controller current.
  ports := hw ports: 16r60 size: 5.
  Transcript showCr: 'port read ', (DriverBench us: [ports at: 4] times: 1000) printString, ' us'.
  Transcript showCr: 'both lines counted ', (DriverBench us: [(c instVarNamed: 'lines') count] times: 1000) printString, ' us'.
  Transcript showCr: 'empty drain ', (DriverBench us: [c drainKeyboard: [:b | ] mouse: [:b | ]] times: 1000) printString, ' us'.
  r := DriverBench roundTrips: 200 on: c.
  Transcript showCr: 'round trip, VM idle: mean ', r first printString, ' us, max ', (r at: 2) printString, ' us, bytes ', (r at: 3) printString, ', timeouts ', (r at: 4) printString.
  count := 0.
  bg := [[true] whileTrue: [count := count + 1]] forkAt: Processor activePriority - 1.
  r := DriverBench roundTrips: 200 on: c.
  bg terminate.
  Transcript showCr: 'round trip, VM computing: mean ', r first printString, ' us, max ', (r at: 2) printString, ' us, bytes ', (r at: 3) printString, ', timeouts ', (r at: 4) printString
]
