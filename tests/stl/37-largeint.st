"Nombres, étape 5 : grands entiers (LargePositiveInteger, LargeNegativeInteger) — débordement des
 SmallIntegers, arithmétique, division, comparaisons, bits, écriture et lecture, littéraux,
 conversions avec les flottants et les fractions"
Object subclass: LgLit [
  big [ ^123456789012345678901234567890 ]
  neg [ ^-16rFFFFFFFFFFFFFFFFFFFF ]
  arr [ ^#(1 4611686018427387904 -4611686018427387905 x) ]
  exp [ ^2e25 + 1e3 ]
  edge [ ^{4611686018427387903. -4611686018427387904. 16r-4000000000000000} ]
]

Eval [
  | srcs m1 m2 ok |
  srcs := #('123456789012345678901234567890' '-16rFFFFFFFFFFFFFFFFFFFF' '16r-FFFFFFFFFFFFFFFFFFFF'
    '4611686018427387903' '4611686018427387904' '-4611686018427387904' '-4611686018427387905'
    '1e10' '1e30' '-2e20' '25e2' '0e400' '1e' '1e10x' '2r1e3' '16r1e3' '1e10001' '1e99999999999999999999'
    '#(1 -99999999999999999999 99999999999999999999)' '99999999999999999999r1' '36rZZZZZZZZZZZZZZZZZZ').
  '--- deux compilateurs' displayNl.
  (srcs allSatisfy: [:s | (StScanner tokensOf: s) = (StScanner lispTokensOf: s)]) printNl.
  ((StScanner tokensOf: '1e30 -5 1e10001') collect: [:t | t first -> (t at: 3)]) printNl.
  (srcs allSatisfy: [:s | (#(0 1 3) allSatisfy: [:f |
    (StParser dump: s kind: 0 flags: f) = (StParser lispDump: s kind: 0 flags: f)])]) printNl.
  (StParser lispDump: 'x := #(1 -99999999999999999999) , {16rFFFFFFFFFFFFFFFFFFFF. 1e20}' kind: 0 flags: 0) displayNl.
  ok := true.
  #(#big #neg #arr #exp #edge) do: [:sel |
    m1 := StCompiler compile: (LgLit sourceCodeAt: sel) in: LgLit install: false.
    m2 := StCompiler primLispCompile: (LgLit sourceCodeAt: sel) in: LgLit.
    (#(1 2 3 5 6 8 10 11) allSatisfy: [:i | (m1 instVarAt: i) = (m2 instVarAt: i)]) ifFalse: [ok := false].
    (m1 instVarAt: 4) = (m2 instVarAt: 4) ifFalse: [ok := false]].
  ok printNl.
  {LgLit new big. LgLit new neg. LgLit new arr. LgLit new exp. LgLit new edge} printNl
]

Eval [
  | max min a b c f try big |
  max := SmallInteger maxVal. min := SmallInteger minVal.
  try := [:blk | [blk value printString] on: Error do: [:e | 'erreur : ' , e messageText]].
  '--- débordement' displayNl.
  {max + 1. (max + 1) class. max + 1 - 1. (max + 1 - 1) class. min - 1. (min - 1) class. min negated. min abs class} printNl.
  {max * max. (max * max) // max = max. min // -1. (min // -1) class. min quo: -1. min \\ -1. min rem: -1} printNl.
  {30 factorial. 50 factorial. 100 factorial printString size} printNl.
  {2 raisedTo: 100. (2 raisedTo: 100) negated. (2 raisedTo: 64) - (2 raisedTo: 64). ((2 raisedTo: 64) - (2 raisedTo: 64)) class} printNl.
  '--- division' displayNl.
  a := 100 factorial. b := 30 factorial + 7.
  c := a // b.
  {c * b + (a \\ b) = a. (a \\ b) < b. (a \\ b) >= 0} printNl.
  {a negated // b * b + (a negated \\ b) = a negated. (a negated \\ b) >= 0. (a quo: b negated) = (a quo: b) negated} printNl.
  {(a rem: b negated) = (a rem: b). (a negated rem: b) = (a rem: b) negated} printNl.
  {(10 raisedTo: 40) // (10 raisedTo: 20). (10 raisedTo: 40) \\ 7. ((10 raisedTo: 40) + 3) \\ (10 raisedTo: 20)} printNl.
  {(2 raisedTo: 200) // (2 raisedTo: 199). ((2 raisedTo: 200) - 1) // ((2 raisedTo: 100) - 1) = ((2 raisedTo: 100) + 1)} printNl.
  (try value: [(2 raisedTo: 100) // 0]) displayNl.
  (try value: [(2 raisedTo: 100) \\ 0]) displayNl.
  '--- comparaisons' displayNl.
  {max + 1 > max. min - 1 < min. (2 raisedTo: 70) = (2 raisedTo: 70). (2 raisedTo: 70) = (2 raisedTo: 71). (2 raisedTo: 70) < (2 raisedTo: 70) negated. 3 < (2 raisedTo: 70). 3 > (2 raisedTo: 70) negated} printNl.
  {(2 raisedTo: 70) hash = (2 raisedTo: 70) hash. {2 raisedTo: 70. 2 raisedTo: 70. 4 raisedTo: 35} asSet size. (2 raisedTo: 70) max: 5} printNl.
  {((1 to: 5) collect: [:i | (2 raisedTo: 64 + i) - i]) asSortedCollection asArray first. (2 raisedTo: 70) isInteger. (2 raisedTo: 70) even. ((2 raisedTo: 70) + 1) odd} printNl.
  '--- bits' displayNl.
  {1 bitShift: 100. (1 bitShift: 100) bitShift: -99. (2 raisedTo: 100) negated bitShift: -98. -1 bitShift: -200} printNl.
  {(2 raisedTo: 80) - 1 bitAnd: 16rFFFF. ((2 raisedTo: 80) bitOr: 1) - (2 raisedTo: 80). (2 raisedTo: 80) negated bitAnd: (2 raisedTo: 81) - 1. -1 bitXor: (2 raisedTo: 70)} printNl.
  {(2 raisedTo: 70) digitLength. ((2 raisedTo: 70) digitAt: 9). (2 raisedTo: 70) isLarge. 5 isLarge} printNl.
  '--- écriture et lecture' displayNl.
  {(2 raisedTo: 64) printString: 16. (2 raisedTo: 64) negated printString: 2. (2 raisedTo: 64) radix: 16} printNl.
  {Integer readFrom: '123456789012345678901234567890' radix: 10. Integer readFrom: '-FFFFFFFFFFFFFFFFFFFF' radix: 16. '99999999999999999999' asNumber} printNl.
  {(Integer readFrom: 100 factorial printString radix: 10) = 100 factorial. (Integer readFrom: ((2 raisedTo: 300) printString: 36) radix: 36) = (2 raisedTo: 300)} printNl.
  '--- littéraux' displayNl.
  {123456789012345678901234567890. -123456789012345678901234567890. 16rFFFFFFFFFFFFFFFFFFFF. 4611686018427387904. -4611686018427387904. -4611686018427387905} printNl.
  {-4611686018427387904 class. 4611686018427387904 class. 1e10. 1e30. 25e2. 0e400. #(1 99999999999999999999 -99999999999999999999)} printNl.
  '--- flottants et fractions' displayNl.
  {(2 raisedTo: 70) asFloat. (2 raisedTo: 70) + 0.5. 0.5 + (2 raisedTo: 70). (2 raisedTo: 70) asFloat truncated = (2 raisedTo: 70). 1.0e30 truncated. -1.5e20 truncated} printNl.
  {(2 raisedTo: 70) = (2 raisedTo: 70) asFloat. (2 raisedTo: 70) hash = (2 raisedTo: 70) asFloat hash. 1.0e300 truncated printString size. (10 raisedTo: 400) asFloat} printNl.
  {(2 raisedTo: 70) / (2 raisedTo: 68). (2 raisedTo: 70) / 6. ((2 raisedTo: 70) / 6) class. (1 / (2 raisedTo: 70)) * (2 raisedTo: 70). 1.0e20 rounded. 2.5e19 floor} printNl.
  '--- calcul' displayNl.
  f := 0. b := 1.
  200 timesRepeat: [c := f + b. f := b. b := c].
  f printNl.
  (1000 factorial printString copyFrom: 1 to: 20) displayNl.
  a := 3000 factorial.
  {a printString size. (Integer readFrom: a printString radix: 10) = a. (Integer readFrom: (a printString: 7) radix: 7) = a.
   (a printString: 16) size. a // (2999 factorial) . (a printString copyFrom: a printString size - 9 to: a printString size)} printNl.
  {(10 raisedTo: 47) printString size. ((10 raisedTo: 47) - 1) printString. (2 raisedTo: 47) printString. 16r1000000000000000000 printString: 16} printNl.
  ((1 to: 30) inject: 1 into: [:x :i | x * i]) = 30 factorial
]
