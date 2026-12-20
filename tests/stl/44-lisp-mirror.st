"Miroirs du Lisp (plan du Lisp vivant, étape 3) : fonctions, globales, structures, pile Lisp,
 mémoire, refus dans un conteneur, outil LispBrowser"
Eval [
  | f g s v bt w names d scr b |
  "--- fonctions"
  (Lisp functionCount > 500) printNl.
  (Lisp function: 0) isMain printNl.
  (Lisp function: 0) location printNl.
  "(send! et stjit-send! sont servies par les modules SysRtInterp et SysRtJit de l'objet de l'amorçage,
   épique #299, étapes 8e et 8g : l'exemple est une fonction encore en Lisp)"
  f := Lisp functionNamed: 'proxy-send-handler!'.
  f name printNl.
  f fileName printNl.
  (f printString = ('proxy-send-handler! (st/33-proxy.lisp:' , f line printString , ')')) printNl.
  f params printNl.
  (f locals includes: 'm') printNl.
  (f source startsWith: '(define (proxy-send-handler! h isel sel argc rcv)') printNl.
  (f source endsWith: '(if (> argc 3) 1 argc)))))))') printNl.
  (f disassembly startsWith: 'proxy-send-handler!:') printNl.
  ((Lisp functionAt: f entry) = f) printNl.
  ((Lisp functionAt: f end - 1) = f) printNl.
  (Lisp functionAt: 1000000000) printNl.
  (Lisp functionNamed: 'absente') printNl.
  "appelants, appelés, références (adresse prise dans la table des opcodes), inlining"
  ((Lisp functionNamed: 'lookup') callers includes: f) printNl.
  ((f callees collect: [:x | x name]) includes: 'lookup') printNl.
  "(références : empilements de l'adresse d'entrée ; une constante égale par hasard compte aussi)"
  (((Lisp functionNamed: 'op-h-push-self') referencers collect: [:x | x name]) includes: 'op-table-init!') printNl.
  ((Lisp functionNamed: 'op-h-push-self') inlinedNames includes: 'push!') printNl.
  (((Lisp functionNamed: 'push!') inlinedInto) includes: (Lisp functionNamed: 'op-h-push-self')) printNl.
  ((Lisp functionNamed: 'op-h-push-self') folded allSatisfy: [:x | x isFolded]) printNl.
  "fonctions d'une source, triées par ligne"
  names := (Lisp functionsInFile: 'st/33-proxy.lisp') collect: [:x | x name].
  ((names indexOf: 'proxy-send!') < (names indexOf: 'proxy-send-handler!')) printNl.
  "le dernier fichier est un module de l'objet de l'amorçage (son nom dépend des modules migrés)"
  ((Lisp fileNames first: 2) , {(Lisp fileNames last startsWith: 'boot/SysRt')}) printNl.
  "--- globales : valeur actuelle, objet Smalltalk désigné"
  g := Lisp globalNamed: 'ip-ctx'.
  g name printNl.
  g value isInteger printNl.
  g object class printNl.
  (Lisp globalNamed: 'st-nil') object printNl.
  (Lisp globalNamed: 'st-true') object printNl.
  (Lisp globalNamed: 'arith-ops') object printNl.
  (Lisp globalNamed: 'absente') printNl.
  (Lisp globalNamed: 'op-send-arith') isFolded printNl.
  (Lisp globalNamed: 'op-send-arith') value printNl.
  "--- structures, description d'une adresse, lecture de mots"
  s := Lisp structNamed: 'vec'.
  s fieldNames printNl.
  s size printNl.
  (s fields collect: [:x | x type]) printNl.
  v := (Lisp globalNamed: 'arith-ops') value.
  ((s describe: v) startsWith: 'vec{data=') printNl.
  ((s describe: v) endsWith: ' len=10 cap=16}') printNl.
  (Lisp read: v + 8) printNl.
  (Lisp read: -8) printNl.
  (Lisp read: (1 bitShift: 60)) printNl.
  (s describe: (1 bitShift: 60)) printNl.
  ((Lisp structNamed: 'htab') definitionString splitLines first) printNl.
  (((Lisp structNamed: 'dbg-fn') fields collect: [:x | x name]) first: 3) printNl.
  "--- pile Lisp : la primitive, l'aiguillage, l'envoi, l'interpréteur… jusqu'à main"
  bt := Lisp backtrace.
  (bt first function name) printNl.
  ((bt collect: [:fr | fr function isNil ifTrue: ['?'] ifFalse: [fr function name]]) includes: 'run!') printNl.
  bt last function isMain printNl.
  ((bt detect: [:fr | fr function notNil and: [fr function name = 'run-prim-dispatch!']]) valueOf: 'n') printNl.
  ((bt detect: [:fr | fr function notNil and: [fr function name = 'run-prim-dispatch!']]) printString startsWith: 'run-prim-dispatch!+') printNl.
  "--- conteneur scellé : refusé (non scellé, c'est une VM à part : sa pile et sa mémoire sont à lui)"
  w := World new: 16777216.
  w sealed: true.
  ([w evaluate: 'Lisp functionCount'] on: WorldError do: [:e | (e messageText indexOfSubstring: 'Lisp metadata unavailable') > 0]) printNl.
  "--- outil du bureau"
  scr := Screen width: 100 height: 30.
  d := Desktop on: scr.
  b := LispBrowser openIn: d.
  b files selectItem: 'st/33-proxy.lisp'.
  b listTitle printNl.
  b list selectItem: f.
  (b text text startsWith: '(define (proxy-send-handler! h isel sel argc rcv)') printNl.
  (b statusText startsWith: 'proxy-send-handler! · st/33-proxy.lisp:') printNl.
  d handleEvent: $d value.
  b showsDisassembly printNl.
  (b text text startsWith: 'proxy-send-handler!:') printNl.
  d handleEvent: $c value.
  b listTitle printNl.
  ((b list items collect: [:x | x name]) includes: 'proxy-send!') printNl.
  d handleEvent: Key backspace.
  b listTitle printNl.
  b goTo: 'lookup'.
  b current name printNl.
  b files selectItem: '(globales)'.
  b list selectItem: (Lisp globalNamed: 'ip-ctx').
  ((b text text splitLines detect: [:l | l startsWith: 'objet']) startsWith: 'objet : a Context') printNl.
  b files selectItem: '(structures)'.
  b list selectItem: (Lisp structNamed: 'sbuf').
  (b text text splitLines first) printNl.
  b window title printNl.
]
