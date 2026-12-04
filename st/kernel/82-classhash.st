"Hash des classes : empreinte de la forme des instances (shapeHash), pour qu'un sérialiseur
 désigne une classe sans la décrire et vérifie au chargement que la classe locale est la bonne.

 ClassShape = nom, format (0 pointeurs, 1 octets, 2 mots), noms des champs dans l'ordre, hash de la
 forme parente (Merkle : toute la chaîne des superclasses en dépend) ou nil (racine, ou descripteur
 « à plat » d'un sérialiseur qui liste lui-même tous ses champs). Pas de méthodes (retoucher une
 méthode n'invalide pas les données), ni métaclasse, catégorie, commentaires ou types.
 Encodage canonique : étiquette de version puis chaînes « longueur:octets, » ; SHA-256 tronqué à
 128 bits (32 chiffres hexadécimaux).
 Cache (ClassShape digestOf:) : une entrée par classe, validée à chaque lecture par l'identité du
 tableau de ses variables (remplacé à tout changement de forme), son nom, son format et le hash
 de sa superclasse (validé de même, récursivement) : un changement de forme, un renommage ou un
 changement de superclasse est vu sans crochet, pour la classe et toutes ses sous-classes. Table
 bornée (vidée au-delà de CacheLimit entrées : les classes privées des modules rechargés des vats
 ne s'accumulent pas).
 Sha256 : en Smalltalk pur (sans primitive ni appel système : disponible dans les vats légers, les
 conteneurs scellés et le noyau réduit) ; mêmes octets que Crypto sha256: (vérifié par les tests)."

Object subclass: Sha256 [
  K := #(16r428a2f98 16r71374491 16rb5c0fbcf 16re9b5dba5 16r3956c25b 16r59f111f1 16r923f82a4 16rab1c5ed5
    16rd807aa98 16r12835b01 16r243185be 16r550c7dc3 16r72be5d74 16r80deb1fe 16r9bdc06a7 16rc19bf174
    16re49b69c1 16refbe4786 16r0fc19dc6 16r240ca1cc 16r2de92c6f 16r4a7484aa 16r5cb0a9dc 16r76f988da
    16r983e5152 16ra831c66d 16rb00327c8 16rbf597fc7 16rc6e00bf3 16rd5a79147 16r06ca6351 16r14292967
    16r27b70a85 16r2e1b2138 16r4d2c6dfc 16r53380d13 16r650a7354 16r766a0abb 16r81c2c92e 16r92722c85
    16ra2bfe8a1 16ra81a664b 16rc24b8b70 16rc76c51a3 16rd192e819 16rd6990624 16rf40e3585 16r106aa070
    16r19a4c116 16r1e376c08 16r2748774c 16r34b0bcb5 16r391c0cb3 16r4ed8aa4a 16r5b9cca4f 16r682e6ff3
    16r748f82ee 16r78a5636f 16r84c87814 16r8cc70208 16r90befffa 16ra4506ceb 16rbef9a3f7 16rc67178f2).
  H0 := #(16r6a09e667 16rbb67ae85 16r3c6ef372 16ra54ff53a 16r510e527f 16r9b05688c 16r1f83d9ab 16r5be0cd19).

  "rotation à droite d'un mot de 32 bits (reste dans les SmallIntegers)"
  Sha256 class >> rotr: x by: n [
    ^(x bitShift: 0 - n) bitOr: ((x bitAnd: (1 bitShift: n) - 1) bitShift: 32 - n)
  ]
  "empreinte (32 octets, String) des octets de aString"
  Sha256 class >> digestOf: aString [
    | n total m h w r a b c d e f g hh t1 t2 bits |
    n := aString size.
    total := n + 9 + 63 // 64 * 64.
    m := String new: total.
    1 to: n do: [:i | m basicAt: i put: (aString basicAt: i)].
    m basicAt: n + 1 put: 16r80.
    bits := n * 8.
    0 to: 7 do: [:i | m basicAt: total - i put: ((bits bitShift: -8 * i) bitAnd: 255)].
    h := H0 copy.
    w := Array new: 64.
    1 to: total by: 64 do: [:base |
      1 to: 16 do: [:j | | p |
        p := base + (j - 1 * 4).
        w at: j put: ((m basicAt: p) bitShift: 24) + ((m basicAt: p + 1) bitShift: 16) + ((m basicAt: p + 2) bitShift: 8) + (m basicAt: p + 3)].
      17 to: 64 do: [:j | | x y s0 s1 |
        x := w at: j - 15. y := w at: j - 2.
        s0 := ((self rotr: x by: 7) bitXor: (self rotr: x by: 18)) bitXor: (x bitShift: -3).
        s1 := ((self rotr: y by: 17) bitXor: (self rotr: y by: 19)) bitXor: (y bitShift: -10).
        w at: j put: ((w at: j - 16) + s0 + (w at: j - 7) + s1 bitAnd: 16rFFFFFFFF)].
      a := h at: 1. b := h at: 2. c := h at: 3. d := h at: 4.
      e := h at: 5. f := h at: 6. g := h at: 7. hh := h at: 8.
      1 to: 64 do: [:j | | s0 s1 ch maj |
        s1 := ((self rotr: e by: 6) bitXor: (self rotr: e by: 11)) bitXor: (self rotr: e by: 25).
        ch := (e bitAnd: f) bitXor: ((e bitXor: 16rFFFFFFFF) bitAnd: g).
        t1 := hh + s1 + ch + (K at: j) + (w at: j) bitAnd: 16rFFFFFFFF.
        s0 := ((self rotr: a by: 2) bitXor: (self rotr: a by: 13)) bitXor: (self rotr: a by: 22).
        maj := ((a bitAnd: b) bitXor: (a bitAnd: c)) bitXor: (b bitAnd: c).
        t2 := s0 + maj bitAnd: 16rFFFFFFFF.
        hh := g. g := f. f := e. e := d + t1 bitAnd: 16rFFFFFFFF.
        d := c. c := b. b := a. a := t1 + t2 bitAnd: 16rFFFFFFFF].
      h at: 1 put: ((h at: 1) + a bitAnd: 16rFFFFFFFF). h at: 2 put: ((h at: 2) + b bitAnd: 16rFFFFFFFF).
      h at: 3 put: ((h at: 3) + c bitAnd: 16rFFFFFFFF). h at: 4 put: ((h at: 4) + d bitAnd: 16rFFFFFFFF).
      h at: 5 put: ((h at: 5) + e bitAnd: 16rFFFFFFFF). h at: 6 put: ((h at: 6) + f bitAnd: 16rFFFFFFFF).
      h at: 7 put: ((h at: 7) + g bitAnd: 16rFFFFFFFF). h at: 8 put: ((h at: 8) + hh bitAnd: 16rFFFFFFFF)].
    r := String new: 32.
    1 to: 8 do: [:i | 0 to: 3 do: [:k | r basicAt: i - 1 * 4 + k + 1 put: (((h at: i) bitShift: -8 * (3 - k)) bitAnd: 255)]].
    ^r
  ]
  "en hexadécimal (minuscules, comme Crypto sha256:)"
  Sha256 class >> hexDigestOf: aString [ ^self hex: (self digestOf: aString) ]
  Sha256 class >> hex: bytes [
    | r v digits |
    digits := '0123456789abcdef'.
    r := String new: bytes size * 2.
    1 to: bytes size do: [:i |
      v := bytes basicAt: i.
      r at: i * 2 - 1 put: (digits at: v // 16 + 1).
      r at: i * 2 put: (digits at: v \\ 16 + 1)].
    ^r
  ]
]

"forme d'une classe (ou d'un enregistrement d'un sérialiseur) et son empreinte"
Object subclass: ClassShape [
  | name format fieldNames parentHash digest |
  "Cache : IdentityDictionary classe -> {ivars. nom. format. hash parent. empreinte} ; Computed : compteur"
  Version := 'class-shape/1'.
  CacheLimit := 4096.
  Cache := nil.
  Computed := 0.
  ClassShape class >> name: aName format: f fieldNames: names parentHash: aHashOrNil [
    ^self new setName: aName format: f fieldNames: names parentHash: aHashOrNil
  ]
  "forme de aClass : ses propres variables, la forme de sa superclasse par son hash"
  ClassShape class >> of: aClass [
    | sup |
    sup := aClass superclass.
    ^self of: aClass parentHash: (sup isNil ifTrue: [nil] ifFalse: [self digestOf: sup])
  ]
  ClassShape class >> of: aClass parentHash: aHashOrNil [
    | all n sup |
    sup := aClass superclass.
    all := aClass allInstVarNames.
    n := sup isNil ifTrue: [0] ifFalse: [sup allInstVarNames size].
    ^self name: aClass name format: (aClass instVarAt: 3) fieldNames: (all copyFrom: n + 1 to: all size) parentHash: aHashOrNil
  ]
  "--- cache des empreintes"
  ClassShape class >> cache [ ^Cache ifNil: [Smalltalk withoutInterrupts: [Cache ifNil: [Cache := IdentityDictionary new]]] ]
  ClassShape class >> resetCache [ Smalltalk withoutInterrupts: [Cache := nil] ]
  ClassShape class >> cacheSize [ ^Cache isNil ifTrue: [0] ifFalse: [Cache size] ]
  "empreintes calculées (pas lues dans le cache) depuis le démarrage (tests, mesures)"
  ClassShape class >> computedCount [ ^Computed ]
  "empreinte de la forme de aClass, par le cache"
  ClassShape class >> digestOf: aClass [
    | sup ph ivars nm fmt e d |
    sup := aClass superclass.
    ph := sup isNil ifTrue: [nil] ifFalse: [self digestOf: sup].
    ivars := aClass instVarAt: 7.
    nm := aClass name.
    fmt := aClass instVarAt: 3.
    e := self cache at: aClass ifAbsent: [nil].
    (e notNil and: [(e at: 1) == ivars and: [(e at: 3) = fmt and: [(e at: 4) = ph and: [(e at: 2) = nm]]]])
      ifTrue: [^e at: 5].
    d := (self of: aClass parentHash: ph) digest.
    Smalltalk withoutInterrupts: [
      Computed := Computed + 1.
      self cache size >= CacheLimit ifTrue: [Cache := IdentityDictionary new].
      Cache at: aClass put: {ivars. nm. fmt. ph. d}].
    ^d
  ]
  setName: aName format: f fieldNames: names parentHash: aHashOrNil [
    name := aName asString. format := f.
    fieldNames := (names asArray collect: [:x | x asString]).
    parentHash := aHashOrNil
  ]
  name [ ^name ]
  format [ ^format ]
  fieldNames [ ^fieldNames ]
  parentHash [ ^parentHash ]
  "octets hachés : version, nom, format, nombre de champs, champs, hash parent ('' : aucun)"
  canonicalBytes [
    | s put |
    s := WriteStream on: (String new: 128).
    put := [:str | s nextPutAll: str size printString; nextPutAll: ':'; nextPutAll: str; nextPutAll: ','].
    put value: Version.
    put value: name.
    put value: format printString.
    put value: fieldNames size printString.
    fieldNames do: [:x | put value: x].
    put value: (parentHash isNil ifTrue: [''] ifFalse: [parentHash]).
    ^s contents
  ]
  "empreinte : SHA-256 tronqué à 128 bits, 32 chiffres hexadécimaux"
  digest [ ^digest ifNil: [digest := (Sha256 hexDigestOf: self canonicalBytes) copyFrom: 1 to: 32] ]
  sameShapeAs: aShape [ ^self digest = aShape digest ]
  printOn: aStream [ aStream nextPutAll: 'ClassShape('; nextPutAll: name; space; nextPutAll: self digest; nextPut: $) ]
]

Behavior extend [
  "forme des instances (ClassShape)"
  shape [ ^ClassShape of: self ]
  "empreinte de la forme des instances (String de 32 chiffres hexadécimaux) : nom, format,
   variables propres dans l'ordre, empreinte de la superclasse ; insensible aux méthodes"
  shapeHash [ ^ClassShape digestOf: self ]
]
