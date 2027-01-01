"The seat of the Wayland compositor (epic #616, step 6; docs/wayland.md; loaded after 95-wlserver and 95-wlshell, which it extends): keyboard and pointer.

 Keyboard. The keymap is xkb text generated in Smalltalk (WlKeymap: evdev key codes, layouts us and
 fr) and given to each wl_keyboard in shared memory made for it (a client that writes into its copy
 changes nobody else's). Keys come from the output as keysym names and code points (the display
 helper sends GTK's): the key that types that keysym is pressed, with Shift or AltGr added for the
 time of the key when the level needs it and the user does not hold them; a keysym the layout does
 not have is put on a spare key code and the keymap sent again (any character of the host's layout
 can be typed). Repeated presses of a held key are dropped: clients repeat by repeat_info. The
 manager's shortcuts (WindowManager shortcuts, those of the X11 manager) are taken before clients.

 Pointer. Click to focus; enter, leave, motion, button, axis and frame; an implicit grab from a
 press to its release; xdg_toplevel.move and resize follow the pointer until the release; a click
 outside grabbed popups dismisses them. set_cursor gives a cursor surface, composed last on outputs
 that draw the cursor (headless), the host's cursor otherwise (nested)."

"--- keymaps"
Object subclass: WlKeymap [
  | layout extras text |
  "{xkb name. evdev code + 8. us symbols. fr symbols} (symbols: keysym names by level)"
  WlKeymap class >> keys [
    ^#(#('ESC' 9 #('Escape') #('Escape')) #('AE01' 10 #('1' 'exclam') #('ampersand' '1')) #('AE02' 11 #('2' 'at') #('eacute' '2' 'asciitilde'))
      #('AE03' 12 #('3' 'numbersign') #('quotedbl' '3' 'numbersign')) #('AE04' 13 #('4' 'dollar') #('apostrophe' '4' 'braceleft'))
      #('AE05' 14 #('5' 'percent') #('parenleft' '5' 'bracketleft')) #('AE06' 15 #('6' 'asciicircum') #('minus' '6' 'bar'))
      #('AE07' 16 #('7' 'ampersand') #('egrave' '7' 'grave')) #('AE08' 17 #('8' 'asterisk') #('underscore' '8' 'backslash'))
      #('AE09' 18 #('9' 'parenleft') #('ccedilla' '9' 'asciicircum')) #('AE10' 19 #('0' 'parenright') #('agrave' '0' 'at'))
      #('AE11' 20 #('minus' 'underscore') #('parenright' 'degree' 'bracketright')) #('AE12' 21 #('equal' 'plus') #('equal' 'plus' 'braceright'))
      #('BKSP' 22 #('BackSpace') #('BackSpace')) #('TAB' 23 #('Tab' 'ISO_Left_Tab') #('Tab' 'ISO_Left_Tab'))
      #('AD01' 24 #('q' 'Q') #('a' 'A')) #('AD02' 25 #('w' 'W') #('z' 'Z')) #('AD03' 26 #('e' 'E') #('e' 'E' 'EuroSign')) #('AD04' 27 #('r' 'R') #('r' 'R'))
      #('AD05' 28 #('t' 'T') #('t' 'T')) #('AD06' 29 #('y' 'Y') #('y' 'Y')) #('AD07' 30 #('u' 'U') #('u' 'U')) #('AD08' 31 #('i' 'I') #('i' 'I'))
      #('AD09' 32 #('o' 'O') #('o' 'O')) #('AD10' 33 #('p' 'P') #('p' 'P')) #('AD11' 34 #('bracketleft' 'braceleft') #('dead_circumflex' 'dead_diaeresis'))
      #('AD12' 35 #('bracketright' 'braceright') #('dollar' 'sterling' 'currency')) #('RTRN' 36 #('Return') #('Return')) #('LCTL' 37 #('Control_L') #('Control_L'))
      #('AC01' 38 #('a' 'A') #('q' 'Q')) #('AC02' 39 #('s' 'S') #('s' 'S')) #('AC03' 40 #('d' 'D') #('d' 'D')) #('AC04' 41 #('f' 'F') #('f' 'F'))
      #('AC05' 42 #('g' 'G') #('g' 'G')) #('AC06' 43 #('h' 'H') #('h' 'H')) #('AC07' 44 #('j' 'J') #('j' 'J')) #('AC08' 45 #('k' 'K') #('k' 'K'))
      #('AC09' 46 #('l' 'L') #('l' 'L')) #('AC10' 47 #('semicolon' 'colon') #('m' 'M')) #('AC11' 48 #('apostrophe' 'quotedbl') #('ugrave' 'percent'))
      #('TLDE' 49 #('grave' 'asciitilde') #('twosuperior')) #('LFSH' 50 #('Shift_L') #('Shift_L')) #('BKSL' 51 #('backslash' 'bar') #('asterisk' 'mu'))
      #('AB01' 52 #('z' 'Z') #('w' 'W')) #('AB02' 53 #('x' 'X') #('x' 'X')) #('AB03' 54 #('c' 'C') #('c' 'C')) #('AB04' 55 #('v' 'V') #('v' 'V'))
      #('AB05' 56 #('b' 'B') #('b' 'B')) #('AB06' 57 #('n' 'N') #('n' 'N')) #('AB07' 58 #('m' 'M') #('comma' 'question'))
      #('AB08' 59 #('comma' 'less') #('semicolon' 'period')) #('AB09' 60 #('period' 'greater') #('colon' 'slash')) #('AB10' 61 #('slash' 'question') #('exclam' 'section'))
      #('RTSH' 62 #('Shift_R') #('Shift_R')) #('LALT' 64 #('Alt_L') #('Alt_L')) #('SPCE' 65 #('space') #('space')) #('CAPS' 66 #('Caps_Lock') #('Caps_Lock'))
      #('FK01' 67 #('F1') #('F1')) #('FK02' 68 #('F2') #('F2')) #('FK03' 69 #('F3') #('F3')) #('FK04' 70 #('F4') #('F4')) #('FK05' 71 #('F5') #('F5'))
      #('FK06' 72 #('F6') #('F6')) #('FK07' 73 #('F7') #('F7')) #('FK08' 74 #('F8') #('F8')) #('FK09' 75 #('F9') #('F9')) #('FK10' 76 #('F10') #('F10'))
      #('LSGT' 94 #('less' 'greater') #('less' 'greater')) #('FK11' 95 #('F11') #('F11')) #('FK12' 96 #('F12') #('F12'))
      #('KPEN' 104 #('KP_Enter') #('KP_Enter')) #('RCTL' 105 #('Control_R') #('Control_R')) #('RALT' 108 #('Alt_R') #('ISO_Level3_Shift'))
      #('HOME' 110 #('Home') #('Home')) #('UP' 111 #('Up') #('Up')) #('PGUP' 112 #('Prior') #('Prior')) #('LEFT' 113 #('Left') #('Left'))
      #('RGHT' 114 #('Right') #('Right')) #('END' 115 #('End') #('End')) #('DOWN' 116 #('Down') #('Down')) #('PGDN' 117 #('Next') #('Next'))
      #('INS' 118 #('Insert') #('Insert')) #('DELE' 119 #('Delete') #('Delete')) #('LWIN' 133 #('Super_L') #('Super_L')) #('RWIN' 134 #('Super_R') #('Super_R')))
  ]
  "spare key codes for keysyms the layout does not have"
  WlKeymap class >> firstExtra [ ^200 ]
  WlKeymap class >> maxExtras [ ^48 ]
  "the GDK names of the modifier keys and their real modifier bit (Shift 1, Lock 2, Control 4,
   Mod1 8, Mod4 64, Mod5 128)"
  WlKeymap class >> modifierOf: aName [
    (aName = 'Shift_L' or: [aName = 'Shift_R']) ifTrue: [^1].
    (aName = 'Control_L' or: [aName = 'Control_R']) ifTrue: [^4].
    (aName = 'Alt_L' or: [aName = 'Alt_R' or: [aName = 'Meta_L' or: [aName = 'Meta_R']]]) ifTrue: [^8].
    (aName = 'Super_L' or: [aName = 'Super_R']) ifTrue: [^64].
    (aName = 'ISO_Level3_Shift' or: [aName = 'Mode_switch']) ifTrue: [^128].
    ^0
  ]
  WlKeymap class >> layout: aSymbol [ ^self basicNew setLayout: aSymbol ]
  setLayout: aSymbol [ layout := (#(#us #fr) includes: aSymbol) ifTrue: [aSymbol] ifFalse: [#us]. extras := OrderedCollection new ]
  layout [ ^layout ]
  symbolsOf: entry [ ^layout == #fr ifTrue: [entry at: 4] ifFalse: [entry at: 3] ]
  "{key code. level (1, 2 Shift, 3 AltGr)} of a keysym name, nil when the layout does not have it"
  find: aName [
    WlKeymap keys do: [:k | | syms i |
      syms := self symbolsOf: k.
      i := syms indexOf: aName.
      i > 0 ifTrue: [^{k at: 2. i}]].
    extras doWithIndex: [:e :i | e = aName ifTrue: [^{WlKeymap firstExtra + i - 1. 1}]].
    ^nil
  ]
  "a keysym name made safe (letters, digits, underscore, at most 40) or U and the code point in hex"
  WlKeymap class >> keysymName: aName codepoint: cp [
    (aName isString and: [aName notEmpty and: [aName size <= 40 and: [aName allSatisfy: [:c | c isLetter or: [c isDigit or: [c = $_]]]]]])
      ifTrue: [^aName].
    (cp isInteger and: [cp between: 32 and: 16r10FFFF]) ifTrue: [^'U' , (cp printString: 16)].
    ^nil
  ]
  "a keysym put on a spare key code (the oldest is reused when they are all taken): its code"
  addExtra: aName [
    extras size >= WlKeymap maxExtras ifTrue: [extras removeFirst].
    extras add: aName.
    text := nil.
    ^WlKeymap firstExtra + extras size - 1
  ]
  extras [ ^extras ]
  "the keymap as xkb text (a string ending with a NUL, as wl_keyboard.keymap wants)"
  text [ ^text ifNil: [text := self generate] ]
  generate [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: (String new: 8192).
    s nextPutAll: 'xkb_keymap {'; nextPutAll: nl.
    s nextPutAll: 'xkb_keycodes "st" {'; nextPutAll: nl; nextPutAll: ' minimum = 8;'; nextPutAll: nl; nextPutAll: ' maximum = 255;'; nextPutAll: nl.
    WlKeymap keys do: [:k | s nextPutAll: ' <'; nextPutAll: k first; nextPutAll: '> = '; print: (k at: 2); nextPut: $;; nextPutAll: nl].
    extras doWithIndex: [:e :i | s nextPutAll: ' <I'; print: WlKeymap firstExtra + i - 1; nextPutAll: '> = '; print: WlKeymap firstExtra + i - 1; nextPut: $;; nextPutAll: nl].
    s nextPutAll: ' indicator 1 = "Caps Lock";'; nextPutAll: nl; nextPutAll: '};'; nextPutAll: nl.
    s nextPutAll: 'xkb_types "st" {'; nextPutAll: nl;
      nextPutAll: ' virtual_modifiers LevelThree;'; nextPutAll: nl;
      nextPutAll: ' type "ONE_LEVEL" { modifiers = none; map[none] = Level1; level_name[Level1] = "Any"; };'; nextPutAll: nl;
      nextPutAll: ' type "TWO_LEVEL" { modifiers = Shift; map[Shift] = Level2; level_name[Level1] = "Base"; level_name[Level2] = "Shift"; };'; nextPutAll: nl;
      nextPutAll: ' type "ALPHABETIC" { modifiers = Shift+Lock; map[Shift] = Level2; map[Lock] = Level2; level_name[Level1] = "Base"; level_name[Level2] = "Caps"; };'; nextPutAll: nl;
      nextPutAll: ' type "THREE_LEVEL" { modifiers = Shift+Mod5; map[Shift] = Level2; map[Mod5] = Level3; map[Shift+Mod5] = Level3; level_name[Level1] = "Base"; level_name[Level2] = "Shift"; level_name[Level3] = "AltGr"; };'; nextPutAll: nl;
      nextPutAll: '};'; nextPutAll: nl.
    s nextPutAll: 'xkb_compat "st" {'; nextPutAll: nl;
      nextPutAll: ' interpret Shift_L { action = SetMods(modifiers=Shift); };'; nextPutAll: nl;
      nextPutAll: ' interpret Shift_R { action = SetMods(modifiers=Shift); };'; nextPutAll: nl;
      nextPutAll: ' interpret Control_L { action = SetMods(modifiers=Control); };'; nextPutAll: nl;
      nextPutAll: ' interpret Control_R { action = SetMods(modifiers=Control); };'; nextPutAll: nl;
      nextPutAll: ' interpret Alt_L { action = SetMods(modifiers=Mod1); };'; nextPutAll: nl;
      nextPutAll: ' interpret Alt_R { action = SetMods(modifiers=Mod1); };'; nextPutAll: nl;
      nextPutAll: ' interpret Super_L { action = SetMods(modifiers=Mod4); };'; nextPutAll: nl;
      nextPutAll: ' interpret Super_R { action = SetMods(modifiers=Mod4); };'; nextPutAll: nl;
      nextPutAll: ' interpret ISO_Level3_Shift { action = SetMods(modifiers=Mod5); };'; nextPutAll: nl;
      nextPutAll: ' interpret Caps_Lock { action = LockMods(modifiers=Lock); };'; nextPutAll: nl;
      nextPutAll: ' indicator "Caps Lock" { modifiers = Lock; };'; nextPutAll: nl;
      nextPutAll: '};'; nextPutAll: nl.
    s nextPutAll: 'xkb_symbols "st" {'; nextPutAll: nl.
    WlKeymap keys do: [:k | | syms |
      syms := self symbolsOf: k.
      s nextPutAll: ' key <'; nextPutAll: k first; nextPutAll: '> { type = "'; nextPutAll: (self typeOf: syms); nextPutAll: '", [ '.
      syms do: [:x | s nextPutAll: x] separatedBy: [s nextPutAll: ', '].
      s nextPutAll: ' ] };'; nextPutAll: nl].
    extras doWithIndex: [:e :i | s nextPutAll: ' key <I'; print: WlKeymap firstExtra + i - 1; nextPutAll: '> { type = "ONE_LEVEL", [ '; nextPutAll: e; nextPutAll: ' ] };'; nextPutAll: nl].
    s nextPutAll: ' modifier_map Shift { <LFSH>, <RTSH> };'; nextPutAll: nl;
      nextPutAll: ' modifier_map Lock { <CAPS> };'; nextPutAll: nl;
      nextPutAll: ' modifier_map Control { <LCTL>, <RCTL> };'; nextPutAll: nl;
      nextPutAll: ' modifier_map Mod1 { <LALT> };'; nextPutAll: nl;
      nextPutAll: ' modifier_map Mod4 { <LWIN>, <RWIN> };'; nextPutAll: nl.
    s nextPutAll: (layout == #fr ifTrue: [' modifier_map Mod5 { <RALT> };'] ifFalse: [' modifier_map Mod1 { <RALT> };']); nextPutAll: nl.
    s nextPutAll: '};'; nextPutAll: nl; nextPutAll: '};'; nextPutAll: nl; nextPut: (Character value: 0).
    ^s contents
  ]
  typeOf: syms [
    syms size = 1 ifTrue: [^'ONE_LEVEL'].
    syms size = 3 ifTrue: [^'THREE_LEVEL'].
    (syms first size = 1 and: [syms first first isLetter]) ifTrue: [^'ALPHABETIC'].
    ^'TWO_LEVEL'
  ]
  "the key code of an xkb key name in keymap text (the tests read a keymap back with it)"
  WlKeymap class >> codeOf: aKeyName in: aText [
    | i j |
    i := aText indexOfSubstring: ' <' , aKeyName , '> = ' startingAt: 1.
    i = 0 ifTrue: [^nil].
    i := i + aKeyName size + 6.
    j := i.
    [j <= aText size and: [(aText at: j) isDigit]] whileTrue: [j := j + 1].
    ^(aText copyFrom: i to: j - 1) asInteger
  ]
  "the symbols of a key code in keymap text, as one string ('a, A')"
  WlKeymap class >> symbolsOf: aCode in: aText [
    | name i j |
    name := (WlKeymap keys detect: [:k | (k at: 2) = aCode] ifNone: [nil]) ifNil: ['I' , aCode printString] ifNotNil: [:k | k first].
    i := aText indexOfSubstring: ' key <' , name , '> {' startingAt: 1.
    i = 0 ifTrue: [^nil].
    i := (aText indexOfSubstring: '[ ' startingAt: i) + 2.
    j := aText indexOfSubstring: ' ]' startingAt: i.
    ^aText copyFrom: i to: j - 1
  ]
]

"--- resources"
WlResource subclass: WlSeatRes [
  bound [
    self server seat addSeat: self.
    self send: 'capabilities' args: #(3).
    self version >= 2 ifTrue: [self send: 'name' args: #('seat0')]
  ]
  getPointer: m [ self server seat addPointer: (client add: (WlPointerRes client: client id: (m arg: 1))) ]
  getKeyboard: m [ self server seat addKeyboard: (client add: (WlKeyboardRes client: client id: (m arg: 1))) ]
  getTouch: m [ ^self fail: 0 text: 'no touch device' ]
  destroyed [ self server seat removeSeat: self ]
]

WlResource subclass: WlPointerRes [
  setCursor: m [ self server seat setCursor: (m arg: 2) hotspotX: (m arg: 3) y: (m arg: 4) serial: (m arg: 1) from: self ]
  destroyed [ self server seat removePointer: self ]
]

WlResource subclass: WlKeyboardRes [
  | keymapMemory |
  "the keymap in shared memory made for this keyboard"
  sendKeymap: aText [
    keymapMemory isNil ifFalse: [keymapMemory close].
    keymapMemory := Descriptor sharedMemory: aText size.
    keymapMemory write: aText at: 0.
    self send: 'keymap' args: {1. keymapMemory. aText size}
  ]
  destroyed [ keymapMemory isNil ifFalse: [keymapMemory close. keymapMemory := nil]. self server seat removeKeyboard: self ]
]

"A cursor surface (set_cursor): its hotspot"
Object subclass: WlCursorRole [
  | surface hx hy |
  WlCursorRole class >> surface: s hotspotX: x y: y [ ^self basicNew setSurface: s x: x y: y ]
  setSurface: s x: x y: y [ surface := s. hx := x. hy := y ]
  surface [ ^surface ]
  hotspotX [ ^hx ]
  hotspotY [ ^hy ]
  hotspotX: x y: y [ hx := x. hy := y ]
  committed: aSurface [ ]
  surfaceDestroyed [ ]
]

"--- the seat"
Object subclass: WlSeat [
  | server keymap seats keyboards pointers keyFocus pointerFocus px py pressed mods buttons grab drag cursor cursorView
    lastPressSerial shortcuts framePress |
  WlSeat class >> server: aServer [ ^self basicNew setServer: aServer ]
  setServer: aServer [
    server := aServer.
    keymap := WlKeymap layout: #us.
    seats := OrderedCollection new. keyboards := OrderedCollection new. pointers := OrderedCollection new.
    pressed := OrderedCollection new. mods := 0. buttons := Set new. px := 0. py := 0.
    shortcuts := Dictionary new.
    WindowManager shortcuts do: [:s | (WindowManager chordOf: s first) ifNotNil: [:chord | shortcuts at: chord put: (s at: 2)]]
  ]
  keymap [ ^keymap ]
  "us or fr"
  layout: aSymbol [ keymap := WlKeymap layout: aSymbol. keyboards do: [:k | k sendKeymap: keymap text] ]
  keyFocus [ ^keyFocus ]
  pointerFocus [ ^pointerFocus ]
  pointerX [ ^px ]
  pointerY [ ^py ]
  modifiers [ ^mods ]
  cursor [ ^cursor ]
  addSeat: r [ seats add: r ]
  removeSeat: r [ seats remove: r ifAbsent: [nil] ]
  addPointer: r [ pointers add: r ]
  removePointer: r [ pointers remove: r ifAbsent: [nil] ]
  addKeyboard: r [
    keyboards add: r.
    r sendKeymap: keymap text.
    r version >= 4 ifTrue: [r send: 'repeat_info' args: #(25 600)].
    (keyFocus notNil and: [keyFocus client == r client]) ifTrue: [self enterKeyboard: r]
  ]
  removeKeyboard: r [ keyboards remove: r ifAbsent: [nil] ]
  keyboardsOf: aClient [ ^keyboards select: [:k | k client == aClient] ]
  pointersOf: aClient [ ^pointers select: [:k | k client == aClient] ]
  "--- keyboard focus (the shell's focused window)"
  keyboardFocus: aSurface [
    | s |
    aSurface == keyFocus ifTrue: [^self].
    keyFocus notNil ifTrue: [
      s := server nextSerial.
      (self keyboardsOf: keyFocus client) do: [:k | (k client resources includesKey: keyFocus id) ifTrue: [k send: 'leave' args: {s. keyFocus id}]]].
    keyFocus := aSurface.
    "the selection goes before the keyboard enters (wl_data_device)"
    keyFocus isNil ifFalse: [server clipboard offerTo: keyFocus client].
    keyFocus isNil ifFalse: [(self keyboardsOf: keyFocus client) do: [:k | self enterKeyboard: k]]
  ]
  enterKeyboard: k [
    | w |
    w := WlWriter new.
    pressed do: [:code | w u32: code - 8].
    k send: 'enter' args: {server nextSerial. keyFocus id. w contents}.
    k send: 'modifiers' args: {server nextSerial. mods. 0. 0. 0}
  ]
  "--- keys from the output: a keysym name and code point, pressed or released"
  "input from the output: the events go out at once, not at the next frame"
  keyName: aName codepoint: cp pressed: down [ self basicKeyName: aName codepoint: cp pressed: down. server flushAll ]
  basicKeyName: aName codepoint: cp pressed: down [
    | name place code bit level |
    bit := WlKeymap modifierOf: aName.
    name := WlKeymap keysymName: aName codepoint: cp.
    name isNil ifTrue: [^self].
    place := keymap find: name.
    place isNil ifTrue: [
      down ifFalse: [^self].
      place := {keymap addExtra: name. 1}.
      keyboards do: [:k | k sendKeymap: keymap text]].
    code := place first. level := place at: 2.
    down
      ifTrue: [
        (pressed includes: code) ifTrue: [^self].
        (bit = 0 and: [self shortcut: name]) ifTrue: [^self].
        pressed add: code]
      ifFalse: [(pressed includes: code) ifFalse: [^self]. pressed remove: code].
    bit > 0
      ifTrue: [mods := down ifTrue: [mods bitOr: bit] ifFalse: [mods bitAnd: 255 - bit]. ^self sendKey: code down: down level: nil].
    self sendKey: code down: down level: level
  ]
  "the key event to the focused client; Shift and AltGr follow the level of the keysym for the time
   of the key (Control, Alt and Super stay as the user holds them)"
  sendKey: code down: down level: level [
    | want |
    keyFocus isNil ifTrue: [^self].
    want := mods.
    (level notNil and: [down]) ifTrue: [
      want := (want bitAnd: 255 - 1 - 128) bitOr: (level = 2 ifTrue: [1] ifFalse: [level = 3 ifTrue: [128] ifFalse: [0]])].
    (self keyboardsOf: keyFocus client) do: [:k |
      want = mods ifFalse: [k send: 'modifiers' args: {server nextSerial. want. 0. 0. 0}].
      k send: 'key' args: {server nextSerial. server time. code - 8. down ifTrue: [1] ifFalse: [0]}.
      (want ~= mods or: [level isNil]) ifTrue: [k send: 'modifiers' args: {server nextSerial. mods. 0. 0. 0}]]
  ]
  "a shortcut of the manager for a key pressed with the modifiers held: done, true"
  shortcut: aName [
    | ks action |
    (mods bitAnd: 64 + 8 + 4) = 0 ifTrue: [^false].
    ks := WindowManager keysymNamed: (aName = 'space' ifTrue: ['Space'] ifFalse: [aName]).
    ks isNil ifTrue: [^false].
    action := shortcuts at: {mods bitAnd: 1 + 4 + 8 + 64. ks} ifAbsent: [^false].
    (server shell respondsTo: action) ifTrue: [server shell perform: action].
    ^true
  ]
  "--- pointer from the output (output coordinates, buttons 1 left 2 middle 3 right)"
  "input from the output: the events go out at once, not at the next frame"
  pointerX: x y: y [ self basicPointerX: x y: y. server flushAll ]
  basicPointerX: x y: y [
    px := x. py := y.
    cursorView isNil ifFalse: [self moveCursor].
    drag notNil ifTrue: [^self dragTo: x y: y].
    grab isNil ifTrue: [self pointerFocusAt: x y: y].
    self motion
  ]
  "the surface under the pointer gets enter (and the previous one leave)"
  pointerFocusAt: x y: y [
    | v s part |
    v := server viewAtX: x y: y.
    part := v isNil ifTrue: [nil] ifFalse: [v framePartAtX: x y: y].
    server shell isNil ifFalse: [server shell frameHover: (part isNil ifTrue: [nil] ifFalse: [v window]) part: part].
    "on a frame the client has no pointer"
    s := (v isNil or: [part notNil]) ifTrue: [nil] ifFalse: [v surface].
    s == pointerFocus ifTrue: [^self].
    pointerFocus notNil ifTrue: [ | serial |
      serial := server nextSerial.
      (self pointersOf: pointerFocus client) do: [:p | p send: 'leave' args: {serial. pointerFocus id}. self frame: p]].
    pointerFocus := s.
    s isNil ifFalse: [ | serial l |
      serial := server nextSerial.
      l := self localOf: v.
      (self pointersOf: s client) do: [:p | p send: 'enter' args: {serial. s id. l first. l at: 2}. self frame: p]]
  ]
  "the pointer in the coordinates of the focused surface"
  localOf: aView [ | c | c := aView clip. ^{px - aView x + c left. py - aView y + c top} ]
  motion [
    | l |
    (pointerFocus isNil or: [pointerFocus view isNil]) ifTrue: [^self].
    l := self localOf: pointerFocus view.
    (self pointersOf: pointerFocus client) do: [:p | p send: 'motion' args: {server time. l first. l at: 2}. self frame: p]
  ]
  frame: p [ p version >= 5 ifTrue: [p send: 'frame' args: #()] ]
  WlSeat class >> buttonCode: b [ ^#(16r110 16r112 16r111) at: ((b max: 1) min: 3) ]
  "input from the output: the events go out at once, not at the next frame"
  button: b pressed: down [ self basicButton: b pressed: down. server flushAll ]
  basicButton: b pressed: down [
    | code serial |
    code := WlSeat buttonCode: b.
    down
      ifTrue: [
        (buttons includes: code) ifTrue: [^self].
        buttons add: code.
        self dismissPopupsAt: px y: py.
        grab isNil ifTrue: [grab := pointerFocus].
        self clickFocus.
        (pointerFocus isNil and: [framePress isNil and: [drag isNil]]) ifTrue: [^self pressFrameAtX: px y: py]]
      ifFalse: [
        (buttons includes: code) ifFalse: [^self].
        buttons remove: code.
        framePress notNil ifTrue: [^self releaseFrame]].
    serial := server nextSerial.
    down ifTrue: [lastPressSerial := serial].
    (drag notNil and: [down not]) ifTrue: [drag := nil. buttons isEmpty ifTrue: [grab := nil]. ^self endDrag].
    (grab notNil and: [grab view notNil]) ifTrue: [
      (self pointersOf: grab client) do: [:p | p send: 'button' args: {serial. server time. code. down ifTrue: [1] ifFalse: [0]}. self frame: p]].
    buttons isEmpty ifTrue: [grab := nil. self pointerFocusAt: px y: py]
  ]
  lastPressSerial [ ^lastPressSerial ]
  "--- the frames of server-side decorations: the title moves, the bars resize, the boxes act on release"
  pressFrameAtX: x y: y [
    | v part w o e |
    v := server viewAtX: x y: y.
    v isNil ifTrue: [^self].
    part := v framePartAtX: x y: y.
    part isNil ifTrue: [^self].
    w := v window.
    part == #title ifTrue: [^self startDrag: w kind: #move edges: 0].
    (part == #resize or: [part == #side]) ifTrue: [
      o := w outerBounds.
      e := part == #resize ifTrue: [2] ifFalse: [0].
      x < (o left + (o width // 4)) ifTrue: [e := e bitOr: 4].
      x >= (o right - (o width // 4)) ifTrue: [e := e bitOr: 8].
      ^self startDrag: w kind: #resize edges: (e = 0 ifTrue: [8] ifFalse: [e])].
    (#(#close #zoom #minimize) includes: part) ifFalse: [^self].
    framePress := {w. part}.
    w framePressed: part
  ]
  releaseFrame [
    | w box v |
    w := framePress first. box := framePress at: 2.
    framePress := nil.
    w framePressed: nil.
    v := server viewAtX: px y: py.
    (v notNil and: [(v respondsTo: #window) and: [v window == w and: [(v framePartAtX: px y: py) = box]]]) ifTrue: [server shell frameAction: box on: w].
    buttons isEmpty ifTrue: [grab := nil. self pointerFocusAt: px y: py]
  ]
  "click to focus: the window under the pointer"
  clickFocus [
    | v w |
    v := server viewAtX: px y: py.
    v isNil ifTrue: [^self].
    w := (v respondsTo: #window) ifTrue: [v window] ifFalse: [nil].
    (w notNil and: [w isKindOf: WlWindow]) ifTrue: [server shell focus: w]
  ]
  "grabbed popups not under the pointer are dismissed (the topmost first)"
  dismissPopupsAt: x y: y [
    | v |
    v := server viewAtX: x y: y.
    server shell popups reverse do: [:p |
      (p isGrabbed and: [v isNil or: [((v respondsTo: #window) and: [v window == p]) not]]) ifTrue: [p dismiss]]
  ]
  "axis: dx dy in wheel notches"
  "input from the output: the events go out at once, not at the next frame"
  axisX: dx y: dy [ self basicAxisX: dx y: dy. server flushAll ]
  basicAxisX: dx y: dy [
    pointerFocus isNil ifTrue: [^self].
    (self pointersOf: pointerFocus client) do: [:p |
      p version >= 5 ifTrue: [p send: 'axis_source' args: #(0)].
      dy = 0 ifFalse: [p send: 'axis' args: {server time. 0. dy * 10}].
      dx = 0 ifFalse: [p send: 'axis' args: {server time. 1. dx * 10}].
      self frame: p]
  ]
  "--- moves and resizes asked by a client (xdg_toplevel.move, resize) with the serial of a press"
  beginDrag: w kind: kind edges: e serial: s [
    "only during a press of the client's own window, with the serial of that press"
    (buttons notEmpty and: [s = lastPressSerial and: [grab notNil and: [grab client == w client and: [drag isNil]]]]) ifFalse: [^self].
    self startDrag: w kind: kind edges: e
  ]
  startDrag: w kind: kind edges: e [
    drag := {w. kind. e. px. py. w x. w y. w width. w height}.
    kind == #resize ifTrue: [w states add: #resizing. w reconfigure].
    "the client loses the pointer during the drag"
    pointerFocus notNil ifTrue: [ | serial |
      serial := server nextSerial.
      (self pointersOf: pointerFocus client) do: [:p | p send: 'leave' args: {serial. pointerFocus id}. self frame: p].
      pointerFocus := nil. grab := nil]
  ]
  dragTo: x y: y [
    | w dx dy e nw nh |
    w := drag first. dx := x - (drag at: 4). dy := y - (drag at: 5).
    (drag at: 2) == #move ifTrue: [^server shell moveWindow: w toX: (drag at: 6) + dx y: (drag at: 7) + dy].
    e := drag at: 3.
    "edges: 1 top, 2 bottom, 4 left, 8 right"
    nw := (drag at: 8) + ((e bitAnd: 8) > 0 ifTrue: [dx] ifFalse: [(e bitAnd: 4) > 0 ifTrue: [0 - dx] ifFalse: [0]]).
    nh := (drag at: 9) + ((e bitAnd: 2) > 0 ifTrue: [dy] ifFalse: [(e bitAnd: 1) > 0 ifTrue: [0 - dy] ifFalse: [0]]).
    w configure: (w constrain: {nw max: 1. nh max: 1})
  ]
  endDrag [
    server shell windows do: [:k | (k states includes: #resizing) ifTrue: [k states remove: #resizing. k reconfigure]].
    self pointerFocusAt: px y: py
  ]
  isDragging [ ^drag notNil ]
  "--- cursor"
  setCursor: anId hotspotX: hx y: hy serial: s from: aPointer [
    | surf |
    (pointerFocus notNil and: [pointerFocus client == aPointer client]) ifFalse: [^self].
    cursorView isNil ifFalse: [server damage: cursorView bounds. cursorView := nil].
    anId = 0 ifTrue: [cursor := nil. ^self].
    surf := aPointer client at: anId kind: WlSurfaceRes.
    surf isNil ifTrue: [^self].
    (surf role notNil and: [(surf role isKindOf: WlCursorRole) not]) ifTrue: [^aPointer fail: 0 text: 'the cursor surface has another role'].
    surf role isNil ifTrue: [surf role: (WlCursorRole surface: surf hotspotX: hx y: hy)] ifFalse: [surf role hotspotX: hx y: hy].
    cursor := surf.
    server output drawsCursor ifTrue: [cursorView := WlView surface: surf x: px - hx y: py - hy. server damage: cursorView bounds]
  ]
  cursorView [ ^cursorView ]
  moveCursor [
    server damage: cursorView bounds.
    cursorView moveToX: px - cursor role hotspotX y: py - cursor role hotspotY.
    server damage: cursorView bounds
  ]
  "the focus and grabs forget a surface that goes"
  forgetSurface: s [
    keyFocus == s ifTrue: [keyFocus := nil].
    pointerFocus == s ifTrue: [pointerFocus := nil].
    grab == s ifTrue: [grab := nil].
    cursor == s ifTrue: [cursor := nil. cursorView isNil ifFalse: [server damage: cursorView bounds. cursorView := nil]].
    (drag notNil and: [drag first surface == s]) ifTrue: [drag := nil]
  ]
]

WlServer extend [
  installSeat [
    seat := WlSeat server: self.
    self addGlobal: 'wl_seat' version: 7 class: WlSeatRes
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Character Descriptor Dictionary Object OrderedCollection Set String WindowManager WlResource WlServer WlSurfaceRes WlView WlWindow WlWriter WriteStream"
