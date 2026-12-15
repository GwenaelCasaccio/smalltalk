"Migration des images, étape 7 (#78) : migrations qui demandent la sémantique du code, sur le système
 entier écrit. La fonction de hachage des chaînes change (l'image est d'abord rangée pour une autre,
 FNV, comme l'image d'un runtime d'avant) : l'outil recalcule les tables du noyau, la simulation donne
 le hachage des clés qui ont le leur, le reste est différé ; un cache est recalculé par le code de
 l'image simulé ; deux actions différées, l'une interrompue, l'autre en échec, faites au premier
 démarrage puis refaites au suivant. Après l'import, toutes les tables retrouvent toutes leurs clés."
Object subclass: ImgKey [
  | n |
  ImgKey class >> n: k [ ^self new setN: k ]
  setN: k [ n := k ]
  n [ ^n ]
  = other [ ^other class == self class and: [n = other n] ]
  hash [ ^n \\ 7 ]
]
Object subclass: ImgCache [
  | words total |
  setWords: w [ words := w. total := 0 ]
  total [ ^total ]
  "recalcul simulé : somme des tailles"
  rebuild [ | t | t := 0. 1 to: words size do: [:i | t := t + (words at: i) size]. total := t ]
]
Object subclass: ImgJob [
  | runs |
  runs [ ^runs ]
  "interrompue la première fois (processus terminé au milieu)"
  step [ runs := (runs ifNil: [0]) + 1. runs = 1 ifTrue: [Processor activeProcess terminate]. ^runs ]
]
Object subclass: ImgFlaky [
  | tries |
  tries [ ^tries ]
  step [ tries := (tries ifNil: [0]) + 1. tries = 1 ifTrue: [^self error: 'not yet']. ^tries ]
]
Object subclass: ImgCheck [
  "toutes les tables de hachage du système retrouvent toutes leurs clés : nombre de tables en défaut"
  ImgCheck class >> badDictionaries [
    ^(Dictionary allInstances , IdentityDictionary allInstances) inject: 0 into: [:n :d | (self isGood: d) ifTrue: [n] ifFalse: [n + 1]]
  ]
  ImgCheck class >> isGood: d [ d keysDo: [:k | (d includesKey: k) ifFalse: [^false]]. ^true ]
]
Eval [
  | strings keyed |
  strings := Dictionary new.
  1 to: 300 do: [:i | strings at: 'key' , i printString put: i].
  keyed := Dictionary new.
  1 to: 40 do: [:i | keyed at: (ImgKey n: i) put: i * i].
  Smalltalk at: #ImgData put: {strings. (1 to: 100) inject: Set new into: [:s :i | s add: 'w' , i printString; yourself]. keyed.
    ImgCache new setWords: #('alpha' 'beta' 'gamma'); yourself. ImgJob new. ImgFlaky new}.
  Smalltalk at: #ImgPhase2 put: '
    Transcript showCr: ''second start: '' , (ImageDeferred report collect: [:a | {a at: 1. a at: 2. a at: 3}]) printString.
    Transcript showCr: ''runs: '' , (ImgData at: 5) runs printString , '' '' , (ImgData at: 6) tries printString.
    true'.
  Fs mkdir: '/sem'.
  ImageWriter snapshot writeTo: '/sem/a.stimage'
]
Eval [
  | fnv e r d found res log steps |
  fnv := [:bytes | | h | h := 2166136261. bytes do: [:c | h := ((h bitXor: c value) * 16777619) bitAnd: 4294967295]. h bitAnd: 1073741823].
  "une image rangée pour une autre fonction de hachage des chaînes"
  e := ImageEditor on: (ImageHeap read: '/sem/a.stimage').
  e rehashCollections: fnv.
  e writeTo: '/sem/b.stimage'.
  e := ImageEditor on: (ImageHeap read: '/sem/b.stimage').
  r := ImageRehasher on: e.
  d := e field: 1 of: (e field: 2 of: (e globalAssociationNamed: 'ImgData')).
  found := ((1 to: 300) select: [:i | | k |
    k := (e fieldsOf: (e field: 1 of: d)) detect: [:w | (e isPointer: w) and: [(e formatOf: w) = 1 and: [(e bytesOf: w) = ('key' , i printString)]]] ifNone: [nil].
    k notNil and: [(r lookup: k in: d) notNil]]) size.
  Transcript showCr: 'found with the runtime hash before: ' , (found < 300) printString.
  "le changelog de l'étape : tables recalculées, cache simulé, actions différées"
  log := ImageChangelog fromText: 'step 0 1 semantics
rehash collections
simulate instances ImgCache rebuild
defer instances ImgJob step jobs
defer instances ImgFlaky step flaky'.
  res := log migrate: '/sem/b.stimage' to: '/sem/c.stimage'.
  Transcript showCr: 'steps: ' , res size printString.
  "dernière écriture : les lignes de l'étape (le nombre de tables dépend du noyau)"
  steps := (ImageJournal of: (ImageFile read: '/sem/c.stimage')) linesAt: 'step'.
  Transcript showCr: ((steps select: [:l | l startsWith: 'rehash collections simulated']) last copyFrom: 1 to: 30).
  (steps select: [:l | (l startsWith: 'simulate ') or: [(l startsWith: 'defer jobs') or: [l startsWith: 'defer flaky']]]) do: [:l | Transcript showCr: l].
  ImageLoader install: '/sem/c.stimage' thenEvaluate: '
    | strings keyed |
    strings := ImgData at: 1. keyed := ImgData at: 3.
    Transcript showCr: ''strings: '' , ((1 to: 300) allSatisfy: [:i | (strings at: ''key'' , i printString) = i]) printString.
    Transcript showCr: ''set: '' , ((1 to: 100) allSatisfy: [:i | (ImgData at: 2) includes: ''w'' , i printString]) printString.
    Transcript showCr: ''keyed: '' , ((1 to: 40) allSatisfy: [:i | (keyed at: (ImgKey n: i)) = (i * i)]) printString.
    Transcript showCr: ''bad tables: '' , ImgCheck badDictionaries printString.
    Transcript showCr: ''cache: '' , (ImgData at: 4) total printString.
    Transcript showCr: ''first start: '' , ((ImageDeferred report select: [:a | #(''jobs'' ''flaky'') includes: (a at: 1)]) collect: [:a | {a at: 1. a at: 2. a at: 3. a at: 4}]) printString.
    ImageWriter snapshot writeTo: ''/sem/d.stimage''.
    ImageLoader install: ''/sem/d.stimage'' thenEvaluate: ImgPhase2'
]
