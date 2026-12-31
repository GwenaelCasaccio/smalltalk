"The PCI device manager (#622), with QEMU's edu behind a PCI bridge and a network card: the
 functions as the kernel walked them (behind the bridge too) and who drives them; a driver for
 edu registered and bound by a scan, started in its supervised vat with its device memory and
 its line, computing by interrupt behind the bridge; what /dev/pci refuses (the kernel's card,
 base address registers, a bridge's buses, the raw configuration ports) and allows."
Eval [
  | hw dm requests answers edu nic bridge f |
  hw := Hardware system.
  dm := DeviceManager on: hw.
  Transcript show: dm report.
  requests := SharedQueue new.
  answers := SharedQueue new.
  dm register: ((PciDriver name: 'edu' vendor: 16r1234 device: 16r11E8)
    grant: [:fn :h | fn enableMemoryAndDma. {h memoryOf: fn bar: 0. h irqOf: fn}]
    run: [:objs | | dev |
      dev := (EduDevice on: objs first) interruptsOn: (objs at: 2).
      [true] whileTrue: [answers nextPut: (dev factorial: requests next)]]).
  Transcript showCr: 'started: ' , dm scan size printString.
  Transcript showCr: 'started again: ' , dm scan size printString.
  Transcript show: dm report.
  requests nextPut: 7.
  Transcript showCr: '7 factorial behind the bridge, by interrupt: ' , answers next printString.
  edu := hw pci functions detect: [:x | x vendorId = 16r1234 and: [x deviceId = 16r11E8]].
  nic := hw pci functions detect: [:x | x vendorId = 16r8086 and: [x deviceId = 16r100E]].
  bridge := hw pci functions detect: [:x | x isBridge].
  Transcript showCr: 'edu on bus ' , edu bus printString , ', behind the bridge''s bus ' , bridge secondaryBus printString.
  Transcript showCr: 'its line ' , edu interruptLine printString , ', pin ' , edu interruptPin printString.
  edu config: 16r3C width: 1 put: edu interruptLine.
  Transcript showCr: 'its interrupt line written back: ' , edu interruptLine printString.
  Transcript showCr: 'the card''s command register: ' , ([nic command: 0. 'written'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'the card still on: ' , ((nic command bitAnd: 6) = 6) printString.
  Transcript showCr: 'edu''s BAR 0: ' , ([edu config: 16r10 width: 4 put: 0. 'written'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'the bridge''s buses: ' , ([bridge config: 16r18 width: 4 put: 0. 'written'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'unaligned: ' , ([edu config: 16r3D width: 2] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'no such function: ' , ([hw pciRead: (31 bitShift: 11) width: 4] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'port 16rCF8: ' , ([(hw ports: 16rCF8 size: 8) longAt: 0] on: HardwareError do: [:e | e messageText]).
  dm stop.
  Transcript showCr: 'stopped: ' , ((dm bindings isEmpty) and: [((hw lineState: edu interruptLine) at: 2) ~= 'claimed']) printString
]
