"The compositor nested in another one (epic #616, step 8; st/kernel/95-wlznested.st). The host is
 this compositor itself on a headless output (the same code GNOME's mutter sees): the nested output
 is a window of the host, its frames reach the host's output by damaged rectangles, the host's
 pointer and keys drive the nested seat, closing the host window stops it; the host keymap parser
 on GNOME's xkbcomp format, with hostile input."
TestCase subclass: WlNestedTest [
  | hostOut host nestedOut nested clients |
  setUp [ clients := OrderedCollection new ]
  tearDown [
    clients do: [:c | c close].
    nested isNil ifFalse: [nested stop].
    host isNil ifFalse: [host stop]
  ]
  "a host on a 400 x 300 headless output, the nested compositor 160 x 100 in one of its windows"
  serve: aName [
    hostOut := WlHeadlessOutput width: 400 height: 300.
    host := WlServer listenOn: '/tmp/' , aName , '-host' output: hostOut.
    host beManual; background: 16r101010; start.
    nestedOut := WlNestedOutput connectTo: host path width: 160 height: 100 title: 'nested'.
    nested := WlServer listenOn: '/tmp/' , aName output: nestedOut.
    nested beManual; background: 16r203040; start.
    nestedOut attach: nested.
    "the first frame maps the host window"
    self composeNested
  ]
  client [ | c | c := WlTestClient connect: nested path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_seat'). c roundtrip. ^c ]
  hostWindow [ ^host shell windows detect: [:w | w title = 'nested'] ifNone: [nil] ]
  "waits (virtual time) until aBlock is true"
  waitFor: aBlock [ | n | n := 0. [aBlock value or: [n > 2000]] whileFalse: [(Delay forMilliseconds: 1) wait. n := n + 1]. ^aBlock value ]
  composeNested [ nested lock critical: [nested composeFrame] ]
  composeHost [ host lock critical: [host composeFrame] ]
  hostPixelAtX: x y: y [ | w | w := self hostWindow. ^hostOut form pixelAtX: w x + x y: w y + y ]
  testOutputIsAHostWindow [
    | w c s xt |
    self serve: 'wln-out'.
    (self expect: (self waitFor: [self hostWindow notNil and: [self hostWindow isMapped]])) to beTrue.
    w := self hostWindow.
    (self expect: {w width. w height}) to equal: #(160 100).
    (self expect: w minSize) to equal: #(160 100).
    self composeNested.
    (self expect: (self waitFor: [self composeHost. (self hostPixelAtX: 5 y: 5) = 16r203040])) to beTrue.
    "a client of the nested compositor reaches the host's output"
    c := self client.
    s := c surface. xt := c toplevel: s title: 'inner'.
    c commit: s; roundtrip.
    c attach: (c buffer: 30 height: 20 color: 16rCC2211) to: s; damageAll: s; commit: s; roundtrip.
    self composeNested.
    (self expect: (self waitFor: [self composeHost. (self hostPixelAtX: nested shell windows first x + 2 y: nested shell windows first y + 2) = 16rCC2211])) to beTrue.
    (self expect: nestedOut log) to equal: OrderedCollection new
  ]
  testHostInputDrivesTheNestedSeat [
    | c s xt w k p iw |
    self serve: 'wln-input'.
    self waitFor: [self hostWindow notNil and: [self hostWindow isMapped]].
    c := self client.
    k := c send: 'get_keyboard' to: (c at: 'wl_seat') new: 'wl_keyboard' args: #(#new).
    p := c send: 'get_pointer' to: (c at: 'wl_seat') new: 'wl_pointer' args: #(#new).
    s := c surface. xt := c toplevel: s title: 'inner'.
    c commit: s; roundtrip.
    c attach: (c buffer: 30 height: 20 color: 16rCC2211) to: s; damageAll: s; commit: s; roundtrip.
    iw := nested shell windows first.
    w := self hostWindow.
    "the host's pointer over the inner window"
    host lock critical: [host seat pointerX: w x + iw x + 3 y: w y + iw y + 4].
    (self expect: (self waitFor: [c roundtrip. (c eventsNamed: 'enter' on: p) notEmpty])) to beTrue.
    (self expect: {(c eventsNamed: 'enter' on: p) last arg: 3. (c eventsNamed: 'enter' on: p) last arg: 4}) to equal: #(3 4).
    "a key typed on the host: its keysym, through the host keymap, to the inner client"
    (self expect: (self waitFor: [nestedOut hostKeymap notNil])) to beTrue.
    host lock critical: [host seat keyName: 'a' codepoint: 97 pressed: true. host seat keyName: 'a' codepoint: 97 pressed: false].
    (self expect: (self waitFor: [c roundtrip. (c eventsNamed: 'key' on: k) size >= 2])) to beTrue.
    (self expect: (((c eventsNamed: 'key' on: k) collect: [:m | {m arg: 3. m arg: 4}]) asArray)) to equal: #(#(30 1) #(30 0)).
    "a click on the host reaches the inner client"
    host lock critical: [host seat button: 1 pressed: true. host seat button: 1 pressed: false].
    (self expect: (self waitFor: [c roundtrip. (c eventsNamed: 'button' on: p) size >= 2])) to beTrue
  ]
  testClosingTheHostWindowStopsTheCompositor [
    self serve: 'wln-close'.
    self waitFor: [self hostWindow notNil and: [self hostWindow isMapped]].
    host lock critical: [self hostWindow close].
    (self expect: (self waitFor: [nested isRunning not])) to beTrue.
    (self expect: nestedOut isOpen) to beFalse.
    (self expect: nestedOut log last) to equal: 'window closed'
  ]
  gnomeKeymap [
    ^'xkb_keymap {
xkb_keycodes "evdev+aliases(azerty)" {
	minimum = 8;
	maximum = 255;
	<ESC>                = 9;
	<AE01>               = 10;
	<AD01>               = 24;
	<AC01>               = 38;
	<LFSH>               = 50;
	indicator 1 = "Caps Lock";
	alias <AC12>         = <BKSL>;
};
xkb_types "complete" {
	virtual_modifiers NumLock,Alt,LevelThree;
	type "ONE_LEVEL" {
		modifiers= none;
		level_name[Level1]= "Any";
	};
};
xkb_symbols "pc+fr+inet(evdev)" {
	name[Group1]="French";
	key <ESC>                {	[          Escape ] };
	key <AE01>               {
		type= "FOUR_LEVEL_SEMIALPHABETIC",
		symbols[Group1]= [       ampersand,               1,     onesuperior,      exclamdown ]
	};
	key <AD01>               {
		type= "FOUR_LEVEL_SEMIALPHABETIC",
		symbols[Group1]= [               a,               A,              ae,              AE ]
	};
	key <AC01>               {	[               q,               Q,              at,     Greek_OMEGA ] };
	key <LFSH>               {	[         Shift_L ] };
};
};'
  ]
  testHostKeymapOfGnome [
    | km |
    km := WlHostKeymap fromText: self gnomeKeymap.
    (self expect: km size) to equal: 5.
    (self expect: (km keysymOf: 24 shift: false altGr: false lock: false)) to equal: 'a'.
    (self expect: (km keysymOf: 24 shift: true altGr: false lock: false)) to equal: 'A'.
    (self expect: (km keysymOf: 24 shift: false altGr: true lock: false)) to equal: 'ae'.
    (self expect: (km keysymOf: 24 shift: false altGr: false lock: true)) to equal: 'A'.
    (self expect: (km keysymOf: 10 shift: false altGr: false lock: false)) to equal: 'ampersand'.
    (self expect: (km keysymOf: 10 shift: true altGr: false lock: false)) to equal: '1'.
    "caps lock does not shift what is not a letter"
    (self expect: (km keysymOf: 10 shift: false altGr: false lock: true)) to equal: 'ampersand'.
    (self expect: (km keysymOf: 9 shift: true altGr: true lock: false)) to equal: 'Escape'.
    (self expect: (km keysymOf: 38 shift: false altGr: true lock: false)) to equal: 'at'.
    (self expect: (km symsOf: 51)) to beNil.
    "our own keymap reads back"
    km := WlHostKeymap fromText: (WlKeymap layout: #fr) text.
    (self expect: (km keysymOf: 38 shift: true altGr: false lock: false)) to equal: 'Q'
  ]
  "truncated, garbage, huge: a table (maybe empty), never an error"
  testHostKeymapHostile [
    | t |
    #('' 'xkb_keycodes' 'xkb_keycodes { <A' 'xkb_keycodes { <AB> = 99999999999; }; xkb_symbols { key <AB> { [ a ] }; };'
      'xkb_symbols { key <' 'xkb_keycodes { <AB> = 30; }; xkb_symbols { key <AB> { [ , , , ] }; };') do: [:s |
      (self expect: (WlHostKeymap fromText: s) size) to beAtMost: 1].
    t := WriteStream on: String new.
    t nextPutAll: 'xkb_keycodes {'.
    1 to: 3000 do: [:i | t nextPutAll: ' <K'; print: i; nextPutAll: '> = '; print: i \\ 248 + 8; nextPutAll: ';'].
    t nextPutAll: ' }; xkb_symbols {'.
    1 to: 3000 do: [:i | t nextPutAll: ' key <K'; print: i; nextPutAll: '> { [ s'; print: i; nextPutAll: ' ] };'].
    t nextPutAll: ' };'.
    (self expect: (WlHostKeymap fromText: t contents) size) to beAtMost: 256
  ]
]
