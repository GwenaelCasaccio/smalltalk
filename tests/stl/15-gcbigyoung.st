"Gros objets jeunes (plan « mémoire », étape 8.2) : un gros objet mort avant la collecte mineure
 suivante est rendu par elle ; un gros objet atteint survit, qu'il soit désigné par un ancien (par la
 barrière), une variable d'un contexte appelant, une variable englobante écrite par un bloc, un autre
 gros objet gardé, ou rangé dans un tableau ancien par copie en bloc ; une référence faible vers un
 mort est vidée ; become et changement de forme sur un gros objet jeune"
Object subclass: BigYoung [
  BigYoung class >> churn: n [ 1 to: n do: [:i | (Array new: 200000) at: 1 put: i] ]
  BigYoung class >> fill: a with: k [ a at: 1 put: k; at: a size put: k printString. ^a ]
  BigYoung class >> ok: a is: k [ ^(a at: 1) = k and: [(a at: a size) = k printString] ]
  BigYoung class >> weakToNew [ ^WeakRef on: (Array new: 200000) ]
  BigYoung class >> holdAcross: k [ | mine |
    "variable du contexte appelant, pendant des collectes"
    mine := self fill: (Array new: 200000) with: k.
    self churn: 30.
    ^self ok: mine is: k ]
]
Eval [ | old chain box w blk bulk a b r f0 |
  old := Array new: 4.
  Smalltalk gc.
  "désigné par un ancien (barrière)"
  old at: 1 put: (BigYoung fill: (Array new: 200000) with: 1).
  "chaîne : un gros objet jeune désigné par un autre"
  chain := BigYoung fill: (Array new: 200000) with: 2.
  chain at: 2 put: (BigYoung fill: (Array new: 200000) with: 3).
  old at: 2 put: chain.
  chain := nil.
  "variable englobante écrite par un bloc"
  box := nil.
  blk := [:k | box := BigYoung fill: (Array new: 200000) with: k].
  blk value: 4.
  "référence faible vers un gros objet qui meurt jeune"
  "hors d'un cycle (un gros objet alloué pendant un cycle est un ancien ordinaire)"
  Smalltalk finishGcCycle.
  f0 := Smalltalk gcStats at: #youngBigFreedBytes.
  w := BigYoung weakToNew.
  "copie en bloc dans un ancien"
  bulk := Array with: (BigYoung fill: (Array new: 200000) with: 5).
  (old at: 3 put: (Array new: 1)) primReplaceFrom: 1 to: 1 with: bulk startingAt: 1.
  bulk := nil.
  BigYoung churn: 100.
  {BigYoung ok: (old at: 1) is: 1.
   BigYoung ok: (old at: 2) is: 2.
   BigYoung ok: ((old at: 2) at: 2) is: 3.
   BigYoung ok: box is: 4.
   BigYoung ok: ((old at: 3) at: 1) is: 5.
   BigYoung holdAcross: 6.
   (Smalltalk gcStats at: #youngBigFreedBytes) > f0} printNl.
  "la cellule faible est vidée (une valeur restée sur une pile peut garder l'objet le temps d'une
   collecte : il devient alors un ancien ordinaire)"
  Smalltalk gc. Smalltalk gc.
  w value isNil printNl.
  "become sur des gros objets jeunes"
  a := BigYoung fill: (Array new: 200000) with: 7.
  b := BigYoung fill: (Array new: 200000) with: 8.
  old at: 4 put: a.
  (Array with: a) primBecomeForward: (Array with: b).
  BigYoung churn: 30.
  {BigYoung ok: (old at: 4) is: 8. (old at: 4) == b} printNl.
  a := BigYoung fill: (Array new: 200000) with: 9.
  b := BigYoung fill: (Array new: 200000) with: 10.
  a become: b.
  BigYoung churn: 30.
  {BigYoung ok: a is: 10. BigYoung ok: b is: 9} printNl.
  "rien de tout ça n'a laissé l'ancien tas incohérent"
  Smalltalk gcAtOnce.
  r := (old collect: [:x | x size]) asArray.
  r printNl
]
