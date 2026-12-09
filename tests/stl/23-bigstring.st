"basicNew: d'un objet d'octets : la place se compte en octets (une chaîne de n caractères
 n'occupe pas n mots ; compter des mots refusait une chaîne de 1,5 Mo dans un tas de 16 Mo)"
Eval [ | s b |
  s := String new: 1500000.
  s size printNl.
  s := nil.
  b := ByteArray new: 1500000.
  b size printNl.
  b := nil.
  "plus grande que la taille maximale du tas : erreur ordinaire"
  ([String new: 100000000] on: Error do: [:e | e messageText]) printNl.
  ([ByteArray new: 100000000] on: Error do: [:e | e messageText]) printNl
]
