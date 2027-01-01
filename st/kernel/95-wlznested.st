"The Wayland compositor nested in another one (epic #616, step 8; docs/wayland.md): the output is a
 window of the host compositor (GNOME's mutter, or this compositor itself in the tests), and the
 host's pointer and keyboard in that window drive the seat.

 Output. One XRGB8888 buffer in shared memory made here; a frame writes its damaged rectangles into
 it (rows of the output Form, whole rows in one write) then attaches, damages and commits. While the
 host holds the buffer (no release yet), damage is kept and written at the release. The window has
 a fixed size (minimum = maximum) and the host's server-side decorations when it offers them.

 Input. Pointer events move the seat's pointer (host coordinates are output coordinates), buttons
 and wheel follow. Keys: the host's keymap (xkb text) is read (bounded) and parsed for its key
 codes and the keysyms of the first group (WlHostKeymap); a key press gives the keysym of the level
 of the host's modifiers to the seat, which types it with its own keymap. Leaving the window
 releases the keys still held. Closing the window stops the compositor.

 Everything the host sends goes through the codec's checks: a malformed message raises WaylandError
 and closes the nested output, never the compositor's clients."

"--- the host's keymap: key codes and keysyms (group 1)"
Object subclass: WlHostKeymap [
  | syms |
  WlHostKeymap class >> maxText [ ^1048576 ]
  WlHostKeymap class >> fromText: aString [ ^self basicNew parse: aString ]
  "keysyms of an xkb key code (nil: none)"
  symsOf: aCode [ ^syms at: aCode ifAbsent: [nil] ]
  size [ ^syms size ]
  "the keysym of a key code at a level (1 base, 2 Shift, 3 AltGr, 4 Shift+AltGr); lock inverts Shift on letters"
  keysymOf: aCode shift: shift altGr: altGr lock: lock [
    | s level sh |
    s := self symsOf: aCode.
    (s isNil or: [s isEmpty]) ifTrue: [^nil].
    sh := shift.
    (lock and: [s first size = 1 and: [s first first isLetter]]) ifTrue: [sh := sh not].
    level := 1 + (sh ifTrue: [1] ifFalse: [0]) + (altGr ifTrue: [2] ifFalse: [0]).
    level > s size ifTrue: [level := sh & (s size >= 2) ifTrue: [2] ifFalse: [1]].
    ^(s at: level) = 'NoSymbol' ifTrue: [s first] ifFalse: [s at: level]
  ]
  parse: aString [
    | text names i |
    syms := Dictionary new.
    text := aString size > WlHostKeymap maxText ifTrue: [aString copyFrom: 1 to: WlHostKeymap maxText] ifFalse: [aString].
    names := Dictionary new.
    "xkb_keycodes: <NAME> = code;"
    i := text indexOfSubstring: 'xkb_keycodes' startingAt: 1.
    i > 0 ifTrue: [self keycodesOf: text from: i into: names].
    "xkb_symbols: key <NAME> { ... [ a, A ] ... };"
    i := text indexOfSubstring: 'xkb_symbols' startingAt: 1.
    i > 0 ifTrue: [self symbolsOf: text from: i names: names]
  ]
  "entries up to the first '};' after the section's start (no entry contains one); every search
   moves forward, so a hostile text costs one pass"
  keycodesOf: text from: start into: names [
    | i stop lt gt eq code |
    stop := text indexOfSubstring: '};' startingAt: start.
    stop = 0 ifTrue: [stop := text size].
    i := start.
    [(lt := text indexOfSubstring: '<' startingAt: i) > 0 and: [lt < stop and: [names size < 1024]]] whileTrue: [
      gt := text indexOfSubstring: '>' startingAt: lt.
      (gt = 0 or: [gt > stop]) ifTrue: [^self].
      eq := self skipBlanks: text from: gt + 1.
      (eq <= text size and: [(text at: eq) = $=]) ifTrue: [
        code := self integerIn: text from: (self skipBlanks: text from: eq + 1).
        (code notNil and: [(code between: 8 and: 255) and: [gt - lt between: 2 and: 9]])
          ifTrue: [names at: (text copyFrom: lt + 1 to: gt - 1) put: code]].
      i := gt + 1]
  ]
  "key <NAME> { ... [ a, A ] ... }; : the first list of the block that is not a group index"
  symbolsOf: text from: start names: names [
    | i k gt end block ob cb code list |
    i := start.
    [(k := text indexOfSubstring: 'key <' startingAt: i) > 0 and: [syms size < 256]] whileTrue: [
      gt := text indexOfSubstring: '>' startingAt: k + 5.
      gt = 0 ifTrue: [^self].
      end := text indexOfSubstring: '};' startingAt: gt.
      end = 0 ifTrue: [^self].
      code := gt - k - 5 <= 8 ifTrue: [names at: (text copyFrom: k + 5 to: gt - 1) ifAbsent: [nil]] ifFalse: [nil].
      (code notNil and: [end - gt < 1000]) ifTrue: [
        block := text copyFrom: gt + 1 to: end - 1.
        ob := block indexOf: $[.
        [ob > 0 and: [(block indexOfSubstring: 'Group' startingAt: ob) = (ob + 1)]]
          whileTrue: [ob := block indexOfSubstring: '[' startingAt: ob + 1].
        cb := ob = 0 ifTrue: [0] ifFalse: [block indexOfSubstring: ']' startingAt: ob].
        cb > ob ifTrue: [
          list := ((block copyFrom: ob + 1 to: cb - 1) splitOn: $,) collect: [:x | self trim: x].
          list := (list reject: [:x | x isEmpty]) asArray.
          (list size between: 1 and: 8) ifTrue: [syms at: code put: list]]].
      i := end + 2]
  ]
  skipBlanks: text from: i [ | j | j := i. [j <= text size and: [(text at: j) isSeparator]] whileTrue: [j := j + 1]. ^j ]
  integerIn: text from: i [
    | j |
    j := i.
    [j <= text size and: [(text at: j) isDigit and: [j - i < 4]]] whileTrue: [j := j + 1].
    j = i ifTrue: [^nil].
    ^(text copyFrom: i to: j - 1) asInteger
  ]
  trim: s [
    | a b |
    a := 1. b := s size.
    [a <= b and: [(s at: a) isSeparator]] whileTrue: [a := a + 1].
    [b >= a and: [(s at: b) isSeparator]] whileTrue: [b := b - 1].
    ^s copyFrom: a to: b
  ]
]

"--- the output"
WlOutputDevice subclass: WlNestedOutput [
  | socket conn registry globals ids memory buffer busy pending server process title closed
    keymap hostMods hostLock hostPressed configured cursorSurface cursorBuffer cursorPool cursorMemory log |
  "the host's socket from WAYLAND_DISPLAY and XDG_RUNTIME_DIR (nil: no Wayland session)"
  WlNestedOutput class >> hostPath [
    | dir name |
    name := Platform current waylandDisplayName.
    name isNil ifTrue: [^nil].
    name first = $/ ifTrue: [^name].
    dir := Platform current waylandRuntimeDirectory.
    ^dir isNil ifTrue: [nil] ifFalse: [dir , '/' , name]
  ]
  WlNestedOutput class >> connectTo: aPath width: w height: h title: aString [
    ^self basicNew setPath: aPath width: w height: h title: aString
  ]
  setPath: aPath width: w height: h title: aString [
    form := Form width: w height: h.
    title := aString.
    globals := OrderedCollection new. ids := Dictionary new. pending := OrderedCollection new.
    busy := false. closed := false. configured := false. hostMods := 0. hostLock := false. hostPressed := Set new.
    log := OrderedCollection new.
    socket := Socket connectToUnix: aPath.
    socket waitConnectedMs: 5000.
    conn := WlConnection client: socket.
    registry := conn send: 'get_registry' to: 1 new: 'wl_registry' args: #(#new).
    self roundtrip.
    #('wl_compositor' 'wl_shm' 'xdg_wm_base') do: [:n | (self global: n) isNil ifTrue: [self close. ^WaylandError new signal: 'wayland: the host has no ' , n]].
    self bind: 'wl_compositor'; bind: 'wl_shm'; bind: 'xdg_wm_base'.
    (self global: 'wl_seat') isNil ifFalse: [self bind: 'wl_seat'].
    self makeWindow.
    self makeBuffer.
    self makeCursor.
    self roundtrip
  ]
  name [ ^'NESTED-1' ]
  description [ ^'Smalltalk compositor in a window of the host' ]
  "the host draws its cursor (an arrow set on enter)"
  drawsCursor [ ^false ]
  isOpen [ ^closed not ]
  hostKeymap [ ^keymap ]
  log [ ^log ]
  note: aString [ log add: aString. log size > 100 ifTrue: [log removeFirst] ]
  global: aName [ ^globals detect: [:g | (g at: 2) = aName] ifNone: [nil] ]
  bind: aName [
    | g |
    g := self global: aName.
    ids at: aName put: (conn send: 'bind' to: registry new: aName args: {g first. aName. (g at: 3) min: (conn protocol at: aName) version. #new})
  ]
  at: aName [ ^ids at: aName ifAbsent: [nil] ]
  makeWindow [
    | s xs tl |
    s := conn send: 'create_surface' to: (self at: 'wl_compositor') new: 'wl_surface' args: #(#new).
    xs := conn send: 'get_xdg_surface' to: (self at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. s}.
    tl := conn send: 'get_toplevel' to: xs new: 'xdg_toplevel' args: #(#new).
    conn send: 'set_title' to: tl args: {title}.
    conn send: 'set_app_id' to: tl args: #('st-wayland').
    conn send: 'set_min_size' to: tl args: {self width. self height}.
    conn send: 'set_max_size' to: tl args: {self width. self height}.
    ids at: #surface put: s; at: #xdgSurface put: xs; at: #toplevel put: tl.
    "the host's frame when it offers one (mutter does not: GNOME windows draw their own)"
    (self global: 'zxdg_decoration_manager_v1') isNil ifFalse: [
      self bind: 'zxdg_decoration_manager_v1'.
      conn send: 'set_mode' to: (conn send: 'get_toplevel_decoration' to: (self at: 'zxdg_decoration_manager_v1') new: 'zxdg_toplevel_decoration_v1' args: {#new. tl}) args: #(2)].
    conn send: 'commit' to: s args: #()
  ]
  makeBuffer [
    | pool |
    memory := Descriptor sharedMemory: self width * self height * 4.
    pool := conn send: 'create_pool' to: (self at: 'wl_shm') new: 'wl_shm_pool' args: {#new. memory. self width * self height * 4}.
    buffer := conn send: 'create_buffer' to: pool new: 'wl_buffer' args: {#new. 0. self width. self height. self width * 4. 1}
  ]
  "a 12 x 19 arrow, black with a white edge"
  WlNestedOutput class >> arrow [
    ^#('X           ' 'XX          ' 'X.X         ' 'X..X        ' 'X...X       ' 'X....X      ' 'X.....X     ' 'X......X    '
       'X.......X   ' 'X........X  ' 'X.........X ' 'X......XXXXX' 'X...X..X    ' 'X..XX..X    ' 'X.X  X..X   ' 'XX   X..X   '
       'X     X..X  ' '      X..X  ' '       XX   ')
  ]
  makeCursor [
    | rows w h px |
    rows := WlNestedOutput arrow.
    w := rows first size. h := rows size.
    cursorMemory := Descriptor sharedMemory: w * h * 4.
    rows doWithIndex: [:r :y |
      px := String new: w * 4.
      r doWithIndex: [:ch :x | | v |
        v := ch = $X ifTrue: [16rFF000000] ifFalse: [ch = $. ifTrue: [16rFFFFFFFF] ifFalse: [0]].
        px at: x - 1 * 4 + 1 put: (Character value: (v bitAnd: 255)); at: x - 1 * 4 + 2 put: (Character value: ((v bitShift: -8) bitAnd: 255));
          at: x - 1 * 4 + 3 put: (Character value: ((v bitShift: -16) bitAnd: 255)); at: x - 1 * 4 + 4 put: (Character value: ((v bitShift: -24) bitAnd: 255))].
      cursorMemory write: px at: y - 1 * w * 4].
    cursorPool := conn send: 'create_pool' to: (self at: 'wl_shm') new: 'wl_shm_pool' args: {#new. cursorMemory. w * h * 4}.
    cursorBuffer := conn send: 'create_buffer' to: cursorPool new: 'wl_buffer' args: {#new. 0. w. h. w * 4. 0}.
    cursorSurface := conn send: 'create_surface' to: (self at: 'wl_compositor') new: 'wl_surface' args: #(#new).
    conn send: 'attach' to: cursorSurface args: {cursorBuffer. 0. 0}.
    conn send: 'damage_buffer' to: cursorSurface args: {0. 0. w. h}.
    conn send: 'commit' to: cursorSurface args: #()
  ]
  "--- the compositor"
  attach: aServer [
    server := aServer.
    process := [self eventLoop] forkAt: Processor activePriority + 1
  ]
  "the frame's damage: written now, or at the host's release"
  present: rects [
    closed ifTrue: [^self].
    pending addAll: rects.
    (busy or: [configured not]) ifTrue: [^self].
    self flush
  ]
  flush [
    | rs |
    pending isEmpty ifTrue: [^self].
    rs := pending asArray.
    pending := OrderedCollection new.
    [rs do: [:r | self write: r].
     conn send: 'attach' to: (self at: #surface) args: {buffer. 0. 0}.
     rs do: [:r | conn send: 'damage_buffer' to: (self at: #surface) args: {r left. r top. r width. r height}].
     conn send: 'commit' to: (self at: #surface) args: #().
     busy := true] on: Error do: [:e | self note: 'host: ' , e messageText. self close. e return: nil]
  ]
  "rows of the Form into the shared memory: one write for whole rows"
  write: r [
    | fs bits |
    fs := self width * 4. bits := form bits.
    (r left = 0 and: [r width = self width]) ifTrue: [^memory write: (bits copyFrom: r top * fs + 1 to: r bottom * fs) at: r top * fs].
    r top to: r bottom - 1 do: [:y | | o |
      o := y * fs + (r left * 4).
      memory write: (bits copyFrom: o + 1 to: o + (r width * 4)) at: o]
  ]
  "--- the host's events"
  roundtrip [
    | cb done |
    cb := conn send: 'sync' to: 1 new: 'wl_callback' args: #(#new).
    done := false.
    [done] whileFalse: [ | m |
      m := conn nextMessage.
      m isNil ifTrue: [closed := true. ^self].
      (m objectId = cb and: [m name = 'done']) ifTrue: [done := true] ifFalse: [self handle: m]]
  ]
  eventLoop [
    [closed] whileFalse: [ | m |
      m := [conn nextMessage] on: Error do: [:e | self note: 'host: ' , e messageText. e return: nil].
      m isNil
        ifTrue: [self close]
        ifFalse: [server lock critical: [[self handle: m] on: Error do: [:e | self note: 'host event ' , m name , ': ' , e messageText. e return: nil]]]].
    server isNil ifFalse: [server stop]
  ]
  handle: m [
    | iface n |
    iface := (conn interfaceOf: m objectId) ifNil: [^self].
    iface := iface name. n := m name.
    iface = 'wl_display' ifTrue: [
      n = 'error' ifTrue: [self note: 'host error: ' , (m arg: 3) printString. ^self close].
      n = 'delete_id' ifTrue: [conn released: (m arg: 1)].
      ^self].
    iface = 'wl_registry' ifTrue: [n = 'global' ifTrue: [globals add: m args]. ^self].
    (iface = 'xdg_wm_base' and: [n = 'ping']) ifTrue: [^conn send: 'pong' to: m objectId args: {m arg: 1}].
    (iface = 'xdg_surface' and: [n = 'configure']) ifTrue: [
      conn send: 'ack_configure' to: m objectId args: {m arg: 1}.
      configured ifFalse: [
        configured := true.
        pending add: form bounds.
        server isNil ifFalse: [server damageAll]].
      ^self].
    (iface = 'xdg_toplevel' and: [n = 'close']) ifTrue: [self note: 'window closed'. ^self close].
    (iface = 'wl_buffer' and: [m objectId = buffer]) ifTrue: [busy := false. ^self flush].
    (iface = 'wl_seat' and: [n = 'capabilities']) ifTrue: [
      (((m arg: 1) bitAnd: 1) > 0 and: [(self at: 'wl_pointer') isNil]) ifTrue: [ids at: 'wl_pointer' put: (conn send: 'get_pointer' to: m objectId new: 'wl_pointer' args: #(#new))].
      (((m arg: 1) bitAnd: 2) > 0 and: [(self at: 'wl_keyboard') isNil]) ifTrue: [ids at: 'wl_keyboard' put: (conn send: 'get_keyboard' to: m objectId new: 'wl_keyboard' args: #(#new))].
      ^self].
    server isNil ifTrue: [^self].
    iface = 'wl_pointer' ifTrue: [^self pointer: m].
    iface = 'wl_keyboard' ifTrue: [^self keyboard: m]
  ]
  pointer: m [
    | n seat |
    n := m name. seat := server seat.
    n = 'enter' ifTrue: [
      conn send: 'set_cursor' to: m objectId args: {m arg: 1. cursorSurface. 0. 0}.
      ^seat pointerX: (m arg: 3) rounded y: (m arg: 4) rounded].
    n = 'motion' ifTrue: [^seat pointerX: (m arg: 2) rounded y: (m arg: 3) rounded].
    n = 'button' ifTrue: [ | b |
      b := (m arg: 3) = 16r111 ifTrue: [3] ifFalse: [(m arg: 3) = 16r112 ifTrue: [2] ifFalse: [1]].
      ^seat button: b pressed: (m arg: 4) = 1].
    n = 'axis' ifTrue: [ | v notches |
      v := m arg: 3.
      notches := (v / 10) rounded.
      (notches = 0 and: [v ~= 0]) ifTrue: [notches := v sign].
      ^(m arg: 2) = 0 ifTrue: [seat axisX: 0 y: notches] ifFalse: [seat axisX: notches y: 0]]
  ]
  keyboard: m [
    | n |
    n := m name.
    n = 'keymap' ifTrue: [ | fd |
      fd := m arg: 2.
      [(m arg: 1) = 1 ifTrue: [keymap := WlHostKeymap fromText: (fd read: ((m arg: 3) min: WlHostKeymap maxText) at: 0)]]
        ensure: [fd close].
      ^self].
    n = 'modifiers' ifTrue: [hostMods := (m arg: 2) bitOr: (m arg: 3). hostLock := ((m arg: 4) bitAnd: 2) > 0. ^self].
    n = 'leave' ifTrue: [hostPressed copy do: [:code | self key: code pressed: false]. ^self].
    n = 'key' ifTrue: [^self key: (m arg: 3) + 8 pressed: (m arg: 4) = 1]
  ]
  "a host key: its keysym at the level of the host's modifiers, to the seat"
  key: code pressed: down [
    | sym cp |
    keymap isNil ifTrue: [^self].
    down ifTrue: [hostPressed add: code] ifFalse: [(hostPressed includes: code) ifFalse: [^self]. hostPressed remove: code].
    sym := keymap keysymOf: code shift: (hostMods bitAnd: 1) > 0 altGr: (hostMods bitAnd: 128) > 0 lock: hostLock.
    sym isNil ifTrue: [^self].
    cp := sym size = 1 ifTrue: [sym first value] ifFalse: [-1].
    server seat keyName: sym codepoint: cp pressed: down
  ]
  close [
    closed ifTrue: [^self].
    closed := true.
    [conn close] on: Error do: [:e | e return: nil].
    {memory. cursorMemory} do: [:d | d isNil ifFalse: [[d close] on: Error do: [:e | e return: nil]]]
  ]
]

"st wayland [--width W] [--height H] [--headless | --drm] [--xwayland] [--desktop] [--socket NAME]
 [--layout us|fr] [--timeout S] [--card PATH] [--connector NAME]: the compositor nested in a window
 of the Wayland session (WAYLAND_DISPLAY), on a headless output with --headless (for real clients in
 CI, tests/wayland/run.sh, or a machine without a session), or as the session on a Linux text
 console with --drm (95-wlzsession.st, the helper ffi/st-session: the size is the screen's, --timeout
 ends the session after S seconds, --card and --connector pick the screen); listening on NAME in
 XDG_RUNTIME_DIR (default: the first free wayland-st-N), with Xwayland for X clients with
 --xwayland (95-xwayland.st), with the Monolithe desktop as the session's desktop with --desktop
 (95-wlzdisplay.st), the keyboard layout of the seat with --layout; the log is printed as it grows."
WlServer class extend [
  cliRun: args [
    | w h i host out path srv shown name headless drm helperArgs logDir layout xwayland xw desktop |
    w := 1280. h := 800.
    helperArgs := OrderedCollection new.
    i := 1.
    [i <= args size] whileTrue: [ | a v s |
      a := args at: i.
      v := i < args size ifTrue: [[(args at: i + 1) asInteger] on: Error do: [:e | e return: nil]] ifFalse: [nil].
      s := i < args size ifTrue: [args at: i + 1] ifFalse: [nil].
      a = '--desktop' ifTrue: [desktop := true] ifFalse: [
      a = '--xwayland' ifTrue: [xwayland := true] ifFalse: [
      a = '--headless' ifTrue: [headless := true] ifFalse: [
      a = '--drm' ifTrue: [drm := true] ifFalse: [
      (a = '--socket' and: [s notNil and: [self isSocketName: s]])
        ifTrue: [name := s. i := i + 1]
        ifFalse: [
      (a = '--layout' and: [s = 'us' or: [s = 'fr']])
        ifTrue: [layout := s asSymbol. i := i + 1]
        ifFalse: [
      (a = '--timeout' and: [v notNil and: [v between: 1 and: 86400]])
        ifTrue: [helperArgs add: a; add: v printString. i := i + 1]
        ifFalse: [
      ((a = '--card' or: [a = '--connector']) and: [s notNil and: [s size <= 64 and: [(s startsWith: '-') not]]])
        ifTrue: [helperArgs add: a; add: s. i := i + 1]
        ifFalse: [
          ((a = '--width' or: [a = '--height']) and: [v notNil and: [v between: 64 and: 8192]])
            ifTrue: [a = '--width' ifTrue: [w := v] ifFalse: [h := v]. i := i + 1]
            ifFalse: [^Transcript showCr: 'usage: st wayland [--width W] [--height H] [--headless | --drm] [--xwayland] [--desktop] [--socket NAME] [--layout us|fr] [--timeout S] [--card PATH] [--connector NAME]']]]]]]]]].
      i := i + 1].
    (headless == true or: [drm == true]) ifFalse: [
      host := WlNestedOutput hostPath.
      host isNil ifTrue: [^Transcript showCr: 'st wayland: no Wayland session (WAYLAND_DISPLAY and XDG_RUNTIME_DIR); try --headless, or --drm on a text console'; flush]].
    path := name isNil
      ifTrue: [WlServer freeSocketPath]
      ifFalse: [Platform current waylandRuntimeDirectory ifNotNil: [:d | d , '/' , name]].
    path isNil ifTrue: [^Transcript showCr: 'st wayland: no free socket name in XDG_RUNTIME_DIR'; flush].
    (name notNil and: [Fs exists: path]) ifTrue: [^Transcript showCr: 'st wayland: ' , path , ' exists'; flush].
    drm == true
      ifTrue: [
        logDir := Platform current waylandRuntimeDirectory ifNil: ['/tmp'].
        helperArgs add: '--log'; add: logDir , '/st-session.log'.
        out := [WlDrmOutput launch: helperArgs] on: Error do: [:e | ^Transcript showCr: 'st wayland: ' , e messageText; flush]]
      ifFalse: [
        out := host isNil
          ifTrue: [WlHeadlessOutput width: w height: h]
          ifFalse: [[WlNestedOutput connectTo: host width: w height: h title: 'Smalltalk Wayland compositor'] on: Error do: [:e | ^Transcript showCr: 'st wayland: ' , e messageText; flush]]].
    srv := WlServer listenOn: path output: out.
    layout isNil ifFalse: [srv seat layout: layout].
    srv background: WmFrameStyle default desk; start.
    (host notNil or: [drm == true]) ifTrue: [out attach: srv].
    Transcript showCr: 'st wayland: listening; run clients with WAYLAND_DISPLAY=' , (path splitOn: $/) last; flush.
    drm == true ifTrue: [ | screen |
      screen := out name ifNil: ['screen'].
      Transcript showCr: 'st wayland: ' , screen , ' ' , out width printString , 'x' , out height printString , '; Ctrl-Alt-Backspace ends the session'; flush].
    xwayland == true ifTrue: [
      xw := WlXwayland server: srv.
      [xw start. Transcript showCr: 'st wayland: X clients with DISPLAY=' , (xw display ifNil: ['?']); flush]
        on: Error do: [:e | Transcript showCr: 'st wayland: ' , e messageText; flush. xw stop. xw := nil]].
    "the Monolithe desktop as the session's desktop, its clipboard the session's (95-wlzdisplay.st)"
    desktop == true ifTrue: [[Desktop openWayland: path appId: srv desktopAppId server: srv] fork].
    shown := 0.
    [srv isRunning and: [out isOpen]] whileTrue: [
      (Delay forSeconds: 1) wait.
      srv shell checkPingsAt: Delay millisecondClock.
      srv log size > shown ifTrue: [(srv log copyFrom: shown + 1 to: srv log size) do: [:l | Transcript showCr: 'st wayland: ' , l; flush]. shown := srv log size]].
    (host notNil or: [drm == true]) ifTrue: [out log do: [:l | Transcript showCr: 'st wayland: ' , l; flush]].
    xw isNil ifFalse: [xw stop].
    srv isRunning ifTrue: [srv stop].
    out close.
    Transcript showCr: 'st wayland: stopped'
  ]
  "a socket name of letters, digits, - and _ (no path)"
  isSocketName: aString [ ^aString notEmpty and: [aString size <= 64 and: [aString allSatisfy: [:c | c isLetter or: [c isDigit or: [c = $- or: [c = $_]]]]]] ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Character Delay Descriptor Desktop Dictionary Error Form Fs Object OrderedCollection Platform Processor Set Socket String Transcript WaylandError WlConnection WlDrmOutput WlHeadlessOutput WlOutputDevice WlServer WlXwayland WmFrameStyle"
