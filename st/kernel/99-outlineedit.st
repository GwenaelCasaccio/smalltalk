"Plans (étape 5) : modifications annulables. Une OutlineEdit sait se faire (do) et se défaire
 (undo) et désigne le nœud à sélectionner ensuite (focus) ; OutlineHistory les exécute (run:),
 les annule et les rétablit (pile de 500 au plus ; une nouvelle modification vide le rétablissement)
 et donne une version (identifiant de l'état : revient à sa valeur quand on annule jusqu'à elle).
 Modifications : OutlineInsert (nœud inséré), OutlineRemove, OutlineMove (changement de parent ou
 de place), OutlineSet (attribut : lecture par un sélecteur, écriture par un autre ; valeurs
 quelconques). Opérations du plan (OutlineNode extend) : editInsert:at:, editRemove, editMoveUp,
 editMoveDown, editDemote (devient le dernier enfant du frère précédent), editPromote (devient le
 frère suivant de son parent), editSet:get:to: — chacune rend une OutlineEdit, ou nil si elle est
 impossible ; rien n'est fait tant qu'elle n'est pas exécutée."

Object subclass: OutlineEdit [
  | id |
  Ids := 0.
  OutlineEdit class >> new [ Ids := Ids + 1. ^self basicNew setId: Ids ]
  setId: n [ id := n ]
  id [ ^id ]
  do [ ^self subclassResponsibility ]
  undo [ ^self subclassResponsibility ]
  "nœud à sélectionner après do / après undo"
  focus [ ^nil ]
  undoFocus [ ^self focus ]
  label [ ^self class name ]
  "nœuds que la modification change (index des tâches d'une base : leurs sous-arbres)"
  touchedNodes [ | f | f := self focus. ^f isNil ifTrue: [#()] ifFalse: [Array with: f] ]
]

OutlineEdit subclass: OutlineInsert [
  | parent index node |
  parent: p index: i node: n [ parent := p. index := i. node := n ]
  do [ parent insert: node at: index ]
  undo [ node remove ]
  touchedNodes [ ^Array with: node ]
  focus [ ^node ]
  "après l'annulation : le frère qui le précédait, sinon le parent"
  undoFocus [ ^index > 1 ifTrue: [parent children at: index - 1] ifFalse: [parent isOutline ifTrue: [parent children isEmpty ifTrue: [nil] ifFalse: [parent children first]] ifFalse: [parent]] ]
  label [ ^'ajout' ]
]

OutlineEdit subclass: OutlineRemove [
  | parent index node |
  node: n [ node := n ]
  do [ parent := node parent. index := node index. node remove ]
  touchedNodes [ ^Array with: node ]
  undo [ parent insert: node at: index ]
  "après la suppression : le suivant, sinon le précédent, sinon le parent"
  focus [
    parent children isEmpty ifTrue: [^parent isOutline ifTrue: [nil] ifFalse: [parent]].
    ^parent children at: (index min: parent children size)
  ]
  undoFocus [ ^node ]
  label [ ^'suppression' ]
]

OutlineEdit subclass: OutlineMove [
  | node oldParent oldIndex newParent newIndex |
  "newIndex : place dans newParent une fois le nœud retiré de son parent actuel"
  node: n to: p index: i [ node := n. newParent := p. newIndex := i ]
  do [ oldParent := node parent. oldIndex := node index. node remove. newParent insert: node at: newIndex ]
  undo [ node remove. oldParent insert: node at: oldIndex ]
  touchedNodes [ ^Array with: node ]
  focus [ ^node ]
  label [ ^'déplacement' ]
]

OutlineEdit subclass: OutlineSet [
  | node getter setter old new |
  node: n get: g set: s value: v [ node := n. getter := g. setter := s. new := v ]
  do [ old := node perform: getter. node perform: setter with: new ]
  undo [ node perform: setter with: old ]
  touchedNodes [ ^Array with: node ]
  focus [ ^node ]
  label [ ^setter ]
]

Object subclass: OutlineHistory [
  | undoStack redoStack |
  Limit := 500.
  OutlineHistory class >> limit [ ^Limit ]
  undoStack [ ^undoStack ifNil: [undoStack := OrderedCollection new] ]
  redoStack [ ^redoStack ifNil: [redoStack := OrderedCollection new] ]
  "exécute et retient anEdit (nil : rien) ; rend anEdit"
  run: anEdit [
    anEdit isNil ifTrue: [^nil].
    anEdit do.
    self undoStack addLast: anEdit.
    self undoStack size > Limit ifTrue: [self undoStack removeFirst].
    self redoStack removeAll.
    ^anEdit
  ]
  canUndo [ ^self undoStack notEmpty ]
  canRedo [ ^self redoStack notEmpty ]
  "défait la dernière modification ; la rend (nil s'il n'y en a pas)"
  undo [
    | e |
    self canUndo ifFalse: [^nil].
    e := self undoStack removeLast.
    e undo.
    self redoStack addLast: e.
    ^e
  ]
  redo [
    | e |
    self canRedo ifFalse: [^nil].
    e := self redoStack removeLast.
    e do.
    self undoStack addLast: e.
    ^e
  ]
  "oublie anEdit s'il est la dernière modification retenue (elle a été défaite autrement :
   transaction annulée)"
  forgetLast: anEdit [ (self canUndo and: [self undoStack last == anEdit]) ifTrue: [self undoStack removeLast] ]
  "prochaine modification à annuler / à rétablir (nil s'il n'y en a pas)"
  nextUndo [ ^self canUndo ifTrue: [self undoStack last] ifFalse: [nil] ]
  nextRedo [ ^self canRedo ifTrue: [self redoStack last] ifFalse: [nil] ]
  "identifiant de l'état : la dernière modification faite (0 : aucune)"
  version [ ^self canUndo ifTrue: [self undoStack last id] ifFalse: [0] ]
  clear [ undoStack := nil. redoStack := nil ]
  size [ ^self undoStack size ]
]

OutlineNode extend [
  editInsert: aNode at: index [ ^OutlineInsert new parent: self index: index node: aNode ]
  "à la suite du nœud (frère suivant)"
  editInsertAfter: aNode [ ^parent editInsert: aNode at: self index + 1 ]
  editAppend: aNode [ ^self editInsert: aNode at: self children size + 1 ]
  editRemove [ ^parent isNil ifTrue: [nil] ifFalse: [OutlineRemove new node: self] ]
  editMoveUp [
    | i |
    parent isNil ifTrue: [^nil].
    i := self index.
    ^i <= 1 ifTrue: [nil] ifFalse: [OutlineMove new node: self to: parent index: i - 1]
  ]
  editMoveDown [
    | i |
    parent isNil ifTrue: [^nil].
    i := self index.
    ^i >= parent children size ifTrue: [nil] ifFalse: [OutlineMove new node: self to: parent index: i + 1]
  ]
  "devient le dernier enfant du frère précédent"
  editDemote [
    | prev |
    prev := self previousSibling.
    ^prev isNil ifTrue: [nil] ifFalse: [OutlineMove new node: self to: prev index: prev children size + 1]
  ]
  "devient le frère suivant de son parent (pas au-dessus du premier niveau)"
  editPromote [
    (parent isNil or: [parent parent isNil]) ifTrue: [^nil].
    ^OutlineMove new node: self to: parent parent index: parent index + 1
  ]
  editSet: setter get: getter to: aValue [ ^OutlineSet new node: self get: getter set: setter value: aValue ]
]

Task extend [
  editAdvance [ ^self editSet: #rawState: get: #rawState to: (self workflow next: self state) ]
  editRetreat [ ^self editSet: #rawState: get: #rawState to: (self workflow previous: self state) ]
  "priorité suivante : aucune → 1 → 2 → 3 → aucune"
  editCyclePriority [
    ^self editSet: #priority: get: #priority
      to: (priority isNil ifTrue: [1] ifFalse: [priority >= 3 ifTrue: [nil] ifFalse: [priority + 1]])
  ]
]
CheckItem extend [
  editToggle [ ^self editSet: #checked: get: #isChecked to: self isChecked not ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array CheckItem Object OrderedCollection OutlineNode Task"
