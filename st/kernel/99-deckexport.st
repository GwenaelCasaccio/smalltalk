"Présentations, exports (épique #190, étape 8) : Markdown (une diapositive par section, séparées
 par ---, notes en citation) et page HTML autonome (UTF-8, style intégré, une diapositive 16:9 par
 section, feuilles en tableaux calculés, graphiques en SVG, code non évalué). Rien n'y est exécuté :
 le code « live » est écrit comme du code."

Object subclass: DeckExport [
  | deck out |
  DeckExport class >> on: aDeck [ ^self new setDeck: aDeck ]
  setDeck: aDeck [ deck := aDeck ]
  nl [ out nextPut: (Character value: 10) ]
  line: aString [ out nextPutAll: aString. self nl ]

  "--- Markdown"
  markdown [
    out := WriteStream on: String new.
    self line: '# ' , deck title.
    deck slides do: [:s | self nl. self line: '---'. self nl. self markdownSlide: s].
    ^out contents
  ]
  markdownSlide: s [
    s layout == #section
      ifTrue: [self line: '# ' , s title]
      ifFalse: [self line: '## ' , s title].
    s layout == #title ifTrue: [s subtitle isEmpty ifFalse: [self nl. self line: '*' , s subtitle , '*']].
    s bodyElements do: [:e | self nl. self markdownElement: e].
    s notes isEmpty ifFalse: [
      self nl.
      s notes splitLines do: [:l | self line: '> ' , l]]
  ]
  markdownElement: e [
    e class == SlideHeading ifTrue: [^self line: '### ' , e text].
    e class == SlideText ifTrue: [^self line: e text].
    e class == SlideBullets ifTrue: [^e items do: [:i | self line: '- ' , i]].
    e class == SlideCode ifTrue: [self line: '```smalltalk'. self line: e source. ^self line: '```'].
    e class == SlideObject ifTrue: [^self markdownObject: e object]
  ]
  markdownObject: o [
    | rows |
    rows := DeckExport tableOf: o.
    rows isNil ifFalse: [
      rows isEmpty ifTrue: [^self].
      self line: '| ' , ((1 to: rows first size) inject: '' into: [:a :i | a , (Sheet columnName: i) , ' | ']).
      self line: '|' , ((1 to: rows first size) inject: '' into: [:a :i | a , ' --- |']).
      ^rows do: [:r | self line: '| ' , (r inject: '' into: [:a :c | a , (DeckExport cellText: c) , ' | '])]].
    o isSheetChart ifTrue: [^self line: '`' , (o sparkline: (o values size min: 60)) , '`'].
    self line: '```'. self line: (DeckExport printOf: o). self line: '```'
  ]
  "rangées d'un objet tabulaire (feuille : textes calculés), nil sinon"
  DeckExport class >> tableOf: o [
    | nr nc |
    (o isKindOf: Sheet) ifFalse: [^nil].
    nr := o rowCount min: 200. nc := o columnCount min: 26.
    ^(1 to: nr) collect: [:r | (1 to: nc) collect: [:c | o textAtRow: r column: c]]
  ]
  DeckExport class >> cellText: c [
    | w |
    w := WriteStream on: String new.
    (c ifNil: ['']) do: [:ch | ch = $| ifTrue: [w nextPut: $\]. w nextPut: ch].
    ^w contents
  ]
  DeckExport class >> printOf: o [ ^[o printString] on: Error do: [:e | '?'] ]

  "--- HTML"
  DeckExport class >> style [
    ^'body{margin:0;background:#7d8085;font:18px/1.4 Helvetica,Arial,sans-serif}
.slide{box-sizing:border-box;width:min(96vw,170vh);aspect-ratio:16/9;margin:2vh auto;padding:4% 6%;background:#fff;color:#000;border:1px solid #000;box-shadow:4px 4px 0 #555;overflow:hidden;position:relative}
.slide h1{font-size:2.6em;margin:0 0 .5em}.slide.title,.slide.section{display:flex;flex-direction:column;justify-content:center;text-align:center}
.slide .sub{color:#555;font-size:1.3em}.cols{display:grid;grid-template-columns:1fr 1fr;gap:3em}
pre{background:#e9e9e9;padding:.6em;border:1px solid #8c8c8c;overflow:auto}table{border-collapse:collapse}td{border:1px solid #8c8c8c;padding:.2em .6em;text-align:right}
.num{position:absolute;right:2em;bottom:1em;color:#555;font-size:.8em}.notes{display:none}
@media print{body{background:#fff}.slide{page-break-after:always;box-shadow:none;margin:0 auto}}'
  ]
  html [
    out := WriteStream on: String new.
    self line: '<!DOCTYPE html>'.
    self line: '<html><head><meta charset="utf-8"><title>' , (self esc: deck title) , '</title>'.
    self line: '<style>' , DeckExport style , '</style></head><body>'.
    deck slides doWithIndex: [:s :i | self htmlSlide: s index: i].
    self line: '</body></html>'.
    ^out contents
  ]
  htmlSlide: s index: i [
    out nextPutAll: '<section class="slide ' , s layout asString , '">'.
    out nextPutAll: '<h1>' , (self esc: s title) , '</h1>'.
    s layout == #title ifTrue: [s subtitle isEmpty ifFalse: [out nextPutAll: '<p class="sub">' , (self esc: s subtitle) , '</p>']].
    s layout == #twoColumns
      ifTrue: [
        out nextPutAll: '<div class="cols"><div>'.
        (s bodyElements select: [:e | e column = 1]) do: [:e | self htmlElement: e].
        out nextPutAll: '</div><div>'.
        (s bodyElements select: [:e | e column = 2]) do: [:e | self htmlElement: e].
        out nextPutAll: '</div></div>']
      ifFalse: [s bodyElements do: [:e | self htmlElement: e]].
    s notes isEmpty ifFalse: [out nextPutAll: '<aside class="notes">' , (self esc: s notes) , '</aside>'].
    out nextPutAll: '<span class="num">' , i printString , ' / ' , deck size printString , '</span>'.
    self line: '</section>'
  ]
  htmlElement: e [
    e class == SlideHeading ifTrue: [^out nextPutAll: '<h2>' , (self esc: e text) , '</h2>'].
    e class == SlideText ifTrue: [^e text splitLines do: [:l | l trimSeparators isEmpty ifFalse: [out nextPutAll: '<p>' , (self esc: l) , '</p>']]].
    e class == SlideBullets ifTrue: [
      out nextPutAll: '<ul>'.
      e items do: [:it | out nextPutAll: '<li>' , (self esc: it) , '</li>'].
      ^out nextPutAll: '</ul>'].
    e class == SlideCode ifTrue: [^out nextPutAll: '<pre><code>' , (self esc: e source) , '</code></pre>'].
    e class == SlideObject ifTrue: [^self htmlObject: e object]
  ]
  htmlObject: o [
    | rows |
    rows := DeckExport tableOf: o.
    rows isNil ifFalse: [
      out nextPutAll: '<table>'.
      rows do: [:r | out nextPutAll: '<tr>'. r do: [:c | out nextPutAll: '<td>' , (self esc: (c ifNil: [''])) , '</td>']. out nextPutAll: '</tr>'].
      ^out nextPutAll: '</table>'].
    o isSheetChart ifTrue: [^self svgChart: o].
    out nextPutAll: '<pre>' , (self esc: (DeckExport printOf: o)) , '</pre>'
  ]
  "graphique en SVG : valeurs mises à l'échelle (0 à 1000), barres ou ligne"
  svgChart: aChart [
    | vs n w |
    vs := aChart decorationData: (aChart values size min: 200).
    n := (vs at: 2) size max: 1.
    w := 1000 // n.
    out nextPutAll: '<svg viewBox="0 0 1000 1000" width="100%" style="max-height:50vh" preserveAspectRatio="none">'.
    vs first == #bars
      ifTrue: [(vs at: 2) doWithIndex: [:v :i |
        out nextPutAll: '<rect x="' , ((i - 1) * w) printString , '" y="' , (1000 - v) printString , '" width="' , (w - 4 max: 1) printString , '" height="' , v printString , '" fill="#000"/>']]
      ifFalse: [
        out nextPutAll: '<polyline fill="none" stroke="#000" stroke-width="8" points="'.
        (vs at: 2) doWithIndex: [:v :i | out nextPutAll: ((i - 1) * w + (w // 2)) printString , ',' , (1000 - v) printString , ' '].
        out nextPutAll: '"/>'].
    out nextPutAll: '</svg>'
  ]
  esc: s [
    | w |
    w := WriteStream on: String new.
    s do: [:c |
      c = $& ifTrue: [w nextPutAll: '&amp;'] ifFalse: [
      c = $< ifTrue: [w nextPutAll: '&lt;'] ifFalse: [
      c = $> ifTrue: [w nextPutAll: '&gt;'] ifFalse: [
      c = $" ifTrue: [w nextPutAll: '&quot;'] ifFalse: [w nextPut: c]]]]].
    ^w contents
  ]
]

Deck extend [
  asMarkdown [ ^(DeckExport on: self) markdown ]
  asHtml [ ^(DeckExport on: self) html ]
]
"requires: Character Deck Error Object Sheet SlideBullets SlideCode SlideHeading SlideObject SlideText String
  WriteStream"
