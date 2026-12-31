"Level-triggered and shared interrupt lines (#620), on QEMU's educational PCI device (edu, given
 by tests/os/run.sh): its line found in its configuration space, the end of a factorial and of
 DMA transfers waited for on it; the kernel holds the line at each interrupt until the driver
 acknowledges (no interrupt storm while the device keeps it asserted, another interrupt at once
 if acknowledged before the device is silenced); two drivers holding one line, the line let
 through once both acknowledged; a line that is no kernel device's cannot be asked shared."
Eval [
  | hw f edu line buf part second a b |
  hw := Hardware system.
  f := hw pci functions detect: [:x | x vendorId = 16r1234 and: [x deviceId = 16r11E8]].
  Transcript showCr: 'edu interrupt pin: ' , f interruptPin printString.
  edu := EduDevice withInterruptsIn: hw.
  line := edu line.
  Transcript showCr: 'its line is the configuration space''s: ' , (line number = f interruptLine) printString.
  Transcript showCr: 'level-triggered: ' , line isLevelTriggered printString , ', ' , line state.
  Transcript showCr: '10 factorial by interrupt: ' , (edu factorial: 10) printString , ', line ' , line state.
  Transcript showCr: '12 factorial by interrupt: ' , (edu factorial: 12) printString.
  buf := hw dmaBuffer: 4096.
  buf bytesAt: 0 put: 'DMA ended by an interrupt'.
  edu send: buf count: 25 at: 0.
  part := buf from: 2048 size: 2048.
  edu receive: part count: 25 at: 0.
  Transcript showCr: 'back from the device: ' , (part bytesAt: 0 count: 25) , ', line ' , line state.
  buf release.
  "the line held by the kernel while the device asserts it"
  edu raiseInterrupt: 16r1000.
  Transcript showCr: 'raised: ' , (line waitTimeoutMs: 2000) printString , ' interrupt, line ' , line state.
  Transcript showCr: 'neither silenced nor acknowledged: ' , (line waitTimeoutMs: 300) printString , ' more'.
  line acknowledge.
  Transcript showCr: 'acknowledged, still asserted: ' , (line waitTimeoutMs: 2000) printString , ' more, line ' , line state.
  edu lowerInterrupt: 16r1000.
  line acknowledge.
  Transcript showCr: 'silenced and acknowledged: ' , (line waitTimeoutMs: 300) printString , ' more, line ' , line state.
  "two drivers on one line"
  second := hw irq: line number.
  second count.
  edu raiseInterrupt: 16r1000.
  a := line waitTimeoutMs: 2000.
  b := second count.
  Transcript showCr: 'both holders saw it: ' , a printString , ' ' , b printString.
  edu lowerInterrupt: 16r1000.
  line acknowledge.
  Transcript showCr: 'one acknowledged: line ' , line state.
  second acknowledge.
  Transcript showCr: 'both acknowledged: line ' , line state.
  second release.
  Transcript showCr: 'one released: line ' , line state.
  Transcript showCr: 'after it: ' , (edu factorial: 5) printString.
  line release.
  Transcript showCr: 'released: line ' , line state.
  Transcript showCr: ([hw sharedIrq: 3] on: HardwareError do: [:e | e messageText])
]
