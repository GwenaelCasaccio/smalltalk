"Mandataires dans une image préservée (épique #259, étape 9, #269 ; docs/proxys.md) : des mandataires
 et leurs gestionnaires (compteur, chargement paresseux qui se remplace, promesse, mock) sont écrits
 dans une image, réécrite, vérifiée puis importée : dans le monde importé, ils interceptent toujours,
 le gestionnaire a gardé son état, un mandataire remplacé par sa cible ne laisse aucune référence
 vers lui (heap-verify), et Wire demande à chacun ce qui se copie."
ProxyHandler subclass: ImgProxyCount [
  | n |
  n [ ^n ifNil: [0] ]
  proxy: p target: t send: s [ n := self n + 1. ^super proxy: p target: t send: s ]
  "le bloc de chargement créé hors du Eval (sinon il retiendrait sa pile, et l'image en cours)"
  ImgProxyCount class >> lazy [ ^Proxy lazyReplacing: [OrderedCollection with: 'chargé'] ]
]
Eval [
  Fs mkdir: '/img'.
  Smalltalk at: #ImgCounter put: ImgProxyCount new.
  Smalltalk at: #ImgPlain put: (Proxy target: (OrderedCollection with: 1 with: 2) handler: (Smalltalk at: #ImgCounter)).
  Smalltalk at: #ImgHolder put: (Array with: (Smalltalk at: #ImgPlain) with: (Smalltalk at: #ImgPlain)).
  Smalltalk at: #ImgLazy put: ImgProxyCount lazy.
  Smalltalk at: #ImgLazyHolder put: (Array with: (Smalltalk at: #ImgLazy)).
  Smalltalk at: #ImgPromise put: Promise new.
  Smalltalk at: #ImgMock put: (Mock named: 'img' of: Object strict: false).
  (Smalltalk at: #ImgPlain) size.
  Transcript showCr: 'before: ' , (Smalltalk at: #ImgCounter) n printString.
  Smalltalk gcAtOnce.
  ImageWriter snapshot writeTo: '/img/a.stimage'.
  (ImageRewriter read: '/img/a.stimage') writeTo: '/img/b.stimage'.
  Transcript showCr: 'verified: ' , (ImageVerifier on: (ImageHeap read: '/img/b.stimage')) verify size printString.
  ImageLoader install: '/img/b.stimage' thenEvaluate: '
    | p c r |
    p := Smalltalk at: #ImgPlain.
    c := Smalltalk at: #ImgCounter.
    Transcript showCr: ''proxy: '' , (LiveObjectMirror describeProxy: p).
    Transcript showCr: ''size: '' , p size printString , '' count: '' , c n printString.
    Transcript showCr: ''handler: '' , ((Proxy handlerOf: p) == c) printString.
    Transcript showCr: ''wire: '' , (Wire decode: (Wire encode: {p first. Proxy target: #(3 4) handler: c})) printString.
    r := c replaceByTarget: p.
    Transcript showCr: ''replaced: '' , (r == (Smalltalk at: #ImgHolder) first) printString , '' ''
      , (LiveObjectMirror isProxy: (Smalltalk at: #ImgHolder) last) printString , '' ''
      , (LiveObjectMirror isProxy: (Smalltalk at: #ImgPlain)) printString.
    Transcript showCr: ''lazy: '' , (Smalltalk at: #ImgLazy) first , '' ''
      , (LiveObjectMirror isProxy: (Smalltalk at: #ImgLazyHolder) first) printString.
    Transcript showCr: ''promise: '' , ([Wire encode: {Smalltalk at: #ImgPromise}] on: WireError do: [:e | e messageText]).
    Transcript showCr: ''mock: '' , ([Wire encode: {Smalltalk at: #ImgMock}] on: WireError do: [:e | e messageText]).
    Smalltalk gcAtOnce. Smalltalk gcAtOnce.
    Transcript showCr: ''heap: '' , (Lisp evaluate: ''(heap-verify)'') printString.
    true'
]
