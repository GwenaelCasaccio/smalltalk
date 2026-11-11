"Pipes avec l'opérateur ==> (parser : priorité la plus faible) et les étapes en messages ordinaires"
Object subclass: PipeOp [
  twice: x [ ^x ==> * 2 ]
  sumAndDouble: c [ ^c inject: 0 into: [:a :b | a + b] ==> * 2 ]
]
Eval [
  | nl log x r seg |
  nl := String with: (Character value: 10).
  "--- parser : priorités, enchaînements, cascades, blocs, affectation, retour"
  (#(3 1 2) ==> size) printNl.
  (3 ==> + 4 ==> * 2) printNl.
  (#(1 2) , #(3) ==> size) printNl.
  (#(1 2 3) inject: 0 into: [:a :b | a + b] ==> * 10) printNl.
  (#(3 1 2) ==> asOrderedCollection ==> add: 9; yourself) printNl.
  (#(3 1 2) ==> asOrderedCollection ==> addFirst: 0; addLast: 7; yourself ==> size) printNl.
  ((Array with: 1 with: 2) ==> collect: [:e | e * 10] ==> reverse) printNl.
  ([:v | v ==> + 1] value: 41) printNl.
  x := 5 ==> * 5.
  x printNl.
  (PipeOp new twice: 21) printNl.
  (PipeOp new sumAndDouble: #(1 2 3)) printNl.
  (#(1 2) ==> size ==> = 2 ==> and: [true]) printNl.
  "erreurs de syntaxe"
  r := [Compiler evaluate: '3 ==>'] on: Error do: [:e | e messageText].
  r printNl.
  r := [Compiler evaluate: '3 ==> ==> size'] on: Error do: [:e | e messageText].
  r printNl.
  r := [Compiler evaluate: '#(1) size; ==> size'] on: Error do: [:e | e messageText].
  r printNl.

  "--- étapes sur du texte (ligne par ligne)"
  log := 'debut' , nl , 'error 1' , nl , 'ok' , nl , 'ERROR 2' , nl , 'error 3'.
  (log ==> grep: 'error') printNl.
  (log ==> grep: 'error' ==> count) printNl.
  (log ==> grep: 'error' ignoringCase: true ==> count) printNl.
  (log ==> grepFixed: 'ok') printNl.
  (log ==> grep: 'error' ==> first: 1) printNl.
  (log ==> grep: 'error' ==> last: 1) printNl.
  (log ==> where: [:l | l size < 5]) printNl.
  (log ==> each: [:l | l size]) printNl.
  (log ==> sortBy: [:l | l size] ==> first: 2) printNl.
  (log ==> count) printNl.
  "--- étapes sur des listes"
  (#(5 3 9 1) ==> sortBy: [:e | e]) printNl.
  (#(5 3 9 1) ==> where: [:e | e > 2] ==> count) printNl.
  (#(5 3 9 1) ==> each: [:e | e * 2] ==> last: 2) printNl.
  (#('a' 'b') ==> text) printNl.
  "équivalence avec la forme | (Pipe …)"
  ((log ==> grep: 'error' ==> count) = (log | (Pipe grep: 'error') | Pipe count)) printNl.
  ((#(5 3 9 1) ==> sortBy: [:e | e] ==> first: 2) = (#(5 3 9 1) | (Pipe sortBy: [:e | e]) | (Pipe first: 2))) printNl.

  "--- fichiers et commandes (MemFs)"
  Fs mkdir: '/p'. Fs chdir: '/p'.
  Fs write: '/p/app.log' with: log.
  Fs write: '/p/big.txt' with: (String new: 2000 withAll: $x).
  (cat file: 'app.log' ==> grep: 'error' ==> count) printNl.
  (ls ==> where: [:f | f size > 1000] ==> each: [:f | f name]) printNl.
  (ls ==> count) printNl.
  (cat file: 'app.log' ==> grep: 'error' ==> writeTo: 'errors.txt') printNl.
  (Fs read: '/p/errors.txt') printNl.
  ('fin' ==> appendTo: 'errors.txt') printNl.
  (Fs read: '/p/errors.txt' ==> count) printNl.
  "--- programmes : entrée complète, et flux au fil de l'eau"
  ('abc' ==> exec: 'cat') output printNl.
  (run stream: 'echo a b' ==> exec: 'cat' ==> exec: 'cat') output printNl.

  "--- coloration : ==> comme ^ et :="
  seg := OrderedCollection new.
  Highlighter scan: 'x ==> y: 1' from: nil do: [:i :j :k | seg add: (Array with: i with: j with: k)].
  seg asArray printNl.
  r := OrderedCollection new.
  Highlighter scanSlow: 'x ==> y: 1' from: nil do: [:i :j :k | k isNil ifFalse: [r add: (Array with: i with: j with: k)]].
  (r asArray = seg asArray) printNl
]
