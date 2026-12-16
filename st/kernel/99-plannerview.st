"Agenda (étape 5) : rendu en cellules d'un Planner.
 PlannerView : vues #month (grille de 7 colonnes : numéro du jour puis titres, « +n » au-delà),
 #week et #day (colonnes horaires : en-tête, ligne des jours entiers et des échéances, une ou deux
 rangées par heure ; les événements qui se chevauchent sont côte à côte, en couloirs), #list (jours
 à venir, une ligne par occurrence). Un jour courant (date) et une occurrence choisie dans ce jour
 (Tab / Maj-Tab) ; ←→ jour, ↑↓ semaine (mois, liste) ou heures (semaine, jour), Pg↑ Pg↓ période,
 t aujourd'hui, Entrée ouvre l'occurrence choisie (onOpen:). Couleur d'un calendrier : fond de ses
 événements (PlannerView attrOf:)."

View subclass: PlannerView [
  | planner mode date selection firstHour onOpen onMove cache cacheKey byDay today |
  initView [ super initView. mode := #month. selection := 0. firstHour := 8 ]
  PlannerView class >> modes [ ^#(#month #week #day #list) ]
  "couleur d'un calendrier → numéro de couleur du terminal"
  PlannerView class >> colorIndex: aSymbol [
    | i |
    i := #(#red #green #yellow #blue #magenta #cyan) indexOf: aSymbol.
    ^i = 0 ifTrue: [4] ifFalse: [i]
  ]
  "fond de la couleur, texte noir (texte blanc sur le bleu et le rouge)"
  PlannerView class >> attrOf: aSymbol [
    | i |
    i := self colorIndex: aSymbol.
    ^Attr fg: ((i = 1 or: [i = 4]) ifTrue: [15] ifFalse: [0]) bg: i
  ]
  "marque devant un titre (mois, liste) : couleur sur fond normal"
  PlannerView class >> markAttrOf: aSymbol [ ^(Attr fg: (self colorIndex: aSymbol) + 8) + Attr bold ]
  planner [ ^planner ]
  planner: aPlanner [ planner := aPlanner. self flush ]
  mode [ ^mode ]
  mode: aSymbol [
    (PlannerView modes includes: aSymbol) ifFalse: [^self error: 'unknown mode ' , aSymbol printString].
    mode := aSymbol. self flush. self invalidate
  ]
  date [ ^date ifNil: [date := planner isNil ifTrue: [Date today] ifFalse: [planner today]] ]
  date: aDate [
    aDate = date ifFalse: [selection := 0].
    date := aDate. self flush. self invalidate.
    onMove isNil ifFalse: [onMove value: aDate]
  ]
  firstHour [ ^firstHour ]
  firstHour: n [ firstHour := (n max: 0) min: 23. self invalidate ]
  onOpen: aBlock [ onOpen := aBlock ]
  onMove: aBlock [ onMove := aBlock ]
  canFocus [ ^true ]
  wantsTab [ ^true ]
  "le modèle a changé : les occurrences sont relues au prochain dessin"
  flush [ cache := nil. cacheKey := nil. byDay := nil ]
  refresh [ self flush. self invalidate ]
  "--- période montrée"
  rangeStart [
    mode == #month ifTrue: [^self date firstOfMonth startOfWeek].
    mode == #week ifTrue: [^self date startOfWeek].
    ^self date
  ]
  rangeEnd [
    mode == #month ifTrue: [^self date lastOfMonth startOfWeek + 6].
    mode == #week ifTrue: [^self date startOfWeek + 6].
    mode == #list ifTrue: [^self date + 13].
    ^self date
  ]
  "occurrences de la période (gardées jusqu'au prochain flush)"
  occurrences [
    | k |
    planner isNil ifTrue: [^#()].
    k := Array with: self rangeStart with: self rangeEnd.
    (cache notNil and: [cacheKey = k]) ifTrue: [^cache].
    cacheKey := k.
    byDay := nil.
    ^cache := planner occurrencesFrom: k first to: k last
  ]
  "occurrences d'un jour : rangées par jour une fois par période (dans l'ordre du tri)"
  occurrencesOn: aDate [
    | os |
    os := self occurrences.
    (aDate < cacheKey first or: [aDate > cacheKey last]) ifTrue: [^os select: [:o | o covers: aDate]].
    byDay isNil ifTrue: [
      byDay := Dictionary new.
      os do: [:o | | d e |
        d := o date max: cacheKey first.
        e := o lastDay min: cacheKey last.
        [d <= e] whileTrue: [(byDay at: d ifAbsentPut: [OrderedCollection new]) add: o. d := d + 1]]].
    ^(byDay at: aDate ifAbsent: [#()]) asArray
  ]
  "occurrence choisie dans le jour courant (nil : aucune)"
  selectedOccurrence [
    | os |
    os := self occurrencesOn: self date.
    (selection between: 1 and: os size) ifFalse: [^nil].
    ^os at: selection
  ]
  selectNext: d [
    | n |
    n := (self occurrencesOn: self date) size.
    n = 0 ifTrue: [selection := 0. ^self invalidate].
    selection := selection + d.
    selection > n ifTrue: [selection := 1].
    selection < 1 ifTrue: [selection := n].
    self revealSelection.
    self invalidate
  ]
  "montre l'heure de l'occurrence choisie (semaine, jour)"
  revealSelection [
    | o h |
    o := self selectedOccurrence.
    (o isNil or: [o isAllDay or: [(mode == #week or: [mode == #day]) not]]) ifTrue: [^self].
    h := o start time hour.
    (h < firstHour or: [h >= (firstHour + self visibleHours)]) ifTrue: [firstHour := h max: 0]
  ]
  selectOccurrence: anOccurrence [
    | i |
    self date: anOccurrence date.
    i := (self occurrencesOn: self date) indexOf: anOccurrence.
    selection := i.
    self revealSelection.
    self invalidate
  ]
  "--- navigation"
  moveDays: n [ self date: self date + n ]
  previousPeriod [
    mode == #month ifTrue: [^self date: (self date addMonths: -1)].
    mode == #day ifTrue: [^self moveDays: -1].
    self moveDays: -7
  ]
  nextPeriod [
    mode == #month ifTrue: [^self date: (self date addMonths: 1)].
    mode == #day ifTrue: [^self moveDays: 1].
    self moveDays: 7
  ]
  today [ self date: (planner isNil ifTrue: [Date today] ifFalse: [planner today]) ]
  handleKey: ev [
    | k |
    k := Key code: ev.
    k = Key left ifTrue: [self moveDays: -1. ^true].
    k = Key right ifTrue: [self moveDays: 1. ^true].
    (mode == #week or: [mode == #day])
      ifTrue: [
        k = Key up ifTrue: [self firstHour: firstHour - 1. ^true].
        k = Key down ifTrue: [self firstHour: firstHour + 1. ^true]]
      ifFalse: [
        k = Key up ifTrue: [self moveDays: -7. ^true].
        k = Key down ifTrue: [self moveDays: 7. ^true]].
    k = Key pageUp ifTrue: [self previousPeriod. ^true].
    k = Key pageDown ifTrue: [self nextPeriod. ^true].
    k = Key tab ifTrue: [self selectNext: ((Key shift: ev) ifTrue: [-1] ifFalse: [1]). ^true].
    k = Key home ifTrue: [self today. ^true].
    k = Key enter ifTrue: [
      (self selectedOccurrence notNil and: [onOpen notNil]) ifTrue: [onOpen value: self selectedOccurrence].
      ^true].
    ^false
  ]
  "--- dessin"
  drawOn: c [
    c fill: c bounds attr: self theme normal.
    planner isNil ifTrue: [^self].
    (c width < 14 or: [c height < 4]) ifTrue: [^c text: self date isoString x: 0 y: 0 width: c width attr: self theme normal].
    "aujourd'hui lu une fois par dessin (l'heure murale est un appel système)"
    today := planner today.
    mode == #month ifTrue: [^self drawMonthOn: c].
    mode == #list ifTrue: [^self drawListOn: c].
    self drawColumns: (mode == #week ifTrue: [7] ifFalse: [1]) on: c
  ]
  "attribut du numéro d'un jour : jour courant choisi, aujourd'hui, autre mois"
  dayAttr: aDate month: m [
    | t |
    t := self theme.
    aDate = self date ifTrue: [^self hasFocus ifTrue: [t selectedFocus] ifFalse: [t selected]].
    aDate = (today ifNil: [planner today]) ifTrue: [^t accent + Attr bold].
    (m notNil and: [aDate month ~= m]) ifTrue: [^t dim].
    ^t normal + Attr bold
  ]
  "texte court d'une occurrence (mois, en-têtes) : heure puis titre ; ⚑ pour une échéance"
  shortLabelOf: o [
    o isTask ifTrue: [^'⚑ ' , o title].
    o isAllDay ifTrue: [^o title].
    ^o start time isoString , ' ' , o title
  ]
  "attribut d'une occurrence, inversé si elle est choisie"
  attrOf: o [
    | a |
    a := PlannerView attrOf: o color.
    o = self selectedOccurrence ifTrue: [a := a + Attr inverse + Attr bold].
    ^a
  ]
  drawMonthOn: c [
    | t first weeks cw ch m title |
    t := self theme.
    m := self date month.
    title := self date monthName , ' ' , self date year printString.
    c text: title x: (c width - (Utf8 columnsOf: title) // 2 max: 0) y: 0 attr: t title + Attr bold.
    first := self rangeStart.
    weeks := (self rangeEnd - first + 1) // 7.
    cw := c width // 7.
    ch := (c height - 2) // weeks max: 1.
    1 to: 7 do: [:i | c text: ((Date dayNames at: i) copyFrom: 1 to: 3) x: i - 1 * cw + 1 y: 1 width: cw - 1 attr: t dim].
    0 to: weeks - 1 do: [:w |
      0 to: 6 do: [:d | | day os x y n |
        day := first + (w * 7) + d.
        x := d * cw. y := 2 + (w * ch).
        c text: (day day printString) x: x + 1 y: y width: cw - 1 attr: (self dayAttr: day month: m).
        os := self occurrencesOn: day.
        n := ch - 1.
        os doWithIndex: [:o :i |
          i <= n ifTrue: [
            (i = n and: [os size > n])
              ifTrue: [c text: '+' , (os size - n + 1) printString x: x + 1 y: y + i width: cw - 1 attr: t dim]
              ifFalse: [
                c text: '▌' x: x y: y + i attr: (PlannerView markAttrOf: o color).
                c text: (self shortLabelOf: o) x: x + 1 y: y + i width: cw - 1
                  attr: ((day = self date and: [o = self selectedOccurrence]) ifTrue: [t selected] ifFalse: [t normal])]]]]].
  ]
  visibleHours [ ^(self bounds height - 2 max: 1) // self rowsPerHour max: 1 ]
  rowsPerHour [ ^(self bounds height - 2) >= 24 ifTrue: [2] ifFalse: [1] ]
  "couloirs des occurrences horaires d'un jour : Array de (occurrence couloir nombreDeCouloirs)"
  lanesOf: occs [
    | ends r |
    ends := OrderedCollection new.
    r := OrderedCollection new.
    occs do: [:o | | lane |
      lane := (1 to: ends size) detect: [:i | (ends at: i) <= o start] ifNone: [0].
      lane = 0 ifTrue: [ends add: o end. lane := ends size] ifFalse: [ends at: lane put: o end].
      r add: (Array with: o with: lane)].
    ^r collect: [:a | Array with: a first with: (a at: 2) with: ends size]
  ]
  drawColumns: n on: c [
    | t gutter cw first rph top hours |
    t := self theme.
    gutter := 6.
    cw := (c width - gutter) // n max: 1.
    first := n = 7 ifTrue: [self rangeStart] ifFalse: [self date].
    rph := self rowsPerHour.
    top := 2.
    hours := (c height - top) // rph.
    "heures"
    0 to: hours - 1 do: [:i | | h |
      h := firstHour + i.
      h <= 23 ifTrue: [c text: (Time pad: h) , ':00' x: 0 y: top + (i * rph) width: gutter - 1 attr: t dim]].
    0 to: n - 1 do: [:d | | day x os allDay timed label |
      day := first + d.
      x := gutter + (d * cw).
      label := n = 7
        ifTrue: [((Date dayNames at: day dayOfWeek) copyFrom: 1 to: 3) , ' ' , day day printString]
        ifFalse: [day longString].
      c text: label x: x y: 0 width: cw - 1 attr: (self dayAttr: day month: nil).
      os := self occurrencesOn: day.
      allDay := os select: [:o | o isAllDay or: [o start date ~= day or: [o lastDay ~= day]]].
      timed := os reject: [:o | allDay includes: o].
      "ligne des jours entiers et des échéances"
      allDay isEmpty ifFalse: [
        c text: (allDay size = 1 ifTrue: [self shortLabelOf: allDay first] ifFalse: [(self shortLabelOf: allDay first) , ' +' , (allDay size - 1) printString])
          x: x y: 1 width: cw - 1 attr: (self attrOf: allDay first)].
      (self lanesOf: timed) do: [:a | | o lane lanes lw from to y0 y1 lx |
        o := a first. lane := a at: 2. lanes := a at: 3.
        lw := (cw - 1) // lanes max: 1.
        lx := x + ((lane - 1) * lw).
        from := o start time minutesOfDay - (firstHour * 60).
        to := from + (o event duration asSeconds // 60).
        y0 := top + (from * rph // 60).
        y1 := top + ((to * rph + 59) // 60) - 1.
        y1 < y0 ifTrue: [y1 := y0].
        y0 := y0 max: top. y1 := y1 min: c height - 1.
        y0 <= y1 ifTrue: [
          c fill: (Rect x: lx y: y0 width: lw height: y1 - y0 + 1) attr: (self attrOf: o).
          "écran natif : le bloc en pixels par-dessus les cellules (rien au terminal)"
          c isDecorating ifTrue: [
            c decorate: #eventblock rect: (Rect x: lx y: y0 width: lw height: y1 - y0 + 1)
              data: {o title. o timeString. o color. o = self selectedOccurrence}].
          c text: o title x: lx y: y0 width: lw attr: (self attrOf: o).
          y1 > y0 ifTrue: [c text: o timeString x: lx y: y0 + 1 width: lw attr: (self attrOf: o)]]]].
    "traits entre les colonnes"
    n > 1 ifTrue: [1 to: n - 1 do: [:d | c vline: gutter + (d * cw) - 1 y: 0 height: c height code: 9474 attr: t border]]
  ]
  drawListOn: c [
    | t y |
    t := self theme.
    y := 0.
    0 to: 13 do: [:k | | day os |
      day := self date + k.
      os := self occurrencesOn: day.
      (os notEmpty or: [k = 0]) ifTrue: [
        y < c height ifTrue: [c text: day longString , (day = today ifTrue: [' (aujourd''hui)'] ifFalse: ['']) x: 0 y: y width: c width attr: (self dayAttr: day month: nil)].
        y := y + 1.
        os do: [:o | | line |
          y < c height ifTrue: [
            line := (o isAllDay ifTrue: [o timeString] ifFalse: [o timeString]) , '  ' , o title ,
              (o location isNil ifTrue: [''] ifFalse: [' · ' , o location]) ,
              (o calendar isNil ifTrue: [''] ifFalse: [' · ' , o calendar name]).
            c text: '▌' x: 1 y: y attr: (PlannerView markAttrOf: o color).
            c text: line x: 3 y: y width: c width - 3 attr: ((day = self date and: [o = self selectedOccurrence]) ifTrue: [t selected] ifFalse: [t normal])].
          y := y + 1]]]
  ]
]

"requires: Array Attr Date Dictionary Key OrderedCollection Rect Time Utf8 View"
