"Quotas d'un vat léger, posés par l'hôte : processus créés par son code et vivants, messages en
 attente dans sa file (une réponse n'est jamais refusée)."
Eval [
  | r try v view n sem holder w2 base sizes keep k tries |
  r := [:pr | [pr waitMs: 5000] on: Error do: [:e | e class name , ' : ' , e messageText]].
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- processus' displayNl.
  view := VatView standard. view allow: #fork.
  v := Vat light: 'procs' view: view.
  v maxProcesses: 3.
  (r value: (v evaluate: '| ok | ok := 0. 1 to: 10 do: [:i | [[[true] whileTrue] fork. ok := ok + 1] on: Error do: [:e | nil]]. ok')) printNl.
  {v processCount. v maxProcesses} printNl.
  (r value: (v evaluate: '[1] fork')) printNl.
  "un processus fini rend sa place"
  v stop.
  view := VatView standard. view allow: #fork.
  v := Vat light: 'courts' view: view.
  v maxProcesses: 2.
  (r value: (v evaluate: '[1] fork. [2] fork. #deux')) printNl.
  (Delay forMilliseconds: 20) wait.
  (r value: (v evaluate: '[4] fork. [5] fork. #encore')) printNl.
  v stop.
  "le code d'un vat ne change pas ses quotas"
  view := VatView standard. view share: #Vat; allow: #current; allow: #maxProcesses:.
  v := Vat light: 'triche' view: view.
  v maxProcesses: 1.
  (r value: (v evaluate: 'Vat current maxProcesses: 1000')) printNl.
  v maxProcesses printNl.
  v stop.
  '--- messages en attente' displayNl.
  v := Vat light: 'file'.
  v maxPending: 5.
  "le vat est occupé dans un tour (bloqué sur un sémaphore) : la file se remplit"
  sem := Semaphore new.
  v run: [sem wait. #libre].
  "until the vat has taken that message (its turn is blocked): the queue is empty again"
  tries := 0. [v pendingCount > 0 and: [tries < 1000]] whileTrue: [(Delay forMilliseconds: 1) wait. tries := tries + 1].
  n := (1 to: 20) collect: [:i | v run: [i]].
  (n select: [:p | p isBroken]) size printNl.
  (r value: n last) printNl.
  sem signal.
  ((n first: 6) collect: [:p | r value: p]) printNl.
  v pendingCount printNl.
  "auto-inondation exponentielle : bornée par le quota, le vat continue"
  v := Vat light: 'exp'.
  v maxPending: 50.
  v onError: [:e | nil].
  v evaluate: '| b | b := nil. b := [b eventual value. b eventual value]. b value. 1'.
  (Delay forMilliseconds: 200) wait.
  "la file : au plus 50 messages admis, plus quelques réponses et rappels (jamais refusés)"
  {v pendingCount <= 60. v isDead. v turnCount > 50} printNl.
  v stop.
  v pendingCount printNl.
  '--- budget d''allocation par tour' displayNl.
  "1,5 Mo : ce qu'un tour arrêté a alloué reste tenu par sa pile (voir journal/vats.md) ; sous
   STL_COMPILER=smalltalk, le tas de 16 Mo du harnais est presque plein à la fin de ce test"
  v := Vat light: 'alloc'.
  v maxTurnBytes: 1500000.
  (r value: (v evaluate: '| c | c := OrderedCollection new. [c add: (Array new: 10000)] repeat')) printNl.
  (r value: (v evaluate: '(Array new: 1000) size')) printNl.
  "chaque tour a son budget"
  ((1 to: 5) collect: [:i | r value: (v evaluate: '| c | c := OrderedCollection new. 1 to: 15 do: [:k | c add: (Array new: 10000)]. c size')]) printNl.
  "un gros objet d'un coup"
  (r value: (v evaluate: '(Array new: 1000000) size')) printNl.
  v stop.
  "hérité par les processus du vat : seul le processus fautif s'arrête"
  view := VatView standard. view allow: #fork.
  v := Vat light: 'allocfork' view: view.
  "1,5 Mo : ce qu'un vat arrêté a alloué reste vivant jusqu'au tour suivant d'un autre (piles des
   contextes recyclés) ; le tas du harnais (16 Mo) n'a pas de marge pour plus"
  v maxTurnBytes: 1500000.
  n := OrderedCollection new.
  v onError: [:e | n add: e class name].
  (r value: (v evaluate: '[| c | c := OrderedCollection new. [c add: (Array new: 10000)] repeat] fork. #lance')) printNl.
  "attente du dépassement (au plus 2 s) : pas une durée fixe, le rythme dépend du code produit"
  k := 0. [n isEmpty and: [k < 200]] whileTrue: [(Delay forMilliseconds: 10) wait. k := k + 1].
  (Delay forMilliseconds: 10) wait.
  {n asArray. v processCount. r value: (v evaluate: '6 * 7')} printNl.
  v stop.
  "l'hôte n'a pas de budget"
  ((1 to: 40) inject: 0 into: [:a :i | a + (Array new: 10000) size]) printNl.
  '--- mémoire retenue en propre' displayNl.
  holder := VatModule named: 'Holder' source: 'Object subclass: Holder [
  Store := nil.
  Holder class >> keep: x [ Store isNil ifTrue: [Store := OrderedCollection new]. Store add: x. ^Store size ]
  Holder class >> drop [ Store := nil ]
]'.
  v := Vat light: 'garde'.
  v instantiate: holder.
  w2 := Vat light: 'leger'.
  base := v retainedBytes.
  (r value: (v evaluate: 'Holder keep: (Array new: 100000)')) printNl.
  "base peut compter quelques Ko passagers du tour du vat (son processus) : marge sous les 800 Ko du tableau"
  ((v retainedBytes - base) between: 790000 and: 900000) printNl.
  (w2 retainedBytes < 300000) printNl.
  sizes := Vat retainedBytesOf: {v. w2}.
  "aucune marque ne reste après une mesure"
  (Lisp call: 'heap-verify') printNl.
  ((sizes first - base) > 790000) printNl.
  "ce que l'hôte garde aussi ne compte pas pour le vat"
  keep := r value: (v evaluate: 'Array new: 100000').
  "la réponse est tenue dans le tour du vat, qui finit juste après : l'original est encore sur sa pile"
  v waitIdle.
  (v retainedBytes - base < 900000) printNl.
  (r value: (v evaluate: 'Holder drop. 0')) printNl.
  (v retainedBytes - base < 100000) printNl.
  "quota : la garde arrête le vat qui retient trop"
  "une mesure toutes les 50 ms (la garde peut prendre tout le temps : 100 %)"
  Vat memoryCheckMs: 50; memoryCheckShare: 100.
  n := OrderedCollection new.
  v onError: [:e | n add: e messageText].
  v maxMemory: base + 500000.
  1 to: 6 do: [:i | r value: (v evaluate: 'Holder keep: (Array new: 12500)')].
  "la garde attend au moins 9 fois la durée de sa dernière mesure : jusqu'à 3 s"
  k := 0. [v isDead or: [k > 60]] whileFalse: [(Delay forMilliseconds: 50) wait. k := k + 1].
  {v isDead. n size} printNl.
  (v stopReason startsWith: 'memory quota of the vat exceeded') printNl.
  "les deux ensemble : le budget par tour arrête une croissance rapide, la garde l'accumulation"
  v := Vat light: 'garde2'.
  [:x | v instantiate: holder] value: nil.
  v maxTurnBytes: 1000000; maxMemory: v retainedBytes + 1200000.
  (r value: (v evaluate: '1 to: 100 do: [:i | Holder keep: (Array new: 50000)]')) printNl.
  (Delay forMilliseconds: 200) wait.
  v isDead printNl.
  1 to: 8 do: [:i | v isDead ifFalse: [r value: (v evaluate: 'Holder keep: (Array new: 12500)')]. (Delay forMilliseconds: 60) wait].
  k := 0. [v isDead or: [k > 60]] whileFalse: [(Delay forMilliseconds: 50) wait. k := k + 1].
  {v isDead. v stopReason notNil} printNl.
  "mesure refusée depuis un vat (elle parcourt tout le tas)"
  (try value: [(w2 run: [Vat retainedBytesOf: {w2}]) waitMs: 2000]) displayNl.
  w2 stop.
  Vat memoryCheckMs: 500; memoryCheckShare: 10.
  '--- réglés par l''hôte seulement' displayNl.
  v := Vat light: 'x'.
  (try value: [(v run: [v maxPending: 3]) waitMs: 2000]) displayNl.
  (try value: [(v run: [Processor activeProcess primAllocBudget: nil]) waitMs: 2000]) displayNl.
  v stop
]
