"Vats légers hostiles : boucle sans fin, inondation de messages, fork bomb, bombe de vats enfants,
 bombe de symboles — dans l'hôte, qui reste vivant et les arrête (stop termine aussi les processus
 du vat et ses vats enfants ; un processus d'un vat arrêté n'en crée plus). Ce qui épuiserait la
 mémoire de tout le tas partagé (allocation, récursion, inondation exponentielle) se joue dans un
 conteneur : il meurt, l'hôte continue. Rappel : un vat léger n'a ni quota de mémoire ni quota de
 temps ; le code non fiable va dans un VmWorld."
Eval [
  | r long alive v view w try lights n waitFor |
  r := [:pr | [pr waitMs: 300] on: Error do: [:e | e class name , ' : ' , e messageText]].
  long := [:pr | [pr waitMs: 120000] on: Error do: [:e | e class name , ' : ' , e messageText]].
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  alive := [:vat | (Process allProcesses select: [:p | p vat == vat and: [p isTerminated not]]) size].
  "at most 2 virtual seconds until blk holds (what the vat's processes do takes a rhythm-dependent time)"
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 200]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]].
  lights := [:n | (Vat allInstances select: [:x | x isLight and: [x isDead not and: [x name = n]]]) size].
  '--- boucle sans fin dans un tour : l''hôte continue, stop l''arrête' displayNl.
  v := Vat light: 'boucle'.
  v evaluate: '[true] whileTrue'.
  (Delay forMilliseconds: 50) wait.
  {alive value: v. 6 * 7} printNl.
  v stop.
  {alive value: v. v isDead} printNl.
  '--- inondation de soi par envois différés' displayNl.
  v := Vat light: 'flood'.
  v evaluate: '| b | b := nil. b := [3 eventual factorial then: [:x | b value]]. b value. 1'.
  waitFor value: [v turnCount > 5].
  (v turnCount > 5) printNl.
  v stop.
  (Delay forMilliseconds: 10) wait.
  n := v turnCount.
  (Delay forMilliseconds: 20) wait.
  {alive value: v. v turnCount = n} printNl.
  '--- fork bomb (fork permis par l''hôte) : chaque processus en crée deux' displayNl.
  view := VatView standard. view allow: #fork.
  v := Vat light: 'forks' view: view.
  v evaluate: '| b | b := nil. b := [[b value. b value. [true] whileTrue] fork]. b value. 1'.
  waitFor value: [(alive value: v) > 3].
  ((alive value: v) > 3) printNl.
  v stop.
  Vat local waitIdle.
  (alive value: v) printNl.
  (r value: (v evaluate: '1')) printNl.
  "une erreur non rattrapée dans un processus du vat : à son gestionnaire, ce processus seul s'arrête"
  n := OrderedCollection new.
  view := VatView standard. view allow: #fork.
  v := Vat light: 'erreurs' view: view.
  v onError: [:e | n add: e messageText].
  (r value: (v evaluate: '[1 / 0] fork. [nil foo] fork. #lances')) printNl.
  waitFor value: [n size >= 2].
  "the two processes share a priority: which error reaches the handler first depends on where the
   time slices end, so the messages are sorted"
  {(n asSortedCollection: [:a :b | a <= b]) asArray. alive value: v. (r value: (v evaluate: '6 * 7'))} printNl.
  v stop.
  "sans permission, fork n'est pas un sélecteur du vat"
  v := Vat light: 'nofork'.
  (r value: (v evaluate: '[1] fork')) printNl.
  v stop.
  '--- bombe de vats enfants : arrêtés avec leur parent' displayNl.
  view := VatView standard. view share: #Vat; allow: #light:; allow: #evaluate:; allow: #fork.
  v := Vat light: 'parent' view: view.
  (long value: (v evaluate: '((1 to: 5) collect: [:i | Vat light: ''enfant'']) do: [:c | c evaluate: ''[[true] whileTrue] fork. [true] whileTrue'']. #lances')) printNl.
  waitFor value: [(v children inject: 0 into: [:a :c | a + (alive value: c)]) >= 5].
  {lights value: 'enfant'. v children size. ((v children inject: 0 into: [:a :c | a + (alive value: c)]) >= 5)} printNl.
  v stop.
  Vat local waitIdle.
  {lights value: 'enfant'. (v children collect: [:c | alive value: c]) asSet asArray} printNl.
  '--- bombe de symboles : privés au vat, la table de l''hôte n''est pas touchée' displayNl.
  v := Vat light: 'symboles'.
  (long value: (v evaluate: '(1 to: 2000) do: [:i | (''vhs'' , i printString) asSymbol]. #fait')) printNl.
  (v symbols privates size >= 2000) printNl.
  ((v symbols intern: 'vhs77') == 'vhs77' asSymbol) printNl.
  v stop.
  '--- dans un conteneur : ce qui épuiserait le tas partagé' displayNl.
  w := VmWorld new.
  "le tableau qui ne tient plus est refusé (erreur ordinaire, la promesse est rompue) : le conteneur
   survit, quel que soit le moment des collectes ; avec un eden de 64 Ko et la vérification du tas
   (ST_GC_YOUNG, ST_GC_VERIFY), remplir le tas prend plus de 60 s de temps virtuel : délai large"
  (try value: [w evaluate: '| v | v := Vat light: ''mem''. (v evaluate: ''| c | c := OrderedCollection new. [c add: (Array new: 100000)] repeat'') waitMs: 300000' timeoutMs: 300000]) displayNl.
  {w isAlive. w deathReason} printNl.
  w := VmWorld new.
  "endless recursion: the heap fills with live contexts until the room kept for the host, then the
   vat is stopped (heap exhausted) and the container survives (it died of a full heap before); ≈ 12 s
   of virtual time, ≈ 80 s with a 64 KB eden (ST_GC_YOUNG: every minor collection rescans the old
   contexts, all remembered): long timeout"
  (try value: [w evaluate: '| v | v := Vat light: ''rec''. (v evaluate: ''| b | b := nil. b := [:n | 1 + (b value: n + 1)]. b value: 0'') waitMs: 300000' timeoutMs: 300000]) displayNl.
  {w isAlive. w deathReason} printNl.
  w := VmWorld new.
  (try value: [w evaluate: '| v | v := Vat light: ''exp''. v evaluate: ''| b | b := nil. b := [b eventual value. b eventual value]. b value''. (Delay forSeconds: 60) wait' timeoutMs: 2000]) displayNl.
  w isAlive printNl.
  '--- l''hôte va bien' displayNl.
  ((1 to: 10) inject: 0 into: [:a :b | a + b]) printNl.
  (r value: ((Vat light: 'apres') evaluate: '6 * 7')) printNl
]
