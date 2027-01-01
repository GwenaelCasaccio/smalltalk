"The window policy shared by the X11 window manager (95-wm.st) and the Wayland compositor
 (95-wl*.st), independent of their protocols (epic #616, step 5; docs/wm.md, docs/wayland.md).

 The class side holds the rules both use: where a window of a layer goes in a stacking order,
 cascade placement kept on the screen, the ping delay and the not-responding title. An instance is
 the whole policy of a compositor that has no older code of its own: the stacking order (bottom
 first) by layers with transients above their parent, the focus order, workspaces and tiling with
 the desktop's split tree (Tile, as the X11 manager's 95-wmtile.st). Its windows are any objects
 that answer layerRank, transientParent, desk, isSticky, isTileable, floatGeometry, floatGeometry:,
 x, y, width, height and bounds: (the tile Tile>>layoutIn: gives them)."
Object subclass: WmPolicy [
  | stacking focusOrder workspaces currentDesk cascade workarea titleHeight |
  "--- the rules both managers share"
  "where a window of layer rank goes on top of its layer in a stacking order (bottom first)"
  WmPolicy class >> topIndexIn: aStacking rank: rank [
    | i |
    i := 0.
    aStacking doWithIndex: [:k :n | k layerRank <= rank ifTrue: [i := n]].
    ^i + 1
  ]
  "where it goes at the bottom of its layer"
  WmPolicy class >> bottomIndexIn: aStacking rank: rank [
    aStacking doWithIndex: [:k :n | k layerRank >= rank ifTrue: [^n]].
    ^aStacking size + 1
  ]
  "a frame origin p moved so that 40 pixels of a frame fw wide and its title stay on area"
  WmPolicy class >> keepOnScreen: p width: fw in: area titleHeight: th [
    ^{(p first min: area right - 40) max: area left + 40 - fw. ((p at: 2) min: area bottom - th) max: area top}
  ]
  "the n-th place of the cascade (n from 0 to 9)"
  WmPolicy class >> cascade: n in: area [ ^{area left + 20 + (n * 24). area top + 20 + (n * 24)} ]
  "after this long without an answer to a ping (the desktop's unresponsiveMicros), a client is not responding"
  WmPolicy class >> pingMs [ ^Desktop unresponsiveMicros // 1000 ]
  WmPolicy class >> shownTitle: aTitle unresponsive: aBool [ ^aBool ifTrue: [aTitle , ' (not responding)'] ifFalse: [aTitle] ]
  "--- a policy"
  WmPolicy class >> workarea: aRect titleHeight: th [ ^self basicNew setWorkarea: aRect titleHeight: th ]
  setWorkarea: aRect titleHeight: th [
    workarea := aRect. titleHeight := th.
    stacking := OrderedCollection new. focusOrder := OrderedCollection new.
    workspaces := WmWorkspace defaults. currentDesk := 0. cascade := 0
  ]
  workarea [ ^workarea ]
  workarea: aRect [ workarea := aRect ]
  "bottom first"
  stacking [ ^stacking ]
  "most recently focused first"
  focusOrder [ ^focusOrder ]
  focused [ ^focusOrder isEmpty ifTrue: [nil] ifFalse: [focusOrder first] ]
  "--- stacking"
  add: w [ (stacking includes: w) ifFalse: [self raise: w] ]
  remove: w [
    stacking remove: w ifAbsent: [nil].
    focusOrder remove: w ifAbsent: [nil].
    workspaces do: [:ws | (ws tiles notNil and: [(ws tiles leafFor: w) notNil]) ifTrue: [ws tiles: (Tile remove: w from: ws tiles)]]
  ]
  "on top of its layer, with its transients above it"
  raise: w [
    | above |
    stacking remove: w ifAbsent: [nil].
    stacking add: w beforeIndex: (WmPolicy topIndexIn: stacking rank: w layerRank).
    above := stacking select: [:k | k transientParent == w and: [k ~~ w and: [k layerRank = w layerRank]]].
    above do: [:k | stacking remove: k. stacking add: k beforeIndex: (WmPolicy topIndexIn: stacking rank: k layerRank)]
  ]
  lower: w [
    stacking remove: w ifAbsent: [nil].
    stacking add: w beforeIndex: (WmPolicy bottomIndexIn: stacking rank: w layerRank)
  ]
  "--- focus"
  focus: w [ focusOrder remove: w ifAbsent: [nil]. focusOrder addFirst: w ]
  "the window that gets the focus after w (the switcher's next): the most recent other one shown"
  nextAfter: w [ ^focusOrder detect: [:k | k ~~ w and: [self isShown: k]] ifNone: [nil] ]
  "--- placement: a transient centred over its parent, the others in cascade; kept on the screen"
  placeWidth: fw height: fh parent: p [
    | pos |
    p notNil
      ifTrue: [pos := {p x + ((p width - fw) // 2). p y + ((p height - fh) // 2)}]
      ifFalse: [cascade := cascade + 1 \\ 10. pos := WmPolicy cascade: cascade in: workarea].
    ^WmPolicy keepOnScreen: pos width: fw in: workarea titleHeight: titleHeight
  ]
  "--- workspaces"
  workspaces [ ^workspaces ]
  currentDesk [ ^currentDesk ]
  workspace [ ^workspaces at: currentDesk + 1 ]
  isShown: w [ ^w desk isNil or: [w desk = currentDesk or: [w isSticky]] ]
  "switches the workspace shown; answers the windows that appear and those that go"
  switchTo: n [
    | before after |
    (n between: 0 and: workspaces size - 1) ifFalse: [^{#(). #()}].
    before := stacking select: [:w | self isShown: w].
    currentDesk := n.
    after := stacking select: [:w | self isShown: w].
    ^{after reject: [:w | before includes: w]. before reject: [:w | after includes: w]}
  ]
  moveWindow: w toDesk: n [ (n between: 0 and: workspaces size - 1) ifTrue: [w desk: n] ]
  "--- tiling"
  toggleTiling [ self workspace mode: (self workspace isTiling ifTrue: [#floating] ifFalse: [#tiling]) ]
  "the tiling of the workspace shown brought up to date (the X11 manager's retile without its
   protocol): windows that can no longer be tiled leave it and float back, new tileable ones come
   in next to the most recently focused tiled window, then each tiled window gets its tile (bounds:).
   Answers the windows whose geometry changed."
  retile [
    | ws leaves changed prev |
    ws := self workspace.
    changed := OrderedCollection new.
    leaves := OrderedCollection new.
    ws tiles isNil ifFalse: [ws tiles leavesInto: leaves].
    leaves do: [:l | | w |
      w := l window.
      ((stacking includes: w) and: [ws isTiling and: [w desk = currentDesk and: [w isTileable]]]) ifFalse: [
        ws tiles: (Tile remove: w from: ws tiles).
        (stacking includes: w) ifTrue: [self float: w. changed add: w]]].
    ws isTiling ifTrue: [
      stacking do: [:w |
        (w desk = currentDesk and: [w isTileable and: [ws tiles isNil or: [(ws tiles leafFor: w) isNil]]]) ifTrue: [
          w floatGeometry isNil ifTrue: [w floatGeometry: {w x. w y. w width. w height}].
          prev := focusOrder detect: [:k | k ~~ w and: [ws tiles notNil and: [(ws tiles leafFor: k) notNil]]] ifNone: [nil].
          ws tiles: (Tile insert: w after: prev into: ws tiles in: workarea)]]].
    ws tiles isNil ifFalse: [
      ws tiles layoutIn: workarea.
      leaves := OrderedCollection new.
      ws tiles leavesInto: leaves.
      leaves do: [:l | changed add: l window]].
    ^changed
  ]
  "back to its geometry before tiling"
  float: w [
    | g |
    g := w floatGeometry.
    w floatGeometry: nil.
    g isNil ifFalse: [w bounds: (Rect x: g first y: (g at: 2) width: (g at: 3) height: (g at: 4))]
  ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Desktop Object OrderedCollection Rect Tile WmWorkspace"
