"Typage, épique #214, étape 0 : mesures (TypeStats) — part de any par genre et par paquet,
 problèmes par genre (TypeProblem>>kind), ligne de base triée, temps relevés ; les relevés sont
 coupés hors mesure et ne changent rien aux problèmes"
Object subclass: TsShop [
  TsShop class >> classTypes [ <ivar: #stock type: 'Integer'> ]
  | stock name |
  price [ <returns: 'Integer'> ^10 ]
  total: n [ <args: #('Integer') returns: 'Integer'> ^self price * n ]
  bad [ ^self price , 'x' ]
  label: x [ | t u | t := name. u := 3. ^x size + u + stock + t size ]
  maybe [ | a | a := nil. ^a size ]
  wrong [ <returns: 'String'> ^3 ]
  items [ ^#(1 2 3) ]
]
Eval [
  | s plain kinds lines |
  TsShop category: 'Essais-Types'.
  plain := (TypeChecker checkClass: TsShop) collect: [:p | p printString].
  s := TypeStats classes: {TsShop}.
  "les relevés ne changent pas les problèmes"
  ((s problems collect: [:a | a key printString]) asArray = plain asArray) printNl.
  TypeEnvironment standard stats printNl.
  {s classCount. s methodCount} printNl.
  s packages printNl.
  "genres des problèmes"
  (s problems collect: [:a | a key kind]) asArray printNl.
  (TypeStats problemKinds collect: [:k | (s problemsOfKind: k) size]) printNl.
  "part de any : {total. any}"
  (TypeStats kinds collect: [:k | k -> (s total: k in: 'Essais-Types')]) printNl.
  (s percent: #(3 1)) printNl.
  (s percent: #(0 0)) printNl.
  "ligne de base : triée, une ligne par problème, sans numéro de ligne"
  lines := s baseline splitLines asArray.
  (lines size = s problems size) printNl.
  (lines = (lines copy sort; yourself)) printNl.
  lines first printNl.
  "temps relevés"
  (TypeStats timeKinds allSatisfy: [:k | (s times at: k ifAbsent: [0]) >= 0]) printNl.
  ((s report indexOfSubstring: 'Essais-Types :') > 0) printNl.
  ((typecheck helpText indexOfSubstring: 'typecheck stats') > 0) printNl.
  "genres d'après le message"
  (#('syntaxe : x' 'Integer ne comprend pas #foo' '#size envoyé à une valeur peut-être nil (nil)'
     'argument 1 de #at: : String au lieu de Integer' 'x := String : Integer attendu' 'résultat Integer : String attendu'
     'condition Integer : Boolean attendu' 'type inconnu : Zork' 'autre chose') collect: [:m | (TypeProblem line: 1 message: m) kind]) printNl
]
