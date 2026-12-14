"Aller-retour d'une image préservée (épique #70, étape 3 ; st/kernel/88-imageverify.st) : le système
 vivant écrit (ImageWriter), réécrit sans transformation (ImageRewriter : mêmes objets, journal dans
 l'image et à côté), puis vérifié (ImageVerifier) et importé par le runtime (ImageLoader) : le monde
 de l'image remplace celui qui l'importe (une globale changée après l'écriture reprend sa valeur, une
 WeakRef garde sa cible) ; il y crée des objets, compile, collecte et passe une suite de tests écrite
 avant l'image. Le texte évalué dans le monde importé finit l'évaluation."
TestCase subclass: ImgRoundTripTest [
  testArithmetic [ (self expect: 3 + 4) to equal: 7 ]
  testCollections [ (self expect: ((1 to: 5) collect: [:x | x * x]) asArray) to equal: #(1 4 9 16 25) ]
  testStrings [ (self expect: ('abc' , 'def') reverse) to equal: 'fedcba' ]
]
Eval [
  | a b j |
  Fs mkdir: '/img'.
  Smalltalk at: #ImgMarker put: 42.
  Smalltalk at: #ImgKept put: (OrderedCollection with: 'kept').
  Smalltalk at: #ImgWeak put: (WeakRef on: (Smalltalk at: #ImgKept)).
  Smalltalk gcAtOnce.
  ImageWriter snapshot writeTo: '/img/a.stimage'.
  (ImageRewriter read: '/img/a.stimage') writeTo: '/img/b.stimage'.
  a := ImageFile read: '/img/a.stimage'.
  b := ImageFile read: '/img/b.stimage'.
  Transcript showCr: 'same objects: ' , ((a section: 'objects') = (b section: 'objects')) printString.
  Transcript showCr: 'same roots: ' , ((a section: 'roots') = (b section: 'roots')) printString.
  Transcript showCr: 'weak cells: ' , ((ImageHeap on: b) weakPairs size > 0) printString.
  j := ImageJournal of: b.
  Transcript showCr: 'journal: ' , (j linesAt: 'migration') asArray printString , ' ' , (j linesAt: 'step') asArray printString , ' ' , (j linesAt: 'contract') asArray printString.
  j := ImageJournal fromText: (Fs read: '/img/b.stimage.journal').
  Transcript showCr: 'journal file: ' , ((j linesAt: 'digest') first size) printString , ' hex digits'.
  Smalltalk at: #ImgMarker put: 7.
  ImageLoader install: '/img/b.stimage' thenEvaluate: '
    | r |
    Transcript showCr: ''imported, marker: '' , (Smalltalk at: #ImgMarker) printString.
    Transcript showCr: ''weak: '' , (Smalltalk at: #ImgWeak) value printString.
    Transcript showCr: ''new object: '' , (OrderedCollection new add: 3; add: 4; yourself) printString.
    Transcript showCr: ''compiled: '' , (Compiler evaluate: ''(1 to: 10) inject: 0 into: [:x :y | x + y]'') printString.
    Transcript showCr: ''symbols: '' , (#foo == ''foo'' asSymbol) printString.
    r := ImgRoundTripTest suite run.
    Transcript showCr: ''tests: '' , r runCount printString , '' run, '' , r passed size printString , '' passed''.
    Smalltalk gcAtOnce.
    Transcript showCr: ''after gc: '' , (Smalltalk at: #ImgMarker) printString , '' '' , (Smalltalk at: #ImgWeak) value printString.
    true'
]
