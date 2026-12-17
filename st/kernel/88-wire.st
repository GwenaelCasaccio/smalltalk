"Protocole binaire sur les sockets, sans JSON : Wire encode les données simples du registre de
 données (nil, booléens, entiers, chaînes, symboles, tableaux — le format {#graph …} de
 DataEncoder) et les nombres en octets : octet de type, puis entier variable (LEB128) ; les
 SmallIntegers en zigzag, un flottant par son écriture la plus courte (type 9 : relue à
 l'identique), un grand entier par sa magnitude (type 10 : varint 2 × taille + signe, octets
 petit-boutistes), une fraction par son numérateur et son dénominateur (type 11 : vérifiée, réduite,
 dénominateur > 1 ; seulement par ce code, les primitives échouent).
 Décodage borné (profondeur, éléments, taille) : les octets viennent du réseau, non fiables.
 Trames : longueur sur 4 octets (gros-boutiste) puis le contenu, au plus FrameLimit octets ; une
 trame invalide ou trop longue ferme la connexion. MessageChannel : objets ↔ trames par un
 DataRegistry (encodés par l'émetteur, décodés et vérifiés par le registre du récepteur, qui fait
 autorité)."

Error subclass: WireError [ ]

Object subclass: Wire [
  MaxDepth := 64.
  MaxElements := 100000.
  "--- encodage"
  "prim 284 (58-vmworld.lisp) : mêmes octets ; elle échoue dans tout cas inhabituel (classe
   dérivée, valeur non copiable, trop profond), traité ici"
  Wire class >> encode: anObject [
    <primitive: #wireEncode>
    | s |
    s := WriteStream on: (String new: 64).
    self put: anObject on: s depth: 0.
    ^s contents
  ]
  "octets de anObject si la primitive les fait (que des valeurs copiées telles quelles : nil,
   booléens, entiers, flottants, caractères, chaînes, octets, symboles globaux, tableaux de ces
   valeurs), sinon nil (rien n'est fait en Smalltalk) ; VatConnection>>encode:depth: (#227)"
  Wire class >> encodeValues: anObject [
    <primitive: #wireEncode>
    ^nil
  ]
  "aCharacter (code < 128) puis les octets de anObject, en une chaîne (le caractère de tête d'un
   message du canal, 88-vmworld.st, sans concaténation)"
  Wire class >> encode: anObject tag: aCharacter [
    <primitive: #wireEncode>
    (aCharacter isCharacter and: [aCharacter value < 128]) ifFalse: [^WireError signal: 'wire: bad tag'].
    ^(String with: aCharacter) , (self encode: anObject)
  ]
  "code Smalltalk seul (référence des primitives, tests)"
  Wire class >> slowEncode: anObject [
    | s |
    s := WriteStream on: (String new: 64).
    self put: anObject on: s depth: 0.
    ^s contents
  ]
  Wire class >> slowDecode: aString [
    | r |
    r := WireReader on: aString.
    ^r finish: (r next: 0)
  ]
  Wire class >> byte: n on: s [ s nextPut: (Character value: n) ]
  Wire class >> varint: n on: s [
    | v |
    v := n.
    [v >= 128] whileTrue: [self byte: v \\ 128 + 128 on: s. v := v // 128].
    self byte: v on: s
  ]
  "entier en zigzag (n >= 0 → 2n, n < 0 → -2n - 1) puis LEB128, sans calculer le zigzag lui-même
   (il dépasserait les SmallIntegers) : premier octet = 6 bits de |n| (ou de -n - 1) et le signe, la
   suite = le reste divisé par 64"
  Wire class >> zigzag: v on: s [
    | u b r |
    u := v < 0 ifTrue: [(v + 1) negated] ifFalse: [v].
    b := u \\ 64 * 2 + (v < 0 ifTrue: [1] ifFalse: [0]).
    r := u // 64.
    r = 0 ifTrue: [^self byte: b on: s].
    self byte: b + 128 on: s.
    ^self varint: r on: s
  ]
  Wire class >> put: v on: s depth: d [
    d > MaxDepth ifTrue: [^WireError signal: 'wire: too deep'].
    "le mandataire d'un bord (89-vatmembrane.st) ne se copie pas : il passe par référence (FarRef) ;
     on ne lui envoie que class, qui ne traverse pas le bord"
    v class == MembraneRef ifTrue: [^WireError signal: 'wire: a membrane reference does not copy'].
    "un autre mandataire (81-proxy.st) : son gestionnaire donne ce qui se copie (wireFormOf:target:)"
    (LiveObjectMirror isProxy: v) ifTrue: [^self put: v proxyWireForm on: s depth: d + 1].
    v isNil ifTrue: [^self byte: 0 on: s].
    v == true ifTrue: [^self byte: 1 on: s].
    v == false ifTrue: [^self byte: 2 on: s].
    v class == SmallInteger ifTrue: [self byte: 3 on: s. ^self zigzag: v on: s].
    v isSymbol ifTrue: [
      self checkSymbol: v.
      self byte: 5 on: s. self varint: v size on: s. ^s nextPutAll: v].
    v isString ifTrue: [self byte: 4 on: s. self varint: v size on: s. ^s nextPutAll: v].
    v isCharacter ifTrue: [self byte: 7 on: s. ^self varint: v value on: s].
    v isFloat ifTrue: [| t | t := v printString. self byte: 9 on: s. self varint: t size on: s. ^s nextPutAll: t].
    v isInteger ifTrue: [
      self byte: 10 on: s. self varint: v digitLength * 2 + (v negative ifTrue: [1] ifFalse: [0]) on: s.
      ^1 to: v digitLength do: [:i | self byte: (v digitAt: i) on: s]].
    v isFraction ifTrue: [
      self byte: 11 on: s.
      self put: v numerator on: s depth: d + 1.
      ^self put: v denominator on: s depth: d + 1].
    v class == ByteArray ifTrue: [
      self byte: 8 on: s. self varint: v size on: s.
      ^v do: [:b | self byte: b on: s]].
    (v isKindOf: Array) ifTrue: [
      self byte: 6 on: s. self varint: v size on: s.
      ^v do: [:x | self put: x on: s depth: d + 1]].
    ^WireError signal: 'wire: cannot encode ' , v class name
  ]
  "un sélecteur privé d'un module lié n'a pas de nom hors du module : refusé (relu, il deviendrait
   le symbole global du même texte) ; la primitive laisse tout symbole non global à ce code"
  Wire class >> checkSymbol: v [
    | m |
    m := v privateModule.
    m isNil ifFalse: [^WireError signal: 'wire: ' , v printString , ' is a private selector of module ' , m unit name]
  ]
  "--- décodage (borné)"
  "prim 285 : mêmes valeurs ; elle échoue sur un texte invalide (ou une chaîne d'une autre classe,
   un symbole avec un octet nul), l'erreur vient d'ici"
  Wire class >> decode: aString [
    <primitive: #wireDecode>
    | r |
    r := WireReader on: aString.
    ^r finish: (r next: 0)
  ]
  "les octets de aString à partir de l'indice start (1 ≤ start ≤ taille + 1), sans copie : un
   message du canal après son caractère de tête"
  Wire class >> decode: aString from: start [
    <primitive: #wireDecode>
    | r |
    (aString isString and: [start isInteger and: [start between: 1 and: aString size + 1]])
      ifFalse: [^WireError signal: 'wire: bad start'].
    r := WireReader on: aString from: start.
    ^r finish: (r next: 0)
  ]
]

Object subclass: WireReader [
  | data pos count |
  WireReader class >> on: aString [ ^self new setData: aString ]
  WireReader class >> on: aString from: start [ ^self new setData: aString; setPosition: start ]
  setData: aString [ data := aString. pos := 1. count := 0 ]
  setPosition: start [ pos := start ]
  fail: msg [ ^WireError signal: 'wire: ' , msg ]
  byte [
    | b |
    pos > data size ifTrue: [^self fail: 'truncated'].
    b := (data at: pos) value.
    pos := pos + 1.
    ^b
  ]
  varint [
    | n m b k |
    n := 0. m := 1. k := 0.
    [b := self byte. k := k + 1. k > 5 ifTrue: [^self fail: 'integer too long'].
     n := n + (b \\ 128 * m). m := m * 128. b >= 128] whileTrue.
    ^n
  ]
  "entier écrit par Wire class>>zigzag:on: (9 octets au plus : tout SmallInteger)"
  zigzag [
    | f u b n m k |
    f := self byte.
    u := f \\ 128 // 2.
    f >= 128 ifTrue: [
      n := 0. m := 1. k := 0.
      [b := self byte. k := k + 1. k > 8 ifTrue: [^self fail: 'integer too long'].
       n := n + (b \\ 128 * m). b >= 128] whileTrue: [m := m * 128].
      u := u + (n * 64)].
    ^f odd ifTrue: [u negated - 1] ifFalse: [u]
  ]
  bytes: n [
    | s |
    pos + n - 1 > data size ifTrue: [^self fail: 'truncated'].
    s := data copyFrom: pos to: pos + n - 1.
    pos := pos + n.
    ^s
  ]
  next: depth [
    | t n v a |
    depth > 64 ifTrue: [^self fail: 'too deep'].
    count := count + 1.
    count > 100000 ifTrue: [^self fail: 'too many values'].
    t := self byte.
    t = 0 ifTrue: [^nil].
    t = 1 ifTrue: [^true].
    t = 2 ifTrue: [^false].
    t = 3 ifTrue: [^self zigzag].
    t = 4 ifTrue: [^self bytes: self varint].
    t = 5 ifTrue: [^(self bytes: self varint) asSymbol].
    "caractère : un point de code d'Unicode (comme la prim 285 : au-delà, WireError)"
    t = 7 ifTrue: [| n | n := self varint. n > 16r10FFFF ifTrue: [^self fail: 'bad character']. ^Character value: n].
    t = 9 ifTrue: [
      n := self varint.
      n > 64 ifTrue: [^self fail: 'invalid float'].
      v := Float readFrom: (self bytes: n).
      v isNil ifTrue: [^self fail: 'invalid float'].
      ^v].
    t = 10 ifTrue: [
      n := self varint.
      n // 2 > 32768 ifTrue: [^self fail: 'integer too large'].
      n // 2 > (data size - pos + 1) ifTrue: [^self fail: 'truncated'].
      a := ByteArray new: n // 2.
      1 to: n // 2 do: [:i | a at: i put: self byte].
      ^Integer fromBytes: a negative: n odd].
    t = 11 ifTrue: [| num den |
      num := self next: depth + 1.
      den := self next: depth + 1.
      (num isInteger and: [den isInteger and: [den > 1 and: [(num gcd: den) = 1]]])
        ifFalse: [^self fail: 'invalid fraction'].
      ^Fraction numerator: num denominator: den].
    t = 8 ifTrue: [
      n := self varint.
      n > (data size - pos + 1) ifTrue: [^self fail: 'truncated'].
      a := ByteArray new: n.
      1 to: n do: [:i | a at: i put: self byte].
      ^a].
    t = 6 ifTrue: [
      n := self varint.
      n > (data size - pos + 1) ifTrue: [^self fail: 'array too long'].
      a := Array new: n.
      1 to: n do: [:i | a at: i put: (self next: depth + 1)].
      ^a].
    ^self fail: 'unknown type ' , t printString
  ]
  finish: v [ pos <= data size ifTrue: [^self fail: 'trailing bytes']. ^v ]
]

"trames sur une socket : longueur sur 4 octets puis contenu"
Object subclass: Framing [
  FrameLimit := 262144.
  Framing class >> limit [ ^FrameLimit ]
  Framing class >> limit: n [ FrameLimit := n ]
  Framing class >> frame: aString [
    | n s |
    n := aString size.
    n > FrameLimit ifTrue: [^WireError signal: 'wire: frame too large'].
    s := WriteStream on: (String new: n + 4).
    #(16777216 65536 256 1) do: [:k | s nextPut: (Character value: n // k \\ 256)].
    s nextPutAll: aString.
    ^s contents
  ]
  Framing class >> send: aString on: aSocket [ ^aSocket send: (self frame: aString) ]
  "contenu de la trame suivante ; nil à la fin de la connexion ; WireError si elle est invalide"
  Framing class >> receiveFrom: aSocket [
    | h n |
    h := aSocket receive: 4.
    h size < 4 ifTrue: [h isEmpty ifTrue: [^nil]. ^WireError signal: 'wire: truncated frame'].
    n := 0.
    h do: [:c | n := n * 256 + c value].
    n > FrameLimit ifTrue: [^WireError signal: 'wire: frame too large'].
    n = 0 ifTrue: [^''].
    h := aSocket receive: n.
    h size < n ifTrue: [^WireError signal: 'wire: truncated frame'].
    ^h
  ]
]

"objets ↔ trames par un registre de données (type racine rootName) ; le registre du récepteur fait
 autorité. Une erreur de format ou de type ferme la connexion (WireError, DataError)."
"formes des classes (hash des classes, 82-datareg.st) annoncées une fois par connexion : announced
 (envoi) et verified (réception) ; encodage et envoi sous sendLock (deux processus qui envoient :
 la trame qui annonce part avant celles qui s'en servent)"
Object subclass: MessageChannel [
  | socket registry root maxObjects announced verified sendLock onInvalid |
  MessageChannel class >> on: aSocket registry: aDataRegistry root: aSymbol [ ^self new setSocket: aSocket registry: aDataRegistry root: aSymbol ]
  setSocket: aSocket registry: aDataRegistry root: aSymbol [
    socket := aSocket. registry := aDataRegistry. root := aSymbol. maxObjects := 1000.
    announced := Set new. verified := Dictionary new. sendLock := Semaphore forMutualExclusion
  ]
  socket [ ^socket ]
  maxObjects: n [ maxObjects := n ]
  "bloc d'un argument (l'erreur) appelé quand une donnée reçue est invalide, avant que la connexion
   soit fermée : il peut encore envoyer un dernier message (la raison du refus)"
  onInvalid: aBlock [ onInvalid := aBlock ]
  send: anObject [
    ^sendLock critical: [| data |
      data := DataEncoder new registry: registry; announced: announced; encode: anObject as: (registry rootNamed: root).
      Framing send: (Wire encode: data) on: socket]
  ]
  "objet suivant, nil à la fin ; une donnée invalide ferme la connexion et lève l'erreur"
  receive [
    | f |
    ^[f := Framing receiveFrom: socket.
      f isNil ifTrue: [nil] ifFalse: [
        (DataDecoder new registry: registry; maxObjects: maxObjects; maxString: Framing limit; verified: verified; yourself)
          decode: (Wire decode: f) as: (registry rootNamed: root)]]
      on: WireError , DataError do: [:e |
        onInvalid isNil ifFalse: [[onInvalid value: e] on: Error do: [:x | nil]].
        socket close.
        e pass]
  ]
  close [ socket close ]
  isConnected [ ^socket isConnected and: [socket ended not] ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Character DataDecoder DataEncoder DataError Dictionary Error Float
  Fraction Integer LiveObjectMirror MembraneRef Object Semaphore Set SmallInteger String WriteStream"
