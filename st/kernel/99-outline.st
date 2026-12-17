"Plans (étape 1 de l'outil d'arbre) : modèle d'un document structuré, en objets. Un Outline est la
 racine d'un arbre d'OutlineNode : Section (titre), Task (titre, état, priorité, échéance,
 étiquettes), Note (texte), Checklist (CheckItem), OutlineTable (lignes de cellules), CodeBlock
 (source, langage, résultat), Link (vers un nœud par identifiant ou vers un fichier). Tout nœud
 peut avoir des enfants. Les états des tâches suivent le TaskWorkflow du plan (extensible). Les
 parcours passent par un OutlineVisitor (double aiguillage : accept: / visitXxx:)."

"--- états des tâches : suite cyclique d'états (symboles), dont certains sont « finis »"
Object subclass: TaskWorkflow [
  | states doneStates |
  TaskWorkflow class >> classTypes [ <ivar: #states type: 'Array<Symbol>'> <ivar: #doneStates type: 'Array<Symbol>'> ]
  TaskWorkflow class >> states: anArray done: doneArray [ ^self new setStates: anArray done: doneArray ]
  "#todo → #doing → #done"
  TaskWorkflow class >> default [ ^self states: #(#todo #doing #done) done: #(#done) ]
  setStates: anArray done: doneArray [
    | bad |
    anArray isEmpty ifTrue: [^self error: 'a workflow needs at least one state'].
    bad := doneArray detect: [:s | (anArray includes: s) not] ifNone: [nil].
    bad isNil ifFalse: [^self error: 'unknown done state ' , bad printString].
    states := anArray asArray.
    doneStates := doneArray asArray
  ]
  states [ ^states ]
  doneStates [ ^doneStates ]
  initialState [ ^states first ]
  includes: aState [ ^states includes: aState ]
  isDone: aState [ ^doneStates includes: aState ]
  "état suivant (cyclique) ; un état inconnu repart du premier"
  next: aState [
    | i |
    i := states indexOf: aState.
    ^(i = 0 or: [i = states size]) ifTrue: [states first] ifFalse: [states at: i + 1]
  ]
  previous: aState [
    | i |
    i := states indexOf: aState.
    ^i <= 1 ifTrue: [states last] ifFalse: [states at: i - 1]
  ]
]

Object subclass: OutlineNode [
  | parent children id |
  parent [ ^parent ]
  setParent: aNode [ parent := aNode ]
  "enfants (lecture : jamais d'écriture, un plan d'une base se lit hors transaction)"
  children [ ^children ifNil: [#()] ]
  "collection des enfants, créée au premier ajout"
  childList [ ^children ifNil: [children := OrderedCollection new] ]
  hasChildren [ ^children notNil and: [children notEmpty] ]
  "racine (l'Outline, ou le nœud le plus haut s'il est détaché)"
  root [ ^parent isNil ifTrue: [self] ifFalse: [parent root] ]
  outline [ | r | r := self root. ^r isOutline ifTrue: [r] ifFalse: [nil] ]
  "profondeur : 0 pour la racine"
  depth [ ^parent isNil ifTrue: [0] ifFalse: [parent depth + 1] ]
  "identifiant unique dans le plan (attribué au premier besoin, ou par setId:)"
  id [
    | o |
    id isNil ifTrue: [o := self outline. o isNil ifFalse: [id := o newId]].
    ^id
  ]
  setId: anInteger [ id := anInteger. self outline ifNotNil: [:o | o noteId: anInteger] ]
  rawId [ ^id ]
  title [ ^'' ]
  kind [ ^#node ]
  isOutline [ ^false ]
  isSection [ ^false ]
  isTask [ ^false ]
  isNote [ ^false ]
  isChecklist [ ^false ]
  isCheckItem [ ^false ]
  isTable [ ^false ]
  isCode [ ^false ]
  isLink [ ^false ]

  "--- arbre"
  add: aNode [ ^self insert: aNode at: self children size + 1 ]
  "insère aNode en position index (1 = premier) ; le retire d'abord de son ancien parent"
  insert: aNode at: index [
    (index < 1 or: [index > (self children size + 1)]) ifTrue: [^self error: 'bad child index ' , index printString].
    (aNode == self or: [self isDescendantOf: aNode]) ifTrue: [^self error: 'a node cannot contain itself'].
    aNode parent isNil ifFalse: [aNode parent removeChild: aNode].
    self childList add: aNode beforeIndex: (index min: self children size + 1).
    aNode setParent: self.
    aNode adoptedBy: self outline.
    ^aNode
  ]
  add: aNode after: sibling [ ^self insert: aNode at: (self indexOfChild: sibling) + 1 ]
  add: aNode before: sibling [ ^self insert: aNode at: (self indexOfChild: sibling) ]
  removeChild: aNode [
    | i |
    i := self indexOfChild: aNode.
    self childList removeIndex: i.
    aNode setParent: nil.
    ^aNode
  ]
  "se retire de son parent"
  remove [ parent isNil ifFalse: [parent removeChild: self] ]
  indexOfChild: aNode [
    | i |
    i := 0.
    self children doWithIndex: [:c :k | (i = 0 and: [c == aNode]) ifTrue: [i := k]].
    i = 0 ifTrue: [^self error: 'not a child'].
    ^i
  ]
  index [ ^parent isNil ifTrue: [0] ifFalse: [parent indexOfChild: self] ]
  isDescendantOf: aNode [
    | p |
    p := parent.
    [p notNil] whileTrue: [p == aNode ifTrue: [^true]. p := p parent].
    ^false
  ]
  "les identifiants déjà posés sont enregistrés dans le plan qui adopte le sous-arbre"
  adoptedBy: anOutline [
    anOutline isNil ifTrue: [^self].
    id isNil ifFalse: [anOutline noteId: id].
    children isNil ifFalse: [children do: [:c | c adoptedBy: anOutline]]
  ]
  "frères"
  previousSibling [ | i | i := self index. ^i <= 1 ifTrue: [nil] ifFalse: [parent children at: i - 1] ]
  nextSibling [ | i | i := self index. ^(i = 0 or: [i = parent children size]) ifTrue: [nil] ifFalse: [parent children at: i + 1] ]

  "--- parcours : préfixe, le nœud puis ses descendants"
  allDo: aBlock [
    aBlock value: self.
    children isNil ifFalse: [children do: [:c | c allDo: aBlock]]
  ]
  descendantsDo: aBlock [ children isNil ifFalse: [children do: [:c | c allDo: aBlock]] ]
  allNodes [ | r | r := OrderedCollection new. self allDo: [:n | r add: n]. ^r ]
  allSelect: aBlock [ | r | r := OrderedCollection new. self allDo: [:n | (aBlock value: n) ifTrue: [r add: n]]. ^r ]
  "tâches et cases du sous-arbre (le nœud compris)"
  tasks [ ^self allSelect: [:n | n isTask] ]
  checkItems [ ^self allSelect: [:n | n isCheckItem] ]
  "progression du sous-arbre : Array (faites, total) des tâches et des cases"
  progress [
    | done total |
    done := 0. total := 0.
    self descendantsDo: [:n |
      (n isTask or: [n isCheckItem]) ifTrue: [
        total := total + 1.
        n isComplete ifTrue: [done := done + 1]]].
    ^Array with: done with: total
  ]
  progressString [ | p | p := self progress. ^'[' , (p at: 1) printString , '/' , (p at: 2) printString , ']' ]
  isComplete [ ^false ]

  "--- visiteur"
  accept: aVisitor [ ^aVisitor visitNode: self ]
  childrenAccept: aVisitor [ children isNil ifFalse: [children do: [:c | c accept: aVisitor]] ]

  printOn: aStream [
    aStream nextPutAll: self class name; nextPut: $(; nextPutAll: self title; nextPut: $)
  ]
]

"--- racine"
OutlineNode subclass: Outline [
  | title workflow nextId trusted |
  Outline class >> new [ ^self basicNew init ]
  Outline class >> title: aString [ ^self new title: aString ]
  init [ title := ''. nextId := 0. workflow := TaskWorkflow default ]
  title [ ^title ]
  title: aString [ title := aString ]
  isOutline [ ^true ]
  kind [ ^#outline ]
  "confiance : un plan créé dans la session (ou chargé par loadTrusted:) est fiable ; un plan lu
   par le bac à sable ne l'est pas (son code s'évalue dans un conteneur, sh demande confirmation)"
  isTrusted [ ^trusted ~= false ]
  trusted: aBoolean [ trusted := aBoolean ]
  workflow [ ^workflow ]
  workflow: aWorkflow [ workflow := aWorkflow ]
  newId [ nextId := nextId + 1. ^nextId ]
  noteId: anInteger [ anInteger > nextId ifTrue: [nextId := anInteger] ]
  "nœud d'identifiant n (nil s'il n'existe pas) ; n'attribue pas d'identifiant"
  nodeWithId: n [ ^self allNodes detect: [:node | node rawId = n] ifNone: [nil] ]
  sections [ ^self allSelect: [:n | n isSection] ]
  "tâches non finies, finies"
  openTasks [ ^self tasks reject: [:t | t isComplete] ]
  doneTasks [ ^self tasks select: [:t | t isComplete] ]
  tasksTagged: aSymbol [ ^self tasks select: [:t | t hasTag: aSymbol] ]
  tasksInState: aSymbol [ ^self tasks select: [:t | t state == aSymbol] ]
  accept: aVisitor [ ^aVisitor visitOutline: self ]
]

OutlineNode subclass: Section [
  | title |
  Section class >> title: aString [ ^self new title: aString ]
  title [ ^title ifNil: [''] ]
  title: aString [ title := aString ]
  isSection [ ^true ]
  kind [ ^#section ]
  accept: aVisitor [ ^aVisitor visitSection: self ]
]

"tâche : l'état appartient au workflow du plan (le défaut s'il est détaché) ; priorité : entier
 (1 = la plus haute) ou nil ; échéance : n'importe quel objet (Date plus tard) ou nil"
OutlineNode subclass: Task [
  | title state priority due tags |
  Task class >> title: aString [ ^self new title: aString ]
  title [ ^title ifNil: [''] ]
  title: aString [ title := aString ]
  isTask [ ^true ]
  kind [ ^#task ]
  workflow [ ^self outline ifNil: [TaskWorkflow default] ifNotNil: [:o | o workflow] ]
  state [ ^state ifNil: [self workflow initialState] ]
  state: aSymbol [
    (self workflow includes: aSymbol) ifFalse: [^self error: 'unknown task state ' , aSymbol printString].
    state := aSymbol
  ]
  "état brut (nil : l'état initial du workflow)"
  rawState [ ^state ]
  rawState: aSymbol [ state := aSymbol ]
  "état suivant / précédent du workflow (cyclique)"
  advance [ state := self workflow next: self state ]
  retreat [ state := self workflow previous: self state ]
  isComplete [ ^self workflow isDone: self state ]
  isOpen [ ^self isComplete not ]
  complete [ state := self workflow doneStates first ]
  priority [ ^priority ]
  priority: anInteger [
    (anInteger isNil or: [anInteger isInteger and: [anInteger >= 1]])
      ifFalse: [^self error: 'priority must be nil or an integer >= 1'].
    priority := anInteger
  ]
  due [ ^due ]
  due: anObject [ due := anObject ]
  tags [ ^tags ifNil: [#()] ]
  tags: aCollection [ tags := aCollection asArray ]
  hasTag: aSymbol [ ^self tags includes: aSymbol ]
  addTag: aSymbol [ (self hasTag: aSymbol) ifFalse: [tags := self tags , (Array with: aSymbol)] ]
  removeTag: aSymbol [ tags := (self tags reject: [:t | t == aSymbol]) asArray ]
  accept: aVisitor [ ^aVisitor visitTask: self ]
  printOn: aStream [
    aStream nextPutAll: 'Task('; print: self state; space; nextPutAll: self title; nextPut: $)
  ]
]

OutlineNode subclass: Note [
  | text |
  Note class >> text: aString [ ^self new text: aString ]
  text [ ^text ifNil: [''] ]
  text: aString [ text := aString ]
  "titre = première ligne du texte"
  title [ | ls | ls := self text splitLines. ^ls isEmpty ifTrue: [''] ifFalse: [ls first] ]
  isNote [ ^true ]
  kind [ ^#note ]
  accept: aVisitor [ ^aVisitor visitNote: self ]
]

OutlineNode subclass: Checklist [
  | title |
  Checklist class >> title: aString [ ^self new title: aString ]
  "liste à partir de libellés, ou de paires #(libellé coché)"
  Checklist class >> items: aCollection [
    | c |
    c := self new.
    aCollection do: [:e |
      (e isKindOf: Array)
        ifTrue: [c addItem: (e at: 1) checked: (e at: 2)]
        ifFalse: [c addItem: e checked: false]].
    ^c
  ]
  title [ ^title ifNil: [''] ]
  title: aString [ title := aString ]
  isChecklist [ ^true ]
  kind [ ^#checklist ]
  addItem: aString checked: aBoolean [ ^self add: (CheckItem label: aString checked: aBoolean) ]
  items [ ^self children select: [:c | c isCheckItem] ]
  isComplete [ ^self items allSatisfy: [:i | i isChecked] ]
  accept: aVisitor [ ^aVisitor visitChecklist: self ]
]

OutlineNode subclass: CheckItem [
  | label checked |
  CheckItem class >> label: aString checked: aBoolean [ ^self new setLabel: aString checked: aBoolean ]
  setLabel: aString checked: aBoolean [ label := aString. checked := aBoolean == true ]
  label [ ^label ifNil: [''] ]
  label: aString [ label := aString ]
  title [ ^self label ]
  isChecked [ ^checked == true ]
  checked: aBoolean [ checked := aBoolean == true ]
  toggle [ checked := self isChecked not ]
  isComplete [ ^self isChecked ]
  isCheckItem [ ^true ]
  kind [ ^#checkItem ]
  accept: aVisitor [ ^aVisitor visitCheckItem: self ]
]

"tableau : lignes d'Array de cellules (la première ligne sert d'en-tête), toutes de même largeur"
OutlineNode subclass: OutlineTable [
  | title rows |
  OutlineTable class >> rows: aCollection [ ^self new rows: aCollection ]
  title [ ^title ifNil: [''] ]
  title: aString [ title := aString ]
  "lignes (lecture sans écriture : voir OutlineNode>>children) ; rowList : créée au premier ajout"
  rows [ ^rows ifNil: [#()] ]
  rowList [ ^rows ifNil: [rows := OrderedCollection new] ]
  rows: aCollection [
    rows := OrderedCollection new.
    aCollection do: [:r | rows add: r asArray].
    self normalize
  ]
  "complète les lignes courtes par nil"
  normalize [
    | w |
    w := self width.
    rows := rows collect: [:r | r size < w ifTrue: [r , (Array new: w - r size)] ifFalse: [r]]
  ]
  width [ ^self rows inject: 0 into: [:m :r | m max: r size] ]
  height [ ^self rows size ]
  at: row at: col [ ^(self rows at: row) at: col ]
  at: row at: col put: aValue [ ^(self rows at: row) at: col put: aValue ]
  addRow: anArray [ self rowList add: anArray asArray. self normalize ]
  insertRow: anArray at: index [ self rowList add: anArray asArray beforeIndex: index. self normalize ]
  removeRow: index [ self rowList removeIndex: index ]
  addColumn [ rows := self rows collect: [:r | r , (Array new: 1)] ]
  removeColumn: col [
    rows := self rows collect: [:r |
      (r copyFrom: 1 to: col - 1) , (r copyFrom: col + 1 to: r size)]
  ]
  column: col [ ^self rows collect: [:r | r at: col] ]
  isTable [ ^true ]
  kind [ ^#table ]
  accept: aVisitor [ ^aVisitor visitTable: self ]
]

"bloc de code : source, langage (#smalltalk par défaut), dernier résultat (texte) ou nil"
OutlineNode subclass: CodeBlock [
  | source language result |
  CodeBlock class >> source: aString [ ^self new source: aString ]
  CodeBlock class >> source: aString language: aSymbol [ ^(self source: aString) language: aSymbol; yourself ]
  source [ ^source ifNil: [''] ]
  source: aString [ source := aString ]
  language [ ^language ifNil: [#smalltalk] ]
  language: aSymbol [ language := aSymbol ]
  result [ ^result ]
  result: aString [ result := aString ]
  title [ | ls | ls := self source splitLines. ^ls isEmpty ifTrue: [''] ifFalse: [ls first] ]
  isCode [ ^true ]
  kind [ ^#code ]
  accept: aVisitor [ ^aVisitor visitCode: self ]
]

"lien : cible = identifiant d'un nœud du plan (Integer) ou chemin de fichier (String)"
OutlineNode subclass: Link [
  | label target |
  Link class >> label: aString target: anObject [ ^self new setLabel: aString target: anObject ]
  "lien vers un nœud (son identifiant est attribué au besoin)"
  Link class >> to: aNode label: aString [ ^self label: aString target: aNode id ]
  setLabel: aString target: anObject [ label := aString. target := anObject ]
  label [ ^label ifNil: [target printString] ]
  target [ ^target ]
  title [ ^self label ]
  isInternal [ ^target isInteger ]
  isFile [ ^target isString and: [(target startsWith: 'plan://') not] ]
  "nœud visé (nil si absent ou si le lien vise un fichier)"
  resolve [ | o | o := self outline. ^(self isInternal and: [o notNil]) ifTrue: [o nodeWithId: target] ifFalse: [nil] ]
  isLink [ ^true ]
  kind [ ^#link ]
  accept: aVisitor [ ^aVisitor visitLink: self ]
]

"--- visiteur : chaque visitXxx: retombe sur visitNode:, qui visite les enfants"
Object subclass: OutlineVisitor [
  visit: aNode [ ^aNode accept: self ]
  visitNode: aNode [ aNode childrenAccept: self ]
  visitOutline: n [ ^self visitNode: n ]
  visitSection: n [ ^self visitNode: n ]
  visitTask: n [ ^self visitNode: n ]
  visitNote: n [ ^self visitNode: n ]
  visitChecklist: n [ ^self visitNode: n ]
  visitCheckItem: n [ ^self visitNode: n ]
  visitTable: n [ ^self visitNode: n ]
  visitCode: n [ ^self visitNode: n ]
  visitLink: n [ ^self visitNode: n ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Object OrderedCollection"
