"Smalltalk système, types machine et effets (épique #299, étape 2, #302 ; docs/smalltalk-systeme.md) :
 SysTypeChecker vérifie un SysProgram analysé. Strict, sans any : un argument ou une globale sans type
 déclaré est un Word, un temporaire non déclaré prend le type de ce qu'il reçoit. Il remplace pour le
 code du Smalltalk système le lint des points sûrs du Lisp (src/lang/lint/safepoints.rs) :
 - effet « peut collecter » : <safepoint>, propagé par les appels, appels au Lisp compris (faits du
   lint, SysLispFacts), et par les appels indirects sauf <indirectSafe> ; <noCollect> l'arrête ;
 - un objet (Oop) gardé dans un local, ou sur la pile de la VM, à travers un appel qui peut collecter ;
 - une globale qui reçoit un objet doit être une racine ou transitoire ; une transitoire relue après
   un point sûr ;
 - un objet écrit en mémoire hors d'une fonction <barrier> ;
 - conversions explicites (as:), largeur d'un accès par un pointeur typé, types des appels et des retours."

"un problème : fonction, position, message"
Object subclass: SysTypeProblem [
  | function line column message |
  SysTypeProblem class >> function: f line: l column: c message: aString [ ^self new setFunction: f line: l column: c message: aString ]
  setFunction: f line: l column: c message: aString [ function := f. line := l. column := c. message := aString ]
  function [ ^function ]
  line [ ^line ]
  column [ ^column ]
  message [ ^message ]
  description [ ^line printString , ':' , column printString , ': ' , message ]
  printOn: aStream [ aStream nextPutAll: self description ]
]

Object subclass: SysTypeChecker [
  | program problems seen collects function state collectCount staleAllowed lispCollects lispOop lispStale lispRoots lispTransients |
  SysTypeChecker class >> check: aProgram [ ^self new check: aProgram ]
  "analyse puis vérification d'un source : les problèmes, triés par position"
  SysTypeChecker class >> problemsOf: aString [ ^self check: (SysAnalyzer analyze: aString) ]

  check: aProgram [
    program := aProgram.
    problems := OrderedCollection new. seen := Set new.
    lispCollects := Set withAll: SysLispFacts collects.
    lispOop := Set withAll: SysLispFacts oopResults.
    lispStale := Set withAll: SysLispFacts staleOk.
    lispRoots := Set withAll: SysLispFacts roots.
    lispTransients := Set withAll: SysLispFacts transients.
    program ownModules do: [:m | self checkModule: m].
    self computeCollects.
    program ownModules do: [:m | m functions do: [:f |
      ((f hasPragma: #safepoint) or: [f isConstant or: [f isExpand]]) ifFalse: [self checkFunction: f]]].
    ^(problems asSortedCollection: [:a :b | a line < b line or: [a line = b line and: [a column <= b column]]]) asArray
  ]
  "la fonction peut-elle collecter ? (après check:)"
  collects: aFunction [ ^collects includes: aFunction ]

  problem: aString at: node [
    | pos key |
    pos := program positionOf: node.
    key := pos first printString , ':' , (pos at: 2) printString , ':' , aString.
    (seen includes: key) ifTrue: [^self].
    seen add: key.
    problems add: (SysTypeProblem function: function line: pos first column: (pos at: 2) message: aString)
  ]

  "--- modules : globales objets racines ou transitoires"
  checkModule: m [
    m typePragmas do: [:p | | g |
      g := p arguments first.
      ((m typeOfGlobal: g) isOop and: [((m roots includes: g) or: [m transients includes: g]) not])
        ifTrue: [self problem: 'la globale ' , g , ' garde un objet : la déclarer racine ou transitoire' at: p]]
  ]
  isTransient: g in: m [ ^(m transients includes: g) and: [(m typeOfGlobal: g) isOop] ]

  "--- effet « peut collecter » : point fixe sur les appels"
  computeCollects [
    | changed |
    collects := Set new.
    program functions do: [:f | (f hasPragma: #safepoint) ifTrue: [collects add: f]].
    [changed := false.
     program functions do: [:f |
       ((collects includes: f) or: [f hasPragma: #noCollect]) ifFalse: [
         (self tree: f tree collectsIn: f) ifTrue: [collects add: f. changed := true]]].
     changed] whileTrue
  ]
  tree: t collectsIn: f [
    t isArray ifFalse: [^false].
    (t notEmpty and: [t first == #send and: [(self callee: t collectsIn: f) notNil]]) ifTrue: [^true].
    ^t anySatisfy: [:e | self tree: e collectsIn: f]
  ]
  "ce qui fait collecter cet envoi (un nom), ou nil"
  callee: t collectsIn: f [
    | sel rcv g |
    sel := t at: 2. rcv := t at: 3.
    (rcv first == #module or: [rcv first == #self]) ifTrue: [
      g := self functionCalledBy: t in: f module.
      ^(g notNil and: [collects includes: g]) ifTrue: [g printString] ifFalse: [nil]].
    (rcv first == #builtin and: [(rcv at: 2) == #Lisp and: [(sel startsWith: 'call:') and: [lispCollects includes: ((t at: 4) first at: 2)]]])
      ifTrue: [^(t at: 4) first at: 2].
    ((#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: sel) and: [rcv first == #local])
      ifTrue: [^(f hasPragma: #indirectSafe) ifTrue: [nil] ifFalse: ['appel indirect']].
    ^nil
  ]
  functionCalledBy: t in: m [
    | rcv owner |
    rcv := t at: 3.
    owner := rcv first == #self ifTrue: [m] ifFalse: [program moduleNamed: (rcv at: 2)].
    ^owner functionAt: (t at: 2)
  ]

  "--- état d'une fonction : clé (local, 'g:globale', 'l:globale Lisp') -> {type. nil ou {ligne. cause}}"
  copyState: s [ | c | s isNil ifTrue: [^nil]. c := Dictionary new. s keysAndValuesDo: [:k :v | c at: k put: v]. ^c ]
  join: a with: b [
    | r |
    a isNil ifTrue: [^self copyState: b].
    b isNil ifTrue: [^self copyState: a].
    r := Dictionary new.
    a keysAndValuesDo: [:k :v | | w |
      w := b at: k ifAbsent: [v].
      r at: k put: {(self isDeclared: k) ifTrue: [v first] ifFalse: [v first join: w first]. (v at: 2) ifNil: [w at: 2]}].
    b keysAndValuesDo: [:k :w | (r includesKey: k) ifFalse: [r at: k put: w]].
    ^r
  ]
  same: a as: b [
    (a isNil or: [b isNil]) ifTrue: [^a isNil and: [b isNil]].
    a size = b size ifFalse: [^false].
    a keysAndValuesDo: [:k :v | | w |
      w := b at: k ifAbsent: [^false].
      (v first = w first and: [(v at: 2) isNil = (w at: 2) isNil]) ifFalse: [^false]].
    ^true
  ]
  isDeclared: k [
    k isSymbol ifFalse: [^true].
    ^(function variableTypes includesKey: k) or: [function argumentNames includes: k]
  ]
  declaredTypeOf: k [
    (function variableTypes includesKey: k) ifTrue: [^function variableTypes at: k].
    (function argumentNames includes: k) ifTrue: [^function typeOfArgument: k].
    ^nil
  ]
  "un appel qui peut collecter : tout objet gardé devient périmé"
  collectAt: node because: aString [
    | line |
    state isNil ifTrue: [^self].
    collectCount := collectCount + 1.
    line := (program positionOf: node) first.
    state keys do: [:k | | e |
      e := state at: k.
      ((e first isOop or: [e first isMixed]) and: [(e at: 2) isNil]) ifTrue: [state at: k put: {e first. {line. aString}}]]
  ]

  checkFunction: f [
    function := f. collectCount := 0. staleAllowed := false.
    state := Dictionary new.
    f argumentNames doWithIndex: [:a :k | state at: a put: {f argumentTypes at: k. nil}].
    f temporaryNames do: [:t | state at: t put: {(f variableTypes at: t ifAbsent: [SysType word]). nil}].
    f module globals keysDo: [:g | (self isTransient: g in: f module) ifTrue: [state at: 'g:' , g put: {SysType oop. nil}]].
    lispTransients do: [:g | state at: 'l:' , g put: {SysType oop. nil}].
    (f tree at: 2) do: [:s | state notNil ifTrue: [self typeOf: s]]
  ]

  "--- types des expressions"
  typeOf: t [
    | tag |
    tag := t first.
    tag == #local ifTrue: [^self readLocal: t].
    tag == #global ifTrue: [^self readGlobal: t].
    tag == #lit ifTrue: [^self typeOfLiteral: (t at: 2)].
    tag == #assign ifTrue: [^self assign: t].
    tag == #return ifTrue: [^self return: t].
    tag == #send ifTrue: [^self send: t].
    ^SysType word
  ]
  typeOfLiteral: v [
    v isSymbol ifTrue: [^SysType fn].
    v isString ifTrue: [^SysType ptr: (SysType named: #UInt8)].
    ^SysType word
  ]
  readLocal: t [
    | k e |
    k := t at: 2.
    e := state at: k ifAbsent: [^SysType word].
    ((e at: 2) notNil and: [staleAllowed not]) ifTrue: [
      self problem: 'l''objet ' , k , ' est gardé à travers un point sûr (ligne ' , ((e at: 2) first printString) , ' : ' , ((e at: 2) at: 2) , ')' at: t last].
    e first isMixed ifTrue: [
      self problem: k , ' est un objet ou un mot selon le chemin : déclarer son type' at: t last.
      ^SysType word].
    ^e first
  ]
  readGlobal: t [
    | g e |
    g := t at: 2.
    e := state at: 'g:' , g ifAbsent: [nil].
    (e notNil and: [(e at: 2) notNil]) ifTrue: [
      self problem: 'la globale transitoire ' , g , ' est relue après un point sûr (ligne ' , ((e at: 2) first printString) , ' : ' , ((e at: 2) at: 2) , ')' at: t last].
    ^function module typeOfGlobal: g
  ]
  assign: t [
    | target v k declared |
    target := t at: 2.
    v := self typeOf: (t at: 3).
    state isNil ifTrue: [^v].
    k := target at: 2.
    target first == #local ifTrue: [
      declared := self declaredTypeOf: k.
      declared isNil
        ifTrue: [state at: k put: {v. nil}]
        ifFalse: [
          (declared canReceive: v) ifFalse: [self problem: k , ' : ' , declared printString , ' ne reçoit pas ' , v printString at: t last].
          state at: k put: {declared. nil}].
      ^v].
    declared := function module typeOfGlobal: k.
    (declared canReceive: v) ifFalse: [self problem: 'la globale ' , k , ' : ' , declared printString , ' ne reçoit pas ' , v printString at: t last].
    (state includesKey: 'g:' , k) ifTrue: [state at: 'g:' , k put: {SysType oop. nil}].
    ^v
  ]
  return: t [
    | v |
    v := self typeOf: (t at: 2).
    state isNil ifTrue: [^v].
    (function returnType canReceive: v) ifFalse: [
      self problem: function printString , ' rend ' , v printString , ', déclaré ' , function returnType printString at: t last].
    state := nil.
    ^v
  ]
  "opérandes évalués dans l'ordre : un objet déjà sur la pile pendant qu'un opérande suivant collecte
   y devient périmé"
  operands: trees [
    | types oops |
    types := OrderedCollection new. oops := OrderedCollection new.
    trees do: [:x | | before ty |
      before := collectCount.
      ty := self typeOf: x.
      (collectCount > before and: [oops notEmpty]) ifTrue: [
        oops do: [:o | self problem: 'un objet attend sur la pile pendant un appel qui peut collecter' at: o last]].
      ty isOop ifTrue: [oops add: x].
      types add: ty].
    ^types asArray
  ]
  operands: trees staleOk: aBoolean [
    | old r |
    old := staleAllowed.
    staleAllowed := aBoolean.
    r := [self operands: trees] ensure: [staleAllowed := old].
    ^r
  ]

  send: t [
    | sel rcv args |
    sel := t at: 2. rcv := t at: 3. args := t at: 4.
    (self isControl: sel) ifTrue: [^self control: t].
    sel == #as: ifTrue: [self typeOf: rcv. ^SysType parse: (args first at: 2) in: program ifFail: [:m | SysType word]].
    (rcv first == #module or: [rcv first == #self]) ifTrue: [^self call: t].
    rcv first == #builtin ifTrue: [^self builtin: t].
    rcv first == #struct ifTrue: [^self struct: t].
    (#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: sel) ifTrue: [^self indirect: t].
    ^self operator: t
  ]
  call: t [
    | f types |
    f := self functionCalledBy: t in: function module.
    "fonction d'un module inclus (SysRtBase, étape 10e) : typée comme le Lisp call: qu'elle remplace"
    (program isIncluded: f module) ifTrue: [ | name |
      name := f lispName.
      self operands: (t at: 4) staleOk: (lispStale includes: name).
      (lispCollects includes: name) ifTrue: [self collectAt: t last because: name].
      ^(lispOop includes: name) ifTrue: [SysType oop] ifFalse: [SysType word]].
    types := self operands: (t at: 4) staleOk: (f hasPragma: #staleOk).
    types doWithIndex: [:ty :k |
      ((f argumentTypes at: k) canReceive: ty) ifFalse: [
        self problem: 'argument ' , k printString , ' de ' , f printString , ' : ' , (f argumentTypes at: k) printString , ' ne reçoit pas ' , ty printString at: ((t at: 4) at: k) last]].
    (collects includes: f) ifTrue: [self collectAt: t last because: f printString].
    ^f returnType
  ]
  indirect: t [
    | ft |
    ft := self typeOf: (t at: 3).
    (ft isFn or: [ft isInteger]) ifFalse: [self problem: 'appel indirect d''un ' , ft printString at: t last].
    self operands: (t at: 4).
    (function hasPragma: #indirectSafe) ifFalse: [self collectAt: t last because: 'appel indirect'].
    ^SysType word
  ]
  struct: t [
    | s sel field types |
    s := program structNamed: ((t at: 3) at: 2).
    sel := t at: 2.
    types := self operands: (t at: 4).
    (sel == #new or: [sel == #size]) ifTrue: [^sel == #new ifTrue: [SysType struct: s name] ifFalse: [SysType word]].
    field := (sel copyFrom: 1 to: (sel indexOf: $:) - 1) asSymbol.
    ((SysType struct: s name) canReceive: types first) ifFalse: [
      self problem: s name , ' ' , field , ' : ' , types first printString , ' n''est pas une ' , s name at: (t at: 4) first last].
    types size = 2 ifTrue: [
      ((s typeOfField: field) canReceive: (types at: 2)) ifFalse: [
        self problem: 'champ ' , field , ' : ' , (s typeOfField: field) printString , ' ne reçoit pas ' , (types at: 2) printString at: t last].
      ^SysType word].
    ^s typeOfField: field
  ]

  "--- opérations de la VM"
  builtin: t [
    | b sel |
    b := (t at: 3) at: 2. sel := t at: 2.
    b == #Memory ifTrue: [^self memory: t].
    b == #Lisp ifTrue: [^self lisp: t].
    self operands: (t at: 4).
    (b == #Sys and: [sel == #trap:]) ifTrue: [state := nil].
    ^SysType word
  ]
  "largeur et type des accès : at: (mot), u8At:…"
  accessType: sel [
    | w |
    (sel == #at: or: [sel == #at:put:]) ifTrue: [^SysType word].
    w := (sel copyFrom: 1 to: (sel indexOf: $A) - 1).
    ^SysType named: (((w first = $u) ifTrue: ['UInt'] ifFalse: ['Int']) , (w copyFrom: 2 to: w size)) asSymbol
  ]
  memory: t [
    | sel types acc addr |
    sel := t at: 2.
    types := self operands: (t at: 4).
    (sel == #at: or: [sel == #at:put: or: [(sel endsWith: 'At:') or: [sel endsWith: 'At:put:']]]) ifFalse: [^SysType word].
    acc := self accessType: sel.
    addr := types first.
    (addr isInteger or: [addr isAddress or: [addr isOop]]) ifFalse: [self problem: 'adresse : ' , addr printString at: (t at: 4) first last].
    (addr isPtr and: [addr target isInteger and: [addr target width ~= acc width]]) ifTrue: [
      self problem: 'accès ' , sel , ' par un ' , addr printString at: (t at: 4) first last].
    types size = 2 ifTrue: [
      ((types at: 2) isOop and: [(function hasPragma: #barrier) not]) ifTrue: [
        self problem: 'objet écrit en mémoire sans la barrière d''écriture' at: t last].
      ^SysType word].
    ^acc
  ]
  lisp: t [
    | sel name types |
    sel := t at: 2.
    name := (t at: 4) first at: 2.
    (sel startsWith: 'call:') ifTrue: [
      types := self operands: ((t at: 4) copyFrom: 2 to: (t at: 4) size) staleOk: (lispStale includes: name).
      (lispCollects includes: name) ifTrue: [self collectAt: t last because: name].
      ^(lispOop includes: name) ifTrue: [SysType oop] ifFalse: [SysType word]].
    "adresse d'une fonction du Lisp (gestionnaire d'interruption, table de fonctions)"
    sel == #addressOf: ifTrue: [^SysType fn].
    sel == #at: ifTrue: [| e |
      e := state at: 'l:' , name ifAbsent: [nil].
      (e notNil and: [(e at: 2) notNil]) ifTrue: [
        self problem: 'la globale transitoire ' , name , ' est relue après un point sûr (ligne ' , ((e at: 2) first printString) , ' : ' , ((e at: 2) at: 2) , ')' at: t last].
      ^((lispRoots includes: name) or: [lispTransients includes: name]) ifTrue: [SysType oop] ifFalse: [SysType word]].
    types := self operands: ((t at: 4) copyFrom: 2 to: (t at: 4) size).
    (types first isOop and: [((lispRoots includes: name) or: [lispTransients includes: name]) not]) ifTrue: [
      self problem: 'la globale Lisp ' , name , ' reçoit un objet : ni racine ni transitoire' at: t last].
    (state notNil and: [state includesKey: 'l:' , name]) ifTrue: [state at: 'l:' , name put: {SysType oop. nil}].
    ^SysType word
  ]

  "--- opérateurs"
  operator: t [
    | sel types a b |
    sel := t at: 2.
    types := self operands: {t at: 3} , (t at: 4).
    a := types first.
    types size = 1 ifTrue: [
      (sel == #negated and: [a isInteger not]) ifTrue: [self problem: 'negated sur un ' , a printString at: t last].
      ^sel == #negated ifTrue: [SysType word] ifFalse: [SysType bool]].
    b := types at: 2.
    (#(#< #<= #> #>= #= #~= #== #~~) includes: sel) ifTrue: [^SysType bool].
    (#(#bitAnd: #bitOr: #bitXor: #<< #>> #>>>) includes: sel) ifTrue: [^SysType word].
    sel == #+ ifTrue: [^self add: a to: b at: t].
    sel == #- ifTrue: [^self subtract: b from: a at: t].
    (a isInteger and: [b isInteger]) ifFalse: [self problem: sel , ' sur ' , a printString , ' et ' , b printString at: t last].
    ^SysType word
  ]
  add: a to: b at: t [
    (a isInteger and: [b isInteger]) ifTrue: [^SysType word].
    ((a isOop and: [b isInteger]) or: [a isInteger and: [b isOop]]) ifTrue: [^SysType oop].
    (a isPtr and: [b isInteger]) ifTrue: [^a].
    (a isInteger and: [b isPtr]) ifTrue: [^b].
    ((a isStruct and: [b isInteger]) or: [a isInteger and: [b isStruct]]) ifTrue: [^SysType word].
    self problem: '+ sur ' , a printString , ' et ' , b printString at: t last.
    ^SysType word
  ]
  subtract: b from: a at: t [
    (a isInteger and: [b isInteger]) ifTrue: [^SysType word].
    (a isOop and: [b isInteger]) ifTrue: [^SysType oop].
    (a isOop and: [b isOop]) ifTrue: [^SysType word].
    (a isPtr and: [b isInteger]) ifTrue: [^a].
    ((a isAddress or: [a isInteger]) and: [b isAddress or: [b isInteger]]) ifTrue: [^SysType word].
    self problem: '- sur ' , a printString , ' et ' , b printString at: t last.
    ^SysType word
  ]

  "--- contrôle (blocs inlinés)"
  isControl: sel [
    ^#(#ifTrue: #ifFalse: #ifTrue:ifFalse: #ifFalse:ifTrue: #and: #or: #whileTrue: #whileFalse: #whileTrue #whileFalse
       #timesRepeat: #to:do: #to:by:do: #caseOf: #caseOf:otherwise: #ifOverflow:) includes: sel
  ]
  "instructions d'un bloc ; son type est celui de la dernière"
  block: b [
    | ty |
    ty := SysType word.
    (b at: 3) do: [:s | state notNil ifTrue: [ty := self typeOf: s]].
    ^ty
  ]
  control: t [
    | sel rcv args s0 s1 t1 t2 |
    sel := t at: 2. rcv := t at: 3. args := t at: 4.
    (#(#ifTrue: #ifFalse: #and: #or:) includes: sel) ifTrue: [
      self typeOf: rcv.
      s0 := self copyState: state.
      self block: args first.
      state := self join: s0 with: state.
      ^(sel == #and: or: [sel == #or:]) ifTrue: [SysType bool] ifFalse: [SysType word]].
    (sel == #ifTrue:ifFalse: or: [sel == #ifFalse:ifTrue:]) ifTrue: [
      self typeOf: rcv.
      s0 := self copyState: state.
      t1 := self block: args first. s1 := state.
      state := self copyState: s0.
      t2 := self block: (args at: 2).
      s1 isNil ifTrue: [^t2].
      state isNil ifTrue: [state := s1. ^t1].
      state := self join: s1 with: state.
      ^t1 join: t2].
    sel == #ifOverflow: ifTrue: [
      t1 := self typeOf: rcv.
      s0 := self copyState: state.
      t2 := self block: args first.
      state := self join: s0 with: state.
      ^t1 join: t2].
    (sel == #caseOf: or: [sel == #caseOf:otherwise:]) ifTrue: [^self caseOf: t].
    ^self loop: t
  ]
  caseOf: t [
    | s0 out ty arms |
    self typeOf: (t at: 3).
    s0 := self copyState: state.
    out := nil. ty := nil.
    arms := ((t at: 4) first at: 2) collect: [:c | (c at: 4) first].
    (t at: 2) == #caseOf:otherwise: ifTrue: [arms := arms , {(t at: 4) at: 2}] ifFalse: [out := self copyState: s0].
    arms do: [:b | | r |
      state := self copyState: s0.
      r := self block: b.
      state notNil ifTrue: [ty := ty isNil ifTrue: [r] ifFalse: [ty join: r]].
      out := self join: out with: state].
    state := out.
    ^ty ifNil: [SysType word]
  ]
  "boucles : le corps est refait jusqu'à ce que l'état d'entrée ne change plus"
  loop: t [
    | sel rcv args entry next exit n |
    sel := t at: 2. rcv := t at: 3. args := t at: 4.
    (#(#timesRepeat: #to:do: #to:by:do:) includes: sel) ifTrue: [
      self typeOf: rcv.
      (args copyFrom: 1 to: args size - 1) do: [:a | self typeOf: a].
      args last first == #block ifTrue: [(args last at: 2) do: [:v | state at: v put: {SysType word. nil}]]].
    entry := self copyState: state.
    n := 0.
    [state := self copyState: entry.
     (#(#whileTrue: #whileFalse: #whileTrue #whileFalse) includes: sel) ifTrue: [
       self block: rcv.
       exit := self copyState: state].
     (#(#whileTrue: #whileFalse:) includes: sel) ifTrue: [state notNil ifTrue: [self block: args first]].
     (#(#timesRepeat: #to:do: #to:by:do:) includes: sel) ifTrue: [self block: args last].
     next := self join: entry with: state.
     n := n + 1.
     (self same: next as: entry) or: [n > 8]] whileFalse: [entry := next].
    state := (#(#whileTrue: #whileFalse: #whileTrue #whileFalse) includes: sel)
      ifTrue: [self join: exit with: nil]
      ifFalse: [next].
    ^SysType word
  ]
]

"requires: Array Dictionary Object OrderedCollection Set SysAnalyzer SysLispFacts SysType"
