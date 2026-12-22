"Mise à jour à chaud d'une fonction du runtime écrite en Smalltalk système (épique #299, étape 9,
 #309).

 Une méthode d'un module du runtime (SysRuntime moduleNames) est remplacée par un nouveau texte.
 Le module est réduit à la méthode et aux fonctions du module qu'elle atteint par ses appels (un
 module n'appelle les autres fichiers que par Lisp call:, ses propres fonctions par self) : le
 compilateur ne refait pas tout le module (#325). Le module réduit est vérifié par les types (un
 problème refuse le changement) et compilé en une unité ; puis le nom Lisp de la fonction devient
 le renvoi vers sa nouvelle version (l'ancienne entrée saute au renvoi, les fonctions Lisp qui
 l'inlinaient sont recompilées). Les fonctions atteintes sont copiées dans l'unité du changement.

 Une telle mise à jour passe par RuntimeUpdate comme une autre (validation dans des VM enfants,
 même charge rejouée, puis application chez l'hôte) :
   u := RuntimeUpdate module: #SysRtGc method: 'gcFoo: n [ ... ]'.
   u validateAndApply"
Object subclass: SysRuntimePatch [
  | moduleName methodSource source function |
  SysRuntimePatch class >> module: aSymbol method: aString [ ^self new setModule: aSymbol method: aString ]
  "l'en-tête d'une méthode : ce qui précède son premier crochet"
  SysRuntimePatch class >> headerOf: aString [
    | i |
    i := aString indexOf: $[.
    ^(i = 0 ifTrue: [aString] ifFalse: [aString copyFrom: 1 to: i - 1]) trimSeparators
  ]
  setModule: aSymbol method: aString [ moduleName := aSymbol asSymbol. methodSource := aString ]
  moduleName [ ^moduleName ]
  methodSource [ ^methodSource ]
  "sélecteur de la méthode, lu dans son en-tête (ce qui précède le premier crochet)"
  selector [
    | words keywords |
    words := (SysRuntimePatch headerOf: methodSource) substrings.
    words isEmpty ifTrue: [^SysCompileError new signal: 'méthode sans en-tête'].
    keywords := words select: [:w | w last = $:].
    ^(keywords isEmpty ifTrue: [words first] ifFalse: [keywords inject: '' into: [:a :w | a , w]]) asSymbol
  ]
  printOn: aStream [ aStream nextPutAll: moduleName; nextPutAll: '>>'; nextPutAll: self selector ]
  "--- source"
  "le source du module, la méthode remplacée"
  replacedSource [
    | src f |
    (SysRuntime moduleNames includes: moduleName) ifFalse: [^SysCompileError new signal: 'module du runtime inconnu : ' , moduleName].
    src := SysRuntime sourceOf: moduleName.
    f := ((SysAnalyzer analyze: src) moduleNamed: moduleName) functionAt: self selector.
    f isNil ifTrue: [^SysCompileError new signal: moduleName , ' n''a pas de fonction ' , self selector].
    f lispName isNil ifTrue: [^SysCompileError new signal: self printString , ' n''a pas de nom Lisp (fonction inlinée : changer ses appelantes)'].
    ^(src copyFrom: 1 to: f node start) , methodSource , (src copyFrom: f node stop + 1 to: src size)
  ]
  "le module réduit à la méthode et aux fonctions qu'elle atteint"
  source [
    | src p m keep header cuts |
    source notNil ifTrue: [^source].
    src := self replacedSource.
    p := SysAnalyzer analyze: src.
    m := p moduleNamed: moduleName.
    (m functionAt: self selector) lispName isNil ifTrue: [^SysCompileError new signal: 'le nouveau texte de ' , self printString , ' doit garder son pragma <lisp:>'].
    keep := SysCompiler new reachableFrom: (m functionAt: self selector) in: m program: p.
    header := moduleName , ' class >> '.
    cuts := ((m functions values reject: [:f | keep includes: f]) collect: [:f | | start |
      start := f node start - header size.
      (src copyFrom: start + 1 to: f node start) = header ifFalse: [^SysCompileError new signal: 'en-tête inattendu avant ' , f selector].
      start -> f node stop]) asSortedCollection: [:a :b | a key >= b key].
    cuts do: [:c | src := (src copyFrom: 1 to: c key) , (src copyFrom: c value + 1 to: src size)].
    ^source := src
  ]
  "--- application"
  "compile le module réduit (vérifié par les types), puis le nom Lisp renvoie à la nouvelle version ;
   rend la fonction installée"
  install [
    | c |
    c := SysCompiler new.
    c load: self source named: 'runtime-update ' , self printString.
    function := (c loadedModules at: moduleName) functionAt: self selector.
    c forward: function.
    ^function
  ]
  function [ ^function ]
]

SysCompiler extend [
  "les fonctions du module m atteintes depuis f par ses appels (f comprise), et ses constantes et
   expansions (l'analyse les plie en littéraux : l'arbre ne les appelle pas, le texte si) ; aProgram :
   le programme analysé (avec les modules inclus, dont les fonctions ne sont pas gardées)"
  reachableFrom: f in: m program: aProgram [
    | seen todo |
    program := aProgram.
    seen := OrderedCollection with: f.
    m functions do: [:g | ((g isConstant or: [g isExpand]) and: [(seen includes: g) not]) ifTrue: [seen add: g]].
    todo := seen copy.
    [todo isEmpty] whileFalse: [
      ((self scanOf: todo removeFirst) at: 3) do: [:g |
        (g module == m and: [(seen includes: g) not]) ifTrue: [seen add: g. todo add: g]]].
    ^seen
  ]
  "le nom Lisp de f devient le renvoi vers la version que ce compilateur a installée"
  forward: f [
    originals isNil ifTrue: [originals := Dictionary new].
    self checkForwarding: {f}.
    self load: {f -> (self forwarderOf: f)} lisp: false
  ]
]

"requires: Array Dictionary Object OrderedCollection SysAnalyzer SysCompileError SysCompiler
  SysRuntime"
