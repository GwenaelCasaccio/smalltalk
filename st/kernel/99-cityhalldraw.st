"City Hall (epic #734), step 8: drawings and exports to the system tools.
 Drawings are VecScenes (93-vector.st): one drawing, three outputs (the native raster in a VecView,
 the Braille console lines, SVG). Rasters are cached by the scene's fingerprint and size, so a
 drawing that did not change is not redrawn.
 - CityDrawing map: the town's districts as polygons laid out on a grid (the shapes are drawn from
   the district ids, so a town keeps its map), coloured by one layer: approval and roads as the
   mayor perceives them (hatched when the last reading is older than eight weeks or wide), housing
   prices and vacancy (from the mid-size town), the neighbourhood councils' mood (large city). In
   the replay the same map shows the truth. Nothing is built with the mouse.
 - CityDrawing chamber: the council as a hemicycle, the mayor, the majority and the opposition.
 - CityDrawing chart: an indicator's readings over time with their uncertainty band; in the replay
   the true curve is drawn over them.
 - CityExport: the budget to a Sheet, the agenda (deadlines, budget, elections) to an EventCalendar,
   the programme (promises) to an Outline."

Object subclass: CityDrawing [
  "float sizes: the scale to any pixel size is then a float (a fraction would make every coordinate
   a fraction, and the rasterisation many times slower)"
  CityDrawing class >> width [ ^400.0 ]
  CityDrawing class >> height [ ^240.0 ]
  CityDrawing class >> layers [ ^#(#approval #roads #housing #vacancy #councils) ]
  "the layers a town has"
  CityDrawing class >> layersOf: aCity [
    ^self layers select: [:k |
      (k == #housing or: [k == #vacancy])
        ifTrue: [aCity economy notNil and: [aCity economy housing notEmpty]]
        ifFalse: [k == #councils ifTrue: [aCity economy notNil and: [aCity economy councils notEmpty]] ifFalse: [true]]]
  ]
  "a colour from red (0) through yellow to green (100)"
  CityDrawing class >> ramp: v [
    | x r g |
    x := (v max: 0) min: 100.
    x < 50
      ifTrue: [r := 220. g := 60 + (x * 160 // 50)]
      ifFalse: [r := 220 - ((x - 50) * 170 // 50). g := 220 - ((x - 50) * 40 // 100)].
    ^(r * 65536) + (g * 256) + 70
  ]
  "{value 0-100. uncertain} for a district and a layer; truth: true reads the real value (replay)"
  CityDrawing class >> value: aLayer district: aDistrict city: c truth: aBoolean [
    | r h i |
    (aLayer == #approval or: [aLayer == #roads]) ifTrue: [
      aBoolean ifTrue: [^{aLayer == #approval ifTrue: [50 + (c approval // 2)] ifFalse: [c service: #roads]. false}].
      r := c info latest: aLayer.
      r isNil ifTrue: [^{50. true}].
      ^{(aLayer == #approval ifTrue: [50 + (r value // 2)] ifFalse: [r value]). (c week - r received > 8 or: [r high - r low > 20])}].
    (aLayer == #housing or: [aLayer == #vacancy]) ifTrue: [
      h := c economy housing detect: [:x | x district = aDistrict id] ifNone: [nil].
      h isNil ifTrue: [^{50. true}].
      "a dear district is red, a cheap one green; empty homes are red"
      ^{aLayer == #housing ifTrue: [150 - h price] ifFalse: [100 - (h vacancy // 3)]. false}].
    aLayer == #councils ifTrue: [
      i := c districts indexOf: aDistrict.
      ^{50 + ((c economy councils at: i ifAbsent: [0]) // 2). false}].
    ^{50. true}
  ]
  "the polygon of the district in cell (col, row) of a grid of cw × ch units: a rectangle whose corners
   move by a few units, drawn from the district id"
  CityDrawing class >> polygonOf: aDistrict col: col row: row cw: cw ch: ch [
    | x y jit seed |
    x := col * cw + 10. y := row * ch + 10.
    seed := aDistrict id * 7919.
    jit := [:k | (seed // k \\ 11) - 5].
    ^{x + 2 + (jit value: 1) abs. y + 2 + (jit value: 3) abs.
      x + cw - 2 - (jit value: 5) abs. y + 2 + (jit value: 7) abs.
      x + cw - 2 - (jit value: 11) abs. y + ch - 2 - (jit value: 13) abs.
      x + 2 + (jit value: 17) abs. y + ch - 2 - (jit value: 19) abs}
  ]
  CityDrawing class >> map: aCity layer: aLayer [ ^self map: aCity layer: aLayer truth: false ]
  CityDrawing class >> map: c layer: aLayer truth: aBoolean [
    | s n cols rows cw ch |
    s := VecScene width: self width height: self height.
    s background: 16rF4F1E8.
    n := c districts size max: 1.
    cols := 1. [cols * cols < n] whileTrue: [cols := cols + 1].
    rows := n + cols - 1 // cols.
    cw := self width - 20 // cols. ch := self height - 20 // rows.
    c districts doWithIndex: [:d :i | | col row pts v |
      col := i - 1 \\ cols. row := i - 1 // cols.
      pts := self polygonOf: d col: col row: row cw: cw ch: ch.
      v := self value: aLayer district: d city: c truth: aBoolean.
      s add: (VecPolyline points: pts closed: true) style: (VecStyle stroke: 16r333333 width: 1 fill: (self ramp: v first)).
      (v at: 2) ifTrue: [| zig x0 y0 |
        "hatching, as one zig-zag line: what the mayor does not know well"
        zig := OrderedCollection new.
        x0 := col * cw + 16. y0 := row * ch + 34.
        0 to: cw - 24 by: 8 do: [:k | zig add: x0 + k; add: (k // 8 \\ 2 = 0 ifTrue: [y0] ifFalse: [row * ch + ch - 4])].
        zig size >= 4 ifTrue: [s add: (VecPolyline points: zig asArray closed: false) style: (VecStyle stroke: 16r555555 width: 1)]].
      s add: (VecText x: col * cw + 16 y: row * ch + 26 text: (d name copyFrom: 1 to: (d name size min: 24)) size: 10) style: (VecStyle fill: 0)].
    ^s
  ]
  "the council as a hemicycle: mayor (dark blue), majority (blue), opposition (orange), vacant seats (grey)"
  CityDrawing class >> chamber: c [
    | s members n rowsOf cx cy k |
    s := VecScene width: self width height: self height // 2 + 20.
    s background: 16rF4F1E8.
    members := c councillors.
    n := members size max: 1.
    rowsOf := n <= 15 ifTrue: [2] ifFalse: [n <= 39 ifTrue: [3] ifFalse: [4]].
    cx := self width // 2. cy := self height // 2.
    k := 0.
    1 to: rowsOf do: [:row | | r seats |
      r := 50 + (row * 35).
      seats := n * row * 2 // (rowsOf * (rowsOf + 1)) max: 1.
      row = rowsOf ifTrue: [seats := n - k].
      1 to: seats do: [:j | | a x y p colour |
        a := 3.141592653589793 * (j - 0.5) / seats.
        x := cx - (r * a cos). y := cy - (r * a sin).
        k := k + 1.
        p := members at: k ifAbsent: [nil].
        colour := p isNil
          ifTrue: [16rBBBBBB]
          ifFalse: [p role == #mayor ifTrue: [16r1F3A93] ifFalse: [p isMajority ifTrue: [16r4F7CD9] ifFalse: [16rE08A2E]]].
        s add: (VecCircle cx: x cy: y r: 7) style: (VecStyle stroke: 16r333333 width: 1 fill: colour)]].
    ^s
  ]
  "an indicator's readings: the band low-high, the reading, and in the replay the truth"
  CityDrawing class >> chart: c indicator: anIndicator truth: aBoolean [
    | s rs lo hi w0 w1 xOf yOf band top bottom |
    s := VecScene width: self width height: self height // 2.
    s background: 16rFFFFFF.
    rs := (c info history: anIndicator) asArray.
    rs size > 200 ifTrue: [rs := rs copyFrom: rs size - 199 to: rs size].
    s add: (VecLine x1: 20 y1: self height // 2 - 10 x2: self width - 10 y2: self height // 2 - 10) style: (VecStyle stroke: 16r888888 width: 1).
    rs size < 2 ifTrue: [^s].
    lo := rs inject: (rs first low min: rs first truth) into: [:m :r | (m min: r low) min: r truth].
    hi := rs inject: (rs first high max: rs first truth) into: [:m :r | (m max: r high) max: r truth].
    hi = lo ifTrue: [hi := lo + 1].
    w0 := rs first measured. w1 := rs last measured max: w0 + 1.
    xOf := [:w | 20 + ((w - w0) * (self width - 30) / (w1 - w0))].
    yOf := [:v | (self height // 2 - 14) - ((v - lo) * (self height // 2 - 24) / (hi - lo))].
    top := rs collect: [:r | {xOf value: r measured. yOf value: r high}].
    bottom := rs reverse collect: [:r | {xOf value: r measured. yOf value: r low}].
    band := OrderedCollection new.
    (top , bottom) do: [:p | band add: p first; add: (p at: 2)].
    s add: (VecPolyline points: band asArray closed: true) style: (VecStyle fill: 16rD6E2F5).
    s add: (VecPolyline points: (self flat: (rs collect: [:r | {xOf value: r measured. yOf value: r value}])) closed: false) style: (VecStyle stroke: 16r1F3A93 width: 2).
    aBoolean ifTrue: [
      s add: (VecPolyline points: (self flat: (rs collect: [:r | {xOf value: r measured. yOf value: r truth}])) closed: false) style: (VecStyle stroke: 16rC0392B width: 1)].
    ^s
  ]
  "a mod's drawing (checked data, 99-cityhallmod.st) as a scene"
  CityDrawing class >> sceneOf: aDrawing [
    | s |
    s := VecScene width: (aDrawing at: 1) asFloat height: (aDrawing at: 2) asFloat.
    (self shapesOf: (aDrawing at: 3)) do: [:x | s add: x].
    ^s
  ]
  CityDrawing class >> shapesOf: someShapes [
    ^someShapes collect: [:x | | k |
      k := x first.
      k == #group
        ifTrue: [VecGroup shapes: (self shapesOf: (x at: 2))]
        ifFalse: [k == #text
          ifTrue: [(VecText x: (x at: 2) y: (x at: 3) text: (x at: 4) size: (x at: 5)) style: (VecStyle fill: 0); yourself]
          ifFalse: [| shape st fill |
            st := x at: x size - 1. fill := x last.
            shape := k == #line ifTrue: [VecLine x1: (x at: 2) y1: (x at: 3) x2: (x at: 4) y2: (x at: 5)] ifFalse: [
              k == #circle ifTrue: [VecCircle cx: (x at: 2) cy: (x at: 3) r: (x at: 4)] ifFalse: [
              k == #rect ifTrue: [VecRect x: (x at: 2) y: (x at: 3) width: (x at: 4) height: (x at: 5)] ifFalse: [
              VecPolyline points: (x at: 2) closed: k == #polygon]]].
            shape style: (VecStyle stroke: st width: 1 fill: (k == #line ifTrue: [nil] ifFalse: [fill])).
            shape]]]
  ]
  CityDrawing class >> flat: pairs [
    | out |
    out := OrderedCollection new.
    pairs do: [:p | out add: p first; add: (p at: 2)].
    ^out asArray
  ]
]

"the budget, the agenda and the programme in the system's own tools"
Object subclass: CityExport [
  CityExport class >> budget: c [
    | sheet row |
    sheet := Sheet named: c name , ' ' , c year printString.
    sheet at: 'A1' put: (CityText at: #'city.export.revenue'); at: 'B1' put: c year.
    row := 2.
    c revenueLines do: [:l |
      sheet at: 'A' , row printString put: (CityText at: ('city.line.' , l first) asSymbol); at: 'B' , row printString put: (l at: 2).
      row := row + 1].
    sheet at: 'A' , row printString put: (CityText at: #'city.export.expenses').
    row := row + 1.
    c expenseLines do: [:l |
      sheet at: 'A' , row printString put: (CityText at: ('city.line.' , l first) asSymbol); at: 'B' , row printString put: (l at: 2).
      row := row + 1].
    sheet at: 'A' , row printString put: (CityText at: #'city.export.savings'); at: 'B' , row printString put: c grossSavings.
    ^sheet
  ]
  "week w of the game as a date: week 0 is the first Monday of January of the start year"
  CityExport class >> dateOf: c week: w [ ^(DateTime year: c startYear month: 1 day: 5 hour: 9 minute: 0) + (Duration weeks: w) ]
  CityExport class >> agenda: c [
    | cal add |
    cal := EventCalendar named: c name.
    add := [:title :w | w >= c week ifTrue: [cal add: (CalendarEvent title: title at: (self dateOf: c week: w) for: (Duration hours: 2))]].
    c dossiers do: [:d | d state == #open ifTrue: [add value: d title value: d deadline]].
    add value: (CityText at: #'city.export.budgetDeadline') value: c year - c startYear * 52 + 13.
    add value: (CityText at: #'city.export.election') value: (c week // c country termWeeks + 1) * c country termWeeks - 1.
    ^cal
  ]
  CityExport class >> programme: c [
    | o sec |
    o := Outline title: (CityText at: #'city.export.programme').
    sec := Section title: c name.
    o add: sec.
    c promises do: [:p |
      sec add: (Task title: (CityText at: ('city.topic.' , p topic) asSymbol) , ' (' , (CityText at: ('city.promiseState.' , p state) asSymbol) , ')')].
    ^o
  ]
  CityExport class >> texts [
    ^#(
      #(#'city.export.revenue' 'Revenue' 'Recettes')
      #(#'city.export.expenses' 'Expenses' 'Dépenses')
      #(#'city.export.savings' 'Gross savings' 'Épargne brute')
      #(#'city.export.budgetDeadline' 'Budget vote deadline' 'Date limite du vote du budget')
      #(#'city.export.election' 'Municipal election' 'Élections municipales')
      #(#'city.export.programme' 'Programme' 'Programme')
      #(#'city.layer.approval' 'approval' 'popularité')
      #(#'city.layer.roads' 'roads' 'voirie')
      #(#'city.layer.housing' 'housing prices' 'prix des logements')
      #(#'city.layer.vacancy' 'vacancy' 'vacance')
      #(#'city.layer.councils' 'neighbourhood councils' 'conseils de quartier')
      #(#'city.ui.map' 'Map: {layer} (Enter: next layer; hatched: uncertain or old)' 'Plan : {layer} (Entrée : couche suivante ; hachuré : incertain ou ancien)')
      #(#'city.ui.mapTruth' 'Map: {layer}, the truth (replay)' 'Plan : {layer}, la réalité (rejeu)')
      #(#'city.ui.chamber' 'Council chamber' 'Salle du conseil')
      #(#'city.ui.chart' 'Approval: readings and their uncertainty' 'Popularité : mesures et incertitude')
      #(#'city.ui.district' '{name}: {kind}, {value} / 100' '{name} : {kind}, {value} / 100')
      #(#'city.ui.districtHousing' '{homes} homes, price index {price}, vacancy {vacancy} per mille' '{homes} logements, indice des prix {price}, vacance {vacancy} pour mille')
      #(#'city.ui.askAgenda' 'Write the agenda (iCalendar) to:' 'Écrire l''agenda (iCalendar) dans :')
      #(#'city.districtKind.centre' 'centre' 'centre') #(#'city.districtKind.hamlet' 'hamlet' 'hameau')
      #(#'city.districtKind.district' 'district' 'quartier') #(#'city.districtKind.estate' 'housing estate' 'grand ensemble')
      #(#'city.districtKind.activity' 'business park' 'zone d''activités')
      #(#'city.ui.askSvg' 'Write the map (SVG) to:' 'Écrire le plan (SVG) dans :'))
  ]
]

"requires: Array CalendarEvent CityText DateTime Duration EventCalendar Object OrderedCollection Outline
  Section Sheet Task VecCircle VecGroup VecLine VecPolyline VecRect VecScene VecStyle VecText"
