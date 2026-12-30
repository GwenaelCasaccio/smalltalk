"Frames of the window manager in the Monolithe theme (epic #560, step 4; docs/wm.md): a frame is
 painted into a Form by the desktop's own PixelLook decorations (#wtitle for the title tab, #wframe
 for the resize bar), then the changed rectangles go to the X frame window with PutImage. No second
 drawing of the theme, no transparency: what is not the frame's (right of the title tab) is the
 theme's desk colour.

   +-------------tab-------------+.........desk.........
   |[x]  ===== title =====  [_][+]|.....................
   +--------------------------------------------------+   1 px ink line
   |                     client                       |   1 px ink sides
   +==corner==+============= resize bar =====+==corner==+

 The Form is kept: an Expose is answered from it without painting again; a change of title, focus or
 box state paints only the tab."

"Geometry and look of the frames of one theme (shared by every frame)"
Object subclass: WmFrameStyle [
  | theme look cellW cellH titleHeight sideWidth bottomHeight |
  WmFrameStyle class >> theme: aTheme [ ^self basicNew setTheme: aTheme ]
  WmFrameStyle class >> default [ ^self theme: MonolitheTheme default ]
  setTheme: t [
    | f |
    theme := t.
    f := t font: #code.
    cellW := f cellWidth. cellH := f height.
    look := PixelLook theme: t cellWidth: cellW height: cellH.
    titleHeight := cellH.
    sideWidth := 1.
    bottomHeight := t px: 9
  ]
  theme [ ^theme ]
  look [ ^look ]
  "no frame at all (WmBareStyle: undecorated and fullscreen clients)"
  isBare [ ^false ]
  "client offsets in the frame"
  left [ ^sideWidth ]
  top [ ^titleHeight + 1 ]
  right [ ^sideWidth ]
  bottom [ ^bottomHeight ]
  titleHeight [ ^titleHeight ]
  frameWidthFor: clientWidth [ ^clientWidth + self left + self right ]
  frameHeightFor: clientHeight [ ^clientHeight + self top + self bottom ]
  desk [ ^theme color: #deskA ]
  ink [ ^theme color: #ink ]
  "titles are cut before layout (bytes, on a character boundary): a client cannot make the manager
   measure a long text"
  maxTitleBytes [ ^400 ]
  cutTitle: aString [
    | k |
    aString size <= self maxTitleBytes ifTrue: [^aString].
    k := self maxTitleBytes.
    [k > 0 and: [Utf8 isContinuation: (aString at: k + 1) value]] whileTrue: [k := k - 1].
    ^aString copyFrom: 1 to: k
  ]
  "width of the title tab, as the desktop's (Window>>tabColumns): about a cell per character plus the
   boxes, never wider than the frame"
  tabWidthFor: aTitle frameWidth: w [ ^((((Utf8 columnsOf: aTitle) + 15) max: 17) * cellW) min: w ]
  canZoom: frameWidth [ ^frameWidth >= (12 * cellW) ]
  "the boxes of an active title tab, as PixelLook>>windowTitle:… draws them: {name. rect}"
  boxesIn: tabWidth zoom: zoom [
    | box h r |
    box := theme px: 13. h := titleHeight.
    r := OrderedCollection new.
    r add: {#close. Rect x: (theme px: 4) y: h - box // 2 width: box height: box}.
    zoom ifTrue: [
      r add: {#zoom. Rect x: tabWidth - (theme px: 4) - box y: h - box // 2 width: box height: box}.
      r add: {#minimize. Rect x: tabWidth - (theme px: 4) - box - (theme px: 3) - box y: h - box // 2 width: box height: box}].
    ^r asArray
  ]
  "core cursor font glyphs for the desktop's pointer names (X11 cursorfont.h)"
  WmFrameStyle class >> cursorGlyphs [
    ^#(#arrow 68 #move 52 #resize 14 #resizeH 108 #resizeV 116 #hand 60 #wait 150 #forbidden 0)
  ]
  WmFrameStyle class >> glyphOf: aName [
    | g i |
    g := self cursorGlyphs.
    i := g indexOf: aName.
    ^i = 0 ifTrue: [68] ifFalse: [g at: i + 1]
  ]
]

"One frame: its client, the pixels that can be seen, its state (active, hovered and pressed box).
 Only the bands around the client are kept (step 10): the title band (title row and the line under
 it) and the resize bar, plus an ink strip reused for the sides, so the memory is proportional to
 the frame's width, never to its area (a client can ask for 16384 x 16384). The interior is the
 frame window's background (the desk), under the client. form composes the whole frame, for
 tests and tools."
Object subclass: WmFrame [
  | style window width height title active hover pressed topBand bottomBand side |
  WmFrame class >> style: aStyle window: anId [ ^self basicNew setStyle: aStyle window: anId ]
  "rows of the ink strip sent for the sides"
  WmFrame class >> sideRows [ ^64 ]
  setStyle: aStyle window: anId [ style := aStyle. window := anId. title := ''. active := false. width := 0. height := 0 ]
  style [ ^style ]
  style: aStyle [ style := aStyle. topBand := nil. bottomBand := nil. side := nil ]
  window [ ^window ]
  width [ ^width ]
  height [ ^height ]
  title [ ^title ]
  isActive [ ^active ]
  hover [ ^hover ]
  pressed [ ^pressed ]
  tabWidth [ ^style tabWidthFor: title frameWidth: width ]
  zoom [ ^style canZoom: width ]
  tabRect [ ^Rect x: 0 y: 0 width: width height: style titleHeight ]
  bounds [ ^Rect x: 0 y: 0 width: width height: height ]
  "painted (a bare frame never is)"
  hasPixels [ ^topBand notNil ]
  "bytes kept for this frame's pixels"
  pixelBytes [
    ^{topBand. bottomBand. side} inject: 0 into: [:n :f | f isNil ifTrue: [n] ifFalse: [n + (f width * f height * 4)]]
  ]
  "the whole frame as one Form (the interior the desk): for tests and tools, never kept"
  form [
    | f c ink mid |
    topBand isNil ifTrue: [^nil].
    f := Form width: width height: height color: style desk.
    c := PixelCanvas on: f.
    c draw: topBand atX: 0 y: 0.
    ink := style ink.
    mid := height - style top - style bottom max: 0.
    c fill: (Rect x: 0 y: style top width: style left height: mid) color: ink.
    c fill: (Rect x: width - style right y: style top width: style right height: mid) color: ink.
    bottomBand isNil ifFalse: [c draw: bottomBand atX: 0 y: height - style bottom].
    ^f
  ]
  "--- changes; each answers the rectangle to send (nil: nothing changed)"
  width: w height: h [
    (w = width and: [h = height and: [topBand notNil or: [style isBare]]]) ifTrue: [^nil].
    width := w max: 1. height := h max: 1.
    "a bare frame is covered by its client: nothing to paint or keep"
    style isBare ifTrue: [topBand := nil. bottomBand := nil. side := nil. ^nil].
    ^self paintAll
  ]
  title: aString [
    | t |
    t := style cutTitle: aString.
    t = title ifTrue: [^nil].
    title := t.
    ^self paintTab
  ]
  active: aBool [
    aBool = active ifTrue: [^nil].
    active := aBool. hover := nil. pressed := nil.
    ^self paintTab
  ]
  "the box under the pointer (nil: none) and the one held down"
  hover: aBox [ aBox = hover ifTrue: [^nil]. hover := aBox. ^self paintTab ]
  pressed: aBox [ aBox = pressed ifTrue: [^nil]. pressed := aBox. ^self paintTab ]
  "the box at a point of the frame (only an active tab has boxes)"
  boxAtX: x y: y [
    (active not or: [style isBare]) ifTrue: [^nil].
    (style boxesIn: self tabWidth zoom: self zoom) do: [:b | ((b at: 2) containsX: x y: y) ifTrue: [^b first]].
    ^nil
  ]
  "where the pointer is: #title, a box name, #resize (bottom bar), #side or #client"
  partAtX: x y: y [
    | b |
    style isBare ifTrue: [^#client].
    y < style titleHeight ifTrue: [
      b := self boxAtX: x y: y.
      b notNil ifTrue: [^b].
      ^x < self tabWidth ifTrue: [#title] ifFalse: [#outside]].
    y >= (height - style bottom) ifTrue: [^#resize].
    (x < style left or: [x >= (width - style right) or: [y < style top]]) ifTrue: [^#side].
    ^#client
  ]
  "--- painting"
  paintAll [
    | c th sw |
    th := style top min: height.
    (topBand isNil or: [topBand width ~= width or: [topBand height ~= th]])
      ifTrue: [topBand := Form width: width height: th color: style desk].
    c := PixelCanvas on: topBand.
    c fill: topBand bounds color: style desk.
    self drawTabOn: c.
    "the 1-pixel line under the title row"
    c fill: (Rect x: 0 y: style titleHeight width: width height: 1) color: style ink.
    bottomBand := height >= style bottom
      ifTrue: [style look imageOf: #wframe width: width height: style bottom data: {#bottom. active} paper: style desk]
      ifFalse: [nil].
    sw := style left max: style right.
    (side isNil or: [side width ~= sw]) ifTrue: [side := Form width: (sw max: 1) height: self class sideRows color: style ink].
    ^self bounds
  ]
  paintTab [
    topBand isNil ifTrue: [^nil].
    self drawTabOn: (PixelCanvas on: topBand).
    ^self tabRect
  ]
  drawTabOn: c [
    | tw img |
    tw := self tabWidth.
    c fill: self tabRect color: style desk.
    img := style look imageOf: #wtitle width: tw height: style titleHeight data: {title. active. self zoom} paper: style desk.
    c draw: img atX: 0 y: 0.
    "box states: hovered, an inner frame; pressed, inverted"
    active ifTrue: [
      (style boxesIn: tw zoom: self zoom) do: [:b |
        b first = pressed
          ifTrue: [self invert: (b at: 2) on: c]
          ifFalse: [b first = hover ifTrue: [c frame: ((b at: 2) insetBy: 1) color: (style theme color: #hi)]]]]
  ]
  invert: r on: c [
    | bits stride |
    bits := topBand bits. stride := topBand width * 4.
    r top to: r bottom - 1 do: [:y |
      r left to: r right - 1 do: [:x | | i |
        i := y * stride + (x * 4) + 1.
        bits at: i put: 255 - (bits at: i).
        bits at: i + 1 put: 255 - (bits at: i + 1).
        bits at: i + 2 put: 255 - (bits at: i + 2)]]
  ]
  "--- sending: the pieces of a rectangle of the frame that have pixels of their own, each as
   aBlock value: aForm value: its rectangle value: x value: y (where it goes in the frame); the
   interior is left to the frame window's background"
  piecesIn: aRect do: aBlock [
    | r mid sh |
    topBand isNil ifTrue: [^self].
    r := aRect intersect: self bounds.
    r isEmpty ifTrue: [^self].
    self piece: topBand at: 0 in: r do: aBlock.
    (bottomBand notNil and: [height - style bottom >= topBand height])
      ifTrue: [self piece: bottomBand at: height - style bottom in: r do: aBlock].
    mid := height - topBand height - (bottomBand isNil ifTrue: [0] ifFalse: [style bottom]).
    mid <= 0 ifTrue: [^self].
    sh := self class sideRows.
    {Rect x: 0 y: topBand height width: style left height: mid.
     Rect x: width - style right y: topBand height width: style right height: mid} do: [:strip | | s |
      s := strip intersect: r.
      (s isEmpty or: [s width <= 0]) ifFalse: [
        s top to: s bottom - 1 by: sh do: [:y |
          aBlock value: side value: (Rect x: 0 y: 0 width: s width height: (sh min: s bottom - y)) value: s left value: y]]]
  ]
  piece: aForm at: y0 in: r do: aBlock [
    | s |
    s := r intersect: (Rect x: 0 y: y0 width: aForm width height: aForm height).
    s isEmpty ifTrue: [^self].
    aBlock value: aForm value: (Rect x: s left y: s top - y0 width: s width height: s height) value: s left value: s top
  ]
  printOn: aStream [ aStream nextPutAll: 'WmFrame('; print: window; space; print: title; nextPut: $) ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Form MonolitheTheme Object OrderedCollection PixelCanvas PixelLook Rect Utf8"
