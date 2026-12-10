"Vats légers, étape 4b : table de symboles par vat. Un vat n'envoie que les sélecteurs que sa vue lui
 donne (allow:, VatView standard) : un autre sélecteur, et tout symbole qu'il fabrique (asSymbol), y
 est un symbole privé — même texte, autre objet — que rien du système ne comprend."
Eval [
  | try vat r syms b r1 r2 same small |
  try := [:blk | [blk value. #ok] on: Error do: [:e | e class name , ' : ' , e messageText]].
  r := [:p | [p wait] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- vue standard' displayNl.
  vat := Vat light: 'std'.
  (r value: (vat evaluate: '#(3 1 2) asSortedCollection asArray')) printNl.
  (r value: (vat evaluate: '3 perform: #factorial')) printNl.
  (r value: (vat evaluate: '3 perform: ''printString:'' asSymbol with: 2')) printNl.
  ((r value: (vat evaluate: '#size')) == #size) printNl.
  "un symbole privé rendu à l'hôte y est traduit par son nom (étape 4d)"
  ((r value: (vat evaluate: '#subclass:')) == #subclass:) printNl.
  (r value: (vat evaluate: '#subclass:')) printNl.
  ((r value: (vat evaluate: '''subclass:'' asSymbol == #subclass:'))) printNl.
  (r value: (vat evaluate: 'Object subclass: #VsEvil')) displayNl.
  (r value: (vat evaluate: 'Object perform: #subclass: with: #VsEvil')) displayNl.
  (r value: (vat evaluate: 'Object perform: ''subclass:'' asSymbol with: #VsEvil')) displayNl.
  (r value: (vat evaluate: 'OrderedCollection new instVarAt: 1')) displayNl.
  (r value: (vat evaluate: '3 class compile: ''x [ ^1 ]''')) displayNl.
  (Smalltalk includesKey: #VsEvil) printNl.
  ('subclass:' asSymbol == #subclass:) printNl.
  '--- un processus du vat interne dans sa table, même pour du code de l''hôte' displayNl.
  (r value: (vat run: ['subclass:' asSymbol == #subclass:])) printNl.
  (r value: (vat run: ['size' asSymbol == #size])) printNl.
  (r value: (vat run: [| p v | p := [v := 'collect:' asSymbol] newProcess. p resume. [v isNil] whileTrue: [Processor yield]. v == #collect:])) printNl.
  (r value: (vat run: [('zz' , 'top') asSymbol == ('zz' , 'top') asSymbol])) printNl.
  '--- la table' displayNl.
  syms := vat symbols.
  {syms class. syms isImported: #size. syms isImported: #subclass:. syms imports size = (VatView baseSelectors , VatView standardSelectors) asSet size} printNl.
  (syms privates collect: [:s | s asString]) asSortedCollection asArray printNl.
  ((syms privates detect: [:s | s asString = 'subclass:']) == (syms intern: 'subclass:')) printNl.
  ((syms intern: 'size') == #size) printNl.
  '--- vue minimale' displayNl.
  small := Vat light: 'min' view: (VatView new allow: #factorial; yourself).
  (r value: (small evaluate: '5 factorial + 1')) printNl.
  (r value: (small evaluate: '5 printString')) displayNl.
  (r value: (small evaluate: '[:x | x] value: 3')) displayNl.
  (small symbols imports includes: #factorial) printNl.
  '--- infalsifiable' displayNl.
  (try value: [VatSymbols basicNew]) displayNl.
  (try value: [VatSymbols new]) displayNl.
  (try value: [syms instVarAt: 1 put: #()]) displayNl.
  (syms shallowCopy == syms) printNl.
  (try value: [vat instVarAt: 1 put: nil]) displayNl.
  (try value: [vat primSetSymbols: (VatSymbols imports: #())]) displayNl.
  (try value: [VatSymbols imports: {'abc'}]) displayNl.
  (try value: [VatSymbols imports: {syms intern: 'subclass:'}]) displayNl.
  (VatSymbols imports: #(#b #a #b #c)) imports printNl.
  (try value: [VatSymbols subclass: #VsFake]) displayNl.
  (try value: [VatSymbols instanceVariableNames: 'imports privates count x']) displayNl.
  (try value: [Vat instanceVariableNames: 'symbols queue process turns running errorHandler props name exports dead brokenWatchers view x']) displayNl.
  '--- liste standard relue : chaque sélecteur est compris par une classe partagée' displayNl.
  (VatView standardSelectors reject: [:sel | VatView standardNames anySatisfy: [:n |
    ((Smalltalk at: n) canUnderstand: sel) or: [(Smalltalk at: n) class canUnderstand: sel]]]) printNl.
  '--- les deux compilateurs' displayNl.
  b := vat view bindings.
  same := nil.
  same := [:x :y | (x isKindOf: CompiledMethod)
    ifTrue: [(y isKindOf: CompiledMethod) and: [(x instVarAt: 5) = (y instVarAt: 5)
      and: [(x instVarAt: 4) size = (y instVarAt: 4) size
      and: [(1 to: (x instVarAt: 4) size) allSatisfy: [:i | same value: ((x instVarAt: 4) at: i) value: ((y instVarAt: 4) at: i)]]]]]
    ifFalse: [x = y]].
  #('Object subclass: #Foo' '#(a #b: c:d: 3) collect: [:e | e frob]' 'x := 3' '#(1 2) inject: 0 into: [:a :e | a + e zork]'
    '3 + 4; zork; yourself') do: [:src |
    r1 := Compiler primCompile: src for: nil view: b symbols: syms.
    r2 := StCompiler compileDoIt: src in: UndefinedObject view: b symbols: syms.
    r2 isCompileError ifTrue: [r2 := {r2 line. r2 messageText}].
    (same value: r1 value: r2) printNl].
  (try value: [Compiler primCompile: '1' for: nil view: b symbols: 3]) displayNl.
  vat stop. small stop
]
