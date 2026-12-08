"MetaGrammar : la notation des grammaires écrite dans elle-même. Elle est compilée au chargement par
 l'amorce (GrammarBootParser) ; elle lit ensuite le texte de toutes les autres grammaires. Le test
 grammar vérifie le point fixe : elle se relit elle-même en le même arbre que l'amorce, et les
 méthodes générées sont les mêmes."
Grammar subclass: MetaGrammar [
  MetaGrammar class >> grammar [ ^'
-- une grammaire : des règles « nom = choix » ; la première est la règle par défaut
grammar    = rule*:rs sp end -> [GrammarDef rules: rs]
rule       = sp name:n params:ps sp "=" choice:b -> [GrammarRule name: n params: ps body: b]
params     = "(" sp name:p (sp "," sp name)*:ps sp ")" -> [(OrderedCollection with: p) addAll: ps; yourself]
           | -> [#()]
ruleHead   = sp name params sp "="

choice     = seq:s (sp "|" seq)*:ss
             -> [ss isEmpty ifTrue: [s] ifFalse: [GrammarChoice alternatives: ((OrderedCollection with: s) addAll: ss; yourself)]]
seq        = item*:is (sp "->" sp code)?:a -> [GrammarSeq items: is action: a]
-- un élément ; l''en-tête de la règle suivante termine la séquence
item       = sp ~ruleHead
             ( "~" item:e -> [GrammarNot on: e]
             | "&" item:e -> [GrammarAnd on: e]
             | ":" name:n -> [GrammarBind on: GrammarAny new name: n]
             | suffixed:e (":" name:n -> [GrammarBind on: e name: n] | -> [e]) )
suffixed   = primary:p
             ( "*" -> [GrammarRepeat on: p min: 0]
             | "+" -> [GrammarRepeat on: p min: 1]
             | "?" ~"[" -> [GrammarOptional on: p]
             | -> [p] )
primary    = "(" choice:c sp ")" -> [c]
           | "{" choice:c sp "}" -> [GrammarList on: c]
           | "<" choice:c sp ">" -> [GrammarCapture on: c]
           | "?" code:c -> [GrammarPredicate code: c]
           | "!" code:c -> [GrammarAction code: c]
           | string:s -> [GrammarLiteral on: s]
           | charClass
           | "$" :c -> [GrammarLiteral char: c]
           | "." -> [GrammarAny new]
           | "#" string:s -> [GrammarEqual on: s asSymbol]
           | "#" name:n -> [GrammarEqual on: n asSymbol]
           | number:v -> [GrammarEqual on: v]
           | "^" name:n -> [GrammarCall name: n args: #() super: true]
           | name:n args:as -> [GrammarCall name: n args: as super: false]
-- un ( collé au nom engage les arguments (comme l amorce : pas de retour à un appel suivi d un groupe)
args       = "(" sp arg:a (sp "," sp arg)*:as sp ")" -> [(OrderedCollection with: a) addAll: as; yourself]
           | ~"(" -> [#()]
arg        = string:s -> [GrammarArg kind: #string value: s]
           | "$" :c -> [GrammarArg kind: #char value: c]
           | number:v -> [GrammarArg kind: #number value: v]
           | "#" string:s -> [GrammarArg kind: #symbol value: s asSymbol]
           | "#" name:n -> [GrammarArg kind: #symbol value: n asSymbol]
           | code:c -> [GrammarArg kind: #code value: c]
           | name:n -> [GrammarArg kind: #name value: n]

-- lexèmes
sp         = ([ \t\n\r] | "--" (~"\n" .)*)*
name       = <[a-zA-Z] [a-zA-Z0-9_]*>
number     = "-"?:neg [0-9]+:ds
             -> [| v | v := ds inject: 0 into: [:a :d | a * 10 + (d value - 48)]. neg isNil ifTrue: [v] ifFalse: [v negated]]
string     = "\"" strChar*:cs "\"" -> [String fromCharacters: cs]
strChar    = "\\" escChar | ~"\"" .
escChar    = "n" -> [Character value: 10] | "t" -> [Character value: 9] | "r" -> [Character value: 13] | .
charClass  = "[" "^"?:neg classRange*:rs "]"
             -> [GrammarClass ranges: (rs inject: OrderedCollection new into: [:acc :r | acc addAll: r; yourself]) negated: neg notNil]
classRange = classChar:lo ("-" ~"]" classChar)?:hi -> [{lo value. (hi ifNil: [lo]) value}]
classChar  = "\\" escChar | ~"]" .
-- code Smalltalk entre crochets équilibrés (chaînes, commentaires, caractères compris)
code       = "[" <codeChunk*>:c "]" -> [c]
codeChunk  = "''" ("''''" | ~"''" .)* "''"
           | "\"" (~"\"" .)* "\""
           | "$" .
           | "[" codeChunk* "]"
           | [^\]''"$\[]
' ]
  "elle-même : par l'amorce"
  MetaGrammar class >> parseGrammarText: aString [ ^GrammarBootParser parse: aString ]
]

Eval [ MetaGrammar compileGrammar ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Grammar GrammarBootParser"
