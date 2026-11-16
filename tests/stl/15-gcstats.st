"Statistiques du ramasse-miettes (Smalltalk gcStats)"
Eval [ | s0 s1 keys |
  s0 := Smalltalk gcStats.
  keys := #(#collections #totalMicroseconds #maxMicroseconds #lastMicroseconds #copiedBytes #liveBytes #heapBytes #freeBytes).
  (keys allSatisfy: [:k | (s0 at: k) isInteger and: [(s0 at: k) >= 0]]) printNl.
  Smalltalk gc.
  s1 := Smalltalk gcStats.
  ((s1 at: #collections) = ((s0 at: #collections) + 1)) printNl.
  ((s1 at: #copiedBytes) = ((s0 at: #copiedBytes) + (s1 at: #liveBytes))) printNl.
  ((s1 at: #liveBytes) > 1000000) printNl.
  ((s1 at: #freeBytes) < (s1 at: #heapBytes)) printNl.
  ((s1 at: #maxMicroseconds) >= (s1 at: #lastMicroseconds)) printNl.
  ((s1 at: #totalMicroseconds) >= (s0 at: #totalMicroseconds)) printNl.
  "jeune génération : des objets de courte durée font des collectes mineures, pas complètes"
  1 to: ((s1 at: #edenBytes) // 100) do: [:i | Array new: 10].
  s0 := Smalltalk gcStats.
  ((s0 at: #minorCollections) > (s1 at: #minorCollections)) printNl.
  ((s0 at: #edenBytes) > 0) printNl.
  ((s0 at: #minorMaxMicroseconds) >= 0) printNl.
  "compactage à la demande : la place libre de l'ancien tas d'un seul tenant"
  Smalltalk compact.
  s1 := Smalltalk gcStats.
  ((s1 at: #compactions) = ((s0 at: #compactions) + 1)) printNl.
  ((s1 at: #largestFreeBytes) > ((s1 at: #heapBytes) // 4)) printNl
]
