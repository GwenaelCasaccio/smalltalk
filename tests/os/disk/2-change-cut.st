"os: --append disk-cut=1"
"Second boot: the files of the first one are back; then a change whose commit loses power after
 its first block write (kernel word disk-cut=1): the next boot must find the state before it."
Eval [
  | big ok |
  Transcript showCr: (Fs read: '/data/a.txt').
  big := Fs read: '/data/big'.
  ok := big size = 300000.
  1 to: big size do: [:i | (big at: i) value = (i \\ 251) ifFalse: [ok := false]].
  Transcript showCr: 'big file intact: ', ok printString.
  Fs write: '/data/a.txt' with: 'third'.
  Fs write: '/data/new' with: 'lost'.
  Fs fsync: '/data/a.txt'.
  Transcript showCr: (Fs read: '/data/a.txt')
]
