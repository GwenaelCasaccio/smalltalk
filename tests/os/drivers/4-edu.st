"Device memory and DMA for drivers in Smalltalk (#88), on QEMU's educational PCI device (edu,
 given by tests/os/run.sh): its registers through a MmioRegion of its BAR 0, a factorial computed
 by the device, bytes copied by its DMA engine from a DmaBuffer to the device and back into a
 narrower part of the buffer. Then what is refused: writes through read-only views, registers
 outside a region, the kernel's own device memory (the display adapter's frame buffer), more DMA
 buffers than the kernel allows, and /dev/mem and /dev/dma themselves under an attenuated
 capability and in a light vat, where the objects given before keep working."
Eval [
  | hw edu buf part weak vat r vga many |
  hw := Hardware system.
  edu := EduDevice findIn: hw.
  Transcript showCr: 'edu region: ' , edu regs size printString , ' bytes'.
  Transcript showCr: 'identification: ' , (edu identification printString: 16).
  Transcript showCr: 'alive: ' , edu isAlive printString.
  Transcript showCr: '10 factorial by the device: ' , (edu factorial: 10) printString.
  buf := hw dmaBuffer: 4096.
  Transcript showCr: buf printString , ', page-aligned: ' , (buf deviceAddress \\ 4096 = 0) printString.
  buf bytesAt: 0 put: 'bytes moved by DMA from Smalltalk'.
  edu send: buf count: 33 at: 0.
  part := buf from: 2048 size: 2048.
  edu receive: part count: 33 at: 0.
  Transcript showCr: 'back from the device: ' , (part bytesAt: 0 count: 33).
  Transcript showCr: 'seen in the whole buffer: ' , (buf bytesAt: 2048 count: 5).
  "refused by the objects"
  Transcript showCr: ([buf readOnly bytesAt: 0 put: 'x'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([part bytesAt: 2040 count: 16] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([edu regs readOnly longAt: 4 put: 1] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([(edu regs from: 0 size: 16) longAt: 16r20] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: ([edu regs longAt: 2] on: HardwareError do: [:e | e messageText]).
  "refused by the kernel"
  vga := hw pci functions detect: [:f | f classCode = 3].
  Transcript showCr: ([hw memoryOf: vga bar: 0] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'frame buffer: ' , (Fs sys: 44 a: '/dev/mem' b: (vga memoryBar: 0) printString , ' 4') printString.
  Transcript showCr: 'unaligned register: ' , (Fs sys: 44 a: '/dev/mem' b: (edu regs base + 2) printString , ' 4') printString.
  many := OrderedCollection new.
  Transcript showCr: ([20 timesRepeat: [many add: (hw dmaBuffer: 16r100000)]. 'all given'] on: HardwareError do: [:e | e messageText]).
  Transcript showCr: 'buffers given before the refusal: ' , many size printString.
  many do: [:b | b release].
  Transcript showCr: ([hw dmaBuffer: 16r100001] on: HardwareError do: [:e | e messageText]).
  "an attenuated capability and a light vat: no system calls, the objects held still work"
  weak := Capability system attenuateTo: #(#output).
  Fs useCapability: weak during: [
    Transcript showCr: 'direct /dev/mem: ' , (Fs sys: 44 a: '/dev/mem' b: edu regs base printString , ' 4') printString.
    Transcript showCr: 'direct /dev/dma: ' , (Fs sys: 12 a: '/dev/dma' b: '16') printString.
    Transcript showCr: 'its own region: ' , (edu identification printString: 16)].
  vat := Vat light.
  r := (vat run: [{
    (Fs sys: 12 a: '/dev/dma' b: '16') printString.
    (edu factorial: 5) printString.
    buf bytesAt: 0 count: 5}]) wait.
  vat stop.
  r do: [:x | Transcript showCr: 'in a light vat: ' , x].
  buf release.
  Transcript showCr: 'released: ' , ([buf bytesAt: 0 count: 1] on: HardwareError do: [:e | e messageText])
]
