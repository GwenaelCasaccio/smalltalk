"Drivers in Smalltalk: what a driver without the right capability cannot do. Under an attenuated
 capability (output only), and in a light vat (no ambient authority at all), system calls on
 /dev/port are refused; the IoPorts it was given keep working, only inside their range; the
 kernel's own ports and lines are refused to everyone."
Eval [
  | hw weak com2 vat r |
  hw := Hardware system.
  com2 := hw ports: 16r2F8 size: 8.
  weak := Capability system attenuateTo: #(#output).
  Fs useCapability: weak during: [
    Transcript showCr: 'direct port read: ', (Fs sys: 44 a: '/dev/port' b: '760 1') printString.
    Transcript showCr: 'direct interrupt line: ', (Fs sys: 11 a: '/dev/irq3' b: '') printString.
    Transcript showCr: ([Hardware on: weak. 'given'] on: HardwareError do: [:e | e messageText]).
    com2 at: 7 put: 16r42.
    Transcript showCr: 'its own ports: ', ((com2 at: 7) = 16r42) printString.
    Transcript showCr: ([com2 at: 8] on: HardwareError do: [:e | e messageText]).
    Transcript showCr: ([(com2 from: 4 size: 8) at: 0] on: HardwareError do: [:e | e messageText])].
  vat := Vat light.
  r := (vat run: [{
    Capability system printString.
    (Fs sys: 44 a: '/dev/port' b: '760 1') printString.
    [Hardware system. 'given'] on: HardwareError do: [:e | e messageText].
    (com2 at: 7 put: 16r24; at: 7) printString}]) wait.
  vat stop.
  r do: [:x | Transcript showCr: 'in a light vat: ', x].
  Transcript showCr: ([(hw ports: 16r61 size: 1) at: 0] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([(hw ports: 16r3F8 size: 8) at: 5] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([(hw irq: 4) count] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([(hw irq: 0) count] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([hw ports: 16rFFFF size: 2] on: HardwareError do: [:e | e messageText])
]
