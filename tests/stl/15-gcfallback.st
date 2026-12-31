"Primitives d'allocation sans travail du GC sans borne (plan « mémoire », étape 2) : au maximum du
 tas (64 Mo dans les harnais), basicNew: échoue faute de place et son repli collecte par tranches
 (Smalltalk gc) puis refait l'essai ; ce qui ne tient toujours pas donne une erreur ordinaire, pas le
 tas plein fatal"
Eval [ | keep a r n |
  "all the free space but 12 MB kept live, beside the kernel (with its symbol table, a heap object
   since contract 7): sized from what the kernel leaves, so the test does not depend on its size"
  Smalltalk gcAtOnce.
  n := ((Smalltalk gcStats at: #heapMaxBytes) - (Smalltalk gcStats at: #liveBytes) - 12000000) // 800016.
  keep := (1 to: n) collect: [:i | Array new: 100000].
  "80 Mo de morts : le tas atteint son maximum"
  1 to: 100 do: [:i | a := Array new: 100000].
  a size printNl.
  ((Smalltalk gcStats at: #heapBytes) <= (Smalltalk gcStats at: #heapMaxBytes)) printNl.
  "24 Mo : ne tient pas, même après collecte"
  r := [Array new: 3000000] on: Error do: [:e | e messageText].
  r printNl.
  ([String new: 25000000] on: Error do: [:e | e messageText]) printNl.
  "les 40 Mo rendus : le repli collecte, le second essai réussit"
  keep := nil.
  (Array new: 3000000) size printNl.
  (keep isNil and: [a size = 100000]) printNl
]
