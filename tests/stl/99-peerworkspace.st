"Outils réseau 6 (#144) : Workspace sur le service d'un pair (envois lointains, promesses
 montrées sans attendre), inspecteur d'une FarRef et d'une promesse (pair, état, attentes, sans
 envoi lointain)"
Object subclass: PwService [
  | count |
  ping [ ^#pong ]
  add: a to: b [ ^a + b ]
  slow: aSemaphore [ aSemaphore wait. ^#lent ]
  fail [ ^self error: 'refusé' ]
  count [ ^count ifNil: [0] ]
  bump [ count := self count + 1. ^count ]
]
Eval [
  | waitFor net alpha beta svc scr d t peer out ref insp labels p sem n0 |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  net := SimNetwork new.
  alpha := Node named: 'pw-alpha'. beta := Node named: 'pw-beta'.
  {alpha. beta} do: [:x | x heartbeatMs: 100000].
  svc := PwService new.
  beta service: svc.
  net connect: alpha to: beta.
  peer := alpha peerNamed: 'pw-beta'.
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  t := PeerWorkspace openOn: peer in: d.
  out := [t output text].
  "un envoi lointain : promesse en attente, puis sa valeur"
  t evaluate: 'service ping'.
  (out value includesSubstring: 'promesse #1 en attente') printNl.
  (waitFor value: [out value includesSubstring: '#1 → #pong']) printNl.
  t evaluate: 'service add: 3 to: 4'.
  (waitFor value: [out value includesSubstring: '#2 → 7']) printNl.
  "du code local autour : seule la partie envoyée au service part"
  t evaluate: '(1 to: 3) inject: 0 into: [:a :b | a + b]'.
  (out value includesSubstring: '   6') printNl.
  "une erreur chez le pair rompt la promesse ; une erreur de syntaxe reste ici"
  t evaluate: 'service fail'.
  (waitFor value: [out value includesSubstring: '#4 rompue']) printNl.
  (out value includesSubstring: 'refusé') printNl.
  t evaluate: 'service ping ]'.
  (out value includesSubstring: '5> service ping ]') printNl.
  (out value includesSubstring: '   erreur') printNl.
  "le service n'est atteint que par son protocole : bump compte chez le pair"
  n0 := svc count.
  t evaluate: 'service bump'.
  (waitFor value: [svc count = (n0 + 1)]) printNl.
  "inspecteur d'une FarRef (le service) : pair et état, sans envoi lointain"
  ref := peer root.
  n0 := svc count.
  insp := Inspector inspect: ref in: d.
  labels := (insp fieldsOf: ref) collect: [:a | a key].
  (labels includes: 'pair') printNl.
  ((insp fieldsOf: ref) detect: [:a | a key = 'pair']) value printNl.
  ((insp fieldsOf: ref) detect: [:a | a key = 'état']) value printNl.
  (svc count = n0) printNl.
  "inspecteur d'une promesse en attente : pair, question, attentes"
  sem := Semaphore new.
  p := ref slow: sem.
  p then: [:v | nil] catch: [:e | nil].
  ((insp fieldsOf: p) detect: [:a | a key = 'état']) value printNl.
  ((insp fieldsOf: p) detect: [:a | a key = 'pair']) value printNl.
  ((insp fieldsOf: p) detect: [:a | a key = 'en attente dessus']) value printNl.
  (((insp fieldsOf: p) detect: [:a | a key = 'question lointaine']) value isInteger) printNl.
  sem signal.
  p wait printNl.
  ((insp fieldsOf: p) detect: [:a | a key = 'état']) value printNl.
  "Ctrl-I : le dernier résultat dans l'inspecteur"
  (t results last isKindOf: Promise) printNl.
  "pair perdu : la ligne n'est pas envoyée"
  peer close.
  (waitFor value: [peer isAlive not]) printNl.
  t evaluate: 'service ping'.
  (out value includesSubstring: 'pair perdu') printNl.
  ((insp fieldsOf: ref) detect: [:a | a key = 'état']) value printNl.
  alpha close. beta close.
  'fin' displayNl
]
