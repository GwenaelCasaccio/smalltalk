"A line shared with a kernel device (#620): with a network card, QEMU gives edu the card's line.
 Claiming it is refused unless the driver asks to share it; then the kernel's handler serves the
 card first and holds the line until the Smalltalk driver acknowledges: edu's factorials end by
 interrupt while the network keeps working (a connection to a closed port of the host is
 refused), and the line goes back to the kernel when released."
Eval [
  | hw f nic line edu r |
  hw := Hardware system.
  f := hw pci functions detect: [:x | x vendorId = 16r1234 and: [x deviceId = 16r11E8]].
  nic := hw pci functions detect: [:x | x vendorId = 16r8086 and: [x deviceId = 16r100E]].
  Transcript showCr: 'edu on the card''s line: ' , (f interruptLine = nic interruptLine) printString.
  Transcript showCr: 'line: ' , ((hw lineState: f interruptLine) at: 2).
  Transcript showCr: ([(hw irq: f interruptLine) count] on: HardwareError do: [:e | e messageText]).
  f enableMemoryAndDma.
  line := hw sharedIrq: f interruptLine.
  edu := (EduDevice on: (hw memoryOf: f bar: 0)) interruptsOn: line.
  Transcript showCr: 'shared:' , (((hw lineState: f interruptLine) copyFrom: 2 to: 4) inject: '' into: [:acc :w | acc , ' ' , w]).
  Transcript showCr: '10 factorial by interrupt: ' , (edu factorial: 10) printString.
  r := [(Socket connectTo: '10.0.2.2' port: 47399) waitConnected. 'connected'] on: Error do: [:e | 'refused'].
  Transcript showCr: 'the card meanwhile: ' , r.
  Transcript showCr: '6 factorial by interrupt: ' , (edu factorial: 6) printString.
  line release.
  Transcript showCr: 'given back: ' , ((hw lineState: f interruptLine) at: 2)
]
