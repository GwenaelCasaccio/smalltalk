"Parcours du tas par pas (HeapWalker, prim 189) et allInstances au-dessus : instances directes
 trouvées (jeunes comprises, après la collecte), objets morts jamais rendus, filtre fait par la
 primitive (aucun message aux objets parcourus), préemption entre deux pas, refus et erreurs"
Object subclass: HwA [
  | n |
  n [ ^n ]
  n: x [ n := x ]
]
HwA subclass: HwB [
]
"mandataire (comme FarRef) : class et tout message inconnu sont comptés (le parcours ne doit rien
 lui envoyer)"
Object subclass: HwProxy [
  class [ Smalltalk at: #HwSent put: (Smalltalk at: #HwSent) + 1. ^HwProxy ]
  doesNotUnderstand: aMessage [ Smalltalk at: #HwSent put: (Smalltalk at: #HwSent) + 1. ^nil ]
]
HwA class extend [
  "instances dans une méthode : rien ne reste sur la pile du do-it"
  makeGarbage: k [ 1 to: k do: [:i | HwA new n: i]. ^nil ]
]
Eval [
  | keep all r w count |
  Smalltalk at: #HwSent put: 0.
  keep := (1 to: 50) collect: [:i | HwA new n: i].
  keep := keep , ((1 to: 7) collect: [:i | HwB new n: i]).
  HwA makeGarbage: 500.
  all := HwA allInstances.
  "les mortes ne sont pas rendues (collecte avant), les sous-classes non plus"
  {all size. (all collect: [:a | a n]) asSet size. HwB allInstances size} printNl.
  "un mandataire dans le tas : trouvé par sa classe, aucun message reçu"
  keep := keep , {HwProxy basicNew. HwProxy basicNew}.
  {HwProxy allInstances size. Smalltalk at: #HwSent} printNl.
  "tous les objets (filtre nil) : beaucoup, dont les nôtres ; jamais de contexte"
  count := 0. r := 0.
  (HeapWalker on: nil) do: [:o | count := count + 1].
  (HeapWalker on: thisContext class) do: [:o | r := r + 1].
  {count > 1000. r. Smalltalk at: #HwSent} printNl.
  "pas minuscules : même résultat"
  HeapWalker step: 3.
  {HwA allInstances size. HwB allInstances size} printNl.
  HeapWalker step: 4096.
  "fin : le parcours est fini, un autre do: ne rend plus rien"
  w := HeapWalker on: HwB.
  count := 0. w do: [:o | count := count + 1].
  w do: [:o | count := count + 100].
  {count. w isDone} printNl.
  "erreurs"
  r := [(HeapWalker on: 3) do: [:o | nil]] on: Error do: [:e | e messageText].
  r printNl.
  "curseur forgé (objet jeune) : refusé"
  w := HeapWalker on: nil.
  w instVarAt: 1 put: Object new; instVarAt: 2 put: 0.
  r := [w do: [:o | nil]. #fini] on: Error do: [:e | e class name].
  r printNl.
  keep size printNl
]
"préemption : un processus plus prioritaire, réveillé par un Delay, tourne pendant le parcours"
Eval [
  | keep log p sem |
  keep := (1 to: 3000) collect: [:i | HwA new n: i].
  log := OrderedCollection new.
  sem := Semaphore new.
  HeapWalker step: 16.
  p := [(Delay forMilliseconds: 1) wait. log add: #reveil. sem signal] newProcess.
  p priority: Processor activePriority + 1.
  p resume.
  log add: #debut.
  log add: HwA allInstances size.
  HeapWalker step: 4096.
  sem wait.
  log asArray printNl
]
"allocations pendant le parcours (collectes mineures, cycle incrémental de l'ancien tas qui avance
 entre les pas : objets promus, balayés, grisés) ; tas cohérent ensuite ; le compte reste juste"
Eval [
  | keep junk n gcs0 |
  keep := (1 to: 2000) collect: [:i | HwA new n: i].
  gcs0 := Smalltalk gcStats at: #minorCollections.
  HeapWalker step: 64.
  n := 0. junk := nil.
  (HeapWalker on: HwA) do: [:o |
    n := n + 1.
    junk := (1 to: 40) collect: [:i | Array new: 30].
    o n isNil ifTrue: [n := n - 1000000]].
  HeapWalker step: 4096.
  {n >= 2000. ((Smalltalk gcStats at: #minorCollections) - gcs0) > 0. (Lisp evaluate: '(heap-verify)')} printNl.
  {HwA allInstances size >= 2000. (Lisp evaluate: '(heap-verify)')} printNl.
  keep size printNl
]
