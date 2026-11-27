"Quotas d'un vat léger, posés par l'hôte : processus créés par son code et vivants, messages en
 attente dans sa file (une réponse n'est jamais refusée)."
Eval [
  | r try v view n sem |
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
  (Delay forMilliseconds: 10) wait.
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
  {v pendingCount <= 50. v isDead. v turnCount > 50} printNl.
  v stop.
  v pendingCount printNl.
  '--- budget d''allocation par tour' displayNl.
  v := Vat light: 'alloc'.
  v maxTurnBytes: 3000000.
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
  v maxTurnBytes: 3000000.
  n := OrderedCollection new.
  v onError: [:e | n add: e class name].
  (r value: (v evaluate: '[| c | c := OrderedCollection new. [c add: (Array new: 10000)] repeat] fork. #lance')) printNl.
  (Delay forMilliseconds: 100) wait.
  {n asArray. v processCount. r value: (v evaluate: '6 * 7')} printNl.
  v stop.
  "l'hôte n'a pas de budget"
  ((1 to: 40) inject: 0 into: [:a :i | a + (Array new: 10000) size]) printNl.
  '--- réglés par l''hôte seulement' displayNl.
  v := Vat light: 'x'.
  (try value: [(v run: [v maxPending: 3]) waitMs: 2000]) displayNl.
  (try value: [(v run: [Processor activeProcess primAllocBudget: nil]) waitMs: 2000]) displayNl.
  v stop
]
