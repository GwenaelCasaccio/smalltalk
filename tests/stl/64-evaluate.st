Object subclass: Counter [
  | n |
  init [ n := 10 ]
]

Eval [
  | c r out |
  (Compiler evaluate: '3 + 4') printNl.
  (Compiler evaluate: '| a b | a := 6. b := 7. a * b') printNl.
  (Compiler evaluate: '') printNl.
  (Compiler evaluate: '^5. 6') printNl.
  (Compiler evaluate: '#(1 2 3) inject: 0 into: [:s :e | s + e]') printNl.

  "évaluation dans le contexte d'un objet : self et ses variables d'instance"
  c := Counter new init; yourself.
  (Compiler evaluate: 'n + 1' for: c) printNl.
  Compiler evaluate: 'n := n * 3' for: c.
  (Compiler evaluate: 'n' for: c) printNl.
  (Compiler evaluate: 'self class' for: c) printNl.
  (Compiler evaluate: 'self + 1' for: 41) printNl.
  (Compiler evaluate: 'self name' for: Counter) printNl.

  "imbrication : une évaluation qui en lance une autre"
  (Compiler evaluate: '(Compiler evaluate: ''2 * 3'') + 1') printNl.

  "erreurs de compilation et d'exécution"
  r := [Compiler evaluate: '3 +'] on: CompileError do: [:e | e messageText].
  r printNl.
  r := [Compiler evaluate: '1.
2 ]'] on: CompileError do: [:e | e line].
  r printNl.
  r := [Compiler evaluate: '1/0'] on: ZeroDivide do: [:e | 'zero'].
  r printNl.
  r := [Compiler evaluate: 'nil foo'] on: MessageNotUnderstood do: [:e | e messageText].
  r printNl.
  r := [Compiler evaluate: '[:x | x] value'] on: Error do: [:e | e messageText].
  r printNl.

  "le résultat d'une méthode compilée peut être réutilisé"
  r := Compiler compile: 'self * self' for: 0.
  (r valueWithReceiver: 7) printNl.
  (r valueWithReceiver: 9) printNl.

  "redirection du Transcript"
  out := Transcript capture: [Transcript show: 'captured'; cr. 42 printNl].
  out size printNl.
  out printNl.
  Transcript isRedirected printNl.
  out := Transcript capture: [
    Transcript show: 'a'.
    Transcript show: (Transcript capture: [Transcript show: 'inner']) size printString.
    Transcript show: 'b'].
  out printNl.
  out := [Transcript capture: [Transcript show: 'x'. 1/0]] on: ZeroDivide do: [:e | 'restored'].
  out printNl.
  Transcript isRedirected printNl.
  out := Transcript capture: [Compiler evaluate: 'Transcript show: ''from eval''. 1'].
  out printNl
]
