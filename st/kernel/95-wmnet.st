"Extended Window Manager Hints in the window manager (epic #560, step 6; docs/wm.md; the file name says _NET_): what modern
 applications, panels and tools (wmctrl, xdotool, xprop) expect of a manager.

 - Root: _NET_SUPPORTED, _NET_SUPPORTING_WM_CHECK (the manager's own window, named), _NET_CLIENT_LIST
   (mapping order) and _NET_CLIENT_LIST_STACKING (bottom to top), _NET_ACTIVE_WINDOW, _NET_WORKAREA
   (the screen less the struts of the docks).
 - Clients: _NET_WM_NAME (UTF-8, step 3), _NET_WM_VISIBLE_NAME (written when the shown title differs),
   _NET_WM_WINDOW_TYPE (dock and desktop windows are not framed; splash and notification windows have
   no decoration), _NET_WM_STATE (fullscreen above everything, maximized in the work area, hidden,
   above and below as layers, demands attention, modal, skip taskbar and pager, sticky), struts,
   _NET_FRAME_EXTENTS and _NET_REQUEST_FRAME_EXTENTS, _NET_WM_PID and WM_CLIENT_MACHINE (killing by
   pid on this host only), _NET_WM_USER_TIME (a window mapped with time 0, or older than the focused
   window's last input, does not take the focus), _NET_WM_ICON (bounded, scaled to the title height),
   _MOTIF_WM_HINTS (no decorations: GTK header bars draw their own).
 - Messages: _NET_ACTIVE_WINDOW, _NET_CLOSE_WINDOW, _NET_WM_STATE, _NET_MOVERESIZE_WINDOW,
   _NET_WM_MOVERESIZE (client-side decorations move and resize through the manager),
   _NET_RESTACK_WINDOW, _NET_WM_PING (a client that does not answer within the desktop's
   unresponsiveMicros is shown not responding; its close box then kills it, confirmed).
 Every property read has a maximum length; a malformed value is ignored for that client (logged once
 per client and property), never fatal."

"No frame at all: undecorated and fullscreen clients (offsets 0, nothing painted)"
WmFrameStyle subclass: WmBareStyle [
  left [ ^0 ]
  top [ ^0 ]
  right [ ^0 ]
  bottom [ ^0 ]
  titleHeight [ ^0 ]
  isBare [ ^true ]
]

"Decoders of the EWMH and Motif properties a client sets (untrusted: every count bounded by what is
 there and by a limit; a malformed value raises X11Error); class side so that the fuzzer reaches them"
Object subclass: WmProperties [
  "_NET_WM_STRUT_PARTIAL, else _NET_WM_STRUT: {left. right. top. bottom} (nil: none)"
  WmProperties class >> strut: strutCards partial: partialCards [
    | v |
    v := partialCards size >= 4 ifTrue: [partialCards] ifFalse: [strutCards].
    v size >= 4 ifFalse: [^nil].
    ^((1 to: 4) collect: [:i | (v at: i) min: 100000]) asArray
  ]
  "_MOTIF_WM_HINTS {flags. functions. decorations…}: flags bit 1 says the decorations field counts"
  WmProperties class >> isUndecorated: cards [ ^cards size >= 3 and: [(cards first bitAnd: 2) ~= 0 and: [(cards at: 3) = 0]] ]
  "_NET_WM_ICON: {width. height. ARGB…}+; the icon nearest the side, scaled to side × side (nearest
   pixel, on the desk colour: no transparency); nil when there is none"
  WmProperties class >> icon: v side: side desk: desk [
    | i bestW bestH bestAt |
    (side between: 1 and: 256) ifFalse: [^X11Error new signal: 'wm: icon side out of range'].
    i := 1.
    [i + 1 <= v size] whileTrue: [ | w h |
      w := v at: i. h := v at: i + 1.
      ((w between: 1 and: WindowManager maxIconSide) and: [h between: 1 and: WindowManager maxIconSide])
        ifFalse: [^X11Error new signal: 'wm: icon size out of range'].
      w * h > (v size - i - 1) ifTrue: [^X11Error new signal: 'wm: icon longer than its property'].
      (bestW isNil or: [(w - side) abs < (bestW - side) abs]) ifTrue: [bestW := w. bestH := h. bestAt := i + 2].
      i := i + 2 + (w * h)].
    bestW isNil ifTrue: [^nil].
    ^self scale: v at: bestAt width: bestW height: bestH to: side desk: desk
  ]
  WmProperties class >> scale: v at: start width: w height: h to: side desk: desk [
    | f bits |
    f := Form width: side height: side color: desk.
    bits := f bits.
    0 to: side - 1 do: [:y | 0 to: side - 1 do: [:x | | argb k |
      argb := v at: start + ((y * h // side) * w) + (x * w // side).
      k := y * side + x * 4 + 1.
      "opaque enough: the pixel, else the desk (no blending)"
      (argb bitShift: -24) >= 128 ifTrue: [
        bits at: k put: (argb bitAnd: 255); at: k + 1 put: ((argb bitShift: -8) bitAnd: 255); at: k + 2 put: ((argb bitShift: -16) bitAnd: 255)]]].
    ^f
  ]
]

WmClient extend [
  "_NET_WM_WINDOW_TYPE: #normal #dialog #utility #splash #dock #desktop #notification #toolbar"
  windowType [ ^windowType ]
  windowType: aSymbol [ windowType := aSymbol ]
  isDock [ ^windowType == #dock or: [windowType == #desktop] ]
  "_NET_WM_STATE, as symbols (#fullscreen #maximizedVert #maximizedHorz #hidden #above #below
   #demandsAttention #modal #skipTaskbar #skipPager #sticky)"
  netStates [ ^netStates ]
  isFullscreen [ ^netStates includes: #fullscreen ]
  "{left. right. top. bottom} reserved at the screen edges (nil: none)"
  strut [ ^strut ]
  strut: anArray [ strut := anArray ]
  pid [ ^pid ]
  pid: n [ pid := n ]
  "WM_CLIENT_MACHINE (nil: not given)"
  machine [ ^machine ]
  machine: aString [ machine := aString ]
  "_NET_WM_USER_TIME (nil: not given; 0: do not focus on map)"
  userTime [ ^userTime ]
  userTime: n [ userTime := n ]
  "_NET_WM_ICON scaled to the title height (a Form; nil: none)"
  icon [ ^icon ]
  icon: aForm [ icon := aForm ]
  "_MOTIF_WM_HINTS asked for no decorations"
  isUndecorated [ ^undecorated ]
  undecorated: aBool [ undecorated := aBool ]
  "the time of the ping waiting for its answer (nil: none)"
  pingTime [ ^pingTime ]
  pingTime: ms [ pingTime := ms ]
  isUnresponsive [ ^unresponsive ]
  unresponsive: aBool [ unresponsive := aBool ]
]

WindowManager extend [
  WindowManager class >> netTypes [
    ^#(#normal 'NORMAL' #dialog 'DIALOG' #utility 'UTILITY' #splash 'SPLASH' #dock 'DOCK' #desktop 'DESKTOP'
       #notification 'NOTIFICATION' #toolbar 'TOOLBAR')
  ]
  WindowManager class >> netStateNames [
    ^#(#fullscreen 'FULLSCREEN' #maximizedVert 'MAXIMIZED_VERT' #maximizedHorz 'MAXIMIZED_HORZ' #hidden 'HIDDEN'
       #above 'ABOVE' #below 'BELOW' #demandsAttention 'DEMANDS_ATTENTION' #modal 'MODAL' #skipTaskbar 'SKIP_TASKBAR'
       #skipPager 'SKIP_PAGER' #sticky 'STICKY')
  ]
  WindowManager class >> netAtomNames [
    | r |
    r := OrderedCollection withAll: #('_NET_SUPPORTED' '_NET_SUPPORTING_WM_CHECK' '_NET_CLIENT_LIST' '_NET_CLIENT_LIST_STACKING'
      '_NET_ACTIVE_WINDOW' '_NET_WORKAREA' '_NET_WM_VISIBLE_NAME' '_NET_WM_WINDOW_TYPE' '_NET_WM_STATE' '_NET_WM_STRUT'
      '_NET_WM_STRUT_PARTIAL' '_NET_FRAME_EXTENTS' '_NET_REQUEST_FRAME_EXTENTS' '_NET_WM_PID' '_NET_WM_USER_TIME'
      '_NET_WM_ICON' '_NET_CLOSE_WINDOW' '_NET_MOVERESIZE_WINDOW' '_NET_WM_MOVERESIZE' '_NET_RESTACK_WINDOW'
      '_NET_WM_PING' '_MOTIF_WM_HINTS' '_NET_NUMBER_OF_DESKTOPS' '_NET_CURRENT_DESKTOP' '_NET_DESKTOP_NAMES' '_NET_WM_DESKTOP').
    2 to: self netTypes size by: 2 do: [:i | r add: '_NET_WM_WINDOW_TYPE_' , (self netTypes at: i)].
    2 to: self netStateNames size by: 2 do: [:i | r add: '_NET_WM_STATE_' , (self netStateNames at: i)].
    ^r asArray
  ]
  "limits of what a client can make the manager read"
  WindowManager class >> maxIconBytes [ ^262144 ]
  WindowManager class >> maxIconSide [ ^1024 ]
  stateAtom: aSymbol [ ^self atom: '_NET_WM_STATE_' , (WindowManager netStateNames at: (WindowManager netStateNames indexOf: aSymbol) + 1) ]
  stateOfAtom: anAtom [
    | n |
    n := WindowManager netStateNames.
    1 to: n size by: 2 do: [:i | (self atom: '_NET_WM_STATE_' , (n at: i + 1)) = anAtom ifTrue: [^n at: i]].
    ^nil
  ]
  typeOfAtom: anAtom [
    | n |
    n := WindowManager netTypes.
    1 to: n size by: 2 do: [:i | (self atom: '_NET_WM_WINDOW_TYPE_' , (n at: i + 1)) = anAtom ifTrue: [^n at: i]].
    ^nil
  ]
  "a malformed property: ignored, logged once per client and property"
  malformed: aName of: c [
    | k |
    k := 'malformed ' , aName , ' of ' , c window printString.
    (log includes: k) ifFalse: [self note: k]
  ]
  "the work area: the screen less the struts"
  workarea [ ^workarea ]
  styleOf: c [ ^(c isUndecorated or: [c isFullscreen]) ifTrue: [bareStyle] ifFalse: [style] ]

  "--- the root"
  announceEwmh [
    | supported |
    supported := (WindowManager netAtomNames reject: [:n | n = '_MOTIF_WM_HINTS']) collect: [:n | self atom: n].
    conn changeProperty: root atom: (self atom: '_NET_SUPPORTED') type: 4 format: 32 data: supported.
    conn changeProperty: owner atom: (self atom: '_NET_SUPPORTING_WM_CHECK') type: 33 format: 32 data: {owner}.
    conn changeProperty: owner atom: (self atom: '_NET_WM_NAME') type: (self atom: 'UTF8_STRING') format: 8 data: 'Smalltalk'.
    conn changeProperty: root atom: (self atom: '_NET_SUPPORTING_WM_CHECK') type: 33 format: 32 data: {owner}.
    self updateWorkarea.
    self clientListChanged.
    self activeChanged.
    self workspacesChanged
  ]
  "_NET_CLIENT_LIST in mapping order, _NET_CLIENT_LIST_STACKING bottom to top"
  clientListChanged [
    running ifFalse: [^self].
    conn changeProperty: root atom: (self atom: '_NET_CLIENT_LIST') type: 33 format: 32
      data: ((clientsInOrder select: [:c | clients includesKey: c window]) collect: [:c | c window]) asArray , (docks keys asSortedCollection: [:a :b | a <= b]) asArray.
    self stackingChanged
  ]
  stackingChanged [
    running ifFalse: [^self].
    conn changeProperty: root atom: (self atom: '_NET_CLIENT_LIST_STACKING') type: 33 format: 32
      data: (stacking collect: [:c | c window]) asArray
  ]
  activeChanged [
    running ifFalse: [^self].
    conn changeProperty: root atom: (self atom: '_NET_ACTIVE_WINDOW') type: 33 format: 32 data: {focused isNil ifTrue: [0] ifFalse: [focused window]}
  ]
  "the screen less the widest strut on each side (never less than a quarter of the screen)"
  updateWorkarea [
    | l r t b old |
    l := 0. r := 0. t := 0. b := 0.
    docks do: [:d | d strut isNil ifFalse: [
      l := l max: d strut first. r := r max: (d strut at: 2). t := t max: (d strut at: 3). b := b max: (d strut at: 4)]].
    l := l min: screen width // 4. r := r min: screen width // 4. t := t min: screen height // 4. b := b min: screen height // 4.
    old := workarea.
    workarea := Rect x: l y: t width: screen width - l - r height: screen height - t - b.
    "one rectangle per workspace (EWMH), the same for all"
    running ifTrue: [conn changeProperty: root atom: (self atom: '_NET_WORKAREA') type: 6 format: 32
      data: ((1 to: workspaces size) inject: #() into: [:a :i | a , {l. t. workarea width. workarea height}])].
    old = workarea ifFalse: [
      clients do: [:c | (c netStates includes: #maximizedVert) | (c netStates includes: #maximizedHorz)
        ifTrue: [self guard: [self applyGeometry: c] about: c]].
      self retile]
  ]

  "--- reading the client's properties (one pipelined round trip)"
  readNetProperties: c [
    | w ty st s sp mo pid ut mc ic dk |
    w := c window.
    ty := conn getPropertyAsync: w atom: (self atom: '_NET_WM_WINDOW_TYPE') type: 4 maxBytes: 64.
    st := conn getPropertyAsync: w atom: (self atom: '_NET_WM_STATE') type: 4 maxBytes: 128.
    s := conn getPropertyAsync: w atom: (self atom: '_NET_WM_STRUT') type: 6 maxBytes: 16.
    sp := conn getPropertyAsync: w atom: (self atom: '_NET_WM_STRUT_PARTIAL') type: 6 maxBytes: 48.
    mo := conn getPropertyAsync: w atom: (self atom: '_MOTIF_WM_HINTS') type: (self atom: '_MOTIF_WM_HINTS') maxBytes: 20.
    pid := conn getPropertyAsync: w atom: (self atom: '_NET_WM_PID') type: 6 maxBytes: 4.
    ut := conn getPropertyAsync: w atom: (self atom: '_NET_WM_USER_TIME') type: 6 maxBytes: 4.
    mc := conn getPropertyAsync: w atom: 36 type: 0 maxBytes: 256.
    ic := conn getPropertyAsync: w atom: (self atom: '_NET_WM_ICON') type: 6 maxBytes: WindowManager maxIconBytes.
    dk := conn getPropertyAsync: w atom: (self atom: '_NET_WM_DESKTOP') type: 6 maxBytes: 4.
    self readType: ty value of: c.
    self readStates: st value of: c.
    self readStrut: s value partial: sp value of: c.
    self readMotif: mo value of: c.
    self readDesktop: dk value of: c.
    pid := pid value cardinals. c pid: (pid isEmpty ifTrue: [nil] ifFalse: [pid first]).
    ut := ut value cardinals. c userTime: (ut isEmpty ifTrue: [nil] ifFalse: [ut first]).
    mc := mc value strings. c machine: (mc isEmpty ifTrue: [nil] ifFalse: [mc first]).
    self readIcon: ic value of: c
  ]
  readType: p of: c [
    | t |
    c windowType: (c transientFor notNil ifTrue: [#dialog] ifFalse: [#normal]).
    p cardinals do: [:a | t := self typeOfAtom: a. t notNil ifTrue: [c windowType: t. ^self]]
  ]
  "states a client asks for before it is mapped"
  readStates: p of: c [
    p cardinals do: [:a | (self stateOfAtom: a) ifNotNil: [:s | c netStates add: s]].
    (c netStates includes: #above) ifTrue: [c layer: #above].
    (c netStates includes: #below) ifTrue: [c layer: #below].
    #(#splash #notification) do: [:t | c windowType == t ifTrue: [c undecorated: true]].
    c windowType == #notification ifTrue: [c layer: #above]
  ]
  readStrut: s partial: sp of: c [ c strut: (WmProperties strut: s cardinals partial: sp cardinals) ]
  readMotif: p of: c [ (WmProperties isUndecorated: p cardinals) ifTrue: [c undecorated: true] ]
  readIcon: p of: c [
    c icon: ([WmProperties icon: p cardinals side: (style titleHeight max: 1) desk: style desk]
      on: X11Error do: [:e | self malformed: '_NET_WM_ICON' of: c. e return: nil])
  ]
  netPropertyChanged: a of: c [
    a = (self atom: '_NET_WM_USER_TIME') ifTrue: [ | v |
      v := (conn getProperty: c window atom: a type: 6 maxBytes: 4) cardinals.
      ^c userTime: (v isEmpty ifTrue: [nil] ifFalse: [v first])].
    a = (self atom: '_NET_WM_ICON') ifTrue: [^self repaint: #icon of: c].
    a = (self atom: '_MOTIF_WM_HINTS') ifTrue: [ | was |
      was := c isUndecorated. c undecorated: false.
      self readMotif: (conn getProperty: c window atom: a type: a maxBytes: 20) of: c.
      ^was = c isUndecorated ifFalse: [self restyle: c]]
  ]

  "--- docks and desktop windows: not framed, their struts shrink the work area"
  manageDock: c [
    docks size >= self class maxDocks ifTrue: [self note: 'too many docks: ' , c window printString , ' not mapped'. ^nil].
    docks at: c window put: c.
    conn changeWindow: c window attributes: {#eventMask -> (X11Values eventMask: #(#propertyChange #structureNotify))}.
    conn mapWindow: c window.
    c windowType == #desktop ifTrue: [conn lower: c window] ifFalse: [conn raise: c window].
    self updateWorkarea.
    self clientListChanged.
    ^c
  ]
  unmanageDock: w [
    docks removeKey: w ifAbsent: [^self].
    self updateWorkarea.
    self clientListChanged
  ]
  docks [ ^docks ]
  "a dock or desktop window changed its struts (a panel sized after it is mapped)"
  dockPropertyChanged: a of: d [
    | s sp |
    (a = (self atom: '_NET_WM_STRUT') or: [a = (self atom: '_NET_WM_STRUT_PARTIAL')]) ifFalse: [^self].
    s := conn getPropertyAsync: d window atom: (self atom: '_NET_WM_STRUT') type: 6 maxBytes: 16.
    sp := conn getPropertyAsync: d window atom: (self atom: '_NET_WM_STRUT_PARTIAL') type: 6 maxBytes: 48.
    self readStrut: s value partial: sp value of: d.
    self updateWorkarea
  ]
  "the lowest dock window: normal frames go under it (nil: none, or c goes above the docks)"
  lowestDockAbove: c [
    | d |
    c layerRank >= 3 ifTrue: [^nil].
    d := docks detect: [:k | k windowType == #dock] ifNone: [nil].
    ^d isNil ifTrue: [nil] ifFalse: [d window]
  ]

  "--- after managing"
  managed: c [
    clientsInOrder remove: c ifAbsent: [nil].
    clientsInOrder add: c.
    self writeFrameExtents: c window style: (self styleOf: c).
    self writeNetState: c.
    (c isFullscreen or: [(c netStates includes: #maximizedVert) or: [c netStates includes: #maximizedHorz]]) ifTrue: [self applyGeometry: c].
    self placeOnWorkspace: c.
    self clientListChanged
  ]
  writeFrameExtents: w style: s [
    conn changeProperty: w atom: (self atom: '_NET_FRAME_EXTENTS') type: 6 format: 32 data: {s left. s right. s top. s bottom}
  ]
  writeNetState: c [
    conn changeProperty: c window atom: (self atom: '_NET_WM_STATE') type: 4 format: 32
      data: ((c netStates asSortedCollection: [:a :b | a <= b]) asArray collect: [:s | self stateAtom: s])
  ]
  "focus stealing prevention: a window mapped with _NET_WM_USER_TIME 0, or older than the last input
   to the focused window, does not take the focus"
  focusesOnMap: c [
    c userTime isNil ifTrue: [^true].
    c userTime = 0 ifTrue: [^false].
    (focused isNil or: [focused userTime isNil]) ifTrue: [^true].
    ^(c userTime - focused userTime) >= 0
  ]
  demandAttention: c [ self setNetState: #demandsAttention of: c to: true ]

  "--- states"
  setNetState: aSymbol of: c to: aBool [ self setNetStates: {aSymbol} of: c to: aBool ]
  setNetStates: symbols of: c to: aBool [
    | geometry restyle |
    geometry := false. restyle := false.
    symbols do: [:s | (c netStates includes: s) = aBool ifFalse: [
      aBool ifTrue: [c netStates add: s] ifFalse: [c netStates remove: s].
      (#(#maximizedVert #maximizedHorz) includes: s) ifTrue: [geometry := true].
      s == #fullscreen ifTrue: [geometry := true. restyle := true].
      s == #above ifTrue: [self setLayer: (aBool ifTrue: [#above] ifFalse: [#normal]) of: c].
      s == #below ifTrue: [self setLayer: (aBool ifTrue: [#below] ifFalse: [#normal]) of: c].
      s == #hidden ifTrue: [aBool ifTrue: [self iconify: c] ifFalse: [c isIconic ifTrue: [self deiconify: c]]]]].
    restyle ifTrue: [self restyle: c].
    geometry ifTrue: [self applyGeometry: c. c isFullscreen ifTrue: [self raise: c]].
    self writeNetState: c.
    geometry ifTrue: [self retile]
  ]
  "another frame style (decorations or fullscreen changed): the client moves in its frame"
  restyle: c [
    c decor style: (self styleOf: c).
    self writeFrameExtents: c window style: (self styleOf: c).
    self layout: c.
    self show: c rect: (c decor width: ((self styleOf: c) frameWidthFor: c width) height: ((self styleOf: c) frameHeightFor: c height)).
    self sendConfigureNotify: c
  ]
  "the geometry the states give: fullscreen the whole screen; maximized vertically or horizontally,
   the work area in that direction; none, the geometry from before"
  applyGeometry: c [
    | s g size |
    s := c netStates.
    ((s includes: #fullscreen) or: [(s includes: #maximizedVert) or: [s includes: #maximizedHorz]])
      ifFalse: [
        c restore isNil ifTrue: [^self].
        g := c restore. c restore: nil.
        c x: g first y: (g at: 2). c width: (g at: 3) height: (g at: 4)]
      ifTrue: [
        c restore isNil ifTrue: [c restore: {c x. c y. c width. c height}].
        g := c restore.
        (s includes: #fullscreen)
          ifTrue: [c x: 0 y: 0. c width: screen width height: screen height]
          ifFalse: [ | st x y w h |
            st := self styleOf: c.
            x := g first. y := g at: 2. w := g at: 3. h := g at: 4.
            (s includes: #maximizedHorz) ifTrue: [x := workarea left. w := workarea width - st left - st right].
            (s includes: #maximizedVert) ifTrue: [y := workarea top. h := workarea height - st top - st bottom].
            size := self constrain: c width: w height: h.
            c x: x y: y. c width: size first height: (size at: 2)]].
    self layout: c.
    self show: c rect: (c decor width: ((self styleOf: c) frameWidthFor: c width) height: ((self styleOf: c) frameHeightFor: c height)).
    self sendConfigureNotify: c
  ]

  "--- client messages"
  "messages not about a managed client: ping answers, frame extents of a window not mapped yet"
  netRootMessage: ev [
    | t d |
    t := ev at: #messageType. d := ev data32.
    (t = (self atom: 'WM_PROTOCOLS') and: [d first = (self atom: '_NET_WM_PING')]) ifTrue: [self pong: (d at: 3). ^true].
    t = (self atom: '_NET_REQUEST_FRAME_EXTENTS') ifTrue: [
      (clients includesKey: ev window) ifFalse: [self writeFrameExtents: ev window style: style]. ^true].
    ^self workspaceMessage: t data: d
  ]
  netMessage: ev client: c [
    | t d |
    t := ev at: #messageType. d := ev data32.
    t = (self atom: '_NET_ACTIVE_WINDOW') ifTrue: [^self activate: c source: d first time: (d at: 2)].
    t = (self atom: '_NET_CLOSE_WINDOW') ifTrue: [^self close: c].
    t = (self atom: '_NET_WM_STATE') ifTrue: [^self stateMessage: d of: c].
    t = (self atom: '_NET_MOVERESIZE_WINDOW') ifTrue: [^self moveResizeMessage: d of: c].
    t = (self atom: '_NET_WM_MOVERESIZE') ifTrue: [^self dragMessage: d of: c].
    t = (self atom: '_NET_WM_DESKTOP') ifTrue: [^self moveClient: c toDesk: d first].
    t = (self atom: '_NET_RESTACK_WINDOW') ifTrue: [^(d at: 3) = 1 ifTrue: [self lower: c] ifFalse: [self raise: c]]
  ]
  "source 1: an application (focus stealing prevention against the focused window's last input);
   2: a pager or the user"
  activate: c source: source time: t [
    (source = 1 and: [focused notNil and: [focused ~~ c and: [focused userTime notNil and: [t ~= 0 and: [(t - focused userTime) < 0]]]]])
      ifTrue: [^self demandAttention: c].
    (self isShown: c) ifFalse: [self switchToDesk: c desk].
    c isIconic ifTrue: [^self deiconify: c].
    self raise: c.
    self focus: c
  ]
  "action 0 remove, 1 add, 2 toggle; two states"
  stateMessage: d of: c [
    | action syms |
    action := d first.
    (action between: 0 and: 2) ifFalse: [^self malformed: '_NET_WM_STATE message' of: c].
    syms := ({d at: 2. d at: 3} collect: [:a | a = 0 ifTrue: [nil] ifFalse: [self stateOfAtom: a]]) reject: [:s | s isNil].
    syms do: [:s | self setNetState: s of: c to: (action = 2 ifTrue: [(c netStates includes: s) not] ifFalse: [action = 1])]
  ]
  "flags: gravity in bits 0-7, x y width height present in bits 8-11"
  moveResizeMessage: d of: c [
    | f w h size fw fh pos |
    f := d first.
    w := (f bitAnd: 16r400) ~= 0 ifTrue: [d at: 4] ifFalse: [c width].
    h := (f bitAnd: 16r800) ~= 0 ifTrue: [d at: 5] ifFalse: [c height].
    size := self constrain: c width: w height: h.
    c width: size first height: (size at: 2).
    fw := (self styleOf: c) frameWidthFor: c width. fh := (self styleOf: c) frameHeightFor: c height.
    (f bitAnd: 16r300) ~= 0 ifTrue: [
      pos := self frameAt: ((f bitAnd: 16r100) ~= 0 ifTrue: [self signed: (d at: 2)] ifFalse: [c x + (self styleOf: c) left])
        y: ((f bitAnd: 16r200) ~= 0 ifTrue: [self signed: (d at: 3)] ifFalse: [c y + (self styleOf: c) top])
        client: c frameWidth: fw height: fh.
      c x: pos first y: (pos at: 2)].
    self layout: c.
    self show: c rect: (c decor width: fw height: fh).
    self sendConfigureNotify: c
  ]
  "a size through the client's hints and the manager's limits (maxClientWidth, maxClientHeight)"
  constrain: c width: w height: h [
    | size |
    size := c sizeHints constrainWidth: ((w min: self maxClientWidth) max: 1) height: ((h min: self maxClientHeight) max: 1).
    ^{size first min: self maxClientWidth. (size at: 2) min: self maxClientHeight}
  ]
  "no client is made larger than four screens (its frame keeps bands as wide as the frame)"
  maxClientWidth [ ^screen width * 4 min: 16384 ]
  maxClientHeight [ ^screen height * 4 min: 16384 ]
  signed: v [ ^v >= 16r80000000 ifTrue: [v - 16r100000000] ifFalse: [v] ]
  "_NET_WM_MOVERESIZE: {x_root. y_root. direction. button. source}; directions 0-7 the edges from the
   top-left corner clockwise, 8 move, 9 and 10 from the keyboard, 11 cancel"
  dragMessage: d of: c [
    | dir edges |
    dir := d at: 3.
    dir = 11 ifTrue: [^drag notNil ifTrue: [self cancelDrag]].
    drag notNil ifTrue: [^self].
    dir = 9 ifTrue: [^self keyboardResize: c].
    dir = 10 ifTrue: [^self keyboardMove: c].
    dir = 8 ifTrue: [^self startDrag: (WmDrag client: c kind: #move edge: nil x: (self signed: d first) y: (self signed: (d at: 2)))].
    edges := #(#topLeft #top #topRight #rightSide #right #bottom #left #leftSide).
    (dir between: 0 and: 7) ifFalse: [^self malformed: '_NET_WM_MOVERESIZE direction' of: c].
    self startDrag: (WmDrag client: c kind: #resize edge: (edges at: dir + 1) x: (self signed: d first) y: (self signed: (d at: 2)))
  ]

  "--- ping"
  "after this long without an answer (the desktop's unresponsiveMicros), a client is not responding"
  pingMs [ ^Desktop unresponsiveMicros // 1000 ]
  ping: c [
    (c protocols includes: (self atom: '_NET_WM_PING')) ifFalse: [^self].
    c pingTime notNil ifTrue: [^self].
    c pingTime: Delay millisecondClock.
    conn sendClientMessage: (self atom: 'WM_PROTOCOLS') to: c window data: {self atom: '_NET_WM_PING'. lastTime. c window}
  ]
  pong: w [
    | c |
    c := clients at: w ifAbsent: [^self].
    c pingTime: nil.
    c isUnresponsive ifTrue: [c unresponsive: false. self showTitle: c]
  ]
  "pings older than pingMs at a time (Delay millisecondClock): those clients are not responding"
  checkPingsAt: ms [
    clients do: [:c | (c pingTime notNil and: [c isUnresponsive not and: [ms - c pingTime >= self pingMs]]) ifTrue: [
      c unresponsive: true.
      self guard: [self showTitle: c] about: c]]
  ]
  checkPings [ self checkPingsAt: Delay millisecondClock ]
  "the title shown: the client's, or that it is not responding (_NET_WM_VISIBLE_NAME when it differs)"
  shownTitleOf: c [ ^c isUnresponsive ifTrue: [c title , ' (not responding)'] ifFalse: [c title] ]
  showTitle: c [
    | t |
    t := self shownTitleOf: c.
    self show: c rect: (c decor title: t).
    t = c title
      ifTrue: [conn deleteProperty: c window atom: (self atom: '_NET_WM_VISIBLE_NAME')]
      ifFalse: [conn changeProperty: c window atom: (self atom: '_NET_WM_VISIBLE_NAME') type: (self atom: 'UTF8_STRING') format: 8 data: t]
  ]
  "is the client on this host (WM_CLIENT_MACHINE): only then is its _NET_WM_PID worth anything"
  isLocal: c [ ^c machine notNil and: [c machine = Platform current hostName] ]
  "the process to kill with a client that is closed by force, or nil. _NET_WM_PID is written by the
   client, so it is believed only for what EWMH gives it for: a local client that does not answer
   pings; never pid 0 or 1, nor a pid that a window of another X client claims too"
  pidToKill: c [
    | pid |
    pid := c pid.
    (pid isNil or: [pid <= 1 or: [(self isLocal: c) not or: [c isUnresponsive not]]]) ifTrue: [^nil].
    (clients anySatisfy: [:o | o pid = pid and: [(self ownerOf: o window) ~= (self ownerOf: c window)]]) ifTrue: [
      self note: 'pid ' , pid printString , ' claimed by windows of two clients: not killed'.
      ^nil].
    ^pid
  ]
  killProcessOf: c [ (self pidToKill: c) ifNotNil: [:pid | Platform current killProcess: pid] ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Delay Desktop Form Object OrderedCollection Platform Rect WindowManager WmClient WmDrag WmFrameStyle X11Error X11Values"
