"Compilateur en Smalltalk, étape 3 : StParser donne exactement l'arbre du parser du runtime
 (oracle StParser class>>lispDump:kind:flags: : lignes de chaque nœud, sources gardées, erreurs)
 sur des cas limites, des erreurs et un échantillon du noyau (le noyau entier est identique ;
 il prend environ quatre minutes)"
Eval [
  | same deep nl progs methods doits |
  nl := String with: (Character value: 10).
  "même texte pour les trois réglages des lignes et des sources"
  same := [:src :k | (#(0 1 3) allSatisfy: [:f | (StParser dump: src kind: k flags: f) = (StParser lispDump: src kind: k flags: f)])
    ifFalse: [Transcript showCr: 'DIFFÉRENCE : ' , src printString. false] ifTrue: [true]].
  deep := [:open :close :n | | s | s := WriteStream on: String new. n timesRepeat: [s nextPutAll: open]. s nextPutAll: '1'. n timesRepeat: [s nextPutAll: close]. s contents].
  progs := {
    'x := 3 + 4. y foo; bar: 1; + 2'. 'a := b := c foo'. '^ 3 + 4'. '. . x. ! y !'.
    'Object subclass: Foo [ | a b | foo [ ^a ] + x [ ^x ] Foo class >> new [ ^super new ] X := 3. <comment: ''x''> | y [ ^y ] < z [ ^z ] Foo >> qux [ ] ]'.
    'Eval [ | t | t := #(1 -1 a: b:c: true #(x) #[1 2] - -2 foo:bar: baz). ^t ]'.
    'x ==> foo: 1 ==> bar; baz'. 'a b c ==> d e: f ==> + g'. 'x foo ==> bar; baz: 1; - 2'.
    'Foo extend [ bar: x baz: y [ <primitive: 12> | q | | r | ^{x. y} ] ]'. 'Foo class extend [ x [ ] ]'.
    'a := [:x :y | | z | z := x. y]. [] value. [:x | ] value: 1. [ | t | ] value'.
    'Object subclass: Bar [', nl, '    foo [', nl, '        ^1', nl, '    ]', nl, '    Bar class >> baz: x [', nl, '      ^x', nl, '      ]', nl, ']'.
    'Smalltalk at: #Zork put: 3', nl, '.', nl, 'Eval [', nl, '  Zork printNl', nl, ']', nl, '"fin"'.
    'Object subclass: Baz [', nl, '  X := 1 +', nl, '    2.', nl, '  Y := {1. 2}.', nl, ']'.
    "erreurs"
    '1 + '. 'x foo: '. '[:x x]'. '#(1 2'. '''abc'. '{1 2}'. 'Object subclass: #Foo [ ]'. 'Foo extend [ bar ]'.
    'Foo extend [ a := 1 ]'. '^ 3 [ ]'. 'a ; b'. 'x ==> '. 'x ==> ==> y'. 'x foo; ==> y'. 'x foo; | y'.
    'Foo extend [ <primitive: x> ]'. 'Foo extend [ foo [ <primitive: x> ] ]'. 'Foo extend [ foo [ <bar baz> ] ]'.
    'Foo extend [ foo [ <bar: 1 ] ]'. 'Foo extend [ foo [ < ] ]'. 'Foo extend [ class foo [ ] ]'. 'Foo extend [ Foo class foo ]'.
    'Foo extend [ Foo 3 ]'. 'Foo class extend [ | x | ]'. 'x := 16rG'. 'x := $'. 'a b: c d: [ :1 ]'. '[:x | | y ]'.
    'x foo: 1 bar'. '#(1 2 ]'. '#[1 256]'. '#[1 a]'. '{1. 2'. '(1 + 2'. 'Eval [ 1 '. 'Eval [ | a | ^a ] ]'.
    deep value: '(' value: ')' value: 99. deep value: '(' value: ')' value: 100. deep value: '#(' value: ')' value: 100.
    deep value: '#(' value: ')' value: 101. deep value: '[' value: ']' value: 100. deep value: '{' value: '}' value: 101}.
  (progs allSatisfy: [:s | same value: s value: 0]) printNl.
  "méthodes seules (navigateur) : forme GNU, forme Smalltalk-80 sans crochets"
  methods := {'foo: a [ ^a ]'. 'foo: a ^a + 1'. '+ x [ ^x ]'. 'foo'. 'foo [ ^1 ] x'. '| x [ ^x ]'.
    'foo: a bar: b', nl, '    "commentaire"', nl, '    | t |', nl, '    t := a.', nl, '    ^t', nl, nl.
    '  at: i', nl, '    ^i   '. 'foo: [ ]'. 'foo: a [ '. '3 [ ]'. 'foo [ <primitive: 7> ]'. ''}.
  (methods allSatisfy: [:s | same value: s value: 1]) printNl.
  "do-its (espace de travail)"
  doits := {'| a | a := 3. a'. '^1'. ''. '| a | | b |'. 'x := 1. ^x. y'. '1 +'}.
  (doits allSatisfy: [:s | same value: s value: 2]) printNl.
  "quelques textes de l'oracle"
  #('x := 3 + 4. y foo; bar: 1' 'Foo class extend [ x [ ] ]' '1 + ' 'x ==> foo: 1 ==> bar; baz') do: [:s |
    (StParser dump: s kind: 0 flags: 1) displayNl].
  (StParser dump: 'foo: a ^a + 1' kind: 1 flags: 1) displayNl.
  "les sources gardées des méthodes sont ramenées à la marge"
  ((StParser parseProgram: 'Object subclass: Bar [', nl, '    foo [', nl, '        ^1', nl, '    ]', nl, ']') items first methods first source) displayNl.
  ((StParser parseMethod: 'foo: a', nl, '    ^a') source) displayNl.
  "erreur : StParseError (ligne, message)"
  ([StParser parseProgram: 'x := 1.', nl, 'y := (2'] on: StParseError do: [:e | {e line. e messageText}]) printNl.
  "échantillon du noyau"
  #('30-number.st' '40-collection.st' '84-stparser.st') do: [:f |
    Transcript showCr: f , ' ' , (same value: (World kernelSource: f) value: 0) printString].
  'fin' printNl
]
