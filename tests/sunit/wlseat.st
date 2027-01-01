"The seat of the Wayland compositor (epic #616, step 6; st/kernel/95-wlzseat.st): the keymap generated
 in Smalltalk and given in shared memory, keys of the focused window with the modifiers their level
 needs, a keysym the layout does not have put on a spare key code (the keymap sent again), held keys
 not repeated, the manager's shortcuts taken before clients, the keyboard following the focus, the
 pointer (enter, motion, buttons, click to focus, leave), a grabbed popup dismissed by a click
 outside, a cursor surface drawn by a headless output, a cursor surface with another role refused."
TestCase subclass: WlSeatTest [
  | output server clients |
  setUp [ clients := OrderedCollection new ]
  tearDown [ clients do: [:c | c close]. server isNil ifFalse: [server stop] ]
  serve: aName [
    output := WlHeadlessOutput width: 200 height: 120.
    server := WlServer listenOn: '/tmp/' , aName output: output.
    server beManual; background: 16r101010; start.
    ^server
  ]
  client [ | c | c := WlTestClient connect: server path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_seat'). c roundtrip. ^c ]
  seat [ ^server seat ]
  locked: aBlock [ ^server lock critical: aBlock ]
  keyboard: c [ | k | k := c send: 'get_keyboard' to: (c at: 'wl_seat') new: 'wl_keyboard' args: #(#new). c roundtrip. ^k ]
  pointer: c [ | p | p := c send: 'get_pointer' to: (c at: 'wl_seat') new: 'wl_pointer' args: #(#new). c roundtrip. ^p ]
  "a mapped toplevel of one colour: {surface. xdg_surface. toplevel}"
  window: c width: w height: h color: color [
    | s xt |
    s := c surface.
    xt := c toplevel: s title: 'w'.
    c commit: s; roundtrip.
    c attach: (c buffer: w height: h color: color) to: s; damageAll: s; commit: s; roundtrip.
    ^{s} , xt
  ]
  "the key events of a keyboard since mark: {key. state}"
  keysOf: k on: c from: mark [ ^(((c eventsNamed: 'key' on: k) copyFrom: mark + 1 to: (c eventsNamed: 'key' on: k) size) collect: [:m | {m arg: 3. m arg: 4}]) asArray ]
  press: aName cp: cp [ self locked: [self seat keyName: aName codepoint: cp pressed: true] ]
  release: aName cp: cp [ self locked: [self seat keyName: aName codepoint: cp pressed: false] ]
  testKeymapAndRepeatInfo [
    | c k text |
    self serve: 'wlk-keymap'.
    c := self client.
    (self expect: ((c eventsNamed: 'capabilities') first arg: 1)) to equal: 3.
    k := self keyboard: c.
    text := c keymap.
    (self expect: (text startsWith: 'xkb_keymap {')) to beTrue.
    (self expect: text last value) to equal: 0.
    (self expect: (WlKeymap codeOf: 'AC01' in: text)) to equal: 38.
    (self expect: (WlKeymap symbolsOf: 38 in: text)) to equal: 'a, A'.
    (self expect: (c eventsNamed: 'repeat_info' on: k) first args) to equal: #(25 600).
    "a French layout for everyone: the keymap is sent again"
    self locked: [self seat layout: #fr].
    c roundtrip.
    (self expect: (c eventsNamed: 'keymap' on: k) size) to equal: 2.
    (self expect: (WlKeymap symbolsOf: 38 in: c keymap)) to equal: 'q, Q'
  ]
  testKeysGoToTheFocusedWindow [
    | c k win mark |
    self serve: 'wlk-keys'.
    c := self client.
    k := self keyboard: c.
    win := self window: c width: 40 height: 30 color: 16rCC2211.
    c roundtrip.
    (self expect: ((c eventsNamed: 'enter' on: k) last arg: 2)) to equal: win first.
    mark := (c eventsNamed: 'key' on: k) size.
    self press: 'a' cp: 97. self release: 'a' cp: 97.
    c roundtrip.
    (self expect: (self keysOf: k on: c from: mark)) to equal: #(#(30 1) #(30 0)).
    "a held key pressed again (the host's repeat) is dropped"
    mark := (c eventsNamed: 'key' on: k) size.
    self press: 'b' cp: 98. self press: 'b' cp: 98. self release: 'b' cp: 98.
    c roundtrip.
    (self expect: (self keysOf: k on: c from: mark)) to equal: #(#(48 1) #(48 0)).
    "a capital: Shift for the time of the key, then the modifiers as they are"
    mark := (c eventsNamed: 'modifiers' on: k) size.
    self press: 'A' cp: 65.
    c roundtrip.
    (self expect: (((c eventsNamed: 'modifiers' on: k) copyFrom: mark + 1 to: (c eventsNamed: 'modifiers' on: k) size) collect: [:m | m arg: 2]) asArray) to equal: #(1 0).
    self release: 'A' cp: 65.
    "Control held is sent as it is"
    self press: 'Control_L' cp: 0.
    c roundtrip.
    (self expect: ((c eventsNamed: 'modifiers' on: k) last arg: 2)) to equal: 4.
    self release: 'Control_L' cp: 0.
    c roundtrip.
    (self expect: ((c eventsNamed: 'modifiers' on: k) last arg: 2)) to equal: 0
  ]
  "a character of the host's layout that the keymap does not have"
  testUnknownKeysymGetsASpareKeyCode [
    | c k mark |
    self serve: 'wlk-extra'.
    c := self client.
    k := self keyboard: c.
    self window: c width: 20 height: 20 color: 16rCC2211.
    mark := (c eventsNamed: 'key' on: k) size.
    self press: 'eacute' cp: 233. self release: 'eacute' cp: 233.
    c roundtrip.
    (self expect: (c eventsNamed: 'keymap' on: k) size) to equal: 2.
    (self expect: (WlKeymap symbolsOf: 200 in: c keymap)) to equal: 'eacute'.
    (self expect: (self keysOf: k on: c from: mark)) to equal: #(#(192 1) #(192 0)).
    "the same again: no new keymap"
    self press: 'eacute' cp: 233. self release: 'eacute' cp: 233.
    c roundtrip.
    (self expect: (c eventsNamed: 'keymap' on: k) size) to equal: 2.
    "a hostile name is replaced by its code point, or dropped"
    self press: 'x y' cp: 16r263A. self release: 'x y' cp: 16r263A.
    self press: 'bad name' cp: -1.
    c roundtrip.
    (self expect: (WlKeymap symbolsOf: 201 in: c keymap)) to equal: 'U263A'.
    (self expect: self seat keymap extras size) to equal: 2.
    "spare codes are bounded: the oldest is reused"
    1 to: WlKeymap maxExtras + 3 do: [:i | self locked: [self seat keymap addExtra: 'F' , i printString]].
    (self expect: self seat keymap extras size) to equal: WlKeymap maxExtras
  ]
  testShortcutsAreTheManagers [
    | c k a b mark |
    self serve: 'wlk-short'.
    c := self client.
    k := self keyboard: c.
    a := self window: c width: 20 height: 20 color: 16rCC2211.
    b := self window: c width: 20 height: 20 color: 16r1133CC.
    mark := (c eventsNamed: 'key' on: k) size.
    self press: 'Super_L' cp: 0. self press: 't' cp: 116. self release: 't' cp: 116. self release: 'Super_L' cp: 0.
    c roundtrip.
    (self expect: server shell policy workspace isTiling) to beTrue.
    "Super went to the client, t did not"
    (self expect: ((self keysOf: k on: c from: mark) collect: [:e | e first]) asArray) to equal: #(125 125).
    self press: 'Alt_L' cp: 0. self press: 'Tab' cp: 9. self release: 'Tab' cp: 9. self release: 'Alt_L' cp: 0.
    (self expect: (server shell focused toplevel id)) to equal: (a at: 3)
  ]
  testPointerEnterMotionButtonsAndClickFocus [
    | c p k a b enters |
    self serve: 'wlp-pointer'.
    c := self client.
    p := self pointer: c.
    k := self keyboard: c.
    a := self window: c width: 40 height: 30 color: 16rCC2211.
    b := self window: c width: 40 height: 30 color: 16r1133CC.
    "a at 44,44; b at 68,68 and focused"
    self locked: [self seat pointerX: 50 y: 50].
    c roundtrip.
    enters := c eventsNamed: 'enter' on: p.
    (self expect: {enters last arg: 2. enters last arg: 3. enters last arg: 4}) to equal: {a first. 6. 6}.
    self locked: [self seat pointerX: 51 y: 52].
    c roundtrip.
    (self expect: {(c eventsNamed: 'motion' on: p) last arg: 2. (c eventsNamed: 'motion' on: p) last arg: 3}) to equal: #(7 8).
    (self expect: (c eventsNamed: 'frame' on: p) notEmpty) to beTrue.
    "a click focuses the window under the pointer"
    self locked: [self seat button: 1 pressed: true. self seat button: 1 pressed: false].
    c roundtrip.
    (self expect: server shell focused toplevel id) to equal: (a at: 3).
    (self expect: ((c eventsNamed: 'enter' on: k) last arg: 2)) to equal: a first.
    (self expect: ((c eventsNamed: 'button' on: p) collect: [:m | {m arg: 3. m arg: 4}]) asArray) to equal: #(#(16r110 1) #(16r110 0)).
    "out of every window: leave"
    self locked: [self seat pointerX: 190 y: 110].
    c roundtrip.
    (self expect: ((c eventsNamed: 'leave' on: p) last arg: 2)) to equal: a first.
    "a release without a press is dropped"
    self locked: [self seat button: 3 pressed: false].
    c roundtrip.
    (self expect: (c eventsNamed: 'button' on: p) size) to equal: 2
  ]
  testClickOutsideDismissesAGrabbedPopup [
    | c p win pos ps pxs pop |
    self serve: 'wlp-popup'.
    c := self client.
    p := self pointer: c.
    win := self window: c width: 60 height: 40 color: 16rCC2211.
    pos := c send: 'create_positioner' to: (c at: 'xdg_wm_base') new: 'xdg_positioner' args: #(#new).
    c send: 'set_size' to: pos args: #(30 20); send: 'set_anchor_rect' to: pos args: #(0 0 10 10).
    ps := c surface.
    pxs := c send: 'get_xdg_surface' to: (c at: 'xdg_wm_base') new: 'xdg_surface' args: {#new. ps}.
    pop := c send: 'get_popup' to: pxs new: 'xdg_popup' args: {#new. win at: 2. pos}.
    c send: 'grab' to: pop args: {c at: 'wl_seat'. 0}.
    c commit: ps; roundtrip.
    c attach: (c buffer: 30 height: 20 color: 16r22AA22) to: ps; damageAll: ps; commit: ps; roundtrip.
    "a click inside the popup keeps it"
    self locked: [self seat pointerX: (server shell popups first x + 2) y: (server shell popups first y + 2). self seat button: 1 pressed: true. self seat button: 1 pressed: false].
    c roundtrip.
    (self expect: (c eventsNamed: 'popup_done' on: pop) size) to equal: 0.
    self locked: [self seat pointerX: 190 y: 110. self seat button: 1 pressed: true. self seat button: 1 pressed: false].
    c roundtrip.
    (self expect: (c eventsNamed: 'popup_done' on: pop) size) to equal: 1
  ]
  testMoveAndResizeFollowThePointer [
    | c p a serial |
    self serve: 'wlp-drag'.
    c := self client.
    p := self pointer: c.
    a := self window: c width: 40 height: 30 color: 16rCC2211.
    "a at 44,44"
    self locked: [self seat pointerX: 50 y: 50. self seat button: 1 pressed: true].
    c roundtrip.
    serial := (c eventsNamed: 'button' on: p) last arg: 1.
    "a wrong serial is ignored"
    c send: 'move' to: (a at: 3) args: {c at: 'wl_seat'. serial + 1000}.
    c roundtrip.
    (self expect: self seat isDragging) to beFalse.
    c send: 'move' to: (a at: 3) args: {c at: 'wl_seat'. serial}.
    c roundtrip.
    (self expect: self seat isDragging) to beTrue.
    (self expect: ((c eventsNamed: 'leave' on: p) last arg: 2)) to equal: a first.
    self locked: [self seat pointerX: 70 y: 60].
    (self expect: {server shell windows first x. server shell windows first y}) to equal: #(64 54).
    self locked: [self seat button: 1 pressed: false].
    c roundtrip.
    (self expect: self seat isDragging) to beFalse.
    "a resize from the bottom right edge (10): configured with the new size, resizing while it lasts"
    self locked: [self seat button: 1 pressed: true].
    c roundtrip.
    serial := (c eventsNamed: 'button' on: p) last arg: 1.
    c send: 'resize' to: (a at: 3) args: {c at: 'wl_seat'. serial. 10}.
    c roundtrip.
    self locked: [self seat pointerX: 90 y: 80].
    c roundtrip.
    (self expect: (((c eventsNamed: 'configure' on: (a at: 3)) last args) first: 2) asArray) to equal: #(60 50).
    self locked: [self seat button: 1 pressed: false].
    c roundtrip.
    (self expect: (server shell windows first states includes: #resizing)) to beFalse
  ]
  testCursorSurface [
    | c p win cs serial |
    self serve: 'wlp-cursor'.
    c := self client.
    p := self pointer: c.
    win := self window: c width: 60 height: 40 color: 16rCC2211.
    self locked: [self seat pointerX: 50 y: 50].
    c roundtrip.
    serial := (c eventsNamed: 'enter' on: p) last arg: 1.
    cs := c surface.
    c attach: (c buffer: 4 height: 4 color: 16rFFFFFF) to: cs; damageAll: cs; commit: cs.
    c send: 'set_cursor' to: p args: {serial. cs. 1. 1}.
    c roundtrip.
    self locked: [server composeFrame].
    (self expect: (output form pixelAtX: 49 y: 49)) to equal: 16rFFFFFF.
    self locked: [self seat pointerX: 60 y: 50. server composeFrame].
    (self expect: (output form pixelAtX: 49 y: 49)) to equal: 16rCC2211.
    (self expect: (output form pixelAtX: 59 y: 49)) to equal: 16rFFFFFF.
    (self expect: output form bits = server fullComposition bits) to beTrue.
    "a surface with another role cannot be a cursor"
    c send: 'set_cursor' to: p args: {serial. win first. 0. 0}.
    c roundtrip.
    (self expect: c error) to equal: {p. 0. 'wayland: the cursor surface has another role'}
  ]
  "the focused window goes while the policy already names the next one (the most recent focus):
   the keyboard still moves to it, with its activated state (found by tests/wayland/run.sh, step 10)"
  testKeyboardFollowsTheFocusWhenTheFocusedWindowGoes [
    | a b wa wb ka |
    self serve: 'wlk-goes'.
    a := self client. ka := self keyboard: a.
    wa := self window: a width: 40 height: 30 color: 16rAA0000.
    b := self client. self keyboard: b.
    wb := self window: b width: 40 height: 30 color: 16r00AA00.
    (self expect: (self locked: [self seat keyFocus == (server shell windows at: 2) surface])) to beTrue.
    b destroy: (wb at: 3); roundtrip.
    (self expect: (self locked: [server shell windows size])) to equal: 1.
    (self expect: (self locked: [self seat keyFocus == server shell windows first surface])) to beTrue.
    (self expect: (self locked: [server shell windows first states includes: #activated])) to beTrue.
    a roundtrip.
    (self expect: (a eventsNamed: 'enter' on: ka) size) to equal: 2
  ]
]
