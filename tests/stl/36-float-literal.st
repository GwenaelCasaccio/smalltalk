"Nombres, étape 4 : littéraux flottants (chiffres . chiffres, exposant facultatif e [-] chiffres),
 dans les deux lexers, les deux parsers et les deux compilateurs (mêmes jetons, mêmes arbres,
 mêmes méthodes) ; valeurs, classes, tableaux littéraux, signe, écriture relue, coloration"
Object subclass: FlLit [
  half [ ^0.5 ]
  big [ ^1.5e300 ]
  tiny [ ^-2.5e-3 ]
  arr [ ^#(1.5 -2.25 3 1.0e16 x) ]
  sum [ ^3 - -2.5 + 1.25 ]
]

Eval [
  | srcs same tree comp m1 m2 lits ok |
  srcs := #('3.14' '-2.5e-3' '1.0e16' '1.5e300' '1.0e400' '1.0e-400' 'x := 1. y := 2.5'
    '3-2.5' '3 - -2.5' '#(1.5 -2.25 3)' '2.5e' '2.5e-' '2.5exp' '16r1.5' '1.' '0.0' '-0.0'
    '123456789012345678901234567890.5' '2.5x' '1.5e10x').
  '--- jetons' displayNl.
  (srcs allSatisfy: [:s | (StScanner tokensOf: s) = (StScanner lispTokensOf: s)]) printNl.
  ((StScanner tokensOf: '-2.5e-3 1.') collect: [:t | t first -> (t at: 3)]) printNl.
  '--- arbres' displayNl.
  (srcs allSatisfy: [:s | (#(0 1 3) allSatisfy: [:f |
    (StParser dump: s kind: 0 flags: f) = (StParser lispDump: s kind: 0 flags: f)])]) printNl.
  (StParser lispDump: 'x := #(1.5 -2.25) , {-0.0. 1.0e16}' kind: 0 flags: 0) displayNl.
  '--- méthodes' displayNl.
  ok := true.
  #(#half #big #tiny #arr #sum) do: [:sel |
    m1 := StCompiler compile: (FlLit sourceCodeAt: sel) in: FlLit install: false.
    m2 := StCompiler primLispCompile: (FlLit sourceCodeAt: sel) in: FlLit.
    (#(1 2 3 5 6 8 10 11) allSatisfy: [:i | (m1 instVarAt: i) = (m2 instVarAt: i)]) ifFalse: [ok := false].
    (m1 instVarAt: 4) size = (m2 instVarAt: 4) size ifFalse: [ok := false].
    (m1 instVarAt: 4) with: (m2 instVarAt: 4) do: [:a :b |
      (a class == b class and: [a = b]) ifFalse: [ok := false]]].
  ok printNl.
  '--- valeurs' displayNl.
  {FlLit new half. FlLit new big. FlLit new tiny. FlLit new arr. FlLit new sum} printNl.
  {FlLit new half class. FlLit new big class. 1.0e400 class. 1.0e400 isInfinite. 1.0e-400 = 0} printNl.
  {3.14. 0.1 + 0.2. -0.0. 2.5 * 4. 7 / 2.0. 1.0e16. 123456789012345678901234567890.5} printNl.
  {1.5 isFloat. 0.5 = (1 / 2). (FlLit new arr at: 2) class. 1.25 printString} printNl.
  x := 1. y := 2.5. {x. y} printNl.
  '--- relecture' displayNl.
  ((#(3.14 -2.5e-3 1.0e16 1.5e300 0.1 1.0e-7) collect: [:v |
      (Compiler evaluate: v printString) = v]) allSatisfy: [:b | b]) printNl.
  tree := StParser parseProgram: 'x := -2.5e-3 + #(1.0e16 -0.5) size - -1.5 max: 0.25'.
  tree formattedCode displayNl.
  ((StParser parseProgram: tree formattedCode) = tree) printNl.
  '--- coloration' displayNl.
  s := 'x := 2.5e-3 + 1.0'.
  r := OrderedCollection new.
  Highlighter scan: s from: nil do: [:a :b :k | k == #number ifTrue: [r add: (s copyFrom: a to: b)]].
  r asArray printNl.
  r := OrderedCollection new.
  Highlighter scanSlow: s from: nil do: [:a :b :k | k == #number ifTrue: [r add: (s copyFrom: a to: b)]].
  r asArray printNl
]
