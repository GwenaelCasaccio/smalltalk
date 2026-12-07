"Classes par composition, étape 6 : syntaxe — Composite subclass: Nom [ | champs | <slot: …>
 <resolve: …> <exclude: …> <alias: …> <hide: …> méthodes… ], chargée par les deux chargeurs
 (Composite class>>defineFrom:), méthodes de classe, rechargement = remontage."
Component subclass: Store [
  | items |
  initialize [ items := OrderedCollection new ]
  add: x [ ^items add: x ]
  size [ ^items size ]
  at: i [ ^items at: i ]
  describe [ ^'store of ' , local size printString ]
]
Component subclass: Walk [
  do: aBlock [ 1 to: self size do: [:i | aBlock value: (self at: i)] ]
  inject: a into: b [ | r | r := a. self do: [:x | r := b value: r value: x]. ^r ]
  describe [ ^'walker' ]
  size [ ^0 ]
  Walk class >> requires [ ^#(#size #at:) ]
]
Composite subclass: Basket [
  | label |
  <slot: #store is: #Store>
  <slot: #walk is: #Walk>
  <resolve: #size with: #store>
  <resolve: #describe with: #walk>
  <alias: #storeDescription for: #describe from: #store>
  <category: 'Tests-Composites'>
  Basket class >> labelled: s [ ^self new setLabel: s ]
  setLabel: s [ label := s ]
  label [ ^label ]
  total [ ^walk inject: 0 into: [:a :b | a + b] ]
  fill: n [ 1 to: n do: [:i | store add: i] ]
]
Eval [
  | b try |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  b := (Basket labelled: 'fruits') fill: 4; yourself.
  {b label. b size. b total. b describe. b storeDescription} printNl.
  {Basket isComposite. Basket superclass name. Basket category. Basket layout slotNames} printNl.
  (Basket layout exports keys asArray sort: [:p :q | p <= q]) printNl.
  '--- outils' displayNl.
  Basket definitionString displayString displayNl.
  {#size. #storeDescription. #add:. #'add:@store'. #'describe@walk'. #initializeComponents. #total. #label} do: [:sel |
    {sel. Basket compositeProvenanceOf: sel} printNl].
  {Object compositeProvenanceOf: #printString. Object compositeDefinitionString. Basket class definitionString = Basket definitionString} printNl.
  {(LiveEnvironment default classNamed: 'Basket') compositeDefinition = Basket definitionString. (LiveEnvironment default classNamed: 'Basket') compositeProvenanceOf: #at:. (LiveEnvironment default classNamed: 'Object') compositeDefinition} printNl.
  '--- fileOut relu' displayNl.
  Basket fileOutString displayNl.
  (Composite defineFromSource: Basket fileOutString) printNl.
  b := (Basket labelled: 'x') fill: 2; yourself.
  {b total. b storeDescription. Basket layout slotNames} printNl.
  '--- erreurs' displayNl.
  (Composite defineFromSource: 'Composite subclass: Bad [ <slot: #s is: #NoSuchThing> ]') printNl.
  (Composite defineFromSource: 'Composite subclass: Bad [ <slot: #s is: #Store> <frob: #x> ]') printNl.
  (Composite defineFromSource: 'Composite subclass: Bad [ <slot: #s is: #Store> X := 3. ]') printNl.
  (Composite defineFromSource: 'Composite subclass: Bad [ <slot: #s is: #Store> <slot: #w is: #Walk> ]') printNl.
  (Composite defineFromSource: 'Composite subclass: Bad [ <slot: #s is: ''Store''> ]') printNl.
  (Composite defineFromSource: 'Composite subclass: Bad [ <slot: #s is: #Store> peek [ ^items ] ]') printNl.
  (Smalltalk includesKey: #Bad) printNl.
  (try value: [Composite subclass: #Bad]) displayNl.
  '--- rechargement = remontage' displayNl.
  (Composite defineFromSource: 'Composite subclass: Basket [
  | label |
  <slot: #store is: #Store>
  label [ ^label , ''!'' ]
]') printNl.
  {b label. b size. b respondsTo: #total. b describe} printNl
]
