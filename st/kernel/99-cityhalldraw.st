"City Hall (epic #734), step 8: drawings and exports to the system tools.
 Drawings are VecScenes (93-vector.st): one drawing, three outputs (the native raster in a VecView,
 the Braille console lines, SVG). Rasters are cached by the scene's fingerprint and size, so a
 drawing that did not change is not redrawn.
 - CityDrawing map: the town's districts as the Voronoi cells of their sites (the town's
   origin gives them, so a town keeps its map), with its river or sea and its roads, coloured by one layer: approval and roads as the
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
  "the ground of the map: the whole sheet, less the sea of a coastal town"
  CityDrawing class >> frameOf: c [ | x | x := (CityArt originOf: c) relief == #coast ifTrue: [80] ifFalse: [10]. ^{x. 10. 390. 10. 390. 230. x. 230} ]
  "where the districts are: {x. y} on the map, in the order of the districts"
  CityDrawing class >> sitesOf: c [
    | o |
    o := CityArt originOf: c.
    ^c districts asArray collect: [:d | | p | p := o siteOf: d id. {p first * 380 // 1000 + 10. (p at: 2) * 220 // 1000 + 10}]
  ]
  "the districts are the Voronoi cells of their sites: each point belongs to the nearest one"
  CityDrawing class >> polygonsOf: c [ ^CityGeometry cells: (self sitesOf: c) in: (self frameOf: c) ]
  CityDrawing class >> map: aCity layer: aLayer [ ^self map: aCity layer: aLayer truth: false ]
  CityDrawing class >> map: c layer: aLayer truth: aBoolean [
    | s o sites polys hatched centre river |
    s := CityScene width: self width height: self height.
    s background: 16rF4F1E8.
    o := CityArt originOf: c. sites := self sitesOf: c. polys := self polygonsOf: c. hatched := OrderedCollection new.
    o relief == #coast ifTrue: [
      s add: (VecRect x: 0 y: 0 width: 80 height: 240) style: (VecStyle fill: 16r9CC3DC).
      0 to: 5 do: [:i | s path: (CityGeometry curve: {12. i * 40 + 20. 24. i * 40 + 14. 38. i * 40 + 22. 52. i * 40 + 16. 64. i * 40 + 20}) color: 16rD6E8F2 width: 1]].
    c districts doWithIndex: [:d :i | | v |
      v := self value: aLayer district: d city: c truth: aBoolean.
      s add: (VecPolyline points: (polys at: i) closed: true) style: (VecStyle stroke: 16r333333 width: 1 fill: (self ramp: v first)).
      "hatching: what the mayor does not know well"
      (v at: 2) ifTrue: [hatched add: i. s add: (self hatching: (polys at: i))]].
    (o relief == #river or: [o relief == #mountain]) ifTrue: [
      river := CityRandom seed: c seed stream: #'art.river'.
      s path: (CityGeometry curve: {(river between: 60 and: 150). 0. (river between: 90 and: 180). 70. (river between: 60 and: 200). 130. (river between: 120 and: 240). 180. (river between: 140 and: 260). 240}) color: 16r5E97C4 width: 5].
    "the roads leave the centre, by the nearest district already reached"
    centre := OrderedCollection with: 1.
    2 to: sites size do: [:i | | q best |
      q := sites at: i.
      best := centre inject: 1 into: [:m :k | (self distance: q to: (sites at: k)) < (self distance: q to: (sites at: m)) ifTrue: [k] ifFalse: [m]].
      s path: (self road: (sites at: best) to: q) color: 16r6B6257 width: 2.
      centre add: i].
    c districts doWithIndex: [:d :i | | p name |
      p := sites at: i. name := CityArt cut: d name size: 10 width: 110.
      s disc: p first y: p last r: 2 fill: 16r333333.
      s add: (VecText x: ((p first - ((CityArt width: name at: 10) // 2) max: 12) min: 388 - (CityArt width: name at: 10)) y: p last - 5 text: name size: 10) style: (VecStyle stroke: 0 width: 0)].
    ^s
  ]
  CityDrawing class >> distance: p to: q [ ^(p first - q first) * (p first - q first) + ((p last - q last) * (p last - q last)) ]
  "a road bends a little to one side"
  CityDrawing class >> road: p to: q [
    ^CityGeometry curve: {p first. p last. p first + q first / 2.0 + ((q last - p last) * 0.08). p last + q last / 2.0 - ((q first - p first) * 0.08). q first. q last}
  ]
  "horizontal lines every eight units inside a convex polygon, as one group"
  CityDrawing class >> hatching: pts [
    | out y0 y1 n |
    out := OrderedCollection new. n := pts size. y0 := 10000. y1 := 0.
    2 to: n by: 2 do: [:i | y0 := y0 min: (pts at: i). y1 := y1 max: (pts at: i)].
    y0 ceiling + 5 to: y1 floor - 3 by: 8 do: [:y | | xs |
      xs := OrderedCollection new.
      1 to: n by: 2 do: [:i | | ax ay bx by |
        ax := pts at: i. ay := pts at: i + 1. bx := pts at: i + 1 \\ n + 1. by := pts at: i + 2 \\ n + 1.
        (ay <= y) == (by <= y) ifFalse: [xs add: y - ay * (bx - ax) / (by - ay * 1.0) + ax]].
      (xs size = 2 and: [(xs first - xs last) abs > 8]) ifTrue: [
        out add: ((VecLine x1: (xs first min: xs last) + 3 y1: y x2: (xs first max: xs last) - 3 y2: y) style: (VecStyle stroke: 16r555555 width: 1); yourself)]].
    ^VecGroup shapes: out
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

"requires: Array CalendarEvent CityArt CityGeometry CityRandom CityScene CityText DateTime Duration
  EventCalendar Object OrderedCollection Outline Section Sheet Task VecCircle VecGroup VecLine VecPolyline
  VecRect VecScene VecStyle VecText"
