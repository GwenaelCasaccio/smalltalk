"Distribution, étape 5 : superviseurs — un pour un (VM distantes), tous pour un, le reste pour un,
 enfant temporaire et transitoire, échec au lancement, intensité dépassée (le superviseur meurt et
 arrête ses enfants), superviseur dans un superviseur, arrêt"
Eval [
  | alpha beta p sup sub a b c old log waitFor alive n |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  alive := [:vm | (FarRef isFarRef: vm) ifTrue: [[vm isAlive wait] on: BrokenPromise do: [:e | false]] ifFalse: [vm isAlive]].
  VmWorld makeTemplate.
  beta := Node named: 'beta'.
  beta service: [:peer | NodeService new maxVms: 20; yourself].
  beta listenOn: 47540.
  alpha := Node named: 'alpha'.
  p := alpha connect: 'localhost:47540'.
  log := OrderedCollection new.

  "--- un pour un : seul l'enfant mort est relancé (VM distantes)"
  sup := Supervisor strategy: #oneForOne maxRestarts: 5 inMs: 10000.
  sup child: #a start: [p root spawn].
  sup child: #b start: [p root spawn].
  sup start.
  (waitFor value: [(sup childAt: #a) notNil and: [(sup childAt: #b) notNil]]) printNl.
  a := sup childAt: #a. b := sup childAt: #b.
  ((sup childAt: #a) evaluate: '20 + 1') wait printNl.
  a kill.
  (waitFor value: [(sup childAt: #a) notNil and: [(sup childAt: #a) ~~ a]]) printNl.
  ((sup childAt: #a) evaluate: '20 + 2') wait printNl.
  ((sup childAt: #b) == b) printNl.
  sup restartCount printNl.
  sup stop.
  sup state printNl.
  (waitFor value: [(alive value: b) not]) printNl.

  "--- tous pour un, le reste pour un (VM locales)"
  #(#oneForAll #restForOne) do: [:strategy |
    sup := Supervisor strategy: strategy maxRestarts: 5 inMs: 10000.
    sup child: #a start: [VmWorld fromTemplate].
    sup child: #b start: [VmWorld fromTemplate].
    sup child: #c start: [VmWorld fromTemplate].
    sup start.
    old := sup children collect: [:k | sup childAt: k].
    (sup childAt: #b) kill.
    (waitFor value: [(sup childAt: #b) notNil and: [(sup childAt: #b) ~~ (old at: 2)]]) printNl.
    (waitFor value: [sup children allSatisfy: [:k | (sup childAt: k) notNil]]) printNl.
    {strategy. (1 to: 3) collect: [:i | (sup childAt: (sup children at: i)) == (old at: i)]} printNl.
    (old select: [:w | w isAlive]) size printNl.
    sup stop].

  "--- temporaire : pas relancé ; transitoire : relancé sauf fin #normal"
  sup := Supervisor strategy: #oneForOne maxRestarts: 5 inMs: 10000.
  sup child: #t start: [VmWorld fromTemplate] restart: #temporary.
  sub := Supervisor strategy: #oneForOne maxRestarts: 1 inMs: 10000.
  sup child: #s start: [sub] restart: #transient.
  sup start.
  (sup childAt: #t) kill.
  waitFor value: [(sup childAt: #t) isNil].
  (sup childAt: #t) printNl.
  sup restartCount printNl.
  sub stop.
  (Delay forMilliseconds: 200) wait.
  sup restartCount printNl.
  sup stop.

  "--- échec au lancement : compté comme une mort ; intensité dépassée : le superviseur meurt"
  n := 0.
  sup := Supervisor strategy: #oneForOne maxRestarts: 2 inMs: 10000.
  sup child: #ok start: [VmWorld fromTemplate].
  sup child: #ko start: [n := n + 1. self error: 'lancement impossible'].
  sup whenDead: [:r | log add: r].
  sup start.
  (waitFor value: [log size = 1]) printNl.
  log removeFirst printNl.
  n printNl.
  sup state printNl.
  sup deathReason printNl.
  (sup childAt: #ok) printNl.

  "--- arbre : le sous-superviseur meurt (intensité), son parent le relance"
  sup := Supervisor strategy: #oneForOne maxRestarts: 3 inMs: 10000.
  n := 0.
  sup child: #sub start: [
    n := n + 1.
    sub := Supervisor strategy: #oneForOne maxRestarts: 0 inMs: 10000.
    sub child: #w start: [p root spawn].
    sub start.
    sub].
  sup start.
  (waitFor value: [(sub childAt: #w) notNil]) printNl.
  old := sub.
  (sub childAt: #w) kill.
  (waitFor value: [n = 2]) printNl.
  old state printNl.
  old deathReason printNl.
  (waitFor value: [(sub childAt: #w) notNil]) printNl.
  ((sub childAt: #w) evaluate: '3 * 3') wait printNl.
  sup stop.
  sub state printNl.
  beta close.
  Transcript showCr: 'fin'
]
