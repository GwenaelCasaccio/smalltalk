"Compilateur en Smalltalk, étapes 4 et 5 : CompiledMethod produites par StCompiler (sans
 installation) : bytecodes, littéraux (blocs compris), pile, lignes, noms des cases, primitive,
 méthodes rapides ; erreurs (message et ligne) ; do-its ; vérification contre un modèle. Les
 attendus ont été relevés quand le compilateur du runtime servait d'oracle (ils étaient
 identiques ; retiré à l'étape 7f de #299) : CgCheck class>>same:in: écrit la méthode obtenue."
Object subclass: CgCell [
  | a b |
  a [ ^a ]
  a: x [ a := x ]
  b [ ^b ]
  yourselfQuick [ ^self ]
]

CgCell subclass: CgSub [
  | c |
  X := 10.
]

Object subclass: CgCheck [
  CgCheck class >> lit: a same: b [
    (a isKindOf: CompiledMethod) ifTrue: [^(b isKindOf: CompiledMethod) and: [(self method: a diff: b) isNil]].
    (a isString and: [a isSymbol not]) ifTrue: [^b isString and: [b isSymbol not and: [a = b]]].
    a class == Array ifTrue: [^b class == Array and: [a size = b size and: [(1 to: a size) allSatisfy: [:i | self lit: (a at: i) same: (b at: i)]]]].
    a class == ByteArray ifTrue: [^b class == ByteArray and: [a = b]].
    ^a == b
  ]
  "nil si les deux méthodes sont identiques, sinon la première différence"
  CgCheck class >> method: a diff: b [
    | fields x y |
    (a isKindOf: CompiledMethod) ifFalse: [^'pas une méthode : ' , a printString].
    (b isKindOf: CompiledMethod) ifFalse: [^'pas une méthode : ' , b printString].
    fields := #(1 2 3 5 6 7 8 9 10 11).
    1 to: fields size do: [:k | | i |
      i := fields at: k.
      x := a instVarAt: i. y := b instVarAt: i.
      x = y ifFalse: [^'champ ' , i printString , ' : ' , x printString , ' / ' , y printString]].
    (a instVarAt: 4) size = (b instVarAt: 4) size ifFalse: [^'nombre de littéraux'].
    1 to: (a instVarAt: 4) size do: [:i |
      (self lit: ((a instVarAt: 4) at: i) same: ((b instVarAt: 4) at: i)) ifFalse: [^'littéral ' , i printString]].
    ^nil
  ]
  "écrit la méthode obtenue pour ce source dans cette classe (ou l'erreur) ; vrai"
  CgCheck class >> same: src in: c [
    | s |
    s := StCompiler compile: src in: c install: false.
    Transcript showCr: (s isCompileError ifTrue: [{s line. s messageText} printString] ifFalse: [self describe: s]).
    ^true
  ]
  "champs d'une méthode, sans la source ni la classe : nombres, octets, lignes, noms, primitive,
   littéraux (blocs décrits de même)"
  CgCheck class >> describe: m [
    | w |
    w := WriteStream on: String new.
    w nextPutAll: (m instVarAt: 6) printString; space.
    #(1 2 3 8) do: [:i | w print: (m instVarAt: i); space].
    w print: (m instVarAt: 5) asArray; space; print: (m instVarAt: 10); space; print: (m instVarAt: 11).
    (m instVarAt: 4) do: [:x |
      w nextPutAll: ' | '.
      (x isKindOf: CompiledMethod) ifTrue: [w nextPutAll: '['; nextPutAll: (self describe: x); nextPutAll: ']'] ifFalse: [w print: x]].
    ^w contents
  ]
  CgCheck class >> error: src in: c [ | s | s := StCompiler compile: src in: c install: false. ^s isCompileError ifTrue: [{s line. s messageText}] ifFalse: [s selector] ]
]

Eval [
  | nl many srcs ok cell m r doits checks |
  nl := String with: (Character value: 10).
  "--- méthodes : formes, blocs, structures inlinées, littéraux, variables de classe, super"
  srcs := {'foo [ ]'. 'foo [ ^self ]'. 'foo [ ^a ]'. 'foo: x [ a := x ]'. 'foo: x [ a := x. ^self ]'. 'foo: x [ ^x ]'.
    'foo: x bar: y [ | t u | t := x + y * 2. u := t - 1. ^{t. u. x == y. x ~= y. t >= u} ]'.
    'foo [ ^#(1 -2 $a #b c: #(d) #[1 2] nil true ''s'') , #(1) ]'.
    'foo [ ^''un'' , ''un'' , #s , #s ]'.
    'foo: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. n to: 1 by: -2 do: [:j | s := s - j]. ^s ]'.
    'foo: n [ | i | i := 0. [i < n] whileTrue: [i := i + 1]. [i = 0] whileFalse: [i := i - 1]. [i := i + 1. i < 3] whileTrue. [i > 0] whileFalse. ^i ]'.
    'foo: x [ ^x ifTrue: [1] ifFalse: [2] ]'. 'foo: x [ ^(x ifTrue: [1]) , (x ifFalse: [2]) , (x ifFalse: [3] ifTrue: [4]) ]'.
    'foo: x [ ^(x and: [a]) or: [b] ]'. 'foo [ [a := a + 1. a > 3 ifTrue: [^a]] repeat ]'.
    'foo: x [ ^[:y | | z | z := y + x. [:w | w + z + a] value: z] value: 3 ]'.
    'foo [ ^a foo; bar: 1; + 2; yourself ]'. 'foo [ ^super foo; bar ]'. 'foo [ ^super printString , self class name ]'.
    'foo [ ^X + 1 ]'. 'foo [ X := X + 1. ^Smalltalk ]'. 'foo [ ^Transcript ==> showCr: ''x'' ]'.
    'foo [ <primitive: 60> ^nil ]'. 'foo [ ^x ifTrue: [] ]'. 'foo [ ^1 to: 3 do: [:i | i] ]'. 'foo [ ^1 to: 5 by: 0 do: [:i | i] ]'.
    'foo: x [ ^x to: 3 do: 7 ]'. 'foo [ | a | ^[:a | a] value: 1 ]'.
    'foo: c [ c do: [:e | e > 2 ifTrue: [^e]]. ^nil ]'. 'foo [ ^[:x | [:y | x > y ifTrue: [^x]. y]] ]'.
    'foo [ #(1) do: [:e | ^e] ]'.
    'foo', nl, '  ^1 +', nl, '    2;', nl, '    + 3', nl}.
  ok := srcs allSatisfy: [:s | (CgCheck same: s in: CgSub) ifFalse: [Transcript showCr: 'DIFFÉRENCE : ' , s]. true].
  (srcs allSatisfy: [:s | CgCheck same: s in: CgSub]) printNl.
  (srcs allSatisfy: [:s | CgCheck same: s in: CgSub class]) printNl.
  "--- erreurs : mêmes messages, mêmes lignes"
  many := WriteStream on: String new.
  many nextPutAll: 'foo [ ^{'. 1 to: 300 do: [:i | many print: i * 1000; nextPutAll: '. ']. many nextPutAll: '} ]'.
  srcs := {'foo [ ^zork ]'. 'foo [ self := 1 ]'. 'foo [ ^super ]'. 'foo [ ^[:x | ^x] ]'. 'foo [ nil := 3 ]'.
    'foo [', nl, '  | t |', nl, '  t := 1.', nl, '  ^t + qux', nl, ']'. many contents. 'foo [ ^#(1 2'. 'foo: [ ]'.
    'foo [ ^Undeclared1 ]'}.
  (srcs allSatisfy: [:s | CgCheck same: s in: CgSub]) printNl.
  srcs do: [:s | (CgCheck error: s in: CgSub) printNl].
  "--- exécution des méthodes compilées par StCompiler"
  #('sum: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]'
    'fact: n [ ^n <= 1 ifTrue: [1] ifFalse: [n * (self fact: n - 1)] ]'
    'twice: aBlock [ ^{aBlock value: 1. aBlock value: 2} ]'
    'adder: x [ ^[:y | x + y + X] ]'
    'cascade [ ^OrderedCollection new add: 1; add: 2; yourself ]'
    'setA: v [ a := v ]'
    'printOn: aStream [ super printOn: aStream. aStream nextPutAll: ''!'' ]') do: [:s |
    (StCompiler compile: s in: CgSub) isCompileError ifTrue: [Transcript showCr: 'ERREUR ' , s]].
  cell := CgSub new.
  {cell sum: 100. cell fact: 20. cell twice: [:x | x * 10]. (cell adder: 5) value: 1. cell cascade asArray. cell printString} printNl.
  cell setA: 7.
  {cell a. (CgSub compiledMethodAt: #setA:) primitive. (CgSub compiledMethodAt: #sum:) primitive} printNl.
  "méthodes rapides"
  #('q1 [ ]' 'q2 [ ^self ]' 'q3 [ ^b ]' 'q4: v [ b := v ]' 'q5 [ ^1 ]' 'q6 [ ^nil ]' 'q7: x [ ^false ]' 'q8 [ ^#s ]' 'q9 [ ^CgSub ]' 'q10 [ ^1 + 2 ]') do: [:s |
    m := StCompiler compile: s in: CgSub install: false.
    Transcript showCr: s , ' -> ' , m primitive printString].
  "--- do-its : comme Compiler class>>primCompile:for: (prim 140)"
  doits := {'| t | t := 3. t + 4'. '^1'. ''. 'a := 5. b'. 'cgDoItGlobal := 3. cgDoItGlobal + 1'. 'self foo: [:x | x]'. '1 +'. '[:x | ^x]'}.
  doits do: [:s | | l st |
    st := StCompiler compileDoIt: s in: CgSub.
    l := Compiler primCompile: s for: CgSub new.
    Transcript showCr: s printString , ' ' , ((l isKindOf: CompiledMethod)
      ifTrue: [(st isCompileError not and: [(CgCheck method: l diff: st) isNil]) printString]
      ifFalse: [(st isCompileError and: [st line = (l at: 1) and: [st messageText = (l at: 2)]]) printString])].
  ((StCompiler compileDoIt: '3 + 4 * 2' in: UndefinedObject) valueWithReceiver: nil) printNl.
  "--- vérification contre un modèle : comme ModelClassMirror class>>primCheck:… (prim 183)"
  checks := {'foo [ ^a + b ]'. 'foo [ ^zork ]'. 'foo [ ^Zork + Bar + Zork ]'. 'foo [ ^K + Smalltalk ]'. 'foo [ q := 1 ]'. 'foo [ ^self := 1 ]'}.
  checks do: [:s | | l c node res |
    l := ModelClassMirror primCheck: s ivars: #('a' 'b') classVars: #('K') globals: #('Smalltalk').
    node := StParser parseMethod: s.
    c := StCompiler new.
    res := (c checkMethod: node ivars: #('a' 'b') classVars: #('K') globals: #('Smalltalk'))
      ifTrue: [{#ok. node selector. node source. c warnings asArray}]
      ifFalse: [{#error. c errorLine. c errorMessage}].
    Transcript showCr: s , ' ' , (res = l) printString , ' ' , res printString].
  "--- échantillon du noyau : toutes les méthodes de quelques classes, des deux côtés"
  {OrderedCollection. StParser. CgCheck} do: [:cls |
    {cls. cls class} do: [:c |
      ok := c selectors allSatisfy: [:sel | | src |
        src := (c compiledMethodAt: sel) source.
        src isNil or: [CgCheck same: src in: c]].
      Transcript showCr: c printString , ' ' , ok printString]].
  'fin' printNl
]
