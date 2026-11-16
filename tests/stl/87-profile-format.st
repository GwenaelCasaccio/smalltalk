"Profileur : données d'un profil et écriture au format callgrind"
Eval [ | p main fib prim c |
  p := ProfileData events: #('Instr' 'Alloc').
  p cmd: 'fib.st'.
  main := p function: 'UndefinedObject>>doit' file: 'doit.st' line: 1.
  fib := p function: 'F>>fib:' file: 'F.st' line: 3.
  prim := p function: '<prim 1 +>' file: '<runtime>' line: 0.
  main addSelf: #(10 0) line: 1.
  fib addSelf: #(300 24) line: 4.
  fib addSelf: #(200 0) line: 3.
  c := main callTo: fib line: 2.
  c addCount: 1; addCosts: #(900 24).
  c := fib callTo: fib line: 4.
  c addCount: 8; addCosts: #(700 0).
  c := fib callTo: prim line: 4.
  c addCount: 9; addCosts: #(45 0).
  (fib callTo: prim line: 4) == c.
  prim addSelf: #(45 0) line: 0.
  p totals printNl.
  fib selfTotal printNl.
  fib inclusiveTotal printNl.
  fib callCount printNl.
  (p callsTo: fib) printNl.
  (p bySelf collect: [:f | f name]) printNl.
  Transcript show: p callgrindText ]
