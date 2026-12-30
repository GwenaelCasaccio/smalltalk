"Disk (epic #81, step 4), first boot on a blank disk: files written and synced, then a change
 left unsynced, which the kernel commits when the system stops."
Eval [
  | big |
  Fs mkdir: '/data'.
  Fs write: '/data/a.txt' with: 'first'.
  big := String new: 300000.
  1 to: big size do: [:i | big at: i put: (Character value: i \\ 251)].
  Fs write: '/data/big' with: big.
  Fs fsync: '/data/a.txt'.
  Transcript showCr: 'synced'.
  Fs append: '/data/a.txt' with: ' second'.
  Transcript showCr: (Fs names: '/data') printString
]
