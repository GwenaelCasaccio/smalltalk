"Wayland wire protocol (epic #616, step 2; docs/journal/wayland.md). Both ends of a connection
 share one codec: messages are an object id, a 32-bit word holding the size (high 16 bits) and the
 opcode, then little-endian arguments (int, uint, fixed 24.8, string and array with their length and
 padding, object and new_id as ids, fd out of band, passed with the bytes by Socket>>send:fds:).
 Interfaces come from the protocol XML through tables generated in Smalltalk (WlProtocolGenerator,
 st/kernel/88-waylandprotocols.st). Everything read is untrusted: sizes are bounded by the message
 and by fixed limits, and decoding raises only WaylandError."

Error subclass: WaylandError [ ]

"an error a compositor reports with wl_display.error (object, code) before closing the client"
WaylandError subclass: WaylandProtocolError [
  | objectId code |
  WaylandProtocolError class >> object: anId code: aCode text: aString [ ^self new setObject: anId code: aCode; signal: aString ]
  setObject: anId code: aCode [ objectId := anId. code := aCode ]
  objectId [ ^objectId ]
  code [ ^code ]
]

"--- the XML subset of protocol files: elements and attributes; text, comments, processing
 instructions and CDATA skipped. Bounded: size, depth, attributes per element."
Object subclass: WlXmlElement [
  | name attributes children |
  WlXmlElement class >> named: aString [ ^self basicNew setName: aString ]
  setName: aString [ name := aString. attributes := Dictionary new. children := OrderedCollection new ]
  name [ ^name ]
  at: aKey [ ^attributes at: aKey ifAbsent: [nil] ]
  at: aKey put: aValue [ ^attributes at: aKey put: aValue ]
  attributeCount [ ^attributes size ]
  add: anElement [ ^children add: anElement ]
  children [ ^children ]
  elements: aName [ ^children select: [:c | c name = aName] ]
  printOn: aStream [ aStream nextPut: $<; nextPutAll: name; nextPut: $> ]
]

Object subclass: WlXmlReader [
  | text pos |
  WlXmlReader class >> maxBytes [ ^4194304 ]
  WlXmlReader class >> maxDepth [ ^32 ]
  WlXmlReader class >> maxAttributes [ ^64 ]
  "the root element of an XML text"
  WlXmlReader class >> parse: aString [ ^self basicNew setText: aString; document ]
  setText: aString [ text := aString. pos := 1 ]
  fail: aString [ ^WaylandError new signal: 'wayland xml: ' , aString ]
  lookingAt: aString [
    pos + aString size - 1 > text size ifTrue: [^false].
    1 to: aString size do: [:i | (text at: pos + i - 1) = (aString at: i) ifFalse: [^false]].
    ^true
  ]
  skipPast: aString [
    | i |
    i := text indexOfSubstring: aString startingAt: pos.
    i = 0 ifTrue: [^self fail: 'unterminated ' , aString].
    pos := i + aString size
  ]
  peek [ pos > text size ifTrue: [^self fail: 'truncated']. ^text at: pos ]
  skipBlanks [ [pos <= text size and: [(text at: pos) isSeparator]] whileTrue: [pos := pos + 1] ]
  isNameChar: c [ ^c isLetter or: [c isDigit or: [c = $_ or: [c = $- or: [c = $: or: [c = $.]]]]] ]
  name [
    | start |
    start := pos.
    [pos <= text size and: [self isNameChar: (text at: pos)]] whileTrue: [pos := pos + 1].
    pos = start ifTrue: [^self fail: 'name expected'].
    ^text copyFrom: start to: pos - 1
  ]
  "an attribute value between quotes, with the five predefined entities and numeric ones"
  value [
    | q end raw |
    q := self peek.
    (q = $" or: [q = $']) ifFalse: [^self fail: 'quote expected'].
    end := text indexOfSubstring: (String with: q) startingAt: pos + 1.
    end = 0 ifTrue: [^self fail: 'unterminated value'].
    raw := text copyFrom: pos + 1 to: end - 1.
    pos := end + 1.
    ^self decode: raw
  ]
  decode: aString [
    | out i j ent |
    (aString includes: $&) ifFalse: [^aString].
    out := WriteStream on: (String new: aString size).
    i := 1.
    [i <= aString size] whileTrue: [
      (aString at: i) = $&
        ifTrue: [
          j := aString indexOfSubstring: ';' startingAt: i.
          (j = 0 or: [j - i > 10]) ifTrue: [^self fail: 'bad entity'].
          ent := aString copyFrom: i + 1 to: j - 1.
          out nextPutAll: (self entity: ent).
          i := j + 1]
        ifFalse: [out nextPut: (aString at: i). i := i + 1]].
    ^out contents
  ]
  entity: aName [
    | n |
    aName = 'amp' ifTrue: [^'&']. aName = 'lt' ifTrue: [^'<']. aName = 'gt' ifTrue: [^'>'].
    aName = 'quot' ifTrue: [^'"']. aName = 'apos' ifTrue: [^''''].
    (aName size between: 2 and: 9) & (aName notEmpty and: [aName first = $#]) ifFalse: [^self fail: 'unknown entity'].
    n := (aName at: 2) = $x
      ifTrue: [Integer readFrom: (aName copyFrom: 3 to: aName size) radix: 16]
      ifFalse: [Integer readFrom: (aName copyFrom: 2 to: aName size) radix: 10].
    (n isNil or: [n < 1 or: [n > 16r10FFFF]]) ifTrue: [^self fail: 'bad character reference'].
    ^String fromCodePoints: {n}
  ]
  "pos at '<' of a start tag: the element, and whether it has content (not self-closed)"
  startTag [
    | e |
    pos := pos + 1.
    e := WlXmlElement named: self name.
    [self skipBlanks. self peek = $> or: [self lookingAt: '/>']] whileFalse: [
      | k |
      k := self name.
      self skipBlanks.
      self peek = $= ifFalse: [^self fail: '= expected'].
      pos := pos + 1.
      self skipBlanks.
      e at: k put: self value.
      e attributeCount > WlXmlReader maxAttributes ifTrue: [^self fail: 'too many attributes']].
    self peek = $> ifTrue: [pos := pos + 1. ^{e. true}].
    pos := pos + 2.
    ^{e. false}
  ]
  document [
    | root stack i |
    text size > WlXmlReader maxBytes ifTrue: [^self fail: 'file too large'].
    stack := OrderedCollection new.
    root := nil.
    [i := text indexOfSubstring: '<' startingAt: pos. i > 0] whileTrue: [
      pos := i.
      (self lookingAt: '<!--') ifTrue: [self skipPast: '-->'] ifFalse: [
      (self lookingAt: '<![CDATA[') ifTrue: [self skipPast: ']]>'] ifFalse: [
      (self lookingAt: '<?') | (self lookingAt: '<!') ifTrue: [self skipPast: '>'] ifFalse: [
      (self lookingAt: '</')
        ifTrue: [
          | n |
          pos := pos + 2.
          n := self name.
          self skipBlanks.
          self peek = $> ifFalse: [^self fail: '> expected'].
          pos := pos + 1.
          (stack isEmpty or: [stack last name ~= n]) ifTrue: [^self fail: 'mismatched </' , n , '>'].
          stack removeLast]
        ifFalse: [
          | t |
          t := self startTag.
          stack isEmpty
            ifTrue: [root isNil ifFalse: [^self fail: 'two root elements']. root := t first]
            ifFalse: [stack last add: t first].
          (t at: 2) ifTrue: [
            stack size >= WlXmlReader maxDepth ifTrue: [^self fail: 'too deep'].
            stack addLast: t first]]]]]].
    stack isEmpty ifFalse: [^self fail: 'unclosed <' , stack last name , '>'].
    root isNil ifTrue: [^self fail: 'no element'].
    ^root
  ]
]

"--- interfaces"
"a request or event: name, argument types (#int #uint #fixed #string #object #newId #array #fd),
 nullability, interface of each object or new_id argument (nil: any, for an untyped new_id the
 interface is the preceding string argument), version since which it exists, destructor or not"
Object subclass: WlMessageSpec [
  | name opcode types nullable interfaces since destructor selector fdCount |
  "from a table entry #('name' 'signature' #(interfaces) since destructor)"
  WlMessageSpec class >> fromTable: anArray opcode: n [ ^self basicNew setTable: anArray opcode: n ]
  WlMessageSpec class >> typeOf: aCharacter [
    aCharacter = $i ifTrue: [^#int]. aCharacter = $u ifTrue: [^#uint]. aCharacter = $f ifTrue: [^#fixed].
    aCharacter = $s ifTrue: [^#string]. aCharacter = $o ifTrue: [^#object]. aCharacter = $n ifTrue: [^#newId].
    aCharacter = $a ifTrue: [^#array]. aCharacter = $h ifTrue: [^#fd].
    ^WaylandError new signal: 'wayland: bad signature character'
  ]
  setTable: anArray opcode: n [
    | sig ts ns null |
    name := anArray at: 1. opcode := n.
    sig := anArray at: 2.
    ts := OrderedCollection new. ns := OrderedCollection new. null := false.
    sig do: [:c | c = $? ifTrue: [null := true] ifFalse: [ts add: (WlMessageSpec typeOf: c). ns add: null. null := false]].
    types := ts asArray. nullable := ns asArray.
    interfaces := (anArray at: 3) collect: [:s | s isEmpty ifTrue: [nil] ifFalse: [s]].
    interfaces size = types size ifFalse: [^WaylandError new signal: 'wayland: table ' , name , ' has a bad interface list'].
    since := anArray at: 4.
    destructor := (anArray at: 5) = 1.
    fdCount := (types select: [:t | t == #fd]) size
  ]
  name [ ^name ]
  opcode [ ^opcode ]
  types [ ^types ]
  nullable [ ^nullable ]
  interfaces [ ^interfaces ]
  since [ ^since ]
  isDestructor [ ^destructor ]
  "the one-argument selector that handles it: create_surface -> #createSurface: (a compositor's
   resources implement the requests they support)"
  selector [ ^selector ifNil: [selector := (WlMessageSpec selectorFor: name) asSymbol] ]
  WlMessageSpec class >> selectorFor: aName [
    | out up |
    out := WriteStream on: (String new: aName size + 1).
    up := false.
    aName do: [:c | c = $_ ifTrue: [up := true] ifFalse: [out nextPut: (up ifTrue: [c asUppercase] ifFalse: [c]). up := false]].
    out nextPut: $:.
    ^out contents
  ]
  fdCount [ ^fdCount ]
  printOn: aStream [ aStream nextPutAll: name ]
]

Object subclass: WlInterface [
  | name version requests events enums byName |
  "from a generated table #('name' version #(requests) #(events) #(enums))"
  WlInterface class >> fromTable: anArray [ ^self basicNew setTable: anArray ]
  setTable: anArray [
    name := anArray at: 1. version := anArray at: 2.
    requests := self specs: (anArray at: 3).
    events := self specs: (anArray at: 4).
    byName := Dictionary new.
    byName at: #requests put: (self index: requests); at: #events put: (self index: events).
    enums := Dictionary new.
    (anArray at: 5) do: [:e | | d | d := Dictionary new. (e at: 2) do: [:p | d at: (p at: 1) put: (p at: 2)]. enums at: (e at: 1) put: d]
  ]
  specs: aTable [ ^(1 to: aTable size) collect: [:i | WlMessageSpec fromTable: (aTable at: i) opcode: i - 1] ]
  index: specs [ | d | d := Dictionary new. specs do: [:m | d at: m name put: m]. ^d ]
  "the request (#requests) or event (#events) named aName, or what aBlock answers"
  message: aName in: aDirection ifAbsent: aBlock [ ^(byName at: aDirection) at: aName ifAbsent: aBlock ]
  name [ ^name ]
  version [ ^version ]
  requests [ ^requests ]
  events [ ^events ]
  "#requests or #events"
  messages: aDirection [ ^aDirection == #requests ifTrue: [requests] ifFalse: [events] ]
  request: aName [ ^self message: aName in: #requests ifAbsent: [WaylandError new signal: 'wayland: ' , name , ' has no request ' , aName] ]
  event: aName [ ^self message: aName in: #events ifAbsent: [WaylandError new signal: 'wayland: ' , name , ' has no event ' , aName] ]
  enum: anEnum entry: anEntry [ ^((enums at: anEnum ifAbsent: [^nil]) at: anEntry ifAbsent: [nil]) ]
  enumNames [ ^enums keys asSortedCollection asArray ]
  printOn: aStream [ aStream nextPutAll: name; nextPut: $v; print: version ]
]

"every interface of the generated tables, by name (built once per connection or protocol user)"
Object subclass: WlProtocol [
  | interfaces |
  WlProtocol class >> standard [ ^self basicNew setTables: (WlProtocols interfaceSelectors collect: [:s | WlProtocols perform: s]) ]
  WlProtocol class >> tables: anArray [ ^self basicNew setTables: anArray ]
  setTables: anArray [
    interfaces := Dictionary new.
    anArray do: [:t | | i | i := WlInterface fromTable: t. interfaces at: i name put: i]
  ]
  at: aName [ ^interfaces at: aName ifAbsent: [WaylandError new signal: 'wayland: unknown interface ' , aName printString] ]
  at: aName ifAbsent: aBlock [ ^interfaces at: aName ifAbsent: aBlock ]
  names [ ^interfaces keys asSortedCollection asArray ]
]

"--- messages"
Object subclass: WlMessage [
  | objectId spec args fds |
  WlMessage class >> object: anId spec: aSpec args: anArray [ ^self basicNew setObject: anId spec: aSpec args: anArray ]
  setObject: anId spec: aSpec args: anArray [ objectId := anId. spec := aSpec. args := anArray ]
  objectId [ ^objectId ]
  spec [ ^spec ]
  name [ ^spec name ]
  opcode [ ^spec opcode ]
  args [ ^args ]
  arg: i [ ^args at: i ]
  printOn: aStream [
    aStream print: objectId; nextPut: $.; nextPutAll: spec name; nextPut: $(.
    args doWithIndex: [:a :i | i > 1 ifTrue: [aStream nextPutAll: ', ']. aStream print: a].
    aStream nextPut: $)
  ]
]

"Little-endian writer of message bodies"
Object subclass: WlWriter [
  "bytes written into a buffer that doubles when full (no WriteStream: a message is a few words and
   encoding one sits on the compositor's path for every request and event)"
  | buf pos |
  WlWriter class >> new [ ^self basicNew setBuffer: 64 ]
  setBuffer: n [ buf := String new: n. pos := 0 ]
  fail: aString [ ^WaylandError new signal: 'wayland: ' , aString ]
  room: n [
    | nb |
    pos + n > buf size ifFalse: [^self].
    nb := String new: (buf size * 2 max: pos + n).
    nb primReplaceFrom: 1 to: pos with: buf startingAt: 1.
    buf := nb
  ]
  position [ ^pos ]
  byte: n [ self room: 1. pos := pos + 1. buf at: pos put: (Character value: n) ]
  bytes: aString [
    aString isEmpty ifTrue: [^self].
    self room: aString size.
    buf primReplaceFrom: pos + 1 to: pos + aString size with: aString startingAt: 1.
    pos := pos + aString size
  ]
  "a word at byte offset p + 1 already written (a header patched once the body is known)"
  put32: n at: p [
    buf at: p + 1 put: (Character value: (n bitAnd: 255)); at: p + 2 put: (Character value: ((n bitShift: -8) bitAnd: 255));
      at: p + 3 put: (Character value: ((n bitShift: -16) bitAnd: 255)); at: p + 4 put: (Character value: ((n bitShift: -24) bitAnd: 255))
  ]
  "one primitive store of 8 bytes (the 4 past the word are overwritten by what follows, or cut by
   contents)"
  u32: n [
    (n isInteger and: [n between: 0 and: 16rFFFFFFFF]) ifFalse: [^self fail: 'uint out of range: ' , n printString].
    self room: 8.
    buf word64At: pos + 1 put: n.
    pos := pos + 4
  ]
  i32: n [
    (n isInteger and: [n between: -2147483648 and: 2147483647]) ifFalse: [^self fail: 'int out of range: ' , n printString].
    self u32: (n < 0 ifTrue: [n + 4294967296] ifFalse: [n])
  ]
  "a number as 24.8 fixed point (rounded to 1/256)"
  fixed: x [ x isNumber ifFalse: [^self fail: 'fixed expects a number']. self i32: (x * 256) rounded ]
  pad: n [ (4 - (n \\ 4)) \\ 4 timesRepeat: [self byte: 0] ]
  "a string (bytes, no NUL inside) or nil (length 0)"
  string: aString [
    aString isNil ifTrue: [^self u32: 0].
    aString isString ifFalse: [^self fail: 'string expected'].
    (aString includes: (Character value: 0)) ifTrue: [^self fail: 'string with a NUL byte'].
    self u32: aString size + 1.
    self bytes: aString; byte: 0.
    self pad: aString size + 1
  ]
  array: aString [
    aString isString ifFalse: [^self fail: 'array expects bytes'].
    self u32: aString size.
    self bytes: aString.
    self pad: aString size
  ]
  contents [ ^buf copyFrom: 1 to: pos ]
]

"Bounded little-endian reader of one message body"
Object subclass: WlReader [
  | bytes pos limit |
  WlReader class >> on: aString from: start to: end [ ^self basicNew setBytes: aString from: start to: end ]
  setBytes: aString from: start to: end [ bytes := aString. pos := start. limit := end ]
  position [ ^pos ]
  remaining [ ^limit - pos + 1 ]
  atEnd [ ^pos > limit ]
  fail: aString [ ^WaylandError new signal: 'wayland: ' , aString ]
  need: n [ (n < 0 or: [n > (limit - pos + 1)]) ifTrue: [^self fail: 'argument past the end of the message'] ]
  u32 [
    | v |
    self need: 4.
    v := WlCodec u32In: bytes at: pos.
    pos := pos + 4.
    ^v
  ]
  i32 [ | v | v := self u32. ^v >= 2147483648 ifTrue: [v - 4294967296] ifFalse: [v] ]
  "24.8 fixed point: an Integer when exact, else a Fraction"
  fixed [ ^self i32 / 256 ]
  padded: n [
    | r |
    self need: n + ((4 - (n \\ 4)) \\ 4).
    r := bytes copyFrom: pos to: pos + n - 1.
    pos := pos + n + ((4 - (n \\ 4)) \\ 4).
    ^r
  ]
  "nil for length 0; the bytes without their NUL; a missing or inner NUL is an error"
  string [
    | n s |
    n := self u32.
    n = 0 ifTrue: [^nil].
    s := self padded: n.
    (s last value = 0) ifFalse: [^self fail: 'string not NUL-terminated'].
    s := s copyFrom: 1 to: n - 1.
    (s includes: (Character value: 0)) ifTrue: [^self fail: 'string with a NUL byte'].
    ^s
  ]
  array [ ^self padded: self u32 ]
]

"Encoding and decoding of whole messages against message specs"
Object subclass: WlCodec [
  "largest message, header included (libwayland's default)"
  WlCodec class >> maxMessageBytes [ ^4096 ]
  WlCodec class >> fail: aString [ ^WaylandError new signal: 'wayland: ' , aString ]
  "bytes of message spec on object anId with args (one per argument: Integer, Number for fixed,
   String or nil, object id or 0, new id, String of bytes for an array, anything for an fd: fds are
   passed apart, see fdsOf:args:)"
  WlCodec class >> encode: anId spec: aSpec args: anArray [
    | w size types nullable |
    types := aSpec types.
    anArray size = types size ifFalse: [^self fail: aSpec name , ' takes ' , types size printString , ' arguments'].
    nullable := aSpec nullable.
    w := WlWriter new.
    w u32: anId; u32: 0.
    1 to: types size do: [:i | self write: (anArray at: i) type: (types at: i) nullable: (nullable at: i) on: w].
    size := w position.
    size > self maxMessageBytes ifTrue: [^self fail: aSpec name , ' message larger than 4096 bytes'].
    w put32: (size bitShift: 16) + aSpec opcode at: 4.
    ^w contents
  ]
  WlCodec class >> write: v type: t nullable: n on: w [
    t == #int ifTrue: [^w i32: v].
    t == #uint ifTrue: [^w u32: v].
    t == #fixed ifTrue: [^w fixed: v].
    t == #string ifTrue: [(v isNil and: [n not]) ifTrue: [^self fail: 'null string']. ^w string: v].
    t == #object ifTrue: [((v isNil or: [v = 0]) and: [n not]) ifTrue: [^self fail: 'null object']. ^w u32: (v ifNil: [0])].
    t == #newId ifTrue: [(v isInteger and: [v > 0]) ifFalse: [^self fail: 'new_id must be positive']. ^w u32: v].
    t == #array ifTrue: [^w array: v].
    t == #fd ifTrue: [^self].
    ^self fail: 'unknown type'
  ]
  "the fd arguments of args, in order"
  WlCodec class >> fdsOf: aSpec args: anArray [
    | r |
    aSpec fdCount = 0 ifTrue: [^#()].
    r := OrderedCollection new.
    aSpec types doWithIndex: [:t :i | t == #fd ifTrue: [r add: (anArray at: i)]].
    ^r asArray
  ]
  "header of the message at start of aString, if 8 bytes are there: #(objectId opcode size), nil
   otherwise; a size under 8, not a multiple of 4 or over the maximum is an error"
  WlCodec class >> header: aString at: start [
    | id word size |
    aString size - start + 1 < 8 ifTrue: [^nil].
    id := self u32In: aString at: start. word := self u32In: aString at: start + 4.
    size := word bitShift: -16.
    (size < 8 or: [size \\ 4 ~= 0]) ifTrue: [^self fail: 'bad message size ' , size printString].
    size > self maxMessageBytes ifTrue: [^self fail: 'message larger than 4096 bytes'].
    ^{id. word bitAnd: 16rFFFF. size}
  ]
  "the little-endian word at index i of aString (4 bytes there)"
  WlCodec class >> u32In: aString at: i [
    "one primitive load when 4 bytes precede the word: they are shifted out (a large integer only
     for a word of 2^30 or more)"
    i > 4 ifTrue: [^(aString word64At: i - 4) bitShift: -32].
    ^(aString at: i) value + ((aString at: i + 1) value bitShift: 8) + ((aString at: i + 2) value bitShift: 16)
      + ((aString at: i + 3) value bitShift: 24)
  ]
  "the message of spec at start (its header already checked, size bytes present); fdBlock answers
   the next received descriptor or nil"
  WlCodec class >> decode: aString at: start size: size objectId: anId spec: aSpec fds: fdBlock [
    | r args types |
    r := WlReader on: aString from: start + 8 to: start + size - 1.
    types := aSpec types.
    args := Array new: types size.
    1 to: types size do: [:i | args at: i put: (self read: (types at: i) nullable: (aSpec nullable at: i) from: r fds: fdBlock)].
    r atEnd ifFalse: [^self fail: aSpec name , ' message longer than its arguments'].
    ^WlMessage object: anId spec: aSpec args: args
  ]
  WlCodec class >> read: t nullable: n from: r fds: fdBlock [
    | v |
    t == #int ifTrue: [^r i32].
    t == #uint ifTrue: [^r u32].
    t == #fixed ifTrue: [^r fixed].
    t == #string ifTrue: [v := r string. (v isNil and: [n not]) ifTrue: [^self fail: 'null string']. ^v].
    t == #object ifTrue: [v := r u32. (v = 0 and: [n not]) ifTrue: [^self fail: 'null object']. ^v].
    t == #newId ifTrue: [v := r u32. v = 0 ifTrue: [^self fail: 'null new_id']. ^v].
    t == #array ifTrue: [^r array].
    t == #fd ifTrue: [v := fdBlock value. v isNil ifTrue: [^self fail: 'missing file descriptor']. ^v].
    ^self fail: 'unknown type'
  ]
]

"One end of a Wayland connection (client or server side): the object map with interfaces and
 versions, id allocation, sending (requests from a client, events from a server) and decoding with
 every check a compositor makes before acting (unknown object, opcode, version, object argument of
 the wrong interface, new id out of range or in use, missing descriptor). The socket is optional:
 without one, sent messages go to an outbox and received bytes are fed (tests, fuzzing, the
 simulator)."
Object subclass: WlConnection [
  | socket side protocol objects nextId freeIds inbuf inpos outbox fdQueue recorder batch |
  "first id a server allocates"
  WlConnection class >> serverIdBase [ ^16rFF000000 ]
  "objects alive on one connection"
  WlConnection class >> maxObjects [ ^32768 ]
  WlConnection class >> client: aSocket [ ^self new setSocket: aSocket side: #client protocol: WlProtocol standard ]
  WlConnection class >> server: aSocket [ ^self new setSocket: aSocket side: #server protocol: WlProtocol standard ]
  WlConnection class >> side: aSymbol protocol: aProtocol [ ^self new setSocket: nil side: aSymbol protocol: aProtocol ]
  setSocket: aSocket side: aSymbol protocol: aProtocol [
    socket := aSocket. side := aSymbol. protocol := aProtocol.
    objects := Dictionary new.
    objects at: 1 put: {protocol at: 'wl_display'. 1}.
    nextId := side == #client ifTrue: [2] ifFalse: [WlConnection serverIdBase].
    freeIds := OrderedCollection new.
    inbuf := ''. inpos := 1.
    outbox := WriteStream on: (String new: 256).
    fdQueue := OrderedCollection new
  ]
  socket [ ^socket ]
  side [ ^side ]
  protocol [ ^protocol ]
  "messages this side sends, and receives"
  sentDirection [ ^side == #client ifTrue: [#requests] ifFalse: [#events] ]
  receivedDirection [ ^side == #client ifTrue: [#events] ifFalse: [#requests] ]
  protocolError: aText object: anId code: aCode [ ^WaylandProtocolError object: anId code: aCode text: 'wayland: ' , aText ]
  "--- objects"
  interfaceOf: anId [ ^(objects at: anId ifAbsent: [^nil]) first ]
  versionOf: anId [ ^(objects at: anId ifAbsent: [^nil]) at: 2 ]
  objectCount [ ^objects size ]
  isClientId: anId [ ^anId > 0 and: [anId < WlConnection serverIdBase] ]
  "an object of a typed new_id takes its parent's version, which may be higher than its own
   interface's (a wl_callback made by a wl_surface of version 6), as libwayland does; only bind
   checks the version against the interface (bound:as:version:)"
  register: anId as: anInterfaceName version: aVersion [
    | i |
    i := protocol at: anInterfaceName.
    (aVersion isInteger and: [aVersion between: 1 and: 16rFFFFFFFF]) ifFalse: [
      ^self protocolError: anInterfaceName , ' version ' , aVersion printString , ' unsupported' object: 1 code: 0].
    (objects includesKey: anId) ifTrue: [^self protocolError: 'id ' , anId printString , ' already in use' object: 1 code: 0].
    objects size >= WlConnection maxObjects ifTrue: [^self protocolError: 'too many objects' object: 1 code: 2].
    objects at: anId put: {i. aVersion}.
    ^anId
  ]
  "an object made by wl_registry.bind: its version must be one its interface has"
  bound: anId as: anInterfaceName version: aVersion [
    | i |
    i := protocol at: anInterfaceName.
    (aVersion isInteger and: [aVersion between: 1 and: i version]) ifFalse: [
      ^self protocolError: anInterfaceName , ' version ' , aVersion printString , ' unsupported' object: 1 code: 0].
    ^self register: anId as: anInterfaceName version: aVersion
  ]
  "a new id of this side for an object of anInterfaceName (ids freed by delete_id are reused first)"
  newId: anInterfaceName version: aVersion [ ^self newId: anInterfaceName version: aVersion bound: false ]
  newId: anInterfaceName version: aVersion bound: isBind [
    | id |
    (isBind and: [(aVersion isInteger and: [aVersion between: 1 and: (protocol at: anInterfaceName) version]) not]) ifTrue: [
      ^self protocolError: anInterfaceName , ' version ' , aVersion printString , ' unsupported' object: 1 code: 0].
    id := freeIds isEmpty ifTrue: [nextId := nextId + 1. nextId - 1] ifFalse: [freeIds removeFirst].
    ^self register: id as: anInterfaceName version: aVersion
  ]
  "the object is gone (destructor sent or received)"
  forget: anId [ objects removeKey: anId ifAbsent: [nil] ]
  "wl_display.delete_id received by a client: the id may be reused"
  released: anId [ self forget: anId. ((self isClientId: anId) and: [side == #client]) ifTrue: [freeIds add: anId] ]
  "--- sending"
  send: aName to: anId args: anArray [
    | spec bytes fds |
    spec := self specOf: aName on: anId.
    bytes := WlCodec encode: anId spec: spec args: anArray.
    fds := WlCodec fdsOf: spec args: anArray.
    self write: bytes fds: fds.
    ^bytes
  ]
  "a new object made by a request or event (typed new_id): its id, registered with the parent's version"
  send: aName to: anId new: anInterfaceName args: anArray [
    | k version id untyped |
    k := (1 to: anArray size) detect: [:i | (anArray at: i) == #new] ifNone: [^WaylandError new signal: 'wayland: #new expected'].
    "an untyped new id (wl_registry.bind) takes the version written just before it"
    untyped := k > 1 and: [((self specOf: aName on: anId) interfaces at: k) isNil].
    version := untyped ifTrue: [anArray at: k - 1] ifFalse: [self versionOf: anId].
    id := self newId: anInterfaceName version: version bound: untyped.
    self send: aName to: anId args: (anArray collect: [:a | a == #new ifTrue: [id] ifFalse: [a]]).
    ^id
  ]
  specOf: aName on: anId [
    | iface |
    iface := self interfaceOf: anId.
    iface isNil ifTrue: [^WaylandError new signal: 'wayland: no object ' , anId printString].
    ^iface message: aName in: self sentDirection ifAbsent: [WaylandError new signal: 'wayland: ' , iface name , ' has no ' , aName]
  ]
  write: bytes fds: fds [
    self record: (side == #client ifTrue: [$C] ifFalse: [$S]) bytes: bytes fds: fds.
    socket isNil ifTrue: [outbox nextPutAll: bytes. fdQueue addAll: fds. ^self].
    batch isNil ifFalse: [^batch add: {bytes. fds}].
    fds isEmpty ifTrue: [socket send: bytes] ifFalse: [socket send: bytes fds: fds]
  ]
  "messages are kept until flush (a compositor answers a burst of requests with one write; one
   system call costs about as much as encoding ten messages)"
  beBatching [ batch isNil ifTrue: [batch := OrderedCollection new] ]
  "sends what was kept: consecutive messages in one write, with their descriptors attached to its
   first byte (they reach the peer no later than their message), at most 28 per write"
  flush [
    | out fds |
    (batch isNil or: [batch isEmpty or: [socket isNil]]) ifTrue: [^self].
    out := WriteStream on: (String new: 1024). fds := OrderedCollection new.
    batch do: [:m |
      (fds size + (m at: 2) size > 28) ifTrue: [self sendNow: out contents fds: fds. out := WriteStream on: (String new: 1024). fds := OrderedCollection new].
      out nextPutAll: m first. fds addAll: (m at: 2)].
    batch := OrderedCollection new.
    self sendNow: out contents fds: fds
  ]
  sendNow: bytes fds: fds [
    bytes isEmpty ifTrue: [^self].
    fds isEmpty ifTrue: [socket send: bytes] ifFalse: [socket send: bytes fds: fds asArray]
  ]
  "bytes sent without a socket (and taken)"
  takeOutbox [ | r | r := outbox contents. outbox := WriteStream on: (String new: 256). ^r ]
  "descriptors sent without a socket (and taken)"
  takeOutboxFds [ | r | r := fdQueue asArray. fdQueue := OrderedCollection new. ^r ]
  "--- receiving"
  "bytes received (without a socket); fds: the descriptors that came with them"
  feed: aString fds: aCollection [
    inpos > 1 ifTrue: [inbuf := inbuf copyFrom: inpos to: inbuf size. inpos := 1].
    inbuf := inbuf , aString.
    fdQueue addAll: aCollection
  ]
  buffered [ ^inbuf size - inpos + 1 ]
  nextFd [
    socket isNil ifTrue: [^fdQueue isEmpty ifTrue: [nil] ifFalse: [fdQueue removeFirst]].
    ^socket nextFd
  ]
  "the next message if it is wholly received (nil otherwise); raises on a malformed one"
  nextBuffered [
    | h msg |
    h := WlCodec header: inbuf at: inpos.
    (h isNil or: [self buffered < (h at: 3)]) ifTrue: [^nil].
    msg := self decode: h.
    recorder isNil ifFalse: [
      self record: (side == #client ifTrue: [$S] ifFalse: [$C]) bytes: (inbuf copyFrom: inpos to: inpos + (h at: 3) - 1)
        fds: (WlCodec fdsOf: msg spec args: msg args)].
    inpos := inpos + (h at: 3).
    ^msg
  ]
  "the next message, waiting for its bytes on the socket; nil at the end of the stream"
  nextMessage [
    | h |
    [(h := WlCodec header: inbuf at: inpos) notNil and: [self buffered >= (h at: 3)]] whileFalse: [
      | more |
      socket isNil ifTrue: [^nil].
      more := socket receive: (h isNil ifTrue: [8 - self buffered] ifFalse: [(h at: 3) - self buffered]).
      more isEmpty ifTrue: [^nil].
      self feed: more fds: #()].
    ^self nextBuffered
  ]
  decode: h [
    | id op iface specs spec msg |
    id := h first. op := h at: 2.
    iface := self interfaceOf: id.
    iface isNil ifTrue: [^self protocolError: 'unknown object ' , id printString object: 1 code: 0].
    specs := iface messages: self receivedDirection.
    op < specs size ifFalse: [^self protocolError: iface name , ' has no opcode ' , op printString object: id code: 1].
    spec := specs at: op + 1.
    spec since > (self versionOf: id) ifTrue: [^self protocolError: spec name , ' needs version ' , spec since printString object: id code: 1].
    msg := WlCodec decode: inbuf at: inpos size: (h at: 3) objectId: id spec: spec fds: [self nextFd].
    self checkObjects: msg.
    ^msg
  ]
  "object arguments exist and have the expected interface; new ids are fresh, on the sender's side,
   and registered (typed: the parent's version; untyped: the interface and version just before)"
  checkObjects: aMessage [
    | spec types |
    spec := aMessage spec. types := spec types.
    1 to: types size do: [:i | | v t want |
      t := types at: i. v := aMessage arg: i. want := spec interfaces at: i.
      (t == #object and: [v ~= 0]) ifTrue: [
        (self interfaceOf: v) isNil ifTrue: [^self protocolError: 'unknown object ' , v printString object: aMessage objectId code: 0].
        (want notNil and: [(self interfaceOf: v) name ~= want]) ifTrue: [
          ^self protocolError: 'object ' , v printString , ' is not a ' , want object: aMessage objectId code: 0]].
      t == #newId ifTrue: [
        (self isClientId: v) = (side == #server) ifFalse: [^self protocolError: 'new id ' , v printString , ' out of range' object: aMessage objectId code: 0].
        want notNil
          ifTrue: [self register: v as: want version: (self versionOf: aMessage objectId)]
          ifFalse: [
            i < 3 ifTrue: [^self protocolError: 'untyped new id without its interface' object: aMessage objectId code: 0].
            (protocol at: (aMessage arg: i - 2) ifAbsent: [nil]) isNil ifTrue: [
              ^self protocolError: 'unknown interface ' , (aMessage arg: i - 2) printString object: aMessage objectId code: 0].
            self bound: v as: (aMessage arg: i - 2) version: (aMessage arg: i - 1)]]]
  ]
  "--- transcripts (88-waylandsim.st): every message sent and received, as WlTranscript frames"
  recordTo: aStream [ recorder := aStream. aStream nextPutAll: WlTranscript magic ]
  record: kind bytes: aString fds: fds [
    recorder isNil ifTrue: [^self].
    recorder nextPutAll: (WlTranscript frame: kind bytes: aString fdSizes: (fds collect: [:d | WlTranscript sizeOf: d]))
  ]
  close [ socket isNil ifFalse: [socket close] ]
]

"Generator of the interface tables from the protocol XML (tests/wayland/protocols/*.xml, upstream
 files with their MIT licence). Run by tests/wayland/generate.st; tests/sunit/wlproto.st checks that
 st/kernel/88-waylandprotocols.st is what it writes."
Object subclass: WlProtocolGenerator [
  WlProtocolGenerator class >> files [ ^#('wayland.xml' 'xdg-shell.xml' 'xdg-decoration-unstable-v1.xml') ]
  "the text of 88-waylandprotocols.st from the texts of the XML files, in the order of files"
  WlProtocolGenerator class >> sourceFor: xmlTexts [
    | out protos |
    protos := xmlTexts collect: [:t | WlXmlReader parse: t].
    out := WriteStream on: (String new: 65536).
    out nextPutAll: '"Wayland protocol tables (epic #616), generated by WlProtocolGenerator from tests/wayland/protocols/*.xml
 (wayland 1.23.1, wayland-protocols 1.38; MIT licence, see the XML files). Do not edit: regenerate with
 st tests/wayland/generate.st. Interface: #(name version requests events enums); message: #(name
 signature interfaces since destructor), signature letters i u f s o n a h (? before: nullable), an
 untyped new_id written s u n; enum: #(name #(#(entry value) ...))."
Object subclass: WlProtocols [
  "protocols and the names of their interfaces"
  WlProtocols class >> protocols [ ^#('.
    protos do: [:p |
      out nextPutAll: '#('; print: (p at: 'name'); nextPutAll: ' #('.
      (p elements: 'interface') do: [:i | out print: (i at: 'name')] separatedBy: [out space].
      out nextPutAll: '))'] separatedBy: [out space].
    out nextPutAll: ') ]
  WlProtocols class >> interfaceSelectors [ ^#('.
    (protos inject: OrderedCollection new into: [:acc :p | acc addAll: (p elements: 'interface'); yourself])
      do: [:i | out nextPutAll: (self selectorFor: (i at: 'name'))] separatedBy: [out space].
    out nextPutAll: ') ]
'.
    protos do: [:p | (p elements: 'interface') do: [:i | self interface: i on: out]].
    out nextPutAll: ']

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Object"
'.
    ^out contents
  ]
  "wl_display -> ifaceWlDisplay"
  WlProtocolGenerator class >> selectorFor: aName [
    | out up |
    out := WriteStream on: (String new: aName size + 5).
    out nextPutAll: 'iface'.
    up := true.
    aName do: [:c | c = $_ ifTrue: [up := true] ifFalse: [out nextPut: (up ifTrue: [c asUppercase] ifFalse: [c]). up := false]].
    ^out contents
  ]
  WlProtocolGenerator class >> number: aString [
    | s |
    aString isNil ifTrue: [^WaylandError new signal: 'wayland xml: missing value'].
    s := aString trimSeparators.
    ^(s startsWith: '0x')
      ifTrue: [Integer readFrom: (s copyFrom: 3 to: s size) radix: 16]
      ifFalse: [Integer readFrom: s radix: 10]
  ]
  WlProtocolGenerator class >> interface: i on: out [
    out nextPutAll: '  WlProtocols class >> '; nextPutAll: (self selectorFor: (i at: 'name')); nextPutAll: ' [ ^#('.
    out print: (i at: 'name'); space; print: (self number: (i at: 'version')).
    out nextPutAll: '
    #('.
    (i elements: 'request') do: [:m | self message: m on: out] separatedBy: [out nextPutAll: '
      '].
    out nextPutAll: ')
    #('.
    (i elements: 'event') do: [:m | self message: m on: out] separatedBy: [out nextPutAll: '
      '].
    out nextPutAll: ')
    #('.
    (i elements: 'enum') do: [:e |
      out nextPutAll: '#('; print: (e at: 'name'); nextPutAll: ' #('.
      (e elements: 'entry') do: [:x | out nextPutAll: '#('; print: (x at: 'name'); space; print: (self number: (x at: 'value')); nextPut: $)]
        separatedBy: [out space].
      out nextPutAll: '))'] separatedBy: [out nextPutAll: '
      '].
    out nextPutAll: ')) ]
'
  ]
  WlProtocolGenerator class >> message: m on: out [
    | sig ifaces |
    sig := WriteStream on: (String new: 16).
    ifaces := OrderedCollection new.
    (m elements: 'arg') do: [:a | | t |
      t := a at: 'type'.
      (t = 'new_id' and: [(a at: 'interface') isNil])
        ifTrue: [sig nextPutAll: 'sun'. ifaces add: ''; add: ''; add: '']
        ifFalse: [
          (a at: 'allow-null') = 'true' ifTrue: [sig nextPut: $?].
          sig nextPut: (self letterFor: t).
          ifaces add: ((a at: 'interface') ifNil: [''])]].
    out nextPutAll: '#('; print: (m at: 'name'); space; print: sig contents; nextPutAll: ' #('.
    ifaces do: [:s | out print: s] separatedBy: [out space].
    out nextPutAll: ') '; print: ((m at: 'since') ifNil: [1] ifNotNil: [:s | self number: s]); space;
      print: ((m at: 'type') = 'destructor' ifTrue: [1] ifFalse: [0]); nextPut: $)
  ]
  WlProtocolGenerator class >> letterFor: aType [
    aType = 'int' ifTrue: [^$i]. aType = 'uint' ifTrue: [^$u]. aType = 'fixed' ifTrue: [^$f].
    aType = 'string' ifTrue: [^$s]. aType = 'object' ifTrue: [^$o]. aType = 'new_id' ifTrue: [^$n].
    aType = 'array' ifTrue: [^$a]. aType = 'fd' ifTrue: [^$h].
    ^WaylandError new signal: 'wayland xml: unknown type ' , aType printString
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Dictionary Error Integer Object OrderedCollection String WlProtocols WlTranscript WriteStream"
