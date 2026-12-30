"Third boot, after the simulated power cut: the state committed before it, whole."
Eval [
  Transcript showCr: (Fs read: '/data/a.txt').
  Transcript showCr: (Fs names: '/data') printString.
  Transcript showCr: 'big: ', (Fs size: '/data/big') printString
]
