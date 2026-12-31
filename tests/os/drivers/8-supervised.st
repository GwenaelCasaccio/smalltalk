"Drivers isolated and supervised (#621): the 16550 driver on COM2 in a light vat of its own, given
 only its ports and its line, taking requests from the host. In the vat it cannot reach the
 hardware another way (Hardware system, a direct system call), only its objects' range; a port
 outside its range is an error that ends the driver, which is started again with fresh objects;
 past its restart budget the supervisor gives up and runs its fallback; stopped, its line is
 given back."
Eval [
  | hw requests answers sup ask fallback |
  hw := Hardware system.
  requests := SharedQueue new.
  answers := SharedQueue new.
  sup := DriverSupervisor
    name: 'com2'
    grant: [{hw ports: 16r2F8 size: 8. hw irq: 3}]
    run: [:objs | | uart r |
      uart := Uart16550 ports: objs first irq: (objs at: 2).
      uart open: 115200.
      uart loopback: true.
      [(r := requests next) = 'end'] whileFalse: [
        r = 'echo' ifTrue: [uart send: 'ping'. answers nextPut: (uart receive: 4 timeoutMs: 2000)].
        r = 'hardware' ifTrue: [answers nextPut: ([Hardware system. 'given'] on: HardwareError do: [:e | e messageText])].
        r = 'direct' ifTrue: [answers nextPut: (Fs sys: 44 a: '/dev/port' b: '760 1') printString].
        r = 'outside' ifTrue: [objs first at: 8]]].
  sup maxRestarts: 2 inMs: 60000.
  fallback := false.
  sup fallback: [fallback := true].
  sup start.
  ask := [:r | requests nextPut: r. answers next].
  Transcript showCr: sup printString.
  Transcript showCr: 'in its vat: ' , sup process vat isNil not printString.
  Transcript showCr: 'echo by interrupts: ' , (ask value: 'echo').
  Transcript showCr: 'Hardware system there: ' , (ask value: 'hardware').
  Transcript showCr: 'a direct system call there: ' , (ask value: 'direct').
  Transcript showCr: 'line 3: ' , ((hw lineState: 3) at: 2).
  requests nextPut: 'outside'.
  [sup restarts < 1] whileTrue: [(Delay forMilliseconds: 10) wait].
  Transcript showCr: 'restarted: ' , sup restarts printString , ' after ' , sup history last value.
  Transcript showCr: 'echo again: ' , (ask value: 'echo').
  requests nextPut: 'end'.
  [sup restarts < 2] whileTrue: [(Delay forMilliseconds: 10) wait].
  Transcript showCr: 'ended normally, restarted: ' , sup history last value printString.
  requests nextPut: 'outside'.
  [sup gaveUp] whileFalse: [(Delay forMilliseconds: 10) wait].
  Transcript showCr: 'gave up after ' , sup history size printString , ' ends, fallback run: ' , fallback printString.
  Transcript showCr: sup printString , ', line 3: ' , ((hw lineState: 3) at: 2).
  sup := DriverSupervisor name: 'com2' grant: [{hw ports: 16r2F8 size: 8. hw irq: 3}] run: [:objs | (objs at: 2) count. (Delay forSeconds: 100) wait].
  sup start.
  [((hw lineState: 3) at: 2) = 'claimed'] whileFalse: [(Delay forMilliseconds: 10) wait].
  sup stop.
  Transcript showCr: 'stopped: ' , sup printString , ', line 3: ' , ((hw lineState: 3) at: 2)
]
