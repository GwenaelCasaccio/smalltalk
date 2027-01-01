"The Smalltalk system on bare x86_64 (epic #81, step 3): the platform, the screen and the input
 devices. Loaded with the kernel into the image of os/mkimage (after st/kernel), on the bare-metal
 system only. The kernel (os/kernel) gives the devices as files (os/kernel/src/devfs.rs):
   /dev/fb0      the linear frame buffer, bytes B G R x, written with the WRITE_AT system call
   /dev/fbinfo   width height pitch
   /dev/kbd      PS/2 keyboard scan codes (set 1) received since the last read
   /dev/mouse    PS/2 mouse packets (3 bytes) received since the last read
                 (both with the kernel's Rust driver, rustdrv=ps2; otherwise the keyboard and
                 mouse come from Ps2Controller, a driver in Smalltalk: os/st/hardware.st)
 FramebufferDisplay plays the display helper (the protocol of 91-display.st) inside the VM: it
 keeps the screen image like DisplaySimulator, copies every change to the frame buffer, draws
 the mouse pointer there, and turns the keyboard and mouse bytes into the helper's events."

"The bare machine: no programs to run, no system clipboard, the screen is the frame buffer"
Platform subclass: BareMetalPlatform [
  name [ ^#bareMetal ]
  "one processor, no threads: containers run in the deterministic queue, as in the web page"
  templatePlacement [ ^'det' ]
  runsPrograms [ ^false ]
  clipboardBackend [ ^#none ]
  preferencesDirectory [ ^'/.st' ]
  "TLS trust anchors: none are shipped; a PEM bundle put there by the user (epic #587, step 6)"
  tlsAnchorPaths [ ^#('/etc/st/tls/anchors.pem') ]
  warmUpImage [ ^self ]
  "when os/mkimage writes the image: the native screen's caches (glyphs, icons, decorations) at
   scale 1, which make the first desktop frame much faster without a JIT"
  warmUpBinaryImage [ NativeCellDevice prewarmScales: #(1) ]
  displayTransport: options [
    | pair |
    (Fs exists: '/dev/fb0') ifFalse: [^DisplayError signal: 'no frame buffer'].
    pair := RpcMemoryTransport pair.
    FramebufferDisplay serve: pair last.
    ^pair first
  ]
]

"The drivers the system starts at each boot (a late source of os/recipe.rs, before the script or
 the REPL): the network card's when the kernel leaves it to Smalltalk (#624), bound by the
 machine's DeviceManager and supervised; like the kernel's own driver did, the address (DHCP)
 is waited for, 3 s at most. Nothing on a host (no /dev/drivers). A failure is reported, never
 raised: the system boots without the driver. The card's frames go to the TCP/IP stack in
 Smalltalk, and the sockets of this VM to other machines through it (#628; the default since
 2026-12-31); with the kernel word net=rust (ST_NET) they go to the kernel's smoltcp instead,
 through the packet file, as before (net=smalltalk is still accepted). Disks on the AHCI
 controllers other than the kernel's are driven from Smalltalk (#629)."
BareMetalPlatform class extend [
  startDrivers [
    | hw dm p end |
    (Fs exists: '/dev/drivers') ifFalse: [^self].
    [self startDisks] on: Error do: [:e | Transcript showCr: 'drivers: ' , e messageText].
    (Fs exists: '/dev/netif') ifFalse: [^self].
    [hw := Hardware system.
     (hw leavesToSmalltalk: 'e1000') ifFalse: [^self].
     (Fs getenv: 'ST_NET') = 'rust' ifFalse: [^self startStackInSmalltalk].
     dm := DeviceManager system.
     dm register: E1000Driver pciDriver.
     dm scan.
     p := PacketFile on: hw.
     end := Delay millisecondClock + 3000.
     [p address isNil and: [Delay millisecondClock < end]] whileTrue: [(Delay forMilliseconds: 10) wait]]
      on: Error do: [:e | Transcript showCr: 'drivers: ' , e messageText]
  ]
  "the AHCI controllers the kernel leaves (all but its disk's, #629): their disks driven from
   Smalltalk (AhciDriver all), each up within 2 s or reported"
  startDisks [
    | dm sups end |
    dm := DeviceManager system.
    dm register: AhciDriver pciDriver.
    sups := dm scan select: [:s | s name startsWith: 'ahci'].
    end := Delay millisecondClock + 2000.
    [AhciDriver all size < sups size and: [Delay millisecondClock < end and: [sups allSatisfy: [:s | s gaveUp not]]]]
      whileTrue: [(Delay forMilliseconds: 10) wait].
    AhciDriver all size < sups size ifTrue: [
      Transcript showCr: 'drivers: ahci: ' , (sups size - AhciDriver all size) printString , ' disk(s) not up'.
      sups do: [:s | s history do: [:h | Transcript showCr: 'drivers: ' , s name , ': ' , h value asString]]]
  ]
  "the card's driver on a link to an IpStack run by its own process; its address fixed by
   ST_NET_IP ('10.0.0.1/24', router ST_NET_GW) or asked by DHCP (5 s at most); then the sockets
   of this VM to other machines go through it (TcpSockets)"
  startStackInSmalltalk [
    | stack runner link dm a end i |
    stack := IpStack mac: '00:00:00:00:00:00'.
    a := Fs getenv: 'ST_NET_IP'.
    a isNil ifFalse: [
      i := a indexOf: $/.
      i = 0
        ifTrue: [stack address: a prefix: 24 gateway: (Fs getenv: 'ST_NET_GW')]
        ifFalse: [stack address: (a copyFrom: 1 to: i - 1) prefix: (a copyFrom: i + 1 to: a size) asInteger gateway: (Fs getenv: 'ST_NET_GW')]].
    runner := IpStackRunner on: stack.
    link := IpStackLink on: runner.
    runner start.
    dm := DeviceManager system.
    dm register: (E1000Driver pciDriverWith: [:hw | link]).
    dm scan.
    end := Delay millisecondClock + 3000.
    [link mac isNil and: [Delay millisecondClock < end]] whileTrue: [(Delay forMilliseconds: 10) wait].
    link mac isNil ifTrue: [^Transcript showCr: 'drivers: e1000: the card did not come up'].
    a isNil ifTrue: [(runner sync: [:s | s startDhcp]) waitBoundTimeoutMs: 5000].
    TcpSockets use: runner
  ]
]

"ST_PLATFORM=bare-metal is set by the kernel"
Platform class extend [
  current [
    | p |
    p := Fs getenv: 'ST_PLATFORM'.
    p = 'bare-metal' ifTrue: [^BareMetalPlatform new].
    ^p = 'web' ifTrue: [WebPlatform new] ifFalse: [NativePlatform new]
  ]
]

"Keyboard layouts: the character of each scan code (set 1, 0 to 88) without and with Shift, and
 with AltGr; 0: none. ST_KEYMAP (kernel command line keymap=fr) picks one; us by default."
Object subclass: ScanCodeLayout [
  | name base shift altGr |
  ScanCodeLayout class >> named: aName [
    aName = 'fr' ifTrue: [^self new setName: 'fr' base: self frBase shift: self frShift altGr: self frAltGr].
    ^self new setName: 'us' base: self usBase shift: self usShift altGr: nil
  ]
  ScanCodeLayout class >> usBase [ ^#(0 0 49 50 51 52 53 54 55 56 57 48 45 61 0 0 113 119 101 114 116 121 117 105 111 112 91 93 0 0 97 115 100 102 103 104 106 107 108 59 39 96 0 92 122 120 99 118 98 110 109 44 46 47 0 42 0 32 0 0 0 0 0 0 0 0 0 0 0 0 0 55 56 57 45 52 53 54 43 49 50 51 48 46 0 0 92 0 0) ]
  ScanCodeLayout class >> usShift [ ^#(0 0 33 64 35 36 37 94 38 42 40 41 95 43 0 0 81 87 69 82 84 89 85 73 79 80 123 125 0 0 65 83 68 70 71 72 74 75 76 58 34 126 0 124 90 88 67 86 66 78 77 60 62 63 0 42 0 32 0 0 0 0 0 0 0 0 0 0 0 0 0 55 56 57 45 52 53 54 43 49 50 51 48 46 0 0 124 0 0) ]
  ScanCodeLayout class >> frBase [ ^#(0 0 38 233 34 39 40 45 232 95 231 224 41 61 0 0 97 122 101 114 116 121 117 105 111 112 94 36 0 0 113 115 100 102 103 104 106 107 108 109 249 178 0 42 119 120 99 118 98 110 44 59 58 33 0 42 0 32 0 0 0 0 0 0 0 0 0 0 0 0 0 55 56 57 45 52 53 54 43 49 50 51 48 46 0 0 60 0 0) ]
  ScanCodeLayout class >> frShift [ ^#(0 0 49 50 51 52 53 54 55 56 57 48 176 43 0 0 65 90 69 82 84 89 85 73 79 80 168 163 0 0 81 83 68 70 71 72 74 75 76 77 37 0 0 181 87 88 67 86 66 78 63 46 47 167 0 42 0 32 0 0 0 0 0 0 0 0 0 0 0 0 0 55 56 57 45 52 53 54 43 49 50 51 48 46 0 0 62 0 0) ]
  ScanCodeLayout class >> frAltGr [ ^#(0 0 0 126 35 123 91 124 96 92 94 64 93 125 0 0 0 0 8364 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0) ]
  ScanCodeLayout class >> current [ ^self named: (Fs getenv: 'ST_KEYMAP') ]
  setName: n base: b shift: s altGr: a [ name := n. base := b. shift := s. altGr := a ]
  name [ ^name ]
  "code point of scan code c (0 for none); capsLock acts on letters only"
  codeOf: c shift: s altGr: g capsLock: k [
    | cp up |
    (c between: 0 and: 88) ifFalse: [^0].
    g ifTrue: [^altGr isNil ifTrue: [0] ifFalse: [altGr at: c + 1]].
    cp := (s ifTrue: [shift] ifFalse: [base]) at: c + 1.
    k ifTrue: [
      up := (s ifTrue: [base] ifFalse: [shift]) at: c + 1.
      ((Character value: cp) isLetter and: [(Character value: up) isLetter]) ifTrue: [^up]].
    ^cp
  ]
]

"The display helper on the frame buffer (protocol version 1: the desktop draws windows being
 dragged itself, and no system windows)"
DisplaySimulator subclass: FramebufferDisplay [
  | pitch closed pointerX pointerY pointerShown buttons packet layout shiftDown ctrlDown altDown altGrDown capsLock extended |
  "rows written to the frame buffer per system call (at most this many bytes)"
  ChunkBytes := 262144.
  "the helper whose screen is open"
  Current := nil.
  FramebufferDisplay class >> sharedVariables [ ^#(#Current) ]
  "a new screen size (#623): the Bochs adapter programmed from Smalltalk (BochsDisplay), then the
   helper's image and the frame buffer remade and the new size sent to the session as an event,
   like a window resized; done in the helper's own process, between two messages"
  FramebufferDisplay class >> setModeWidth: w height: h [
    Current isNil ifTrue: [^DisplayError signal: 'no screen open'].
    Current inject: {#mode. w. h}
  ]
  inject: anArray [ transport inbox nextPut: (Wire encode: anArray) ]
  FramebufferDisplay class >> serve: aTransport [ ^self serve: aTransport version: 1 ]
  "the pointer: X border, . inside"
  FramebufferDisplay class >> pointerShape [
    ^#('X          ' 'XX         ' 'X.X        ' 'X..X       ' 'X...X      ' 'X....X     ' 'X.....X    '
       'X......X   ' 'X.......X  ' 'X........X ' 'X.....XXXXX' 'X..X..X    ' 'X.X X..X   ' 'XX  X..X   '
       'X    X..X  ' '     X..X  ' '      XX   ')
  ]
  loop [ [super loop] ensure: [closed := true] ]
  serve: msg [
    | k |
    k := msg first.
    k == #hello ifTrue: [^self reply: {#hello. version. 'st-os frame buffer'}].
    k == #open ifTrue: [^self openScreen].
    "checksums from the kernel (Smalltalk takes minutes for them without a JIT): the frame buffer
     is the image, plus the pointer once shown"
    k == #shown ifTrue: [^self reply: {#shown. self class framebufferChecksum}].
    k == #checksum ifTrue: [^self reply: {#checksum. self class checksumOf: image}].
    "version 1: no system windows"
    k == #openWindow ifTrue: [^self].
    k == #mode ifTrue: [^self changeModeWidth: (msg at: 2) height: (msg at: 3)].
    super serve: msg.
    (k == #damage or: [k == #scroll]) ifTrue: [self flushTop: (msg at: 3) bottom: (msg at: 3) + (msg at: 5)]
  ]
  "the whole frame buffer, its size announced; the input devices read from then on"
  "the adapter programmed, then the screen opened again and its size sent (the old one if the
   adapter or the kernel refused the mode)"
  changeModeWidth: w height: h [
    [(BochsDisplay on: Hardware system) setWidth: w height: h] on: HardwareError do: [:e | nil].
    self openScreen
  ]
  openScreen [
    | info |
    Current := self.
    info := (Fs read: '/dev/fbinfo') substrings collect: [:s | s asInteger].
    pitch := info at: 3.
    image := Form width: (info at: 1) height: (info at: 2).
    pointerX := image width // 2. pointerY := image height // 2.
    pointerShown := false.
    self flushTop: 0 bottom: image height.
    closed isNil ifTrue: [
      closed := false.
      layout := ScanCodeLayout current.
      buttons := 0. packet := OrderedCollection new.
      shiftDown := ctrlDown := altDown := altGrDown := capsLock := extended := false.
      "the Smalltalk PS/2 driver set up before the size is announced: keys typed from then on
       wait in the controller (its set-up empties it)"
      (Fs exists: '/dev/kbd') ifFalse: [Ps2Controller current].
      [self inputLoop] fork].
    self reply: {#size. image width. image height. 1}
  ]

  "--- frame buffer"
  write: bytes from: start size: n at: position [
    | head b |
    head := position printString , ' '.
    b := ByteArray new: head size + n.
    1 to: head size do: [:i | b at: i put: (head at: i) value].
    b primReplaceFrom: head size + 1 to: head size + n with: bytes startingAt: start.
    ^Fs sys: 96 a: '/dev/fb0' b: b
  ]
  "rows top to bottom - 1 of the image to the frame buffer, the pointer drawn again over them"
  flushTop: t bottom: b [
    | top bottom stride rows y |
    image isNil ifTrue: [^self].
    top := t max: 0. bottom := b min: image height.
    top >= bottom ifTrue: [^self].
    stride := image width * 4.
    pitch = stride
      ifTrue: [
        rows := ChunkBytes // stride max: 1.
        y := top.
        [y < bottom] whileTrue: [ | n |
          n := rows min: bottom - y.
          self write: image bits from: y * stride + 1 size: n * stride at: y * pitch.
          y := y + n]]
      ifFalse: [top to: bottom - 1 do: [:row | self write: image bits from: row * stride + 1 size: stride at: row * pitch]].
    (pointerShown and: [pointerY < bottom and: [pointerY + self class pointerShape size > top]]) ifTrue: [self drawPointer]
  ]
  "the pointer over the image, in the frame buffer only (not in the image nor its checksum)"
  drawPointer [
    | shape w |
    shape := self class pointerShape.
    w := (shape first size min: image width - pointerX) max: 0.
    w = 0 ifTrue: [^self].
    1 to: (shape size min: image height - pointerY) do: [:r | | row y line |
      y := pointerY + r - 1.
      line := ByteArray new: w * 4.
      line primReplaceFrom: 1 to: w * 4 with: image bits startingAt: y * image width + pointerX * 4 + 1.
      1 to: w do: [:i | | c v |
        c := (shape at: r) at: i.
        c = $  ifFalse: [
          v := c = $X ifTrue: [0] ifFalse: [255].
          line at: i * 4 - 3 put: v; at: i * 4 - 2 put: v; at: i * 4 - 1 put: v]].
      self write: line from: 1 size: w * 4 at: y * pitch + (pointerX * 4)]
  ]
  movePointerX: x y: y [
    | oldY |
    oldY := pointerY.
    pointerX := x. pointerY := y.
    pointerShown ifFalse: [pointerShown := true. ^self drawPointer].
    self flushTop: oldY bottom: oldY + self class pointerShape size.
    self drawPointer
  ]
  "checksum of the frame buffer, as the helper's (FNV-1a of the B G R bytes), the pointer included
   once it is shown"
  FramebufferDisplay class >> framebufferChecksum [ ^(Fs read: '/dev/fbsum') asInteger ]
  "the pixels of aRect on the screen, read back from the frame buffer (tests)"
  FramebufferDisplay class >> screenRect: aRect [
    | info pitch f stride |
    info := (Fs read: '/dev/fbinfo') substrings collect: [:s | s asInteger].
    pitch := info at: 3.
    f := Form width: aRect width height: aRect height.
    stride := aRect width * 4.
    0 to: aRect height - 1 do: [:r | | row |
      Fs sys: 44 a: '/dev/fb0' b: (aRect top + r * pitch + (aRect left * 4)) printString , ' ' , stride printString.
      row := Fs primFetch.
      f bits primReplaceFrom: r * stride + 1 to: r * stride + stride with: row startingAt: 1].
    ^f
  ]
  "DisplaySimulator class>>checksumOf:, computed by the kernel"
  FramebufferDisplay class >> checksumOf: aForm [
    Fs write: '/dev/checksum' with: aForm bits.
    ^(Fs read: '/dev/checksum') asInteger
  ]

  "--- input"
  "the keyboard and mouse: from the Smalltalk driver (Ps2Controller, woken by their interrupts),
   or with the kernel's Rust driver (rustdrv=ps2) from /dev/kbd and /dev/mouse every 10 ms"
  inputLoop [
    | kbd mouse bytes wake sup |
    kbd := Fs exists: '/dev/kbd'. mouse := Fs exists: '/dev/mouse'.
    (kbd or: [mouse]) ifFalse: [
      Ps2Controller current isNil ifTrue: [^self].
      Ps2Controller isDirect ifTrue: [
        Processor activeProcess priority: Ps2Controller priority.
        ^Ps2Controller current runKeyboard: [:b | self scanCode: b] mouse: [:b | self mouseByte: b] while: [closed not]].
      "the driver in its own light vat, supervised (#621), above the compositor (the devices hold
       a few bytes only); it only hands the bytes over (mouse bytes + 256), decoded here at the
       compositor's priority: decoding never delays the driver"
      bytes := SharedQueue new.
      wake := Semaphore new.
      sup := Ps2Controller
        supervisedKeyboard: [:b | bytes nextPut: b. wake signal]
        mouse: [:b | bytes nextPut: b + 256. wake signal].
      Processor activeProcess priority: Ps2Controller priority - 1.
      sup start.
      [closed] whileFalse: [ | b |
        wake waitTimeoutMs: 100.
        [(b := bytes tryNext) notNil] whileTrue: [b < 256 ifTrue: [self scanCode: b] ifFalse: [self mouseByte: b - 256]]].
      ^sup stop].
    [closed] whileFalse: [
      kbd ifTrue: [(Fs read: '/dev/kbd') do: [:c | self scanCode: c value]].
      mouse ifTrue: [(Fs read: '/dev/mouse') do: [:c | self mouseByte: c value]].
      (Delay forMilliseconds: 10) wait]
  ]
  "modifiers as the helper sends them: 1 Shift, 2 Ctrl, 4 Alt"
  mods [ ^(shiftDown ifTrue: [1] ifFalse: [0]) + (ctrlDown ifTrue: [2] ifFalse: [0]) + (altDown ifTrue: [4] ifFalse: [0]) ]
  "a byte from the keyboard: scan code set 1, 0xE0 before the extended keys, bit 7 on release"
  scanCode: b [
    | ext pressed c name cp |
    b = 16rE0 ifTrue: [^extended := true].
    ext := extended. extended := false.
    (b = 16rE1 or: [b = 16rFA or: [b = 16rFE]]) ifTrue: [^self].
    pressed := b < 128. c := b bitAnd: 127.
    (ext not and: [c = 16r2A or: [c = 16r36]]) ifTrue: [^shiftDown := pressed].
    c = 16r1D ifTrue: [^ctrlDown := pressed].
    c = 16r38 ifTrue: [^ext ifTrue: [altGrDown := pressed] ifFalse: [altDown := pressed]].
    (ext and: [c = 16r2A]) ifTrue: [^self].
    c = 16r3A ifTrue: [pressed ifTrue: [capsLock := capsLock not]. ^self].
    pressed ifFalse: [^self].
    name := ext ifTrue: [self class extendedNames at: c ifAbsent: [nil]] ifFalse: [self class specialNames at: c ifAbsent: [nil]].
    cp := 0.
    name isNil ifTrue: [
      ext ifTrue: [^self].
      cp := layout codeOf: c shift: shiftDown altGr: altGrDown capsLock: capsLock.
      cp = 0 ifTrue: [^self].
      name := String with: (Character value: cp)].
    self reply: {#key. name. cp. self mods. true}
  ]
  FramebufferDisplay class >> specialNames [
    | d |
    d := Dictionary new.
    d at: 16r01 put: 'Escape'; at: 16r0E put: 'BackSpace'; at: 16r0F put: 'Tab'; at: 16r1C put: 'Return'.
    1 to: 10 do: [:i | d at: 16r3A + i put: 'F' , i printString].
    d at: 16r57 put: 'F11'; at: 16r58 put: 'F12'.
    ^d
  ]
  FramebufferDisplay class >> extendedNames [
    | d |
    d := Dictionary new.
    d at: 16r1C put: 'KP_Enter'; at: 16r47 put: 'Home'; at: 16r48 put: 'Up'; at: 16r49 put: 'Page_Up'.
    d at: 16r4B put: 'Left'; at: 16r4D put: 'Right'; at: 16r4F put: 'End'; at: 16r50 put: 'Down'.
    d at: 16r51 put: 'Page_Down'; at: 16r52 put: 'Insert'; at: 16r53 put: 'Delete'.
    ^d
  ]
  "a byte from the mouse: packets of 3, the first with bit 3 set (resynchronized on it)"
  mouseByte: b [
    (packet isEmpty and: [(b bitAnd: 8) = 0]) ifTrue: [^self].
    packet add: b.
    packet size < 3 ifTrue: [^self].
    self mousePacket: packet asArray.
    packet := OrderedCollection new
  ]
  "status (buttons: 1 left, 2 right, 4 middle; signs of dx and dy; overflows), dx, dy (up)"
  mousePacket: p [
    | s dx dy x y now |
    s := p first.
    (s bitAnd: 16rC0) = 0 ifFalse: [^self].
    dx := p at: 2. (s bitAnd: 16) = 0 ifFalse: [dx := dx - 256].
    dy := p at: 3. (s bitAnd: 32) = 0 ifFalse: [dy := dy - 256].
    x := ((pointerX + dx) max: 0) min: image width - 1.
    y := ((pointerY - dy) max: 0) min: image height - 1.
    (x ~= pointerX or: [y ~= pointerY]) ifTrue: [
      self movePointerX: x y: y.
      self reply: {#mouse. #move. x. y. 0. self mods}].
    now := s bitAnd: 7.
    #(#(1 1) #(4 2) #(2 3)) do: [:bb | | bit |
      bit := bb first.
      (now bitAnd: bit) = (buttons bitAnd: bit) ifFalse: [
        self reply: {#mouse. (now bitAnd: bit) = 0 ifTrue: [#up] ifFalse: [#down]. x. y. bb last. self mods}]].
    buttons := now
  ]
]

