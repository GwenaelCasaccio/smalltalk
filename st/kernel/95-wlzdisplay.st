"The display helper's protocol played over Wayland (epic #616, step 12; docs/wayland.md): the
 Monolithe desktop as a Wayland client, without st-display, as X11Display (95-wmdisplay.st) does
 over X. WlDisplay is a DisplaySimulator (it keeps the screen image, so its checksums are the
 helper's) that also writes every damaged rectangle into a shared-memory buffer of an xdg_toplevel
 and turns the window's pointer and keyboard events into the helper's events:

   d := WlDisplay connectTo: path appId: 'st-monolithe'.
   s := DisplaySession on: d sessionTransport.        then as with the helper (NativeCellDevice)

 It works with any compositor (GNOME's, or ours). On ours, the app id the compositor gives
 (WlServer>>desktopAppId) makes the window the session's desktop: under every window, the size of
 the output, without a frame, and its menu bar and Dock taken off the work area (WlShell>>strut:).
 It announces protocol version 1 like X11Display: no lifted windows, no pointer shapes, no system
 windows. Keys arrive as xkb keysym names (the compositor's keymap, parsed with WlHostKeymap) and
 become the helper's key names through X11Display's bounded table; unknown ones are dropped."
DisplaySimulator subclass: WlDisplay [
  | socket conn registry globals ids memory memorySize buffer busy pending configured closed sessionEnd
    keymap mods lockOn pressed px py size title appId mutex |
  WlDisplay class >> connectTo: aPath appId: anAppId [
    | pair s |
    pair := RpcMemoryTransport pair.
    s := self basicNew setTransport: pair last version: 1.
    s setPath: aPath appId: anAppId sessionEnd: pair first.
    [s loop] fork.
    ^s
  ]
  "largest side of the window"
  WlDisplay class >> maxSide [ ^8192 ]
  setPath: aPath appId: anAppId sessionEnd: t [
    sessionEnd := t. appId := anAppId. mutex := Semaphore forMutualExclusion.
    globals := OrderedCollection new. ids := Dictionary new. pending := OrderedCollection new.
    busy := false. closed := false. configured := false. mods := 0. lockOn := false. pressed := Set new. px := 0. py := 0.
    socket := Socket connectToUnix: aPath.
    socket waitConnectedMs: 5000.
    conn := WlConnection client: socket.
    registry := conn send: 'get_registry' to: 1 new: 'wl_registry' args: #(#new).
    self roundtrip.
    #('wl_compositor' 'wl_shm' 'xdg_wm_base') do: [:n | (self global: n) isNil ifTrue: [self close. ^WaylandError new signal: 'wayland: the compositor has no ' , n]].
    self bind: 'wl_compositor'; bind: 'wl_shm'; bind: 'xdg_wm_base'.
    (self global: 'wl_seat') isNil ifFalse: [self bind: 'wl_seat'].
    self roundtrip
  ]
  "the end to give DisplaySession on:"
  sessionTransport [ ^sessionEnd ]
  isClosed [ ^closed ]
  "the compositor's keymap as parsed (nil: none yet)"
  keymap [ ^keymap ]
  surfaceId [ ^ids at: #surface ifAbsent: [nil] ]
  global: aName [ ^globals detect: [:g | (g at: 2) = aName] ifNone: [nil] ]
  bind: aName [
    | g |
    g := self global: aName.
    ids at: aName put: (conn send: 'bind' to: registry new: aName args: {g first. aName. (g at: 3) min: (conn protocol at: aName) version. #new})
  ]
  at: aName [ ^ids at: aName ifAbsent: [nil] ]
  loop [ [super loop] ensure: [self close] ]
  serve: msg [
    | k |
    k := msg first.
    k == #hello ifTrue: [^self reply: {#hello. version. 'Wayland'}].
    k == #open ifTrue: [^self openTitle: (msg at: 2) width: (msg at: 3) height: (msg at: 4)].
    k == #title ifTrue: [^(self at: #toplevel) isNil ifFalse: [self title: (msg at: 2)]].
    "version 1: no system windows"
    k == #openWindow ifTrue: [^self].
    k == #sync ifTrue: [mutex critical: [self flushNow]. ^self reply: {#synced. msg at: 2}].
    super serve: msg.
    image isNil ifTrue: [^self].
    (k == #damage or: [k == #scroll]) ifTrue: [mutex critical: [self damaged: (Rect x: (msg at: 2) y: (msg at: 3) width: (msg at: 4) height: (msg at: 5))]]
  ]
  "--- the window"
  openTitle: aString width: w0 height: h0 [
    | s xs tl |
    (self at: #toplevel) isNil ifFalse: [^self reply: {#size. image width. image height. 1}].
    size := {(w0 max: 1) min: WlDisplay maxSide. (h0 max: 1) min: WlDisplay maxSide}.
    s := conn send: 'create_surface' to: (self at: 'wl_compositor') new: 'wl_surface' args: #(#new).
    xs := conn send: 'get_xdg_surface' to: (self at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. s}.
    tl := conn send: 'get_toplevel' to: xs new: 'xdg_toplevel' args: #(#new).
    ids at: #surface put: s; at: #xdgSurface put: xs; at: #toplevel put: tl.
    self title: aString.
    conn send: 'set_app_id' to: tl args: {appId}.
    conn send: 'commit' to: s args: #().
    "the first configure gives the size (0 x 0: ours)"
    [configured or: [closed]] whileFalse: [self dispatchOne].
    closed ifTrue: [^self reply: #(#close)].
    self makeImage.
    self reply: {#size. image width. image height. 1}.
    [self eventLoop] fork
  ]
  title: aString [
    title := aString isString ifTrue: [aString copyFrom: 1 to: (aString size min: 400)] ifFalse: [''].
    [conn send: 'set_title' to: (self at: #toplevel) args: {title}. conn flush] on: Error do: [:e | e return: nil]
  ]
  "an image of the configured size (the old pixels kept), its buffer"
  makeImage [
    | f bytes pool |
    f := Form width: size first height: (size at: 2).
    image isNil ifFalse: [f draw: image atX: 0 y: 0].
    image := f.
    bytes := image width * image height * 4.
    buffer isNil ifFalse: [conn send: 'destroy' to: buffer args: #(). conn forget: buffer].
    memory isNil ifFalse: [memory close].
    memory := Descriptor sharedMemory: bytes. memorySize := bytes.
    pool := conn send: 'create_pool' to: (self at: 'wl_shm') new: 'wl_shm_pool' args: {#new. memory. bytes}.
    buffer := conn send: 'create_buffer' to: pool new: 'wl_buffer' args: {#new. 0. image width. image height. image width * 4. 1}.
    conn send: 'destroy' to: pool args: #(). conn forget: pool.
    busy := false.
    pending := OrderedCollection with: image bounds
  ]
  damaged: aRect [ pending add: (aRect intersect: image bounds). busy ifFalse: [self flushNow] ]
  "the damaged rectangles written and committed (once the compositor released the buffer); under the mutex
   (the session's process and the event process both call it)"
  flushNow [
    | rs s |
    (closed or: [busy or: [pending isEmpty or: [buffer isNil]]]) ifTrue: [^[conn flush] on: Error do: [:e | e return: nil]].
    rs := pending reject: [:r | r isEmpty].
    pending := OrderedCollection new.
    s := self at: #surface.
    [rs do: [:r | self write: r].
     conn send: 'attach' to: s args: {buffer. 0. 0}.
     rs do: [:r | conn send: 'damage_buffer' to: s args: {r left. r top. r width. r height}].
     conn send: 'commit' to: s args: #().
     busy := true.
     conn flush] on: Error do: [:e | self close. e return: nil]
  ]
  write: r [
    | fs bits |
    fs := image width * 4. bits := image bits.
    (r left = 0 and: [r width = image width]) ifTrue: [^memory write: (bits copyFrom: r top * fs + 1 to: r bottom * fs) at: r top * fs].
    r top to: r bottom - 1 do: [:y | | o |
      o := y * fs + (r left * 4).
      memory write: (bits copyFrom: o + 1 to: o + (r width * 4)) at: o]
  ]
  "--- the compositor's events -> the helper's events"
  roundtrip [
    | cb |
    cb := conn send: 'sync' to: 1 new: 'wl_callback' args: #(#new).
    [ | m |
      m := conn nextMessage.
      m isNil ifTrue: [closed := true. ^self].
      (m objectId = cb and: [m name = 'done']) ifTrue: [^self].
      self handle: m] repeat
  ]
  dispatchOne [
    | m |
    m := [conn nextMessage] on: Error do: [:e | e return: nil].
    m isNil ifTrue: [^self close].
    [self handle: m] on: WaylandError do: [:e | e return: nil]
  ]
  eventLoop [
    [closed] whileFalse: [self dispatchOne].
    [self reply: #(#close)] on: Error do: [:e | e return: nil]
  ]
  handle: m [
    | iface n |
    iface := (conn interfaceOf: m objectId) ifNil: [^self].
    iface := iface name. n := m name.
    iface = 'wl_display' ifTrue: [
      n = 'error' ifTrue: [^self close].
      n = 'delete_id' ifTrue: [conn released: (m arg: 1)].
      ^self].
    iface = 'wl_registry' ifTrue: [n = 'global' ifTrue: [globals size < 256 ifTrue: [globals add: m args]]. ^self].
    (iface = 'xdg_wm_base' and: [n = 'ping']) ifTrue: [^conn send: 'pong' to: m objectId args: {m arg: 1}].
    (iface = 'xdg_toplevel' and: [n = 'configure']) ifTrue: [
      ((m arg: 1) > 0 and: [(m arg: 2) > 0]) ifTrue: [size := {(m arg: 1) min: WlDisplay maxSide. (m arg: 2) min: WlDisplay maxSide}].
      ^self].
    (iface = 'xdg_surface' and: [n = 'configure']) ifTrue: [
      conn send: 'ack_configure' to: m objectId args: {m arg: 1}.
      configured ifFalse: [configured := true. ^self].
      ^mutex critical: [
        (image notNil and: [size first ~= image width or: [(size at: 2) ~= image height]]) ifTrue: [
          self makeImage. self reply: {#size. image width. image height. 1}].
        self flushNow]].
    (iface = 'xdg_toplevel' and: [n = 'close']) ifTrue: [^self reply: #(#close)].
    (iface = 'wl_buffer' and: [m objectId = buffer]) ifTrue: [^mutex critical: [busy := false. self flushNow]].
    (iface = 'wl_seat' and: [n = 'capabilities']) ifTrue: [
      (((m arg: 1) bitAnd: 1) > 0 and: [(self at: 'wl_pointer') isNil]) ifTrue: [ids at: 'wl_pointer' put: (conn send: 'get_pointer' to: m objectId new: 'wl_pointer' args: #(#new))].
      (((m arg: 1) bitAnd: 2) > 0 and: [(self at: 'wl_keyboard') isNil]) ifTrue: [ids at: 'wl_keyboard' put: (conn send: 'get_keyboard' to: m objectId new: 'wl_keyboard' args: #(#new))].
      ^self].
    "the keymap and modifiers may come before the window"
    (iface = 'wl_keyboard' and: [n = 'keymap' or: [n = 'modifiers']]) ifTrue: [^self keyboard: m].
    image isNil ifTrue: [^self].
    iface = 'wl_pointer' ifTrue: [^self pointer: m].
    iface = 'wl_keyboard' ifTrue: [^self keyboard: m]
  ]
  "the helper's modifiers (1 Shift, 2 Ctrl, 4 Alt, 8 Super) from xkb's (1 Shift, 4 Control, 8 Mod1, 64 Mod4)"
  helperMods [ ^(mods bitAnd: 1) + ((mods bitAnd: 4) // 2) + ((mods bitAnd: 8) // 2) + ((mods bitAnd: 64) // 8) ]
  pointer: m [
    | n |
    n := m name.
    (n = 'enter' or: [n = 'motion']) ifTrue: [
      n = 'enter' ifTrue: [px := (m arg: 3) rounded. py := (m arg: 4) rounded] ifFalse: [px := (m arg: 2) rounded. py := (m arg: 3) rounded].
      ^self reply: {#mouse. #move. px. py. 0. self helperMods}].
    n = 'button' ifTrue: [ | b |
      b := (m arg: 3) = 16r111 ifTrue: [3] ifFalse: [(m arg: 3) = 16r112 ifTrue: [2] ifFalse: [1]].
      ^self reply: {#mouse. (m arg: 4) = 1 ifTrue: [#down] ifFalse: [#up]. px. py. b. self helperMods}].
    n = 'axis' ifTrue: [ | v d |
      v := m arg: 3.
      d := v > 0 ifTrue: [100] ifFalse: [v < 0 ifTrue: [-100] ifFalse: [0]].
      ^(m arg: 2) = 0
        ifTrue: [self reply: {#wheel. 0. d. px. py. self helperMods}]
        ifFalse: [self reply: {#wheel. d. 0. px. py. self helperMods}]]
  ]
  keyboard: m [
    | n |
    n := m name.
    n = 'keymap' ifTrue: [ | fd |
      fd := m arg: 2.
      [(m arg: 1) = 1 ifTrue: [keymap := WlHostKeymap fromText: (fd read: ((m arg: 3) min: WlHostKeymap maxText) at: 0)]]
        ensure: [fd close].
      ^self].
    n = 'modifiers' ifTrue: [mods := (m arg: 2) bitOr: (m arg: 3). lockOn := ((m arg: 4) bitAnd: 2) > 0. ^self].
    n = 'enter' ifTrue: [^self reply: #(#focus true)].
    n = 'leave' ifTrue: [pressed copy do: [:code | self key: code pressed: false]. ^self reply: #(#focus false)].
    n = 'key' ifTrue: [^self key: (m arg: 3) + 8 pressed: (m arg: 4) = 1]
  ]
  key: code pressed: down [
    | sym k |
    keymap isNil ifTrue: [^self].
    down ifTrue: [pressed size < 64 ifTrue: [pressed add: code]] ifFalse: [(pressed includes: code) ifFalse: [^self]. pressed remove: code].
    sym := keymap keysymOf: code shift: (mods bitAnd: 1) > 0 altGr: (mods bitAnd: 128) > 0 lock: lockOn.
    k := WlDisplay keyOf: sym.
    k isNil ifTrue: [^self].
    self reply: {#key. k first. k last. self helperMods. down}
  ]
  "{name. code point} of an xkb keysym name as the helper names it (nil: unknown): one character,
   the helper's named keys, Latin-1 names, Unnnn"
  WlDisplay class >> keyOf: aName [
    | cp |
    (aName isString and: [aName notEmpty and: [aName size <= 40]]) ifFalse: [^nil].
    aName utf8Size = 1 ifTrue: [cp := aName codePoints first. ^(cp < 32 or: [cp between: 127 and: 159]) ifTrue: [nil] ifFalse: [{aName. cp}]].
    (self aliases at: aName ifAbsent: [nil]) ifNotNil: [:a | ^{a. 0}].
    (X11Display keyNames includes: aName) ifTrue: [^{aName. 0}].
    cp := self latin1 at: aName ifAbsent: [nil].
    (cp isNil and: [aName first = $U and: [aName size between: 5 and: 7]]) ifTrue: [
      cp := [Integer readFrom: (aName copyFrom: 2 to: aName size) radix: 16] on: Error do: [:e | e return: nil]].
    (cp isNil or: [(cp between: 32 and: 16r10FFFF) not or: [(cp between: 127 and: 159) or: [cp between: 16rD800 and: 16rDFFF]]]) ifTrue: [^nil].
    ^{String fromCodePoints: {cp}. cp}
  ]
  WlDisplay class >> aliases [ ^Dictionary new at: 'Prior' put: 'Page_Up'; at: 'Next' put: 'Page_Down'; at: 'KP_Prior' put: 'Page_Up'; at: 'KP_Next' put: 'Page_Down'; yourself ]
  "xkb names of the Latin-1 keysyms (their value is the code point) and the euro sign"
  WlDisplay class >> latin1 [
    | d names |
    d := Dictionary new.
    names := #('space' 'exclam' 'quotedbl' 'numbersign' 'dollar' 'percent' 'ampersand' 'apostrophe' 'parenleft' 'parenright'
      'asterisk' 'plus' 'comma' 'minus' 'period' 'slash').
    names doWithIndex: [:n :i | d at: n put: 31 + i].
    #('colon' 'semicolon' 'less' 'equal' 'greater' 'question' 'at') doWithIndex: [:n :i | d at: n put: 57 + i].
    #('bracketleft' 'backslash' 'bracketright' 'asciicircum' 'underscore' 'grave') doWithIndex: [:n :i | d at: n put: 90 + i].
    #('braceleft' 'bar' 'braceright' 'asciitilde') doWithIndex: [:n :i | d at: n put: 122 + i].
    names := #('nobreakspace' 'exclamdown' 'cent' 'sterling' 'currency' 'yen' 'brokenbar' 'section' 'diaeresis' 'copyright'
      'ordfeminine' 'guillemetleft' 'notsign' 'hyphen' 'registered' 'macron' 'degree' 'plusminus' 'twosuperior' 'threesuperior'
      'acute' 'mu' 'paragraph' 'periodcentered' 'cedilla' 'onesuperior' 'ordmasculine' 'guillemetright' 'onequarter' 'onehalf'
      'threequarters' 'questiondown' 'Agrave' 'Aacute' 'Acircumflex' 'Atilde' 'Adiaeresis' 'Aring' 'AE' 'Ccedilla'
      'Egrave' 'Eacute' 'Ecircumflex' 'Ediaeresis' 'Igrave' 'Iacute' 'Icircumflex' 'Idiaeresis' 'ETH' 'Ntilde'
      'Ograve' 'Oacute' 'Ocircumflex' 'Otilde' 'Odiaeresis' 'multiply' 'Oslash' 'Ugrave' 'Uacute' 'Ucircumflex'
      'Udiaeresis' 'Yacute' 'THORN' 'ssharp' 'agrave' 'aacute' 'acircumflex' 'atilde' 'adiaeresis' 'aring'
      'ae' 'ccedilla' 'egrave' 'eacute' 'ecircumflex' 'ediaeresis' 'igrave' 'iacute' 'icircumflex' 'idiaeresis'
      'eth' 'ntilde' 'ograve' 'oacute' 'ocircumflex' 'otilde' 'odiaeresis' 'division' 'oslash' 'ugrave'
      'uacute' 'ucircumflex' 'udiaeresis' 'yacute' 'thorn' 'ydiaeresis').
    names doWithIndex: [:n :i | d at: n put: 159 + i].
    #(#('guillemotleft' 171) #('guillemotright' 187) #('masculine' 186) #('Eth' 208) #('Ooblique' 216) #('Thorn' 222) #('ooblique' 248) #('EuroSign' 8364))
      do: [:p | d at: p first put: p last].
    ^d
  ]
  close [
    closed ifTrue: [^self].
    closed := true.
    [conn close] on: Error do: [:e | e return: nil].
    memory isNil ifFalse: [[memory close] on: Error do: [:e | e return: nil]]
  ]
]

"--- the desktop as a Wayland client"
Desktop class extend [
  "the desktop in a window of the Wayland session ($WAYLAND_DISPLAY), or as the desktop of our
   compositor aServer (WlServer>>runDesktop)"
  openWayland [ ^self openWayland: WlNestedOutput hostPath appId: 'st-monolithe' server: nil ]
  openWayland: aPath appId: anAppId server: aServer [
    | disp dev |
    disp := WlDisplay connectTo: aPath appId: anAppId.
    dev := NativeCellDevice on: (DisplaySession on: disp sessionTransport) settings: UiSettings load.
    dev openTitle: 'Monolithe' columns: 100 rows: 32.
    ^[self openOn: dev prepare: [:d |
        aServer isNil ifFalse: [
          aServer lock critical: [aServer shell strut: (X11Panel strutFor: d device: dev)].
          SystemClipboard backend: aServer clipboard]]]
      ensure: [dev close]
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Descriptor Desktop Dictionary DisplaySession DisplaySimulator Error Form Integer NativeCellDevice OrderedCollection Rect RpcMemoryTransport Semaphore Set Socket String SystemClipboard UiSettings WaylandError WlConnection WlHostKeymap WlNestedOutput X11Display X11Panel"
