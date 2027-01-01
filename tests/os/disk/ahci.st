"A second disk driven from Smalltalk (#629): the kernel keeps the controller of its disk (the files
 below), the second controller is left to Smalltalk and driven by AhciDriver, bound at boot and
 supervised. Sectors written and read back across commands (128 sectors a command), bounds and
 malformed writes refused, the cache flushed, the driver killed and started again by its
 supervisor, a sector left for tests/os/run.sh to read in the disk file."
Eval [
  | d hw f pattern back sup ok |
  hw := Hardware system.
  Transcript showCr: 'kernel''s controller: ' , ((hw pci functions select: [:x | x classCode = 1 and: [x subclassCode = 6]]) collect: [:x | x owner]) asArray printString.
  Transcript showCr: 'disks: ' , AhciDriver all size printString.
  d := AhciDriver current.
  Transcript showCr: d printString , ', port ' , d port printString.
  Fs write: '/kernel-disk.txt' with: 'the files on the kernel''s disk'.
  Transcript showCr: (Fs read: '/kernel-disk.txt').
  pattern := String new: 300 * 512.
  1 to: pattern size do: [:i | pattern basicAt: i put: (i * 7 + (i // 512)) \\ 256].
  d write: 100 bytes: pattern.
  back := d read: 100 count: 300.
  Transcript showCr: '300 sectors read back: ' , (back = pattern) printString.
  Transcript showCr: 'sector 250: ' , ((d read: 250 count: 1) = (pattern copyFrom: 150 * 512 + 1 to: 151 * 512)) printString.
  Transcript showCr: 'last sector: ' , (d read: d sectors - 1 count: 1) size printString , ' bytes'.
  Transcript showCr: ([d read: d sectors - 1 count: 2. 'read'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([d read: -1 count: 1. 'read'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([d write: 0 bytes: 'not a sector'. 'written'] on: HardwareError do: [:e | e messageText]).
  d write: 7 bytes: ('written by AhciDriver' , (String new: 512 - 21)).
  d flush.
  Transcript showCr: 'commands: ' , (d commands > 10) printString , ', interrupts: ' , (d interrupts > 0) printString.
  f := hw pci functions detect: [:x | x classCode = 1 and: [x subclassCode = 6 and: [x isFree]]].
  sup := DeviceManager system supervisorOf: f.
  sup process terminate.
  1 to: 300 do: [:i | (sup restarts < 1 or: [AhciDriver current == d]) ifTrue: [(Delay forMilliseconds: 10) wait]].
  Transcript showCr: 'restarted: ' , sup restarts printString , ', a new driver: ' , (AhciDriver current ~~ d) printString.
  ok := (AhciDriver current read: 100 count: 300) = pattern.
  Transcript showCr: 'read again: ' , ok printString.
  Transcript showCr: (Fs read: '/kernel-disk.txt')
]
