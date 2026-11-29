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
]
