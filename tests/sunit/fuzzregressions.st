"Entrées trouvées par le fuzzer (tests/fuzz.rs ; docs/fuzz.md), une par défaut corrigé : rejouées
 ici sur la VM ordinaire (sans le mode fuzz)"
TestCase subclass: FuzzRegressionTest [
  bytes: anArray [ | s | s := String new: anArray size. anArray doWithIndex: [:b :i | s at: i put: (Character value: b)]. ^s ]

  "Wire : caractère au-delà d'Unicode (le code Smalltalk de référence laissait passer jusqu'à
   Character value: : Error au lieu de WireError)"
  testWireCharacterBeyondUnicode [
    | b |
    b := self bytes: #(7 172 255 109).
    (self expect: [Wire decode: b]) to raise: WireError.
    (self expect: [Wire slowDecode: b]) to raise: WireError
  ]

  codec [ ^DbCodec on: DbSchema new ]
  decode: anArray [ ^self codec decode: (self bytes: anArray) resolve: [:oid | nil] ]

  "base objet : numéro de forme 0 (IndexOutOfRange au lieu de DbError)"
  testDbUnknownClassIdZero [ (self expect: [self decode: #(0)]) to raise: DbError ]
  "taille indexée démesurée : boucle sans fin, Error, ou tas plein fatal (trap 2)"
  testDbHugeIndexedSize [
    | c |
    c := self codec.
    c encode: #(1 2) refs: [:o | 1].
    #(#(1 255 255 255 255 255 0) #(1 133 235 112) #(1 255 255 6 255 255 255)) do: [:b |
      (self expect: [c decode: (self bytes: b) resolve: [:oid | nil]]) to raise: DbError]
  ]
  "caractère au-delà d'Unicode (Error, et la primitive l'acceptait)"
  testDbCharacterBeyondUnicode [
    | c |
    c := self codec.
    c encode: #(1) refs: [:o | 1].
    (self expect: [c decode: (self bytes: #(1 1 5 139 255 127)) resolve: [:oid | nil]]) to raise: DbError.
    (self expect: [(c slowOnly: true; yourself) decode: (self bytes: #(1 1 5 139 255 127)) resolve: [:oid | nil]]) to raise: DbError
  ]
  "symbole vide décodé après un autre : la primitive 219 rendait le texte du précédent (#sy)"
  testDbEmptySymbolAfterAnother [
    | c b |
    c := self codec.
    b := c encode: {#sym. '' asSymbol. #x. '' asSymbol} refs: [:o | 1].
    (self expect: (c decode: b resolve: [:oid | nil])) to equal: {#sym. '' asSymbol. #x. '' asSymbol}
  ]
  "un objet qui ne tiendrait pas dans le tas : erreur ordinaire, pas le tas plein fatal (trap 2)"
  testHugeAllocationIsAnOrdinaryError [
    (self expect: [Array new: 400000000]) to raise: Error.
    (self expect: (Array new: 3) size) to equal: 3
  ]
]
