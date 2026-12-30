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

"One frame: its client, its Form, its state (active, hovered and pressed box)"
Object subclass: WmFrame [
  | style window width height title active hover pressed form |
  WmFrame class >> style: aStyle window: anId [ ^self basicNew setStyle: aStyle window: anId ]
  setStyle: aStyle window: anId [ style := aStyle. window := anId. title := ''. active := false. width := 0. height := 0 ]
  style [ ^style ]
  style: aStyle [ style := aStyle. form := nil ]
  window [ ^window ]
  form [ ^form ]
  width [ ^width ]
  height [ ^height ]
  title [ ^title ]
  isActive [ ^active ]
  hover [ ^hover ]
  pressed [ ^pressed ]
  tabWidth [ ^style tabWidthFor: title frameWidth: width ]
  zoom [ ^style canZoom: width ]
  tabRect [ ^Rect x: 0 y: 0 width: width height: style titleHeight ]
  "--- changes; each answers the rectangle to send (nil: nothing changed)"
  width: w height: h [
    (w = width and: [h = height and: [form notNil or: [style isBare]]]) ifTrue: [^nil].
    width := w max: 1. height := h max: 1.
    "a bare frame is covered by its client: nothing to paint or keep"
    style isBare ifTrue: [form := nil. ^nil].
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
    | c desk ink cy |
    (form isNil or: [form width ~= width or: [form height ~= height]])
      ifTrue: [form := Form width: width height: height color: style desk].
    c := PixelCanvas on: form.
    desk := style desk. ink := style ink.
    c fill: form bounds color: desk.
    self drawTabOn: c.
    cy := style titleHeight.
    "the 1-pixel line under the title row and the sides, around the client"
    c fill: (Rect x: 0 y: cy width: width height: 1) color: ink.
    c fill: (Rect x: 0 y: cy width: style left height: (height - cy - style bottom max: 0)) color: ink.
    c fill: (Rect x: width - style right y: cy width: style right height: (height - cy - style bottom max: 0)) color: ink.
    height >= style bottom ifTrue: [
      c draw: (style look imageOf: #wframe width: width height: style bottom data: {#bottom. active} paper: desk)
        atX: 0 y: height - style bottom].
    ^form bounds
  ]
  paintTab [
    form isNil ifTrue: [^nil].
    self drawTabOn: (PixelCanvas on: form).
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
    bits := form bits. stride := form width * 4.
    r top to: r bottom - 1 do: [:y |
      r left to: r right - 1 do: [:x | | i |
        i := y * stride + (x * 4) + 1.
        bits at: i put: 255 - (bits at: i).
        bits at: i + 1 put: 255 - (bits at: i + 1).
        bits at: i + 2 put: 255 - (bits at: i + 2)]]
  ]
  printOn: aStream [ aStream nextPutAll: 'WmFrame('; print: window; space; print: title; nextPut: $) ]
]

"unit of the kernel: free names (82-units.st, checked by tests/sunit/kernelunits.st)"
"requires: Array Form MonolitheTheme Object OrderedCollection PixelCanvas PixelLook Rect Utf8"
