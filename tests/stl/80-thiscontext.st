"thisContext : le contexte actif (méthode, bloc, do-it), ses expéditeurs ; affectation refusée"
Object subclass: TcProbe [
  here [ ^thisContext ]
  caller [ ^self callee ]
  callee [ ^thisContext sender method selector ]
  inBlock [ ^[thisContext] value ]
  receiverOfHere [ ^thisContext receiver == self ]
]
Eval [
  | p c |
  p := TcProbe new.
  c := p here.
  {c class. c method selector. c receiver == p} printNl.
  p caller printNl.
  p receiverOfHere printNl.
  ({p inBlock class. p inBlock method == (TcProbe compiledMethodAt: #inBlock)}) printNl.
  thisContext class printNl.
  ([Compiler evaluate: 'thisContext := 3' for: nil] on: Error do: [:e | e messageText]) printNl.
  ([Compiler evaluate: 'Object subclass: TcBad [ f [ thisContext := 3 ] ]' for: nil] on: Error do: [:e | 'refused']) printNl
]
"code d'un vat léger : refusé à la compilation"
Eval [ | v | v := Vat light: 'Tc'. ([(v evaluate: 'thisContext') wait] on: Error do: [:e | (e messageText indexOfSubstring: 'thisContext is not in the view') > 0]) printNl. v stop ]
