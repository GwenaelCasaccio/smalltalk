"Glisser-déposer entre les vues (épique #504, étape 15) : une vue offre un objet à glisser
 (dragObjectAtX:y:), une autre l'accepte (acceptsDrop:, drop:atX:y:). Le glissé commence quand le
 pointeur s'éloigne de deux cellules de l'appui ; Échap l'annule ; la source apprend la fin
 (dragFinished:accepted:). Dans une fenêtre, l'objet passe tel quel ; vers une autre application,
 seulement une donnée simple (texte, nombre, symbole, booléen, tableaux de ces valeurs) : elle est
 copiée, comme par le presse-papiers. Le bureau (93-desktop.st) suit le pointeur et dessine le
 libellé ; une fenêtre seule (sans bureau, tests) le fait elle-même."

Object subclass: DragSession [
  | source object label window x y target |
  DragSession class >> source: aView object: anObject [ ^self new setSource: aView object: anObject ]
  setSource: aView object: anObject [ source := aView. object := anObject. label := aView dragLabelFor: anObject ]
  source [ ^source ]
  object [ ^object ]
  label [ ^label ]
  label: aString [ label := aString ]
  window [ ^window ]
  window: aWindow [ window := aWindow ]
  x [ ^x ]
  y [ ^y ]
  moveToX: px y: py [ x := px. y := py ]
  target [ ^target ]
  target: aView [ target := aView ]
  "donnée qui peut passer d'une application à l'autre (copiée)"
  DragSession class >> isTransferable: o [ ^self isTransferable: o depth: 0 ]
  DragSession class >> isTransferable: o depth: d [
    (o isNil or: [o == true or: [o == false]]) ifTrue: [^true].
    (o isString or: [o isSymbol or: [o isNumber or: [o isCharacter]]]) ifTrue: [^true].
    (o class == Array and: [d < 4 and: [o size <= 10000]]) ifTrue: [^o allSatisfy: [:e | self isTransferable: e depth: d + 1]].
    ^false
  ]
  "l'objet tel qu'il arrive dans aWindow (copie vers une autre application) ; nil : refusé"
  objectFor: aWindow [
    (self isLocalTo: aWindow) ifTrue: [^object].
    (DragSession isTransferable: object) ifFalse: [^nil].
    ^DragSession copyOf: object
  ]
  DragSession class >> copyOf: o [
    o class == Array ifTrue: [^o collect: [:e | self copyOf: e]].
    (o isString and: [o isSymbol not]) ifTrue: [^o copy].
    ^o
  ]
  "même fenêtre ou même application : l'objet passe tel quel"
  isLocalTo: aWindow [ ^aWindow notNil and: [window notNil and: [aWindow == window or: [aWindow application == window application]]] ]
  canGoTo: aWindow [ ^(self isLocalTo: aWindow) or: [DragSession isTransferable: object] ]
  "vue d'une fenêtre qui accepte le dépôt au point (coordonnées de la fenêtre) : {vue. x. y} ou nil"
  targetIn: aWindow atWindowX: wx y: wy [
    | r v |
    (self canGoTo: aWindow) ifFalse: [^nil].
    r := aWindow viewAtWindowX: wx y: wy.
    r isNil ifTrue: [^nil].
    v := r first.
    [v notNil and: [v ~~ aWindow]] whileTrue: [
      (v acceptsDrop: self) ifTrue: [^{v. wx + aWindow bounds x - v absoluteX. wy + aWindow bounds y - v absoluteY}].
      v := v parent].
    ^nil
  ]
  "dépôt dans la fenêtre : vrai si une vue l'a pris"
  dropIn: aWindow atWindowX: wx y: wy [
    | t o ok |
    t := self targetIn: aWindow atWindowX: wx y: wy.
    t isNil ifTrue: [^false].
    o := self objectFor: aWindow.
    o == object ifFalse: [object := o].
    ok := (t first drop: self atX: (t at: 2) y: (t at: 3)) ~~ false.
    ^ok
  ]
  printOn: aStream [ aStream nextPutAll: 'DragSession('; print: label; nextPut: $) ]
]

View extend [
  "objet à glisser depuis le point (coordonnées de la vue), nil : rien"
  dragObjectAtX: px y: py [ ^nil ]
  dragLabelFor: anObject [
    | s |
    s := (anObject isKindOf: Collection) & anObject isString not
      ifTrue: [anObject size printString , ' éléments']
      ifFalse: [anObject displayString].
    ^(Utf8 columnsOf: s) > 30 ifTrue: [(s copyFrom: 1 to: 29) , '…'] ifFalse: [s]
  ]
  acceptsDrop: aSession [ ^false ]
  "rend false si le dépôt n'a pas été pris"
  drop: aSession atX: px y: py [ ^false ]
  dragFinished: aSession accepted: aBoolean [ ]
]

ListBox extend [
  "glisser les éléments choisis (ou celui sous le pointeur) ; onDrop: [:objet :indice | …] accepte"
  draggable: aBoolean [ self propertyAt: #draggable put: aBoolean ]
  onDrop: aBlock [ self propertyAt: #onDrop put: aBlock ]
  onDrop: aBlock accepts: testBlock [ self propertyAt: #onDrop put: aBlock. self propertyAt: #dropTest put: testBlock ]
  dragObjectAtX: px y: py [
    | i |
    (self propertyAt: #draggable) == true ifFalse: [^nil].
    i := self top + py + 1.
    i > self size ifTrue: [^nil].
    (self isSelected: i) ifFalse: [^Array with: (self itemAt: i)].
    ^self selectedItems
  ]
  acceptsDrop: aSession [
    | t |
    (self propertyAt: #onDrop) isNil ifTrue: [^false].
    t := self propertyAt: #dropTest.
    ^t isNil or: [(t value: aSession object) == true]
  ]
  "indice d'insertion : avant la rangée visée"
  drop: aSession atX: px y: py [
    | i |
    i := (self top + py + 1) min: self size + 1.
    (self propertyAt: #onDrop) value: aSession object value: i.
    ^true
  ]
]

TextView extend [
  "un texte se dépose au curseur d'un texte modifiable"
  acceptsDrop: aSession [ ^self readOnly not and: [aSession object isString] ]
  drop: aSession atX: px y: py [ self insert: aSession object. ^true ]
]

"requires: Array Collection ListBox Object TextView Utf8 View"
