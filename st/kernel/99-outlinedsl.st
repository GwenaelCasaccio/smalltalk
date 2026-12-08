"Plans (étape 2) : DSL Smalltalk. Un plan s'écrit avec des messages ordinaires (constructeurs),
 et son fichier est du Smalltalk évalué au chargement :
   Outline title: 'Projet' do: [:n1 |
     n1 section: 'Plan' do: [:n2 |
       n2 task: 'Étape 1' do: [:n3 | n3 state: #done].
       n2 note: 'texte'.
       n2 checklist: 'Courses' do: [:n3 | n3 item: 'lait' checked: true].
       n2 table: {{'a'. 1}. {'b'. 2}}.
       n2 code: '3 + 4' language: #smalltalk.
       n2 link: 'voir' to: 7]]
 Chaque constructeur ajoute le nœud, évalue le bloc do: avec lui (attributs puis enfants) et le
 rend. Écriture canonique (dslString, saveTo:) : par nœud, le message de création (dslCreation),
 les attributs non par défaut (dslAttributes), les enfants ; id: seulement pour les nœuds visés par
 un lien ; listes d'enfants découpées (in:) pour rester sous 255 littéraux par bloc. Les valeurs
 s'écrivent par outlineLiteral (chaînes, symboles, entiers, nil, booléens, tableaux, Date, workflow ;
 un autre objet : erreur). Un nouveau genre de nœud définit son constructeur (OutlineNode extend),
 dslCreation et dslAttributes. Chargement : Outline fromString: / load: (évaluation : le fichier
 peut contenir du code ; il est réécrit en valeurs à l'enregistrement)."

"--- littéraux"
Object extend [
  outlineLiteral [ ^OutlineError signal: 'cannot write ' , self printString , ' in an outline' ]
]
String extend [ outlineLiteral [ ^self quotedLiteral ] ]
Symbol extend [ outlineLiteral [ ^self symbolLiteral ] ]
Integer extend [ outlineLiteral [ ^self printString ] ]
UndefinedObject extend [ outlineLiteral [ ^'nil' ] ]
Boolean extend [ outlineLiteral [ ^self printString ] ]
Array extend [
  outlineLiteral [
    | s |
    s := WriteStream on: (String new: 32).
    s nextPut: ${.
    self do: [:e | s nextPutAll: e outlineLiteral] separatedBy: [s nextPutAll: '. '].
    s nextPut: $}.
    ^s contents
  ]
]
OrderedCollection extend [ outlineLiteral [ ^self asArray outlineLiteral ] ]
Date extend [
  outlineLiteral [ | c | c := self civil. ^'(Date year: ' , (c at: 1) printString , ' month: ' , (c at: 2) printString , ' day: ' , (c at: 3) printString , ')' ]
]
TaskWorkflow extend [
  outlineLiteral [ ^'(TaskWorkflow states: ' , states outlineLiteral , ' done: ' , doneStates outlineLiteral , ')' ]
  = other [ ^(other isKindOf: TaskWorkflow) and: [states = other states and: [doneStates = other doneStates]] ]
  hash [ ^states hash ]
]

Error subclass: OutlineError [ ]

"--- constructeurs : chacun ajoute le nœud, évalue aBlock avec lui (nil : rien) et le rend"
OutlineNode extend [
  build: aNode do: aBlock [
    self add: aNode.
    aBlock isNil ifFalse: [aBlock value: aNode].
    ^aNode
  ]
  "évalue aBlock avec le nœud lui-même (l'écriture y découpe les longues listes d'enfants)"
  in: aBlock [ aBlock value: self ]
  id: anInteger [ self setId: anInteger ]
  section: aTitle [ ^self section: aTitle do: nil ]
  section: aTitle do: aBlock [ ^self build: (Section title: aTitle) do: aBlock ]
  task: aTitle [ ^self task: aTitle do: nil ]
  task: aTitle do: aBlock [ ^self build: (Task title: aTitle) do: aBlock ]
  note: aText [ ^self note: aText do: nil ]
  note: aText do: aBlock [ ^self build: (Note text: aText) do: aBlock ]
  checklist: aTitle [ ^self checklist: aTitle do: nil ]
  checklist: aTitle do: aBlock [ ^self build: (Checklist title: aTitle) do: aBlock ]
  item: aLabel checked: aBoolean [ ^self item: aLabel checked: aBoolean do: nil ]
  item: aLabel checked: aBoolean do: aBlock [ ^self build: (CheckItem label: aLabel checked: aBoolean) do: aBlock ]
  table: rows [ ^self table: rows do: nil ]
  table: rows do: aBlock [ ^self build: (OutlineTable rows: rows) do: aBlock ]
  code: aSource language: aSymbol [ ^self code: aSource language: aSymbol do: nil ]
  code: aSource language: aSymbol do: aBlock [ ^self build: (CodeBlock source: aSource language: aSymbol) do: aBlock ]
  link: aLabel to: aTarget [ ^self link: aLabel to: aTarget do: nil ]
  link: aLabel to: aTarget do: aBlock [ ^self build: (Link label: aLabel target: aTarget) do: aBlock ]

  "--- écriture : message de création (mots-clés et valeurs alternés), attributs non par défaut
   (Associations sélecteur -> valeur, sélecteurs à un argument)"
  dslCreation [ ^self subclassResponsibility ]
  dslAttributes [ ^#() ]
]

Outline class extend [
  title: aString do: aBlock [
    | o |
    o := self title: aString.
    aBlock isNil ifFalse: [aBlock value: o].
    ^o
  ]
  "plan décrit par un texte du DSL (évalué) ; OutlineError si ce n'est pas un plan"
  fromString: aString [
    | o |
    o := Compiler evaluate: aString.
    (o isKindOf: Outline) ifFalse: [^OutlineError signal: 'not an outline: ' , o printString].
    ^o
  ]
  load: aPath [ ^self fromString: (Fs read: aPath) ]
]

Outline extend [
  dslAttributes [
    ^workflow = TaskWorkflow default ifTrue: [#()] ifFalse: [{#workflow: -> workflow}]
  ]
  dslString [ ^OutlineWriter new write: self ]
  saveTo: aPath [ Fs write: aPath with: self dslString ]
]
Section extend [ dslCreation [ ^{'section:'. self title} ] ]
Task extend [
  dslCreation [ ^{'task:'. self title} ]
  dslAttributes [
    | r |
    r := OrderedCollection new.
    state isNil ifFalse: [r add: #state: -> state].
    priority isNil ifFalse: [r add: #priority: -> priority].
    due isNil ifFalse: [r add: #due: -> due].
    self tags isEmpty ifFalse: [r add: #tags: -> self tags].
    ^r
  ]
]
Note extend [ dslCreation [ ^{'note:'. self text} ] ]
Checklist extend [ dslCreation [ ^{'checklist:'. self title} ] ]
CheckItem extend [ dslCreation [ ^{'item:'. self label. 'checked:'. self isChecked} ] ]
OutlineTable extend [
  dslCreation [ ^{'table:'. self rows asArray} ]
  dslAttributes [ ^title isNil ifTrue: [#()] ifFalse: [{#title: -> title}] ]
]
CodeBlock extend [
  dslCreation [ ^{'code:'. self source. 'language:'. self language} ]
  dslAttributes [ ^result isNil ifTrue: [#()] ifFalse: [{#result: -> result}] ]
]
Link extend [ dslCreation [ ^{'link:'. self label. 'to:'. target} ] ]

"--- écriture canonique : une instruction par ligne, indentation de 2, variables n1, n2… par
 profondeur de bloc"
Object subclass: OutlineWriter [
  | out targets depth |
  ChunkSize := 40.
  OutlineWriter class >> chunkSize [ ^ChunkSize ]
  OutlineWriter class >> chunkSize: n [ ChunkSize := n ]
  write: anOutline [
    out := WriteStream on: (String new: 1024).
    targets := Set new.
    anOutline allDo: [:n | (n isLink and: [n isInternal]) ifTrue: [targets add: n target]].
    depth := 0.
    out nextPutAll: 'Outline title: '; nextPutAll: anOutline title outlineLiteral.
    self body: anOutline.
    out nextPut: (Character value: 10).
    ^out contents
  ]
  "attributs et enfants de aNode dans un bloc do: (rien s'il n'y en a pas)"
  body: aNode [
    | stmts var |
    stmts := self statementsOf: aNode.
    stmts isEmpty ifTrue: [^self].
    depth := depth + 1.
    var := 'n' , depth printString.
    out nextPutAll: ' do: [:'; nextPutAll: var; nextPutAll: ' |'.
    self statements: stmts var: var node: aNode.
    out nextPut: $].
    depth := depth - 1
  ]
  "Array de #(#attr sélecteur valeur) et de #(#child nœud)"
  statementsOf: aNode [
    | r |
    r := OrderedCollection new.
    (aNode rawId notNil and: [targets includes: aNode rawId]) ifTrue: [r add: {#attr. #id:. aNode rawId}].
    aNode dslAttributes do: [:a | r add: {#attr. a key. a value}].
    aNode hasChildren ifTrue: [aNode children do: [:c | r add: {#child. c}]].
    ^r
  ]
  "instructions, une par ligne ; au-delà de ChunkSize, la suite dans un bloc in:"
  statements: stmts var: var node: aNode [
    | first rest inner |
    stmts size <= ChunkSize
      ifTrue: [first := stmts. rest := #()]
      ifFalse: [first := stmts copyFrom: 1 to: ChunkSize. rest := stmts copyFrom: ChunkSize + 1 to: stmts size].
    first doWithIndex: [:st :i | i > 1 ifTrue: [out nextPut: $.]. self newline. self statement: st var: var].
    rest isEmpty ifFalse: [
      out nextPut: $..
      self newline.
      depth := depth + 1.
      inner := 'n' , depth printString.
      out nextPutAll: var; nextPutAll: ' in: [:'; nextPutAll: inner; nextPutAll: ' |'.
      self statements: rest var: inner node: aNode.
      out nextPut: $].
      depth := depth - 1]
  ]
  statement: st var: var [
    | parts node |
    out nextPutAll: var; space.
    (st at: 1) == #attr
      ifTrue: [out nextPutAll: (st at: 2); space; nextPutAll: (st at: 3) outlineLiteral]
      ifFalse: [
        node := st at: 2.
        parts := node dslCreation.
        1 to: parts size by: 2 do: [:i |
          i > 1 ifTrue: [out space].
          out nextPutAll: (parts at: i); space; nextPutAll: (parts at: i + 1) outlineLiteral].
        self body: node]
  ]
  newline [
    out nextPut: (Character value: 10).
    depth timesRepeat: [out nextPutAll: '  ']
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Boolean Character CheckItem Checklist CodeBlock Compiler Date Error Fs Integer Link Note
  Object OrderedCollection Outline OutlineNode OutlineTable Section Set String Symbol Task TaskWorkflow
  UndefinedObject WriteStream"
