"Interface des conteneurs, modèle : WorldSession (évaluation par tranches, valeurs gardées, erreurs
 avec leur pile, suspension et reprise, limites en texte, remise à zéro, chargement), WorldEnvironment
 (miroirs par des requêtes : classes, hiérarchie, sélecteurs, sources, compilation, implementors,
 senders), requêtes de l'inspecteur ; bases clone et bac"
Object subclass: WtHost [
  value [ ^#hote ]
]
Eval [
  | s r env m c ins rows s2 d |
  s := WorldSession create: 'clone' size: 16777216.
  s name printNl.
  s state printNl.
  (WorldSession all includes: s) printNl.
  "--- évaluation : valeur, sortie, valeur gardée"
  r := s run: '| a | a := 6. Transcript showCr: ''bonjour''. a * 7'.
  r isOk printNl.
  r text printNl.
  r className printNl.
  r output printNl.
  r index printNl.
  r := s run: 'OrderedCollection new add: 3; add: #x; yourself'.
  r text printNl.
  r index printNl.
  (s query: (s valueExpression: 1) , ' + 1') printNl.
  "isolation : WtHost du monde changé, l'hôte intact"
  (s run: 'WtHost compile: ''value [ ^#invite ]''. WtHost new value') text printNl.
  WtHost new value printNl.
  "--- erreur : message, classe, pile relevée dans le monde"
  r := s run: '| a |
a := 3.
WtHost new foo: a'.
  r isError printNl.
  r text printNl.
  r className printNl.
  (r frames size > 0) printNl.
  ((r reportText indexOfSubstring: 'Pile :') > 0) printNl.
  r frames printNl.
  r := s run: 'WtHost compile: ''boom: x [ ^x / 0 ]''.
#(1 2) collect: [:i | WtHost new boom: i]'.
  r frames printNl.
  r := s run: '1/0'.
  r text printNl.
  r className printNl.
  "erreur de compilation"
  r := s run: '1 +'.
  r isError printNl.
  ((r text indexOfSubstring: 'erreur de compilation') > 0) printNl.
  "--- suspension (budget) et reprise"
  WorldSession maxMs: 0.
  r := s run: '| n | n := 0. 1 to: 300000 do: [:i | n := n + 1]. n'.
  r isSuspended printNl.
  s state printNl.
  WorldSession maxMs: 30000.
  r := s resume.
  r text printNl.
  s state printNl.
  "journal"
  (s log includes: '=> 42') printNl.
  (s log includes: '  bonjour') printNl.
  (s log includes: '» 1/0') printNl.
  "--- limites"
  (s applyLimits: 'lisp=33554432 temps=5000 sortie=4096 réponse=0 source=0 scellé=non') printNl.
  s limitsString printNl.
  (s applyLimits: 'temps=x') printNl.
  (s applyLimits: 'vitesse=3') printNl.
  (s applyLimits: 'temps') printNl.
  s limitsString printNl.
  (s applyLimits: 'temps=0 sortie=0') printNl.
  ((s infoText indexOfSubstring: 'copie de la session') > 0) printNl.
  "--- priorité (part du processeur parmi les conteneurs)"
  {s priority. s label} printNl.
  (s applyLimits: 'priorité=8') printNl.
  {s priority. s world priority. s label} printNl.
  (s applyLimits: 'priorité=0') printNl.
  (s applyLimits: 'priorite=10 temps=1') printNl.
  {s priority. s world timeLimit} printNl.
  ((s infoText indexOfSubstring: 'priorité 8 (part ×128/16') > 0) printNl.
  s sliceBudget printNl.
  (s applyLimits: 'priorité=5') printNl.
  "--- miroirs du monde"
  env := WorldEnvironment on: s.
  env isLive printNl.
  env name printNl.
  c := env classNamed: 'WtHost'.
  c printNl.
  c superclass printNl.
  c classSide printNl.
  c classSide superclass printNl.
  c selectors printNl.
  (c sourceAt: #value) printNl.
  (env classNamed: 'PasDeClasse') printNl.
  ((env classes collect: [:k | k name]) includes: 'OrderedCollection') printNl.
  (c = (env classNamed: 'WtHost')) printNl.
  ((env classNamed: 'Object') subclasses includes: c) printNl.
  m := c compile: 'double: x [ ^x * 2 ]' ifFail: [:e | e messageText].
  m printNl.
  m source printNl.
  m numArgs printNl.
  c selectors printNl.
  (s query: 'WtHost new double: 21') printNl.
  (c compile: 'bad [ ^ ]' ifFail: [:e | 'erreur ligne ' , e line printString]) printNl.
  ((env implementorsOf: #double:) collect: [:x | x printString]) printNl.
  ((env sendersOf: #double:) collect: [:x | x printString]) printNl.
  (m sendsSelector: #*) printNl.
  c removeSelector: #double:.
  c selectors printNl.
  ((c fileOutString indexOfSubstring: 'WtHost') > 0) printNl.
  (c instVarNames) printNl.
  ((env classNamed: 'Association') instVarNames) printNl.
  "hiérarchie du navigateur (mêmes clés de dictionnaire)"
  d := Dictionary new.
  env classes do: [:k | d at: k put: k superclass].
  (d size = env classes size) printNl.
  ((d at: c) = (env classNamed: 'Object')) printNl.
  "--- requêtes de l'inspecteur"
  ins := WorldInspector new attachTo: nil session: s.
  r := s run: 'Association key: #k value: {1. ''deux''}'.
  rows := s query: (ins describeQuery: (s valueExpression: r index)).
  (rows at: 1) printNl.
  (rows at: 2) printNl.
  (rows at: 3) printNl.
  (rows at: 4) printNl.
  rows := s query: (ins describeQuery: '(' , (s valueExpression: r index) , ' instVarAt: 2)').
  (rows at: 1) printNl.
  (rows at: 5) printNl.
  "--- scellé : pas de valeur gardée, compilation refusée"
  s applyLimits: 'scellé=oui'.
  r := s run: '3 + 4'.
  r text printNl.
  r index printNl.
  (c compile: 'x [ ^1 ]' ifFail: [:e | e messageText]) printNl.
  s applyLimits: 'scellé=non'.
  "--- chargement, remise à zéro"
  (s load: 'Object subclass: WtLoaded [ v [ ^7 ] ]') printNl.
  (s run: 'WtLoaded new v') text printNl.
  ((s load: 'Object subclass: [') notNil) printNl.
  s reset.
  (s run: 'Smalltalk includesKey: #WtLoaded') text printNl.
  (s run: 'WtHost new value') text printNl.
  s lastResult index printNl.
  "--- conteneur mort (le remplir prend plus de 30 s virtuelles sous ST_GC_STEP : le temps de la
   session n'est pas ce qu'on vérifie ici)"
  s applyLimits: 'lisp=0'.
  WorldSession maxMs: 300000.
  r := s run: '| a | a := OrderedCollection new. [true] whileTrue: [a add: (Array new: 1000)]'.
  WorldSession maxMs: 30000.
  r isError printNl.
  s isDead printNl.
  ((s run: '1') text startsWith: 'conteneur mort') printNl.
  s forget.
  (WorldSession all includes: s) printNl.
  "--- base bac : noyau réduit + réflexion"
  s2 := WorldSession create: 'bac' size: 4194304.
  (s2 run: '3 factorial') text printNl.
  (s2 run: 'Smalltalk includesKey: #Browser') text printNl.
  ((WorldEnvironment on: s2) classNamed: 'Object') printNl.
  r := s2 run: 'nil foo'.
  r className printNl.
  s2 world isAlive printNl.
  s2 forget.
  s2 world isAlive printNl.
  (WorldSession all includes: s2) printNl.
  "base inconnue"
  ([WorldSession create: 'autre' size: 4194304] on: WorldError do: [:e | e messageText]) printNl
]
