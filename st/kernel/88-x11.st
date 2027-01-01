"X11 client protocol in Smalltalk (epic #560, step 1; docs/wm.md). The X protocol is bytes on a
 plain Socket (a unix: path or TCP), encoded and decoded here: no primitive, no Sys op.

   c := X11Connection open.                         DISPLAY and XAUTHORITY through Platform current
   c := X11Connection openDisplay: ':1'.
   c internAtom: 'WM_PROTOCOLS'.                    a round trip (cached by c atoms)
   (c queryTree: c root) children.
   p := c getPropertyAsync: w atom: a type: 0 maxBytes: 4096.   pipelined: p value waits
   c nextEvent / c nextEventTimeoutMs: 100          events and errors of void requests, in order
   c close.

 Byte order is always little-endian ('l'). Requests are numbered locally on 64 bits; the 16-bit
 sequence of each reply, error and event is widened against the last one received (a reply-bearing
 request is slipped in every 65000 void ones, as libxcb does, so the widening never slips). One
 reader process per connection decodes the server's stream; a request with a reply answers an
 X11Pending that the caller waits on (with a timeout), so round trips pipeline. A broken connection
 wakes every waiter with X11ConnectionClosed.

 Untrusted bytes: every size or count read from the server or from a property is bounded by what
 remains and by a fixed limit, and the only error raised is X11Error (or a subclass)."

"Any failure of the X11 layer: malformed bytes, closed connection, timeout, protocol error"
Error subclass: X11Error [
  messageText [ ^super messageText ifNil: ['x11: error'] ]
]
"the server answered a request with an error (code, sequence, resource, opcodes)"
X11Error subclass: X11ProtocolError [
  | code sequence resource majorOpcode minorOpcode |
  X11ProtocolError class >> errorName [ ^'X error' ]
  "the subclass for an error code (BadWindow…), or this class"
  X11ProtocolError class >> classForCode: n [
    n = 3 ifTrue: [^X11BadWindow]. n = 9 ifTrue: [^X11BadDrawable]. n = 10 ifTrue: [^X11BadAccess].
    n = 8 ifTrue: [^X11BadMatch]. n = 2 ifTrue: [^X11BadValue]. n = 5 ifTrue: [^X11BadAtom].
    n = 16 ifTrue: [^X11BadLength].
    ^X11ProtocolError
  ]
  "names of the core error codes 1-17"
  X11ProtocolError class >> codeName: n [
    | names |
    names := #('Request' 'Value' 'Window' 'Pixmap' 'Atom' 'Cursor' 'Font' 'Match' 'Drawable' 'Access' 'Alloc' 'Colormap'
      'GContext' 'IDChoice' 'Name' 'Length' 'Implementation').
    ^(n between: 1 and: names size) ifTrue: ['Bad' , (names at: n)] ifFalse: ['error ' , n printString]
  ]
  "from a decoded error message (an X11Event of type #Error)"
  X11ProtocolError class >> fromEvent: anEvent [
    ^(self classForCode: (anEvent at: #errorCode)) new
      setCode: (anEvent at: #errorCode) sequence: anEvent sequence resource: (anEvent at: #resource)
      major: (anEvent at: #majorOpcode) minor: (anEvent at: #minorOpcode)
  ]
  setCode: c sequence: s resource: r major: ma minor: mi [ code := c. sequence := s. resource := r. majorOpcode := ma. minorOpcode := mi ]
  code [ ^code ]
  sequence [ ^sequence ]
  resource [ ^resource ]
  majorOpcode [ ^majorOpcode ]
  minorOpcode [ ^minorOpcode ]
  messageText [
    ^'x11: ' , (X11ProtocolError codeName: code) , ' (request ' , majorOpcode printString , ', resource '
      , (resource ifNil: [0]) printString , ')'
  ]
]
X11ProtocolError subclass: X11BadWindow [ ]
X11ProtocolError subclass: X11BadDrawable [ ]
X11ProtocolError subclass: X11BadAccess [ ]
X11ProtocolError subclass: X11BadMatch [ ]
X11ProtocolError subclass: X11BadValue [ ]
X11ProtocolError subclass: X11BadAtom [ ]
X11ProtocolError subclass: X11BadLength [ ]
"the connection is closed or broken (also raised in every process waiting for a reply)"
X11Error subclass: X11ConnectionClosed [ ]
"a round trip did not complete in time"
X11Error subclass: X11Timeout [ ]

"Bounded little-endian reader over a byte string (positions from 1); any read past the end raises
 X11Error"
Object subclass: X11Reader [
  | bytes pos limit |
  X11Reader class >> on: aString [ ^self on: aString from: 1 to: aString size ]
  X11Reader class >> on: aString from: start to: end [ ^self basicNew setBytes: aString from: start to: end ]
  setBytes: aString from: start to: end [ bytes := aString. pos := start. limit := end ]
  bytes [ ^bytes ]
  position [ ^pos ]
  remaining [ ^limit - pos + 1 ]
  atEnd [ ^pos > limit ]
  need: n [ (n < 0 or: [n > (limit - pos + 1)]) ifTrue: [^X11Error new signal: 'x11: truncated message'] ]
  u8 [ self need: 1. pos := pos + 1. ^(bytes at: pos - 1) value ]
  u16 [ | v | self need: 2. v := (bytes at: pos) value + ((bytes at: pos + 1) value bitShift: 8). pos := pos + 2. ^v ]
  u32 [
    | v |
    self need: 4.
    v := (bytes at: pos) value + ((bytes at: pos + 1) value bitShift: 8) + ((bytes at: pos + 2) value bitShift: 16)
      + ((bytes at: pos + 3) value bitShift: 24).
    pos := pos + 4.
    ^v
  ]
  i16 [ | v | v := self u16. ^v >= 32768 ifTrue: [v - 65536] ifFalse: [v] ]
  i32 [ | v | v := self u32. ^v >= 2147483648 ifTrue: [v - 4294967296] ifFalse: [v] ]
  skip: n [ self need: n. pos := pos + n ]
  "n bytes as a string"
  bytes: n [ | r | self need: n. r := bytes copyFrom: pos to: pos + n - 1. pos := pos + n. ^r ]
  "skip the padding that follows n bytes (to a multiple of 4)"
  pad: n [ self skip: (4 - (n \\ 4)) \\ 4 ]
  "n bytes then their padding"
  padded: n [ | r | r := self bytes: n. self pad: n. ^r ]
  "a count read from the stream, refused when the items it announces (itemBytes each) cannot fit"
  count: n of: itemBytes [
    (n < 0 or: [n * itemBytes > self remaining]) ifTrue: [^X11Error new signal: 'x11: count larger than the message'].
    ^n
  ]
  "a reader of the next n bytes (this one moves past them)"
  sub: n [ | r | self need: n. r := X11Reader on: bytes from: pos to: pos + n - 1. pos := pos + n. ^r ]
]

"Little-endian writer of requests (a String of bytes)"
Object subclass: X11Writer [
  | stream |
  X11Writer class >> new [ ^self basicNew setStream ]
  setStream [ stream := WriteStream on: (String new: 64) ]
  u8: n [ stream nextPut: (Character value: (n bitAnd: 255)) ]
  u16: n [ | v | v := n bitAnd: 65535. stream nextPut: (Character value: (v bitAnd: 255)); nextPut: (Character value: (v bitShift: -8)) ]
  u32: n [
    | v |
    v := n bitAnd: 4294967295.
    stream nextPut: (Character value: (v bitAnd: 255)); nextPut: (Character value: ((v bitShift: -8) bitAnd: 255));
      nextPut: (Character value: ((v bitShift: -16) bitAnd: 255)); nextPut: (Character value: (v bitShift: -24))
  ]
  i16: n [ self u16: n ]
  i32: n [ self u32: n ]
  bytes: aString [ stream nextPutAll: aString ]
  zeros: n [ n timesRepeat: [stream nextPut: (Character value: 0)] ]
  "pad to a multiple of 4"
  pad [ self zeros: (4 - (stream contents size \\ 4)) \\ 4 ]
  size [ ^stream contents size ]
  contents [ ^stream contents ]
]

"Value lists of CreateWindow, ChangeWindowAttributes, ConfigureWindow and CreateGC: symbols mapped
 to their bit, values written in bit order"
Object subclass: X11Values [
  X11Values class >> windowAttributes [
    ^#(#backgroundPixmap #backgroundPixel #borderPixmap #borderPixel #bitGravity #winGravity #backingStore
       #backingPlanes #backingPixel #overrideRedirect #saveUnder #eventMask #doNotPropagateMask #colormap #cursor)
  ]
  X11Values class >> configure [ ^#(#x #y #width #height #borderWidth #sibling #stackMode) ]
  X11Values class >> gc [
    ^#(#function #planeMask #foreground #background #lineWidth #lineStyle #capStyle #joinStyle #fillStyle #fillRule
       #tile #stipple #tileStippleXOrigin #tileStippleYOrigin #font #subwindowMode #graphicsExposures #clipXOrigin
       #clipYOrigin #clipMask #dashOffset #dashes #arcMode)
  ]
  "mask and values of a collection of associations (key: a name of names, value: an integer)"
  X11Values class >> mask: names of: assocs [
    | mask values |
    mask := 0.
    values := Array new: names size.
    assocs do: [:a | | i |
      i := names indexOf: a key.
      i = 0 ifTrue: [^X11Error new signal: 'x11: unknown value ' , a key printString].
      mask := mask bitOr: (1 bitShift: i - 1).
      values at: i put: a value].
    ^{mask. (values reject: [:v | v isNil]) asArray}
  ]
  "the inverse: associations of a mask and its values (from a reader, one u32 per value)"
  X11Values class >> read: names mask: mask from: aReader [
    | r |
    r := OrderedCollection new.
    1 to: names size do: [:i | (mask bitAnd: (1 bitShift: i - 1)) = 0 ifFalse: [r add: (Association key: (names at: i) value: aReader u32)]].
    ^r
  ]
  "event masks by name"
  X11Values class >> eventMask: names [
    | all m |
    all := #(#keyPress #keyRelease #buttonPress #buttonRelease #enterWindow #leaveWindow #pointerMotion #pointerMotionHint
      #button1Motion #button2Motion #button3Motion #button4Motion #button5Motion #buttonMotion #keymapState #exposure
      #visibilityChange #structureNotify #resizeRedirect #substructureNotify #substructureRedirect #focusChange
      #propertyChange #colormapChange #ownerGrabButton).
    m := 0.
    names do: [:n | | i |
      i := all indexOf: n.
      i = 0 ifTrue: [^X11Error new signal: 'x11: unknown event mask ' , n printString].
      m := m bitOr: (1 bitShift: i - 1)].
    ^m
  ]
]

"A decoded message of the server stream: an event (codes 2-34, bit 7 set when sent by SendEvent),
 or an error of a request without reply (type #Error). Fields by name (at:) from a layout table
 shared with the simulated server, which encodes events with the same layouts."
Object subclass: X11Event [
  | code sent sequence layout values raw |
  "indexed by code + 1: {code. name. fields…}; a field: {name. offset. kind}, kinds u8 u16 u32 i16
   bool data20"
  X11Event class >> layouts [
    ^#(
      #(0 #Error #(#errorCode 1 #u8) #(#resource 4 #u32) #(#minorOpcode 8 #u16) #(#majorOpcode 10 #u8))
      nil
      #(2 #KeyPress #(#detail 1 #u8) #(#time 4 #u32) #(#root 8 #u32) #(#event 12 #u32) #(#child 16 #u32) #(#rootX 20 #i16) #(#rootY 22 #i16) #(#eventX 24 #i16) #(#eventY 26 #i16) #(#state 28 #u16) #(#sameScreen 30 #bool))
      #(3 #KeyRelease #(#detail 1 #u8) #(#time 4 #u32) #(#root 8 #u32) #(#event 12 #u32) #(#child 16 #u32) #(#rootX 20 #i16) #(#rootY 22 #i16) #(#eventX 24 #i16) #(#eventY 26 #i16) #(#state 28 #u16) #(#sameScreen 30 #bool))
      #(4 #ButtonPress #(#detail 1 #u8) #(#time 4 #u32) #(#root 8 #u32) #(#event 12 #u32) #(#child 16 #u32) #(#rootX 20 #i16) #(#rootY 22 #i16) #(#eventX 24 #i16) #(#eventY 26 #i16) #(#state 28 #u16) #(#sameScreen 30 #bool))
      #(5 #ButtonRelease #(#detail 1 #u8) #(#time 4 #u32) #(#root 8 #u32) #(#event 12 #u32) #(#child 16 #u32) #(#rootX 20 #i16) #(#rootY 22 #i16) #(#eventX 24 #i16) #(#eventY 26 #i16) #(#state 28 #u16) #(#sameScreen 30 #bool))
      #(6 #MotionNotify #(#detail 1 #u8) #(#time 4 #u32) #(#root 8 #u32) #(#event 12 #u32) #(#child 16 #u32) #(#rootX 20 #i16) #(#rootY 22 #i16) #(#eventX 24 #i16) #(#eventY 26 #i16) #(#state 28 #u16) #(#sameScreen 30 #bool))
      #(7 #EnterNotify #(#detail 1 #u8) #(#time 4 #u32) #(#root 8 #u32) #(#event 12 #u32) #(#child 16 #u32) #(#rootX 20 #i16) #(#rootY 22 #i16) #(#eventX 24 #i16) #(#eventY 26 #i16) #(#state 28 #u16) #(#mode 30 #u8) #(#flags 31 #u8))
      #(8 #LeaveNotify #(#detail 1 #u8) #(#time 4 #u32) #(#root 8 #u32) #(#event 12 #u32) #(#child 16 #u32) #(#rootX 20 #i16) #(#rootY 22 #i16) #(#eventX 24 #i16) #(#eventY 26 #i16) #(#state 28 #u16) #(#mode 30 #u8) #(#flags 31 #u8))
      #(9 #FocusIn #(#detail 1 #u8) #(#event 4 #u32) #(#mode 8 #u8))
      #(10 #FocusOut #(#detail 1 #u8) #(#event 4 #u32) #(#mode 8 #u8))
      nil
      #(12 #Expose #(#window 4 #u32) #(#x 8 #u16) #(#y 10 #u16) #(#width 12 #u16) #(#height 14 #u16) #(#count 16 #u16))
      nil
      nil
      nil
      #(16 #CreateNotify #(#parent 4 #u32) #(#window 8 #u32) #(#x 12 #i16) #(#y 14 #i16) #(#width 16 #u16) #(#height 18 #u16) #(#borderWidth 20 #u16) #(#overrideRedirect 22 #bool))
      #(17 #DestroyNotify #(#event 4 #u32) #(#window 8 #u32))
      #(18 #UnmapNotify #(#event 4 #u32) #(#window 8 #u32) #(#fromConfigure 12 #bool))
      #(19 #MapNotify #(#event 4 #u32) #(#window 8 #u32) #(#overrideRedirect 12 #bool))
      #(20 #MapRequest #(#parent 4 #u32) #(#window 8 #u32))
      #(21 #ReparentNotify #(#event 4 #u32) #(#window 8 #u32) #(#parent 12 #u32) #(#x 16 #i16) #(#y 18 #i16) #(#overrideRedirect 20 #bool))
      #(22 #ConfigureNotify #(#event 4 #u32) #(#window 8 #u32) #(#aboveSibling 12 #u32) #(#x 16 #i16) #(#y 18 #i16) #(#width 20 #u16) #(#height 22 #u16) #(#borderWidth 24 #u16) #(#overrideRedirect 26 #bool))
      #(23 #ConfigureRequest #(#stackMode 1 #u8) #(#parent 4 #u32) #(#window 8 #u32) #(#sibling 12 #u32) #(#x 16 #i16) #(#y 18 #i16) #(#width 20 #u16) #(#height 22 #u16) #(#borderWidth 24 #u16) #(#valueMask 26 #u16))
      nil
      nil
      #(26 #CirculateNotify #(#event 4 #u32) #(#window 8 #u32) #(#place 16 #u8))
      #(27 #CirculateRequest #(#parent 4 #u32) #(#window 8 #u32) #(#place 16 #u8))
      #(28 #PropertyNotify #(#window 4 #u32) #(#atom 8 #u32) #(#time 12 #u32) #(#state 16 #u8))
      #(29 #SelectionClear #(#time 4 #u32) #(#owner 8 #u32) #(#selection 12 #u32))
      nil
      nil
      nil
      #(33 #ClientMessage #(#format 1 #u8) #(#window 4 #u32) #(#messageType 8 #u32) #(#data 12 #data20))
      #(34 #MappingNotify #(#request 4 #u8) #(#firstKeycode 5 #u8) #(#count 6 #u8)))
  ]
  X11Event class >> layoutFor: aCode [ ^(aCode between: 0 and: 34) ifTrue: [self layouts at: aCode + 1] ifFalse: [nil] ]
  X11Event class >> layoutNamed: aName [ self layouts do: [:l | (l notNil and: [(l at: 2) == aName]) ifTrue: [^l]]. ^nil ]
  "decode a 32-byte message (raises X11Error when it is not 32 bytes); fields are read when asked"
  X11Event class >> decode: aString [
    aString size = 32 ifFalse: [^X11Error new signal: 'x11: an event is 32 bytes'].
    ^self basicNew decode: aString
  ]
  "an event to send (SendEvent) or to deliver (the simulated server): fields as associations"
  X11Event class >> type: aName fields: assocs [
    | l |
    l := self layoutNamed: aName.
    l isNil ifTrue: [^X11Error new signal: 'x11: unknown event ' , aName printString].
    ^self basicNew setLayout: l fields: assocs
  ]
  setLayout: l fields: assocs [
    code := l first. layout := l. sent := false. sequence := 0.
    values := Array new: l size.
    assocs do: [:a | self at: a key put: a value]
  ]
  decode: aString [
    | b |
    raw := aString.
    b := (aString at: 1) value.
    code := b bitAnd: 127.
    sent := b >= 128.
    sequence := (aString at: 3) value + ((aString at: 4) value bitShift: 8).
    layout := X11Event layoutFor: code
  ]
  indexOf: aName [
    layout isNil ifTrue: [^0].
    3 to: layout size do: [:i | ((layout at: i) at: 1) == aName ifTrue: [^i]].
    ^0
  ]
  read: kind at: off [
    | v |
    kind == #u8 ifTrue: [^(raw at: off + 1) value].
    kind == #bool ifTrue: [^(raw at: off + 1) value ~= 0].
    kind == #data20 ifTrue: [^raw copyFrom: off + 1 to: off + 20].
    v := (raw at: off + 1) value + ((raw at: off + 2) value bitShift: 8).
    kind == #u16 ifTrue: [^v].
    kind == #i16 ifTrue: [^v >= 32768 ifTrue: [v - 65536] ifFalse: [v]].
    ^v + ((raw at: off + 3) value bitShift: 16) + ((raw at: off + 4) value bitShift: 24)
  ]
  "the 32 bytes (sequence: the value set by the sender; sent: bit 7 of the code)"
  bytes [
    | b |
    b := String new: 32 withAll: (Character value: 0).
    b at: 1 put: (Character value: (code bitOr: (sent == true ifTrue: [128] ifFalse: [0]))).
    b at: 3 put: (Character value: (sequence bitAnd: 255)); at: 4 put: (Character value: ((sequence bitShift: -8) bitAnd: 255)).
    3 to: layout size do: [:i | | f v w k |
      f := layout at: i. k := f at: 3.
      v := (self at: f first) ifNil: [0].
      w := X11Writer new.
      k == #u8 ifTrue: [w u8: v].
      k == #bool ifTrue: [w u8: (v == true ifTrue: [1] ifFalse: [v == false ifTrue: [0] ifFalse: [v]])].
      (k == #u16 or: [k == #i16]) ifTrue: [w u16: v].
      k == #u32 ifTrue: [w u32: v].
      k == #data20 ifTrue: [w bytes: ((v isString ifTrue: [v] ifFalse: [String new: 0]) , (String new: 20 withAll: (Character value: 0)) copyFrom: 1 to: 20)].
      w contents doWithIndex: [:c :j | b at: (f at: 2) + j put: c]].
    ^b
  ]
  code [ ^code ]
  type [ ^layout isNil ifTrue: [#Unknown] ifFalse: [layout at: 2] ]
  isError [ ^code = 0 ]
  "sent by another client with SendEvent"
  isSent [ ^sent ]
  beSent [ sent := true ]
  sequence [ ^sequence ]
  sequence: n [ sequence := n ]
  "a field by name, nil when the event has no such field"
  at: aName [
    | i |
    i := self indexOf: aName.
    i = 0 ifTrue: [^nil].
    values isNil ifTrue: [ | f | f := layout at: i. ^self read: (f at: 3) at: (f at: 2)].
    ^values at: i
  ]
  at: aName put: v [
    | i |
    i := self indexOf: aName.
    i = 0 ifTrue: [^X11Error new signal: 'x11: no field ' , aName printString , ' in ' , self type].
    values isNil ifTrue: [ | a |
      a := Array new: layout size.
      raw isNil ifFalse: [3 to: layout size do: [:k | a at: k put: (self read: ((layout at: k) at: 3) at: ((layout at: k) at: 2))]].
      values := a].
    values at: i put: v
  ]
  fieldNames [ ^layout isNil ifTrue: [#()] ifFalse: [((3 to: layout size) collect: [:i | (layout at: i) first]) asArray] ]
  raw [ ^raw ]
  window [ ^self at: #window ]
  event [ ^self at: #event ]
  parent [ ^self at: #parent ]
  x [ ^self at: #x ]
  y [ ^self at: #y ]
  width [ ^self at: #width ]
  height [ ^self at: #height ]
  detail [ ^self at: #detail ]
  state [ ^self at: #state ]
  atom [ ^self at: #atom ]
  time [ ^self at: #time ]
  "ClientMessage: the 20 data bytes as five 32-bit values (format 32)"
  data32 [ | r d | d := self at: #data. d isNil ifTrue: [^#(0 0 0 0 0)]. r := X11Reader on: d. ^(1 to: 5) collect: [:i | r u32] ]
  printOn: aStream [
    aStream nextPutAll: 'X11Event('; nextPutAll: self type.
    sent == true ifTrue: [aStream nextPutAll: ' sent'].
    self fieldNames do: [:k | aStream space; nextPutAll: k; nextPut: $=; print: (self at: k)].
    aStream nextPut: $)
  ]
]

"A reply: its bytes (32 + extra) with a reader positioned after the 8-byte header"
Object subclass: X11Reply [
  | bytes |
  X11Reply class >> on: aString [ ^self basicNew setBytes: aString ]
  setBytes: aString [ bytes := aString ]
  bytes [ ^bytes ]
  "the data byte of the header (byte 1)"
  data [ ^(bytes at: 2) value ]
  "a reader from the 8th byte of the reply (offset 8)"
  reader [ ^X11Reader on: bytes from: 9 to: bytes size ]
  readerAt: offset [ ^X11Reader on: bytes from: offset + 1 to: bytes size ]
]

"A request waiting for its reply: the reader resolves it, the caller waits (with a timeout)"
Object subclass: X11Pending [
  | sequence sem done reply error decoder discard |
  X11Pending class >> sequence: n decoder: aBlock [ ^self basicNew setSequence: n decoder: aBlock ]
  setSequence: n decoder: aBlock [ sequence := n. decoder := aBlock. sem := Semaphore new. done := false. discard := false ]
  sequence [ ^sequence ]
  isDone [ ^done ]
  "reply nobody waits for (the periodic synchronisation)"
  beDiscarded [ discard := true ]
  isDiscarded [ ^discard ]
  resolve: aReply [ done ifTrue: [^self]. reply := aReply. done := true. sem signal ]
  fail: anError [ done ifTrue: [^self]. error := anError. done := true. sem signal ]
  "the decoded reply; waits at most ms milliseconds (X11Timeout), raises the server's error"
  valueTimeoutMs: ms [
    done ifFalse: [(sem waitTimeoutMs: ms) ifFalse: [done ifFalse: [^X11Timeout new signal: 'x11: no reply in ' , ms printString , ' ms']]].
    error notNil ifTrue: [^error copy signal].
    ^decoder isNil ifTrue: [reply] ifFalse: [decoder value: reply]
  ]
  value [ ^self valueTimeoutMs: X11Connection defaultTimeoutMs ]
]

"Event queue with a timed wait (events and errors of void requests, in arrival order)"
Object subclass: X11EventQueue [
  | items sem closed |
  X11EventQueue class >> new [ ^self basicNew init ]
  init [ items := OrderedCollection new. sem := Semaphore new. closed := false ]
  nextPut: x [ items addLast: x. sem signal ]
  size [ ^items size ]
  isEmpty [ ^items isEmpty ]
  close [ closed := true. sem signal ]
  isClosed [ ^closed ]
  "next item, nil when the queue is empty after ms milliseconds (or closed)"
  nextTimeoutMs: ms [
    [items isEmpty] whileTrue: [
      closed ifTrue: [^nil].
      (sem waitTimeoutMs: ms) ifFalse: [^items isEmpty ifTrue: [nil] ifFalse: [items removeFirst]]].
    ^items removeFirst
  ]
  tryNext [ ^items isEmpty ifTrue: [nil] ifFalse: [items removeFirst] ]
  "every queued item (the queue is emptied)"
  drain [ | r | r := items asArray. items := OrderedCollection new. ^r ]
]

"DISPLAY: [protocol/]host:display[.screen]; an empty host or 'unix' is the local socket
 <dir>/X<display>; a host starting with / is the socket path itself (XQuartz); another host is TCP
 port 6000 + display"
Object subclass: X11Address [
  | host display screen protocol |
  X11Address class >> parse: aString [
    | s i proto h rest d sc dot |
    (aString isNil or: [aString isEmpty or: [aString size > 1024]]) ifTrue: [^X11Error new signal: 'x11: no display'].
    s := aString.
    proto := nil.
    i := s indexOf: $/.
    (i > 1 and: [(s at: 1) ~= $/ and: [i < (s indexOf: $:)]]) ifTrue: [proto := s copyFrom: 1 to: i - 1. s := s copyFrom: i + 1 to: s size].
    i := s size.
    [i > 0 and: [(s at: i) ~= $:]] whileTrue: [i := i - 1].
    i = 0 ifTrue: [^X11Error new signal: 'x11: display without a colon: ' , aString].
    h := s copyFrom: 1 to: i - 1.
    rest := s copyFrom: i + 1 to: s size.
    dot := rest indexOf: $..
    dot = 0
      ifTrue: [d := rest. sc := '0']
      ifFalse: [d := rest copyFrom: 1 to: dot - 1. sc := rest copyFrom: dot + 1 to: rest size].
    (d notEmpty and: [d allSatisfy: [:c | c isDigit]]) ifFalse: [^X11Error new signal: 'x11: bad display number in ' , aString].
    (sc notEmpty and: [sc allSatisfy: [:c | c isDigit]]) ifFalse: [^X11Error new signal: 'x11: bad screen number in ' , aString].
    (d size > 5 or: [sc size > 3]) ifTrue: [^X11Error new signal: 'x11: display number too large'].
    ^self basicNew setHost: h display: d asInteger screen: sc asInteger protocol: proto
  ]
  setHost: h display: d screen: s protocol: p [ host := h. display := d. screen := s. protocol := p ]
  host [ ^host ]
  display [ ^display ]
  screen [ ^screen ]
  protocol [ ^protocol ]
  isLocal [ ^host isEmpty or: [host = 'unix' or: [(host startsWith: '/') or: [protocol = 'unix']]] ]
  "the socket address for Socket connectAddress:options:"
  socketAddress [ ^self socketAddressIn: '/tmp/.X11-unix' ]
  socketAddressIn: aDirectory [
    (host startsWith: '/') ifTrue: [^'unix:' , host , ':' , display printString].
    self isLocal ifTrue: [^'unix:' , aDirectory , '/X' , display printString].
    ^host , ':' , (6000 + display) printString
  ]
  printOn: aStream [ aStream nextPutAll: 'X11Address('; nextPutAll: host; nextPut: $:; print: display; nextPut: $.; print: screen; nextPut: $) ]
]

"An Xauthority file (big-endian): entries {family. address. number. name. data}. Family 256 is
 local (address: the host name), 65535 matches any address, 0 IPv4, 6 IPv6. Every length is bounded
 by what remains; a truncated file keeps the entries before the cut."
Object subclass: X11Auth [
  | entries |
  X11Auth class >> fromBytes: aString [ ^self basicNew setEntries: (self parse: aString) ]
  X11Auth class >> parse: aString [
    | r list |
    list := OrderedCollection new.
    r := X11Reader on: aString.
    [r remaining >= 2] whileTrue: [ | fam e |
      e := [fam := self be16: r.
            {fam. self field: r. self field: r. self field: r. self field: r}] on: X11Error do: [:x | x return: nil].
      e isNil ifTrue: [^list asArray].
      list add: e].
    ^list asArray
  ]
  X11Auth class >> be16: r [ | a b | a := r u8. b := r u8. ^(a bitShift: 8) + b ]
  X11Auth class >> field: r [ ^r bytes: (self be16: r) ]
  "the auth file of the platform (nil when there is none)"
  X11Auth class >> forPlatform [
    | p |
    p := Platform current x11AuthorityPath.
    (p isNil or: [(Fs exists: p) not]) ifTrue: [^nil].
    ^[self fromBytes: (Fs read: p)] on: Error do: [:e | e return: nil]
  ]
  setEntries: a [ entries := a ]
  entries [ ^entries ]
  "{name. data} for a display (an X11Address) seen from hostName, nil when no entry matches; only
   MIT-MAGIC-COOKIE-1 is used"
  credentialsFor: anAddress hostName: hostName [
    | num |
    num := anAddress display printString.
    entries do: [:e | | fam |
      fam := e first.
      ((e at: 4) = 'MIT-MAGIC-COOKIE-1'
        and: [((e at: 3) isEmpty or: [(e at: 3) = num])
        and: [fam = 65535
          or: [(fam = 256 and: [anAddress isLocal and: [hostName isNil or: [(e at: 2) = hostName]]])
          or: [fam = 256 and: [hostName notNil and: [(e at: 2) = hostName and: [anAddress host = hostName or: [anAddress host = 'localhost']]]]]]]])
        ifTrue: [^{e at: 4. e at: 5}]].
    ^nil
  ]
]

"A visual of a screen depth"
Object subclass: X11Visual [
  | id visualClass depth bitsPerRgb entries redMask greenMask blueMask |
  X11Visual class >> read: r depth: d [ ^self basicNew read: r depth: d ]
  read: r depth: d [
    depth := d. id := r u32. visualClass := r u8. bitsPerRgb := r u8. entries := r u16.
    redMask := r u32. greenMask := r u32. blueMask := r u32. r skip: 4
  ]
  id [ ^id ]
  depth [ ^depth ]
  visualClass [ ^visualClass ]
  redMask [ ^redMask ]
  greenMask [ ^greenMask ]
  blueMask [ ^blueMask ]
  "TrueColor (class 4) with the masks of B G R x pixels"
  isTrueColorBGRX [ ^visualClass = 4 and: [redMask = 16rFF0000 and: [greenMask = 16rFF00 and: [blueMask = 16rFF]]] ]
  printOn: aStream [ aStream nextPutAll: 'X11Visual('; print: id; nextPutAll: ' class '; print: visualClass; nextPutAll: ' depth '; print: depth; nextPut: $) ]
]

"A screen of the setup"
Object subclass: X11Screen [
  | root colormap whitePixel blackPixel inputMasks width height widthMm heightMm rootVisual rootDepth visuals |
  X11Screen class >> read: r [ ^self basicNew read: r ]
  read: r [
    | nd |
    root := r u32. colormap := r u32. whitePixel := r u32. blackPixel := r u32. inputMasks := r u32.
    width := r u16. height := r u16. widthMm := r u16. heightMm := r u16.
    r skip: 4.
    rootVisual := r u32. r skip: 2. rootDepth := r u8.
    nd := r count: r u8 of: 8.
    visuals := OrderedCollection new.
    nd timesRepeat: [ | d nv |
      d := r u8. r skip: 1. nv := r count: r u16 of: 24. r skip: 4.
      nv timesRepeat: [visuals add: (X11Visual read: r depth: d)]]
  ]
  root [ ^root ]
  colormap [ ^colormap ]
  whitePixel [ ^whitePixel ]
  blackPixel [ ^blackPixel ]
  width [ ^width ]
  height [ ^height ]
  rootVisual [ ^rootVisual ]
  rootDepth [ ^rootDepth ]
  visuals [ ^visuals ]
  visualId: anId [ ^visuals detect: [:v | v id = anId] ifNone: [nil] ]
  rootVisualObject [ ^self visualId: rootVisual ]
  printOn: aStream [ aStream nextPutAll: 'X11Screen('; print: root; space; print: width; nextPut: $x; print: height; nextPut: $) ]
]

"The connection setup answered by the server"
Object subclass: X11Setup [
  | major minor release resourceBase resourceMask vendor maxRequestLength imageByteOrder minKeycode maxKeycode formats screens |
  "the setup request (little-endian, protocol 11.0), with an optional {name. data} authorization"
  X11Setup class >> requestWith: credentials [
    | w name data |
    name := credentials isNil ifTrue: [''] ifFalse: [credentials first].
    data := credentials isNil ifTrue: [''] ifFalse: [credentials at: 2].
    w := X11Writer new.
    w u8: 16r6C; u8: 0; u16: 11; u16: 0; u16: name size; u16: data size; u16: 0.
    w bytes: name; pad; bytes: data; pad.
    ^w contents
  ]
  "a successful answer with one screen, depth 24 TrueColor B G R x (the simulated server, tests)"
  X11Setup class >> replyBase: base mask: mask root: root width: w height: h visual: visual vendor: vendor [
    | body r |
    body := X11Writer new.
    body u32: 1; u32: base; u32: mask; u32: 0; u16: vendor size; u16: 65535; u8: 1; u8: 2; u8: 0; u8: 0; u8: 32; u8: 32; u8: 8; u8: 255; zeros: 4.
    body bytes: vendor; pad.
    body u8: 1; u8: 1; u8: 32; zeros: 5.
    body u8: 24; u8: 32; u8: 32; zeros: 5.
    body u32: root; u32: 16r20; u32: 16rFFFFFF; u32: 0; u32: 0; u16: w; u16: h; u16: w // 4; u16: h // 4; u16: 1; u16: 1;
      u32: visual; u8: 0; u8: 0; u8: 24; u8: 1.
    body u8: 24; u8: 0; u16: 1; zeros: 4.
    body u32: visual; u8: 4; u8: 8; u16: 256; u32: 16rFF0000; u32: 16rFF00; u32: 16rFF; zeros: 4.
    r := X11Writer new.
    r u8: 1; u8: 0; u16: 11; u16: 0; u16: body size // 4; bytes: body contents.
    ^r contents
  ]
  "decode the server's answer: 8-byte header then the body (raises X11Error on refusal)"
  X11Setup class >> decode: aString [
    | r status |
    r := X11Reader on: aString.
    status := r u8.
    status = 1 ifTrue: [^self basicNew read: r].
    status = 0 ifTrue: [ | n | n := r u8. r skip: 6. ^X11Error new signal: 'x11: connection refused: ' , (r bytes: (n min: r remaining))].
    status = 2 ifTrue: [r skip: 7. ^X11Error new signal: 'x11: connection needs more authentication'].
    ^X11Error new signal: 'x11: bad setup status ' , status printString
  ]
  read: r [
    | vlen nscreens nformats |
    r skip: 1. major := r u16. minor := r u16. r u16.
    release := r u32. resourceBase := r u32. resourceMask := r u32. r skip: 4.
    vlen := r u16. maxRequestLength := r u16. nscreens := r u8. nformats := r u8.
    imageByteOrder := r u8. r skip: 3. minKeycode := r u8. maxKeycode := r u8. r skip: 4.
    vendor := r padded: (r count: vlen of: 1).
    nformats := r count: nformats of: 8.
    formats := (1 to: nformats) collect: [:i | | f | f := {r u8. r u8. r u8}. r skip: 5. f].
    nscreens := r count: nscreens of: 40.
    screens := (1 to: nscreens) collect: [:i | X11Screen read: r].
    screens isEmpty ifTrue: [^X11Error new signal: 'x11: no screen'].
    (resourceMask = 0 or: [maxRequestLength < 1024]) ifTrue: [^X11Error new signal: 'x11: unusable setup']
  ]
  vendor [ ^vendor ]
  release [ ^release ]
  resourceBase [ ^resourceBase ]
  resourceMask [ ^resourceMask ]
  "in 4-byte units"
  maxRequestLength [ ^maxRequestLength ]
  imageByteOrder [ ^imageByteOrder ]
  minKeycode [ ^minKeycode ]
  maxKeycode [ ^maxKeycode ]
  formats [ ^formats ]
  screens [ ^screens ]
  "bits per pixel of a depth (nil when the depth has no format)"
  bitsPerPixelOf: aDepth [ formats do: [:f | f first = aDepth ifTrue: [^f at: 2]]. ^nil ]
  "the pixels of a Form (B G R x, 32 bits) go to this screen without conversion?"
  supportsFormPixels: aScreen [
    | v |
    v := aScreen rootVisualObject.
    ^v notNil and: [v isTrueColorBGRX and: [aScreen rootDepth = 24 and: [(self bitsPerPixelOf: 24) = 32 and: [imageByteOrder = 0]]]]
  ]
]

"Atom names of a connection: the predefined atoms, then a cache filled by InternAtom/GetAtomName"
Object subclass: X11Atoms [
  | byName byId |
  X11Atoms class >> new [ ^self basicNew init ]
  X11Atoms class >> predefined [
    ^#('PRIMARY' 'SECONDARY' 'ARC' 'ATOM' 'BITMAP' 'CARDINAL' 'COLORMAP' 'CURSOR' 'CUT_BUFFER0' 'CUT_BUFFER1'
      'CUT_BUFFER2' 'CUT_BUFFER3' 'CUT_BUFFER4' 'CUT_BUFFER5' 'CUT_BUFFER6' 'CUT_BUFFER7' 'DRAWABLE' 'FONT' 'INTEGER'
      'PIXMAP' 'POINT' 'RECTANGLE' 'RESOURCE_MANAGER' 'RGB_COLOR_MAP' 'RGB_BEST_MAP' 'RGB_BLUE_MAP' 'RGB_DEFAULT_MAP'
      'RGB_GRAY_MAP' 'RGB_GREEN_MAP' 'RGB_RED_MAP' 'STRING' 'VISUALID' 'WINDOW' 'WM_COMMAND' 'WM_HINTS'
      'WM_CLIENT_MACHINE' 'WM_ICON_NAME' 'WM_ICON_SIZE' 'WM_NAME' 'WM_NORMAL_HINTS' 'WM_SIZE_HINTS' 'WM_ZOOM_HINTS'
      'MIN_SPACE' 'NORM_SPACE' 'MAX_SPACE' 'END_SPACE' 'SUPERSCRIPT_X' 'SUPERSCRIPT_Y' 'SUBSCRIPT_X' 'SUBSCRIPT_Y'
      'UNDERLINE_POSITION' 'UNDERLINE_THICKNESS' 'STRIKEOUT_ASCENT' 'STRIKEOUT_DESCENT' 'ITALIC_ANGLE' 'X_HEIGHT'
      'QUAD_WIDTH' 'WEIGHT' 'POINT_SIZE' 'RESOLUTION' 'COPYRIGHT' 'NOTICE' 'FONT_NAME' 'FAMILY_NAME' 'FULL_NAME'
      'CAP_HEIGHT' 'WM_CLASS' 'WM_TRANSIENT_FOR')
  ]
  init [
    byName := Dictionary new. byId := Dictionary new.
    X11Atoms predefined doWithIndex: [:n :i | self name: n id: i]
  ]
  name: aString id: n [ byName at: aString put: n. byId at: n put: aString ]
  idOf: aString [ ^byName at: aString ifAbsent: [nil] ]
  nameOf: n [ ^byId at: n ifAbsent: [nil] ]
  size [ ^byName size ]
]

"A property value: type, format (8, 16 or 32), value bytes, bytes left on the server"
Object subclass: X11Property [
  | type format value bytesAfter |
  X11Property class >> type: t format: f value: v bytesAfter: n [ ^self basicNew setType: t format: f value: v bytesAfter: n ]
  setType: t format: f value: v bytesAfter: n [ type := t. format := f. value := v. bytesAfter := n ]
  type [ ^type ]
  format [ ^format ]
  value [ ^value ]
  bytesAfter [ ^bytesAfter ]
  "the property does not exist (type None)"
  isNone [ ^type = 0 ]
  "the value was cut by the maximum length of the read"
  isTruncated [ ^bytesAfter > 0 ]
  "32-bit values (CARDINAL, ATOM, WINDOW…); empty unless format 32"
  cardinals [ | r | format = 32 ifFalse: [^#()]. r := X11Reader on: value. ^(1 to: value size // 4) collect: [:i | r u32] ]
  int32s [ | r | format = 32 ifFalse: [^#()]. r := X11Reader on: value. ^(1 to: value size // 4) collect: [:i | r i32] ]
  "text in UTF-8: UTF8_STRING as is, STRING (Latin-1) converted; utf8Atom: the id of UTF8_STRING"
  textWithUtf8: utf8Atom [
    format = 8 ifFalse: [^''].
    (utf8Atom notNil and: [type = utf8Atom]) ifTrue: [^value].
    ^X11Property latin1ToUtf8: value
  ]
  "STRING lists separated by NUL (WM_CLASS, WM_COMMAND)"
  strings [
    | r cur |
    format = 8 ifFalse: [^#()].
    r := OrderedCollection new. cur := WriteStream on: (String new: 16).
    value do: [:c | c value = 0 ifTrue: [r add: cur contents. cur := WriteStream on: (String new: 16)] ifFalse: [cur nextPut: c]].
    cur contents isEmpty ifFalse: [r add: cur contents].
    ^r asArray
  ]
  X11Property class >> latin1ToUtf8: aString [
    | w |
    (aString allSatisfy: [:c | c value < 128]) ifTrue: [^aString].
    w := WriteStream on: (String new: aString size + 8).
    aString do: [:c | | v |
      v := c value.
      v < 128
        ifTrue: [w nextPut: c]
        ifFalse: [w nextPut: (Character value: (16rC0 bitOr: (v bitShift: -6))); nextPut: (Character value: (16r80 bitOr: (v bitAnd: 63)))]].
    ^w contents
  ]
  printOn: aStream [ aStream nextPutAll: 'X11Property('; print: type; space; print: format; space; print: value size; nextPut: $) ]
]

"WM_HINTS (ICCCM 4.1.2.4): flags, input, initial state, icon, window group, urgency"
Object subclass: X11WmHints [
  | flags input initialState iconPixmap iconWindow iconX iconY iconMask windowGroup |
  "from a property (nil when it is absent or too short: the defaults apply)"
  X11WmHints class >> fromProperty: aProperty [
    | c |
    (aProperty isNil or: [aProperty format ~= 32]) ifTrue: [^nil].
    c := aProperty cardinals.
    c size < 1 ifTrue: [^nil].
    ^self basicNew setValues: c
  ]
  setValues: c [
    | at |
    at := [:i | i <= c size ifTrue: [c at: i] ifFalse: [0]].
    flags := at value: 1. input := (at value: 2) ~= 0. initialState := at value: 3.
    iconPixmap := at value: 4. iconWindow := at value: 5. iconX := at value: 6. iconY := at value: 7.
    iconMask := at value: 8. windowGroup := at value: 9
  ]
  flags [ ^flags ]
  has: bit [ ^(flags bitAnd: bit) ~= 0 ]
  "input hint: true when absent (ICCCM: clients that do not say are given the focus)"
  input [ ^(self has: 1) ifTrue: [input] ifFalse: [true] ]
  "1 normal, 3 iconic (absent: normal)"
  initialState [ ^(self has: 2) ifTrue: [initialState] ifFalse: [1] ]
  windowGroup [ ^(self has: 64) ifTrue: [windowGroup] ifFalse: [nil] ]
  isUrgent [ ^self has: 256 ]
]

"WM_NORMAL_HINTS (ICCCM 4.1.2.3): minimum, maximum, increments, base size, aspect, gravity; sizes
 are clamped to 1..32767, the aspect to positive values"
Object subclass: X11SizeHints [
  | flags minW minH maxW maxH incW incH minAspect maxAspect baseW baseH gravity |
  X11SizeHints class >> fromProperty: aProperty [
    | c |
    (aProperty isNil or: [aProperty format ~= 32]) ifTrue: [^self basicNew setValues: #()].
    c := aProperty int32s.
    ^self basicNew setValues: c
  ]
  X11SizeHints class >> none [ ^self basicNew setValues: #() ]
  setValues: c [
    | at clamp |
    at := [:i | i <= c size ifTrue: [c at: i] ifFalse: [0]].
    clamp := [:v | (v max: 0) min: 32767].
    flags := c isEmpty ifTrue: [0] ifFalse: [(c at: 1) bitAnd: 16rFFFFFFFF].
    minW := clamp value: (at value: 6). minH := clamp value: (at value: 7).
    maxW := clamp value: (at value: 8). maxH := clamp value: (at value: 9).
    incW := clamp value: (at value: 10). incH := clamp value: (at value: 11).
    minAspect := {clamp value: (at value: 12). clamp value: (at value: 13)}.
    maxAspect := {clamp value: (at value: 14). clamp value: (at value: 15)}.
    baseW := clamp value: (at value: 16). baseH := clamp value: (at value: 17).
    gravity := at value: 18.
    (gravity between: 1 and: 10) ifFalse: [gravity := 1]
  ]
  has: bit [ ^(flags bitAnd: bit) ~= 0 ]
  "PMinSize 16, PMaxSize 32, PResizeInc 64, PAspect 128, PBaseSize 256, PWinGravity 512"
  minSize [ (self has: 16) ifTrue: [^{minW max: 1. minH max: 1}]. (self has: 256) ifTrue: [^{baseW max: 1. baseH max: 1}]. ^#(1 1) ]
  maxSize [ ^(self has: 32) ifTrue: [{maxW max: 1. maxH max: 1}] ifFalse: [#(32767 32767)] ]
  increments [ ^(self has: 64) ifTrue: [{incW max: 1. incH max: 1}] ifFalse: [#(1 1)] ]
  baseSize [ (self has: 256) ifTrue: [^{baseW. baseH}]. (self has: 16) ifTrue: [^{minW. minH}]. ^#(0 0) ]
  aspect [ ^((self has: 128) and: [(minAspect allSatisfy: [:v | v > 0]) and: [maxAspect allSatisfy: [:v | v > 0]]]) ifTrue: [{minAspect. maxAspect}] ifFalse: [nil] ]
  gravity [ ^(self has: 512) ifTrue: [gravity] ifFalse: [1] ]
  isFixedSize [ ^(self has: 16) and: [(self has: 32) and: [self minSize = self maxSize]] ]
  "the nearest acceptable size (ICCCM 4.1.2.3: min/max, then base + n × increment, then aspect)"
  constrainWidth: w height: h [
    | mn mx inc base cw ch asp |
    mn := self minSize. mx := self maxSize. inc := self increments. base := self baseSize.
    cw := (w max: mn first) min: (mx first max: mn first).
    ch := (h max: (mn at: 2)) min: ((mx at: 2) max: (mn at: 2)).
    asp := self aspect.
    asp isNil ifFalse: [ | lo hi |
      lo := asp first. hi := asp at: 2.
      "minimum aspect lo x/lo y <= w/h <= hi x/hi y"
      cw * (lo at: 2) < (ch * lo first) ifTrue: [ch := cw * (lo at: 2) // lo first max: (mn at: 2)].
      cw * (hi at: 2) > (ch * hi first) ifTrue: [cw := ch * hi first // (hi at: 2) max: mn first]].
    cw := base first + ((cw - base first max: 0) // inc first * inc first).
    ch := (base at: 2) + ((ch - (base at: 2) max: 0) // (inc at: 2) * (inc at: 2)).
    cw < mn first ifTrue: [cw := cw + inc first].
    ch < (mn at: 2) ifTrue: [ch := ch + (inc at: 2)].
    ^{cw max: 1. ch max: 1}
  ]
]

Object subclass: X11Connection [
  | socket setup screen address sequence received pending events reader lock closed closeReason
    xidNext xidShift xidLimit xidFree atoms recorder sinceReply maxReplyBytes keymap modmap |
  "time a round trip may take before X11Timeout"
  X11Connection class >> defaultTimeoutMs [ ^5000 ]
  "largest reply accepted (bytes): above, the connection is broken (GetImage of a big window fits)"
  X11Connection class >> maxReplyBytes [ ^67108864 ]
  "the display of the platform (DISPLAY), else an X11Error"
  X11Connection class >> open [
    | name |
    name := Platform current x11DisplayName.
    name isNil ifTrue: [^X11Error new signal: 'x11: no X server on this platform (DISPLAY is not set)'].
    ^self openDisplay: name
  ]
  X11Connection class >> openDisplay: aString [ ^self openDisplay: aString timeoutMs: self defaultTimeoutMs ]
  X11Connection class >> openDisplay: aString timeoutMs: ms [
    | a s auth creds |
    a := X11Address parse: aString.
    auth := X11Auth forPlatform.
    creds := auth isNil ifTrue: [nil] ifFalse: [auth credentialsFor: a hostName: Platform current hostName].
    s := self connect: (a socketAddressIn: (Platform current x11SocketDirectory ifNil: ['/tmp/.X11-unix'])) timeoutMs: ms.
    ^self onSocket: s credentials: creds address: a timeoutMs: ms
  ]
  "a connection on a connected socket: setup, then the reader process"
  X11Connection class >> onSocket: aSocket credentials: creds address: anAddress timeoutMs: ms [
    ^self basicNew setSocket: aSocket address: anAddress; handshake: creds timeoutMs: ms; yourself
  ]
  X11Connection class >> onSocket: aSocket [ ^self onSocket: aSocket credentials: nil address: nil timeoutMs: self defaultTimeoutMs ]
  "connect to a Unix socket path (the simulated server: X11ServerSimulator)"
  "the only use of sockets: a connected Socket to a socket address ('unix:PATH' or 'host:port')"
  X11Connection class >> connect: anAddress timeoutMs: ms [
    | s |
    s := [Socket connectAddress: anAddress options: ''] on: NetError do: [:e | ^X11ConnectionClosed new signal: 'x11: cannot connect to ' , anAddress , ': ' , e messageText].
    [s waitConnectedMs: ms] on: NetError do: [:e | ^X11ConnectionClosed new signal: 'x11: cannot connect to ' , anAddress , ': ' , e messageText].
    ^s
  ]
  X11Connection class >> openUnix: aPath [ ^self onSocket: (self connect: 'unix:' , aPath timeoutMs: self defaultTimeoutMs) ]
  "record what is sent and received on aStream (a WriteStream on a String), as X11Transcript frames"
  X11Connection class >> openUnix: aPath recordTo: aStream [
    | s |
    s := self connect: 'unix:' , aPath timeoutMs: self defaultTimeoutMs.
    ^self basicNew setSocket: s address: nil; recordTo: aStream; handshake: nil timeoutMs: self defaultTimeoutMs; yourself
  ]
  setSocket: aSocket address: anAddress [
    socket := aSocket. address := anAddress.
    sequence := 0. received := 0. sinceReply := 0.
    pending := OrderedCollection new. events := X11EventQueue new.
    lock := Semaphore forMutualExclusion. closed := false. xidFree := OrderedCollection new.
    atoms := X11Atoms new. maxReplyBytes := X11Connection maxReplyBytes
  ]
  recordTo: aStream [ recorder := aStream. aStream nextPutAll: X11Transcript magic ]
  record: kind bytes: aString [
    | w |
    recorder isNil ifTrue: [^self].
    w := X11Writer new. w u8: kind value; u32: aString size; bytes: aString.
    recorder nextPutAll: w contents
  ]
  "read exactly n bytes within ms (X11Error otherwise)"
  read: n timeoutMs: ms [
    | ok |
    ok := socket waitUntil: [socket pull: n. socket buffered >= n or: [socket ended]] timeoutMs: ms.
    (ok and: [socket buffered >= n]) ifFalse: [
      socket ended ifTrue: [^X11ConnectionClosed new signal: 'x11: connection closed during setup'].
      ^X11Timeout new signal: 'x11: no setup answer'].
    ^socket receive: n
  ]
  handshake: creds timeoutMs: ms [
    | req head body full |
    req := X11Setup requestWith: creds.
    "the transcript never keeps the authorization"
    self record: $C bytes: (X11Setup requestWith: nil).
    socket send: req.
    head := [self read: 8 timeoutMs: ms] on: X11Error do: [:e | socket close. e pass].
    body := self read: (((head at: 7) value + ((head at: 8) value bitShift: 8)) * 4) timeoutMs: ms.
    full := head , body.
    self record: $S bytes: full.
    setup := [X11Setup decode: full] on: X11Error do: [:e | socket close. e pass].
    screen := setup screens at: (((address isNil ifTrue: [0] ifFalse: [address screen]) + 1) min: setup screens size).
    xidShift := 0.
    [(setup resourceMask bitAnd: (1 bitShift: xidShift)) = 0] whileTrue: [xidShift := xidShift + 1].
    xidNext := 1.
    xidLimit := (setup resourceMask bitShift: 0 - xidShift) + 1.
    reader := [self readLoop] newProcess.
    reader name: 'x11 reader'.
    reader priority: (Processor activePriority + 1 max: 5).
    reader resume
  ]
  setup [ ^setup ]
  screen [ ^screen ]
  root [ ^screen root ]
  atoms [ ^atoms ]
  isClosed [ ^closed ]
  closeReason [ ^closeReason ]
  sequence [ ^sequence ]
  "for tests: start numbering at n (wrap-around of the 16-bit sequence)"
  sequence: n [ sequence := n. received := n ]
  maxReplyBytes: n [ maxReplyBytes := n ]
  "largest request in bytes"
  maxRequestBytes [ ^setup maxRequestLength * 4 ]
  close [
    closed ifTrue: [^self].
    self broken: 'x11: connection closed'.
    socket close
  ]
  broken: aReason [
    | ps |
    lock critical: [
      closed ifFalse: [closed := true. closeReason := aReason].
      ps := pending asArray. pending := OrderedCollection new].
    ps do: [:p | p fail: (X11ConnectionClosed new messageText: closeReason; yourself)].
    events close
  ]

  "--- resource ids"
  "a new XID (X11Error when the range of the client is exhausted)"
  newId [
    xidFree isEmpty ifFalse: [^xidFree removeFirst].
    xidNext >= xidLimit ifTrue: [^X11Error new signal: 'x11: resource ids exhausted'].
    xidNext := xidNext + 1.
    ^setup resourceBase bitOr: (xidNext - 1 bitShift: xidShift)
  ]
  "an XID freed by the client (DestroyWindow, FreeGC…) may be reused"
  freeId: anId [ xidFree addLast: anId ]

  "--- sending"
  "a request: opcode, data byte, body written by aBlock on an X11Writer; answers its sequence"
  request: opcode data: d with: aBlock [ ^self send: (self encode: opcode data: d with: aBlock) reply: nil ]
  "a request with a reply: answers an X11Pending (decoder: block of the X11Reply)"
  request: opcode data: d with: aBlock decoder: decoder [ ^self send: (self encode: opcode data: d with: aBlock) reply: decoder ]
  encode: opcode data: d with: aBlock [
    | w b n |
    w := X11Writer new.
    w u8: opcode; u8: d; u16: 0.
    aBlock value: w.
    w pad.
    b := w contents.
    n := b size // 4.
    n > setup maxRequestLength ifTrue: [^X11Error new signal: 'x11: request too large (' , b size printString , ' bytes)'].
    b at: 3 put: (Character value: (n bitAnd: 255)); at: 4 put: (Character value: (n bitShift: -8)).
    ^b
  ]
  send: bytes reply: decoder [
    | p refused failed |
    refused := false. failed := false.
    lock critical: [
      closed
        ifTrue: [refused := true]
        ifFalse: [
          "a reply-bearing request every 65000 void ones keeps the 16-bit sequence widening exact"
          (decoder isNil and: [sinceReply >= self syncEvery]) ifTrue: [self rawSync].
          sequence := sequence + 1.
          decoder isNil
            ifTrue: [sinceReply := sinceReply + 1]
            ifFalse: [sinceReply := 0. p := X11Pending sequence: sequence decoder: decoder. pending addLast: p].
          self record: $C bytes: bytes.
          [socket send: bytes] on: NetError do: [:e | failed := true. e return: nil]]].
    refused ifTrue: [^X11ConnectionClosed new signal: (closeReason ifNil: ['x11: connection closed'])].
    failed ifTrue: [self broken: 'x11: connection lost'. decoder isNil ifFalse: [^X11ConnectionClosed new signal: closeReason]].
    ^decoder isNil ifTrue: [sequence] ifFalse: [p]
  ]
  "void requests in a row before a GetInputFocus is slipped in (below the 16-bit wrap)"
  syncEvery [ ^65000 ]
  "GetInputFocus whose reply is dropped (inside the lock)"
  rawSync [
    | p b |
    b := X11Writer new. b u8: 43; u8: 0; u16: 1.
    sequence := sequence + 1. sinceReply := 0.
    p := X11Pending sequence: sequence decoder: nil. p beDiscarded. pending addLast: p.
    self record: $C bytes: b contents.
    [socket send: b contents] on: NetError do: [:e | e return: nil]
  ]

  "--- reading (the reader process)"
  readLoop [
    [[closed] whileFalse: [self readMessage]]
      on: Error do: [:e | self broken: (e messageText ifNil: ['x11: reader failed']). e return: nil]
  ]
  readMessage [
    | h kind seq |
    h := socket receive: 32.
    h size < 32 ifTrue: [^self broken: 'x11: the server closed the connection'].
    kind := (h at: 1) value.
    kind = 1 ifTrue: [ | extra body |
      extra := ((X11Reader on: h from: 5 to: 8) u32) * 4.
      extra > maxReplyBytes ifTrue: [^X11Error new signal: 'x11: reply of ' , extra printString , ' bytes refused'].
      body := extra = 0 ifTrue: [''] ifFalse: [socket receive: extra].
      body size < extra ifTrue: [^self broken: 'x11: the server closed the connection'].
      self record: $S bytes: h , body.
      seq := self widen: (h at: 3) value + ((h at: 4) value bitShift: 8).
      ^self resolve: seq with: (X11Reply on: h , body)].
    self record: $S bytes: h.
    seq := self widen: (h at: 3) value + ((h at: 4) value bitShift: 8).
    kind = 0 ifTrue: [ | ev |
      ev := X11Event decode: h.
      ev sequence: seq.
      ^self resolve: seq withError: ev].
    events nextPut: ((X11Event decode: h) sequence: seq; yourself)
  ]
  "full sequence of a 16-bit one: the first at or after the last one received"
  widen: w [
    | full |
    full := received - (received bitAnd: 65535) + w.
    full < received ifTrue: [full := full + 65536].
    received := full.
    ^full
  ]
  "requests before seq that expected a reply and got none are failed (they cannot get one now)"
  takePending: seq [
    | p |
    lock critical: [
      [pending notEmpty and: [pending first sequence < seq]] whileTrue: [
        pending removeFirst fail: (X11Error new messageText: 'x11: reply missing'; yourself)].
      p := (pending notEmpty and: [pending first sequence = seq]) ifTrue: [pending removeFirst] ifFalse: [nil]].
    ^p
  ]
  resolve: seq with: aReply [
    | p |
    p := self takePending: seq.
    p isNil ifTrue: [^self].
    p resolve: aReply
  ]
  resolve: seq withError: anEvent [
    | p |
    p := self takePending: seq.
    p isNil ifTrue: [^events nextPut: anEvent].
    p isDiscarded ifTrue: [^self].
    p fail: (X11ProtocolError fromEvent: anEvent)
  ]

  "--- events"
  "the next event (or error of a void request); nil when the connection is closed"
  nextEvent [ | e | [(e := events nextTimeoutMs: 3600000) isNil and: [closed not]] whileTrue. ^e ]
  nextEventTimeoutMs: ms [ ^events nextTimeoutMs: ms ]
  pollEvent [ ^events tryNext ]
  pendingEvents [ ^events size ]
  "a round trip: every event caused by earlier requests is queued when it returns"
  sync [ ^(self getInputFocusAsync) value ]

  "--- atoms"
  internAtom: aString [ ^(self internAtomAsync: aString) value ]
  internAtomAsync: aString [ ^self internAtomAsync: aString onlyIfExists: false ]
  internAtomAsync: aString onlyIfExists: aBool [
    | known |
    known := atoms idOf: aString.
    known isNil ifFalse: [^(X11Pending sequence: 0 decoder: [:r | known]) resolve: nil; yourself].
    aString size > 65535 ifTrue: [^X11Error new signal: 'x11: atom name too long'].
    ^self request: 16 data: (aBool ifTrue: [1] ifFalse: [0]) with: [:w | w u16: aString size; u16: 0; bytes: aString]
      decoder: [:r | | id | id := r reader u32. id = 0 ifFalse: [atoms name: aString id: id]. id]
  ]
  "several atoms in one pipelined round trip"
  internAtoms: names [ ^((names collect: [:n | self internAtomAsync: n]) asArray) collect: [:p | p value] ]
  "--- extensions: {present. major opcode. first event. first error}"
  queryExtensionAsync: aString [
    aString size > 255 ifTrue: [^X11Error new signal: 'x11: extension name too long'].
    ^self request: 98 data: 0 with: [:w | w u16: aString size; u16: 0; bytes: aString]
      decoder: [:r | | rd | rd := r reader. {rd u8 = 1. rd u8. rd u8. rd u8}]
  ]
  queryExtension: aString [ ^(self queryExtensionAsync: aString) value ]
  atomName: anId [
    | known |
    known := atoms nameOf: anId.
    known isNil ifFalse: [^known].
    ^(self request: 17 data: 0 with: [:w | w u32: anId] decoder: [:r | | s |
      s := X11Connection decodeAtomName: r.
      atoms name: s id: anId. s]) value
  ]

  "--- windows"
  "CreateWindow; attributes: associations (X11Values windowAttributes); answers the new window"
  createWindowIn: parent x: x y: y width: w height: h border: b attributes: assocs [
    ^self createWindowIn: parent x: x y: y width: w height: h border: b class: 1 depth: 0 visual: 0 attributes: assocs
  ]
  createWindowIn: parent x: x y: y width: w height: h border: b class: c depth: d visual: v attributes: assocs [
    | id mv |
    id := self newId.
    mv := X11Values mask: X11Values windowAttributes of: assocs.
    self request: 1 data: d with: [:wr |
      wr u32: id; u32: parent; i16: x; i16: y; u16: (w max: 1); u16: (h max: 1); u16: b; u16: c; u32: v; u32: mv first.
      (mv at: 2) do: [:val | wr u32: val]].
    ^id
  ]
  changeWindow: win attributes: assocs [
    | mv |
    mv := X11Values mask: X11Values windowAttributes of: assocs.
    ^self request: 2 data: 0 with: [:wr | wr u32: win; u32: mv first. (mv at: 2) do: [:val | wr u32: val]]
  ]
  "answers {mapState. overrideRedirect. yourEventMask. allEventMasks. class} (mapState 0 unmapped, 1 unviewable, 2 viewable)"
  getWindowAttributesAsync: win [
    ^self request: 3 data: 0 with: [:wr | wr u32: win] decoder: [:r | X11Connection decodeWindowAttributes: r]
  ]
  getWindowAttributes: win [ ^(self getWindowAttributesAsync: win) value ]
  destroyWindow: win [ ^self request: 4 data: 0 with: [:wr | wr u32: win] ]
  "mode 0 insert, 1 delete"
  changeSaveSet: win mode: m [ ^self request: 6 data: m with: [:wr | wr u32: win] ]
  reparent: win to: parent x: x y: y [ ^self request: 7 data: 0 with: [:wr | wr u32: win; u32: parent; i16: x; i16: y] ]
  mapWindow: win [ ^self request: 8 data: 0 with: [:wr | wr u32: win] ]
  mapSubwindows: win [ ^self request: 9 data: 0 with: [:wr | wr u32: win] ]
  unmapWindow: win [ ^self request: 10 data: 0 with: [:wr | wr u32: win] ]
  "assocs: #x #y #width #height #borderWidth #sibling #stackMode (0 Above, 1 Below)"
  configure: win values: assocs [
    | mv |
    mv := X11Values mask: X11Values configure of: assocs.
    ^self request: 12 data: 0 with: [:wr | wr u32: win; u16: mv first; u16: 0. (mv at: 2) do: [:val | wr u32: val]]
  ]
  configure: win x: x y: y width: w height: h [
    ^self configure: win values: {#x -> (x bitAnd: 16rFFFFFFFF). #y -> (y bitAnd: 16rFFFFFFFF). #width -> (w max: 1). #height -> (h max: 1)}
  ]
  raise: win [ ^self configure: win values: {#stackMode -> 0} ]
  lower: win [ ^self configure: win values: {#stackMode -> 1} ]
  "answers {root. x. y. width. height. border. depth}"
  getGeometryAsync: drawable [
    ^self request: 14 data: 0 with: [:wr | wr u32: drawable] decoder: [:r | X11Connection decodeGeometry: r]
  ]
  getGeometry: drawable [ ^(self getGeometryAsync: drawable) value ]
  "answers an X11Tree (root, parent, children bottom to top)"
  queryTreeAsync: win [
    ^self request: 15 data: 0 with: [:wr | wr u32: win] decoder: [:r | X11Connection decodeTree: r]
  ]
  queryTree: win [ ^(self queryTreeAsync: win) value ]

  "--- properties"
  "mode 0 replace, 1 prepend, 2 append; format 8, 16 or 32; data: a byte string, or integers for 16 and 32"
  changeProperty: win atom: prop type: type format: f data: data [ ^self changeProperty: win atom: prop type: type format: f data: data mode: 0 ]
  changeProperty: win atom: prop type: type format: f data: data mode: m [
    | n |
    (#(8 16 32) includes: f) ifFalse: [^X11Error new signal: 'x11: bad property format'].
    n := f = 8 ifTrue: [data size] ifFalse: [data size].
    ^self request: 18 data: m with: [:wr |
      wr u32: win; u32: prop; u32: type; u8: f; zeros: 3; u32: n.
      f = 8 ifTrue: [wr bytes: data].
      f = 16 ifTrue: [data do: [:v | wr u16: v]].
      f = 32 ifTrue: [data do: [:v | wr u32: v]]]
  ]
  "UTF-8 text in a property (type: an atom, STRING or UTF8_STRING)"
  changeProperty: win atom: prop text: aString type: type [ ^self changeProperty: win atom: prop type: type format: 8 data: aString ]
  deleteProperty: win atom: prop [ ^self request: 19 data: 0 with: [:wr | wr u32: win; u32: prop] ]
  "at most maxBytes of the value (type 0: any type); answers an X11Property"
  getPropertyAsync: win atom: prop type: type maxBytes: maxBytes [
    ^self request: 20 data: 0 with: [:wr | wr u32: win; u32: prop; u32: type; u32: 0; u32: (maxBytes + 3 // 4 max: 0)]
      decoder: [:r | X11Connection decodeProperty: r]
  ]
  getProperty: win atom: prop type: type maxBytes: maxBytes [ ^(self getPropertyAsync: win atom: prop type: type maxBytes: maxBytes) value ]
  "--- reply decoders (class side: the fuzzer drives them too)"
  "{mapState. overrideRedirect. yourEventMask. allEventMasks. class}"
  X11Connection class >> decodeWindowAttributes: r [
    (r readerAt: 40) need: 4.
    ^{(r readerAt: 26) u8. (r readerAt: 27) u8 ~= 0. (r readerAt: 36) u32. (r readerAt: 32) u32. (r readerAt: 12) u16}
  ]
  "{root. x. y. width. height. border. depth}"
  X11Connection class >> decodeGeometry: r [ | rd | rd := r reader. ^{rd u32. rd i16. rd i16. rd u16. rd u16. rd u16. r data} ]
  X11Connection class >> decodeTree: r [
    | rd root parent n |
    rd := r reader. root := rd u32. parent := rd u32. n := rd u16. rd skip: 14.
    n := rd count: n of: 4.
    ^X11Tree root: root parent: parent children: ((1 to: n) collect: [:i | rd u32])
  ]
  X11Connection class >> decodeAtomName: r [
    | rd n |
    rd := r reader. n := rd u16. rd skip: 22.
    ^rd bytes: (rd count: n of: 1)
  ]
  "{keysymsPerKeycode. keysyms}"
  X11Connection class >> decodeKeyboardMapping: r [
    | rd per n |
    per := r data. rd := r reader. rd skip: 24.
    n := rd count: (rd remaining // 4) of: 4.
    ^{per. (1 to: n) collect: [:i | rd u32]}
  ]
  "eight lists of keycodes"
  X11Connection class >> decodeModifierMapping: r [
    | rd per |
    per := r data. rd := r reader. rd skip: 24. rd count: per * 8 of: 1.
    ^(1 to: 8) collect: [:m | ((1 to: per) collect: [:i | rd u8]) reject: [:k | k = 0]]
  ]
  X11Connection class >> decodeProperty: aReply [
    | rd f type after n bytes |
    f := aReply data.
    rd := aReply reader.
    type := rd u32. after := rd u32. n := rd u32. rd skip: 12.
    (#(0 8 16 32) includes: f) ifFalse: [^X11Error new signal: 'x11: bad property format ' , f printString].
    bytes := f = 0 ifTrue: [0] ifFalse: [n * (f // 8)].
    rd count: bytes of: 1.
    ^X11Property type: type format: f value: (rd bytes: bytes) bytesAfter: after
  ]

  "--- selections, events, grabs, focus"
  setSelectionOwner: win selection: atom time: t [ ^self request: 22 data: 0 with: [:wr | wr u32: win; u32: atom; u32: t] ]
  getSelectionOwnerAsync: atom [ ^self request: 23 data: 0 with: [:wr | wr u32: atom] decoder: [:r | r reader u32] ]
  getSelectionOwner: atom [ ^(self getSelectionOwnerAsync: atom) value ]
  "SendEvent of an X11Event to a window with an event mask"
  sendEvent: anEvent to: win mask: m propagate: aBool [
    | b |
    b := anEvent bytes.
    ^self request: 25 data: (aBool ifTrue: [1] ifFalse: [0]) with: [:wr | wr u32: win; u32: m; bytes: b]
  ]
  "a ClientMessage of format 32 (five values) to a window, without mask (to its owner)"
  sendClientMessage: type to: win data: values [ ^self sendClientMessage: type to: win data: values mask: 0 ]
  sendClientMessage: type to: win data: values mask: m [
    | w |
    w := X11Writer new.
    1 to: 5 do: [:i | w u32: (i <= values size ifTrue: [values at: i] ifFalse: [0])].
    ^self sendEvent: (X11Event type: #ClientMessage fields: {#format -> 32. #window -> win. #messageType -> type. #data -> w contents})
      to: win mask: m propagate: false
  ]
  "pointer and keyboard modes: 0 synchronous, 1 asynchronous; answers the status (0 success)"
  grabPointerAsync: win ownerEvents: aBool mask: m cursor: c time: t [
    ^self request: 26 data: (aBool ifTrue: [1] ifFalse: [0]) with: [:wr | wr u32: win; u16: m; u8: 1; u8: 1; u32: 0; u32: c; u32: t]
      decoder: [:r | r data]
  ]
  ungrabPointer: t [ ^self request: 27 data: 0 with: [:wr | wr u32: t] ]
  "button 0: any; modifiers 16r8000: any"
  grabButton: button modifiers: mods window: win mask: m pointerMode: pm cursor: c [
    ^self request: 28 data: 0 with: [:wr | wr u32: win; u16: m; u8: pm; u8: 1; u32: 0; u32: c; u8: button; u8: 0; u16: mods]
  ]
  ungrabButton: button modifiers: mods window: win [ ^self request: 29 data: button with: [:wr | wr u32: win; u16: mods; u16: 0] ]
  grabKey: keycode modifiers: mods window: win [ ^self request: 33 data: 1 with: [:wr | wr u32: win; u16: mods; u8: keycode; u8: 1; u8: 1; zeros: 3] ]
  ungrabKey: keycode modifiers: mods window: win [ ^self request: 34 data: keycode with: [:wr | wr u32: win; u16: mods; u16: 0] ]
  "GrabKeyboard (asynchronous modes); answers an X11Pending of the status (0 success, 1 already grabbed)"
  grabKeyboardAsync: win ownerEvents: aBool time: t [
    ^self request: 31 data: (aBool ifTrue: [1] ifFalse: [0]) with: [:wr | wr u32: win; u32: t; u8: 1; u8: 1; u16: 0]
      decoder: [:r | r data]
  ]
  ungrabKeyboard: t [ ^self request: 32 data: 0 with: [:wr | wr u32: t] ]
  "mode 0 AsyncPointer, 1 SyncPointer, 2 ReplayPointer, 3 AsyncKeyboard…"
  allowEvents: mode time: t [ ^self request: 35 data: mode with: [:wr | wr u32: t] ]
  "revert: 0 None, 1 PointerRoot, 2 Parent"
  setInputFocus: win revertTo: r time: t [ ^self request: 42 data: r with: [:wr | wr u32: win; u32: t] ]
  "answers {focus. revertTo}"
  getInputFocusAsync [ ^self request: 43 data: 0 with: [:wr | ] decoder: [:r | {r reader u32. r data}] ]
  getInputFocus [ ^self getInputFocusAsync value ]
  killClient: resource [ ^self request: 113 data: 0 with: [:wr | wr u32: resource] ]

  "--- graphics"
  createGC: drawable values: assocs [
    | id mv |
    id := self newId.
    mv := X11Values mask: X11Values gc of: assocs.
    self request: 55 data: 0 with: [:wr | wr u32: id; u32: drawable; u32: mv first. (mv at: 2) do: [:v | wr u32: v]].
    ^id
  ]
  freeGC: gc [ self request: 60 data: 0 with: [:wr | wr u32: gc]. self freeId: gc ]
  createPixmap: drawable width: w height: h depth: d [
    | id |
    id := self newId.
    self request: 53 data: d with: [:wr | wr u32: id; u32: drawable; u16: w; u16: h].
    ^id
  ]
  freePixmap: pix [ self request: 54 data: 0 with: [:wr | wr u32: pix]. self freeId: pix ]
  clearArea: win x: x y: y width: w height: h exposures: aBool [
    ^self request: 61 data: (aBool ifTrue: [1] ifFalse: [0]) with: [:wr | wr u32: win; i16: x; i16: y; u16: w; u16: h]
  ]
  "PutImage of ZPixmap rows (B G R x, 4 bytes per pixel, depth 24): bytes of w × h pixels"
  putImage: drawable gc: gc x: x y: y width: w height: h bytes: aString [
    ^self request: 72 data: 2 with: [:wr | wr u32: drawable; u32: gc; u16: w; u16: h; i16: x; i16: y; u8: 0; u8: 24; u16: 0; bytes: aString]
  ]
  "the pixels of aRect of aForm sent to drawable at (dx, dy), split in bands under the request
   limit; answers the number of requests"
  putForm: aForm rect: aRect gc: gc on: drawable x: dx y: dy [
    | r rows n |
    r := aRect intersect: aForm bounds.
    r isEmpty ifTrue: [^0].
    rows := (self maxRequestBytes - 64) // (r width * 4) max: 1.
    r width * 4 + 64 > self maxRequestBytes ifTrue: [^X11Error new signal: 'x11: image row too wide'].
    n := 0.
    r top to: r bottom - 1 by: rows do: [:y | | band h bits s |
      h := rows min: r bottom - y.
      band := Rect x: r left y: y width: r width height: h.
      bits := (aForm copyRect: band) bits.
      s := String new: bits size.
      s primReplaceFrom: 1 to: bits size with: bits startingAt: 1.
      self putImage: drawable gc: gc x: dx + (r left - aRect left) y: dy + (y - aRect top) width: r width height: h bytes: s.
      n := n + 1].
    ^n
  ]
  "GetImage (ZPixmap, all planes): answers the bytes (4 per pixel at depth 24)"
  getImageAsync: drawable x: x y: y width: w height: h [
    ^self request: 73 data: 2 with: [:wr | wr u32: drawable; i16: x; i16: y; u16: w; u16: h; u32: 16rFFFFFFFF]
      decoder: [:r | | rd | rd := r reader. rd skip: 24. rd bytes: rd remaining]
  ]
  getImage: drawable x: x y: y width: w height: h [ ^(self getImageAsync: drawable x: x y: y width: w height: h) value ]
  "a cursor of the core cursor font (glyph: a shape of cursorfont.h, 68 the arrow)"
  createGlyphCursor: glyph [
    | font id |
    font := self newId.
    self request: 45 data: 0 with: [:wr | wr u32: font; u16: 6; u16: 0; bytes: 'cursor'].
    id := self newId.
    self request: 94 data: 0 with: [:wr | wr u32: id; u32: font; u32: font; u16: glyph; u16: glyph + 1; u16: 0; u16: 0; u16: 0; u16: 65535; u16: 65535; u16: 65535].
    self request: 46 data: 0 with: [:wr | wr u32: font].
    ^id
  ]

  "--- keyboard"
  "keysyms of the keycodes (cached until refreshKeyboard): {keysymsPerKeycode. Array of keysyms}"
  keyboardMapping [
    | first count |
    keymap isNil ifFalse: [^keymap].
    first := setup minKeycode. count := setup maxKeycode - first + 1.
    keymap := (self request: 101 data: 0 with: [:wr | wr u8: first; u8: count; u16: 0] decoder: [:r | X11Connection decodeKeyboardMapping: r]) value.
    ^keymap
  ]
  "eight lists of keycodes (Shift Lock Control Mod1…Mod5)"
  modifierMapping [
    modmap isNil ifFalse: [^modmap].
    modmap := (self request: 119 data: 0 with: [:wr | ] decoder: [:r | X11Connection decodeModifierMapping: r]) value.
    ^modmap
  ]
  "forget the mappings (MappingNotify)"
  refreshKeyboard [ keymap := nil. modmap := nil ]
  "keycodes that produce keysym (first column of each keycode)"
  keycodesOf: keysym [
    | m per syms r |
    m := self keyboardMapping. per := m first max: 1. syms := m at: 2.
    r := OrderedCollection new.
    1 to: syms size by: per do: [:i | (syms at: i) = keysym ifTrue: [r add: setup minKeycode + (i - 1 // per)]].
    ^r asArray
  ]
  keysymOf: keycode [
    | m per i |
    m := self keyboardMapping. per := m first max: 1.
    i := keycode - setup minKeycode * per + 1.
    ^(i between: 1 and: (m at: 2) size) ifTrue: [(m at: 2) at: i] ifFalse: [0]
  ]
  "the keysym of a column of the keycode (1 plain, 2 with Shift; 0 when none)"
  keysymOf: keycode column: n [
    | m per i |
    m := self keyboardMapping. per := m first max: 1.
    (n between: 1 and: per) ifFalse: [^0].
    i := keycode - setup minKeycode * per + n.
    ^(i between: 1 and: (m at: 2) size) ifTrue: [(m at: 2) at: i] ifFalse: [0]
  ]
  "modifier bit (1 Shift, 2 Lock, 4 Control, 8 Mod1…) of the keycodes of keysym, 0 when none"
  modifierOf: keysym [
    | codes map |
    codes := self keycodesOf: keysym.
    map := self modifierMapping.
    1 to: map size do: [:i | ((map at: i) anySatisfy: [:k | codes includes: k]) ifTrue: [^1 bitShift: i - 1]].
    ^0
  ]
  printOn: aStream [ aStream nextPutAll: 'X11Connection('; print: (setup isNil ifTrue: [nil] ifFalse: [setup vendor]); nextPutAll: (closed ifTrue: [' closed'] ifFalse: ['']); nextPut: $) ]
]

"QueryTree's answer"
Object subclass: X11Tree [
  | root parent children |
  X11Tree class >> root: r parent: p children: c [ ^self basicNew setRoot: r parent: p children: c ]
  setRoot: r parent: p children: c [ root := r. parent := p. children := c ]
  root [ ^root ]
  parent [ ^parent ]
  "bottom to top"
  children [ ^children ]
]

"Recorded sessions (tests/x11/*.xrec): 'XREC1' and a newline, then frames {kind u8 ('C' sent by the
 client, 'S' received from the server). length u32. bytes}. The setup request is recorded without
 its authorization."
Object subclass: X11Transcript [
  | frames |
  X11Transcript class >> magic [ ^'XREC1' , (String with: (Character value: 10)) ]
  "frames {kind. bytes}; X11Error when malformed (bounded by what remains)"
  X11Transcript class >> fromBytes: aString [
    | r list |
    (aString startsWith: self magic) ifFalse: [^X11Error new signal: 'x11: not a transcript'].
    r := X11Reader on: aString from: self magic size + 1 to: aString size.
    list := OrderedCollection new.
    [r atEnd] whileFalse: [ | k n |
      k := Character value: r u8.
      (k = $C or: [k = $S]) ifFalse: [^X11Error new signal: 'x11: bad transcript frame'].
      n := r u32.
      list add: {k. r bytes: n}].
    ^self basicNew setFrames: list asArray
  ]
  setFrames: a [ frames := a ]
  frames [ ^frames ]
  clientBytes [ ^(frames select: [:f | f first = $C]) inject: '' into: [:a :f | a , (f at: 2)] ]
  serverBytes [ ^(frames select: [:f | f first = $S]) inject: '' into: [:a :f | a , (f at: 2)] ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Association Character Dictionary Error Fs NetError Object OrderedCollection Platform Processor
  Rect Semaphore Socket String WriteStream"
