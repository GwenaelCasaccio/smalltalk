"Petits langages écrits avec les grammaires (plan des grammaires, étapes 6 et 7) : JSON, CSV, une
 calculatrice dont l'arbre est ensuite évalué, simplifié et réécrit en texte par des grammaires
 d'arbres (entrées structurées). Chaque langage tient en quelques lignes de grammaire ; c'est le but :
 rendre bon marché la création d'un petit langage."

"JSON (RFC 8259) : objet -> Dictionary, tableau -> Array, nombres entiers ou flottants, true false null"
Grammar subclass: GlJson [
  GlJson class >> grammar [ ^'
document = value:v end -> [v]
value    = sp ( object | array | string | number
              | "true" -> [true] | "false" -> [false] | "null" -> [nil] ):v sp -> [v]
object   = "{" sp ( pair:p ("," sp pair)*:ps -> [(OrderedCollection with: p) addAll: ps; yourself]
                  | -> [#()] ):pairs "}" -> [self dictionaryOf: pairs]
pair     = string:k sp ":" value:v -> [k -> v]
array    = "[" sp ( value:v ("," value)*:vs -> [((OrderedCollection with: v) addAll: vs; yourself) asArray]
                  | -> [#()] ):a "]" -> [a]
string   = $" ( <(~$" ~$\ ~ctl .)+> | escape )*:parts $" -> [self join: parts]
escape   = $\ ( $" -> [''"''] | $\ -> [''\''] | $/ -> [''/'']
              | $b -> [self char: 8] | $f -> [self char: 12] | $n -> [self char: 10] | $r -> [self char: 13] | $t -> [self char: 9]
              | $u hex4:a ( ?[a between: 55296 and: 56319] "\\u" hex4:b ?[b between: 56320 and: 57343]
                              -> [self char: (a - 55296) * 1024 + (b - 56320) + 65536]
                          | -> [self char: a] ) )
hex4     = <[0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F] [0-9a-fA-F]>:h -> [h inject: 0 into: [:n :c | n * 16 + c digitValue]]
number   = <"-"? ("0" | [1-9] [0-9]*)>:i <("." [0-9]+)? ([eE] [+\-]? [0-9]+)?>:f
           -> [f isEmpty ifTrue: [i asNumber] ifFalse: [Float readFrom: i , f]]
ctl      = :c ?[c isCharacter and: [c value < 32]]
sp       = [ \t\r\n]*
' ]
  dictionaryOf: pairs [ | d | d := Dictionary new. pairs do: [:a | d at: a key put: a value]. ^d ]
  join: parts [ | w | w := WriteStream on: (String new: 16). parts do: [:p | w nextPutAll: p]. ^w contents ]
  char: n [ ^String fromCodePoints: (Array with: n) ]
]

"CSV (RFC 4180) : champs entre guillemets (guillemet doublé), fins de ligne \n \r\n \r ; Array de rangées"
Grammar subclass: GlCsv [
  GlCsv class >> grammar [ ^'
file   = record:r (nl ~end record)*:rs nl? end -> [((OrderedCollection with: r) addAll: rs; yourself) asArray]
record = field:f ("," field)*:fs -> [((OrderedCollection with: f) addAll: fs; yourself) asArray]
field  = $" ( <(~$" .)+> | "\"\"" -> [''"''] )*:ps $" -> [ps inject: '''' into: [:a :b | a , b]]
       | <(~$, ~$" ~nl .)*>
nl     = "\r\n" | "\n" | "\r"
' ]
]

"calculatrice : texte -> arbre (tableaux étiquetés par des symboles) ; récursion gauche pour l'associativité"
Grammar subclass: GlCalc [
  GlCalc class >> grammar [ ^'
program = stmt:s (sp ";" stmt)*:ss sp end -> [((OrderedCollection with: s) addAll: ss; yourself) asArray]
stmt    = sp name:v sp ":=" expr:e -> [{#set. v. e}]
        | expr
expr    = expr:a sp "+" term:b -> [{#add. a. b}]
        | expr:a sp "-" term:b -> [{#sub. a. b}]
        | term
term    = term:a sp "*" fact:b -> [{#mul. a. b}]
        | term:a sp "/" fact:b -> [{#div. a. b}]
        | fact
fact    = sp <[0-9]+>:n -> [n asNumber]
        | sp name:v -> [{#var. v}]
        | sp "(" expr:e sp ")" -> [e]
name    = <[a-z] [a-z0-9]*>
sp      = [ \t\n]*
' ]
]

"évaluation de l'arbre : l'environnement passe d'une instruction à la suivante (règle récursive, sans
 état modifié) ; valeur de la dernière instruction"
Grammar subclass: GlCalcEval [
  GlCalcEval class >> grammar [ ^'
program    = stmts([Dictionary new])
stmts(env) = {#set :v value(env):x} ( end -> [x] | stmts([self bind: v to: x in: env]) )
           | value(env):x ( end -> [x] | stmts(env) )
value(env) = {#add value(env):a value(env):b} -> [a + b]
           | {#sub value(env):a value(env):b} -> [a - b]
           | {#mul value(env):a value(env):b} -> [a * b]
           | {#div value(env):a value(env):b} -> [a / b]
           | {#var :v} -> [env at: v ifAbsent: [self error: ''unbound: '' , v]]
           | :n ?[n isNumber] -> [n]
' ]
  bind: aName to: aValue in: env [ | d | d := Dictionary new. env keysAndValuesDo: [:k :v | d at: k put: v]. d at: aName put: aValue. ^d ]
]

"simplification d'un arbre en arbre : constantes calculées, x + 0, x * 1, x * 0"
Grammar subclass: GlCalcFold [
  GlCalcFold class >> grammar [ ^'
program = fold*:ss -> [ss asArray]
fold    = {#set :v fold:e} -> [{#set. v. e}]
        | {#add fold:a fold:b} -> [self op: #add with: a with: b]
        | {#sub fold:a fold:b} -> [self op: #sub with: a with: b]
        | {#mul fold:a fold:b} -> [self op: #mul with: a with: b]
        | {#div fold:a fold:b} -> [self op: #div with: a with: b]
        | {#var :v} -> [{#var. v}]
        | :n ?[n isNumber] -> [n]
' ]
  op: k with: a with: b [
    (a isNumber and: [b isNumber and: [k ~~ #div or: [b ~= 0]]]) ifTrue: [
      ^k == #add ifTrue: [a + b] ifFalse: [k == #sub ifTrue: [a - b] ifFalse: [k == #mul ifTrue: [a * b] ifFalse: [a / b]]]].
    (k == #add and: [a = 0]) ifTrue: [^b].
    ((k == #add or: [k == #sub]) and: [b = 0]) ifTrue: [^a].
    (k == #mul and: [a = 1]) ifTrue: [^b].
    ((k == #mul or: [k == #div]) and: [b = 1]) ifTrue: [^a].
    (k == #mul and: [a = 0 or: [b = 0]]) ifTrue: [^0].
    ^{k. a. b}
  ]
]

"réécriture en texte, parenthèses seulement là où il en faut (priorité et associativité à gauche)"
Grammar subclass: GlCalcPrint [
  GlCalcPrint class >> grammar [ ^'
program  = show(0)*:ss -> [ss inject: '''' into: [:a :s | a isEmpty ifTrue: [s] ifFalse: [a , ''; '' , s]]]
show(p)  = {#set :v show(0):e} -> [v , '' := '' , e]
         | {#add show(1):a show(2):b} -> [self wrap: a , '' + '' , b level: 1 in: p]
         | {#sub show(1):a show(2):b} -> [self wrap: a , '' - '' , b level: 1 in: p]
         | {#mul show(2):a show(3):b} -> [self wrap: a , '' * '' , b level: 2 in: p]
         | {#div show(2):a show(3):b} -> [self wrap: a , '' / '' , b level: 2 in: p]
         | {#var :v} -> [v]
         | :n ?[n isNumber] -> [n printString]
' ]
  wrap: aString level: l in: p [ ^l < p ifTrue: ['(' , aString , ')'] ifFalse: [aString] ]
]

Eval [ {GlJson. GlCsv. GlCalc. GlCalcEval. GlCalcFold. GlCalcPrint} do: [:g | g compileGrammar] ]

TestCase subclass: GrammarLangsTest [
  json: aString [ ^GlJson parse: aString ]
  testJsonScalars [
    (self expect: (self json: '42')) to equal: 42.
    (self expect: (self json: ' -7 ')) to equal: -7.
    (self expect: (self json: '1.5e3')) to equal: 1500.0.
    (self expect: (self json: '-0.25')) to equal: -0.25.
    (self expect: (self json: 'true')) to equal: true.
    (self expect: (self json: 'null')) to beNil.
    (self expect: (self json: '"a\"b\\c\/d\n"')) to equal: 'a"b\c/d' , (String with: (Character value: 10)).
    (self expect: (self json: '"é😀"')) to equal: (String fromCodePoints: #(233 128512)).
    (self expect: (self json: '"é"')) to equal: 'é'
  ]
  testJsonStructures [
    | d |
    d := self json: '{ "name": "cart", "items": [1, 2.5, {"x": null}], "empty": {}, "none": [] }'.
    (self expect: (d at: 'name')) to equal: 'cart'.
    (self expect: (d at: 'items') size) to equal: 3.
    (self expect: ((d at: 'items') at: 2)) to equal: 2.5.
    (self expect: (((d at: 'items') at: 3) includesKey: 'x')) to equal: true.
    (self expect: (d at: 'empty') isEmpty) to equal: true.
    (self expect: (d at: 'none')) to equal: #()
  ]
  testJsonErrors [
    #('' '{' '[1,]' '{"a" 1}' '01' '1.' '"abc' 'tru' '[1] 2' '"\x"') do: [:s |
      (self expect: (GlJson matches: s)) to equal: false].
    (self expect: ([GlJson parse: '{"a": [1, }'] on: GrammarError do: [:e | e column])) to equal: 11
  ]
  testCsv [
    (self expect: (GlCsv parse: 'a,b,c')) to equal: #(#('a' 'b' 'c')).
    (self expect: (GlCsv parse: 'a,b' , (String with: (Character value: 13) with: (Character value: 10)) , '1,2' , (String with: (Character value: 10))))
      to equal: #(#('a' 'b') #('1' '2')).
    (self expect: (GlCsv parse: '"x, y","say ""hi""",' )) to equal: #(#('x, y' 'say "hi"' '')).
    (self expect: (GlCsv parse: '"two' , (String with: (Character value: 10)) , 'lines"')) to equal: {{'two' , (String with: (Character value: 10)) , 'lines'}}.
    (self expect: (GlCsv matches: '"open')) to equal: false
  ]
  testCalcTree [
    (self expect: (GlCalc parse: '1 - 2 - 3')) to equal: #(#(#sub #(#sub 1 2) 3)).
    (self expect: (GlCalc parse: 'x := 2 * (3 + y)')) to equal: #(#(#set 'x' #(#mul 2 #(#add 3 #(#var 'y'))))).
    (self expect: (GlCalc matches: '1 +')) to equal: false
  ]
  testCalcEval [
    (self expect: (GlCalcEval parse: (GlCalc parse: '1 + 2 * 3'))) to equal: 7.
    (self expect: (GlCalcEval parse: (GlCalc parse: 'x := 4; y := x * x; y - x / 2'))) to equal: 14.
    (self expect: (GlCalcEval parse: (GlCalc parse: 'x := 1; x := x + 1; x'))) to equal: 2.
    (self expect: [GlCalcEval parse: (GlCalc parse: 'z + 1')]) to raise: Error
  ]
  testCalcFoldAndPrint [
    | t |
    t := GlCalcFold parse: (GlCalc parse: 'x := (2 + 3) * y * 1; x + 0; 0 * z; 4 / 0').
    (self expect: t) to equal: #(#(#set 'x' #(#mul 5 #(#var 'y'))) #(#var 'x') 0 #(#div 4 0)).
    (self expect: (GlCalcPrint parse: t)) to equal: 'x := 5 * y; x; 0; 4 / 0'.
    (self expect: (GlCalcPrint parse: (GlCalc parse: '(1 - 2) - (3 - 4) * (5 + 6)'))) to equal: '1 - 2 - (3 - 4) * (5 + 6)'
  ]
  "réécrire puis relire donne le même arbre"
  testCalcPrintRoundTrip [
    #('1 + 2 * 3' '(1 + 2) * 3' 'a - (b - c)' 'a / b / c' 'a / (b * c)' 'x := 1; y := x * (x + 1)') do: [:s | | t |
      t := GlCalc parse: s.
      (self expect: (GlCalc parse: (GlCalcPrint parse: t))) to equal: t]
  ]
  "la taille de chaque langage, en lignes de grammaire"
  testLanguagesAreSmall [
    {GlJson. GlCsv. GlCalc. GlCalcEval. GlCalcFold. GlCalcPrint} do: [:g |
      (self expect: g grammar splitLines size) to beAtMost: 25]
  ]
]
