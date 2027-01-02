"Vector engine (93-vector.st): geometry figures with constraints. A GeoFigure holds named elements
 defined from earlier ones, as in dynamic geometry software:
 - free points (GeoFigure>>point:x:y:), the only ones that can be moved;
 - a point on a segment at a fraction t of it (pointOn:segment:at:), which slides along it;
 - constructed points: midpoint (midpoint:of:and:), intersection of two lines (intersection:of:and:),
   foot of the perpendicular from a point to a line (foot:from:to:);
 - segments, lines through two points, circles by their centre and a point on them.
 Coordinates are exact (integers and fractions): a midpoint of integers stays exact, and the
 constraints hold exactly after any move (GeoFigure>>violations is empty). Moving a point recomputes
 the elements that depend on it, in their order of definition. A move that leaves a construction
 without meaning (parallel lines, a segment of length 0) is refused and changes nothing.
 GeoView shows a figure and lets it be manipulated: the mouse drags a free point (or slides a point
 on its segment); with the keyboard Space chooses the point and the arrow keys move it by one unit."

VectorError subclass: GeoError [ ]

Object subclass: GeoElement [
  | name kind refs data |
  GeoElement class >> name: n kind: k refs: r data: d [ ^self new setName: n kind: k refs: r data: d ]
  setName: n kind: k refs: r data: d [ name := n. kind := k. refs := r. data := d ]
  name [ ^name ]
  "#free #on #midpoint #intersection #foot #segment #line #circle"
  kind [ ^kind ]
  refs [ ^refs ]
  data [ ^data ]
  data: anObject [ data := anObject ]
  isPoint [ ^#(#free #on #midpoint #intersection #foot) includes: kind ]
  isMovable [ ^kind == #free or: [kind == #on] ]
]

Object subclass: GeoFigure [
  | width height elements order positions selected |
  GeoFigure class >> maxElements [ ^500 ]
  GeoFigure class >> width: w height: h [ ^self new setWidth: w height: h ]
  setWidth: w height: h [
    VecScene width: w height: h.
    width := w. height := h. elements := Dictionary new. order := OrderedCollection new. positions := Dictionary new
  ]
  width [ ^width ]
  height [ ^height ]
  names [ ^order asArray ]
  at: aName [ ^elements at: aName ifAbsent: [GeoError signal: 'geometry: no element ' , aName printString] ]
  "the position {x. y} of a point"
  positionOf: aName [ ^positions at: aName ifAbsent: [GeoError signal: 'geometry: not a point ' , aName printString] ]
  xOf: aName [ ^(self positionOf: aName) first ]
  yOf: aName [ ^(self positionOf: aName) last ]
  movablePoints [ ^(order select: [:n | (elements at: n) isMovable]) asArray ]
  selected [ ^selected ]
  selected: aName [ selected := aName ]

  "--- definitions"
  add: anElement [
    (anElement name isSymbol and: [anElement name size between: 1 and: 20]) ifFalse: [^GeoError signal: 'geometry: bad name'].
    (elements includesKey: anElement name) ifTrue: [^GeoError signal: 'geometry: name already used ' , anElement name].
    order size >= GeoFigure maxElements ifTrue: [^GeoError signal: 'geometry: too many elements'].
    anElement refs do: [:r | (elements includesKey: r) ifFalse: [^GeoError signal: 'geometry: unknown element ' , r printString]].
    elements at: anElement name put: anElement.
    order add: anElement name.
    [self compute: anElement] ifCurtailed: [elements removeKey: anElement name. order removeLast. positions removeKey: anElement name ifAbsent: [nil]].
    ^anElement name
  ]
  checkCoordinate: n [ (n isNumber and: [n isFloat not and: [n abs <= 1000000]]) ifFalse: [^GeoError signal: 'geometry: exact coordinates expected'] ]
  point: aName x: x y: y [
    self checkCoordinate: x; checkCoordinate: y.
    ^self add: (GeoElement name: aName kind: #free refs: #() data: {x. y})
  ]
  pointOn: aName segment: aSegment at: t [
    (t isNumber and: [t isFloat not and: [t between: 0 and: 1]]) ifFalse: [^GeoError signal: 'geometry: fraction from 0 to 1 expected'].
    (self kindOf: aSegment) == #segment ifFalse: [^GeoError signal: 'geometry: a segment expected'].
    ^self add: (GeoElement name: aName kind: #on refs: {aSegment} data: t)
  ]
  midpoint: aName of: p and: q [ self mustBePoints: {p. q}. ^self add: (GeoElement name: aName kind: #midpoint refs: {p. q} data: nil) ]
  "the intersection of two lines or segments, taken as lines"
  intersection: aName of: l1 and: l2 [
    ({l1. l2} allSatisfy: [:l | #(#segment #line) includes: (self kindOf: l)]) ifFalse: [^GeoError signal: 'geometry: lines expected'].
    ^self add: (GeoElement name: aName kind: #intersection refs: {l1. l2} data: nil)
  ]
  "the foot of the perpendicular from p to the line or segment l"
  foot: aName from: p to: l [
    self mustBePoints: {p}.
    (#(#segment #line) includes: (self kindOf: l)) ifFalse: [^GeoError signal: 'geometry: a line expected'].
    ^self add: (GeoElement name: aName kind: #foot refs: {p. l} data: nil)
  ]
  segment: aName from: p to: q [ self mustBePoints: {p. q}. ^self add: (GeoElement name: aName kind: #segment refs: {p. q} data: nil) ]
  line: aName through: p and: q [ self mustBePoints: {p. q}. ^self add: (GeoElement name: aName kind: #line refs: {p. q} data: nil) ]
  circle: aName center: c through: p [ self mustBePoints: {c. p}. ^self add: (GeoElement name: aName kind: #circle refs: {c. p} data: nil) ]
  kindOf: aName [ ^(self at: aName) kind ]
  mustBePoints: names [ names do: [:n | (self at: n) isPoint ifFalse: [^GeoError signal: 'geometry: a point expected: ' , n printString]] ]

  "--- computation (exact)"
  compute: e [
    | k r |
    k := e kind. r := e refs.
    k == #free ifTrue: [^positions at: e name put: e data].
    k == #on ifTrue: [| s a b |
      s := self at: r first. a := self positionOf: s refs first. b := self positionOf: s refs last.
      ^positions at: e name put: {a first + (e data * (b first - a first)). a last + (e data * (b last - a last))}].
    k == #midpoint ifTrue: [| a b |
      a := self positionOf: r first. b := self positionOf: r last.
      ^positions at: e name put: {a first + b first / 2. a last + b last / 2}].
    k == #intersection ifTrue: [^positions at: e name put: (self intersect: r first with: r last)].
    k == #foot ifTrue: [^positions at: e name put: (self foot: (self positionOf: r first) on: r last)].
    "segments, lines and circles: their points must differ"
    (self positionOf: r first) = (self positionOf: r last) ifTrue: [^GeoError signal: 'geometry: ' , e name , ' has two equal points'].
    ^nil
  ]
  endsOf: aLine [ | l | l := self at: aLine. ^{self positionOf: l refs first. self positionOf: l refs last} ]
  intersect: l1 with: l2 [
    | p q r s d t |
    p := (self endsOf: l1) first. q := (self endsOf: l1) last. r := (self endsOf: l2) first. s := (self endsOf: l2) last.
    d := (q first - p first) * (s last - r last) - ((q last - p last) * (s first - r first)).
    d = 0 ifTrue: [^GeoError signal: 'geometry: parallel lines'].
    t := (r first - p first) * (s last - r last) - ((r last - p last) * (s first - r first)) / d.
    ^{p first + (t * (q first - p first)). p last + (t * (q last - p last))}
  ]
  foot: m on: aLine [
    | a b dx dy t |
    a := (self endsOf: aLine) first. b := (self endsOf: aLine) last.
    dx := b first - a first. dy := b last - a last.
    t := (m first - a first) * dx + ((m last - a last) * dy) / (dx * dx + (dy * dy)).
    ^{a first + (t * dx). a last + (t * dy)}
  ]
  recompute [ order do: [:n | self compute: (elements at: n)] ]

  "--- manipulation"
  "moves a free point, or slides a point on its segment to the place nearest to x, y; refused (and
   nothing changed) when a construction would lose its meaning"
  move: aName x: x y: y [
    | e saved old |
    e := self at: aName.
    e isMovable ifFalse: [^GeoError signal: 'geometry: ' , aName , ' is constructed, it cannot be moved'].
    self checkCoordinate: x; checkCoordinate: y.
    saved := Dictionary new. positions keysAndValuesDo: [:k :v | saved at: k put: v].
    old := e data.
    e kind == #free
      ifTrue: [e data: {x. y}]
      ifFalse: [| ends dx dy t |
        ends := self endsOf: e refs first.
        dx := ends last first - ends first first. dy := ends last last - ends first last.
        t := (x - ends first first) * dx + ((y - ends first last) * dy) / (dx * dx + (dy * dy)).
        e data: ((t max: 0) min: 1)].
    [self recompute] on: GeoError do: [:err |
      e data: old. positions := saved.
      ^err pass].
    ^self positionOf: aName
  ]
  moveBy: aName dx: dx dy: dy [ | p | p := self positionOf: aName. ^self move: aName x: p first + dx y: p last + dy ]
  "the movable point within radius of x, y (units), the nearest; nil if none"
  movableNear: x y: y radius: r [
    | best bestD |
    self movablePoints do: [:n | | p d |
      p := self positionOf: n.
      d := (p first - x) squared + (p last - y) squared.
      (d <= r squared and: [bestD isNil or: [d < bestD]]) ifTrue: [best := n. bestD := d]].
    ^best
  ]
  "the constraints that do not hold (names); empty when the figure is consistent"
  violations [
    | bad |
    bad := OrderedCollection new.
    order do: [:n | | e p |
      e := elements at: n.
      e isPoint ifTrue: [
        p := positions at: n.
        e kind == #midpoint ifTrue: [| a b | a := self positionOf: e refs first. b := self positionOf: e refs last.
          (p first * 2 = (a first + b first) and: [p last * 2 = (a last + b last)]) ifFalse: [bad add: n]].
        e kind == #on ifTrue: [| ends |
          ends := self endsOf: e refs first.
          (self is: p on: ends first and: ends last) ifFalse: [bad add: n]].
        e kind == #intersection ifTrue: [
          ((self is: p on: (self endsOf: e refs first) first and: (self endsOf: e refs first) last)
            and: [self is: p on: (self endsOf: e refs last) first and: (self endsOf: e refs last) last]) ifFalse: [bad add: n]].
        e kind == #foot ifTrue: [| m ends |
          m := self positionOf: e refs first. ends := self endsOf: e refs last.
          ((self is: p on: ends first and: ends last) and: [
            (m first - p first) * (ends last first - ends first first) + ((m last - p last) * (ends last last - ends first last)) = 0]) ifFalse: [bad add: n]]]].
    ^bad asArray
  ]
  "p on the line through a and b (exact)"
  is: p on: a and: b [ ^(b first - a first) * (p last - a last) - ((b last - a last) * (p first - a first)) = 0 ]

  "--- drawing"
  scene [
    | s ink hi |
    s := VecScene width: width height: height.
    ink := VecStyle stroke: 16r202020 width: 1.
    hi := 16r1F5FBF.
    order do: [:n | | e |
      e := elements at: n.
      e kind == #segment ifTrue: [| ends | ends := self endsOf: n.
        s add: (VecLine x1: ends first first y1: ends first last x2: ends last first y2: ends last last) style: ink].
      e kind == #line ifTrue: [self addLine: n to: s style: ink].
      e kind == #circle ifTrue: [| c p |
        c := self positionOf: e refs first. p := self positionOf: e refs last.
        s add: (VecCircle cx: c first cy: c last r: ((p first - c first) squared + (p last - c last) squared) sqrt) style: ink]].
    order do: [:n | | e p |
      e := elements at: n.
      e isPoint ifTrue: [
        p := positions at: n.
        s add: (VecCircle cx: p first cy: p last r: (e isMovable ifTrue: [2.5] ifFalse: [1.5]))
          style: (VecStyle stroke: (n == selected ifTrue: [hi] ifFalse: [16r202020]) width: 1 fill: (e isMovable ifTrue: [hi] ifFalse: [16r202020])).
        s add: (VecText x: p first + 3 y: p last - 3 text: n asString size: 8) style: (VecStyle stroke: 16r202020 width: 0)]].
    ^s
  ]
  "a line drawn across the figure: its two points pushed out far enough"
  addLine: aName to: aScene style: aStyle [
    | ends dx dy k |
    ends := self endsOf: aName.
    dx := ends last first - ends first first. dy := ends last last - ends first last.
    k := (width + height) / ((dx * dx + (dy * dy)) sqrt).
    aScene add: (VecLine x1: ends first first - (k * dx) y1: ends first last - (k * dy) x2: ends last first + (k * dx) y2: ends last last + (k * dy)) style: aStyle
  ]
]

"a figure that can be manipulated: mouse drag in the native GUI, Space and arrows everywhere"
VecView subclass: GeoView [
  | figure dragging |
  GeoView class >> on: aFigure [ ^self new figure: aFigure; yourself ]
  figure [ ^figure ]
  figure: aFigure [
    figure := aFigure.
    (figure selected isNil and: [figure movablePoints notEmpty]) ifTrue: [figure selected: figure movablePoints first].
    self refresh.
    self onMouse: [:px :py :m | self mouse: m atX: px y: py]
  ]
  refresh [ self scene: figure scene ]
  canFocus [ ^true ]
  "pixels of the view -> units of the figure"
  unitsX: px y: py [
    | s |
    s := (self pixelWidth / figure width) min: (self pixelHeight / figure height).
    ^{(px / s) rounded. (py / s) rounded}
  ]
  mouse: m atX: px y: py [
    | u |
    u := self unitsX: px y: py.
    m isPress ifTrue: [
      dragging := figure movableNear: u first y: u last radius: 6.
      dragging isNil ifFalse: [figure selected: dragging. self refresh]].
    (m isDrag and: [dragging notNil]) ifTrue: [self tryMove: dragging x: u first y: u last].
    m isRelease ifTrue: [dragging := nil]
  ]
  tryMove: aName x: x y: y [ [figure move: aName x: x y: y] on: GeoError do: [:e | ^false]. self refresh. ^true ]
  "Space chooses the next movable point (Tab goes to the next view), arrows move it"
  handleKey: ev [
    | pts i d k |
    k := Key code: ev.
    pts := figure movablePoints.
    pts isEmpty ifTrue: [^false].
    k = 32 ifTrue: [
      i := pts indexOf: figure selected.
      figure selected: (pts at: i \\ pts size + 1).
      self refresh.
      ^true].
    d := k = Key left ifTrue: [#(-1 0)] ifFalse: [k = Key right ifTrue: [#(1 0)] ifFalse: [
      k = Key up ifTrue: [#(0 -1)] ifFalse: [k = Key down ifTrue: [#(0 1)] ifFalse: [nil]]]].
    d isNil ifTrue: [^false].
    [figure moveBy: figure selected dx: d first dy: d last] on: GeoError do: [:e | ^true].
    self refresh.
    ^true
  ]
]

"requires: Array Dictionary Key Object OrderedCollection VecCircle VecLine VecScene VecStyle VecText VecView VectorError"
