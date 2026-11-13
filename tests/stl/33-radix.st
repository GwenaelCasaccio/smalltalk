"Littéraux entiers en base (16rFF), écriture et relecture en base"
Eval [
  | err ws |
  "littéraux"
  16rFF printNl.
  16rff printNl.
  16rAbC printNl.
  2r1010 printNl.
  8r777 printNl.
  36rZZ printNl.
  36rzz printNl.
  10r99 printNl.
  -16rFF printNl.
  16r-FF printNl.
  (3 - 16r10) printNl.
  #(16r10 2r11 -8r7 16r-a) printNl.
  {16rFF. 2r1} printNl.
  (16rFF + 1) printNl.
  (16rFF max: 2r1) printNl.
  "bornes : SmallIntegers de la VM sur 63 bits"
  16r3FFFFFFFFFFFFFFF printNl.
  -16r4000000000000000 printNl.
  16r-4000000000000000 printNl.
  4611686018427387903 printNl.
  -4611686018427387904 printNl.
  2r11111111111111111111111111111111111111111111111111111111111111 printNl.
  (16r3FFFFFFFFFFFFFFF = 4611686018427387903) printNl.
  "pas un littéral en base : 99r1 = 99 suivi du message r1"
  err := [Compiler evaluate: '99r1'] on: Error do: [:e | e messageText].
  err printNl.
  "erreurs de compilation"
  #('16rG' '16r' '2r102' '16rFG' '1r0' '37r1' '16r1FFFFFFFFFFFFFFFF' '16r4000000000000000'
    '-16r4000000000000001' '4611686018427387904' '-16r-1' '16r-' '2r 1') do: [:src |
    err := [Compiler evaluate: src. 'compilé'] on: Error do: [:e | e messageText].
    Transcript showCr: src , ' -> ' , err printString].
  "écriture"
  (255 printString: 16) printNl.
  (255 printString: 2) printNl.
  (-255 printString: 16) printNl.
  (255 radix: 16) printNl.
  (-255 radix: 16) printNl.
  (255 printStringRadix: 2) printNl.
  (255 storeString: 16) printNl.
  (255 storeString: 10) printNl.
  (1295 printString: 36) printNl.
  (-4611686018427387904 radix: 16) printNl.
  (5 printPaddedWith: $0 to: 3) printNl.
  (-5 printPaddedWith: $0 to: 4) printNl.
  (255 printString: 16 paddedWith: $0 to: 4) printNl.
  (12345 printPaddedWith: $  to: 3) printNl.
  ws := WriteStream on: String new. 255 printOn: ws base: 8. ws contents printNl.
  "relecture"
  (Integer readFrom: 'FF' radix: 16) printNl.
  (Integer readFrom: 'ff' radix: 16) printNl.
  (Integer readFrom: '-1010' radix: 2) printNl.
  (Integer readFrom: '12' radix: 2) printNl.
  (Integer readFrom: '' radix: 16) printNl.
  (Integer readFrom: '1' radix: 37) printNl.
  (Integer readFrom: '3FFFFFFFFFFFFFFF' radix: 16) printNl.
  ([Integer readFrom: '4000000000000000' radix: 16] on: Error do: [:e | e messageText]) printNl.
  '16rFF' asNumber printNl.
  '-16rff' asNumber printNl.
  '16r-FF' asNumber printNl.
  '255' asNumber printNl.
  '16rG' asNumber printNl.
  '40r1' asNumber printNl.
  'abc' asNumber printNl.
  $f digitValue printNl.
  $F digitValue printNl.
  $7 digitValue printNl.
  "aller-retour"
  #(0 1 -1 255 -255 1073741823 4611686018427387903 -4611686018427387904) do: [:n |
    2 to: 36 do: [:b |
      ((n radix: b) asNumber = n and: [(Compiler evaluate: (n radix: b)) = n])
        ifFalse: [Transcript showCr: 'aller-retour raté ' , n printString , ' base ' , b printString]]].
  'fin' printNl
]
