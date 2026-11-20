"Vats, étape 6 : imports faibles — une FarRef que plus personne ne tient est collectée et sa
 finalisation rend le compte à l'exportateur ({#rel}), qui oublie l'objet ; une FarRef encore
 tenue reste, et l'identité est gardée tant qu'elle vit"
Object subclass: VgProbe [ ping [ ^#pong ] ]
Object subclass: VgHelper [
  "l'enfant reçoit o et le garde dans une globale (sans rien laisser sur la pile du do-it)"
  VgHelper class >> give: o to: r [ ^(r evaluate: '[:x | Smalltalk at: #VgRef put: x. x ping]' with: o) wait ]
  VgHelper class >> fetchFrom: r [ (r evaluate: 'Smalltalk at: #VgColl put: OrderedCollection new') wait. ^nil ]
  VgHelper class >> sizeOfCollIn: r [ ^((r evaluate: 'VgColl') wait size) wait ]
  "attend (au plus 2 s) que bloc rende vrai"
  VgHelper class >> waitUntil: aBlock [
    | n |
    n := 0.
    [aBlock value or: [n > 200]] whileFalse: [Smalltalk gc. (Delay forMilliseconds: 10) wait. n := n + 1].
    ^aBlock value
  ]
]
Eval [
  | w r o slice keep |
  slice := Processor timeSlice: 0.
  w := VmWorld new.
  r := w root.
  o := VgProbe new.
  (VgHelper give: o to: r) printNl.
  w vatConnection exportCount printNl.
  "l'enfant lâche sa référence : sa collecte la trouve morte, l'hôte oublie l'objet"
  (r evaluate: 'Smalltalk at: #VgRef put: nil. Smalltalk gc. 1') wait printNl.
  (VgHelper waitUntil: [w vatConnection exportCount = 0]) printNl.
  "une référence de l'hôte vers un objet de l'enfant, lâchée par l'hôte : l'enfant l'oublie"
  VgHelper fetchFrom: r.
  (VgHelper waitUntil: [(w evaluate: '(VmChannel id: 0) vatConnection exportCount') = 0]) printNl.
  w vatConnection importCount printNl.
  "tenue : rien n'est rendu, et la même FarRef revient"
  keep := (r evaluate: 'VgColl') wait.
  Smalltalk gc.
  (VgHelper waitUntil: [true]) printNl.
  ((r evaluate: 'VgColl') wait == keep) printNl.
  (keep add: 3; size) wait printNl.
  (w evaluate: '(VmChannel id: 0) vatConnection exportCount') printNl.
  w kill.
  Processor timeSlice: slice
]
