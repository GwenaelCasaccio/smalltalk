"The clipboard of the Wayland compositor (epic #616, step 12; docs/wayland.md): wl_data_device
 selections between clients, bridged with the desktop's clipboard (88-clipboard.st).

 One selection for the whole session: a client's wl_data_source (set by the client that has the
 keyboard focus) or text copied in the image (WlClipboard>>copy:). The focused client alone sees it:
 a wl_data_offer with its MIME types, sent again when the selection changes and to each client that
 gets the focus. A paste is a pipe: the receiving client gives its write end with wl_data_offer.receive,
 which goes to the source client as wl_data_source.send (the bytes never pass through the
 compositor), or, for text of the image, is written by a process of the compositor, bounded in time.
 The image reads a client's selection the same way, through a pipe of its own (op FD pipe), bounded
 in size and time. Drag and drop is not offered (a drag is cancelled at once)."

"The session's selection and its bridge with the image (WlServer>>clipboard)"
Object subclass: WlClipboard [
  | server source text serial |
  "MIME types of text, in the order a paste prefers them"
  WlClipboard class >> textTypes [ ^#('text/plain;charset=utf-8' 'UTF8_STRING' 'text/plain' 'TEXT' 'STRING') ]
  "a paste reads at most this many bytes (and at most pasteTimeout ms: SystemClipboard)"
  WlClipboard class >> maxPasteBytes [ ^4194304 ]
  "a client is given text of the image for at most this long"
  WlClipboard class >> writeMs [ ^5000 ]
  "MIME types a source may offer, and their length"
  WlClipboard class >> maxTypes [ ^64 ]
  WlClipboard class >> maxTypeBytes [ ^256 ]
  WlClipboard class >> server: aServer [ ^self basicNew setServer: aServer ]
  setServer: aServer [ server := aServer. serial := 0 ]
  "the selection: a WlDataSourceRes, or nil (then text of the image, or nothing)"
  source [ ^source ]
  text [ ^text ]
  "changes counted (an offer of an older selection receives nothing)"
  serial [ ^serial ]
  types [ source notNil ifTrue: [^source mimeTypes asArray]. text notNil ifTrue: [^WlClipboard textTypes]. ^#() ]
  isEmpty [ ^source isNil and: [text isNil] ]
  "--- under the server's lock"
  "a client's source (or nil: cleared) set through aDevice; only the focused client may"
  set: aSource by: aClient [
    | focus |
    focus := server seat keyFocus.
    (focus isNil or: [focus client ~~ aClient]) ifTrue: [aSource isNil ifFalse: [aSource send: 'cancelled' args: #()]. ^self].
    aSource == source ifTrue: [^self].
    self replaceBy: aSource text: nil
  ]
  replaceBy: aSource text: aString [
    | old |
    old := source.
    source := aSource. text := aString. serial := serial + 1.
    aSource isNil ifFalse: [aSource used].
    (old notNil and: [old ~~ aSource]) ifTrue: [old send: 'cancelled' args: #(). old client flush].
    self offerToFocus
  ]
  "the source went (destroyed, or its client)"
  sourceGone: aSource [ aSource == source ifTrue: [source := nil. text := nil. serial := serial + 1. self offerToFocus] ]
  "the selection to every data device of the focused client"
  offerToFocus [ server seat keyFocus ifNotNil: [:s | self offerTo: s client] ]
  offerTo: aClient [
    aClient isAlive ifFalse: [^self].
    (aClient resources select: [:r | r isKindOf: WlDataDeviceRes]) do: [:d | self offerOn: d].
    aClient flush
  ]
  offerOn: aDevice [
    | id |
    self isEmpty ifTrue: [^aDevice send: 'selection' args: #(0)].
    id := aDevice client connection send: 'data_offer' to: aDevice id new: 'wl_data_offer' args: #(#new).
    aDevice client add: ((WlDataOfferRes client: aDevice client id: id) clipboard: self serial: serial).
    self types do: [:t | aDevice client send: 'offer' to: id args: {t}].
    aDevice send: 'selection' args: {id}
  ]
  "a receive on an offer of this selection: the write end of the client's pipe, taken (closed here)"
  receive: aType fd: aDescriptor serial: n [
    n = serial ifFalse: [^aDescriptor close].
    source notNil ifTrue: [
      (source mimeTypes includes: aType) ifTrue: [source send: 'send' args: {aType. aDescriptor}. source client flush].
      ^aDescriptor close].
    (text notNil and: [WlClipboard textTypes includes: aType]) ifFalse: [^aDescriptor close].
    self write: text to: aDescriptor
  ]
  "text of the image given to a client by a process of its own, never under the lock"
  write: bytes to: aDescriptor [
    [ | at end |
      at := 1. end := Delay millisecondClock + WlClipboard writeMs.
      [[at <= bytes size and: [Delay millisecondClock < end]] whileTrue: [ | n |
        n := aDescriptor writeSome: (bytes copyFrom: at to: (at + 4095 min: bytes size)).
        n = 0 ifTrue: [(Delay forMilliseconds: 2) wait] ifFalse: [at := at + n]]]
        on: DescriptorError do: [:e | e return: nil].
      aDescriptor close] forkAt: Processor userBackgroundPriority
  ]
  "--- the image's side (SystemClipboard backend: SystemClipboard backend: aClipboard)"
  "text copied in the image becomes the selection"
  copy: aString [ server lock critical: [self replaceBy: nil text: aString. server flushAll]. ^self ]
  "a copy is taken at once (SystemClipboard waits on what copy: answers)"
  wait: ms [ ^true ]
  "the selection as text (nil: none, not text, too long or too slow)"
  paste: ms [
    | p |
    p := server lock critical: [self openPaste].
    p == #none ifTrue: [^nil].
    p isString ifTrue: [^p].
    ^self read: p ms: ms
  ]
  "under the lock: the text of the image, #none, or the read end of a pipe the source writes"
  openPaste [
    | type p |
    source isNil ifTrue: [^text ifNil: [#none]].
    type := WlClipboard textTypes detect: [:t | source mimeTypes includes: t] ifNone: [^#none].
    p := [Descriptor pipe] on: DescriptorError do: [:e | e return: nil].
    p isNil ifTrue: [^#none].
    source send: 'send' args: {type. p last}.
    source client flush.
    p last close.
    ^p first
  ]
  "what a source writes into aDescriptor until it closes it: text, or nil"
  read: aDescriptor ms: ms [
    | out end n |
    out := WriteStream on: (String new: 256). n := 0.
    end := Delay millisecondClock + ms.
    ^[[[ | chunk |
        chunk := aDescriptor readSome: 65536.
        chunk isNil
          ifTrue: [Delay millisecondClock >= end ifTrue: [^nil]. (Delay forMilliseconds: 2) wait]
          ifFalse: [
            chunk isEmpty ifTrue: [ | t |
              t := out contents.
              ^((t includes: (Character value: 0)) or: [t isValidUtf8 not]) ifTrue: [nil] ifFalse: [t]].
            out nextPutAll: chunk.
            n := n + chunk size.
            n > WlClipboard maxPasteBytes ifTrue: [^nil]]] repeat]
      on: DescriptorError do: [:e | e return: nil]]
      ensure: [aDescriptor close]
  ]
  printOn: aStream [ aStream nextPutAll: 'WlClipboard('; print: self types size; nextPutAll: ' types)' ]
]

WlResource subclass: WlDataDeviceManagerRes [
  createDataSource: m [ client add: (WlDataSourceRes client: client id: (m arg: 1)) ]
  getDataDevice: m [
    | d focus |
    d := client add: (WlDataDeviceRes client: client id: (m arg: 1)).
    focus := self server seat keyFocus.
    (focus notNil and: [focus client == client]) ifTrue: [self server clipboard offerOn: d]
  ]
]

WlResource subclass: WlDataSourceRes [
  | mimeTypes actions used |
  mimeTypes [ ^mimeTypes ifNil: [mimeTypes := OrderedCollection new] ]
  offer: m [
    used == true ifTrue: [^self].
    (m arg: 1) size > WlClipboard maxTypeBytes ifTrue: [^self fail: 1 text: 'MIME type too long'].
    self mimeTypes size >= WlClipboard maxTypes ifTrue: [^self fail: 1 text: 'too many MIME types'].
    (self mimeTypes includes: (m arg: 1)) ifFalse: [self mimeTypes add: (m arg: 1)]
  ]
  setActions: m [ ((m arg: 1) bitAnd: 7) = (m arg: 1) ifFalse: [^self fail: 0 text: 'invalid action mask']. actions := m arg: 1 ]
  "set as a selection: its types are fixed from then on"
  used [ used := true ]
  isUsed [ ^used == true ]
  destroyed [ self server clipboard sourceGone: self ]
]

WlResource subclass: WlDataDeviceRes [
  "no drag and drop: the source is cancelled at once"
  startDrag: m [ (client at: (m arg: 1) kind: WlDataSourceRes) ifNotNil: [:src | src send: 'cancelled' args: #()] ]
  setSelection: m [
    | src |
    src := (m arg: 1) = 0 ifTrue: [nil] ifFalse: [client at: (m arg: 1) kind: WlDataSourceRes].
    ((m arg: 1) ~= 0 and: [src isNil]) ifTrue: [^self fail: 1 text: 'not a data source'].
    (src notNil and: [src isUsed and: [self server clipboard source ~~ src]]) ifTrue: [^self fail: 1 text: 'the source was already used'].
    self server clipboard set: src by: client
  ]
]

WlResource subclass: WlDataOfferRes [
  | clipboard serial |
  clipboard: aClipboard serial: n [ clipboard := aClipboard. serial := n ]
  accept: m [ ]
  receive: m [ clipboard receive: (m arg: 1) fd: (m arg: 2) serial: serial ]
  finish: m [ ]
  setActions: m [ ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Character Delay Descriptor DescriptorError Object OrderedCollection Processor String WlResource WriteStream"
