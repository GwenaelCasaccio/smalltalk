"Distributed nodes: B (10.0.0.2) is node alpha and connects to beta (node-a.st)."
Eval [
  | alpha p |
  alpha := (Node named: 'alpha') secret: 'sesame'; yourself.
  p := alpha connect: '10.0.0.1:7000'.
  Transcript showCr: 'remote ', p remoteName printString.
  Transcript showCr: 'size ', (p root size) wait printString.
  Transcript showCr: 'sum ', (p root inject: 0 into: [:a :b | a + b]) wait printString.
  (p root add: 6) wait.
  p close.
  alpha close
]
