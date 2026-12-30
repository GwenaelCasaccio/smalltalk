"Several processors (epic #81, step 8): run on 4 processors without the virtual clock, so child
 VMs go to the VM's thread pool, whose threads the kernel runs on the other processors
 (tests/os/run.sh checks that they ran there). Data parallelism over 3 VMs gives the sequential
 results; containers made from the template, side by side, each with its own heap; a vat."
Eval [
  | w data seq work worlds answers |
  VmWorld makeTemplate.
  w := Workers new: 3.
  data := (1 to: 12) asArray.
  work := [:x | | s | s := 0. 1 to: 100000 do: [:i | s := s + (i \\ x)]. s].
  seq := data collect: work.
  ((w collect: [:x | | s | s := 0. 1 to: 100000 do: [:i | s := s + (i \\ x)]. s] over: data) = seq) printNl.
  (w inject: 0 into: [:a :b | a + b] over: (1 to: 1000) asArray) printNl.
  (w collect: [:s | s asUppercase] over: #('ab' 'cd' 'ef' 'gh')) printNl.
  ([w collect: [:x | 10 // (x - 5)] over: data] on: Error do: [:e | e class name]) printNl.
  w kill.
  worlds := (1 to: 3) collect: [:i | VmWorld fromTemplate].
  answers := worlds collect: [:v | v evaluate: '(1 to: 200000) inject: 0 into: [:a :b | a + b]'].
  answers printNl.
  ((worlds at: 1) evaluate: 'Smalltalk at: #ZzOne put: 1. Smalltalk includesKey: #ZzOne') printNl.
  ((worlds at: 2) evaluate: 'Smalltalk includesKey: #ZzOne') printNl.
  worlds do: [:v | v kill]
]
