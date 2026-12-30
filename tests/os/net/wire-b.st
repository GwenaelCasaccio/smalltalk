"Two machines on one wire: B (10.0.0.2) connects to A (10.0.0.1, wire-a.st)."
Eval [
  | s |
  s := Socket connectTo: '10.0.0.1' port: 8000.
  s waitConnected.
  #('one' 'two' 'three') do: [:w | s sendLine: w. Transcript showCr: s nextLine].
  s sendLine: 'bye'.
  s close
]
