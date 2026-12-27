"Migration des images, étape 6 (#77) : des processus suspendus au milieu de calculs connus (au milieu
 d'une expression, dans un bloc à retour non local, sous ensure: et on:do:, dans une méthode dont le
 code change) ; l'image du système entier est migrée (leurs classes et celles du noyau qu'ils
 traversent recompilées, tout le code traduit vers un contrat plus ancien et revenu), importée, et
 chaque processus reprend là où il était arrêté avec le résultat attendu."
Object subclass: ImgWork [
  | items log |
  init [ items := #(1 2 3 4). log := OrderedCollection new ]
  log [ ^log ]
  "attente au milieu d'une expression, dans un bloc d'inject:into:"
  sumWaiting: s [ ^10 + (items inject: 0 into: [:a :b | a + (b = 3 ifTrue: [s wait. b * 10] ifFalse: [b])]) * 2 ]
  "retour non local depuis un bloc de do:"
  findWaiting: s [ items do: [:x | x = 2 ifTrue: [s wait. ^x * 100]]. ^0 ]
  ensureWaiting: s [ ^[s wait. log add: #body. 7] ensure: [log add: #ensured] ]
  handlerWaiting: s [ ^[s wait. self error: 'after resume'. 0] on: Error do: [:e | e return: 42] ]
  "méthode remplacée par un code différent : le processus garde l'ancienne version"
  versionWaiting: s [ s wait. ^#old ]
  "les processus, lancés depuis une méthode : leurs blocs ne désignent pas le contexte qui écrit l'image
   (il change pendant l'écriture)"
  ImgWork class >> start: names [
    | w ready |
    w := self new init.
    Smalltalk at: #ImgWorker put: w.
    ready := Semaphore new.
    names do: [:sel | self fork: sel on: w ready: ready].
    names do: [:sel | ready wait]
  ]
  ImgWork class >> fork: sel on: w ready: ready [
    | s |
    s := Semaphore new.
    ImgSems at: sel put: s.
    [ready signal. ImgResults at: sel put: (w perform: sel with: s). ImgDone signal] fork
  ]
]
Eval [
  Processor timeSlice: 0.
  Smalltalk at: #ImgResults put: Dictionary new.
  Smalltalk at: #ImgDone put: Semaphore new.
  Smalltalk at: #ImgSems put: Dictionary new.
  ImgWork start: #(#sumWaiting: #findWaiting: #ensureWaiting: #handlerWaiting: #versionWaiting:).
  Fs mkdir: '/res'.
  ImageWriter snapshot writeTo: '/res/a.stimage'
]
Eval [
  | e old out |
  e := ImageEditor on: (ImageHeap read: '/res/a.stimage').
  #('ImgWork' 'Collection' 'SequenceableCollection' 'BlockClosure' 'Semaphore') do: [:cn | e recompileClass: cn translator: nil].
  e compile: 'versionWaiting: s s wait. ^#new' in: 'ImgWork'.
  out := WriteStream on: (String new: 20000).
  ImageContract current text splitLines do: [:l | | w |
    w := l lines.
    ((w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 3) = 'SEND_SPECIAL']]) or: [w notEmpty and: [(w at: 1) = 'quick']])
      ifFalse: [
        (w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 2) asInteger > 28]])
          ifTrue: [out nextPutAll: 'opcode '; print: (w at: 2) asInteger - 1; nextPutAll: (l copyFrom: 8 + (w at: 2) size to: l size)]
          ifFalse: [out nextPutAll: l].
        out nl]].
  old := ImageContract fromText: out contents.
  e translateCodeTo: old.
  e translateCode.
  e writeTo: '/res/b.stimage'.
  Transcript showCr: 'kept: ' , (e steps select: [:l | l startsWith: 'kept']) asArray printString.
  (e steps select: [:l | l startsWith: 'moved']) asArray sort do: [:l | Transcript showCr: l].
  "l'éditeur (plusieurs Mo) rendu avant que le vérificateur relise l'image, et l'image relue par le
   vérificateur avant que l'import la lise d'un bloc : sous le tas de 64 Mo du harnais, les deux à la
   fois approchaient le maximum, et leurs restes fragmentaient l'ancien tas"
  e := nil.
  Smalltalk gcAtOnce.
  Transcript showCr: 'verified: ' , (ImageVerifier on: (ImageHeap read: '/res/b.stimage')) verify size printString.
  Smalltalk gcAtOnce.
  ImageLoader install: '/res/b.stimage' thenEvaluate: '
    #(#sumWaiting: #findWaiting: #ensureWaiting: #handlerWaiting: #versionWaiting:) do: [:sel |
      (ImgSems at: sel) signal.
      ImgDone wait.
      Transcript showCr: sel , '' '' , (ImgResults at: sel) printString].
    Transcript showCr: ''log: '' , ImgWorker log asArray printString.
    Transcript showCr: ''new code: '' , (ImgWorker versionWaiting: (Semaphore new signal; yourself)) printString.
    true'
]
