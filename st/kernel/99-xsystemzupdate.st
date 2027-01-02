"Mise à jour à chaud d'une fonction du runtime écrite en Smalltalk système (épique #299, étape 9,
 #309).

 Une méthode d'un module du runtime (SysRuntime moduleNames) est remplacée par un nouveau texte.
 Le module est réduit à la méthode et aux fonctions du module qu'elle atteint par ses appels (un
 module n'appelle les autres fichiers que par Lisp call:, ses propres fonctions par self) : le
 compilateur ne refait pas tout le module (#325). Le module réduit est vérifié par les types (un
 problème refuse le changement) et compilé en une unité ; puis l'entrée du nom Lisp de la fonction
 devient un saut vers sa nouvelle version (sans compiler de Lisp, épique #299, étape 10g-3 ; une
 fonction encore servie par son Lisp et inlinée par d'autres est refusée). Les fonctions atteintes
 sont copiées dans l'unité du changement.

 Une telle mise à jour passe par RuntimeUpdate comme une autre (validation dans des VM enfants,
 même charge rejouée, puis application chez l'hôte) :
   u := RuntimeUpdate module: #SysRtGc method: 'gcFoo: n [ ... ]'.
   u validateAndApply"
Object subclass: SysRuntimePatch [
  | moduleName methodSource source function inliners |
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
  "(#704) the selectors of the functions of the module, with a Lisp name, that inline the replaced
   one (through other inlined functions too): the patch recompiles them and forwards their entries,
   or they would keep the old body"
  inliners [ ^inliners ifNil: [#()] ]
  "le module réduit à la méthode et aux fonctions qu'elle atteint"
  source [
    | src p m keep header cuts c |
    source notNil ifTrue: [^source].
    src := self replacedSource.
    p := SysAnalyzer analyze: src.
    m := p moduleNamed: moduleName.
    (m functionAt: self selector) lispName isNil ifTrue: [^SysCompileError new signal: 'le nouveau texte de ' , self printString , ' doit garder son pragma <lisp:>'].
    c := SysCompiler new.
    inliners := ((c inlinersOf: (m functionAt: self selector) in: m program: p) collect: [:g | g selector]) asArray.
    keep := c reachableFrom: (m functionAt: self selector) in: m program: p.
    inliners do: [:sel | (c reachableFrom: (m functionAt: sel) in: m program: p) do: [:g | (keep includes: g) ifFalse: [keep add: g]]].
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
    | c u |
    c := SysCompiler new.
    u := c load: self source named: 'runtime-update ' , self printString.
    function := (c loadedModules at: moduleName) functionAt: self selector.
    c forward: function entry: (u entryOf: (c lispName: function)).
    self inliners do: [:sel | | g |
      g := (c loadedModules at: moduleName) functionAt: sel.
      c forward: g entry: (u entryOf: (c lispName: g))].
    ^function
  ]
  function [ ^function ]
]

SysCompiler extend [
  "les fonctions du module m atteintes depuis f par ses appels (f comprise), et ses constantes et
   expansions (l'analyse les plie en littéraux : l'arbre ne les appelle pas, le texte si) ; aProgram :
   le programme analysé (avec les modules inclus, dont les fonctions ne sont pas gardées)"
  "(#704) the functions of m with a Lisp name whose code inlines f: through inlined or expanded
   calls, directly or through other inlined functions"
  inlinersOf: f in: m program: aProgram [
    | r |
    program := aProgram.
    r := OrderedCollection new.
    m functions do: [:g | | seen todo |
      (g ~~ f and: [g lispName notNil]) ifTrue: [
        seen := Set new. todo := OrderedCollection with: g.
        [todo isEmpty] whileFalse: [
          ((self scanOf: todo removeFirst) at: 3) do: [:h |
            (h module == m and: [(seen includes: h) not and: [h isExpand or: [self canInline: h]]]) ifTrue: [seen add: h. todo add: h]]].
        (seen includes: f) ifTrue: [r add: g]]].
    ^(r asSortedCollection: [:a :b | a selector <= b selector]) asArray
  ]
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
  "l'entrée du nom Lisp de f devient un saut vers anEntry, la version que ce compilateur a installée
   (CODE_PATCH, aucun Lisp compilé) ; une fonction servie par l'objet de l'amorçage n'est inlinée
   par aucun Lisp, une fonction encore servie par son Lisp et inlinée ailleurs est refusée (ses
   copies garderaient l'ancien corps)"
  "les fonctions Lisp que f remplace existent, une fois chacune, avec la même arité"
  checkForwarding: fs [
    | seen |
    seen := Set new.
    fs do: [:f | | mirror |
      (seen includes: f lispName) ifTrue: [^SysCompileError new signal: f lispName , ' est remplacée par deux fonctions'].
      seen add: f lispName.
      mirror := LispEnvironment runtime functionNamed: f lispName.
      mirror isNil ifTrue: [^SysCompileError new signal: 'fonction Lisp inconnue : ' , f lispName].
      mirror params size = f numArgs ifFalse: [
        ^SysCompileError new signal: f lispName , ' : ' , mirror params size printString , ' paramètres en Lisp, ' , f numArgs printString , ' en Smalltalk système']]
  ]
  forward: f entry: anEntry [
    | env m |
    self checkForwarding: {f}.
    env := LispEnvironment runtime.
    m := env functionNamed: f lispName.
    m isNil ifTrue: [^SysCompileError new signal: 'fonction Lisp inconnue : ' , f lispName].
    (m fileName = ('boot/' , f module name asString) or: [(m inlinedInto select: [:g | g isCurrent]) isEmpty])
      ifFalse: [^SysCompileError new signal: f lispName , ' est inlinée par des fonctions Lisp : changer ses appelantes'].
    env instructionAt: m entry put: {SysCompiler opcodes at: #jump. anEntry. 0}.
    env reset
  ]
]

"requires: Array LispEnvironment Object OrderedCollection Set SysAnalyzer SysCompileError SysCompiler
  SysRuntime"
