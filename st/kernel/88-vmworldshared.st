"Tampons d'octets partagés entre VM (multicœur, étape 7 : #232 ; op SHARED_BUFFER, src/vm/shared.rs),
 à la manière du SharedArrayBuffer de JavaScript : plusieurs VM lisent et écrivent le même tableau
 d'octets sans le copier ni le transférer. Rien que des octets et des entiers de 64 bits : aucun
 objet ne s'y range. Les opérations sur les mots (load, store, compare, add, swap) sont atomiques
 et séquentiellement cohérentes ; les lectures et écritures d'octets n'ont aucune garantie d'ordre
 entre VM. Un tampon est une capacité : une VM ne se sert que de ceux qu'elle a créés ou qu'on lui a
 donnés (giveTo:, Workers>>share:) ; son numéro seul ne donne rien. Les répliques n'en ont pas.
 Indices à partir de 1, comme les collections : octet i, mot k (octets 8k - 7 à 8k)."

Error subclass: SharedBufferError [
]

Object subclass: SharedBuffer [
  | id size |
  "n octets à zéro"
  SharedBuffer class >> new: n [
    (n isInteger and: [n > 0]) ifFalse: [^SharedBufferError new signal: 'tampon partagé : taille entière positive attendue'].
    ^self basicNew setId: (self check: (self op: 'new ' , n printString)) size: n
  ]
  "un tampon reçu (son numéro, passé par un message) ; refusé s'il n'a pas été donné à cette VM"
  SharedBuffer class >> handle: anId [
    | n |
    anId isInteger ifFalse: [^SharedBufferError new signal: 'tampon partagé : numéro entier attendu'].
    n := self check: (self op: 'size ' , anId printString).
    ^self basicNew setId: anId size: n
  ]
  SharedBuffer class >> op: aString [ ^self op: aString data: nil fetch: false ]
  SharedBuffer class >> op: aString data: aByteObject [ ^self op: aString data: aByteObject fetch: false ]
  "l'op SHARED_BUFFER (le seul accès au service Fs) : son statut, ou avec fetch son résultat (une
   erreur est signalée)"
  SharedBuffer class >> op: aString data: aByteObject fetch: aBoolean [
    | r |
    r := Fs sys: 94 a: aString b: aByteObject.
    aBoolean ifFalse: [^r].
    self check: r.
    ^Fs primFetch
  ]
  SharedBuffer class >> check: r [
    r < 0 ifTrue: [^SharedBufferError new signal: 'tampon partagé : ' , (self reason: 0 - r)].
    ^r
  ]
  SharedBuffer class >> reason: errno [
    errno = 2 ifTrue: [^'tampon inconnu de cette VM'].
    errno = 3 ifTrue: [^'VM inconnue'].
    errno = 22 ifTrue: [^'hors du tampon, mot non aligné, ou dépassement des 64 bits'].
    errno = 27 ifTrue: [^'trop grand'].
    errno = 1 ifTrue: [^'refusé ici'].
    ^'erreur ' , errno printString
  ]
  setId: anId size: n [ id := anId. size := n ]
  id [ ^id ]
  size [ ^size ]
  printOn: aStream [ aStream nextPutAll: 'SharedBuffer('; print: id; nextPutAll: ', '; print: size; nextPutAll: ' octets)' ]
  check: r [ ^self class check: r ]
  "--- octets"
  "n octets depuis l'octet i (une String)"
  bytesAt: i size: n [
    (i isInteger and: [n isInteger and: [i >= 1 and: [n >= 0]]]) ifFalse: [^SharedBufferError new signal: 'tampon partagé : indices entiers attendus'].
    n = 0 ifTrue: [^''].
    ^self class op: 'read ' , id printString , ' ' , (i - 1) printString , ' ' , n printString data: nil fetch: true
  ]
  "les octets de aByteObject (String, ByteArray) écrits depuis l'octet i"
  bytesAt: i put: aByteObject [
    (aByteObject isString or: [aByteObject isKindOf: ByteArray]) ifFalse: [^SharedBufferError new signal: 'tampon partagé : des octets attendus (String, ByteArray)'].
    (i isInteger and: [i >= 1]) ifFalse: [^SharedBufferError new signal: 'tampon partagé : indice entier attendu'].
    self check: (self class op: 'write ' , id printString , ' ' , (i - 1) printString data: aByteObject).
    ^aByteObject
  ]
  byteAt: i [ ^(self bytesAt: i size: 1) first value ]
  byteAt: i put: v [
    (v isInteger and: [v between: 0 and: 255]) ifFalse: [^SharedBufferError new signal: 'tampon partagé : octet attendu (0 à 255)'].
    self bytesAt: i put: (String with: (Character value: v)).
    ^v
  ]
  "--- mots de 64 bits (atomiques)"
  wordAt: k [ ^self value: 'load' at: k with: '' ]
  wordAt: k put: v [ self value: 'store' at: k with: (self int: v). ^v ]
  "ancienne valeur ; v posée seulement si le mot valait expected"
  compareAt: k expect: expected put: v [ ^self value: 'cas' at: k with: (self int: expected) , ' ' , (self int: v) ]
  "ancienne valeur, delta ajouté (dépassement des 64 bits : erreur, mot inchangé)"
  addAt: k delta: d [ ^self value: 'add' at: k with: (self int: d) ]
  "ancienne valeur, remplacée par v"
  swapAt: k with: v [ ^self value: 'xchg' at: k with: (self int: v) ]
  int: v [
    (v isInteger and: [v between: -9223372036854775808 and: 9223372036854775807]) ifFalse: [^SharedBufferError new signal: 'tampon partagé : entier de 64 bits attendu'].
    ^v printString
  ]
  value: cmd at: k with: rest [
    | a |
    (k isInteger and: [k >= 1]) ifFalse: [^SharedBufferError new signal: 'tampon partagé : indice entier attendu'].
    a := cmd , ' ' , id printString , ' ' , (k - 1 * 8) printString , (rest isEmpty ifTrue: [''] ifFalse: [' ' , rest]).
    cmd = 'store' ifTrue: [^self check: (self class op: a)].
    ^(self class op: a data: nil fetch: true) asInteger
  ]
  "--- partage"
  "donné à une VM enfant de celle-ci (VmWorld) : elle s'en sert par SharedBuffer handle: id"
  giveTo: aVmWorld [ self check: (self class op: 'give ' , id printString , ' ' , aVmWorld id printString) ]
  "cette VM ne s'en sert plus (les autres le gardent tant qu'elles l'ont)"
  release [ self check: (self class op: 'drop ' , id printString) ]
]

Workers extend [
  "aBuffer donné à chaque VM du groupe (créées au besoin) ; rend son numéro, à passer aux blocs"
  share: aBuffer [
    1 to: self size do: [:i | aBuffer giveTo: (self worldAt: i)].
    ^aBuffer id
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: ByteArray Character Error Fs Object String Workers"
