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
  "parser du runtime : un pragma était sauté jusqu'au premier >, même dans un tableau littéral
   (<a: #(>) accepté, <a: #(x >) > refusé) ; StParser lit le tableau en entier"
  testPragmaLiteralArrays [
    #('o<z:#(>' 'o<o:#(' 'o<z:#(1 2>' 'o<z:#(a)>' 'o<z:#(x>) >' 'o <a: #(1 #(2 >) $>) b: 3> ^1') do: [:src |
      #(0 3) do: [:f | (self expect: (StParser dump: src kind: 1 flags: f)) to equal: (StParser lispDump: src kind: 1 flags: f)]].
    (self expect: (StParser dump: '<c:''''#(' kind: 2 flags: 3)) to equal: (StParser lispDump: '<c:''''#(' kind: 2 flags: 3).
    (self expect: (StCompiler compile: 'o <z: #(x >) > ^1' in: Object install: false) isCompileError) to beFalse.
    (self expect: (StCompiler primLispCompile: 'o <z: #(x >) > ^1' in: Object) isArray) to beFalse
  ]
  "cible grammar : un texte en UTF-8 invalide décalait les positions (computeOffsets comptait 2 octets
   pour un octet invalide décodé en lui-même) : les noms capturés perdaient leur première lettre"
  testGrammarCaptureAfterInvalidUtf8 [
    | b s |
    b := #[45 45 32 255 10 103 114 97 109 32 61 32 34 120 34].
    s := String new: b size.
    1 to: b size do: [:i | s basicAt: i put: (b at: i)].
    (self expect: (MetaGrammar parse: s) rules first name) to equal: 'gram'
  ]
  "cible grammar : un ( collé à un nom engage les arguments ; MetaGrammar revenait à un appel suivi
   d'un groupe là où l'amorce refuse"
  testGrammarGluedArgumentsAreCommitted [
    (self expect: (MetaGrammar matches: 'a = token(st*op)')) to beFalse.
    (self expect: [GrammarBootParser parse: 'a = token(st*op)']) to raise: GrammarDefinitionError.
    (self expect: (MetaGrammar parse: 'a = token (st* op)') printString) to equal: (GrammarBootParser parse: 'a = token (st* op)') printString
  ]
]
