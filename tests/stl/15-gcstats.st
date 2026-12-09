"Statistiques du ramasse-miettes (Smalltalk gcStats)"
Eval [ | s0 s1 keys w0 w1 junk |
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
  ((s1 at: #largestFreeBytes) > ((s1 at: #heapBytes) // 4)) printNl.
  "travail du GC fait par l'allocation : au total et au processus qui alloue (instructions
   virtuelles) ; les collectes demandées (Smalltalk gc) n'y comptent pas"
  s0 := Smalltalk gcStats. w0 := Processor activeProcess gcInstructions.
  1 to: ((s0 at: #edenBytes) // 50) do: [:i | Array new: 10].
  s1 := Smalltalk gcStats. w1 := Processor activeProcess gcInstructions.
  {(s1 at: #gcInstructions) > (s0 at: #gcInstructions). w1 > w0.
   (w1 - w0) <= ((s1 at: #gcInstructions) - (s0 at: #gcInstructions))} printNl.
  s0 := Smalltalk gcStats.
  Smalltalk gc.
  ((Smalltalk gcStats at: #gcInstructions) = (s0 at: #gcInstructions)) printNl.
  "octets rendus par le dernier cycle : au moins des gros objets morts (alloués directement dans
   l'ancien tas ; de petits objets meurent jeunes, sans passer par lui)"
  junk := (1 to: 20) collect: [:i | Array new: 10000].
  "un cycle parti pendant l'allocation en rendrait une partie en se finissant : fini tant qu'ils vivent"
  Smalltalk gc.
  junk := nil.
  Smalltalk gc.
  ((Smalltalk gcStats at: #lastCycleFreedBytes) >= (20 * 10000 * 8)) printNl.
  "le champ est en lecture seule pour le Smalltalk"
  ([Processor activeProcess instVarAt: 15 put: 0. false] on: Error do: [:e | true]) printNl.
  "plus longues pauses, en instructions virtuelles (plan « mémoire », étape 8.0) : une collecte
   mineure, une collecte complète, une tranche, un compactage en ont fait ; la pause du chemin lent
   contient celle d'une collecte mineure ; ensemble mémorisé parcouru"
  Smalltalk gcAtOnce.
  s1 := Smalltalk gcStats.
  (#(#maxPauseInstructions #minorMaxInstructions #remarkMaxInstructions #stepMaxInstructions
     #fullMaxInstructions #compactMaxInstructions #sliceMaxInstructions #rememberedMax)
    collect: [:k | (s1 at: k) > 0]) printNl.
  ((s1 at: #maxPauseInstructions) >= (s1 at: #minorMaxInstructions)) printNl
]
