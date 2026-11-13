"Opérations atomiques : Object>>instVarAt:/basicAt: compareAndSwap:with: swap: fetchAdd: (prims
 226-231, repli Smalltalk), AtomicValue, contention entre processus, barrière de la base objet"
Object subclass: AtomCell [
  | a b |
  a [ ^a ] b [ ^b ]
]

Object subclass: AtomCounter [
  | n |
  n [ ^n ] n: x [ n := x ]
]

Eval [
  | c arr w s o key r av done lost plain |
  "--- variables d'instance"
  c := AtomCell new.
  {c instVarAt: 1 compareAndSwap: nil with: 3. c a.
   c instVarAt: 1 compareAndSwap: nil with: 4. c a.
   c instVarAt: 1 compareAndSwap: 3 with: 5. c a} printNl.
  {c instVarAt: 2 swap: #x. c instVarAt: 2 swap: #y. c b} printNl.
  {c instVarAt: 1 fetchAdd: 10. c instVarAt: 1 fetchAdd: -20. c a} printNl.
  "identité : une chaîne égale mais pas identique ne suffit pas"
  key := 'k' copy.
  c instVarAt: 2 swap: key.
  {c instVarAt: 2 compareAndSwap: 'k' copy with: 0. c instVarAt: 2 compareAndSwap: key with: 0. c b} printNl.
  "bornes des SmallIntegers de la VM"
  c instVarAt: 1 swap: 4611686018427387902.
  {c instVarAt: 1 fetchAdd: 1. c a} printNl.
  r := [c instVarAt: 1 fetchAdd: 1] on: Error do: [:e | e messageText].
  {r. c a} printNl.
  c instVarAt: 1 swap: -4611686018427387903.
  {c instVarAt: 1 fetchAdd: -1. c a} printNl.
  r := [c instVarAt: 1 fetchAdd: -1] on: Error do: [:e | e messageText].
  {r. c a} printNl.
  "fetchAdd: sur autre chose qu'un entier : erreur (repli)"
  c instVarAt: 2 swap: 'texte'.
  r := [c instVarAt: 2 fetchAdd: 1] on: Error do: [:e | e class name].
  {r. c b} printNl.
  "index invalides"
  #(0 3) do: [:i |
    r := [c instVarAt: i compareAndSwap: nil with: 1] on: Error do: [:e | e class name].
    r printNl.
    r := [c instVarAt: i swap: 1] on: Error do: [:e | e class name].
    r printNl].
  r := [3 instVarAt: 1 swap: 1] on: Error do: [:e | e class name].
  r printNl.

  "--- cases indexées : pointeurs, octets (repli), mots bruts"
  arr := Array new: 3.
  {arr basicAt: 1 compareAndSwap: nil with: 7. arr basicAt: 1 compareAndSwap: nil with: 8.
   arr basicAt: 2 swap: #z. arr basicAt: 3 swap: 0. arr basicAt: 3 fetchAdd: 5. arr} printNl.
  r := [arr basicAt: 4 swap: 1] on: Error do: [:e | 'hors bornes'].
  r printNl.
  s := 'abc' copy.
  {s basicAt: 1 compareAndSwap: 97 with: 65. s basicAt: 2 compareAndSwap: 0 with: 66.
   s basicAt: 3 swap: 67. s basicAt: 2 fetchAdd: 1. s} printNl.
  r := [s basicAt: 1 swap: 300] on: Error do: [:e | 'octet refusé'].
  {r. s} printNl.

  "--- AtomicValue"
  av := AtomicValue value: 0.
  {av incrementAndGet. av getAndIncrement. av value. av addAndGet: 10. av getAndAdd: -2. av decrementAndGet} printNl.
  {av compareAndSet: 9 to: #a. av compareAndSet: 9 to: #b. av value. av getAndSet: 1. av} printNl.
  {av update: [:v | v * 10]. av getAndUpdate: [:v | v + 1]. av value} printNl.
  AtomicValue new printNl.

  "--- contention : 8 processus préemptés par les tranches de temps"
  Processor timeSlice: 20000.
  av := AtomicValue value: 0.
  plain := AtomCounter new n: 0.
  done := Semaphore new.
  1 to: 8 do: [:p |
    [1 to: 500 do: [:k | | t |
       av incrementAndGet.
       "lecture puis écriture séparées : un autre processus peut passer entre les deux"
       t := plain n. 1 to: 5 do: [:z | ]. plain n: t + 1].
     done signal] fork].
  8 timesRepeat: [done wait].
  av value printNl.
  lost := 4000 - plain n.
  (lost > 0) printNl.
  "update: recommence quand la valeur a changé entre-temps"
  av := AtomicValue value: 0.
  done := Semaphore new.
  1 to: 4 do: [:p |
    [1 to: 200 do: [:k | av update: [:v | | u | u := v. 1 to: 5 do: [:z | ]. u + 1]].
     done signal] fork].
  4 timesRepeat: [done wait].
  av value printNl.
  Processor timeSlice: 1000000.

  "--- repli Smalltalk : mêmes résultats (atomically: masque les interruptions)"
  c := AtomCell new.
  {c atomically: [(c instVarAt: 1) == nil and: [c instVarAt: 1 put: 9. true]]. c a} printNl.

  "--- barrière d'écriture : une écriture atomique est vue par la base objet, un CAS raté non"
  ObjectDB primDirtyCapacity < 16 ifTrue: [ObjectDB primDirtyCapacity: 64].
  ObjectDB primTakeDirty.
  c := AtomCell new.
  arr := Array new: 2.
  {[c instVarAt: 1 compareAndSwap: nil with: 1]. [c instVarAt: 1 swap: 2]. [c instVarAt: 1 fetchAdd: 1].
   [arr basicAt: 1 compareAndSwap: nil with: 1]. [arr basicAt: 1 swap: 2]. [arr basicAt: 1 fetchAdd: 1]} do: [:blk |
    c primDbWatch: true. arr primDbWatch: true.
    blk value.
    o := ObjectDB primTakeDirty.
    {(o includes: c) or: [o includes: arr]. c dbIsWatched & arr dbIsWatched} printNl].
  c primDbWatch: true.
  c instVarAt: 1 compareAndSwap: #autre with: 0.
  {(ObjectDB primTakeDirty includes: c). c dbIsWatched. c a} printNl.
  c primDbWatch: false.
  'fin' printNl
]
