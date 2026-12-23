"Bibliothèque des programmes des VM enfants (tests/vmchildren.rs, vmpool.rs, vmpriority.rs ;
 épique #299, étape 10i-3c) : mise devant un programme dont la première ligne est avec kids entre
 guillemets doubles. Options d'un fork : l'élément de démarrage k (0 à 7) pour le site k, green
 s'il manque ; paramètres entiers : éléments 8 à 11. Tout est lu par Kids init, avant le premier
 fork : les copies l'ont dans leur mémoire."
SysModule subclass: Kids [
  "zones du tas : messages (4096), nombre (64), texte d'un fork (512), éléments (12 x 256 : la
   longueur, ou -1, puis les octets)"
  Kids class >> buf [
    <inline>
    ^Memory heapBase
  ]
  Kids class >> num [
    <inline>
    ^Memory heapBase + 4096
  ]
  Kids class >> txt [
    <inline>
    ^Memory heapBase + 4160
  ]
  Kids class >> item: k [
    <inline>
    ^Memory heapBase + 4672 + (256 * k)
  ]
  "mémoire libre pour le programme"
  Kids class >> free [ ^Memory heapBase + 8192 ]
  Kids class >> onMsg: n [ ^0 ]
  Kids class >> init [
    | k n d |
    k := 0.
    [k < 12] whileTrue: [
      d := self item: k.
      n := self decimal: k into: self num.
      n := Sys op: 60 p1: self num l1: n p2: 0 l2: 0.
      (n >= 0 and: [n < 240]) ifTrue: [Sys op: 21 p1: d + 8 l1: n p2: 0 l2: 0] ifFalse: [n := -1].
      Memory at: d put: n.
      k := k + 1].
    Sys handler: #onMsg: at: 19.
    ^0
  ]
  "n en décimal à b (signé) ; rend le nombre d'octets"
  Kids class >> decimal: n into: b [
    | k v t i neg |
    neg := n < 0.
    neg ifTrue: [Memory u8At: b put: 45. ^1 + (self decimal: n negated into: b + 1)].
    k := 0.
    v := n.
    [v > 0 or: [k = 0]] whileTrue: [k := k + 1. v := v quo: 10].
    v := n.
    i := k.
    [i > 0] whileTrue: [
      i := i - 1.
      t := v quo: 10.
      Memory u8At: b + i put: $0 + (v - (t * 10)).
      v := t].
    ^k
  ]
  "entier écrit en décimal (signé) aux n octets de p"
  Kids class >> parse: p count: n [
    | i v neg |
    i := 0.
    v := 0.
    neg := (n > 0) and: [(Memory u8At: p) = 45].
    neg ifTrue: [i := 1].
    [i < n] whileTrue: [v := v * 10 + ((Memory u8At: p + i) - $0). i := i + 1].
    neg ifTrue: [^v negated].
    ^v
  ]
  "copie la chaîne s (terminée par 0) à d ; rend sa longueur"
  Kids class >> put: s at: d [
    | n |
    n := Memory stringLength: s.
    Memory copyTo: d from: s count: n.
    ^n
  ]
  "copie l'élément k à d, ou la chaîne s s'il manque ; rend la longueur"
  Kids class >> item: k or: s at: d [
    | n |
    n := Memory at: (self item: k).
    n < 0 ifTrue: [^self put: s at: d].
    Memory copyTo: d from: (self item: k) + 8 count: n.
    ^n
  ]
  "élément k en entier, ou v s'il manque"
  Kids class >> param: k or: v [
    | n |
    n := Memory at: (self item: k).
    n < 0 ifTrue: [^v].
    ^self parse: (self item: k) + 8 count: n
  ]
  Kids class >> spawnText: p count: n [ ^Sys op: 76 p1: p l1: n p2: 0 l2: 0 ]
  "op sur le texte s (chaîne)"
  Kids class >> op: op text: s [ ^Sys op: op p1: s l1: (Memory stringLength: s) p2: 0 l2: 0 ]
  "op sur le texte du nombre id"
  Kids class >> op: op id: id [
    | n |
    n := self decimal: id into: self num.
    ^Sys op: op p1: self num l1: n p2: 0 l2: 0
  ]
  "op sur le texte id puis s"
  Kids class >> op: op id: id then: s [
    | n |
    n := self decimal: id into: self txt.
    Memory u8At: self txt + n put: 32.
    n := n + 1 + (self put: s at: self txt + n + 1).
    ^Sys op: op p1: self txt l1: n p2: 0 l2: 0
  ]
  "op sur le texte a b (deux nombres)"
  Kids class >> op: op id: a and: b [
    | n |
    n := self decimal: a into: self txt.
    Memory u8At: self txt + n put: 32.
    n := n + 1 + (self decimal: b into: self txt + n + 1).
    ^Sys op: op p1: self txt l1: n p2: 0 l2: 0
  ]
  "fork : options du site k, puis les zones copiées [0, fin du tas)"
  Kids class >> spawn: k [
    | n |
    n := self item: k or: 'green' at: self txt.
    n := self zonesAt: n.
    ^self spawnText: self txt count: n
  ]
  "fork avec les options s (chaîne)"
  Kids class >> spawnWith: s [
    | n |
    n := self put: s at: self txt.
    n := self zonesAt: n.
    ^self spawnText: self txt count: n
  ]
  Kids class >> zonesAt: n0 [
    | n |
    n := n0.
    Memory u8At: self txt + n put: 32.
    n := n + 1 + (self decimal: Memory heapEnd into: self txt + n + 1).
    Memory u8At: self txt + n put: 32.
    ^n + 1 + (self decimal: Memory heapEnd into: self txt + n + 1)
  ]
  "copie de la VM id : options de l'élément k (from= s'il manque) suivies du numéro"
  Kids class >> spawnFrom: id site: k [
    | n |
    n := self item: k or: 'from=' at: self txt.
    n := n + (self decimal: id into: self txt + n).
    ^self spawnText: self txt count: n
  ]
  Kids class >> send: id at: s count: n [
    | k |
    k := self decimal: id into: self num.
    ^Sys op: 77 p1: self num l1: k p2: s l2: n
  ]
  "message de id dans buf : sa longueur, ou < 0"
  Kids class >> recv: id [
    | n |
    n := self op: 78 id: id.
    n >= 0 ifTrue: [Sys op: 21 p1: self buf l1: 4096 p2: 0 l2: 0].
    ^n
  ]
  Kids class >> state: id [ ^self op: 79 id: id ]
  Kids class >> kill: id [ ^self op: 80 id: id ]
  Kids class >> priority: id [ ^self op: 86 id: id ]
  "attend un message de id (sans échéance : la VM est garée)"
  Kids class >> wait: id [
    | n |
    n := self recv: id.
    [n < 0] whileTrue: [
      Sys idle: -1.
      Sys enableInterrupts.
      Sys disableInterrupts.
      n := self recv: id].
    ^n
  ]
  Kids class >> pause: us [
    Sys idle: us.
    Sys enableInterrupts.
    Sys disableInterrupts.
    ^0
  ]
  Kids class >> sendInt: id value: v [
    | n b |
    b := self txt + 256.
    n := self decimal: v into: b.
    ^self send: id at: b count: n
  ]
  Kids class >> recvInt: id [ ^self parse: self buf count: (self wait: id) ]
  "entier de id avant us microsecondes, ou -1"
  Kids class >> recvInt: id before: us [
    | n end |
    end := Sys clock + us.
    n := self recv: id.
    [n < 0 and: [Sys clock < end]] whileTrue: [self pause: 1000. n := self recv: id].
    n < 0 ifTrue: [^-1].
    ^self parse: self buf count: n
  ]
  "enfant : compte jusqu'au premier message du parent, puis rend son compte"
  Kids class >> countUntilAsked [
    | c |
    c := 0.
    [(self recv: 0) < 0] whileTrue: [c := c + 1].
    ^self sendInt: 0 value: c
  ]
]
