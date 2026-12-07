"Classes par composition, étape 1 : composants (état privé), composite aplati en classe ordinaire,
 méthodes des composants recompilées avec la portée de leur composant (seuls leurs champs visibles),
 sélecteurs privés sel@emplacement, conflits, remontage avec changement de forme par nom."
Component subclass: Counter [
  | count |
  increment [ count := self current + 1 ]
  current [ ^count ifNil: [0] ]
  reset [ count := 0 ]
]
Component subclass: Log [
  | items count |
  note: aString [ items isNil ifTrue: [items := OrderedCollection new]. items add: aString. count := items size ]
  entries [ ^items ifNil: [#()] ifNotNil: [:i | i asArray] ]
  noted [ ^count ifNil: [0] ]
]
Component subclass: Other [
  | x |
  current [ ^#other ]
]
Object subclass: NotAComponent [ ]
Eval [
  | try t t2 cls |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- composants' displayNl.
  {Counter isComponentClass. Component isComponentClass. NotAComponent respondsTo: #isComponentClass} printNl.
  Counter fieldNames printNl.
  Log provides printNl.
  (try value: [Counter new]) displayNl.
  '--- aplatissement' displayNl.
  cls := Composite named: #Tally fields: #(label) components: {#counter -> Counter. #log -> Log}.
  {cls name. cls superclass name. cls isComposite. Smalltalk includesKey: #Tally} printNl.
  cls allInstVarNames printNl.
  cls selectors printNl.
  ((cls >> #increment) methodClass == cls) printNl.
  (cls layout originOf: #'note:@log') printNl.
  (cls layout originOf: #noted) printNl.
  t := cls new.
  t increment; increment; note: 'a'; note: 'b'; note: 'c'.
  {t current. t noted. t entries} printNl.
  "chaque composant a son propre champ count"
  {t instVarNamed: 'counter.count'. t instVarNamed: 'log.count'} printNl.
  (t perform: #'current@counter') printNl.
  '--- méthodes du composite : seulement ses champs' displayNl.
  cls compile: 'label: s [ label := s ]'.
  cls compile: 'label [ ^label ]'.
  t label: 'tally'.
  t label printNl.
  (try value: [cls compile: 'peek [ ^items ]']) displayNl.
  (try value: [cls compile: 'peek [ ^count ]']) displayNl.
  (cls includesSelector: #peek) printNl.
  '--- refus' displayNl.
  (try value: [Composite named: #Bad components: {#a -> Counter. #b -> Other}]) displayNl.
  (try value: [Composite named: #Bad components: {#a -> NotAComponent}]) displayNl.
  (try value: [Composite named: #Bad components: #()]) displayNl.
  (try value: [Composite named: #Bad fields: #(a) components: {#a -> Counter}]) displayNl.
  (try value: [Composite named: #NotAComponent components: {#a -> Counter}]) displayNl.
  (try value: [cls named: #Sub components: {#a -> Counter}]) displayNl.
  (Smalltalk includesKey: #Bad) printNl.
  '--- portées refusées (prim 143 et repli Smalltalk : mêmes règles)' displayNl.
  {#(1 2). {nil. nil. nil}. {#(a b). nil. nil. nil}. {nil. #(a). nil. nil}. {nil. {''. nil}. nil. nil}.
   {nil. nil. 'sel'. nil}. {nil. nil. nil. 3}. {Array new: 4. nil. nil. nil}}
    do: [:sc | (try value: [Counter primCompile: 'zz [ ^1 ]' scope: sc mirror: StructureMirror system]) displayNl].
  (Counter primCompile: 'zz [ ^count ]' scope: {{nil}. nil. #zz2. false} mirror: StructureMirror system) printNl.
  (Counter primCompile: 'zz [ ^count ]' scope: {{#count}. nil. #zz2. false} mirror: StructureMirror system) selector printNl.
  {Counter includesSelector: #zz. Counter includesSelector: #zz2} printNl.
  Counter removeSelector: #zz2.
  '--- remontage : changement de forme par nom' displayNl.
  t2 := cls new.
  t2 increment.
  Composite named: #Tally fields: #(label) components: {#counter -> Counter}.
  cls allInstVarNames printNl.
  cls selectors printNl.
  {t current. t2 current. t label. t respondsTo: #noted} printNl.
  t increment.
  t current printNl.
  Composite named: #Tally fields: #(label extra) components: {#log -> Log. #counter -> Counter}.
  cls allInstVarNames printNl.
  {t current. t noted. t label. t entries} printNl.
  t note: 'd'.
  {t noted. t entries} printNl.
]
