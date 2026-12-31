"The network card driven from Smalltalk (#624): started at boot by the machine's device manager,
 supervised in its light vat, it hands the frames to the kernel's stack through /dev/netif. DHCP
 from QEMU's user network, a connection to the host's server (tests/os/run.sh, it answers a line
 in capitals), edu on the card's line as a second Smalltalk holder (factorials by interrupt while
 the card works), then the driver killed: the supervisor starts it again on fresh buffers and the
 stack, kept, connects again. Last, malformed writes to the packet file refused whole (frames, and copies to and from DMA
 buffers), and 1500
 frames of random bytes after Ethernet headers for the machine (IPv4, ARP, IPv6 or anything)
 handed to the kernel's stack, which still connects."
Eval [
  | hw dm nic sup edu f line ask st rec bad x rnd mac ok dma k |
  hw := Hardware system.
  dm := DeviceManager system.
  nic := hw pci functions detect: [:x | x vendorId = 16r8086 and: [x deviceId = 16r100E]].
  sup := dm supervisorOf: nic.
  Transcript showCr: 'driver: ' , sup printString.
  Transcript showCr: 'address: ' , (PacketFile on: hw) address.
  st := hw lineState: nic interruptLine.
  Transcript showCr: 'line:' , ((st copyFrom: 2 to: st size) inject: '' into: [:a :w | a , ' ' , w]).
  ask := [:text | | s r |
    s := Socket connectTo: '10.0.2.2' port: 47311.
    s waitConnected.
    s sendLine: text.
    r := s nextLine.
    s close.
    r].
  Transcript showCr: (ask value: 'through the smalltalk driver').
  f := hw pci functions detect: [:x | x vendorId = 16r1234 and: [x deviceId = 16r11E8]].
  Transcript showCr: 'edu on the card''s line: ' , (f interruptLine = nic interruptLine) printString.
  f enableMemoryAndDma.
  line := hw irq: f interruptLine.
  edu := (EduDevice on: (hw memoryOf: f bar: 0)) interruptsOn: line.
  Transcript showCr: '10 factorial by interrupt: ' , (edu factorial: 10) printString.
  Transcript showCr: (ask value: 'while edu shares the line').
  Transcript showCr: '6 factorial by interrupt: ' , (edu factorial: 6) printString.
  line release.
  sup process terminate.
  "killed from outside: the supervisor starts it again"
  1 to: 300 do: [:i | sup restarts < 1 ifTrue: [(Delay forMilliseconds: 10) wait]].
  Transcript showCr: 'restarted: ' , sup restarts printString , ', ' , sup printString.
  Transcript showCr: (ask value: 'after a restart').
  Transcript showCr: 'address kept: ' , (PacketFile on: hw) address.
  rec := [:frame | (String with: (Character value: (frame size bitAnd: 255)) with: (Character value: (frame size bitShift: -8))) , frame].
  bad := {(rec value: (String new: 13)) -> 'a frame of 13 bytes'. (rec value: (String new: 2049)) -> 'a frame of 2049 bytes'.
    ((rec value: (String new: 60)) copyFrom: 1 to: 40) -> 'a frame cut'. ((rec value: (String new: 60)) , 'x') -> 'a byte after'.
    ((1 to: 65) inject: '' into: [:a :i | a , (rec value: (String new: 60))]) -> '65 frames'. 'up 52:54:00' -> 'up with half an address'}.
  dma := hw dmaBuffer: 4096.
  k := dma fileNumber printString.
  bad := bad , {('rx ' , k , ' 4090:60') -> 'a frame outside the buffer'. ('rx ' , k , ' 0:13') -> 'a short frame in a buffer'.
    'rx 99999 0:60' -> 'no such buffer'. ('rx ' , k , ' 0:60 x') -> 'a malformed place'. ('tx ' , k , ' 0 100 1') -> 'a stride under 2048'.
    ('tx ' , k , ' 0 2048 3') -> 'frames to send outside the buffer'. ('tx ' , k , ' 0 2048 65') -> '65 frames to send'}.
  bad do: [:a | Transcript showCr: a value , ': ' , ((hw sys: 12 a: '/dev/netif' b: a key) < 0) printString].
  dma release.
  x := 12345.
  rnd := [:n | x := (x * 1103515245 + 12345) \\ 2147483648. (x bitShift: -8) \\ n].
  mac := String new: 6.
  #(16r52 16r54 16r00 16r12 16r34 16r56) doWithIndex: [:b :i | mac at: i put: (Character value: b)].
  ok := 0.
  1 to: 1500 do: [:i | | n frame type |
    n := (rnd value: 5) = 0 ifTrue: [rnd value: 1500] ifFalse: [rnd value: 120].
    type := #(#(8 0) #(8 6) #(16r86 16rDD) nil) at: (rnd value: 4) + 1.
    frame := WriteStream on: String new.
    frame nextPutAll: mac; nextPutAll: (String new: 6 withAll: (Character value: 2)).
    type isNil
      ifTrue: [frame nextPut: (Character value: (rnd value: 256)); nextPut: (Character value: (rnd value: 256))]
      ifFalse: [frame nextPut: (Character value: type first); nextPut: (Character value: type last)].
    "IPv4: a header that starts like one"
    type = #(8 0) ifTrue: [frame nextPut: (Character value: 16r45)].
    n timesRepeat: [frame nextPut: (Character value: (rnd value: 256))].
    (hw sys: 12 a: '/dev/netif' b: (rec value: frame contents)) = 0 ifTrue: [ok := ok + 1]].
  Transcript showCr: 'random frames taken: ' , ok printString.
  Transcript showCr: (ask value: 'after random frames')
]
