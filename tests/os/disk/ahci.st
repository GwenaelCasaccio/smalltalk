"A second disk driven from Smalltalk (#629): the kernel keeps the controller of its disk (the files
 below), the second controller is left to Smalltalk and driven by AhciDriver, bound at boot and
 supervised. Sectors written and read back across commands (128 sectors a command), bounds and
 malformed writes refused, the cache flushed, the driver killed and started again by its
 supervisor, a sector left for tests/os/run.sh to read in the disk file. Then the two states of
 #771, forced: a command that ends between the driver's looks at the status and at the command
 register, and a driver killed while its controller asserts the line shared with the kernel's disk."

"The driver's registers, the port's status read as 0 once after each command issued, then the
 command waited for: as if it ended just after that look"
Object subclass: LateStatus [
  | regs issued |
  LateStatus class >> on: aMmioRegion [ ^self new setRegs: aMmioRegion ]
  setRegs: r [ regs := r. issued := false ]
  longAt: off put: v [ (off bitAnd: 16r7F) = 16r38 ifTrue: [issued := true]. ^regs longAt: off put: v ]
  longAt: off [
    (issued and: [off >= 256 and: [(off bitAnd: 16r7F) = 16r10]]) ifTrue: [
      issued := false.
      [(regs longAt: off + 16r28) = 0] whileFalse.
      ^0].
    ^regs longAt: off
  ]
]
Eval [
  | d hw f pattern back sup ok restart regs |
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
  restart := [ | old n |
    old := AhciDriver current. n := sup restarts.
    sup process terminate.
    1 to: 300 do: [:i | (sup restarts <= n or: [AhciDriver current == old]) ifTrue: [(Delay forMilliseconds: 10) wait]]].
  restart value.
  Transcript showCr: 'restarted: ' , sup restarts printString , ', a new driver: ' , (AhciDriver current ~~ d) printString.
  ok := (AhciDriver current read: 100 count: 300) = pattern.
  Transcript showCr: 'read again: ' , ok printString.
  d := AhciDriver current.
  regs := d instVarAt: 1.
  d instVarAt: 1 put: (LateStatus on: regs).
  Transcript showCr: 'read, each end seen late: ' , ((d read: 100 count: 300) = pattern) printString.
  Transcript showCr: 'no status left: ' , ((d submit: [:x | x pr: 16r10]) = 0) printString.
  d instVarAt: 1 put: regs.
  "the last command again, its status left set: the controller asserts the line"
  d submit: [:x | x pr: 16r38 put: 1. [(x pr: 16r38) = 0] whileFalse].
  Transcript showCr: 'a status left set: ' , ((d submit: [:x | x pr: 16r10]) ~= 0) printString.
  restart value.
  Transcript showCr: 'restarted: ' , sup restarts printString , ', a new driver: ' , (AhciDriver current ~~ d) printString.
  Transcript showCr: 'read again: ' , ((AhciDriver current read: 100 count: 300) = pattern) printString.
  Transcript showCr: (Fs read: '/kernel-disk.txt')
]
