"Server-side decorations of the Wayland compositor (epic #616, step 7; st/kernel/95-wlshell.st):
 xdg-decoration negotiated (server-side by default, client-side on request, back to client-side when
 the decoration object goes), its errors, Monolithe frames (WmFrame, shared with the X11 manager)
 composed around the window geometry with the damage-only path equal to a full composition, a title
 or focus change repainting only the title tab, the boxes (close, zoom) and the title drag, and
 fullscreen without a frame."
TestCase subclass: WlDecorationTest [
  | output server clients |
  setUp [ clients := OrderedCollection new ]
  tearDown [ clients do: [:c | c close]. server isNil ifFalse: [server stop] ]
  serve: aName [
    output := WlHeadlessOutput width: 400 height: 300.
    server := WlServer listenOn: '/tmp/' , aName output: output.
    server beManual; background: 16r101010; start.
    ^server
  ]
  client [ | c | c := WlTestClient connect: server path. clients add: c. c bindAll: #('wl_compositor' 'wl_shm' 'xdg_wm_base' 'wl_seat' 'zxdg_decoration_manager_v1'). c roundtrip. ^c ]
  locked: aBlock [ ^server lock critical: aBlock ]
  compose [ self locked: [server composeFrame] ]
  style [ ^server shell frameStyle ]
  "a toplevel with a decoration object (before its first commit), then mapped:
   {surface. xdg_surface. toplevel. decoration}"
  decorated: c width: w height: h color: color [
    | s xt d |
    s := c surface.
    xt := c toplevel: s title: 'decorated'.
    d := c send: 'get_toplevel_decoration' to: (c at: 'zxdg_decoration_manager_v1') new: 'zxdg_toplevel_decoration_v1' args: {#new. xt at: 2}.
    c commit: s; roundtrip.
    c attach: (c buffer: w height: h color: color) to: s; damageAll: s; commit: s; roundtrip.
    ^{s} , xt , {d}
  ]
  windowOf: aToplevel [ ^server shell windows detect: [:w | w toplevel id = aToplevel] ]
  assertIncrementalIsFull [ (self expect: output form bits = server fullComposition bits) to beTrue ]
  "a click at an output point"
  clickX: x y: y [ self locked: [server seat pointerX: x y: y. server seat button: 1 pressed: true. server seat button: 1 pressed: false] ]
  testServerSideByDefaultClientSideOnRequest [
    <timeout: 60000>
    | c a w o |
    self serve: 'wld-mode'.
    c := self client.
    a := self decorated: c width: 60 height: 40 color: 16rCC2211.
    (self expect: ((c eventsNamed: 'configure' on: (a at: 4)) collect: [:m | m arg: 1]) asArray) to equal: #(2).
    w := self windowOf: (a at: 3).
    (self expect: w hasFrame) to beTrue.
    o := w outerBounds.
    (self expect: {o width. o height}) to equal: {60 + self style left + self style right. 40 + self style top + self style bottom}.
    (self expect: w view bounds) to equal: o.
    self compose.
    (self expect: (output form pixelAtX: w x y: w y)) to equal: 16rCC2211.
    (self expect: (output form pixelAtX: o left y: o top + self style titleHeight)) to equal: self style ink.
    self assertIncrementalIsFull.
    "client-side on request: no frame, the damage repaints what it covered"
    c send: 'set_mode' to: (a at: 4) args: #(1); roundtrip.
    (self expect: ((c eventsNamed: 'configure' on: (a at: 4)) last arg: 1)) to equal: 1.
    (self expect: w hasFrame) to beFalse.
    (self expect: w view bounds) to equal: (Rect x: w x y: w y width: 60 height: 40).
    self compose.
    self assertIncrementalIsFull.
    c send: 'unset_mode' to: (a at: 4) args: #(); roundtrip.
    (self expect: w hasFrame) to beTrue.
    "the decoration object goes: client-side again"
    c destroy: (a at: 4); roundtrip.
    (self expect: w hasFrame) to beFalse.
    self compose.
    self assertIncrementalIsFull
  ]
  testDecorationErrors [
    <timeout: 60000>
    | c a s xt |
    self serve: 'wld-errors'.
    c := self client.
    a := self decorated: c width: 20 height: 20 color: 16rCC2211.
    c send: 'set_mode' to: (a at: 4) args: #(7); roundtrip.
    (self expect: c error) to equal: {a at: 4. 3. 'wayland: invalid mode'}.
    "a second decoration"
    c := self client.
    a := self decorated: c width: 20 height: 20 color: 16rCC2211.
    c send: 'get_toplevel_decoration' to: (c at: 'zxdg_decoration_manager_v1') new: 'zxdg_toplevel_decoration_v1' args: {#new. a at: 3}.
    c roundtrip.
    (self expect: (c error at: 2)) to equal: 1.
    "after a buffer"
    c := self client.
    s := c surface.
    xt := c toplevel: s title: 'late'.
    c commit: s; roundtrip.
    c attach: (c buffer: 20 height: 20 color: 16rCC2211) to: s; damageAll: s; commit: s; roundtrip.
    c send: 'get_toplevel_decoration' to: (c at: 'zxdg_decoration_manager_v1') new: 'zxdg_toplevel_decoration_v1' args: {#new. xt at: 2}.
    c roundtrip.
    (self expect: (c error at: 2)) to equal: 0.
    "the toplevel destroyed before its decoration"
    c := self client.
    a := self decorated: c width: 20 height: 20 color: 16rCC2211.
    c destroy: (a at: 3); roundtrip.
    (self expect: c error first) to equal: (a at: 4).
    (self expect: (c error at: 2)) to equal: 2
  ]
  "a title or focus change repaints the title tab only"
  testTitleAndFocusRepaintTheTab [
    <timeout: 60000>
    | c a b wa o tab |
    self serve: 'wld-tab'.
    c := self client.
    a := self decorated: c width: 120 height: 60 color: 16rCC2211.
    wa := self windowOf: (a at: 3).
    self compose.
    o := wa outerBounds.
    tab := Rect x: o left y: o top width: o width height: self style titleHeight.
    c send: 'set_title' to: (a at: 3) args: #('renamed'); roundtrip.
    self compose.
    (self expect: wa frame title) to equal: 'renamed'.
    (self expect: (output lastRects allSatisfy: [:r | (r intersect: tab) = r])) to beTrue.
    self assertIncrementalIsFull.
    "another window takes the focus: the first one's tab is repainted inactive"
    b := self decorated: c width: 40 height: 30 color: 16r1133CC.
    self compose.
    (self expect: wa frame isActive) to beFalse.
    self assertIncrementalIsFull
  ]
  testBoxesAndTitleDrag [
    <timeout: 60000>
    | c a w o boxes close zoom x0 i |
    self serve: 'wld-boxes'.
    c := self client.
    a := self decorated: c width: 150 height: 60 color: 16rCC2211.
    w := self windowOf: (a at: 3).
    o := w outerBounds.
    boxes := self style boxesIn: w frame tabWidth zoom: w frame zoom.
    close := (boxes detect: [:b | b first = #close]) at: 2.
    "the title drags the window, the pointer not given to the client"
    x0 := w x.
    self locked: [server seat pointerX: o left + (w frame tabWidth // 2) y: o top + 2. server seat button: 1 pressed: true].
    self locked: [server seat pointerX: o left + (w frame tabWidth // 2) + 30 y: o top + 12. server seat button: 1 pressed: false].
    c roundtrip.
    (self expect: w x) to equal: x0 + 30.
    (self expect: (c eventsNamed: 'button') isEmpty) to beTrue.
    o := w outerBounds.
    "zoom: maximized in the work area, the client asked for the size inside the frame"
    zoom := boxes detect: [:b | b first = #zoom] ifNone: [nil].
    zoom isNil ifFalse: [
      self clickX: o left + ((zoom at: 2) left + 2) y: o top + ((zoom at: 2) top + 2).
      c roundtrip.
      i := w insets.
      (self expect: (w states includes: #maximized)) to beTrue.
      (self expect: (((c eventsNamed: 'configure' on: (a at: 3)) last args first: 2) asArray)) to equal: {400 - i first - (i at: 3). 300 - (i at: 2) - (i at: 4)}.
      (self expect: {w x. w y}) to equal: {i first. i at: 2}.
      o := w outerBounds].
    "close: released over the box"
    self clickX: o left + (close left + 2) y: o top + (close top + 2).
    c roundtrip.
    (self expect: (c eventsNamed: 'close' on: (a at: 3)) size) to equal: 1
  ]
  testFullscreenHasNoFrame [
    <timeout: 60000>
    | c a w |
    self serve: 'wld-full'.
    c := self client.
    a := self decorated: c width: 50 height: 40 color: 16rCC2211.
    w := self windowOf: (a at: 3).
    c send: 'set_fullscreen' to: (a at: 3) args: #(0); roundtrip.
    (self expect: w hasFrame) to beFalse.
    (self expect: w insets) to equal: #(0 0 0 0).
    (self expect: (((c eventsNamed: 'configure' on: (a at: 3)) last args first: 2) asArray)) to equal: #(400 300).
    self compose.
    self assertIncrementalIsFull.
    c send: 'unset_fullscreen' to: (a at: 3) args: #(); roundtrip.
    (self expect: w hasFrame) to beTrue.
    self compose.
    self assertIncrementalIsFull
  ]
]
