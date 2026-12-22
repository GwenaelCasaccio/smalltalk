"Smalltalk système, étape 4 (#304) : coexistence avec le Lisp du runtime et traduction assistée.

 Traduction Lisp -> Smalltalk système, en trois temps :
 - lecture : la grammaire de texte SysLispReader lit le Lisp en tableaux (une liste est un Array, un
   nom un Symbol, une chaîne une String, un caractère un Character, un nombre un entier) ;
 - résolution (SysLispTranslator) : locaux renommés et rendus uniques, globales et fonctions du
   Lisp distinguées de celles du module, macros du prélude développées comme le Lisp les développe,
   formes réduites à des tableaux étiquetés ;
 - réécriture : la grammaire d'arbres SysLispWriter produit le source, une règle par forme et par
   contexte (instruction, valeur, valeur d'un bloc, retour). Une forme qu'elle ne sait pas écrire
   est refusée (SysLispError, avec la forme), jamais traduite à moitié.
 Le source produit se relit et se type à la main ; il porte <lisp: 'nom'> sur chaque fonction.

 Coexistence (SysCompiler >> use:for:) : une fonction existe en Lisp ou en Smalltalk système, et le
 réglage par module passe de l'une à l'autre. En mode smalltalk, la fonction Lisp est redéfinie à
 chaud en un renvoi vers sa traduction (le Lisp recompile les fonctions qui l'avaient inlinée) ; en
 mode lisp, son source d'origine est recompilé. L'oracle (SysLispOracle) compare les deux versions
 sur des entrées générées : résultats, globales et effets sur la mémoire."

Error subclass: SysLispError [
]

Grammar subclass: SysLispReader [
  SysLispReader class >> grammar [ ^'
file     = form*:fs sp end                  -> [fs asArray]
form     = sp item
item     = "(" form*:xs sp ")"               -> [xs asArray]
         | $" strchar*:cs $"                 -> [self stringOf: cs]
         | "#\\" charname
         | <atomchar+>:s                     -> [self atom: s]
charname = <letter alnum*>:s                 -> [self characterNamed: s]
         | .
strchar  = "\\" .:c                          -> [self escape: c]
         | [^"\\]
atomchar = [^ \t\n\r()";]
sp       = blank*
blank    = space
         | ";" [^\n]*
' ]
  "(points de code : un caractère non ASCII s'écrit en UTF-8)"
  stringOf: chars [ ^String fromCodePoints: (chars asArray collect: [:c | c isInteger ifTrue: [c] ifFalse: [c value]]) ]
  "un entier (décimal, 0x hexadécimal, signe permis) ou un nom"
  atom: s [
    | neg body radix v |
    neg := false. body := s.
    (body notEmpty and: [body first = $- or: [body first = $+]]) ifTrue: [neg := body first = $-. body := body copyFrom: 2 to: body size].
    radix := 10.
    ((body startsWith: '0x') and: [body size > 2]) ifTrue: [radix := 16. body := body copyFrom: 3 to: body size].
    (body notEmpty and: [body allSatisfy: [:c | radix = 10 ifTrue: [c isDigit] ifFalse: [c isDigit or: ['abcdefABCDEF' includes: c]]]])
      ifFalse: [^s asSymbol].
    v := 0.
    body do: [:c | v := v * radix + (c isDigit ifTrue: [c value - 48] ifFalse: [(c asLowercase value - 97) + 10])].
    ^neg ifTrue: [v negated] ifFalse: [v]
  ]
  characterNamed: s [
    | k |
    s size = 1 ifTrue: [^s first].
    k := #('newline' 'space' 'tab' 'nul' 'return') indexOf: s.
    k = 0 ifTrue: [^SysLispError new signal: 'caractère inconnu : #\' , s].
    ^Character value: (#(10 32 9 0 13) at: k)
  ]
  escape: c [
    c = $n ifTrue: [^Character nl].
    c = $t ifTrue: [^Character tab].
    c = $r ifTrue: [^Character cr].
    c = $0 ifTrue: [^Character value: 0].
    ^c
  ]
]

"réécriture des arbres résolus en source du Smalltalk système. Contextes : stmt (valeur perdue),
 val (expression), arg (expression qui peut servir d'opérande : entre parenthèses si composée),
 bval (dernière valeur d'un bloc : instructions puis valeur), ret (fin de fonction : chaque chemin
 se termine par ^)"
Grammar subclass: SysLispWriter [
  SysLispWriter class >> grammar [ ^'
body     = {#seq {stmt*:ss} voidform:v}      -> [ss asArray , {v}]
         | {#seq {stmt*:ss} ret:e}           -> [ss asArray , {e}]
         | voidform:v                        -> [{v}]
         | ret:e                             -> [{e}]
stmt     = {#seq {stmt*:ss} stmt:e}          -> [self join: (ss asArray , {e})]
         | {#setv :v val:e}                  -> [v , '' := '' , e]
         | {#setg :g karg:e}                 -> [''Lisp at: '' , g printString , '' put: '' , e]
         | {#while val:c {stmt*:b}}          -> [''['' , c , ''] whileTrue: ['' , (self join: b) , '']'']
         | {#if rcv:c stmt:t stmt:e}         -> [c , '' ifTrue: ['' , t , ''] ifFalse: ['' , e , '']'']
         | {#if2 rcv:c stmt:t}               -> [c , '' ifTrue: ['' , t , '']'']
         | {#case rcv:e {sclause*:cs} sother:o} -> [self case: e clauses: cs otherwise: o]
         | {#ret val:e}                      -> [''^'' , e]
         | {#trap :n}                        -> [''Sys trap: '' , n printString]
         | val
voidform = &{#setv anything*} stmt
         | &{#setg anything*} stmt
         | &{#while anything*} stmt
         | &{#trap anything*} stmt
bval     = {#seq {stmt*:ss} bval:e}          -> [self join: (ss asArray , {e})]
         | {#ret val:e}                      -> [''^'' , e]
         | voidform:s                        -> [s , ''. 0'']
         | val
ret      = {#seq {stmt*:ss} ret:e}           -> [self lines: (ss asArray , {e})]
         | {#if rcv:c ret:t ret:e}           -> [c , '' ifTrue: ['' , (self inBlock: t) , '']'' , self lineBreak , e]
         | {#if2 rcv:c ret:t}                -> [c , '' ifTrue: ['' , (self inBlock: t) , '']'' , self lineBreak , ''^0'']
         | {#case rcv:e {rclause*:cs} rother:o} -> [self case: e clauses: cs otherwise: o]
         | {#ret val:e}                      -> [''^'' , e]
         | voidform:s                        -> [s , ''. ^0'']
         | val:e                             -> [''^'' , e]
val      = atom
         | {#op :s arg:a arg:b}              -> [a , '' '' , s , '' '' , b]
         | {#un :s arg:a}                    -> [a , '' '' , s]
         | {#not arg:a}                      -> [a , '' not'']
         | {#and {rcv:a bval+:bs}}           -> [self chain: a with: bs selector: ''and:'']
         | {#or {rcv:a bval+:bs}}            -> [self chain: a with: bs selector: ''or:'']
         | {#ovf :s arg:a arg:b bval:r}      -> [''('' , a , '' '' , s , '' '' , b , '') ifOverflow: ['' , r , '']'']
         | {#prim :r :sel {karg*:as}}        -> [self send: r selector: sel args: as]
         | {#self :sel {karg*:as}}           -> [self send: ''self'' selector: sel args: as]
         | {#lcall :n {karg*:as}}            -> [self lispCall: n args: as]
         | {#call :f {karg*:as}}             -> [self call: f args: as]
         | {#if rcv:c bval:t bval:e}         -> [c , '' ifTrue: ['' , t , ''] ifFalse: ['' , e , '']'']
         | {#if2 rcv:c bval:t}               -> [c , '' ifTrue: ['' , t , '']'']
         | {#case rcv:e {vclause*:cs} vother:o} -> [self case: e clauses: cs otherwise: o]
         | :x                                -> [self refuse: x]
-- opérande de binaire, receveur de unaire : atome, sinon entre parenthèses
arg      = atom
         | val:v                             -> [''('' , v , '')'']
-- receveur ou argument de mots-clés : binaire et unaire sans parenthèses
rcv      = atom
         | &{#op :s ?[s last ~= $:] anything*} val
         | &{#un anything*} val
         | &{#not anything*} val
         | val:v                             -> [''('' , v , '')'']
karg     = rcv
atom     = {#lit :n}                         -> [n printString]
         | {#chr :c}                         -> [self character: c]
         | {#str :s}                         -> [s quotedLiteral]
         | {#var :v}                         -> [v]
         | {#const :c}                       -> [''self '' , c]
         | {#fn :s}                          -> [''#'' , s]
         | {#lglobal :g}                     -> [''(Lisp at: '' , g printString , '')'']
         | {#lfn :g}                         -> [''(Lisp addressOf: '' , g printString , '')'']
sclause  = {:ks stmt:b}                      -> [{ks. b}]
vclause  = {:ks bval:b}                      -> [{ks. b}]
rclause  = {:ks ret:b}                       -> [{ks. self inBlock: b}]
sother   = {#none}                           -> [nil]
         | stmt
vother   = {#none}                           -> [nil]
         | bval
rother   = {#none}                           -> [''^0'']
         | ret:r                             -> [self inBlock: r]
' ]
  "fin d'instruction de la fonction : à la ligne (remplacé à la fin)"
  lineBreak [ ^String with: (Character value: 1) ]
  lines: strings [
    | s |
    s := WriteStream on: String new.
    strings do: [:x | s nextPutAll: x] separatedBy: [s nextPutAll: self lineBreak].
    ^s contents
  ]
  "dans un bloc, les fins de ligne redeviennent des points"
  inBlock: aString [
    | s |
    s := WriteStream on: String new.
    aString do: [:c | c value = 1 ifTrue: [s nextPutAll: '. '] ifFalse: [s nextPut: c]].
    ^s contents
  ]
  join: strings [
    | s |
    s := WriteStream on: String new.
    strings do: [:x | s nextPutAll: x] separatedBy: [s nextPutAll: '. '].
    ^s contents
  ]
  "a and: [b and: [c]]"
  chain: a with: rest selector: sel [
    | inner |
    inner := rest last.
    (rest size - 1) to: 1 by: -1 do: [:k | inner := '(' , (rest at: k) , ') ' , sel , ' [' , inner , ']'].
    ^a , ' ' , sel , ' [' , inner , ']'
  ]
  send: rcv selector: sel args: args [
    | parts s |
    args isEmpty ifTrue: [^rcv , ' ' , sel].
    parts := SysLispTranslator keywordsOf: sel.
    s := WriteStream on: String new.
    s nextPutAll: rcv.
    parts doWithIndex: [:p :k | s space; nextPutAll: p; nextPutAll: ': '; nextPutAll: (args at: k)].
    ^s contents
  ]
  lispCall: name args: args [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'Lisp call: '; print: name.
    args do: [:a | s nextPutAll: ' with: '; nextPutAll: a].
    ^s contents
  ]
  call: f args: args [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: f.
    "sans argument : value (f seul serait l'adresse, pas l'appel)"
    args isEmpty ifTrue: [s nextPutAll: ' value'].
    args do: [:a | s nextPutAll: ' value: '; nextPutAll: a].
    ^s contents
  ]
  case: e clauses: cs otherwise: o [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: e; nextPutAll: ' caseOf: {'.
    cs do: [:c | | ks |
      ks := c first.
      s nextPut: $[.
      ks size = 1
        ifTrue: [s print: ks first]
        ifFalse: [s nextPutAll: '#('. ks do: [:k | s print: k] separatedBy: [s space]. s nextPut: $)].
      s nextPutAll: '] -> ['; nextPutAll: (c at: 2); nextPut: $]]
      separatedBy: [s nextPutAll: '. '].
    s nextPut: $}.
    o isNil ifFalse: [s nextPutAll: ' otherwise: ['; nextPutAll: o; nextPut: $]].
    ^s contents
  ]
  character: c [
    (c value between: 33 and: 126) ifTrue: [^'$' , (String with: c)].
    ^c value printString
  ]
  refuse: x [ ^SysLispError new signal: 'forme qui ne s''écrit pas ici en Smalltalk système : ' , (SysLispTranslator print: x) ]
]

"une traduction : le source du module, et pour chaque fonction Lisp son sélecteur"
Object subclass: SysTranslation [
  | module source selectors |
  SysTranslation class >> module: aName source: aString selectors: aDictionary [ ^self new setModule: aName source: aString selectors: aDictionary ]
  setModule: aName source: aString selectors: aDictionary [ module := aName. source := aString. selectors := aDictionary ]
  module [ ^module ]
  source [ ^source ]
  "nom Lisp -> sélecteur"
  selectors [ ^selectors ]
  selectorOf: aLispName [ ^selectors at: aLispName ]
  lispNames [ ^selectors keys asSortedCollection asArray ]
  "nom de la fonction vue du Lisp (Module>>sélecteur)"
  functionNameOf: aLispName [ ^module , '>>' , (selectors at: aLispName) ]
]

Object subclass: SysLispTranslator [
  | module definitions selectors scope temps used params folded constants lispEnv operators intrinsics helpers macros |
  "forme lue, telle qu'on l'écrirait en Lisp (messages d'erreur)"
  SysLispTranslator class >> print: x [ | s | s := WriteStream on: String new. self print: x on: s. ^s contents ]
  SysLispTranslator class >> print: x on: s [
    x isArray ifTrue: [s nextPut: $(. x do: [:e | self print: e on: s] separatedBy: [s space]. ^s nextPut: $)].
    x isSymbol ifTrue: [^s nextPutAll: x].
    x isString ifTrue: [^s print: x].
    ^s print: x
  ]
  "lit un texte Lisp : tableau des formes"
  SysLispTranslator class >> read: aString [ ^SysLispReader parse: aString ]
  "traduit des fonctions du runtime, par leur nom, en un module"
  SysLispTranslator class >> translateFunctions: names module: aName [ ^self translateFunctions: names module: aName helpers: #() ]
  "helpers : fonctions du Lisp recopiées dans le module, <inline> et sans <lisp:> (le Lisp garde les
   siennes, actives pour ses appelants) : le module les inline comme le Lisp les inlinait (accesseurs
   de la disposition des objets, oop-size…)"
  SysLispTranslator class >> translateFunctions: names module: aName helpers: helperNames [
    | read |
    read := [:n | | f |
      (self read: (self lispSourceOf: n)) first].
    "une fonction du fichier qui est aussi recopiée (prim-return! de 40-prims) l'est seulement"
    ^self translateFunctions: names module: aName helpers: helperNames macros: ''
  ]
  "macros : texte des définitions (define-syntax …) du runtime que ces fonctions emploient ; le Lisp
   ne les garde que dans ses sources, la traduction les développe comme lui (sans hygiène : les noms
   du modèle désignent ceux de l'endroit où la macro est employée)"
  SysLispTranslator class >> translateFunctions: names module: aName helpers: helperNames macros: aString [
    | read |
    read := [:n | (self read: (self lispSourceOf: n)) first].
    ^self new helpers: helperNames; macrosFrom: aString;
      translate: ((names reject: [:n | helperNames includes: n]) , helperNames collect: read) module: aName
  ]
  "source Lisp d'une fonction : celle que l'objet de l'amorçage a remplacée ((lisp) NOM), sinon
   la définition actuelle"
  SysLispTranslator class >> lispSourceOf: n [
    | f |
    f := (LispEnvironment runtime functionNamed: '(lisp) ' , n) ifNil: [LispEnvironment runtime functionNamed: n].
    f isNil ifTrue: [^SysLispError new signal: 'fonction Lisp inconnue : ' , n].
    ^f source
  ]
  helpers: names [ helpers := names asArray ]
  macros [ ^macros ifNil: [macros := Dictionary new] ]
  "(define-syntax (nom paramètre…) modèle) : nom -> {paramètres. modèle}"
  macrosFrom: aString [
    (self class read: aString) do: [:d |
      (d isArray and: [d size = 3 and: [d first == #'define-syntax' and: [(d at: 2) isArray and: [(d at: 2) notEmpty]]]])
        ifTrue: [self macros at: (d at: 2) first put: {((d at: 2) copyFrom: 2 to: (d at: 2) size). d at: 3}]]
  ]
  "un emploi de macro : paramètres remplacés par les formes des arguments, à toute profondeur"
  expand: x [
    | m bind |
    m := self macros at: x first.
    m first size = (x size - 1) ifFalse: [^self refuse: x because: 'la macro ' , x first , ' prend ' , m first size printString , ' arguments'].
    bind := Dictionary new.
    m first doWithIndex: [:p :i | bind at: p put: (x at: i + 1)].
    ^self substitute: (m at: 2) with: bind
  ]
  substitute: t with: bind [
    t isSymbol ifTrue: [^bind at: t ifAbsent: [t]].
    t isArray ifTrue: [^t collect: [:e | self substitute: e with: bind]].
    ^t
  ]
  "traduit les définitions de fonctions d'un texte Lisp"
  SysLispTranslator class >> translateSource: aString module: aName [
    ^self new translate: ((self read: aString) select: [:d | d isArray and: [d notEmpty and: [d first == #define and: [(d at: 2) isArray]]]]) module: aName
  ]
  "nom Lisp -> identificateur Smalltalk : u8-decode-raw -> u8DecodeRaw, cp-valid? -> isCpValid,
   gc-check! -> gcCheck, int->float -> intToFloat"
  "parties d'un sélecteur à mots-clés (sans les deux-points)"
  SysLispTranslator class >> keywordsOf: sel [ ^self split: sel on: ':' ]
  SysLispTranslator class >> split: aString on: separators [
    | r w |
    r := OrderedCollection new. w := WriteStream on: String new.
    aString do: [:c | (separators includes: c)
      ifTrue: [w contents isEmpty ifFalse: [r add: w contents]. w := WriteStream on: String new]
      ifFalse: [w nextPut: c]].
    w contents isEmpty ifFalse: [r add: w contents].
    ^r
  ]
  SysLispTranslator class >> replace: a with: b in: aString [
    | out i n |
    out := WriteStream on: String new. i := 1. n := a size.
    [i <= aString size] whileTrue: [
      (i + n - 1 <= aString size and: [(aString copyFrom: i to: i + n - 1) = a])
        ifTrue: [out nextPutAll: b. i := i + n]
        ifFalse: [out nextPut: (aString at: i). i := i + 1]].
    ^out contents
  ]
  SysLispTranslator class >> identifierFor: aString [
    | words s first pred |
    pred := aString notEmpty and: [aString last = $?].
    s := WriteStream on: String new.
    words := self split: (self replace: '->' with: '-to-' in: aString) on: '->/*%!?<=+.'.
    first := true.
    pred ifTrue: [s nextPutAll: 'is'. first := false].
    words do: [:w | | ok |
      ok := w select: [:c | c isLetter or: [c isDigit or: [c = $_]]].
      ok isEmpty ifFalse: [
        first
          ifTrue: [s nextPutAll: ok. first := false]
          ifFalse: [s nextPut: ok first asUppercase; nextPutAll: (ok copyFrom: 2 to: ok size)]]].
    s := s contents.
    s isEmpty ifTrue: [s := 'f'].
    s first isDigit ifTrue: [s := 'n' , s].
    ^s
  ]
  translate: defs module: aName [
    | out |
    module := aName asString.
    definitions := defs.
    lispEnv := LispEnvironment runtime.
    operators := self class operators.
    intrinsics := self class intrinsics.
    selectors := Dictionary new.
    constants := Dictionary new.
    self assignSelectors.
    folded := self foldedGlobals.
    out := WriteStream on: String new.
    out nextPutAll: 'SysModule subclass: '; nextPutAll: module; nextPutAll: ' ['; nl.
    definitions do: [:d | out nextPutAll: (self function: d); nl].
    constants keysAndValuesDo: [:sel :v |
      out nextPutAll: '  '; nextPutAll: module; nextPutAll: ' class >> '; nextPutAll: sel.
      v isArray
        ifTrue: [out nextPutAll: ' [ <inline> <invariant: '; print: (v at: 2); nextPutAll: '> ^1 ]'; nl]
        ifFalse: [out nextPutAll: ' [ <constant> ^'; print: v; nextPutAll: ' ]'; nl]].
    out nextPutAll: ']'; nl.
    ^SysTranslation module: module source: out contents selectors: selectors
  ]
  nameOf: d [
    (d isArray and: [d size >= 3 and: [d first == #define and: [(d at: 2) isArray and: [(d at: 2) notEmpty]]]])
      ifFalse: [^SysLispError new signal: 'pas une définition de fonction : ' , (self class print: d)].
    ^(d at: 2) first asString
  ]
  "sélecteur de chaque fonction du module : nom puis mots-clés des paramètres (u8-decode-raw p n i ->
   u8DecodeRaw:n:i:)"
  assignSelectors [
    | taken |
    taken := Set new.
    definitions do: [:d | | name ps base sel k |
      name := self nameOf: d.
      ps := (d at: 2) copyFrom: 2 to: (d at: 2) size.
      base := self class identifierFor: name.
      k := 1.
      [sel := self selectorFrom: (k = 1 ifTrue: [base] ifFalse: [base , k printString]) params: ps.
       taken includes: sel] whileTrue: [k := k + 1].
      taken add: sel.
      selectors at: name put: sel]
  ]
  selectorFrom: base params: ps [
    | s |
    ps isEmpty ifTrue: [^base].
    s := WriteStream on: String new.
    s nextPutAll: base; nextPut: $:.
    (ps copyFrom: 2 to: ps size) do: [:p | s nextPutAll: (self class identifierFor: p asString); nextPut: $:].
    ^s contents
  ]
  "globales lues par les fonctions et pliées en constantes par le compilateur Lisp"
  foldedGlobals [
    | names env r |
    names := Set new.
    definitions do: [:d | self symbolsIn: d do: [:s | (lispEnv globalNamed: s asString) notNil ifTrue: [names add: s asString]]].
    names isEmpty ifTrue: [^Set new].
    env := SysEnvironment functions: #() globals: names asArray.
    r := Set new.
    names do: [:n | (env isFolded: n) ifTrue: [r add: n]].
    ^r
  ]
  symbolsIn: x do: aBlock [
    x isSymbol ifTrue: [^aBlock value: x].
    x isArray ifTrue: [x do: [:e | self symbolsIn: e do: aBlock]]
  ]
  "--- une fonction"
  function: d [
    | name ps sel body tree stmts out assigned |
    name := self nameOf: d.
    sel := selectors at: name.
    (helpers notNil and: [(helpers includes: name) and: [self class typedHelpers includesKey: name]]) ifTrue: [^self typedHelper: name selector: sel].
    ps := (d at: 2) copyFrom: 2 to: (d at: 2) size.
    scope := Dictionary new. temps := OrderedCollection new. used := Set new. params := OrderedCollection new.
    self class reservedNames do: [:r | used add: r].
    assigned := Set new.
    self symbolsAssignedIn: (d copyFrom: 3 to: d size) into: assigned.
    ps do: [:p | | v | v := self fresh: p. params add: v. scope at: p put: v].
    body := OrderedCollection new.
    "un paramètre affecté par le Lisp devient un temporaire (le Smalltalk n'affecte pas ses arguments)"
    ps doWithIndex: [:p :k | (assigned includes: p) ifTrue: [| t |
      t := self fresh: p.
      temps add: t.
      body add: {#setv. t. {#var. params at: k}}.
      scope at: p put: t]].
    (d copyFrom: 3 to: d size) do: [:f | body add: (self resolve: f)].
    tree := body size = 1 ifTrue: [body first] ifFalse: [self seq: body].
    stmts := SysLispWriter parse: {tree} rule: #body.
    out := WriteStream on: String new.
    out nextPutAll: '  '; nextPutAll: module; nextPutAll: ' class >> '.
    out nextPutAll: (self header: sel params: params).
    out nextPutAll: ' ['; nl.
    stmts := stmts asOrderedCollection.
    (stmts notEmpty and: [stmts last = '^0']) ifTrue: [stmts removeLast].
    (stmts notEmpty and: [stmts last size > 4 and: [(stmts last copyFrom: stmts last size - 3 to: stmts last size) = '. ^0']]) ifTrue: [| l | l := stmts removeLast. stmts add: (l copyFrom: 1 to: l size - 4)].
    "une fonction recopiée s'inline si son seul ^ est à la fin (le compilateur l'exige)"
    (helpers notNil and: [helpers includes: name])
      ifTrue: [(self returnsOnlyAtTheEnd: stmts) ifTrue: [out nextPutAll: '    <inline>'; nl]]
      ifFalse: [out nextPutAll: '    <lisp: '; print: name; nextPutAll: '>'; nl].
    temps isEmpty ifFalse: [
      out nextPutAll: '    |'. temps do: [:t | out space; nextPutAll: t]. out nextPutAll: ' |'; nl].
    stmts do: [:s |
      out nextPutAll: '    '.
      s do: [:c | c value = 1 ifTrue: [out nextPut: $.; nl; nextPutAll: '    '] ifFalse: [out nextPut: c]]]
      separatedBy: [out nextPut: $.; nl].
    out nl; nextPutAll: '  ]'.
    ^out contents
  ]
  "fonctions du runtime recopiées dans un module (helpers:), typées à la main une fois pour toutes :
   accesseurs de la disposition des objets et petites fonctions des primitives (\\n : fin de ligne,
   %M : le module)"
  "accesseurs du Lisp que ses appelants inlinent : recopiés dans le module, typés, <inline> (sinon un
   Lisp call: par accès, sur les chemins chauds). Les champs des méthodes sont aux places fixes du
   contrat des images (m-nargs 0 … m-prim 7, 20-bytecode.lisp)"
  SysLispTranslator class >> typedHelpers [
    | d |
    d := Dictionary new.
    #(
      #('ptr?' '%M class >> isPtr: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^(o bitAnd: 3) not\n  ]')
      #('imm?' '%M class >> isImm: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^o bitAnd: 3\n  ]')
      #('int?' '%M class >> isInt: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^o bitAnd: 1\n  ]')
      #('int-val' '%M class >> intVal: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^o >> 1\n  ]')
      #('st-int' '%M class >> stInt: n [\n    <inline>\n    <returns: ''Oop''>\n    ^((n << 1) bitOr: 1) as: ''Oop''\n  ]')
      #('float?' '%M class >> isFloat: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^(o bitAnd: 7) = 2\n  ]')
      #('oop-size' '%M class >> oopSize: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^(Memory at: o + 16) >> 8\n  ]')
      #('oop-fmt' '%M class >> oopFmt: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^(Memory at: o + 16) bitAnd: 3\n  ]')
      #('oop-class' '%M class >> oopClass: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    <returns: ''Oop''>\n    ^(o bitAnd: 3) = 0 ifTrue: [(Memory at: o) as: ''Oop''] ifFalse: [(o bitAnd: 1) = 1 ifTrue: [Lisp at: ''cls-smallint''] ifFalse: [Lisp at: ''cls-smallfloat'']]\n  ]')
      #('oop-at' '%M class >> oopAt: o i: i [\n    <inline>\n    <arg: #o type: ''Oop''>\n    <returns: ''Oop''>\n    ^(Memory at: o + ((i + 3) * 8)) as: ''Oop''\n  ]')
      #('oop-byte-at' '%M class >> oopByteAt: o i: i [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^Memory u8At: (o + 24) + i\n  ]')
      #('oop-byte-at-put!' '%M class >> oopByteAtPut: o i: i v: v [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^Memory u8At: (o + 24) + i put: v\n  ]')
      #('ctx-at-put!' '%M class >> ctxAtPut: o i: i v: v [\n    <inline>\n    <barrier>\n    <arg: #o type: ''Oop''>\n    <arg: #v type: ''Oop''>\n    ^Memory at: o + ((i + 3) * 8) put: v\n  ]')
      #('max' '%M class >> max: a b: b [\n    <inline>\n    ^a > b ifTrue: [a] ifFalse: [b]\n  ]')
      #('min' '%M class >> min: a b: b [\n    <inline>\n    ^a < b ifTrue: [a] ifFalse: [b]\n  ]')
      #('arg-slot' '%M class >> argSlot: argc i: i [\n    <inline>\n    ^(Lisp at: ''ip-sp'') - ((argc - i) + 1)\n  ]')
      #('arg!' '%M class >> arg: argc i: i [\n    <inline>\n    <returns: ''Oop''>\n    ^self oopAt: (Lisp at: ''ip-ctx'') i: (self argSlot: argc i: i)\n  ]')
      #('push!' '%M class >> push: v [\n    <arg: #v type: ''Oop''>\n    self ctxAtPut: (Lisp at: ''ip-ctx'') i: (Lisp at: ''ip-sp'') v: v.
    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') + 1\n  ]')
      #('prim-return!' '%M class >> primReturn: argc v: v [\n    <inline>\n    <arg: #v type: ''Oop''>\n    Lisp at: ''ip-sp'' put: (Lisp at: ''ip-sp'') - (argc + 1).
    self push: v.
    ^1\n  ]')
      #('st-bool' '%M class >> stBool: b [\n    <inline>\n    <returns: ''Oop''>\n    ^b ifTrue: [Lisp at: ''st-true''] ifFalse: [Lisp at: ''st-false'']\n  ]')
      #('meth-nargs' '%M class >> methNargs: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    ^self intVal: (self oopAt: m i: 0)\n  ]')
      #('meth-ntemps' '%M class >> methNtemps: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    ^self intVal: (self oopAt: m i: 1)\n  ]')
      #('meth-stack' '%M class >> methStack: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    ^self intVal: (self oopAt: m i: 2)\n  ]')
      #('meth-lits' '%M class >> methLits: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    <returns: ''Oop''>\n    ^self oopAt: m i: 3\n  ]')
      #('meth-code' '%M class >> methCode: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    <returns: ''Oop''>\n    ^self oopAt: m i: 4\n  ]')
      #('meth-sel' '%M class >> methSel: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    <returns: ''Oop''>\n    ^self oopAt: m i: 5\n  ]')
      #('meth-owner' '%M class >> methOwner: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    <returns: ''Oop''>\n    ^self oopAt: m i: 6\n  ]')
      #('meth-prim' '%M class >> methPrim: m [\n    <inline>\n    <arg: #m type: ''Oop''>\n    ^self intVal: (self oopAt: m i: 7)\n  ]')
      #('fits-int?' '%M class >> isFitsInt: r [\n    <inline>\n    ^((r << 1) >> 1) = r\n  ]')
      #('frozen?' '%M class >> isFrozen: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^(self isPtr: o) and: [(Memory at: o + 16) bitAnd: 8]\n  ]')
      #('fwd-replaced?' '%M class >> isFwdReplaced: v [\n    <inline>\n    <arg: #v type: ''Oop''>\n    ^(self isPtr: v) and: [(Memory at: v + 16) bitAnd: 32]\n  ]')
      #('young?' '%M class >> isYoung: v [\n    <inline>\n    <arg: #v type: ''Oop''>\n    ^(v >= (Lisp at: ''nur-lo'')) and: [(v < (Lisp at: ''nur-hi'')) and: [self isPtr: v]]\n  ]')
      #('fwd' '%M class >> fwd: v [\n    <inline>\n    <arg: #v type: ''Oop''>\n    <returns: ''Oop''>\n    ^(Lisp at: ''fwd-live'') ifTrue: [(Lisp call: ''fwd-chase'' with: v) as: ''Oop''] ifFalse: [v]\n  ]')
      #('barrier!' '%M class >> barrier: o [\n    <inline>\n    <arg: #o type: ''Oop''>\n    ^((Memory at: o + 16) bitAnd: 72) ifTrue: [Lisp call: ''barrier-hit!'' with: o] ifFalse: [0]\n  ]')
      #('oop-at-put!' '%M class >> oopAtPut: o i: i v: v [\n    <inline>\n    <barrier>\n    <arg: #o type: ''Oop''>\n    <arg: #v type: ''Oop''>\n    | p |\n    p := o + (24 + (8 * i)).\n    Memory at: p put: v.\n    ^Lisp call: ''wb-at!'' with: o with: p with: v\n  ]')
    ) do: [:p | d at: (p at: 1) put: (p at: 2)].
    ^d
  ]
  typedHelper: name selector: sel [
    | text |
    text := self class replace: '%M' with: module in: (self class typedHelpers at: name).
    text := self class replace: '\n' with: (String with: Character nl) in: text.
    (text includesSubstring: '>> ' , (self class keywordsOf: sel) first) ifFalse: [^SysLispError new signal: name , ' : sélecteur ' , sel].
    ^'  ' , text
  ]
  returnsOnlyAtTheEnd: stmts [
    stmts isEmpty ifTrue: [^true].
    ^(stmts inject: 0 into: [:n :st | n + (st count: [:c | c = $^])]) = 1 and: [stmts last first = $^]
  ]
  header: sel params: ps [
    | parts s |
    ps isEmpty ifTrue: [^sel].
    parts := SysLispTranslator keywordsOf: sel.
    s := WriteStream on: String new.
    parts doWithIndex: [:p :k | k > 1 ifTrue: [s space]. s nextPutAll: p; nextPutAll: ': '; nextPutAll: (ps at: k)].
    ^s contents
  ]
  SysLispTranslator class >> reservedNames [
    ^#('self' 'super' 'nil' 'true' 'false' 'thisContext' 'Memory' 'Sys' 'Float' 'Lisp')
  ]
  "noms affectés par set!, inc!, dec! (sans tenir compte des portées : prudent)"
  symbolsAssignedIn: x into: aSet [
    x isArray ifFalse: [^self].
    (x size >= 2 and: [(x first == #'set!' or: [x first == #'inc!' or: [x first == #'dec!']]) and: [(x at: 2) isSymbol]])
      ifTrue: [aSet add: (x at: 2)].
    x do: [:e | self symbolsAssignedIn: e into: aSet]
  ]
  fresh: aSymbol [
    | base n k |
    base := self class identifierFor: aSymbol asString.
    base first isUppercase ifTrue: [base := base first asLowercase asString , (base copyFrom: 2 to: base size)].
    n := base. k := 1.
    [used includes: n] whileTrue: [k := k + 1. n := base , k printString].
    used add: n.
    ^n
  ]
  seq: forms [
    | flat |
    flat := OrderedCollection new.
    forms do: [:f | (f first == #seq) ifTrue: [flat addAll: (f at: 2); add: (f at: 3)] ifFalse: [flat add: f]].
    flat size = 1 ifTrue: [^flat first].
    ^{#seq. (flat copyFrom: 1 to: flat size - 1) asArray. flat last}
  ]
  body: forms [
    forms isEmpty ifTrue: [^{#lit. 0}].
    ^self seq: (forms collect: [:f | self resolve: f]) asArray
  ]
  refuse: x because: why [ ^SysLispError new signal: why , ' : ' , (self class print: x) ]
  "--- résolution d'une forme"
  resolve: x [
    x isInteger ifTrue: [^{#lit. x}].
    (x isKindOf: Character) ifTrue: [^{#chr. x}].
    x isSymbol ifTrue: [^self name: x].
    x isString ifTrue: [^{#str. x}].
    (x isArray and: [x notEmpty and: [x first isSymbol]]) ifFalse: [^self refuse: x because: 'forme inconnue'].
    ^self form: x
  ]
  name: s [
    | n |
    (scope includesKey: s) ifTrue: [^{#var. scope at: s}].
    n := s asString.
    (selectors includesKey: n) ifTrue: [^{#fn. selectors at: n}].
    (folded includes: n) ifTrue: [^{#const. self constantFor: n}].
    (lispEnv globalNamed: n) notNil ifTrue: [^{#lglobal. n}].
    (lispEnv functionNamed: n) notNil ifTrue: [^{#lfn. n}].
    ^self refuse: s because: 'nom inconnu'
  ]
  "une globale pliée par le Lisp devient une fonction <constant> du module"
  "un invariant du runtime (inv-…, 17-invariants.lisp) est plié par le Lisp tant qu'il tient : il
   devient une fonction <inline> <invariant: 'inv-…'> qui rend 1, pliée de même ; à la rupture,
   RuntimeInvariant>>break: remet ses dépendants (SysRuntime invariantDependents) sur leur Lisp
   d'origine, qui lit le drapeau"
  constantFor: n [
    | sel |
    sel := self class identifierFor: n.
    (n asString startsWith: 'inv-') ifTrue: [constants at: sel put: {#invariant. n asString}. ^sel].
    constants at: sel put: (lispEnv globalNamed: n) value.
    ^sel
  ]
  form: x [
    | h args |
    h := x first. args := x copyFrom: 2 to: x size.
    (macros notNil and: [macros includesKey: h]) ifTrue: [^self resolve: (self expand: x)].
    h == #begin ifTrue: [^self body: args].
    h == #let ifTrue: [^self let: x].
    h == #'set!' ifTrue: [^self set: (args at: 1) to: (self resolve: (args at: 2)) form: x].
    h == #if ifTrue: [
      args size = 2 ifTrue: [^self test: (self resolve: args first) in: [:t | {#if2. t. self resolve: (args at: 2)}]].
      args size = 3 ifTrue: [^self test: (self resolve: args first) in: [:t | {#if. t. self resolve: (args at: 2). self resolve: (args at: 3)}]].
      ^self refuse: x because: 'if à 2 ou 3 arguments'].
    h == #cond ifTrue: [^self cond: args].
    h == #when ifTrue: [^{#if2. self resolve: args first. self body: (args copyFrom: 2 to: args size)}].
    h == #unless ifTrue: [^{#if. self resolve: args first. {#lit. 0}. self body: (args copyFrom: 2 to: args size)}].
    h == #while ifTrue: [^{#while. self resolve: args first. ((args copyFrom: 2 to: args size) collect: [:f | self resolve: f]) asArray}].
    h == #dotimes ifTrue: [^self dotimes: x].
    h == #'inc!' ifTrue: [^self set: args first to: (self resolve: {#+. args first. 1}) form: x].
    h == #'dec!' ifTrue: [^self set: args first to: (self resolve: {#-. args first. 1}) form: x].
    h == #and ifTrue: [^self logic: #and args: args].
    h == #or ifTrue: [^self logic: #or args: args].
    h == #not ifTrue: [^{#not. self resolve: args first}].
    h == #return ifTrue: [^{#ret. args isEmpty ifTrue: [{#lit. 0}] ifFalse: [self resolve: args first]}].
    h == #case ifTrue: [^self case: x].
    "(sizeof s) : taille en octets de la structure s du Lisp, un littéral"
    h == #sizeof ifTrue: [ | st |
      st := (args size = 1 and: [args first isSymbol]) ifTrue: [lispEnv structNamed: args first asString].
      st isNil ifTrue: [^self refuse: x because: 'structure inconnue'].
      ^{#lit. st size}].
    h == #trap ifTrue: [(args size = 1 and: [args first isInteger]) ifFalse: [^self refuse: x because: 'trap demande un entier littéral']. ^{#trap. args first}].
    h == #call ifTrue: [^self indirect: x].
    (#(#'+?' #'-?' #'*?') includes: h) ifTrue: [
      ^{#ovf. (h asString copyFrom: 1 to: 1). self resolve: args first. self resolve: (args at: 2). self resolve: (args at: 3)}].
    (operators includesKey: h) ifTrue: [^self operator: x].
    (#(#load #store #aref #'aset!') includes: h) ifTrue: [^self memory: x].
    (intrinsics includesKey: h) ifTrue: [^self intrinsic: x].
    ^self call: x
  ]
  "let : valeurs calculées dans la portée d'avant, puis noms liés (comme let_form du Lisp)"
  let: x [
    | binds inits saved out |
    (x size >= 2 and: [(x at: 2) isArray]) ifFalse: [^self refuse: x because: 'let demande une liste de liaisons'].
    binds := x at: 2.
    inits := binds collect: [:b |
      (b isArray and: [b size = 2 and: [b first isSymbol]]) ifFalse: [^self refuse: b because: 'liaison (nom valeur)'].
      self resolve: (b at: 2)].
    "une vraie copie : Dictionary>>copy partage son stockage"
    saved := Dictionary new.
    scope keysAndValuesDo: [:k :v | saved at: k put: v].
    out := OrderedCollection new.
    binds doWithIndex: [:b :k | | v |
      v := self fresh: b first.
      temps add: v.
      scope at: b first put: v.
      out add: (self assign: v value: (inits at: k))].
    (x copyFrom: 3 to: x size) do: [:f | out add: (self resolve: f)].
    scope := saved.
    ^self seq: out asArray
  ]
  "affectation d'un local : une valeur qui est une suite (let en position de valeur, (let ((m (let …))) …))
   devient ses instructions puis l'affectation de sa dernière valeur (même ordre d'évaluation)"
  assign: v value: e [
    e first == #seq ifTrue: [^self seq: (e at: 2) , {self assign: v value: (e at: 3)}].
    ^{#setv. v. e}
  ]
  set: s to: e form: x [
    | n |
    s isSymbol ifFalse: [^self refuse: x because: 'set! d''un nom'].
    (scope includesKey: s) ifTrue: [^self assign: (scope at: s) value: e].
    n := s asString.
    (folded includes: n) ifTrue: [^self refuse: x because: 'globale pliée par le Lisp'].
    (lispEnv globalNamed: n) notNil ifTrue: [^{#setg. n. e}].
    ^self refuse: x because: 'nom inconnu'
  ]
  cond: clauses [
    | c |
    clauses isEmpty ifTrue: [^{#lit. 0}].
    c := clauses first.
    (c isArray and: [c size >= 2]) ifFalse: [^self refuse: c because: 'clause (test expression…)'].
    c first == #else ifTrue: [^self body: (c copyFrom: 2 to: c size)].
    clauses size = 1 ifTrue: [^self test: (self resolve: c first) in: [:t | {#if2. t. self body: (c copyFrom: 2 to: c size)}]].
    ^self test: (self resolve: c first) in: [:t | {#if. t. self body: (c copyFrom: 2 to: c size). self cond: (clauses copyFrom: 2 to: clauses size)}]
  ]
  "un test qui est une suite ((cond ((begin (set! g x) (f)) …))) : ses instructions avant le si"
  test: c in: aBlock [
    c first == #seq ifTrue: [^{#seq. c at: 2. self test: (c at: 3) in: aBlock}].
    ^aBlock value: c
  ]
  "(dotimes (i n) corps…) : (let ((i 0)) (while (< i n) corps… (set! i (+ i 1)))), n relu à chaque tour"
  dotimes: x [
    | spec |
    spec := x at: 2.
    (spec isArray and: [spec size = 2 and: [spec first isSymbol]]) ifFalse: [^self refuse: x because: 'dotimes (i n)'].
    ^self let: {#let. {{spec first. 0}}. {#while. {#<. spec first. spec at: 2}} , (x copyFrom: 3 to: x size) , {{#'set!'. spec first. {#+. spec first. 1}}}}
  ]
  logic: op args: args [
    args isEmpty ifTrue: [^{#lit. op == #and ifTrue: [1] ifFalse: [0]}].
    args size = 1 ifTrue: [^self resolve: args first].
    ^self logic: op of: (args collect: [:a | self resolve: a]) asArray
  ]
  "un opérande qui est une suite ((and a (let …) b)) : ses instructions passent dans le bloc de
   l'opérande, qui porte aussi la suite de la chaîne ; le premier opérande d'une chaîne n'est pas
   dans un bloc : la suite entière est alors une suite (instructions, puis la chaîne)"
  logic: op of: rs [
    | i |
    rs size = 1 ifTrue: [^rs first].
    i := (1 to: rs size) detect: [:k | (rs at: k) first == #seq] ifNone: [0].
    i = 0 ifTrue: [^{op. rs}].
    i = 1 ifTrue: [^{#seq. rs first at: 2. self logic: op of: {rs first at: 3} , (rs copyFrom: 2 to: rs size)}].
    ^{op. (rs copyFrom: 1 to: i - 1) , {{#seq. (rs at: i) at: 2. self logic: op of: {(rs at: i) at: 3} , (rs copyFrom: i + 1 to: rs size)}}}
  ]
  case: x [
    | clauses other |
    other := {#none}.
    clauses := OrderedCollection new.
    (x copyFrom: 3 to: x size) do: [:c |
      (c isArray and: [c size >= 2]) ifFalse: [^self refuse: c because: 'clause de case'].
      c first == #else
        ifTrue: [other := self body: (c copyFrom: 2 to: c size)]
        ifFalse: [
          (c first isArray and: [c first allSatisfy: [:k | k isInteger or: [k isKindOf: Character]]])
            ifFalse: [^self refuse: c because: 'clés de case : liste d''entiers littéraux'].
          clauses add: {(c first collect: [:k | k isInteger ifTrue: [k] ifFalse: [k value]]) asArray. self body: (c copyFrom: 2 to: c size)}]].
    ^{#case. self resolve: (x at: 2). clauses asArray. other}
  ]
  "(call f a…) : f doit être un local ; sinon il passe par un temporaire"
  indirect: x [
    | f args t |
    f := self resolve: (x at: 2).
    args := ((x copyFrom: 3 to: x size) collect: [:a | self resolve: a]) asArray.
    f first == #var ifTrue: [^{#call. f at: 2. args}].
    t := self fresh: #fn.
    temps add: t.
    ^{#seq. {{#setv. t. f}}. {#call. t. args}}
  ]
  SysLispTranslator class >> operators [
    | d a |
    d := Dictionary new.
    a := #('+' '+' '-' '-' '*' '*' '/' 'quo:' 'mod' 'rem:' '&' 'bitAnd:' '|' 'bitOr:' '^' 'bitXor:' '<<' '<<' '>>' '>>' '>>>' '>>>'
      '=' '=' '!=' '~=' '<' '<' '<=' '<=' '>' '>' '>=' '>=').
    1 to: a size by: 2 do: [:k | d at: (a at: k) asSymbol put: (a at: k + 1)].
    ^d
  ]
  "(+ a b c) : ((a + b) + c) ; (- x) : x negated"
  operator: x [
    | op args r |
    op := operators at: x first.
    args := ((x copyFrom: 2 to: x size) collect: [:a | self resolve: a]) asArray.
    (x first == #- and: [args size = 1]) ifTrue: [^{#un. 'negated'. args first}].
    args size < 2 ifTrue: [^self refuse: x because: 'opérateur à deux arguments au moins'].
    (args size > 2 and: [(#('+' '*' '&' '|' '^' '-') includes: x first asString) not]) ifTrue: [^self refuse: x because: 'opérateur à deux arguments'].
    r := args first.
    (args copyFrom: 2 to: args size) do: [:a | r := {#op. op. r. a}].
    ^r
  ]
  SysLispTranslator class >> widths [ ^#(#u8 #i8 #u16 #i16 #u32 #i32 #u64 #i64) ]
  SysLispTranslator class >> widthSize: w [ ^#(1 1 2 2 4 4 8 8) at: (self widths indexOf: w) ]
  memory: x [
    | h args w addr |
    h := x first. args := x copyFrom: 2 to: x size.
    w := nil.
    (args notEmpty and: [args first isSymbol and: [self class widths includes: args first]]) ifTrue: [w := args first. args := args copyFrom: 2 to: args size].
    (h == #aref or: [h == #'aset!']) ifTrue: [| n i |
      args size < 2 ifTrue: [^self refuse: x because: 'aref : base et indice'].
      n := w isNil ifTrue: [8] ifFalse: [self class widthSize: w].
      i := self resolve: (args at: 2).
      addr := {#op. '+'. self resolve: args first. n = 1 ifTrue: [i] ifFalse: [{#op. '*'. i. {#lit. n}}]}.
      args := args copyFrom: 3 to: args size]
    ifFalse: [
      args isEmpty ifTrue: [^self refuse: x because: 'adresse attendue'].
      addr := self resolve: args first.
      args := args copyFrom: 2 to: args size].
    (h == #load or: [h == #aref]) ifTrue: [
      args isEmpty ifFalse: [^self refuse: x because: 'trop d''arguments'].
      ^{#prim. 'Memory'. w isNil ifTrue: ['at:'] ifFalse: [w , 'At:']. {addr}}].
    args size = 1 ifFalse: [^self refuse: x because: 'une valeur à écrire'].
    ^{#prim. 'Memory'. w isNil ifTrue: ['at:put:'] ifFalse: [w , 'At:put:']. {addr. self resolve: args first}}
  ]
  "nom Lisp -> {receveur. sélecteur. ordre des arguments (indices dans la forme Lisp)}"
  SysLispTranslator class >> intrinsics [
    | d a |
    d := Dictionary new.
    a := #(#'mem-copy!' 'Memory' 'copyTo:from:count:' #(1 2 3)
      #'mem-fill!' 'Memory' 'fill:words:with:' #(1 2 3)
      #'mem-cmp' 'Memory' 'compare:with:count:' #(1 2 3)
      #'mem-find' 'Memory' 'in:count:find:count:' #(1 2 3 4)
      #'mem-hash' 'Memory' 'hash:count:' #(1 2)
      #'str-len' 'Memory' 'stringLength:' #(1)
      #'atomic-cas!' 'Memory' 'at:compareAndSwap:with:' #(1 2 3)
      #'atomic-swap!' 'Memory' 'at:atomicSwap:' #(1 2)
      #'atomic-add!' 'Memory' 'at:atomicAdd:' #(1 2)
      #'heap-base' 'Memory' 'heapBase' #()
      #'heap-end' 'Memory' 'heapEnd' #()
      #'frame-pointer' 'Memory' 'framePointer' #()
      #sys 'Sys' 'op:p1:l1:p2:l2:' #(1 2 3 4 5)
      #clock 'Sys' 'clock' #()
      #idle 'Sys' 'idle:' #(1)
      #'idle-quiet' 'Sys' 'idleQuiet:' #(1)
      #'input-ready' 'Sys' 'inputReady' #()
      #sti 'Sys' 'enableInterrupts' #()
      #cli 'Sys' 'disableInterrupts' #()
      #raise 'Sys' 'raise:' #(1)
      #'set-handler' 'Sys' 'handler:at:' #(2 1)
      #'set-irq-key' 'Sys' 'interruptKey:' #(1)
      #'set-quantum' 'Sys' 'quantum:' #(1)
      #print 'Sys' 'print:' #(1)
      #putchar 'Sys' 'putChar:' #(1)
      #readkey 'Sys' 'readKey' #()
      #flush 'Sys' 'flush' #()
      #termsize 'Sys' 'terminalSize' #()
      #'f+' 'Float' 'add:to:' #(1 2)
      #'f-' 'Float' 'subtract:from:' #(2 1)
      #'f*' 'Float' 'multiply:by:' #(1 2)
      #'f/' 'Float' 'divide:by:' #(1 2)
      #fneg 'Float' 'negated:' #(1)
      #'f<' 'Float' 'less:than:' #(1 2)
      #'f<=' 'Float' 'lessOrEqual:than:' #(1 2)
      #'f=' 'Float' 'equal:to:' #(1 2)
      #'int->float' 'Float' 'fromInteger:' #(1)
      #'float->int' 'Float' 'truncated:' #(1)
      #fmath 'Float' 'math:of:' #(1 2)
      #fbin 'Float' 'binary:of:and:' #(1 2 3)
      #'float->text' 'Float' 'print:into:' #(1 2)
      #'text->float' 'Float' 'read:count:' #(1 2)).
    1 to: a size by: 4 do: [:k | d at: (a at: k) put: {a at: k + 1. a at: k + 2. a at: k + 3}].
    ^d
  ]
  intrinsic: x [
    | spec args |
    spec := intrinsics at: x first.
    args := x copyFrom: 2 to: x size.
    args size = (spec at: 3) size ifFalse: [^self refuse: x because: x first , ' prend ' , (spec at: 3) size printString , ' arguments'].
    "l'ordre d'évaluation est celui du Lisp : le compilateur évalue Float subtract:from:, Sys handler:at:
     et Sys op:… dans l'ordre de la forme Lisp"
    ^{#prim. spec first. spec at: 2. ((spec at: 3) collect: [:k | self resolve: (args at: k)]) asArray}
  ]
  "accesseur d'une structure du Lisp, (vec-len v) ou (set-vec-len! v n) : le Lisp le compile en
   accès à la mémoire, la forme équivalente (load/store au décalage du champ) est traduite ; nil si
   ce n'en est pas un"
  structAccess: x [
    | n setter base k |
    n := x first asString.
    setter := (n startsWith: 'set-') and: [n last = $!].
    base := setter ifTrue: [n copyFrom: 5 to: n size - 1] ifFalse: [n].
    k := 0.
    [k := base indexOf: $- startingAt: k + 1. k > 0] whileTrue: [ | st field |
      st := lispEnv structNamed: (base copyFrom: 1 to: k - 1).
      st notNil ifTrue: [
        field := st fields detect: [:f | f name = (base copyFrom: k + 1 to: base size)] ifNone: [nil].
        field notNil ifTrue: [ | addr |
          addr := {#+. x at: 2. field offset}.
          field isStruct ifTrue: [^setter ifTrue: [nil] ifFalse: [x size = 2 ifTrue: [addr] ifFalse: [nil]]].
          setter ifTrue: [x size = 3 ifFalse: [^nil].
            ^field type = 'i64' ifTrue: [{#store. addr. x at: 3}] ifFalse: [{#store. field type asSymbol. addr. x at: 3}]].
          x size = 2 ifFalse: [^nil].
          ^field type = 'i64' ifTrue: [{#load. addr}] ifFalse: [{#load. field type asSymbol. addr}]]]].
    ^nil
  ]
  "appel d'une fonction : du module (self), ou du Lisp (Lisp call:, 6 arguments au plus)"
  call: x [
    | n args f |
    n := x first asString.
    args := ((x copyFrom: 2 to: x size) collect: [:a | self resolve: a]) asArray.
    (selectors includesKey: n) ifTrue: [| d |
      d := definitions detect: [:e | (self nameOf: e) = n].
      (d at: 2) size - 1 = args size ifFalse: [^self refuse: x because: n , ' prend ' , ((d at: 2) size - 1) printString , ' arguments'].
      ^{#self. selectors at: n. args}].
    f := lispEnv functionNamed: n.
    f isNil ifTrue: [ | acc |
      acc := self structAccess: x.
      acc notNil ifTrue: [^self resolve: acc].
      ^self refuse: x because: 'fonction inconnue (macro, accesseur de structure ou forme non traduite)'].
    f params size = args size ifFalse: [^self refuse: x because: n , ' prend ' , f params size printString , ' arguments'].
    args size > 6 ifTrue: [^self refuse: x because: 'Lisp call: prend 6 arguments au plus'].
    ^{#lcall. n. args}
  ]
]

"--- coexistence : réglage par module"
SysCompiler extend [
  "mode d'un module : #lisp (les fonctions Lisp d'origine) ou #smalltalk (renvois vers les
   traductions installées) ; les fonctions qui ont <lisp: 'nom'>"
  "le mode se lit dans le runtime (la fonction Lisp est-elle le renvoi ?), pas dans ce compilateur :
   un autre compilateur peut défaire un réglage posé au chargement du noyau"
  use: aSymbol for: aModuleName [
    | fs todo |
    (aSymbol == #lisp or: [aSymbol == #smalltalk]) ifFalse: [^SysCompileError new signal: 'mode : #lisp ou #smalltalk'].
    fs := self switchableFunctionsOf: aModuleName.
    "tout est vérifié avant de rien changer : un réglage se fait en entier ou pas du tout"
    self checkForwarding: fs.
    originals isNil ifTrue: [originals := Dictionary new].
    todo := fs reject: [:f | (self isForwarding: f) = (aSymbol == #smalltalk)].
    "le code d'un module qui a plié un invariant rompu ne revient pas : ses dépendants restent en Lisp"
    aSymbol == #smalltalk ifTrue: [| broken |
      broken := SysRuntime brokenInvariantDependents.
      todo := todo reject: [:f | broken includes: f lispName]].
    todo isEmpty ifTrue: [^self].
    self load: (todo collect: [:f | f -> (aSymbol == #smalltalk ifTrue: [self forwarderOf: f] ifFalse: [self lispSourceOf: f])]) lisp: aSymbol == #lisp
  ]
  forwarderOf: f [
    | mirror |
    mirror := LispEnvironment runtime functionNamed: f lispName.
    (originals includesKey: f lispName) ifFalse: [originals at: f lispName put: mirror source].
    ^self forwarderFor: f named: f lispName params: mirror params
  ]
  lispSourceOf: f [
    ^originals at: f lispName ifAbsent: [self bootSourceOf: f lispName forwarder: (LispEnvironment runtime functionNamed: f lispName) source]
  ]
  "une unité par fichier, chaque définition à la ligne de celle qu'elle remplace : une seule
   compilation, et les fonctions qui en inlinaient plusieurs ne sont recompilées qu'une fois"
  "(le Lisp d'origine d'une fonction de l'objet de l'amorçage reprend la position de sa définition
   remplacée, (lisp) NOM, dans son fichier Lisp)"
  load: pairs lisp: toLisp [
    | byFile env |
    env := LispEnvironment runtime.
    byFile := Dictionary new.
    pairs do: [:p | | m |
      m := env functionNamed: p key lispName.
      m isNil ifTrue: [^SysCompileError new signal: 'fonction Lisp inconnue : ' , p key lispName].
      toLisp ifTrue: [m := (env functionNamed: '(lisp) ' , p key lispName) ifNil: [m]].
      (byFile at: m fileName ifAbsentPut: [OrderedCollection new]) add: m line -> p value].
    byFile keysAndValuesDo: [:file :defs | | sorted text line first |
      sorted := defs asSortedCollection: [:a :b | a key <= b key].
      first := sorted first key.
      text := WriteStream on: String new.
      line := first.
      sorted do: [:d |
        [line < d key] whileTrue: [text nl. line := line + 1].
        text nextPutAll: d value; nl.
        line := line + (d value count: [:ch | ch = Character nl]) + 1].
      env load: text contents named: file line: first]
  ]
  "les fonctions qu'un réglage change : pas une petite fonction d'un module du runtime que l'objet
   de l'amorçage laisse en Lisp (le Lisp l'inline : un appel coûterait ce que l'inlining épargnait)"
  switchableFunctionsOf: aModuleName [
    | env |
    (SysRuntime isBooted and: [SysRuntime moduleNames includes: aModuleName asSymbol])
      ifFalse: [^self forwardedFunctionsOf: aModuleName].
    env := LispEnvironment runtime.
    ^(self forwardedFunctionsOf: aModuleName) select: [:f |
      (env functionNamed: '(lisp) ' , f lispName) notNil or: [(self isForwarding: f)]]
  ]
  forwardedFunctionsOf: aModuleName [
    | m |
    m := self loadedModules at: aModuleName asSymbol ifAbsent: [nil].
    m isNil ifTrue: [^SysCompileError new signal: 'module non installé : ' , aModuleName].
    ^((m functions values select: [:f | f lispName notNil]) asSortedCollection: [:a :b | a selector <= b selector]) asArray
  ]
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
  "#smalltalk quand chaque fonction Lisp du module est le renvoi vers sa traduction"
  modeOf: aModuleName [
    | fs |
    fs := self switchableFunctionsOf: aModuleName.
    ^(fs notEmpty and: [fs allSatisfy: [:f | self isForwarding: f]]) ifTrue: [#smalltalk] ifFalse: [#lisp]
  ]
  "en Smalltalk : le transfert vers le module, ou le code de l'objet de l'amorçage (étape 6), dont
   la fonction est définie dans le source de son module (boot/Module)"
  isForwarding: f [
    | mirror |
    mirror := LispEnvironment runtime functionNamed: f lispName.
    mirror isNil ifTrue: [^false].
    mirror fileName = ('boot/' , f module name asString) ifTrue: [^true].
    ^mirror source = (self forwarderFor: f named: f lispName params: mirror params)
  ]
  "la plus ancienne définition du nom qui n'est pas le renvoi (celle du runtime au démarrage)"
  "la définition Lisp d'origine : celle que l'objet de l'amorçage a remplacée ((lisp) NOM, sans code),
   sinon la plus ancienne qui n'est pas le transfert"
  bootSourceOf: name forwarder: aString [
    | replaced |
    replaced := LispEnvironment runtime functionNamed: '(lisp) ' , name.
    replaced notNil ifTrue: [^replaced source].
    LispEnvironment runtime functions do: [:g | (g name = name and: [g source ~= aString]) ifTrue: [^g source]].
    ^SysCompileError new signal: 'source Lisp d''origine introuvable : ' , name
  ]
  "(define (u8-size c) (SysUnicode>>size: c)) : le Lisp recompile aussi les fonctions qui l'inlinaient"
  forwarderFor: f named: name params: params [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: '(define ('; nextPutAll: name.
    params do: [:p | s space; nextPutAll: p].
    s nextPutAll: ') ('; nextPutAll: f module name; nextPutAll: '>>'; nextPutAll: f selector.
    params do: [:p | s space; nextPutAll: p].
    s nextPutAll: '))'.
    ^s contents
  ]
  "source Lisp d'origine d'une fonction passée en Smalltalk système par ce compilateur (nil sinon)"
  originalSourceOf: aLispName [ ^originals isNil ifTrue: [nil] ifFalse: [originals at: aLispName ifAbsent: [nil]] ]
]

"oracle : la fonction Lisp et sa traduction comparées sur des entrées générées par une expression
 Lisp de l'indice i ; après chaque appel, le résultat, les globales nommées et une expression des
 effets (lecture de la mémoire écrite) sont comparés. Rend nil, ou le premier indice en écart."
Object subclass: SysLispOracle [
  SysLispOracle class >> compare: aLispName with: aFunctionName count: n arguments: argExprs [
    ^self compare: aLispName with: aFunctionName count: n arguments: argExprs globals: #() effect: '0' setup: '0'
  ]
  "setup : expression Lisp évaluée avant chaque appel (remise de l'état) ; effect : valeur comparée
   après chaque appel"
  SysLispOracle class >> compare: aLispName with: aFunctionName count: n arguments: argExprs globals: globalNames effect: effectExpr setup: setupExpr [
    | s args r |
    s := WriteStream on: String new.
    args := WriteStream on: String new.
    argExprs doWithIndex: [:e :k | args nextPutAll: ' a'; print: k].
    s nextPutAll: '(let ((i 0) (bad -1) (r1 0) (r2 0) (e1 0) (e2 0)'.
    argExprs doWithIndex: [:e :k | s nextPutAll: ' (a'; print: k; nextPutAll: ' 0)'].
    globalNames doWithIndex: [:g :k | s nextPutAll: ' (g'; print: k; nextPutAll: ' 0)'].
    s nextPutAll: ') (while (and (< i '; print: n; nextPutAll: ') (< bad 0))'.
    argExprs doWithIndex: [:e :k | s nextPutAll: ' (set! a'; print: k; nextPutAll: ' '; nextPutAll: e; nextPutAll: ')'].
    s nextPutAll: ' '; nextPutAll: setupExpr.
    s nextPutAll: ' (set! r1 ('; nextPutAll: aLispName; nextPutAll: args contents; nextPutAll: '))'.
    s nextPutAll: ' (set! e1 '; nextPutAll: effectExpr; nextPutAll: ')'.
    globalNames doWithIndex: [:g :k | s nextPutAll: ' (set! g'; print: k; nextPutAll: ' '; nextPutAll: g; nextPutAll: ')'].
    s nextPutAll: ' '; nextPutAll: setupExpr.
    s nextPutAll: ' (set! r2 ('; nextPutAll: aFunctionName; nextPutAll: args contents; nextPutAll: '))'.
    s nextPutAll: ' (set! e2 '; nextPutAll: effectExpr; nextPutAll: ')'.
    s nextPutAll: ' (if (or (!= r1 r2) (!= e1 e2)'.
    globalNames doWithIndex: [:g :k | s nextPutAll: ' (!= g'; print: k; nextPutAll: ' '; nextPutAll: g; nextPutAll: ')'].
    s nextPutAll: ') (set! bad i)) (set! i (+ i 1))) bad)'.
    r := LispEnvironment runtime evaluate: s contents.
    ^r < 0 ifTrue: [nil] ifFalse: [r]
  ]
]
"requires: Array Character Dictionary Error Grammar LispEnvironment Object OrderedCollection Set String SysCompileError SysCompiler SysEnvironment SysRuntime WriteStream"
Eval [ SysLispReader compileGrammar. SysLispWriter compileGrammar ]
