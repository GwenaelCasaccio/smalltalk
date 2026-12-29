"Tableur, graphiques (épique #168, étape 7) : un graphique est une valeur (SheetChart), produite par
 une formule — (B from: 2 to: 9) chart, A lineChart — ou par l'outil (Graphique de la sélection).
 Dans une case : une courbe en caractères (▁▂▃▄▅▆▇█) ; dans l'IHM native, la case porte en plus une
 décoration #chart (PixelLook) dessinée en pixels. Fenêtre d'un graphique : ChartView, barres en
 huitièmes de cellule en console, la même décoration en natif."

Object subclass: SheetChart [
  | values labels kind title |
  SheetChart class >> values: aCollection [ ^self new setValues: aCollection kind: #bars ]
  SheetChart class >> values: aCollection kind: aSymbol [ ^self new setValues: aCollection kind: aSymbol ]
  setValues: aCollection kind: aSymbol [
    values := (aCollection asArray select: [:v | v isNumber]) asArray.
    kind := (#(#bars #line) includes: aSymbol) ifTrue: [aSymbol] ifFalse: [#bars]
  ]
  values [ ^values ]
  kind [ ^kind ]
  labels [ ^labels ]
  labels: aCollection [ labels := aCollection asArray ]
  title [ ^title ifNil: [''] ]
  title: aString [ title := aString ]
  isSheetChart [ ^true ]
  max [ ^values inject: 0 into: [:m :v | m max: v] ]
  min [ ^values inject: 0 into: [:m :v | m min: v] ]
  "valeurs ramenées de 0 à 1000 (de min(0, minimum) au maximum), au plus n (moyennes par paquets)"
  scaled: n [
    | lo hi span vs |
    vs := self resample: n.
    lo := self min. hi := self max.
    span := hi - lo.
    span = 0 ifTrue: [^vs collect: [:v | 0]].
    ^vs collect: [:v | (((v - lo) * 1000 / span) rounded max: 0) min: 1000]
  ]
  resample: n [
    | k |
    values size <= n ifTrue: [^values].
    k := values size / n.
    ^(1 to: n) collect: [:i | | a b part |
      a := ((i - 1) * k) floor + 1.
      b := (i * k) floor max: a.
      part := (a to: b) collect: [:j | values at: j].
      (part inject: 0 into: [:s :v | s + v]) / part size]
  ]
  "données de la décoration #chart (PixelLook isValid:data:)"
  decorationData: n [ ^{kind. (self scaled: (n min: 1000)) asArray} ]
  "courbe en caractères, une colonne par valeur"
  "huitièmes de cellule (textes UTF-8 : une chaîne par caractère)"
  SheetChart class >> eighths [ ^#(' ' '▁' '▂' '▃' '▄' '▅' '▆' '▇' '█') ]
  sparkline: n [
    | w |
    w := WriteStream on: String new.
    (self scaled: n) do: [:v | w nextPutAll: (self class eighths at: v * 7 // 1000 + 2)].
    ^w contents
  ]
  sheetCellText [ ^self sparkline: 24 ]
  sheetAlign [ ^#left ]
  printOn: aStream [ aStream nextPutAll: 'a SheetChart('; print: values size; nextPutAll: ' values)' ]
]

Object extend [ isSheetChart [ ^false ] ]

Collection extend [
  "graphique des nombres de la collection"
  chart [ ^SheetChart values: self ]
  barChart [ ^SheetChart values: self kind: #bars ]
  lineChart [ ^SheetChart values: self kind: #line ]
]

"fenêtre d'un graphique : barres verticales en huitièmes de cellule (console), décoration #chart
 en natif ; source : un bloc qui rend le graphique (refait à chaque dessin)"
View subclass: ChartView [
  | source |
  source: aBlock [ source := aBlock ]
  chart [ ^[source value] on: Error do: [:e | SheetChart values: #()] ]
  drawOn: c [
    | t ch h w vs n plot txt |
    t := self theme.
    c fill: c bounds attr: t normal.
    ch := self chart.
    w := c width. h := c height.
    txt := ch title , (ch values isEmpty ifTrue: ['  (aucun nombre)'] ifFalse: ['  max ' , ch max printString , '  min ' , ch min printString]).
    c text: txt x: 0 y: 0 width: w attr: t dim.
    h < 3 ifTrue: [^self].
    plot := Rect x: 0 y: 1 width: w height: h - 2.
    n := ch values size min: w.
    vs := ch scaled: n.
    c isDecorating
      ifTrue: [c decorate: #pixels rect: plot data: (self pixelsOf: ch in: plot)]
      ifFalse: [self drawBars: vs in: plot on: c attr: t accent].
    ch labels isNil ifFalse: [| lw |
      lw := w // (n max: 1).
      (ch labels copyFrom: 1 to: (n min: ch labels size)) doWithIndex: [:l :i |
        c text: l sheetCellText x: (i - 1) * w // (n max: 1) y: h - 1 width: (lw max: 1) attr: t dim]]
  ]
  "zone en pixels (épique #522, étape 9) : le graphique dessiné à la taille de l'écran, barres ou
   ligne comme la décoration #chart"
  pixelsOf: ch in: plot [
    | d |
    d := ch decorationData: plot width * 2.
    ^PixelView dataFor: plot drawing: [:r |
      (PixelLook theme: self chartTheme cellWidth: 8 height: 16) chart: r width: r width height: r height kind: d first values: (d at: 2)]
  ]
  chartTheme [ ^(Theme current respondsTo: #color:) ifTrue: [Theme current] ifFalse: [MonolitheTheme default] ]
  "barres en huitièmes : niveau en huitièmes de la hauteur, du bas vers le haut"
  drawBars: vs in: r on: c attr: a [
    | n bars |
    n := vs size.
    n = 0 ifTrue: [^self].
    bars := SheetChart eighths.
    vs doWithIndex: [:v :i | | x0 x1 level |
      x0 := (i - 1) * r width // n.
      x1 := (i * r width // n) - 1 max: x0.
      (x1 > x0 and: [r width // n > 2]) ifTrue: [x1 := x1 - 1].
      level := v * r height * 8 // 1000.
      0 to: r height - 1 do: [:k | | part ch |
        part := (level - (k * 8) max: 0) min: 8.
        ch := bars at: part + 1.
        part > 0 ifTrue: [
          x0 to: x1 do: [:x | c text: ch x: r x + x y: r y + r height - 1 - k attr: a]]]]
  ]
]

"requires: Array Collection Error MonolitheTheme Object PixelLook PixelView Rect String Theme View WriteStream"
