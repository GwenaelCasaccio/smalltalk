"Drivers written in Smalltalk on the bare-metal system (epic #81, step 6). The kernel gives the
 hardware as device files (os/kernel/src/hw.rs):
   /dev/port     I/O ports: READ_AT 'port width' reads one port (1, 2 or 4 bytes, little-endian),
                 WRITE_AT 'port bytes' writes one; the kernel's own ports are refused
   /dev/irqN     an interrupt line: each read claims it and answers the interrupts since the
                 last read; each interrupt is a VM event tagged iN (Job addWaiter:key:), delivered
                 outside the handler, never during a primitive; writing 'release' gives it back;
                 a level-triggered line is masked at each interrupt until 'ack' is written (#620);
                 'level' asks for that on any line, 'share' (before the first read) lets a driver
                 hold the line of a kernel device
   /dev/irqs     the lines, 'N STATE TRIGGER' each (kernel, free, claimed, held; edge, level)
   /dev/pci      the PCI configuration space (#622): a read lists the functions; READ_AT 'address
                 width' reads a register, WRITE_AT 'address bytes' writes one of a free
                 function (command, status, interrupt line, capabilities); ports 16rCF8-16rCFF
                 are the kernel's
   /dev/mem      the memory-mapped registers of PCI devices: READ_AT 'address width' (1, 2, 4 or
                 8 bytes, aligned), WRITE_AT 'address bytes', only inside the memory BARs of the
                 devices the kernel does not drive; a read lists them ('base size' lines)
   /dev/dma      writing a size makes a DMA buffer /dev/dmaK (K the status): reading it gives
                 'address size', READ_AT and WRITE_AT reach its bytes, writing 'release' frees it
   /dev/drivers  the devices a kernel driver can leave to Smalltalk, 'NAME rust' or 'NAME
                 smalltalk' a line (kernel word rustdrv=NAME keeps the Rust driver)
 Here they become capabilities in the object sense: Hardware holds a capability that allows
 system calls and hands out narrow objects, an IoPorts for a range of ports, an InterruptLine
 for one line, a PciBus for the configuration ports, a MmioRegion for registers in a device's
 memory, a DmaBuffer for memory a device reads and writes by DMA. A driver receives only those: its own
 system calls can be refused (Fs useCapability:during: with an attenuated capability, or a light
 vat, where Capability system is nil), the objects it holds still work, and only within their
 range. Each driver also runs against simulated devices (SimulatedUart, SimulatedInterruptLine),
 which answer the same protocol."

Error subclass: HardwareError [ ]

"The root of hardware access: the only holder of a capability allowing system calls"
Object subclass: Hardware [
  | cap |
  "the hardware of the machine, reached under aCapability (it must allow system calls)"
  Hardware class >> on: aCapability [
    (aCapability notNil and: [aCapability allows: #system])
      ifFalse: [^HardwareError signal: 'hardware access needs a capability that allows system calls'].
    ^self new setCap: aCapability
  ]
  Hardware class >> system [ ^self on: Capability system ]
  setCap: aCapability [ cap := aCapability ]
  "a system call on a device file (absolute path) under the held capability, whatever the
   capability of the calling process: the status"
  sys: op a: a b: b [ ^Fs primSys: op a: a b: b cap: cap ]
  "the same, answering the bytes; HardwareError if refused"
  read: op a: a b: b [
    | st |
    st := Fs primSys: op a: a b: b cap: cap.
    st < 0 ifTrue: [^HardwareError signal: a , ': ' , ((st = -2 and: [a = '/dev/pci']) ifTrue: ['no such function'] ifFalse: [self errorText: st])].
    ^Fs primFetch
  ]
  "ports base to base + n - 1"
  ports: base size: n [
    ((base between: 0 and: 16rFFFF) and: [n between: 1 and: 16r10000 - base])
      ifFalse: [^HardwareError signal: 'no such ports'].
    ^IoPorts new setHardware: self base: base size: n
  ]
  irq: n [
    (n between: 0 and: 15) ifFalse: [^HardwareError signal: 'no such interrupt line'].
    ^InterruptLine new setHardware: self number: n
  ]
  "the PCI configuration space, through /dev/pci (#622)"
  pci [ ^PciBus on: self ]
  "a configuration register (address: bus << 16 | device << 11 | function << 8 | register) of
   1, 2 or 4 bytes"
  pciRead: address width: w [
    | b v |
    b := self read: 44 a: '/dev/pci' b: address printString , ' ' , w printString.
    v := 0.
    b size to: 1 by: -1 do: [:i | v := (v bitShift: 8) + (b at: i) value].
    ^v
  ]
  pciWrite: address width: w value: v [
    | st |
    st := self sys: 96 a: '/dev/pci' b: address printString , ' ' , (self bytesOf: v width: w).
    st < 0 ifTrue: [^HardwareError signal: 'PCI register ' , (address printString: 16) , ': ' , (self errorText: st)].
    ^v
  ]
  "one port of width 1, 2 or 4 bytes"
  inPort: p width: w [
    | b v |
    b := self read: 44 a: '/dev/port' b: p printString , ' ' , w printString.
    v := 0.
    b size to: 1 by: -1 do: [:i | v := (v bitShift: 8) + (b at: i) value].
    ^v
  ]
  outPort: p width: w value: v [
    | s st |
    s := String new: w.
    1 to: w do: [:i | s at: i put: (Character value: ((v bitShift: 8 - (8 * i)) bitAnd: 255))].
    st := self sys: 96 a: '/dev/port' b: p printString , ' ' , s.
    st < 0 ifTrue: [^HardwareError signal: 'port ' , p printString , ': ' , (self errorText: st)].
    ^v
  ]
  errorText: st [
    st = -1 ifTrue: [^'refused by the kernel'].
    st = -2 ifTrue: [^'no such buffer'].
    st = -28 ifTrue: [^'no room for more DMA buffers'].
    st = -22 ifTrue: [^'invalid access'].
    ^'error ' , st negated printString
  ]
  interruptsOf: n [ ^(self read: 11 a: '/dev/irq' , n printString b: '') asInteger ]
  "the memory windows of the devices left to Smalltalk: an Array of MmioRegion"
  memoryWindows [
    ^((self read: 11 a: '/dev/mem' b: '') splitLines reject: [:l | l isEmpty]) asArray collect: [:l | | f |
      f := l substrings.
      MmioRegion new setHardware: self base: f first asInteger size: (f at: 2) asInteger writable: true]
  ]
  "the window of BAR i of aPciFunction (HardwareError if the kernel does not leave it)"
  memoryOf: aPciFunction bar: i [
    | base |
    base := aPciFunction memoryBar: i.
    ^self memoryWindows detect: [:r | r base = base] ifNone: [HardwareError signal: 'no such device memory']
  ]
  "a register of 1, 2, 4 or 8 bytes in device memory"
  inMemory: a width: w [
    | b v |
    b := self read: 44 a: '/dev/mem' b: a printString , ' ' , w printString.
    v := 0.
    b size to: 1 by: -1 do: [:i | v := (v bitShift: 8) + (b at: i) value].
    ^v
  ]
  outMemory: a width: w value: v [
    | st |
    st := self sys: 96 a: '/dev/mem' b: a printString , ' ' , (self bytesOf: v width: w).
    st < 0 ifTrue: [^HardwareError signal: 'device memory ' , (a printString: 16) , ': ' , (self errorText: st)].
    ^v
  ]
  "the same with the request made once (MmioRegister): 'address width' to read, 'address ' to
   which the value's bytes are appended to write"
  inMemoryRequest: req [
    | b v |
    b := self read: 44 a: '/dev/mem' b: req.
    v := 0.
    b size to: 1 by: -1 do: [:i | v := (v bitShift: 8) + (b basicAt: i)].
    ^v
  ]
  outMemoryRequest: prefix width: w value: v [
    | st |
    st := self sys: 96 a: '/dev/mem' b: prefix , (self bytesOf: v width: w).
    st < 0 ifTrue: [^HardwareError signal: 'device memory ' , prefix , ': ' , (self errorText: st)].
    ^v
  ]
  bytesOf: v width: w [
    | s x |
    s := String new: w.
    x := v.
    1 to: w do: [:i | s basicAt: i put: (x bitAnd: 255). x := x bitShift: -8].
    ^s
  ]
  "a zeroed buffer of n bytes (1 byte to 1 MiB) for a device's DMA"
  dmaBuffer: n [
    | st f |
    (n isInteger and: [n between: 1 and: 16r100000]) ifFalse: [^HardwareError signal: 'a DMA buffer holds 1 byte to 1 MiB'].
    st := self sys: 12 a: '/dev/dma' b: n printString.
    st < 0 ifTrue: [^HardwareError signal: '/dev/dma: ' , (self errorText: st)].
    f := (self read: 11 a: '/dev/dma' , st printString b: '') substrings.
    ^DmaBuffer new setHardware: self number: st address: f first asInteger offset: 0 size: n writable: true
  ]
  dmaRead: k at: pos count: n [ ^self read: 44 a: '/dev/dma' , k printString b: pos printString , ' ' , n printString ]
  dmaWrite: k at: pos bytes: aString [
    | st |
    st := self sys: 96 a: '/dev/dma' , k printString b: pos printString , ' ' , aString.
    st < 0 ifTrue: [^HardwareError signal: 'DMA buffer: ' , (self errorText: st)].
    ^aString
  ]
  "the same on the buffer's file (path made once) with the request made by the caller"
  dmaRead: path request: req [ ^self read: 44 a: path b: req ]
  dmaWrite: path request: req [
    | st |
    st := self sys: 96 a: path b: req.
    st < 0 ifTrue: [^HardwareError signal: 'DMA buffer: ' , (self errorText: st)].
    ^st
  ]
  dmaRelease: k [ self sys: 12 a: '/dev/dma' , k printString b: 'release' ]
  releaseLine: n [ self sys: 12 a: '/dev/irq' , n printString b: 'release' ]
  acknowledgeLine: n [ self sys: 12 a: '/dev/irq' , n printString b: 'ack' ]
  "the lines as the kernel sees them: an Array of #(number state trigger) per line, state
   'kernel', 'free', 'claimed' or 'held' (masked until acknowledged), 'shared' after it for a
   kernel device's line held by Smalltalk too, trigger 'edge' or 'level'"
  lineStates [ ^((self read: 11 a: '/dev/irqs' b: '') splitLines reject: [:l | l isEmpty]) asArray collect: [:l | l substrings] ]
  lineState: n [ ^(self lineStates detect: [:f | f first asInteger = n]) asArray ]
  "line n of a kernel device (its disk's or network card's), shared with a Smalltalk driver:
   the kernel's handlers run first, then the line is held until the Smalltalk driver
   acknowledges, so the kernel's device waits for it meanwhile (#620)"
  sharedIrq: n [
    | st |
    (n between: 0 and: 15) ifFalse: [^HardwareError signal: 'no such interrupt line'].
    st := self sys: 12 a: '/dev/irq' , n printString b: 'share'.
    st < 0 ifTrue: [^HardwareError signal: 'line ' , n printString , ' is not a kernel device''s'].
    ^self irq: n
  ]
  "the interrupt line of aPciFunction (the one the firmware wrote in its configuration space;
   the I/O APIC's routing follows the MADT's overrides); nil if it has none"
  irqOf: aPciFunction [
    | n |
    aPciFunction interruptPin = 0 ifTrue: [^nil].
    n := aPciFunction interruptLine.
    (n between: 0 and: 15) ifFalse: [^nil].
    ^self irq: n
  ]
  "the devices a kernel driver can leave to Smalltalk: name -> #rust (the kernel drives it,
   rustdrv=NAME) or #smalltalk (its ports and lines are served to Smalltalk drivers)"
  drivers [
    | d |
    d := Dictionary new.
    ((self read: 11 a: '/dev/drivers' b: '') splitLines reject: [:l | l isEmpty]) do: [:l | | f |
      f := l substrings.
      d at: f first put: (f at: 2) asSymbol].
    ^d
  ]
  "whether the kernel leaves device aName ('ps2'...) to a driver in Smalltalk"
  leavesToSmalltalk: aName [ ^((self drivers at: aName ifAbsent: [#rust]) == #smalltalk) ]
  "several lines waited for by one process"
  irqs: numbers [ ^InterruptSet withAll: (numbers collect: [:n | self irq: n]) ]
  printOn: aStream [ aStream nextPutAll: 'a Hardware' ]
]

"A range of I/O ports: offsets 0 to size - 1, nothing else"
Object subclass: IoPorts [
  | hw base size |
  setHardware: h base: b size: n [ hw := h. base := b. size := n ]
  base [ ^base ]
  size [ ^size ]
  check: offset width: w [
    (offset isInteger and: [offset >= 0 and: [offset + w <= size]])
      ifFalse: [^HardwareError signal: 'port ' , offset printString , ' outside the range ' , self rangeString]
  ]
  rangeString [ ^(base printString: 16) , '-' , (base + size - 1 printString: 16) ]
  at: offset [ self check: offset width: 1. ^hw inPort: base + offset width: 1 ]
  at: offset put: aByte [ self check: offset width: 1. ^hw outPort: base + offset width: 1 value: aByte ]
  wordAt: offset [ self check: offset width: 2. ^hw inPort: base + offset width: 2 ]
  wordAt: offset put: v [ self check: offset width: 2. ^hw outPort: base + offset width: 2 value: v ]
  longAt: offset [ self check: offset width: 4. ^hw inPort: base + offset width: 4 ]
  longAt: offset put: v [ self check: offset width: 4. ^hw outPort: base + offset width: 4 value: v ]
  "a narrower range inside this one"
  from: offset size: n [
    self check: offset width: n.
    ^IoPorts new setHardware: hw base: base + offset size: n
  ]
  printOn: aStream [ aStream nextPutAll: 'IoPorts '; nextPutAll: self rangeString ]
]

"Registers in a device's memory (a PCI memory BAR): offsets 0 to size - 1, each register aligned
 on its width. Attenuable: a narrower range (from:size:), a view that only reads (readOnly)"
Object subclass: MmioRegion [
  | hw base size writable |
  setHardware: h base: b size: n writable: w [ hw := h. base := b. size := n. writable := w ]
  base [ ^base ]
  size [ ^size ]
  isWritable [ ^writable ]
  check: offset width: w [
    (offset isInteger and: [offset >= 0 and: [offset + w <= size and: [offset \\ w = 0]]])
      ifFalse: [^HardwareError signal: 'register ' , offset printString , ' outside the region of ' , size printString , ' bytes' , ((offset isInteger and: [offset \\ w ~= 0]) ifTrue: [' (unaligned)'] ifFalse: [''])]
  ]
  checkWrite [ writable ifFalse: [^HardwareError signal: 'read-only device memory'] ]
  rangeString [ ^(base printString: 16) , '+' , (size printString: 16) ]
  read: offset width: w [ self check: offset width: w. ^hw inMemory: base + offset width: w ]
  write: offset width: w value: v [ self checkWrite. self check: offset width: w. ^hw outMemory: base + offset width: w value: v ]
  at: offset [ ^self read: offset width: 1 ]
  at: offset put: v [ ^self write: offset width: 1 value: v ]
  wordAt: offset [ ^self read: offset width: 2 ]
  wordAt: offset put: v [ ^self write: offset width: 2 value: v ]
  longAt: offset [ ^self read: offset width: 4 ]
  longAt: offset put: v [ ^self write: offset width: 4 value: v ]
  quadAt: offset [ ^self read: offset width: 8 ]
  quadAt: offset put: v [ ^self write: offset width: 8 value: v ]
  "a narrower region inside this one"
  from: offset size: n [
    (offset isInteger and: [n isInteger and: [offset >= 0 and: [n >= 1 and: [offset + n <= size]]]])
      ifFalse: [^HardwareError signal: 'outside the region of ' , size printString , ' bytes'].
    ^MmioRegion new setHardware: hw base: base + offset size: n writable: writable
  ]
  readOnly [ ^MmioRegion new setHardware: hw base: base size: size writable: false ]
  "one register as an object (#631): checked once, its requests to the kernel made once, so a
   driver's hot path pays a device call and no more (about a third of longAt:'s cost)"
  register: offset width: w [
    self check: offset width: w.
    ^MmioRegister new setRegion: self hardware: hw address: base + offset width: w writable: writable
  ]
  printOn: aStream [ aStream nextPutAll: 'MmioRegion '; nextPutAll: self rangeString; nextPutAll: (writable ifTrue: [''] ifFalse: [' read-only']) ]
]

"A register of a MmioRegion (register:width:), its bounds checked when it was made"
Object subclass: MmioRegister [
  | region hw width writable readReq writePrefix |
  setRegion: r hardware: h address: a width: w writable: wr [
    region := r. hw := h. width := w. writable := wr.
    readReq := a printString , ' ' , w printString.
    writePrefix := a printString , ' '
  ]
  width [ ^width ]
  value [ ^hw inMemoryRequest: readReq ]
  value: v [
    writable ifFalse: [^HardwareError signal: 'read-only device memory'].
    ^hw outMemoryRequest: writePrefix width: width value: v
  ]
  printOn: aStream [ aStream nextPutAll: 'MmioRegister '; nextPutAll: writePrefix; print: width ]
]

"Memory for a device's DMA: bytes 0 to size - 1 of a kernel buffer, and the physical address a
 device is given (deviceAddress). Attenuable like MmioRegion; release frees the kernel buffer
 (stop the device first: it would write freed memory)"
Object subclass: DmaBuffer [
  | hw number address offset size writable path lastRead lastReq |
  setHardware: h number: k address: a offset: o size: n writable: w [
    hw := h. number := k. address := a. offset := o. size := n. writable := w
  ]
  size [ ^size ]
  isWritable [ ^writable ]
  "the address the device reads and writes"
  deviceAddress [ ^address + offset ]
  "its kernel file (/dev/dmaK) and where it starts there, for the packet file's copies"
  fileNumber [ ^number ]
  fileOffset [ ^offset ]
  check: pos count: n [
    (pos isInteger and: [n isInteger and: [pos >= 0 and: [n >= 0 and: [pos + n <= size]]]])
      ifFalse: [^HardwareError signal: 'bytes ' , pos printString , '+' , n printString , ' outside the buffer of ' , size printString]
  ]
  path [ path isNil ifTrue: [path := '/dev/dma' , number printString]. ^path ]
  "n bytes from pos (a String of bytes); the request of the last place read is kept (a driver
   reads its whole ring at each pass)"
  bytesAt: pos count: n [
    (lastRead notNil and: [lastRead = (pos * 16r200000 + n)]) ifFalse: [
      self check: pos count: n.
      lastReq := (offset + pos) printString , ' ' , n printString.
      lastRead := pos * 16r200000 + n].
    ^hw dmaRead: self path request: lastReq
  ]
  bytesAt: pos put: aString [
    writable ifFalse: [^HardwareError signal: 'read-only DMA buffer'].
    self check: pos count: aString size.
    hw dmaWrite: self path request: (offset + pos) printString , ' ' , aString.
    ^aString
  ]
  at: pos [ ^(self bytesAt: pos count: 1) first value ]
  at: pos put: aByte [ self bytesAt: pos put: (String with: (Character value: aByte)). ^aByte ]
  longAt: pos [ | b v | b := self bytesAt: pos count: 4. v := 0. 4 to: 1 by: -1 do: [:i | v := (v bitShift: 8) + (b at: i) value]. ^v ]
  longAt: pos put: v [ self bytesAt: pos put: (hw bytesOf: v width: 4). ^v ]
  from: pos size: n [
    (n >= 1) ifFalse: [^HardwareError signal: 'an empty part'].
    self check: pos count: n.
    ^DmaBuffer new setHardware: hw number: number address: address offset: offset + pos size: n writable: writable
  ]
  readOnly [ ^DmaBuffer new setHardware: hw number: number address: address offset: offset size: size writable: false ]
  release [ hw dmaRelease: number ]
  printOn: aStream [
    aStream nextPutAll: 'DmaBuffer of '; print: size; nextPutAll: ' bytes'; nextPutAll: (writable ifTrue: [''] ifFalse: [' read-only'])
  ]
]

"An interrupt line: its interrupts wake the processes that wait for it. A level-triggered line
 (a PCI device's, #620) is masked by the kernel at each interrupt, since the device keeps it
 asserted until its driver silences it; the driver then acknowledges (acknowledge) and the line
 is let through again. On an edge-triggered line acknowledge does nothing, so a driver can always
 call it. Several drivers may hold one line (PCI lines are shared): each holder sees every
 interrupt of the line (each checks its own device, as shared handlers do), and the line is let
 through again once every holder that saw an interrupt acknowledged it."
Object subclass: InterruptLine [
  | hw number key sem pending owed single |
  Holders := nil.
  Guard := nil.
  InterruptLine class >> sharedVariables [ ^#(#Holders #Guard) ]
  "line number -> the InterruptLines that hold it"
  InterruptLine class >> holders [ Holders isNil ifTrue: [Holders := Dictionary new]. ^Holders ]
  InterruptLine class >> guard [ Guard isNil ifTrue: [Guard := Semaphore forMutualExclusion]. ^Guard ]
  setHardware: h number: n [
    hw := h. number := n. key := 'i' , n printString. sem := Semaphore new. pending := 0. owed := false
  ]
  number [ ^number ]
  waitKey [ ^key ]
  wake [ sem signal ]
  "the holders of this line (this one included)"
  sharers [ ^self class holders at: number ifAbsent: [#()] ]
  addPending: k [ pending := pending + k. owed := true ]
  isOwed [ ^owed ]
  "claims the line (HardwareError if the kernel refuses it); the interrupts since the last call
   (every holder of the line sees them)"
  count [
    | k |
    "the line's only holder (#631, the drivers' hot path): no lock. A holder that joins meanwhile
     clears single first, so interrupts read after that are shared with it below"
    single == true ifTrue: [
      k := hw interruptsOf: number.
      single == true ifTrue: [k > 0 ifTrue: [owed := true]. k := k + pending. pending := 0. ^k].
      ^self class guard critical: [
        k > 0 ifTrue: [self sharers do: [:l | l addPending: k]].
        k := pending. pending := 0. k]].
    ^self class guard critical: [ | holders |
      k := hw interruptsOf: number.
      (self sharers includes: self) ifFalse: [
        holders := self class holders at: number ifAbsentPut: [OrderedCollection new].
        holders add: self.
        self class noteSingle: holders].
      k > 0 ifTrue: [self sharers do: [:l | l addPending: k]].
      k := pending.
      pending := 0.
      k]
  ]
  single: aBoolean [ single := aBoolean ]
  "under the guard: whether each holder of a line is its only one"
  InterruptLine class >> noteSingle: holders [ holders do: [:l | l single: holders size = 1] ]
  "the device is silenced: the line, held by the kernel since its last interrupt if it is
   level-triggered, is let through again once every holder acknowledged"
  acknowledge [
    single == true ifTrue: [owed := false. ^hw acknowledgeLine: number].
    self class guard critical: [
      owed := false.
      (self sharers allSatisfy: [:l | l isOwed not]) ifTrue: [hw acknowledgeLine: number]]
  ]
  "whether the kernel holds the line at each interrupt until acknowledged"
  isLevelTriggered [ ^(hw lineState: number) last = 'level' ]
  "#free, #claimed, #held (masked by the kernel until acknowledged) or #kernel"
  state [ ^(hw lineState: number) at: 2 ]
  "waits for at least one interrupt (counted since the last count or wait): their number, 0 after
   ms milliseconds without any"
  waitTimeoutMs: ms [
    | end n |
    end := Delay millisecondClock + ms.
    [sem setSignals: 0. Job addWaiter: self key: key. (n := self count) > 0 or: [Delay millisecondClock >= end]]
      whileFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    Job removeWaiter: self key: key.
    ^n
  ]
  "gives the line up: the kernel takes it back once no holder is left"
  release [
    self class guard critical: [ | rest |
      rest := self sharers reject: [:l | l == self].
      single := false.
      rest isEmpty
        ifTrue: [self class holders removeKey: number ifAbsent: [nil]. hw releaseLine: number]
        ifFalse: [
          self class holders at: number put: rest asOrderedCollection.
          self class noteSingle: rest.
          (owed and: [rest allSatisfy: [:l | l isOwed not]]) ifTrue: [hw acknowledgeLine: number]].
      owed := false]
  ]
  printOn: aStream [ aStream nextPutAll: 'InterruptLine '; print: number ]
]

"Several interrupt lines waited for by one process (a controller with two lines, like PS/2's
 keyboard 1 and mouse 12): woken by any of them"
Object subclass: InterruptSet [
  | lines sem keys |
  InterruptSet class >> withAll: aCollection [ ^self new setLines: aCollection asArray ]
  setLines: anArray [ lines := anArray. sem := Semaphore new ]
  lines [ ^lines ]
  wake [ sem signal ]
  "claims the lines; the interrupts of all of them since the last call"
  count [ | n | n := 0. lines do: [:l | n := n + l count]. ^n ]
  "waits for at least one interrupt of any line: their number, 0 after ms milliseconds without"
  waitTimeoutMs: ms [
    | end n |
    keys isNil ifTrue: [keys := ((lines collect: [:l | l waitKey]) reject: [:k | k isNil]) asArray].
    "simulated lines only: nothing wakes a waiter"
    keys isEmpty ifTrue: [n := self count. n = 0 ifTrue: [(Delay forMilliseconds: ms) wait]. ^n].
    end := Delay millisecondClock + ms.
    [sem setSignals: 0.
     keys do: [:k | Job addWaiter: self key: k].
     (n := self count) > 0 or: [Delay millisecondClock >= end]]
      whileFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    keys do: [:k | Job removeWaiter: self key: k].
    ^n
  ]
  acknowledge [ lines do: [:l | l acknowledge] ]
  release [ lines do: [:l | l release] ]
  printOn: aStream [ aStream nextPutAll: 'InterruptSet '; print: (lines collect: [:l | l number]) ]
]

"The PCI configuration space, through the kernel's /dev/pci (#622): the functions as the kernel
 found them (bus 0 and behind bridges, each with its owner: kernel, bridge or free); any register
 read, only some written (command and status, the interrupt line, capabilities from 16r40) and
 only on free functions: the kernel's disk controller, network card and display, and bridges,
 cannot be changed from Smalltalk"
Object subclass: PciBus [
  | hw |
  PciBus class >> on: aHardware [ ^self new setHardware: aHardware ]
  setHardware: h [ hw := h ]
  address: bus device: dev function: fn register: reg [ ^(((bus bitShift: 16) bitOr: (dev bitShift: 11)) bitOr: (fn bitShift: 8)) bitOr: reg ]
  configAt: bus device: dev function: fn register: reg width: w [
    ^hw pciRead: (self address: bus device: dev function: fn register: reg) width: w
  ]
  configAt: bus device: dev function: fn register: reg width: w put: v [
    ^hw pciWrite: (self address: bus device: dev function: fn register: reg) width: w value: v
  ]
  configAt: bus device: dev function: fn register: reg [ ^self configAt: bus device: dev function: fn register: (reg bitAnd: 16rFC) width: 4 ]
  configAt: bus device: dev function: fn register: reg put: v [ ^self configAt: bus device: dev function: fn register: (reg bitAnd: 16rFC) width: 4 put: v ]
  "every function present: PciFunctions (the kernel's walk: bus 0, then behind each bridge)"
  functions [
    ^((hw read: 11 a: '/dev/pci' b: '') splitLines reject: [:l | l isEmpty]) asArray collect: [:l | | f loc |
      f := l substrings.
      loc := String new: f first size.
      1 to: loc size do: [:i | | c | c := f first at: i. loc at: i put: ((c = $: or: [c = $.]) ifTrue: [$ ] ifFalse: [c])].
      loc := loc substrings collect: [:x | Integer readFrom: x radix: 16].
      PciFunction new setBus: self bus: loc first device: (loc at: 2) function: (loc at: 3) owner: (f at: 4) asSymbol]
  ]
]

Object subclass: PciFunction [
  | pci bus device function owner |
  setBus: p bus: b device: d function: f owner: o [ pci := p. bus := b. device := d. function := f. owner := o ]
  bus [ ^bus ]
  device [ ^device ]
  function [ ^function ]
  "#kernel (a device the kernel drives), #bridge (host, ISA or PCI bridge) or #free; the
   registers of the first two cannot be written"
  owner [ ^owner ]
  isFree [ ^owner == #free ]
  config: reg [ ^pci configAt: bus device: device function: function register: reg ]
  config: reg width: w [ ^pci configAt: bus device: device function: function register: reg width: w ]
  config: reg width: w put: v [ ^pci configAt: bus device: device function: function register: reg width: w put: v ]
  vendorId [ ^(self config: 0) bitAnd: 16rFFFF ]
  deviceId [ ^(self config: 0) bitShift: -16 ]
  classCode [ ^(self config: 8) bitShift: -24 ]
  subclassCode [ ^((self config: 8) bitShift: -16) bitAnd: 255 ]
  progIf [ ^((self config: 8) bitShift: -8) bitAnd: 255 ]
  isBridge [ ^self classCode = 6 and: [self subclassCode = 4] ]
  secondaryBus [ ^((self config: 16r18) bitShift: -8) bitAnd: 255 ]
  bar: i [ ^self config: 16r10 + (4 * i) ]
  "the address of memory BAR i (64-bit BARs read with the next one), nil for an I/O BAR"
  memoryBar: i [
    | b |
    b := self bar: i.
    (b bitAnd: 1) = 1 ifTrue: [^nil].
    ((b bitShift: -1) bitAnd: 3) = 2 ifTrue: [^(b bitAnd: 16rFFFFFFF0) + ((self bar: i + 1) bitShift: 32)].
    ^b bitAnd: 16rFFFFFFF0
  ]
  command [ ^self config: 4 width: 2 ]
  command: v [ ^self config: 4 width: 2 put: v ]
  "memory decoding and bus mastering (DMA) on"
  enableMemoryAndDma [ self command: (self command bitOr: 6) ]
  interruptLine [ ^(self config: 16r3C) bitAnd: 255 ]
  "1 to 4 for INTA# to INTD#, 0 when the function has no interrupt"
  interruptPin [ ^((self config: 16r3C) bitShift: -8) bitAnd: 255 ]
  hex: n digits: k [ | s | s := n printString: 16. ^(String new: (k - s size max: 0) withAll: $0) , s ]
  printOn: aStream [
    aStream
      nextPutAll: (self hex: bus digits: 2); nextPut: $:; nextPutAll: (self hex: device digits: 2); nextPut: $.;
      print: function; space;
      nextPutAll: (self hex: self vendorId digits: 4); nextPut: $:; nextPutAll: (self hex: self deviceId digits: 4);
      nextPutAll: ' class '; nextPutAll: (self hex: self classCode digits: 2); nextPutAll: (self hex: self subclassCode digits: 2)
  ]
]

"A PCI driver as the device manager binds it (#622): a name, which functions it drives (vendor and
 device, or class and subclass, or any test), and how it runs: grant: makes its narrow objects
 from the function and the hardware, run: is its loop (in a supervised light vat:
 DriverSupervisor)"
Object subclass: PciDriver [
  | name match grant body cleanup priority hot |
  PciDriver class >> name: aString vendor: v device: d [ ^self new setName: aString match: [:f | f vendorId = v and: [f deviceId = d]] ]
  PciDriver class >> name: aString class: c subclass: sc [ ^self new setName: aString match: [:f | f classCode = c and: [f subclassCode = sc]] ]
  PciDriver class >> name: aString match: aBlock [ ^self new setName: aString match: aBlock ]
  setName: aString match: aBlock [ name := aString. match := aBlock ]
  name [ ^name ]
  matches: aPciFunction [ ^match value: aPciFunction ]
  "grant: [:function :hardware | the driver's objects], run: [:objects | its loop]"
  grant: g run: r [ grant := g. body := r ]
  "the same, cleanup: [:objects | …] when the driver ends (a device doing DMA is stopped before
   its buffers are released)"
  grant: g run: r cleanup: c [ grant := g. body := r. cleanup := c ]
  "the driver's process priority (the supervisor's default otherwise)"
  priority: n [ priority := n ]
  "methods of its hot path (#631), translated by the method JIT when the driver is bound
   instead of after thousands of interrupts (Optimizer translateSoon:, root only)"
  hotMethods: aCollection [ hot := aCollection ]
  supervisorFor: aPciFunction on: aHardware [
    | sup |
    hot isNil ifFalse: [Optimizer translateSoon: hot].
    sup := DriverSupervisor
      name: name , ' ' , (aPciFunction hex: aPciFunction bus digits: 2) , ':' , (aPciFunction hex: aPciFunction device digits: 2) , '.' , aPciFunction function printString
      grant: [grant value: aPciFunction value: aHardware]
      run: body.
    cleanup isNil ifFalse: [sup cleanup: cleanup].
    priority isNil ifFalse: [sup priority: priority].
    ^sup
  ]
]

"Where PCI drivers bind (#622): the drivers are registered, scan matches each free function with
 the first driver that drives it and starts it, supervised, with the objects its grant: block
 makes. The kernel's functions and bridges are never offered. report says which driver has which
 function."
Object subclass: DeviceManager [
  | hw drivers bindings |
  System := nil.
  DeviceManager class >> sharedVariables [ ^#(#System) ]
  DeviceManager class >> on: aHardware [ ^self new setHardware: aHardware ]
  "the machine's manager: the drivers the system starts at boot (BareMetalPlatform startDrivers)"
  DeviceManager class >> system [ System isNil ifTrue: [System := self on: Hardware system]. ^System ]
  setHardware: h [ hw := h. drivers := OrderedCollection new. bindings := OrderedCollection new ]
  register: aPciDriver [ drivers add: aPciDriver ]
  "function -> supervisor, for the functions bound"
  bindings [ ^bindings copy ]
  supervisorOf: aPciFunction [
    ^(bindings detect: [:a | a key bus = aPciFunction bus and: [a key device = aPciFunction device and: [a key function = aPciFunction function]]] ifNone: [^nil]) value
  ]
  isBound: f [ ^(self supervisorOf: f) notNil ]
  "binds and starts a driver for every free function that one drives and none has yet: the
   supervisors started"
  scan [
    | started |
    started := OrderedCollection new.
    hw pci functions do: [:f |
      (f isFree and: [(self isBound: f) not]) ifTrue: [
        (drivers detect: [:d | d matches: f] ifNone: [nil]) ifNotNil: [:d | | sup |
          sup := d supervisorFor: f on: hw.
          bindings add: f -> sup.
          started add: sup.
          sup start]]].
    ^started asArray
  ]
  "a line per function: its place and identity, then the kernel, bridge, its driver or nothing"
  report [
    ^String new: 0 streamContents: [:s |
      hw pci functions do: [:f | | sup |
        s print: f; nextPutAll: ': '.
        sup := self supervisorOf: f.
        s nextPutAll: (f isFree
          ifTrue: [sup isNil ifTrue: ['no driver'] ifFalse: [sup printString]]
          ifFalse: [f owner asString]).
        s nl]]
  ]
  stop [ bindings do: [:a | a value stop]. bindings := OrderedCollection new ]
]

"A 16550 serial port (UART), driven from Smalltalk: ports base to base + 7 and its interrupt line
 (COM2: 16r2F8, line 3). Received bytes are taken at each interrupt (received data available)."
Object subclass: Uart16550 [
  | ports line received sent interrupts |
  Uart16550 class >> ports: anIoPorts irq: anInterruptLine [ ^self new setPorts: anIoPorts line: anInterruptLine ]
  setPorts: p line: l [ ports := p. line := l. received := WriteStream on: String new. sent := 0. interrupts := 0 ]
  "8 data bits, no parity, 1 stop bit, FIFOs on, interrupts on received data"
  open: baud [
    | div |
    div := 115200 // baud.
    ports at: 1 put: 0.
    ports at: 3 put: 16r80.
    ports at: 0 put: (div bitAnd: 255).
    ports at: 1 put: (div bitShift: -8).
    ports at: 3 put: 3.
    ports at: 2 put: 16rC7.
    ports at: 4 put: 16r0B.
    line count.
    ports at: 1 put: 1
  ]
  "internal loopback (what is sent comes back), for a test without a wire"
  loopback: aBoolean [ ports at: 4 put: (aBoolean ifTrue: [16r1B] ifFalse: [16r0B]) ]
  isPresent [ ports at: 7 put: 16r5A. ^(ports at: 7) = 16r5A ]
  send: aString [ ^self sendBytes: aString ]
  "byte after byte, taking what arrives meanwhile (the receiver holds only 16 bytes)"
  sendBytes: aString [
    aString do: [:c | | lsr |
      [((lsr := ports at: 5) bitAnd: 16r21) = 16r20] whileFalse: [
        (lsr bitAnd: 1) = 1 ifTrue: [self drain] ifFalse: [Processor yield]].
      ports at: 0 put: c value.
      sent := sent + 1]
  ]
  "takes what the receiver holds"
  drain [ [((ports at: 5) bitAnd: 1) = 0] whileFalse: [received nextPut: (Character value: (ports at: 0))] ]
  "what came since the last call, after waiting at most ms milliseconds for n bytes"
  receive: n timeoutMs: ms [
    | end s |
    end := Delay millisecondClock + ms.
    self drain.
    [received contents size < n and: [Delay millisecondClock < end]] whileTrue: [
      interrupts := interrupts + (line waitTimeoutMs: (end - Delay millisecondClock max: 1)).
      self drain].
    s := received contents.
    received := WriteStream on: String new.
    ^s
  ]
  interrupts [ ^interrupts ]
  sent [ ^sent ]
  close [ ports at: 1 put: 0. line release ]
]

"QEMU's educational PCI device (-device edu, 1234:11e8): registers in its memory BAR 0 (an
 identity register, a liveness check, a factorial unit) and a DMA engine between the machine's
 memory and its own 4 KiB buffer (at device address 16r40000). With its interrupt line (#620,
 level-triggered: interruptsOn:) the end of a factorial and of a DMA transfer raise it, the
 driver waits for the line, reads the device's interrupt status (16r24), lowers it (16r64) and
 acknowledges the line; without a line it polls its status registers."
Object subclass: EduDevice [
  | regs line |
  EduDevice class >> vendor [ ^16r1234 ]
  EduDevice class >> device [ ^16r11E8 ]
  "the first edu function of aHardware's PCI bus, its memory and DMA on (nil if none)"
  EduDevice class >> findIn: aHardware [
    | f |
    f := aHardware pci functions detect: [:x | x vendorId = self vendor and: [x deviceId = self device]] ifNone: [^nil].
    f enableMemoryAndDma.
    ^self on: (aHardware memoryOf: f bar: 0)
  ]
  "the same, driven by its interrupt line"
  EduDevice class >> withInterruptsIn: aHardware [
    | f |
    f := aHardware pci functions detect: [:x | x vendorId = self vendor and: [x deviceId = self device]] ifNone: [^nil].
    f enableMemoryAndDma.
    ^(self on: (aHardware memoryOf: f bar: 0)) interruptsOn: (aHardware irqOf: f)
  ]
  EduDevice class >> on: aMmioRegion [ ^self new setRegs: aMmioRegion ]
  setRegs: r [ regs := r ]
  regs [ ^regs ]
  line [ ^line ]
  "waits for completions on anInterruptLine instead of polling"
  interruptsOn: anInterruptLine [
    line := anInterruptLine.
    line count.
    regs longAt: 16r20 put: 16r80
  ]
  "the device's interrupt status (bit 0: factorial done, bit 8: DMA done; others: raised by
   raiseInterrupt:)"
  interruptStatus [ ^regs longAt: 16r24 ]
  "raises the device's interrupt with status bits (a test of the line)"
  raiseInterrupt: bits [ regs longAt: 16r60 put: bits ]
  "lowers the status bits: the device lets its line go once none is left"
  lowerInterrupt: bits [ regs longAt: 16r64 put: bits ]
  "waits for the device's interrupt (bounded), lowers what it reports and acknowledges the line:
   the status seen. The status is lowered only once the interrupt that reports it was counted:
   read while that interrupt is still on its way (a wait that timed out just before), it would be
   counted after this and taken for the next one (#631: 7-level's 'raised: 2 interrupt', about
   once in 40 runs)"
  waitInterrupt [
    | st seen |
    seen := false.
    1 to: 50 do: [:i |
      (line waitTimeoutMs: 100) > 0 ifTrue: [seen := true].
      st := self interruptStatus.
      (st ~= 0 and: [seen]) ifTrue: [self lowerInterrupt: st. line acknowledge. ^st]].
    ^HardwareError signal: 'edu: no interrupt'
  ]
  "16r010000ED: version 1.0"
  identification [ ^regs longAt: 0 ]
  "the device answers the bitwise complement of what it is given"
  isAlive [ regs longAt: 4 put: 16r5A5AA5A5. ^(regs longAt: 4) = 16rA5A55A5A ]
  "n factorial, computed by the device (32 bits)"
  factorial: n [
    regs longAt: 8 put: n.
    line isNil
      ifTrue: [[((regs longAt: 16r20) bitAnd: 1) = 0] whileFalse: [Processor yield]]
      ifFalse: [self waitInterrupt].
    ^regs longAt: 8
  ]
  "copies n bytes by DMA, from the machine's memory at src to the device's at dst (toDevice
   true) or back, and waits for the end"
  dma: n from: src to: dst toDevice: toDevice [
    regs quadAt: 16r80 put: src.
    regs quadAt: 16r88 put: dst.
    regs quadAt: 16r90 put: n.
    line isNil ifTrue: [
      regs quadAt: 16r98 put: (toDevice ifTrue: [1] ifFalse: [3]).
      ^[((regs quadAt: 16r98) bitAnd: 1) = 0] whileFalse: [Processor yield]].
    regs quadAt: 16r98 put: (toDevice ifTrue: [5] ifFalse: [7]).
    self waitInterrupt
  ]
  "aDmaBuffer's first n bytes to the device's buffer at offset"
  send: aDmaBuffer count: n at: offset [ self dma: n from: aDmaBuffer deviceAddress to: 16r40000 + offset toDevice: true ]
  "n bytes of the device's buffer at offset into aDmaBuffer"
  receive: aDmaBuffer count: n at: offset [ self dma: n from: 16r40000 + offset to: aDmaBuffer deviceAddress toDevice: false ]
]

"A 16550 in Smalltalk, for the driver's tests: the registers it uses, loopback, FIFO, and an
 interrupt line raised on received data. Answers the protocol of IoPorts."
Object subclass: SimulatedUart [
  | regs fifo line output |
  SimulatedUart class >> new [ ^super new init ]
  init [ regs := Array new: 8 withAll: 0. fifo := OrderedCollection new. line := SimulatedInterruptLine new. output := WriteStream on: String new ]
  line [ ^line ]
  "bytes that left on the wire"
  output [ ^output contents ]
  "a byte arriving from the wire"
  arrive: aString [ aString do: [:c | self receive: c value] ]
  receive: b [
    fifo add: b.
    ((regs at: 2) bitAnd: 1) = 1 ifTrue: [line raise]
  ]
  check: offset [ (offset between: 0 and: 7) ifFalse: [^HardwareError signal: 'port ' , offset printString , ' outside the range 0-7'] ]
  at: offset [
    self check: offset.
    offset = 0 ifTrue: [^fifo isEmpty ifTrue: [0] ifFalse: [fifo removeFirst]].
    offset = 5 ifTrue: [^16r60 + (fifo isEmpty ifTrue: [0] ifFalse: [1])].
    ^regs at: offset + 1
  ]
  at: offset put: b [
    self check: offset.
    (offset = 0 and: [((regs at: 4) bitAnd: 16r80) = 0]) ifTrue: [
      ^((regs at: 5) bitAnd: 16r10) = 0 ifTrue: [output nextPut: (Character value: b)] ifFalse: [self receive: b]].
    regs at: offset + 1 put: b.
    ^b
  ]
]

"An interrupt line raised by a simulated device"
Object subclass: SimulatedInterruptLine [
  | pending claimed |
  number [ ^nil ]
  waitKey [ ^nil ]
  count [ | n | claimed := true. n := pending ifNil: [0]. pending := 0. ^n ]
  raise [ claimed == true ifTrue: [pending := (pending ifNil: [0]) + 1] ]
  waitTimeoutMs: ms [ | n | n := self count. n = 0 ifTrue: [(Delay forMilliseconds: ms) wait]. ^n ]
  acknowledge [ ]
  release [ claimed := false. pending := 0 ]
]

"The i8042 PS/2 controller and its keyboard and mouse, driven from Smalltalk (#618; the kernel's
 Rust driver, os/kernel/src/ps2.rs, is the fallback: kernel word rustdrv=ps2). Ports: data 16r60
 (offset 0) and status/command 16r64 (offset 4); lines 1 (keyboard) and 12 (mouse). The
 controller holds one byte at a time and the devices keep theirs meanwhile, so the driver takes
 every waiting byte at each interrupt (status bit 0: a byte; bit 5: from the mouse) and also on
 a timeout, so a missed edge cannot stall it. Bytes are given as they are: scan codes (set 1,
 translated by the controller) and 3-byte mouse packets, decoded by FramebufferDisplay."
Object subclass: Ps2Controller [
  | ports lines keyboardBytes mouseBytes mouseOk |
  Current := nil.
  Direct := false.
  Ps2Controller class >> sharedVariables [ ^#(#Current #Direct) ]
  "measurements (os/bench-input.sh --direct): the desktop runs the driver in its own process,
   decoding there, as before #621, instead of in a supervised light vat"
  Ps2Controller class >> direct: aBoolean [ Direct := aBoolean ]
  Ps2Controller class >> isDirect [ ^Direct == true ]
  "the driver's process: above the desktop's compositor (6), since the keyboard and the mouse
   hold only a few bytes while the controller's one is not taken"
  Ps2Controller class >> priority [ ^7 ]
  Ps2Controller class >> ports: anIoPorts lines: anInterruptSet [ ^self new setPorts: anIoPorts lines: anInterruptSet ]
  "the controller of aHardware (ports 16r60-16r64, lines 1 and 12)"
  Ps2Controller class >> on: aHardware [ ^self ports: (aHardware ports: 16r60 size: 5) lines: (aHardware irqs: #(1 12)) ]
  "the machine's controller, set up once, when the kernel leaves it to Smalltalk: nil otherwise
   (the Rust driver runs, no device files, or no controller)"
  Ps2Controller class >> current [
    | hw c |
    Current notNil ifTrue: [^Current].
    ((Fs exists: '/dev/drivers') and: [Fs exists: '/dev/port']) ifFalse: [^nil].
    hw := Hardware system.
    (hw leavesToSmalltalk: 'ps2') ifFalse: [^nil].
    c := self on: hw.
    c setUp ifFalse: [^nil].
    ^Current := c
  ]
  setPorts: p lines: l [ ports := p. lines := l. keyboardBytes := 0. mouseBytes := 0. mouseOk := false ]
  status [ ^ports at: 4 ]
  "waits until the controller takes a byte (bounded): false if it never does"
  waitWrite [ 1 to: 2000 do: [:i | ((ports at: 4) bitAnd: 2) = 0 ifTrue: [^true]]. ^false ]
  "a byte from the controller (bounded wait): nil if none comes"
  readByte [ 1 to: 2000 do: [:i | ((ports at: 4) bitAnd: 1) = 0 ifFalse: [^ports at: 0]]. ^nil ]
  command: c [ ^self waitWrite and: [ports at: 4 put: c. true] ]
  write: b [ ^self waitWrite and: [ports at: 0 put: b. true] ]
  "a byte to the mouse, acknowledged (16rFA)"
  mouseSend: b [ ^(self command: 16rD4) and: [(self write: b) and: [self readByte = 16rFA]] ]
  flush [ 1 to: 64 do: [:i | ((ports at: 4) bitAnd: 1) = 0 ifTrue: [^self]. ports at: 0] ]
  "the set-up of ps2.rs: both ports off, output emptied, both interrupts and translation to set
   1 on, ports on, the mouse at its defaults and streaming, the keyboard repeating after 500 ms
   at 30 per second. False if no controller answers. Lines stay unclaimed (masked) meanwhile."
  setUp [
    | config |
    self status = 16rFF ifTrue: [^false].
    ((self command: 16rAD) and: [self command: 16rA7]) ifFalse: [^false].
    self flush.
    (self command: 16r20) ifFalse: [^false].
    config := self readByte.
    config isNil ifTrue: [^false].
    config := (config bitOr: 2r01000011) bitAnd: 2r11001111.
    ((self command: 16r60) and: [(self write: config) and: [(self command: 16rAE) and: [self command: 16rA8]]]) ifFalse: [^false].
    mouseOk := (self mouseSend: 16rF6) and: [self mouseSend: 16rF4].
    ((self write: 16rF3) and: [self readByte = 16rFA]) ifTrue: [(self write: 16r20) and: [self readByte = 16rFA]].
    self flush.
    lines count.
    ^true
  ]
  hasMouse [ ^mouseOk ]
  keyboardBytes [ ^keyboardBytes ]
  mouseBytes [ ^mouseBytes ]
  "every waiting byte to keyBlock or mouseBlock (at most 64): how many"
  drainKeyboard: keyBlock mouse: mouseBlock [
    | s n |
    n := 0.
    [n < 64 and: [((s := ports at: 4) bitAnd: 1) = 1]] whileTrue: [ | b |
      b := ports at: 0.
      n := n + 1.
      (s bitAnd: 16r20) = 0
        ifTrue: [keyboardBytes := keyboardBytes + 1. keyBlock value: b]
        ifFalse: [mouseBytes := mouseBytes + 1. mouseBlock value: b]].
    ^n
  ]
  "the driver's loop: bytes taken at each interrupt (or every 100 ms) while aBlock answers true"
  runKeyboard: keyBlock mouse: mouseBlock while: aBlock [
    self drainKeyboard: keyBlock mouse: mouseBlock.
    [aBlock value] whileTrue: [
      lines waitTimeoutMs: 100.
      self drainKeyboard: keyBlock mouse: mouseBlock]
  ]
  release [ lines release. Current == self ifTrue: [Current := nil] ]
  printOn: aStream [ aStream nextPutAll: 'Ps2Controller on '; print: lines ]
  "the machine's controller driven in a light vat of its own, supervised (#621): each byte to
   keyBlock or mouseBlock, called in the driver's process (in the vat: they should only hand the
   byte over, a SharedQueue for instance); at each restart the controller is set up again"
  Ps2Controller class >> supervisedKeyboard: keyBlock mouse: mouseBlock [
    ^(DriverSupervisor
      name: 'ps2'
      grant: [ | c | c := self current. c isNil ifTrue: [HardwareError signal: 'no PS/2 controller']. {c}]
      run: [:objs | objs first runKeyboard: keyBlock mouse: mouseBlock while: [true]])
        priority: self priority;
        fallback: [Transcript showCr: 'PS/2 driver: too many failures, stopped'];
        yourself
  ]
]

"An i8042 controller with a keyboard and a mouse in Smalltalk, for the driver's tests: the
 commands the driver uses, a configuration byte, the acknowledgements, one output byte at a time
 (status bit 0, bit 5 for the mouse's), and lines 1 and 12 raised when a byte becomes readable.
 Answers the protocol of IoPorts (offsets 0 and 4) and its lines that of InterruptSet."
Object subclass: SimulatedPs2 [
  | config pending output next keyboardLine mouseLine lines log keyboardOn mouseOn mouseStreaming |
  SimulatedPs2 class >> new [ ^super new init ]
  init [
    config := 2r01100101. pending := nil. output := OrderedCollection new. next := nil.
    keyboardLine := SimulatedInterruptLine new. mouseLine := SimulatedInterruptLine new.
    lines := InterruptSet withAll: {keyboardLine. mouseLine}.
    log := OrderedCollection new. keyboardOn := mouseOn := true. mouseStreaming := false
  ]
  lines [ ^lines ]
  config [ ^config ]
  mouseStreaming [ ^mouseStreaming ]
  "commands and device bytes the controller received, in order"
  log [ ^log ]
  "bytes the devices send: scan codes from the keyboard, packets from the mouse"
  type: bytes [ bytes do: [:b | self queue: b mouse: false] ]
  move: bytes [ bytes do: [:b | self queue: b mouse: true] ]
  queue: b mouse: m [
    output add: b -> m.
    self raise
  ]
  "the next byte becomes readable, its line raised if its interrupt is on and its port open"
  raise [
    | e |
    (next isNil and: [output notEmpty]) ifFalse: [^self].
    e := output removeFirst.
    next := e.
    e value
      ifTrue: [(mouseOn and: [(config bitAnd: 2) = 2]) ifTrue: [mouseLine raise]]
      ifFalse: [(keyboardOn and: [(config bitAnd: 1) = 1]) ifTrue: [keyboardLine raise]]
  ]
  check: offset [ (offset = 0 or: [offset = 4]) ifFalse: [^HardwareError signal: 'port ' , offset printString , ' outside the controller'] ]
  at: offset [
    | b |
    self check: offset.
    offset = 4 ifTrue: [^next isNil ifTrue: [16r1C] ifFalse: [next value ifTrue: [16r3D] ifFalse: [16r1D]]].
    next isNil ifTrue: [^0].
    b := next key. next := nil.
    self raise.
    ^b
  ]
  at: offset put: b [
    self check: offset.
    offset = 4 ifTrue: [log add: 'cmd ' , (b printString: 16). ^self command: b].
    log add: (pending isNil ifTrue: ['kbd '] ifFalse: [pending , ' ']) , (b printString: 16).
    pending = 'config' ifTrue: [pending := nil. config := b. ^b].
    pending = 'mouse' ifTrue: [
      pending := nil.
      b = 16rF4 ifTrue: [mouseStreaming := true].
      b = 16rF5 ifTrue: [mouseStreaming := false].
      ^self reply: 16rFA mouse: true].
    ^self reply: 16rFA mouse: false
  ]
  reply: b mouse: m [ output addFirst: b -> m. self raise. ^b ]
  command: c [
    c = 16rAD ifTrue: [keyboardOn := false].
    c = 16rAE ifTrue: [keyboardOn := true].
    c = 16rA7 ifTrue: [mouseOn := false].
    c = 16rA8 ifTrue: [mouseOn := true].
    c = 16r20 ifTrue: [self reply: config mouse: false].
    c = 16r60 ifTrue: [pending := 'config'].
    c = 16rD4 ifTrue: [pending := 'mouse'].
    ^c
  ]
]

"The CMOS real-time clock (MC146818 and its successors), driven from Smalltalk (#619): index port
 16r70 (offset 0), data port 16r71 (offset 1), line 8. The kernel reads it once at boot for the
 wall clock, then leaves it (kernel word rustdrv=rtc keeps it refused). Dates are BCD or binary
 and hours 12 or 24 as status register B says; the century is register 16r32 when the firmware
 keeps it. The periodic interrupt (register A's rate, register B's bit 6) raises line 8, and
 register C must be read after each one or the line stays high."
Object subclass: CmosClock [
  | ports line |
  CmosClock class >> ports: anIoPorts irq: anInterruptLine [ ^self new setPorts: anIoPorts line: anInterruptLine ]
  CmosClock class >> on: aHardware [ ^self ports: (aHardware ports: 16r70 size: 2) irq: (aHardware irq: 8) ]
  setPorts: p line: l [ ports := p. line := l ]
  "register r (0 to 127; the index keeps NMIs enabled, bit 7 clear, like rtc.rs)"
  at: r [ ports at: 0 put: (r bitAnd: 127). ^ports at: 1 ]
  at: r put: v [ ports at: 0 put: (r bitAnd: 127). ports at: 1 put: v. ^v ]
  isUpdating [ ^((self at: 16r0A) bitAnd: 16r80) ~= 0 ]
  "the registers of the date, read outside an update, twice equal: seconds, minutes, hours,
   day, month, year, century (nil if none answered the same twice in 100 tries)"
  rawDate [
    | last |
    1 to: 100 do: [:i | | r |
      [self isUpdating] whileTrue.
      r := #(16r00 16r02 16r04 16r07 16r08 16r09 16r32) collect: [:k | self at: k].
      r = last ifTrue: [^r].
      last := r].
    ^nil
  ]
  isBcd [ ^((self at: 16r0B) bitAnd: 4) = 0 ]
  is24Hours [ ^((self at: 16r0B) bitAnd: 2) ~= 0 ]
  fromBcd: v [ ^self isBcd ifTrue: [(v bitAnd: 15) + ((v bitShift: -4) * 10)] ifFalse: [v] ]
  toBcd: v [ ^self isBcd ifTrue: [(v \\ 10) + ((v // 10) bitShift: 4)] ifFalse: [v] ]
  "#(year month day hour minute second), as rtc.rs reads them (century 20 when none is kept)"
  date [
    | r h pm hour c |
    r := self rawDate.
    r isNil ifTrue: [^HardwareError signal: 'the clock does not settle'].
    h := r at: 3. pm := (h bitAnd: 16r80) ~= 0.
    hour := self fromBcd: (h bitAnd: 16r7F).
    self is24Hours ifFalse: [hour := hour \\ 12. pm ifTrue: [hour := hour + 12]].
    c := r at: 7.
    c := (c = 0 or: [c = 16rFF]) ifTrue: [20] ifFalse: [self fromBcd: c].
    ^{c * 100 + (self fromBcd: (r at: 6)). self fromBcd: (r at: 5). self fromBcd: (r at: 4). hour. self fromBcd: (r at: 2). self fromBcd: r first}
  ]
  "sets the clock (24-hour clock kept as the firmware set it: hours converted when it is 12)"
  setDate: anArray [
    | b year hour |
    year := anArray first.
    hour := anArray at: 4.
    b := self at: 16r0B.
    "updates stopped while the registers change"
    self at: 16r0B put: (b bitOr: 16r80).
    hour := self is24Hours
      ifTrue: [self toBcd: hour]
      ifFalse: [(self toBcd: (hour \\ 12 = 0 ifTrue: [12] ifFalse: [hour \\ 12])) bitOr: (hour >= 12 ifTrue: [16r80] ifFalse: [0])].
    self at: 16r00 put: (self toBcd: (anArray at: 6)).
    self at: 16r02 put: (self toBcd: (anArray at: 5)).
    self at: 16r04 put: hour.
    self at: 16r07 put: (self toBcd: (anArray at: 3)).
    self at: 16r08 put: (self toBcd: (anArray at: 2)).
    self at: 16r09 put: (self toBcd: year \\ 100).
    self at: 16r32 put: (self toBcd: year // 100).
    self at: 16r0B put: (b bitAnd: 16r7F).
    ^anArray
  ]
  "the periodic interrupt at 32768 >> (rate - 1) per second (rate 3 to 15: 8192 to 2 Hz)"
  startPeriodic: rate [
    (rate between: 3 and: 15) ifFalse: [^HardwareError signal: 'rate 3 to 15'].
    self at: 16r0A put: (((self at: 16r0A) bitAnd: 16rF0) bitOr: rate).
    self at: 16r0C.
    line count.
    self at: 16r0B put: ((self at: 16r0B) bitOr: 16r40)
  ]
  stopPeriodic [ self at: 16r0B put: ((self at: 16r0B) bitAnd: 16rBF). self at: 16r0C ]
  "waits for the next interrupts of the clock, acknowledged: how many (0 after ms)"
  waitTickMs: ms [ | n | n := line waitTimeoutMs: ms. self at: 16r0C. ^n ]
  release [ self stopPeriodic. line release ]
]

"A CMOS clock in Smalltalk for the driver's tests: 128 registers behind the index and data ports,
 BCD and 24-hour by default, an update in progress for the first reads after start (status A bit
 7), and a periodic interrupt raised by tick when enabled, held until register C is read."
Object subclass: SimulatedCmos [
  | regs index line updating flagged |
  SimulatedCmos class >> new [ ^super new init ]
  init [
    regs := Array new: 128 withAll: 0. index := 0. line := SimulatedInterruptLine new. updating := 2. flagged := false.
    regs at: 16r0A + 1 put: 16r26. regs at: 16r0B + 1 put: 2
  ]
  line [ ^line ]
  register: r [ ^regs at: r + 1 ]
  register: r put: v [ regs at: r + 1 put: v ]
  check: offset [ (offset between: 0 and: 1) ifFalse: [^HardwareError signal: 'port ' , offset printString , ' outside the clock'] ]
  at: offset [
    | v |
    self check: offset.
    offset = 0 ifTrue: [^16rFF].
    index = 16r0A ifTrue: [
      updating > 0 ifTrue: [updating := updating - 1. ^(regs at: 16r0A + 1) bitOr: 16r80]].
    index = 16r0C ifTrue: [v := flagged ifTrue: [16rC0] ifFalse: [0]. flagged := false. ^v].
    ^regs at: index + 1
  ]
  at: offset put: b [
    self check: offset.
    offset = 0 ifTrue: [index := b bitAnd: 127. ^b].
    regs at: index + 1 put: b.
    ^b
  ]
  "a period of the periodic interrupt"
  tick [ (((regs at: 16r0B + 1) bitAnd: 16r40) ~= 0 and: [flagged not]) ifTrue: [flagged := true. line raise] ]
]

"A driver run isolated and supervised (#621). At each start the host makes the driver's narrow
 objects afresh (grant: a block answering them: IoPorts, InterruptLine, MmioRegion, DmaBuffer;
 the device set up anew), then runs the driver's loop (run: a block given those objects) in a
 process of a light vat of its own: out of the vat's turns, so it may wait for interrupts; with
 the vat's refusals (no system calls, no globals: only what its objects allow) and quotas. When
 the loop fails (an error) or ends, the objects are released (cleanup:, by default release sent
 to those that answer it) and the driver is started again, with fresh objects, unless it failed
 more than maxRestarts times within ms milliseconds: then the supervisor gives up and runs its
 fallback (the kernel's Rust driver taken back, where the hand-over allows it, or a message).
 history keeps each end: its time, and the error's text or #normal."
Object subclass: DriverSupervisor [
  | name grant body cleanup fallback maxRestarts window priority vat process objects history stopped done failure gaveUp monitor started |
  DriverSupervisor class >> name: aString grant: grantBlock run: runBlock [
    ^self new setName: aString grant: grantBlock run: runBlock
  ]
  setName: aString grant: g run: r [
    name := aString. grant := g. body := r.
    cleanup := [:objs | objs do: [:o | (o respondsTo: #release) ifTrue: [o release]]].
    fallback := [].
    maxRestarts := 3. window := 10000. priority := Processor userSchedulingPriority.
    history := OrderedCollection new. stopped := true. gaveUp := false. started := 0.
    done := Semaphore new
  ]
  name [ ^name ]
  "at most n restarts within ms milliseconds, then the fallback"
  maxRestarts: n inMs: ms [ maxRestarts := n. window := ms ]
  cleanup: aBlock [ cleanup := aBlock ]
  fallback: aBlock [ fallback := aBlock ]
  priority: n [ priority := n ]
  history [ ^history copy ]
  restarts [ ^(started - 1) max: 0 ]
  isRunning [ ^stopped not and: [gaveUp not] ]
  gaveUp [ ^gaveUp ]
  vat [ ^vat ]
  "the driver's process (in its vat)"
  process [ ^process ]
  start [
    stopped ifFalse: [^self].
    stopped := false. gaveUp := false. done := Semaphore new.
    self launch.
    monitor := [self watch] forkAt: (priority + 1 min: 8)
  ]
  "one run: fresh objects (a failure there counts like the driver's), a new vat, its process"
  launch [
    | objs |
    started := started + 1.
    failure := nil.
    objs := [grant value] on: Error do: [:e | failure := e messageText. nil].
    objs isNil ifTrue: [^done signal].
    objects := objs.
    vat := Vat light: name.
    vat maxProcesses: 4.
    process := vat newProcess: [
      [[body value: objs] on: Error do: [:e | failure := e messageText]] ensure: [done signal]].
    process priority: priority.
    process name: name , ' driver'.
    process resume
  ]
  "the supervisor's loop: each end of the driver noted, then a restart or giving up"
  watch [
    [done wait.
     self awaitEnd.
     stopped] whileFalse: [ | now recent |
      now := Delay millisecondClock.
      history add: now -> (failure ifNil: [#normal]).
      self finishRun.
      recent := history count: [:a | now - a key <= window].
      recent > maxRestarts
        ifTrue: [gaveUp := true. stopped := true. fallback value]
        ifFalse: [self launch]]
  ]
  "the driver's process signals its end from its last unwind block, which the supervisor (above
   it) preempts, and a process killed from outside unwinds in its killer's process: the
   supervisor lets that unwinding finish (1 s at most) before it stops the vat, which would
   otherwise terminate the process again in the middle of it"
  awaitEnd [
    1 to: 1000 do: [:i | (process isNil or: [process isTerminated]) ifTrue: [^self]. (Delay forMilliseconds: 1) wait]
  ]
  "the vat stopped, the objects released"
  finishRun [
    vat isNil ifFalse: [vat stop. vat := nil].
    objects isNil ifFalse: [[cleanup value: objects] on: Error do: [:e | nil]. objects := nil].
    process := nil
  ]
  "stops the driver (its vat and process), releases its objects"
  stop [
    stopped ifTrue: [^self].
    stopped := true.
    done signal.
    self finishRun
  ]
  printOn: aStream [
    aStream nextPutAll: 'DriverSupervisor '; nextPutAll: name;
      nextPutAll: (gaveUp ifTrue: [' (gave up)'] ifFalse: [stopped ifTrue: [' (stopped)'] ifFalse: [' (running)']])
  ]
]

"The Bochs display adapter (QEMU -vga std, VirtualBox VBoxVGA and VBoxSVGA; PCI 1234:1111 or
 80EE:BEEF), its mode set from Smalltalk (#623): the DISPI registers behind index port 16r1CE and
 data port 16r1CF (the kernel's fb.rs sets the first mode at boot, then leaves the ports unless
 rustdrv=fb). After a change the kernel is told to take the new mode (writing 'mode' to
 /dev/fbinfo), which it checks: linear, 32 bits per pixel, inside the video memory. The pixels
 stay a /dev/fb0 copy (a row per call) and the checksum the kernel's."
Object subclass: BochsDisplay [
  | hw ports |
  "index 16r1CE and data 16r1CF, both 16 bits wide (so the range ends at 16r1D0)"
  BochsDisplay class >> on: aHardware [ ^self new setHardware: aHardware ports: (aHardware ports: 16r1CE size: 3) ]
  setHardware: h ports: p [ hw := h. ports := p ]
  register: i [ ports wordAt: 0 put: i. ^ports wordAt: 1 ]
  register: i put: v [ ports wordAt: 0 put: i. ports wordAt: 1 put: v. ^v ]
  "16rB0C0 to 16rB0C5"
  id [ ^self register: 0 ]
  isPresent [ ^self id between: 16rB0C0 and: 16rB0C5 ]
  "#(width height bitsPerPixel)"
  mode [ ^{self register: 1. self register: 2. self register: 3} ]
  isEnabled [ ^((self register: 4) bitAnd: 1) = 1 ]
  "bytes of video memory (16 MiB when the adapter does not say)"
  videoMemory [ | n | n := self register: 16rA. ^n = 0 ifTrue: [16r1000000] ifFalse: [n * 65536] ]
  "w x h x 32, linear frame buffer; the kernel takes it (HardwareError if it refuses: the old
   mode is set back)"
  setWidth: w height: h [
    | old |
    ((w between: 320 and: 4096) and: [(h between: 200 and: 4096) and: [w * h * 4 <= self videoMemory]])
      ifFalse: [^HardwareError signal: 'no such mode: ' , w printString , ' x ' , h printString].
    old := self mode.
    self program: w height: h.
    (self mode = {w. h. 32} and: [(hw sys: 12 a: '/dev/fbinfo' b: 'mode') = 0]) ifTrue: [^self].
    self program: old first height: (old at: 2).
    hw sys: 12 a: '/dev/fbinfo' b: 'mode'.
    ^HardwareError signal: 'the adapter or the kernel refused ' , w printString , ' x ' , h printString
  ]
  program: w height: h [
    self register: 4 put: 0.
    self register: 1 put: w.
    self register: 2 put: h.
    self register: 3 put: 32.
    self register: 6 put: w.
    self register: 8 put: 0.
    self register: 9 put: 0.
    self register: 4 put: 16r41
  ]
]

"The kernel's packet file (/dev/netif, #624): the frames between a network driver in Smalltalk and
 the kernel's TCP/IP stack while it is still the kernel's. Records of a 2-byte little-endian
 length and a frame, both ways. Waited for like an interrupt line (pseudo-line 32: the stack has
 frames to send), so a driver waits on its card's line and on this with one InterruptSet."
Object subclass: PacketFile [
  | hw rxCmd txCmd |
  PacketFile class >> on: aHardware [ ^self new setHardware: aHardware ]
  setHardware: h [ hw := h ]
  number [ ^32 ]
  waitKey [ ^'i32' ]
  "the kernel wakes the driver itself (event i32)"
  wakes: anInterruptSet [ ]
  "frames waiting to be sent"
  count [ ^(hw sys: 4 a: '/dev/netif' b: '') max: 0 ]
  acknowledge [ ]
  release [ ]
  "the card is up with this address (6 bytes): the kernel makes or keeps its stack on it"
  up: macBytes [
    | t st |
    t := String new: 0 streamContents: [:s |
      macBytes doWithIndex: [:b :i | i > 1 ifTrue: [s nextPut: $:]. s nextPutAll: (b < 16 ifTrue: ['0'] ifFalse: ['']) , (b printString: 16) asLowercase]].
    st := hw sys: 12 a: '/dev/netif' b: 'up ' , t.
    st < 0 ifTrue: [^HardwareError signal: '/dev/netif: ' , (hw errorText: st)]
  ]
  "frames received, as records, to the stack"
  deliver: records [
    | st |
    records isEmpty ifTrue: [^self].
    st := hw sys: 12 a: '/dev/netif' b: records.
    st < 0 ifTrue: [^HardwareError signal: '/dev/netif: ' , (hw errorText: st)]
  ]
  "the frames the stack wants sent: an Array of Strings (records checked: 14 to 2048 bytes)"
  take [
    | b out pos |
    b := hw read: 11 a: '/dev/netif' b: ''.
    out := OrderedCollection new.
    pos := 1.
    [pos + 1 <= b size] whileTrue: [ | n |
      n := (b at: pos) value + ((b at: pos + 1) value bitShift: 8).
      ((n between: 14 and: 2048) and: [pos + 1 + n <= b size]) ifFalse: [^out asArray].
      out add: (b copyFrom: pos + 2 to: pos + 1 + n).
      pos := pos + 2 + n].
    ^out asArray
  ]
  "the frames at these places (offset -> length pairs) of a DMA buffer, to the stack: the kernel
   copies them (64 at most), the bytes never pass through Smalltalk"
  "where a driver writes the places of the frames it received (#631): record i (from 0) is the
   8 bytes at 13 + (8 * i), the frame's offset in the DMA buffer (4 bytes) then its length (4
   bytes), little-endian (word64At:put: offset + (length bitShift: 32)); 64 records at most"
  rxRecords [
    rxCmd isNil ifTrue: [rxCmd := String new: 12 + (8 * 64). rxCmd primReplaceFrom: 1 to: 4 with: 'rxb ' startingAt: 1].
    ^rxCmd
  ]
  "the n frames recorded in rxRecords, in aDmaBuffer, to the stack: the kernel copies them, the
   bytes never pass through Smalltalk"
  receiveFrom: aDmaBuffer count: n [
    | st |
    n = 0 ifTrue: [^self].
    (n between: 1 and: 64) ifFalse: [^HardwareError signal: 'at most 64 frames a call'].
    rxCmd word64At: 5 put: aDmaBuffer fileNumber + (aDmaBuffer fileOffset bitShift: 32).
    st := hw sys: 12 a: '/dev/netif' b: (rxCmd copyFrom: 1 to: 12 + (8 * n)).
    st < 0 ifTrue: [^HardwareError signal: '/dev/netif: ' , (hw errorText: st)]
  ]
  "up to n frames to send copied by the kernel into a DMA buffer at offset, offset + stride…:
   their lengths (the frames not taken wait)"
  sendInto: aDmaBuffer at: offset stride: stride count: n [
    | b |
    b := self lengthsSentInto: aDmaBuffer at: offset stride: stride count: n.
    ^(1 to: b size // 2) collect: [:i | (b basicAt: 2 * i - 1) + ((b basicAt: 2 * i) bitShift: 8)]
  ]
  "the same, the lengths as the kernel answers them: 2 bytes each, little-endian (no Array made)"
  lengthsSentInto: aDmaBuffer at: offset stride: stride count: n [
    | st b |
    (offset >= 0 and: [n >= 0 and: [n <= 64 and: [offset + (stride * n) <= aDmaBuffer size]]])
      ifFalse: [^HardwareError signal: 'outside the DMA buffer'].
    n = 0 ifTrue: [^''].
    txCmd isNil ifTrue: [txCmd := String new: 20. txCmd primReplaceFrom: 1 to: 4 with: 'txb ' startingAt: 1].
    txCmd word64At: 5 put: aDmaBuffer fileNumber + (aDmaBuffer fileOffset + offset bitShift: 32).
    txCmd word64At: 13 put: stride + (n bitShift: 32).
    st := hw sys: 12 a: '/dev/netif' b: txCmd.
    st < 0 ifTrue: [^HardwareError signal: '/dev/netif: ' , (hw errorText: st)].
    st = 0 ifTrue: [^''].
    b := Fs primFetch.
    ^b size > (2 * st) ifTrue: [b copyFrom: 1 to: 2 * st] ifFalse: [b]
  ]
  "the stack's address (A.B.C.D/N), nil while it has none"
  address [ | a | a := hw read: 11 a: '/dev/netaddr' b: ''. ^a isEmpty ifTrue: [nil] ifFalse: [a asString] ]
]

"The Intel PRO/1000 card (82540EM, 8086:100E and its kin: QEMU's e1000, VirtualBox's PRO/1000
 MT Desktop) driven from Smalltalk (#624), as e1000.rs drives it: registers in its BAR 0 (a
 MmioRegion), two rings of 32 descriptors and their 2 KiB buffers in DmaBuffers, its
 level-triggered line (acknowledged after ICR is read, which lowers it). Every descriptor field
 the card writes (length, status, errors) is bounded by the ring and the buffers before use.
 Frames go to and come from the kernel's stack through a PacketFile; the loop wakes on the line,
 on frames to send, or every 100 ms. One DMA read takes a whole ring, one write gives back a run
 of descriptors, one register write moves the tail."
Object subclass: E1000Driver [
  | regs line rxRing txRing rxBufs txBufs packets rxNext txNext txDone mac received sent dropped polls busy ringSize rxClean txTemplate icr rdt tdt |
  Current := nil.
  E1000Driver class >> sharedVariables [ ^#(#Current) ]
  "the driver the system runs (its counters), nil before"
  E1000Driver class >> current [ ^Current ]
  E1000Driver class >> models [ ^#(16r100E 16r100F 16r10D3 16r153A) ]
  "descriptors per ring (a multiple of 8: the card wants rings of 128 bytes)"
  E1000Driver class >> ring [ ^128 ]
  "bytes per buffer (written as a literal in the hot loops)"
  E1000Driver class >> buffer [ ^2048 ]
  "frames handed to the packet file per call (the kernel's limit)"
  E1000Driver class >> batch [ ^64 ]
  "as the device manager binds it: the objects made afresh at each start, the card stopped before
   they are released"
  E1000Driver class >> pciDriver [ ^self pciDriverWith: [:hw | PacketFile on: hw] ]
  "the driver handing its frames to what aBlock gives (value: the Hardware): the kernel's packet
   file, or an IpStackLink to a stack in Smalltalk"
  E1000Driver class >> pciDriverWith: aBlock [
    ^(PciDriver name: 'e1000' match: [:f | f vendorId = 16r8086 and: [self models includes: f deviceId]])
      grant: [:f :hw |
        f enableMemoryAndDma.
        {hw memoryOf: f bar: 0. hw irqOf: f. hw dmaBuffer: 16 * self ring. hw dmaBuffer: 16 * self ring.
         hw dmaBuffer: self buffer * self ring. hw dmaBuffer: self buffer * self ring. aBlock value: hw}]
      run: [:objs | | d | d := self objects: objs. Current := d. d setUp; run]
      cleanup: [:objs |
        [(self objects: objs) stop] on: Error do: [:e | nil].
        objs do: [:o | (o respondsTo: #release) ifTrue: [o release]]];
      priority: 6;
      hotMethods: self hotMethods;
      yourself
  ]
  "what a pass runs (#631: about 1.8 times fewer VM instructions translated than interpreted)"
  E1000Driver class >> hotMethods [
    ^(#(#poll #receive #transmit #sendRun: #giveBack:count:) collect: [:s | self >> s]) ,
      {MmioRegister >> #value. MmioRegister >> #value:. Hardware >> #read:a:b:. Hardware >> #sys:a:b:.
       Hardware >> #inMemoryRequest:. Hardware >> #outMemoryRequest:width:value:. Hardware >> #bytesOf:width:.
       Hardware >> #dmaRead:request:. Hardware >> #dmaWrite:request:. Hardware >> #interruptsOf:. Hardware >> #acknowledgeLine:.
       DmaBuffer >> #bytesAt:count:. DmaBuffer >> #bytesAt:put:. DmaBuffer >> #path. DmaBuffer >> #check:count:.
       InterruptLine >> #count. InterruptLine >> #acknowledge. InterruptSet >> #waitTimeoutMs:. InterruptSet >> #count.
       PacketFile >> #count. PacketFile >> #receiveFrom:count:. PacketFile >> #lengthsSentInto:at:stride:count:. PacketFile >> #rxRecords.
       IpStackLink >> #count. IpStackLink >> #receiveFrom:count:. IpStackLink >> #lengthsSentInto:at:stride:count:.
       Fs class >> #primSys:a:b:cap:}
  ]
  E1000Driver class >> objects: objs [ ^self new setObjects: objs ]
  setObjects: objs [
    regs := objs first. line := objs at: 2. rxRing := objs at: 3. txRing := objs at: 4.
    rxBufs := objs at: 5. txBufs := objs at: 6. packets := objs at: 7.
    "the rings' size follows the buffers granted"
    ringSize := rxRing size // 16.
    rxNext := 0. txNext := 0. txDone := 0. received := 0. sent := 0. dropped := 0. polls := 0. busy := 0.
    icr := regs register: 16rC0 width: 4.
    rdt := regs register: 16r2818 width: 4.
    tdt := regs register: 16r3818 width: 4
  ]
  "passes over the rings, and the microseconds spent in them"
  polls [ ^polls ]
  busyMicroseconds [ ^busy ]
  mac [ ^mac ]
  received [ ^received ]
  sent [ ^sent ]
  dropped [ ^dropped ]
  ringSize [ ^ringSize ]
  le: v width: w [ | s x | s := String new: w. x := v. 1 to: w do: [:i | s basicAt: i put: (x bitAnd: 255). x := x bitShift: -8]. ^s ]
  "reset (bounded wait), link up, address, rings, receiver and transmitter on, interrupts on"
  setUp [
    regs longAt: 16rD8 put: 16rFFFFFFFF.
    regs longAt: 0 put: ((regs longAt: 0) bitOr: (1 bitShift: 26)).
    1 to: 1000 do: [:i | ((regs longAt: 0) bitAnd: (1 bitShift: 26)) = 0 ifTrue: [^self afterReset]].
    ^HardwareError signal: 'e1000: the reset does not end'
  ]
  afterReset [
    | ctrl lo hi n |
    regs longAt: 16rD8 put: 16rFFFFFFFF.
    regs longAt: 16rC0.
    ctrl := regs longAt: 0.
    ctrl := (ctrl bitOr: (1 bitShift: 6) + (1 bitShift: 5)) bitAnd: (16rFFFFFFFF - ((1 bitShift: 3) + (1 bitShift: 31) + (1 bitShift: 7))).
    regs longAt: 0 put: ctrl.
    lo := regs longAt: 16r5400. hi := regs longAt: 16r5404.
    mac := {lo bitAnd: 255. (lo bitShift: -8) bitAnd: 255. (lo bitShift: -16) bitAnd: 255. (lo bitShift: -24) bitAnd: 255. hi bitAnd: 255. (hi bitShift: -8) bitAnd: 255}.
    regs longAt: 16r5404 put: (hi bitOr: (1 bitShift: 31)).
    0 to: 127 do: [:i | regs longAt: 16r5200 + (4 * i) put: 0].
    n := ringSize.
    "the rings as given to the card, made once: receive descriptors cleared (their buffer's
     address, nothing written), transmit descriptors with their buffer's address, done"
    rxClean := String new: 16 * n.
    txTemplate := String new: 16 * n.
    0 to: n - 1 do: [:i |
      rxClean word64At: 16 * i + 1 put: rxBufs deviceAddress + (i * self class buffer).
      txTemplate word64At: 16 * i + 1 put: txBufs deviceAddress + (i * self class buffer)].
    rxRing bytesAt: 0 put: rxClean.
    txRing bytesAt: 0 put: (String new: 16 * n).
    regs longAt: 16r2800 put: (rxRing deviceAddress bitAnd: 16rFFFFFFFF).
    regs longAt: 16r2804 put: (rxRing deviceAddress bitShift: -32).
    regs longAt: 16r2808 put: 16 * n.
    regs longAt: 16r2810 put: 0.
    regs longAt: 16r2818 put: n - 1.
    "receiver on, broadcast accepted, 2 KiB buffers, CRC stripped"
    regs longAt: 16r100 put: (2 + (1 bitShift: 15)) + (1 bitShift: 26).
    regs longAt: 16r3800 put: (txRing deviceAddress bitAnd: 16rFFFFFFFF).
    regs longAt: 16r3804 put: (txRing deviceAddress bitShift: -32).
    regs longAt: 16r3808 put: 16 * n.
    regs longAt: 16r3810 put: 0.
    regs longAt: 16r3818 put: 0.
    "transmitter on, short packets padded, collision threshold and distance"
    regs longAt: 16r400 put: ((2 + 8) + (16r0F bitShift: 4)) + (16r40 bitShift: 12).
    regs longAt: 16r410 put: 16r0060200A.
    line count.
    "transmit descriptor written back, received frame (timer), link status change, receive overrun"
    regs longAt: 16rD0 put: (((1 bitShift: 7) + (1 bitShift: 2)) + (1 bitShift: 6)) + 1.
    packets up: mac
  ]
  linkUp [ ^((regs longAt: 8) bitAnd: 2) ~= 0 ]
  "the card stopped (interrupts, receiver, transmitter, reset): it writes no buffer after this"
  stop [
    regs longAt: 16rD8 put: 16rFFFFFFFF.
    regs longAt: 16r100 put: 0.
    regs longAt: 16r400 put: 0.
    regs longAt: 0 put: ((regs longAt: 0) bitOr: (1 bitShift: 26)).
    1 to: 1000 do: [:i | ((regs longAt: 0) bitAnd: (1 bitShift: 26)) = 0 ifTrue: [^self]]
  ]
  "the loop: woken by the card's line or by frames to send (or every 100 ms); while the transmit
   ring is full, by the line only (a descriptor written back), else frames that wait for a
   descriptor would wake it at once, again and again: a busy loop as long as the wire holds the
   card back (a peer that does not read)"
  run [
    | events lineOnly |
    events := InterruptSet withAll: {line. packets}.
    lineOnly := InterruptSet withAll: {line}.
    packets wakes: events.
    [true] whileTrue: [
      (self txFull ifTrue: [lineOnly] ifFalse: [events]) waitTimeoutMs: 100.
      self poll]
  ]
  "no free transmit descriptor (one always stays free) as of the last pass"
  txFull [ ^(txNext - txDone + ringSize \\ ringSize) >= (ringSize - 1) ]
  "one pass: the cause read (the card lowers its line), the line acknowledged, frames moved"
  poll [
    | t |
    t := Delay clock.
    icr value.
    line acknowledge.
    self receive.
    self transmit.
    polls := polls + 1.
    busy := busy + (Delay clock - t)
  ]
  "the frames the card wrote, to the stack (the kernel copies them from the buffers, 64 a call);
   their descriptors given back. A descriptor's second word holds the length (bits 0-15), the
   status (32-39: 1 done, 2 end of packet) and the errors (40-47)"
  receive [
    | ring n first k w len recs |
    ring := rxRing bytesAt: 0 count: 16 * ringSize.
    n := 0. first := rxNext. k := 0. recs := packets rxRecords.
    [n < ringSize and: [((ring basicAt: rxNext * 16 + 13) bitAnd: 1) = 1]] whileTrue: [
      w := ring word64At: rxNext * 16 + 9.
      len := w bitAnd: 16rFFFF.
      (((w bitShift: -32) bitAnd: 16rFF02) = 2 and: [len >= 14 and: [len <= 2048]])
        ifTrue: [
          recs word64At: 13 + (8 * k) put: rxNext * 2048 + (len bitShift: 32).
          k := k + 1.
          received := received + 1.
          k = 64 ifTrue: [packets receiveFrom: rxBufs count: k. k := 0]]
        ifFalse: [dropped := dropped + 1].
      rxNext := rxNext + 1 = ringSize ifTrue: [0] ifFalse: [rxNext + 1].
      n := n + 1].
    n = 0 ifTrue: [^self].
    self giveBack: first count: n.
    rdt value: (rxNext = 0 ifTrue: [ringSize - 1] ifFalse: [rxNext - 1]).
    k > 0 ifTrue: [packets receiveFrom: rxBufs count: k]
  ]
  "n receive descriptors from first, cleared (their buffers' addresses kept), in one or two writes"
  giveBack: first count: n [
    | k |
    k := n min: ringSize - first.
    rxRing bytesAt: first * 16 put: (rxClean copyFrom: first * 16 + 1 to: (first + k) * 16).
    k < n ifTrue: [self giveBack: 0 count: n - k]
  ]
  "the stack's frames copied by the kernel into the buffers of free transmit descriptors (in one
   or two runs: the ring's end); one descriptor always stays free, so the tail never reaches the
   head. Descriptors given to the card are taken back once it wrote them done (from txDone, in
   order); frames that find no descriptor wait in the kernel's queue"
  transmit [
    | ring waiting inFlight free k |
    waiting := packets count.
    waiting = 0 ifTrue: [^self].
    inFlight := txNext - txDone + ringSize \\ ringSize.
    inFlight > 0 ifTrue: [
      ring := txRing bytesAt: 0 count: 16 * ringSize.
      [inFlight > 0 and: [((ring basicAt: txDone * 16 + 13) bitAnd: 1) = 1]] whileTrue: [
        txDone := txDone + 1 = ringSize ifTrue: [0] ifFalse: [txDone + 1].
        inFlight := inFlight - 1]].
    free := (ringSize - 1 - inFlight) min: waiting.
    free = 0 ifTrue: [^self].
    k := self sendRun: (free min: ringSize - txNext).
    (txNext = 0 and: [free > k]) ifTrue: [k := k + (self sendRun: free - k)].
    k > 0 ifTrue: [tdt value: txNext]
  ]
  "up to n frames into the descriptors from txNext (no wrap, 64 a call): how many"
  sendRun: n [
    | lens s done m c |
    done := 0.
    [done < n] whileTrue: [
      m := (n - done) min: self class batch.
      lens := packets lengthsSentInto: txBufs at: txNext * 2048 stride: 2048 count: m.
      c := lens size // 2.
      c = 0 ifTrue: [^done].
      s := txTemplate copyFrom: txNext * 16 + 1 to: (txNext + c) * 16.
      "length, no checksum offset, command: end of packet, CRC inserted, status reported"
      1 to: c do: [:i | s word64At: i * 16 - 7 put: ((lens basicAt: 2 * i - 1) + ((lens basicAt: 2 * i) bitShift: 8)) + 16r0B000000].
      txRing bytesAt: txNext * 16 put: s.
      txNext := txNext + c = ringSize ifTrue: [0] ifFalse: [txNext + c].
      sent := sent + c.
      done := done + c.
      c < m ifTrue: [^done]].
    ^done
  ]
]

"DMA memory for simulated devices: a String at a made-up device address, the DmaBuffer protocol
 a driver uses (bounds checked the same way)."
Object subclass: SimulatedDma [
  | bytes address |
  SimulatedDma class >> size: n address: a [ ^self new setSize: n address: a ]
  setSize: n address: a [ bytes := String new: n. address := a ]
  size [ ^bytes size ]
  deviceAddress [ ^address ]
  contains: a count: n [ ^a >= address and: [a + n <= (address + bytes size)] ]
  check: pos count: n [
    (pos >= 0 and: [n >= 0 and: [pos + n <= bytes size]]) ifFalse: [^HardwareError signal: 'outside the DMA buffer']
  ]
  bytesAt: pos count: n [ self check: pos count: n. ^bytes copyFrom: pos + 1 to: pos + n ]
  bytesAt: pos put: aString [ self check: pos count: aString size. 1 to: aString size do: [:i | bytes at: pos + i put: (aString at: i)] ]
  release [ ]
]

"A frame queue standing for the kernel's packet file, for simulated cards."
Object subclass: SimulatedPacketFile [
  | mac delivered toSend records |
  SimulatedPacketFile class >> new [ ^super new setUp ]
  setUp [ delivered := OrderedCollection new. toSend := OrderedCollection new ]
  number [ ^nil ]
  waitKey [ ^nil ]
  wakes: anInterruptSet [ ]
  count [ ^toSend size ]
  acknowledge [ ]
  release [ ]
  mac [ ^mac ]
  up: bytes [ mac := bytes ]
  delivered [ ^delivered ]
  clear [ delivered := OrderedCollection new ]
  send: aFrame [ toSend add: aFrame ]
  deliver: records [
    | pos |
    pos := 1.
    [pos < records size] whileTrue: [ | n |
      n := (records at: pos) value + ((records at: pos + 1) value bitShift: 8).
      delivered add: (records copyFrom: pos + 2 to: pos + 1 + n).
      pos := pos + 2 + n]
  ]
  take [ | f | f := toSend asArray. toSend := OrderedCollection new. ^f ]
  rxRecords [ records isNil ifTrue: [records := String new: 12 + (8 * 64)]. ^records ]
  receiveFrom: aDma count: n [
    0 to: n - 1 do: [:i | | w |
      w := records word64At: 13 + (8 * i).
      delivered add: (aDma bytesAt: (w bitAnd: 16rFFFFFFFF) count: (w bitShift: -32))]
  ]
  sendInto: aDma at: offset stride: stride count: n [
    | out |
    out := OrderedCollection new.
    [out size < n and: [toSend notEmpty]] whileTrue: [ | f |
      f := toSend removeFirst.
      aDma bytesAt: offset + (out size * stride) put: f.
      out add: f size].
    ^out asArray
  ]
  lengthsSentInto: aDma at: offset stride: stride count: n [
    | lens s |
    lens := self sendInto: aDma at: offset stride: stride count: n.
    s := String new: 2 * lens size.
    lens doWithIndex: [:l :i | s basicAt: 2 * i - 1 put: (l bitAnd: 255). s basicAt: 2 * i put: (l bitShift: -8)].
    ^s
  ]
  address [ ^nil ]
]

"The registers and DMA of an Intel PRO/1000 as E1000Driver uses them, simulated (#624): reset,
 address, receive and transmit rings in SimulatedDma memory (descriptors read and written as
 the card does), the cause register cleared by its read, the line raised for a received frame.
 receive: puts a frame in the next free descriptor; hostile: writes any descriptor content (a
 card or a hypervisor that cannot be trusted), wire: the frames sent."
Object subclass: SimulatedE1000 [
  | regs memory line wire mac |
  SimulatedE1000 class >> new [ ^super new setUp ]
  setUp [
    regs := Dictionary new. memory := OrderedCollection new. wire := OrderedCollection new.
    line := SimulatedInterruptLine new.
    mac := #(16r52 16r54 16r00 16r12 16r34 16r56).
    regs at: 16r5400 put: (((mac at: 1) + ((mac at: 2) bitShift: 8)) + ((mac at: 3) bitShift: 16)) + ((mac at: 4) bitShift: 24).
    regs at: 16r5404 put: (mac at: 5) + ((mac at: 6) bitShift: 8).
    regs at: 8 put: 2
  ]
  line [ ^line ]
  wire [ ^wire ]
  dma: n [ | b | b := SimulatedDma size: n address: 16r100000 * (memory size + 1). memory add: b. ^b ]
  "the driver's objects, as E1000Driver class >> pciDriver grants them, with rings of 32
   descriptors (the driver follows the buffers' size), so tests go round them quickly"
  SimulatedE1000 class >> ring [ ^32 ]
  objects: packets [
    | n |
    n := self class ring.
    ^{self. line. self dma: 16 * n. self dma: 16 * n.
      self dma: E1000Driver buffer * n. self dma: E1000Driver buffer * n. packets}
  ]
  "a register as MmioRegion>>register:width: gives it"
  register: r width: w [ ^SimulatedRegister on: self at: r ]
  reg: r [ ^regs at: r ifAbsent: [0] ]
  longAt: r [ | v | v := self reg: r. r = 16rC0 ifTrue: [regs at: 16rC0 put: 0]. ^v ]
  longAt: r put: v [
    (r = 0 and: [(v bitAnd: (1 bitShift: 26)) ~= 0]) ifTrue: [
      "reset: the rings and enables forgotten, the address kept"
      #(16r100 16r400 16r2810 16r2818 16r3810 16r3818 16rD0) do: [:k | regs removeKey: k ifAbsent: [nil]].
      ^regs at: 0 put: v - (1 bitShift: 26)].
    regs at: r put: v.
    r = 16r3818 ifTrue: [self transmit].
    ^v
  ]
  "the simulated memory holding n bytes at a device address, and the offset there"
  at: a count: n [
    memory do: [:b | (b contains: a count: n) ifTrue: [^b -> (a - b deviceAddress)]].
    ^HardwareError signal: 'DMA outside the buffers: ' , (a printString: 16)
  ]
  read: a count: n [ | p | p := self at: a count: n. ^p key bytesAt: p value count: n ]
  write: a bytes: s [ | p | p := self at: a count: s size. p key bytesAt: p value put: s ]
  le: v width: w [ | s | s := String new: w. 1 to: w do: [:i | s at: i put: (Character value: ((v bitShift: 8 - (8 * i)) bitAnd: 255))]. ^s ]
  uint: s [ | v | v := 0. s size to: 1 by: -1 do: [:i | v := (v bitShift: 8) + (s at: i) value]. ^v ]
  ring: base [ ^((self reg: base + 4) bitShift: 32) + (self reg: base) ]
  ringSize: base [ ^(self reg: base + 8) // 16 ]
  "a frame from the wire: false when the card has no free descriptor (or is not receiving)"
  receive: aFrame [
    | head n desc |
    ((self reg: 16r100) bitAnd: 2) = 0 ifTrue: [^false].
    n := self ringSize: 16r2800.
    head := self reg: 16r2810.
    head = (self reg: 16r2818) ifTrue: [^false].
    desc := self ring: 16r2800.
    self write: (self uint: (self read: desc + (16 * head) count: 8)) bytes: aFrame.
    self write: desc + (16 * head) + 8 bytes: (self le: aFrame size width: 2) , (String new: 2 withAll: (Character value: 0)) , (String with: (Character value: 3) with: (Character value: 0)) , (String new: 2 withAll: (Character value: 0)).
    regs at: 16r2810 put: (head + 1) \\ n.
    self cause: (1 bitShift: 7).
    ^true
  ]
  "any length, status and errors in the next receive descriptor (the buffer address kept)"
  hostileLength: len status: st errors: er [
    | head desc |
    head := self reg: 16r2810.
    desc := self ring: 16r2800.
    self write: desc + (16 * head) + 8 bytes: (self le: len width: 2) , (String new: 2 withAll: (Character value: 0)) , (String with: (Character value: st) with: (Character value: er)) , (String new: 2 withAll: (Character value: 0)).
    regs at: 16r2810 put: (head + 1) \\ (self ringSize: 16r2800).
    self cause: (1 bitShift: 7)
  ]
  cause: bit [
    regs at: 16rC0 put: ((self reg: 16rC0) bitOr: bit).
    ((self reg: 16rD0) bitAnd: bit) ~= 0 ifTrue: [line raise]
  ]
  "the descriptors from head to tail: their frames on the wire, done"
  transmit [
    | head tail n desc |
    ((self reg: 16r400) bitAnd: 2) = 0 ifTrue: [^self].
    n := self ringSize: 16r3800.
    desc := self ring: 16r3800.
    head := self reg: 16r3810. tail := self reg: 16r3818.
    [head ~= tail] whileTrue: [ | d len |
      d := self read: desc + (16 * head) count: 16.
      len := self uint: (d copyFrom: 9 to: 10).
      wire add: (self read: (self uint: (d copyFrom: 1 to: 8)) count: len).
      self write: desc + (16 * head) + 12 bytes: (String with: (Character value: 1)).
      head := (head + 1) \\ n].
    regs at: 16r3810 put: head
  ]
]

"A register of a simulated device, as MmioRegister answers"
Object subclass: SimulatedRegister [
  | device offset |
  SimulatedRegister class >> on: aDevice at: r [ ^self new setDevice: aDevice offset: r ]
  setDevice: d offset: r [ device := d. offset := r ]
  value [ ^device longAt: offset ]
  value: v [ ^device longAt: offset put: v ]
]

"The packet-file protocol of a network driver (E1000Driver) for a stack in Smalltalk (IpStack,
 st/kernel/88-netip.st, #625) instead of the kernel's: the frames the card received are copied
 out of the driver's DMA buffer and handed to the stack's process (IpStackRunner>>deliver:); the
 stack's frames (transmit:, from its process) wait here, 256 at most, until the driver copies them
 into its buffers, and wake it (its InterruptSet). The stack takes the card's address when the
 driver brings it up."
Object subclass: IpStackLink [
  | runner outgoing records events mac dropped |
  IpStackLink class >> on: anIpStackRunner [ ^self new setRunner: anIpStackRunner ]
  "the machine's network card given to anIpStack instead of the kernel's stack: the machine's
   device manager stopped, a manager of its own started with the e1000 driver on a link to the
   stack; the stack's runner, started, once the card is up (3 s at most). Until the stack in
   Smalltalk replaces the kernel's (#631)"
  IpStackLink class >> takeCardFor: anIpStack [
    | dm runner link end |
    DeviceManager system stop.
    runner := IpStackRunner on: anIpStack.
    link := self on: runner.
    runner start.
    dm := DeviceManager on: Hardware system.
    dm register: (E1000Driver pciDriverWith: [:hw | link]).
    dm scan.
    end := Delay millisecondClock + 3000.
    [link mac isNil and: [Delay millisecondClock < end]] whileTrue: [(Delay forMilliseconds: 10) wait].
    link mac isNil ifTrue: [^HardwareError signal: 'e1000: the card did not come up'].
    runner sync: [:st | st mac].
    ^runner
  ]
  setRunner: r [ runner := r. outgoing := SharedQueue new. dropped := 0 ]
  runner [ ^runner ]
  number [ ^nil ]
  waitKey [ ^nil ]
  wakes: anInterruptSet [ events := anInterruptSet ]
  "frames waiting to be sent"
  count [ ^outgoing size ]
  acknowledge [ ]
  release [ ]
  dropped [ ^dropped ]
  mac [ ^mac ]
  up: macBytes [
    mac := macBytes copy.
    runner do: [:stack | stack mac: macBytes. stack link: self]
  ]
  "the link's side for the stack: a frame to send"
  transmit: bytes [
    outgoing size >= 256 ifTrue: [^dropped := dropped + 1].
    outgoing nextPut: bytes.
    events isNil ifFalse: [events wake]
  ]
  rxRecords [ records isNil ifTrue: [records := String new: 12 + (8 * 64)]. ^records ]
  "the frames at the places of rxRecords (offset and length, checked by the driver) in aDmaBuffer"
  receiveFrom: aDmaBuffer count: n [
    0 to: n - 1 do: [:i | | w |
      w := records word64At: 13 + (8 * i).
      runner deliver: (aDmaBuffer bytesAt: (w bitAnd: 16rFFFFFFFF) count: (w bitShift: -32))]
  ]
  "up to n waiting frames copied into aDmaBuffer from offset, one per stride: their lengths
   (16 bits, little-endian)"
  lengthsSentInto: aDmaBuffer at: offset stride: stride count: n [
    | lens k f |
    lens := String new: 2 * n.
    k := 0.
    [k < n and: [(f := outgoing tryNext) notNil]] whileTrue: [
      (f size between: 14 and: stride)
        ifTrue: [
          aDmaBuffer bytesAt: offset + (k * stride) put: f.
          k := k + 1.
          lens basicAt: 2 * k - 1 put: (f size bitAnd: 255).
          lens basicAt: 2 * k put: (f size bitShift: -8)]
        ifFalse: [dropped := dropped + 1]].
    ^lens copyFrom: 1 to: 2 * k
  ]
  address [ ^nil ]
]

"A request to an AhciDriver, from another process: the driver's process runs it and signals"
Object subclass: AhciRequest [
  | block done result error |
  AhciRequest class >> on: aBlock [ ^self new setBlock: aBlock ]
  setBlock: aBlock [ block := aBlock. done := Semaphore new ]
  "in the driver's process"
  runOn: aDriver [
    [result := block value: aDriver] on: Error do: [:e | error := e messageText].
    done signal
  ]
  "in the client's: the result, or a HardwareError (the driver's, or none within ms)"
  waitTimeoutMs: ms [
    (done waitTimeoutMs: ms) ifFalse: [^HardwareError signal: 'ahci: no answer within ' , ms printString , ' ms'].
    error isNil ifFalse: [^HardwareError signal: error].
    ^result
  ]
]

"A SATA disk on an AHCI controller driven from Smalltalk (#629): the controllers the kernel leaves
 (all but its disk's: the boot disk holds the image and the files the VM runs on, and every file
 operation is a synchronous call into the kernel's file system, which cannot wait for a Smalltalk
 process). The first port with a disk; its command list, received FIS and one command table in a
 DMA page, the data through a DMA buffer of 64 KiB (128 sectors a command). A block device of
 512-byte sectors: read:count:, write:bytes:, flush, from any process (the driver's process runs
 the commands in turn, supervised in its light vat). The device's answers are bounded: IDENTIFY
 read at fixed places, the capacity and model checked, every command waited for 10 s at most."
Object subclass: AhciDriver [
  | regs line ctl data port sectors model function requests commands interrupts |
  All := nil.
  AhciDriver class >> sharedVariables [ ^#(#All) ]
  "the disks driven, in the order they came up (a restarted driver replaces its disk)"
  AhciDriver class >> all [ All isNil ifTrue: [All := OrderedCollection new]. ^All ]
  AhciDriver class >> current [ ^self all isEmpty ifTrue: [nil] ifFalse: [self all first] ]
  AhciDriver class >> dataBytes [ ^65536 ]
  "every AHCI controller left to Smalltalk (class 1, subclass 6, interface 1)"
  AhciDriver class >> pciDriver [
    ^(PciDriver name: 'ahci' match: [:f | f classCode = 1 and: [f subclassCode = 6 and: [f progIf = 1]]])
      grant: [:f :hw |
        f enableMemoryAndDma.
        {hw memoryOf: f bar: 5. self lineOf: f on: hw. hw dmaBuffer: 4096. hw dmaBuffer: self dataBytes. f}]
      run: [:objs | | d |
        d := self new setObjects: objs.
        d setUp.
        All := (self all reject: [:x | x function = d function]) asOrderedCollection.
        All add: d.
        d serve]
      cleanup: [:objs |
        [(self new setObjects: objs) shutDown] on: Error do: [:e | nil].
        objs do: [:o | (o respondsTo: #release) ifTrue: [o release]]];
      priority: 6;
      yourself
  ]
  "its line, shared with the kernel's device when it is the line of the kernel's disk or card
   (PCI lines are shared); nil without one (the driver then polls)"
  AhciDriver class >> lineOf: f on: hw [
    | n |
    f interruptPin = 0 ifTrue: [^nil].
    n := f interruptLine.
    (n between: 0 and: 15) ifFalse: [^nil].
    ((hw lineState: n) at: 2) = 'kernel' ifTrue: [^hw sharedIrq: n].
    ^hw irq: n
  ]
  setObjects: objs [
    regs := objs first. line := objs at: 2. ctl := objs at: 3. data := objs at: 4.
    port := nil. sectors := 0. commands := 0. interrupts := 0.
    function := (objs at: 5) printString.
    model := ''.
    requests := SharedQueue new
  ]
  "where it is on the PCI bus"
  function [ ^function ]
  "the port in use, its sectors, the disk's model"
  port [ ^port ]
  sectors [ ^sectors ]
  blocks [ ^sectors ]
  blockSize [ ^512 ]
  model [ ^model ]
  commands [ ^commands ]
  interrupts [ ^interrupts ]
  maxSectors [ ^self class dataBytes // 512 ]
  pr: off [ ^regs longAt: 16r100 + (16r80 * port) + off ]
  pr: off put: v [ ^regs longAt: 16r100 + (16r80 * port) + off put: v ]
  "waits (1 ms steps, ms at most) until aBlock answers true: whether it did"
  waitMs: ms until: aBlock [
    1 to: ms do: [:i | aBlock value ifTrue: [^true]. (Delay forMilliseconds: 1) wait].
    ^aBlock value
  ]
  le: v width: w [ | s x | s := String new: w. x := v. 1 to: w do: [:i | s basicAt: i put: (x bitAnd: 255). x := x bitShift: -8]. ^s ]
  "AHCI mode; the first implemented port with a device present and an ATA signature; stopped,
   given the DMA page, started; then IDENTIFY"
  setUp [
    | pi ssts a |
    (ctl deviceAddress \\ 4096) = 0 ifFalse: [^HardwareError signal: 'ahci: a DMA page not aligned'].
    regs longAt: 4 put: ((regs longAt: 4) bitOr: 16r80000000).
    pi := regs longAt: 16rC.
    port := (0 to: 31) detect: [:i |
      (pi bitAnd: (1 bitShift: i)) ~= 0 and: [
        ssts := regs longAt: 16r100 + (16r80 * i) + 16r28.
        (ssts bitAnd: 15) = 3 and: [((ssts bitShift: -8) bitAnd: 15) = 1 and: [(regs longAt: 16r100 + (16r80 * i) + 16r24) = 16r101]]]]
      ifNone: [^HardwareError signal: 'ahci: no disk on the controller'].
    self stop.
    a := ctl deviceAddress.
    ctl bytesAt: 0 put: (String new: 4096).
    self pr: 0 put: (a bitAnd: 16rFFFFFFFF).
    self pr: 4 put: (a bitShift: -32).
    self pr: 8 put: (a + 1024 bitAnd: 16rFFFFFFFF).
    self pr: 16rC put: (a + 1024 bitShift: -32).
    self pr: 16r30 put: 16rFFFFFFFF.
    self pr: 16r10 put: 16rFFFFFFFF.
    regs longAt: 8 put: 16rFFFFFFFF.
    "device-to-host register FIS, PIO setup, DMA setup, set device bits, descriptor done, task file error"
    self pr: 16r14 put: 2r101111 + (1 bitShift: 30).
    self pr: 16r18 put: ((self pr: 16r18) bitOr: 16r10).
    (self waitMs: 1000 until: [((self pr: 16r20) bitAnd: 16r88) = 0]) ifFalse: [^HardwareError signal: 'ahci: the disk stays busy'].
    self pr: 16r18 put: ((self pr: 16r18) bitOr: 1).
    line isNil ifFalse: [line count. regs longAt: 4 put: ((regs longAt: 4) bitOr: 2)].
    self identify
  ]
  "the driver ended, maybe in the middle of a command (the supervisor's cleanup, on a driver made
   anew: the port found by the command list it was given). First the controller's interrupts off,
   then the port stopped and its status cleared: the line is given back to the kernel's device that
   shares it, unmasked and without a handler for this controller, so a status left here would
   interrupt for ever (#771); and the DMA buffers are freed next"
  shutDown [
    | pi a |
    regs longAt: 4 put: ((regs longAt: 4) bitAnd: 16rFFFFFFFD).
    pi := regs longAt: 16rC.
    a := ctl deviceAddress bitAnd: 16rFFFFFFFF.
    port := (0 to: 31) detect: [:i |
      (pi bitAnd: (1 bitShift: i)) ~= 0 and: [(regs longAt: 16r100 + (16r80 * i)) = a]] ifNone: [^self].
    self pr: 16r14 put: 0.
    self stop.
    self takeStatus
  ]
  "the port's interrupt status, cleared there and in the controller (which lets its line go)"
  takeStatus [
    | is |
    is := self pr: 16r10.
    is ~= 0 ifTrue: [self pr: 16r10 put: is. regs longAt: 8 put: (1 bitShift: port)].
    ^is
  ]
  "the port stopped (command list, then FIS receive), 500 ms at most each"
  stop [
    port isNil ifTrue: [^self].
    self pr: 16r18 put: ((self pr: 16r18) bitAnd: 16rFFFFFFFE).
    (self waitMs: 500 until: [((self pr: 16r18) bitAnd: 16r8000) = 0]) ifFalse: [^HardwareError signal: 'ahci: the port does not stop'].
    self pr: 16r18 put: ((self pr: 16r18) bitAnd: 16rFFFFFFEF).
    (self waitMs: 500 until: [((self pr: 16r18) bitAnd: 16r4000) = 0]) ifFalse: [^HardwareError signal: 'ahci: the port does not stop']
  ]
  "the capacity (LBA48 or 28) and model from IDENTIFY's 512 bytes; logical sectors of 512 bytes only"
  identify [
    | id w n |
    self command: 16rEC lba: 0 count: 0 write: false bytes: 512.
    id := data bytesAt: 0 count: 512.
    w := [:i | (id at: 2 * i + 1) value + ((id at: 2 * i + 2) value bitShift: 8)].
    n := ((w value: 83) bitAnd: 1024) ~= 0
      ifTrue: [(0 to: 3) inject: 0 into: [:s :i | s + ((w value: 100 + i) bitShift: 16 * i)]]
      ifFalse: [(w value: 60) + ((w value: 61) bitShift: 16)].
    (((w value: 106) bitAnd: 16rC000) = 16r4000 and: [((w value: 106) bitAnd: 4096) ~= 0])
      ifTrue: [^HardwareError signal: 'ahci: logical sectors larger than 512 bytes'].
    (n between: 1 and: (1 bitShift: 48) - 1) ifFalse: [^HardwareError signal: 'ahci: no capacity'].
    sectors := n.
    model := String new: 40.
    0 to: 19 do: [:i |
      model at: 2 * i + 1 put: (Character value: (id at: 55 + (2 * i) + 1) value).
      model at: 2 * i + 2 put: (Character value: (id at: 55 + (2 * i)) value)].
    1 to: 40 do: [:i | ((model at: i) value between: 32 and: 126) ifFalse: [model at: i put: $?]].
    model := model trimSeparators
  ]
  "one command on slot 0, bytes moved through the data buffer; waited for 10 s at most (the
   interrupt, or 1 ms polls without a line; under QEMU a command is mostly done by the first
   look); a task file error or a timeout raises"
  command: cmd lba: lba count: n write: w bytes: bytes [
    | t fis end is |
    t := ctl deviceAddress + 1280.
    ctl bytesAt: 0 put: (self le: (5 + (w ifTrue: [64] ifFalse: [0])) + (bytes > 0 ifTrue: [65536] ifFalse: [0]) width: 4) ,
      (self le: 0 width: 4) , (self le: t width: 8).
    fis := String new: 128.
    fis basicAt: 1 put: 16r27; basicAt: 2 put: 16r80; basicAt: 3 put: cmd; basicAt: 8 put: 16r40.
    #(5 6 7 9 10 11) doWithIndex: [:k :i | fis basicAt: k put: ((lba bitShift: -8 * (i - 1)) bitAnd: 255)].
    fis basicAt: 13 put: (n bitAnd: 255); basicAt: 14 put: (n bitShift: -8).
    ctl bytesAt: 1280 put: fis , (self le: data deviceAddress width: 8) , (self le: 0 width: 4) ,
      (self le: ((bytes max: 2) - 1) + 16r80000000 width: 4).
    (self waitMs: 1000 until: [((self pr: 16r20) bitAnd: 16r88) = 0]) ifFalse: [^HardwareError signal: 'ahci: the disk stays busy'].
    self pr: 16r38 put: 1.
    commands := commands + 1.
    end := Delay millisecondClock + 10000.
    [is := self takeStatus.
     ((is bitAnd: 16r40000000) ~= 0 or: [((self pr: 16r20) bitAnd: 1) ~= 0]) ifTrue: [
       ^HardwareError signal: 'ahci: disk error (command ' , (cmd printString: 16) , ', status ' , ((self pr: 16r20) printString: 16) , ')'].
     ((self pr: 16r38) bitAnd: 1) = 0] whileFalse: [
      Delay millisecondClock > end ifTrue: [^HardwareError signal: 'ahci: timeout (command ' , (cmd printString: 16) , ')'].
      line isNil
        ifTrue: [(Delay forMilliseconds: 1) wait]
        ifFalse: [interrupts := interrupts + (line waitTimeoutMs: 100). line acknowledge]].
    "the status again: a command that ended between the two looks above left it set, and the line
     would be held until the next command (#771)"
    self takeStatus.
    "the line (held by the kernel if level-triggered) let through"
    line isNil ifFalse: [interrupts := interrupts + line count. line acknowledge]
  ]
  check: lba count: n [
    (lba isInteger and: [n isInteger and: [lba >= 0 and: [n >= 0 and: [lba + n <= sectors]]]])
      ifFalse: [^HardwareError signal: 'ahci: sectors ' , lba printString , '+' , n printString , ' outside the disk of ' , sectors printString]
  ]
  "in the driver's process: n sectors from lba, 128 a command"
  readNow: lba count: n [
    | out k done |
    self check: lba count: n.
    out := WriteStream on: (String new: 512 * n).
    done := 0.
    [done < n] whileTrue: [
      k := n - done min: self maxSectors.
      self command: 16r25 lba: lba + done count: k write: false bytes: 512 * k.
      out nextPutAll: (data bytesAt: 0 count: 512 * k).
      done := done + k].
    ^out contents
  ]
  writeNow: lba bytes: aString [
    | n k done |
    (aString isString and: [aString size \\ 512 = 0]) ifFalse: [^HardwareError signal: 'ahci: whole sectors only'].
    n := aString size // 512.
    self check: lba count: n.
    done := 0.
    [done < n] whileTrue: [
      k := n - done min: self maxSectors.
      data bytesAt: 0 put: (aString copyFrom: 512 * done + 1 to: 512 * (done + k)).
      self command: 16r35 lba: lba + done count: k write: true bytes: 512 * k.
      done := done + k].
    ^aString
  ]
  "the driver's loop: the requests in turn"
  serve [ [true] whileTrue: [requests next runOn: self] ]
  submit: aBlock [ | r | r := AhciRequest on: aBlock. requests nextPut: r. ^r waitTimeoutMs: 30000 ]
  "from any process: n sectors from lba (a String), sectors written from lba, the disk's cache
   written out"
  read: lba count: n [ ^self submit: [:d | d readNow: lba count: n] ]
  write: lba bytes: aString [ ^self submit: [:d | d writeNow: lba bytes: aString] ]
  flush [ ^self submit: [:d | d command: 16rEA lba: 0 count: 0 write: false bytes: 0] ]
  printOn: aStream [
    aStream nextPutAll: 'AhciDriver '; nextPutAll: model; nextPutAll: ', '; print: sectors; nextPutAll: ' sectors'
  ]
]
