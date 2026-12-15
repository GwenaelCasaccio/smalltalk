"Tableur, script et macros (épique #168, étape 9).
 - Script : une feuille est un objet ordinaire — Sheet named:, at:put:, formula:at: (ou
   at:formula:), at:, recalc, onChange:, asValues… ; aSheet open (dans le bureau des commandes,
   Desktop forCommands) l'ouvre dans le Tableur, où les changements faits par le script se voient.
 - Macros : un bloc [:sheet :range | …] (range : la sélection, une SheetRange) nommé par
   aSheet macro: 'nom' do: aBlock, ou une méthode d'une sous-classe de Sheet marquée
   <macro: 'nom'> (sans argument, ou un argument : la sélection). Dans l'outil : F6 (Case > Macro…)
   les propose ; une macro s'annule d'un coup (toutes ses écritures en une édition)."

Sheet extend [
  "alias de at:formula: (ordre de la phrase)"
  formula: aString at: anAddress [ ^self at: anAddress formula: aString ]
  "rectangle de cases (plage) par ses coins"
  rangeFrom: topLeft to: bottomRight [
    | a b |
    a := Sheet addressOf: topLeft. b := Sheet addressOf: bottomRight.
    ^SheetRange sheet: self left: ((a at: 2) min: (b at: 2)) right: ((a at: 2) max: (b at: 2))
      top: ((a at: 1) min: (b at: 1)) bottom: ((a at: 1) max: (b at: 1)) owner: nil
  ]
  "--- macros"
  "macros de la feuille : Associations nom -> bloc [:sheet :range | …]"
  macros [ ^macros ifNil: [#()] ]
  macro: aString do: aBlock [ macros := (self macros asArray reject: [:a | a key = aString]) asArray , {aString -> aBlock} ]
  removeMacro: aString [ macros := (self macros asArray reject: [:a | a key = aString]) asArray ]
  "macros de la feuille et méthodes <macro: 'nom'> de sa classe et de ses superclasses jusqu'à Sheet :
   Associations nom -> bloc [:range | …]"
  allMacros [
    | r seen |
    r := OrderedCollection new.
    seen := Set new.
    self macros do: [:a | (seen includes: a key) ifFalse: [seen add: a key. r add: a key -> [:range | a value value: self value: range]]].
    (Sheet macroMethodsOf: self class) do: [:a | (seen includes: a key) ifFalse: [| sel |
      seen add: a key.
      sel := a value.
      r add: a key -> [:range | sel numArgs = 0 ifTrue: [self perform: sel] ifFalse: [self perform: sel with: range]]]].
    ^r asArray
  ]
  "exécute une macro ; ses écritures deviennent une seule édition (annulée d'un coup)"
  runMacro: aBlock on: aRange [
    | n g r |
    n := history size.
    self batch: [r := aBlock value: aRange].
    history size > n ifTrue: [
      g := SheetGroupEdit new label: 'macro'; yourself.
      [history size > n] whileTrue: [g edits addFirst: history removeLast].
      history addLast: g].
    ^r
  ]
]

Sheet class extend [
  "méthodes <macro: 'nom'> (sélecteur sans argument ou à un argument) de aClass jusqu'à Sheet"
  macroMethodsOf: aClass [
    | r c |
    r := OrderedCollection new.
    c := aClass.
    [c notNil and: [c ~~ Sheet and: [c inheritsFrom: Sheet]]] whileTrue: [
      (c selectors asArray sort: [:a :b | a <= b]) do: [:sel | | m src |
        m := c ownMethodAt: sel.
        src := m isNil ifTrue: [nil] ifFalse: [m source].
        (src notNil and: [sel numArgs <= 1 and: [(src indexOfSubstring: '<macro:') > 0]]) ifTrue: [
          [(StParser parseMethod: src) pragmas do: [:p |
            (p selector asString = 'macro:' and: [p arguments first isString]) ifTrue: [r add: p arguments first -> sel]]]
            on: Error do: [:e | nil]]].
      c := c superclass].
    ^r asArray
  ]
]

Sheet extend [
  "ouverte dans le Tableur du bureau des commandes"
  open [ ^SheetTool openIn: (Desktop forCommands ifNil: [^self error: 'no desktop (st -i --gui)']) on: self ]
]

"requires: Array Desktop Error OrderedCollection Set Sheet SheetGroupEdit SheetRange SheetTool StParser"
