"Workspaces and tiling for the window manager (epic #560, step 8; docs/wm.md).

 Workspaces (EWMH virtual desktops): _NET_NUMBER_OF_DESKTOPS (4 by default, 1 to 16),
 _NET_CURRENT_DESKTOP, _NET_DESKTOP_NAMES, _NET_WM_DESKTOP on every client (16rFFFFFFFF: sticky,
 on all); a pager switches with _NET_CURRENT_DESKTOP and moves a window with _NET_WM_DESKTOP. The
 frames of the other workspaces are unmapped (WM_STATE stays Normal, as EWMH asks).

 Tiling: per workspace, the desktop's own split tree (Tile, 93-desktop.st: same insertion next to
 the focused window along its longer side, same weights) over the work area in pixels. Dialogs,
 transients, fixed-size windows (minimum = maximum), fullscreen and maximized windows, docks and
 sticky windows float. A tiled window gets its tile less what its size hints refuse (increments,
 maximum): it leaves a gap rather than break them; it keeps its tile against ConfigureRequest.

 The layout survives a restart of the manager within the X session: _ST_WM_LAYOUT on the root
 (WmLayout), bounded and checked when read back (anything malformed is ignored and logged)."

Object subclass: WmWorkspace [
  | name mode tiles |
  WmWorkspace class >> named: aString [ ^self basicNew setName: aString ]
  WmWorkspace class >> defaults [ ^(1 to: 4) collect: [:i | self named: i printString] ]
  setName: s [ name := s. mode := #floating ]
  name [ ^name ]
  mode [ ^mode ]
  "#floating or #tiling"
  mode: aSymbol [ mode := aSymbol ]
  isTiling [ ^mode == #tiling ]
  "the root of its Tile tree (nil: none)"
  tiles [ ^tiles ]
  tiles: aTile [ tiles := aTile ]
  printOn: aStream [ aStream nextPutAll: 'WmWorkspace('; nextPutAll: name; space; print: mode; nextPut: $) ]
]

"_ST_WM_LAYOUT, CARDINAL: 1 (version), the current workspace, the count, then for each workspace
 its mode (0 floating, 1 tiling) and its tree: 0 (none); 1 window (a leaf); 2 orientation (0
 horizontal, 1 vertical) n, n weights, n trees. Read back by decode:, which raises X11Error on
 anything else (sizes, depth, counts and weights bounded)."
Object subclass: WmLayout [
  WmLayout class >> maxCardinals [ ^4096 ]
  WmLayout class >> maxDepth [ ^16 ]
  WmLayout class >> maxKids [ ^64 ]
  WmLayout class >> maxWeight [ ^1000000 ]
  WmLayout class >> encode: workspaces current: n [
    | out |
    out := OrderedCollection new.
    out add: 1; add: n; add: workspaces size.
    workspaces do: [:w | out add: (w isTiling ifTrue: [1] ifFalse: [0]). self encodeTree: w tiles into: out].
    ^out asArray
  ]
  WmLayout class >> encodeTree: t into: out [
    t isNil ifTrue: [^out add: 0].
    t isLeaf ifTrue: [^out add: 1; add: t window window].
    out add: 2; add: (t isHorizontal ifTrue: [0] ifFalse: [1]); add: t kids size.
    t weights do: [:w | out add: ((w max: 1) min: self maxWeight)].
    t kids do: [:k | self encodeTree: k into: out]
  ]
  "{current. {{mode. tree}…}}: a tree is nil, {#leaf. window} or {#split. orientation. weights. trees}"
  WmLayout class >> decode: cardinals [
    | r cur n spaces |
    cardinals size > self maxCardinals ifTrue: [^self bad: 'too long'].
    r := ReadStream on: cardinals asArray.
    (self next: r) = 1 ifFalse: [^self bad: 'version'].
    cur := self next: r. n := self next: r.
    (n between: 1 and: WindowManager maxWorkspaces) ifFalse: [^self bad: 'count'].
    (cur between: 0 and: n - 1) ifFalse: [^self bad: 'current'].
    spaces := (1 to: n) collect: [:i | | m |
      m := self next: r.
      (m between: 0 and: 1) ifFalse: [^self bad: 'mode'].
      {m = 1 ifTrue: [#tiling] ifFalse: [#floating]. self decodeTree: r depth: 0}].
    r atEnd ifFalse: [^self bad: 'trailing values'].
    ^{cur. spaces}
  ]
  WmLayout class >> bad: aString [ ^X11Error new signal: 'wm layout: ' , aString ]
  WmLayout class >> next: r [
    | v |
    r atEnd ifTrue: [^self bad: 'truncated'].
    v := r next.
    (v isInteger and: [v >= 0]) ifFalse: [^self bad: 'not a cardinal'].
    ^v
  ]
  WmLayout class >> decodeTree: r depth: d [
    | k o n ws kids |
    d > self maxDepth ifTrue: [^self bad: 'too deep'].
    k := self next: r.
    k = 0 ifTrue: [^nil].
    k = 1 ifTrue: [^{#leaf. self next: r}].
    k = 2 ifFalse: [^self bad: 'node kind'].
    o := self next: r.
    (o between: 0 and: 1) ifFalse: [^self bad: 'orientation'].
    n := self next: r.
    (n between: 2 and: self maxKids) ifFalse: [^self bad: 'children'].
    ws := (1 to: n) collect: [:i | | w |
      w := self next: r.
      (w between: 1 and: self maxWeight) ifFalse: [^self bad: 'weight'].
      w].
    kids := (1 to: n) collect: [:i | | t |
      t := self decodeTree: r depth: d + 1.
      t isNil ifTrue: [^self bad: 'empty child'].
      t].
    ^{#split. o = 0 ifTrue: [#horizontal] ifFalse: [#vertical]. ws. kids}
  ]
  "the Tile tree of a decoded tree with the clients aBlock answers for its windows (nil: left out);
   splits left with one child are replaced by it"
  WmLayout class >> tileOf: spec clients: aBlock [
    | t ws kids |
    spec isNil ifTrue: [^nil].
    spec first == #leaf ifTrue: [^(aBlock value: (spec at: 2)) ifNotNil: [:c | Tile leaf: c]].
    t := Tile split: (spec at: 2).
    ws := spec at: 3. kids := spec at: 4.
    1 to: kids size do: [:i |
      (self tileOf: (kids at: i) clients: aBlock) ifNotNil: [:k | t add: k weight: (ws at: i) at: t kids size + 1]].
    t kids isEmpty ifTrue: [^nil].
    t kids size = 1 ifTrue: [ | only | only := t kids first. only parent: nil. ^only].
    ^t
  ]
]

WmClient extend [
  "its workspace (0-based), 16rFFFFFFFF on all, nil before it is placed"
  desk [ ^desk ]
  desk: n [ desk := n ]
  isSticky [ ^desk = 16rFFFFFFFF ]
  "its geometry before it was tiled {x. y. width. height}"
  floatGeometry [ ^floatGeometry ]
  floatGeometry: a [ floatGeometry := a ]
  "its tile (Tile>>layoutIn: sets it)"
  bounds: aRect [ tileRect := aRect ]
  tileRect [ ^tileRect ]
]

WindowManager extend [
  WindowManager class >> maxWorkspaces [ ^16 ]
  WindowManager class >> stickyDesk [ ^16rFFFFFFFF ]
  workspaces [ ^workspaces ]
  currentDesk [ ^currentDesk ]
  workspace [ ^workspaces at: currentDesk + 1 ]
  "is c on the workspace shown (sticky windows are on all)"
  isShown: c [ ^c desk isNil or: [c desk = currentDesk or: [c isSticky]] ]
  readDesktop: p of: c [
    | v |
    v := [p cardinals] on: X11Error do: [:e | self malformed: '_NET_WM_DESKTOP' of: c. e return: #()].
    c desk: ((v notEmpty and: [v first < WindowManager maxWorkspaces or: [v first = WindowManager stickyDesk]]) ifTrue: [v first] ifFalse: [nil])
  ]
  "after managing: on its workspace (the shown one by default), hidden if it is another"
  placeOnWorkspace: c [
    (c desk isNil or: [c isSticky not and: [c desk >= workspaces size]]) ifTrue: [c desk: currentDesk].
    self writeDesktop: c.
    (self isShown: c) ifFalse: [
      conn unmapWindow: c frame.
      focused == c ifTrue: [self unfocus: c. focused := nil. self focusNext]].
    self retile
  ]
  writeDesktop: c [ conn changeProperty: c window atom: (self atom: '_NET_WM_DESKTOP') type: 6 format: 32 data: {c desk} ]
  workspacesChanged [
    | names |
    running ifFalse: [^self].
    conn changeProperty: root atom: (self atom: '_NET_NUMBER_OF_DESKTOPS') type: 6 format: 32 data: {workspaces size}.
    conn changeProperty: root atom: (self atom: '_NET_CURRENT_DESKTOP') type: 6 format: 32 data: {currentDesk}.
    names := WriteStream on: (String new: 32).
    workspaces do: [:w | names nextPutAll: w name; nextPut: (Character value: 0)].
    conn changeProperty: root atom: (self atom: '_NET_DESKTOP_NAMES') type: (self atom: 'UTF8_STRING') format: 8 data: names contents.
    self saveLayout
  ]
  saveLayout [
    running ifFalse: [^self].
    conn changeProperty: root atom: (self atom: '_ST_WM_LAYOUT') type: 6 format: 32 data: (WmLayout encode: workspaces current: currentDesk)
  ]

  "--- switching and moving"
  switchToDesk: n [
    | next |
    (n isInteger and: [n between: 0 and: workspaces size - 1]) ifFalse: [^self].
    n = currentDesk ifTrue: [^self].
    popup isNil ifFalse: [self closePopup].
    drag isNil ifFalse: [self releaseDrag].
    currentDesk := n.
    "the new frames first, then the old ones go (less flicker)"
    clients do: [:c | (c isIconic not and: [self isShown: c]) ifTrue: [conn mapWindow: c frame]].
    clients do: [:c | (c isIconic not and: [(self isShown: c) not]) ifTrue: [conn unmapWindow: c frame]].
    (focused notNil and: [(self isShown: focused) not]) ifTrue: [self unfocus: focused. focused := nil].
    next := focusOrder detect: [:c | (self isShown: c) and: [c isIconic not and: [c acceptsInput]]] ifNone: [nil].
    next isNil ifTrue: [self focusNext] ifFalse: [self focus: next].
    self workspacesChanged.
    self retile
  ]
  nextWorkspace [ self switchToDesk: currentDesk + 1 \\ workspaces size ]
  previousWorkspace [ self switchToDesk: currentDesk - 1 \\ workspaces size ]
  sendFocusedToNextWorkspace [ focused isNil ifFalse: [self moveClient: focused toDesk: currentDesk + 1 \\ workspaces size] ]
  sendFocusedToPreviousWorkspace [ focused isNil ifFalse: [self moveClient: focused toDesk: currentDesk - 1 \\ workspaces size] ]
  moveClient: c toDesk: n [
    (n isInteger and: [(n between: 0 and: workspaces size - 1) or: [n = WindowManager stickyDesk]])
      ifFalse: [^self malformed: '_NET_WM_DESKTOP message' of: c].
    self untile: c.
    c desk: n.
    self writeDesktop: c.
    c isIconic ifFalse: [(self isShown: c) ifTrue: [conn mapWindow: c frame] ifFalse: [conn unmapWindow: c frame]].
    (focused == c and: [(self isShown: c) not]) ifTrue: [self unfocus: c. focused := nil. self focusNext].
    self retile
  ]
  "root messages of a pager: switching, the count"
  workspaceMessage: t data: d [
    t = (self atom: '_NET_CURRENT_DESKTOP') ifTrue: [self switchToDesk: d first. ^true].
    t = (self atom: '_NET_NUMBER_OF_DESKTOPS') ifTrue: [self setWorkspaceCount: d first. ^true].
    ^false
  ]
  "fewer workspaces: the windows of those removed go to the last one kept"
  setWorkspaceCount: n [
    | old |
    (n isInteger and: [n between: 1 and: WindowManager maxWorkspaces]) ifFalse: [^self].
    n = workspaces size ifTrue: [^self].
    currentDesk >= n ifTrue: [self switchToDesk: n - 1].
    old := workspaces.
    workspaces := (1 to: n) collect: [:i | i <= old size ifTrue: [old at: i] ifFalse: [WmWorkspace named: i printString]].
    clients do: [:c | (c isSticky not and: [c desk notNil and: [c desk >= n]]) ifTrue: [self moveClient: c toDesk: n - 1]].
    self updateWorkarea.
    self workspacesChanged.
    self retile
  ]

  "--- tiling"
  "tiled on its workspace: a normal top-level window that can be resized, shown, neither fullscreen
   nor maximized, nor sticky"
  isTileable: c [
    (c isIconic or: [c isSticky or: [c desk isNil]]) ifTrue: [^false].
    c transientFor isNil ifFalse: [^false].
    c windowType == #normal ifFalse: [^false].
    (c isFullscreen or: [(c netStates includes: #maximizedVert) or: [(c netStates includes: #maximizedHorz) or: [c netStates includes: #modal]]]) ifTrue: [^false].
    ^c sizeHints minSize ~= c sizeHints maxSize
  ]
  isTiled: c [
    | ws |
    (c desk isInteger and: [c desk < workspaces size]) ifFalse: [^false].
    ws := workspaces at: c desk + 1.
    ^ws tiles notNil and: [(ws tiles leafFor: c) notNil]
  ]
  untile: c [
    workspaces do: [:ws | (ws tiles notNil and: [(ws tiles leafFor: c) notNil]) ifTrue: [ws tiles: (Tile remove: c from: ws tiles)]].
    c floatGeometry isNil ifFalse: [self float: c]
  ]
  "the tiling of the shown workspace brought up to date: windows that can no longer be tiled leave
   it (back to where they floated), new ones come in next to the focused window, then every tiled
   window is placed in its tile"
  retile [
    | ws leaves prev |
    running ifFalse: [^self].
    ws := self workspace.
    leaves := OrderedCollection new.
    ws tiles isNil ifFalse: [ws tiles leavesInto: leaves].
    leaves do: [:l | | c |
      c := l window.
      ((clients includesKey: c window) and: [ws isTiling and: [c desk = currentDesk and: [self isTileable: c]]]) ifFalse: [
        ws tiles: (Tile remove: c from: ws tiles).
        (clients includesKey: c window) ifTrue: [self float: c]]].
    ws isTiling ifTrue: [
      clientsInOrder do: [:c |
        ((clients includesKey: c window) and: [c desk = currentDesk and: [(self isTileable: c) and: [ws tiles isNil or: [(ws tiles leafFor: c) isNil]]]]) ifTrue: [
          c floatGeometry isNil ifTrue: [c floatGeometry: {c x. c y. c width. c height}].
          "next to the most recently focused tiled window (the desktop: next to the active one)"
          prev := focusOrder detect: [:k | k ~~ c and: [ws tiles notNil and: [(ws tiles leafFor: k) notNil]]] ifNone: [nil].
          ws tiles: (Tile insert: c after: prev into: ws tiles in: workarea)]]].
    ws tiles isNil ifFalse: [
      ws tiles layoutIn: workarea.
      leaves := OrderedCollection new.
      ws tiles leavesInto: leaves.
      leaves do: [:l | self guard: [self fit: l window] about: l window]].
    self saveLayout
  ]
  "c in its tile: the client size the tile leaves, as its size hints allow"
  fit: c [
    | r st size |
    r := c tileRect.
    st := self styleOf: c.
    size := c sizeHints constrainWidth: (r width - (st frameWidthFor: 0) max: 1) height: (r height - (st frameHeightFor: 0) max: 1).
    c x: r left y: r top.
    c width: size first height: (size at: 2).
    self layout: c.
    self show: c rect: (c decor width: (st frameWidthFor: c width) height: (st frameHeightFor: c height)).
    self sendConfigureNotify: c
  ]
  "back to its geometry before tiling"
  float: c [
    | g |
    g := c floatGeometry.
    c floatGeometry: nil.
    g isNil ifTrue: [^self].
    c x: g first y: (g at: 2).
    c width: (g at: 3) height: (g at: 4).
    self layout: c.
    self show: c rect: (c decor width: ((self styleOf: c) frameWidthFor: c width) height: ((self styleOf: c) frameHeightFor: c height)).
    self sendConfigureNotify: c
  ]
  toggleTiling [
    | ws |
    ws := self workspace.
    ws mode: (ws isTiling ifTrue: [#floating] ifFalse: [#tiling]).
    self retile
  ]
  "the split around the focused window turns (side by side, one above the other)"
  rotateFocusedSplit [
    | leaf |
    (focused isNil or: [self workspace tiles isNil]) ifTrue: [^self].
    leaf := self workspace tiles leafFor: focused.
    (leaf isNil or: [leaf parent isNil]) ifTrue: [^self].
    leaf parent orientation: (leaf parent isHorizontal ifTrue: [#vertical] ifFalse: [#horizontal]).
    self retile
  ]
  focusLeft [ self focusToward: -1 dy: 0 ]
  focusRight [ self focusToward: 1 dy: 0 ]
  focusUp [ self focusToward: 0 dy: -1 ]
  focusDown [ self focusToward: 0 dy: 1 ]
  "the nearest shown window whose center lies in that direction from the focused one's"
  focusToward: dx dy: dy [
    | here best bestD |
    focused isNil ifTrue: [^self focusNext].
    here := self centerOf: focused.
    best := nil. bestD := nil.
    self shownClients do: [:c | c ~~ focused ifTrue: [ | p along across d |
      p := self centerOf: c.
      along := (p first - here first) * dx + ((p at: 2) - (here at: 2) * dy).
      across := ((p first - here first) * dy) abs + ((p at: 2) - (here at: 2) * dx) abs.
      along > 0 ifTrue: [
        d := along + (across * 2).
        (bestD isNil or: [d < bestD]) ifTrue: [best := c. bestD := d]]]].
    best isNil ifFalse: [self raise: best. self focus: best]
  ]
  centerOf: c [
    | st |
    st := self styleOf: c.
    ^{c x + ((st frameWidthFor: c width) // 2). c y + ((st frameHeightFor: c height) // 2)}
  ]

  "--- the layout of the last manager"
  "the stored layout: the workspaces, their modes and the current one are restored now (before the
   windows are adopted); the trees, once they are (restoreTiles:)"
  readLayout [
    | p spec |
    p := [conn getProperty: root atom: (self atom: '_ST_WM_LAYOUT') type: 6 maxBytes: WmLayout maxCardinals * 4]
      on: X11Error do: [:e | e return: nil].
    (p isNil or: [p isNone]) ifTrue: [^nil].
    spec := [WmLayout decode: p cardinals] on: X11Error do: [:e | self note: 'malformed _ST_WM_LAYOUT: ' , e messageText. e return: nil].
    spec isNil ifTrue: [^nil].
    workspaces := (1 to: (spec at: 2) size) collect: [:i | | w |
      w := i <= workspaces size ifTrue: [workspaces at: i] ifFalse: [WmWorkspace named: i printString].
      w mode: ((spec at: 2) at: i) first.
      w].
    currentDesk := spec first.
    ^spec
  ]
  restoreTiles: spec [
    | used |
    spec isNil ifFalse: [
      used := Set new.
      (spec at: 2) doWithIndex: [:s :i | | ws |
        ws := workspaces at: i.
        ws tiles: (WmLayout tileOf: (s at: 2) clients: [:w | | c |
          c := clients at: w ifAbsent: [nil].
          (c notNil and: [(used includes: c) not and: [c desk = (i - 1) and: [self isTileable: c]]])
            ifTrue: [used add: c. c] ifFalse: [nil]])]].
    clients do: [:c | (self isShown: c) ifFalse: [conn unmapWindow: c frame]].
    self updateWorkarea.
    self workspacesChanged.
    self retile
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Character Object OrderedCollection ReadStream Set String Tile WindowManager WmClient WriteStream X11Error"
