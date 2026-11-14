"Compilateur en Smalltalk, étape 2 : arbre syntaxique (nœuds, parents, positions, visiteur,
 égalité structurelle, réécriture en texte qui se relit en un arbre égal)"
StNodeVisitor subclass: StCountingVisitor [
  | counts |
  counts [ ^counts ifNil: [counts := Dictionary new] ]
  visitNode: aNode [ self counts at: aNode class name put: (self counts at: aNode class name ifAbsent: [0]) + 1. ^super visitNode: aNode ]
]

Eval [
  | m src tree v sends text again sel |
  "--- construction à la main"
  m := StMessageNode receiver: (StVariableNode named: #x) selector: #at:put:
    arguments: {StLiteralValueNode value: 1. StLiteralValueNode value: 'un'}.
  m formattedCode printNl.
  {m isKeyword. m isUnary. m isBinary. m keywords. m arguments first parent == m. m receiver parent == m} printNl.
  (m = (StMessageNode receiver: (StVariableNode named: #x) selector: #at:put:
    arguments: {StLiteralValueNode value: 1. StLiteralValueNode value: 'un'})) printNl.
  (m = (StMessageNode receiver: (StVariableNode named: #y) selector: #at:put:
    arguments: {StLiteralValueNode value: 1. StLiteralValueNode value: 'un'})) printNl.
  ((StLiteralValueNode value: 1) = (StLiteralValueNode value: $1)) printNl.

  "--- arbre d'une méthode : parents, positions, visiteur"
  src := 'foo: a bar: b [
    "commentaire"
    | t |
    t := a + b * 2.
    ^t > 3 ifTrue: [#(1 $a #b c: true)] ifFalse: [{t. a foo; bar: 1. b}]
  ]'.
  tree := StParser parseMethod: src.
  {tree selector. tree argumentNames. tree temporaries first name. tree statements size. tree numArgs} printNl.
  (tree statements first sourceIn: src) printNl.
  (tree statements last value sourceIn: src) printNl.
  (tree allNodes allSatisfy: [:n | n == tree or: [n parent notNil]]) printNl.
  (tree allNodes allSatisfy: [:n | n methodNode == tree]) printNl.
  v := StCountingVisitor new.
  v visit: tree.
  (v counts keys sortedCopyBy: [:a :b | a <= b]) printNl.
  ((v counts keys sortedCopyBy: [:a :b | a <= b]) collect: [:k | v counts at: k]) printNl.
  sends := (tree allNodes select: [:n | n isMessage]) collect: [:n | n selector].
  sends asArray printNl.
  "une cascade : messages de la cascade et son receveur"
  sel := tree allNodes detect: [:n | n isCascade].
  {sel receiver name. sel messages collect: [:x | x selector]. sel messages first isCascaded. sel receiver parent == sel} printNl.

  "--- réécriture"
  tree formattedCode displayNl.
  again := StParser parseMethod: tree formattedCode.
  (again = tree) printNl.
  #('x := 3 + 4 * 5' 'x := 3 + (4 * 5)' 'a foo: (b bar: c) baz: d qux' '(a foo: 1) bar' 'a - -1'
    'x ==> grep: ''a'' ==> count' '(x ==> foo) bar: 1' 'x foo; bar: 1; + 2' '[:a :b | | t | t := a. ^b]'
    '#(1 -2 $  #+ #with:with: #( a ) #[1 255] nil true ''it''''s'')' '#''hello world'' , #_x'
    'Transcript showCr: ''a'' , ''b''; cr'
    'Object subclass: Foo [ | a b | X := 1. foo [ ^a ] Foo class >> new [ ^super new ] + other [ ^1 ] ] Foo extend [ bar [ ] ] Foo class extend [ baz [ ] ] Eval [ | q | q := 1. q printNl ]') do: [:s |
    tree := StParser parseProgram: s.
    text := tree formattedCode.
    again := StParser parseProgram: text.
    Transcript showCr: text; showCr: '  -> égal : ' , (again = tree) printString].
  "pragmas et primitive"
  tree := StParser parseMethod: 'at: i [ <primitive: 60> <category: ''accès''> ^self error: ''x'' ]'.
  {tree primitive. tree pragmas collect: [:p | p selector]} printNl.
  tree formattedCode displayNl.
  "le noyau se relit à l'identique après réécriture"
  #('10-object.st' '60-stream.st') do: [:f |
    tree := StParser parseProgram: (World kernelSource: f).
    Transcript showCr: f , ' ' , ((StParser parseProgram: tree formattedCode) = tree) printString].
  'fin' printNl
]
