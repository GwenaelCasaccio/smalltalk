"Le tableur sur les diapositives (épique #190, étape 5) : une feuille et un graphique sont des
 objets vivants d'une diapositive (SlideObject, 99-deckview.st)."
Sheet extend [
  hasSlideView [ ^true ]
  slideViewIn: aRenderer [ ^SheetView new sheet: self tool: nil ]
]
SheetChart extend [
  hasSlideView [ ^true ]
  slideViewIn: aRenderer [ | c | c := self. ^ChartView new source: [c] ]
]

"requires: ChartView Sheet SheetChart SheetView"
