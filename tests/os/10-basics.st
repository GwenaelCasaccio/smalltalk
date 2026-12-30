"Bare-metal system (epic #81, step 2): the Smalltalk kernel resumed from its image in QEMU, a
 script on the serial console. Numbers (floats are soft-float in the kernel), strings,
 collections, exceptions, classes compiled at run time, processes and the timer."

Object subclass: OsProbe [
  | log |
  log [ ^log ifNil: [log := OrderedCollection new] ]
  note: x [ self log add: x ]
]

Eval [
  | p sem q |
  Transcript showCr: (3 + 4) printString.
  Transcript showCr: 100 factorial printString size printString.
  Transcript showCr: (2 raisedTo: 100) printString.
  Transcript showCr: (1/3 + (1/6)) printString.
  Transcript showCr: (0.1 + 0.2) printString.
  Transcript showCr: 2 sqrt printString.
  Transcript showCr: (10 raisedTo: 0.5) printString.
  Transcript showCr: 1.0e100 printString.
  Transcript showCr: ('hello world' asUppercase reverse).
  Transcript showCr: (#(5 3 9 1) asSortedCollection asArray) printString.
  Transcript showCr: ((1 to: 10) inject: 0 into: [:a :b | a + b]) printString.
  Transcript showCr: ([1/0] on: ZeroDivide do: [:e | e class name]) printString.
  Transcript showCr: ([nil foo] on: MessageNotUnderstood do: [:e | e message selector]) printString.
  p := OsProbe new.
  p note: 1; note: 2.
  Transcript showCr: p log printString.
  sem := Semaphore new.
  q := OrderedCollection new.
  [q add: #child. sem signal] fork.
  sem wait.
  (Delay forMilliseconds: 20) wait.
  q add: #afterDelay.
  Transcript showCr: q printString.
  Transcript showCr: (Smalltalk at: #StExecutable) printString
]
