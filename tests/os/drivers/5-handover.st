"Drivers in Smalltalk, the hand-over (#617): the kernel says which devices it drives (rust) and
 which it leaves to Smalltalk (/dev/drivers); a device left to Smalltalk has its ports and lines
 served, one the kernel keeps (rustdrv=ps2, run a second time by tests/os/run.sh) has them
 refused. Then the PS/2 driver against a controller simulated in Smalltalk (#618): its set-up,
 bytes of the keyboard and the mouse told apart, the lines raised, a port outside the controller."
Eval [
  | hw ps2 left dev c keys moves ds |
  hw := Hardware system.
  ds := hw drivers. (ds keys asSortedCollection: [:a :b | a <= b]) do: [:k | Transcript showCr: 'driver ', k, ': ', (ds at: k)].
  left := hw leavesToSmalltalk: 'ps2'.
  Transcript showCr: 'PS/2 left to Smalltalk: ', left printString.
  Transcript showCr: 'its status port: ', ([((hw ports: 16r64 size: 1) at: 0) isInteger printString] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'its lines: ', ([(hw irqs: #(1 12)) count; release. 'claimed'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: '/dev/kbd: ', (Fs exists: '/dev/kbd') printString.
  Transcript showCr: 'the system control port next to it: ', ([(hw ports: 16r61 size: 1) at: 0] on: HardwareError do: [:e | e messageText]).
  ps2 := Ps2Controller current.
  Transcript showCr: 'the machine''s controller: ', (ps2 isNil ifTrue: ['none'] ifFalse: ['set up, mouse ', ps2 hasMouse printString]).
  "the simulated controller"
  dev := SimulatedPs2 new.
  c := Ps2Controller ports: dev lines: dev lines.
  Transcript showCr: 'set up: ', c setUp printString, ', configuration ', (dev config printString: 16), ', mouse streaming ', dev mouseStreaming printString.
  Transcript showCr: 'commands: ', (dev log inject: '' into: [:a :e | a isEmpty ifTrue: [e] ifFalse: [a, ', ', e]]).
  dev type: #(16r1E 16r9E). dev move: #(16r09 16r05 16rFD). dev type: #(16rE0 16r48).
  Transcript showCr: 'interrupts: ', dev lines count printString.
  keys := OrderedCollection new. moves := OrderedCollection new.
  Transcript showCr: 'taken: ', (c drainKeyboard: [:b | keys add: b] mouse: [:b | moves add: b]) printString.
  Transcript showCr: 'keyboard: ', (keys collect: [:b | b printString: 16]) asArray printString, ' mouse: ', (moves collect: [:b | b printString: 16]) asArray printString.
  Transcript showCr: 'counted: ', c keyboardBytes printString, ' ', c mouseBytes printString.
  Transcript showCr: ([dev at: 1] on: HardwareError do: [:e | e messageText])
]
