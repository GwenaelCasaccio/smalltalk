"Typage, étape 1 : pragmas dans les blocs, les Eval, les do-its et le corps des classes (en plus des
 méthodes). Les deux parsers les acceptent et donnent le même arbre (oracle lispDump) ; StParser les
 garde (StSequenceNode>>pragmas, StClassNode>>pragmas ; arguments littéraux, tableaux littéraux
 compris) ; le code compilé ne change pas (mêmes octets que sans pragmas, par les deux
 compilateurs) ; primitive: refusé hors d'une méthode"
Object subclass: PgHost [
  | a |
  a [ ^a ]
]
Eval [
  | same nl tree m b cls l s plain typed prog um uc |
  nl := String with: (Character value: 10).
  same := [:src :k | (#(0 1 3) allSatisfy: [:f | (StParser dump: src kind: k flags: f) = (StParser lispDump: src kind: k flags: f)])
    ifFalse: [Transcript showCr: 'DIFFÉRENCE : ' , src printString. false] ifTrue: [true]].
  "--- les deux parsers d'accord"
  ({'Object subclass: Foo [ <ivar: #a type: ''Integer''> | a | <typeParams: ''T''> a [ ^a ] ]'.
    'Eval [ | t | <var: #t type: ''Integer''> t := 3. t ]'.
    'Eval [ <var: #t type: ''Integer''> | t | t := 3 ]'.
    'x := [:y | <arg: #y type: ''Integer''> y + 1]'.
    'x := [ <returns: ''Integer''> 1 ]'.
    'x := [:y | | z | <var: #z type: ''Array<T>''> <arg: #y type: ''T''> z := y]'.
    'x := #(1 2) collect: [:e | <arg: #e type: ''Integer''> e * 2]'.
    'Foo extend [ foo: x [ <args: #(''Integer'') returns: ''Integer | nil''> | t | <var: #t type: ''Integer''> ^[:y | <arg: #y type: ''Integer''> y] value: x ] ]'.
    'Foo extend [ foo [ <returns: #(#a #(1 $b ''c'')) > ^1 ] ]'.
    "erreurs"
    'x := [:y | <primitive: 3> y]'. 'Eval [ <primitive: 1> ]'. 'x := [ <foo> 1 ]'. 'x := [ <foo: 1 ]'. 'x := [:y | < y ]'. 'x := [ <foo 1 ]'.
    "pragmas unaires"
    'Object subclass: Foo [ <abstract> | a | < x [ ^a < x ] a [ <inline> ^a ] ]'.
    'Foo extend [ foo [ <isolated> <tag: #lent> | t | <var: #t type: ''Integer''> t := 1. ^[ <pure> t ] ] ]'.
    'Eval [ <quiet> 1 ]'}
    allSatisfy: [:src | same value: src value: 0]) printNl.
  ({'foo [ ^[:x | <arg: #x type: ''Integer''> x] ]'. 'foo: a [ <arg: #a type: ''T''> ^a ]'} allSatisfy: [:src | same value: src value: 1]) printNl.
  ({'| a | <var: #a type: ''Integer''> a := 3. a'. '<var: #a type: ''Integer''>'. '<primitive: 2> 3'} allSatisfy: [:src | same value: src value: 2]) printNl.
  (StParser dump: 'x := [:y | <primitive: 3> y]' kind: 0 flags: 0) printNl.
  "--- pragmas gardés par StParser"
  tree := StParser new parseProgram: 'Object subclass: Foo [ <ivar: #a type: ''Integer''> | a | <typeParams: ''T''> a [ ^a ] ]'.
  cls := tree items first.
  (cls pragmas collect: [:p | p selector]) printNl.
  (cls pragmas first arguments) printNl.
  cls items size printNl.
  m := StParser new parseMethod: 'foo: x [ <args: #(''Integer'' #(''T'' 3)) returns: ''Integer''> ^[:y | | z | <arg: #y type: ''T''> <var: #z type: ''Integer''> z := y] value: x ]'.
  (m pragmas collect: [:p | p selector]) printNl.
  m pragmas first arguments printNl.
  (m pragmas first arguments first isKindOf: Array) printNl.
  b := m statements first value receiver.
  b isBlock printNl.
  (b body pragmas collect: [:p | p selector -> p arguments]) printNl.
  b body temporaryNames printNl.
  (b body pragmas first parent == b body) printNl.
  tree := StParser new parseDoIt: '| a | <var: #a type: ''Integer''> a := 1'.
  (tree body pragmas collect: [:p | p selector]) printNl.
  "--- pragmas unaires gardés par StParser (méthode, bloc, corps de classe) ; < x [ ] reste une méthode"
  um := StParser new parseMethod: 'foo [ <isolated> <tag: #lent> ^[ <pure> 1 ] ]'.
  (um pragmas collect: [:p | p selector -> p arguments]) printNl.
  (um statements first value body pragmas collect: [:p | p selector]) printNl.
  ((StParser new parseMethod: um formattedCode) = um) printNl.
  uc := (StParser new parseProgram: 'Object subclass: Foo [ <abstract> | a | < x [ ^a < x ] ]') items first.
  {uc pragmas collect: [:p | p selector]. uc items size. uc items last selector} printNl.
  (StParser dump: 'x := [ <foo 1 ]' kind: 0 flags: 0) printNl.
  "--- relecture : formattedCode garde les pragmas, l'arbre relu est égal"
  m formattedCode displayNl.
  ((StParser new parseMethod: m formattedCode) = m) printNl.
  prog := StParser new parseProgram: 'Object subclass: Foo [ <ivar: #a type: ''Integer''> | a | a [ ^a ] ]'.
  ((StParser new parseProgram: prog formattedCode) = prog) printNl.
  "pragmas différents : arbres différents"
  ((StParser new parseMethod: 'f [ ^[ <returns: ''Integer''> 1] ]') = (StParser new parseMethod: 'f [ ^[ <returns: ''String''> 1] ]')) printNl.
  "--- même code compilé, avec ou sans pragmas, par les deux compilateurs"
  plain := 'foo: x [ | t | t := x. ^#(1 2) collect: [:e | | z | z := e + t. z] ]'.
  typed := 'foo: x [ <args: #(''Integer'') returns: ''Array<Integer>''> | t | <var: #t type: ''Integer''> t := x. ^#(1 2) collect: [:e | | z | <arg: #e type: ''Integer''> <var: #z type: ''Integer''> z := e + t. z] ]'.
  l := StCompiler primLispCompile: typed in: PgHost.
  s := StCompiler compile: typed in: PgHost install: false.
  {l class. s class} printNl.
  ((l instVarAt: 5) = (s instVarAt: 5)) printNl.
  ((l instVarAt: 5) = ((StCompiler compile: plain in: PgHost install: false) instVarAt: 5)) printNl.
  ((((l instVarAt: 4) at: 2) instVarAt: 5) = (((s instVarAt: 4) at: 2) instVarAt: 5)) printNl.
  {(l instVarAt: 1). (l instVarAt: 2). (l instVarAt: 3)} = {(s instVarAt: 1). (s instVarAt: 2). (s instVarAt: 3)}.
  (PgHost compile: typed) printNl.
  (PgHost new foo: 10) printNl.
  "erreur : primitive dans un bloc, même message et même ligne pour les deux compilateurs"
  l := StCompiler primLispCompile: 'foo [ ^[ <primitive: 3> 1 ] ]' in: PgHost.
  s := StCompiler compile: 'foo [ ^[ <primitive: 3> 1 ] ]' in: PgHost install: false.
  l printNl.
  {s line. s messageText} printNl.
  "--- évaluation : do-its et Eval avec pragmas"
  (Compiler evaluate: '| a | <var: #a type: ''Integer''> a := 6. a * 7') printNl.
  ([:x | <arg: #x type: 'Integer'> x + 1] value: 41) printNl
]
Eval [
  | t |
  <var: #t type: 'Integer'>
  t := 5.
  t printNl
]
Object subclass: PgTyped [
  <ivar: #v type: 'Integer | nil'>
  | v |
  v [ <returns: 'Integer | nil'> ^v ]
  v: x [ <args: #('Integer')> v := x ]
]
Eval [ (PgTyped new v: 3; v) printNl ]
