"Objets vivants sur les diapositives (épique #190, étape 5) : une feuille, un graphique, un plan
 s'y montrent par leur vue (SlideObject, 99-deckview.st) ; un plan devient une présentation
 (Outline>>asDeck, « Présenter ce plan » dans l'outil des plans). Chargé après le tableur et les plans."
Sheet extend [
  hasSlideView [ ^true ]
  slideViewIn: aRenderer [ ^SheetView new sheet: self tool: nil ]
]
SheetChart extend [
  hasSlideView [ ^true ]
  slideViewIn: aRenderer [ | c | c := self. ^ChartView new source: [c] ]
]
Outline extend [
  hasSlideView [ ^true ]
  slideViewIn: aRenderer [ ^OutlineView new outline: self; yourself ]
  "une présentation tirée du plan : titre, puis par nœud de premier niveau une diapositive (ou un
   intercalaire suivi de diapositives quand ses enfants ont eux-mêmes des enfants) ; tâches, cases et
   sections deviennent des points, notes du texte, blocs de code du code (évalué en direct si le plan a
   confiance), tableaux des feuilles"
  asDeck [
    | trusted |
    trusted := self isTrusted.
    ^(Deck title: self title do: [:d |
      d titleSlide: self title subtitle: ''.
      self children do: [:n | n addSlidesTo: d]])
        trusted: trusted;
        yourself
  ]
]
OutlineNode extend [
  addSlidesTo: aDeck [
    (self children anySatisfy: [:c | c hasChildren]) ifTrue: [
      aDeck section: self title.
      ^self children do: [:c | c addSlidesTo: aDeck]].
    aDeck slide: self title do: [:s | self addBodyTo: s]
  ]
  "les enfants comme éléments d'une diapositive : points consécutifs regroupés en une liste"
  addBodyTo: aSlide [
    | points flush |
    points := OrderedCollection new.
    flush := [points isEmpty ifFalse: [aSlide bullets: points asArray. points := OrderedCollection new]].
    self children do: [:c |
      c slideElement isNil
        ifTrue: [points add: c title]
        ifFalse: [flush value. aSlide add: c slideElement]].
    flush value
  ]
  "élément propre d'un nœud (nil : un point de liste)"
  slideElement [ ^nil ]
]
Note extend [
  slideElement [ ^SlideText text: self text ]
  "une note seule : sa première ligne en titre, le reste en texte"
  addSlidesTo: aDeck [
    | ls |
    ls := self text splitLines.
    aDeck slide: self title do: [:s |
      ls size > 1 ifTrue: [s text: ((ls copyFrom: 2 to: ls size) inject: '' into: [:a :l | a isEmpty ifTrue: [l] ifFalse: [a , (String with: (Character value: 10)) , l]])]]
  ]
]
CodeBlock extend [
  slideElement [ ^SlideCode source: self source live: self language == #smalltalk ]
  addSlidesTo: aDeck [ aDeck slide: 'Code' do: [:s | s add: self slideElement] ]
]
OutlineTable extend [
  slideElement [ ^SlideObject on: (Sheet rows: self rows trusted: (self outline isNil or: [self outline isTrusted])) ]
  addSlidesTo: aDeck [ aDeck slide: (self title isEmpty ifTrue: ['Tableau'] ifFalse: [self title]) do: [:s | s add: self slideElement] ]
]
OutlineTool extend [
  presentOutline [ DeckTool openIn: desktop on: outline asDeck ]
]

"requires: Character ChartView CodeBlock Deck DeckTool Note OrderedCollection Outline OutlineNode OutlineTable
  OutlineTool OutlineView Sheet SheetChart SheetView SlideCode SlideObject SlideText String"
