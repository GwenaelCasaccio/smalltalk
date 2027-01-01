"xdg-shell for the Wayland compositor (epic #616, step 5; docs/wayland.md): toplevel windows and
 popups, configure and acknowledge, window geometry, maximize, fullscreen, minimize, tiling and
 workspaces, ping and the not-responding look, with the window policy the X11 manager shares
 (WmPolicy, 95-wmpolicy.st).

 A toplevel is a WlWindow, the role of its wl_surface: it is configured (size and states) when it
 first commits without a buffer, mapped when it commits a buffer after acknowledging, and placed by
 the policy (in cascade, a transient over its parent, kept on the screen). Its position on the
 output is that of its window geometry (set_window_geometry, else the whole surface): client
 shadows outside it are not shown. A popup is placed by its positioner relative to its parent,
 flipped, slid or resized to stay on the output as its constraint adjustment allows; popups are
 above every window and dismissed with popup_done."

"--- positioners"
WlResource subclass: WlXdgPositionerRes [
  | width height anchorRect anchor gravity adjust offsetX offsetY |
  init [ width := 0. height := 0. anchorRect := nil. anchor := 0. gravity := 0. adjust := 0. offsetX := 0. offsetY := 0 ]
  setSize: m [ ((m arg: 1) > 0 and: [(m arg: 2) > 0]) ifFalse: [^self fail: 0 text: 'positioner size']. width := m arg: 1. height := m arg: 2 ]
  setAnchorRect: m [ ((m arg: 3) >= 0 and: [(m arg: 4) >= 0]) ifFalse: [^self fail: 0 text: 'anchor rectangle']. anchorRect := Rect x: (m arg: 1) y: (m arg: 2) width: (m arg: 3) height: (m arg: 4) ]
  setAnchor: m [ ((m arg: 1) between: 0 and: 8) ifFalse: [^self fail: 0 text: 'anchor']. anchor := m arg: 1 ]
  setGravity: m [ ((m arg: 1) between: 0 and: 8) ifFalse: [^self fail: 0 text: 'gravity']. gravity := m arg: 1 ]
  setConstraintAdjustment: m [ adjust := (m arg: 1) bitAnd: 63 ]
  setOffset: m [ offsetX := (m arg: 1) max: -100000. offsetY := (m arg: 2) max: -100000 ]
  isComplete [ ^width > 0 and: [anchorRect notNil] ]
  "{width. height. anchorRect. anchor. gravity. adjust. offsetX. offsetY}, as it is now"
  snapshot [ ^{width. height. anchorRect. anchor. gravity. adjust. offsetX. offsetY} ]
]

"Placement of a popup: positioner state p (WlXdgPositionerRes>>snapshot), the parent's window
 geometry origin on the output, the output's rectangle; answers the popup's rectangle relative to
 the parent's window geometry"
Object subclass: WlPlacement [
  "x of an anchor or gravity: -1 left, 0 centre, 1 right; y: -1 top, 0 centre, 1 bottom"
  WlPlacement class >> hOf: e [ ^#(0 0 0 -1 1 -1 -1 1 1) at: e + 1 ]
  WlPlacement class >> vOf: e [ ^#(0 -1 1 0 0 -1 1 -1 1) at: e + 1 ]
  WlPlacement class >> flipH: e [ ^#(0 1 2 4 3 7 8 5 6) at: e + 1 ]
  WlPlacement class >> flipV: e [ ^#(0 2 1 3 4 6 5 8 7) at: e + 1 ]
  WlPlacement class >> rectFor: p anchor: a gravity: g [
    | r w h ax ay x y |
    w := p first. h := p at: 2. r := p at: 3.
    ax := r left + (((self hOf: a) + 1) * r width // 2).
    ay := r top + (((self vOf: a) + 1) * r height // 2).
    x := ax + (((self hOf: g) - 1) * w // 2).
    y := ay + (((self vOf: g) - 1) * h // 2).
    ^Rect x: x + (p at: 7) y: y + (p at: 8) width: w height: h
  ]
  WlPlacement class >> place: p parentX: px y: py in: area [
    | a g r adj out |
    a := p at: 4. g := p at: 5. adj := p at: 6.
    r := self rectFor: p anchor: a gravity: g.
    out := [:q | q translateX: px y: py].
    "horizontally: flip (4), then slide (1), then resize (16)"
    ((self fitsX: (out value: r) in: area) not and: [(adj bitAnd: 4) > 0]) ifTrue: [ | f |
      f := self rectFor: p anchor: (self flipH: a) gravity: (self flipH: g).
      (self fitsX: (out value: f) in: area) ifTrue: [r := f. a := self flipH: a. g := self flipH: g]].
    ((self fitsX: (out value: r) in: area) not and: [(adj bitAnd: 1) > 0]) ifTrue: [ | o |
      o := out value: r.
      o right > area right ifTrue: [r := r translateX: area right - o right y: 0].
      (out value: r) left < area left ifTrue: [r := r translateX: area left - (out value: r) left y: 0]].
    ((self fitsX: (out value: r) in: area) not and: [(adj bitAnd: 16) > 0]) ifTrue: [ | o |
      o := (out value: r) intersect: (Rect x: area left y: (out value: r) top width: area width height: r height).
      o width > 0 ifTrue: [r := Rect x: o left - px y: r top width: o width height: r height]].
    ((self fitsY: (out value: r) in: area) not and: [(adj bitAnd: 8) > 0]) ifTrue: [ | f |
      f := self rectFor: p anchor: (self flipV: a) gravity: (self flipV: g).
      f := Rect x: r left y: f top width: r width height: r height.
      (self fitsY: (out value: f) in: area) ifTrue: [r := f]].
    ((self fitsY: (out value: r) in: area) not and: [(adj bitAnd: 2) > 0]) ifTrue: [ | o |
      o := out value: r.
      o bottom > area bottom ifTrue: [r := r translateX: 0 y: area bottom - o bottom].
      (out value: r) top < area top ifTrue: [r := r translateX: 0 y: area top - (out value: r) top]].
    ((self fitsY: (out value: r) in: area) not and: [(adj bitAnd: 32) > 0]) ifTrue: [ | o |
      o := (out value: r) intersect: (Rect x: (out value: r) left y: area top width: r width height: area height).
      o height > 0 ifTrue: [r := Rect x: r left y: o top - py width: r width height: o height]].
    ^r
  ]
  WlPlacement class >> fitsX: r in: area [ ^r left >= area left and: [r right <= area right] ]
  WlPlacement class >> fitsY: r in: area [ ^r top >= area top and: [r bottom <= area bottom] ]
]

"--- xdg_wm_base, xdg_surface, xdg_toplevel, xdg_popup"
WlResource subclass: WlXdgWmBaseRes [
  createPositioner: m [ client add: (WlXdgPositionerRes client: client id: (m arg: 1)) ]
  getXdgSurface: m [
    | s |
    s := client at: (m arg: 2) kind: WlSurfaceRes.
    s isNil ifTrue: [^self fail: 0 text: 'not a surface'].
    s role isNil ifFalse: [^self fail: 0 text: 'the surface already has a role'].
    s hasContent ifTrue: [^self fail: 4 text: 'the surface already has a buffer'].
    client add: ((WlXdgSurfaceRes client: client id: (m arg: 1)) surface: s base: self)
  ]
  pong: m [ self server shell pong: client serial: (m arg: 1) ]
  bound [ self server shell addBase: self ]
  destroyed [ self server shell forgetBase: self ]
]

WlResource subclass: WlXdgSurfaceRes [
  | surface base role sent acked geometry |
  surface: s base: b [ surface := s. base := b. sent := OrderedCollection new ]
  "xdg_wm_base, where popup errors are reported"
  base [ ^base ]
  surface [ ^surface ]
  role [ ^role ]
  "the window geometry (surface coordinates) or nil: the whole surface"
  geometry [ ^geometry ]
  hasAcked [ ^acked notNil ]
  getToplevel: m [
    | w t |
    role isNil ifFalse: [^self fail: 2 text: 'the xdg_surface already has a role'].
    t := client add: (WlXdgToplevelRes client: client id: (m arg: 1)).
    w := WlWindow server: self server xdgSurface: self toplevel: t.
    t window: w.
    role := w.
    surface role: w
  ]
  getPopup: m [
    | parent pos p t |
    role isNil ifFalse: [^self fail: 2 text: 'the xdg_surface already has a role'].
    parent := (m arg: 2) = 0 ifTrue: [nil] ifFalse: [client at: (m arg: 2) kind: WlXdgSurfaceRes].
    (parent isNil or: [parent role isNil]) ifTrue: [^base fail: 3 text: 'a popup needs a parent with a role'].
    pos := client at: (m arg: 3) kind: WlXdgPositionerRes.
    (pos isNil or: [pos isComplete not]) ifTrue: [^base fail: 5 text: 'incomplete positioner'].
    (self popupDepthOf: parent role) >= WlServer maxPopupDepth ifTrue: [^WaylandProtocolError object: 1 code: 2 text: 'wayland: popups nested too deep'].
    t := client add: (WlXdgPopupRes client: client id: (m arg: 1)).
    p := WlPopup server: self server xdgSurface: self popup: t parent: parent role positioner: pos snapshot.
    t popup: p.
    role := p.
    surface role: p
  ]
  "popups between aRole and its window (0: a window)"
  popupDepthOf: aRole [
    | d k |
    d := 0. k := aRole.
    [(k isKindOf: WlPopup) and: [d < 64]] whileTrue: [d := d + 1. k := k parent].
    ^d
  ]
  setWindowGeometry: m [
    ((m arg: 3) > 0 and: [(m arg: 4) > 0]) ifFalse: [^self fail: 5 text: 'window geometry size'].
    geometry := Rect x: (m arg: 1) y: (m arg: 2) width: (m arg: 3) height: (m arg: 4)
  ]
  "the serial of a new configure, sent after the role's own configure event"
  sendConfigure [
    | s |
    s := self server nextSerial.
    sent add: s.
    sent size > 64 ifTrue: [sent removeFirst].
    self send: 'configure' args: {s}.
    ^s
  ]
  ackConfigure: m [
    | i |
    i := sent indexOf: (m arg: 1).
    i = 0 ifTrue: [^self fail: 4 text: 'unknown configure serial ' , (m arg: 1) printString].
    acked := m arg: 1.
    "older configures are superseded"
    sent := sent copyFrom: i + 1 to: sent size.
    role isNil ifFalse: [role acked: acked]
  ]
  destroyed [ role isNil ifFalse: [role xdgSurfaceDestroyed] ]
]

WlResource subclass: WlXdgToplevelRes [
  | window |
  window: w [ window := w ]
  window [ ^window ]
  setTitle: m [ window title: (m arg: 1) ]
  setAppId: m [ window appId: (m arg: 1) ]
  setParent: m [ window parentWindow: ((m arg: 1) = 0 ifTrue: [nil] ifFalse: [(client at: (m arg: 1) kind: WlXdgToplevelRes) ifNotNil: [:t | t window]]) ]
  setMinSize: m [ ((m arg: 1) >= 0 and: [(m arg: 2) >= 0]) ifFalse: [^self fail: 2 text: 'minimum size']. window minSize: {m arg: 1. m arg: 2} ]
  setMaxSize: m [ ((m arg: 1) >= 0 and: [(m arg: 2) >= 0]) ifFalse: [^self fail: 2 text: 'maximum size']. window maxSize: {m arg: 1. m arg: 2} ]
  setMaximized: m [ self server shell maximize: window ]
  unsetMaximized: m [ self server shell restore: window ]
  setFullscreen: m [ self server shell fullscreen: window ]
  unsetFullscreen: m [ self server shell restore: window ]
  setMinimized: m [ self server shell minimize: window ]
  move: m [ self server shell beginMove: window serial: (m arg: 2) ]
  resize: m [ self server shell beginResize: window serial: (m arg: 2) edges: (m arg: 3) ]
  destroyed [
    window toplevelDestroyed.
    (window decoration notNil and: [window decoration isAlive]) ifTrue: [
      ^WaylandProtocolError object: window decoration id code: 2 text: 'wayland: toplevel destroyed before its decoration']
  ]
]

WlResource subclass: WlXdgPopupRes [
  | popup |
  popup: p [ popup := p ]
  grab: m [ popup grab ]
  reposition: m [
    | pos |
    pos := client at: (m arg: 1) kind: WlXdgPositionerRes.
    (pos isNil or: [pos isComplete not]) ifTrue: [^self fail: 5 text: 'incomplete positioner'].
    popup reposition: pos snapshot token: (m arg: 2)
  ]
  destroyed [ popup popupDestroyed ]
]

"--- roles"
"A toplevel window: the role of its surface"
Object subclass: WlWindow [
  | server xdgSurface toplevel title appId parentWindow x y requested states minSize maxSize mapped layer desk floatGeometry
    restore unresponsive minimized view frame wantsFrame decorationRes shownBounds |
  WlWindow class >> server: aServer xdgSurface: xs toplevel: t [ ^self basicNew setServer: aServer xdgSurface: xs toplevel: t ]
  setServer: aServer xdgSurface: xs toplevel: t [
    server := aServer. xdgSurface := xs. toplevel := t.
    title := ''. appId := ''. x := 0. y := 0. requested := {0. 0}. states := Set new.
    mapped := false. layer := #normal. unresponsive := false. minimized := false. wantsFrame := false
  ]
  server [ ^server ]
  client [ ^xdgSurface client ]
  surface [ ^xdgSurface surface ]
  xdgSurface [ ^xdgSurface ]
  toplevel [ ^toplevel ]
  view [ ^view ]
  title [ ^title ]
  title: aString [ title := aString. self titleChanged ]
  titleChanged [ mapped ifTrue: [self syncFrame] ]
  appId [ ^appId ]
  "the app id the compositor gave its own desktop (WlServer>>desktopAppId) makes a window not yet
   shown the session's desktop"
  appId: aString [ appId := aString. (mapped not and: [aString = server desktopAppId]) ifTrue: [layer := #desktop] ]
  "the desktop (95-wlzdisplay.st): under every window, the size of the output, never framed nor tiled"
  isDesktop [ ^layer == #desktop ]
  parentWindow [ ^parentWindow ]
  parentWindow: w [ (w == self or: [w notNil and: [w isAncestor: self]]) ifFalse: [parentWindow := w] ]
  isAncestor: w [ ^parentWindow notNil and: [parentWindow == w or: [parentWindow isAncestor: w]] ]
  minSize [ ^minSize ]
  minSize: a [ minSize := a ]
  maxSize [ ^maxSize ]
  maxSize: a [ maxSize := a ]
  states [ ^states ]
  isMapped [ ^mapped ]
  isMinimized [ ^minimized ]
  minimized: aBool [ minimized := aBool ]
  isUnresponsive [ ^unresponsive ]
  unresponsive: aBool [ unresponsive := aBool. self titleChanged ]
  shownTitle [ ^WmPolicy shownTitle: title unresponsive: unresponsive ]
  restore [ ^restore ]
  restore: a [ restore := a ]
  "--- geometry: the window geometry's size, its origin on the output"
  geometry [ ^xdgSurface geometry ifNil: [Rect x: 0 y: 0 width: self surface width height: self surface height] ]
  x [ ^x ]
  y [ ^y ]
  width [ ^self geometry width ]
  height [ ^self geometry height ]
  moveToX: ax y: ay [
    x := ax. y := ay.
    view isNil ifTrue: [^self].
    server damage: view bounds.
    view moveToX: ax y: ay.
    server damage: view bounds
  ]
  "the rectangle the window takes on the output, its frame included"
  outerBounds [ | i | i := self insets. ^Rect x: x - i first y: y - (i at: 2) width: self width + i first + (i at: 3) height: self height + (i at: 2) + (i at: 4) ]
  "--- server-side decorations (xdg-decoration, step 7)"
  "the decoration object of the client (nil: none, client-side decorations)"
  decoration [ ^decorationRes ]
  decoration: aRes [ decorationRes := aRes ]
  wantsFrame [ ^wantsFrame ]
  wantsFrame: aBool [
    wantsFrame = aBool ifTrue: [^self].
    mapped ifTrue: [server damage: self outerBounds].
    wantsFrame := aBool.
    mapped ifTrue: [self syncFrame. server damage: self outerBounds]
  ]
  "framed: a frame is wanted and the window is not fullscreen"
  hasFrame [ ^wantsFrame and: [(states includes: #fullscreen) not] ]
  frame [ ^frame ]
  resetFrame [ frame := nil. mapped ifTrue: [server damage: self outerBounds. self syncFrame] ]
  "{left. top. right. bottom} taken by the frame around the window geometry"
  insets [ | st | self hasFrame ifFalse: [^#(0 0 0 0)]. st := server shell frameStyle. ^{st left. st top. st right. st bottom} ]
  "the frame follows the window: size, title, focus; a change damages what it repainted"
  syncFrame [
    | o r |
    o := self outerBounds.
    "a frame that comes or goes (fullscreen, a mode change): what it covered is damaged"
    (shownBounds notNil and: [shownBounds ~= o]) ifTrue: [server damage: shownBounds. server damage: o].
    shownBounds := o.
    self hasFrame ifFalse: [frame := nil. ^self].
    frame isNil ifTrue: [frame := WmFrame style: server shell frameStyle window: self].
    r := OrderedCollection new.
    r add: (frame width: o width height: o height).
    r add: (frame title: self shownTitle).
    r add: (frame active: (states includes: #activated)).
    r do: [:k | k isNil ifFalse: [server damage: (k translateX: o left y: o top)]]
  ]
  "a box of the frame shown hovered or pressed (nil: none)"
  frameHover: aBox [ | o | frame isNil ifTrue: [^self]. o := self outerBounds. (frame hover: aBox) ifNotNil: [:k | server damage: (k translateX: o left y: o top)] ]
  framePressed: aBox [ | o | frame isNil ifTrue: [^self]. o := self outerBounds. (frame pressed: aBox) ifNotNil: [:k | server damage: (k translateX: o left y: o top)] ]
  "the part of the frame at an output point: #title, a box name, #resize, #side (nil: the client's)"
  framePartAtX: px y: py [
    | o p |
    frame isNil ifTrue: [^nil].
    o := self outerBounds.
    (o containsX: px y: py) ifFalse: [^nil].
    p := frame partAtX: px - o left y: py - o top.
    ^p == #client ifTrue: [nil] ifFalse: [p]
  ]
  "--- the policy's protocol"
  layerRank [ layer == #desktop ifTrue: [^-1]. (states includes: #fullscreen) ifTrue: [^3]. layer == #below ifTrue: [^0]. layer == #above ifTrue: [^2]. ^1 ]
  layer: aSymbol [ layer := aSymbol ]
  transientParent [ ^parentWindow ]
  desk [ ^desk ]
  desk: n [ desk := n ]
  isSticky [ ^desk = 16rFFFFFFFF ]
  "tiled unless fixed size, a transient, maximized or fullscreen"
  isTileable [
    (parentWindow notNil or: [self isDesktop]) ifTrue: [^false].
    (states includes: #fullscreen) | (states includes: #maximized) ifTrue: [^false].
    ^(minSize notNil and: [maxSize notNil and: [minSize = maxSize and: [minSize first > 0]]]) not
  ]
  floatGeometry [ ^floatGeometry ]
  floatGeometry: a [ floatGeometry := a ]
  "a place and size given by the policy (a tile, back from a tile)"
  bounds: aRect [ server shell place: self in: aRect ]
  "--- configure"
  "the size asked by the last configure ({0. 0}: the client chooses)"
  requested [ ^requested ]
  "a size within the client's minimum and maximum (0: no limit)"
  constrain: aSize [
    | w h |
    w := aSize first. h := aSize at: 2.
    (minSize notNil and: [w > 0]) ifTrue: [w := w max: minSize first. h := h max: (minSize at: 2)].
    (maxSize notNil and: [maxSize first > 0]) ifTrue: [w := w min: maxSize first].
    (maxSize notNil and: [(maxSize at: 2) > 0]) ifTrue: [h := h min: (maxSize at: 2)].
    ^{w. h}
  ]
  "xdg_toplevel.configure then xdg_surface.configure"
  configure: aSize [
    | v st |
    requested := aSize.
    v := toplevel version.
    st := OrderedCollection new.
    (states includes: #maximized) ifTrue: [st add: 1].
    (states includes: #fullscreen) ifTrue: [st add: 2].
    (states includes: #resizing) ifTrue: [st add: 3].
    (states includes: #activated) ifTrue: [st add: 4].
    (v >= 2 and: [states includes: #tiled]) ifTrue: [st addAll: #(5 6 7 8)].
    toplevel send: 'configure' args: {aSize first. aSize at: 2. WlWindow statesBytes: st}.
    ^xdgSurface sendConfigure
  ]
  WlWindow class >> statesBytes: aCollection [
    | w |
    w := WlWriter new.
    aCollection do: [:s | w u32: s].
    ^w contents
  ]
  reconfigure [ ^self configure: requested ]
  "--- role"
  committed: aSurface [
    xdgSurface hasAcked ifFalse: [
      aSurface hasContent ifTrue: [^WaylandProtocolError object: xdgSurface id code: 3 text: 'wayland: buffer committed before the first configure'].
      "the initial commit: the first configure"
      toplevel version >= 5 ifTrue: [toplevel send: 'wm_capabilities' args: {WlWindow statesBytes: #(2 3 4)}].
      ^self configure: (self isDesktop ifTrue: [{server output width. server output height}] ifFalse: [{0. 0}])].
    (aSurface hasContent and: [mapped not]) ifTrue: [^server shell map: self].
    (aSurface hasContent not and: [mapped]) ifTrue: [^server shell unmap: self].
    mapped ifTrue: [server shell resized: self]
  ]
  acked: aSerial [ ]
  "the view that shows it"
  makeView [ view := WlWindowView window: self. ^view ]
  mapped: aBool [ mapped := aBool. aBool ifFalse: [view := nil] ]
  close [ toplevel send: 'close' args: #() ]
  surfaceDestroyed [ server shell unmap: self. server shell forget: self ]
  toplevelDestroyed [ server shell unmap: self. server shell forget: self. self surface role: nil ]
  xdgSurfaceDestroyed [ ]
  printOn: aStream [ aStream nextPutAll: 'WlWindow('; print: title; nextPut: $) ]
]

"A popup: placed relative to its parent (a window or a popup)"
Object subclass: WlPopup [
  | server xdgSurface popupRes parent positioner rect mapped view grabbed |
  WlPopup class >> server: aServer xdgSurface: xs popup: p parent: aRole positioner: snap [ ^self basicNew setServer: aServer xdgSurface: xs popup: p parent: aRole positioner: snap ]
  setServer: aServer xdgSurface: xs popup: p parent: aRole positioner: snap [
    server := aServer. xdgSurface := xs. popupRes := p. parent := aRole. positioner := snap. mapped := false. grabbed := false.
    self place
  ]
  client [ ^xdgSurface client ]
  surface [ ^xdgSurface surface ]
  parent [ ^parent ]
  rect [ ^rect ]
  isMapped [ ^mapped ]
  isGrabbed [ ^grabbed ]
  grab [ grabbed := true ]
  "the parent's window geometry origin on the output"
  parentOrigin [ ^{parent x. parent y} ]
  x [ ^self parentOrigin first + rect left ]
  y [ ^(self parentOrigin at: 2) + rect top ]
  width [ ^rect width ]
  height [ ^rect height ]
  place [ rect := WlPlacement place: positioner parentX: self parentOrigin first y: (self parentOrigin at: 2) in: server output form bounds ]
  configure [
    popupRes send: 'configure' args: {rect left. rect top. rect width. rect height}.
    ^xdgSurface sendConfigure
  ]
  reposition: snap token: t [
    positioner := snap.
    self place.
    popupRes send: 'repositioned' args: {t}.
    self configure.
    view isNil ifFalse: [server damage: view bounds. view moveToX: self x y: self y. server damage: view bounds]
  ]
  geometry [ ^xdgSurface geometry ifNil: [Rect x: 0 y: 0 width: self surface width height: self surface height] ]
  "popups are never framed"
  hasFrame [ ^false ]
  frame [ ^nil ]
  framePartAtX: px y: py [ ^nil ]
  committed: aSurface [
    xdgSurface hasAcked ifFalse: [
      aSurface hasContent ifTrue: [^WaylandProtocolError object: xdgSurface id code: 3 text: 'wayland: buffer committed before the first configure'].
      ^self configure].
    (aSurface hasContent and: [mapped not]) ifTrue: [
      mapped := true.
      view := WlWindowView window: self.
      ^server shell mapPopup: self].
    (aSurface hasContent not and: [mapped]) ifTrue: [^self unmap]
  ]
  view [ ^view ]
  acked: aSerial [ ]
  unmap [ mapped ifTrue: [mapped := false. server shell unmapPopup: self. view := nil] ]
  "dismissed by the compositor (a click outside, its parent gone)"
  dismiss [ self unmap. popupRes send: 'popup_done' args: #() ]
  surfaceDestroyed [ self unmap ]
  popupDestroyed [ self unmap. self surface role: nil ]
  xdgSurfaceDestroyed [ ]
  printOn: aStream [ aStream nextPutAll: 'WlPopup('; print: rect; nextPut: $) ]
]

"The view of a window or popup: its window geometry at the window's place"
WlView subclass: WlWindowView [
  | window |
  WlWindowView class >> window: w [ ^(self surface: w surface x: w x y: w y) setWindow: w ]
  setWindow: w [ window := w ]
  window [ ^window ]
  clip [ ^window geometry intersect: (Rect x: 0 y: 0 width: surface width height: surface height) ]
  bounds [ ^window hasFrame ifTrue: [window outerBounds] ifFalse: [self contentBounds] ]
  acceptsInputAtX: px y: py [ ^self bounds containsX: px y: py ]
  framePartAtX: px y: py [ ^window framePartAtX: px y: py ]
  "the frame's pieces, the interior the client does not cover (the desk), then the client"
  draw: r on: aForm server: aServer [
    | f o in c |
    f := window frame.
    (f isNil or: [window hasFrame not]) ifTrue: [^super draw: r on: aForm server: aServer].
    o := window outerBounds.
    (o intersect: r) isEmpty ifTrue: [^self].
    f piecesIn: (r translateX: 0 - o left y: 0 - o top) do: [:form :src :fx :fy |
      aForm copy: form rect: src toX: o left + fx y: o top + fy].
    in := (Rect x: window x y: window y width: window width height: window height) intersect: r.
    c := self contentBounds intersect: r.
    (in isEmpty not and: [c ~= in]) ifTrue: [aForm fill: in color: f style desk].
    super draw: r on: aForm server: aServer
  ]
]

"--- the shell: windows, popups, the policy, pings"
Object subclass: WlShell [
  | server policy windows popups pings bases frameStyle |
  WlShell class >> server: aServer [ ^self basicNew setServer: aServer ]
  setServer: aServer [
    server := aServer.
    policy := WmPolicy workarea: aServer output form bounds titleHeight: 0.
    windows := OrderedCollection new. popups := OrderedCollection new.
    pings := Dictionary new. bases := OrderedCollection new
  ]
  policy [ ^policy ]
  windows [ ^windows ]
  popups [ ^popups ]
  focused [ ^policy focused ]
  "the Monolithe frames of server-side decorated windows (WmFrameStyle, shared with the X11 manager)"
  frameStyle [ ^frameStyle ifNil: [frameStyle := WmFrameStyle default] ]
  frameStyle: aStyle [ frameStyle := aStyle. windows do: [:w | w frame isNil ifFalse: [w resetFrame]] ]
  "--- mapping"
  map: w [
    | p i |
    (windows includes: w) ifFalse: [windows add: w].
    w desk isNil ifTrue: [w desk: policy currentDesk].
    i := w insets.
    w isDesktop
      ifTrue: [w moveToX: 0 y: 0]
      ifFalse: [
        p := policy placeWidth: w width + i first + (i at: 3) height: w height + (i at: 2) + (i at: 4) parent: w parentWindow.
        w moveToX: p first + i first y: (p at: 2) + (i at: 2)].
    w mapped: true.
    w makeView.
    policy add: w.
    self retile.
    self restack.
    self focus: w
  ]
  unmap: w [
    | was |
    w isMapped ifFalse: [^self].
    was := policy focused == w.
    server damage: w view bounds.
    w mapped: false.
    policy remove: w.
    self restack.
    "the focused window goes: the keyboard leaves it, the next one gets the focus (the policy may
     already name it, without its activated state and the keyboard)"
    was ifTrue: [w states remove: #activated ifAbsent: [nil]. self activeChanged: w].
    (was or: [policy focused isNil]) ifTrue: [
      (policy focused ifNil: [policy stacking reverse detect: [:k | policy isShown: k] ifNone: [nil]]) ifNotNil: [:k | self focus: k]].
    self retile
  ]
  forget: w [ windows remove: w ifAbsent: [nil]. (popups select: [:p | p parent == w]) do: [:p | p dismiss] ]
  resized: w [ w syncFrame. self restack ]
  "the scene follows the policy's stacking, popups above every window"
  restack [
    | views |
    views := OrderedCollection new.
    policy stacking do: [:w | (w isMapped and: [w isMinimized not and: [policy isShown: w]]) ifTrue: [views add: w view]].
    popups do: [:p | (p isMapped and: [p view notNil]) ifTrue: [views add: p view]].
    (server stack asArray = views asArray) ifFalse: [
      (server stack reject: [:v | views includes: v]) do: [:v | server damage: v bounds].
      views do: [:v | server damage: v bounds]].
    [server stack isEmpty] whileFalse: [server stack removeFirst].
    server stack addAll: views.
    windows do: [:w | w isMapped ifTrue: [w syncFrame]].
    self restackChanged
  ]
  restackChanged [ ]
  mapPopup: p [ popups add: p. self restack ]
  unmapPopup: p [ popups remove: p ifAbsent: [nil]. p view isNil ifFalse: [server damage: p view bounds]. self restack ]
  "--- focus"
  focus: w [
    | old |
    old := policy focused.
    policy focus: w.
    policy raise: w.
    (old == w and: [w states includes: #activated]) ifFalse: [
      (old notNil and: [old ~~ w and: [old isMapped]]) ifTrue: [old states remove: #activated ifAbsent: [nil]. old reconfigure. self activeChanged: old].
      w states add: #activated.
      w reconfigure.
      self activeChanged: w].
    self restack.
    self ping: w client
  ]
  "the keyboard follows the activated window"
  activeChanged: w [
    | seat |
    seat := server seat.
    seat isNil ifTrue: [^self].
    (w states includes: #activated) ifTrue: [^seat keyboardFocus: w surface].
    seat keyFocus == w surface ifTrue: [seat keyboardFocus: nil]
  ]
  "the desktop's panel ({left. right. top. bottom} pixels: its menu bar and Dock) taken off the work
   area: placement, maximize and tiling keep out of it"
  strut: s [
    | o l r t b |
    o := server output.
    l := (s at: 1) max: 0. r := (s at: 2) max: 0. t := (s at: 3) max: 0. b := (s at: 4) max: 0.
    (l + r < o width and: [t + b < o height]) ifFalse: [^self].
    policy workarea: (Rect x: l y: t width: o width - l - r height: o height - t - b).
    windows do: [:w | (w isMapped and: [w states includes: #maximized]) ifTrue: [self place: w at: policy workarea]].
    self retile
  ]
  "--- states"
  maximize: w [
    (w states includes: #maximized) ifTrue: [^self].
    w restore isNil ifTrue: [w restore: {w x. w y. w width. w height}].
    w states add: #maximized.
    w configure: (self contentSizeIn: policy workarea for: w).
    w isMapped ifTrue: [self place: w at: policy workarea]
  ]
  fullscreen: w [
    (w states includes: #fullscreen) ifTrue: [^self].
    w restore isNil ifTrue: [w restore: {w x. w y. w width. w height}].
    w states add: #fullscreen.
    w configure: {server output width. server output height}.
    w isMapped ifTrue: [w moveToX: 0 y: 0. policy raise: w. self restack]
  ]
  restore: w [
    | r |
    ((w states includes: #maximized) or: [w states includes: #fullscreen]) ifFalse: [^self].
    w states remove: #maximized ifAbsent: [nil]; remove: #fullscreen ifAbsent: [nil].
    r := w restore. w restore: nil.
    r isNil ifTrue: [^w reconfigure].
    w configure: {r at: 3. r at: 4}.
    w moveToX: r first y: (r at: 2).
    self restack
  ]
  minimize: w [
    w minimized: true.
    policy focused == w ifTrue: [(policy nextAfter: w) ifNotNil: [:k | self focus: k]].
    self restack
  ]
  unminimize: w [ w minimized: false. self focus: w ]
  "the client size and origin for an outer rectangle (the frame takes part of it)"
  contentSizeIn: aRect for: w [ | i | i := w insets. ^{aRect width - i first - (i at: 3) max: 1. aRect height - (i at: 2) - (i at: 4) max: 1} ]
  contentOriginIn: aRect for: w [ | i | i := w insets. ^{aRect left + i first. aRect top + (i at: 2)} ]
  "a window given an outer rectangle (a tile, a maximized area): placed, asked for the size"
  place: w in: aRect [
    | o |
    w configure: (w constrain: (self contentSizeIn: aRect for: w)).
    o := self contentOriginIn: aRect for: w.
    w moveToX: o first y: (o at: 2).
    self restack
  ]
  place: w at: aRect [ self place: w in: aRect ]
  "keyboard moves of the manager"
  move: w byX: dx y: dy [ self moveWindow: w toX: w x + dx y: w y + dy ]
  "a window dragged by the pointer, kept on the screen (its frame and title row)"
  moveWindow: w toX: x y: y [
    | p i |
    i := w insets.
    p := WmPolicy keepOnScreen: {x - i first. y - (i at: 2)} width: w width + i first + (i at: 3) in: policy workarea titleHeight: (i at: 2).
    w moveToX: p first + i first y: (p at: 2) + (i at: 2)
  ]
  "--- the frame under the pointer (95-wlzseat): hover, press, release"
  frameHover: w part: aPart [ windows do: [:k | k frameHover: ((k == w and: [aPart isSymbol and: [(#(#title #resize #side #outside) includes: aPart) not]]) ifTrue: [aPart] ifFalse: [nil])] ]
  "a box clicked on a frame (released over it)"
  frameAction: aBox on: w [
    aBox = #close ifTrue: [^w close].
    aBox = #minimize ifTrue: [^self minimize: w].
    aBox = #zoom ifTrue: [^(w states includes: #maximized) ifTrue: [self restore: w] ifFalse: [self maximize: w]]
  ]
  "moves and resizes asked by the client follow the pointer (95-wlzseat)"
  beginMove: w serial: s [ server seat isNil ifFalse: [server seat beginDrag: w kind: #move edges: 0 serial: s] ]
  beginResize: w serial: s edges: e [ server seat isNil ifFalse: [server seat beginDrag: w kind: #resize edges: e serial: s] ]
  "--- the manager's shortcuts this compositor knows (WindowManager shortcuts; the others are ignored)"
  cycleNext [ policy focused isNil ifFalse: [(policy nextAfter: policy focused) ifNotNil: [:w | self focus: w]] ]
  closeFocused [ policy focused ifNotNil: [:w | w close] ]
  minimizeFocused [ policy focused ifNotNil: [:w | self minimize: w] ]
  zoomFocused [ policy focused ifNotNil: [:w | (w states includes: #maximized) ifTrue: [self restore: w] ifFalse: [self maximize: w]] ]
  nextWorkspace [ self switchTo: policy currentDesk + 1 \\ policy workspaces size ]
  previousWorkspace [ self switchTo: policy currentDesk - 1 \\ policy workspaces size ]
  "--- workspaces and tiling"
  switchTo: n [ policy switchTo: n. self restack. (policy stacking reverse detect: [:k | k isMapped and: [policy isShown: k]] ifNone: [nil]) ifNotNil: [:k | self focus: k] ]
  toggleTiling [ policy toggleTiling. self retile ]
  retile [ policy retile. self restack ]
  "--- ping"
  addBase: aRes [ bases add: aRes ]
  forgetBase: aRes [ bases remove: aRes ifAbsent: [nil]. pings removeKey: aRes client ifAbsent: [nil] ]
  ping: aClient [
    | b |
    (pings includesKey: aClient) ifTrue: [^self].
    b := bases detect: [:r | r client == aClient] ifNone: [^self].
    pings at: aClient put: {server nextSerial. Delay millisecondClock}.
    b send: 'ping' args: {(pings at: aClient) first}
  ]
  pong: aClient serial: s [
    | p |
    p := pings at: aClient ifAbsent: [^self].
    p first = s ifFalse: [^self].
    pings removeKey: aClient.
    windows do: [:w | (w client == aClient and: [w isUnresponsive]) ifTrue: [w unresponsive: false]]
  ]
  "pings older than WmPolicy pingMs at time ms: the windows of those clients are not responding"
  checkPingsAt: ms [
    pings keysAndValuesDo: [:c :p | ms - (p at: 2) >= WmPolicy pingMs ifTrue: [
      windows do: [:w | (w client == c and: [w isUnresponsive not]) ifTrue: [w unresponsive: true]]]]
  ]
  "the topmost window under a point"
  windowAtX: px y: py [ ^(server viewAtX: px y: py) ifNotNil: [:v | v window] ]
]

"--- xdg-decoration: server-side decorations, the default; client-side when the client asks"
WlResource subclass: WlDecorationManagerRes [
  getToplevelDecoration: m [
    | t w d |
    t := client at: (m arg: 2) kind: WlXdgToplevelRes.
    t isNil ifTrue: [^self fail: 0 text: 'not a toplevel'].
    w := t window.
    (w decoration notNil and: [w decoration isAlive]) ifTrue: [^WaylandProtocolError object: (m arg: 1) code: 1 text: 'wayland: the toplevel already has a decoration'].
    w surface hasContent ifTrue: [^WaylandProtocolError object: (m arg: 1) code: 0 text: 'wayland: decoration after a buffer'].
    d := client add: ((WlToplevelDecorationRes client: client id: (m arg: 1)) window: w).
    w decoration: d.
    d choose: 2
  ]
]

WlResource subclass: WlToplevelDecorationRes [
  | window mode alive |
  window: w [ window := w. alive := true ]
  isAlive [ ^alive ]
  mode [ ^mode ]
  "the mode used (1 client-side, 2 server-side), sent, then applied with the next xdg_surface configure"
  choose: aMode [
    mode := aMode.
    self send: 'configure' args: {aMode}.
    window wantsFrame: aMode = 2.
    window xdgSurface hasAcked ifTrue: [window reconfigure]
  ]
  setMode: m [
    ((m arg: 1) = 1 or: [(m arg: 1) = 2]) ifFalse: [^self fail: 3 text: 'invalid mode'].
    self choose: (m arg: 1)
  ]
  unsetMode: m [ self choose: 2 ]
  "the client goes back to its own decorations"
  destroyed [ alive := false. window decoration == self ifTrue: [window wantsFrame: false] ]
]

WlServer extend [
  shell [ ^shell ]
  installShell [
    shell := WlShell server: self.
    self addGlobal: 'xdg_wm_base' version: 5 class: WlXdgWmBaseRes.
    self addGlobal: 'zxdg_decoration_manager_v1' version: 1 class: WlDecorationManagerRes
  ]
]


"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Delay Dictionary Object OrderedCollection Rect Set WaylandProtocolError WlResource WlServer WlSurfaceRes WlView WlWriter WmFrame WmFrameStyle WmPolicy"
