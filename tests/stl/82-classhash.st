"Hash des classes, étape 0 : SHA-256 en Smalltalk (mêmes octets que Crypto sha256:), ClassShape
 (encodage canonique, empreinte), Behavior>>shapeHash : stable, insensible aux méthodes, sensible
 au nom, au format, aux variables et à leur ordre, à la chaîne des superclasses (Merkle)"
Object subclass: HashA [ | x y | x [ ^x ] ]
HashA subclass: HashB [ | z | ]
Object subclass: HashC [ | x y | ]

Eval [
  | h b s1 s2 d |
  "--- SHA-256 : vecteurs connus et bornes des blocs (55, 56, 64 octets…)"
  (Sha256 hex: (Sha256 digestOf: '')) printNl.
  (Sha256 hexDigestOf: 'abc') printNl.
  ((Sha256 nativeHexDigestOf: 'abc') = (Sha256 hex: (Sha256 digestOf: 'abc'))) printNl.
  (Sha256 hex: (Sha256 digestOf: 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')) printNl.
  (#(1 55 56 57 63 64 65 119 120 128 300) allSatisfy: [:n | | s |
    s := String new: n.
    1 to: n do: [:i | s basicAt: i put: i * 37 \\ 256].
    (Sha256 hex: (Sha256 digestOf: s)) = (Crypto sha256: s)]) printNl.
  (Sha256 digestOf: 'abc') size printNl.

  "--- encodage canonique et empreinte (valeurs figées : le format ne doit pas changer)"
  HashA shape canonicalBytes printNl.
  HashA shapeHash printNl.
  HashB shape canonicalBytes printNl.
  HashB shapeHash printNl.
  Object shape parentHash printNl.
  (HashA shapeHash size = 32 and: [HashA shapeHash allSatisfy: [:c | '0123456789abcdef' includes: c]]) printNl.

  "--- insensible aux méthodes"
  h := HashA shapeHash. b := HashB shapeHash.
  HashA compile: 'y [ "commentaire" ^y ]'.
  HashA class compile: 'make [ ^self new ]'.
  HashA removeSelector: #x.
  {HashA shapeHash = h. HashB shapeHash = b} printNl.

  "--- sensible au nom (même forme sinon), à la métaclasse"
  {HashC shapeHash = HashA shapeHash. HashA class shapeHash = HashA shapeHash} printNl.

  "--- sensible aux variables, à leur ordre, à la superclasse ; la sous-classe suit (Merkle)"
  d := [:sup :ivars | Deployer new defineClass: 'HashA' superclass: sup instVarNames: ivars classVars: #()].
  d value: 'Object' value: #('y' 'x').
  {HashA shapeHash = h. HashB shapeHash = b} printNl.
  d value: 'Object' value: #('x' 'y' 'w').
  {HashA shapeHash = h. HashB shapeHash = b. HashB allInstVarNames} printNl.
  d value: 'Object' value: #('x' 'y').
  {HashA shapeHash = h. HashB shapeHash = b} printNl.
  d value: 'HashC' value: #().
  {HashA shapeHash = h. HashB shapeHash = b. HashB allInstVarNames} printNl.
  d value: 'Object' value: #('x' 'y').
  {HashA shapeHash = h. HashB shapeHash = b} printNl.

  "--- descripteur : format, champs, parent (nil ou '' : aucun) ; à plat ≠ avec parent"
  s1 := ClassShape name: 'P' format: 0 fieldNames: #(#a #b) parentHash: nil.
  s2 := ClassShape name: 'P' format: 0 fieldNames: #('a' 'b') parentHash: nil.
  {s1 sameShapeAs: s2. s1 fieldNames} printNl.
  {(ClassShape name: 'P' format: 1 fieldNames: #('a' 'b') parentHash: nil) sameShapeAs: s1.
   (ClassShape name: 'P' format: 0 fieldNames: #('ab') parentHash: nil) sameShapeAs: s1.
   (ClassShape name: 'P' format: 0 fieldNames: #('a' 'b') parentHash: '') sameShapeAs: s1.
   (ClassShape name: 'P' format: 0 fieldNames: #('a' 'b') parentHash: Object shapeHash) sameShapeAs: s1} printNl.
  "longueurs préfixées : pas de confusion entre ('ab' 'c') et ('a' 'bc')"
  ((ClassShape name: 'Q' format: 0 fieldNames: #('ab' 'c') parentHash: nil)
    sameShapeAs: (ClassShape name: 'Q' format: 0 fieldNames: #('a' 'bc') parentHash: nil)) printNl.
  "nom non ASCII : longueur en octets"
  (ClassShape name: 'Été' format: 0 fieldNames: #('ça') parentHash: nil) canonicalBytes printNl.
  "formats des classes du noyau"
  {String shape format. Array shape format. Object shape format} printNl.
  s1 printNl.
]
