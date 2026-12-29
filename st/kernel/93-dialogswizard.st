"Assistant en étapes (épique #504, étape 11) : un dialogue dont le corps montre une page à la fois ;
 Précédent / Suivant (Terminer à la dernière page) / Annuler ; chaque page peut avoir une validation
 [:page | nil si elle est bonne, sinon le message] qui empêche d'avancer ; le titre dit l'étape.
 Résultat : la valeur du bloc finish: (par défaut true), nil si annulé.

   w := Wizard title: 'Nouveau projet'.
   w addPage: nomForm title: 'Nom' validate: [:p | nom text isEmpty ifTrue: ['un nom'] ifFalse: [nil]].
   w addPage: optionsForm title: 'Options'.
   w finish: [Projet nom: nom text].
   window openDialog: w then: [:projet | …]"
Dialog subclass: Wizard [
  | pages index baseTitle error finish previous next |
  Wizard class >> title: aString [ ^(self title: aString body: Vertical new) setUpWizard: aString ]
  setUpWizard: aString [
    pages := OrderedCollection new.
    index := 0.
    baseTitle := aString.
    error := Label text: ''.
    error attr: (Theme current styleFor: #error state: #normal) attr.
    previous := self wizardButton: 'Précédent' do: [self back].
    next := self wizardButton: 'Suivant' do: [self forward].
    self addButton: 'Annuler' do: [nil].
    defaultButton := next.
    ^self
  ]
  "bouton qui ne ferme pas le dialogue"
  wizardButton: aLabel do: aBlock [
    | b |
    b := Button label: aLabel do: aBlock.
    b parent: self.
    buttons add: b.
    ^b
  ]
  addPage: aView title: aString [ ^self addPage: aView title: aString validate: nil ]
  addPage: aView title: aString validate: aBlock [
    pages add: {aView. aString. aBlock}.
    index = 0 ifTrue: [self showPage: 1] ifFalse: [self updateTitle].
    ^aView
  ]
  finish: aBlock [ finish := aBlock ]
  pages [ ^pages collect: [:p | p first] ]
  index [ ^index ]
  page [ ^index = 0 ifTrue: [nil] ifFalse: [(pages at: index) first] ]
  isLast [ ^index = pages size ]
  errorText [ ^error text ]
  showPage: i [
    | p |
    index := i.
    p := pages at: i.
    body removeAll.
    body add: p first.
    body add: error size: (Constraint fixed: 1).
    error text: ''.
    self updateTitle.
    previous disabled: i = 1.
    self layout.
    window isNil ifFalse: [window layoutDialog].
    self focusFirst.
    self invalidate
  ]
  "titre (étape i/n et titre de la page) et libellé de Suivant / Terminer"
  updateTitle [
    title := baseTitle , ' — ' , index printString , '/' , pages size printString , ' : ' , ((pages at: index) at: 2).
    next label: (self isLast ifTrue: ['Terminer'] ifFalse: ['Suivant'])
  ]
  "message de la validation de la page (nil : bonne)"
  check [
    | v m |
    v := (pages at: index) at: 3.
    v isNil ifTrue: [^nil].
    m := v numArgs = 0 ifTrue: [v value] ifFalse: [v value: self page].
    ^m
  ]
  forward [
    | m |
    m := self check.
    m isNil ifFalse: [error text: m. self invalidate. ^false].
    self isLast ifTrue: [self close: (finish isNil ifTrue: [true] ifFalse: [finish value]). ^true].
    self showPage: index + 1.
    ^true
  ]
  back [ index > 1 ifTrue: [self showPage: index - 1]. ^true ]
  preferredHeight [
    | h |
    h := pages inject: 1 into: [:a :p | a max: ((p first preferredHeightForWidth: 50) ifNil: [3])].
    ^h + 1 + 4 + 1
  ]
  preferredWidth [ ^(super preferredWidth max: 54) max: (Utf8 columnsOf: title) + 6 ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Button Constraint Dialog Label OrderedCollection Theme Utf8 Vertical"
