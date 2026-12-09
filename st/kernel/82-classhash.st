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
 Sha256 hexDigestOf: passe par Crypto sha256: (appel système 53, natif) quand il est chargé et
 permis ; sinon (vats légers, conteneurs scellés, noyau réduit) par digestOf:, en Smalltalk pur,
 mêmes octets (vérifié par les tests) mais ≈ 2,5 millions d'instructions de la VM par bloc de 64
 octets : d'où le cache, et les empreintes calculées dès l'enregistrement (registre de données)."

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

  "rotation à droite d'un mot de 32 bits (reste dans les SmallIntegers ; les tours l'écrivent en
   ligne : un envoi par rotation coûtait la moitié du temps)"
  Sha256 class >> rotr: x by: n [
    ^(x bitShift: 0 - n) bitOr: ((x bitAnd: (1 bitShift: n) - 1) bitShift: 32 - n)
  ]
  "empreinte (32 octets, String) des octets de aString"
  Sha256 class >> digestOf: aString [
    | n total m h w r bits |
    n := aString size.
    total := n + 9 + 63 // 64 * 64.
    m := String new: total.
    1 to: n do: [:i | m basicAt: i put: (aString basicAt: i)].
    m basicAt: n + 1 put: 16r80.
    bits := n * 8.
    0 to: 7 do: [:i | m basicAt: total - i put: ((bits bitShift: -8 * i) bitAnd: 255)].
    h := H0 copy.
    w := Array new: 64.
    1 to: total by: 64 do: [:base | self block: m at: base schedule: w state: h].
    r := String new: 32.
    1 to: 8 do: [:i | 0 to: 3 do: [:k | r basicAt: i - 1 * 4 + k + 1 put: (((h at: i) bitShift: -8 * (3 - k)) bitAnd: 255)]].
    ^r
  ]
  "un bloc de 64 octets (à partir de base) : état h mis à jour ; w = tableau de travail"
  Sha256 class >> block: m at: base schedule: w state: h [
    | a b c d e f g hh t1 t2 x y p |
    p := base.
    1 to: 16 do: [:j |
      w at: j put: ((m basicAt: p) bitShift: 24) + ((m basicAt: p + 1) bitShift: 16) + ((m basicAt: p + 2) bitShift: 8) + (m basicAt: p + 3).
      p := p + 4].
    17 to: 64 do: [:j |
      x := w at: j - 15. y := w at: j - 2.
      w at: j put: ((w at: j - 16) + (w at: j - 7)
        + ((((x bitShift: -7) bitOr: ((x bitAnd: 16r7F) bitShift: 25)) bitXor: ((x bitShift: -18) bitOr: ((x bitAnd: 16r3FFFF) bitShift: 14))) bitXor: (x bitShift: -3))
        + ((((y bitShift: -17) bitOr: ((y bitAnd: 16r1FFFF) bitShift: 15)) bitXor: ((y bitShift: -19) bitOr: ((y bitAnd: 16r7FFFF) bitShift: 13))) bitXor: (y bitShift: -10))
        bitAnd: 16rFFFFFFFF)].
    a := h at: 1. b := h at: 2. c := h at: 3. d := h at: 4.
    e := h at: 5. f := h at: 6. g := h at: 7. hh := h at: 8.
    1 to: 64 do: [:j |
      t1 := hh + (K at: j) + (w at: j)
        + ((((e bitShift: -6) bitOr: ((e bitAnd: 16r3F) bitShift: 26)) bitXor: ((e bitShift: -11) bitOr: ((e bitAnd: 16r7FF) bitShift: 21)))
          bitXor: ((e bitShift: -25) bitOr: ((e bitAnd: 16r1FFFFFF) bitShift: 7)))
        + ((e bitAnd: f) bitXor: ((e bitXor: 16rFFFFFFFF) bitAnd: g)).
      t2 := ((((a bitShift: -2) bitOr: ((a bitAnd: 3) bitShift: 30)) bitXor: ((a bitShift: -13) bitOr: ((a bitAnd: 16r1FFF) bitShift: 19)))
          bitXor: ((a bitShift: -22) bitOr: ((a bitAnd: 16r3FFFFF) bitShift: 10)))
        + ((a bitAnd: (b bitOr: c)) bitOr: (b bitAnd: c)).
      hh := g. g := f. f := e. e := d + t1 bitAnd: 16rFFFFFFFF.
      d := c. c := b. b := a. a := t1 + t2 bitAnd: 16rFFFFFFFF].
    h at: 1 put: ((h at: 1) + a bitAnd: 16rFFFFFFFF). h at: 2 put: ((h at: 2) + b bitAnd: 16rFFFFFFFF).
    h at: 3 put: ((h at: 3) + c bitAnd: 16rFFFFFFFF). h at: 4 put: ((h at: 4) + d bitAnd: 16rFFFFFFFF).
    h at: 5 put: ((h at: 5) + e bitAnd: 16rFFFFFFFF). h at: 6 put: ((h at: 6) + f bitAnd: 16rFFFFFFFF).
    h at: 7 put: ((h at: 7) + g bitAnd: 16rFFFFFFFF). h at: 8 put: ((h at: 8) + hh bitAnd: 16rFFFFFFFF)
  ]
  "en hexadécimal (minuscules, comme Crypto sha256:) : natif si possible"
  Sha256 class >> hexDigestOf: aString [ ^(self nativeHexDigestOf: aString) ifNil: [self hex: (self digestOf: aString)] ]
  "par Crypto (chargé après ce fichier, absent du noyau réduit, refusé dans un vat léger ou un
   conteneur scellé) ; nil s'il n'est pas utilisable"
  Sha256 class >> nativeHexDigestOf: aString [
    | c |
    c := [Smalltalk at: #Crypto ifAbsent: [nil]] on: Error do: [:e | e return: nil].
    c isNil ifTrue: [^nil].
    ^[c sha256: aString] on: Error do: [:e | e return: nil]
  ]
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
    ^self name: (self hashNameOf: aClass) format: (aClass instVarAt: 3) fieldNames: (all copyFrom: n + 1 to: all size) parentHash: aHashOrNil
  ]
  "nom haché : persistant (unité::Classe pour une classe privée d'un module, 82-units.st) ; le
   noyau réduit des bacs à sable n'a pas de modules : le nom"
  ClassShape class >> hashNameOf: aBehavior [
    (aBehavior respondsTo: #persistentName) ifFalse: [^aBehavior name asString].
    aBehavior isMeta ifTrue: [^(self hashNameOf: aBehavior instanceClass) , ' class'].
    ^aBehavior persistentName
  ]
  "--- cache des empreintes"
  "sans être interrompu (le noyau réduit des conteneurs n'a pas withoutInterrupts: : un seul
   processus y touche au cache)"
  ClassShape class >> critical: aBlock [
    ^(Smalltalk respondsTo: #withoutInterrupts:) ifTrue: [Smalltalk withoutInterrupts: aBlock] ifFalse: [aBlock value]
  ]
  ClassShape class >> cache [ ^Cache ifNil: [self critical: [Cache ifNil: [Cache := IdentityDictionary new]]] ]
  ClassShape class >> resetCache [ self critical: [Cache := nil] ]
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
    self critical: [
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

"--- code des classes (étape 4) : behaviorHash = empreinte du code d'une classe (sélecteurs triés et
 source de chaque méthode, côté instance), avec celle de sa superclasse (Merkle : le code hérité
 compte) ; classHash = empreinte complète (forme, code, côté classe : forme et code de la
 métaclasse, noms des variables de classe triés) : de quoi décider si deux systèmes ont la même
 classe sans en comparer les sources. Pas les catégories ni les valeurs des variables de classe.
 Cache par classe validé par une copie de sa table des méthodes (identité de chaque case : toute
 installation crée une nouvelle CompiledMethod, un retrait vide une case) et l'empreinte de la
 superclasse : pas de tri à la lecture. Le code hérité entre par l'empreinte de la superclasse :
 retoucher une méthode d'Object change l'empreinte de toutes les classes (chacune ne rehache que
 ses propres sources). Sans Crypto (vat léger, conteneur scellé), le SHA-256 en Smalltalk rend le
 premier calcul coûteux (sources de toute la chaîne) : le cache est partagé par les vats légers de
 la VM, calculer d'abord dans l'hôte."
Object subclass: ClassCode [
  Version := 'class-code/1'.
  Cache := nil.
  Computed := 0.
  CacheLimit := 4096.
  ClassCode class >> cache [ ^Cache ifNil: [ClassShape critical: [Cache ifNil: [Cache := IdentityDictionary new]]] ]
  ClassCode class >> resetCache [ ClassShape critical: [Cache := nil] ]
  ClassCode class >> computedCount [ ^Computed ]
  "{sélecteur. méthode. …} triés par sélecteur"
  ClassCode class >> methodsOf: aBehavior [
    | pairs r |
    pairs := OrderedCollection new.
    aBehavior selectorsAndMethodsDo: [:s :m | pairs add: s -> m].
    pairs := pairs asArray sort: [:a :b | a key <= b key]; yourself.
    r := Array new: pairs size * 2.
    pairs doWithIndex: [:a :i | r at: i * 2 - 1 put: a key. r at: i * 2 put: a value].
    ^r
  ]
  "octets hachés : version, nom, nombre de méthodes, (sélecteur, source)…, empreinte parente"
  ClassCode class >> canonicalBytesOf: aBehavior methods: pairs parentHash: ph [
    | s put |
    s := WriteStream on: (String new: 1024).
    put := [:str | s nextPutAll: str size printString; nextPutAll: ':'; nextPutAll: str; nextPutAll: ','].
    put value: Version.
    put value: (ClassShape hashNameOf: aBehavior).
    put value: (pairs size // 2) printString.
    1 to: pairs size by: 2 do: [:i | | m |
      m := pairs at: i + 1.
      put value: (pairs at: i) asString.
      put value: (m source ifNil: [''])].
    put value: (ph ifNil: ['']).
    ^s contents
  ]
  ClassCode class >> digestOf: aBehavior [
    | sup ph table e d |
    sup := aBehavior superclass.
    ph := sup isNil ifTrue: [nil] ifFalse: [self digestOf: sup].
    table := aBehavior instVarAt: 2.
    e := self cache at: aBehavior ifAbsent: [nil].
    (e notNil and: [(e at: 1) = ph and: [self same: (e at: 2) as: table]]) ifTrue: [^e at: 3].
    d := (Sha256 hexDigestOf: (self canonicalBytesOf: aBehavior methods: (self methodsOf: aBehavior) parentHash: ph)) copyFrom: 1 to: 32.
    ClassShape critical: [
      Computed := Computed + 1.
      self cache size >= CacheLimit ifTrue: [Cache := IdentityDictionary new].
      Cache at: aBehavior put: {ph. table isNil ifTrue: [#()] ifFalse: [table copy]. d}].
    ^d
  ]
  "même table des méthodes (copie gardée a, table actuelle b : mêmes cases, par identité)"
  ClassCode class >> same: a as: b [
    b isNil ifTrue: [^a isEmpty].
    a size = b size ifFalse: [^false].
    1 to: a size do: [:i | (a at: i) == (b at: i) ifFalse: [^false]].
    ^true
  ]
  "empreinte de la définition propre d'une classe (nom de la superclasse, pas son empreinte) :
   format, variables propres, noms des variables de classe triés, méthodes des deux côtés ; ce qui
   décide de l'envoyer à un conteneur (une sous-classe dont seuls les ancêtres diffèrent n'est pas
   renvoyée). Pas de cache (calculée à la demande)"
  ClassCode class >> localDigestOf: aClass [
    | c s put cvars |
    c := aClass instanceClass.
    s := WriteStream on: (String new: 1024).
    put := [:str | s nextPutAll: str size printString; nextPutAll: ':'; nextPutAll: str; nextPutAll: ','].
    put value: 'class-local/1'.
    put value: (ClassShape of: c parentHash: (c superclass isNil ifTrue: [nil] ifFalse: ['super:' , (ClassShape hashNameOf: c superclass)])) canonicalBytes.
    cvars := c classVarNames asArray sort; yourself.
    put value: cvars size printString.
    cvars do: [:n | put value: n asString].
    put value: (self canonicalBytesOf: c methods: (self methodsOf: c) parentHash: nil).
    put value: (self canonicalBytesOf: c class methods: (self methodsOf: c class) parentHash: nil).
    ^(Sha256 hexDigestOf: s contents) copyFrom: 1 to: 32
  ]
  "empreinte complète d'une classe"
  ClassCode class >> fullDigestOf: aClass [
    | c s put |
    c := aClass instanceClass.
    s := WriteStream on: (String new: 256).
    put := [:str | s nextPutAll: str size printString; nextPutAll: ':'; nextPutAll: str; nextPutAll: ','].
    put value: 'class-full/1'.
    put value: c shapeHash.
    put value: c behaviorHash.
    put value: c class shapeHash.
    put value: c class behaviorHash.
    (c classVarNames asArray sort; yourself) do: [:n | put value: n asString].
    ^(Sha256 hexDigestOf: s contents) copyFrom: 1 to: 32
  ]
]

Behavior extend [
  "empreinte du code (méthodes de ce côté, code hérité compris)"
  behaviorHash [ ^ClassCode digestOf: self ]
  "empreinte complète : forme et code des deux côtés, variables de classe"
  classHash [ ^ClassCode fullDigestOf: self ]
  "empreinte de la définition propre (superclasse par son nom) : synchronisation du code"
  localHash [ ^ClassCode localDigestOf: self ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Error IdentityDictionary Object OrderedCollection Smalltalk String WriteStream"
