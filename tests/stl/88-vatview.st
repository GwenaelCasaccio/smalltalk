"Vats légers, étape 4a : vue = spécification de link. Le code d'un vat léger (evaluate:) ne nomme
 que ce que sa vue lui donne : partagé (la globale de l'hôte, en lecture seule), privé, valeur passée
 par la frontière, référence lointaine ; un nom absent est une erreur de link, avant toute exécution."
Object subclass: VvLogger [
  | lines |
  add: s [ lines isNil ifTrue: [lines := OrderedCollection new]. lines add: s. ^lines size ]
  lines [ ^lines ]
]
Eval [
  | try v vat logger s b r1 r2 same |
  try := [:blk | [blk value. #ok] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- vue standard' displayNl.
  vat := Vat light: 'std'.
  (vat evaluate: '(OrderedCollection new add: 3; add: 4; yourself) inject: 0 into: [:a :x | a + x]') wait printNl.
  (vat evaluate: '| t | t := 3. t + 1') wait printNl.
  {vat view printString. vat view modeOf: #Array. vat view modeOf: #Smalltalk. vat view isLinked} printNl.
  (try value: [vat evaluate: 'Smalltalk at: #VvFoo put: 3']) displayNl.
  (try value: [vat evaluate: 'Transcript showCr: ''non''']) displayNl.
  (try value: [vat evaluate: 'vvx := 3']) displayNl.
  (Smalltalk includesKey: #vvx) printNl.
  (try value: [vat evaluate: 'Object := nil']) displayNl.
  (try value: [vat evaluate: '[:e | OrderedCollection := e] value: 3']) displayNl.
  (Object == (Smalltalk at: #Object)) printNl.
  '--- rien n''est exécuté quand le link échoue' displayNl.
  logger := VvLogger new.
  v := VatView standard.
  v far: logger as: #Logger.
  v define: #count.
  v at: #limit put: 10.
  s := 'abc' copy.
  v at: #text put: s.
  vat := Vat light: 'calc' view: v.
  (try value: [vat evaluate: 'Logger add: ''avant''. Missing foo']) displayNl.
  vat waitIdle. Vat local waitIdle.
  logger lines printNl.
  '--- référence lointaine' displayNl.
  (vat evaluate: 'Logger add: ''un''') wait printNl.
  ((vat evaluate: 'Logger') wait == logger) printNl.
  logger lines printNl.
  '--- liaisons privées' displayNl.
  (vat evaluate: 'count := (count ifNil: [0]) + 1') wait printNl.
  (vat evaluate: 'count := count + 1') wait printNl.
  (Smalltalk includesKey: #count) printNl.
  (vat evaluate: '#(1 2 3) collect: [:e | e + limit]') wait printNl.
  (vat evaluate: 'text at: 1 put: $z. text') wait printNl.
  s printNl.
  {v modeOf: #Logger. v modeOf: #count. v modeOf: #limit. v modeOf: #Array. v modeOf: #Nope} printNl.
  '--- vue liée une fois' displayNl.
  (try value: [v share: #Smalltalk]) displayNl.
  (try value: [vat view: VatView new]) displayNl.
  (try value: [Vat local view: VatView new]) displayNl.
  (try value: [Vat local evaluate: '1']) displayNl.
  (try value: [Vat light: 'x' view: (VatView new share: #VvNoSuchGlobal; yourself)]) displayNl.
  (try value: [v define: 3]) displayNl.
  '--- hide' displayNl.
  vat := Vat light: 'h' view: (VatView standard hide: #OrderedCollection; yourself).
  (try value: [vat evaluate: 'OrderedCollection new']) displayNl.
  (vat evaluate: 'Array new: 2') wait printNl.
  '--- vue vide' displayNl.
  vat := Vat light: 'vide' view: VatView new.
  (vat evaluate: '3 + 4 * 2') wait printNl.
  (vat evaluate: '{1. #a. $c. ''s''. nil}') wait printNl.
  (try value: [vat evaluate: 'Object new']) displayNl.
  '--- primitive' displayNl.
  (try value: [Compiler primCompile: '1' for: nil view: #(1 2)]) displayNl.
  (try value: [Compiler primCompile: '1' for: nil view: {3 -> 4}]) displayNl.
  (try value: [Compiler primCompile: '1' for: nil view: nil]) displayNl.
  '--- les deux compilateurs' displayNl.
  b := v bindings.
  same := nil.
  same := [:x :y | (x isKindOf: CompiledMethod)
    ifTrue: [(y isKindOf: CompiledMethod) and: [(x instVarAt: 5) = (y instVarAt: 5)
      and: [(x instVarAt: 4) size = (y instVarAt: 4) size
      and: [(1 to: (x instVarAt: 4) size) allSatisfy: [:i | same value: ((x instVarAt: 4) at: i) value: ((y instVarAt: 4) at: i)]]]]]
    ifFalse: [x = y]].
  #('count := Logger. {limit. text. OrderedCollection new}' '[:e | count := e + limit] value: 2'
    'Missing' 'Array := 3' 'count := Missing' '| t | t := Nope') do: [:src1 |
    r1 := Compiler primCompile: src1 for: nil view: b.
    r2 := StCompiler compileDoIt: src1 in: UndefinedObject view: b.
    r2 isCompileError ifTrue: [r2 := {r2 line. r2 messageText}].
    (r1 isKindOf: CompiledMethod)
      ifTrue: [(same value: r1 value: r2) printNl]
      ifFalse: [{r1 = r2. r1} printNl]].
  vat stop.
  '--- appartenance : le champ vat du processus' displayNl.
  vat := Vat light: 'own'.
  ((vat run: [Processor activeProcess vat == vat]) wait) printNl.
  "attente du processus par le drapeau qu'il pose (un seul yield dépend du rythme)"
  ((vat run: [| p r n | r := nil. n := 0. p := [r := Vat current] newProcess. p resume.
      [r isNil and: [n < 1000]] whileTrue: [Processor yield. n := n + 1]. {p vat == vat. r == vat}]) wait) printNl.
  ((vat run: [[Processor activeProcess instVarAt: 12 put: nil. #ecrit] on: Error do: [:e | e class name]]) wait) printNl.
  ((vat run: [[Processor activeProcess primSetVat: nil. #pose] on: Error do: [:e | #refuse]]) wait) printNl.
  ((vat run: [[[nil] newProcess primSetVat: nil. #pose] on: Error do: [:e | #refuse]]) wait) printNl.
  ((vat run: [Processor activeProcess environment removeKey: #vat ifAbsent: [nil]. Vat current == vat]) wait) printNl.
  ((vat run: [[Vat light run: [1]. #cree] on: VatError do: [:e | e messageText]]) wait) printNl.
  {Processor activeProcess vat. Vat current == Vat local. Vat local process vat} printNl.
  (try value: [Processor activeProcess primSetVat: vat]) displayNl.
  (([nil] newProcess primSetVat: vat; vat) == vat) printNl.
  (try value: [[nil] newProcess primSetVat: 3]) displayNl.
  vat stop
]
