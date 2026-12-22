"Mots de 64 bits dans des octets (ArrayedCollection>>word64At:, word64At:put:, primitives
 bytesWord64At et bytesWord64AtPut) : la primitive et son repli (grand entier au-delà de 2^62,
 erreurs) rendent les mêmes mots ; lecture et écriture des images (88-imageheap.st)."
TestCase subclass: Word64Test [
  "mot attendu, calculé à part depuis les octets"
  expected: b at: i [ | w | w := 0. 7 to: 0 by: -1 do: [:k | w := w * 256 + (b basicAt: i + k)]. ^w ]
  testReadLittleEndian [
    | b |
    b := ByteArray new: 16.
    1 to: 16 do: [:i | b at: i put: i].
    (self expect: (b word64At: 1)) to equal: 16r0807060504030201.
    (self expect: (b word64At: 9)) to equal: (self expected: b at: 9).
    "position quelconque (pas alignée)"
    (self expect: (b word64At: 3)) to equal: 16r0A09080706050403
  ]
  testStringAndByteArrayAgree [
    | s b |
    s := String new: 12. b := ByteArray new: 12.
    1 to: 12 do: [:i | s basicAt: i put: i * 17 \\ 64. b at: i put: i * 17 \\ 64].
    1 to: 5 do: [:i | (self expect: (s word64At: i)) to equal: (b word64At: i)]
  ]
  "au-delà d'un SmallInteger : la primitive échoue, le repli rend le même mot en grand entier"
  testLargeWordsByTheFallback [
    | b |
    b := ByteArray new: 8.
    b word64At: 1 put: SmallInteger maxVal.
    (self expect: (b word64At: 1)) to equal: SmallInteger maxVal.
    b word64At: 1 put: SmallInteger maxVal + 1.
    (self expect: (b word64At: 1)) to equal: SmallInteger maxVal + 1.
    b word64At: 1 put: 18446744073709551615.
    (self expect: (b word64At: 1)) to equal: 18446744073709551615.
    (self expect: (b asArray allSatisfy: [:x | x = 255])) to beTrue.
    b word64At: 1 put: 9223372036854775808.
    (self expect: (b word64At: 1)) to equal: 9223372036854775808.
    (self expect: (b at: 8)) to equal: 128
  ]
  testWriteThenRead [
    | b values |
    b := ByteArray new: 20.
    values := {0. 1. 255. 256. 65535. 4294967296. 16r0123456789ABCDEF. SmallInteger maxVal}.
    values do: [:v |
      1 to: 13 do: [:i |
        (self expect: (b word64At: i put: v)) to equal: v.
        (self expect: (b word64At: i)) to equal: v.
        (self expect: (self expected: b at: i)) to equal: v]]
  ]
  "bornes : la primitive échoue, le repli signale une erreur (indice hors des bornes, valeur refusée)"
  testBoundsAndRefusals [
    | b |
    b := ByteArray new: 8.
    (self expect: [b word64At: 0] ) to raise: Error.
    (self expect: [b word64At: 2] ) to raise: Error.
    (self expect: [b word64At: 1 put: -1] ) to raise: Error.
    (self expect: [b word64At: 1 put: 18446744073709551616] ) to raise: Error.
    (self expect: [b word64At: 2 put: 1] ) to raise: Error.
    (self expect: [b word64At: 1 put: nil] ) to raise: Error.
    (self expect: [(ByteArray new: 7) word64At: 1] ) to raise: Error.
    (self expect: (b asArray allSatisfy: [:x | x = 0])) to beTrue
  ]
  "un objet gelé (symbole) se lit, ne s'écrit pas"
  testFrozen [
    | s |
    s := #abcdefghij.
    (self expect: (s word64At: 1)) to equal: (self expected: s at: 1).
    (self expect: [s word64At: 1 put: 0] ) to raise: Error.
    (self expect: s) to equal: #abcdefghij
  ]
  "les mots d'une image écrite puis relue par ImageWordBuffer et ImageWords"
  testImageWords [
    | out b |
    out := WriteStream on: String new.
    b := ImageWordBuffer on: out.
    b putWord: 0; putWord: 12345; putWord: -1; putWord: SmallInteger maxVal + 7.
    b putBytesOf: 'abc' size: 3.
    b flush.
    out := out contents.
    (self expect: out size) to equal: 40.
    (self expect: (ImageWords wordIn: out at: 1)) to equal: 0.
    (self expect: (ImageWords wordIn: out at: 9)) to equal: 12345.
    (self expect: (ImageWords wordIn: out at: 17)) to equal: 18446744073709551615.
    (self expect: (ImageWords wordIn: out at: 25)) to equal: SmallInteger maxVal + 7.
    (self expect: ((33 to: 40) collect: [:i | out basicAt: i]) asArray) to equal: #(97 98 99 0 0 0 0 0)
  ]
]
