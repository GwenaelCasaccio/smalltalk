"basicNew: d'un objet d'octets : la place se compte en octets (une chaîne de n caractères
 n'occupe pas n mots ; compter des mots refusait une chaîne de 1,5 Mo dans un tas de 16 Mo)"
Eval [ | s b big |
  s := String new: 1500000.
  s size printNl.
  s := nil.
  b := ByteArray new: 1500000.
  b size printNl.
  b := nil.
  "larger than the maximum size of the heap (read from gcStats, 128 MB in the harnesses): ordinary error"
  big := (Smalltalk gcStats at: #heapMaxBytes) + 1000000.
  ([String new: big] on: Error do: [:e | e messageText]) printNl.
  ([ByteArray new: big] on: Error do: [:e | e messageText]) printNl
]
